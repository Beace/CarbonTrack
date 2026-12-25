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
                    title: "全天心率与压力",
                    subtitle: "\(snap.shortDateText) · 按住图表滑动可逐点取数",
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

    // MARK: - All-Day Continuous Heart Rate (`2m/pt`)

    private var continuousHeartRateCard: some View {
        VStack(alignment: .leading, spacing: CarbonTheme.Spacing.md) {
            HStack {
                HStack(spacing: CarbonTheme.Spacing.sm) {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(CarbonTheme.hr)
                        .symbolEffect(.bounce, value: snap.heartRate.currentBPM)
                    Text("全天连续心率 (2分钟/点)")
                        .font(CarbonTheme.Typography.titleMd)
                        .foregroundStyle(CarbonTheme.onSurface)
                }
                Spacer()
                Text("\(snap.heartRate.currentBPM) bpm")
                    .font(CarbonTheme.Typography.monoSm)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(CarbonTheme.hr)
            }

            TelemetryCurveCanvas(
                series: [
                    .init(
                        values: snap.heartRate.series.isEmpty ? [55, 62, 75, 64] : snap.heartRate.series,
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
                statTriplet(label: "静息心率", value: "\(snap.heartRate.restingBPM) bpm", color: CarbonTheme.onSurface)
                statTriplet(label: "峰值心率", value: "\(snap.heartRate.peakBPM) bpm", color: CarbonTheme.hr)
                statTriplet(label: "采样点数", value: "\(snap.heartRate.sampleCount) 点", color: CarbonTheme.onSurface)
            }
        }
        .carbonCard(topAccent: CarbonTheme.primary)
    }

    // MARK: - Stress & Body Battery (`3m/pt`)

    private var stressAndBodyBatteryCard: some View {
        VStack(alignment: .leading, spacing: CarbonTheme.Spacing.md) {
            HStack {
                HStack(spacing: CarbonTheme.Spacing.sm) {
                    Image(systemName: "brain.head.profile")
                        .font(.system(size: 15))
                        .foregroundStyle(CarbonTheme.tertiary)
                    Text("压力与身体电量 (3分钟/点)")
                        .font(CarbonTheme.Typography.titleMd)
                        .foregroundStyle(CarbonTheme.onSurface)
                }
                Spacer()
                Text("均压 \(snap.stress.averageScore)")
                    .font(CarbonTheme.Typography.monoSm)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(CarbonTheme.tertiary)
            }

            TelemetryCurveCanvas(
                series: [
                    .init(
                        values: snap.stress.bodyBatterySeries.isEmpty ? [60, 76, 54] : snap.stress.bodyBatterySeries,
                        color: CarbonTheme.secondary,
                        lineWidth: 2.5,
                        unitSuffix: "电量",
                        showAreaFill: true
                    ),
                    .init(
                        values: snap.stress.stressSeries.isEmpty ? [20, 32, 24] : snap.stress.stressSeries,
                        color: CarbonTheme.tertiary,
                        lineWidth: 2.0,
                        isDashed: true,
                        unitSuffix: "压力"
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
            HStack {
                Text("分段步数与强度 (15分钟/段)")
                    .font(CarbonTheme.Typography.titleMd)
                    .foregroundStyle(CarbonTheme.onSurface)
                Spacer()
                if let selectedBucket {
                    Text("选中段 \(GarminFormatter.groupedInteger(selectedBucket.steps)) 步")
                        .font(CarbonTheme.Typography.monoSm)
                        .monospacedDigit()
                        .foregroundStyle(CarbonTheme.primary)
                        .transition(.opacity)
                } else {
                    Text("\(snap.steps.formattedSteps) 步")
                        .font(CarbonTheme.Typography.monoSm)
                        .monospacedDigit()
                        .contentTransition(.numericText())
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
                        Text("今日暂无分段步数曲线")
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
                statTriplet(label: "强度分钟", value: "\(snap.steps.intensityMinutes) 分钟", color: CarbonTheme.primary)
                statTriplet(label: "气压爬楼", value: "\(snap.steps.floorsClimbed) 层", color: CarbonTheme.onSurface)
                statTriplet(label: "活跃时段", value: "\(snap.steps.activeSegments) 段", color: CarbonTheme.secondary)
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
            Text(value)
                .font(CarbonTheme.Typography.monoSm)
                .monospacedDigit()
                .contentTransition(.numericText())
                .foregroundStyle(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
