# CarbonTrack

**CarbonTrack** 是一款基于 **Swift 6 + SwiftUI** 原生构建的高性能运动与健康遥测 iOS 客户端，专为 **佳明中国区（`garmin.cn`）** 生态与佳明运动手表（如 Forerunner / fēnix 系列）打造。

应用采用 **「碳纤暗黑 × 赛道钛白」** 双外观设计语言（默认跟随 iOS 系统深浅色切换），融合 `CoreBluetooth` 1Hz 蓝牙秒级实时心率接收、全维度健康趋势引擎、免付费开发者权限的 iCloud Drive 跨设备历史曲线无损同步，以及跑姿轨迹、肌肉激活热力图与运动海报分享体验。

---

## 核心特性

### 1. 佳明中国区（`garmin.cn`）原生直连与安全鉴权
- **内置官方安全登录页**：通过应用内 `WKWebView` 完成 `sso.garmin.cn` 登录并自动换取 DI-OAuth2 会话令牌，支持到期静默刷新。
- **多通道凭证兼容**：同时支持 `ST-...` 服务票据、佳明官方 `Personal API Key` 与 `OAuth2 Bearer Token` 手动导入。
- **零中间服务器**：所有请求由设备直连 `*.garmin.cn` 官方接口，登录凭证仅加密存储于本机 **iOS Keychain（钥匙串）**。

### 2. 蓝牙 `1Hz` 秒级实时心率直连（BLE `0x180D` / `0x2A37`）
- 原生解析 Bluetooth SIG 标准心率广播帧（兼容 8-bit / 16-bit BPM、`1/1024s` 精度 **RR-Interval** 间期与离腕传感器接触状态检测）。
- 手表开启「心率推送（Broadcast Heart Rate）」后自动发现并秒连，支持后台挂起节能与回到前台自动重连。

### 3. 全维度今日遥测与 FR255 训练准备度合成
- **核心生理与负荷看板**：身体电量（含睡眠充能/活动耗能事件归因）、训练准备度（6 因子加权合成）、训练状态与短期/长期负荷比（ACWR）、全天心率与最近 4 小时微趋势、睡眠评分与睡眠教练（含零星小睡）、夜间 HRV 基线通道、压力分布、步数目标连胜、卡路里（活跃 + 基础代谢）、体重/BMI、身体年龄、血氧 SpO2 与呼吸频率、饮水与汗液估算。
- **开箱即用演示模式**：未登录账号时自动加载完整离线演示数据，可在模拟器或真机直接体验全部交互与图表。

### 4. 多时间尺度历史趋势与 iCloud Drive 无损同步
- 支持 **今日 / 7天 / 1个月 / 3个月 / 6个月 / 1年** 多周期切换及历史自然年（如 2024、2025 年）回溯。
- **智能分级缓存**：历史自然年数据本地永久缓存（0ms 瞬开）；滚动周期按指标动态 TTL 刷新。
- **免受限权限 iCloud 同步**：支持通过 Security-Scoped Bookmark 绑定用户选定的 iCloud Drive 文件夹，即使使用 **免费个人 Apple ID（7 天签名）** 也能在多台 iPhone / iPad 间自动无损合并历史归档。

### 5. 跑步、力量训练深度解析与训练中心
- **户外跑步与海报**：原生 `MapKit` 配速/心率双模式着色轨迹地图、Haversine 整公里路标、多维流式遥测曲线（心率/功率/配速/海拔/步频/触地时间）、一键导出标准 `.gpx` 轨迹与高对比度运动分享海报。
- **力量训练与肌肉热力图**：自动映射佳明动作识别结果，支持按组在线修改/同步器械负重，并实时渲染前后视图解剖肌肉容量激活热力图。
- **训练中心（Training Hub）**：个人纪录（跑步 PB + 佳明 5 项步数纪录）、已获徽章与等级进度、跑鞋/装备里程管理与活动绑定、结构化间歇课表、月度训练日历。
- **自适应多尺寸布局**：完整适配标准 iPhone 竖屏、小屏紧凑高度以及大屏展开态 / iPad 双栏与侧边导轨（Side Navigation Rail）布局。

---

## 环境要求

- **macOS**：macOS 15.0+
- **Xcode**：Xcode 16.0+（Swift 6.0，启用 `MainActor` 默认隔离与严格并发检查）
- **目标系统**：iOS 18.0+

---

## 快速开始

### 1. 模拟器运行（零配置）

克隆仓库后无需配置开发者签名即可直接在 iOS Simulator 编译运行（默认进入完整演示模式，也可直接连接 `garmin.cn` 账号同步云端数据）：

```bash
git clone https://github.com/beace/CarbonTrack.git
cd CarbonTrack
open CarbonTrack.xcodeproj
```

在 Xcode 顶部设备栏选择任意 iPhone 模拟器（如 `iPhone 16 Pro`），按下 `⌘R` 即可运行；按下 `⌘U` 运行 `CarbonTrackTests` 单元测试套件。

### 2. 真机编译安装与签名续期（支持免费个人 Apple ID）

项目内置一键真机编译与安装脚本 [`scripts/install_iphone.sh`](scripts/install_iphone.sh)（基于 `xcodebuild -allowProvisioningUpdates` 与 `xcrun devicectl`）：

1. 复制环境变量模板并填入你的 Apple Developer Team ID（可在 `Xcode -> Settings -> Accounts` 查看，或直接在 Xcode Signing 中选择你的 Personal Team）：

```bash
cp .env.example .env.local
```

编辑 `.env.local`：

```dotenv
DEVELOPMENT_TEAM=YOUR_APPLE_TEAM_ID
# 如使用免费个人 Apple ID，请修改为全局唯一的 Bundle ID：
CARBONTRACK_BUNDLE_ID=com.yourname.carbontrack
```

> `.env.local` 已加入 `.gitignore`，不会被提交到 Git 仓库。

2. 将 iPhone 通过数据线或同一局域网连接到 Mac 并保持解锁，执行：

```bash
chmod +x scripts/install_iphone.sh
./scripts/install_iphone.sh
```

---

## 项目结构

```text
CarbonTrack/
├── CarbonTrack/
│   ├── CarbonTrackApp.swift              # App 入口、前台自动增量同步与 BLE 生命周期托管
│   ├── Assets.xcassets/                  # 应用图标与品牌矢量/位图资源
│   ├── Models/
│   │   ├── TelemetryModels.swift         # 9 大核心遥测领域模型与格式化工具
│   │   ├── AdvancedTelemetryModels.swift # 训练准备度合成器、肌肉映射、等级/个人纪录/课表模型
│   │   └── DemoTelemetryData.swift       # 离线演示快照与多周期曲线生成器
│   ├── Services/
│   │   ├── GarminCNAuthService.swift     # garmin.cn DI-OAuth2 / OAuth1 / Personal API Key 鉴权与签名
│   │   ├── GarminCNAPIClient.swift       # 佳明中国云端接口并发拉取与快照构建
│   │   ├── GarminCNAPIClient+Advanced.swift # 趋势分片拉取、力量训练负重回写、装备管理与 GPX 导出
│   │   ├── GarminBLEHeartRateService.swift  # CoreBluetooth 0x180D/0x2A37 实时心率广播接收器
│   │   ├── TelemetryHistoryCacheStore.swift # 本地持久化历史归档与 iCloud Drive 无损合并引擎
│   │   ├── KeychainVault.swift           # iOS 钥匙串会话安全存取
│   │   └── CarbonTrackStore.swift        # 全局 @Observable 状态仓库
│   ├── Theme/
│   │   ├── CarbonTheme.swift             # 碳纤暗黑 / 赛道钛白双主题 Token、弹簧动效、触感与自适应栅格
│   │   └── TelemetryComponents.swift     # 仪表盘圆环、流式曲线、微趋势图与通用遥测卡片组件
│   └── Views/                            # 我的一天、健康趋势、活动列表/详情、轨迹海报、力量热力图、训练中心等视图
├── CarbonTrackTests/
│   └── CarbonTrackTests.swift            # Swift Testing 单元测试（鉴权签名、BLE 帧解析、缓存迁移、自适应布局等）
└── scripts/
    └── install_iphone.sh                 # 真机一键编译签名与安装/续期脚本
```

---

## 隐私与安全说明

- **本地优先**：应用不包含任何第三方统计 SDK、广告 SDK 或私有中转后端。
- **凭证隔离**：`GarminCNSession` 访问令牌与刷新令牌仅保存在 iOS 系统 `Keychain`（`kSecAttrAccessibleAfterFirstUnlock`）；退出登录时立即从钥匙串与本地快照缓存中彻底清除。
- **可选云同步**：历史曲线缓存默认仅存于应用沙盒 `Application Support`；仅当用户主动选择 iCloud Drive 目录后，才会向该目录读写遥测历史归档 JSON。

---

## 免责声明

本项目为独立开发的第三方开源客户端，仅用于个人运动健康数据可视化与学习交流，**与 Garmin Ltd. 或佳明（Garmin China）无任何官方隶属、授权或背书关系**。"Garmin"、"Forerunner" 等相关商标均归其各自所有者所有。健康与训练准备度指标仅供参考，不构成任何医疗建议。

---

## 开源协议

本项目基于 [MIT License](LICENSE) 开源。
