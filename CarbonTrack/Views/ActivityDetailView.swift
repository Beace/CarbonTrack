import SwiftUI

/// Screen 3: `运动分析 · 室内跑步机 / 跑步详情` — Enhanced with 1:1 Haptic Scrubbable Telemetry & Staggered Zones
struct ActivityDetailView: View {
    let store: CarbonTrackStore
    let activityID: String
    @Binding var selectedTab: CarbonTab
    let onBack: () -> Void
    let onPopToRoot: () -> Void

    @Environment(\.carbonAdaptiveLayout) private var layout
    @State private var selectedOverlayChannel: ActivityOverlayChannelKind = .power
    @State private var isShowingPosterSheet = false

    private var detail: RunningActivityDetail? {
        store.snapshot.runDetailsByID[activityID]
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            CarbonTheme.surface
                .ignoresSafeArea()

            VStack(spacing: 0) {
                DucatiTopAccentLine(isSyncing: store.isLoadingActivityDetail)

                CarbonDetailHeader(
                    title: detail.map { tl($0.title) } ?? tr("运动分析", "Activity Analysis"),
                    subtitle: detail.map { tl($0.subtitle) } ?? tr("正在读取逐秒采样...", "Loading telemetry samples..."),
                    onBack: onBack
                ) {
                    if detail != nil {
                        Button {
                            CarbonHaptics.tapLight()
                            isShowingPosterSheet = true
                        } label: {
                            Image(systemName: "square.and.arrow.up")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(CarbonTheme.primary)
                                .frame(width: 34, height: 34)
                                .background(CarbonTheme.surfaceContainerHigh, in: Circle())
                        }
                        .buttonStyle(CarbonPressableStyle())
                        .accessibilityLabel(tr("分享运动海报", "Share Workout Poster"))
                    }
                }

                ScrollView {
                    if let detail {
                        VStack(alignment: .leading, spacing: CarbonTheme.Spacing.section) {
                            benefitAndWeatherStrip(detail)
                                .carbonStagger(0)

                            if layout.isDuoExpanded {
                                HStack(alignment: .top, spacing: layout.paneGutter) {
                                    VStack(alignment: .leading, spacing: CarbonTheme.Spacing.section) {
                                        if detail.routePoints.count >= 2 {
                                            ActivityRouteMapCard(
                                                routePoints: detail.routePoints,
                                                kmMarkers: detail.kmMarkers
                                            )
                                            .carbonStagger(1)
                                        } else {
                                            coreSummaryRow(detail)
                                                .carbonStagger(1)
                                            telemetryChartCard(detail)
                                                .carbonStagger(2)
                                        }

                                        dynamicsAndGearCard(detail)
                                            .carbonStagger(4)

                                        if !detail.splits.isEmpty, detail.routePoints.count >= 2 {
                                            lapsTableCard(detail)
                                                .carbonStagger(5)
                                        }
                                    }
                                    .frame(maxWidth: .infinity, alignment: .top)

                                    VStack(alignment: .leading, spacing: CarbonTheme.Spacing.section) {
                                        if detail.routePoints.count >= 2 {
                                            coreSummaryRow(detail)
                                                .carbonStagger(2)
                                            telemetryChartCard(detail)
                                                .carbonStagger(3)
                                        }

                                        hrZonesCard(detail)
                                            .carbonStagger(4)

                                        if !detail.splits.isEmpty, detail.routePoints.count < 2 {
                                            lapsTableCard(detail)
                                                .carbonStagger(5)
                                        }
                                    }
                                    .frame(maxWidth: .infinity, alignment: .top)
                                }
                            } else {
                                if detail.routePoints.count >= 2 {
                                    ActivityRouteMapCard(
                                        routePoints: detail.routePoints,
                                        kmMarkers: detail.kmMarkers
                                    )
                                    .carbonStagger(1)
                                }

                                coreSummaryRow(detail)
                                    .carbonStagger(2)

                                telemetryChartCard(detail)
                                    .carbonStagger(3)

                                hrZonesCard(detail)
                                    .carbonStagger(4)

                                dynamicsAndGearCard(detail)
                                    .carbonStagger(5)

                                if !detail.splits.isEmpty {
                                    lapsTableCard(detail)
                                        .carbonStagger(6)
                                }
                            }
                        }
                        .frame(maxWidth: layout.readableContentMaxWidth)
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, layout.horizontalPadding)
                        .padding(.top, CarbonTheme.Spacing.lg)
                        .padding(.bottom, layout.isVerticalCompact ? 28 : 84)
                    } else {
                        VStack(spacing: CarbonTheme.Spacing.md) {
                            ProgressView()
                                .tint(CarbonTheme.primary)
                            Text(tr("正在从\(store.activeGarminRegion.displayName)拉取逐帧遥测与分段...", "Loading frame telemetry & splits from \(store.activeGarminRegion.displayName)..."))
                                .font(CarbonTheme.Typography.bodyMd)
                                .foregroundStyle(CarbonTheme.onSurfaceVariant)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 80)
                    }
                }
            }

            if !layout.isVerticalCompact {
                CarbonBottomNav(
                    selectedTab: Binding(
                        get: { .activities },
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
        .task {
            await store.ensureRunDetailLoaded(activityID: activityID)
        }
        .sheet(isPresented: $isShowingPosterSheet) {
            if let detail {
                ActivityPosterShareSheet(
                    poster: ActivityPosterBuilder.fromActivity(
                        detail: detail,
                        snapshot: store.snapshot,
                        region: store.activeGarminRegion
                    )
                )
            }
        }
    }

    // MARK: - Training Effect Primary Benefit & Weather Strip

    private func benefitAndWeatherStrip(_ detail: RunningActivityDetail) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "flame.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(CarbonTheme.primary)
                    Text(tl(detail.primaryBenefitText))
                        .font(CarbonTheme.Typography.labelLg)
                        .foregroundStyle(CarbonTheme.onSurface)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                .layoutPriority(1)
                Spacer(minLength: 4)
                Text(tr(String(format: "有氧 TE %.1f · 无氧 TE %.1f", detail.aerobicTEScore, detail.anaerobicTEScore), String(format: "Aer TE %.1f · Anaer TE %.1f", detail.aerobicTEScore, detail.anaerobicTEScore)))
                    .font(CarbonTheme.Typography.monoSm)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .foregroundStyle(CarbonTheme.secondary)
            }

            HStack(spacing: CarbonTheme.Spacing.md) {
                if let weather = detail.weather {
                    HStack(spacing: 5) {
                        Image(systemName: weather.sfSymbol)
                            .font(.system(size: 12))
                            .foregroundStyle(CarbonTheme.tertiary)
                        Text(weather.summaryLine)
                            .font(.system(size: 11.5))
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                            .foregroundStyle(CarbonTheme.onSurfaceVariant)
                    }
                } else {
                    Text(tr("\(detail.caloriesText) · 爬升 \(detail.elevationGainText) · 峰值心率 \(detail.maxHRText)", "\(detail.caloriesText) · Elev \(detail.elevationGainText) · Max HR \(detail.maxHRText)"))
                        .font(.system(size: 11.5, design: .monospaced))
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                        .foregroundStyle(CarbonTheme.onSurfaceVariant)
                }
            }
        }
        .carbonCard(hasCarbonWeave: true, padding: 14)
    }

    // MARK: - Core 3-Column Summary

    private func coreSummaryRow(_ detail: RunningActivityDetail) -> some View {
        HStack(spacing: CarbonTheme.Spacing.sm) {
            VStack(alignment: .leading, spacing: CarbonTheme.Spacing.xs) {
                Text(tl(detail.primaryMetricLabel))
                    .font(CarbonTheme.Typography.bodySm)
                    .foregroundStyle(CarbonTheme.onSurfaceVariant)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
                Text(detail.distanceText)
                    .font(CarbonTheme.Typography.monoTitleMd)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(CarbonTheme.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .carbonCard(topAccent: CarbonTheme.primary, padding: CarbonTheme.Spacing.md)

            VStack(alignment: .leading, spacing: CarbonTheme.Spacing.xs) {
                Text(detail.routePoints.isEmpty ? tr("训练用时", "Duration") : tr("移动用时", "Moving Time"))
                    .font(CarbonTheme.Typography.bodySm)
                    .foregroundStyle(CarbonTheme.onSurfaceVariant)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
                Text(detail.movingDurationText)
                    .font(CarbonTheme.Typography.monoTitleMd)
                    .monospacedDigit()
                    .foregroundStyle(CarbonTheme.onSurface)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .carbonCard(padding: CarbonTheme.Spacing.md)

            VStack(alignment: .leading, spacing: CarbonTheme.Spacing.xs) {
                Text(tl(detail.thirdMetricLabel))
                    .font(CarbonTheme.Typography.bodySm)
                    .foregroundStyle(CarbonTheme.onSurfaceVariant)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
                Text(detail.avgPaceText)
                    .font(CarbonTheme.Typography.monoTitleMd)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(CarbonTheme.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .carbonCard(padding: CarbonTheme.Spacing.md)
        }
    }

    // MARK: - Multi-Channel Frame Telemetry Curve (HR + Power/Pace/Elevation/Cadence/GCT)

    private func availableChannels(for detail: RunningActivityDetail) -> [ActivityOverlayChannelKind] {
        var list: [ActivityOverlayChannelKind] = []
        if !detail.powerSeries.isEmpty { list.append(.power) }
        if !detail.paceSpeedSeries.isEmpty { list.append(.pace) }
        if !detail.elevationSeries.isEmpty { list.append(.elevation) }
        if !detail.cadenceSeries.isEmpty { list.append(.cadence) }
        if !detail.gctSeries.isEmpty { list.append(.gct) }
        return list.isEmpty ? [.power] : list
    }

    private func overlaySeries(for detail: RunningActivityDetail, channel: ActivityOverlayChannelKind) -> ([Double], Color, String) {
        switch channel {
        case .power:
            return (detail.powerSeries, CarbonTheme.primary, detail.powerRangeLegend.contains("W") ? "W" : "km/h")
        case .pace:
            return (detail.paceSpeedSeries, CarbonTheme.secondary, "km/h")
        case .elevation:
            return (detail.elevationSeries, CarbonTheme.tertiary, "m")
        case .cadence:
            return (detail.cadenceSeries, CarbonTheme.sleep, "spm")
        case .gct:
            return (detail.gctSeries, CarbonTheme.tertiary, "ms")
        }
    }

    private func telemetryChartCard(_ detail: RunningActivityDetail) -> some View {
        let channels = availableChannels(for: detail)
        let activeChannel = channels.contains(selectedOverlayChannel) ? selectedOverlayChannel : (channels.first ?? .power)
        let (secValues, secColor, secUnit) = overlaySeries(for: detail, channel: activeChannel)

        return VStack(alignment: .leading, spacing: CarbonTheme.Spacing.md) {
            HStack(spacing: 8) {
                Text(tr("多通道遥测曲线", "Telemetry Channels"))
                    .font(CarbonTheme.Typography.titleMd)
                    .foregroundStyle(CarbonTheme.onSurface)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .layoutPriority(1)
                Spacer(minLength: 4)
                Text(detail.chartSummaryText)
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .foregroundStyle(CarbonTheme.onSurfaceVariant)
                TelemetryChartExpandButton(accessibilityTitle: tr("横屏查看运动多通道遥测曲线", "Expand Multi-Channel Telemetry")) {
                    let presets: [TelemetryLandscapeChartSpec.SeriesPreset] = channels.map { ch in
                        let (vals, col, unit) = overlaySeries(for: detail, channel: ch)
                        var legends: [TelemetryLandscapeChartSpec.LegendItem] = [
                            .init(tl(detail.hrRangeLegend), color: CarbonTheme.hr),
                        ]
                        if let lo = vals.min(), let hi = vals.max() {
                            legends.append(.init("● \(ch.displayTitle) (\(Int(lo.rounded()))–\(Int(hi.rounded())) \(unit))", color: col))
                        }
                        return .init(
                            id: ch.rawValue,
                            chipTitle: tr("心率 × \(ch.displayTitle)", "HR × \(ch.displayTitle)"),
                            summaryBadge: detail.chartSummaryText,
                            series: [
                                .init(values: detail.hrSeries, color: CarbonTheme.hr, lineWidth: 2.5, unitSuffix: "bpm", showAreaFill: true),
                                .init(values: vals, color: col, lineWidth: 2.0, unitSuffix: unit),
                            ],
                            xAxisLabels: detail.xAxisLabels,
                            legends: legends
                        )
                    }
                    store.presentLandscapeChart(
                        TelemetryLandscapeChartSpec(
                            id: "activity-\(activityID)",
                            title: tr("\(tl(detail.title)) · 遥测曲线", "\(tl(detail.title)) · Telemetry"),
                            subtitle: detail.chartSummaryText,
                            sfSymbol: "waveform.path.ecg",
                            accentColor: CarbonTheme.primary,
                            mode: .series(presets: presets, initialPresetID: activeChannel.rawValue),
                            stats: [
                                .init(label: tl(detail.primaryMetricLabel), value: detail.distanceText, color: CarbonTheme.primary),
                                .init(label: detail.routePoints.isEmpty ? tr("训练用时", "Duration") : tr("移动用时", "Moving Time"), value: detail.movingDurationText, color: CarbonTheme.onSurface),
                                .init(label: tl(detail.thirdMetricLabel), value: detail.avgPaceText, color: CarbonTheme.secondary),
                            ]
                        )
                    )
                }
            }

            if channels.count >= 2 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(channels) { ch in
                            let isChosen = activeChannel == ch
                            Button {
                                CarbonHaptics.selection()
                                withAnimation(CarbonTheme.Motion.stateChange) {
                                    selectedOverlayChannel = ch
                                }
                            } label: {
                                Text(tr("心率 × \(ch.displayTitle)", "HR × \(ch.displayTitle)"))
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(isChosen ? CarbonTheme.onPrimary : CarbonTheme.onSurfaceVariant)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(isChosen ? CarbonTheme.primary : CarbonTheme.surfaceContainerHigh, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            TelemetryCurveCanvas(
                series: [
                    .init(values: detail.hrSeries, color: CarbonTheme.hr, lineWidth: 2.5, unitSuffix: "bpm", showAreaFill: true),
                    .init(values: secValues, color: secColor, lineWidth: 2.0, unitSuffix: secUnit),
                ],
                showHorizontalGrid: true,
                xAxisLabels: detail.xAxisLabels,
                enableScrubbing: true
            )
            .frame(height: 156)

            HStack {
                Text(tl(detail.hrRangeLegend))
                    .font(CarbonTheme.Typography.bodySm)
                    .foregroundStyle(CarbonTheme.hr)
                    .lineLimit(1)
                    .minimumScaleFactor(0.84)
                Spacer(minLength: 6)
                if let lo = secValues.min(), let hi = secValues.max() {
                    Text("● \(activeChannel.displayTitle) (\(Int(lo.rounded()))–\(Int(hi.rounded())) \(secUnit))")
                        .font(CarbonTheme.Typography.bodySm)
                        .foregroundStyle(secColor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.84)
                }
            }
        }
        .carbonCard()
    }

    // MARK: - Heart Rate 5-Zone Distribution

    private func hrZonesCard(_ detail: RunningActivityDetail) -> some View {
        VStack(alignment: .leading, spacing: CarbonTheme.Spacing.md) {
            Text(tr("心率五区间时长 (Z1–Z5)", "Heart Rate Zones (Z1–Z5)"))
                .font(CarbonTheme.Typography.titleMd)
                .foregroundStyle(CarbonTheme.onSurface)
                .lineLimit(1)

            VStack(spacing: CarbonTheme.Spacing.sm) {
                ForEach(Array(detail.hrZones.enumerated()), id: \.element.id) { idx, zone in
                    HeartRateZoneRow(
                        zoneLabel: zone.zoneLabel,
                        fraction: zone.fraction,
                        durationText: zone.formattedDuration,
                        barColor: color(for: zone.accentRole),
                        delayIndex: idx
                    )
                }
            }
        }
        .carbonCard()
    }

    // MARK: - Running Dynamics & Energy

    private func dynamicsAndGearCard(_ detail: RunningActivityDetail) -> some View {
        VStack(alignment: .leading, spacing: CarbonTheme.Spacing.md) {
            HStack(spacing: 8) {
                Text(tr("跑姿动力学与能耗", "Running Dynamics"))
                    .font(CarbonTheme.Typography.titleMd)
                    .foregroundStyle(CarbonTheme.onSurface)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .layoutPriority(1)
                Spacer(minLength: 4)
                Text(tr("\(detail.caloriesText) · 爬升 \(detail.elevationGainText)", "\(detail.caloriesText) · Elev \(detail.elevationGainText)"))
                    .font(CarbonTheme.Typography.monoSm)
                    .lineLimit(1)
                    .foregroundStyle(CarbonTheme.secondary)
            }

            HStack(spacing: CarbonTheme.Spacing.md) {
                VStack(alignment: .leading, spacing: CarbonTheme.Spacing.xs) {
                    Text(tr("平均步频 / 步幅", "Cadence / Stride"))
                        .font(CarbonTheme.Typography.bodySm)
                        .foregroundStyle(CarbonTheme.onSurfaceVariant)
                    Text(tl(detail.cadenceStrideText))
                        .font(CarbonTheme.Typography.monoSm)
                        .monospacedDigit()
                        .foregroundStyle(CarbonTheme.onSurface)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .leading, spacing: CarbonTheme.Spacing.xs) {
                    Text(tr("触地 / 垂直振幅", "GCT / Vertical Osc."))
                        .font(CarbonTheme.Typography.bodySm)
                        .foregroundStyle(CarbonTheme.onSurfaceVariant)
                    Text(tl(detail.groundContactOscillationText))
                        .font(CarbonTheme.Typography.monoSm)
                        .monospacedDigit()
                        .foregroundStyle(CarbonTheme.onSurface)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .carbonCard()
    }

    // MARK: - 1km Auto-Laps Table

    private func lapsTableCard(_ detail: RunningActivityDetail) -> some View {
        VStack(alignment: .leading, spacing: CarbonTheme.Spacing.md) {
            HStack {
                Text(tr("每公里分段", "1 km Splits"))
                    .font(CarbonTheme.Typography.titleMd)
                    .foregroundStyle(CarbonTheme.onSurface)
                Spacer()
                Text(tl(detail.totalLapsText))
                    .font(CarbonTheme.Typography.bodySm)
                    .foregroundStyle(CarbonTheme.primary)
            }

            VStack(spacing: CarbonTheme.Spacing.sm) {
                HStack {
                    Text(tr("圈数", "Lap")).frame(width: 48, alignment: .leading)
                    Text(tr("配速", "Pace")).frame(maxWidth: .infinity, alignment: .leading)
                    Text(tr("心率", "HR")).frame(maxWidth: .infinity, alignment: .leading)
                    Text(tr("功率", "Power")).frame(width: 68, alignment: .trailing)
                }
                .font(CarbonTheme.Typography.labelSm)
                .foregroundStyle(CarbonTheme.onSurfaceVariant)
                .padding(.bottom, CarbonTheme.Spacing.xs)
                .overlay(alignment: .bottom) {
                    Rectangle().fill(CarbonTheme.outlineVariant).frame(height: 1)
                }

                ForEach(detail.splits) { split in
                    HStack {
                        Text("\(split.lapIndex)")
                            .foregroundStyle(split.isFastest ? CarbonTheme.primary : CarbonTheme.onSurface)
                            .frame(width: 48, alignment: .leading)
                        Text(split.paceText)
                            .foregroundStyle(CarbonTheme.onSurface)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(split.avgHR > 0 ? "\(split.avgHR)" : "--")
                            .foregroundStyle(CarbonTheme.hr)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(split.avgPowerText)
                            .foregroundStyle(CarbonTheme.primary)
                            .frame(width: 68, alignment: .trailing)
                    }
                    .font(CarbonTheme.Typography.monoSm)
                    .monospacedDigit()
                    .padding(.vertical, split.isFastest ? 6 : 2)
                    .padding(.horizontal, split.isFastest ? CarbonTheme.Spacing.sm : 0)
                    .background {
                        if split.isFastest {
                            RoundedRectangle(cornerRadius: CarbonTheme.Radius.sm, style: .continuous)
                                .fill(CarbonTheme.surfaceContainerHigh)
                                .overlay(alignment: .leading) {
                                    Rectangle().fill(CarbonTheme.primary).frame(width: 2)
                                }
                        }
                    }
                }
            }
        }
        .carbonCard()
    }

    private func color(for role: MetricAccentRole) -> Color {
        switch role {
        case .neutral: CarbonTheme.outline
        case .primary: CarbonTheme.primary
        case .secondary: CarbonTheme.secondary
        case .tertiary: CarbonTheme.tertiary
        case .hr: CarbonTheme.hr
        }
    }
}
