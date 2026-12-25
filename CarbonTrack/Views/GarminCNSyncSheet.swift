import SwiftUI
import UniformTypeIdentifiers
import WebKit

/// Garmin China (`garmin.cn`) Connection, Live Sync & Interactive SSO WebView Sheet.
struct GarminCNSyncSheet: View {
    @Bindable var store: CarbonTrackStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var isShowingWebLogin = false
    @State private var isShowingICloudFolderPicker = false
    @State private var showAdvancedTokenInput = false
    @State private var credentialInput: String = ""
    @State private var credentialKind: ManualCredentialKind = .serviceTicket
    @State private var localError: String?
    @State private var authOverlayPhase: GarminAuthOverlayPhase = .idle
    @Namespace private var themePillNS

    enum ManualCredentialKind: String, CaseIterable, Identifiable {
        case serviceTicket = "ST 服务票据"
        case personalAPIKey = "Personal API Key"
        case bearerToken = "Bearer Token"

        var id: String { rawValue }
    }

    var body: some View {
        ZStack {
            NavigationStack {
                ZStack {
                    CarbonTheme.surface.ignoresSafeArea()

                    ScrollView {
                        VStack(alignment: .leading, spacing: CarbonTheme.Spacing.lg) {
                            connectionStatusCard
                            appearanceThemeCard
                            historyCacheAndICloudCard
                            primaryActionsCard
                            advancedImportSection
                        }
                        .padding(CarbonTheme.Spacing.pageMargin)
                    }
                }
                .navigationTitle("佳明中国 · garmin.cn")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("完成") {
                            dismiss()
                        }
                        .foregroundStyle(CarbonTheme.primary)
                        .disabled(authOverlayPhase.isVisible)
                    }
                }
                .fullScreenCover(isPresented: $isShowingWebLogin) {
                    GarminCNWebLoginSheet { capturedTicket in
                        CarbonHaptics.tapLight()
                        isShowingWebLogin = false
                        runAuthorizationFlow(
                            endpoint: "sso.garmin.cn",
                            subtitle: "佳明中国官方安全授权",
                            minimumAuthorizingMs: 920,
                            dismissOnCompletion: true
                        ) { onTokenExchanged in
                            try await store.connectWithServiceTicket(
                                capturedTicket,
                                onTokenExchanged: onTokenExchanged
                            )
                        }
                    }
                    .preferredColorScheme(store.appearanceMode.preferredColorScheme)
                }
                .fileImporter(
                    isPresented: $isShowingICloudFolderPicker,
                    allowedContentTypes: [.folder],
                    allowsMultipleSelection: false
                ) { result in
                    switch result {
                    case let .success(urls):
                        if let folderURL = urls.first {
                            Task { await store.bindICloudDriveFolder(folderURL) }
                        }
                    case let .failure(error):
                        localError = "选择 iCloud 文件夹失败：\(error.localizedDescription)"
                    }
                }
            }

            if authOverlayPhase.isVisible {
                GarminAuthTransitionOverlay(phase: authOverlayPhase)
                    .transition(
                        .opacity.combined(
                            with: .scale(scale: reduceMotion ? 1.0 : 0.968)
                        )
                    )
                    .zIndex(20)
            }
        }
        .interactiveDismissDisabled(authOverlayPhase.isVisible)
        #if DEBUG
        .onAppear {
            let args = ProcessInfo.processInfo.arguments
            if args.contains("--preview-auth-authorizing") {
                authOverlayPhase = .authorizing(
                    endpoint: "sso.garmin.cn",
                    subtitle: "佳明中国官方安全授权"
                )
            } else if args.contains("--preview-auth-succeeded") {
                authOverlayPhase = .authorizedSyncing
            } else if args.contains("--preview-sso-web") {
                isShowingWebLogin = true
            }
        }
        #endif
    }

    // MARK: - Persistent Curve Cache & iCloud Drive Multi-Device Sync Card

    private var historyCacheAndICloudCard: some View {
        let status = store.iCloudStatus
        return VStack(alignment: .leading, spacing: CarbonTheme.Spacing.md) {
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: status.isCloudEnabled ? "icloud.fill" : "externaldrive.fill.badge.checkmark")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(status.isCloudEnabled ? CarbonTheme.secondary : CarbonTheme.primary)
                    Text("历史曲线缓存与 iCloud 同步")
                        .font(CarbonTheme.Typography.titleMd)
                        .foregroundStyle(CarbonTheme.onSurface)
                }
                Spacer()
                CarbonStatusBadge(
                    text: status.badgeText,
                    background: status.isCloudEnabled ? CarbonTheme.secondaryContainer : CarbonTheme.surfaceContainerHigh,
                    foreground: status.isCloudEnabled ? CarbonTheme.onSecondaryContainer : CarbonTheme.onSurfaceVariant
                )
            }

            HStack(spacing: CarbonTheme.Spacing.sm) {
                cacheStatPill(label: "已缓存曲线", value: "\(store.cachedTrendCount) 条")
                cacheStatPill(label: "历史日记录", value: "\(store.cachedDailySummaryCount) 天")
                cacheStatPill(label: "缓存体积", value: store.historyCacheSizeText)
            }

            if status.isCloudEnabled {
                HStack(spacing: 6) {
                    Image(systemName: "folder.fill.badge.person.crop")
                        .font(.system(size: 12))
                        .foregroundStyle(CarbonTheme.secondary)
                    let folderText = status.folderDisplayName ?? "iCloud Drive"
                    let syncTimeText: String = {
                        guard let t = status.lastSyncedAt else { return "已就绪" }
                        let fmt = DateFormatter()
                        fmt.dateFormat = "HH:mm"
                        return "已同步 \(fmt.string(from: t))"
                    }()
                    Text("同步目录：\(folderText) · \(syncTimeText)")
                        .font(CarbonTheme.Typography.bodySm)
                        .foregroundStyle(CarbonTheme.onSurfaceVariant)
                    Spacer()
                }
            } else {
                Text("过往年份和历史日期的曲线已自动永久缓存在本地，无需重复拉取 API。绑定 iCloud Drive 中的任意文件夹（如「CarbonTrack」），即可在多台 iPhone / iPad 间自动无损合并同步历史数据。")
                    .font(CarbonTheme.Typography.bodySm)
                    .foregroundStyle(CarbonTheme.onSurfaceVariant)
            }

            if let cloudErr = status.lastError {
                Text(cloudErr)
                    .font(CarbonTheme.Typography.bodySm)
                    .foregroundStyle(CarbonTheme.error)
            }

            if status.mode == .icloudDriveFolder {
                HStack(spacing: CarbonTheme.Spacing.sm) {
                    Button {
                        Task { await store.syncHistoryCacheWithICloud(silent: false) }
                    } label: {
                        HStack(spacing: 5) {
                            if store.isSyncingICloud {
                                ProgressView().controlSize(.small).tint(CarbonTheme.onPrimary)
                            } else {
                                Image(systemName: "arrow.triangle.2.circlepath.icloud.fill")
                            }
                            Text(store.isSyncingICloud ? "同步中..." : "立即合并同步")
                                .font(CarbonTheme.Typography.labelSm)
                        }
                        .foregroundStyle(CarbonTheme.onPrimary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(CarbonTheme.primary, in: Capsule())
                    }
                    .buttonStyle(CarbonPressableStyle())
                    .disabled(store.isSyncingICloud)

                    Button {
                        isShowingICloudFolderPicker = true
                    } label: {
                        Text("更换目录")
                            .font(CarbonTheme.Typography.labelSm)
                            .foregroundStyle(CarbonTheme.onSurface)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .background(CarbonTheme.surfaceContainerHigh, in: Capsule())
                    }
                    .buttonStyle(CarbonPressableStyle())

                    Button {
                        store.unbindICloudDriveFolder()
                    } label: {
                        Text("解绑")
                            .font(CarbonTheme.Typography.labelSm)
                            .foregroundStyle(CarbonTheme.error)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .background(CarbonTheme.surfaceContainerHigh, in: Capsule())
                    }
                    .buttonStyle(CarbonPressableStyle())
                }
            } else if status.mode == .localOnly {
                HStack(spacing: CarbonTheme.Spacing.sm) {
                    Button {
                        isShowingICloudFolderPicker = true
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "icloud.and.arrow.up.fill")
                            Text("绑定 iCloud Drive 同步文件夹")
                                .font(CarbonTheme.Typography.labelSm)
                        }
                        .foregroundStyle(CarbonTheme.onPrimary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(CarbonTheme.primary, in: Capsule())
                    }
                    .buttonStyle(CarbonPressableStyle())

                    if store.cachedTrendCount > 0 || store.cachedDailySummaryCount > 0 {
                        Button {
                            store.clearHistoryCache()
                        } label: {
                            Text("清缓存")
                                .font(CarbonTheme.Typography.labelSm)
                                .foregroundStyle(CarbonTheme.onSurfaceVariant)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 10)
                                .background(CarbonTheme.surfaceContainerHigh, in: Capsule())
                        }
                        .buttonStyle(CarbonPressableStyle())
                    }
                }
            }
        }
        .carbonCard()
    }

    private func cacheStatPill(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 10))
                .foregroundStyle(CarbonTheme.onSurfaceVariant)
            Text(value)
                .font(CarbonTheme.Typography.monoSm)
                .monospacedDigit()
                .foregroundStyle(CarbonTheme.onSurface)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(CarbonTheme.surfaceContainerLowest, in: RoundedRectangle(cornerRadius: CarbonTheme.Radius.md))
    }

    // MARK: - Appearance Theme Selector Card (Defaults to `.system` Follow System)

    private var appearanceThemeCard: some View {
        VStack(alignment: .leading, spacing: CarbonTheme.Spacing.md) {
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: store.appearanceMode.sfSymbol)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(CarbonTheme.primary)
                    Text("外观主题")
                        .font(CarbonTheme.Typography.titleMd)
                        .foregroundStyle(CarbonTheme.onSurface)
                }
                Spacer()
                Text(store.appearanceMode == .system ? "默认跟随 iOS 系统" : "手动锁定 · \(store.appearanceMode.title)")
                    .font(CarbonTheme.Typography.bodySm)
                    .foregroundStyle(CarbonTheme.onSurfaceVariant)
            }

            HStack(spacing: 6) {
                ForEach(CarbonAppearanceMode.allCases) { mode in
                    let active = store.appearanceMode == mode
                    Button {
                        store.setAppearanceMode(mode)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: mode.sfSymbol)
                                .font(.system(size: 12, weight: .semibold))
                            Text(mode.title)
                                .font(CarbonTheme.Typography.labelSm)
                        }
                        .foregroundStyle(active ? CarbonTheme.onPrimary : CarbonTheme.onSurfaceVariant)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background {
                            if active {
                                Capsule()
                                    .fill(CarbonTheme.primary)
                                    .matchedGeometryEffect(id: "appearanceModePill", in: themePillNS)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(4)
            .background(CarbonTheme.surfaceContainerLowest, in: Capsule())
            .overlay {
                Capsule().strokeBorder(CarbonTheme.outlineVariant, lineWidth: 1)
            }
        }
        .carbonCard()
    }

    // MARK: - Connection Status Card

    private var connectionStatusCard: some View {
        VStack(alignment: .leading, spacing: CarbonTheme.Spacing.md) {
            HStack {
                HStack(spacing: CarbonTheme.Spacing.sm) {
                    Circle()
                        .fill(store.isConnectedToGarminCN ? CarbonTheme.secondary : CarbonTheme.tertiary)
                        .frame(width: 10, height: 10)
                    Text(store.isConnectedToGarminCN ? "已连接佳明中国区 (garmin.cn)" : "当前为离线演示模式")
                        .font(CarbonTheme.Typography.titleMd)
                        .foregroundStyle(CarbonTheme.onSurface)
                }
                Spacer()
                if store.isConnectedToGarminCN {
                    Button {
                        runAuthorizationFlow(
                            endpoint: "sso.garmin.cn",
                            subtitle: "佳明中国官方安全授权",
                            minimumAuthorizingMs: 720,
                            dismissOnCompletion: false
                        ) { onVerified in
                            try await store.verifyActiveAuthorization(onVerified: onVerified)
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "checkmark.shield.fill")
                                .font(.system(size: 11, weight: .bold))
                            Text("CN 在线")
                                .font(CarbonTheme.Typography.labelSm)
                                .monospacedDigit()
                        }
                        .foregroundStyle(CarbonTheme.onSecondaryContainer)
                        .padding(.horizontal, CarbonTheme.Spacing.sm)
                        .padding(.vertical, CarbonTheme.Spacing.xs)
                        .background(CarbonTheme.secondaryContainer, in: Capsule())
                    }
                    .buttonStyle(CarbonPressableStyle(pressedScale: 0.94))
                    .disabled(store.isSyncing || authOverlayPhase.isVisible)
                    .accessibilityLabel("佳明中国在线，点击重新校验安全授权")
                } else {
                    CarbonStatusBadge(
                        text: "DEMO",
                        background: CarbonTheme.surfaceContainerHigh,
                        foreground: CarbonTheme.onSurfaceVariant
                    )
                }
            }

            if store.isConnectedToGarminCN {
                HStack(spacing: 14) {
                    CarbonAvatarView(
                        imageData: store.snapshot.userAvatarData,
                        fallbackInitial: store.snapshot.userInitial,
                        size: 56,
                        userLevel: store.snapshot.userLevel
                    )
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            Text(store.snapshot.userFullName)
                                .font(CarbonTheme.Typography.headlineMd)
                                .foregroundStyle(CarbonTheme.onSurface)

                            if let lvl = store.snapshot.userLevel {
                                Text("\(lvl.shortBadgeText) · \(GarminFormatter.groupedInteger(lvl.totalPoints)) 分")
                                    .font(Font(UIFont.monospacedSystemFont(ofSize: 11, weight: .bold)))
                                    .foregroundStyle(CarbonTheme.tertiary)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2.5)
                                    .background(CarbonTheme.tertiary.opacity(0.14), in: Capsule())
                                    .overlay {
                                        Capsule().strokeBorder(CarbonTheme.tertiary.opacity(0.4), lineWidth: 0.8)
                                    }
                            }
                        }
                        Text("设备：\(store.snapshot.deviceShortLabel)")
                            .font(CarbonTheme.Typography.bodySm)
                            .foregroundStyle(CarbonTheme.onSurfaceVariant)
                    }
                    Spacer()
                }
                .padding(.vertical, 4)

                if let lvl = store.snapshot.userLevel {
                    VStack(alignment: .leading, spacing: 7) {
                        HStack {
                            HStack(spacing: 5) {
                                Image(systemName: "medal.star.fill")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(CarbonTheme.tertiary)
                                Text("佳明徽章等级进度")
                                    .font(CarbonTheme.Typography.labelSm)
                                    .foregroundStyle(CarbonTheme.onSurface)
                            }
                            Spacer()
                            Text(
                                lvl.isMaxLevel
                                    ? "最高传奇段位 Lv.10"
                                    : "距 Lv.\(min(10, lvl.level + 1)) 还差 \(GarminFormatter.groupedInteger(lvl.pointsToNextLevel)) 分"
                            )
                            .font(Font(UIFont.monospacedSystemFont(ofSize: 11, weight: .semibold)))
                            .foregroundStyle(CarbonTheme.primary)
                        }

                        GeometryReader { proxy in
                            ZStack(alignment: .leading) {
                                Capsule()
                                    .fill(CarbonTheme.surfaceContainerHighest)
                                Capsule()
                                    .fill(
                                        LinearGradient(
                                            colors: [CarbonTheme.primaryContainer, CarbonTheme.primary, CarbonTheme.tertiary],
                                            startPoint: .leading,
                                            endPoint: .trailing
                                        )
                                    )
                                    .frame(width: max(10, proxy.size.width * lvl.tierProgress))
                            }
                        }
                        .frame(height: 6)

                        HStack {
                            Text("Lv.\(lvl.level) (\(GarminFormatter.groupedInteger(lvl.currentTierMinPoints)) 分)")
                            Spacer()
                            Text("当前 \(GarminFormatter.groupedInteger(lvl.totalPoints)) / \(GarminFormatter.groupedInteger(lvl.nextTierPoints)) 分")
                        }
                        .font(Font(UIFont.monospacedSystemFont(ofSize: 10.5, weight: .medium)))
                        .foregroundStyle(CarbonTheme.onSurfaceVariant)
                    }
                    .padding(CarbonTheme.Spacing.md)
                    .background(CarbonTheme.surfaceContainerLowest, in: RoundedRectangle(cornerRadius: CarbonTheme.Radius.md))
                    .overlay {
                        RoundedRectangle(cornerRadius: CarbonTheme.Radius.md)
                            .strokeBorder(CarbonTheme.outlineVariant, lineWidth: 1)
                    }
                }

                Text("凭证已加密保存在本机 iOS 钥匙串 (Keychain)，访问令牌到期时将自动后台续期。")
                    .font(CarbonTheme.Typography.bodySm)
                    .foregroundStyle(CarbonTheme.onSurfaceVariant)

                HStack(spacing: 8) {
                    Image(systemName: "dot.radiowaves.left.and.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(store.bleHeartRate.isStreamingLive ? CarbonTheme.secondary : CarbonTheme.primary)
                        .symbolEffect(.pulse, isActive: store.bleHeartRate.isStreamingLive)
                    Text(store.bleHeartRate.statusSummaryText)
                        .font(Font(UIFont.monospacedSystemFont(ofSize: 11.5, weight: .medium)))
                        .foregroundStyle(store.bleHeartRate.isStreamingLive ? CarbonTheme.secondary : CarbonTheme.onSurfaceVariant)
                        .lineLimit(2)
                    Spacer(minLength: 0)
                }
                .padding(10)
                .background(CarbonTheme.surfaceContainerLowest, in: RoundedRectangle(cornerRadius: CarbonTheme.Radius.md))
                .overlay {
                    RoundedRectangle(cornerRadius: CarbonTheme.Radius.md)
                        .strokeBorder(
                            store.bleHeartRate.isStreamingLive ? CarbonTheme.secondary.opacity(0.45) : CarbonTheme.outlineVariant,
                            lineWidth: 1
                        )
                }
            } else {
                Text("通过佳明中国官方 SSO 页面登录后，App 会自动换取长期 OAuth 令牌并存储在手机钥匙串中，实时拉取你的身体电量、心率、压力、睡眠 HRV 与训练记录。")
                    .font(CarbonTheme.Typography.bodySm)
                    .foregroundStyle(CarbonTheme.onSurfaceVariant)
            }

            if let err = localError ?? store.lastSyncErrorMessage {
                Text(err)
                    .font(CarbonTheme.Typography.bodySm)
                    .foregroundStyle(CarbonTheme.error)
                    .padding(CarbonTheme.Spacing.sm)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(CarbonTheme.errorContainer, in: RoundedRectangle(cornerRadius: CarbonTheme.Radius.base))
            }
        }
        .carbonCard(topAccent: CarbonTheme.primary, hasCarbonWeave: true)
    }

    // MARK: - Primary Login / Sync Buttons

    private var primaryActionsCard: some View {
        VStack(alignment: .leading, spacing: CarbonTheme.Spacing.md) {
            Button {
                localError = nil
                isShowingWebLogin = true
            } label: {
                HStack(spacing: CarbonTheme.Spacing.sm) {
                    Image(systemName: "person.badge.key.fill")
                    Text(store.isConnectedToGarminCN ? "重新登录佳明中国账号 (garmin.cn)" : "登录佳明中国账号 (sso.garmin.cn)")
                        .font(CarbonTheme.Typography.labelLg)
                }
                .foregroundStyle(CarbonTheme.onPrimary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 13)
                .background(CarbonTheme.primary, in: Capsule())
            }
            .buttonStyle(CarbonPressableStyle())
            .disabled(store.isSyncing || authOverlayPhase.isVisible)

            if store.isConnectedToGarminCN {
                HStack(spacing: CarbonTheme.Spacing.sm) {
                    Button {
                        Task { await store.syncNow() }
                    } label: {
                        HStack(spacing: CarbonTheme.Spacing.xs) {
                            if store.isSyncing {
                                ProgressView().controlSize(.small).tint(CarbonTheme.primary)
                            } else {
                                Image(systemName: "arrow.triangle.2.circlepath")
                                    .foregroundStyle(CarbonTheme.primary)
                            }
                            Text(store.isSyncing ? "同步中..." : "立即刷新遥测")
                                .font(CarbonTheme.Typography.labelLg)
                                .foregroundStyle(CarbonTheme.onSurface)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(CarbonTheme.surfaceContainerHigh, in: Capsule())
                        .overlay { Capsule().strokeBorder(CarbonTheme.outlineVariant, lineWidth: 1) }
                    }
                    .buttonStyle(.plain)
                    .disabled(store.isSyncing)

                    Button {
                        store.disconnectAndRestoreDemo()
                    } label: {
                        Text("退出并回退演示")
                            .font(CarbonTheme.Typography.labelSm)
                            .foregroundStyle(CarbonTheme.error)
                            .padding(.horizontal, CarbonTheme.Spacing.md)
                            .padding(.vertical, 12)
                            .background(CarbonTheme.surfaceContainerHigh, in: Capsule())
                            .overlay { Capsule().strokeBorder(CarbonTheme.outlineVariant, lineWidth: 1) }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .carbonCard()
    }

    // MARK: - Advanced Ticket / Personal API Key Import

    private var advancedImportSection: some View {
        VStack(alignment: .leading, spacing: CarbonTheme.Spacing.md) {
            Button {
                withAnimation(CarbonTheme.Motion.stateChange) {
                    showAdvancedTokenInput.toggle()
                }
            } label: {
                HStack {
                    Text("高级连接方式 (Personal API Key / ST 票据)")
                        .font(CarbonTheme.Typography.labelLg)
                        .foregroundStyle(CarbonTheme.onSurface)
                    Spacer()
                    Image(systemName: showAdvancedTokenInput ? "chevron.up" : "chevron.down")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(CarbonTheme.onSurfaceVariant)
                }
            }
            .buttonStyle(.plain)

            if showAdvancedTokenInput {
                Picker("凭证类型", selection: $credentialKind) {
                    ForEach(ManualCredentialKind.allCases) { kind in
                        Text(kind.rawValue).tag(kind)
                    }
                }
                .pickerStyle(.segmented)

                TextField(placeholderText, text: $credentialInput, axis: .vertical)
                    .font(CarbonTheme.Typography.monoSm)
                    .lineLimit(2...4)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(CarbonTheme.Spacing.md)
                    .background(CarbonTheme.surfaceContainerLowest, in: RoundedRectangle(cornerRadius: CarbonTheme.Radius.md))
                    .overlay {
                        RoundedRectangle(cornerRadius: CarbonTheme.Radius.md)
                            .strokeBorder(CarbonTheme.outlineVariant, lineWidth: 1)
                    }

                Button {
                    submitManualCredential()
                } label: {
                    Text("验证并同步佳明中国数据")
                        .font(CarbonTheme.Typography.labelLg)
                        .foregroundStyle(CarbonTheme.onSurface)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(CarbonTheme.surfaceContainerHigh, in: Capsule())
                        .overlay { Capsule().strokeBorder(CarbonTheme.primary, lineWidth: 1) }
                }
                .buttonStyle(CarbonPressableStyle())
                .disabled(
                    credentialInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        || store.isSyncing
                        || authOverlayPhase.isVisible
                )
            }
        }
        .carbonCard()
    }

    private var placeholderText: String {
        switch credentialKind {
        case .serviceTicket:
            "粘贴 ST-xxxxxx 服务票据或含 ticket=ST-... 的链接"
        case .personalAPIKey:
            "粘贴佳明中国账号设置中的 Personal API Key"
        case .bearerToken:
            "粘贴 connectapi.garmin.cn 的 OAuth2 Bearer Token"
        }
    }

    private func submitManualCredential() {
        let input = credentialInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else { return }

        let endpoint: String
        let subtitle: String
        switch credentialKind {
        case .serviceTicket:
            endpoint = "sso.garmin.cn"
            subtitle = "佳明中国官方安全授权"
        case .personalAPIKey:
            endpoint = "connectapi.garmin.cn"
            subtitle = "佳明中国官方密钥安全授权"
        case .bearerToken:
            endpoint = "connectapi.garmin.cn"
            subtitle = "佳明中国官方令牌安全校验"
        }

        runAuthorizationFlow(
            endpoint: endpoint,
            subtitle: subtitle,
            minimumAuthorizingMs: 700,
            dismissOnCompletion: true
        ) { onTokenExchanged in
            switch credentialKind {
            case .serviceTicket:
                try await store.connectWithServiceTicket(input, onTokenExchanged: onTokenExchanged)
            case .personalAPIKey:
                try await store.connectWithPersonalAPIKey(input, onTokenExchanged: onTokenExchanged)
            case .bearerToken:
                try await store.connectWithBearerToken(input, onTokenExchanged: onTokenExchanged)
            }
        }
    }

    private func runAuthorizationFlow(
        endpoint: String,
        subtitle: String,
        minimumAuthorizingMs: Int,
        dismissOnCompletion: Bool,
        operation: @escaping (@escaping () async -> Void) async throws -> Void
    ) {
        localError = nil
        let startedAt = ContinuousClock.now
        withAnimation(CarbonTheme.Motion.surfaceEnter) {
            authOverlayPhase = .authorizing(endpoint: endpoint, subtitle: subtitle)
        }

        Task { @MainActor in
            var syncingEnteredAt: ContinuousClock.Instant? = nil
            do {
                try await operation {
                    let elapsed = startedAt.duration(to: .now)
                    let minAuthBeat = Duration.milliseconds(reduceMotion ? 320 : minimumAuthorizingMs)
                    if elapsed < minAuthBeat {
                        try? await Task.sleep(for: minAuthBeat - elapsed)
                    }
                    syncingEnteredAt = .now
                    withAnimation(CarbonTheme.Motion.stateChange) {
                        authOverlayPhase = .authorizedSyncing
                    }
                }

                if let entered = syncingEnteredAt {
                    let syncElapsed = entered.duration(to: .now)
                    let minCelebrationBeat = Duration.milliseconds(reduceMotion ? 400 : 920)
                    if syncElapsed < minCelebrationBeat {
                        try? await Task.sleep(for: minCelebrationBeat - syncElapsed)
                    }
                }

                let summaryText: String = if !store.snapshot.isDemoData {
                    "已同步 \(store.snapshot.deviceShortLabel) · 钥匙串加密就绪"
                } else {
                    "全部佳明遥测数据已同步就绪"
                }
                withAnimation(CarbonTheme.Motion.stateChange) {
                    authOverlayPhase = .completed(summary: summaryText)
                }
                try? await Task.sleep(for: .milliseconds(reduceMotion ? 240 : 420))

                if dismissOnCompletion {
                    dismiss()
                    try? await Task.sleep(for: .milliseconds(300))
                    authOverlayPhase = .idle
                } else {
                    withAnimation(.easeOut(duration: 0.18)) {
                        authOverlayPhase = .idle
                    }
                }
            } catch {
                CarbonHaptics.error()
                withAnimation(.easeOut(duration: 0.18)) {
                    authOverlayPhase = .idle
                }
                if !CarbonTrackStore.isCancellation(error) {
                    localError = error.localizedDescription
                }
            }
        }
    }
}

// MARK: - In-App Official `sso.garmin.cn` WebKit Login Sheet

struct GarminCNWebLoginSheet: View {
    enum Channel: String, CaseIterable, Identifiable {
        case mobile = "移动客户端通道"
        case embed = "标准网页通道"

        var id: String { rawValue }

        func url(isDark: Bool) -> URL {
            switch self {
            case .mobile: GarminCNAuthService.mobileSSOLoginURL(isDark: isDark)
            case .embed: GarminCNAuthService.embedSSOLoginURL
            }
        }

        func canvasBackgroundColor(isDark: Bool) -> UIColor {
            switch self {
            case .mobile:
                isDark ? UIColor(hex: 0x131316) : UIColor.white
            case .embed:
                // Legacy GAuth.css always renders dark #333 labels on a light canvas
                UIColor.white
            }
        }
    }

    let onCapturedTicket: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @State private var selectedChannel: Channel = .mobile
    @State private var statusHint: String = "请在下方佳明中国官方页面登录（支持短信/邮箱双重验证）"

    var body: some View {
        let isDark = colorScheme == .dark
        NavigationStack {
            VStack(spacing: 0) {
                DucatiTopAccentLine()

                VStack(spacing: CarbonTheme.Spacing.xs) {
                    Picker("SSO 通道", selection: $selectedChannel) {
                        ForEach(Channel.allCases) { ch in
                            Text(ch.rawValue).tag(ch)
                        }
                    }
                    .pickerStyle(.segmented)

                    Text(statusHint)
                        .font(CarbonTheme.Typography.bodySm)
                        .foregroundStyle(CarbonTheme.onSurfaceVariant)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, CarbonTheme.Spacing.pageMargin)
                .padding(.vertical, CarbonTheme.Spacing.sm)
                .background(CarbonTheme.surfaceContainerLow)

                GarminCNWebViewRepresentable(
                    targetURL: selectedChannel.url(isDark: isDark),
                    canvasBackgroundColor: selectedChannel.canvasBackgroundColor(isDark: isDark),
                    onTicketDetected: { ticket in
                        statusHint = "已捕获佳明中国授权票据，正在换取令牌..."
                        onCapturedTicket(ticket)
                    }
                )
                .background(Color(uiColor: selectedChannel.canvasBackgroundColor(isDark: isDark)))
            }
            .navigationTitle("登录 sso.garmin.cn")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") {
                        dismiss()
                    }
                    .foregroundStyle(CarbonTheme.onSurfaceVariant)
                }
            }
        }
    }
}

private struct GarminCNWebViewRepresentable: UIViewRepresentable {
    let targetURL: URL
    let canvasBackgroundColor: UIColor
    let onTicketDetected: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onTicketDetected: onTicketDetected)
    }

    func makeUIView(context: Context) -> WKWebView {
        let contentController = WKUserContentController()
        contentController.add(context.coordinator, name: "garminTicket")

        // Read-only observer that captures Garmin's issued `serviceTicketId` (`ST-...`) upon user login completion
        let observerJS = """
        (function() {
          function notifyIfTicket(raw) {
            if (!raw || typeof raw !== 'string') return;
            var m = raw.match(/ST-[A-Za-z0-9\\-_]{10,}/);
            if (m && m[0] && window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.garminTicket) {
              window.webkit.messageHandlers.garminTicket.postMessage(m[0]);
            }
          }
          notifyIfTicket(window.location.href);
          var origFetch = window.fetch;
          if (origFetch) {
            window.fetch = function() {
              return origFetch.apply(this, arguments).then(function(resp) {
                try {
                  resp.clone().text().then(function(txt) {
                    if (txt && (txt.indexOf('serviceTicketId') !== -1 || txt.indexOf('ticket=ST-') !== -1)) {
                      notifyIfTicket(txt);
                    }
                  }).catch(function(){});
                } catch (e) {}
                return resp;
              });
            };
          }
          var origOpen = XMLHttpRequest.prototype.open;
          XMLHttpRequest.prototype.open = function() {
            this.addEventListener('load', function() {
              try {
                var txt = this.responseText;
                if (txt && (txt.indexOf('serviceTicketId') !== -1 || txt.indexOf('ticket=ST-') !== -1)) {
                  notifyIfTicket(txt);
                }
              } catch (e) {}
            });
            return origOpen.apply(this, arguments);
          };
        })();
        """
        let userScript = WKUserScript(source: observerJS, injectionTime: .atDocumentStart, forMainFrameOnly: false)
        contentController.addUserScript(userScript)

        let config = WKWebViewConfiguration()
        config.userContentController = contentController
        config.websiteDataStore = .default()

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        applyCanvasBackground(to: webView)
        context.coordinator.loadedURL = targetURL
        webView.load(URLRequest(url: targetURL))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        applyCanvasBackground(to: webView)
        if context.coordinator.loadedURL != targetURL {
            context.coordinator.loadedURL = targetURL
            webView.load(URLRequest(url: targetURL))
        }
    }

    private func applyCanvasBackground(to webView: WKWebView) {
        // Garmin's mobile SSO (`GCM_ANDROID_DARK` / `GCM_ANDROID_LIGHT`) uses `backgroundColor: transparent`
        // expecting the host WebView to supply the matching dark or light surface behind its labels.
        webView.isOpaque = false
        webView.backgroundColor = canvasBackgroundColor
        webView.scrollView.backgroundColor = canvasBackgroundColor
        webView.underPageBackgroundColor = canvasBackgroundColor
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var loadedURL: URL?
        private var hasDeliveredTicket = false
        private let onTicketDetected: (String) -> Void

        init(onTicketDetected: @escaping (String) -> Void) {
            self.onTicketDetected = onTicketDetected
        }

        private func deliverIfValid(_ candidate: String) {
            guard !hasDeliveredTicket,
                  let ticket = GarminCNAuthService.extractServiceTicket(from: candidate)
            else { return }
            hasDeliveredTicket = true
            onTicketDetected(ticket)
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            if let body = message.body as? String {
                deliverIfValid(body)
            }
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
        ) {
            if let urlStr = navigationAction.request.url?.absoluteString,
               urlStr.contains("ticket=ST-")
            {
                deliverIfValid(urlStr)
                if urlStr.contains("mobile.integration.garmin.cn") {
                    decisionHandler(.cancel)
                    return
                }
            }
            decisionHandler(.allow)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            if let urlStr = webView.url?.absoluteString, urlStr.contains("ticket=ST-") {
                deliverIfValid(urlStr)
                return
            }
            webView.evaluateJavaScript("document.documentElement ? document.documentElement.innerHTML : ''") { [weak self] html, _ in
                if let text = html as? String, text.contains("ST-") {
                    Task { @MainActor in
                        self?.deliverIfValid(text)
                    }
                }
            }
        }
    }
}
