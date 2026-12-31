import React, { useEffect, useId, useMemo, useRef, useState } from "react";
import { Maximize2 } from "lucide-react";
import { HrvBaselinePoint, ResolvedLanguage, RoutePoint } from "../types";
import { tr } from "../i18n";

interface Point2D {
  x: number;
  y: number;
}

function shouldSkipChartAnimation(): boolean {
  if (typeof document === "undefined") return false;
  if (document.hidden) return true;
  if (document.documentElement.getAttribute("data-motion") === "reduced") return true;
  return false;
}

function useAnimatedGaugeMount(): boolean {
  const [mounted, setMounted] = useState<boolean>(() => shouldSkipChartAnimation());
  useEffect(() => {
    if (mounted) return;
    const timer = setTimeout(() => setMounted(true), 24);
    const raf = requestAnimationFrame(() => setMounted(true));
    return () => {
      clearTimeout(timer);
      cancelAnimationFrame(raf);
    };
  }, [mounted]);
  return mounted;
}

/**
 * Measures actual CSS pixel dimensions via ResizeObserver so SVG `viewBox` maps 1:1 to screen pixels.
 * Eliminates `preserveAspectRatio="none"` font stretching, oversized axis text, and oval distortion.
 */
function useMeasuredSize(fallbackW: number, fallbackH: number) {
  const ref = useRef<HTMLDivElement | null>(null);
  const [size, setSize] = useState<{ w: number; h: number }>({ w: fallbackW, h: fallbackH });

  useEffect(() => {
    const el = ref.current;
    if (!el) return;
    const update = () => {
      const rect = el.getBoundingClientRect();
      const nw = Math.round(rect.width);
      const nh = Math.round(rect.height);
      if (nw > 40 && nh > 30) {
        setSize((prev) => (Math.abs(prev.w - nw) > 1 || Math.abs(prev.h - nh) > 1 ? { w: nw, h: nh } : prev));
      }
    };
    update();
    const ro = new ResizeObserver(() => update());
    ro.observe(el);
    return () => ro.disconnect();
  }, []);

  return { ref, w: size.w, h: size.h };
}

/**
 * Fritsch–Carlson Monotone Cubic Hermite Spline.
 * Produces organic, silky-smooth telemetry curves guaranteed never to overshoot sample extrema.
 */
function computeMonotoneTangents(pts: Point2D[]): number[] {
  const n = pts.length;
  if (n <= 1) return [0];
  const dx: number[] = [];
  const dy: number[] = [];
  const slopes: number[] = [];

  for (let i = 0; i < n - 1; i++) {
    const dxi = Math.max(1e-4, pts[i + 1].x - pts[i].x);
    const dyi = pts[i + 1].y - pts[i].y;
    dx.push(dxi);
    dy.push(dyi);
    slopes.push(dyi / dxi);
  }

  const m: number[] = new Array(n).fill(0);
  m[0] = slopes[0];
  m[n - 1] = slopes[n - 2];
  for (let i = 1; i < n - 1; i++) {
    if (slopes[i - 1] * slopes[i] <= 0) {
      m[i] = 0;
    } else {
      m[i] = (slopes[i - 1] + slopes[i]) * 0.5;
    }
  }

  for (let i = 0; i < n - 1; i++) {
    if (Math.abs(slopes[i]) < 1e-6) {
      m[i] = 0;
      m[i + 1] = 0;
    } else {
      const a = m[i] / slopes[i];
      const b = m[i + 1] / slopes[i];
      const hypot = Math.hypot(a, b);
      if (hypot > 3) {
        const tau = 3 / hypot;
        m[i] = tau * a * slopes[i];
        m[i + 1] = tau * b * slopes[i];
      }
    }
  }
  return m;
}

export function buildMonotoneSplinePath(pts: Point2D[]): string {
  if (pts.length === 0) return "";
  if (pts.length === 1) return `M ${pts[0].x.toFixed(1)} ${pts[0].y.toFixed(1)}`;
  const m = computeMonotoneTangents(pts);
  const cmds: string[] = [`M ${pts[0].x.toFixed(2)} ${pts[0].y.toFixed(2)}`];
  for (let i = 0; i < pts.length - 1; i++) {
    const p0 = pts[i];
    const p1 = pts[i + 1];
    const h = p1.x - p0.x;
    const c1x = p0.x + h / 3;
    const c1y = p0.y + (m[i] * h) / 3;
    const c2x = p1.x - h / 3;
    const c2y = p1.y - (m[i + 1] * h) / 3;
    cmds.push(
      `C ${c1x.toFixed(2)} ${c1y.toFixed(2)}, ${c2x.toFixed(2)} ${c2y.toFixed(2)}, ${p1.x.toFixed(2)} ${p1.y.toFixed(2)}`
    );
  }
  return cmds.join(" ");
}

function buildMonotoneReverseSegments(pts: Point2D[]): string {
  if (pts.length < 2) return "";
  const rev = [...pts].reverse();
  // Tangents on reversed X (decreasing X)
  const n = rev.length;
  const cmds: string[] = [`L ${rev[0].x.toFixed(2)} ${rev[0].y.toFixed(2)}`];
  const fwdTangents = computeMonotoneTangents(pts);
  for (let k = 0; k < n - 1; k++) {
    const origIdx1 = n - 1 - k;
    const origIdx0 = n - 2 - k;
    const pStart = pts[origIdx1];
    const pEnd = pts[origIdx0];
    const h = pStart.x - pEnd.x;
    const c1x = pStart.x - h / 3;
    const c1y = pStart.y - (fwdTangents[origIdx1] * h) / 3;
    const c2x = pEnd.x + h / 3;
    const c2y = pEnd.y + (fwdTangents[origIdx0] * h) / 3;
    cmds.push(
      `C ${c1x.toFixed(2)} ${c1y.toFixed(2)}, ${c2x.toFixed(2)} ${c2y.toFixed(2)}, ${pEnd.x.toFixed(2)} ${pEnd.y.toFixed(2)}`
    );
  }
  return cmds.join(" ");
}

function formatAxisNumber(val: number): string {
  if (Math.abs(val) >= 10000) {
    const k = val / 1000;
    return Number.isInteger(Math.round(k * 10) / 10) && Math.abs(k - Math.round(k)) < 0.05
      ? `${Math.round(k)}k`
      : `${k.toFixed(1)}k`;
  }
  const r = Math.round(val * 100) / 100;
  if (Math.abs(r - Math.round(r)) < 0.04 || Math.abs(r) >= 100) return `${Math.round(r)}`;
  return r.toFixed(1);
}

/**
 * Wilkinson-style Nice-Number Axis Scale: computes clean human interval steps (1, 2, 2.5, 3, 5, 10 × 10^k),
 * respects 0..100 physiological ceilings for `%` / `/100` metrics, anchors near-zero kinematics at 0,
 * and frames physiological series tightly so micro-variations remain vivid.
 */
function computeNiceAxisScale(
  rawMin: number,
  rawMax: number,
  tickCount: number,
  unit: string = ""
): { min: number; max: number; ticks: number[] } {
  const count = Math.max(3, tickCount);
  const segments = count - 1;
  const isBounded100 = unit === "%" || unit === "/100";
  const preferInteger =
    unit === "bpm" ||
    unit === "步" ||
    unit === "steps" ||
    unit === "W" ||
    unit === "spm" ||
    unit === "ms" ||
    unit === "kcal" ||
    unit === "ml" ||
    unit === "分" ||
    unit === "pts" ||
    isBounded100;

  let lo = Number.isFinite(rawMin) ? rawMin : 0;
  let hi = Number.isFinite(rawMax) ? rawMax : lo + 10;
  if (hi < lo) {
    const t = lo;
    lo = hi;
    hi = t;
  }

  const rawSpan = Math.max(preferInteger ? 2 : 0.4, hi - lo);
  const anchorZero =
    lo >= 0 &&
    (unit === "步" ||
      unit === "steps" ||
      unit === "km/h" ||
      lo <= rawSpan * 0.32 ||
      (hi > 0 && lo / hi <= 0.22));

  const targetLo = anchorZero ? 0 : Math.max(0, lo - rawSpan * 0.1);
  const targetHi = isBounded100 && hi <= 100
    ? Math.min(100, hi + rawSpan * 0.12)
    : hi + rawSpan * 0.12;
  const span = Math.max(preferInteger ? segments : 0.4, targetHi - targetLo);

  const roughStep = span / segments;
  const exp = Math.floor(Math.log10(Math.max(1e-6, roughStep)));
  const mag = Math.pow(10, exp);
  const candidates = preferInteger && mag >= 1
    ? [1, 2, 3, 4, 5, 8, 10, 15, 20, 25]
    : [1, 2, 2.5, 5, 10, 20];

  let step = candidates[candidates.length - 1] * mag;
  let niceMin = anchorZero ? 0 : Math.max(0, Math.floor(targetLo / step) * step);
  let niceMax = niceMin + step * segments;

  for (const mult of candidates) {
    const candStep = preferInteger ? Math.max(1, Math.round(mult * mag)) : mult * mag;
    let candMin = anchorZero ? 0 : Math.max(0, Math.floor(targetLo / candStep) * candStep);
    let candMax = candMin + candStep * segments;
    if (isBounded100 && hi <= 100 && candMax > 100) {
      candMax = 100;
      candMin = Math.max(0, 100 - candStep * segments);
    }
    if (candMin <= lo + 1e-6 && candMax >= hi - 1e-6) {
      step = candStep;
      niceMin = candMin;
      niceMax = candMax;
      break;
    }
  }

  const ticks = Array.from({ length: count }, (_, k) => niceMax - k * ((niceMax - niceMin) / segments));
  return { min: niceMin, max: Math.max(niceMin + 1e-3, niceMax), ticks };
}

/**
 * Selects up to `maxDots` prominent keypoint indices along a high-granularity waveform (`60..600` pts),
 * guaranteeing Start (0), End (N-1), Global Peak, Global Min, and evenly spaced local extrema
 * so the curve renders at 100% raw resolution while every plotted `<circle>` dot fits a crisp value label.
 */
function selectKeypointIndices(values: number[], maxDots: number): number[] {
  const n = values.length;
  if (n <= maxDots) {
    return Array.from({ length: n }, (_, i) => i);
  }
  const target = Math.max(6, maxDots);
  const minGap = Math.max(2, Math.floor(n / (target * 1.55)));

  let globalMinIdx = 0;
  let globalMaxIdx = 0;
  let sum = 0;
  for (let i = 0; i < n; i++) {
    sum += values[i];
    if (values[i] < values[globalMinIdx]) globalMinIdx = i;
    if (values[i] > values[globalMaxIdx]) globalMaxIdx = i;
  }
  const mean = sum / n;

  const chosen: number[] = [0, n - 1];
  const globalMaxVal = values[globalMaxIdx];
  const tryInsert = (idx: number, allowZero = false) => {
    if (idx < 0 || idx >= n) return false;
    if (!allowZero && globalMaxVal > 1 && values[idx] <= 0.05 && idx !== 0 && idx !== n - 1) {
      return false;
    }
    if (chosen.some((c) => Math.abs(c - idx) < minGap && idx !== 0 && idx !== n - 1)) {
      return false;
    }
    if (!chosen.includes(idx)) chosen.push(idx);
    return true;
  };

  tryInsert(globalMaxIdx, true);
  if (values[globalMinIdx] > 0.05 || globalMaxVal <= 1) {
    tryInsert(globalMinIdx, true);
  }

  const buckets = Math.max(4, target - 2);
  let preferPeak = values[0] <= mean;
  for (let b = 0; b < buckets && chosen.length < target; b++) {
    const s = Math.max(1, Math.floor((b * (n - 2)) / buckets) + 1);
    const e = Math.min(n - 1, Math.floor(((b + 1) * (n - 2)) / buckets) + 1);
    if (e <= s) continue;

    let minI = s;
    let maxI = s;
    for (let i = s + 1; i < e; i++) {
      if (values[i] < values[minI]) minI = i;
      if (values[i] > values[maxI]) maxI = i;
    }
    const peakDev = Math.abs(values[maxI] - mean);
    const valleyDev = Math.abs(values[minI] - mean);
    const firstChoice =
      peakDev > valleyDev * 1.25
        ? maxI
        : valleyDev > peakDev * 1.25
        ? minI
        : preferPeak
        ? maxI
        : minI;
    const secondChoice = firstChoice === maxI ? minI : maxI;

    if (tryInsert(firstChoice)) {
      preferPeak = firstChoice !== maxI;
    } else if (tryInsert(secondChoice)) {
      preferPeak = secondChoice !== maxI;
    } else {
      const mid = Math.round((s + e - 1) * 0.5);
      tryInsert(mid);
    }
  }

  return chosen.sort((a, b) => a - b);
}

/**
 * Formats the exact numeric reading for a plotted curve dot (preserves full integer precision or 1 decimal).
 */
export function formatExactPointValue(val: number): string {
  const rounded = Math.round(val * 10) / 10;
  if (Number.isInteger(rounded) || Math.abs(rounded) >= 100) {
    return `${Math.round(rounded)}`;
  }
  return rounded.toFixed(1);
}

interface LabelBox {
  x: number;
  y: number;
  w: number;
  h: number;
}

export interface PlacedPointLabel {
  index: number;
  x: number;
  y: number;
  text: string;
  box: LabelBox;
}

function boxOverlapArea(a: LabelBox, b: LabelBox): number {
  const ox = Math.max(0, Math.min(a.x + a.w, b.x + b.w) - Math.max(a.x, b.x));
  const oy = Math.max(0, Math.min(a.y + a.h, b.y + b.h) - Math.max(a.y, b.y));
  return ox * oy;
}

/**
 * Downsamples ultra-dense series for compact card sparklines while strictly preserving
 * start, latest reading, global minimum, and global maximum so every plotted dot fits a clean value label.
 */
function downsamplePreservingExtrema(raw: number[], maxPts: number): number[] {
  if (raw.length <= maxPts || maxPts < 4) return raw;
  let minIdx = 0;
  let maxIdx = 0;
  for (let i = 1; i < raw.length; i++) {
    if (raw[i] < raw[minIdx]) minIdx = i;
    if (raw[i] > raw[maxIdx]) maxIdx = i;
  }
  const chosen = new Set<number>([0, raw.length - 1, minIdx, maxIdx]);
  const slots = maxPts - chosen.size;
  for (let k = 1; k <= slots; k++) {
    const idx = Math.round((k / (slots + 1)) * (raw.length - 1));
    chosen.add(idx);
  }
  return Array.from(chosen)
    .sort((a, b) => a - b)
    .map((idx) => raw[idx]);
}

/**
 * Curvature- & Dual-Series-Aware 2D Anti-Collision Value Label Placer.
 * Places an exact numeric label for EVERY plotted dot while avoiding dot-circle and text-box collisions.
 */
function placePointValueLabels({
  pts,
  values,
  fontSize,
  bounds,
  otherCurvePts,
  occupied,
}: {
  pts: Point2D[];
  values: number[];
  fontSize: number;
  bounds: { minX: number; maxX: number; minY: number; maxY: number };
  otherCurvePts?: Point2D[] | null;
  occupied: LabelBox[];
}): PlacedPointLabel[] {
  const n = pts.length;
  if (n === 0) return [];
  const avgPitch = n > 1 ? (pts[n - 1].x - pts[0].x) / (n - 1) : 999;

  // Seed dot circles into occupied list so labels never cover any plotted dot
  for (const p of pts) {
    occupied.push({ x: p.x - 4, y: p.y - 4, w: 8, h: 8 });
  }
  if (otherCurvePts) {
    for (const p of otherCurvePts) {
      occupied.push({ x: p.x - 4, y: p.y - 4, w: 8, h: 8 });
    }
  }

  const out: PlacedPointLabel[] = [];
  for (let i = 0; i < n; i++) {
    const pt = pts[i];
    const text = formatExactPointValue(values[i]);
    const estW = text.length * (fontSize * 0.62) + 5;
    const estH = fontSize + 2;

    const prevY = pts[Math.max(0, i - 1)].y;
    const nextY = pts[Math.min(n - 1, i + 1)].y;
    const isLocalPeak = pt.y <= prevY - 1.2 && pt.y <= nextY - 1.2;
    const isLocalValley = pt.y >= prevY + 1.2 && pt.y >= nextY + 1.2;

    let preferAbove = true;
    if (otherCurvePts && otherCurvePts[i] && Math.abs(pt.y - otherCurvePts[i].y) < 26) {
      preferAbove = pt.y <= otherCurvePts[i].y;
    } else if (isLocalPeak) {
      preferAbove = true;
    } else if (isLocalValley) {
      preferAbove = false;
    } else if (avgPitch < 28) {
      preferAbove = i % 2 === 0;
    } else if (pt.y < bounds.minY + 15) {
      preferAbove = false;
    }

    const dyOrder = preferAbove ? [-7.5, 13.5, -16.5, 22.0] : [13.5, -7.5, 22.0, -16.5];
    const dxOrder = [0, -5, 5];

    let best: { x: number; y: number; box: LabelBox; score: number } | null = null;

    for (let dIdx = 0; dIdx < dyOrder.length; dIdx++) {
      const dy = dyOrder[dIdx];
      for (const dx of dxOrder) {
        const cx = Math.max(
          bounds.minX + estW * 0.5,
          Math.min(bounds.maxX - estW * 0.5, pt.x + dx)
        );
        const by = Math.max(
          bounds.minY + fontSize * 0.86,
          Math.min(bounds.maxY - 2, pt.y + dy)
        );
        const box: LabelBox = {
          x: cx - estW * 0.5,
          y: by - fontSize * 0.86,
          w: estW,
          h: estH,
        };

        let overlap = 0;
        for (const occ of occupied) {
          overlap += boxOverlapArea(box, occ);
        }
        const score = overlap * 120 + dIdx * 1.8 + Math.abs(dx) * 0.25;
        if (!best || score < best.score) {
          best = { x: cx, y: by, box, score };
        }
        if (overlap === 0 && dx === 0 && dIdx === 0) break;
      }
      if (best && best.score < 0.1) break;
    }

    const chosen = best!;
    occupied.push(chosen.box);
    out.push({
      index: i,
      x: chosen.x,
      y: chosen.y,
      text,
      box: chosen.box,
    });
  }

  return out;
}

export function ExpandChartButton({
  onClick,
  title,
}: {
  onClick: () => void;
  title?: string;
}) {
  const label = title || "放大曲线查看";
  return (
    <button
      type="button"
      onClick={(e) => {
        e.stopPropagation();
        onClick();
      }}
      title={label}
      aria-label={label}
      className="expand-icon-btn !w-7 !h-7 shrink-0"
    >
      <Maximize2 className="w-3 h-3" />
    </button>
  );
}

/**
 * Animated True-Pixel Spline Sparkline (supports fixed height OR `fillContainer` zero-void card mode).
 */
/**
 * 60/120fps Retina Canvas Real-Time 1Hz BLE Heart Rate Oscilloscope.
 * - Zero React re-renders per frame (`<0.2ms/frame` pure `requestAnimationFrame` canvas draw).
 * - Continuous wall-clock PLL playhead with a ~1.25s jitter-absorption buffer:
 *   completely eliminates 1Hz start-stop stuttering regardless of BLE arrival jitter.
 * - Grows smoothly rightward at constant velocity for the first 45s, then transitions
 *   seamlessly into a continuous silk-ribbon leftward glide across the 45s window.
 * - Exponentially damped Y-axis & mean line + light display smoothing + non-overlapping labels.
 */
export function LiveHeartRateOscilloscope({
  series,
  sampleSeq,
  color = "var(--hr)",
  restingBpm,
  meanPrefix = "均",
  windowSlots = 45,
}: {
  series: number[];
  sampleSeq: number;
  color?: string;
  restingBpm?: number;
  meanPrefix?: string;
  windowSlots?: number;
}) {
  const { ref, w, h } = useMeasuredSize(240, 116);
  const canvasRef = useRef<HTMLCanvasElement | null>(null);

  const reducedMotion =
    typeof document !== "undefined" &&
    (document.documentElement.getAttribute("data-motion") === "reduced" ||
      (typeof window !== "undefined" &&
        window.matchMedia?.("(prefers-reduced-motion: reduce)").matches));

  // Keep latest props accessible to the imperative 120fps rAF loop without restarting it
  const propsRef = useRef({
    w,
    h,
    color,
    restingBpm,
    meanPrefix,
    windowSlots,
    reducedMotion,
  });
  propsRef.current = {
    w,
    h,
    color,
    restingBpm,
    meanPrefix,
    windowSlots,
    reducedMotion,
  };

  // Continuous timestamped sample ring buffer + PLL playhead state
  const engineRef = useRef<{
    samples: Array<{ t: number; v: number }>;
    lastSeq: number;
    t0: number;
    playhead: number;
    yLow: number;
    yHigh: number;
    meanVal: number;
    initialized: boolean;
    lastFrameMs: number;
  }>({
    samples: [],
    lastSeq: -1,
    t0: 0,
    playhead: 0,
    yLow: 55,
    yHigh: 85,
    meanVal: 70,
    initialized: false,
    lastFrameMs: 0,
  });

  // Ingest incoming 1Hz BLE samples with monotonic high-resolution timestamps
  useEffect(() => {
    const eng = engineRef.current;
    const now = performance.now();
    const safeSeries =
      series.length > 0 ? series : [restingBpm && restingBpm > 25 ? restingBpm : 68];

    if (!eng.initialized || sampleSeq < eng.lastSeq || eng.samples.length === 0) {
      // Seed historical samples spaced evenly 1000ms apart ending at `now`
      const count = safeSeries.length;
      const seeded: Array<{ t: number; v: number }> = safeSeries.map((v, i) => ({
        t: now - (count - 1 - i) * 1000,
        v,
      }));
      eng.samples = seeded;
      eng.lastSeq = sampleSeq;
      eng.t0 = seeded[0].t;
      // Place playhead ~1.15s behind the latest sample if we already have >=2 samples
      eng.playhead = count >= 2 ? Math.max(eng.t0, now - 1150) : eng.t0;
      const mn = Math.min(...safeSeries);
      const mx = Math.max(...safeSeries);
      const mid = (mn + mx) / 2;
      const span = Math.max(16, (mx - mn) * 1.45);
      eng.yLow = Math.max(30, mid - span * 0.52);
      eng.yHigh = Math.min(225, mid + span * 0.54);
      eng.meanVal = safeSeries.reduce((a, b) => a + b, 0) / count;
      eng.initialized = true;
      eng.lastFrameMs = now;
      return;
    }

    if (sampleSeq > eng.lastSeq) {
      const latestVal = safeSeries[safeSeries.length - 1];
      const prevT = eng.samples[eng.samples.length - 1]?.t ?? now - 1000;
      // Guarantee strictly increasing timestamp even if two packets burst closely
      const nextT = Math.max(now, prevT + 180);
      eng.samples.push({ t: nextT, v: latestVal });
      eng.lastSeq = sampleSeq;

      // Trim samples older than window + 12s safety margin
      const windowMs = Math.max(10, windowSlots) * 1000;
      const cutoff = eng.playhead - windowMs - 12000;
      while (eng.samples.length > windowSlots + 16 && eng.samples[0].t < cutoff) {
        eng.samples.shift();
      }
    }
  }, [series, sampleSeq, restingBpm, windowSlots]);

  // Persistent 60/120fps Retina Canvas render loop
  useEffect(() => {
    let rafId = 0;

    const resolveColor = (raw: string, el: HTMLElement | null): string => {
      if (!raw.startsWith("var(") || !el) return raw;
      const varName = raw.slice(4, -1).trim();
      const computed = getComputedStyle(el).getPropertyValue(varName).trim();
      return computed || "#ff5541";
    };

    const hexOrCssWithAlpha = (ctx: CanvasRenderingContext2D, cssColor: string, alpha: number) => {
      ctx.save();
      ctx.globalAlpha = alpha;
      return cssColor;
    };

    let cachedThemeAt = 0;
    let cachedTheme = {
      strokeCss: "#ff5541",
      textMain: "#f3f4f6",
      textSub: "#989daa",
      surfaceBg: "#14151a",
      outlineSoft: "rgba(255,255,255,0.08)",
      monoFont: "ui-monospace, SFMono-Regular, monospace",
    };

    const drawFrame = (now: number) => {
      const canvas = canvasRef.current;
      const container = ref.current;
      const {
        w: width,
        h: height,
        color: rawColor,
        restingBpm: restBpm,
        meanPrefix: mPrefix,
        windowSlots: slots,
        reducedMotion: isReduced,
      } = propsRef.current;
      const eng = engineRef.current;

      if (!canvas || !container || width < 20 || height < 20 || eng.samples.length === 0) {
        if (!isReduced) rafId = window.requestAnimationFrame(drawFrame);
        return;
      }

      const dpr = Math.min(3, window.devicePixelRatio || 1);
      const targetPxW = Math.round(width * dpr);
      const targetPxH = Math.round(height * dpr);
      if (canvas.width !== targetPxW || canvas.height !== targetPxH) {
        canvas.width = targetPxW;
        canvas.height = targetPxH;
      }

      const ctx = canvas.getContext("2d");
      if (!ctx) return;

      const dtMs =
        eng.lastFrameMs > 0 ? Math.max(0, Math.min(48, now - eng.lastFrameMs)) : 16.67;
      eng.lastFrameMs = now;

      const samples = eng.samples;
      const newest = samples[samples.length - 1];
      const TARGET_LAG_MS = 1250;

      // Soft PLL rate controller: keeps motion 100% continuous with zero pauses & zero snaps
      if (isReduced) {
        eng.playhead = newest.t;
      } else if (samples.length === 1) {
        eng.playhead = newest.t;
      } else {
        const lag = newest.t - eng.playhead;
        let rate = 1.0;
        if (lag > TARGET_LAG_MS + 1800) {
          rate = Math.min(3.5, 1.0 + (lag - TARGET_LAG_MS) / 1400);
        } else if (lag > TARGET_LAG_MS) {
          rate = 1.0 + Math.min(0.18, (lag - TARGET_LAG_MS) / 2600);
        } else if (lag > 180) {
          rate = 0.76 + 0.24 * ((lag - 180) / Math.max(1, TARGET_LAG_MS - 180));
        } else if (lag > 0) {
          rate = 0.25 + 0.51 * (lag / 180);
        } else {
          rate = 0;
        }
        eng.playhead = Math.min(newest.t, eng.playhead + dtMs * rate);
      }

      const windowMs = Math.max(10, slots - 1) * 1000;
      const isRolling = eng.playhead - eng.t0 >= windowMs;
      const winStart = isRolling ? eng.playhead - windowMs : eng.t0;

      // Light 3-tap binomial smoothing `[0.22, 0.56, 0.22]` on interior samples
      const smoothVals: number[] = new Array(samples.length);
      for (let i = 0; i < samples.length; i++) {
        if (i === 0 || i === samples.length - 1) {
          smoothVals[i] = samples[i].v;
        } else {
          smoothVals[i] =
            samples[i - 1].v * 0.22 + samples[i].v * 0.56 + samples[i + 1].v * 0.22;
        }
      }

      const evalAtTime = (t: number): number => {
        if (t <= samples[0].t) return smoothVals[0];
        if (t >= newest.t) return smoothVals[samples.length - 1];
        let lo = 0;
        let hi = samples.length - 1;
        while (lo + 1 < hi) {
          const mid = (lo + hi) >> 1;
          if (samples[mid].t <= t) lo = mid;
          else hi = mid;
        }
        const t0 = samples[lo].t;
        const t1 = samples[hi].t;
        const u = Math.max(0, Math.min(1, (t - t0) / Math.max(1, t1 - t0)));
        const s = u * u * (3 - 2 * u);
        return smoothVals[lo] + (smoothVals[hi] - smoothVals[lo]) * s;
      };

      let visMin = Infinity;
      let visMax = -Infinity;
      let visSum = 0;
      let visCnt = 0;
      let peakT = -1;
      let peakVal = -Infinity;

      for (let i = 0; i < samples.length; i++) {
        const s = samples[i];
        if (s.t >= winStart - 500 && s.t <= eng.playhead + 100) {
          visMin = Math.min(visMin, s.v);
          visMax = Math.max(visMax, s.v);
          visSum += s.v;
          visCnt++;
          if (s.t >= winStart && s.t <= eng.playhead && s.v > peakVal) {
            peakVal = s.v;
            peakT = s.t;
          }
        }
      }
      if (visCnt === 0) {
        visMin = newest.v;
        visMax = newest.v;
        visSum = newest.v;
        visCnt = 1;
      }

      const targetMean = visSum / visCnt;
      const mid = (visMin + visMax) / 2;
      const span = Math.max(16, (visMax - visMin) * 1.48);
      const targetLow = Math.max(30, mid - span * 0.52);
      const targetHigh = Math.min(225, mid + span * 0.54);

      if (isReduced) {
        eng.yLow = targetLow;
        eng.yHigh = targetHigh;
        eng.meanVal = targetMean;
      } else {
        const alpha = 1 - Math.exp(-(dtMs / 1000) * 5.2);
        eng.yLow += (targetLow - eng.yLow) * alpha;
        eng.yHigh += (targetHigh - eng.yHigh) * alpha;
        eng.meanVal += (targetMean - eng.meanVal) * alpha;
      }

      // Refresh computed theme tokens at most every 400ms (zero per-frame style recalc!)
      if (cachedThemeAt === 0 || now - cachedThemeAt > 400) {
        cachedThemeAt = now;
        const cs = getComputedStyle(container);
        cachedTheme = {
          strokeCss: resolveColor(rawColor, container),
          textMain: cs.getPropertyValue("--text-main").trim() || "#f3f4f6",
          textSub: cs.getPropertyValue("--text-sub").trim() || "#989daa",
          surfaceBg: cs.getPropertyValue("--surface").trim() || "#14151a",
          outlineSoft: cs.getPropertyValue("--outline-soft").trim() || "rgba(255,255,255,0.08)",
          monoFont:
            cs.getPropertyValue("--font-mono").trim() || "ui-monospace, SFMono-Regular, monospace",
        };
      }
      const { strokeCss, textMain, textSub, surfaceBg, outlineSoft, monoFont } = cachedTheme;

      const padX = 10;
      const padT = 18;
      const padB = 12;
      const plotW = Math.max(40, width - padX * 2);
      const plotH = Math.max(20, height - padT - padB);
      const bottomY = padT + plotH;

      const mapX = (t: number) => padX + ((t - winStart) / windowMs) * plotW;
      const mapY = (v: number) =>
        padT + plotH - ((v - eng.yLow) / Math.max(1, eng.yHigh - eng.yLow)) * plotH;

      // Clear & scale canvas for crisp Retina rendering
      ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
      ctx.clearRect(0, 0, width, height);

      // 1. Optional resting HR subtle reference line
      const meanY = mapY(eng.meanVal);
      if (restBpm && restBpm > 25) {
        const restY = mapY(restBpm);
        if (restY >= padT + 4 && restY <= bottomY - 4 && Math.abs(restY - meanY) > 12) {
          ctx.save();
          ctx.strokeStyle = outlineSoft;
          ctx.lineWidth = 1;
          ctx.setLineDash([2, 4]);
          ctx.beginPath();
          ctx.moveTo(padX, restY);
          ctx.lineTo(width - padX, restY);
          ctx.stroke();
          ctx.restore();
        }
      }

      // 2. Build dense sub-pixel polyline points strictly up to `eng.playhead`
      // Sampling at fixed ~2.5px horizontal steps gives razor-smooth curves & zero knot jitter!
      const tipX = Math.max(padX, Math.min(padX + plotW, mapX(eng.playhead)));
      const drawW = Math.max(0, tipX - padX);
      const steps = Math.max(2, Math.min(220, Math.ceil(drawW / 2.5)));
      const tipVal = evalAtTime(eng.playhead);
      const tipY = mapY(tipVal);

      if (drawW >= 1) {
        const curvePts: Array<{ x: number; y: number }> = new Array(steps + 1);
        const startT = winStart;
        const endT = eng.playhead;
        for (let k = 0; k <= steps; k++) {
          const frac = k / steps;
          const tk = startT + frac * (endT - startT);
          curvePts[k] = {
            x: padX + frac * drawW,
            y: mapY(evalAtTime(tk)),
          };
        }

        // Clipped waveform area + ambient glow + razor-crisp primary stroke
        ctx.save();
        ctx.beginPath();
        ctx.rect(padX - 1, 0, plotW + 2, height);
        ctx.clip();

        // Gradient fill under curve
        const fillGrad = ctx.createLinearGradient(0, padT, 0, bottomY);
        fillGrad.addColorStop(0, strokeCss);
        fillGrad.addColorStop(1, "rgba(0,0,0,0)");

        ctx.save();
        ctx.globalAlpha = 0.28;
        ctx.fillStyle = fillGrad;
        ctx.beginPath();
        ctx.moveTo(curvePts[0].x, bottomY);
        for (let k = 0; k < curvePts.length; k++) {
          ctx.lineTo(curvePts[k].x, curvePts[k].y);
        }
        ctx.lineTo(curvePts[curvePts.length - 1].x, bottomY);
        ctx.closePath();
        ctx.fill();
        ctx.restore();

        // Soft ambient glow halo under line
        ctx.save();
        ctx.strokeStyle = strokeCss;
        ctx.globalAlpha = 0.22;
        ctx.lineWidth = 5.4;
        ctx.lineCap = "round";
        ctx.lineJoin = "round";
        ctx.beginPath();
        ctx.moveTo(curvePts[0].x, curvePts[0].y);
        for (let k = 1; k < curvePts.length; k++) {
          ctx.lineTo(curvePts[k].x, curvePts[k].y);
        }
        ctx.stroke();
        ctx.restore();

        // Crisp foreground stroke
        ctx.save();
        ctx.strokeStyle = strokeCss;
        ctx.lineWidth = 2.15;
        ctx.lineCap = "round";
        ctx.lineJoin = "round";
        ctx.beginPath();
        ctx.moveTo(curvePts[0].x, curvePts[0].y);
        for (let k = 1; k < curvePts.length; k++) {
          ctx.lineTo(curvePts[k].x, curvePts[k].y);
        }
        ctx.stroke();
        ctx.restore();

        ctx.restore(); // end clip
      }

      // 3. Smoothly damped horizontal mean line — label pinned cleanly at LEFT edge (zero overlap with live tip!)
      ctx.save();
      ctx.strokeStyle = textMain;
      ctx.globalAlpha = 0.4;
      ctx.lineWidth = 1.1;
      ctx.setLineDash([5, 3]);
      ctx.beginPath();
      ctx.moveTo(padX, meanY);
      ctx.lineTo(width - padX, meanY);
      ctx.stroke();
      ctx.setLineDash([]);
      ctx.globalAlpha = 0.85;
      ctx.fillStyle = textSub;
      ctx.font = `600 9.5px ${monoFont}`;
      ctx.textAlign = "left";
      ctx.textBaseline = "bottom";
      ctx.fillText(`${mPrefix} ${Math.round(eng.meanVal)}`, padX + 2, Math.max(11, meanY - 4));
      ctx.restore();

      // 4. Clean non-overlapping peak callout inside visible window
      if (peakT > 0 && visMax - visMin >= 4) {
        const px = mapX(peakT);
        const py = mapY(evalAtTime(peakT));
        if (px > padX + 46 && px < tipX - 30) {
          ctx.save();
          ctx.fillStyle = surfaceBg;
          ctx.strokeStyle = strokeCss;
          ctx.lineWidth = 1.5;
          ctx.beginPath();
          ctx.arc(px, py, 2.5, 0, Math.PI * 2);
          ctx.fill();
          ctx.stroke();

          ctx.fillStyle = textSub;
          ctx.font = `600 9.5px ${monoFont}`;
          ctx.textAlign = "center";
          ctx.textBaseline = "bottom";
          ctx.fillText(`${Math.round(peakVal)}`, px, Math.max(11, py - 6));
          ctx.restore();
        }
      }

      // 5. Live glowing stylus beacon + radar pulse ring + crisp BPM readout
      const pulsePhase = isReduced ? 0 : (now % 1400) / 1400;
      const pulseEase = 1 - Math.pow(1 - pulsePhase, 2.6);
      if (!isReduced) {
        hexOrCssWithAlpha(ctx, strokeCss, Math.max(0, 0.45 * (1 - pulseEase)));
        ctx.fillStyle = strokeCss;
        ctx.beginPath();
        ctx.arc(tipX, tipY, 4.2 + pulseEase * 7.5, 0, Math.PI * 2);
        ctx.fill();
        ctx.restore();
      }

      ctx.save();
      ctx.fillStyle = strokeCss;
      ctx.beginPath();
      ctx.arc(tipX, tipY, 4.0, 0, Math.PI * 2);
      ctx.fill();
      ctx.fillStyle = surfaceBg;
      ctx.beginPath();
      ctx.arc(tipX, tipY, 1.65, 0, Math.PI * 2);
      ctx.fill();

      // Live tip BPM tag (always cleanly clear of left-pinned mean label)
      const labelAbove = tipY > padT + 14;
      ctx.fillStyle = strokeCss;
      ctx.font = `700 10px ${monoFont}`;
      ctx.textAlign = tipX > width - padX - 24 ? "right" : "center";
      ctx.textBaseline = labelAbove ? "bottom" : "top";
      ctx.fillText(
        `${Math.round(newest.v)}`,
        Math.min(width - padX - 2, Math.max(padX + 12, tipX)),
        labelAbove ? tipY - 8 : tipY + 9
      );
      ctx.restore();

      if (!isReduced) {
        rafId = window.requestAnimationFrame(drawFrame);
      }
    };

    rafId = window.requestAnimationFrame(drawFrame);
    return () => {
      if (rafId) window.cancelAnimationFrame(rafId);
    };
  }, [ref, reducedMotion, reducedMotion ? sampleSeq : 0]);

  return (
    <div ref={ref} className="w-full h-full min-h-[86px] relative">
      <canvas
        ref={canvasRef}
        style={{ width: `${w}px`, height: `${h}px`, display: "block" }}
      />
    </div>
  );
}

export function MiniSplineSparkline({
  series,
  color = "var(--hr)",
  height = 46,
  fillContainer = false,
  restingBpm,
  showExtrema = false,
  meanPrefix = "均",
}: {
  series: number[];
  color?: string;
  xAxisTickOverride?: string[];
  height?: number;
  fillContainer?: boolean;
  restingBpm?: number;
  showExtrema?: boolean;
  meanPrefix?: string;
}) {
  const { ref, w, h } = useMeasuredSize(240, fillContainer ? 116 : height);
  const uid = useId().replace(/:/g, "");
  const skipAnim = shouldSkipChartAnimation();

  const rawSafe = series.length >= 2 ? series : [53, 56, 54, 59, 57, 62, 55];
  const maxReadableDots = Math.max(7, Math.min(12, Math.floor(Math.max(170, w - 16) / 26) + 1));
  const animSig = useMemo(
    () => `${rawSafe.length}-${rawSafe[0]?.toFixed(1)}-${rawSafe[rawSafe.length - 1]?.toFixed(1)}-${w}x${h}`,
    [rawSafe, w, h]
  );

  const meanVal = useMemo(
    () => rawSafe.reduce((acc, v) => acc + v, 0) / Math.max(1, rawSafe.length),
    [rawSafe]
  );

  const padX = 10;
  const padT = 18;
  const padB = 16;
  const plotW = Math.max(20, w - padX * 2);
  const plotH = Math.max(18, h - padT - padB);
  const allVals = restingBpm && restingBpm > 25 ? [...rawSafe, restingBpm] : rawSafe;
  const mn = Math.min(...allVals);
  const mx = Math.max(...allVals);
  const span = Math.max(4, mx - mn);
  const low = mn - span * 0.14;
  const high = mx + span * 0.18;

  const mapY = (v: number) => padT + plotH - ((v - low) / Math.max(1, high - low)) * plotH;
  // Render spline `<path>` at 100% fine-grained resolution across all raw samples
  const fullPts: Point2D[] = useMemo(
    () =>
      rawSafe.map((v, i) => ({
        x: padX + (i / Math.max(1, rawSafe.length - 1)) * plotW,
        y: mapY(v),
      })),
    [rawSafe, padX, plotW, plotH, low, high]
  );

  const keyIndices = useMemo(
    () => selectKeypointIndices(rawSafe, maxReadableDots),
    [rawSafe, maxReadableDots]
  );
  const pts: Point2D[] = useMemo(() => keyIndices.map((idx) => fullPts[idx]), [keyIndices, fullPts]);
  const keyValues: number[] = useMemo(() => keyIndices.map((idx) => rawSafe[idx]), [keyIndices, rawSafe]);

  let peakIdx = 0;
  for (let i = 1; i < keyValues.length; i++) {
    if (keyValues[i] > keyValues[peakIdx]) peakIdx = i;
  }

  const meanY = mapY(meanVal);
  const meanBadgeText = `${meanPrefix} ${Math.round(meanVal)}`;

  const pointLabels = useMemo(() => {
    const occ: LabelBox[] = fillContainer
      ? [{ x: w - padX - 42, y: meanY - 12, w: 44, h: 12 }]
      : [];
    return placePointValueLabels({
      pts,
      values: keyValues,
      fontSize: 9.5,
      bounds: { minX: 1, maxX: w - 1, minY: 1, maxY: h - 1 },
      occupied: occ,
    });
  }, [pts, keyValues, w, h, fillContainer, padX, meanY]);

  const lineD = buildMonotoneSplinePath(fullPts);
  const lastPt = fullPts[fullPts.length - 1];
  const areaD = `${lineD} L ${lastPt.x.toFixed(2)} ${(padT + plotH).toFixed(2)} L ${fullPts[0].x.toFixed(2)} ${(
    padT + plotH
  ).toFixed(2)} Z`;

  return (
    <div
      ref={ref}
      className={fillContainer ? "w-full h-full min-h-[86px] relative" : "w-full relative"}
      style={fillContainer ? undefined : { height }}
    >
      <svg key={animSig} width={w} height={h} viewBox={`0 0 ${w} ${h}`} className="w-full h-full overflow-visible">
        <defs>
          <linearGradient id={`spark-fill-${uid}`} x1="0" y1="0" x2="0" y2="1">
            <stop offset="0%" stopColor={color} stopOpacity="0.34" />
            <stop offset="100%" stopColor={color} stopOpacity="0.02" />
          </linearGradient>
        </defs>

        {fillContainer && (
          <>
            {restingBpm && restingBpm > 25 && Math.abs(mapY(restingBpm) - meanY) > 12 && (
              <line
                x1={padX}
                y1={mapY(restingBpm)}
                x2={w - padX}
                y2={mapY(restingBpm)}
                stroke="var(--outline-soft)"
                strokeDasharray="2 4"
              />
            )}
          </>
        )}

        <path
          d={areaD}
          fill={`url(#spark-fill-${uid})`}
          className={skipAnim ? "" : "telemetry-area-reveal"}
        />
        {fillContainer && (
          <path
            d={lineD}
            fill="none"
            stroke={color}
            strokeOpacity="0.2"
            strokeWidth="5"
            strokeLinecap="round"
            pathLength={1}
            className={skipAnim ? "" : "telemetry-curve-draw"}
          />
        )}
        <path
          d={lineD}
          fill="none"
          stroke={color}
          strokeWidth={fillContainer ? "1.95" : "1.8"}
          strokeLinecap="round"
          pathLength={1}
          className={skipAnim ? "" : "telemetry-curve-draw"}
        />

        {/* Horizontal Mean Reference Line on 4-Hour Heart Rate Card */}
        {fillContainer && (
          <g>
            <line
              x1={padX}
              y1={meanY}
              x2={w - padX}
              y2={meanY}
              stroke="var(--text-main)"
              strokeOpacity="0.48"
              strokeWidth="1.15"
              strokeDasharray="5 3"
            />
            <text
              x={w - padX - 1}
              y={Math.max(10, meanY - 3.5)}
              textAnchor="end"
              fontSize="9"
              fontWeight="600"
              fill="var(--text-sub)"
              className="mono"
              style={{
                paintOrder: "stroke",
                stroke: "var(--surface)",
                strokeWidth: 3,
                strokeLinejoin: "round",
              }}
            >
              {meanBadgeText}
            </text>
          </g>
        )}

        {/* Every Plotted Keypoint Dot + Exact Numeric Reading */}
        {pts.map((pt, idx) => {
          const isPeak = showExtrema && idx === peakIdx;
          const isLatest = idx === pts.length - 1;
          const lbl = pointLabels[idx];
          return (
            <g key={idx} className={skipAnim ? "" : "telemetry-dot-reveal"}>
              <circle
                cx={pt.x}
                cy={pt.y}
                r={isPeak || isLatest ? "3.1" : "2.3"}
                fill={isPeak ? "var(--tertiary)" : isLatest ? color : "var(--surface)"}
                stroke={isPeak ? "var(--surface)" : color}
                strokeWidth="1.5"
              />
              {lbl && (
                <text
                  x={lbl.x}
                  y={lbl.y}
                  textAnchor="middle"
                  fontSize="9.5"
                  fontWeight={isPeak || isLatest ? "700" : "600"}
                  fill={isPeak ? "var(--tertiary)" : "var(--text-main)"}
                  fillOpacity={isPeak || isLatest ? 1 : 0.88}
                  className="mono"
                  style={{
                    paintOrder: "stroke",
                    stroke: "var(--surface)",
                    strokeWidth: 3,
                    strokeLinejoin: "round",
                  }}
                >
                  {lbl.text}
                </text>
              )}
            </g>
          );
        })}
      </svg>
    </div>
  );
}

/**
 * 4-Tier Garmin Sleep Architecture Hypnogram (Awake / REM / Light / Deep) filling container height.
 */
export function SleepHypnogramChart({
  stages,
  bedtimeText,
  wakeTimeText,
  lang,
}: {
  stages: Array<{ id: string; kind: string; weight: number }>;
  bedtimeText: string;
  wakeTimeText: string;
  lang: ResolvedLanguage;
}) {
  const { ref, w, h } = useMeasuredSize(420, 96);
  const skipAnim = shouldSkipChartAnimation();
  const safeStages =
    stages.length > 0
      ? stages
      : [
          { id: "s1", kind: "light", weight: 1.2 },
          { id: "s2", kind: "deep", weight: 1.1 },
          { id: "s3", kind: "light", weight: 1.5 },
          { id: "s4", kind: "rem", weight: 1.2 },
          { id: "s5", kind: "deep", weight: 0.9 },
          { id: "s6", kind: "light", weight: 1.6 },
          { id: "s7", kind: "rem", weight: 1.3 },
        ];

  const padL = 32;
  const padR = 6;
  const padT = 8;
  const padB = 18;
  const plotW = Math.max(80, w - padL - padR);
  const plotH = Math.max(44, h - padT - padB);
  const laneH = plotH / 4;

  const laneIndex = (kind: string) => {
    if (kind === "awake") return 0;
    if (kind === "rem") return 1;
    if (kind === "light") return 2;
    return 3; // deep
  };

  const laneColor = (kind: string) => {
    if (kind === "awake") return "#E0A150";
    if (kind === "rem") return "#3DD69C";
    if (kind === "light") return "#3D4557";
    return "#21766B";
  };

  const totalWeight = Math.max(0.1, safeStages.reduce((acc, s) => acc + Math.max(0.15, s.weight), 0));
  let cursorX = padL;
  const blocks = safeStages.map((st) => {
    const bw = (Math.max(0.15, st.weight) / totalWeight) * plotW;
    const lane = laneIndex(st.kind);
    const x = cursorX;
    cursorX += bw;
    return {
      ...st,
      x,
      w: Math.max(3, bw - 1.5),
      y: padT + lane * laneH + 2,
      h: Math.max(8, laneH - 4),
      midY: padT + lane * laneH + laneH * 0.5,
      color: laneColor(st.kind),
    };
  });

  const laneLabels = [
    tr(lang, "清醒", "Awake"),
    "REM",
    tr(lang, "浅睡", "Light"),
    tr(lang, "深睡", "Deep"),
  ];

  return (
    <div ref={ref} className="w-full h-full min-h-[82px] relative">
      <svg width={w} height={h} viewBox={`0 0 ${w} ${h}`} className="w-full h-full overflow-visible select-none">
        {[0, 1, 2, 3].map((idx) => {
          const cy = padT + idx * laneH + laneH * 0.5;
          return (
            <g key={idx}>
              <line
                x1={padL}
                y1={cy}
                x2={w - padR}
                y2={cy}
                stroke="var(--outline-soft)"
                strokeDasharray="2 4"
              />
              <text
                x={padL - 6}
                y={cy + 3.5}
                textAnchor="end"
                fontSize="10"
                fill="var(--text-muted)"
              >
                {laneLabels[idx]}
              </text>
            </g>
          );
        })}

        {/* Vertical transition connectors between consecutive sleep stages */}
        {blocks.slice(0, -1).map((b, i) => {
          const next = blocks[i + 1];
          return (
            <line
              key={`conn-${b.id}`}
              x1={b.x + b.w}
              y1={b.midY}
              x2={next.x}
              y2={next.midY}
              stroke="var(--outline)"
              strokeWidth="1.2"
              strokeOpacity="0.65"
            />
          );
        })}

        {/* Sleep stage architecture bars */}
        {blocks.map((b) => (
          <rect
            key={b.id}
            x={b.x}
            y={b.y}
            width={b.w}
            height={b.h}
            rx={4}
            fill={b.color}
            fillOpacity={0.9}
            className={skipAnim ? "" : "telemetry-area-reveal"}
          />
        ))}

        <text x={padL} y={h - 3} textAnchor="start" fontSize="10" fill="var(--text-muted)" className="mono">
          {bedtimeText}
        </text>
        <text x={w - padR} y={h - 3} textAnchor="end" fontSize="10" fill="var(--text-muted)" className="mono">
          {wakeTimeText}
        </text>
      </svg>
    </div>
  );
}

export function ReadinessRadialGauge({
  score,
  hasScore = true,
  size = 86,
}: {
  score: number;
  hasScore?: boolean;
  size?: number;
}) {
  const mounted = useAnimatedGaugeMount();
  const clamped = hasScore ? Math.max(0, Math.min(100, score)) : 0;
  const cx = size / 2;
  const r = size * 0.415;
  const c = 2 * Math.PI * r;
  const filled = mounted && hasScore ? (clamped / 100) * c : 0;
  const color = !hasScore
    ? "var(--text-muted)"
    : clamped >= 70
    ? "var(--secondary)"
    : clamped >= 50
    ? "var(--tertiary)"
    : "var(--primary)";

  return (
    <div
      className="relative flex items-center justify-center shrink-0"
      style={{ width: size, height: size }}
    >
      <svg width={size} height={size} viewBox={`0 0 ${size} ${size}`} className="-rotate-90">
        <circle cx={cx} cy={cx} r={r} fill="none" stroke="var(--surface-highest)" strokeWidth="7" />
        {hasScore && (
          <circle
            cx={cx}
            cy={cx}
            r={r}
            fill="none"
            stroke={color}
            strokeWidth="7"
            strokeDasharray={`${filled} ${c}`}
            strokeLinecap="round"
            className="gauge-ring-progress"
          />
        )}
      </svg>
      <div className="absolute inset-0 flex flex-col items-center justify-center pointer-events-none">
        <span
          className="mono font-bold leading-none"
          style={{
            fontSize: size >= 84 ? 25 : 21,
            color: hasScore ? "var(--text-main)" : "var(--text-muted)",
          }}
        >
          {hasScore ? clamped : "--"}
        </span>
        <span className="mono text-[9.5px] mt-0.5" style={{ color: "var(--text-muted)" }}>
          {hasScore ? "/100" : "N/A"}
        </span>
      </div>
    </div>
  );
}

export function BodyBatteryArcGauge({ score }: { score: number }) {
  const mounted = useAnimatedGaugeMount();
  const clamped = Math.max(0, Math.min(100, score));
  const radius = 44;
  const cx = 56;
  const cy = 53;
  const totalLen = Math.PI * radius;
  const filledLen = mounted ? (clamped / 100) * totalLen : 0;
  const strokeColor =
    clamped >= 65 ? "var(--secondary)" : clamped >= 35 ? "var(--tertiary)" : "var(--primary)";

  return (
    <svg width="112" height="58" viewBox="0 0 112 58" className="shrink-0">
      <path
        d={`M ${cx - radius} ${cy} A ${radius} ${radius} 0 0 1 ${cx + radius} ${cy}`}
        fill="none"
        stroke="var(--surface-highest)"
        strokeWidth="8"
        strokeLinecap="round"
      />
      <path
        d={`M ${cx - radius} ${cy} A ${radius} ${radius} 0 0 1 ${cx + radius} ${cy}`}
        fill="none"
        stroke={strokeColor}
        strokeWidth="8"
        strokeLinecap="round"
        strokeDasharray={`${filledLen} ${totalLen + 14}`}
        className="gauge-ring-progress"
      />
      <text
        x={cx}
        y={cy - 3}
        textAnchor="middle"
        fill="var(--text-main)"
        fontSize="13.5"
        fontWeight="700"
        className="mono"
      >
        {clamped}%
      </text>
    </svg>
  );
}

export function CenteredStressRing({
  score,
  restFraction,
  lowFraction,
  medHighFraction,
  lang,
}: {
  score: number;
  restFraction: number;
  lowFraction: number;
  medHighFraction: number;
  lang: ResolvedLanguage;
}) {
  const mounted = useAnimatedGaugeMount();
  const size = 148;
  const cx = size / 2;
  const r = 61;
  const c = 2 * Math.PI * r;
  const total = Math.max(0.01, restFraction + lowFraction + medHighFraction);
  const scale = mounted ? 0.93 : 0;
  const restLen = (restFraction / total) * c * scale;
  const lowLen = (lowFraction / total) * c * scale;
  const highLen = (medHighFraction / total) * c * scale;
  const stateWord =
    score <= 25
      ? tr(lang, "放松状态", "Calm")
      : score <= 50
      ? tr(lang, "平衡状态", "Balanced")
      : tr(lang, "压力偏高", "Elevated");

  return (
    <div className="relative w-[148px] h-[148px] flex items-center justify-center shrink-0">
      <svg width={size} height={size} viewBox={`0 0 ${size} ${size}`} className="-rotate-90">
        <circle cx={cx} cy={cx} r={r - 12} fill="none" stroke="var(--outline-soft)" strokeWidth="1" strokeDasharray="2 4" />
        <circle cx={cx} cy={cx} r={r} fill="none" stroke="var(--surface-highest)" strokeWidth="11.5" />
        <circle
          cx={cx}
          cy={cx}
          r={r}
          fill="none"
          stroke="var(--secondary)"
          strokeWidth="11.5"
          strokeDasharray={`${restLen} ${c}`}
          strokeLinecap="round"
          className="gauge-ring-progress"
        />
        <circle
          cx={cx}
          cy={cx}
          r={r}
          fill="none"
          stroke="var(--tertiary)"
          strokeWidth="11.5"
          strokeDasharray={`${lowLen} ${c}`}
          strokeDashoffset={-(restLen + 7)}
          strokeLinecap="round"
          className="gauge-ring-progress"
        />
        {highLen > 4 && (
          <circle
            cx={cx}
            cy={cx}
            r={r}
            fill="none"
            stroke="var(--primary)"
            strokeWidth="11.5"
            strokeDasharray={`${highLen} ${c}`}
            strokeDashoffset={-(restLen + lowLen + 14)}
            strokeLinecap="round"
            className="gauge-ring-progress"
          />
        )}
      </svg>
      <div className="absolute inset-0 flex flex-col items-center justify-center pointer-events-none">
        <span className="mono text-[32px] font-bold leading-none" style={{ color: "var(--tertiary)" }}>
          {score}
        </span>
        <span className="text-[11.5px] mt-1.5 font-medium" style={{ color: "var(--text-sub)" }}>
          {stateWord}
        </span>
      </div>
    </div>
  );
}

export function CenteredStepsRing({
  steps,
  goal,
  size = 148,
  compactPercentOnly = false,
  lang = "zh",
}: {
  steps: number;
  goal: number;
  size?: number;
  compactPercentOnly?: boolean;
  lang?: ResolvedLanguage;
}) {
  const mounted = useAnimatedGaugeMount();
  const cx = size / 2;
  const strokeW = compactPercentOnly ? 8.5 : 11.5;
  const r = cx - strokeW - 3;
  const c = 2 * Math.PI * r;
  const ratio = goal > 0 ? steps / goal : 0;
  const rawPct = Math.max(0.04, Math.min(1, ratio));
  const pct = mounted ? rawPct : 0;
  const strokeColor = steps >= goal ? "var(--secondary)" : "rgba(61, 214, 156, 0.72)";
  const pctText = `${Math.round(ratio * 100)}%`;

  return (
    <div
      className="relative flex items-center justify-center shrink-0"
      style={{ width: size, height: size }}
    >
      <svg width={size} height={size} viewBox={`0 0 ${size} ${size}`} className="-rotate-90">
        {!compactPercentOnly && (
          <circle cx={cx} cy={cx} r={r - 12} fill="none" stroke="var(--outline-soft)" strokeWidth="1" strokeDasharray="2 4" />
        )}
        <circle cx={cx} cy={cx} r={r} fill="none" stroke="var(--surface-highest)" strokeWidth={strokeW} />
        <circle
          cx={cx}
          cy={cx}
          r={r}
          fill="none"
          stroke={strokeColor}
          strokeWidth={strokeW}
          strokeDasharray={`${pct * c} ${c}`}
          strokeLinecap="round"
          className="gauge-ring-progress"
        />
      </svg>
      <div className="absolute inset-0 flex flex-col items-center justify-center pointer-events-none px-2">
        {compactPercentOnly ? (
          <>
            <span className="mono text-[19px] font-bold leading-none" style={{ color: "var(--text-main)" }}>
              {pctText}
            </span>
            <span
              className="text-[10px] mt-1 font-medium"
              style={{ color: steps >= goal ? "var(--secondary)" : "var(--text-muted)" }}
            >
              {steps >= goal ? tr(lang, "已达标", "Goal met") : tr(lang, "进行中", "Active")}
            </span>
          </>
        ) : (
          <>
            <span className="mono text-[25px] font-bold leading-none truncate">
              {steps.toLocaleString()}
            </span>
            <span className="mono text-[11px] mt-1.5" style={{ color: "var(--text-sub)" }}>
              / {goal.toLocaleString()}
            </span>
            <span
              className="mono text-[10px] font-bold mt-1 px-1.5 py-0.2 rounded"
              style={{
                background: steps >= goal ? "rgba(61,214,156,0.16)" : "rgba(255,85,65,0.14)",
                color: strokeColor,
              }}
            >
              {pctText}
            </span>
          </>
        )}
      </div>
    </div>
  );
}

/**
 * True-Pixel Monotone Cubic Spline Telemetry Chart with:
 * - Authentic Missing-Day Segmentation (`missingMask` breaks curve & renders subtle gap bands)
 * - Dual-Band Auto-Normalization & Progressive Draw Animation
 * - Permanent exact numeric values on plotted keypoints + horizontal mean reference line
 * - Click-to-Lock Point + Left/Right Keyboard Stepping
 */
export function InteractiveTelemetryChart({
  series,
  secondarySeries,
  missingMask,
  labels,
  color = "#FF5541",
  secondaryColor = "#3DD69C",
  unit = "",
  secondaryUnit,
  primaryLegend,
  secondaryLegend,
  averageValue,
  meanPrefix = "均值",
  showMeanLine = true,
  maxPlottedDots,
  xAxisTickOverride,
  height = 196,
  fillContainer = false,
  yTickCount = 5,
  xTickCount = 6,
  showDots = false,
  lockedIndex,
  onLockedIndexChange,
  enableKeyboardScrub = false,
  emptyText = "当前时间范围暂无有效同步记录",
}: {
  series: number[];
  secondarySeries?: number[];
  missingMask?: boolean[];
  labels?: string[];
  color?: string;
  secondaryColor?: string;
  unit?: string;
  secondaryUnit?: string;
  primaryLegend?: string;
  secondaryLegend?: string;
  averageValue?: number;
  meanPrefix?: string;
  showMeanLine?: boolean;
  maxPlottedDots?: number;
  xAxisTickOverride?: string[];
  height?: number;
  fillContainer?: boolean;
  yTickCount?: number;
  xTickCount?: number;
  showDots?: boolean;
  lockedIndex?: number | null;
  onLockedIndexChange?: (idx: number | null) => void;
  enableKeyboardScrub?: boolean;
  emptyText?: string;
}) {
  const [hoverIdx, setHoverIdx] = useState<number | null>(null);
  const [internalLockedIdx, setInternalLockedIdx] = useState<number | null>(null);
  const { ref, w: W, h: measuredH } = useMeasuredSize(760, height);
  const H = fillContainer ? measuredH : height;
  const uid = useId().replace(/:/g, "");
  const skipAnim = shouldSkipChartAnimation();

  const resolvedLockedIdx = lockedIndex !== undefined ? lockedIndex : internalLockedIdx;
  const setResolvedLockedIdx = (next: number | null) => {
    if (onLockedIndexChange) onLockedIndexChange(next);
    else setInternalLockedIdx(next);
  };

  const nTotal = series.length;
  const isMissingAt = (idx: number): boolean =>
    Boolean(missingMask && missingMask[idx]) || !Number.isFinite(series[idx]);

  const validIndices = useMemo(() => {
    const out: number[] = [];
    for (let i = 0; i < series.length; i++) {
      if (!isMissingAt(i)) out.push(i);
    }
    return out;
  }, [series, missingMask]);

  // Keyboard Left/Right navigation across valid points when enabled
  useEffect(() => {
    if (!enableKeyboardScrub || validIndices.length === 0) return;
    const onKey = (e: KeyboardEvent) => {
      if (e.target instanceof HTMLInputElement || e.target instanceof HTMLTextAreaElement) return;
      if (e.key !== "ArrowLeft" && e.key !== "ArrowRight") return;
      e.preventDefault();
      const cur =
        resolvedLockedIdx !== null && validIndices.includes(resolvedLockedIdx)
          ? validIndices.indexOf(resolvedLockedIdx)
          : validIndices.length - 1;
      const nextPos =
        e.key === "ArrowLeft"
          ? Math.max(0, cur - 1)
          : Math.min(validIndices.length - 1, cur + 1);
      setResolvedLockedIdx(validIndices[nextPos]);
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [enableKeyboardScrub, validIndices, resolvedLockedIdx]);

  const safeSeries = series;
  const validPriVals = useMemo(() => validIndices.map((i) => safeSeries[i]), [validIndices, safeSeries]);
  const validSec =
    secondarySeries && secondarySeries.length === safeSeries.length ? secondarySeries : undefined;
  const validSecVals = useMemo(
    () =>
      validSec
        ? validIndices
            .map((i) => validSec[i])
            .filter((v) => Number.isFinite(v))
        : [],
    [validSec, validIndices]
  );

  // Compute arithmetic mean strictly over valid non-missing values
  const resolvedMean = useMemo(() => {
    if (typeof averageValue === "number" && Number.isFinite(averageValue) && averageValue > 0) {
      return averageValue;
    }
    if (validPriVals.length === 0) return 0;
    const pos = validPriVals.filter((v) => v > 0);
    const arr = pos.length > 0 ? pos : validPriVals;
    return arr.reduce((acc, v) => acc + v, 0) / Math.max(1, arr.length);
  }, [averageValue, validPriVals]);

  const priMinRaw = validPriVals.length > 0 ? Math.min(...validPriVals, resolvedMean) : 0;
  const priMaxRaw = validPriVals.length > 0 ? Math.max(...validPriVals, resolvedMean) : 100;
  const priSpanRaw = Math.max(1, priMaxRaw - priMinRaw);

  const secMinRaw = validSecVals.length > 0 ? Math.min(...validSecVals) : priMinRaw;
  const secMaxRaw = validSecVals.length > 0 ? Math.max(...validSecVals) : priMaxRaw;
  const secSpanRaw = Math.max(1, secMaxRaw - secMinRaw);
  const isConstantSecGoal = Boolean(
    validSecVals.length > 0 && Math.max(...validSecVals) - Math.min(...validSecVals) < 1e-3
  );

  const useDualAxis = Boolean(
    validSec &&
      validSecVals.length > 0 &&
      !isConstantSecGoal &&
      (secMaxRaw > priMaxRaw * 1.45 ||
        priMaxRaw > secMaxRaw * 1.45 ||
        secSpanRaw > priSpanRaw * 2.6 ||
        priSpanRaw > secSpanRaw * 2.6)
  );

  const priScale = useMemo(
    () =>
      useDualAxis
        ? computeNiceAxisScale(priMinRaw, priMaxRaw, yTickCount, unit)
        : computeNiceAxisScale(
            Math.min(priMinRaw, secMinRaw),
            Math.max(priMaxRaw, secMaxRaw),
            yTickCount,
            unit
          ),
    [useDualAxis, priMinRaw, priMaxRaw, secMinRaw, secMaxRaw, yTickCount, unit]
  );
  const secScale = useMemo(
    () =>
      useDualAxis
        ? computeNiceAxisScale(secMinRaw, secMaxRaw, yTickCount, secondaryUnit ?? unit)
        : priScale,
    [useDualAxis, secMinRaw, secMaxRaw, yTickCount, secondaryUnit, unit, priScale]
  );

  const priMin = priScale.min;
  const priMax = priScale.max;
  const priDenom = Math.max(1e-3, priMax - priMin);

  const secMin = secScale.min;
  const secMax = secScale.max;
  const secDenom = Math.max(1e-3, secMax - secMin);

  const hasLegend = Boolean(primaryLegend || secondaryLegend);
  const padL = 42;
  const padR = useDualAxis ? 44 : 20;
  const padT = hasLegend ? 28 : 20;
  const padB = 28;
  const plotW = Math.max(40, W - padL - padR);
  const plotH = Math.max(36, H - padT - padB);

  const mapX = (i: number) =>
    padL + (nTotal <= 1 ? plotW * 0.5 : (i / (nTotal - 1)) * plotW);
  const mapPriY = (v: number) => padT + plotH - ((v - priMin) / priDenom) * plotH;
  const mapSecY = (v: number) => padT + plotH - ((v - secMin) / secDenom) * plotH;

  // Coordinates for all indices (missing slots still hold X for gap bands)
  const priPts: Point2D[] = useMemo(
    () => safeSeries.map((v, i) => ({ x: mapX(i), y: isMissingAt(i) ? padT + plotH : mapPriY(v) })),
    [safeSeries, missingMask, padL, plotW, padT, plotH, priMin, priDenom]
  );
  const secPts: Point2D[] | null = useMemo(
    () =>
      validSec
        ? validSec.map((v, i) => ({ x: mapX(i), y: isMissingAt(i) ? padT + plotH : mapSecY(v) }))
        : null,
    [validSec, missingMask, padL, plotW, padT, plotH, secMin, secDenom]
  );

  // Build contiguous valid segments & missing gap bands so missing days cleanly break the spline!
  const { priSegments, secSegments, missingBands } = useMemo(() => {
    const pSegs: Array<{ lineD: string; areaD: string; singlePt?: Point2D }> = [];
    const sSegs: Array<{ lineD: string }> = [];
    const mBands: Array<{ startIdx: number; endIdx: number; x1: number; x2: number }> = [];

    let run: number[] = [];
    let missStart: number | null = null;
    const flushRun = () => {
      if (run.length === 0) return;
      const pts = run.map((i) => priPts[i]);
      if (pts.length >= 2) {
        const lineD = buildMonotoneSplinePath(pts);
        const areaD = `${lineD} L ${pts[pts.length - 1].x.toFixed(2)} ${(padT + plotH).toFixed(
          2
        )} L ${pts[0].x.toFixed(2)} ${(padT + plotH).toFixed(2)} Z`;
        pSegs.push({ lineD, areaD });
      } else if (pts.length === 1) {
        pSegs.push({ lineD: "", areaD: "", singlePt: pts[0] });
      }
      if (secPts && run.length >= 2) {
        const sPts = run.map((i) => secPts[i]);
        sSegs.push({ lineD: buildMonotoneSplinePath(sPts) });
      }
      run = [];
    };

    const stepX = nTotal > 1 ? plotW / (nTotal - 1) : 14;
    for (let i = 0; i < nTotal; i++) {
      if (isMissingAt(i)) {
        flushRun();
        if (missStart === null) missStart = i;
      } else {
        if (missStart !== null) {
          const x1 = Math.max(padL, mapX(missStart) - stepX * 0.42);
          const x2 = Math.min(padL + plotW, mapX(i - 1) + stepX * 0.42);
          mBands.push({ startIdx: missStart, endIdx: i - 1, x1, x2: Math.max(x1 + 3, x2) });
          missStart = null;
        }
        run.push(i);
      }
    }
    flushRun();
    if (missStart !== null) {
      const x1 = Math.max(padL, mapX(missStart) - stepX * 0.42);
      const x2 = Math.min(padL + plotW, mapX(nTotal - 1) + stepX * 0.42);
      mBands.push({ startIdx: missStart, endIdx: nTotal - 1, x1, x2: Math.max(x1 + 3, x2) });
    }
    return { priSegments: pSegs, secSegments: sSegs, missingBands: mBands };
  }, [priPts, secPts, nTotal, padL, padT, plotW, plotH, missingMask]);

  const resolvedMaxDots = useMemo(() => {
    if (maxPlottedDots && maxPlottedDots > 0) return maxPlottedDots;
    const densityFactor = validSec && !isConstantSecGoal ? 46 : 38;
    return Math.max(8, Math.min(26, Math.floor(plotW / densityFactor)));
  }, [maxPlottedDots, plotW, validSec, isConstantSecGoal]);

  // Select keypoints strictly among valid (non-missing) indices
  const priDotIndices = useMemo(() => {
    if (validIndices.length === 0) return [];
    const localChosen = selectKeypointIndices(validPriVals, resolvedMaxDots);
    return localChosen.map((k) => validIndices[k]);
  }, [validIndices, validPriVals, resolvedMaxDots]);

  const secDotIndices = useMemo(() => {
    if (!validSec || isConstantSecGoal || validIndices.length === 0) return [];
    const vals = validIndices.map((i) => validSec[i]);
    const localChosen = selectKeypointIndices(vals, Math.max(7, Math.round(resolvedMaxDots * 0.85)));
    return localChosen.map((k) => validIndices[k]);
  }, [validSec, isConstantSecGoal, validIndices, resolvedMaxDots]);

  const priDotPts = useMemo(() => priDotIndices.map((idx) => priPts[idx]), [priDotIndices, priPts]);
  const priDotVals = useMemo(() => priDotIndices.map((idx) => safeSeries[idx]), [priDotIndices, safeSeries]);
  const secDotPts = useMemo(
    () => (secPts ? secDotIndices.map((idx) => secPts[idx]) : []),
    [secDotIndices, secPts]
  );
  const secDotVals = useMemo(
    () => (validSec ? secDotIndices.map((idx) => validSec[idx]) : []),
    [secDotIndices, validSec]
  );

  const meanY = Math.max(padT + 4, Math.min(padT + plotH - 4, mapPriY(resolvedMean)));
  const meanBadgeText = `${meanPrefix} ${formatExactPointValue(resolvedMean)}${unit ? ` ${unit}` : ""}`;
  const rightTailNearMean = useMemo(() => {
    const tailStart = Math.max(0, Math.floor(validIndices.length * 0.82));
    return validIndices.slice(tailStart).some((idx) => Math.abs(priPts[idx].y - meanY) < 13);
  }, [validIndices, priPts, meanY]);

  const { priLabels, secLabels } = useMemo(() => {
    const sharedOccupied: LabelBox[] = [];
    if (showMeanLine && validIndices.length >= 2) {
      const badgeW = meanBadgeText.length * 6.4 + 10;
      sharedOccupied.push({
        x: rightTailNearMean ? padL + 4 : W - padR - badgeW - 4,
        y: meanY - 14,
        w: badgeW,
        h: 13,
      });
    }
    const bounds = {
      minX: padL + 2,
      maxX: useDualAxis ? W - padR - 4 : W - 4,
      minY: hasLegend ? 15 : 3,
      maxY: H - 19,
    };
    const pLabels = placePointValueLabels({
      pts: priDotPts,
      values: priDotVals,
      fontSize: 9.8,
      bounds,
      otherCurvePts: secDotPts.length > 0 ? secDotPts : null,
      occupied: sharedOccupied,
    });
    const sLabels =
      secDotPts.length > 0 && secDotVals.length > 0
        ? placePointValueLabels({
            pts: secDotPts,
            values: secDotVals,
            fontSize: 9.2,
            bounds,
            otherCurvePts: priDotPts,
            occupied: sharedOccupied,
          })
        : [];
    return { priLabels: pLabels, secLabels: sLabels };
  }, [
    priDotPts,
    priDotVals,
    secDotPts,
    secDotVals,
    showMeanLine,
    validIndices.length,
    meanBadgeText,
    rightTailNearMean,
    meanY,
    useDualAxis,
    padL,
    padR,
    W,
    H,
    hasLegend,
  ]);

  const animKey = useMemo(() => {
    const first = validPriVals[0]?.toFixed(1) ?? "0";
    const mid = validPriVals[Math.floor(validPriVals.length / 2)]?.toFixed(1) ?? "0";
    const last = validPriVals[validPriVals.length - 1]?.toFixed(1) ?? "0";
    const secTag =
      validSec && validSecVals.length > 0
        ? `${validSecVals[0]?.toFixed(1)}-${validSecVals[validSecVals.length - 1]?.toFixed(1)}`
        : "none";
    return `${nTotal}-${validIndices.length}-${first}-${mid}-${last}-${secTag}-${color}`;
  }, [nTotal, validIndices.length, validPriVals, validSec, validSecVals, color]);

  const yTicks = priScale.ticks.map((val, k) => {
    const frac = k / Math.max(1, priScale.ticks.length - 1);
    const secVal = secScale.ticks[k] ?? secMax - frac * secDenom;
    return { y: padT + frac * plotH, val, secVal };
  });

  const resolvedLabels =
    labels && labels.length > 0 ? labels : safeSeries.map((_, i) => `${i + 1}`);
  const effectiveXTicks =
    xAxisTickOverride && xAxisTickOverride.length >= 2
      ? xAxisTickOverride.length
      : Math.min(xTickCount, Math.max(1, resolvedLabels.length));
  const xTicks =
    nTotal === 0
      ? []
      : Array.from({ length: effectiveXTicks }, (_, k) => {
          const frac = k / Math.max(1, effectiveXTicks - 1);
          if (xAxisTickOverride && xAxisTickOverride.length >= 2) {
            return { x: padL + frac * plotW, text: xAxisTickOverride[k] };
          }
          const idx = Math.round(frac * (resolvedLabels.length - 1));
          return { x: mapX(idx), text: resolvedLabels[idx] };
        });

  const findNearestValidIndex = (rawIdx: number): number | null => {
    if (validIndices.length === 0) return null;
    if (!isMissingAt(rawIdx)) return rawIdx;
    let best = validIndices[0];
    let bestDist = Math.abs(best - rawIdx);
    for (const vIdx of validIndices) {
      const d = Math.abs(vIdx - rawIdx);
      if (d < bestDist) {
        best = vIdx;
        bestDist = d;
      }
    }
    return best;
  };

  const activeIdx =
    hoverIdx !== null && !isMissingAt(hoverIdx)
      ? hoverIdx
      : resolvedLockedIdx !== null &&
        resolvedLockedIdx >= 0 &&
        resolvedLockedIdx < nTotal &&
        !isMissingAt(resolvedLockedIdx)
      ? resolvedLockedIdx
      : null;
  const isShowingLocked = hoverIdx === null && activeIdx !== null && activeIdx === resolvedLockedIdx;

  void showDots;

  // Honest Empty State (Zero fabricated demo curve!)
  if (validIndices.length === 0) {
    return (
      <div
        ref={ref}
        className={`relative w-full flex flex-col items-center justify-center rounded-xl border border-dashed ${
          fillContainer ? "h-full min-h-[110px]" : ""
        }`}
        style={{
          ...(fillContainer ? {} : { height }),
          borderColor: "var(--outline)",
          background: "rgba(255,255,255,0.015)",
        }}
      >
        <div className="text-[12.5px] font-medium" style={{ color: "var(--text-sub)" }}>
          {emptyText}
        </div>
        <div className="text-[11px] mono mt-1" style={{ color: "var(--text-muted)" }}>
          --
        </div>
      </div>
    );
  }

  return (
    <div
      ref={ref}
      className={`relative w-full ${fillContainer ? "h-full min-h-[96px]" : ""}`}
      style={fillContainer ? undefined : { height }}
    >
      {/* Top-Right Hover / Locked Focus Pill OR Clean Legend */}
      {activeIdx !== null && safeSeries[activeIdx] !== undefined ? (
        <div
          className="absolute top-0.5 right-2 z-10 px-2.5 py-1 rounded-lg text-[11px] mono font-medium pointer-events-none border shadow-lg flex items-center gap-1.5"
          style={{
            background: "var(--surface-hi)",
            borderColor: isShowingLocked ? "var(--secondary)" : "var(--outline-hover)",
            color: "var(--text-main)",
          }}
        >
          {isShowingLocked && (
            <span
              className="w-1.5 h-1.5 rounded-full shrink-0"
              style={{ background: "var(--secondary)" }}
            />
          )}
          <span style={{ color: "var(--text-sub)" }}>
            {resolvedLabels[Math.min(activeIdx, resolvedLabels.length - 1)] || `#${activeIdx + 1}`}
          </span>
          {" · "}
          {primaryLegend ? <span className="opacity-75">{primaryLegend} </span> : null}
          <strong style={{ color }}>{formatExactPointValue(safeSeries[activeIdx])}</strong>
          {unit ? <span className="opacity-75"> {unit}</span> : null}
          {validSec && validSec[activeIdx] !== undefined && (
            <>
              {" · "}
              {secondaryLegend ? <span className="opacity-75">{secondaryLegend} </span> : null}
              <strong style={{ color: secondaryColor }}>
                {formatExactPointValue(validSec[activeIdx])}
              </strong>
              {secondaryUnit || unit ? (
                <span className="opacity-75"> {secondaryUnit ?? unit}</span>
              ) : null}
            </>
          )}
        </div>
      ) : primaryLegend || secondaryLegend ? (
        <div
          className="absolute top-0 z-10 flex items-center gap-3 text-[10.5px] mono pointer-events-none"
          style={{ right: useDualAxis ? 42 : 8 }}
        >
          {primaryLegend && (
            <span className="flex items-center gap-1.5" style={{ color: "var(--text-sub)" }}>
              <span className="w-2 h-2 rounded-full inline-block" style={{ background: color }} />
              {primaryLegend}
            </span>
          )}
          {secondaryLegend && validSec && (
            <span className="flex items-center gap-1.5" style={{ color: "var(--text-sub)" }}>
              <span className="w-2 h-0.5 rounded-full inline-block" style={{ background: secondaryColor }} />
              {secondaryLegend}
            </span>
          )}
        </div>
      ) : null}

      <svg
        key={animKey}
        width={W}
        height={H}
        viewBox={`0 0 ${W} ${H}`}
        className="w-full h-full overflow-visible select-none cursor-crosshair"
        onMouseMove={(e) => {
          if (nTotal <= 0) return;
          const rect = e.currentTarget.getBoundingClientRect();
          const relX = e.clientX - rect.left;
          const clamped = Math.max(padL, Math.min(W - padR, relX));
          const rawIdx =
            nTotal <= 1
              ? 0
              : Math.round(((clamped - padL) / plotW) * (nTotal - 1));
          const clampedIdx = Math.max(0, Math.min(nTotal - 1, rawIdx));
          setHoverIdx(isMissingAt(clampedIdx) ? null : clampedIdx);
        }}
        onMouseLeave={() => setHoverIdx(null)}
        onClick={(e) => {
          if (nTotal <= 0) return;
          const rect = e.currentTarget.getBoundingClientRect();
          const relX = e.clientX - rect.left;
          const clamped = Math.max(padL, Math.min(W - padR, relX));
          const rawIdx =
            nTotal <= 1
              ? 0
              : Math.round(((clamped - padL) / plotW) * (nTotal - 1));
          const nearest = findNearestValidIndex(Math.max(0, Math.min(nTotal - 1, rawIdx)));
          if (nearest !== null) {
            setResolvedLockedIdx(resolvedLockedIdx === nearest ? null : nearest);
          }
        }}
      >
        <defs>
          <linearGradient id={`pri-grad-${uid}`} x1="0" y1="0" x2="0" y2="1">
            <stop offset="0%" stopColor={color} stopOpacity="0.24" />
            <stop offset="68%" stopColor={color} stopOpacity="0.06" />
            <stop offset="100%" stopColor={color} stopOpacity="0.0" />
          </linearGradient>
        </defs>

        {/* Precision Hairline Reference Grid & Y-Axis Ticks */}
        {yTicks.map((t, idx) => (
          <g key={idx}>
            <line
              x1={padL}
              y1={t.y}
              x2={W - padR}
              y2={t.y}
              stroke="var(--outline-soft)"
              strokeWidth="1"
              strokeDasharray={idx === yTicks.length - 1 ? undefined : "2 4"}
            />
            <text
              x={padL - 7}
              y={t.y + 3.5}
              textAnchor="end"
              fontSize="10.5"
              fill="var(--text-muted)"
              className="mono"
            >
              {formatAxisNumber(t.val)}
            </text>
            {useDualAxis && (
              <text
                x={W - padR + 7}
                y={t.y + 3.5}
                textAnchor="start"
                fontSize="10"
                fill={secondaryColor}
                fillOpacity="0.72"
                className="mono"
              >
                {formatAxisNumber(t.secVal)}
              </text>
            )}
          </g>
        ))}

        {/* Missing / Unworn Day Gap Bands (Honest Discontinuity!) */}
        {missingBands.map((band, bi) => (
          <g key={`miss-${bi}`}>
            <rect
              x={band.x1}
              y={padT}
              width={Math.max(3, band.x2 - band.x1)}
              height={plotH}
              fill="rgba(152, 157, 170, 0.065)"
              rx={2}
            />
            <line
              x1={band.x1}
              y1={padT}
              x2={band.x1}
              y2={padT + plotH}
              stroke="rgba(152, 157, 170, 0.16)"
              strokeDasharray="2 3"
              strokeWidth="0.9"
            />
          </g>
        ))}

        {/* Segmented Vertical Luminosity Area Fill */}
        {priSegments.map(
          (seg, si) =>
            seg.areaD && (
              <path
                key={`area-${si}`}
                d={seg.areaD}
                fill={`url(#pri-grad-${uid})`}
                className={skipAnim ? "" : "telemetry-area-reveal"}
              />
            )
        )}

        {/* Segmented Secondary Monotone Spline */}
        {secSegments.map((seg, si) => (
          <path
            key={`sec-${si}`}
            d={seg.lineD}
            fill="none"
            stroke={secondaryColor}
            strokeOpacity={isConstantSecGoal ? "0.48" : "0.72"}
            strokeWidth={isConstantSecGoal ? "1.4" : "1.7"}
            strokeDasharray={isConstantSecGoal ? "4 4" : undefined}
            strokeLinecap="round"
            pathLength={isConstantSecGoal ? undefined : 1}
            className={skipAnim || isConstantSecGoal ? "" : "telemetry-curve-draw-sec"}
          />
        ))}

        {/* Segmented Primary Monotone Spline with Soft Glow */}
        {priSegments.map(
          (seg, si) =>
            seg.lineD && (
              <g key={`pri-${si}`}>
                <path
                  d={seg.lineD}
                  fill="none"
                  stroke={color}
                  strokeOpacity="0.2"
                  strokeWidth={nTotal > 80 ? "3.8" : "4.8"}
                  strokeLinecap="round"
                  pathLength={1}
                  className={skipAnim ? "" : "telemetry-curve-draw"}
                />
                <path
                  d={seg.lineD}
                  fill="none"
                  stroke={color}
                  strokeWidth={nTotal > 80 ? "1.8" : "2.1"}
                  strokeLinecap="round"
                  pathLength={1}
                  className={skipAnim ? "" : "telemetry-curve-draw"}
                />
              </g>
            )
        )}

        {/* Horizontal Mean Reference Line Across Plot */}
        {showMeanLine && validIndices.length >= 2 && (
          <g>
            <line
              x1={padL}
              y1={meanY}
              x2={W - padR}
              y2={meanY}
              stroke="var(--text-main)"
              strokeOpacity="0.48"
              strokeWidth="1.2"
              strokeDasharray="6 3"
            />
            <text
              x={rightTailNearMean ? padL + 5 : W - padR - 4}
              y={Math.max(padT + 10, meanY - 4)}
              textAnchor={rightTailNearMean ? "start" : "end"}
              fontSize="9.5"
              fontWeight="600"
              fill="var(--text-main)"
              fillOpacity="0.86"
              className="mono"
              style={{
                paintOrder: "stroke",
                stroke: "var(--surface)",
                strokeWidth: 3.4,
                strokeLinejoin: "round",
              }}
            >
              {meanBadgeText}
            </text>
          </g>
        )}

        {/* Secondary Curve Plotted Dots + Exact Numeric Labels */}
        {secPts &&
          validSec &&
          validIndices.length > 0 &&
          (isConstantSecGoal ? (
            <text
              x={W - padR - 2}
              y={Math.max(padT + 10, secPts[validIndices[validIndices.length - 1]].y - 5)}
              textAnchor="end"
              fontSize="9.5"
              fontWeight="600"
              fill={secondaryColor}
              className="mono"
              style={{
                paintOrder: "stroke",
                stroke: "var(--surface)",
                strokeWidth: 3,
                strokeLinejoin: "round",
              }}
            >
              {formatExactPointValue(validSec[validIndices[0]])}
            </text>
          ) : (
            secDotPts.map((pt, i) => {
              const rawIdx = secDotIndices[i];
              const lbl = secLabels[i];
              const isFocused = activeIdx === rawIdx;
              return (
                <g key={`sec-pt-${rawIdx}`} className={skipAnim ? "" : "telemetry-dot-reveal"}>
                  <circle
                    cx={pt.x}
                    cy={pt.y}
                    r={isFocused ? "3.6" : "2.3"}
                    fill="var(--surface)"
                    stroke={secondaryColor}
                    strokeWidth="1.5"
                  />
                  {lbl && (
                    <text
                      x={lbl.x}
                      y={lbl.y}
                      textAnchor="middle"
                      fontSize={isFocused ? "10.5" : "9.2"}
                      fontWeight={isFocused ? "700" : "600"}
                      fill={secondaryColor}
                      fillOpacity={isFocused ? 1 : 0.88}
                      className="mono"
                      style={{
                        paintOrder: "stroke",
                        stroke: "var(--surface)",
                        strokeWidth: 3.2,
                        strokeLinejoin: "round",
                      }}
                    >
                      {lbl.text}
                    </text>
                  )}
                </g>
              );
            })
          ))}

        {/* Primary Curve Plotted Keypoint Dots + Permanent Exact Numeric Values */}
        {priDotPts.map((pt, i) => {
          const rawIdx = priDotIndices[i];
          const lbl = priLabels[i];
          const isFocused = activeIdx === rawIdx;
          return (
            <g key={`pri-pt-${rawIdx}`} className={skipAnim ? "" : "telemetry-dot-reveal"}>
              <circle
                cx={pt.x}
                cy={pt.y}
                r={isFocused ? "4.1" : "2.5"}
                fill={isFocused ? color : "var(--surface)"}
                stroke={color}
                strokeWidth="1.65"
              />
              {lbl && (
                <text
                  x={lbl.x}
                  y={lbl.y}
                  textAnchor="middle"
                  fontSize={isFocused ? "11" : "9.8"}
                  fontWeight={isFocused ? "700" : "600"}
                  fill={isFocused ? color : "var(--text-main)"}
                  fillOpacity={isFocused ? 1 : 0.94}
                  className="mono"
                  style={{
                    paintOrder: "stroke",
                    stroke: "var(--surface)",
                    strokeWidth: 3.4,
                    strokeLinejoin: "round",
                  }}
                >
                  {lbl.text}
                </text>
              )}
            </g>
          );
        })}

        {/* Interactive Crosshair & Click-Locked Focus Marker */}
        {activeIdx !== null && priPts[activeIdx] && (
          <g>
            <line
              x1={priPts[activeIdx].x}
              y1={padT}
              x2={priPts[activeIdx].x}
              y2={padT + plotH}
              stroke={isShowingLocked ? "var(--secondary)" : "var(--text-muted)"}
              strokeOpacity={isShowingLocked ? "0.7" : "0.55"}
              strokeWidth={isShowingLocked ? "1.25" : "1"}
              strokeDasharray="2 2"
            />
            {secPts && secPts[activeIdx] && (
              <circle
                cx={secPts[activeIdx].x}
                cy={secPts[activeIdx].y}
                r="3.6"
                fill={secondaryColor}
                stroke="var(--surface)"
                strokeWidth="1.6"
              />
            )}
            <circle
              cx={priPts[activeIdx].x}
              cy={priPts[activeIdx].y}
              r={isShowingLocked ? "4.8" : "4.2"}
              fill={isShowingLocked ? "var(--secondary)" : color}
              stroke="var(--surface)"
              strokeWidth="2"
            />
          </g>
        )}

        {/* Garmin-Style X-Axis Interval Marker Dots & Timestamps */}
        {xTicks.map((xt, idx) => (
          <g key={idx}>
            <circle
              cx={xt.x}
              cy={padT + plotH}
              r="2"
              fill="var(--text-muted)"
              fillOpacity="0.6"
            />
            <text
              x={xt.x}
              y={H - 4}
              textAnchor={idx === 0 ? "start" : idx === xTicks.length - 1 ? "end" : "middle"}
              fontSize="10.5"
              fill="var(--text-muted)"
              className="mono"
            >
              {xt.text}
            </text>
          </g>
        ))}
      </svg>
    </div>
  );
}

/**
 * 28-Day Nightly HRV Baseline Corridor with Smooth Monotone Spline Band, Hover Scrubber & Reveal Animation.
 */
export function HrvCorridorChart({
  points,
  height = 164,
  fillContainer = false,
  meanPrefix = "均值",
}: {
  points: HrvBaselinePoint[];
  xAxisTickOverride?: string[];
  height?: number;
  fillContainer?: boolean;
  meanPrefix?: string;
}) {
  const [hoverIdx, setHoverIdx] = useState<number | null>(null);
  const { ref, w: W, h: measuredH } = useMeasuredSize(620, height);
  const H = fillContainer ? measuredH : height;
  const uid = useId().replace(/:/g, "");
  const skipAnim = shouldSkipChartAnimation();

  const safe =
    points.length >= 2
      ? points
      : [
          { date: "12/01", value: 46, baselineLow: 42, baselineHigh: 54 },
          { date: "12/15", value: 50, baselineLow: 42, baselineHigh: 54 },
          { date: "12/29", value: 48, baselineLow: 42, baselineHigh: 54 },
        ];

  const animKey = useMemo(
    () => `hrv-${safe.length}-${safe[0]?.value}-${safe[safe.length - 1]?.value}`,
    [safe]
  );

  const padL = 36;
  const padR = 16;
  const padT = 18;
  const padB = 24;
  const plotW = Math.max(40, W - padL - padR);
  const plotH = Math.max(36, H - padT - padB);

  const rawMinHrv = Math.min(...safe.map((p) => Math.min(p.value, p.baselineLow)));
  const rawMaxHrv = Math.max(...safe.map((p) => Math.max(p.value, p.baselineHigh)));
  const hrvScale = useMemo(
    () => computeNiceAxisScale(rawMinHrv, rawMaxHrv, 4, "ms"),
    [rawMinHrv, rawMaxHrv]
  );
  const minV = hrvScale.min;
  const maxV = hrvScale.max;
  const denom = Math.max(1, maxV - minV);
  const mapX = (i: number) => padL + (i / Math.max(1, safe.length - 1)) * plotW;
  const mapY = (v: number) => padT + plotH - ((v - minV) / denom) * plotH;

  const hrvMean = useMemo(
    () => safe.reduce((acc, p) => acc + p.value, 0) / Math.max(1, safe.length),
    [safe]
  );
  const hrvMeanY = mapY(hrvMean);
  const hrvMeanText = `${meanPrefix} ${Math.round(hrvMean)} ms`;

  const upperPts: Point2D[] = safe.map((p, i) => ({ x: mapX(i), y: mapY(p.baselineHigh) }));
  const lowerPts: Point2D[] = safe.map((p, i) => ({ x: mapX(i), y: mapY(p.baselineLow) }));
  const valPts: Point2D[] = safe.map((p, i) => ({ x: mapX(i), y: mapY(p.value) }));

  const hrvPointLabels = useMemo(() => {
    const occ: LabelBox[] = [
      { x: W - padR - (hrvMeanText.length * 6.2 + 8), y: hrvMeanY - 13, w: hrvMeanText.length * 6.2 + 8, h: 12 },
    ];
    return placePointValueLabels({
      pts: valPts,
      values: safe.map((p) => p.value),
      fontSize: 9.5,
      bounds: { minX: padL + 2, maxX: W - padR - 2, minY: 2, maxY: H - 16 },
      occupied: occ,
    });
  }, [valPts, safe, padL, padR, W, H, hrvMeanText, hrvMeanY]);

  const upperSpline = buildMonotoneSplinePath(upperPts);
  const lowerReverseSpline = buildMonotoneReverseSegments(lowerPts);
  const corridorD = `${upperSpline} ${lowerReverseSpline} Z`;
  const lineD = buildMonotoneSplinePath(valPts);
  const areaD = `${lineD} L ${valPts[valPts.length - 1].x.toFixed(2)} ${(padT + plotH).toFixed(
    2
  )} L ${valPts[0].x.toFixed(2)} ${(padT + plotH).toFixed(2)} Z`;

  const yVals = hrvScale.ticks;

  return (
    <div
      ref={ref}
      className={`relative w-full ${fillContainer ? "h-full min-h-[135px]" : ""}`}
      style={fillContainer ? undefined : { height }}
    >
      {hoverIdx !== null && safe[hoverIdx] && (
        <div
          className="absolute top-0 right-2 z-10 px-2.5 py-1 rounded-lg text-[10.5px] mono border pointer-events-none shadow-md"
          style={{
            background: "var(--surface-hi)",
            borderColor: "var(--outline-hover)",
            color: "var(--text-main)",
          }}
        >
          <span style={{ color: "var(--text-sub)" }}>{safe[hoverIdx].date}</span>
          {" · HRV "}
          <strong style={{ color: "var(--secondary)" }}>{safe[hoverIdx].value} ms</strong>
          <span style={{ color: "var(--text-sub)" }}>
            {" "}
            ({safe[hoverIdx].baselineLow}–{safe[hoverIdx].baselineHigh})
          </span>
        </div>
      )}

      <svg
        key={animKey}
        width={W}
        height={H}
        viewBox={`0 0 ${W} ${H}`}
        className="w-full h-full overflow-visible select-none"
        onMouseMove={(e) => {
          const rect = e.currentTarget.getBoundingClientRect();
          const relX = Math.max(padL, Math.min(W - padR, e.clientX - rect.left));
          const idx = Math.round(((relX - padL) / plotW) * (safe.length - 1));
          setHoverIdx(Math.max(0, Math.min(safe.length - 1, idx)));
        }}
        onMouseLeave={() => setHoverIdx(null)}
      >
        <defs>
          <linearGradient id={`hrv-band-${uid}`} x1="0" y1="0" x2="0" y2="1">
            <stop offset="0%" stopColor="#4EDEA3" stopOpacity="0.18" />
            <stop offset="100%" stopColor="#4EDEA3" stopOpacity="0.06" />
          </linearGradient>
          <linearGradient id={`hrv-fill-${uid}`} x1="0" y1="0" x2="0" y2="1">
            <stop offset="0%" stopColor="#4EDEA3" stopOpacity="0.20" />
            <stop offset="100%" stopColor="#4EDEA3" stopOpacity="0.0" />
          </linearGradient>
        </defs>

        {yVals.map((val, idx) => (
          <g key={idx}>
            <line
              x1={padL}
              y1={mapY(val)}
              x2={W - padR}
              y2={mapY(val)}
              stroke="var(--outline-soft)"
              strokeDasharray={idx === yVals.length - 1 ? undefined : "2 4"}
            />
            <text
              x={padL - 6}
              y={mapY(val) + 3.5}
              textAnchor="end"
              fontSize="10"
              fill="var(--text-muted)"
              className="mono"
            >
              {Math.round(val)}
            </text>
          </g>
        ))}

        {/* Smooth Monotone Baseline Recovery Tunnel */}
        <path
          d={corridorD}
          fill={`url(#hrv-band-${uid})`}
          stroke="rgba(78, 222, 163, 0.28)"
          strokeWidth="1"
          className={skipAnim ? "" : "telemetry-area-reveal"}
        />
        <path
          d={areaD}
          fill={`url(#hrv-fill-${uid})`}
          className={skipAnim ? "" : "telemetry-area-reveal"}
        />

        {/* Smooth Monotone HRV Spline with Soft Glow + Progressive Draw */}
        <path
          d={lineD}
          fill="none"
          stroke="var(--secondary)"
          strokeOpacity="0.22"
          strokeWidth="4.5"
          strokeLinecap="round"
          pathLength={1}
          className={skipAnim ? "" : "telemetry-curve-draw"}
        />
        <path
          d={lineD}
          fill="none"
          stroke="var(--secondary)"
          strokeWidth="2.1"
          strokeLinecap="round"
          pathLength={1}
          className={skipAnim ? "" : "telemetry-curve-draw"}
        />

        {/* 28-Day HRV Horizontal Mean Reference Line */}
        <g>
          <line
            x1={padL}
            y1={hrvMeanY}
            x2={W - padR}
            y2={hrvMeanY}
            stroke="var(--text-main)"
            strokeOpacity="0.5"
            strokeWidth="1.2"
            strokeDasharray="6 3"
          />
          <text
            x={W - padR - 3}
            y={Math.max(padT + 9, hrvMeanY - 3.5)}
            textAnchor="end"
            fontSize="9.2"
            fontWeight="600"
            fill="var(--text-main)"
            fillOpacity="0.88"
            className="mono"
            style={{
              paintOrder: "stroke",
              stroke: "var(--surface)",
              strokeWidth: 3.2,
              strokeLinejoin: "round",
            }}
          >
            {hrvMeanText}
          </text>
        </g>

        {safe.map((p, i) => {
          const inTunnel = p.value >= p.baselineLow && p.value <= p.baselineHigh;
          const isLabelTick = i % 4 === 0 || i === safe.length - 1;
          const lbl = hrvPointLabels[i];
          const isHovered = hoverIdx === i;
          return (
            <g key={i}>
              <circle
                cx={valPts[i].x}
                cy={valPts[i].y}
                r={isHovered ? "3.8" : i === safe.length - 1 ? "3.1" : "2.4"}
                fill={inTunnel ? "var(--secondary)" : "var(--tertiary)"}
                stroke="var(--surface)"
                strokeWidth="1.3"
                className={skipAnim ? "" : "telemetry-dot-reveal"}
              />
              {lbl && (
                <text
                  x={lbl.x}
                  y={lbl.y}
                  textAnchor="middle"
                  fontSize={isHovered ? "10.5" : "9.5"}
                  fontWeight={isHovered || i === safe.length - 1 ? "700" : "600"}
                  fill={inTunnel ? "var(--text-main)" : "var(--tertiary)"}
                  fillOpacity={isHovered || i === safe.length - 1 ? 1 : 0.9}
                  className="mono"
                  style={{
                    paintOrder: "stroke",
                    stroke: "var(--surface)",
                    strokeWidth: 3.2,
                    strokeLinejoin: "round",
                  }}
                >
                  {lbl.text}
                </text>
              )}
              {isLabelTick && (
                <text
                  x={valPts[i].x}
                  y={H - 4}
                  textAnchor={i === 0 ? "start" : i === safe.length - 1 ? "end" : "middle"}
                  fontSize="10"
                  fill="var(--text-muted)"
                  className="mono"
                >
                  {p.date}
                </text>
              )}
            </g>
          );
        })}

        {hoverIdx !== null && valPts[hoverIdx] && (
          <g>
            <line
              x1={valPts[hoverIdx].x}
              y1={padT}
              x2={valPts[hoverIdx].x}
              y2={padT + plotH}
              stroke="var(--secondary)"
              strokeOpacity="0.45"
              strokeDasharray="2 2"
            />
            <circle
              cx={valPts[hoverIdx].x}
              cy={valPts[hoverIdx].y}
              r="4"
              fill="var(--secondary)"
              stroke="var(--surface)"
              strokeWidth="1.8"
            />
          </g>
        )}
      </svg>
    </div>
  );
}

/**
 * Haversine distance in kilometers between two GPS points.
 */
function haversineKm(a: RoutePoint, b: RoutePoint): number {
  const R = 6371;
  const dLat = ((b.lat - a.lat) * Math.PI) / 180;
  const dLon = ((b.lon - a.lon) * Math.PI) / 180;
  const lat1 = (a.lat * Math.PI) / 180;
  const lat2 = (b.lat * Math.PI) / 180;
  const h =
    Math.sin(dLat * 0.5) * Math.sin(dLat * 0.5) +
    Math.cos(lat1) * Math.cos(lat2) * Math.sin(dLon * 0.5) * Math.sin(dLon * 0.5);
  return 2 * R * Math.asin(Math.min(1, Math.sqrt(h)));
}

/**
 * Dual-Colored GPS Movement Track with Authentic Cumulative Distance Milestones (ZERO fake 3K/6K/9K!).
 */
export function GpsRouteCanvas({
  points,
  colorMode,
  totalDistanceKm,
}: {
  points: RoutePoint[];
  colorMode: "pace" | "hr";
  totalDistanceKm?: number;
}) {
  if (points.length < 2) return null;
  const skipAnim = shouldSkipChartAnimation();
  const W = 440;
  const H = 220;
  const pad = 22;
  const lats = points.map((p) => p.lat);
  const lons = points.map((p) => p.lon);
  const minLat = Math.min(...lats);
  const maxLat = Math.max(...lats);
  const minLon = Math.min(...lons);
  const maxLon = Math.max(...lons);
  const dLat = Math.max(0.0001, maxLat - minLat);
  const dLon = Math.max(0.0001, maxLon - minLon);

  const mapPt = (p: RoutePoint) => ({
    x: pad + ((p.lon - minLon) / dLon) * (W - pad * 2),
    y: H - pad - ((p.lat - minLat) / dLat) * (H - pad * 2),
  });

  const metricVals = points.map((p) => (colorMode === "pace" ? p.speedMps : p.hr));
  const mMin = Math.min(...metricVals);
  const mMax = Math.max(...metricVals);
  const mSpan = Math.max(0.1, mMax - mMin);

  const segColor = (val: number) => {
    const t = (val - mMin) / mSpan;
    if (colorMode === "pace") {
      return t > 0.66 ? "#3DD69C" : t > 0.33 ? "#E0A150" : "#FF5541";
    }
    return t > 0.66 ? "#FF5541" : t > 0.33 ? "#E0A150" : "#3DD69C";
  };

  // Compute authentic cumulative distance and place ONLY real completed integer km markers
  const cumRaw: number[] = [0];
  for (let i = 1; i < points.length; i++) {
    cumRaw.push(cumRaw[i - 1] + haversineKm(points[i - 1], points[i]));
  }
  const rawTotal = cumRaw[cumRaw.length - 1];
  const authTotal =
    typeof totalDistanceKm === "number" && totalDistanceKm > 0.05 ? totalDistanceKm : rawTotal;
  const scale = rawTotal > 0.01 ? authTotal / rawTotal : 0;

  const milestones: Array<{ pt: Point2D; km: string }> = [];
  if (authTotal >= 1.1) {
    const stepKm = authTotal >= 18 ? 3 : authTotal >= 8 ? 2 : 1;
    let nextKm = stepKm;
    for (let i = 1; i < points.length && nextKm <= authTotal - 0.12 && milestones.length < 6; i++) {
      const distHere =
        scale > 0
          ? cumRaw[i] * scale
          : (i / Math.max(1, points.length - 1)) * authTotal;
      if (distHere >= nextKm) {
        milestones.push({ pt: mapPt(points[i]), km: `${nextKm}K` });
        nextKm += stepKm;
      }
    }
  }

  const first = mapPt(points[0]);
  const last = mapPt(points[points.length - 1]);
  const animSig = `${points.length}-${colorMode}-${points[0].lat.toFixed(4)}-${authTotal.toFixed(2)}`;

  return (
    <svg
      key={animSig}
      viewBox={`0 0 ${W} ${H}`}
      className="w-full h-full min-h-[160px] rounded-xl bg-[#0D1016] border border-white/[0.06]"
    >
      <defs>
        <pattern id="mapGrid" width="24" height="24" patternUnits="userSpaceOnUse">
          <path d="M 24 0 L 0 0 0 24" fill="none" stroke="rgba(255,255,255,0.035)" strokeWidth="1" />
        </pattern>
      </defs>
      <rect width={W} height={H} fill="url(#mapGrid)" />
      {points.slice(0, -1).map((pt, i) => {
        const a = mapPt(pt);
        const b = mapPt(points[i + 1]);
        const val = colorMode === "pace" ? pt.speedMps : pt.hr;
        return (
          <line
            key={i}
            x1={a.x}
            y1={a.y}
            x2={b.x}
            y2={b.y}
            stroke={segColor(val)}
            strokeWidth="3.4"
            strokeLinecap="round"
            className={skipAnim ? "" : "gps-seg-reveal"}
            style={
              skipAnim
                ? undefined
                : { animationDelay: `${Math.round((i / Math.max(1, points.length - 1)) * 460)}ms` }
            }
          />
        );
      })}
      {milestones.map((mk, idx) => (
        <g key={idx} className={skipAnim ? "" : "telemetry-dot-reveal"}>
          <circle cx={mk.pt.x} cy={mk.pt.y} r="7.5" fill="#16181F" stroke="#E4E1E6" strokeWidth="1.1" />
          <text
            x={mk.pt.x}
            y={mk.pt.y + 2.8}
            textAnchor="middle"
            fontSize="7.5"
            fill="#E4E1E6"
            className="mono"
            fontWeight="700"
          >
            {mk.km}
          </text>
        </g>
      ))}
      <circle cx={first.x} cy={first.y} r="5.2" fill="#3DD69C" stroke="#0D0E12" strokeWidth="1.8" />
      <circle cx={last.x} cy={last.y} r="5.2" fill="#FF5541" stroke="#0D0E12" strokeWidth="1.8" />
    </svg>
  );
}
