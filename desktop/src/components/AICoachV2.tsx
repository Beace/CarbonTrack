import React, { useEffect, useMemo, useRef, useState } from "react";
import {
  Activity,
  ArrowRight,
  Bot,
  Calendar,
  Check,
  ChevronDown,
  ChevronRight,
  Cloud,
  Copy,
  Database,
  FolderOpen,
  GitCompare,
  HardDrive,
  KeyRound,
  Loader2,
  Plus,
  Send,
  Sparkles,
  Square,
  Trash2,
  TrendingUp,
} from "lucide-react";
import {
  AgentConfig,
  AgentMessage,
  AgentPresetKind,
  AgentProposedWorkout,
  AgentSession,
  AgentStorageStatus,
  AgentTraceStep,
  ResolvedLanguage,
  TelemetrySnapshot,
} from "../types";
import { localizeText, tr } from "../i18n";

const LOCAL_PLANS_KEY = "carbontrack.local_calendar_plans.v1";

type RangePreset = "7D" | "14D" | "30D" | "90D" | "custom";

function formatIsoDate(d: Date): string {
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(
    d.getDate()
  ).padStart(2, "0")}`;
}

function addDays(d: Date, delta: number): Date {
  return new Date(d.getFullYear(), d.getMonth(), d.getDate() + delta);
}

/**
 * Clean lightweight editorial Markdown renderer tailored for V2 monochrome dark & light themes.
 * Supports headings (##/###), Markdown tables, bullet/numbered lists, blockquotes, bold, and inline code.
 */
function CoachMarkdownView({ content }: { content: string }) {
  const lines = content.split("\n");
  const blocks: React.ReactNode[] = [];

  const renderInline = (text: string, keyPrefix: string): React.ReactNode[] => {
    const parts: React.ReactNode[] = [];
    const regex = /(\*\*[^*]+\*\*|`[^`]+`)/g;
    let lastIndex = 0;
    let match: RegExpExecArray | null;
    let idx = 0;
    while ((match = regex.exec(text)) !== null) {
      if (match.index > lastIndex) {
        parts.push(text.slice(lastIndex, match.index));
      }
      const token = match[0];
      if (token.startsWith("**") && token.endsWith("**")) {
        parts.push(
          <strong key={`${keyPrefix}-b-${idx++}`} style={{ color: "var(--text-main)", fontWeight: 600 }}>
            {token.slice(2, -2)}
          </strong>
        );
      } else if (token.startsWith("`") && token.endsWith("`")) {
        parts.push(
          <code
            key={`${keyPrefix}-c-${idx++}`}
            className="mono px-1.5 py-0.2 rounded text-[11.5px]"
            style={{ background: "var(--surface-hi)", color: "var(--secondary)" }}
          >
            {token.slice(1, -1)}
          </code>
        );
      }
      lastIndex = regex.lastIndex;
    }
    if (lastIndex < text.length) {
      parts.push(text.slice(lastIndex));
    }
    return parts;
  };

  let i = 0;
  while (i < lines.length) {
    const raw = lines[i];
    const line = raw.trim();
    if (!line) {
      i++;
      continue;
    }

    // Table block
    if (line.startsWith("|") && i + 1 < lines.length && lines[i + 1].trim().includes("---")) {
      const parseRow = (r: string) =>
        r
          .trim()
          .replace(/^\|/, "")
          .replace(/\|$/, "")
          .split("|")
          .map((c) => c.trim());
      const headers = parseRow(line);
      i += 2;
      const rows: string[][] = [];
      while (i < lines.length && lines[i].trim().startsWith("|")) {
        rows.push(parseRow(lines[i]));
        i++;
      }
      blocks.push(
        <div
          key={`tbl-${i}`}
          className="my-2.5 rounded-xl border overflow-x-auto"
          style={{ borderColor: "var(--outline)" }}
        >
          <table className="w-full text-[12px] border-collapse">
            <thead>
              <tr style={{ background: "var(--bg-subpanel)", borderBottom: "1px solid var(--outline)" }}>
                {headers.map((h, hi) => (
                  <th
                    key={hi}
                    className="px-3 py-2 text-left font-semibold whitespace-nowrap"
                    style={{ color: "var(--text-sub)" }}
                  >
                    {renderInline(h, `th-${i}-${hi}`)}
                  </th>
                ))}
              </tr>
            </thead>
            <tbody>
              {rows.map((r, ri) => (
                <tr
                  key={ri}
                  style={{
                    borderBottom: ri < rows.length - 1 ? "1px solid var(--outline-soft)" : undefined,
                  }}
                >
                  {r.map((cell, ci) => (
                    <td
                      key={ci}
                      className="px-3 py-2 align-top"
                      style={{ color: ci === 0 ? "var(--text-main)" : "var(--text-sub)" }}
                    >
                      {renderInline(cell, `td-${i}-${ri}-${ci}`)}
                    </td>
                  ))}
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      );
      continue;
    }

    // Headings
    if (line.startsWith("### ")) {
      blocks.push(
        <h4
          key={`h3-${i}`}
          className="text-[13.5px] font-semibold mt-3.5 mb-1.5"
          style={{ color: "var(--text-main)" }}
        >
          {renderInline(line.slice(4), `h3-${i}`)}
        </h4>
      );
      i++;
      continue;
    }
    if (line.startsWith("## ") || line.startsWith("# ")) {
      const txt = line.startsWith("## ") ? line.slice(3) : line.slice(2);
      blocks.push(
        <h3
          key={`h2-${i}`}
          className="text-[14.5px] font-semibold mt-4 mb-2 pb-1 border-b"
          style={{ color: "var(--text-main)", borderColor: "var(--outline-soft)" }}
        >
          {renderInline(txt, `h2-${i}`)}
        </h3>
      );
      i++;
      continue;
    }

    // Blockquote
    if (line.startsWith("> ")) {
      blocks.push(
        <div
          key={`q-${i}`}
          className="my-2 px-3 py-2 rounded-lg border-l-2 text-[12.5px] leading-relaxed"
          style={{
            background: "var(--bg-subpanel)",
            borderLeftColor: "var(--secondary)",
            color: "var(--text-sub)",
          }}
        >
          {renderInline(line.slice(2), `q-${i}`)}
        </div>
      );
      i++;
      continue;
    }

    // Bullet list
    if (line.startsWith("- ") || line.startsWith("* ")) {
      const items: string[] = [];
      while (i < lines.length && (lines[i].trim().startsWith("- ") || lines[i].trim().startsWith("* "))) {
        items.push(lines[i].trim().slice(2));
        i++;
      }
      blocks.push(
        <ul key={`ul-${i}`} className="my-1.5 space-y-1.5 pl-4 list-disc">
          {items.map((it, ii) => (
            <li key={ii} className="text-[13px] leading-relaxed" style={{ color: "var(--text-sub)" }}>
              {renderInline(it, `li-${i}-${ii}`)}
            </li>
          ))}
        </ul>
      );
      continue;
    }

    // Ordered list
    if (/^\d+\.\s+/.test(line)) {
      const items: string[] = [];
      while (i < lines.length && /^\d+\.\s+/.test(lines[i].trim())) {
        items.push(lines[i].trim().replace(/^\d+\.\s+/, ""));
        i++;
      }
      blocks.push(
        <ol key={`ol-${i}`} className="my-1.5 space-y-1.5 pl-5 list-decimal">
          {items.map((it, ii) => (
            <li key={ii} className="text-[13px] leading-relaxed" style={{ color: "var(--text-sub)" }}>
              {renderInline(it, `oli-${i}-${ii}`)}
            </li>
          ))}
        </ol>
      );
      continue;
    }

    // Paragraph
    blocks.push(
      <p key={`p-${i}`} className="text-[13px] leading-relaxed my-1.5" style={{ color: "var(--text-sub)" }}>
        {renderInline(line, `p-${i}`)}
      </p>
    );
    i++;
  }

  return <div className="select-text">{blocks}</div>;
}

function AgentTraceAccordion({
  steps,
  isLive,
  lang,
}: {
  steps: AgentTraceStep[];
  isLive: boolean;
  lang: ResolvedLanguage;
}) {
  const [open, setOpen] = useState(isLive);
  const [inspectStepId, setInspectStepId] = useState<string | null>(null);

  useEffect(() => {
    if (isLive) setOpen(true);
  }, [isLive]);

  if (steps.length === 0) return null;
  const totalMs = steps.reduce((acc, s) => acc + (s.durationMs || 0), 0);

  return (
    <div
      className="rounded-xl border overflow-hidden mb-3"
      style={{ background: "var(--bg-subpanel)", borderColor: "var(--outline)" }}
    >
      <button
        type="button"
        onClick={() => setOpen((v) => !v)}
        className="w-full px-3 py-2 flex items-center justify-between gap-2 text-left cursor-pointer sidebar-ghost-row"
      >
        <div className="flex items-center gap-2 min-w-0">
          {open ? (
            <ChevronDown className="w-3.5 h-3.5 shrink-0" style={{ color: "var(--text-muted)" }} />
          ) : (
            <ChevronRight className="w-3.5 h-3.5 shrink-0" style={{ color: "var(--text-muted)" }} />
          )}
          {isLive ? (
            <Loader2 className="w-3.5 h-3.5 animate-spin shrink-0" style={{ color: "var(--secondary)" }} />
          ) : (
            <Database className="w-3.5 h-3.5 shrink-0" style={{ color: "var(--secondary)" }} />
          )}
          <span className="text-[11.5px] font-semibold truncate" style={{ color: "var(--text-main)" }}>
            {isLive
              ? tr(lang, "正在调用本地数据工具分析…", "Running local telemetry tools…")
              : tr(lang, `分析过程与取证轨迹 · ${steps.length} 步`, `Execution Trace · ${steps.length} steps`)}
          </span>
        </div>
        <span className="mono text-[10.5px] shrink-0" style={{ color: "var(--text-muted)" }}>
          {totalMs} ms
        </span>
      </button>

      {open && (
        <div className="px-3 pb-2.5 pt-1 border-t space-y-1.5" style={{ borderColor: "var(--outline-soft)" }}>
          {steps.map((st, idx) => {
            const expandedRaw = inspectStepId === st.id;
            return (
              <div
                key={st.id || idx}
                className="px-2.5 py-2 rounded-lg border text-[11.5px]"
                style={{ background: "var(--surface)", borderColor: "var(--outline-soft)" }}
              >
                <div className="flex items-center justify-between gap-2">
                  <div className="flex items-center gap-2 min-w-0">
                    <span
                      className={`w-1.5 h-1.5 rounded-full shrink-0 ${st.status === "running" ? "animate-pulse" : ""}`}
                      style={{
                        background:
                          st.status === "error"
                            ? "var(--primary)"
                            : st.status === "running"
                            ? "var(--tertiary)"
                            : "var(--secondary)",
                      }}
                    />
                    <span className="font-medium truncate" style={{ color: "var(--text-main)" }}>
                      {st.title}
                    </span>
                    <span className="mono text-[10px] truncate" style={{ color: "var(--text-muted)" }}>
                      {st.argsSummary}
                    </span>
                  </div>
                  <div className="flex items-center gap-2 shrink-0">
                    {st.rawPayload && (
                      <button
                        type="button"
                        onClick={() => setInspectStepId(expandedRaw ? null : st.id)}
                        className="mono text-[10px] cursor-pointer hover:underline"
                        style={{ color: "var(--text-sub)" }}
                      >
                        {expandedRaw ? tr(lang, "收起 JSON", "Hide JSON") : "JSON"}
                      </button>
                    )}
                    <span className="mono text-[10px]" style={{ color: "var(--text-muted)" }}>
                      {st.durationMs}ms
                    </span>
                  </div>
                </div>
                <div className="text-[11px] mt-1 leading-relaxed" style={{ color: "var(--text-sub)" }}>
                  {st.outputSummary}
                </div>
                {expandedRaw && st.rawPayload && (
                  <pre
                    className="mt-2 p-2 rounded-lg text-[10px] mono overflow-x-auto max-h-[160px] select-text border"
                    style={{
                      background: "var(--bg-subpanel)",
                      borderColor: "var(--outline-soft)",
                      color: "var(--text-sub)",
                    }}
                  >
                    {(() => {
                      try {
                        return JSON.stringify(JSON.parse(st.rawPayload), null, 2);
                      } catch {
                        return st.rawPayload;
                      }
                    })()}
                  </pre>
                )}
              </div>
            );
          })}
        </div>
      )}
    </div>
  );
}

export function AICoachV2({
  snapshot,
  lang,
  padClass,
  cardPad,
  enterCls,
  config,
  storageStatus,
  sessions,
  activeSessionId,
  liveTraceSteps,
  isRunning,
  focusActivityId,
  onSelectSession,
  onNewSession,
  onDeleteSession,
  onRunAnalysis,
  onCancelRun,
  onOpenAiSettings,
  onOpenStorageFolder,
  onJumpToCalendar,
  onToast,
}: {
  snapshot: TelemetrySnapshot;
  lang: ResolvedLanguage;
  padClass: string;
  cardPad: string;
  enterCls: string;
  config: AgentConfig | null;
  storageStatus: AgentStorageStatus | null;
  sessions: AgentSession[];
  activeSessionId: string | null;
  liveTraceSteps: AgentTraceStep[];
  isRunning: boolean;
  focusActivityId?: string | null;
  onSelectSession: (id: string) => void;
  onNewSession: () => void;
  onDeleteSession: (id: string) => Promise<void>;
  onRunAnalysis: (params: {
    sessionId: string | null;
    preset: AgentPresetKind;
    prompt: string;
    startDate: string;
    endDate: string;
    rangeLabel: string;
  }) => Promise<void>;
  onCancelRun: () => Promise<void>;
  onOpenAiSettings: () => void;
  onOpenStorageFolder: () => Promise<void>;
  onJumpToCalendar: () => void;
  onToast: (msg: string) => void;
}) {
  const today = useMemo(() => new Date(), []);
  const [rangePreset, setRangePreset] = useState<RangePreset>("14D");
  const [customStart, setCustomStart] = useState<string>(() => formatIsoDate(addDays(new Date(), -29)));
  const [customEnd, setCustomEnd] = useState<string>(() => formatIsoDate(new Date()));
  const [draftPrompt, setDraftPrompt] = useState("");
  const [copiedId, setCopiedId] = useState<string | null>(null);
  const scrollRef = useRef<HTMLDivElement | null>(null);

  const activeSession = useMemo(
    () => sessions.find((s) => s.id === activeSessionId) || null,
    [sessions, activeSessionId]
  );

  const { startDate, endDate, rangeLabel } = useMemo(() => {
    const end = formatIsoDate(today);
    if (rangePreset === "7D") {
      return {
        startDate: formatIsoDate(addDays(today, -6)),
        endDate: end,
        rangeLabel: tr(lang, "近 7 天", "Past 7D"),
      };
    }
    if (rangePreset === "14D") {
      return {
        startDate: formatIsoDate(addDays(today, -13)),
        endDate: end,
        rangeLabel: tr(lang, "近 14 天", "Past 14D"),
      };
    }
    if (rangePreset === "30D") {
      return {
        startDate: formatIsoDate(addDays(today, -29)),
        endDate: end,
        rangeLabel: tr(lang, "近 30 天", "Past 30D"),
      };
    }
    if (rangePreset === "90D") {
      return {
        startDate: formatIsoDate(addDays(today, -89)),
        endDate: end,
        rangeLabel: tr(lang, "近 90 天", "Past 90D"),
      };
    }
    return {
      startDate: customStart <= customEnd ? customStart : customEnd,
      endDate: customStart <= customEnd ? customEnd : customStart,
      rangeLabel: `${customStart.slice(5)} ~ ${customEnd.slice(5)}`,
    };
  }, [rangePreset, customStart, customEnd, today, lang]);

  // Count workouts inside the currently selected analysis window
  const windowWorkoutsCount = useMemo(
    () =>
      snapshot.activities.filter((a) => a.isoDate >= startDate && a.isoDate <= endDate).length,
    [snapshot.activities, startDate, endDate]
  );

  const hasValidKey = Boolean(
    config && (config.provider === "ollama" || config.apiKey.trim().length > 0)
  );

  useEffect(() => {
    if (scrollRef.current) {
      scrollRef.current.scrollTop = scrollRef.current.scrollHeight;
    }
  }, [activeSession?.messages.length, liveTraceSteps.length, isRunning]);

  const presets: Array<{
    id: AgentPresetKind;
    title: string;
    desc: string;
    prompt: string;
    icon: React.ComponentType<{ className?: string; style?: React.CSSProperties }>;
  }> = [
    {
      id: "health_check",
      title: tr(lang, "综合健康与训练状态", "Health & Training Check"),
      desc: tr(
        lang,
        "结合准备度、HRV、睡眠结构、压力与急慢性负荷，评估当前恢复与过载边界。",
        "Assess readiness, HRV, sleep, stress, and ACWR load balance."
      ),
      prompt: tr(
        lang,
        `请全面分析我在 ${startDate} 至 ${endDate}（${rangeLabel}）的身体恢复、睡眠 HRV、静息心率、日间压力与训练负荷平衡状态，指出最值得关注的亮点和风险点，并给出 3 条具体可执行的调整建议。`,
        `Analyze my recovery, sleep, HRV, resting HR, stress, and training load from ${startDate} to ${endDate} (${rangeLabel}), highlighting key wins, risks, and 3 concrete recommendations.`
      ),
      icon: Activity,
    },
    {
      id: "training_plan",
      title: tr(lang, "定制下周训练计划", "Build Next 7-Day Plan"),
      desc: tr(
        lang,
        "基于近期力量肌群分布、有氧缺口与准备度，生成可一键排入本机日历的 7 天课表。",
        "Generate an actionable 7-day plan based on recent muscle load & aerobic gaps."
      ),
      prompt: tr(
        lang,
        `请先查看我在 ${startDate} 至 ${endDate} 的训练负荷、肌群刺激平衡和未来 7 天日历空位，为我定制一份从明天开始的 7 天科学训练计划（兼顾有氧耐力、力量上下肢平衡与恢复日），并附上可导入日历的结构化课表。`,
        `Inspect my workouts, muscle balance, and upcoming 7-day calendar from ${startDate} to ${endDate}, then design a balanced 7-day training plan with a structured schedule block.`
      ),
      icon: Calendar,
    },
    {
      id: "period_compare",
      title: tr(lang, "阶段性对比分析", "Period-over-Period Delta"),
      desc: tr(
        lang,
        "将所选时间段与上一同等长度周期直接对比，量化心率、HRV、跑量与力量容量变化。",
        "Compare the selected window against the preceding equal window across key metrics."
      ),
      prompt: tr(
        lang,
        `请对比 ${startDate} 至 ${endDate} 与其前一个同等长度周期的阶段性差异，用对比表格量化训练频次、总时长、跑步里程、力量总容量、静息心率、HRV 与恢复状态的变化，并解读趋势原因。`,
        `Compare ${startDate}–${endDate} against the prior equal-length period using a clear delta table covering volume, tonnage, run km, RHR, HRV, and recovery.`
      ),
      icon: GitCompare,
    },
    {
      id: "performance_review",
      title: tr(lang, "运动表现与恢复复盘", "Performance & Recovery Review"),
      desc: tr(
        lang,
        "总结力量总容量、有氧心率区间分布、单次高光训练及连续训练疲劳信号。",
        "Summarize strength volume, HR zone distribution, top workouts, and fatigue signals."
      ),
      prompt: tr(
        lang,
        `请复盘我在 ${startDate} 至 ${endDate}（${rangeLabel}）的整体运动表现：总结各运动类型分布、力量训练容量与肌群覆盖、心率强度区间比例、以及是否存在连续无休或恢复不足的异常日。`,
        `Review my athletic performance from ${startDate} to ${endDate} (${rangeLabel}): sport breakdown, strength tonnage & muscle coverage, HR zone split, and recovery anomalies.`
      ),
      icon: TrendingUp,
    },
  ];

  const handleLaunchPreset = async (preset: (typeof presets)[number]) => {
    if (isRunning) return;
    if (!hasValidKey) {
      onOpenAiSettings();
      onToast(tr(lang, "请先配置 AI API Key 后开始分析", "Configure an AI API key first"));
      return;
    }
    await onRunAnalysis({
      sessionId: null,
      preset: preset.id,
      prompt: preset.prompt,
      startDate,
      endDate,
      rangeLabel,
    });
  };

  const handleSubmitPrompt = async () => {
    const clean = draftPrompt.trim();
    if (!clean || isRunning) return;
    if (!hasValidKey) {
      onOpenAiSettings();
      onToast(tr(lang, "请先配置 AI API Key 后开始分析", "Configure an AI API key first"));
      return;
    }
    setDraftPrompt("");
    await onRunAnalysis({
      sessionId: activeSession?.id ?? null,
      preset: activeSession ? (activeSession.preset as AgentPresetKind) : "custom",
      prompt: clean,
      startDate: activeSession?.startDate || startDate,
      endDate: activeSession?.endDate || endDate,
      rangeLabel: activeSession?.rangeLabel || rangeLabel,
    });
  };

  const applyProposedPlanToCalendar = (plan: AgentProposedWorkout[]) => {
    if (plan.length === 0) return;
    try {
      const existingRaw = localStorage.getItem(LOCAL_PLANS_KEY);
      const cur = existingRaw ? JSON.parse(existingRaw) : {};
      for (const item of plan) {
        if (!/^\d{4}-\d{2}-\d{2}$/.test(item.isoDate)) continue;
        cur[item.isoDate] = {
          workoutId: `ai-${item.isoDate}`,
          title: item.title,
          sport: item.sport,
          durationText: item.durationText,
          summary: `${item.targetIntensity} · ${item.rationale}`,
          stepsSynced: false,
        };
      }
      localStorage.setItem(LOCAL_PLANS_KEY, JSON.stringify(cur));
      onToast(
        tr(
          lang,
          `已将 ${plan.length} 项 AI 建议课表排入本机训练日历`,
          `Scheduled ${plan.length} AI workouts into local calendar`
        )
      );
    } catch (e) {
      onToast(String(e));
    }
  };

  const copyMessage = (msg: AgentMessage) => {
    navigator.clipboard?.writeText(msg.content).then(() => {
      setCopiedId(msg.id);
      setTimeout(() => setCopiedId((c) => (c === msg.id ? null : c)), 1800);
      onToast(tr(lang, "分析报告已复制为 Markdown", "Report copied as Markdown"));
    });
  };

  const focusedAct = focusActivityId
    ? snapshot.activities.find((a) => a.id === focusActivityId)
    : null;

  return (
    <main key="ws-coach" className="flex-1 flex min-h-0 overflow-hidden">
      {/* LEFT PANEL: Storage Status (iCloud / Local) + Saved Analysis History */}
      <section
        className="w-[292px] border-r p-4 flex flex-col gap-3 shrink-0 min-h-0"
        style={{ background: "var(--bg-subpanel)", borderColor: "var(--outline)" }}
      >
        {/* Storage & iCloud Sync Card */}
        <div
          className="p-3 rounded-xl border space-y-2 shrink-0"
          style={{ background: "var(--surface)", borderColor: "var(--outline)" }}
        >
          <div className="flex items-center justify-between gap-2">
            <span className="text-[11.5px] font-semibold flex items-center gap-1.5" style={{ color: "var(--text-main)" }}>
              {storageStatus?.activeBackend === "icloud" ? (
                <Cloud className="w-3.5 h-3.5 shrink-0" style={{ color: "var(--secondary)" }} />
              ) : (
                <HardDrive className="w-3.5 h-3.5 shrink-0" style={{ color: "var(--text-sub)" }} />
              )}
              {storageStatus?.activeBackend === "icloud"
                ? tr(lang, "iCloud Drive 已绑定", "iCloud Drive Active")
                : tr(lang, "仅本机存储", "Local Storage Only")}
            </span>
            <span
              className="mono text-[10px] px-1.5 py-0.5 rounded"
              style={{
                background:
                  storageStatus?.activeBackend === "icloud"
                    ? "rgba(61,214,156,0.14)"
                    : "var(--surface-hi)",
                color:
                  storageStatus?.activeBackend === "icloud"
                    ? "var(--secondary)"
                    : "var(--text-sub)",
              }}
            >
              {sessions.length} {tr(lang, "份记录", "saved")}
            </span>
          </div>

          <div className="text-[10.5px] leading-relaxed" style={{ color: "var(--text-muted)" }}>
            {storageStatus?.activeBackend === "icloud"
              ? tr(
                  lang,
                  "分析过程 JSON 与 Markdown 报告自动同步至 iCloud Drive，API Key 仅存本机。",
                  "Trace JSON & Markdown reports sync to iCloud Drive; API key stays local only."
                )
              : tr(
                  lang,
                  "分析过程与报告完全保存在本机目录，未检测到 iCloud 或已切为仅本机模式。",
                  "All traces and reports stay strictly local on this Mac."
                )}
          </div>

          <div className="grid grid-cols-2 gap-1.5 pt-0.5">
            <button
              type="button"
              onClick={onOpenStorageFolder}
              className="px-2 py-1.5 rounded-lg border text-[11px] font-medium flex items-center justify-center gap-1.5 cursor-pointer carbon-press"
              style={{ background: "var(--bg-subpanel)", borderColor: "var(--outline)", color: "var(--text-sub)" }}
            >
              <FolderOpen className="w-3 h-3" />
              <span>{tr(lang, "打开目录", "Open Folder")}</span>
            </button>
            <button
              type="button"
              onClick={onOpenAiSettings}
              className="px-2 py-1.5 rounded-lg border text-[11px] font-medium flex items-center justify-center gap-1.5 cursor-pointer carbon-press"
              style={{ background: "var(--bg-subpanel)", borderColor: "var(--outline)", color: "var(--text-sub)" }}
            >
              <KeyRound className="w-3 h-3" />
              <span>{tr(lang, "配置 Key", "API Key")}</span>
            </button>
          </div>
        </div>

        {/* New Session Button */}
        <button
          type="button"
          onClick={onNewSession}
          className="w-full py-2 px-3 rounded-xl border text-[12.5px] font-semibold flex items-center justify-center gap-1.5 cursor-pointer carbon-press shrink-0"
          style={{
            background: activeSessionId === null ? "rgba(255, 85, 65, 0.13)" : "var(--surface)",
            borderColor: activeSessionId === null ? "rgba(255, 85, 65, 0.46)" : "var(--outline)",
            color: activeSessionId === null ? "var(--primary)" : "var(--text-main)",
          }}
        >
          <Plus className="w-3.5 h-3.5" />
          <span>{tr(lang, "新建 AI 分析", "New AI Analysis")}</span>
        </button>

        {/* Saved Sessions List */}
        <div className="flex items-center justify-between px-1 shrink-0">
          <span className="text-[10.5px] font-semibold uppercase tracking-wider" style={{ color: "var(--text-muted)" }}>
            {tr(lang, "历史分析与过程归档", "SAVED SESSIONS")}
          </span>
        </div>

        <div className="flex-1 min-h-0 overflow-y-auto space-y-1.5 pr-0.5">
          {sessions.length === 0 ? (
            <div
              className="p-4 rounded-xl border border-dashed text-center text-[11.5px]"
              style={{ borderColor: "var(--outline)", color: "var(--text-muted)" }}
            >
              {tr(lang, "暂无保存的分析记录，点击右侧场景卡片即可开始。", "No saved analyses yet.")}
            </div>
          ) : (
            sessions.map((sess) => {
              const selected = sess.id === activeSessionId;
              const assistantTurns = sess.messages.filter((m) => m.role === "assistant");
              const totalSteps = assistantTurns.reduce((acc, m) => acc + (m.traceSteps?.length || 0), 0);
              return (
                <div
                  key={sess.id}
                  onClick={() => onSelectSession(sess.id)}
                  className="group p-2.5 rounded-xl border cursor-pointer carbon-press"
                  style={{
                    background: selected ? "var(--surface)" : "transparent",
                    borderColor: selected ? "var(--outline-hover)" : "var(--outline-soft)",
                  }}
                >
                  <div className="flex items-start justify-between gap-1.5">
                    <div className="text-[12.5px] font-semibold truncate" style={{ color: "var(--text-main)" }}>
                      {sess.title}
                    </div>
                    <button
                      type="button"
                      onClick={(e) => {
                        e.stopPropagation();
                        void onDeleteSession(sess.id);
                      }}
                      title={tr(lang, "删除此记录", "Delete session")}
                      className="opacity-0 group-hover:opacity-80 hover:!opacity-100 p-0.5 rounded cursor-pointer shrink-0"
                      style={{ color: "var(--text-muted)" }}
                    >
                      <Trash2 className="w-3 h-3" />
                    </button>
                  </div>
                  <div className="flex items-center justify-between text-[10px] mono mt-1.5" style={{ color: "var(--text-muted)" }}>
                    <span className="truncate">
                      {sess.rangeLabel} · {totalSteps}{tr(lang, "步", "st")}
                    </span>
                    <span
                      className="px-1.5 py-0.2 rounded shrink-0"
                      style={{
                        background:
                          sess.storageBackend === "icloud"
                            ? "rgba(61,214,156,0.12)"
                            : "var(--surface-hi)",
                        color:
                          sess.storageBackend === "icloud" ? "var(--secondary)" : "var(--text-muted)",
                      }}
                    >
                      {sess.storageBackend === "icloud" ? "iCloud" : tr(lang, "本机", "Local")}
                    </span>
                  </div>
                </div>
              );
            })
          )}
        </div>
      </section>

      {/* RIGHT WORKBENCH: Time Range Selector + Live Agent Stream / Presets + Follow-up Input */}
      <section className={`flex-1 min-w-0 h-full min-h-0 flex flex-col overflow-hidden ${padClass}`}>
        {/* Top Control Bar: Date Range & Model Status */}
        <div
          className="carbon-card px-4 py-2.5 flex items-center justify-between gap-3 flex-wrap shrink-0"
        >
          <div className="flex items-center gap-2 flex-wrap">
            <span className="text-[11.5px] font-medium" style={{ color: "var(--text-muted)" }}>
              {tr(lang, "分析区间", "Window")}
            </span>
            <div
              className="inline-flex items-center gap-0.5 p-0.5 rounded-lg border"
              style={{ background: "var(--bg-subpanel)", borderColor: "var(--outline)" }}
            >
              {(
                [
                  ["7D", tr(lang, "7天", "7D")],
                  ["14D", tr(lang, "14天", "14D")],
                  ["30D", tr(lang, "30天", "30D")],
                  ["90D", tr(lang, "90天", "90D")],
                  ["custom", tr(lang, "自定义", "Custom")],
                ] as const
              ).map(([k, lbl]) => {
                const active = rangePreset === k;
                return (
                  <button
                    key={k}
                    type="button"
                    onClick={() => setRangePreset(k)}
                    className="px-2.5 py-1 rounded-md text-[11.5px] mono font-semibold cursor-pointer carbon-press"
                    style={{
                      background: active ? "rgba(255, 85, 65, 0.14)" : "transparent",
                      color: active ? "var(--primary)" : "var(--text-sub)",
                    }}
                  >
                    {lbl}
                  </button>
                );
              })}
            </div>

            {rangePreset === "custom" ? (
              <div className="flex items-center gap-1.5 text-[11.5px] mono">
                <input
                  type="date"
                  value={customStart}
                  onChange={(e) => setCustomStart(e.target.value)}
                  className="px-2 py-1 rounded-lg border text-[11px] mono"
                  style={{ background: "var(--bg-subpanel)", borderColor: "var(--outline)", color: "var(--text-main)" }}
                />
                <span style={{ color: "var(--text-muted)" }}>→</span>
                <input
                  type="date"
                  value={customEnd}
                  onChange={(e) => setCustomEnd(e.target.value)}
                  className="px-2 py-1 rounded-lg border text-[11px] mono"
                  style={{ background: "var(--bg-subpanel)", borderColor: "var(--outline)", color: "var(--text-main)" }}
                />
              </div>
            ) : (
              <span className="mono text-[11px]" style={{ color: "var(--text-muted)" }}>
                {startDate} ~ {endDate} · {windowWorkoutsCount} {tr(lang, "次训练", "sessions")}
              </span>
            )}
          </div>

          <button
            type="button"
            onClick={onOpenAiSettings}
            className="px-2.5 py-1 rounded-lg border text-[11px] mono flex items-center gap-1.5 cursor-pointer carbon-press"
            style={{
              background: "var(--bg-subpanel)",
              borderColor: hasValidKey ? "var(--outline)" : "rgba(224,161,80,0.45)",
              color: hasValidKey ? "var(--text-sub)" : "var(--tertiary)",
            }}
          >
            <span
              className="w-1.5 h-1.5 rounded-full"
              style={{ background: hasValidKey ? "var(--secondary)" : "var(--tertiary)" }}
            />
            <span>
              {hasValidKey && config
                ? `${config.provider} · ${config.model}`
                : tr(lang, "未配置 API Key · 点击设置", "Set API Key")}
            </span>
          </button>
        </div>

        {/* Main Scroll Stage */}
        <div ref={scrollRef} className="flex-1 min-h-0 overflow-y-auto pr-1 space-y-4">
          {!activeSession && !isRunning ? (
            <div className={`max-w-[880px] mx-auto pt-4 pb-6 space-y-5 ${enterCls}`}>
              {/* Hero Summary */}
              <div className="space-y-1.5">
                <div className="flex items-center gap-2">
                  <span
                    className="w-7 h-7 rounded-lg flex items-center justify-center border"
                    style={{ background: "rgba(255, 85, 65, 0.12)", borderColor: "rgba(255, 85, 65, 0.36)", color: "var(--primary)" }}
                  >
                    <Bot className="w-4 h-4" />
                  </span>
                  <h2 className="text-[18px] font-semibold tracking-tight">
                    {tr(lang, "CarbonTrack 轻量运动科学 Agent", "CarbonTrack Biometric AI Coach")}
                  </h2>
                </div>
                <p className="text-[12.5px] leading-relaxed" style={{ color: "var(--text-sub)" }}>
                  {tr(
                    lang,
                    "自动调用本地佳明遥测工具取证（生理指标、训练明细、肌群负荷、阶段对比与日历空位），全流程过程与结论持久化至本机 / iCloud Drive。",
                    "Autonomously queries local Garmin telemetry tools and stores every trace & report locally or in iCloud Drive."
                  )}
                </p>
              </div>

              {/* Context Preview Bar */}
              <div
                className="px-4 py-2.5 rounded-xl border flex items-center justify-between gap-3 flex-wrap text-[11.5px] mono"
                style={{ background: "var(--surface)", borderColor: "var(--outline)" }}
              >
                <div className="flex items-center gap-3 flex-wrap" style={{ color: "var(--text-sub)" }}>
                  <span>
                    {tr(lang, "区间", "Window")}{" "}
                    <strong style={{ color: "var(--text-main)" }}>{rangeLabel}</strong>
                  </span>
                  <span>·</span>
                  <span>
                    {tr(lang, "训练", "Workouts")}{" "}
                    <strong style={{ color: "var(--text-main)" }}>{windowWorkoutsCount}</strong>
                  </span>
                  <span>·</span>
                  <span>
                    {tr(lang, "准备度", "Readiness")}{" "}
                    <strong style={{ color: "var(--text-main)" }}>
                      {snapshot.readiness.hasScore === false ? "--" : snapshot.readiness.score}
                    </strong>
                  </span>
                  <span>·</span>
                  <span>
                    ACWR{" "}
                    <strong style={{ color: "var(--text-main)" }}>
                      {snapshot.trainingStatus.acwr.toFixed(2)}
                    </strong>
                  </span>
                  <span>·</span>
                  <span>
                    HRV{" "}
                    <strong style={{ color: "var(--secondary)" }}>
                      {snapshot.hrv.lastNightAvgMs} ms
                    </strong>
                  </span>
                </div>
                {focusedAct && (
                  <span className="text-[11px]" style={{ color: "var(--primary)" }}>
                    {tr(lang, "焦点活动：", "Focus: ")}
                    {localizeText(focusedAct.title, lang)}
                  </span>
                )}
              </div>

              {/* API Key Setup Notice if missing */}
              {!hasValidKey && (
                <div
                  className="p-3.5 rounded-xl border flex items-center justify-between gap-3"
                  style={{
                    background: "rgba(224,161,80,0.08)",
                    borderColor: "rgba(224,161,80,0.34)",
                  }}
                >
                  <div className="space-y-0.5 min-w-0">
                    <div className="text-[12.5px] font-semibold" style={{ color: "var(--text-main)" }}>
                      {tr(lang, "接入你的 API Key 即可启动本地 Agent", "Connect Your API Key to Start")}
                    </div>
                    <div className="text-[11.5px]" style={{ color: "var(--text-sub)" }}>
                      {tr(
                        lang,
                        "支持 DeepSeek、OpenAI、Claude、Gemini、本地 Ollama 及任意 OpenAI 兼容接口；Key 仅存本机加密目录，不会同步到 iCloud。",
                        "Supports DeepSeek, OpenAI, Claude, Gemini, Ollama, or any OpenAI-compatible endpoint. Keys stay strictly local."
                      )}
                    </div>
                  </div>
                  <button
                    type="button"
                    onClick={onOpenAiSettings}
                    className="px-3.5 py-2 rounded-xl text-[12px] font-semibold shrink-0 cursor-pointer carbon-press"
                    style={{ background: "var(--primary)", color: "var(--on-primary)" }}
                  >
                    {tr(lang, "配置 API Key", "Configure Key")}
                  </button>
                </div>
              )}

              {/* 2x2 Quick-Launch Preset Cards */}
              <div className="grid grid-cols-2 gap-3.5">
                {presets.map((pr) => {
                  const Icon = pr.icon;
                  return (
                    <button
                      key={pr.id}
                      type="button"
                      onClick={() => handleLaunchPreset(pr)}
                      className={`carbon-card carbon-card-interactive ${cardPad} text-left flex flex-col justify-between gap-3 cursor-pointer`}
                    >
                      <div className="flex items-start justify-between gap-2">
                        <div className="flex items-center gap-2">
                          <Icon className="w-4 h-4 shrink-0" style={{ color: "var(--primary)" }} />
                          <span className="font-semibold text-[14px]" style={{ color: "var(--text-main)" }}>
                            {pr.title}
                          </span>
                        </div>
                        <ArrowRight className="w-3.5 h-3.5 shrink-0 opacity-50" />
                      </div>
                      <p className="text-[12px] leading-relaxed" style={{ color: "var(--text-sub)" }}>
                        {pr.desc}
                      </p>
                      <div className="mono text-[10.5px]" style={{ color: "var(--text-muted)" }}>
                        {tr(lang, `点击立即基于 ${rangeLabel} 数据取证分析 →`, `Run on ${rangeLabel} data →`)}
                      </div>
                    </button>
                  );
                })}
              </div>
            </div>
          ) : (
            <div className="max-w-[920px] mx-auto space-y-4 pb-4">
              {activeSession?.messages.map((msg) => (
                <div key={msg.id} className="space-y-2">
                  {msg.role === "user" ? (
                    <div className="flex justify-end">
                      <div
                        className="max-w-[78%] px-4 py-2.5 rounded-2xl border text-[13px] leading-relaxed select-text"
                        style={{
                          background: "var(--surface-hi)",
                          borderColor: "var(--outline)",
                          color: "var(--text-main)",
                        }}
                      >
                        {msg.content}
                      </div>
                    </div>
                  ) : (
                    <div className={`carbon-card ${cardPad} space-y-3`}>
                      {/* Collapsible Persisted Process Trace */}
                      <AgentTraceAccordion
                        steps={msg.traceSteps || []}
                        isLive={false}
                        lang={lang}
                      />

                      {/* Clean Markdown Analysis Body */}
                      <CoachMarkdownView content={msg.content} />

                      {/* Structured Proposed Training Plan Cards with 1-Click Calendar Schedule */}
                      {msg.proposedPlan && msg.proposedPlan.length > 0 && (
                        <div
                          className="mt-3 pt-3 border-t space-y-2.5"
                          style={{ borderColor: "var(--outline-soft)" }}
                        >
                          <div className="flex items-center justify-between gap-2 flex-wrap">
                            <span className="text-[12.5px] font-semibold flex items-center gap-1.5">
                              <Calendar className="w-3.5 h-3.5" style={{ color: "var(--secondary)" }} />
                              {tr(lang, `AI 建议训练排程（${msg.proposedPlan.length} 项）`, `Proposed Schedule (${msg.proposedPlan.length})`)}
                            </span>
                            <div className="flex items-center gap-2">
                              <button
                                type="button"
                                onClick={() => applyProposedPlanToCalendar(msg.proposedPlan)}
                                className="px-3 py-1 rounded-lg text-[11.5px] font-semibold cursor-pointer carbon-press"
                                style={{ background: "var(--primary)", color: "var(--on-primary)" }}
                              >
                                {tr(lang, "一键排入本机日历", "Apply to Local Calendar")}
                              </button>
                              <button
                                type="button"
                                onClick={onJumpToCalendar}
                                className="px-2.5 py-1 rounded-lg border text-[11.5px] font-medium cursor-pointer carbon-press"
                                style={{ background: "var(--bg-subpanel)", borderColor: "var(--outline)", color: "var(--text-sub)" }}
                              >
                                {tr(lang, "查看日历 >", "Calendar >")}
                              </button>
                            </div>
                          </div>

                          <div className="grid grid-cols-2 gap-2">
                            {msg.proposedPlan.map((wk, wi) => (
                              <div
                                key={`${wk.isoDate}-${wi}`}
                                className="p-2.5 rounded-xl border space-y-1"
                                style={{ background: "var(--bg-subpanel)", borderColor: "var(--outline-soft)" }}
                              >
                                <div className="flex items-center justify-between gap-2 text-[11.5px]">
                                  <span className="mono font-semibold" style={{ color: "var(--secondary)" }}>
                                    {wk.isoDate}
                                  </span>
                                  <span className="mono text-[10.5px]" style={{ color: "var(--text-muted)" }}>
                                    {wk.sport} · {wk.durationText}
                                  </span>
                                </div>
                                <div className="text-[12.5px] font-semibold" style={{ color: "var(--text-main)" }}>
                                  {wk.title}
                                </div>
                                <div className="text-[11px]" style={{ color: "var(--text-sub)" }}>
                                  {wk.targetIntensity} · {wk.rationale}
                                </div>
                              </div>
                            ))}
                          </div>
                        </div>
                      )}

                      {/* Footer Metadata & Copy/Storage Actions */}
                      <div
                        className="pt-2.5 border-t flex items-center justify-between gap-2 flex-wrap text-[10.5px] mono"
                        style={{ borderColor: "var(--outline-soft)", color: "var(--text-muted)" }}
                      >
                        <span>
                          {msg.providerModel || "AI Coach"}
                          {msg.durationMs ? ` · ${(msg.durationMs / 1000).toFixed(1)}s` : ""}
                          {" · "}
                          {activeSession.storageBackend === "icloud"
                            ? tr(lang, "已同步至 iCloud Drive", "Synced to iCloud Drive")
                            : tr(lang, "已存本机", "Saved locally")}
                        </span>
                        <div className="flex items-center gap-2.5">
                          <button
                            type="button"
                            onClick={() => copyMessage(msg)}
                            className="flex items-center gap-1 cursor-pointer hover:underline"
                            style={{ color: "var(--text-sub)" }}
                          >
                            {copiedId === msg.id ? <Check className="w-3 h-3" style={{ color: "var(--secondary)" }} /> : <Copy className="w-3 h-3" />}
                            <span>{tr(lang, "复制 Markdown", "Copy MD")}</span>
                          </button>
                          <button
                            type="button"
                            onClick={onOpenStorageFolder}
                            className="flex items-center gap-1 cursor-pointer hover:underline"
                            style={{ color: "var(--text-sub)" }}
                          >
                            <FolderOpen className="w-3 h-3" />
                            <span>{tr(lang, "查看本地/iCloud文件", "Reveal File")}</span>
                          </button>
                        </div>
                      </div>
                    </div>
                  )}
                </div>
              ))}

              {/* Live In-Progress Trace Card */}
              {isRunning && (
                <div className={`carbon-card ${cardPad} space-y-2.5`}>
                  <AgentTraceAccordion
                    steps={
                      liveTraceSteps.length > 0
                        ? liveTraceSteps
                        : [
                            {
                              id: "boot",
                              kind: "tool_call",
                              title: tr(lang, "启动轻量 Agent 并连接推理模型", "Booting local agent & model"),
                              argsSummary: `${startDate} ~ ${endDate}`,
                              outputSummary: tr(lang, "等待模型调度本地数据工具…", "Waiting for tool dispatch…"),
                              durationMs: 0,
                              status: "running",
                              timestampIso: new Date().toISOString(),
                            },
                          ]
                    }
                    isLive={true}
                    lang={lang}
                  />
                  <div className="flex items-center justify-between text-[11.5px]" style={{ color: "var(--text-sub)" }}>
                    <span className="flex items-center gap-2">
                      <Loader2 className="w-3.5 h-3.5 animate-spin" style={{ color: "var(--secondary)" }} />
                      {tr(lang, "AI 教练正在基于真实佳明数据生成分析结论…", "Synthesizing grounded telemetry analysis…")}
                    </span>
                    <button
                      type="button"
                      onClick={onCancelRun}
                      className="px-2.5 py-1 rounded-lg border text-[11px] flex items-center gap-1 cursor-pointer carbon-press"
                      style={{ background: "var(--surface-hi)", borderColor: "var(--outline)", color: "var(--primary)" }}
                    >
                      <Square className="w-2.5 h-2.5 fill-current" />
                      <span>{tr(lang, "停止", "Stop")}</span>
                    </button>
                  </div>
                </div>
              )}
            </div>
          )}
        </div>

        {/* Bottom Interactive Composer */}
        <div
          className="carbon-card px-3 py-2 flex items-center gap-2.5 shrink-0"
        >
          <Sparkles className="w-4 h-4 shrink-0 ml-1" style={{ color: "var(--secondary)" }} />
          <input
            type="text"
            value={draftPrompt}
            onChange={(e) => setDraftPrompt(e.target.value)}
            onKeyDown={(e) => {
              if (e.key === "Enter" && !e.shiftKey) {
                e.preventDefault();
                void handleSubmitPrompt();
              }
            }}
            placeholder={
              activeSession
                ? tr(lang, "基于当前分析继续追问（如：把周三改成低强度爬楼，重新评估负荷）…", "Ask a follow-up question…")
                : tr(lang, `针对 ${rangeLabel} 数据向 AI 教练提问，或点击上方快捷卡片…`, `Ask AI Coach about ${rangeLabel}…`)
            }
            disabled={isRunning}
            className="flex-1 bg-transparent text-[13px] outline-none py-1"
            style={{ color: "var(--text-main)" }}
          />
          {isRunning ? (
            <button
              type="button"
              onClick={onCancelRun}
              className="px-3.5 py-1.5 rounded-xl text-[12px] font-semibold flex items-center gap-1.5 cursor-pointer carbon-press shrink-0"
              style={{ background: "var(--surface-hi)", color: "var(--primary)" }}
            >
              <Square className="w-3 h-3 fill-current" />
              <span>{tr(lang, "停止", "Stop")}</span>
            </button>
          ) : (
            <button
              type="button"
              onClick={handleSubmitPrompt}
              disabled={!draftPrompt.trim()}
              className="px-3.5 py-1.5 rounded-xl text-[12px] font-semibold flex items-center gap-1.5 cursor-pointer carbon-press shrink-0 disabled:opacity-45"
              style={{ background: "var(--primary)", color: "var(--on-primary)" }}
            >
              <Send className="w-3 h-3" />
              <span>{tr(lang, "AI 分析", "Analyze")}</span>
            </button>
          )}
        </div>
      </section>
    </main>
  );
}
