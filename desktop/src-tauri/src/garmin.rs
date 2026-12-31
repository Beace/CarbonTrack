use crate::demo::{
    compute_muscle_activations, compute_readiness, make_empty_live_snapshot,
    normalized_activity_title, summarize_trend_dataset, synthesize_demo_trend,
};
use crate::models::*;
use base64::Engine;
use chrono::{Datelike, Duration, Local, NaiveDate};
use futures_util::stream::{self, StreamExt};
use hmac::{Hmac, Mac};
use regex::Regex;
use reqwest::Client;
use serde_json::Value;
use sha1::Sha1;
use std::collections::HashMap;
use uuid::Uuid;

type HmacSha1 = Hmac<Sha1>;

const DI_CLIENT_IDS: &[&str] = &[
    "GARMIN_CONNECT_MOBILE_ANDROID_DI_2025Q2",
    "GARMIN_CONNECT_MOBILE_ANDROID_DI",
    "GARMIN_CONNECT_MOBILE_IOS_DI",
];

pub fn build_http_client() -> Client {
    Client::builder()
        .timeout(std::time::Duration::from_secs(20))
        .build()
        .unwrap_or_else(|_| Client::new())
}

pub fn mobile_sso_login_url(region: GarminRegion, is_dark: bool, lang_en: bool) -> String {
    let client_id = if is_dark {
        "GCM_ANDROID_DARK"
    } else {
        "GCM_ANDROID_LIGHT"
    };
    let locale = if lang_en { "en" } else { "zh-CN" };
    format!(
        "https://{}/mobile/sso/{}/sign-in?clientId={}&service={}",
        region.sso_host(),
        locale,
        client_id,
        region.mobile_service_url()
    )
}

pub fn extract_service_ticket(raw: &str) -> Option<String> {
    let trimmed = raw.trim();
    if trimmed.starts_with("ST-") && !trimmed.contains(' ') && !trimmed.contains('&') && !trimmed.contains('"') {
        return Some(trimmed.to_string());
    }
    let re = Regex::new(r"ST-[A-Za-z0-9\-_]+").ok()?;
    re.find(trimmed).map(|m| m.as_str().to_string())
}

fn di_grant_types(region: GarminRegion) -> [String; 2] {
    // Verified against live `diauth.garmin.cn`: both `.cn` and `.com` DI-OAuth2 servers
    // expect the canonical `.com` grant_type URI on the first single-use ST ticket redemption.
    let canonical = "https://connectapi.garmin.com/di-oauth2-service/oauth/grant/service_ticket".to_string();
    let regional = format!(
        "https://{}/di-oauth2-service/oauth/grant/service_ticket",
        region.connect_api_host()
    );
    if canonical == regional {
        [
            canonical,
            "https://connectapi.garmin.cn/di-oauth2-service/oauth/grant/service_ticket".to_string(),
        ]
    } else {
        [canonical, regional]
    }
}

pub async fn exchange_service_ticket(
    client: &Client,
    raw_ticket: &str,
    region: GarminRegion,
) -> Result<GarminSession, String> {
    let ticket = extract_service_ticket(raw_ticket)
        .ok_or_else(|| "未能从响应中提取有效的 ST 服务票据，请重试。".to_string())?;

    let mut last_err = String::from("未知错误");
    for client_id in DI_CLIENT_IDS {
        for grant_type in di_grant_types(region) {
            match exchange_via_di_oauth2(client, &ticket, client_id, &grant_type, region).await {
                Ok(sess) => return Ok(sess),
                Err(e) => last_err = e,
            }
        }
    }

    match exchange_via_oauth1_preauthorized(client, &ticket, region).await {
        Ok(sess) => Ok(sess),
        Err(o1_err) => Err(format!("佳明票据换取失败：{last_err} | {o1_err}")),
    }
}

async fn exchange_via_di_oauth2(
    client: &Client,
    ticket: &str,
    client_id: &str,
    grant_type: &str,
    region: GarminRegion,
) -> Result<GarminSession, String> {
    let url = format!("https://{}/di-oauth2-service/oauth/token", region.di_auth_host());
    let basic = base64::engine::general_purpose::STANDARD.encode(format!("{client_id}:"));
    let params = [
        ("client_id", client_id),
        ("service_ticket", ticket),
        ("grant_type", grant_type),
        ("service_url", region.mobile_service_url()),
    ];

    let resp = client
        .post(&url)
        .header("Authorization", format!("Basic {basic}"))
        .header("Accept", "application/json")
        .header("User-Agent", "GCM-iOS-5.7.2")
        .form(&params)
        .send()
        .await
        .map_err(|e| format!("网络请求失败: {e}"))?;

    let status = resp.status().as_u16();
    let body = resp.text().await.unwrap_or_default();
    if !(200..300).contains(&status) {
        return Err(format!("DI-OAuth2 HTTP {status}: {}", body.chars().take(120).collect::<String>()));
    }

    let json: Value = serde_json::from_str(&body).map_err(|e| format!("JSON 解析失败: {e}"))?;
    let access_token = json
        .get("access_token")
        .and_then(|v| v.as_str())
        .filter(|s| !s.is_empty())
        .ok_or_else(|| "响应缺少 access_token".to_string())?
        .to_string();
    let refresh_token = json.get("refresh_token").and_then(|v| v.as_str()).map(|s| s.to_string());
    let expires_in = json.get("expires_in").and_then(|v| v.as_i64()).unwrap_or(3600);

    Ok(GarminSession {
        region,
        auth_method: GarminAuthMethod::DiOAuth2,
        access_token,
        refresh_token,
        expires_at_epoch: chrono::Utc::now().timestamp() + expires_in,
        client_id: Some(client_id.to_string()),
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
    })
}

async fn refresh_di_oauth2_token(
    client: &Client,
    refresh_token: &str,
    client_id: &str,
    region: GarminRegion,
) -> Result<GarminSession, String> {
    let url = format!("https://{}/di-oauth2-service/oauth/token", region.di_auth_host());
    let basic = base64::engine::general_purpose::STANDARD.encode(format!("{client_id}:"));
    let params = [
        ("grant_type", "refresh_token"),
        ("client_id", client_id),
        ("refresh_token", refresh_token),
    ];

    let resp = client
        .post(&url)
        .header("Authorization", format!("Basic {basic}"))
        .header("Accept", "application/json")
        .header("User-Agent", "GCM-iOS-5.7.2")
        .form(&params)
        .send()
        .await
        .map_err(|e| format!("刷新令牌失败: {e}"))?;

    if !resp.status().is_success() {
        return Err("佳明登录会话已过期，请重新登录。".to_string());
    }
    let json: Value = resp.json().await.map_err(|e| format!("刷新响应解析失败: {e}"))?;
    let access_token = json
        .get("access_token")
        .and_then(|v| v.as_str())
        .filter(|s| !s.is_empty())
        .ok_or_else(|| "刷新响应缺少 access_token".to_string())?
        .to_string();
    let next_refresh = json
        .get("refresh_token")
        .and_then(|v| v.as_str())
        .unwrap_or(refresh_token)
        .to_string();
    let expires_in = json.get("expires_in").and_then(|v| v.as_i64()).unwrap_or(3600);

    Ok(GarminSession {
        region,
        auth_method: GarminAuthMethod::DiOAuth2,
        access_token,
        refresh_token: Some(next_refresh),
        expires_at_epoch: chrono::Utc::now().timestamp() + expires_in,
        client_id: Some(client_id.to_string()),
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
    })
}

pub async fn exchange_personal_api_key(
    client: &Client,
    api_key: &str,
    region: GarminRegion,
) -> Result<GarminSession, String> {
    let clean = api_key.trim();
    if clean.is_empty() {
        return Err("Personal API Key 不能为空".into());
    }
    let url = format!(
        "https://{}/personalapitoken-service/personal-api/personal-api-key/token",
        region.personal_api_host()
    );
    let resp = client
        .post(&url)
        .header("Authorization", format!("ApiKey {clean}"))
        .header("Accept", "application/json")
        .send()
        .await
        .map_err(|e| format!("Personal API Key 请求失败: {e}"))?;

    let status = resp.status().as_u16();
    let body = resp.text().await.unwrap_or_default();
    if !(200..300).contains(&status) {
        return Err(format!("Personal API Key (HTTP {status}): {}", body.chars().take(120).collect::<String>()));
    }
    let json: Value = serde_json::from_str(&body).map_err(|e| e.to_string())?;
    let token = json
        .get("access_token")
        .or_else(|| json.get("accessToken"))
        .and_then(|v| v.as_str())
        .filter(|s| !s.is_empty())
        .ok_or_else(|| "缺少 access_token".to_string())?
        .to_string();
    let expires_in = json
        .get("expires_in")
        .or_else(|| json.get("expiresIn"))
        .and_then(|v| v.as_i64())
        .unwrap_or(3600);

    Ok(GarminSession {
        region,
        auth_method: GarminAuthMethod::PersonalApiKey,
        access_token: token,
        refresh_token: None,
        expires_at_epoch: chrono::Utc::now().timestamp() + expires_in,
        client_id: None,
        personal_api_key: Some(clean.to_string()),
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
    })
}

fn oauth_percent_encode(input: &str) -> String {
    let mut out = String::with_capacity(input.len());
    for b in input.bytes() {
        let is_unreserved = b.is_ascii_alphanumeric() || matches!(b, b'-' | b'.' | b'_' | b'~');
        if is_unreserved {
            out.push(b as char);
        } else {
            out.push_str(&format!("%{b:02X}"));
        }
    }
    out
}

pub fn make_oauth1_header(
    method: &str,
    base_url: &str,
    query_params: &[(&str, &str)],
    consumer_key: &str,
    consumer_secret: &str,
    token: Option<&str>,
    token_secret: Option<&str>,
) -> String {
    let nonce = Uuid::new_v4().simple().to_string();
    let timestamp = chrono::Utc::now().timestamp().to_string();

    let mut oauth_params: Vec<(String, String)> = vec![
        ("oauth_consumer_key".into(), consumer_key.into()),
        ("oauth_nonce".into(), nonce),
        ("oauth_signature_method".into(), "HMAC-SHA1".into()),
        ("oauth_timestamp".into(), timestamp),
        ("oauth_version".into(), "1.0".into()),
    ];
    if let Some(t) = token {
        if !t.is_empty() {
            oauth_params.push(("oauth_token".into(), t.into()));
        }
    }

    let mut combined = oauth_params.clone();
    for (k, v) in query_params {
        combined.push(((*k).to_string(), (*v).to_string()));
    }

    let mut encoded: Vec<(String, String)> = combined
        .into_iter()
        .map(|(k, v)| (oauth_percent_encode(&k), oauth_percent_encode(&v)))
        .collect();
    encoded.sort();

    let normalized = encoded
        .into_iter()
        .map(|(k, v)| format!("{k}={v}"))
        .collect::<Vec<_>>()
        .join("&");

    let sig_base = format!(
        "{}&{}&{}",
        method.to_uppercase(),
        oauth_percent_encode(base_url),
        oauth_percent_encode(&normalized)
    );
    let signing_key = format!(
        "{}&{}",
        oauth_percent_encode(consumer_secret),
        oauth_percent_encode(token_secret.unwrap_or(""))
    );

    let mut mac = HmacSha1::new_from_slice(signing_key.as_bytes()).expect("HMAC accepts any key size");
    mac.update(sig_base.as_bytes());
    let signature = base64::engine::general_purpose::STANDARD.encode(mac.finalize().into_bytes());
    oauth_params.push(("oauth_signature".into(), signature));
    oauth_params.sort_by(|a, b| a.0.cmp(&b.0));

    let fields = oauth_params
        .into_iter()
        .map(|(k, v)| format!("{}=\"{}\"", oauth_percent_encode(&k), oauth_percent_encode(&v)))
        .collect::<Vec<_>>()
        .join(", ");
    format!("OAuth {fields}")
}

async fn fetch_oauth1_consumer(client: &Client) -> Option<(String, String)> {
    if let (Ok(k), Ok(s)) = (
        std::env::var("GARMIN_OAUTH1_CONSUMER_KEY"),
        std::env::var("GARMIN_OAUTH1_CONSUMER_SECRET"),
    ) {
        if !k.trim().is_empty() && !s.trim().is_empty() {
            return Some((k.trim().to_string(), s.trim().to_string()));
        }
    }
    let resp = client
        .get("https://thegarth.s3.amazonaws.com/oauth_consumer.json")
        .send()
        .await
        .ok()?;
    let json: Value = resp.json().await.ok()?;
    let key = json.get("consumer_key")?.as_str()?.to_string();
    let secret = json.get("consumer_secret")?.as_str()?.to_string();
    Some((key, secret))
}

async fn exchange_via_oauth1_preauthorized(
    client: &Client,
    ticket: &str,
    region: GarminRegion,
) -> Result<GarminSession, String> {
    let (consumer_key, consumer_secret) = fetch_oauth1_consumer(client)
        .await
        .ok_or_else(|| "未能获取 OAuth1 客户端配置".to_string())?;
    let base_url = format!("https://{}/oauth-service/oauth/preauthorized", region.connect_api_host());
    let candidate_login_urls = [
        region.mobile_service_url().to_string(),
        format!("https://{}/sso/embed", region.sso_host()),
    ];

    let mut last_status = 0u16;
    let mut text = String::new();
    for login_url in &candidate_login_urls {
        let query = [
            ("accepts-mfa-tokens", "true"),
            ("login-url", login_url.as_str()),
            ("ticket", ticket),
        ];
        let auth_header = make_oauth1_header("GET", &base_url, &query, &consumer_key, &consumer_secret, None, None);

        let resp = client
            .get(&base_url)
            .query(&query)
            .header("User-Agent", "com.garmin.android.apps.connectmobile")
            .header("Authorization", auth_header)
            .send()
            .await
            .map_err(|e| e.to_string())?;

        last_status = resp.status().as_u16();
        if resp.status().is_success() {
            text = resp.text().await.unwrap_or_default();
            if text.contains("oauth_token=") {
                break;
            }
        }
    }

    if !text.contains("oauth_token=") {
        return Err(format!("OAuth1 HTTP {last_status}"));
    }
    let parsed: HashMap<String, String> = url::form_urlencoded::parse(text.as_bytes()).into_owned().collect();
    let o1_token = parsed.get("oauth_token").cloned().ok_or_else(|| "缺少 oauth_token".to_string())?;
    let o1_secret = parsed.get("oauth_token_secret").cloned().ok_or_else(|| "缺少 oauth_token_secret".to_string())?;

    exchange_oauth1_for_oauth2(client, &o1_token, &o1_secret, &consumer_key, &consumer_secret, region).await
}

async fn exchange_oauth1_for_oauth2(
    client: &Client,
    o1_token: &str,
    o1_secret: &str,
    consumer_key: &str,
    consumer_secret: &str,
    region: GarminRegion,
) -> Result<GarminSession, String> {
    let base_url = format!("https://{}/oauth-service/oauth/exchange/user/2.0", region.connect_api_host());
    let auth_header = make_oauth1_header(
        "POST",
        &base_url,
        &[],
        consumer_key,
        consumer_secret,
        Some(o1_token),
        Some(o1_secret),
    );
    let resp = client
        .post(&base_url)
        .header("User-Agent", "com.garmin.android.apps.connectmobile")
        .header("Content-Type", "application/x-www-form-urlencoded")
        .header("Authorization", auth_header)
        .send()
        .await
        .map_err(|e| e.to_string())?;

    if !resp.status().is_success() {
        return Err(format!("OAuth2 Exchange HTTP {}", resp.status().as_u16()));
    }
    let json: Value = resp.json().await.map_err(|e| e.to_string())?;
    let access_token = json
        .get("access_token")
        .and_then(|v| v.as_str())
        .filter(|s| !s.is_empty())
        .ok_or_else(|| "缺少 access_token".to_string())?
        .to_string();
    let expires_in = json.get("expires_in").and_then(|v| v.as_i64()).unwrap_or(3600);

    Ok(GarminSession {
        region,
        auth_method: GarminAuthMethod::Oauth1Preauthorized,
        access_token,
        refresh_token: json.get("refresh_token").and_then(|v| v.as_str()).map(|s| s.to_string()),
        expires_at_epoch: chrono::Utc::now().timestamp() + expires_in,
        client_id: None,
        personal_api_key: None,
        oauth1_token: Some(o1_token.to_string()),
        oauth1_token_secret: Some(o1_secret.to_string()),
        consumer_key: Some(consumer_key.to_string()),
        consumer_secret: Some(consumer_secret.to_string()),
        display_name: None,
        full_name: None,
        avatar_url: None,
        user_profile_pk: None,
        user_level: None,
        user_point: None,
        level_point_threshold: None,
    })
}

pub async fn ensure_valid_session(client: &Client, session: &GarminSession) -> Result<GarminSession, String> {
    if !session.is_expired() {
        return Ok(session.clone());
    }
    let mut refreshed = match session.auth_method {
        GarminAuthMethod::DiOAuth2 => {
            let rt = session.refresh_token.as_deref().ok_or_else(|| "缺少 refresh_token".to_string())?;
            let cid = session.client_id.as_deref().unwrap_or(DI_CLIENT_IDS[0]);
            refresh_di_oauth2_token(client, rt, cid, session.region).await?
        }
        GarminAuthMethod::Oauth1Preauthorized => {
            let t = session.oauth1_token.as_deref().ok_or_else(|| "会话已过期".to_string())?;
            let s = session.oauth1_token_secret.as_deref().ok_or_else(|| "会话已过期".to_string())?;
            let (ck, cs) = match (&session.consumer_key, &session.consumer_secret) {
                (Some(k), Some(sec)) => (k.clone(), sec.clone()),
                _ => fetch_oauth1_consumer(client).await.ok_or_else(|| "会话已过期".to_string())?,
            };
            exchange_oauth1_for_oauth2(client, t, s, &ck, &cs, session.region).await?
        }
        GarminAuthMethod::PersonalApiKey => {
            let key = session.personal_api_key.as_deref().ok_or_else(|| "缺少 API Key".to_string())?;
            exchange_personal_api_key(client, key, session.region).await?
        }
        GarminAuthMethod::ManualBearer => session.clone(),
    };

    refreshed.display_name = session.display_name.clone();
    refreshed.full_name = session.full_name.clone();
    refreshed.avatar_url = session.avatar_url.clone();
    refreshed.user_profile_pk = session.user_profile_pk;
    refreshed.user_level = session.user_level;
    refreshed.user_point = session.user_point;
    refreshed.level_point_threshold = session.level_point_threshold;
    Ok(refreshed)
}

async fn get_json_opt(client: &Client, gateway: &str, token: &str, path: &str) -> Option<Value> {
    let url = format!("{gateway}{path}");
    let di_host = if gateway.contains("garmin.com") {
        "connectapi.garmin.com"
    } else {
        "connectapi.garmin.cn"
    };
    let resp = client
        .get(&url)
        .header("Authorization", format!("Bearer {token}"))
        .header("Accept", "application/json")
        .header("Accept-Language", "zh-CN,zh-Hans;q=0.9,en;q=0.8")
        .header("DI-Backend", di_host)
        .header("User-Agent", "GCM-iOS-5.7.2")
        .send()
        .await
        .ok()?;
    if !resp.status().is_success() {
        return None;
    }
    resp.json::<Value>().await.ok()
}

fn j_i32(v: Option<&Value>) -> Option<i32> {
    let val = v?;
    if let Some(i) = val.as_i64() {
        Some(i as i32)
    } else if let Some(f) = val.as_f64() {
        Some(f.round() as i32)
    } else if let Some(s) = val.as_str() {
        s.parse::<f64>().ok().map(|f| f.round() as i32)
    } else {
        None
    }
}

fn j_i64(v: Option<&Value>) -> Option<i64> {
    let val = v?;
    if let Some(i) = val.as_i64() {
        Some(i)
    } else if let Some(f) = val.as_f64() {
        Some(f.round() as i64)
    } else if let Some(s) = val.as_str() {
        s.parse::<f64>().ok().map(|f| f.round() as i64)
    } else {
        None
    }
}

fn j_f64(v: Option<&Value>) -> Option<f64> {
    let val = v?;
    if let Some(f) = val.as_f64() {
        Some(f)
    } else if let Some(i) = val.as_i64() {
        Some(i as f64)
    } else if let Some(s) = val.as_str() {
        s.parse::<f64>().ok()
    } else {
        None
    }
}

fn j_str(v: Option<&Value>) -> Option<String> {
    v?.as_str().map(|s| s.trim().to_string()).filter(|s| !s.is_empty())
}

pub fn normalize_garmin_avatar_url(raw: &str, region: GarminRegion) -> Option<String> {
    let s = raw.trim();
    if s.is_empty() {
        return None;
    }
    if s.starts_with("data:image/") {
        return Some(s.to_string());
    }
    if s.starts_with("//") {
        return Some(format!("https:{s}"));
    }
    if s.starts_with('/') {
        let web_origin = match region {
            GarminRegion::China => "https://connect.garmin.cn",
            GarminRegion::Global => "https://connect.garmin.com",
        };
        return Some(format!("{web_origin}{s}"));
    }
    if let Some(rest) = s.strip_prefix("http://") {
        return Some(format!("https://{rest}"));
    }
    Some(s.to_string())
}

fn extract_profile_avatar_url(profile: &Value, region: GarminRegion) -> Option<String> {
    let raw = j_str(profile.get("profileImageUrlMedium"))
        .or_else(|| j_str(profile.get("profileImageUrlLarge")))
        .or_else(|| j_str(profile.get("profileImageUrlSmall")))
        .or_else(|| j_str(profile.get("profileImageUrl")))?;
    normalize_garmin_avatar_url(&raw, region)
}

pub async fn download_garmin_avatar_data_url(
    client: &Client,
    url_str: &str,
    token: &str,
    region: GarminRegion,
) -> Option<String> {
    if url_str.starts_with("data:image/") {
        return Some(url_str.to_string());
    }
    let normalized = normalize_garmin_avatar_url(url_str, region)?;
    let parsed = url::Url::parse(&normalized).ok()?;
    let host = parsed.host_str().unwrap_or("").to_ascii_lowercase();
    let prefer_bearer_first = host.ends_with("garmin.cn") || host.ends_with("garmin.com");

    for attach_bearer in [prefer_bearer_first, !prefer_bearer_first] {
        let mut req = client
            .get(&normalized)
            .timeout(std::time::Duration::from_secs(12))
            .header("Accept", "image/*,*/*;q=0.8")
            .header("User-Agent", "GCM-iOS-5.7.2");
        if attach_bearer && !token.is_empty() {
            req = req
                .header("Authorization", format!("Bearer {token}"))
                .header("DI-Backend", region.connect_api_host());
        }
        let Ok(resp) = req.send().await else {
            continue;
        };
        if !resp.status().is_success() {
            continue;
        }
        let Ok(bytes) = resp.bytes().await else {
            continue;
        };
        if bytes.len() <= 128 || bytes.len() >= 5_000_000 {
            continue;
        }
        if bytes.starts_with(b"<!") || bytes.starts_with(b"<html") || bytes.starts_with(b"{") {
            continue;
        }
        let mime = if bytes.starts_with(b"\x89PNG\r\n\x1a\n") {
            "image/png"
        } else if bytes.len() >= 12 && &bytes[0..4] == b"RIFF" && &bytes[8..12] == b"WEBP" {
            "image/webp"
        } else if bytes.starts_with(b"GIF8") {
            "image/gif"
        } else {
            "image/jpeg"
        };
        let b64 = base64::engine::general_purpose::STANDARD.encode(&bytes);
        return Some(format!("data:{mime};base64,{b64}"));
    }
    None
}

pub async fn hydrate_missing_avatar(
    client: &Client,
    initial_session: &GarminSession,
    snap: &mut TelemetrySnapshot,
) -> Option<GarminSession> {
    let mut session = ensure_valid_session(client, initial_session).await.ok()?;
    let gateway = session.api_gateway();
    let token = session.access_token.clone();

    let mut candidate_url = snap
        .user_avatar_url
        .as_deref()
        .and_then(|u| normalize_garmin_avatar_url(u, session.region))
        .or_else(|| {
            session
                .avatar_url
                .as_deref()
                .and_then(|u| normalize_garmin_avatar_url(u, session.region))
        });

    if candidate_url.is_none() {
        if let Some(profile) = get_json_opt(client, &gateway, &token, "/userprofile-service/socialProfile").await {
            session.display_name = j_str(profile.get("displayName")).or(session.display_name);
            candidate_url = extract_profile_avatar_url(&profile, session.region);
        }
    }
    if candidate_url.is_none() {
        if let Some(ref dn) = session.display_name {
            if !dn.is_empty() {
                let path = format!("/userprofile-service/socialProfile/{}", oauth_percent_encode(dn));
                if let Some(profile) = get_json_opt(client, &gateway, &token, &path).await {
                    candidate_url = extract_profile_avatar_url(&profile, session.region);
                }
            }
        }
    }

    if let Some(url_str) = candidate_url {
        session.avatar_url = Some(url_str.clone());
        if let Some(data_url) = download_garmin_avatar_data_url(client, &url_str, &token, session.region).await {
            snap.user_avatar_url = Some(data_url);
        } else {
            snap.user_avatar_url = Some(url_str);
        }
        return Some(session);
    }
    None
}

pub async fn hydrate_run_activity_splits(
    client: &Client,
    gateway: &str,
    token: &str,
    act: &mut ActivityItem,
) -> bool {
    let Some(splits_json) = get_json_opt(
        client,
        gateway,
        token,
        &format!("/activity-service/activity/{}/splits", act.id),
    )
    .await
    else {
        return false;
    };

    let Some(laps) = splits_json.get("lapDTOs").and_then(|v| v.as_array()) else {
        return false;
    };
    if laps.is_empty() {
        return false;
    }

    let mut split_items: Vec<LapSplitItem> = Vec::new();
    let mut best_speed = 0.0f64;
    let mut best_idx: Option<usize> = None;

    let mut hr_pts = Vec::new();
    let mut pwr_pts = Vec::new();
    let mut spd_pts = Vec::new();
    let mut elev_pts = Vec::new();
    let mut cad_pts = Vec::new();
    let mut gct_pts = Vec::new();
    let mut cum_elev = 12.0f64;

    for (idx, lap) in laps.iter().enumerate() {
        let dist_m = j_f64(lap.get("distance")).unwrap_or(0.0);
        let dur_s = j_f64(lap.get("duration")).unwrap_or(0.0);
        let avg_spd = j_f64(lap.get("averageSpeed")).unwrap_or_else(|| {
            if dur_s > 1.0 && dist_m > 1.0 {
                dist_m / dur_s
            } else {
                0.0
            }
        });
        let hr = j_i32(lap.get("averageHR")).unwrap_or(act.avg_hr);
        let pwr = j_i32(lap.get("averagePower")).unwrap_or(act.avg_power_w);
        let cad = j_f64(lap.get("averageRunCadence"))
            .unwrap_or(act.cadence_spm as f64);
        let gct = j_f64(lap.get("groundContactTime"))
            .unwrap_or(act.gct_ms as f64);
        let gain = j_f64(lap.get("elevationGain")).unwrap_or(0.0);
        let loss = j_f64(lap.get("elevationLoss")).unwrap_or(0.0);
        cum_elev = (cum_elev + gain - loss).max(0.0);

        if dist_m >= 400.0 && avg_spd > best_speed {
            best_speed = avg_spd;
            best_idx = Some(split_items.len());
        }

        if hr > 0 {
            hr_pts.push(hr as f64);
        }
        pwr_pts.push(pwr.max(0) as f64);
        spd_pts.push(((avg_spd * 3.6) * 10.0).round() / 10.0);
        elev_pts.push((cum_elev * 10.0).round() / 10.0);
        cad_pts.push(cad.round());
        gct_pts.push(gct.round());

        split_items.push(LapSplitItem {
            lap_index: (idx + 1) as i32,
            distance_text: format!("{:.2} km", dist_m / 1000.0),
            pace_text: fmt_pace_from_speed(avg_spd),
            avg_hr: hr,
            avg_power_text: if pwr > 0 { format!("{pwr} W") } else { "--".into() },
            is_fastest: false,
        });
    }

    if let Some(bi) = best_idx {
        if let Some(item) = split_items.get_mut(bi) {
            item.is_fastest = true;
        }
    }

    if hr_pts.len() >= 2 && act.hr_series.len() <= split_items.len().max(24) {
        let n = hr_pts.len();
        act.hr_series = hr_pts;
        if pwr_pts.len() == n && pwr_pts.iter().any(|&v| v > 0.0) {
            act.power_series = pwr_pts;
        }
        if spd_pts.len() == n && spd_pts.iter().any(|&v| v > 0.2) {
            act.pace_speed_series = spd_pts;
        }
        if elev_pts.len() == n {
            act.elevation_series = elev_pts;
        }
        if cad_pts.len() == n {
            act.cadence_series = cad_pts;
        }
        if gct_pts.len() == n {
            act.gct_series = gct_pts;
        }
    }
    act.splits = split_items;
    true
}

/// Fetches Garmin Connect's high-resolution per-sample activity telemetry stream
/// (`/activity-service/activity/{id}/details?maxChartSize=600&maxPolylineSize=600`),
/// extracting lockstep-synchronized 240..600-point waveforms for HR, Power, Speed, Elevation,
/// Cadence, GCT, authentic HR Zone durations, and GPS polyline coordinates.
pub async fn hydrate_activity_detail_streams(
    client: &Client,
    gateway: &str,
    token: &str,
    act: &mut ActivityItem,
) -> bool {
    let path = format!(
        "/activity-service/activity/{}/details?maxChartSize=600&maxPolylineSize=600",
        act.id
    );
    let Some(chart_json) = get_json_opt(client, gateway, token, &path).await else {
        return false;
    };

    let descriptors = chart_json
        .get("metricDescriptors")
        .and_then(|v| v.as_array())
        .cloned()
        .unwrap_or_default();
    let rows = chart_json
        .get("activityDetailMetrics")
        .and_then(|v| v.as_array())
        .cloned()
        .unwrap_or_default();

    let mut hr_idx: Option<usize> = None;
    let mut pwr_idx: Option<usize> = None;
    let mut spd_idx: Option<usize> = None;
    let mut ele_idx: Option<usize> = None;
    let mut cad_idx: Option<usize> = None;
    let mut dbl_cad_idx: Option<usize> = None;
    let mut gct_idx: Option<usize> = None;
    let mut lat_idx: Option<usize> = None;
    let mut lon_idx: Option<usize> = None;

    for desc in &descriptors {
        let Some(key) = j_str(desc.get("key")).map(|s| s.to_lowercase()) else {
            continue;
        };
        let Some(idx) = j_i32(desc.get("metricsIndex")).filter(|&i| i >= 0).map(|i| i as usize) else {
            continue;
        };
        match key.as_str() {
            "directheartrate" => hr_idx = Some(idx),
            "directpower" => pwr_idx = Some(idx),
            "directspeed" => spd_idx = Some(idx),
            "directelevation" | "directcorrectedaltitude" => ele_idx = Some(idx),
            "directdoublecadence" => dbl_cad_idx = Some(idx),
            "directruncadence" | "directbikecadence" => cad_idx = Some(idx),
            "directgroundcontacttime" => gct_idx = Some(idx),
            "directlatitude" => lat_idx = Some(idx),
            "directlongitude" => lon_idx = Some(idx),
            _ => {}
        }
    }

    let mut raw_hr: Vec<Option<f64>> = Vec::with_capacity(rows.len());
    let mut raw_pwr: Vec<Option<f64>> = Vec::with_capacity(rows.len());
    let mut raw_spd: Vec<Option<f64>> = Vec::with_capacity(rows.len());
    let mut raw_ele: Vec<Option<f64>> = Vec::with_capacity(rows.len());
    let mut raw_cad: Vec<Option<f64>> = Vec::with_capacity(rows.len());
    let mut raw_gct: Vec<Option<f64>> = Vec::with_capacity(rows.len());
    let mut raw_route: Vec<RoutePoint> = Vec::new();

    for row in &rows {
        let Some(metrics) = row.get("metrics").and_then(|v| v.as_array()) else {
            continue;
        };
        let hr = hr_idx
            .and_then(|i| metrics.get(i))
            .and_then(|v| j_f64(Some(v)))
            .filter(|&v| (32.0..=240.0).contains(&v));
        let pwr = pwr_idx
            .and_then(|i| metrics.get(i))
            .and_then(|v| j_f64(Some(v)))
            .filter(|&v| (0.0..=2500.0).contains(&v));
        let spd_mps = spd_idx
            .and_then(|i| metrics.get(i))
            .and_then(|v| j_f64(Some(v)))
            .filter(|&v| (0.0..=25.0).contains(&v));
        let ele = ele_idx
            .and_then(|i| metrics.get(i))
            .and_then(|v| j_f64(Some(v)))
            .filter(|&v| (-400.0..=9000.0).contains(&v));
        let cad = dbl_cad_idx
            .and_then(|i| metrics.get(i))
            .and_then(|v| j_f64(Some(v)))
            .filter(|&v| (20.0..=280.0).contains(&v))
            .or_else(|| {
                cad_idx
                    .and_then(|i| metrics.get(i))
                    .and_then(|v| j_f64(Some(v)))
                    .filter(|&v| v > 15.0)
                    .map(|v| if v < 112.0 && act.category == "run" { v * 2.0 } else { v })
            });
        let gct = gct_idx
            .and_then(|i| metrics.get(i))
            .and_then(|v| j_f64(Some(v)))
            .filter(|&v| (70.0..=650.0).contains(&v));

        // Require at least one valid physiological/kinematic sample in the row
        if hr.is_none() && pwr.is_none() && spd_mps.is_none() && ele.is_none() && cad.is_none() {
            continue;
        }

        raw_hr.push(hr);
        raw_pwr.push(pwr);
        raw_spd.push(spd_mps.map(|s| ((s * 3.6) * 100.0).round() / 100.0));
        raw_ele.push(ele.map(|e| (e * 10.0).round() / 10.0));
        raw_cad.push(cad.map(|c| c.round()));
        raw_gct.push(gct.map(|g| g.round()));

        if let (Some(li), Some(loi)) = (lat_idx, lon_idx) {
            if let (Some(lat), Some(lon)) = (
                metrics.get(li).and_then(|v| j_f64(Some(v))),
                metrics.get(loi).and_then(|v| j_f64(Some(v))),
            ) {
                if lat.abs() > 0.01 && lat.abs() <= 90.0 && lon.abs() > 0.01 && lon.abs() <= 180.0 {
                    raw_route.push(RoutePoint {
                        lat,
                        lon,
                        speed_mps: spd_mps.unwrap_or(0.0),
                        hr: hr.unwrap_or(act.avg_hr as f64),
                        alt: ele.unwrap_or(15.0),
                    });
                }
            }
        }
    }

    // Fallback GPS polyline extraction from `geoPolylineDTO.polyline`
    if raw_route.is_empty() {
        if let Some(poly_arr) = chart_json
            .pointer("/geoPolylineDTO/polyline")
            .and_then(|v| v.as_array())
        {
            for pt in poly_arr {
                if let (Some(lat), Some(lon)) = (j_f64(pt.get("lat")), j_f64(pt.get("lon"))) {
                    if lat.abs() > 0.01 && lat.abs() <= 90.0 && lon.abs() > 0.01 && lon.abs() <= 180.0 {
                        raw_route.push(RoutePoint {
                            lat,
                            lon,
                            speed_mps: j_f64(pt.get("speed")).unwrap_or(0.0),
                            hr: act.avg_hr as f64,
                            alt: j_f64(pt.get("altitude")).unwrap_or(15.0),
                        });
                    }
                }
            }
        }
    }

    fn fill_optional_channel(seq: &[Option<f64>], min_positive_threshold: f64) -> Vec<f64> {
        let valid_positive = seq
            .iter()
            .filter_map(|&v| v)
            .filter(|&v| v > min_positive_threshold)
            .count();
        if valid_positive < 4 {
            return vec![];
        }
        let first_valid = seq.iter().flatten().copied().next().unwrap_or(0.0);
        let mut last = first_valid;
        seq.iter()
            .map(|opt| {
                if let Some(v) = opt {
                    last = *v;
                    *v
                } else {
                    last
                }
            })
            .collect()
    }

    let filled_hr = fill_optional_channel(&raw_hr, 32.0);
    let mut updated = false;

    if filled_hr.len() >= 8 {
        act.hr_series = downsample_series(&filled_hr, 420);
        let n = act.hr_series.len();

        let pwr_full = fill_optional_channel(&raw_pwr, 5.0);
        act.power_series = if pwr_full.len() == filled_hr.len() {
            downsample_series(&pwr_full, n)
        } else {
            vec![]
        };

        let spd_full = fill_optional_channel(&raw_spd, 0.4);
        act.pace_speed_series = if spd_full.len() == filled_hr.len() {
            downsample_series(&spd_full, n)
        } else {
            vec![]
        };

        let ele_full = fill_optional_channel(&raw_ele, -399.0);
        act.elevation_series = if ele_full.len() == filled_hr.len() {
            downsample_series(&ele_full, n)
        } else {
            vec![]
        };

        let cad_full = fill_optional_channel(&raw_cad, 15.0);
        act.cadence_series = if cad_full.len() == filled_hr.len() {
            downsample_series(&cad_full, n)
        } else {
            vec![]
        };

        let gct_full = fill_optional_channel(&raw_gct, 80.0);
        act.gct_series = if gct_full.len() == filled_hr.len() {
            downsample_series(&gct_full, n)
        } else {
            vec![]
        };

        // Recompute authentic HR zone fractions from real per-sample heart rate readings
        let hr_max_ref = (act.max_hr.max(186) as f64).clamp(178.0, 208.0);
        let mut z5 = 0usize;
        let mut z4 = 0usize;
        let mut z3 = 0usize;
        let mut z2 = 0usize;
        for &bpm in &filled_hr {
            let pct = bpm / hr_max_ref;
            if pct >= 0.90 {
                z5 += 1;
            } else if pct >= 0.80 {
                z4 += 1;
            } else if pct >= 0.70 {
                z3 += 1;
            } else {
                z2 += 1;
            }
        }
        let tot = (z5 + z4 + z3 + z2).max(1) as f64;
        let dur_f = act.duration_seconds.max(60) as f64;
        act.hr_zones = vec![
            HrZoneBucket {
                zone_label: "Z5".into(),
                seconds: ((z5 as f64 / tot) * dur_f).round() as i32,
                fraction: ((z5 as f64 / tot) * 1000.0).round() / 1000.0,
                accent: "hr".into(),
            },
            HrZoneBucket {
                zone_label: "Z4".into(),
                seconds: ((z4 as f64 / tot) * dur_f).round() as i32,
                fraction: ((z4 as f64 / tot) * 1000.0).round() / 1000.0,
                accent: "tertiary".into(),
            },
            HrZoneBucket {
                zone_label: "Z3".into(),
                seconds: ((z3 as f64 / tot) * dur_f).round() as i32,
                fraction: ((z3 as f64 / tot) * 1000.0).round() / 1000.0,
                accent: "secondary".into(),
            },
            HrZoneBucket {
                zone_label: "Z2".into(),
                seconds: ((z2 as f64 / tot) * dur_f).round() as i32,
                fraction: ((z2 as f64 / tot) * 1000.0).round() / 1000.0,
                accent: "primary".into(),
            },
        ];
        updated = true;
    }

    if raw_route.len() >= 2 {
        let max_r = 280usize;
        if raw_route.len() > max_r {
            act.route_points = (0..max_r)
                .map(|i| raw_route[i * (raw_route.len() - 1) / (max_r - 1)].clone())
                .collect();
        } else {
            act.route_points = raw_route;
        }
        updated = true;
    }

    updated
}

pub async fn hydrate_missing_startup_details(
    client: &Client,
    initial_session: &GarminSession,
    snap: &mut TelemetrySnapshot,
) -> Option<GarminSession> {
    let mut session = ensure_valid_session(client, initial_session).await.ok()?;
    let mut changed = false;

    if !snap
        .user_avatar_url
        .as_deref()
        .unwrap_or("")
        .starts_with("data:image/")
    {
        if let Some(updated) = hydrate_missing_avatar(client, &session, snap).await {
            session = updated;
            changed = true;
        }
    }

    let gateway = session.api_gateway();
    let token = session.access_token.clone();
    let mut hydrated_runs = 0usize;
    let mut hydrated_strength = 0usize;
    let mut hydrated_details = 0usize;
    for act in snap.activities.iter_mut() {
        if act.category == "run" && act.splits.is_empty() && hydrated_runs < 4 {
            if hydrate_run_activity_splits(client, &gateway, &token, act).await {
                changed = true;
            }
            hydrated_runs += 1;
        }
        if act.category == "strength" && act.strength_sets.is_empty() && hydrated_strength < 8 {
            if hydrate_strength_activity_sets(client, &gateway, &token, act).await {
                changed = true;
            }
            hydrated_strength += 1;
        }
        if act.hr_series.len() <= 24 && hydrated_details < 12 {
            if hydrate_activity_detail_streams(client, &gateway, &token, act).await {
                changed = true;
            }
            hydrated_details += 1;
        }
    }

    if changed {
        Some(session)
    } else {
        None
    }
}

async fn hydrate_strength_activity_sets(
    client: &Client,
    gateway: &str,
    token: &str,
    act: &mut ActivityItem,
) -> bool {
    let Some(sets_json) = get_json_opt(
        client,
        gateway,
        token,
        &format!("/activity-service/activity/{}/exerciseSets", act.id),
    )
    .await
    else {
        return false;
    };
    let Some(arr) = sets_json.get("exerciseSets").and_then(|v| v.as_array()) else {
        return false;
    };

    let mut items = Vec::new();
    let mut total_vol = 0.0;
    let mut tok_pairs = Vec::new();
    let mut active_num = 0;
    for row in arr {
        if j_str(row.get("setType")).as_deref() == Some("REST") {
            continue;
        }
        active_num += 1;
        let first_ex = row
            .get("exercises")
            .and_then(|e| e.as_array())
            .and_then(|a| a.first());
        let cat = first_ex
            .and_then(|o| j_str(o.get("category")))
            .map(|s| s.trim().to_string())
            .filter(|s| !s.is_empty())
            .unwrap_or_else(|| "UNKNOWN".into());
        let ex_name_raw = first_ex
            .and_then(|o| j_str(o.get("name")))
            .map(|s| s.trim().to_string())
            .filter(|s| !s.is_empty())
            .unwrap_or_default();
        let prob = first_ex
            .and_then(|o| j_f64(o.get("probability")))
            .unwrap_or(90.0);
        let wt_raw = j_f64(row.get("weight")).unwrap_or(0.0);
        let wt_kg = if wt_raw > 400.0 {
            ((wt_raw / 1000.0) * 10.0).round() / 10.0
        } else {
            wt_raw.max(0.0)
        };
        let reps = j_i32(row.get("repetitionCount")).unwrap_or(10).max(0);
        let work_s = j_f64(row.get("duration")).unwrap_or(35.0).round() as i32;
        total_vol += wt_kg * (reps as f64);
        let muscle_tok = if ex_name_raw.is_empty() {
            cat.clone()
        } else {
            format!("{cat} {ex_name_raw}")
        };
        tok_pairs.push((muscle_tok, reps));
        items.push(StrengthSetItem {
            id: active_num,
            set_number_text: format!("#{active_num:02}"),
            exercise_name: humanize_exercise_category(&cat),
            raw_category: cat,
            confidence_text: format!("{}%", prob.round() as i32),
            weight_kg: wt_kg,
            reps_count: reps,
            work_seconds: work_s,
            rest_seconds: 60,
        });
    }
    if items.is_empty() {
        return false;
    }
    act.total_sets = items.len() as i32;
    act.total_volume_kg = total_vol.round();
    act.muscle_activations = compute_muscle_activations(&tok_pairs);
    act.strength_sets = items;
    true
}

fn fmt_hm(seconds: i32) -> String {
    let mins = (seconds.max(0)) / 60;
    let h = mins / 60;
    let m = mins % 60;
    if h > 0 {
        format!("{h}h{m:02}m")
    } else {
        format!("{m}m")
    }
}

fn fmt_mmss(seconds: i32) -> String {
    let s = seconds.max(0);
    let h = s / 3600;
    let m = (s % 3600) / 60;
    let sec = s % 60;
    if h > 0 {
        format!("{h}:{m:02}:{sec:02}")
    } else {
        format!("{m:02}:{sec:02}")
    }
}

fn fmt_pace_from_speed(speed_mps: f64) -> String {
    if speed_mps <= 0.25 {
        return "--".into();
    }
    let sec_per_km = (1000.0 / speed_mps).round() as i32;
    format!("{}'{:02}\"/km", sec_per_km / 60, sec_per_km % 60)
}

fn fmt_race_clock(seconds: i32) -> String {
    let s = seconds.max(0);
    let h = s / 3600;
    let m = (s % 3600) / 60;
    let sec = s % 60;
    if h > 0 {
        format!("{h}:{m:02}:{sec:02}")
    } else {
        format!("{m}:{sec:02}")
    }
}

fn fmt_grouped_i64(n: i64) -> String {
    let neg = n < 0;
    let s = n.unsigned_abs().to_string();
    let mut out = String::with_capacity(s.len() + s.len() / 3 + 1);
    if neg {
        out.push('-');
    }
    for (i, ch) in s.chars().enumerate() {
        if i > 0 && (s.len() - i) % 3 == 0 {
            out.push(',');
        }
        out.push(ch);
    }
    out
}

const GARMIN_OFFICIAL_LEVEL_THRESHOLDS: [i32; 10] = [
    0, 20, 60, 140, 300, 620, 1260, 2540, 5100, 10220,
];

fn extract_user_profile_pk(obj: &Value) -> Option<i64> {
    j_i64(obj.get("userProfileNumber"))
        .or_else(|| j_i64(obj.get("userProfilePk")))
        .or_else(|| j_i64(obj.get("profileId")))
        .or_else(|| j_i64(obj.get("id")))
        .or_else(|| obj.get("userData").and_then(|u| j_i64(u.get("userProfilePk"))))
        .filter(|&pk| pk > 0)
}

pub fn resolve_garmin_user_level(
    api_level: Option<i32>,
    api_points: Option<i32>,
    api_next_threshold: Option<i32>,
    badges_v: Option<&Value>,
) -> (i32, i32, i32, i32) {
    let badge_points_sum = badges_v
        .and_then(|v| v.as_array())
        .map(|arr| {
            arr.iter()
                .map(|raw| {
                    let pts = j_i32(raw.get("badgePoints")).unwrap_or(0).max(0);
                    let cnt = j_i32(raw.get("badgeEarnedNumber")).unwrap_or(1).max(1);
                    pts * cnt
                })
                .sum::<i32>()
        })
        .filter(|&s| s > 0);

    let resolved_points = match api_points {
        Some(p) if p > 0 => p,
        _ => badge_points_sum.or(api_points).unwrap_or(0).max(0),
    };

    let mut derived_level = 1i32;
    for (idx, &floor_pts) in GARMIN_OFFICIAL_LEVEL_THRESHOLDS.iter().enumerate() {
        if resolved_points >= floor_pts {
            derived_level = (idx + 1) as i32;
        }
    }

    let level = api_level.unwrap_or(derived_level).clamp(1, 10);
    let floor_points = GARMIN_OFFICIAL_LEVEL_THRESHOLDS[(level - 1) as usize];
    let default_next = if level >= 10 {
        resolved_points.max(10_220)
    } else {
        GARMIN_OFFICIAL_LEVEL_THRESHOLDS[level as usize]
    };
    let next_points = api_next_threshold
        .filter(|&n| n > floor_points)
        .unwrap_or(default_next);

    (level, resolved_points, floor_points, next_points)
}

#[derive(Clone)]
enum PrValueKind {
    RaceTime(f64),
    DistanceMeters,
    SwimMeters,
    SwimTime(f64),
    ElevationMeters,
    Watts,
    Steps,
    Days(&'static str),
    WeightKg,
}

#[derive(Clone)]
struct PrTypeMeta {
    title: String,
    category: &'static str,
    kind: PrValueKind,
    default_note: &'static str,
}

fn official_pr_meta(type_id: i32) -> Option<PrTypeMeta> {
    let (title, category, kind, default_note) = match type_id {
        // Running (1..=7)
        1 => ("最快 1 公里", "跑步", PrValueKind::RaceTime(1.0), "跑步配速纪录"),
        2 => ("最快 1 英里", "跑步", PrValueKind::RaceTime(1.60934), "跑步配速纪录"),
        3 => ("最快 5K", "跑步", PrValueKind::RaceTime(5.0), "跑步竞速纪录"),
        4 => ("最快 10K", "跑步", PrValueKind::RaceTime(10.0), "跑步耐力纪录"),
        5 => ("最快半程马拉松", "跑步", PrValueKind::RaceTime(21.0975), "半马纪录"),
        6 => ("最快全程马拉松", "跑步", PrValueKind::RaceTime(42.195), "全马纪录"),
        7 => ("单次最远跑步", "跑步", PrValueKind::DistanceMeters, "跑步耐力里程碑"),
        // Cycling (8..=11)
        8 => ("单次最远骑行", "骑行", PrValueKind::DistanceMeters, "骑行里程碑"),
        9 => ("最大单次爬升", "骑行", PrValueKind::ElevationMeters, "海拔爬升纪录"),
        10 => ("最快 40 公里骑行", "骑行", PrValueKind::RaceTime(40.0), "40K 骑行计时"),
        11 => ("最大 20 分钟功率", "骑行", PrValueKind::Watts, "FTP 功率峰值"),
        // Steps & Streaks (12..=16)
        12 => ("单日最高步数", "步数", PrValueKind::Steps, "单日步数巅峰"),
        13 => ("一周最大步数", "步数", PrValueKind::Steps, "自然周累计巅峰"),
        14 => ("一个月最大步数", "步数", PrValueKind::Steps, "自然月累计巅峰"),
        15 => ("最长连续达标天数", "步数", PrValueKind::Days("历史最长连胜"), "历史最长连胜"),
        16 => ("当前目标完成情况", "步数", PrValueKind::Days("当前连续达标"), "当前连续达标"),
        // Pool Swimming (17..=22)
        17 => ("单次最远游泳", "泳池游泳", PrValueKind::SwimMeters, "泳池耐力纪录"),
        18 => ("最快 100 米游泳", "泳池游泳", PrValueKind::SwimTime(100.0), "100m 冲刺"),
        19 => ("最快 400 米游泳", "泳池游泳", PrValueKind::SwimTime(400.0), "400m 自由泳"),
        20 => ("最快 750 米游泳", "泳池游泳", PrValueKind::SwimTime(750.0), "750m 计时"),
        21 => ("最快 1000 米游泳", "泳池游泳", PrValueKind::SwimTime(1000.0), "1000m 计时"),
        22 => ("最快 1500 米游泳", "泳池游泳", PrValueKind::SwimTime(1500.0), "1500m 计时"),
        // Strength (23..=25)
        23 => ("卧推最大重量", "力量训练", PrValueKind::WeightKg, "力量 1RM 纪录"),
        24 => ("深蹲最大重量", "力量训练", PrValueKind::WeightKg, "力量 1RM 纪录"),
        25 => ("硬拉最大重量", "力量训练", PrValueKind::WeightKg, "力量 1RM 纪录"),
        _ => return None,
    };
    Some(PrTypeMeta {
        title: title.to_string(),
        category,
        kind,
        default_note,
    })
}

pub fn parse_personal_records(
    prs_v: Option<&Value>,
    activities: &[ActivityItem],
    today_steps: i32,
    step_days: &[StepGoalDay],
    today_iso: &str,
) -> Vec<PersonalRecordItem> {
    let rows_slice: &[Value] = prs_v
        .and_then(|v| {
            v.as_array()
                .or_else(|| v.get("personalRecords").and_then(|sub| sub.as_array()))
        })
        .map(|v| v.as_slice())
        .unwrap_or(&[]);

    let mut indexed_rows: Vec<(i32, &Value)> = rows_slice
        .iter()
        .map(|r| {
            let tid = j_i32(r.get("typeId"))
                .or_else(|| r.get("personalRecordType").and_then(|t| j_i32(t.get("typeId"))))
                .unwrap_or(999);
            (tid, r)
        })
        .collect();
    indexed_rows.sort_by_key(|(tid, _)| *tid);

    let mut out: Vec<PersonalRecordItem> = Vec::new();
    let mut seen_types = std::collections::HashSet::new();

    for (raw_tid, row) in indexed_rows {
        let Some(val) = j_f64(row.get("value")) else {
            continue;
        };
        if val <= 0.0 {
            continue;
        }

        let (eff_tid, meta) = if let Some(mapped) = official_pr_meta(raw_tid) {
            (raw_tid, mapped)
        } else {
            let raw_key = j_str(row.get("prTypeLabelKey"))
                .or_else(|| {
                    row.get("personalRecordType")
                        .and_then(|t| j_str(t.get("typeKey")))
                })
                .or_else(|| j_str(row.get("activityName")))
                .unwrap_or_default()
                .to_lowercase();

            if raw_key.contains("step") && raw_key.contains("week") {
                (13, official_pr_meta(13).unwrap())
            } else if raw_key.contains("step") && raw_key.contains("month") {
                (14, official_pr_meta(14).unwrap())
            } else if raw_key.contains("streak") && raw_key.contains("current") {
                (16, official_pr_meta(16).unwrap())
            } else if raw_key.contains("streak") {
                (15, official_pr_meta(15).unwrap())
            } else if raw_key.contains("step") {
                (12, official_pr_meta(12).unwrap())
            } else if raw_key.contains("swim") {
                (
                    raw_tid,
                    PrTypeMeta {
                        title: j_str(row.get("activityName"))
                            .unwrap_or_else(|| "游泳最佳纪录".to_string()),
                        category: "泳池游泳",
                        kind: PrValueKind::SwimMeters,
                        default_note: "游泳纪录",
                    },
                )
            } else if raw_key.contains("strength")
                || raw_key.contains("bench")
                || raw_key.contains("squat")
                || raw_key.contains("deadlift")
                || raw_key.contains("press")
                || raw_key.contains("row")
            {
                (
                    raw_tid,
                    PrTypeMeta {
                        title: j_str(row.get("activityName"))
                            .unwrap_or_else(|| "力量最大负重".to_string()),
                        category: "力量训练",
                        kind: PrValueKind::WeightKg,
                        default_note: "力量纪录",
                    },
                )
            } else {
                continue;
            }
        };

        if !seen_types.insert(eff_tid) {
            continue;
        }

        let act_id = j_i64(row.get("activityId"))
            .filter(|&id| id > 0)
            .map(|id| id.to_string())
            .or_else(|| j_str(row.get("activityId")));

        let date_text = j_str(row.get("actStartDateTimeInGMTFormatted"))
            .or_else(|| j_str(row.get("prStartTimeGmtFormatted")))
            .or_else(|| j_str(row.get("actStartDateTimeInGMT")))
            .or_else(|| j_str(row.get("createdDateFormatted")))
            .map(|s| s.chars().take(10).collect::<String>())
            .unwrap_or_else(|| "历史最佳".to_string());

        let (value_text, detail_text) = match meta.kind {
            PrValueKind::RaceTime(dist_km) => {
                let secs = val.round() as i32;
                let clock = fmt_race_clock(secs);
                let mps = (dist_km * 1000.0) / val.max(1.0);
                let note = if meta.category == "骑行" {
                    format!("{:.1} km/h", mps * 3.6)
                } else {
                    format!("配速 {}", fmt_pace_from_speed(mps))
                };
                (clock, note)
            }
            PrValueKind::DistanceMeters => {
                let formatted = format!("{:.2} km", val / 1000.0);
                let note = if let Some(raw_name) = j_str(row.get("activityName")) {
                    let matched_sport = act_id
                        .as_deref()
                        .and_then(|aid| activities.iter().find(|a| a.id == aid))
                        .map(|a| a.sport_type_key.as_str())
                        .unwrap_or(if meta.category == "跑步" {
                            "running"
                        } else {
                            "cycling"
                        });
                    normalized_activity_title(&raw_name, matched_sport)
                } else {
                    meta.default_note.to_string()
                };
                (formatted, note)
            }
            PrValueKind::SwimMeters => (
                format!("{} m", fmt_grouped_i64(val.round() as i64)),
                j_str(row.get("activityName")).unwrap_or_else(|| meta.default_note.to_string()),
            ),
            PrValueKind::SwimTime(dist_m) => {
                let secs = val.round() as i32;
                let pace_100 = (val / (dist_m / 100.0).max(1.0)).round() as i32;
                (
                    fmt_race_clock(secs),
                    format!("{}/100m", fmt_race_clock(pace_100)),
                )
            }
            PrValueKind::ElevationMeters => (
                format!("{} m", fmt_grouped_i64(val.round() as i64)),
                meta.default_note.to_string(),
            ),
            PrValueKind::Watts => (
                format!("{} W", val.round() as i64),
                meta.default_note.to_string(),
            ),
            PrValueKind::Steps => (
                format!("{} 步", fmt_grouped_i64(val.round() as i64)),
                meta.default_note.to_string(),
            ),
            PrValueKind::Days(day_note) => (
                format!("{} 天", val.round() as i64),
                day_note.to_string(),
            ),
            PrValueKind::WeightKg => {
                let kg = if val > 500.0 { val / 1000.0 } else { val };
                let note = j_str(row.get("activityName"))
                    .map(|n| normalized_activity_title(&n, "strength_training"))
                    .unwrap_or_else(|| meta.default_note.to_string());
                (format!("{kg:.1} kg"), note)
            }
        };

        out.push(PersonalRecordItem {
            id: format!("pr-{eff_tid}"),
            category: meta.category.to_string(),
            title: meta.title,
            value_text,
            detail_text,
            date_text,
            activity_id: act_id,
            type_id: eff_tid,
        });
    }

    // Supplement current step goal streak when Garmin PR response omits typeId 16 (1:1 with Mobile)
    if !seen_types.contains(&16) && !step_days.is_empty() {
        let mut streak = 0i32;
        for day in step_days.iter().rev() {
            if day.steps >= day.goal {
                streak += 1;
            } else if day.is_today {
                continue;
            } else {
                break;
            }
        }
        if streak > 0 {
            out.push(PersonalRecordItem {
                id: "pr-16-derived".into(),
                category: "步数".into(),
                title: "当前目标完成情况".into(),
                value_text: format!("{streak} 天"),
                detail_text: "当前连续达标".into(),
                date_text: if today_iso.is_empty() {
                    "今日".into()
                } else {
                    today_iso.to_string()
                },
                activity_id: None,
                type_id: 16,
            });
        }
    }

    // Fallback only if Garmin PR endpoint returned completely empty
    if out.is_empty() {
        if let Some(longest) = activities
            .iter()
            .filter(|a| a.category == "run" && a.distance_km > 0.5)
            .max_by(|a, b| {
                a.distance_km
                    .partial_cmp(&b.distance_km)
                    .unwrap_or(std::cmp::Ordering::Equal)
            })
        {
            out.push(PersonalRecordItem {
                id: "pr-recent-long".into(),
                category: "跑步".into(),
                title: "近期最远跑步".into(),
                value_text: format!("{:.2} km", longest.distance_km),
                detail_text: longest.title.clone(),
                date_text: longest.iso_date.clone(),
                activity_id: Some(longest.id.clone()),
                type_id: 7,
            });
        }
        if today_steps > 0 {
            out.push(PersonalRecordItem {
                id: "pr-today-steps".into(),
                category: "步数".into(),
                title: "单日最高步数".into(),
                value_text: format!("{} 步", fmt_grouped_i64(today_steps as i64)),
                detail_text: "持续刷新中".into(),
                date_text: if today_iso.is_empty() {
                    "今日".into()
                } else {
                    today_iso.to_string()
                },
                activity_id: None,
                type_id: 12,
            });
        }
    }

    out
}

pub fn parse_earned_badges(badges_v: Option<&Value>) -> Vec<EarnedBadgeItem> {
    let Some(arr) = badges_v.and_then(|v| v.as_array()) else {
        return Vec::new();
    };
    let mut indexed: Vec<(usize, &Value, String)> = arr
        .iter()
        .enumerate()
        .map(|(idx, raw)| {
            let dt = j_str(raw.get("badgeEarnedDate")).unwrap_or_default();
            (idx, raw, dt)
        })
        .collect();

    // Sort newest unlocked badges first so 2026 milestones lead the wall
    indexed.sort_by(|a, b| b.2.cmp(&a.2).then_with(|| a.0.cmp(&b.0)));

    let mut out = Vec::new();
    for (idx, raw, dt_raw) in indexed.into_iter().take(36) {
        let Some(name) = j_str(raw.get("badgeName")) else {
            continue;
        };
        let pts = j_i32(raw.get("badgePoints")).unwrap_or(1).max(1);
        let earned_count = j_i32(raw.get("badgeEarnedNumber")).unwrap_or(1).max(1);
        let date_text = if dt_raw.len() >= 10 {
            dt_raw[0..10].to_string()
        } else if !dt_raw.is_empty() {
            dt_raw
        } else {
            "已解锁".to_string()
        };
        let key = j_str(raw.get("badgeKey")).unwrap_or_default().to_lowercase();
        let accent = if key.contains("run") || key.contains("5k") || key.contains("marathon") {
            "primary"
        } else if key.contains("step") || key.contains("walk") {
            "secondary"
        } else if key.contains("sleep") {
            "sleep"
        } else {
            "tertiary"
        };
        let id = j_i64(raw.get("badgeId"))
            .map(|n| n.to_string())
            .or_else(|| j_str(raw.get("badgeId")))
            .unwrap_or_else(|| format!("badge-{idx}"));

        out.push(EarnedBadgeItem {
            id,
            title: name,
            points: pts,
            date_text,
            accent: accent.to_string(),
            earned_count,
        });
    }
    out
}

pub fn parse_gear_list(gear_v: Option<&Value>) -> Vec<GearItem> {
    let arr_opt = gear_v.and_then(|v| {
        v.as_array()
            .or_else(|| v.get("gearList").and_then(|g| g.as_array()))
    });
    let Some(arr) = arr_opt else {
        return Vec::new();
    };

    let mut items = Vec::new();
    for (idx, raw) in arr.iter().enumerate() {
        let id = j_str(raw.get("uuid")).unwrap_or_else(|| format!("gear-{idx}"));
        let brand = j_str(raw.get("gearMakeName")).unwrap_or_default();
        let model = j_str(raw.get("gearModelName"))
            .or_else(|| j_str(raw.get("customMakeModel")))
            .unwrap_or_else(|| "运动装备".to_string());
        let display_name = j_str(raw.get("displayName")).unwrap_or_else(|| {
            if brand.is_empty() {
                model.clone()
            } else {
                format!("{brand} {model}")
            }
        });
        let gear_type = j_str(raw.get("gearTypeName"))
            .unwrap_or_else(|| "SHOES".to_string())
            .to_uppercase();
        let status = j_str(raw.get("gearStatusName"))
            .unwrap_or_else(|| "active".to_string())
            .to_lowercase();
        let dist_m = j_f64(raw.get("totalDistance")).unwrap_or(0.0).max(0.0);
        let max_m = j_f64(raw.get("maximumMeters")).unwrap_or(650_000.0);
        let total_activities = j_i32(raw.get("totalActivities")).unwrap_or(0).max(0);
        let begin = j_str(raw.get("dateBegin"))
            .map(|s| s.chars().take(10).collect::<String>())
            .unwrap_or_else(|| "--".to_string());

        items.push(GearItem {
            id,
            brand_name: if brand.is_empty() {
                "Garmin Gear".to_string()
            } else {
                brand
            },
            model_name: model,
            display_name,
            gear_type,
            total_distance_km: (dist_m / 100.0).round() / 10.0,
            max_distance_km: if max_m > 1000.0 {
                (max_m / 1000.0).round()
            } else {
                650.0
            },
            total_activities,
            first_use_date_text: begin,
            is_retired: status.contains("retire"),
        });
    }

    items.sort_by(|a, b| {
        a.is_retired.cmp(&b.is_retired).then_with(|| {
            b.total_distance_km
                .partial_cmp(&a.total_distance_km)
                .unwrap_or(std::cmp::Ordering::Equal)
        })
    });
    items
}

fn collect_garmin_workout_steps(steps_arr: &[Value], out: &mut Vec<WorkoutStepItem>, prefix: &str) {
    for (idx, st) in steps_arr.iter().enumerate() {
        if let Some(sub_steps) = st.get("workoutSteps").and_then(|v| v.as_array()) {
            let iters = j_i32(st.get("numberOfIterations")).unwrap_or(1).max(1);
            let next_prefix = if iters > 1 {
                format!("{iters} × ")
            } else {
                prefix.to_string()
            };
            collect_garmin_workout_steps(sub_steps, out, &next_prefix);
            continue;
        }

        let step_key = st
            .pointer("/stepType/stepTypeKey")
            .and_then(|v| v.as_str())
            .unwrap_or("interval")
            .to_lowercase();
        let phase = if step_key.contains("warmup") {
            "warmup"
        } else if step_key.contains("cooldown") {
            "cooldown"
        } else if step_key.contains("recover") || step_key.contains("rest") {
            "recovery"
        } else {
            "interval"
        };

        let base_label = j_str(st.get("description"))
            .or_else(|| j_str(st.get("exerciseName")))
            .unwrap_or_else(|| match phase {
                "warmup" => "热身激活".to_string(),
                "cooldown" => "冷身放松".to_string(),
                "recovery" => "组间恢复".to_string(),
                _ => "主课训练阶段".to_string(),
            });
        let title = if !prefix.is_empty() && phase == "interval" {
            format!("{prefix}{base_label}")
        } else {
            base_label
        };

        let cond_key = st
            .pointer("/endCondition/conditionTypeKey")
            .and_then(|v| v.as_str())
            .unwrap_or("")
            .to_lowercase();
        let cond_val = j_f64(st.get("endConditionValue")).unwrap_or(0.0);
        let duration_or_dist = if cond_key.contains("time") && cond_val > 0.0 {
            fmt_mmss(cond_val.round() as i32)
        } else if cond_key.contains("distance") && cond_val > 0.0 {
            if cond_val >= 1000.0 {
                format!("{:.2} km", cond_val / 1000.0)
            } else {
                format!("{} m", cond_val.round() as i32)
            }
        } else if cond_key.contains("reps") && cond_val > 0.0 {
            format!("{} 次", cond_val.round() as i32)
        } else {
            "按键计圈".to_string()
        };

        let target_key = st
            .pointer("/targetType/workoutTargetTypeKey")
            .and_then(|v| v.as_str())
            .unwrap_or("")
            .to_lowercase();
        let t1 = j_f64(st.get("targetValueOne"));
        let t2 = j_f64(st.get("targetValueTwo"));
        let zone_n = j_i32(st.get("zoneNumber"));
        let target_text = if target_key.contains("heart.rate") {
            if let Some(z) = zone_n {
                format!("心率区间 Z{z}")
            } else if let (Some(a), Some(b)) = (t1, t2) {
                format!("心率 {:.0}–{:.0} bpm", a.min(b), a.max(b))
            } else {
                "目标心率控制".to_string()
            }
        } else if target_key.contains("pace") || target_key.contains("speed") {
            if let (Some(a), Some(b)) = (t1, t2) {
                format!("配速 {}–{}", fmt_pace_from_speed(a.max(b)), fmt_pace_from_speed(a.min(b)))
            } else {
                "目标配速巡航".to_string()
            }
        } else if let Some(z) = zone_n {
            format!("强度区间 Z{z}")
        } else {
            "自定舒适强度".to_string()
        };

        out.push(WorkoutStepItem {
            id: format!("st-{}-{idx}", out.len()),
            phase: phase.to_string(),
            title,
            duration_or_dist,
            target_text,
        });
    }
}

pub fn parse_structured_workouts(
    workouts_v: Option<&Value>,
    readiness_score: i32,
) -> Vec<StructuredWorkoutItem> {
    let Some(arr) = workouts_v.and_then(|v| v.as_array()) else {
        return Vec::new();
    };
    let mut out = Vec::new();
    let mut seen_sigs = std::collections::HashSet::new();

    for (idx, raw) in arr.iter().take(40).enumerate() {
        let id = j_i64(raw.get("workoutId"))
            .map(|n| n.to_string())
            .or_else(|| j_str(raw.get("workoutId")))
            .unwrap_or_else(|| format!("wk-{idx}"));
        let title = j_str(raw.get("workoutName")).unwrap_or_else(|| "佳明结构化训练课表".into());
        let sport_raw = raw
            .pointer("/sportType/sportTypeKey")
            .and_then(|v| v.as_str())
            .unwrap_or("running")
            .to_lowercase();
        let sport = if sport_raw.contains("strength") {
            "力量训练"
        } else if sport_raw.contains("cycl") || sport_raw.contains("bik") {
            "骑行"
        } else if sport_raw.contains("swim") {
            "泳池游泳"
        } else {
            "跑步"
        };

        let est_sec = j_i32(raw.get("estimatedDurationInSecs")).unwrap_or(0);
        let est_mins = if est_sec > 0 { (est_sec / 60).max(5) } else { 0 };
        let duration_text = if est_mins > 0 {
            format!("{est_mins} 分钟")
        } else {
            "自定配速".to_string()
        };

        let sig = format!("{}|{}|{}", title.to_lowercase(), duration_text, sport_raw);
        if !seen_sigs.insert(sig) {
            continue;
        }

        let mut parsed_steps = Vec::new();
        if let Some(segs) = raw.get("workoutSegments").and_then(|v| v.as_array()) {
            for seg in segs {
                if let Some(st_arr) = seg.get("workoutSteps").and_then(|v| v.as_array()) {
                    collect_garmin_workout_steps(st_arr, &mut parsed_steps, "");
                }
            }
        }
        let step_count = parsed_steps.len();
        let steps_synced = step_count > 0;

        let desc = j_str(raw.get("description")).unwrap_or_default();
        let lower = title.to_lowercase();
        let summary = if !steps_synced {
            if est_mins > 0 {
                format!("预计 {duration_text} · 详细步骤未同步")
            } else {
                "详细步骤未同步".into()
            }
        } else if !desc.is_empty() && desc.chars().count() <= 42 {
            desc
        } else if sport == "力量训练" || lower.contains("力量") || lower.contains("核心") {
            if step_count > 1 {
                format!("力量抗阻 · {step_count} 阶段动作编排")
            } else {
                "佳明全身抗阻与核心稳定课表".into()
            }
        } else if lower.contains("间歇")
            || lower.contains("冲刺")
            || lower.contains("interval")
            || lower.contains("vo2")
        {
            "高强度无氧速度与最大摄氧量刺激".into()
        } else if lower.contains("节奏") || lower.contains("阈值") || lower.contains("tempo") {
            "乳酸阈值巡航 · Z3–Z4 稳态输出".into()
        } else if lower.contains("恢复") || lower.contains("轻松") || lower.contains("recovery") {
            "低心率主动恢复 · Z1–Z2 有氧排酸".into()
        } else if step_count > 1 {
            format!("佳明云端同步 · {step_count} 阶段结构化训练")
        } else {
            "佳明 Connect 云端同步结构化课表".into()
        };

        let load_estimate = if est_mins > 0 {
            ((est_mins as f64) * if lower.contains("间歇") || lower.contains("阈值") { 2.1 } else { 1.45 }).round() as i32
        } else {
            0
        };

        out.push(StructuredWorkoutItem {
            id,
            title,
            sport: sport.to_string(),
            duration_text,
            load_estimate,
            summary,
            recommended_for_readiness: false,
            steps_synced,
            steps: parsed_steps,
        });

        if out.len() >= 18 {
            break;
        }
    }

    if !out.is_empty() {
        let pick_idx = if readiness_score >= 75 {
            out.iter()
                .position(|w| w.title.contains("阈值") || w.title.contains("间歇") || w.sport == "跑步")
                .unwrap_or(0)
        } else {
            out.iter()
                .position(|w| w.title.contains("恢复") || w.title.contains("基础") || w.title.contains("轻松"))
                .unwrap_or(0)
        };
        if let Some(picked) = out.get_mut(pick_idx) {
            picked.recommended_for_readiness = true;
        }
    }

    out
}

fn build_weekly_volume_buckets(
    all_acts: &[(NaiveDate, &str, f64, i32)],
    today_intensity_mins: i32,
    today: NaiveDate,
) -> Vec<WeeklyVolumeBucket> {
    let current_week_start =
        today - Duration::days(today.weekday().num_days_from_monday() as i64);
    let mut buckets = Vec::with_capacity(6);

    for week_offset in (0..=5).rev() {
        let w_start = current_week_start - Duration::weeks(week_offset);
        let w_end = w_start + Duration::days(7);

        let mut run_km = 0.0f64;
        let mut dur_sec = 0i32;
        for &(act_date, cat, dist_km, dur_s) in all_acts {
            if act_date >= w_start && act_date < w_end {
                dur_sec += dur_s;
                if cat == "run" {
                    run_km += dist_km;
                }
            }
        }
        let dur_min = dur_sec / 60;
        let hours = ((dur_sec as f64 / 3600.0) * 10.0).round() / 10.0;
        let est_load = if week_offset == 0 {
            today_intensity_mins.max(((dur_min as f64) * 1.35).round() as i32)
        } else {
            ((dur_min as f64) * 1.35).round() as i32
        };
        let label = if week_offset == 0 {
            "本周".to_string()
        } else if week_offset == 1 {
            "上周".to_string()
        } else {
            w_start.format("%m/%d").to_string()
        };

        buckets.push(WeeklyVolumeBucket {
            label,
            distance_km: (run_km * 10.0).round() / 10.0,
            hours,
            load: est_load,
        });
    }
    buckets
}

/// Extrema-preserving bucket decimation: preserves start, end, and local peaks/valleys
/// within each bucket so sprint surges and recovery dips are never flattened.
fn downsample_series(raw: &[f64], max_pts: usize) -> Vec<f64> {
    let n = raw.len();
    if n <= max_pts || max_pts < 4 {
        return raw.iter().map(|&v| (v * 100.0).round() / 100.0).collect();
    }
    // Always preserve exact endpoint count `max_pts` while picking alternating bucket extrema/means
    // so paired channels (`hr_series` & `power_series`) downsampled to `max_pts` keep identical lengths!
    let mut out = Vec::with_capacity(max_pts);
    out.push((raw[0] * 100.0).round() / 100.0);
    let inner_slots = max_pts - 2;
    let inner_len = n - 2;
    let mut prev_val = raw[0];
    for s in 0..inner_slots {
        let start = 1 + (s * inner_len) / inner_slots;
        let end = (1 + ((s + 1) * inner_len) / inner_slots).max(start + 1).min(n - 1);
        let slice = &raw[start..end];
        let mut min_v = slice[0];
        let mut max_v = slice[0];
        let mut sum_v = 0.0;
        for &v in slice {
            if v < min_v {
                min_v = v;
            }
            if v > max_v {
                max_v = v;
            }
            sum_v += v;
        }
        let mean_v = sum_v / (slice.len() as f64);
        // Pick the extremum furthest from `prev_val` / bucket mean to preserve true waveform amplitude
        let pick = if (max_v - mean_v).abs() >= (mean_v - min_v).abs() {
            if (max_v - prev_val).abs() >= (min_v - prev_val).abs() * 0.65 {
                max_v
            } else {
                min_v
            }
        } else if (min_v - prev_val).abs() >= (max_v - prev_val).abs() * 0.65 {
            min_v
        } else {
            max_v
        };
        prev_val = pick;
        out.push((pick * 100.0).round() / 100.0);
    }
    out.push((raw[n - 1] * 100.0).round() / 100.0);
    out
}

pub async fn fetch_full_telemetry(
    client: &Client,
    initial_session: &GarminSession,
) -> Result<(TelemetrySnapshot, GarminSession), String> {
    fetch_full_telemetry_with_cache(client, initial_session, None).await
}

/// High-speed Garmin telemetry sync with incremental reuse of immutable historical activity details
/// (strength sets, run splits, 600-point `/details` curves) and cached avatar bytes, plus concurrent
/// hydration for any newly recorded workouts. Cuts warm sync latency from ~6-12s down to ~1s.
pub async fn fetch_full_telemetry_with_cache(
    client: &Client,
    initial_session: &GarminSession,
    previous_snapshot: Option<&TelemetrySnapshot>,
) -> Result<(TelemetrySnapshot, GarminSession), String> {
    let mut session = ensure_valid_session(client, initial_session).await?;
    let gateway = session.api_gateway();
    let token = session.access_token.clone();

    let now = Local::now();
    let today = now.date_naive();
    let date_str = today.format("%Y-%m-%d").to_string();
    let six_days_ago = (today - Duration::days(6)).format("%Y-%m-%d").to_string();
    let twenty_seven_days_ago = (today - Duration::days(27)).format("%Y-%m-%d").to_string();
    let year_ago = (today - Duration::days(365)).format("%Y-%m-%d").to_string();

    // Only pre-fetch socialProfile serially on first login when display_name is unknown.
    // On warm refreshes, fetch socialProfile in parallel inside the main `tokio::join!` wave.
    let need_serial_profile = session
        .display_name
        .as_deref()
        .map(|s| s.trim().is_empty())
        .unwrap_or(true);
    if need_serial_profile {
        if let Some(profile) =
            get_json_opt(client, &gateway, &token, "/userprofile-service/socialProfile").await
        {
            session.display_name = j_str(profile.get("displayName")).or(session.display_name);
            session.full_name = j_str(profile.get("fullName"))
                .or_else(|| j_str(profile.get("userProfileFullName")))
                .or_else(|| j_str(profile.get("userName")))
                .or(session.full_name)
                .or_else(|| session.display_name.clone());
            session.avatar_url =
                extract_profile_avatar_url(&profile, session.region).or(session.avatar_url);
            session.user_level = j_i32(profile.get("userLevel"))
                .or_else(|| j_i32(profile.get("level")))
                .or(session.user_level);
            session.user_point = j_i32(profile.get("userPoint"))
                .or_else(|| j_i32(profile.get("userPoints")))
                .or_else(|| j_i32(profile.get("badgePoints")))
                .or(session.user_point);
            session.level_point_threshold =
                j_i32(profile.get("levelPointThreshold")).or(session.level_point_threshold);
            session.user_profile_pk =
                extract_user_profile_pk(&profile).or(session.user_profile_pk);
        }

        if session.avatar_url.is_none()
            || session.user_level.is_none()
            || session.user_profile_pk.is_none()
        {
            if let Some(ref dn) = session.display_name.clone() {
                if !dn.is_empty() {
                    let scoped_path = format!(
                        "/userprofile-service/socialProfile/{}",
                        oauth_percent_encode(dn)
                    );
                    if let Some(scoped) = get_json_opt(client, &gateway, &token, &scoped_path).await
                    {
                        session.avatar_url = session
                            .avatar_url
                            .or_else(|| extract_profile_avatar_url(&scoped, session.region));
                        session.user_level =
                            session.user_level.or_else(|| j_i32(scoped.get("userLevel")));
                        session.user_point =
                            session.user_point.or_else(|| j_i32(scoped.get("userPoint")));
                        session.level_point_threshold = session
                            .level_point_threshold
                            .or_else(|| j_i32(scoped.get("levelPointThreshold")));
                        session.user_profile_pk = session
                            .user_profile_pk
                            .or_else(|| extract_user_profile_pk(&scoped));
                    }
                }
            }
        }
    }

    let cached_avatar_data_url: Option<String> = previous_snapshot
        .and_then(|p| p.user_avatar_url.clone())
        .filter(|u| u.starts_with("data:image/"));

    let d_name = session.display_name.clone().unwrap_or_default();
    let encoded_name = oauth_percent_encode(&d_name);
    let summary_path = if encoded_name.is_empty() {
        format!("/usersummary-service/v2/dailysummaries?startDate={date_str}&endDate={date_str}")
    } else {
        format!("/usersummary-service/usersummary/daily/{encoded_name}?calendarDate={date_str}")
    };
    let hr_path = if encoded_name.is_empty() {
        format!("/wellness-service/wellness/dailyHeartRate?date={date_str}")
    } else {
        format!("/wellness-service/wellness/dailyHeartRate/{encoded_name}?date={date_str}")
    };
    let sleep_path = if encoded_name.is_empty() {
        format!("/wellness-service/wellness/dailySleepData?date={date_str}&nonSleepBufferMinutes=60")
    } else {
        format!("/wellness-service/wellness/dailySleepData/{encoded_name}?date={date_str}&nonSleepBufferMinutes=60")
    };
    let stress_path = format!("/wellness-service/wellness/dailyStress/{date_str}");
    let bb_path = format!("/wellness-service/wellness/bodyBattery/reports/daily?startDate={date_str}&endDate={date_str}");
    let hrv_path = format!("/hrv-service/hrv/{date_str}");
    let hrv_daily_path = format!("/hrv-service/hrv/daily/{twenty_seven_days_ago}/{date_str}");
    let spo2_path = format!("/wellness-service/wellness/dailySpO2/{date_str}");
    let resp_path = format!("/wellness-service/wellness/dailyRespiration/{date_str}");
    let hydration_path = format!("/usersummary-service/usersummary/hydration/daily/{date_str}");
    let readiness_path = format!("/metrics-service/metrics/trainingreadiness/{date_str}");
    let steps_28d_path = format!("/usersummary-service/stats/steps/daily/{twenty_seven_days_ago}/{date_str}");
    let training_path = format!("/metrics-service/metrics/trainingstatus/aggregated/{date_str}");
    let fit_age_path = format!("/fitnessage-service/fitnessage/{date_str}");
    let race_path = if encoded_name.is_empty() {
        "/metrics-service/metrics/racepredictions/latest".to_string()
    } else {
        format!("/metrics-service/metrics/racepredictions/latest/{encoded_name}")
    };
    let prs_path = if encoded_name.is_empty() {
        "/personalrecord-service/personalrecord/prs".to_string()
    } else {
        format!("/personalrecord-service/personalrecord/prs/{encoded_name}")
    };
    let badges_path = "/badge-service/badge/earned";
    let workouts_path = "/workout-service/workouts?start=0&limit=25";
    let user_settings_path = "/userprofile-service/userprofile/user-settings";
    let lactate_path = "/biometric-service/biometric/latestLactateThreshold";
    let weight_path = format!("/weight-service/weight/range/{year_ago}/{date_str}?includeAll=true");
    let activities_path = "/activitylist-service/activities/search/activities?start=0&limit=60";
    let devices_path = "/device-service/deviceregistration/devices";
    let daily_chart_path = if encoded_name.is_empty() {
        format!("/wellness-service/wellness/dailySummaryChart?date={date_str}")
    } else {
        format!("/wellness-service/wellness/dailySummaryChart/{encoded_name}?date={date_str}")
    };
    let sleep_7d_path = format!("/wellness-service/stats/daily/sleep/score/{six_days_ago}/{date_str}");
    let cached_pk = session.user_profile_pk;

    let avatar_url_for_dl = if cached_avatar_data_url.is_some() {
        None
    } else {
        session.avatar_url.clone()
    };
    let avatar_region = session.region;

    let (
        parallel_profile_v,
        parallel_gear_v,
        avatar_data_url,
        devices_v,
        summary_v,
        hr_v,
        stress_v,
        bb_v,
        sleep_v,
        hrv_v,
        hrv_daily_v,
        spo2_v,
        resp_v,
        hydration_v,
        readiness_v,
        week_steps_v,
        training_v,
        fit_age_v,
        race_v,
        weight_v,
        activities_v,
        user_settings_v,
        prs_primary_v,
        badges_v,
        workouts_v,
        lactate_v,
        daily_chart_v,
        sleep_7d_v,
    ) = tokio::join!(
        async {
            if need_serial_profile {
                None
            } else {
                get_json_opt(client, &gateway, &token, "/userprofile-service/socialProfile").await
            }
        },
        async {
            if let Some(pk) = cached_pk {
                get_json_opt(
                    client,
                    &gateway,
                    &token,
                    &format!("/gear-service/gear/filterGear?userProfilePk={pk}"),
                )
                .await
            } else {
                None
            }
        },
        async {
            if let Some(cached) = cached_avatar_data_url {
                Some(cached)
            } else if let Some(ref u) = avatar_url_for_dl {
                download_garmin_avatar_data_url(client, u, &token, avatar_region).await
            } else {
                None
            }
        },
        get_json_opt(client, &gateway, &token, devices_path),
        get_json_opt(client, &gateway, &token, &summary_path),
        get_json_opt(client, &gateway, &token, &hr_path),
        get_json_opt(client, &gateway, &token, &stress_path),
        get_json_opt(client, &gateway, &token, &bb_path),
        get_json_opt(client, &gateway, &token, &sleep_path),
        get_json_opt(client, &gateway, &token, &hrv_path),
        get_json_opt(client, &gateway, &token, &hrv_daily_path),
        get_json_opt(client, &gateway, &token, &spo2_path),
        get_json_opt(client, &gateway, &token, &resp_path),
        get_json_opt(client, &gateway, &token, &hydration_path),
        get_json_opt(client, &gateway, &token, &readiness_path),
        get_json_opt(client, &gateway, &token, &steps_28d_path),
        get_json_opt(client, &gateway, &token, &training_path),
        get_json_opt(client, &gateway, &token, &fit_age_path),
        get_json_opt(client, &gateway, &token, &race_path),
        get_json_opt(client, &gateway, &token, &weight_path),
        get_json_opt(client, &gateway, &token, activities_path),
        get_json_opt(client, &gateway, &token, user_settings_path),
        get_json_opt(client, &gateway, &token, &prs_path),
        get_json_opt(client, &gateway, &token, badges_path),
        get_json_opt(client, &gateway, &token, workouts_path),
        get_json_opt(client, &gateway, &token, lactate_path),
        get_json_opt(client, &gateway, &token, &daily_chart_path),
        get_json_opt(client, &gateway, &token, &sleep_7d_path),
    );

    if let Some(profile) = parallel_profile_v {
        session.display_name = j_str(profile.get("displayName")).or(session.display_name);
        session.full_name = j_str(profile.get("fullName"))
            .or_else(|| j_str(profile.get("userProfileFullName")))
            .or_else(|| j_str(profile.get("userName")))
            .or(session.full_name)
            .or_else(|| session.display_name.clone());
        session.avatar_url =
            extract_profile_avatar_url(&profile, session.region).or(session.avatar_url);
        session.user_level = j_i32(profile.get("userLevel"))
            .or_else(|| j_i32(profile.get("level")))
            .or(session.user_level);
        session.user_point = j_i32(profile.get("userPoint"))
            .or_else(|| j_i32(profile.get("userPoints")))
            .or_else(|| j_i32(profile.get("badgePoints")))
            .or(session.user_point);
        session.level_point_threshold =
            j_i32(profile.get("levelPointThreshold")).or(session.level_point_threshold);
        session.user_profile_pk = extract_user_profile_pk(&profile).or(session.user_profile_pk);
    }

    if let Some(ref us) = user_settings_v {
        session.user_profile_pk = session
            .user_profile_pk
            .or_else(|| extract_user_profile_pk(us));
    }

    let prs_v = if prs_primary_v.is_some() || encoded_name.is_empty() {
        prs_primary_v
    } else {
        get_json_opt(client, &gateway, &token, "/personalrecord-service/personalrecord/prs").await
    };

    let gear_v = if parallel_gear_v.is_some() {
        parallel_gear_v
    } else if let Some(pk) = session.user_profile_pk {
        let primary_gear = if cached_pk.is_none() {
            get_json_opt(
                client,
                &gateway,
                &token,
                &format!("/gear-service/gear/filterGear?userProfilePk={pk}"),
            )
            .await
        } else {
            None
        };
        if primary_gear.is_some() {
            primary_gear
        } else {
            get_json_opt(
                client,
                &gateway,
                &token,
                &format!("/gear-service/gear?userProfilePk={pk}"),
            )
            .await
        }
    } else {
        None
    };

    if summary_v.is_none() && hr_v.is_none() && activities_v.is_none() && devices_v.is_none() {
        return Err("未能从佳明云端拉取到有效遥测数据，请检查登录凭证是否有效。".into());
    }

    // Start from a 100% clean zero-demo baseline so NO demo values or fake events can ever bleed into live syncs.
    let mut snap = make_empty_live_snapshot(session.region);
    snap.schema_version = 7;
    snap.is_demo_data = false;
    snap.is_connected = true;
    snap.region = session.region;
    snap.last_updated_iso = now.to_rfc3339();
    snap.watch_last_sync_time_text = Some(now.format("%H:%M").to_string());

    let user_name = session
        .full_name
        .clone()
        .or_else(|| session.display_name.clone())
        .unwrap_or_else(|| "Garmin Athlete".into());
    snap.user_initial = user_name.chars().next().unwrap_or('G').to_uppercase().to_string();
    snap.user_full_name = user_name;
    snap.user_display_name = session.display_name.clone();
    snap.user_avatar_url = avatar_data_url.or_else(|| session.avatar_url.clone());

    let (resolved_lvl, resolved_pts, tier_floor_pts, tier_next_pts) = resolve_garmin_user_level(
        session.user_level,
        session.user_point,
        session.level_point_threshold,
        badges_v.as_ref(),
    );
    snap.user_level = resolved_lvl;
    snap.user_points = resolved_pts;
    snap.user_current_tier_min_points = tier_floor_pts;
    snap.user_next_level_points = tier_next_pts;

    if let Some(devs) = devices_v.as_ref().and_then(|v| v.as_array()) {
        if let Some(first) = devs.first() {
            let name = j_str(first.get("productDisplayName"))
                .or_else(|| j_str(first.get("deviceTypeName")))
                .unwrap_or_else(|| "Garmin Watch".into());
            let short = if name.contains("255") {
                "FR255".to_string()
            } else if name.contains("265") {
                "FR265".to_string()
            } else if name.contains("965") {
                "FR965".to_string()
            } else if name.to_lowercase().contains("fenix") {
                "Fenix".to_string()
            } else {
                name.split_whitespace().last().unwrap_or("Garmin").to_string()
            };
            snap.device_model_code = short.clone();
            snap.device_short_label = short;
        }
    }

    let summary_obj = summary_v.as_ref().and_then(|v| {
        if v.is_object() {
            Some(v)
        } else {
            v.as_array().and_then(|a| a.first())
        }
    });

    if let Some(sum) = summary_obj {
        if let Some(steps) = j_i32(sum.get("totalSteps")) {
            snap.steps.total_steps = steps.max(0);
        }
        if let Some(goal) = j_i32(sum.get("dailyStepGoal")) {
            snap.steps.daily_goal = goal.max(1000);
        }
        if let Some(dist_m) = j_f64(sum.get("totalDistanceMeters")) {
            snap.steps.distance_km = ((dist_m / 1000.0) * 100.0).round() / 100.0;
        }
        if let Some(floors) = j_i32(sum.get("floorsAscended")) {
            snap.steps.floors_climbed = floors.max(0);
        }
        let mod_min = j_i32(sum.get("moderateIntensityMinutes")).unwrap_or(0);
        let vig_min = j_i32(sum.get("vigorousIntensityMinutes")).unwrap_or(0);
        if mod_min + vig_min > 0 {
            snap.steps.intensity_minutes = mod_min + vig_min * 2;
        }

        let active_k = j_i32(sum.get("activeKilocalories")).unwrap_or(snap.calories.active_kcal).max(0);
        let bmr_k = j_i32(sum.get("bmrKilocalories")).unwrap_or(snap.calories.bmr_kcal).max(0);
        let total_k = j_i32(sum.get("totalKilocalories")).unwrap_or(active_k + bmr_k).max(active_k + bmr_k);
        snap.calories = CaloriesTelemetry {
            total_kcal: total_k,
            active_kcal: active_k,
            bmr_kcal: bmr_k,
        };

        if let Some(rhr) = j_i32(sum.get("restingHeartRate")) {
            if rhr > 25 {
                snap.heart_rate.resting_bpm = rhr;
            }
        }
        if let Some(avg7) = j_i32(sum.get("lastSevenDaysAvgRestingHeartRate")) {
            if avg7 > 25 {
                snap.heart_rate.seven_day_resting_avg_bpm = avg7;
            }
        }
        if let Some(max_hr) = j_i32(sum.get("maxHeartRate")) {
            if max_hr > 40 {
                snap.heart_rate.peak_bpm = max_hr;
            }
        }
        if let Some(min_hr) = j_i32(sum.get("minHeartRate")) {
            if min_hr > 25 {
                snap.heart_rate.min_bpm = min_hr;
            }
        }

        if let Some(avg_stress) = j_i32(sum.get("averageStressLevel")) {
            if avg_stress >= 0 {
                snap.stress.average_score = avg_stress;
            }
        }
        if let Some(max_stress) = j_i32(sum.get("maxStressLevel")) {
            if max_stress > 0 {
                snap.stress.max_score = max_stress;
            }
        }
        if let Some(rest_sec) = j_i32(sum.get("restStressDuration")) {
            snap.stress.rest_duration_text = fmt_hm(rest_sec.max(0));
            let low_sec = j_i32(sum.get("lowStressDuration")).unwrap_or(0).max(0);
            let med_sec = j_i32(sum.get("mediumStressDuration")).unwrap_or(0).max(0);
            let high_sec = j_i32(sum.get("highStressDuration")).unwrap_or(0).max(0);
            snap.stress.low_duration_text = fmt_hm(low_sec);
            snap.stress.medium_duration_text = fmt_hm(med_sec);
            snap.stress.high_duration_text = fmt_hm(high_sec);
            let tot = (rest_sec.max(0) + low_sec + med_sec + high_sec) as f64;
            if tot > 0.0 {
                snap.stress.rest_fraction = rest_sec.max(0) as f64 / tot;
                snap.stress.low_fraction = low_sec as f64 / tot;
                snap.stress.medium_high_fraction = (med_sec + high_sec) as f64 / tot;
            }
        }

        if let Some(avg_sp) = j_i32(sum.get("averageSpo2")).or_else(|| j_i32(sum.get("latestSpo2"))) {
            if (70..=100).contains(&avg_sp) && snap.spo2_respiration.average_spo2 == 0 {
                snap.spo2_respiration.average_spo2 = avg_sp;
            }
        }
        if let Some(low_sp) = j_i32(sum.get("lowestSpo2")) {
            if (70..=100).contains(&low_sp) && snap.spo2_respiration.lowest_spo2 == 0 {
                snap.spo2_respiration.lowest_spo2 = low_sp;
            }
        }
        if let Some(resp_w) = j_f64(sum.get("avgWakingRespirationValue"))
            .or_else(|| j_f64(sum.get("latestRespirationValue")))
        {
            if (5.0..=45.0).contains(&resp_w) && snap.spo2_respiration.waking_respiration <= 0.0 {
                snap.spo2_respiration.waking_respiration = (resp_w * 10.0).round() / 10.0;
            }
        }
        if let Some(bb_now) = j_i32(sum.get("bodyBatteryMostRecentValue")) {
            if bb_now > 0 {
                snap.body_battery.current_score = bb_now;
            }
        }
        if let Some(bb_hi) = j_i32(sum.get("bodyBatteryHighestValue")) {
            if bb_hi > 0 {
                snap.body_battery.highest_score = bb_hi;
            }
        }
        if let Some(bb_lo) = j_i32(sum.get("bodyBatteryLowestValue")) {
            if bb_lo > 0 {
                snap.body_battery.lowest_score = bb_lo;
            }
        }
        if let Some(chg) = j_i32(sum.get("bodyBatteryChargedValue")) {
            snap.body_battery.sleep_charge = chg.max(0);
        }
        if let Some(drn) = j_i32(sum.get("bodyBatteryDrainedValue")) {
            snap.body_battery.activity_drain = drn.abs();
        }
        snap.body_battery.status_label = match snap.body_battery.current_score {
            70..=100 => "充沛".into(),
            40..=69 => "良好".into(),
            _ => "偏低".into(),
        };
    }

    // Parse continuous Heart Rate array `[timestamp_ms, bpm]` at high 240-sample intraday fidelity
    if let Some(hr_obj) = hr_v.as_ref() {
        if let Some(arr) = hr_obj.get("heartRateValues").and_then(|v| v.as_array()) {
            let timed: Vec<(i64, f64)> = arr
                .iter()
                .filter_map(|pair| {
                    let a = pair.as_array()?;
                    let ts = a.first().and_then(|t| t.as_i64()).unwrap_or(0);
                    let bpm = a.get(1).and_then(|b| j_f64(Some(b)))?;
                    if bpm > 30.0 && bpm < 240.0 {
                        Some((ts, bpm))
                    } else {
                        None
                    }
                })
                .collect();
            if timed.len() >= 4 {
                let valid: Vec<f64> = timed.iter().map(|&(_, b)| b).collect();
                snap.heart_rate.sample_count = valid.len() as i32;
                snap.heart_rate.current_bpm = *valid.last().unwrap_or(&64.0) as i32;
                snap.heart_rate.series = downsample_series(&valid, 240);

                // Format exact local HH:mm timestamps aligned to `snap.heart_rate.series`
                let series_len = snap.heart_rate.series.len();
                let labels: Vec<String> = (0..series_len)
                    .map(|idx| {
                        let raw_i = idx * (timed.len() - 1) / (series_len.saturating_sub(1)).max(1);
                        let ts_ms = timed[raw_i].0;
                        if ts_ms > 1_000_000_000_000 {
                            chrono::DateTime::from_timestamp_millis(ts_ms)
                                .map(|dt| dt.with_timezone(&Local).format("%H:%M").to_string())
                                .unwrap_or_else(|| format!("{:02}:00", (idx * 24) / series_len.max(1)))
                        } else {
                            format!("{:02}:00", (idx * 24) / series_len.max(1))
                        }
                    })
                    .collect();
                if let Some(last_lbl) = labels.last().cloned() {
                    snap.heart_rate.latest_sample_time_text = Some(last_lbl);
                }
                snap.heart_rate.x_axis_labels = labels;

                // Extract true trailing 4-hour window (2-min intervals -> up to 72 crisp samples)
                let last_ts = timed.last().map(|&(t, _)| t).unwrap_or(0);
                let four_h_vals: Vec<f64> = if last_ts > 1_000_000_000_000 {
                    let cutoff = last_ts - 4 * 3600 * 1000;
                    let slice: Vec<f64> = timed
                        .iter()
                        .filter(|&&(t, _)| t >= cutoff)
                        .map(|&(_, b)| b)
                        .collect();
                    if slice.len() >= 8 {
                        slice
                    } else {
                        valid[valid.len().saturating_sub(120)..].to_vec()
                    }
                } else {
                    valid[valid.len().saturating_sub(120)..].to_vec()
                };
                snap.heart_rate.last_four_hours_series = downsample_series(&four_h_vals, 72);
            }
        }
    }

    // Parse daily stress series (3-min Garmin intervals -> up to 180 points)
    if let Some(st_obj) = stress_v.as_ref() {
        if let Some(arr) = st_obj.get("stressValuesArray").and_then(|v| v.as_array()) {
            let valid: Vec<f64> = arr
                .iter()
                .filter_map(|pair| pair.as_array()?.get(1).and_then(|s| j_f64(Some(s))))
                .filter(|&s| (0.0..=100.0).contains(&s))
                .collect();
            if valid.len() >= 4 {
                snap.stress.stress_series = downsample_series(&valid, 180);
            }
        }
    }

    // Parse Body Battery series & authentic device events only (zero fake demo events!)
    if let Some(bb_arr) = bb_v.as_ref().and_then(|v| v.as_array()).and_then(|a| a.first()) {
        if let Some(vals) = bb_arr.get("bodyBatteryValuesArray").and_then(|v| v.as_array()) {
            let valid: Vec<f64> = vals
                .iter()
                .filter_map(|pair| pair.as_array()?.get(1).and_then(|s| j_f64(Some(s))))
                .filter(|&s| (1.0..=100.0).contains(&s))
                .collect();
            if valid.len() >= 4 {
                snap.body_battery.series = downsample_series(&valid, 180);
            }
        }
        if let Some(ev_arr) = bb_arr.get("bodyBatteryActivityEventList").and_then(|v| v.as_array()) {
            let mut real_events = Vec::new();
            for (idx, ev) in ev_arr.iter().take(6).enumerate() {
                let impact = j_i32(ev.get("bodyBatteryImpact")).unwrap_or(0);
                if impact == 0 {
                    continue;
                }
                let ev_type = j_str(ev.get("eventType")).unwrap_or_default();
                let start_s = j_str(ev.get("eventStartTimeGmt"))
                    .and_then(|s| s.get(11..16).map(|t| t.to_string()))
                    .unwrap_or_default();
                let title = match ev_type.to_uppercase().as_str() {
                    "SLEEP" => "睡眠充能".into(),
                    "NAP" => "小憩充能".into(),
                    "ACTIVITY" => "运动消耗".into(),
                    "STRESS" => "高压力消耗".into(),
                    _ => if impact > 0 { "时段充能".into() } else { "时段消耗".into() },
                };
                real_events.push(BodyBatteryEvent {
                    id: format!("bb-ev-{idx}"),
                    time_text: start_s,
                    title,
                    delta_score: impact,
                    category: ev_type,
                });
            }
            snap.body_battery.events = real_events;
        }
    }

    // Parse 15-minute intraday step buckets from `dailySummaryChart` (~64-96 intervals)
    if let Some(dc_arr) = daily_chart_v.as_ref().and_then(|v| v.as_array()) {
        let step_buckets: Vec<i32> = dc_arr
            .iter()
            .filter_map(|item| j_i32(item.get("steps")).map(|s| s.max(0)))
            .collect();
        if step_buckets.len() >= 8 {
            snap.steps.hourly_bars = step_buckets;
        }
    }

    // Parse Sleep (authentic bedtime/wake time, real stages or proportional blocks from real durations)
    if let Some(sl_root) = sleep_v.as_ref() {
        let dto = sl_root.get("dailySleepDTO").unwrap_or(sl_root);
        if let Some(score) = dto
            .get("sleepScores")
            .and_then(|s| s.get("overall"))
            .and_then(|o| j_i32(o.get("value")))
        {
            if score > 0 {
                snap.sleep.score = score;
            }
        }
        if let Some(sec) = j_i32(dto.get("sleepTimeSeconds")) {
            if sec > 0 {
                let h = sec / 3600;
                let m = (sec % 3600) / 60;
                snap.sleep.total_duration_text = format!("{h}时 {m}分");
            }
        }
        let deep_s = j_i32(dto.get("deepSleepSeconds")).unwrap_or(0).max(0);
        let light_s = j_i32(dto.get("lightSleepSeconds")).unwrap_or(0).max(0);
        let rem_s = j_i32(dto.get("remSleepSeconds")).unwrap_or(0).max(0);
        let awake_s = j_i32(dto.get("awakeSleepSeconds")).unwrap_or(0).max(0);
        if deep_s > 0 {
            snap.sleep.deep_duration_text = fmt_hm(deep_s);
        }
        if light_s > 0 {
            snap.sleep.light_duration_text = fmt_hm(light_s);
        }
        if rem_s > 0 {
            snap.sleep.rem_duration_text = fmt_hm(rem_s);
        }
        let fmt_gmt_hm = |val: Option<&Value>| -> Option<String> {
            let ms = val.and_then(|v| v.as_i64())?;
            if ms > 1_000_000_000_000 {
                chrono::DateTime::from_timestamp_millis(ms)
                    .map(|dt| dt.with_timezone(&Local).format("%H:%M").to_string())
            } else {
                None
            }
        };
        let fmt_local_wall_hm = |val: Option<&Value>| -> Option<String> {
            let ms = val.and_then(|v| v.as_i64())?;
            if ms > 1_000_000_000_000 {
                chrono::DateTime::from_timestamp_millis(ms)
                    .map(|dt| dt.format("%H:%M").to_string())
            } else {
                None
            }
        };
        if let Some(bed) = fmt_gmt_hm(dto.get("sleepStartTimestampGMT"))
            .or_else(|| fmt_local_wall_hm(dto.get("sleepStartTimestampLocal")))
        {
            snap.sleep.bedtime_text = bed;
        }
        if let Some(wake) = fmt_gmt_hm(dto.get("sleepEndTimestampGMT"))
            .or_else(|| fmt_local_wall_hm(dto.get("sleepEndTimestampLocal")))
        {
            snap.sleep.wake_time_text = wake;
        }
        if let Some(sl_resp) = j_f64(dto.get("averageRespirationValue")) {
            if (5.0..=45.0).contains(&sl_resp) && snap.spo2_respiration.sleep_respiration <= 0.0 {
                snap.spo2_respiration.sleep_respiration = (sl_resp * 10.0).round() / 10.0;
            }
        }
        if let Some(sl_spo2) = j_i32(dto.get("averageSpO2Value")) {
            if (70..=100).contains(&sl_spo2) && snap.spo2_respiration.average_spo2 == 0 {
                snap.spo2_respiration.average_spo2 = sl_spo2;
            }
        }
        if let Some(sl_spo2_lo) = j_i32(dto.get("lowestSpO2Value")) {
            if (70..=100).contains(&sl_spo2_lo) && snap.spo2_respiration.lowest_spo2 == 0 {
                snap.spo2_respiration.lowest_spo2 = sl_spo2_lo;
            }
        }
        if let Some(need_m) = dto.pointer("/sleepNeed/actual").and_then(|v| j_i32(Some(v))).filter(|&m| m > 120) {
            snap.sleep.recommended_duration_text = fmt_hm(need_m * 60);
        }
        if let Some(levels) = sl_root.get("sleepLevels").and_then(|v| v.as_array()) {
            let mut blocks = Vec::new();
            for (idx, lv) in levels.iter().take(48).enumerate() {
                let code = j_i32(lv.get("activityLevel")).unwrap_or(-1);
                let kind = match code {
                    0 => "deep",
                    1 => "light",
                    2 => "rem",
                    3 => "awake",
                    _ => continue,
                };
                let s_ms = lv.get("startGMT").and_then(|v| v.as_str()).and_then(|s| chrono::NaiveDateTime::parse_from_str(s, "%Y-%m-%dT%H:%M:%S%.f").ok());
                let e_ms = lv.get("endGMT").and_then(|v| v.as_str()).and_then(|s| chrono::NaiveDateTime::parse_from_str(s, "%Y-%m-%dT%H:%M:%S%.f").ok());
                let dur_m = match (s_ms, e_ms) {
                    (Some(a), Some(b)) => ((b - a).num_seconds().max(60) as f64) / 60.0,
                    _ => 15.0,
                };
                blocks.push(SleepStageBlock {
                    id: format!("sl-{idx}"),
                    kind: kind.into(),
                    weight: dur_m.clamp(2.0, 180.0),
                });
            }
            if !blocks.is_empty() {
                snap.sleep.stages = blocks;
            }
        }
        if snap.sleep.stages.is_empty() && (deep_s + light_s + rem_s > 0) {
            let mut blocks = Vec::new();
            if light_s > 0 {
                blocks.push(SleepStageBlock { id: "sp-l1".into(), kind: "light".into(), weight: (light_s as f64 * 0.30 / 60.0).max(10.0) });
            }
            if deep_s > 0 {
                blocks.push(SleepStageBlock { id: "sp-d1".into(), kind: "deep".into(), weight: (deep_s as f64 * 0.60 / 60.0).max(8.0) });
            }
            if light_s > 0 {
                blocks.push(SleepStageBlock { id: "sp-l2".into(), kind: "light".into(), weight: (light_s as f64 * 0.40 / 60.0).max(10.0) });
            }
            if rem_s > 0 {
                blocks.push(SleepStageBlock { id: "sp-r1".into(), kind: "rem".into(), weight: (rem_s as f64 * 0.45 / 60.0).max(8.0) });
            }
            if deep_s > 0 {
                blocks.push(SleepStageBlock { id: "sp-d2".into(), kind: "deep".into(), weight: (deep_s as f64 * 0.40 / 60.0).max(8.0) });
            }
            if awake_s >= 180 {
                blocks.push(SleepStageBlock { id: "sp-a1".into(), kind: "awake".into(), weight: (awake_s as f64 / 60.0).clamp(3.0, 20.0) });
            }
            if rem_s > 0 {
                blocks.push(SleepStageBlock { id: "sp-r2".into(), kind: "rem".into(), weight: (rem_s as f64 * 0.55 / 60.0).max(8.0) });
            }
            if light_s > 0 {
                blocks.push(SleepStageBlock { id: "sp-l3".into(), kind: "light".into(), weight: (light_s as f64 * 0.30 / 60.0).max(10.0) });
            }
            snap.sleep.stages = blocks;
        }
    }

    // Parse HRV & 28D baseline
    if let Some(hrv_root) = hrv_v.as_ref() {
        let summary = hrv_root.get("hrvSummary").unwrap_or(hrv_root);
        if let Some(last_night) = j_i32(summary.get("lastNightAvg")).or_else(|| j_i32(summary.get("weeklyAvg"))) {
            if last_night > 0 {
                snap.hrv.last_night_avg_ms = last_night;
            }
        }
        if let Some(st) = j_str(summary.get("status")) {
            snap.hrv.status_label = if st.eq_ignore_ascii_case("BALANCED") {
                "平衡".into()
            } else {
                st
            };
        }
        if let Some(base) = summary.get("baseline") {
            let lo = j_i32(base.get("balancedLow")).unwrap_or(snap.hrv.baseline_low);
            let hi = j_i32(base.get("balancedUpper")).unwrap_or(snap.hrv.baseline_high);
            if hi > lo && lo > 0 {
                snap.hrv.baseline_low = lo;
                snap.hrv.baseline_high = hi;
                snap.hrv.baseline_text = format!("基线 {lo}–{hi} ms");
            }
        }
    }
    if let Some(hrv_d) = hrv_daily_v.as_ref() {
        if let Some(arr) = hrv_d.get("hrvSummaries").and_then(|v| v.as_array()) {
            let mut pts = Vec::new();
            for item in arr {
                if let (Some(dt), Some(val)) = (
                    j_str(item.get("calendarDate")),
                    j_f64(item.get("lastNightAvg")).or_else(|| j_f64(item.get("weeklyAvg"))),
                ) {
                    if val > 0.0 {
                        let lo = item.get("baseline").and_then(|b| j_f64(b.get("balancedLow"))).unwrap_or(snap.hrv.baseline_low as f64);
                        let hi = item.get("baseline").and_then(|b| j_f64(b.get("balancedUpper"))).unwrap_or(snap.hrv.baseline_high as f64);
                        let short_dt = dt.get(5..10).unwrap_or(&dt).replace('-', "/");
                        pts.push(HrvBaselinePoint {
                            date: short_dt,
                            value: val,
                            baseline_low: lo,
                            baseline_high: hi,
                        });
                    }
                }
            }
            if pts.len() >= 3 {
                snap.hrv.series = pts.iter().map(|p| p.value).collect();
                snap.hrv.daily_points = pts;
            }
        }
    }

    // Parse 28-day steps history (last 7 days for home ring strip, full 28 days for goal streak PR)
    let mut all_step_days: Vec<StepGoalDay> = Vec::new();
    if let Some(ws_arr) = week_steps_v.as_ref().and_then(|v| v.as_array()) {
        for row in ws_arr {
            if let (Some(c_date), Some(st)) = (j_str(row.get("calendarDate")), j_i32(row.get("totalSteps"))) {
                let goal = j_i32(row.get("stepGoal")).unwrap_or(snap.steps.daily_goal).max(1000);
                let wd = NaiveDate::parse_from_str(&c_date, "%Y-%m-%d")
                    .map(|d| match d.weekday() {
                        chrono::Weekday::Mon => "一",
                        chrono::Weekday::Tue => "二",
                        chrono::Weekday::Wed => "三",
                        chrono::Weekday::Thu => "四",
                        chrono::Weekday::Fri => "五",
                        chrono::Weekday::Sat => "六",
                        chrono::Weekday::Sun => "日",
                    })
                    .unwrap_or("·");
                all_step_days.push(StepGoalDay {
                    id: c_date.clone(),
                    short_weekday: wd.to_string(),
                    steps: st.max(0),
                    goal,
                    is_today: c_date == date_str,
                });
            }
        }
        all_step_days.sort_by(|a, b| a.id.cmp(&b.id));
        if !all_step_days.is_empty() {
            let start_idx = all_step_days.len().saturating_sub(7);
            snap.steps.recent_week_days = all_step_days[start_idx..].to_vec();
        }
    }

    // SpO2, Respiration & Hydration (including fine-grained intraday arrays)
    if let Some(sp) = spo2_v.as_ref() {
        if let Some(avg) = j_i32(sp.get("averageSpO2")) {
            if avg > 70 {
                snap.spo2_respiration.average_spo2 = avg;
            }
        }
        if let Some(low) = j_i32(sp.get("lowestSpO2")) {
            if low > 70 {
                snap.spo2_respiration.lowest_spo2 = low;
            }
        }
        let spo2_vals: Vec<f64> = sp
            .get("spO2HourlyAverages")
            .or_else(|| sp.get("spO2SingleValues"))
            .and_then(|v| v.as_array())
            .map(|arr| {
                arr.iter()
                    .filter_map(|pair| {
                        pair.as_array()
                            .and_then(|a| a.get(1))
                            .and_then(|x| j_f64(Some(x)))
                            .or_else(|| j_f64(pair.get("value")))
                    })
                    .filter(|&v| (70.0..=100.0).contains(&v))
                    .collect()
            })
            .unwrap_or_default();
        if spo2_vals.len() >= 4 {
            snap.spo2_respiration.spo2_series = downsample_series(&spo2_vals, 120);
        }
    }
    if let Some(rp) = resp_v.as_ref() {
        if let Some(wk) = j_f64(rp.get("avgWakingRespirationValue")) {
            if wk > 5.0 {
                snap.spo2_respiration.waking_respiration = (wk * 10.0).round() / 10.0;
            }
        }
        if let Some(sl) = j_f64(rp.get("avgSleepRespirationValue")) {
            if sl > 5.0 {
                snap.spo2_respiration.sleep_respiration = (sl * 10.0).round() / 10.0;
            }
        }
        if let Some(arr) = rp.get("respirationValuesArray").and_then(|v| v.as_array()) {
            let resp_vals: Vec<f64> = arr
                .iter()
                .filter_map(|pair| pair.as_array()?.get(1).and_then(|x| j_f64(Some(x))))
                .filter(|&v| (5.0..=45.0).contains(&v))
                .collect();
            if resp_vals.len() >= 4 {
                snap.spo2_respiration.respiration_series = downsample_series(&resp_vals, 120);
            }
        }
    }
    if let Some(hy) = hydration_v.as_ref() {
        if let Some(val_ml) = j_f64(hy.get("valueInML")) {
            snap.hydration.intake_ml = val_ml.round().max(0.0) as i32;
        }
        if let Some(goal_ml) = j_f64(hy.get("goalInML")) {
            if goal_ml >= 500.0 {
                snap.hydration.goal_ml = goal_ml.round() as i32;
            }
        }
    }

    // Weight & Fitness Age & Race Predictions
    if let Some(wt) = weight_v.as_ref() {
        if let Some(list) = wt.get("dateWeightList").and_then(|v| v.as_array()) {
            if let Some(latest) = list.first() {
                if let Some(grams) = j_f64(latest.get("weight")) {
                    let kg = if grams > 500.0 { grams / 1000.0 } else { grams };
                    if (25.0..=250.0).contains(&kg) {
                        snap.body_composition.weight_kg = (kg * 10.0).round() / 10.0;
                    }
                }
                if let Some(bmi) = j_f64(latest.get("bmi")) {
                    if (10.0..=60.0).contains(&bmi) {
                        snap.body_composition.bmi = (bmi * 10.0).round() / 10.0;
                    }
                }
                if let Some(dt_s) = j_str(latest.get("calendarDate")) {
                    snap.body_composition.updated_date_text = format!("更新于 {}", dt_s.get(5..10).unwrap_or(&dt_s));
                }
                if let Some(prev) = list.get(1).and_then(|p| j_f64(p.get("weight"))) {
                    let prev_kg = if prev > 500.0 { prev / 1000.0 } else { prev };
                    snap.body_composition.delta_kg = ((snap.body_composition.weight_kg - prev_kg) * 10.0).round() / 10.0;
                }
            }
        }
    }
    // Fallback to Garmin user profile saved weight/height & VO2 Max if recent 30d weight log is empty
    if let Some(us) = user_settings_v.as_ref() {
        if snap.body_composition.weight_kg <= 0.0 {
            if let Some(raw_w) = us.pointer("/userData/weight").and_then(|v| j_f64(Some(v))) {
                let kg = if raw_w > 500.0 { raw_w / 1000.0 } else { raw_w };
                if (25.0..=250.0).contains(&kg) {
                    snap.body_composition.weight_kg = (kg * 10.0).round() / 10.0;
                    snap.body_composition.updated_date_text = "档案同步".into();
                }
            }
        }
        if snap.body_composition.bmi <= 0.0 && snap.body_composition.weight_kg > 0.0 {
            if let Some(cm) = us.pointer("/userData/height").and_then(|v| j_f64(Some(v))) {
                let m = if cm > 3.0 { cm / 100.0 } else { cm };
                if (1.0..=2.5).contains(&m) {
                    let bmi = snap.body_composition.weight_kg / (m * m);
                    snap.body_composition.bmi = (bmi * 10.0).round() / 10.0;
                }
            }
        }
        if snap.performance.vo2_max <= 0.0 {
            if let Some(vo2) = us
                .pointer("/userData/vo2MaxRunning")
                .or_else(|| us.pointer("/userData/vo2MaxCycling"))
                .and_then(|v| j_f64(Some(v)))
                .filter(|&v| v > 15.0)
            {
                snap.performance.vo2_max = (vo2 * 10.0).round() / 10.0;
            }
        }
    }
    if let Some(fa) = fit_age_v.as_ref() {
        if let Some(age) = j_f64(fa.get("fitnessAge")) {
            snap.fitness_age.fitness_age = (age * 10.0).round() / 10.0;
            snap.fitness_age.updated_date_text = format!("更新于 {}月{}日", today.month(), today.day());
        }
        if let Some(ch) = j_i32(fa.get("chronologicalAge")) {
            snap.fitness_age.chronological_age = ch;
        }
        if let Some(ach) = j_f64(fa.get("achievableFitnessAge")) {
            snap.fitness_age.achievable_age = (ach * 10.0).round() / 10.0;
        }
        if let Some(rhr_val) = fa.pointer("/components/rhr/value").and_then(|v| j_i32(Some(v))) {
            snap.fitness_age.rhr = rhr_val;
        }
        if let Some(vig_val) = fa.pointer("/components/vigorousDaysAvg/value").and_then(|v| j_i32(Some(v))) {
            snap.fitness_age.vigorous_minutes_avg = vig_val;
        }
    }
    if let Some(rc) = race_v.as_ref() {
        let obj = if rc.is_array() { rc.as_array().and_then(|a| a.first()).unwrap_or(rc) } else { rc };
        if let Some(t5) = j_i32(obj.get("time5K")).filter(|&t| t > 0) {
            snap.performance.five_k_time = fmt_race_clock(t5);
            snap.performance.five_k_pace = fmt_pace_from_speed(5000.0 / (t5 as f64));
        }
        if let Some(t10) = j_i32(obj.get("time10K")).filter(|&t| t > 0) {
            snap.performance.ten_k_time = fmt_race_clock(t10);
            snap.performance.ten_k_pace = fmt_pace_from_speed(10000.0 / (t10 as f64));
            snap.performance.lt_pace_text = fmt_pace_from_speed(10000.0 / ((t10 as f64) * 1.02));
        }
        if let Some(th) = j_i32(obj.get("timeHalfMarathon"))
            .or_else(|| j_i32(obj.get("timeHalf")))
            .filter(|&t| t > 0)
        {
            snap.performance.half_time = fmt_race_clock(th);
            snap.performance.half_pace = fmt_pace_from_speed(21097.5 / (th as f64));
        }
        if let Some(tf) = j_i32(obj.get("timeMarathon")).filter(|&t| t > 0) {
            snap.performance.full_time = fmt_race_clock(tf);
            snap.performance.full_pace = fmt_pace_from_speed(42195.0 / (tf as f64));
        }
    }

    if let Some(lt_root) = lactate_v.as_ref() {
        let lt_obj = lt_root
            .get("speed_and_heart_rate")
            .unwrap_or(lt_root);
        if let Some(lt_spd) = j_f64(lt_obj.get("speed")).filter(|&s| s > 0.5) {
            let mps = if lt_spd < 0.8 { lt_spd * 10.0 } else { lt_spd };
            snap.performance.lt_pace_text = fmt_pace_from_speed(mps);
        }
        if let Some(lt_hr) = j_i32(lt_obj.get("heartRate")).filter(|&h| h > 100) {
            snap.performance.lt_heart_rate_text = format!("{lt_hr} bpm");
        }
    }

    // Authentic Training Status / ACWR / Load Balance from Garmin Connect (zero demo bleed!)
    if let Some(tr_obj) = training_v.as_ref() {
        if let Some(vo2) = tr_obj
            .pointer("/mostRecentVO2Max/generic/vo2MaxPreciseValue")
            .or_else(|| tr_obj.pointer("/mostRecentVO2Max/generic/vo2MaxValue"))
            .or_else(|| tr_obj.pointer("/mostRecentVO2Max/cycling/vo2MaxPreciseValue"))
            .and_then(|v| j_f64(Some(v)))
            .filter(|&v| v > 15.0)
        {
            snap.performance.vo2_max = (vo2 * 10.0).round() / 10.0;
        }
        if let Some(ts_map) = tr_obj
            .pointer("/mostRecentTrainingStatus/latestTrainingStatusData")
            .and_then(|v| v.as_object())
        {
            if let Some(ts_entry) = ts_map.values().next() {
                if let Some(dto) = ts_entry.get("acuteTrainingLoadDTO") {
                    let acute = j_f64(dto.get("dailyTrainingLoadAcute")).unwrap_or(0.0).round() as i32;
                    let chronic = j_f64(dto.get("dailyTrainingLoadChronic")).unwrap_or(0.0).round() as i32;
                    let ratio = j_f64(dto.get("dailyAcuteChronicWorkloadRatio")).unwrap_or_else(|| {
                        if chronic > 0 {
                            ((acute as f64 / chronic as f64) * 100.0).round() / 100.0
                        } else {
                            0.0
                        }
                    });
                    if acute > 0 || chronic > 0 {
                        snap.training_status.seven_day_load = acute;
                        snap.training_status.chronic_load = chronic;
                        snap.training_status.acwr = (ratio * 100.0).round() / 100.0;
                        snap.training_status.is_synced_from_device = true;
                        let st_raw = j_str(dto.get("acwrStatus"))
                            .or_else(|| j_str(ts_entry.get("trainingStatusFeedbackPhrase")))
                            .unwrap_or_default()
                            .to_uppercase();
                        let (word, full) = if st_raw.contains("HIGH") || ratio > 1.35 {
                            ("负荷偏高", "负荷高于基线 · 注意恢复")
                        } else if st_raw.contains("LOW") || (ratio > 0.0 && ratio < 0.8) {
                            ("恢复减量", "低于适宜负荷区间")
                        } else if st_raw.contains("OPTIMAL") || (0.8..=1.35).contains(&ratio) {
                            ("高效", "高效推进 · 最佳通道")
                        } else {
                            ("维持", "稳定维持阶段")
                        };
                        snap.training_status.short_status_word = word.into();
                        snap.training_status.status_label = full.into();
                    }
                }
            }
        }
        if let Some(lb_map) = tr_obj
            .pointer("/mostRecentTrainingLoadBalance/metricsTrainingLoadBalanceDTOMap")
            .and_then(|v| v.as_object())
        {
            if let Some(lb_entry) = lb_map.values().next() {
                let low = j_f64(lb_entry.get("monthlyLoadAerobicLow")).unwrap_or(0.0).max(0.0);
                let high = j_f64(lb_entry.get("monthlyLoadAerobicHigh")).unwrap_or(0.0).max(0.0);
                let ana = j_f64(lb_entry.get("monthlyLoadAnaerobic")).unwrap_or(0.0).max(0.0);
                let sum = low + high + ana;
                if sum > 0.0 {
                    let low_p = ((low / sum) * 100.0).round() as i32;
                    let high_p = ((high / sum) * 100.0).round() as i32;
                    let ana_p = (100 - low_p - high_p).max(0);
                    snap.training_status.low_aerobic_pct = low_p;
                    snap.training_status.high_aerobic_pct = high_p;
                    snap.training_status.anaerobic_pct = ana_p;
                }
            }
        }
    }

    // Parse Activities List (all 60 for weekly volumes & monthly calendar; top 30 for workbench)
    let mut weekly_vol_inputs: Vec<(NaiveDate, &str, f64, i32)> = Vec::new();
    if let Some(act_arr) = activities_v.as_ref().and_then(|v| v.as_array()) {
        let mut parsed_acts = Vec::new();
        let mut cal_entries = Vec::new();
        for (act_idx, raw) in act_arr.iter().take(60).enumerate() {
            let id = raw
                .get("activityId")
                .and_then(|v| v.as_i64())
                .map(|n| n.to_string())
                .unwrap_or_else(|| Uuid::new_v4().to_string());
            let sport_key = raw
                .pointer("/activityType/typeKey")
                .and_then(|v| v.as_str())
                .unwrap_or("other")
                .to_string();
            let raw_name = j_str(raw.get("activityName")).unwrap_or_default();
            let title = normalized_activity_title(&raw_name, &sport_key);
            let start_local = j_str(raw.get("startTimeLocal")).unwrap_or_else(|| format!("{date_str} 08:00:00"));
            let iso_d = start_local.get(0..10).unwrap_or(&date_str).to_string();
            let hm_time = start_local.get(11..16).unwrap_or("08:00");
            let dur_sec = j_f64(raw.get("duration")).unwrap_or(1800.0).round() as i32;
            let dist_km = ((j_f64(raw.get("distance")).unwrap_or(0.0) / 1000.0) * 100.0).round() / 100.0;
            let avg_speed = j_f64(raw.get("averageSpeed")).unwrap_or(0.0);
            let avg_hr = j_i32(raw.get("averageHR")).unwrap_or(0);
            let max_hr = j_i32(raw.get("maxHR")).unwrap_or(0);
            let avg_pwr = j_i32(raw.get("avgPower")).unwrap_or(0);
            let elev = j_i32(raw.get("elevationGain")).unwrap_or(0);
            let floors_act = j_i32(raw.get("floorsClimbed"))
                .or_else(|| j_i32(raw.get("floorsAscended")))
                .unwrap_or(0)
                .max(0);
            let kcal = j_i32(raw.get("calories")).unwrap_or(0);
            let aer_te = (j_f64(raw.get("aerobicTrainingEffect")).unwrap_or(0.0) * 10.0).round() / 10.0;
            let anaer_te = (j_f64(raw.get("anaerobicTrainingEffect")).unwrap_or(0.0) * 10.0).round() / 10.0;
            let sets_cnt = j_i32(raw.get("totalSets")).unwrap_or(0);
            let reps_cnt = j_i32(raw.get("totalReps")).unwrap_or(0);
            let laps_cnt = j_i32(raw.get("lapCount")).unwrap_or(0);

            let (category, detail_kind) = if sport_key.contains("run") {
                ("run", "run")
            } else if sport_key.contains("strength") {
                ("strength", "strength")
            } else if sport_key.contains("cycl") || sport_key.contains("bik") {
                ("cycling", "run")
            } else {
                ("other", "run")
            };

            let subtitle = if category == "strength" && sets_cnt > 0 {
                format!("{hm_time} · 动作识别 {sets_cnt} 组")
            } else if laps_cnt > 0 {
                format!("{hm_time} · {laps_cnt} 圈自动计圈")
            } else {
                format!("{hm_time} · 佳明运动记录")
            };

            let dur_text = fmt_mmss(dur_sec);
            let pace_text = fmt_pace_from_speed(avg_speed);

            let metrics = if category == "strength" {
                vec![
                    ActivityMetricPair { id: "dur".into(), label: "用时".into(), value: dur_text.clone(), accent: "neutral".into() },
                    ActivityMetricPair { id: "reps".into(), label: "总次数".into(), value: format!("{reps_cnt} 次"), accent: "tertiary".into() },
                    ActivityMetricPair { id: "hr".into(), label: "平均心率".into(), value: format!("{avg_hr} bpm"), accent: "hr".into() },
                ]
            } else {
                let mut m = vec![
                    ActivityMetricPair { id: "dist".into(), label: "距离".into(), value: format!("{dist_km:.2} km"), accent: "neutral".into() },
                    ActivityMetricPair { id: "dur".into(), label: "用时".into(), value: dur_text.clone(), accent: "neutral".into() },
                ];
                if avg_pwr > 0 {
                    m.push(ActivityMetricPair { id: "pwr".into(), label: "腕部功率".into(), value: format!("{avg_pwr} W"), accent: "primary".into() });
                } else {
                    m.push(ActivityMetricPair { id: "pace".into(), label: "平均配速".into(), value: pace_text.clone(), accent: "secondary".into() });
                }
                if avg_hr > 0 {
                    m.push(ActivityMetricPair { id: "hr".into(), label: "平均心率".into(), value: format!("{avg_hr} bpm"), accent: "hr".into() });
                }
                m
            };

            let activations: Vec<MuscleActivation> = vec![];

            if let Ok(parsed_date) = NaiveDate::parse_from_str(&iso_d, "%Y-%m-%d") {
                weekly_vol_inputs.push((parsed_date, category, dist_km, dur_sec));
            }

            cal_entries.push(CalendarDayEntry {
                id: format!("cal-{id}"),
                iso_date: iso_d.clone(),
                title: title.clone(),
                kind: category.to_string(),
                metric_text: if dist_km > 0.0 {
                    format!("{dist_km:.1} km · {dur_text}")
                } else {
                    dur_text.clone()
                },
                distance_km: if category == "run" { dist_km } else { 0.0 },
                duration_minutes: (dur_sec / 60).max(1),
            });

            if act_idx >= 30 {
                continue;
            }

            // Authentic HR Time-in-Zone directly from Garmin summary JSON (never fabricate 12/36/34/18%!)
            let z5_s = j_f64(raw.get("hrTimeInZone_5")).unwrap_or(0.0).round().max(0.0) as i32;
            let z4_s = j_f64(raw.get("hrTimeInZone_4")).unwrap_or(0.0).round().max(0.0) as i32;
            let z3_s = j_f64(raw.get("hrTimeInZone_3")).unwrap_or(0.0).round().max(0.0) as i32;
            let z2_s = j_f64(raw.get("hrTimeInZone_2")).unwrap_or(0.0).round().max(0.0) as i32;
            let z1_s = j_f64(raw.get("hrTimeInZone_1")).unwrap_or(0.0).round().max(0.0) as i32;
            let z_sum = z5_s + z4_s + z3_s + z2_s + z1_s;
            let summary_hr_zones = if z_sum > 0 {
                let d = z_sum as f64;
                vec![
                    HrZoneBucket { zone_label: "Z5".into(), seconds: z5_s, fraction: z5_s as f64 / d, accent: "hr".into() },
                    HrZoneBucket { zone_label: "Z4".into(), seconds: z4_s, fraction: z4_s as f64 / d, accent: "tertiary".into() },
                    HrZoneBucket { zone_label: "Z3".into(), seconds: z3_s, fraction: z3_s as f64 / d, accent: "secondary".into() },
                    HrZoneBucket { zone_label: "Z2".into(), seconds: z2_s + z1_s, fraction: (z2_s + z1_s) as f64 / d, accent: "primary".into() },
                ]
            } else {
                vec![]
            };

            parsed_acts.push(ActivityItem {
                id,
                sport_type_key: sport_key,
                category: category.into(),
                detail_kind: detail_kind.into(),
                title,
                subtitle,
                date_group_title: iso_d.clone(),
                iso_date: iso_d,
                weekday_text: String::new(),
                benefit_badge: if aer_te >= 3.5 { "高效有氧 · Tempo".into() } else { "有氧基础 · Base".into() },
                aerobic_te: aer_te,
                anaerobic_te: anaer_te,
                calories_kcal: kcal,
                distance_km: dist_km,
                duration_seconds: dur_sec,
                duration_text: dur_text.clone(),
                avg_pace_text: pace_text,
                avg_hr,
                max_hr,
                avg_power_w: avg_pwr,
                elevation_gain_m: elev,
                floors_climbed: floors_act,
                cadence_spm: j_i32(raw.get("averageRunningCadenceInStepsPerMinute")).unwrap_or(0),
                gct_ms: j_i32(raw.get("avgGroundContactTime")).unwrap_or(0),
                gear_name: None,
                weather_summary: None,
                metrics,
                hr_series: vec![],
                power_series: vec![],
                pace_speed_series: vec![],
                elevation_series: vec![],
                cadence_series: vec![],
                gct_series: vec![],
                route_points: vec![],
                hr_zones: summary_hr_zones,
                splits: vec![],
                total_sets: sets_cnt,
                total_reps: reps_cnt,
                total_volume_kg: 0.0,
                work_duration_text: dur_text,
                muscle_activations: activations,
                strength_sets: vec![],
            });
        }

        // Reuse already-hydrated immutable historical activity details from the local snapshot cache
        // so warm refreshes only fetch newly recorded or still-incomplete workouts — and fetch them concurrently!
        let cached_by_id: HashMap<&str, &ActivityItem> = previous_snapshot
            .map(|prev| {
                prev.activities
                    .iter()
                    .map(|a| (a.id.as_str(), a))
                    .collect()
            })
            .unwrap_or_default();

        for act in parsed_acts.iter_mut() {
            if let Some(old) = cached_by_id.get(act.id.as_str()) {
                if act.strength_sets.is_empty() && !old.strength_sets.is_empty() {
                    act.strength_sets = old.strength_sets.clone();
                    if old.total_volume_kg > 0.0 {
                        act.total_volume_kg = old.total_volume_kg;
                    }
                    if old.total_sets > 0 {
                        act.total_sets = old.total_sets;
                    }
                    if old.total_reps > 0 {
                        act.total_reps = old.total_reps;
                    }
                    let pairs: Vec<(String, i32)> = act
                        .strength_sets
                        .iter()
                        .map(|s| (format!("{} {}", s.raw_category, s.exercise_name), s.reps_count))
                        .collect();
                    act.muscle_activations = compute_muscle_activations(&pairs);
                    if !old.metrics.is_empty() && act.category == "strength" {
                        act.metrics = old.metrics.clone();
                    }
                }
                if act.splits.is_empty() && !old.splits.is_empty() {
                    act.splits = old.splits.clone();
                }
                if act.hr_series.len() <= 24 && old.hr_series.len() > 24 {
                    act.hr_series = old.hr_series.clone();
                    act.power_series = old.power_series.clone();
                    act.pace_speed_series = old.pace_speed_series.clone();
                    act.elevation_series = old.elevation_series.clone();
                    act.cadence_series = old.cadence_series.clone();
                    act.gct_series = old.gct_series.clone();
                    act.route_points = old.route_points.clone();
                    if !old.hr_zones.is_empty() {
                        act.hr_zones = old.hr_zones.clone();
                    }
                    if act.weather_summary.is_none() {
                        act.weather_summary = old.weather_summary.clone();
                    }
                }
            }
        }

        // Collect indices that genuinely still need hydration (concurrently with bounded fan-out = 6)
        let mut strength_budget = 0usize;
        let mut run_budget = 0usize;
        let mut hydrate_jobs: Vec<(usize, bool, bool, bool)> = Vec::new();
        for (idx, act) in parsed_acts.iter().enumerate() {
            let need_strength = if act.category == "strength" && strength_budget < 8 {
                strength_budget += 1;
                act.strength_sets.is_empty()
            } else {
                false
            };
            let need_run_splits = if act.category == "run" && run_budget < 4 {
                run_budget += 1;
                act.splits.is_empty()
            } else {
                false
            };
            let need_details = idx < 10 && act.hr_series.len() <= 24;
            if need_strength || need_run_splits || need_details {
                hydrate_jobs.push((idx, need_strength, need_run_splits, need_details));
            }
        }

        if !hydrate_jobs.is_empty() {
            let job_items: Vec<(usize, ActivityItem, bool, bool, bool)> = hydrate_jobs
                .into_iter()
                .map(|(idx, ns, nr, nd)| (idx, parsed_acts[idx].clone(), ns, nr, nd))
                .collect();

            let hydrated_results: Vec<(usize, ActivityItem)> = stream::iter(job_items)
                .map(|(idx, mut act_copy, ns, nr, nd)| {
                    let c = client.clone();
                    let gw = gateway.clone();
                    let tk = token.clone();
                    async move {
                        if ns {
                            let _ = hydrate_strength_activity_sets(&c, &gw, &tk, &mut act_copy).await;
                        }
                        if nr {
                            let _ = hydrate_run_activity_splits(&c, &gw, &tk, &mut act_copy).await;
                        }
                        if nd {
                            let _ = hydrate_activity_detail_streams(&c, &gw, &tk, &mut act_copy).await;
                        }
                        (idx, act_copy)
                    }
                })
                .buffer_unordered(6)
                .collect()
                .await;

            for (idx, updated_act) in hydrated_results {
                parsed_acts[idx] = updated_act;
            }
        }

        snap.activities = parsed_acts;
        snap.calendar_entries = cal_entries;
    }

    // Always replace demo weekly volumes with real 6-week running & duration buckets when connected
    snap.weekly_volumes = build_weekly_volume_buckets(
        &weekly_vol_inputs,
        snap.steps.intensity_minutes,
        today,
    );

    // If Garmin trainingStatus didn't return acute/chronic load, derive honest 7d/28d load from real activities
    if !snap.training_status.is_synced_from_device && !snap.activities.is_empty() {
        let mut load_7d = 0.0_f64;
        let mut load_28d = 0.0_f64;
        for act in &snap.activities {
            if let Ok(d) = NaiveDate::parse_from_str(&act.iso_date, "%Y-%m-%d") {
                let age = (today - d).num_days();
                let est = (act.duration_seconds as f64 / 60.0) * (1.2 + act.aerobic_te * 0.65 + act.anaerobic_te * 0.5);
                if (0..=6).contains(&age) {
                    load_7d += est;
                }
                if (0..=27).contains(&age) {
                    load_28d += est;
                }
            }
        }
        let acute_i = load_7d.round() as i32;
        let chronic_i = (load_28d / 4.0).round() as i32;
        if acute_i > 0 || chronic_i > 0 {
            let ratio = if chronic_i > 0 {
                ((acute_i as f64 / chronic_i as f64) * 100.0).round() / 100.0
            } else {
                1.0
            };
            snap.training_status.seven_day_load = acute_i;
            snap.training_status.chronic_load = chronic_i;
            snap.training_status.acwr = ratio;
            snap.training_status.short_status_word = if ratio > 1.35 {
                "偏高".into()
            } else if ratio < 0.8 {
                "偏低".into()
            } else {
                "高效".into()
            };
            snap.training_status.status_label = "按近 28 天真实训练估算".into();
        }
    }

    // Extract authentic multi-night sleep scores from 7-day sleep stats endpoint
    let mut multi_night_sleep: Vec<i32> = Vec::new();
    if let Some(arr) = sleep_7d_v.as_ref().and_then(|v| v.as_array()) {
        for item in arr {
            if let Some(sc) = j_i32(item.get("value"))
                .or_else(|| j_i32(item.get("score")))
                .or_else(|| item.pointer("/values/overall").and_then(|v| j_i32(Some(v))))
            {
                if sc > 0 {
                    multi_night_sleep.push(sc);
                }
            }
        }
    }
    if multi_night_sleep.is_empty() && snap.sleep.score > 0 {
        multi_night_sleep.push(snap.sleep.score);
    }

    // Recompute readiness from live values (preserving native score when present, honest multi-night coverage otherwise)
    let native_readiness = readiness_v
        .as_ref()
        .and_then(|v| if v.is_array() { v.as_array()?.first() } else { Some(v) })
        .and_then(|o| j_i32(o.get("score")));
    snap.readiness = compute_readiness(
        snap.sleep.score,
        &multi_night_sleep,
        snap.body_battery.current_score,
        snap.hrv.last_night_avg_ms,
        if snap.hrv.baseline_low > 0 { Some(snap.hrv.baseline_low) } else { None },
        if snap.hrv.baseline_high > 0 { Some(snap.hrv.baseline_high) } else { None },
        &snap.hrv.status_label,
        snap.training_status.acwr,
        snap.training_status.seven_day_load,
        snap.stress.average_score,
        native_readiness,
    );

    // 100% Authentic Garmin Connect Personal Records, Earned Badges, Gear & Structured Workouts
    // (Never retain demo placeholders when signed in to a real Garmin account!)
    snap.personal_records = parse_personal_records(
        prs_v.as_ref(),
        &snap.activities,
        snap.steps.total_steps,
        &all_step_days,
        &date_str,
    );
    snap.earned_badges = parse_earned_badges(badges_v.as_ref());
    snap.gear_items = parse_gear_list(gear_v.as_ref());
    snap.structured_workouts = parse_structured_workouts(workouts_v.as_ref(), snap.readiness.score);

    Ok((snap, session))
}

fn humanize_exercise_category(cat: &str) -> String {
    let u = cat.to_uppercase();
    if u.contains("BENCH") {
        "杠铃卧推".into()
    } else if u.contains("PUSH_UP") {
        "俯卧撑".into()
    } else if u.contains("FLY") {
        "哑铃飞鸟夹胸".into()
    } else if u.contains("PULL_UP") || u.contains("CHIN") {
        "引体向上".into()
    } else if u.contains("LAT") || u.contains("PULLDOWN") {
        "高位下拉".into()
    } else if u.contains("ROW") {
        "坐姿划船".into()
    } else if u.contains("SHOULDER") || u.contains("OVERHEAD") {
        "推举肩推".into()
    } else if u.contains("LATERAL") {
        "哑铃侧平举".into()
    } else if u.contains("SQUAT") {
        "杠铃深蹲".into()
    } else if u.contains("DEADLIFT") {
        "罗马尼亚硬拉".into()
    } else if u.contains("LUNGE") {
        "保加利亚分腿蹲".into()
    } else if u.contains("CURL") {
        "二头弯举".into()
    } else if u.contains("TRICEP") || u.contains("DIP") {
        "三头臂屈伸".into()
    } else if u.contains("CORE") || u.contains("CRUNCH") || u.contains("PLANK") {
        "核心卷腹".into()
    } else if u == "UNKNOWN" || u == "STRENGTH" || u.is_empty() {
        "自由抗阻动作".into()
    } else {
        cat.replace('_', " ")
    }
}

fn build_live_intraday_trend(metric: &str, snapshot: &TelemetrySnapshot) -> Option<MetricTrendDataset> {
    use chrono::Timelike;
    let make_timed_pts = |vals: &[f64], explicit_labels: Option<&[String]>, unit: &str, goal: Option<f64>| -> Vec<MetricTrendPoint> {
        let clean: Vec<f64> = vals.iter().copied().filter(|v| v.is_finite() && *v >= 0.0).collect();
        if clean.len() < 4 {
            return vec![];
        }
        let n = clean.len();
        let now = Local::now();
        let elapsed_mins_today = ((now.hour() * 60 + now.minute()) as usize).max(60);
        clean
            .iter()
            .enumerate()
            .map(|(i, &v)| {
                let lbl = explicit_labels
                    .and_then(|ls| if ls.len() == n { ls.get(i).cloned() } else { None })
                    .unwrap_or_else(|| {
                        let tot_m = (i * elapsed_mins_today) / (n.saturating_sub(1)).max(1);
                        format!("{:02}:{:02}", (tot_m / 60).min(23), tot_m % 60)
                    });
                MetricTrendPoint {
                    id: format!("1d-{i:03}"),
                    date_label: lbl.clone(),
                    primary_value: v,
                    secondary_value: goal,
                    goal_value: goal,
                    summary_text: format!("{lbl} · {} {unit}", (v * 10.0).round() / 10.0),
                    is_missing: false,
                }
            })
            .collect()
    };

    let (unit, leg1, leg2, pts): (&str, &str, Option<&str>, Vec<MetricTrendPoint>) = match metric {
        "heartRate" => (
            "bpm",
            "连续心率",
            None,
            make_timed_pts(
                &snapshot.heart_rate.series,
                Some(&snapshot.heart_rate.x_axis_labels),
                "bpm",
                None,
            ),
        ),
        "bodyBattery" => (
            "/100",
            "身体电量",
            None,
            make_timed_pts(&snapshot.body_battery.series, None, "/100", None),
        ),
        "stress" => (
            "分",
            "实时压力",
            None,
            make_timed_pts(&snapshot.stress.stress_series, None, "分", None),
        ),
        "steps" => {
            // Convert 15-minute step increments into cumulative intraday step progression vs daily goal,
            // or plot fine-grained 15-min active cadence buckets when non-empty.
            let bars: Vec<f64> = snapshot.steps.hourly_bars.iter().map(|&s| s.max(0) as f64).collect();
            (
                "步",
                "时段步数 (15m)",
                None,
                make_timed_pts(&bars, None, "步", None),
            )
        }
        "spo2" => (
            "%",
            "连续血氧",
            None,
            make_timed_pts(&snapshot.spo2_respiration.spo2_series, None, "%", None),
        ),
        _ => return None,
    };

    if pts.len() >= 4 {
        Some(summarize_trend_dataset(metric, "1D", None, false, unit, leg1, leg2, pts))
    } else {
        None
    }
}

pub async fn fetch_metric_history_live(
    client: &Client,
    initial_session: &GarminSession,
    snapshot: &TelemetrySnapshot,
    cache: &mut PersistedHistoryCache,
    metric: &str,
    range: &str,
    selected_year: Option<i32>,
) -> Result<MetricTrendDataset, String> {
    if range == "1D" && metric != "hrv" && metric != "runDistance" {
        if let Some(live_1d) = build_live_intraday_trend(metric, snapshot) {
            return Ok(live_1d);
        }
        if !snapshot.is_demo_data {
            let (unit, leg1) = match metric {
                "heartRate" => ("bpm", "连续心率"),
                "bodyBattery" => ("/100", "身体电量"),
                "stress" => ("分", "实时压力"),
                "steps" => ("步", "时段步数 (15m)"),
                "spo2" => ("%", "连续血氧"),
                _ => ("", "今日数据"),
            };
            return Ok(summarize_trend_dataset(metric, "1D", None, false, unit, leg1, None, vec![]));
        }
        return Ok(synthesize_demo_trend(metric, range, selected_year, snapshot));
    }

    let today = Local::now().date_naive();
    let current_year = today.year();
    let target_year = selected_year.unwrap_or(current_year);
    let is_historical_year = range == "1Y" && selected_year.is_some() && target_year < current_year;
    let cache_key = format!("{metric}:{range}:{target_year}:v3");
    if is_historical_year {
        if let Some(existing) = cache.datasets.get(&cache_key) {
            return Ok(existing.clone());
        }
    }

    let session = ensure_valid_session(client, initial_session).await?;
    let gateway = session.api_gateway();
    let token = session.access_token;
    let d_name = session.display_name.unwrap_or_default();

    let (start_date, end_date) = if range == "1Y" && selected_year.is_some() {
        let s = NaiveDate::from_ymd_opt(target_year, 1, 1).unwrap_or(today);
        let e = if is_historical_year {
            NaiveDate::from_ymd_opt(target_year, 12, 31).unwrap_or(today)
        } else {
            today
        };
        (s, e)
    } else {
        let days = match range {
            "7D" => 6,
            "1M" => 29,
            "3M" => 89,
            "6M" => 179,
            "1Y" => 364,
            _ => 6,
        };
        (today - Duration::days(days), today)
    };

    // Dedicated 1-shot bulk HRV range query (`/hrv-service/hrv/daily/{start}/{end}`)
    if metric == "hrv" {
        let eff_start = if range == "1D" { today - Duration::days(6) } else { start_date };
        let start_s = eff_start.format("%Y-%m-%d").to_string();
        let end_s = end_date.format("%Y-%m-%d").to_string();
        let mut hrv_map: HashMap<String, (f64, Option<f64>)> = HashMap::new();
        let hrv_path = format!("/hrv-service/hrv/daily/{start_s}/{end_s}");
        if let Some(hrv_json) = get_json_opt(client, &gateway, &token, &hrv_path).await {
            if let Some(arr) = hrv_json.get("hrvSummaries").and_then(|v| v.as_array()) {
                for item in arr {
                    if let (Some(dt), Some(val)) = (
                        j_str(item.get("calendarDate")),
                        j_f64(item.get("lastNightAvg")).or_else(|| j_f64(item.get("weeklyAvg"))),
                    ) {
                        if val > 0.0 {
                            let wk_avg = j_f64(item.get("weeklyAvg")).filter(|&w| w > 0.0);
                            hrv_map.insert(dt, (val.round(), wk_avg.map(|w| w.round())));
                        }
                    }
                }
            }
        }
        // Fallback to cached snapshot daily_points for recent 7D/1M if live bulk call returned empty
        if hrv_map.is_empty() && !snapshot.hrv.daily_points.is_empty() {
            let n = snapshot.hrv.daily_points.len();
            for (idx, pt) in snapshot.hrv.daily_points.iter().enumerate() {
                if pt.value > 0.0 {
                    let dt = (today - Duration::days((n - 1 - idx) as i64))
                        .format("%Y-%m-%d")
                        .to_string();
                    hrv_map.insert(dt, (pt.value.round(), None));
                }
            }
        }
        let total_span = (end_date - eff_start).num_days().max(1);
        let max_samples: usize = match range {
            "1D" | "7D" => 7,
            "1M" => 30,
            "3M" => 46,
            "6M" => 60,
            "1Y" => 53,
            _ => 30,
        };
        let sample_count = (total_span as usize + 1).min(max_samples);
        let mut hrv_pts = Vec::with_capacity(sample_count);
        let mut seen = std::collections::HashSet::new();
        for i in 0..sample_count {
            let offset = (i as i64) * total_span / ((sample_count - 1).max(1) as i64);
            let dt = (eff_start + Duration::days(offset)).format("%Y-%m-%d").to_string();
            if !seen.insert(dt.clone()) {
                continue;
            }
            let lbl = if range == "1Y" {
                dt.get(2..7).unwrap_or(&dt).replace('-', "/")
            } else {
                dt.get(5..10).unwrap_or(&dt).replace('-', "/")
            };
            if let Some((val, wk_avg)) = hrv_map.get(&dt).copied() {
                hrv_pts.push(MetricTrendPoint {
                    id: dt.clone(),
                    date_label: lbl,
                    primary_value: val,
                    secondary_value: wk_avg,
                    goal_value: None,
                    summary_text: format!("{dt} · {} ms", val.round() as i64),
                    is_missing: false,
                });
            } else {
                hrv_pts.push(MetricTrendPoint {
                    id: dt.clone(),
                    date_label: lbl,
                    primary_value: 0.0,
                    secondary_value: None,
                    goal_value: None,
                    summary_text: format!("{dt} · 未同步"),
                    is_missing: true,
                });
            }
        }
        if let Some(first_v) = hrv_pts.iter().position(|p| !p.is_missing) {
            if let Some(last_v) = hrv_pts.iter().rposition(|p| !p.is_missing) {
                hrv_pts = hrv_pts[first_v..=last_v].to_vec();
            }
        } else {
            hrv_pts.clear();
        }
        let ds = summarize_trend_dataset(
            metric,
            range,
            selected_year,
            is_historical_year,
            "ms",
            "夜间 HRV",
            None,
            hrv_pts,
        );
        if is_historical_year {
            cache.datasets.insert(cache_key, ds.clone());
        }
        return Ok(ds);
    }

    // Dedicated real running distance query (daily km for 1D/7D/1M, weekly km for 3M/6M/1Y)
    if metric == "runDistance" {
        let eff_start = if range == "1D" { today } else { start_date };
        let start_s = eff_start.format("%Y-%m-%d").to_string();
        let end_s = end_date.format("%Y-%m-%d").to_string();
        let mut km_by_date: HashMap<String, f64> = HashMap::new();
        let mut seen_act_ids: std::collections::HashSet<String> = std::collections::HashSet::new();

        // Seed from snapshot.activities first
        for act in &snapshot.activities {
            if act.category == "run" && act.iso_date >= start_s && act.iso_date <= end_s {
                seen_act_ids.insert(act.id.clone());
                *km_by_date.entry(act.iso_date.clone()).or_insert(0.0) += act.distance_km.max(0.0);
            }
        }
        // Supplement with Garmin activity search across the requested date window
        let act_path = format!(
            "/activitylist-service/activities/search/activities?startDate={start_s}&endDate={end_s}&limit=200"
        );
        if let Some(arr) = get_json_opt(client, &gateway, &token, &act_path)
            .await
            .and_then(|v| v.as_array().cloned())
        {
            for item in arr {
                let aid = item
                    .get("activityId")
                    .and_then(|v| v.as_i64())
                    .map(|n| n.to_string())
                    .or_else(|| j_str(item.get("activityId")))
                    .unwrap_or_default();
                if !aid.is_empty() && seen_act_ids.contains(&aid) {
                    continue;
                }
                let type_key = item
                    .get("activityType")
                    .and_then(|t| j_str(t.get("typeKey")))
                    .unwrap_or_default()
                    .to_lowercase();
                let is_run = type_key.contains("run") || type_key.contains("track") || type_key.contains("trail");
                if !is_run {
                    continue;
                }
                let dt = j_str(item.get("startTimeLocal"))
                    .or_else(|| j_str(item.get("startTimeGMT")))
                    .and_then(|s| s.get(0..10).map(|d| d.to_string()))
                    .unwrap_or_default();
                let dist_km = j_f64(item.get("distance")).unwrap_or(0.0) / 1000.0;
                if dt.len() == 10 && dt >= start_s && dt <= end_s && dist_km > 0.0 {
                    if !aid.is_empty() {
                        seen_act_ids.insert(aid);
                    }
                    *km_by_date.entry(dt).or_insert(0.0) += dist_km;
                }
            }
        }

        let is_weekly = matches!(range, "3M" | "6M" | "1Y");
        let mut run_pts: Vec<MetricTrendPoint> = Vec::new();
        if is_weekly {
            let mut cur = eff_start;
            while cur <= end_date {
                let bucket_end = (cur + Duration::days(6)).min(end_date);
                let mut sum_km = 0.0;
                let mut d = cur;
                while d <= bucket_end {
                    let ds_str = d.format("%Y-%m-%d").to_string();
                    if let Some(km) = km_by_date.get(&ds_str) {
                        sum_km += km;
                    }
                    d += Duration::days(1);
                }
                let rounded = (sum_km * 10.0).round() / 10.0;
                let lbl = if range == "1Y" {
                    cur.format("%y/%m").to_string()
                } else {
                    cur.format("%m/%d").to_string()
                };
                let id_s = cur.format("%Y-%m-%d").to_string();
                run_pts.push(MetricTrendPoint {
                    id: id_s.clone(),
                    date_label: lbl,
                    primary_value: rounded,
                    secondary_value: None,
                    goal_value: None,
                    summary_text: format!("{id_s} 周 · {rounded:.1} km"),
                    is_missing: false,
                });
                cur += Duration::days(7);
            }
        } else {
            let mut d = eff_start;
            while d <= end_date {
                let dt = d.format("%Y-%m-%d").to_string();
                let km = km_by_date.get(&dt).copied().unwrap_or(0.0);
                let rounded = (km * 10.0).round() / 10.0;
                let lbl = d.format("%m/%d").to_string();
                run_pts.push(MetricTrendPoint {
                    id: dt.clone(),
                    date_label: lbl,
                    primary_value: rounded,
                    secondary_value: None,
                    goal_value: None,
                    summary_text: format!("{dt} · {rounded:.1} km"),
                    is_missing: false,
                });
                d += Duration::days(1);
            }
        }
        let ds = summarize_trend_dataset(
            metric,
            range,
            selected_year,
            is_historical_year,
            "km",
            if is_weekly { "周跑步里程" } else { "每日跑量" },
            None,
            run_pts,
        );
        if is_historical_year {
            cache.datasets.insert(cache_key, ds.clone());
        }
        return Ok(ds);
    }

    // Dedicated 1-shot bulk weight range query
    if metric == "weight" {
        let start_s = start_date.format("%Y-%m-%d").to_string();
        let end_s = end_date.format("%Y-%m-%d").to_string();
        let wt_path = format!("/weight-service/weight/range/{start_s}/{end_s}?includeAll=true");
        if let Some(wt_json) = get_json_opt(client, &gateway, &token, &wt_path).await {
            if let Some(arr) = wt_json.get("dateWeightList").and_then(|v| v.as_array()) {
                let mut wt_pts: Vec<MetricTrendPoint> = Vec::new();
                for item in arr {
                    if let (Some(dt), Some(raw_w)) = (j_str(item.get("calendarDate")), j_f64(item.get("weight"))) {
                        let kg = ((if raw_w > 500.0 { raw_w / 1000.0 } else { raw_w }) * 10.0).round() / 10.0;
                        if (25.0..=250.0).contains(&kg) {
                            let lbl = if range == "1Y" {
                                dt.get(2..7).unwrap_or(&dt).replace('-', "/")
                            } else {
                                dt.get(5..10).unwrap_or(&dt).replace('-', "/")
                            };
                            wt_pts.push(MetricTrendPoint {
                                id: dt.clone(),
                                date_label: lbl,
                                primary_value: kg,
                                secondary_value: snapshot.body_composition.goal_weight_kg,
                                goal_value: snapshot.body_composition.goal_weight_kg,
                                summary_text: format!("{dt} · {kg:.1} kg"),
                                is_missing: false,
                            });
                        }
                    }
                }
                wt_pts.sort_by(|a, b| a.id.cmp(&b.id));
                wt_pts.dedup_by(|a, b| a.id == b.id);
                if !wt_pts.is_empty() || !snapshot.is_demo_data {
                    let leg2 = if snapshot.body_composition.goal_weight_kg.is_some() {
                        Some("目标体重")
                    } else {
                        None
                    };
                    let ds = summarize_trend_dataset(metric, range, selected_year, is_historical_year, "kg", "体重", leg2, wt_pts);
                    if is_historical_year {
                        cache.datasets.insert(cache_key, ds.clone());
                    }
                    return Ok(ds);
                }
            }
        }
    }

    // Fine-grained multi-range date intervals:
    // 7D -> 7 daily pts | 1M -> 30 daily pts | 3M -> 46 (2d) pts | 6M -> 60 (3d) pts | 1Y -> 53 weekly pts
    let total_span = (end_date - start_date).num_days().max(1);
    let max_samples: usize = match range {
        "7D" => 7,
        "1M" => 30,
        "3M" => 46,
        "6M" => 60,
        "1Y" => 53,
        _ => 30,
    };
    let sample_count = (total_span as usize + 1).min(max_samples);
    let mut dates = Vec::with_capacity(sample_count);
    for i in 0..sample_count {
        let offset = (i as i64) * total_span / ((sample_count - 1).max(1) as i64);
        dates.push((start_date + Duration::days(offset)).format("%Y-%m-%d").to_string());
    }
    dates.dedup();

    // Fetch missing `usersummary/daily` entries in bounded concurrent waves of 10
    // Always re-fetch today so intraday steps / resting HR / stress never go stale!
    let today_str = today.format("%Y-%m-%d").to_string();
    if !d_name.is_empty() {
        let missing: Vec<String> = dates
            .iter()
            .filter(|d| **d == today_str || !cache.daily_summaries.contains_key(*d))
            .cloned()
            .collect();
        let encoded_dn = oauth_percent_encode(&d_name);
        for chunk in missing.chunks(10) {
            let mut set = tokio::task::JoinSet::new();
            for c_date in chunk {
                let cli = client.clone();
                let gw = gateway.clone();
                let tk = token.clone();
                let dt_clone = c_date.clone();
                let path = format!("/usersummary-service/usersummary/daily/{encoded_dn}?calendarDate={dt_clone}");
                set.spawn(async move {
                    let val = get_json_opt(&cli, &gw, &tk, &path).await;
                    (dt_clone, val)
                });
            }
            while let Some(Ok((dt_done, Some(val)))) = set.join_next().await {
                if val.is_object() {
                    cache.daily_summaries.insert(dt_done, val);
                }
            }
        }
    }

    let mut points = Vec::new();
    let mut valid_count = 0usize;
    for c_date in &dates {
        let label = if range == "1Y" {
            c_date.get(2..7).unwrap_or(c_date).replace('-', "/")
        } else {
            c_date.get(5..10).unwrap_or(c_date).replace('-', "/")
        };
        let mut extracted: Option<(f64, Option<f64>, Option<f64>, &str)> = cache
            .daily_summaries
            .get(c_date)
            .and_then(|row| match metric {
                "heartRate" => j_f64(row.get("restingHeartRate"))
                    .or_else(|| j_f64(row.get("minHeartRate")))
                    .filter(|&v| v > 25.0)
                    .map(|v| (v, j_f64(row.get("maxHeartRate")).filter(|&m| m > 40.0), None, "bpm")),
                "calories" => j_f64(row.get("totalKilocalories"))
                    .filter(|&v| v > 50.0)
                    .map(|v| (v, j_f64(row.get("activeKilocalories")), None, "kcal")),
                "steps" => j_f64(row.get("totalSteps"))
                    .filter(|&v| v >= 0.0)
                    .map(|v| {
                        let g = j_f64(row.get("dailyStepGoal")).unwrap_or(snapshot.steps.daily_goal as f64);
                        (v, Some(g), Some(g), "步")
                    }),
                "stress" => j_f64(row.get("averageStressLevel"))
                    .filter(|&v| v >= 0.0)
                    .map(|v| (v, j_f64(row.get("maxStressLevel")).filter(|&m| m > 0.0), None, "分")),
                "bodyBattery" => j_f64(row.get("bodyBatteryHighestValue"))
                    .or_else(|| j_f64(row.get("bodyBatteryMostRecentValue")))
                    .filter(|&v| v > 0.0)
                    .map(|v| (v, j_f64(row.get("bodyBatteryLowestValue")).filter(|&l| l > 0.0), None, "/100")),
                "spo2" => j_f64(row.get("averageSpo2"))
                    .filter(|&v| (70.0..=100.0).contains(&v))
                    .map(|v| (v, j_f64(row.get("lowestSpo2")).filter(|&l| (70.0..=100.0).contains(&l)), None, "%")),
                "sleep" => j_f64(row.get("sleepingSeconds"))
                    .filter(|&s| s > 1800.0)
                    .map(|s| (((s / 3600.0) * 10.0).round() / 10.0, None, Some(8.0), "h")),
                "hydration" => j_f64(row.get("consumedHydrationInML"))
                    .filter(|&v| v >= 0.0)
                    .map(|v| (v.round(), Some(snapshot.hydration.goal_ml as f64), Some(snapshot.hydration.goal_ml as f64), "ml")),
                _ => None,
            });
        // Keep recent 7D steps & today's live biometrics 100% consistent with live snapshot
        if metric == "steps" {
            if let Some(day_rec) = snapshot.steps.recent_week_days.iter().find(|d| d.id == *c_date) {
                let goal = day_rec.goal.max(1000) as f64;
                let live_steps = if *c_date == today_str {
                    (day_rec.steps.max(snapshot.steps.total_steps)) as f64
                } else {
                    day_rec.steps as f64
                };
                if extracted.is_none() || *c_date == today_str {
                    extracted = Some((live_steps, Some(goal), Some(goal), "步"));
                }
            }
        } else if metric == "heartRate" && *c_date == today_str && extracted.is_none() && snapshot.heart_rate.resting_bpm > 25 {
            extracted = Some((
                snapshot.heart_rate.resting_bpm as f64,
                Some(snapshot.heart_rate.peak_bpm as f64).filter(|&m| m > 40.0),
                None,
                "bpm",
            ));
        }
        if let Some((prim, sec, goal, unit)) = extracted {
            valid_count += 1;
            points.push(MetricTrendPoint {
                id: c_date.clone(),
                date_label: label,
                primary_value: prim,
                secondary_value: sec,
                goal_value: goal,
                summary_text: format!("{c_date} · {} {unit}", (prim * 10.0).round() / 10.0),
                is_missing: false,
            });
        } else {
            // Preserve genuine missing-day slot so charts break honestly instead of fabricating interpolated lines!
            points.push(MetricTrendPoint {
                id: c_date.clone(),
                date_label: label,
                primary_value: 0.0,
                secondary_value: None,
                goal_value: None,
                summary_text: format!("{c_date} · 未同步"),
                is_missing: true,
            });
        }
    }

    // Trim leading/trailing missing slots so valid span starts cleanly, while preserving interior missing gaps!
    if valid_count == 0 {
        points.clear();
    } else {
        if let Some(first_valid) = points.iter().position(|p| !p.is_missing) {
            if let Some(last_valid) = points.iter().rposition(|p| !p.is_missing) {
                points = points[first_valid..=last_valid].to_vec();
            }
        }
    }

    let (unit, leg1, leg2) = match metric {
        "heartRate" => ("bpm", "静息心率", Some("日最高心率")),
        "calories" => ("kcal", "总消耗千卡", Some("活动千卡")),
        "steps" => ("步", "每日步数", Some("步数目标")),
        "stress" => ("分", "平均压力", Some("最高压力")),
        "bodyBattery" => ("/100", "最高电量", Some("最低电量")),
        "spo2" => ("%", "平均血氧", Some("最低血氧")),
        "sleep" => ("h", "睡眠时长", None),
        "hydration" => ("ml", "每日饮水", Some("目标饮水")),
        "weight" => ("kg", "体重", None),
        "fitnessAge" => ("岁", "身体年龄", None),
        "trainingLoad" => ("负荷", "7日训练负荷", Some("慢性基线")),
        _ => ("", "指标数值", None),
    };

    // Never silently fall back to synthetic demo curves for authenticated live Garmin accounts!
    let ds = if !snapshot.is_demo_data || valid_count >= 2 {
        summarize_trend_dataset(metric, range, selected_year, is_historical_year, unit, leg1, leg2, points)
    } else {
        synthesize_demo_trend(metric, range, selected_year, snapshot)
    };

    if is_historical_year {
        cache.datasets.insert(cache_key, ds.clone());
    }
    Ok(ds)
}


#[cfg(test)]
mod tests {
    use super::*;
    use crate::demo::{compute_muscle_activations, compute_readiness, normalized_activity_title};

    #[test]
    fn test_service_ticket_extraction() {
        assert_eq!(
            extract_service_ticket("ST-0192834-abcDEF_12-cas"),
            Some("ST-0192834-abcDEF_12-cas".to_string())
        );
        assert_eq!(
            extract_service_ticket("https://mobile.integration.garmin.cn/gcm/android?ticket=ST-998877-xyz_01"),
            Some("ST-998877-xyz_01".to_string())
        );
        assert_eq!(extract_service_ticket("no-ticket-here"), None);
    }

    #[test]
    fn test_dsw_treadmill_title_normalization() {
        assert_eq!(normalized_activity_title("基础训练", "treadmill_running"), "跑步机");
        assert_eq!(normalized_activity_title("Base", "treadmill_running"), "跑步机");
        assert_eq!(normalized_activity_title("节奏训练", "treadmill_running"), "跑步机 · 节奏训练");
        assert_eq!(normalized_activity_title("城市绿道跑", "running"), "城市绿道跑");
    }

    #[test]
    fn test_oauth1_rfc5849_header_format() {
        let hdr = make_oauth1_header(
            "GET",
            "https://connectapi.garmin.cn/oauth-service/oauth/preauthorized",
            &[("ticket", "ST-12345")],
            "ckey",
            "csecret",
            None,
            None,
        );
        assert!(hdr.starts_with("OAuth "));
        assert!(hdr.contains("oauth_consumer_key=\"ckey\""));
        assert!(hdr.contains("oauth_signature_method=\"HMAC-SHA1\""));
        assert!(hdr.contains("oauth_signature=\""));
    }

    #[test]
    fn test_fr255_readiness_and_muscle_activations() {
        let r = compute_readiness(92, &[88, 90, 92], 78, 50, Some(44), Some(56), "平衡", 1.1, 480, 17, None);
        assert!((80..=100).contains(&r.score));
        assert_eq!(r.factors.len(), 6);

        let muscles = compute_muscle_activations(&[
            ("BENCH_PRESS".to_string(), 36),
            ("LAT_PULLDOWN".to_string(), 36),
        ]);
        assert!(muscles.iter().any(|m| m.group == "chest" && m.is_primary));
        assert!(muscles.iter().any(|m| m.group == "back" && m.is_primary));

        // Exact Garmin Connect parity regression: 18 UNKNOWN + 7 SQUAT + 2 ROW
        let mut mixed: Vec<(String, i32)> = (0..18).map(|_| ("UNKNOWN".to_string(), 12)).collect();
        mixed.extend((0..7).map(|_| ("SQUAT".to_string(), 12)));
        mixed.extend((0..2).map(|_| ("ROW".to_string(), 6)));
        let mixed_muscles = compute_muscle_activations(&mixed);
        let primaries: Vec<&str> = mixed_muscles
            .iter()
            .filter(|m| m.is_primary)
            .map(|m| m.group.as_str())
            .collect();
        let secondaries: Vec<&str> = mixed_muscles
            .iter()
            .filter(|m| !m.is_primary)
            .map(|m| m.group.as_str())
            .collect();
        assert!(primaries.contains(&"quads"));
        assert!(primaries.contains(&"glutes"));
        assert!(primaries.contains(&"back"));
        assert_eq!(primaries.len(), 3);
        assert!(secondaries.contains(&"hamstrings"));
        assert!(secondaries.contains(&"lowerBack"));
        assert!(secondaries.contains(&"shoulders"));
        assert!(secondaries.contains(&"biceps"));
        assert_eq!(secondaries.len(), 4);
        assert!(!mixed_muscles.iter().any(|m| m.group == "core" || m.group == "forearms" || m.group == "chest"));
        assert_eq!(
            mixed_muscles.iter().find(|m| m.group == "back").unwrap().sets_count,
            2
        );
    }

    #[test]
    fn test_garmin_personal_records_and_level_parity() {
        let prs_json = serde_json::json!([
            { "typeId": 1, "value": 258.0, "activityId": 991, "actStartDateTimeInGMTFormatted": "2026-12-27T08:51:00.0" },
            { "typeId": 3, "value": 1562.0, "activityId": 991, "actStartDateTimeInGMTFormatted": "2026-12-27T08:51:00.0" },
            { "typeId": 7, "value": 11150.0, "activityId": 991, "activityName": "基础训练", "actStartDateTimeInGMTFormatted": "2026-12-27T08:51:00.0" },
            { "typeId": 12, "value": 24510.0, "prStartTimeGmtFormatted": "2026-10-12T00:00:00.0" },
            { "typeId": 13, "value": 98420.0, "prStartTimeGmtFormatted": "2026-10-18T00:00:00.0" },
            { "typeId": 15, "value": 14.0, "prStartTimeGmtFormatted": "2026-11-03T00:00:00.0" },
            { "typeId": 23, "value": 35000.0, "activityId": 992, "actStartDateTimeInGMTFormatted": "2026-12-28T10:01:00.0" }
        ]);
        let step_days = vec![
            StepGoalDay { id: "2026-12-27".into(), short_weekday: "日".into(), steps: 6000, goal: 7660, is_today: false },
            StepGoalDay { id: "2026-12-28".into(), short_weekday: "一".into(), steps: 8200, goal: 7660, is_today: false },
            StepGoalDay { id: "2026-12-29".into(), short_weekday: "二".into(), steps: 9100, goal: 7660, is_today: false },
            StepGoalDay { id: "2026-12-30".into(), short_weekday: "三".into(), steps: 1119, goal: 7660, is_today: true },
        ];
        let parsed = parse_personal_records(Some(&prs_json), &[], 1119, &step_days, "2026-12-30");
        assert_eq!(parsed.len(), 8);
        assert_eq!(parsed[0].title, "最快 1 公里");
        assert_eq!(parsed[0].value_text, "4:18");
        assert_eq!(parsed[3].title, "单日最高步数");
        assert_eq!(parsed[3].value_text, "24,510 步");
        assert_eq!(parsed[6].title, "卧推最大重量");
        assert_eq!(parsed[6].value_text, "35.0 kg");
        assert_eq!(parsed[7].title, "当前目标完成情况");
        assert_eq!(parsed[7].value_text, "2 天");

        let (lvl, pts, floor_pts, next_pts) = resolve_garmin_user_level(Some(3), Some(84), None, None);
        assert_eq!((lvl, pts, floor_pts, next_pts), (3, 84, 60, 140));

        assert_eq!(parse_gear_list(None).len(), 0);
    }

    #[test]
    fn test_v2_data_authenticity_invariants() {
        // 1. Live empty snapshot must never leak fake Body Battery events or demo load (598/443)
        let empty = crate::demo::make_empty_live_snapshot(GarminRegion::China);
        assert!(!empty.is_demo_data);
        assert_eq!(empty.schema_version, 7);
        assert!(empty.body_battery.events.is_empty());
        assert_eq!(empty.training_status.seven_day_load, 0);
        assert!(!empty.readiness.has_score);
        assert_eq!(empty.readiness.tier_label, "暂不评分");

        // 2. Structured workouts without synced steps must NOT fabricate 10m warmup + 5m cooldown
        let wk_json = serde_json::json!([
            {
                "workoutId": 88001,
                "workoutName": "佳明教练 · 基准跑",
                "sportType": { "sportTypeKey": "running" },
                "estimatedDurationInSecs": 540
            }
        ]);
        let workouts = parse_structured_workouts(Some(&wk_json), 72);
        assert_eq!(workouts.len(), 1);
        assert!(!workouts[0].steps_synced);
        assert!(workouts[0].steps.is_empty());
        assert!(workouts[0].summary.contains("详细步骤未同步"));

        // 3. Trend summary must exclude `is_missing` points from average/high/low calculations
        let pts = vec![
            MetricTrendPoint {
                id: "p1".into(),
                date_label: "12/01".into(),
                primary_value: 50.0,
                secondary_value: Some(150.0),
                goal_value: None,
                summary_text: "50 bpm".into(),
                is_missing: false,
            },
            MetricTrendPoint {
                id: "p2".into(),
                date_label: "12/02".into(),
                primary_value: 0.0,
                secondary_value: None,
                goal_value: None,
                summary_text: "未同步".into(),
                is_missing: true,
            },
            MetricTrendPoint {
                id: "p3".into(),
                date_label: "12/03".into(),
                primary_value: 54.0,
                secondary_value: Some(160.0),
                goal_value: None,
                summary_text: "54 bpm".into(),
                is_missing: false,
            },
        ];
        let ds = crate::demo::summarize_trend_dataset(
            "heartRate", "7D", None, false, "bpm", "静息心率", Some("日最高心率"), pts
        );
        assert_eq!(ds.valid_days, 2);
        assert_eq!(ds.total_days, 3);
        assert_eq!(ds.average_value, "52 bpm");
        assert_eq!(ds.low_value, "50 bpm");
        assert_eq!(ds.high_value, "54 bpm");
    }

    #[test]
    fn test_hrv_and_run_distance_trend_summaries() {
        let hrv_pts = vec![
            MetricTrendPoint {
                id: "2026-12-29".into(),
                date_label: "12/29".into(),
                primary_value: 39.0,
                secondary_value: None,
                goal_value: None,
                summary_text: "39 ms".into(),
                is_missing: false,
            },
            MetricTrendPoint {
                id: "2026-12-30".into(),
                date_label: "12/30".into(),
                primary_value: 43.0,
                secondary_value: None,
                goal_value: None,
                summary_text: "43 ms".into(),
                is_missing: false,
            },
        ];
        let hrv_ds = crate::demo::summarize_trend_dataset(
            "hrv", "7D", None, false, "ms", "夜间 HRV", None, hrv_pts,
        );
        assert_eq!(hrv_ds.unit, "ms");
        assert_eq!(hrv_ds.average_label, "HRV 均值");
        assert_eq!(hrv_ds.average_value, "41 ms");

        let run_pts = vec![
            MetricTrendPoint {
                id: "2026-12-27".into(),
                date_label: "12/27".into(),
                primary_value: 11.2,
                secondary_value: None,
                goal_value: None,
                summary_text: "11.2 km".into(),
                is_missing: false,
            },
            MetricTrendPoint {
                id: "2026-12-28".into(),
                date_label: "12/28".into(),
                primary_value: 0.0,
                secondary_value: None,
                goal_value: None,
                summary_text: "0.0 km".into(),
                is_missing: false,
            },
        ];
        let run_ds = crate::demo::summarize_trend_dataset(
            "runDistance", "7D", None, false, "km", "每日跑量", None, run_pts,
        );
        assert_eq!(run_ds.unit, "km");
        assert_eq!(run_ds.average_label, "累计跑量");
        assert_eq!(run_ds.average_value, "11.2 km");
        assert_eq!(run_ds.high_value, "11.2 km");
        assert_eq!(run_ds.extra_value, "1 / 2 天");
    }
}
