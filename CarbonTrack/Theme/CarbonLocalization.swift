import Foundation
import SwiftUI
import Synchronization

// MARK: - Supported App Languages & Language Mode (System -> Fallback English)

nonisolated enum CarbonLanguage: String, CaseIterable, Codable, Identifiable, Sendable {
    case zhHans = "zh-Hans"
    case en = "en"

    var id: String { rawValue }

    var locale: Locale {
        Locale(identifier: rawValue)
    }

    var ssoLocaleCode: String {
        switch self {
        case .zhHans: "zh_CN"
        case .en: "en_US"
        }
    }

    var displayName: String {
        switch self {
        case .zhHans: "简体中文"
        case .en: "English"
        }
    }
}

nonisolated enum CarbonLanguageMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case system = "system"
    case zhHans = "zh-Hans"
    case en = "en"

    var id: String { rawValue }

    var sfSymbol: String {
        switch self {
        case .system: "globe"
        case .zhHans: "character.book.closed.fill.zh"
        case .en: "a.circle.fill"
        }
    }

    func pillTitle(resolved: CarbonLanguage = CarbonLanguageController.current) -> String {
        switch self {
        case .system:
            resolved == .zhHans ? "跟随系统" : "System"
        case .zhHans:
            "简体中文"
        case .en:
            "English"
        }
    }
}

nonisolated enum CarbonLanguageController {
    private static let storageKey = "carbontrack.language_mode"
    private static let activeMutex = Mutex<CarbonLanguage>(
        resolve(mode: loadSavedMode())
    )

    /// Resolves the effective UI language:
    /// - `.zhHans` -> `.zhHans`
    /// - `.en` -> `.en`
    /// - `.system` -> uses primary system language if Chinese (`zh*`) or English (`en*`), otherwise falls back to `.en` (English).
    static func resolve(
        mode: CarbonLanguageMode,
        preferredLanguages: [String] = Locale.preferredLanguages
    ) -> CarbonLanguage {
        switch mode {
        case .zhHans:
            return .zhHans
        case .en:
            return .en
        case .system:
            guard let primary = preferredLanguages.first?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
                  !primary.isEmpty
            else {
                return .en
            }
            if primary.hasPrefix("zh") {
                return .zhHans
            }
            if primary.hasPrefix("en") {
                return .en
            }
            // Fallback to English when system language is not supported
            return .en
        }
    }

    static func loadSavedMode(from defaults: UserDefaults = .standard) -> CarbonLanguageMode {
        guard let raw = defaults.string(forKey: storageKey),
              let mode = CarbonLanguageMode(rawValue: raw)
        else {
            return .system
        }
        return mode
    }

    static func persistMode(_ mode: CarbonLanguageMode, to defaults: UserDefaults = .standard) {
        defaults.set(mode.rawValue, forKey: storageKey)
    }

    static var current: CarbonLanguage {
        activeMutex.withLock { $0 }
    }

    static func setCurrent(_ language: CarbonLanguage) {
        activeMutex.withLock { $0 = language }
    }

    @discardableResult
    static func syncFromDefaults(_ defaults: UserDefaults = .standard, preferredLanguages: [String] = Locale.preferredLanguages) -> CarbonLanguage {
        let mode = loadSavedMode(from: defaults)
        let resolved = resolve(mode: mode, preferredLanguages: preferredLanguages)
        setCurrent(resolved)
        return resolved
    }
}

/// Fast compile-time checked bilingual string selector driven by `CarbonLanguageController.current`.
nonisolated func tr(_ zh: String, _ en: String) -> String {
    CarbonLanguageController.current == .zhHans ? zh : en
}

/// Short alias for dynamically translating persisted/cached Garmin telemetry phrases into the active language.
nonisolated func tl(_ raw: String) -> String {
    CarbonTelemetryTranslator.localize(raw)
}

extension EnvironmentValues {
    @Entry var carbonLanguage: CarbonLanguage = CarbonLanguageController.current
}

// MARK: - Bidirectional Dynamic Telemetry Translator (Translates Cached / Persisted Garmin Snapshot Strings Live)

nonisolated enum CarbonTelemetryTranslator {
    private static let exactPairs: [(zh: String, en: String)] = [
        // Readiness tiers & factor labels
        ("巅峰就绪", "Prime"),
        ("准备充分", "Ready"),
        ("适度训练", "Moderate"),
        ("建议恢复", "Recover"),
        ("自主神经与睡眠恢复极佳，今日适合安排阈值跑、间歇冲刺或大重量突破。", "Autonomic & sleep recovery are prime—ideal for threshold runs, intervals, or heavy lifts."),
        ("HRV 与急慢性负荷处于平衡区间，适合正常推进有氧耐力或常规力量课表。", "HRV and acute/chronic load are balanced—great for aerobic endurance or regular strength work."),
        ("身体仍有一定累积疲劳，建议以 Z2 轻松跑、核心激活或技术练习为主。", "Residual fatigue detected—favor Zone 2 easy runs, core activation, or technique drills."),
        ("恢复指标偏低或负荷偏高，建议主动休息、拉伸补眠，避免高强度冲击。", "Recovery is low or load is elevated—prioritize active rest, stretching, and extra sleep."),
        ("昨晚睡眠", "Sleep"),
        ("夜间 HRV", "HRV Status"),
        ("电量与恢复", "Recovery"),
        ("急慢性负荷", "Acute Load"),
        ("近期睡眠债", "Sleep History"),
        ("日间压力", "Stress History"),
        ("最佳通道", "Optimal"),
        ("轻度欠债", "Mild Debt"),
        ("睡眠债", "Sleep Debt"),

        // Common status badges & training status phrases
        ("平衡", "Balanced"),
        ("不平衡", "Unbalanced"),
        ("充沛", "High"),
        ("适中", "Moderate"),
        ("恢复中", "Recovering"),
        ("疲劳", "Low"),
        ("优质", "Excellent"),
        ("良好", "Good"),
        ("正常", "Moderate"),
        ("一般", "Fair"),
        ("欠佳", "Poor"),
        ("偏高", "High"),
        ("偏低", "Low"),
        ("充足", "Good"),
        ("平稳", "Low"),
        ("中等", "Medium"),
        ("最佳", "Optimal"),
        ("维持", "Maintaining"),
        ("高效", "Productive"),
        ("低效", "Unproductive"),
        ("过高", "Strained"),
        ("巅峰", "Peaking"),
        ("恢复", "Recovery"),
        ("过度", "Overreaching"),
        ("无成效", "Unproductive"),
        ("减训", "Detraining"),
        ("未就绪", "No Status"),
        ("维持 · 最佳通道", "Maintaining · Optimal"),
        ("高效训练 · 稳步提升", "Productive · Improving"),
        ("巅峰状态 · 适合比赛", "Peaking · Race Ready"),
        ("恢复 · 负荷回落", "Recovery · Light Load"),
        ("低效 · 注意恢复", "Unproductive · Check Recovery"),
        ("过度负荷 · 建议减量", "Overreaching · Reduce Load"),
        ("减训 · 负荷偏低", "Detraining · Low Load"),
        ("佳明中国", "Garmin CN"),
        ("佳明海外", "Garmin"),

        // Date & relative labels
        ("今天", "Today"),
        ("今日", "Today"),
        ("昨天", "Yesterday"),
        ("更新于 今日", "Updated Today"),
        ("周一", "Mon"),
        ("周二", "Tue"),
        ("周三", "Wed"),
        ("周四", "Thu"),
        ("周五", "Fri"),
        ("周六", "Sat"),
        ("周日", "Sun"),
        ("一", "M"),
        ("二", "T"),
        ("三", "W"),
        ("四", "T"),
        ("五", "F"),
        ("六", "S"),
        ("日", "S"),
        ("本周", "This Wk"),

        // Activity & Metric labels
        ("总距离", "Distance"),
        ("累计距离", "Distance"),
        ("距离", "Distance"),
        ("总消耗", "Calories"),
        ("用时", "Time"),
        ("移动用时", "Moving Time"),
        ("训练用时", "Duration"),
        ("平均配速", "Avg Pace"),
        ("平均时速", "Avg Speed"),
        ("平均心率", "Avg HR"),
        ("峰值心率", "Max HR"),
        ("平均功率", "Avg Power"),
        ("腕部功率", "Wrist Power"),
        ("总次数", "Total Reps"),
        ("有效组数", "Active Sets"),
        ("累计次数", "Total Reps"),
        ("训练容量", "Total Volume"),
        ("自重训练", "Bodyweight"),
        ("有氧基础", "Aerobic Base"),
        ("有氧基础 · Base", "Aerobic Base"),
        ("恢复训练 · Recovery", "Recovery"),
        ("节奏训练 · Tempo", "Tempo · Threshold"),
        ("乳酸阈值 · Threshold", "Lactate Threshold"),
        ("最大摄氧量 · VO2 Max", "VO2 Max"),
        ("无氧耐力 · Anaerobic", "Anaerobic"),
        ("冲刺爆发 · Sprint", "Sprint Power"),
        ("有氧耐力推进", "Aerobic Endurance"),
        ("肌力与无氧维持", "Strength & Anaerobic"),
        ("肌力与抗阻容量", "Strength & Volume"),
        ("点击绑定跑鞋/装备", "Tap to link gear"),
        ("点击任意组可直接录入/同步器械重量", "Tap any set to edit or sync weight"),
        ("点击任意组可修改器械负重与次数并同步佳明", "Tap any set to edit weight & reps and sync to Garmin"),
        ("表端未填重量 · 点击任意组可直接补录器械重量", "No weight on watch · Tap any set to log weight"),
        ("节奏阈值", "Tempo"),
        ("间歇冲刺", "VO2 Max Intervals"),
        ("恢复轻松跑", "Recovery Run"),
        ("力量训练", "Strength Training"),
        ("力量训练 · 上肢推拉", "Strength · Upper Body"),
        ("室内跑步机 · 12 圈", "Treadmill Run · 12 Laps"),
        ("城市绿道晨间节奏跑", "Greenway Tempo Run"),
        ("Move IQ · 午间散步", "Move IQ · Midday Walk"),
        ("陈默 · 演示档案", "Alex Chen · Demo Profile"),
        ("室内跑步", "Treadmill Run"),
        ("户外跑步", "Outdoor Run"),
        ("爬楼机", "Stair Stepper"),
        ("室外网球", "Outdoor Tennis"),
        ("近期负荷平衡 · HRV 稳定", "Balanced load · Stable HRV"),
        ("HRV 与急慢性负荷平衡 · 保持规律作息", "Balanced HRV & load · Keep steady sleep schedule"),
        ("VO2 Max 待户外校准", "VO2 Max Pending"),
        ("● 速度曲线 (km/h)", "● Speed (km/h)"),
        ("夜间深度与 REM 充能", "Deep & REM Sleep"),
        ("日常活动与压力消耗", "Daily Activity & Stress"),
        ("夜间睡眠充能", "Sleep Recharge"),
        ("日间小睡恢复", "Midday Nap"),
        ("日间小睡补充", "Midday Nap"),
        ("运动训练消耗", "Workout Drain"),
        ("静息放松回充", "Rest Recovery"),
        ("高压状态消耗", "High Stress Drain"),
        ("生理波动", "Daily Drift"),
        ("睡眠", "Sleep"),
        ("日间", "Day"),
        ("午间", "Noon"),
        ("计划课表", "Planned Workout"),
        ("佳明运动", "Garmin Activity"),
        ("待执行课表 · 已排入手表日历", "Scheduled on Watch Calendar"),
        ("跑步记录", "Run"),
        ("运动记录", "Activity"),

        // Cached Trend Legends & Stat Labels
        ("● 今日连续心率 (bpm)", "● Today Continuous HR (bpm)"),
        ("● 每日静息心率 (bpm)", "● Daily Resting HR (bpm)"),
        ("● 每日峰值心率 (bpm)", "● Daily Peak HR (bpm)"),
        ("● 每日总消耗 (kcal)", "● Daily Total Burn (kcal)"),
        ("● 运动活跃消耗 (kcal)", "● Active Burn (kcal)"),
        ("● 今日压力采样", "● Today Stress"),
        ("● 每日平均压力", "● Daily Avg Stress"),
        ("● 每日最高压力", "● Daily Max Stress"),
        ("● 体重变化曲线 (kg)", "● Weight Trend (kg)"),
        ("● 每日总步数", "● Daily Steps"),
        ("● 每日目标线", "● Daily Goal"),
        ("● 今日身体电量", "● Today Body Battery"),
        ("● 每日最高电量", "● Daily High Battery"),
        ("● 每日最低电量", "● Daily Low Battery"),
        ("● 睡眠分数 (0–100)", "● Sleep Score (0–100)"),
        ("● 身体年龄趋势", "● Fitness Age Trend"),
        ("● 目标可达成年龄", "● Achievable Target Age"),
        ("● 短期负荷 (7日 Acute)", "● Acute Load (7D)"),
        ("● 长期负荷 (28日 Chronic)", "● Chronic Load (28D)"),
        ("● 每日平均血氧 SpO2 (%)", "● Daily Avg SpO2 (%)"),
        ("● 每日最低血氧 (%)", "● Daily Lowest SpO2 (%)"),
        ("● 每日饮水量 (ml)", "● Daily Hydration (ml)"),
        ("● 饮水目标线 (ml)", "● Hydration Goal (ml)"),
        ("今日均心率", "Today Avg HR"),
        ("周期静息均值", "Avg Resting HR"),
        ("今日峰值", "Today Peak"),
        ("最高静息", "Highest RHR"),
        ("今日最低", "Today Low"),
        ("最低静息", "Lowest RHR"),
        ("采样点数", "Samples"),
        ("有效天数", "Valid Days"),
        ("日均总消耗", "Daily Avg Total"),
        ("单日最高", "Daily High"),
        ("日均运动消耗", "Daily Active Avg"),
        ("周期累计", "Period Total"),
        ("今日均压", "Today Avg Stress"),
        ("周期均压", "Period Avg Stress"),
        ("最高压力", "Highest Stress"),
        ("最低压力", "Lowest Stress"),
        ("采样天数", "Sampled Days"),
        ("周期均值", "Period Avg"),
        ("周期最高", "Period High"),
        ("周期最低", "Period Low"),
        ("区间变化", "Net Change"),
        ("日均步数", "Daily Avg Steps"),
        ("达标天数", "Goal Days"),
        ("周期总步数", "Total Steps"),
        ("今日均值", "Today Avg"),
        ("平均峰值", "Avg High"),
        ("最高充能至", "Highest Charge"),
        ("平均谷值", "Avg Low"),
        ("统计天数", "Tracked Days"),
        ("平均睡眠分", "Avg Sleep Score"),
        ("最佳睡眠分", "Best Sleep Score"),
        ("最低睡眠分", "Lowest Score"),
        ("记录晚数", "Tracked Nights"),
        ("最高记录", "Highest"),
        ("最佳记录", "Best"),
        ("平均短期负荷", "Avg Acute Load"),
        ("峰值短期负荷", "Peak Acute Load"),
        ("平均长期负荷", "Avg Chronic Load"),
        ("当前负荷比", "Current ACWR"),
        ("周期平均血氧", "Period Avg SpO2"),
        ("最高日均", "Highest Avg"),
        ("最低日均", "Lowest Avg"),
        ("睡眠呼吸均值", "Sleep Resp Avg"),
        ("日均饮水", "Daily Avg Intake"),
        ("今日汗液估算", "Est. Sweat Loss"),

        // Personal Records & Notes
        ("单日最高步数", "Most Steps in a Day"),
        ("一周最大步数", "Most Steps in a Week"),
        ("一个月最大步数", "Most Steps in a Month"),
        ("最长连续达标天数", "Longest Streak"),
        ("当前目标完成情况", "Current Streak"),
        ("最快 1 公里", "Fastest 1K"),
        ("最快 1 英里", "Fastest 1 Mile"),
        ("最快 5K", "Fastest 5K"),
        ("最快 10K", "Fastest 10K"),
        ("最快半程马拉松", "Half Marathon PB"),
        ("最快全程马拉松", "Marathon PB"),
        ("最远跑步距离", "Longest Run"),
        ("单次最远跑步", "Longest Run"),
        ("最远骑行距离", "Longest Ride"),
        ("单次最远骑行", "Longest Ride"),
        ("最大单次爬升", "Biggest Climb"),
        ("最快 40 公里骑行", "Fastest 40K Ride"),
        ("最大 20 分钟功率", "Max 20m Power"),
        ("单次最远游泳", "Longest Swim"),
        ("最快 100 米游泳", "Fastest 100m Swim"),
        ("最快 400 米游泳", "Fastest 400m Swim"),
        ("最快 750 米游泳", "Fastest 750m Swim"),
        ("最快 1000 米游泳", "Fastest 1000m Swim"),
        ("最快 1500 米游泳", "Fastest 1500m Swim"),
        ("最大单组力量重量", "Max Set Weight"),
        ("卧推最大重量", "Max Bench Press"),
        ("深蹲最大重量", "Max Squat"),
        ("硬拉最大重量", "Max Deadlift"),
        ("游泳最佳纪录", "Swim PB"),
        ("力量最大负重", "Max Lift"),
        ("历史最佳", "All-Time"),
        ("跑步配速纪录", "Pace PB"),
        ("跑步竞速纪录", "Race PB"),
        ("跑步耐力纪录", "Endurance PB"),
        ("半马纪录", "Half PB"),
        ("全马纪录", "Marathon PB"),
        ("跑步耐力里程碑", "Distance PB"),
        ("骑行里程碑", "Distance PB"),
        ("海拔爬升纪录", "Elevation PB"),
        ("40K 骑行计时", "40K Time Trial"),
        ("FTP 功率峰值", "20m FTP Peak"),
        ("泳池耐力纪录", "Pool Distance PB"),
        ("100m 冲刺", "100m Sprint"),
        ("400m 自由泳", "400m Freestyle"),
        ("750m 计时", "750m Time"),
        ("1000m 计时", "1000m Time"),
        ("1500m 计时", "1500m Time"),
        ("力量 1RM 纪录", "1RM Record"),
        ("游泳纪录", "Swim Record"),
        ("力量纪录", "Strength PB"),
        ("步数巅峰", "Step Peak"),
        ("单日步数巅峰", "Daily Step Peak"),
        ("自然周累计巅峰", "Weekly Step Peak"),
        ("自然月累计巅峰", "Monthly Step Peak"),
        ("历史最长连胜", "All-Time Streak"),
        ("当前连续达标", "Active Streak"),
        ("连续达标", "Goal Streak"),
        ("当前连胜", "Active Streak"),

        // Exercises (matching GarminFormatter.chineseExerciseName)
        ("杠铃卧推", "Barbell Bench Press"),
        ("上斜卧推", "Incline Bench Press"),
        ("哑铃卧推", "Dumbbell Bench Press"),
        ("上斜哑铃卧推", "Incline Dumbbell Press"),
        ("引体向上", "Pull-Up"),
        ("反手引体向上", "Chin-Up"),
        ("高位下拉", "Lat Pulldown"),
        ("杠铃划船", "Barbell Row"),
        ("坐姿划船", "Seated Row"),
        ("俯身划船", "Bent-Over Row"),
        ("坐姿推肩", "Overhead Shoulder Press"),
        ("哑铃肩推", "Dumbbell Shoulder Press"),
        ("站姿推举", "Overhead Press"),
        ("侧平举", "Lateral Raise"),
        ("哑铃侧平举", "Lateral Raise"),
        ("杠铃深蹲", "Barbell Squat"),
        ("深蹲", "Squat"),
        ("罗马尼亚硬拉", "Romanian Deadlift"),
        ("传统硬拉", "Deadlift"),
        ("硬拉", "Deadlift"),
        ("器械腿举", "Leg Press"),
        ("倒蹬腿举", "Leg Press"),
        ("弓步蹲", "Lunge"),
        ("保加利亚分腿蹲", "Bulgarian Split Squat"),
        ("哑铃弯举", "Dumbbell Curl"),
        ("二头弯举", "Bicep Curl"),
        ("三头臂屈伸", "Tricep Extension"),
        ("绳索下压", "Tricep Pushdown"),
        ("双杠臂屈伸", "Parallel Bar Dip"),
        ("悬垂举腿", "Hanging Leg Raise"),
        ("平板支撑", "Plank"),
        ("卷腹", "Crunch"),
        ("站姿提踵", "Standing Calf Raise"),
        ("俯卧撑", "Push-Up"),
        ("自由力量动作", "Strength Exercise"),

        // Weather
        ("晴朗", "Clear"),
        ("多云", "Partly Cloudy"),
        ("阴天", "Overcast"),
        ("小雨", "Light Rain"),
        ("阵雨", "Showers"),
        ("微风", "Breezy"),
    ]

    private static let zhToEn: [String: String] = Dictionary(
        exactPairs.map { ($0.zh, $0.en) },
        uniquingKeysWith: { first, _ in first }
    )

    private static let enToZh: [String: String] = Dictionary(
        exactPairs.map { ($0.en, $0.zh) },
        uniquingKeysWith: { first, _ in first }
    )

    /// Translates known telemetry status tokens, titles, date phrases, and units dynamically into the active language.
    static func localize(_ raw: String, language: CarbonLanguage = CarbonLanguageController.current) -> String {
        guard !raw.isEmpty else { return raw }
        if language == .en {
            if let exact = zhToEn[raw] { return exact }
            var out = raw
            // Translate Chinese month/day patterns like "12月29日" -> "Dec 29"
            out = replaceChineseMonthDay(in: out)
            let replacements: [(String, String)] = [
                ("更新于 ", "Updated "),
                ("基线 ", "Baseline "),
                ("近期训练负荷/恢复需求增加 · 建议多睡 ", "Higher load/recovery need · +"),
                ("日间小睡/近期恢复充沛 · 今晚需求减少 ", "Well recovered / nap · -"),
                ("抗阻消耗 ", "Burn "),
                (" · 容量 ", " · Vol "),
                ("热身 ", "Warmup "),
                ("冷身 ", "Cooldown "),
                ("+ 休 ", "+ Rest "),
                ("睡眠充能", "Overnight Sleep"),
                ("午休小睡", "Midday Nap"),
                ("晨跑消耗", "Morning Run"),
                ("力量训练消耗", "Strength Drain"),
                ("日间活动", "Daily Activity"),
                ("有氧 TE", "Aerobic TE"),
                ("无氧 TE", "Anaerobic TE"),
                ("动作识别 ", "Auto-Sets "),
                ("自动识别事件", "Auto-detected"),
                (" 采样点", " samples"),
                ("做功 ", "Work "),
                ("休息 ", "Rest "),
                ("负重 ", "Load "),
                ("● 心率 ", "● HR "),
                ("● 腕部功率 ", "● Power "),
                ("静息基础代谢", "Resting BMR"),
                ("今日总计", "Today Total"),
                ("身体年龄 ", "Fitness Age "),
                ("实际年龄", "Actual Age"),
                ("目标 ", "Goal "),
                ("静息 ", "RHR "),
                ("最高 ", "High "),
                ("总计 ", "Total "),
                ("运动 ", "Active "),
                ("均压 ", "Avg Stress "),
                ("峰值 ", "High "),
                ("谷值 ", "Low "),
                ("短期 ", "Acute "),
                ("长期 ", "Chronic "),
                ("血氧 ", "SpO2 "),
                ("呼吸 ", "Resp "),
                ("次/分", "brpm"),
                ("共 ", ""),
                (" 圈", " laps"),
                (" 组动作识别", " auto-sets"),
                (" 组", " sets"),
                (" 次", " reps"),
                (" 步", " steps"),
                (" 天", " days"),
                (" 晚", " nights"),
                (" 岁", " yrs"),
                (" 分", " pts"),
                (" 分钟", " min"),
                (" 层", " flrs"),
                (" 点", " pts"),
                (" 段", " segs"),
                ("电量 ", "BB "),
                ("待恢复", "recovery"),
                ("昨晚", "Last Night"),
                ("上次", "Prev"),
                ("今日", "Today"),
                ("今天", "Today"),
                ("昨天", "Yesterday"),
                ("本周", "This Wk"),
                ("周四", "Thu"), ("周三", "Wed"), ("周二", "Tue"), ("周一", "Mon"),
                ("周五", "Fri"), ("周六", "Sat"), ("周日", "Sun"),
            ]
            for (k, v) in replacements where out.contains(k) {
                out = out.replacingOccurrences(of: k, with: v)
            }
            return out
        } else {
            if let exact = enToZh[raw] { return exact }
            return raw
        }
    }

    private static let englishMonths = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

    private static func replaceChineseMonthDay(in text: String) -> String {
        let pattern = #"(\d{1,2})月(\d{1,2})日"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
        var result = text
        let matches = regex.matches(in: text, range: nsRange).reversed()
        for match in matches where match.numberOfRanges == 3 {
            guard let mRange = Range(match.range(at: 1), in: result),
                  let dRange = Range(match.range(at: 2), in: result),
                  let fullRange = Range(match.range(at: 0), in: result),
                  let m = Int(result[mRange]), (1...12).contains(m),
                  let d = Int(result[dRange])
            else { continue }
            result.replaceSubrange(fullRange, with: "\(englishMonths[m - 1]) \(d)")
        }
        return result
    }
}
