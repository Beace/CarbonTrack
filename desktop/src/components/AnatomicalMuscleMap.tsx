import React, { useState } from "react";
import { MuscleActivation, MuscleGroupKind, ResolvedLanguage } from "../types";
import { muscleGroupLabel, tr } from "../i18n";

type Seg =
  | { kind: "L"; x: number; y: number }
  | { kind: "Q"; x: number; y: number; cx: number; cy: number }
  | { kind: "C"; x: number; y: number; c1x: number; c1y: number; c2x: number; c2y: number };

interface SubSpec {
  group?: MuscleGroupKind;
  synergist?: MuscleGroupKind;
  scale?: number;
  start: [number, number];
  segs: Seg[];
}

const L = (x: number, y: number): Seg => ({ kind: "L", x, y });
const Q = (x: number, y: number, cx: number, cy: number): Seg => ({ kind: "Q", x, y, cx, cy });
const C = (
  x: number,
  y: number,
  c1x: number,
  c1y: number,
  c2x: number,
  c2y: number
): Seg => ({ kind: "C", x, y, c1x, c1y, c2x, c2y });

// Exact 1:1 port of CarbonTrack iOS `MuscleHeatmapView.swift` 60-belly cubic-Bezier anatomy
const FULL_BODY_HALF: Seg[] = [
  C(9.8, 17.5, 6.8, 7.0, 10.0, 11.5),
  C(9.4, 24.2, 11.2, 18.8, 11.0, 23.4),
  C(5.2, 33.4, 8.8, 28.8, 6.8, 32.0),
  C(7.2, 39.2, 5.4, 35.8, 6.0, 37.8),
  C(21.5, 44.2, 11.2, 41.2, 16.5, 43.0),
  C(34.6, 58.0, 29.8, 45.2, 35.2, 50.5),
  C(33.6, 91.5, 35.2, 69.5, 35.0, 82.0),
  C(36.2, 120.5, 36.2, 97.5, 37.2, 109.0),
  C(37.6, 134.8, 38.5, 124.5, 39.2, 131.0),
  C(33.2, 128.0, 35.4, 137.2, 33.2, 133.5),
  C(31.8, 121.0, 31.0, 128.2, 30.5, 124.2),
  C(27.4, 92.8, 30.0, 112.5, 28.2, 101.0),
  C(22.6, 63.8, 25.4, 83.0, 24.4, 71.5),
  C(18.6, 99.0, 22.0, 74.5, 19.2, 87.5),
  C(24.0, 136.0, 21.0, 107.0, 24.4, 119.5),
  C(19.2, 174.5, 23.6, 151.5, 20.8, 166.0),
  C(15.6, 217.5, 21.6, 185.0, 20.4, 202.0),
  C(18.2, 231.2, 17.5, 222.5, 20.4, 228.8),
  C(7.2, 229.2, 14.2, 232.8, 8.6, 232.0),
  C(7.6, 211.0, 7.4, 223.8, 8.2, 217.5),
  C(6.8, 174.5, 5.0, 198.5, 5.6, 183.5),
  C(1.5, 123.0, 5.0, 161.5, 3.0, 141.5),
  L(0, 122.2),
];

const ANTERIOR_SPECS: SubSpec[] = [
  { synergist: "shoulders", start: [6.8, 39.5], segs: [C(19.8, 44.2, 10.8, 41.2, 15.6, 42.8), L(12.2, 45.6), Q(6.8, 39.5, 8.5, 43.2)] },
  { group: "shoulders", start: [19.2, 44.6], segs: [C(34.0, 58.2, 27.6, 44.8, 34.5, 50.0), C(28.4, 67.8, 33.4, 62.6, 31.0, 66.0), C(22.4, 54.0, 25.0, 63.2, 23.6, 58.5), Q(19.2, 44.6, 21.0, 48.5)] },
  { group: "chest", start: [1.6, 46.2], segs: [C(18.8, 45.0, 7.2, 45.5, 13.8, 44.8), C(22.0, 64.5, 21.8, 51.2, 23.2, 58.5), C(1.8, 66.8, 18.8, 70.2, 8.5, 70.0), L(1.6, 46.2)] },
  { group: "biceps", start: [25.0, 63.5], segs: [C(32.8, 89.8, 31.2, 67.5, 34.0, 79.0), Q(28.4, 92.0, 30.8, 92.2), C(25.0, 63.5, 25.6, 85.0, 24.4, 73.5)] },
  { synergist: "biceps", start: [28.4, 93.6], segs: [C(35.4, 119.2, 34.8, 96.2, 36.4, 107.8), L(32.2, 119.8), C(28.4, 93.6, 29.8, 110.5, 27.8, 100.8)] },
  { group: "core", start: [1.6, 69.2], segs: [Q(11.2, 71.2, 6.8, 69.5), Q(10.8, 80.2, 11.4, 75.8), L(1.6, 79.6)] },
  { group: "core", start: [1.6, 81.4], segs: [L(10.6, 82.0), Q(10.0, 91.5, 10.8, 86.8), L(1.6, 91.0)] },
  { group: "core", start: [1.6, 92.8], segs: [L(9.8, 93.4), C(2.4, 110.5, 9.4, 100.8, 6.2, 107.5), L(1.6, 110.5)] },
  { group: "core", scale: 0.78, start: [12.6, 70.6], segs: [Q(20.6, 68.2, 16.8, 70.2), C(17.8, 100.5, 20.6, 78.5, 18.4, 89.5), C(10.8, 106.2, 16.8, 104.2, 13.8, 106.0), C(12.6, 70.6, 11.4, 95.0, 12.4, 82.0)] },
  { group: "quads", start: [11.5, 111.5], segs: [C(15.8, 138.0, 14.8, 118.0, 16.4, 128.0), C(13.2, 166.5, 15.6, 149.0, 14.6, 159.0), C(9.6, 138.0, 10.6, 158.0, 9.4, 148.0), C(11.5, 111.5, 9.8, 126.5, 10.4, 117.5)] },
  { group: "quads", scale: 0.94, start: [16.4, 109.5], segs: [C(23.2, 138.0, 20.8, 115.5, 23.6, 126.5), C(18.2, 168.0, 22.8, 150.5, 20.6, 161.5), C(14.8, 165.5, 16.8, 168.0, 15.6, 167.0), C(16.4, 109.5, 17.4, 147.0, 17.2, 125.0)] },
  { group: "quads", scale: 0.96, start: [8.6, 134.5], segs: [C(11.6, 166.5, 10.2, 144.5, 11.6, 156.5), C(6.4, 168.2, 10.2, 170.2, 7.6, 170.0), C(8.6, 134.5, 4.4, 158.0, 5.4, 143.5)] },
  { group: "quads", scale: 0.72, start: [2.6, 118.0], segs: [Q(10.0, 112.0, 6.2, 113.5), Q(8.4, 133.2, 9.2, 123.5), Q(2.6, 118.0, 4.2, 128.5)] },
  { group: "calves", start: [12.2, 179.5], segs: [C(19.6, 196.0, 16.8, 182.0, 20.0, 188.5), C(14.6, 215.5, 19.2, 204.0, 16.8, 211.0), L(11.6, 214.8), C(12.2, 179.5, 11.4, 202.0, 11.6, 189.0)] },
  { group: "calves", scale: 0.86, start: [7.4, 180.5], segs: [L(10.6, 180.5), C(9.8, 210.5, 10.6, 191.0, 10.4, 202.0), C(7.4, 180.5, 6.0, 201.5, 5.8, 190.0)] },
];

const POSTERIOR_SPECS: SubSpec[] = [
  { group: "back", start: [1.4, 36.8], segs: [C(19.2, 44.5, 7.2, 39.8, 14.0, 42.6), C(11.2, 59.5, 16.8, 49.8, 13.6, 55.2), C(1.4, 78.5, 8.2, 66.2, 4.5, 73.0), L(1.4, 36.8)] },
  { group: "shoulders", start: [19.6, 44.8], segs: [C(34.0, 58.0, 28.0, 45.2, 34.4, 50.2), C(28.4, 65.8, 33.4, 61.8, 31.2, 64.5), C(19.6, 44.8, 23.6, 60.5, 21.0, 52.8)] },
  { group: "back", scale: 0.92, start: [12.6, 58.2], segs: [Q(20.6, 53.5, 16.5, 54.8), Q(22.4, 64.2, 22.2, 59.0), Q(10.6, 66.8, 16.8, 66.5), L(12.6, 58.2)] },
  { group: "back", start: [10.2, 68.2], segs: [Q(22.2, 65.6, 16.5, 67.8), C(18.0, 96.8, 21.6, 76.5, 19.2, 87.5), C(9.8, 95.0, 15.2, 98.0, 12.0, 97.2), C(10.2, 68.2, 8.6, 85.0, 8.8, 75.5)] },
  { group: "back", scale: 0.84, start: [1.5, 79.5], segs: [Q(8.4, 74.5, 5.2, 76.5), C(9.0, 103.5, 8.8, 84.5, 9.2, 94.5), L(1.5, 104.2)] },
  { group: "triceps", start: [28.6, 66.2], segs: [C(33.4, 89.2, 33.4, 70.5, 34.4, 80.5), L(29.8, 90.5), C(28.6, 66.2, 29.8, 81.5, 29.2, 73.5)] },
  { group: "triceps", scale: 0.92, start: [24.4, 64.5], segs: [L(27.8, 66.2), C(28.4, 90.8, 28.4, 74.5, 28.6, 83.0), C(24.4, 64.5, 25.4, 84.0, 24.2, 73.5)] },
  { synergist: "triceps", start: [28.4, 93.6], segs: [C(35.4, 119.2, 34.8, 96.2, 36.4, 107.8), L(32.2, 119.8), C(28.4, 93.6, 29.8, 110.5, 27.8, 100.8)] },
  { group: "glutes", scale: 0.82, start: [10.2, 101.0], segs: [Q(19.2, 102.5, 15.0, 100.2), Q(21.4, 110.5, 20.8, 106.2), Q(10.2, 106.5, 15.8, 107.5)] },
  { group: "glutes", start: [1.6, 106.2], segs: [C(22.4, 113.0, 9.5, 105.5, 18.8, 108.0), C(21.4, 129.0, 23.8, 118.8, 23.4, 125.2), C(1.6, 126.2, 16.2, 132.2, 6.8, 131.0), L(1.6, 106.2)] },
  { group: "hamstrings", start: [3.6, 131.5], segs: [Q(11.6, 132.5, 7.8, 132.5), C(11.2, 170.5, 12.2, 145.5, 12.0, 159.5), Q(6.6, 170.5, 8.8, 172.0), C(3.6, 131.5, 4.8, 158.5, 3.6, 144.5)] },
  { group: "hamstrings", scale: 0.95, start: [12.8, 132.2], segs: [Q(21.8, 130.8, 17.5, 132.2), C(18.0, 170.8, 22.4, 145.5, 20.4, 159.5), Q(12.6, 170.2, 15.2, 172.0), C(12.8, 132.2, 12.8, 158.0, 13.0, 144.5)] },
  { group: "calves", start: [7.2, 177.5], segs: [Q(12.2, 177.8, 9.8, 177.2), C(11.4, 203.5, 12.6, 186.8, 12.4, 196.5), C(6.8, 198.5, 9.2, 204.2, 7.4, 202.0), C(7.2, 177.5, 5.4, 191.5, 5.8, 183.5)] },
  { group: "calves", scale: 0.94, start: [13.2, 177.8], segs: [C(20.0, 193.0, 17.6, 180.5, 20.6, 186.5), C(14.4, 202.8, 19.6, 198.2, 17.2, 202.0), C(13.2, 177.8, 13.0, 195.5, 13.0, 186.0)] },
  { group: "calves", scale: 0.76, start: [8.6, 204.2], segs: [Q(15.6, 203.8, 12.2, 205.0), C(13.4, 218.5, 15.2, 209.5, 14.2, 214.5), L(9.8, 218.5), C(8.6, 204.2, 9.2, 214.0, 8.8, 209.0)] },
];

const CX = 52;

function buildMirroredD(start: [number, number], segs: Seg[], sign: 1 | -1): string {
  const mx = (x: number) => (CX + sign * x).toFixed(2);
  const my = (y: number) => y.toFixed(2);
  const cmds = [`M ${mx(start[0])} ${my(start[1])}`];
  for (const s of segs) {
    if (s.kind === "L") cmds.push(`L ${mx(s.x)} ${my(s.y)}`);
    else if (s.kind === "Q") cmds.push(`Q ${mx(s.cx)} ${my(s.cy)} ${mx(s.x)} ${my(s.y)}`);
    else cmds.push(`C ${mx(s.c1x)} ${my(s.c1y)} ${mx(s.c2x)} ${my(s.c2y)} ${mx(s.x)} ${my(s.y)}`);
  }
  cmds.push("Z");
  return cmds.join(" ");
}

function buildSymmetricChassisD(): string {
  const mx = (x: number, sign: 1 | -1) => (CX + sign * x).toFixed(2);
  const my = (y: number) => y.toFixed(2);
  const start: [number, number] = [0, 7.0];
  const cmds = [`M ${mx(start[0], 1)} ${my(start[1])}`];
  for (const s of FULL_BODY_HALF) {
    if (s.kind === "L") cmds.push(`L ${mx(s.x, 1)} ${my(s.y)}`);
    else if (s.kind === "Q") cmds.push(`Q ${mx(s.cx, 1)} ${my(s.cy)} ${mx(s.x, 1)} ${my(s.y)}`);
    else cmds.push(`C ${mx(s.c1x, 1)} ${my(s.c1y)} ${mx(s.c2x, 1)} ${my(s.c2y)} ${mx(s.x, 1)} ${my(s.y)}`);
  }
  const pts: [number, number][] = [start, ...FULL_BODY_HALF.map((s): [number, number] => [s.x, s.y])];
  for (let i = FULL_BODY_HALF.length - 1; i >= 0; i--) {
    const target = pts[i];
    const s = FULL_BODY_HALF[i];
    if (s.kind === "L") cmds.push(`L ${mx(target[0], -1)} ${my(target[1])}`);
    else if (s.kind === "Q") cmds.push(`Q ${mx(s.cx, -1)} ${my(s.cy)} ${mx(target[0], -1)} ${my(target[1])}`);
    else cmds.push(`C ${mx(s.c2x, -1)} ${my(s.c2y)} ${mx(s.c1x, -1)} ${my(s.c1y)} ${mx(target[0], -1)} ${my(target[1])}`);
  }
  cmds.push("Z");
  return cmds.join(" ");
}

const CHASSIS_D = buildSymmetricChassisD();

function FigureSvg({
  isFront,
  activations,
  focused,
  onSelect,
}: {
  isFront: boolean;
  activations: MuscleActivation[];
  focused: string | null;
  onSelect: (g: string) => void;
}) {
  const specs = isFront ? ANTERIOR_SPECS : POSTERIOR_SPECS;
  const intensityOf = (g?: string) =>
    g ? activations.find((a) => a.group === g)?.intensity ?? 0 : 0;

  return (
    <svg viewBox="0 0 104 240" className="w-full h-full max-h-[296px] select-none">
      <defs>
        <linearGradient id="mBodyBase" x1="0" y1="0" x2="0" y2="1">
          <stop offset="0%" stopColor="#262831" />
          <stop offset="100%" stopColor="#191A21" />
        </linearGradient>
        <linearGradient id="mPrimary" x1="0" y1="0" x2="0" y2="1">
          <stop offset="0%" stopColor="#FF7B67" />
          <stop offset="100%" stopColor="#FF5541" />
        </linearGradient>
        <linearGradient id="mSecondary" x1="0" y1="0" x2="0" y2="1">
          <stop offset="0%" stopColor="#FFD089" />
          <stop offset="100%" stopColor="#FFB95F" />
        </linearGradient>
      </defs>

      <line x1={CX} y1="4" x2={CX} y2="232" stroke="rgba(160,165,180,0.22)" strokeWidth="0.7" strokeDasharray="2 4" />
      {[46, 108, 173].map((yt) => (
        <line key={yt} x1={CX - 42} y1={yt} x2={CX + 42} y2={yt} stroke="rgba(160,165,180,0.14)" strokeWidth="0.6" strokeDasharray="2 5" />
      ))}

      <path d={CHASSIS_D} fill="url(#mBodyBase)" stroke="#3D3F4B" strokeWidth="0.95" />

      {specs.map((spec, idx) => {
        const raw = spec.group
          ? intensityOf(spec.group)
          : spec.synergist
          ? intensityOf(spec.synergist) * 0.42
          : 0;
        const val = raw * (spec.scale ?? 1.0);
        const dimmed = focused !== null && spec.group !== focused;
        const isTarget = focused !== null && spec.group === focused;

        let fill = "#2B2D37";
        let stroke = "#14151B";
        let opacity = 0.9;
        if (val >= 0.56) {
          fill = "url(#mPrimary)";
          stroke = isTarget ? "#FFFFFF" : "#FFA494";
          opacity = dimmed ? 0.3 : 0.96;
        } else if (val > 0.08) {
          fill = "url(#mSecondary)";
          stroke = isTarget ? "#FFFFFF" : "#FFE2B3";
          opacity = dimmed ? 0.25 : 0.88;
        }

        return ([-1, 1] as const).map((sign) => (
          <path
            key={`${idx}-${sign}`}
            d={buildMirroredD(spec.start, spec.segs, sign)}
            fill={fill}
            fillOpacity={opacity}
            stroke={stroke}
            strokeWidth={isTarget ? 1.45 : 0.78}
            className={spec.group ? "cursor-pointer transition-opacity duration-150 hover:opacity-100" : ""}
            onClick={() => spec.group && onSelect(spec.group)}
          />
        ));
      })}
    </svg>
  );
}

export function AnatomicalMuscleHeatmapCard({
  activations,
  totalVolumeKg,
  lang,
  focusedGroup,
  onFocusGroupChange,
}: {
  activations: MuscleActivation[];
  totalVolumeKg: number;
  lang: ResolvedLanguage;
  focusedGroup?: string | null;
  onFocusGroupChange?: (g: string | null) => void;
}) {
  const [internalFocused, setInternalFocused] = useState<string | null>(null);
  const focused = focusedGroup !== undefined ? focusedGroup : internalFocused;
  const setFocused = (next: string | null | ((prev: string | null) => string | null)) => {
    const resolved = typeof next === "function" ? next(focused) : next;
    if (onFocusGroupChange) onFocusGroupChange(resolved);
    else setInternalFocused(resolved);
  };
  const focusedItem = focused ? activations.find((a) => a.group === focused) : null;

  return (
    <div className="carbon-card p-4 flex flex-col justify-between gap-2.5 h-full min-h-0 overflow-hidden">
      <div className="flex items-center justify-between gap-2 shrink-0">
        <div className="font-semibold text-[13.5px] flex items-center gap-2">
          <span>{tr(lang, "目标肌群负荷", "Target Muscle Load")}</span>
        </div>
        <span className="mono text-[11px] font-medium" style={{ color: "var(--text-sub)" }}>
          {focused
            ? `${tr(lang, "已筛选", "Filtered")}: ${muscleGroupLabel(focused, lang)}`
            : tr(lang, `总容量 ${Math.round(totalVolumeKg).toLocaleString()} kg`, `Vol ${Math.round(totalVolumeKg).toLocaleString()} kg`)}
        </span>
      </div>

      <div
        className="relative rounded-xl border p-3 carbon-weave flex-1 min-h-0 flex flex-col justify-center overflow-hidden"
        style={{ background: "var(--bg-subpanel)", borderColor: "var(--outline)" }}
      >
        {focused && (
          <div className="mb-2 px-3 py-1 rounded-full text-xs flex items-center justify-between border shrink-0" style={{ background: "var(--surface-hi)", borderColor: "var(--primary)" }}>
            <span>
              <strong>{muscleGroupLabel(focused, lang)}</strong>
              {focusedItem ? (
                <span className="mono ml-2" style={{ color: "var(--secondary)" }}>
                  {focusedItem.isPrimary ? tr(lang, "主发力", "Primary") : tr(lang, "协同肌", "Secondary")} ·{" "}
                  {tr(lang, `${focusedItem.setsCount}组 · ${focusedItem.repsCount}次`, `${focusedItem.setsCount}s · ${focusedItem.repsCount}r`)}
                </span>
              ) : (
                <span className="ml-2" style={{ color: "var(--text-sub)" }}>
                  {tr(lang, "未直接刺激", "Not targeted")}
                </span>
              )}
            </span>
            <button type="button" onClick={() => setFocused(null)} className="text-xs opacity-75 hover:opacity-100 cursor-pointer">
              ✕
            </button>
          </div>
        )}

        <div className="flex-1 min-h-0 grid grid-cols-2 gap-3 items-center">
          <div className="h-full min-h-0 flex flex-col items-center justify-center">
            <FigureSvg
              isFront={true}
              activations={activations}
              focused={focused}
              onSelect={(g) => setFocused((prev) => (prev === g ? null : g))}
            />
            <span className="mono text-[10.5px] mt-1 tracking-wider shrink-0" style={{ color: "var(--text-sub)" }}>
              {tr(lang, "正面解剖肌群", "ANTERIOR")}
            </span>
          </div>
          <div className="h-full min-h-0 flex flex-col items-center justify-center border-l" style={{ borderColor: "var(--outline-soft)" }}>
            <FigureSvg
              isFront={false}
              activations={activations}
              focused={focused}
              onSelect={(g) => setFocused((prev) => (prev === g ? null : g))}
            />
            <span className="mono text-[10.5px] mt-1 tracking-wider shrink-0" style={{ color: "var(--text-sub)" }}>
              {tr(lang, "背面解剖肌群", "POSTERIOR")}
            </span>
          </div>
        </div>
      </div>

      <div className="space-y-2 shrink-0">
        <div className="flex items-center gap-3 text-[10.5px] whitespace-nowrap" style={{ color: "var(--text-sub)" }}>
          <span className="flex items-center gap-1 shrink-0">
            <span className="w-2 h-2 rounded-xs inline-block" style={{ background: "var(--primary)" }} />
            {tr(lang, "主发力", "Primary")}
          </span>
          <span className="flex items-center gap-1 shrink-0">
            <span className="w-2 h-2 rounded-xs inline-block" style={{ background: "var(--tertiary)" }} />
            {tr(lang, "协同肌", "Secondary")}
          </span>
          <span className="flex items-center gap-1 shrink-0">
            <span className="w-2 h-2 rounded-xs inline-block bg-[#2B2D37]" />
            {tr(lang, "未刺激", "Inactive")}
          </span>
          <span className="ml-auto mono text-[10px] opacity-75 truncate">
            {tr(lang, "点击肌群定位", "Click muscle")}
          </span>
        </div>

        <div className="flex flex-wrap gap-1.5 max-h-[72px] overflow-y-auto pr-1">
          {activations.map((item) => {
            const active = focused === item.group;
            const tint = item.isPrimary ? "var(--primary)" : "var(--tertiary)";
            return (
              <button
                key={item.group}
                type="button"
                onClick={() => setFocused(active ? null : item.group)}
                className="px-2.5 py-1 rounded-full text-xs flex items-center gap-1.5 border cursor-pointer carbon-press"
                style={{
                  background: active ? "rgba(255,85,65,0.16)" : "var(--surface-hi)",
                  borderColor: active ? tint : "var(--outline)",
                }}
              >
                <span className="w-2 h-2 rounded-full" style={{ background: tint }} />
                <span className="font-medium">{muscleGroupLabel(item.group, lang)}</span>
                <span className="mono text-[11px]" style={{ color: "var(--text-sub)" }}>
                  {tr(lang, `${item.setsCount}组·${item.repsCount}次`, `${item.setsCount}s·${item.repsCount}r`)}
                </span>
              </button>
            );
          })}
        </div>
      </div>
    </div>
  );
}
