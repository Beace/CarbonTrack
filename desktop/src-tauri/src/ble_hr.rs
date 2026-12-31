use btleplug::api::{Central, Manager as _, Peripheral as _, ScanFilter};
use btleplug::platform::{Adapter, Manager, Peripheral};
use futures_util::StreamExt;
use serde::{Deserialize, Serialize};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex as StdMutex};
use std::time::{Duration, Instant};
use tauri::{AppHandle, Emitter};
use uuid::Uuid;

/// Standard Bluetooth SIG Heart Rate Service (`0x180D`)
pub const HEART_RATE_SERVICE_UUID: Uuid =
    Uuid::from_u128(0x0000180d_0000_1000_8000_00805f9b34fb);

/// Standard Bluetooth SIG Heart Rate Measurement Characteristic (`0x2A37`)
pub const HEART_RATE_MEASUREMENT_UUID: Uuid =
    Uuid::from_u128(0x00002a37_0000_1000_8000_00805f9b34fb);

const STALE_PACKET_SECS: i64 = 13;
const ROLLING_SERIES_LIMIT: usize = 46;

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ParsedHeartRatePacket {
    pub bpm: i32,
    pub sensor_contact_detected: Option<bool>,
    pub latest_rr_interval_ms: Option<i32>,
}

/// Exact Bluetooth SIG `0x2A37` Heart Rate Measurement binary parser
/// (1:1 parity with iOS `GarminBLEHeartRateService.parseHeartRateMeasurement`).
pub fn parse_heart_rate_measurement(bytes: &[u8]) -> Option<ParsedHeartRatePacket> {
    if bytes.len() < 2 {
        return None;
    }

    let flags = bytes[0];
    let is_16_bit = (flags & 0x01) != 0;
    let contact_bits = (flags >> 1) & 0x03;
    let has_energy_expended = (flags & 0x08) != 0;
    let has_rr_intervals = (flags & 0x10) != 0;

    let sensor_contact = match contact_bits {
        0x02 => Some(false), // Supported, NOT detected (off-wrist)
        0x03 => Some(true),  // Supported and detected
        _ => None,
    };

    let mut offset = 1usize;
    let bpm: i32 = if is_16_bit {
        if bytes.len() < offset + 2 {
            return None;
        }
        let val = u16::from_le_bytes([bytes[offset], bytes[offset + 1]]) as i32;
        offset += 2;
        val
    } else {
        let val = bytes[offset] as i32;
        offset += 1;
        val
    };

    if has_energy_expended {
        if bytes.len() < offset + 2 {
            return if (25..=250).contains(&bpm) {
                Some(ParsedHeartRatePacket {
                    bpm,
                    sensor_contact_detected: sensor_contact,
                    latest_rr_interval_ms: None,
                })
            } else {
                None
            };
        }
        offset += 2;
    }

    let mut latest_rr_ms: Option<i32> = None;
    if has_rr_intervals {
        while bytes.len() >= offset + 2 {
            let raw_rr = u16::from_le_bytes([bytes[offset], bytes[offset + 1]]);
            offset += 2;
            if raw_rr > 200 && raw_rr < 2500 {
                // Bluetooth SIG RR-Interval resolution is 1/1024 second
                latest_rr_ms = Some(((raw_rr as f64) * 1000.0 / 1024.0).round() as i32);
            }
        }
    }

    if !(25..=250).contains(&bpm) {
        return None;
    }

    Some(ParsedHeartRatePacket {
        bpm,
        sensor_contact_detected: sensor_contact,
        latest_rr_interval_ms: latest_rr_ms,
    })
}

pub fn shorten_ble_device_name(raw: Option<&str>) -> String {
    let Some(name) = raw.map(str::trim).filter(|s| !s.is_empty()) else {
        return "Garmin BLE".to_string();
    };
    let lower = name.to_lowercase();
    if lower.contains("forerunner 255") {
        return "FR255".to_string();
    }
    if let Some(pos) = lower.find("forerunner ") {
        let rest = &name[pos + "forerunner ".len()..];
        let token = rest.split_whitespace().next().unwrap_or("");
        if !token.is_empty() {
            return format!("FR{token}");
        }
    }
    name.chars().take(16).collect()
}

fn looks_like_hr_wearable(name: Option<&str>) -> bool {
    let Some(raw) = name else {
        return false;
    };
    let lower = raw.to_lowercase();
    const KEYWORDS: &[&str] = &[
        "forerunner",
        "fr255",
        "fr265",
        "fr955",
        "fr965",
        "garmin",
        "fenix",
        "fēnix",
        "venu",
        "epix",
        "instinct",
        "enduro",
        "marq",
        "hrm",
        "polar",
        "wahoo",
        "coospo",
        "coros",
        "suunto",
    ];
    KEYWORDS.iter().any(|k| lower.contains(k))
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BleHrStatus {
    pub state: String, // "idle" | "scanning" | "connecting" | "streaming" | "unauthorized" | "unavailable" | "error"
    pub is_listening: bool,
    pub is_streaming: bool,
    pub live_bpm: Option<i32>,
    pub latest_rr_ms: Option<i32>,
    pub sensor_contact: Option<bool>,
    pub device_name: Option<String>,
    pub recent_series: Vec<f64>,
    pub sample_seq: u64,
    pub last_packet_epoch_ms: Option<i64>,
    pub error_message: Option<String>,
}

impl Default for BleHrStatus {
    fn default() -> Self {
        Self {
            state: "idle".to_string(),
            is_listening: false,
            is_streaming: false,
            live_bpm: None,
            latest_rr_ms: None,
            sensor_contact: None,
            device_name: None,
            recent_series: Vec::new(),
            sample_seq: 0,
            last_packet_epoch_ms: None,
            error_message: None,
        }
    }
}

pub struct BleHrManager {
    pub status: StdMutex<BleHrStatus>,
    pub active_flag: Arc<AtomicBool>,
    pub run_gen: StdMutex<u64>,
}

impl Default for BleHrManager {
    fn default() -> Self {
        Self {
            status: StdMutex::new(BleHrStatus::default()),
            active_flag: Arc::new(AtomicBool::new(false)),
            run_gen: StdMutex::new(0),
        }
    }
}

impl BleHrManager {
    pub fn snapshot(&self) -> BleHrStatus {
        let mut st = self
            .status
            .lock()
            .map(|g| g.clone())
            .unwrap_or_default();
        if let Some(last_ms) = st.last_packet_epoch_ms {
            let now_ms = chrono::Utc::now().timestamp_millis();
            if (now_ms - last_ms) > STALE_PACKET_SECS * 1000 {
                st.is_streaming = false;
                st.live_bpm = None;
                st.latest_rr_ms = None;
                if st.is_listening && st.state == "streaming" {
                    st.state = "scanning".to_string();
                }
            }
        }
        st
    }

    fn update_and_emit<F>(&self, app: &AppHandle, mutator: F) -> BleHrStatus
    where
        F: FnOnce(&mut BleHrStatus),
    {
        let next = {
            let mut guard = self.status.lock().unwrap_or_else(|e| e.into_inner());
            mutator(&mut guard);
            guard.clone()
        };
        let _ = app.emit("ble-hr-update", &next);
        next
    }

    pub fn stop(&self, app: &AppHandle) -> BleHrStatus {
        self.active_flag.store(false, Ordering::SeqCst);
        if let Ok(mut g) = self.run_gen.lock() {
            *g = g.wrapping_add(1);
        }
        self.update_and_emit(app, |st| {
            st.state = "idle".to_string();
            st.is_listening = false;
            st.is_streaming = false;
            st.live_bpm = None;
            st.latest_rr_ms = None;
            st.sensor_contact = None;
            st.recent_series.clear();
            st.sample_seq = 0;
            st.error_message = None;
        })
    }

    pub fn start(
        self: &Arc<Self>,
        app: AppHandle,
        on_live_tray_tick: Arc<dyn Fn(Option<i32>) + Send + Sync>,
    ) -> BleHrStatus {
        if self.active_flag.load(Ordering::SeqCst) {
            return self.snapshot();
        }
        self.active_flag.store(true, Ordering::SeqCst);
        let my_gen = {
            let mut g = self.run_gen.lock().unwrap_or_else(|e| e.into_inner());
            *g = g.wrapping_add(1);
            *g
        };

        let initial = self.update_and_emit(&app, |st| {
            st.state = "scanning".to_string();
            st.is_listening = true;
            st.is_streaming = false;
            st.error_message = None;
        });

        let mgr = Arc::clone(self);
        tauri::async_runtime::spawn(async move {
            mgr.run_ble_loop(app, my_gen, on_live_tray_tick).await;
        });

        initial
    }

    fn is_still_current(&self, my_gen: u64) -> bool {
        self.active_flag.load(Ordering::SeqCst)
            && self
                .run_gen
                .lock()
                .map(|g| *g == my_gen)
                .unwrap_or(false)
    }

    async fn run_ble_loop(
        self: Arc<Self>,
        app: AppHandle,
        my_gen: u64,
        on_live_tray_tick: Arc<dyn Fn(Option<i32>) + Send + Sync>,
    ) {
        let manager = match Manager::new().await {
            Ok(m) => m,
            Err(e) => {
                let msg = format!("{e}");
                let state = if msg.to_lowercase().contains("denied")
                    || msg.to_lowercase().contains("unauthoriz")
                    || msg.to_lowercase().contains("permission")
                {
                    "unauthorized"
                } else {
                    "unavailable"
                };
                self.active_flag.store(false, Ordering::SeqCst);
                self.update_and_emit(&app, |st| {
                    st.state = state.to_string();
                    st.is_listening = false;
                    st.is_streaming = false;
                    st.error_message = Some(msg);
                });
                on_live_tray_tick(None);
                return;
            }
        };

        let adapters = match manager.adapters().await {
            Ok(a) if !a.is_empty() => a,
            Ok(_) => {
                self.active_flag.store(false, Ordering::SeqCst);
                self.update_and_emit(&app, |st| {
                    st.state = "unavailable".to_string();
                    st.is_listening = false;
                    st.is_streaming = false;
                    st.error_message = Some("No Bluetooth LE adapter available".to_string());
                });
                on_live_tray_tick(None);
                return;
            }
            Err(e) => {
                let msg = format!("{e}");
                let lower = msg.to_lowercase();
                let state = if lower.contains("unauthoriz") || lower.contains("denied") {
                    "unauthorized"
                } else {
                    "unavailable"
                };
                self.active_flag.store(false, Ordering::SeqCst);
                self.update_and_emit(&app, |st| {
                    st.state = state.to_string();
                    st.is_listening = false;
                    st.is_streaming = false;
                    st.error_message = Some(msg);
                });
                on_live_tray_tick(None);
                return;
            }
        };

        let adapter = adapters.into_iter().next().unwrap();

        while self.is_still_current(my_gen) {
            self.update_and_emit(&app, |st| {
                st.state = "scanning".to_string();
                st.is_streaming = false;
                st.live_bpm = None;
                st.latest_rr_ms = None;
                st.error_message = None;
            });
            on_live_tray_tick(None);

            // Start BLE scan filtered by standard Heart Rate Service `0x180D`
            if let Err(e) = adapter
                .start_scan(ScanFilter {
                    services: vec![HEART_RATE_SERVICE_UUID],
                })
                .await
            {
                let msg = format!("{e}");
                let lower = msg.to_lowercase();
                if lower.contains("unauthoriz") || lower.contains("denied") || lower.contains("permission") {
                    self.active_flag.store(false, Ordering::SeqCst);
                    self.update_and_emit(&app, |st| {
                        st.state = "unauthorized".to_string();
                        st.is_listening = false;
                        st.error_message = Some(msg);
                    });
                    return;
                }
                // Fallback to unfiltered scan if OS rejects UUID-filtered scan
                let _ = adapter.start_scan(ScanFilter::default()).await;
            }

            let candidate = self.wait_for_hr_peripheral(&adapter, my_gen).await;
            let _ = adapter.stop_scan().await;

            let Some((peripheral, raw_name)) = candidate else {
                if !self.is_still_current(my_gen) {
                    break;
                }
                tokio::time::sleep(Duration::from_secs(2)).await;
                continue;
            };

            if !self.is_still_current(my_gen) {
                break;
            }

            let short_name = shorten_ble_device_name(raw_name.as_deref());
            self.update_and_emit(&app, |st| {
                st.state = "connecting".to_string();
                st.device_name = Some(short_name.clone());
                st.error_message = None;
            });

            if let Err(e) = self
                .stream_from_peripheral(&peripheral, &short_name, &app, my_gen, &on_live_tray_tick)
                .await
            {
                if self.is_still_current(my_gen) {
                    self.update_and_emit(&app, |st| {
                        st.state = "scanning".to_string();
                        st.is_streaming = false;
                        st.live_bpm = None;
                        st.latest_rr_ms = None;
                        st.error_message = Some(e);
                    });
                }
            }

            let _ = peripheral.disconnect().await;
            on_live_tray_tick(None);

            if self.is_still_current(my_gen) {
                tokio::time::sleep(Duration::from_secs(2)).await;
            }
        }

        let _ = adapter.stop_scan().await;
        on_live_tray_tick(None);
    }

    async fn wait_for_hr_peripheral(
        &self,
        adapter: &Adapter,
        my_gen: u64,
    ) -> Option<(Peripheral, Option<String>)> {
        let scan_window_start = Instant::now();
        while self.is_still_current(my_gen) && scan_window_start.elapsed() < Duration::from_secs(25)
        {
            if let Ok(peripherals) = adapter.peripherals().await {
                let mut fallback_named: Option<(Peripheral, Option<String>)> = None;
                for p in peripherals {
                    if let Ok(Some(props)) = p.properties().await {
                        let has_hr_service = props.services.contains(&HEART_RATE_SERVICE_UUID);
                        if has_hr_service {
                            return Some((p, props.local_name));
                        }
                        if fallback_named.is_none()
                            && looks_like_hr_wearable(props.local_name.as_deref())
                        {
                            fallback_named = Some((p, props.local_name));
                        }
                    }
                }
                if let Some(found) = fallback_named {
                    return Some(found);
                }
            }
            tokio::time::sleep(Duration::from_millis(1200)).await;
        }
        None
    }

    async fn stream_from_peripheral(
        &self,
        peripheral: &Peripheral,
        short_name: &str,
        app: &AppHandle,
        my_gen: u64,
        on_live_tray_tick: &Arc<dyn Fn(Option<i32>) + Send + Sync>,
    ) -> Result<(), String> {
        let is_conn = peripheral.is_connected().await.unwrap_or(false);
        if !is_conn {
            tokio::time::timeout(Duration::from_secs(12), peripheral.connect())
                .await
                .map_err(|_| "BLE connect timeout".to_string())?
                .map_err(|e| format!("BLE connect failed: {e}"))?;
        }

        tokio::time::timeout(Duration::from_secs(10), peripheral.discover_services())
            .await
            .map_err(|_| "Service discovery timeout".to_string())?
            .map_err(|e| format!("Service discovery failed: {e}"))?;

        let hr_char = peripheral
            .characteristics()
            .into_iter()
            .find(|c| c.uuid == HEART_RATE_MEASUREMENT_UUID)
            .ok_or_else(|| "Heart Rate characteristic 0x2A37 not exposed yet".to_string())?;

        peripheral
            .subscribe(&hr_char)
            .await
            .map_err(|e| format!("Failed subscribing 0x2A37: {e}"))?;

        let mut notif_stream = peripheral
            .notifications()
            .await
            .map_err(|e| format!("Failed opening BLE notification stream: {e}"))?;

        let mut last_tray_push = Instant::now() - Duration::from_secs(5);

        while self.is_still_current(my_gen) {
            match tokio::time::timeout(Duration::from_secs(STALE_PACKET_SECS as u64), notif_stream.next()).await {
                Ok(Some(notif)) => {
                    if notif.uuid != HEART_RATE_MEASUREMENT_UUID {
                        continue;
                    }
                    let Some(parsed) = parse_heart_rate_measurement(&notif.value) else {
                        continue;
                    };

                    if parsed.sensor_contact_detected == Some(false) {
                        self.update_and_emit(app, |st| {
                            st.state = "connecting".to_string();
                            st.is_streaming = false;
                            st.live_bpm = None;
                            st.latest_rr_ms = None;
                            st.sensor_contact = Some(false);
                            st.device_name = Some(short_name.to_string());
                        });
                        on_live_tray_tick(None);
                        continue;
                    }

                    let now_ms = chrono::Utc::now().timestamp_millis();
                    self.update_and_emit(app, |st| {
                        st.state = "streaming".to_string();
                        st.is_listening = true;
                        st.is_streaming = true;
                        st.live_bpm = Some(parsed.bpm);
                        if let Some(rr) = parsed.latest_rr_interval_ms {
                            st.latest_rr_ms = Some(rr);
                        }
                        st.sensor_contact = parsed.sensor_contact_detected;
                        st.device_name = Some(short_name.to_string());
                        st.last_packet_epoch_ms = Some(now_ms);
                        st.error_message = None;
                        st.sample_seq = st.sample_seq.wrapping_add(1);
                        st.recent_series.push(parsed.bpm as f64);
                        if st.recent_series.len() > ROLLING_SERIES_LIMIT {
                            let excess = st.recent_series.len() - ROLLING_SERIES_LIMIT;
                            st.recent_series.drain(0..excess);
                        }
                    });

                    // Refresh Mac Menu Bar live BPM every 2 seconds (smooth without hammering NSStatusItem)
                    if last_tray_push.elapsed() >= Duration::from_secs(2) {
                        last_tray_push = Instant::now();
                        on_live_tray_tick(Some(parsed.bpm));
                    }
                }
                Ok(None) => {
                    return Err("BLE notification stream ended".to_string());
                }
                Err(_) => {
                    // >13s silence -> watch likely stopped HR broadcast; return to scanning cleanly
                    return Err("Heart rate broadcast paused".to_string());
                }
            }
        }

        let _ = peripheral.unsubscribe(&hr_char).await;
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_parse_8bit_hr_with_rr_intervals() {
        // flags=0x16 (8-bit BPM, contact detected=0x03<<1=0x06, RR present=0x10)
        // bpm=74, rr=862 (862 * 1000 / 1024 = 841.79 -> 842 ms)
        let pkt = [0x16u8, 74, 0x5E, 0x03];
        let parsed = parse_heart_rate_measurement(&pkt).expect("valid 8-bit packet");
        assert_eq!(parsed.bpm, 74);
        assert_eq!(parsed.sensor_contact_detected, Some(true));
        assert_eq!(parsed.latest_rr_interval_ms, Some(842));
    }

    #[test]
    fn test_parse_16bit_hr_with_energy_and_rr() {
        // flags=0x19 (16-bit=0x01, energy=0x08, rr=0x10), bpm=164 (0x00A4), energy=120, rr=410 (~400ms)
        let pkt = [0x19u8, 0xA4, 0x00, 0x78, 0x00, 0x9A, 0x01];
        let parsed = parse_heart_rate_measurement(&pkt).expect("valid 16-bit packet");
        assert_eq!(parsed.bpm, 164);
        assert_eq!(parsed.sensor_contact_detected, None);
        assert_eq!(parsed.latest_rr_interval_ms, Some(400));
    }

    #[test]
    fn test_parse_off_wrist_and_invalid_packets() {
        // flags=0x04 -> contact bits = 0x02 (supported, NOT detected)
        let off_wrist = [0x04u8, 68];
        let parsed = parse_heart_rate_measurement(&off_wrist).expect("parsed off-wrist");
        assert_eq!(parsed.sensor_contact_detected, Some(false));

        // Too short or out-of-range BPM
        assert_eq!(parse_heart_rate_measurement(&[0x00]), None);
        assert_eq!(parse_heart_rate_measurement(&[0x00, 10]), None);
        assert_eq!(parse_heart_rate_measurement(&[0x00, 255]), None);
    }

    #[test]
    fn test_shorten_ble_device_name() {
        assert_eq!(shorten_ble_device_name(Some("Forerunner 255 Music")), "FR255");
        assert_eq!(shorten_ble_device_name(Some("Forerunner 965")), "FR965");
        assert_eq!(shorten_ble_device_name(None), "Garmin BLE");
    }
}
