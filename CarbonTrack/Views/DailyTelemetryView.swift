import SwiftUI

/// Screen 6: `全天心率与压力` — Enhanced with 1:1 Haptic Scrubbing & Animated Interactive Step Histogram
struct DailyTelemetryView: View {
    let store: CarbonTrackStore
    @Binding var selectedTab: CarbonTab
    let onBack: () -> Void
    let onPopToRoot: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.carbonAdaptiveLayout) private var layout
    @State private var barsAppeared = false
    @State private var selectedBarID: Int? = nil

    private var snap: TelemetrySnapshot { store.snapshot }

    var body: some View {
        ZStack(alignment: .bottom) {
            CarbonTheme.surface
                .ignoresSafeArea()

            VStack(spacing: 0) {
                DucatiTopAccentLine(isSyncing: store.isSyncing)

                CarbonDetailHeader(
                    title: tr("全天心率与压力", "Daily HR & Stress"),
                    subtitle: tr("\(snap.shortDateText) · 按住图表滑动可逐点取数", "\(tl(snap.shortDateText)) · Drag across charts to scrub"),
                    onBack: onBack
                ) {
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

                ScrollView {
                    Group {
                        if layout.isDuoExpanded {
                            HStack(alignment: .top, spacing: layout.paneGutter) {
                                VStack(alignment: .leading, spacing: CarbonTheme.Spacing.section) {
                                    continuousHeartRateCard
                                        .carbonStagger(0)
                                    intradayStepsCard
                                        .carbonStagger(2)
                                }
                                .frame(maxWidth: .infinity, alignment: .top)

                                stressAndBodyBatteryCard
                                    .frame(maxWidth: .infinity, alignment: .top)
                                    .carbonStagger(1)
                            }
                        } else {
                            VStack(alignment: .leading, spacing: CarbonTheme.Spacing.section) {
                                continuousHeartRateCard
                                    .carbonStagger(0)

                                stressAndBodyBatteryCard
                                    .carbonStagger(1)

                                intradayStepsCard
                                    .carbonStagger(2)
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
                    await store.syncNow()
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
        .onAppear {
            if reduceMotion {
                barsAppeared = true
            } else {
                withAnimation(CarbonTheme.Motion.gaugeLoad.delay(0.12)) {
                    barsAppeared = true
                }
            }
        }
    }

    // MARK: - All-Day Continuous Heart Rate

    private var continuousHeartRateCard: some View {
        let hrValues = snap.heartRate.series.isEmpty ? [55, 62, 75, 64] : snap.heartRate.series
        return VStack(alignment: .leading, spacing: CarbonTheme.Spacing.md) {
            HStack(spacing: 8) {
                HStack(spacing: CarbonTheme.Spacing.sm) {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(CarbonTheme.hr)
                        .symbolEffect(.bounce, value: snap.heartRate.currentBPM)
                    Text(tr("全天连续心率", "Continuous HR"))
                        .font(CarbonTheme.Typography.titleMd)
                        .foregroundStyle(CarbonTheme.onSurface)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                .layoutPriority(1)
                Spacer(minLength: 4)
                Text("\(snap.heartRate.currentBPM) bpm")
                    .font(CarbonTheme.Typography.monoSm)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .lineLimit(1)
                    .foregroundStyle(CarbonTheme.hr)
                TelemetryChartExpandButton(accessibilityTitle: tr("横屏查看全天连续心率", "Expand Continuous Heart Rate")) {
                    store.presentLandscapeChart(
                        TelemetryLandscapeChartSpec(
                            id: "daily-hr",
                            title: tr("全天连续心率", "Continuous HR"),
                            subtitle: tl(snap.shortDateText),
                            sfSymbol: "heart.fill",
                            accentColor: CarbonTheme.hr,
                            mode: .series(
                                presets: [
                                    .init(
                                        id: "hr",
                                        chipTitle: tr("心率", "HR"),
                                        summaryBadge: "\(snap.heartRate.currentBPM) bpm",
                                        series: [
                                            .init(
                                                values: hrValues,
                                                color: CarbonTheme.hr,
                                                lineWidth: 2.5,
                                                unitSuffix: "bpm",
                                                showAreaFill: true
                                            ),
                                        ],
                                        xAxisLabels: snap.heartRate.xAxisLabels,
                                        legends: [.init(tr("● 全天连续心率 (bpm)", "● Continuous HR (bpm)"), color: CarbonTheme.hr)]
                                    ),
                                ],
                                initialPresetID: "hr"
                            ),
                            stats: [
                                .init(label: tr("静息心率", "Resting HR"), value: "\(snap.heartRate.restingBPM) bpm", color: CarbonTheme.onSurface),
                                .init(label: tr("峰值心率", "Peak HR"), value: "\(snap.heartRate.peakBPM) bpm", color: CarbonTheme.hr),
                                .init(label: tr("采样点数", "Samples"), value: tr("\(snap.heartRate.sampleCount) 点", "\(snap.heartRate.sampleCount) pts"), color: CarbonTheme.secondary),
                            ]
                        )
                    )
                }
            }

            TelemetryCurveCanvas(
                series: [
                    .init(
                        values: hrValues,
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
            .frame(height: 144)

            HStack(spacing: CarbonTheme.Spacing.sm) {
                statTriplet(label: tr("静息心率", "Resting HR"), value: "\(snap.heartRate.restingBPM) bpm", color: CarbonTheme.onSurface)
                statTriplet(label: tr("峰值心率", "Peak HR"), value: "\(snap.heartRate.peakBPM) bpm", color: CarbonTheme.hr)
                statTriplet(label: tr("采样点数", "Samples"), value: tr("\(snap.heartRate.sampleCount) 点", "\(snap.heartRate.sampleCount) pts"), color: CarbonTheme.onSurface)
            }
        }
        .carbonCard(topAccent: CarbonTheme.primary)
    }

    // MARK: - Stress & Body Battery

    private var stressAndBodyBatteryCard: some View {
        let bbSeries = snap.stress.bodyBatterySeries.isEmpty ? [60, 76, 54] : snap.stress.bodyBatterySeries
        let stressSeries = snap.stress.stressSeries.isEmpty ? [20, 32, 24] : snap.stress.stressSeries
        return VStack(alignment: .leading, spacing: CarbonTheme.Spacing.md) {
            HStack(spacing: 8) {
                HStack(spacing: CarbonTheme.Spacing.sm) {
                    Image(systemName: "brain.head.profile")
                        .font(.system(size: 15))
                        .foregroundStyle(CarbonTheme.tertiary)
                    Text(tr("压力与身体电量", "Stress & Body Battery"))
                        .font(CarbonTheme.Typography.titleMd)
                        .foregroundStyle(CarbonTheme.onSurface)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                .layoutPriority(1)
                Spacer(minLength: 4)
                Text(tr("均压 \(snap.stress.averageScore)", "Avg \(snap.stress.averageScore)"))
                    .font(CarbonTheme.Typography.monoSm)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .lineLimit(1)
                    .foregroundStyle(CarbonTheme.tertiary)
                TelemetryChartExpandButton(accessibilityTitle: tr("横屏查看压力与身体电量曲线", "Expand Stress & Body Battery")) {
                    store.presentLandscapeChart(
                        TelemetryLandscapeChartSpec(
                            id: "daily-stress-bb",
                            title: tr("压力与身体电量", "Stress & Body Battery"),
                            subtitle: tl(snap.shortDateText),
                            sfSymbol: "brain.head.profile",
                            accentColor: CarbonTheme.secondary,
                            mode: .series(
                                presets: [
                                    .init(
                                        id: "dual",
                                        chipTitle: tr("电量 × 压力", "BB × Stress"),
                                        summaryBadge: tr("均压 \(snap.stress.averageScore) · 电量 \(snap.bodyBattery.currentScore)", "Stress \(snap.stress.averageScore) · BB \(snap.bodyBattery.currentScore)"),
                                        series: [
                                            .init(
                                                values: bbSeries,
                                                color: CarbonTheme.secondary,
                                                lineWidth: 2.5,
                                                unitSuffix: tr("电量", "BB"),
                                                showAreaFill: true
                                            ),
                                            .init(
                                                values: stressSeries,
                                                color: CarbonTheme.tertiary,
                                                lineWidth: 2.0,
                                                isDashed: true,
                                                unitSuffix: tr("压力", "Stress")
                                            ),
                                        ],
                                        xAxisLabels: snap.stress.xAxisLabels,
                                        legends: [
                                            .init(tr("● 身体电量", "● Body Battery"), color: CarbonTheme.secondary),
                                            .init(tr("- - 连续压力", "- - Stress"), color: CarbonTheme.tertiary),
                                        ]
                                    ),
                                ],
                                initialPresetID: "dual"
                            ),
                            stats: [
                                .init(label: tr("当前电量", "Body Battery"), value: "\(snap.bodyBattery.currentScore)", color: CarbonTheme.secondary),
                                .init(label: tr("平均压力", "Avg Stress"), value: "\(snap.stress.averageScore)", color: CarbonTheme.tertiary),
                                .init(label: tr("休息时长", "Rest Time"), value: snap.stress.restDurationText, color: CarbonTheme.onSurface),
                            ]
                        )
                    )
                }
            }

            TelemetryCurveCanvas(
                series: [
                    .init(
                        values: bbSeries,
                        color: CarbonTheme.secondary,
                        lineWidth: 2.5,
                        unitSuffix: tr("电量", "BB"),
                        showAreaFill: true
                    ),
                    .init(
                        values: stressSeries,
                        color: CarbonTheme.tertiary,
                        lineWidth: 2.0,
                        isDashed: true,
                        unitSuffix: tr("压力", "Stress")
                    ),
                ],
                showHorizontalGrid: true,
                xAxisLabels: snap.stress.xAxisLabels,
                enableScrubbing: true
            )
            .frame(height: 138)

            VStack(alignment: .leading, spacing: CarbonTheme.Spacing.xs) {
                AnimatedSegmentedBar(
                    segments: [
                        .init(id: "rest", weight: snap.stress.restFraction, color: CarbonTheme.secondary),
                        .init(id: "low", weight: snap.stress.lowFraction, color: CarbonTheme.primary),
                        .init(id: "med", weight: snap.stress.mediumHighFraction, color: CarbonTheme.tertiary),
                    ],
                    height: 10
                )

                Text(snap.stress.fourTierSummaryText)
                    .font(CarbonTheme.Typography.bodySm)
                    .monospacedDigit()
                    .foregroundStyle(CarbonTheme.onSurfaceVariant)
            }
        }
        .carbonCard()
    }

    // MARK: - Interactive 15-Minute Step & Intensity Buckets

    private var intradayStepsCard: some View {
        let selectedBucket = snap.steps.bars.first(where: { $0.id == selectedBarID })

        return VStack(alignment: .leading, spacing: CarbonTheme.Spacing.md) {
            HStack(spacing: 8) {
                Text(tr("分段步数与强度", "Steps & Intensity"))
                    .font(CarbonTheme.Typography.titleMd)
                    .foregroundStyle(CarbonTheme.onSurface)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .layoutPriority(1)
                Spacer(minLength: 4)
                if let selectedBucket {
                    Text(tr("选中段 \(GarminFormatter.groupedInteger(selectedBucket.steps)) 步", "Segment \(GarminFormatter.groupedInteger(selectedBucket.steps)) steps"))
                        .font(CarbonTheme.Typography.monoSm)
                        .monospacedDigit()
                        .lineLimit(1)
                        .foregroundStyle(CarbonTheme.primary)
                        .transition(.opacity)
                } else {
                    Text(tr("\(snap.steps.formattedSteps) 步", "\(snap.steps.formattedSteps) steps"))
                        .font(CarbonTheme.Typography.monoSm)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .lineLimit(1)
                        .foregroundStyle(CarbonTheme.secondary)
                }
            }

            ZStack {
                CarbonTheme.surfaceContainerLowest
                CarbonWeaveBackground()

                GeometryReader { proxy in
                    let bars = snap.steps.bars
                    let maxSteps = max(1, bars.map(\.steps).max() ?? 1)
                    let padLeft: CGFloat = 38
                    let padRight: CGFloat = 12
                    let padTop: CGFloat = 12
                    let padBottom: CGFloat = 22
                    let maxH = max(12, proxy.size.height - padTop - padBottom)

                    if bars.isEmpty {
                        Text(tr("今日暂无分段步数曲线", "No segmented steps recorded today"))
                            .font(CarbonTheme.Typography.bodySm)
                            .foregroundStyle(CarbonTheme.onSurfaceVariant)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        ZStack {
                            Canvas { context, size in
                                let plotW = max(1, size.width - padLeft - padRight)
                                let plotH = max(1, size.height - padTop - padBottom)
                                let yTicks: [(CGFloat, Int)] = [(0.0, maxSteps), (0.5, maxSteps / 2), (1.0, 0)]
                                for (norm, val) in yTicks {
                                    let y = padTop + plotH * norm
                                    var hLine = Path()
                                    hLine.move(to: CGPoint(x: padLeft, y: y))
                                    hLine.addLine(to: CGPoint(x: padLeft + plotW, y: y))
                                    context.stroke(
                                        hLine,
                                        with: .color(CarbonTheme.outlineVariant),
                                        style: StrokeStyle(lineWidth: 1, dash: [3, 3])
                                    )
                                    context.draw(
                                        Text("\(val)")
                                            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                            .foregroundStyle(CarbonTheme.onSurfaceVariant),
                                        at: CGPoint(x: padLeft - 6, y: y),
                                        anchor: .trailing
                                    )
                                }
                                let xLabels = ["00:00", "06:00", "12:00", "18:00", "24:00"]
                                for (idx, lbl) in xLabels.enumerated() {
                                    let frac = CGFloat(idx) / CGFloat(xLabels.count - 1)
                                    let x = padLeft + plotW * frac
                                    let anchor: UnitPoint = idx == 0 ? .leading : (idx == xLabels.count - 1 ? .trailing : .center)
                                    context.draw(
                                        Text(lbl)
                                            .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                                            .foregroundStyle(CarbonTheme.onSurfaceVariant),
                                        at: CGPoint(x: x, y: size.height - 9),
                                        anchor: anchor
                                    )
                                }
                            }

                            HStack(alignment: .bottom, spacing: 5) {
                                ForEach(bars) { bucket in
                                    let ratio = CGFloat(bucket.steps) / CGFloat(maxSteps)
                                    let isPicked = selectedBarID == bucket.id
                                    RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                                        .fill(barColor(for: bucket.tier))
                                        .opacity(selectedBarID == nil || isPicked ? 1.0 : 0.45)
                                        .frame(height: barsAppeared ? max(4, maxH * ratio) : 4)
                                        .scaleEffect(y: isPicked ? 1.06 : 1.0, anchor: .bottom)
                                        .frame(maxWidth: .infinity)
                                }
                            }
                            .padding(.leading, padLeft)
                            .padding(.trailing, padRight)
                            .padding(.top, padTop)
                            .padding(.bottom, padBottom)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                        }
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { value in
                                    guard !bars.isEmpty else { return }
                                    let plotW = max(1, proxy.size.width - padLeft - padRight)
                                    let frac = min(1.0, max(0.0, (value.location.x - padLeft) / plotW))
                                    let idx = min(bars.count - 1, max(0, Int((frac * CGFloat(bars.count - 1)).rounded())))
                                    let pickedID = bars[idx].id
                                    if pickedID != selectedBarID {
                                        withAnimation(CarbonTheme.Motion.press) {
                                            selectedBarID = pickedID
                                        }
                                        CarbonHaptics.selection()
                                    }
                                }
                                .onEnded { _ in
                                    withAnimation(CarbonTheme.Motion.press) {
                                        selectedBarID = nil
                                    }
                                }
                        )
                    }
                }
            }
            .frame(height: 118)
            .clipShape(RoundedRectangle(cornerRadius: CarbonTheme.Radius.md, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: CarbonTheme.Radius.md, style: .continuous)
                    .strokeBorder(selectedBarID != nil ? CarbonTheme.primary.opacity(0.6) : CarbonTheme.outlineVariant, lineWidth: 1)
            }

            HStack(spacing: CarbonTheme.Spacing.sm) {
                statTriplet(label: tr("强度分钟", "Intensity Min"), value: tr("\(snap.steps.intensityMinutes) 分钟", "\(snap.steps.intensityMinutes) min"), color: CarbonTheme.primary)
                statTriplet(label: tr("气压爬楼", "Floors Climbed"), value: tr("\(snap.steps.floorsClimbed) 层", "\(snap.steps.floorsClimbed) flrs"), color: CarbonTheme.onSurface)
                statTriplet(label: tr("活跃时段", "Active Segments"), value: tr("\(snap.steps.activeSegments) 段", "\(snap.steps.activeSegments) segs"), color: CarbonTheme.secondary)
            }
        }
        .carbonCard()
    }

    private func barColor(for tier: StepIntensityTier) -> Color {
        switch tier {
        case .vigorous: CarbonTheme.primary
        case .active: CarbonTheme.secondary
        case .light: CarbonTheme.outline
        }
    }

    private func statTriplet(label: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: CarbonTheme.Spacing.xs) {
            Text(label)
                .font(CarbonTheme.Typography.bodySm)
                .foregroundStyle(CarbonTheme.onSurfaceVariant)
                .lineLimit(1)
                .minimumScaleFactor(0.82)
            Text(value)
                .font(CarbonTheme.Typography.monoSm)
                .monospacedDigit()
                .contentTransition(.numericText())
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.82)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
