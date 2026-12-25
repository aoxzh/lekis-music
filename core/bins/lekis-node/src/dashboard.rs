//! 轻量自包含 HTML Web 管理与状态面板（`/`、`/admin/status`、`/admin/scan`）。
//!
//! 全部路由均受 [`crate::auth::require_admin_auth`] 保护（支持浏览器 HTTP Basic Auth、
//! `Authorization: Bearer` 与 `X-Lekis-Token`）。页面零外部资源依赖，所有动态文本均经过
//! HTML 转义，且绝不在页面或状态接口中回显密码 / API token。

use crate::datetime::iso8601_ms;
use crate::{opensubsonic, scan, ApiError, AppState};
use axum::extract::State;
use axum::http::header;
use axum::response::{Html, IntoResponse, Response};
use axum::routing::{get, post};
use axum::{Json, Router};
use serde::Serialize;
use serde_json::{json, Value};
use std::fmt::Write as _;

/// 面板与 `/admin/status` 共用的状态快照。
#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
struct DashboardSnapshot {
    version: &'static str,
    device_name: String,
    uptime_secs: u64,
    library: LibraryStats,
    scan: ScanSummary,
    sources: Vec<SourceSummary>,
    sync_hub: SyncHubSummary,
    opensubsonic: OpenSubsonicInfo,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
struct LibraryStats {
    tracks: u64,
    albums: u64,
    artists: u64,
    loved: u64,
    playlists: usize,
    last_modified_ms: i64,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
struct ScanSummary {
    scanning: bool,
    done: u64,
    total: u64,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
struct SourceSummary {
    id: i64,
    name: String,
    kind: String,
    enabled: bool,
    location: String,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
struct SyncHubSummary {
    protocol_version: u32,
    format: &'static str,
    endpoint: &'static str,
    device_count: usize,
    devices: Vec<String>,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
struct OpenSubsonicInfo {
    endpoint: &'static str,
    api_version: &'static str,
    username: String,
    transcoding_available: bool,
}

/// 统计同步中枢目录里已推送过日志的设备列表。
fn inspect_sync_devices(sync_dir: &std::path::Path) -> Vec<String> {
    let root = sync_dir.join(".lekis").join("sync");
    let Ok(entries) = std::fs::read_dir(root) else {
        return Vec::new();
    };
    let mut devices = Vec::new();
    for entry in entries.flatten() {
        if entry.path().is_dir() {
            let name = entry.file_name().to_string_lossy().to_string();
            if !name.starts_with('.') {
                devices.push(name);
            }
        }
    }
    devices.sort();
    devices
}

/// 采集当前节点状态快照。
async fn collect_snapshot(state: &AppState) -> lekis_types::Result<DashboardSnapshot> {
    let tracks = state.core.count_tracks().await?;
    let albums = state.core.count_albums().await?;
    let artists = state.core.count_artists().await?;
    let loved = state.core.count_loved().await?;
    let playlists = state.core.list_playlists().await?.len();
    let last_modified_ms = opensubsonic::library_last_modified_ms(&state.library_db_path).await;

    let sources = state
        .core
        .list_sources()
        .await?
        .into_iter()
        .map(|s| {
            let location = if !s.addresses.is_empty() {
                s.addresses.join(", ")
            } else {
                s.root_path
            };
            SourceSummary {
                id: s.id.map_or(0, |id| id.0),
                name: s.name,
                kind: format!("{:?}", s.kind),
                enabled: s.enabled,
                location,
            }
        })
        .collect();

    let (done, total) = state.scan.progress();
    let devices = inspect_sync_devices(&state.sync_dir);

    Ok(DashboardSnapshot {
        version: env!("CARGO_PKG_VERSION"),
        device_name: state.core.config().device_name.clone(),
        uptime_secs: state.started_at.elapsed().as_secs(),
        library: LibraryStats {
            tracks,
            albums,
            artists,
            loved,
            playlists,
            last_modified_ms,
        },
        scan: ScanSummary {
            scanning: state.scan.scanning(),
            done,
            total,
        },
        sources,
        sync_hub: SyncHubSummary {
            protocol_version: 1,
            format: "cbor+zstd",
            endpoint: "/api/sync/v1",
            device_count: devices.len(),
            devices,
        },
        opensubsonic: OpenSubsonicInfo {
            endpoint: "/rest",
            api_version: "1.16.1",
            username: state.auth.subsonic_user().to_string(),
            transcoding_available: opensubsonic::ffmpeg_available(),
        },
    })
}

/// HTML 特殊字符转义（防 XSS）。
pub(crate) fn escape_html(input: &str) -> String {
    let mut out = String::with_capacity(input.len());
    for ch in input.chars() {
        match ch {
            '&' => out.push_str("&amp;"),
            '<' => out.push_str("&lt;"),
            '>' => out.push_str("&gt;"),
            '"' => out.push_str("&quot;"),
            '\'' => out.push_str("&#39;"),
            other => out.push(other),
        }
    }
    out
}

fn render_html(snap: &DashboardSnapshot) -> String {
    let scan_badge = if snap.scan.scanning {
        if snap.scan.total > 0 {
            format!("Scanning ({}/{})", snap.scan.done, snap.scan.total)
        } else {
            format!("Scanning ({})", snap.scan.done)
        }
    } else {
        "Idle".to_string()
    };
    let last_modified = if snap.library.last_modified_ms > 0 {
        iso8601_ms(snap.library.last_modified_ms)
    } else {
        "Never".to_string()
    };

    let mut source_rows = String::new();
    if snap.sources.is_empty() {
        source_rows
            .push_str(r#"<tr><td colspan="4" class="muted">No sources configured yet.</td></tr>"#);
    } else {
        for src in &snap.sources {
            let status_class = if src.enabled { "ok" } else { "off" };
            let status_text = if src.enabled { "Enabled" } else { "Disabled" };
            let _ = write!(
                source_rows,
                r#"<tr><td>{}</td><td><code>{}</code></td><td><span class="pill {}">{}</span></td><td class="mono">{}</td></tr>"#,
                escape_html(&src.name),
                escape_html(&src.kind),
                status_class,
                status_text,
                escape_html(&src.location),
            );
        }
    }

    let sync_devices = if snap.sync_hub.devices.is_empty() {
        "No devices synced yet".to_string()
    } else {
        snap.sync_hub
            .devices
            .iter()
            .map(|d| escape_html(d))
            .collect::<Vec<_>>()
            .join(", ")
    };

    let transcode_label = if snap.opensubsonic.transcoding_available {
        "Available (ffmpeg detected)"
    } else {
        "Direct stream only (ffmpeg not found on PATH)"
    };

    format!(
        r#"<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>lekis-node · {device}</title>
<style>
:root {{ color-scheme: light dark; --bg: #0f1115; --card: #171a21; --fg: #e8ecf2; --muted: #939db0; --border: #272c38; --accent: #f97316; --ok: #22c55e; }}
@media (prefers-color-scheme: light) {{ :root {{ --bg: #f6f7f9; --card: #ffffff; --fg: #141820; --muted: #5c6576; --border: #e2e6ee; --accent: #ea580c; --ok: #16a34a; }} }}
* {{ box-sizing: border-box; }}
body {{ margin: 0; font-family: system-ui, -apple-system, Segoe UI, sans-serif; background: var(--bg); color: var(--fg); line-height: 1.5; }}
main {{ max-width: 960px; margin: 0 auto; padding: 28px 20px 48px; }}
header {{ display: flex; flex-wrap: wrap; justify-content: space-between; align-items: baseline; gap: 12px; margin-bottom: 24px; border-bottom: 1px solid var(--border); padding-bottom: 16px; }}
h1 {{ margin: 0; font-size: 1.4rem; letter-spacing: -0.02em; }}
h2 {{ margin: 0 0 12px; font-size: 1rem; color: var(--muted); text-transform: uppercase; letter-spacing: 0.06em; }}
.grid {{ display: grid; grid-template-columns: repeat(auto-fit, minmax(150px, 1fr)); gap: 12px; margin-bottom: 20px; }}
.card {{ background: var(--card); border: 1px solid var(--border); border-radius: 10px; padding: 16px; margin-bottom: 16px; }}
.stat-value {{ font-size: 1.7rem; font-weight: 700; font-variant-numeric: tabular-nums; }}
.stat-label {{ font-size: 0.82rem; color: var(--muted); }}
.muted {{ color: var(--muted); }}
.mono {{ font-family: ui-monospace, SFMono-Regular, Menlo, monospace; font-size: 0.88rem; word-break: break-all; }}
.row {{ display: flex; flex-wrap: wrap; justify-content: space-between; align-items: center; gap: 12px; }}
button {{ background: var(--accent); color: #fff; border: 0; border-radius: 8px; padding: 8px 16px; font-weight: 600; cursor: pointer; }}
button:disabled {{ opacity: 0.6; cursor: wait; }}
table {{ width: 100%; border-collapse: collapse; font-size: 0.9rem; }}
th, td {{ text-align: left; padding: 8px 10px; border-bottom: 1px solid var(--border); }}
th {{ color: var(--muted); font-weight: 600; }}
.pill {{ display: inline-block; padding: 2px 8px; border-radius: 999px; font-size: 0.78rem; font-weight: 600; }}
.pill.ok {{ background: color-mix(in srgb, var(--ok) 18%, transparent); color: var(--ok); }}
.pill.off {{ background: color-mix(in srgb, var(--muted) 20%, transparent); color: var(--muted); }}
dl {{ display: grid; grid-template-columns: max-content 1fr; gap: 6px 16px; margin: 0; font-size: 0.92rem; }}
dt {{ color: var(--muted); }}
dd {{ margin: 0; }}
</style>
</head>
<body>
<main>
  <header>
    <div>
      <h1>lekis-node <span class="muted">v{version}</span></h1>
      <div class="muted">Device: <strong>{device}</strong> &middot; Uptime: {uptime}s &middot; Last modified: {last_modified}</div>
    </div>
    <div class="row">
      <span id="scan-state" class="pill ok">{scan_badge}</span>
      <button id="rescan-btn" type="button">Trigger Rescan</button>
    </div>
  </header>

  <section class="grid" aria-label="Library Statistics">
    <div class="card"><div class="stat-value">{tracks}</div><div class="stat-label">Tracks</div></div>
    <div class="card"><div class="stat-value">{albums}</div><div class="stat-label">Albums</div></div>
    <div class="card"><div class="stat-value">{artists}</div><div class="stat-label">Artists</div></div>
    <div class="card"><div class="stat-value">{loved}</div><div class="stat-label">Loved</div></div>
    <div class="card"><div class="stat-value">{playlists}</div><div class="stat-label">Playlists</div></div>
  </section>

  <section class="card">
    <h2>Music Sources</h2>
    <table>
      <thead><tr><th>Name</th><th>Kind</th><th>Status</th><th>Location</th></tr></thead>
      <tbody>{source_rows}</tbody>
    </table>
    <div id="scan-msg" class="muted" style="margin-top:10px;font-size:0.86rem;"></div>
  </section>

  <section class="card">
    <h2>OpenSubsonic Connection Info</h2>
    <dl>
      <dt>Server Endpoint</dt><dd class="mono">{os_endpoint}</dd>
      <dt>API Version</dt><dd>{os_api} (OpenSubsonic enabled)</dd>
      <dt>Username</dt><dd class="mono">{os_user}</dd>
      <dt>Authentication</dt><dd>Subsonic salted token (<code>u+t+s</code>) or <code>apiKey</code> (secrets hidden)</dd>
      <dt>Server Transcoding</dt><dd>{transcode_label}</dd>
    </dl>
  </section>

  <section class="card">
    <h2>Sync Hub Status</h2>
    <dl>
      <dt>Endpoint</dt><dd class="mono">{sync_endpoint}</dd>
      <dt>Protocol</dt><dd>v{sync_proto} ({sync_format})</dd>
      <dt>Synced Devices ({sync_count})</dt><dd class="mono">{sync_devices}</dd>
    </dl>
  </section>
</main>
<script>
const btn = document.getElementById('rescan-btn');
const msg = document.getElementById('scan-msg');
const badge = document.getElementById('scan-state');
btn.addEventListener('click', async () => {{
  btn.disabled = true;
  msg.textContent = 'Starting scan...';
  try {{
    const res = await fetch('/admin/scan', {{ method: 'POST' }});
    const data = await res.json();
    if (!res.ok) throw new Error(data.message || ('HTTP ' + res.status));
    msg.textContent = 'Scan triggered for ' + data.started + ' enabled source(s).';
    if (data.scanning) badge.textContent = 'Scanning';
  }} catch (e) {{
    msg.textContent = 'Scan failed: ' + e.message;
  }} finally {{
    btn.disabled = false;
  }}
}});
</script>
</body>
</html>
"#,
        device = escape_html(&snap.device_name),
        version = escape_html(snap.version),
        uptime = snap.uptime_secs,
        last_modified = escape_html(&last_modified),
        scan_badge = escape_html(&scan_badge),
        tracks = snap.library.tracks,
        albums = snap.library.albums,
        artists = snap.library.artists,
        loved = snap.library.loved,
        playlists = snap.library.playlists,
        source_rows = source_rows,
        os_endpoint = escape_html(snap.opensubsonic.endpoint),
        os_api = escape_html(snap.opensubsonic.api_version),
        os_user = escape_html(&snap.opensubsonic.username),
        transcode_label = escape_html(transcode_label),
        sync_endpoint = escape_html(snap.sync_hub.endpoint),
        sync_proto = snap.sync_hub.protocol_version,
        sync_format = escape_html(snap.sync_hub.format),
        sync_count = snap.sync_hub.device_count,
        sync_devices = sync_devices,
    )
}

async fn index(State(state): State<AppState>) -> std::result::Result<Response, ApiError> {
    let snap = collect_snapshot(&state).await?;
    let html = render_html(&snap);
    let mut response = Html(html).into_response();
    response.headers_mut().insert(
        header::CACHE_CONTROL,
        axum::http::HeaderValue::from_static("no-store"),
    );
    Ok(response)
}

async fn admin_status(State(state): State<AppState>) -> std::result::Result<Json<Value>, ApiError> {
    let snap = collect_snapshot(&state).await?;
    Ok(Json(
        serde_json::to_value(snap).unwrap_or_else(|_| json!({})),
    ))
}

async fn admin_scan(State(state): State<AppState>) -> std::result::Result<Json<Value>, ApiError> {
    let started = scan::start_all(&state).await?;
    let (done, total) = state.scan.progress();
    Ok(Json(json!({
        "ok": true,
        "started": started,
        "scanning": state.scan.scanning(),
        "done": done,
        "total": total,
    })))
}

/// 组装 Web 管理面板路由（外层挂 [`crate::auth::require_admin_auth`]）。
pub(crate) fn router() -> Router<AppState> {
    Router::new()
        .route("/", get(index))
        .route("/admin/status", get(admin_status))
        .route("/admin/scan", post(admin_scan))
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod tests {
    use super::*;
    use axum::body::{to_bytes, Body};
    use axum::http::{Request, StatusCode};
    use base64::Engine as _;
    use tower::ServiceExt;

    #[test]
    fn html_escaping_neutralizes_script_injection() {
        assert_eq!(
            escape_html(r#"<script>alert("x" & 'y')</script>"#),
            "&lt;script&gt;alert(&quot;x&quot; &amp; &#39;y&#39;)&lt;/script&gt;"
        );
    }

    #[tokio::test]
    async fn dashboard_requires_auth_and_renders_stats_sources_and_hides_secrets() {
        let app = crate::test_support::test_app("dashboard");

        // Unauthenticated GET / -> 401 with Basic challenge.
        let resp = app
            .router
            .clone()
            .oneshot(Request::builder().uri("/").body(Body::empty()).unwrap())
            .await
            .unwrap();
        assert_eq!(resp.status(), StatusCode::UNAUTHORIZED);
        assert!(resp
            .headers()
            .get(header::WWW_AUTHENTICATE)
            .and_then(|v| v.to_str().ok())
            .is_some_and(|v| v.contains("Basic")));

        // Add a source with HTML metacharacters to test escaping.
        let music = app.root.join("music");
        std::fs::create_dir_all(&music).unwrap();
        app.core
            .add_source(lekis_types::SourceConfig {
                id: None,
                kind: lekis_types::SourceKind::Local,
                name: "<NAS & Friends>".into(),
                addresses: vec![music.to_string_lossy().into_owned()],
                root_path: String::new(),
                credential_ref: None,
                options: Default::default(),
                enabled: true,
            })
            .await
            .unwrap();

        // Authenticated via HTTP Basic Auth (Subsonic credentials).
        let basic = base64::engine::general_purpose::STANDARD
            .encode(format!("admin:{}", app.auth.subsonic_password()));
        let resp = app
            .router
            .clone()
            .oneshot(
                Request::builder()
                    .uri("/")
                    .header(header::AUTHORIZATION, format!("Basic {basic}"))
                    .body(Body::empty())
                    .unwrap(),
            )
            .await
            .unwrap();
        assert_eq!(resp.status(), StatusCode::OK);
        let html =
            String::from_utf8(to_bytes(resp.into_body(), 1 << 20).await.unwrap().to_vec()).unwrap();
        assert!(html.contains("lekis-node"));
        assert!(html.contains("&lt;NAS &amp; Friends&gt;"));
        assert!(!html.contains("<NAS & Friends>"));
        assert!(html.contains("OpenSubsonic Connection Info"));
        assert!(html.contains("Sync Hub Status"));
        assert!(html.contains("Trigger Rescan"));
        // Never leak secrets into HTML!
        assert!(!html.contains(app.auth.subsonic_password()));
        assert!(!html.contains(app.auth.api_token()));

        // Authenticated via Bearer token on /admin/status and POST /admin/scan.
        let status_resp = app
            .router
            .clone()
            .oneshot(
                Request::builder()
                    .uri("/admin/status")
                    .header(header::AUTHORIZATION, format!("Bearer {}", app.api_token))
                    .body(Body::empty())
                    .unwrap(),
            )
            .await
            .unwrap();
        assert_eq!(status_resp.status(), StatusCode::OK);
        let status_json: Value =
            serde_json::from_slice(&to_bytes(status_resp.into_body(), 1 << 20).await.unwrap())
                .unwrap();
        assert_eq!(status_json["sources"].as_array().unwrap().len(), 1);
        assert_eq!(status_json["opensubsonic"]["username"], "admin");

        let scan_resp = app
            .router
            .clone()
            .oneshot(
                Request::builder()
                    .method("POST")
                    .uri("/admin/scan")
                    .header("x-lekis-token", &app.api_token)
                    .body(Body::empty())
                    .unwrap(),
            )
            .await
            .unwrap();
        assert_eq!(scan_resp.status(), StatusCode::OK);
        let scan_json: Value =
            serde_json::from_slice(&to_bytes(scan_resp.into_body(), 1 << 20).await.unwrap())
                .unwrap();
        assert_eq!(scan_json["ok"], true);
        assert_eq!(scan_json["started"], 1);
    }
}
