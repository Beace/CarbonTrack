use serde::{Deserialize, Serialize};
use std::collections::HashMap;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum GarminRegion {
    China,
    Global,
}

impl Default for GarminRegion {
    fn default() -> Self {
        Self::China
    }
}

impl GarminRegion {
    pub fn domain_suffix(&self) -> &'static str {
        match self {
            Self::China => "garmin.cn",
            Self::Global => "garmin.com",
        }
    }

    pub fn sso_host(&self) -> &'static str {
        match self {
            Self::China => "sso.garmin.cn",
            Self::Global => "sso.garmin.com",
        }
    }

    pub fn di_auth_host(&self) -> &'static str {
        match self {
            Self::China => "diauth.garmin.cn",
            Self::Global => "diauth.garmin.com",
        }
    }

    pub fn connect_api_host(&self) -> &'static str {
        match self {
            Self::China => "connectapi.garmin.cn",
            Self::Global => "connectapi.garmin.com",
        }
    }

    pub fn personal_api_host(&self) -> &'static str {
        match self {
            Self::China => "personal.connectapi.garmin.cn",
            Self::Global => "personal.connectapi.garmin.com",
        }
    }

    pub fn mobile_service_url(&self) -> &'static str {
        match self {
            Self::China => "https://mobile.integration.garmin.cn/gcm/android",
            Self::Global => "https://mobile.integration.garmin.com/gcm/android",
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum GarminAuthMethod {
    DiOAuth2,
    Oauth1Preauthorized,
    PersonalApiKey,
    ManualBearer,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct GarminSession {
    pub region: GarminRegion,
    pub auth_method: GarminAuthMethod,
    pub access_token: String,
    pub refresh_token: Option<String>,
    pub expires_at_epoch: i64,
    pub client_id: Option<String>,
    pub personal_api_key: Option<String>,
    pub oauth1_token: Option<String>,
    pub oauth1_token_secret: Option<String>,
    pub consumer_key: Option<String>,
    pub consumer_secret: Option<String>,
    pub display_name: Option<String>,
    pub full_name: Option<String>,
    pub avatar_url: Option<String>,
    pub user_profile_pk: Option<i64>,
    pub user_level: Option<i32>,
    pub user_point: Option<i32>,
    pub level_point_threshold: Option<i32>,
}

impl GarminSession {
    pub fn is_expired(&self) -> bool {
        let now = chrono::Utc::now().timestamp();
        now + 120 >= self.expires_at_epoch
    }

    pub fn api_gateway(&self) -> String {
        match self.auth_method {
            GarminAuthMethod::PersonalApiKey => format!("https://{}", self.region.personal_api_host()),
            _ => format!("https://{}", self.region.connect_api_host()),
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ReadinessFactor {
    pub id: String,
    pub label: String,
    pub value_text: String,
    pub status_text: String,
    pub score: i32,
}

fn default_true() -> bool {
    true
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ReadinessTelemetry {
    pub score: i32,
    #[serde(default = "default_true")]
    pub has_score: bool,
    #[serde(default)]
    pub source_label: String,
    #[serde(default)]
    pub sleep_history_nights: i32,
    pub tier_label: String,
    pub headline_advice: String,
    pub is_synthesized_for_fr255: bool,
    pub factors: Vec<ReadinessFactor>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BodyBatteryEvent {
    pub id: String,
    pub time_text: String,
    pub title: String,
    pub delta_score: i32,
    pub category: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BodyBatteryTelemetry {
    pub current_score: i32,
    pub highest_score: i32,
    pub lowest_score: i32,
    pub status_label: String,
    pub sleep_charge: i32,
    pub activity_drain: i32,
    pub series: Vec<f64>,
    pub events: Vec<BodyBatteryEvent>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TrainingLoadTelemetry {
    pub short_status_word: String,
    pub status_label: String,
    pub acwr: f64,
    pub seven_day_load: i32,
    pub chronic_load: i32,
    pub low_aerobic_pct: i32,
    pub high_aerobic_pct: i32,
    pub anaerobic_pct: i32,
    #[serde(default)]
    pub is_synced_from_device: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct HeartRateTelemetry {
    pub current_bpm: i32,
    pub resting_bpm: i32,
    pub seven_day_resting_avg_bpm: i32,
    pub peak_bpm: i32,
    pub min_bpm: i32,
    pub sample_count: i32,
    pub latest_sample_time_text: Option<String>,
    pub series: Vec<f64>,
    pub last_four_hours_series: Vec<f64>,
    pub x_axis_labels: Vec<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CaloriesTelemetry {
    pub total_kcal: i32,
    pub active_kcal: i32,
    pub bmr_kcal: i32,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct StressTelemetry {
    pub average_score: i32,
    pub max_score: i32,
    pub rest_duration_text: String,
    pub low_duration_text: String,
    pub medium_duration_text: String,
    pub high_duration_text: String,
    pub rest_fraction: f64,
    pub low_fraction: f64,
    pub medium_high_fraction: f64,
    pub stress_series: Vec<f64>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SleepStageBlock {
    pub id: String,
    pub kind: String, // "deep" | "light" | "rem" | "awake"
    pub weight: f64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SleepTelemetry {
    pub score: i32,
    pub total_duration_text: String,
    pub deep_duration_text: String,
    pub light_duration_text: String,
    pub rem_duration_text: String,
    pub bedtime_text: String,
    pub wake_time_text: String,
    pub recommended_duration_text: String,
    pub stages: Vec<SleepStageBlock>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct HrvBaselinePoint {
    pub date: String,
    pub value: f64,
    pub baseline_low: f64,
    pub baseline_high: f64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct HrvTelemetry {
    pub last_night_avg_ms: i32,
    pub status_label: String,
    pub baseline_low: i32,
    pub baseline_high: i32,
    pub baseline_text: String,
    pub series: Vec<f64>,
    pub daily_points: Vec<HrvBaselinePoint>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct StepGoalDay {
    pub id: String,
    pub short_weekday: String,
    pub steps: i32,
    pub goal: i32,
    pub is_today: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct StepsTelemetry {
    pub total_steps: i32,
    pub daily_goal: i32,
    pub distance_km: f64,
    pub floors_climbed: i32,
    pub intensity_minutes: i32,
    pub hourly_bars: Vec<i32>,
    pub recent_week_days: Vec<StepGoalDay>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BodyCompositionTelemetry {
    pub weight_kg: f64,
    pub goal_weight_kg: Option<f64>,
    pub delta_kg: f64,
    pub bmi: f64,
    pub updated_date_text: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct FitnessAgeTelemetry {
    pub fitness_age: f64,
    pub chronological_age: i32,
    pub achievable_age: f64,
    pub rhr: i32,
    pub vigorous_minutes_avg: i32,
    pub updated_date_text: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Spo2RespirationTelemetry {
    pub average_spo2: i32,
    pub lowest_spo2: i32,
    pub sleep_spo2: i32,
    pub waking_respiration: f64,
    pub sleep_respiration: f64,
    pub spo2_series: Vec<f64>,
    pub respiration_series: Vec<f64>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct HydrationTelemetry {
    pub intake_ml: i32,
    pub goal_ml: i32,
    pub sweat_loss_ml: i32,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PerformanceTelemetry {
    pub vo2_max: f64,
    pub lt_pace_text: String,
    pub lt_heart_rate_text: String,
    pub five_k_time: String,
    pub five_k_pace: String,
    pub ten_k_time: String,
    pub ten_k_pace: String,
    pub half_time: String,
    pub half_pace: String,
    pub full_time: String,
    pub full_pace: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WeeklyVolumeBucket {
    pub label: String,
    pub distance_km: f64,
    pub hours: f64,
    pub load: i32,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ActivityMetricPair {
    pub id: String,
    pub label: String,
    pub value: String,
    pub accent: String, // "neutral" | "primary" | "secondary" | "tertiary" | "hr"
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RoutePoint {
    pub lat: f64,
    pub lon: f64,
    pub speed_mps: f64,
    pub hr: f64,
    pub alt: f64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct HrZoneBucket {
    pub zone_label: String,
    pub seconds: i32,
    pub fraction: f64,
    pub accent: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LapSplitItem {
    pub lap_index: i32,
    pub distance_text: String,
    pub pace_text: String,
    pub avg_hr: i32,
    pub avg_power_text: String,
    pub is_fastest: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct MuscleActivation {
    pub group: String, // chest | shoulders | back | biceps | triceps | core | glutes | quads | hamstrings | calves
    pub intensity: f64,
    pub sets_count: i32,
    pub reps_count: i32,
    pub is_primary: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct StrengthSetItem {
    pub id: i32,
    pub set_number_text: String,
    pub raw_category: String,
    pub exercise_name: String,
    pub confidence_text: String,
    pub weight_kg: f64,
    pub reps_count: i32,
    pub work_seconds: i32,
    pub rest_seconds: i32,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ActivityItem {
    pub id: String,
    pub sport_type_key: String,
    pub category: String,     // "run" | "strength" | "cycling" | "other"
    pub detail_kind: String,  // "run" | "strength" | "none"
    pub title: String,
    pub subtitle: String,
    pub date_group_title: String,
    pub iso_date: String,
    pub weekday_text: String,
    pub benefit_badge: String,
    pub aerobic_te: f64,
    pub anaerobic_te: f64,
    pub calories_kcal: i32,
    pub distance_km: f64,
    pub duration_seconds: i32,
    pub duration_text: String,
    pub avg_pace_text: String,
    pub avg_hr: i32,
    pub max_hr: i32,
    pub avg_power_w: i32,
    pub elevation_gain_m: i32,
    #[serde(default)]
    pub floors_climbed: i32,
    pub cadence_spm: i32,
    pub gct_ms: i32,
    pub gear_name: Option<String>,
    pub weather_summary: Option<String>,
    pub metrics: Vec<ActivityMetricPair>,
    pub hr_series: Vec<f64>,
    pub power_series: Vec<f64>,
    pub pace_speed_series: Vec<f64>,
    pub elevation_series: Vec<f64>,
    pub cadence_series: Vec<f64>,
    pub gct_series: Vec<f64>,
    pub route_points: Vec<RoutePoint>,
    pub hr_zones: Vec<HrZoneBucket>,
    pub splits: Vec<LapSplitItem>,
    pub total_sets: i32,
    pub total_reps: i32,
    pub total_volume_kg: f64,
    pub work_duration_text: String,
    pub muscle_activations: Vec<MuscleActivation>,
    pub strength_sets: Vec<StrengthSetItem>,
}

fn default_one_i32() -> i32 {
    1
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PersonalRecordItem {
    pub id: String,
    pub category: String,
    pub title: String,
    pub value_text: String,
    pub detail_text: String,
    pub date_text: String,
    #[serde(default)]
    pub activity_id: Option<String>,
    #[serde(default)]
    pub type_id: i32,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct EarnedBadgeItem {
    pub id: String,
    pub title: String,
    pub points: i32,
    pub date_text: String,
    pub accent: String,
    #[serde(default = "default_one_i32")]
    pub earned_count: i32,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct GearItem {
    pub id: String,
    pub brand_name: String,
    pub model_name: String,
    pub display_name: String,
    pub gear_type: String,
    pub total_distance_km: f64,
    pub max_distance_km: f64,
    pub total_activities: i32,
    pub first_use_date_text: String,
    #[serde(default)]
    pub is_retired: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WorkoutStepItem {
    pub id: String,
    pub phase: String, // "warmup" | "interval" | "recovery" | "cooldown"
    pub title: String,
    pub duration_or_dist: String,
    pub target_text: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct StructuredWorkoutItem {
    pub id: String,
    pub title: String,
    pub sport: String,
    pub duration_text: String,
    pub load_estimate: i32,
    pub summary: String,
    pub recommended_for_readiness: bool,
    #[serde(default = "default_true")]
    pub steps_synced: bool,
    pub steps: Vec<WorkoutStepItem>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CalendarDayEntry {
    pub id: String,
    pub iso_date: String,
    pub title: String,
    pub kind: String, // "run" | "strength" | "other" | "planned"
    pub metric_text: String,
    pub distance_km: f64,
    pub duration_minutes: i32,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TelemetrySnapshot {
    #[serde(default)]
    pub schema_version: u32,
    pub is_demo_data: bool,
    pub is_connected: bool,
    pub region: GarminRegion,
    pub last_updated_iso: String,
    pub user_initial: String,
    pub user_full_name: String,
    pub user_display_name: Option<String>,
    pub user_avatar_url: Option<String>,
    pub user_level: i32,
    pub user_points: i32,
    #[serde(default)]
    pub user_current_tier_min_points: i32,
    pub user_next_level_points: i32,
    pub device_short_label: String,
    pub device_model_code: String,
    pub date_header_text: String,
    pub short_date_text: String,
    pub watch_last_sync_time_text: Option<String>,

    pub readiness: ReadinessTelemetry,
    pub body_battery: BodyBatteryTelemetry,
    pub training_status: TrainingLoadTelemetry,
    pub heart_rate: HeartRateTelemetry,
    pub calories: CaloriesTelemetry,
    pub stress: StressTelemetry,
    pub sleep: SleepTelemetry,
    pub hrv: HrvTelemetry,
    pub steps: StepsTelemetry,
    pub body_composition: BodyCompositionTelemetry,
    pub fitness_age: FitnessAgeTelemetry,
    pub spo2_respiration: Spo2RespirationTelemetry,
    pub hydration: HydrationTelemetry,
    pub performance: PerformanceTelemetry,
    pub weekly_volumes: Vec<WeeklyVolumeBucket>,
    pub activities: Vec<ActivityItem>,
    pub personal_records: Vec<PersonalRecordItem>,
    pub earned_badges: Vec<EarnedBadgeItem>,
    pub gear_items: Vec<GearItem>,
    pub structured_workouts: Vec<StructuredWorkoutItem>,
    pub calendar_entries: Vec<CalendarDayEntry>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct MetricTrendPoint {
    pub id: String,
    pub date_label: String,
    pub primary_value: f64,
    pub secondary_value: Option<f64>,
    pub goal_value: Option<f64>,
    pub summary_text: String,
    #[serde(default)]
    pub is_missing: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct MetricTrendDataset {
    pub metric: String,
    pub range: String,
    pub selected_year: Option<i32>,
    pub is_historical_year: bool,
    pub primary_legend: String,
    pub secondary_legend: Option<String>,
    pub unit: String,
    pub average_label: String,
    pub average_value: String,
    pub high_label: String,
    pub high_value: String,
    pub low_label: String,
    pub low_value: String,
    pub extra_label: String,
    pub extra_value: String,
    #[serde(default)]
    pub valid_days: i32,
    #[serde(default)]
    pub total_days: i32,
    #[serde(default)]
    pub is_demo_fallback: bool,
    pub points: Vec<MetricTrendPoint>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PersistedHistoryCache {
    pub daily_summaries: HashMap<String, serde_json::Value>,
    pub datasets: HashMap<String, MetricTrendDataset>,
}

// ==================== LIGHTWEIGHT AI COACH AGENT & LOCAL / ICLOUD STORAGE ====================

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AgentConfig {
    pub provider: String, // "openai" | "deepseek" | "anthropic" | "gemini" | "ollama" | "custom"
    pub api_key: String,  // Strictly stored locally (0600), NEVER synced to iCloud
    pub base_url: String,
    pub model: String,
    pub storage_mode: String, // "auto_icloud" | "local_only"
    #[serde(default)]
    pub custom_persona: Option<String>,
}

impl Default for AgentConfig {
    fn default() -> Self {
        Self {
            provider: "deepseek".into(),
            api_key: String::new(),
            base_url: "https://api.deepseek.com/v1".into(),
            model: "deepseek-chat".into(),
            storage_mode: "auto_icloud".into(),
            custom_persona: None,
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AgentStorageStatus {
    pub icloud_available: bool,
    pub active_backend: String, // "icloud" | "local"
    pub active_dir: String,
    pub local_dir: String,
    pub icloud_dir: Option<String>,
    pub session_count: usize,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AgentTraceStep {
    pub id: String,
    pub kind: String, // "tool_call" | "synthesis" | "plan_extract" | "fallback" | "error"
    pub title: String,
    #[serde(default)]
    pub tool_name: Option<String>,
    pub args_summary: String,
    pub output_summary: String,
    #[serde(default)]
    pub raw_payload: Option<String>,
    pub duration_ms: u64,
    pub status: String, // "running" | "done" | "error"
    pub timestamp_iso: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AgentProposedWorkout {
    pub iso_date: String,
    pub title: String,
    pub sport: String,
    pub duration_text: String,
    pub target_intensity: String,
    pub rationale: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AgentMessage {
    pub id: String,
    pub role: String, // "user" | "assistant"
    pub content: String,
    pub created_at_iso: String,
    #[serde(default)]
    pub trace_steps: Vec<AgentTraceStep>,
    #[serde(default)]
    pub proposed_plan: Vec<AgentProposedWorkout>,
    #[serde(default)]
    pub provider_model: Option<String>,
    #[serde(default)]
    pub duration_ms: Option<u64>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AgentSession {
    pub id: String,
    pub title: String,
    pub preset: String, // "health_check" | "training_plan" | "period_compare" | "performance_review" | "custom"
    pub start_date: String,
    pub end_date: String,
    pub range_label: String,
    pub created_at_iso: String,
    pub updated_at_iso: String,
    pub storage_backend: String, // "icloud" | "local"
    #[serde(default)]
    pub report_file_path: Option<String>,
    pub messages: Vec<AgentMessage>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AgentRunRequest {
    pub session_id: Option<String>,
    pub preset: String,
    pub prompt: String,
    pub start_date: String,
    pub end_date: String,
    pub range_label: String,
    pub lang: String,
    #[serde(default)]
    pub focus_activity_id: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AgentConnectionTestResult {
    pub ok: bool,
    pub latency_ms: u64,
    pub message: String,
}
