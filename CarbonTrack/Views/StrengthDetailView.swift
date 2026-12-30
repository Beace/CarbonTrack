import SwiftUI

/// Screen 4: `运动分析 · 力量训练` — Enhanced with Staggered Set Cards & Animated Zone Bars
struct StrengthDetailView: View {
    let store: CarbonTrackStore
    let activityID: String
    @Binding var selectedTab: CarbonTab
    let onBack: () -> Void
    let onPopToRoot: () -> Void

    @Environment(\.carbonAdaptiveLayout) private var layout
    @State private var editingSetItem: StrengthExerciseSetItem? = nil
    @State private var isShowingPosterSheet = false

    private var detail: StrengthActivityDetail? {
        store.snapshot.strengthDetailsByID[activityID]
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            CarbonTheme.surface
                .ignoresSafeArea()

            VStack(spacing: 0) {
                CarbonTopAccentLine(isSyncing: store.isLoadingActivityDetail)

                CarbonDetailHeader(
                    title: detail.map { tl($0.title) } ?? tr("力量训练", "Strength Training"),
                    subtitle: detail.map { tl($0.subtitle) } ?? tr("正在读取动作识别明细...", "Loading exercise sets..."),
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
                        Group {
                            if layout.isDuoExpanded {
                                HStack(alignment: .top, spacing: layout.paneGutter) {
                                    VStack(alignment: .leading, spacing: CarbonTheme.Spacing.section) {
                                        coreStrengthSummary(detail)
                                            .carbonStagger(0)

                                        MuscleHeatmapCard(
                                            activations: detail.muscleActivations,
                                            totalVolumeText: detail.totalVolumeText
                                        )
                                        .carbonStagger(1)

                                        teAndWeightStatusCard(detail)
                                            .carbonStagger(2)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .top)

                                    VStack(alignment: .leading, spacing: CarbonTheme.Spacing.section) {
                                        exerciseSetsCard(detail)
                                            .carbonStagger(3)

                                        hrZonesCard(detail)
                                            .carbonStagger(4)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .top)
                                }
                            } else {
                                VStack(alignment: .leading, spacing: CarbonTheme.Spacing.section) {
                                    coreStrengthSummary(detail)
                                        .carbonStagger(0)

                                    MuscleHeatmapCard(
                                        activations: detail.muscleActivations,
                                        totalVolumeText: detail.totalVolumeText
                                    )
                                    .carbonStagger(1)

                                    teAndWeightStatusCard(detail)
                                        .carbonStagger(2)

                                    exerciseSetsCard(detail)
                                        .carbonStagger(3)

                                    hrZonesCard(detail)
                                        .carbonStagger(4)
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
                            Text(tr("正在从\(store.activeGarminRegion.displayName)读取每组动作识别明细...", "Loading auto-detected sets from \(store.activeGarminRegion.displayName)..."))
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
            await store.ensureStrengthDetailLoaded(activityID: activityID)
        }
        .sheet(item: $editingSetItem) { pickedSet in
            StrengthSetEditorSheet(
                store: store,
                activityID: activityID,
                setItem: pickedSet
            )
            .presentationDetents([.height(500)])
        }
        .sheet(isPresented: $isShowingPosterSheet) {
            if let detail {
                ActivityPosterShareSheet(
                    poster: ActivityPosterBuilder.fromStrength(
                        detail: detail,
                        snapshot: store.snapshot,
                        region: store.activeGarminRegion
                    )
                )
            }
        }
    }

    // MARK: - Core 3-Column Strength Summary

    private func coreStrengthSummary(_ detail: StrengthActivityDetail) -> some View {
        HStack(spacing: CarbonTheme.Spacing.sm) {
            VStack(alignment: .leading, spacing: CarbonTheme.Spacing.xs) {
                Text(tr("有效组数", "Active Sets"))
                    .font(CarbonTheme.Typography.bodySm)
                    .foregroundStyle(CarbonTheme.onSurfaceVariant)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
                Text(tl(detail.activeSetsText))
                    .font(CarbonTheme.Typography.monoTitleMd)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(CarbonTheme.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .carbonCard(topAccent: CarbonTheme.primary, padding: CarbonTheme.Spacing.md)

            VStack(alignment: .leading, spacing: CarbonTheme.Spacing.xs) {
                Text(tr("累计次数", "Total Reps"))
                    .font(CarbonTheme.Typography.bodySm)
                    .foregroundStyle(CarbonTheme.onSurfaceVariant)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
                Text(tl(detail.totalRepsText))
                    .font(CarbonTheme.Typography.monoTitleMd)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(CarbonTheme.tertiary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .carbonCard(padding: CarbonTheme.Spacing.md)

            VStack(alignment: .leading, spacing: CarbonTheme.Spacing.xs) {
                Text(tr("平均心率", "Avg HR"))
                    .font(CarbonTheme.Typography.bodySm)
                    .foregroundStyle(CarbonTheme.onSurfaceVariant)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
                Text(detail.avgHRText)
                    .font(CarbonTheme.Typography.monoTitleMd)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(CarbonTheme.hr)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .carbonCard(padding: CarbonTheme.Spacing.md)
        }
    }

    // MARK: - Training Effect & Weight Status Note

    private func teAndWeightStatusCard(_ detail: StrengthActivityDetail) -> some View {
        let cleanedHeadline: String = {
            if detail.teAndCaloriesText.hasPrefix("有氧 TE 0.0 · ") {
                let kcal = detail.teAndCaloriesText.replacingOccurrences(of: "有氧 TE 0.0 · ", with: "")
                return tr("抗阻消耗 \(kcal) · 容量 \(ActivityPosterBuilder.formatVolumeText(detail.totalVolumeText))", "\(kcal) · Vol \(tl(ActivityPosterBuilder.formatVolumeText(detail.totalVolumeText)))")
            }
            return tl(detail.teAndCaloriesText)
        }()
        return HStack(spacing: CarbonTheme.Spacing.md) {
            VStack(alignment: .leading, spacing: CarbonTheme.Spacing.xs) {
                Text(cleanedHeadline)
                    .font(CarbonTheme.Typography.titleMd)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
                    .foregroundStyle(CarbonTheme.onSurface)
                Text(tl(detail.weightStatusNote))
                    .font(CarbonTheme.Typography.bodySm)
                    .foregroundStyle(CarbonTheme.onSurfaceVariant)
            }
            .layoutPriority(1)

            Spacer(minLength: 4)

            Text(tl(detail.workDurationText))
                .font(CarbonTheme.Typography.monoSm)
                .monospacedDigit()
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(CarbonTheme.secondary)
        }
        .carbonCard(hasCarbonWeave: true)
    }

    // MARK: - Exercise Sets Breakdown

    private func exerciseSetsCard(_ detail: StrengthActivityDetail) -> some View {
        VStack(alignment: .leading, spacing: CarbonTheme.Spacing.md) {
            HStack(spacing: 8) {
                Text(tr("每组动作识别明细", "Exercise Sets"))
                    .font(CarbonTheme.Typography.titleMd)
                    .foregroundStyle(CarbonTheme.onSurface)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .layoutPriority(1)
                Spacer(minLength: 4)
                Text("Active / Rest")
                    .font(CarbonTheme.Typography.bodySm)
                    .lineLimit(1)
                    .foregroundStyle(CarbonTheme.primary)
            }

            if detail.sets.isEmpty {
                Text(tr("当前活动未包含手腕动作识别组明细", "No auto-detected wrist sets recorded"))
                    .font(CarbonTheme.Typography.bodySm)
                    .foregroundStyle(CarbonTheme.onSurfaceVariant)
            } else {
                VStack(spacing: CarbonTheme.Spacing.sm) {
                    ForEach(Array(detail.sets.enumerated()), id: \.element.id) { idx, setItem in
                        Button {
                            CarbonHaptics.tapLight()
                            editingSetItem = setItem
                        } label: {
                            HStack(spacing: CarbonTheme.Spacing.sm) {
                                VStack(alignment: .leading, spacing: CarbonTheme.Spacing.xs) {
                                    HStack(spacing: CarbonTheme.Spacing.sm) {
                                        Text(setItem.setNumberText)
                                            .font(CarbonTheme.Typography.monoSm)
                                            .foregroundStyle(setItem.isHighlighted ? CarbonTheme.primary : CarbonTheme.onSurfaceVariant)
                                        Text(tl(setItem.exerciseName))
                                            .font(CarbonTheme.Typography.bodyMd.weight(.semibold))
                                            .foregroundStyle(CarbonTheme.onSurface)
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.84)
                                        if let conf = setItem.confidenceText {
                                            Text(conf)
                                                .font(CarbonTheme.Typography.bodySm)
                                                .monospacedDigit()
                                                .lineLimit(1)
                                                .foregroundStyle(CarbonTheme.secondary)
                                        }
                                    }
                                    Text(tl(setItem.detailLineText))
                                        .font(CarbonTheme.Typography.bodySm)
                                        .monospacedDigit()
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.84)
                                        .foregroundStyle(CarbonTheme.onSurfaceVariant)
                                }
                                .layoutPriority(1)

                                Spacer(minLength: 4)

                                VStack(alignment: .trailing, spacing: 2) {
                                    Text(tl(setItem.repsText))
                                        .font(CarbonTheme.Typography.monoTitleMd)
                                        .monospacedDigit()
                                        .lineLimit(1)
                                        .foregroundStyle(CarbonTheme.onSurface)
                                    Text(tr("改重量", "Edit"))
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(CarbonTheme.primary)
                                }
                                .fixedSize(horizontal: true, vertical: false)
                            }
                            .padding(CarbonTheme.Spacing.md)
                            .background(
                                CarbonTheme.surfaceContainerHigh,
                                in: RoundedRectangle(cornerRadius: CarbonTheme.Radius.md, style: .continuous)
                            )
                            .overlay(alignment: .leading) {
                                if setItem.isHighlighted {
                                    Rectangle()
                                        .fill(CarbonTheme.primary)
                                        .frame(width: 2)
                                }
                            }
                            .clipShape(RoundedRectangle(cornerRadius: CarbonTheme.Radius.md, style: .continuous))
                        }
                        .buttonStyle(CarbonPressableStyle())
                        .carbonStagger(idx + 2)
                    }
                }
            }
        }
        .carbonCard()
    }

    // MARK: - HR Zones (Z1–Z4)

    private func hrZonesCard(_ detail: StrengthActivityDetail) -> some View {
        VStack(alignment: .leading, spacing: CarbonTheme.Spacing.md) {
            Text(tr("心率区间分布 (Z1–Z4)", "Heart Rate Zones (Z1–Z4)"))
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
