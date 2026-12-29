import Foundation

// MARK: - Navigation Routes & Home Metric Kinds

nonisolated enum HomeMetricKind: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case heartRate
    case calories
    case stress
    case weight
    case steps
    case bodyBattery
    case sleep
    case fitnessAge
    case trainingLoad
    case spo2
    case hydration

    var id: String { rawValue }

    var title: String {
        switch self {
        case .heartRate: tr("心率", "Heart Rate")
        case .calories: tr("热量消耗", "Calories")
        case .stress: tr("压力", "Stress")
        case .weight: tr("体重", "Weight")
        case .steps: tr("步数", "Steps")
        case .bodyBattery: tr("身体电量", "Body Battery")
        case .sleep: tr("睡眠分数", "Sleep Score")
        case .fitnessAge: tr("身体年龄", "Fitness Age")
        case .trainingLoad: tr("训练负荷", "Training Load")
        case .spo2: tr("血氧与呼吸", "SpO2 & Resp.")
        case .hydration: tr("饮水补充", "Hydration")
        }
    }

    var unit: String {
        switch self {
        case .heartRate: "bpm"
        case .calories: "kcal"
        case .stress: tr("分", "pts")
        case .weight: "kg"
        case .steps: tr("步", "steps")
        case .bodyBattery: "/100"
        case .sleep: tr("分", "pts")
        case .fitnessAge: tr("岁", "yrs")
        case .trainingLoad: tr("负荷", "load")
        case .spo2: "%"
        case .hydration: "ml"
        }
    }

    var sfSymbol: String {
        switch self {
        case .heartRate: "heart.fill"
        case .calories: "flame.fill"
        case .stress: "brain.head.profile"
        case .weight: "scalemass.fill"
        case .steps: "shoeprints.fill"
        case .bodyBattery: "bolt.fill"
        case .sleep: "moon.zzz.fill"
        case .fitnessAge: "figure.cooldown"
        case .trainingLoad: "gauge.with.dots.needle.67percent"
        case .spo2: "lungs.fill"
        case .hydration: "drop.fill"
        }
    }
}

nonisolated enum MetricTimeRange: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case today = "1D"
    case sevenDays = "7D"
    case oneMonth = "1M"
    case threeMonths = "3M"
    case sixMonths = "6M"
    case oneYear = "1Y"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .today: tr("今日", "Today")
        case .sevenDays: tr("7天", "7D")
        case .oneMonth: tr("1个月", "1M")
        case .threeMonths: tr("3个月", "3M")
        case .sixMonths: tr("6个月", "6M")
        case .oneYear: tr("1年", "1Y")
        }
    }

    var dayCount: Int {
        switch self {
        case .today: 1
        case .sevenDays: 7
        case .oneMonth: 30
        case .threeMonths: 90
        case .sixMonths: 180
        case .oneYear: 365
        }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        if let exact = MetricTimeRange(rawValue: raw) {
            self = exact
        } else if raw == "3D" {
            self = .sevenDays
        } else {
            self = .today
        }
    }
}

nonisolated struct MetricDateWindow: Equatable, Hashable, Sendable {
    let startDate: Date
    let endDate: Date
    let dayCount: Int
    let includesToday: Bool
    let selectedYear: Int?
    let displayTitle: String

    /// Resolves a `(MetricTimeRange, selectedYear)` pair into exact calendar boundaries.
    /// When `range == .oneYear` and `selectedYear` is specified:
    /// - Past year -> `YYYY-01-01` ... `YYYY-12-31` (`includesToday = false`, immutable history)
    /// - Current year -> `YYYY-01-01` ... `referenceDate` (`includesToday = true`)
    nonisolated static func resolve(
        range: MetricTimeRange,
        year: Int?,
        referenceDate: Date = Date(),
        calendar: Calendar = Calendar(identifier: .gregorian)
    ) -> MetricDateWindow {
        let todayStart = calendar.startOfDay(for: referenceDate)
        let currentYear = calendar.component(.year, from: todayStart)

        if range == .oneYear, let targetYear = year {
            let clampedYear = min(currentYear, max(2015, targetYear))
            var startComps = DateComponents()
            startComps.year = clampedYear
            startComps.month = 1
            startComps.day = 1
            let start = calendar.date(from: startComps) ?? todayStart

            if clampedYear < currentYear {
                var endComps = DateComponents()
                endComps.year = clampedYear
                endComps.month = 12
                endComps.day = 31
                let end = calendar.date(from: endComps) ?? todayStart
                let span = max(1, (calendar.dateComponents([.day], from: start, to: end).day ?? 364) + 1)
                return MetricDateWindow(
                    startDate: start,
                    endDate: end,
                    dayCount: span,
                    includesToday: false,
                    selectedYear: clampedYear,
                    displayTitle: tr("\(clampedYear)年", "\(clampedYear)")
                )
            } else {
                let span = max(1, (calendar.dateComponents([.day], from: start, to: todayStart).day ?? 0) + 1)
                return MetricDateWindow(
                    startDate: start,
                    endDate: todayStart,
                    dayCount: span,
                    includesToday: true,
                    selectedYear: clampedYear,
                    displayTitle: tr("\(clampedYear)年", "\(clampedYear)")
                )
            }
        }

        let start = calendar.date(byAdding: .day, value: -(range.dayCount - 1), to: todayStart) ?? todayStart
        return MetricDateWindow(
            startDate: start,
            endDate: todayStart,
            dayCount: range.dayCount,
            includesToday: true,
            selectedYear: nil,
            displayTitle: range == .oneYear ? tr("近1年", "Past Year") : range.title
        )
    }

    nonisolated static func availableYears(referenceDate: Date = Date(), count: Int = 6) -> [Int] {
        let current = Calendar(identifier: .gregorian).component(.year, from: referenceDate)
        return (0..<max(1, count)).map { current - $0 }
    }
}

nonisolated struct MetricTrendPoint: Codable, Equatable, Identifiable, Sendable {
    var id: String          // YYYY-MM-DD (or HH:mm for intraday today view)
    var dateLabel: String   // MM/dd or yy/MM/dd or HH:mm
    var primaryValue: Double
    var secondaryValue: Double? = nil
    var goalValue: Double? = nil
    var summaryText: String
}

nonisolated struct MetricTrendDataset: Codable, Equatable, Sendable {
    var metric: HomeMetricKind
    var range: MetricTimeRange
    var points: [MetricTrendPoint]
    var primaryLegend: String
    var secondaryLegend: String?
    var averageLabel: String
    var averageValue: String
    var highLabel: String
    var highValue: String
    var lowLabel: String
    var lowValue: String
    var extraLabel: String
    var extraValue: String
    var selectedYear: Int? = nil
    var fetchedAt: Date? = nil
    var isHistoricalYear: Bool? = nil
}

/// Compact Codable daily summary subset persisted locally & synced via iCloud Drive so multi-metric
/// historical queries (`心率 / 热量 / 步数 / 压力 / 身体电量`) reuse prior days without hitting Garmin APIs again.
nonisolated struct CachedDailySummary: Codable, Equatable, Sendable {
    var calendarDate: String
    var restingHeartRate: Int?
    var lastSevenDaysAvgRestingHeartRate: Int?
    var minHeartRate: Int?
    var maxHeartRate: Int?
    var activeKilocalories: Int?
    var bmrKilocalories: Int?
    var totalKilocalories: Int?
    var totalSteps: Int?
    var dailyStepGoal: Int?
    var averageStressLevel: Int?
    var maxStressLevel: Int?
    var bodyBatteryHighestValue: Int?
    var bodyBatteryMostRecentValue: Int?
    var bodyBatteryLowestValue: Int?

    nonisolated init?(calendarDate: String, rawDict: [String: Any]) {
        self.calendarDate = calendarDate
        self.restingHeartRate = GarminJSON.int(rawDict["restingHeartRate"])
        self.lastSevenDaysAvgRestingHeartRate = GarminJSON.int(rawDict["lastSevenDaysAvgRestingHeartRate"])
        self.minHeartRate = GarminJSON.int(rawDict["minHeartRate"])
        self.maxHeartRate = GarminJSON.int(rawDict["maxHeartRate"])
        self.activeKilocalories = GarminJSON.int(rawDict["activeKilocalories"])
        self.bmrKilocalories = GarminJSON.int(rawDict["bmrKilocalories"])
        self.totalKilocalories = GarminJSON.int(rawDict["totalKilocalories"])
        self.totalSteps = GarminJSON.int(rawDict["totalSteps"])
        self.dailyStepGoal = GarminJSON.int(rawDict["dailyStepGoal"])
        self.averageStressLevel = GarminJSON.int(rawDict["averageStressLevel"])
        self.maxStressLevel = GarminJSON.int(rawDict["maxStressLevel"])
        self.bodyBatteryHighestValue = GarminJSON.int(rawDict["bodyBatteryHighestValue"])
        self.bodyBatteryMostRecentValue = GarminJSON.int(rawDict["bodyBatteryMostRecentValue"])
        self.bodyBatteryLowestValue = GarminJSON.int(rawDict["bodyBatteryLowestValue"])

        let hasAny = restingHeartRate != nil || maxHeartRate != nil || totalKilocalories != nil
            || totalSteps != nil || averageStressLevel != nil || bodyBatteryHighestValue != nil
            || bodyBatteryMostRecentValue != nil
        if !hasAny { return nil }
    }

    nonisolated func toRawDictionary() -> [String: Any] {
        var dict: [String: Any] = ["calendarDate": calendarDate]
        if let v = restingHeartRate { dict["restingHeartRate"] = v }
        if let v = lastSevenDaysAvgRestingHeartRate { dict["lastSevenDaysAvgRestingHeartRate"] = v }
        if let v = minHeartRate { dict["minHeartRate"] = v }
        if let v = maxHeartRate { dict["maxHeartRate"] = v }
        if let v = activeKilocalories { dict["activeKilocalories"] = v }
        if let v = bmrKilocalories { dict["bmrKilocalories"] = v }
        if let v = totalKilocalories { dict["totalKilocalories"] = v }
        if let v = totalSteps { dict["totalSteps"] = v }
        if let v = dailyStepGoal { dict["dailyStepGoal"] = v }
        if let v = averageStressLevel { dict["averageStressLevel"] = v }
        if let v = maxStressLevel { dict["maxStressLevel"] = v }
        if let v = bodyBatteryHighestValue { dict["bodyBatteryHighestValue"] = v }
        if let v = bodyBatteryMostRecentValue { dict["bodyBatteryMostRecentValue"] = v }
        if let v = bodyBatteryLowestValue { dict["bodyBatteryLowestValue"] = v }
        return dict
    }
}

enum TelemetryRoute: Hashable, Sendable {
    case dailyTelemetry
    case metricHistory(HomeMetricKind)
    case runDetail(activityID: String)
    case strengthDetail(activityID: String)
}

// MARK: - Top-Level Snapshot (Cached to Disk & Hydrated by Garmin.cn API)

struct TelemetrySnapshot: Codable, Equatable, Sendable {
    var isDemoData: Bool
    var lastUpdated: Date
    var userInitial: String
    var userFullName: String
    var userAvatarURL: String? = nil
    var userAvatarData: Data? = nil
    var userLevel: GarminUserLevelTelemetry? = nil
    var deviceShortLabel: String
    var deviceModelCode: String
    var dateHeaderText: String
    var shortDateText: String
    var watchLastSyncTimeText: String? = nil

    var bodyBattery: BodyBatteryTelemetry
    var trainingStatus: TrainingLoadTelemetry
    var heartRate: DailyHeartRateTelemetry
    var calories: DailyCaloriesTelemetry
    var stress: DailyStressTelemetry
    var sleep: SleepTelemetry
    var hrv: NightHRVTelemetry
    var steps: DailyStepsTelemetry
    var bodyComposition: BodyCompositionTelemetry
    var fitnessAgeDetail: FitnessAgeTelemetry
    var performance: PerformancePredictionTelemetry
    var weeklyOverview: WeeklyTrainingOverview
    var moveIQSummaryText: String?

    // Full Connect Parity Extensions
    var readiness: TrainingReadinessTelemetry = ReadinessCalculator.compute(
        sleepScore: 86,
        recentSleepScores: [82, 84, 86],
        bodyBatteryScore: 76,
        hrvLastNightMs: 40,
        hrvBaselineLow: 36,
        hrvBaselineHigh: 51,
        hrvStatusLabel: "平衡",
        acwr: 0.90,
        sevenDayLoad: 331,
        averageStress: 19
    )
    var spo2Respiration: SpO2RespirationTelemetry = SpO2RespirationTelemetry(
        averageSpO2: 97,
        lowestSpO2: 93,
        sleepSpO2: 96,
        wakingRespiration: 15.0,
        sleepRespiration: 14.2,
        lowestRespiration: 12.0,
        highestRespiration: 19.0,
        spo2Series: [96, 97, 96, 95, 97, 98, 97],
        respirationSeries: [14.0, 13.8, 14.5, 15.2, 16.0, 15.1, 14.8]
    )
    var hydration: HydrationTelemetry = HydrationTelemetry(intakeML: 1250, goalML: 2500, sweatLossML: 280)
    var gearItems: [GarminGearItem] = []
    var personalRecords: [PersonalRecordItem] = []
    var earnedBadges: [EarnedBadgeItem] = []
    var structuredWorkouts: [StructuredWorkoutItem] = []
    var hrvBaselineTrend: [DailyHRVBaselinePoint] = []
    var weeklyVolumes: [WeeklyVolumeBucket] = []

    var activities: [ActivitySummaryItem]
    var runDetailsByID: [String: RunningActivityDetail]
    var strengthDetailsByID: [String: StrengthActivityDetail]

    var primaryFeaturedActivity: ActivitySummaryItem? {
        activities.first(where: { $0.detailKind != .none }) ?? activities.first
    }
}

// MARK: - All 9 Key Home Metric Submodels

struct BodyBatteryTelemetry: Codable, Equatable, Sendable {
    var currentScore: Int
    var highestScore: Int = 85
    var lowestScore: Int = 25
    var statusLabel: String
    var sleepCharge: Int
    var activityDrain: Int
    var latestSampleTimeText: String? = nil
    var factorEvents: [BodyBatteryFactorEvent] = []

    var chargeDrainSummary: String {
        tr("+\(sleepCharge) 充能 · -\(abs(activityDrain)) 耗能", "+\(sleepCharge) charged · -\(abs(activityDrain)) drained")
    }
}

struct TrainingLoadTelemetry: Codable, Equatable, Sendable {
    var shortStatusWord: String = "最佳"
    var statusLabel: String
    var acwr: Double
    var sevenDayLoad: Int
    var chronicLoad: Int = 366
    var fitnessAge: Int?
    var lowAerobicPct: Int
    var highAerobicPct: Int
    var anaerobicPct: Int

    var acwrText: String {
        String(format: "%.1f", acwr)
    }

    var acwrPreciseText: String {
        String(format: "%.2f", acwr)
    }

    var acuteChronicRatioText: String {
        chronicLoad > 0 ? "\(sevenDayLoad)/\(chronicLoad)" : "\(sevenDayLoad)"
    }

    var balanceSummaryText: String {
        tr(
            "低有氧 \(lowAerobicPct)% · 高有氧 \(highAerobicPct)% · 无氧 \(anaerobicPct)%",
            "Low Aer. \(lowAerobicPct)% · High Aer. \(highAerobicPct)% · Anaer. \(anaerobicPct)%"
        )
    }
}

struct DailyHeartRateTelemetry: Codable, Equatable, Sendable {
    enum FreshnessState: Equatable, Sendable {
        case liveRecent
        case offWrist
        case awaitingWatchUpload
    }

    var currentBPM: Int
    var restingBPM: Int
    var sevenDayRestingAvgBPM: Int
    var peakBPM: Int
    var minBPM: Int = 48
    var sampleCount: Int
    var series: [Double]
    var lastFourHoursSeries: [Double] = []
    var xAxisLabels: [String] = ["00:00", "06:00", "12:00", "18:00", "24:00"]
    var latestSampleTimeText: String? = nil
    var latestSampleEpochMs: Double? = nil
    var isOffWristAtLatestSync: Bool? = nil

    func freshnessState(at now: Date = Date(), isDemo: Bool = false) -> FreshnessState {
        if isDemo { return .liveRecent }
        if isOffWristAtLatestSync == true { return .offWrist }
        guard let sampleMs = latestSampleEpochMs, sampleMs > 100_000_000 else {
            return .liveRecent
        }
        let ageSeconds = now.timeIntervalSince1970 - (sampleMs / 1000.0)
        if ageSeconds > 20 * 60 {
            return .awaitingWatchUpload
        }
        return .liveRecent
    }
}

struct DailyCaloriesTelemetry: Codable, Equatable, Sendable {
    var totalKcal: Int
    var activeKcal: Int
    var bmrKcal: Int

    var formattedTotal: String {
        GarminFormatter.groupedInteger(totalKcal)
    }

    var activeFraction: Double {
        let denom = max(1, totalKcal)
        return min(1.0, max(0.03, Double(activeKcal) / Double(denom)))
    }
}

struct DailyStressTelemetry: Codable, Equatable, Sendable {
    var averageScore: Int
    var maxScore: Int = 68
    var restDurationText: String
    var lowDurationText: String
    var mediumDurationText: String
    var highDurationText: String
    var restFraction: Double
    var lowFraction: Double
    var mediumHighFraction: Double
    var stressSeries: [Double]
    var bodyBatterySeries: [Double]
    var xAxisLabels: [String] = ["00:00", "06:00", "12:00", "18:00", "24:00"]

    var fourTierSummaryText: String {
        tr(
            "休息 \(restDurationText) · 低 \(lowDurationText) · 中 \(mediumDurationText) · 高 \(highDurationText)",
            "Rest \(restDurationText) · Low \(lowDurationText) · Med \(mediumDurationText) · High \(highDurationText)"
        )
    }
}

enum SleepStageKind: String, Codable, Equatable, Sendable {
    case deep
    case light
    case rem
    case awake

    var hypnogramHeightRatio: Double {
        switch self {
        case .awake: 1.00
        case .rem: 0.74
        case .light: 0.50
        case .deep: 0.28
        }
    }
}

struct SleepStageBlock: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var kind: SleepStageKind
    var weight: Double
}

struct SleepTelemetry: Codable, Equatable, Sendable {
    var score: Int
    var totalDurationText: String
    var chineseDurationText: String = "7时 42分"
    var deepDurationText: String
    var lightDurationText: String = "4h20m"
    var remDurationText: String
    var bedtimeText: String = "00:34"
    var wakeTimeText: String = "08:22"
    var restlessMoments: Int
    var stages: [SleepStageBlock]
    var coach: SleepCoachTelemetry = SleepCoachTelemetry(
        recommendedMinutes: 470,
        baselineMinutes: 460,
        adjustmentSummary: "近期负荷平衡 · HRV 稳定",
        sleepDebtMinutes: 0,
        naps: []
    )

    var localizedDurationText: String {
        tr(chineseDurationText, totalDurationText)
    }
}

struct NightHRVTelemetry: Codable, Equatable, Sendable {
    var lastNightAvgMs: Int
    var weeklyAvgMs: Int = 0
    var baselineLowMs: Int? = nil
    var baselineHighMs: Int? = nil
    var statusLabel: String
    var baselineText: String
    var series: [Double]
    var xAxisLabels: [String] = ["00:30", "02:30", "04:30", "06:30", "08:20"]
}

enum StepIntensityTier: String, Codable, Equatable, Sendable {
    case vigorous
    case active
    case light
}

struct StepBarBucket: Codable, Equatable, Identifiable, Sendable {
    var id: Int
    var steps: Int
    var tier: StepIntensityTier
}

nonisolated struct StepGoalDayItem: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var shortWeekday: String
    var steps: Int
    var goal: Int
    var isToday: Bool

    var isGoalMet: Bool {
        goal > 0 && steps >= goal
    }
}

struct DailyStepsTelemetry: Codable, Equatable, Sendable {
    var totalSteps: Int
    var dailyGoal: Int = 8000
    var distanceKm: Double = 6.2
    var floorsClimbed: Int
    var intensityMinutes: Int
    var activeSegments: Int
    var bars: [StepBarBucket]
    var recentWeekDays: [StepGoalDayItem] = []

    var formattedSteps: String {
        GarminFormatter.groupedInteger(totalSteps)
    }

    var formattedGoal: String {
        GarminFormatter.groupedInteger(dailyGoal)
    }

    var goalProgress: Double {
        guard dailyGoal > 0 else { return 0 }
        return min(1.0, max(0.0, Double(totalSteps) / Double(dailyGoal)))
    }
}

struct BodyCompositionTelemetry: Codable, Equatable, Sendable {
    var weightKg: Double?
    var goalWeightKg: Double? = nil
    var deltaKg: Double = 0.0
    var bmi: Double?
    var bodyFatPct: Double? = nil
    var updatedDateText: String = "更新于 今日"
    var noteText: String
    var respirationBrpm: Int

    var weightValueText: String {
        if let weightKg {
            return String(format: "%.1f kg", weightKg)
        }
        return "-- kg"
    }

    var goalText: String {
        if let goalWeightKg, goalWeightKg > 0 {
            return tr(String(format: "目标: %.1f kg", goalWeightKg), String(format: "Goal: %.1f kg", goalWeightKg))
        }
        return tr("目标: --", "Goal: --")
    }

    var deltaText: String {
        let sign = deltaKg > 0.04 ? "+" : ""
        return String(format: "%@%.1f kg", sign, deltaKg)
    }

    var bmiValueText: String {
        if let bmi, bmi > 0 {
            return String(format: "%.1f", bmi)
        }
        return "--"
    }

    var headlineText: String {
        if let weightKg, let bmi, bmi > 0 {
            return String(format: "%.1f kg · BMI %.1f", weightKg, bmi)
        } else if let weightKg {
            return String(format: "%.1f kg", weightKg)
        } else {
            return tr("未同步近期体重记录", "No recent weight logged")
        }
    }
}

struct FitnessAgeTelemetry: Codable, Equatable, Sendable {
    var fitnessAge: Double
    var chronologicalAge: Int
    var achievableAge: Double
    var rhr: Int? = nil
    var bmi: Double? = nil
    var vigorousMinutesAvg: Double? = nil
    var updatedDateText: String = "更新于 今日"

    var fitnessAgeText: String {
        formatOneDecimalIfNeeded(fitnessAge)
    }

    var achievableAgeText: String {
        formatOneDecimalIfNeeded(achievableAge)
    }

    private func formatOneDecimalIfNeeded(_ val: Double) -> String {
        guard val > 0 else { return "--" }
        return String(format: "%.1f", val)
    }
}

struct PerformancePredictionTelemetry: Codable, Equatable, Sendable {
    var vo2MaxValue: Double? = nil
    var vo2MaxSubtitle: String
    var ltPaceText: String
    var ltHeartRateText: String
    var fiveKPredictionText: String
    var fiveKPaceText: String = "--'--\"/km"
    var tenKPredictionText: String = "--:--"
    var tenKPaceText: String = "--'--\"/km"
    var halfMarathonPredictionText: String
    var halfMarathonPaceText: String = "--'--\"/km"
    var marathonPredictionText: String = "--:--:--"
    var marathonPaceText: String = "--'--\"/km"
}

struct WeeklyTrainingOverview: Codable, Equatable, Sendable {
    var acwr: Double
    var workoutCount: Int
    var totalDurationText: String
    var sevenDayLoad: Int
}

// MARK: - Activities & Details

enum ActivityCategoryFilter: String, CaseIterable, Codable, Equatable, Identifiable, Sendable {
    case all
    case run
    case strength
    case other

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: tr("全部", "All")
        case .run: tr("跑步", "Running")
        case .strength: tr("力量", "Strength")
        case .other: tr("其他", "Other")
        }
    }
}

enum ActivityDetailKind: String, Codable, Equatable, Sendable {
    case run
    case strength
    case none
}

struct ActivityMetricPair: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var label: String
    var value: String
    var accentRole: MetricAccentRole
}

enum MetricAccentRole: String, Codable, Equatable, Sendable {
    case neutral
    case primary
    case secondary
    case tertiary
    case hr
}

struct ActivitySummaryItem: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var title: String
    var subtitle: String
    var dateGroupTitle: String
    var weekdayText: String
    var startDateISO: String = ""
    var sportTypeKey: String = "running"
    var distanceMeters: Double = 0
    var durationSeconds: Int = 0
    var trainingLoadValue: Int = 0
    var category: ActivityCategoryFilter
    var detailKind: ActivityDetailKind
    var sfSymbolName: String
    var iconAccent: MetricAccentRole
    var hasPrimaryLeftAccent: Bool
    var trailingNote: String?
    var trailingPrimaryValue: String?
    var trailingSecondaryValue: String?
    var metrics: [ActivityMetricPair]
    var aerobicTEText: String?
    var hrPreviewSeries: [Double]
    var powerPreviewSeries: [Double]
}

struct HeartRateZoneBucket: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var zoneLabel: String
    var seconds: Int
    var fraction: Double
    var accentRole: MetricAccentRole

    var formattedDuration: String {
        GarminFormatter.mmss(seconds: seconds)
    }
}

struct LapSplitItem: Codable, Equatable, Identifiable, Sendable {
    var id: Int
    var lapIndex: Int
    var paceText: String
    var avgHR: Int
    var avgPowerText: String
    var isFastest: Bool
}

struct RunningActivityDetail: Codable, Equatable, Sendable {
    var activityID: String
    var title: String
    var subtitle: String
    var sportTypeKey: String = "running"
    var badgeText: String
    var primaryMetricLabel: String = "总距离"
    var distanceText: String
    var movingDurationText: String
    var thirdMetricLabel: String = "平均配速"
    var avgPaceText: String
    var primaryBenefitText: String = "有氧基础"
    var aerobicTEScore: Double = 3.2
    var anaerobicTEScore: Double = 0.8
    var caloriesText: String = "-- kcal"
    var elevationGainText: String = "0 m"
    var maxHRText: String = "-- bpm"
    var chartSummaryText: String
    var hrRangeLegend: String
    var powerRangeLegend: String
    var hrSeries: [Double]
    var powerSeries: [Double]
    var paceSpeedSeries: [Double] = []
    var elevationSeries: [Double] = []
    var cadenceSeries: [Double] = []
    var gctSeries: [Double] = []
    var xAxisLabels: [String] = ["00:00", "15:00", "30:00", "45:00", "60:00"]
    var routePoints: [ActivityRoutePoint] = []
    var kmMarkers: [ActivityKilometerMarker] = []
    var weather: ActivityWeatherInfo? = nil
    var hrZones: [HeartRateZoneBucket]
    var linkedGearUUID: String? = nil
    var gearSummaryText: String
    var cadenceStrideText: String
    var groundContactOscillationText: String
    var totalLapsText: String
    var splits: [LapSplitItem]
}

struct StrengthExerciseSetItem: Codable, Equatable, Identifiable, Sendable {
    var id: Int
    var rawArrayIndex: Int = 0
    var setNumberText: String
    var rawCategory: String = "BENCH_PRESS"
    var exerciseName: String
    var confidenceText: String?
    var weightKg: Double = 0
    var repsCount: Int = 0
    var workSeconds: Int = 0
    var restSeconds: Int = 0
    var detailLineText: String
    var repsText: String
    var isHighlighted: Bool
}

struct StrengthActivityDetail: Codable, Equatable, Sendable {
    var activityID: String
    var title: String
    var subtitle: String
    var durationBadgeText: String
    var activeSetsText: String
    var totalRepsText: String
    var totalVolumeText: String = "0 kg"
    var avgHRText: String
    var teAndCaloriesText: String
    var primaryBenefitText: String = "肌力与无氧维持"
    var weightStatusNote: String
    var workDurationText: String
    var muscleActivations: [MuscleActivationItem] = []
    var sets: [StrengthExerciseSetItem]
    var hrZones: [HeartRateZoneBucket]
    var rawSetsJSONData: Data? = nil
}

// MARK: - Pure Formatting & Exercise Translation Helpers

nonisolated enum GarminFormatter {
    static func groupedInteger(_ value: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.locale = Locale(identifier: "en_US")
        return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }

    static func distanceKm(_ meters: Double) -> String {
        String(format: "%.2f km", max(0, meters) / 1000.0)
    }

    static func mmss(seconds: Int) -> String {
        let total = max(0, seconds)
        let mins = total / 60
        let secs = total % 60
        return String(format: "%02d:%02d", mins, secs)
    }

    static func compactHoursMinutes(seconds: Int) -> String {
        let totalMinutes = max(0, seconds) / 60
        let hours = totalMinutes / 60
        let mins = totalMinutes % 60
        if hours > 0 {
            return "\(hours)h\(String(format: "%02d", mins))m"
        }
        return "\(mins)m"
    }

    static func chineseHoursMinutes(seconds: Int) -> String {
        let totalMinutes = max(0, seconds) / 60
        let hours = totalMinutes / 60
        let mins = totalMinutes % 60
        if hours > 0 {
            return "\(hours)时 \(mins)分"
        }
        return "\(mins)分"
    }

    static func pacePerKm(metersPerSecond: Double) -> String {
        guard metersPerSecond > 0.1 else { return "--'--\"/km" }
        let secPerKm = Int((1000.0 / metersPerSecond).rounded())
        let mins = secPerKm / 60
        let secs = secPerKm % 60
        return String(format: "%d'%02d\"/km", mins, secs)
    }

    static func shortPace(metersPerSecond: Double) -> String {
        guard metersPerSecond > 0.1 else { return "--'--\"" }
        let secPerKm = Int((1000.0 / metersPerSecond).rounded())
        let mins = secPerKm / 60
        let secs = secPerKm % 60
        return String(format: "%d'%02d\"", mins, secs)
    }

    static func raceClock(seconds: Int) -> String {
        let total = max(0, seconds)
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%02d:%02d", m, s)
    }

    static func bodyBatteryStatus(score: Int) -> String {
        switch score {
        case 70...: "充沛"
        case 45..<70: "适中"
        case 25..<45: "偏低"
        default: "待恢复"
        }
    }

    static func hrvStatusChinese(_ rawStatus: String?) -> String {
        switch (rawStatus ?? "").uppercased() {
        case "BALANCED": "平衡"
        case "UNBALANCED": "不平衡"
        case "LOW": "偏低"
        case "POOR": "欠佳"
        default: "平衡"
        }
    }

    static func trainingStatusShortWord(_ phrase: String?) -> String {
        let key = (phrase ?? "").uppercased()
        if key.contains("PRODUCTIVE") { return "高效" }
        if key.contains("PEAKING") { return "巅峰" }
        if key.contains("MAINTAINING") { return "最佳" }
        if key.contains("RECOVERY") { return "恢复" }
        if key.contains("UNPRODUCTIVE") { return "低效" }
        if key.contains("OVERREACHING") || key.contains("STRAINED") { return "过高" }
        if key.contains("DETRAINING") { return "减训" }
        return "最佳"
    }

    static func trainingStatusChinese(_ phrase: String?) -> String {
        let key = (phrase ?? "").uppercased()
        if key.contains("PRODUCTIVE") { return "高效训练 · 稳步提升" }
        if key.contains("PEAKING") { return "巅峰状态 · 适合比赛" }
        if key.contains("MAINTAINING") { return "维持 · 最佳通道" }
        if key.contains("RECOVERY") { return "恢复 · 负荷回落" }
        if key.contains("UNPRODUCTIVE") { return "低效 · 注意恢复" }
        if key.contains("OVERREACHING") || key.contains("STRAINED") { return "过度负荷 · 建议减量" }
        if key.contains("DETRAINING") { return "减训 · 负荷偏低" }
        return "维持 · 最佳通道"
    }

    private static let dswBaseRunTitles: Set<String> = [
        "基础训练", "基础", "基础跑", "base", "base run",
    ]

    private static let dswSpecificRunTitles: Set<String> = [
        "恢复训练", "恢复", "恢复跑", "节奏训练", "节奏", "节奏跑",
        "乳酸阈值", "阈值训练", "阈值", "最大摄氧量", "无氧训练", "无氧",
        "冲刺训练", "冲刺", "间歇训练", "间歇", "重复速度", "基准跑", "计时赛", "长距离慢跑",
        "recovery", "recovery run", "tempo", "tempo run", "threshold", "lactate threshold",
        "vo2 max", "anaerobic", "sprint", "intervals", "speed repeats", "benchmark run", "time trial", "long run",
    ]

    static func isGarminSuggestedRunTitle(_ title: String) -> Bool {
        let lower = title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return dswBaseRunTitles.contains(lower) || dswSpecificRunTitles.contains(lower)
    }

    /// Resolves ambiguous Garmin Daily Suggested Workout titles (such as `"基础训练"` / `"Base"` when running on a
    /// treadmill) back into an explicit sport-aware title (`"跑步机"`, `"跑步机 · 节奏训练"`, `"户外跑步"`, etc.).
    static func normalizedActivityTitle(_ rawTitle: String, sportTypeKey: String) -> String {
        let trimmed = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let lowerTitle = trimmed.lowercased()
        let sport = sportTypeKey.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let isGenericPlaceholder = trimmed.isEmpty || trimmed == "佳明运动" || trimmed == "运动详情"

        // 1. Treadmill / Indoor Running (`treadmill_running`, `indoor_running`, `virtual_run`)
        if sport.contains("treadmill") || sport == "indoor_running" || sport == "virtual_run" {
            if isGenericPlaceholder
                || trimmed == "跑步"
                || lowerTitle == "running"
                || trimmed == "跑步机"
                || lowerTitle == "treadmill"
                || lowerTitle == "treadmill run"
                || lowerTitle == "treadmill running"
                || dswBaseRunTitles.contains(lowerTitle)
            {
                return "跑步机"
            }
            let alreadyMentionsIndoor = trimmed.contains("跑步机")
                || trimmed.contains("室内")
                || lowerTitle.contains("treadmill")
                || lowerTitle.contains("indoor")
            if !alreadyMentionsIndoor && dswSpecificRunTitles.contains(lowerTitle) {
                return "跑步机 · \(trimmed)"
            }
            return trimmed
        }

        // 2. Track / Trail / Outdoor Running
        if sport.contains("track") {
            if isGenericPlaceholder || dswBaseRunTitles.contains(lowerTitle) {
                return "场地跑步"
            }
            if !trimmed.contains("场地") && !lowerTitle.contains("track") && dswSpecificRunTitles.contains(lowerTitle) {
                return "场地跑步 · \(trimmed)"
            }
            return trimmed
        }
        if sport.contains("trail") {
            if isGenericPlaceholder || dswBaseRunTitles.contains(lowerTitle) {
                return "越野跑"
            }
            if !trimmed.contains("越野") && !lowerTitle.contains("trail") && dswSpecificRunTitles.contains(lowerTitle) {
                return "越野跑 · \(trimmed)"
            }
            return trimmed
        }
        if sport.contains("run") {
            if isGenericPlaceholder || dswBaseRunTitles.contains(lowerTitle) {
                return "户外跑步"
            }
            if !trimmed.contains("跑") && !lowerTitle.contains("run") && dswSpecificRunTitles.contains(lowerTitle) {
                return "户外跑步 · \(trimmed)"
            }
            return trimmed
        }

        // 3. Fallbacks for empty / generic titles on other sports
        if isGenericPlaceholder {
            if sport.contains("strength") { return "力量训练" }
            if sport.contains("stair") || sport.contains("floor") { return "爬楼机" }
            if sport.contains("tennis") { return "网球" }
            if sport.contains("hik") { return "徒步" }
            if sport.contains("cycl") || sport.contains("bik") { return "骑行" }
            if sport.contains("swim") { return "泳池游泳" }
        }
        return trimmed.isEmpty ? "佳明运动" : trimmed
    }

    static func chineseExerciseName(category: String?, exerciseName: String?) -> String {
        let token = ((exerciseName ?? category) ?? "").uppercased()
        let dictionary: [(String, String)] = [
            ("BENCH_PRESS", "杠铃卧推"),
            ("INCLINE_BENCH_PRESS", "上斜卧推"),
            ("DUMBBELL_BENCH_PRESS", "哑铃卧推"),
            ("PUSH_UP", "俯卧撑"),
            ("PULL_UP", "引体向上"),
            ("CHIN_UP", "反手引体向上"),
            ("LAT_PULLDOWN", "高位下拉"),
            ("SHOULDER_PRESS", "哑铃肩推"),
            ("OVERHEAD_PRESS", "站姿推举"),
            ("LATERAL_RAISE", "侧平举"),
            ("SEATED_CABLE_ROW", "坐姿划船"),
            ("ROW", "坐姿划船"),
            ("BENT_OVER_ROW", "俯身划船"),
            ("DEADLIFT", "硬拉"),
            ("ROMANIAN_DEADLIFT", "罗马尼亚硬拉"),
            ("SQUAT", "深蹲"),
            ("LEG_PRESS", "倒蹬腿举"),
            ("LUNGE", "弓步蹲"),
            ("CURL", "二头弯举"),
            ("TRICEPS", "三头臂屈伸"),
            ("DIP", "双杠臂屈伸"),
            ("PLANK", "平板支撑"),
            ("CRUNCH", "卷腹"),
        ]
        for (key, zh) in dictionary where token.contains(key) {
            return zh
        }
        if token.isEmpty { return "自由力量动作" }
        return token
            .replacingOccurrences(of: "_", with: " ")
            .capitalized
    }
}
