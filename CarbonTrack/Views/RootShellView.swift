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
                        DucatiTopAccentLine(isSyncing: store.isSyncing)

                        CarbonTopHeader(
                            avatarImageData: store.snapshot.userAvatarData,
                            avatarText: store.snapshot.userInitial,
                            userName: store.isConnectedToGarminCN ? store.snapshot.userFullName : nil,
                            userLevel: store.snapshot.userLevel,
                            title: headerTitle,
                            syncSubtitle: store.headerSyncSubtitle,
                            isLiveSynced: store.isConnectedToGarminCN && !store.snapshot.isDemoData,
                            isSyncing: store.isSyncing,
                            deviceLabel: store.snapshot.deviceShortLabel,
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
        .onGeometryChange(for: CGSize.self) { proxy in
            proxy.size
        } action: { newSize in
            if newSize.width > 0, newSize.height > 0 {
                containerSize = newSize
            }
        }
        .environment(\.carbonAdaptiveLayout, layout)
        .sheet(isPresented: $store.isShowingSyncSheet) {
            GarminCNSyncSheet(store: store)
                .preferredColorScheme(store.appearanceMode.preferredColorScheme)
        }
        .preferredColorScheme(store.appearanceMode.preferredColorScheme)
        #if DEBUG
        .onAppear {
            let args = ProcessInfo.processInfo.arguments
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
        case .today: "今日概览"
        case .activities: "运动记录"
        case .trends: "体能趋势"
        case .hub: "训练计划"
        }
    }

    private func popRoute() {
        if !navigationPath.isEmpty {
            navigationPath.removeLast()
        }
    }
}
