import React, { useCallback, useEffect, useMemo, useRef, useState } from "react";
import {
  Activity,
  ArrowUpRight,
  Award,
  Bike,
  Calendar,
  Check,
  Download,
  Dumbbell,
  Edit3,
  Flame,
  Footprints,
  Gauge,
  Heart,
  Image as ImageIcon,
  Layers,
  Moon,
  RefreshCw,
  Scale,
  Search,
  Settings,
  Sparkles,
  TrendingUp,
  Trophy,
  Watch,
  Waves,
  Zap,
} from "lucide-react";
import { AnimatePresence, LayoutGroup, motion, useReducedMotion } from "motion/react";
import {
  ActivityItem,
  AppearanceMode,
  DesignPreferences,
  GarminRegion,
  HomeMetricKind,
  LandscapeChartSpec,
  LanguageMode,
  MetricTimeRange,
  MetricTrendDataset,
  StrengthSetItem,
  TelemetrySnapshot,
  WorkspaceTab,
} from "./types";
import { localizeText, metricTitle, resolveLanguage, tr } from "./i18n";
import {
  captureNativeWebviewPng,
  ensureActivityDetails,
  exitAfterCapture,
  getCaptureConfig,
  getInitialSnapshot,
  getMetricTrend,
  logWeight,
  renameActivity,
  saveExportFile,
  subscribeGarminSsoEvents,
  subscribePreferencesShortcut,
  syncTelemetry,
  updateHydration,
  updateStepGoal,
  updateStrengthSet,
} from "./api";
import {
  BodyBatteryArcGauge,
  CenteredStepsRing,
  CenteredStressRing,
  ExpandChartButton,
  GpsRouteCanvas,
  HrvCorridorChart,
  InteractiveTelemetryChart,
  MiniSplineSparkline,
  ReadinessRadialGauge,
  SleepHypnogramChart,
} from "./components/TelemetryCharts";
import { AnatomicalMuscleHeatmapCard } from "./components/AnatomicalMuscleMap";
import { PosterStudioModal } from "./components/PosterStudioModal";
import { GarminAccountModal, LandscapeChartCockpitModal, ManagedAuthFlowRequest } from "./components/Modals";
import { GarminAuthOverlayPhase, GarminAuthTransitionOverlay } from "./components/GarminAuthTransitionOverlay";
import { CarbonSidebar } from "./components/CarbonSidebar";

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

  const osReducedMotion = useReducedMotion();
  const reducedMotion = Boolean(osReducedMotion) || designPrefs.motionPref === "reduced" || isCaptureMode;
  const lang = useMemo(() => resolveLanguage(langMode), [langMode]);
  const isDarkResolved = appearanceMode === "system" ? systemDark : appearanceMode === "dark";

  // Modals & Interactive Drawers
  const [showAccountModal, setShowAccountModal] = useState(false);
  const [settingsInitialSection, setSettingsInitialSection] = useState<"design" | "account">("design");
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
  const [editingSet, setEditingSet] = useState<{ activityId: string; set: StrengthSetItem } | null>(null);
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

  // Training Hub Sub-tab & PR Category Filter (1:1 Parity with Garmin Connect & Mobile)
  const [hubSubTab, setHubSubTab] = useState<"prs" | "workouts" | "calendar">("prs");
  const [prFilter, setPrFilter] = useState<"all" | "步数" | "跑步" | "骑行" | "泳池游泳" | "力量训练">("all");

  const showToast = useCallback((msg: string) => {
    setToast(msg);
    setTimeout(() => setToast((cur) => (cur === msg ? null : cur)), 2800);
  }, []);

  useEffect(() => {
    document.documentElement.setAttribute("data-theme", isDarkResolved ? "dark" : "light");
    document.documentElement.setAttribute("data-density", designPrefs.density);
    document.documentElement.setAttribute("data-weave", designPrefs.showCarbonWeave ? "on" : "off");
    document.documentElement.setAttribute("data-motion", reducedMotion ? "reduced" : "fluid");
  }, [isDarkResolved, designPrefs, reducedMotion]);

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
    Promise.all([getInitialSnapshot(), getCaptureConfig()])
      .then(([snap, captureDir]) => {
        if (captureDir) setIsCaptureMode(true);
        setSnapshot(snap);
        if (snap.activities.length > 0) {
          setSelectedActivityId(snap.activities[0].id);
        }
        // 未登录状态下打开 PC 端时，默认打开偏好设置弹窗并定位至佳明账号登录页引导登录
        if (!snap.isConnected) {
          setSettingsInitialSection("account");
          setShowAccountModal(true);
        }
      })
      .catch((err) => showToast(String(err)));
  }, [showToast]);

  useEffect(() => {
    if (!snapshot) return;
    let ran = false;
    getCaptureConfig().then(async (dir) => {
      if (!dir || ran) return;
      ran = true;
      const wait = (ms: number) => new Promise((r) => setTimeout(r, ms));
      // Force dark mode first to verify the exact dark-mode Stairclimber Fullscreen Cockpit modal from user screenshot,
      // plus Preferences modal & Poster Studio modal over vibrant Apple frosted glass!
      document.documentElement.setAttribute("data-theme", "dark");
      const stairAct =
        snapshot.activities.find((a) => localizeText(a.title, "zh").includes("爬楼")) ||
        snapshot.activities.find((a) => a.category === "other") ||
        snapshot.activities[0];
      setActiveTab("activities");
      if (stairAct) {
        setSelectedActivityId(stairAct.id);
        await wait(450);
        setLandscapeSpec({
          title: localizeText(stairAct.title, lang),
          subtitle: `${stairAct.isoDate} · ${stairAct.durationText} · ${stairAct.hrSeries.length} 采样点`,
          accentColor: "#FF8A78",
          unit: "bpm",
          customSeries: {
            labels: buildActivityElapsedLabels(stairAct.hrSeries.length, stairAct.durationSeconds),
            primary: stairAct.hrSeries,
            primaryLegend: "心率 (bpm)",
            averageValue: stairAct.avgHr > 0 ? stairAct.avgHr : undefined,
          },
        });
        await wait(480);
        await captureNativeWebviewPng(`${dir}/desktop_v12_01_cockpit_frosted_dark.png`);
        setLandscapeSpec(null);
      }

      setActiveTab("today");
      setSettingsInitialSection("design");
      setShowAccountModal(true);
      await wait(450);
      await captureNativeWebviewPng(`${dir}/desktop_v12_02_settings_frosted_dark.png`);
      setShowAccountModal(false);

      if (stairAct) {
        setActiveTab("activities");
        setPosterActivity(stairAct);
        await wait(480);
        await captureNativeWebviewPng(`${dir}/desktop_v12_03_poster_frosted_dark.png`);
        setPosterActivity(null);
      }

      document.documentElement.setAttribute("data-theme", "light");
      setActiveTab("today");
      setSettingsInitialSection("design");
      setShowAccountModal(true);
      await wait(450);
      await captureNativeWebviewPng(`${dir}/desktop_v12_04_settings_frosted_light.png`);
      setShowAccountModal(false);

      await exitAfterCapture();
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

  // Global Desktop Keyboard Shortcuts (`⌘1..⌘4` instant per `animate` rule, `⌘,` Settings modal, `⌘R` Sync)
  const lastPrefToggleRef = useRef(0);
  const togglePreferencesModal = useCallback(() => {
    const now = Date.now();
    if (now - lastPrefToggleRef.current < 150) return;
    lastPrefToggleRef.current = now;
    setSettingsInitialSection("design");
    setShowAccountModal((prev) => !prev);
  }, []);

  useEffect(() => {
    let unlisten: (() => void) | null = null;
    subscribePreferencesShortcut(togglePreferencesModal).then((u) => {
      unlisten = u;
    });
    return () => {
      if (unlisten) unlisten();
    };
  }, [togglePreferencesModal]);

  useEffect(() => {
    const onKeyDown = (e: KeyboardEvent) => {
      if (!(e.metaKey || e.ctrlKey)) return;
      if (e.key === "," || e.code === "Comma") {
        e.preventDefault();
        togglePreferencesModal();
        return;
      }
      if (e.key === "1") {
        e.preventDefault();
        setNavViaKeyboard(true);
        setActiveTab("today");
      } else if (e.key === "2") {
        e.preventDefault();
        setNavViaKeyboard(true);
        setActiveTab("activities");
      } else if (e.key === "3") {
        e.preventDefault();
        setNavViaKeyboard(true);
        setActiveTab("trends");
      } else if (e.key === "4") {
        e.preventDefault();
        setNavViaKeyboard(true);
        setActiveTab("hub");
      } else if (e.key.toLowerCase() === "r") {
        e.preventDefault();
        handleSync();
      }
    };
    window.addEventListener("keydown", onKeyDown, { capture: true });
    return () => window.removeEventListener("keydown", onKeyDown, { capture: true });
  }, [handleSync, togglePreferencesModal]);

  // Load Trends Explorer Dataset
  useEffect(() => {
    if (activeTab !== "trends") return;
    let cancelled = false;
    getMetricTrend(trendMetric, trendRange, trendRange === "1Y" ? trendYear : null).then((ds) => {
      if (!cancelled) setTrendDataset(ds);
    });
    return () => {
      cancelled = true;
    };
  }, [activeTab, trendMetric, trendRange, trendYear, snapshot]);

  const openMetricCockpit = (kind: HomeMetricKind, accentColor: string, unit: string) => {
    setLandscapeSpec({
      title: metricTitle(kind, lang),
      subtitle: tr(
        lang,
        "支持今日至 1 年多尺度曲线及自然年归档切换 · 鼠标悬停可精确读数",
        "Multi-range 1D to 1Y curve with calendar-year archives · Hover to scrub exact values"
      ),
      accentColor,
      unit,
      metricKind: kind,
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

  const filteredPrs = useMemo(() => {
    if (!snapshot) return [];
    if (prFilter === "all") return snapshot.personalRecords;
    return snapshot.personalRecords.filter((p) => p.category === prFilter);
  }, [snapshot, prFilter]);

  // Build 35-day Full-Month Desktop Calendar Matrix anchored to current month
  const calendarGridDays = useMemo(() => {
    const now = new Date();
    const year = now.getFullYear();
    const month = now.getMonth();
    const firstOfMonth = new Date(year, month, 1);
    // Monday-based index (0 = Mon ... 6 = Sun)
    const startOffset = (firstOfMonth.getDay() + 6) % 7;
    const gridStart = new Date(year, month, 1 - startOffset);
    const todayIso = `${year}-${String(month + 1).padStart(2, "0")}-${String(now.getDate()).padStart(2, "0")}`;

    const byDate = new Map<string, typeof snapshot extends null ? never : TelemetrySnapshot["calendarEntries"]>();
    if (snapshot) {
      for (const entry of snapshot.calendarEntries) {
        const list = byDate.get(entry.isoDate) || [];
        list.push(entry);
        byDate.set(entry.isoDate, list);
      }
    }

    return Array.from({ length: 35 }, (_, i) => {
      const d = new Date(gridStart.getFullYear(), gridStart.getMonth(), gridStart.getDate() + i);
      const iso = `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`;
      return {
        iso,
        dayNumber: d.getDate(),
        inCurrentMonth: d.getMonth() === month,
        isToday: iso === todayIso,
        entries: byDate.get(iso) || [],
      };
    });
  }, [snapshot]);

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
    if (isSyncing) return tr(lang, "正在同步…", "Syncing…");
    const parsed = snapshot.lastUpdatedIso ? new Date(snapshot.lastUpdatedIso) : null;
    if (!parsed || Number.isNaN(parsed.getTime())) {
      return tr(lang, "最新同步 刚刚", "Synced just now");
    }
    const now = new Date();
    const sameDay =
      parsed.getFullYear() === now.getFullYear() &&
      parsed.getMonth() === now.getMonth() &&
      parsed.getDate() === now.getDate();
    const hh = String(parsed.getHours()).padStart(2, "0");
    const mm = String(parsed.getMinutes()).padStart(2, "0");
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
                    : tr(lang, "训练计划", "Training")}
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

              <div
                className="flex items-center gap-2.5 pl-3 pr-1 py-0.5 rounded-full border"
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
                <button
                  type="button"
                  onClick={handleSync}
                  disabled={isSyncing}
                  className="px-3 py-1 rounded-full font-semibold text-[11.5px] flex items-center gap-1.5 cursor-pointer carbon-press disabled:opacity-60"
                  style={{ background: "var(--primary)", color: "var(--on-primary)" }}
                >
                  <RefreshCw className={`w-3 h-3 ${isSyncing ? "animate-spin" : ""}`} />
                  <span>{tr(lang, "同步", "Sync")}</span>
                  <span className="mono opacity-75">⌘R</span>
                </button>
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

            {/* ==================== WORKSPACE 1: MY DAY (ZERO-VOID FULL-SCALE PRECISION COCKPIT) ==================== */}
            {activeTab === "today" && (
              <main key="ws-today" className="flex-1 h-full min-h-0 overflow-y-auto">
                <div
                  className={`h-full min-h-[630px] grid grid-rows-[auto_1.06fr_0.96fr] ${padClass}`}
                >
                  {/* Row 1: Readiness (7 cols) + Body Battery & ACWR Load (5 cols) */}
                  <section className="grid grid-cols-12 gap-3.5">
                    <div
                      style={staggerStyle(0)}
                      className={`col-span-7 carbon-card top-accent-green carbon-weave ${cardPad} flex flex-col justify-between gap-3 ${enterCls}`}
                    >
                      <div className="flex items-center justify-between gap-2">
                        <div className="flex items-center gap-2 min-w-0">
                          <Sparkles className="w-4 h-4 shrink-0" style={{ color: "var(--primary)" }} />
                          <span className="font-semibold text-[14px] truncate">
                            {tr(lang, "训练准备度", "Training Readiness")}
                          </span>
                        </div>
                        <span
                          className="px-2.5 py-0.5 rounded-full text-[11.5px] font-semibold shrink-0"
                          style={{
                            background: "rgba(78,222,163,0.16)",
                            color: "var(--secondary)",
                          }}
                        >
                          {localizeText(snapshot.readiness.tierLabel, lang)}
                        </span>
                      </div>

                      <div className="flex items-center gap-4">
                        <ReadinessRadialGauge score={snapshot.readiness.score} />
                        <p className="text-[13px] leading-relaxed" style={{ color: "var(--text-main)", opacity: 0.88 }}>
                          {localizeText(snapshot.readiness.headlineAdvice, lang)}
                        </p>
                      </div>

                      <div className="grid grid-cols-6 gap-2">
                        {snapshot.readiness.factors.map((f) => {
                          const barCol = f.score >= 75 ? "var(--secondary)" : "var(--tertiary)";
                          return (
                            <div
                              key={f.id}
                              className="p-2.5 rounded-xl border flex flex-col justify-between gap-1.5"
                              style={{ background: "var(--surface-hi)", borderColor: "var(--outline-soft)" }}
                            >
                              <div className="text-[11px] truncate" style={{ color: "var(--text-sub)" }}>
                                {localizeText(f.label, lang)}
                              </div>
                              <div className="mono text-[12.5px] font-bold truncate" style={{ color: barCol }}>
                                {localizeText(f.valueText, lang)}
                              </div>
                              <div className="h-1.5 rounded-full overflow-hidden" style={{ background: "var(--surface-highest)" }}>
                                <div
                                  className="h-full bar-grow-x"
                                  style={{ width: `${Math.max(18, f.score)}%`, background: barCol }}
                                />
                              </div>
                            </div>
                          );
                        })}
                      </div>
                    </div>

                    {/* Body Battery + ACWR Training Load */}
                    <div className="col-span-5 grid grid-rows-2 gap-3.5">
                      <div
                        style={staggerStyle(1)}
                        onClick={() => openMetricCockpit("bodyBattery", "#4EDEA3", "/100")}
                        className={`carbon-card carbon-card-interactive top-accent-red px-4 py-3 flex flex-col justify-between ${enterCls}`}
                      >
                        <div className="flex items-center justify-between gap-3">
                          <div>
                            <div className="flex items-center gap-2">
                              <Zap className="w-4 h-4" style={{ color: "var(--secondary)" }} />
                              <span className="font-semibold text-[13.5px]">{metricTitle("bodyBattery", lang)}</span>
                              <span
                                className="px-2 py-0.5 rounded-full text-[10.5px] font-semibold"
                                style={{ background: "rgba(78,222,163,0.16)", color: "var(--secondary)" }}
                              >
                                {localizeText(snapshot.bodyBattery.statusLabel, lang)}
                              </span>
                            </div>
                            <div className="flex items-baseline gap-1.5 mt-1.5">
                              <span className="mono text-[30px] font-bold leading-none" style={{ color: "var(--secondary)" }}>
                                {snapshot.bodyBattery.currentScore}
                              </span>
                              <span className="mono text-[12px]" style={{ color: "var(--text-sub)" }}>
                                / 100
                              </span>
                              <span className="mono text-[11.5px] ml-2" style={{ color: "var(--secondary)" }}>
                                +{snapshot.bodyBattery.sleepCharge}
                              </span>
                              <span className="mono text-[11.5px]" style={{ color: "var(--text-sub)" }}>
                                / -{snapshot.bodyBattery.activityDrain}
                              </span>
                            </div>
                          </div>
                          <div className="flex items-center gap-2">
                            <BodyBatteryArcGauge score={snapshot.bodyBattery.currentScore} />
                            <ExpandChartButton onClick={() => openMetricCockpit("bodyBattery", "#4EDEA3", "/100")} />
                          </div>
                        </div>

                        {snapshot.bodyBattery.events.length > 0 && (
                          <div className="flex gap-1.5 overflow-x-auto pt-0.5">
                            {snapshot.bodyBattery.events.map((ev) => (
                              <span
                                key={ev.id}
                                className="px-2.5 py-0.5 rounded-md text-[10.5px] mono shrink-0 border"
                                style={{
                                  background: "var(--surface-hi)",
                                  borderColor: "var(--outline-soft)",
                                  color: ev.deltaScore >= 0 ? "var(--secondary)" : "var(--tertiary)",
                                }}
                              >
                                {localizeText(ev.title, lang)} {ev.deltaScore >= 0 ? `+${ev.deltaScore}` : ev.deltaScore}
                              </span>
                            ))}
                          </div>
                        )}
                      </div>

                      <div
                        style={staggerStyle(2)}
                        onClick={() => openMetricCockpit("trainingLoad", "#FF5541", "load")}
                        className={`carbon-card carbon-card-interactive px-4 py-3 flex flex-col justify-between ${enterCls}`}
                      >
                        <div className="flex items-center justify-between">
                          <div className="flex items-center gap-2">
                            <Gauge className="w-4 h-4" style={{ color: "var(--primary)" }} />
                            <span className="font-semibold text-[13.5px]">{metricTitle("trainingLoad", lang)}</span>
                            <span className="text-[12px] font-semibold" style={{ color: "var(--secondary)" }}>
                              {localizeText(snapshot.trainingStatus.shortStatusWord, lang)}
                            </span>
                          </div>
                          <div className="flex items-center gap-2">
                            <span className="mono text-[17px] font-bold">
                              {snapshot.trainingStatus.sevenDayLoad}/{snapshot.trainingStatus.chronicLoad}
                            </span>
                            <span className="mono text-[17px] font-bold" style={{ color: "var(--primary)" }}>
                              {snapshot.trainingStatus.acwr.toFixed(2)}
                            </span>
                            <ExpandChartButton onClick={() => openMetricCockpit("trainingLoad", "#FF5541", "load")} />
                          </div>
                        </div>
                        <div>
                          <div className="h-2.5 rounded-full overflow-hidden flex bar-grow-x" style={{ background: "var(--surface-highest)" }}>
                            <div style={{ width: `${snapshot.trainingStatus.lowAerobicPct}%`, background: "var(--primary)" }} />
                            <div style={{ width: `${snapshot.trainingStatus.highAerobicPct}%`, background: "var(--secondary)" }} />
                            <div style={{ width: `${snapshot.trainingStatus.anaerobicPct}%`, background: "var(--tertiary)" }} />
                          </div>
                          <div className="flex justify-between text-[11px] mt-1.5" style={{ color: "var(--text-sub)" }}>
                            <span>
                              {tr(
                                lang,
                                `低有氧 ${snapshot.trainingStatus.lowAerobicPct}% · 高有氧 ${snapshot.trainingStatus.highAerobicPct}% · 无氧 ${snapshot.trainingStatus.anaerobicPct}%`,
                                `Low ${snapshot.trainingStatus.lowAerobicPct}% · High ${snapshot.trainingStatus.highAerobicPct}% · Anaer ${snapshot.trainingStatus.anaerobicPct}%`
                              )}
                            </span>
                            <span className="mono" style={{ color: "var(--secondary)" }}>
                              0.8–1.3
                            </span>
                          </div>
                        </div>
                      </div>
                    </div>
                  </section>

                  {/* Row 2: 4 Equal Biometric Cards — Full-Height Curve, Rich Pods & 148px Precision Rings (Zero Black Holes) */}
                  <section className="grid grid-cols-4 gap-3.5 min-h-0">
                    {/* Heart Rate — Full-Container Animated Spline Filling Middle Space */}
                    <div
                      style={staggerStyle(3)}
                      onClick={() => openMetricCockpit("heartRate", "#FF8A78", "bpm")}
                      className={`carbon-card carbon-card-interactive ${cardPad} flex flex-col justify-between gap-2.5 min-h-0 ${enterCls}`}
                    >
                      <div className="flex items-center justify-between shrink-0">
                        <span className="font-semibold text-[13.5px] flex items-center gap-1.5">
                          <Heart className="w-4 h-4" style={{ color: "var(--hr)" }} />
                          {metricTitle("heartRate", lang)}
                        </span>
                        <ExpandChartButton onClick={() => openMetricCockpit("heartRate", "#FF8A78", "bpm")} />
                      </div>

                      <div className="flex items-end justify-between gap-2 shrink-0">
                        <div>
                          <div className="flex items-baseline gap-1.5">
                            <span className="mono text-[34px] font-bold leading-none" style={{ color: "var(--hr)" }}>
                              {snapshot.heartRate.restingBpm}
                            </span>
                            <span className="mono text-[12px]" style={{ color: "var(--text-sub)" }}>
                              bpm
                            </span>
                          </div>
                          <div className="text-[11.5px] mt-1" style={{ color: "var(--text-sub)" }}>
                            {tr(
                              lang,
                              `静息 · 7日均 ${snapshot.heartRate.sevenDayRestingAvgBpm}`,
                              `Resting · 7D ${snapshot.heartRate.sevenDayRestingAvgBpm}`
                            )}
                          </div>
                        </div>

                        <div className="flex flex-col items-end gap-1 mono text-[11px]">
                          <span
                            className="px-2 py-0.5 rounded-md border"
                            style={{ background: "var(--surface-hi)", borderColor: "var(--outline-soft)", color: "var(--tertiary)" }}
                          >
                            {tr(lang, `最新 ${snapshot.heartRate.currentBpm}`, `Now ${snapshot.heartRate.currentBpm}`)}
                          </span>
                          <span style={{ color: "var(--text-sub)" }}>
                            {tr(lang, `峰值 ${snapshot.heartRate.peakBpm}`, `Peak ${snapshot.heartRate.peakBpm}`)}
                          </span>
                        </div>
                      </div>

                      <div className="flex-1 min-h-[88px]">
                        <MiniSplineSparkline
                          series={snapshot.heartRate.lastFourHoursSeries}
                          color="var(--hr)"
                          fillContainer={true}
                          restingBpm={snapshot.heartRate.restingBpm}
                          showExtrema={true}
                        />
                      </div>

                      <div className="flex justify-between text-[11px] mono shrink-0" style={{ color: "var(--text-sub)" }}>
                        <span>{tr(lang, "过去 4 小时", "Past 4 Hours")}</span>
                        <span>
                          {snapshot.heartRate.minBpm}–{snapshot.heartRate.peakBpm} bpm
                        </span>
                      </div>
                    </div>

                    {/* Calories — Full-Height Proportional Energy Split Pods (Zero Middle Gap) */}
                    <div
                      style={staggerStyle(4)}
                      onClick={() => openMetricCockpit("calories", "#4EDEA3", "kcal")}
                      className={`carbon-card carbon-card-interactive ${cardPad} flex flex-col justify-between gap-3 min-h-0 ${enterCls}`}
                    >
                      <div className="flex items-center justify-between shrink-0">
                        <span className="font-semibold text-[13.5px] flex items-center gap-1.5">
                          <Flame className="w-4 h-4" style={{ color: "var(--secondary)" }} />
                          {metricTitle("calories", lang)}
                        </span>
                        <ExpandChartButton onClick={() => openMetricCockpit("calories", "#4EDEA3", "kcal")} />
                      </div>

                      <div className="flex items-baseline justify-between shrink-0">
                        <div className="flex items-baseline gap-1.5">
                          <span className="mono text-[34px] font-bold leading-none">
                            {snapshot.calories.totalKcal.toLocaleString()}
                          </span>
                          <span className="mono text-[12px]" style={{ color: "var(--text-sub)" }}>
                            kcal
                          </span>
                        </div>
                        <span className="mono text-[11px]" style={{ color: "var(--secondary)" }}>
                          {Math.round((snapshot.calories.activeKcal / Math.max(1, snapshot.calories.totalKcal)) * 100)}%{" "}
                          {tr(lang, "活动", "Active")}
                        </span>
                      </div>

                      <div className="flex-1 min-h-0 grid grid-cols-2 gap-2.5">
                        <div
                          className="p-3 rounded-xl border flex flex-col justify-between"
                          style={{ background: "var(--surface-hi)", borderColor: "var(--outline-soft)" }}
                        >
                          <div className="text-[11.5px] font-medium" style={{ color: "var(--text-sub)" }}>
                            {tr(lang, "活动消耗", "Active")}
                          </div>
                          <div>
                            <div className="mono text-[24px] font-bold leading-none" style={{ color: "var(--primary)" }}>
                              {snapshot.calories.activeKcal}
                            </div>
                            <div className="mono text-[10.5px] mt-1" style={{ color: "var(--text-muted)" }}>
                              kcal
                            </div>
                          </div>
                        </div>
                        <div
                          className="p-3 rounded-xl border flex flex-col justify-between"
                          style={{ background: "var(--surface-hi)", borderColor: "var(--outline-soft)" }}
                        >
                          <div className="text-[11.5px] font-medium" style={{ color: "var(--text-sub)" }}>
                            {tr(lang, "基础代谢", "Resting")}
                          </div>
                          <div>
                            <div className="mono text-[24px] font-bold leading-none">
                              {snapshot.calories.bmrKcal.toLocaleString()}
                            </div>
                            <div className="mono text-[10.5px] mt-1" style={{ color: "var(--text-muted)" }}>
                              kcal
                            </div>
                          </div>
                        </div>
                      </div>

                      <div className="shrink-0">
                        <div className="h-2.5 rounded-full overflow-hidden flex bar-grow-x" style={{ background: "var(--surface-highest)" }}>
                          <div
                            style={{
                              width: `${Math.max(10, (snapshot.calories.activeKcal / Math.max(1, snapshot.calories.totalKcal)) * 100)}%`,
                              background: "var(--primary)",
                            }}
                          />
                          <div className="flex-1" style={{ background: "var(--secondary)" }} />
                        </div>
                      </div>
                    </div>

                    {/* Stress — Commanding 148px Coaxial Ring + Taller Intraday Distribution */}
                    <div
                      style={staggerStyle(5)}
                      onClick={() => openMetricCockpit("stress", "#FFB95F", "pts")}
                      className={`carbon-card carbon-card-interactive ${cardPad} flex flex-col justify-between gap-2 min-h-0 ${enterCls}`}
                    >
                      <div className="flex items-center justify-between shrink-0">
                        <span className="font-semibold text-[13.5px] flex items-center gap-1.5">
                          <Layers className="w-4 h-4" style={{ color: "var(--tertiary)" }} />
                          {metricTitle("stress", lang)}
                        </span>
                        <ExpandChartButton onClick={() => openMetricCockpit("stress", "#FFB95F", "pts")} />
                      </div>
                      <div className="flex-1 flex items-center justify-center">
                        <CenteredStressRing
                          score={snapshot.stress.averageScore}
                          restFraction={snapshot.stress.restFraction}
                          lowFraction={snapshot.stress.lowFraction}
                          medHighFraction={snapshot.stress.mediumHighFraction}
                          lang={lang}
                        />
                      </div>
                      <div className="shrink-0">
                        <div className="flex items-end gap-[3px] h-5 mb-1.5">
                          {snapshot.stress.stressSeries.slice(0, 20).map((v, i) => (
                            <span
                              key={i}
                              className="flex-1 rounded-xs bar-grow-y"
                              style={{
                                height: `${Math.max(24, Math.min(100, v * 1.8))}%`,
                                background:
                                  v <= 25 ? "var(--secondary)" : v <= 50 ? "var(--tertiary)" : "var(--primary)",
                              }}
                            />
                          ))}
                        </div>
                        <div className="flex justify-between text-[11px]" style={{ color: "var(--text-sub)" }}>
                          <span className="mono">{tr(lang, `峰值 ${snapshot.stress.maxScore}`, `Max ${snapshot.stress.maxScore}`)}</span>
                          <span>
                            {tr(lang, `放松 ${snapshot.stress.restDurationText}`, `Rest ${snapshot.stress.restDurationText}`)}
                          </span>
                        </div>
                      </div>
                    </div>

                    {/* Steps — Commanding 148px Coaxial Ring + Clear 7-Day Checkmarks */}
                    <div
                      style={staggerStyle(6)}
                      onClick={() => openMetricCockpit("steps", "#FF5541", "steps")}
                      className={`carbon-card carbon-card-interactive ${cardPad} flex flex-col justify-between gap-2 min-h-0 ${enterCls}`}
                    >
                      <div className="flex items-center justify-between shrink-0">
                        <span className="font-semibold text-[13.5px] flex items-center gap-1.5">
                          <Footprints className="w-4 h-4" style={{ color: "var(--secondary)" }} />
                          {metricTitle("steps", lang)}
                        </span>
                        <div className="flex items-center gap-1">
                          <button
                            type="button"
                            onClick={(e) => {
                              e.stopPropagation();
                              setStepGoalInput(String(snapshot.steps.dailyGoal));
                              setShowStepGoalEditor((v) => !v);
                            }}
                            className="expand-icon-btn !w-7 !h-7"
                            title={tr(lang, "修改每日步数目标", "Edit Step Goal")}
                          >
                            <Edit3 className="w-3 h-3" />
                          </button>
                          <ExpandChartButton onClick={() => openMetricCockpit("steps", "#FF5541", "steps")} />
                        </div>
                      </div>

                      {showStepGoalEditor ? (
                        <div className="flex items-center gap-1.5 my-auto" onClick={(e) => e.stopPropagation()}>
                          <input
                            type="number"
                            value={stepGoalInput}
                            onChange={(e) => setStepGoalInput(e.target.value)}
                            className="w-full px-2.5 py-1.5 rounded-lg text-xs mono border"
                            style={{ background: "var(--bg-subpanel)", borderColor: "var(--outline)" }}
                          />
                          <button
                            type="button"
                            onClick={async () => {
                              const g = parseInt(stepGoalInput, 10);
                              if (g >= 1000) {
                                setSnapshot(await updateStepGoal(g));
                                setShowStepGoalEditor(false);
                                showToast(tr(lang, `步数目标已更新为 ${g}`, `Step goal updated to ${g}`));
                              }
                            }}
                            className="px-2.5 py-1.5 rounded-lg text-xs font-semibold cursor-pointer carbon-press"
                            style={{ background: "var(--primary)", color: "var(--on-primary)" }}
                          >
                            OK
                          </button>
                        </div>
                      ) : (
                        <div className="flex-1 flex items-center justify-center">
                          <CenteredStepsRing steps={snapshot.steps.totalSteps} goal={snapshot.steps.dailyGoal} />
                        </div>
                      )}

                      <div className="shrink-0">
                        <div className="flex items-center justify-between mb-1.5 text-[11px] mono">
                          {snapshot.steps.recentWeekDays.map((d) => {
                            const hit = d.steps >= d.goal;
                            return hit ? (
                              <span
                                key={d.id}
                                className="w-5 h-5 rounded-full flex items-center justify-center"
                                style={{ background: "rgba(78,222,163,0.2)", color: "var(--secondary)" }}
                              >
                                <Check className="w-3 h-3" />
                              </span>
                            ) : (
                              <span
                                key={d.id}
                                className="w-5 h-5 rounded-full flex items-center justify-center font-semibold"
                                style={{
                                  background: d.isToday ? "rgba(255,85,65,0.14)" : "transparent",
                                  color: d.isToday ? "var(--primary)" : "var(--text-muted)",
                                }}
                              >
                                {localizeText(d.shortWeekday, lang)}
                              </span>
                            );
                          })}
                        </div>
                        <div className="flex justify-between text-[11px]" style={{ color: "var(--text-sub)" }}>
                          <span className="mono">{snapshot.steps.distanceKm.toFixed(1)} km</span>
                          <span className="mono">
                            {tr(
                              lang,
                              `目标 ${snapshot.steps.dailyGoal.toLocaleString()}`,
                              `Goal ${snapshot.steps.dailyGoal.toLocaleString()}`
                            )}
                          </span>
                        </div>
                      </div>
                    </div>
                  </section>

                  {/* Row 3: Sleep 4-Tier Hypnogram (5 cols) + Weight & Fitness Age Pods (4 cols) + SpO2 & Hydration Pods (3 cols) */}
                  <section className="grid grid-cols-12 gap-3.5 min-h-0">
                    {/* Sleep Score & Full 4-Tier Architecture Hypnogram */}
                    <div
                      style={staggerStyle(7)}
                      onClick={() => openMetricCockpit("sleep", "#BDC2FF", "pts")}
                      className={`col-span-5 carbon-card carbon-card-interactive ${cardPad} flex flex-col justify-between gap-2.5 min-h-0 ${enterCls}`}
                    >
                      <div className="flex items-center justify-between shrink-0">
                        <div className="flex items-center gap-3">
                          <span className="font-semibold text-[13.5px] flex items-center gap-1.5">
                            <Moon className="w-4 h-4" style={{ color: "var(--sleep)" }} />
                            {metricTitle("sleep", lang)}
                          </span>
                          <div className="flex items-baseline gap-1">
                            <span className="mono text-[30px] font-bold leading-none" style={{ color: "var(--sleep)" }}>
                              {snapshot.sleep.score}
                            </span>
                            <span className="text-[11.5px]" style={{ color: "var(--text-sub)" }}>
                              {tr(lang, "分", "pts")}
                            </span>
                          </div>
                        </div>

                        <div className="flex items-center gap-2.5">
                          <div className="text-right">
                            <div className="mono text-[14px] font-bold leading-tight">
                              {localizeText(snapshot.sleep.totalDurationText, lang)}
                            </div>
                            <div className="mono text-[10.5px]" style={{ color: "var(--secondary)" }}>
                              HRV {snapshot.hrv.lastNightAvgMs} ms
                            </div>
                          </div>
                          <ExpandChartButton onClick={() => openMetricCockpit("sleep", "#BDC2FF", "pts")} />
                        </div>
                      </div>

                      <div className="flex-1 min-h-[82px]">
                        <SleepHypnogramChart
                          stages={snapshot.sleep.stages}
                          bedtimeText={snapshot.sleep.bedtimeText}
                          wakeTimeText={snapshot.sleep.wakeTimeText}
                          lang={lang}
                        />
                      </div>

                      <div className="grid grid-cols-3 gap-2 shrink-0">
                        {[
                          [tr(lang, "深睡", "Deep"), snapshot.sleep.deepDurationText, "#94A3FF"],
                          [tr(lang, "浅睡", "Light"), snapshot.sleep.lightDurationText, "#4EDEA3"],
                          ["REM", snapshot.sleep.remDurationText, "#FF6B8B"],
                        ].map(([lbl, val, col]) => (
                          <div
                            key={lbl}
                            className="px-2.5 py-1.5 rounded-lg border flex items-center justify-between text-[11px]"
                            style={{ background: "var(--surface-hi)", borderColor: "var(--outline-soft)" }}
                          >
                            <span className="flex items-center gap-1.5" style={{ color: "var(--text-sub)" }}>
                              <span className="w-2 h-2 rounded-full" style={{ background: col }} />
                              {lbl}
                            </span>
                            <span className="mono font-bold">{val}</span>
                          </div>
                        ))}
                      </div>
                    </div>

                    {/* Weight & Fitness Age — Structured 3-Tier Columns With Goal Progress Pods (Zero Horizontal Black Bands) */}
                    <div
                      style={staggerStyle(7)}
                      className={`col-span-4 carbon-card ${cardPad} grid grid-cols-2 gap-3.5 min-h-0 ${enterCls}`}
                    >
                      <div className="flex flex-col justify-between gap-2.5 pr-3 border-r" style={{ borderColor: "var(--outline)" }}>
                        <div className="flex items-center justify-between">
                          <span className="font-semibold text-[13.5px] flex items-center gap-1.5">
                            <Scale className="w-4 h-4" style={{ color: "var(--primary)" }} />
                            {metricTitle("weight", lang)}
                          </span>
                          <button
                            type="button"
                            onClick={() => {
                              setWeightInput(String(snapshot.bodyComposition.weightKg));
                              setGoalWeightInput(String(snapshot.bodyComposition.goalWeightKg ?? 75));
                              setShowWeightEditor((v) => !v);
                            }}
                            className="px-2.5 py-0.5 rounded-full text-[10.5px] font-bold cursor-pointer carbon-press"
                            style={{ background: "var(--primary)", color: "var(--on-primary)" }}
                          >
                            + {tr(lang, "记录", "Log")}
                          </button>
                        </div>

                        {showWeightEditor ? (
                          <div className="space-y-1.5 my-auto">
                            <input
                              type="number"
                              step="0.1"
                              value={weightInput}
                              onChange={(e) => setWeightInput(e.target.value)}
                              placeholder="kg"
                              className="w-full px-2 py-1.5 rounded-lg text-xs mono border"
                              style={{ background: "var(--bg-subpanel)", borderColor: "var(--outline)" }}
                            />
                            <button
                              type="button"
                              onClick={async () => {
                                const w = parseFloat(weightInput);
                                const g = parseFloat(goalWeightInput);
                                if (w > 25) {
                                  setSnapshot(await logWeight(w, isNaN(g) ? null : g));
                                  setShowWeightEditor(false);
                                  showToast(tr(lang, `体重已记录：${w.toFixed(1)} kg`, `Logged ${w.toFixed(1)} kg`));
                                }
                              }}
                              className="w-full py-1.5 rounded-lg text-xs font-semibold cursor-pointer carbon-press"
                              style={{ background: "var(--secondary)", color: "#082016" }}
                            >
                              {tr(lang, "保存", "Save")}
                            </button>
                          </div>
                        ) : (
                          <div
                            onClick={() => openMetricCockpit("weight", "#FF5541", "kg")}
                            className="cursor-pointer"
                          >
                            <div className="flex items-baseline gap-1.5">
                              <span className="mono text-[30px] font-bold leading-none">
                                {snapshot.bodyComposition.weightKg.toFixed(1)}
                              </span>
                              <span className="mono text-[12px]" style={{ color: "var(--text-sub)" }}>
                                kg
                              </span>
                            </div>
                            <div className="mono text-[11.5px] mt-1.5 font-medium" style={{ color: "var(--secondary)" }}>
                              {snapshot.bodyComposition.deltaKg >= 0 ? "+" : ""}
                              {snapshot.bodyComposition.deltaKg.toFixed(1)} kg · BMI {snapshot.bodyComposition.bmi.toFixed(1)}
                            </div>
                          </div>
                        )}

                        <div
                          onClick={() => openMetricCockpit("weight", "#FF5541", "kg")}
                          className="p-2.5 rounded-xl border flex flex-col gap-1.5 cursor-pointer"
                          style={{ background: "var(--surface-hi)", borderColor: "var(--outline-soft)" }}
                        >
                          <div className="flex justify-between text-[11px]">
                            <span style={{ color: "var(--text-sub)" }}>{tr(lang, "目标体重", "Goal")}</span>
                            <span className="mono font-bold">
                              {(snapshot.bodyComposition.goalWeightKg ?? 75).toFixed(1)} kg
                            </span>
                          </div>
                          <div className="h-1.5 rounded-full overflow-hidden" style={{ background: "var(--surface-highest)" }}>
                            <div
                              className="h-full bar-grow-x"
                              style={{
                                width: `${Math.min(
                                  100,
                                  Math.max(
                                    25,
                                    ((snapshot.bodyComposition.goalWeightKg ?? 75) /
                                      Math.max(1, snapshot.bodyComposition.weightKg)) *
                                      100
                                  )
                                )}%`,
                                background: "var(--primary)",
                              }}
                            />
                          </div>
                        </div>
                      </div>

                      <div
                        onClick={() => openMetricCockpit("fitnessAge", "#4EDEA3", "yrs")}
                        className="flex flex-col justify-between gap-2.5 pl-0.5 cursor-pointer"
                      >
                        <div className="flex items-center justify-between">
                          <span className="font-semibold text-[13.5px] truncate">{metricTitle("fitnessAge", lang)}</span>
                          <ExpandChartButton onClick={() => openMetricCockpit("fitnessAge", "#4EDEA3", "yrs")} />
                        </div>

                        <div>
                          <div className="flex items-baseline gap-1.5">
                            <span className="mono text-[30px] font-bold leading-none" style={{ color: "var(--secondary)" }}>
                              {snapshot.fitnessAge.fitnessAge.toFixed(1)}
                            </span>
                            <span className="text-[12px]" style={{ color: "var(--text-sub)" }}>
                              {tr(lang, "岁", "yrs")}
                            </span>
                          </div>
                          <div className="text-[11.5px] mt-1.5 font-medium" style={{ color: "var(--secondary)" }}>
                            {snapshot.fitnessAge.fitnessAge <= snapshot.fitnessAge.chronologicalAge
                              ? tr(
                                  lang,
                                  `比实际年轻 ${(snapshot.fitnessAge.chronologicalAge - snapshot.fitnessAge.fitnessAge).toFixed(1)} 岁`,
                                  `${(snapshot.fitnessAge.chronologicalAge - snapshot.fitnessAge.fitnessAge).toFixed(1)} yrs younger`
                                )
                              : `${tr(lang, "实际", "Actual")} ${snapshot.fitnessAge.chronologicalAge}`}
                          </div>
                        </div>

                        <div
                          className="p-2.5 rounded-xl border flex flex-col gap-1.5"
                          style={{ background: "var(--surface-hi)", borderColor: "var(--outline-soft)" }}
                        >
                          <div className="flex justify-between text-[11px]">
                            <span style={{ color: "var(--text-sub)" }}>{tr(lang, "理想目标", "Achievable")}</span>
                            <span className="mono font-bold" style={{ color: "var(--primary)" }}>
                              {snapshot.fitnessAge.achievableAge.toFixed(1)} {tr(lang, "岁", "y")}
                            </span>
                          </div>
                          <div className="h-1.5 rounded-full overflow-hidden" style={{ background: "var(--surface-highest)" }}>
                            <div
                              className="h-full bar-grow-x"
                              style={{ width: "74%", background: "var(--secondary)" }}
                            />
                          </div>
                        </div>
                      </div>
                    </div>

                    {/* SpO2 & Hydration — Full-Height Metric Pods + Structured Hydration Card */}
                    <div
                      style={staggerStyle(7)}
                      className={`col-span-3 carbon-card ${cardPad} flex flex-col justify-between gap-2.5 min-h-0 ${enterCls}`}
                    >
                      <div className="flex items-center justify-between shrink-0">
                        <span className="font-semibold text-[13.5px]">{tr(lang, "血氧与饮水", "SpO2 & Water")}</span>
                        <div className="flex items-center gap-1.5">
                          <button
                            type="button"
                            onClick={async () => {
                              setSnapshot(await updateHydration(250));
                              showToast(tr(lang, "已补充 +250 ml 饮水", "+250 ml hydration logged"));
                            }}
                            className="px-2.5 py-0.5 rounded-full text-[10.5px] mono font-semibold border cursor-pointer carbon-press"
                            style={{
                              background: "rgba(78,222,163,0.14)",
                              borderColor: "rgba(78,222,163,0.35)",
                              color: "var(--secondary)",
                            }}
                          >
                            +250 ml
                          </button>
                          <ExpandChartButton onClick={() => openMetricCockpit("spo2", "#4EDEA3", "%")} />
                        </div>
                      </div>

                      <div className="flex-1 min-h-0 grid grid-cols-2 gap-2.5">
                        <div
                          onClick={() => openMetricCockpit("spo2", "#4EDEA3", "%")}
                          className="p-3 rounded-xl border flex flex-col justify-between cursor-pointer"
                          style={{ background: "var(--surface-hi)", borderColor: "var(--outline-soft)" }}
                        >
                          <div className="text-[11px]" style={{ color: "var(--text-sub)" }}>
                            {tr(lang, "平均血氧", "Avg SpO2")}
                          </div>
                          <div>
                            <div className="mono text-[25px] font-bold leading-none" style={{ color: "var(--secondary)" }}>
                              {snapshot.spo2Respiration.averageSpo2}%
                            </div>
                            <div className="mono text-[10.5px] mt-1" style={{ color: "var(--text-muted)" }}>
                              {tr(lang, `最低 ${snapshot.spo2Respiration.lowestSpo2}%`, `Min ${snapshot.spo2Respiration.lowestSpo2}%`)}
                            </div>
                          </div>
                        </div>
                        <div
                          onClick={() => openMetricCockpit("spo2", "#4EDEA3", "%")}
                          className="p-3 rounded-xl border flex flex-col justify-between cursor-pointer"
                          style={{ background: "var(--surface-hi)", borderColor: "var(--outline-soft)" }}
                        >
                          <div className="text-[11px]" style={{ color: "var(--text-sub)" }}>
                            {tr(lang, "睡眠呼吸", "Sleep Resp")}
                          </div>
                          <div>
                            <div className="mono text-[25px] font-bold leading-none" style={{ color: "var(--sleep)" }}>
                              {snapshot.spo2Respiration.sleepRespiration.toFixed(1)}
                            </div>
                            <div className="mono text-[10.5px] mt-1" style={{ color: "var(--text-muted)" }}>
                              {tr(lang, `日间 ${snapshot.spo2Respiration.wakingRespiration.toFixed(1)}`, `Day ${snapshot.spo2Respiration.wakingRespiration.toFixed(1)}`)}
                            </div>
                          </div>
                        </div>
                      </div>

                      <div
                        onClick={() => openMetricCockpit("hydration", "#4EDEA3", "ml")}
                        className="p-2.5 rounded-xl border shrink-0 cursor-pointer"
                        style={{ background: "var(--surface-hi)", borderColor: "var(--outline-soft)" }}
                      >
                        <div className="flex justify-between text-[11px] mb-1.5">
                          <span style={{ color: "var(--text-sub)" }}>{tr(lang, "今日饮水", "Hydration")}</span>
                          <span className="mono font-bold">
                            {snapshot.hydration.intakeMl} / {snapshot.hydration.goalMl} ml
                          </span>
                        </div>
                        <div className="h-2 rounded-full overflow-hidden" style={{ background: "var(--surface-highest)" }}>
                          <div
                            className="h-full transition-all duration-300 bar-grow-x"
                            style={{
                              width: `${Math.min(100, (snapshot.hydration.intakeMl / Math.max(1, snapshot.hydration.goalMl)) * 100)}%`,
                              background: "var(--secondary)",
                            }}
                          />
                        </div>
                      </div>
                    </div>
                  </section>
                </div>
              </main>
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
                      placeholder={tr(lang, "搜索运动名称或日期…", "Filter workouts…")}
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
                            {act.metrics.slice(0, 3).map((m) => (
                              <div key={m.id}>
                                <div className="text-[10px]" style={{ color: "var(--text-sub)" }}>
                                  {localizeText(m.label, lang)}
                                </div>
                                <div
                                  className="mono font-bold truncate"
                                  style={{
                                    color:
                                      m.accent === "primary"
                                        ? "var(--primary)"
                                        : m.accent === "secondary"
                                        ? "var(--secondary)"
                                        : m.accent === "tertiary"
                                        ? "var(--tertiary)"
                                        : m.accent === "hr"
                                        ? "var(--hr)"
                                        : "var(--text-main)",
                                  }}
                                >
                                  {localizeText(m.value, lang)}
                                </div>
                              </div>
                            ))}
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
                              {selectedActivity.benefitBadge}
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

                      {/* 4 Domain-Specific Hero KPI Cards (Precision Single-Line Scale) */}
                      {selectedActivity.category === "strength" ? (
                        <div className="grid grid-cols-4 gap-3.5 shrink-0">
                          <div className={`carbon-card px-3.5 py-2.5 ${enterCls}`} style={staggerStyle(0)}>
                            <div className="text-[11px]" style={{ color: "var(--text-sub)" }}>
                              {tr(lang, "有效动作组数", "Active Sets")}
                            </div>
                            <div className="mono text-[20px] font-bold mt-0.5 whitespace-nowrap" style={{ color: "var(--primary)" }}>
                              {selectedActivity.totalSets}
                            </div>
                          </div>
                          <div className={`carbon-card px-3.5 py-2.5 ${enterCls}`} style={staggerStyle(1)}>
                            <div className="text-[11px]" style={{ color: "var(--text-sub)" }}>
                              {tr(lang, "累计次数", "Total Reps")}
                            </div>
                            <div className="mono text-[20px] font-bold mt-0.5 whitespace-nowrap" style={{ color: "var(--secondary)" }}>
                              {selectedActivity.totalReps}
                            </div>
                          </div>
                          <div className={`carbon-card px-3.5 py-2.5 ${enterCls}`} style={staggerStyle(2)}>
                            <div className="text-[11px]" style={{ color: "var(--text-sub)" }}>
                              {tr(lang, "抗阻总容量", "Total Volume")}
                            </div>
                            <div className="mono text-[20px] font-bold mt-0.5 whitespace-nowrap" style={{ color: "var(--tertiary)" }}>
                              {Math.round(selectedActivity.totalVolumeKg).toLocaleString()} kg
                            </div>
                          </div>
                          <div className={`carbon-card px-3.5 py-2.5 ${enterCls}`} style={staggerStyle(3)}>
                            <div className="text-[11px]" style={{ color: "var(--text-sub)" }}>
                              {tr(lang, "净做功 / 总时长", "Work / Total Time")}
                            </div>
                            <div className="mono text-[20px] font-bold mt-0.5 whitespace-nowrap">
                              {selectedActivity.workDurationText}{" "}
                              <span className="text-[11px] font-normal" style={{ color: "var(--text-sub)" }}>
                                / {selectedActivity.durationText}
                              </span>
                            </div>
                          </div>
                        </div>
                      ) : (
                        <div className="grid grid-cols-4 gap-3.5 shrink-0">
                          <div className={`carbon-card px-3.5 py-2.5 ${enterCls}`} style={staggerStyle(0)}>
                            <div className="text-[11px]" style={{ color: "var(--text-sub)" }}>
                              {tr(lang, "运动距离", "Distance")}
                            </div>
                            <div className="mono text-[20px] font-bold mt-0.5 whitespace-nowrap">
                              {selectedActivity.distanceKm.toFixed(2)} km
                            </div>
                          </div>
                          <div className={`carbon-card px-3.5 py-2.5 ${enterCls}`} style={staggerStyle(1)}>
                            <div className="text-[11px]" style={{ color: "var(--text-sub)" }}>
                              {tr(lang, "平均配速", "Avg Pace")}
                            </div>
                            <div className="mono text-[20px] font-bold mt-0.5 whitespace-nowrap" style={{ color: "var(--secondary)" }}>
                              {selectedActivity.avgPaceText}
                            </div>
                          </div>
                          <div className={`carbon-card px-3.5 py-2.5 ${enterCls}`} style={staggerStyle(2)}>
                            <div className="text-[11px]" style={{ color: "var(--text-sub)" }}>
                              {tr(lang, "腕部功率 / 步频", "Power / Cadence")}
                            </div>
                            <div className="mono text-[20px] font-bold mt-0.5 whitespace-nowrap" style={{ color: "var(--primary)" }}>
                              {selectedActivity.avgPowerW > 0
                                ? `${selectedActivity.avgPowerW} W`
                                : `${selectedActivity.cadenceSpm} spm`}
                            </div>
                          </div>
                          <div className={`carbon-card px-3.5 py-2.5 ${enterCls}`} style={staggerStyle(3)}>
                            <div className="text-[11px]" style={{ color: "var(--text-sub)" }}>
                              {tr(lang, "平均 / 峰值心率", "Avg / Max HR")}
                            </div>
                            <div className="mono text-[20px] font-bold mt-0.5 whitespace-nowrap" style={{ color: "var(--hr)" }}>
                              {selectedActivity.avgHr}{" "}
                              <span className="text-[11px] font-normal" style={{ color: "var(--text-sub)" }}>
                                / {selectedActivity.maxHr} bpm
                              </span>
                            </div>
                          </div>
                        </div>
                      )}

                      {/* Body Split Strictly Bounded to Viewport Height (Left & Right Match Height; Excess Items Scroll Internally) */}
                      {selectedActivity.category === "strength" ? (
                        <div className="flex-1 min-h-0 grid grid-cols-12 gap-5 overflow-hidden">
                          <div className={`col-span-6 h-full min-h-0 overflow-hidden ${enterCls}`} style={staggerStyle(4)}>
                            <AnatomicalMuscleHeatmapCard
                              activations={selectedActivity.muscleActivations}
                              totalVolumeKg={selectedActivity.totalVolumeKg}
                              lang={lang}
                            />
                          </div>

                          <div
                            style={staggerStyle(5)}
                            className={`col-span-6 h-full min-h-0 carbon-card p-5 flex flex-col justify-between gap-3.5 overflow-hidden ${enterCls}`}
                          >
                            <div className="flex items-center justify-between shrink-0">
                              <span className="font-semibold text-sm">
                                {tr(lang, "动作识别与单组负重编辑", "Recognized Exercise Sets")}
                              </span>
                              <span className="mono text-xs" style={{ color: "var(--text-sub)" }}>
                                {selectedActivity.strengthSets.length} {tr(lang, "组记录", "sets")}
                              </span>
                            </div>

                            {/* Internal Scroll Handles 37+ or 100+ Sets Gracefully */}
                            <div className="flex-1 min-h-0 overflow-y-auto space-y-2 pr-1">
                              {selectedActivity.strengthSets.map((s) => {
                                const isEditing =
                                  editingSet?.activityId === selectedActivity.id && editingSet.set.id === s.id;
                                return (
                                  <div
                                    key={s.id}
                                    onClick={() =>
                                      !isEditing &&
                                      setEditingSet({ activityId: selectedActivity.id, set: { ...s } })
                                    }
                                    className="p-3 rounded-xl border cursor-pointer carbon-press"
                                    style={{
                                      background: isEditing ? "var(--surface-hi)" : "var(--bg-subpanel)",
                                      borderColor: isEditing ? "var(--primary)" : "var(--outline-soft)",
                                    }}
                                  >
                                    {isEditing && editingSet ? (
                                      <div
                                        className="flex items-center justify-between gap-2"
                                        onClick={(e) => e.stopPropagation()}
                                      >
                                        <span className="text-xs font-semibold">
                                          {localizeText(s.exerciseName, lang)}
                                        </span>
                                        <div className="flex items-center gap-1.5">
                                          <input
                                            type="number"
                                            step="0.5"
                                            value={editingSet.set.weightKg}
                                            onChange={(e) =>
                                              setEditingSet({
                                                ...editingSet,
                                                set: {
                                                  ...editingSet.set,
                                                  weightKg: parseFloat(e.target.value) || 0,
                                                },
                                              })
                                            }
                                            className="w-20 px-2 py-1 rounded text-xs mono border"
                                            style={{ background: "var(--surface)", borderColor: "var(--outline)" }}
                                          />
                                          <span className="text-xs mono">kg ×</span>
                                          <input
                                            type="number"
                                            value={editingSet.set.repsCount}
                                            onChange={(e) =>
                                              setEditingSet({
                                                ...editingSet,
                                                set: {
                                                  ...editingSet.set,
                                                  repsCount: parseInt(e.target.value, 10) || 1,
                                                },
                                              })
                                            }
                                            className="w-14 px-2 py-1 rounded text-xs mono border"
                                            style={{ background: "var(--surface)", borderColor: "var(--outline)" }}
                                          />
                                          <button
                                            type="button"
                                            onClick={async () => {
                                              const next = await updateStrengthSet(
                                                selectedActivity.id,
                                                s.id,
                                                editingSet.set.weightKg,
                                                editingSet.set.repsCount
                                              );
                                              setSnapshot(next);
                                              setEditingSet(null);
                                              showToast(tr(lang, "组负重与热力图已同步更新", "Set weight & muscle map updated"));
                                            }}
                                            className="px-2.5 py-1 rounded text-xs font-semibold cursor-pointer carbon-press"
                                            style={{ background: "var(--primary)", color: "var(--on-primary)" }}
                                          >
                                            ✓
                                          </button>
                                        </div>
                                      </div>
                                    ) : (
                                      <div className="flex items-center justify-between">
                                        <div className="flex items-center gap-3">
                                          <span
                                            className="mono text-xs px-2 py-1 rounded font-bold"
                                            style={{ background: "rgba(255,85,65,0.16)", color: "var(--primary)" }}
                                          >
                                            {s.setNumberText}
                                          </span>
                                          <div>
                                            <div className="text-sm font-semibold">
                                              {localizeText(s.exerciseName, lang)}{" "}
                                              <span
                                                className="text-[11px] mono ml-1"
                                                style={{ color: "var(--secondary)" }}
                                              >
                                                {s.confidenceText}
                                              </span>
                                            </div>
                                            <div className="text-[11px] mono" style={{ color: "var(--text-sub)" }}>
                                              {tr(
                                                lang,
                                                `做功 ${s.workSeconds}s · 休息 ${s.restSeconds}s`,
                                                `Work ${s.workSeconds}s · Rest ${s.restSeconds}s`
                                              )}
                                            </div>
                                          </div>
                                        </div>
                                        <div className="text-right mono">
                                          <div className="text-sm font-bold" style={{ color: "var(--tertiary)" }}>
                                            {s.weightKg.toFixed(1)} kg × {s.repsCount}
                                          </div>
                                          <div className="text-[10.5px]" style={{ color: "var(--text-sub)" }}>
                                            {Math.round(s.weightKg * s.repsCount)} kg ✎
                                          </div>
                                        </div>
                                      </div>
                                    )}
                                  </div>
                                );
                              })}
                            </div>

                            <div className="pt-2.5 border-t shrink-0 space-y-3" style={{ borderColor: "var(--outline-soft)" }}>
                              <div className="flex items-center justify-between text-xs">
                                <span className="font-medium" style={{ color: "var(--text-sub)" }}>
                                  {tr(
                                    lang,
                                    `心率曲线与区间分布 (均值 ${selectedActivity.avgHr} · 峰值 ${selectedActivity.maxHr} bpm)`,
                                    `Heart Rate Stream & Zones (Avg ${selectedActivity.avgHr} · Peak ${selectedActivity.maxHr} bpm)`
                                  )}
                                </span>
                                {selectedActivity.hrSeries.length >= 2 && (
                                  <ExpandChartButton
                                    onClick={() =>
                                      setLandscapeSpec({
                                        title: `${localizeText(selectedActivity.title, lang)} · ${tr(lang, "心率曲线", "Heart Rate")}`,
                                        subtitle: `${selectedActivity.isoDate} · ${selectedActivity.durationText} · ${selectedActivity.hrSeries.length} ${tr(lang, "采样点", "samples")}`,
                                        accentColor: "#FF8A78",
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
                                  />
                                )}
                              </div>

                              {selectedActivity.hrSeries.length >= 2 && (
                                <div className="h-[122px]">
                                  <InteractiveTelemetryChart
                                    series={selectedActivity.hrSeries}
                                    labels={buildActivityElapsedLabels(
                                      selectedActivity.hrSeries.length,
                                      selectedActivity.durationSeconds
                                    )}
                                    xAxisTickOverride={buildExactGarminElapsedTicks(
                                      selectedActivity.durationSeconds,
                                      5
                                    )}
                                    color="#FF8A78"
                                    unit="bpm"
                                    averageValue={selectedActivity.avgHr > 0 ? selectedActivity.avgHr : undefined}
                                    meanPrefix={tr(lang, "均值", "Avg")}
                                    height={122}
                                    fillContainer={true}
                                    yTickCount={3}
                                    xTickCount={5}
                                    maxPlottedDots={10}
                                  />
                                </div>
                              )}

                              <div
                                className="h-2 rounded-full overflow-hidden flex bar-grow-x"
                                style={{ background: "var(--surface-highest)" }}
                              >
                                {selectedActivity.hrZones.map((z) => (
                                  <div
                                    key={z.zoneLabel}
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
                                ))}
                              </div>
                            </div>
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
                                      <span>{tr(lang, "多通道流式遥测曲线", "Multi-Channel Telemetry Stream")}</span>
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
                                                color: active ? "var(--secondary)" : "var(--text-sub)",
                                              }}
                                            >
                                              {active &&
                                                renderSlidingPill("overlayChannelPill", "absolute inset-0 rounded-lg", {
                                                  background: "var(--surface-hi)",
                                                })}
                                              <span className="relative z-10">{lbl}</span>
                                            </button>
                                          );
                                        })}
                                      </div>
                                    )}

                                    <ExpandChartButton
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
                                  <span className="font-semibold text-sm">
                                    {tr(lang, "GPS 双着色赛道轨迹", "Dual-Colored GPS Track")}
                                  </span>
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
                                  <GpsRouteCanvas points={selectedActivity.routePoints} colorMode={routeColorMode} />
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
                                          <div
                                            className="h-full bar-grow-x"
                                            style={{ width: `${Math.max(4, z.fraction * 100)}%`, background: zCol }}
                                          />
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
                        <HrvCorridorChart points={snapshot.hrv.dailyPoints} fillContainer={true} />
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
                          VO2 Max {snapshot.performance.vo2Max.toFixed(1)}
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
                          const pct = Math.max(14, (w.distanceKm / maxKm) * 100);
                          const isLast = idx === snapshot.weeklyVolumes.length - 1;
                          return (
                            <div key={w.label} className="flex-1 flex flex-col items-center gap-1 h-full justify-end">
                              <span
                                className="mono text-[10px] font-medium"
                                style={{ color: isLast ? "var(--primary)" : "var(--text-sub)" }}
                              >
                                {w.distanceKm.toFixed(0)}k
                              </span>
                              <div className="w-full max-w-[26px] flex-1 flex items-end">
                                <div
                                  className="w-full rounded-t-md bar-grow-y"
                                  style={{
                                    height: `${pct}%`,
                                    background: isLast
                                      ? "linear-gradient(180deg, #FF7B6B 0%, rgba(255,85,65,0.42) 100%)"
                                      : "linear-gradient(180deg, #4EDEA3 0%, rgba(78,222,163,0.28) 100%)",
                                    borderTop: isLast ? "1.5px solid #FF9E90" : "1.5px solid #8BF3C8",
                                  }}
                                />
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
                                background: trendYear === yr ? "var(--surface-hi)" : "transparent",
                                borderColor: trendYear === yr ? "var(--secondary)" : "var(--outline)",
                              }}
                            >
                              {yr}
                            </button>
                          ))}
                        <ExpandChartButton
                          onClick={() => openMetricCockpit(trendMetric, "#FF5541", trendDataset?.unit || "")}
                        />
                      </div>
                    </div>

                    {trendDataset && (
                      <>
                        <div className="flex-1 min-h-0">
                          <InteractiveTelemetryChart
                            series={trendDataset.points.map((p) => p.primaryValue)}
                            secondarySeries={
                              trendDataset.points.some((p) => p.secondaryValue != null)
                                ? trendDataset.points.map((p) => p.secondaryValue ?? p.primaryValue)
                                : undefined
                            }
                            labels={trendDataset.points.map((p) => p.dateLabel)}
                            color="#FF5541"
                            secondaryColor="#4EDEA3"
                            unit={trendDataset.unit}
                            primaryLegend={localizeText(trendDataset.primaryLegend, lang)}
                            secondaryLegend={
                              trendDataset.secondaryLegend
                                ? localizeText(trendDataset.secondaryLegend, lang)
                                : undefined
                            }
                            meanPrefix={tr(lang, "均值", "Avg")}
                            height={190}
                            fillContainer={true}
                            yTickCount={5}
                            xTickCount={7}
                          />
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
                        ["prs", tr(lang, "个人纪录", "Records"), Trophy],
                        ["workouts", tr(lang, "训练课表", "Workouts"), Dumbbell],
                        ["calendar", tr(lang, "训练日历", "Calendar"), Calendar],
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

                {/* SUB-TAB 3: FULL 7-COLUMN DESKTOP MONTHLY TRAINING CALENDAR (CLEAN HEADER + ENRICHED CELLS) */}
                {hubSubTab === "calendar" && (() => {
                  const totalRunKm = snapshot.calendarEntries
                    .filter((c) => c.kind === "run")
                    .reduce((acc, c) => acc + c.distanceKm, 0);
                  const totalMins = snapshot.calendarEntries.reduce((acc, c) => acc + c.durationMinutes, 0);
                  const totalHoursText =
                    totalMins >= 60
                      ? `${Math.floor(totalMins / 60)}h ${totalMins % 60}m`
                      : `${totalMins}m`;
                  const curMonth = new Date().getMonth() + 1;

                  return (
                    <div
                      style={staggerStyle(0)}
                      className={`flex-1 min-h-0 carbon-card ${cardPad} flex flex-col gap-3 ${enterCls}`}
                    >
                      <div className="flex items-center justify-between shrink-0">
                        <h3 className="font-semibold text-[15px]">
                          {tr(lang, `${curMonth}月训练日历`, "Monthly Calendar")}
                        </h3>
                        <div className="flex gap-4 mono text-[13px]">
                          <div className="px-3 py-1 rounded-lg border" style={{ background: "var(--surface-hi)", borderColor: "var(--outline-soft)" }}>
                            <span className="text-[11px] mr-1.5" style={{ color: "var(--text-sub)" }}>
                              {tr(lang, "跑步", "Run")}
                            </span>
                            <strong style={{ color: "var(--secondary)" }}>{totalRunKm.toFixed(1)} km</strong>
                          </div>
                          <div className="px-3 py-1 rounded-lg border" style={{ background: "var(--surface-hi)", borderColor: "var(--outline-soft)" }}>
                            <span className="text-[11px] mr-1.5" style={{ color: "var(--text-sub)" }}>
                              {tr(lang, "总时长", "Time")}
                            </span>
                            <strong style={{ color: "var(--primary)" }}>{totalHoursText}</strong>
                          </div>
                        </div>
                      </div>

                      {/* 7 Weekday Headers */}
                      <div
                        className="grid grid-cols-7 gap-2 text-xs font-semibold px-1 shrink-0"
                        style={{ color: "var(--text-sub)" }}
                      >
                        {[
                          tr(lang, "周一", "Mon"),
                          tr(lang, "周二", "Tue"),
                          tr(lang, "周三", "Wed"),
                          tr(lang, "周四", "Thu"),
                          tr(lang, "周五", "Fri"),
                          tr(lang, "周六", "Sat"),
                          tr(lang, "周日", "Sun"),
                        ].map((wd) => (
                          <div key={wd}>{wd}</div>
                        ))}
                      </div>

                      {/* 35-Cell Full-Viewport Calendar Matrix — Rich Single-Entry Cards & Live Today Biometric Cell */}
                      <div className="flex-1 min-h-0 grid grid-cols-7 grid-rows-5 gap-2">
                        {calendarGridDays.map((cell) => {
                          const dayMinutes = cell.entries.reduce((acc, e) => acc + e.durationMinutes, 0);
                          const isSingleEntry = cell.entries.length === 1;
                          return (
                            <div
                              key={cell.iso}
                              className="p-2.5 rounded-xl border flex flex-col justify-between gap-1.5 min-h-0 overflow-hidden"
                              style={{
                                background: cell.isToday ? "rgba(255,85,65,0.07)" : "var(--bg-subpanel)",
                                borderColor: cell.isToday ? "var(--primary)" : "var(--outline-soft)",
                                opacity: cell.inCurrentMonth ? 1 : 0.42,
                              }}
                            >
                              <div className="flex items-center justify-between text-xs mono shrink-0">
                                <span
                                  className={`font-bold text-[13px] ${
                                    cell.isToday ? "px-2 py-0.5 rounded-md text-[11.5px]" : ""
                                  }`}
                                  style={
                                    cell.isToday
                                      ? { background: "var(--primary)", color: "var(--on-primary)" }
                                      : { color: cell.entries.length > 0 ? "var(--text-main)" : "var(--text-muted)" }
                                  }
                                >
                                  {cell.isToday ? `${cell.dayNumber} · ${tr(lang, "今日", "Today")}` : cell.dayNumber}
                                </span>
                                {dayMinutes > 0 && (
                                  <span className="text-[10.5px]" style={{ color: "var(--secondary)" }}>
                                    {dayMinutes}m
                                  </span>
                                )}
                              </div>

                              {cell.entries.length > 0 ? (
                                <div className="flex-1 min-h-0 overflow-y-auto flex flex-col gap-1">
                                  {cell.entries.map((ce) => {
                                    const rawActId = ce.id.startsWith("cal-") ? ce.id.slice(4) : ce.id;
                                    const matchedAct = snapshot.activities.find((a) => a.id === rawActId);
                                    return (
                                      <div
                                        key={ce.id}
                                        onClick={() => {
                                          if (matchedAct) {
                                            setActivityFilter("all");
                                            setSelectedActivityId(matchedAct.id);
                                            setActiveTab("activities");
                                          }
                                        }}
                                        className={`${
                                          isSingleEntry ? "flex-1 flex flex-col justify-between px-2.5 py-2" : "px-2 py-1"
                                        } rounded-lg border ${matchedAct ? "cursor-pointer carbon-press hover:brightness-110" : ""}`}
                                        style={{
                                          background:
                                            ce.kind === "planned"
                                              ? "rgba(78,222,163,0.13)"
                                              : ce.kind === "strength"
                                              ? "rgba(255,185,95,0.13)"
                                              : "rgba(255,85,65,0.14)",
                                          borderColor:
                                            ce.kind === "planned"
                                              ? "rgba(78,222,163,0.38)"
                                              : ce.kind === "strength"
                                              ? "rgba(255,185,95,0.38)"
                                              : "rgba(255,85,65,0.38)",
                                        }}
                                      >
                                        <div
                                          className={`font-semibold truncate ${
                                            isSingleEntry ? "text-[12.5px]" : "text-[11px]"
                                          }`}
                                        >
                                          {localizeText(ce.title, lang)}
                                        </div>
                                        <div
                                          className={`mono truncate ${
                                            isSingleEntry ? "text-[11.5px] font-medium" : "text-[10px]"
                                          }`}
                                          style={{ color: isSingleEntry ? "var(--secondary)" : "var(--text-sub)" }}
                                        >
                                          {localizeText(ce.metricText, lang)}
                                        </div>
                                      </div>
                                    );
                                  })}
                                </div>
                              ) : cell.isToday ? (
                                /* Today Live Status Card (Eliminates Empty Red-Bordered Today Box!) */
                                <div
                                  onClick={() => setActiveTab("today")}
                                  className="flex-1 rounded-lg p-2 border flex flex-col justify-between cursor-pointer carbon-press"
                                  style={{
                                    background: "rgba(255,255,255,0.03)",
                                    borderColor: "rgba(255,85,65,0.28)",
                                  }}
                                >
                                  <div className="flex items-center justify-between text-[11px]">
                                    <span style={{ color: "var(--text-sub)" }}>{tr(lang, "步数", "Steps")}</span>
                                    <span className="mono font-bold">
                                      {snapshot.steps.totalSteps.toLocaleString()}
                                    </span>
                                  </div>
                                  <div className="h-1.5 rounded-full overflow-hidden" style={{ background: "var(--surface-highest)" }}>
                                    <div
                                      className="h-full bar-grow-x"
                                      style={{
                                        width: `${Math.min(100, Math.max(8, (snapshot.steps.totalSteps / Math.max(1, snapshot.steps.dailyGoal)) * 100))}%`,
                                        background: "var(--primary)",
                                      }}
                                    />
                                  </div>
                                  <div className="flex justify-between mono text-[10.5px]" style={{ color: "var(--secondary)" }}>
                                    <span>{tr(lang, `准备度 ${snapshot.readiness.score}`, `Rdy ${snapshot.readiness.score}`)}</span>
                                    <span>{tr(lang, `电量 ${snapshot.bodyBattery.currentScore}`, `BB ${snapshot.bodyBattery.currentScore}`)}</span>
                                  </div>
                                </div>
                              ) : (
                                <div className="flex-1" />
                              )}
                            </div>
                          );
                        })}
                      </div>
                    </div>
                  );
                })()}
              </main>
            )}
          </div>
        </div>
        </div>

        {/* Symmetric Animated Modals (`AnimatePresence`) */}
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

        <AnimatePresence>
          {showAccountModal && (
            <GarminAccountModal
              key="settings-modal"
              snapshot={snapshot}
              langMode={langMode}
              resolvedLang={lang}
              appearanceMode={appearanceMode}
              designPrefs={designPrefs}
              isDarkResolved={isDarkResolved}
              reducedMotion={reducedMotion}
              ssoStatus={ssoStatus}
              ssoError={ssoError}
              authOverlayActive={authOverlayPhase.kind !== "idle"}
              initialSection={settingsInitialSection}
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
              onSnapshotUpdated={(next) => setSnapshot(next)}
              onClose={() => setShowAccountModal(false)}
            />
          )}
        </AnimatePresence>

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
