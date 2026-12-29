import SwiftUI

/// Tab 4 (`训练计划`): Garmin Connect Training Ecosystem Hub
/// 1. `日历` (Monthly Training Calendar `/calendar-service/year/{y}/month/{m-1}` + Day Drilldown)
/// 2. `课表` (Structured Interval Workout Builder + Push & Schedule onto FR255)
/// 3. `PB与徽章` (Personal Records Trophy Hall + Earned Badges + Step Goal Editor)
struct TrainingHubView: View {
    let store: CarbonTrackStore
    let onNavigate: (TelemetryRoute) -> Void

    enum HubSection: String, CaseIterable, Identifiable {
        case calendar = "日历"
        case workouts = "课表"
        case records = "PB与徽章"

        var id: String { rawValue }

        var title: String {
            switch self {
            case .calendar: tr("日历", "Calendar")
            case .workouts: tr("课表", "Workouts")
            case .records: tr("PB与徽章", "PB & Badges")
            }
        }
    }

    enum WorkoutFilterCategory: String, CaseIterable, Identifiable {
        case all = "全部"
        case aerobic = "有氧基础"
        case tempo = "节奏阈值"
        case interval = "速度间歇"
        case strength = "力量体能"

        var id: String { rawValue }

        var title: String {
            switch self {
            case .all: tr("全部", "All")
            case .aerobic: tr("有氧基础", "Aerobic")
            case .tempo: tr("节奏阈值", "Tempo")
            case .interval: tr("速度间歇", "Intervals")
            case .strength: tr("力量体能", "Strength")
            }
        }

        var tint: Color {
            switch self {
            case .all: CarbonTheme.primary
            case .aerobic: CarbonTheme.secondary
            case .tempo: CarbonTheme.tertiary
            case .interval: CarbonTheme.primary
            case .strength: CarbonTheme.sleep
            }
        }
    }

    @Environment(\.carbonAdaptiveLayout) private var layout
    @State private var selectedSection: HubSection = .calendar
    @State private var selectedWorkoutFilter: WorkoutFilterCategory = .all
    @State private var showAllWorkouts: Bool = false
    @State private var selectedPRCategory: PersonalRecordCategory = .all
    @State private var isShowingWorkoutBuilder = false
    @State private var schedulingWorkout: StructuredWorkoutItem? = nil

    // Calendar state
    @State private var displayedYear: Int = Calendar.current.component(.year, from: Date())
    @State private var displayedMonth: Int = Calendar.current.component(.month, from: Date())
    @State private var selectedDateISO: String = {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyy-MM-dd"
        return fmt.string(from: Date())
    }()

    @Namespace private var sectionNS

    private var snap: TelemetrySnapshot { store.snapshot }

    var body: some View {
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
                }

                hubSectionSelectorBar
                    .frame(maxWidth: layout.isDuoExpanded ? 520 : .infinity)
                    .frame(maxWidth: .infinity)

                switch selectedSection {
                case .calendar:
                    monthlyCalendarSection
                case .workouts:
                    structuredWorkoutsSection
                case .records:
                    personalRecordsAndBadgesSection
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
            if selectedSection == .calendar {
                await store.ensureCalendarMonthLoaded(year: displayedYear, month: displayedMonth, forceRefresh: true)
            }
        }
        .task(id: "\(selectedSection.rawValue)-\(displayedYear)-\(displayedMonth)") {
            if selectedSection == .calendar {
                await store.ensureCalendarMonthLoaded(year: displayedYear, month: displayedMonth)
            }
        }
        .sheet(isPresented: $isShowingWorkoutBuilder) {
            IntervalWorkoutBuilderSheet(store: store)
        }
        .sheet(item: $schedulingWorkout) { wk in
            ScheduleWorkoutDateSheet(store: store, workout: wk)
                .presentationDetents([.height(340)])
        }
    }

    // MARK: - Top 4-Pill Section Switcher

    private var hubSectionSelectorBar: some View {
        HStack(spacing: 4) {
            ForEach(HubSection.allCases) { sec in
                let active = selectedSection == sec
                Button {
                    guard selectedSection != sec else { return }
                    CarbonHaptics.selection()
                    withAnimation(CarbonTheme.Motion.stateChange) {
                        selectedSection = sec
                    }
                } label: {
                    Text(sec.title)
                        .font(CarbonTheme.Typography.labelSm)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .foregroundStyle(active ? CarbonTheme.onPrimary : CarbonTheme.onSurfaceVariant)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background {
                            if active {
                                Capsule()
                                    .fill(CarbonTheme.primary)
                                    .matchedGeometryEffect(id: "hubSectionPill", in: sectionNS)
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

    // MARK: - 1. Monthly Training Calendar (`/calendar-service/year/{y}/month/{m-1}`)

    private var currentCalendarKey: String {
        String(format: "%04d-%02d", displayedYear, displayedMonth)
    }

    private var calendarMonthTitleText: String {
        if CarbonLanguageController.current == .zhHans {
            return String(format: "%04d年 %d月 训练日历", displayedYear, displayedMonth)
        }
        let months = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
        let monthName = months[max(0, min(11, displayedMonth - 1))]
        return "\(monthName) \(displayedYear)"
    }

    private var monthlyCalendarSection: some View {
        let dataset = store.calendarCache[currentCalendarKey]
        let dayCells = makeMonthGridDays(year: displayedYear, month: displayedMonth)
        let selectedItems = dataset?.itemsByDate[selectedDateISO] ?? []

        let calendarGridCard = VStack(alignment: .leading, spacing: CarbonTheme.Spacing.md) {
            // Month Header + Summary Strip
            HStack {
                Button {
                    shiftMonth(by: -1)
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(CarbonTheme.onSurface)
                        .frame(width: 34, height: 34)
                        .background(CarbonTheme.surfaceContainerHigh, in: Circle())
                }
                .buttonStyle(CarbonPressableStyle())

                Spacer()
                Text(calendarMonthTitleText)
                    .font(CarbonTheme.Typography.titleMd)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.88)
                    .foregroundStyle(CarbonTheme.onSurface)
                Spacer()

                Button {
                    shiftMonth(by: 1)
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(CarbonTheme.onSurface)
                        .frame(width: 34, height: 34)
                        .background(CarbonTheme.surfaceContainerHigh, in: Circle())
                }
                .buttonStyle(CarbonPressableStyle())
            }

            HStack {
                calendarMiniStat(tr("月跑量", "Run Dist"), String(format: "%.1f km", dataset?.totalDistanceKm ?? 0), CarbonTheme.primary)
                calendarMiniStat(tr("完成训练", "Workouts"), tr("\(dataset?.totalWorkouts ?? 0) 次", "\(dataset?.totalWorkouts ?? 0)"), CarbonTheme.secondary)
                calendarMiniStat(tr("累计时长", "Total Time"), dataset?.totalDurationText ?? "0m", CarbonTheme.onSurface)
                calendarMiniStat(tr("计划课表", "Scheduled"), tr("\(dataset?.scheduledCount ?? 0) 节", "\(dataset?.scheduledCount ?? 0)"), CarbonTheme.sleep)
            }

            // 7-Column Weekday Header (`一..日` / `Mon..Sun`)
            let weekdays = CarbonLanguageController.current == .zhHans
                ? ["一", "二", "三", "四", "五", "六", "日"]
                : ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
            HStack(spacing: 4) {
                ForEach(weekdays, id: \.self) { w in
                    Text(w)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(CarbonTheme.onSurfaceVariant)
                        .frame(maxWidth: .infinity)
                }
            }

            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7),
                spacing: 6
            ) {
                ForEach(Array(dayCells.enumerated()), id: \.offset) { _, cell in
                    if let dayNum = cell.day, let iso = cell.iso {
                        let entries = dataset?.itemsByDate[iso] ?? []
                        let isPicked = selectedDateISO == iso
                        Button {
                            CarbonHaptics.selection()
                            selectedDateISO = iso
                        } label: {
                            VStack(spacing: 3) {
                                Text("\(dayNum)")
                                    .font(.system(size: 12, weight: isPicked ? .bold : .medium, design: .monospaced))
                                    .foregroundStyle(isPicked ? CarbonTheme.onPrimary : (entries.isEmpty ? CarbonTheme.onSurfaceVariant : CarbonTheme.onSurface))
                                HStack(spacing: 2) {
                                    ForEach(entries.prefix(3)) { item in
                                        Circle()
                                            .fill(isPicked ? CarbonTheme.onPrimary : dotColor(for: item.itemKind))
                                            .frame(width: 4.5, height: 4.5)
                                    }
                                }
                                .frame(height: 5)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .background(
                                isPicked
                                    ? CarbonTheme.primary
                                    : (!entries.isEmpty ? CarbonTheme.surfaceContainerHigh : Color.clear),
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                            )
                        }
                        .buttonStyle(.plain)
                    } else {
                        Color.clear.frame(height: 36)
                    }
                }
            }

            HStack(spacing: 12) {
                calendarLegend(CarbonTheme.primary, tr("跑步", "Run"))
                calendarLegend(CarbonTheme.tertiary, tr("力量", "Strength"))
                calendarLegend(CarbonTheme.secondary, tr("其他有氧", "Cardio"))
                calendarLegend(CarbonTheme.sleep, tr("计划课表", "Planned"))
            }
        }
        .carbonCard(topAccent: CarbonTheme.primary)

        let selectedDayCard = VStack(alignment: .leading, spacing: CarbonTheme.Spacing.md) {
            HStack(alignment: .center, spacing: 8) {
                Text(tr("\(selectedDateISO) 当日记录", "\(selectedDateISO) Schedule"))
                    .font(CarbonTheme.Typography.titleMd)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .foregroundStyle(CarbonTheme.onSurface)
                Spacer()
                if !selectedItems.isEmpty {
                    Text(tr("\(selectedItems.count) 项", "\(selectedItems.count) items"))
                        .font(CarbonTheme.Typography.monoSm)
                        .foregroundStyle(CarbonTheme.onSurfaceVariant)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(CarbonTheme.surfaceContainerHigh, in: Capsule())
                }
            }

            if selectedItems.isEmpty {
                Text(tr("当日无运动或计划课表（可在「课表」页将间歇计划排入该日）", "No activities or scheduled workouts on this day (schedule one from the Workouts tab)."))
                    .font(CarbonTheme.Typography.bodySm)
                    .foregroundStyle(CarbonTheme.onSurfaceVariant)
            } else {
                ForEach(selectedItems) { entry in
                    let durationText = entry.durationSeconds > 0
                        ? GarminFormatter.mmss(seconds: entry.durationSeconds)
                        : nil
                    let showDuration = entry.itemKind != "workout"
                        && durationText != nil
                        && !(durationText.map { entry.subtitle.contains($0) } ?? false)

                    Button {
                        guard let actID = entry.activityID else { return }
                        if entry.itemKind == "strength" {
                            onNavigate(.strengthDetail(activityID: actID))
                        } else {
                            onNavigate(.runDetail(activityID: actID))
                        }
                    } label: {
                        HStack(spacing: 10) {
                            Circle()
                                .fill(dotColor(for: entry.itemKind))
                                .frame(width: 9, height: 9)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(tl(entry.title))
                                    .font(CarbonTheme.Typography.bodyMd.weight(.semibold))
                                    .foregroundStyle(CarbonTheme.onSurface)
                                    .lineLimit(1)
                                Text(tl(entry.subtitle))
                                    .font(CarbonTheme.Typography.monoSm)
                                    .foregroundStyle(CarbonTheme.onSurfaceVariant)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 8)
                            if showDuration, let durationText {
                                VStack(alignment: .trailing, spacing: 2) {
                                    if entry.itemKind == "run", entry.distanceKm >= 0.05, !entry.subtitle.contains("km") {
                                        Text(String(format: "%.2f km", entry.distanceKm))
                                            .font(CarbonTheme.Typography.monoSm.weight(.semibold))
                                            .foregroundStyle(CarbonTheme.primary)
                                    }
                                    Text(durationText)
                                        .font(CarbonTheme.Typography.monoSm)
                                        .foregroundStyle(CarbonTheme.onSurfaceVariant)
                                }
                            }
                            if entry.activityID != nil {
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(CarbonTheme.onSurfaceVariant)
                            }
                        }
                        .padding(12)
                        .background(CarbonTheme.surfaceContainerHigh, in: RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .carbonCard()

        return Group {
            if layout.isDuoExpanded {
                // iPhone Duo Unfolded: Calendar Grid on Left Pane, Selected Day Drilldown on Right Pane
                HStack(alignment: .top, spacing: layout.paneGutter) {
                    calendarGridCard
                        .frame(maxWidth: .infinity, alignment: .top)
                    selectedDayCard
                        .frame(maxWidth: .infinity, alignment: .top)
                }
            } else {
                VStack(alignment: .leading, spacing: CarbonTheme.Spacing.lg) {
                    calendarGridCard
                    selectedDayCard
                }
            }
        }
    }

    private func shiftMonth(by delta: Int) {
        CarbonHaptics.selection()
        var m = displayedMonth + delta
        var y = displayedYear
        if m < 1 {
            m = 12
            y -= 1
        } else if m > 12 {
            m = 1
            y += 1
        }
        displayedYear = y
        displayedMonth = m
        selectedDateISO = String(format: "%04d-%02d-01", y, m)
    }

    private func makeMonthGridDays(year: Int, month: Int) -> [(day: Int?, iso: String?)] {
        var cal = Calendar(identifier: .gregorian)
        cal.firstWeekday = 2 // Monday
        guard let firstOfMonth = cal.date(from: DateComponents(year: year, month: month, day: 1)),
              let range = cal.range(of: .day, in: .month, for: firstOfMonth)
        else { return [] }

        let weekday = cal.component(.weekday, from: firstOfMonth) // Sun=1, Mon=2..Sat=7
        let leadingBlanks = (weekday + 5) % 7

        var cells: [(Int?, String?)] = Array(repeating: (nil, nil), count: leadingBlanks)
        for day in range {
            cells.append((day, String(format: "%04d-%02d-%02d", year, month, day)))
        }
        return cells
    }

    private func dotColor(for kind: String) -> Color {
        switch kind {
        case "run": CarbonTheme.primary
        case "strength": CarbonTheme.tertiary
        case "workout": CarbonTheme.sleep
        default: CarbonTheme.secondary
        }
    }

    private func calendarMiniStat(_ label: String, _ val: String, _ tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.system(size: 10.5)).foregroundStyle(CarbonTheme.onSurfaceVariant).lineLimit(1).minimumScaleFactor(0.82)
            Text(val).font(CarbonTheme.Typography.monoSm).foregroundStyle(tint).lineLimit(1).minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func calendarLegend(_ color: Color, _ label: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(label).font(.system(size: 10.5)).foregroundStyle(CarbonTheme.onSurfaceVariant).lineLimit(1)
        }
    }

    // MARK: - 3. Redesigned Structured Workouts Studio (Hero Recommendation + Deduplicated 2-Col Compact Grid)

    private struct DeduplicatedWorkout: Identifiable {
        let workout: StructuredWorkoutItem
        let category: WorkoutFilterCategory
        let duplicateCount: Int
        var id: String { workout.id }
    }

    private func workoutCategory(for wk: StructuredWorkoutItem) -> WorkoutFilterCategory {
        let lower = wk.name.lowercased()
        let sport = wk.sportKey.lowercased()
        if sport.contains("strength") || lower.contains("力量") || lower.contains("核心") || lower.contains("拉伸") || lower.contains("瑜伽") {
            return .strength
        }
        if lower.contains("间歇") || lower.contains("冲刺") || lower.contains("800") || lower.contains("400") || lower.contains("vo2") || lower.contains("interval") || lower.contains("无氧") {
            return .interval
        }
        if lower.contains("节奏") || lower.contains("阈值") || lower.contains("tempo") || lower.contains("threshold") || lower.contains("乳酸") {
            return .tempo
        }
        return .aerobic
    }

    private func workoutProfileBars(for category: WorkoutFilterCategory) -> [Double] {
        switch category {
        case .aerobic:
            [0.32, 0.48, 0.52, 0.54, 0.52, 0.48, 0.34]
        case .tempo:
            [0.30, 0.52, 0.76, 0.80, 0.78, 0.50, 0.32]
        case .interval:
            [0.30, 0.94, 0.38, 0.96, 0.38, 0.94, 0.32]
        case .strength:
            [0.42, 0.78, 0.32, 0.82, 0.32, 0.78, 0.36]
        case .all:
            [0.35, 0.65, 0.80, 0.65, 0.35]
        }
    }

    private func workoutZoneCaption(for category: WorkoutFilterCategory) -> String {
        switch category {
        case .aerobic: tr("Z1–Z2 有氧", "Z1–Z2 Aerobic")
        case .tempo: tr("Z3–Z4 阈值", "Z3–Z4 Tempo")
        case .interval: tr("Z4–Z5 间歇", "Z4–Z5 Intervals")
        case .strength: tr("力量抗阻", "Strength")
        case .all: tr("综合训练", "Mixed")
        }
    }

    private func shortDurationBadge(_ text: String) -> String {
        text.replacingOccurrences(of: " 分钟", with: "m")
            .replacingOccurrences(of: "分钟", with: "m")
            .replacingOccurrences(of: " min", with: "m")
    }

    private var deduplicatedWorkouts: [DeduplicatedWorkout] {
        var orderedKeys: [String] = []
        var firstByKey: [String: StructuredWorkoutItem] = [:]
        var countByKey: [String: Int] = [:]

        for wk in snap.structuredWorkouts {
            let key = "\(wk.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())|\(wk.estimatedDurationText)"
            if firstByKey[key] == nil {
                orderedKeys.append(key)
                firstByKey[key] = wk
            }
            countByKey[key, default: 0] += 1
        }

        return orderedKeys.compactMap { key in
            guard let wk = firstByKey[key] else { return nil }
            return DeduplicatedWorkout(
                workout: wk,
                category: workoutCategory(for: wk),
                duplicateCount: countByKey[key] ?? 1
            )
        }
    }

    private var recommendedWorkout: DeduplicatedWorkout? {
        let items = deduplicatedWorkouts
        guard !items.isEmpty else { return nil }
        let readiness = snap.readiness.score
        let preferred: WorkoutFilterCategory = if readiness >= 76 {
            .tempo
        } else if readiness >= 60 {
            .aerobic
        } else {
            .aerobic
        }
        return items.first(where: { $0.category == preferred })
            ?? items.first(where: { $0.category == .interval })
            ?? items.first
    }

    private var structuredWorkoutsSection: some View {
        let allDeduped = deduplicatedWorkouts
        let filtered = selectedWorkoutFilter == .all
            ? allDeduped
            : allDeduped.filter { $0.category == selectedWorkoutFilter }
        let collapseLimit = 6
        let visibleItems = (showAllWorkouts || filtered.count <= collapseLimit)
            ? filtered
            : Array(filtered.prefix(collapseLimit))
        let gridCols = Array(
            repeating: GridItem(.flexible(), spacing: layout.isDuoExpanded ? 14 : CarbonTheme.Spacing.sm),
            count: layout.compactGridColumns
        )

        return VStack(alignment: .leading, spacing: CarbonTheme.Spacing.md) {
            // 1. Hero Featured Card: Readiness-Matched Recommendation + Intensity Profile Visual + Quick Builder CTA
            if let hero = recommendedWorkout {
                let heroTint = hero.category.tint
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .center, spacing: 8) {
                        HStack(spacing: 5) {
                            Image(systemName: "sparkles")
                                .font(.system(size: 11.5, weight: .bold))
                                .foregroundStyle(heroTint)
                            Text(tr("今日推荐 · 匹配准备度 \(snap.readiness.score)", "Today Pick · Readiness \(snap.readiness.score)"))
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                                .foregroundStyle(heroTint)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(heroTint.opacity(0.14), in: Capsule())

                        Spacer(minLength: 4)

                        Button {
                            CarbonHaptics.tapLight()
                            isShowingWorkoutBuilder = true
                        } label: {
                            HStack(spacing: 3) {
                                Image(systemName: "plus")
                                    .font(.system(size: 10.5, weight: .heavy))
                                Text(tr("新建间歇", "New Workout"))
                                    .font(.system(size: 11.5, weight: .bold))
                                    .lineLimit(1)
                            }
                            .fixedSize(horizontal: true, vertical: false)
                            .foregroundStyle(CarbonTheme.onPrimary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(CarbonTheme.primary, in: Capsule())
                        }
                        .buttonStyle(CarbonPressableStyle())
                    }

                    HStack(alignment: .bottom, spacing: 10) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(tl(hero.workout.name))
                                .font(CarbonTheme.Typography.headlineMd)
                                .foregroundStyle(CarbonTheme.onSurface)
                                .lineLimit(2)
                            Text("\(workoutZoneCaption(for: hero.category)) · \(tl(hero.workout.stepsSummaryText))")
                                .font(CarbonTheme.Typography.bodySm)
                                .foregroundStyle(CarbonTheme.onSurfaceVariant)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        Text(shortDurationBadge(hero.workout.estimatedDurationText))
                            .font(CarbonTheme.Typography.monoMetric)
                            .monospacedDigit()
                            .foregroundStyle(heroTint)
                    }

                    // Visual Step-Intensity Profile Bars (Motorsport Telemetry Aesthetic)
                    WorkoutIntensityBarsView(
                        bars: workoutProfileBars(for: hero.category),
                        accent: heroTint,
                        height: 36
                    )

                    HStack(spacing: 8) {
                        Button {
                            CarbonHaptics.tapLight()
                            schedulingWorkout = hero.workout
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "calendar.badge.plus")
                                    .font(.system(size: 13, weight: .bold))
                                Text(tr("排入 \(snap.deviceModelCode) 日历", "Schedule to \(snap.deviceModelCode)"))
                                    .font(CarbonTheme.Typography.labelSm)
                            }
                            .foregroundStyle(CarbonTheme.onPrimary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(CarbonTheme.primary, in: Capsule())
                        }
                        .buttonStyle(CarbonPressableStyle())

                        Button {
                            CarbonHaptics.tapLight()
                            isShowingWorkoutBuilder = true
                        } label: {
                            Text(tr("定制配速", "Customize"))
                                .font(CarbonTheme.Typography.labelSm)
                                .foregroundStyle(CarbonTheme.onSurface)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                                .background(CarbonTheme.surfaceContainerHigh, in: Capsule())
                                .overlay {
                                    Capsule().strokeBorder(CarbonTheme.outlineVariant, lineWidth: 1)
                                }
                        }
                        .buttonStyle(CarbonPressableStyle())
                    }
                }
                .carbonCard(topAccent: heroTint, hasCarbonWeave: true)
            } else {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(tr("结构化课表工坊", "Workout Studio"))
                            .font(CarbonTheme.Typography.titleMd)
                            .foregroundStyle(CarbonTheme.onSurface)
                            .lineLimit(1)
                        Text(tr("自定义配速间歇课表并一键推送至 \(snap.deviceModelCode)", "Build pace intervals and push directly to \(snap.deviceModelCode)"))
                            .font(CarbonTheme.Typography.bodySm)
                            .foregroundStyle(CarbonTheme.onSurfaceVariant)
                    }
                    Spacer()
                    Button {
                        CarbonHaptics.tapLight()
                        isShowingWorkoutBuilder = true
                    } label: {
                        Label(tr("新建间歇", "New"), systemImage: "plus")
                            .font(CarbonTheme.Typography.labelSm)
                            .foregroundStyle(CarbonTheme.onPrimary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(CarbonTheme.primary, in: Capsule())
                    }
                    .buttonStyle(CarbonPressableStyle())
                }
                .carbonCard(topAccent: CarbonTheme.primary, hasCarbonWeave: true)
            }

            // 2. Category Filter Chips + Deduplicated Count Header
            if !allDeduped.isEmpty {
                HStack(spacing: 8) {
                    Text(tr("我的课表库", "Workout Library"))
                        .font(CarbonTheme.Typography.titleMd)
                        .foregroundStyle(CarbonTheme.onSurface)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    let mergedAway = max(0, snap.structuredWorkouts.count - allDeduped.count)
                    Text(
                        mergedAway > 0
                            ? tr("已去重 \(allDeduped.count) 节 (合并 \(mergedAway) 重复)", "\(allDeduped.count) unique (\(mergedAway) merged)")
                            : tr("共 \(allDeduped.count) 节", "\(allDeduped.count) workouts")
                    )
                        .font(.system(size: 11, design: .monospaced))
                        .lineLimit(1)
                        .foregroundStyle(CarbonTheme.onSurfaceVariant)
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(WorkoutFilterCategory.allCases) { cat in
                            let active = selectedWorkoutFilter == cat
                            let count = cat == .all
                                ? allDeduped.count
                                : allDeduped.filter { $0.category == cat }.count
                            Button {
                                guard selectedWorkoutFilter != cat else { return }
                                CarbonHaptics.selection()
                                withAnimation(CarbonTheme.Motion.stateChange) {
                                    selectedWorkoutFilter = cat
                                    showAllWorkouts = false
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    if cat != .all {
                                        Circle()
                                            .fill(active ? CarbonTheme.onPrimary : cat.tint)
                                            .frame(width: 6, height: 6)
                                    }
                                    Text(cat.title)
                                        .font(.system(size: 11.5, weight: .semibold))
                                    if count > 0 {
                                        Text("\(count)")
                                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                                            .opacity(0.85)
                                    }
                                }
                                .foregroundStyle(active ? CarbonTheme.onPrimary : CarbonTheme.onSurfaceVariant)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 6.5)
                                .background(active ? CarbonTheme.primary : CarbonTheme.surfaceContainerHigh, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            // 3. Compact 2-Column Visual Workout Grid (High Information Density, Minimal Scrolling)
            if visibleItems.isEmpty {
                Text(
                    allDeduped.isEmpty
                        ? tr("当前佳明账号暂无结构化课表。点击「新建间歇」即可创建亚索 800m、阈值巡航或 400m 间歇课表并同步手表。", "No structured workouts found. Tap \"New Workout\" to build Yasso 800s, tempo, or track intervals and push to your watch.")
                        : tr("「\(selectedWorkoutFilter.title)」分类下暂无课表，可切换其他分类或新建间歇课表。", "No workouts in \"\(selectedWorkoutFilter.title)\". Switch categories or build a new interval workout.")
                )
                .font(CarbonTheme.Typography.bodySm)
                .foregroundStyle(CarbonTheme.onSurfaceVariant)
                .frame(maxWidth: .infinity, alignment: .leading)
                .carbonCard()
            } else {
                LazyVGrid(columns: gridCols, spacing: CarbonTheme.Spacing.sm) {
                    ForEach(visibleItems) { item in
                        compactWorkoutTile(item)
                    }
                }

                if filtered.count > collapseLimit {
                    Button {
                        CarbonHaptics.selection()
                        withAnimation(CarbonTheme.Motion.stateChange) {
                            showAllWorkouts.toggle()
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Text(showAllWorkouts ? tr("收起部分课表", "Show Fewer") : tr("展开其余 \(filtered.count - collapseLimit) 节历史课表", "Show \(filtered.count - collapseLimit) More"))
                                .font(CarbonTheme.Typography.labelSm)
                            Image(systemName: showAllWorkouts ? "chevron.up" : "chevron.down")
                                .font(.system(size: 11, weight: .bold))
                        }
                        .foregroundStyle(CarbonTheme.onSurfaceVariant)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(CarbonTheme.surfaceContainer, in: Capsule())
                        .overlay {
                            Capsule().strokeBorder(CarbonTheme.outlineVariant, lineWidth: 1)
                        }
                    }
                    .buttonStyle(CarbonPressableStyle())
                }
            }
        }
    }

    private func compactWorkoutTile(_ item: DeduplicatedWorkout) -> some View {
        let wk = item.workout
        let tint = item.category.tint

        return Button {
            CarbonHaptics.tapLight()
            schedulingWorkout = wk
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 4) {
                    Text(item.category.title)
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(tint)
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 2.5)
                        .background(tint.opacity(0.14), in: Capsule())

                    if item.duplicateCount > 1 {
                        Text("×\(item.duplicateCount)")
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(CarbonTheme.onSurfaceVariant)
                    }

                    Spacer(minLength: 2)

                    Text(shortDurationBadge(wk.estimatedDurationText))
                        .font(Font(UIFont.monospacedSystemFont(ofSize: 12, weight: .bold)))
                        .monospacedDigit()
                        .foregroundStyle(CarbonTheme.onSurface)
                }

                Text(tl(wk.name))
                    .font(.system(size: 13.5, weight: .bold))
                    .foregroundStyle(CarbonTheme.onSurface)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .frame(minHeight: 34, alignment: .topLeading)

                WorkoutIntensityBarsView(
                    bars: workoutProfileBars(for: item.category),
                    accent: tint,
                    height: 22
                )

                HStack(alignment: .center, spacing: 4) {
                    Text(workoutZoneCaption(for: item.category))
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(CarbonTheme.onSurfaceVariant)
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    HStack(spacing: 3) {
                        Image(systemName: "calendar.badge.plus")
                            .font(.system(size: 10, weight: .bold))
                        Text(tr("排期", "Plan"))
                            .font(.system(size: 10, weight: .bold))
                    }
                    .foregroundStyle(CarbonTheme.primary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3.5)
                    .background(CarbonTheme.primary.opacity(0.14), in: Capsule())
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .carbonCard(topAccent: tint, padding: 0)
        }
        .buttonStyle(CarbonPressableStyle())
    }

    // MARK: - 4. Personal Records (PB Hall with Steps/Running/Cycling/Swimming/Strength Tabs), Step Goal & Badges

    private var personalRecordsAndBadgesSection: some View {
        let twoCols = Array(
            repeating: GridItem(.flexible(), spacing: layout.isDuoExpanded ? 14 : 10),
            count: layout.compactGridColumns
        )

        let filteredPRs: [PersonalRecordItem] = if selectedPRCategory == .all {
            snap.personalRecords
        } else {
            snap.personalRecords.filter { $0.category == selectedPRCategory }
        }

        return VStack(alignment: .leading, spacing: CarbonTheme.Spacing.section) {
            // PB & Personal Records Hall
            VStack(alignment: .leading, spacing: CarbonTheme.Spacing.md) {
                HStack(spacing: 8) {
                    Image(systemName: "trophy.fill")
                        .foregroundStyle(CarbonTheme.tertiary)
                    Text(tr("个人纪录与最佳殿堂 (PB)", "Personal Records (PB)"))
                        .font(CarbonTheme.Typography.titleMd)
                        .foregroundStyle(CarbonTheme.onSurface)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .layoutPriority(1)
                    Spacer(minLength: 4)
                    Text(tr("共 \(filteredPRs.count) 项", "\(filteredPRs.count) PRs"))
                        .font(CarbonTheme.Typography.monoSm)
                        .lineLimit(1)
                        .foregroundStyle(CarbonTheme.onSurfaceVariant)
                }

                // Category Filter Bar (`全部 / 步数 / 跑步 / 骑行 / 泳池游泳 / 力量训练`)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(PersonalRecordCategory.allCases) { cat in
                            let active = selectedPRCategory == cat
                            let count = cat == .all
                                ? snap.personalRecords.count
                                : snap.personalRecords.filter { $0.category == cat }.count
                            Button {
                                guard selectedPRCategory != cat else { return }
                                CarbonHaptics.selection()
                                withAnimation(CarbonTheme.Motion.stateChange) {
                                    selectedPRCategory = cat
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: cat.sfSymbol)
                                        .font(.system(size: 10.5, weight: .semibold))
                                    Text(cat.displayTitle)
                                        .font(.system(size: 11.5, weight: .semibold))
                                    if count > 0 {
                                        Text("\(count)")
                                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                                            .foregroundStyle(active ? CarbonTheme.onPrimary.opacity(0.9) : CarbonTheme.onSurfaceVariant)
                                    }
                                }
                                .foregroundStyle(active ? CarbonTheme.onPrimary : CarbonTheme.onSurfaceVariant)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(active ? CarbonTheme.primary : CarbonTheme.surfaceContainerHigh, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if filteredPRs.isEmpty {
                    Text(tr("暂无「\(selectedPRCategory.displayTitle)」个人纪录，完成对应训练并同步\(store.activeGarminRegion.displayName)后自动收录。", "No \"\(selectedPRCategory.displayTitle)\" personal records yet. Sync workouts from \(store.activeGarminRegion.displayName) to unlock."))
                        .font(CarbonTheme.Typography.bodySm)
                        .foregroundStyle(CarbonTheme.onSurfaceVariant)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                        .background(CarbonTheme.surfaceContainerHigh, in: RoundedRectangle(cornerRadius: CarbonTheme.Radius.md))
                } else if selectedPRCategory == .steps {
                    // Clean Garmin-Connect-style list for the 5 Step Personal Records
                    VStack(spacing: 0) {
                        ForEach(Array(filteredPRs.enumerated()), id: \.element.id) { idx, pr in
                            HStack(spacing: 10) {
                                Image(systemName: pr.sfSymbol)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(CarbonTheme.secondary)
                                    .frame(width: 28, height: 28)
                                    .background(CarbonTheme.secondary.opacity(0.14), in: Circle())

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(tl(pr.categoryTitle))
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(CarbonTheme.onSurface)
                                    Text(pr.achievedDateText)
                                        .font(.system(size: 10.5, design: .monospaced))
                                        .foregroundStyle(CarbonTheme.onSurfaceVariant)
                                }

                                Spacer()

                                Text(tl(pr.formattedValue))
                                    .font(CarbonTheme.Typography.monoTitleMd)
                                    .monospacedDigit()
                                    .foregroundStyle(pr.id.hasPrefix("pr-16") ? CarbonTheme.secondary : CarbonTheme.primary)
                            }
                            .padding(.vertical, 10)
                            .overlay(alignment: .bottom) {
                                if idx < filteredPRs.count - 1 {
                                    Rectangle()
                                        .fill(CarbonTheme.outlineVariant.opacity(0.55))
                                        .frame(height: 0.5)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4)
                    .background(CarbonTheme.surfaceContainerHigh, in: RoundedRectangle(cornerRadius: CarbonTheme.Radius.md))
                } else {
                    LazyVGrid(columns: twoCols, spacing: 10) {
                        ForEach(filteredPRs) { pr in
                            Button {
                                if let actID = pr.activityID {
                                    if pr.category == .strength {
                                        onNavigate(.strengthDetail(activityID: actID))
                                    } else {
                                        onNavigate(.runDetail(activityID: actID))
                                    }
                                } else if pr.category == .steps {
                                    onNavigate(.metricHistory(.steps))
                                }
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack(spacing: 4) {
                                        Image(systemName: pr.sfSymbol)
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(pr.category == .steps ? CarbonTheme.secondary : CarbonTheme.tertiary)
                                        Text(tl(pr.categoryTitle))
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundStyle(CarbonTheme.onSurfaceVariant)
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.8)
                                        Spacer(minLength: 2)
                                        if pr.activityID != nil || pr.category == .steps {
                                            Image(systemName: "chevron.right")
                                                .font(.system(size: 9.5, weight: .semibold))
                                                .foregroundStyle(CarbonTheme.onSurfaceVariant.opacity(0.7))
                                        }
                                    }
                                    Text(tl(pr.formattedValue))
                                        .font(CarbonTheme.Typography.monoTitleMd)
                                        .monospacedDigit()
                                        .foregroundStyle(CarbonTheme.onSurface)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.8)
                                    Text("\(tl(pr.paceOrNoteText)) · \(pr.achievedDateText)")
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundStyle(CarbonTheme.secondary)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.75)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(12)
                                .background(CarbonTheme.surfaceContainerHigh, in: RoundedRectangle(cornerRadius: CarbonTheme.Radius.md))
                            }
                            .buttonStyle(CarbonPressableStyle())
                        }
                    }
                }
            }
            .carbonCard(topAccent: CarbonTheme.tertiary)

            // Daily Step Goal Quick Editor
            VStack(alignment: .leading, spacing: CarbonTheme.Spacing.md) {
                HStack(spacing: 8) {
                    Text(tr("每日步数目标设定", "Daily Step Goal"))
                        .font(CarbonTheme.Typography.titleMd)
                        .foregroundStyle(CarbonTheme.onSurface)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    Spacer(minLength: 4)
                    Text(tr("\(snap.steps.formattedGoal) 步/天", "\(snap.steps.formattedGoal) / day"))
                        .font(CarbonTheme.Typography.monoTitleMd)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .foregroundStyle(CarbonTheme.primary)
                }

                HStack(spacing: 10) {
                    ForEach([-1000, -500, 500, 1000], id: \.self) { delta in
                        Button {
                            CarbonHaptics.selection()
                            Task { await store.updateDailyStepGoal(snap.steps.dailyGoal + delta) }
                        } label: {
                            Text(delta > 0 ? "+\(delta)" : "\(delta)")
                                .font(CarbonTheme.Typography.monoSm)
                                .foregroundStyle(CarbonTheme.onSurface)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background(CarbonTheme.surfaceContainerHigh, in: Capsule())
                        }
                        .buttonStyle(CarbonPressableStyle())
                    }
                }
            }
            .carbonCard()

            // Earned Garmin Badges
            if !snap.earnedBadges.isEmpty {
                VStack(alignment: .leading, spacing: CarbonTheme.Spacing.md) {
                    HStack(spacing: 8) {
                        Image(systemName: "medal.star.fill")
                            .foregroundStyle(CarbonTheme.primary)
                        Text(tr("已解锁佳明徽章墙", "Garmin Badges"))
                            .font(CarbonTheme.Typography.titleMd)
                            .foregroundStyle(CarbonTheme.onSurface)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                            .layoutPriority(1)
                        Spacer(minLength: 4)
                        if let lvl = snap.userLevel {
                            Text(tr("\(lvl.shortBadgeText) · \(GarminFormatter.groupedInteger(lvl.totalPoints)) 分 · \(snap.earnedBadges.count) 枚", "\(lvl.shortBadgeText) · \(GarminFormatter.groupedInteger(lvl.totalPoints)) pts · \(snap.earnedBadges.count)"))
                                .font(Font(UIFont.monospacedSystemFont(ofSize: 11.5, weight: .semibold)))
                                .lineLimit(1)
                                .minimumScaleFactor(0.82)
                                .foregroundStyle(CarbonTheme.tertiary)
                        } else {
                            Text(tr("共 \(snap.earnedBadges.count) 枚", "\(snap.earnedBadges.count) badges"))
                                .font(CarbonTheme.Typography.bodySm)
                                .lineLimit(1)
                                .foregroundStyle(CarbonTheme.onSurfaceVariant)
                        }
                    }

                    LazyVGrid(columns: twoCols, spacing: 10) {
                        ForEach(snap.earnedBadges.prefix(12)) { badge in
                            HStack(spacing: 10) {
                                Image(systemName: badge.sfSymbol)
                                    .font(.system(size: 20))
                                    .foregroundStyle(CarbonTheme.primary)
                                    .frame(width: 34, height: 34)
                                    .background(CarbonTheme.primary.opacity(0.14), in: Circle())
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(tl(badge.name))
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(CarbonTheme.onSurface)
                                        .lineLimit(1)
                                    Text(tr("+\(badge.points) 点 · \(badge.earnedDateText)", "+\(badge.points) pts · \(badge.earnedDateText)"))
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundStyle(CarbonTheme.onSurfaceVariant)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(10)
                            .background(CarbonTheme.surfaceContainerHigh, in: RoundedRectangle(cornerRadius: 10))
                        }
                    }
                }
                .carbonCard()
            }
        }
    }
}

// MARK: - Modal 1: Structured Running Interval Workout Builder (`POST /workout-service/workout`)

private struct IntervalWorkoutBuilderSheet: View {
    let store: CarbonTrackStore
    @Environment(\.dismiss) private var dismiss

    @State private var draft = IntervalWorkoutDraft()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: CarbonTheme.Spacing.lg) {
                    HStack(spacing: 8) {
                        presetChip(tr("亚索 800×6", "Yasso 800×6")) {
                            draft = IntervalWorkoutDraft(name: tr("亚索 800m × 6 间歇", "Yasso 800m × 6"), warmupMinutes: 10, repeatCount: 6, intervalDistanceMeters: 800, targetPaceMinPerKm: 4.5, recoverySeconds: 120, cooldownMinutes: 10)
                        }
                        presetChip(tr("阈值 1600×4", "Tempo 1600×4")) {
                            draft = IntervalWorkoutDraft(name: tr("乳酸阈值 1.6km × 4", "Threshold 1.6km × 4"), warmupMinutes: 12, repeatCount: 4, intervalDistanceMeters: 1600, targetPaceMinPerKm: 4.85, recoverySeconds: 90, cooldownMinutes: 10)
                        }
                        presetChip(tr("爆发 400×10", "Speed 400×10")) {
                            draft = IntervalWorkoutDraft(name: tr("速度爆发 400m × 10", "Track Speed 400m × 10"), warmupMinutes: 15, repeatCount: 10, intervalDistanceMeters: 400, targetPaceMinPerKm: 4.15, recoverySeconds: 75, cooldownMinutes: 10)
                        }
                    }

                    TextField(tr("课表名称", "Workout Name"), text: $draft.name)
                        .foregroundStyle(CarbonTheme.onSurface)
                        .padding(12)
                        .background(CarbonTheme.surfaceContainerHigh, in: RoundedRectangle(cornerRadius: 10))

                    VStack(spacing: 14) {
                        stepperRow(tr("热身慢跑", "Warmup"), tr("\(draft.warmupMinutes) 分钟", "\(draft.warmupMinutes) min")) {
                            draft.warmupMinutes = max(5, draft.warmupMinutes + $0 * 5)
                        }
                        stepperRow(tr("间歇组数", "Repeats"), tr("\(draft.repeatCount) 组", "\(draft.repeatCount) reps")) {
                            draft.repeatCount = max(1, min(25, draft.repeatCount + $0))
                        }
                        stepperRow(tr("单组距离", "Interval Dist"), tr("\(draft.intervalDistanceMeters) 米", "\(draft.intervalDistanceMeters) m")) {
                            draft.intervalDistanceMeters = max(200, min(5000, draft.intervalDistanceMeters + $0 * 200))
                        }
                        stepperRow(tr("目标配速", "Target Pace"), draft.formattedTargetPace) {
                            draft.targetPaceMinPerKm = max(3.0, min(8.0, draft.targetPaceMinPerKm - Double($0) * 0.083333))
                        }
                        stepperRow(tr("组间慢跑恢复", "Recovery Jog"), tr("\(draft.recoverySeconds) 秒", "\(draft.recoverySeconds) sec")) {
                            draft.recoverySeconds = max(30, min(300, draft.recoverySeconds + $0 * 15))
                        }
                        stepperRow(tr("冷身放松跑", "Cooldown"), tr("\(draft.cooldownMinutes) 分钟", "\(draft.cooldownMinutes) min")) {
                            draft.cooldownMinutes = max(5, draft.cooldownMinutes + $0 * 5)
                        }
                    }
                    .carbonCard()

                    Button {
                        Task {
                            await store.createIntervalWorkout(draft)
                            dismiss()
                        }
                    } label: {
                        Text(tr("上传至\(store.activeGarminRegion.displayName) (同步至 \(store.snapshot.deviceModelCode))", "Upload to \(store.activeGarminRegion.displayName) (\(store.snapshot.deviceModelCode))"))
                            .font(CarbonTheme.Typography.labelLg)
                            .foregroundStyle(CarbonTheme.onPrimary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(CarbonTheme.primary, in: Capsule())
                    }
                    .buttonStyle(CarbonPressableStyle())
                }
                .padding(CarbonTheme.Spacing.pageMargin)
            }
            .background(CarbonTheme.surface.ignoresSafeArea())
            .navigationTitle(tr("新建间歇跑课表", "New Interval Workout"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(tr("关闭", "Close")) { dismiss() }
                        .foregroundStyle(CarbonTheme.primary)
                }
            }
        }
    }

    private func presetChip(_ title: String, action: @escaping () -> Void) -> some View {
        Button {
            CarbonHaptics.selection()
            action()
        } label: {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(CarbonTheme.secondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(CarbonTheme.surfaceContainerHigh, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func stepperRow(_ label: String, _ valueText: String, onStep: @escaping (Int) -> Void) -> some View {
        HStack {
            Text(label)
                .font(CarbonTheme.Typography.bodyMd)
                .foregroundStyle(CarbonTheme.onSurface)
            Spacer()
            Button {
                CarbonHaptics.selection()
                onStep(-1)
            } label: {
                Image(systemName: "minus.circle.fill")
                    .font(.system(size: 22))
                    .foregroundStyle(CarbonTheme.onSurfaceVariant)
            }
            .buttonStyle(.plain)

            Text(valueText)
                .font(CarbonTheme.Typography.monoSm)
                .foregroundStyle(CarbonTheme.primary)
                .frame(width: 98, alignment: .center)

            Button {
                CarbonHaptics.selection()
                onStep(1)
            } label: {
                Image(systemName: "plus.circle.fill")
                    .font(.system(size: 22))
                    .foregroundStyle(CarbonTheme.primary)
            }
            .buttonStyle(.plain)
        }
    }
}

// MARK: - Modal 3: Schedule Workout onto FR255 Calendar

private struct ScheduleWorkoutDateSheet: View {
    let store: CarbonTrackStore
    let workout: StructuredWorkoutItem
    @Environment(\.dismiss) private var dismiss

    @State private var targetDate = Date()

    var body: some View {
        NavigationStack {
            VStack(spacing: CarbonTheme.Spacing.lg) {
                Text(tl(workout.name))
                    .font(CarbonTheme.Typography.titleMd)
                    .foregroundStyle(CarbonTheme.onSurface)

                DatePicker(tr("排课日期", "Schedule Date"), selection: $targetDate, displayedComponents: .date)
                    .datePickerStyle(.compact)
                    .tint(CarbonTheme.primary)
                    .padding()
                    .background(CarbonTheme.surfaceContainerHigh, in: RoundedRectangle(cornerRadius: 12))

                Button {
                    Task {
                        await store.scheduleWorkout(workout, on: targetDate)
                        dismiss()
                    }
                } label: {
                    Text(tr("确认排入佳明日历", "Schedule to Garmin Calendar"))
                        .font(CarbonTheme.Typography.labelLg)
                        .foregroundStyle(CarbonTheme.onPrimary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(CarbonTheme.primary, in: Capsule())
                }
                .buttonStyle(CarbonPressableStyle())

                Spacer()
            }
            .padding(CarbonTheme.Spacing.pageMargin)
            .background(CarbonTheme.surface.ignoresSafeArea())
            .navigationTitle(tr("排入训练日历", "Schedule Workout"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(tr("取消", "Cancel")) { dismiss() }
                        .foregroundStyle(CarbonTheme.primary)
                }
            }
        }
    }
}

// MARK: - Motorsport-Styled Step Intensity Profile Bars

private struct WorkoutIntensityBarsView: View {
    let bars: [Double]
    let accent: Color
    var height: CGFloat = 24

    var body: some View {
        HStack(alignment: .bottom, spacing: 3) {
            ForEach(Array(bars.enumerated()), id: \.offset) { idx, ratio in
                let clamped = min(1.0, max(0.18, ratio))
                let barTint: Color = if clamped >= 0.85 {
                    CarbonTheme.primary
                } else if clamped >= 0.65 {
                    accent
                } else if idx == 0 || idx == bars.count - 1 {
                    CarbonTheme.secondary.opacity(0.75)
                } else {
                    accent.opacity(0.72)
                }
                RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                    .fill(barTint)
                    .frame(maxWidth: .infinity)
                    .frame(height: max(4, (height - 8) * CGFloat(clamped)))
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .frame(height: height, alignment: .bottom)
        .background(
            CarbonTheme.surfaceContainerLowest,
            in: RoundedRectangle(cornerRadius: 7, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(CarbonTheme.outlineVariant.opacity(0.7), lineWidth: 0.8)
        }
    }
}
