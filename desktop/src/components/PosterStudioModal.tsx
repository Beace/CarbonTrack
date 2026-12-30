import React, { useEffect, useRef, useState } from "react";
import { Download, X } from "lucide-react";
import { motion } from "motion/react";
import { ActivityItem, ResolvedLanguage } from "../types";
import { localizeText, muscleGroupLabel, tr } from "../i18n";
import { saveExportFile } from "../api";

type PosterStyle = "cockpit" | "editorial" | "tachometer";
type PosterThemeKey = "carbon" | "ceramic" | "obsidian" | "emerald";

const THEMES: Record<
  PosterThemeKey,
  { name: [string, string]; bg1: string; bg2: string; card: string; text: string; sub: string; accent: string; sec: string }
> = {
  carbon: {
    name: ["竞速碳黑", "Racing Carbon"],
    bg1: "#16161B",
    bg2: "#0D0D10",
    card: "#202027",
    text: "#F3F1F6",
    sub: "#9D9BA5",
    accent: "#FF5541",
    sec: "#4EDEA3",
  },
  ceramic: {
    name: ["赛道陶瓷白", "Track Ceramic"],
    bg1: "#F6F8FC",
    bg2: "#E7ECF4",
    card: "#FFFFFF",
    text: "#14161C",
    sub: "#5D6472",
    accent: "#D91E18",
    sec: "#009663",
  },
  obsidian: {
    name: ["暗金黑曜", "Obsidian Gold"],
    bg1: "#171511",
    bg2: "#0D0C0A",
    card: "#231F18",
    text: "#F7F3EB",
    sub: "#A89F8E",
    accent: "#FFB95F",
    sec: "#FF785A",
  },
  emerald: {
    name: ["极光翡翠", "Telemetry Emerald"],
    bg1: "#0F1A18",
    bg2: "#09100F",
    card: "#162623",
    text: "#EAF7F3",
    sub: "#8CA9A1",
    accent: "#4EDEA3",
    sec: "#FFB95F",
  },
};

export function PosterStudioModal({
  activity,
  userName,
  userAvatarUrl,
  deviceCode,
  regionDomain,
  lang,
  onClose,
}: {
  activity: ActivityItem;
  userName: string;
  userAvatarUrl?: string | null;
  deviceCode: string;
  regionDomain: string;
  lang: ResolvedLanguage;
  onClose: () => void;
}) {
  const [style, setStyle] = useState<PosterStyle>("cockpit");
  const [themeKey, setThemeKey] = useState<PosterThemeKey>("carbon");
  const [savedToast, setSavedToast] = useState<string | null>(null);
  const [avatarImg, setAvatarImg] = useState<HTMLImageElement | null>(null);
  const canvasRef = useRef<HTMLCanvasElement | null>(null);

  useEffect(() => {
    if (!userAvatarUrl) {
      setAvatarImg(null);
      return;
    }
    const img = new Image();
    img.crossOrigin = "anonymous";
    img.onload = () => setAvatarImg(img);
    img.onerror = () => setAvatarImg(null);
    img.src = userAvatarUrl;
  }, [userAvatarUrl]);

  const isStrength = activity.category === "strength";

  useEffect(() => {
    const canvas = canvasRef.current;
    if (!canvas) return;
    const ctx = canvas.getContext("2d");
    if (!ctx) return;
    const theme = THEMES[themeKey];
    const W = 720;
    const H = 960;
    canvas.width = W;
    canvas.height = H;

    // Background gradient
    const bg = ctx.createLinearGradient(0, 0, 0, H);
    bg.addColorStop(0, theme.bg1);
    bg.addColorStop(1, theme.bg2);
    ctx.fillStyle = bg;
    ctx.fillRect(0, 0, W, H);

    // Subtle carbon weave diagonal lines
    ctx.strokeStyle = themeKey === "ceramic" ? "rgba(0,0,0,0.025)" : "rgba(255,255,255,0.028)";
    ctx.lineWidth = 2;
    for (let offset = -H; offset < W + H; offset += 16) {
      ctx.beginPath();
      ctx.moveTo(offset, 0);
      ctx.lineTo(offset + H, H);
      ctx.stroke();
    }

    // Top accent bar
    const topGrad = ctx.createLinearGradient(40, 0, W - 40, 0);
    topGrad.addColorStop(0, theme.accent);
    topGrad.addColorStop(1, theme.sec);
    ctx.fillStyle = topGrad;
    ctx.fillRect(0, 0, W, 8);

    // Brand row
    ctx.fillStyle = theme.text;
    ctx.font = "700 24px -apple-system, BlinkMacSystemFont, sans-serif";
    ctx.fillText("CARBONTRACK", 48, 66);
    ctx.fillStyle = theme.accent;
    ctx.font = "600 13px ui-monospace, SFMono-Regular, monospace";
    ctx.fillText("MOTORSPORT × FITNESS TELEMETRY", 48, 88);

    // User badge pill (with synced Garmin circular avatar if available)
    const pillText = `${userName.split("·")[0].trim()} · ${deviceCode}`;
    ctx.font = "600 15px ui-monospace, SFMono-Regular, monospace";
    const avatarPad = avatarImg ? 32 : 0;
    const pw = ctx.measureText(pillText).width + 32 + avatarPad;
    const pillX = W - 48 - pw;
    ctx.fillStyle = theme.card;
    ctx.beginPath();
    ctx.roundRect(pillX, 46, pw, 36, 18);
    ctx.fill();
    if (avatarImg) {
      ctx.save();
      ctx.beginPath();
      ctx.arc(pillX + 20, 64, 13, 0, Math.PI * 2);
      ctx.clip();
      ctx.drawImage(avatarImg, pillX + 7, 51, 26, 26);
      ctx.restore();
    }
    ctx.fillStyle = theme.sec;
    ctx.fillText(pillText, pillX + 16 + avatarPad, 69);

    // Activity Title
    const locTitle = localizeText(activity.title, lang);
    ctx.fillStyle = theme.text;
    ctx.font = style === "editorial" ? "800 46px -apple-system, sans-serif" : "700 38px -apple-system, sans-serif";
    ctx.fillText(locTitle, 48, 162);

    ctx.fillStyle = theme.sub;
    ctx.font = "500 17px ui-monospace, SFMono-Regular, monospace";
    ctx.fillText(`${activity.isoDate} · ${localizeText(activity.subtitle, lang)}`, 48, 194);

    // Center Visual Stage (230..540)
    ctx.fillStyle = theme.card;
    ctx.beginPath();
    ctx.roundRect(48, 224, W - 96, 304, 24);
    ctx.fill();

    if (isStrength) {
      // Strength Specialized Poster Stage: Muscle Activation Bars & Volume Hero
      ctx.fillStyle = theme.sub;
      ctx.font = "600 15px -apple-system, sans-serif";
      ctx.fillText(tr(lang, "目标肌群刺激分布 · 抗阻专项", "TARGET MUSCLE ACTIVATION · STRENGTH"), 76, 264);

      const topMuscles = activity.muscleActivations.slice(0, 5);
      topMuscles.forEach((m, idx) => {
        const y = 304 + idx * 42;
        ctx.fillStyle = theme.text;
        ctx.font = "600 17px -apple-system, sans-serif";
        ctx.fillText(muscleGroupLabel(m.group, lang), 76, y);

        const barX = 215;
        const barW = 330;
        ctx.fillStyle = themeKey === "ceramic" ? "#E6EAF2" : "#141419";
        ctx.beginPath();
        ctx.roundRect(barX, y - 14, barW, 16, 8);
        ctx.fill();

        ctx.fillStyle = m.isPrimary ? theme.accent : "#FFB95F";
        ctx.beginPath();
        ctx.roundRect(barX, y - 14, Math.max(28, barW * m.intensity), 16, 8);
        ctx.fill();

        ctx.fillStyle = theme.sec;
        ctx.font = "700 15px ui-monospace, SFMono-Regular, monospace";
        ctx.fillText(
          tr(lang, `${m.setsCount}组 · ${m.repsCount}次`, `${m.setsCount}s · ${m.repsCount}r`),
          barX + barW + 18,
          y
        );
      });
    } else if (activity.routePoints.length >= 3 && style !== "tachometer") {
      // GPS Route Stage
      const pts = activity.routePoints;
      const lats = pts.map((p) => p.lat);
      const lons = pts.map((p) => p.lon);
      const minLat = Math.min(...lats);
      const maxLat = Math.max(...lats);
      const minLon = Math.min(...lons);
      const maxLon = Math.max(...lons);
      const dLat = Math.max(0.0001, maxLat - minLat);
      const dLon = Math.max(0.0001, maxLon - minLon);

      ctx.strokeStyle = theme.accent;
      ctx.lineWidth = 6;
      ctx.lineCap = "round";
      ctx.lineJoin = "round";
      ctx.beginPath();
      pts.forEach((p, i) => {
        const x = 110 + ((p.lon - minLon) / dLon) * (W - 220);
        const y = 490 - ((p.lat - minLat) / dLat) * 220;
        if (i === 0) ctx.moveTo(x, y);
        else ctx.lineTo(x, y);
      });
      ctx.stroke();
    } else {
      // High-Granularity Telemetry Curve Stage + Horizontal Mean Line + Keypoint Dot Labels
      const rawSer =
        activity.powerSeries.length >= 3
          ? activity.powerSeries
          : activity.hrSeries.length >= 3
          ? activity.hrSeries
          : [135, 152, 164, 171, 178, 175];
      const minV = Math.min(...rawSer) - 6;
      const maxV = Math.max(...rawSer) + 6;
      const span = Math.max(1, maxV - minV);
      const meanV = rawSer.reduce((acc, v) => acc + v, 0) / Math.max(1, rawSer.length);
      const mapPosterY = (v: number) => 486 - ((v - minV) / span) * 196;

      const fullPts = rawSer.map((v, i) => ({
        v,
        x: 84 + (i / Math.max(1, rawSer.length - 1)) * (W - 168),
        y: mapPosterY(v),
      }));

      // Vertical glow fill under fine-grained waveform
      const grad = ctx.createLinearGradient(0, 290, 0, 492);
      grad.addColorStop(0, `${theme.accent}44`);
      grad.addColorStop(1, `${theme.accent}00`);
      ctx.fillStyle = grad;
      ctx.beginPath();
      fullPts.forEach((p, i) => {
        if (i === 0) ctx.moveTo(p.x, p.y);
        else ctx.lineTo(p.x, p.y);
      });
      ctx.lineTo(fullPts[fullPts.length - 1].x, 492);
      ctx.lineTo(fullPts[0].x, 492);
      ctx.closePath();
      ctx.fill();

      // Horizontal Mean Reference Line
      const meanY = mapPosterY(meanV);
      ctx.save();
      ctx.setLineDash([8, 5]);
      ctx.strokeStyle = themeKey === "ceramic" ? "rgba(19, 21, 26, 0.45)" : "rgba(255, 255, 255, 0.48)";
      ctx.lineWidth = 2;
      ctx.beginPath();
      ctx.moveTo(84, meanY);
      ctx.lineTo(W - 84, meanY);
      ctx.stroke();
      ctx.setLineDash([]);
      ctx.font = "700 14px ui-monospace, SFMono-Regular, monospace";
      ctx.textAlign = "right";
      ctx.fillStyle = theme.sub;
      ctx.fillText(
        `${tr(lang, "均值", "AVG")} ${Math.round(meanV)}`,
        W - 86,
        Math.max(296, meanY - 7)
      );
      ctx.restore();

      // Full-resolution curve stroke
      ctx.strokeStyle = theme.accent;
      ctx.lineWidth = rawSer.length > 60 ? 3.4 : 4.2;
      ctx.lineCap = "round";
      ctx.lineJoin = "round";
      ctx.beginPath();
      fullPts.forEach((p, i) => {
        if (i === 0) ctx.moveTo(p.x, p.y);
        else ctx.lineTo(p.x, p.y);
      });
      ctx.stroke();

      // Keypoint extrema plotted dots + exact value labels
      const keyStride = Math.max(1, Math.ceil(rawSer.length / 10));
      const keyPts = fullPts.filter((_, idx) => idx % keyStride === 0 || idx === fullPts.length - 1);
      ctx.font = "700 15px ui-monospace, SFMono-Regular, monospace";
      ctx.textAlign = "center";
      keyPts.forEach((p, i) => {
        ctx.fillStyle = theme.bg1;
        ctx.beginPath();
        ctx.arc(p.x, p.y, 5.2, 0, Math.PI * 2);
        ctx.fill();
        ctx.strokeStyle = theme.accent;
        ctx.lineWidth = 2.8;
        ctx.stroke();

        const txt = Number.isInteger(p.v) || Math.abs(p.v) >= 100 ? `${Math.round(p.v)}` : p.v.toFixed(1);
        const above = i % 2 === 0;
        const ty = above ? p.y - 12 : p.y + 22;
        ctx.lineWidth = 4;
        ctx.strokeStyle = theme.bg1;
        ctx.strokeText(txt, p.x, ty);
        ctx.fillStyle = theme.text;
        ctx.fillText(txt, p.x, ty);
      });
      ctx.textAlign = "start";
    }

    // 2x2 Domain-Specific KPI Grid (Strength omits HR noise & highlights Sets/Reps/Volume/Time!)
    const cards: Array<{ label: string; value: string; color: string }> = isStrength
      ? [
          { label: tr(lang, "有效组数", "ACTIVE SETS"), value: tr(lang, `${activity.totalSets} 组`, `${activity.totalSets} sets`), color: theme.accent },
          { label: tr(lang, "训练用时", "DURATION"), value: activity.durationText, color: theme.text },
          { label: tr(lang, "累计次数", "TOTAL REPS"), value: tr(lang, `${activity.totalReps} 次`, `${activity.totalReps} reps`), color: theme.sec },
          { label: tr(lang, "训练总容量", "TOTAL VOLUME"), value: `${Math.round(activity.totalVolumeKg).toLocaleString()} kg`, color: theme.accent },
        ]
      : [
          { label: tr(lang, "运动距离", "DISTANCE"), value: `${activity.distanceKm.toFixed(2)} km`, color: theme.accent },
          { label: tr(lang, "移动用时", "MOVING TIME"), value: activity.durationText, color: theme.text },
          {
            label: activity.avgPowerW > 0 ? tr(lang, "腕部功率", "WRIST POWER") : tr(lang, "平均配速", "AVG PACE"),
            value: activity.avgPowerW > 0 ? `${activity.avgPowerW} W` : activity.avgPaceText,
            color: theme.sec,
          },
          { label: tr(lang, "平均心率", "AVG HEART RATE"), value: `${activity.avgHr} bpm`, color: theme.accent },
        ];

    cards.forEach((c, idx) => {
      const col = idx % 2;
      const row = Math.floor(idx / 2);
      const x = 48 + col * 320;
      const y = 556 + row * 132;
      ctx.fillStyle = theme.card;
      ctx.beginPath();
      ctx.roundRect(x, y, 304, 114, 18);
      ctx.fill();

      ctx.fillStyle = theme.sub;
      ctx.font = "600 14px -apple-system, sans-serif";
      ctx.fillText(c.label, x + 24, y + 38);

      ctx.fillStyle = c.color;
      ctx.font = "700 34px ui-monospace, SFMono-Regular, monospace";
      ctx.fillText(c.value, x + 24, y + 84);
    });

    // Footer zone bar & signature
    const zones = activity.hrZones;
    let zx = 48;
    const totalW = W - 96;
    zones.forEach((z, idx) => {
      const zw = Math.max(18, totalW * z.fraction);
      ctx.fillStyle = idx === 0 ? "#FF5541" : idx === 1 ? "#FFB95F" : idx === 2 ? "#4EDEA3" : "#686772";
      ctx.beginPath();
      ctx.roundRect(zx, 846, Math.min(zw - 4, W - 48 - zx), 10, 5);
      ctx.fill();
      zx += zw;
    });

    ctx.fillStyle = theme.sub;
    ctx.font = "600 13px ui-monospace, SFMono-Regular, monospace";
    ctx.fillText(
      isStrength
        ? tr(lang, "全身 60 肌腹解剖热力已校准", "60-BELLY ANATOMICAL HEATMAP CALIBRATED")
        : `${activity.caloriesKcal} KCAL · AEROBIC TE ${activity.aerobicTe.toFixed(1)}`,
      48,
      898
    );

    ctx.fillStyle = theme.accent;
    const ver = `${regionDomain.toUpperCase()} VERIFIED`;
    const vw = ctx.measureText(ver).width;
    ctx.fillText(ver, W - 48 - vw, 898);
  }, [activity, userName, avatarImg, deviceCode, regionDomain, lang, style, themeKey, isStrength]);

  const handleSave = async () => {
    if (!canvasRef.current) return;
    const dataUrl = canvasRef.current.toDataURL("image/png");
    const ok = await saveExportFile({
      defaultName: `CarbonTrack_${activity.isoDate}_${activity.category}.png`,
      ext: "png",
      base64Data: dataUrl,
    });
    if (ok) {
      setSavedToast(tr(lang, "高清赛道海报已保存", "Poster exported as PNG"));
      setTimeout(() => setSavedToast(null), 2600);
    }
  };

  const skipInitial = typeof document !== "undefined" && document.hidden;

  return (
    <motion.div
      initial={skipInitial ? false : { opacity: 0 }}
      animate={{ opacity: 1, transition: { duration: 0.18 } }}
      exit={{ opacity: 0, transition: { duration: 0.14 } }}
      className="fixed inset-0 z-50 apple-modal-scrim flex items-center justify-center p-6"
      onClick={onClose}
    >
      <motion.div
        initial={skipInitial ? false : { opacity: 0, scale: 0.965, y: 8 }}
        animate={{ opacity: 1, scale: 1, y: 0, transition: { duration: 0.22, ease: [0.23, 1, 0.32, 1] } }}
        exit={{ opacity: 0, scale: 0.975, y: 5, transition: { duration: 0.16, ease: [0.23, 1, 0.32, 1] } }}
        className="carbon-card carbon-modal-panel apple-glass-modal w-[920px] max-w-full grid grid-cols-12 gap-6 p-6"
        onClick={(e) => e.stopPropagation()}
      >
        <div className="col-span-7 flex items-center justify-center rounded-2xl p-4 border" style={{ background: "var(--glass-subpanel-bg)", borderColor: "var(--outline-soft)" }}>
          <canvas ref={canvasRef} className="w-[340px] h-[453px] rounded-2xl shadow-2xl border border-white/10" />
        </div>

        <div className="col-span-5 flex flex-col justify-between">
          <div>
            <div className="flex items-center justify-between mb-4">
              <h3 className="text-lg font-semibold">
                {tr(lang, "生成运动专项海报", "Sport-Specific Share Poster")}
              </h3>
              <button type="button" onClick={onClose} className="expand-icon-btn">
                <X className="w-4 h-4" />
              </button>
            </div>
            <p className="text-xs mb-5 leading-relaxed" style={{ color: "var(--text-sub)" }}>
              {isStrength
                ? tr(
                    lang,
                    "已自动切换为【力量训练专版】：弱化心率曲线噪音，突出抗阻总容量、有效组数、总次数与目标肌群刺激分布。",
                    "Strength-specialized layout active: prioritizes total volume, active sets, total reps, and muscle activation over heart-rate noise."
                  )
                : tr(
                    lang,
                    "已自动匹配【耐力运动专版】：突出距离、配速/腕部功率、轨迹或输出曲线及心率区间。",
                    "Endurance layout active: highlights distance, pace/wrist power, GPS route/telemetry curve, and HR zones."
                  )}
            </p>

            <div className="text-xs font-semibold mb-2" style={{ color: "var(--text-sub)" }}>
              {tr(lang, "海报排版样式", "Layout Style")}
            </div>
            <div className="grid grid-cols-3 gap-2 mb-5">
              {(
                [
                  ["cockpit", tr(lang, "赛道仪表", "Cockpit")],
                  ["editorial", tr(lang, "杂志大片", "Editorial")],
                  ["tachometer", tr(lang, "转速曲线", "Curve")],
                ] as const
              ).map(([k, label]) => (
                <button
                  key={k}
                  type="button"
                  onClick={() => setStyle(k)}
                  className="py-2 px-2.5 rounded-xl text-xs font-semibold border cursor-pointer carbon-press"
                  style={{
                    background: style === k ? "var(--primary)" : "var(--surface-hi)",
                    color: style === k ? "var(--on-primary)" : "var(--text-main)",
                    borderColor: style === k ? "var(--primary)" : "var(--outline)",
                  }}
                >
                  {label}
                </button>
              ))}
            </div>

            <div className="text-xs font-semibold mb-2" style={{ color: "var(--text-sub)" }}>
              {tr(lang, "赛道涂装配色", "Colorway")}
            </div>
            <div className="grid grid-cols-2 gap-2">
              {(Object.keys(THEMES) as PosterThemeKey[]).map((k) => {
                const t = THEMES[k];
                const active = themeKey === k;
                return (
                  <button
                    key={k}
                    type="button"
                    onClick={() => setThemeKey(k)}
                    className="p-2.5 rounded-xl text-xs font-medium border flex items-center gap-2 cursor-pointer carbon-press"
                    style={{
                      background: "var(--surface-hi)",
                      borderColor: active ? "var(--primary)" : "var(--outline)",
                    }}
                  >
                    <span className="w-3.5 h-3.5 rounded-full border border-white/20" style={{ background: t.accent }} />
                    <span>{lang === "zh" ? t.name[0] : t.name[1]}</span>
                  </button>
                );
              })}
            </div>
          </div>

          <div className="space-y-2 pt-4">
            {savedToast && (
              <div className="text-xs mono text-center py-1.5 rounded-lg" style={{ background: "rgba(78,222,163,0.15)", color: "var(--secondary)" }}>
                ✓ {savedToast}
              </div>
            )}
            <button
              type="button"
              onClick={handleSave}
              className="w-full py-3 rounded-xl font-semibold text-sm flex items-center justify-center gap-2 cursor-pointer carbon-press"
              style={{ background: "var(--primary)", color: "var(--on-primary)" }}
            >
              <Download className="w-4 h-4" />
              {tr(lang, "导出高清 PNG 海报到电脑", "Save High-DPI PNG Poster")}
            </button>
          </div>
        </div>
      </motion.div>
    </motion.div>
  );
}
