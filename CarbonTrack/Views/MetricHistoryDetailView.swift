import SwiftUI

/// Universal Multi-Range (`今日 / 7天 / 1个月 / 3个月 / 6个月 / 1年 + 年份切换`) Historical Trend & Deep Today Breakdown View
/// for all Home Overview metrics (`心率`, `热量消耗`, `压力`, `体重`, `步数`, `身体电量`, `睡眠分数`, `身体年龄`, `训练负荷`, `血氧`, `饮水`).
struct MetricHistoryDetailView: View {
    let store: CarbonTrackStore
    let metric: HomeMetricKind
    @Binding var selectedTab: CarbonTab
    let onBack: () -> Void
    let onPopToRoot: () -> Void

    @Environment(\.carbonAdaptiveLayout) private var layout
    @State private var selectedRange: MetricTimeRange = .today
    @State private var selectedYear: Int? = nil
    @State private var isShowingWeightSheet = false
    @State private var isShowingWeightGoalSheet = false
    @State private var isShowingStepGoalSheet = false
    @Namespace private var rangeNamespace
    @Namespace private var yearNamespace

    private var snap: TelemetrySnapshot { store.snapshot }

    private var currentYear: Int {
        Calendar(identifier: .gregorian).component(.year, from: Date())
    }

    private var effectiveYear: Int? {
        selectedRange == .oneYear ? selectedYear : nil
    }

    private var activeWindow: MetricDateWindow {
        MetricDateWindow.resolve(range: selectedRange, year: effectiveYear)
    }

    private var quickYears: [Int] {
        var years = MetricDateWindow.availableYears(count: 5)
        if let y = selectedYear, !years.contains(y) {
            years.append(y)
            years.sort(by: >)
        }
        return years
    }

    private var queryTaskID: String {
        "\(metric.rawValue)-\(selectedRange.rawValue)-\(effectiveYear.map(String.init) ?? "rolling")"
    }

    private var currentDataset: MetricTrendDataset? {
        store.cachedTrend(metric: metric, range: selectedRange, year: effectiveYear)
    }

    private var currentCacheEntry: CachedTrendEntry? {
        store.cachedTrendEntry(metric: metric, range: selectedRange, year: effectiveYear)
    }

    private var isLoading: Bool {
        store.isTrendLoading(metric: metric, range: selectedRange, year: effectiveYear)
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            CarbonTheme.surface
                .ignoresSafeArea()

            VStack(spacing: 0) {
                CarbonTopAccentLine(isSyncing: isLoading || store.isSyncing)

                CarbonDetailHeader(
                    title: tr("\(metric.title)详情", metric.title),
                    subtitle: tr("\(snap.shortDateText) · 支持 今日至 1年 及按年切换", "\(tl(snap.shortDateText)) · Today to 1Y · By Year"),
                    onBack: onBack
                ) {
                    if metric == .weight {
                        HStack(spacing: 6) {
                            Button {
                                CarbonHaptics.tapLight()
                                isShowingWeightGoalSheet = true
                            } label: {
                                HStack(spacing: 3) {
                                    Image(systemName: "target")
                                        .font(.system(size: 11, weight: .bold))
                                    Text(tr("设目标", "Goal"))
                                        .font(.system(size: 11.5, weight: .bold))
                                }
                                .foregroundStyle(CarbonTheme.onSurface)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 6)
                                .background(CarbonTheme.surfaceContainerHigh, in: Capsule())
                                .overlay {
                                    Capsule().strokeBorder(CarbonTheme.outlineVariant, lineWidth: 1)
                                }
                            }
                            .buttonStyle(CarbonPressableStyle())

                            Button {
                                CarbonHaptics.tapLight()
                                isShowingWeightSheet = true
                            } label: {
                                HStack(spacing: 3) {
                                    Image(systemName: "plus")
                                        .font(.system(size: 11, weight: .heavy))
                                    Text(tr("记体重", "Log"))
                                        .font(.system(size: 11.5, weight: .bold))
                                }
                                .foregroundStyle(CarbonTheme.onPrimary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(CarbonTheme.primary, in: Capsule())
                            }
                            .buttonStyle(CarbonPressableStyle())
                        }
                    } else if metric == .steps {
                        Button {
                            CarbonHaptics.tapLight()
                            isShowingStepGoalSheet = true
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "target")
                                    .font(.system(size: 11.5, weight: .bold))
                                Text(tr("设目标", "Set Goal"))
                                    .font(.system(size: 12, weight: .bold))
                            }
                            .foregroundStyle(CarbonTheme.onPrimary)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(CarbonTheme.primary, in: Capsule())
                        }
                        .buttonStyle(CarbonPressableStyle())
                    } else {
                        Text(snap.deviceModelCode)
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .foregroundStyle(CarbonTheme.onSurfaceVariant)
                            .padding(.horizontal, CarbonTheme.Spacing.sm)
                            .padding(.vertical, CarbonTheme.Spacing.xs)
                            .background(CarbonTheme.surfaceContainerHigh, in: Capsule())
                            .overlay {
                                Capsule().strokeBorder(CarbonTheme.outlineVariant, lineWidth: 1)
                            }
                    }
                }

                ScrollView {
                    VStack(alignment: .leading, spacing: CarbonTheme.Spacing.section) {
                        VStack(spacing: CarbonTheme.Spacing.sm) {
                            timeRangeSelectorBar
                            if selectedRange == .oneYear {
                                yearSwitcherBar
                                    .transition(.move(edge: .top).combined(with: .opacity))
                            }
                        }
                        .frame(maxWidth: layout.isDuoExpanded ? 640 : .infinity)
                        .frame(maxWidth: .infinity)
                        .carbonStagger(0)

                        if selectedRange == .today {
                            if layout.isDuoExpanded,
                               let dataset = currentDataset, dataset.points.count >= 2,
                               metric == .weight || metric == .fitnessAge
                            {
                                HStack(alignment: .top, spacing: layout.paneGutter) {
                                    todayBreakdownSection
                                        .frame(maxWidth: .infinity, alignment: .top)
                                        .carbonStagger(1)
                                    periodStatsGrid(dataset)
                                        .frame(maxWidth: .infinity, alignment: .top)
                                        .carbonStagger(2)
                                }
                            } else {
                                todayBreakdownSection
                                    .carbonStagger(1)

                                if let dataset = currentDataset, dataset.points.count >= 2,
                                   metric == .weight || metric == .fitnessAge
                                {
                                    periodStatsGrid(dataset)
                                        .carbonStagger(2)
                                }
                            }
                        } else if layout.isDuoExpanded {
                            HStack(alignment: .top, spacing: layout.paneGutter) {
                                VStack(alignment: .leading, spacing: CarbonTheme.Spacing.section) {
                                    trendChartCard
                                        .carbonStagger(1)

                                    if let dataset = currentDataset {
                                        periodStatsGrid(dataset)
                                            .carbonStagger(2)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .top)

                                VStack(alignment: .leading, spacing: CarbonTheme.Spacing.section) {
                                    if activeWindow.includesToday {
                                        todayBreakdownSection
                                            .carbonStagger(3)
                                    }

                                    if let dataset = currentDataset, !dataset.points.isEmpty {
                                        recentRecordsCard(dataset)
                                            .carbonStagger(4)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .top)
                            }
                        } else {
                            trendChartCard
                                .carbonStagger(1)

                            if let dataset = currentDataset {
                                periodStatsGrid(dataset)
                                    .carbonStagger(2)
                            }

                            if activeWindow.includesToday {
                                todayBreakdownSection
                                    .carbonStagger(3)
                            }

                            if let dataset = currentDataset, !dataset.points.isEmpty {
                                recentRecordsCard(dataset)
                                    .carbonStagger(4)
                            }
                        }
                    }
                    .frame(maxWidth: layout.readableContentMaxWidth)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, layout.horizontalPadding)
                    .padding(.top, CarbonTheme.Spacing.lg)
                    .padding(.bottom, layout.isVerticalCompact ? 28 : 84)
                }
                .refreshable {
                    if selectedRange == .today {
                        await store.syncNow()
                    } else {
                        await store.ensureTrendLoaded(
                            metric: metric,
                            range: selectedRange,
                            year: effectiveYear,
                            forceRefresh: true
                        )
                    }
                }
            }

            if !layout.isVerticalCompact {
                CarbonBottomNav(
                    selectedTab: Binding(
                        get: { .today },
                        set: { newTab in
                            selectedTab = newTab
                            onPopToRoot()
                        }
                    )
                )
            }
        }
        .ignoresSafeArea(edges: .bottom)
        .toolbar(.hidden, for: .navigationBar)
        .task(id: queryTaskID) {
            await store.ensureTrendLoaded(metric: metric, range: selectedRange, year: effectiveYear)
        }
        .sheet(isPresented: $isShowingWeightSheet) {
            QuickWeightEntrySheet(
                store: store,
                initialWeightKg: snap.bodyComposition.weightKg ?? 75.0,
                referenceWeightKg: snap.bodyComposition.weightKg,
                referenceBMI: snap.bodyComposition.bmi
            )
            .presentationDetents([.height(440)])
            .presentationDragIndicator(.visible)
            .presentationCornerRadius(28)
        }
        .sheet(isPresented: $isShowingWeightGoalSheet) {
            WeightGoalEditorSheet(
                store: store,
                currentWeightKg: snap.bodyComposition.weightKg,
                currentGoalKg: snap.bodyComposition.goalWeightKg,
                referenceBMI: snap.bodyComposition.bmi
            )
            .presentationDetents([.height(470)])
            .presentationDragIndicator(.visible)
            .presentationCornerRadius(28)
        }
        .sheet(isPresented: $isShowingStepGoalSheet) {
            StepGoalEditorSheet(
                store: store,
                currentGoal: snap.steps.dailyGoal
            )
            .presentationDetents([.height(380)])
            .presentationDragIndicator(.visible)
            .presentationCornerRadius(28)
        }
    }

    private func openMetricLandscape(range: MetricTimeRange) {
        store.presentLandscapeChart(
            TelemetryLandscapeChartSpec(
                id: "metric-\(metric.rawValue)-\(range.rawValue)",
                title: tr("\(metric.title)曲线", "\(metric.title) Curve"),
                subtitle: tl(snap.shortDateText),
                sfSymbol: metric.sfSymbol,
                accentColor: primaryColorForMetric,
                mode: .metricHistory(
                    metric: metric,
                    initialRange: range,
                    initialYear: range == .oneYear ? effectiveYear : nil
                )
            )
        )
    }

    // MARK: - Sliding 6-Window Time Range Selector (`今日 / 7天 / 1个月 / 3个月 / 6个月 / 1年`)

    private var timeRangeSelectorBar: some View {
        HStack(spacing: 4) {
            ForEach(MetricTimeRange.allCases) { range in
                let isSelected = selectedRange == range
                Button {
                    guard selectedRange != range else { return }
                    CarbonHaptics.selection()
                    withAnimation(CarbonTheme.Motion.stateChange) {
                        selectedRange = range
                    }
                } label: {
                    Text(range.title)
                        .font(CarbonTheme.Typography.labelSm)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .foregroundStyle(isSelected ? CarbonTheme.onPrimary : CarbonTheme.onSurfaceVariant)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background {
                            if isSelected {
                                Capsule()
                                    .fill(CarbonTheme.primary)
                                    .matchedGeometryEffect(id: "activeRangePill", in: rangeNamespace)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(CarbonPressableStyle(pressedScale: 0.95, hapticOnTap: false))
            }
        }
        .padding(4)
        .background(CarbonTheme.surfaceContainer, in: Capsule())
        .overlay {
            Capsule().strokeBorder(CarbonTheme.outlineVariant, lineWidth: 1)
        }
    }

    // MARK: - Annual Year Switcher (`<  近1年 | 2026 | 2025 | 2024 | 2023  >`)

    private var yearSwitcherBar: some View {
        let minAllowedYear = 2018
        let canStepBack = (selectedYear ?? currentYear) > minAllowedYear
        let canStepForward = selectedYear != nil

        return HStack(spacing: 6) {
            Button {
                guard canStepBack else { return }
                CarbonHaptics.selection()
                withAnimation(CarbonTheme.Motion.stateChange) {
                    if let cur = selectedYear {
                        selectedYear = max(minAllowedYear, cur - 1)
                    } else {
                        selectedYear = currentYear - 1
                    }
                }
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(canStepBack ? CarbonTheme.onSurface : CarbonTheme.onSurfaceVariant.opacity(0.35))
                    .frame(width: 30, height: 30)
                    .background(CarbonTheme.surfaceContainerHigh, in: Circle())
            }
            .buttonStyle(.plain)
            .disabled(!canStepBack)
            .accessibilityLabel(tr("上一年", "Previous Year"))

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    yearPill(label: tr("近1年", "Past Year"), year: nil)
                    ForEach(quickYears, id: \.self) { yr in
                        yearPill(label: tr("\(yr)年", "\(yr)"), year: yr)
                    }
                }
                .padding(.horizontal, 2)
            }

            Button {
                guard canStepForward else { return }
                CarbonHaptics.selection()
                withAnimation(CarbonTheme.Motion.stateChange) {
                    if let cur = selectedYear {
                        if cur >= currentYear {
                            selectedYear = nil
                        } else {
                            selectedYear = cur + 1
                        }
                    }
                }
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(canStepForward ? CarbonTheme.onSurface : CarbonTheme.onSurfaceVariant.opacity(0.35))
                    .frame(width: 30, height: 30)
                    .background(CarbonTheme.surfaceContainerHigh, in: Circle())
            }
            .buttonStyle(.plain)
            .disabled(!canStepForward)
            .accessibilityLabel(tr("下一年", "Next Year"))
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 5)
        .background(CarbonTheme.surfaceContainer, in: Capsule())
        .overlay {
            Capsule().strokeBorder(CarbonTheme.outlineVariant, lineWidth: 1)
        }
    }

    private func yearPill(label: String, year: Int?) -> some View {
        let isSelected = selectedYear == year
        let isCached = store.cachedTrendEntry(metric: metric, range: .oneYear, year: year) != nil
        return Button {
            guard selectedYear != year else { return }
            CarbonHaptics.selection()
            withAnimation(CarbonTheme.Motion.stateChange) {
                selectedYear = year
            }
        } label: {
            HStack(spacing: 4) {
                Text(label)
                    .font(Font(UIFont.monospacedSystemFont(ofSize: 11.5, weight: .semibold)))
                if isCached && !isSelected {
                    Circle()
                        .fill(CarbonTheme.secondary)
                        .frame(width: 4.5, height: 4.5)
                }
            }
            .foregroundStyle(isSelected ? CarbonTheme.onPrimary : CarbonTheme.onSurfaceVariant)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background {
                if isSelected {
                    Capsule()
                        .fill(CarbonTheme.primary)
                        .matchedGeometryEffect(id: "activeYearPill", in: yearNamespace)
                } else {
                    Capsule()
                        .fill(CarbonTheme.surfaceContainerHigh)
                }
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: - Multi-Range Interactive Trend Chart Card

    private var cacheStatusBadgeText: String? {
        if snap.isDemoData { return nil }
        if isLoading && currentDataset != nil {
            return tr("后台更新中", "Updating")
        }
        guard let entry = currentCacheEntry else { return nil }
        if entry.isImmutableHistory {
            return store.iCloudStatus.isCloudEnabled ? tr("iCloud 永久缓存", "iCloud Archived") : tr("历史永久缓存", "Archived")
        }
        if store.iCloudStatus.isCloudEnabled {
            return tr("iCloud 已缓存", "iCloud Cached")
        }
        return tr("本地高速缓存", "Cached")
    }

    private var trendChartCard: some View {
        VStack(alignment: .leading, spacing: CarbonTheme.Spacing.md) {
            HStack(alignment: .center, spacing: 6) {
                HStack(spacing: CarbonTheme.Spacing.sm) {
                    Image(systemName: metric.sfSymbol)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(primaryColorForMetric)
                    Text(tr("\(activeWindow.displayTitle)变化曲线", "\(activeWindow.displayTitle) Trend"))
                        .font(CarbonTheme.Typography.titleMd)
                        .foregroundStyle(CarbonTheme.onSurface)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                .layoutPriority(1)
                Spacer(minLength: 4)
                if let badge = cacheStatusBadgeText {
                    HStack(spacing: 4) {
                        Image(systemName: store.iCloudStatus.isCloudEnabled ? "icloud.fill" : "bolt.horizontal.fill")
                            .font(.system(size: 9.5, weight: .bold))
                        Text(badge)
                            .font(.system(size: 10, weight: .semibold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(CarbonTheme.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(CarbonTheme.secondary.opacity(0.14), in: Capsule())
                } else {
                    Text(tr("滑动取数", "Drag to scrub"))
                        .font(.system(size: 11))
                        .foregroundStyle(CarbonTheme.onSurfaceVariant)
                        .lineLimit(1)
                }
                if let dataset = currentDataset, !dataset.points.isEmpty {
                    TelemetryChartExpandButton(accessibilityTitle: tr("横屏查看\(activeWindow.displayTitle)\(metric.title)曲线", "Expand \(activeWindow.displayTitle) \(metric.title) Chart")) {
                        openMetricLandscape(range: selectedRange)
                    }
                }
            }

            if let dataset = currentDataset, !dataset.points.isEmpty {
                MetricDateTrendCanvas(
                    points: dataset.points,
                    primaryColor: primaryColorForMetric,
                    secondaryColor: secondaryColorForMetric,
                    showPointMarkers: dataset.points.count <= 14
                )
                .id("\(queryTaskID)-\(dataset.points.count)")
                .frame(height: 192)

                HStack {
                    Text(tl(dataset.primaryLegend))
                        .font(CarbonTheme.Typography.bodySm)
                        .foregroundStyle(primaryColorForMetric)
                    Spacer()
                    if let sec = dataset.secondaryLegend {
                        Text(tl(sec))
                            .font(CarbonTheme.Typography.bodySm)
                            .foregroundStyle(secondaryColorForMetric)
                    }
                }
            } else if isLoading {
                VStack(spacing: CarbonTheme.Spacing.sm) {
                    ProgressView()
                        .tint(CarbonTheme.primary)
                    Text(tr("正在拉取\(store.activeGarminRegion.displayName)\(activeWindow.displayTitle)数据并写入缓存...", "Fetching \(activeWindow.displayTitle) from \(store.activeGarminRegion.displayName)..."))
                        .font(CarbonTheme.Typography.bodySm)
                        .foregroundStyle(CarbonTheme.onSurfaceVariant)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 176)
                .background(CarbonTheme.surfaceContainerLowest, in: RoundedRectangle(cornerRadius: CarbonTheme.Radius.md))
            } else {
                Text(tr("\(activeWindow.displayTitle)暂无历史采样记录", "No historical samples for \(activeWindow.displayTitle)"))
                    .font(CarbonTheme.Typography.bodySm)
                    .foregroundStyle(CarbonTheme.onSurfaceVariant)
                    .frame(maxWidth: .infinity)
                    .frame(height: 140)
                    .background(CarbonTheme.surfaceContainerLowest, in: RoundedRectangle(cornerRadius: CarbonTheme.Radius.md))
            }
        }
        .carbonCard(topAccent: primaryColorForMetric)
    }

    // MARK: - 2x2 Period Summary Stats

    private func periodStatsGrid(_ dataset: MetricTrendDataset) -> some View {
        let cols = [
            GridItem(.flexible(), spacing: CarbonTheme.Spacing.sm),
            GridItem(.flexible(), spacing: CarbonTheme.Spacing.sm),
        ]
        return LazyVGrid(columns: cols, spacing: CarbonTheme.Spacing.sm) {
            statBox(label: tl(dataset.averageLabel), value: tl(dataset.averageValue), tint: primaryColorForMetric)
            statBox(label: tl(dataset.highLabel), value: tl(dataset.highValue), tint: CarbonTheme.onSurface)
            statBox(label: tl(dataset.lowLabel), value: tl(dataset.lowValue), tint: CarbonTheme.secondary)
            statBox(label: tl(dataset.extraLabel), value: tl(dataset.extraValue), tint: CarbonTheme.tertiary)
        }
    }

    private func statBox(label: String, value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(CarbonTheme.Typography.bodySm)
                .foregroundStyle(CarbonTheme.onSurfaceVariant)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            Text(value)
                .font(CarbonTheme.Typography.monoTitleMd)
                .monospacedDigit()
                .contentTransition(.numericText())
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .carbonCard(padding: CarbonTheme.Spacing.md)
    }

    // MARK: - Today's Intraday / Factor Breakdown per Metric

    @ViewBuilder
    private var todayBreakdownSection: some View {
        switch metric {
        case .heartRate:
            let ble = store.bleHeartRate
            let isBLELive = ble.isStreamingLive
            let hrFreshness = snap.heartRate.freshnessState(isDemo: snap.isDemoData)
            let hrClock = snap.heartRate.latestSampleTimeText ?? tr("上次", "Prev")
            let hrRightBadge: String = if isBLELive, let liveBPM = ble.liveBPM {
                tr("● 蓝牙实时 \(liveBPM) bpm", "● Live BLE \(liveBPM) bpm")
            } else {
                switch hrFreshness {
                case .liveRecent: tr("当前 \(snap.heartRate.currentBPM) bpm", "Now \(snap.heartRate.currentBPM) bpm")
                case .offWrist: tr("静息 \(snap.heartRate.restingBPM) · 未佩戴", "RHR \(snap.heartRate.restingBPM) · Off Wrist")
                case .awaitingWatchUpload: tr("静息 \(snap.heartRate.restingBPM) (\(hrClock) 为 \(snap.heartRate.currentBPM))", "RHR \(snap.heartRate.restingBPM) (\(hrClock): \(snap.heartRate.currentBPM))")
                }
            }
            VStack(alignment: .leading, spacing: CarbonTheme.Spacing.md) {
                HStack(spacing: 8) {
                    Text(tr("今日连续心率", "Continuous HR"))
                        .font(CarbonTheme.Typography.titleMd)
                        .foregroundStyle(CarbonTheme.onSurface)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .layoutPriority(1)
                    Spacer(minLength: 4)
                    Text(hrRightBadge)
                        .font(CarbonTheme.Typography.monoSm)
                        .contentTransition(.numericText())
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .foregroundStyle(
                            isBLELive
                                ? CarbonTheme.secondary
                                : (hrFreshness == .liveRecent ? CarbonTheme.hr : CarbonTheme.tertiary)
                        )
                    TelemetryChartExpandButton(accessibilityTitle: tr("横屏查看今日连续心率", "Expand Today Continuous HR")) {
                        openMetricLandscape(range: .today)
                    }
                }
                TelemetryCurveCanvas(
                    series: [
                        .init(
                            values: snap.heartRate.series.isEmpty ? [56, 64, 77, 68] : snap.heartRate.series,
                            color: CarbonTheme.hr,
                            lineWidth: 2.5,
                            unitSuffix: "bpm",
                            showAreaFill: true
                        )
                    ],
                    showHorizontalGrid: true,
                    xAxisLabels: snap.heartRate.xAxisLabels,
                    enableScrubbing: true
                )
                .frame(height: 142)

                HStack {
                    miniMetric(tr("今日静息", "Today RHR"), "\(snap.heartRate.restingBPM) bpm")
                    miniMetric(tr("7天静息均值", "7D Avg RHR"), "\(snap.heartRate.sevenDayRestingAvgBPM) bpm")
                    miniMetric(tr("今日峰值", "Today Peak"), "\(snap.heartRate.peakBPM) bpm")
                }
            }
            .carbonCard()

        case .calories:
            VStack(alignment: .leading, spacing: CarbonTheme.Spacing.md) {
                HStack(spacing: 8) {
                    Text(tr("今日能量消耗构成", "Energy Breakdown"))
                        .font(CarbonTheme.Typography.titleMd)
                        .foregroundStyle(CarbonTheme.onSurface)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .layoutPriority(1)
                    Spacer(minLength: 4)
                    Text("\(snap.calories.formattedTotal) kcal")
                        .font(CarbonTheme.Typography.monoSm)
                        .lineLimit(1)
                        .foregroundStyle(CarbonTheme.secondary)
                }
                AnimatedSegmentedBar(
                    segments: [
                        .init(id: "act", weight: max(15, Double(snap.calories.activeKcal)), color: CarbonTheme.primary),
                        .init(id: "bmr", weight: max(100, Double(snap.calories.bmrKcal)), color: CarbonTheme.secondary),
                    ],
                    height: 12,
                    interSegmentSpacing: 3
                )
                HStack {
                    miniMetric(tr("运动消耗", "Active Burn"), "\(snap.calories.activeKcal) kcal")
                    miniMetric(tr("静息基础代谢", "Resting BMR"), "\(snap.calories.bmrKcal) kcal")
                    miniMetric(tr("运动占比", "Active Share"), "\(Int((snap.calories.activeFraction * 100).rounded()))%")
                }
            }
            .carbonCard()

        case .stress:
            VStack(alignment: .leading, spacing: CarbonTheme.Spacing.md) {
                HStack(spacing: 8) {
                    Text(tr("今日连续压力", "Continuous Stress"))
                        .font(CarbonTheme.Typography.titleMd)
                        .foregroundStyle(CarbonTheme.onSurface)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .layoutPriority(1)
                    Spacer(minLength: 4)
                    Text(tr("均压 \(snap.stress.averageScore)", "Avg \(snap.stress.averageScore)"))
                        .font(CarbonTheme.Typography.monoSm)
                        .lineLimit(1)
                        .foregroundStyle(CarbonTheme.tertiary)
                    TelemetryChartExpandButton(accessibilityTitle: tr("横屏查看今日连续压力", "Expand Today Continuous Stress")) {
                        openMetricLandscape(range: .today)
                    }
                }
                TelemetryCurveCanvas(
                    series: [
                        .init(
                            values: snap.stress.stressSeries.isEmpty ? [18, 22, 19, 25] : snap.stress.stressSeries,
                            color: CarbonTheme.tertiary,
                            lineWidth: 2.3,
                            unitSuffix: tr("压力", "Stress"),
                            showAreaFill: true
                        )
                    ],
                    showHorizontalGrid: true,
                    xAxisLabels: snap.stress.xAxisLabels,
                    enableScrubbing: true
                )
                .frame(height: 134)

                Text(snap.stress.fourTierSummaryText)
                    .font(CarbonTheme.Typography.bodySm)
                    .monospacedDigit()
                    .foregroundStyle(CarbonTheme.onSurfaceVariant)
            }
            .carbonCard()

        case .weight:
            VStack(alignment: .leading, spacing: CarbonTheme.Spacing.md) {
                HStack(spacing: 8) {
                    Text(tr("身体成分快照", "Body Composition"))
                        .font(CarbonTheme.Typography.titleMd)
                        .foregroundStyle(CarbonTheme.onSurface)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .layoutPriority(1)
                    Spacer(minLength: 4)
                    Button {
                        CarbonHaptics.tapLight()
                        isShowingWeightGoalSheet = true
                    } label: {
                        Label(
                            snap.bodyComposition.goalWeightKg == nil ? tr("设定目标体重", "Set Goal") : tr("调整目标", "Edit Goal"),
                            systemImage: "target"
                        )
                        .font(CarbonTheme.Typography.labelSm)
                        .foregroundStyle(CarbonTheme.secondary)
                    }
                    .buttonStyle(.plain)
                }
                HStack {
                    miniMetric(tr("当前体重", "Current"), snap.bodyComposition.weightValueText)
                    miniMetric(
                        tr("目标体重", "Goal"),
                        snap.bodyComposition.goalWeightKg.map { String(format: "%.1f kg", $0) } ?? tr("未设定", "Not set")
                    )
                    miniMetric(tr("BMI 指数", "BMI"), snap.bodyComposition.bmiValueText)
                    miniMetric(tr("较上次变化", "Change"), snap.bodyComposition.deltaText)
                }
            }
            .carbonCard()

        case .steps:
            VStack(alignment: .leading, spacing: CarbonTheme.Spacing.md) {
                HStack(spacing: 8) {
                    Text(tr("今日达标进度与指标", "Step Goal & Activity"))
                        .font(CarbonTheme.Typography.titleMd)
                        .foregroundStyle(CarbonTheme.onSurface)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .layoutPriority(1)
                    Spacer(minLength: 4)
                    Text("\(snap.steps.formattedSteps) / \(snap.steps.formattedGoal)")
                        .font(CarbonTheme.Typography.monoSm)
                        .lineLimit(1)
                        .foregroundStyle(CarbonTheme.primary)
                }
                AnimatedSegmentedBar(
                    segments: [
                        .init(id: "done", weight: max(0.03, snap.steps.goalProgress), color: CarbonTheme.primary),
                        .init(id: "rem", weight: max(0.0, 1.0 - snap.steps.goalProgress), color: CarbonTheme.surfaceContainerHighest),
                    ],
                    height: 10
                )
                HStack {
                    miniMetric(tr("估算距离", "Est. Distance"), String(format: "%.2f km", snap.steps.distanceKm))
                    miniMetric(tr("气压爬楼", "Floors"), tr("\(snap.steps.floorsClimbed) 层", "\(snap.steps.floorsClimbed) flrs"))
                    miniMetric(tr("强度活动", "Intensity"), tr("\(snap.steps.intensityMinutes) 分钟", "\(snap.steps.intensityMinutes) min"))
                }

                HStack {
                    HStack(spacing: 6) {
                        Image(systemName: "target")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(CarbonTheme.primary)
                        Text(tr("每日步数目标：\(snap.steps.formattedGoal) 步", "Daily Goal: \(snap.steps.formattedGoal) steps"))
                            .font(CarbonTheme.Typography.bodySm)
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                            .foregroundStyle(CarbonTheme.onSurfaceVariant)
                    }
                    Spacer()
                    Button {
                        CarbonHaptics.tapLight()
                        isShowingStepGoalSheet = true
                    } label: {
                        Text(tr("调整目标", "Edit Goal"))
                            .font(CarbonTheme.Typography.labelSm)
                            .foregroundStyle(CarbonTheme.primary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(CarbonTheme.surfaceContainerHigh, in: Capsule())
                    }
                    .buttonStyle(CarbonPressableStyle())
                }
                .padding(.top, 2)
            }
            .carbonCard()

        case .bodyBattery:
            VStack(alignment: .leading, spacing: CarbonTheme.Spacing.md) {
                HStack(spacing: 8) {
                    Text(tr("今日电量充放曲线", "Body Battery Curve"))
                        .font(CarbonTheme.Typography.titleMd)
                        .foregroundStyle(CarbonTheme.onSurface)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .layoutPriority(1)
                    Spacer(minLength: 4)
                    Text(tr("当前 \(snap.bodyBattery.currentScore) / 100", "Now \(snap.bodyBattery.currentScore) / 100"))
                        .font(CarbonTheme.Typography.monoSm)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .foregroundStyle(CarbonTheme.secondary)
                    TelemetryChartExpandButton(accessibilityTitle: tr("横屏查看今日电量充放曲线", "Expand Today Body Battery Curve")) {
                        openMetricLandscape(range: .today)
                    }
                }
                TelemetryCurveCanvas(
                    series: [
                        .init(
                            values: snap.stress.bodyBatterySeries.isEmpty ? [42, 74, 68] : snap.stress.bodyBatterySeries,
                            color: CarbonTheme.secondary,
                            lineWidth: 2.5,
                            unitSuffix: tr("电量", "BB"),
                            showAreaFill: true
                        )
                    ],
                    showHorizontalGrid: true,
                    xAxisLabels: snap.stress.xAxisLabels,
                    enableScrubbing: true
                )
                .frame(height: 134)

                HStack {
                    miniMetric(tr("睡眠充能", "Sleep Charge"), "+\(snap.bodyBattery.sleepCharge)")
                    miniMetric(tr("日间消耗", "Daily Drain"), "-\(abs(snap.bodyBattery.activityDrain))")
                    miniMetric(tr("今日最高", "Today High"), "\(snap.bodyBattery.highestScore)")
                }

                if !snap.bodyBattery.factorEvents.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(tr("电量充放事件归因", "Body Battery Factors"))
                            .font(CarbonTheme.Typography.labelSm)
                            .foregroundStyle(CarbonTheme.onSurfaceVariant)
                        ForEach(snap.bodyBattery.factorEvents) { ev in
                            HStack {
                                Text(tl(ev.timeText))
                                    .font(CarbonTheme.Typography.monoSm)
                                    .foregroundStyle(CarbonTheme.onSurfaceVariant)
                                Text(tl(ev.title))
                                    .font(CarbonTheme.Typography.bodySm)
                                    .foregroundStyle(CarbonTheme.onSurface)
                                Spacer()
                                let pos = ev.deltaScore >= 0
                                Text("\(pos ? "+" : "")\(ev.deltaScore)")
                                    .font(CarbonTheme.Typography.monoSm)
                                    .foregroundStyle(pos ? CarbonTheme.secondary : CarbonTheme.tertiary)
                            }
                        }
                    }
                    .padding(.top, 4)
                }
            }
            .carbonCard()

        case .sleep:
            VStack(alignment: .leading, spacing: CarbonTheme.Spacing.md) {
                HStack(spacing: 8) {
                    Text(tr("昨晚睡眠分期与睡眠教练", "Sleep Stages & Coach"))
                        .font(CarbonTheme.Typography.titleMd)
                        .foregroundStyle(CarbonTheme.onSurface)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .layoutPriority(1)
                    Spacer(minLength: 4)
                    Text("\(snap.sleep.bedtimeText) – \(snap.sleep.wakeTimeText)")
                        .font(CarbonTheme.Typography.monoSm)
                        .lineLimit(1)
                        .foregroundStyle(CarbonTheme.sleep)
                }

                SleepHypnogramView(stages: snap.sleep.stages)
                    .frame(height: 68)

                HStack {
                    miniMetric(tr("深睡", "Deep"), snap.sleep.deepDurationText)
                    miniMetric(tr("浅睡", "Light"), snap.sleep.lightDurationText)
                    miniMetric("REM", snap.sleep.remDurationText)
                    miniMetric(tr("昨晚 HRV", "Night HRV"), "\(snap.hrv.lastNightAvgMs) ms")
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(tr("今晚睡眠教练建议：\(snap.sleep.coach.recommendedDurationText)", "Sleep Coach: \(snap.sleep.coach.recommendedDurationText)"))
                            .font(CarbonTheme.Typography.labelSm)
                            .foregroundStyle(CarbonTheme.sleep)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                        Spacer(minLength: 4)
                        if snap.sleep.coach.sleepDebtMinutes > 0 {
                            Text(tr("睡眠债 \(snap.sleep.coach.sleepDebtMinutes) 分钟", "Debt \(snap.sleep.coach.sleepDebtMinutes)m"))
                                .font(.system(size: 11, design: .monospaced))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .foregroundStyle(CarbonTheme.tertiary)
                        }
                    }
                    Text(tl(snap.sleep.coach.adjustmentSummary))
                        .font(CarbonTheme.Typography.bodySm)
                        .foregroundStyle(CarbonTheme.onSurfaceVariant)
                    ForEach(snap.sleep.coach.naps) { nap in
                        Text(tr("日间小睡：\(nap.startEndText) · \(nap.durationMinutes) 分钟", "Nap: \(nap.startEndText) · \(nap.durationMinutes) min"))
                            .font(CarbonTheme.Typography.monoSm)
                            .foregroundStyle(CarbonTheme.secondary)
                    }
                }
                .padding(10)
                .background(CarbonTheme.surfaceContainerHigh, in: RoundedRectangle(cornerRadius: CarbonTheme.Radius.md))
            }
            .carbonCard()

        case .fitnessAge:
            VStack(alignment: .leading, spacing: CarbonTheme.Spacing.md) {
                HStack(spacing: 8) {
                    Text(tr("体能年龄评估因子", "Fitness Age Factors"))
                        .font(CarbonTheme.Typography.titleMd)
                        .foregroundStyle(CarbonTheme.onSurface)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .layoutPriority(1)
                    Spacer(minLength: 4)
                    Text(tl(snap.fitnessAgeDetail.updatedDateText))
                        .font(CarbonTheme.Typography.bodySm)
                        .lineLimit(1)
                        .foregroundStyle(CarbonTheme.onSurfaceVariant)
                }
                HStack {
                    miniMetric(tr("身体年龄", "Fitness Age"), tr("\(snap.fitnessAgeDetail.fitnessAgeText) 岁", "\(snap.fitnessAgeDetail.fitnessAgeText) yrs"))
                    miniMetric(tr("实际年龄", "Actual Age"), snap.fitnessAgeDetail.chronologicalAge > 0 ? tr("\(snap.fitnessAgeDetail.chronologicalAge) 岁", "\(snap.fitnessAgeDetail.chronologicalAge) yrs") : "--")
                    miniMetric(tr("可达成目标", "Achievable"), tr("\(snap.fitnessAgeDetail.achievableAgeText) 岁", "\(snap.fitnessAgeDetail.achievableAgeText) yrs"))
                }
                HStack {
                    miniMetric(tr("关联 BMI", "Linked BMI"), snap.fitnessAgeDetail.bmi.map { String(format: "%.1f", $0) } ?? snap.bodyComposition.bmiValueText)
                    miniMetric(tr("静息心率基线", "Resting HR"), "\(snap.fitnessAgeDetail.rhr ?? snap.heartRate.sevenDayRestingAvgBPM) bpm")
                }
            }
            .carbonCard()

        case .trainingLoad:
            VStack(alignment: .leading, spacing: CarbonTheme.Spacing.md) {
                HStack(spacing: 8) {
                    Text(tr("短期/长期负荷与有氧结构", "Acute & Chronic Load"))
                        .font(CarbonTheme.Typography.titleMd)
                        .foregroundStyle(CarbonTheme.onSurface)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .layoutPriority(1)
                    Spacer(minLength: 4)
                    Text(tl(snap.trainingStatus.shortStatusWord))
                        .font(CarbonTheme.Typography.labelSm)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(CarbonTheme.secondary)
                }
                HStack {
                    miniMetric(tr("7日短期负荷", "7D Acute"), "\(snap.trainingStatus.sevenDayLoad)")
                    miniMetric(tr("28日长期负荷", "28D Chronic"), "\(snap.trainingStatus.chronicLoad)")
                    miniMetric(tr("ACWR 负荷比", "ACWR Ratio"), snap.trainingStatus.acwrPreciseText)
                }
                AnimatedSegmentedBar(
                    segments: [
                        .init(id: "low", weight: Double(snap.trainingStatus.lowAerobicPct), color: CarbonTheme.primary),
                        .init(id: "high", weight: Double(snap.trainingStatus.highAerobicPct), color: CarbonTheme.secondary),
                        .init(id: "ana", weight: Double(snap.trainingStatus.anaerobicPct), color: CarbonTheme.tertiary),
                    ],
                    height: 9
                )
                Text(snap.trainingStatus.balanceSummaryText)
                    .font(CarbonTheme.Typography.bodySm)
                    .foregroundStyle(CarbonTheme.onSurfaceVariant)
            }
            .carbonCard()

        case .spo2:
            VStack(alignment: .leading, spacing: CarbonTheme.Spacing.md) {
                HStack(spacing: 8) {
                    Text(tr("今日连续呼吸与血氧", "Respiration & SpO2"))
                        .font(CarbonTheme.Typography.titleMd)
                        .foregroundStyle(CarbonTheme.onSurface)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .layoutPriority(1)
                    Spacer(minLength: 4)
                    Text(tr("平均 \(snap.spo2Respiration.averageSpO2)%", "Avg \(snap.spo2Respiration.averageSpO2)%"))
                        .font(CarbonTheme.Typography.monoSm)
                        .lineLimit(1)
                        .foregroundStyle(CarbonTheme.secondary)
                    TelemetryChartExpandButton(accessibilityTitle: tr("横屏查看今日连续呼吸与血氧", "Expand Respiration & Pulse Ox")) {
                        openMetricLandscape(range: .today)
                    }
                }
                TelemetryCurveCanvas(
                    series: [
                        .init(
                            values: snap.spo2Respiration.respirationSeries,
                            color: CarbonTheme.secondary,
                            lineWidth: 2.4,
                            unitSuffix: tr("次/分", "brpm"),
                            showAreaFill: true
                        ),
                    ],
                    showHorizontalGrid: true,
                    xAxisLabels: snap.spo2Respiration.xAxisLabels,
                    enableScrubbing: true
                )
                .frame(height: 136)

                HStack {
                    miniMetric(tr("睡眠血氧", "Sleep SpO2"), "\(snap.spo2Respiration.sleepSpO2)%")
                    miniMetric(tr("最低血氧", "Low SpO2"), "\(snap.spo2Respiration.lowestSpO2)%")
                    miniMetric(tr("睡眠呼吸", "Sleep Resp"), tr(String(format: "%.1f 次/分", snap.spo2Respiration.sleepRespiration), String(format: "%.1f brpm", snap.spo2Respiration.sleepRespiration)))
                    miniMetric(tr("日间呼吸", "Awake Resp"), tr(String(format: "%.1f 次/分", snap.spo2Respiration.wakingRespiration), String(format: "%.1f brpm", snap.spo2Respiration.wakingRespiration)))
                }
            }
            .carbonCard()

        case .hydration:
            VStack(alignment: .leading, spacing: CarbonTheme.Spacing.md) {
                HStack(spacing: 8) {
                    Text(tr("今日饮水打卡与出汗估算", "Hydration & Sweat Loss"))
                        .font(CarbonTheme.Typography.titleMd)
                        .foregroundStyle(CarbonTheme.onSurface)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .layoutPriority(1)
                    Spacer(minLength: 4)
                    Text("\(snap.hydration.intakeML) / \(snap.hydration.goalML) ml")
                        .font(CarbonTheme.Typography.monoSm)
                        .lineLimit(1)
                        .foregroundStyle(CarbonTheme.secondary)
                }
                AnimatedSegmentedBar(
                    segments: [
                        .init(id: "done", weight: max(0.04, snap.hydration.progress), color: CarbonTheme.secondary),
                        .init(id: "rem", weight: max(0, 1.0 - snap.hydration.progress), color: CarbonTheme.surfaceContainerHighest),
                    ],
                    height: 10
                )
                HStack(spacing: 8) {
                    ForEach([250, 500, 750], id: \.self) { ml in
                        Button {
                            CarbonHaptics.tapLight()
                            Task { await store.logHydration(addML: ml) }
                        } label: {
                            Text("+\(ml) ml")
                                .font(CarbonTheme.Typography.monoSm)
                                .foregroundStyle(ml == 500 ? CarbonTheme.onPrimary : CarbonTheme.onSurface)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                                .background(ml == 500 ? CarbonTheme.primary : CarbonTheme.surfaceContainerHigh, in: Capsule())
                        }
                        .buttonStyle(CarbonPressableStyle())
                    }
                }
                HStack {
                    miniMetric(tr("已摄入升数", "Intake (L)"), snap.hydration.formattedIntakeLiters)
                    miniMetric(tr("目标完成度", "Progress"), "\(Int((snap.hydration.progress * 100).rounded()))%")
                    miniMetric(tr("运动汗液流失", "Est. Sweat"), "\(snap.hydration.sweatLossML) ml")
                }
            }
            .carbonCard()
        }
    }

    private func miniMetric(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(CarbonTheme.onSurfaceVariant)
                .lineLimit(1)
                .minimumScaleFactor(0.80)
            Text(value)
                .font(CarbonTheme.Typography.monoSm)
                .monospacedDigit()
                .foregroundStyle(CarbonTheme.onSurface)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Chronological Records Table (`最近明细`)

    private func recentRecordsCard(_ dataset: MetricTrendDataset) -> some View {
        let recent = Array(dataset.points.suffix(12).reversed())
        return VStack(alignment: .leading, spacing: CarbonTheme.Spacing.sm) {
            HStack {
                Text(tr("周期采样明细", "Recent Records"))
                    .font(CarbonTheme.Typography.titleMd)
                    .foregroundStyle(CarbonTheme.onSurface)
                    .lineLimit(1)
                Spacer()
                Text(tr("最近 \(recent.count) 条", "Latest \(recent.count)"))
                    .font(CarbonTheme.Typography.bodySm)
                    .lineLimit(1)
                    .foregroundStyle(CarbonTheme.onSurfaceVariant)
            }

            ForEach(recent) { pt in
                HStack {
                    Text(pt.id)
                        .font(CarbonTheme.Typography.monoSm)
                        .foregroundStyle(CarbonTheme.onSurfaceVariant)
                    Spacer()
                    Text(tl(pt.summaryText.components(separatedBy: " · ").dropFirst().joined(separator: " · ")))
                        .font(CarbonTheme.Typography.monoSm)
                        .monospacedDigit()
                        .foregroundStyle(CarbonTheme.onSurface)
                }
                .padding(.vertical, 5)
                .overlay(alignment: .bottom) {
                    Rectangle().fill(CarbonTheme.outlineVariant.opacity(0.55)).frame(height: 0.5)
                }
            }
        }
        .carbonCard()
    }

    private var primaryColorForMetric: Color {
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

    private var secondaryColorForMetric: Color {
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

// MARK: - Date-Labeled Multi-Range Interactive Trend Chart (`3D` to `1Y`)

struct MetricDateTrendCanvas: View {
    let points: [MetricTrendPoint]
    let primaryColor: Color
    let secondaryColor: Color
    var showPointMarkers: Bool = true
    var animateInitialReveal: Bool = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var revealProgress: CGFloat
    @State private var scrubIndex: Int? = nil

    init(
        points: [MetricTrendPoint],
        primaryColor: Color,
        secondaryColor: Color,
        showPointMarkers: Bool = true,
        animateInitialReveal: Bool = true
    ) {
        self.points = points
        self.primaryColor = primaryColor
        self.secondaryColor = secondaryColor
        self.showPointMarkers = showPointMarkers
        self.animateInitialReveal = animateInitialReveal
        self._revealProgress = State(initialValue: animateInitialReveal ? 0.0 : 1.0)
    }

    var body: some View {
        let allValues: [Double] = points.flatMap { pt -> [Double] in
            if let sec = pt.secondaryValue {
                return [pt.primaryValue, sec]
            }
            return [pt.primaryValue]
        }
        let rawMin = allValues.min() ?? 0
        let rawMax = allValues.max() ?? 100
        let padSpan = max(2.0, (rawMax - rawMin) * 0.16)
        let yMin = max(0, rawMin - padSpan * 0.5)
        let yMax = rawMax + padSpan * 0.5
        let ySpan = max(0.001, yMax - yMin)

        let padLeft: CGFloat = 44
        let padRight: CGFloat = 14
        let padTop: CGFloat = 14
        let padBottom: CGFloat = 24

        GeometryReader { geo in
            ZStack(alignment: .top) {
                CarbonTheme.surfaceContainerLowest
                CarbonWeaveBackground()

                // Layer 1: Static Grid + Left Y-Axis Scale + Bottom X-Axis Dates
                Canvas { context, size in
                    let plotW = max(1, size.width - padLeft - padRight)
                    let plotH = max(1, size.height - padTop - padBottom)
                    let isExpanded = size.width >= 520 || size.height >= 215
                    let vSegments = isExpanded ? 8 : 4
                    let axisFontSize: CGFloat = isExpanded ? 10.5 : 9.5

                    for idx in 1..<vSegments {
                        let x = padLeft + plotW * CGFloat(idx) / CGFloat(vSegments)
                        var vLine = Path()
                        vLine.move(to: CGPoint(x: x, y: padTop))
                        vLine.addLine(to: CGPoint(x: x, y: padTop + plotH))
                        context.stroke(
                            vLine,
                            with: .color(CarbonTheme.outlineVariant.opacity(0.75)),
                            style: StrokeStyle(lineWidth: 1, dash: [2, 4])
                        )
                    }

                    // Horizontal Y-gridlines & Left Y-Axis annotations
                    let yFractions: [Double] = isExpanded ? [0.0, 0.25, 0.5, 0.75, 1.0] : [0.0, 1.0 / 3.0, 2.0 / 3.0, 1.0]
                    for frac in yFractions {
                        let y = padTop + plotH * CGFloat(1.0 - frac)
                        var hLine = Path()
                        hLine.move(to: CGPoint(x: padLeft, y: y))
                        hLine.addLine(to: CGPoint(x: padLeft + plotW, y: y))
                        context.stroke(
                            hLine,
                            with: .color(CarbonTheme.outlineVariant),
                            style: StrokeStyle(lineWidth: 1, dash: [3, 3])
                        )
                        let tickVal = yMin + ySpan * frac
                        let tickStr = Self.formatYAxisValue(tickVal, ySpan: ySpan)
                        context.draw(
                            Text(tickStr)
                                .font(.system(size: axisFontSize, weight: .semibold, design: .monospaced))
                                .foregroundStyle(CarbonTheme.onSurfaceVariant),
                            at: CGPoint(x: padLeft - 6, y: y),
                            anchor: .trailing
                        )
                    }

                    // Bottom X-Axis date annotations aligned with plot coordinates
                    let tickIndices = Self.makeXAxisIndices(points: points, isExpanded: isExpanded)
                    for (pos, ptIdx) in tickIndices.enumerated() {
                        let xProgress = points.count <= 1 ? 0.5 : CGFloat(ptIdx) / CGFloat(points.count - 1)
                        let x = padLeft + xProgress * plotW
                        let anchor: UnitPoint = if tickIndices.count == 1 {
                            .center
                        } else if pos == 0 {
                            .leading
                        } else if pos == tickIndices.count - 1 {
                            .trailing
                        } else {
                            .center
                        }
                        context.draw(
                            Text(tl(points[ptIdx].dateLabel))
                                .font(.system(size: axisFontSize, weight: .medium, design: .monospaced))
                                .foregroundStyle(CarbonTheme.onSurfaceVariant),
                            at: CGPoint(x: x, y: size.height - 9),
                            anchor: anchor
                        )
                    }
                }

                // Layer 2: 120Hz GPU-Revealed Trend Curves & Area Fill
                Canvas { context, size in
                    guard !points.isEmpty else { return }
                    let plotW = max(1, size.width - padLeft - padRight)
                    let plotH = max(1, size.height - padTop - padBottom)

                    func pointCoord(index: Int, value: Double) -> CGPoint {
                        let xProgress = points.count == 1 ? 0.5 : CGFloat(index) / CGFloat(points.count - 1)
                        let yNorm = (value - yMin) / ySpan
                        return CGPoint(
                            x: padLeft + xProgress * plotW,
                            y: padTop + (1.0 - CGFloat(yNorm)) * plotH
                        )
                    }

                    if points.contains(where: { $0.secondaryValue != nil }) {
                        var secPath = Path()
                        var started = false
                        for (idx, pt) in points.enumerated() {
                            guard let sv = pt.secondaryValue else { continue }
                            let c = pointCoord(index: idx, value: sv)
                            if !started {
                                secPath.move(to: c)
                                started = true
                            } else {
                                secPath.addLine(to: c)
                            }
                        }
                        context.stroke(
                            secPath,
                            with: .color(secondaryColor.opacity(0.85)),
                            style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round, dash: [4, 3])
                        )
                    }

                    var primPath = Path()
                    var coords: [CGPoint] = []
                    for (idx, pt) in points.enumerated() {
                        let c = pointCoord(index: idx, value: pt.primaryValue)
                        coords.append(c)
                        if idx == 0 {
                            primPath.move(to: c)
                        } else {
                            primPath.addLine(to: c)
                        }
                    }

                    if coords.count >= 2, let first = coords.first, let last = coords.last {
                        var area = primPath
                        area.addLine(to: CGPoint(x: last.x, y: padTop + plotH))
                        area.addLine(to: CGPoint(x: first.x, y: padTop + plotH))
                        area.closeSubpath()
                        context.fill(
                            area,
                            with: .linearGradient(
                                Gradient(colors: [primaryColor.opacity(0.22), primaryColor.opacity(0.0)]),
                                startPoint: CGPoint(x: 0, y: padTop),
                                endPoint: CGPoint(x: 0, y: padTop + plotH)
                            )
                        )
                    }

                    context.stroke(
                        primPath,
                        with: .color(primaryColor),
                        style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round)
                    )

                    if showPointMarkers {
                        for c in coords {
                            let r = CGRect(x: c.x - 3, y: c.y - 3, width: 6, height: 6)
                            context.fill(Path(ellipseIn: r), with: .color(primaryColor))
                        }
                    }
                }
                .clipShape(HorizontalRevealClipShape(progress: revealProgress))

                // Layer 3: Active Scrub Crosshair & Halo Dot
                if let sIdx = scrubIndex, sIdx >= 0, sIdx < points.count {
                    Canvas { context, size in
                        let plotW = max(1, size.width - padLeft - padRight)
                        let plotH = max(1, size.height - padTop - padBottom)
                        let xProgress = points.count == 1 ? 0.5 : CGFloat(sIdx) / CGFloat(points.count - 1)
                        let yNorm = (points[sIdx].primaryValue - yMin) / ySpan
                        let activePt = CGPoint(
                            x: padLeft + xProgress * plotW,
                            y: padTop + (1.0 - CGFloat(yNorm)) * plotH
                        )

                        var cursor = Path()
                        cursor.move(to: CGPoint(x: activePt.x, y: padTop))
                        cursor.addLine(to: CGPoint(x: activePt.x, y: padTop + plotH))
                        context.stroke(cursor, with: .color(CarbonTheme.primary.opacity(0.85)), style: StrokeStyle(lineWidth: 1.2))

                        context.fill(Path(ellipseIn: CGRect(x: activePt.x - 7, y: activePt.y - 7, width: 14, height: 14)), with: .color(primaryColor.opacity(0.28)))
                        context.fill(Path(ellipseIn: CGRect(x: activePt.x - 3.5, y: activePt.y - 3.5, width: 7, height: 7)), with: .color(primaryColor))
                    }

                    Text(tl(points[sIdx].summaryText))
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(CarbonTheme.onSurface)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(CarbonTheme.surfaceContainerHigh.opacity(0.96), in: Capsule())
                        .overlay {
                            Capsule().strokeBorder(CarbonTheme.primary.opacity(0.6), lineWidth: 1)
                        }
                        .padding(.top, 5)
                        .transition(.opacity.combined(with: .scale(scale: 0.95)))
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 6)
                    .onChanged { value in
                        guard !points.isEmpty else { return }
                        let plotW = max(1, geo.size.width - padLeft - padRight)
                        let frac = min(1.0, max(0.0, (value.location.x - padLeft) / plotW))
                        let idx = points.count == 1 ? 0 : Int((frac * CGFloat(points.count - 1)).rounded())
                        if idx != scrubIndex {
                            scrubIndex = idx
                            CarbonHaptics.selection()
                        }
                    }
                    .onEnded { _ in
                        withAnimation(CarbonTheme.Motion.press) {
                            scrubIndex = nil
                        }
                    }
            )
        }
        .clipShape(RoundedRectangle(cornerRadius: CarbonTheme.Radius.md, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: CarbonTheme.Radius.md, style: .continuous)
                .strokeBorder(scrubIndex != nil ? CarbonTheme.primary.opacity(0.6) : CarbonTheme.outlineVariant, lineWidth: 1)
        }
        .task {
            guard revealProgress < 1.0 else { return }
            if reduceMotion || !animateInitialReveal {
                revealProgress = 1.0
                return
            }
            try? await Task.sleep(for: .milliseconds(24))
            withAnimation(CarbonTheme.Motion.chartReveal) {
                revealProgress = 1.0
            }
            try? await Task.sleep(for: .milliseconds(720))
            if revealProgress < 1.0 {
                revealProgress = 1.0
            }
        }
    }

    private static func formatYAxisValue(_ value: Double, ySpan: Double) -> String {
        if value >= 10_000 {
            return String(format: "%.1fk", value / 1000.0)
        }
        if ySpan < 8 {
            return String(format: "%.1f", value)
        }
        return "\(Int(value.rounded()))"
    }

    nonisolated static func makeXAxisIndices(points: [MetricTrendPoint], isExpanded: Bool = false) -> [Int] {
        guard !points.isEmpty else { return [] }
        let maxDirect = isExpanded ? 7 : 4
        if points.count <= maxDirect {
            return Array(0..<points.count)
        }
        let hasLongLabels = (points.first?.dateLabel.count ?? 0) >= 7
        let targetTicks = isExpanded ? (hasLongLabels ? 6 : 7) : (hasLongLabels ? 4 : 5)
        let step = Double(points.count - 1) / Double(targetTicks - 1)
        var out: [Int] = []
        for i in 0..<targetTicks {
            let idx = min(points.count - 1, Int((Double(i) * step).rounded()))
            if out.last != idx {
                out.append(idx)
            }
        }
        return out
    }
}

// MARK: - Weight Goal Editor Sheet (`PUT /userprofile-service/userprofile/user-settings` & `goal-service`)

struct WeightGoalEditorSheet: View {
    let store: CarbonTrackStore
    let currentWeightKg: Double?
    let currentGoalKg: Double?
    var referenceBMI: Double? = nil
    @Environment(\.dismiss) private var dismiss

    @State private var intKg: Int = 75
    @State private var decTenth: Int = 0

    private var selectedGoalKg: Double {
        Double(intKg) + Double(decTenth) / 10.0
    }

    private var gapFromCurrentText: String? {
        guard let cur = currentWeightKg, cur > 20 else { return nil }
        let diff = ((selectedGoalKg - cur) * 10).rounded() / 10.0
        if abs(diff) < 0.05 { return tr("与当前体重一致", "Matches current weight") }
        return diff < 0
            ? tr(String(format: "距目标还需减重 %.1f kg", abs(diff)), String(format: "%.1f kg to lose", abs(diff)))
            : tr(String(format: "距目标还需增重 %.1f kg", diff), String(format: "%.1f kg to gain", diff))
    }

    private var targetBMIText: String? {
        guard let cur = currentWeightKg, cur > 20,
              let bmi = referenceBMI, bmi > 10
        else { return nil }
        let heightSq = cur / bmi
        guard heightSq > 1.0 else { return nil }
        return tr(String(format: "目标 BMI %.1f", selectedGoalKg / heightSq), String(format: "Goal BMI %.1f", selectedGoalKg / heightSq))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                VStack(spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(String(format: "%d.%d", intKg, decTenth))
                            .font(Font(UIFont.monospacedSystemFont(ofSize: 38, weight: .bold)))
                            .contentTransition(.numericText())
                            .foregroundStyle(CarbonTheme.secondary)
                        Text("kg")
                            .font(CarbonTheme.Typography.titleMd)
                            .foregroundStyle(CarbonTheme.onSurfaceVariant)
                    }

                    HStack(spacing: 8) {
                        if let gap = gapFromCurrentText {
                            Text(gap).foregroundStyle(CarbonTheme.primary)
                        }
                        if gapFromCurrentText != nil, targetBMIText != nil {
                            Text("·").foregroundStyle(CarbonTheme.onSurfaceVariant)
                        }
                        if let bmi = targetBMIText {
                            Text(bmi).foregroundStyle(CarbonTheme.onSurfaceVariant)
                        }
                    }
                    .font(Font(UIFont.monospacedSystemFont(ofSize: 12, weight: .medium)))
                }
                .padding(.top, 4)

                HStack(spacing: 6) {
                    Spacer(minLength: 0)
                    Picker(tr("目标整数公斤", "Goal Kilograms"), selection: $intKg) {
                        ForEach(30...200, id: \.self) { kg in
                            Text("\(kg)")
                                .font(.system(size: 23, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .tag(kg)
                        }
                    }
                    .pickerStyle(.wheel)
                    .frame(width: 108, height: 148)
                    .compositingGroup()
                    .clipped()

                    Text(".")
                        .font(.system(size: 26, weight: .heavy, design: .rounded))
                        .foregroundStyle(CarbonTheme.secondary)

                    Picker(tr("目标小数公斤", "Goal Tenths"), selection: $decTenth) {
                        ForEach(0...9, id: \.self) { tenth in
                            Text("\(tenth)")
                                .font(.system(size: 23, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .tag(tenth)
                        }
                    }
                    .pickerStyle(.wheel)
                    .frame(width: 82, height: 148)
                    .compositingGroup()
                    .clipped()

                    Text("kg")
                        .font(.system(size: 17, weight: .semibold, design: .rounded))
                        .foregroundStyle(CarbonTheme.onSurfaceVariant)
                        .padding(.leading, 4)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 12)
                .frame(height: 156)
                .background(CarbonTheme.surfaceContainer, in: RoundedRectangle(cornerRadius: CarbonTheme.Radius.lg, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: CarbonTheme.Radius.lg, style: .continuous)
                        .strokeBorder(CarbonTheme.outlineVariant, lineWidth: 1)
                }

                HStack(spacing: 8) {
                    nudgeButton("-1.0", deltaTenths: -10)
                    nudgeButton("-0.5", deltaTenths: -5)
                    nudgeButton("+0.5", deltaTenths: 5)
                    nudgeButton("+1.0", deltaTenths: 10)
                }

                Button {
                    Task {
                        await store.updateWeightGoal(selectedGoalKg)
                        dismiss()
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "target")
                            .font(.system(size: 15, weight: .bold))
                        Text(tr("保存目标并同步至\(store.activeGarminRegion.displayName)", "Save & Sync Goal to \(store.activeGarminRegion.displayName)"))
                            .font(CarbonTheme.Typography.labelLg)
                    }
                    .foregroundStyle(CarbonTheme.onPrimary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(CarbonTheme.primary, in: Capsule())
                }
                .buttonStyle(CarbonPressableStyle())

                if currentGoalKg != nil {
                    Button {
                        Task {
                            await store.updateWeightGoal(nil)
                            dismiss()
                        }
                    } label: {
                        Text(tr("清除当前目标体重", "Clear Goal Weight"))
                            .font(CarbonTheme.Typography.labelSm)
                            .foregroundStyle(CarbonTheme.onSurfaceVariant)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, CarbonTheme.Spacing.pageMargin)
            .padding(.bottom, 12)
            .frame(maxHeight: .infinity, alignment: .top)
            .background(CarbonTheme.surface.ignoresSafeArea())
            .navigationTitle(tr("设定目标体重", "Set Goal Weight"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(tr("取消", "Cancel")) { dismiss() }
                        .foregroundStyle(CarbonTheme.primary)
                }
            }
        }
        .onAppear {
            let initial = currentGoalKg ?? max(40.0, (currentWeightKg ?? 75.0) - 3.0)
            let totalTenths = max(300, min(2009, Int((initial * 10.0).rounded())))
            intKg = totalTenths / 10
            decTenth = totalTenths % 10
        }
    }

    private func nudgeButton(_ title: String, deltaTenths: Int) -> some View {
        Button {
            CarbonHaptics.selection()
            let next = max(300, min(2009, intKg * 10 + decTenth + deltaTenths))
            withAnimation(CarbonTheme.Motion.stateChange) {
                intKg = next / 10
                decTenth = next % 10
            }
        } label: {
            Text(title)
                .font(Font(UIFont.monospacedSystemFont(ofSize: 12, weight: .bold)))
                .foregroundStyle(CarbonTheme.onSurface)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .background(CarbonTheme.surfaceContainerHigh, in: Capsule())
        }
        .buttonStyle(CarbonPressableStyle())
    }
}

// MARK: - Daily Step Goal Editor Sheet (`PUT /userprofile-service/userprofile/user-settings` & `goal-service`)

struct StepGoalEditorSheet: View {
    let store: CarbonTrackStore
    let currentGoal: Int
    @Environment(\.dismiss) private var dismiss

    @State private var draftGoal: Int = 8000
    private let presets = [6000, 8000, 10000, 12000, 15000]

    private var estimatedKmText: String {
        tr(
            String(format: "约 %.1f km 步行距离", Double(draftGoal) * 0.00075),
            String(format: "≈ %.1f km walking distance", Double(draftGoal) * 0.00075)
        )
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                VStack(spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(GarminFormatter.groupedInteger(draftGoal))
                            .font(Font(UIFont.monospacedSystemFont(ofSize: 38, weight: .bold)))
                            .contentTransition(.numericText())
                            .foregroundStyle(CarbonTheme.primary)
                        Text(tr("步 / 天", "steps / day"))
                            .font(CarbonTheme.Typography.titleMd)
                            .foregroundStyle(CarbonTheme.onSurfaceVariant)
                    }
                    Text(estimatedKmText)
                        .font(Font(UIFont.monospacedSystemFont(ofSize: 12, weight: .medium)))
                        .foregroundStyle(CarbonTheme.secondary)
                }
                .padding(.top, 6)

                // Quick Preset Chips
                HStack(spacing: 6) {
                    ForEach(presets, id: \.self) { val in
                        let active = draftGoal == val
                        Button {
                            CarbonHaptics.selection()
                            withAnimation(CarbonTheme.Motion.stateChange) {
                                draftGoal = val
                            }
                        } label: {
                            Text("\(val / 1000)k")
                                .font(Font(UIFont.monospacedSystemFont(ofSize: 12.5, weight: .bold)))
                                .foregroundStyle(active ? CarbonTheme.onPrimary : CarbonTheme.onSurfaceVariant)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                                .background(active ? CarbonTheme.primary : CarbonTheme.surfaceContainerHigh, in: Capsule())
                        }
                        .buttonStyle(CarbonPressableStyle())
                    }
                }

                // Fine-Tune Step Controls
                HStack(spacing: 8) {
                    stepDeltaButton("-1,000", delta: -1000)
                    stepDeltaButton("-500", delta: -500)
                    stepDeltaButton("+500", delta: 500)
                    stepDeltaButton("+1,000", delta: 1000)
                }

                Spacer(minLength: 4)

                Button {
                    Task {
                        await store.updateDailyStepGoal(draftGoal)
                        dismiss()
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "target")
                            .font(.system(size: 15, weight: .bold))
                        Text(tr("保存目标并同步至\(store.activeGarminRegion.displayName)", "Save & Sync Goal to \(store.activeGarminRegion.displayName)"))
                            .font(CarbonTheme.Typography.labelLg)
                    }
                    .foregroundStyle(CarbonTheme.onPrimary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(CarbonTheme.primary, in: Capsule())
                }
                .buttonStyle(CarbonPressableStyle())
            }
            .padding(.horizontal, CarbonTheme.Spacing.pageMargin)
            .padding(.bottom, 16)
            .background(CarbonTheme.surface.ignoresSafeArea())
            .navigationTitle(tr("设定每日步数目标", "Daily Step Goal"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(tr("取消", "Cancel")) { dismiss() }
                        .foregroundStyle(CarbonTheme.primary)
                }
            }
        }
        .onAppear {
            draftGoal = max(2000, min(50000, currentGoal))
        }
    }

    private func stepDeltaButton(_ title: String, delta: Int) -> some View {
        Button {
            CarbonHaptics.selection()
            withAnimation(CarbonTheme.Motion.stateChange) {
                draftGoal = max(2000, min(50000, draftGoal + delta))
            }
        } label: {
            Text(title)
                .font(Font(UIFont.monospacedSystemFont(ofSize: 12, weight: .bold)))
                .foregroundStyle(CarbonTheme.onSurface)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(CarbonTheme.surfaceContainerHigh, in: Capsule())
        }
        .buttonStyle(CarbonPressableStyle())
    }
}
