import React, { useEffect, useMemo, useState } from "react";
import { motion } from "motion/react";
import {
  Bluetooth,
  Bot,
  Check,
  ChevronDown,
  ChevronRight,
  Download,
  ExternalLink,
  Eye,
  EyeOff,
  FolderOpen,
  Info,
  Keyboard,
  Loader2,
  LogOut,
  Moon,
  Palette,
  RefreshCw,
  Search,
  Settings,
  ShieldCheck,
  Sun,
  UserCheck,
  X,
} from "lucide-react";
import {
  AgentConfig,
  AgentStorageStatus,
  AiProviderKind,
  AppMetaInfo,
  AppearanceMode,
  BleHrStatus,
  DesignPreferences,
  GarminRegion,
  LanguageMode,
  ResolvedLanguage,
  TelemetrySnapshot,
  UpdateCheckResult,
  UpdateProgressEvent,
} from "../types";
import { localizeText, tr } from "../i18n";
import {
  connectWithApiKey,
  connectWithBearer,
  connectWithTicket,
  disconnectGarmin,
  getBleAutoStart,
  getKeepInMenuBar,
  openAgentStorageFolder,
  openExternalUrl,
  openGarminSsoWindow,
  refreshWidgetsNow,
  saveAgentConfig,
  setBleAutoStart,
  setKeepInMenuBar,
  syncTelemetry,
  testAgentConnection,
} from "../api";
import {
  AppBehaviorPrefs,
  DEFAULT_SHORTCUTS,
  ShortcutActionId,
  ShortcutMap,
  bindingsEqual,
  captureShortcutFromEvent,
  formatShortcutBadge,
  isMacPlatform,
} from "../shortcuts";
import type { ManagedAuthFlowRequest } from "./Modals";

export type PreferencesSectionId =
  | "general"
  | "appearance"
  | "shortcuts"
  | "account"
  | "ble"
  | "ai"
  | "about";

const MODAL_SPRING = { type: "spring" as const, visualDuration: 0.24, bounce: 0.08 };

const AI_PROVIDER_PRESETS: Array<{
  id: AiProviderKind;
  label: string;
  baseUrl: string;
  model: string;
}> = [
  { id: "deepseek", label: "DeepSeek", baseUrl: "https://api.deepseek.com/v1", model: "deepseek-chat" },
  { id: "openai", label: "OpenAI", baseUrl: "https://api.openai.com/v1", model: "gpt-4o-mini" },
  { id: "anthropic", label: "Claude", baseUrl: "https://api.anthropic.com", model: "claude-3-5-sonnet-latest" },
  { id: "gemini", label: "Gemini", baseUrl: "https://generativelanguage.googleapis.com/v1beta/openai", model: "gemini-2.5-flash" },
  { id: "ollama", label: "Ollama", baseUrl: "http://127.0.0.1:11434/v1", model: "qwen2.5:14b" },
  { id: "custom", label: "Custom", baseUrl: "", model: "" },
];

/** Minimalist macOS-style pill toggle switch with Ignition Red active track */
function MinimalSwitch({
  checked,
  onChange,
  disabled,
  ariaLabel,
}: {
  checked: boolean;
  onChange: (next: boolean) => void;
  disabled?: boolean;
  ariaLabel: string;
}) {
  return (
    <button
      type="button"
      role="switch"
      aria-checked={checked}
      aria-label={ariaLabel}
      disabled={disabled}
      onClick={() => onChange(!checked)}
      className="relative inline-flex h-[22px] w-[40px] shrink-0 items-center rounded-full transition-colors duration-150 cursor-pointer disabled:opacity-50"
      style={{
        background: checked ? "var(--primary)" : "var(--surface-highest)",
      }}
    >
      <span
        className="inline-block h-[18px] w-[18px] rounded-full bg-white shadow-sm transition-transform duration-150"
        style={{
          transform: checked ? "translateX(20px)" : "translateX(2px)",
        }}
      />
    </button>
  );
}

/** Calm neutral pill segmented selector (Antigravity minimalist style) */
function MinimalSegmented<T extends string | number>({
  value,
  options,
  onChange,
}: {
  value: T;
  options: ReadonlyArray<{ value: T; label: string }>;
  onChange: (next: T) => void;
}) {
  return (
    <div
      className="inline-flex items-center p-0.5 rounded-full border shrink-0"
      style={{ background: "var(--bg-subpanel)", borderColor: "var(--outline)" }}
    >
      {options.map((opt) => {
        const active = opt.value === value;
        return (
          <button
            key={String(opt.value)}
            type="button"
            onClick={() => onChange(opt.value)}
            className="px-3 py-1 rounded-full text-[12px] font-medium transition-colors duration-150 cursor-pointer whitespace-nowrap"
            style={{
              background: active ? "var(--surface-hi)" : "transparent",
              color: active ? "var(--text-main)" : "var(--text-sub)",
              boxShadow: active ? "0 1px 2px rgba(0, 0, 0, 0.14)" : "none",
            }}
          >
            {opt.label}
          </button>
        );
      })}
    </div>
  );
}

export function PreferencesModal({
  snapshot,
  langMode,
  resolvedLang,
  appearanceMode,
  designPrefs,
  appPrefs,
  shortcuts,
  bleHr,
  isDarkResolved,
  reducedMotion,
  ssoStatus,
  ssoError,
  authOverlayActive,
  initialSection = "general",
  agentConfig,
  agentStorageStatus,
  onAgentConfigSaved,
  onSelectSsoRegion,
  onRunManagedAuthFlow,
  onChangeLangMode,
  onChangeAppearance,
  onChangeDesignPrefs,
  onChangeAppPrefs,
  onChangeShortcuts,
  onToggleBleHr,
  onNotify,
  onSnapshotUpdated,
  appMeta,
  updateResult,
  checkingUpdate = false,
  installingUpdate = false,
  updateProgress,
  onCheckUpdate,
  onInstallUpdate,
  onClose,
}: {
  snapshot: TelemetrySnapshot;
  langMode: LanguageMode;
  resolvedLang: ResolvedLanguage;
  appearanceMode: AppearanceMode;
  designPrefs: DesignPreferences;
  appPrefs: AppBehaviorPrefs;
  shortcuts: ShortcutMap;
  bleHr?: BleHrStatus | null;
  isDarkResolved: boolean;
  reducedMotion: boolean;
  ssoStatus: string | null;
  ssoError: string | null;
  authOverlayActive?: boolean;
  initialSection?: PreferencesSectionId;
  agentConfig?: AgentConfig | null;
  agentStorageStatus?: AgentStorageStatus | null;
  onAgentConfigSaved?: (cfg: AgentConfig, status: AgentStorageStatus) => void;
  onSelectSsoRegion?: (region: GarminRegion) => void;
  onRunManagedAuthFlow?: (req: ManagedAuthFlowRequest) => Promise<void>;
  onChangeLangMode: (mode: LanguageMode) => void;
  onChangeAppearance: (mode: AppearanceMode) => void;
  onChangeDesignPrefs: (prefs: DesignPreferences) => void;
  onChangeAppPrefs: (prefs: AppBehaviorPrefs) => void;
  onChangeShortcuts: (next: ShortcutMap) => void;
  onToggleBleHr?: () => void;
  onNotify?: (msg: string) => void;
  onSnapshotUpdated: (snap: TelemetrySnapshot) => void;
  appMeta?: AppMetaInfo | null;
  updateResult?: UpdateCheckResult | null;
  checkingUpdate?: boolean;
  installingUpdate?: boolean;
  updateProgress?: UpdateProgressEvent | null;
  onCheckUpdate?: () => void;
  onInstallUpdate?: () => void;
  onClose: () => void;
}) {
  const isMac = isMacPlatform();
  const [section, setSection] = useState<PreferencesSectionId>(initialSection);
  const [searchQuery, setSearchQuery] = useState("");

  // Garmin Auth state
  const [region, setRegion] = useState<GarminRegion>(snapshot.region || "china");
  const [showManualAuth, setShowManualAuth] = useState(false);
  const [authTab, setAuthTab] = useState<"ticket" | "apikey" | "bearer">("ticket");
  const [inputVal, setInputVal] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [avatarFailed, setAvatarFailed] = useState(false);

  // Native macOS prefs loaded from Rust
  const [keepInMenuBar, setKeepInMenuBarState] = useState<boolean>(true);
  const [bleAutoStart, setBleAutoStartState] = useState<boolean>(false);
  const [refreshingWidgets, setRefreshingWidgets] = useState(false);

  // Shortcut recording state
  const [recordingAction, setRecordingAction] = useState<ShortcutActionId | null>(null);
  const [shortcutConflict, setShortcutConflict] = useState<string | null>(null);

  // AI Coach draft state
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
    getKeepInMenuBar().then(setKeepInMenuBarState).catch(() => {});
    getBleAutoStart().then(setBleAutoStartState).catch(() => {});
  }, []);

  // Esc closes modal unless recording a shortcut or auth overlay is active
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (recordingAction) return;
      if (e.key === "Escape" && !authOverlayActive) {
        e.preventDefault();
        onClose();
      }
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [onClose, authOverlayActive, recordingAction]);

  // Live shortcut recorder
  useEffect(() => {
    if (!recordingAction) return;
    const onCapture = (e: KeyboardEvent) => {
      e.preventDefault();
      e.stopPropagation();
      if (e.key === "Escape") {
        setRecordingAction(null);
        setShortcutConflict(null);
        return;
      }
      const captured = captureShortcutFromEvent(e, isMac);
      if (!captured) return;

      const conflictEntry = (Object.keys(shortcuts) as ShortcutActionId[]).find(
        (id) => id !== recordingAction && bindingsEqual(shortcuts[id], captured)
      );
      if (conflictEntry) {
        setShortcutConflict(
          tr(
            resolvedLang,
            `组合键 ${formatShortcutBadge(captured, isMac)} 已被其他操作占用`,
            `${formatShortcutBadge(captured, isMac)} is already assigned`
          )
        );
        return;
      }

      const next: ShortcutMap = { ...shortcuts, [recordingAction]: captured };
      onChangeShortcuts(next);
      setRecordingAction(null);
      setShortcutConflict(null);
    };
    window.addEventListener("keydown", onCapture, { capture: true });
    return () => window.removeEventListener("keydown", onCapture, { capture: true });
  }, [recordingAction, shortcuts, isMac, onChangeShortcuts, resolvedLang]);

  const navGroups = useMemo(
    () => [
      {
        label: tr(resolvedLang, "偏好设置", "PREFERENCES"),
        items: [
          {
            id: "general" as const,
            label: tr(resolvedLang, "通用", "General"),
            icon: Settings,
            keywords: "general language sync menu bar 通用 语言 同步 菜单栏 启动",
          },
          {
            id: "appearance" as const,
            label: tr(resolvedLang, "外观", "Appearance"),
            icon: Palette,
            keywords: "appearance theme dark light density carbon weave motion 外观 主题 暗黑 亮色 密度 碳纤 动效",
          },
          {
            id: "shortcuts" as const,
            label: tr(resolvedLang, "快捷键", "Keyboard Shortcuts"),
            icon: Keyboard,
            keywords: "keyboard shortcuts cmd keymap hotkeys overlay 快捷键 按键 浮层 组合键",
          },
        ],
      },
      {
        label: tr(resolvedLang, "佳明与遥测", "TELEMETRY"),
        items: [
          {
            id: "account" as const,
            label: tr(resolvedLang, "佳明账号", "Garmin Account"),
            icon: UserCheck,
            keywords: "garmin account sso china global login sign out ticket api key 佳明 账号 登录 退出 区域 同步",
          },
          {
            id: "ble" as const,
            label: tr(resolvedLang, "蓝牙与小组件", "Bluetooth & Widgets"),
            icon: Bluetooth,
            keywords: "bluetooth ble heart rate 1hz watch oscilloscope widget menu bar 蓝牙 心率 手表 示波器 小组件",
          },
        ],
      },
      {
        label: tr(resolvedLang, "AI 教练", "AI COACH"),
        items: [
          {
            id: "ai" as const,
            label: tr(resolvedLang, "模型与存储", "Models & Storage"),
            icon: Bot,
            keywords: "ai coach model deepseek openai claude gemini ollama api key icloud storage 模型 存储 密钥",
          },
        ],
      },
      {
        label: tr(resolvedLang, "系统", "SYSTEM"),
        items: [
          {
            id: "about" as const,
            label: tr(resolvedLang, "关于", "About"),
            icon: Info,
            keywords: "about version update release changelog github issues check updates 关于 版本 更新 检查更新 仓库 反馈",
          },
        ],
      },
    ],
    [resolvedLang]
  );

  const filteredGroups = useMemo(() => {
    const q = searchQuery.trim().toLowerCase();
    if (!q) return navGroups;
    return navGroups
      .map((g) => ({
        ...g,
        items: g.items.filter(
          (item) =>
            item.label.toLowerCase().includes(q) || item.keywords.toLowerCase().includes(q)
        ),
      }))
      .filter((g) => g.items.length > 0);
  }, [navGroups, searchQuery]);

  // If search narrows down to sections that don't include current, jump to first match
  useEffect(() => {
    if (!searchQuery.trim()) return;
    const allIds = filteredGroups.flatMap((g) => g.items.map((i) => i.id));
    if (allIds.length > 0 && !allIds.includes(section)) {
      setSection(allIds[0]);
    }
  }, [searchQuery, filteredGroups, section]);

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

  const handleToggleKeepMenuBar = async (next: boolean) => {
    setKeepInMenuBarState(next);
    try {
      await setKeepInMenuBar(next);
    } catch {
      // ignore
    }
  };

  const handleToggleBleAutoStart = async (next: boolean) => {
    setBleAutoStartState(next);
    try {
      await setBleAutoStart(next);
    } catch {
      // ignore
    }
  };

  const handleRefreshWidgets = async () => {
    setRefreshingWidgets(true);
    try {
      await refreshWidgetsNow();
      onNotify?.(
        tr(resolvedLang, "已刷新 macOS 桌面小组件与菜单栏", "macOS widgets & menu bar refreshed")
      );
    } finally {
      setRefreshingWidgets(false);
    }
  };

  const skipInitial = typeof document !== "undefined" && document.hidden;
  const isBleLive = Boolean(bleHr?.isStreaming && bleHr.liveBpm != null);
  const isBleListening = Boolean(bleHr?.isListening);

  const navShortcutRows: Array<{ id: ShortcutActionId; label: string }> = [
    { id: "navToday", label: tr(resolvedLang, "今日概览", "My Day") },
    { id: "navActivities", label: tr(resolvedLang, "运动记录", "Activities") },
    { id: "navTrends", label: tr(resolvedLang, "体能趋势", "Trends") },
    { id: "navHub", label: tr(resolvedLang, "训练计划", "Training") },
    { id: "navCoach", label: tr(resolvedLang, "AI 教练", "AI Coach") },
  ];

  const actionShortcutRows: Array<{ id: ShortcutActionId; label: string }> = [
    { id: "syncNow", label: tr(resolvedLang, "立即同步佳明数据", "Sync Garmin Telemetry") },
    { id: "toggleBleHr", label: tr(resolvedLang, "切换 1Hz 蓝牙实时心率", "Toggle 1Hz BLE Live HR") },
    { id: "openPreferences", label: tr(resolvedLang, "打开偏好设置", "Open Preferences") },
  ];

  return (
    <motion.div
      initial={skipInitial ? false : { opacity: 0 }}
      animate={{ opacity: 1, transition: { duration: 0.16 } }}
      exit={{ opacity: 0, transition: { duration: 0.13 } }}
      className="fixed inset-0 z-50 apple-modal-scrim flex items-center justify-center p-6"
      onClick={() => {
        if (!authOverlayActive && !recordingAction) onClose();
      }}
    >
      <motion.div
        initial={
          skipInitial
            ? false
            : reducedMotion
            ? { opacity: 0 }
            : { opacity: 0, scale: 0.97, y: 10 }
        }
        animate={
          reducedMotion
            ? { opacity: 1, transition: { duration: 0.15 } }
            : { opacity: 1, scale: 1, y: 0, transition: MODAL_SPRING }
        }
        exit={
          reducedMotion
            ? { opacity: 0, transition: { duration: 0.12 } }
            : { opacity: 0, scale: 0.975, y: 6, transition: { duration: 0.14 } }
        }
        onClick={(e) => e.stopPropagation()}
        className="w-[860px] max-w-[92vw] h-[600px] max-h-[86vh] rounded-[20px] flex overflow-hidden apple-glass-modal carbon-modal-panel"
      >
        {/* ==================== LEFT MINIMALIST SIDEBAR (220px FIXED) ==================== */}
        <aside
          className="w-[220px] shrink-0 h-full flex flex-col border-r p-3.5"
          style={{
            background: isDarkResolved ? "rgba(13, 14, 18, 0.88)" : "rgba(244, 246, 251, 0.92)",
            borderColor: "var(--outline-soft)",
          }}
        >
          {/* Search Settings */}
          <div className="relative mb-4 shrink-0">
            <Search
              className="w-3.5 h-3.5 absolute left-3 top-1/2 -translate-y-1/2 pointer-events-none"
              style={{ color: "var(--text-muted)" }}
            />
            <input
              type="text"
              value={searchQuery}
              onChange={(e) => setSearchQuery(e.target.value)}
              placeholder={tr(resolvedLang, "搜索设置", "Search settings")}
              className="w-full pl-8 pr-3 py-1.5 rounded-full text-[12.5px] border outline-none transition-colors"
              style={{
                background: "var(--surface)",
                borderColor: "var(--outline)",
                color: "var(--text-main)",
              }}
            />
          </div>

          {/* Quiet Navigation Groups (Zero Badges, Zero Borders) */}
          <nav className="flex-1 min-h-0 overflow-y-auto space-y-4 pr-0.5">
            {filteredGroups.map((group) => (
              <div key={group.label} className="space-y-0.5">
                <div
                  className="px-2.5 pb-1 text-[10px] font-semibold tracking-wider uppercase select-none"
                  style={{ color: "var(--text-muted)" }}
                >
                  {group.label}
                </div>
                {group.items.map((item) => {
                  const Icon = item.icon;
                  const active = section === item.id;
                  return (
                    <button
                      key={item.id}
                      type="button"
                      onClick={() => {
                        setRecordingAction(null);
                        setShortcutConflict(null);
                        setSection(item.id);
                      }}
                      className="w-full px-2.5 py-1.5 rounded-lg text-[13px] flex items-center gap-2.5 text-left transition-colors duration-120 cursor-pointer"
                      style={{
                        background: active
                          ? isDarkResolved
                            ? "rgba(255, 255, 255, 0.085)"
                            : "rgba(15, 23, 42, 0.075)"
                          : "transparent",
                        color: active ? "var(--text-main)" : "var(--text-sub)",
                        fontWeight: active ? 500 : 400,
                      }}
                    >
                      <Icon
                        className="w-3.5 h-3.5 shrink-0"
                        style={{ color: active ? "var(--text-main)" : "var(--text-muted)" }}
                      />
                      <span className="truncate flex-1">{item.label}</span>
                      {item.id === "about" && updateResult?.status === "available" && (
                        <span
                          className="w-1.5 h-1.5 rounded-full shrink-0"
                          style={{
                            background: "var(--primary)",
                            boxShadow: "0 0 6px rgba(255, 85, 65, 0.55)",
                          }}
                        />
                      )}
                    </button>
                  );
                })}
              </div>
            ))}
          </nav>

          {/* Bottom Quiet User Profile */}
          <div
            className="pt-3 mt-2 border-t flex items-center gap-2.5 shrink-0 px-1"
            style={{ borderColor: "var(--outline-soft)" }}
          >
            {snapshot.userAvatarUrl && !avatarFailed ? (
              <img
                src={snapshot.userAvatarUrl}
                alt={snapshot.userFullName}
                onError={() => setAvatarFailed(true)}
                className="w-7 h-7 rounded-full object-cover border shrink-0"
                style={{ borderColor: "var(--outline)" }}
              />
            ) : (
              <div
                className="w-7 h-7 rounded-full flex items-center justify-center text-[11px] font-semibold border shrink-0"
                style={{ background: "var(--surface-hi)", borderColor: "var(--outline)" }}
              >
                {snapshot.userInitial}
              </div>
            )}
            <div className="min-w-0 flex-1">
              <div className="text-[12px] font-medium truncate" style={{ color: "var(--text-main)" }}>
                {localizeText(snapshot.userFullName.split("·")[0].trim(), resolvedLang)}
              </div>
              <div className="text-[10.5px] mono truncate" style={{ color: "var(--text-muted)" }}>
                {snapshot.isConnected
                  ? localizeText(snapshot.deviceShortLabel || snapshot.deviceModelCode, resolvedLang)
                  : tr(resolvedLang, "未连接佳明", "Not signed in")}
              </div>
            </div>
          </div>
        </aside>

        {/* ==================== RIGHT CONTENT STAGE (FIXED HEIGHT, INDEPENDENT SCROLL) ==================== */}
        <div
          className="flex-1 min-w-0 h-full flex flex-col relative overflow-hidden"
          style={{
            background: isDarkResolved ? "rgba(18, 19, 25, 0.94)" : "rgba(255, 255, 255, 0.96)",
          }}
        >
          {/* Minimal Top-Right Close Button */}
          <button
            type="button"
            onClick={() => {
              setRecordingAction(null);
              onClose();
            }}
            aria-label={tr(resolvedLang, "关闭偏好设置", "Close Preferences")}
            className="absolute top-4 right-5 z-10 w-7 h-7 rounded-lg flex items-center justify-center cursor-pointer transition-opacity opacity-60 hover:opacity-100"
            style={{ color: "var(--text-main)" }}
          >
            <X className="w-4 h-4" />
          </button>

          <div className="flex-1 min-h-0 overflow-y-auto px-9 pt-7 pb-9 space-y-6">
            {/* ==================== SECTION 1: GENERAL ==================== */}
            {section === "general" && (
              <>
                <div>
                  <h2 className="text-[20px] font-semibold tracking-tight">
                    {tr(resolvedLang, "通用", "General")}
                  </h2>
                  <p className="text-[12.5px] mt-1" style={{ color: "var(--text-sub)" }}>
                    {tr(
                      resolvedLang,
                      "配置语言、外观基调、自动同步与菜单栏常驻行为。",
                      "Configure language, visual baseline, auto-sync, and menu bar behavior."
                    )}
                  </p>
                </div>

                {/* Appearance Quick Cards (Antigravity 2-card selection with Ignition Red rim) */}
                <div className="space-y-2.5">
                  <div className="text-[12.5px] font-medium" style={{ color: "var(--text-main)" }}>
                    {tr(resolvedLang, "外观涂装", "Theme")}
                  </div>
                  <div className="grid grid-cols-2 gap-3">
                    {(
                      [
                        {
                          mode: "light" as const,
                          icon: Sun,
                          title: tr(resolvedLang, "赛道钛白", "Track Titanium"),
                          desc: tr(
                            resolvedLang,
                            "浅色高对比钛白表面，适合日间明亮桌面环境。",
                            "Crisp light titanium surface designed for bright daytime setups."
                          ),
                        },
                        {
                          mode: "dark" as const,
                          icon: Moon,
                          title: tr(resolvedLang, "碳纤暗黑", "Carbon Dark"),
                          desc: tr(
                            resolvedLang,
                            "深色锻造碳纤仪表盘，机车点火红高亮遥测视觉。",
                            "Deep forged-carbon cockpit with motorsport ignition red accents."
                          ),
                        },
                      ] as const
                    ).map((card) => {
                      const active =
                        appearanceMode === card.mode ||
                        (appearanceMode === "system" &&
                          ((card.mode === "dark" && isDarkResolved) ||
                            (card.mode === "light" && !isDarkResolved)));
                      const Icon = card.icon;
                      return (
                        <button
                          key={card.mode}
                          type="button"
                          onClick={() => onChangeAppearance(card.mode)}
                          className="p-4 rounded-xl border text-left transition-colors duration-150 cursor-pointer carbon-press"
                          style={{
                            background: active ? "rgba(255, 85, 65, 0.06)" : "var(--surface)",
                            borderColor: active ? "var(--primary)" : "var(--outline)",
                          }}
                        >
                          <Icon
                            className="w-4 h-4 mb-2.5"
                            style={{ color: active ? "var(--text-main)" : "var(--text-sub)" }}
                          />
                          <div className="text-[13.5px] font-semibold" style={{ color: "var(--text-main)" }}>
                            {card.title}
                          </div>
                          <div className="text-[11.5px] leading-relaxed mt-1" style={{ color: "var(--text-sub)" }}>
                            {card.desc}
                          </div>
                        </button>
                      );
                    })}
                  </div>
                </div>

                {/* Language & Sync Freshness */}
                <div className="space-y-2.5">
                  <div className="text-[12.5px] font-medium" style={{ color: "var(--text-main)" }}>
                    {tr(resolvedLang, "语言与同步", "Language & Sync")}
                  </div>
                  <div
                    className="rounded-xl border divide-y overflow-hidden"
                    style={{
                      background: "var(--surface)",
                      borderColor: "var(--outline)",
                    }}
                  >
                    <div
                      className="px-4 py-3.5 flex items-center justify-between gap-4"
                      style={{ borderColor: "var(--outline-soft)" }}
                    >
                      <div className="min-w-0">
                        <div className="text-[13px] font-medium">
                          {tr(resolvedLang, "显示语言", "Display Language")}
                        </div>
                        <div className="text-[11.5px] mt-0.5" style={{ color: "var(--text-sub)" }}>
                          {tr(resolvedLang, "默认跟随系统，非中英环境回退英文。", "Follows system locale with English fallback.")}
                        </div>
                      </div>
                      <MinimalSegmented
                        value={langMode}
                        onChange={onChangeLangMode}
                        options={[
                          { value: "system", label: tr(resolvedLang, "跟随系统", "System") },
                          { value: "zh", label: "中文" },
                          { value: "en", label: "EN" },
                        ]}
                      />
                    </div>

                    <div
                      className="px-4 py-3.5 flex items-center justify-between gap-4"
                      style={{ borderColor: "var(--outline-soft)" }}
                    >
                      <div className="min-w-0">
                        <div className="text-[13px] font-medium">
                          {tr(resolvedLang, "前台自动保鲜间隔", "Foreground Auto-Refresh")}
                        </div>
                        <div className="text-[11.5px] mt-0.5" style={{ color: "var(--text-sub)" }}>
                          {tr(resolvedLang, "窗口聚焦时自动增量同步佳明最新数据的频率。", "Incremental Garmin sync cadence while app is active.")}
                        </div>
                      </div>
                      <MinimalSegmented
                        value={appPrefs.foregroundStaleSeconds}
                        onChange={(v) => onChangeAppPrefs({ ...appPrefs, foregroundStaleSeconds: v })}
                        options={[
                          { value: 60, label: "1m" },
                          { value: 90, label: "90s" },
                          { value: 180, label: "3m" },
                          { value: 300, label: "5m" },
                        ]}
                      />
                    </div>
                  </div>
                </div>

                {/* Application Behavior */}
                <div className="space-y-2.5">
                  <div className="text-[12.5px] font-medium" style={{ color: "var(--text-main)" }}>
                    {tr(resolvedLang, "应用行为", "Application")}
                  </div>
                  <div
                    className="rounded-xl border divide-y overflow-hidden"
                    style={{ background: "var(--surface)", borderColor: "var(--outline)" }}
                  >
                    <div
                      className="px-4 py-3.5 flex items-center justify-between gap-4"
                      style={{ borderColor: "var(--outline-soft)" }}
                    >
                      <div className="min-w-0">
                        <div className="text-[13px] font-medium">
                          {tr(resolvedLang, "启动时自动静默同步", "Auto-sync on launch")}
                        </div>
                        <div className="text-[11.5px] mt-0.5" style={{ color: "var(--text-sub)" }}>
                          {tr(resolvedLang, "打开应用后自动增量拉取当日生理与最新运动记录。", "Incrementally fetch today's biometrics immediately on launch.")}
                        </div>
                      </div>
                      <MinimalSwitch
                        checked={appPrefs.autoSyncOnLaunch}
                        onChange={(v) => onChangeAppPrefs({ ...appPrefs, autoSyncOnLaunch: v })}
                        ariaLabel={tr(resolvedLang, "启动时自动静默同步", "Auto-sync on launch")}
                      />
                    </div>

                    <div
                      className="px-4 py-3.5 flex items-center justify-between gap-4"
                      style={{ borderColor: "var(--outline-soft)" }}
                    >
                      <div className="min-w-0">
                        <div className="text-[13px] font-medium">
                          {tr(resolvedLang, "常驻顶部菜单栏", "Keep in menu bar")}
                        </div>
                        <div className="text-[11.5px] mt-0.5" style={{ color: "var(--text-sub)" }}>
                          {tr(resolvedLang, "关闭主窗口后保持后台运行，并在菜单栏实时显示核心指标。", "Stay accessible in the menu bar when the main window is closed.")}
                        </div>
                      </div>
                      <MinimalSwitch
                        checked={keepInMenuBar}
                        onChange={handleToggleKeepMenuBar}
                        ariaLabel={tr(resolvedLang, "常驻顶部菜单栏", "Keep in menu bar")}
                      />
                    </div>
                  </div>
                </div>
              </>
            )}

            {/* ==================== SECTION 2: APPEARANCE ==================== */}
            {section === "appearance" && (
              <>
                <div>
                  <h2 className="text-[20px] font-semibold tracking-tight">
                    {tr(resolvedLang, "外观", "Appearance")}
                  </h2>
                  <p className="text-[12.5px] mt-1" style={{ color: "var(--text-sub)" }}>
                    {tr(
                      resolvedLang,
                      "调整主题跟随策略、空间排版密度、碳纤材质与弹簧动效。",
                      "Customize theme switching, spatial density, carbon surface weave, and spring motion."
                    )}
                  </p>
                </div>

                <div className="space-y-2.5">
                  <div className="text-[12.5px] font-medium" style={{ color: "var(--text-main)" }}>
                    {tr(resolvedLang, "排版密度", "Layout Density")}
                  </div>
                  <div className="grid grid-cols-2 gap-3">
                    {(
                      [
                        {
                          val: "spacious" as const,
                          title: tr(resolvedLang, "大气舒展", "Spacious"),
                          desc: tr(resolvedLang, "推荐大屏使用，数据卡片留白更通透。", "Generous breathing room tailored for desktop displays."),
                        },
                        {
                          val: "compact" as const,
                          title: tr(resolvedLang, "高密数据", "Compact"),
                          desc: tr(resolvedLang, "收紧边距，在中小屏幕展示更多遥测信息。", "Tighter spacing to fit more telemetry per viewport."),
                        },
                      ] as const
                    ).map((opt) => {
                      const active = designPrefs.density === opt.val;
                      return (
                        <button
                          key={opt.val}
                          type="button"
                          onClick={() => onChangeDesignPrefs({ ...designPrefs, density: opt.val })}
                          className="p-4 rounded-xl border text-left transition-colors cursor-pointer carbon-press"
                          style={{
                            background: active ? "rgba(255, 85, 65, 0.06)" : "var(--surface)",
                            borderColor: active ? "var(--primary)" : "var(--outline)",
                          }}
                        >
                          <div className="text-[13.5px] font-semibold">{opt.title}</div>
                          <div className="text-[11.5px] mt-1 leading-relaxed" style={{ color: "var(--text-sub)" }}>
                            {opt.desc}
                          </div>
                        </button>
                      );
                    })}
                  </div>
                </div>

                <div className="space-y-2.5">
                  <div className="text-[12.5px] font-medium" style={{ color: "var(--text-main)" }}>
                    {tr(resolvedLang, "材质与动效", "Surface & Motion")}
                  </div>
                  <div
                    className="rounded-xl border divide-y overflow-hidden"
                    style={{ background: "var(--surface)", borderColor: "var(--outline)" }}
                  >
                    <div
                      className="px-4 py-3.5 flex items-center justify-between gap-4"
                      style={{ borderColor: "var(--outline-soft)" }}
                    >
                      <div className="min-w-0">
                        <div className="text-[13px] font-medium">
                          {tr(resolvedLang, "外观模式", "Color Scheme")}
                        </div>
                        <div className="text-[11.5px] mt-0.5" style={{ color: "var(--text-sub)" }}>
                          {tr(resolvedLang, "可选择自动跟随 macOS 深浅色或固定主题。", "Match macOS appearance automatically or lock dark/light.")}
                        </div>
                      </div>
                      <MinimalSegmented
                        value={appearanceMode}
                        onChange={onChangeAppearance}
                        options={[
                          { value: "system", label: tr(resolvedLang, "跟随系统", "Auto") },
                          { value: "dark", label: tr(resolvedLang, "碳纤暗黑", "Dark") },
                          { value: "light", label: tr(resolvedLang, "赛道钛白", "Light") },
                        ]}
                      />
                    </div>

                    <div
                      className="px-4 py-3.5 flex items-center justify-between gap-4"
                      style={{ borderColor: "var(--outline-soft)" }}
                    >
                      <div className="min-w-0">
                        <div className="text-[13px] font-medium">
                          {tr(resolvedLang, "碳纤编织底纹", "Carbon Fiber Weave")}
                        </div>
                        <div className="text-[11.5px] mt-0.5" style={{ color: "var(--text-sub)" }}>
                          {tr(resolvedLang, "在核心仪表卡片表面保留细腻的斜向编织质感。", "Subtle diagonal carbon texture on key telemetry panels.")}
                        </div>
                      </div>
                      <MinimalSwitch
                        checked={designPrefs.showCarbonWeave}
                        onChange={(v) => onChangeDesignPrefs({ ...designPrefs, showCarbonWeave: v })}
                        ariaLabel={tr(resolvedLang, "碳纤编织底纹", "Carbon Fiber Weave")}
                      />
                    </div>

                    <div
                      className="px-4 py-3.5 flex items-center justify-between gap-4"
                      style={{ borderColor: "var(--outline-soft)" }}
                    >
                      <div className="min-w-0">
                        <div className="text-[13px] font-medium">
                          {tr(resolvedLang, "物理弹簧动效", "Fluid Spring Motion")}
                        </div>
                        <div className="text-[11.5px] mt-0.5" style={{ color: "var(--text-sub)" }}>
                          {tr(resolvedLang, "关闭后将减弱进场位移与弹性缩放过渡。", "Disable to reduce entrance transitions and spring scaling.")}
                        </div>
                      </div>
                      <MinimalSwitch
                        checked={designPrefs.motionPref === "fluid"}
                        onChange={(v) =>
                          onChangeDesignPrefs({
                            ...designPrefs,
                            motionPref: v ? "fluid" : "reduced",
                          })
                        }
                        ariaLabel={tr(resolvedLang, "物理弹簧动效", "Fluid Spring Motion")}
                      />
                    </div>
                  </div>
                </div>
              </>
            )}

            {/* ==================== SECTION 3: KEYBOARD SHORTCUTS ==================== */}
            {section === "shortcuts" && (
              <>
                <div className="flex items-end justify-between gap-4 pr-6">
                  <div>
                    <h2 className="text-[20px] font-semibold tracking-tight">
                      {tr(resolvedLang, "快捷键", "Keyboard Shortcuts")}
                    </h2>
                    <p className="text-[12.5px] mt-1" style={{ color: "var(--text-sub)" }}>
                      {tr(
                        resolvedLang,
                        "点击右侧按键即可录制自定义组合键，按 Esc 取消录制。",
                        "Click any keycap to record a custom shortcut, or press Esc to cancel."
                      )}
                    </p>
                  </div>
                  <button
                    type="button"
                    onClick={() => {
                      setRecordingAction(null);
                      setShortcutConflict(null);
                      onChangeShortcuts({ ...DEFAULT_SHORTCUTS });
                      onNotify?.(tr(resolvedLang, "已恢复全部默认快捷键", "Default shortcuts restored"));
                    }}
                    className="text-[12px] font-medium cursor-pointer hover:underline shrink-0"
                    style={{ color: "var(--text-sub)" }}
                  >
                    {tr(resolvedLang, "恢复默认", "Reset defaults")}
                  </button>
                </div>

                {shortcutConflict && (
                  <div
                    className="px-3.5 py-2 rounded-lg border text-[12px]"
                    style={{
                      background: "rgba(255, 85, 65, 0.08)",
                      borderColor: "rgba(255, 85, 65, 0.4)",
                      color: "var(--primary)",
                    }}
                  >
                    {shortcutConflict}
                  </div>
                )}

                {/* Hold-Command Overlay Toggle */}
                <div className="space-y-2.5">
                  <div className="text-[12.5px] font-medium" style={{ color: "var(--text-main)" }}>
                    {tr(resolvedLang, "浮层提示", "Overlay")}
                  </div>
                  <div
                    className="rounded-xl border px-4 py-3.5 flex items-center justify-between gap-4"
                    style={{ background: "var(--surface)", borderColor: "var(--outline)" }}
                  >
                    <div className="min-w-0">
                      <div className="text-[13px] font-medium">
                        {tr(
                          resolvedLang,
                          isMac ? "按住 ⌘ 显示快捷键浮层" : "按住 Ctrl 显示快捷键浮层",
                          isMac ? "Hold ⌘ to show shortcut overlays" : "Hold Ctrl to show shortcut overlays"
                        )}
                      </div>
                      <div className="text-[11.5px] mt-0.5" style={{ color: "var(--text-sub)" }}>
                        {tr(
                          resolvedLang,
                          "平时主界面隐藏按键角标，长按修饰键时在导航与操作键上浮现提示。",
                          "Keep the workspace clean by default and reveal floating keycaps while holding the modifier key."
                        )}
                      </div>
                    </div>
                    <MinimalSwitch
                      checked={appPrefs.holdCmdOverlay}
                      onChange={(v) => onChangeAppPrefs({ ...appPrefs, holdCmdOverlay: v })}
                      ariaLabel={tr(resolvedLang, "按住修饰键显示快捷键浮层", "Hold modifier to show shortcuts")}
                    />
                  </div>
                </div>

                {/* Workspace Navigation Shortcuts */}
                <div className="space-y-2.5">
                  <div className="text-[12.5px] font-medium" style={{ color: "var(--text-main)" }}>
                    {tr(resolvedLang, "页面导航", "Navigation")}
                  </div>
                  <div
                    className="rounded-xl border divide-y overflow-hidden"
                    style={{ background: "var(--surface)", borderColor: "var(--outline)" }}
                  >
                    {navShortcutRows.map((row) => {
                      const isRec = recordingAction === row.id;
                      return (
                        <div
                          key={row.id}
                          className="px-4 py-3 flex items-center justify-between gap-4"
                          style={{ borderColor: "var(--outline-soft)" }}
                        >
                          <span className="text-[13px] font-medium">{row.label}</span>
                          <button
                            type="button"
                            onClick={() => {
                              setShortcutConflict(null);
                              setRecordingAction(isRec ? null : row.id);
                            }}
                            className="px-2.5 py-1 rounded-md border mono text-[12px] font-medium cursor-pointer transition-colors min-w-[54px] text-center"
                            style={{
                              background: isRec ? "rgba(255, 85, 65, 0.1)" : "var(--bg-subpanel)",
                              borderColor: isRec ? "var(--primary)" : "var(--outline)",
                              color: isRec ? "var(--primary)" : "var(--text-main)",
                            }}
                          >
                            {isRec
                              ? tr(resolvedLang, "按下组合键…", "Press keys…")
                              : formatShortcutBadge(shortcuts[row.id], isMac)}
                          </button>
                        </div>
                      );
                    })}
                  </div>
                </div>

                {/* Quick Actions Shortcuts */}
                <div className="space-y-2.5">
                  <div className="text-[12.5px] font-medium" style={{ color: "var(--text-main)" }}>
                    {tr(resolvedLang, "快捷操作", "Actions")}
                  </div>
                  <div
                    className="rounded-xl border divide-y overflow-hidden"
                    style={{ background: "var(--surface)", borderColor: "var(--outline)" }}
                  >
                    {actionShortcutRows.map((row) => {
                      const isRec = recordingAction === row.id;
                      return (
                        <div
                          key={row.id}
                          className="px-4 py-3 flex items-center justify-between gap-4"
                          style={{ borderColor: "var(--outline-soft)" }}
                        >
                          <span className="text-[13px] font-medium">{row.label}</span>
                          <button
                            type="button"
                            onClick={() => {
                              setShortcutConflict(null);
                              setRecordingAction(isRec ? null : row.id);
                            }}
                            className="px-2.5 py-1 rounded-md border mono text-[12px] font-medium cursor-pointer transition-colors min-w-[54px] text-center"
                            style={{
                              background: isRec ? "rgba(255, 85, 65, 0.1)" : "var(--bg-subpanel)",
                              borderColor: isRec ? "var(--primary)" : "var(--outline)",
                              color: isRec ? "var(--primary)" : "var(--text-main)",
                            }}
                          >
                            {isRec
                              ? tr(resolvedLang, "按下组合键…", "Press keys…")
                              : formatShortcutBadge(shortcuts[row.id], isMac)}
                          </button>
                        </div>
                      );
                    })}

                    <div
                      className="px-4 py-3 flex items-center justify-between gap-4"
                      style={{ borderColor: "var(--outline-soft)" }}
                    >
                      <span className="text-[13px] font-medium" style={{ color: "var(--text-sub)" }}>
                        {tr(resolvedLang, "撤销力量组数 / 日历排程", "Undo set edit / calendar plan")}
                      </span>
                      <span
                        className="px-2.5 py-1 rounded-md border mono text-[12px]"
                        style={{
                          background: "var(--bg-subpanel)",
                          borderColor: "var(--outline-soft)",
                          color: "var(--text-muted)",
                        }}
                      >
                        {isMac ? "⌘Z" : "Ctrl+Z"}
                      </span>
                    </div>

                    <div
                      className="px-4 py-3 flex items-center justify-between gap-4"
                      style={{ borderColor: "var(--outline-soft)" }}
                    >
                      <span className="text-[13px] font-medium" style={{ color: "var(--text-sub)" }}>
                        {tr(resolvedLang, "关闭弹窗 / 退出全屏曲线", "Close modal / fullscreen chart")}
                      </span>
                      <span
                        className="px-2.5 py-1 rounded-md border mono text-[12px]"
                        style={{
                          background: "var(--bg-subpanel)",
                          borderColor: "var(--outline-soft)",
                          color: "var(--text-muted)",
                        }}
                      >
                        Esc
                      </span>
                    </div>
                  </div>
                </div>
              </>
            )}

            {/* ==================== SECTION 4: GARMIN ACCOUNT ==================== */}
            {section === "account" && (
              <>
                <div>
                  <h2 className="text-[20px] font-semibold tracking-tight">
                    {tr(resolvedLang, "佳明账号", "Garmin Account")}
                  </h2>
                  <p className="text-[12.5px] mt-1" style={{ color: "var(--text-sub)" }}>
                    {tr(
                      resolvedLang,
                      "支持佳明中国区（garmin.cn）与国际区（garmin.com）官方安全授权直连。",
                      "Direct OAuth2 connection to Garmin China (garmin.cn) or Garmin Global (garmin.com)."
                    )}
                  </p>
                </div>

                {snapshot.isConnected ? (
                  <div
                    className="rounded-xl border divide-y overflow-hidden"
                    style={{ background: "var(--surface)", borderColor: "var(--outline)" }}
                  >
                    <div
                      className="p-4 flex items-center justify-between gap-3"
                      style={{ borderColor: "var(--outline-soft)" }}
                    >
                      <div className="flex items-center gap-3 min-w-0">
                        {snapshot.userAvatarUrl && !avatarFailed ? (
                          <img
                            src={snapshot.userAvatarUrl}
                            alt={snapshot.userFullName}
                            onError={() => setAvatarFailed(true)}
                            className="w-10 h-10 rounded-full object-cover border shrink-0"
                            style={{ borderColor: "var(--outline)" }}
                          />
                        ) : (
                          <div
                            className="w-10 h-10 rounded-full flex items-center justify-center text-sm font-semibold border shrink-0"
                            style={{ background: "var(--surface-hi)", borderColor: "var(--outline)" }}
                          >
                            {snapshot.userInitial}
                          </div>
                        )}
                        <div className="min-w-0">
                          <div className="text-[14px] font-semibold truncate">{snapshot.userFullName}</div>
                          <div className="text-[11.5px] mono flex items-center gap-1.5 mt-0.5" style={{ color: "var(--secondary)" }}>
                            <span className="w-1.5 h-1.5 rounded-full inline-block" style={{ background: "var(--secondary)" }} />
                            <span>
                              {tr(
                                resolvedLang,
                                `已连接 · ${snapshot.region === "global" ? "garmin.com" : "garmin.cn"} · ${snapshot.deviceShortLabel || snapshot.deviceModelCode}`,
                                `Connected · ${snapshot.region === "global" ? "garmin.com" : "garmin.cn"} · ${snapshot.deviceShortLabel || snapshot.deviceModelCode}`
                              )}
                            </span>
                          </div>
                        </div>
                      </div>
                      <button
                        type="button"
                        disabled={busy || authOverlayActive}
                        onClick={handleDisconnect}
                        className="px-3 py-1.5 rounded-lg text-[12px] font-medium flex items-center gap-1.5 border border-red-500/35 text-red-400 cursor-pointer carbon-press shrink-0 disabled:opacity-50"
                      >
                        <LogOut className="w-3.5 h-3.5" />
                        <span>{tr(resolvedLang, "退出登录", "Sign Out")}</span>
                      </button>
                    </div>

                    <div
                      className="px-4 py-3.5 flex items-center justify-between gap-4"
                      style={{ borderColor: "var(--outline-soft)" }}
                    >
                      <div className="min-w-0">
                        <div className="text-[13px] font-medium">
                          {tr(resolvedLang, "校验授权并全量同步", "Verify session & full sync")}
                        </div>
                        <div className="text-[11.5px] mt-0.5" style={{ color: "var(--text-sub)" }}>
                          {tr(resolvedLang, "立即刷新 OAuth 凭证并重新拉取所有遥测曲线。", "Validate OAuth token and refresh all telemetry series.")}
                        </div>
                      </div>
                      <button
                        type="button"
                        disabled={busy || authOverlayActive}
                        onClick={handleVerifyActiveSession}
                        className="px-3 py-1.5 rounded-lg border text-[12px] font-medium flex items-center gap-1.5 cursor-pointer carbon-press shrink-0 disabled:opacity-50"
                        style={{
                          background: "var(--surface-hi)",
                          borderColor: "var(--outline)",
                          color: "var(--text-main)",
                        }}
                      >
                        <ShieldCheck className="w-3.5 h-3.5" style={{ color: "var(--secondary)" }} />
                        <span>{tr(resolvedLang, "校验并同步", "Verify & Sync")}</span>
                      </button>
                    </div>
                  </div>
                ) : (
                  <div className="space-y-4">
                    <div className="space-y-2.5">
                      <div className="text-[12.5px] font-medium" style={{ color: "var(--text-main)" }}>
                        {tr(resolvedLang, "选择服务区", "Region")}
                      </div>
                      <div className="grid grid-cols-2 gap-3">
                        {(
                          [
                            {
                              id: "china" as const,
                              title: tr(resolvedLang, "佳明中国区", "Garmin China"),
                              host: "sso.garmin.cn",
                            },
                            {
                              id: "global" as const,
                              title: tr(resolvedLang, "佳明国际区", "Garmin Global"),
                              host: "sso.garmin.com",
                            },
                          ] as const
                        ).map((opt) => {
                          const active = region === opt.id;
                          return (
                            <button
                              key={opt.id}
                              type="button"
                              onClick={() => setRegion(opt.id)}
                              className="p-3.5 rounded-xl border text-left transition-colors cursor-pointer carbon-press"
                              style={{
                                background: active ? "rgba(255, 85, 65, 0.06)" : "var(--surface)",
                                borderColor: active ? "var(--primary)" : "var(--outline)",
                              }}
                            >
                              <div className="text-[13.5px] font-semibold">{opt.title}</div>
                              <div className="text-[11px] mono mt-0.5" style={{ color: "var(--text-muted)" }}>
                                {opt.host}
                              </div>
                            </button>
                          );
                        })}
                      </div>
                    </div>

                    <div
                      className="rounded-xl border p-4 space-y-3"
                      style={{ background: "var(--surface)", borderColor: "var(--outline)" }}
                    >
                      <div className="text-[12.5px] leading-relaxed" style={{ color: "var(--text-sub)" }}>
                        {tr(
                          resolvedLang,
                          `弹出官方 ${region === "china" ? "sso.garmin.cn" : "sso.garmin.com"} 安全登录窗口，验证成功后自动关闭并同步全部生理与运动记录。`,
                          `Sign in via official ${region === "china" ? "sso.garmin.cn" : "sso.garmin.com"} window with automatic OAuth2 telemetry sync.`
                        )}
                      </div>
                      {ssoStatus && (
                        <div className="text-[11.5px] mono" style={{ color: "var(--secondary)" }}>
                          {ssoStatus}
                        </div>
                      )}
                      <button
                        type="button"
                        disabled={busy || authOverlayActive}
                        onClick={handleOpenSso}
                        className="w-full py-2.5 rounded-xl font-semibold text-[13px] cursor-pointer carbon-press disabled:opacity-50"
                        style={{ background: "var(--primary)", color: "var(--on-primary)" }}
                      >
                        {busy
                          ? tr(resolvedLang, "正在打开安全登录窗口…", "Opening secure sign-in…")
                          : tr(
                              resolvedLang,
                              `登录 ${region === "china" ? "佳明中国区" : "佳明国际区"}`,
                              `Sign in to ${region === "china" ? "Garmin China" : "Garmin Global"}`
                            )}
                      </button>
                    </div>
                  </div>
                )}

                {/* Collapsible Advanced Manual Token Auth */}
                <div
                  className="rounded-xl border overflow-hidden"
                  style={{ background: "var(--surface)", borderColor: "var(--outline)" }}
                >
                  <button
                    type="button"
                    onClick={() => setShowManualAuth((v) => !v)}
                    className="w-full px-4 py-3 flex items-center justify-between text-[12.5px] font-medium cursor-pointer"
                    style={{ color: "var(--text-sub)" }}
                  >
                    <span>{tr(resolvedLang, "高级：使用 ST 票据 / API Key / Bearer 手动接入", "Advanced: Manual Ticket / API Key / Bearer")}</span>
                    {showManualAuth ? <ChevronDown className="w-4 h-4" /> : <ChevronRight className="w-4 h-4" />}
                  </button>
                  {showManualAuth && (
                    <div
                      className="px-4 pb-4 pt-2 border-t space-y-3"
                      style={{ borderColor: "var(--outline-soft)" }}
                    >
                      <MinimalSegmented
                        value={authTab}
                        onChange={setAuthTab}
                        options={[
                          { value: "ticket", label: "ST Ticket" },
                          { value: "apikey", label: "API Key" },
                          { value: "bearer", label: "Bearer" },
                        ]}
                      />
                      <div className="flex gap-2">
                        <input
                          type="text"
                          value={inputVal}
                          onChange={(e) => setInputVal(e.target.value)}
                          placeholder={
                            authTab === "ticket"
                              ? "ST-xxxxxxxx..."
                              : authTab === "apikey"
                              ? "Garmin Personal API Key"
                              : "eyJhbGciOi..."
                          }
                          className="flex-1 px-3 py-2 rounded-lg text-xs mono border outline-none"
                          style={{
                            background: "var(--bg-subpanel)",
                            borderColor: "var(--outline)",
                            color: "var(--text-main)",
                          }}
                        />
                        <button
                          type="button"
                          disabled={busy || !inputVal.trim()}
                          onClick={handleManualConnect}
                          className="px-4 py-2 rounded-lg text-xs font-semibold cursor-pointer carbon-press disabled:opacity-40"
                          style={{ background: "var(--primary)", color: "var(--on-primary)" }}
                        >
                          {tr(resolvedLang, "连接", "Connect")}
                        </button>
                      </div>
                    </div>
                  )}
                </div>

                {(error || ssoError) && (
                  <div
                    className="text-[12px] px-3.5 py-2.5 rounded-lg border"
                    style={{
                      background: "rgba(255, 85, 65, 0.08)",
                      borderColor: "rgba(255, 85, 65, 0.35)",
                      color: "var(--primary)",
                    }}
                  >
                    {error || ssoError}
                  </div>
                )}
              </>
            )}

            {/* ==================== SECTION 5: BLUETOOTH & WIDGETS ==================== */}
            {section === "ble" && (
              <>
                <div>
                  <h2 className="text-[20px] font-semibold tracking-tight">
                    {tr(resolvedLang, "蓝牙与小组件", "Bluetooth & Widgets")}
                  </h2>
                  <p className="text-[12.5px] mt-1" style={{ color: "var(--text-sub)" }}>
                    {tr(
                      resolvedLang,
                      "管理佳明手表 1Hz 蓝牙实时心率直连（BLE 0x180D）与 macOS 原生小组件刷新。",
                      "Configure 1Hz Garmin BLE Heart Rate streaming (0x180D) and macOS WidgetKit sync."
                    )}
                  </p>
                </div>

                <div className="space-y-2.5">
                  <div className="text-[12.5px] font-medium" style={{ color: "var(--text-main)" }}>
                    {tr(resolvedLang, "实时心率广播 (BLE 0x180D)", "Live Heart Rate (BLE 0x180D)")}
                  </div>
                  <div
                    className="rounded-xl border divide-y overflow-hidden"
                    style={{ background: "var(--surface)", borderColor: "var(--outline)" }}
                  >
                    <div
                      className="px-4 py-3.5 flex items-center justify-between gap-4"
                      style={{ borderColor: "var(--outline-soft)" }}
                    >
                      <div className="min-w-0">
                        <div className="text-[13px] font-medium">
                          {tr(resolvedLang, "当前连接状态", "Connection Status")}
                        </div>
                        <div
                          className="text-[11.5px] mono mt-0.5"
                          style={{
                            color: isBleLive
                              ? "var(--primary)"
                              : isBleListening
                              ? "var(--secondary)"
                              : "var(--text-sub)",
                          }}
                        >
                          {isBleLive
                            ? tr(
                                resolvedLang,
                                `● ${bleHr?.deviceName || "Garmin"} · ${bleHr?.liveBpm} bpm 实时接收中`,
                                `● ${bleHr?.deviceName || "Garmin"} · ${bleHr?.liveBpm} bpm streaming`
                              )
                            : isBleListening
                            ? tr(resolvedLang, "正在扫描手表「心率推送」广播…", "Scanning for Garmin HR Broadcast…")
                            : tr(resolvedLang, "未开启（在手表开启「心率推送」后点击连接）", "Idle (enable Broadcast HR on your watch)")}
                        </div>
                      </div>
                      {onToggleBleHr && (
                        <button
                          type="button"
                          onClick={onToggleBleHr}
                          className="px-3.5 py-1.5 rounded-lg text-[12px] font-medium cursor-pointer carbon-press shrink-0"
                          style={
                            isBleListening
                              ? {
                                  background: "var(--surface-hi)",
                                  border: "1px solid var(--outline)",
                                  color: "var(--text-main)",
                                }
                              : {
                                  background: "var(--primary)",
                                  color: "var(--on-primary)",
                                }
                          }
                        >
                          {isBleListening
                            ? tr(resolvedLang, "停止监听", "Stop")
                            : tr(resolvedLang, "开始监听", "Connect")}
                        </button>
                      )}
                    </div>

                    <div
                      className="px-4 py-3.5 flex items-center justify-between gap-4"
                      style={{ borderColor: "var(--outline-soft)" }}
                    >
                      <div className="min-w-0">
                        <div className="text-[13px] font-medium">
                          {tr(resolvedLang, "启动时自动开启蓝牙监听", "Auto-listen on launch")}
                        </div>
                        <div className="text-[11.5px] mt-0.5" style={{ color: "var(--text-sub)" }}>
                          {tr(resolvedLang, "打开应用后自动监听附近佳明手表的心率推送广播。", "Automatically start BLE 0x180D scanning on app launch.")}
                        </div>
                      </div>
                      <MinimalSwitch
                        checked={bleAutoStart}
                        onChange={handleToggleBleAutoStart}
                        ariaLabel={tr(resolvedLang, "启动时自动开启蓝牙监听", "Auto-listen on launch")}
                      />
                    </div>

                    <div
                      className="px-4 py-3.5 flex items-center justify-between gap-4"
                      style={{ borderColor: "var(--outline-soft)" }}
                    >
                      <div className="min-w-0">
                        <div className="text-[13px] font-medium">
                          {tr(resolvedLang, "示波器时间窗口", "Oscilloscope Window")}
                        </div>
                        <div className="text-[11.5px] mt-0.5" style={{ color: "var(--text-sub)" }}>
                          {tr(resolvedLang, "首页实时心率示波器横向展示的连续采样秒数。", "Horizontal rolling time span shown in the live HR chart.")}
                        </div>
                      </div>
                      <MinimalSegmented
                        value={appPrefs.bleWindowSeconds}
                        onChange={(v) => onChangeAppPrefs({ ...appPrefs, bleWindowSeconds: v })}
                        options={[
                          { value: 30, label: "30s" },
                          { value: 45, label: "45s" },
                          { value: 60, label: "60s" },
                        ]}
                      />
                    </div>
                  </div>
                </div>

                <div className="space-y-2.5">
                  <div className="text-[12.5px] font-medium" style={{ color: "var(--text-main)" }}>
                    {tr(resolvedLang, "macOS 小组件与菜单栏", "macOS Widgets & Menu Bar")}
                  </div>
                  <div
                    className="rounded-xl border divide-y overflow-hidden"
                    style={{ background: "var(--surface)", borderColor: "var(--outline)" }}
                  >
                    <div
                      className="px-4 py-3.5 flex items-center justify-between gap-4"
                      style={{ borderColor: "var(--outline-soft)" }}
                    >
                      <div className="min-w-0">
                        <div className="text-[13px] font-medium">
                          {tr(resolvedLang, "桌面 WidgetKit 小组件", "Desktop WidgetKit Extension")}
                        </div>
                        <div className="text-[11.5px] mt-0.5" style={{ color: "var(--text-sub)" }}>
                          {tr(resolvedLang, "在桌面右键「编辑小组件」搜索 CarbonTrack 即可添加 Small / Medium / Large 卡片。", "Right-click macOS Desktop → Edit Widgets → search CarbonTrack.")}
                        </div>
                      </div>
                      <button
                        type="button"
                        disabled={refreshingWidgets}
                        onClick={handleRefreshWidgets}
                        className="px-3 py-1.5 rounded-lg border text-[12px] font-medium flex items-center gap-1.5 cursor-pointer carbon-press shrink-0 disabled:opacity-50"
                        style={{
                          background: "var(--surface-hi)",
                          borderColor: "var(--outline)",
                          color: "var(--text-main)",
                        }}
                      >
                        <RefreshCw className={`w-3.5 h-3.5 ${refreshingWidgets ? "animate-spin" : ""}`} />
                        <span>{tr(resolvedLang, "立即刷新", "Refresh")}</span>
                      </button>
                    </div>
                  </div>
                </div>
              </>
            )}

            {/* ==================== SECTION 6: AI COACH & STORAGE ==================== */}
            {section === "ai" && (
              <>
                <div>
                  <h2 className="text-[20px] font-semibold tracking-tight">
                    {tr(resolvedLang, "模型与存储", "Models & Storage")}
                  </h2>
                  <p className="text-[12.5px] mt-1" style={{ color: "var(--text-sub)" }}>
                    {tr(
                      resolvedLang,
                      "配置运动科学 AI 教练的大模型接口与报告归档位置；API Key 仅保存在本机。",
                      "Configure the AI Coach model endpoint and report storage. API keys stay strictly local."
                    )}
                  </p>
                </div>

                <div className="space-y-2.5">
                  <div className="text-[12.5px] font-medium" style={{ color: "var(--text-main)" }}>
                    {tr(resolvedLang, "模型服务商", "Provider")}
                  </div>
                  <div className="grid grid-cols-3 gap-2">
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
                          className="py-2 px-3 rounded-xl border text-[12.5px] font-medium cursor-pointer transition-colors carbon-press"
                          style={{
                            background: active ? "rgba(255, 85, 65, 0.08)" : "var(--surface)",
                            borderColor: active ? "var(--primary)" : "var(--outline)",
                            color: active ? "var(--primary)" : "var(--text-main)",
                          }}
                        >
                          {pr.label}
                        </button>
                      );
                    })}
                  </div>
                </div>

                <div className="space-y-2.5">
                  <div className="text-[12.5px] font-medium" style={{ color: "var(--text-main)" }}>
                    {tr(resolvedLang, "接口配置", "Credentials")}
                  </div>
                  <div
                    className="rounded-xl border p-4 space-y-3"
                    style={{ background: "var(--surface)", borderColor: "var(--outline)" }}
                  >
                    <div className="space-y-1">
                      <label className="text-[11.5px] block" style={{ color: "var(--text-sub)" }}>
                        API Key {aiDraft.provider === "ollama" ? tr(resolvedLang, "（Ollama 可留空）", "(Optional)") : ""}
                      </label>
                      <div className="relative">
                        <input
                          type={showApiKey ? "text" : "password"}
                          value={aiDraft.apiKey}
                          onChange={(e) => setAiDraft((p) => ({ ...p, apiKey: e.target.value }))}
                          placeholder={aiDraft.provider === "anthropic" ? "sk-ant-..." : aiDraft.provider === "gemini" ? "AIza..." : "sk-..."}
                          className="w-full pl-3 pr-9 py-2 rounded-lg text-[12px] mono border outline-none"
                          style={{
                            background: "var(--bg-subpanel)",
                            borderColor: "var(--outline)",
                            color: "var(--text-main)",
                          }}
                        />
                        <button
                          type="button"
                          onClick={() => setShowApiKey((v) => !v)}
                          className="absolute right-2.5 top-1/2 -translate-y-1/2 opacity-60 hover:opacity-100 cursor-pointer"
                        >
                          {showApiKey ? <EyeOff className="w-3.5 h-3.5" /> : <Eye className="w-3.5 h-3.5" />}
                        </button>
                      </div>
                    </div>

                    <div className="grid grid-cols-2 gap-3">
                      <div className="space-y-1">
                        <label className="text-[11.5px] block" style={{ color: "var(--text-sub)" }}>
                          Base URL
                        </label>
                        <input
                          type="text"
                          value={aiDraft.baseUrl}
                          onChange={(e) => setAiDraft((p) => ({ ...p, baseUrl: e.target.value }))}
                          className="w-full px-3 py-2 rounded-lg text-[12px] mono border outline-none"
                          style={{
                            background: "var(--bg-subpanel)",
                            borderColor: "var(--outline)",
                            color: "var(--text-main)",
                          }}
                        />
                      </div>
                      <div className="space-y-1">
                        <label className="text-[11.5px] block" style={{ color: "var(--text-sub)" }}>
                          {tr(resolvedLang, "模型名称", "Model")}
                        </label>
                        <input
                          type="text"
                          value={aiDraft.model}
                          onChange={(e) => setAiDraft((p) => ({ ...p, model: e.target.value }))}
                          className="w-full px-3 py-2 rounded-lg text-[12px] mono border outline-none"
                          style={{
                            background: "var(--bg-subpanel)",
                            borderColor: "var(--outline)",
                            color: "var(--text-main)",
                          }}
                        />
                      </div>
                    </div>
                  </div>
                </div>

                <div className="space-y-2.5">
                  <div className="text-[12.5px] font-medium" style={{ color: "var(--text-main)" }}>
                    {tr(resolvedLang, "归档存储", "Storage")}
                  </div>
                  <div
                    className="rounded-xl border divide-y overflow-hidden"
                    style={{ background: "var(--surface)", borderColor: "var(--outline)" }}
                  >
                    <div
                      className="px-4 py-3.5 flex items-center justify-between gap-4"
                      style={{ borderColor: "var(--outline-soft)" }}
                    >
                      <div className="min-w-0">
                        <div className="text-[13px] font-medium">
                          {tr(resolvedLang, "报告存储位置", "Archive Location")}
                        </div>
                        <div
                          className="text-[11.5px] mt-0.5"
                          style={{
                            color: agentStorageStatus?.icloudAvailable
                              ? "var(--secondary)"
                              : "var(--text-sub)",
                          }}
                        >
                          {agentStorageStatus?.icloudAvailable
                            ? tr(resolvedLang, "● 已检测到 iCloud Drive", "● iCloud Drive available")
                            : tr(resolvedLang, "仅保存在本机目录", "Stored locally on this Mac")}
                        </div>
                      </div>
                      <MinimalSegmented
                        value={aiDraft.storageMode}
                        onChange={(m) => setAiDraft((p) => ({ ...p, storageMode: m }))}
                        options={[
                          { value: "auto_icloud", label: tr(resolvedLang, "iCloud 同步", "iCloud") },
                          { value: "local_only", label: tr(resolvedLang, "仅本机", "Local") },
                        ]}
                      />
                    </div>

                    {agentStorageStatus && (
                      <div
                        className="px-4 py-2.5 flex items-center justify-between gap-3 text-[11px] mono"
                        style={{ borderColor: "var(--outline-soft)" }}
                      >
                        <span className="truncate" style={{ color: "var(--text-muted)" }}>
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
                          <span>{tr(resolvedLang, "打开目录", "Open")}</span>
                        </button>
                      </div>
                    )}
                  </div>
                </div>

                {aiTestResult && (
                  <div
                    className="text-[12px] px-3.5 py-2.5 rounded-lg border mono"
                    style={{
                      background: aiTestResult.ok ? "rgba(61,214,156,0.10)" : "rgba(255,85,65,0.10)",
                      borderColor: aiTestResult.ok ? "rgba(61,214,156,0.34)" : "rgba(255,85,65,0.34)",
                      color: aiTestResult.ok ? "var(--secondary)" : "var(--primary)",
                    }}
                  >
                    {aiTestResult.ok ? "✓ " : "✕ "}
                    {aiTestResult.msg}
                  </div>
                )}

                <div className="flex items-center justify-end gap-2.5 pt-1">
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
                    className="px-3.5 py-2 rounded-xl border text-[12.5px] font-medium flex items-center gap-1.5 cursor-pointer carbon-press disabled:opacity-50"
                    style={{
                      background: "var(--surface)",
                      borderColor: "var(--outline)",
                      color: "var(--text-main)",
                    }}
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
                    className="px-4 py-2 rounded-xl text-[12.5px] font-semibold flex items-center gap-1.5 cursor-pointer carbon-press disabled:opacity-50"
                    style={{ background: "var(--primary)", color: "var(--on-primary)" }}
                  >
                    {aiSaving ? <Loader2 className="w-3.5 h-3.5 animate-spin" /> : <Check className="w-3.5 h-3.5" />}
                    <span>{tr(resolvedLang, "保存配置", "Save Settings")}</span>
                  </button>
                </div>
              </>
            )}

            {/* ==================== SECTION 7: ABOUT & SOFTWARE UPDATES ==================== */}
            {section === "about" && (() => {
              const currentVer = appMeta?.version || updateResult?.currentVersion || "1.1.2";
              const platformLabel = appMeta?.platformLabel || "macOS · Apple Silicon";
              const repoUrl = appMeta?.repoUrl || "https://github.com/Beace/CarbonTrack";
              const releasesUrl = appMeta?.releasesUrl || "https://github.com/Beace/CarbonTrack/releases";
              const issuesUrl = appMeta?.issuesUrl || "https://github.com/Beace/CarbonTrack/issues";
              const hasNewVersion = updateResult?.status === "available" && Boolean(updateResult.latestVersion);
              const isUpToDate = updateResult?.status === "up_to_date";
              const hasError = updateResult?.status === "error";
              const progressPct =
                updateProgress?.percent != null ? Math.round(updateProgress.percent) : null;
              const formatMb = (bytes: number) => `${(bytes / (1024 * 1024)).toFixed(1)} MB`;

              return (
                <>
                  <div>
                    <h2 className="text-[20px] font-semibold tracking-tight">
                      {tr(resolvedLang, "关于", "About")}
                    </h2>
                    <p className="text-[12.5px] mt-1" style={{ color: "var(--text-sub)" }}>
                      {tr(
                        resolvedLang,
                        "查看当前版本信息、自动更新设置与项目链接。",
                        "View app version, automatic update preferences, and project links."
                      )}
                    </p>
                  </div>

                  {/* Brand & Version Identity Card */}
                  <div
                    className="rounded-xl border px-4 py-4 flex items-center justify-between gap-4"
                    style={{ background: "var(--surface)", borderColor: "var(--outline)" }}
                  >
                    <div className="flex items-center gap-3.5 min-w-0">
                      <img
                        src="/logo.png"
                        alt="CarbonTrack"
                        className="w-11 h-11 rounded-xl object-cover border border-white/15 shrink-0"
                        style={{ boxShadow: "0 0 14px rgba(255, 68, 46, 0.22)" }}
                      />
                      <div className="min-w-0">
                        <div className="flex items-center gap-2.5">
                          <span className="brand-wordmark text-[18px] leading-none">CarbonTrack</span>
                          <span
                            className="px-2 py-0.5 rounded-full text-[11px] mono font-medium border"
                            style={{
                              background: "var(--surface-hi)",
                              borderColor: "var(--outline)",
                              color: "var(--text-main)",
                            }}
                          >
                            v{currentVer}
                          </span>
                        </div>
                        <div className="text-[11.5px] mono mt-1.5" style={{ color: "var(--text-sub)" }}>
                          {platformLabel} · Tauri v2
                        </div>
                      </div>
                    </div>

                    {hasNewVersion && (
                      <span
                        className="px-2.5 py-1 rounded-full text-[11px] mono font-semibold shrink-0 border"
                        style={{
                          background: "rgba(255, 85, 65, 0.12)",
                          borderColor: "rgba(255, 85, 65, 0.36)",
                          color: "var(--primary)",
                        }}
                      >
                        v{updateResult.latestVersion} {tr(resolvedLang, "可用", "available")}
                      </span>
                    )}
                  </div>

                  {/* Software Updates Group */}
                  <div className="space-y-2.5">
                    <div className="text-[12.5px] font-medium" style={{ color: "var(--text-main)" }}>
                      {tr(resolvedLang, "软件更新", "Software Updates")}
                    </div>
                    <div
                      className="rounded-xl border divide-y overflow-hidden"
                      style={{ background: "var(--surface)", borderColor: "var(--outline)" }}
                    >
                      {/* Row 1: Automatic check toggle */}
                      <div
                        className="px-4 py-3.5 flex items-center justify-between gap-4"
                        style={{ borderColor: "var(--outline-soft)" }}
                      >
                        <div className="min-w-0">
                          <div className="text-[13px] font-medium">
                            {tr(resolvedLang, "自动检查更新", "Automatic check for updates")}
                          </div>
                          <div className="text-[11.5px] mt-0.5" style={{ color: "var(--text-sub)" }}>
                            {tr(
                              resolvedLang,
                              "启动应用时静默检查新版本，发现更新后在侧栏轻提示。",
                              "Silently check for new releases on launch with a quiet sidebar indicator."
                            )}
                          </div>
                        </div>
                        <MinimalSwitch
                          checked={appPrefs.autoCheckUpdates}
                          onChange={(v) => onChangeAppPrefs({ ...appPrefs, autoCheckUpdates: v })}
                          ariaLabel={tr(resolvedLang, "自动检查更新", "Automatic check for updates")}
                        />
                      </div>

                      {/* Row 2: Manual check & install action */}
                      <div
                        className="px-4 py-3.5 space-y-3"
                        style={{ borderColor: "var(--outline-soft)" }}
                      >
                        <div className="flex items-center justify-between gap-4">
                          <div className="min-w-0">
                            <div className="text-[13px] font-medium flex items-center gap-2">
                              {checkingUpdate ? (
                                <>
                                  <Loader2 className="w-3.5 h-3.5 animate-spin" style={{ color: "var(--text-sub)" }} />
                                  <span>{tr(resolvedLang, "正在检查更新…", "Checking for updates…")}</span>
                                </>
                              ) : installingUpdate ? (
                                <>
                                  <Loader2 className="w-3.5 h-3.5 animate-spin" style={{ color: "var(--primary)" }} />
                                  <span>
                                    {updateProgress?.phase === "installing"
                                      ? tr(resolvedLang, "正在验签并安装更新…", "Verifying & installing update…")
                                      : updateProgress?.phase === "restarting"
                                      ? tr(resolvedLang, "更新完成，正在重启…", "Update installed, restarting…")
                                      : tr(resolvedLang, "正在下载更新包…", "Downloading update…")}
                                  </span>
                                </>
                              ) : hasNewVersion ? (
                                <>
                                  <span
                                    className="w-2 h-2 rounded-full shrink-0"
                                    style={{ background: "var(--primary)" }}
                                  />
                                  <span>
                                    {tr(
                                      resolvedLang,
                                      `发现新版本 v${updateResult.latestVersion}`,
                                      `Version v${updateResult.latestVersion} is available`
                                    )}
                                  </span>
                                </>
                              ) : isUpToDate ? (
                                <>
                                  <Check className="w-3.5 h-3.5 shrink-0" style={{ color: "var(--secondary)" }} />
                                  <span>{tr(resolvedLang, "当前已是最新版本", "You are up to date")}</span>
                                </>
                              ) : hasError ? (
                                <span style={{ color: "var(--primary)" }}>
                                  {tr(resolvedLang, "检查更新失败", "Update check failed")}
                                </span>
                              ) : (
                                <span>{tr(resolvedLang, "检查新版本", "Check for updates")}</span>
                              )}
                            </div>
                            <div className="text-[11.5px] mt-0.5 truncate" style={{ color: "var(--text-sub)" }}>
                              {hasError && updateResult?.error
                                ? updateResult.error
                                : hasNewVersion
                                ? updateResult.canAutoInstall
                                  ? tr(
                                      resolvedLang,
                                      "支持应用内验签下载并自动重启更新。",
                                      "Verified in-app update ready to download and restart."
                                    )
                                  : tr(
                                      resolvedLang,
                                      "请前往 GitHub Release 下载最新安装包。",
                                      "Download the latest installer from GitHub Releases."
                                    )
                                : updateResult?.checkedAtIso
                                ? tr(
                                    resolvedLang,
                                    `上次检查：${new Date(updateResult.checkedAtIso).toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" })}`,
                                    `Last checked at ${new Date(updateResult.checkedAtIso).toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" })}`
                                  )
                                : tr(
                                    resolvedLang,
                                    "通过 GitHub Releases 官方签发通道获取更新。",
                                    "Updates are delivered via signed GitHub Releases."
                                  )}
                            </div>
                          </div>

                          <div className="flex items-center gap-2 shrink-0">
                            {hasNewVersion && !installingUpdate && (
                              <>
                                {updateResult.canAutoInstall && onInstallUpdate ? (
                                  <button
                                    type="button"
                                    onClick={onInstallUpdate}
                                    className="px-3.5 py-1.5 rounded-lg text-[12px] font-semibold flex items-center gap-1.5 cursor-pointer carbon-press"
                                    style={{ background: "var(--primary)", color: "var(--on-primary)" }}
                                  >
                                    <Download className="w-3.5 h-3.5" />
                                    <span>{tr(resolvedLang, "下载并重启", "Update & Restart")}</span>
                                  </button>
                                ) : (
                                  <button
                                    type="button"
                                    onClick={() =>
                                      void openExternalUrl(
                                        updateResult.downloadUrl || updateResult.releaseUrl || releasesUrl
                                      )
                                    }
                                    className="px-3.5 py-1.5 rounded-lg text-[12px] font-semibold flex items-center gap-1.5 cursor-pointer carbon-press"
                                    style={{ background: "var(--primary)", color: "var(--on-primary)" }}
                                  >
                                    <Download className="w-3.5 h-3.5" />
                                    <span>{tr(resolvedLang, "前往下载", "Download")}</span>
                                  </button>
                                )}
                              </>
                            )}
                            <button
                              type="button"
                              disabled={checkingUpdate || installingUpdate}
                              onClick={() => onCheckUpdate?.()}
                              className="px-3 py-1.5 rounded-lg border text-[12px] font-medium flex items-center gap-1.5 cursor-pointer carbon-press disabled:opacity-50"
                              style={{
                                background: "var(--surface-hi)",
                                borderColor: "var(--outline)",
                                color: "var(--text-main)",
                              }}
                            >
                              <RefreshCw className={`w-3.5 h-3.5 ${checkingUpdate ? "animate-spin" : ""}`} />
                              <span>{tr(resolvedLang, "检查更新", "Check Now")}</span>
                            </button>
                          </div>
                        </div>

                        {/* Live Download Progress Bar */}
                        {installingUpdate && updateProgress && (
                          <div className="space-y-1.5 pt-1">
                            <div
                              className="h-1.5 w-full rounded-full overflow-hidden"
                              style={{ background: "var(--surface-highest)" }}
                            >
                              <div
                                className="h-full rounded-full transition-all duration-150"
                                style={{
                                  width: `${progressPct ?? 12}%`,
                                  background: "var(--primary)",
                                }}
                              />
                            </div>
                            <div className="flex items-center justify-between text-[11px] mono" style={{ color: "var(--text-sub)" }}>
                              <span>
                                {updateProgress.totalBytes
                                  ? `${formatMb(updateProgress.downloadedBytes)} / ${formatMb(updateProgress.totalBytes)}`
                                  : updateProgress.downloadedBytes > 0
                                  ? formatMb(updateProgress.downloadedBytes)
                                  : tr(resolvedLang, "准备中…", "Preparing…")}
                              </span>
                              <span>{progressPct != null ? `${progressPct}%` : ""}</span>
                            </div>
                          </div>
                        )}

                        {/* Release Notes Preview (only when new version available) */}
                        {hasNewVersion && updateResult.releaseNotes && (
                          <div
                            className="rounded-lg border p-3 text-[11.5px] leading-relaxed max-h-[140px] overflow-y-auto whitespace-pre-wrap"
                            style={{
                              background: "var(--bg-subpanel)",
                              borderColor: "var(--outline-soft)",
                              color: "var(--text-sub)",
                            }}
                          >
                            {updateResult.releaseNotes}
                          </div>
                        )}
                      </div>
                    </div>
                  </div>

                  {/* Project & Support Links */}
                  <div className="space-y-2.5">
                    <div className="text-[12.5px] font-medium" style={{ color: "var(--text-main)" }}>
                      {tr(resolvedLang, "项目与反馈", "Resources")}
                    </div>
                    <div
                      className="rounded-xl border divide-y overflow-hidden"
                      style={{ background: "var(--surface)", borderColor: "var(--outline)" }}
                    >
                      {[
                        {
                          title: tr(resolvedLang, "GitHub 仓库", "GitHub Repository"),
                          subtitle: "Beace/CarbonTrack",
                          url: repoUrl,
                        },
                        {
                          title: tr(resolvedLang, "版本发布记录", "Releases & Changelog"),
                          subtitle: tr(resolvedLang, "查看完整更新日志与各平台安装包", "View full release history and installers"),
                          url: releasesUrl,
                        },
                        {
                          title: tr(resolvedLang, "问题反馈", "Report an Issue"),
                          subtitle: tr(resolvedLang, "提交 Bug 或功能建议", "Submit bug reports or feature requests"),
                          url: issuesUrl,
                        },
                      ].map((link) => (
                        <button
                          key={link.url}
                          type="button"
                          onClick={() => void openExternalUrl(link.url)}
                          className="w-full px-4 py-3 flex items-center justify-between gap-4 text-left cursor-pointer transition-colors hover:bg-white/[0.03]"
                          style={{ borderColor: "var(--outline-soft)" }}
                        >
                          <div className="min-w-0">
                            <div className="text-[13px] font-medium" style={{ color: "var(--text-main)" }}>
                              {link.title}
                            </div>
                            <div className="text-[11.5px] mt-0.5 truncate" style={{ color: "var(--text-sub)" }}>
                              {link.subtitle}
                            </div>
                          </div>
                          <ExternalLink className="w-3.5 h-3.5 shrink-0" style={{ color: "var(--text-muted)" }} />
                        </button>
                      ))}
                    </div>
                  </div>
                </>
              );
            })()}
          </div>
        </div>
      </motion.div>
    </motion.div>
  );
}
