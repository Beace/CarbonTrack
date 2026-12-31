export type ShortcutActionId =
  | "navToday"
  | "navActivities"
  | "navTrends"
  | "navHub"
  | "navCoach"
  | "syncNow"
  | "toggleBleHr"
  | "openPreferences";

export interface ShortcutBinding {
  /** Normalized lowercase key (e.g. "1", "r", "b", ",") */
  key: string;
  /** Primary platform modifier: Command on macOS, Ctrl on Windows/Linux */
  primary: boolean;
  shift?: boolean;
  alt?: boolean;
}

export type ShortcutMap = Record<ShortcutActionId, ShortcutBinding>;

export interface AppBehaviorPrefs {
  /** Show floating shortcut keycaps while holding Command/Ctrl */
  holdCmdOverlay: boolean;
  /** Auto-sync stale Garmin data shortly after app launch */
  autoSyncOnLaunch: boolean;
  /** Foreground automatic freshness interval (seconds) */
  foregroundStaleSeconds: 60 | 90 | 180 | 300;
  /** Live 1Hz BLE oscilloscope horizontal time span (seconds) */
  bleWindowSeconds: 30 | 45 | 60;
  /** Silently check GitHub Releases / updater manifest shortly after launch */
  autoCheckUpdates: boolean;
}

export const DEFAULT_SHORTCUTS: ShortcutMap = {
  navToday: { primary: true, key: "1" },
  navActivities: { primary: true, key: "2" },
  navTrends: { primary: true, key: "3" },
  navHub: { primary: true, key: "4" },
  navCoach: { primary: true, key: "5" },
  syncNow: { primary: true, key: "r" },
  toggleBleHr: { primary: true, key: "b" },
  openPreferences: { primary: true, key: "," },
};

export const DEFAULT_APP_BEHAVIOR_PREFS: AppBehaviorPrefs = {
  holdCmdOverlay: true,
  autoSyncOnLaunch: true,
  foregroundStaleSeconds: 90,
  bleWindowSeconds: 45,
  autoCheckUpdates: true,
};

const SHORTCUTS_STORAGE_KEY = "carbontrack.shortcuts.v1";
const BEHAVIOR_STORAGE_KEY = "carbontrack.app_behavior.v1";

export function isMacPlatform(): boolean {
  if (typeof navigator === "undefined") return true;
  return /mac|iphone|ipad|ipod/i.test(navigator.platform || navigator.userAgent || "");
}

export function loadShortcutMap(): ShortcutMap {
  try {
    const raw = localStorage.getItem(SHORTCUTS_STORAGE_KEY);
    if (!raw) return { ...DEFAULT_SHORTCUTS };
    const parsed = JSON.parse(raw) as Partial<ShortcutMap>;
    const merged: ShortcutMap = { ...DEFAULT_SHORTCUTS };
    for (const id of Object.keys(DEFAULT_SHORTCUTS) as ShortcutActionId[]) {
      const candidate = parsed[id];
      if (
        candidate &&
        typeof candidate.key === "string" &&
        candidate.key.length > 0 &&
        typeof candidate.primary === "boolean"
      ) {
        merged[id] = {
          key: candidate.key.toLowerCase(),
          primary: candidate.primary,
          shift: Boolean(candidate.shift),
          alt: Boolean(candidate.alt),
        };
      }
    }
    return merged;
  } catch {
    return { ...DEFAULT_SHORTCUTS };
  }
}

export function saveShortcutMap(map: ShortcutMap): void {
  try {
    localStorage.setItem(SHORTCUTS_STORAGE_KEY, JSON.stringify(map));
  } catch {
    // ignore storage quota failures
  }
}

export function loadAppBehaviorPrefs(): AppBehaviorPrefs {
  try {
    const raw = localStorage.getItem(BEHAVIOR_STORAGE_KEY);
    if (!raw) return { ...DEFAULT_APP_BEHAVIOR_PREFS };
    const parsed = JSON.parse(raw) as Partial<AppBehaviorPrefs>;
    const stale = parsed.foregroundStaleSeconds;
    const bleWin = parsed.bleWindowSeconds;
    return {
      holdCmdOverlay:
        typeof parsed.holdCmdOverlay === "boolean"
          ? parsed.holdCmdOverlay
          : DEFAULT_APP_BEHAVIOR_PREFS.holdCmdOverlay,
      autoSyncOnLaunch:
        typeof parsed.autoSyncOnLaunch === "boolean"
          ? parsed.autoSyncOnLaunch
          : DEFAULT_APP_BEHAVIOR_PREFS.autoSyncOnLaunch,
      foregroundStaleSeconds:
        stale === 60 || stale === 90 || stale === 180 || stale === 300
          ? stale
          : DEFAULT_APP_BEHAVIOR_PREFS.foregroundStaleSeconds,
      bleWindowSeconds:
        bleWin === 30 || bleWin === 45 || bleWin === 60
          ? bleWin
          : DEFAULT_APP_BEHAVIOR_PREFS.bleWindowSeconds,
      autoCheckUpdates:
        typeof parsed.autoCheckUpdates === "boolean"
          ? parsed.autoCheckUpdates
          : DEFAULT_APP_BEHAVIOR_PREFS.autoCheckUpdates,
    };
  } catch {
    return { ...DEFAULT_APP_BEHAVIOR_PREFS };
  }
}

export function saveAppBehaviorPrefs(prefs: AppBehaviorPrefs): void {
  try {
    localStorage.setItem(BEHAVIOR_STORAGE_KEY, JSON.stringify(prefs));
  } catch {
    // ignore
  }
}

function normalizeEventKey(e: KeyboardEvent): string | null {
  const code = e.code || "";
  if (code.startsWith("Digit") && code.length === 6) {
    return code.slice(5);
  }
  if (code.startsWith("Key") && code.length === 4) {
    return code.slice(3).toLowerCase();
  }
  if (code === "Comma") return ",";
  if (code === "Period") return ".";
  if (code === "Slash") return "/";
  if (code === "Minus") return "-";
  if (code === "Equal") return "=";
  if (code === "BracketLeft") return "[";
  if (code === "BracketRight") return "]";
  if (code === "Space") return "space";
  const k = (e.key || "").toLowerCase();
  if (k === "meta" || k === "control" || k === "shift" || k === "alt" || k === "os") {
    return null;
  }
  if (k.length === 1) return k;
  return null;
}

export function matchesShortcutEvent(
  e: KeyboardEvent,
  binding: ShortcutBinding,
  isMac = isMacPlatform()
): boolean {
  const primaryPressed = isMac ? e.metaKey && !e.ctrlKey : e.ctrlKey && !e.metaKey;
  if (primaryPressed !== Boolean(binding.primary)) return false;
  if (e.shiftKey !== Boolean(binding.shift)) return false;
  if (e.altKey !== Boolean(binding.alt)) return false;
  const key = normalizeEventKey(e);
  return key !== null && key === binding.key.toLowerCase();
}

export function captureShortcutFromEvent(
  e: KeyboardEvent,
  isMac = isMacPlatform()
): ShortcutBinding | null {
  const key = normalizeEventKey(e);
  if (!key) return null;
  const primary = isMac ? e.metaKey : e.ctrlKey;
  const alt = e.altKey;
  const shift = e.shiftKey;
  // Require at least Command/Ctrl or Option/Alt so plain typing never triggers shortcuts
  if (!primary && !alt) return null;
  return {
    key,
    primary,
    shift,
    alt,
  };
}

export function bindingsEqual(a: ShortcutBinding, b: ShortcutBinding): boolean {
  return (
    a.key.toLowerCase() === b.key.toLowerCase() &&
    Boolean(a.primary) === Boolean(b.primary) &&
    Boolean(a.shift) === Boolean(b.shift) &&
    Boolean(a.alt) === Boolean(b.alt)
  );
}

export function formatShortcutParts(
  binding: ShortcutBinding,
  isMac = isMacPlatform()
): string[] {
  const parts: string[] = [];
  if (binding.alt) parts.push(isMac ? "⌥" : "Alt");
  if (binding.shift) parts.push(isMac ? "⇧" : "Shift");
  if (binding.primary) parts.push(isMac ? "⌘" : "Ctrl");
  const displayKey =
    binding.key === "space"
      ? "Space"
      : binding.key.length === 1
      ? binding.key.toUpperCase()
      : binding.key;
  parts.push(displayKey);
  return parts;
}

export function formatShortcutBadge(
  binding: ShortcutBinding,
  isMac = isMacPlatform()
): string {
  const parts = formatShortcutParts(binding, isMac);
  return isMac ? parts.join("") : parts.join("+");
}
