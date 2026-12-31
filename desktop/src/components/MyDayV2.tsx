import React, { useMemo } from "react";
import {
  Activity,
  ArrowRight,
  Bluetooth,
  Calendar,
  Check,
  Edit3,
  Flame,
  Footprints,
  Heart,
  Layers,
  Moon,
  Scale,
  Sparkles,
  Zap,
} from "lucide-react";
import {
  ActivityItem,
  BleHrStatus,
  HomeMetricKind,
  ResolvedLanguage,
  TelemetrySnapshot,
} from "../types";
import { localizeText, metricTitle, tr } from "../i18n";
import {
  CenteredStepsRing,
  ExpandChartButton,
  MiniSplineSparkline,
  ReadinessRadialGauge,
  SleepHypnogramChart,
} from "./TelemetryCharts";

export function MyDayV2({
  snapshot,
  lang,
  padClass,
  cardPad,
  enterCls,
  staggerStyle,
  showStepGoalEditor,
  stepGoalInput,
  setStepGoalInput,
  setShowStepGoalEditor,
  onSaveStepGoal,
  showWeightEditor,
  weightInput,
  setWeightInput,
  goalWeightInput,
  setGoalWeightInput,
  setShowWeightEditor,
  onSaveWeight,
  onAddWater,
  onOpenMetricCockpit,
  onSelectActivity,
  onOpenCalendarHub,
  bleHr,
  onToggleBleHr,
}: {
  snapshot: TelemetrySnapshot;
  lang: ResolvedLanguage;
  padClass: string;
  cardPad: string;
  enterCls: string;
  staggerStyle: (i: number) => React.CSSProperties;
  showStepGoalEditor: boolean;
  stepGoalInput: string;
  setStepGoalInput: (v: string) => void;
  setShowStepGoalEditor: React.Dispatch<React.SetStateAction<boolean>>;
  onSaveStepGoal: () => Promise<void>;
  showWeightEditor: boolean;
  weightInput: string;
  setWeightInput: (v: string) => void;
  goalWeightInput: string;
  setGoalWeightInput: (v: string) => void;
  setShowWeightEditor: React.Dispatch<React.SetStateAction<boolean>>;
  onSaveWeight: () => Promise<void>;
  onAddWater: () => Promise<void>;
  onOpenMetricCockpit: (kind: HomeMetricKind, accentColor: string, unit: string) => void;
  onSelectActivity: (activityId: string) => void;
  onOpenCalendarHub: () => void;
  bleHr?: BleHrStatus | null;
  onToggleBleHr?: () => void;
}) {
  const now = new Date();
  const todayIso = `${now.getFullYear()}-${String(now.getMonth() + 1).padStart(
    2,
    "0"
  )}-${String(now.getDate()).padStart(2, "0")}`;

  const todayActivity: ActivityItem | null = useMemo(() => {
    const exact = snapshot.activities.find((a) => a.isoDate === todayIso);
    return exact || null;
  }, [snapshot.activities, todayIso]);

  const featuredPlan = useMemo(() => {
    const rec = snapshot.structuredWorkouts.find((w) => w.recommendedForReadiness);
    return rec || snapshot.structuredWorkouts[0] || null;
  }, [snapshot.structuredWorkouts]);

  const latestActivity: ActivityItem | null = snapshot.activities[0] || null;

  const hasReadinessScore = snapshot.readiness.hasScore ?? true;
  const readinessSourceBadge =
    snapshot.readiness.sourceLabel ||
    (!snapshot.readiness.isSynthesizedForFr255
      ? tr(lang, "设备同步", "Device Synced")
      : tr(
          lang,
          `本地估算 · 覆盖近 ${Math.max(1, snapshot.readiness.sleepHistoryNights ?? 1)} 晚`,
          `Local Est · ${Math.max(1, snapshot.readiness.sleepHistoryNights ?? 1)}n`
        ));

  const acwrSourceLabel =
    snapshot.trainingStatus.isSyncedFromDevice === false
      ? tr(lang, "活动估算", "Est.")
      : tr(lang, "设备同步", "Device");

  const activeCalPct = Math.round(
    (snapshot.calories.activeKcal / Math.max(1, snapshot.calories.totalKcal)) * 100
  );

  // Intraday stress histogram (28 crisp bars)
  const stressBars = useMemo(() => {
    const src = snapshot.stress.stressSeries;
    if (src.length === 0) return Array.from({ length: 24 }, () => 0);
    if (src.length <= 28) return src;
    return Array.from({ length: 28 }, (_, i) =>
      src[Math.round((i / 27) * (src.length - 1))]
    );
  }, [snapshot.stress.stressSeries]);

  const stressStateWord =
    snapshot.stress.averageScore <= 25
      ? tr(lang, "放松状态", "Calm")
      : snapshot.stress.averageScore <= 50
      ? tr(lang, "平衡状态", "Balanced")
      : tr(lang, "压力偏高", "Elevated");

  const stepsHitCount = snapshot.steps.recentWeekDays.filter((d) => d.steps >= d.goal).length;
  const stepsTotalDays = Math.max(1, snapshot.steps.recentWeekDays.length);

  return (
    <main key="ws-today" className="flex-1 h-full min-h-0 overflow-y-auto">
      <div
        className={`h-full min-h-[650px] grid grid-rows-[auto_1.06fr_0.96fr_auto] ${padClass}`}
      >
        {/* ==================== ROW 1: 3-COL GRID (Readiness 2/3 + Today's Workout 1/3) ==================== */}
        <section className="grid grid-cols-3 gap-3.5 shrink-0">
          {/* Col 1–2: Training Readiness Hero + Only 2 Non-Duplicative Core Drivers (HRV + ACWR) */}
          <div
            style={staggerStyle(0)}
            className={`col-span-2 carbon-card ${cardPad} flex items-center justify-between gap-5 ${enterCls}`}
          >
            {/* Left: Ring + Provenance + Concise Advice */}
            <div className="flex items-center gap-4 min-w-0 flex-1">
              <ReadinessRadialGauge
                score={snapshot.readiness.score}
                hasScore={hasReadinessScore}
                size={84}
              />
              <div className="min-w-0 flex-1">
                <div className="flex items-center gap-2 flex-wrap">
                  <Sparkles className="w-3.5 h-3.5 shrink-0" style={{ color: "var(--secondary)" }} />
                  <span className="font-semibold text-[14px]">
                    {tr(lang, "训练准备度", "Training Readiness")}
                  </span>
                  <span
                    className="px-2 py-0.5 rounded-full text-[10.5px] font-semibold"
                    style={{
                      background: hasReadinessScore
                        ? "rgba(61,214,156,0.13)"
                        : "rgba(152,157,170,0.14)",
                      color: hasReadinessScore ? "var(--secondary)" : "var(--text-sub)",
                    }}
                  >
                    {localizeText(snapshot.readiness.tierLabel, lang)}
                  </span>
                  <span
                    className="px-2 py-0.5 rounded-full text-[10px] mono border"
                    style={{
                      background: "var(--bg-subpanel)",
                      borderColor: "var(--outline)",
                      color: "var(--text-muted)",
                    }}
                  >
                    {localizeText(readinessSourceBadge, lang)}
                  </span>
                </div>
                <p
                  className="text-[12.5px] leading-relaxed mt-1.5 line-clamp-2"
                  style={{ color: "var(--text-sub)" }}
                >
                  {localizeText(snapshot.readiness.headlineAdvice, lang)}
                </p>
              </div>
            </div>

            {/* Right Hairline-Divided 2 Non-Duplicative Drivers: Nightly HRV & ACWR Load */}
            <div
              className="w-[248px] shrink-0 pl-4 border-l flex flex-col justify-between gap-2.5"
              style={{ borderColor: "var(--outline)" }}
            >
              <div className="flex items-center justify-between gap-2">
                <div className="min-w-0">
                  <div className="text-[11px]" style={{ color: "var(--text-muted)" }}>
                    {tr(lang, "夜间 HRV", "Nightly HRV")} ·{" "}
                    <span style={{ color: "var(--secondary)" }}>
                      {localizeText(snapshot.hrv.statusLabel, lang)}
                    </span>
                  </div>
                  <div className="text-[10.5px] mono truncate mt-0.5" style={{ color: "var(--text-muted)" }}>
                    {localizeText(snapshot.hrv.baselineText, lang)}
                  </div>
                </div>
                <div className="mono text-[16px] font-bold shrink-0" style={{ color: "var(--text-main)" }}>
                  {snapshot.hrv.lastNightAvgMs > 0 ? `${snapshot.hrv.lastNightAvgMs}` : "--"}{" "}
                  <span className="text-[11px] font-normal" style={{ color: "var(--text-sub)" }}>
                    ms
                  </span>
                </div>
              </div>

              <div
                onClick={() => onOpenMetricCockpit("trainingLoad", "#3DD69C", tr(lang, "负荷", "load"))}
                className="pt-2 border-t cursor-pointer group"
                style={{ borderColor: "var(--outline-soft)" }}
                title={tr(lang, "点击查看训练负荷多周期趋势", "Open training load trend")}
              >
                <div className="flex items-center justify-between gap-2">
                  <div className="flex items-center gap-1.5 text-[11px]" style={{ color: "var(--text-muted)" }}>
                    <span>{tr(lang, "急慢性负荷", "ACWR Load")}</span>
                    <span className="mono text-[9.5px] px-1.5 py-0.2 rounded" style={{ background: "var(--surface-hi)", color: "var(--text-sub)" }}>
                      {acwrSourceLabel}
                    </span>
                  </div>
                  <div className="mono text-[13.5px] font-bold" style={{ color: "var(--text-main)" }}>
                    {snapshot.trainingStatus.acwr > 0 ? snapshot.trainingStatus.acwr.toFixed(2) : "--"}{" "}
                    <span className="text-[10.5px] font-normal" style={{ color: "var(--text-sub)" }}>
                      · {snapshot.trainingStatus.sevenDayLoad}/{snapshot.trainingStatus.chronicLoad}
                    </span>
                  </div>
                </div>
                <div
                  className="h-1.5 rounded-full overflow-hidden flex mt-1.5 bar-grow-x"
                  style={{ background: "var(--surface-highest)" }}
                >
                  <div style={{ width: `${snapshot.trainingStatus.lowAerobicPct}%`, background: "#21766B" }} />
                  <div style={{ width: `${snapshot.trainingStatus.highAerobicPct}%`, background: "var(--secondary)" }} />
                  <div style={{ width: `${snapshot.trainingStatus.anaerobicPct}%`, background: "var(--tertiary)" }} />
                </div>
              </div>
            </div>
          </div>

          {/* Col 3: Today's Workout Completed OR Today's Recommended Plan */}
          <div
            style={staggerStyle(1)}
            className={`col-span-1 carbon-card carbon-card-interactive ${cardPad} flex flex-col justify-between gap-2 ${enterCls}`}
            onClick={() => {
              if (todayActivity) onSelectActivity(todayActivity.id);
              else onOpenCalendarHub();
            }}
          >
            {todayActivity ? (
              <>
                <div className="flex items-center justify-between gap-2">
                  <span className="text-[11.5px] font-semibold flex items-center gap-1.5" style={{ color: "var(--secondary)" }}>
                    <Activity className="w-3.5 h-3.5" />
                    {tr(lang, "今日训练 · 已完成", "Today · Completed")}
                  </span>
                  <button
                    type="button"
                    onClick={(e) => {
                      e.stopPropagation();
                      onOpenCalendarHub();
                    }}
                    className="text-[11px] mono cursor-pointer hover:underline"
                    style={{ color: "var(--text-muted)" }}
                  >
                    {tr(lang, "训练日历 >", "Calendar >")}
                  </button>
                </div>

                <div className="flex items-baseline justify-between gap-2">
                  <div className="min-w-0">
                    <div className="text-[15px] font-semibold truncate" style={{ color: "var(--text-main)" }}>
                      {localizeText(todayActivity.title, lang)}
                    </div>
                    <div className="text-[11px] mono mt-0.5 truncate" style={{ color: "var(--text-sub)" }}>
                      {todayActivity.category === "strength" && todayActivity.totalVolumeKg > 0
                        ? `${todayActivity.totalSets} ${tr(lang, "组", "sets")} · ${(todayActivity.totalVolumeKg / 1000).toFixed(1)} t`
                        : todayActivity.distanceKm >= 0.1
                        ? `${todayActivity.distanceKm.toFixed(2)} km · ${tr(lang, "均心", "Avg")} ${todayActivity.avgHr} bpm`
                        : `${tr(lang, "均心", "Avg")} ${todayActivity.avgHr} bpm · ${todayActivity.caloriesKcal} kcal`}
                    </div>
                  </div>
                  <div className="mono text-[20px] font-bold shrink-0" style={{ color: "var(--text-main)" }}>
                    {todayActivity.durationText}
                  </div>
                </div>

                <div
                  className="pt-2 border-t flex items-center justify-between text-[11px]"
                  style={{ borderColor: "var(--outline-soft)" }}
                >
                  <span style={{ color: "var(--text-muted)" }}>
                    {tr(lang, "消耗", "Burn")} <strong className="mono" style={{ color: "var(--text-sub)" }}>{todayActivity.caloriesKcal} kcal</strong>
                    {" · "}TE {todayActivity.aerobicTe.toFixed(1)}
                  </span>
                  <span className="font-medium flex items-center gap-1" style={{ color: "var(--primary)" }}>
                    {tr(lang, "查看本次复盘", "Inspect")}
                    <ArrowRight className="w-3 h-3" />
                  </span>
                </div>
              </>
            ) : featuredPlan ? (
              <>
                <div className="flex items-center justify-between gap-2">
                  <span className="text-[11.5px] font-semibold flex items-center gap-1.5" style={{ color: "var(--secondary)" }}>
                    <Calendar className="w-3.5 h-3.5" />
                    {tr(lang, "今日建议 · 课表安排", "Today · Suggested Plan")}
                  </span>
                  <span className="text-[10.5px] mono" style={{ color: "var(--text-muted)" }}>
                    {localizeText(featuredPlan.sport, lang)}
                  </span>
                </div>

                <div className="flex items-baseline justify-between gap-2">
                  <div className="min-w-0">
                    <div className="text-[15px] font-semibold truncate" style={{ color: "var(--text-main)" }}>
                      {localizeText(featuredPlan.title, lang)}
                    </div>
                    <div className="text-[11px] mt-0.5 truncate" style={{ color: "var(--text-sub)" }}>
                      {localizeText(featuredPlan.summary, lang)}
                    </div>
                  </div>
                  <div className="mono text-[16px] font-bold shrink-0" style={{ color: "var(--text-main)" }}>
                    {localizeText(featuredPlan.durationText, lang)}
                  </div>
                </div>

                <div
                  className="pt-2 border-t flex items-center justify-between text-[11px]"
                  style={{ borderColor: "var(--outline-soft)" }}
                >
                  <span style={{ color: "var(--text-muted)" }}>
                    {latestActivity
                      ? `${tr(lang, "上次", "Last")}: ${latestActivity.isoDate.slice(5)} ${localizeText(latestActivity.title, lang)}`
                      : tr(lang, "点击进入训练日历安排", "Open training calendar")}
                  </span>
                  <span className="font-medium flex items-center gap-1" style={{ color: "var(--secondary)" }}>
                    {tr(lang, "训练日历", "Calendar")}
                    <ArrowRight className="w-3 h-3" />
                  </span>
                </div>
              </>
            ) : (
              <div className="flex-1 flex flex-col justify-between">
                <div className="text-[12px] font-semibold" style={{ color: "var(--text-sub)" }}>
                  {tr(lang, "今日训练", "Today's Training")}
                </div>
                <div className="text-[13px]" style={{ color: "var(--text-muted)" }}>
                  {tr(lang, "今日暂无已完成记录，可前往训练日历安排课表。", "No workout recorded today yet.")}
                </div>
                <span className="text-[11px] font-medium flex items-center gap-1" style={{ color: "var(--secondary)" }}>
                  {tr(lang, "打开训练日历", "Open Calendar")}
                  <ArrowRight className="w-3 h-3" />
                </span>
              </div>
            )}
          </div>
        </section>

        {/* ==================== ROW 2: 3 EQUAL INTRADAY CURVE / TIMELINE CARDS ==================== */}
        <section className="grid grid-cols-3 gap-3.5 min-h-0">
          {/* Col 1: Heart Rate 4h Curve (upgrades smoothly to 1Hz BLE Live Stream when watch broadcasts 0x180D) */}
          {(() => {
            const isBleLive = Boolean(bleHr?.isStreaming && bleHr.liveBpm != null);
            const isBleScanning = Boolean(bleHr?.isListening && !isBleLive);
            const liveSeries = bleHr?.recentSeries ?? [];
            const useLiveSeries = isBleLive && liveSeries.length >= 2;
            const displaySeries = useLiveSeries
              ? liveSeries
              : snapshot.heartRate.lastFourHoursSeries.length >= 2
              ? snapshot.heartRate.lastFourHoursSeries
              : snapshot.heartRate.series;

            return (
              <div
                style={staggerStyle(2)}
                onClick={() => onOpenMetricCockpit("heartRate", "#FF6E5A", "bpm")}
                className={`carbon-card carbon-card-interactive ${cardPad} flex flex-col justify-between gap-2 min-h-0 ${enterCls}`}
              >
                <div className="flex items-center justify-between shrink-0 gap-2">
                  <span className="font-semibold text-[13.5px] flex items-center gap-1.5">
                    <Heart
                      className={`w-3.5 h-3.5 ${isBleLive ? "animate-pulse" : ""}`}
                      style={{ color: "var(--hr)" }}
                    />
                    {metricTitle("heartRate", lang)}
                  </span>
                  <div className="flex items-center gap-1.5">
                    {onToggleBleHr && (
                      <button
                        type="button"
                        onClick={(e) => {
                          e.stopPropagation();
                          onToggleBleHr();
                        }}
                        title={
                          isBleLive
                            ? tr(lang, "1Hz 蓝牙心率实时直连中 · 点击停止", "1Hz BLE Live HR active · Click to stop")
                            : isBleScanning
                            ? tr(lang, "正在监听手表「心率推送」(0x180D) · 点击停止", "Listening for watch HR Broadcast (0x180D) · Click to stop")
                            : tr(lang, "开启 1Hz 蓝牙实时心率接收 (BLE 0x180D)", "Start 1Hz BLE Live Heart Rate (0x180D)")
                        }
                        className="px-2 py-0.5 rounded-full text-[10px] mono font-semibold flex items-center gap-1 cursor-pointer border carbon-press"
                        style={{
                          background: isBleLive
                            ? "rgba(255, 85, 65, 0.14)"
                            : isBleScanning
                            ? "rgba(61, 214, 156, 0.12)"
                            : "var(--surface-hi)",
                          borderColor: isBleLive
                            ? "rgba(255, 85, 65, 0.42)"
                            : isBleScanning
                            ? "rgba(61, 214, 156, 0.34)"
                            : "var(--outline)",
                          color: isBleLive
                            ? "var(--hr)"
                            : isBleScanning
                            ? "var(--secondary)"
                            : "var(--text-muted)",
                        }}
                      >
                        <Bluetooth className="w-2.5 h-2.5" />
                        <span>
                          {isBleLive
                            ? `1Hz · ${bleHr?.deviceName || "BLE"}`
                            : isBleScanning
                            ? tr(lang, "监听中…", "Scan…")
                            : "BLE"}
                        </span>
                      </button>
                    )}
                    {!isBleLive && (
                      <span className="mono text-[11px]" style={{ color: "var(--text-muted)" }}>
                        {tr(lang, `近4h最新 ${snapshot.heartRate.currentBpm}`, `Now ${snapshot.heartRate.currentBpm}`)}
                      </span>
                    )}
                    <ExpandChartButton
                      title={tr(lang, "放大心率曲线", "Expand heart rate curve")}
                      onClick={() => onOpenMetricCockpit("heartRate", "#FF6E5A", "bpm")}
                    />
                  </div>
                </div>

                <div className="flex items-baseline justify-between shrink-0">
                  <div className="flex items-baseline gap-1.5">
                    <span
                      className="mono text-[30px] font-bold leading-none"
                      style={{ color: isBleLive ? "var(--hr)" : "var(--text-main)" }}
                    >
                      {isBleLive
                        ? bleHr?.liveBpm
                        : snapshot.heartRate.restingBpm > 0
                        ? snapshot.heartRate.restingBpm
                        : "--"}
                    </span>
                    <span className="mono text-[11.5px]" style={{ color: "var(--text-sub)" }}>
                      {isBleLive
                        ? tr(lang, "bpm 蓝牙实时", "bpm live")
                        : `bpm ${tr(lang, "今日静息", "resting")}`}
                    </span>
                  </div>
                  <span className="mono text-[11px]" style={{ color: "var(--text-muted)" }}>
                    {isBleLive
                      ? bleHr?.latestRrMs
                        ? `RR ${bleHr.latestRrMs}ms · ${tr(lang, "静息", "RHR")} ${snapshot.heartRate.restingBpm}`
                        : `${tr(lang, "今日静息", "RHR")} ${snapshot.heartRate.restingBpm} bpm`
                      : `${snapshot.heartRate.minBpm}–${snapshot.heartRate.peakBpm} bpm`}
                  </span>
                </div>

                <div className="flex-1 min-h-[82px]">
                  <MiniSplineSparkline
                    series={displaySeries}
                    color="var(--hr)"
                    fillContainer={true}
                    restingBpm={snapshot.heartRate.restingBpm}
                    showExtrema={true}
                    meanPrefix={tr(lang, "均", "Avg")}
                  />
                </div>

                <div className="flex justify-between text-[10.5px] mono shrink-0" style={{ color: "var(--text-muted)" }}>
                  <span>
                    {useLiveSeries
                      ? tr(lang, `BLE 0x180D 实时流 (${liveSeries.length}s)`, `BLE 0x180D Live (${liveSeries.length}s)`)
                      : tr(lang, "过去 4 小时", "Past 4 Hours")}
                  </span>
                  <span>
                    {isBleLive
                      ? tr(lang, `今日峰值 ${snapshot.heartRate.peakBpm} bpm`, `Peak ${snapshot.heartRate.peakBpm} bpm`)
                      : tr(lang, `峰值 ${snapshot.heartRate.peakBpm} bpm`, `Peak ${snapshot.heartRate.peakBpm} bpm`)}
                  </span>
                </div>
              </div>
            );
          })()}

          {/* Col 2: Body Battery Intraday Curve (Zero duplicate 52% ring, zero fake events!) */}
          <div
            style={staggerStyle(3)}
            onClick={() => onOpenMetricCockpit("bodyBattery", "#3DD69C", "/100")}
            className={`carbon-card carbon-card-interactive ${cardPad} flex flex-col justify-between gap-2 min-h-0 ${enterCls}`}
          >
            <div className="flex items-center justify-between shrink-0">
              <span className="font-semibold text-[13.5px] flex items-center gap-1.5">
                <Zap className="w-3.5 h-3.5" style={{ color: "var(--secondary)" }} />
                {metricTitle("bodyBattery", lang)}
              </span>
              <div className="flex items-center gap-2">
                <span className="mono text-[11px]" style={{ color: "var(--text-muted)" }}>
                  {localizeText(snapshot.bodyBattery.statusLabel, lang)}
                </span>
                <ExpandChartButton
                  title={tr(lang, "放大身体电量曲线", "Expand body battery curve")}
                  onClick={() => onOpenMetricCockpit("bodyBattery", "#3DD69C", "/100")}
                />
              </div>
            </div>

            <div className="flex items-baseline justify-between shrink-0">
              <div className="flex items-baseline gap-1.5">
                <span className="mono text-[30px] font-bold leading-none" style={{ color: "var(--text-main)" }}>
                  {snapshot.bodyBattery.currentScore}
                </span>
                <span className="mono text-[11.5px]" style={{ color: "var(--text-sub)" }}>
                  /100
                </span>
              </div>
              <div className="mono text-[11px] flex items-center gap-2">
                <span style={{ color: "var(--secondary)" }}>+{snapshot.bodyBattery.sleepCharge}</span>
                <span style={{ color: "var(--text-muted)" }}>-{snapshot.bodyBattery.activityDrain}</span>
              </div>
            </div>

            <div className="flex-1 min-h-[82px]">
              <MiniSplineSparkline
                series={snapshot.bodyBattery.series}
                color="var(--secondary)"
                fillContainer={true}
                showExtrema={false}
                meanPrefix={tr(lang, "均", "Avg")}
              />
            </div>

            <div className="flex items-center justify-between text-[10.5px] mono shrink-0 gap-2" style={{ color: "var(--text-muted)" }}>
              {snapshot.bodyBattery.events.length > 0 ? (
                <span className="truncate">
                  {snapshot.bodyBattery.events
                    .slice(0, 2)
                    .map((ev) => `${localizeText(ev.title, lang)} ${ev.deltaScore >= 0 ? `+${ev.deltaScore}` : ev.deltaScore}`)
                    .join(" · ")}
                </span>
              ) : (
                <span>{tr(lang, "今日充能 / 消耗走势", "Intraday Charge & Drain")}</span>
              )}
              <span className="shrink-0">
                {tr(lang, `充 +${snapshot.bodyBattery.sleepCharge} / 耗 -${snapshot.bodyBattery.activityDrain}`, `+${snapshot.bodyBattery.sleepCharge} / -${snapshot.bodyBattery.activityDrain}`)}
              </span>
            </div>
          </div>

          {/* Col 3: Last Night's Sleep (Cohesive 3-Tone Teal-Slate Hypnogram, Flat Inline Legend, Zero HRV Duplication) */}
          <div
            style={staggerStyle(4)}
            onClick={() => onOpenMetricCockpit("sleep", "#3DD69C", "pts")}
            className={`carbon-card carbon-card-interactive ${cardPad} flex flex-col justify-between gap-2 min-h-0 ${enterCls}`}
          >
            <div className="flex items-center justify-between shrink-0">
              <span className="font-semibold text-[13.5px] flex items-center gap-1.5">
                <Moon className="w-3.5 h-3.5" style={{ color: "var(--secondary)" }} />
                {tr(lang, "昨晚睡眠", "Last Sleep")}
              </span>
              <div className="flex items-center gap-2">
                <span className="mono text-[11px]" style={{ color: "var(--text-muted)" }}>
                  {snapshot.sleep.bedtimeText}–{snapshot.sleep.wakeTimeText}
                </span>
                <ExpandChartButton
                  title={tr(lang, "放大睡眠曲线", "Expand sleep trend")}
                  onClick={() => onOpenMetricCockpit("sleep", "#3DD69C", "pts")}
                />
              </div>
            </div>

            <div className="flex items-baseline justify-between shrink-0">
              <div className="flex items-baseline gap-1.5">
                <span className="mono text-[30px] font-bold leading-none" style={{ color: "var(--text-main)" }}>
                  {snapshot.sleep.score > 0 ? snapshot.sleep.score : "--"}
                </span>
                <span className="text-[11.5px]" style={{ color: "var(--text-sub)" }}>
                  {tr(lang, "分", "pts")}
                </span>
              </div>
              <span className="mono text-[14px] font-semibold" style={{ color: "var(--text-main)" }}>
                {localizeText(snapshot.sleep.totalDurationText, lang)}
              </span>
            </div>

            <div className="flex-1 min-h-[80px]">
              <SleepHypnogramChart
                stages={snapshot.sleep.stages}
                bedtimeText={snapshot.sleep.bedtimeText}
                wakeTimeText={snapshot.sleep.wakeTimeText}
                lang={lang}
              />
            </div>

            <div className="flex items-center justify-between text-[10.5px] mono shrink-0" style={{ color: "var(--text-sub)" }}>
              <span className="flex items-center gap-1">
                <span className="w-2 h-2 rounded-full inline-block" style={{ background: "#21766B" }} />
                {tr(lang, "深睡", "Deep")} <strong style={{ color: "var(--text-main)" }}>{snapshot.sleep.deepDurationText}</strong>
              </span>
              <span className="flex items-center gap-1">
                <span className="w-2 h-2 rounded-full inline-block" style={{ background: "#3D4557" }} />
                {tr(lang, "浅睡", "Light")} <strong style={{ color: "var(--text-main)" }}>{snapshot.sleep.lightDurationText}</strong>
              </span>
              <span className="flex items-center gap-1">
                <span className="w-2 h-2 rounded-full inline-block" style={{ background: "#3DD69C" }} />
                REM <strong style={{ color: "var(--text-main)" }}>{snapshot.sleep.remDurationText}</strong>
              </span>
            </div>
          </div>
        </section>

        {/* ==================== ROW 3: 3 EQUAL DAILY ACTIVITY CARDS ==================== */}
        <section className="grid grid-cols-3 gap-3.5 min-h-0">
          {/* Col 1: Steps — Neutral Hero + Compact Percent-Only Emerald Ring + 7D Checkmarks */}
          <div
            style={staggerStyle(5)}
            onClick={() => onOpenMetricCockpit("steps", "#3DD69C", tr(lang, "步", "steps"))}
            className={`carbon-card carbon-card-interactive ${cardPad} flex flex-col justify-between gap-2 min-h-0 ${enterCls}`}
          >
            <div className="flex items-center justify-between shrink-0">
              <span className="font-semibold text-[13.5px] flex items-center gap-1.5">
                <Footprints className="w-3.5 h-3.5" style={{ color: "var(--secondary)" }} />
                {tr(lang, "步数与日常活动", "Daily Steps")}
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
                  aria-label={tr(lang, "修改每日步数目标", "Edit Step Goal")}
                >
                  <Edit3 className="w-3 h-3" />
                </button>
                <ExpandChartButton
                  title={tr(lang, "放大步数趋势", "Expand step trend")}
                  onClick={() => onOpenMetricCockpit("steps", "#3DD69C", tr(lang, "步", "steps"))}
                />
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
                  onClick={onSaveStepGoal}
                  className="px-2.5 py-1.5 rounded-lg text-xs font-semibold cursor-pointer carbon-press"
                  style={{ background: "var(--secondary)", color: "#082016" }}
                >
                  OK
                </button>
              </div>
            ) : (
              <div className="flex-1 min-h-0 flex items-center justify-between gap-3">
                <div className="min-w-0">
                  <div className="flex items-baseline gap-1.5">
                    <span className="mono text-[30px] font-bold leading-none" style={{ color: "var(--text-main)" }}>
                      {snapshot.steps.totalSteps.toLocaleString()}
                    </span>
                    <span className="text-[11.5px]" style={{ color: "var(--text-sub)" }}>
                      {tr(lang, "步", "steps")}
                    </span>
                  </div>
                  <div className="mono text-[11px] mt-1.5" style={{ color: "var(--text-muted)" }}>
                    {tr(lang, `目标 ${snapshot.steps.dailyGoal.toLocaleString()} · ${snapshot.steps.distanceKm.toFixed(1)} km`, `Goal ${snapshot.steps.dailyGoal.toLocaleString()} · ${snapshot.steps.distanceKm.toFixed(1)} km`)}
                  </div>
                </div>
                <CenteredStepsRing
                  steps={snapshot.steps.totalSteps}
                  goal={snapshot.steps.dailyGoal}
                  size={98}
                  compactPercentOnly={true}
                  lang={lang}
                />
              </div>
            )}

            <div className="flex items-center justify-between shrink-0 pt-1">
              <div className="flex items-center gap-1.5 text-[10.5px] mono">
                {snapshot.steps.recentWeekDays.map((d) => {
                  const hit = d.steps >= d.goal;
                  return hit ? (
                    <span
                      key={d.id}
                      title={`${d.id}: ${d.steps.toLocaleString()}`}
                      className="w-4.5 h-4.5 rounded-full flex items-center justify-center"
                      style={{ background: "rgba(61,214,156,0.18)", color: "var(--secondary)" }}
                    >
                      <Check className="w-2.5 h-2.5" />
                    </span>
                  ) : (
                    <span
                      key={d.id}
                      title={`${d.id}: ${d.steps.toLocaleString()}`}
                      className="w-4.5 h-4.5 rounded-full flex items-center justify-center text-[9.5px]"
                      style={{
                        background: d.isToday ? "rgba(255,85,65,0.14)" : "var(--surface-hi)",
                        color: d.isToday ? "var(--primary)" : "var(--text-muted)",
                      }}
                    >
                      {localizeText(d.shortWeekday, lang)}
                    </span>
                  );
                })}
              </div>
              <span className="mono text-[10.5px]" style={{ color: "var(--text-muted)" }}>
                {tr(lang, `近7日达标 ${stepsHitCount}/${stepsTotalDays}`, `${stepsHitCount}/${stepsTotalDays} hit`)}
              </span>
            </div>
          </div>

          {/* Col 2: Stress — Clean 28-Bar Intraday Histogram + Mean Reference Line (Replaces Rainbow Donut!) */}
          <div
            style={staggerStyle(6)}
            onClick={() => onOpenMetricCockpit("stress", "#E0A150", "pts")}
            className={`carbon-card carbon-card-interactive ${cardPad} flex flex-col justify-between gap-2 min-h-0 ${enterCls}`}
          >
            <div className="flex items-center justify-between shrink-0">
              <span className="font-semibold text-[13.5px] flex items-center gap-1.5">
                <Layers className="w-3.5 h-3.5" style={{ color: "var(--secondary)" }} />
                {tr(lang, "日间压力", "Daily Stress")}
              </span>
              <div className="flex items-center gap-2">
                <span
                  className="px-2 py-0.5 rounded-full text-[10.5px] font-medium"
                  style={{
                    background:
                      snapshot.stress.averageScore <= 35
                        ? "rgba(61,214,156,0.12)"
                        : "rgba(224,161,80,0.14)",
                    color:
                      snapshot.stress.averageScore <= 35
                        ? "var(--secondary)"
                        : "var(--tertiary)",
                  }}
                >
                  {stressStateWord}
                </span>
                <ExpandChartButton
                  title={tr(lang, "放大压力曲线", "Expand stress trend")}
                  onClick={() => onOpenMetricCockpit("stress", "#E0A150", "pts")}
                />
              </div>
            </div>

            <div className="flex items-baseline justify-between shrink-0">
              <div className="flex items-baseline gap-1.5">
                <span className="mono text-[30px] font-bold leading-none" style={{ color: "var(--text-main)" }}>
                  {snapshot.stress.averageScore}
                </span>
                <span className="text-[11.5px]" style={{ color: "var(--text-sub)" }}>
                  {tr(lang, "均压", "avg")}
                </span>
              </div>
              <span className="mono text-[11px]" style={{ color: "var(--text-muted)" }}>
                {tr(lang, `放松 ${snapshot.stress.restDurationText} · 峰值 ${snapshot.stress.maxScore}`, `Rest ${snapshot.stress.restDurationText} · Max ${snapshot.stress.maxScore}`)}
              </span>
            </div>

            {/* 28-Bar Intraday Histogram + Horizontal Mean Line */}
            <div className="flex-1 min-h-[70px] relative flex items-end gap-[3px] pt-3 pb-1">
              <div
                className="absolute left-0 right-0 border-t border-dashed pointer-events-none flex justify-end"
                style={{
                  bottom: `${Math.max(18, Math.min(82, snapshot.stress.averageScore))}%`,
                  borderColor: "rgba(243,244,248,0.28)",
                }}
              >
                <span
                  className="mono text-[9.5px] -mt-3.5 px-1 rounded"
                  style={{ background: "var(--surface)", color: "var(--text-sub)" }}
                >
                  {tr(lang, `均值 ${snapshot.stress.averageScore}`, `Avg ${snapshot.stress.averageScore}`)}
                </span>
              </div>
              {stressBars.map((v, i) => {
                const barH = v <= 0 ? 4 : Math.max(10, Math.min(100, v));
                const col =
                  v <= 25
                    ? "rgba(61, 214, 156, 0.72)"
                    : v <= 55
                    ? "rgba(224, 161, 80, 0.82)"
                    : "rgba(255, 85, 65, 0.85)";
                return (
                  <span
                    key={i}
                    className="flex-1 rounded-t-[2px] bar-grow-y"
                    style={{ height: `${barH}%`, background: col }}
                  />
                );
              })}
            </div>

            <div className="flex justify-between text-[10.5px] mono shrink-0" style={{ color: "var(--text-muted)" }}>
              <span>00:00</span>
              <span>12:00</span>
              <span>24:00</span>
            </div>
          </div>

          {/* Col 3: Calories — Flat Hairline Layout (ZERO nested inner boxes!) */}
          <div
            style={staggerStyle(7)}
            onClick={() => onOpenMetricCockpit("calories", "#3DD69C", "kcal")}
            className={`carbon-card carbon-card-interactive ${cardPad} flex flex-col justify-between gap-2 min-h-0 ${enterCls}`}
          >
            <div className="flex items-center justify-between shrink-0">
              <span className="font-semibold text-[13.5px] flex items-center gap-1.5">
                <Flame className="w-3.5 h-3.5" style={{ color: "var(--secondary)" }} />
                {metricTitle("calories", lang)}
              </span>
              <div className="flex items-center gap-2">
                <span className="mono text-[11px]" style={{ color: "var(--text-muted)" }}>
                  {tr(lang, `活动占比 ${activeCalPct}%`, `Active ${activeCalPct}%`)}
                </span>
                <ExpandChartButton
                  title={tr(lang, "放大热量消耗趋势", "Expand calories trend")}
                  onClick={() => onOpenMetricCockpit("calories", "#3DD69C", "kcal")}
                />
              </div>
            </div>

            <div className="flex items-baseline gap-1.5 shrink-0">
              <span className="mono text-[30px] font-bold leading-none" style={{ color: "var(--text-main)" }}>
                {snapshot.calories.totalKcal.toLocaleString()}
              </span>
              <span className="mono text-[11.5px]" style={{ color: "var(--text-sub)" }}>
                kcal {tr(lang, "总消耗", "total")}
              </span>
            </div>

            {/* Proportional Bar + Flat Hairline-Divided Active / BMR Split */}
            <div className="flex-1 flex flex-col justify-center gap-3.5">
              <div
                className="h-2.5 rounded-full overflow-hidden flex bar-grow-x"
                style={{ background: "var(--surface-highest)" }}
              >
                <div
                  style={{
                    width: `${Math.min(100, Math.max(snapshot.calories.activeKcal > 0 ? 4 : 0, activeCalPct))}%`,
                    background: "var(--secondary)",
                  }}
                />
                <div className="flex-1" style={{ background: "rgba(152, 157, 170, 0.28)" }} />
              </div>

              <div
                className="grid grid-cols-2 divide-x pt-1"
                style={{ borderColor: "var(--outline-soft)" }}
              >
                <div className="pr-3">
                  <div className="text-[11px] flex items-center gap-1.5" style={{ color: "var(--text-muted)" }}>
                    <span className="w-2 h-2 rounded-full inline-block" style={{ background: "var(--secondary)" }} />
                    {tr(lang, "活动消耗", "Active Burn")}
                  </div>
                  <div className="mono text-[20px] font-bold mt-1" style={{ color: "var(--text-main)" }}>
                    {snapshot.calories.activeKcal.toLocaleString()}{" "}
                    <span className="text-[11px] font-normal" style={{ color: "var(--text-sub)" }}>kcal</span>
                  </div>
                </div>
                <div className="pl-4" style={{ borderColor: "var(--outline-soft)" }}>
                  <div className="text-[11px] flex items-center gap-1.5" style={{ color: "var(--text-muted)" }}>
                    <span className="w-2 h-2 rounded-full inline-block" style={{ background: "rgba(152,157,170,0.45)" }} />
                    {tr(lang, "基础代谢", "Resting BMR")}
                  </div>
                  <div className="mono text-[20px] font-bold mt-1" style={{ color: "var(--text-main)" }}>
                    {snapshot.calories.bmrKcal.toLocaleString()}{" "}
                    <span className="text-[11px] font-normal" style={{ color: "var(--text-sub)" }}>kcal</span>
                  </div>
                </div>
              </div>
            </div>

            <div className="text-[10.5px] mono shrink-0" style={{ color: "var(--text-muted)" }}>
              {tr(lang, "点击卡片可查看 7D–1Y 每日消耗趋势", "Click card to inspect multi-range burn history")}
            </div>
          </div>
        </section>

        {/* ==================== ROW 4: UNIFIED SLIM 4-SLOT BOTTOM BIOMETRIC DOCK ==================== */}
        <section
          style={staggerStyle(7)}
          className={`carbon-card px-4 py-3 grid grid-cols-4 divide-x shrink-0 ${enterCls}`}
        >
          {/* Slot 1: Weight */}
          <div className="pr-4 flex flex-col justify-between gap-1" style={{ borderColor: "var(--outline-soft)" }}>
            <div className="flex items-center justify-between gap-2">
              <span className="text-[11.5px] font-medium flex items-center gap-1.5" style={{ color: "var(--text-sub)" }}>
                <Scale className="w-3.5 h-3.5" style={{ color: "var(--text-muted)" }} />
                {metricTitle("weight", lang)}
              </span>
              <button
                type="button"
                onClick={() => {
                  setWeightInput(String(snapshot.bodyComposition.weightKg));
                  setGoalWeightInput(String(snapshot.bodyComposition.goalWeightKg ?? 75));
                  setShowWeightEditor((v) => !v);
                }}
                className="px-2 py-0.5 rounded-md text-[10.5px] font-medium border cursor-pointer carbon-press"
                style={{
                  background: "var(--surface-hi)",
                  borderColor: "var(--outline)",
                  color: "var(--text-main)",
                }}
              >
                + {tr(lang, "记录", "Log")}
              </button>
            </div>

            {showWeightEditor ? (
              <div className="flex items-center gap-1.5 mt-1">
                <input
                  type="number"
                  step="0.1"
                  value={weightInput}
                  onChange={(e) => setWeightInput(e.target.value)}
                  className="w-20 px-2 py-1 rounded-md text-xs mono border"
                  style={{ background: "var(--bg-subpanel)", borderColor: "var(--outline)" }}
                />
                <button
                  type="button"
                  onClick={onSaveWeight}
                  className="px-2.5 py-1 rounded-md text-[11px] font-semibold cursor-pointer carbon-press"
                  style={{ background: "var(--secondary)", color: "#082016" }}
                >
                  {tr(lang, "保存", "Save")}
                </button>
              </div>
            ) : (
              <div
                onClick={() => onOpenMetricCockpit("weight", "#3DD69C", "kg")}
                className="flex items-baseline justify-between gap-2 cursor-pointer"
              >
                <span className="mono text-[20px] font-bold leading-none" style={{ color: "var(--text-main)" }}>
                  {snapshot.bodyComposition.weightKg > 0
                    ? snapshot.bodyComposition.weightKg.toFixed(1)
                    : "--"}{" "}
                  <span className="text-[11px] font-normal" style={{ color: "var(--text-sub)" }}>kg</span>
                </span>
                <span className="mono text-[10.5px] truncate" style={{ color: "var(--text-muted)" }}>
                  {snapshot.bodyComposition.bmi > 0
                    ? `BMI ${snapshot.bodyComposition.bmi.toFixed(1)}`
                    : tr(lang, "暂未记录", "Not logged")}
                  {snapshot.bodyComposition.goalWeightKg
                    ? ` · ${tr(lang, "目标", "Goal")} ${snapshot.bodyComposition.goalWeightKg.toFixed(0)}`
                    : ""}
                </span>
              </div>
            )}
          </div>

          {/* Slot 2: Fitness Age */}
          <div
            onClick={() => onOpenMetricCockpit("fitnessAge", "#3DD69C", tr(lang, "岁", "yrs"))}
            className="px-4 flex flex-col justify-between gap-1 cursor-pointer"
            style={{ borderColor: "var(--outline-soft)" }}
          >
            <div className="flex items-center justify-between">
              <span className="text-[11.5px] font-medium" style={{ color: "var(--text-sub)" }}>
                {metricTitle("fitnessAge", lang)}
              </span>
              <span className="mono text-[10.5px]" style={{ color: "var(--text-muted)" }}>
                {tr(lang, `理想 ${snapshot.fitnessAge.achievableAge.toFixed(1)}`, `Goal ${snapshot.fitnessAge.achievableAge.toFixed(1)}`)}
              </span>
            </div>
            <div className="flex items-baseline justify-between gap-2">
              <span className="mono text-[20px] font-bold leading-none" style={{ color: "var(--text-main)" }}>
                {snapshot.fitnessAge.fitnessAge.toFixed(1)}{" "}
                <span className="text-[11px] font-normal" style={{ color: "var(--text-sub)" }}>
                  {tr(lang, "岁", "yrs")}
                </span>
              </span>
              <span className="text-[10.5px] font-medium truncate" style={{ color: "var(--secondary)" }}>
                {snapshot.fitnessAge.fitnessAge <= snapshot.fitnessAge.chronologicalAge
                  ? tr(
                      lang,
                      `年轻 ${(snapshot.fitnessAge.chronologicalAge - snapshot.fitnessAge.fitnessAge).toFixed(1)} 岁`,
                      `${(snapshot.fitnessAge.chronologicalAge - snapshot.fitnessAge.fitnessAge).toFixed(1)}y younger`
                    )
                  : `${tr(lang, "实际", "Actual")} ${snapshot.fitnessAge.chronologicalAge}`}
              </span>
            </div>
          </div>

          {/* Slot 3: SpO2 & Sleep Respiration */}
          <div
            onClick={() => onOpenMetricCockpit("spo2", "#3DD69C", "%")}
            className="px-4 flex flex-col justify-between gap-1 cursor-pointer"
            style={{ borderColor: "var(--outline-soft)" }}
          >
            <div className="flex items-center justify-between">
              <span className="text-[11.5px] font-medium" style={{ color: "var(--text-sub)" }}>
                {tr(lang, "血氧与睡眠呼吸", "SpO2 & Resp")}
              </span>
              <span className="mono text-[10.5px]" style={{ color: "var(--text-muted)" }}>
                {snapshot.spo2Respiration.lowestSpo2 > 0
                  ? tr(lang, `最低 ${snapshot.spo2Respiration.lowestSpo2}%`, `Min ${snapshot.spo2Respiration.lowestSpo2}%`)
                  : tr(lang, "手表未开启采集", "Not recorded")}
              </span>
            </div>
            <div className="flex items-baseline justify-between gap-2">
              <span className="mono text-[20px] font-bold leading-none" style={{ color: "var(--text-main)" }}>
                {snapshot.spo2Respiration.averageSpo2 > 0
                  ? `${snapshot.spo2Respiration.averageSpo2}%`
                  : "--"}
                <span className="mx-1.5 opacity-35">·</span>
                {snapshot.spo2Respiration.sleepRespiration > 0
                  ? snapshot.spo2Respiration.sleepRespiration.toFixed(1)
                  : snapshot.spo2Respiration.wakingRespiration > 0
                  ? snapshot.spo2Respiration.wakingRespiration.toFixed(1)
                  : "--"}
              </span>
              <span className="mono text-[10.5px] truncate" style={{ color: "var(--text-muted)" }}>
                {tr(lang, "次/分", "brpm")}
              </span>
            </div>
          </div>

          {/* Slot 4: Hydration */}
          <div className="pl-4 flex flex-col justify-between gap-1" style={{ borderColor: "var(--outline-soft)" }}>
            <div className="flex items-center justify-between gap-2">
              <span
                onClick={() => onOpenMetricCockpit("hydration", "#3DD69C", "ml")}
                className="text-[11.5px] font-medium cursor-pointer"
                style={{ color: "var(--text-sub)" }}
              >
                {tr(lang, "今日饮水", "Hydration")}
              </span>
              <button
                type="button"
                onClick={onAddWater}
                className="px-2 py-0.5 rounded-md text-[10.5px] mono font-medium border cursor-pointer carbon-press"
                style={{
                  background: "var(--surface-hi)",
                  borderColor: "var(--outline)",
                  color: "var(--text-main)",
                }}
              >
                +250 ml
              </button>
            </div>
            <div
              onClick={() => onOpenMetricCockpit("hydration", "#3DD69C", "ml")}
              className="cursor-pointer space-y-1.5"
            >
              <div className="flex items-baseline justify-between">
                <span className="mono text-[18px] font-bold leading-none" style={{ color: "var(--text-main)" }}>
                  {snapshot.hydration.intakeMl.toLocaleString()}
                  <span className="text-[11px] font-normal ml-1" style={{ color: "var(--text-muted)" }}>
                    / {snapshot.hydration.goalMl.toLocaleString()} ml
                  </span>
                </span>
              </div>
              <div className="h-1 rounded-full overflow-hidden" style={{ background: "var(--surface-highest)" }}>
                <div
                  className="h-full transition-all duration-300"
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
  );
}
