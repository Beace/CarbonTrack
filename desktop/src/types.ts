export type GarminRegion = "china" | "global";
export type LanguageMode = "system" | "zh" | "en";
export type ResolvedLanguage = "zh" | "en";
export type AppearanceMode = "system" | "dark" | "light";
export type LayoutDensity = "spacious" | "compact";
export type MotionPreference = "fluid" | "reduced";
export type WorkspaceTab = "today" | "activities" | "trends" | "hub" | "coach";

export interface DesignPreferences {
  density: LayoutDensity;
  showCarbonWeave: boolean;
  motionPref: MotionPreference;
}

export type HomeMetricKind =
  | "heartRate"
  | "hrv"
  | "runDistance"
  | "bodyBattery"
  | "stress"
  | "steps"
  | "sleep"
  | "calories"
  | "weight"
  | "fitnessAge"
  | "trainingLoad"
  | "spo2"
  | "hydration";

export type MetricTimeRange = "1D" | "7D" | "1M" | "3M" | "6M" | "1Y";

export interface ReadinessFactor {
  id: string;
  label: string;
  valueText: string;
  statusText: string;
  score: number;
}

export interface ReadinessTelemetry {
  score: number;
  hasScore?: boolean;
  sourceLabel?: string;
  sleepHistoryNights?: number;
  tierLabel: string;
  headlineAdvice: string;
  isSynthesizedForFr255: boolean;
  factors: ReadinessFactor[];
}

export interface BodyBatteryEvent {
  id: string;
  timeText: string;
  title: string;
  deltaScore: number;
  category: string;
}

export interface BodyBatteryTelemetry {
  currentScore: number;
  highestScore: number;
  lowestScore: number;
  statusLabel: string;
  sleepCharge: number;
  activityDrain: number;
  series: number[];
  events: BodyBatteryEvent[];
}

export interface TrainingLoadTelemetry {
  shortStatusWord: string;
  statusLabel: string;
  acwr: number;
  sevenDayLoad: number;
  chronicLoad: number;
  lowAerobicPct: number;
  highAerobicPct: number;
  anaerobicPct: number;
  isSyncedFromDevice?: boolean;
}

export interface HeartRateTelemetry {
  currentBpm: number;
  restingBpm: number;
  sevenDayRestingAvgBpm: number;
  peakBpm: number;
  minBpm: number;
  sampleCount: number;
  latestSampleTimeText?: string | null;
  series: number[];
  lastFourHoursSeries: number[];
  xAxisLabels: string[];
}

export interface CaloriesTelemetry {
  totalKcal: number;
  activeKcal: number;
  bmrKcal: number;
}

export interface StressTelemetry {
  averageScore: number;
  maxScore: number;
  restDurationText: string;
  lowDurationText: string;
  mediumDurationText: string;
  highDurationText: string;
  restFraction: number;
  lowFraction: number;
  mediumHighFraction: number;
  stressSeries: number[];
}

export interface SleepStageBlock {
  id: string;
  kind: "deep" | "light" | "rem" | "awake" | string;
  weight: number;
}

export interface SleepTelemetry {
  score: number;
  totalDurationText: string;
  deepDurationText: string;
  lightDurationText: string;
  remDurationText: string;
  bedtimeText: string;
  wakeTimeText: string;
  recommendedDurationText: string;
  stages: SleepStageBlock[];
}

export interface HrvBaselinePoint {
  date: string;
  value: number;
  baselineLow: number;
  baselineHigh: number;
}

export interface HrvTelemetry {
  lastNightAvgMs: number;
  statusLabel: string;
  baselineLow: number;
  baselineHigh: number;
  baselineText: string;
  series: number[];
  dailyPoints: HrvBaselinePoint[];
}

export interface StepGoalDay {
  id: string;
  shortWeekday: string;
  steps: number;
  goal: number;
  isToday: boolean;
}

export interface StepsTelemetry {
  totalSteps: number;
  dailyGoal: number;
  distanceKm: number;
  floorsClimbed: number;
  intensityMinutes: number;
  hourlyBars: number[];
  recentWeekDays: StepGoalDay[];
}

export interface BodyCompositionTelemetry {
  weightKg: number;
  goalWeightKg?: number | null;
  deltaKg: number;
  bmi: number;
  updatedDateText: string;
}

export interface FitnessAgeTelemetry {
  fitnessAge: number;
  chronologicalAge: number;
  achievableAge: number;
  rhr: number;
  vigorousMinutesAvg: number;
  updatedDateText: string;
}

export interface Spo2RespirationTelemetry {
  averageSpo2: number;
  lowestSpo2: number;
  sleepSpo2: number;
  wakingRespiration: number;
  sleepRespiration: number;
  spo2Series: number[];
  respirationSeries: number[];
}

export interface HydrationTelemetry {
  intakeMl: number;
  goalMl: number;
  sweatLossMl: number;
}

export interface PerformanceTelemetry {
  vo2Max: number;
  ltPaceText: string;
  ltHeartRateText: string;
  fiveKTime: string;
  fiveKPace: string;
  tenKTime: string;
  tenKPace: string;
  halfTime: string;
  halfPace: string;
  fullTime: string;
  fullPace: string;
}

export interface WeeklyVolumeBucket {
  label: string;
  distanceKm: number;
  hours: number;
  load: number;
}

export interface ActivityMetricPair {
  id: string;
  label: string;
  value: string;
  accent: string;
}

export interface RoutePoint {
  lat: number;
  lon: number;
  speedMps: number;
  hr: number;
  alt: number;
}

export interface HrZoneBucket {
  zoneLabel: string;
  seconds: number;
  fraction: number;
  accent: string;
}

export interface LapSplitItem {
  lapIndex: number;
  distanceText: string;
  paceText: string;
  avgHr: number;
  avgPowerText: string;
  isFastest: boolean;
}

export type MuscleGroupKind =
  | "chest"
  | "shoulders"
  | "back"
  | "lowerBack"
  | "biceps"
  | "triceps"
  | "forearms"
  | "core"
  | "glutes"
  | "quads"
  | "hamstrings"
  | "calves";

export interface MuscleActivation {
  group: MuscleGroupKind | string;
  intensity: number;
  setsCount: number;
  repsCount: number;
  isPrimary: boolean;
}

export interface StrengthSetItem {
  id: number;
  setNumberText: string;
  rawCategory: string;
  exerciseName: string;
  confidenceText: string;
  weightKg: number;
  repsCount: number;
  workSeconds: number;
  restSeconds: number;
}

export interface ActivityItem {
  id: string;
  sportTypeKey: string;
  category: "run" | "strength" | "cycling" | "other" | string;
  detailKind: "run" | "strength" | "none" | string;
  title: string;
  subtitle: string;
  dateGroupTitle: string;
  isoDate: string;
  weekdayText: string;
  benefitBadge: string;
  aerobicTe: number;
  anaerobicTe: number;
  caloriesKcal: number;
  distanceKm: number;
  durationSeconds: number;
  durationText: string;
  avgPaceText: string;
  avgHr: number;
  maxHr: number;
  avgPowerW: number;
  elevationGainM: number;
  floorsClimbed?: number;
  cadenceSpm: number;
  gctMs: number;
  gearName?: string | null;
  weatherSummary?: string | null;
  metrics: ActivityMetricPair[];
  hrSeries: number[];
  powerSeries: number[];
  paceSpeedSeries: number[];
  elevationSeries: number[];
  cadenceSeries: number[];
  gctSeries: number[];
  routePoints: RoutePoint[];
  hrZones: HrZoneBucket[];
  splits: LapSplitItem[];
  totalSets: number;
  totalReps: number;
  totalVolumeKg: number;
  workDurationText: string;
  muscleActivations: MuscleActivation[];
  strengthSets: StrengthSetItem[];
}

export interface PersonalRecordItem {
  id: string;
  category: string;
  title: string;
  valueText: string;
  detailText: string;
  dateText: string;
  activityId?: string | null;
  typeId?: number;
}

export interface EarnedBadgeItem {
  id: string;
  title: string;
  points: number;
  dateText: string;
  accent: string;
  earnedCount?: number;
}

export interface GearItem {
  id: string;
  brandName: string;
  modelName: string;
  displayName: string;
  gearType: string;
  totalDistanceKm: number;
  maxDistanceKm: number;
  totalActivities: number;
  firstUseDateText: string;
  isRetired?: boolean;
}

export interface WorkoutStepItem {
  id: string;
  phase: "warmup" | "interval" | "recovery" | "cooldown" | string;
  title: string;
  durationOrDist: string;
  targetText: string;
}

export interface StructuredWorkoutItem {
  id: string;
  title: string;
  sport: string;
  durationText: string;
  loadEstimate: number;
  summary: string;
  recommendedForReadiness: boolean;
  stepsSynced?: boolean;
  steps: WorkoutStepItem[];
}

export interface CalendarDayEntry {
  id: string;
  isoDate: string;
  title: string;
  kind: "run" | "strength" | "cycling" | "other" | "planned" | string;
  metricText: string;
  distanceKm: number;
  durationMinutes: number;
}

export interface TelemetrySnapshot {
  schemaVersion?: number;
  isDemoData: boolean;
  isConnected: boolean;
  region: GarminRegion;
  lastUpdatedIso: string;
  userInitial: string;
  userFullName: string;
  userDisplayName?: string | null;
  userAvatarUrl?: string | null;
  userLevel: number;
  userPoints: number;
  userCurrentTierMinPoints?: number;
  userNextLevelPoints: number;
  deviceShortLabel: string;
  deviceModelCode: string;
  dateHeaderText: string;
  shortDateText: string;
  watchLastSyncTimeText?: string | null;

  readiness: ReadinessTelemetry;
  bodyBattery: BodyBatteryTelemetry;
  trainingStatus: TrainingLoadTelemetry;
  heartRate: HeartRateTelemetry;
  calories: CaloriesTelemetry;
  stress: StressTelemetry;
  sleep: SleepTelemetry;
  hrv: HrvTelemetry;
  steps: StepsTelemetry;
  bodyComposition: BodyCompositionTelemetry;
  fitnessAge: FitnessAgeTelemetry;
  spo2Respiration: Spo2RespirationTelemetry;
  hydration: HydrationTelemetry;
  performance: PerformanceTelemetry;
  weeklyVolumes: WeeklyVolumeBucket[];
  activities: ActivityItem[];
  personalRecords: PersonalRecordItem[];
  earnedBadges: EarnedBadgeItem[];
  gearItems: GearItem[];
  structuredWorkouts: StructuredWorkoutItem[];
  calendarEntries: CalendarDayEntry[];
}

export interface MetricTrendPoint {
  id: string;
  dateLabel: string;
  primaryValue: number;
  secondaryValue?: number | null;
  goalValue?: number | null;
  summaryText: string;
  isMissing?: boolean;
}

export interface MetricTrendDataset {
  metric: string;
  range: string;
  selectedYear?: number | null;
  isHistoricalYear: boolean;
  primaryLegend: string;
  secondaryLegend?: string | null;
  unit: string;
  averageLabel: string;
  averageValue: string;
  highLabel: string;
  highValue: string;
  lowLabel: string;
  lowValue: string;
  extraLabel: string;
  extraValue: string;
  validDays?: number;
  totalDays?: number;
  isDemoFallback?: boolean;
  points: MetricTrendPoint[];
}

export interface LandscapeChartSpec {
  title: string;
  subtitle: string;
  accentColor: string;
  secondaryColor?: string;
  unit: string;
  metricKind?: HomeMetricKind;
  initialRange?: MetricTimeRange;
  initialYear?: number | null;
  initialLockedIndex?: number | null;
  initialDataset?: MetricTrendDataset | null;
  onSyncLockedIndex?: (idx: number | null) => void;
  customSeries?: {
    labels: string[];
    primary: number[];
    secondary?: number[];
    primaryLegend: string;
    secondaryLegend?: string;
    averageValue?: number;
  };
}

// ==================== LIGHTWEIGHT AI COACH AGENT ====================

export type AiProviderKind = "openai" | "deepseek" | "anthropic" | "gemini" | "ollama" | "custom";
export type AgentStorageMode = "auto_icloud" | "local_only";
export type AgentPresetKind =
  | "health_check"
  | "training_plan"
  | "period_compare"
  | "performance_review"
  | "custom";

export interface AgentConfig {
  provider: AiProviderKind | string;
  apiKey: string;
  baseUrl: string;
  model: string;
  storageMode: AgentStorageMode | string;
  customPersona?: string | null;
}

export interface AgentStorageStatus {
  icloudAvailable: boolean;
  activeBackend: "icloud" | "local" | string;
  activeDir: string;
  localDir: string;
  icloudDir?: string | null;
  sessionCount: number;
}

export interface AgentTraceStep {
  id: string;
  kind: "tool_call" | "synthesis" | "plan_extract" | "fallback" | "error" | string;
  title: string;
  toolName?: string | null;
  argsSummary: string;
  outputSummary: string;
  rawPayload?: string | null;
  durationMs: number;
  status: "running" | "done" | "error" | string;
  timestampIso: string;
}

export interface AgentProposedWorkout {
  isoDate: string;
  title: string;
  sport: string;
  durationText: string;
  targetIntensity: string;
  rationale: string;
}

export interface AgentMessage {
  id: string;
  role: "user" | "assistant" | string;
  content: string;
  createdAtIso: string;
  traceSteps: AgentTraceStep[];
  proposedPlan: AgentProposedWorkout[];
  providerModel?: string | null;
  durationMs?: number | null;
}

export interface AgentSession {
  id: string;
  title: string;
  preset: AgentPresetKind | string;
  startDate: string;
  endDate: string;
  rangeLabel: string;
  createdAtIso: string;
  updatedAtIso: string;
  storageBackend: "icloud" | "local" | string;
  reportFilePath?: string | null;
  messages: AgentMessage[];
}

export interface AgentRunRequest {
  sessionId: string | null;
  preset: AgentPresetKind | string;
  prompt: string;
  startDate: string;
  endDate: string;
  rangeLabel: string;
  lang: ResolvedLanguage;
  focusActivityId?: string | null;
}

export interface AgentConnectionTestResult {
  ok: boolean;
  latencyMs: number;
  message: string;
}

export interface BleHrStatus {
  state: "idle" | "scanning" | "connecting" | "streaming" | "unauthorized" | "unavailable" | "error" | string;
  isListening: boolean;
  isStreaming: boolean;
  liveBpm: number | null;
  latestRrMs: number | null;
  sensorContact: boolean | null;
  deviceName: string | null;
  recentSeries: number[];
  sampleSeq: number;
  lastPacketEpochMs: number | null;
  errorMessage: string | null;
}

// ==================== APP METADATA & AUTO-UPDATER ====================

export interface AppMetaInfo {
  version: string;
  platform: string;
  arch: string;
  platformLabel: string;
  repoUrl: string;
  releasesUrl: string;
  issuesUrl: string;
}

export interface UpdateCheckResult {
  status: "up_to_date" | "available" | "error";
  currentVersion: string;
  latestVersion: string | null;
  releaseNotes: string | null;
  releaseDate: string | null;
  releaseUrl: string;
  downloadUrl: string | null;
  canAutoInstall: boolean;
  source: "updater" | "github_release" | "error";
  checkedAtIso: string;
  error: string | null;
}

export interface UpdateProgressEvent {
  phase: "downloading" | "installing" | "restarting" | "error";
  downloadedBytes: number;
  totalBytes: number | null;
  percent: number | null;
  message: string | null;
}
