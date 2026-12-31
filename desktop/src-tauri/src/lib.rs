pub mod agent;
pub mod ble_hr;
pub mod demo;
pub mod garmin;
pub mod models;
pub mod updater;
pub mod widgets;

use crate::demo::{compute_muscle_activations, make_demo_snapshot, synthesize_demo_trend};
use crate::garmin::{
    build_http_client, exchange_personal_api_key, exchange_service_ticket, extract_service_ticket,
    fetch_full_telemetry, fetch_full_telemetry_with_cache, fetch_metric_history_live,
    mobile_sso_login_url,
};
use crate::models::*;
use reqwest::Client;
use std::fs;
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, AtomicI64, Ordering};
use std::sync::{Arc, Mutex as StdMutex, OnceLock};
use tauri::menu::Menu;
#[cfg(target_os = "macos")]
use tauri::menu::{MenuItem, MenuItemKind, PredefinedMenuItem};
use tauri::{AppHandle, Emitter, Manager, State, WebviewUrl, WebviewWindowBuilder};
use tokio::sync::Mutex;

pub struct AppState {
    pub client: Client,
    pub data_dir: PathBuf,
    pub session: Mutex<Option<GarminSession>>,
    pub snapshot: Mutex<TelemetrySnapshot>,
    pub history_cache: Mutex<PersistedHistoryCache>,
    pub agent_cancel: Arc<AtomicBool>,
    pub is_quitting: Arc<AtomicBool>,
    pub widget_lang: StdMutex<String>,
    pub app_handle: OnceLock<AppHandle>,
    pub ble_hr: Arc<ble_hr::BleHrManager>,
    pub sync_in_flight: Arc<AtomicBool>,
    pub last_sync_epoch_ms: Arc<AtomicI64>,
    pub window_visible: Arc<AtomicBool>,
    pub keep_in_menu_bar: Arc<AtomicBool>,
    pub pending_update: Arc<Mutex<Option<tauri_plugin_updater::Update>>>,
}

impl AppState {
    fn session_path(&self) -> PathBuf {
        self.data_dir.join("garmin_session.json")
    }

    fn snapshot_path(&self) -> PathBuf {
        self.data_dir.join("telemetry_snapshot.json")
    }

    fn history_path(&self) -> PathBuf {
        self.data_dir.join("telemetry_history_cache.json")
    }

    fn lang_path(&self) -> PathBuf {
        self.data_dir.join("widget_lang.txt")
    }

    fn ble_pref_path(&self) -> PathBuf {
        self.data_dir.join("ble_hr_enabled.txt")
    }

    fn keep_menu_bar_path(&self) -> PathBuf {
        self.data_dir.join("keep_in_menu_bar.txt")
    }

    pub fn set_keep_in_menu_bar_pref(&self, enabled: bool) {
        self.keep_in_menu_bar.store(enabled, Ordering::SeqCst);
        let _ = fs::create_dir_all(&self.data_dir);
        let _ = fs::write(self.keep_menu_bar_path(), if enabled { "1" } else { "0" });
    }

    pub fn set_ble_enabled_pref(&self, enabled: bool) {
        let _ = fs::create_dir_all(&self.data_dir);
        let _ = fs::write(self.ble_pref_path(), if enabled { "1" } else { "0" });
    }

    pub fn is_ble_enabled_pref(&self) -> bool {
        fs::read_to_string(self.ble_pref_path())
            .ok()
            .map(|s| s.trim() == "1")
            .unwrap_or(false)
    }

    pub fn current_lang(&self) -> String {
        self.widget_lang
            .lock()
            .map(|g| g.clone())
            .unwrap_or_else(|_| "zh".to_string())
    }

    pub fn set_lang(&self, lang: &str) {
        let norm = if lang.eq_ignore_ascii_case("en") {
            "en".to_string()
        } else {
            "zh".to_string()
        };
        if let Ok(mut g) = self.widget_lang.lock() {
            *g = norm.clone();
        }
        let _ = fs::create_dir_all(&self.data_dir);
        let _ = fs::write(self.lang_path(), norm);
    }

    fn persist_session(&self, sess: Option<&GarminSession>) {
        let _ = fs::create_dir_all(&self.data_dir);
        match sess {
            Some(s) => {
                if let Ok(bytes) = serde_json::to_vec_pretty(s) {
                    let _ = fs::write(self.session_path(), bytes);
                }
            }
            None => {
                let _ = fs::remove_file(self.session_path());
            }
        }
    }

    fn persist_snapshot(&self, snap: &TelemetrySnapshot) {
        let _ = fs::create_dir_all(&self.data_dir);
        if let Ok(bytes) = serde_json::to_vec_pretty(snap) {
            let _ = fs::write(self.snapshot_path(), bytes);
        }
        let lang = self.current_lang();
        widgets::write_widget_snapshot(&self.data_dir, snap, &lang);
        if let Some(handle) = self.app_handle.get() {
            let ble_st = self.ble_hr.snapshot();
            widgets::update_menu_bar_tray(
                handle,
                snap,
                &lang,
                ble_st.is_listening,
                ble_st.live_bpm,
            );
        }
    }

    fn persist_history(&self, cache: &PersistedHistoryCache) {
        let _ = fs::create_dir_all(&self.data_dir);
        if let Ok(bytes) = serde_json::to_vec(cache) {
            let _ = fs::write(self.history_path(), bytes);
        }
    }
}

struct SyncFlightGuard {
    flag: Arc<AtomicBool>,
    app: AppHandle,
}

impl Drop for SyncFlightGuard {
    fn drop(&mut self) {
        self.flag.store(false, Ordering::SeqCst);
        let _ = self.app.emit("sync-state", false);
    }
}

/// Single-flight, throttled Garmin sync coordinator shared by cold-start首屏 refresh,
/// foreground 90s auto-refresh, 5m Menu Bar background refresh, window focus/reopen wakeups,
/// and manual `⌘R` triggers.
async fn run_coordinated_sync(
    app: &AppHandle,
    state: &Arc<AppState>,
    force: bool,
    min_interval_secs: u64,
) -> Result<TelemetrySnapshot, String> {
    let now_ms = chrono::Utc::now().timestamp_millis();
    if !force && min_interval_secs > 0 {
        let last_ms = state.last_sync_epoch_ms.load(Ordering::SeqCst);
        if last_ms > 0 && (now_ms - last_ms) < (min_interval_secs as i64 * 1000) {
            return Ok(state.snapshot.lock().await.clone());
        }
    }

    if state
        .sync_in_flight
        .compare_exchange(false, true, Ordering::SeqCst, Ordering::SeqCst)
        .is_err()
    {
        return Ok(state.snapshot.lock().await.clone());
    }

    let _guard = SyncFlightGuard {
        flag: state.sync_in_flight.clone(),
        app: app.clone(),
    };
    let _ = app.emit("sync-state", true);

    let maybe_sess = state.session.lock().await.clone();
    let Some(sess) = maybe_sess else {
        if force {
            let mut snap = make_demo_snapshot();
            snap.last_updated_iso = chrono::Local::now().to_rfc3339();
            *state.snapshot.lock().await = snap.clone();
            state.last_sync_epoch_ms.store(chrono::Utc::now().timestamp_millis(), Ordering::SeqCst);
            state.persist_snapshot(&snap);
            let _ = app.emit("telemetry-updated", &snap);
            return Ok(snap);
        }
        return Ok(state.snapshot.lock().await.clone());
    };

    let prev_snap = state.snapshot.lock().await.clone();
    let (fresh_snap, updated_sess) =
        fetch_full_telemetry_with_cache(&state.client, &sess, Some(&prev_snap)).await?;

    *state.session.lock().await = Some(updated_sess.clone());
    *state.snapshot.lock().await = fresh_snap.clone();
    state
        .last_sync_epoch_ms
        .store(chrono::Utc::now().timestamp_millis(), Ordering::SeqCst);
    state.persist_session(Some(&updated_sess));
    state.persist_snapshot(&fresh_snap);
    let _ = app.emit("telemetry-updated", &fresh_snap);
    Ok(fresh_snap)
}

#[tauri::command]
async fn get_initial_snapshot(state: State<'_, Arc<AppState>>) -> Result<TelemetrySnapshot, String> {
    // Stale-while-revalidate: return cached snapshot in <5ms so首屏 renders immediately,
    // while our cold-start coordinated sync refreshes live cloud telemetry in parallel (~1s).
    Ok(state.snapshot.lock().await.clone())
}

#[tauri::command]
async fn sync_telemetry(
    app: AppHandle,
    state: State<'_, Arc<AppState>>,
) -> Result<TelemetrySnapshot, String> {
    run_coordinated_sync(&app, state.inner(), true, 0).await
}

#[tauri::command]
async fn sync_telemetry_if_stale(
    app: AppHandle,
    state: State<'_, Arc<AppState>>,
    min_age_secs: u64,
) -> Result<TelemetrySnapshot, String> {
    run_coordinated_sync(&app, state.inner(), false, min_age_secs).await
}

#[tauri::command]
async fn connect_with_ticket(
    app: AppHandle,
    state: State<'_, Arc<AppState>>,
    ticket: String,
    region: GarminRegion,
) -> Result<TelemetrySnapshot, String> {
    let sess = exchange_service_ticket(&state.client, &ticket, region).await?;
    let _ = app.emit("garmin-sso-status", "syncing");
    let (snap, updated_sess) = fetch_full_telemetry(&state.client, &sess).await?;
    *state.session.lock().await = Some(updated_sess.clone());
    *state.snapshot.lock().await = snap.clone();
    state.persist_session(Some(&updated_sess));
    state.persist_snapshot(&snap);
    Ok(snap)
}

#[tauri::command]
async fn connect_with_api_key(
    app: AppHandle,
    state: State<'_, Arc<AppState>>,
    api_key: String,
    region: GarminRegion,
) -> Result<TelemetrySnapshot, String> {
    let sess = exchange_personal_api_key(&state.client, &api_key, region).await?;
    let _ = app.emit("garmin-sso-status", "syncing");
    let (snap, updated_sess) = fetch_full_telemetry(&state.client, &sess).await?;
    *state.session.lock().await = Some(updated_sess.clone());
    *state.snapshot.lock().await = snap.clone();
    state.persist_session(Some(&updated_sess));
    state.persist_snapshot(&snap);
    Ok(snap)
}

#[tauri::command]
async fn connect_with_bearer(
    app: AppHandle,
    state: State<'_, Arc<AppState>>,
    bearer_token: String,
    region: GarminRegion,
) -> Result<TelemetrySnapshot, String> {
    let clean = bearer_token.trim().trim_start_matches("Bearer ").trim().to_string();
    if clean.is_empty() {
        return Err("Bearer Token 不能为空".into());
    }
    let _ = app.emit("garmin-sso-status", "syncing");
    let sess = GarminSession {
        region,
        auth_method: GarminAuthMethod::ManualBearer,
        access_token: clean,
        refresh_token: None,
        expires_at_epoch: chrono::Utc::now().timestamp() + 86400,
        client_id: None,
        personal_api_key: None,
        oauth1_token: None,
        oauth1_token_secret: None,
        consumer_key: None,
        consumer_secret: None,
        display_name: None,
        full_name: None,
        avatar_url: None,
        user_profile_pk: None,
        user_level: None,
        user_point: None,
        level_point_threshold: None,
    };
    let (snap, updated_sess) = fetch_full_telemetry(&state.client, &sess).await?;
    *state.session.lock().await = Some(updated_sess.clone());
    *state.snapshot.lock().await = snap.clone();
    state.persist_session(Some(&updated_sess));
    state.persist_snapshot(&snap);
    Ok(snap)
}

#[tauri::command]
async fn disconnect_garmin(state: State<'_, Arc<AppState>>) -> Result<TelemetrySnapshot, String> {
    *state.session.lock().await = None;
    state.persist_session(None);
    let demo = make_demo_snapshot();
    *state.snapshot.lock().await = demo.clone();
    state.persist_snapshot(&demo);
    Ok(demo)
}

#[tauri::command]
async fn open_garmin_sso_window(
    app: AppHandle,
    state: State<'_, Arc<AppState>>,
    region: GarminRegion,
    is_dark: bool,
    lang_en: bool,
) -> Result<(), String> {
    spawn_garmin_sso_window(&app, state.inner().clone(), region, is_dark, lang_en)
}

fn spawn_garmin_sso_window(
    app: &AppHandle,
    state_arc: Arc<AppState>,
    region: GarminRegion,
    is_dark: bool,
    lang_en: bool,
) -> Result<(), String> {
    if let Some(existing) = app.get_webview_window("garmin-sso") {
        let _ = existing.close();
    }

    let url_str = mobile_sso_login_url(region, is_dark, lang_en);
    let parsed_url: url::Url = url_str.parse().map_err(|e: url::ParseError| e.to_string())?;

    let injected_css = if is_dark {
        r#"
          :root, html, body {
            background: #131316 !important;
            background-color: #131316 !important;
            color: #F2F2F7 !important;
            color-scheme: dark !important;
          }
          label, legend, h1, h2, h3, h4, p, [class*="label"], [class*="Label"], [class*="title"], [class*="Title"] {
            color: #ECECF1 !important;
          }
          a, a:visited {
            color: #6BB6FF !important;
          }
          input:not([type="checkbox"]):not([type="radio"]):not([type="submit"]):not([type="button"]):not([type="hidden"]) {
            background-color: #20222B !important;
            color: #FFFFFF !important;
            -webkit-text-fill-color: #FFFFFF !important;
            caret-color: #FF5541 !important;
            border: 1.5px solid #55596B !important;
            border-radius: 10px !important;
            box-shadow: inset 0 1px 2px rgba(0, 0, 0, 0.35) !important;
          }
          input:not([type="checkbox"]):not([type="radio"]):not([type="submit"]):not([type="button"]):not([type="hidden"]):focus {
            background-color: #252834 !important;
            border-color: #FF5541 !important;
            box-shadow: 0 0 0 3px rgba(255, 85, 65, 0.26) !important;
            outline: none !important;
          }
          input::placeholder {
            color: #9398AA !important;
            -webkit-text-fill-color: #9398AA !important;
            opacity: 1 !important;
          }
          input:-webkit-autofill,
          input:-webkit-autofill:hover,
          input:-webkit-autofill:focus,
          input:-webkit-autofill:active {
            -webkit-box-shadow: 0 0 0 1000px #20222B inset !important;
            -webkit-text-fill-color: #FFFFFF !important;
            caret-color: #FF5541 !important;
          }
        "#
    } else {
        r#"
          :root, html, body {
            background: #FFFFFF !important;
            background-color: #FFFFFF !important;
            color: #13151A !important;
            color-scheme: light !important;
          }
          label, legend, h1, h2, h3, h4, p, [class*="label"], [class*="Label"] {
            color: #1D2029 !important;
          }
          a, a:visited {
            color: #0B5CAD !important;
          }
          input:not([type="checkbox"]):not([type="radio"]):not([type="submit"]):not([type="button"]):not([type="hidden"]) {
            background-color: #F4F6FA !important;
            color: #13151A !important;
            -webkit-text-fill-color: #13151A !important;
            caret-color: #D91E18 !important;
            border: 1.5px solid #B6BFCE !important;
            border-radius: 10px !important;
          }
          input:not([type="checkbox"]):not([type="radio"]):not([type="submit"]):not([type="button"]):not([type="hidden"]):focus {
            background-color: #FFFFFF !important;
            border-color: #D91E18 !important;
            box-shadow: 0 0 0 3px rgba(217, 30, 24, 0.16) !important;
            outline: none !important;
          }
          input::placeholder {
            color: #7A8292 !important;
            -webkit-text-fill-color: #7A8292 !important;
            opacity: 1 !important;
          }
          input:-webkit-autofill,
          input:-webkit-autofill:hover,
          input:-webkit-autofill:focus {
            -webkit-box-shadow: 0 0 0 1000px #F4F6FA inset !important;
            -webkit-text-fill-color: #13151A !important;
          }
        "#
    };

    let css_json = serde_json::to_string(injected_css).unwrap_or_else(|_| "\"\"".into());
    let detector_js = format!(
        r##"
      (function() {{
        var THEME_CSS = {css_json};
        function ensureThemeStyle() {{
          try {{
            var root = document.head || document.documentElement;
            if (!root) return;
            var el = document.getElementById("carbontrack-garmin-sso-theme");
            if (!el) {{
              el = document.createElement("style");
              el.id = "carbontrack-garmin-sso-theme";
              el.textContent = THEME_CSS;
              root.appendChild(el);
            }} else if (el.parentNode !== root) {{
              root.appendChild(el);
            }}
          }} catch (_) {{}}
        }}
        ensureThemeStyle();
        setInterval(ensureThemeStyle, 250);
        document.addEventListener("DOMContentLoaded", ensureThemeStyle);

        var capturedTicket = null;

        function showBridgeBanner(msg, isError) {{
          try {{
            var body = document.body || document.documentElement;
            if (!body) return;
            var box = document.getElementById("carbontrack-sso-bridge-banner");
            if (!box) {{
              box = document.createElement("div");
              box.id = "carbontrack-sso-bridge-banner";
              box.style.cssText = "position:fixed;top:12px;left:16px;right:16px;z-index:2147483647;padding:12px 14px;border-radius:10px;font-size:13px;font-weight:600;font-family:-apple-system,BlinkMacSystemFont,sans-serif;box-shadow:0 10px 28px rgba(0,0,0,0.45);";
              body.appendChild(box);
            }}
            box.style.background = isError ? "#3B1418" : "#112C24";
            box.style.border = isError ? "1px solid #FF5541" : "1px solid #4EDEA3";
            box.style.color = isError ? "#FFDAD6" : "#4EDEA3";
            box.textContent = msg;
          }} catch (_) {{}}
        }}

        function flushTicketToRust() {{
          if (!capturedTicket) return;
          try {{
            window.location.replace("https://carbontrack.local/garmin-ticket?ticket=" + encodeURIComponent(capturedTicket));
          }} catch (_) {{}}
        }}

        function deliverTicket(raw) {{
          if (!raw || typeof raw !== "string") return;
          var m = raw.match(/^(ST-[A-Za-z0-9\-_]{{8,}})$/)
            || raw.match(/ticket=(ST-[A-Za-z0-9\-_]+)/)
            || raw.match(/"serviceTicket"\s*:\s*"(ST-[A-Za-z0-9\-_]+)"/)
            || raw.match(/"serviceTicketId"\s*:\s*"(ST-[A-Za-z0-9\-_]+)"/)
            || raw.match(/\b(ST-[A-Za-z0-9\-_]{{12,}})\b/);
          if (m && m[1]) {{
            var isFirst = !capturedTicket;
            capturedTicket = m[1];
            try {{ sessionStorage.setItem("__carbontrack_st", capturedTicket); }} catch (_) {{}}
            if (isFirst) {{
              showBridgeBanner("✓ 登录验证成功，正在同步佳明遥测数据…", false);
              // Schedule across multiple macrotasks so Garmin's synchronous
              // `window.location.href = "/portal/sso/embed"` (blocked by Rust `on_navigation`)
              // can never cancel our ticket handoff.
              setTimeout(flushTicketToRust, 0);
              setTimeout(flushTicketToRust, 35);
              setTimeout(flushTicketToRust, 120);
              setInterval(flushTicketToRust, 220);
            }}
          }}
        }}

        // Recover any ticket stashed in sessionStorage
        try {{
          var saved = sessionStorage.getItem("__carbontrack_st");
          if (saved && saved.indexOf("ST-") === 0) {{
            sessionStorage.removeItem("__carbontrack_st");
            deliverTicket(saved);
          }}
        }} catch (_) {{}}

        // 1. Official Garmin Thick-Client Mobile Bridge (`window.GMNEventHandler`)
        var gmnBridge = {{
          handleEvent: function(rawPayload) {{
            try {{
              var evt = typeof rawPayload === "string" ? JSON.parse(rawPayload) : rawPayload;
              if (!evt) return;
              if (evt.eventType === "USER_AUTHENTICATED" && evt.data && evt.data.serviceTicket) {{
                deliverTicket(String(evt.data.serviceTicket));
                return;
              }}
              if (evt.data && (evt.data.serviceTicket || evt.data.serviceTicketId)) {{
                deliverTicket(String(evt.data.serviceTicket || evt.data.serviceTicketId));
                return;
              }}
              if (evt.eventType === "COMMUNICATION" && evt.data && evt.data.communication && evt.data.communication.message) {{
                var comm = evt.data.communication;
                showBridgeBanner(String(comm.message), String(comm.type || "").toLowerCase() === "error");
              }}
            }} catch (_) {{
              if (typeof rawPayload === "string") deliverTicket(rawPayload);
            }}
          }},
          postMessage: function(rawPayload) {{
            gmnBridge.handleEvent(rawPayload);
          }}
        }};
        try {{
          Object.defineProperty(window, "GMNEventHandler", {{
            configurable: false,
            enumerable: true,
            get: function() {{ return gmnBridge; }},
            set: function(_) {{}}
          }});
        }} catch (_) {{
          window.GMNEventHandler = gmnBridge;
        }}

        // 2. Network response interceptors (`fetch` & `XMLHttpRequest`)
        var origFetch = window.fetch;
        if (origFetch) {{
          window.fetch = function() {{
            return origFetch.apply(this, arguments).then(function(resp) {{
              try {{
                resp.clone().text().then(function(txt) {{
                  if (txt && (txt.indexOf("serviceTicket") !== -1 || txt.indexOf("ticket=ST-") !== -1)) {{
                    deliverTicket(txt);
                  }}
                }}).catch(function(){{}});
              }} catch (_) {{}}
              return resp;
            }});
          }};
        }}

        var origOpen = XMLHttpRequest.prototype.open;
        XMLHttpRequest.prototype.open = function() {{
          this.addEventListener("load", function() {{
            try {{
              if (!this.responseType || this.responseType === "" || this.responseType === "text") {{
                var txt = this.responseText;
                if (txt && (txt.indexOf("serviceTicket") !== -1 || txt.indexOf("ticket=ST-") !== -1)) {{
                  deliverTicket(txt);
                }}
              }} else if (this.responseType === "json" && this.response) {{
                deliverTicket(JSON.stringify(this.response));
              }}
            }} catch (_) {{}}
          }});
          return origOpen.apply(this, arguments);
        }};

        function scan() {{
          if (capturedTicket) {{
            flushTicketToRust();
            return;
          }}
          try {{
            deliverTicket(window.location.href || "");
          }} catch (_) {{}}
        }}

        setInterval(scan, 320);
        document.addEventListener("DOMContentLoaded", scan);
        window.addEventListener("load", scan);
      }})();
    "##
    );

    let app_for_nav = app.clone();
    let ticket_consumed = Arc::new(AtomicBool::new(false));
    let title = match region {
        GarminRegion::China => "Garmin Connect 中国区 (garmin.cn) 官方安全登录",
        GarminRegion::Global => "Garmin Connect Global (garmin.com) Official Sign-In",
    };

    let bg_color = if is_dark {
        tauri::window::Color(19, 19, 22, 255)
    } else {
        tauri::window::Color(255, 255, 255, 255)
    };
    let win_theme = if is_dark {
        tauri::Theme::Dark
    } else {
        tauri::Theme::Light
    };

    WebviewWindowBuilder::new(app, "garmin-sso", WebviewUrl::External(parsed_url))
        .title(title)
        .inner_size(480.0, 720.0)
        .resizable(true)
        .center()
        .background_color(bg_color)
        .theme(Some(win_theme))
        .initialization_script(&detector_js)
        .on_navigation(move |nav_url| {
            let s = nav_url.as_str();
            if s.contains("ticket=ST-") || s.starts_with("https://carbontrack.local/garmin-ticket") {
                if let Some(ticket) = extract_service_ticket(s) {
                    if std::env::var("CARBONTRACK_TEST_SSO_HANDOFF").ok().as_deref() == Some("1") {
                        println!("HANDOFF_VERIFIED={ticket}");
                        app_for_nav.exit(0);
                        return false;
                    }
                    if !ticket_consumed.swap(true, Ordering::SeqCst) {
                        let app_clone = app_for_nav.clone();
                        let st_clone = state_arc.clone();
                        tauri::async_runtime::spawn(async move {
                            let _ = app_clone.emit("garmin-sso-status", "exchanging");
                            if let Some(win) = app_clone.get_webview_window("garmin-sso") {
                                let _ = win.close();
                            }
                            match exchange_service_ticket(&st_clone.client, &ticket, region).await {
                                Ok(sess) => {
                                    let _ = app_clone.emit("garmin-sso-status", "syncing");
                                    match fetch_full_telemetry(&st_clone.client, &sess).await {
                                        Ok((snap, updated)) => {
                                            *st_clone.session.lock().await = Some(updated.clone());
                                            *st_clone.snapshot.lock().await = snap.clone();
                                            st_clone.persist_session(Some(&updated));
                                            st_clone.persist_snapshot(&snap);
                                            let _ = app_clone.emit("garmin-sso-complete", &snap);
                                        }
                                        Err(err) => {
                                            let _ = app_clone.emit("garmin-sso-error", err);
                                        }
                                    }
                                }
                                Err(err) => {
                                    let _ = app_clone.emit("garmin-sso-error", err);
                                }
                            }
                        });
                    }
                    return false;
                }
            }
            // Block Garmin Mobile SSO's post-login dummy `/portal/sso/embed` redirect so it
            // never cancels our queued `carbontrack.local/garmin-ticket` handoff or traps the user on a spinner.
            if s.contains("/portal/sso/embed") {
                return false;
            }
            true
        })
        .build()
        .map_err(|e| format!("无法打开佳明安全登录窗口: {e}"))?;

    Ok(())
}

#[tauri::command]
async fn ensure_activity_details(
    state: State<'_, Arc<AppState>>,
    activity_id: String,
) -> Result<TelemetrySnapshot, String> {
    let maybe_sess = state.session.lock().await.clone();
    let Some(sess) = maybe_sess else {
        return Ok(state.snapshot.lock().await.clone());
    };
    let current_snap = state.snapshot.lock().await.clone();
    let Some(target_act) = current_snap.activities.iter().find(|a| a.id == activity_id) else {
        return Ok(current_snap);
    };
    if target_act.hr_series.len() > 24
        && (target_act.category != "strength" || !target_act.strength_sets.is_empty())
    {
        return Ok(current_snap);
    }

    let valid_sess = garmin::ensure_valid_session(&state.client, &sess).await?;
    let gateway = valid_sess.api_gateway();
    let token = valid_sess.access_token.clone();
    let mut act_clone = target_act.clone();
    let mut changed = false;
    if act_clone.category == "run" && act_clone.splits.is_empty() {
        if garmin::hydrate_run_activity_splits(&state.client, &gateway, &token, &mut act_clone).await {
            changed = true;
        }
    }
    if act_clone.hr_series.len() <= 24 {
        if garmin::hydrate_activity_detail_streams(&state.client, &gateway, &token, &mut act_clone).await {
            changed = true;
        }
    }
    let mut snap_guard = state.snapshot.lock().await;
    if changed {
        if let Some(slot) = snap_guard.activities.iter_mut().find(|a| a.id == activity_id) {
            *slot = act_clone;
        }
        let updated = snap_guard.clone();
        drop(snap_guard);
        *state.session.lock().await = Some(valid_sess.clone());
        state.persist_session(Some(&valid_sess));
        state.persist_snapshot(&updated);
        Ok(updated)
    } else {
        Ok(snap_guard.clone())
    }
}

#[tauri::command]
async fn get_metric_trend(
    state: State<'_, Arc<AppState>>,
    metric: String,
    range: String,
    selected_year: Option<i32>,
) -> Result<MetricTrendDataset, String> {
    let snap = state.snapshot.lock().await.clone();
    let maybe_sess = state.session.lock().await.clone();
    if let Some(sess) = maybe_sess {
        let mut cache = state.history_cache.lock().await;
        let ds = fetch_metric_history_live(
            &state.client,
            &sess,
            &snap,
            &mut cache,
            &metric,
            &range,
            selected_year,
        )
        .await?;
        state.persist_history(&cache);
        Ok(ds)
    } else {
        Ok(synthesize_demo_trend(&metric, &range, selected_year, &snap))
    }
}

#[tauri::command]
async fn update_hydration(
    state: State<'_, Arc<AppState>>,
    delta_ml: i32,
) -> Result<TelemetrySnapshot, String> {
    let mut snap = state.snapshot.lock().await;
    snap.hydration.intake_ml = (snap.hydration.intake_ml + delta_ml).clamp(0, 12000);
    let cloned = snap.clone();
    drop(snap);
    state.persist_snapshot(&cloned);
    Ok(cloned)
}

#[tauri::command]
async fn update_step_goal(
    state: State<'_, Arc<AppState>>,
    daily_goal: i32,
) -> Result<TelemetrySnapshot, String> {
    let clean_goal = daily_goal.clamp(1000, 100000);
    let mut snap = state.snapshot.lock().await;
    snap.steps.daily_goal = clean_goal;
    if let Some(last) = snap.steps.recent_week_days.last_mut() {
        last.goal = clean_goal;
    }
    let cloned = snap.clone();
    drop(snap);
    state.persist_snapshot(&cloned);
    Ok(cloned)
}

#[tauri::command]
async fn log_weight(
    state: State<'_, Arc<AppState>>,
    weight_kg: f64,
    goal_weight_kg: Option<f64>,
) -> Result<TelemetrySnapshot, String> {
    let clean_w = ((weight_kg.clamp(25.0, 250.0)) * 10.0).round() / 10.0;
    let mut snap = state.snapshot.lock().await;
    let prev = snap.body_composition.weight_kg;
    snap.body_composition.delta_kg = ((clean_w - prev) * 10.0).round() / 10.0;
    snap.body_composition.weight_kg = clean_w;
    if let Some(g) = goal_weight_kg {
        snap.body_composition.goal_weight_kg = Some(((g.clamp(25.0, 250.0)) * 10.0).round() / 10.0);
    }
    snap.body_composition.bmi = ((clean_w / (1.73 * 1.73)) * 10.0).round() / 10.0;
    let cloned = snap.clone();
    drop(snap);
    state.persist_snapshot(&cloned);
    Ok(cloned)
}

#[tauri::command]
async fn update_strength_set(
    state: State<'_, Arc<AppState>>,
    activity_id: String,
    set_id: i32,
    weight_kg: f64,
    reps_count: i32,
) -> Result<TelemetrySnapshot, String> {
    let mut snap = state.snapshot.lock().await;
    if let Some(act) = snap.activities.iter_mut().find(|a| a.id == activity_id) {
        if let Some(set_item) = act.strength_sets.iter_mut().find(|s| s.id == set_id) {
            set_item.weight_kg = ((weight_kg.clamp(0.0, 500.0)) * 10.0).round() / 10.0;
            set_item.reps_count = reps_count.clamp(1, 200);
        }
        let total_reps: i32 = act.strength_sets.iter().map(|s| s.reps_count).sum();
        let total_vol: f64 = act
            .strength_sets
            .iter()
            .map(|s| s.weight_kg * (s.reps_count as f64))
            .sum();
        act.total_reps = total_reps.max(act.total_reps);
        if total_vol > 0.0 {
            act.total_volume_kg = total_vol.round();
        }
        let pairs: Vec<(String, i32)> = act
            .strength_sets
            .iter()
            .map(|s| (format!("{} {}", s.raw_category, s.exercise_name), s.reps_count))
            .collect();
        if !pairs.is_empty() {
            act.muscle_activations = compute_muscle_activations(&pairs);
        }
    }
    let cloned = snap.clone();
    drop(snap);
    state.persist_snapshot(&cloned);
    Ok(cloned)
}

#[tauri::command]
async fn rename_activity(
    state: State<'_, Arc<AppState>>,
    activity_id: String,
    new_title: String,
) -> Result<TelemetrySnapshot, String> {
    let clean = new_title.trim().to_string();
    if clean.is_empty() {
        return Err("活动名称不能为空".into());
    }
    let mut snap = state.snapshot.lock().await;
    if let Some(act) = snap.activities.iter_mut().find(|a| a.id == activity_id) {
        act.title = clean.clone();
    }
    for c in &mut snap.calendar_entries {
        if c.id == format!("cal-{activity_id}") {
            c.title = clean.clone();
        }
    }
    let cloned = snap.clone();
    drop(snap);
    state.persist_snapshot(&cloned);
    Ok(cloned)
}

#[tauri::command]
async fn save_binary_or_text_file(path: String, base64_data: Option<String>, text_data: Option<String>) -> Result<(), String> {
    if let Some(b64) = base64_data {
        use base64::Engine;
        let clean = b64.split(',').next_back().unwrap_or(&b64);
        let bytes = base64::engine::general_purpose::STANDARD
            .decode(clean)
            .map_err(|e| format!("解码图片失败: {e}"))?;
        fs::write(&path, bytes).map_err(|e| format!("保存文件失败: {e}"))?;
    } else if let Some(txt) = text_data {
        fs::write(&path, txt.as_bytes()).map_err(|e| format!("保存文件失败: {e}"))?;
    }
    Ok(())
}

#[tauri::command]
async fn get_agent_config(state: State<'_, Arc<AppState>>) -> Result<AgentConfig, String> {
    Ok(agent::load_agent_config(&state.data_dir))
}

#[tauri::command]
async fn save_agent_config(
    state: State<'_, Arc<AppState>>,
    config: AgentConfig,
) -> Result<AgentStorageStatus, String> {
    agent::save_agent_config(&state.data_dir, &config)?;
    Ok(agent::resolve_storage_status(&state.data_dir, &config))
}

#[tauri::command]
async fn get_agent_storage_status(
    state: State<'_, Arc<AppState>>,
) -> Result<AgentStorageStatus, String> {
    let cfg = agent::load_agent_config(&state.data_dir);
    Ok(agent::resolve_storage_status(&state.data_dir, &cfg))
}

#[tauri::command]
async fn test_agent_connection(
    state: State<'_, Arc<AppState>>,
    config: AgentConfig,
) -> Result<AgentConnectionTestResult, String> {
    Ok(agent::test_connection(&state.client, &config).await)
}

#[tauri::command]
async fn list_agent_sessions(
    state: State<'_, Arc<AppState>>,
) -> Result<Vec<AgentSession>, String> {
    let cfg = agent::load_agent_config(&state.data_dir);
    Ok(agent::list_agent_sessions(&state.data_dir, &cfg))
}

#[tauri::command]
async fn delete_agent_session(
    state: State<'_, Arc<AppState>>,
    session_id: String,
) -> Result<(), String> {
    agent::delete_agent_session(&state.data_dir, &session_id)
}

#[tauri::command]
async fn cancel_agent_run(state: State<'_, Arc<AppState>>) -> Result<(), String> {
    state.agent_cancel.store(true, Ordering::SeqCst);
    Ok(())
}

#[tauri::command]
async fn open_agent_storage_folder(state: State<'_, Arc<AppState>>) -> Result<String, String> {
    let cfg = agent::load_agent_config(&state.data_dir);
    let status = agent::resolve_storage_status(&state.data_dir, &cfg);
    let target = PathBuf::from(&status.active_dir);
    let _ = fs::create_dir_all(&target);
    #[cfg(target_os = "macos")]
    {
        let _ = std::process::Command::new("open").arg(&target).spawn();
    }
    #[cfg(target_os = "windows")]
    {
        let _ = std::process::Command::new("explorer").arg(&target).spawn();
    }
    #[cfg(target_os = "linux")]
    {
        let _ = std::process::Command::new("xdg-open").arg(&target).spawn();
    }
    Ok(status.active_dir)
}

#[tauri::command]
fn get_capture_lang() -> Option<String> {
    std::env::var("CARBONTRACK_CAPTURE_LANG")
        .ok()
        .map(|s| s.trim().to_lowercase())
        .filter(|s| s == "en" || s == "zh")
}

#[tauri::command]
async fn set_widget_language(
    app: AppHandle,
    state: State<'_, Arc<AppState>>,
    lang: String,
) -> Result<(), String> {
    state.set_lang(&lang);
    let snap = state.snapshot.lock().await.clone();
    let cur_lang = state.current_lang();
    let ble_st = state.ble_hr.snapshot();
    widgets::write_widget_snapshot(&state.data_dir, &snap, &cur_lang);
    widgets::update_menu_bar_tray(&app, &snap, &cur_lang, ble_st.is_listening, ble_st.live_bpm);
    Ok(())
}

#[tauri::command]
async fn refresh_widgets_now(
    app: AppHandle,
    state: State<'_, Arc<AppState>>,
) -> Result<(), String> {
    let snap = state.snapshot.lock().await.clone();
    let cur_lang = state.current_lang();
    let ble_st = state.ble_hr.snapshot();
    widgets::write_widget_snapshot(&state.data_dir, &snap, &cur_lang);
    widgets::update_menu_bar_tray(&app, &snap, &cur_lang, ble_st.is_listening, ble_st.live_bpm);
    Ok(())
}

fn make_live_tray_callback(app: AppHandle, state: Arc<AppState>) -> Arc<dyn Fn(Option<i32>) + Send + Sync> {
    Arc::new(move |live_bpm| {
        let h = app.clone();
        let st = state.clone();
        tauri::async_runtime::spawn(async move {
            let snap = st.snapshot.lock().await.clone();
            widgets::update_menu_bar_live_title(&h, &snap, live_bpm);
        });
    })
}

#[tauri::command]
fn get_ble_hr_status(state: State<'_, Arc<AppState>>) -> ble_hr::BleHrStatus {
    state.ble_hr.snapshot()
}

#[tauri::command]
fn get_ble_auto_start(state: State<'_, Arc<AppState>>) -> bool {
    state.is_ble_enabled_pref()
}

#[tauri::command]
fn set_ble_auto_start(state: State<'_, Arc<AppState>>, enabled: bool) {
    state.set_ble_enabled_pref(enabled);
}

#[tauri::command]
fn get_keep_in_menu_bar(state: State<'_, Arc<AppState>>) -> bool {
    state.keep_in_menu_bar.load(Ordering::SeqCst)
}

#[tauri::command]
fn set_keep_in_menu_bar(state: State<'_, Arc<AppState>>, enabled: bool) {
    state.set_keep_in_menu_bar_pref(enabled);
}

#[tauri::command]
async fn start_ble_hr(
    app: AppHandle,
    state: State<'_, Arc<AppState>>,
) -> Result<ble_hr::BleHrStatus, String> {
    state.set_ble_enabled_pref(true);
    let cb = make_live_tray_callback(app.clone(), state.inner().clone());
    let status = state.ble_hr.start(app.clone(), cb);
    let snap = state.snapshot.lock().await.clone();
    let cur_lang = state.current_lang();
    widgets::update_menu_bar_tray(&app, &snap, &cur_lang, status.is_listening, status.live_bpm);
    Ok(status)
}

#[tauri::command]
async fn stop_ble_hr(
    app: AppHandle,
    state: State<'_, Arc<AppState>>,
) -> Result<ble_hr::BleHrStatus, String> {
    state.set_ble_enabled_pref(false);
    let status = state.ble_hr.stop(&app);
    let snap = state.snapshot.lock().await.clone();
    let cur_lang = state.current_lang();
    widgets::update_menu_bar_tray(&app, &snap, &cur_lang, false, None);
    Ok(status)
}

#[tauri::command]
async fn run_agent_analysis(
    app: AppHandle,
    state: State<'_, Arc<AppState>>,
    request: AgentRunRequest,
) -> Result<AgentSession, String> {
    state.agent_cancel.store(false, Ordering::SeqCst);
    let cfg = agent::load_agent_config(&state.data_dir);
    let snap = state.snapshot.lock().await.clone();
    let cache = state.history_cache.lock().await.clone();
    let existing = request.session_id.as_deref().and_then(|sid| {
        agent::list_agent_sessions(&state.data_dir, &cfg)
            .into_iter()
            .find(|s| s.id == sid)
    });

    let mut session = agent::run_agent_turn(
        &app,
        &state.client,
        &cfg,
        &snap,
        &cache,
        existing,
        &request,
        &state.agent_cancel,
    )
    .await?;

    agent::persist_agent_session(&state.data_dir, &cfg, &mut session)?;
    Ok(session)
}

#[tauri::command]
fn get_app_meta() -> updater::AppMetaInfo {
    updater::build_app_meta()
}

#[tauri::command]
async fn check_app_update(
    app: AppHandle,
    state: State<'_, Arc<AppState>>,
) -> Result<updater::UpdateCheckResult, String> {
    Ok(updater::check_for_updates(&app, &state.client, &state.pending_update).await)
}

#[tauri::command]
async fn install_app_update(
    app: AppHandle,
    state: State<'_, Arc<AppState>>,
) -> Result<(), String> {
    updater::download_and_install_update(&app, &state.pending_update).await
}

#[tauri::command]
fn open_external_url(url: String) -> Result<(), String> {
    updater::open_external_url_native(&url)
}

#[tauri::command]
fn get_capture_config() -> Option<String> {
    std::env::var("CARBONTRACK_CAPTURE_DIR")
        .ok()
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty())
}

#[tauri::command]
fn exit_after_capture(app: AppHandle) {
    if std::env::var("CARBONTRACK_CAPTURE_EXIT").ok().as_deref() == Some("1") {
        app.exit(0);
    }
}

#[tauri::command]
async fn capture_native_webview_png(
    window: tauri::WebviewWindow,
    path: String,
) -> Result<(), String> {
    #[cfg(target_os = "macos")]
    {
        use block2::RcBlock;
        use objc2::AllocAnyThread;
        use objc2_app_kit::{NSBitmapImageFileType, NSBitmapImageRep, NSImage};
        use objc2_foundation::{NSDictionary, NSError};
        use objc2_web_kit::WKWebView;
        use std::sync::Mutex as StdMutex;
        use tokio::sync::oneshot;

        let (tx, rx) = oneshot::channel::<Result<Vec<u8>, String>>();
        let tx_cell = Arc::new(StdMutex::new(Some(tx)));

        window
            .with_webview(move |webview| {
                let tx_inner = tx_cell.clone();
                let block = RcBlock::new(move |img_ptr: *mut NSImage, _err_ptr: *mut NSError| {
                    let res: Result<Vec<u8>, String> = objc2::rc::autoreleasepool(|_| {
                        if img_ptr.is_null() {
                            return Err("WKWebView snapshot returned null NSImage".into());
                        }
                        let img = unsafe { &*img_ptr };
                        let tiff = img
                            .TIFFRepresentation()
                            .ok_or_else(|| "Missing TIFFRepresentation".to_string())?;
                        let rep = NSBitmapImageRep::initWithData(NSBitmapImageRep::alloc(), &tiff)
                            .ok_or_else(|| "Failed decoding NSBitmapImageRep".to_string())?;
                        let png = unsafe {
                            rep.representationUsingType_properties(
                                NSBitmapImageFileType::PNG,
                                &NSDictionary::new(),
                            )
                        }
                        .ok_or_else(|| "Failed encoding PNG".to_string())?;
                        Ok(png.to_vec())
                    });
                    if let Ok(mut guard) = tx_inner.lock() {
                        if let Some(sender) = guard.take() {
                            let _ = sender.send(res);
                        }
                    }
                });

                unsafe {
                    let wk: &WKWebView = &*(webview.inner() as *const WKWebView);
                    wk.takeSnapshotWithConfiguration_completionHandler(None, &block);
                }
            })
            .map_err(|e| format!("with_webview error: {e}"))?;

        let png_bytes = rx
            .await
            .map_err(|e| format!("snapshot channel closed: {e}"))??;
        if let Some(parent) = std::path::Path::new(&path).parent() {
            let _ = fs::create_dir_all(parent);
        }
        fs::write(&path, png_bytes).map_err(|e| format!("write png failed: {e}"))?;
        Ok(())
    }

    #[cfg(not(target_os = "macos"))]
    {
        let _ = (window, path);
        Err("Native WKWebView snapshot only implemented on macOS".into())
    }
}

pub fn run() {
    let is_capture = std::env::var("CARBONTRACK_CAPTURE_DIR")
        .ok()
        .map(|s| !s.trim().is_empty())
        .unwrap_or(false);

    let app = tauri::Builder::default()
        .plugin(tauri_plugin_dialog::init())
        .plugin(tauri_plugin_process::init())
        .plugin(tauri_plugin_updater::Builder::new().build())
        .menu(|handle| {
            let menu = Menu::default(handle)?;
            #[cfg(target_os = "macos")]
            {
                if let Ok(items) = menu.items() {
                    if let Some(MenuItemKind::Submenu(app_submenu)) = items.first() {
                        let check_updates = MenuItem::with_id(
                            handle,
                            "check_updates",
                            "检查更新…",
                            true,
                            None::<&str>,
                        )?;
                        let prefs = MenuItem::with_id(
                            handle,
                            "preferences",
                            "偏好设置…",
                            true,
                            Some("CmdOrCtrl+,"),
                        )?;
                        let sep = PredefinedMenuItem::separator(handle)?;
                        let _ = app_submenu.insert(&check_updates, 1);
                        let _ = app_submenu.insert(&prefs, 3);
                        let _ = app_submenu.insert(&sep, 4);
                    }
                }
            }
            Ok(menu)
        })
        .on_menu_event(|app, event| {
            match event.id().as_ref() {
                "check_updates" => {
                    widgets::reveal_main_window_and_navigate(app, None);
                    let _ = app.emit("open-about-update", ());
                }
                "preferences" | "tray_preferences" => {
                    widgets::reveal_main_window_and_navigate(app, None);
                    let _ = app.emit("open-preferences", ());
                }
                "tray_open_today" => widgets::reveal_main_window_and_navigate(app, Some("today")),
                "tray_open_activities" => {
                    widgets::reveal_main_window_and_navigate(app, Some("activities"))
                }
                "tray_open_trends" => {
                    widgets::reveal_main_window_and_navigate(app, Some("trends"))
                }
                "tray_open_coach" => widgets::reveal_main_window_and_navigate(app, Some("coach")),
                "tray_sync_now" => {
                    let handle = app.clone();
                    tauri::async_runtime::spawn(async move {
                        let state = handle.state::<Arc<AppState>>();
                        let _ = run_coordinated_sync(&handle, state.inner(), true, 0).await;
                    });
                }
                "tray_toggle_ble" => {
                    let handle = app.clone();
                    tauri::async_runtime::spawn(async move {
                        let state = handle.state::<Arc<AppState>>();
                        let snap = state.snapshot.lock().await.clone();
                        let cur_lang = state.current_lang();
                        if state.ble_hr.snapshot().is_listening {
                            state.set_ble_enabled_pref(false);
                            state.ble_hr.stop(&handle);
                            widgets::update_menu_bar_tray(&handle, &snap, &cur_lang, false, None);
                        } else {
                            state.set_ble_enabled_pref(true);
                            let cb = make_live_tray_callback(handle.clone(), state.inner().clone());
                            let st = state.ble_hr.start(handle.clone(), cb);
                            widgets::update_menu_bar_tray(
                                &handle,
                                &snap,
                                &cur_lang,
                                st.is_listening,
                                st.live_bpm,
                            );
                        }
                    });
                }
                "tray_quit" => {
                    let state = app.state::<Arc<AppState>>();
                    state.is_quitting.store(true, Ordering::SeqCst);
                    app.exit(0);
                }
                _ => {}
            }
        })
        .on_window_event(move |window, event| {
            if !is_capture && window.label() == "main" {
                match event {
                    #[cfg(target_os = "macos")]
                    tauri::WindowEvent::CloseRequested { api, .. } => {
                        let state = window.state::<Arc<AppState>>();
                        if !state.is_quitting.load(Ordering::SeqCst)
                            && state.keep_in_menu_bar.load(Ordering::SeqCst)
                        {
                            api.prevent_close();
                            state.window_visible.store(false, Ordering::SeqCst);
                            let _ = window.hide();
                        }
                    }
                    tauri::WindowEvent::Focused(true) => {
                        let state = window.state::<Arc<AppState>>();
                        state.window_visible.store(true, Ordering::SeqCst);
                        let handle = window.app_handle().clone();
                        let st = state.inner().clone();
                        tauri::async_runtime::spawn(async move {
                            let _ = run_coordinated_sync(&handle, &st, false, 30).await;
                        });
                    }
                    _ => {}
                }
            }
        })
        .setup(move |app| {
            let data_dir = app
                .path()
                .app_data_dir()
                .unwrap_or_else(|_| PathBuf::from("/tmp/carbontrack-desktop"));
            let _ = fs::create_dir_all(&data_dir);

            let saved_session: Option<GarminSession> = fs::read(data_dir.join("garmin_session.json"))
                .ok()
                .and_then(|b| serde_json::from_slice(&b).ok());
            let mut saved_snapshot: TelemetrySnapshot = fs::read(data_dir.join("telemetry_snapshot.json"))
                .ok()
                .and_then(|b| serde_json::from_slice(&b).ok())
                .unwrap_or_else(make_demo_snapshot);
            for act in saved_snapshot.activities.iter_mut() {
                if act.category == "strength" && !act.strength_sets.is_empty() {
                    let pairs: Vec<(String, i32)> = act
                        .strength_sets
                        .iter()
                        .map(|s| (format!("{} {}", s.raw_category, s.exercise_name), s.reps_count))
                        .collect();
                    act.muscle_activations = compute_muscle_activations(&pairs);
                }
            }
            let saved_history: PersistedHistoryCache = fs::read(data_dir.join("telemetry_history_cache.json"))
                .ok()
                .and_then(|b| serde_json::from_slice(&b).ok())
                .unwrap_or_default();
            let saved_lang = fs::read_to_string(data_dir.join("widget_lang.txt"))
                .ok()
                .map(|s| s.trim().to_lowercase())
                .filter(|s| s == "en" || s == "zh")
                .unwrap_or_else(|| "zh".to_string());

            let initial_sync_ms = if saved_snapshot.is_connected && !saved_snapshot.is_demo_data {
                chrono::DateTime::parse_from_rfc3339(&saved_snapshot.last_updated_iso)
                    .map(|dt| dt.timestamp_millis())
                    .unwrap_or(0)
            } else {
                0
            };

            let saved_keep_in_menu_bar = fs::read_to_string(data_dir.join("keep_in_menu_bar.txt"))
                .ok()
                .map(|s| s.trim() != "0")
                .unwrap_or(true);

            let state = Arc::new(AppState {
                client: build_http_client(),
                data_dir: data_dir.clone(),
                session: Mutex::new(saved_session),
                snapshot: Mutex::new(saved_snapshot.clone()),
                history_cache: Mutex::new(saved_history),
                agent_cancel: Arc::new(AtomicBool::new(false)),
                is_quitting: Arc::new(AtomicBool::new(false)),
                widget_lang: StdMutex::new(saved_lang.clone()),
                app_handle: OnceLock::new(),
                ble_hr: Arc::new(ble_hr::BleHrManager::default()),
                sync_in_flight: Arc::new(AtomicBool::new(false)),
                last_sync_epoch_ms: Arc::new(AtomicI64::new(initial_sync_ms)),
                window_visible: Arc::new(AtomicBool::new(true)),
                keep_in_menu_bar: Arc::new(AtomicBool::new(saved_keep_in_menu_bar)),
                pending_update: Arc::new(Mutex::new(None)),
            });
            let _ = state.app_handle.set(app.handle().clone());
            app.manage(state.clone());

            // Write initial macOS WidgetKit snapshot & initialize Menu Bar status readout
            let ble_auto_start = !is_capture && state.is_ble_enabled_pref();
            widgets::write_widget_snapshot(&data_dir, &saved_snapshot, &saved_lang);
            if !is_capture {
                widgets::setup_menu_bar_tray(app.handle(), &saved_snapshot, &saved_lang, ble_auto_start);

                if ble_auto_start {
                    let cb = make_live_tray_callback(app.handle().clone(), state.clone());
                    let _ = state.ble_hr.start(app.handle().clone(), cb);
                }

                // Cold-start immediate stale-while-revalidate首屏 sync (~1s incremental refresh)
                let boot_handle = app.handle().clone();
                let boot_state = state.clone();
                tauri::async_runtime::spawn(async move {
                    tokio::time::sleep(std::time::Duration::from_millis(250)).await;
                    let has_session = boot_state.session.lock().await.is_some();
                    if has_session {
                        let _ = run_coordinated_sync(&boot_handle, &boot_state, true, 0).await;
                    }
                });

                // Adaptive auto-sync scheduler:
                // - Foreground active window: refresh every 90s
                // - Resident hidden in Menu Bar: refresh every 5 min (keeps Menu Bar & macOS Widgets fresh)
                let bg_handle = app.handle().clone();
                let bg_state = state.clone();
                tauri::async_runtime::spawn(async move {
                    let mut ticker = tokio::time::interval(std::time::Duration::from_secs(30));
                    ticker.tick().await;
                    loop {
                        ticker.tick().await;
                        let has_session = bg_state.session.lock().await.is_some();
                        if !has_session {
                            continue;
                        }
                        let min_age_secs = if bg_state.window_visible.load(Ordering::SeqCst) {
                            90
                        } else {
                            5 * 60
                        };
                        let _ = run_coordinated_sync(&bg_handle, &bg_state, false, min_age_secs).await;
                    }
                });
            }

            if let Ok(sso_png_path) = std::env::var("CARBONTRACK_CAPTURE_SSO_PNG") {
                let sso_png_path = sso_png_path.trim().to_string();
                if !sso_png_path.is_empty() {
                    let handle = app.handle().clone();
                    let _ = spawn_garmin_sso_window(&handle, state.clone(), GarminRegion::China, true, false);
                    tauri::async_runtime::spawn(async move {
                        tokio::time::sleep(std::time::Duration::from_millis(3600)).await;
                        if let Some(sso_win) = handle.get_webview_window("garmin-sso") {
                            let _ = capture_native_webview_png(sso_win, sso_png_path).await;
                        }
                        handle.exit(0);
                    });
                }
            }

            if std::env::var("CARBONTRACK_TEST_SSO_HANDOFF").ok().as_deref() == Some("1") {
                let handle = app.handle().clone();
                let _ = spawn_garmin_sso_window(&handle, state, GarminRegion::China, true, false);
                tauri::async_runtime::spawn(async move {
                    tokio::time::sleep(std::time::Duration::from_millis(2800)).await;
                    if let Some(sso_win) = handle.get_webview_window("garmin-sso") {
                        let _ = sso_win.eval(
                            r#"
                            window.GMNEventHandler.handleEvent(JSON.stringify({
                              eventType: "USER_AUTHENTICATED",
                              flowName: "AUTHENTICATION",
                              data: {
                                serviceTicket: "ST-HANDOFF-VERIFIED-1234567890",
                                serviceUrl: "https://mobile.integration.garmin.cn/gcm/android"
                              }
                            }));
                            window.location.href = "/portal/sso/embed";
                            "#,
                        );
                    }
                    tokio::time::sleep(std::time::Duration::from_millis(3000)).await;
                    eprintln!("HANDOFF_TIMEOUT");
                    handle.exit(1);
                });
            }
            Ok(())
        })
        .invoke_handler(tauri::generate_handler![
            get_initial_snapshot,
            sync_telemetry,
            sync_telemetry_if_stale,
            connect_with_ticket,
            connect_with_api_key,
            connect_with_bearer,
            disconnect_garmin,
            open_garmin_sso_window,
            ensure_activity_details,
            get_metric_trend,
            update_hydration,
            update_step_goal,
            log_weight,
            update_strength_set,
            rename_activity,
            save_binary_or_text_file,
            get_app_meta,
            check_app_update,
            install_app_update,
            open_external_url,
            get_capture_config,
            get_capture_lang,
            set_widget_language,
            refresh_widgets_now,
            get_ble_hr_status,
            get_ble_auto_start,
            set_ble_auto_start,
            get_keep_in_menu_bar,
            set_keep_in_menu_bar,
            start_ble_hr,
            stop_ble_hr,
            capture_native_webview_png,
            exit_after_capture,
            get_agent_config,
            save_agent_config,
            get_agent_storage_status,
            test_agent_connection,
            list_agent_sessions,
            delete_agent_session,
            cancel_agent_run,
            open_agent_storage_folder,
            run_agent_analysis,
        ])
        .build(tauri::generate_context!())
        .expect("error while building CarbonTrack Desktop");

    app.run(|app_handle, event| {
        #[cfg(target_os = "macos")]
        match event {
            tauri::RunEvent::Reopen {
                has_visible_windows: false,
                ..
            } => {
                widgets::reveal_main_window_and_navigate(app_handle, None);
                if let Some(st) = app_handle.try_state::<Arc<AppState>>() {
                    st.window_visible.store(true, Ordering::SeqCst);
                    let h = app_handle.clone();
                    let s = st.inner().clone();
                    tauri::async_runtime::spawn(async move {
                        let _ = run_coordinated_sync(&h, &s, false, 30).await;
                    });
                }
            }
            tauri::RunEvent::Opened { urls } => {
                let tab = urls
                    .iter()
                    .find_map(|u| widgets::parse_deep_link_tab(u.as_str()));
                widgets::reveal_main_window_and_navigate(app_handle, tab);
                if let Some(st) = app_handle.try_state::<Arc<AppState>>() {
                    st.window_visible.store(true, Ordering::SeqCst);
                    let h = app_handle.clone();
                    let s = st.inner().clone();
                    tauri::async_runtime::spawn(async move {
                        let _ = run_coordinated_sync(&h, &s, false, 30).await;
                    });
                }
            }
            tauri::RunEvent::ExitRequested { .. } => {
                if let Some(st) = app_handle.try_state::<Arc<AppState>>() {
                    st.is_quitting.store(true, Ordering::SeqCst);
                }
            }
            _ => {}
        }
        #[cfg(not(target_os = "macos"))]
        let _ = (app_handle, event);
    });
}
