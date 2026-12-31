import SwiftUI

struct RootShellView: View {
    @Bindable var store: CarbonTrackStore
    @State private var selectedTab: CarbonTab = .today
    @State private var navigationPath: [TelemetryRoute] = []
    @State private var containerSize: CGSize = CGSize(width: 393, height: 852)

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    private var adaptiveLayout: CarbonAdaptiveLayout {
        CarbonAdaptiveLayout(
            containerSize: containerSize,
            isHorizontalRegular: horizontalSizeClass == .regular,
            isVerticalCompact: verticalSizeClass == .compact
        )
    }

    var body: some View {
        let layout = adaptiveLayout
        let isLandscapeCockpitActive = store.activeLandscapeChartSpec != nil

        ZStack {
            NavigationStack(path: $navigationPath) {
                ZStack(alignment: .bottom) {
                    CarbonTheme.surface
                        .ignoresSafeArea()

                    HStack(spacing: 0) {
                        if layout.usesSideNavigationRail {
                            CarbonSideRail(
                                selectedTab: $selectedTab,
                                onTapAccount: { store.isShowingSyncSheet = true }
                            )
                            .transition(.move(edge: .leading).combined(with: .opacity))
                        }

                        VStack(spacing: 0) {
                            CarbonTopAccentLine(isSyncing: store.isSyncing)

                            CarbonTopHeader(
                                avatarImageData: store.snapshot.userAvatarData,
                                avatarText: store.snapshot.userInitial,
                                userName: store.isConnectedToGarminCN ? store.snapshot.userFullName : nil,
                                userLevel: store.snapshot.userLevel,
                                title: headerTitle,
                                syncSubtitle: store.headerSyncSubtitle,
                                isLiveSynced: store.isConnectedToGarminCN && !store.snapshot.isDemoData,
                                isSyncing: store.isSyncing,
                                deviceLabel: CarbonTelemetryTranslator.localize(store.snapshot.deviceShortLabel),
                                languageMode: store.languageMode,
                                resolvedLanguage: store.resolvedLanguage,
                                onSelectLanguageMode: { mode in
                                    store.setLanguageMode(mode)
                                },
                                onTapAccount: {
                                    store.isShowingSyncSheet = true
                                },
                                onTapDevice: {
                                    if store.isConnectedToGarminCN {
                                        Task { await store.syncNow() }
                                    } else {
                                        store.isShowingSyncSheet = true
                                    }
                                }
                            )

                            ZStack {
                                switch selectedTab {
                                case .today:
                                    MyDayView(
                                        store: store,
                                        onNavigate: { route in navigationPath.append(route) }
                                    )
                                    .transition(.opacity.combined(with: .scale(scale: 0.986)))
                                case .activities:
                                    ActivitiesListView(
                                        store: store,
                                        onNavigate: { route in navigationPath.append(route) }
                                    )
                                    .transition(.opacity.combined(with: .scale(scale: 0.986)))
                                case .trends:
                                    HealthTrendsView(
                                        store: store,
                                        onNavigate: { route in navigationPath.append(route) }
                                    )
                                    .transition(.opacity.combined(with: .scale(scale: 0.986)))
                                case .hub:
                                    TrainingHubView(
                                        store: store,
                                        onNavigate: { route in navigationPath.append(route) }
                                    )
                                    .transition(.opacity.combined(with: .scale(scale: 0.986)))
                                }
                            }
                            .animation(CarbonTheme.Motion.surfaceEnter, value: selectedTab)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .overlay(alignment: .top) {
                                ZStack(alignment: .top) {
                                    if let feedback = store.actionFeedbackBanner {
                                        HStack(spacing: 8) {
                                            Image(systemName: "checkmark.seal.fill")
                                                .font(.system(size: 13, weight: .semibold))
                                                .foregroundStyle(CarbonTheme.secondary)
                                            Text(feedback)
                                                .font(CarbonTheme.Typography.labelSm)
                                                .foregroundStyle(CarbonTheme.onSurface)
                                                .lineLimit(1)
                                        }
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 9)
                                        .background(.ultraThinMaterial, in: Capsule())
                                        .background(CarbonTheme.surfaceContainerHigh.opacity(0.85), in: Capsule())
                                        .overlay {
                                            Capsule().strokeBorder(CarbonTheme.secondary.opacity(0.55), lineWidth: 1)
                                        }
                                        .shadow(color: Color.black.opacity(0.22), radius: 14, y: 6)
                                        .padding(.top, 10)
                                        .padding(.horizontal, 16)
                                        .transition(.move(edge: .top).combined(with: .opacity))
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .top)
                                .allowsHitTesting(false)
                                .animation(CarbonTheme.Motion.stateChange, value: store.actionFeedbackBanner)
                                .zIndex(50)
                            }
                        }
                    }

                    if !layout.usesSideNavigationRail {
                        CarbonBottomNav(selectedTab: $selectedTab)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .animation(CarbonTheme.Motion.stateChange, value: layout.usesSideNavigationRail)
                .ignoresSafeArea(edges: .bottom)
                .toolbar(.hidden, for: .navigationBar)
                .enableNativeInteractivePop()
                .navigationDestination(for: TelemetryRoute.self) { route in
                    Group {
                        switch route {
                        case .dailyTelemetry:
                            DailyTelemetryView(
                                store: store,
                                selectedTab: $selectedTab,
                                onBack: { popRoute() },
                                onPopToRoot: { navigationPath.removeAll() }
                            )
                        case .metricHistory(let metric):
                            MetricHistoryDetailView(
                                store: store,
                                metric: metric,
                                selectedTab: $selectedTab,
                                onBack: { popRoute() },
                                onPopToRoot: { navigationPath.removeAll() }
                            )
                        case .runDetail(let activityID):
                            ActivityDetailView(
                                store: store,
                                activityID: activityID,
                                selectedTab: $selectedTab,
                                onBack: { popRoute() },
                                onPopToRoot: { navigationPath.removeAll() }
                            )
                        case .strengthDetail(let activityID):
                            StrengthDetailView(
                                store: store,
                                activityID: activityID,
                                selectedTab: $selectedTab,
                                onBack: { popRoute() },
                                onPopToRoot: { navigationPath.removeAll() }
                            )
                        }
                    }
                    .enableNativeInteractivePop()
                }
            }
            .allowsHitTesting(!isLandscapeCockpitActive)
            .accessibilityHidden(isLandscapeCockpitActive)

            if let chartSpec = store.activeLandscapeChartSpec {
                TelemetryLandscapeChartModal(
                    spec: chartSpec,
                    store: store,
                    onDismiss: { store.dismissLandscapeChart() }
                )
                .id(chartSpec.id)
                .zIndex(200)
                .transition(
                    .asymmetric(
                        insertion: .opacity.combined(with: .scale(scale: 0.955)),
                        removal: .opacity.combined(with: .scale(scale: 0.965))
                    )
                )
            }
        }
        .statusBarHidden(isLandscapeCockpitActive)
        .onGeometryChange(for: CGSize.self) { proxy in
            proxy.size
        } action: { newSize in
            if newSize.width > 0, newSize.height > 0 {
                containerSize = newSize
            }
        }
        .id(store.resolvedLanguage)
        .environment(\.carbonAdaptiveLayout, layout)
        .environment(\.carbonLanguage, store.resolvedLanguage)
        .environment(\.locale, store.resolvedLanguage.locale)
        .sheet(isPresented: $store.isShowingSyncSheet) {
            GarminCNSyncSheet(store: store)
                .preferredColorScheme(store.appearanceMode.preferredColorScheme)
                .environment(\.locale, store.resolvedLanguage.locale)
        }
        .preferredColorScheme(store.appearanceMode.preferredColorScheme)
        #if DEBUG
        .onAppear {
            let args = ProcessInfo.processInfo.arguments
            if let tabArg = args.first(where: { $0.hasPrefix("--initial-tab=") }),
               let tab = CarbonTab(rawValue: String(tabArg.dropFirst("--initial-tab=".count)))
            {
                selectedTab = tab
            }
            if args.contains("--preview-auth-authorizing")
                || args.contains("--preview-auth-succeeded")
                || args.contains("--preview-sso-web")
            {
                store.isShowingSyncSheet = true
            }
        }
        #endif
    }

    private var headerTitle: String {
        switch selectedTab {
        case .today: tr("今日概览", "My Day")
        case .activities: tr("运动记录", "Activities")
        case .trends: tr("体能趋势", "Trends")
        case .hub: tr("训练计划", "Training")
        }
    }

    private func popRoute() {
        if !navigationPath.isEmpty {
            navigationPath.removeLast()
        }
    }
}
