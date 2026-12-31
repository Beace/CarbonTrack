use chrono::Utc;
use reqwest::Client;
use serde::{Deserialize, Serialize};
use std::sync::Arc;
use tauri::{AppHandle, Emitter};
use tauri_plugin_updater::{Update, UpdaterExt};
use tokio::sync::Mutex;

pub const REPO_URL: &str = "https://github.com/Beace/CarbonTrack";
pub const RELEASES_URL: &str = "https://github.com/Beace/CarbonTrack/releases";
pub const ISSUES_URL: &str = "https://github.com/Beace/CarbonTrack/issues";
const GITHUB_LATEST_API: &str = "https://api.github.com/repos/Beace/CarbonTrack/releases/latest";

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct AppMetaInfo {
    pub version: String,
    pub platform: String,
    pub arch: String,
    pub platform_label: String,
    pub repo_url: String,
    pub releases_url: String,
    pub issues_url: String,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct UpdateCheckResult {
    /// "up_to_date" | "available" | "error"
    pub status: String,
    pub current_version: String,
    pub latest_version: Option<String>,
    pub release_notes: Option<String>,
    pub release_date: Option<String>,
    pub release_url: String,
    pub download_url: Option<String>,
    pub can_auto_install: bool,
    /// "updater" | "github_release" | "error"
    pub source: String,
    pub checked_at_iso: String,
    pub error: Option<String>,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct UpdateProgressEvent {
    /// "downloading" | "installing" | "restarting" | "error"
    pub phase: String,
    pub downloaded_bytes: u64,
    pub total_bytes: Option<u64>,
    pub percent: Option<f64>,
    pub message: Option<String>,
}

#[derive(Debug, Deserialize)]
struct GithubReleaseResponse {
    tag_name: String,
    html_url: Option<String>,
    body: Option<String>,
    published_at: Option<String>,
    #[serde(default)]
    assets: Vec<GithubReleaseAsset>,
}

#[derive(Debug, Deserialize)]
struct GithubReleaseAsset {
    name: String,
    browser_download_url: String,
}

pub fn build_app_meta() -> AppMetaInfo {
    let platform = std::env::consts::OS.to_string();
    let arch = std::env::consts::ARCH.to_string();
    let platform_label = match (platform.as_str(), arch.as_str()) {
        ("macos", "aarch64") => "macOS · Apple Silicon".to_string(),
        ("macos", "x86_64") => "macOS · Intel".to_string(),
        ("windows", "x86_64") => "Windows · x64".to_string(),
        ("windows", "aarch64") => "Windows · ARM64".to_string(),
        ("linux", "x86_64") => "Linux · x64".to_string(),
        ("linux", "aarch64") => "Linux · ARM64".to_string(),
        _ => format!("{platform} · {arch}"),
    };
    AppMetaInfo {
        version: env!("CARGO_PKG_VERSION").to_string(),
        platform,
        arch,
        platform_label,
        repo_url: REPO_URL.to_string(),
        releases_url: RELEASES_URL.to_string(),
        issues_url: ISSUES_URL.to_string(),
    }
}

pub fn normalize_version_tag(raw: &str) -> String {
    raw.trim()
        .trim_start_matches('v')
        .trim_start_matches('V')
        .to_string()
}

pub fn parse_semver_tuple(raw: &str) -> Option<(u64, u64, u64)> {
    let clean = normalize_version_tag(raw);
    let core = clean.split(['-', '+']).next()?.trim();
    let mut parts = core.split('.');
    let major = parts.next()?.parse::<u64>().ok()?;
    let minor = parts.next().unwrap_or("0").parse::<u64>().ok()?;
    let patch = parts.next().unwrap_or("0").parse::<u64>().ok()?;
    Some((major, minor, patch))
}

pub fn is_newer_version(candidate: &str, current: &str) -> bool {
    match (parse_semver_tuple(candidate), parse_semver_tuple(current)) {
        (Some(cand), Some(cur)) => cand > cur,
        _ => normalize_version_tag(candidate) != normalize_version_tag(current),
    }
}

fn pick_platform_asset_url(assets: &[(String, String)], os: &str, arch: &str) -> Option<String> {
    let lower_assets: Vec<(String, &str)> = assets
        .iter()
        .map(|(name, url)| (name.to_lowercase(), url.as_str()))
        .collect();

    let find_first = |pred: &dyn Fn(&str) -> bool| -> Option<String> {
        lower_assets
            .iter()
            .find(|(name, _)| pred(name))
            .map(|(_, url)| (*url).to_string())
    };

    match os {
        "macos" => {
            if arch == "aarch64" {
                find_first(&|n| n.ends_with(".dmg") && (n.contains("aarch64") || n.contains("arm64")))
                    .or_else(|| find_first(&|n| n.ends_with(".dmg")))
            } else {
                find_first(&|n| n.ends_with(".dmg") && (n.contains("x64") || n.contains("x86_64")))
                    .or_else(|| find_first(&|n| n.ends_with(".dmg")))
            }
        }
        "windows" => find_first(&|n| n.ends_with("-setup.exe") || n.ends_with(".exe"))
            .or_else(|| find_first(&|n| n.ends_with(".msi"))),
        "linux" => find_first(&|n| n.ends_with(".deb"))
            .or_else(|| find_first(&|n| n.ends_with(".appimage"))),
        _ => None,
    }
}

pub fn is_allowed_external_url(url: &str) -> bool {
    let trimmed = url.trim();
    trimmed == REPO_URL
        || trimmed.starts_with("https://github.com/Beace/CarbonTrack/")
        || trimmed.starts_with("https://objects.githubusercontent.com/")
        || trimmed.starts_with("https://release-assets.githubusercontent.com/")
}

pub fn open_external_url_native(url: &str) -> Result<(), String> {
    if !is_allowed_external_url(url) {
        return Err("Blocked external URL outside allowlist".to_string());
    }
    let trimmed = url.trim();
    #[cfg(target_os = "macos")]
    {
        std::process::Command::new("open")
            .arg(trimmed)
            .spawn()
            .map_err(|e| format!("Failed to open URL: {e}"))?;
        return Ok(());
    }
    #[cfg(target_os = "windows")]
    {
        std::process::Command::new("cmd")
            .args(["/C", "start", "", trimmed])
            .spawn()
            .map_err(|e| format!("Failed to open URL: {e}"))?;
        return Ok(());
    }
    #[cfg(all(unix, not(target_os = "macos")))]
    {
        std::process::Command::new("xdg-open")
            .arg(trimmed)
            .spawn()
            .map_err(|e| format!("Failed to open URL: {e}"))?;
        return Ok(());
    }
}

async fn check_github_release_fallback(
    client: &Client,
    current_version: &str,
    checked_at_iso: &str,
) -> Result<UpdateCheckResult, String> {
    let resp = client
        .get(GITHUB_LATEST_API)
        .header("Accept", "application/vnd.github+json")
        .header("User-Agent", format!("CarbonTrack/{current_version}"))
        .timeout(std::time::Duration::from_secs(12))
        .send()
        .await
        .map_err(|e| format!("GitHub Releases request failed: {e}"))?;

    if !resp.status().is_success() {
        return Err(format!("GitHub Releases API returned HTTP {}", resp.status()));
    }

    let release: GithubReleaseResponse = resp
        .json()
        .await
        .map_err(|e| format!("Failed to parse GitHub release metadata: {e}"))?;

    let latest_version = normalize_version_tag(&release.tag_name);
    let release_url = release
        .html_url
        .filter(|u| !u.trim().is_empty())
        .unwrap_or_else(|| format!("{RELEASES_URL}/tag/v{latest_version}"));
    let asset_pairs: Vec<(String, String)> = release
        .assets
        .into_iter()
        .map(|a| (a.name, a.browser_download_url))
        .collect();
    let download_url = pick_platform_asset_url(
        &asset_pairs,
        std::env::consts::OS,
        std::env::consts::ARCH,
    );

    if is_newer_version(&latest_version, current_version) {
        Ok(UpdateCheckResult {
            status: "available".to_string(),
            current_version: current_version.to_string(),
            latest_version: Some(latest_version),
            release_notes: release.body.filter(|b| !b.trim().is_empty()),
            release_date: release.published_at,
            release_url,
            download_url,
            can_auto_install: false,
            source: "github_release".to_string(),
            checked_at_iso: checked_at_iso.to_string(),
            error: None,
        })
    } else {
        Ok(UpdateCheckResult {
            status: "up_to_date".to_string(),
            current_version: current_version.to_string(),
            latest_version: Some(latest_version),
            release_notes: None,
            release_date: release.published_at,
            release_url,
            download_url: None,
            can_auto_install: false,
            source: "github_release".to_string(),
            checked_at_iso: checked_at_iso.to_string(),
            error: None,
        })
    }
}

pub async fn check_for_updates(
    app: &AppHandle,
    client: &Client,
    pending_slot: &Arc<Mutex<Option<Update>>>,
) -> UpdateCheckResult {
    let current_version = env!("CARGO_PKG_VERSION").to_string();
    let checked_at_iso = Utc::now().to_rfc3339();

    // 1. Primary path: official Tauri v2 signed updater manifest (`latest.json`)
    match app.updater() {
        Ok(updater) => match updater.check().await {
            Ok(Some(update)) => {
                let latest = normalize_version_tag(&update.version);
                let notes = update.body.clone().filter(|b| !b.trim().is_empty());
                let release_date = update.date.map(|d| d.to_string());
                let release_url = format!("{RELEASES_URL}/tag/v{latest}");
                {
                    let mut guard = pending_slot.lock().await;
                    *guard = Some(update);
                }
                return UpdateCheckResult {
                    status: "available".to_string(),
                    current_version,
                    latest_version: Some(latest),
                    release_notes: notes,
                    release_date,
                    release_url,
                    download_url: None,
                    can_auto_install: true,
                    source: "updater".to_string(),
                    checked_at_iso,
                    error: None,
                };
            }
            Ok(None) => {
                let mut guard = pending_slot.lock().await;
                *guard = None;
                return UpdateCheckResult {
                    status: "up_to_date".to_string(),
                    current_version: current_version.clone(),
                    latest_version: Some(current_version),
                    release_notes: None,
                    release_date: None,
                    release_url: RELEASES_URL.to_string(),
                    download_url: None,
                    can_auto_install: false,
                    source: "updater".to_string(),
                    checked_at_iso,
                    error: None,
                };
            }
            Err(updater_err) => {
                let mut guard = pending_slot.lock().await;
                *guard = None;
                // 2. Graceful fallback: GitHub Releases Latest API (handles missing `latest.json`
                // on older releases or custom platform assets without failing the check)
                match check_github_release_fallback(client, &current_version, &checked_at_iso).await {
                    Ok(res) => return res,
                    Err(fallback_err) => {
                        return UpdateCheckResult {
                            status: "error".to_string(),
                            current_version,
                            latest_version: None,
                            release_notes: None,
                            release_date: None,
                            release_url: RELEASES_URL.to_string(),
                            download_url: None,
                            can_auto_install: false,
                            source: "error".to_string(),
                            checked_at_iso,
                            error: Some(format!("{updater_err} ({fallback_err})")),
                        };
                    }
                }
            }
        },
        Err(init_err) => {
            match check_github_release_fallback(client, &current_version, &checked_at_iso).await {
                Ok(res) => res,
                Err(fallback_err) => UpdateCheckResult {
                    status: "error".to_string(),
                    current_version,
                    latest_version: None,
                    release_notes: None,
                    release_date: None,
                    release_url: RELEASES_URL.to_string(),
                    download_url: None,
                    can_auto_install: false,
                    source: "error".to_string(),
                    checked_at_iso,
                    error: Some(format!("{init_err} ({fallback_err})")),
                },
            }
        }
    }
}

pub async fn download_and_install_update(
    app: &AppHandle,
    pending_slot: &Arc<Mutex<Option<Update>>>,
) -> Result<(), String> {
    let maybe_update = {
        let mut guard = pending_slot.lock().await;
        guard.take()
    };

    let update = match maybe_update {
        Some(u) => u,
        None => {
            let updater = app
                .updater()
                .map_err(|e| format!("Updater unavailable: {e}"))?;
            updater
                .check()
                .await
                .map_err(|e| format!("Failed to re-check update: {e}"))?
                .ok_or_else(|| "Already up to date".to_string())?
        }
    };

    let _ = app.emit(
        "app-update-progress",
        UpdateProgressEvent {
            phase: "downloading".to_string(),
            downloaded_bytes: 0,
            total_bytes: None,
            percent: Some(0.0),
            message: None,
        },
    );

    let app_for_chunk = app.clone();
    let app_for_finish = app.clone();
    let downloaded_acc = Arc::new(std::sync::atomic::AtomicU64::new(0));
    let last_emitted_acc = Arc::new(std::sync::atomic::AtomicU64::new(0));
    let downloaded_for_chunk = downloaded_acc.clone();
    let last_emitted_for_chunk = last_emitted_acc.clone();

    let res = update
        .download_and_install(
            move |chunk_len, content_len| {
                let prev = downloaded_for_chunk
                    .fetch_add(chunk_len as u64, std::sync::atomic::Ordering::SeqCst);
                let total_dl = prev + chunk_len as u64;
                let last = last_emitted_for_chunk.load(std::sync::atomic::Ordering::SeqCst);
                let is_done = content_len.map(|t| total_dl >= t).unwrap_or(false);
                if is_done || total_dl.saturating_sub(last) >= 65_536 || last == 0 {
                    last_emitted_for_chunk.store(total_dl, std::sync::atomic::Ordering::SeqCst);
                    let pct = content_len.and_then(|t| {
                        if t > 0 {
                            Some(((total_dl as f64 / t as f64) * 100.0).min(100.0))
                        } else {
                            None
                        }
                    });
                    let _ = app_for_chunk.emit(
                        "app-update-progress",
                        UpdateProgressEvent {
                            phase: "downloading".to_string(),
                            downloaded_bytes: total_dl,
                            total_bytes: content_len,
                            percent: pct,
                            message: None,
                        },
                    );
                }
            },
            move || {
                let final_bytes = downloaded_acc.load(std::sync::atomic::Ordering::SeqCst);
                let _ = app_for_finish.emit(
                    "app-update-progress",
                    UpdateProgressEvent {
                        phase: "installing".to_string(),
                        downloaded_bytes: final_bytes,
                        total_bytes: Some(final_bytes),
                        percent: Some(100.0),
                        message: None,
                    },
                );
            },
        )
        .await;

    if let Err(err) = res {
        let msg = format!("Update installation failed: {err}");
        let _ = app.emit(
            "app-update-progress",
            UpdateProgressEvent {
                phase: "error".to_string(),
                downloaded_bytes: 0,
                total_bytes: None,
                percent: None,
                message: Some(msg.clone()),
            },
        );
        return Err(msg);
    }

    let _ = app.emit(
        "app-update-progress",
        UpdateProgressEvent {
            phase: "restarting".to_string(),
            downloaded_bytes: 0,
            total_bytes: None,
            percent: Some(100.0),
            message: None,
        },
    );

    tokio::time::sleep(std::time::Duration::from_millis(300)).await;
    app.restart();
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_semver_comparison() {
        assert!(is_newer_version("1.1.3", "1.1.2"));
        assert!(is_newer_version("v1.2.0", "1.1.9"));
        assert!(is_newer_version("2.0.0", "1.99.99"));
        assert!(!is_newer_version("1.1.2", "1.1.2"));
        assert!(!is_newer_version("v1.1.1", "1.1.2"));
        assert!(!is_newer_version("1.0.9", "1.1.0"));
    }

    #[test]
    fn test_platform_asset_selection() {
        let assets = vec![
            (
                "CarbonTrack_1.2.0_aarch64.dmg".to_string(),
                "https://github.com/Beace/CarbonTrack/releases/download/v1.2.0/CarbonTrack_1.2.0_aarch64.dmg".to_string(),
            ),
            (
                "CarbonTrack_1.2.0_x64-setup.exe".to_string(),
                "https://github.com/Beace/CarbonTrack/releases/download/v1.2.0/CarbonTrack_1.2.0_x64-setup.exe".to_string(),
            ),
            (
                "CarbonTrack_1.2.0_amd64.deb".to_string(),
                "https://github.com/Beace/CarbonTrack/releases/download/v1.2.0/CarbonTrack_1.2.0_amd64.deb".to_string(),
            ),
        ];

        assert!(pick_platform_asset_url(&assets, "macos", "aarch64")
            .unwrap()
            .ends_with(".dmg"));
        assert!(pick_platform_asset_url(&assets, "windows", "x86_64")
            .unwrap()
            .ends_with("-setup.exe"));
        assert!(pick_platform_asset_url(&assets, "linux", "x86_64")
            .unwrap()
            .ends_with(".deb"));
    }

    #[test]
    fn test_external_url_allowlist() {
        assert!(is_allowed_external_url("https://github.com/Beace/CarbonTrack"));
        assert!(is_allowed_external_url(
            "https://github.com/Beace/CarbonTrack/releases/tag/v1.1.2"
        ));
        assert!(is_allowed_external_url(
            "https://github.com/Beace/CarbonTrack/issues"
        ));
        assert!(!is_allowed_external_url("https://evil.example.com/phish"));
        assert!(!is_allowed_external_url("file:///etc/passwd"));
    }
}
