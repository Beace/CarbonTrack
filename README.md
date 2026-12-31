<div align="center">

<img src="docs/images/logo.png" width="88" height="88" alt="" />

# CarbonTrack

**Your Garmin tracks the numbers. CarbonTrack helps you understand them.**

**English** · [简体中文](./README.zh-CN.md)

[**Download for desktop**](https://github.com/Beace/CarbonTrack/releases/latest) · [58-second iOS demo](https://github.com/Beace/CarbonTrack/releases/download/v1.0.0/CarbonTrack_Promo_58s_1080p.mp4) · [Build for iPhone or iPad](#ios-build) · [Privacy](#privacy)

</div>

CarbonTrack is an open-source training log for **Garmin Connect**. Follow your weekly mileage alongside sleep and heart rate, revisit a single workout, or ask the optional desktop AI Coach what changed since last week. Connect a **Garmin China** or **Garmin Global** account.

**[Looking for 10 Garmin testers](https://github.com/Beace/CarbonTrack/issues/6)** · What’s one question you still have after checking your watch?

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/desktop/en/01-my-day-dark.webp" />
  <img src="docs/images/desktop/en/02-my-day-light.webp" width="100%" alt="My Day on desktop showing heart rate, sleep, Body Battery and recent training" />
</picture>

## Try it with sample data

1. [Download the latest release](https://github.com/Beace/CarbonTrack/releases/latest) for macOS (Apple silicon), Windows (x64) or Linux (x64, Debian package).
2. Explore **My Day** in demo mode without a Garmin account. Open **Activities** to inspect a run, then **Trends** to see how your week compares with earlier weeks.
3. To see your own data, open **Preferences → Garmin**, choose your account region and sign in. You can use the charts and training calendar without setting up an AI provider.

[Workout details](#workouts) · [AI Coach](#coach) · [Mobile screenshots](./README.zh-CN.md#mobile) · [Build from source](#build) · [Architecture](#architecture)

<a name="workouts"></a>

## Review your training

### Where did your pace change? Which muscles did you train?

On a run, compare pace and heart rate along your route. After a strength session, review the sets behind each area of the muscle map.

<table>
  <tr>
    <td width="50%" align="center" valign="top">
      <img src="docs/images/desktop/en/03-strength-muscle-map.webp" width="100%" alt="Strength Training Muscle Heatmap" /><br/>
      <strong>Strength training</strong><br/>
      <sub>Check sets, reps and weights alongside the muscle map.</sub>
    </td>
    <td width="50%" align="center" valign="top">
      <img src="docs/images/desktop/en/04-activity-telemetry.webp" width="100%" alt="Activity Heart Rate & Movement Track" /><br/>
      <strong>Runs and rides</strong><br/>
      <sub>Compare heart rate, speed and cadence. Export the route as a GPX file.</sub>
    </td>
  </tr>
</table>

### How has your training changed over the past few weeks?

<table>
  <tr>
    <td width="33.3%" align="center" valign="top">
      <img src="docs/images/desktop/en/05-trends-cockpit.webp" width="100%" alt="Health Trends & HRV Corridor" /><br/>
      <strong>Trends</strong><br/>
      <sub>See six weeks of running distance and compare nightly HRV with your baseline.</sub>
    </td>
    <td width="33.3%" align="center" valign="top">
      <img src="docs/images/desktop/en/06-cockpit-3m-frosted.webp" width="100%" alt="Frosted Glass 3M Telemetry Cockpit" /><br/>
      <strong>Chart detail</strong><br/>
      <sub>Pin a reading and step through nearby dates with the arrow keys.</sub>
    </td>
    <td width="33.3%" align="center" valign="top">
      <img src="docs/images/desktop/en/07-training-calendar.webp" width="100%" alt="Monthly Training Calendar" /><br/>
      <strong>Training calendar</strong><br/>
      <sub>See planned and completed workouts together and check monthly mileage.</sub>
    </td>
  </tr>
</table>

<a name="coach"></a>

## Ask the desktop AI Coach

Select a date range or use a preset for the last 7, 14, 30 or 90 days. Try asking about a change you noticed.

> Compare my last seven days with the previous seven. How did my running distance, workout time and average sleep change? Flag any days with missing data.

Review the tool calls behind the answer and open the saved Markdown report later. You can also ask for a draft training plan based on your recent workouts and calendar.

Use a local Ollama model or connect your own OpenAI, Anthropic, Gemini, DeepSeek or OpenAI-compatible endpoint. **If you choose a remote model, it receives your questions and the data returned by the tools.** [How data is handled](#privacy)

<table>
  <tr>
    <td width="33.3%" align="center" valign="top">
      <img src="docs/images/desktop/en/08-ai-coach.webp" width="100%" alt="CarbonTrack AI Coach Workspace" /><br/>
      <strong>AI Coach</strong><br/>
      <sub>Choose a date range, inspect the tool calls and revisit saved reports.</sub>
    </td>
    <td width="33.3%" align="center" valign="top">
      <img src="docs/images/desktop/en/09-garmin-dual-sso.webp" width="100%" alt="Garmin China and Global Dual-Region SSO" /><br/>
      <strong>Garmin account</strong><br/>
      <sub>Choose Garmin China or Garmin Global before signing in.</sub>
    </td>
    <td width="33.3%" align="center" valign="top">
      <img src="docs/images/desktop/en/10-ai-settings-icloud.webp" width="100%" alt="AI Provider and iCloud Drive Storage Preferences" /><br/>
      <strong>Model and storage</strong><br/>
      <sub>Select a model provider and choose where to save reports.</sub>
    </td>
  </tr>
</table>

<details>
<summary>What can the coach read?</summary>

The [desktop agent](desktop/src-tauri/src/agent.rs) runs five tools on your device.

| Tool | What it checks |
| --- | --- |
| `get_biometric_overview` | Sleep, heart rate, HRV, stress, steps and training readiness |
| `get_workout_breakdown` | Individual workouts, heart rate zones and strength training volume |
| `compare_periods` | Differences between the selected date range and the preceding range of equal length |
| `get_recovery_and_anomalies` | Recovery signals, consecutive training days and muscle group balance |
| `get_schedule_context` | Upcoming calendar slots, recent activity and available Garmin workouts |

</details>

<a name="mobile"></a>

## On iPhone and iPad

Review your heart rate throughout the day, follow a run on the map, or share a workout poster. On iPad, browse your training log and inspect a session side by side.

[See the mobile gallery (Chinese)](./README.zh-CN.md#mobile) · [Watch the 58-second demo](https://github.com/Beace/CarbonTrack/releases/download/v1.0.0/CarbonTrack_Promo_58s_1080p.mp4) · [Build with Xcode](#ios-build)

<a name="privacy"></a>

## Where your data goes

- **Garmin sync.** Your device connects directly to Garmin Global (`garmin.com`) or Garmin China (`garmin.cn`). On iPhone and iPad, choose the region in the account menu. On desktop, open Preferences → Garmin.
- **AI analysis.** The tools run on your computer. The model you select processes your request and tool results, which can include health and workout data. For on-device inference, use a locally hosted model such as Ollama.
- **Saved reports.** The desktop app saves sessions and reports locally. By default, it also uses `iCloud Drive/CarbonTrack/AI-Coach` when available on macOS. Choose **Local Storage Only** to keep new reports out of iCloud. This setting is separate from your model choice.
- **Credentials.** iOS and iPadOS use Keychain for Garmin tokens. The desktop app stores the Garmin session and AI provider key in the local app data directory. The provider key is used to authenticate model requests and is excluded from report archives.

**What would you like to learn from your training history?** [Join the discussion](https://github.com/Beace/CarbonTrack/issues/6). A question and your platform are enough. Please leave out personal health records, GPS routes and credentials.

<details>
<summary>More features and Garmin sign-in options</summary>

| Feature | What you can do |
| --- | --- |
| Desktop | Switch between My Day, Activities, Trends, Training and AI Coach. On macOS, view your stats in the menu bar and widgets. |
| Training readiness | On watches such as the Forerunner 255, CarbonTrack estimates a score from 0 to 100 using sleep score, sleep history, Body Battery, nightly HRV relative to baseline, training load ratio and stress. This is CarbonTrack’s own estimate. |
| Strength and sharing | Review a 60-muscle map, sync set weights back to Garmin, and export workout posters for runs, rides, strength sessions and cardio. |
| Live heart rate | View readings from a compatible watch broadcasting heart rate over Bluetooth. The [iOS service](CarbonTrack/Services/GarminBLEHeartRateService.swift) also reads RR intervals when available. |
| Language | Switch between English and Simplified Chinese in desktop preferences or the mobile account menu. |
| iCloud Drive | Choose a history folder on iOS or iPadOS. On macOS, AI Coach can archive reports to iCloud Drive. |

| Region | SSO Portal | API Endpoint | Auth Flows Supported |
| :--- | :--- | :--- | :--- |
| **Garmin Global** | `sso.garmin.com` | `connectapi.garmin.com` | Native WebView SSO → DI-OAuth2 (auto silent refresh), Service Ticket (`ST`), Personal API Key, Bearer Token |
| **Garmin China** | `sso.garmin.cn` | `connectapi.garmin.cn` | Native WebView SSO → DI-OAuth2 (auto silent refresh), Service Ticket (`ST`), Personal API Key, Bearer Token |

</details>

<a name="build"></a>

## Installation and builds

**[Download for desktop](https://github.com/Beace/CarbonTrack/releases/latest)** · Choose `.dmg` for Apple silicon Macs, `.exe` for Windows x64 or `.deb` for Debian-based Linux x64.

> The macOS build is ad hoc signed. macOS may display an unverified developer warning on first launch.

### Build the desktop app from source

**Prerequisites**: Node.js 20+, Rust stable toolchain (1.80+), and platform WebView/Tauri dependencies ([Tauri v2 prerequisites](https://v2.tauri.app/start/prerequisites/)).

```bash
git clone https://github.com/Beace/CarbonTrack.git
cd CarbonTrack

# macOS: one-command release build, ad-hoc sign, and install to /Applications/CarbonTrack.app
./scripts/install_mac.sh

# Cross-platform (macOS / Windows / Linux) development hot-reload
cd desktop
npm ci
npm run tauri dev

# Cross-platform production bundle
npm run tauri build
```

<a name="ios-build"></a>

### iOS and iPadOS (Xcode 16+, Swift 6, iOS 18+)

```bash
open CarbonTrack.xcodeproj
```

- **Simulator** — Select any iPhone or iPad simulator and press `⌘R` to explore offline Demo Mode immediately (or sign into `garmin.com` / `garmin.cn` anytime). Press `⌘U` to run `CarbonTrackTests`.
- **Install on an iPhone and renew a 7-day signature**
  ```bash
  cp .env.example .env.local
  # Set DEVELOPMENT_TEAM and your unique CARBONTRACK_BUNDLE_ID in .env.local
  ./scripts/install_iphone.sh
  ```

<a name="architecture"></a>

## Architecture

| Path | Responsibility |
| :--- | :--- |
| [`desktop/src-tauri/src/`](desktop/src-tauri/src) | **Rust Tauri v2 Core**: `garmin.rs` (Dual-region `garmin.com` / `garmin.cn` OAuth1/DI-OAuth2 auth & telemetry sync), `agent.rs` (AI Coach agent loop, 5 deterministic local tools, iCloud Drive & local persistence), `models.rs`, `demo.rs`, `lib.rs` (IPC commands & native WebView windows) |
| [`desktop/src/`](desktop/src) | **React 19 + TypeScript UI**: `MyDayV2.tsx`, `StrengthSetsPanel.tsx`, `TrainingCalendarV2.tsx`, `AICoachV2.tsx`, `CarbonSidebar.tsx`, `TelemetryCharts.tsx`, `Modals.tsx` (Frosted Telemetry Cockpit, Preferences, Poster Workshop), `i18n.ts` |
| [`.github/workflows/`](.github/workflows) | Cross-platform Desktop CI (`desktop-ci.yml`) & Automated Tag Release (`desktop-release.yml`) |
| [`CarbonTrack/`](CarbonTrack) | **iOS / iPadOS Swift 6 App**: `Models/` (biometrics & readiness synthesizer), `Services/` (dual-region Garmin auth, BLE `0x180D` live HR, Keychain, iCloud sync), `Theme/`, `Views/` |
| [`CarbonTrackTests/`](CarbonTrackTests) | Swift Testing unit suite (RFC 5849 OAuth1 signing, BLE frame parsing, calendar deduplication, iCloud merge, adaptive layout) |
| [`scripts/`](scripts) | `install_mac.sh` (macOS desktop build & install) and `install_iphone.sh` (iPhone device build & 7-day re-sign) |

[![Desktop CI](https://github.com/Beace/CarbonTrack/actions/workflows/desktop-ci.yml/badge.svg)](https://github.com/Beace/CarbonTrack/actions/workflows/desktop-ci.yml)
[![Tauri v2](https://img.shields.io/badge/Desktop-Tauri%20v2%20(macOS%20%7C%20Win%20%7C%20Linux)-24C8DB?style=flat-square&logo=tauri&logoColor=white)](desktop)
[![Swift 6.0](https://img.shields.io/badge/Mobile-Swift%206.0%20%7C%20iOS%2018%2B%20%7C%20iPadOS-FF5541?style=flat-square&logo=swift&logoColor=white)](CarbonTrack.xcodeproj)
[![License](https://img.shields.io/badge/License-MIT-353438?style=flat-square)](LICENSE)

## ⚙️ CI & Automated Desktop Builds

[Browse desktop workflows](.github/workflows)

| Workflow | Trigger | Jobs & Artifacts |
| :--- | :--- | :--- |
| [`desktop-ci.yml`](.github/workflows/desktop-ci.yml) | Changes to desktop code, build workflows or the macOS install script on `main` / `feat/**`, relevant PRs to `main`, or manual dispatch | 1. **`verify`** (`ubuntu-latest`): `npx tsc --noEmit`, `npm run build` (Vite), `cargo test --locked` (Rust unit tests)<br/>2. **`build-desktop`** (3-OS matrix):<br/>• `macos-latest` → `CarbonTrack-Desktop-macOS-arm64` (`.dmg`, `.app`)<br/>• `windows-latest` → `CarbonTrack-Desktop-Windows-x64` (`.exe` NSIS)<br/>• `ubuntu-latest` → `CarbonTrack-Desktop-Linux-x64` (`.deb`) |
| [`desktop-release.yml`](.github/workflows/desktop-release.yml) | Git tags `v*` or manual dispatch | Reuses `desktop-ci.yml` and automatically attaches `.dmg`, `.exe`, and `.deb` installers with generated release notes to the matching GitHub Release. |

## 📄 Disclaimer & License

CarbonTrack is an independent, open-source third-party client created for personal biometric telemetry visualization and technical study. **It is not affiliated with, endorsed by, or officially connected to Garmin Ltd. or Garmin China.** "Garmin" and "Forerunner" are trademarks of their respective owners. Physiological readiness scores and AI Coach insights are for informational purposes only and do not constitute medical advice.

Licensed under the [MIT License](LICENSE).
