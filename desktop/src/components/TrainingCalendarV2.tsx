import React, { useEffect, useMemo, useState } from "react";
import { ArrowRight, Calendar, ChevronLeft, ChevronRight, Plus, RotateCcw, Trash2 } from "lucide-react";
import {
  ResolvedLanguage,
  StructuredWorkoutItem,
  TelemetrySnapshot,
} from "../types";
import { localizeText, tr } from "../i18n";

interface LocalPlanEntry {
  workoutId: string;
  title: string;
  sport: string;
  durationText: string;
  summary: string;
  stepsSynced: boolean;
}

const LOCAL_PLANS_KEY = "carbontrack.local_calendar_plans.v1";

function loadLocalPlans(): Record<string, LocalPlanEntry> {
  try {
    const raw = localStorage.getItem(LOCAL_PLANS_KEY);
    if (raw) return JSON.parse(raw);
  } catch (_) {}
  return {};
}

export function TrainingCalendarV2({
  snapshot,
  lang,
  cardPad,
  enterCls,
  onSelectActivity,
  onJumpToWorkoutsTab,
  onToast,
}: {
  snapshot: TelemetrySnapshot;
  lang: ResolvedLanguage;
  cardPad: string;
  enterCls: string;
  onSelectActivity: (activityId: string) => void;
  onJumpToWorkoutsTab: () => void;
  onToast: (msg: string) => void;
}) {
  const now = new Date();
  const todayIso = `${now.getFullYear()}-${String(now.getMonth() + 1).padStart(
    2,
    "0"
  )}-${String(now.getDate()).padStart(2, "0")}`;

  const [viewYear, setViewYear] = useState(now.getFullYear());
  const [viewMonth, setViewMonth] = useState(now.getMonth()); // 0-indexed
  const [selectedIso, setSelectedIso] = useState(todayIso);
  const [localPlans, setLocalPlans] = useState<Record<string, LocalPlanEntry>>(() => loadLocalPlans());
  const [planHistory, setPlanHistory] = useState<Array<Record<string, LocalPlanEntry>>>([]);

  const persistLocalPlans = (next: Record<string, LocalPlanEntry>, pushUndo = true) => {
    if (pushUndo) {
      setPlanHistory((prev) => [...prev.slice(-10), localPlans]);
    }
    setLocalPlans(next);
    try {
      localStorage.setItem(LOCAL_PLANS_KEY, JSON.stringify(next));
    } catch (_) {}
  };

  const handleUndoPlan = () => {
    if (planHistory.length === 0) return;
    const prev = planHistory[planHistory.length - 1];
    setPlanHistory((h) => h.slice(0, -1));
    persistLocalPlans(prev, false);
    onToast(tr(lang, "已撤销上一次日历安排", "Reverted last calendar change"));
  };

  // Cmd+Z undo for local plan assignment
  useEffect(() => {
    if (planHistory.length === 0) return;
    const onKey = (e: KeyboardEvent) => {
      if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === "z" && !e.shiftKey) {
        if (e.target instanceof HTMLInputElement || e.target instanceof HTMLTextAreaElement) return;
        e.preventDefault();
        handleUndoPlan();
      }
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [planHistory, localPlans]);

  const monthPrefix = `${viewYear}-${String(viewMonth + 1).padStart(2, "0")}`;

  // STRICT current-month summary (NEVER includes dimmed cross-month padding days like 11/30 or 1/1!)
  const { monthCompletedCount, monthRunKm, monthHoursText } = useMemo(() => {
    const inMonth = snapshot.calendarEntries.filter(
      (c) => c.isoDate.startsWith(monthPrefix) && c.kind !== "planned"
    );
    const runKm = inMonth
      .filter((c) => c.kind === "run")
      .reduce((acc, c) => acc + c.distanceKm, 0);
    const mins = inMonth.reduce((acc, c) => acc + c.durationMinutes, 0);
    const hoursText =
      mins >= 60 ? `${Math.floor(mins / 60)}h ${mins % 60}m` : `${mins}m`;
    return {
      monthCompletedCount: inMonth.length,
      monthRunKm: runKm,
      monthHoursText: hoursText,
    };
  }, [snapshot.calendarEntries, monthPrefix]);

  // 35 or 42 cell Monday-aligned calendar matrix
  const gridDays = useMemo(() => {
    const firstOfMonth = new Date(viewYear, viewMonth, 1);
    const daysInMonth = new Date(viewYear, viewMonth + 1, 0).getDate();
    const startOffset = (firstOfMonth.getDay() + 6) % 7;
    const totalCells = startOffset + daysInMonth > 35 ? 42 : 35;
    const gridStart = new Date(viewYear, viewMonth, 1 - startOffset);

    const byDate = new Map<string, TelemetrySnapshot["calendarEntries"]>();
    for (const entry of snapshot.calendarEntries) {
      const list = byDate.get(entry.isoDate) || [];
      list.push(entry);
      byDate.set(entry.isoDate, list);
    }

    return Array.from({ length: totalCells }, (_, i) => {
      const d = new Date(gridStart.getFullYear(), gridStart.getMonth(), gridStart.getDate() + i);
      const iso = `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(
        2,
        "0"
      )}-${String(d.getDate()).padStart(2, "0")}`;
      return {
        iso,
        dayNumber: d.getDate(),
        inCurrentMonth: d.getMonth() === viewMonth,
        isToday: iso === todayIso,
        entries: byDate.get(iso) || [],
        localPlan: localPlans[iso] || null,
      };
    });
  }, [viewYear, viewMonth, snapshot.calendarEntries, todayIso, localPlans]);

  const selectedCell = useMemo(
    () =>
      gridDays.find((c) => c.iso === selectedIso) || {
        iso: selectedIso,
        dayNumber: Number(selectedIso.slice(8, 10)) || 1,
        inCurrentMonth: selectedIso.startsWith(monthPrefix),
        isToday: selectedIso === todayIso,
        entries: snapshot.calendarEntries.filter((e) => e.isoDate === selectedIso),
        localPlan: localPlans[selectedIso] || null,
      },
    [gridDays, selectedIso, monthPrefix, todayIso, snapshot.calendarEntries, localPlans]
  );

  const selectedCompleted = selectedCell.entries.filter((e) => e.kind !== "planned");
  const selectedSyncedPlans = selectedCell.entries.filter((e) => e.kind === "planned");

  const shiftMonth = (delta: number) => {
    const next = new Date(viewYear, viewMonth + delta, 1);
    setViewYear(next.getFullYear());
    setViewMonth(next.getMonth());
  };

  const assignWorkoutToSelectedDay = (wk: StructuredWorkoutItem) => {
    const next: Record<string, LocalPlanEntry> = {
      ...localPlans,
      [selectedIso]: {
        workoutId: wk.id,
        title: wk.title,
        sport: wk.sport,
        durationText: wk.durationText,
        summary: wk.summary,
        stepsSynced: wk.stepsSynced ?? wk.steps.length > 0,
      },
    };
    persistLocalPlans(next);
    onToast(
      tr(
        lang,
        `已为 ${selectedIso.slice(5)} 安排「${wk.title}」（仅本机）`,
        `Scheduled "${localizeText(wk.title, lang)}" for ${selectedIso.slice(5)} (Local)`
      )
    );
  };

  const removeLocalPlanForSelectedDay = () => {
    if (!localPlans[selectedIso]) return;
    const next = { ...localPlans };
    delete next[selectedIso];
    persistLocalPlans(next);
    onToast(tr(lang, `已移除 ${selectedIso.slice(5)} 本机安排`, `Removed local plan on ${selectedIso.slice(5)}`));
  };

  const formatWeekdayZh = (iso: string) => {
    const [y, m, d] = iso.split("-").map(Number);
    const dt = new Date(y, (m || 1) - 1, d || 1);
    const zh = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"];
    const en = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];
    return tr(lang, zh[dt.getDay()], en[dt.getDay()]);
  };

  return (
    <div className={`flex-1 min-h-0 grid grid-cols-[minmax(0,1fr)_328px] gap-3.5 overflow-hidden ${enterCls}`}>
      {/* LEFT: Full Month 7-Column Calendar Matrix (`minmax(0, 1fr)` prevents any horizontal overflow!) */}
      <div className={`min-w-0 min-h-0 carbon-card ${cardPad} flex flex-col gap-2.5 overflow-hidden`}>
        {/* Calendar Header Bar */}
        <div className="flex items-center justify-between gap-3 shrink-0 flex-wrap">
          <div className="flex items-center gap-2">
            <button
              type="button"
              onClick={() => shiftMonth(-1)}
              title={tr(lang, "上个月", "Previous month")}
              aria-label={tr(lang, "上个月", "Previous month")}
              className="expand-icon-btn !w-7 !h-7"
            >
              <ChevronLeft className="w-3.5 h-3.5" />
            </button>
            <h3 className="font-semibold text-[15px] mono min-w-[94px] text-center">
              {tr(lang, `${viewYear} 年 ${viewMonth + 1} 月`, `${viewYear}-${String(viewMonth + 1).padStart(2, "0")}`)}
            </h3>
            <button
              type="button"
              onClick={() => shiftMonth(1)}
              title={tr(lang, "下个月", "Next month")}
              aria-label={tr(lang, "下个月", "Next month")}
              className="expand-icon-btn !w-7 !h-7"
            >
              <ChevronRight className="w-3.5 h-3.5" />
            </button>
            <button
              type="button"
              onClick={() => {
                setViewYear(now.getFullYear());
                setViewMonth(now.getMonth());
                setSelectedIso(todayIso);
              }}
              className="px-2.5 py-1 rounded-lg border text-[11px] font-medium cursor-pointer carbon-press ml-1"
              style={{ background: "var(--surface-hi)", borderColor: "var(--outline)", color: "var(--text-main)" }}
            >
              {tr(lang, `回到今天 (${now.getMonth() + 1}/${now.getDate()})`, "Today")}
            </button>
          </div>

          {/* Strictly Current-Month Aggregated Stats */}
          <div className="flex items-center gap-3 mono text-[11.5px]" style={{ color: "var(--text-sub)" }}>
            <span className="text-[10.5px]" style={{ color: "var(--text-muted)" }}>
              {tr(lang, `仅统计 ${viewMonth + 1} 月`, `${viewMonth + 1}M only`)}
            </span>
            <span>
              {tr(lang, "已完成", "Done")}{" "}
              <strong style={{ color: "var(--text-main)" }}>{monthCompletedCount}</strong>
            </span>
            <span>
              {tr(lang, "纯跑步", "Run")}{" "}
              <strong style={{ color: "var(--secondary)" }}>{monthRunKm.toFixed(1)} km</strong>
            </span>
            <span>
              {tr(lang, "总时长", "Time")}{" "}
              <strong style={{ color: "var(--text-main)" }}>{monthHoursText}</strong>
            </span>
          </div>
        </div>

        {/* 7 Weekday Headers */}
        <div
          className="grid grid-cols-[repeat(7,minmax(0,1fr))] gap-1.5 text-[11px] font-medium px-1 shrink-0"
          style={{ color: "var(--text-muted)" }}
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

        {/* Calendar Grid Cells */}
        <div
          className={`flex-1 min-h-0 grid grid-cols-[repeat(7,minmax(0,1fr))] gap-1.5 ${
            gridDays.length > 35 ? "grid-rows-6" : "grid-rows-5"
          }`}
        >
          {gridDays.map((cell) => {
            const isSelected = cell.iso === selectedIso;
            const dayMins = cell.entries
              .filter((e) => e.kind !== "planned")
              .reduce((acc, e) => acc + e.durationMinutes, 0);
            return (
              <button
                key={cell.iso}
                type="button"
                onClick={() => setSelectedIso(cell.iso)}
                className="p-2 rounded-xl border text-left flex flex-col justify-between gap-1 min-w-0 min-h-0 overflow-hidden cursor-pointer carbon-press"
                style={{
                  background: isSelected
                    ? "rgba(61, 214, 156, 0.08)"
                    : cell.isToday
                    ? "rgba(255, 85, 65, 0.05)"
                    : "var(--bg-subpanel)",
                  borderColor: isSelected
                    ? "var(--secondary)"
                    : cell.isToday
                    ? "rgba(255, 85, 65, 0.45)"
                    : "var(--outline-soft)",
                  opacity: cell.inCurrentMonth ? 1 : 0.36,
                }}
              >
                <div className="flex items-center justify-between text-[11px] mono w-full shrink-0">
                  <span
                    className={`font-semibold ${cell.isToday ? "px-1.5 py-0.2 rounded text-[10px]" : ""}`}
                    style={
                      cell.isToday
                        ? { background: "var(--primary)", color: "var(--on-primary)" }
                        : { color: cell.entries.length > 0 ? "var(--text-main)" : "var(--text-muted)" }
                    }
                  >
                    {cell.dayNumber}
                  </span>
                  {dayMins > 0 && (
                    <span className="text-[9.5px]" style={{ color: "var(--text-muted)" }}>
                      {dayMins}m
                    </span>
                  )}
                </div>

                <div className="flex-1 min-h-0 w-full space-y-1 overflow-hidden">
                  {cell.entries.slice(0, 2).map((ce) => (
                    <div
                      key={ce.id}
                      className="px-1.5 py-0.5 rounded-md text-[10px] truncate border"
                      style={{
                        background:
                          ce.kind === "planned"
                            ? "rgba(224,161,80,0.10)"
                            : "rgba(61,214,156,0.10)",
                        borderColor:
                          ce.kind === "planned"
                            ? "rgba(224,161,80,0.32)"
                            : "rgba(61,214,156,0.24)",
                        color: "var(--text-main)",
                      }}
                    >
                      <span className="inline-block w-1.5 h-1.5 rounded-full mr-1 align-middle" style={{ background: ce.kind === "planned" ? "var(--tertiary)" : "var(--secondary)" }} />
                      {localizeText(ce.title, lang)}
                    </div>
                  ))}
                  {cell.localPlan && (
                    <div
                      className="px-1.5 py-0.5 rounded-md text-[10px] truncate border border-dashed"
                      style={{
                        background: "rgba(255,85,65,0.08)",
                        borderColor: "rgba(255,85,65,0.38)",
                        color: "var(--text-main)",
                      }}
                    >
                      {localizeText(cell.localPlan.title, lang)}
                    </div>
                  )}
                </div>
              </button>
            );
          })}
        </div>
      </div>

      {/* RIGHT: In-Place Date Inspector & Quick Local Workout Assignment */}
      <div className={`min-w-0 min-h-0 carbon-card ${cardPad} flex flex-col justify-between gap-3 overflow-hidden`}>
        <div className="shrink-0 flex items-center justify-between gap-2 pb-2.5 border-b" style={{ borderColor: "var(--outline-soft)" }}>
          <div>
            <div className="text-[11px] mono" style={{ color: "var(--secondary)" }}>
              {tr(lang, "已选中日期", "Selected Date")}
            </div>
            <div className="text-[15px] font-semibold mt-0.5">
              {selectedIso.slice(5).replace("-", "/")} · {formatWeekdayZh(selectedIso)}
              {selectedCell.isToday ? ` (${tr(lang, "今天", "Today")})` : ""}
            </div>
          </div>
          {planHistory.length > 0 && (
            <button
              type="button"
              onClick={handleUndoPlan}
              className="px-2 py-1 rounded-lg border text-[10.5px] mono flex items-center gap-1 cursor-pointer carbon-press"
              style={{ background: "var(--surface-hi)", borderColor: "var(--outline)", color: "var(--secondary)" }}
            >
              <RotateCcw className="w-3 h-3" />
              <span>⌘Z</span>
            </button>
          )}
        </div>

        {/* Completed & Scheduled Items for Selected Day */}
        <div className="flex-1 min-h-0 overflow-y-auto space-y-3 pr-0.5">
          {selectedCompleted.length > 0 && (
            <div className="space-y-1.5">
              <div className="text-[11px] font-medium" style={{ color: "var(--text-muted)" }}>
                {tr(lang, "当日已完成训练", "Completed Workouts")}
              </div>
              {selectedCompleted.map((ce) => {
                const rawActId = ce.id.startsWith("cal-") ? ce.id.slice(4) : ce.id;
                const matchedAct = snapshot.activities.find((a) => a.id === rawActId);
                return (
                  <div
                    key={ce.id}
                    className="p-3 rounded-xl border flex flex-col gap-1.5"
                    style={{ background: "var(--bg-subpanel)", borderColor: "var(--outline)" }}
                  >
                    <div className="flex items-center justify-between gap-2">
                      <span className="font-semibold text-[13px] truncate">{localizeText(ce.title, lang)}</span>
                      <span className="px-1.5 py-0.5 rounded text-[10px] mono" style={{ background: "rgba(61,214,156,0.14)", color: "var(--secondary)" }}>
                        {tr(lang, "已完成", "Done")}
                      </span>
                    </div>
                    <div className="mono text-[11.5px]" style={{ color: "var(--text-sub)" }}>
                      {localizeText(ce.metricText, lang)}
                    </div>
                    {matchedAct && (
                      <button
                        type="button"
                        onClick={() => onSelectActivity(matchedAct.id)}
                        className="mt-1 text-[11.5px] font-medium flex items-center gap-1 cursor-pointer hover:underline w-fit"
                        style={{ color: "var(--primary)" }}
                      >
                        {tr(lang, "打开完整复盘", "Open Workout Details")}
                        <ArrowRight className="w-3 h-3" />
                      </button>
                    )}
                  </div>
                );
              })}
            </div>
          )}

          {selectedSyncedPlans.length > 0 && (
            <div className="space-y-1.5">
              <div className="text-[11px] font-medium" style={{ color: "var(--text-muted)" }}>
                {tr(lang, "佳明设备同步课表", "Device Synced Plan")}
              </div>
              {selectedSyncedPlans.map((ce) => (
                <div
                  key={ce.id}
                  className="p-3 rounded-xl border space-y-1"
                  style={{ background: "var(--bg-subpanel)", borderColor: "rgba(224,161,80,0.34)" }}
                >
                  <div className="flex items-center justify-between gap-2">
                    <span className="font-semibold text-[13px] truncate">{localizeText(ce.title, lang)}</span>
                    <span className="px-1.5 py-0.5 rounded text-[10px] mono" style={{ background: "rgba(61,214,156,0.14)", color: "var(--secondary)" }}>
                      {tr(lang, "已同步至设备", "Synced")}
                    </span>
                  </div>
                  <div className="mono text-[11px]" style={{ color: "var(--text-sub)" }}>
                    {localizeText(ce.metricText, lang)}
                  </div>
                </div>
              ))}
            </div>
          )}

          {selectedCell.localPlan && (
            <div className="space-y-1.5">
              <div className="text-[11px] font-medium flex items-center justify-between" style={{ color: "var(--text-muted)" }}>
                <span>{tr(lang, "本机安排课表", "Local Schedule")}</span>
                <span className="mono text-[10px] px-1.5 py-0.2 rounded" style={{ background: "var(--surface-hi)", color: "var(--tertiary)" }}>
                  {tr(lang, "仅本机安排", "Local Only")}
                </span>
              </div>
              <div
                className="p-3 rounded-xl border border-dashed space-y-1.5"
                style={{ background: "var(--bg-subpanel)", borderColor: "rgba(255,85,65,0.4)" }}
              >
                <div className="font-semibold text-[13px]">
                  {localizeText(selectedCell.localPlan.title, lang)}
                </div>
                <div className="text-[11px]" style={{ color: "var(--text-sub)" }}>
                  {selectedCell.localPlan.summary}
                </div>
                <button
                  type="button"
                  onClick={removeLocalPlanForSelectedDay}
                  className="text-[11px] flex items-center gap-1 cursor-pointer mt-1 hover:underline"
                  style={{ color: "var(--primary)" }}
                >
                  <Trash2 className="w-3 h-3" />
                  {tr(lang, "移除本机安排", "Remove Local Plan")}
                </button>
              </div>
            </div>
          )}

          {selectedCompleted.length === 0 && selectedSyncedPlans.length === 0 && !selectedCell.localPlan && (
            <div
              className="p-3.5 rounded-xl border border-dashed text-center"
              style={{ borderColor: "var(--outline)", color: "var(--text-muted)" }}
            >
              <Calendar className="w-4 h-4 mx-auto mb-1 opacity-60" />
              <div className="text-[12px]" style={{ color: "var(--text-sub)" }}>
                {tr(lang, "该日暂无记录或安排", "No workout logged or scheduled")}
              </div>
            </div>
          )}

          {/* Quick-Assign Structured Workout Library */}
          <div className="pt-2 border-t space-y-2" style={{ borderColor: "var(--outline-soft)" }}>
            <div className="flex items-center justify-between text-[11px]">
              <span className="font-medium" style={{ color: "var(--text-sub)" }}>
                {tr(lang, "快速排入课表（真实步骤核验）", "Quick Assign Workout")}
              </span>
              <button
                type="button"
                onClick={onJumpToWorkoutsTab}
                className="mono text-[10.5px] cursor-pointer hover:underline"
                style={{ color: "var(--text-muted)" }}
              >
                {tr(lang, `共 ${snapshot.structuredWorkouts.length} 套 >`, `${snapshot.structuredWorkouts.length} total >`)}
              </button>
            </div>

            {snapshot.structuredWorkouts.length === 0 ? (
              <div className="text-[11px] py-2" style={{ color: "var(--text-muted)" }}>
                {tr(lang, "暂无云端结构化课表可排入", "No synced structured workouts available")}
              </div>
            ) : (
              <div className="space-y-1.5">
                {snapshot.structuredWorkouts.slice(0, 5).map((wk) => {
                  const synced = wk.stepsSynced ?? wk.steps.length > 0;
                  return (
                    <button
                      key={wk.id}
                      type="button"
                      onClick={() => assignWorkoutToSelectedDay(wk)}
                      className="w-full p-2.5 rounded-xl border text-left cursor-pointer carbon-press flex items-start justify-between gap-2"
                      style={{ background: "var(--bg-subpanel)", borderColor: "var(--outline-soft)" }}
                    >
                      <div className="min-w-0 flex-1">
                        <div className="flex items-center gap-1.5">
                          <span className="text-[12px] font-semibold truncate" style={{ color: "var(--text-main)" }}>
                            {localizeText(wk.title, lang)}
                          </span>
                          <span
                            className="px-1.5 py-0.2 rounded text-[9.5px] mono shrink-0"
                            style={{
                              background: synced ? "rgba(61,214,156,0.12)" : "var(--surface-hi)",
                              color: synced ? "var(--secondary)" : "var(--text-muted)",
                            }}
                          >
                            {synced
                              ? tr(lang, `${wk.steps.length}步`, `${wk.steps.length} steps`)
                              : tr(lang, "步骤未同步", "No steps")}
                          </span>
                        </div>
                        <div className="text-[10.5px] mt-0.5 truncate" style={{ color: "var(--text-muted)" }}>
                          {localizeText(wk.summary, lang)}
                        </div>
                      </div>
                      <Plus className="w-3.5 h-3.5 shrink-0 mt-0.5" style={{ color: "var(--secondary)" }} />
                    </button>
                  );
                })}
              </div>
            )}
          </div>
        </div>

        <div className="text-[10px] mono pt-2 border-t shrink-0" style={{ borderColor: "var(--outline-soft)", color: "var(--text-muted)" }}>
          {tr(lang, "本机快速排程仅保存在本机日历，不会反向覆写佳明手表日程", "Quick schedules are stored locally without overwriting watch plans")}
        </div>
      </div>
    </div>
  );
}
