import React, { useMemo } from "react";
import {
  Activity,
  ArrowUpRight,
  Settings,
  Sparkles,
  TrendingUp,
  Trophy,
  Watch,
} from "lucide-react";
import {
  HomeMetricKind,
  ResolvedLanguage,
  TelemetrySnapshot,
  WorkspaceTab,
} from "../types";
import { localizeText, tr } from "../i18n";

/**
 * Compact 48x14px inline SVG monotone spline sparkline for sidebar telemetry rows
 * (Inspired by @dobroslav_dev's `Pulse` "SAVED REPORTS" inline sparkline rows).
 */
function SidebarInlineSparkline({
  series,
  color,
}: {
  series: number[];
  color: string;
}) {
  const { pathD, lastPt } = useMemo(() => {
    const clean = (series || []).filter((v) => Number.isFinite(v) && v >= 0);
    const ptsRaw =
      clean.length >= 2
        ? clean.length > 14
          ? Array.from({ length: 12 }, (_, i) =>
              clean[Math.round((i / 11) * (clean.length - 1))]
            )
          : clean
        : [46, 52, 49, 58, 54, 60];

    const W = 48;
    const H = 14;
    const padX = 2;
    const padY = 2.2;
    const minV = Math.min(...ptsRaw);
    const maxV = Math.max(...ptsRaw);
    const span = Math.max(1e-3, maxV - minV);

    const coords = ptsRaw.map((v, idx) => ({
      x: padX + (idx / Math.max(1, ptsRaw.length - 1)) * (W - padX * 2),
      y: padY + (1 - (v - minV) / span) * (H - padY * 2),
    }));

    let d = `M ${coords[0].x.toFixed(1)} ${coords[0].y.toFixed(1)}`;
    for (let i = 0; i < coords.length - 1; i++) {
      const p0 = coords[i];
      const p1 = coords[i + 1];
      const midX = ((p0.x + p1.x) * 0.5).toFixed(1);
      d += ` C ${midX} ${p0.y.toFixed(1)}, ${midX} ${p1.y.toFixed(1)}, ${p1.x.toFixed(
        1
      )} ${p1.y.toFixed(1)}`;
    }
    return { pathD: d, lastPt: coords[coords.length - 1] };
  }, [series]);

  return (
    <svg
      width="48"
      height="14"
      viewBox="0 0 48 14"
      className="shrink-0 overflow-visible opacity-90"
      aria-hidden="true"
    >
      <path
        d={pathD}
        fill="none"
        stroke={color}
        strokeWidth="1.45"
        strokeLinecap="round"
        strokeLinejoin="round"
      />
      <circle cx={lastPt.x} cy={lastPt.y} r="1.8" fill={color} />
    </svg>
  );
}

export function CarbonSidebar({
  snapshot,
  lang,
  activeTab,
  selectedActivityId,
  avatarLoadError,
  onAvatarError,
  renderSlidingPill,
  onSelectTab,
  onSelectActivity,
  onOpenCalendarHub,
  onOpenMetricCockpit,
  onOpenPreferences,
}: {
  snapshot: TelemetrySnapshot;
  lang: ResolvedLanguage;
  activeTab: WorkspaceTab;
  selectedActivityId: string | null;
  avatarLoadError: boolean;
  onAvatarError: () => void;
  renderSlidingPill: (
    layoutId: string,
    className: string,
    style: React.CSSProperties
  ) => React.ReactNode;
  onSelectTab: (tab: WorkspaceTab) => void;
  onSelectActivity: (activityId: string) => void;
  onOpenCalendarHub: () => void;
  onOpenMetricCockpit: (kind: HomeMetricKind, accentColor: string, unit: string) => void;
  onOpenPreferences: (section: "design" | "account") => void;
}) {
  // Build real 28-day (4x7, Monday-aligned end-of-week or trailing 28-day) workout intensity matrix
  const heatmapDays = useMemo(() => {
    const minutesByIso = new Map<string, { mins: number; titles: string[] }>();
    for (const entry of snapshot.calendarEntries) {
      if (entry.kind === "planned") continue;
      const prev = minutesByIso.get(entry.isoDate) || { mins: 0, titles: [] };
      prev.mins += Math.max(15, entry.durationMinutes || 0);
      prev.titles.push(localizeText(entry.title, lang));
      minutesByIso.set(entry.isoDate, prev);
    }
    for (const act of snapshot.activities) {
      if (!minutesByIso.has(act.isoDate)) {
        minutesByIso.set(act.isoDate, {
          mins: Math.max(15, Math.round((act.durationSeconds || 1800) / 60)),
          titles: [localizeText(act.title, lang)],
        });
      }
    }

    // Anchor end date to latest activity/today so real Garmin history always illuminates accurately
    const now = new Date();
    const todayIso = `${now.getFullYear()}-${String(now.getMonth() + 1).padStart(
      2,
      "0"
    )}-${String(now.getDate()).padStart(2, "0")}`;

    return Array.from({ length: 28 }, (_, idx) => {
      const offset = 27 - idx;
      const d = new Date(now.getFullYear(), now.getMonth(), now.getDate() - offset);
      const iso = `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(
        2,
        "0"
      )}-${String(d.getDate()).padStart(2, "0")}`;
      const rec = minutesByIso.get(iso);
      const mins = rec?.mins ?? 0;
      const tier: 0 | 1 | 2 | 3 =
        mins >= 60 ? 3 : mins >= 38 ? 2 : mins > 0 ? 1 : 0;
      return {
        iso,
        shortDate: `${d.getMonth() + 1}/${d.getDate()}`,
        mins,
        tier,
        isToday: iso === todayIso,
        summary: rec
          ? `${iso.slice(5)} · ${rec.titles.join(" + ")} (${mins}m)`
          : `${iso.slice(5)} · ${tr(lang, "恢复日", "Rest day")}`,
      };
    });
  }, [snapshot.calendarEntries, snapshot.activities, lang]);

  const activeDaysCount = useMemo(
    () => heatmapDays.filter((d) => d.tier > 0).length,
    [heatmapDays]
  );

  const readinessColor =
    snapshot.readiness.score >= 70
      ? "var(--secondary)"
      : snapshot.readiness.score >= 50
      ? "var(--tertiary)"
      : "var(--primary)";

  const sparkRows: Array<{
    kind: HomeMetricKind;
    label: string;
    valueText: string;
    color: string;
    unit: string;
    series: number[];
  }> = [
    {
      kind: "heartRate",
      label: tr(lang, "静息心率", "Resting HR"),
      valueText: `${snapshot.heartRate.restingBpm} bpm`,
      color: "var(--hr)",
      unit: "bpm",
      series:
        snapshot.heartRate.lastFourHoursSeries.length >= 2
          ? snapshot.heartRate.lastFourHoursSeries
          : snapshot.heartRate.series,
    },
    {
      kind: "bodyBattery",
      label: tr(lang, "身体电量", "Body Battery"),
      valueText: `${snapshot.bodyBattery.currentScore}%`,
      color: "var(--secondary)",
      unit: "/100",
      series: snapshot.bodyBattery.series,
    },
    {
      kind: "stress",
      label: tr(lang, "日间压力", "Stress"),
      valueText: `${snapshot.stress.averageScore}`,
      color: "var(--tertiary)",
      unit: "pts",
      series: snapshot.stress.stressSeries,
    },
    {
      kind: "steps",
      label: tr(lang, "今日步数", "Daily Steps"),
      valueText: snapshot.steps.totalSteps.toLocaleString(),
      color: "var(--primary)",
      unit: "steps",
      series:
        snapshot.steps.recentWeekDays.length >= 2
          ? snapshot.steps.recentWeekDays.map((d) => d.steps)
          : snapshot.steps.hourlyBars,
    },
    {
      kind: "sleep",
      label: tr(lang, "睡眠与 HRV", "Sleep & HRV"),
      valueText: tr(lang, `${snapshot.sleep.score} 分`, `${snapshot.sleep.score} pt`),
      color: "var(--sleep)",
      unit: "pts",
      series:
        snapshot.hrv.series.length >= 2
          ? snapshot.hrv.series
          : snapshot.hrv.dailyPoints.map((p) => p.value),
    },
  ];

  const recentSessions = useMemo(
    () => snapshot.activities.slice(0, 3),
    [snapshot.activities]
  );

  // 22-segment precision vertical tick-bar meter (`Accord` quota tick-bar homage)
  const stepRatio = Math.min(
    1,
    Math.max(0, snapshot.steps.totalSteps / Math.max(1, snapshot.steps.dailyGoal))
  );
  const totalTicks = 22;
  const litTicks =
    snapshot.steps.totalSteps > 0
      ? Math.max(2, Math.round(stepRatio * totalTicks))
      : 0;

  return (
    <aside
      className="w-[252px] border-r flex flex-col justify-between px-3.5 pb-3.5 pt-2.5 shrink-0 select-none"
      style={{ background: "var(--bg-sidebar)", borderColor: "var(--outline)" }}
    >
      {/* Upper + Middle Scroll-Safe Stack (Fits 100% in 900px single screen, scrolls cleanly if resized small) */}
      <div className="flex-1 min-h-0 flex flex-col overflow-y-auto pr-0.5">
        {/* macOS Traffic-Light Safe Drag Handle */}
        <div data-tauri-drag-region className="h-5 shrink-0 mb-1.5" />

        {/* Zone 1: Clean Editorial Brand Header (`Pulse` / `Voxwell` style — no clunky outer box) */}
        <div
          data-tauri-drag-region
          className="flex items-center justify-between px-1 mb-3 shrink-0"
        >
          <div className="flex items-center gap-2.5 min-w-0 pointer-events-none">
            <img
              src="/logo.png"
              alt="CarbonTrack"
              className="w-7 h-7 rounded-lg object-cover border border-white/12 shrink-0"
            />
            <span className="font-semibold text-[14.5px] tracking-tight truncate">
              CarbonTrack
            </span>
          </div>

          <button
            type="button"
            onClick={() => onOpenPreferences("account")}
            title={tr(lang, "佳明连接与服务区设置", "Garmin Region & Account")}
            className="px-2 py-0.5 rounded-md border text-[10px] mono font-semibold flex items-center gap-1.5 cursor-pointer carbon-press shrink-0"
            style={{
              background: "var(--surface)",
              borderColor: "var(--outline)",
              color: snapshot.isConnected ? "var(--secondary)" : "var(--tertiary)",
            }}
          >
            <span
              className="w-1.5 h-1.5 rounded-full"
              style={{
                background: snapshot.isConnected ? "var(--secondary)" : "var(--tertiary)",
              }}
            />
            <span>
              {!snapshot.isConnected
                ? "DEMO"
                : snapshot.region === "global"
                ? "GLOBAL"
                : "CN"}
            </span>
          </button>
        </div>

        {/* Zone 2: Hero Live Readiness & 28-Day Biometric Activity Matrix Card (`Pulse` Live Heatmap homage) */}
        <button
          type="button"
          onClick={onOpenCalendarHub}
          title={tr(lang, "点击查看月度训练日历", "Open Monthly Training Calendar")}
          className="w-full text-left p-3 rounded-xl border mb-3 shrink-0 cursor-pointer carbon-press"
          style={{
            background: "var(--surface)",
            borderColor: "var(--outline)",
          }}
        >
          <div className="flex items-center justify-between text-[10px] mono mb-1">
            <span className="flex items-center gap-1.5 font-semibold" style={{ color: readinessColor }}>
              <span
                className="w-1.5 h-1.5 rounded-full"
                style={{ background: readinessColor }}
              />
              {tr(lang, "训练准备度", "READINESS")}
            </span>
            <span style={{ color: "var(--text-muted)" }}>
              {tr(lang, `近28天 · ${activeDaysCount}练`, `28D · ${activeDaysCount} ACT`)}
            </span>
          </div>

          <div className="flex items-baseline justify-between mb-2.5">
            <div className="flex items-baseline gap-1.5">
              <span className="mono text-[22px] font-bold leading-none tracking-tight">
                {snapshot.readiness.score}
              </span>
              <span className="text-[11px] font-medium" style={{ color: readinessColor }}>
                {localizeText(snapshot.readiness.tierLabel, lang)}
              </span>
            </div>
            <span className="mono text-[10.5px]" style={{ color: "var(--text-sub)" }}>
              ACWR{" "}
              <strong style={{ color: "var(--text-main)" }}>
                {snapshot.trainingStatus.acwr.toFixed(2)}
              </strong>
            </span>
          </div>

          {/* 4x7 Mint-Emerald Biometric Activity Matrix */}
          <div className="grid grid-cols-7 gap-[3.5px] mb-1.5">
            {heatmapDays.map((cell) => {
              const bg =
                cell.tier === 3
                  ? "#4EDEA3"
                  : cell.tier === 2
                  ? "rgba(78, 222, 163, 0.56)"
                  : cell.tier === 1
                  ? "rgba(78, 222, 163, 0.25)"
                  : "rgba(150, 152, 168, 0.12)";
              return (
                <span
                  key={cell.iso}
                  title={cell.summary}
                  className="h-[10px] rounded-[2.5px] block"
                  style={{
                    background: bg,
                    boxShadow: cell.isToday ? "0 0 0 1.2px var(--primary)" : undefined,
                  }}
                />
              );
            })}
          </div>

          <div
            className="flex items-center justify-between text-[9.5px] mono"
            style={{ color: "var(--text-muted)" }}
          >
            <span>{tr(lang, "4周训练节律", "4W RHYTHM")}</span>
            <span className="flex items-center gap-1">
              <span>{tr(lang, "低", "Low")}</span>
              <span className="w-1.5 h-1.5 rounded-[1.5px] inline-block bg-[rgba(150,152,168,0.16)]" />
              <span className="w-1.5 h-1.5 rounded-[1.5px] inline-block bg-[rgba(78,222,163,0.28)]" />
              <span className="w-1.5 h-1.5 rounded-[1.5px] inline-block bg-[rgba(78,222,163,0.58)]" />
              <span className="w-1.5 h-1.5 rounded-[1.5px] inline-block bg-[#4EDEA3]" />
              <span>{tr(lang, "高", "High")}</span>
            </span>
          </div>
        </button>

        {/* Zone 3: Primary Workspaces with Right-Aligned Live Counts & Shortcuts */}
        <nav className="space-y-0.5 pb-3 border-b shrink-0" style={{ borderColor: "var(--outline-soft)" }}>
          {(
            [
              ["today", tr(lang, "今日概览", "My Day"), Sparkles, null, "⌘1"],
              [
                "activities",
                tr(lang, "运动记录", "Activities"),
                Activity,
                `${snapshot.activities.length}`,
                "⌘2",
              ],
              [
                "trends",
                tr(lang, "体能趋势", "Trends"),
                TrendingUp,
                `VO2 ${Math.round(snapshot.performance.vo2Max)}`,
                "⌘3",
              ],
              [
                "hub",
                tr(lang, "训练计划", "Training"),
                Trophy,
                `${snapshot.personalRecords.length} PB`,
                "⌘4",
              ],
            ] as const
          ).map(([id, title, Icon, countBadge, shortcut]) => {
            const active = activeTab === id;
            return (
              <button
                key={id}
                type="button"
                onClick={() => onSelectTab(id)}
                className="relative w-full flex items-center justify-between px-2.5 py-[7px] rounded-xl text-[12.5px] font-medium cursor-pointer carbon-press"
                style={{
                  color: active ? "var(--primary)" : "var(--text-sub)",
                }}
              >
                {active &&
                  renderSlidingPill("sidebarActivePill", "absolute inset-0 rounded-xl border", {
                    background: "rgba(255, 85, 65, 0.14)",
                    borderColor: "rgba(255, 85, 65, 0.42)",
                  })}
                <span className="relative z-10 flex items-center gap-2.5 min-w-0">
                  <Icon className="w-3.5 h-3.5 shrink-0" />
                  <span className="truncate">{title}</span>
                </span>
                <span className="relative z-10 flex items-center gap-1.5 shrink-0">
                  {countBadge && (
                    <span
                      className="px-1.5 py-[0.5px] rounded text-[9.5px] mono font-semibold"
                      style={{
                        background: active ? "rgba(255, 85, 65, 0.18)" : "var(--surface)",
                        color: active ? "var(--primary)" : "var(--text-muted)",
                      }}
                    >
                      {countBadge}
                    </span>
                  )}
                  <span className="mono text-[10px] opacity-65">{shortcut}</span>
                </span>
              </button>
            );
          })}
        </nav>

        {/* Zone 4: Inline Sparkline Telemetry Rows (`Pulse` "SAVED REPORTS" style) */}
        <div className="py-3 border-b shrink-0" style={{ borderColor: "var(--outline-soft)" }}>
          <div className="flex items-center justify-between px-1.5 mb-1.5">
            <span
              className="text-[10px] font-semibold uppercase tracking-wider"
              style={{ color: "var(--text-muted)" }}
            >
              {tr(lang, "指标速览", "TELEMETRY PULSE")}
            </span>
            <ArrowUpRight className="w-3 h-3" style={{ color: "var(--text-muted)" }} />
          </div>

          <div className="space-y-0.5">
            {sparkRows.map((row) => (
              <button
                key={row.kind}
                type="button"
                onClick={() => onOpenMetricCockpit(row.kind, row.color, row.unit)}
                className="w-full px-2 py-[5px] rounded-lg flex items-center justify-between gap-2 text-left cursor-pointer sidebar-ghost-row"
              >
                <span
                  className="text-[12px] truncate min-w-0 flex-1"
                  style={{ color: "var(--text-sub)" }}
                >
                  {row.label}
                </span>
                <SidebarInlineSparkline series={row.series} color={row.color} />
                <span
                  className="mono text-[11.5px] font-semibold text-right w-[58px] shrink-0"
                  style={{ color: row.color }}
                >
                  {row.valueText}
                </span>
              </button>
            ))}
          </div>
        </div>

        {/* Zone 5: Recent Sessions Quick-Jump List (`Accord` / `Tempo` Colored Accent Bar style) */}
        {recentSessions.length > 0 && (
          <div className="pt-3 pb-2 shrink-0">
            <div className="flex items-center justify-between px-1.5 mb-1.5">
              <span
                className="text-[10px] font-semibold uppercase tracking-wider"
                style={{ color: "var(--text-muted)" }}
              >
                {tr(lang, "近期训练", "RECENT SESSIONS")}
              </span>
              <button
                type="button"
                onClick={() => onSelectTab("activities")}
                className="text-[10px] mono cursor-pointer hover:underline"
                style={{ color: "var(--text-sub)" }}
              >
                {tr(lang, "全部 >", "All >")}
              </button>
            </div>

            <div className="space-y-1">
              {recentSessions.map((act) => {
                const isSelected = activeTab === "activities" && selectedActivityId === act.id;
                const barColor =
                  act.category === "run"
                    ? "var(--primary)"
                    : act.category === "strength"
                    ? "var(--tertiary)"
                    : "var(--secondary)";
                const rightMetric =
                  act.distanceKm >= 0.2
                    ? `${act.distanceKm.toFixed(1)} km`
                    : act.category === "strength" && act.totalVolumeKg > 0
                    ? act.totalVolumeKg >= 1000
                      ? `${(act.totalVolumeKg / 1000).toFixed(1)}t`
                      : `${Math.round(act.totalVolumeKg)} kg`
                    : act.durationText;

                return (
                  <button
                    key={act.id}
                    type="button"
                    onClick={() => onSelectActivity(act.id)}
                    className="w-full px-2 py-1.5 rounded-lg flex items-center justify-between gap-2 text-left cursor-pointer sidebar-ghost-row"
                    style={{
                      background: isSelected ? "var(--surface)" : undefined,
                    }}
                  >
                    <div className="flex items-center gap-2 min-w-0">
                      <span
                        className="w-[3px] h-6 rounded-full shrink-0"
                        style={{ background: barColor }}
                      />
                      <div className="min-w-0">
                        <div
                          className="text-[12px] font-medium truncate leading-tight"
                          style={{ color: "var(--text-main)" }}
                        >
                          {localizeText(act.title, lang)}
                        </div>
                        <div
                          className="text-[10px] mono truncate mt-0.5"
                          style={{ color: "var(--text-muted)" }}
                        >
                          {act.isoDate.slice(5).replace("-", "/")} · {act.durationText}
                        </div>
                      </div>
                    </div>
                    <span
                      className="mono text-[11px] font-semibold shrink-0"
                      style={{ color: barColor }}
                    >
                      {rightMetric}
                    </span>
                  </button>
                );
              })}
            </div>
          </div>
        )}
      </div>

      {/* Zone 6: Grounded Bottom Goal/Level Tick-Meter + Profile & Watch Pod (`Accord` + `Voxwell` Footer Stack) */}
      <div
        className="pt-2.5 border-t space-y-2 shrink-0"
        style={{ borderColor: "var(--outline-soft)" }}
      >
        {/* 22-Segment Precision Vertical Tick-Bar Daily Goal & Garmin Level Strip */}
        <button
          type="button"
          onClick={() => onOpenMetricCockpit("steps", "var(--primary)", "步")}
          className="w-full px-2.5 py-2 rounded-xl border text-left cursor-pointer carbon-press"
          style={{ background: "var(--surface)", borderColor: "var(--outline)" }}
        >
          <div className="flex items-center justify-between text-[10.5px] mono mb-1.5">
            <span style={{ color: "var(--text-sub)" }}>
              {tr(lang, "步数目标", "Step Goal")}{" "}
              <strong style={{ color: "var(--text-main)" }}>
                {Math.round(stepRatio * 100)}%
              </strong>
            </span>
            <span style={{ color: "var(--tertiary)" }}>
              Lv.{snapshot.userLevel} · {snapshot.userPoints}/{snapshot.userNextLevelPoints}
            </span>
          </div>
          <div className="flex items-center justify-between gap-[2px] h-2.5">
            {Array.from({ length: totalTicks }, (_, i) => {
              const lit = i < litTicks;
              return (
                <span
                  key={i}
                  className="flex-1 h-full rounded-[1px]"
                  style={{
                    background: lit
                      ? stepRatio >= 1
                        ? "var(--secondary)"
                        : "var(--primary)"
                      : "rgba(150, 152, 168, 0.16)",
                  }}
                />
              );
            })}
          </div>
        </button>

        {/* User Profile & Watch Pod */}
        <button
          type="button"
          onClick={() => onOpenPreferences(snapshot.isConnected ? "design" : "account")}
          title={tr(lang, "偏好设置 (⌘,)", "Preferences (⌘,)")}
          className="w-full flex items-center gap-2.5 p-2.5 rounded-xl border text-left cursor-pointer carbon-press"
          style={{ background: "var(--surface)", borderColor: "var(--outline)" }}
        >
          <div className="relative shrink-0">
            {snapshot.userAvatarUrl && !avatarLoadError ? (
              <img
                src={snapshot.userAvatarUrl}
                alt={snapshot.userFullName}
                onError={onAvatarError}
                className="w-9 h-9 rounded-full object-cover border"
                style={{ borderColor: "var(--primary)" }}
              />
            ) : (
              <div
                className="w-9 h-9 rounded-full flex items-center justify-center font-bold text-sm border"
                style={{
                  background: "var(--surface-hi)",
                  borderColor: "var(--primary)",
                }}
              >
                {snapshot.userInitial}
              </div>
            )}
            <span
              className="absolute -bottom-1 left-1/2 -translate-x-1/2 px-1.5 py-[0.5px] rounded-full text-[9px] mono font-bold text-white"
              style={{ background: "var(--primary-container)" }}
            >
              Lv.{snapshot.userLevel}
            </span>
          </div>
          <div className="min-w-0 flex-1">
            <div className="text-[13px] font-semibold truncate">
              {localizeText(snapshot.userFullName.split("·")[0].trim(), lang)}
            </div>
            {snapshot.isConnected ? (
              <div
                className="text-[11px] mono flex items-center gap-1 mt-0.5"
                style={{ color: "var(--text-sub)" }}
              >
                <Watch className="w-3 h-3 shrink-0" style={{ color: "var(--secondary)" }} />
                <span className="truncate">
                  {localizeText(snapshot.deviceShortLabel || snapshot.deviceModelCode, lang)}
                </span>
              </div>
            ) : (
              <div
                className="text-[10.5px] mono flex items-center gap-1 mt-0.5"
                style={{ color: "var(--tertiary)" }}
              >
                <Watch className="w-3 h-3 shrink-0" style={{ color: "var(--tertiary)" }} />
                <span className="truncate">
                  {(snapshot.deviceModelCode || "FR255") + " · " + tr(lang, "未登录", "Sign in")}
                </span>
              </div>
            )}
          </div>
          <span
            className="w-7 h-7 rounded-lg flex items-center justify-center shrink-0 border"
            style={{
              background: "var(--surface-hi)",
              borderColor: "var(--outline)",
              color: "var(--text-sub)",
            }}
          >
            <Settings className="w-3.5 h-3.5" />
          </span>
        </button>
      </div>
    </aside>
  );
}
