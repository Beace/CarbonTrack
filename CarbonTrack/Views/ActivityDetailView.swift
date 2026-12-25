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
                    title: detail?.title ?? "运动分析",
                    subtitle: detail?.subtitle ?? "正在读取逐秒采样...",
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
                        .accessibilityLabel("分享运动海报")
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
                            Text("正在从佳明中国拉取逐帧遥测与分段...")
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
                    poster: ActivityPosterData(
                        userName: store.snapshot.userFullName,
                        deviceCode: store.snapshot.deviceModelCode,
                        title: detail.title,
                        subtitle: detail.subtitle,
                        benefitBadge: detail.primaryBenefitText,
                        primaryLabel: detail.primaryMetricLabel,
                        primaryValue: detail.distanceText,
                        durationLabel: detail.routePoints.isEmpty ? "训练用时" : "移动用时",
                        durationValue: detail.movingDurationText,
                        thirdLabel: detail.thirdMetricLabel,
                        thirdValue: detail.avgPaceText,
                        fourthLabel: "热量 / 爬升",
                        fourthValue: "\(detail.caloriesText) · \(detail.elevationGainText)",
                        weatherText: detail.weather?.summaryLine,
                        gearText: nil,
                        routePoints: detail.routePoints,
                        hrSeries: detail.hrSeries,
                        zones: detail.hrZones
                    )
                )
            }
        }
    }

    // MARK: - Training Effect Primary Benefit & Weather Strip

    private func benefitAndWeatherStrip(_ detail: RunningActivityDetail) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "flame.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(CarbonTheme.primary)
                    Text(detail.primaryBenefitText)
                        .font(CarbonTheme.Typography.labelLg)
                        .foregroundStyle(CarbonTheme.onSurface)
                }
                Spacer()
                Text(String(format: "有氧 TE %.1f · 无氧 TE %.1f", detail.aerobicTEScore, detail.anaerobicTEScore))
                    .font(CarbonTheme.Typography.monoSm)
                    .monospacedDigit()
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
                            .foregroundStyle(CarbonTheme.onSurfaceVariant)
                    }
                } else {
                    Text("\(detail.caloriesText) · 爬升 \(detail.elevationGainText) · 峰值心率 \(detail.maxHRText)")
                        .font(.system(size: 11.5, design: .monospaced))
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
                Text(detail.primaryMetricLabel)
                    .font(CarbonTheme.Typography.bodySm)
                    .foregroundStyle(CarbonTheme.onSurfaceVariant)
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
                Text(detail.routePoints.isEmpty ? "训练用时" : "移动用时")
                    .font(CarbonTheme.Typography.bodySm)
                    .foregroundStyle(CarbonTheme.onSurfaceVariant)
                Text(detail.movingDurationText)
                    .font(CarbonTheme.Typography.monoTitleMd)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(CarbonTheme.onSurface)
            }
            .carbonCard(padding: CarbonTheme.Spacing.md)

            VStack(alignment: .leading, spacing: CarbonTheme.Spacing.xs) {
                Text(detail.thirdMetricLabel)
                    .font(CarbonTheme.Typography.bodySm)
                    .foregroundStyle(CarbonTheme.onSurfaceVariant)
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
            HStack {
                Text("多通道遥测曲线")
                    .font(CarbonTheme.Typography.titleMd)
                    .foregroundStyle(CarbonTheme.onSurface)
                Spacer()
                Text(detail.chartSummaryText)
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(CarbonTheme.onSurfaceVariant)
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
                                Text("心率 × \(ch.rawValue)")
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
                Text(detail.hrRangeLegend)
                    .font(CarbonTheme.Typography.bodySm)
                    .foregroundStyle(CarbonTheme.hr)
                Spacer()
                if let lo = secValues.min(), let hi = secValues.max() {
                    Text("● \(activeChannel.rawValue) (\(Int(lo.rounded()))–\(Int(hi.rounded())) \(secUnit))")
                        .font(CarbonTheme.Typography.bodySm)
                        .foregroundStyle(secColor)
                }
            }
        }
        .carbonCard()
    }

    // MARK: - Heart Rate 5-Zone Distribution

    private func hrZonesCard(_ detail: RunningActivityDetail) -> some View {
        VStack(alignment: .leading, spacing: CarbonTheme.Spacing.md) {
            Text("心率五区间时长 (Z1–Z5)")
                .font(CarbonTheme.Typography.titleMd)
                .foregroundStyle(CarbonTheme.onSurface)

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
            HStack {
                Text("跑姿动力学与能耗")
                    .font(CarbonTheme.Typography.titleMd)
                    .foregroundStyle(CarbonTheme.onSurface)
                Spacer()
                Text("\(detail.caloriesText) · 爬升 \(detail.elevationGainText)")
                    .font(CarbonTheme.Typography.monoSm)
                    .foregroundStyle(CarbonTheme.secondary)
            }

            HStack(spacing: CarbonTheme.Spacing.md) {
                VStack(alignment: .leading, spacing: CarbonTheme.Spacing.xs) {
                    Text("平均步频 / 步幅")
                        .font(CarbonTheme.Typography.bodySm)
                        .foregroundStyle(CarbonTheme.onSurfaceVariant)
                    Text(detail.cadenceStrideText)
                        .font(CarbonTheme.Typography.monoSm)
                        .monospacedDigit()
                        .foregroundStyle(CarbonTheme.onSurface)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .leading, spacing: CarbonTheme.Spacing.xs) {
                    Text("触地 / 垂直振幅")
                        .font(CarbonTheme.Typography.bodySm)
                        .foregroundStyle(CarbonTheme.onSurfaceVariant)
                    Text(detail.groundContactOscillationText)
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
                Text("每公里分段")
                    .font(CarbonTheme.Typography.titleMd)
                    .foregroundStyle(CarbonTheme.onSurface)
                Spacer()
                Text(detail.totalLapsText)
                    .font(CarbonTheme.Typography.bodySm)
                    .foregroundStyle(CarbonTheme.primary)
            }

            VStack(spacing: CarbonTheme.Spacing.sm) {
                HStack {
                    Text("圈数").frame(width: 48, alignment: .leading)
                    Text("配速").frame(maxWidth: .infinity, alignment: .leading)
                    Text("心率").frame(maxWidth: .infinity, alignment: .leading)
                    Text("功率").frame(width: 68, alignment: .trailing)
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
