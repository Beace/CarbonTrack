import React, { useCallback, useEffect, useMemo, useRef, useState } from "react";
import {
  Activity,
  ArrowUpRight,
  Award,
  Bike,
  Calendar,
  Download,
  Dumbbell,
  Edit3,
  Footprints,
  Image as ImageIcon,
  RefreshCw,
  Search,
  Trophy,
  Waves,
} from "lucide-react";
import { AnimatePresence, LayoutGroup, motion, useReducedMotion } from "motion/react";
import {
  ActivityItem,
  AgentConfig,
  AgentPresetKind,
  AgentSession,
  AgentStorageStatus,
  AgentTraceStep,
  AppMetaInfo,
  AppearanceMode,
  BleHrStatus,
  DesignPreferences,
  GarminRegion,
  HomeMetricKind,
  LandscapeChartSpec,
  LanguageMode,
  MetricTimeRange,
  MetricTrendDataset,
  TelemetrySnapshot,
  UpdateCheckResult,
  UpdateProgressEvent,
  WorkspaceTab,
} from "./types";
import { localizeText, metricTitle, resolveLanguage, tr } from "./i18n";
import {
  cancelAgentRun,
  captureNativeWebviewPng,
  checkAppUpdate,
  deleteAgentSession,
  ensureActivityDetails,
  exitAfterCapture,
  getAgentConfig,
  getAgentStorageStatus,
  getAppMeta,
  getBleHrStatus,
  getCaptureConfig,
  getCaptureLang,
  getInitialSnapshot,
  getMetricTrend,
  installAppUpdate,
  listAgentSessions,
  logWeight,
  openAgentStorageFolder,
  renameActivity,
  runAgentAnalysis,
  saveExportFile,
  setWidgetLanguage,
  startBleHr,
  stopBleHr,
  subscribeAgentTraceEvents,
  subscribeBleHrUpdates,
  subscribeGarminSsoEvents,
  subscribeNavigateTab,
  subscribeOpenAboutUpdate,
  subscribePreferencesShortcut,
  subscribeSyncState,
  subscribeTelemetryUpdated,
  subscribeUpdateProgress,
  syncTelemetry,
  syncTelemetryIfStale,
  updateHydration,
  updateStepGoal,
  updateStrengthSet,
} from "./api";
import {
  ExpandChartButton,
  GpsRouteCanvas,
  HrvCorridorChart,
  InteractiveTelemetryChart,
} from "./components/TelemetryCharts";
import { AnatomicalMuscleHeatmapCard } from "./components/AnatomicalMuscleMap";
import { PosterStudioModal } from "./components/PosterStudioModal";
import { LandscapeChartCockpitModal, ManagedAuthFlowRequest } from "./components/Modals";
import { PreferencesModal, PreferencesSectionId } from "./components/PreferencesModal";
import { GarminAuthOverlayPhase, GarminAuthTransitionOverlay } from "./components/GarminAuthTransitionOverlay";
import { CarbonSidebar } from "./components/CarbonSidebar";
import { MyDayV2 } from "./components/MyDayV2";
import { StrengthSetsPanel } from "./components/StrengthSetsPanel";
import { TrainingCalendarV2 } from "./components/TrainingCalendarV2";
import { AICoachV2 } from "./components/AICoachV2";
import {
  AppBehaviorPrefs,
  ShortcutMap,
  formatShortcutBadge,
  isMacPlatform,
  loadAppBehaviorPrefs,
  loadShortcutMap,
  matchesShortcutEvent,
  saveAppBehaviorPrefs,
  saveShortcutMap,
} from "./shortcuts";

const NAV_SPRING = {
  type: "spring" as const,
  bounce: 0.08,
  duration: 0.28,
};

const DEFAULT_DESIGN_PREFS: DesignPreferences = {
  density: "spacious",
  showCarbonWeave: true,
  motionPref: "fluid",
};

function formatElapsedClock(totalSeconds: number): string {
  const s = Math.max(0, Math.round(totalSeconds));
  const h = Math.floor(s / 3600);
  const m = Math.floor((s % 3600) / 60);
  const sec = s % 60;
  if (h > 0) {
    return `${h}:${String(m).padStart(2, "0")}:${String(sec).padStart(2, "0")}`;
  }
  return `${m}:${String(sec).padStart(2, "0")}`;
}

function buildActivityElapsedLabels(sampleCount: number, durationSeconds: number): string[] {
  const n = Math.max(2, sampleCount);
  const dur = Math.max(60, durationSeconds);
  return Array.from({ length: n }, (_, i) =>
    formatElapsedClock((i / Math.max(1, n - 1)) * dur)
  );
}

function buildExactGarminElapsedTicks(durationSeconds: number, tickCount = 6): string[] {
  const count = Math.max(2, tickCount);
  const dur = Math.max(60, durationSeconds);
  return Array.from({ length: count }, (_, k) =>
    formatElapsedClock((k / (count - 1)) * dur)
  );
}

export default function App() {
  const [snapshot, setSnapshot] = useState<TelemetrySnapshot | null>(null);
  const [activeTab, setActiveTab] = useState<WorkspaceTab>("today");
  const [navViaKeyboard, setNavViaKeyboard] = useState(false);
  const [isSyncing, setIsSyncing] = useState(false);
  const [ssoStatus, setSsoStatus] = useState<string | null>(null);
  const [ssoError, setSsoError] = useState<string | null>(null);
  const [authOverlayPhase, setAuthOverlayPhase] = useState<GarminAuthOverlayPhase>({ kind: "idle" });
  const pendingSsoRegionRef = useRef<GarminRegion>("china");
  const authFlowStateRef = useRef<{
    runId: number;
    authorizingAt: number;
    syncingAt: number | null;
    managedByInvoke: boolean;
    timers: number[];
  }>({
    runId: 0,
    authorizingAt: 0,
    syncingAt: null,
    managedByInvoke: false,
    timers: [],
  });
  const [toast, setToast] = useState<string | null>(null);

  const [langMode, setLangMode] = useState<LanguageMode>(() => {
    return (localStorage.getItem("carbontrack.lang_mode") as LanguageMode) || "system";
  });
  const [appearanceMode, setAppearanceMode] = useState<AppearanceMode>(() => {
    return (localStorage.getItem("carbontrack.appearance_mode") as AppearanceMode) || "dark";
  });
  const [designPrefs, setDesignPrefs] = useState<DesignPreferences>(() => {
    try {
      const raw = localStorage.getItem("carbontrack.design_prefs");
      if (raw) return { ...DEFAULT_DESIGN_PREFS, ...JSON.parse(raw) };
    } catch (_) {}
    return DEFAULT_DESIGN_PREFS;
  });
  const [systemDark, setSystemDark] = useState<boolean>(() =>
    typeof window !== "undefined" ? window.matchMedia("(prefers-color-scheme: dark)").matches : true
  );
  const [isCaptureMode, setIsCaptureMode] = useState(false);
  const captureStartedRef = useRef(false);

  const osReducedMotion = useReducedMotion();
  const reducedMotion = Boolean(osReducedMotion) || designPrefs.motionPref === "reduced" || isCaptureMode;
  const lang = useMemo(() => resolveLanguage(langMode), [langMode]);
  const isDarkResolved = appearanceMode === "system" ? systemDark : appearanceMode === "dark";

  // Modals & Interactive Drawers
  const [showAccountModal, setShowAccountModal] = useState(false);
  const [settingsInitialSection, setSettingsInitialSection] = useState<PreferencesSectionId>("general");
  const [appPrefs, setAppPrefs] = useState<AppBehaviorPrefs>(() => loadAppBehaviorPrefs());
  const [shortcuts, setShortcuts] = useState<ShortcutMap>(() => loadShortcutMap());
  const [showCmdOverlay, setShowCmdOverlay] = useState(false);
  const cmdHoldTimerRef = useRef<number | null>(null);

  // App Metadata & Native Auto-Updater State
  const [appMeta, setAppMeta] = useState<AppMetaInfo | null>(null);
  const [updateResult, setUpdateResult] = useState<UpdateCheckResult | null>(null);
  const [checkingUpdate, setCheckingUpdate] = useState(false);
  const [installingUpdate, setInstallingUpdate] = useState(false);
  const [updateProgress, setUpdateProgress] = useState<UpdateProgressEvent | null>(null);
  const checkingUpdateRef = useRef(false);

  // Lightweight AI Coach Agent State (Local + iCloud Drive Persisted)
  const [agentConfig, setAgentConfig] = useState<AgentConfig | null>(null);
  const [agentStorageStatus, setAgentStorageStatus] = useState<AgentStorageStatus | null>(null);
  const [agentSessions, setAgentSessions] = useState<AgentSession[]>([]);
  const [activeAgentSessionId, setActiveAgentSessionId] = useState<string | null>(null);
  const [liveAgentTraceSteps, setLiveAgentTraceSteps] = useState<AgentTraceStep[]>([]);
  const [isAgentRunning, setIsAgentRunning] = useState(false);
  const [bleHr, setBleHr] = useState<BleHrStatus | null>(null);
  const [clockTick, setClockTick] = useState(0);
  const [avatarLoadError, setAvatarLoadError] = useState(false);
  const [landscapeSpec, setLandscapeSpec] = useState<LandscapeChartSpec | null>(null);
  const [posterActivity, setPosterActivity] = useState<ActivityItem | null>(null);

  // Activities Workbench State
  const [activityFilter, setActivityFilter] = useState<"all" | "run" | "strength" | "other">("all");
  const [activitySearch, setActivitySearch] = useState("");
  const [selectedActivityId, setSelectedActivityId] = useState<string | null>(null);
  const [overlayChannel, setOverlayChannel] = useState<
    "none" | "power" | "pace" | "elevation" | "cadence" | "gct"
  >("power");
  const [routeColorMode, setRouteColorMode] = useState<"pace" | "hr">("pace");
  const [focusedMuscleGroup, setFocusedMuscleGroup] = useState<string | null>(null);
  const [editingTitleId, setEditingTitleId] = useState<string | null>(null);
  const [titleDraft, setTitleDraft] = useState("");

  // Inline Weight & Step Goal Popovers
  const [showWeightEditor, setShowWeightEditor] = useState(false);
  const [weightInput, setWeightInput] = useState("");
  const [goalWeightInput, setGoalWeightInput] = useState("");
  const [showStepGoalEditor, setShowStepGoalEditor] = useState(false);
  const [stepGoalInput, setStepGoalInput] = useState("");

  // Trends Explorer State
  const [trendMetric, setTrendMetric] = useState<HomeMetricKind>("heartRate");
  const [trendRange, setTrendRange] = useState<MetricTimeRange>("1M");
  const [trendYear, setTrendYear] = useState<number | null>(null);
  const [trendDataset, setTrendDataset] = useState<MetricTrendDataset | null>(null);
  const [trendLockedIndex, setTrendLockedIndex] = useState<number | null>(null);
  const [trendShowSecondaryHr, setTrendShowSecondaryHr] = useState<boolean>(false);
  const trendReqIdRef = useRef(0);

  // Training Hub Sub-tab (V2 defaults to Monthly Calendar!) & PR Category Filter
  const [hubSubTab, setHubSubTab] = useState<"calendar" | "workouts" | "prs">("calendar");
  const [prFilter, setPrFilter] = useState<"all" | "步数" | "跑步" | "骑行" | "泳池游泳" | "力量训练">("all");

  const showToast = useCallback((msg: string) => {
    setToast(msg);
    setTimeout(() => setToast((cur) => (cur === msg ? null : cur)), 2800);
  }, []);

  const handleCheckUpdate = useCallback(
    async (silent = false) => {
      if (checkingUpdateRef.current) return;
      checkingUpdateRef.current = true;
      setCheckingUpdate(true);
      try {
        const res = await checkAppUpdate();
        setUpdateResult(res);
        if (!silent) {
          if (res.status === "available" && res.latestVersion) {
            showToast(
              tr(
                lang,
                `发现新版本 v${res.latestVersion}`,
                `CarbonTrack v${res.latestVersion} is available`
              )
            );
          } else if (res.status === "up_to_date") {
            showToast(tr(lang, "当前已是最新版本", "CarbonTrack is up to date"));
          } else if (res.status === "error") {
            showToast(tr(lang, "检查更新失败，请稍后重试", "Failed to check for updates"));
          }
        }
      } catch (e) {
        if (!silent) showToast(String(e));
      } finally {
        checkingUpdateRef.current = false;
        setCheckingUpdate(false);
      }
    },
    [lang, showToast]
  );

  const handleInstallUpdate = useCallback(async () => {
    if (installingUpdate) return;
    setInstallingUpdate(true);
    setUpdateProgress({
      phase: "downloading",
      downloadedBytes: 0,
      totalBytes: null,
      percent: 0,
      message: null,
    });
    try {
      await installAppUpdate();
    } catch (e) {
      setInstallingUpdate(false);
      showToast(String(e));
    }
  }, [installingUpdate, showToast]);

  useEffect(() => {
    document.documentElement.setAttribute("data-theme", isDarkResolved ? "dark" : "light");
    document.documentElement.setAttribute("data-density", designPrefs.density);
    document.documentElement.setAttribute("data-weave", designPrefs.showCarbonWeave ? "on" : "off");
    document.documentElement.setAttribute("data-motion", reducedMotion ? "reduced" : "fluid");
  }, [isDarkResolved, designPrefs, reducedMotion]);

  useEffect(() => {
    if (!isCaptureMode) {
      setWidgetLanguage(lang).catch(() => {});
    }
  }, [lang, isCaptureMode]);

  useEffect(() => {
    let unNav: (() => void) | null = null;
    let unSync: (() => void) | null = null;
    let unSyncState: (() => void) | null = null;
    let unBle: (() => void) | null = null;
    subscribeNavigateTab((tab) => {
      if (tab === "today" || tab === "activities" || tab === "trends" || tab === "hub" || tab === "coach") {
        setShowAccountModal(false);
        setLandscapeSpec(null);
        setActiveTab(tab);
      }
    }).then((u) => {
      unNav = u;
    });
    subscribeTelemetryUpdated((fresh) => {
      setSnapshot(fresh);
    }).then((u) => {
      unSync = u;
    });
    subscribeSyncState((syncing) => {
      setIsSyncing(syncing);
    }).then((u) => {
      unSyncState = u;
    });
    getBleHrStatus()
      .then((st) => {
        if (st) setBleHr(st);
      })
      .catch(() => {});
    subscribeBleHrUpdates((st) => {
      setBleHr(st);
    }).then((u) => {
      unBle = u;
    });
    const onWakeSync = () => {
      if (document.visibilityState === "visible") {
        syncTelemetryIfStale(30).catch(() => {});
      }
    };
    const onOnline = () => {
      syncTelemetryIfStale(10).catch(() => {});
    };
    document.addEventListener("visibilitychange", onWakeSync);
    window.addEventListener("online", onOnline);
    const clockTimer = window.setInterval(() => setClockTick((v) => v + 1), 30_000);
    return () => {
      if (unNav) unNav();
      if (unSync) unSync();
      if (unSyncState) unSyncState();
      if (unBle) unBle();
      document.removeEventListener("visibilitychange", onWakeSync);
      window.removeEventListener("online", onOnline);
      window.clearInterval(clockTimer);
    };
  }, []);

  // Returning to the My Day 首屏 tab refreshes automatically if cached telemetry exceeds configured stale window
  useEffect(() => {
    if (isCaptureMode || !snapshot?.isConnected || activeTab !== "today") return;
    syncTelemetryIfStale(Math.min(60, appPrefs.foregroundStaleSeconds)).catch(() => {});
  }, [activeTab, isCaptureMode, snapshot?.isConnected, appPrefs.foregroundStaleSeconds]);

  // Foreground periodic freshness sync honoring user's configured interval
  useEffect(() => {
    if (isCaptureMode || !snapshot?.isConnected) return;
    const intervalMs = appPrefs.foregroundStaleSeconds * 1000;
    const timer = window.setInterval(() => {
      if (document.visibilityState === "visible") {
        syncTelemetryIfStale(appPrefs.foregroundStaleSeconds).catch(() => {});
      }
    }, intervalMs);
    return () => window.clearInterval(timer);
  }, [isCaptureMode, snapshot?.isConnected, appPrefs.foregroundStaleSeconds]);

  const handleToggleBleHr = useCallback(async () => {
    try {
      if (bleHr?.isListening) {
        const st = await stopBleHr();
        setBleHr(st);
        showToast(tr(lang, "已停止 1Hz 蓝牙心率监听", "Stopped 1Hz BLE heart rate listener"));
      } else {
        const st = await startBleHr();
        setBleHr(st);
        if (st.state === "unauthorized") {
          showToast(
            tr(
              lang,
              "请在系统设置 → 隐私与安全性 → 蓝牙中允许 CarbonTrack",
              "Grant Bluetooth permission in System Settings → Privacy & Security → Bluetooth"
            )
          );
        } else if (st.state === "unavailable") {
          showToast(tr(lang, "未检测到可用的蓝牙 BLE 适配器", "No Bluetooth LE adapter available"));
        } else {
          showToast(
            tr(
              lang,
              "正在监听 0x180D · 请在佳明手表开启「腕式心率 → 心率推送」",
              "Scanning BLE 0x180D · Enable 'Broadcast HR' on your Garmin watch"
            )
          );
        }
      }
    } catch (err) {
      showToast(String(err));
    }
  }, [bleHr?.isListening, lang, showToast]);

  useEffect(() => {
    setAvatarLoadError(false);
  }, [snapshot?.userAvatarUrl]);

  useEffect(() => {
    const mq = window.matchMedia("(prefers-color-scheme: dark)");
    const listener = (e: MediaQueryListEvent) => setSystemDark(e.matches);
    mq.addEventListener("change", listener);
    return () => mq.removeEventListener("change", listener);
  }, []);

  useEffect(() => {
    Promise.all([getInitialSnapshot(), getCaptureConfig(), getCaptureLang()])
      .then(([snap, captureDir, captureLang]) => {
        if (captureDir) setIsCaptureMode(true);
        if (captureLang) setLangMode(captureLang);
        setSnapshot(snap);
        if (snap.activities.length > 0) {
          setSelectedActivityId(snap.activities[0].id);
        }
        // 未登录状态下打开 PC 端时，默认打开偏好设置弹窗并定位至佳明账号登录页引导登录
        if (!snap.isConnected) {
          setSettingsInitialSection("account");
          setShowAccountModal(true);
        } else if (!captureDir && appPrefs.autoSyncOnLaunch) {
          syncTelemetryIfStale(15)
            .then((fresh) => {
              if (fresh) setSnapshot(fresh);
            })
            .catch(() => {});
        }
      })
      .catch((err) => showToast(String(err)));

    // Load local AI Coach config, iCloud Drive storage status & merged historical sessions
    Promise.all([getAgentConfig(), getAgentStorageStatus(), listAgentSessions()])
      .then(([cfg, st, list]) => {
        setAgentConfig(cfg);
        setAgentStorageStatus(st);
        setAgentSessions(list);
      })
      .catch(() => {});
  }, [showToast]);

  useEffect(() => {
    let unlisten: (() => void) | null = null;
    subscribeAgentTraceEvents(({ step }) => {
      setLiveAgentTraceSteps((prev) => {
        const idx = prev.findIndex((s) => s.id === step.id);
        if (idx >= 0) {
          const copy = [...prev];
          copy[idx] = step;
          return copy;
        }
        return [...prev, step];
      });
    }).then((u) => {
      unlisten = u;
    });
    return () => {
      if (unlisten) unlisten();
    };
  }, []);

  useEffect(() => {
    if (!snapshot || captureStartedRef.current) return;
    getCaptureConfig().then(async (dir) => {
      if (!dir || captureStartedRef.current) return;
      captureStartedRef.current = true;
      const wait = (ms: number) => new Promise((r) => setTimeout(r, ms));
      try {
        document.documentElement.setAttribute("data-theme", "dark");
        setShowAccountModal(false);

        // 1. My Day V2 (Dark)
        setActiveTab("today");
        await wait(520);
        await captureNativeWebviewPng(`${dir}/v2_live_01_myday_dark.png`);

        // 2A. Activities -> Strength
        const strengthAct =
          snapshot.activities.find((a) => a.category === "strength") || snapshot.activities[0];
        setActiveTab("activities");
        if (strengthAct) {
          setSelectedActivityId(strengthAct.id);
          await wait(520);
          await captureNativeWebviewPng(`${dir}/v2_live_02a_strength_dark.png`);
        }

        // 2B. Activities -> Non-run / Ball / Stairclimber
        const otherAct =
          snapshot.activities.find((a) => a.category !== "strength" && a.category !== "run") ||
          snapshot.activities.find((a) => a.category !== "strength") ||
          snapshot.activities[0];
        if (otherAct) {
          setSelectedActivityId(otherAct.id);
          await wait(520);
          await captureNativeWebviewPng(`${dir}/v2_live_02b_other_dark.png`);
        }

        // 3. Trends -> 3M + Frosted-Glass Cockpit inheriting 3M + locked date
        setActiveTab("trends");
        setTrendMetric("heartRate");
        setTrendRange("3M");
        const ds3m = await getMetricTrend("heartRate", "3M", null);
        setTrendDataset(ds3m);
        const validLockIdx = ds3m.points.findIndex(
          (p, idx) => !p.isMissing && idx >= Math.floor(ds3m.points.length * 0.45)
        );
        const lockIdx = validLockIdx >= 0 ? validLockIdx : null;
        setTrendLockedIndex(lockIdx);
        await wait(520);
        await captureNativeWebviewPng(`${dir}/v2_live_03a_trends_dark.png`);

        setLandscapeSpec({
          title: metricTitle("heartRate", lang),
          subtitle: tr(
            lang,
            "支持今日至 1 年多尺度曲线及自然年归档切换",
            "Multi-range 1D to 1Y curve with calendar-year archives"
          ),
          accentColor: "#FF6E5A",
          unit: ds3m.unit || "bpm",
          metricKind: "heartRate",
          initialRange: "3M",
          initialYear: null,
          initialLockedIndex: lockIdx,
          initialDataset: ds3m,
        });
        await wait(550);
        await captureNativeWebviewPng(`${dir}/v2_live_03b_cockpit_3m_frosted.png`);
        setLandscapeSpec(null);
        await wait(450);

        // 4. Training Hub -> Default Monthly Calendar + Right Inspector
        setActiveTab("hub");
        setHubSubTab("calendar");
        await wait(520);
        await captureNativeWebviewPng(`${dir}/v2_live_04_calendar_dark.png`);

        // 5. AI Coach Agent Workspace (Dark)
        document.documentElement.setAttribute("data-theme", "dark");
        setActiveTab("coach");
        await wait(520);
        await captureNativeWebviewPng(`${dir}/v2_live_06_ai_coach_dark.png`);

        // 6. Preferences -> AI & Storage (Frosted Glass Dark)
        setSettingsInitialSection("ai");
        setShowAccountModal(true);
        await wait(520);
        await captureNativeWebviewPng(`${dir}/v2_live_07_ai_settings_frosted.png`);

        // 7. Preferences -> Garmin Dual-Region SSO (garmin.cn + garmin.com)
        setSettingsInitialSection("account");
        await wait(450);
        await captureNativeWebviewPng(`${dir}/v2_live_08_garmin_dual_sso.png`);
        setShowAccountModal(false);
        await wait(300);

        // 8. My Day V2 (Light Mode)
        document.documentElement.setAttribute("data-theme", "light");
        setActiveTab("today");
        await wait(520);
        await captureNativeWebviewPng(`${dir}/v2_live_05_myday_light.png`);
      } finally {
        await exitAfterCapture();
      }
    });
  }, [snapshot]);

  const clearAuthFlowTimers = useCallback(() => {
    authFlowStateRef.current.timers.forEach((t) => window.clearTimeout(t));
    authFlowStateRef.current.timers = [];
  }, []);

  const buildCompletedSummary = useCallback(
    (snap: TelemetrySnapshot) =>
      snap.isConnected && !snap.isDemoData
        ? tr(
            lang,
            `已同步 ${snap.deviceShortLabel || snap.deviceModelCode} · 本机加密就绪`,
            `Synced ${snap.deviceShortLabel || snap.deviceModelCode} · Encrypted Locally`
          )
        : tr(lang, "全部佳明遥测数据已同步就绪", "All Garmin telemetry synced"),
    [lang]
  );

  const runManagedAuthFlow = useCallback(
    async ({ endpoint, subtitle, dismissModalOnComplete, operation }: ManagedAuthFlowRequest) => {
      clearAuthFlowTimers();
      const nextRunId = authFlowStateRef.current.runId + 1;
      const now = performance.now();
      authFlowStateRef.current = {
        runId: nextRunId,
        authorizingAt: now,
        syncingAt: null,
        managedByInvoke: true,
        timers: [],
      };
      setSsoError(null);
      setAuthOverlayPhase({ kind: "authorizing", endpoint, subtitle });

      const waitMs = (ms: number) => new Promise<void>((resolve) => window.setTimeout(resolve, ms));
      const minAuthBeat = reducedMotion ? 280 : 720;
      const minSyncBeat = reducedMotion ? 360 : 920;
      const completedBeat = reducedMotion ? 240 : 460;

      try {
        // Trigger transition into `authorizedSyncing` after `minAuthBeat` while network fetches telemetry
        const autoSyncTimer = window.setTimeout(() => {
          if (authFlowStateRef.current.runId !== nextRunId) return;
          if (authFlowStateRef.current.syncingAt === null) {
            authFlowStateRef.current.syncingAt = performance.now();
            setAuthOverlayPhase({ kind: "authorizedSyncing", endpoint });
          }
        }, minAuthBeat);
        authFlowStateRef.current.timers.push(autoSyncTimer);

        const freshSnap = await operation();
        if (authFlowStateRef.current.runId !== nextRunId) return;

        const elapsedAuth = performance.now() - authFlowStateRef.current.authorizingAt;
        if (elapsedAuth < minAuthBeat) {
          await waitMs(minAuthBeat - elapsedAuth);
        }
        if (authFlowStateRef.current.runId !== nextRunId) return;

        if (authFlowStateRef.current.syncingAt === null) {
          authFlowStateRef.current.syncingAt = performance.now();
          setAuthOverlayPhase({ kind: "authorizedSyncing", endpoint });
        }

        const elapsedSync = performance.now() - authFlowStateRef.current.syncingAt;
        if (elapsedSync < minSyncBeat) {
          await waitMs(minSyncBeat - elapsedSync);
        }
        if (authFlowStateRef.current.runId !== nextRunId) return;

        setSnapshot(freshSnap);
        if (freshSnap.activities.length > 0) {
          setSelectedActivityId((prev) => prev || freshSnap.activities[0].id);
        }
        setAuthOverlayPhase({
          kind: "completed",
          summary: buildCompletedSummary(freshSnap),
        });
        await waitMs(completedBeat);
        if (authFlowStateRef.current.runId !== nextRunId) return;

        if (dismissModalOnComplete) {
          setShowAccountModal(false);
        }
        setAuthOverlayPhase({ kind: "idle" });
        authFlowStateRef.current.managedByInvoke = false;
      } catch (err) {
        if (authFlowStateRef.current.runId === nextRunId) {
          clearAuthFlowTimers();
          authFlowStateRef.current.managedByInvoke = false;
          setAuthOverlayPhase({ kind: "idle" });
        }
        throw err;
      }
    },
    [buildCompletedSummary, clearAuthFlowTimers, reducedMotion]
  );

  useEffect(() => {
    let unlisteners: Array<() => void> = [];
    subscribeGarminSsoEvents({
      onStatus: (st) => {
        setSsoError(null);
        const reg = pendingSsoRegionRef.current;
        const endpoint = reg === "global" ? "sso.garmin.com" : "sso.garmin.cn";
        const subtitle =
          reg === "global"
            ? tr(lang, "佳明国际官方安全授权", "Garmin Global Official SSO")
            : tr(lang, "佳明中国官方安全授权", "Garmin China Official SSO");

        if (st === "exchanging") {
          setSsoStatus(tr(lang, "已捕获 ST 票据，正在换取 DI-OAuth2 会话…", "Exchanging ST ticket for DI-OAuth2 session…"));
          clearAuthFlowTimers();
          const nextRunId = authFlowStateRef.current.runId + 1;
          authFlowStateRef.current = {
            runId: nextRunId,
            authorizingAt: performance.now(),
            syncingAt: null,
            managedByInvoke: false,
            timers: [],
          };
          setAuthOverlayPhase({ kind: "authorizing", endpoint, subtitle });
        } else if (st === "syncing") {
          setSsoStatus(tr(lang, "授权成功，正在并发拉取 18 项生理与运动遥测…", "Authorized! Syncing 18 Garmin telemetry streams…"));
          const state = authFlowStateRef.current;
          const runId = state.runId;
          const minAuthBeat = reducedMotion ? 280 : 720;
          const elapsed = state.authorizingAt > 0 ? performance.now() - state.authorizingAt : minAuthBeat;
          const delay = Math.max(0, minAuthBeat - elapsed);
          const t = window.setTimeout(() => {
            if (authFlowStateRef.current.runId !== runId) return;
            if (authFlowStateRef.current.syncingAt === null) {
              authFlowStateRef.current.syncingAt = performance.now();
              setAuthOverlayPhase((cur) => ({
                kind: "authorizedSyncing",
                endpoint: cur.kind === "authorizing" ? cur.endpoint : endpoint,
              }));
            }
          }, delay);
          state.timers.push(t);
        }
      },
      onComplete: (snap) => {
        setSsoStatus(null);
        setSsoError(null);
        if (authFlowStateRef.current.managedByInvoke) return;

        const state = authFlowStateRef.current;
        const runId = state.runId;
        const reg = pendingSsoRegionRef.current;
        const endpoint = reg === "global" ? "sso.garmin.com" : "sso.garmin.cn";
        const minAuthBeat = reducedMotion ? 280 : 720;
        const minSyncBeat = reducedMotion ? 360 : 920;
        const completedBeat = reducedMotion ? 240 : 460;

        const now = performance.now();
        const authRem = state.authorizingAt > 0 ? Math.max(0, minAuthBeat - (now - state.authorizingAt)) : 0;

        const t1 = window.setTimeout(() => {
          if (authFlowStateRef.current.runId !== runId) return;
          if (authFlowStateRef.current.syncingAt === null) {
            authFlowStateRef.current.syncingAt = performance.now();
            setAuthOverlayPhase({ kind: "authorizedSyncing", endpoint });
          }
          const syncRem = Math.max(
            0,
            minSyncBeat - (performance.now() - (authFlowStateRef.current.syncingAt ?? performance.now()))
          );
          const t2 = window.setTimeout(() => {
            if (authFlowStateRef.current.runId !== runId) return;
            setSnapshot(snap);
            if (snap.activities.length > 0) setSelectedActivityId(snap.activities[0].id);
            setAuthOverlayPhase({
              kind: "completed",
              summary: buildCompletedSummary(snap),
            });
            const t3 = window.setTimeout(() => {
              if (authFlowStateRef.current.runId !== runId) return;
              setShowAccountModal(false);
              setAuthOverlayPhase({ kind: "idle" });
            }, completedBeat);
            authFlowStateRef.current.timers.push(t3);
          }, syncRem);
          authFlowStateRef.current.timers.push(t2);
        }, authRem);
        state.timers.push(t1);
      },
      onError: (err) => {
        setSsoStatus(null);
        setSsoError(err);
        if (!authFlowStateRef.current.managedByInvoke) {
          clearAuthFlowTimers();
          setAuthOverlayPhase({ kind: "idle" });
        }
        showToast(err);
      },
    }).then((u) => {
      unlisteners = u;
    });
    return () => {
      unlisteners.forEach((fn) => fn());
    };
  }, [buildCompletedSummary, clearAuthFlowTimers, lang, reducedMotion, showToast]);

  const handleSync = useCallback(async () => {
    if (isSyncing) return;
    setIsSyncing(true);
    try {
      const next = await syncTelemetry();
      setSnapshot(next);
      showToast(
        next.isConnected
          ? tr(lang, "佳明云端遥测已同步至最新", "Garmin telemetry synced")
          : tr(lang, "离线演示遥测已刷新", "Demo telemetry refreshed")
      );
    } catch (e) {
      showToast(String(e));
    } finally {
      setIsSyncing(false);
    }
  }, [isSyncing, lang, showToast]);

  // Global Customizable Desktop Keyboard Shortcuts & Hold-⌘ Floating Keycap Overlay
  const lastPrefToggleRef = useRef(0);
  const togglePreferencesModal = useCallback(() => {
    const now = Date.now();
    if (now - lastPrefToggleRef.current < 150) return;
    lastPrefToggleRef.current = now;
    setSettingsInitialSection("general");
    setShowAccountModal((prev) => !prev);
  }, []);

  useEffect(() => {
    let unlisten: (() => void) | null = null;
    let unAbout: (() => void) | null = null;
    let unProg: (() => void) | null = null;
    getAppMeta()
      .then((meta) => setAppMeta(meta))
      .catch(() => {});
    subscribePreferencesShortcut(togglePreferencesModal).then((u) => {
      unlisten = u;
    });
    subscribeOpenAboutUpdate(() => {
      setSettingsInitialSection("about");
      setShowAccountModal(true);
      void handleCheckUpdate(false);
    }).then((u) => {
      unAbout = u;
    });
    subscribeUpdateProgress((ev) => {
      setUpdateProgress(ev);
      if (ev.phase === "error") {
        setInstallingUpdate(false);
      }
    }).then((u) => {
      unProg = u;
    });
    return () => {
      if (unlisten) unlisten();
      if (unAbout) unAbout();
      if (unProg) unProg();
    };
  }, [togglePreferencesModal, handleCheckUpdate]);

  // Silent background update check shortly after launch
  useEffect(() => {
    if (isCaptureMode || !appPrefs.autoCheckUpdates) return;
    const timer = window.setTimeout(() => {
      void handleCheckUpdate(true);
    }, 4500);
    return () => window.clearTimeout(timer);
  }, [isCaptureMode, appPrefs.autoCheckUpdates, handleCheckUpdate]);

  useEffect(() => {
    const isMac = isMacPlatform();
    const holdKey = isMac ? "Meta" : "Control";
    const clearHold = () => {
      if (cmdHoldTimerRef.current !== null) {
        window.clearTimeout(cmdHoldTimerRef.current);
        cmdHoldTimerRef.current = null;
      }
      setShowCmdOverlay(false);
    };

    const onKeyDown = (e: KeyboardEvent) => {
      // Hold-⌘ overlay detection (180ms hold avoids flash during fast ⌘C / ⌘1)
      if (e.key === holdKey && !e.repeat) {
        if (
          appPrefs.holdCmdOverlay &&
          !showAccountModal &&
          !landscapeSpec &&
          !posterActivity &&
          authOverlayPhase.kind === "idle"
        ) {
          if (cmdHoldTimerRef.current !== null) window.clearTimeout(cmdHoldTimerRef.current);
          cmdHoldTimerRef.current = window.setTimeout(() => {
            cmdHoldTimerRef.current = null;
            setShowCmdOverlay(true);
          }, 180);
        }
        return;
      }

      // Any non-modifier key cancels pending hold reveal immediately
      clearHold();

      // Never hijack custom shortcut recording inside Preferences modal
      if (showAccountModal) return;

      const target = e.target as HTMLElement | null;
      const isEditable =
        target &&
        (target.tagName === "INPUT" ||
          target.tagName === "TEXTAREA" ||
          target.isContentEditable);

      if (matchesShortcutEvent(e, shortcuts.openPreferences, isMac)) {
        e.preventDefault();
        togglePreferencesModal();
      } else if (matchesShortcutEvent(e, shortcuts.navToday, isMac)) {
        e.preventDefault();
        setNavViaKeyboard(true);
        setActiveTab("today");
      } else if (matchesShortcutEvent(e, shortcuts.navActivities, isMac)) {
        e.preventDefault();
        setNavViaKeyboard(true);
        setActiveTab("activities");
      } else if (matchesShortcutEvent(e, shortcuts.navTrends, isMac)) {
        e.preventDefault();
        setNavViaKeyboard(true);
        setActiveTab("trends");
      } else if (matchesShortcutEvent(e, shortcuts.navHub, isMac)) {
        e.preventDefault();
        setNavViaKeyboard(true);
        setActiveTab("hub");
      } else if (matchesShortcutEvent(e, shortcuts.navCoach, isMac)) {
        e.preventDefault();
        setNavViaKeyboard(true);
        setActiveTab("coach");
      } else if (!isEditable && matchesShortcutEvent(e, shortcuts.syncNow, isMac)) {
        e.preventDefault();
        handleSync();
      } else if (!isEditable && matchesShortcutEvent(e, shortcuts.toggleBleHr, isMac)) {
        e.preventDefault();
        void handleToggleBleHr();
      }
    };

    const onKeyUp = (e: KeyboardEvent) => {
      if (e.key === holdKey) {
        clearHold();
      }
    };

    const onVisibility = () => {
      if (document.visibilityState !== "visible") clearHold();
    };

    window.addEventListener("keydown", onKeyDown, { capture: true });
    window.addEventListener("keyup", onKeyUp, { capture: true });
    window.addEventListener("blur", clearHold);
    document.addEventListener("visibilitychange", onVisibility);
    return () => {
      clearHold();
      window.removeEventListener("keydown", onKeyDown, { capture: true });
      window.removeEventListener("keyup", onKeyUp, { capture: true });
      window.removeEventListener("blur", clearHold);
      document.removeEventListener("visibilitychange", onVisibility);
    };
  }, [
    appPrefs.holdCmdOverlay,
    authOverlayPhase.kind,
    handleSync,
    handleToggleBleHr,
    landscapeSpec,
    posterActivity,
    shortcuts,
    showAccountModal,
    togglePreferencesModal,
  ]);

  // Load Trends Explorer Dataset with request-sequence guard (eliminates race / unit bleed-through!)
  useEffect(() => {
    if (activeTab !== "trends") return;
    const reqId = ++trendReqIdRef.current;
    setTrendLockedIndex(null);
    getMetricTrend(trendMetric, trendRange, trendRange === "1Y" ? trendYear : null).then((ds) => {
      if (reqId === trendReqIdRef.current) {
        setTrendDataset(ds);
      }
    });
  }, [activeTab, trendMetric, trendRange, trendYear, snapshot]);

  const openMetricCockpit = (
    kind: HomeMetricKind,
    accentColor: string,
    unit: string,
    opts?: {
      title?: string;
      initialRange?: MetricTimeRange;
      initialYear?: number | null;
      initialLockedIndex?: number | null;
      initialDataset?: MetricTrendDataset | null;
      onSyncLockedIndex?: (idx: number | null) => void;
    }
  ) => {
    setLandscapeSpec({
      title: opts?.title || metricTitle(kind, lang),
      subtitle: tr(
        lang,
        "支持今日至 1 年多尺度曲线及自然年归档切换 · 点击打点可锁定日期",
        "Multi-range 1D to 1Y curve with calendar-year archives · Click point to lock"
      ),
      accentColor,
      unit,
      metricKind: kind,
      initialRange: opts?.initialRange,
      initialYear: opts?.initialYear,
      initialLockedIndex: opts?.initialLockedIndex,
      initialDataset: opts?.initialDataset,
      onSyncLockedIndex: opts?.onSyncLockedIndex,
    });
  };

  const filteredActivities = useMemo(() => {
    if (!snapshot) return [];
    return snapshot.activities.filter((a) => {
      const catOk =
        activityFilter === "all"
          ? true
          : activityFilter === "other"
          ? a.category !== "run" && a.category !== "strength"
          : a.category === activityFilter;
      if (!catOk) return false;
      if (!activitySearch.trim()) return true;
      const q = activitySearch.toLowerCase();
      return (
        localizeText(a.title, lang).toLowerCase().includes(q) ||
        a.title.toLowerCase().includes(q) ||
        a.isoDate.includes(q)
      );
    });
  }, [snapshot, activityFilter, activitySearch, lang]);

  const selectedActivity = useMemo(() => {
    if (!snapshot) return null;
    return (
      filteredActivities.find((a) => a.id === selectedActivityId) ||
      filteredActivities[0] ||
      snapshot.activities[0] ||
      null
    );
  }, [snapshot, filteredActivities, selectedActivityId]);

  // On-demand hydration of 600-point `/details` stream for older workouts (#11..#30)
  const hydratingActRef = useRef<Set<string>>(new Set());
  useEffect(() => {
    if (!snapshot?.isConnected || !selectedActivity) return;
    if (selectedActivity.hrSeries.length > 24) return;
    if (hydratingActRef.current.has(selectedActivity.id)) return;
    hydratingActRef.current.add(selectedActivity.id);
    ensureActivityDetails(selectedActivity.id)
      .then((updated) => setSnapshot(updated))
      .catch(() => {});
  }, [snapshot?.isConnected, selectedActivity]);

  // Auto-align `overlayChannel` to channels that actually carry telemetry on `selectedActivity`
  useEffect(() => {
    if (!selectedActivity) return;
    const hasCh = (ch: typeof overlayChannel) => {
      if (ch === "none") return true;
      const arr =
        ch === "power"
          ? selectedActivity.powerSeries
          : ch === "pace"
          ? selectedActivity.paceSpeedSeries
          : ch === "elevation"
          ? selectedActivity.elevationSeries
          : ch === "cadence"
          ? selectedActivity.cadenceSeries
          : selectedActivity.gctSeries;
      return arr && arr.length === selectedActivity.hrSeries.length && arr.some((v) => v > 0);
    };
    if (!hasCh(overlayChannel)) {
      if (hasCh("power")) setOverlayChannel("power");
      else if (hasCh("pace")) setOverlayChannel("pace");
      else if (hasCh("cadence")) setOverlayChannel("cadence");
      else if (hasCh("elevation")) setOverlayChannel("elevation");
      else setOverlayChannel("none");
    }
  }, [selectedActivity, overlayChannel]);

  // Reset muscle filter when switching selected activity
  useEffect(() => {
    setFocusedMuscleGroup(null);
  }, [selectedActivity?.id]);

  // ArrowUp / ArrowDown keyboard navigation across the activity master list
  useEffect(() => {
    if (activeTab !== "activities" || landscapeSpec || posterActivity || showAccountModal) return;
    const onKey = (e: KeyboardEvent) => {
      if (e.target instanceof HTMLInputElement || e.target instanceof HTMLTextAreaElement) return;
      if (e.key !== "ArrowDown" && e.key !== "ArrowUp") return;
      if (filteredActivities.length === 0) return;
      e.preventDefault();
      const curIdx = filteredActivities.findIndex((a) => a.id === selectedActivity?.id);
      const nextIdx =
        e.key === "ArrowDown"
          ? Math.min(filteredActivities.length - 1, Math.max(0, curIdx) + 1)
          : Math.max(0, (curIdx < 0 ? 0 : curIdx) - 1);
      setSelectedActivityId(filteredActivities[nextIdx].id);
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [activeTab, filteredActivities, selectedActivity?.id, landscapeSpec, posterActivity, showAccountModal]);

  const filteredPrs = useMemo(() => {
    if (!snapshot) return [];
    if (prFilter === "all") return snapshot.personalRecords;
    return snapshot.personalRecords.filter((p) => p.category === prFilter);
  }, [snapshot, prFilter]);

  const exportActivityGpx = async (act: ActivityItem) => {
    if (act.routePoints.length < 2) return;
    const trkpts = act.routePoints
      .map(
        (p) =>
          `      <trkpt lat="${p.lat.toFixed(6)}" lon="${p.lon.toFixed(6)}"><ele>${p.alt.toFixed(
            1
          )}</ele></trkpt>`
      )
      .join("\n");
    const xml = `<?xml version="1.0" encoding="UTF-8"?>\n<gpx version="1.1" creator="CarbonTrack Desktop">\n  <trk>\n    <name>${act.title}</name>\n    <trkseg>\n${trkpts}\n    </trkseg>\n  </trk>\n</gpx>`;
    const ok = await saveExportFile({
      defaultName: `CarbonTrack_${act.isoDate}.gpx`,
      ext: "gpx",
      textData: xml,
    });
    if (ok) showToast(tr(lang, "GPX 轨迹文件已导出", "GPX track exported"));
  };

  if (!snapshot) {
    return (
      <div className="w-full h-full flex items-center justify-center mono text-sm" style={{ color: "var(--text-sub)" }}>
        CARBONTRACK INITIALIZING…
      </div>
    );
  }

  const regionDomain = snapshot.region === "global" ? "garmin.com" : "garmin.cn";
  const latestSyncLabel = (() => {
    void clockTick;
    if (isSyncing) return tr(lang, "正在同步…", "Syncing…");
    const parsed = snapshot.lastUpdatedIso ? new Date(snapshot.lastUpdatedIso) : null;
    if (!parsed || Number.isNaN(parsed.getTime())) {
      return tr(lang, "最新同步 刚刚", "Synced just now");
    }
    const now = new Date();
    const diffSec = Math.max(0, Math.floor((now.getTime() - parsed.getTime()) / 1000));
    const sameDay =
      parsed.getFullYear() === now.getFullYear() &&
      parsed.getMonth() === now.getMonth() &&
      parsed.getDate() === now.getDate();
    const hh = String(parsed.getHours()).padStart(2, "0");
    const mm = String(parsed.getMinutes()).padStart(2, "0");
    if (diffSec < 60) {
      return tr(lang, `刚刚同步 · ${hh}:${mm}`, `Just synced · ${hh}:${mm}`);
    }
    if (diffSec < 3600 && sameDay) {
      const mins = Math.floor(diffSec / 60);
      return tr(lang, `${mins}分钟前 · ${hh}:${mm}`, `${mins}m ago · ${hh}:${mm}`);
    }
    if (sameDay) {
      return tr(lang, `最新同步 ${hh}:${mm}`, `Synced ${hh}:${mm}`);
    }
    const mo = String(parsed.getMonth() + 1).padStart(2, "0");
    const da = String(parsed.getDate()).padStart(2, "0");
    return tr(lang, `最新同步 ${mo}-${da} ${hh}:${mm}`, `Synced ${mo}-${da} ${hh}:${mm}`);
  })();
  const padClass = designPrefs.density === "compact" ? "p-3.5 gap-3" : "p-4.5 gap-3.5";
  const cardPad = designPrefs.density === "compact" ? "p-3.5" : "p-4";
  const isDocHidden = typeof document !== "undefined" && document.hidden;
  const enterCls = navViaKeyboard || reducedMotion || isDocHidden ? "" : "carbon-enter";
  const staggerStyle = (i: number): React.CSSProperties =>
    navViaKeyboard || reducedMotion || isDocHidden ? {} : ({ "--stagger": Math.min(i, 7) } as React.CSSProperties);
  const skipLayoutProjection = Boolean(reducedMotion || isCaptureMode || isDocHidden);
  const renderSlidingPill = (
    layoutId: string,
    className: string,
    style: React.CSSProperties
  ) =>
    skipLayoutProjection ? (
      <span className={className} style={style} />
    ) : (
      <motion.span layoutId={layoutId} transition={NAV_SPRING} className={className} style={style} />
    );

  const isAnyModalActive = Boolean(
    landscapeSpec || posterActivity || showAccountModal || authOverlayPhase.kind !== "idle"
  );

  return (
    <LayoutGroup>
      <div className="w-full h-full relative overflow-hidden" style={{ background: "var(--bg-canvas)" }}>
        <div
          className={`w-full h-full flex flex-col overflow-hidden apple-bg-shell ${
            isAnyModalActive ? "apple-bg-shell-frosted" : ""
          }`}
        >
        {/* Top 2px Carbon Ignition Line */}
        <div
          className={`h-[2px] w-full shrink-0 ${isSyncing ? "animate-sync-line" : ""}`}
          style={{
            background: "linear-gradient(90deg, #CC0000 0%, var(--primary) 52%, var(--secondary) 100%)",
          }}
        />

        <div className="flex flex-1 min-h-0">
          {/* Multi-Zone Precision Telemetry Sidebar (Inspired by @dobroslav_dev Pulse / Voxwell / Accord) */}
          <CarbonSidebar
            snapshot={snapshot}
            lang={lang}
            activeTab={activeTab}
            selectedActivityId={selectedActivity?.id ?? selectedActivityId}
            agentSessionCount={agentSessions.length}
            icloudActive={agentStorageStatus?.activeBackend === "icloud"}
            avatarLoadError={avatarLoadError}
            onAvatarError={() => setAvatarLoadError(true)}
            renderSlidingPill={renderSlidingPill}
            onSelectTab={(tab) => {
              setNavViaKeyboard(false);
              setActiveTab(tab);
            }}
            onSelectActivity={(actId) => {
              setNavViaKeyboard(false);
              setActivityFilter("all");
              setActivitySearch("");
              setSelectedActivityId(actId);
              setActiveTab("activities");
            }}
            onOpenCalendarHub={() => {
              setNavViaKeyboard(false);
              setHubSubTab("calendar");
              setActiveTab("hub");
            }}
            onOpenMetricCockpit={openMetricCockpit}
            onOpenPreferences={(sec) => {
              setSettingsInitialSection(sec);
              setShowAccountModal(true);
            }}
            bleHr={bleHr}
            onToggleBleHr={handleToggleBleHr}
            shortcuts={shortcuts}
            showCmdOverlay={showCmdOverlay}
            updateAvailableVersion={
              updateResult?.status === "available" ? updateResult.latestVersion : null
            }
          />

          {/* Main Desktop Workspace Area */}
          <div className="flex-1 flex flex-col min-w-0 min-h-0">
            {/* Top Drag & Status Header (Precision Desktop Scale) */}
            <header
              data-tauri-drag-region
              className="px-5 py-2.5 border-b flex items-center justify-between shrink-0"
              style={{ borderColor: "var(--outline-soft)" }}
            >
              <div className="pointer-events-none flex items-center gap-2.5">
                <h1 className="text-[16.5px] font-semibold tracking-tight">
                  {activeTab === "today"
                    ? tr(lang, "今日概览", "My Day")
                    : activeTab === "activities"
                    ? tr(lang, "运动记录", "Activities")
                    : activeTab === "trends"
                    ? tr(lang, "体能趋势", "Trends")
                    : activeTab === "hub"
                    ? tr(lang, "训练计划", "Training")
                    : tr(lang, "AI 教练", "AI Coach")}
                </h1>
                <span className="text-[12px]" style={{ color: "var(--text-sub)" }}>
                  {localizeText(snapshot.dateHeaderText, lang)}
                </span>
                {!snapshot.isConnected && (
                  <span
                    className="px-2 py-0.5 rounded-full text-[10.5px] font-medium border"
                    style={{
                      background: "rgba(255,185,95,0.12)",
                      borderColor: "rgba(255,185,95,0.35)",
                      color: "var(--tertiary)",
                    }}
                  >
                    {tr(lang, "演示数据", "Demo")}
                  </span>
                )}
              </div>

              <div className="flex items-center gap-2">
                <div
                  className="flex items-center gap-2 pl-3 pr-1 py-1 rounded-full border"
                  style={{ background: "var(--surface)", borderColor: "var(--outline)" }}
                >
                  <span
                    className="text-[11px] mono flex items-center gap-1.5 select-none"
                    style={{ color: "var(--text-sub)" }}
                  >
                    <span
                      className={`w-1.5 h-1.5 rounded-full shrink-0 ${isSyncing ? "animate-pulse" : ""}`}
                      style={{
                        background: snapshot.isConnected ? "var(--secondary)" : "var(--tertiary)",
                      }}
                    />
                    <span>{latestSyncLabel}</span>
                  </span>
                  <span className="w-[1px] h-3.5" style={{ background: "var(--outline)" }} />
                  <button
                    type="button"
                    onClick={handleSync}
                    disabled={isSyncing}
                    title={tr(
                      lang,
                      `立即同步佳明数据 (${formatShortcutBadge(shortcuts.syncNow)})`,
                      `Sync Garmin Data (${formatShortcutBadge(shortcuts.syncNow)})`
                    )}
                    className="relative px-2.5 py-0.5 rounded-full font-medium text-[11.5px] flex items-center gap-1.5 cursor-pointer carbon-press disabled:opacity-60"
                    style={{
                      background: "var(--surface-hi)",
                      color: "var(--text-main)",
                    }}
                  >
                    <RefreshCw className={`w-3 h-3 ${isSyncing ? "animate-spin" : ""}`} style={{ color: "var(--secondary)" }} />
                    <span>{tr(lang, "同步", "Sync")}</span>
                    {showCmdOverlay && (
                      <span className="cmd-keycap-overlay absolute inset-0 rounded-full flex items-center justify-center mono text-[10.5px] font-semibold pointer-events-none">
                        {formatShortcutBadge(shortcuts.syncNow)}
                      </span>
                    )}
                  </button>
                </div>
              </div>
            </header>

            {/* Symmetric Animated Toast Banner */}
            <AnimatePresence>
              {toast && (
                <motion.div
                  initial={{ opacity: 0, y: 14, scale: 0.96 }}
                  animate={{ opacity: 1, y: 0, scale: 1, transition: { duration: 0.2, ease: [0.23, 1, 0.32, 1] } }}
                  exit={{ opacity: 0, y: 10, scale: 0.97, transition: { duration: 0.15 } }}
                  className="fixed bottom-5 right-6 z-50 px-4 py-2.5 rounded-xl text-xs font-semibold shadow-2xl border mono"
                  style={{
                    background: "var(--surface-hi)",
                    borderColor: "var(--primary)",
                    color: "var(--text-main)",
                  }}
                >
                  {toast}
                </motion.div>
              )}
            </AnimatePresence>

            {/* ==================== WORKSPACE 1: MY DAY V2 (3-COL MONOCHROME EDITORIAL COCKPIT) ==================== */}
            {activeTab === "today" && (
              <MyDayV2
                snapshot={snapshot}
                lang={lang}
                padClass={padClass}
                cardPad={cardPad}
                enterCls={enterCls}
                staggerStyle={staggerStyle}
                showStepGoalEditor={showStepGoalEditor}
                stepGoalInput={stepGoalInput}
                setStepGoalInput={setStepGoalInput}
                setShowStepGoalEditor={setShowStepGoalEditor}
                onSaveStepGoal={async () => {
                  const g = parseInt(stepGoalInput, 10);
                  if (g >= 1000) {
                    setSnapshot(await updateStepGoal(g));
                    setShowStepGoalEditor(false);
                    showToast(tr(lang, `步数目标已更新为 ${g}`, `Step goal updated to ${g}`));
                  }
                }}
                showWeightEditor={showWeightEditor}
                weightInput={weightInput}
                setWeightInput={setWeightInput}
                goalWeightInput={goalWeightInput}
                setGoalWeightInput={setGoalWeightInput}
                setShowWeightEditor={setShowWeightEditor}
                onSaveWeight={async () => {
                  const w = parseFloat(weightInput);
                  const g = parseFloat(goalWeightInput);
                  if (w > 25) {
                    setSnapshot(await logWeight(w, isNaN(g) ? null : g));
                    setShowWeightEditor(false);
                    showToast(tr(lang, `体重已记录：${w.toFixed(1)} kg`, `Logged ${w.toFixed(1)} kg`));
                  }
                }}
                onAddWater={async () => {
                  setSnapshot(await updateHydration(250));
                  showToast(tr(lang, "已补充 +250 ml 饮水", "+250 ml hydration logged"));
                }}
                onOpenMetricCockpit={openMetricCockpit}
                onSelectActivity={(actId) => {
                  setNavViaKeyboard(false);
                  setActivityFilter("all");
                  setActivitySearch("");
                  setSelectedActivityId(actId);
                  setActiveTab("activities");
                }}
                onOpenCalendarHub={() => {
                  setNavViaKeyboard(false);
                  setHubSubTab("calendar");
                  setActiveTab("hub");
                }}
                bleHr={bleHr}
                bleWindowSeconds={appPrefs.bleWindowSeconds}
              />
            )}

            {/* ==================== WORKSPACE 2: ACTIVITIES WORKBENCH (MASTER-DETAIL + LARGE DATA SCROLL) ==================== */}
            {activeTab === "activities" && (
              <main key="ws-activities" className="flex-1 flex min-h-0 overflow-hidden">
                {/* Left Master Activity Stream (334px, Internal Scroll for 100+ Activities) */}
                <section
                  className="w-[334px] border-r p-4 flex flex-col gap-3 shrink-0 min-h-0"
                  style={{ background: "var(--bg-subpanel)", borderColor: "var(--outline)" }}
                >
                  <div
                    className="p-3 rounded-xl border carbon-weave flex items-center justify-between shrink-0"
                    style={{ background: "var(--surface)", borderColor: "var(--outline)" }}
                  >
                    <div>
                      <div className="text-[10.5px]" style={{ color: "var(--text-sub)" }}>
                        {tr(lang, "近7日训练负荷", "7-Day Acute Load")}
                      </div>
                      <div className="mono text-[15.5px] font-bold">
                        {snapshot.trainingStatus.sevenDayLoad}{" "}
                        <span className="text-[11px] font-normal" style={{ color: "var(--secondary)" }}>
                          ACWR {snapshot.trainingStatus.acwr.toFixed(2)}
                        </span>
                      </div>
                    </div>
                    <span
                      className="mono text-[11px] px-2.5 py-0.5 rounded-full"
                      style={{ background: "rgba(255,85,65,0.14)", color: "var(--primary)" }}
                    >
                      {filteredActivities.length} / {snapshot.activities.length}
                    </span>
                  </div>

                  {/* Sliding Filter Chips */}
                  <div
                    className="grid grid-cols-4 gap-1 p-1 rounded-xl border text-xs shrink-0"
                    style={{ background: "var(--surface)", borderColor: "var(--outline)" }}
                  >
                    {(
                      [
                        ["all", tr(lang, "全部", "All")],
                        ["run", tr(lang, "跑步", "Run")],
                        ["strength", tr(lang, "力量", "Lift")],
                        ["other", tr(lang, "其他", "Other")],
                      ] as const
                    ).map(([k, lbl]) => {
                      const active = activityFilter === k;
                      return (
                        <button
                          key={k}
                          type="button"
                          onClick={() => setActivityFilter(k)}
                          className="relative py-1.5 rounded-lg font-semibold cursor-pointer carbon-press"
                          style={{
                            color: active ? "var(--on-primary)" : "var(--text-sub)",
                          }}
                        >
                          {active &&
                            renderSlidingPill("activityCatPill", "absolute inset-0 rounded-lg", {
                              background: "var(--primary)",
                            })}
                          <span className="relative z-10">{lbl}</span>
                        </button>
                      );
                    })}
                  </div>

                  <div className="relative shrink-0">
                    <Search
                      className="w-3.5 h-3.5 absolute left-3 top-1/2 -translate-y-1/2"
                      style={{ color: "var(--text-muted)" }}
                    />
                    <input
                      type="text"
                      value={activitySearch}
                      onChange={(e) => setActivitySearch(e.target.value)}
                      placeholder={tr(lang, "搜索运动名称或日期 · ↑↓ 切换", "Filter workouts · ↑↓ to navigate")}
                      className="w-full pl-8 pr-3 py-2 rounded-xl text-xs border outline-none"
                      style={{ background: "var(--surface)", borderColor: "var(--outline)" }}
                    />
                  </div>

                  {/* Bounded Scroll Container for Dozens/Hundreds of Workouts */}
                  <div className="flex-1 min-h-0 overflow-y-auto space-y-2.5 pr-1">
                    {filteredActivities.map((act, idx) => {
                      const selected = selectedActivity?.id === act.id;
                      return (
                        <div
                          key={act.id}
                          onClick={() => setSelectedActivityId(act.id)}
                          className={`carbon-card carbon-card-interactive p-3.5 ${selected ? "top-accent-red" : ""} ${enterCls}`}
                          style={{
                            ...staggerStyle(idx),
                            borderColor: selected ? "var(--primary)" : "var(--outline)",
                          }}
                        >
                          <div className="flex items-center gap-2.5 min-w-0">
                            <span
                              className="w-8 h-8 rounded-lg flex items-center justify-center shrink-0"
                              style={{
                                background:
                                  act.category === "strength"
                                    ? "rgba(255,185,95,0.16)"
                                    : "rgba(255,85,65,0.16)",
                                color:
                                  act.category === "strength" ? "var(--tertiary)" : "var(--primary)",
                              }}
                            >
                              {act.category === "strength" ? (
                                <Dumbbell className="w-4 h-4" />
                              ) : (
                                <Activity className="w-4 h-4" />
                              )}
                            </span>
                            <div className="min-w-0 flex-1">
                              <div className="font-semibold text-sm truncate">
                                {localizeText(act.title, lang)}
                              </div>
                              <div className="text-[11px] truncate" style={{ color: "var(--text-sub)" }}>
                                {act.isoDate} · {localizeText(act.subtitle, lang)}
                              </div>
                            </div>
                          </div>

                          <div
                            className="grid grid-cols-3 gap-2 mt-3 pt-2.5 border-t text-xs"
                            style={{ borderColor: "var(--outline-soft)" }}
                          >
                            {(() => {
                              const items: Array<[string, string]> =
                                act.category === "strength"
                                  ? [
                                      [tr(lang, "用时", "Time"), act.durationText],
                                      [tr(lang, "动作组数", "Sets"), `${act.totalSets} ${tr(lang, "组", "s")}`],
                                      [
                                        tr(lang, "抗阻容量", "Volume"),
                                        act.totalVolumeKg > 0
                                          ? `${Math.round(act.totalVolumeKg).toLocaleString()} kg`
                                          : `${act.totalReps} ${tr(lang, "次", "r")}`,
                                      ],
                                    ]
                                  : act.category === "run"
                                  ? [
                                      [tr(lang, "距离", "Dist"), `${act.distanceKm.toFixed(2)} km`],
                                      [tr(lang, "用时", "Time"), act.durationText],
                                      [tr(lang, "配速", "Pace"), act.avgPaceText],
                                    ]
                                  : act.distanceKm >= 0.1
                                  ? [
                                      [tr(lang, "时长", "Time"), act.durationText],
                                      [tr(lang, "均/峰心率", "HR"), `${act.avgHr}/${act.maxHr}`],
                                      [tr(lang, "消耗", "Burn"), `${act.caloriesKcal} kcal`],
                                    ]
                                  : [
                                      [tr(lang, "时长", "Time"), act.durationText],
                                      [tr(lang, "均/峰心率", "HR"), `${act.avgHr}/${act.maxHr}`],
                                      [tr(lang, "消耗", "Burn"), `${act.caloriesKcal} kcal`],
                                    ];
                              return items.map(([lbl, val]) => (
                                <div key={lbl}>
                                  <div className="text-[10px]" style={{ color: "var(--text-muted)" }}>
                                    {lbl}
                                  </div>
                                  <div className="mono font-semibold truncate" style={{ color: "var(--text-main)" }}>
                                    {val}
                                  </div>
                                </div>
                              ));
                            })()}
                          </div>
                        </div>
                      );
                    })}
                  </div>
                </section>

                {/* Right Bounded Full-Viewport Deep-Dive Inspector (Fixed Viewport Height + Internal Scroll) */}
                {selectedActivity && (
                  <section key={selectedActivity.id} className="flex-1 h-full min-h-0 overflow-hidden">
                    <div className={`h-full min-h-0 flex flex-col overflow-hidden ${padClass}`}>
                      {/* Inspector Header */}
                      <div className="flex items-center justify-between gap-4 shrink-0">
                        <div>
                          <div className="flex items-center gap-2.5">
                            {editingTitleId === selectedActivity.id ? (
                              <div className="flex items-center gap-2">
                                <input
                                  type="text"
                                  value={titleDraft}
                                  onChange={(e) => setTitleDraft(e.target.value)}
                                  className="px-2.5 py-1 rounded-lg text-base font-semibold border"
                                  style={{ background: "var(--bg-subpanel)", borderColor: "var(--primary)" }}
                                />
                                <button
                                  type="button"
                                  onClick={async () => {
                                    if (titleDraft.trim()) {
                                      setSnapshot(await renameActivity(selectedActivity.id, titleDraft));
                                      setEditingTitleId(null);
                                      showToast(tr(lang, "活动名称已更新", "Activity renamed"));
                                    }
                                  }}
                                  className="px-2.5 py-1 rounded-lg text-xs font-semibold cursor-pointer carbon-press"
                                  style={{ background: "var(--primary)", color: "var(--on-primary)" }}
                                >
                                  {tr(lang, "保存", "Save")}
                                </button>
                              </div>
                            ) : (
                              <h2 className="text-[16.5px] font-semibold">
                                {localizeText(selectedActivity.title, lang)}
                              </h2>
                            )}
                            <span
                              className="px-2 py-0.5 rounded-full text-[11px] mono border"
                              style={{
                                background: "rgba(255,185,95,0.14)",
                                borderColor: "rgba(255,185,95,0.35)",
                                color: "var(--tertiary)",
                              }}
                            >
                              {localizeText(selectedActivity.benefitBadge, lang)}
                            </span>
                          </div>
                          <div className="text-[11.5px] mt-0.5" style={{ color: "var(--text-sub)" }}>
                            {selectedActivity.isoDate} · {localizeText(selectedActivity.subtitle, lang)} ·{" "}
                            {tr(lang, "有氧 TE", "Aerobic TE")} {selectedActivity.aerobicTe.toFixed(1)} ·{" "}
                            {selectedActivity.caloriesKcal} kcal
                            {selectedActivity.weatherSummary
                              ? ` · ${localizeText(selectedActivity.weatherSummary, lang)}`
                              : ""}
                          </div>
                        </div>

                        <div className="flex items-center gap-2 shrink-0">
                          <button
                            type="button"
                            onClick={() => {
                              setTitleDraft(selectedActivity.title);
                              setEditingTitleId(selectedActivity.id);
                            }}
                            className="px-3.5 py-2 rounded-xl border text-xs font-medium flex items-center gap-1.5 cursor-pointer carbon-press"
                            style={{ background: "var(--surface)", borderColor: "var(--outline)" }}
                          >
                            <Edit3 className="w-3.5 h-3.5" />
                            {tr(lang, "重命名", "Rename")}
                          </button>
                          {selectedActivity.routePoints.length >= 2 && (
                            <button
                              type="button"
                              onClick={() => exportActivityGpx(selectedActivity)}
                              className="px-3.5 py-2 rounded-xl border text-xs font-medium flex items-center gap-1.5 cursor-pointer carbon-press"
                              style={{ background: "var(--surface)", borderColor: "var(--outline)" }}
                            >
                              <Download className="w-3.5 h-3.5" />
                              .GPX
                            </button>
                          )}
                          <button
                            type="button"
                            onClick={() => setPosterActivity(selectedActivity)}
                            className="px-4 py-2 rounded-xl text-xs font-semibold flex items-center gap-1.5 cursor-pointer carbon-press"
                            style={{ background: "var(--primary)", color: "var(--on-primary)" }}
                          >
                            <ImageIcon className="w-3.5 h-3.5" />
                            {tr(lang, "生成运动海报", "Share Poster")}
                          </button>
                        </div>
                      </div>

                      {/* 4 Sport-Specific Hero KPI Cards (Neutral Primary Values, Zero Fake 0.00 km / -- Pace) */}
                      {(() => {
                        const isStrength = selectedActivity.category === "strength";
                        const isRun = selectedActivity.category === "run";
                        const isIndoorNoDist = !isStrength && !isRun && selectedActivity.distanceKm < 0.1;

                        const kpis: Array<{ label: string; value: string; suffix?: string }> = isStrength
                          ? [
                              {
                                label: tr(lang, "净做功 / 总时长", "Work / Total Time"),
                                value: selectedActivity.workDurationText,
                                suffix: `/ ${selectedActivity.durationText}`,
                              },
                              {
                                label: tr(lang, "动作与有效组数", "Sets & Reps"),
                                value: `${selectedActivity.totalSets} ${tr(lang, "组", "sets")}`,
                                suffix: `· ${selectedActivity.totalReps} ${tr(lang, "次", "reps")}`,
                              },
                              {
                                label: tr(lang, "抗阻总容量", "Total Volume"),
                                value: `${Math.round(selectedActivity.totalVolumeKg).toLocaleString()} kg`,
                              },
                              {
                                label: tr(lang, "平均 / 最高心率", "Avg / Max HR"),
                                value: `${selectedActivity.avgHr}`,
                                suffix: `/ ${selectedActivity.maxHr} bpm`,
                              },
                            ]
                          : isRun
                          ? [
                              {
                                label: tr(lang, "跑步距离", "Run Distance"),
                                value: `${selectedActivity.distanceKm.toFixed(2)} km`,
                              },
                              {
                                label: tr(lang, "运动用时", "Duration"),
                                value: selectedActivity.durationText,
                              },
                              {
                                label: tr(lang, "平均配速", "Avg Pace"),
                                value: selectedActivity.avgPaceText,
                              },
                              {
                                label: tr(lang, "平均 / 最高心率", "Avg / Max HR"),
                                value: `${selectedActivity.avgHr}`,
                                suffix: `/ ${selectedActivity.maxHr} bpm`,
                              },
                            ]
                          : isIndoorNoDist
                          ? [
                              {
                                label: tr(lang, "训练时长", "Duration"),
                                value: selectedActivity.durationText,
                              },
                              {
                                label: tr(lang, "平均 / 最高心率", "Avg / Max HR"),
                                value: `${selectedActivity.avgHr}`,
                                suffix: `/ ${selectedActivity.maxHr} bpm`,
                              },
                              {
                                label: tr(lang, "活动消耗", "Active Burn"),
                                value: `${selectedActivity.caloriesKcal} kcal`,
                              },
                              {
                                label:
                                  (selectedActivity.floorsClimbed ?? 0) > 0
                                    ? tr(lang, "累计攀爬楼层", "Floors Climbed")
                                    : tr(lang, "有氧训练效果", "Aerobic TE"),
                                value:
                                  (selectedActivity.floorsClimbed ?? 0) > 0
                                    ? `${selectedActivity.floorsClimbed} ${tr(lang, "层", "fl")}`
                                    : `${selectedActivity.aerobicTe.toFixed(1)}`,
                              },
                            ]
                          : [
                              {
                                label: tr(lang, "运动时长", "Duration"),
                                value: selectedActivity.durationText,
                              },
                              {
                                label: tr(lang, "平均 / 最高心率", "Avg / Max HR"),
                                value: `${selectedActivity.avgHr}`,
                                suffix: `/ ${selectedActivity.maxHr} bpm`,
                              },
                              {
                                label: tr(lang, "活动消耗", "Active Burn"),
                                value: `${selectedActivity.caloriesKcal} kcal`,
                              },
                              {
                                label: tr(lang, "场上移动距离", "Movement Distance"),
                                value: `${selectedActivity.distanceKm.toFixed(2)} km`,
                              },
                            ];

                        return (
                          <div className="grid grid-cols-4 gap-3.5 shrink-0">
                            {kpis.map((k, idx) => (
                              <div
                                key={k.label}
                                className={`carbon-card px-3.5 py-2.5 ${enterCls}`}
                                style={staggerStyle(idx)}
                              >
                                <div className="text-[11px]" style={{ color: "var(--text-muted)" }}>
                                  {k.label}
                                </div>
                                <div
                                  className="mono text-[20px] font-bold mt-0.5 whitespace-nowrap"
                                  style={{ color: "var(--text-main)" }}
                                >
                                  {k.value}{" "}
                                  {k.suffix && (
                                    <span className="text-[11px] font-normal" style={{ color: "var(--text-sub)" }}>
                                      {k.suffix}
                                    </span>
                                  )}
                                </div>
                              </div>
                            ))}
                          </div>
                        );
                      })()}

                      {/* Body Split Strictly Bounded to Viewport Height */}
                      {selectedActivity.category === "strength" ? (
                        <div className="flex-1 min-h-0 grid grid-cols-12 gap-4 overflow-hidden">
                          <div className={`col-span-5 h-full min-h-0 overflow-hidden ${enterCls}`} style={staggerStyle(4)}>
                            <AnatomicalMuscleHeatmapCard
                              activations={selectedActivity.muscleActivations}
                              totalVolumeKg={selectedActivity.totalVolumeKg}
                              lang={lang}
                              focusedGroup={focusedMuscleGroup}
                              onFocusGroupChange={setFocusedMuscleGroup}
                            />
                          </div>

                          <div
                            style={staggerStyle(5)}
                            className={`col-span-7 h-full min-h-0 overflow-hidden ${enterCls}`}
                          >
                            <StrengthSetsPanel
                              activity={selectedActivity}
                              lang={lang}
                              focusedMuscleGroup={focusedMuscleGroup}
                              onClearMuscleFilter={() => setFocusedMuscleGroup(null)}
                              onSaveSet={async (actId, setId, weightKg, repsCount) => {
                                const next = await updateStrengthSet(actId, setId, weightKg, repsCount);
                                setSnapshot(next);
                                showToast(tr(lang, "组负重与目标肌群已更新（⌘Z 可撤销）", "Set updated (⌘Z to undo)"));
                              }}
                              onExpandHr={() =>
                                setLandscapeSpec({
                                  title: `${localizeText(selectedActivity.title, lang)} · ${tr(lang, "心率曲线", "Heart Rate")}`,
                                  subtitle: `${selectedActivity.isoDate} · ${selectedActivity.durationText} · ${selectedActivity.hrSeries.length} ${tr(lang, "采样点", "samples")}`,
                                  accentColor: "#FF6E5A",
                                  unit: "bpm",
                                  customSeries: {
                                    labels: buildActivityElapsedLabels(
                                      selectedActivity.hrSeries.length,
                                      selectedActivity.durationSeconds
                                    ),
                                    primary: selectedActivity.hrSeries,
                                    primaryLegend: tr(lang, "心率 (bpm)", "Heart Rate (bpm)"),
                                    averageValue: selectedActivity.avgHr > 0 ? selectedActivity.avgHr : undefined,
                                  },
                                })
                              }
                              buildElapsedLabels={buildActivityElapsedLabels}
                              buildElapsedTicks={buildExactGarminElapsedTicks}
                            />
                          </div>
                        </div>
                      ) : (
                        <div className="flex-1 min-h-0 grid grid-rows-[1.15fr_1fr] gap-5 overflow-hidden">
                          {/* Multi-Channel Synchronized High-Granularity Telemetry Curve Card */}
                          {(() => {
                            const elapsedLabels = buildActivityElapsedLabels(
                              selectedActivity.hrSeries.length,
                              selectedActivity.durationSeconds
                            );
                            const channelDefs = (
                              [
                                ["none", tr(lang, "仅心率", "HR Only"), [] as number[], "", ""],
                                [
                                  "power",
                                  tr(lang, "+功率", "+Power"),
                                  selectedActivity.powerSeries,
                                  "W",
                                  tr(lang, "腕部功率 (W)", "Wrist Power (W)"),
                                ],
                                [
                                  "pace",
                                  tr(lang, "+速度", "+Speed"),
                                  selectedActivity.paceSpeedSeries,
                                  "km/h",
                                  tr(lang, "速度 (km/h)", "Speed (km/h)"),
                                ],
                                [
                                  "elevation",
                                  tr(lang, "+海拔", "+Elev"),
                                  selectedActivity.elevationSeries,
                                  "m",
                                  tr(lang, "海拔 (m)", "Elevation (m)"),
                                ],
                                [
                                  "cadence",
                                  tr(lang, "+步频", "+Cadence"),
                                  selectedActivity.cadenceSeries,
                                  "spm",
                                  tr(lang, "步频 (spm)", "Cadence (spm)"),
                                ],
                                [
                                  "gct",
                                  tr(lang, "+触地", "+GCT"),
                                  selectedActivity.gctSeries,
                                  "ms",
                                  tr(lang, "触地时间 (ms)", "GCT (ms)"),
                                ],
                              ] as const
                            ).filter(
                              ([key, , arr]) =>
                                key === "none" ||
                                (arr.length === selectedActivity.hrSeries.length && arr.some((v) => v > 0))
                            );

                            const activeDef =
                              channelDefs.find(([k]) => k === overlayChannel) || channelDefs[0];
                            const activeSecSeries =
                              activeDef[0] === "none" ? undefined : activeDef[2];
                            const activeSecUnit = activeDef[0] === "none" ? undefined : activeDef[3];
                            const activeSecLegend =
                              activeDef[0] === "none" ? undefined : activeDef[4];

                            return (
                              <div
                                style={staggerStyle(4)}
                                className={`carbon-card top-accent-red p-5 h-full min-h-0 flex flex-col justify-between gap-3 overflow-hidden ${enterCls}`}
                              >
                                <div className="flex items-center justify-between shrink-0">
                                  <div>
                                    <div className="font-semibold text-sm flex items-center gap-2">
                                      <span>
                                        {activeDef[0] === "pace"
                                          ? tr(lang, "心率与移动速度", "Heart Rate & Speed")
                                          : activeDef[0] === "power"
                                          ? tr(lang, "心率与功率", "Heart Rate & Power")
                                          : activeDef[0] === "elevation"
                                          ? tr(lang, "心率与海拔", "Heart Rate & Elevation")
                                          : activeDef[0] === "cadence"
                                          ? tr(lang, "心率与步频", "Heart Rate & Cadence")
                                          : tr(lang, "心率变化曲线", "Heart Rate Curve")}
                                      </span>
                                      <span
                                        className="px-2 py-0.5 rounded text-[10px] mono font-medium"
                                        style={{ background: "var(--surface-hi)", color: "var(--text-sub)" }}
                                      >
                                        {selectedActivity.hrSeries.length} {tr(lang, "采样点", "pts")}
                                      </span>
                                    </div>
                                    <div className="text-xs mono mt-0.5" style={{ color: "var(--text-sub)" }}>
                                      ● {tr(lang, `心率 (均值 ${selectedActivity.avgHr} bpm)`, `HR (Avg ${selectedActivity.avgHr} bpm)`)}
                                      {activeSecLegend ? ` + ● ${activeSecLegend}` : ""}
                                    </div>
                                  </div>

                                  <div className="flex items-center gap-2">
                                    {channelDefs.length > 1 && (
                                      <div
                                        className="flex gap-1 p-1 rounded-xl border text-xs"
                                        style={{ background: "var(--bg-subpanel)", borderColor: "var(--outline)" }}
                                      >
                                        {channelDefs.map(([ch, lbl]) => {
                                          const active = activeDef[0] === ch;
                                          return (
                                            <button
                                              key={ch}
                                              type="button"
                                              onClick={() => setOverlayChannel(ch)}
                                              className="relative px-2.5 py-1 rounded-lg font-semibold cursor-pointer carbon-press"
                                              style={{
                                                color: active ? "var(--primary)" : "var(--text-sub)",
                                              }}
                                            >
                                              {active &&
                                                renderSlidingPill("overlayChannelPill", "absolute inset-0 rounded-lg", {
                                                  background: "rgba(255, 85, 65, 0.14)",
                                                })}
                                              <span className="relative z-10">{lbl}</span>
                                            </button>
                                          );
                                        })}
                                      </div>
                                    )}

                                    <ExpandChartButton
                                      title={tr(lang, "放大本次运动曲线", "Expand workout curve")}
                                      onClick={() => {
                                        setLandscapeSpec({
                                          title: localizeText(selectedActivity.title, lang),
                                          subtitle: `${selectedActivity.isoDate} · ${selectedActivity.durationText} · ${selectedActivity.hrSeries.length} ${tr(lang, "采样点", "samples")}`,
                                          accentColor: "#FF8A78",
                                          secondaryColor: "#4EDEA3",
                                          unit: "bpm",
                                          customSeries: {
                                            labels: elapsedLabels,
                                            primary: selectedActivity.hrSeries,
                                            secondary: activeSecSeries,
                                            primaryLegend: tr(lang, "心率 (bpm)", "Heart Rate (bpm)"),
                                            secondaryLegend: activeSecLegend,
                                            averageValue:
                                              selectedActivity.avgHr > 0 ? selectedActivity.avgHr : undefined,
                                          },
                                        });
                                      }}
                                    />
                                  </div>
                                </div>

                                <div className="flex-1 min-h-0">
                                  <InteractiveTelemetryChart
                                    series={selectedActivity.hrSeries}
                                    secondarySeries={activeSecSeries}
                                    labels={elapsedLabels}
                                    xAxisTickOverride={buildExactGarminElapsedTicks(
                                      selectedActivity.durationSeconds,
                                      6
                                    )}
                                    color="#FF8A78"
                                    secondaryColor="#4EDEA3"
                                    unit="bpm"
                                    secondaryUnit={activeSecUnit}
                                    averageValue={
                                      selectedActivity.avgHr > 0 ? selectedActivity.avgHr : undefined
                                    }
                                    meanPrefix={tr(lang, "均值", "Avg")}
                                    primaryLegend={tr(lang, "心率", "HR")}
                                    secondaryLegend={
                                      activeDef[0] === "none" ? undefined : activeDef[1].replace("+", "")
                                    }
                                    height={200}
                                    fillContainer={true}
                                    yTickCount={5}
                                    xTickCount={6}
                                  />
                                </div>
                              </div>
                            );
                          })()}

                          {/* GPS Map / Scrollable Lap Splits + HR Zones (Bounded Height + Internal Lap Scroll) */}
                          <div className="h-full min-h-0 grid grid-cols-12 gap-5 overflow-hidden">
                            {selectedActivity.routePoints.length >= 2 && (
                              <div
                                style={staggerStyle(5)}
                                className={`col-span-6 h-full min-h-0 carbon-card p-5 flex flex-col gap-3 overflow-hidden ${enterCls}`}
                              >
                                <div className="flex items-center justify-between">
                                  <div className="flex items-center gap-2">
                                    <span className="font-semibold text-sm">
                                      {tr(lang, "运动轨迹", "Movement Track")}
                                    </span>
                                    <span className="mono text-[11px]" style={{ color: "var(--text-muted)" }}>
                                      {selectedActivity.distanceKm.toFixed(2)} km
                                    </span>
                                  </div>
                                  <div className="flex gap-1 text-xs">
                                    <button
                                      type="button"
                                      onClick={() => setRouteColorMode("pace")}
                                      className="px-2.5 py-1 rounded-lg cursor-pointer carbon-press"
                                      style={{
                                        background: routeColorMode === "pace" ? "var(--primary)" : "var(--surface-hi)",
                                        color: routeColorMode === "pace" ? "var(--on-primary)" : "var(--text-sub)",
                                      }}
                                    >
                                      {tr(lang, "按配速", "By Pace")}
                                    </button>
                                    <button
                                      type="button"
                                      onClick={() => setRouteColorMode("hr")}
                                      className="px-2.5 py-1 rounded-lg cursor-pointer carbon-press"
                                      style={{
                                        background: routeColorMode === "hr" ? "var(--primary)" : "var(--surface-hi)",
                                        color: routeColorMode === "hr" ? "var(--on-primary)" : "var(--text-sub)",
                                      }}
                                    >
                                      {tr(lang, "按心率", "By HR")}
                                    </button>
                                  </div>
                                </div>
                                <div className="flex-1">
                                  <GpsRouteCanvas
                                    points={selectedActivity.routePoints}
                                    colorMode={routeColorMode}
                                    totalDistanceKm={selectedActivity.distanceKm}
                                  />
                                </div>
                              </div>
                            )}

                            <div
                              style={staggerStyle(6)}
                              className={`${
                                selectedActivity.routePoints.length >= 2 ? "col-span-6" : "col-span-12"
                              } h-full min-h-0 carbon-card p-5 flex flex-col justify-between gap-3 overflow-hidden ${enterCls}`}
                            >
                              <div className="flex items-center justify-between shrink-0">
                                <span className="font-semibold text-[13px]">
                                  {selectedActivity.splits.length > 0
                                    ? tr(lang, "分圈配速与心率区间", "Lap Splits & Heart Rate Zones")
                                    : tr(lang, "心率强度区间分布", "Heart Rate Zone Breakdown")}
                                </span>
                                {selectedActivity.splits.length > 0 && (
                                  <span className="mono text-[11px]" style={{ color: "var(--text-sub)" }}>
                                    {selectedActivity.splits.length} {tr(lang, "圈记录", "laps")}
                                  </span>
                                )}
                              </div>
                              {selectedActivity.splits.length > 0 ? (
                                <>
                                  <div className="flex-1 min-h-0 overflow-y-auto space-y-1.5 pr-1">
                                    {selectedActivity.splits.map((sp) => (
                                      <div
                                        key={sp.lapIndex}
                                        className="px-3 py-1.5 rounded-lg flex items-center justify-between text-[11.5px] mono border"
                                        style={{
                                          background: sp.isFastest ? "rgba(78,222,163,0.12)" : "var(--bg-subpanel)",
                                          borderColor: sp.isFastest ? "rgba(78,222,163,0.4)" : "var(--outline-soft)",
                                        }}
                                      >
                                        <span>
                                          Lap #{sp.lapIndex} · {sp.distanceText}
                                        </span>
                                        <span
                                          className="font-bold"
                                          style={{ color: sp.isFastest ? "var(--secondary)" : "var(--text-main)" }}
                                        >
                                          {sp.paceText}
                                        </span>
                                        <span style={{ color: "var(--hr)" }}>{sp.avgHr} bpm</span>
                                        <span style={{ color: "var(--primary)" }}>{sp.avgPowerText}</span>
                                      </div>
                                    ))}
                                  </div>
                                  <div className="space-y-1.5 pt-1 shrink-0">
                                    {selectedActivity.hrZones.map((z) => (
                                      <div key={z.zoneLabel} className="flex items-center gap-2.5 text-[11px] mono">
                                        <span className="w-7 font-bold">{z.zoneLabel}</span>
                                        <div
                                          className="flex-1 h-1.5 rounded-full overflow-hidden"
                                          style={{ background: "var(--surface-highest)" }}
                                        >
                                          <div
                                            className="h-full bar-grow-x"
                                            style={{
                                              width: `${z.fraction * 100}%`,
                                              background:
                                                z.accent === "hr"
                                                  ? "var(--hr)"
                                                  : z.accent === "tertiary"
                                                  ? "var(--tertiary)"
                                                  : z.accent === "secondary"
                                                  ? "var(--secondary)"
                                                  : "var(--primary)",
                                            }}
                                          />
                                        </div>
                                        <span className="w-10 text-right" style={{ color: "var(--text-sub)" }}>
                                          {Math.round(z.fraction * 100)}%
                                        </span>
                                      </div>
                                    ))}
                                  </div>
                                </>
                              ) : (
                                <div className="flex-1 min-h-0 flex flex-col justify-around gap-2">
                                  {selectedActivity.hrZones.map((z) => {
                                    const mins = Math.floor(z.seconds / 60);
                                    const secs = z.seconds % 60;
                                    const zDesc =
                                      z.zoneLabel === "Z5"
                                        ? tr(lang, "极限无氧冲刺", "Anaerobic Max")
                                        : z.zoneLabel === "Z4"
                                        ? tr(lang, "乳酸阈值巡航", "Lactate Threshold")
                                        : z.zoneLabel === "Z3"
                                        ? tr(lang, "有氧节奏耐力", "Aerobic Tempo")
                                        : tr(lang, "有氧基础燃脂", "Aerobic Base");
                                    const zCol =
                                      z.accent === "hr"
                                        ? "var(--hr)"
                                        : z.accent === "tertiary"
                                        ? "var(--tertiary)"
                                        : z.accent === "secondary"
                                        ? "var(--secondary)"
                                        : "var(--primary)";
                                    return (
                                      <div
                                        key={z.zoneLabel}
                                        className="px-3.5 py-2 rounded-xl border flex flex-col gap-1.5"
                                        style={{ background: "var(--bg-subpanel)", borderColor: "var(--outline-soft)" }}
                                      >
                                        <div className="flex items-center justify-between text-[11.5px]">
                                          <span className="font-semibold flex items-center gap-2">
                                            <span className="mono font-bold" style={{ color: zCol }}>
                                              {z.zoneLabel}
                                            </span>
                                            <span style={{ color: "var(--text-sub)" }}>{zDesc}</span>
                                          </span>
                                          <span className="mono text-[11px]" style={{ color: "var(--text-main)" }}>
                                            {mins}:{String(secs).padStart(2, "0")} ·{" "}
                                            <strong style={{ color: zCol }}>{Math.round(z.fraction * 100)}%</strong>
                                          </span>
                                        </div>
                                        <div
                                          className="h-2 rounded-full overflow-hidden"
                                          style={{ background: "var(--surface-highest)" }}
                                        >
                                          {z.seconds > 0 && (
                                            <div
                                              className="h-full bar-grow-x"
                                              style={{ width: `${Math.max(2, z.fraction * 100)}%`, background: zCol }}
                                            />
                                          )}
                                        </div>
                                      </div>
                                    );
                                  })}
                                </div>
                              )}
                            </div>
                          </div>
                        </div>
                      )}
                    </div>
                  </section>
                )}
              </main>
            )}

            {/* ==================== WORKSPACE 3: TRENDS (SINGLE-SCREEN PRECISION ANALYTICS + ANIMATED SPLINES) ==================== */}
            {activeTab === "trends" && (
              <main key="ws-trends" className="flex-1 h-full min-h-0 overflow-y-auto">
                <div
                  className={`h-full min-h-[630px] grid grid-rows-[minmax(190px,0.92fr)_auto_minmax(250px,1.26fr)] ${padClass}`}
                >
                  <section className="grid grid-cols-12 gap-3.5 min-h-0">
                    {/* 28D Nightly HRV Baseline Corridor */}
                    <div
                      style={staggerStyle(0)}
                      className={`col-span-7 h-full min-h-0 carbon-card top-accent-green ${cardPad} flex flex-col justify-between gap-2 ${enterCls}`}
                    >
                      <div className="flex items-center justify-between shrink-0">
                        <div>
                          <div className="font-semibold text-[13.5px]">
                            {tr(lang, "夜间 HRV 基线", "Nightly HRV Baseline")}
                          </div>
                          <div className="text-[11px] mt-0.5" style={{ color: "var(--text-sub)" }}>
                            {tr(lang, "昨晚均值", "Last Night")}{" "}
                            <span className="mono font-bold" style={{ color: "var(--secondary)" }}>
                              {snapshot.hrv.lastNightAvgMs} ms
                            </span>{" "}
                            · {localizeText(snapshot.hrv.baselineText, lang)} ({localizeText(snapshot.hrv.statusLabel, lang)})
                          </div>
                        </div>
                        <ExpandChartButton
                          onClick={() =>
                            setLandscapeSpec({
                              title: tr(lang, "夜间 HRV 趋势", "Nightly HRV Trend"),
                              subtitle: localizeText(snapshot.hrv.baselineText, lang),
                              accentColor: "#4EDEA3",
                              unit: "ms",
                              customSeries: {
                                labels: snapshot.hrv.dailyPoints.map((p) => p.date),
                                primary: snapshot.hrv.dailyPoints.map((p) => p.value),
                                primaryLegend: "HRV (ms)",
                              },
                            })
                          }
                        />
                      </div>
                      <div className="flex-1 min-h-0">
                        <HrvCorridorChart
                          points={snapshot.hrv.dailyPoints}
                          fillContainer={true}
                          meanPrefix={tr(lang, "均值", "Avg")}
                        />
                      </div>
                    </div>

                    {/* VO2 Max + Lactate Threshold + Precision 6-Week Volume Pillars */}
                    <div
                      style={staggerStyle(1)}
                      className={`col-span-5 h-full min-h-0 carbon-card ${cardPad} flex flex-col justify-between gap-2 ${enterCls}`}
                    >
                      <div className="flex items-center justify-between shrink-0">
                        <span className="font-semibold text-[13.5px]">
                          {tr(lang, "周跑量与有氧能力", "Weekly Volume & VO2 Max")}
                        </span>
                        <span
                          className="mono text-[11px] px-2.5 py-0.5 rounded-full font-semibold"
                          style={{ background: "rgba(78,222,163,0.15)", color: "var(--secondary)" }}
                        >
                          VO2 Max {snapshot.performance.vo2Max > 0 ? snapshot.performance.vo2Max.toFixed(1) : "--"}
                        </span>
                      </div>

                      <div className="grid grid-cols-2 gap-2 shrink-0">
                        <div
                          className="px-3 py-2 rounded-xl border flex items-center justify-between"
                          style={{ background: "var(--surface-hi)", borderColor: "var(--outline-soft)" }}
                        >
                          <span className="text-[10.5px]" style={{ color: "var(--text-sub)" }}>
                            {tr(lang, "阈值配速", "LT Pace")}
                          </span>
                          <span className="mono text-[14px] font-bold" style={{ color: "var(--primary)" }}>
                            {snapshot.performance.ltPaceText}
                          </span>
                        </div>
                        <div
                          className="px-3 py-2 rounded-xl border flex items-center justify-between"
                          style={{ background: "var(--surface-hi)", borderColor: "var(--outline-soft)" }}
                        >
                          <span className="text-[10.5px]" style={{ color: "var(--text-sub)" }}>
                            {tr(lang, "阈值心率", "LT HR")}
                          </span>
                          <span className="mono text-[14px] font-bold" style={{ color: "var(--hr)" }}>
                            {snapshot.performance.ltHeartRateText}
                          </span>
                        </div>
                      </div>

                      <div
                        className="flex-1 min-h-[78px] rounded-xl border px-3 pt-2.5 pb-1.5 flex items-end justify-around gap-2"
                        style={{ background: "var(--bg-subpanel)", borderColor: "var(--outline-soft)" }}
                      >
                        {snapshot.weeklyVolumes.map((w, idx) => {
                          const maxKm = Math.max(...snapshot.weeklyVolumes.map((b) => b.distanceKm), 1);
                          const hasDist = w.distanceKm > 0.05;
                          const pct = hasDist ? Math.max(6, (w.distanceKm / maxKm) * 100) : 0;
                          const isLast = idx === snapshot.weeklyVolumes.length - 1;
                          return (
                            <div key={w.label} className="flex-1 flex flex-col items-center gap-1 h-full justify-end">
                              <span
                                className="mono text-[10px] font-medium"
                                style={{ color: !hasDist ? "var(--text-muted)" : isLast ? "var(--text-main)" : "var(--text-sub)" }}
                              >
                                {hasDist ? `${w.distanceKm.toFixed(0)}k` : "0k"}
                              </span>
                              <div className="w-full max-w-[26px] flex-1 flex items-end">
                                {hasDist ? (
                                  <div
                                    className="w-full rounded-t-md bar-grow-y"
                                    style={{
                                      height: `${pct}%`,
                                      background: isLast
                                        ? "linear-gradient(180deg, #3DD69C 0%, rgba(61,214,156,0.34) 100%)"
                                        : "linear-gradient(180deg, rgba(61,214,156,0.68) 0%, rgba(61,214,156,0.18) 100%)",
                                      borderTop: isLast ? "1.5px solid #79E8BD" : "1px solid rgba(61,214,156,0.5)",
                                    }}
                                  />
                                ) : (
                                  <div
                                    className="w-full h-[1.5px] rounded-full"
                                    style={{ background: "var(--outline)" }}
                                  />
                                )}
                              </div>
                              <span className="mono text-[9.5px]" style={{ color: "var(--text-muted)" }}>
                                {localizeText(w.label, lang)}
                              </span>
                            </div>
                          );
                        })}
                      </div>
                    </div>
                  </section>

                  {/* Race Predictions Matrix (Compact Single-Row Strip) */}
                  <section className="grid grid-cols-4 gap-3.5 shrink-0">
                    {[
                      [tr(lang, "5K 预测", "5K Pred"), snapshot.performance.fiveKTime, snapshot.performance.fiveKPace],
                      [tr(lang, "10K 预测", "10K Pred"), snapshot.performance.tenKTime, snapshot.performance.tenKPace],
                      [tr(lang, "半马预测", "Half Pred"), snapshot.performance.halfTime, snapshot.performance.halfPace],
                      [tr(lang, "全马预测", "Full Pred"), snapshot.performance.fullTime, snapshot.performance.fullPace],
                    ].map(([dist, time, pace], idx) => (
                      <div
                        key={dist}
                        style={staggerStyle(idx + 2)}
                        className={`carbon-card px-4 py-3 flex items-center justify-between ${enterCls}`}
                      >
                        <div>
                          <div className="text-[11.5px] font-medium" style={{ color: "var(--text-sub)" }}>
                            {dist}
                          </div>
                          <div className="mono text-[21px] font-bold mt-0.5 leading-tight">{time}</div>
                        </div>
                        <span
                          className="mono text-[11.5px] px-2.5 py-1 rounded-lg font-semibold"
                          style={{ background: "var(--surface-hi)", color: "var(--secondary)" }}
                        >
                          {pace}
                        </span>
                      </div>
                    ))}
                  </section>

                  {/* Embedded Multi-Metric Annual History Explorer (True-Pixel Monotone Spline + Visible Summary Strip) */}
                  <section
                    style={staggerStyle(6)}
                    className={`h-full min-h-0 carbon-card top-accent-red ${cardPad} flex flex-col justify-between gap-2.5 overflow-hidden ${enterCls}`}
                  >
                    <div className="flex flex-wrap items-center justify-between gap-2 shrink-0">
                      <div className="flex flex-wrap gap-1">
                        {(
                          [
                            "heartRate",
                            "hrv",
                            "runDistance",
                            "bodyBattery",
                            "stress",
                            "steps",
                            "sleep",
                            "calories",
                            "weight",
                            "fitnessAge",
                            "trainingLoad",
                            "spo2",
                            "hydration",
                          ] as HomeMetricKind[]
                        ).map((m) => (
                          <button
                            key={m}
                            type="button"
                            onClick={() => setTrendMetric(m)}
                            className="px-2.5 py-1 rounded-lg text-[11.5px] font-semibold cursor-pointer carbon-press"
                            style={{
                              background: trendMetric === m ? "var(--primary)" : "var(--surface-hi)",
                              color: trendMetric === m ? "var(--on-primary)" : "var(--text-sub)",
                            }}
                          >
                            {metricTitle(m, lang)}
                          </button>
                        ))}
                      </div>

                      <div className="flex items-center gap-1.5">
                        <div
                          className="flex gap-0.5 p-0.5 rounded-lg border"
                          style={{ background: "var(--bg-subpanel)", borderColor: "var(--outline)" }}
                        >
                          {(["1D", "7D", "1M", "3M", "6M", "1Y"] as MetricTimeRange[]).map((r) => (
                            <button
                              key={r}
                              type="button"
                              onClick={() => {
                                setTrendRange(r);
                                if (r !== "1Y") setTrendYear(null);
                              }}
                              className="px-2 py-0.5 rounded-md text-[11px] mono font-semibold cursor-pointer carbon-press"
                              style={{
                                background: trendRange === r ? "var(--surface-hi)" : "transparent",
                                color: trendRange === r ? "var(--primary)" : "var(--text-sub)",
                              }}
                            >
                              {r}
                            </button>
                          ))}
                        </div>
                        {trendRange === "1Y" &&
                          [2026, 2025, 2024].map((yr) => (
                            <button
                              key={yr}
                              type="button"
                              onClick={() => setTrendYear(trendYear === yr ? null : yr)}
                              className="px-2 py-0.5 rounded-md text-[11px] mono border cursor-pointer carbon-press"
                              style={{
                                background: trendYear === yr ? "rgba(255, 85, 65, 0.12)" : "transparent",
                                borderColor: trendYear === yr ? "rgba(255, 85, 65, 0.48)" : "var(--outline)",
                                color: trendYear === yr ? "var(--primary)" : "var(--text-sub)",
                              }}
                            >
                              {yr}
                            </button>
                          ))}
                        {trendMetric === "heartRate" && trendRange !== "1D" && (
                          <button
                            type="button"
                            onClick={() => setTrendShowSecondaryHr((v) => !v)}
                            className="px-2 py-0.5 rounded-md border text-[10.5px] font-medium cursor-pointer carbon-press"
                            style={{
                              background: trendShowSecondaryHr ? "rgba(61,214,156,0.12)" : "var(--bg-subpanel)",
                              borderColor: trendShowSecondaryHr ? "rgba(61,214,156,0.35)" : "var(--outline)",
                              color: trendShowSecondaryHr ? "var(--secondary)" : "var(--text-sub)",
                            }}
                          >
                            {tr(lang, `对照最高心率：${trendShowSecondaryHr ? "开" : "关"}`, `Peak HR: ${trendShowSecondaryHr ? "On" : "Off"}`)}
                          </button>
                        )}
                        <ExpandChartButton
                          title={tr(lang, `放大 ${metricTitle(trendMetric, lang)}（继承 ${trendRange} 周期）`, `Expand ${metricTitle(trendMetric, lang)} (${trendRange})`)}
                          onClick={() =>
                            openMetricCockpit(
                              trendMetric,
                              trendMetric === "heartRate" ? "#FF6E5A" : "#3DD69C",
                              trendDataset?.unit || "",
                              {
                                initialRange: trendRange,
                                initialYear: trendYear,
                                initialLockedIndex: trendLockedIndex,
                                initialDataset: trendDataset,
                                onSyncLockedIndex: setTrendLockedIndex,
                              }
                            )
                          }
                        />
                      </div>
                    </div>

                    {trendDataset && (
                      <>
                        <div className="flex-1 min-h-0">
                          {(() => {
                            const isHrMultiDay = trendMetric === "heartRate" && trendRange !== "1D";
                            const hasSec = trendDataset.points.some((p) => p.secondaryValue != null && !p.isMissing);
                            const showSec = hasSec && (!isHrMultiDay || trendShowSecondaryHr);
                            return (
                              <InteractiveTelemetryChart
                                series={trendDataset.points.map((p) => p.primaryValue)}
                                secondarySeries={
                                  showSec
                                    ? trendDataset.points.map((p) => p.secondaryValue ?? p.primaryValue)
                                    : undefined
                                }
                                missingMask={trendDataset.points.map((p) => Boolean(p.isMissing))}
                                labels={trendDataset.points.map((p) => p.dateLabel)}
                                color={trendMetric === "heartRate" ? "#FF6E5A" : "#3DD69C"}
                                secondaryColor="#3DD69C"
                                unit={trendDataset.unit}
                                primaryLegend={localizeText(trendDataset.primaryLegend, lang)}
                                secondaryLegend={
                                  showSec && trendDataset.secondaryLegend
                                    ? localizeText(trendDataset.secondaryLegend, lang)
                                    : undefined
                                }
                                lockedIndex={trendLockedIndex}
                                onLockedIndexChange={setTrendLockedIndex}
                                enableKeyboardScrub={!landscapeSpec && !showAccountModal && !posterActivity}
                                meanPrefix={tr(lang, "均值", "Avg")}
                                height={190}
                                fillContainer={true}
                                yTickCount={5}
                                xTickCount={7}
                              />
                            );
                          })()}
                        </div>
                        <div className="grid grid-cols-4 gap-2.5 shrink-0">
                          {[
                            [localizeText(trendDataset.averageLabel, lang), localizeText(trendDataset.averageValue, lang)],
                            [localizeText(trendDataset.highLabel, lang), localizeText(trendDataset.highValue, lang)],
                            [localizeText(trendDataset.lowLabel, lang), localizeText(trendDataset.lowValue, lang)],
                            [localizeText(trendDataset.extraLabel, lang), localizeText(trendDataset.extraValue, lang)],
                          ].map(([l, v], idx) => (
                            <div
                              key={idx}
                              className="px-3 py-2 rounded-xl border flex items-center justify-between"
                              style={{ background: "var(--bg-subpanel)", borderColor: "var(--outline)" }}
                            >
                              <span className="text-[11px]" style={{ color: "var(--text-sub)" }}>
                                {l}
                              </span>
                              <span className="mono text-[14px] font-bold">{v}</span>
                            </div>
                          ))}
                        </div>
                      </>
                    )}
                  </section>
                </div>
              </main>
            )}

            {/* ==================== WORKSPACE 4: TRAINING HUB (FULL-HEIGHT BENTO + 7-COL CALENDAR + DATA SCROLL) ==================== */}
            {activeTab === "hub" && (
              <main key="ws-hub" className={`flex-1 min-h-0 flex flex-col overflow-hidden ${padClass}`}>
                {/* Sliding Sub-Tab Switcher */}
                <div className="flex items-center justify-between gap-4 shrink-0">
                  <div
                    className="inline-flex items-center gap-1 p-1 rounded-xl border"
                    style={{ background: "var(--bg-subpanel)", borderColor: "var(--outline)" }}
                  >
                    {(
                      [
                        ["calendar", tr(lang, "训练日历", "Calendar"), Calendar],
                        ["workouts", tr(lang, "训练课表", "Workouts"), Dumbbell],
                        ["prs", tr(lang, "个人纪录与装备", "Records & Gear"), Trophy],
                      ] as const
                    ).map(([k, title, Icon]) => {
                      const active = hubSubTab === k;
                      return (
                        <button
                          key={k}
                          type="button"
                          onClick={() => setHubSubTab(k)}
                          className="relative px-3.5 py-1.5 rounded-lg text-[11.5px] font-semibold flex items-center gap-1.5 cursor-pointer carbon-press"
                          style={{
                            color: active ? "var(--on-primary)" : "var(--text-sub)",
                          }}
                        >
                          {active &&
                            renderSlidingPill("hubSubTabPill", "absolute inset-0 rounded-lg", {
                              background: "var(--primary)",
                            })}
                          <Icon className="w-3.5 h-3.5 relative z-10" />
                          <span className="relative z-10">{title}</span>
                        </button>
                      );
                    })}
                  </div>

                  {hubSubTab === "prs" && (
                    <div
                      className="inline-flex items-center gap-1 p-1 rounded-xl border text-[11.5px]"
                      style={{ background: "var(--bg-subpanel)", borderColor: "var(--outline)" }}
                    >
                      {(
                        [
                          ["all", tr(lang, "全部", "All"), Trophy],
                          ["步数", tr(lang, "步数", "Steps"), Footprints],
                          ["跑步", tr(lang, "跑步", "Running"), Activity],
                          ["骑行", tr(lang, "骑行", "Cycling"), Bike],
                          ["泳池游泳", tr(lang, "泳池游泳", "Swimming"), Waves],
                          ["力量训练", tr(lang, "力量训练", "Strength"), Dumbbell],
                        ] as const
                      ).map(([cat, label, CatIcon]) => {
                        const active = prFilter === cat;
                        const count =
                          cat === "all"
                            ? snapshot.personalRecords.length
                            : snapshot.personalRecords.filter((p) => p.category === cat).length;
                        return (
                          <button
                            key={cat}
                            type="button"
                            onClick={() => setPrFilter(cat)}
                            className="relative px-2.5 py-1.5 rounded-lg font-semibold flex items-center gap-1.5 cursor-pointer carbon-press"
                            style={{
                              color: active ? "var(--on-primary)" : count > 0 ? "var(--text-main)" : "var(--text-muted)",
                            }}
                          >
                            {active &&
                              renderSlidingPill("prCategoryFilterPill", "absolute inset-0 rounded-lg", {
                                background: "var(--primary)",
                              })}
                            <CatIcon className="w-3 h-3 relative z-10 shrink-0" />
                            <span className="relative z-10 whitespace-nowrap">{label}</span>
                            {count > 0 && (
                              <span
                                className="relative z-10 mono text-[10px] px-1.5 py-0.2 rounded-full font-bold"
                                style={{
                                  background: active ? "rgba(0,0,0,0.24)" : "var(--surface-hi)",
                                  color: active ? "var(--on-primary)" : "var(--secondary)",
                                }}
                              >
                                {count}
                              </span>
                            )}
                          </button>
                        );
                      })}
                    </div>
                  )}
                </div>

                {/* SUB-TAB 1: PRs, BADGES & GEAR — 1:1 GARMIN CONNECT DATA PARITY + ADAPTIVE ZERO-VOID SPARSE LAYOUT */}
                {hubSubTab === "prs" && (() => {
                  const tierFloor = snapshot.userCurrentTierMinPoints ?? 0;
                  const tierNext = Math.max(tierFloor + 1, snapshot.userNextLevelPoints);
                  const tierPct = Math.min(
                    100,
                    Math.max(6, ((snapshot.userPoints - tierFloor) / (tierNext - tierFloor)) * 100)
                  );
                  const handlePrClick = (pr: TelemetrySnapshot["personalRecords"][number]) => {
                    if (pr.activityId) {
                      const matched = snapshot.activities.find((a) => a.id === pr.activityId);
                      if (matched) {
                        setActivityFilter("all");
                        setSelectedActivityId(matched.id);
                        setActiveTab("activities");
                        return;
                      }
                      showToast(
                        tr(
                          lang,
                          `${pr.title}（${pr.valueText}）达成于 ${pr.dateText}，早于近期缓存活动列表`,
                          `${localizeText(pr.title, lang)} (${localizeText(pr.valueText, lang)}) achieved on ${pr.dateText}`
                        )
                      );
                      return;
                    }
                    if (pr.category === "步数") {
                      openMetricCockpit("steps", "#4EDEA3", tr(lang, "步", "steps"));
                    }
                  };

                  // Official Garmin Connect PR Slots per Category (shows upcoming slots when unlocked count is sparse)
                  const officialSlotsByCat: Record<
                    string,
                    Array<{ typeId: number; titleZh: string; titleEn: string; hintZh: string; hintEn: string }>
                  > = {
                    跑步: [
                      { typeId: 1, titleZh: "最快 1 公里", titleEn: "Fastest 1 km", hintZh: "单次跑步 ≥1.0 km 自动计入", hintEn: "Run ≥1.0 km to record" },
                      { typeId: 2, titleZh: "最快 1 英里", titleEn: "Fastest 1 Mile", hintZh: "单次跑步 ≥1.61 km 自动计入", hintEn: "Run ≥1.61 km to record" },
                      { typeId: 3, titleZh: "最快 5K", titleEn: "Fastest 5K", hintZh: "单次跑步 ≥5.0 km 自动计入", hintEn: "Run ≥5.0 km to record" },
                      { typeId: 4, titleZh: "最快 10K", titleEn: "Fastest 10K", hintZh: "单次跑步 ≥10.0 km 自动计入", hintEn: "Run ≥10.0 km to record" },
                      { typeId: 5, titleZh: "最快半程马拉松", titleEn: "Fastest Half Marathon", hintZh: "单次跑步 ≥21.10 km 解锁", hintEn: "Complete ≥21.10 km run" },
                      { typeId: 6, titleZh: "最快全程马拉松", titleEn: "Fastest Marathon", hintZh: "单次跑步 ≥42.20 km 解锁", hintEn: "Complete ≥42.20 km run" },
                      { typeId: 7, titleZh: "单次最远跑步", titleEn: "Longest Run", hintZh: "历史单场最长跑步里程", hintEn: "All-time longest single run" },
                    ],
                    骑行: [
                      { typeId: 8, titleZh: "单次最远骑行", titleEn: "Longest Ride", hintZh: "历史单场最远骑行里程", hintEn: "All-time longest ride" },
                      { typeId: 9, titleZh: "最大单次爬升", titleEn: "Biggest Climb", hintZh: "单次骑行累计海拔爬升峰值", hintEn: "Highest single-ride elevation gain" },
                      { typeId: 10, titleZh: "最快 40 公里骑行", titleEn: "Fastest 40 km Ride", hintZh: "完成单次 ≥40.0 km 骑行后解锁", hintEn: "Complete a ≥40 km ride to unlock" },
                      { typeId: 11, titleZh: "最大 20 分钟功率", titleEn: "Max 20-Min Power", hintZh: "连接骑行功率计持续骑行 ≥20 分钟解锁", hintEn: "20-min ride with power meter" },
                    ],
                    泳池游泳: [
                      { typeId: 17, titleZh: "单次最远游泳", titleEn: "Longest Swim", hintZh: "单次泳池游泳累计总距离", hintEn: "Longest single pool session" },
                      { typeId: 18, titleZh: "最快 100 米游泳", titleEn: "Fastest 100 m Swim", hintZh: "泳池单段 ≥100 m 最快计时", hintEn: "Fastest 100 m pool split" },
                      { typeId: 19, titleZh: "最快 400 米游泳", titleEn: "Fastest 400 m Swim", hintZh: "连续完成 ≥400 m 泳池游泳解锁", hintEn: "Swim ≥400 m continuously" },
                      { typeId: 20, titleZh: "最快 750 米游泳", titleEn: "Fastest 750 m Swim", hintZh: "连续完成 ≥750 m 泳池游泳解锁", hintEn: "Swim ≥750 m continuously" },
                      { typeId: 21, titleZh: "最快 1000 米游泳", titleEn: "Fastest 1000 m Swim", hintZh: "连续完成 ≥1000 m 泳池游泳解锁", hintEn: "Swim ≥1000 m continuously" },
                      { typeId: 22, titleZh: "最快 1500 米游泳", titleEn: "Fastest 1500 m Swim", hintZh: "连续完成 ≥1500 m 标铁泳程解锁", hintEn: "Swim ≥1500 m continuously" },
                    ],
                    力量训练: [
                      { typeId: 23, titleZh: "卧推最大重量", titleEn: "Max Bench Press", hintZh: "在佳明 Connect 确认卧推负重纪录后点亮", hintEn: "Confirm Bench Press PR in Garmin Connect" },
                      { typeId: 24, titleZh: "深蹲最大重量", titleEn: "Max Squat", hintZh: "在佳明 Connect 确认深蹲负重纪录后点亮", hintEn: "Confirm Squat PR in Garmin Connect" },
                      { typeId: 25, titleZh: "硬拉最大重量", titleEn: "Max Deadlift", hintZh: "在佳明 Connect 确认硬拉负重纪录后点亮", hintEn: "Confirm Deadlift PR in Garmin Connect" },
                    ],
                  };

                  const unlockedTypeIds = new Set(
                    filteredPrs.map((p) => p.typeId).filter((id): id is number => typeof id === "number" && id > 0)
                  );
                  const unlockedTitles = new Set(filteredPrs.map((p) => p.title));
                  const pendingSlots =
                    prFilter !== "all" && prFilter !== "步数"
                      ? (officialSlotsByCat[prFilter] || []).filter(
                          (sl) => !unlockedTypeIds.has(sl.typeId) && !unlockedTitles.has(sl.titleZh)
                        )
                      : [];

                  // Match recent synced Garmin activities for the selected sparse sport category
                  const matchingCategoryActs =
                    prFilter === "all" || prFilter === "步数"
                      ? []
                      : snapshot.activities.filter((a) => {
                          if (prFilter === "跑步") return a.category === "run";
                          if (prFilter === "力量训练") return a.category === "strength";
                          if (prFilter === "骑行") return a.category === "cycling";
                          if (prFilter === "泳池游泳") return a.sportTypeKey.toLowerCase().includes("swim");
                          return false;
                        });

                  const weekDays = snapshot.steps.recentWeekDays;
                  const weekTotalSteps = weekDays.reduce((acc, d) => acc + d.steps, 0);
                  const weekMetCount = weekDays.filter((d) => d.steps >= d.goal).length;
                  const weekMaxSteps = Math.max(...weekDays.map((d) => Math.max(d.steps, d.goal)), 1);

                  const isGearEmpty = snapshot.gearItems.length === 0;
                  const isGearSingle = snapshot.gearItems.length === 1;

                  return (
                    <div className="flex-1 min-h-0 grid grid-cols-12 gap-4">
                      {/* Left 7 Cols: Official Garmin Personal Records + Adaptive Zero-Void Telemetry Supplements */}
                      <div
                        style={staggerStyle(0)}
                        className={`col-span-7 h-full min-h-0 carbon-card top-accent-red ${cardPad} flex flex-col justify-between gap-3 overflow-hidden ${enterCls}`}
                      >
                        <div className="flex items-center justify-between shrink-0">
                          <div className="flex items-center gap-2">
                            <Trophy className="w-4 h-4" style={{ color: "var(--tertiary)" }} />
                            <span className="font-semibold text-[14px]">
                              {tr(lang, "个人纪录", "Personal Records")}
                            </span>
                          </div>
                          <span
                            className="mono text-[11px] px-2.5 py-0.5 rounded-full font-semibold"
                            style={{ background: "var(--surface-hi)", color: "var(--secondary)" }}
                          >
                            {tr(lang, `${filteredPrs.length} 项`, `${filteredPrs.length}`)}
                          </span>
                        </div>

                        <div className="flex-1 min-h-0 overflow-y-auto pr-1 flex flex-col gap-3">
                          {prFilter === "步数" ? (
                            <>
                              {/* 1. Clean Garmin-Connect-style 5-row Step Personal Records List */}
                              <div
                                className="rounded-xl border divide-y overflow-hidden shrink-0"
                                style={{
                                  background: "var(--bg-subpanel)",
                                  borderColor: "var(--outline)",
                                }}
                              >
                                {filteredPrs.map((pr, idx) => {
                                  const isActiveStreak = pr.id.startsWith("pr-16") || pr.typeId === 16;
                                  return (
                                    <button
                                      key={pr.id}
                                      type="button"
                                      onClick={() => handlePrClick(pr)}
                                      style={{
                                        ...staggerStyle(idx + 1),
                                        borderColor: "var(--outline-soft)",
                                      }}
                                      className={`w-full px-4 py-2.5 flex items-center justify-between text-left cursor-pointer carbon-press hover:brightness-110 ${enterCls}`}
                                    >
                                      <div className="flex items-center gap-3 min-w-0">
                                        <span
                                          className="w-7 h-7 rounded-full flex items-center justify-center shrink-0"
                                          style={{
                                            background: isActiveStreak
                                              ? "rgba(78,222,163,0.16)"
                                              : "rgba(255,85,65,0.15)",
                                            color: isActiveStreak ? "var(--secondary)" : "var(--primary)",
                                          }}
                                        >
                                          <Footprints className="w-3.5 h-3.5" />
                                        </span>
                                        <div className="min-w-0">
                                          <div className="text-[12.5px] font-semibold truncate">
                                            {localizeText(pr.title, lang)}
                                          </div>
                                          <div className="mono text-[10px] mt-0.5" style={{ color: "var(--text-sub)" }}>
                                            {localizeText(pr.detailText, lang)} · {localizeText(pr.dateText, lang)}
                                          </div>
                                        </div>
                                      </div>
                                      <div className="flex items-center gap-2 shrink-0">
                                        <span
                                          className="mono text-[17px] font-bold"
                                          style={{
                                            color: isActiveStreak ? "var(--secondary)" : "var(--primary)",
                                          }}
                                        >
                                          {localizeText(pr.valueText, lang)}
                                        </span>
                                        <ArrowUpRight className="w-3.5 h-3.5 opacity-55" />
                                      </div>
                                    </button>
                                  );
                                })}
                              </div>

                              {/* 2. Zero-Void 7-Day Step Goal Achievement Strip */}
                              {weekDays.length > 0 && (
                                <div
                                  onClick={() => openMetricCockpit("steps", "#4EDEA3", tr(lang, "步", "steps"))}
                                  className="flex-1 min-h-[150px] rounded-xl border p-3.5 flex flex-col justify-between gap-2.5 cursor-pointer carbon-press"
                                  style={{ background: "var(--bg-subpanel)", borderColor: "var(--outline-soft)" }}
                                >
                                  <div className="flex items-center justify-between text-xs shrink-0">
                                    <span className="font-semibold text-[12px]">
                                      {tr(lang, "近 7 日步数达标柱状分布", "7-Day Step Goal Distribution")}
                                    </span>
                                    <span className="mono text-[11px]" style={{ color: "var(--secondary)" }}>
                                      {tr(
                                        lang,
                                        `达标 ${weekMetCount}/${weekDays.length} 天 · 累计 ${weekTotalSteps.toLocaleString()} 步 ↗`,
                                        `${weekMetCount}/${weekDays.length} Goal Days · ${weekTotalSteps.toLocaleString()} steps ↗`
                                      )}
                                    </span>
                                  </div>

                                  <div className="flex-1 min-h-[84px] flex items-end justify-around gap-3 pt-2">
                                    {weekDays.map((d) => {
                                      const hit = d.steps >= d.goal;
                                      const hPct = Math.max(12, Math.round((d.steps / weekMaxSteps) * 100));
                                      return (
                                        <div
                                          key={d.id}
                                          className="flex-1 h-full flex flex-col items-center justify-end gap-1"
                                        >
                                          <span
                                            className="mono text-[10px] font-semibold"
                                            style={{
                                              color: hit
                                                ? "var(--secondary)"
                                                : d.isToday
                                                ? "var(--primary)"
                                                : "var(--text-sub)",
                                            }}
                                          >
                                            {d.steps >= 1000 ? `${(d.steps / 1000).toFixed(1)}k` : d.steps}
                                          </span>
                                          <div className="w-full max-w-[30px] flex-1 flex items-end">
                                            <div
                                              className="w-full rounded-t-md bar-grow-y"
                                              style={{
                                                height: `${hPct}%`,
                                                background: hit
                                                  ? "linear-gradient(180deg, #4EDEA3 0%, rgba(78,222,163,0.28) 100%)"
                                                  : d.isToday
                                                  ? "linear-gradient(180deg, #FF7B6B 0%, rgba(255,85,65,0.34) 100%)"
                                                  : "linear-gradient(180deg, #565664 0%, rgba(86,86,100,0.25) 100%)",
                                                borderTop: hit
                                                  ? "1.5px solid #8BF3C8"
                                                  : d.isToday
                                                  ? "1.5px solid #FF9E90"
                                                  : "1px solid #6E6E7E",
                                              }}
                                            />
                                          </div>
                                          <span
                                            className="mono text-[10px] font-semibold"
                                            style={{
                                              color: d.isToday
                                                ? "var(--primary)"
                                                : hit
                                                ? "var(--secondary)"
                                                : "var(--text-muted)",
                                            }}
                                          >
                                            {d.isToday
                                              ? tr(lang, "今日", "Now")
                                              : localizeText(d.shortWeekday, lang)}
                                            {hit ? " ✓" : ""}
                                          </span>
                                        </div>
                                      );
                                    })}
                                  </div>
                                </div>
                              )}
                            </>
                          ) : (
                            <>
                              {/* 1. Unlocked PRs: Single-Item Full-Width Hero Spotlight OR Balanced 2-Col Grid */}
                              {filteredPrs.length === 0 ? (
                                <div
                                  className="rounded-xl border px-4 py-3.5 flex items-center justify-between gap-4 shrink-0"
                                  style={{ background: "var(--bg-subpanel)", borderColor: "var(--outline-soft)" }}
                                >
                                  <div className="flex items-center gap-3 min-w-0">
                                    <span
                                      className="w-9 h-9 rounded-xl flex items-center justify-center shrink-0"
                                      style={{ background: "rgba(255,185,95,0.14)", color: "var(--tertiary)" }}
                                    >
                                      <Trophy className="w-4 h-4" />
                                    </span>
                                    <div className="min-w-0">
                                      <div className="text-[12.5px] font-semibold">
                                        {tr(
                                          lang,
                                          `佳明云端暂未收录「${prFilter === "all" ? "全部" : prFilter}」官方个人纪录`,
                                          `No Official "${prFilter === "all" ? "All" : localizeText(prFilter, lang)}" Garmin PRs Yet`
                                        )}
                                      </div>
                                      <div className="text-[11px] mt-0.5 truncate" style={{ color: "var(--text-sub)" }}>
                                        {tr(
                                          lang,
                                          `完成对应项目并在 Garmin Connect (${regionDomain}) 确认纪录后自动同步点亮`,
                                          `Complete & confirm records in Garmin Connect (${regionDomain}) to unlock`
                                        )}
                                      </div>
                                    </div>
                                  </div>
                                  <span
                                    className="mono text-[10.5px] px-2.5 py-1 rounded-lg border shrink-0"
                                    style={{
                                      background: "var(--surface-hi)",
                                      borderColor: "var(--outline-soft)",
                                      color: "var(--text-sub)",
                                    }}
                                  >
                                    0 / {(officialSlotsByCat[prFilter] || []).length || "--"}
                                  </span>
                                </div>
                              ) : filteredPrs.length === 1 ? (
                                /* SINGLE-ITEM HERO SPOTLIGHT CARD: Full Width, Compact Height, Zero Vertical Over-Stretch! */
                                (() => {
                                  const pr = filteredPrs[0];
                                  const clickable = Boolean(pr.activityId) || pr.category === "步数";
                                  return (
                                    <div
                                      onClick={() => clickable && handlePrClick(pr)}
                                      className={`p-4 rounded-2xl border carbon-weave flex items-center justify-between gap-4 shrink-0 ${
                                        clickable ? "cursor-pointer carbon-press hover:brightness-105" : ""
                                      } ${enterCls}`}
                                      style={{
                                        background: "var(--bg-subpanel)",
                                        borderColor: "var(--outline)",
                                      }}
                                    >
                                      <div className="flex items-center gap-3.5 min-w-0">
                                        <span
                                          className="w-11 h-11 rounded-2xl flex items-center justify-center shrink-0"
                                          style={{ background: "rgba(78,222,163,0.14)", color: "var(--secondary)" }}
                                        >
                                          <Trophy className="w-5 h-5" />
                                        </span>
                                        <div className="min-w-0">
                                          <div className="flex items-center gap-2">
                                            <span
                                              className="px-2 py-0.5 rounded-md font-semibold text-[10px]"
                                              style={{ background: "var(--surface-hi)", color: "var(--tertiary)" }}
                                            >
                                              {localizeText(pr.category, lang)}
                                            </span>
                                            <span className="font-semibold text-[13px] truncate">
                                              {localizeText(pr.title, lang)}
                                            </span>
                                          </div>
                                          <div
                                            className="mono text-[26px] font-bold mt-1 leading-none"
                                            style={{ color: "var(--secondary)" }}
                                          >
                                            {localizeText(pr.valueText, lang)}
                                          </div>
                                          <div className="mono text-[11px] mt-1.5" style={{ color: "var(--text-sub)" }}>
                                            {localizeText(pr.detailText, lang)}
                                          </div>
                                        </div>
                                      </div>

                                      <div className="flex flex-col items-end justify-between gap-2 shrink-0">
                                        <span
                                          className="mono text-[11px] px-2.5 py-1 rounded-lg border"
                                          style={{
                                            background: "var(--surface-hi)",
                                            borderColor: "var(--outline-soft)",
                                            color: "var(--text-sub)",
                                          }}
                                        >
                                          {localizeText(pr.dateText, lang)}
                                        </span>
                                        {clickable && (
                                          <span
                                            className="text-[11px] font-semibold flex items-center gap-1"
                                            style={{ color: "var(--primary)" }}
                                          >
                                            {tr(lang, "查看纪录详情", "Inspect")}
                                            <ArrowUpRight className="w-3.5 h-3.5" />
                                          </span>
                                        )}
                                      </div>
                                    </div>
                                  );
                                })()
                              ) : (
                                /* 2+ Items: Balanced 2-Col Bento Grid (3 items promotes #1 to col-span-2 so no orphan half-row!) */
                                <div className="grid grid-cols-2 gap-2.5 content-start shrink-0">
                                  {filteredPrs.map((pr, idx) => {
                                    const clickable = Boolean(pr.activityId) || pr.category === "步数";
                                    const spanTwo = filteredPrs.length === 3 && idx === 0;
                                    const catAccent =
                                      pr.category === "跑步"
                                        ? "var(--primary)"
                                        : pr.category === "步数"
                                        ? "var(--secondary)"
                                        : "var(--tertiary)";
                                    return (
                                      <div
                                        key={pr.id}
                                        onClick={() => clickable && handlePrClick(pr)}
                                        className={`${
                                          spanTwo ? "col-span-2 flex-row items-center" : "flex-col"
                                        } p-3.5 rounded-xl border carbon-weave flex justify-between gap-2 relative overflow-hidden ${
                                          clickable ? "cursor-pointer carbon-press hover:brightness-105" : ""
                                        } ${enterCls}`}
                                        style={{
                                          ...staggerStyle(idx + 1),
                                          background: "var(--bg-subpanel)",
                                          borderColor: "var(--outline)",
                                        }}
                                      >
                                        {spanTwo ? (
                                          <>
                                            <div>
                                              <div className="flex items-center gap-2">
                                                <span
                                                  className="px-2 py-0.5 rounded-md font-semibold text-[10px]"
                                                  style={{ background: "var(--surface-hi)", color: catAccent }}
                                                >
                                                  {localizeText(pr.category, lang)}
                                                </span>
                                                <span className="font-semibold text-[12.5px]">
                                                  {localizeText(pr.title, lang)}
                                                </span>
                                              </div>
                                              <div
                                                className="mono text-[22px] font-bold mt-1 leading-tight"
                                                style={{ color: "var(--secondary)" }}
                                              >
                                                {localizeText(pr.valueText, lang)}
                                              </div>
                                            </div>
                                            <div className="text-right mono">
                                              <div className="text-[11px]" style={{ color: "var(--text-sub)" }}>
                                                {localizeText(pr.dateText, lang)} {clickable ? "↗" : ""}
                                              </div>
                                              <div className="text-[11px] mt-1" style={{ color: "var(--text-sub)" }}>
                                                {localizeText(pr.detailText, lang)}
                                              </div>
                                            </div>
                                          </>
                                        ) : (
                                          <>
                                            <div
                                              className="flex items-center justify-between text-[10.5px]"
                                              style={{ color: "var(--text-sub)" }}
                                            >
                                              <span
                                                className="px-2 py-0.5 rounded-md font-semibold text-[10px]"
                                                style={{ background: "var(--surface-hi)", color: catAccent }}
                                              >
                                                {localizeText(pr.category, lang)}
                                              </span>
                                              <span className="mono flex items-center gap-1">
                                                {localizeText(pr.dateText, lang)}
                                                {clickable && <ArrowUpRight className="w-3 h-3 opacity-65" />}
                                              </span>
                                            </div>
                                            <div>
                                              <div
                                                className="font-semibold text-[12px] truncate"
                                                style={{ color: "var(--text-main)" }}
                                              >
                                                {localizeText(pr.title, lang)}
                                              </div>
                                              <div
                                                className="mono text-[20px] font-bold mt-0.5 leading-tight truncate"
                                                style={{ color: "var(--secondary)" }}
                                              >
                                                {localizeText(pr.valueText, lang)}
                                              </div>
                                            </div>
                                            <div className="mono text-[10.5px] truncate" style={{ color: "var(--text-sub)" }}>
                                              {localizeText(pr.detailText, lang)}
                                            </div>
                                          </>
                                        )}
                                      </div>
                                    );
                                  })}
                                </div>
                              )}

                              {/* 2. Sparse Category Supplement A: Live Synced Workout Digest for Selected Sport */}
                              {prFilter !== "all" && filteredPrs.length <= 5 && matchingCategoryActs.length > 0 && (() => {
                                const latestAct = matchingCategoryActs[0];
                                const isStrengthCat = prFilter === "力量训练";
                                const maxVol = Math.max(...matchingCategoryActs.map((a) => a.totalVolumeKg), 0);
                                const maxSets = Math.max(...matchingCategoryActs.map((a) => a.totalSets), 0);
                                const maxDist = Math.max(...matchingCategoryActs.map((a) => a.distanceKm), 0);
                                const totalDurMin = Math.round(
                                  matchingCategoryActs.reduce((acc, a) => acc + a.durationSeconds, 0) / 60
                                );

                                return (
                                  <div
                                    className="rounded-xl border p-3.5 flex flex-col gap-2.5 shrink-0"
                                    style={{ background: "var(--bg-subpanel)", borderColor: "var(--outline-soft)" }}
                                  >
                                    <div className="flex items-center justify-between text-xs">
                                      <span className="font-semibold text-[12px]">
                                        {tr(
                                          lang,
                                          `近期${prFilter}实况摘要（近 30 场佳明活动统计）`,
                                          `Recent ${localizeText(prFilter, lang)} Telemetry Digest`
                                        )}
                                      </span>
                                      <button
                                        type="button"
                                        onClick={() => {
                                          setActivityFilter(
                                            isStrengthCat ? "strength" : prFilter === "跑步" ? "run" : "all"
                                          );
                                          setSelectedActivityId(latestAct.id);
                                          setActiveTab("activities");
                                        }}
                                        className="mono text-[11px] font-semibold flex items-center gap-1 cursor-pointer carbon-press"
                                        style={{ color: "var(--primary)" }}
                                      >
                                        {tr(lang, `直达最近一场 (${latestAct.isoDate})`, `Open Latest (${latestAct.isoDate})`)}
                                        <ArrowUpRight className="w-3 h-3" />
                                      </button>
                                    </div>

                                    <div className="grid grid-cols-3 gap-2.5">
                                      <div
                                        className="px-3 py-2 rounded-xl border"
                                        style={{ background: "var(--surface-hi)", borderColor: "var(--outline-soft)" }}
                                      >
                                        <div className="text-[10.5px]" style={{ color: "var(--text-sub)" }}>
                                          {tr(lang, "近期场次 / 累计时长", "Sessions / Duration")}
                                        </div>
                                        <div className="mono text-[15px] font-bold mt-0.5">
                                          {matchingCategoryActs.length} {tr(lang, "场", "x")} · {totalDurMin}m
                                        </div>
                                      </div>

                                      <div
                                        className="px-3 py-2 rounded-xl border"
                                        style={{ background: "var(--surface-hi)", borderColor: "var(--outline-soft)" }}
                                      >
                                        <div className="text-[10.5px]" style={{ color: "var(--text-sub)" }}>
                                          {isStrengthCat
                                            ? tr(lang, "单场最高抗阻容量", "Peak Session Volume")
                                            : tr(lang, "近期单次最远里程", "Longest Recent Distance")}
                                        </div>
                                        <div
                                          className="mono text-[15px] font-bold mt-0.5"
                                          style={{ color: "var(--secondary)" }}
                                        >
                                          {isStrengthCat
                                            ? `${Math.round(maxVol).toLocaleString()} kg`
                                            : `${maxDist.toFixed(2)} km`}
                                        </div>
                                      </div>

                                      <div
                                        className="px-3 py-2 rounded-xl border"
                                        style={{ background: "var(--surface-hi)", borderColor: "var(--outline-soft)" }}
                                      >
                                        <div className="text-[10.5px]" style={{ color: "var(--text-sub)" }}>
                                          {isStrengthCat
                                            ? tr(lang, "单场最高识别组数", "Peak Recognized Sets")
                                            : tr(lang, "最近一场平均心率", "Latest Avg HR")}
                                        </div>
                                        <div
                                          className="mono text-[15px] font-bold mt-0.5"
                                          style={{ color: "var(--tertiary)" }}
                                        >
                                          {isStrengthCat
                                            ? `${maxSets} ${tr(lang, "组", "sets")}`
                                            : `${latestAct.avgHr} bpm`}
                                        </div>
                                      </div>
                                    </div>

                                    {filteredPrs.length <= 2 && (
                                      <div className="space-y-1.5 pt-0.5">
                                        {matchingCategoryActs.slice(0, 3).map((act) => (
                                          <button
                                            key={act.id}
                                            type="button"
                                            onClick={() => {
                                              setActivityFilter(
                                                isStrengthCat ? "strength" : prFilter === "跑步" ? "run" : "all"
                                              );
                                              setSelectedActivityId(act.id);
                                              setActiveTab("activities");
                                            }}
                                            className="w-full px-3 py-2 rounded-xl border flex items-center justify-between text-left text-xs cursor-pointer carbon-press hover:brightness-105"
                                            style={{
                                              background: "var(--surface)",
                                              borderColor: "var(--outline-soft)",
                                            }}
                                          >
                                            <div className="flex items-center gap-2.5 min-w-0">
                                              <span className="mono text-[11px]" style={{ color: "var(--text-sub)" }}>
                                                {act.isoDate}
                                              </span>
                                              <span className="font-semibold truncate">
                                                {localizeText(act.title, lang)}
                                              </span>
                                              <span className="text-[11px] truncate" style={{ color: "var(--text-muted)" }}>
                                                {localizeText(act.subtitle, lang)}
                                              </span>
                                            </div>
                                            <span className="mono text-[11.5px] font-semibold shrink-0 flex items-center gap-1" style={{ color: "var(--secondary)" }}>
                                              {isStrengthCat
                                                ? `${act.totalReps} ${tr(lang, "次", "reps")} · ${act.durationText}`
                                                : `${act.distanceKm.toFixed(2)} km · ${act.durationText}`}
                                              <ArrowUpRight className="w-3 h-3 opacity-70" />
                                            </span>
                                          </button>
                                        ))}
                                      </div>
                                    )}
                                  </div>
                                );
                              })()}

                              {/* 3. Sparse Category Supplement B: Official Garmin Upcoming Milestone Slots */}
                              {prFilter !== "all" && filteredPrs.length <= 5 && pendingSlots.length > 0 && (
                                <div
                                  className="rounded-xl border p-3.5 flex flex-col gap-2.5 shrink-0"
                                  style={{ background: "var(--bg-subpanel)", borderColor: "var(--outline-soft)" }}
                                >
                                  <div className="flex items-center justify-between text-xs">
                                    <span className="font-semibold text-[12px]" style={{ color: "var(--text-sub)" }}>
                                      {tr(
                                        lang,
                                        `佳明官方「${prFilter}」待解锁里程碑槽位`,
                                        `Official Garmin "${localizeText(prFilter, lang)}" Milestone Slots`
                                      )}
                                    </span>
                                    <span className="mono text-[10.5px]" style={{ color: "var(--text-muted)" }}>
                                      {tr(lang, `待点亮 ${pendingSlots.length} 项`, `${pendingSlots.length} Pending`)}
                                    </span>
                                  </div>

                                  <div className="grid grid-cols-2 gap-2">
                                    {pendingSlots.map((sl, sIdx) => {
                                      const spanFull =
                                        pendingSlots.length % 2 === 1 && sIdx === pendingSlots.length - 1;
                                      return (
                                        <div
                                          key={sl.typeId}
                                          className={`${
                                            spanFull ? "col-span-2" : ""
                                          } px-3 py-2.5 rounded-xl border border-dashed flex items-center justify-between gap-2`}
                                          style={{
                                            background: "rgba(255,255,255,0.015)",
                                            borderColor: "var(--outline)",
                                          }}
                                        >
                                          <div className="min-w-0">
                                            <div className="text-[12px] font-semibold truncate">
                                              {tr(lang, sl.titleZh, sl.titleEn)}
                                            </div>
                                            <div className="text-[10.5px] truncate mt-0.5" style={{ color: "var(--text-muted)" }}>
                                              {tr(lang, sl.hintZh, sl.hintEn)}
                                            </div>
                                          </div>
                                          <span
                                            className="mono text-[10px] px-2 py-0.5 rounded-md shrink-0"
                                            style={{ background: "var(--surface-hi)", color: "var(--text-muted)" }}
                                          >
                                            {tr(lang, "待解锁", "Locked")}
                                          </span>
                                        </div>
                                      );
                                    })}
                                  </div>
                                </div>
                              )}

                              {/* 4. Historical Sparse Sport Supplement: Cross-Sport PR Breakdown & Readiness Cross-Training Card */}
                              {prFilter !== "all" &&
                                filteredPrs.length <= 3 &&
                                matchingCategoryActs.length === 0 && (
                                  <div
                                    className="flex-1 min-h-[132px] rounded-xl border p-3.5 flex flex-col justify-between gap-2.5"
                                    style={{ background: "var(--bg-subpanel)", borderColor: "var(--outline-soft)" }}
                                  >
                                    <div className="flex items-center justify-between text-xs">
                                      <span className="font-semibold text-[12px]">
                                        {tr(
                                          lang,
                                          "全运动类别佳明纪录分布与交叉训练建议",
                                          "All-Sport Garmin PR Distribution & Cross-Training"
                                        )}
                                      </span>
                                      <span className="mono text-[11px]" style={{ color: "var(--secondary)" }}>
                                        {tr(
                                          lang,
                                          `今日准备度 ${snapshot.readiness.score} 分`,
                                          `Readiness ${snapshot.readiness.score}/100`
                                        )}
                                      </span>
                                    </div>

                                    <div className="grid grid-cols-5 gap-2">
                                      {(["步数", "跑步", "骑行", "泳池游泳", "力量训练"] as const).map((cat) => {
                                        const cCount = snapshot.personalRecords.filter((p) => p.category === cat).length;
                                        const totalSlots = cat === "步数" ? 5 : (officialSlotsByCat[cat] || []).length;
                                        const pct = Math.min(100, Math.round((cCount / Math.max(1, totalSlots)) * 100));
                                        const isCur = prFilter === cat;
                                        return (
                                          <button
                                            key={cat}
                                            type="button"
                                            onClick={() => setPrFilter(cat)}
                                            className="p-2.5 rounded-xl border text-left flex flex-col justify-between gap-1.5 cursor-pointer carbon-press"
                                            style={{
                                              background: isCur ? "rgba(255,85,65,0.1)" : "var(--surface-hi)",
                                              borderColor: isCur ? "var(--primary)" : "var(--outline-soft)",
                                            }}
                                          >
                                            <div className="text-[11px] font-semibold truncate">
                                              {localizeText(cat, lang)}
                                            </div>
                                            <div className="mono text-[13px] font-bold" style={{ color: cCount > 0 ? "var(--secondary)" : "var(--text-muted)" }}>
                                              {cCount} / {totalSlots}
                                            </div>
                                            <div
                                              className="h-1.5 rounded-full overflow-hidden"
                                              style={{ background: "var(--surface-highest)" }}
                                            >
                                              <div
                                                className="h-full bar-grow-x"
                                                style={{
                                                  width: `${Math.max(cCount > 0 ? 18 : 0, pct)}%`,
                                                  background: isCur ? "var(--primary)" : "var(--secondary)",
                                                }}
                                              />
                                            </div>
                                          </button>
                                        );
                                      })}
                                    </div>

                                    <div className="text-[11px] leading-relaxed" style={{ color: "var(--text-sub)" }}>
                                      {tr(
                                        lang,
                                        `近期 30 场活动暂无「${prFilter}」记录；结合当前身体电量 ${snapshot.bodyBattery.currentScore}/100 与夜间 HRV ${snapshot.hrv.lastNightAvgMs} ms，本周适合穿插 30–45 分钟低冲击交叉有氧训练以提升心肺恢复效率。`,
                                        `No "${localizeText(prFilter, lang)}" sessions in your last 30 workouts. With Body Battery ${snapshot.bodyBattery.currentScore}/100 and HRV ${snapshot.hrv.lastNightAvgMs} ms, a 30–45 min low-impact cross-training session fits well.`
                                      )}
                                    </div>
                                  </div>
                                )}
                            </>
                          )}
                        </div>

                        {/* Context-Aware Footer Strip: Step Goal Adjuster on All/Steps; Sport Workbench Shortcut on Specific Sports */}
                        {prFilter === "all" || prFilter === "步数" ? (
                          <div
                            className="pt-2.5 border-t flex items-center justify-between gap-3 shrink-0"
                            style={{ borderColor: "var(--outline-soft)" }}
                          >
                            <div className="flex items-center gap-2 min-w-0">
                              <Footprints className="w-3.5 h-3.5 shrink-0" style={{ color: "var(--primary)" }} />
                              <span className="text-[12px] font-semibold truncate">
                                {tr(lang, "每日步数目标设定", "Daily Step Goal")}
                              </span>
                              <span className="mono text-[13px] font-bold" style={{ color: "var(--primary)" }}>
                                {snapshot.steps.dailyGoal.toLocaleString()} {tr(lang, "步/天", "/ day")}
                              </span>
                            </div>
                            <div className="flex items-center gap-1.5 shrink-0">
                              {([-1000, -500, 500, 1000] as const).map((delta) => (
                                <button
                                  key={delta}
                                  type="button"
                                  onClick={async () => {
                                    const nextGoal = Math.max(1000, snapshot.steps.dailyGoal + delta);
                                    setSnapshot(await updateStepGoal(nextGoal));
                                    showToast(
                                      tr(
                                        lang,
                                        `每日步数目标已调整为 ${nextGoal.toLocaleString()} 步`,
                                        `Daily step goal updated to ${nextGoal.toLocaleString()}`
                                      )
                                    );
                                  }}
                                  className="px-2.5 py-1 rounded-lg mono text-[11px] font-semibold border cursor-pointer carbon-press"
                                  style={{
                                    background: "var(--surface-hi)",
                                    borderColor: "var(--outline-soft)",
                                    color: "var(--text-main)",
                                  }}
                                >
                                  {delta > 0 ? `+${delta}` : delta}
                                </button>
                              ))}
                            </div>
                          </div>
                        ) : (
                          <div
                            className="pt-2.5 border-t flex items-center justify-end gap-3 shrink-0 text-xs"
                            style={{ borderColor: "var(--outline-soft)" }}
                          >
                            <button
                              type="button"
                              onClick={() => setPrFilter("all")}
                              className="px-2.5 py-1 rounded-lg font-semibold border cursor-pointer carbon-press"
                              style={{
                                background: "var(--surface-hi)",
                                borderColor: "var(--outline-soft)",
                                color: "var(--text-main)",
                              }}
                            >
                              {tr(lang, `全部 ${snapshot.personalRecords.length} 项纪录`, `All ${snapshot.personalRecords.length} PRs`)}
                            </button>
                          </div>
                        )}
                      </div>

                      {/* Right 5 Cols: Adaptive Split — Collapses Empty/Single Gear So Badges Wall Gets Zero-Void Space! */}
                      <div
                        className={`col-span-5 h-full min-h-0 ${
                          isGearEmpty || isGearSingle
                            ? "flex flex-col gap-3.5"
                            : "grid grid-rows-[1.18fr_0.82fr] gap-3.5"
                        }`}
                      >
                        {/* Level Progress & Earned Garmin Badges */}
                        <div
                          style={staggerStyle(2)}
                          className={`${
                            isGearEmpty || isGearSingle ? "flex-1" : "h-full"
                          } min-h-0 carbon-card top-accent-green ${cardPad} flex flex-col gap-3 overflow-hidden ${enterCls}`}
                        >
                          <div className="shrink-0 space-y-2">
                            <div className="flex items-center justify-between gap-2">
                              <span className="font-semibold text-[13.5px] flex items-center gap-2">
                                <Award className="w-4 h-4" style={{ color: "var(--tertiary)" }} />
                                {tr(
                                  lang,
                                  `佳明等级 Lv.${snapshot.userLevel} 与已解锁徽章`,
                                  `Garmin Lv.${snapshot.userLevel} & Badges`
                                )}
                              </span>
                              <span className="mono text-[11.5px] font-bold shrink-0" style={{ color: "var(--secondary)" }}>
                                {snapshot.userPoints} / {snapshot.userNextLevelPoints} pts
                              </span>
                            </div>
                            <div>
                              <div
                                className="h-2 rounded-full overflow-hidden"
                                style={{ background: "var(--surface-highest)" }}
                              >
                                <div
                                  className="h-full bar-grow-x"
                                  style={{
                                    width: `${tierPct}%`,
                                    background: "linear-gradient(90deg, var(--primary), var(--tertiary), var(--secondary))",
                                  }}
                                />
                              </div>
                              <div className="flex justify-between text-[10.5px] mt-1" style={{ color: "var(--text-sub)" }}>
                                <span className="mono">
                                  Lv.{snapshot.userLevel} ({tierFloor} pts) ·{" "}
                                  {tr(lang, `共 ${snapshot.earnedBadges.length} 枚`, `${snapshot.earnedBadges.length} badges`)}
                                </span>
                                <span>
                                  {tr(
                                    lang,
                                    `距 Lv.${Math.min(10, snapshot.userLevel + 1)} 还差 ${Math.max(
                                      0,
                                      snapshot.userNextLevelPoints - snapshot.userPoints
                                    )} 分`,
                                    `${Math.max(0, snapshot.userNextLevelPoints - snapshot.userPoints)} pts to Lv.${Math.min(
                                      10,
                                      snapshot.userLevel + 1
                                    )}`
                                  )}
                                </span>
                              </div>
                            </div>
                          </div>

                          <div className="flex-1 min-h-0 overflow-y-auto pr-1">
                            {snapshot.earnedBadges.length === 0 ? (
                              <div
                                className="rounded-xl border px-4 py-3 flex items-center gap-3"
                                style={{ background: "var(--bg-subpanel)", borderColor: "var(--outline-soft)" }}
                              >
                                <Award className="w-4 h-4 shrink-0 opacity-60" style={{ color: "var(--tertiary)" }} />
                                <div>
                                  <div className="text-xs font-semibold">
                                    {tr(lang, "暂未查询到已解锁佳明徽章", "No Earned Garmin Badges Yet")}
                                  </div>
                                  <div className="text-[11px]" style={{ color: "var(--text-sub)" }}>
                                    {tr(lang, "完成活动挑战后将在同步时自动点亮", "Complete Garmin challenges to unlock badges")}
                                  </div>
                                </div>
                              </div>
                            ) : (
                              <div className="grid grid-cols-2 gap-2 content-start">
                                {snapshot.earnedBadges.map((b) => (
                                  <div
                                    key={b.id}
                                    className={`${
                                      snapshot.earnedBadges.length === 1 ? "col-span-2" : ""
                                    } p-2.5 rounded-xl border flex flex-col justify-between gap-1.5`}
                                    style={{ background: "var(--bg-subpanel)", borderColor: "var(--outline)" }}
                                  >
                                    <div className="flex items-start justify-between gap-1.5">
                                      <div className="text-[11.5px] font-semibold leading-snug line-clamp-2">
                                        {localizeText(b.title, lang)}
                                      </div>
                                      {(b.earnedCount ?? 1) > 1 && (
                                        <span
                                          className="mono text-[10px] px-1.5 py-0.5 rounded font-bold shrink-0"
                                          style={{ background: "rgba(255,185,95,0.16)", color: "var(--tertiary)" }}
                                        >
                                          ×{b.earnedCount}
                                        </span>
                                      )}
                                    </div>
                                    <div className="mono text-[10.5px] font-bold" style={{ color: "var(--tertiary)" }}>
                                      +{b.points} pts ·{" "}
                                      <span className="font-normal opacity-80">{localizeText(b.dateText, lang)}</span>
                                    </div>
                                  </div>
                                ))}
                              </div>
                            )}
                          </div>
                        </div>

                        {/* Shoe & Gear Mileage Vault — Compact Auto-Height Strip When Empty/Single, Zero Dead Box! */}
                        {isGearEmpty ? (
                          <div
                            style={staggerStyle(3)}
                            className={`shrink-0 carbon-card px-4 py-3 flex items-center justify-between gap-3 ${enterCls}`}
                          >
                            <div className="flex items-center gap-3 min-w-0">
                              <span
                                className="w-8 h-8 rounded-xl flex items-center justify-center shrink-0"
                                style={{ background: "var(--surface-hi)", color: "var(--secondary)" }}
                              >
                                <Footprints className="w-4 h-4" />
                              </span>
                              <div className="min-w-0">
                                <div className="text-[12.5px] font-semibold truncate">
                                  {tr(lang, "跑鞋与装备寿命追踪 · 暂未绑定装备", "Shoe & Gear Vault · No Gear Linked")}
                                </div>
                                <div className="text-[11px] truncate mt-0.5" style={{ color: "var(--text-sub)" }}>
                                  {tr(
                                    lang,
                                    "在 Garmin Connect「更多 → 装备」添加跑鞋后同步即可追踪里程",
                                    "Add shoes in Garmin Connect → Gear and sync to track mileage"
                                  )}
                                </div>
                              </div>
                            </div>
                            <span
                              className="mono text-[10.5px] px-2.5 py-1 rounded-lg border shrink-0"
                              style={{
                                background: "var(--bg-subpanel)",
                                borderColor: "var(--outline-soft)",
                                color: "var(--text-sub)",
                              }}
                            >
                              0 km
                            </span>
                          </div>
                        ) : (
                          <div
                            style={staggerStyle(3)}
                            className={`${
                              isGearSingle ? "shrink-0" : "h-full min-h-0"
                            } carbon-card ${cardPad} flex flex-col gap-2.5 overflow-hidden ${enterCls}`}
                          >
                            <div className="flex items-center justify-between shrink-0">
                              <span className="font-semibold text-[13.5px]">
                                {tr(lang, "跑鞋与装备寿命追踪", "Shoe & Gear Mileage Vault")}
                              </span>
                              <span className="mono text-[11px]" style={{ color: "var(--secondary)" }}>
                                {snapshot.gearItems.reduce((acc, g) => acc + g.totalDistanceKm, 0).toFixed(0)} km{" "}
                                {tr(lang, "总服役", "Total")}
                              </span>
                            </div>

                            <div className={isGearSingle ? "" : "flex-1 min-h-0 overflow-y-auto pr-1"}>
                              <div className="flex flex-col gap-2.5 content-start">
                                {snapshot.gearItems.map((g) => {
                                  const pct = Math.min(100, (g.totalDistanceKm / Math.max(1, g.maxDistanceKm)) * 100);
                                  const remKm = Math.max(0, g.maxDistanceKm - g.totalDistanceKm);
                                  return (
                                    <div
                                      key={g.id}
                                      className="p-3.5 rounded-xl border flex flex-col justify-between gap-2"
                                      style={{
                                        background: "var(--bg-subpanel)",
                                        borderColor: "var(--outline)",
                                        opacity: g.isRetired ? 0.6 : 1,
                                      }}
                                    >
                                      <div className="flex justify-between items-center text-xs gap-2">
                                        <span className="font-semibold text-[13px] truncate">{g.displayName}</span>
                                        <span className="mono font-bold shrink-0" style={{ color: "var(--secondary)" }}>
                                          {g.totalDistanceKm.toFixed(1)} / {g.maxDistanceKm.toFixed(0)} km
                                        </span>
                                      </div>
                                      <div
                                        className="h-2 rounded-full overflow-hidden"
                                        style={{ background: "var(--surface-highest)" }}
                                      >
                                        <div
                                          className="h-full bar-grow-x"
                                          style={{
                                            width: `${pct}%`,
                                            background: pct > 80 ? "var(--primary)" : "var(--secondary)",
                                          }}
                                        />
                                      </div>
                                      <div className="flex justify-between text-[10.5px]" style={{ color: "var(--text-sub)" }}>
                                        <span>
                                          {g.totalActivities} {tr(lang, "次训练 · 启用 ", "runs · Since ")}
                                          {g.firstUseDateText}
                                        </span>
                                        <span className="mono">
                                          {g.isRetired
                                            ? tr(lang, "已退役", "Retired")
                                            : tr(lang, `剩余 ${remKm.toFixed(0)} km`, `${remKm.toFixed(0)} km left`)}
                                        </span>
                                      </div>
                                    </div>
                                  );
                                })}
                              </div>
                            </div>
                          </div>
                        )}
                      </div>
                    </div>
                  );
                })()}

                {/* SUB-TAB 2: STRUCTURED WORKOUTS — ADAPTIVE 1 / 2 / 3 / 4+ CARDS WITH ZERO EMPTY VOID & INTERNAL SCROLL */}
                {hubSubTab === "workouts" &&
                  (snapshot.structuredWorkouts.length === 0 ? (
                    <div
                      className={`flex-1 h-full min-h-0 carbon-card ${cardPad} flex flex-col items-center justify-center text-center gap-2.5 ${enterCls}`}
                    >
                      <Dumbbell className="w-7 h-7 opacity-45" style={{ color: "var(--primary)" }} />
                      <div className="text-[14px] font-semibold">
                        {tr(
                          lang,
                          "Garmin Connect 云端暂未保存自定义结构化课表",
                          "No Custom Structured Workouts in Garmin Connect"
                        )}
                      </div>
                      <div className="text-[12px] max-w-md leading-relaxed" style={{ color: "var(--text-sub)" }}>
                        {tr(
                          lang,
                          `在 Garmin Connect 创建跑步间歇或力量课表并同步至 ${regionDomain} 后，将在此自动解析阶段强度与今日准备度推荐。`,
                          `Create interval or strength workouts in Garmin Connect (${regionDomain}) and sync to inspect step profiles here.`
                        )}
                      </div>
                    </div>
                  ) : (
                    <div className="flex-1 h-full min-h-0 overflow-y-auto pr-1">
                      <div
                        className={`grid gap-4 ${
                          snapshot.structuredWorkouts.length === 1
                            ? "grid-cols-1 h-full"
                            : snapshot.structuredWorkouts.length === 2
                            ? "grid-cols-2 h-full"
                            : snapshot.structuredWorkouts.length === 3
                            ? "grid-cols-3 h-full"
                            : "grid-cols-3 content-start auto-rows-[minmax(288px,auto)]"
                        }`}
                      >
                        {snapshot.structuredWorkouts.map((wk, idx) => (
                          <div
                            key={wk.id}
                            style={staggerStyle(idx)}
                            className={`min-h-0 carbon-card ${cardPad} flex flex-col justify-between gap-3 overflow-hidden ${
                              wk.recommendedForReadiness ? "top-accent-green" : ""
                            } ${enterCls}`}
                          >
                            <div className="flex-1 flex flex-col min-h-0">
                              <div className="flex items-center justify-between gap-2 mb-2 shrink-0">
                                <span
                                  className="text-[11px] mono px-2 py-0.5 rounded-md"
                                  style={{ background: "var(--surface-hi)", color: "var(--text-sub)" }}
                                >
                                  {localizeText(wk.sport, lang)} · {localizeText(wk.durationText, lang)}
                                </span>
                                {wk.recommendedForReadiness && (
                                  <span
                                    className="text-[10.5px] font-semibold px-2 py-0.5 rounded-full"
                                    style={{ background: "rgba(78,222,163,0.16)", color: "var(--secondary)" }}
                                  >
                                    ★ {tr(lang, "今日准备度推荐", "Readiness Pick")}
                                  </span>
                                )}
                              </div>
                              <h3 className="font-semibold text-[14.5px] shrink-0">{localizeText(wk.title, lang)}</h3>
                              <p className="text-[11.5px] mt-1 leading-relaxed shrink-0" style={{ color: "var(--text-sub)" }}>
                                {wk.summary}
                              </p>

                              {(wk.stepsSynced === false || wk.steps.length === 0) ? (
                                <div
                                  className="my-3 flex-1 rounded-xl border border-dashed p-3.5 flex flex-col items-center justify-center text-center gap-1"
                                  style={{ background: "var(--bg-subpanel)", borderColor: "var(--outline)" }}
                                >
                                  <span className="text-[12px] font-medium" style={{ color: "var(--text-sub)" }}>
                                    {tr(lang, "详细步骤未同步", "Workout steps not synced")}
                                  </span>
                                  <span className="text-[10.5px] leading-relaxed" style={{ color: "var(--text-muted)" }}>
                                    {tr(
                                      lang,
                                      "佳明云端当前仅返回课表时长与概要，未编造热身或冷身分段。",
                                      "Garmin cloud only returned duration & summary; no synthetic steps generated."
                                    )}
                                  </span>
                                </div>
                              ) : (
                                <>
                                  {/* Visual Interval Intensity Profile */}
                                  <div
                                    className="flex items-end gap-1.5 h-10 p-1.5 rounded-xl border my-2.5 shrink-0"
                                    style={{ background: "var(--bg-subpanel)", borderColor: "var(--outline-soft)" }}
                                  >
                                    {wk.steps.map((st) => {
                                      const h =
                                        st.phase === "interval"
                                          ? "96%"
                                          : st.phase === "warmup"
                                          ? "54%"
                                          : st.phase === "recovery"
                                          ? "36%"
                                          : "44%";
                                      const col =
                                        st.phase === "interval"
                                          ? "var(--primary)"
                                          : st.phase === "warmup"
                                          ? "var(--tertiary)"
                                          : "var(--secondary)";
                                      return (
                                        <div
                                          key={st.id}
                                          className="flex-1 rounded-xs bar-grow-y"
                                          style={{ height: h, background: col }}
                                        />
                                      );
                                    })}
                                  </div>

                                  <div className="space-y-1.5 flex-1 min-h-0 overflow-y-auto pr-1">
                                    {wk.steps.map((st) => (
                                      <div
                                        key={st.id}
                                        className="p-2 rounded-xl border-l-2 text-[11px]"
                                        style={{
                                          background: "var(--bg-subpanel)",
                                          borderLeftColor:
                                            st.phase === "interval"
                                              ? "var(--primary)"
                                              : st.phase === "warmup"
                                              ? "var(--tertiary)"
                                              : "var(--secondary)",
                                        }}
                                      >
                                        <div className="flex justify-between font-semibold gap-2">
                                          <span className="truncate">{st.title}</span>
                                          <span className="mono shrink-0">{st.durationOrDist}</span>
                                        </div>
                                        <div className="mono text-[10px] mt-0.5 truncate" style={{ color: "var(--text-sub)" }}>
                                          {st.targetText}
                                        </div>
                                      </div>
                                    ))}
                                  </div>
                                </>
                              )}
                            </div>
                            <div
                              className="text-[11px] mono pt-2 border-t flex justify-between shrink-0"
                              style={{ borderColor: "var(--outline-soft)", color: "var(--text-sub)" }}
                            >
                              <span>{tr(lang, "预计训练负荷", "Est. Training Load")}</span>
                              <span className="font-bold text-[12.5px]" style={{ color: "var(--primary)" }}>
                                +{wk.loadEstimate}
                              </span>
                            </div>
                          </div>
                        ))}
                      </div>
                    </div>
                  ))}

                {/* SUB-TAB 1 (DEFAULT): FULL MONTH TRAINING CALENDAR + RIGHT IN-PLACE INSPECTOR */}
                {hubSubTab === "calendar" && (
                  <TrainingCalendarV2
                    snapshot={snapshot}
                    lang={lang}
                    cardPad={cardPad}
                    enterCls={enterCls}
                    onSelectActivity={(actId) => {
                      setActivityFilter("all");
                      setActivitySearch("");
                      setSelectedActivityId(actId);
                      setActiveTab("activities");
                    }}
                    onJumpToWorkoutsTab={() => setHubSubTab("workouts")}
                    onToast={showToast}
                  />
                )}
              </main>
            )}

            {/* ==================== WORKSPACE 5: LIGHTWEIGHT AI COACH AGENT (LOCAL + ICLOUD) ==================== */}
            {activeTab === "coach" && (
              <AICoachV2
                snapshot={snapshot}
                lang={lang}
                padClass={padClass}
                cardPad={cardPad}
                enterCls={enterCls}
                config={agentConfig}
                storageStatus={agentStorageStatus}
                sessions={agentSessions}
                activeSessionId={activeAgentSessionId}
                liveTraceSteps={liveAgentTraceSteps}
                isRunning={isAgentRunning}
                focusActivityId={selectedActivity?.id ?? null}
                onSelectSession={(id) => setActiveAgentSessionId(id)}
                onNewSession={() => {
                  setActiveAgentSessionId(null);
                  setLiveAgentTraceSteps([]);
                }}
                onDeleteSession={async (id) => {
                  await deleteAgentSession(id);
                  setAgentSessions((prev) => prev.filter((s) => s.id !== id));
                  if (activeAgentSessionId === id) setActiveAgentSessionId(null);
                  const st = await getAgentStorageStatus().catch(() => null);
                  if (st) setAgentStorageStatus(st);
                  showToast(tr(lang, "已删除该条 AI 分析记录", "Analysis session deleted"));
                }}
                onRunAnalysis={async (params) => {
                  setIsAgentRunning(true);
                  setLiveAgentTraceSteps([]);
                  try {
                    const updated = await runAgentAnalysis({
                      sessionId: params.sessionId,
                      preset: params.preset as AgentPresetKind,
                      prompt: params.prompt,
                      startDate: params.startDate,
                      endDate: params.endDate,
                      rangeLabel: params.rangeLabel,
                      lang,
                      focusActivityId: selectedActivity?.id ?? null,
                    });
                    setAgentSessions((prev) => [
                      updated,
                      ...prev.filter((s) => s.id !== updated.id),
                    ]);
                    setActiveAgentSessionId(updated.id);
                    const st = await getAgentStorageStatus().catch(() => null);
                    if (st) setAgentStorageStatus(st);
                    showToast(
                      updated.storageBackend === "icloud"
                        ? tr(lang, "AI 分析已完成并同步至 iCloud Drive", "Analysis saved & synced to iCloud Drive")
                        : tr(lang, "AI 分析已完成并保存在本机", "Analysis saved locally")
                    );
                  } catch (e) {
                    showToast(String(e));
                  } finally {
                    setIsAgentRunning(false);
                    setLiveAgentTraceSteps([]);
                  }
                }}
                onCancelRun={async () => {
                  await cancelAgentRun();
                  setIsAgentRunning(false);
                  showToast(tr(lang, "已停止本次 AI 分析", "AI analysis stopped"));
                }}
                onOpenAiSettings={() => {
                  setSettingsInitialSection("ai");
                  setShowAccountModal(true);
                }}
                onOpenStorageFolder={async () => {
                  const dir = await openAgentStorageFolder();
                  showToast(tr(lang, `已在 Finder 中打开：${dir}`, `Opened ${dir}`));
                }}
                onJumpToCalendar={() => {
                  setHubSubTab("calendar");
                  setActiveTab("hub");
                }}
                onToast={showToast}
              />
            )}
          </div>
        </div>
        </div>

        {/* Symmetric Animated Modals (`AnimatePresence`) */}
        {isCaptureMode ? (
          landscapeSpec && (
            <LandscapeChartCockpitModal
              key="cockpit-modal"
              spec={landscapeSpec}
              lang={lang}
              reducedMotion={reducedMotion}
              onClose={() => setLandscapeSpec(null)}
            />
          )
        ) : (
          <AnimatePresence>
            {landscapeSpec && (
              <LandscapeChartCockpitModal
                key="cockpit-modal"
                spec={landscapeSpec}
                lang={lang}
                reducedMotion={reducedMotion}
                onClose={() => setLandscapeSpec(null)}
              />
            )}
          </AnimatePresence>
        )}

        <AnimatePresence>
          {posterActivity && (
            <PosterStudioModal
              key="poster-modal"
              activity={posterActivity}
              userName={snapshot.userFullName}
              userAvatarUrl={snapshot.userAvatarUrl}
              deviceCode={snapshot.deviceModelCode}
              regionDomain={regionDomain}
              lang={lang}
              onClose={() => setPosterActivity(null)}
            />
          )}
        </AnimatePresence>

        {isCaptureMode ? (
          showAccountModal && (
            <PreferencesModal
              key="settings-modal"
              snapshot={snapshot}
              langMode={langMode}
              resolvedLang={lang}
              appearanceMode={appearanceMode}
              designPrefs={designPrefs}
              appPrefs={appPrefs}
              shortcuts={shortcuts}
              bleHr={bleHr}
              isDarkResolved={isDarkResolved}
              reducedMotion={reducedMotion}
              ssoStatus={ssoStatus}
              ssoError={ssoError}
              authOverlayActive={authOverlayPhase.kind !== "idle"}
              initialSection={settingsInitialSection}
              agentConfig={agentConfig}
              agentStorageStatus={agentStorageStatus}
              onAgentConfigSaved={(cfg, st) => {
                setAgentConfig(cfg);
                setAgentStorageStatus(st);
                listAgentSessions().then(setAgentSessions).catch(() => {});
                showToast(
                  tr(
                    lang,
                    "AI 配置与存储设置已保存至本机",
                    "AI & storage settings saved locally"
                  )
                );
              }}
              onSelectSsoRegion={(r) => {
                pendingSsoRegionRef.current = r;
              }}
              onRunManagedAuthFlow={runManagedAuthFlow}
              onChangeLangMode={(m) => {
                setLangMode(m);
                localStorage.setItem("carbontrack.lang_mode", m);
              }}
              onChangeAppearance={(a) => {
                setAppearanceMode(a);
                localStorage.setItem("carbontrack.appearance_mode", a);
              }}
              onChangeDesignPrefs={(next) => {
                setDesignPrefs(next);
                localStorage.setItem("carbontrack.design_prefs", JSON.stringify(next));
              }}
              onChangeAppPrefs={(next) => {
                setAppPrefs(next);
                saveAppBehaviorPrefs(next);
              }}
              onChangeShortcuts={(next) => {
                setShortcuts(next);
                saveShortcutMap(next);
              }}
              onToggleBleHr={handleToggleBleHr}
              onNotify={showToast}
              onSnapshotUpdated={(next) => setSnapshot(next)}
              appMeta={appMeta}
              updateResult={updateResult}
              checkingUpdate={checkingUpdate}
              installingUpdate={installingUpdate}
              updateProgress={updateProgress}
              onCheckUpdate={() => void handleCheckUpdate(false)}
              onInstallUpdate={() => void handleInstallUpdate()}
              onClose={() => setShowAccountModal(false)}
            />
          )
        ) : (
          <AnimatePresence>
            {showAccountModal && (
              <PreferencesModal
                key="settings-modal"
                snapshot={snapshot}
                langMode={langMode}
                resolvedLang={lang}
                appearanceMode={appearanceMode}
                designPrefs={designPrefs}
                appPrefs={appPrefs}
                shortcuts={shortcuts}
                bleHr={bleHr}
                isDarkResolved={isDarkResolved}
                reducedMotion={reducedMotion}
                ssoStatus={ssoStatus}
                ssoError={ssoError}
                authOverlayActive={authOverlayPhase.kind !== "idle"}
                initialSection={settingsInitialSection}
                agentConfig={agentConfig}
                agentStorageStatus={agentStorageStatus}
                onAgentConfigSaved={(cfg, st) => {
                  setAgentConfig(cfg);
                  setAgentStorageStatus(st);
                  listAgentSessions().then(setAgentSessions).catch(() => {});
                  showToast(
                    tr(
                      lang,
                      "AI 配置与存储设置已保存至本机",
                      "AI & storage settings saved locally"
                    )
                  );
                }}
                onSelectSsoRegion={(r) => {
                  pendingSsoRegionRef.current = r;
                }}
                onRunManagedAuthFlow={runManagedAuthFlow}
                onChangeLangMode={(m) => {
                  setLangMode(m);
                  localStorage.setItem("carbontrack.lang_mode", m);
                }}
                onChangeAppearance={(a) => {
                  setAppearanceMode(a);
                  localStorage.setItem("carbontrack.appearance_mode", a);
                }}
                onChangeDesignPrefs={(next) => {
                  setDesignPrefs(next);
                  localStorage.setItem("carbontrack.design_prefs", JSON.stringify(next));
                }}
                onChangeAppPrefs={(next) => {
                  setAppPrefs(next);
                  saveAppBehaviorPrefs(next);
                }}
                onChangeShortcuts={(next) => {
                  setShortcuts(next);
                  saveShortcutMap(next);
                }}
                onToggleBleHr={handleToggleBleHr}
                onNotify={showToast}
                onSnapshotUpdated={(next) => setSnapshot(next)}
                appMeta={appMeta}
                updateResult={updateResult}
                checkingUpdate={checkingUpdate}
                installingUpdate={installingUpdate}
                updateProgress={updateProgress}
                onCheckUpdate={() => void handleCheckUpdate(false)}
                onInstallUpdate={() => void handleInstallUpdate()}
                onClose={() => setShowAccountModal(false)}
              />
            )}
          </AnimatePresence>
        )}

        {/* Full-Viewport Smoked Obsidian Garmin Post-Login Authorization & Telemetry Sync HUD */}
        <AnimatePresence>
          {authOverlayPhase.kind !== "idle" && (
            <GarminAuthTransitionOverlay
              key="garmin-auth-transition-hud"
              phase={authOverlayPhase}
              lang={lang}
              reducedMotion={Boolean(osReducedMotion) || designPrefs.motionPref === "reduced"}
            />
          )}
        </AnimatePresence>
      </div>
    </LayoutGroup>
  );
}
