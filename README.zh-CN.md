<div align="center">

<img src="docs/images/logo.png" width="116" height="116" alt="CarbonTrack Logo" />

# CarbonTrack

[English](./README.md) | **简体中文**

**支持佳明中国区（`garmin.cn`）与国际区（`garmin.com`）双区直连的全平台运动健康遥测舱与本地 AI 教练**

Desktop PC（Tauri v2 · macOS / Windows / Linux） · iOS / iPadOS（Swift 6） · 轻量 AI 教练 Agent（本地 + iCloud Drive） · 1Hz 蓝牙实时心率 · 中英双语自适应

[![Desktop CI](https://github.com/Beace/CarbonTrack/actions/workflows/desktop-ci.yml/badge.svg)](https://github.com/Beace/CarbonTrack/actions/workflows/desktop-ci.yml)
[![Tauri v2](https://img.shields.io/badge/Desktop-Tauri%20v2%20(macOS%20%7C%20Win%20%7C%20Linux)-24C8DB?style=flat-square&logo=tauri&logoColor=white)](desktop)
[![Swift 6.0](https://img.shields.io/badge/Mobile-Swift%206.0%20%7C%20iOS%2018%2B%20%7C%20iPadOS-FF5541?style=flat-square&logo=swift&logoColor=white)](CarbonTrack.xcodeproj)
[![Garmin Cloud](https://img.shields.io/badge/Cloud-garmin.cn%20%2B%20garmin.com-00A572?style=flat-square)](desktop/src-tauri/src/garmin.rs)
[![AI Coach](https://img.shields.io/badge/AI%20Coach-Local%20%2B%20iCloud%20Drive-3DD69C?style=flat-square)](desktop/src-tauri/src/agent.rs)
[![i18n](https://img.shields.io/badge/i18n-%E7%AE%80%E4%BD%93%E4%B8%AD%E6%96%87%20%7C%20English-F59E0B?style=flat-square)](desktop/src/i18n.ts)
[![BLE 1Hz](https://img.shields.io/badge/BLE%200x180D-1Hz%20Live%20HR-4EDEA3?style=flat-square)](CarbonTrack/Services/GarminBLEHeartRateService.swift)
[![License](https://img.shields.io/badge/License-MIT-353438?style=flat-square)](LICENSE)

[桌面端座舱](#-桌面端-pc-遥测舱tauri-v2) · [佳明双区直连](#-佳明中国区--国际区双区直连) · [AI 教练 Agent](#-轻量-ai-教练-agent本地--icloud-drive) · [移动端实拍](#-ios--ipados-移动端与大屏总览) · [核心能力矩阵](#-核心能力矩阵) · [快速开始](#-快速开始) · [CI 自动构建](#-ci-与三端自动构建) · [工程架构](#-工程架构) · [隐私与安全](#-隐私与安全)

</div>

---

## 🖥️ 桌面端 PC 遥测舱（Tauri v2）

基于 **Rust + Tauri v2 + React 19 + TypeScript** 构建，支持 **macOS / Windows / Linux** 三端打包。采用极简克制的 **「碳纤暗黑 × 赛道钛白」** 编辑部遥测视觉体系，融合 Apple 风格弹簧动效、毛玻璃曲线检视弹窗与中英双语实时切换。

### 1. 今日概览：碳纤暗黑 × 赛道钛白双外观

<table>
  <tr>
    <td width="50%" align="center" valign="top">
      <img src="docs/images/desktop/zh/01-my-day-dark.webp" width="100%" alt="今日概览 暗黑模式" /><br/>
      <strong>今日概览 · 碳纤暗黑</strong><br/>
      <sub>一屏完整呈现 FR255 6 因子训练准备度、连续心率、身体电量、睡眠分期、步数/压力/热量与 28 日训练节律侧边栏</sub>
    </td>
    <td width="50%" align="center" valign="top">
      <img src="docs/images/desktop/zh/02-my-day-light.webp" width="100%" alt="今日概览 浅色模式" /><br/>
      <strong>今日概览 · 赛道钛白</strong><br/>
      <sub>日间高对比度浅色模式，跟随系统自动切换，支持瞬时零卡顿主题重绘</sub>
    </td>
  </tr>
</table>

### 2. 多运动深度遥测与 60 肌腹解剖热力图

<table>
  <tr>
    <td width="50%" align="center" valign="top">
      <img src="docs/images/desktop/zh/03-strength-muscle-map.webp" width="100%" alt="力量训练与肌肉热力图" /><br/>
      <strong>力量训练与 60 肌腹解剖热力图</strong><br/>
      <sub>正背面贝塞尔解剖肌群负荷热力图、分组器械动作组次、单组负重在线写回佳明云端与专项运动海报</sub>
    </td>
    <td width="50%" align="center" valign="top">
      <img src="docs/images/desktop/zh/04-activity-telemetry.webp" width="100%" alt="多通道运动心率曲线与轨迹" /><br/>
      <strong>多通道流式遥测与移动轨迹</strong><br/>
      <sub>高粒度心率 / 速度 / 步频叠加曲线（含均值参考线）、配速/心率双着色轨迹、心率区间统计与 <code>.GPX</code> 导出</sub>
    </td>
  </tr>
</table>

### 3. 多周期体能趋势、毛玻璃检视舱与月度训练日历

<table>
  <tr>
    <td width="33.3%" align="center" valign="top">
      <img src="docs/images/desktop/zh/05-trends-cockpit.webp" width="100%" alt="体能趋势与 HRV 通道" /><br/>
      <strong>HRV 恢复通道与 1D–1Y 趋势</strong><br/>
      <sub>夜间 HRV 基线通道、近 6 周跑量与完赛预测、11 项生理曲线多周期自由切换</sub>
    </td>
    <td width="33.3%" align="center" valign="top">
      <img src="docs/images/desktop/zh/06-cockpit-3m-frosted.webp" width="100%" alt="3M 毛玻璃深度检视舱" /><br/>
      <strong>毛玻璃曲线检视舱</strong><br/>
      <sub>点击任意节点锁定数值、<code>←</code> / <code>→</code> 键盘步进、缺失日期诚实断线与原生全屏切换</sub>
    </td>
    <td width="33.3%" align="center" valign="top">
      <img src="docs/images/desktop/zh/07-training-calendar.webp" width="100%" alt="月度训练日历" /><br/>
      <strong>月度训练日历与快捷排课</strong><br/>
      <sub>完赛记录与结构化课表智能去重合并、纯跑步跑量统计与本地自定义快捷排课</sub>
    </td>
  </tr>
</table>

### 4. 轻量 AI 教练 Agent 与佳明双区 SSO

<table>
  <tr>
    <td width="33.3%" align="center" valign="top">
      <img src="docs/images/desktop/zh/08-ai-coach.webp" width="100%" alt="AI 教练工作台" /><br/>
      <strong>生物遥测 AI 教练工作台</strong><br/>
      <sub>支持 <code>7天 / 14天 / 30天 / 90天 / 自定义</code> 时间窗、一键分析模板、透明工具调用轨迹与历史归档</sub>
    </td>
    <td width="33.3%" align="center" valign="top">
      <img src="docs/images/desktop/zh/09-garmin-dual-sso.webp" width="100%" alt="佳明中国区与国际区双区登录" /><br/>
      <strong>佳明中国区 & 国际区双区 SSO</strong><br/>
      <sub>原生安全 WebView 直连 <code>garmin.cn</code> 与 <code>garmin.com</code>，同时支持 ST 票据、API Key 与 Bearer 导入</sub>
    </td>
    <td width="33.3%" align="center" valign="top">
      <img src="docs/images/desktop/zh/10-ai-settings-icloud.webp" width="100%" alt="AI 服务商与 iCloud Drive 存储设置" /><br/>
      <strong>多模型 BYOK 与 iCloud 归档</strong><br/>
      <sub>支持 DeepSeek / OpenAI / Claude / Gemini / Ollama 及自定义接口，报告自动归档本机或 iCloud Drive</sub>
    </td>
  </tr>
</table>

---

## 🌐 佳明中国区 & 国际区双区直连

桌面端与 iOS / iPadOS 均原生支持 **佳明中国区与国际区双区账号**，零中转直连官方服务：

| 账号区域 | SSO 登录入口 | 数据接口域名 | 支持鉴权通道 |
| :--- | :--- | :--- | :--- |
| **佳明中国区（CN）** | `sso.garmin.cn` | `connectapi.garmin.cn` | 官方 WebView SSO → DI-OAuth2（到期静默刷新）、`ST` 服务票据、Personal API Key、Bearer Token |
| **佳明国际区（Global）** | `sso.garmin.com` | `connectapi.garmin.com` | 官方 WebView SSO → DI-OAuth2（到期静默刷新）、`ST` 服务票据、Personal API Key、Bearer Token |

- 桌面端按 `⌘,`（macOS）或 `Ctrl+,`（Windows / Linux）打开 **偏好设置 → 佳明账号** 即可随时切换区域；iOS 端在右上角账号弹窗中直接选择。

---

## 🤖 轻量 AI 教练 Agent（本地 + iCloud Drive）

桌面端内置完全由本地 Rust 驱动的轻量化 **AI 教练 Agent**（[`desktop/src-tauri/src/agent.rs`](desktop/src-tauri/src/agent.rs)）：

- **5 个确定性本地遥测工具**：Agent 按需调用本地工具查询结构化遥测，避免把冗余原始数据塞给模型：
  1. `get_health_summary` — 训练准备度、HRV 基线通道、睡眠、身体电量、压力、步数与 ACWR 负荷
  2. `get_workouts` — 指定时间窗运动明细、配速/心率区间、热量与训练效果
  3. `get_muscle_load` — 力量训练正背面各肌群容量与组数分布，识别肌群失衡
  4. `compare_periods` — 阶段性差异对比（所选窗口 vs 前一等长周期的变化率）
  5. `get_metric_trend` — 11 项健康指标日序统计、极值与变化趋势斜率
- **多服务商自带密钥（BYOK）**：原生预设 **DeepSeek**、**OpenAI**、**Claude**、**Gemini**、本地 **Ollama** 与任意 OpenAI 兼容接口（兼容无原生 Function Calling 的轻量模型自动回退）。
- **分析过程与报告纯本地 / iCloud Drive 归档**：
  - 每次分析的完整推理过程、工具调用轨迹 JSON 与 Markdown 报告均完整留存在本地；macOS 检测到已绑定 iCloud Drive 时，自动同步至 **`iCloud Drive/CarbonTrack/AI-Coach`**（也可随时切换为仅保存在本机）。
  - **密钥严格隔离**：API Key 仅保存在本机应用数据目录（Unix `0600` 权限），**绝不**写入 iCloud Drive 或任何远端服务。

---

## 📱 iOS / iPadOS 移动端与大屏总览

### 🎬 58s 完整功能巡礼

<div align="center">
  <a href="https://github.com/Beace/CarbonTrack/releases/download/v1.0.0/CarbonTrack_Promo_58s_1080p.mp4">
    <img src="docs/media/CarbonTrack_Promo_58s.webp" width="100%" alt="CarbonTrack 58s 完整功能演示" />
  </a>
  <p>
    <sub>
      ▲ 58 秒全流程实机功能演示（页面内自动循环预览） ·
      <a href="https://github.com/Beace/CarbonTrack/releases/download/v1.0.0/CarbonTrack_Promo_58s_1080p.mp4"><strong>点击播放 / 下载 1080p 60fps 完整有声原片 (MP4) ↗</strong></a>
    </sub>
  </p>
</div>

### 1. 今日生理遥测与多周期健康趋势

<table>
  <tr>
    <td width="25%" align="center" valign="top">
      <img src="docs/images/screens/01-my-day.webp" width="100%" alt="今日概览" /><br/>
      <strong>今日概览</strong><br/>
      <sub>FR255 6 因子训练准备度、身体电量与体重/身体年龄核心置顶</sub>
    </td>
    <td width="25%" align="center" valign="top">
      <img src="docs/images/screens/02-daily-telemetry.webp" width="100%" alt="全天心率与压力" /><br/>
      <strong>全天生理流</strong><br/>
      <sub>连续心率、压力、身体电量与分段步数日内高精度时间轴</sub>
    </td>
    <td width="25%" align="center" valign="top">
      <img src="docs/images/screens/03-health-trends.webp" width="100%" alt="体能趋势" /><br/>
      <strong>体能趋势</strong><br/>
      <sub>夜间 HRV 恢复基线通道、近 6 周跑量累积与全距离完赛预测</sub>
    </td>
    <td width="25%" align="center" valign="top">
      <img src="docs/images/screens/04-metric-history.webp" width="100%" alt="年度历史曲线" /><br/>
      <strong>多尺度年度曲线</strong><br/>
      <sub>今日至 1 年周期切换，历史自然年本地永久缓存（0ms 秒开）</sub>
    </td>
  </tr>
</table>

### 2. 运动记录、配速轨迹、力量热力图与赛道海报

<table>
  <tr>
    <td width="25%" align="center" valign="top">
      <img src="docs/images/screens/05-activities-list.webp" width="100%" alt="运动记录" /><br/>
      <strong>运动记录流</strong><br/>
      <sub>周负荷 ACWR 概览、多运动类型筛选与 Move IQ 自动识别事件</sub>
    </td>
    <td width="25%" align="center" valign="top">
      <img src="docs/images/screens/06-activity-detail.webp" width="100%" alt="户外跑步分析" /><br/>
      <strong>户外跑步深度分析</strong><br/>
      <sub>配速/心率双着色轨迹地图、体感天气与多通道流式遥测曲线</sub>
    </td>
    <td width="25%" align="center" valign="top">
      <img src="docs/images/screens/07-strength-detail.webp" width="100%" alt="力量训练与肌肉热力图" /><br/>
      <strong>力量与解剖肌群热力图</strong><br/>
      <sub>动作自动识别、单组负重在线回写与正背面 60 肌腹贝塞尔解剖热力图</sub>
    </td>
    <td width="25%" align="center" valign="top">
      <img src="docs/images/screens/08-poster-share.webp" width="100%" alt="生成运动海报" /><br/>
      <strong>分运动专项赛道海报</strong><br/>
      <sub>按跑步/力量/骑行/有氧自适应核心指标，3 种版式 × 4 套涂装高清导出</sub>
    </td>
  </tr>
</table>

### 3. 训练中心与大屏自适应双栏座舱

<table>
  <tr>
    <td width="33.3%" align="center" valign="top">
      <img src="docs/images/screens/09-training-hub.webp" width="100%" alt="个人纪录与徽章" /><br/>
      <strong>个人纪录与装备库</strong><br/>
      <sub>跑步 PB、佳明 5 项步数巅峰纪录、徽章等级与跑鞋里程寿命管理</sub>
    </td>
    <td width="33.3%" align="center" valign="top">
      <img src="docs/images/screens/10-training-workouts.webp" width="100%" alt="结构化课表" /><br/>
      <strong>结构化间歇课表</strong><br/>
      <sub>依据当日训练准备度智能推荐训练计划与心率/配速分段靶区</sub>
    </td>
    <td width="33.3%" align="center" valign="top">
      <img src="docs/images/screens/11-training-calendar.webp" width="100%" alt="月度训练日历" /><br/>
      <strong>月度训练日历</strong><br/>
      <sub>课表与完赛活动智能去重合并，纯跑步月跑量与训练时长精准统计</sub>
    </td>
  </tr>
</table>

<div align="center">
  <img src="docs/images/screens/12-duo-unfolded.webp" width="88%" alt="折叠屏展开态与 iPad 双栏自适应布局" />
  <p>
    <sub><strong>大屏展开态 / iPad <code>Regular × Regular</code> 自适应布局</strong> · 自动切换侧边导航导轨（Side Navigation Rail）与 22pt 中轴安全间距双栏看板</sub>
  </p>
</div>

---

## ✨ 核心能力矩阵

| 模块 | 核心特性与工程实现 |
| :--- | :--- |
| **佳明中国 / 国际双区原生直连** | 内置 `sso.garmin.cn`（中国区）与 `sso.garmin.com`（国际区）官方安全 WebView 登录，自动换取 **DI-OAuth2** 会话并支持到期静默刷新；兼容 `ST` 服务票据、`Personal API Key` 与 `Bearer Token` 导入。 |
| **桌面端 PC 遥测舱（Tauri v2）** | Rust + React 19 跨平台客户端，支持 **macOS / Windows / Linux**；5 大工作区（今日概览、运动记录、体能趋势、训练计划、AI 教练），支持毛玻璃曲线检视舱与全局快捷键（`⌘1`–`⌘5`、`⌘R`、`⌘,`）。 |
| **轻量 AI 教练 Agent** | 支持 `7D / 14D / 30D / 90D / 自定义` 周期的本地工具链分析，制定下周训练计划、对比阶段性差异并输出 Markdown 报告，过程与结果全存本地或 iCloud Drive，API Key 仅本机隔离保存。 |
| **中英双语与横屏遥测舱** | 默认跟随系统语言（非中英系统自动回退 English），支持在设置弹窗或头像菜单一键切换；iOS 所有生理与运动曲线均支持右上角一键展开 **120Hz 零闪烁横屏全屏检视舱**。 |
| **分运动海报与解剖热力图** | 针对力量训练（总容量 + 60 肌腹正背面贝塞尔解剖热力图）、户外跑步（GPS 轨迹 + 配速）、骑行与综合有氧智能定制分享海报核心指标，告别无效心率噪音。 |
| **1Hz 蓝牙实时心率（iOS）** | 基于 `CoreBluetooth` 直连手表「心率推送」（`0x180D` / `0x2A37`），原生解析 8/16-bit BPM、`1/1024s` 精度 **RR-Interval** 间期与离腕传感器接触状态。 |
| **FR255 准备度越级合成** | 针对无原生准备度卡片的表款，融合昨晚睡眠分、近期睡眠趋势、身体电量、夜间 HRV 基线偏移、ACWR 急慢性负荷比与日均压力 **6 因子加权合成** 0–100 训练准备度。 |
| **免受限权限 iCloud 同步** | iOS 端基于 Security-Scoped Bookmark 绑定用户选定 iCloud Drive 目录（免费 Apple ID 7 天签名同样可用）；macOS 桌面端自动识别 iCloud Drive 归档 AI 教练报告。 |

---

## 🚀 快速开始

### 方式一：直接下载桌面端预编译安装包（macOS / Windows / Linux）

GitHub Actions 会在每次合并与发布标签（`v*`）时自动构建三端安装包，可前往 [GitHub Releases](https://github.com/Beace/CarbonTrack/releases) 或 Actions 产物直接下载：

- **macOS（Apple Silicon）**：`.dmg` 安装镜像 / `.app` 应用包
- **Windows（x64）**：`.exe` NSIS 安装程序
- **Linux（x64）**：`.deb` 安装包

> **macOS 社区自签名提示**：首次打开社区构建版若提示来源未验证，可在终端执行一次 `xattr -cr /Applications/CarbonTrack.app` 后启动。

### 方式二：本机编译安装桌面端（Tauri v2）

**环境要求**：Node.js 20+ · Rust stable（1.80+）· 对应平台 Tauri v2 系统依赖。

```bash
git clone https://github.com/Beace/CarbonTrack.git
cd CarbonTrack

# macOS 一键构建 Release 应用包、签名并安装到 /Applications/CarbonTrack.app
./scripts/install_mac.sh

# 跨平台（macOS / Windows / Linux）开发热重载
cd desktop
npm ci
npm run tauri dev

# 跨平台本地打包
npm run tauri build
```

### 方式三：iOS 模拟器零配置运行 & iPhone 真机一键安装

**环境要求**：macOS 15.0+ · Xcode 16.0+（Swift 6.0） · iOS 18.0+

```bash
open CarbonTrack.xcodeproj
```

- **模拟器体验**：选择任意 iPhone / iPad 模拟器按 `⌘R` 直接进入离线演示模式（可随时连接 `garmin.cn` 或 `garmin.com` 账号）；按 `⌘U` 运行 `CarbonTrackTests`。
- **iPhone 真机安装与 7 天续签**：
  ```bash
  cp .env.example .env.local
  # 编辑 .env.local 填入 DEVELOPMENT_TEAM 与唯一的 CARBONTRACK_BUNDLE_ID
  ./scripts/install_iphone.sh
  ```

---

## ⚙️ CI 与三端自动构建

仓库已在 [`.github/workflows/`](.github/workflows) 配置完整的 Desktop PC 持续集成与自动发版流水线：

| 工作流文件 | 触发条件 | 执行任务与构建产物 |
| :--- | :--- | :--- |
| [`desktop-ci.yml`](.github/workflows/desktop-ci.yml) | 推送至 `main` / `feat/**`、涉及 `desktop/**` 的 PR，或手动触发 | 1. **`verify`**（`ubuntu-latest`）：执行 `npx tsc --noEmit`、Vite 生产构建、`cargo test --locked`（Rust 单元测试）<br/>2. **`build-desktop`**（三平台矩阵打包）：<br/>• `macos-latest` → `CarbonTrack-Desktop-macOS-arm64`（`.dmg`、`.app`）<br/>• `windows-latest` → `CarbonTrack-Desktop-Windows-x64`（`.exe` NSIS）<br/>• `ubuntu-latest` → `CarbonTrack-Desktop-Linux-x64`（`.deb`） |
| [`desktop-release.yml`](.github/workflows/desktop-release.yml) | 推送 `v*` 标签或手动触发 | 复用 `desktop-ci.yml` 三端打包流程，自动将 `.dmg`、`.exe`、`.deb` 安装包附带 Release Notes 发布到对应的 GitHub Release。 |

---

## 🏗 工程架构

| 目录 / 文件 | 职责说明 |
| :--- | :--- |
| [`desktop/src-tauri/src/`](desktop/src-tauri/src) | **Rust Tauri v2 桌面核心**：`garmin.rs`（双区 `garmin.cn` / `garmin.com` 鉴权与遥测拉取）、`agent.rs`（AI 教练 Agent 引擎、5 个本地遥测工具与 iCloud/本地归档）、`models.rs`、`demo.rs`、`lib.rs` |
| [`desktop/src/`](desktop/src) | **React 19 + TypeScript 桌面界面**：`MyDayV2.tsx`、`StrengthSetsPanel.tsx`、`TrainingCalendarV2.tsx`、`AICoachV2.tsx`、`CarbonSidebar.tsx`、`TelemetryCharts.tsx`、`Modals.tsx`、`i18n.ts` |
| [`.github/workflows/`](.github/workflows) | Desktop PC 三端持续集成（`desktop-ci.yml`）与标签自动发版（`desktop-release.yml`） |
| [`CarbonTrack/`](CarbonTrack) | **iOS / iPadOS Swift 6 客户端**：`Models/`、`Services/`（双区直连、BLE `0x180D`、Keychain、iCloud 同步）、`Theme/`、`Views/` |
| [`CarbonTrackTests/`](CarbonTrackTests) | Swift Testing 单元测试套件 |
| [`scripts/`](scripts) | `install_mac.sh`（macOS 桌面端一键打包安装）与 `install_iphone.sh`（iPhone 真机安装与 7 天续签） |

---

## 🔒 隐私与安全

- **零中间服务器**：所有云端请求均由设备直连 `*.garmin.cn` 或 `*.garmin.com` 官方接口，不包含任何第三方统计 SDK、广告 SDK 或私有中转后端。
- **凭证与密钥本地隔离**：
  - **iOS / iPadOS**：访问令牌仅加密保存在本机 **iOS Keychain**（`kSecAttrAccessibleAfterFirstUnlock`），退出登录立即抹除。
  - **Desktop PC**：佳明会话与 AI 教练 API Key 仅保存在本机应用数据目录（macOS/Linux `0600` 权限），绝不写入 iCloud Drive 或任何第三方服务器。
- **可选云端归档**：历史曲线与 AI 教练报告默认本地保存，iCloud Drive 同步完全由用户自主开启或随时切换为仅本机存储。

---

## 📄 免责声明与开源协议

本项目为独立开发的第三方开源客户端，仅用于个人运动健康数据可视化与技术交流，**与 Garmin Ltd. 或佳明中国无任何官方隶属、授权或背书关系**。“Garmin”、“Forerunner” 等商标归其各自所有者所有；应用内生理与训练准备度指标及 AI 教练分析仅供参考，不构成医疗建议。

本项目基于 [MIT License](LICENSE) 开源。
