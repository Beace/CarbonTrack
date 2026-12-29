import SwiftUI

/// Screen 2: `运动记录` (`screens/activities/ActivitiesList.html`) — With `matchedGeometryEffect` Sliding Filter Pill & Spring Reflow
struct ActivitiesListView: View {
    let store: CarbonTrackStore
    let onNavigate: (TelemetryRoute) -> Void

    @Environment(\.carbonAdaptiveLayout) private var layout
    @State private var selectedFilter: ActivityCategoryFilter = .all
    @Namespace private var filterNamespace

    private var snap: TelemetrySnapshot { store.snapshot }

    private struct DateGroup: Identifiable {
        let id: String
        let title: String
        let weekday: String
        let items: [ActivitySummaryItem]
    }

    private var groupedActivities: [DateGroup] {
        let filtered = snap.activities.filter { item in
            selectedFilter == .all || item.category == selectedFilter
        }
        var groups: [DateGroup] = []
        for item in filtered {
            if let idx = groups.firstIndex(where: { $0.title == item.dateGroupTitle }) {
                let existing = groups[idx]
                groups[idx] = DateGroup(
                    id: existing.id,
                    title: existing.title,
                    weekday: existing.weekday,
                    items: existing.items + [item]
                )
            } else {
                groups.append(
                    DateGroup(
                        id: item.dateGroupTitle,
                        title: item.dateGroupTitle,
                        weekday: item.weekdayText,
                        items: [item]
                    )
                )
            }
        }
        return groups
    }

    var body: some View {
        let cardColumns = Array(
            repeating: GridItem(.flexible(), spacing: layout.paneGutter, alignment: .top),
            count: layout.activityListColumns
        )

        ScrollView {
            VStack(alignment: .leading, spacing: CarbonTheme.Spacing.section) {
                weeklyOverviewCard
                    .carbonStagger(0)

                filterChipsBar
                    .carbonStagger(1)

                if groupedActivities.isEmpty {
                    Text(tr("当前分类暂无运动记录", "No activities in this category"))
                        .font(CarbonTheme.Typography.bodyMd)
                        .foregroundStyle(CarbonTheme.onSurfaceVariant)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.vertical, 40)
                        .transition(.opacity)
                } else {
                    ForEach(Array(groupedActivities.enumerated()), id: \.element.id) { groupIdx, group in
                        VStack(alignment: .leading, spacing: CarbonTheme.Spacing.md) {
                            HStack {
                                Text(tl(group.title))
                                    .font(CarbonTheme.Typography.titleMd)
                                    .foregroundStyle(CarbonTheme.onSurface)
                                Spacer()
                                Text(tl(group.weekday))
                                    .font(CarbonTheme.Typography.bodySm)
                                    .foregroundStyle(CarbonTheme.onSurfaceVariant)
                            }

                            if layout.activityListColumns > 1 {
                                LazyVGrid(columns: cardColumns, spacing: CarbonTheme.Spacing.md) {
                                    ForEach(group.items) { item in
                                        activityCard(item)
                                            .transition(.opacity.combined(with: .scale(scale: 0.97)))
                                    }
                                }
                            } else {
                                ForEach(group.items) { item in
                                    activityCard(item)
                                        .transition(.opacity.combined(with: .scale(scale: 0.97)))
                                }
                            }
                        }
                        .carbonStagger(groupIdx + 2)
                        .transition(.opacity.combined(with: .scale(scale: 0.98)))
                    }
                }
            }
            .animation(CarbonTheme.Motion.stateChange, value: selectedFilter)
            .frame(maxWidth: layout.readableContentMaxWidth)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, layout.horizontalPadding)
            .padding(.top, CarbonTheme.Spacing.lg)
            .padding(.bottom, layout.bottomContentInset)
        }
        .refreshable {
            await store.syncNow()
        }
    }

    // MARK: - Weekly Motorsport Telemetry Summary

    private var weeklyOverviewCard: some View {
        VStack(alignment: .leading, spacing: CarbonTheme.Spacing.md) {
            HStack {
                Text(tr("本周训练总览", "Weekly Overview"))
                    .font(CarbonTheme.Typography.titleMd)
                    .foregroundStyle(CarbonTheme.onSurface)
                    .lineLimit(1)
                Spacer()
                Text(String(format: "ACWR %.2f", snap.weeklyOverview.acwr))
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .lineLimit(1)
                    .foregroundStyle(CarbonTheme.secondary)
            }

            HStack(spacing: CarbonTheme.Spacing.sm) {
                weeklyMetricColumn(
                    label: tr("运动次数", "Workouts"),
                    value: tr("\(snap.weeklyOverview.workoutCount) 次", "\(snap.weeklyOverview.workoutCount)"),
                    color: CarbonTheme.primary
                )
                weeklyMetricColumn(
                    label: tr("累计时长", "Total Time"),
                    value: snap.weeklyOverview.totalDurationText,
                    color: CarbonTheme.onSurface
                )
                weeklyMetricColumn(
                    label: tr("7日负荷", "7D Load"),
                    value: "\(snap.weeklyOverview.sevenDayLoad)",
                    color: CarbonTheme.onSurface
                )
            }
        }
        .carbonCard(topAccent: CarbonTheme.primary, hasCarbonWeave: true)
    }

    private func weeklyMetricColumn(label: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: CarbonTheme.Spacing.xs) {
            Text(label)
                .font(CarbonTheme.Typography.bodySm)
                .foregroundStyle(CarbonTheme.onSurfaceVariant)
                .lineLimit(1)
                .minimumScaleFactor(0.84)
            Text(value)
                .font(CarbonTheme.Typography.monoTitleMd)
                .monospacedDigit()
                .contentTransition(.numericText())
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.80)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Sliding Filter Chips (`matchedGeometryEffect`)

    private var filterChipsBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: CarbonTheme.Spacing.sm) {
                ForEach(ActivityCategoryFilter.allCases) { filter in
                    let isSelected = selectedFilter == filter
                    Button {
                        guard selectedFilter != filter else { return }
                        CarbonHaptics.selection()
                        withAnimation(CarbonTheme.Motion.stateChange) {
                            selectedFilter = filter
                        }
                    } label: {
                        Text(filter.title)
                            .font(CarbonTheme.Typography.labelSm)
                            .foregroundStyle(isSelected ? CarbonTheme.onPrimaryContainer : CarbonTheme.onSurfaceVariant)
                            .padding(.horizontal, CarbonTheme.Spacing.md)
                            .padding(.vertical, 7)
                            .background {
                                if isSelected {
                                    Capsule()
                                        .fill(CarbonTheme.primaryContainer)
                                        .matchedGeometryEffect(id: "activeFilterCapsule", in: filterNamespace)
                                } else {
                                    Capsule()
                                        .fill(CarbonTheme.surfaceContainerHigh)
                                        .overlay {
                                            Capsule().strokeBorder(CarbonTheme.outlineVariant, lineWidth: 1)
                                        }
                                }
                            }
                    }
                    .buttonStyle(CarbonPressableStyle(pressedScale: 0.94, hapticOnTap: false))
                }
            }
        }
    }

    // MARK: - Individual Activity Card

    @ViewBuilder
    private func activityCard(_ item: ActivitySummaryItem) -> some View {
        if item.detailKind == .none {
            cardContent(item, isInteractive: false)
        } else {
            Button {
                switch item.detailKind {
                case .run:
                    onNavigate(.runDetail(activityID: item.id))
                case .strength:
                    onNavigate(.strengthDetail(activityID: item.id))
                case .none:
                    break
                }
            } label: {
                cardContent(item, isInteractive: true)
            }
            .buttonStyle(CarbonPressableStyle())
        }
    }

    private func cardContent(_ item: ActivitySummaryItem, isInteractive: Bool) -> some View {
        VStack(alignment: .leading, spacing: CarbonTheme.Spacing.md) {
            HStack(spacing: CarbonTheme.Spacing.sm) {
                ZStack {
                    RoundedRectangle(cornerRadius: CarbonTheme.Radius.md, style: .continuous)
                        .fill(CarbonTheme.surfaceContainerHigh)
                        .frame(width: 36, height: 36)
                    Image(systemName: item.sfSymbolName)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(color(for: item.iconAccent))
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(tl(item.title))
                        .font(CarbonTheme.Typography.titleMd)
                        .foregroundStyle(CarbonTheme.onSurface)
                        .lineLimit(1)
                        .minimumScaleFactor(0.84)
                    Text(tl(item.subtitle))
                        .font(CarbonTheme.Typography.bodySm)
                        .monospacedDigit()
                        .foregroundStyle(CarbonTheme.onSurfaceVariant)
                        .lineLimit(1)
                        .minimumScaleFactor(0.84)
                }
                .layoutPriority(1)

                Spacer(minLength: 4)

                if let primaryVal = item.trailingPrimaryValue {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(tl(primaryVal))
                            .font(CarbonTheme.Typography.monoSm)
                            .monospacedDigit()
                            .lineLimit(1)
                            .foregroundStyle(CarbonTheme.secondary)
                        if let secVal = item.trailingSecondaryValue {
                            Text(tl(secVal))
                                .font(CarbonTheme.Typography.bodySm)
                                .monospacedDigit()
                                .lineLimit(1)
                                .foregroundStyle(CarbonTheme.onSurfaceVariant)
                        }
                    }
                    .fixedSize(horizontal: true, vertical: false)
                } else if let note = item.trailingNote, !isInteractive {
                    Text(tl(note))
                        .font(CarbonTheme.Typography.bodySm)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(CarbonTheme.onSurfaceVariant)
                } else if isInteractive {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(CarbonTheme.onSurfaceVariant)
                }
            }

            if !item.metrics.isEmpty {
                Divider()
                    .overlay(CarbonTheme.outlineVariant)

                HStack(spacing: CarbonTheme.Spacing.sm) {
                    ForEach(item.metrics) { metric in
                        VStack(alignment: .leading, spacing: CarbonTheme.Spacing.xs) {
                            Text(tl(metric.label))
                                .font(CarbonTheme.Typography.bodySm)
                                .foregroundStyle(CarbonTheme.onSurfaceVariant)
                                .lineLimit(1)
                                .minimumScaleFactor(0.82)
                            Text(tl(metric.value))
                                .font(CarbonTheme.Typography.monoSm)
                                .monospacedDigit()
                                .foregroundStyle(color(for: metric.accentRole))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
        .carbonCard(leftAccent: item.hasPrimaryLeftAccent ? CarbonTheme.primary : nil)
    }

    private func color(for role: MetricAccentRole) -> Color {
        switch role {
        case .neutral: CarbonTheme.onSurface
        case .primary: CarbonTheme.primary
        case .secondary: CarbonTheme.secondary
        case .tertiary: CarbonTheme.tertiary
        case .hr: CarbonTheme.hr
        }
    }
}
