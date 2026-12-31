import React, { useEffect, useRef, useState } from "react";
import { Activity, Heart, KeyRound, Lock, Moon, Shield, Zap } from "lucide-react";
import { motion } from "motion/react";
import { ResolvedLanguage } from "../types";
import { tr } from "../i18n";

export type GarminAuthOverlayPhase =
  | { kind: "idle" }
  | { kind: "authorizing"; endpoint: string; subtitle: string }
  | { kind: "authorizedSyncing"; endpoint: string }
  | { kind: "completed"; summary: string };

interface TelemetryChipSpec {
  id: string;
  zh: string;
  en: string;
  Icon: React.ComponentType<{ className?: string; style?: React.CSSProperties }>;
}

const TELEMETRY_CHIPS: TelemetryChipSpec[] = [
  { id: "battery", zh: "身体电量", en: "Body Battery", Icon: Zap },
  { id: "hrv", zh: "睡眠 HRV", en: "Sleep HRV", Icon: Moon },
  { id: "hr", zh: "心率压力", en: "HR & Stress", Icon: Heart },
  { id: "workout", zh: "训练记录", en: "Activities", Icon: Activity },
];

const DIAL_SIZE = 136;
const DIAL_CENTER = DIAL_SIZE / 2;
const RING_STROKE = 6.2;
const OUTER_RADIUS = (DIAL_SIZE - RING_STROKE) / 2;
const CALIBRATION_RADIUS = 52;
const TICK_OUTER_R = 60.5;

// Precompute 12 tachometer micro-ticks around the security dial (cardinals every 90 deg)
const DIAL_TICKS = Array.from({ length: 12 }, (_, step) => {
  const isCardinal = step % 3 === 0;
  const rad = step * (Math.PI / 6) - Math.PI * 0.5;
  const innerR = isCardinal ? TICK_OUTER_R - 6.2 : TICK_OUTER_R - 3.8;
  return {
    step,
    isCardinal,
    x1: DIAL_CENTER + Math.cos(rad) * innerR,
    y1: DIAL_CENTER + Math.sin(rad) * innerR,
    x2: DIAL_CENTER + Math.cos(rad) * TICK_OUTER_R,
    y2: DIAL_CENTER + Math.sin(rad) * TICK_OUTER_R,
  };
});

export function GarminAuthTransitionOverlay({
  phase,
  lang,
  reducedMotion = false,
}: {
  phase: GarminAuthOverlayPhase;
  lang: ResolvedLanguage;
  reducedMotion?: boolean;
}) {
  const isVisible = phase.kind !== "idle";
  const isSuccess = phase.kind === "authorizedSyncing" || phase.kind === "completed";
  const isCompleted = phase.kind === "completed";

  // Velocity-continuous orbital rotation ref (`apple-design` §3: freeze live presentation angle on lock, zero angle jump)
  const orbitalGroupRef = useRef<SVGGElement | null>(null);
  const spinOriginRef = useRef<number>(typeof performance !== "undefined" ? performance.now() : 0);
  const liveAngleRef = useRef<number>(-90);
  const lockedAngleRef = useRef<number | null>(null);

  const [litChipCount, setLitChipCount] = useState<number>(0);
  const [sonarBurstKey, setSonarBurstKey] = useState<number>(0);

  // Reset or trigger orbital lock + cascading telemetry pills on phase changes
  useEffect(() => {
    if (phase.kind === "idle") {
      lockedAngleRef.current = null;
      setLitChipCount(0);
      return;
    }

    if (phase.kind === "authorizing") {
      spinOriginRef.current = typeof performance !== "undefined" ? performance.now() : 0;
      liveAngleRef.current = -90;
      lockedAngleRef.current = null;
      setLitChipCount(0);
      if (orbitalGroupRef.current) {
        orbitalGroupRef.current.style.transform = "rotate(-90deg)";
      }
      return;
    }

    // `authorizedSyncing` or `completed`: freeze live orbital angle immediately so arc closes to 360° with zero jump
    if (lockedAngleRef.current === null) {
      lockedAngleRef.current = reducedMotion ? -90 : liveAngleRef.current;
      if (orbitalGroupRef.current) {
        orbitalGroupRef.current.style.transform = `rotate(${lockedAngleRef.current.toFixed(2)}deg)`;
      }
      setSonarBurstKey((k) => k + 1);
    }

    if (phase.kind === "completed" || reducedMotion) {
      setLitChipCount(TELEMETRY_CHIPS.length);
      return;
    }

    // Sequential 160ms cascade across the 4 telemetry pills (`GarminAuthTransitionOverlay.swift` parity)
    setLitChipCount(1);
    const timers: number[] = [];
    for (let count = 2; count <= TELEMETRY_CHIPS.length; count++) {
      const t = window.setTimeout(() => {
        setLitChipCount((prev) => Math.max(prev, count));
      }, (count - 1) * 160);
      timers.push(t);
    }
    return () => {
      timers.forEach((t) => window.clearTimeout(t));
    };
  }, [phase.kind, reducedMotion]);

  // 60/120fps display-synced orbital sweep during `authorizing` (mutates DOM transform directly, 0 React re-renders)
  useEffect(() => {
    if (phase.kind !== "authorizing" || reducedMotion) {
      if (orbitalGroupRef.current && lockedAngleRef.current === null) {
        orbitalGroupRef.current.style.transform = "rotate(-90deg)";
      }
      return;
    }

    let rafId = 0;
    const tick = (now: number) => {
      if (lockedAngleRef.current !== null) return;
      const elapsedSec = Math.max(0, (now - spinOriginRef.current) / 1000);
      const deg = -90 + elapsedSec * 432;
      liveAngleRef.current = deg;
      if (orbitalGroupRef.current) {
        orbitalGroupRef.current.style.transform = `rotate(${deg.toFixed(2)}deg)`;
      }
      rafId = window.requestAnimationFrame(tick);
    };
    rafId = window.requestAnimationFrame(tick);
    return () => window.cancelAnimationFrame(rafId);
  }, [phase.kind, reducedMotion]);

  if (!isVisible) return null;

  const primaryTitle =
    phase.kind === "authorizing"
      ? phase.endpoint
      : tr(lang, "授权成功", "Authorized");

  const secondarySubtitle =
    phase.kind === "authorizing"
      ? phase.subtitle
      : phase.kind === "authorizedSyncing"
      ? tr(lang, "正在同步你的全部数据", "Syncing all your telemetry")
      : phase.summary;

  const skipInitial = typeof document !== "undefined" && document.hidden;

  return (
    <motion.div
      role="status"
      aria-live="polite"
      aria-label={`${primaryTitle}，${secondarySubtitle}`}
      initial={
        skipInitial
          ? false
          : reducedMotion
          ? { opacity: 0 }
          : { opacity: 0, transform: "scale(0.972)" }
      }
      animate={{
        opacity: 1,
        transform: "scale(1)",
        transition: { duration: reducedMotion ? 0.16 : 0.22, ease: [0.23, 1, 0.32, 1] },
      }}
      exit={{
        opacity: 0,
        transform: reducedMotion ? "scale(1)" : "scale(0.982)",
        transition: { duration: 0.18, ease: [0.23, 1, 0.32, 1] },
      }}
      className="fixed inset-0 z-[90] flex flex-col items-center justify-center select-none apple-auth-scrim"
    >
      {/* Cross-Fading Carbon Red -> Garmin Emerald Atmospheric Radial Glow */}
      <div
        className="pointer-events-none absolute"
        style={{
          width: 380,
          height: 380,
          transform: "translateY(-44px)",
        }}
      >
        <div
          className="absolute inset-0 rounded-full"
          style={{
            background:
              "radial-gradient(circle, rgba(255, 85, 65, 0.22) 0%, rgba(204, 0, 0, 0.08) 46%, transparent 72%)",
            opacity: isSuccess ? 0 : 1,
            transition: "opacity 380ms cubic-bezier(0.22, 1, 0.36, 1)",
          }}
        />
        <div
          className="absolute inset-0 rounded-full"
          style={{
            background:
              "radial-gradient(circle, rgba(78, 222, 163, 0.25) 0%, rgba(0, 165, 114, 0.09) 48%, transparent 74%)",
            opacity: isSuccess ? 1 : 0,
            transition: "opacity 380ms cubic-bezier(0.22, 1, 0.36, 1)",
          }}
        />
      </div>

      {/* Center HUD Stack */}
      <div
        className="relative z-10 flex flex-col items-center gap-6 px-6"
        style={{ transform: "translateY(-10px)" }}
      >
        {/* Concentric Dual-Ring Telemetry Security Dial */}
        <div
          className="relative flex items-center justify-center"
          style={{ width: DIAL_SIZE + 36, height: DIAL_SIZE + 36 }}
        >
          {/* 1. Dual Expanding Emerald Sonar Sync Waves on Authorization Completion */}
          {isSuccess && !reducedMotion && (
            <React.Fragment key={sonarBurstKey}>
              <div
                className="pointer-events-none absolute rounded-full auth-sonar-wave-1"
                style={{
                  width: DIAL_SIZE,
                  height: DIAL_SIZE,
                  border: "2px solid rgba(78, 222, 163, 0.54)",
                }}
              />
              <div
                className="pointer-events-none absolute rounded-full auth-sonar-wave-2"
                style={{
                  width: DIAL_SIZE,
                  height: DIAL_SIZE,
                  border: "1.4px solid rgba(78, 222, 163, 0.36)",
                }}
              />
            </React.Fragment>
          )}

          {/* 2-5. Precision Vector Security Dial & Zero-Jump Orbital Lock Ring */}
          <svg
            width={DIAL_SIZE}
            height={DIAL_SIZE}
            viewBox={`0 0 ${DIAL_SIZE} ${DIAL_SIZE}`}
            className="overflow-visible"
          >
            <defs>
              <linearGradient id="auth-red-arc" x1="0%" y1="0%" x2="100%" y2="100%">
                <stop offset="0%" stopColor="#CC0000" stopOpacity="0.42" />
                <stop offset="48%" stopColor="#FF5541" stopOpacity="0.96" />
                <stop offset="82%" stopColor="#FF8B7B" stopOpacity="1" />
                <stop offset="100%" stopColor="#FF5541" stopOpacity="0.72" />
              </linearGradient>
              <linearGradient id="auth-emerald-arc" x1="0%" y1="0%" x2="100%" y2="100%">
                <stop offset="0%" stopColor="#82FFD0" />
                <stop offset="52%" stopColor="#4EDEA3" />
                <stop offset="100%" stopColor="#1CC68D" />
              </linearGradient>
              <linearGradient id="auth-check-grad" x1="0%" y1="0%" x2="100%" y2="100%">
                <stop offset="0%" stopColor="#80FFCF" />
                <stop offset="100%" stopColor="#4EDEA3" />
              </linearGradient>
            </defs>

            {/* Outer Machined Circular Track Groove */}
            <circle
              cx={DIAL_CENTER}
              cy={DIAL_CENTER}
              r={OUTER_RADIUS}
              fill="none"
              stroke="rgba(255, 255, 255, 0.09)"
              strokeWidth={RING_STROKE}
            />

            {/* Inner Calibration Ring */}
            <circle
              cx={DIAL_CENTER}
              cy={DIAL_CENTER}
              r={CALIBRATION_RADIUS}
              fill="none"
              stroke={isSuccess ? "rgba(255, 255, 255, 0.16)" : "rgba(255, 255, 255, 0.10)"}
              strokeWidth="1"
              style={{ transition: "stroke 320ms ease" }}
            />

            {/* 12 Tachometer Micro-Ticks (Cardinals illuminate in Garmin Emerald on lock) */}
            {DIAL_TICKS.map((tk) => (
              <line
                key={tk.step}
                x1={tk.x1}
                y1={tk.y1}
                x2={tk.x2}
                y2={tk.y2}
                stroke={
                  tk.isCardinal
                    ? isSuccess
                      ? "rgba(78, 222, 163, 0.34)"
                      : "rgba(255, 255, 255, 0.24)"
                    : "rgba(255, 255, 255, 0.08)"
                }
                strokeWidth={tk.isCardinal ? "1.45" : "1"}
                strokeLinecap="round"
                style={{ transition: "stroke 320ms ease" }}
              />
            ))}

            {/* Continuous Orbital Sweeping Arc -> 360° Closed Emerald Lock Ring */}
            <g
              ref={orbitalGroupRef}
              style={{
                transformOrigin: `${DIAL_CENTER}px ${DIAL_CENTER}px`,
                transform: "rotate(-90deg)",
              }}
            >
              {/* Authorizing Carbon Red Arc (72% -> 100% while cross-fading out) */}
              <circle
                cx={DIAL_CENTER}
                cy={DIAL_CENTER}
                r={OUTER_RADIUS}
                fill="none"
                stroke="url(#auth-red-arc)"
                strokeWidth={RING_STROKE}
                strokeLinecap="round"
                pathLength={1}
                strokeDasharray="1"
                strokeDashoffset={isSuccess ? 0 : 0.28}
                style={{
                  opacity: isSuccess ? 0 : 1,
                  filter: "drop-shadow(0 0 8px rgba(255, 85, 65, 0.45))",
                  transition: reducedMotion
                    ? "opacity 180ms ease"
                    : "stroke-dashoffset 380ms cubic-bezier(0.22, 1, 0.36, 1), opacity 380ms cubic-bezier(0.22, 1, 0.36, 1)",
                }}
              />

              {/* Authorized Garmin Emerald Lock Ring (72% -> 100% closed 360° circle) */}
              <circle
                cx={DIAL_CENTER}
                cy={DIAL_CENTER}
                r={OUTER_RADIUS}
                fill="none"
                stroke="url(#auth-emerald-arc)"
                strokeWidth={RING_STROKE}
                strokeLinecap="round"
                pathLength={1}
                strokeDasharray="1"
                strokeDashoffset={isSuccess ? 0 : 0.28}
                style={{
                  opacity: isSuccess ? 1 : 0,
                  filter: "drop-shadow(0 0 10px rgba(78, 222, 163, 0.48))",
                  transition: reducedMotion
                    ? "opacity 180ms ease"
                    : "stroke-dashoffset 380ms cubic-bezier(0.22, 1, 0.36, 1), opacity 380ms cubic-bezier(0.22, 1, 0.36, 1)",
                }}
              />
            </g>
          </svg>

          {/* 4. Inner Frosted Obsidian Shield Medallion */}
          <div
            className="pointer-events-none absolute rounded-full flex items-center justify-center"
            style={{
              width: 92,
              height: 92,
              background: isSuccess
                ? "radial-gradient(circle at 46% 38%, rgba(16, 42, 33, 0.94) 0%, rgba(12, 13, 17, 0.97) 78%)"
                : "radial-gradient(circle at 46% 38%, rgba(29, 21, 23, 0.94) 0%, rgba(12, 13, 17, 0.97) 78%)",
              border: isSuccess
                ? "1.1px solid rgba(78, 222, 163, 0.36)"
                : "1.1px solid rgba(255, 85, 65, 0.30)",
              boxShadow: "inset 0 1px 1px rgba(255, 255, 255, 0.16)",
              transition: "background 360ms ease, border-color 360ms ease",
            }}
          >
            {/* 6a. Center Security Lock-Shield (Blur-bridge morphs out on success) */}
            <div
              className="absolute inset-0 flex items-center justify-center"
              style={{
                opacity: isSuccess ? 0 : 1,
                transform: isSuccess
                  ? reducedMotion
                    ? "scale(1)"
                    : "scale(0.82)"
                  : "scale(1)",
                filter: isSuccess && !reducedMotion ? "blur(3px)" : "blur(0px)",
                transition: reducedMotion
                  ? "opacity 160ms ease"
                  : "opacity 220ms cubic-bezier(0.23, 1, 0.32, 1), transform 240ms cubic-bezier(0.23, 1, 0.32, 1), filter 220ms ease",
              }}
            >
              <div className="relative flex items-center justify-center">
                <Shield
                  className="w-10 h-10 text-white"
                  style={{
                    fill: "rgba(255, 255, 255, 0.94)",
                    filter: "drop-shadow(0 0 8px rgba(255, 255, 255, 0.22))",
                  }}
                />
                <Lock className="w-4 h-4 absolute text-[#111319]" style={{ strokeWidth: 2.6 }} />
              </div>
            </div>

            {/* 6b. Stroke-Drawn Emerald Checkmark Morph */}
            <svg
              width="42"
              height="42"
              viewBox="0 0 42 42"
              className="absolute overflow-visible"
              style={{
                opacity: isSuccess ? 1 : 0,
                transform: isSuccess ? "scale(1)" : "scale(0.88)",
                filter: "drop-shadow(0 0 8px rgba(78, 222, 163, 0.50))",
                transition: reducedMotion
                  ? "opacity 160ms ease"
                  : "opacity 200ms ease, transform 340ms cubic-bezier(0.22, 1.18, 0.36, 1)",
              }}
            >
              <path
                d="M 8.5 22.4 L 17.6 31.2 L 34.2 11.4"
                fill="none"
                stroke="url(#auth-check-grad)"
                strokeWidth="5.2"
                strokeLinecap="round"
                strokeLinejoin="round"
                pathLength={1}
                strokeDasharray="1"
                strokeDashoffset={isSuccess ? 0 : 1}
                style={{
                  transition: reducedMotion
                    ? "none"
                    : "stroke-dashoffset 280ms cubic-bezier(0.22, 1, 0.36, 1) 70ms",
                }}
              />
            </svg>
          </div>
        </div>

        {/* Two-Line Typography & Cascading 4-Chip Telemetry Convergence Bar */}
        <div className="flex flex-col items-center gap-4">
          <div className="flex flex-col items-center gap-1.5 text-center">
            <motion.div
              key={primaryTitle}
              initial={
                skipInitial
                  ? false
                  : reducedMotion
                  ? { opacity: 0 }
                  : { opacity: 0, transform: "translateY(6px) scale(0.97)" }
              }
              animate={{
                opacity: 1,
                transform: "translateY(0px) scale(1)",
                transition: { duration: 0.22, ease: [0.23, 1, 0.32, 1] },
              }}
              className="text-[24px] font-bold text-white"
              style={{ letterSpacing: "-0.02em", lineHeight: 1.15 }}
            >
              {primaryTitle}
            </motion.div>

            <motion.div
              key={secondarySubtitle}
              initial={
                skipInitial
                  ? false
                  : reducedMotion
                  ? { opacity: 0 }
                  : { opacity: 0, transform: "translateY(5px) scale(0.98)" }
              }
              animate={{
                opacity: 1,
                transform: "translateY(0px) scale(1)",
                transition: { duration: 0.22, ease: [0.23, 1, 0.32, 1] },
              }}
              className="text-[14.5px] font-medium"
              style={{
                color: isSuccess
                  ? isCompleted
                    ? "rgba(255, 255, 255, 0.85)"
                    : "rgba(78, 222, 163, 0.95)"
                  : "rgba(255, 255, 255, 0.64)",
              }}
            >
              {secondarySubtitle}
            </motion.div>
          </div>

          {/* Fixed-Height Bottom Status Slot (Zero Vertical Layout Shift Across Phases) */}
          <div className="h-[36px] flex items-center justify-center">
            {isSuccess ? (
              <div className="flex items-center gap-2">
                {TELEMETRY_CHIPS.map((chip, idx) => {
                  const isLit = idx < litChipCount;
                  const ChipIcon = chip.Icon;
                  return (
                    <div
                      key={chip.id}
                      className="flex items-center gap-1.5 px-3 py-1.5 rounded-full text-[11.5px] font-semibold"
                      style={{
                        background: isLit
                          ? "rgba(78, 222, 163, 0.16)"
                          : "rgba(16, 19, 25, 0.88)",
                        border: isLit
                          ? "1px solid rgba(78, 222, 163, 0.46)"
                          : "1px solid rgba(255, 255, 255, 0.11)",
                        color: isLit
                          ? "rgba(255, 255, 255, 0.94)"
                          : "rgba(255, 255, 255, 0.45)",
                        transform: isLit && !reducedMotion ? "translateY(-1px)" : "translateY(0)",
                        transition:
                          "background-color 200ms ease, border-color 200ms ease, color 200ms ease, transform 200ms cubic-bezier(0.23, 1, 0.32, 1)",
                      }}
                    >
                      <ChipIcon
                        className="w-3 h-3 shrink-0"
                        style={{
                          color: isLit ? "#4EDEA3" : "rgba(255, 255, 255, 0.38)",
                          transition: "color 200ms ease",
                        }}
                      />
                      <span>{tr(lang, chip.zh, chip.en)}</span>
                    </div>
                  );
                })}
              </div>
            ) : (
              <div
                className="flex items-center gap-2 px-3.5 py-1.5 rounded-full text-[11.5px] font-medium"
                style={{
                  background: "rgba(17, 19, 25, 0.88)",
                  border: "1px solid rgba(255, 255, 255, 0.12)",
                  color: "rgba(255, 255, 255, 0.58)",
                }}
              >
                <KeyRound className="w-3 h-3 shrink-0" style={{ color: "#FF5541" }} />
                <span>
                  {tr(
                    lang,
                    "TLS 安全通道 · 令牌加密存入本机安全会话库",
                    "TLS Secure · OAuth Session Encrypted Locally"
                  )}
                </span>
              </div>
            )}
          </div>
        </div>
      </div>
    </motion.div>
  );
}
