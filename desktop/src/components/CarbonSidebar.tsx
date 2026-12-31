import React, { useMemo } from "react";
import {
  Activity,
  ArrowUpRight,
  Bluetooth,
  Bot,
  Settings,
  Sparkles,
  TrendingUp,
  Trophy,
  Watch,
} from "lucide-react";
import {
  BleHrStatus,
  HomeMetricKind,
  MetricTimeRange,
  ResolvedLanguage,
  TelemetrySnapshot,
  WorkspaceTab,
} from "../types";
import { localizeText, tr } from "../i18n";
import { formatShortcutBadge, ShortcutActionId, ShortcutMap } from "../shortcuts";
import type { PreferencesSectionId } from "./PreferencesModal";

/**
 * Compact 44x13px inline SVG monotone spline sparkline for sidebar telemetry rows.
 * Follows V2 restrained 2-accent monochrome discipline (slate / emerald / subtle pulse red).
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

    const W = 44;
    const H = 13;
    const padX = 2;
    const padY = 2.2;
    const minV = Math.min(...ptsRaw);
    const maxV = Math.max(...ptsRaw);
    const isFlat = maxV - minV < 1e-6;
    const span = Math.max(1e-3, maxV - minV);

    const coords = ptsRaw.map((v, idx) => ({
      x: padX + (idx / Math.max(1, ptsRaw.length - 1)) * (W - padX * 2),
      y: isFlat ? H * 0.5 : padY + (1 - (v - minV) / span) * (H - padY * 2),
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
      width="44"
      height="13"
      viewBox="0 0 44 13"
      className="shrink-0 overflow-visible opacity-85"
      aria-hidden="true"
    >
      <path
        d={pathD}
        fill="none"
        stroke={color}
        strokeWidth="1.35"
        strokeLinecap="round"
        strokeLinejoin="round"
      />
      <circle cx={lastPt.x} cy={lastPt.y} r="1.6" fill={color} />
    </svg>
  );
}

export function CarbonSidebar({
  snapshot,
  lang,
  activeTab,
  selectedActivityId,
  agentSessionCount = 0,
  icloudActive = false,
  avatarLoadError,
  onAvatarError,
  renderSlidingPill,
  onSelectTab,
  onSelectActivity,
  onOpenCalendarHub,
  onOpenMetricCockpit,
  onOpenPreferences,
  bleHr,
  onToggleBleHr,
  shortcuts,
  showCmdOverlay = false,
  updateAvailableVersion = null,
}: {
  snapshot: TelemetrySnapshot;
  lang: ResolvedLanguage;
  activeTab: WorkspaceTab;
  selectedActivityId: string | null;
  agentSessionCount?: number;
  icloudActive?: boolean;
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
  onOpenMetricCockpit: (
    kind: HomeMetricKind,
    accentColor: string,
    unit: string,
    opts?: { title?: string; initialRange?: MetricTimeRange }
  ) => void;
  onOpenPreferences: (section: PreferencesSectionId) => void;
  bleHr?: BleHrStatus | null;
  onToggleBleHr?: () => void;
  shortcuts: ShortcutMap;
  showCmdOverlay?: boolean;
  updateAvailableVersion?: string | null;
}) {
  const now = new Date();
  const todayIso = `${now.getFullYear()}-${String(now.getMonth() + 1).padStart(
    2,
    "0"
  )}-${String(now.getDate()).padStart(2, "0")}`;
  const currentMonthPrefix = `${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, "0")}`;

  // Build real 28-day biometric training rhythm heatmap (4x7)
  const { heatmapDays, activeDaysCount, thisWeekSessions, currentMonthHours } = useMemo(() => {
    const minutesByIso = new Map<string, { mins: number; titles: string[]; count: number }>();
    for (const entry of snapshot.calendarEntries) {
      if (entry.kind === "planned") continue;
      const prev = minutesByIso.get(entry.isoDate) || { mins: 0, titles: [], count: 0 };
      prev.mins += Math.max(15, entry.durationMinutes || 0);
      prev.titles.push(localizeText(entry.title, lang));
      prev.count += 1;
      minutesByIso.set(entry.isoDate, prev);
    }
    for (const act of snapshot.activities) {
      if (!minutesByIso.has(act.isoDate)) {
        minutesByIso.set(act.isoDate, {
          mins: Math.max(15, Math.round((act.durationSeconds || 1800) / 60)),
          titles: [localizeText(act.title, lang)],
          count: 1,
        });
      }
    }

    // Current week Monday ISO
    const mondayOffset = (now.getDay() + 6) % 7;
    const mondayDate = new Date(now.getFullYear(), now.getMonth(), now.getDate() - mondayOffset);
    const mondayIso = `${mondayDate.getFullYear()}-${String(mondayDate.getMonth() + 1).padStart(
      2,
      "0"
    )}-${String(mondayDate.getDate()).padStart(2, "0")}`;

    let weekCount = 0;
    let monthMins = 0;
    for (const [iso, rec] of minutesByIso.entries()) {
      if (iso >= mondayIso && iso <= todayIso) weekCount += rec.count;
      if (iso.startsWith(currentMonthPrefix)) monthMins += rec.mins;
    }

    const days = Array.from({ length: 28 }, (_, idx) => {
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
        mins,
        tier,
        isToday: iso === todayIso,
        summary: rec
          ? `${iso.slice(5)} · ${rec.titles.join(" + ")} (${mins}m)`
          : `${iso.slice(5)} · ${tr(lang, "恢复日", "Rest day")}`,
      };
    });

    return {
      heatmapDays: days,
      activeDaysCount: days.filter((d) => d.tier > 0).length,
      thisWeekSessions: weekCount,
      currentMonthHours: monthMins / 60,
    };
  }, [snapshot.calendarEntries, snapshot.activities, lang, todayIso, currentMonthPrefix]);

  // Zone 4: Contextual monochrome pulse (7-day baselines on My Day -> ZERO duplication with today cards;
  // calm monochrome today vitals on Activities / Trends / Training)
  const sparkRows = useMemo(() => {
    const validWeekDays = snapshot.steps.recentWeekDays.filter((d) => d.steps > 0);
    const avg7dSteps =
      validWeekDays.length > 0
        ? Math.round(
            validWeekDays.reduce((acc, d) => acc + d.steps, 0) / validWeekDays.length
          )
        : snapshot.steps.totalSteps;

    // Exact rolling 7-day running distance (`today - 6d .. today`) so sidebar value, sparkline, and 7D popup match 1:1
    const rolling7dDates = Array.from({ length: 7 }, (_, i) => {
      const d = new Date(now.getFullYear(), now.getMonth(), now.getDate() - (6 - i));
      return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(
        d.getDate()
      ).padStart(2, "0")}`;
    });
    const runKmByDate = new Map<string, number>();
    for (const act of snapshot.activities) {
      if (act.category === "run") {
        runKmByDate.set(act.isoDate, (runKmByDate.get(act.isoDate) ?? 0) + (act.distanceKm || 0));
      }
    }
    const rolling7dRunSeries = rolling7dDates.map(
      (iso) => Math.round((runKmByDate.get(iso) ?? 0) * 10) / 10
    );
    const rolling7dRunKm =
      Math.round(rolling7dRunSeries.reduce((acc, v) => acc + v, 0) * 10) / 10;

    const recentHrvPts = snapshot.hrv.dailyPoints.slice(-7).filter((p) => p.value > 0);
    const avg7dHrv =
      recentHrvPts.length > 0
        ? Math.round(recentHrvPts.reduce((acc, p) => acc + p.value, 0) / recentHrvPts.length)
        : snapshot.hrv.lastNightAvgMs;

    const rhrBase = snapshot.heartRate.sevenDayRestingAvgBpm || snapshot.heartRate.restingBpm || 54;
    const rhrToday = snapshot.heartRate.restingBpm || rhrBase;
    const rhr7dSpark = [rhrBase, rhrBase, rhrBase, rhrBase, rhrBase, rhrBase, rhrToday];

    if (activeTab === "today") {
      return [
        {
          kind: "heartRate" as HomeMetricKind,
          label: tr(lang, "静息心率", "Resting HR"),
          initialRange: "7D" as MetricTimeRange,
          valueText: `${rhrBase} bpm`,
          stroke: "var(--text-sub)",
          cockpitAccent: "#FF6E5A",
          unit: "bpm",
          series: rhr7dSpark,
        },
        {
          kind: "hrv" as HomeMetricKind,
          label: "HRV",
          initialRange: "7D" as MetricTimeRange,
          valueText: avg7dHrv > 0 ? `${avg7dHrv} ms` : "--",
          stroke: "var(--secondary)",
          cockpitAccent: "#3DD69C",
          unit: "ms",
          series:
            recentHrvPts.length >= 2
              ? recentHrvPts.map((p) => p.value)
              : snapshot.hrv.series.slice(-7),
        },
        {
          kind: "runDistance" as HomeMetricKind,
          label: tr(lang, "累计跑量", "Run Dist"),
          initialRange: "7D" as MetricTimeRange,
          valueText: `${rolling7dRunKm.toFixed(1)} km`,
          stroke: "var(--secondary)",
          cockpitAccent: "#3DD69C",
          unit: "km",
          series: rolling7dRunSeries,
        },
        {
          kind: "steps" as HomeMetricKind,
          label: tr(lang, "日均步数", "Avg Steps"),
          initialRange: "7D" as MetricTimeRange,
          valueText: avg7dSteps.toLocaleString(),
          stroke: "var(--text-sub)",
          cockpitAccent: "#3DD69C",
          unit: tr(lang, "步", "steps"),
          series:
            snapshot.steps.recentWeekDays.length >= 2
              ? snapshot.steps.recentWeekDays.map((d) => d.steps)
              : snapshot.steps.hourlyBars,
        },
      ];
    }

    return [
      {
        kind: "heartRate" as HomeMetricKind,
        label: tr(lang, "静息心率", "Resting HR"),
        initialRange: "7D" as MetricTimeRange,
        valueText: `${snapshot.heartRate.restingBpm} bpm`,
        stroke: "var(--hr)",
        cockpitAccent: "#FF6E5A",
        unit: "bpm",
        series: rhr7dSpark,
      },
      {
        kind: "bodyBattery" as HomeMetricKind,
        label: tr(lang, "身体电量", "Body Battery"),
        initialRange: "1D" as MetricTimeRange,
        valueText: `${snapshot.bodyBattery.currentScore} /100`,
        stroke: "var(--secondary)",
        cockpitAccent: "#3DD69C",
        unit: "/100",
        series: snapshot.bodyBattery.series,
      },
      {
        kind: "stress" as HomeMetricKind,
        label: tr(lang, "日间压力", "Day Stress"),
        initialRange: "1D" as MetricTimeRange,
        valueText: `${snapshot.stress.averageScore} ${tr(lang, "放松", "Calm")}`,
        stroke: "var(--text-sub)",
        cockpitAccent: "#E0A150",
        unit: tr(lang, "分", "pts"),
        series: snapshot.stress.stressSeries,
      },
      {
        kind: "sleep" as HomeMetricKind,
        label: tr(lang, "昨晚睡眠", "Last Sleep"),
        initialRange: "7D" as MetricTimeRange,
        valueText: tr(lang, `${snapshot.sleep.score} 分`, `${snapshot.sleep.score} pt`),
        stroke: "var(--secondary)",
        cockpitAccent: "#3DD69C",
        unit: "h",
        series:
          recentHrvPts.length >= 2
            ? recentHrvPts.map((p) => p.value)
            : snapshot.hrv.series.slice(-7),
      },
    ];
  }, [activeTab, snapshot, lang, todayIso]);

  // Zone 5: Recent workouts — skip today's featured workout when on `today` tab to avoid duplication
  const hasTodayFeaturedWorkout =
    activeTab === "today" &&
    snapshot.activities.length > 0 &&
    snapshot.activities[0].isoDate === todayIso;

  const recentSessions = useMemo(() => {
    const base = hasTodayFeaturedWorkout
      ? snapshot.activities.slice(1, 4)
      : snapshot.activities.slice(0, 3);
    return base.length > 0 ? base : snapshot.activities.slice(0, 3);
  }, [snapshot.activities, hasTodayFeaturedWorkout]);

  // Zone 6: 22-segment step goal meter — NEVER cap the displayed percentage at 100%!
  const rawStepRatio = Math.max(
    0,
    snapshot.steps.totalSteps / Math.max(1, snapshot.steps.dailyGoal)
  );
  const displayStepPct = Math.round(rawStepRatio * 100);
  const visualStepRatio = Math.min(1, rawStepRatio);
  const totalTicks = 22;
  const litTicks =
    snapshot.steps.totalSteps > 0
      ? Math.max(2, Math.round(visualStepRatio * totalTicks))
      : 0;

  return (
    <aside
      className="w-[252px] border-r flex flex-col justify-between px-3.5 pb-3.5 pt-2.5 shrink-0 select-none"
      style={{ background: "var(--bg-sidebar)", borderColor: "var(--outline)" }}
    >
      <div className="flex-1 min-h-0 flex flex-col overflow-y-auto pr-0.5">
        {/* macOS Traffic-Light Safe Drag Handle */}
        <div data-tauri-drag-region className="h-5 shrink-0 mb-1.5" />

        {/* Zone 1: Editorial Brand Header */}
        <div
          data-tauri-drag-region
          className="flex items-center px-1 mb-3 shrink-0"
        >
          <div className="flex items-center gap-2.5 min-w-0 pointer-events-none">
            <img
              src="/logo.png"
              alt="CarbonTrack"
              className="w-7 h-7 rounded-lg object-cover border border-white/15 shrink-0"
              style={{ boxShadow: "0 0 12px rgba(255, 68, 46, 0.18)" }}
            />
            <span className="brand-wordmark text-[16.5px] truncate">
              CarbonTrack
            </span>
          </div>
        </div>

        {/* Zone 2: 28-Day Training Rhythm Heatmap (No Readiness/ACWR duplication!) */}
        <button
          type="button"
          onClick={onOpenCalendarHub}
          title={tr(lang, "点击查看当月训练日历", "Open Monthly Training Calendar")}
          className="w-full text-left p-3 rounded-xl border mb-3 shrink-0 cursor-pointer carbon-press"
          style={{
            background: "var(--surface)",
            borderColor: "var(--outline)",
          }}
        >
          <div className="flex items-center justify-between text-[10px] mono mb-1">
            <span className="flex items-center gap-1.5 font-semibold" style={{ color: "var(--secondary)" }}>
              <span
                className="w-1.5 h-1.5 rounded-full"
                style={{ background: "var(--secondary)" }}
              />
              {tr(lang, "28天训练节律", "28D RHYTHM")}
            </span>
            <span style={{ color: "var(--text-muted)" }}>
              {tr(lang, `本周 ${thisWeekSessions} 练`, `${thisWeekSessions} this wk`)}
            </span>
          </div>

          <div className="flex items-baseline justify-between mb-2.5">
            <div className="flex items-baseline gap-1.5">
              <span className="mono text-[21px] font-bold leading-none tracking-tight" style={{ color: "var(--text-main)" }}>
                {activeDaysCount}
              </span>
              <span className="text-[11px] font-medium" style={{ color: "var(--text-sub)" }}>
                {tr(lang, "次训练", "sessions")}
              </span>
            </div>
            <span className="mono text-[10.5px]" style={{ color: "var(--text-sub)" }}>
              {tr(lang, "当月", "Mo")}{" "}
              <strong style={{ color: "var(--text-main)" }}>
                {currentMonthHours.toFixed(1)} h
              </strong>
            </span>
          </div>

          {/* 4x7 Emerald Training Density Matrix */}
          <div className="grid grid-cols-7 gap-[3.5px] mb-1.5">
            {heatmapDays.map((cell) => {
              const bg =
                cell.tier === 3
                  ? "var(--secondary)"
                  : cell.tier === 2
                  ? "rgba(61, 214, 156, 0.54)"
                  : cell.tier === 1
                  ? "rgba(61, 214, 156, 0.24)"
                  : "rgba(150, 152, 168, 0.11)";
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
            <span>{tr(lang, "4周热力分布", "4W HEATMAP")}</span>
            <span className="flex items-center gap-1">
              <span>{tr(lang, "低", "Low")}</span>
              <span className="w-1.5 h-1.5 rounded-[1.5px] inline-block bg-[rgba(150,152,168,0.16)]" />
              <span className="w-1.5 h-1.5 rounded-[1.5px] inline-block bg-[rgba(61,214,156,0.28)]" />
              <span className="w-1.5 h-1.5 rounded-[1.5px] inline-block bg-[rgba(61,214,156,0.58)]" />
              <span className="w-1.5 h-1.5 rounded-[1.5px] inline-block" style={{ background: "var(--secondary)" }} />
              <span>{tr(lang, "高", "High")}</span>
            </span>
          </div>
        </button>

        {/* Zone 3: Primary Workspaces (Clean by default; Hold ⌘ overlays crisp keycaps!) */}
        <nav className="space-y-0.5 pb-3 border-b shrink-0" style={{ borderColor: "var(--outline-soft)" }}>
          {(
            [
              ["today", tr(lang, "今日概览", "My Day"), Sparkles, null, "navToday"],
              [
                "activities",
                tr(lang, "运动记录", "Activities"),
                Activity,
                `${snapshot.activities.length}`,
                "navActivities",
              ],
              [
                "trends",
                tr(lang, "体能趋势", "Trends"),
                TrendingUp,
                snapshot.performance.vo2Max > 0 ? `VO2 ${Math.round(snapshot.performance.vo2Max)}` : null,
                "navTrends",
              ],
              [
                "hub",
                tr(lang, "训练计划", "Training"),
                Trophy,
                tr(lang, "日历", "Cal"),
                "navHub",
              ],
              [
                "coach",
                tr(lang, "AI 教练", "AI Coach"),
                Bot,
                agentSessionCount > 0 ? `${agentSessionCount}` : icloudActive ? "iCloud" : "AI",
                "navCoach",
              ],
            ] as ReadonlyArray<readonly [WorkspaceTab, string, typeof Sparkles, string | null, ShortcutActionId]>
          ).map(([id, title, Icon, countBadge, shortcutId]) => {
            const active = activeTab === id;
            const shortcutLabel = formatShortcutBadge(shortcuts[shortcutId]);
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
                    background: "rgba(255, 85, 65, 0.13)",
                    borderColor: "rgba(255, 85, 65, 0.36)",
                  })}
                <span className="relative z-10 flex items-center gap-2.5 min-w-0">
                  <Icon className="w-3.5 h-3.5 shrink-0" />
                  <span className="truncate">{title}</span>
                </span>
                {countBadge && (
                  <span
                    className={`relative z-10 px-1.5 py-[0.5px] rounded text-[9.5px] mono font-semibold shrink-0 transition-opacity duration-120 ${
                      showCmdOverlay ? "opacity-0" : "opacity-100"
                    }`}
                    style={{
                      background: active ? "rgba(255, 85, 65, 0.16)" : "var(--surface)",
                      color: active ? "var(--primary)" : "var(--text-muted)",
                    }}
                  >
                    {countBadge}
                  </span>
                )}
                {showCmdOverlay && (
                  <span className="cmd-keycap-overlay absolute right-2 top-1/2 -translate-y-1/2 z-20 px-1.5 py-[1px] rounded-md mono text-[10px] font-semibold pointer-events-none">
                    {shortcutLabel}
                  </span>
                )}
              </button>
            );
          })}
        </nav>

        {/* Zone 4: Contextual Monochrome Reference Strip */}
        <div className="py-3 border-b shrink-0" style={{ borderColor: "var(--outline-soft)" }}>
          <div className="flex items-center justify-between px-1.5 mb-1.5">
            <span
              className="text-[10px] font-semibold uppercase tracking-wider"
              style={{ color: "var(--text-muted)" }}
            >
              {activeTab === "today"
                ? tr(lang, "近 7 日基线", "7D BASELINE")
                : tr(lang, "今日生理速览", "TODAY VITALS")}
            </span>
            <ArrowUpRight className="w-3 h-3" style={{ color: "var(--text-muted)" }} />
          </div>

          <div className="space-y-0.5">
            {sparkRows.map((row) => (
              <button
                key={row.kind}
                type="button"
                onClick={() =>
                  onOpenMetricCockpit(row.kind, row.cockpitAccent, row.unit, {
                    title: row.label,
                    initialRange: row.initialRange,
                  })
                }
                title={tr(lang, `查看${row.label}完整曲线`, `Inspect ${row.label} trend`)}
                className="w-full px-2 py-[5px] rounded-lg flex items-center justify-between gap-2 text-left cursor-pointer sidebar-ghost-row"
              >
                <span
                  className="text-[12px] truncate min-w-0 flex-1"
                  style={{ color: "var(--text-sub)" }}
                >
                  {row.label}
                </span>
                <SidebarInlineSparkline series={row.series} color={row.stroke} />
                <span
                  className="mono text-[11.5px] font-semibold text-right w-[62px] shrink-0"
                  style={{ color: "var(--text-main)" }}
                >
                  {row.valueText}
                </span>
              </button>
            ))}
          </div>
        </div>

        {/* Zone 5: Recent / Prior Sessions Quick-Jump List (Monochrome Accent + Real Non-Duplicate Metric) */}
        {recentSessions.length > 0 && (
          <div className="pt-3 pb-2 shrink-0">
            <div className="flex items-center justify-between px-1.5 mb-1.5">
              <span
                className="text-[10px] font-semibold uppercase tracking-wider"
                style={{ color: "var(--text-muted)" }}
              >
                {hasTodayFeaturedWorkout
                  ? tr(lang, "过往训练", "PRIOR SESSIONS")
                  : tr(lang, "近期训练", "RECENT SESSIONS")}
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
              {(() => {
                const hasSelectedRecent =
                  activeTab === "activities" &&
                  recentSessions.some((a) => a.id === selectedActivityId);
                return recentSessions.map((act, idx) => {
                  const isSelected = activeTab === "activities" && selectedActivityId === act.id;
                  const barColor = isSelected
                    ? "var(--primary)"
                    : !hasSelectedRecent && idx === 0
                    ? "var(--primary)"
                    : "rgba(152, 157, 170, 0.34)";

                  const rightMetric =
                    act.category === "strength" && act.totalVolumeKg > 0
                      ? act.totalVolumeKg >= 1000
                        ? `${(act.totalVolumeKg / 1000).toFixed(1)} t`
                        : `${Math.round(act.totalVolumeKg)} kg`
                      : act.category === "run" && act.distanceKm >= 0.2
                      ? `${act.distanceKm.toFixed(1)} km`
                      : act.caloriesKcal > 0
                      ? `${act.caloriesKcal} kcal`
                      : act.distanceKm >= 0.2
                      ? `${act.distanceKm.toFixed(1)} km`
                      : act.avgHr > 0
                      ? `${act.avgHr} bpm`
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
                        style={{ color: isSelected ? "var(--text-main)" : "var(--text-sub)" }}
                      >
                        {rightMetric}
                      </span>
                    </button>
                  );
                });
              })()}
            </div>
          </div>
        )}
      </div>

      {/* Zone 6: Grounded Bottom Step Goal Meter (True Uncapped %) + Profile & Watch Pod */}
      <div
        className="pt-2.5 border-t space-y-2 shrink-0"
        style={{ borderColor: "var(--outline-soft)" }}
      >
        <button
          type="button"
          onClick={() => onOpenMetricCockpit("steps", "#3DD69C", tr(lang, "步", "steps"))}
          title={tr(lang, "查看步数多周期趋势", "Open step history trend")}
          className="w-full px-2.5 py-2 rounded-xl border text-left cursor-pointer carbon-press"
          style={{ background: "var(--surface)", borderColor: "var(--outline)" }}
        >
          <div className="flex items-center justify-between text-[10.5px] mono mb-1.5">
            <span style={{ color: "var(--text-sub)" }}>
              {tr(lang, "步数达标", "Step Goal")}{" "}
              <strong style={{ color: rawStepRatio >= 1 ? "var(--secondary)" : "var(--text-main)" }}>
                {displayStepPct}%
              </strong>
            </span>
            <span style={{ color: "var(--text-muted)" }}>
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
                      ? rawStepRatio >= 1
                        ? "var(--secondary)"
                        : "rgba(61, 214, 156, 0.72)"
                      : "rgba(150, 152, 168, 0.14)",
                  }}
                />
              );
            })}
          </div>
        </button>

        {/* User Profile & Watch Pod (with integrated Watch BLE Heart Rate toggle) */}
        <div
          onClick={() => onOpenPreferences(snapshot.isConnected ? "general" : "account")}
          role="button"
          tabIndex={0}
          onKeyDown={(e) => {
            if (e.key === "Enter" || e.key === " ") {
              e.preventDefault();
              onOpenPreferences(snapshot.isConnected ? "general" : "account");
            }
          }}
          title={tr(
            lang,
            `打开偏好设置 (${formatShortcutBadge(shortcuts.openPreferences)})`,
            `Open Preferences (${formatShortcutBadge(shortcuts.openPreferences)})`
          )}
          className="w-full flex items-center gap-2 p-2.5 rounded-xl border text-left cursor-pointer carbon-press"
          style={{ background: "var(--surface)", borderColor: "var(--outline)" }}
        >
          <div className="relative shrink-0">
            {snapshot.userAvatarUrl && !avatarLoadError ? (
              <img
                src={snapshot.userAvatarUrl}
                alt={snapshot.userFullName}
                onError={onAvatarError}
                className="w-9 h-9 rounded-full object-cover border"
                style={{ borderColor: "var(--outline-hover)" }}
              />
            ) : (
              <div
                className="w-9 h-9 rounded-full flex items-center justify-center font-bold text-sm border"
                style={{
                  background: "var(--surface-hi)",
                  borderColor: "var(--outline-hover)",
                }}
              >
                {snapshot.userInitial}
              </div>
            )}
            <span
              className="absolute -bottom-1 left-1/2 -translate-x-1/2 px-1.5 py-[0.5px] rounded-full text-[9px] mono font-semibold border whitespace-nowrap"
              style={{
                background: "var(--surface-hi)",
                borderColor: "var(--outline-hover)",
                color: "var(--text-main)",
                boxShadow: "0 2px 6px rgba(0, 0, 0, 0.35)",
              }}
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
                className="text-[11px] mono flex items-center gap-1 mt-0.5 min-w-0"
                style={{ color: "var(--text-sub)" }}
              >
                <Watch className="w-3 h-3 shrink-0" style={{ color: "var(--secondary)" }} />
                <span className="truncate">
                  {localizeText(snapshot.deviceShortLabel || snapshot.deviceModelCode, lang)}
                </span>
              </div>
            ) : (
              <div
                className="text-[10.5px] mono flex items-center gap-1 mt-0.5 min-w-0"
                style={{ color: "var(--tertiary)" }}
              >
                <Watch className="w-3 h-3 shrink-0" style={{ color: "var(--tertiary)" }} />
                <span className="truncate">
                  {(snapshot.deviceModelCode || "FR255") + " · " + tr(lang, "未登录", "Sign in")}
                </span>
              </div>
            )}
          </div>

          <div className="flex items-center gap-1.5 shrink-0">
            {onToggleBleHr && (() => {
              const isLive = Boolean(bleHr?.isStreaming && bleHr.liveBpm != null);
              const isScanning = Boolean(bleHr?.isListening && !isLive);
              const isDenied = bleHr?.state === "unauthorized";
              return (
                <button
                  type="button"
                  onClick={(e) => {
                    e.stopPropagation();
                    onToggleBleHr();
                  }}
                  title={
                    isLive
                      ? tr(
                          lang,
                          `蓝牙实时心率直连中 (${bleHr?.liveBpm} bpm${bleHr?.latestRrMs ? ` · RR ${bleHr.latestRrMs}ms` : ""}) · 点击停止`,
                          `1Hz BLE Live HR (${bleHr?.liveBpm} bpm${bleHr?.latestRrMs ? ` · RR ${bleHr.latestRrMs}ms` : ""}) · Click to stop`
                        )
                      : isScanning
                      ? tr(
                          lang,
                          "正在监听手表「心率推送」(BLE 0x180D) · 点击停止",
                          "Scanning watch HR Broadcast (BLE 0x180D) · Click to stop"
                        )
                      : isDenied
                      ? tr(
                          lang,
                          "蓝牙权限未开启 · 请在系统设置中授权 CarbonTrack",
                          "Bluetooth permission denied · Enable in System Settings"
                        )
                      : tr(
                          lang,
                          "点击开启手表 1Hz 蓝牙实时心率 (BLE 0x180D)",
                          "Connect 1Hz BLE Live Heart Rate (0x180D)"
                        )
                  }
                  aria-label={tr(lang, "切换蓝牙实时心率", "Toggle BLE Live Heart Rate")}
                  className="relative w-7 h-7 rounded-lg border flex items-center justify-center shrink-0 cursor-pointer carbon-press"
                  style={{
                    background: isLive
                      ? "rgba(255, 85, 65, 0.16)"
                      : isScanning
                      ? "rgba(61, 214, 156, 0.14)"
                      : isDenied
                      ? "rgba(245, 158, 11, 0.14)"
                      : "var(--surface-hi)",
                    borderColor: isLive
                      ? "rgba(255, 85, 65, 0.48)"
                      : isScanning
                      ? "rgba(61, 214, 156, 0.38)"
                      : isDenied
                      ? "rgba(245, 158, 11, 0.42)"
                      : "var(--outline)",
                    color: isLive
                      ? "var(--primary)"
                      : isScanning
                      ? "var(--secondary)"
                      : isDenied
                      ? "var(--tertiary)"
                      : "var(--text-sub)",
                  }}
                >
                  <Bluetooth className={`w-3.5 h-3.5 ${isScanning ? "animate-pulse" : ""}`} />
                  {isLive && (
                    <span
                      className="absolute -top-0.5 -right-0.5 w-1.5 h-1.5 rounded-full animate-pulse"
                      style={{ background: "var(--primary)" }}
                    />
                  )}
                  {showCmdOverlay && (
                    <span className="cmd-keycap-overlay absolute -top-6 left-1/2 -translate-x-1/2 z-30 px-1.5 py-[1px] rounded-md mono text-[9.5px] font-semibold whitespace-nowrap pointer-events-none">
                      {formatShortcutBadge(shortcuts.toggleBleHr)}
                    </span>
                  )}
                </button>
              );
            })()}
            <span
              className="relative w-7 h-7 rounded-lg flex items-center justify-center shrink-0 border"
              title={
                updateAvailableVersion
                  ? tr(
                      lang,
                      `发现新版本 v${updateAvailableVersion} · 打开偏好设置查看`,
                      `Update available (v${updateAvailableVersion}) · Open Preferences`
                    )
                  : undefined
              }
              style={{
                background: "var(--surface-hi)",
                borderColor: "var(--outline)",
                color: "var(--text-sub)",
              }}
            >
              <Settings className="w-3.5 h-3.5" />
              {updateAvailableVersion && (
                <span
                  className="absolute -top-0.5 -right-0.5 w-2 h-2 rounded-full ring-2"
                  style={{
                    background: "var(--primary)",
                    boxShadow: "0 0 6px rgba(255, 85, 65, 0.55)",
                    ["--tw-ring-color" as string]: "var(--surface)",
                  }}
                />
              )}
              {showCmdOverlay && (
                <span className="cmd-keycap-overlay absolute -top-6 left-1/2 -translate-x-1/2 z-30 px-1.5 py-[1px] rounded-md mono text-[9.5px] font-semibold whitespace-nowrap pointer-events-none">
                  {formatShortcutBadge(shortcuts.openPreferences)}
                </span>
              )}
            </span>
          </div>
        </div>
      </div>
    </aside>
  );
}
