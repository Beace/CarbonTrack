use crate::models::*;
use chrono::{Datelike, Duration, Local, NaiveDate};

pub fn compute_readiness(
    sleep_score: i32,
    recent_sleep_scores: &[i32],
    body_battery_score: i32,
    hrv_last_night_ms: i32,
    hrv_baseline_low: Option<i32>,
    hrv_baseline_high: Option<i32>,
    hrv_status_label: &str,
    acwr: f64,
    seven_day_load: i32,
    average_stress: i32,
    native_score: Option<i32>,
) -> ReadinessTelemetry {
    let sleep_norm = if sleep_score > 0 {
        sleep_score.clamp(15, 100)
    } else {
        74
    };
    let sleep_status = match sleep_norm {
        85..=100 => "优质",
        70..=84 => "良好",
        55..=69 => "一般",
        _ => "欠佳",
    };

    let recovery_norm = ((body_battery_score.max(20) as f64) * 0.85 + 15.0)
        .round()
        .clamp(15.0, 100.0) as i32;
    let recovery_status = if recovery_norm >= 72 {
        "充沛"
    } else if recovery_norm >= 48 {
        "恢复中"
    } else {
        "疲劳"
    };

    let hrv_norm = if hrv_last_night_ms <= 0 {
        75
    } else if let (Some(lo), Some(hi)) = (hrv_baseline_low, hrv_baseline_high) {
        if hi > lo && lo > 0 {
            let mid = (lo + hi) as f64 * 0.5;
            if hrv_last_night_ms >= lo && hrv_last_night_ms <= hi + 6 {
                let bonus = (((hrv_last_night_ms as f64 - mid) / ((hi - lo).max(4) as f64)) * 14.0)
                    .round() as i32;
                (84 + bonus.min(12)).clamp(74, 98)
            } else if hrv_last_night_ms < lo {
                (68 - (lo - hrv_last_night_ms) * 4).clamp(25, 98)
            } else {
                82
            }
        } else {
            84
        }
    } else if hrv_status_label.contains("平衡") || hrv_status_label.to_lowercase().contains("balanced") {
        84
    } else {
        58
    };

    let acwr_norm = if seven_day_load <= 0 {
        78
    } else if (0.80..=1.25).contains(&acwr) {
        90
    } else if (0.60..0.80).contains(&acwr) || (1.25..=1.45).contains(&acwr) {
        72
    } else if acwr > 1.45 {
        44
    } else {
        66
    };
    let acwr_status = if (0.80..=1.30).contains(&acwr) {
        "最佳通道"
    } else if acwr > 1.30 {
        "偏高"
    } else {
        "偏低"
    };

    let valid_hist: Vec<i32> = recent_sleep_scores.iter().copied().filter(|&s| s > 0).collect();
    let sleep_hist_norm = if valid_hist.is_empty() {
        sleep_norm
    } else {
        ((valid_hist.iter().sum::<i32>() as f64) / (valid_hist.len() as f64))
            .round()
            .clamp(20.0, 100.0) as i32
    };
    let sleep_hist_status = if sleep_hist_norm >= 78 {
        "充足"
    } else if sleep_hist_norm >= 62 {
        "轻度欠债"
    } else {
        "睡眠债"
    };

    let stress_norm = if average_stress > 0 {
        (102 - ((average_stress as f64) * 1.15).round() as i32).clamp(20, 98)
    } else {
        78
    };
    let stress_status = if average_stress <= 28 {
        "平稳"
    } else if average_stress <= 45 {
        "中等"
    } else {
        "偏高"
    };

    let weighted = (sleep_norm as f64) * 0.22
        + (recovery_norm as f64) * 0.20
        + (hrv_norm as f64) * 0.22
        + (acwr_norm as f64) * 0.16
        + (sleep_hist_norm as f64) * 0.10
        + (stress_norm as f64) * 0.10;
    let final_score = native_score.unwrap_or_else(|| weighted.round() as i32).clamp(1, 100);

    let (tier_label, headline_advice) = match final_score {
        82..=100 => (
            "巅峰就绪",
            "自主神经与睡眠恢复极佳，今日适合安排阈值跑、间歇冲刺或大重量力量突破。",
        ),
        65..=81 => (
            "准备充分",
            "HRV 与急慢性负荷处于平衡区间，适合正常推进有氧耐力或常规抗阻训练课表。",
        ),
        45..=64 => (
            "适度训练",
            "身体仍有一定累积疲劳，建议以 Z2 轻松跑、核心激活或动作技术练习为主。",
        ),
        _ => (
            "建议恢复",
            "恢复指标偏低或近期负荷偏高，建议主动休息、泡沫轴拉伸与提前补眠。",
        ),
    };

    if native_score.is_none() && sleep_score <= 0 && hrv_last_night_ms <= 0 {
        return ReadinessTelemetry {
            score: 0,
            has_score: false,
            source_label: "缺少数据".into(),
            sleep_history_nights: valid_hist.len() as i32,
            tier_label: "暂不评分".into(),
            headline_advice: "昨晚睡眠与夜间 HRV 尚未同步，暂不给出准备度评分；其余已同步生理指标可正常查看。".into(),
            is_synthesized_for_fr255: true,
            factors: vec![
                ReadinessFactor {
                    id: "sleep".into(),
                    label: "昨晚睡眠".into(),
                    value_text: "--".into(),
                    status_text: "未同步".into(),
                    score: 0,
                },
                ReadinessFactor {
                    id: "hrv".into(),
                    label: "夜间 HRV".into(),
                    value_text: "-- ms".into(),
                    status_text: "未同步".into(),
                    score: 0,
                },
                ReadinessFactor {
                    id: "bb".into(),
                    label: "电量与恢复".into(),
                    value_text: if body_battery_score > 0 { format!("{body_battery_score}/100") } else { "--".into() },
                    status_text: if body_battery_score > 0 { recovery_status.into() } else { "未同步".into() },
                    score: if body_battery_score > 0 { recovery_norm } else { 0 },
                },
                ReadinessFactor {
                    id: "acwr".into(),
                    label: "急慢性负荷".into(),
                    value_text: if seven_day_load > 0 { format!("{acwr:.2}") } else { "--".into() },
                    status_text: if seven_day_load > 0 { acwr_status.into() } else { "未同步".into() },
                    score: if seven_day_load > 0 { acwr_norm } else { 0 },
                },
                ReadinessFactor {
                    id: "hist".into(),
                    label: "睡眠历史".into(),
                    value_text: if !valid_hist.is_empty() { format!("{sleep_hist_norm} 分") } else { "--".into() },
                    status_text: if !valid_hist.is_empty() { format!("近{}晚", valid_hist.len()) } else { "未同步".into() },
                    score: if !valid_hist.is_empty() { sleep_hist_norm } else { 0 },
                },
                ReadinessFactor {
                    id: "stress".into(),
                    label: "日间压力".into(),
                    value_text: if average_stress > 0 { format!("{average_stress}") } else { "--".into() },
                    status_text: if average_stress > 0 { stress_status.into() } else { "未同步".into() },
                    score: if average_stress > 0 { stress_norm } else { 0 },
                },
            ],
        };
    }

    let source_label = if native_score.is_some() {
        "设备同步".to_string()
    } else if valid_hist.len() >= 2 {
        format!("本地估算 · 覆盖近 {} 晚", valid_hist.len())
    } else if sleep_score > 0 || hrv_last_night_ms > 0 {
        "本地估算 · 当晚样本".to_string()
    } else {
        "本地估算".to_string()
    };

    ReadinessTelemetry {
        score: final_score,
        has_score: true,
        source_label,
        sleep_history_nights: valid_hist.len() as i32,
        tier_label: tier_label.to_string(),
        headline_advice: headline_advice.to_string(),
        is_synthesized_for_fr255: native_score.is_none(),
        factors: vec![
            ReadinessFactor {
                id: "sleep".into(),
                label: "昨晚睡眠".into(),
                value_text: if sleep_score > 0 {
                    format!("{sleep_score} 分")
                } else {
                    "--".into()
                },
                status_text: if sleep_score > 0 { sleep_status.into() } else { "未同步".into() },
                score: if sleep_score > 0 { sleep_norm } else { 0 },
            },
            ReadinessFactor {
                id: "hrv".into(),
                label: "夜间 HRV".into(),
                value_text: if hrv_last_night_ms > 0 {
                    format!("{hrv_last_night_ms} ms")
                } else {
                    "-- ms".into()
                },
                status_text: if hrv_last_night_ms > 0 { hrv_status_label.into() } else { "未同步".into() },
                score: if hrv_last_night_ms > 0 { hrv_norm } else { 0 },
            },
            ReadinessFactor {
                id: "bb".into(),
                label: "电量与恢复".into(),
                value_text: if body_battery_score > 0 { format!("{body_battery_score}/100") } else { "--".into() },
                status_text: if body_battery_score > 0 { recovery_status.into() } else { "未同步".into() },
                score: if body_battery_score > 0 { recovery_norm } else { 0 },
            },
            ReadinessFactor {
                id: "acwr".into(),
                label: "急慢性负荷".into(),
                value_text: if seven_day_load > 0 { format!("{acwr:.2}") } else { "--".into() },
                status_text: if seven_day_load > 0 { acwr_status.into() } else { "未同步".into() },
                score: if seven_day_load > 0 { acwr_norm } else { 0 },
            },
            ReadinessFactor {
                id: "hist".into(),
                label: "睡眠历史".into(),
                value_text: if !valid_hist.is_empty() { format!("{sleep_hist_norm} 分") } else { "--".into() },
                status_text: if valid_hist.len() >= 2 { format!("近{}晚", valid_hist.len()) } else if !valid_hist.is_empty() { sleep_hist_status.into() } else { "未同步".into() },
                score: if !valid_hist.is_empty() { sleep_hist_norm } else { 0 },
            },
            ReadinessFactor {
                id: "stress".into(),
                label: "日间压力".into(),
                value_text: if average_stress > 0 { format!("{average_stress}") } else { "--".into() },
                status_text: if average_stress > 0 { stress_status.into() } else { "未同步".into() },
                score: if average_stress > 0 { stress_norm } else { 0 },
            },
        ],
    }
}

/// Authoritative Garmin Connect (`Exercises.json`) primary & secondary muscle mapping.
/// Unrecognized / `UNKNOWN` sets return empty slices — never fabricate muscles.
fn garmin_muscles_for_token(raw_token: &str) -> (&'static [&'static str], &'static [&'static str]) {
    let trimmed = raw_token.trim();
    if trimmed.is_empty() {
        return (&[], &[]);
    }
    let upper = trimmed.to_uppercase();
    let first = upper
        .split(|c: char| c.is_whitespace() || c == ',' || c == ';')
        .next()
        .unwrap_or(upper.as_str());

    if matches!(
        first,
        "UNKNOWN" | "REST" | "NONE" | "STRENGTH"
    ) || upper == "未知"
        || upper == "自由抗阻动作"
    {
        return (&[], &[]);
    }

    // 1. Exact official Garmin Connect `Exercises.json` category table (all 47 categories)
    match first {
        "BENCH_PRESS" => return (&["chest"], &["shoulders", "triceps"]),
        "PUSH_UP" => return (&["chest"], &["core", "shoulders", "triceps"]),
        "FLYE" => return (&["chest"], &["shoulders"]),
        "ROW" => return (&["back"], &["biceps", "lowerBack", "shoulders"]),
        "PULL_UP" => return (&["back"], &["biceps", "forearms", "shoulders"]),
        "SHRUG" => return (&["back"], &["shoulders"]),
        "SHOULDER_PRESS" => return (&["shoulders"], &["chest", "triceps", "back"]),
        "LATERAL_RAISE" => return (&["shoulders"], &["back"]),
        "SHOULDER_STABILITY" | "BATTLE_ROPE" => return (&["shoulders"], &[]),
        "SQUAT" | "LUNGE" => return (&["quads", "glutes"], &["hamstrings"]),
        "DEADLIFT" => return (&["hamstrings", "lowerBack"], &["back", "forearms", "quads", "glutes"]),
        "HYPEREXTENSION" => return (&["lowerBack"], &["glutes", "hamstrings"]),
        "HIP_RAISE" => return (&["glutes"], &["hamstrings"]),
        "HIP_STABILITY" => return (&["glutes", "quads"], &[]),
        "HIP_SWING" => return (&["quads", "shoulders"], &["glutes", "hamstrings", "calves"]),
        "LEG_CURL" => return (&["hamstrings"], &[]),
        "CALF_RAISE" => return (&["calves"], &[]),
        "CURL" => return (&["biceps"], &["forearms"]),
        "TRICEPS_EXTENSION" => return (&["triceps"], &[]),
        "CARRY" => return (&["forearms"], &[]),
        "CRUNCH" | "CHOP" => return (&["core"], &[]),
        "CORE" => return (&["core"], &["glutes"]),
        "PLANK" => return (&["core"], &["shoulders"]),
        "SIT_UP" => return (&["core"], &["glutes"]),
        "LEG_RAISE" => return (&["core", "glutes"], &["quads"]),
        "SLEDGE_HAMMER" => return (&["core", "back", "forearms"], &["biceps", "triceps", "shoulders"]),
        "TIRE" => return (
            &["biceps", "glutes", "hamstrings", "quads"],
            &["core", "chest", "back", "lowerBack", "shoulders", "triceps"],
        ),
        "ELLIPTICAL" => return (&["quads", "glutes", "hamstrings", "calves"], &["shoulders", "triceps"]),
        "FLOOR_CLIMB" | "STAIR_STEPPER" => return (&["quads", "glutes", "hamstrings", "calves"], &[]),
        "INDOOR_BIKE" => return (&["quads"], &["hamstrings", "glutes", "calves"]),
        "LADDER" | "RUN" | "RUN_INDOOR" => return (&["quads", "glutes", "hamstrings", "calves"], &["core"]),
        "CARDIO" | "BIKE_OUTDOOR" | "WARM_UP" => return (&[], &[]),
        _ => {}
    }

    // 2. Specific exercise-name or localized fallback (container categories / demo fixtures)
    if upper.contains("BENCH") || upper.contains("CHEST_PRESS") || upper.contains("卧推") {
        (&["chest"], &["shoulders", "triceps"])
    } else if upper.contains("PUSH_UP") || upper.contains("俯卧撑") {
        (&["chest"], &["core", "shoulders", "triceps"])
    } else if upper.contains("FLY") || upper.contains("PEC_DECK") || upper.contains("夹胸") {
        (&["chest"], &["shoulders"])
    } else if upper.contains("DIP") || upper.contains("双杠臂屈伸") {
        (&["triceps", "chest"], &["shoulders"])
    } else if upper.contains("LAT_PULLDOWN")
        || upper.contains("PULL_UP")
        || upper.contains("CHIN")
        || upper.contains("引体")
        || upper.contains("下拉")
    {
        (&["back"], &["biceps", "forearms", "shoulders"])
    } else if upper.contains("ROW") || upper.contains("划船") {
        (&["back"], &["biceps", "lowerBack", "shoulders"])
    } else if upper.contains("SHRUG") || upper.contains("耸肩") {
        (&["back"], &["shoulders"])
    } else if upper.contains("SHOULDER_PRESS")
        || upper.contains("OVERHEAD")
        || upper.contains("肩推")
        || upper.contains("推举")
    {
        (&["shoulders"], &["chest", "triceps", "back"])
    } else if upper.contains("LATERAL") || upper.contains("FRONT_RAISE") || upper.contains("平举") {
        (&["shoulders"], &["back"])
    } else if upper.contains("DEADLIFT") || upper.contains("硬拉") {
        (&["hamstrings", "lowerBack"], &["back", "forearms", "quads", "glutes"])
    } else if upper.contains("HYPEREXTENSION")
        || upper.contains("BACK_EXTENSION")
        || upper.contains("山羊挺身")
    {
        (&["lowerBack"], &["glutes", "hamstrings"])
    } else if upper.contains("LEG_CURL") || upper.contains("CURL_LEG") || upper.contains("腿弯举") {
        (&["hamstrings"], &[])
    } else if upper.contains("SQUAT")
        || upper.contains("LEG_PRESS")
        || upper.contains("LUNGE")
        || upper.contains("深蹲")
        || upper.contains("腿举")
        || upper.contains("弓步")
    {
        (&["quads", "glutes"], &["hamstrings"])
    } else if upper.contains("HIP_THRUST")
        || upper.contains("HIP_RAISE")
        || upper.contains("GLUTE")
        || upper.contains("臀桥")
        || upper.contains("臀推")
    {
        (&["glutes"], &["hamstrings"])
    } else if upper.contains("CALF") || upper.contains("提踵") {
        (&["calves"], &[])
    } else if upper.contains("TRICEP") || upper.contains("三头") || upper.contains("臂屈伸") {
        (&["triceps"], &[])
    } else if upper.contains("CURL") || upper.contains("BICEP") || upper.contains("弯举") {
        (&["biceps"], &["forearms"])
    } else if upper.contains("FOREARM") || upper.contains("WRIST") || upper.contains("CARRY") || upper.contains("前臂") {
        (&["forearms"], &[])
    } else if upper.contains("PLANK") || upper.contains("平板") {
        (&["core"], &["shoulders"])
    } else if upper.contains("SIT_UP") || upper.contains("仰卧起坐") {
        (&["core"], &["glutes"])
    } else if upper.contains("LEG_RAISE") || upper.contains("抬腿") {
        (&["core", "glutes"], &["quads"])
    } else if upper.contains("CRUNCH")
        || upper.contains("ABS")
        || upper.contains("CORE")
        || upper.contains("卷腹")
        || upper.contains("腹肌")
    {
        (&["core"], &[])
    } else if upper.contains("CLEAN")
        || upper.contains("SNATCH")
        || upper.contains("THRUSTER")
        || upper.contains("BURPEE")
    {
        (&["quads", "glutes", "shoulders"], &["hamstrings", "lowerBack", "core"])
    } else {
        (&[], &[])
    }
}

pub fn compute_muscle_activations(tokens_and_reps: &[(String, i32)]) -> Vec<MuscleActivation> {
    use std::collections::{HashMap, HashSet};

    const CANONICAL_ORDER: [&str; 12] = [
        "chest",
        "shoulders",
        "back",
        "lowerBack",
        "biceps",
        "triceps",
        "forearms",
        "core",
        "glutes",
        "quads",
        "hamstrings",
        "calves",
    ];

    let mut primary_sets: HashMap<&'static str, i32> = HashMap::new();
    let mut secondary_sets: HashMap<&'static str, i32> = HashMap::new();
    let mut total_sets: HashMap<&'static str, i32> = HashMap::new();
    let mut reps_map: HashMap<&'static str, i32> = HashMap::new();

    for (raw_token, reps) in tokens_and_reps {
        let (primaries, secondaries) = garmin_muscles_for_token(raw_token);
        if primaries.is_empty() && secondaries.is_empty() {
            continue;
        }
        let r = (*reps).max(1);
        let mut seen_primary: HashSet<&'static str> = HashSet::new();
        for &grp in primaries {
            if seen_primary.insert(grp) {
                *primary_sets.entry(grp).or_insert(0) += 1;
                *total_sets.entry(grp).or_insert(0) += 1;
                *reps_map.entry(grp).or_insert(0) += r;
            }
        }
        let mut seen_secondary: HashSet<&'static str> = HashSet::new();
        for &grp in secondaries {
            if !seen_primary.contains(grp) && seen_secondary.insert(grp) {
                *secondary_sets.entry(grp).or_insert(0) += 1;
                *total_sets.entry(grp).or_insert(0) += 1;
                *reps_map.entry(grp).or_insert(0) += r;
            }
        }
    }

    let max_primary = primary_sets.values().copied().max().unwrap_or(1).max(1) as f64;
    let max_secondary = secondary_sets.values().copied().max().unwrap_or(1).max(1) as f64;

    let mut out: Vec<MuscleActivation> = total_sets
        .into_iter()
        .filter(|(_, sets)| *sets > 0)
        .map(|(grp, sets)| {
            let p_sets = *primary_sets.get(grp).unwrap_or(&0);
            let s_sets = *secondary_sets.get(grp).unwrap_or(&0);
            let is_primary = p_sets > 0;
            let intensity = if is_primary {
                (0.72 + 0.28 * ((p_sets as f64) / max_primary)).clamp(0.72, 1.0)
            } else {
                (0.34 + 0.20 * ((s_sets as f64) / max_secondary)).clamp(0.34, 0.54)
            };
            MuscleActivation {
                group: grp.to_string(),
                intensity,
                sets_count: sets,
                reps_count: *reps_map.get(grp).unwrap_or(&0),
                is_primary,
            }
        })
        .collect();

    let rank = |g: &str| CANONICAL_ORDER.iter().position(|&c| c == g).unwrap_or(99);
    out.sort_by(|a, b| {
        b.is_primary
            .cmp(&a.is_primary)
            .then_with(|| b.sets_count.cmp(&a.sets_count))
            .then_with(|| b.reps_count.cmp(&a.reps_count))
            .then_with(|| rank(&a.group).cmp(&rank(&b.group)))
    });
    out
}

pub fn normalized_activity_title(raw_title: &str, sport_type_key: &str) -> String {
    let trimmed = raw_title.trim();
    let dsw_generic = [
        "基础训练",
        "基础",
        "Base",
        "恢复训练",
        "Recovery",
        "节奏训练",
        "Tempo",
        "阈值训练",
        "Threshold",
        "无氧训练",
        "Anaerobic",
        "冲刺训练",
        "Sprint",
        "最大摄氧量",
        "VO2 Max",
    ];
    if sport_type_key == "treadmill_running" {
        if trimmed.is_empty() || trimmed == "基础训练" || trimmed == "基础" || trimmed.eq_ignore_ascii_case("base") || trimmed.eq_ignore_ascii_case("treadmill_running") {
            return "跑步机".to_string();
        }
        if dsw_generic.iter().any(|g| g.eq_ignore_ascii_case(trimmed)) && !trimmed.contains("跑步机") && !trimmed.to_lowercase().contains("treadmill") {
            return format!("跑步机 · {trimmed}");
        }
    }
    if trimmed.is_empty() {
        return match sport_type_key {
            "running" | "street_running" | "track_running" => "户外跑步".into(),
            "trail_running" => "越野跑".into(),
            "treadmill_running" => "跑步机".into(),
            "strength_training" => "力量训练".into(),
            "cycling" | "road_biking" => "户外骑行".into(),
            "indoor_cycling" => "室内骑行".into(),
            "lap_swimming" => "泳池游泳".into(),
            _ => "运动训练".into(),
        };
    }
    trimmed.to_string()
}

pub fn make_demo_snapshot() -> TelemetrySnapshot {
    let now = Local::now();
    let today = now.date_naive();
    let weekday_zh = match today.weekday() {
        chrono::Weekday::Mon => "周一",
        chrono::Weekday::Tue => "周二",
        chrono::Weekday::Wed => "周三",
        chrono::Weekday::Thu => "周四",
        chrono::Weekday::Fri => "周五",
        chrono::Weekday::Sat => "周六",
        chrono::Weekday::Sun => "周日",
    };

    let readiness = compute_readiness(
        93,
        &[88, 91, 93],
        75,
        49,
        Some(44),
        Some(56),
        "平衡",
        1.30,
        598,
        16,
        Some(85),
    );

    let route_points: Vec<RoutePoint> = (0..32)
        .map(|i| {
            let angle = (i as f64) / 31.0 * std::f64::consts::PI * 2.0;
            RoutePoint {
                lat: 30.2485 + angle.sin() * 0.0092 + (angle * 2.0).cos() * 0.0018,
                lon: 120.1452 + angle.cos() * 0.0124,
                speed_mps: 3.35 + (i as f64 * 0.35).sin() * 0.32,
                hr: 142.0 + (i as f64) * 0.95,
                alt: 18.0 + (i as f64 * 0.42).sin() * 7.5,
            }
        })
        .collect();

    let strength_sets = vec![
        StrengthSetItem {
            id: 1,
            set_number_text: "#01".into(),
            raw_category: "BENCH_PRESS".into(),
            exercise_name: "杠铃卧推".into(),
            confidence_text: "94%".into(),
            weight_kg: 75.0,
            reps_count: 12,
            work_seconds: 42,
            rest_seconds: 65,
        },
        StrengthSetItem {
            id: 2,
            set_number_text: "#02".into(),
            raw_category: "BENCH_PRESS".into(),
            exercise_name: "杠铃卧推".into(),
            confidence_text: "93%".into(),
            weight_kg: 80.0,
            reps_count: 10,
            work_seconds: 40,
            rest_seconds: 75,
        },
        StrengthSetItem {
            id: 3,
            set_number_text: "#03".into(),
            raw_category: "LAT_PULLDOWN".into(),
            exercise_name: "高位下拉".into(),
            confidence_text: "91%".into(),
            weight_kg: 62.5,
            reps_count: 12,
            work_seconds: 38,
            rest_seconds: 70,
        },
        StrengthSetItem {
            id: 4,
            set_number_text: "#04".into(),
            raw_category: "ROW".into(),
            exercise_name: "坐姿划船".into(),
            confidence_text: "90%".into(),
            weight_kg: 65.0,
            reps_count: 12,
            work_seconds: 41,
            rest_seconds: 70,
        },
        StrengthSetItem {
            id: 5,
            set_number_text: "#05".into(),
            raw_category: "SHOULDER_PRESS".into(),
            exercise_name: "坐姿哑铃肩推".into(),
            confidence_text: "89%".into(),
            weight_kg: 44.0,
            reps_count: 12,
            work_seconds: 39,
            rest_seconds: 65,
        },
        StrengthSetItem {
            id: 6,
            set_number_text: "#06".into(),
            raw_category: "BICEP_CURL".into(),
            exercise_name: "哑铃交替弯举".into(),
            confidence_text: "92%".into(),
            weight_kg: 28.0,
            reps_count: 14,
            work_seconds: 36,
            rest_seconds: 55,
        },
    ];

    let tokens: Vec<(String, i32)> = strength_sets
        .iter()
        .map(|s| (format!("{} {}", s.raw_category, s.exercise_name), s.reps_count * 5))
        .collect();
    let muscle_activations = compute_muscle_activations(&tokens);

    let d0 = today;
    let d1 = today - Duration::days(1);
    let d2 = today - Duration::days(2);
    let d4 = today - Duration::days(4);

    let activities = vec![
        ActivityItem {
            id: "demo-strength-upper-37s".into(),
            sport_type_key: "strength_training".into(),
            category: "strength".into(),
            detail_kind: "strength".into(),
            title: "力量训练".into(),
            subtitle: "18:01 · 动作识别 37 组".into(),
            date_group_title: format!("昨天 · {}月{}日", d1.month(), d1.day()),
            iso_date: d1.format("%Y-%m-%d").to_string(),
            weekday_text: "周一".into(),
            benefit_badge: "肌肥大抗阻 · Strength".into(),
            aerobic_te: 2.1,
            anaerobic_te: 0.8,
            calories_kcal: 421,
            distance_km: 0.0,
            duration_seconds: 3919,
            duration_text: "65:19".into(),
            avg_pace_text: "--".into(),
            avg_hr: 117,
            max_hr: 152,
            avg_power_w: 0,
            elevation_gain_m: 0,
            floors_climbed: 0,
            cadence_spm: 0,
            gct_ms: 0,
            gear_name: None,
            weather_summary: None,
            metrics: vec![
                ActivityMetricPair { id: "dur".into(), label: "用时".into(), value: "65:19".into(), accent: "neutral".into() },
                ActivityMetricPair { id: "reps".into(), label: "总次数".into(), value: "450 次".into(), accent: "tertiary".into() },
                ActivityMetricPair { id: "vol".into(), label: "总容量".into(), value: "20,784 kg".into(), accent: "secondary".into() },
                ActivityMetricPair { id: "hr".into(), label: "平均心率".into(), value: "117 bpm".into(), accent: "hr".into() },
            ],
            hr_series: vec![98.0, 112.0, 126.0, 108.0, 134.0, 115.0, 141.0, 119.0, 138.0, 110.0, 129.0, 104.0],
            power_series: vec![],
            pace_speed_series: vec![],
            elevation_series: vec![],
            cadence_series: vec![],
            gct_series: vec![],
            route_points: vec![],
            hr_zones: vec![
                HrZoneBucket { zone_label: "Z4".into(), seconds: 280, fraction: 0.08, accent: "tertiary".into() },
                HrZoneBucket { zone_label: "Z3".into(), seconds: 980, fraction: 0.25, accent: "secondary".into() },
                HrZoneBucket { zone_label: "Z2".into(), seconds: 1880, fraction: 0.48, accent: "primary".into() },
                HrZoneBucket { zone_label: "Z1".into(), seconds: 779, fraction: 0.19, accent: "neutral".into() },
            ],
            splits: vec![],
            total_sets: 37,
            total_reps: 450,
            total_volume_kg: 20784.0,
            work_duration_text: "24:18".into(),
            muscle_activations,
            strength_sets,
        },
        ActivityItem {
            id: "demo-treadmill-11k".into(),
            sport_type_key: "treadmill_running".into(),
            category: "run".into(),
            detail_kind: "run".into(),
            title: "跑步机".into(),
            subtitle: "16:51 · 12 圈自动计圈".into(),
            date_group_title: format!("{}月{}日", d2.month(), d2.day()),
            iso_date: d2.format("%Y-%m-%d").to_string(),
            weekday_text: "周日".into(),
            benefit_badge: "阈值耐力 · Threshold".into(),
            aerobic_te: 4.1,
            anaerobic_te: 1.4,
            calories_kcal: 786,
            distance_km: 11.15,
            duration_seconds: 3616,
            duration_text: "60:16".into(),
            avg_pace_text: "5'24\"/km".into(),
            avg_hr: 176,
            max_hr: 189,
            avg_power_w: 353,
            elevation_gain_m: 0,
            floors_climbed: 0,
            cadence_spm: 178,
            gct_ms: 244,
            gear_name: Some("ASICS Novablast 4 · 312 km".into()),
            weather_summary: Some("室内恒温跑台 · 20°C · 湿度 45%".into()),
            metrics: vec![
                ActivityMetricPair { id: "dist".into(), label: "距离".into(), value: "11.15 km".into(), accent: "neutral".into() },
                ActivityMetricPair { id: "dur".into(), label: "用时".into(), value: "60:16".into(), accent: "neutral".into() },
                ActivityMetricPair { id: "pwr".into(), label: "腕部功率".into(), value: "353 W".into(), accent: "primary".into() },
                ActivityMetricPair { id: "hr".into(), label: "平均心率".into(), value: "176 bpm".into(), accent: "hr".into() },
            ],
            hr_series: vec![138.0, 154.0, 166.0, 171.0, 175.0, 177.0, 179.0, 181.0, 183.0, 185.0, 188.0, 184.0],
            power_series: vec![312.0, 334.0, 345.0, 349.0, 352.0, 356.0, 358.0, 360.0, 362.0, 365.0, 371.0, 359.0],
            pace_speed_series: vec![10.4, 10.9, 11.1, 11.2, 11.2, 11.3, 11.3, 11.4, 11.4, 11.5, 11.7, 11.3],
            elevation_series: vec![12.0; 12],
            cadence_series: vec![172.0, 175.0, 177.0, 178.0, 178.0, 179.0, 179.0, 180.0, 180.0, 181.0, 183.0, 179.0],
            gct_series: vec![256.0, 251.0, 248.0, 246.0, 245.0, 244.0, 243.0, 242.0, 242.0, 240.0, 237.0, 242.0],
            route_points: vec![],
            hr_zones: vec![
                HrZoneBucket { zone_label: "Z5".into(), seconds: 640, fraction: 0.18, accent: "hr".into() },
                HrZoneBucket { zone_label: "Z4".into(), seconds: 1840, fraction: 0.51, accent: "tertiary".into() },
                HrZoneBucket { zone_label: "Z3".into(), seconds: 820, fraction: 0.23, accent: "secondary".into() },
                HrZoneBucket { zone_label: "Z2".into(), seconds: 316, fraction: 0.08, accent: "primary".into() },
            ],
            splits: vec![
                LapSplitItem { lap_index: 1, distance_text: "1.00 km".into(), pace_text: "5'38\"".into(), avg_hr: 156, avg_power_text: "332 W".into(), is_fastest: false },
                LapSplitItem { lap_index: 2, distance_text: "1.00 km".into(), pace_text: "5'28\"".into(), avg_hr: 169, avg_power_text: "348 W".into(), is_fastest: false },
                LapSplitItem { lap_index: 3, distance_text: "1.00 km".into(), pace_text: "5'22\"".into(), avg_hr: 176, avg_power_text: "355 W".into(), is_fastest: false },
                LapSplitItem { lap_index: 4, distance_text: "1.00 km".into(), pace_text: "5'16\"".into(), avg_hr: 181, avg_power_text: "364 W".into(), is_fastest: false },
                LapSplitItem { lap_index: 5, distance_text: "1.00 km".into(), pace_text: "5'11\"".into(), avg_hr: 186, avg_power_text: "371 W".into(), is_fastest: true },
            ],
            total_sets: 0,
            total_reps: 0,
            total_volume_kg: 0.0,
            work_duration_text: "60:16".into(),
            muscle_activations: vec![],
            strength_sets: vec![],
        },
        ActivityItem {
            id: "demo-outdoor-tempo-12k".into(),
            sport_type_key: "running".into(),
            category: "run".into(),
            detail_kind: "run".into(),
            title: "城市绿道晨间节奏跑".into(),
            subtitle: "06:42 · GPS 配速/心率双着色轨迹".into(),
            date_group_title: format!("{}月{}日", d4.month(), d4.day()),
            iso_date: d4.format("%Y-%m-%d").to_string(),
            weekday_text: "周五".into(),
            benefit_badge: "节奏训练 · Tempo".into(),
            aerobic_te: 3.8,
            anaerobic_te: 1.6,
            calories_kcal: 742,
            distance_km: 12.0,
            duration_seconds: 3600,
            duration_text: "60:00".into(),
            avg_pace_text: "5'00\"/km".into(),
            avg_hr: 154,
            max_hr: 172,
            avg_power_w: 268,
            elevation_gain_m: 68,
            floors_climbed: 0,
            cadence_spm: 180,
            gct_ms: 242,
            gear_name: Some("ASICS Novablast 4 · 312 km".into()),
            weather_summary: Some("晴朗 8°C (体感 6°C) · 湿度 48% · 风 9 km/h".into()),
            metrics: vec![
                ActivityMetricPair { id: "dist".into(), label: "距离".into(), value: "12.00 km".into(), accent: "neutral".into() },
                ActivityMetricPair { id: "pace".into(), label: "平均配速".into(), value: "5'00\"/km".into(), accent: "secondary".into() },
                ActivityMetricPair { id: "pwr".into(), label: "腕部功率".into(), value: "268 W".into(), accent: "primary".into() },
                ActivityMetricPair { id: "hr".into(), label: "平均心率".into(), value: "154 bpm".into(), accent: "hr".into() },
            ],
            hr_series: vec![128.0, 139.0, 146.0, 151.0, 154.0, 158.0, 161.0, 164.0, 167.0, 171.0, 169.0, 165.0],
            power_series: vec![240.0, 251.0, 258.0, 263.0, 266.0, 271.0, 275.0, 279.0, 284.0, 292.0, 286.0, 274.0],
            pace_speed_series: vec![11.2, 11.7, 12.0, 12.0, 12.2, 12.3, 12.4, 12.2, 12.5, 12.8, 12.5, 12.1],
            elevation_series: vec![18.0, 20.0, 25.0, 28.0, 24.0, 19.0, 22.0, 29.0, 26.0, 21.0, 19.0, 18.0],
            cadence_series: vec![174.0, 176.0, 178.0, 179.0, 180.0, 180.0, 181.0, 182.0, 183.0, 185.0, 182.0, 179.0],
            gct_series: vec![254.0, 250.0, 247.0, 245.0, 243.0, 242.0, 241.0, 240.0, 238.0, 236.0, 239.0, 242.0],
            route_points,
            hr_zones: vec![
                HrZoneBucket { zone_label: "Z5".into(), seconds: 192, fraction: 0.06, accent: "hr".into() },
                HrZoneBucket { zone_label: "Z4".into(), seconds: 1120, fraction: 0.31, accent: "tertiary".into() },
                HrZoneBucket { zone_label: "Z3".into(), seconds: 1758, fraction: 0.49, accent: "secondary".into() },
                HrZoneBucket { zone_label: "Z2".into(), seconds: 530, fraction: 0.14, accent: "primary".into() },
            ],
            splits: vec![
                LapSplitItem { lap_index: 1, distance_text: "3.00 km".into(), pace_text: "5'10\"".into(), avg_hr: 141, avg_power_text: "254 W".into(), is_fastest: false },
                LapSplitItem { lap_index: 2, distance_text: "3.00 km".into(), pace_text: "5'01\"".into(), avg_hr: 152, avg_power_text: "266 W".into(), is_fastest: false },
                LapSplitItem { lap_index: 3, distance_text: "3.00 km".into(), pace_text: "4'56\"".into(), avg_hr: 160, avg_power_text: "274 W".into(), is_fastest: false },
                LapSplitItem { lap_index: 4, distance_text: "3.00 km".into(), pace_text: "4'53\"".into(), avg_hr: 166, avg_power_text: "281 W".into(), is_fastest: true },
            ],
            total_sets: 0,
            total_reps: 0,
            total_volume_kg: 0.0,
            work_duration_text: "60:00".into(),
            muscle_activations: vec![],
            strength_sets: vec![],
        },
    ];

    let hrv_daily: Vec<HrvBaselinePoint> = (0..28)
        .map(|idx| {
            let dt = today - Duration::days(27 - idx);
            let wave = ((idx as f64) * 0.48).sin() * 4.5 + ((idx as f64) * 0.21).cos() * 2.2;
            HrvBaselinePoint {
                date: dt.format("%m/%d").to_string(),
                value: (49.0 + wave).round(),
                baseline_low: 44.0,
                baseline_high: 56.0,
            }
        })
        .collect();

    let calendar_entries = vec![
        CalendarDayEntry {
            id: "cal-1".into(),
            iso_date: d4.format("%Y-%m-%d").to_string(),
            title: "城市绿道晨间节奏跑".into(),
            kind: "run".into(),
            metric_text: "12.0 km · 60:00".into(),
            distance_km: 12.0,
            duration_minutes: 60,
        },
        CalendarDayEntry {
            id: "cal-2".into(),
            iso_date: d2.format("%Y-%m-%d").to_string(),
            title: "跑步机".into(),
            kind: "run".into(),
            metric_text: "11.15 km · 60:16".into(),
            distance_km: 11.15,
            duration_minutes: 60,
        },
        CalendarDayEntry {
            id: "cal-3".into(),
            iso_date: d1.format("%Y-%m-%d").to_string(),
            title: "力量训练".into(),
            kind: "strength".into(),
            metric_text: "37 组 · 20,784 kg".into(),
            distance_km: 0.0,
            duration_minutes: 65,
        },
        CalendarDayEntry {
            id: "cal-4".into(),
            iso_date: (d0 + Duration::days(1)).format("%Y-%m-%d").to_string(),
            title: "阈值巡航间歇 4×1600m".into(),
            kind: "planned".into(),
            metric_text: "智能推荐课表 · 52 min".into(),
            distance_km: 10.0,
            duration_minutes: 52,
        },
    ];

    TelemetrySnapshot {
        schema_version: 4,
        is_demo_data: true,
        is_connected: false,
        region: GarminRegion::China,
        last_updated_iso: now.to_rfc3339(),
        user_initial: "B".into(),
        user_full_name: "Beace · 演示档案".into(),
        user_display_name: None,
        user_avatar_url: None,
        user_level: 4,
        user_points: 215,
        user_current_tier_min_points: 140,
        user_next_level_points: 300,
        device_short_label: "FR255 · 82%".into(),
        device_model_code: "FR255".into(),
        date_header_text: format!("{}月{}日 {}", today.month(), today.day(), weekday_zh),
        short_date_text: format!("{}月{}日", today.month(), today.day()),
        watch_last_sync_time_text: Some("13:23".into()),
        readiness,
        body_battery: BodyBatteryTelemetry {
            current_score: 75,
            highest_score: 91,
            lowest_score: 26,
            status_label: "充沛".into(),
            sleep_charge: 51,
            activity_drain: 25,
            series: vec![40.0, 56.0, 74.0, 91.0, 88.0, 84.0, 80.0, 78.0, 76.0, 75.0],
            events: vec![
                BodyBatteryEvent { id: "e1".into(), time_text: "00:11–08:20".into(), title: "夜间优质睡眠充能".into(), delta_score: 51, category: "SLEEP".into() },
                BodyBatteryEvent { id: "e2".into(), time_text: "09:30–12:00".into(), title: "日间专注工作消耗".into(), delta_score: -14, category: "STRESS".into() },
                BodyBatteryEvent { id: "e3".into(), time_text: "12:40–13:05".into(), title: "午间小憩恢复".into(), delta_score: 6, category: "NAP".into() },
            ],
        },
        training_status: TrainingLoadTelemetry {
            short_status_word: "高效".into(),
            status_label: "高效推进 · 最佳通道".into(),
            acwr: 1.30,
            seven_day_load: 598,
            chronic_load: 443,
            low_aerobic_pct: 34,
            high_aerobic_pct: 52,
            anaerobic_pct: 14,
            is_synced_from_device: true,
        },
        heart_rate: HeartRateTelemetry {
            current_bpm: 64,
            resting_bpm: 53,
            seven_day_resting_avg_bpm: 55,
            peak_bpm: 111,
            min_bpm: 49,
            sample_count: 692,
            latest_sample_time_text: Some("13:22".into()),
            series: vec![56.0, 53.0, 52.0, 54.0, 58.0, 74.0, 86.0, 79.0, 92.0, 111.0, 78.0, 68.0, 64.0],
            last_four_hours_series: vec![68.0, 72.0, 69.0, 75.0, 71.0, 66.0, 74.0, 82.0, 77.0, 89.0, 111.0, 84.0, 70.0, 64.0],
            x_axis_labels: vec!["00:00".into(), "04:00".into(), "08:00".into(), "12:00".into(), "16:00".into(), "20:00".into(), "现在".into()],
        },
        calories: CaloriesTelemetry {
            total_kcal: 1274,
            active_kcal: 89,
            bmr_kcal: 1185,
        },
        stress: StressTelemetry {
            average_score: 16,
            max_score: 62,
            rest_duration_text: "8h19m".into(),
            low_duration_text: "3h42m".into(),
            medium_duration_text: "1h12m".into(),
            high_duration_text: "14m".into(),
            rest_fraction: 0.64,
            low_fraction: 0.24,
            medium_high_fraction: 0.12,
            stress_series: vec![12.0, 11.0, 13.0, 14.0, 18.0, 24.0, 32.0, 21.0, 17.0, 26.0, 19.0, 15.0],
        },
        sleep: SleepTelemetry {
            score: 93,
            total_duration_text: "8时 9分".into(),
            deep_duration_text: "53m".into(),
            light_duration_text: "5h15m".into(),
            rem_duration_text: "2h01m".into(),
            bedtime_text: "00:11".into(),
            wake_time_text: "08:20".into(),
            recommended_duration_text: "7h50m".into(),
            stages: vec![
                SleepStageBlock { id: "s1".into(), kind: "light".into(), weight: 1.3 },
                SleepStageBlock { id: "s2".into(), kind: "deep".into(), weight: 1.1 },
                SleepStageBlock { id: "s3".into(), kind: "light".into(), weight: 1.4 },
                SleepStageBlock { id: "s4".into(), kind: "rem".into(), weight: 1.2 },
                SleepStageBlock { id: "s5".into(), kind: "deep".into(), weight: 1.0 },
                SleepStageBlock { id: "s6".into(), kind: "light".into(), weight: 1.6 },
                SleepStageBlock { id: "s7".into(), kind: "awake".into(), weight: 0.18 },
                SleepStageBlock { id: "s8".into(), kind: "rem".into(), weight: 1.4 },
                SleepStageBlock { id: "s9".into(), kind: "light".into(), weight: 1.2 },
            ],
        },
        hrv: HrvTelemetry {
            last_night_avg_ms: 49,
            status_label: "平衡".into(),
            baseline_low: 44,
            baseline_high: 56,
            baseline_text: "基线 44–56 ms".into(),
            series: hrv_daily.iter().skip(18).map(|p| p.value).collect(),
            daily_points: hrv_daily,
        },
        steps: StepsTelemetry {
            total_steps: 4258,
            daily_goal: 7660,
            distance_km: 3.34,
            floors_climbed: 9,
            intensity_minutes: 42,
            hourly_bars: vec![20, 15, 0, 0, 35, 320, 680, 540, 410, 620, 890, 728],
            recent_week_days: vec![
                StepGoalDay { id: "d1".into(), short_weekday: "三".into(), steps: 8920, goal: 7660, is_today: false },
                StepGoalDay { id: "d2".into(), short_weekday: "四".into(), steps: 8140, goal: 7660, is_today: false },
                StepGoalDay { id: "d3".into(), short_weekday: "五".into(), steps: 9630, goal: 7660, is_today: false },
                StepGoalDay { id: "d4".into(), short_weekday: "六".into(), steps: 6240, goal: 7660, is_today: false },
                StepGoalDay { id: "d5".into(), short_weekday: "日".into(), steps: 14520, goal: 7660, is_today: false },
                StepGoalDay { id: "d6".into(), short_weekday: "一".into(), steps: 6810, goal: 7660, is_today: false },
                StepGoalDay { id: "d7".into(), short_weekday: "二".into(), steps: 4258, goal: 7660, is_today: true },
            ],
        },
        body_composition: BodyCompositionTelemetry {
            weight_kg: 81.7,
            goal_weight_kg: Some(75.0),
            delta_kg: 0.5,
            bmi: 27.3,
            updated_date_text: format!("更新于 {}月{}日", today.month(), today.day()),
        },
        fitness_age: FitnessAgeTelemetry {
            fitness_age: 29.3,
            chronological_age: 32,
            achievable_age: 25.7,
            rhr: 53,
            vigorous_minutes_avg: 48,
            updated_date_text: format!("更新于 {}月{}日", today.month(), today.day()),
        },
        spo2_respiration: Spo2RespirationTelemetry {
            average_spo2: 97,
            lowest_spo2: 94,
            sleep_spo2: 96,
            waking_respiration: 15.1,
            sleep_respiration: 14.2,
            spo2_series: vec![96.0, 97.0, 97.0, 95.0, 96.0, 98.0, 97.0],
            respiration_series: vec![14.0, 13.8, 14.4, 15.1, 15.6, 14.9, 14.5],
        },
        hydration: HydrationTelemetry {
            intake_ml: 1500,
            goal_ml: 2500,
            sweat_loss_ml: 320,
        },
        performance: PerformanceTelemetry {
            vo2_max: 51.0,
            lt_pace_text: "4'28\"/km".into(),
            lt_heart_rate_text: "168 bpm".into(),
            five_k_time: "20:45".into(),
            five_k_pace: "4'09\"/km".into(),
            ten_k_time: "43:18".into(),
            ten_k_pace: "4'19\"/km".into(),
            half_time: "1:36:10".into(),
            half_pace: "4'33\"/km".into(),
            full_time: "3:24:35".into(),
            full_pace: "4'51\"/km".into(),
        },
        weekly_volumes: vec![
            WeeklyVolumeBucket { label: "W-5".into(), distance_km: 26.4, hours: 3.8, load: 412 },
            WeeklyVolumeBucket { label: "W-4".into(), distance_km: 31.2, hours: 4.5, load: 468 },
            WeeklyVolumeBucket { label: "W-3".into(), distance_km: 28.8, hours: 4.1, load: 439 },
            WeeklyVolumeBucket { label: "W-2".into(), distance_km: 35.6, hours: 5.2, load: 524 },
            WeeklyVolumeBucket { label: "上周".into(), distance_km: 38.0, hours: 5.8, load: 562 },
            WeeklyVolumeBucket { label: "本周".into(), distance_km: 23.2, hours: 6.1, load: 598 },
        ],
        activities,
        personal_records: vec![
            PersonalRecordItem { id: "pr-1".into(), category: "跑步".into(), title: "最快 1 公里".into(), value_text: "3:52".into(), detail_text: "配速 3'52\"/km".into(), date_text: "2026-11-09".into(), activity_id: Some("demo-run-1".into()), type_id: 1 },
            PersonalRecordItem { id: "pr-3".into(), category: "跑步".into(), title: "最快 5K".into(), value_text: "20:42".into(), detail_text: "配速 4'08\"/km".into(), date_text: "2026-11-16".into(), activity_id: Some("demo-run-1".into()), type_id: 3 },
            PersonalRecordItem { id: "pr-4".into(), category: "跑步".into(), title: "最快 10K".into(), value_text: "43:09".into(), detail_text: "配速 4'18\"/km".into(), date_text: "2026-12-07".into(), activity_id: Some("demo-run-1".into()), type_id: 4 },
            PersonalRecordItem { id: "pr-5".into(), category: "跑步".into(), title: "最快半程马拉松".into(), value_text: "1:35:48".into(), detail_text: "配速 4'32\"/km".into(), date_text: "2026-10-25".into(), activity_id: None, type_id: 5 },
            PersonalRecordItem { id: "pr-7".into(), category: "跑步".into(), title: "单次最远跑步".into(), value_text: "24.60 km".into(), detail_text: "城市绿道晨间节奏跑".into(), date_text: "2026-11-30".into(), activity_id: Some("demo-run-1".into()), type_id: 7 },
            PersonalRecordItem { id: "pr-12".into(), category: "步数".into(), title: "单日最高步数".into(), value_text: "28,640 步".into(), detail_text: "单日步数巅峰".into(), date_text: "2026-09-19".into(), activity_id: None, type_id: 12 },
            PersonalRecordItem { id: "pr-13".into(), category: "步数".into(), title: "一周最大步数".into(), value_text: "112,480 步".into(), detail_text: "自然周累计巅峰".into(), date_text: "2026-10-18".into(), activity_id: None, type_id: 13 },
            PersonalRecordItem { id: "pr-15".into(), category: "步数".into(), title: "最长连续达标天数".into(), value_text: "21 天".into(), detail_text: "历史最长连胜".into(), date_text: "2026-11-02".into(), activity_id: None, type_id: 15 },
            PersonalRecordItem { id: "pr-16".into(), category: "步数".into(), title: "当前目标完成情况".into(), value_text: "4 天".into(), detail_text: "当前连续达标".into(), date_text: d0.format("%Y-%m-%d").to_string(), activity_id: None, type_id: 16 },
            PersonalRecordItem { id: "pr-23".into(), category: "力量训练".into(), title: "卧推最大重量".into(), value_text: "85.0 kg".into(), detail_text: "力量 1RM 纪录".into(), date_text: d1.format("%Y-%m-%d").to_string(), activity_id: Some("demo-str-1".into()), type_id: 23 },
        ],
        earned_badges: vec![
            EarnedBadgeItem { id: "b1".into(), title: "月度百公里跑者".into(), points: 4, date_text: "2026-12".into(), accent: "primary".into(), earned_count: 2 },
            EarnedBadgeItem { id: "b2".into(), title: "连续 30 天睡眠优质".into(), points: 4, date_text: "2026-12".into(), accent: "sleep".into(), earned_count: 1 },
            EarnedBadgeItem { id: "b3".into(), title: "抗阻容量突破 20 吨".into(), points: 2, date_text: "2026-12".into(), accent: "tertiary".into(), earned_count: 1 },
            EarnedBadgeItem { id: "b4".into(), title: "清晨破晓训练家".into(), points: 2, date_text: "2026-11".into(), accent: "secondary".into(), earned_count: 3 },
        ],
        gear_items: vec![
            GearItem {
                id: "gear-novablast4".into(),
                brand_name: "ASICS".into(),
                model_name: "Novablast 4".into(),
                display_name: "ASICS Novablast 4 碳黑赛道版".into(),
                gear_type: "SHOES".into(),
                total_distance_km: 312.4,
                max_distance_km: 700.0,
                total_activities: 34,
                first_use_date_text: "2026-08-12".into(),
                is_retired: false,
            },
            GearItem {
                id: "gear-metaspeed".into(),
                brand_name: "ASICS".into(),
                model_name: "Metaspeed Sky Paris".into(),
                display_name: "Metaspeed Sky Paris 竞速碳板".into(),
                gear_type: "SHOES".into(),
                total_distance_km: 128.0,
                max_distance_km: 500.0,
                total_activities: 11,
                first_use_date_text: "2026-10-01".into(),
                is_retired: false,
            },
        ],
        structured_workouts: vec![
            StructuredWorkoutItem {
                id: "wk-threshold".into(),
                title: "阈值巡航间歇 4 × 1600m".into(),
                sport: "跑步".into(),
                duration_text: "52 分钟".into(),
                load_estimate: 118,
                summary: "匹配今日准备度 85 分（巅峰就绪），提升乳酸阈值配速与跑姿经济性".into(),
                recommended_for_readiness: true,
                steps_synced: true,
                steps: vec![
                    WorkoutStepItem { id: "st1".into(), phase: "warmup".into(), title: "慢跑热身与动态激活".into(), duration_or_dist: "12:00".into(), target_text: "心率 Z2 (132–148 bpm)".into() },
                    WorkoutStepItem { id: "st2".into(), phase: "interval".into(), title: "4 × 1600m 乳酸阈值巡航".into(), duration_or_dist: "4 × 1.6 km".into(), target_text: "配速 4'25\"–4'32\"/km · 166–173 bpm".into() },
                    WorkoutStepItem { id: "st3".into(), phase: "recovery".into(), title: "组间慢跑恢复".into(), duration_or_dist: "3 × 2:00".into(), target_text: "心率回落至 <140 bpm".into() },
                    WorkoutStepItem { id: "st4".into(), phase: "cooldown".into(), title: "冷身慢跑与小腿拉伸".into(), duration_or_dist: "10:00".into(), target_text: "轻松配速 5'45\"/km".into() },
                ],
            },
            StructuredWorkoutItem {
                id: "wk-z2".into(),
                title: "有氧线粒体基础巡航 60m".into(),
                sport: "跑步".into(),
                duration_text: "60 分钟".into(),
                load_estimate: 84,
                summary: "稳态 Z2 有氧区间心率漂移控制 (<5%)，巩固毛细血管密度".into(),
                recommended_for_readiness: false,
                steps_synced: true,
                steps: vec![
                    WorkoutStepItem { id: "z1".into(), phase: "warmup".into(), title: "渐进提速热身".into(), duration_or_dist: "10:00".into(), target_text: "125–138 bpm".into() },
                    WorkoutStepItem { id: "z2".into(), phase: "interval".into(), title: "稳态有氧巡航".into(), duration_or_dist: "42:00".into(), target_text: "配速 5'15\"–5'28\"/km · 142–154 bpm".into() },
                    WorkoutStepItem { id: "z3".into(), phase: "cooldown".into(), title: "平缓冷身".into(), duration_or_dist: "08:00".into(), target_text: "<135 bpm".into() },
                ],
            },
            StructuredWorkoutItem {
                id: "wk-strength".into(),
                title: "上肢推拉复合抗阻 5×5".into(),
                sport: "力量训练".into(),
                duration_text: "55 分钟".into(),
                load_estimate: 68,
                summary: "卧推 + 引体 + 肩推三大复合动作渐进超负荷".into(),
                recommended_for_readiness: false,
                steps_synced: true,
                steps: vec![
                    WorkoutStepItem { id: "p1".into(), phase: "warmup".into(), title: "肩袖弹力带激活 + 空杆热身".into(), duration_or_dist: "08:00".into(), target_text: "RPE 4".into() },
                    WorkoutStepItem { id: "p2".into(), phase: "interval".into(), title: "杠铃卧推 & 负重引体超级组".into(), duration_or_dist: "5 组 × 6–8 次".into(), target_text: "77.5–82.5 kg · 组休 90s".into() },
                    WorkoutStepItem { id: "p3".into(), phase: "interval".into(), title: "哑铃推举 & 坐姿划船".into(), duration_or_dist: "4 组 × 10–12 次".into(), target_text: "RPE 8 · 控制离心 2s".into() },
                    WorkoutStepItem { id: "p4".into(), phase: "cooldown".into(), title: "胸大肌与背阔肌筋膜放松".into(), duration_or_dist: "07:00".into(), target_text: "呼吸降频".into() },
                ],
            },
        ],
        calendar_entries,
    }
}

pub fn synthesize_demo_trend(
    metric: &str,
    range: &str,
    selected_year: Option<i32>,
    snapshot: &TelemetrySnapshot,
) -> MetricTrendDataset {
    let today = Local::now().date_naive();
    let current_year = today.year();
    let target_year = selected_year.unwrap_or(current_year);
    let is_historical_year = range == "1Y" && selected_year.is_some() && target_year < current_year;

    let (count, step_days): (usize, i64) = match range {
        "1D" => (96, 0),
        "7D" => (7, 1),
        "1M" => (30, 1),
        "3M" => (46, 2),
        "6M" => (60, 3),
        "1Y" => (52, 7),
        _ => (7, 1),
    };

    let end_date = if is_historical_year {
        NaiveDate::from_ymd_opt(target_year, 12, 31).unwrap_or(today)
    } else {
        today
    };

    let (unit, primary_legend, secondary_legend, base, amp): (&str, &str, Option<&str>, f64, f64) = match metric {
        "heartRate" => (
            "bpm",
            if range == "1D" { "连续心率" } else { "静息心率" },
            if range == "1D" { None } else { Some("峰值心率") },
            snapshot.heart_rate.resting_bpm as f64,
            4.2,
        ),
        "bodyBattery" => ("/100", "最高身体电量", Some("最低电量"), snapshot.body_battery.highest_score as f64, 9.0),
        "stress" => ("分", "平均压力", Some("峰值压力"), snapshot.stress.average_score as f64, 6.5),
        "steps" => ("步", "每日步数", Some("步数目标"), snapshot.steps.total_steps.max(6800) as f64, 2900.0),
        "sleep" => ("分", "睡眠分数", None, snapshot.sleep.score as f64, 7.5),
        "calories" => ("kcal", "总消耗千卡", Some("运动千卡"), snapshot.calories.total_kcal.max(1850) as f64, 340.0),
        "weight" => ("kg", "体重 (kg)", None, snapshot.body_composition.weight_kg, 0.9),
        "fitnessAge" => ("岁", "身体年龄", None, snapshot.fitness_age.fitness_age, 0.45),
        "trainingLoad" => ("负荷", "7日短期负荷", Some("长期慢性负荷"), snapshot.training_status.seven_day_load as f64, 85.0),
        "spo2" => ("%", "平均血氧", None, snapshot.spo2_respiration.average_spo2 as f64, 1.4),
        "hydration" => ("ml", "每日饮水", Some("目标饮水"), snapshot.hydration.intake_ml.max(1800) as f64, 480.0),
        "hrv" => ("ms", "夜间 HRV", None, snapshot.hrv.last_night_avg_ms.max(42) as f64, 6.5),
        "runDistance" => ("km", "跑步里程", None, 4.2, 4.2),
        _ => ("", "指标数值", None, 60.0, 8.0),
    };

    let mut points = Vec::with_capacity(count);
    for i in 0..count {
        let phase = (i as f64) * 0.62 + (target_year as f64) * 0.3;
        let wave = phase.sin() * amp + (phase * 0.47).cos() * (amp * 0.45);
        if range == "1D" {
            let tot_mins = (i * 24 * 60) / count.max(1);
            let label = format!("{:02}:{:02}", (tot_mins / 60).min(23), tot_mins % 60);
            let val = match metric {
                "heartRate" => {
                    let idx = i * snapshot.heart_rate.series.len() / count.max(1);
                    snapshot.heart_rate.series.get(idx).copied().unwrap_or(base)
                        + (phase.sin() * 4.5)
                        + ((i as f64 * 0.37).cos() * 2.2)
                }
                "bodyBattery" => (92.0 - (i as f64) * 0.38 + phase.sin() * 2.5).clamp(18.0, 100.0),
                "stress" => (15.0 + ((i as f64 - 28.0).max(0.0)) * 0.32 + phase.sin().abs() * 14.0).clamp(8.0, 82.0),
                _ => (base + wave).max(0.0),
            };
            let rounded = if metric == "weight" || metric == "fitnessAge" {
                (val * 10.0).round() / 10.0
            } else {
                val.round()
            };
            points.push(MetricTrendPoint {
                id: label.clone(),
                date_label: label.clone(),
                primary_value: rounded,
                secondary_value: None,
                goal_value: None,
                summary_text: format!("{label} · {rounded} {unit}"),
                is_missing: false,
            });
        } else {
            let dt = end_date - Duration::days(((count - 1 - i) as i64) * step_days.max(1));
            let label = if range == "1Y" {
                dt.format("%y/%m").to_string()
            } else {
                dt.format("%m/%d").to_string()
            };
            let mut prim = (base + wave).max(1.0);
            if metric == "spo2" {
                prim = prim.clamp(93.0, 99.0);
            } else if metric == "sleep" || metric == "bodyBattery" {
                prim = prim.clamp(45.0, 99.0);
            }
            let rounded = if metric == "weight" || metric == "fitnessAge" || metric == "runDistance" {
                (prim * 10.0).round() / 10.0
            } else {
                prim.round()
            };
            let sec = match metric {
                "heartRate" => Some((rounded + 68.0 + (phase.cos().abs() * 24.0)).round()),
                "bodyBattery" => Some((rounded - 52.0).clamp(12.0, 65.0).round()),
                "stress" => Some((rounded + 36.0 + phase.sin().abs() * 15.0).clamp(25.0, 92.0).round()),
                "steps" => Some(snapshot.steps.daily_goal as f64),
                "calories" => Some((rounded * 0.28).round()),
                "trainingLoad" => Some(snapshot.training_status.chronic_load as f64),
                "hydration" => Some(snapshot.hydration.goal_ml as f64),
                _ => None,
            };
            let goal = match metric {
                "steps" => Some(snapshot.steps.daily_goal as f64),
                "hydration" => Some(snapshot.hydration.goal_ml as f64),
                _ => None,
            };
            points.push(MetricTrendPoint {
                id: dt.format("%Y-%m-%d").to_string(),
                date_label: label.clone(),
                primary_value: rounded,
                secondary_value: sec,
                goal_value: goal,
                summary_text: format!("{} · {rounded} {unit}", dt.format("%Y-%m-%d")),
                is_missing: false,
            });
        }
    }

    let mut ds = summarize_trend_dataset(metric, range, selected_year, is_historical_year, unit, primary_legend, secondary_legend, points);
    ds.is_demo_fallback = true;
    ds
}

/// Clean zero-demo baseline snapshot for authenticated live Garmin accounts.
/// Guarantees zero demo numbers, fake Body Battery events, or synthetic training loads bleed into live syncs.
pub fn make_empty_live_snapshot(region: GarminRegion) -> TelemetrySnapshot {
    let now = Local::now();
    let today = now.date_naive();
    let weekday_zh = match today.weekday() {
        chrono::Weekday::Mon => "周一",
        chrono::Weekday::Tue => "周二",
        chrono::Weekday::Wed => "周三",
        chrono::Weekday::Thu => "周四",
        chrono::Weekday::Fri => "周五",
        chrono::Weekday::Sat => "周六",
        chrono::Weekday::Sun => "周日",
    };
    TelemetrySnapshot {
        schema_version: 7,
        is_demo_data: false,
        is_connected: true,
        region,
        last_updated_iso: now.to_rfc3339(),
        user_initial: "G".into(),
        user_full_name: "Garmin Athlete".into(),
        user_display_name: None,
        user_avatar_url: None,
        user_level: 1,
        user_points: 0,
        user_current_tier_min_points: 0,
        user_next_level_points: 20,
        device_short_label: "Garmin".into(),
        device_model_code: "Garmin".into(),
        date_header_text: format!("{}月{}日 {}", today.month(), today.day(), weekday_zh),
        short_date_text: format!("{}月{}日", today.month(), today.day()),
        watch_last_sync_time_text: None,
        readiness: compute_readiness(0, &[], 0, 0, None, None, "未同步", 0.0, 0, 0, None),
        body_battery: BodyBatteryTelemetry {
            current_score: 0,
            highest_score: 0,
            lowest_score: 0,
            status_label: "未同步".into(),
            sleep_charge: 0,
            activity_drain: 0,
            series: vec![],
            events: vec![],
        },
        training_status: TrainingLoadTelemetry {
            short_status_word: "未同步".into(),
            status_label: "等待训练负荷同步".into(),
            acwr: 0.0,
            seven_day_load: 0,
            chronic_load: 0,
            low_aerobic_pct: 0,
            high_aerobic_pct: 0,
            anaerobic_pct: 0,
            is_synced_from_device: false,
        },
        heart_rate: HeartRateTelemetry {
            current_bpm: 0,
            resting_bpm: 0,
            seven_day_resting_avg_bpm: 0,
            peak_bpm: 0,
            min_bpm: 0,
            sample_count: 0,
            latest_sample_time_text: None,
            series: vec![],
            last_four_hours_series: vec![],
            x_axis_labels: vec![],
        },
        calories: CaloriesTelemetry {
            total_kcal: 0,
            active_kcal: 0,
            bmr_kcal: 0,
        },
        stress: StressTelemetry {
            average_score: 0,
            max_score: 0,
            rest_duration_text: "--".into(),
            low_duration_text: "--".into(),
            medium_duration_text: "--".into(),
            high_duration_text: "--".into(),
            rest_fraction: 0.0,
            low_fraction: 0.0,
            medium_high_fraction: 0.0,
            stress_series: vec![],
        },
        sleep: SleepTelemetry {
            score: 0,
            total_duration_text: "--".into(),
            deep_duration_text: "--".into(),
            light_duration_text: "--".into(),
            rem_duration_text: "--".into(),
            bedtime_text: "--".into(),
            wake_time_text: "--".into(),
            recommended_duration_text: "--".into(),
            stages: vec![],
        },
        hrv: HrvTelemetry {
            last_night_avg_ms: 0,
            status_label: "未同步".into(),
            baseline_low: 0,
            baseline_high: 0,
            baseline_text: "基线未同步".into(),
            series: vec![],
            daily_points: vec![],
        },
        steps: StepsTelemetry {
            total_steps: 0,
            daily_goal: 7500,
            distance_km: 0.0,
            floors_climbed: 0,
            intensity_minutes: 0,
            hourly_bars: vec![],
            recent_week_days: vec![],
        },
        body_composition: BodyCompositionTelemetry {
            weight_kg: 0.0,
            goal_weight_kg: None,
            delta_kg: 0.0,
            bmi: 0.0,
            updated_date_text: "尚未记录".into(),
        },
        fitness_age: FitnessAgeTelemetry {
            fitness_age: 0.0,
            chronological_age: 0,
            achievable_age: 0.0,
            rhr: 0,
            vigorous_minutes_avg: 0,
            updated_date_text: "尚未同步".into(),
        },
        spo2_respiration: Spo2RespirationTelemetry {
            average_spo2: 0,
            lowest_spo2: 0,
            sleep_spo2: 0,
            waking_respiration: 0.0,
            sleep_respiration: 0.0,
            spo2_series: vec![],
            respiration_series: vec![],
        },
        hydration: HydrationTelemetry {
            intake_ml: 0,
            goal_ml: 2500,
            sweat_loss_ml: 0,
        },
        performance: PerformanceTelemetry {
            vo2_max: 0.0,
            lt_pace_text: "--".into(),
            lt_heart_rate_text: "--".into(),
            five_k_time: "--".into(),
            five_k_pace: "--".into(),
            ten_k_time: "--".into(),
            ten_k_pace: "--".into(),
            half_time: "--".into(),
            half_pace: "--".into(),
            full_time: "--".into(),
            full_pace: "--".into(),
        },
        weekly_volumes: vec![],
        activities: vec![],
        personal_records: vec![],
        earned_badges: vec![],
        gear_items: vec![],
        structured_workouts: vec![],
        calendar_entries: vec![],
    }
}

pub fn summarize_trend_dataset(
    metric: &str,
    range: &str,
    selected_year: Option<i32>,
    is_historical_year: bool,
    unit: &str,
    primary_legend: &str,
    secondary_legend: Option<&str>,
    points: Vec<MetricTrendPoint>,
) -> MetricTrendDataset {
    let vals: Vec<f64> = points
        .iter()
        .filter(|p| !p.is_missing && p.primary_value.is_finite())
        .map(|p| p.primary_value)
        .collect();
    let total_days = points.len() as i32;
    let valid_days = vals.len() as i32;
    let avg = if vals.is_empty() {
        0.0
    } else {
        vals.iter().sum::<f64>() / (vals.len() as f64)
    };
    let hi = vals.iter().copied().fold(0.0_f64, f64::max);
    let lo = if vals.is_empty() {
        0.0
    } else {
        vals.iter().copied().fold(f64::INFINITY, f64::min)
    };
    let is_decimal =
        metric == "weight" || metric == "fitnessAge" || metric == "sleep" || metric == "runDistance";
    let fmt = |v: f64| -> String {
        if vals.is_empty() {
            return "--".into();
        }
        if is_decimal {
            format!("{v:.1} {unit}")
        } else {
            format!("{} {unit}", v.round() as i64)
        }
    };

    if metric == "runDistance" {
        let total_km: f64 = vals.iter().sum();
        let active_slots = vals.iter().filter(|&&v| v > 0.05).count();
        let is_weekly = matches!(range, "3M" | "6M" | "1Y");
        return MetricTrendDataset {
            metric: metric.to_string(),
            range: range.to_string(),
            selected_year,
            is_historical_year,
            primary_legend: primary_legend.to_string(),
            secondary_legend: secondary_legend.map(|s| s.to_string()),
            unit: unit.to_string(),
            average_label: "累计跑量".into(),
            average_value: format!("{total_km:.1} {unit}"),
            high_label: if is_weekly { "单周最高".into() } else { "单日最高".into() },
            high_value: fmt(hi),
            low_label: if is_weekly { "周均跑量".into() } else { "日均跑量".into() },
            low_value: fmt(avg),
            extra_label: if is_weekly { "跑步周数".into() } else { "跑步天数".into() },
            extra_value: if is_weekly {
                format!("{active_slots} / {total_days} 周")
            } else {
                format!("{active_slots} / {total_days} 天")
            },
            valid_days,
            total_days,
            is_demo_fallback: false,
            points,
        };
    }

    let (avg_lbl, hi_lbl, lo_lbl) = match (metric, range == "1D") {
        ("heartRate", false) => ("静息心率均值", "静息心率最高", "静息心率最低"),
        ("heartRate", true) => ("今日心率均值", "今日最高心率", "今日最低心率"),
        ("hrv", _) => ("HRV 均值", "最高夜间 HRV", "最低夜间 HRV"),
        ("bodyBattery", _) => ("电量均值", "区间最高电量", "区间最低电量"),
        ("stress", _) => ("平均压力", "压力最高值", "压力最低值"),
        ("steps", _) => ("日均步数", "单日最高步数", "单日最低步数"),
        ("sleep", _) => ("平均睡眠", "最长睡眠", "最短睡眠"),
        _ => ("周期均值", "区间最高", "区间最低"),
    };

    let extra_val = if range == "1D" {
        format!("{valid_days} 采样点")
    } else if total_days > 0 && valid_days < total_days {
        format!("{valid_days} / {total_days} 天")
    } else {
        format!("{valid_days} 天")
    };

    MetricTrendDataset {
        metric: metric.to_string(),
        range: range.to_string(),
        selected_year,
        is_historical_year,
        primary_legend: primary_legend.to_string(),
        secondary_legend: secondary_legend.map(|s| s.to_string()),
        unit: unit.to_string(),
        average_label: avg_lbl.into(),
        average_value: fmt(avg),
        high_label: hi_lbl.into(),
        high_value: fmt(hi),
        low_label: lo_lbl.into(),
        low_value: fmt(lo),
        extra_label: if range == "1D" { "有效采样".into() } else { "有效覆盖".into() },
        extra_value: extra_val,
        valid_days,
        total_days,
        is_demo_fallback: false,
        points,
    }
}
