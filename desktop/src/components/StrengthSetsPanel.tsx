import React, { useEffect, useMemo, useState } from "react";
import { ChevronDown, ChevronRight, RotateCcw } from "lucide-react";
import {
  ActivityItem,
  ResolvedLanguage,
  StrengthSetItem,
} from "../types";
import { localizeText, muscleGroupLabel, tr } from "../i18n";
import { ExpandChartButton, InteractiveTelemetryChart } from "./TelemetryCharts";

interface ExerciseGroup {
  key: string;
  exerciseName: string;
  rawCategory: string;
  sets: StrengthSetItem[];
  maxWeightKg: number;
  totalVolumeKg: number;
  totalReps: number;
  matchedMuscles: string[];
}

interface UndoEntry {
  activityId: string;
  setId: number;
  setNumberText: string;
  prevWeightKg: number;
  prevRepsCount: number;
}

function inferMuscleGroupsForExercise(rawCategory: string, name: string): string[] {
  const cat = (rawCategory || "").trim().toUpperCase();
  if (!cat || cat === "UNKNOWN" || cat === "REST" || cat === "NONE" || cat === "STRENGTH") {
    return [];
  }
  const exact: Record<string, string[]> = {
    BENCH_PRESS: ["chest", "shoulders", "triceps"],
    PUSH_UP: ["chest", "core", "shoulders", "triceps"],
    FLYE: ["chest", "shoulders"],
    ROW: ["back", "biceps", "lowerBack", "shoulders"],
    PULL_UP: ["back", "biceps", "forearms", "shoulders"],
    SHRUG: ["back", "shoulders"],
    SHOULDER_PRESS: ["shoulders", "chest", "triceps", "back"],
    LATERAL_RAISE: ["shoulders", "back"],
    SHOULDER_STABILITY: ["shoulders"],
    BATTLE_ROPE: ["shoulders"],
    SQUAT: ["quads", "glutes", "hamstrings"],
    LUNGE: ["quads", "glutes", "hamstrings"],
    DEADLIFT: ["hamstrings", "lowerBack", "back", "forearms", "quads", "glutes"],
    HYPEREXTENSION: ["lowerBack", "glutes", "hamstrings"],
    HIP_RAISE: ["glutes", "hamstrings"],
    HIP_STABILITY: ["glutes", "quads"],
    HIP_SWING: ["quads", "shoulders", "glutes", "hamstrings", "calves"],
    LEG_CURL: ["hamstrings"],
    CALF_RAISE: ["calves"],
    CURL: ["biceps", "forearms"],
    TRICEPS_EXTENSION: ["triceps"],
    CARRY: ["forearms"],
    CRUNCH: ["core"],
    CHOP: ["core"],
    CORE: ["core", "glutes"],
    PLANK: ["core", "shoulders"],
    SIT_UP: ["core", "glutes"],
    LEG_RAISE: ["core", "glutes", "quads"],
  };
  if (exact[cat]) return exact[cat];

  const s = `${cat} ${name}`.toUpperCase();
  if (s.includes("BENCH") || s.includes("卧推")) return ["chest", "shoulders", "triceps"];
  if (s.includes("PUSH_UP") || s.includes("俯卧撑")) return ["chest", "core", "shoulders", "triceps"];
  if (s.includes("FLY") || s.includes("夹胸")) return ["chest", "shoulders"];
  if (s.includes("ROW") || s.includes("划船")) return ["back", "biceps", "lowerBack", "shoulders"];
  if (s.includes("PULL") || s.includes("LAT") || s.includes("下拉") || s.includes("引体")) return ["back", "biceps", "forearms", "shoulders"];
  if (s.includes("SHOULDER") || s.includes("OVERHEAD") || s.includes("LATERAL") || s.includes("肩") || s.includes("推举") || s.includes("平举")) return ["shoulders", "back", "triceps"];
  if (s.includes("DEADLIFT") || s.includes("硬拉")) return ["hamstrings", "lowerBack", "back", "forearms", "quads", "glutes"];
  if (s.includes("HYPEREXTENSION") || s.includes("山羊挺身")) return ["lowerBack", "glutes", "hamstrings"];
  if (s.includes("LEG_CURL") || s.includes("腿弯举")) return ["hamstrings"];
  if (s.includes("SQUAT") || s.includes("LEG_PRESS") || s.includes("LUNGE") || s.includes("深蹲") || s.includes("腿举") || s.includes("弓步")) return ["quads", "glutes", "hamstrings"];
  if (s.includes("HIP_RAISE") || s.includes("HIP_THRUST") || s.includes("臀")) return ["glutes", "hamstrings"];
  if (s.includes("TRICEP") || s.includes("DIP") || s.includes("三头") || s.includes("臂屈伸")) return ["triceps"];
  if (s.includes("CURL") || s.includes("BICEP") || s.includes("弯举")) return ["biceps", "forearms"];
  if (s.includes("FOREARM") || s.includes("CARRY") || s.includes("前臂")) return ["forearms"];
  if (s.includes("CRUNCH") || s.includes("PLANK") || s.includes("SIT_UP") || s.includes("CORE") || s.includes("ABS") || s.includes("卷腹") || s.includes("平板")) return ["core"];
  if (s.includes("CALF") || s.includes("提踵")) return ["calves"];
  return [];
}

export function StrengthSetsPanel({
  activity,
  lang,
  focusedMuscleGroup,
  onClearMuscleFilter,
  onSaveSet,
  onExpandHr,
  buildElapsedLabels,
  buildElapsedTicks,
}: {
  activity: ActivityItem;
  lang: ResolvedLanguage;
  focusedMuscleGroup: string | null;
  onClearMuscleFilter: () => void;
  onSaveSet: (activityId: string, setId: number, weightKg: number, repsCount: number) => Promise<void>;
  onExpandHr: () => void;
  buildElapsedLabels: (sampleCount: number, durationSeconds: number) => string[];
  buildElapsedTicks: (durationSeconds: number, tickCount?: number) => string[];
}) {
  const [expandedKeys, setExpandedKeys] = useState<Record<string, boolean>>({});
  const [editingSet, setEditingSet] = useState<StrengthSetItem | null>(null);
  const [undoStack, setUndoStack] = useState<UndoEntry[]>([]);
  const [busyUndo, setBusyUndo] = useState(false);

  // Group consecutive sets of the same recognized exercise
  const groups = useMemo<ExerciseGroup[]>(() => {
    const out: ExerciseGroup[] = [];
    for (const s of activity.strengthSets) {
      const label = localizeText(s.exerciseName, lang);
      const last = out[out.length - 1];
      if (last && last.exerciseName === label && last.rawCategory === s.rawCategory) {
        last.sets.push(s);
        last.maxWeightKg = Math.max(last.maxWeightKg, s.weightKg);
        last.totalVolumeKg += s.weightKg * s.repsCount;
        last.totalReps += s.repsCount;
      } else {
        out.push({
          key: `${activity.id}-grp-${out.length}-${s.id}`,
          exerciseName: label,
          rawCategory: s.rawCategory,
          sets: [s],
          maxWeightKg: s.weightKg,
          totalVolumeKg: s.weightKg * s.repsCount,
          totalReps: s.repsCount,
          matchedMuscles: inferMuscleGroupsForExercise(s.rawCategory, s.exerciseName),
        });
      }
    }
    return out;
  }, [activity.id, activity.strengthSets, lang]);

  const visibleGroups = useMemo(() => {
    if (!focusedMuscleGroup) return groups;
    const filtered = groups.filter((g) => g.matchedMuscles.includes(focusedMuscleGroup));
    return filtered.length > 0 ? filtered : groups;
  }, [groups, focusedMuscleGroup]);

  // Reset expansion state when switching activity (auto-expand first group cleanly)
  useEffect(() => {
    setEditingSet(null);
    if (groups.length > 0) {
      setExpandedKeys({ [groups[0].key]: true });
    } else {
      setExpandedKeys({});
    }
  }, [activity.id, groups.length]);

  const handleUndo = async () => {
    const last = undoStack[undoStack.length - 1];
    if (!last || busyUndo) return;
    setBusyUndo(true);
    try {
      await onSaveSet(last.activityId, last.setId, last.prevWeightKg, last.prevRepsCount);
      setUndoStack((prev) => prev.slice(0, -1));
    } finally {
      setBusyUndo(false);
    }
  };

  // Cmd+Z / Ctrl+Z quick undo for edited sets
  useEffect(() => {
    if (undoStack.length === 0) return;
    const onKey = (e: KeyboardEvent) => {
      if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === "z" && !e.shiftKey) {
        if (e.target instanceof HTMLInputElement || e.target instanceof HTMLTextAreaElement) return;
        e.preventDefault();
        void handleUndo();
      }
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [undoStack, busyUndo]);

  const lastUndo = undoStack[undoStack.length - 1] || null;

  return (
    <div className="h-full min-h-0 carbon-card p-4 flex flex-col justify-between gap-3 overflow-hidden">
      {/* Header + Filter / Undo Pill */}
      <div className="flex items-center justify-between gap-2 shrink-0 flex-wrap">
        <div className="flex items-center gap-2 min-w-0">
          <span className="font-semibold text-[13.5px]">
            {tr(lang, "动作分组明细", "Grouped Exercise Sets")}
          </span>
          <span className="mono text-[11px]" style={{ color: "var(--text-muted)" }}>
            {groups.length} {tr(lang, "动作", "ex")} · {activity.strengthSets.length} {tr(lang, "组", "sets")}
          </span>
          {focusedMuscleGroup && (
            <button
              type="button"
              onClick={onClearMuscleFilter}
              className="px-2 py-0.5 rounded-full text-[10.5px] border cursor-pointer carbon-press"
              style={{
                background: "rgba(255,85,65,0.12)",
                borderColor: "rgba(255,85,65,0.34)",
                color: "var(--primary)",
              }}
            >
              {muscleGroupLabel(focusedMuscleGroup, lang)} ✕
            </button>
          )}
        </div>

        {lastUndo && (
          <button
            type="button"
            onClick={handleUndo}
            disabled={busyUndo}
            className="px-2.5 py-0.5 rounded-full text-[10.5px] mono border flex items-center gap-1.5 cursor-pointer carbon-press"
            style={{
              background: "rgba(255, 85, 65, 0.12)",
              borderColor: "rgba(255, 85, 65, 0.36)",
              color: "var(--primary)",
            }}
          >
            <RotateCcw className="w-3 h-3" />
            <span>
              {tr(lang, `撤销 ${lastUndo.setNumberText} (⌘Z)`, `Undo ${lastUndo.setNumberText} (⌘Z)`)}
            </span>
          </button>
        )}
      </div>

      {/* Collapsible Consecutive-Action Groups */}
      <div className="flex-1 min-h-0 overflow-y-auto space-y-2 pr-1">
        {visibleGroups.length === 0 ? (
          <div
            className="h-full min-h-[110px] rounded-xl border border-dashed flex flex-col items-center justify-center text-center px-4"
            style={{ borderColor: "var(--outline)", color: "var(--text-muted)" }}
          >
            <div className="text-[12.5px] font-medium" style={{ color: "var(--text-sub)" }}>
              {tr(lang, "本次训练未同步逐组动作明细", "No per-set exercise log synced for this session")}
            </div>
            <div className="text-[11px] mono mt-1">
              {tr(lang, `已汇总 ${activity.totalSets} 组 · ${activity.totalReps} 次 · ${Math.round(activity.totalVolumeKg).toLocaleString()} kg`, `${activity.totalSets} sets · ${activity.totalReps} reps · ${Math.round(activity.totalVolumeKg).toLocaleString()} kg`)}
            </div>
          </div>
        ) : (
          visibleGroups.map((grp) => {
            const isExpanded = Boolean(expandedKeys[grp.key]);
            return (
              <div
                key={grp.key}
                className="rounded-xl border overflow-hidden"
                style={{
                  background: "var(--bg-subpanel)",
                  borderColor: isExpanded ? "var(--outline-hover)" : "var(--outline-soft)",
                }}
              >
                <button
                  type="button"
                  onClick={() =>
                    setExpandedKeys((prev) => ({ ...prev, [grp.key]: !prev[grp.key] }))
                  }
                  className="w-full px-3 py-2.5 flex items-center justify-between gap-2 text-left cursor-pointer sidebar-ghost-row"
                >
                  <div className="flex items-center gap-2 min-w-0">
                    {isExpanded ? (
                      <ChevronDown className="w-3.5 h-3.5 shrink-0" style={{ color: "var(--text-sub)" }} />
                    ) : (
                      <ChevronRight className="w-3.5 h-3.5 shrink-0" style={{ color: "var(--text-muted)" }} />
                    )}
                    <span className="text-[13px] font-semibold truncate" style={{ color: "var(--text-main)" }}>
                      {grp.exerciseName}
                    </span>
                  </div>
                  <div className="mono text-[11px] flex items-center gap-2 shrink-0" style={{ color: "var(--text-sub)" }}>
                    <span>{grp.sets.length} {tr(lang, "组", "sets")}</span>
                    {grp.maxWeightKg > 0 && (
                      <span>
                        {tr(lang, "最高", "Max")}{" "}
                        <strong style={{ color: "var(--text-main)" }}>
                          {grp.maxWeightKg.toFixed(grp.maxWeightKg % 1 === 0 ? 0 : 1)} kg
                        </strong>
                      </span>
                    )}
                    {grp.totalVolumeKg > 0 && (
                      <span style={{ color: "var(--secondary)" }}>
                        {Math.round(grp.totalVolumeKg).toLocaleString()} kg
                      </span>
                    )}
                  </div>
                </button>

                {isExpanded && (
                  <div
                    className="px-3 pb-2.5 pt-1.5 border-t grid grid-cols-2 gap-1.5"
                    style={{ borderColor: "var(--outline-soft)" }}
                  >
                    {grp.sets.map((s) => {
                      const isEditing = editingSet?.id === s.id;
                      return (
                        <div
                          key={s.id}
                          onClick={() => !isEditing && setEditingSet({ ...s })}
                          className={`px-2.5 py-2 rounded-lg border cursor-pointer carbon-press ${
                            isEditing ? "col-span-2" : ""
                          }`}
                          style={{
                            background: isEditing ? "var(--surface-hi)" : "var(--surface)",
                            borderColor: isEditing ? "var(--primary)" : "var(--outline-soft)",
                          }}
                        >
                          {isEditing && editingSet ? (
                            <div
                              className="flex items-center justify-between gap-2 flex-wrap"
                              onClick={(e) => e.stopPropagation()}
                            >
                              <span className="mono text-[11px] font-semibold" style={{ color: "var(--primary)" }}>
                                {s.setNumberText}
                              </span>
                              <div className="flex items-center gap-1.5">
                                <input
                                  type="number"
                                  step="0.5"
                                  value={editingSet.weightKg}
                                  onChange={(e) =>
                                    setEditingSet({
                                      ...editingSet,
                                      weightKg: parseFloat(e.target.value) || 0,
                                    })
                                  }
                                  className="w-18 px-2 py-1 rounded text-xs mono border"
                                  style={{ background: "var(--bg-subpanel)", borderColor: "var(--outline)" }}
                                />
                                <span className="text-[11px] mono">kg ×</span>
                                <input
                                  type="number"
                                  value={editingSet.repsCount}
                                  onChange={(e) =>
                                    setEditingSet({
                                      ...editingSet,
                                      repsCount: parseInt(e.target.value, 10) || 1,
                                    })
                                  }
                                  className="w-14 px-2 py-1 rounded text-xs mono border"
                                  style={{ background: "var(--bg-subpanel)", borderColor: "var(--outline)" }}
                                />
                                <button
                                  type="button"
                                  onClick={async () => {
                                    const prevW = s.weightKg;
                                    const prevR = s.repsCount;
                                    await onSaveSet(
                                      activity.id,
                                      s.id,
                                      editingSet.weightKg,
                                      editingSet.repsCount
                                    );
                                    setUndoStack((prev) => [
                                      ...prev.slice(-9),
                                      {
                                        activityId: activity.id,
                                        setId: s.id,
                                        setNumberText: s.setNumberText,
                                        prevWeightKg: prevW,
                                        prevRepsCount: prevR,
                                      },
                                    ]);
                                    setEditingSet(null);
                                  }}
                                  className="px-2.5 py-1 rounded text-xs font-semibold cursor-pointer carbon-press"
                                  style={{ background: "var(--primary)", color: "var(--on-primary)" }}
                                >
                                  ✓
                                </button>
                                <button
                                  type="button"
                                  onClick={() => setEditingSet(null)}
                                  className="px-2 py-1 rounded text-xs cursor-pointer"
                                  style={{ color: "var(--text-muted)" }}
                                >
                                  ✕
                                </button>
                              </div>
                            </div>
                          ) : (
                            <div className="flex items-center justify-between gap-2">
                              <div className="min-w-0">
                                <span className="mono text-[10.5px] font-semibold" style={{ color: "var(--text-muted)" }}>
                                  {s.setNumberText}
                                </span>
                                <span className="mono text-[10px] ml-1.5" style={{ color: "var(--text-muted)" }}>
                                  {s.workSeconds}s
                                </span>
                              </div>
                              <div className="mono text-[12px] font-semibold shrink-0" style={{ color: "var(--text-main)" }}>
                                {s.weightKg > 0
                                  ? `${s.weightKg.toFixed(s.weightKg % 1 === 0 ? 0 : 1)} kg × ${s.repsCount}`
                                  : `${s.repsCount} ${tr(lang, "次", "reps")}`}
                                <span className="ml-1 opacity-45 text-[10px]">✎</span>
                              </div>
                            </div>
                          )}
                        </div>
                      );
                    })}
                  </div>
                )}
              </div>
            );
          })
        )}
      </div>

      {/* Bottom: Compact HR Curve + Honest Zero-Value HR Zone Bars */}
      <div className="pt-2.5 border-t shrink-0 grid grid-cols-12 gap-3 items-center" style={{ borderColor: "var(--outline-soft)" }}>
        <div className="col-span-7 min-w-0">
          <div className="flex items-center justify-between text-[11px] mb-1">
            <span className="font-medium" style={{ color: "var(--text-sub)" }}>
              {tr(lang, `心率曲线 · 均 ${activity.avgHr} / 峰 ${activity.maxHr} bpm`, `HR · Avg ${activity.avgHr} / Peak ${activity.maxHr}`)}
            </span>
            {activity.hrSeries.length >= 2 && (
              <ExpandChartButton
                title={tr(lang, "放大心率曲线", "Expand HR curve")}
                onClick={onExpandHr}
              />
            )}
          </div>
          {activity.hrSeries.length >= 2 && (
            <div className="h-[92px]">
              <InteractiveTelemetryChart
                series={activity.hrSeries}
                labels={buildElapsedLabels(activity.hrSeries.length, activity.durationSeconds)}
                xAxisTickOverride={buildElapsedTicks(activity.durationSeconds, 3)}
                color="#FF6E5A"
                unit="bpm"
                averageValue={activity.avgHr > 0 ? activity.avgHr : undefined}
                meanPrefix={tr(lang, "均值", "Avg")}
                height={92}
                fillContainer={true}
                yTickCount={3}
                xTickCount={3}
                maxPlottedDots={6}
              />
            </div>
          )}
        </div>

        <div className="col-span-5 space-y-1.5 pl-2 border-l" style={{ borderColor: "var(--outline-soft)" }}>
          <div className="text-[11px] font-medium" style={{ color: "var(--text-sub)" }}>
            {tr(lang, "心率区间", "HR Zones")}
          </div>
          {activity.hrZones.map((z) => {
            const pct = Math.round(z.fraction * 100);
            const mins = Math.floor(z.seconds / 60);
            const secs = z.seconds % 60;
            const zCol =
              z.accent === "hr"
                ? "var(--hr)"
                : z.accent === "tertiary"
                ? "var(--tertiary)"
                : z.accent === "secondary"
                ? "var(--secondary)"
                : "#3D4557";
            return (
              <div key={z.zoneLabel} className="space-y-0.5">
                <div className="flex items-center justify-between text-[10px] mono">
                  <span style={{ color: z.seconds > 0 ? "var(--text-main)" : "var(--text-muted)" }}>
                    {z.zoneLabel}
                  </span>
                  <span style={{ color: "var(--text-muted)" }}>
                    {mins}:{String(secs).padStart(2, "0")} · {pct}%
                  </span>
                </div>
                <div className="h-1.5 rounded-full overflow-hidden" style={{ background: "var(--surface-highest)" }}>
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
      </div>
    </div>
  );
}
