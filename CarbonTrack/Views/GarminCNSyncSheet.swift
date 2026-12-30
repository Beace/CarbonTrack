import SwiftUI
import UniformTypeIdentifiers
import WebKit

/// Account, Language Switcher, Garmin China (`garmin.cn`) & Garmin Global (`garmin.com`) SSO Sheet.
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
    @Namespace private var langPillNS
    @Namespace private var regionPillNS

    enum ManualCredentialKind: String, CaseIterable, Identifiable {
        case serviceTicket
        case personalAPIKey
        case bearerToken

        var id: String { rawValue }

        var title: String {
            switch self {
            case .serviceTicket: tr("ST 服务票据", "ST Ticket")
            case .personalAPIKey: "Personal API Key"
            case .bearerToken: "Bearer Token"
            }
        }
    }

    var body: some View {
        let _ = store.resolvedLanguage
        ZStack {
            NavigationStack {
                ZStack {
                    CarbonTheme.surface.ignoresSafeArea()

                    ScrollView {
                        VStack(alignment: .leading, spacing: CarbonTheme.Spacing.lg) {
                            connectionStatusCard
                            languagePreferenceCard
                            appearanceThemeCard
                            primaryActionsCard
                            historyCacheAndICloudCard
                            advancedImportSection
                        }
                        .padding(CarbonTheme.Spacing.pageMargin)
                    }
                }
                .navigationTitle(tr("账号与偏好设置", "Account & Preferences"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(tr("完成", "Done")) {
                            dismiss()
                        }
                        .foregroundStyle(CarbonTheme.primary)
                        .disabled(authOverlayPhase.isVisible)
                    }
                }
                .fullScreenCover(isPresented: $isShowingWebLogin) {
                    let targetRegion = store.selectedLoginRegion
                    GarminCNWebLoginSheet(
                        region: targetRegion,
                        language: store.resolvedLanguage
                    ) { capturedTicket in
                        CarbonHaptics.tapLight()
                        isShowingWebLogin = false
                        runAuthorizationFlow(
                            endpoint: targetRegion.ssoHost,
                            subtitle: targetRegion.authSubtitle,
                            minimumAuthorizingMs: 920,
                            dismissOnCompletion: true
                        ) { onTokenExchanged in
                            try await store.connectWithServiceTicket(
                                capturedTicket,
                                region: targetRegion,
                                onTokenExchanged: onTokenExchanged
                            )
                        }
                    }
                    .preferredColorScheme(store.appearanceMode.preferredColorScheme)
                    .environment(\.locale, store.resolvedLanguage.locale)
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
                        localError = tr(
                            "选择 iCloud 文件夹失败：\(error.localizedDescription)",
                            "Failed selecting iCloud folder: \(error.localizedDescription)"
                        )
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
        .id(store.resolvedLanguage)
        .environment(\.locale, store.resolvedLanguage.locale)
        .interactiveDismissDisabled(authOverlayPhase.isVisible)
        #if DEBUG
        .onAppear {
            let args = ProcessInfo.processInfo.arguments
            if args.contains("--preview-auth-authorizing") {
                authOverlayPhase = .authorizing(
                    endpoint: store.selectedLoginRegion.ssoHost,
                    subtitle: store.selectedLoginRegion.authSubtitle
                )
            } else if args.contains("--preview-auth-succeeded") {
                authOverlayPhase = .authorizedSyncing
            } else if args.contains("--preview-sso-web") {
                isShowingWebLogin = true
            }
        }
        #endif
    }

    // MARK: - Language Preference Selector Card (System Default -> Fallback English)

    private var languagePreferenceCard: some View {
        VStack(alignment: .leading, spacing: CarbonTheme.Spacing.md) {
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "globe")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(CarbonTheme.secondary)
                    Text(tr("显示语言", "Language"))
                        .font(CarbonTheme.Typography.titleMd)
                        .foregroundStyle(CarbonTheme.onSurface)
                }
                Spacer()
                Text(
                    store.languageMode == .system
                        ? tr("跟随系统 · 当前中文", "System (English)")
                        : "\(store.resolvedLanguage.displayName)"
                )
                .font(CarbonTheme.Typography.bodySm)
                .lineLimit(1)
                .foregroundStyle(CarbonTheme.onSurfaceVariant)
            }

            HStack(spacing: 6) {
                ForEach(CarbonLanguageMode.allCases) { mode in
                    let active = store.languageMode == mode
                    Button {
                        store.setLanguageMode(mode)
                    } label: {
                        Text(mode.pillTitle(resolved: store.resolvedLanguage))
                            .font(CarbonTheme.Typography.labelSm)
                            .foregroundStyle(active ? CarbonTheme.onPrimary : CarbonTheme.onSurfaceVariant)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background {
                                if active {
                                    Capsule()
                                        .fill(CarbonTheme.primary)
                                        .matchedGeometryEffect(id: "languageModePill", in: langPillNS)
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

    // MARK: - Appearance Theme Selector Card (Defaults to `.system` Follow System)

    private var appearanceThemeCard: some View {
        VStack(alignment: .leading, spacing: CarbonTheme.Spacing.md) {
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: store.appearanceMode.sfSymbol)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(CarbonTheme.primary)
                    Text(tr("外观主题", "Appearance"))
                        .font(CarbonTheme.Typography.titleMd)
                        .foregroundStyle(CarbonTheme.onSurface)
                }
                Spacer()
                Text(
                    store.appearanceMode == .system
                        ? tr("默认跟随 iOS 系统", "Follows iOS System")
                        : store.appearanceMode.title
                )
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
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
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

    // MARK: - Connection Status & Dual-Region (`garmin.cn` / `garmin.com`) Selector Card

    private var connectionStatusCard: some View {
        let connectedRegion = store.session?.region
        let activeRegion = store.activeGarminRegion

        return VStack(alignment: .leading, spacing: CarbonTheme.Spacing.md) {
            HStack {
                HStack(spacing: CarbonTheme.Spacing.sm) {
                    Circle()
                        .fill(store.isConnectedToGarminCN ? CarbonTheme.secondary : CarbonTheme.tertiary)
                        .frame(width: 10, height: 10)
                    Text(
                        store.isConnectedToGarminCN
                            ? tr(
                                "已连接\(activeRegion.displayName) (\(activeRegion.domainSuffix))",
                                "Connected · \(activeRegion.displayName)"
                            )
                            : tr("当前为离线演示模式", "Offline Demo Mode")
                    )
                    .font(CarbonTheme.Typography.titleMd)
                    .foregroundStyle(CarbonTheme.onSurface)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
                }
                Spacer(minLength: 4)
                if store.isConnectedToGarminCN, let reg = connectedRegion {
                    Button {
                        runAuthorizationFlow(
                            endpoint: reg.ssoHost,
                            subtitle: reg.authSubtitle,
                            minimumAuthorizingMs: 720,
                            dismissOnCompletion: false
                        ) { onVerified in
                            try await store.verifyActiveAuthorization(onVerified: onVerified)
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "checkmark.shield.fill")
                                .font(.system(size: 11, weight: .bold))
                            Text(tr("\(reg.shortBadgeCode) 在线", "\(reg.shortBadgeCode) LIVE"))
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
                    .accessibilityLabel(tr("佳明在线，点击重新校验安全授权", "Garmin connected, tap to verify session"))
                } else {
                    CarbonStatusBadge(
                        text: "DEMO",
                        background: CarbonTheme.surfaceContainerHigh,
                        foreground: CarbonTheme.onSurfaceVariant
                    )
                }
            }

            // Dual-Region SSO Endpoint Switcher (`garmin.cn` <-> `garmin.com`)
            VStack(alignment: .leading, spacing: 6) {
                Text(tr("佳明账号服务区域 (支持中国区与海外区 SSO)", "Garmin Account Region (China & Global SSO)"))
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(CarbonTheme.onSurfaceVariant)

                HStack(spacing: 6) {
                    ForEach(GarminRegion.allCases) { reg in
                        let isSelected = store.selectedLoginRegion == reg
                        Button {
                            store.setLoginRegion(reg)
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: reg == .china ? "location.circle.fill" : "globe.americas.fill")
                                    .font(.system(size: 12, weight: .semibold))
                                Text(reg.pickerTitle)
                                    .font(CarbonTheme.Typography.labelSm)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.85)
                            }
                            .foregroundStyle(isSelected ? CarbonTheme.onPrimary : CarbonTheme.onSurfaceVariant)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8.5)
                            .background {
                                if isSelected {
                                    Capsule()
                                        .fill(CarbonTheme.primary)
                                        .matchedGeometryEffect(id: "garminRegionPill", in: regionPillNS)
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

            if store.isConnectedToGarminCN {
                HStack(spacing: 14) {
                    CarbonAvatarView(
                        imageData: store.snapshot.userAvatarData,
                        fallbackInitial: store.snapshot.userInitial,
                        size: 54,
                        userLevel: store.snapshot.userLevel
                    )
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            Text(store.snapshot.userFullName)
                                .font(CarbonTheme.Typography.headlineMd)
                                .foregroundStyle(CarbonTheme.onSurface)

                            if let lvl = store.snapshot.userLevel {
                                Text(
                                    tr(
                                        "\(lvl.shortBadgeText) · \(GarminFormatter.groupedInteger(lvl.totalPoints)) 分",
                                        "\(lvl.shortBadgeText) · \(GarminFormatter.groupedInteger(lvl.totalPoints)) pts"
                                    )
                                )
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
                        Text(
                            tr(
                                "设备：\(CarbonTelemetryTranslator.localize(store.snapshot.deviceShortLabel))",
                                "Device: \(CarbonTelemetryTranslator.localize(store.snapshot.deviceShortLabel))"
                            )
                        )
                        .font(CarbonTheme.Typography.bodySm)
                        .foregroundStyle(CarbonTheme.onSurfaceVariant)
                    }
                    Spacer()
                }
                .padding(.vertical, 2)

                if let lvl = store.snapshot.userLevel {
                    VStack(alignment: .leading, spacing: 7) {
                        HStack {
                            HStack(spacing: 5) {
                                Image(systemName: "medal.star.fill")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(CarbonTheme.tertiary)
                                Text(tr("佳明徽章等级进度", "Garmin Badge Level"))
                                    .font(CarbonTheme.Typography.labelSm)
                                    .foregroundStyle(CarbonTheme.onSurface)
                            }
                            Spacer()
                            Text(
                                lvl.isMaxLevel
                                    ? tr("最高传奇段位 Lv.10", "Max Legend Tier Lv.10")
                                    : tr(
                                        "距 Lv.\(min(10, lvl.level + 1)) 还差 \(GarminFormatter.groupedInteger(lvl.pointsToNextLevel)) 分",
                                        "\(GarminFormatter.groupedInteger(lvl.pointsToNextLevel)) pts to Lv.\(min(10, lvl.level + 1))"
                                    )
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
                            Text(
                                tr(
                                    "Lv.\(lvl.level) (\(GarminFormatter.groupedInteger(lvl.currentTierMinPoints)) 分)",
                                    "Lv.\(lvl.level) (\(GarminFormatter.groupedInteger(lvl.currentTierMinPoints)) pts)"
                                )
                            )
                            Spacer()
                            Text(
                                tr(
                                    "当前 \(GarminFormatter.groupedInteger(lvl.totalPoints)) / \(GarminFormatter.groupedInteger(lvl.nextTierPoints)) 分",
                                    "\(GarminFormatter.groupedInteger(lvl.totalPoints)) / \(GarminFormatter.groupedInteger(lvl.nextTierPoints)) pts"
                                )
                            )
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
                Text(
                    tr(
                        "支持佳明中国区 (sso.garmin.cn) 与佳明海外区 (sso.garmin.com) 官方安全登录，令牌仅加密保存在本机 iOS 钥匙串中。",
                        "Sign in directly via Garmin China (sso.garmin.cn) or Garmin Global (sso.garmin.com) official SSO. OAuth tokens stay encrypted in iOS Keychain."
                    )
                )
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

    private var primaryLoginButtonTitle: String {
        let target = store.selectedLoginRegion
        if let active = store.session?.region {
            if active == target {
                return tr(
                    "重新登录\(target.displayName) (\(target.domainSuffix))",
                    "Reconnect \(target.displayName) (\(target.domainSuffix))"
                )
            } else {
                return tr(
                    "切换并登录\(target.displayName) (\(target.ssoHost))",
                    "Switch to \(target.displayName) (\(target.ssoHost))"
                )
            }
        }
        return tr(
            "登录\(target.displayName)账号 (\(target.ssoHost))",
            "Sign in with \(target.displayName) (\(target.ssoHost))"
        )
    }

    private var primaryActionsCard: some View {
        VStack(alignment: .leading, spacing: CarbonTheme.Spacing.md) {
            Button {
                localError = nil
                isShowingWebLogin = true
            } label: {
                HStack(spacing: CarbonTheme.Spacing.sm) {
                    Image(systemName: "person.badge.key.fill")
                    Text(primaryLoginButtonTitle)
                        .font(CarbonTheme.Typography.labelLg)
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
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
                            Text(store.isSyncing ? tr("同步中...", "Syncing...") : tr("立即刷新遥测", "Sync Now"))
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
                        Text(tr("退出登录", "Sign Out"))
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

    // MARK: - Persistent Curve Cache & iCloud Drive Multi-Device Sync Card

    private var historyCacheAndICloudCard: some View {
        let status = store.iCloudStatus
        return VStack(alignment: .leading, spacing: CarbonTheme.Spacing.md) {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: status.isCloudEnabled ? "icloud.fill" : "externaldrive.fill.badge.checkmark")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(status.isCloudEnabled ? CarbonTheme.secondary : CarbonTheme.primary)
                    Text(tr("历史曲线缓存与 iCloud 同步", "History Cache & iCloud"))
                        .font(CarbonTheme.Typography.titleMd)
                        .foregroundStyle(CarbonTheme.onSurface)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                .layoutPriority(1)
                Spacer(minLength: 4)
                CarbonStatusBadge(
                    text: status.badgeText,
                    background: status.isCloudEnabled ? CarbonTheme.secondaryContainer : CarbonTheme.surfaceContainerHigh,
                    foreground: status.isCloudEnabled ? CarbonTheme.onSecondaryContainer : CarbonTheme.onSurfaceVariant
                )
            }

            HStack(spacing: CarbonTheme.Spacing.sm) {
                cacheStatPill(
                    label: tr("已缓存曲线", "Cached Curves"),
                    value: tr("\(store.cachedTrendCount) 条", "\(store.cachedTrendCount)")
                )
                cacheStatPill(
                    label: tr("历史日记录", "Daily Records"),
                    value: tr("\(store.cachedDailySummaryCount) 天", "\(store.cachedDailySummaryCount) d")
                )
                cacheStatPill(
                    label: tr("缓存体积", "Archive Size"),
                    value: store.historyCacheSizeText
                )
            }

            if status.isCloudEnabled {
                HStack(spacing: 6) {
                    Image(systemName: "folder.fill.badge.person.crop")
                        .font(.system(size: 12))
                        .foregroundStyle(CarbonTheme.secondary)
                    let folderText = status.folderDisplayName ?? "iCloud Drive"
                    let syncTimeText: String = {
                        guard let t = status.lastSyncedAt else { return tr("已就绪", "Ready") }
                        let fmt = DateFormatter()
                        fmt.dateFormat = "HH:mm"
                        return tr("已同步 \(fmt.string(from: t))", "Synced \(fmt.string(from: t))")
                    }()
                    Text(tr("同步目录：\(folderText) · \(syncTimeText)", "Folder: \(folderText) · \(syncTimeText)"))
                        .font(CarbonTheme.Typography.bodySm)
                        .foregroundStyle(CarbonTheme.onSurfaceVariant)
                    Spacer()
                }
            } else {
                Text(
                    tr(
                        "过往年份和历史日期的曲线已自动永久缓存在本地。绑定 iCloud Drive 中的任意文件夹，即可在多台 iPhone / iPad 间无损合并同步历史数据。",
                        "Past years and historical curves are cached locally forever. Bind any iCloud Drive folder to merge history seamlessly across your iPhone and iPad."
                    )
                )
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
                            Text(store.isSyncingICloud ? tr("同步中...", "Syncing...") : tr("立即合并同步", "Merge & Sync"))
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
                        Text(tr("更换目录", "Folder"))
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
                        Text(tr("解绑", "Unbind"))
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
                            Text(tr("绑定 iCloud Drive 同步文件夹", "Bind iCloud Drive Folder"))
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
                            Text(tr("清缓存", "Clear"))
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
                .lineLimit(1)
                .minimumScaleFactor(0.82)
                .foregroundStyle(CarbonTheme.onSurfaceVariant)
            Text(value)
                .font(CarbonTheme.Typography.monoSm)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.82)
                .foregroundStyle(CarbonTheme.onSurface)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(CarbonTheme.surfaceContainerLowest, in: RoundedRectangle(cornerRadius: CarbonTheme.Radius.md))
    }

    // MARK: - Advanced Ticket / Personal API Key Import

    private var advancedImportSection: some View {
        let targetRegion = store.selectedLoginRegion
        return VStack(alignment: .leading, spacing: CarbonTheme.Spacing.md) {
            Button {
                withAnimation(CarbonTheme.Motion.stateChange) {
                    showAdvancedTokenInput.toggle()
                }
            } label: {
                HStack(spacing: 8) {
                    Text(tr("高级连接方式 (Personal API Key / ST 票据)", "Advanced Auth (API Key / ST Ticket)"))
                        .font(CarbonTheme.Typography.labelLg)
                        .foregroundStyle(CarbonTheme.onSurface)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    Spacer(minLength: 4)
                    Image(systemName: showAdvancedTokenInput ? "chevron.up" : "chevron.down")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(CarbonTheme.onSurfaceVariant)
                }
            }
            .buttonStyle(.plain)

            if showAdvancedTokenInput {
                Picker(tr("凭证类型", "Credential Type"), selection: $credentialKind) {
                    ForEach(ManualCredentialKind.allCases) { kind in
                        Text(kind.title).tag(kind)
                    }
                }
                .pickerStyle(.segmented)

                TextField(placeholderText(for: targetRegion), text: $credentialInput, axis: .vertical)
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
                    Text(
                        tr(
                            "验证并同步\(targetRegion.displayName)数据",
                            "Verify & Sync \(targetRegion.displayName)"
                        )
                    )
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

    private func placeholderText(for region: GarminRegion) -> String {
        switch credentialKind {
        case .serviceTicket:
            tr(
                "粘贴 \(region.ssoHost) 的 ST-xxxxxx 服务票据或含 ticket=ST-... 的链接",
                "Paste ST-xxxxxx ticket or callback URL from \(region.ssoHost)"
            )
        case .personalAPIKey:
            tr(
                "粘贴 \(region.displayName) 账号设置中的 Personal API Key",
                "Paste Personal API Key from \(region.displayName)"
            )
        case .bearerToken:
            tr(
                "粘贴 \(region.connectAPIHost) 的 OAuth2 Bearer Token",
                "Paste OAuth2 Bearer Token for \(region.connectAPIHost)"
            )
        }
    }

    private func submitManualCredential() {
        let input = credentialInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else { return }
        let targetRegion = store.selectedLoginRegion

        let endpoint: String = credentialKind == .serviceTicket
            ? targetRegion.ssoHost
            : targetRegion.connectAPIHost
        let subtitle = targetRegion.authSubtitle

        runAuthorizationFlow(
            endpoint: endpoint,
            subtitle: subtitle,
            minimumAuthorizingMs: 700,
            dismissOnCompletion: true
        ) { onTokenExchanged in
            switch credentialKind {
            case .serviceTicket:
                try await store.connectWithServiceTicket(input, region: targetRegion, onTokenExchanged: onTokenExchanged)
            case .personalAPIKey:
                try await store.connectWithPersonalAPIKey(input, region: targetRegion, onTokenExchanged: onTokenExchanged)
            case .bearerToken:
                try await store.connectWithBearerToken(input, region: targetRegion, onTokenExchanged: onTokenExchanged)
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
                    tr(
                        "已同步 \(store.snapshot.deviceShortLabel) · 钥匙串加密就绪",
                        "Synced \(store.snapshot.deviceShortLabel) · Keychain Encrypted"
                    )
                } else {
                    tr("全部佳明遥测数据已同步就绪", "All Garmin telemetry synced")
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

// MARK: - In-App Official `sso.garmin.cn` & `sso.garmin.com` WebKit Login Sheet

struct GarminCNWebLoginSheet: View {
    enum Channel: String, CaseIterable, Identifiable {
        case mobile
        case embed

        var id: String { rawValue }

        var title: String {
            switch self {
            case .mobile: tr("移动客户端通道", "Mobile SSO")
            case .embed: tr("标准网页通道", "Web SSO")
            }
        }

        func url(isDark: Bool, region: GarminRegion, language: CarbonLanguage) -> URL {
            switch self {
            case .mobile:
                GarminCNAuthService.mobileSSOLoginURL(isDark: isDark, region: region, language: language)
            case .embed:
                GarminCNAuthService.embedSSOLoginURL(region: region, language: language)
            }
        }

        func canvasBackgroundColor(isDark: Bool) -> UIColor {
            switch self {
            case .mobile:
                isDark ? UIColor(hex: 0x131316) : UIColor.white
            case .embed:
                UIColor.white
            }
        }
    }

    var region: GarminRegion = .china
    var language: CarbonLanguage = CarbonLanguageController.current
    let onCapturedTicket: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @State private var selectedChannel: Channel = .mobile
    @State private var capturedNotice: String? = nil

    var body: some View {
        let isDark = colorScheme == .dark
        let targetURL = selectedChannel.url(isDark: isDark, region: region, language: language)
        NavigationStack {
            VStack(spacing: 0) {
                CarbonTopAccentLine()

                VStack(spacing: CarbonTheme.Spacing.xs) {
                    Picker("SSO", selection: $selectedChannel) {
                        ForEach(Channel.allCases) { ch in
                            Text(ch.title).tag(ch)
                        }
                    }
                    .pickerStyle(.segmented)

                    Text(
                        capturedNotice
                            ?? tr(
                                "请在下方\(region.displayName) (\(region.ssoHost)) 官方页面登录（支持双重验证）",
                                "Sign in below via official \(region.displayName) (\(region.ssoHost)) SSO (2FA supported)"
                            )
                    )
                    .font(CarbonTheme.Typography.bodySm)
                    .foregroundStyle(CarbonTheme.onSurfaceVariant)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, CarbonTheme.Spacing.pageMargin)
                .padding(.vertical, CarbonTheme.Spacing.sm)
                .background(CarbonTheme.surfaceContainerLow)

                GarminCNWebViewRepresentable(
                    targetURL: targetURL,
                    canvasBackgroundColor: selectedChannel.canvasBackgroundColor(isDark: isDark),
                    onTicketDetected: { ticket in
                        capturedNotice = tr(
                            "已捕获授权票据，正在换取令牌...",
                            "Captured service ticket, exchanging OAuth token..."
                        )
                        onCapturedTicket(ticket)
                    }
                )
                .background(Color(uiColor: selectedChannel.canvasBackgroundColor(isDark: isDark)))
            }
            .navigationTitle(tr("登录 \(region.ssoHost)", "Sign in · \(region.ssoHost)"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(tr("取消", "Cancel")) {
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
                if urlStr.contains("mobile.integration.garmin.") {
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
