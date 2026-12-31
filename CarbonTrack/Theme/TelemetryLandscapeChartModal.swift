import SwiftUI
import UIKit

// MARK: - WindowScene Landscape Orientation Coordinator (`requestGeometryUpdate` + Fallback)

final class CarbonAppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        CarbonOrientationCoordinator.shared.supportedOrientations
    }
}

final class CarbonOrientationCoordinator {
    static let shared = CarbonOrientationCoordinator()

    private(set) var supportedOrientations: UIInterfaceOrientationMask = .allButUpsideDown
    private var isFullscreenLandscapeActive = false
    private var wasPortraitBeforeExpand = true
    private var restoreTask: Task<Void, Never>?

    private init() {}

    /// Rotates the active `UIWindowScene` into landscape. Calls `onFallbackNeeded` only if the window manager denies rotation (e.g. Split View).
    func enterLandscape(onFallbackNeeded: @escaping @MainActor () -> Void = {}) {
        restoreTask?.cancel()
        restoreTask = nil
        isFullscreenLandscapeActive = true

        let activeScenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .filter { $0.activationState == .foregroundActive || $0.activationState == .foregroundInactive }

        if let primaryScene = activeScenes.first {
            wasPortraitBeforeExpand = primaryScene.interfaceOrientation.isPortrait || primaryScene.interfaceOrientation == .unknown
        } else {
            wasPortraitBeforeExpand = true
        }

        supportedOrientations = .landscape
        notifyOrientationUpdate(in: activeScenes)

        guard !activeScenes.isEmpty else {
            onFallbackNeeded()
            return
        }

        for scene in activeScenes {
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight)) { _ in
                Task { @MainActor in
                    onFallbackNeeded()
                }
            }
        }
    }

    /// Restores the `UIWindowScene` back to portrait (if entered from portrait) and then unlocks normal orientation mask.
    func exitLandscape() {
        isFullscreenLandscapeActive = false
        restoreTask?.cancel()

        let activeScenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }

        if wasPortraitBeforeExpand {
            supportedOrientations = .portrait
            notifyOrientationUpdate(in: activeScenes)
            for scene in activeScenes {
                scene.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait)) { _ in }
            }
            restoreTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(420))
                guard let self, !Task.isCancelled, !self.isFullscreenLandscapeActive else { return }
                self.supportedOrientations = .allButUpsideDown
                let currentScenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
                self.notifyOrientationUpdate(in: currentScenes)
            }
        } else {
            supportedOrientations = .allButUpsideDown
            notifyOrientationUpdate(in: activeScenes)
        }
    }

    private func notifyOrientationUpdate(in scenes: [UIWindowScene]) {
        for scene in scenes {
            for window in scene.windows {
                window.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
                window.rootViewController?.presentedViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
            }
        }
    }
}

// MARK: - Top-Right Curve Expand Trigger Button (`[⤢]`)

struct TelemetryChartExpandButton: View {
    var accessibilityTitle: String = tr("横屏大屏查看曲线", "View curve in fullscreen landscape")
    let action: () -> Void

    var body: some View {
        Button {
            CarbonHaptics.tapLight()
            action()
        } label: {
            Image(systemName: "arrow.up.left.and.arrow.down.right")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(CarbonTheme.onSurface)
                .frame(width: 28, height: 28)
                .background(CarbonTheme.surfaceContainerHigh, in: Circle())
                .overlay {
                    Circle()
                        .strokeBorder(CarbonTheme.outlineVariant, lineWidth: 1)
                }
                .contentShape(Circle())
        }
        .buttonStyle(CarbonPressableStyle(pressedScale: 0.91, hapticOnTap: false))
        .accessibilityLabel(accessibilityTitle)
    }
}

// MARK: - Fullscreen Landscape Curve Specification

struct TelemetryLandscapeChartSpec: Identifiable {
    struct StatItem: Identifiable, Sendable {
        let id: String
        let label: String
        let value: String
        let color: Color

        init(label: String, value: String, color: Color = CarbonTheme.onSurface) {
            self.id = "\(label)-\(value)"
            self.label = label
            self.value = value
            self.color = color
        }
    }

    struct LegendItem: Identifiable, Sendable {
        let id: String
        let text: String
        let color: Color

        init(_ text: String, color: Color) {
            self.id = text
            self.text = text
            self.color = color
        }
    }

    struct SeriesPreset: Identifiable, Sendable {
        let id: String
        let chipTitle: String
        let summaryBadge: String?
        let series: [TelemetryCurveCanvas.Series]
        let xAxisLabels: [String]
        var highlightBandRange: ClosedRange<Double>? = nil
        var highlightBandColor: Color = CarbonTheme.secondary
        var legends: [LegendItem] = []
    }

    enum Mode {
        case series(presets: [SeriesPreset], initialPresetID: String)
        case dateTrend(
            points: [MetricTrendPoint],
            primaryColor: Color,
            secondaryColor: Color,
            showPointMarkers: Bool,
            legends: [LegendItem]
        )
        case metricHistory(
            metric: HomeMetricKind,
            initialRange: MetricTimeRange,
            initialYear: Int?
        )
    }

    let id: String
    let title: String
    let subtitle: String
    let sfSymbol: String
    let accentColor: Color
    let mode: Mode
    var stats: [StatItem] = []
}

// MARK: - Fullscreen Landscape Telemetry Cockpit (Zero-Thrash 120Hz GPU Overlay)

struct TelemetryLandscapeChartModal: View {
    let spec: TelemetryLandscapeChartSpec
    var store: CarbonTrackStore? = nil
    var onDismiss: (() -> Void)? = nil

    @Environment(\.dismiss) private var envDismiss
    @State private var selectedPresetID: String = ""
    @State private var activeRange: MetricTimeRange = .today
    @State private var activeYear: Int? = nil
    @State private var lockedSafeInsets: EdgeInsets? = nil
    @Namespace private var pillNamespace

    init(
        spec: TelemetryLandscapeChartSpec,
        store: CarbonTrackStore? = nil,
        onDismiss: (() -> Void)? = nil
    ) {
        self.spec = spec
        self.store = store
        self.onDismiss = onDismiss
        switch spec.mode {
        case .series(_, let initialID):
            _selectedPresetID = State(initialValue: initialID)
        case .dateTrend:
            break
        case .metricHistory(_, let initialRange, let initialYear):
            _activeRange = State(initialValue: initialRange)
            _activeYear = State(initialValue: initialYear)
        }
    }

    private func closeCockpit() {
        if let onDismiss {
            onDismiss()
        } else {
            envDismiss()
        }
    }

    var body: some View {
        GeometryReader { safeProxy in
            let currentSafe = safeProxy.safeAreaInsets
            let effectiveSafe = lockedSafeInsets ?? currentSafe

            GeometryReader { fullGeo in
                let isPortraitWindow = fullGeo.size.height > fullGeo.size.width
                let stageWidth = isPortraitWindow ? fullGeo.size.height : fullGeo.size.width
                let stageHeight = isPortraitWindow ? fullGeo.size.width : fullGeo.size.height
                // When rotated +90° clockwise in a portrait window:
                // - Landscape leading edge aligns with physical TOP (Dynamic Island / notch)
                // - Landscape trailing edge aligns with physical BOTTOM (Home Indicator)
                let leadingInset: CGFloat = isPortraitWindow
                    ? max(22, effectiveSafe.top + 4)
                    : max(22, effectiveSafe.leading + 4)
                let trailingInset: CGFloat = isPortraitWindow
                    ? max(22, effectiveSafe.bottom + 6)
                    : max(22, effectiveSafe.trailing + 4)
                let bottomInset: CGFloat = isPortraitWindow
                    ? 12
                    : max(12, effectiveSafe.bottom)

                cockpitBody(
                    leadingInset: leadingInset,
                    trailingInset: trailingInset,
                    bottomInset: bottomInset
                )
                .frame(width: stageWidth, height: stageHeight)
                .rotationEffect(isPortraitWindow ? .degrees(90) : .zero)
                .position(x: fullGeo.size.width * 0.5, y: fullGeo.size.height * 0.5)
            }
            .ignoresSafeArea()
            .onAppear {
                if lockedSafeInsets == nil {
                    lockedSafeInsets = currentSafe
                }
            }
        }
        .background(CarbonTheme.surface.ignoresSafeArea())
        .compositingGroup()
        .persistentSystemOverlays(.hidden)
        .task(id: metricHistoryTaskKey) {
            guard case .metricHistory(let metric, _, _) = spec.mode,
                  let store,
                  activeRange != .today
            else { return }
            let yr = activeRange == .oneYear ? activeYear : nil
            await store.ensureTrendLoaded(metric: metric, range: activeRange, year: yr)
        }
    }

    private var metricHistoryTaskKey: String {
        guard case .metricHistory(let metric, _, _) = spec.mode else { return "static" }
        let yr = activeRange == .oneYear ? (activeYear.map(String.init) ?? "rolling") : "rolling"
        return "\(metric.rawValue)-\(activeRange.rawValue)-\(yr)"
    }

    private func cockpitBody(
        leadingInset: CGFloat,
        trailingInset: CGFloat,
        bottomInset: CGFloat
    ) -> some View {
        VStack(spacing: 0) {
            CarbonTopAccentLine(isSyncing: isMetricHistoryLoading)

            topHudHeader
                .padding(.leading, leadingInset)
                .padding(.trailing, trailingInset)
                .padding(.top, 12)
                .padding(.bottom, 8)

            chartStage
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.leading, leadingInset)
                .padding(.trailing, trailingInset)

            bottomTelemetryStrip
                .padding(.leading, leadingInset)
                .padding(.trailing, trailingInset)
                .padding(.top, 8)
                .padding(.bottom, bottomInset)
        }
        .background(CarbonTheme.surface)
    }

    // MARK: - Top HUD Bar (Title + Preset/Range Switcher + Collapse Button)

    private var topHudHeader: some View {
        HStack(spacing: 10) {
            HStack(spacing: 7) {
                Image(systemName: resolvedSymbol)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(resolvedAccentColor)
                Text(resolvedTitle)
                    .font(CarbonTheme.Typography.titleMd)
                    .foregroundStyle(CarbonTheme.onSurface)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .layoutPriority(1)

                if !resolvedSubtitle.isEmpty {
                    Text(resolvedSubtitle)
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(CarbonTheme.onSurfaceVariant)
                        .lineLimit(1)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(CarbonTheme.surfaceContainerHigh, in: Capsule())
                }
            }

            Spacer(minLength: 6)

            centerControlBar

            Button {
                CarbonHaptics.tapLight()
                closeCockpit()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.down.right.and.arrow.up.left")
                        .font(.system(size: 11, weight: .bold))
                    Text(tr("退出横屏", "Exit"))
                        .font(.system(size: 11.5, weight: .bold))
                }
                .foregroundStyle(CarbonTheme.onSurface)
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(CarbonTheme.surfaceContainerHigh, in: Capsule())
                .overlay {
                    Capsule()
                        .strokeBorder(CarbonTheme.outlineVariant, lineWidth: 1)
                }
            }
            .buttonStyle(CarbonPressableStyle(pressedScale: 0.94, hapticOnTap: false))
            .accessibilityLabel(tr("退出横屏返回竖屏", "Exit landscape fullscreen"))
        }
    }

    @ViewBuilder
    private var centerControlBar: some View {
        switch spec.mode {
        case .series(let presets, _):
            if presets.count >= 2 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        ForEach(presets) { preset in
                            let isChosen = activeSeriesPreset?.id == preset.id
                            Button {
                                guard selectedPresetID != preset.id else { return }
                                CarbonHaptics.selection()
                                withAnimation(CarbonTheme.Motion.stateChange) {
                                    selectedPresetID = preset.id
                                }
                            } label: {
                                Text(preset.chipTitle)
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(isChosen ? CarbonTheme.onPrimary : CarbonTheme.onSurfaceVariant)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background {
                                        if isChosen {
                                            Capsule()
                                                .fill(CarbonTheme.primary)
                                                .matchedGeometryEffect(id: "landscapePresetPill", in: pillNamespace)
                                        } else {
                                            Capsule()
                                                .fill(CarbonTheme.surfaceContainerHigh)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxWidth: 340)
            }

        case .dateTrend:
            EmptyView()

        case .metricHistory(let metric, _, _):
            let ranges = Self.supportedCurveRanges(for: metric)
            HStack(spacing: 3) {
                ForEach(ranges) { range in
                    let isSelected = activeRange == range
                    Button {
                        guard activeRange != range else { return }
                        CarbonHaptics.selection()
                        withAnimation(CarbonTheme.Motion.stateChange) {
                            activeRange = range
                        }
                    } label: {
                        Text(range.title)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(isSelected ? CarbonTheme.onPrimary : CarbonTheme.onSurfaceVariant)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background {
                                if isSelected {
                                    Capsule()
                                        .fill(CarbonTheme.primary)
                                        .matchedGeometryEffect(id: "landscapeRangePill", in: pillNamespace)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .background(CarbonTheme.surfaceContainer, in: Capsule())
            .overlay {
                Capsule().strokeBorder(CarbonTheme.outlineVariant, lineWidth: 1)
            }
        }
    }

    // MARK: - Main Full-Width Chart Stage

    @ViewBuilder
    private var chartStage: some View {
        switch spec.mode {
        case .series:
            if let preset = activeSeriesPreset {
                TelemetryCurveCanvas(
                    series: preset.series,
                    showHorizontalGrid: true,
                    xAxisLabels: preset.xAxisLabels,
                    highlightBandRange: preset.highlightBandRange,
                    highlightBandColor: preset.highlightBandColor,
                    enableScrubbing: true,
                    animateInitialReveal: false
                )
                .id(preset.id)
            }

        case .dateTrend(let points, let primaryColor, let secondaryColor, let showMarkers, _):
            MetricDateTrendCanvas(
                points: points,
                primaryColor: primaryColor,
                secondaryColor: secondaryColor,
                showPointMarkers: showMarkers,
                animateInitialReveal: false
            )

        case .metricHistory(let metric, _, _):
            metricHistoryChartStage(metric: metric)
        }
    }

    @ViewBuilder
    private func metricHistoryChartStage(metric: HomeMetricKind) -> some View {
        if let store {
            let snap = store.snapshot
            if activeRange == .today {
                let intraday = Self.makeTodayIntradayConfig(metric: metric, store: store)
                TelemetryCurveCanvas(
                    series: intraday.series,
                    showHorizontalGrid: true,
                    xAxisLabels: intraday.xAxisLabels,
                    enableScrubbing: true,
                    animateInitialReveal: false
                )
                .id("today-\(metric.rawValue)")
            } else {
                let yr = activeRange == .oneYear ? activeYear : nil
                if let dataset = store.cachedTrend(metric: metric, range: activeRange, year: yr),
                   !dataset.points.isEmpty
                {
                    MetricDateTrendCanvas(
                        points: dataset.points,
                        primaryColor: Self.primaryColor(for: metric),
                        secondaryColor: Self.secondaryColor(for: metric),
                        showPointMarkers: dataset.points.count <= 16,
                        animateInitialReveal: false
                    )
                    .id("\(metricHistoryTaskKey)-\(dataset.points.count)")
                } else if store.isTrendLoading(metric: metric, range: activeRange, year: yr) {
                    VStack(spacing: 8) {
                        ProgressView().tint(CarbonTheme.primary)
                        Text(tr("正在加载横屏历史曲线...", "Loading historical curve..."))
                            .font(CarbonTheme.Typography.bodySm)
                            .foregroundStyle(CarbonTheme.onSurfaceVariant)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(CarbonTheme.surfaceContainerLowest, in: RoundedRectangle(cornerRadius: CarbonTheme.Radius.md))
                } else {
                    let demo = DemoTelemetryData.makeDemoTrendDataset(metric: metric, range: activeRange, snapshot: snap)
                    if snap.isDemoData && !demo.points.isEmpty {
                        MetricDateTrendCanvas(
                            points: demo.points,
                            primaryColor: Self.primaryColor(for: metric),
                            secondaryColor: Self.secondaryColor(for: metric),
                            showPointMarkers: demo.points.count <= 16,
                            animateInitialReveal: false
                        )
                    } else {
                        Text(tr("当前区间暂无采样数据", "No samples in selected window"))
                            .font(CarbonTheme.Typography.bodySm)
                            .foregroundStyle(CarbonTheme.onSurfaceVariant)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(CarbonTheme.surfaceContainerLowest, in: RoundedRectangle(cornerRadius: CarbonTheme.Radius.md))
                    }
                }
            }
        }
    }

    // MARK: - Bottom Legends & Key Metrics Strip

    private var bottomTelemetryStrip: some View {
        let legends = resolvedLegends
        let stats = resolvedStats

        return HStack(spacing: 14) {
            if !legends.isEmpty {
                HStack(spacing: 12) {
                    ForEach(legends) { item in
                        Text(item.text)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(item.color)
                            .lineLimit(1)
                    }
                }
            } else {
                Text(tr("按住曲线左右滑动可逐点取数", "Press and drag along the curve to inspect samples"))
                    .font(.system(size: 11.5))
                    .foregroundStyle(CarbonTheme.onSurfaceVariant)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            HStack(spacing: 14) {
                ForEach(stats.prefix(4)) { item in
                    HStack(spacing: 5) {
                        Text(item.label)
                            .font(.system(size: 11))
                            .foregroundStyle(CarbonTheme.onSurfaceVariant)
                        Text(item.value)
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(item.color)
                    }
                    .lineLimit(1)
                }
            }
        }
    }

    // MARK: - Resolved Dynamic Metadata

    private var activeSeriesPreset: TelemetryLandscapeChartSpec.SeriesPreset? {
        guard case .series(let presets, _) = spec.mode else { return nil }
        return presets.first(where: { $0.id == selectedPresetID }) ?? presets.first
    }

    private var isMetricHistoryLoading: Bool {
        guard case .metricHistory(let metric, _, _) = spec.mode,
              let store,
              activeRange != .today
        else { return false }
        return store.isTrendLoading(metric: metric, range: activeRange, year: activeRange == .oneYear ? activeYear : nil)
    }

    private var resolvedSymbol: String {
        if case .metricHistory(let metric, _, _) = spec.mode {
            return metric.sfSymbol
        }
        return spec.sfSymbol
    }

    private var resolvedAccentColor: Color {
        if case .metricHistory(let metric, _, _) = spec.mode {
            return Self.primaryColor(for: metric)
        }
        return spec.accentColor
    }

    private var resolvedTitle: String {
        guard case .metricHistory(let metric, _, _) = spec.mode else {
            return spec.title
        }
        if activeRange == .today {
            return Self.todayCurveTitle(for: metric)
        }
        let win = MetricDateWindow.resolve(range: activeRange, year: activeRange == .oneYear ? activeYear : nil)
        return tr("\(win.displayTitle)\(metric.title)曲线", "\(win.displayTitle) \(metric.title)")
    }

    private var resolvedSubtitle: String {
        if let badge = activeSeriesPreset?.summaryBadge, !badge.isEmpty {
            return badge
        }
        if case .metricHistory(let metric, _, _) = spec.mode, let store {
            if activeRange == .today {
                return Self.makeTodayIntradayConfig(metric: metric, store: store).badgeText
            }
            return tl(store.snapshot.shortDateText)
        }
        return spec.subtitle
    }

    private var resolvedLegends: [TelemetryLandscapeChartSpec.LegendItem] {
        switch spec.mode {
        case .series:
            return activeSeriesPreset?.legends ?? []
        case .dateTrend(_, _, _, _, let legends):
            return legends
        case .metricHistory(let metric, _, _):
            guard let store else { return [] }
            if activeRange == .today {
                return Self.makeTodayIntradayConfig(metric: metric, store: store).legends
            }
            let yr = activeRange == .oneYear ? activeYear : nil
            guard let ds = store.cachedTrend(metric: metric, range: activeRange, year: yr) else { return [] }
            var items = [TelemetryLandscapeChartSpec.LegendItem(tl(ds.primaryLegend), color: Self.primaryColor(for: metric))]
            if let sec = ds.secondaryLegend {
                items.append(TelemetryLandscapeChartSpec.LegendItem(tl(sec), color: Self.secondaryColor(for: metric)))
            }
            return items
        }
    }

    private var resolvedStats: [TelemetryLandscapeChartSpec.StatItem] {
        guard case .metricHistory(let metric, _, _) = spec.mode, let store else {
            return spec.stats
        }
        if activeRange == .today {
            return Self.makeTodayIntradayConfig(metric: metric, store: store).stats
        }
        let yr = activeRange == .oneYear ? activeYear : nil
        guard let ds = store.cachedTrend(metric: metric, range: activeRange, year: yr) else {
            return []
        }
        return [
            .init(label: tl(ds.averageLabel), value: tl(ds.averageValue), color: Self.primaryColor(for: metric)),
            .init(label: tl(ds.highLabel), value: tl(ds.highValue), color: CarbonTheme.onSurface),
            .init(label: tl(ds.lowLabel), value: tl(ds.lowValue), color: CarbonTheme.secondary),
            .init(label: tl(ds.extraLabel), value: tl(ds.extraValue), color: CarbonTheme.tertiary),
        ]
    }

    // MARK: - Domain Curve Helpers (Testable Pure Value Mappers)

    nonisolated static func supportedCurveRanges(for metric: HomeMetricKind) -> [MetricTimeRange] {
        switch metric {
        case .heartRate, .stress, .bodyBattery, .spo2:
            MetricTimeRange.allCases
        case .calories, .weight, .steps, .sleep, .fitnessAge, .trainingLoad, .hydration:
            MetricTimeRange.allCases.filter { $0 != .today }
        }
    }

    nonisolated static func todayCurveTitle(for metric: HomeMetricKind) -> String {
        switch metric {
        case .heartRate: tr("今日连续心率", "Continuous HR")
        case .stress: tr("今日连续压力", "Continuous Stress")
        case .bodyBattery: tr("今日电量充放曲线", "Body Battery Curve")
        case .spo2: tr("今日连续呼吸与血氧", "Respiration & SpO2")
        default: tr("今日\(metric.title)曲线", "Today \(metric.title)")
        }
    }

    struct IntradayCurveConfig {
        let badgeText: String
        let series: [TelemetryCurveCanvas.Series]
        let xAxisLabels: [String]
        let legends: [TelemetryLandscapeChartSpec.LegendItem]
        let stats: [TelemetryLandscapeChartSpec.StatItem]
    }

    static func makeTodayIntradayConfig(metric: HomeMetricKind, store: CarbonTrackStore) -> IntradayCurveConfig {
        let snap = store.snapshot
        switch metric {
        case .heartRate:
            let ble = store.bleHeartRate
            let isBLELive = ble.isStreamingLive
            let freshness = snap.heartRate.freshnessState(isDemo: snap.isDemoData)
            let hrClock = snap.heartRate.latestSampleTimeText ?? tr("上次", "Last")
            let badge: String = if isBLELive, let liveBPM = ble.liveBPM {
                tr("蓝牙实时 \(liveBPM) bpm", "BLE Live \(liveBPM) bpm")
            } else {
                switch freshness {
                case .liveRecent: tr("当前 \(snap.heartRate.currentBPM) bpm", "Now \(snap.heartRate.currentBPM) bpm")
                case .offWrist: tr("静息 \(snap.heartRate.restingBPM) · 未佩戴", "RHR \(snap.heartRate.restingBPM) · Off-Wrist")
                case .awaitingWatchUpload: tr("静息 \(snap.heartRate.restingBPM) (\(hrClock) 为 \(snap.heartRate.currentBPM))", "RHR \(snap.heartRate.restingBPM) (\(snap.heartRate.currentBPM) @ \(hrClock))")
                }
            }
            return IntradayCurveConfig(
                badgeText: badge,
                series: [
                    .init(
                        values: snap.heartRate.series.isEmpty ? [56, 64, 77, 68] : snap.heartRate.series,
                        color: CarbonTheme.hr,
                        lineWidth: 2.5,
                        unitSuffix: "bpm",
                        showAreaFill: true
                    ),
                ],
                xAxisLabels: snap.heartRate.xAxisLabels,
                legends: [.init(tr("● 今日连续心率 (bpm)", "● Continuous HR (bpm)"), color: CarbonTheme.hr)],
                stats: [
                    .init(label: tr("今日静息", "Resting"), value: "\(snap.heartRate.restingBPM) bpm", color: CarbonTheme.onSurface),
                    .init(label: tr("7天均值", "7D Avg"), value: "\(snap.heartRate.sevenDayRestingAvgBPM) bpm", color: CarbonTheme.secondary),
                    .init(label: tr("今日峰值", "Peak"), value: "\(snap.heartRate.peakBPM) bpm", color: CarbonTheme.hr),
                ]
            )

        case .stress:
            return IntradayCurveConfig(
                badgeText: tr("均压 \(snap.stress.averageScore)", "Avg \(snap.stress.averageScore)"),
                series: [
                    .init(
                        values: snap.stress.stressSeries.isEmpty ? [18, 22, 19, 25] : snap.stress.stressSeries,
                        color: CarbonTheme.tertiary,
                        lineWidth: 2.4,
                        unitSuffix: tr("压力", "Stress"),
                        showAreaFill: true
                    ),
                ],
                xAxisLabels: snap.stress.xAxisLabels,
                legends: [.init(tr("● 今日连续压力 (0–100)", "● Continuous Stress (0–100)"), color: CarbonTheme.tertiary)],
                stats: [
                    .init(label: tr("平均压力", "Avg Stress"), value: "\(snap.stress.averageScore)", color: CarbonTheme.tertiary),
                    .init(label: tr("放松时长", "Rest"), value: snap.stress.restDurationText, color: CarbonTheme.secondary),
                ]
            )

        case .bodyBattery:
            return IntradayCurveConfig(
                badgeText: tr("当前 \(snap.bodyBattery.currentScore) / 100", "Now \(snap.bodyBattery.currentScore) / 100"),
                series: [
                    .init(
                        values: snap.stress.bodyBatterySeries.isEmpty ? [42, 74, 68] : snap.stress.bodyBatterySeries,
                        color: CarbonTheme.secondary,
                        lineWidth: 2.5,
                        unitSuffix: tr("电量", "BB"),
                        showAreaFill: true
                    ),
                ],
                xAxisLabels: snap.stress.xAxisLabels,
                legends: [.init(tr("● 身体电量充放曲线", "● Body Battery Curve"), color: CarbonTheme.secondary)],
                stats: [
                    .init(label: tr("睡眠充能", "Charged"), value: "+\(snap.bodyBattery.sleepCharge)", color: CarbonTheme.secondary),
                    .init(label: tr("日间消耗", "Drained"), value: "-\(abs(snap.bodyBattery.activityDrain))", color: CarbonTheme.tertiary),
                    .init(label: tr("今日最高", "High"), value: "\(snap.bodyBattery.highestScore)", color: CarbonTheme.onSurface),
                ]
            )

        case .spo2:
            return IntradayCurveConfig(
                badgeText: tr("平均 \(snap.spo2Respiration.averageSpO2)%", "Avg \(snap.spo2Respiration.averageSpO2)%"),
                series: [
                    .init(
                        values: snap.spo2Respiration.respirationSeries,
                        color: CarbonTheme.secondary,
                        lineWidth: 2.4,
                        unitSuffix: tr("次/分", "brpm"),
                        showAreaFill: true
                    ),
                ],
                xAxisLabels: snap.spo2Respiration.xAxisLabels,
                legends: [.init(tr("● 连续呼吸频率 (次/分)", "● Respiration Rate (brpm)"), color: CarbonTheme.secondary)],
                stats: [
                    .init(label: tr("睡眠血氧", "Sleep SpO2"), value: "\(snap.spo2Respiration.sleepSpO2)%", color: CarbonTheme.secondary),
                    .init(label: tr("最低血氧", "Lowest"), value: "\(snap.spo2Respiration.lowestSpO2)%", color: CarbonTheme.tertiary),
                    .init(label: tr("睡眠呼吸", "Sleep Resp."), value: String(format: tr("%.1f 次/分", "%.1f brpm"), snap.spo2Respiration.sleepRespiration), color: CarbonTheme.onSurface),
                ]
            )

        default:
            return IntradayCurveConfig(badgeText: "", series: [], xAxisLabels: [], legends: [], stats: [])
        }
    }

    static func primaryColor(for metric: HomeMetricKind) -> Color {
        switch metric {
        case .heartRate: CarbonTheme.hr
        case .calories: CarbonTheme.primary
        case .stress: CarbonTheme.tertiary
        case .weight: CarbonTheme.primary
        case .steps: CarbonTheme.primary
        case .bodyBattery: CarbonTheme.secondary
        case .sleep: CarbonTheme.sleep
        case .fitnessAge: CarbonTheme.secondary
        case .trainingLoad: CarbonTheme.primary
        case .spo2: CarbonTheme.secondary
        case .hydration: CarbonTheme.secondary
        }
    }

    static func secondaryColor(for metric: HomeMetricKind) -> Color {
        switch metric {
        case .heartRate: CarbonTheme.primary
        case .calories: CarbonTheme.secondary
        case .stress: CarbonTheme.hr
        case .weight: CarbonTheme.secondary
        case .steps: CarbonTheme.secondary
        case .bodyBattery: CarbonTheme.outline
        case .sleep: CarbonTheme.secondary
        case .fitnessAge: CarbonTheme.primary
        case .trainingLoad: CarbonTheme.secondary
        case .spo2: CarbonTheme.tertiary
        case .hydration: CarbonTheme.primary
        }
    }
}
