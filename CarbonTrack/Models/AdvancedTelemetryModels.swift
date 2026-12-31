import CoreLocation
import Foundation

// MARK: - 1. FR255 Unlocked Training Readiness (Firstbeat 6-Factor Synthesizer)

struct ReadinessFactorItem: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var label: String
    var valueText: String
    var statusText: String
    var score: Int          // 0...100
}

struct TrainingReadinessTelemetry: Codable, Equatable, Sendable {
    var score: Int                          // 0...100
    var tierLabel: String                   // 巅峰就绪 / 准备充分 / 适度训练 / 建议恢复
    var headlineAdvice: String
    var recoveryHoursRemaining: Int?
    var isSynthesizedForFR255: Bool
    var factors: [ReadinessFactorItem]
}

nonisolated enum ReadinessCalculator {
    static func compute(
        sleepScore: Int,
        recentSleepScores: [Int],
        bodyBatteryScore: Int,
        hrvLastNightMs: Int,
        hrvBaselineLow: Int?,
        hrvBaselineHigh: Int?,
        hrvStatusLabel: String,
        acwr: Double,
        sevenDayLoad: Int,
        averageStress: Int,
        recoveryHours: Int? = nil,
        nativeScore: Int? = nil
    ) -> TrainingReadinessTelemetry {
        // 1. Last Night Sleep Factor (22%)
        let sleepNorm = sleepScore > 0 ? max(15, min(100, sleepScore)) : 74
        let sleepStatus = switch sleepNorm {
        case 85...: "优质"
        case 70..<85: "良好"
        case 55..<70: "一般"
        default: "欠佳"
        }

        // 2. Recovery / Body Battery Factor (20%)
        let recPenalty: Int = if let rh = recoveryHours, rh > 0 {
            min(45, rh)
        } else {
            0
        }
        let recoveryNorm = max(15, min(100, Int((Double(max(20, bodyBatteryScore)) * 0.85 + Double(100 - recPenalty * 2) * 0.15).rounded())))
        let recoveryValueText: String = if let rh = recoveryHours, rh > 0 {
            "\(rh)h 待恢复 · 电量 \(bodyBatteryScore)"
        } else {
            "电量 \(bodyBatteryScore)/100"
        }
        let recoveryStatus = recoveryNorm >= 72 ? "充沛" : (recoveryNorm >= 48 ? "恢复中" : "疲劳")

        // 3. Night HRV Baseline Factor (22%)
        let hrvNorm: Int = {
            guard hrvLastNightMs > 0 else { return 75 }
            if let lo = hrvBaselineLow, let hi = hrvBaselineHigh, hi > lo, lo > 0 {
                let mid = Double(lo + hi) * 0.5
                if hrvLastNightMs >= lo && hrvLastNightMs <= hi + 6 {
                    let bonus = min(12, Int(((Double(hrvLastNightMs) - mid) / max(4.0, Double(hi - lo))) * 14.0))
                    return max(74, min(98, 84 + bonus))
                } else if hrvLastNightMs < lo {
                    let deficit = lo - hrvLastNightMs
                    return max(25, 68 - deficit * 4)
                } else {
                    return 82
                }
            }
            return hrvStatusLabel.contains("平衡") ? 84 : 56
        }()
        let hrvText = hrvLastNightMs > 0 ? "\(hrvLastNightMs) ms" : "-- ms"

        // 4. Acute/Chronic Workload Ratio Factor (16%)
        let acwrNorm: Int = {
            guard sevenDayLoad > 0 else { return 78 }
            if (0.80...1.25).contains(acwr) {
                return 90
            } else if (0.60..<0.80).contains(acwr) || (1.25...1.45).contains(acwr) {
                return 70
            } else if acwr > 1.45 {
                return 42
            } else {
                return 66
            }
        }()
        let acwrStatus = (0.80...1.30).contains(acwr) ? "最佳通道" : (acwr > 1.30 ? "偏高" : "偏低")

        // 5. 3-Night Sleep History Factor (10%)
        let historyScores = recentSleepScores.filter { $0 > 0 }
        let sleepHistNorm: Int = if historyScores.isEmpty {
            sleepNorm
        } else {
            max(20, min(100, Int((Double(historyScores.reduce(0, +)) / Double(historyScores.count)).rounded())))
        }
        let sleepHistStatus = sleepHistNorm >= 78 ? "充足" : (sleepHistNorm >= 62 ? "轻度欠债" : "睡眠债")

        // 6. Stress History Factor (10%)
        let stressNorm = averageStress > 0 ? max(20, min(98, 102 - Int((Double(averageStress) * 1.15).rounded()))) : 78
        let stressStatus = averageStress <= 28 ? "平稳" : (averageStress <= 45 ? "中等" : "偏高")

        let weighted = Double(sleepNorm) * 0.22
            + Double(recoveryNorm) * 0.20
            + Double(hrvNorm) * 0.22
            + Double(acwrNorm) * 0.16
            + Double(sleepHistNorm) * 0.10
            + Double(stressNorm) * 0.10
        let finalScore = max(1, min(100, nativeScore ?? Int(weighted.rounded())))

        let (tier, advice): (String, String) = switch finalScore {
        case 82...:
            ("巅峰就绪", "自主神经与睡眠恢复极佳，今日适合安排阈值跑、间歇冲刺或大重量突破。")
        case 65..<82:
            ("准备充分", "HRV 与急慢性负荷处于平衡区间，适合正常推进有氧耐力或常规力量课表。")
        case 45..<65:
            ("适度训练", "身体仍有一定累积疲劳，建议以 Z2 轻松跑、核心激活或技术练习为主。")
        default:
            ("建议恢复", "恢复指标偏低或负荷偏高，建议主动休息、拉伸补眠，避免高强度冲击。")
        }

        let factors: [ReadinessFactorItem] = [
            ReadinessFactorItem(id: "sleep", label: "昨晚睡眠", valueText: sleepScore > 0 ? "\(sleepScore) 分" : "--", statusText: sleepStatus, score: sleepNorm),
            ReadinessFactorItem(id: "hrv", label: "夜间 HRV", valueText: hrvText, statusText: hrvStatusLabel, score: hrvNorm),
            ReadinessFactorItem(id: "bb", label: "电量与恢复", valueText: recoveryValueText, statusText: recoveryStatus, score: recoveryNorm),
            ReadinessFactorItem(id: "acwr", label: "急慢性负荷", valueText: String(format: "%.2f", acwr), statusText: acwrStatus, score: acwrNorm),
            ReadinessFactorItem(id: "hist", label: "近期睡眠债", valueText: "\(sleepHistNorm) 分", statusText: sleepHistStatus, score: sleepHistNorm),
            ReadinessFactorItem(id: "stress", label: "日间压力", valueText: "\(averageStress)", statusText: stressStatus, score: stressNorm),
        ]

        return TrainingReadinessTelemetry(
            score: finalScore,
            tierLabel: tier,
            headlineAdvice: advice,
            recoveryHoursRemaining: recoveryHours,
            isSynthesizedForFR255: nativeScore == nil,
            factors: factors
        )
    }
}

// MARK: - 2. Sleep Coach, Naps, Body Battery Factors, SpO2, Respiration & Hydration

struct SleepNapItem: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var startEndText: String
    var durationMinutes: Int
    var bodyBatteryGain: Int?
}

struct SleepCoachTelemetry: Codable, Equatable, Sendable {
    var recommendedMinutes: Int             // e.g. 470 = 7h50m
    var baselineMinutes: Int                // e.g. 460 = 7h40m
    var adjustmentSummary: String           // e.g. "训练负荷 +20m · HRV 平衡"
    var sleepDebtMinutes: Int               // positive = deficit
    var naps: [SleepNapItem]

    var recommendedDurationText: String {
        GarminFormatter.compactHoursMinutes(seconds: recommendedMinutes * 60)
    }

    var totalNapMinutes: Int {
        naps.reduce(0) { $0 + $1.durationMinutes }
    }
}

struct BodyBatteryFactorEvent: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var timeText: String
    var title: String
    var deltaScore: Int                     // +59 or -14
    var category: String                    // SLEEP / ACTIVITY / NAP / STRESS
}

struct SpO2RespirationTelemetry: Codable, Equatable, Sendable {
    var averageSpO2: Int                    // e.g. 97 (%)
    var lowestSpO2: Int                     // e.g. 93 (%)
    var sleepSpO2: Int                      // e.g. 96 (%)
    var wakingRespiration: Double           // e.g. 15.0 brpm
    var sleepRespiration: Double            // e.g. 14.2 brpm
    var lowestRespiration: Double
    var highestRespiration: Double
    var spo2Series: [Double]
    var respirationSeries: [Double]
    var xAxisLabels: [String] = ["00:00", "06:00", "12:00", "18:00", "24:00"]
}

struct HydrationTelemetry: Codable, Equatable, Sendable {
    var intakeML: Int                       // e.g. 1500
    var goalML: Int                         // e.g. 2500
    var sweatLossML: Int                    // e.g. 340

    var progress: Double {
        guard goalML > 0 else { return 0 }
        return min(1.0, max(0.0, Double(intakeML) / Double(goalML)))
    }

    var formattedIntakeLiters: String {
        String(format: "%.2f L", Double(intakeML) / 1000.0)
    }
}

// MARK: - 3. Outdoor GPS Route, Weather, Multi-Channel Telemetry & Muscle Heatmap

struct ActivityRoutePoint: Codable, Equatable, Identifiable, Sendable {
    var id: Int
    var latitude: Double
    var longitude: Double
    var speedMetersPerSecond: Double?
    var heartRate: Double?
    var altitudeMeters: Double?

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

struct ActivityKilometerMarker: Codable, Equatable, Identifiable, Sendable {
    var id: Int                             // km number 1, 2, 3...
    var latitude: Double
    var longitude: Double
}

nonisolated struct ActivityWeatherInfo: Codable, Equatable, Sendable {
    var temperatureCelsius: Int
    var apparentCelsius: Int
    var humidityPct: Int
    var windSpeedKmh: Int
    var conditionText: String
    var sfSymbol: String

    var summaryLine: String {
        tr(
            "\(conditionText) \(temperatureCelsius)°C (体感 \(apparentCelsius)°C) · 湿度 \(humidityPct)% · 风 \(windSpeedKmh) km/h",
            "\(CarbonTelemetryTranslator.localize(conditionText)) \(temperatureCelsius)°C (Feels \(apparentCelsius)°C) · Hum \(humidityPct)% · Wind \(windSpeedKmh) km/h"
        )
    }
}

enum ActivityOverlayChannelKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case power = "功率"
    case pace = "速度"
    case elevation = "海拔"
    case cadence = "步频"
    case gct = "触地"

    var id: String { rawValue }

    var displayTitle: String {
        switch self {
        case .power: tr("功率", "Power")
        case .pace: tr("速度", "Speed")
        case .elevation: tr("海拔", "Elev")
        case .cadence: tr("步频", "Cadence")
        case .gct: tr("触地", "GCT")
        }
    }

    var unitSuffix: String {
        switch self {
        case .power: "W"
        case .pace: "km/h"
        case .elevation: "m"
        case .cadence: "spm"
        case .gct: "ms"
        }
    }
}

nonisolated enum MuscleGroupKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case chest
    case shoulders
    case back
    case lowerBack
    case biceps
    case triceps
    case forearms
    case core
    case glutes
    case quads
    case hamstrings
    case calves

    var id: String { rawValue }

    var chineseName: String {
        switch self {
        case .chest: tr("胸大肌", "Chest")
        case .shoulders: tr("三角肌", "Shoulders")
        case .back: tr("背阔与上背", "Back & Lats")
        case .lowerBack: tr("下背竖脊肌", "Lower Back")
        case .biceps: tr("肱二头肌", "Biceps")
        case .triceps: tr("肱三头肌", "Triceps")
        case .forearms: tr("前臂肌群", "Forearms")
        case .core: tr("腹肌核心", "Core & Abs")
        case .glutes: tr("臀大肌", "Glutes")
        case .quads: tr("股四头肌", "Quads")
        case .hamstrings: tr("腘绳肌", "Hamstrings")
        case .calves: tr("小腿三头肌", "Calves")
        }
    }

    var isFrontPrimaryView: Bool {
        switch self {
        case .chest, .shoulders, .biceps, .forearms, .core, .quads: true
        case .back, .lowerBack, .triceps, .glutes, .hamstrings, .calves: false
        }
    }
}

nonisolated struct MuscleActivationItem: Codable, Equatable, Identifiable, Sendable {
    var id: String { group.rawValue }
    var group: MuscleGroupKind
    var intensity: Double                   // Primary: 0.72...1.0, Secondary: 0.34...0.54
    var setsCount: Int
    var repsCount: Int
    var isPrimary: Bool
}

nonisolated enum MuscleMapMapper {
    /// Authoritative Garmin Connect (`Exercises.json`) primary & secondary muscle mapping.
    /// Unrecognized / `UNKNOWN` sets return empty arrays — never fabricate muscles.
    static func garminMuscles(for rawToken: String) -> (primary: [MuscleGroupKind], secondary: [MuscleGroupKind]) {
        let trimmed = rawToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ([], []) }

        let upper = trimmed.uppercased()
        let parts = upper.split(whereSeparator: { $0.isWhitespace || $0 == "," || $0 == ";" }).map(String.init)
        let first = parts.first ?? upper

        // Skip explicitly unclassified / rest sets just like Garmin Connect App
        if first == "UNKNOWN" || first == "REST" || first == "NONE" || first == "STRENGTH"
            || upper == "未知" || upper == "自由抗阻动作"
        {
            return ([], [])
        }

        // 1. Exact official Garmin Connect `Exercises.json` category table (all 47 categories)
        switch first {
        case "BENCH_PRESS":
            return ([.chest], [.shoulders, .triceps])
        case "PUSH_UP":
            return ([.chest], [.core, .shoulders, .triceps])
        case "FLYE":
            return ([.chest], [.shoulders])
        case "ROW":
            return ([.back], [.biceps, .lowerBack, .shoulders])
        case "PULL_UP":
            return ([.back], [.biceps, .forearms, .shoulders])
        case "SHRUG":
            return ([.back], [.shoulders])
        case "SHOULDER_PRESS":
            return ([.shoulders], [.chest, .triceps, .back])
        case "LATERAL_RAISE":
            return ([.shoulders], [.back])
        case "SHOULDER_STABILITY", "BATTLE_ROPE":
            return ([.shoulders], [])
        case "SQUAT", "LUNGE":
            return ([.quads, .glutes], [.hamstrings])
        case "DEADLIFT":
            return ([.hamstrings, .lowerBack], [.back, .forearms, .quads, .glutes])
        case "HYPEREXTENSION":
            return ([.lowerBack], [.glutes, .hamstrings])
        case "HIP_RAISE":
            return ([.glutes], [.hamstrings])
        case "HIP_STABILITY":
            return ([.glutes, .quads], [])
        case "HIP_SWING":
            return ([.quads, .shoulders], [.glutes, .hamstrings, .calves])
        case "LEG_CURL":
            return ([.hamstrings], [])
        case "CALF_RAISE":
            return ([.calves], [])
        case "CURL":
            return ([.biceps], [.forearms])
        case "TRICEPS_EXTENSION":
            return ([.triceps], [])
        case "CARRY":
            return ([.forearms], [])
        case "CRUNCH", "CHOP":
            return ([.core], [])
        case "CORE":
            return ([.core], [.glutes])
        case "PLANK":
            return ([.core], [.shoulders])
        case "SIT_UP":
            return ([.core], [.glutes])
        case "LEG_RAISE":
            return ([.core, .glutes], [.quads])
        case "SLEDGE_HAMMER":
            return ([.core, .back, .forearms], [.biceps, .triceps, .shoulders])
        case "TIRE":
            return ([.biceps, .glutes, .hamstrings, .quads], [.core, .chest, .back, .lowerBack, .shoulders, .triceps])
        case "ELLIPTICAL":
            return ([.quads, .glutes, .hamstrings, .calves], [.shoulders, .triceps])
        case "FLOOR_CLIMB", "STAIR_STEPPER":
            return ([.quads, .glutes, .hamstrings, .calves], [])
        case "INDOOR_BIKE":
            return ([.quads], [.hamstrings, .glutes, .calves])
        case "LADDER", "RUN", "RUN_INDOOR":
            return ([.quads, .glutes, .hamstrings, .calves], [.core])
        case "CARDIO", "BIKE_OUTDOOR", "WARM_UP":
            return ([], [])
        default:
            break
        }

        // 2. Specific exercise-name or localized fallback (for container categories like OLYMPIC_LIFT / TOTAL_BODY / demo fixtures)
        if upper.contains("BENCH") || upper.contains("CHEST_PRESS") || upper.contains("卧推") {
            return ([.chest], [.shoulders, .triceps])
        } else if upper.contains("PUSH_UP") || upper.contains("俯卧撑") {
            return ([.chest], [.core, .shoulders, .triceps])
        } else if upper.contains("FLY") || upper.contains("PEC_DECK") || upper.contains("夹胸") {
            return ([.chest], [.shoulders])
        } else if upper.contains("DIP") || upper.contains("双杠臂屈伸") {
            return ([.triceps, .chest], [.shoulders])
        } else if upper.contains("LAT_PULLDOWN") || upper.contains("PULL_UP") || upper.contains("CHIN") || upper.contains("引体") || upper.contains("下拉") {
            return ([.back], [.biceps, .forearms, .shoulders])
        } else if upper.contains("ROW") || upper.contains("划船") {
            return ([.back], [.biceps, .lowerBack, .shoulders])
        } else if upper.contains("SHRUG") || upper.contains("耸肩") {
            return ([.back], [.shoulders])
        } else if upper.contains("SHOULDER_PRESS") || upper.contains("OVERHEAD") || upper.contains("肩推") || upper.contains("推举") {
            return ([.shoulders], [.chest, .triceps, .back])
        } else if upper.contains("LATERAL") || upper.contains("FRONT_RAISE") || upper.contains("平举") {
            return ([.shoulders], [.back])
        } else if upper.contains("DEADLIFT") || upper.contains("硬拉") {
            return ([.hamstrings, .lowerBack], [.back, .forearms, .quads, .glutes])
        } else if upper.contains("HYPEREXTENSION") || upper.contains("BACK_EXTENSION") || upper.contains("山羊挺身") {
            return ([.lowerBack], [.glutes, .hamstrings])
        } else if upper.contains("LEG_CURL") || upper.contains("CURL_LEG") || upper.contains("腿弯举") {
            return ([.hamstrings], [])
        } else if upper.contains("SQUAT") || upper.contains("LEG_PRESS") || upper.contains("LUNGE") || upper.contains("深蹲") || upper.contains("腿举") || upper.contains("弓步") {
            return ([.quads, .glutes], [.hamstrings])
        } else if upper.contains("HIP_THRUST") || upper.contains("HIP_RAISE") || upper.contains("GLUTE") || upper.contains("臀桥") || upper.contains("臀推") {
            return ([.glutes], [.hamstrings])
        } else if upper.contains("CALF") || upper.contains("提踵") {
            return ([.calves], [])
        } else if upper.contains("TRICEP") || upper.contains("三头") || upper.contains("臂屈伸") {
            return ([.triceps], [])
        } else if upper.contains("CURL") || upper.contains("BICEP") || upper.contains("弯举") {
            return ([.biceps], [.forearms])
        } else if upper.contains("FOREARM") || upper.contains("WRIST") || upper.contains("CARRY") || upper.contains("前臂") {
            return ([.forearms], [])
        } else if upper.contains("PLANK") || upper.contains("平板") {
            return ([.core], [.shoulders])
        } else if upper.contains("SIT_UP") || upper.contains("仰卧起坐") {
            return ([.core], [.glutes])
        } else if upper.contains("LEG_RAISE") || upper.contains("抬腿") {
            return ([.core, .glutes], [.quads])
        } else if upper.contains("CRUNCH") || upper.contains("ABS") || upper.contains("CORE") || upper.contains("卷腹") || upper.contains("腹肌") {
            return ([.core], [])
        } else if upper.contains("CLEAN") || upper.contains("SNATCH") || upper.contains("THRUSTER") || upper.contains("BURPEE") {
            return ([.quads, .glutes, .shoulders], [.hamstrings, .lowerBack, .core])
        }

        return ([], [])
    }

    static func computeActivations(from exerciseNamesAndTokens: [(token: String, reps: Int)]) -> [MuscleActivationItem] {
        var primarySetsByGroup: [MuscleGroupKind: Int] = [:]
        var secondarySetsByGroup: [MuscleGroupKind: Int] = [:]
        var totalSetsByGroup: [MuscleGroupKind: Int] = [:]
        var repsByGroup: [MuscleGroupKind: Int] = [:]

        for entry in exerciseNamesAndTokens {
            let (primaries, secondaries) = garminMuscles(for: entry.token)
            if primaries.isEmpty && secondaries.isEmpty { continue }

            let r = max(1, entry.reps)
            var seenPrimary = Set<MuscleGroupKind>()
            for grp in primaries where seenPrimary.insert(grp).inserted {
                primarySetsByGroup[grp, default: 0] += 1
                totalSetsByGroup[grp, default: 0] += 1
                repsByGroup[grp, default: 0] += r
            }
            var seenSecondary = Set<MuscleGroupKind>()
            for grp in secondaries where !seenPrimary.contains(grp) && seenSecondary.insert(grp).inserted {
                secondarySetsByGroup[grp, default: 0] += 1
                totalSetsByGroup[grp, default: 0] += 1
                repsByGroup[grp, default: 0] += r
            }
        }

        let maxPrimarySets = Double(max(1, primarySetsByGroup.values.max() ?? 1))
        let maxSecondarySets = Double(max(1, secondarySetsByGroup.values.max() ?? 1))
        let orderIndex: [MuscleGroupKind: Int] = Dictionary(
            uniqueKeysWithValues: MuscleGroupKind.allCases.enumerated().map { ($1, $0) }
        )

        return totalSetsByGroup.keys
            .compactMap { grp -> MuscleActivationItem? in
                guard let totalSets = totalSetsByGroup[grp], totalSets > 0 else { return nil }
                let pSets = primarySetsByGroup[grp] ?? 0
                let sSets = secondarySetsByGroup[grp] ?? 0
                let isPrimary = pSets > 0
                let intensity: Double = if isPrimary {
                    min(1.0, 0.72 + 0.28 * (Double(pSets) / maxPrimarySets))
                } else {
                    min(0.54, 0.34 + 0.20 * (Double(sSets) / maxSecondarySets))
                }
                return MuscleActivationItem(
                    group: grp,
                    intensity: intensity,
                    setsCount: totalSets,
                    repsCount: repsByGroup[grp] ?? 0,
                    isPrimary: isPrimary
                )
            }
            .sorted { lhs, rhs in
                if lhs.isPrimary != rhs.isPrimary { return lhs.isPrimary }
                if lhs.setsCount != rhs.setsCount { return lhs.setsCount > rhs.setsCount }
                if lhs.repsCount != rhs.repsCount { return lhs.repsCount > rhs.repsCount }
                return (orderIndex[lhs.group] ?? 99) < (orderIndex[rhs.group] ?? 99)
            }
    }
}

// MARK: - 4. Gear Tracker (`CarbonTrack` Shoe Vault), Personal Records, Calendar, Workouts & Badges

struct GarminGearItem: Codable, Equatable, Identifiable, Sendable {
    var id: String                          // gearUUID
    var brandName: String
    var modelName: String
    var displayName: String
    var gearType: String                    // SHOES / BIKE / OTHER
    var totalDistanceKm: Double
    var maxDistanceKm: Double               // e.g. 600 or 800
    var totalActivities: Int
    var firstUseDateText: String
    var isRetired: Bool

    var wearFraction: Double {
        guard maxDistanceKm > 0 else { return 0 }
        return min(1.0, max(0.0, totalDistanceKm / maxDistanceKm))
    }

    var remainingKmText: String {
        let rem = max(0, maxDistanceKm - totalDistanceKm)
        return tr(String(format: "剩余 %.0f km", rem), String(format: "%.0f km left", rem))
    }
}

nonisolated enum PersonalRecordCategory: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case all = "全部"
    case steps = "步数"
    case running = "跑步"
    case cycling = "骑行"
    case swimming = "泳池游泳"
    case strength = "力量训练"

    var id: String { rawValue }

    var displayTitle: String {
        switch self {
        case .all: tr("全部", "All")
        case .steps: tr("步数", "Steps")
        case .running: tr("跑步", "Running")
        case .cycling: tr("骑行", "Cycling")
        case .swimming: tr("泳池游泳", "Swimming")
        case .strength: tr("力量训练", "Strength")
        }
    }

    var sfSymbol: String {
        switch self {
        case .all: "trophy.fill"
        case .steps: "shoeprints.fill"
        case .running: "figure.run"
        case .cycling: "bicycle"
        case .swimming: "figure.pool.swim"
        case .strength: "dumbbell.fill"
        }
    }
}

nonisolated struct PersonalRecordItem: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var categoryTitle: String               // 单日最高步数 / 一周最大步数 / 最快 5K / 最快半程马拉松 ...
    var formattedValue: String              // 25,600 步 / 14 天 / 21:12 / 1:38:45
    var paceOrNoteText: String              // 4'14"/km / 步数巅峰 / 连续达标
    var achievedDateText: String
    var activityID: String?
    var sfSymbol: String
    var category: PersonalRecordCategory = .running

    init(
        id: String,
        categoryTitle: String,
        formattedValue: String,
        paceOrNoteText: String,
        achievedDateText: String,
        activityID: String?,
        sfSymbol: String,
        category: PersonalRecordCategory = .running
    ) {
        self.id = id
        self.categoryTitle = categoryTitle
        self.formattedValue = formattedValue
        self.paceOrNoteText = paceOrNoteText
        self.achievedDateText = achievedDateText
        self.activityID = activityID
        self.sfSymbol = sfSymbol
        self.category = category
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decode(String.self, forKey: .id)
        self.categoryTitle = try c.decode(String.self, forKey: .categoryTitle)
        self.formattedValue = try c.decode(String.self, forKey: .formattedValue)
        self.paceOrNoteText = try c.decode(String.self, forKey: .paceOrNoteText)
        self.achievedDateText = try c.decode(String.self, forKey: .achievedDateText)
        self.activityID = try c.decodeIfPresent(String.self, forKey: .activityID)
        self.sfSymbol = try c.decode(String.self, forKey: .sfSymbol)
        self.category = try c.decodeIfPresent(PersonalRecordCategory.self, forKey: .category) ?? .running
    }
}

struct EarnedBadgeItem: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var name: String
    var points: Int
    var earnedDateText: String
    var earnedCount: Int
    var sfSymbol: String
}

/// Garmin Connect Gamification User Level (Lv.1 – Lv.10) & Cumulative Badge Points (`userLevel` / `userPoint`).
struct GarminUserLevelTelemetry: Codable, Equatable, Sendable {
    var level: Int                          // 1...10
    var totalPoints: Int                    // e.g. 215 (`userPoint`)
    var currentTierMinPoints: Int           // e.g. 140
    var nextTierPoints: Int                 // e.g. 300 (`levelPointThreshold`)
    var levelUpdateDateText: String? = nil

    var isMaxLevel: Bool {
        level >= 10 && totalPoints >= 10_220
    }

    var pointsToNextLevel: Int {
        isMaxLevel ? 0 : max(0, nextTierPoints - totalPoints)
    }

    /// Progress within current level tier (`0.0...1.0`) for avatar XP ring & account progress bar.
    var tierProgress: Double {
        if isMaxLevel { return 1.0 }
        let span = max(1, nextTierPoints - currentTierMinPoints)
        let gained = max(0, totalPoints - currentTierMinPoints)
        return min(1.0, max(0.08, Double(gained) / Double(span)))
    }

    var shortBadgeText: String {
        "Lv.\(level)"
    }

    var progressSummaryText: String {
        if isMaxLevel {
            return tr(
                "\(GarminFormatter.groupedInteger(totalPoints)) 积分 · 已达最高传奇等级 Lv.10",
                "\(GarminFormatter.groupedInteger(totalPoints)) pts · Max Legend Lv.10"
            )
        }
        return tr(
            "\(GarminFormatter.groupedInteger(totalPoints)) / \(GarminFormatter.groupedInteger(nextTierPoints)) 积分 · 距 Lv.\(min(10, level + 1)) 还差 \(GarminFormatter.groupedInteger(pointsToNextLevel)) 分",
            "\(GarminFormatter.groupedInteger(totalPoints)) / \(GarminFormatter.groupedInteger(nextTierPoints)) pts · \(GarminFormatter.groupedInteger(pointsToNextLevel)) pts to Lv.\(min(10, level + 1))"
        )
    }

    /// Official Garmin Connect 10-level cumulative badge point thresholds:
    /// Lv1=0, Lv2=20, Lv3=60, Lv4=140, Lv5=300, Lv6=620, Lv7=1260, Lv8=2540, Lv9=5100, Lv10=10220.
    nonisolated static let officialThresholds: [Int] = [
        0, 20, 60, 140, 300, 620, 1260, 2540, 5100, 10220,
    ]

    nonisolated static func resolve(
        apiLevel: Int?,
        apiPoints: Int?,
        apiNextThreshold: Int? = nil,
        apiUpdateDate: String? = nil,
        earnedBadgesAny: Any? = nil
    ) -> GarminUserLevelTelemetry? {
        let badgePointsSum: Int? = {
            guard let arr = earnedBadgesAny as? [[String: Any]], !arr.isEmpty else { return nil }
            var sum = 0
            for raw in arr {
                let pts = GarminJSON.int(raw["badgePoints"]) ?? 0
                let count = max(1, GarminJSON.int(raw["badgeEarnedNumber"]) ?? 1)
                if pts > 0 {
                    sum += pts * count
                }
            }
            return sum > 0 ? sum : nil
        }()

        guard apiLevel != nil || apiPoints != nil || badgePointsSum != nil else {
            return nil
        }

        let resolvedPoints: Int = if let apiPoints, apiPoints > 0 {
            apiPoints
        } else {
            badgePointsSum ?? apiPoints ?? 0
        }

        let derivedLevel: Int = {
            var lv = 1
            for (idx, floorPts) in officialThresholds.enumerated() where resolvedPoints >= floorPts {
                lv = idx + 1
            }
            return lv
        }()

        let level = min(10, max(1, apiLevel ?? derivedLevel))
        let floorIdx = min(officialThresholds.count - 1, max(0, level - 1))
        let floorPoints = officialThresholds[floorIdx]
        let defaultNext: Int = level >= 10
            ? max(10_220, resolvedPoints)
            : officialThresholds[min(officialThresholds.count - 1, level)]
        let nextPoints: Int = if let apiNext = apiNextThreshold, apiNext > floorPoints {
            apiNext
        } else {
            max(defaultNext, floorPoints + 20)
        }

        let cleanDate = apiUpdateDate.map { String($0.prefix(10)) }
        return GarminUserLevelTelemetry(
            level: level,
            totalPoints: resolvedPoints,
            currentTierMinPoints: floorPoints,
            nextTierPoints: nextPoints,
            levelUpdateDateText: cleanDate
        )
    }
}

nonisolated struct CalendarDayItem: Codable, Equatable, Identifiable, Sendable {
    var id: String                          // item id
    var dateISO: String                     // YYYY-MM-DD
    var title: String
    var subtitle: String
    var itemKind: String                    // run / strength / other / workout
    var activityID: String?
    var workoutID: String?
    var distanceKm: Double
    var durationSeconds: Int
}

nonisolated struct CalendarMonthDataset: Codable, Equatable, Sendable {
    var year: Int
    var month: Int                          // 1...12
    var totalDistanceKm: Double
    var totalWorkouts: Int
    var totalDurationText: String
    var scheduledCount: Int
    var itemsByDate: [String: [CalendarDayItem]]
}

struct StructuredWorkoutItem: Codable, Equatable, Identifiable, Sendable {
    var id: String                          // workoutId
    var name: String
    var sportKey: String                    // running / strength_training
    var estimatedDurationText: String
    var stepsSummaryText: String            // e.g. "热身 10分 · 6×800m 间歇 · 冷身 10分"
    var stepCount: Int
}

struct IntervalWorkoutDraft: Equatable, Sendable {
    var name: String = tr("碳板间歇课表 · 800m×6", "Carbon Intervals · 800m×6")
    var warmupMinutes: Int = 10
    var repeatCount: Int = 6
    var intervalDistanceMeters: Int = 800
    var targetPaceMinPerKm: Double = 4.75   // 4'45"/km
    var recoverySeconds: Int = 120
    var cooldownMinutes: Int = 10

    var targetSpeedLowMPS: Double {
        // Garmin target: slower bound (targetPace + 10s/km)
        1000.0 / (targetPaceMinPerKm * 60.0 + 10.0)
    }

    var targetSpeedHighMPS: Double {
        // Garmin target: faster bound (targetPace - 8s/km)
        1000.0 / max(150.0, targetPaceMinPerKm * 60.0 - 8.0)
    }

    var formattedTargetPace: String {
        let totalSec = Int((targetPaceMinPerKm * 60.0).rounded())
        return String(format: "%d'%02d\"/km", totalSec / 60, totalSec % 60)
    }
}

// MARK: - 5. Multi-Week / Multi-Day Trends Tab Aggregated Series

struct DailyHRVBaselinePoint: Codable, Equatable, Identifiable, Sendable {
    var id: String                          // YYYY-MM-DD
    var dateLabel: String
    var hrvMs: Double
    var restingHR: Double?
    var baselineLow: Double?
    var baselineHigh: Double?
    var statusText: String
}

struct WeeklyVolumeBucket: Codable, Equatable, Identifiable, Sendable {
    var id: String                          // week start YYYY-MM-DD
    var weekLabel: String                   // 12/02, 12/09...
    var runDistanceKm: Double
    var totalDurationMinutes: Int
    var workoutCount: Int
    var intensityMinutes: Int
}
