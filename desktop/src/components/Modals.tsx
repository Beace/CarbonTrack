import React, { useEffect, useRef, useState } from "react";
import { Bot, Check, Cloud, Eye, EyeOff, FolderOpen, Globe, HardDrive, KeyRound, Loader2, LogOut, Maximize, Minimize, Palette, ShieldCheck, Sliders, Ticket, UserCheck, X } from "lucide-react";
import { LayoutGroup, motion } from "motion/react";
import { getCurrentWindow } from "@tauri-apps/api/window";
import {
  AgentConfig,
  AgentStorageStatus,
  AppearanceMode,
  DesignPreferences,
  GarminRegion,
  HomeMetricKind,
  LandscapeChartSpec,
  LanguageMode,
  MetricTimeRange,
  MetricTrendDataset,
  ResolvedLanguage,
  TelemetrySnapshot,
} from "../types";
import { localizeText, metricTitle, tr } from "../i18n";
import {
  connectWithApiKey,
  connectWithBearer,
  connectWithTicket,
  disconnectGarmin,
  getMetricTrend,
  isTauriRuntime,
  openAgentStorageFolder,
  openGarminSsoWindow,
  saveAgentConfig,
  syncTelemetry,
  testAgentConnection,
} from "../api";
import { InteractiveTelemetryChart } from "./TelemetryCharts";

const RANGES: MetricTimeRange[] = ["1D", "7D", "1M", "3M", "6M", "1Y"];
const YEARS: number[] = [2026, 2025, 2024, 2023, 2022];

const MODAL_SPRING = {
  duration: 0.22,
  ease: [0.23, 1, 0.32, 1] as const,
};

const MODAL_EXIT = {
  duration: 0.16,
  ease: [0.23, 1, 0.32, 1] as const,
};

const PILL_SPRING = {
  type: "spring" as const,
  bounce: 0.08,
  duration: 0.28,
};

export function LandscapeChartCockpitModal({
  spec,
  lang,
  reducedMotion = false,
  onClose,
}: {
  spec: LandscapeChartSpec;
  lang: ResolvedLanguage;
  reducedMotion?: boolean;
  onClose: () => void;
}) {
  const [range, setRange] = useState<MetricTimeRange>(spec.initialRange ?? "7D");
  const [selectedYear, setSelectedYear] = useState<number | null>(spec.initialYear ?? null);
  const [dataset, setDataset] = useState<MetricTrendDataset | null>(spec.initialDataset ?? null);
  const [lockedIndex, setLockedIndex] = useState<number | null>(spec.initialLockedIndex ?? null);
  const [showSecondaryHr, setShowSecondaryHr] = useState<boolean>(false);
  const [loading, setLoading] = useState(false);
  const [isNativeFullscreen, setIsNativeFullscreen] = useState(false);
  const reqIdRef = useRef(0);
  const consumedInitialRef = useRef(false);

  const handleLockedChange = (next: number | null) => {
    setLockedIndex(next);
    spec.onSyncLockedIndex?.(next);
  };

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (e.key === "Escape") onClose();
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [onClose]);

  useEffect(() => {
    if (!spec.metricKind) return;
    // Skip redundant initial fetch when inheriting an already-loaded dataset for the same range/year
    if (
      !consumedInitialRef.current &&
      spec.initialDataset &&
      spec.initialRange === range &&
      (spec.initialYear ?? null) === (range === "1Y" ? selectedYear : null)
    ) {
      consumedInitialRef.current = true;
      setDataset(spec.initialDataset);
      return;
    }
    consumedInitialRef.current = true;
    const reqId = ++reqIdRef.current;
    setLoading(true);
    getMetricTrend(spec.metricKind, range, range === "1Y" ? selectedYear : null)
      .then((ds) => {
        if (reqId === reqIdRef.current) {
          setDataset(ds);
          setLockedIndex(null);
          spec.onSyncLockedIndex?.(null);
        }
      })
      .finally(() => {
        if (reqId === reqIdRef.current) setLoading(false);
      });
  }, [spec.metricKind, range, selectedYear]);

  const toggleWindowFullscreen = async () => {
    if (!isTauriRuntime()) return;
    const win = getCurrentWindow();
    const cur = await win.isFullscreen();
    await win.setFullscreen(!cur);
    setIsNativeFullscreen(!cur);
  };

  const isHeartRateMultiDay = spec.metricKind === "heartRate" && range !== "1D";
  const series = spec.customSeries
    ? spec.customSeries.primary
    : dataset?.points.map((p) => p.primaryValue) ?? [];
  const missingMask = spec.customSeries
    ? undefined
    : dataset?.points.map((p) => Boolean(p.isMissing));
  const hasDatasetSecondary = Boolean(dataset?.points.some((p) => p.secondaryValue != null && !p.isMissing));
  const secSeries = spec.customSeries
    ? spec.customSeries.secondary
    : hasDatasetSecondary && (!isHeartRateMultiDay || showSecondaryHr)
    ? dataset!.points.map((p) => p.secondaryValue ?? p.primaryValue)
    : undefined;
  const labels = spec.customSeries
    ? spec.customSeries.labels
    : dataset?.points.map((p) => p.dateLabel) ?? [];

  const validDays = dataset?.validDays ?? dataset?.points.filter((p) => !p.isMissing).length ?? 0;
  const totalDays = dataset?.totalDays ?? dataset?.points.length ?? 0;
  const lockedPoint =
    !spec.customSeries &&
    dataset &&
    lockedIndex !== null &&
    dataset.points[lockedIndex] &&
    !dataset.points[lockedIndex].isMissing
      ? dataset.points[lockedIndex]
      : null;

  const skipInitial = typeof document !== "undefined" && document.hidden;

  return (
    <motion.div
      initial={skipInitial ? false : { opacity: 0 }}
      animate={{ opacity: 1, transition: { duration: skipInitial ? 0 : 0.18 } }}
      exit={skipInitial ? undefined : { opacity: 0, transition: { duration: 0.14 } }}
      className="fixed inset-0 z-50 apple-modal-scrim flex items-center justify-center p-7"
      onClick={onClose}
    >
      <motion.div
        initial={
          skipInitial
            ? false
            : reducedMotion
            ? { opacity: 0 }
            : { opacity: 0, scale: 0.965, y: 8 }
        }
        animate={
          skipInitial
            ? { opacity: 1, transition: { duration: 0 } }
            : reducedMotion
            ? { opacity: 1, transition: { duration: 0.16 } }
            : { opacity: 1, scale: 1, y: 0, transition: MODAL_SPRING }
        }
        exit={
          skipInitial
            ? undefined
            : reducedMotion
            ? { opacity: 0, transition: { duration: 0.12 } }
            : { opacity: 0, scale: 0.975, y: 5, transition: MODAL_EXIT }
        }
        className="carbon-card carbon-modal-panel apple-glass-modal top-accent-red carbon-weave w-[1180px] max-w-full p-5 flex flex-col gap-4"
        onClick={(e) => e.stopPropagation()}
      >
        <div className="flex items-center justify-between gap-4 flex-wrap">
          <div>
            <div className="flex items-center gap-2.5 flex-wrap">
              <h2 className="text-[16.5px] font-semibold">
                {spec.title || (spec.metricKind ? metricTitle(spec.metricKind, lang) : "")}
              </h2>
              {spec.initialDataset && spec.initialRange && range === spec.initialRange && (
                <span
                  className="px-2 py-0.5 rounded-full text-[10.5px] mono border"
                  style={{
                    background: "rgba(61,214,156,0.12)",
                    borderColor: "rgba(61,214,156,0.32)",
                    color: "var(--secondary)",
                  }}
                >
                  {tr(lang, `已继承底图周期 ${range}`, `Inherited ${range}`)}
                </span>
              )}
              {dataset && !spec.customSeries && totalDays > 0 && (
                <span className="text-[11px] mono" style={{ color: "var(--text-muted)" }}>
                  {tr(
                    lang,
                    `有效记录 ${validDays} / ${totalDays} 天${validDays < totalDays ? "（未佩戴日期已断线）" : ""}`,
                    `${validDays} / ${totalDays} valid days`
                  )}
                </span>
              )}
              {dataset?.isHistoricalYear && (
                <span className="px-2.5 py-0.5 rounded-full text-[11px] mono bg-[#3DD69C]/15 text-[#3DD69C] border border-[#3DD69C]/30">
                  {tr(lang, "年度本地归档 · 0ms", "Cached Archive · 0ms")}
                </span>
              )}
            </div>
            <p className="text-[11.5px] mt-0.5" style={{ color: "var(--text-sub)" }}>
              {isHeartRateMultiDay
                ? tr(
                    lang,
                    "默认单轴静息心率（避免与运动最高心率混合压缩纵轴），可按需开启对照",
                    "Single-axis resting HR by default · Toggle daily peak HR overlay as needed"
                  )
                : spec.subtitle}
            </p>
          </div>

          <div className="flex items-center gap-2">
            {isHeartRateMultiDay && hasDatasetSecondary && (
              <button
                type="button"
                onClick={() => setShowSecondaryHr((v) => !v)}
                className="px-2.5 py-1.5 rounded-xl border text-[11px] font-medium cursor-pointer carbon-press"
                style={{
                  background: showSecondaryHr ? "rgba(61,214,156,0.14)" : "var(--bg-subpanel)",
                  borderColor: showSecondaryHr ? "rgba(61,214,156,0.4)" : "var(--outline)",
                  color: showSecondaryHr ? "var(--secondary)" : "var(--text-sub)",
                }}
              >
                {tr(
                  lang,
                  `对照日最高心率：${showSecondaryHr ? "开" : "关"}`,
                  `Peak HR Overlay: ${showSecondaryHr ? "On" : "Off"}`
                )}
              </button>
            )}

            {spec.metricKind && (
              <div
                className="flex items-center gap-1 p-1 rounded-xl border"
                style={{ background: "var(--bg-subpanel)", borderColor: "var(--outline)" }}
              >
                {RANGES.map((r) => {
                  const active = range === r;
                  return (
                    <button
                      key={r}
                      type="button"
                      onClick={() => {
                        setRange(r);
                        if (r !== "1Y") setSelectedYear(null);
                      }}
                      className="relative px-3 py-1.5 rounded-lg text-xs font-semibold mono cursor-pointer carbon-press"
                      style={{
                        color: active ? "var(--on-primary)" : "var(--text-sub)",
                      }}
                    >
                      {active && (
                        <motion.span
                          layoutId="cockpitRangePill"
                          transition={PILL_SPRING}
                          className="absolute inset-0 rounded-lg"
                          style={{ background: "var(--primary)" }}
                        />
                      )}
                      <span className="relative z-10">{r === "1D" ? tr(lang, "今日", "1D") : r}</span>
                    </button>
                  );
                })}
              </div>
            )}

            {isTauriRuntime() && (
              <button
                type="button"
                onClick={toggleWindowFullscreen}
                className="expand-icon-btn !w-9 !h-9"
                title={tr(lang, "切换原生全屏", "Toggle Fullscreen")}
                aria-label={tr(lang, "切换原生全屏", "Toggle Fullscreen")}
              >
                {isNativeFullscreen ? <Minimize className="w-4 h-4" /> : <Maximize className="w-4 h-4" />}
              </button>
            )}
            <button
              type="button"
              onClick={onClose}
              title={tr(lang, "关闭弹窗 (Esc)", "Close (Esc)")}
              aria-label={tr(lang, "关闭弹窗 (Esc)", "Close (Esc)")}
              className="expand-icon-btn !w-9 !h-9"
            >
              <X className="w-4 h-4" />
            </button>
          </div>
        </div>

        {spec.metricKind && range === "1Y" && (
          <div className="flex items-center gap-2">
            <span className="text-xs" style={{ color: "var(--text-sub)" }}>
              {tr(lang, "自然年归档：", "Calendar Year:")}
            </span>
            <button
              type="button"
              onClick={() => setSelectedYear(null)}
              className="px-2.5 py-1 rounded-lg text-xs mono border cursor-pointer carbon-press"
              style={{
                background: selectedYear === null ? "var(--surface-hi)" : "transparent",
                borderColor: selectedYear === null ? "var(--primary)" : "var(--outline)",
              }}
            >
              {tr(lang, "近12个月", "Past 12M")}
            </button>
            {YEARS.map((yr) => (
              <button
                key={yr}
                type="button"
                onClick={() => setSelectedYear(yr)}
                className="px-2.5 py-1 rounded-lg text-xs mono border cursor-pointer carbon-press"
                style={{
                  background: selectedYear === yr ? "var(--surface-hi)" : "transparent",
                  borderColor: selectedYear === yr ? "var(--primary)" : "var(--outline)",
                }}
              >
                {yr}
              </button>
            ))}
          </div>
        )}

        {dataset && !spec.customSeries && (
          <div className="grid grid-cols-4 gap-3">
            {[
              lockedPoint
                ? [
                    `${tr(lang, "当前锁定日期", "Locked")} (${lockedPoint.dateLabel})`,
                    `${Math.round(lockedPoint.primaryValue * 10) / 10} ${dataset.unit}${
                      lockedPoint.secondaryValue != null
                        ? ` · ${tr(lang, "最高", "Peak")} ${Math.round(lockedPoint.secondaryValue)}`
                        : ""
                    }`,
                    true,
                  ]
                : [localizeText(dataset.averageLabel, lang), localizeText(dataset.averageValue, lang), false],
              [localizeText(dataset.highLabel, lang), localizeText(dataset.highValue, lang), false],
              [localizeText(dataset.lowLabel, lang), localizeText(dataset.lowValue, lang), false],
              [localizeText(dataset.extraLabel, lang), localizeText(dataset.extraValue, lang), false],
            ].map(([lbl, val, isHighlight], idx) => (
              <div
                key={idx}
                className="px-3.5 py-2.5 rounded-xl border"
                style={{
                  background: isHighlight ? "rgba(61,214,156,0.08)" : "var(--glass-subpanel-bg)",
                  borderColor: isHighlight ? "rgba(61,214,156,0.34)" : "var(--outline)",
                }}
              >
                <div
                  className="text-[11px]"
                  style={{ color: isHighlight ? "var(--secondary)" : "var(--text-sub)" }}
                >
                  {lbl as string}
                </div>
                <div className="mono text-[15.5px] font-bold mt-0.5" style={{ color: "var(--text-main)" }}>
                  {val as string}
                </div>
              </div>
            ))}
          </div>
        )}

        <div
          className="rounded-2xl p-4 border relative"
          style={{ background: "var(--glass-subpanel-bg)", borderColor: "var(--outline-soft)" }}
        >
          {loading && (
            <div className="absolute top-3 left-5 text-[11px] mono" style={{ color: "var(--secondary)" }}>
              {tr(lang, "正在读取历史记录…", "Loading trend data…")}
            </div>
          )}
          <InteractiveTelemetryChart
            series={series}
            secondarySeries={secSeries}
            missingMask={missingMask}
            labels={labels}
            color={spec.accentColor}
            secondaryColor={spec.secondaryColor || "#3DD69C"}
            unit={dataset?.unit || spec.unit}
            averageValue={spec.customSeries?.averageValue}
            meanPrefix={tr(lang, "均值", "Avg")}
            primaryLegend={
              spec.customSeries?.primaryLegend ||
              (dataset ? localizeText(dataset.primaryLegend, lang) : undefined)
            }
            secondaryLegend={
              spec.customSeries?.secondaryLegend ||
              (secSeries && dataset?.secondaryLegend ? localizeText(dataset.secondaryLegend, lang) : undefined)
            }
            lockedIndex={lockedIndex}
            onLockedIndexChange={handleLockedChange}
            enableKeyboardScrub={true}
            height={330}
            yTickCount={5}
            xTickCount={7}
            maxPlottedDots={26}
          />
        </div>

        <div className="flex items-center justify-between text-[11px] mono px-1" style={{ color: "var(--text-muted)" }}>
          <span>
            {tr(
              lang,
              "点击任意打点可锁定 / 解锁读数 · ← / → 键逐日切换 · 未佩戴日期留白断线",
              "Click point to lock/unlock · ← / → to step dates · Missing days stay broken"
            )}
          </span>
          <span>{tr(lang, "Esc 关闭并保留焦点", "Esc to close")}</span>
        </div>
      </motion.div>
    </motion.div>
  );
}

export interface ManagedAuthFlowRequest {
  endpoint: string;
  subtitle: string;
  dismissModalOnComplete: boolean;
  operation: () => Promise<TelemetrySnapshot>;
}

const AI_PROVIDER_PRESETS: Array<{
  id: string;
  label: string;
  baseUrl: string;
  model: string;
}> = [
  { id: "deepseek", label: "DeepSeek", baseUrl: "https://api.deepseek.com/v1", model: "deepseek-chat" },
  { id: "openai", label: "OpenAI", baseUrl: "https://api.openai.com/v1", model: "gpt-4o-mini" },
  { id: "anthropic", label: "Claude", baseUrl: "https://api.anthropic.com/v1", model: "claude-3-7-sonnet-latest" },
  { id: "gemini", label: "Gemini", baseUrl: "https://generativelanguage.googleapis.com/v1beta", model: "gemini-2.5-flash" },
  { id: "ollama", label: "Ollama", baseUrl: "http://localhost:11434/v1", model: "qwen2.5:14b" },
  { id: "custom", label: "Custom", baseUrl: "https://api.openai.com/v1", model: "gpt-4o-mini" },
];

export function GarminAccountModal({
  snapshot,
  langMode,
  resolvedLang,
  appearanceMode,
  designPrefs,
  isDarkResolved,
  reducedMotion = false,
  ssoStatus,
  ssoError,
  authOverlayActive = false,
  initialSection = "design",
  agentConfig,
  agentStorageStatus,
  onAgentConfigSaved,
  onSelectSsoRegion,
  onRunManagedAuthFlow,
  onChangeLangMode,
  onChangeAppearance,
  onChangeDesignPrefs,
  onSnapshotUpdated,
  onClose,
}: {
  snapshot: TelemetrySnapshot;
  langMode: LanguageMode;
  resolvedLang: ResolvedLanguage;
  appearanceMode: AppearanceMode;
  designPrefs: DesignPreferences;
  isDarkResolved: boolean;
  reducedMotion?: boolean;
  ssoStatus: string | null;
  ssoError?: string | null;
  authOverlayActive?: boolean;
  initialSection?: "design" | "account" | "ai";
  agentConfig?: AgentConfig | null;
  agentStorageStatus?: AgentStorageStatus | null;
  onAgentConfigSaved?: (cfg: AgentConfig, status: AgentStorageStatus) => void;
  onSelectSsoRegion?: (r: GarminRegion) => void;
  onRunManagedAuthFlow?: (req: ManagedAuthFlowRequest) => Promise<void>;
  onChangeLangMode: (m: LanguageMode) => void;
  onChangeAppearance: (a: AppearanceMode) => void;
  onChangeDesignPrefs: (next: DesignPreferences) => void;
  onSnapshotUpdated: (s: TelemetrySnapshot) => void;
  onClose: () => void;
}) {
  const [section, setSection] = useState<"design" | "account" | "ai">(initialSection);
  const [region, setRegion] = useState<GarminRegion>(snapshot.region || "china");
  const [authTab, setAuthTab] = useState<"sso" | "ticket" | "apikey" | "bearer">("sso");
  const [inputVal, setInputVal] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [avatarFailed, setAvatarFailed] = useState(false);

  // AI Coach & iCloud Storage Config Draft State
  const [aiDraft, setAiDraft] = useState<AgentConfig>(() =>
    agentConfig || {
      provider: "deepseek",
      apiKey: "",
      baseUrl: "https://api.deepseek.com/v1",
      model: "deepseek-chat",
      storageMode: "auto_icloud",
      customPersona: "",
    }
  );
  const [showApiKey, setShowApiKey] = useState(false);
  const [aiTesting, setAiTesting] = useState(false);
  const [aiSaving, setAiSaving] = useState(false);
  const [aiTestResult, setAiTestResult] = useState<{ ok: boolean; msg: string } | null>(null);

  useEffect(() => {
    if (agentConfig) setAiDraft(agentConfig);
  }, [agentConfig]);

  useEffect(() => {
    setAvatarFailed(false);
  }, [snapshot.userAvatarUrl]);

  useEffect(() => {
    setSection(initialSection);
  }, [initialSection]);

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (e.key === "Escape" && !authOverlayActive) onClose();
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [onClose, authOverlayActive]);

  const getRegionMeta = (r: GarminRegion) => ({
    ssoHost: r === "china" ? "sso.garmin.cn" : "sso.garmin.com",
    apiHost: r === "china" ? "connectapi.garmin.cn" : "connectapi.garmin.com",
    subtitle:
      r === "china"
        ? tr(resolvedLang, "佳明中国官方安全授权", "Garmin China Official SSO")
        : tr(resolvedLang, "佳明国际官方安全授权", "Garmin Global Official SSO"),
  });

  const handleOpenSso = async () => {
    setError(null);
    setBusy(true);
    try {
      onSelectSsoRegion?.(region);
      await openGarminSsoWindow(region, isDarkResolved, resolvedLang === "en");
    } catch (e) {
      setError(String(e));
    } finally {
      setBusy(false);
    }
  };

  const handleManualConnect = async () => {
    if (!inputVal.trim()) return;
    setError(null);
    setBusy(true);
    const meta = getRegionMeta(region);
    const endpoint = authTab === "ticket" ? meta.ssoHost : meta.apiHost;
    const op = () =>
      authTab === "ticket"
        ? connectWithTicket(inputVal, region)
        : authTab === "apikey"
        ? connectWithApiKey(inputVal, region)
        : connectWithBearer(inputVal, region);

    try {
      if (onRunManagedAuthFlow) {
        await onRunManagedAuthFlow({
          endpoint,
          subtitle: meta.subtitle,
          dismissModalOnComplete: true,
          operation: op,
        });
      } else {
        const next = await op();
        onSnapshotUpdated(next);
        onClose();
      }
    } catch (e) {
      setError(String(e));
    } finally {
      setBusy(false);
    }
  };

  const handleVerifyActiveSession = async () => {
    if (busy || authOverlayActive) return;
    setError(null);
    setBusy(true);
    const activeReg: GarminRegion = snapshot.region === "global" ? "global" : "china";
    const meta = getRegionMeta(activeReg);
    try {
      if (onRunManagedAuthFlow) {
        await onRunManagedAuthFlow({
          endpoint: meta.ssoHost,
          subtitle: meta.subtitle,
          dismissModalOnComplete: false,
          operation: () => syncTelemetry(),
        });
      } else {
        const next = await syncTelemetry();
        onSnapshotUpdated(next);
      }
    } catch (e) {
      setError(String(e));
    } finally {
      setBusy(false);
    }
  };

  const handleDisconnect = async () => {
    setBusy(true);
    try {
      const demo = await disconnectGarmin();
      onSnapshotUpdated(demo);
      onClose();
    } finally {
      setBusy(false);
    }
  };

  const skipInitial = typeof document !== "undefined" && document.hidden;

  return (
    <motion.div
      initial={skipInitial ? false : { opacity: 0 }}
      animate={{ opacity: 1, transition: { duration: 0.18 } }}
      exit={{ opacity: 0, transition: { duration: 0.14 } }}
      className="fixed inset-0 z-50 apple-modal-scrim flex items-center justify-center p-6"
      onClick={() => {
        if (!authOverlayActive) onClose();
      }}
    >
      <motion.div
        initial={
          skipInitial
            ? false
            : reducedMotion
            ? { opacity: 0 }
            : { opacity: 0, scale: 0.965, y: 8 }
        }
        animate={
          reducedMotion
            ? { opacity: 1, transition: { duration: 0.16 } }
            : { opacity: 1, scale: 1, y: 0, transition: MODAL_SPRING }
        }
        exit={
          reducedMotion
            ? { opacity: 0, transition: { duration: 0.12 } }
            : { opacity: 0, scale: 0.975, y: 5, transition: MODAL_EXIT }
        }
        className="carbon-card carbon-modal-panel apple-glass-modal top-accent-red w-[620px] max-w-full p-6 space-y-5"
        onClick={(e) => e.stopPropagation()}
      >
        <LayoutGroup id="preferences-modal-local">
        {/* Header with Cmd+, Shortcut Hint */}
        <div className="flex items-center justify-between">
          <div className="flex items-center gap-2.5">
            <h3 className="text-lg font-semibold">
              {tr(resolvedLang, "偏好设置", "Preferences")}
            </h3>
            <span
              className="px-2 py-0.5 rounded-md text-[11px] mono border"
              style={{
                background: "var(--surface-hi)",
                borderColor: "var(--outline)",
                color: "var(--text-sub)",
              }}
            >
              ⌘,
            </span>
          </div>
          <button
            type="button"
            onClick={onClose}
            title={tr(resolvedLang, "关闭偏好设置 (Esc)", "Close Preferences (Esc)")}
            aria-label={tr(resolvedLang, "关闭偏好设置 (Esc)", "Close Preferences (Esc)")}
            className="expand-icon-btn"
          >
            <X className="w-4 h-4" />
          </button>
        </div>

        {/* Top Sliding 3-Section Switcher: Design, Garmin Account, AI Coach & iCloud Storage */}
        <div
          className="grid grid-cols-3 gap-1.5 p-1 rounded-xl border"
          style={{ background: "var(--bg-subpanel)", borderColor: "var(--outline)" }}
        >
          {(
            [
              ["design", tr(resolvedLang, "界面与设计", "Design"), Palette],
              ["account", tr(resolvedLang, "佳明账号", "Garmin"), UserCheck],
              ["ai", tr(resolvedLang, "AI 与存储", "AI & Storage"), Bot],
            ] as const
          ).map(([key, title, Icon]) => {
            const active = section === key;
            return (
              <button
                key={key}
                type="button"
                onClick={() => setSection(key)}
                className="relative py-2 px-3 rounded-lg text-xs font-semibold flex items-center justify-center gap-2 cursor-pointer carbon-press"
                style={{
                  color: active ? "var(--primary)" : "var(--text-sub)",
                }}
              >
                {active && (
                  <motion.span
                    layoutId="settingsSectionPill"
                    initial={false}
                    transition={PILL_SPRING}
                    className="absolute inset-0 rounded-lg border"
                    style={{
                      background: "rgba(255, 85, 65, 0.14)",
                      borderColor: "rgba(255, 85, 65, 0.44)",
                    }}
                  />
                )}
                <Icon className="w-3.5 h-3.5 relative z-10" />
                <span className="relative z-10">{title}</span>
              </button>
            );
          })}
        </div>

        {section === "design" && (
          <div className="space-y-4">
            {/* 1. Language Mode (Moved from Sidebar into Cmd+, Settings!) */}
            <div
              className="p-4 rounded-xl border space-y-2.5"
              style={{ background: "var(--bg-subpanel)", borderColor: "var(--outline)" }}
            >
              <div className="flex items-center justify-between">
                <span className="text-xs font-semibold flex items-center gap-2">
                  <Globe className="w-3.5 h-3.5" style={{ color: "var(--primary)" }} />
                  {tr(resolvedLang, "显示语言", "Display Language")}
                </span>
                <span className="text-[11px]" style={{ color: "var(--text-sub)" }}>
                  {tr(resolvedLang, "默认跟随系统语言，非中英环境自动回退英文", "Follows system locale with English fallback")}
                </span>
              </div>
              <div className="grid grid-cols-3 gap-1.5 p-1 rounded-xl" style={{ background: "var(--surface)" }}>
                {(
                  [
                    ["system", tr(resolvedLang, "跟随系统", "Follow System")],
                    ["zh", "简体中文"],
                    ["en", "English"],
                  ] as const
                ).map(([m, label]) => {
                  const active = langMode === m;
                  return (
                    <button
                      key={m}
                      type="button"
                      onClick={() => onChangeLangMode(m)}
                      className="relative py-2 rounded-lg text-xs font-semibold cursor-pointer carbon-press"
                      style={{
                        color: active ? "var(--primary)" : "var(--text-sub)",
                      }}
                    >
                      {active && (
                        <motion.span
                          layoutId="settingsLangPill"
                          initial={false}
                          transition={PILL_SPRING}
                          className="absolute inset-0 rounded-lg border"
                          style={{
                            background: "rgba(255, 85, 65, 0.14)",
                            borderColor: "rgba(255, 85, 65, 0.44)",
                          }}
                        />
                      )}
                      <span className="relative z-10">{label}</span>
                    </button>
                  );
                })}
              </div>
            </div>

            {/* 2. Theme Appearance */}
            <div
              className="p-4 rounded-xl border space-y-2.5"
              style={{ background: "var(--bg-subpanel)", borderColor: "var(--outline)" }}
            >
              <div className="flex items-center justify-between">
                <span className="text-xs font-semibold flex items-center gap-2">
                  <Palette className="w-3.5 h-3.5" style={{ color: "var(--primary)" }} />
                  {tr(resolvedLang, "外观主题涂装", "Color Appearance")}
                </span>
                <span className="text-[11px]" style={{ color: "var(--text-sub)" }}>
                  {tr(resolvedLang, "碳纤暗黑 × 赛道钛白双色系", "Carbon Dark × Titanium Light")}
                </span>
              </div>
              <div className="grid grid-cols-3 gap-1.5 p-1 rounded-xl" style={{ background: "var(--surface)" }}>
                {(
                  [
                    ["system", tr(resolvedLang, "跟随系统", "Auto System")],
                    ["dark", tr(resolvedLang, "碳纤暗黑", "Carbon Dark")],
                    ["light", tr(resolvedLang, "赛道钛白", "Track Light")],
                  ] as const
                ).map(([a, label]) => {
                  const active = appearanceMode === a;
                  return (
                    <button
                      key={a}
                      type="button"
                      onClick={() => onChangeAppearance(a)}
                      className="relative py-2 rounded-lg text-xs font-semibold cursor-pointer carbon-press"
                      style={{
                        color: active ? "var(--primary)" : "var(--text-sub)",
                      }}
                    >
                      {active && (
                        <motion.span
                          layoutId="settingsThemePill"
                          initial={false}
                          transition={PILL_SPRING}
                          className="absolute inset-0 rounded-lg border"
                          style={{
                            background: "rgba(255, 85, 65, 0.14)",
                            borderColor: "rgba(255, 85, 65, 0.44)",
                          }}
                        />
                      )}
                      <span className="relative z-10">{label}</span>
                    </button>
                  );
                })}
              </div>
            </div>

            {/* 3. Design Details: Density, Carbon Weave & Fluid Motion */}
            <div
              className="p-4 rounded-xl border space-y-3"
              style={{ background: "var(--bg-subpanel)", borderColor: "var(--outline)" }}
            >
              <div className="text-xs font-semibold flex items-center gap-2">
                <Sliders className="w-3.5 h-3.5" style={{ color: "var(--primary)" }} />
                {tr(resolvedLang, "视觉质感与空间密度", "Surface Craft & Spatial Density")}
              </div>

              <div className="grid grid-cols-3 gap-2.5">
                {/* Layout Density */}
                <button
                  type="button"
                  onClick={() =>
                    onChangeDesignPrefs({
                      ...designPrefs,
                      density: designPrefs.density === "spacious" ? "compact" : "spacious",
                    })
                  }
                  className="p-3 rounded-xl border text-left cursor-pointer carbon-press"
                  style={{
                    background: designPrefs.density === "spacious" ? "rgba(255, 85, 65, 0.08)" : "var(--surface)",
                    borderColor: designPrefs.density === "spacious" ? "rgba(255, 85, 65, 0.48)" : "var(--outline)",
                  }}
                >
                  <div className="text-[11px]" style={{ color: "var(--text-sub)" }}>
                    {tr(resolvedLang, "排版密度", "Layout Density")}
                  </div>
                  <div className="text-xs font-semibold mt-1">
                    {designPrefs.density === "spacious"
                      ? tr(resolvedLang, "大气舒展", "Spacious")
                      : tr(resolvedLang, "高密数据", "Compact")}
                  </div>
                </button>

                {/* Carbon Weave */}
                <button
                  type="button"
                  onClick={() =>
                    onChangeDesignPrefs({
                      ...designPrefs,
                      showCarbonWeave: !designPrefs.showCarbonWeave,
                    })
                  }
                  className="p-3 rounded-xl border text-left cursor-pointer carbon-press"
                  style={{
                    background: designPrefs.showCarbonWeave ? "rgba(255, 85, 65, 0.08)" : "var(--surface)",
                    borderColor: designPrefs.showCarbonWeave ? "rgba(255, 85, 65, 0.48)" : "var(--outline)",
                  }}
                >
                  <div className="text-[11px]" style={{ color: "var(--text-sub)" }}>
                    {tr(resolvedLang, "碳纤编织底纹", "Carbon Weave")}
                  </div>
                  <div className="text-xs font-semibold mt-1">
                    {designPrefs.showCarbonWeave
                      ? tr(resolvedLang, "已开启", "Enabled")
                      : tr(resolvedLang, "已隐藏", "Minimal Matte")}
                  </div>
                </button>

                {/* Fluid Motion */}
                <button
                  type="button"
                  onClick={() =>
                    onChangeDesignPrefs({
                      ...designPrefs,
                      motionPref: designPrefs.motionPref === "fluid" ? "reduced" : "fluid",
                    })
                  }
                  className="p-3 rounded-xl border text-left cursor-pointer carbon-press"
                  style={{
                    background: designPrefs.motionPref === "fluid" ? "rgba(255, 85, 65, 0.08)" : "var(--surface)",
                    borderColor: designPrefs.motionPref === "fluid" ? "rgba(255, 85, 65, 0.48)" : "var(--outline)",
                  }}
                >
                  <div className="text-[11px]" style={{ color: "var(--text-sub)" }}>
                    {tr(resolvedLang, "物理弹簧动效", "Spring Motion")}
                  </div>
                  <div className="text-xs font-semibold mt-1">
                    {designPrefs.motionPref === "fluid"
                      ? tr(resolvedLang, "灵动物理", "Fluid")
                      : tr(resolvedLang, "减弱动效", "Reduced")}
                  </div>
                </button>
              </div>
            </div>
          </div>
        )}

        {section === "account" && (
          <div className="space-y-4">
            {/* Logged-Out Welcome & Login Guidance Banner */}
            {!snapshot.isConnected && (
              <div
                className="p-3.5 rounded-xl border flex items-start gap-3"
                style={{
                  background: "rgba(255, 85, 65, 0.10)",
                  borderColor: "rgba(255, 85, 65, 0.36)",
                }}
              >
                <div
                  className="w-8 h-8 rounded-lg flex items-center justify-center shrink-0 mt-0.5"
                  style={{ background: "rgba(255, 85, 65, 0.18)", color: "var(--primary)" }}
                >
                  <UserCheck className="w-4 h-4" />
                </div>
                <div className="min-w-0 flex-1">
                  <div className="text-xs font-semibold" style={{ color: "var(--text-main)" }}>
                    {tr(
                      resolvedLang,
                      "当前未登录佳明账号 · 请先完成授权登录",
                      "Not Signed In · Connect Your Garmin Account"
                    )}
                  </div>
                  <div className="text-[11.5px] leading-relaxed mt-0.5" style={{ color: "var(--text-sub)" }}>
                    {tr(
                      resolvedLang,
                      "选择账号所属分区并点击下方登录按钮，即可直连同步手表生理指标、睡眠 HRV 与全部训练记录。",
                      "Choose your Garmin region below to sync live watch biometrics, nightly HRV, and workout history."
                    )}
                  </div>
                </div>
              </div>
            )}

            {/* Garmin Region Switcher */}
            <div>
              <div className="text-xs font-semibold mb-2 flex items-center gap-1.5" style={{ color: "var(--text-sub)" }}>
                <Globe className="w-3.5 h-3.5" />
                {tr(resolvedLang, "选择佳明账号所属分区", "Garmin Account Region")}
              </div>
              <div className="grid grid-cols-2 gap-2.5">
                {(
                  [
                    ["china", tr(resolvedLang, "佳明中国区 · garmin.cn", "Garmin China · garmin.cn"), "sso.garmin.cn"],
                    ["global", "Garmin Global · garmin.com", "sso.garmin.com"],
                  ] as const
                ).map(([r, title, host]) => (
                  <button
                    key={r}
                    type="button"
                    onClick={() => setRegion(r)}
                    className="p-3.5 rounded-xl border text-left cursor-pointer carbon-press"
                    style={{
                      background: region === r ? "rgba(255,85,65,0.12)" : "var(--surface-hi)",
                      borderColor: region === r ? "var(--primary)" : "var(--outline)",
                    }}
                  >
                    <div className="text-xs font-semibold">{title}</div>
                    <div className="mono text-[10.5px] mt-0.5" style={{ color: "var(--text-sub)" }}>
                      {host}
                    </div>
                  </button>
                ))}
              </div>
            </div>

            {/* Auth Method Tabs */}
            <div
              className="flex gap-1.5 p-1 rounded-xl border"
              style={{ background: "var(--bg-subpanel)", borderColor: "var(--outline)" }}
            >
              {(
                [
                  ["sso", tr(resolvedLang, "官方窗口登录", "Official SSO")],
                  ["ticket", tr(resolvedLang, "ST 票据", "ST Ticket")],
                  ["apikey", "API Key"],
                  ["bearer", "Bearer"],
                ] as const
              ).map(([k, label]) => (
                <button
                  key={k}
                  type="button"
                  onClick={() => {
                    setAuthTab(k);
                    setError(null);
                  }}
                  className="flex-1 py-1.5 rounded-lg text-xs font-semibold cursor-pointer carbon-press"
                  style={{
                    background: authTab === k ? "var(--surface-hi)" : "transparent",
                    color: authTab === k ? "var(--primary)" : "var(--text-sub)",
                  }}
                >
                  {label}
                </button>
              ))}
            </div>

            {authTab === "sso" ? (
              <div
                className="p-4 rounded-xl border space-y-3"
                style={{ background: "var(--bg-subpanel)", borderColor: "var(--outline)" }}
              >
                <div className="flex items-start gap-2.5 text-xs leading-relaxed" style={{ color: "var(--text-sub)" }}>
                  <ShieldCheck className="w-4 h-4 shrink-0 mt-0.5" style={{ color: "var(--secondary)" }} />
                  <span>
                    {tr(
                      resolvedLang,
                      `弹出官方 ${region === "china" ? "sso.garmin.cn" : "sso.garmin.com"} 安全登录窗口，验证成功后自动关闭并同步全部生理与运动记录。`,
                      `Sign in directly via ${region === "china" ? "sso.garmin.cn" : "sso.garmin.com"} secure WebView with automatic DI-OAuth2 session sync.`
                    )}
                  </span>
                </div>
                {ssoStatus && (
                  <div
                    className="text-xs mono px-3 py-2 rounded-lg"
                    style={{ background: "rgba(78,222,163,0.14)", color: "var(--secondary)" }}
                  >
                    ● {ssoStatus}
                  </div>
                )}
                <button
                  type="button"
                  disabled={busy}
                  onClick={handleOpenSso}
                  className="w-full py-2.5 rounded-xl font-semibold text-sm cursor-pointer carbon-press disabled:opacity-50"
                  style={{ background: "var(--primary)", color: "var(--on-primary)" }}
                >
                  {tr(
                    resolvedLang,
                    `登录 ${region === "china" ? "佳明中国区 (garmin.cn)" : "佳明国际区 (garmin.com)"}`,
                    `Sign in with ${region === "china" ? "Garmin China" : "Garmin Global"}`
                  )}
                </button>
              </div>
            ) : (
              <div className="space-y-2.5">
                <div className="flex items-center gap-2 text-xs" style={{ color: "var(--text-sub)" }}>
                  {authTab === "ticket" ? <Ticket className="w-3.5 h-3.5" /> : <KeyRound className="w-3.5 h-3.5" />}
                  <span>
                    {authTab === "ticket"
                      ? tr(resolvedLang, "粘贴 ST-xxxx 服务票据或回调链接", "Paste ST-xxxx ticket or callback URL")
                      : authTab === "apikey"
                      ? tr(resolvedLang, "输入 Garmin Personal API Key", "Enter Garmin Personal API Key")
                      : tr(resolvedLang, "粘贴 OAuth2 Bearer Token", "Paste OAuth2 Bearer Token")}
                  </span>
                </div>
                <input
                  type="password"
                  value={inputVal}
                  onChange={(e) => setInputVal(e.target.value)}
                  placeholder={authTab === "ticket" ? "ST-0123456-..." : "eyJhbGciOi..."}
                  className="w-full px-3.5 py-2.5 rounded-xl text-xs mono border outline-none"
                  style={{ background: "var(--bg-subpanel)", borderColor: "var(--outline)", color: "var(--text-main)" }}
                />
                <button
                  type="button"
                  disabled={busy || !inputVal.trim()}
                  onClick={handleManualConnect}
                  className="w-full py-2.5 rounded-xl font-semibold text-sm cursor-pointer carbon-press disabled:opacity-50"
                  style={{ background: "var(--primary)", color: "var(--on-primary)" }}
                >
                  {busy
                    ? tr(resolvedLang, "正在连接并同步…", "Connecting & syncing…")
                    : tr(resolvedLang, "验证并立即同步", "Verify & Sync Now")}
                </button>
              </div>
            )}

            {(error || ssoError) && (
              <div className="text-xs px-3 py-2 rounded-lg border border-red-500/40 bg-red-500/10 text-red-300">
                {error || ssoError}
              </div>
            )}

            {snapshot.isConnected ? (
              <div className="pt-3 border-t flex items-center justify-between gap-3" style={{ borderColor: "var(--outline)" }}>
                <div className="flex items-center gap-2.5 min-w-0">
                  {snapshot.userAvatarUrl && !avatarFailed ? (
                    <img
                      src={snapshot.userAvatarUrl}
                      alt={snapshot.userFullName}
                      onError={() => setAvatarFailed(true)}
                      className="w-8 h-8 rounded-full object-cover border shrink-0"
                      style={{ borderColor: "var(--primary)" }}
                    />
                  ) : (
                    <div
                      className="w-8 h-8 rounded-full flex items-center justify-center text-xs font-bold border shrink-0"
                      style={{ background: "var(--surface-hi)", borderColor: "var(--primary)" }}
                    >
                      {snapshot.userInitial}
                    </div>
                  )}
                  <span className="text-xs truncate" style={{ color: "var(--secondary)" }}>
                    ●{" "}
                    {tr(
                      resolvedLang,
                      `已连接 ${snapshot.userFullName} (${snapshot.region === "china" ? "garmin.cn" : "garmin.com"})`,
                      `Connected as ${snapshot.userFullName}`
                    )}
                  </span>
                </div>
                <div className="flex items-center gap-2 shrink-0">
                  <button
                    type="button"
                    disabled={busy || authOverlayActive}
                    onClick={handleVerifyActiveSession}
                    title={tr(resolvedLang, "点击重新校验安全授权并同步遥测", "Verify OAuth session & sync telemetry")}
                    className="px-2.5 py-1.5 rounded-lg text-xs font-semibold flex items-center gap-1.5 cursor-pointer carbon-press disabled:opacity-50"
                    style={{
                      background: "var(--surface-hi)",
                      border: "1px solid var(--outline)",
                      color: "var(--text-main)",
                    }}
                  >
                    <ShieldCheck className="w-3.5 h-3.5" style={{ color: "var(--secondary)" }} />
                    <span>
                      {snapshot.region === "global"
                        ? tr(resolvedLang, "GLOBAL 在线 · 校验授权", "GLOBAL LIVE · Verify")
                        : tr(resolvedLang, "CN 在线 · 校验授权", "CN LIVE · Verify")}
                    </span>
                  </button>
                  <button
                    type="button"
                    disabled={busy || authOverlayActive}
                    onClick={handleDisconnect}
                    className="px-3 py-1.5 rounded-lg text-xs font-semibold flex items-center gap-1.5 border border-red-500/40 text-red-400 cursor-pointer carbon-press shrink-0 disabled:opacity-50"
                  >
                    <LogOut className="w-3.5 h-3.5" />
                    {tr(resolvedLang, "退出登录", "Sign Out")}
                  </button>
                </div>
              </div>
            ) : (
              <div className="pt-2.5 border-t flex items-center justify-between" style={{ borderColor: "var(--outline)" }}>
                <span className="text-[11.5px]" style={{ color: "var(--text-sub)" }}>
                  {tr(resolvedLang, "当前背景展示为离线演示遥测数据", "Background currently displays offline demo telemetry")}
                </span>
                <button
                  type="button"
                  onClick={onClose}
                  className="px-3 py-1.5 rounded-lg text-xs font-medium border cursor-pointer carbon-press"
                  style={{
                    background: "var(--surface-hi)",
                    borderColor: "var(--outline)",
                    color: "var(--text-sub)",
                  }}
                >
                  {tr(resolvedLang, "稍后登录，先看演示", "Explore Demo First")}
                </button>
              </div>
            )}
          </div>
        )}

        {section === "ai" && (
          <div className="space-y-3.5">
            {/* Provider Presets */}
            <div className="space-y-1.5">
              <div className="text-xs font-semibold flex items-center justify-between" style={{ color: "var(--text-sub)" }}>
                <span className="flex items-center gap-1.5">
                  <Bot className="w-3.5 h-3.5" style={{ color: "var(--primary)" }} />
                  {tr(resolvedLang, "模型服务商（支持 Tool Calling）", "AI Provider")}
                </span>
                <span className="text-[10.5px] mono" style={{ color: "var(--text-muted)" }}>
                  {tr(resolvedLang, "Key 仅存本机，不同步至 iCloud", "Key stays strictly local")}
                </span>
              </div>
              <div className="grid grid-cols-3 gap-1.5">
                {AI_PROVIDER_PRESETS.map((pr) => {
                  const active = aiDraft.provider === pr.id;
                  return (
                    <button
                      key={pr.id}
                      type="button"
                      onClick={() => {
                        setAiDraft((prev) => ({
                          ...prev,
                          provider: pr.id,
                          baseUrl: pr.baseUrl,
                          model: pr.model,
                        }));
                        setAiTestResult(null);
                      }}
                      className="px-2.5 py-1.5 rounded-lg border text-xs font-semibold cursor-pointer carbon-press"
                      style={{
                        background: active ? "rgba(255, 85, 65, 0.13)" : "var(--bg-subpanel)",
                        borderColor: active ? "rgba(255, 85, 65, 0.52)" : "var(--outline)",
                        color: active ? "var(--primary)" : "var(--text-main)",
                      }}
                    >
                      {pr.label}
                    </button>
                  );
                })}
              </div>
            </div>

            {/* API Key + Base URL + Model */}
            <div
              className="p-3.5 rounded-xl border space-y-2.5"
              style={{ background: "var(--bg-subpanel)", borderColor: "var(--outline)" }}
            >
              <div className="space-y-1">
                <label className="text-[11px] font-medium block" style={{ color: "var(--text-sub)" }}>
                  API Key {aiDraft.provider === "ollama" ? tr(resolvedLang, "（Ollama 本地可留空）", "(Optional for Ollama)") : ""}
                </label>
                <div className="relative">
                  <input
                    type={showApiKey ? "text" : "password"}
                    value={aiDraft.apiKey}
                    onChange={(e) => setAiDraft((p) => ({ ...p, apiKey: e.target.value }))}
                    placeholder={aiDraft.provider === "anthropic" ? "sk-ant-..." : aiDraft.provider === "gemini" ? "AIza..." : "sk-..."}
                    className="w-full pl-3 pr-9 py-2 rounded-lg text-xs mono border outline-none"
                    style={{ background: "var(--surface)", borderColor: "var(--outline)", color: "var(--text-main)" }}
                  />
                  <button
                    type="button"
                    onClick={() => setShowApiKey((v) => !v)}
                    className="absolute right-2.5 top-1/2 -translate-y-1/2 opacity-65 hover:opacity-100 cursor-pointer"
                  >
                    {showApiKey ? <EyeOff className="w-3.5 h-3.5" /> : <Eye className="w-3.5 h-3.5" />}
                  </button>
                </div>
              </div>

              <div className="grid grid-cols-2 gap-2.5">
                <div className="space-y-1">
                  <label className="text-[11px] font-medium block" style={{ color: "var(--text-sub)" }}>
                    Base URL
                  </label>
                  <input
                    type="text"
                    value={aiDraft.baseUrl}
                    onChange={(e) => setAiDraft((p) => ({ ...p, baseUrl: e.target.value }))}
                    className="w-full px-2.5 py-2 rounded-lg text-xs mono border outline-none"
                    style={{ background: "var(--surface)", borderColor: "var(--outline)", color: "var(--text-main)" }}
                  />
                </div>
                <div className="space-y-1">
                  <label className="text-[11px] font-medium block" style={{ color: "var(--text-sub)" }}>
                    {tr(resolvedLang, "模型名称", "Model")}
                  </label>
                  <input
                    type="text"
                    value={aiDraft.model}
                    onChange={(e) => setAiDraft((p) => ({ ...p, model: e.target.value }))}
                    className="w-full px-2.5 py-2 rounded-lg text-xs mono border outline-none"
                    style={{ background: "var(--surface)", borderColor: "var(--outline)", color: "var(--text-main)" }}
                  />
                </div>
              </div>
            </div>

            {/* Storage Backend: Auto iCloud Drive vs Local Only */}
            <div
              className="p-3.5 rounded-xl border space-y-2.5"
              style={{ background: "var(--bg-subpanel)", borderColor: "var(--outline)" }}
            >
              <div className="flex items-center justify-between gap-2">
                <span className="text-xs font-semibold flex items-center gap-1.5">
                  {agentStorageStatus?.icloudAvailable ? (
                    <Cloud className="w-3.5 h-3.5" style={{ color: "var(--secondary)" }} />
                  ) : (
                    <HardDrive className="w-3.5 h-3.5" style={{ color: "var(--text-sub)" }} />
                  )}
                  {tr(resolvedLang, "分析过程与报告存储位置", "Session & Report Storage")}
                </span>
                <span
                  className="mono text-[10px] px-2 py-0.5 rounded-full"
                  style={{
                    background: agentStorageStatus?.icloudAvailable ? "rgba(61,214,156,0.14)" : "var(--surface-hi)",
                    color: agentStorageStatus?.icloudAvailable ? "var(--secondary)" : "var(--text-sub)",
                  }}
                >
                  {agentStorageStatus?.icloudAvailable
                    ? tr(resolvedLang, "已检测到 iCloud Drive", "iCloud Detected")
                    : tr(resolvedLang, "未检测到 iCloud", "No iCloud")}
                </span>
              </div>

              <div className="grid grid-cols-2 gap-2">
                {(
                  [
                    ["auto_icloud", tr(resolvedLang, "优先 iCloud Drive 同步", "Auto iCloud Drive")],
                    ["local_only", tr(resolvedLang, "仅保存在本机", "Local Storage Only")],
                  ] as const
                ).map(([m, lbl]) => {
                  const active = aiDraft.storageMode === m;
                  return (
                    <button
                      key={m}
                      type="button"
                      onClick={() => setAiDraft((p) => ({ ...p, storageMode: m }))}
                      className="py-2 px-3 rounded-lg border text-xs font-semibold cursor-pointer carbon-press"
                      style={{
                        background: active ? "rgba(255, 85, 65, 0.12)" : "var(--surface)",
                        borderColor: active ? "rgba(255, 85, 65, 0.5)" : "var(--outline)",
                        color: active ? "var(--primary)" : "var(--text-sub)",
                      }}
                    >
                      {lbl}
                    </button>
                  );
                })}
              </div>

              {agentStorageStatus && (
                <div className="flex items-center justify-between gap-2 text-[10.5px] mono pt-0.5">
                  <span className="truncate" style={{ color: "var(--text-muted)" }} title={agentStorageStatus.activeDir}>
                    {agentStorageStatus.activeDir.includes("com~apple~CloudDocs")
                      ? `iCloud Drive/${agentStorageStatus.activeDir.split("com~apple~CloudDocs/")[1] || "CarbonTrack/AI-Coach"}`
                      : agentStorageStatus.activeDir.replace(/^\/Users\/[^/]+/, "~")}
                  </span>
                  <button
                    type="button"
                    onClick={() => void openAgentStorageFolder()}
                    className="flex items-center gap-1 shrink-0 cursor-pointer hover:underline"
                    style={{ color: "var(--text-sub)" }}
                  >
                    <FolderOpen className="w-3 h-3" />
                    <span>{tr(resolvedLang, "打开目录", "Open Folder")}</span>
                  </button>
                </div>
              )}
            </div>

            {aiTestResult && (
              <div
                className="text-xs px-3 py-2 rounded-lg border mono"
                style={{
                  background: aiTestResult.ok ? "rgba(61,214,156,0.12)" : "rgba(255,85,65,0.12)",
                  borderColor: aiTestResult.ok ? "rgba(61,214,156,0.36)" : "rgba(255,85,65,0.36)",
                  color: aiTestResult.ok ? "var(--secondary)" : "var(--primary)",
                }}
              >
                {aiTestResult.ok ? "✓ " : "✕ "}
                {aiTestResult.msg}
              </div>
            )}

            <div className="flex items-center justify-end gap-2 pt-1">
              <button
                type="button"
                disabled={aiTesting}
                onClick={async () => {
                  setAiTesting(true);
                  setAiTestResult(null);
                  try {
                    const res = await testAgentConnection(aiDraft);
                    setAiTestResult({ ok: res.ok, msg: res.message });
                  } catch (e) {
                    setAiTestResult({ ok: false, msg: String(e) });
                  } finally {
                    setAiTesting(false);
                  }
                }}
                className="px-3.5 py-2 rounded-xl border text-xs font-semibold flex items-center gap-1.5 cursor-pointer carbon-press disabled:opacity-50"
                style={{ background: "var(--surface-hi)", borderColor: "var(--outline)", color: "var(--text-main)" }}
              >
                {aiTesting && <Loader2 className="w-3.5 h-3.5 animate-spin" />}
                <span>{tr(resolvedLang, "测试连接", "Test Connection")}</span>
              </button>
              <button
                type="button"
                disabled={aiSaving}
                onClick={async () => {
                  setAiSaving(true);
                  setAiTestResult(null);
                  try {
                    const nextStatus = await saveAgentConfig(aiDraft);
                    onAgentConfigSaved?.(aiDraft, nextStatus);
                    onClose();
                  } catch (e) {
                    setAiTestResult({ ok: false, msg: String(e) });
                  } finally {
                    setAiSaving(false);
                  }
                }}
                className="px-4 py-2 rounded-xl text-xs font-semibold flex items-center gap-1.5 cursor-pointer carbon-press disabled:opacity-50"
                style={{ background: "var(--primary)", color: "var(--on-primary)" }}
              >
                {aiSaving ? <Loader2 className="w-3.5 h-3.5 animate-spin" /> : <Check className="w-3.5 h-3.5" />}
                <span>{tr(resolvedLang, "保存配置", "Save Settings")}</span>
              </button>
            </div>
          </div>
        )}
        </LayoutGroup>
      </motion.div>
    </motion.div>
  );
}
