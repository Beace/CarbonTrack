import SwiftUI

/// Screen 1: `今日概览` — Complete Garmin Connect Overview in Ducati Corse × Carbon Black Instrumentation.
/// Prioritizes `体重` & `身体年龄` right below Training Readiness, and every metric drills down into
/// `MetricHistoryDetailView` supporting `今日 / 7天 / 1个月 / 3个月 / 6个月 / 1年` curves with year switching.
struct MyDayView: View {
    let store: CarbonTrackStore
    let onNavigate: (TelemetryRoute) -> Void

    @Environment(\.carbonAdaptiveLayout) private var layout
    @State private var isShowingWeightSheet = false

    private var snap: TelemetrySnapshot { store.snapshot }

    private let twoColumns = [
        GridItem(.flexible(), spacing: CarbonTheme.Spacing.md),
        GridItem(.flexible(), spacing: CarbonTheme.Spacing.md),
    ]

    var body: some View {
        ScrollViewReader { scrollProxy in
            ScrollView {
                VStack(alignment: .leading, spacing: CarbonTheme.Spacing.section) {
                if let feedback = store.actionFeedbackBanner {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.seal.fill")
                            .foregroundStyle(CarbonTheme.secondary)
                        Text(feedback)
                            .font(CarbonTheme.Typography.labelSm)
                            .foregroundStyle(CarbonTheme.onSurface)
                        Spacer()
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(CarbonTheme.surfaceContainerHigh, in: Capsule())
                    .overlay {
                        Capsule().strokeBorder(CarbonTheme.secondary.opacity(0.6), lineWidth: 1)
                    }
                    .transition(.move(edge: .top).combined(with: .opacity))
                }

                if let errorMsg = store.lastSyncErrorMessage {
                    syncErrorBanner(errorMsg)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }

                if layout.isDuoExpanded {
                    // iPhone Duo Unfolded Dual-Pane Bento Cockpit (cleanly flanks vertical hinge crease)
                    HStack(alignment: .top, spacing: layout.paneGutter) {
                        VStack(alignment: .leading, spacing: CarbonTheme.Spacing.section) {
                            readinessHeroCard
                            bodyBatteryFocusCard
                            sleepScoreHypnogramCard
                        }
                        .frame(maxWidth: .infinity, alignment: .top)

                        VStack(alignment: .leading, spacing: CarbonTheme.Spacing.section) {
                            conditioningGridSection
                            trainingLoadFocusCard
                            dailyBiometricsGridSection
                            spo2AndHydrationGridSection
                        }
                        .frame(maxWidth: .infinity, alignment: .top)
                    }
                } else {
                    readinessHeroCard
                    conditioningGridSection
                    heroFocusSection
                    dailyBiometricsGridSection
                        .id("biometrics-grid")
                    sleepScoreHypnogramCard
                    spo2AndHydrationGridSection
                }
            }
            .frame(maxWidth: layout.readableContentMaxWidth)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, layout.horizontalPadding)
            .padding(.top, CarbonTheme.Spacing.lg)
            .padding(.bottom, layout.bottomContentInset)
            }
            #if DEBUG
            .onAppear {
                if ProcessInfo.processInfo.arguments.contains("--scroll-to-biometrics") {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        withAnimation(.easeOut(duration: 0.2)) {
                            scrollProxy.scrollTo("biometrics-grid", anchor: .top)
                        }
                    }
                }
            }
            #endif
        }
        .refreshable {
            await store.syncNow()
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
    }

    // MARK: - Sync Error Banner

    private func syncErrorBanner(_ message: String) -> some View {
        Button {
            store.isShowingSyncSheet = true
        } label: {
            HStack(spacing: CarbonTheme.Spacing.sm) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(CarbonTheme.error)
                Text(message)
                    .font(CarbonTheme.Typography.bodySm)
                    .foregroundStyle(CarbonTheme.onErrorContainer)
                    .lineLimit(2)
                Spacer(minLength: 4)
                Text(tr("设置", "Settings"))
                    .font(CarbonTheme.Typography.labelSm)
                    .foregroundStyle(CarbonTheme.error)
            }
            .padding(CarbonTheme.Spacing.md)
            .background(CarbonTheme.errorContainer, in: RoundedRectangle(cornerRadius: CarbonTheme.Radius.md))
        }
        .buttonStyle(CarbonPressableStyle())
    }

    // MARK: - Section 0: FR255 Unlocked Training Readiness (`训练准备度 0–100`)

    private var readinessHeroCard: some View {
        let r = snap.readiness
        let tierTint: Color = switch r.score {
        case 80...: CarbonTheme.secondary
        case 62..<80: CarbonTheme.primary
        case 45..<62: CarbonTheme.tertiary
        default: CarbonTheme.hr
        }

        return VStack(alignment: .leading, spacing: CarbonTheme.Spacing.md) {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(CarbonTheme.primary)
                    Text(tr("综合训练准备度", "Training Readiness"))
                        .font(CarbonTheme.Typography.titleMd)
                        .foregroundStyle(CarbonTheme.onSurface)
                        .lineLimit(1)
                        .minimumScaleFactor(0.86)
                        .layoutPriority(1)
                    if r.isSynthesizedForFR255 {
                        Text(tr("FR255 越级合成", "FR255 · 6F"))
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .foregroundStyle(CarbonTheme.primary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(CarbonTheme.primary.opacity(0.14), in: Capsule())
                    }
                }
                Spacer(minLength: 4)
                CarbonStatusBadge(
                    text: r.tierLabel,
                    background: tierTint.opacity(0.20),
                    foreground: tierTint
                )
            }

            HStack(alignment: .center, spacing: CarbonTheme.Spacing.md) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("\(r.score)")
                        .font(.system(size: 38, weight: .bold, design: .monospaced))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .foregroundStyle(tierTint)
                    Text("/100")
                        .font(CarbonTheme.Typography.monoSm)
                        .foregroundStyle(CarbonTheme.onSurfaceVariant)
                }

                Text(tl(r.headlineAdvice))
                    .font(CarbonTheme.Typography.bodySm)
                    .foregroundStyle(CarbonTheme.onSurfaceVariant)
                    .fixedSize(horizontal: false, vertical: true)
            }

            LazyVGrid(
                columns: [
                    GridItem(.flexible(), spacing: 6),
                    GridItem(.flexible(), spacing: 6),
                    GridItem(.flexible(), spacing: 6),
                ],
                spacing: 6
            ) {
                ForEach(r.factors) { fac in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tl(fac.label))
                            .font(.system(size: 10))
                            .foregroundStyle(CarbonTheme.onSurfaceVariant)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                        HStack(spacing: 4) {
                            Circle()
                                .fill(fac.score >= 75 ? CarbonTheme.secondary : (fac.score >= 55 ? CarbonTheme.tertiary : CarbonTheme.hr))
                                .frame(width: 6, height: 6)
                            Text(tl(fac.valueText))
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .monospacedDigit()
                                .foregroundStyle(CarbonTheme.onSurface)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(CarbonTheme.surfaceContainerHigh, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
            }
        }
        .carbonCard(topAccent: tierTint, hasCarbonWeave: true)
        .carbonStagger(0)
    }

    // MARK: - Section 1: 今日焦点 (Card 1: 身体电量 + Card 2: 训练负荷)

    private var heroFocusSection: some View {
        VStack(alignment: .leading, spacing: CarbonTheme.Spacing.md) {
            HStack {
                Text(tr("今日焦点", "Today's Focus"))
                    .font(CarbonTheme.Typography.titleMd)
                    .foregroundStyle(CarbonTheme.onSurface)
                    .lineLimit(1)
                Spacer()
                Text(tl(snap.dateHeaderText))
                    .font(CarbonTheme.Typography.bodySm)
                    .foregroundStyle(CarbonTheme.onSurfaceVariant)
                    .lineLimit(1)
            }
            .carbonStagger(0)

            bodyBatteryFocusCard
            trainingLoadFocusCard
        }
    }

    // Card 1: 身体电量 (Body Battery) -> MetricHistoryDetailView(.bodyBattery)
    private var bodyBatteryFocusCard: some View {
        Button {
                onNavigate(.metricHistory(.bodyBattery))
            } label: {
                VStack(alignment: .leading, spacing: CarbonTheme.Spacing.md) {
                    HStack {
                        HStack(spacing: CarbonTheme.Spacing.sm) {
                            Image(systemName: "bolt.fill")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(CarbonTheme.secondary)
                                .symbolEffect(.bounce, value: snap.bodyBattery.currentScore)
                            Text(tr("身体电量", "Body Battery"))
                                .font(CarbonTheme.Typography.titleMd)
                                .foregroundStyle(CarbonTheme.onSurface)
                                .lineLimit(1)
                                .minimumScaleFactor(0.88)
                        }
                        .layoutPriority(1)
                        Spacer()
                        HStack(spacing: 6) {
                            CarbonStatusBadge(text: snap.bodyBattery.statusLabel)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(CarbonTheme.onSurfaceVariant)
                        }
                    }

                    HStack(alignment: .bottom, spacing: CarbonTheme.Spacing.md) {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(alignment: .firstTextBaseline, spacing: CarbonTheme.Spacing.xs) {
                                Text("\(snap.bodyBattery.currentScore)")
                                    .font(CarbonTheme.Typography.displayLgMobile)
                                    .monospacedDigit()
                                    .contentTransition(.numericText())
                                    .foregroundStyle(CarbonTheme.secondary)
                                Text("/ 100")
                                    .font(CarbonTheme.Typography.bodySm)
                                    .monospacedDigit()
                                    .foregroundStyle(CarbonTheme.onSurfaceVariant)
                            }
                            HStack(spacing: 6) {
                                Text(tr("+\(snap.bodyBattery.sleepCharge) 充能", "+\(snap.bodyBattery.sleepCharge) Chg"))
                                    .foregroundStyle(CarbonTheme.secondary)
                                Text(tr("-\(abs(snap.bodyBattery.activityDrain)) 耗能", "-\(abs(snap.bodyBattery.activityDrain)) Drain"))
                                    .foregroundStyle(CarbonTheme.onSurfaceVariant)
                                if let sampleClock = snap.bodyBattery.latestSampleTimeText {
                                    Text(tr("· 采样 \(sampleClock)", "· \(sampleClock)"))
                                        .foregroundStyle(CarbonTheme.onSurfaceVariant.opacity(0.85))
                                }
                            }
                            .font(CarbonTheme.Typography.bodySm)
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                        }

                        Spacer(minLength: 4)

                        DucatiArcGauge(score: snap.bodyBattery.currentScore)
                    }

                    if !snap.bodyBattery.factorEvents.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(snap.bodyBattery.factorEvents.prefix(4)) { ev in
                                    let isPos = ev.deltaScore >= 0
                                    Text("\(tl(ev.title)) \(isPos ? "+" : "")\(ev.deltaScore)")
                                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(isPos ? CarbonTheme.secondary : CarbonTheme.tertiary)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(CarbonTheme.surfaceContainerHigh, in: Capsule())
                                }
                            }
                        }
                    }
                }
                .carbonCard(topAccent: CarbonTheme.primary)
            }
            .buttonStyle(CarbonPressableStyle())
            .carbonStagger(1)
    }

    // Card 2: 训练负荷 (Training Load & ACWR) -> MetricHistoryDetailView(.trainingLoad)
    private var trainingLoadFocusCard: some View {
        Button {
                onNavigate(.metricHistory(.trainingLoad))
            } label: {
                VStack(alignment: .leading, spacing: CarbonTheme.Spacing.md) {
                    HStack {
                        HStack(spacing: CarbonTheme.Spacing.sm) {
                            Image(systemName: "gauge.with.dots.needle.67percent")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(CarbonTheme.primary)
                            Text(tr("训练负荷", "Training Load"))
                                .font(CarbonTheme.Typography.titleMd)
                                .foregroundStyle(CarbonTheme.onSurface)
                                .lineLimit(1)
                                .minimumScaleFactor(0.88)
                        }
                        .layoutPriority(1)
                        Spacer()
                        HStack(spacing: 6) {
                            Text(tl(snap.trainingStatus.shortStatusWord))
                                .font(CarbonTheme.Typography.labelSm)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .foregroundStyle(CarbonTheme.secondary)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(CarbonTheme.onSurfaceVariant)
                        }
                    }

                    HStack(alignment: .bottom) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(snap.trainingStatus.acuteChronicRatioText)
                                .font(CarbonTheme.Typography.monoMetric)
                                .monospacedDigit()
                                .contentTransition(.numericText())
                                .foregroundStyle(CarbonTheme.onSurface)
                            Text(tr("短期/长期负荷", "Acute / Chronic"))
                                .font(CarbonTheme.Typography.bodySm)
                                .foregroundStyle(CarbonTheme.onSurfaceVariant)
                        }

                        Spacer()

                        VStack(alignment: .trailing, spacing: 2) {
                            Text(snap.trainingStatus.acwrText)
                                .font(CarbonTheme.Typography.monoMetric)
                                .monospacedDigit()
                                .contentTransition(.numericText())
                                .foregroundStyle(CarbonTheme.primary)
                            Text(tr("负荷比 (ACWR)", "Load Ratio (ACWR)"))
                                .font(CarbonTheme.Typography.bodySm)
                                .foregroundStyle(CarbonTheme.onSurfaceVariant)
                        }
                    }

                    VStack(alignment: .leading, spacing: CarbonTheme.Spacing.xs) {
                        AnimatedSegmentedBar(
                            segments: [
                                .init(id: "low", weight: Double(snap.trainingStatus.lowAerobicPct), color: CarbonTheme.primary),
                                .init(id: "high", weight: Double(snap.trainingStatus.highAerobicPct), color: CarbonTheme.secondary),
                                .init(id: "ana", weight: Double(snap.trainingStatus.anaerobicPct), color: CarbonTheme.tertiary),
                            ],
                            height: 8
                        )

                        Text(snap.trainingStatus.balanceSummaryText)
                            .font(CarbonTheme.Typography.bodySm)
                            .monospacedDigit()
                            .foregroundStyle(CarbonTheme.onSurfaceVariant)
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                    }
                }
                .carbonCard()
            }
            .buttonStyle(CarbonPressableStyle())
            .carbonStagger(2)
    }

    // MARK: - Section 2: 核心指标概览 (Card 3 心率, Card 4 热量消耗, Card 5 压力, Card 6 步数)

    private var dailyBiometricsGridSection: some View {
        VStack(alignment: .leading, spacing: CarbonTheme.Spacing.md) {
            HStack {
                Text(tr("概览指标", "At a Glance"))
                    .font(CarbonTheme.Typography.titleMd)
                    .foregroundStyle(CarbonTheme.onSurface)
                    .lineLimit(1)
                Spacer()
                Text(tr("点击查看多周期趋势曲线", "Multi-Range Trends"))
                    .font(CarbonTheme.Typography.bodySm)
                    .foregroundStyle(CarbonTheme.primary)
                    .lineLimit(1)
            }
            .carbonStagger(3)

            LazyVGrid(columns: twoColumns, spacing: CarbonTheme.Spacing.md) {
                heartRateOverviewTile
                    .carbonStagger(3)

                caloriesOverviewTile
                    .carbonStagger(3)

                stressOverviewTile
                    .carbonStagger(4)

                stepsOverviewTile
                    .carbonStagger(4)
            }
        }
    }

    // Card 3: 心率 (1Hz Live BLE `0x180D` Stream from FR255 when active, with seamless Garmin Cloud fallback)
    private var heartRateOverviewTile: some View {
        let ble = store.bleHeartRate
        let isBLELive = ble.isStreamingLive
        let freshness = snap.heartRate.freshnessState(isDemo: snap.isDemoData)
        let lastBPM = snap.heartRate.currentBPM > 0 ? snap.heartRate.currentBPM : snap.heartRate.restingBPM
        let rhr = snap.heartRate.restingBPM > 0 ? snap.heartRate.restingBPM : lastBPM
        let sampleClock = snap.heartRate.latestSampleTimeText ?? tr("上次", "Prev")

        let heroBPM: Int = if isBLELive, let live = ble.liveBPM {
            live
        } else if freshness == .liveRecent {
            lastBPM
        } else {
            rhr
        }

        let statusLineText: String = if isBLELive {
            if let rr = ble.latestRRIntervalMs {
                tr(
                    "\(ble.shortDeviceLabel(ble.connectedDeviceName)) 秒级直连 · RR \(rr)ms",
                    "\(ble.shortDeviceLabel(ble.connectedDeviceName)) Live BLE · RR \(rr)ms"
                )
            } else {
                tr(
                    "\(ble.shortDeviceLabel(ble.connectedDeviceName)) 蓝牙秒级直连",
                    "\(ble.shortDeviceLabel(ble.connectedDeviceName)) Live BLE"
                )
            }
        } else {
            switch freshness {
            case .liveRecent:
                snap.heartRate.latestSampleTimeText.map { tr("最新云端采样 \($0)", "Latest Sync \($0)") } ?? tr("最新同步心率", "Synced Heart Rate")
            case .offWrist:
                tr("今日静息 · 未佩戴 (\(sampleClock) \(lastBPM))", "RHR · Off Wrist (\(sampleClock) \(lastBPM))")
            case .awaitingWatchUpload:
                tr("今日静息 · 上次 \(sampleClock) (\(lastBPM))", "Today RHR · Last \(sampleClock) (\(lastBPM))")
            }
        }

        let bottomLineText: String = if isBLELive || freshness == .liveRecent {
            tr(
                "\(rhr) bpm 静止 · 7日均 \(snap.heartRate.sevenDayRestingAvgBPM)",
                "\(rhr) bpm RHR · 7D Avg \(snap.heartRate.sevenDayRestingAvgBPM)"
            )
        } else {
            tr(
                "过去7天平均静息 \(snap.heartRate.sevenDayRestingAvgBPM) bpm",
                "7D Avg Resting \(snap.heartRate.sevenDayRestingAvgBPM) bpm"
            )
        }

        let sparkValues: [Double] = {
            if isBLELive, ble.liveRecentSeries.count >= 4 {
                return ble.liveRecentSeries
            }
            let base = snap.heartRate.lastFourHoursSeries.isEmpty ? snap.heartRate.series : snap.heartRate.lastFourHoursSeries
            if isBLELive, let live = ble.liveBPM {
                return Array((base + [Double(live)]).suffix(28))
            }
            return base
        }()

        return Button {
            onNavigate(.metricHistory(.heartRate))
        } label: {
            VStack(alignment: .leading, spacing: CarbonTheme.Spacing.sm) {
                HStack(spacing: 6) {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(CarbonTheme.hr)
                        .symbolEffect(.pulse, isActive: isBLELive)
                    Text(tr("心率", "Heart Rate"))
                        .font(CarbonTheme.Typography.titleMd)
                        .foregroundStyle(CarbonTheme.onSurface)
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    if isBLELive {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(CarbonTheme.secondary)
                                .frame(width: 6, height: 6)
                            Text(tr("实时", "LIVE"))
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(CarbonTheme.secondary)
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(CarbonTheme.secondary.opacity(0.14), in: Capsule())
                    }
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(CarbonTheme.onSurfaceVariant)
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("\(heroBPM)")
                            .font(CarbonTheme.Typography.monoMetric)
                            .monospacedDigit()
                            .contentTransition(.numericText())
                            .animation(CarbonTheme.Motion.press, value: heroBPM)
                            .foregroundStyle(CarbonTheme.hr)
                        Text("bpm")
                            .font(CarbonTheme.Typography.bodySm)
                            .foregroundStyle(CarbonTheme.onSurfaceVariant)
                    }

                    Text(statusLineText)
                        .font(Font(UIFont.monospacedSystemFont(ofSize: 10.5, weight: .medium)))
                        .foregroundStyle(
                            isBLELive
                                ? CarbonTheme.secondary
                                : (freshness == .liveRecent ? CarbonTheme.onSurfaceVariant : CarbonTheme.tertiary)
                        )
                        .lineLimit(1)
                        .minimumScaleFactor(0.80)

                    Text(bottomLineText)
                        .font(Font(UIFont.monospacedSystemFont(ofSize: 11.5, weight: .semibold)))
                        .foregroundStyle(CarbonTheme.onSurface)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }

                Spacer(minLength: 2)

                MiniSparklineLine(
                    values: sparkValues,
                    color: CarbonTheme.hr
                )
                .frame(height: 28)

                Text(isBLELive && ble.liveRecentSeries.count >= 4 ? tr("蓝牙实时脉搏波形", "Live BLE Pulse") : tr("过去 4 小时", "Last 4 Hours"))
                    .font(.system(size: 10))
                    .foregroundStyle(isBLELive ? CarbonTheme.secondary : CarbonTheme.onSurfaceVariant)
            }
            .frame(minHeight: 168)
            .carbonCard(padding: 14)
        }
        .buttonStyle(CarbonPressableStyle())
    }

    // Card 4: 热量消耗 (Total + Active vs BMR Resting split)
    private var caloriesOverviewTile: some View {
        Button {
            onNavigate(.metricHistory(.calories))
        } label: {
            VStack(alignment: .leading, spacing: CarbonTheme.Spacing.sm) {
                tileHeader(title: tr("热量消耗", "Calories"), symbol: "flame.fill", tint: CarbonTheme.secondary)

                VStack(alignment: .leading, spacing: 2) {
                    Text(snap.calories.formattedTotal)
                        .font(CarbonTheme.Typography.monoMetric)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .foregroundStyle(CarbonTheme.onSurface)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Text(tr("总千卡 (kcal)", "Total kcal"))
                        .font(.system(size: 11))
                        .foregroundStyle(CarbonTheme.onSurfaceVariant)
                }

                Spacer(minLength: 4)

                AnimatedSegmentedBar(
                    segments: [
                        .init(id: "act", weight: max(15, Double(snap.calories.activeKcal)), color: CarbonTheme.primary),
                        .init(id: "bmr", weight: max(100, Double(snap.calories.bmrKcal)), color: CarbonTheme.secondary),
                    ],
                    height: 7,
                    interSegmentSpacing: 3
                )

                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("\(snap.calories.activeKcal)")
                            .font(CarbonTheme.Typography.monoSm)
                            .monospacedDigit()
                            .foregroundStyle(CarbonTheme.primary)
                        Text(tr("运动", "Active"))
                            .font(.system(size: 10))
                            .foregroundStyle(CarbonTheme.onSurfaceVariant)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 1) {
                        Text("\(snap.calories.bmrKcal)")
                            .font(CarbonTheme.Typography.monoSm)
                            .monospacedDigit()
                            .foregroundStyle(CarbonTheme.onSurface)
                        Text(tr("静息消耗", "Resting"))
                            .font(.system(size: 10))
                            .foregroundStyle(CarbonTheme.onSurfaceVariant)
                    }
                }
            }
            .frame(minHeight: 168)
            .carbonCard(padding: 14)
        }
        .buttonStyle(CarbonPressableStyle())
    }

    // Card 5: 压力 (Centered 88pt Segmented Ring + Score + Intraday Mini Bars)
    private var stressOverviewTile: some View {
        let restAndLow = min(0.96, max(0.14, snap.stress.restFraction + snap.stress.lowFraction))
        let medAndHighEnd = min(0.99, restAndLow + max(0.06, snap.stress.mediumHighFraction))

        return Button {
            onNavigate(.metricHistory(.stress))
        } label: {
            VStack(alignment: .leading, spacing: CarbonTheme.Spacing.sm) {
                tileHeader(title: tr("压力", "Stress"), symbol: "brain.head.profile", tint: CarbonTheme.tertiary)

                ZStack {
                    Circle()
                        .stroke(CarbonTheme.surfaceContainerHighest, lineWidth: 7)
                    Circle()
                        .trim(from: 0, to: restAndLow)
                        .stroke(CarbonTheme.secondary, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Circle()
                        .trim(from: min(0.86, restAndLow), to: medAndHighEnd)
                        .stroke(CarbonTheme.tertiary, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                        .rotationEffect(.degrees(-90))

                    VStack(spacing: 1) {
                        Text("\(snap.stress.averageScore)")
                            .font(.system(size: 22, weight: .bold, design: .monospaced))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                            .foregroundStyle(CarbonTheme.tertiary)
                        Text(tr("均压", "AVG"))
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(CarbonTheme.onSurfaceVariant)
                    }
                }
                .frame(width: 88, height: 88)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)

                VStack(spacing: 4) {
                    MiniStressWaveformBars(values: snap.stress.stressSeries)
                        .frame(height: 18)

                    HStack {
                        Text("00:00")
                        Spacer()
                        Text(tr("放松 \(snap.stress.restDurationText)", "Rest \(snap.stress.restDurationText)"))
                            .lineLimit(1)
                    }
                    .font(.system(size: 10))
                    .foregroundStyle(CarbonTheme.onSurfaceVariant)
                }
                .frame(height: 36, alignment: .bottom)
            }
            .frame(minHeight: 192)
            .carbonCard(padding: 14)
        }
        .buttonStyle(CarbonPressableStyle())
    }

    // Card 6: 步数 (Centered 88pt Goal Progress Ring + Goal Subcaption + 7-Day `✓` Streak)
    private var stepsOverviewTile: some View {
        Button {
            onNavigate(.metricHistory(.steps))
        } label: {
            VStack(alignment: .leading, spacing: CarbonTheme.Spacing.sm) {
                tileHeader(title: tr("步数", "Steps"), symbol: "figure.walk", tint: CarbonTheme.secondary)

                ZStack {
                    Circle()
                        .stroke(CarbonTheme.surfaceContainerHighest, lineWidth: 7)
                    Circle()
                        .trim(from: 0, to: max(0.04, snap.steps.goalProgress))
                        .stroke(CarbonTheme.primary, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                        .rotationEffect(.degrees(-90))

                    VStack(spacing: 1.5) {
                        Text(snap.steps.formattedSteps)
                            .font(.system(size: 16.5, weight: .bold, design: .monospaced))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                            .foregroundStyle(CarbonTheme.onSurface)
                            .lineLimit(1)
                            .minimumScaleFactor(0.72)
                            .padding(.horizontal, 8)
                        Text("/ \(snap.steps.formattedGoal)")
                            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(CarbonTheme.onSurfaceVariant)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                }
                .frame(width: 88, height: 88)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)

                VStack(spacing: 4) {
                    if !snap.steps.recentWeekDays.isEmpty {
                        HStack(spacing: 0) {
                            ForEach(snap.steps.recentWeekDays) { day in
                                ZStack {
                                    if day.isGoalMet && !day.isToday {
                                        Circle()
                                            .fill(CarbonTheme.secondary.opacity(0.15))
                                            .frame(width: 16, height: 16)
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 8.5, weight: .bold))
                                            .foregroundStyle(CarbonTheme.secondary)
                                    } else {
                                        Text(tl(day.shortWeekday))
                                            .font(.system(size: 10, weight: day.isToday ? .bold : .medium))
                                            .foregroundStyle(day.isToday ? CarbonTheme.primary : CarbonTheme.onSurfaceVariant)
                                    }
                                }
                                .frame(maxWidth: .infinity)
                                .frame(height: 18)
                            }
                        }
                    }

                    HStack {
                        Text(tr("7天达标", "7D Streak"))
                        Spacer(minLength: 4)
                        Text(tr("目标 \(snap.steps.formattedGoal)", "Goal \(snap.steps.formattedGoal)"))
                            .monospacedDigit()
                            .lineLimit(1)
                    }
                    .font(.system(size: 10))
                    .foregroundStyle(CarbonTheme.onSurfaceVariant)
                }
                .frame(height: 36, alignment: .bottom)
            }
            .frame(minHeight: 192)
            .carbonCard(padding: 14)
        }
        .buttonStyle(CarbonPressableStyle())
    }

    // MARK: - Section 3: Card 7 睡眠分数 (`Sleep Score` + Multi-Height Hypnogram)

    private var sleepScoreHypnogramCard: some View {
        Button {
            onNavigate(.metricHistory(.sleep))
        } label: {
            VStack(alignment: .leading, spacing: CarbonTheme.Spacing.md) {
                HStack {
                    HStack(spacing: CarbonTheme.Spacing.sm) {
                        Image(systemName: "moon.zzz.fill")
                            .font(.system(size: 15))
                            .foregroundStyle(CarbonTheme.sleep)
                        Text(tr("睡眠分数", "Sleep Score"))
                            .font(CarbonTheme.Typography.titleMd)
                            .foregroundStyle(CarbonTheme.onSurface)
                            .lineLimit(1)
                            .minimumScaleFactor(0.88)
                    }
                    .layoutPriority(1)
                    Spacer()
                    HStack(spacing: 6) {
                        Text("HRV \(snap.hrv.lastNightAvgMs) ms")
                            .font(CarbonTheme.Typography.monoSm)
                            .foregroundStyle(CarbonTheme.secondary)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(CarbonTheme.onSurfaceVariant)
                        }
                }

                HStack(alignment: .firstTextBaseline) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("\(snap.sleep.score)")
                            .font(CarbonTheme.Typography.displayLgMobile)
                            .monospacedDigit()
                            .contentTransition(.numericText())
                            .foregroundStyle(CarbonTheme.sleep)
                        Text(tr("分", "pts"))
                            .font(CarbonTheme.Typography.bodySm)
                            .foregroundStyle(CarbonTheme.onSurfaceVariant)
                    }

                    Spacer()

                    VStack(alignment: .trailing, spacing: 2) {
                        Text(snap.sleep.localizedDurationText)
                            .font(CarbonTheme.Typography.titleMd)
                            .monospacedDigit()
                            .foregroundStyle(CarbonTheme.onSurface)
                        Text(tr("持续时间", "Duration"))
                            .font(CarbonTheme.Typography.bodySm)
                            .foregroundStyle(CarbonTheme.onSurfaceVariant)
                    }
                }

                SleepHypnogramView(stages: snap.sleep.stages)
                    .frame(height: 58)

                HStack {
                    Text(snap.sleep.bedtimeText)
                    Spacer()
                    Text(tr("深睡 \(snap.sleep.deepDurationText) · REM \(snap.sleep.remDurationText)", "Deep \(snap.sleep.deepDurationText) · REM \(snap.sleep.remDurationText)"))
                        .foregroundStyle(CarbonTheme.sleep)
                    Spacer()
                    Text(snap.sleep.wakeTimeText)
                }
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundStyle(CarbonTheme.onSurfaceVariant)

                HStack(spacing: 8) {
                    Image(systemName: "sparkles.tv")
                        .font(.system(size: 11))
                        .foregroundStyle(CarbonTheme.sleep)
                    Text(tr("睡眠教练：今晚建议 \(snap.sleep.coach.recommendedDurationText)", "Sleep Coach: Tonight \(snap.sleep.coach.recommendedDurationText)"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(CarbonTheme.onSurface)
                        .lineLimit(1)
                        .minimumScaleFactor(0.84)
                    Spacer(minLength: 4)
                    if snap.sleep.coach.totalNapMinutes > 0 {
                        Text(tr("小睡 \(snap.sleep.coach.totalNapMinutes)m", "Nap \(snap.sleep.coach.totalNapMinutes)m"))
                            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .foregroundStyle(CarbonTheme.secondary)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(CarbonTheme.secondary.opacity(0.15), in: Capsule())
                    }
                }
                .padding(.top, 2)
            }
            .carbonCard()
        }
        .buttonStyle(CarbonPressableStyle())
        .carbonStagger(5)
    }

    // MARK: - Section 3.5: 血氧呼吸 & 饮水快捷打卡 (`SpO2 / Respiration` + `Hydration +250ml`)

    private var spo2AndHydrationGridSection: some View {
        LazyVGrid(columns: twoColumns, spacing: CarbonTheme.Spacing.md) {
            Button {
                onNavigate(.metricHistory(.spo2))
            } label: {
                VStack(alignment: .leading, spacing: CarbonTheme.Spacing.sm) {
                    tileHeader(title: tr("血氧与呼吸", "SpO2 & Resp."), symbol: "lungs.fill", tint: CarbonTheme.secondary)

                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text("\(snap.spo2Respiration.averageSpO2)%")
                            .font(CarbonTheme.Typography.monoMetric)
                            .monospacedDigit()
                            .contentTransition(.numericText())
                            .foregroundStyle(CarbonTheme.secondary)
                        Text("SpO2")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(CarbonTheme.onSurfaceVariant)
                    }

                    Text(tr("最低 \(snap.spo2Respiration.lowestSpO2)% · 睡眠 \(snap.spo2Respiration.sleepSpO2)%", "Low \(snap.spo2Respiration.lowestSpO2)% · Sleep \(snap.spo2Respiration.sleepSpO2)%"))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(CarbonTheme.onSurfaceVariant)
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)

                    Spacer(minLength: 2)

                    HStack {
                        Text(tr(String(format: "睡眠呼吸 %.1f", snap.spo2Respiration.sleepRespiration), String(format: "Sleep Resp %.1f", snap.spo2Respiration.sleepRespiration)))
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(CarbonTheme.onSurface)
                            .lineLimit(1)
                            .minimumScaleFactor(0.84)
                        Spacer(minLength: 2)
                        Text(tr("次/分", "brpm"))
                            .font(.system(size: 10))
                            .foregroundStyle(CarbonTheme.onSurfaceVariant)
                            .lineLimit(1)
                    }
                }
                .frame(minHeight: 154)
                .carbonCard(padding: 14)
            }
            .buttonStyle(CarbonPressableStyle())
            .carbonStagger(5)

            VStack(alignment: .leading, spacing: CarbonTheme.Spacing.sm) {
                Button {
                    onNavigate(.metricHistory(.hydration))
                } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        tileHeader(title: tr("饮水补充", "Hydration"), symbol: "drop.fill", tint: CarbonTheme.primary)

                        HStack(alignment: .firstTextBaseline, spacing: 3) {
                            Text("\(snap.hydration.intakeML)")
                                .font(CarbonTheme.Typography.monoTitleMd)
                                .monospacedDigit()
                                .contentTransition(.numericText())
                                .foregroundStyle(CarbonTheme.onSurface)
                            Text("/ \(snap.hydration.goalML) ml")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(CarbonTheme.onSurfaceVariant)
                        }
                        .lineLimit(1)
                        .minimumScaleFactor(0.80)

                        AnimatedSegmentedBar(
                            segments: [
                                .init(id: "hyd", weight: max(0.04, snap.hydration.progress), color: CarbonTheme.secondary),
                                .init(id: "rem", weight: max(0.0, 1.0 - snap.hydration.progress), color: CarbonTheme.surfaceContainerHighest),
                            ],
                            height: 6
                        )
                    }
                }
                .buttonStyle(.plain)

                Spacer(minLength: 2)

                HStack(spacing: 6) {
                    Button {
                        CarbonHaptics.tapLight()
                        Task { await store.logHydration(addML: 250) }
                    } label: {
                        Text("+250ml")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundStyle(CarbonTheme.secondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .background(CarbonTheme.surfaceContainerHigh, in: Capsule())
                    }
                    .buttonStyle(CarbonPressableStyle())

                    Button {
                        CarbonHaptics.tapLight()
                        Task { await store.logHydration(addML: 500) }
                    } label: {
                        Text("+500ml")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundStyle(CarbonTheme.onPrimary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .background(CarbonTheme.primary, in: Capsule())
                    }
                    .buttonStyle(CarbonPressableStyle())
                }
            }
            .frame(minHeight: 154)
            .carbonCard(padding: 14)
            .carbonStagger(5)
        }
    }

    // MARK: - Section 1: 身体与体能核心（高优先级置顶：体重 + 身体年龄）

    private var conditioningGridSection: some View {
        VStack(alignment: .leading, spacing: CarbonTheme.Spacing.md) {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "star.fill")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(CarbonTheme.primary)
                    Text(tr("身体与体能核心", "Body & Conditioning"))
                        .font(CarbonTheme.Typography.titleMd)
                        .foregroundStyle(CarbonTheme.onSurface)
                        .lineLimit(1)
                        .minimumScaleFactor(0.88)
                }
                .layoutPriority(1)
                Spacer(minLength: 4)
                Text(tr("重点关注 · 点击看年度趋势", "Annual Trends"))
                    .font(CarbonTheme.Typography.bodySm)
                    .foregroundStyle(CarbonTheme.primary)
                    .lineLimit(1)
            }
            .carbonStagger(1)

            LazyVGrid(columns: twoColumns, spacing: CarbonTheme.Spacing.md) {
                // Priority Card A: 体重 (Weight + Goal + Delta + BMI, with independent `+ 记体重` bottom-sheet trigger)
                VStack(alignment: .leading, spacing: CarbonTheme.Spacing.sm) {
                    Button {
                        onNavigate(.metricHistory(.weight))
                    } label: {
                        VStack(alignment: .leading, spacing: CarbonTheme.Spacing.sm) {
                            tileHeader(title: tr("体重", "Weight"), symbol: "scalemass.fill", tint: CarbonTheme.primary)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(snap.bodyComposition.weightValueText)
                                    .font(CarbonTheme.Typography.monoTitleMd)
                                    .monospacedDigit()
                                    .contentTransition(.numericText())
                                    .foregroundStyle(CarbonTheme.onSurface)
                                Text(snap.bodyComposition.goalText)
                                    .font(.system(size: 11))
                                    .foregroundStyle(CarbonTheme.onSurfaceVariant)
                            }

                            HStack {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(snap.bodyComposition.deltaText)
                                        .font(CarbonTheme.Typography.monoSm)
                                        .monospacedDigit()
                                        .foregroundStyle(CarbonTheme.secondary)
                                    Text(tr("变化", "Change"))
                                        .font(.system(size: 10))
                                        .foregroundStyle(CarbonTheme.onSurfaceVariant)
                                }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 1) {
                                    Text(snap.bodyComposition.bmiValueText)
                                        .font(CarbonTheme.Typography.monoSm)
                                        .monospacedDigit()
                                        .foregroundStyle(CarbonTheme.primary)
                                    Text("BMI")
                                        .font(.system(size: 10))
                                        .foregroundStyle(CarbonTheme.onSurfaceVariant)
                                }
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    Spacer(minLength: 2)

                    HStack {
                        Text(tl(snap.bodyComposition.updatedDateText))
                            .font(.system(size: 10))
                            .foregroundStyle(CarbonTheme.onSurfaceVariant)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Button {
                            CarbonHaptics.tapLight()
                            isShowingWeightSheet = true
                        } label: {
                            HStack(spacing: 3) {
                                Image(systemName: "plus")
                                    .font(.system(size: 9.5, weight: .heavy))
                                Text(tr("记体重", "Log"))
                                    .font(.system(size: 11, weight: .bold))
                            }
                            .foregroundStyle(CarbonTheme.onPrimary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(CarbonTheme.primary, in: Capsule())
                        }
                        .buttonStyle(CarbonPressableStyle())
                    }
                }
                .frame(minHeight: 158)
                .carbonCard(topAccent: CarbonTheme.primary, padding: 14)
                .carbonStagger(1)

                // Priority Card B: 身体年龄 (Fitness Age + Actual Age + Achievable Target)
                Button {
                    onNavigate(.metricHistory(.fitnessAge))
                } label: {
                    VStack(alignment: .leading, spacing: CarbonTheme.Spacing.sm) {
                        tileHeader(title: tr("身体年龄", "Fitness Age"), symbol: "figure.cooldown", tint: CarbonTheme.secondary)

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(alignment: .firstTextBaseline, spacing: 3) {
                                Text(snap.fitnessAgeDetail.fitnessAgeText)
                                    .font(CarbonTheme.Typography.monoTitleMd)
                                    .monospacedDigit()
                                    .contentTransition(.numericText())
                                    .foregroundStyle(CarbonTheme.secondary)
                                Text(tr("岁", "yrs"))
                                    .font(.system(size: 11))
                                    .foregroundStyle(CarbonTheme.onSurfaceVariant)
                            }
                            Text(tr("生理体能年龄", "Physiological Age"))
                                .font(.system(size: 11))
                                .foregroundStyle(CarbonTheme.onSurfaceVariant)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                        }

                        HStack {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(snap.fitnessAgeDetail.chronologicalAge > 0 ? "\(snap.fitnessAgeDetail.chronologicalAge)" : "--")
                                    .font(CarbonTheme.Typography.monoSm)
                                    .monospacedDigit()
                                    .foregroundStyle(CarbonTheme.onSurface)
                                Text(tr("您的年龄", "Actual"))
                                    .font(.system(size: 10))
                                    .foregroundStyle(CarbonTheme.onSurfaceVariant)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 1) {
                                Text(snap.fitnessAgeDetail.achievableAgeText)
                                    .font(CarbonTheme.Typography.monoSm)
                                    .monospacedDigit()
                                    .foregroundStyle(CarbonTheme.primary)
                                Text(tr("目标", "Goal"))
                                    .font(.system(size: 10))
                                    .foregroundStyle(CarbonTheme.onSurfaceVariant)
                            }
                        }

                        Spacer(minLength: 2)

                        Text(tl(snap.fitnessAgeDetail.updatedDateText))
                            .font(.system(size: 10))
                            .foregroundStyle(CarbonTheme.onSurfaceVariant)
                    }
                    .frame(minHeight: 158)
                    .carbonCard(topAccent: CarbonTheme.secondary, padding: 14)
                }
                .buttonStyle(CarbonPressableStyle())
                .carbonStagger(1)
            }
        }
    }

    private func tileHeader(title: String, symbol: String, tint: Color) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(tint)
            Text(title)
                .font(CarbonTheme.Typography.titleMd)
                .foregroundStyle(CarbonTheme.onSurface)
                .lineLimit(1)
                .minimumScaleFactor(0.84)
            Spacer(minLength: 2)
            Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(CarbonTheme.onSurfaceVariant)
        }
    }
}

// MARK: - Mini Card Sparklines & Multi-Height Sleep Hypnogram

struct MiniSparklineLine: View {
    let values: [Double]
    let color: Color

    var body: some View {
        Canvas { context, size in
            guard values.count >= 2 else { return }
            let minV = values.min() ?? 0
            let maxV = values.max() ?? 1
            let span = max(0.001, maxV - minV)

            var line = Path()
            for (idx, val) in values.enumerated() {
                let x = size.width * CGFloat(idx) / CGFloat(values.count - 1)
                let norm = (val - minV) / span
                let y = 3 + (size.height - 6) * (1.0 - CGFloat(norm))
                if idx == 0 {
                    line.move(to: CGPoint(x: x, y: y))
                } else {
                    line.addLine(to: CGPoint(x: x, y: y))
                }
            }
            context.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }
    }
}

struct MiniStressWaveformBars: View {
    let values: [Double]

    var body: some View {
        Canvas { context, size in
            let pts = values.isEmpty ? [15, 19, 22, 18, 28, 20, 16, 19] : values
            let barW = max(2, (size.width / CGFloat(max(1, pts.count))) - 1.5)
            for (idx, val) in pts.enumerated() {
                let x = CGFloat(idx) * (size.width / CGFloat(max(1, pts.count)))
                let norm = min(1.0, max(0.15, val / 85.0))
                let h = size.height * CGFloat(norm)
                let rect = CGRect(x: x, y: size.height - h, width: barW, height: h)
                let barColor = val >= 40 ? CarbonTheme.tertiary : CarbonTheme.secondary
                context.fill(Path(roundedRect: rect, cornerRadius: 1), with: .color(barColor))
            }
        }
    }
}

/// Multi-height vertical stage hypnogram matching Garmin Connect's Sleep Score card (`Deep / Light / REM / Awake`).
struct SleepHypnogramView: View {
    let stages: [SleepStageBlock]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var heightScale: CGFloat = 0

    var body: some View {
        ZStack {
            CarbonTheme.surfaceContainerLowest
            CarbonWeaveBackground()

            GeometryReader { proxy in
                let totalWeight = max(0.01, stages.reduce(0.0) { $0 + max(0.05, $1.weight) })
                let gap: CGFloat = 1.5
                let usableW = max(1, proxy.size.width - 16 - gap * CGFloat(max(0, stages.count - 1)))
                let maxH = max(12, proxy.size.height - 12)

                HStack(alignment: .bottom, spacing: gap) {
                    ForEach(stages) { block in
                        let w = max(2, usableW * CGFloat(max(0.05, block.weight) / totalWeight))
                        let h = maxH * CGFloat(block.kind.hypnogramHeightRatio) * heightScale
                        RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                            .fill(color(for: block.kind))
                            .frame(width: w, height: max(3, h))
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: CarbonTheme.Radius.md, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: CarbonTheme.Radius.md, style: .continuous)
                .strokeBorder(CarbonTheme.outlineVariant, lineWidth: 1)
        }
        .onAppear {
            if reduceMotion {
                heightScale = 1.0
            } else {
                withAnimation(CarbonTheme.Motion.gaugeLoad) {
                    heightScale = 1.0
                }
            }
        }
    }

    private func color(for kind: SleepStageKind) -> Color {
        switch kind {
        case .deep: CarbonTheme.sleep
        case .light: CarbonTheme.secondary.opacity(0.85)
        case .rem: CarbonTheme.primary
        case .awake: CarbonTheme.tertiary
        }
    }
}

// MARK: - Quick Weight Weigh-In Bottom Sheet (`POST /weight-service/user-weight` with Native SwiftUI Dual Wheel Picker)

struct QuickWeightEntrySheet: View {
    let store: CarbonTrackStore
    let initialWeightKg: Double
    var referenceWeightKg: Double? = nil
    var referenceBMI: Double? = nil
    @Environment(\.dismiss) private var dismiss

    @State private var intKg: Int = 75
    @State private var decTenth: Int = 0

    private var weightKg: Double {
        Double(intKg) + Double(decTenth) / 10.0
    }

    private var deltaFromLastText: String? {
        guard let ref = referenceWeightKg, ref > 20 else { return nil }
        let diff = ((weightKg - ref) * 10).rounded() / 10.0
        if abs(diff) < 0.05 {
            return tr("与上次持平", "Same as last")
        }
        return tr(
            String(format: "较上次 %@%.1f kg", diff > 0 ? "+" : "", diff),
            String(format: "%@%.1f kg vs last", diff > 0 ? "+" : "", diff)
        )
    }

    private var estimatedBMIText: String? {
        guard let refW = referenceWeightKg, refW > 20,
              let refBMI = referenceBMI, refBMI > 10
        else { return nil }
        let heightSq = refW / refBMI
        guard heightSq > 1.0 else { return nil }
        return tr(
            String(format: "预估 BMI %.1f", weightKg / heightSq),
            String(format: "Est. BMI %.1f", weightKg / heightSq)
        )
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                VStack(spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(String(format: "%d.%d", intKg, decTenth))
                            .font(Font(UIFont.monospacedSystemFont(ofSize: 38, weight: .bold)))
                            .contentTransition(.numericText())
                            .foregroundStyle(CarbonTheme.primary)
                        Text("kg")
                            .font(CarbonTheme.Typography.titleMd)
                            .foregroundStyle(CarbonTheme.onSurfaceVariant)
                    }

                    HStack(spacing: 8) {
                        if let delta = deltaFromLastText {
                            Text(delta)
                                .foregroundStyle(CarbonTheme.secondary)
                        }
                        if deltaFromLastText != nil, estimatedBMIText != nil {
                            Text("·")
                                .foregroundStyle(CarbonTheme.onSurfaceVariant)
                        }
                        if let bmi = estimatedBMIText {
                            Text(bmi)
                                .foregroundStyle(CarbonTheme.onSurfaceVariant)
                        }
                    }
                    .font(Font(UIFont.monospacedSystemFont(ofSize: 12, weight: .medium)))
                }
                .padding(.top, 4)

                // Dual Independent Clipped SwiftUI Wheel Pickers + Stationary `.` & `kg` (Zero overlap, zero lens ghosting)
                HStack(spacing: 6) {
                    Spacer(minLength: 0)

                    Picker(tr("整数公斤", "Kilograms"), selection: $intKg) {
                        ForEach(25...220, id: \.self) { kg in
                            Text("\(kg)")
                                .font(.system(size: 23, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .tag(kg)
                        }
                    }
                    .pickerStyle(.wheel)
                    .frame(width: 108, height: 154)
                    .compositingGroup()
                    .clipped()
                    .contentShape(Rectangle())

                    Text(".")
                        .font(.system(size: 26, weight: .heavy, design: .rounded))
                        .foregroundStyle(CarbonTheme.primary)
                        .offset(y: -1)

                    Picker(tr("小数公斤", "Tenths"), selection: $decTenth) {
                        ForEach(0...9, id: \.self) { tenth in
                            Text("\(tenth)")
                                .font(.system(size: 23, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .tag(tenth)
                        }
                    }
                    .pickerStyle(.wheel)
                    .frame(width: 82, height: 154)
                    .compositingGroup()
                    .clipped()
                    .contentShape(Rectangle())

                    Text("kg")
                        .font(.system(size: 17, weight: .semibold, design: .rounded))
                        .foregroundStyle(CarbonTheme.onSurfaceVariant)
                        .padding(.leading, 4)

                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 12)
                .frame(height: 162)
                .background(
                    CarbonTheme.surfaceContainer,
                    in: RoundedRectangle(cornerRadius: CarbonTheme.Radius.lg, style: .continuous)
                )
                .clipShape(RoundedRectangle(cornerRadius: CarbonTheme.Radius.lg, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: CarbonTheme.Radius.lg, style: .continuous)
                        .strokeBorder(CarbonTheme.outlineVariant, lineWidth: 1)
                }

                // Quick Fine-Tune Nudge Chips
                HStack(spacing: 8) {
                    weightStepButton("-0.5", deltaTenths: -5)
                    weightStepButton("-0.1", deltaTenths: -1)
                    Button {
                        CarbonHaptics.selection()
                        applyWeight(initialWeightKg, animated: true)
                    } label: {
                        Text(tr("重置", "Reset"))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(CarbonTheme.onSurfaceVariant)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(CarbonTheme.surfaceContainerHigh, in: Capsule())
                    }
                    .buttonStyle(CarbonPressableStyle())
                    weightStepButton("+0.1", deltaTenths: 1)
                    weightStepButton("+0.5", deltaTenths: 5)
                }

                Button {
                    Task {
                        await store.logWeight(weightKg: weightKg)
                        dismiss()
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 16, weight: .bold))
                        Text(tr("保存并同步至\(store.activeGarminRegion.displayName)", "Save & Sync to \(store.activeGarminRegion.displayName)"))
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
            .padding(.bottom, 12)
            .frame(maxHeight: .infinity, alignment: .top)
            .background(CarbonTheme.surface.ignoresSafeArea())
            .navigationTitle(tr("记录今日体重", "Log Weight"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(tr("取消", "Cancel")) { dismiss() }
                        .foregroundStyle(CarbonTheme.primary)
                }
            }
        }
        .onAppear {
            applyWeight(initialWeightKg, animated: false)
        }
    }

    private func applyWeight(_ kg: Double, animated: Bool) {
        let totalTenths = max(250, min(2209, Int((kg * 10.0).rounded())))
        let update = {
            intKg = totalTenths / 10
            decTenth = totalTenths % 10
        }
        if animated {
            withAnimation(CarbonTheme.Motion.stateChange, update)
        } else {
            update()
        }
    }

    private func weightStepButton(_ title: String, deltaTenths: Int) -> some View {
        Button {
            CarbonHaptics.selection()
            let nextTenths = max(250, min(2209, intKg * 10 + decTenth + deltaTenths))
            withAnimation(CarbonTheme.Motion.stateChange) {
                intKg = nextTenths / 10
                decTenth = nextTenths % 10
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
