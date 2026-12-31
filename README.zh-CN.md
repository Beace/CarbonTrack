<div align="center">

<img src="docs/images/logo.png" width="88" height="88" alt="" />

# CarbonTrack

**佳明记录你的运动，CarbonTrack 帮你读懂每一次变化。**

[English](./README.md) · **简体中文**

[**下载桌面版**](https://github.com/Beace/CarbonTrack/releases/latest) · [58 秒 iOS 演示](https://github.com/Beace/CarbonTrack/releases/download/v1.0.0/CarbonTrack_Promo_58s_1080p.mp4) · [在 iPhone 或 iPad 上安装](#ios-build) · [数据与隐私](#privacy)

</div>

CarbonTrack 是一款面向 **Garmin Connect** 用户的开源训练日志，支持佳明中国区和国际区账号。你可以对照每周跑量、睡眠和心率，回看一次训练的细节，也可以让桌面端的 AI 教练帮你比较这周和上周的变化。

**[招募 10 位佳明用户一起体验](https://github.com/Beace/CarbonTrack/issues/6)** · 看完手表上的数字，你还有哪个问题没弄明白？

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/desktop/zh/01-my-day-dark.webp" />
  <img src="docs/images/desktop/zh/02-my-day-light.webp" width="100%" alt="桌面端今日概览，展示心率、睡眠、身体电量与近期训练记录" />
</picture>

## 先用演示数据体验

1. 在[最新版本](https://github.com/Beace/CarbonTrack/releases/latest)中下载适合你的安装包，支持 macOS（Apple 芯片）、Windows（x64）和 Linux（x64，Debian 安装包）。
2. 无需登录佳明账号，先在演示模式下查看「今日概览」。打开「运动记录」回看一次跑步，再到「体能趋势」看看最近几周跑量的变化。
3. 想查看自己的记录时，打开「偏好设置 → 佳明账号」，选择账号所在区域并登录。查看图表和训练日历无需配置 AI 模型。

[训练复盘](#workouts) · [AI 教练](#coach) · [手机和平板截图](#mobile) · [从源码构建](#build) · [工程架构](#architecture)

<a name="workouts"></a>

## 回看每一次训练

### 哪一段配速慢了？这次练到了哪些肌群？

沿路线对照配速和心率，找到变化最明显的路段。做完力量训练，可以从肌群热力图回看这次做了哪些动作、每组用了多大重量。

<table>
  <tr>
    <td width="50%" align="center" valign="top">
      <img src="docs/images/desktop/zh/03-strength-muscle-map.webp" width="100%" alt="力量训练与肌肉热力图" /><br/>
      <strong>力量训练</strong><br/>
      <sub>对照肌群热力图查看动作、组数、次数和负重。</sub>
    </td>
    <td width="50%" align="center" valign="top">
      <img src="docs/images/desktop/zh/04-activity-telemetry.webp" width="100%" alt="多通道运动心率曲线与轨迹" /><br/>
      <strong>跑步与骑行</strong><br/>
      <sub>对比心率、速度和步频，也可以导出 GPX 轨迹。</sub>
    </td>
  </tr>
</table>

### 这周的训练和前几周有什么不同？

<table>
  <tr>
    <td width="33.3%" align="center" valign="top">
      <img src="docs/images/desktop/zh/05-trends-cockpit.webp" width="100%" alt="体能趋势与 HRV 通道" /><br/>
      <strong>体能趋势</strong><br/>
      <sub>回顾近六周跑量，对照个人基线查看夜间心率变异性（HRV）。</sub>
    </td>
    <td width="33.3%" align="center" valign="top">
      <img src="docs/images/desktop/zh/06-cockpit-3m-frosted.webp" width="100%" alt="3M 毛玻璃深度检视舱" /><br/>
      <strong>曲线详情</strong><br/>
      <sub>点击锁定某个数据点，用左右方向键逐日查看。</sub>
    </td>
    <td width="33.3%" align="center" valign="top">
      <img src="docs/images/desktop/zh/07-training-calendar.webp" width="100%" alt="月度训练日历" /><br/>
      <strong>训练日历</strong><br/>
      <sub>把计划和实际完成的训练放在一起，查看每月跑量。</sub>
    </td>
  </tr>
</table>

<a name="coach"></a>

## 让桌面端 AI 教练帮你复盘

选择最近 7、14、30、90 天或自定义日期，围绕自己的训练记录提问。

> 对比最近 7 天和前 7 天，我的跑量、训练时长和平均睡眠时长分别变了多少？哪些天缺少记录？

你可以展开查看本次分析调用了哪些工具，之后再打开保存的 Markdown 报告。也可以让 AI 教练参考近期训练和日历，拟一份下周的训练计划。

支持在本机运行 Ollama，也可以接入自己的 OpenAI、Anthropic、Gemini、DeepSeek 或兼容 OpenAI 的服务。**选择远程模型时，你的问题和工具返回的数据会发送给该服务。** [了解数据如何处理](#privacy)

<table>
  <tr>
    <td width="33.3%" align="center" valign="top">
      <img src="docs/images/desktop/zh/08-ai-coach.webp" width="100%" alt="AI 教练工作台" /><br/>
      <strong>AI 教练</strong><br/>
      <sub>选择时间范围，查看工具调用记录和历史报告。</sub>
    </td>
    <td width="33.3%" align="center" valign="top">
      <img src="docs/images/desktop/zh/09-garmin-dual-sso.webp" width="100%" alt="佳明中国区与国际区双区登录" /><br/>
      <strong>佳明账号</strong><br/>
      <sub>登录前选择中国区或国际区。</sub>
    </td>
    <td width="33.3%" align="center" valign="top">
      <img src="docs/images/desktop/zh/10-ai-settings-icloud.webp" width="100%" alt="AI 服务商与 iCloud Drive 存储设置" /><br/>
      <strong>模型与存储</strong><br/>
      <sub>选择模型服务和报告的保存位置。</sub>
    </td>
  </tr>
</table>

<details>
<summary>AI 教练能查哪些数据？</summary>

[桌面端分析模块](desktop/src-tauri/src/agent.rs)在本机运行以下五个工具。

| 工具 | 查询内容 |
| --- | --- |
| `get_biometric_overview` | 睡眠、心率、HRV、压力、步数和训练准备度 |
| `get_workout_breakdown` | 单次运动明细、心率区间和力量训练容量 |
| `compare_periods` | 所选日期范围与上一等长周期之间的差值 |
| `get_recovery_and_anomalies` | 恢复指标、连续训练天数和肌群训练分布 |
| `get_schedule_context` | 日历空档、近期运动记录和可用的佳明课表 |

</details>

<a name="mobile"></a>

## iPhone 与 iPad

### 58 秒看完移动端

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

### 1. 今日概览与长期趋势

<table>
  <tr>
    <td width="25%" align="center" valign="top">
      <img src="docs/images/screens/01-my-day.webp" width="100%" alt="今日概览" /><br/>
      <strong>今日概览</strong><br/>
      <sub>FR255 6 因子训练准备度、身体电量与体重/身体年龄核心置顶</sub>
    </td>
    <td width="25%" align="center" valign="top">
      <img src="docs/images/screens/02-daily-telemetry.webp" width="100%" alt="全天心率与压力" /><br/>
      <strong>全天记录</strong><br/>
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
      <sub>从当天切换到全年，回看已缓存的历史曲线</sub>
    </td>
  </tr>
</table>

### 2. 训练详情与运动分享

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
      <sub>在地图上按配速或心率查看路线，回顾天气和运动曲线</sub>
    </td>
    <td width="25%" align="center" valign="top">
      <img src="docs/images/screens/07-strength-detail.webp" width="100%" alt="力量训练与肌肉热力图" /><br/>
      <strong>力量训练与肌群热力图</strong><br/>
      <sub>查看肌群分布，并将每组负重写回佳明</sub>
    </td>
    <td width="25%" align="center" valign="top">
      <img src="docs/images/screens/08-poster-share.webp" width="100%" alt="生成运动海报" /><br/>
      <strong>运动分享海报</strong><br/>
      <sub>按跑步/力量/骑行/有氧自适应核心指标，3 种版式 × 4 套涂装高清导出</sub>
    </td>
  </tr>
</table>

### 3. 训练日历和 iPad 双栏视图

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
    <sub><strong>iPad 双栏视图</strong> · 左侧浏览训练，右侧查看详情。</sub>
  </p>
</div>

<a name="privacy"></a>

## 数据与隐私

- **佳明同步。** 设备直连佳明中国区（`garmin.cn`）或国际区（`garmin.com`）。手机和平板在账号菜单中选择区域，桌面端在「偏好设置 → 佳明账号」中选择。
- **AI 分析。** 工具在电脑上查询记录，所选模型处理你的问题和工具返回的结果，其中可能包含健康与运动数据。希望模型推理也留在电脑上，可以选择本机运行的 Ollama。
- **报告存储。** 桌面端在本机保存会话和报告。macOS 检测到可用的 iCloud Drive 时，默认也会将报告归档到 `iCloud Drive/CarbonTrack/AI-Coach`。选择「仅本机存储」后，新报告将不再同步到 iCloud。模型连接和报告存储分别设置。
- **账号凭证。** iOS 和 iPadOS 使用钥匙串保存佳明令牌。桌面端在本机应用数据目录保存佳明会话和模型服务密钥。密钥用于向模型服务验证身份，不写入报告归档。

**你最想从训练记录里弄清楚什么？** 欢迎[在招募帖里留言](https://github.com/Beace/CarbonTrack/issues/6)。告诉我们你用的平台和想回答的问题就好，请勿公开个人健康记录、运动轨迹或账号凭证。

<details>
<summary>更多功能与佳明登录方式</summary>

| 功能 | 使用方式 |
| --- | --- |
| 桌面端 | 在今日概览、运动记录、体能趋势、训练计划和 AI 教练之间切换。macOS 还支持菜单栏和小组件。 |
| 训练准备度 | 对于 Forerunner 255 等表款，CarbonTrack 综合睡眠分数、近期睡眠、身体电量、夜间 HRV 与基线的偏差、急慢性训练负荷比和压力，自行估算 0–100 分的训练准备度。 |
| 力量训练和分享 | 查看肌群热力图，将每组负重写回佳明，或为跑步、骑行、力量训练和有氧运动导出分享海报。 |
| 蓝牙实时心率 | 在兼容的手表上开启心率广播，查看实时读数。[iOS 端](CarbonTrack/Services/GarminBLEHeartRateService.swift)还可以读取设备提供的 RR 间期。 |
| 语言 | 在桌面端偏好设置或移动端账号菜单切换简体中文和英文。 |
| iCloud Drive | 在 iPhone 或 iPad 上选择同步历史记录的文件夹。在 macOS 上可以归档 AI 教练报告。 |

| 账号区域 | SSO 登录入口 | 数据接口域名 | 支持鉴权通道 |
| :--- | :--- | :--- | :--- |
| **佳明中国区（CN）** | `sso.garmin.cn` | `connectapi.garmin.cn` | 官方 WebView SSO → DI-OAuth2（到期静默刷新）、`ST` 服务票据、Personal API Key、Bearer Token |
| **佳明国际区（Global）** | `sso.garmin.com` | `connectapi.garmin.com` | 官方 WebView SSO → DI-OAuth2（到期静默刷新）、`ST` 服务票据、Personal API Key、Bearer Token |

</details>

<a name="build"></a>

## 安装与构建

**[下载桌面版](https://github.com/Beace/CarbonTrack/releases/latest)** · macOS（Apple 芯片）选 `.dmg`，Windows（x64）选 `.exe`，Debian 系 Linux（x64）选 `.deb`。

> macOS 版使用临时签名，首次启动时系统可能提示无法验证开发者。

### 本机编译桌面端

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

<a name="ios-build"></a>

### 用 Xcode 安装 iOS 或 iPadOS 版

**环境要求**：macOS 15.0+ · Xcode 16.0+（Swift 6.0） · iOS 18.0+

```bash
open CarbonTrack.xcodeproj
```

- **模拟器体验**：选择任意 iPhone / iPad 模拟器按 `⌘R` 直接进入离线演示模式（可随时连接 `garmin.cn` 或 `garmin.com` 账号）；按 `⌘U` 运行 `CarbonTrackTests`。
- **iPhone 真机安装与 7 天续签**
  ```bash
  cp .env.example .env.local
  # 编辑 .env.local 填入 DEVELOPMENT_TEAM 与唯一的 CARBONTRACK_BUNDLE_ID
  ./scripts/install_iphone.sh
  ```

<a name="architecture"></a>

## 工程架构

| 目录 / 文件 | 职责说明 |
| :--- | :--- |
| [`desktop/src-tauri/src/`](desktop/src-tauri/src) | **Rust Tauri v2 桌面核心**：`garmin.rs`（双区 `garmin.cn` / `garmin.com` 鉴权与遥测拉取）、`agent.rs`（AI 教练 Agent 引擎、5 个本地遥测工具与 iCloud/本地归档）、`models.rs`、`demo.rs`、`lib.rs` |
| [`desktop/src/`](desktop/src) | **React 19 + TypeScript 桌面界面**：`MyDayV2.tsx`、`StrengthSetsPanel.tsx`、`TrainingCalendarV2.tsx`、`AICoachV2.tsx`、`CarbonSidebar.tsx`、`TelemetryCharts.tsx`、`Modals.tsx`、`i18n.ts` |
| [`.github/workflows/`](.github/workflows) | Desktop PC 三端持续集成（`desktop-ci.yml`）与标签自动发版（`desktop-release.yml`） |
| [`CarbonTrack/`](CarbonTrack) | **iOS / iPadOS Swift 6 客户端**：`Models/`、`Services/`（双区直连、BLE `0x180D`、Keychain、iCloud 同步）、`Theme/`、`Views/` |
| [`CarbonTrackTests/`](CarbonTrackTests) | Swift Testing 单元测试套件 |
| [`scripts/`](scripts) | `install_mac.sh`（macOS 桌面端一键打包安装）与 `install_iphone.sh`（iPhone 真机安装与 7 天续签） |

[![Desktop CI](https://github.com/Beace/CarbonTrack/actions/workflows/desktop-ci.yml/badge.svg)](https://github.com/Beace/CarbonTrack/actions/workflows/desktop-ci.yml)
[![Tauri v2](https://img.shields.io/badge/Desktop-Tauri%20v2%20(macOS%20%7C%20Win%20%7C%20Linux)-24C8DB?style=flat-square&logo=tauri&logoColor=white)](desktop)
[![Swift 6.0](https://img.shields.io/badge/Mobile-Swift%206.0%20%7C%20iOS%2018%2B%20%7C%20iPadOS-FF5541?style=flat-square&logo=swift&logoColor=white)](CarbonTrack.xcodeproj)
[![License](https://img.shields.io/badge/License-MIT-353438?style=flat-square)](LICENSE)

## ⚙️ CI 与三端自动构建

[查看桌面端构建和发版工作流](.github/workflows)

| 工作流文件 | 触发条件 | 执行任务与构建产物 |
| :--- | :--- | :--- |
| [`desktop-ci.yml`](.github/workflows/desktop-ci.yml) | `main` / `feat/**` 分支的桌面代码、构建工作流或 macOS 安装脚本变更，面向 `main` 的相关 PR，或手动触发 | 1. **`verify`**（`ubuntu-latest`）：执行 `npx tsc --noEmit`、Vite 生产构建、`cargo test --locked`（Rust 单元测试）<br/>2. **`build-desktop`**（三平台矩阵打包）：<br/>• `macos-latest` → `CarbonTrack-Desktop-macOS-arm64`（`.dmg`、`.app`）<br/>• `windows-latest` → `CarbonTrack-Desktop-Windows-x64`（`.exe` NSIS）<br/>• `ubuntu-latest` → `CarbonTrack-Desktop-Linux-x64`（`.deb`） |
| [`desktop-release.yml`](.github/workflows/desktop-release.yml) | 推送 `v*` 标签或手动触发 | 复用 `desktop-ci.yml` 三端打包流程，自动将 `.dmg`、`.exe`、`.deb` 安装包附带 Release Notes 发布到对应的 GitHub Release。 |

## 📄 免责声明与开源协议

本项目为独立开发的第三方开源客户端，仅用于个人运动健康数据可视化与技术交流，**与 Garmin Ltd. 或佳明中国无任何官方隶属、授权或背书关系**。“Garmin”、“Forerunner” 等商标归其各自所有者所有；应用内生理与训练准备度指标及 AI 教练分析仅供参考，不构成医疗建议。

本项目基于 [MIT License](LICENSE) 开源。
