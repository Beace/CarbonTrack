import { HomeMetricKind, LanguageMode, MuscleGroupKind, ResolvedLanguage } from "./types";

export function detectSystemLanguage(): ResolvedLanguage {
  const langs = typeof navigator !== "undefined" ? navigator.languages || [navigator.language] : ["en"];
  for (const raw of langs) {
    if (!raw) continue;
    const lower = raw.toLowerCase();
    if (lower.startsWith("zh")) return "zh";
    if (lower.startsWith("en")) return "en";
  }
  return "en";
}

export function resolveLanguage(mode: LanguageMode): ResolvedLanguage {
  if (mode === "system") return detectSystemLanguage();
  return mode;
}

export function tr(lang: ResolvedLanguage, zh: string, en: string): string {
  return lang === "zh" ? zh : en;
}

const EXACT_ZH_TO_EN: Record<string, string> = {
  "巅峰就绪": "Prime",
  "准备充分": "Ready",
  "适度训练": "Moderate",
  "建议恢复": "Recover",
  "优质": "Excellent",
  "良好": "Good",
  "一般": "Fair",
  "欠佳": "Poor",
  "充沛": "High",
  "恢复中": "Recovering",
  "疲劳": "Low",
  "偏低": "Low",
  "平衡": "Balanced",
  "最佳通道": "Optimal",
  "高效": "Productive",
  "高效推进 · 最佳通道": "Productive · Optimal Tunnel",
  "维持 · 最佳通道": "Maintaining · Optimal",
  "偏高": "High",
  "充足": "Adequate",
  "轻度欠债": "Mild Debt",
  "睡眠债": "Sleep Debt",
  "平稳": "Calm",
  "中等": "Moderate",
  "昨晚睡眠": "Sleep",
  "夜间 HRV": "HRV Status",
  "电量与恢复": "Recovery",
  "急慢性负荷": "Acute Load",
  "睡眠历史": "Sleep History",
  "日间压力": "Stress History",
  "跑步机": "Treadmill Run",
  "爬楼机": "Stair Climber",
  "力量训练": "Strength Training",
  "户外跑步": "Outdoor Run",
  "越野跑": "Trail Run",
  "户外骑行": "Road Cycling",
  "室内骑行": "Indoor Cycling",
  "泳池游泳": "Pool Swim",
  "运动训练": "Workout",
  "城市绿道晨间节奏跑": "Greenway Morning Tempo Run",
  "距离": "Distance",
  "用时": "Time",
  "腕部功率": "Wrist Power",
  "平均心率": "Avg HR",
  "平均配速": "Avg Pace",
  "总次数": "Total Reps",
  "总容量": "Volume",
  "杠铃卧推": "Barbell Bench Press",
  "高位下拉": "Lat Pulldown",
  "坐姿划船": "Seated Cable Row",
  "坐姿哑铃肩推": "Seated DB Shoulder Press",
  "推举肩推": "Shoulder Press",
  "哑铃交替弯举": "Alternating DB Curl",
  "引体向上": "Pull-Up",
  "俯卧撑": "Push-Up",
  "杠铃深蹲": "Barbell Squat",
  "罗马尼亚硬拉": "Romanian Deadlift",
  "二头弯举": "Bicep Curl",
  "三头臂屈伸": "Tricep Dip",
  "核心卷腹": "Core Crunch",
  "跑步": "Running",
  "步数": "Steps",
  "骑行": "Cycling",
  "周一": "Mon",
  "周二": "Tue",
  "周三": "Wed",
  "周四": "Thu",
  "周五": "Fri",
  "周六": "Sat",
  "周日": "Sun",
  "一": "M",
  "二": "T",
  "三": "W",
  "四": "T",
  "五": "F",
  "六": "S",
  "日": "S",
  "上周": "Last Wk",
  "本周": "This Wk",
  "现在": "Now",
  "周期均值": "Average",
  "区间峰值": "Peak",
  "区间最低": "Low",
  "有效采样": "Samples",
  "连续心率": "Continuous HR",
  "静息心率": "Resting HR",
  "峰值心率": "Peak HR",
  "最高心率": "Max HR",
  "最高身体电量": "Peak Battery",
  "最低电量": "Low Battery",
  "最高电量": "High Battery",
  "平均压力": "Avg Stress",
  "峰值压力": "Max Stress",
  "最高压力": "Max Stress",
  "每日步数": "Daily Steps",
  "步数目标": "Step Goal",
  "每日目标": "Daily Goal",
  "睡眠分数": "Sleep Score",
  "总消耗千卡": "Total kcal",
  "总千卡": "Total kcal",
  "运动千卡": "Active kcal",
  "体重 (kg)": "Weight (kg)",
  "身体年龄": "Fitness Age",
  "7日短期负荷": "7D Acute Load",
  "长期慢性负荷": "Chronic Load",
  "平均血氧": "Avg SpO2",
  "每日饮水": "Hydration",
  "目标饮水": "Goal",
  "最快 1 公里": "Fastest 1 km",
  "最快 1 英里": "Fastest 1 Mile",
  "最快 5K": "Fastest 5K",
  "最快 10K": "Fastest 10K",
  "最快半程马拉松": "Fastest Half Marathon",
  "最快全程马拉松": "Fastest Marathon",
  "单次最远跑步": "Longest Run",
  "近期最远跑步": "Recent Longest Run",
  "单次最远骑行": "Longest Ride",
  "最大单次爬升": "Biggest Climb",
  "最快 40 公里骑行": "Fastest 40 km Ride",
  "最大 20 分钟功率": "Max 20-Min Power",
  "一周最大步数": "Most Weekly Steps",
  "一个月最大步数": "Most Monthly Steps",
  "最长连续达标天数": "Longest Goal Streak",
  "当前目标完成情况": "Current Goal Streak",
  "单次最远游泳": "Longest Swim",
  "最快 100 米游泳": "Fastest 100 m Swim",
  "最快 400 米游泳": "Fastest 400 m Swim",
  "最快 750 米游泳": "Fastest 750 m Swim",
  "最快 1000 米游泳": "Fastest 1000 m Swim",
  "最快 1500 米游泳": "Fastest 1500 m Swim",
  "游泳最佳纪录": "Best Swim Record",
  "卧推最大重量": "Max Bench Press",
  "深蹲最大重量": "Max Squat",
  "硬拉最大重量": "Max Deadlift",
  "力量最大负重": "Max Strength Lift",
  "跑步配速纪录": "Running Pace PR",
  "跑步竞速纪录": "Running Speed PR",
  "跑步耐力纪录": "Endurance Run PR",
  "跑步耐力里程碑": "Distance Milestone",
  "半马纪录": "Half Marathon PR",
  "全马纪录": "Full Marathon PR",
  "骑行里程碑": "Cycling Milestone",
  "海拔爬升纪录": "Elevation Gain PR",
  "40K 骑行计时": "40K Time Trial",
  "FTP 功率峰值": "20-Min Power Peak",
  "单日步数巅峰": "Daily Steps Peak",
  "自然周累计巅峰": "Weekly Steps Peak",
  "自然月累计巅峰": "Monthly Steps Peak",
  "历史最长连胜": "All-Time Goal Streak",
  "当前连续达标": "Active Goal Streak",
  "持续刷新中": "In Progress",
  "泳池耐力纪录": "Pool Distance PR",
  "力量 1RM 纪录": "Strength 1RM PR",
  "历史最佳": "All-Time Best",
  "已解锁": "Unlocked",
  "今日": "Today",
  "5 公里最快": "Fastest 5K",
  "10 公里最快": "Fastest 10K",
  "半程马拉松": "Half Marathon",
  "最远跑步距离": "Longest Run",
  "单日最高步数": "Most Daily Steps",
  "单次最高抗阻容量": "Max Session Volume",
  "月度百公里跑者": "100 km Monthly Runner",
  "连续 30 天睡眠优质": "30-Day Sleep Streak",
  "抗阻容量突破 20 吨": "20-Ton Iron Club",
  "清晨破晓训练家": "Early Bird Athlete",
  "阈值巡航间歇 4 × 1600m": "Threshold Cruise 4 × 1600m",
  "阈值巡航间歇 4×1600m": "Threshold Cruise 4×1600m",
  "有氧线粒体基础巡航 60m": "Aerobic Z2 Base Cruise 60m",
  "上肢推拉复合抗阻 5×5": "Upper Push-Pull Compound 5×5",
  "夜间优质睡眠充能": "Overnight restorative sleep",
  "日间专注工作消耗": "Daytime focus & workload",
  "午间小憩恢复": "Midday power nap",
  "设备同步": "Device Synced",
  "暂不评分": "No Score",
  "缺少数据": "No Data",
  "自由抗阻动作": "Free Strength",
  "杭州市 网球": "Tennis Match",
  "网球": "Tennis",
  "轻松跑": "Easy Run",
  "节奏跑": "Tempo Run",
  "基准跑": "Base Run",
  "自定配速": "Open Pace",
  "详细步骤未同步": "Steps not synced",
  "有氧基础 · Base": "Aerobic Base",
  "高效有氧 · Tempo": "Aerobic Tempo",
  "静息心率均值": "Avg Resting HR",
  "静息心率最高": "Peak Resting HR",
  "静息心率最低": "Low Resting HR",
  "HRV 均值": "Avg HRV",
  "最高夜间 HRV": "Peak Night HRV",
  "最低夜间 HRV": "Low Night HRV",
  "累计跑量": "Total Run",
  "日均跑量": "Daily Avg Run",
  "周均跑量": "Weekly Avg Run",
  "单日最高": "Peak Day",
  "单周最高": "Peak Week",
  "跑步天数": "Run Days",
  "跑步周数": "Run Weeks",
  "每日跑量": "Daily Run",
  "周跑步里程": "Weekly Run",
  "跑步里程": "Run Dist",
  "有效覆盖": "Valid Days",
  "日最高心率": "Daily Peak HR",
  "活动千卡": "Active kcal",
  "7日训练负荷": "7D Load",
  "慢性基线": "Chronic Base",
  "睡眠时长": "Sleep Duration",
  "最低血氧": "Min SpO2",
  "体重": "Weight",
  "目标体重": "Goal Weight",
  "档案同步": "Profile Synced",
};

export function localizeText(raw: string | undefined | null, lang: ResolvedLanguage): string {
  if (!raw) return "";
  if (raw === "UNKNOWN" || raw === "STRENGTH") {
    return lang === "zh" ? "自由抗阻动作" : "Free Strength";
  }
  if (lang === "zh") return raw;
  if (EXACT_ZH_TO_EN[raw]) return EXACT_ZH_TO_EN[raw];

  let s = raw;
  if (s.includes("自主神经与睡眠恢复极佳")) {
    return "Autonomic & sleep recovery are prime—ideal for threshold intervals or heavy compound lifts.";
  }
  if (s.includes("HRV 与急慢性负荷处于平衡区间")) {
    return "HRV and acute-to-chronic workload are well balanced for steady endurance or strength work.";
  }
  if (s.includes("身体仍有一定累积疲劳")) {
    return "Moderate residual fatigue detected—favor Zone 2 aerobic work or mobility sessions.";
  }
  if (s.includes("恢复指标偏低")) {
    return "Recovery markers are suppressed—prioritize active rest, stretching, and extra sleep.";
  }

  s = s.replace(/(\d+)月(\d+)日/g, (_, m, d) => {
    const months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
    return `${months[(Number(m) - 1) % 12] || "Dec"} ${d}`;
  });
  s = s.replace(/本地估算\s*·\s*覆盖近\s*(\d+)\s*晚/g, "Local Est · $1 nights");
  s = s.replace(/预计\s*(\d+)\s*分钟\s*·\s*详细步骤未同步/g, "Est. $1 min · Steps not synced");
  s = s.replace(/详细步骤未同步/g, "Steps not synced");
  s = s.replace(/30分钟强度[:：]\s*心率区间(\d+)/g, "30m Zone $1 Intensity");
  s = s.replace(/(\d+)\s*\/\s*(\d+)\s*天/g, "$1 / $2 days");
  s = s.replace(/周一/g, "Mon").replace(/周二/g, "Tue").replace(/周三/g, "Wed").replace(/周四/g, "Thu").replace(/周五/g, "Fri").replace(/周六/g, "Sat").replace(/周日/g, "Sun");
  s = s.replace(/(\d+)时\s*(\d+)分/g, "$1h $2m");
  s = s.replace(/动作识别\s*(\d+)\s*组/g, "$1 Auto-Sets");
  s = s.replace(/(\d+)\s*圈自动计圈/g, "$1 Auto-Laps");
  s = s.replace(/佳明运动记录/g, "Garmin Activity");
  s = s.replace(/演示档案/g, "Demo Profile");
  s = s.replace(/更新于\s*/g, "Updated ");
  s = s.replace(/基线\s*/g, "Base ");
  s = s.replace(/电量\s*/g, "BB ");
  s = s.replace(/今天\s*·\s*/g, "Today · ");
  s = s.replace(/昨天\s*·\s*/g, "Yesterday · ");
  s = s.replace(/(\d+)\s*分钟/g, "$1 min");
  s = s.replace(/(\d+)\s*分/g, "$1 pts");
  s = s.replace(/(\d+)\s*次/g, "$1 reps");
  s = s.replace(/([\d,]+)\s*步/g, "$1 steps");
  s = s.replace(/([\d,]+)\s*天/g, "$1 days");
  s = s.replace(/(\d+)\s*点/g, "$1 pts");
  s = s.replace(/(\d+)\s*组/g, "$1 sets");
  s = s.replace(/配速\s*/g, "Pace ");

  if (s.includes(" · ")) {
    s = s
      .split(" · ")
      .map((seg) => EXACT_ZH_TO_EN[seg.trim()] ?? seg)
      .join(" · ");
  }
  return s;
}

export function metricTitle(kind: HomeMetricKind, lang: ResolvedLanguage): string {
  const map: Record<HomeMetricKind, [string, string]> = {
    heartRate: ["心率", "Heart Rate"],
    hrv: ["HRV", "HRV"],
    runDistance: ["累计跑量", "Run Dist"],
    bodyBattery: ["身体电量", "Body Battery"],
    stress: ["压力", "Stress"],
    steps: ["步数", "Steps"],
    sleep: ["睡眠分数", "Sleep Score"],
    calories: ["热量消耗", "Calories"],
    weight: ["体重", "Weight"],
    fitnessAge: ["身体年龄", "Fitness Age"],
    trainingLoad: ["训练负荷", "Training Load"],
    spo2: ["血氧与呼吸", "SpO2 & Resp."],
    hydration: ["饮水补充", "Hydration"],
  };
  const pair = map[kind];
  return lang === "zh" ? pair[0] : pair[1];
}

export function muscleGroupLabel(group: MuscleGroupKind | string, lang: ResolvedLanguage): string {
  const map: Record<string, [string, string]> = {
    chest: ["胸大肌", "Chest"],
    shoulders: ["三角肌", "Shoulders"],
    back: ["背阔与上背", "Back & Lats"],
    lowerBack: ["下背竖脊肌", "Lower Back"],
    biceps: ["肱二头肌", "Biceps"],
    triceps: ["肱三头肌", "Triceps"],
    forearms: ["前臂肌群", "Forearms"],
    core: ["腹肌核心", "Core & Abs"],
    glutes: ["臀大肌", "Glutes"],
    quads: ["股四头肌", "Quads"],
    hamstrings: ["腘绳肌", "Hamstrings"],
    calves: ["小腿肌群", "Calves"],
  };
  const pair = map[group] || [group, group];
  return lang === "zh" ? pair[0] : pair[1];
}
