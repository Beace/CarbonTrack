use crate::models::{GarminRegion, TelemetrySnapshot};
use chrono::{Duration, Local, NaiveDate};
use serde::{Deserialize, Serialize};
use std::collections::HashMap;
use std::fs;
use std::path::{Path, PathBuf};
use tauri::menu::{Menu, MenuItem, PredefinedMenuItem};
use tauri::tray::TrayIconBuilder;
use tauri::{AppHandle, Emitter, Manager};

pub const TRAY_ID: &str = "carbontrack-menubar";
pub const WIDGET_SNAPSHOT_FILENAME: &str = "widget_snapshot.json";

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WidgetSleepStage {
    pub kind: String, // "deep" | "light" | "rem" | "awake"
    pub weight: f64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WidgetLatestActivity {
    pub title: String,
    pub category: String, // "run" | "strength" | "cycling" | "other"
    pub date_text: String,
    pub duration_text: String,
    pub metric_text: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WidgetSnapshot {
    pub schema_version: u32,
    pub language: String, // "zh" | "en"
    pub is_connected: bool,
    pub is_demo_data: bool,
    pub user_name: String,
    pub watch_model: String,
    pub region_badge: String,
    pub synced_at_text: String,
    pub synced_epoch_sec: i64,

    pub readiness_score: i32,
    pub readiness_has_score: bool,
    pub readiness_tier_zh: String,
    pub readiness_tier_en: String,
    pub readiness_advice_zh: String,
    pub readiness_advice_en: String,

    pub body_battery: i32,
    pub body_battery_high: i32,
    pub body_battery_low: i32,
    pub body_battery_charge: i32,
    pub body_battery_drain: i32,
    pub body_battery_series: Vec<f64>,

    pub resting_hr: i32,
    pub current_hr: i32,
    pub peak_hr: i32,
    pub min_hr: i32,
    pub hr_series: Vec<f64>,

    pub steps: i32,
    pub steps_goal: i32,
    pub distance_km: f64,
    pub steps_week_hit: i32,
    pub steps_week_total: i32,

    pub sleep_score: i32,
    pub sleep_duration_text: String,
    pub sleep_bedtime: String,
    pub sleep_wake_time: String,
    pub deep_text: String,
    pub light_text: String,
    pub rem_text: String,
    pub sleep_stages: Vec<WidgetSleepStage>,

    pub stress_avg: i32,
    pub stress_max: i32,

    pub hrv_ms: i32,
    pub hrv_base_low: i32,
    pub hrv_base_high: i32,
    pub hrv_status_zh: String,
    pub hrv_status_en: String,

    pub acwr: f64,
    pub acute_load: i32,
    pub chronic_load: i32,

    pub rhythm_28_days: Vec<i32>, // 28 intensity buckets 0..=4
    pub sessions_28d: i32,
    pub latest_activity: Option<WidgetLatestActivity>,
}

fn downsample_series(src: &[f64], max_points: usize) -> Vec<f64> {
    let valid: Vec<f64> = src.iter().copied().filter(|v| v.is_finite() && *v > 0.0).collect();
    if valid.len() <= max_points || max_points < 2 {
        return valid;
    }
    (0..max_points)
        .map(|i| {
            let idx = ((i as f64 / (max_points - 1) as f64) * (valid.len() - 1) as f64).round()
                as usize;
            valid[idx.min(valid.len() - 1)]
        })
        .collect()
}

fn map_tier_en(tier_zh: &str, score: i32, has_score: bool) -> String {
    if !has_score {
        return "No Score".to_string();
    }
    match tier_zh.trim() {
        "巅峰就绪" => "Prime".to_string(),
        "准备充分" => "Ready".to_string(),
        "适度训练" => "Moderate".to_string(),
        "建议恢复" => "Recover".to_string(),
        _ if score >= 80 => "Prime".to_string(),
        _ if score >= 65 => "Ready".to_string(),
        _ if score >= 45 => "Moderate".to_string(),
        _ => "Recover".to_string(),
    }
}

fn map_advice_en(advice_zh: &str, score: i32, has_score: bool) -> String {
    if !has_score {
        return "Waiting for overnight sleep & HRV sync.".to_string();
    }
    if advice_zh.contains("自主神经与睡眠恢复极佳") || score >= 80 {
        "Autonomic & sleep recovery are prime for high-output training.".to_string()
    } else if advice_zh.contains("HRV 与急慢性负荷处于平衡区间") || score >= 65 {
        "HRV and workload are balanced for steady endurance or lifts.".to_string()
    } else if advice_zh.contains("身体仍有一定累积疲劳") || score >= 45 {
        "Moderate fatigue detected—favor Zone 2 aerobic or mobility.".to_string()
    } else {
        "Recovery markers are low—prioritize active rest and sleep.".to_string()
    }
}

fn map_hrv_status_en(status_zh: &str) -> String {
    match status_zh.trim() {
        "平衡" => "Balanced".to_string(),
        "偏低" => "Low".to_string(),
        "欠佳" => "Poor".to_string(),
        "不平衡" => "Unbalanced".to_string(),
        other if other.is_ascii() && !other.is_empty() => other.to_string(),
        _ => "Balanced".to_string(),
    }
}

fn extract_hhmm(snap: &TelemetrySnapshot) -> String {
    if let Some(ref wt) = snap.watch_last_sync_time_text {
        let trimmed = wt.trim();
        if !trimmed.is_empty() {
            return trimmed.to_string();
        }
    }
    if let Some(t_pos) = snap.last_updated_iso.find('T') {
        let rest = &snap.last_updated_iso[t_pos + 1..];
        if rest.len() >= 5 {
            return rest[..5].to_string();
        }
    }
    Local::now().format("%H:%M").to_string()
}

fn build_28d_rhythm(snap: &TelemetrySnapshot) -> (Vec<i32>, i32) {
    let today = Local::now().date_naive();
    let mut mins_by_date: HashMap<String, i32> = HashMap::new();
    let mut count_28d = 0i32;
    let start_date = today - Duration::days(27);

    for act in &snap.activities {
        let iso = act.iso_date.trim();
        if let Ok(d) = NaiveDate::parse_from_str(iso, "%Y-%m-%d") {
            if d >= start_date && d <= today {
                count_28d += 1;
                let mins = (act.duration_seconds / 60).max(15);
                *mins_by_date.entry(iso.to_string()).or_insert(0) += mins;
            }
        }
    }

    let mut cells = Vec::with_capacity(28);
    for offset in (0..28).rev() {
        let d = today - Duration::days(offset);
        let key = d.format("%Y-%m-%d").to_string();
        let mins = mins_by_date.get(&key).copied().unwrap_or(0);
        let level = if mins <= 0 {
            0
        } else if mins < 30 {
            1
        } else if mins < 55 {
            2
        } else if mins < 85 {
            3
        } else {
            4
        };
        cells.push(level);
    }
    (cells, count_28d)
}

fn build_latest_activity(snap: &TelemetrySnapshot) -> Option<WidgetLatestActivity> {
    let act = snap.activities.first()?;
    let metric_text = if act.category == "strength" && act.total_volume_kg > 0.0 {
        if act.total_volume_kg >= 1000.0 {
            format!("{:.1} t", act.total_volume_kg / 1000.0)
        } else {
            format!("{:.0} kg", act.total_volume_kg)
        }
    } else if act.distance_km > 0.1 {
        format!("{:.1} km", act.distance_km)
    } else if act.calories_kcal > 0 {
        format!("{} kcal", act.calories_kcal)
    } else {
        act.duration_text.clone()
    };

    let date_text = if act.iso_date.len() >= 10 {
        act.iso_date[5..10].to_string()
    } else {
        act.date_group_title.clone()
    };

    Some(WidgetLatestActivity {
        title: act.title.clone(),
        category: act.category.clone(),
        date_text,
        duration_text: act.duration_text.clone(),
        metric_text,
    })
}

pub fn build_widget_snapshot(snap: &TelemetrySnapshot, lang: &str) -> WidgetSnapshot {
    let norm_lang = if lang.eq_ignore_ascii_case("en") {
        "en"
    } else {
        "zh"
    };
    let region_badge = if !snap.is_connected {
        "DEMO".to_string()
    } else {
        match snap.region {
            GarminRegion::China => "CN".to_string(),
            GarminRegion::Global => "GLOBAL".to_string(),
        }
    };

    let hr_src = if !snap.heart_rate.last_four_hours_series.is_empty() {
        &snap.heart_rate.last_four_hours_series
    } else {
        &snap.heart_rate.series
    };

    let steps_week_hit = snap
        .steps
        .recent_week_days
        .iter()
        .filter(|d| d.steps >= d.goal && d.goal > 0)
        .count() as i32;
    let steps_week_total = snap.steps.recent_week_days.len().max(1) as i32;
    let (rhythm_28_days, sessions_28d) = build_28d_rhythm(snap);

    WidgetSnapshot {
        schema_version: 1,
        language: norm_lang.to_string(),
        is_connected: snap.is_connected,
        is_demo_data: snap.is_demo_data,
        user_name: snap.user_full_name.clone(),
        watch_model: if snap.device_short_label.trim().is_empty() {
            "Garmin".to_string()
        } else {
            snap.device_short_label.clone()
        },
        region_badge,
        synced_at_text: extract_hhmm(snap),
        synced_epoch_sec: chrono::Utc::now().timestamp(),

        readiness_score: snap.readiness.score,
        readiness_has_score: snap.readiness.has_score,
        readiness_tier_zh: snap.readiness.tier_label.clone(),
        readiness_tier_en: map_tier_en(
            &snap.readiness.tier_label,
            snap.readiness.score,
            snap.readiness.has_score,
        ),
        readiness_advice_zh: snap.readiness.headline_advice.clone(),
        readiness_advice_en: map_advice_en(
            &snap.readiness.headline_advice,
            snap.readiness.score,
            snap.readiness.has_score,
        ),

        body_battery: snap.body_battery.current_score,
        body_battery_high: snap.body_battery.highest_score,
        body_battery_low: snap.body_battery.lowest_score,
        body_battery_charge: snap.body_battery.sleep_charge,
        body_battery_drain: snap.body_battery.activity_drain,
        body_battery_series: downsample_series(&snap.body_battery.series, 24),

        resting_hr: snap.heart_rate.resting_bpm,
        current_hr: snap.heart_rate.current_bpm,
        peak_hr: snap.heart_rate.peak_bpm,
        min_hr: snap.heart_rate.min_bpm,
        hr_series: downsample_series(hr_src, 28),

        steps: snap.steps.total_steps,
        steps_goal: snap.steps.daily_goal.max(1),
        distance_km: (snap.steps.distance_km * 100.0).round() / 100.0,
        steps_week_hit,
        steps_week_total,

        sleep_score: snap.sleep.score,
        sleep_duration_text: snap.sleep.total_duration_text.clone(),
        sleep_bedtime: snap.sleep.bedtime_text.clone(),
        sleep_wake_time: snap.sleep.wake_time_text.clone(),
        deep_text: snap.sleep.deep_duration_text.clone(),
        light_text: snap.sleep.light_duration_text.clone(),
        rem_text: snap.sleep.rem_duration_text.clone(),
        sleep_stages: snap
            .sleep
            .stages
            .iter()
            .take(24)
            .map(|st| WidgetSleepStage {
                kind: st.kind.clone(),
                weight: st.weight,
            })
            .collect(),

        stress_avg: snap.stress.average_score,
        stress_max: snap.stress.max_score,

        hrv_ms: snap.hrv.last_night_avg_ms,
        hrv_base_low: snap.hrv.baseline_low,
        hrv_base_high: snap.hrv.baseline_high,
        hrv_status_zh: snap.hrv.status_label.clone(),
        hrv_status_en: map_hrv_status_en(&snap.hrv.status_label),

        acwr: (snap.training_status.acwr * 100.0).round() / 100.0,
        acute_load: snap.training_status.seven_day_load,
        chronic_load: snap.training_status.chronic_load,

        rhythm_28_days,
        sessions_28d,
        latest_activity: build_latest_activity(snap),
    }
}

fn write_atomic_json(path: &Path, bytes: &[u8]) {
    if let Some(parent) = path.parent() {
        let _ = fs::create_dir_all(parent);
    }
    let tmp = path.with_extension("json.tmp");
    if fs::write(&tmp, bytes).is_ok() {
        let _ = fs::rename(&tmp, path);
    } else {
        let _ = fs::write(path, bytes);
    }
}

pub fn write_widget_snapshot(data_dir: &Path, snap: &TelemetrySnapshot, lang: &str) {
    let payload = build_widget_snapshot(snap, lang);
    let Ok(bytes) = serde_json::to_vec_pretty(&payload) else {
        return;
    };

    // 1. Primary path inside Tauri app_data_dir (read by WidgetKit via temporary-exception)
    write_atomic_json(&data_dir.join(WIDGET_SNAPSHOT_FILENAME), &bytes);

    // 2. Also mirror into the widget extension's own sandbox container when present on macOS
    #[cfg(target_os = "macos")]
    {
        if let Some(home) = std::env::var_os("HOME") {
            let widget_container = PathBuf::from(home)
                .join("Library")
                .join("Containers")
                .join("com.beace.carbontrack.desktop.widgets")
                .join("Data")
                .join("Library")
                .join("Application Support");
            if widget_container.parent().map(|p| p.exists()).unwrap_or(false) {
                write_atomic_json(&widget_container.join(WIDGET_SNAPSHOT_FILENAME), &bytes);
            }
        }
        reload_macos_widgets();
    }
}

/// Calls `@_cdecl("carbontrack_reload_widgets")` inside the bundled Swift bridge dylib
/// (`Contents/Frameworks/libcarbontrack_widget_bridge.dylib`) so `WidgetCenter.shared.reloadAllTimelines()`
/// executes in-process under CarbonTrack's own main bundle identity.
#[cfg(target_os = "macos")]
pub fn reload_macos_widgets() {
    use std::ffi::{c_char, c_int, c_void, CString};

    const RTLD_NOW: c_int = 0x2;
    const RTLD_LOCAL: c_int = 0x4;

    extern "C" {
        fn dlopen(filename: *const c_char, flag: c_int) -> *mut c_void;
        fn dlsym(handle: *mut c_void, symbol: *const c_char) -> *mut c_void;
    }

    static BRIDGE_FN: std::sync::OnceLock<Option<extern "C" fn()>> = std::sync::OnceLock::new();
    let maybe_fn = *BRIDGE_FN.get_or_init(|| {
        let exe = std::env::current_exe().ok()?;
        let macos_dir = exe.parent()?;
        let candidates = [
            macos_dir.join("../Frameworks/libcarbontrack_widget_bridge.dylib"),
            macos_dir.join("libcarbontrack_widget_bridge.dylib"),
        ];
        for cand in candidates {
            if !cand.exists() {
                continue;
            }
            let c_path = CString::new(cand.to_string_lossy().as_bytes()).ok()?;
            let handle = unsafe { dlopen(c_path.as_ptr(), RTLD_NOW | RTLD_LOCAL) };
            if handle.is_null() {
                continue;
            }
            let sym_name = CString::new("carbontrack_reload_widgets").ok()?;
            let sym = unsafe { dlsym(handle, sym_name.as_ptr()) };
            if !sym.is_null() {
                let func: extern "C" fn() = unsafe { std::mem::transmute(sym) };
                return Some(func);
            }
        }
        None
    });

    if let Some(reload_fn) = maybe_fn {
        reload_fn();
    }
}

#[cfg(not(target_os = "macos"))]
pub fn reload_macos_widgets() {}

// ==================== MENU BAR TRAY & DEEP LINKING ====================

pub fn format_tray_title(snap: &TelemetrySnapshot) -> String {
    format_tray_title_with_live(snap, None)
}

pub fn format_tray_title_with_live(snap: &TelemetrySnapshot, live_bpm: Option<i32>) -> String {
    let bb = snap.body_battery.current_score.max(0);
    if let Some(live) = live_bpm {
        if snap.readiness.has_score && snap.readiness.score > 0 {
            return format!(" {} · ⚡{} · ♥{} LIVE", snap.readiness.score, bb, live);
        }
        return format!(" ⚡{} · ♥{} LIVE", bb, live);
    }
    let rhr = snap.heart_rate.resting_bpm.max(0);
    if snap.readiness.has_score && snap.readiness.score > 0 {
        format!(" {} · ⚡{} · ♥{}", snap.readiness.score, bb, rhr)
    } else if snap.steps.total_steps >= 1000 {
        format!(
            " ⚡{} · ♥{} · {:.1}k",
            bb,
            rhr,
            snap.steps.total_steps as f64 / 1000.0
        )
    } else {
        format!(" ⚡{} · ♥{} · {}", bb, rhr, snap.steps.total_steps)
    }
}

fn format_thousands(n: i32) -> String {
    let s = n.abs().to_string();
    let mut out = String::new();
    for (idx, ch) in s.chars().rev().enumerate() {
        if idx > 0 && idx % 3 == 0 {
            out.push(',');
        }
        out.push(ch);
    }
    if n < 0 {
        out.push('-');
    }
    out.chars().rev().collect()
}

pub fn build_tray_menu(
    app: &AppHandle,
    snap: &TelemetrySnapshot,
    lang: &str,
    ble_listening: bool,
    live_bpm: Option<i32>,
) -> tauri::Result<Menu<tauri::Wry>> {
    let is_en = lang.eq_ignore_ascii_case("en");
    let tier = if is_en {
        map_tier_en(
            &snap.readiness.tier_label,
            snap.readiness.score,
            snap.readiness.has_score,
        )
    } else {
        snap.readiness.tier_label.clone()
    };

    let readiness_line = if snap.readiness.has_score && snap.readiness.score > 0 {
        if is_en {
            format!("Readiness  {}/100 · {}", snap.readiness.score, tier)
        } else {
            format!("训练准备度  {}/100 · {}", snap.readiness.score, tier)
        }
    } else if is_en {
        "Readiness  -- · Syncing".to_string()
    } else {
        "训练准备度  -- · 同步中".to_string()
    };

    let hr_bb_line = if let Some(live) = live_bpm {
        if is_en {
            format!(
                "BLE Live HR  {} bpm (1Hz)  ·  Battery  {}%",
                live, snap.body_battery.current_score
            )
        } else {
            format!(
                "蓝牙实时心率  {} bpm (1Hz)  ·  身体电量  {}%",
                live, snap.body_battery.current_score
            )
        }
    } else if is_en {
        format!(
            "Resting HR  {} bpm  ·  Battery  {}%",
            snap.heart_rate.resting_bpm, snap.body_battery.current_score
        )
    } else {
        format!(
            "静息心率  {} bpm  ·  身体电量  {}%",
            snap.heart_rate.resting_bpm, snap.body_battery.current_score
        )
    };

    let steps_pct = if snap.steps.daily_goal > 0 {
        ((snap.steps.total_steps as f64 / snap.steps.daily_goal as f64) * 100.0).round() as i32
    } else {
        0
    };
    let steps_sleep_line = if is_en {
        format!(
            "Steps  {} ({}%)  ·  Sleep  {} pts",
            format_thousands(snap.steps.total_steps),
            steps_pct,
            snap.sleep.score
        )
    } else {
        format!(
            "今日步数  {} ({}%)  ·  睡眠  {} 分",
            format_thousands(snap.steps.total_steps),
            steps_pct,
            snap.sleep.score
        )
    };

    let sync_time = extract_hhmm(snap);
    let hrv_meta_line = if is_en {
        format!(
            "HRV  {} ms  ·  {} · Synced {}",
            snap.hrv.last_night_avg_ms, snap.device_short_label, sync_time
        )
    } else {
        format!(
            "夜间 HRV  {} ms  ·  {} · 同步于 {}",
            snap.hrv.last_night_avg_ms, snap.device_short_label, sync_time
        )
    };

    let info_readiness = MenuItem::with_id(app, "tray_info_1", readiness_line, false, None::<&str>)?;
    let info_hr_bb = MenuItem::with_id(app, "tray_info_2", hr_bb_line, false, None::<&str>)?;
    let info_steps = MenuItem::with_id(app, "tray_info_3", steps_sleep_line, false, None::<&str>)?;
    let info_meta = MenuItem::with_id(app, "tray_info_4", hrv_meta_line, false, None::<&str>)?;

    let sep1 = PredefinedMenuItem::separator(app)?;
    let open_main = MenuItem::with_id(
        app,
        "tray_open_today",
        if is_en { "Open CarbonTrack — My Day" } else { "打开 CarbonTrack · 今日概览" },
        true,
        None::<&str>,
    )?;
    let open_activities = MenuItem::with_id(
        app,
        "tray_open_activities",
        if is_en { "Activities & Muscle Map" } else { "运动记录与肌群热力图" },
        true,
        None::<&str>,
    )?;
    let open_trends = MenuItem::with_id(
        app,
        "tray_open_trends",
        if is_en { "Health Trends & HRV" } else { "体能趋势与 HRV 通道" },
        true,
        None::<&str>,
    )?;
    let open_coach = MenuItem::with_id(
        app,
        "tray_open_coach",
        if is_en { "AI Biometric Coach" } else { "AI 运动科学教练" },
        true,
        None::<&str>,
    )?;

    let sep2 = PredefinedMenuItem::separator(app)?;
    let sync_now = MenuItem::with_id(
        app,
        "tray_sync_now",
        if is_en { "Sync Garmin & Refresh Widgets" } else { "立即同步并刷新桌面小组件" },
        true,
        None::<&str>,
    )?;
    let toggle_ble = MenuItem::with_id(
        app,
        "tray_toggle_ble",
        if ble_listening {
            if is_en { "Stop 1Hz BLE Heart Rate Listener" } else { "停止 1Hz 蓝牙心率监听" }
        } else if is_en {
            "Start 1Hz BLE Live Heart Rate"
        } else {
            "开启 1Hz 蓝牙实时心率监听"
        },
        true,
        None::<&str>,
    )?;
    let prefs = MenuItem::with_id(
        app,
        "tray_preferences",
        if is_en { "Preferences…" } else { "偏好设置…" },
        true,
        None::<&str>,
    )?;

    let sep3 = PredefinedMenuItem::separator(app)?;
    let quit = MenuItem::with_id(
        app,
        "tray_quit",
        if is_en { "Quit CarbonTrack" } else { "退出 CarbonTrack" },
        true,
        None::<&str>,
    )?;

    Menu::with_items(
        app,
        &[
            &info_readiness,
            &info_hr_bb,
            &info_steps,
            &info_meta,
            &sep1,
            &open_main,
            &open_activities,
            &open_trends,
            &open_coach,
            &sep2,
            &sync_now,
            &toggle_ble,
            &prefs,
            &sep3,
            &quit,
        ],
    )
}

pub fn setup_menu_bar_tray(
    app: &AppHandle,
    snap: &TelemetrySnapshot,
    lang: &str,
    ble_listening: bool,
) {
    let Ok(menu) = build_tray_menu(app, snap, lang, ble_listening, None) else {
        return;
    };
    let mut builder = TrayIconBuilder::with_id(TRAY_ID)
        .menu(&menu)
        .show_menu_on_left_click(true)
        .tooltip("CarbonTrack · Garmin Biometric Telemetry");

    if let Ok(icon) = tauri::image::Image::from_bytes(include_bytes!("../icons/tray-template.png")) {
        #[cfg(target_os = "macos")]
        {
            builder = builder.icon_templated(icon);
        }
        #[cfg(not(target_os = "macos"))]
        {
            builder = builder.icon(icon);
        }
    }

    #[cfg(target_os = "macos")]
    {
        builder = builder.title(format_tray_title(snap));
    }

    let _ = builder.build(app);
}

pub fn update_menu_bar_tray(
    app: &AppHandle,
    snap: &TelemetrySnapshot,
    lang: &str,
    ble_listening: bool,
    live_bpm: Option<i32>,
) {
    let Some(tray) = app.tray_by_id(TRAY_ID) else {
        return;
    };
    #[cfg(target_os = "macos")]
    {
        let _ = tray.set_title(Some(format_tray_title_with_live(snap, live_bpm)));
    }
    if let Ok(menu) = build_tray_menu(app, snap, lang, ble_listening, live_bpm) {
        let _ = tray.set_menu(Some(menu));
    }
}

pub fn update_menu_bar_live_title(app: &AppHandle, snap: &TelemetrySnapshot, live_bpm: Option<i32>) {
    let Some(tray) = app.tray_by_id(TRAY_ID) else {
        return;
    };
    #[cfg(target_os = "macos")]
    {
        let _ = tray.set_title(Some(format_tray_title_with_live(snap, live_bpm)));
    }
    #[cfg(not(target_os = "macos"))]
    let _ = (tray, snap, live_bpm);
}

pub fn reveal_main_window_and_navigate(app: &AppHandle, tab: Option<&str>) {
    if let Some(win) = app.get_webview_window("main") {
        let _ = win.unminimize();
        let _ = win.show();
        let _ = win.set_focus();
    }
    if let Some(t) = tab {
        let _ = app.emit("navigate-tab", t);
    }
}

pub fn parse_deep_link_tab(url_str: &str) -> Option<&'static str> {
    let parsed = url::Url::parse(url_str).ok()?;
    if parsed.scheme() != "carbontrack" {
        return None;
    }
    for (k, v) in parsed.query_pairs() {
        if k == "tab" {
            return match v.as_ref() {
                "today" => Some("today"),
                "activities" => Some("activities"),
                "trends" => Some("trends"),
                "training" | "hub" => Some("hub"),
                "coach" => Some("coach"),
                _ => Some("today"),
            };
        }
    }
    match parsed.host_str().unwrap_or("") {
        "activities" => Some("activities"),
        "trends" => Some("trends"),
        "training" | "hub" => Some("hub"),
        "coach" => Some("coach"),
        _ => Some("today"),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::demo::make_demo_snapshot;

    #[test]
    fn test_widget_snapshot_and_tray_formatting() {
        let snap = make_demo_snapshot();
        let ws = build_widget_snapshot(&snap, "en");
        assert_eq!(ws.schema_version, 1);
        assert_eq!(ws.language, "en");
        assert_eq!(ws.rhythm_28_days.len(), 28);
        assert!(ws.hr_series.len() <= 28);
        assert!(ws.body_battery_series.len() <= 24);
        assert!(ws.latest_activity.is_some());
        assert!(!ws.readiness_tier_en.is_empty());

        let title = format_tray_title(&snap);
        assert!(title.contains("⚡"));
        assert!(title.contains("♥"));
    }

    #[test]
    fn test_parse_widget_deep_link_tabs() {
        assert_eq!(
            parse_deep_link_tab("carbontrack://open?tab=activities"),
            Some("activities")
        );
        assert_eq!(
            parse_deep_link_tab("carbontrack://open?tab=trends"),
            Some("trends")
        );
        assert_eq!(
            parse_deep_link_tab("carbontrack://open?tab=coach"),
            Some("coach")
        );
        assert_eq!(parse_deep_link_tab("carbontrack://open"), Some("today"));
        assert_eq!(parse_deep_link_tab("https://example.com"), None);
    }
}
