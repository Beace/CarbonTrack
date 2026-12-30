<div align="center">

<img src="docs/images/logo.png" width="116" height="116" alt="CarbonTrack Logo" />

# CarbonTrack

**支持佳明中国区（`garmin.cn`）与国际区（`garmin.com`）双区直连的 iOS / iPadOS（Swift 6）与 Desktop PC（Tauri v2）全平台运动健康遥测舱**

1Hz 蓝牙秒级实时心率直连 · FR255 6 因子训练准备度合成 · 中英双语自适应 · Tauri v2 桌面宽屏工作台

[![Swift 6.0](https://img.shields.io/badge/Swift-6.0-FF5541?style=flat-square&logo=swift&logoColor=white)](https://swift.org)
[![Tauri v2](https://img.shields.io/badge/Desktop-Tauri%20v2%20(macOS%20%7C%20Win%20%7C%20Linux)-24C8DB?style=flat-square&logo=tauri&logoColor=white)](desktop)
[![Platform](https://img.shields.io/badge/Mobile-iOS%2018.0%2B%20%7C%20iPadOS-1F1F22?style=flat-square&logo=apple&logoColor=white)](CarbonTrack.xcodeproj)
[![Garmin Cloud](https://img.shields.io/badge/Cloud-garmin.cn%20%2B%20garmin.com-00A572?style=flat-square)](CarbonTrack/Services/GarminCNAuthService.swift)
[![i18n](https://img.shields.io/badge/i18n-%E7%AE%80%E4%BD%93%E4%B8%AD%E6%96%87%20%7C%20English-F59E0B?style=flat-square)](CarbonTrack/Localizable.xcstrings)
[![BLE 1Hz](https://img.shields.io/badge/BLE%200x180D-1Hz%20Live%20HR-4EDEA3?style=flat-square)](CarbonTrack/Services/GarminBLEHeartRateService.swift)
[![License](https://img.shields.io/badge/License-MIT-353438?style=flat-square)](LICENSE)

[58s 功能巡礼](#-58s-完整功能巡礼) · [界面与交互总览](#-界面与交互总览) · [核心能力矩阵](#-核心能力矩阵) · [快速开始](#-快速开始) · [工程架构](#-工程架构) · [隐私与安全](#-隐私与安全)

</div>

---

## 🎬 58s 完整功能巡礼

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

---

## 📸 界面与交互总览

采用 **「碳纤暗黑 × 赛道钛白」** 双外观设计系统（默认跟随 iOS 系统深浅色切换），融合临界阻尼弹簧动效与同步触感反馈。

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

### 3. 训练中心：个人纪录、智能课表与月度日历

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

### 4. 大屏展开态与 iPad 自适应双栏座舱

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
| **佳明中国 / 国际双区原生直连** | 内置 `sso.garmin.cn`（中国区）与 `sso.garmin.com`（国际区）官方安全 `WKWebView` 登录，自动换取 **DI-OAuth2** 会话并支持到期静默刷新；兼容 `ST` 服务票据、`Personal API Key` 与 `Bearer Token` 导入。 |
| **中英双语与横屏遥测舱** | 默认跟随系统语言（非中英系统自动回退 English），支持头像卡片或长按快捷菜单实时切换；所有生理与运动趋势曲线均支持右上角一键展开 **120Hz 零闪烁横屏全屏检视舱**。 |
| **分运动海报与解剖热力图** | 针对力量训练（总容量 + 60 肌腹正背面贝塞尔解剖热力图）、户外跑步（GPS 轨迹 + 配速）、骑行与综合有氧智能定制分享海报核心指标，告别无效心率噪音。 |
| **1Hz 蓝牙实时心率** | 基于 `CoreBluetooth` 直连手表「心率推送」（`0x180D` / `0x2A37`），原生解析 8/16-bit BPM、`1/1024s` 精度 **RR-Interval** 间期与离腕传感器接触状态，前后台自动节能重连。 |
| **FR255 准备度越级合成** | 针对无原生准备度卡片的表款，融合昨晚睡眠分、近期睡眠趋势、身体电量、夜间 HRV 基线偏移、ACWR 急慢性负荷比与日均压力 **6 因子加权合成** 0–100 训练准备度。 |
| **免受限权限 iCloud 同步** | 基于 Security-Scoped Bookmark 绑定用户选定的 iCloud Drive 文件夹，**无需付费开发者 iCloud 容器权限**（免费个人 Apple ID 7 天签名同样可用），多台 iPhone / iPad 自动无损合并历史曲线。 |
| **云端双向写回与导出** | 支持在线修改并同步每日步数目标、目标体重、活动重命名、跑鞋装备绑定与力量训练单组器械负重；支持导出标准 `.gpx` 轨迹文件与高对比度赛道海报。 |
| **零配置离线演示模式** | 未登录账号时自动加载完整离线演示档案，克隆仓库后无需任何账号或签名配置即可在模拟器体验全部图表、地图、热力图与自适应布局。 |

---

## 🚀 快速开始

**环境要求**：macOS 15.0+ · Xcode 16.0+（Swift 6.0） · iOS 18.0+

### 方式一：iOS 模拟器零配置运行

```bash
git clone https://github.com/Beace/CarbonTrack.git
cd CarbonTrack
open CarbonTrack.xcodeproj
```

在 Xcode 顶部选择任意 iPhone / iPad 模拟器，按 `⌘R` 直接运行（默认进入完整演示模式，也可随时在右上角连接 `garmin.cn` 账号）；按 `⌘U` 运行 `CarbonTrackTests` 单元测试套件。

### 方式二：iPhone 真机一键编译安装与 7 天签名续期

仓库内置真机自动编译与安装脚本 [`scripts/install_iphone.sh`](scripts/install_iphone.sh)（兼容免费个人 Apple ID 与付费开发者账号）：

```bash
cp .env.example .env.local
```

编辑 `.env.local`（该文件已被 `.gitignore` 忽略，不会提交到 Git）：

```dotenv
DEVELOPMENT_TEAM=YOUR_APPLE_TEAM_ID
# 如使用免费个人 Apple ID，请自定义全局唯一的 Bundle ID：
CARBONTRACK_BUNDLE_ID=com.yourname.carbontrack
```

用数据线或同一局域网连接 iPhone 并解锁屏幕，执行一键安装/续签：

```bash
./scripts/install_iphone.sh
```

### 方式三：macOS / PC 桌面端（Tauri v2）一键编译并安装到本机

桌面端工程位于 [`desktop/`](desktop)（Rust + Tauri v2 + React 19 + TypeScript），内置原生佳明双区 SSO 安全登录窗口、无跨域并发遥测拉取、60 肌腹解剖热力图与专项运动海报导出：

```bash
# macOS 一键构建 Release 应用包并安装到 /Applications/CarbonTrack.app
./scripts/install_mac.sh

# 或进入开发热重载模式
cd desktop && npm install && npm run mac:dev
```

---

## 🏗 工程架构

| 目录 / 文件 | 职责说明 |
| :--- | :--- |
| [`CarbonTrack/CarbonTrackApp.swift`](CarbonTrack/CarbonTrackApp.swift) | 应用入口、深浅色外观托管、BLE 监听生命周期与前台 60s 增量同步调度 |
| [`CarbonTrack/Models/`](CarbonTrack/Models) | 9 大核心生理遥测模型、6 因子准备度合成器、解剖肌肉映射字典与离线演示数据集 |
| [`CarbonTrack/Services/`](CarbonTrack/Services) | `garmin.cn` 多通道鉴权、`connectapi.garmin.cn` 并发拉取/写回、BLE `0x180D` 心率接收器、Keychain 钥匙串与 iCloud Drive 历史归档合并引擎 |
| [`CarbonTrack/Theme/`](CarbonTrack/Theme) | 碳纤暗黑 / 赛道钛白动态色彩 Token、弹簧物理动效、触感反馈与多形态自适应栅格系统 |
| [`CarbonTrack/Views/`](CarbonTrack/Views) | 今日概览、全天生理流、体能趋势、多周期历史详情、轨迹与赛道海报、力量肌肉热力图、训练中心与双栏导航外壳 |
| [`CarbonTrackTests/`](CarbonTrackTests) | Swift Testing 单元测试（RFC 5849 OAuth1 签名、BLE 二进制帧解析、日历去重与单位换算、iCloud 归档迁移、自适应布局断点） |
| [`desktop/`](desktop) | **Tauri v2 桌面端 PC 应用**（`desktop/src-tauri` Rust 双区佳明鉴权与遥测引擎 + `desktop/src` 宽屏遥测驾驶舱、主从运动工作台与海报工坊） |
| [`scripts/install_mac.sh`](scripts/install_mac.sh) | macOS 桌面端一键 Release 打包、签名并安装到 `/Applications/CarbonTrack.app` |

---

## 🔒 隐私与安全

- **零中间服务器**：所有云端请求均由设备直连 `*.garmin.cn` 或 `*.garmin.com` 官方接口，不包含任何第三方统计 SDK、广告 SDK 或私有中转后端。
- **钥匙串硬件级隔离**：登录获取的访问令牌与刷新令牌仅加密保存在本机 **iOS Keychain**（`kSecAttrAccessibleAfterFirstUnlock`），退出登录时立即从钥匙串与本地缓存中彻底抹除。
- **可选云端归档**：历史曲线默认仅存于应用沙盒 `Application Support`；仅在用户主动绑定 iCloud Drive 文件夹后，才向该目录同步遥测历史 JSON。

---

## 📄 免责声明与开源协议

本项目为独立开发的第三方开源客户端，仅用于个人运动健康数据可视化与技术交流，**与 Garmin Ltd. 或佳明中国无任何官方隶属、授权或背书关系**。“Garmin”、“Forerunner” 等商标归其各自所有者所有；应用内生理与训练准备度指标仅供参考，不构成医疗建议。

本项目基于 [MIT License](LICENSE) 开源。
