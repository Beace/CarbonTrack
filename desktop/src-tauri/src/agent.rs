use crate::models::*;
use chrono::{Duration, Local, NaiveDate};
use reqwest::Client;
use serde_json::{json, Value};
use std::collections::{BTreeMap, HashMap};
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::time::Instant;
use tauri::{AppHandle, Emitter};
use uuid::Uuid;

// ==================== CONFIG & LOCAL / ICLOUD DRIVE STORAGE ====================

pub fn agent_config_path(data_dir: &Path) -> PathBuf {
    data_dir.join("ai_coach_config.json")
}

pub fn load_agent_config(data_dir: &Path) -> AgentConfig {
    fs::read(agent_config_path(data_dir))
        .ok()
        .and_then(|b| serde_json::from_slice(&b).ok())
        .unwrap_or_default()
}

pub fn save_agent_config(data_dir: &Path, cfg: &AgentConfig) -> Result<(), String> {
    fs::create_dir_all(data_dir).map_err(|e| format!("无法创建配置目录: {e}"))?;
    let path = agent_config_path(data_dir);
    let bytes = serde_json::to_vec_pretty(cfg).map_err(|e| format!("序列化配置失败: {e}"))?;
    fs::write(&path, bytes).map_err(|e| format!("写入本地配置失败: {e}"))?;
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        let _ = fs::set_permissions(&path, fs::Permissions::from_mode(0o600));
    }
    Ok(())
}

/// Detects macOS iCloud Drive root (`~/Library/Mobile Documents/com~apple~CloudDocs`)
/// and returns `.../CarbonTrack/AI-Coach` when iCloud Drive is bound and writable.
pub fn detect_icloud_coach_dir() -> Option<PathBuf> {
    let home = std::env::var_os("HOME")?;
    let icloud_root = PathBuf::from(home)
        .join("Library")
        .join("Mobile Documents")
        .join("com~apple~CloudDocs");
    if icloud_root.is_dir() {
        Some(icloud_root.join("CarbonTrack").join("AI-Coach"))
    } else {
        None
    }
}

pub fn local_coach_dir(data_dir: &Path) -> PathBuf {
    data_dir.join("agent_sessions")
}

pub fn resolve_storage_status(data_dir: &Path, cfg: &AgentConfig) -> AgentStorageStatus {
    let local_dir = local_coach_dir(data_dir);
    let icloud_dir = detect_icloud_coach_dir();
    let icloud_available = icloud_dir.is_some();
    let use_icloud = icloud_available && cfg.storage_mode != "local_only";
    let active_dir = if use_icloud {
        icloud_dir.clone().unwrap_or_else(|| local_dir.clone())
    } else {
        local_dir.clone()
    };
    let sessions = list_sessions_from_roots(&local_dir, if use_icloud { icloud_dir.as_deref() } else { None });
    AgentStorageStatus {
        icloud_available,
        active_backend: if use_icloud { "icloud".into() } else { "local".into() },
        active_dir: active_dir.to_string_lossy().to_string(),
        local_dir: local_dir.to_string_lossy().to_string(),
        icloud_dir: icloud_dir.map(|p| p.to_string_lossy().to_string()),
        session_count: sessions.len(),
    }
}

fn atomic_write_bytes(path: &Path, bytes: &[u8]) -> Result<(), String> {
    if let Some(parent) = path.parent() {
        fs::create_dir_all(parent).map_err(|e| format!("创建目录失败: {e}"))?;
    }
    let tmp = path.with_extension(format!("tmp.{}", Uuid::new_v4().simple()));
    fs::write(&tmp, bytes).map_err(|e| format!("写入临时文件失败: {e}"))?;
    fs::rename(&tmp, path).map_err(|e| {
        let _ = fs::remove_file(&tmp);
        format!("原子保存文件失败: {e}")
    })
}

pub fn render_session_markdown(session: &AgentSession) -> String {
    let mut md = String::new();
    md.push_str(&format!("# {}\n\n", session.title));
    md.push_str(&format!(
        "- **分析区间**：`{} ~ {}` ({})\n- **分析时间**：{}\n- **存储位置**：{}\n- **会话 ID**：`{}`\n\n---\n\n",
        session.start_date,
        session.end_date,
        session.range_label,
        session.updated_at_iso,
        if session.storage_backend == "icloud" { "iCloud Drive (自动同步 + 本地镜像)" } else { "仅本机存储" },
        session.id
    ));

    for msg in &session.messages {
        if msg.role == "user" {
            md.push_str(&format!("## 提问\n\n{}\n\n", msg.content));
        } else {
            md.push_str("## AI 教练分析结论\n\n");
            if let Some(ref pm) = msg.provider_model {
                md.push_str(&format!(
                    "> 模型：`{}` · 耗时：{:.1}s\n\n",
                    pm,
                    msg.duration_ms.unwrap_or(0) as f64 / 1000.0
                ));
            }
            md.push_str(&msg.content);
            md.push_str("\n\n");

            if !msg.proposed_plan.is_empty() {
                md.push_str("### 建议训练计划\n\n| 日期 | 课表名称 | 运动类型 | 时长 | 目标强度 | 安排依据 |\n|---|---|---|---|---|---|\n");
                for p in &msg.proposed_plan {
                    md.push_str(&format!(
                        "| {} | {} | {} | {} | {} | {} |\n",
                        p.iso_date, p.title, p.sport, p.duration_text, p.target_intensity, p.rationale
                    ));
                }
                md.push('\n');
            }

            if !msg.trace_steps.is_empty() {
                md.push_str("### 分析过程与本地取证轨迹\n\n");
                for (i, step) in msg.trace_steps.iter().enumerate() {
                    md.push_str(&format!(
                        "{}. **{}** (`{}` · {}ms)\n   - 参数：`{}`\n   - 摘要：{}\n",
                        i + 1,
                        step.title,
                        step.tool_name.as_deref().unwrap_or(&step.kind),
                        step.duration_ms,
                        step.args_summary,
                        step.output_summary
                    ));
                }
                md.push('\n');
            }
            md.push_str("---\n\n");
        }
    }
    md
}

fn save_session_into_root(root: &Path, session: &AgentSession) -> Result<PathBuf, String> {
    let sessions_dir = root.join("sessions");
    let reports_dir = root.join("reports");
    let json_path = sessions_dir.join(format!("{}.json", session.id));
    let json_bytes = serde_json::to_vec_pretty(session).map_err(|e| format!("序列化会话失败: {e}"))?;
    atomic_write_bytes(&json_path, &json_bytes)?;

    let short_id: String = session.id.chars().take(8).collect();
    let md_path = reports_dir.join(format!("{}_{}.md", session.end_date, short_id));
    let md_text = render_session_markdown(session);
    atomic_write_bytes(&md_path, md_text.as_bytes())?;
    Ok(md_path)
}

pub fn persist_agent_session(
    data_dir: &Path,
    cfg: &AgentConfig,
    session: &mut AgentSession,
) -> Result<(), String> {
    let local_root = local_coach_dir(data_dir);
    let icloud_root = if cfg.storage_mode != "local_only" {
        detect_icloud_coach_dir()
    } else {
        None
    };

    if let Some(ref ic) = icloud_root {
        session.storage_backend = "icloud".into();
        match save_session_into_root(ic, session) {
            Ok(md_path) => {
                session.report_file_path = Some(md_path.to_string_lossy().to_string());
                // Also keep a synchronized local mirror for offline resilience
                let _ = save_session_into_root(&local_root, session);
                return Ok(());
            }
            Err(_) => {
                // Fall back gracefully to local storage if iCloud temporarily denies write
                session.storage_backend = "local".into();
            }
        }
    } else {
        session.storage_backend = "local".into();
    }

    let md_path = save_session_into_root(&local_root, session)?;
    session.report_file_path = Some(md_path.to_string_lossy().to_string());
    Ok(())
}

fn read_sessions_dir(root: &Path) -> Vec<AgentSession> {
    let dir = root.join("sessions");
    let Ok(entries) = fs::read_dir(&dir) else {
        return Vec::new();
    };
    let mut out = Vec::new();
    for entry in entries.flatten() {
        let path = entry.path();
        if path.extension().and_then(|e| e.to_str()) != Some("json") {
            continue;
        }
        if let Ok(bytes) = fs::read(&path) {
            if let Ok(sess) = serde_json::from_slice::<AgentSession>(&bytes) {
                out.push(sess);
            }
        }
    }
    out
}

pub fn list_sessions_from_roots(local_root: &Path, icloud_root: Option<&Path>) -> Vec<AgentSession> {
    let mut by_id: HashMap<String, AgentSession> = HashMap::new();
    for s in read_sessions_dir(local_root) {
        by_id.insert(s.id.clone(), s);
    }
    if let Some(ic) = icloud_root {
        for s in read_sessions_dir(ic) {
            let replace = match by_id.get(&s.id) {
                None => true,
                Some(existing) => s.updated_at_iso >= existing.updated_at_iso,
            };
            if replace {
                by_id.insert(s.id.clone(), s);
            }
        }
    }
    let mut list: Vec<AgentSession> = by_id.into_values().collect();
    list.sort_by(|a, b| b.updated_at_iso.cmp(&a.updated_at_iso));
    list
}

pub fn list_agent_sessions(data_dir: &Path, cfg: &AgentConfig) -> Vec<AgentSession> {
    let local_root = local_coach_dir(data_dir);
    let icloud_root = if cfg.storage_mode != "local_only" {
        detect_icloud_coach_dir()
    } else {
        None
    };
    list_sessions_from_roots(&local_root, icloud_root.as_deref())
}

pub fn delete_agent_session(data_dir: &Path, session_id: &str) -> Result<(), String> {
    let roots = [Some(local_coach_dir(data_dir)), detect_icloud_coach_dir()];
    let short_id: String = session_id.chars().take(8).collect();
    for root in roots.into_iter().flatten() {
        let json_path = root.join("sessions").join(format!("{session_id}.json"));
        let _ = fs::remove_file(json_path);
        if let Ok(entries) = fs::read_dir(root.join("reports")) {
            for ent in entries.flatten() {
                if let Some(name) = ent.file_name().to_str() {
                    if name.ends_with(&format!("_{short_id}.md")) {
                        let _ = fs::remove_file(ent.path());
                    }
                }
            }
        }
    }
    Ok(())
}

// ==================== DETERMINISTIC LOCAL TELEMETRY TOOLS ====================

fn j_f64(v: Option<&Value>) -> Option<f64> {
    v.and_then(|x| {
        x.as_f64()
            .or_else(|| x.as_i64().map(|n| n as f64))
            .or_else(|| x.as_str().and_then(|s| s.parse::<f64>().ok()))
    })
}

fn parse_date_or(s: &str, fallback: NaiveDate) -> NaiveDate {
    NaiveDate::parse_from_str(s.trim(), "%Y-%m-%d").unwrap_or(fallback)
}

fn summarize_window_metrics(
    snapshot: &TelemetrySnapshot,
    cache: &PersistedHistoryCache,
    start: NaiveDate,
    end: NaiveDate,
) -> Value {
    let total_days = ((end - start).num_days().max(0) + 1) as usize;
    let mut rhr_vals = Vec::new();
    let mut steps_vals = Vec::new();
    let mut stress_vals = Vec::new();
    let mut sleep_hrs = Vec::new();
    let mut bb_highs = Vec::new();
    let mut active_cals = Vec::new();
    let mut valid_cache_days = 0usize;
    let mut missing_dates: Vec<String> = Vec::new();

    for offset in 0..total_days {
        let d = start + Duration::days(offset as i64);
        let iso = d.format("%Y-%m-%d").to_string();
        if let Some(row) = cache.daily_summaries.get(&iso) {
            let mut has_any = false;
            if let Some(rhr) = j_f64(row.get("restingHeartRate")).filter(|&v| v > 25.0) {
                rhr_vals.push(rhr);
                has_any = true;
            }
            if let Some(st) = j_f64(row.get("totalSteps")).filter(|&v| v >= 0.0) {
                steps_vals.push(st);
                has_any = true;
            }
            if let Some(strv) = j_f64(row.get("averageStressLevel")).filter(|&v| v > 0.0) {
                stress_vals.push(strv);
                has_any = true;
            }
            if let Some(sl_s) = j_f64(row.get("sleepingSeconds")).filter(|&v| v > 1800.0) {
                sleep_hrs.push(sl_s / 3600.0);
                has_any = true;
            }
            if let Some(bb) = j_f64(row.get("bodyBatteryHighestValue")).filter(|&v| v > 0.0) {
                bb_highs.push(bb);
                has_any = true;
            }
            if let Some(ac) = j_f64(row.get("activeKilocalories")).filter(|&v| v >= 0.0) {
                active_cals.push(ac);
            }
            if has_any {
                valid_cache_days += 1;
            } else {
                missing_dates.push(iso);
            }
        } else {
            missing_dates.push(iso);
        }
    }

    // Supplement with today's snapshot if cache hasn't indexed every date yet
    let today_iso = Local::now().date_naive().format("%Y-%m-%d").to_string();
    let includes_today = today_iso >= start.format("%Y-%m-%d").to_string()
        && today_iso <= end.format("%Y-%m-%d").to_string();
    if includes_today && rhr_vals.is_empty() && snapshot.heart_rate.resting_bpm > 25 {
        rhr_vals.push(snapshot.heart_rate.resting_bpm as f64);
    }
    if includes_today && steps_vals.is_empty() && snapshot.steps.total_steps > 0 {
        steps_vals.push(snapshot.steps.total_steps as f64);
    }
    if includes_today && stress_vals.is_empty() && snapshot.stress.average_score > 0 {
        stress_vals.push(snapshot.stress.average_score as f64);
    }

    let avg = |v: &[f64]| -> Option<f64> {
        if v.is_empty() {
            None
        } else {
            Some(((v.iter().sum::<f64>() / v.len() as f64) * 10.0).round() / 10.0)
        }
    };

    // Match HRV daily points falling inside window (`MM/DD` labels)
    let mut hrv_vals = Vec::new();
    let start_md = start.format("%m/%d").to_string();
    let end_md = end.format("%m/%d").to_string();
    for p in &snapshot.hrv.daily_points {
        if p.value > 0.0 && (start_md <= end_md && p.date >= start_md && p.date <= end_md || start_md > end_md) {
            hrv_vals.push(p.value);
        }
    }

    let workouts: Vec<&ActivityItem> = snapshot
        .activities
        .iter()
        .filter(|a| {
            let d = parse_date_or(&a.iso_date, NaiveDate::from_ymd_opt(2000, 1, 1).unwrap());
            d >= start && d <= end
        })
        .collect();
    let total_mins: i32 = workouts.iter().map(|a| a.duration_seconds / 60).sum();
    let run_km: f64 = ((workouts
        .iter()
        .filter(|a| a.category == "run")
        .map(|a| a.distance_km)
        .sum::<f64>())
        * 100.0)
        .round()
        / 100.0;
    let strength_tonnage_kg: f64 = workouts
        .iter()
        .filter(|a| a.category == "strength")
        .map(|a| a.total_volume_kg)
        .sum::<f64>()
        .round();
    let total_kcal: i32 = workouts.iter().map(|a| a.calories_kcal).sum();

    json!({
        "startDate": start.format("%Y-%m-%d").to_string(),
        "endDate": end.format("%Y-%m-%d").to_string(),
        "totalDays": total_days,
        "cachedDailySummaryDays": valid_cache_days,
        "missingDatesSample": missing_dates.iter().take(6).cloned().collect::<Vec<_>>(),
        "avgRestingHrBpm": avg(&rhr_vals).unwrap_or(snapshot.heart_rate.seven_day_resting_avg_bpm as f64),
        "avgHrvMs": avg(&hrv_vals).unwrap_or(snapshot.hrv.last_night_avg_ms as f64),
        "avgDailySteps": avg(&steps_vals),
        "avgStressScore": avg(&stress_vals).unwrap_or(snapshot.stress.average_score as f64),
        "avgSleepHours": avg(&sleep_hrs),
        "avgBodyBatteryPeak": avg(&bb_highs),
        "avgActiveCaloriesKcal": avg(&active_cals),
        "workoutsCount": workouts.len(),
        "workoutTotalMinutes": total_mins,
        "workoutTotalCaloriesKcal": total_kcal,
        "runDistanceKm": run_km,
        "strengthTonnageKg": strength_tonnage_kg,
    })
}

pub fn execute_local_tool(
    tool_name: &str,
    args: &Value,
    snapshot: &TelemetrySnapshot,
    cache: &PersistedHistoryCache,
    default_start: NaiveDate,
    default_end: NaiveDate,
    focus_activity_id: Option<&str>,
) -> (String, String, Value) {
    let start = args
        .get("start_date")
        .and_then(|v| v.as_str())
        .map(|s| parse_date_or(s, default_start))
        .unwrap_or(default_start);
    let end = args
        .get("end_date")
        .and_then(|v| v.as_str())
        .map(|s| parse_date_or(s, default_end))
        .unwrap_or(default_end);
    let (start, end) = if start <= end { (start, end) } else { (end, start) };
    let range_str = format!("{} ~ {}", start.format("%Y-%m-%d"), end.format("%Y-%m-%d"));

    match tool_name {
        "get_biometric_overview" => {
            let win = summarize_window_metrics(snapshot, cache, start, end);
            let payload = json!({
                "window": win,
                "latestSnapshot": {
                    "isConnectedLive": snapshot.is_connected && !snapshot.is_demo_data,
                    "device": snapshot.device_short_label,
                    "readiness": {
                        "hasScore": snapshot.readiness.has_score,
                        "score": snapshot.readiness.score,
                        "tier": snapshot.readiness.tier_label,
                        "source": snapshot.readiness.source_label,
                        "sleepHistoryNights": snapshot.readiness.sleep_history_nights,
                    },
                    "trainingLoad": {
                        "acwr": snapshot.training_status.acwr,
                        "sevenDayLoad": snapshot.training_status.seven_day_load,
                        "chronicLoad": snapshot.training_status.chronic_load,
                        "status": snapshot.training_status.short_status_word,
                        "isSyncedFromDevice": snapshot.training_status.is_synced_from_device,
                        "lowAerobicPct": snapshot.training_status.low_aerobic_pct,
                        "highAerobicPct": snapshot.training_status.high_aerobic_pct,
                        "anaerobicPct": snapshot.training_status.anaerobic_pct,
                    },
                    "todayHeartRate": {
                        "restingBpm": snapshot.heart_rate.resting_bpm,
                        "sevenDayRestingAvgBpm": snapshot.heart_rate.seven_day_resting_avg_bpm,
                        "currentBpm": snapshot.heart_rate.current_bpm,
                        "peakBpm": snapshot.heart_rate.peak_bpm,
                    },
                    "todayBodyBattery": {
                        "current": snapshot.body_battery.current_score,
                        "charge": snapshot.body_battery.sleep_charge,
                        "drain": snapshot.body_battery.activity_drain,
                        "status": snapshot.body_battery.status_label,
                    },
                    "lastSleep": {
                        "score": snapshot.sleep.score,
                        "duration": snapshot.sleep.total_duration_text,
                        "deep": snapshot.sleep.deep_duration_text,
                        "light": snapshot.sleep.light_duration_text,
                        "rem": snapshot.sleep.rem_duration_text,
                        "bedtime": snapshot.sleep.bedtime_text,
                        "wakeTime": snapshot.sleep.wake_time_text,
                    },
                    "hrv": {
                        "lastNightAvgMs": snapshot.hrv.last_night_avg_ms,
                        "baselineLow": snapshot.hrv.baseline_low,
                        "baselineHigh": snapshot.hrv.baseline_high,
                        "status": snapshot.hrv.status_label,
                    },
                    "stress": {
                        "averageScore": snapshot.stress.average_score,
                        "maxScore": snapshot.stress.max_score,
                        "restDuration": snapshot.stress.rest_duration_text,
                    },
                    "steps": {
                        "total": snapshot.steps.total_steps,
                        "goal": snapshot.steps.daily_goal,
                        "distanceKm": snapshot.steps.distance_km,
                    },
                    "bodyComposition": {
                        "weightKg": snapshot.body_composition.weight_kg,
                        "bmi": snapshot.body_composition.bmi,
                        "goalWeightKg": snapshot.body_composition.goal_weight_kg,
                        "fitnessAge": snapshot.fitness_age.fitness_age,
                        "chronologicalAge": snapshot.fitness_age.chronological_age,
                    },
                    "spo2Respiration": {
                        "avgSpo2": snapshot.spo2_respiration.average_spo2,
                        "lowestSpo2": snapshot.spo2_respiration.lowest_spo2,
                        "sleepResp": snapshot.spo2_respiration.sleep_respiration,
                    },
                    "hydration": {
                        "intakeMl": snapshot.hydration.intake_ml,
                        "goalMl": snapshot.hydration.goal_ml,
                    },
                    "vo2Max": snapshot.performance.vo2_max,
                }
            });
            let summary = format!(
                "准备度 {}({}) · ACWR {:.2} · 静息心率 {} bpm · HRV {} ms · 睡眠 {}({}) · 电量 {}/100 · 压力 {}",
                if snapshot.readiness.has_score { snapshot.readiness.score.to_string() } else { "--".into() },
                snapshot.readiness.tier_label,
                snapshot.training_status.acwr,
                snapshot.heart_rate.resting_bpm,
                snapshot.hrv.last_night_avg_ms,
                snapshot.sleep.total_duration_text,
                snapshot.sleep.score,
                snapshot.body_battery.current_score,
                snapshot.stress.average_score,
            );
            (range_str, summary, payload)
        }
        "get_workout_breakdown" => {
            let cat_filter = args.get("category").and_then(|v| v.as_str()).map(|s| s.to_lowercase());
            let mut by_sport: BTreeMap<String, (usize, i32, f64, f64, i32)> = BTreeMap::new();
            let mut muscle_sets: BTreeMap<String, i32> = BTreeMap::new();
            let mut sessions_json = Vec::new();
            let mut zone_secs = [0i32; 5];

            for act in &snapshot.activities {
                let d = parse_date_or(&act.iso_date, NaiveDate::from_ymd_opt(2000, 1, 1).unwrap());
                if d < start || d > end {
                    continue;
                }
                if let Some(ref cf) = cat_filter {
                    if cf != "all" && !cf.is_empty() && act.category.to_lowercase() != *cf {
                        continue;
                    }
                }
                let entry = by_sport.entry(act.category.clone()).or_insert((0, 0, 0.0, 0.0, 0));
                entry.0 += 1;
                entry.1 += act.duration_seconds / 60;
                entry.2 += act.distance_km;
                entry.3 += act.total_volume_kg;
                entry.4 += act.calories_kcal;

                for m in &act.muscle_activations {
                    *muscle_sets.entry(m.group.clone()).or_insert(0) += m.sets_count;
                }
                for z in &act.hr_zones {
                    match z.zone_label.as_str() {
                        "Z5" => zone_secs[4] += z.seconds,
                        "Z4" => zone_secs[3] += z.seconds,
                        "Z3" => zone_secs[2] += z.seconds,
                        "Z2" => zone_secs[1] += z.seconds,
                        _ => zone_secs[0] += z.seconds,
                    }
                }

                let is_focused = focus_activity_id.map(|fid| fid == act.id).unwrap_or(false);
                if sessions_json.len() < 18 || is_focused {
                    sessions_json.push(json!({
                        "id": act.id,
                        "date": act.iso_date,
                        "title": act.title,
                        "category": act.category,
                        "duration": act.duration_text,
                        "durationMin": act.duration_seconds / 60,
                        "distanceKm": (act.distance_km * 100.0).round() / 100.0,
                        "avgPace": act.avg_pace_text,
                        "avgHr": act.avg_hr,
                        "maxHr": act.max_hr,
                        "calories": act.calories_kcal,
                        "aerobicTe": act.aerobic_te,
                        "totalSets": act.total_sets,
                        "totalReps": act.total_reps,
                        "totalVolumeKg": act.total_volume_kg.round(),
                        "floorsClimbed": act.floors_climbed,
                        "isFocused": is_focused,
                    }));
                }
            }

            let total_count: usize = by_sport.values().map(|v| v.0).sum();
            let total_min: i32 = by_sport.values().map(|v| v.1).sum();
            let total_run_km: f64 = by_sport.get("run").map(|v| v.2).unwrap_or(0.0);
            let total_tonnage: f64 = by_sport.get("strength").map(|v| v.3).unwrap_or(0.0);
            let z_tot = zone_secs.iter().sum::<i32>().max(1) as f64;

            let payload = json!({
                "range": range_str,
                "totalSessions": total_count,
                "totalMinutes": total_min,
                "byCategory": by_sport.iter().map(|(k, v)| (k.clone(), json!({
                    "sessions": v.0,
                    "minutes": v.1,
                    "distanceKm": (v.2 * 100.0).round() / 100.0,
                    "tonnageKg": v.3.round(),
                    "caloriesKcal": v.4,
                }))).collect::<serde_json::Map<String, Value>>(),
                "muscleSetsDistribution": muscle_sets,
                "hrZoneMinutes": {
                    "Z1_Z2": (zone_secs[0] + zone_secs[1]) / 60,
                    "Z3": zone_secs[2] / 60,
                    "Z4": zone_secs[3] / 60,
                    "Z5": zone_secs[4] / 60,
                    "Z4PlusPct": (((zone_secs[3] + zone_secs[4]) as f64 / z_tot) * 100.0).round(),
                },
                "sessions": sessions_json,
            });
            let summary = format!(
                "共 {} 次训练 · 总计 {} 分钟 · 跑步 {:.1} km · 力量容量 {:.1} t",
                total_count,
                total_min,
                total_run_km,
                total_tonnage / 1000.0
            );
            (range_str, summary, payload)
        }
        "compare_periods" => {
            let span_days = (end - start).num_days().max(0) + 1;
            let prev_end = start - Duration::days(1);
            let prev_start = prev_end - Duration::days(span_days - 1);
            let cur = summarize_window_metrics(snapshot, cache, start, end);
            let prev = summarize_window_metrics(snapshot, cache, prev_start, prev_end);

            let delta_f = |k: &str| -> Option<f64> {
                let a = j_f64(cur.get(k))?;
                let b = j_f64(prev.get(k))?;
                Some(((a - b) * 10.0).round() / 10.0)
            };

            let d_sessions = cur["workoutsCount"].as_i64().unwrap_or(0) - prev["workoutsCount"].as_i64().unwrap_or(0);
            let d_mins = cur["workoutTotalMinutes"].as_i64().unwrap_or(0) - prev["workoutTotalMinutes"].as_i64().unwrap_or(0);
            let d_rhr = delta_f("avgRestingHrBpm");
            let d_hrv = delta_f("avgHrvMs");
            let d_run = delta_f("runDistanceKm");
            let d_ton = delta_f("strengthTonnageKg");

            let payload = json!({
                "currentPeriod": cur,
                "previousPeriod": prev,
                "deltas": {
                    "workoutsCountDelta": d_sessions,
                    "workoutMinutesDelta": d_mins,
                    "avgRestingHrDeltaBpm": d_rhr,
                    "avgHrvDeltaMs": d_hrv,
                    "avgStepsDelta": delta_f("avgDailySteps"),
                    "avgSleepHoursDelta": delta_f("avgSleepHours"),
                    "avgStressDelta": delta_f("avgStressScore"),
                    "runDistanceDeltaKm": d_run,
                    "strengthTonnageDeltaKg": d_ton,
                }
            });
            let args_desc = format!(
                "{} vs {}~{}",
                range_str,
                prev_start.format("%Y-%m-%d"),
                prev_end.format("%Y-%m-%d")
            );
            let summary = format!(
                "训练次数 {:+} · 时长 {:+}m · 跑量 {:+.1} km · 力量容量 {:+.1} t",
                d_sessions,
                d_mins,
                d_run.unwrap_or(0.0),
                d_ton.unwrap_or(0.0) / 1000.0
            );
            (args_desc, summary, payload)
        }
        "get_recovery_and_anomalies" => {
            let mut flags: Vec<String> = Vec::new();
            if snapshot.training_status.acwr > 1.35 {
                flags.push(format!("急慢性负荷比偏高 (ACWR {:.2} > 1.35)，存在过载疲劳风险", snapshot.training_status.acwr));
            } else if snapshot.training_status.acwr > 0.0 && snapshot.training_status.acwr < 0.8 {
                flags.push(format!("急慢性负荷比偏低 (ACWR {:.2} < 0.80)，近期训练刺激不足", snapshot.training_status.acwr));
            }
            if snapshot.body_battery.current_score > 0 && snapshot.body_battery.current_score < 35 {
                flags.push(format!("当前身体电量较低 ({}/100)，需优先保证今晚恢复与睡眠", snapshot.body_battery.current_score));
            }
            if snapshot.hrv.last_night_avg_ms > 0 && snapshot.hrv.baseline_low > 0 && snapshot.hrv.last_night_avg_ms < snapshot.hrv.baseline_low {
                flags.push(format!("昨晚 HRV ({} ms) 低于平衡下限 ({} ms)", snapshot.hrv.last_night_avg_ms, snapshot.hrv.baseline_low));
            }
            if snapshot.stress.average_score > 45 {
                flags.push(format!("今日平均压力偏高 ({} 分)", snapshot.stress.average_score));
            }

            // Check consecutive active days streak & lower-body vs upper-body strength balance
            let mut active_dates: Vec<NaiveDate> = snapshot
                .activities
                .iter()
                .filter_map(|a| NaiveDate::parse_from_str(&a.iso_date, "%Y-%m-%d").ok())
                .filter(|&d| d >= start && d <= end)
                .collect();
            active_dates.sort();
            active_dates.dedup();
            let mut max_streak = 0usize;
            let mut cur_streak = 0usize;
            for i in 0..active_dates.len() {
                if i == 0 || (active_dates[i] - active_dates[i - 1]).num_days() == 1 {
                    cur_streak += 1;
                } else {
                    cur_streak = 1;
                }
                max_streak = max_streak.max(cur_streak);
            }
            if max_streak >= 5 {
                flags.push(format!("区间内存在连续 {} 天无完全休息日训练", max_streak));
            }

            let mut upper_sets = 0;
            let mut lower_sets = 0;
            for act in &snapshot.activities {
                let d = parse_date_or(&act.iso_date, NaiveDate::from_ymd_opt(2000, 1, 1).unwrap());
                if d < start || d > end || act.category != "strength" {
                    continue;
                }
                for m in &act.muscle_activations {
                    if matches!(m.group.as_str(), "chest" | "back" | "shoulders" | "biceps" | "triceps") {
                        upper_sets += m.sets_count;
                    } else if matches!(m.group.as_str(), "quads" | "hamstrings" | "glutes" | "calves") {
                        lower_sets += m.sets_count;
                    }
                }
            }
            if upper_sets >= 12 && lower_sets == 0 {
                flags.push(format!("区间内力量训练上肢累计 {} 组，下肢力量组数为 0，建议补充下肢抗阻或靠爬楼/跑步平衡", upper_sets));
            }

            let payload = json!({
                "range": range_str,
                "flags": flags,
                "maxConsecutiveTrainingDays": max_streak,
                "activeDaysInWindow": active_dates.len(),
                "strengthBalance": { "upperBodySets": upper_sets, "lowerBodySets": lower_sets },
                "hrvBaseline": {
                    "lastNightMs": snapshot.hrv.last_night_avg_ms,
                    "low": snapshot.hrv.baseline_low,
                    "high": snapshot.hrv.baseline_high,
                }
            });
            let summary = if flags.is_empty() {
                format!("区间内恢复平稳，连续训练峰值 {} 天，无明显过载风险", max_streak)
            } else {
                format!("识别到 {} 项恢复/负荷提示（{}）", flags.len(), flags[0])
            };
            (range_str, summary, payload)
        }
        "get_schedule_context" => {
            let days_ahead = args.get("days_ahead").and_then(|v| v.as_i64()).unwrap_or(7).clamp(3, 14);
            let today = Local::now().date_naive();
            let upcoming: Vec<Value> = (1..=days_ahead)
                .map(|i| {
                    let d = today + Duration::days(i);
                    json!({
                        "isoDate": d.format("%Y-%m-%d").to_string(),
                        "weekday": d.format("%A").to_string(),
                    })
                })
                .collect();
            let recent_7: Vec<Value> = snapshot
                .activities
                .iter()
                .take(8)
                .map(|a| json!({ "date": a.iso_date, "title": a.title, "category": a.category, "duration": a.duration_text }))
                .collect();
            let synced_workouts: Vec<Value> = snapshot
                .structured_workouts
                .iter()
                .take(8)
                .map(|w| json!({ "title": w.title, "sport": w.sport, "duration": w.duration_text, "stepsSynced": w.steps_synced }))
                .collect();

            let payload = json!({
                "today": today.format("%Y-%m-%d").to_string(),
                "upcomingDates": upcoming,
                "recentWorkouts": recent_7,
                "existingStructuredWorkouts": synced_workouts,
                "readinessScore": snapshot.readiness.score,
                "acwr": snapshot.training_status.acwr,
            });
            let summary = format!(
                "已获取未来 {} 天日历空位、近 {} 次训练节奏与 {} 套佳明课表",
                days_ahead,
                recent_7.len(),
                synced_workouts.len()
            );
            (format!("未来 {days_ahead} 天"), summary, payload)
        }
        _ => (
            range_str,
            "未知工具调用".into(),
            json!({ "error": format!("Unknown tool: {tool_name}") }),
        ),
    }
}

fn tool_title_zh(name: &str, lang: &str) -> String {
    let en = lang == "en";
    match name {
        "get_biometric_overview" => if en { "Read Biometric Overview" } else { "读取生理与恢复指标概览" }.into(),
        "get_workout_breakdown" => if en { "Analyze Workout Breakdown" } else { "汇总训练明细与肌群/心率区间" }.into(),
        "compare_periods" => if en { "Compare Period-over-Period Deltas" } else { "对比上一同等周期的阶段差异" }.into(),
        "get_recovery_and_anomalies" => if en { "Check Recovery & Overload Risks" } else { "检测恢复异常与过载/失衡信号" }.into(),
        "get_schedule_context" => if en { "Inspect Upcoming Calendar Slots" } else { "读取近期训练节奏与未来排程空位" }.into(),
        _ => name.to_string(),
    }
}

fn openai_tool_definitions() -> Value {
    json!([
        {
            "type": "function",
            "function": {
                "name": "get_biometric_overview",
                "description": "Retrieve authentic Garmin biometric overview (readiness, ACWR load, resting HR, HRV, sleep, body battery, stress, steps, weight, SpO2, VO2 max) for a date range.",
                "parameters": {
                    "type": "object",
                    "properties": {
                        "start_date": { "type": "string", "description": "YYYY-MM-DD" },
                        "end_date": { "type": "string", "description": "YYYY-MM-DD" }
                    },
                    "required": ["start_date", "end_date"]
                }
            }
        },
        {
            "type": "function",
            "function": {
                "name": "get_workout_breakdown",
                "description": "Aggregate workouts by category (run, strength, other), total duration, distance, strength tonnage, muscle activations, and HR zones in a date range.",
                "parameters": {
                    "type": "object",
                    "properties": {
                        "start_date": { "type": "string", "description": "YYYY-MM-DD" },
                        "end_date": { "type": "string", "description": "YYYY-MM-DD" },
                        "category": { "type": "string", "description": "Optional filter: all | run | strength | other" }
                    },
                    "required": ["start_date", "end_date"]
                }
            }
        },
        {
            "type": "function",
            "function": {
                "name": "compare_periods",
                "description": "Compare selected period against the immediately preceding equal-length period for RHR, HRV, sleep, stress, steps, workout volume, run distance, and strength tonnage.",
                "parameters": {
                    "type": "object",
                    "properties": {
                        "start_date": { "type": "string", "description": "YYYY-MM-DD" },
                        "end_date": { "type": "string", "description": "YYYY-MM-DD" }
                    },
                    "required": ["start_date", "end_date"]
                }
            }
        },
        {
            "type": "function",
            "function": {
                "name": "get_recovery_and_anomalies",
                "description": "Detect overreaching (ACWR), HRV dips, low body battery, high stress, consecutive training streaks without rest, and strength upper/lower body imbalance.",
                "parameters": {
                    "type": "object",
                    "properties": {
                        "start_date": { "type": "string", "description": "YYYY-MM-DD" },
                        "end_date": { "type": "string", "description": "YYYY-MM-DD" }
                    },
                    "required": ["start_date", "end_date"]
                }
            }
        },
        {
            "type": "function",
            "function": {
                "name": "get_schedule_context",
                "description": "Get upcoming calendar dates, recent training sequence, and existing Garmin structured workouts to craft a realistic training schedule.",
                "parameters": {
                    "type": "object",
                    "properties": {
                        "days_ahead": { "type": "integer", "description": "Number of upcoming days to plan (3-14, default 7)" }
                    }
                }
            }
        }
    ])
}

fn anthropic_tool_definitions() -> Value {
    let openai = openai_tool_definitions();
    let arr: Vec<Value> = openai
        .as_array()
        .unwrap()
        .iter()
        .map(|item| {
            let f = &item["function"];
            json!({
                "name": f["name"],
                "description": f["description"],
                "input_schema": f["parameters"],
            })
        })
        .collect();
    Value::Array(arr)
}

fn gemini_tool_definitions() -> Value {
    let openai = openai_tool_definitions();
    let decls: Vec<Value> = openai
        .as_array()
        .unwrap()
        .iter()
        .map(|item| {
            let f = &item["function"];
            json!({
                "name": f["name"],
                "description": f["description"],
                "parameters": f["parameters"],
            })
        })
        .collect();
    json!([{ "functionDeclarations": decls }])
}

fn build_system_prompt(req: &AgentRunRequest, custom_persona: Option<&str>) -> String {
    let lang_rule = if req.lang == "en" {
        "Respond in concise, structured English."
    } else {
        "请使用专业、清晰、克制的简体中文回答（避免空洞鸡汤和营销话术，直接引用真实数值下结论）。"
    };
    let mut prompt = format!(
        "You are CarbonTrack AI Coach, a precision sports-science & biometric telemetry analyst running locally on the user's Mac.\n\
        Active analysis date window: {} to {} ({}).\n\
        Rules:\n\
        1. ALWAYS call the provided local telemetry tools first to inspect the user's authentic Garmin data before drawing conclusions. Never invent numbers that were not returned by a tool.\n\
        2. If a metric is missing or 0 (e.g. VO2 Max not synced, missing days), state that honestly instead of guessing.\n\
        3. Structure your final report with clear Markdown headings (##), bullet points, and concise Markdown tables where helpful.\n\
        4. Whenever the user asks for a training plan or schedule (or preset is `training_plan`), append a fenced block at the very end using EXACTLY the language tag `carbontrack-plan` containing a valid JSON array of daily workouts:\n\
        ```carbontrack-plan\n\
        [\n\
          {{\"isoDate\":\"YYYY-MM-DD\",\"title\":\"有氧恢复慢跑\",\"sport\":\"跑步\",\"durationText\":\"40 分钟\",\"targetIntensity\":\"Z2 心率 128-142 bpm\",\"rationale\":\"结合近期高力量负荷安排低冲击有氧\"}}\n\
        ]\n\
        ```\n\
        5. {}",
        req.start_date, req.end_date, req.range_label, lang_rule
    );
    if let Some(p) = custom_persona {
        let trimmed = p.trim();
        if !trimmed.is_empty() {
            prompt.push_str("\nAdditional user coaching preference: ");
            prompt.push_str(trimmed);
        }
    }
    prompt
}

/// Extracts optional ```carbontrack-plan [...] ``` JSON schedule block and returns (clean_markdown, workouts).
pub fn extract_proposed_plan(raw_markdown: &str) -> (String, Vec<AgentProposedWorkout>) {
    let re = regex::Regex::new(r"(?s)```carbontrack-plan\s*(\[.*?\])\s*```").unwrap();
    let Some(caps) = re.captures(raw_markdown) else {
        return (raw_markdown.trim().to_string(), Vec::new());
    };
    let json_str = caps.get(1).map(|m| m.as_str()).unwrap_or("[]");
    let parsed: Vec<AgentProposedWorkout> = serde_json::from_str(json_str).unwrap_or_default();
    let cleaned = re.replace(raw_markdown, "").trim().to_string();
    (cleaned, parsed)
}

fn preset_fallback_tools(preset: &str) -> Vec<&'static str> {
    match preset {
        "training_plan" => vec!["get_biometric_overview", "get_workout_breakdown", "get_recovery_and_anomalies", "get_schedule_context"],
        "period_compare" => vec!["get_biometric_overview", "compare_periods", "get_workout_breakdown"],
        "performance_review" => vec!["get_workout_breakdown", "get_biometric_overview", "get_recovery_and_anomalies"],
        _ => vec!["get_biometric_overview", "get_workout_breakdown", "compare_periods", "get_recovery_and_anomalies"],
    }
}

// ==================== MULTI-PROVIDER AGENT RUNNER ====================

fn emit_trace(app: &AppHandle, session_id: &str, step: &AgentTraceStep) {
    let _ = app.emit(
        "agent-trace-event",
        json!({ "sessionId": session_id, "step": step }),
    );
}

fn normalize_openai_url(base: &str) -> String {
    let b = base.trim().trim_end_matches('/');
    if b.ends_with("/chat/completions") {
        b.to_string()
    } else {
        format!("{b}/chat/completions")
    }
}

pub async fn test_connection(client: &Client, cfg: &AgentConfig) -> AgentConnectionTestResult {
    let t0 = Instant::now();
    if cfg.provider != "ollama" && cfg.api_key.trim().is_empty() {
        return AgentConnectionTestResult {
            ok: false,
            latency_ms: 0,
            message: "请先填写 API Key".into(),
        };
    }

    let res = match cfg.provider.as_str() {
        "anthropic" => {
            let url = format!("{}/messages", cfg.base_url.trim().trim_end_matches('/'));
            client
                .post(&url)
                .header("x-api-key", cfg.api_key.trim())
                .header("anthropic-version", "2023-06-01")
                .json(&json!({
                    "model": cfg.model.trim(),
                    "max_tokens": 12,
                    "messages": [{ "role": "user", "content": "ping" }]
                }))
                .send()
                .await
        }
        "gemini" => {
            let url = format!(
                "{}/models/{}:generateContent?key={}",
                cfg.base_url.trim().trim_end_matches('/'),
                cfg.model.trim(),
                cfg.api_key.trim()
            );
            client
                .post(&url)
                .json(&json!({
                    "contents": [{ "role": "user", "parts": [{ "text": "ping" }] }],
                    "generationConfig": { "maxOutputTokens": 12 }
                }))
                .send()
                .await
        }
        _ => {
            let url = normalize_openai_url(&cfg.base_url);
            let mut rb = client.post(&url).json(&json!({
                "model": cfg.model.trim(),
                "max_tokens": 12,
                "messages": [{ "role": "user", "content": "ping" }]
            }));
            if !cfg.api_key.trim().is_empty() {
                rb = rb.bearer_auth(cfg.api_key.trim());
            }
            rb.send().await
        }
    };

    let ms = t0.elapsed().as_millis() as u64;
    match res {
        Ok(resp) if resp.status().is_success() => AgentConnectionTestResult {
            ok: true,
            latency_ms: ms,
            message: format!("连接成功 ({} · {}ms)", cfg.model.trim(), ms),
        },
        Ok(resp) => {
            let code = resp.status().as_u16();
            let body = resp.text().await.unwrap_or_default();
            let snippet: String = body.chars().take(160).collect();
            AgentConnectionTestResult {
                ok: false,
                latency_ms: ms,
                message: format!("HTTP {code}: {snippet}"),
            }
        }
        Err(e) => AgentConnectionTestResult {
            ok: false,
            latency_ms: ms,
            message: format!("网络请求失败: {e}"),
        },
    }
}

pub async fn run_agent_turn(
    app: &AppHandle,
    client: &Client,
    cfg: &AgentConfig,
    snapshot: &TelemetrySnapshot,
    cache: &PersistedHistoryCache,
    existing_session: Option<AgentSession>,
    req: &AgentRunRequest,
    cancel_flag: &AtomicBool,
) -> Result<AgentSession, String> {
    if cfg.provider != "ollama" && cfg.api_key.trim().is_empty() {
        return Err("尚未配置 AI API Key，请先点击右上角或「偏好设置 (⌘,) → AI 与存储」完成配置。".into());
    }
    if cfg.model.trim().is_empty() || cfg.base_url.trim().is_empty() {
        return Err("AI Base URL 或模型名称不能为空。".into());
    }

    let now_iso = Local::now().to_rfc3339();
    let today = Local::now().date_naive();
    let start_d = parse_date_or(&req.start_date, today - Duration::days(13));
    let end_d = parse_date_or(&req.end_date, today);

    let mut session = existing_session.unwrap_or_else(|| {
        let title_prefix = match req.preset.as_str() {
            "health_check" => "综合健康与训练评估",
            "training_plan" => "定制训练计划",
            "period_compare" => "阶段性对比分析",
            "performance_review" => "运动表现与恢复复盘",
            _ => "AI 教练分析",
        };
        let short_prompt: String = req.prompt.trim().chars().take(20).collect();
        let title = if req.preset == "custom" && !short_prompt.is_empty() {
            short_prompt
        } else {
            format!("{} · {}", title_prefix, req.range_label)
        };
        AgentSession {
            id: Uuid::new_v4().to_string(),
            title,
            preset: req.preset.clone(),
            start_date: req.start_date.clone(),
            end_date: req.end_date.clone(),
            range_label: req.range_label.clone(),
            created_at_iso: now_iso.clone(),
            updated_at_iso: now_iso.clone(),
            storage_backend: "local".into(),
            report_file_path: None,
            messages: Vec::new(),
        }
    });

    session.start_date = req.start_date.clone();
    session.end_date = req.end_date.clone();
    session.range_label = req.range_label.clone();

    // Append user message
    session.messages.push(AgentMessage {
        id: Uuid::new_v4().to_string(),
        role: "user".into(),
        content: req.prompt.trim().to_string(),
        created_at_iso: now_iso.clone(),
        trace_steps: Vec::new(),
        proposed_plan: Vec::new(),
        provider_model: None,
        duration_ms: None,
    });

    let turn_t0 = Instant::now();
    let mut trace_steps: Vec<AgentTraceStep> = Vec::new();
    let system_prompt = build_system_prompt(req, cfg.custom_persona.as_deref());

    let raw_answer = match cfg.provider.as_str() {
        "anthropic" => {
            run_anthropic_loop(
                app,
                client,
                cfg,
                &session,
                &system_prompt,
                snapshot,
                cache,
                start_d,
                end_d,
                req,
                cancel_flag,
                &mut trace_steps,
            )
            .await?
        }
        "gemini" => {
            run_gemini_loop(
                app,
                client,
                cfg,
                &session,
                &system_prompt,
                snapshot,
                cache,
                start_d,
                end_d,
                req,
                cancel_flag,
                &mut trace_steps,
            )
            .await?
        }
        _ => {
            run_openai_loop(
                app,
                client,
                cfg,
                &session,
                &system_prompt,
                snapshot,
                cache,
                start_d,
                end_d,
                req,
                cancel_flag,
                &mut trace_steps,
            )
            .await?
        }
    };

    let (clean_md, proposed_plan) = extract_proposed_plan(&raw_answer);
    if !proposed_plan.is_empty() {
        let plan_step = AgentTraceStep {
            id: Uuid::new_v4().to_string(),
            kind: "plan_extract".into(),
            title: if req.lang == "en" { "Structured Training Plan Extracted".into() } else { "已解析可排程结构化训练计划".into() },
            tool_name: Some("plan_parser".into()),
            args_summary: format!("{} 项课表", proposed_plan.len()),
            output_summary: proposed_plan
                .iter()
                .take(3)
                .map(|p| format!("{} {}", p.iso_date.get(5..10).unwrap_or(&p.iso_date), p.title))
                .collect::<Vec<_>>()
                .join(" · "),
            raw_payload: serde_json::to_string_pretty(&proposed_plan).ok(),
            duration_ms: 1,
            status: "done".into(),
            timestamp_iso: Local::now().to_rfc3339(),
        };
        emit_trace(app, &session.id, &plan_step);
        trace_steps.push(plan_step);
    }

    let elapsed_ms = turn_t0.elapsed().as_millis() as u64;
    session.messages.push(AgentMessage {
        id: Uuid::new_v4().to_string(),
        role: "assistant".into(),
        content: clean_md,
        created_at_iso: Local::now().to_rfc3339(),
        trace_steps,
        proposed_plan,
        provider_model: Some(format!("{} · {}", cfg.provider, cfg.model.trim())),
        duration_ms: Some(elapsed_ms),
    });
    session.updated_at_iso = Local::now().to_rfc3339();
    Ok(session)
}

async fn run_openai_loop(
    app: &AppHandle,
    client: &Client,
    cfg: &AgentConfig,
    session: &AgentSession,
    system_prompt: &str,
    snapshot: &TelemetrySnapshot,
    cache: &PersistedHistoryCache,
    start_d: NaiveDate,
    end_d: NaiveDate,
    req: &AgentRunRequest,
    cancel_flag: &AtomicBool,
    trace_steps: &mut Vec<AgentTraceStep>,
) -> Result<String, String> {
    let url = normalize_openai_url(&cfg.base_url);
    let mut messages: Vec<Value> = vec![json!({ "role": "system", "content": system_prompt })];
    for m in &session.messages {
        messages.push(json!({ "role": m.role, "content": m.content }));
    }

    let tools = openai_tool_definitions();
    let mut use_tools = true;

    for round in 0..6 {
        if cancel_flag.load(Ordering::SeqCst) {
            return Err("分析已取消".into());
        }

        let mut body = json!({
            "model": cfg.model.trim(),
            "messages": messages,
            "temperature": 0.35,
        });
        if use_tools && round < 5 {
            body["tools"] = tools.clone();
            body["tool_choice"] = json!("auto");
        }

        let mut rb = client.post(&url).json(&body);
        if !cfg.api_key.trim().is_empty() {
            rb = rb.bearer_auth(cfg.api_key.trim());
        }
        let resp = rb.send().await.map_err(|e| format!("AI 接口请求失败: {e}"))?;
        let status = resp.status();
        let text = resp.text().await.unwrap_or_default();

        if !status.is_success() {
            // Graceful fallback for OpenAI-compatible proxies/models that don't support `tools`
            if use_tools && (status.as_u16() == 400 || status.as_u16() == 422) {
                use_tools = false;
                inject_precomputed_tool_context(
                    app,
                    &session.id,
                    &mut messages,
                    snapshot,
                    cache,
                    start_d,
                    end_d,
                    req,
                    trace_steps,
                );
                continue;
            }
            let snippet: String = text.chars().take(240).collect();
            return Err(format!("AI 接口返回 HTTP {}: {}", status.as_u16(), snippet));
        }

        let parsed: Value = serde_json::from_str(&text).map_err(|e| format!("解析 AI 响应 JSON 失败: {e}"))?;
        let msg_obj = parsed
            .pointer("/choices/0/message")
            .ok_or_else(|| "AI 响应缺少 choices[0].message".to_string())?;

        if let Some(tcalls) = msg_obj.get("tool_calls").and_then(|v| v.as_array()) {
            if !tcalls.is_empty() {
                messages.push(msg_obj.clone());
                for tc in tcalls {
                    let call_id = tc.get("id").and_then(|v| v.as_str()).unwrap_or("call_0").to_string();
                    let fn_name = tc.pointer("/function/name").and_then(|v| v.as_str()).unwrap_or("");
                    let fn_args_str = tc.pointer("/function/arguments").and_then(|v| v.as_str()).unwrap_or("{}");
                    let fn_args: Value = serde_json::from_str(fn_args_str).unwrap_or_else(|_| json!({}));

                    let step_id = Uuid::new_v4().to_string();
                    let t_tool = Instant::now();
                    let running_step = AgentTraceStep {
                        id: step_id.clone(),
                        kind: "tool_call".into(),
                        title: tool_title_zh(fn_name, &req.lang),
                        tool_name: Some(fn_name.to_string()),
                        args_summary: format!("{} ~ {}", req.start_date, req.end_date),
                        output_summary: if req.lang == "en" { "Reading local telemetry…".into() } else { "正在检索本地遥测数据…".into() },
                        raw_payload: None,
                        duration_ms: 0,
                        status: "running".into(),
                        timestamp_iso: Local::now().to_rfc3339(),
                    };
                    emit_trace(app, &session.id, &running_step);

                    let (args_summary, output_summary, payload) = execute_local_tool(
                        fn_name,
                        &fn_args,
                        snapshot,
                        cache,
                        start_d,
                        end_d,
                        req.focus_activity_id.as_deref(),
                    );
                    let raw_json = serde_json::to_string(&payload).unwrap_or_else(|_| "{}".into());
                    let done_step = AgentTraceStep {
                        id: step_id,
                        kind: "tool_call".into(),
                        title: tool_title_zh(fn_name, &req.lang),
                        tool_name: Some(fn_name.to_string()),
                        args_summary,
                        output_summary,
                        raw_payload: Some(raw_json.clone()),
                        duration_ms: t_tool.elapsed().as_millis().max(1) as u64,
                        status: "done".into(),
                        timestamp_iso: Local::now().to_rfc3339(),
                    };
                    emit_trace(app, &session.id, &done_step);
                    trace_steps.push(done_step);

                    messages.push(json!({
                        "role": "tool",
                        "tool_call_id": call_id,
                        "content": raw_json,
                    }));
                }
                continue;
            }
        }

        // If model skipped calling any tool on round 0 (common on smaller models), pre-collect local data once and re-synthesize!
        if round == 0 && trace_steps.is_empty() && use_tools {
            use_tools = false;
            inject_precomputed_tool_context(
                app,
                &session.id,
                &mut messages,
                snapshot,
                cache,
                start_d,
                end_d,
                req,
                trace_steps,
            );
            continue;
        }

        let content = msg_obj
            .get("content")
            .and_then(|v| v.as_str())
            .unwrap_or("")
            .trim()
            .to_string();
        if !content.is_empty() {
            let synth_step = AgentTraceStep {
                id: Uuid::new_v4().to_string(),
                kind: "synthesis".into(),
                title: if req.lang == "en" { "Synthesized Coaching Report".into() } else { "完成综合推理与报告生成".into() },
                tool_name: Some(cfg.model.trim().to_string()),
                args_summary: format!("{} 步数据取证", trace_steps.len()),
                output_summary: format!("生成 {} 字分析结论", content.chars().count()),
                raw_payload: None,
                duration_ms: 0,
                status: "done".into(),
                timestamp_iso: Local::now().to_rfc3339(),
            };
            emit_trace(app, &session.id, &synth_step);
            trace_steps.push(synth_step);
            return Ok(content);
        }
    }

    Err("AI 分析超过最大工具轮次仍未返回正文，请重试或更换模型。".into())
}

fn inject_precomputed_tool_context(
    app: &AppHandle,
    session_id: &str,
    messages: &mut Vec<Value>,
    snapshot: &TelemetrySnapshot,
    cache: &PersistedHistoryCache,
    start_d: NaiveDate,
    end_d: NaiveDate,
    req: &AgentRunRequest,
    trace_steps: &mut Vec<AgentTraceStep>,
) {
    let mut bundle = serde_json::Map::new();
    for tool_name in preset_fallback_tools(&req.preset) {
        let t0 = Instant::now();
        let (args_summary, output_summary, payload) = execute_local_tool(
            tool_name,
            &json!({ "start_date": req.start_date, "end_date": req.end_date }),
            snapshot,
            cache,
            start_d,
            end_d,
            req.focus_activity_id.as_deref(),
        );
        let raw_json = serde_json::to_string(&payload).unwrap_or_else(|_| "{}".into());
        let step = AgentTraceStep {
            id: Uuid::new_v4().to_string(),
            kind: "tool_call".into(),
            title: tool_title_zh(tool_name, &req.lang),
            tool_name: Some(tool_name.to_string()),
            args_summary,
            output_summary,
            raw_payload: Some(raw_json),
            duration_ms: t0.elapsed().as_millis().max(1) as u64,
            status: "done".into(),
            timestamp_iso: Local::now().to_rfc3339(),
        };
        emit_trace(app, session_id, &step);
        trace_steps.push(step);
        bundle.insert(tool_name.to_string(), payload);
    }
    let ctx_str = serde_json::to_string(&Value::Object(bundle)).unwrap_or_else(|_| "{}".into());
    messages.push(json!({
        "role": "user",
        "content": format!("Here is the verified local Garmin telemetry JSON extracted by CarbonTrack tools for {} ~ {}:\n```json\n{}\n```\nNow write the complete analysis based strictly on this data.", req.start_date, req.end_date, ctx_str)
    }));
}

async fn run_anthropic_loop(
    app: &AppHandle,
    client: &Client,
    cfg: &AgentConfig,
    session: &AgentSession,
    system_prompt: &str,
    snapshot: &TelemetrySnapshot,
    cache: &PersistedHistoryCache,
    start_d: NaiveDate,
    end_d: NaiveDate,
    req: &AgentRunRequest,
    cancel_flag: &AtomicBool,
    trace_steps: &mut Vec<AgentTraceStep>,
) -> Result<String, String> {
    let url = format!("{}/messages", cfg.base_url.trim().trim_end_matches('/'));
    let mut messages: Vec<Value> = session
        .messages
        .iter()
        .map(|m| json!({ "role": m.role, "content": m.content }))
        .collect();
    let tools = anthropic_tool_definitions();

    for round in 0..6 {
        if cancel_flag.load(Ordering::SeqCst) {
            return Err("分析已取消".into());
        }
        let body = json!({
            "model": cfg.model.trim(),
            "max_tokens": 2800,
            "system": system_prompt,
            "tools": tools,
            "messages": messages,
        });
        let resp = client
            .post(&url)
            .header("x-api-key", cfg.api_key.trim())
            .header("anthropic-version", "2023-06-01")
            .json(&body)
            .send()
            .await
            .map_err(|e| format!("Claude 接口请求失败: {e}"))?;
        let status = resp.status();
        let text = resp.text().await.unwrap_or_default();
        if !status.is_success() {
            let snippet: String = text.chars().take(240).collect();
            return Err(format!("Claude 接口返回 HTTP {}: {}", status.as_u16(), snippet));
        }
        let parsed: Value = serde_json::from_str(&text).map_err(|e| format!("解析 Claude 响应失败: {e}"))?;
        let blocks = parsed.get("content").and_then(|v| v.as_array()).cloned().unwrap_or_default();
        let mut tool_results = Vec::new();
        let mut text_parts = Vec::new();

        for blk in &blocks {
            match blk.get("type").and_then(|v| v.as_str()) {
                Some("text") => {
                    if let Some(t) = blk.get("text").and_then(|v| v.as_str()) {
                        text_parts.push(t.to_string());
                    }
                }
                Some("tool_use") => {
                    let id = blk.get("id").and_then(|v| v.as_str()).unwrap_or("tu_0").to_string();
                    let name = blk.get("name").and_then(|v| v.as_str()).unwrap_or("");
                    let input = blk.get("input").cloned().unwrap_or_else(|| json!({}));
                    let t_tool = Instant::now();
                    let (args_summary, output_summary, payload) = execute_local_tool(
                        name,
                        &input,
                        snapshot,
                        cache,
                        start_d,
                        end_d,
                        req.focus_activity_id.as_deref(),
                    );
                    let raw_json = serde_json::to_string(&payload).unwrap_or_else(|_| "{}".into());
                    let step = AgentTraceStep {
                        id: Uuid::new_v4().to_string(),
                        kind: "tool_call".into(),
                        title: tool_title_zh(name, &req.lang),
                        tool_name: Some(name.to_string()),
                        args_summary,
                        output_summary,
                        raw_payload: Some(raw_json.clone()),
                        duration_ms: t_tool.elapsed().as_millis().max(1) as u64,
                        status: "done".into(),
                        timestamp_iso: Local::now().to_rfc3339(),
                    };
                    emit_trace(app, &session.id, &step);
                    trace_steps.push(step);
                    tool_results.push(json!({
                        "type": "tool_result",
                        "tool_use_id": id,
                        "content": raw_json,
                    }));
                }
                _ => {}
            }
        }

        if !tool_results.is_empty() && round < 5 {
            messages.push(json!({ "role": "assistant", "content": blocks }));
            messages.push(json!({ "role": "user", "content": tool_results }));
            continue;
        }
        let joined = text_parts.join("\n").trim().to_string();
        if !joined.is_empty() {
            return Ok(joined);
        }
    }
    Err("Claude 分析未返回正文".into())
}

async fn run_gemini_loop(
    app: &AppHandle,
    client: &Client,
    cfg: &AgentConfig,
    session: &AgentSession,
    system_prompt: &str,
    snapshot: &TelemetrySnapshot,
    cache: &PersistedHistoryCache,
    start_d: NaiveDate,
    end_d: NaiveDate,
    req: &AgentRunRequest,
    cancel_flag: &AtomicBool,
    trace_steps: &mut Vec<AgentTraceStep>,
) -> Result<String, String> {
    let url = format!(
        "{}/models/{}:generateContent?key={}",
        cfg.base_url.trim().trim_end_matches('/'),
        cfg.model.trim(),
        cfg.api_key.trim()
    );
    let mut contents: Vec<Value> = session
        .messages
        .iter()
        .map(|m| {
            json!({
                "role": if m.role == "assistant" { "model" } else { "user" },
                "parts": [{ "text": m.content }]
            })
        })
        .collect();
    let tools = gemini_tool_definitions();

    for round in 0..6 {
        if cancel_flag.load(Ordering::SeqCst) {
            return Err("分析已取消".into());
        }
        let body = json!({
            "systemInstruction": { "parts": [{ "text": system_prompt }] },
            "contents": contents,
            "tools": tools,
            "generationConfig": { "temperature": 0.35 }
        });
        let resp = client
            .post(&url)
            .json(&body)
            .send()
            .await
            .map_err(|e| format!("Gemini 接口请求失败: {e}"))?;
        let status = resp.status();
        let text = resp.text().await.unwrap_or_default();
        if !status.is_success() {
            let snippet: String = text.chars().take(240).collect();
            return Err(format!("Gemini 接口返回 HTTP {}: {}", status.as_u16(), snippet));
        }
        let parsed: Value = serde_json::from_str(&text).map_err(|e| format!("解析 Gemini 响应失败: {e}"))?;
        let parts = parsed
            .pointer("/candidates/0/content/parts")
            .and_then(|v| v.as_array())
            .cloned()
            .unwrap_or_default();

        let mut fn_responses = Vec::new();
        let mut text_parts = Vec::new();
        for pt in &parts {
            if let Some(t) = pt.get("text").and_then(|v| v.as_str()) {
                text_parts.push(t.to_string());
            }
            if let Some(fc) = pt.get("functionCall") {
                let name = fc.get("name").and_then(|v| v.as_str()).unwrap_or("");
                let args = fc.get("args").cloned().unwrap_or_else(|| json!({}));
                let t_tool = Instant::now();
                let (args_summary, output_summary, payload) = execute_local_tool(
                    name,
                    &args,
                    snapshot,
                    cache,
                    start_d,
                    end_d,
                    req.focus_activity_id.as_deref(),
                );
                let raw_json = serde_json::to_string(&payload).unwrap_or_else(|_| "{}".into());
                let step = AgentTraceStep {
                    id: Uuid::new_v4().to_string(),
                    kind: "tool_call".into(),
                    title: tool_title_zh(name, &req.lang),
                    tool_name: Some(name.to_string()),
                    args_summary,
                    output_summary,
                    raw_payload: Some(raw_json),
                    duration_ms: t_tool.elapsed().as_millis().max(1) as u64,
                    status: "done".into(),
                    timestamp_iso: Local::now().to_rfc3339(),
                };
                emit_trace(app, &session.id, &step);
                trace_steps.push(step);
                fn_responses.push(json!({
                    "functionResponse": {
                        "name": name,
                        "response": payload,
                    }
                }));
            }
        }

        if !fn_responses.is_empty() && round < 5 {
            contents.push(json!({ "role": "model", "parts": parts }));
            contents.push(json!({ "role": "user", "parts": fn_responses }));
            continue;
        }
        let joined = text_parts.join("\n").trim().to_string();
        if !joined.is_empty() {
            return Ok(joined);
        }
    }
    Err("Gemini 分析未返回正文".into())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::demo::make_demo_snapshot;

    #[test]
    fn test_local_agent_tools_and_plan_extraction() {
        let snap = make_demo_snapshot();
        let cache = PersistedHistoryCache::default();
        let end = Local::now().date_naive();
        let start = end - Duration::days(13);

        let (_, bio_summary, bio_json) = execute_local_tool(
            "get_biometric_overview",
            &json!({}),
            &snap,
            &cache,
            start,
            end,
            None,
        );
        assert!(bio_summary.contains("准备度"));
        assert!(bio_json.pointer("/latestSnapshot/readiness/score").is_some());

        let (_, wk_summary, _) = execute_local_tool(
            "get_workout_breakdown",
            &json!({}),
            &snap,
            &cache,
            start,
            end,
            None,
        );
        assert!(wk_summary.contains("次训练"));

        let (_, cmp_summary, cmp_json) = execute_local_tool(
            "compare_periods",
            &json!({}),
            &snap,
            &cache,
            start,
            end,
            None,
        );
        assert!(cmp_summary.contains("训练次数"));
        assert!(cmp_json.pointer("/deltas/workoutsCountDelta").is_some());

        let sample_md = "## 下周建议\n\n保持轻松跑。\n\n```carbontrack-plan\n[{\"isoDate\":\"2026-12-31\",\"title\":\"轻松恢复跑\",\"sport\":\"跑步\",\"durationText\":\"35 分钟\",\"targetIntensity\":\"Z2\",\"rationale\":\"排酸恢复\"}]\n```\n";
        let (clean, plan) = extract_proposed_plan(sample_md);
        assert_eq!(plan.len(), 1);
        assert_eq!(plan[0].title, "轻松恢复跑");
        assert!(!clean.contains("carbontrack-plan"));
    }

    #[test]
    fn test_local_and_icloud_session_merge_and_markdown_export() {
        let tmp_base = std::env::temp_dir().join(format!("carbontrack_agent_test_{}", Uuid::new_v4().simple()));
        let local_root = tmp_base.join("local");
        let icloud_root = tmp_base.join("icloud");

        let s1 = AgentSession {
            id: "sess-001".into(),
            title: "近14天评估".into(),
            preset: "health_check".into(),
            start_date: "2026-12-17".into(),
            end_date: "2026-12-30".into(),
            range_label: "近 14 天".into(),
            created_at_iso: "2026-12-30T10:00:00+08:00".into(),
            updated_at_iso: "2026-12-30T10:00:00+08:00".into(),
            storage_backend: "local".into(),
            report_file_path: None,
            messages: vec![],
        };
        let mut s1_newer = s1.clone();
        s1_newer.storage_backend = "icloud".into();
        s1_newer.updated_at_iso = "2026-12-30T12:00:00+08:00".into();

        let md_local = save_session_into_root(&local_root, &s1).unwrap();
        assert!(md_local.exists());
        let md_ic = save_session_into_root(&icloud_root, &s1_newer).unwrap();
        assert!(md_ic.exists());

        let merged = list_sessions_from_roots(&local_root, Some(&icloud_root));
        assert_eq!(merged.len(), 1);
        assert_eq!(merged[0].storage_backend, "icloud");

        let _ = fs::remove_dir_all(&tmp_base);
    }
}
