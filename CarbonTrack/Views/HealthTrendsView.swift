import SwiftUI

/// Screen 5 (Redesigned): `体能趋势` — Multi-Week Recovery Baseline (HRV × RHR), Weekly Volume Histogram,
/// ACWR Load Focus Balance, Full 4-Distance Race Predictions (5K/10K/Half/Marathon), and Sleep/Body Slope.
struct HealthTrendsView: View {
    let store: CarbonTrackStore
    let onNavigate: (TelemetryRoute) -> Void

    private enum TrendWindow: String, CaseIterable, Identifiable {
        case sevenDays = "7天"
        case fourWeeks = "4周"
        case threeMonths = "3个月"

        var id: String { rawValue }

        var metricRange: MetricTimeRange {
            switch self {
            case .sevenDays: .sevenDays
            case .fourWeeks: .oneMonth
            case .threeMonths: .threeMonths
            }
        }
    }

    private enum HRVDisplayMode: String, CaseIterable, Identifiable {
        case multiDayBaseline = "多日基线"
        case lastNightSequence = "昨晚5分"

        var id: String { rawValue }
    }

    private enum VolumeMetricMode: String, CaseIterable, Identifiable {
        case runKm = "周跑量"
        case duration = "训练时长"
        case intensity = "强度分钟"

        var id: String { rawValue }
    }

    @Environment(\.carbonAdaptiveLayout) private var layout
    @State private var selectedWindow: TrendWindow = .sevenDays
    @State private var hrvMode: HRVDisplayMode = .multiDayBaseline
    @State private var volumeMode: VolumeMetricMode = .runKm
    @State private var pickedWeekID: String? = nil
    @Namespace private var windowNS

    private var snap: TelemetrySnapshot { store.snapshot }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: CarbonTheme.Spacing.section) {
                windowPickerBar
                    .frame(maxWidth: layout.isDuoExpanded ? 520 : .infinity)
                    .frame(maxWidth: .infinity)
                    .carbonStagger(0)

                bodyWeightAndFitnessAgeFocusRow
                    .carbonStagger(1)

                if layout.isDuoExpanded {
                    // iPhone Duo Unfolded Dual-Pane Telemetry Grid (flanks vertical hinge crease)
                    HStack(alignment: .top, spacing: layout.paneGutter) {
                        hrvAndRestingHRBaselineCard
                            .frame(maxWidth: .infinity)
                            .carbonStagger(2)

                        weeklyVolumeHistogramCard
                            .frame(maxWidth: .infinity)
                            .carbonStagger(3)
                    }

                    HStack(alignment: .top, spacing: layout.paneGutter) {
                        acwrAndLoadFocusCard
                            .frame(maxWidth: .infinity)
                            .carbonStagger(4)

                        fullRacePredictionsAndVO2Card
                            .frame(maxWidth: .infinity)
                            .carbonStagger(5)
                    }

                    sleepDebtAndBodySlopeCard
                        .carbonStagger(6)
                } else {
                    hrvAndRestingHRBaselineCard
                        .carbonStagger(2)

                    weeklyVolumeHistogramCard
                        .carbonStagger(3)

                    acwrAndLoadFocusCard
                        .carbonStagger(4)

                    fullRacePredictionsAndVO2Card
                        .carbonStagger(5)

                    sleepDebtAndBodySlopeCard
                        .carbonStagger(6)
                }
            }
            .frame(maxWidth: layout.readableContentMaxWidth)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, layout.horizontalPadding)
            .padding(.top, CarbonTheme.Spacing.lg)
            .padding(.bottom, layout.bottomContentInset)
        }
        .refreshable {
            await store.syncNow()
            await preloadWindowTrends()
        }
        .task(id: selectedWindow) {
            await preloadWindowTrends()
        }
    }

    private func preloadWindowTrends() async {
        let range = selectedWindow.metricRange
        await store.ensureTrendLoaded(metric: .weight, range: range)
        await store.ensureTrendLoaded(metric: .fitnessAge, range: range)
        await store.ensureTrendLoaded(metric: .heartRate, range: range)
        await store.ensureTrendLoaded(metric: .trainingLoad, range: range)
        await store.ensureTrendLoaded(metric: .sleep, range: range)
    }

    // MARK: - 0.5 Priority Body Focus (`体重趋势` × `身体年龄趋势`)

    private var bodyWeightAndFitnessAgeFocusRow: some View {
        let weightTrend = store.cachedTrend(metric: .weight, range: selectedWindow.metricRange)
        let ageTrend = store.cachedTrend(metric: .fitnessAge, range: selectedWindow.metricRange)

        return HStack(spacing: layout.paneGutter) {
            Button {
                onNavigate(.metricHistory(.weight))
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Image(systemName: "scalemass.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(CarbonTheme.primary)
                        Text("体重趋势")
                            .font(CarbonTheme.Typography.labelLg)
                            .foregroundStyle(CarbonTheme.onSurface)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10))
                            .foregroundStyle(CarbonTheme.onSurfaceVariant)
                    }
                    Text(snap.bodyComposition.weightValueText)
                        .font(CarbonTheme.Typography.monoTitleMd)
                        .monospacedDigit()
                        .foregroundStyle(CarbonTheme.onSurface)
                    Text("区间 \(weightTrend?.extraValue ?? snap.bodyComposition.deltaText) · BMI \(snap.bodyComposition.bmiValueText)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(CarbonTheme.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .carbonCard(topAccent: CarbonTheme.primary, padding: 14)
            }
            .buttonStyle(CarbonPressableStyle())

            Button {
                onNavigate(.metricHistory(.fitnessAge))
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Image(systemName: "figure.cooldown")
                            .font(.system(size: 13))
                            .foregroundStyle(CarbonTheme.secondary)
                        Text("身体年龄")
                            .font(CarbonTheme.Typography.labelLg)
                            .foregroundStyle(CarbonTheme.onSurface)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10))
                            .foregroundStyle(CarbonTheme.onSurfaceVariant)
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(snap.fitnessAgeDetail.fitnessAgeText)
                            .font(CarbonTheme.Typography.monoTitleMd)
                            .monospacedDigit()
                            .foregroundStyle(CarbonTheme.secondary)
                        Text("岁")
                            .font(.system(size: 11))
                            .foregroundStyle(CarbonTheme.onSurfaceVariant)
                    }
                    Text("目标 \(snap.fitnessAgeDetail.achievableAgeText)岁 · 变化 \(ageTrend?.extraValue ?? "0.0 岁")")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(CarbonTheme.onSurfaceVariant)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .carbonCard(topAccent: CarbonTheme.secondary, padding: 14)
            }
            .buttonStyle(CarbonPressableStyle())
        }
    }

    // MARK: - 0. Global Multi-Week Period Switcher (`7天 / 4周 / 3个月`)

    private var windowPickerBar: some View {
        HStack(spacing: 4) {
            ForEach(TrendWindow.allCases) { win in
                let active = selectedWindow == win
                Button {
                    guard selectedWindow != win else { return }
                    CarbonHaptics.selection()
                    withAnimation(CarbonTheme.Motion.stateChange) {
                        selectedWindow = win
                    }
                } label: {
                    Text("\(win.rawValue)全局趋势")
                        .font(CarbonTheme.Typography.labelSm)
                        .foregroundStyle(active ? CarbonTheme.onPrimary : CarbonTheme.onSurfaceVariant)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background {
                            if active {
                                Capsule()
                                    .fill(CarbonTheme.primary)
                                    .matchedGeometryEffect(id: "trendsWindowPill", in: windowNS)
                            }
                        }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(CarbonTheme.surfaceContainer, in: Capsule())
        .overlay {
            Capsule().strokeBorder(CarbonTheme.outlineVariant, lineWidth: 1)
        }
    }

    // MARK: - 1. Recovery Baseline Dual-Trend Card (`夜间 HRV 基线带 × 静息心率对照`)

    private var hrvAndRestingHRBaselineCard: some View {
        let rhrDataset = store.cachedTrend(metric: .heartRate, range: selectedWindow.metricRange)
        let rhrByDate: [String: Double] = Dictionary(
            uniqueKeysWithValues: (rhrDataset?.points ?? []).map { ($0.id, $0.primaryValue) }
        )

        let maxDays = selectedWindow == .sevenDays ? 7 : 28
        let hrvPoints = Array(snap.hrvBaselineTrend.suffix(maxDays))
        let multiDayHRVValues = hrvPoints.map(\.hrvMs)
        let multiDayRHRValues: [Double] = hrvPoints.compactMap { pt in
            pt.restingHR ?? rhrByDate[pt.id]
        }
        let multiDayXLabels: [String] = {
            guard hrvPoints.count >= 2 else { return ["起始", "今日"] }
            let count = min(5, hrvPoints.count)
            let step = Double(hrvPoints.count - 1) / Double(max(1, count - 1))
            return (0..<count).map { i in
                hrvPoints[min(hrvPoints.count - 1, Int((Double(i) * step).rounded()))].dateLabel
            }
        }()

        return VStack(alignment: .leading, spacing: CarbonTheme.Spacing.md) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("恢复基线：HRV × 静息心率")
                        .font(CarbonTheme.Typography.titleMd)
                        .foregroundStyle(CarbonTheme.onSurface)
                    Text("\(snap.hrv.baselineText) · 7日静息均 \(snap.heartRate.sevenDayRestingAvgBPM) bpm")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(CarbonTheme.onSurfaceVariant)
                }
                Spacer()
                HStack(spacing: 4) {
                    ForEach(HRVDisplayMode.allCases) { mode in
                        let active = hrvMode == mode
                        Button {
                            CarbonHaptics.selection()
                            withAnimation(CarbonTheme.Motion.stateChange) {
                                hrvMode = mode
                            }
                        } label: {
                            Text(mode.rawValue)
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(active ? CarbonTheme.onPrimary : CarbonTheme.onSurfaceVariant)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(active ? CarbonTheme.primary : CarbonTheme.surfaceContainerHigh, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            HStack(alignment: .firstTextBaseline) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("\(snap.hrv.lastNightAvgMs)")
                        .font(CarbonTheme.Typography.displayLgMobile)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .foregroundStyle(CarbonTheme.secondary)
                    Text("ms 昨晚均值")
                        .font(CarbonTheme.Typography.bodySm)
                        .foregroundStyle(CarbonTheme.onSurfaceVariant)
                }
                Spacer()
                CarbonStatusBadge(text: snap.hrv.statusLabel)
            }

            if hrvMode == .multiDayBaseline && multiDayHRVValues.count >= 2 {
                TelemetryCurveCanvas(
                    series: [
                        .init(
                            values: multiDayHRVValues,
                            color: CarbonTheme.secondary,
                            lineWidth: 2.5,
                            unitSuffix: "ms",
                            showAreaFill: true
                        ),
                        .init(
                            values: multiDayRHRValues.count >= 2 ? multiDayRHRValues : [Double(snap.heartRate.sevenDayRestingAvgBPM), Double(snap.heartRate.restingBPM)],
                            color: CarbonTheme.hr,
                            lineWidth: 2.0,
                            isDashed: true,
                            unitSuffix: "bpm"
                        ),
                    ],
                    showHorizontalGrid: true,
                    xAxisLabels: multiDayXLabels,
                    highlightBandRange: 0.24...0.74,
                    highlightBandColor: CarbonTheme.secondary,
                    enableScrubbing: true
                )
                .frame(height: 142)

                HStack {
                    Text("● 夜间 HRV 均值 (ms)")
                        .font(CarbonTheme.Typography.bodySm)
                        .foregroundStyle(CarbonTheme.secondary)
                    Spacer()
                    Text("- - 静息心率对照 (bpm)")
                        .font(CarbonTheme.Typography.bodySm)
                        .foregroundStyle(CarbonTheme.hr)
                }
            } else {
                TelemetryCurveCanvas(
                    series: [
                        .init(
                            values: snap.hrv.series.count >= 2 ? snap.hrv.series : [38, 41, 39, 43, 40],
                            color: CarbonTheme.secondary,
                            lineWidth: 2.5,
                            unitSuffix: "ms",
                            showAreaFill: true
                        ),
                    ],
                    showHorizontalGrid: true,
                    xAxisLabels: snap.hrv.xAxisLabels,
                    highlightBandRange: 0.25...0.75,
                    highlightBandColor: CarbonTheme.secondary,
                    enableScrubbing: true
                )
                .frame(height: 136)
            }
        }
        .carbonCard(topAccent: CarbonTheme.secondary)
    }

    // MARK: - 2. Weekly Training Volume Histogram (`周跑量 / 训练时长 / 150m 强度分钟`)

    private var weeklyVolumeHistogramCard: some View {
        let buckets = snap.weeklyVolumes
        let activeBucket = buckets.first(where: { $0.id == pickedWeekID }) ?? buckets.last

        func value(of b: WeeklyVolumeBucket) -> Double {
            switch volumeMode {
            case .runKm: b.runDistanceKm
            case .duration: Double(b.totalDurationMinutes)
            case .intensity: Double(b.intensityMinutes)
            }
        }

        let maxVal = max(
            volumeMode == .intensity ? 160.0 : 10.0,
            (buckets.map(value).max() ?? 10.0) * 1.15
        )

        return VStack(alignment: .leading, spacing: CarbonTheme.Spacing.md) {
            HStack {
                Text("近 6 周运动量积累")
                    .font(CarbonTheme.Typography.titleMd)
                    .foregroundStyle(CarbonTheme.onSurface)
                Spacer()
                HStack(spacing: 4) {
                    ForEach(VolumeMetricMode.allCases) { m in
                        let chosen = volumeMode == m
                        Button {
                            CarbonHaptics.selection()
                            withAnimation(CarbonTheme.Motion.stateChange) {
                                volumeMode = m
                            }
                        } label: {
                            Text(m.rawValue)
                                .font(.system(size: 10.5, weight: .semibold))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .foregroundStyle(chosen ? CarbonTheme.onPrimary : CarbonTheme.onSurfaceVariant)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(chosen ? CarbonTheme.primary : CarbonTheme.surfaceContainerHigh, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if let activeBucket {
                HStack {
                    let headlineVal: String = switch volumeMode {
                    case .runKm: String(format: "%.1f km", activeBucket.runDistanceKm)
                    case .duration: "\(activeBucket.totalDurationMinutes) 分钟"
                    case .intensity: "\(activeBucket.intensityMinutes) / 150 分钟"
                    }
                    Text("\(activeBucket.weekLabel) · \(headlineVal)")
                        .font(CarbonTheme.Typography.monoTitleMd)
                        .monospacedDigit()
                        .foregroundStyle(CarbonTheme.primary)
                    Spacer()
                    Text("\(activeBucket.workoutCount) 次训练")
                        .font(CarbonTheme.Typography.monoSm)
                        .foregroundStyle(CarbonTheme.onSurfaceVariant)
                }
            }

            ZStack {
                CarbonTheme.surfaceContainerLowest
                CarbonWeaveBackground()

                GeometryReader { geo in
                    let padLeft: CGFloat = 38
                    let padRight: CGFloat = 12
                    let padTop: CGFloat = 14
                    let padBottom: CGFloat = 24
                    let plotW = max(1, geo.size.width - padLeft - padRight)
                    let plotH = max(12, geo.size.height - padTop - padBottom)

                    ZStack {
                        Canvas { context, size in
                            for (norm, v) in [(0.0, maxVal), (0.5, maxVal * 0.5), (1.0, 0.0)] {
                                let y = padTop + plotH * CGFloat(norm)
                                var line = Path()
                                line.move(to: CGPoint(x: padLeft, y: y))
                                line.addLine(to: CGPoint(x: padLeft + plotW, y: y))
                                context.stroke(line, with: .color(CarbonTheme.outlineVariant), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                                let lbl = volumeMode == .runKm ? String(format: "%.0f", v) : "\(Int(v.rounded()))"
                                context.draw(
                                    Text(lbl)
                                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(CarbonTheme.onSurfaceVariant),
                                    at: CGPoint(x: padLeft - 6, y: y),
                                    anchor: .trailing
                                )
                            }

                            // WHO 150-min target line for intensity minutes
                            if volumeMode == .intensity {
                                let targetY = padTop + plotH * CGFloat(1.0 - min(1.0, 150.0 / maxVal))
                                var tLine = Path()
                                tLine.move(to: CGPoint(x: padLeft, y: targetY))
                                tLine.addLine(to: CGPoint(x: padLeft + plotW, y: targetY))
                                context.stroke(tLine, with: .color(CarbonTheme.secondary), style: StrokeStyle(lineWidth: 1.3, dash: [5, 3]))
                            }
                        }

                        HStack(alignment: .bottom, spacing: 10) {
                            ForEach(buckets) { b in
                                let ratio = CGFloat(min(1.0, max(0.04, value(of: b) / maxVal)))
                                let isSelected = (pickedWeekID ?? buckets.last?.id) == b.id
                                VStack(spacing: 5) {
                                    Spacer(minLength: 0)
                                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                                        .fill(isSelected ? CarbonTheme.primary : CarbonTheme.secondary.opacity(0.78))
                                        .frame(height: max(5, plotH * ratio))
                                    Text(b.weekLabel)
                                        .font(.system(size: 9.5, weight: isSelected ? .bold : .medium, design: .monospaced))
                                        .foregroundStyle(isSelected ? CarbonTheme.primary : CarbonTheme.onSurfaceVariant)
                                        .frame(height: 14)
                                }
                                .frame(maxWidth: .infinity)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    CarbonHaptics.selection()
                                    withAnimation(CarbonTheme.Motion.press) {
                                        pickedWeekID = b.id
                                    }
                                }
                            }
                        }
                        .padding(.leading, padLeft)
                        .padding(.trailing, padRight)
                        .padding(.top, padTop)
                        .padding(.bottom, 5)
                    }
                }
            }
            .frame(height: 146)
            .clipShape(RoundedRectangle(cornerRadius: CarbonTheme.Radius.md, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: CarbonTheme.Radius.md, style: .continuous)
                    .strokeBorder(CarbonTheme.outlineVariant, lineWidth: 1)
            }
        }
        .carbonCard()
    }

    // MARK: - 3. Training Load Sweet-Spot Channel & 3-System Load Focus (`低有氧 / 高有氧 / 无氧`)

    private var acwrAndLoadFocusCard: some View {
        let loadDataset = store.cachedTrend(metric: .trainingLoad, range: selectedWindow.metricRange)

        return Button {
            onNavigate(.metricHistory(.trainingLoad))
        } label: {
            VStack(alignment: .leading, spacing: CarbonTheme.Spacing.md) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("训练负荷通道与能量焦点")
                            .font(CarbonTheme.Typography.titleMd)
                            .foregroundStyle(CarbonTheme.onSurface)
                        Text("短期 \(snap.trainingStatus.sevenDayLoad) / 长期 \(snap.trainingStatus.chronicLoad) · ACWR \(snap.trainingStatus.acwrPreciseText)")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(CarbonTheme.onSurfaceVariant)
                    }
                    Spacer()
                    HStack(spacing: 4) {
                        Text(snap.trainingStatus.shortStatusWord)
                            .font(CarbonTheme.Typography.labelSm)
                            .foregroundStyle(CarbonTheme.secondary)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(CarbonTheme.onSurfaceVariant)
                    }
                }

                if let pts = loadDataset?.points, pts.count >= 2 {
                    MetricDateTrendCanvas(
                        points: pts,
                        primaryColor: CarbonTheme.primary,
                        secondaryColor: CarbonTheme.secondary,
                        showPointMarkers: pts.count <= 12
                    )
                    .frame(height: 150)
                }

                // 3-Row Garmin Load Focus Balance Bars
                VStack(spacing: 8) {
                    loadFocusRow(label: "低有氧基础", pct: snap.trainingStatus.lowAerobicPct, optimalRange: "30–50%", color: CarbonTheme.primary)
                    loadFocusRow(label: "高有氧阈值", pct: snap.trainingStatus.highAerobicPct, optimalRange: "30–48%", color: CarbonTheme.secondary)
                    loadFocusRow(label: "无氧爆发力", pct: snap.trainingStatus.anaerobicPct, optimalRange: "10–25%", color: CarbonTheme.tertiary)
                }
            }
            .carbonCard()
        }
        .buttonStyle(CarbonPressableStyle())
    }

    private func loadFocusRow(label: String, pct: Int, optimalRange: String, color: Color) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(CarbonTheme.onSurfaceVariant)
                .frame(width: 68, alignment: .leading)

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(CarbonTheme.surfaceContainerHigh)
                    // Optimal sweet-spot bracket
                    Capsule()
                        .strokeBorder(CarbonTheme.onSurface.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
                        .frame(width: geo.size.width * 0.34)
                        .offset(x: geo.size.width * 0.28)
                    Capsule()
                        .fill(color)
                        .frame(width: max(6, geo.size.width * min(1.0, Double(pct) / 70.0)))
                }
            }
            .frame(height: 8)

            Text("\(pct)%")
                .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                .foregroundStyle(color)
                .frame(width: 36, alignment: .trailing)

            Text("目标 \(optimalRange)")
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(CarbonTheme.onSurfaceVariant)
                .frame(width: 66, alignment: .trailing)
        }
    }

    // MARK: - 4. Full 4-Distance Race Predictions (`5K / 10K / 半马 / 全马`) & VO2 Max / Lactate Adaptive Row

    private var fullRacePredictionsAndVO2Card: some View {
        let p = snap.performance
        let hasLactate = !p.ltPaceText.hasPrefix("--")

        return VStack(alignment: .leading, spacing: CarbonTheme.Spacing.md) {
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "stopwatch.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(CarbonTheme.primary)
                    Text("全距离成绩预测与有氧能力")
                        .font(CarbonTheme.Typography.titleMd)
                        .foregroundStyle(CarbonTheme.onSurface)
                }
                Spacer()
                Text(p.vo2MaxSubtitle)
                    .font(CarbonTheme.Typography.monoSm)
                    .foregroundStyle(CarbonTheme.secondary)
            }

            LazyVGrid(
                columns: [
                    GridItem(.flexible(), spacing: 10),
                    GridItem(.flexible(), spacing: 10),
                ],
                spacing: 10
            ) {
                racePredictionTile(distance: "5K 竞速预测", time: p.fiveKPredictionText, pace: p.fiveKPaceText, accent: CarbonTheme.secondary)
                racePredictionTile(distance: "10K 耐力预测", time: p.tenKPredictionText, pace: p.tenKPaceText, accent: CarbonTheme.primary)
                racePredictionTile(distance: "半程马拉松", time: p.halfMarathonPredictionText, pace: p.halfMarathonPaceText, accent: CarbonTheme.onSurface)
                racePredictionTile(distance: "全程马拉松", time: p.marathonPredictionText, pace: p.marathonPaceText, accent: CarbonTheme.tertiary)
            }

            HStack(spacing: 10) {
                if hasLactate {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("乳酸阈值配速 / 心率")
                            .font(.system(size: 11))
                            .foregroundStyle(CarbonTheme.onSurfaceVariant)
                        Text("\(p.ltPaceText) · \(p.ltHeartRateText)")
                            .font(CarbonTheme.Typography.monoSm)
                            .foregroundStyle(CarbonTheme.primary)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("体能年龄进化目标")
                            .font(.system(size: 11))
                            .foregroundStyle(CarbonTheme.onSurfaceVariant)
                        Text("\(snap.fitnessAgeDetail.fitnessAgeText) 岁 → 目标 \(snap.fitnessAgeDetail.achievableAgeText) 岁")
                            .font(CarbonTheme.Typography.monoSm)
                            .foregroundStyle(CarbonTheme.secondary)
                    }
                }
                Spacer()
                Text("基于 \(snap.deviceModelCode) Firstbeat 模型")
                    .font(.system(size: 10.5))
                    .foregroundStyle(CarbonTheme.onSurfaceVariant)
            }
            .padding(10)
            .background(CarbonTheme.surfaceContainerHigh, in: RoundedRectangle(cornerRadius: 10))
        }
        .carbonCard(topAccent: CarbonTheme.primary)
    }

    private func racePredictionTile(distance: String, time: String, pace: String, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(distance)
                .font(.system(size: 11))
                .foregroundStyle(CarbonTheme.onSurfaceVariant)
            Text(time)
                .font(CarbonTheme.Typography.monoTitleMd)
                .monospacedDigit()
                .foregroundStyle(accent)
            Text("配速 \(pace)")
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(CarbonTheme.onSurfaceVariant)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(11)
        .background(CarbonTheme.surfaceContainerHigh, in: RoundedRectangle(cornerRadius: CarbonTheme.Radius.md))
    }

    // MARK: - 5. Sleep Coach Consistency & Body Weight Slope

    private var sleepDebtAndBodySlopeCard: some View {
        let sleepTrend = store.cachedTrend(metric: .sleep, range: selectedWindow.metricRange)
        let weightTrend = store.cachedTrend(metric: .weight, range: selectedWindow.metricRange)

        return HStack(spacing: layout.paneGutter) {
            Button {
                onNavigate(.metricHistory(.sleep))
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Image(systemName: "moon.zzz.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(CarbonTheme.sleep)
                        Text("睡眠周期均值")
                            .font(CarbonTheme.Typography.labelLg)
                            .foregroundStyle(CarbonTheme.onSurface)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10))
                            .foregroundStyle(CarbonTheme.onSurfaceVariant)
                    }
                    Text(sleepTrend?.averageValue ?? "\(snap.sleep.score) 分")
                        .font(CarbonTheme.Typography.monoTitleMd)
                        .foregroundStyle(CarbonTheme.sleep)
                    Text("今晚建议 \(snap.sleep.coach.recommendedDurationText)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(CarbonTheme.onSurfaceVariant)
                }
                .carbonCard(padding: 14)
            }
            .buttonStyle(CarbonPressableStyle())

            Button {
                onNavigate(.metricHistory(.weight))
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Image(systemName: "scalemass.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(CarbonTheme.primary)
                        Text("体重区间变化")
                            .font(CarbonTheme.Typography.labelLg)
                            .foregroundStyle(CarbonTheme.onSurface)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10))
                            .foregroundStyle(CarbonTheme.onSurfaceVariant)
                    }
                    Text(snap.bodyComposition.weightValueText)
                        .font(CarbonTheme.Typography.monoTitleMd)
                        .foregroundStyle(CarbonTheme.onSurface)
                    Text("区间 \(weightTrend?.extraValue ?? snap.bodyComposition.deltaText) · BMI \(snap.bodyComposition.bmiValueText)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(CarbonTheme.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .carbonCard(padding: 14)
            }
            .buttonStyle(CarbonPressableStyle())
        }
    }
}
