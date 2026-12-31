<div align="center">

<img src="docs/images/logo.png" width="116" height="116" alt="CarbonTrack Logo" />

# CarbonTrack

**English** | [简体中文](./README.zh-CN.md)

**Cross-Platform Biometric Telemetry Cockpit & Local AI Coach for Garmin China (`garmin.cn`) & Garmin Global (`garmin.com`)**

Desktop PC (Tauri v2 · macOS / Windows / Linux) · iOS & iPadOS (Swift 6) · Dual-Region Garmin SSO · Local & iCloud AI Coach Agent · 1Hz BLE Live Heart Rate

[![Desktop CI](https://github.com/Beace/CarbonTrack/actions/workflows/desktop-ci.yml/badge.svg)](https://github.com/Beace/CarbonTrack/actions/workflows/desktop-ci.yml)
[![Tauri v2](https://img.shields.io/badge/Desktop-Tauri%20v2%20(macOS%20%7C%20Win%20%7C%20Linux)-24C8DB?style=flat-square&logo=tauri&logoColor=white)](desktop)
[![Swift 6.0](https://img.shields.io/badge/Mobile-Swift%206.0%20%7C%20iOS%2018%2B%20%7C%20iPadOS-FF5541?style=flat-square&logo=swift&logoColor=white)](CarbonTrack.xcodeproj)
[![Garmin Cloud](https://img.shields.io/badge/Garmin-garmin.cn%20%2B%20garmin.com-00A572?style=flat-square)](desktop/src-tauri/src/garmin.rs)
[![AI Coach](https://img.shields.io/badge/AI%20Coach-Local%20%2B%20iCloud%20Drive-3DD69C?style=flat-square)](desktop/src-tauri/src/agent.rs)
[![i18n](https://img.shields.io/badge/i18n-English%20%7C%20%E7%AE%80%E4%BD%93%E4%B8%AD%E6%96%87-F59E0B?style=flat-square)](desktop/src/i18n.ts)
[![BLE 1Hz](https://img.shields.io/badge/BLE%200x180D-1Hz%20Live%20HR-4EDEA3?style=flat-square)](CarbonTrack/Services/GarminBLEHeartRateService.swift)
[![License](https://img.shields.io/badge/License-MIT-353438?style=flat-square)](LICENSE)

[Desktop Cockpit](#-desktop-pc-cockpit-tauri-v2) · [Garmin Dual-Region](#-garmin-china--global-dual-region-sso) · [AI Coach Agent](#-lightweight-ai-coach-agent-local--icloud-drive) · [Core Capabilities](#-core-capabilities) · [Quick Start](#-quick-start) · [CI & Releases](#-ci--automated-desktop-builds) · [Architecture](#-architecture) · [Privacy & Security](#-privacy--security)

</div>

---

## 🖥️ Desktop PC Cockpit (Tauri v2)

Built with **Rust + Tauri v2 + React 19 + TypeScript**, CarbonTrack Desktop features a monochrome editorial telemetry design system (**Carbon Obsidian Dark × Titanium Daylight Light**), fluid Apple-inspired spring transitions, frosted-glass inspection modals, and full English / Simplified Chinese localization (auto-detecting system locale with English fallback).

### 1. My Day Biometric Cockpit — Carbon Obsidian Dark & Titanium Daylight Light

<table>
  <tr>
    <td width="50%" align="center" valign="top">
      <img src="docs/images/desktop/en/01-my-day-dark.webp" width="100%" alt="My Day Dark Mode" /><br/>
      <strong>My Day · Carbon Obsidian Dark</strong><br/>
      <sub>Single-viewport telemetry grid with FR255 6-factor Training Readiness, intraday Heart Rate, Body Battery, Sleep hypnogram, Steps, Stress, Calories, and 28-Day Rhythm Sidebar</sub>
    </td>
    <td width="50%" align="center" valign="top">
      <img src="docs/images/desktop/en/02-my-day-light.webp" width="100%" alt="My Day Light Mode" /><br/>
      <strong>My Day · Titanium Daylight Light</strong><br/>
      <sub>Crisp daylight contrast with live system theme following, instantaneous theme repaint, and zero visual clutter</sub>
    </td>
  </tr>
</table>

### 2. Multi-Sport Telemetry & 60-Muscle Anatomical Load Map

<table>
  <tr>
    <td width="50%" align="center" valign="top">
      <img src="docs/images/desktop/en/03-strength-muscle-map.webp" width="100%" alt="Strength Training Muscle Heatmap" /><br/>
      <strong>Strength & 60-Muscle Anatomical Load Map</strong><br/>
      <sub>Anterior & posterior Bezier muscle load heatmap, grouped exercise sets, live load writeback to Garmin Cloud, and sport-specific share posters</sub>
    </td>
    <td width="50%" align="center" valign="top">
      <img src="docs/images/desktop/en/04-activity-telemetry.webp" width="100%" alt="Activity Heart Rate & Movement Track" /><br/>
      <strong>Multi-Channel Workout Telemetry & Track</strong><br/>
      <sub>High-granularity Heart Rate / Speed / Cadence curves with mean baseline, pace/HR-colored movement track, HR zone breakdown, and <code>.GPX</code> export</sub>
    </td>
  </tr>
</table>

### 3. Longitudinal Trends, Frosted Inspection Cockpit & Training Calendar

<table>
  <tr>
    <td width="33.3%" align="center" valign="top">
      <img src="docs/images/desktop/en/05-trends-cockpit.webp" width="100%" alt="Health Trends & HRV Corridor" /><br/>
      <strong>HRV Corridor & 1D–1Y Trends</strong><br/>
      <sub>Nightly HRV baseline corridor, 6-week running volume, race predictions, and 11 switchable physiological curves</sub>
    </td>
    <td width="33.3%" align="center" valign="top">
      <img src="docs/images/desktop/en/06-cockpit-3m-frosted.webp" width="100%" alt="Frosted Glass 3M Telemetry Cockpit" /><br/>
      <strong>Frosted-Glass Detail Cockpit</strong><br/>
      <sub>Click-to-lock data points, keyboard stepping (<code>←</code> / <code>→</code>), missing-day gap honesty, and native fullscreen toggle</sub>
    </td>
    <td width="33.3%" align="center" valign="top">
      <img src="docs/images/desktop/en/07-training-calendar.webp" width="100%" alt="Monthly Training Calendar" /><br/>
      <strong>Monthly Training Calendar</strong><br/>
      <sub>Deduplicated completed workouts & structured plans, running mileage totals, and local quick-assign workout scheduling</sub>
    </td>
  </tr>
</table>

### 4. Lightweight AI Coach Agent & Garmin Dual-Region SSO

<table>
  <tr>
    <td width="33.3%" align="center" valign="top">
      <img src="docs/images/desktop/en/08-ai-coach.webp" width="100%" alt="CarbonTrack AI Coach Workspace" /><br/>
      <strong>Biometric AI Coach Workspace</strong><br/>
      <sub>Selectable <code>7D / 14D / 30D / 90D / Custom</code> windows, one-click analysis templates, transparent tool-call trace, and saved session history</sub>
    </td>
    <td width="33.3%" align="center" valign="top">
      <img src="docs/images/desktop/en/09-garmin-dual-sso.webp" width="100%" alt="Garmin China and Global Dual-Region SSO" /><br/>
      <strong>Garmin China & Global Dual-Region SSO</strong><br/>
      <sub>Native secure WebView login for both <code>garmin.cn</code> (China) and <code>garmin.com</code> (Global) plus ST Ticket, API Key, and Bearer import</sub>
    </td>
    <td width="33.3%" align="center" valign="top">
      <img src="docs/images/desktop/en/10-ai-settings-icloud.webp" width="100%" alt="AI Provider and iCloud Drive Storage Preferences" /><br/>
      <strong>BYOK AI Providers & iCloud Storage</strong><br/>
      <sub>Supports DeepSeek, OpenAI, Claude, Gemini, Ollama, and custom endpoints with automatic iCloud Drive or local-only archiving</sub>
    </td>
  </tr>
</table>

> 📱 **iOS & iPadOS App Showcase**: Looking for mobile screenshots (iPhone / iPad split-rail layout) and the 58-second real-device walkthrough video? See the [Simplified Chinese README](./README.zh-CN.md) or [download the 1080p demo video](https://github.com/Beace/CarbonTrack/releases/download/v1.0.0/CarbonTrack_Promo_58s_1080p.mp4).

---

## 🌐 Garmin China & Global Dual-Region SSO

CarbonTrack natively supports **both Garmin cloud regions** across Desktop PC and iOS/iPadOS with zero relay servers:

| Region | SSO Portal | API Endpoint | Auth Flows Supported |
| :--- | :--- | :--- | :--- |
| **Garmin Global** | `sso.garmin.com` | `connectapi.garmin.com` | Native WebView SSO → DI-OAuth2 (auto silent refresh), Service Ticket (`ST`), Personal API Key, Bearer Token |
| **Garmin China** | `sso.garmin.cn` | `connectapi.garmin.cn` | Native WebView SSO → DI-OAuth2 (auto silent refresh), Service Ticket (`ST`), Personal API Key, Bearer Token |

- Region switching is built directly into **Preferences → Garmin** (`⌘,` on macOS / `Ctrl+,` on Windows & Linux) on Desktop and the Account Sheet on iOS.
- All telemetry requests go **directly** from your device to official Garmin endpoints.

---

## 🤖 Lightweight AI Coach Agent (Local + iCloud Drive)

CarbonTrack includes a privacy-first **Biometric AI Coach Agent** powered by a Rust orchestration engine (`desktop/src-tauri/src/agent.rs`):

- **5 Deterministic Local Telemetry Tools**: The LLM autonomously queries only the compact local JSON summaries it needs instead of dumping raw files:
  1. `get_health_summary` — Readiness, HRV corridor, Sleep quality, Body Battery, Stress, Steps, ACWR load
  2. `get_workouts` — Filtered activities, pace/HR zones, calories, training effect, and distance splits
  3. `get_muscle_load` — Anterior/posterior muscle group volume & set balance across strength sessions
  4. `compare_periods` — Period-over-period delta analysis (selected window vs. preceding equal window)
  5. `get_metric_trend` — Daily series stats, min/max/avg, and trajectory slopes across 11 biometrics
- **Multi-Provider BYOK Support**: Works out of the box with **DeepSeek**, **OpenAI**, **Anthropic Claude**, **Google Gemini**, local **Ollama**, or any OpenAI-compatible API endpoint (with graceful fallback when a model lacks native function calling).
- **Local + iCloud Drive Archiving**:
  - Every analysis session, intermediate tool-call trace, and exported Markdown report is saved locally—and automatically synced to **`iCloud Drive/CarbonTrack/AI-Coach`** when iCloud Drive is detected on macOS (or switched to Local Storage Only in Preferences).
  - **Strict Secret Isolation**: Your AI API Key is stored **exclusively on local disk** (`0600` file permissions on Unix) and is **never** written into iCloud Drive or session archives.

---

## ✨ Core Capabilities

| Domain | Highlights & Engineering Implementation |
| :--- | :--- |
| **Dual-Region Garmin Sync** | Direct native WebView SSO for both **`garmin.com` (Global)** and **`garmin.cn` (China)**, automatic DI-OAuth2 token refresh, concurrent telemetry fetching, and offline demo mode for instant zero-login exploration. |
| **Desktop PC Cockpit (Tauri v2)** | Native Rust backend + React 19 / Framer Motion UI targeting **macOS (Apple Silicon), Windows (x64), and Linux (x64)**; 5 workspaces (My Day, Activities, Trends, Training, AI Coach), frosted-glass modals, and keyboard shortcuts (`⌘1`–`⌘5`, `⌘R`, `⌘,`). |
| **Lightweight AI Coach Agent** | Tool-calling biometric analysis across `7D / 14D / 30D / 90D / Custom` ranges for readiness checks, 7-day plan generation, period-over-period deltas, and recovery reviews—100% local + optional iCloud Drive sync. |
| **FR255 6-Factor Readiness** | Synthesizes a 0–100 Training Readiness score for watches without native readiness widgets using Sleep Score, Sleep History, Body Battery, Nightly HRV baseline offset, ACWR load ratio, and Daily Stress. |
| **60-Muscle Heatmap & Sport Posters** | Anterior/posterior Bezier muscle load visualization with live set/weight writeback; sport-aware share posters tailored to Strength, Running, Cycling, and Cardio with multi-layout high-DPI export. |
| **1Hz BLE Live Heart Rate (iOS)** | `CoreBluetooth` direct subscription to Garmin HR Broadcast (`0x180D` / `0x2A37`), parsing 8/16-bit BPM, `1/1024s` **RR-Interval** precision, and sensor contact state. |
| **Bilingual EN / ZH i18n** | Auto-detects system language with English fallback and instant runtime switching in Preferences (Desktop) or Avatar Menu (iOS). |
| **Zero-Entitlement iCloud History** | Security-scoped bookmark folder sync on iOS/iPadOS (works even with a free Apple ID) and automatic iCloud Drive archival on macOS Desktop. |

---

## 🚀 Quick Start

### Option 1: Download Pre-Built Desktop Installers (macOS / Windows / Linux)

Every push to `main` / PR builds cross-platform desktop artifacts via GitHub Actions, and tagged releases (`v*`) attach installers directly to [GitHub Releases](https://github.com/Beace/CarbonTrack/releases):

- **macOS (Apple Silicon)**: `.dmg` installer & `.app` bundle
- **Windows (x64)**: `.exe` NSIS installer
- **Linux (x64)**: `.deb` package

> **macOS ad-hoc signed build note**: Unsigned/ad-hoc community builds may require clearing quarantine once (`xattr -cr /Applications/CarbonTrack.app`) before first launch.

### Option 2: Build Desktop PC Locally (Tauri v2)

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

### Option 3: iOS / iPadOS (Xcode 16+ · Swift 6 · iOS 18.0+)

```bash
open CarbonTrack.xcodeproj
```

- **Simulator (Zero Config)**: Select any iPhone or iPad simulator and press `⌘R` to explore offline Demo Mode immediately (or sign into `garmin.com` / `garmin.cn` anytime). Press `⌘U` to run `CarbonTrackTests`.
- **Real iPhone One-Command Install & 7-Day Re-Signing**:
  ```bash
  cp .env.example .env.local
  # Set DEVELOPMENT_TEAM and your unique CARBONTRACK_BUNDLE_ID in .env.local
  ./scripts/install_iphone.sh
  ```

---

## ⚙️ CI & Automated Desktop Builds

GitHub Actions workflows are configured under [`.github/workflows/`](.github/workflows):

| Workflow | Trigger | Jobs & Artifacts |
| :--- | :--- | :--- |
| [`desktop-ci.yml`](.github/workflows/desktop-ci.yml) | Push to `main` / `feat/**`, PRs touching `desktop/**`, or manual dispatch | 1. **`verify`** (`ubuntu-latest`): `npx tsc --noEmit`, `npm run build` (Vite), `cargo test --locked` (Rust unit tests)<br/>2. **`build-desktop`** (3-OS matrix):<br/>• `macos-latest` → `CarbonTrack-Desktop-macOS-arm64` (`.dmg`, `.app`)<br/>• `windows-latest` → `CarbonTrack-Desktop-Windows-x64` (`.exe` NSIS)<br/>• `ubuntu-latest` → `CarbonTrack-Desktop-Linux-x64` (`.deb`) |
| [`desktop-release.yml`](.github/workflows/desktop-release.yml) | Git tags `v*` or manual dispatch | Reuses `desktop-ci.yml` and automatically attaches `.dmg`, `.exe`, and `.deb` installers with generated release notes to the matching GitHub Release. |

---

## 🏗 Architecture

| Path | Responsibility |
| :--- | :--- |
| [`desktop/src-tauri/src/`](desktop/src-tauri/src) | **Rust Tauri v2 Core**: `garmin.rs` (Dual-region `garmin.com` / `garmin.cn` OAuth1/DI-OAuth2 auth & telemetry sync), `agent.rs` (AI Coach agent loop, 5 deterministic local tools, iCloud Drive & local persistence), `models.rs`, `demo.rs`, `lib.rs` (IPC commands & native WebView windows) |
| [`desktop/src/`](desktop/src) | **React 19 + TypeScript UI**: `MyDayV2.tsx`, `StrengthSetsPanel.tsx`, `TrainingCalendarV2.tsx`, `AICoachV2.tsx`, `CarbonSidebar.tsx`, `TelemetryCharts.tsx`, `Modals.tsx` (Frosted Telemetry Cockpit, Preferences, Poster Workshop), `i18n.ts` |
| [`.github/workflows/`](.github/workflows) | Cross-platform Desktop CI (`desktop-ci.yml`) & Automated Tag Release (`desktop-release.yml`) |
| [`CarbonTrack/`](CarbonTrack) | **iOS / iPadOS Swift 6 App**: `Models/` (biometrics & readiness synthesizer), `Services/` (dual-region Garmin auth, BLE `0x180D` live HR, Keychain, iCloud sync), `Theme/`, `Views/` |
| [`CarbonTrackTests/`](CarbonTrackTests) | Swift Testing unit suite (RFC 5849 OAuth1 signing, BLE frame parsing, calendar deduplication, iCloud merge, adaptive layout) |
| [`scripts/`](scripts) | `install_mac.sh` (macOS desktop build & install) and `install_iphone.sh` (iPhone device build & 7-day re-sign) |

---

## 🔒 Privacy & Security

- **Zero Relay Server**: All Garmin cloud traffic goes directly from your machine/phone to official `*.garmin.com` or `*.garmin.cn` endpoints. No third-party analytics, ads, or intermediary backend exist.
- **Local-Only Secrets**:
  - **iOS / iPadOS**: Garmin OAuth tokens are encrypted in **iOS Keychain** (`kSecAttrAccessibleAfterFirstUnlock`) and wiped immediately upon sign-out.
  - **Desktop PC**: Garmin sessions and your AI Coach API Key stay strictly inside the local app data directory (`0600` permissions on macOS/Linux) and are never uploaded to iCloud Drive or any third-party service.
- **Opt-In Cloud Archiving**: Telemetry history and AI Coach reports default to local storage; iCloud Drive sync is user-controlled and easily toggled to local-only at any time.

---

## 📄 Disclaimer & License

CarbonTrack is an independent, open-source third-party client created for personal biometric telemetry visualization and technical study. **It is not affiliated with, endorsed by, or officially connected to Garmin Ltd. or Garmin China.** "Garmin" and "Forerunner" are trademarks of their respective owners. Physiological readiness scores and AI Coach insights are for informational purposes only and do not constitute medical advice.

Licensed under the [MIT License](LICENSE).
