import { invoke } from "@tauri-apps/api/core";
import { listen, UnlistenFn } from "@tauri-apps/api/event";
import { save } from "@tauri-apps/plugin-dialog";
import {
  AgentConfig,
  AgentConnectionTestResult,
  AgentRunRequest,
  AgentSession,
  AgentStorageStatus,
  AgentTraceStep,
  AppMetaInfo,
  BleHrStatus,
  GarminRegion,
  HomeMetricKind,
  MetricTimeRange,
  MetricTrendDataset,
  TelemetrySnapshot,
  UpdateCheckResult,
  UpdateProgressEvent,
} from "./types";

export function isTauriRuntime(): boolean {
  return typeof window !== "undefined" && "__TAURI_INTERNALS__" in window;
}

export async function getInitialSnapshot(): Promise<TelemetrySnapshot> {
  return await invoke<TelemetrySnapshot>("get_initial_snapshot");
}

export async function syncTelemetry(): Promise<TelemetrySnapshot> {
  return await invoke<TelemetrySnapshot>("sync_telemetry");
}

export async function syncTelemetryIfStale(minAgeSecs: number): Promise<TelemetrySnapshot | null> {
  if (!isTauriRuntime()) return null;
  return await invoke<TelemetrySnapshot>("sync_telemetry_if_stale", { minAgeSecs });
}

export async function openGarminSsoWindow(
  region: GarminRegion,
  isDark: boolean,
  langEn: boolean
): Promise<void> {
  await invoke("open_garmin_sso_window", { region, isDark, langEn });
}

export async function connectWithTicket(
  ticket: string,
  region: GarminRegion
): Promise<TelemetrySnapshot> {
  return await invoke<TelemetrySnapshot>("connect_with_ticket", { ticket, region });
}

export async function connectWithApiKey(
  apiKey: string,
  region: GarminRegion
): Promise<TelemetrySnapshot> {
  return await invoke<TelemetrySnapshot>("connect_with_api_key", { apiKey, region });
}

export async function connectWithBearer(
  bearerToken: string,
  region: GarminRegion
): Promise<TelemetrySnapshot> {
  return await invoke<TelemetrySnapshot>("connect_with_bearer", { bearerToken, region });
}

export async function disconnectGarmin(): Promise<TelemetrySnapshot> {
  return await invoke<TelemetrySnapshot>("disconnect_garmin");
}

export async function getMetricTrend(
  metric: HomeMetricKind,
  range: MetricTimeRange,
  selectedYear: number | null
): Promise<MetricTrendDataset> {
  return await invoke<MetricTrendDataset>("get_metric_trend", {
    metric,
    range,
    selectedYear,
  });
}

export async function ensureActivityDetails(activityId: string): Promise<TelemetrySnapshot> {
  if (!isTauriRuntime()) throw new Error("Not in Tauri runtime");
  return await invoke<TelemetrySnapshot>("ensure_activity_details", { activityId });
}

export async function updateHydration(deltaMl: number): Promise<TelemetrySnapshot> {
  return await invoke<TelemetrySnapshot>("update_hydration", { deltaMl });
}

export async function updateStepGoal(dailyGoal: number): Promise<TelemetrySnapshot> {
  return await invoke<TelemetrySnapshot>("update_step_goal", { dailyGoal });
}

export async function logWeight(
  weightKg: number,
  goalWeightKg: number | null
): Promise<TelemetrySnapshot> {
  return await invoke<TelemetrySnapshot>("log_weight", { weightKg, goalWeightKg });
}

export async function updateStrengthSet(
  activityId: string,
  setId: number,
  weightKg: number,
  repsCount: number
): Promise<TelemetrySnapshot> {
  return await invoke<TelemetrySnapshot>("update_strength_set", {
    activityId,
    setId,
    weightKg,
    repsCount,
  });
}

export async function renameActivity(
  activityId: string,
  newTitle: string
): Promise<TelemetrySnapshot> {
  return await invoke<TelemetrySnapshot>("rename_activity", {
    activityId,
    newTitle,
  });
}

export async function saveExportFile(options: {
  defaultName: string;
  ext: "png" | "gpx";
  base64Data?: string;
  textData?: string;
}): Promise<boolean> {
  if (isTauriRuntime()) {
    const filePath = await save({
      defaultPath: options.defaultName,
      filters: [
        options.ext === "png"
          ? { name: "PNG Image", extensions: ["png"] }
          : { name: "GPX Track", extensions: ["gpx"] },
      ],
    });
    if (!filePath) return false;
    await invoke("save_binary_or_text_file", {
      path: filePath,
      base64Data: options.base64Data ?? null,
      textData: options.textData ?? null,
    });
    return true;
  }

  const a = document.createElement("a");
  if (options.base64Data) {
    a.href = options.base64Data;
  } else if (options.textData) {
    a.href = URL.createObjectURL(new Blob([options.textData], { type: "application/gpx+xml" }));
  }
  a.download = options.defaultName;
  a.click();
  return true;
}

export async function subscribeGarminSsoEvents(handlers: {
  onStatus: (status: string) => void;
  onComplete: (snap: TelemetrySnapshot) => void;
  onError: (err: string) => void;
}): Promise<UnlistenFn[]> {
  if (!isTauriRuntime()) return [];
  const u1 = await listen<string>("garmin-sso-status", (e) => handlers.onStatus(e.payload));
  const u2 = await listen<TelemetrySnapshot>("garmin-sso-complete", (e) => handlers.onComplete(e.payload));
  const u3 = await listen<string>("garmin-sso-error", (e) => handlers.onError(e.payload));
  return [u1, u2, u3];
}

export async function subscribePreferencesShortcut(
  onToggle: () => void
): Promise<UnlistenFn | null> {
  if (!isTauriRuntime()) return null;
  return await listen("open-preferences", () => onToggle());
}

export async function subscribeNavigateTab(
  onNavigate: (tab: string) => void
): Promise<UnlistenFn | null> {
  if (!isTauriRuntime()) return null;
  return await listen<string>("navigate-tab", (e) => onNavigate(e.payload));
}

export async function subscribeTelemetryUpdated(
  onSnapshot: (snap: TelemetrySnapshot) => void
): Promise<UnlistenFn | null> {
  if (!isTauriRuntime()) return null;
  return await listen<TelemetrySnapshot>("telemetry-updated", (e) => onSnapshot(e.payload));
}

export async function subscribeSyncState(
  onSyncing: (syncing: boolean) => void
): Promise<UnlistenFn | null> {
  if (!isTauriRuntime()) return null;
  return await listen<boolean>("sync-state", (e) => onSyncing(Boolean(e.payload)));
}

export async function setWidgetLanguage(lang: "en" | "zh"): Promise<void> {
  if (!isTauriRuntime()) return;
  await invoke("set_widget_language", { lang });
}

export async function refreshWidgetsNow(): Promise<void> {
  if (!isTauriRuntime()) return;
  await invoke("refresh_widgets_now");
}

export async function getKeepInMenuBar(): Promise<boolean> {
  if (!isTauriRuntime()) return true;
  return await invoke<boolean>("get_keep_in_menu_bar");
}

export async function setKeepInMenuBar(enabled: boolean): Promise<void> {
  if (!isTauriRuntime()) return;
  await invoke("set_keep_in_menu_bar", { enabled });
}

export async function getBleAutoStart(): Promise<boolean> {
  if (!isTauriRuntime()) return false;
  return await invoke<boolean>("get_ble_auto_start");
}

export async function setBleAutoStart(enabled: boolean): Promise<void> {
  if (!isTauriRuntime()) return;
  await invoke("set_ble_auto_start", { enabled });
}

export async function getCaptureConfig(): Promise<string | null> {
  if (!isTauriRuntime()) return null;
  return await invoke<string | null>("get_capture_config");
}

export async function getCaptureLang(): Promise<"en" | "zh" | null> {
  if (!isTauriRuntime()) return null;
  const val = await invoke<string | null>("get_capture_lang");
  return val === "en" || val === "zh" ? val : null;
}

export async function captureNativeWebviewPng(path: string): Promise<void> {
  if (!isTauriRuntime()) return;
  await invoke("capture_native_webview_png", { path });
}

export async function exitAfterCapture(): Promise<void> {
  if (!isTauriRuntime()) return;
  await invoke("exit_after_capture");
}

// ==================== LIGHTWEIGHT AI COACH AGENT API ====================

export async function getAgentConfig(): Promise<AgentConfig> {
  return await invoke<AgentConfig>("get_agent_config");
}

export async function saveAgentConfig(config: AgentConfig): Promise<AgentStorageStatus> {
  return await invoke<AgentStorageStatus>("save_agent_config", { config });
}

export async function getAgentStorageStatus(): Promise<AgentStorageStatus> {
  return await invoke<AgentStorageStatus>("get_agent_storage_status");
}

export async function testAgentConnection(
  config: AgentConfig
): Promise<AgentConnectionTestResult> {
  return await invoke<AgentConnectionTestResult>("test_agent_connection", { config });
}

export async function listAgentSessions(): Promise<AgentSession[]> {
  return await invoke<AgentSession[]>("list_agent_sessions");
}

export async function deleteAgentSession(sessionId: string): Promise<void> {
  await invoke("delete_agent_session", { sessionId });
}

export async function runAgentAnalysis(request: AgentRunRequest): Promise<AgentSession> {
  return await invoke<AgentSession>("run_agent_analysis", { request });
}

export async function cancelAgentRun(): Promise<void> {
  await invoke("cancel_agent_run");
}

export async function openAgentStorageFolder(): Promise<string> {
  return await invoke<string>("open_agent_storage_folder");
}

export async function subscribeAgentTraceEvents(
  onTrace: (payload: { sessionId: string; step: AgentTraceStep }) => void
): Promise<UnlistenFn | null> {
  if (!isTauriRuntime()) return null;
  return await listen<{ sessionId: string; step: AgentTraceStep }>("agent-trace-event", (e) =>
    onTrace(e.payload)
  );
}

// ==================== 1HZ BLE LIVE HEART RATE API ====================

export async function getBleHrStatus(): Promise<BleHrStatus | null> {
  if (!isTauriRuntime()) return null;
  return await invoke<BleHrStatus>("get_ble_hr_status");
}

export async function startBleHr(): Promise<BleHrStatus> {
  return await invoke<BleHrStatus>("start_ble_hr");
}

export async function stopBleHr(): Promise<BleHrStatus> {
  return await invoke<BleHrStatus>("stop_ble_hr");
}

export async function subscribeBleHrUpdates(
  onStatus: (status: BleHrStatus) => void
): Promise<UnlistenFn | null> {
  if (!isTauriRuntime()) return null;
  return await listen<BleHrStatus>("ble-hr-update", (e) => onStatus(e.payload));
}

// ==================== APP METADATA & AUTO-UPDATER API ====================

export async function getAppMeta(): Promise<AppMetaInfo> {
  if (!isTauriRuntime()) {
    return {
      version: "1.1.2",
      platform: "macos",
      arch: "aarch64",
      platformLabel: "macOS · Apple Silicon",
      repoUrl: "https://github.com/Beace/CarbonTrack",
      releasesUrl: "https://github.com/Beace/CarbonTrack/releases",
      issuesUrl: "https://github.com/Beace/CarbonTrack/issues",
    };
  }
  return await invoke<AppMetaInfo>("get_app_meta");
}

export async function checkAppUpdate(): Promise<UpdateCheckResult> {
  if (!isTauriRuntime()) {
    return {
      status: "up_to_date",
      currentVersion: "1.1.2",
      latestVersion: "1.1.2",
      releaseNotes: null,
      releaseDate: null,
      releaseUrl: "https://github.com/Beace/CarbonTrack/releases",
      downloadUrl: null,
      canAutoInstall: false,
      source: "github_release",
      checkedAtIso: new Date().toISOString(),
      error: null,
    };
  }
  return await invoke<UpdateCheckResult>("check_app_update");
}

export async function installAppUpdate(): Promise<void> {
  if (!isTauriRuntime()) return;
  await invoke("install_app_update");
}

export async function openExternalUrl(url: string): Promise<void> {
  if (!isTauriRuntime()) {
    window.open(url, "_blank", "noopener,noreferrer");
    return;
  }
  await invoke("open_external_url", { url });
}

export async function subscribeUpdateProgress(
  onProgress: (ev: UpdateProgressEvent) => void
): Promise<UnlistenFn | null> {
  if (!isTauriRuntime()) return null;
  return await listen<UpdateProgressEvent>("app-update-progress", (e) => onProgress(e.payload));
}

export async function subscribeOpenAboutUpdate(
  onTrigger: () => void
): Promise<UnlistenFn | null> {
  if (!isTauriRuntime()) return null;
  return await listen("open-about-update", () => onTrigger());
}

