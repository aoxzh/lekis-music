//! 基于 HTTP 的无 NAS 多设备同步通道（阶段 D1，对接 `lekis-node` 的 `/api/sync/v1/*`）。
//!
//! 协议约定：
//! - `POST <base>/api/sync/v1/push`：`{ "device_id": "...", "ops": [SyncOp...] }`
//! - `POST <base>/api/sync/v1/pull`：`{ "device_id": "...", "since": [["dev", Hlc], ...] }`
//!   返回 `{ "ops": [SyncOp...] }`
//! - 鉴权：携带 `Authorization: Bearer <token>` 请求头（与 `lekis-node` 的 `LEKIS_API_TOKEN` 一致）。

use crate::{Hlc, SyncChannel, SyncOp};
use async_trait::async_trait;
use lekis_types::{ErrorCode, LekisError, Result};
use serde::{Deserialize, Serialize};
use std::time::Duration;

/// 推送请求体。
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct HttpPushRequest {
    /// 发送方设备 ID。
    pub device_id: String,
    /// 本次追加的操作列表。
    pub ops: Vec<SyncOp>,
}

/// 推送响应体。
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct HttpPushResponse {
    /// 服务端接收写入的操作条数。
    pub accepted: usize,
}

/// 拉取请求体。
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct HttpPullRequest {
    /// 拉取方设备 ID（服务端会跳过该设备自己推送的操作）。
    pub device_id: String,
    /// 按远端设备记录的游标 `(device_id, last_hlc)`。
    pub since: Vec<(String, Hlc)>,
}

/// 拉取响应体。
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct HttpPullResponse {
    /// 增量操作列表（按 HLC 升序）。
    pub ops: Vec<SyncOp>,
}

/// 对接 `lekis-node` `/api/sync/v1/*` 的 HTTP 同步通道。
#[derive(Debug, Clone)]
pub struct HttpSyncChannel {
    channel_name: String,
    base_url: String,
    token: String,
    device_id: String,
    client: reqwest::Client,
}

impl HttpSyncChannel {
    /// 创建 HTTP 同步通道（`base_url` 如 `https://node.example.com` 或 `http://192.168.1.10:4533`）。
    pub fn new(
        base_url: impl Into<String>,
        token: impl Into<String>,
        device_id: impl Into<String>,
    ) -> Result<Self> {
        let base_url = base_url.into().trim().trim_end_matches('/').to_string();
        if !base_url.starts_with("http://") && !base_url.starts_with("https://") {
            return Err(LekisError::invalid(
                "sync server URL must start with http:// or https://",
            ));
        }
        let device_id = device_id.into();
        if device_id.trim().is_empty() {
            return Err(LekisError::invalid("sync device_id must not be empty"));
        }
        let client = reqwest::Client::builder()
            .timeout(Duration::from_secs(30))
            .build()
            .map_err(|e| LekisError::internal(format!("build sync http client: {e}")))?;
        let channel_name = format!("http:{base_url}");
        Ok(Self {
            channel_name,
            base_url,
            token: token.into(),
            device_id,
            client,
        })
    }

    fn map_status(status: reqwest::StatusCode, action: &str) -> LekisError {
        let code = match status.as_u16() {
            401 | 403 => ErrorCode::Auth,
            404 => ErrorCode::NotFound,
            429 => ErrorCode::RateLimited,
            400 | 422 => ErrorCode::InvalidArgument,
            _ => ErrorCode::Network,
        };
        LekisError::new(
            code,
            format!("sync {action} failed with HTTP {}", status.as_u16()),
        )
    }
}

#[async_trait]
impl SyncChannel for HttpSyncChannel {
    fn name(&self) -> &str {
        &self.channel_name
    }

    async fn push(&self, ops: &[SyncOp]) -> Result<()> {
        if ops.is_empty() {
            return Ok(());
        }
        let url = format!("{}/api/sync/v1/push", self.base_url);
        let body = HttpPushRequest {
            device_id: self.device_id.clone(),
            ops: ops.to_vec(),
        };
        let mut req = self.client.post(&url).json(&body);
        if !self.token.is_empty() {
            req = req.bearer_auth(&self.token);
        }
        let resp = req
            .send()
            .await
            .map_err(|e| LekisError::new(ErrorCode::Network, format!("sync push error: {e}")))?;
        if !resp.status().is_success() {
            return Err(Self::map_status(resp.status(), "push"));
        }
        Ok(())
    }

    async fn pull(&self, since: &[(String, Hlc)]) -> Result<Vec<SyncOp>> {
        let url = format!("{}/api/sync/v1/pull", self.base_url);
        let body = HttpPullRequest {
            device_id: self.device_id.clone(),
            since: since.to_vec(),
        };
        let mut req = self.client.post(&url).json(&body);
        if !self.token.is_empty() {
            req = req.bearer_auth(&self.token);
        }
        let resp = req
            .send()
            .await
            .map_err(|e| LekisError::new(ErrorCode::Network, format!("sync pull error: {e}")))?;
        if !resp.status().is_success() {
            return Err(Self::map_status(resp.status(), "pull"));
        }
        let payload: HttpPullResponse = resp
            .json()
            .await
            .map_err(|e| LekisError::new(ErrorCode::Decode, format!("sync pull decode: {e}")))?;
        Ok(payload.ops)
    }
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod tests {
    use super::*;
    use crate::EntityKind;
    use std::collections::BTreeMap;
    use std::sync::{Arc, Mutex};
    use tokio::io::{AsyncReadExt, AsyncWriteExt};
    use tokio::net::TcpListener;

    #[derive(Debug, Clone)]
    struct RecordedRequest {
        method: String,
        path: String,
        authorization: Option<String>,
    }

    #[derive(Default)]
    struct MockServerState {
        expected_token: Option<String>,
        forced_status: Option<(u16, String)>,
        corrupt_pull_json: bool,
        ops: Vec<(String, SyncOp)>,
        requests: Vec<RecordedRequest>,
    }

    async fn read_http_request(
        stream: &mut tokio::net::TcpStream,
    ) -> Option<(String, String, BTreeMap<String, String>, Vec<u8>)> {
        let mut buf = Vec::new();
        let mut tmp = [0u8; 2048];
        let header_end = loop {
            let n = stream.read(&mut tmp).await.ok()?;
            if n == 0 {
                return None;
            }
            buf.extend_from_slice(&tmp[..n]);
            if let Some(pos) = buf.windows(4).position(|w| w == b"\r\n\r\n") {
                break pos + 4;
            }
        };
        let header_str = String::from_utf8_lossy(&buf[..header_end]).to_string();
        let mut lines = header_str.split("\r\n");
        let request_line = lines.next()?;
        let mut parts = request_line.split_whitespace();
        let method = parts.next()?.to_string();
        let path = parts.next()?.to_string();
        let mut headers = BTreeMap::new();
        for line in lines {
            if let Some((k, v)) = line.split_once(':') {
                headers.insert(k.trim().to_ascii_lowercase(), v.trim().to_string());
            }
        }
        let content_length = headers
            .get("content-length")
            .and_then(|v| v.parse::<usize>().ok())
            .unwrap_or(0);
        let mut body = buf[header_end..].to_vec();
        while body.len() < content_length {
            let n = stream.read(&mut tmp).await.ok()?;
            if n == 0 {
                break;
            }
            body.extend_from_slice(&tmp[..n]);
        }
        body.truncate(content_length);
        Some((method, path, headers, body))
    }

    async fn spawn_mock_server(
        state: Arc<Mutex<MockServerState>>,
    ) -> (String, tokio::task::JoinHandle<()>) {
        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let addr = listener.local_addr().unwrap();
        let handle = tokio::spawn(async move {
            while let Ok((mut stream, _)) = listener.accept().await {
                let state = state.clone();
                tokio::spawn(async move {
                    let Some((method, path, headers, body)) = read_http_request(&mut stream).await
                    else {
                        return;
                    };
                    let auth = headers.get("authorization").cloned();
                    let (status, reason, resp_body) = {
                        let mut guard = state.lock().unwrap();
                        guard.requests.push(RecordedRequest {
                            method: method.clone(),
                            path: path.clone(),
                            authorization: auth.clone(),
                        });
                        if let Some((code, body)) = guard.forced_status.clone() {
                            (code, "FORCED", body)
                        } else if let Some(expected) = guard.expected_token.clone() {
                            let wanted = format!("Bearer {expected}");
                            if auth.as_deref() != Some(wanted.as_str()) {
                                (401, "Unauthorized", r#"{"error":"unauthorized"}"#.into())
                            } else {
                                handle_sync_request(&mut guard, &method, &path, &body)
                            }
                        } else {
                            handle_sync_request(&mut guard, &method, &path, &body)
                        }
                    };
                    let resp = format!(
                        "HTTP/1.1 {status} {reason}\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{}",
                        resp_body.len(),
                        resp_body
                    );
                    let _ = stream.write_all(resp.as_bytes()).await;
                    let _ = stream.shutdown().await;
                });
            }
        });
        (format!("http://{addr}"), handle)
    }

    fn handle_sync_request(
        state: &mut MockServerState,
        method: &str,
        path: &str,
        body: &[u8],
    ) -> (u16, &'static str, String) {
        if method != "POST" {
            return (405, "Method Not Allowed", "{}".into());
        }
        match path {
            "/api/sync/v1/push" => {
                let Ok(req) = serde_json::from_slice::<HttpPushRequest>(body) else {
                    return (400, "Bad Request", r#"{"error":"bad push payload"}"#.into());
                };
                let accepted = req.ops.len();
                for op in req.ops {
                    state.ops.push((req.device_id.clone(), op));
                }
                let resp = serde_json::to_string(&HttpPushResponse { accepted }).unwrap();
                (200, "OK", resp)
            }
            "/api/sync/v1/pull" => {
                if state.corrupt_pull_json {
                    return (200, "OK", "{not valid json".into());
                }
                let Ok(req) = serde_json::from_slice::<HttpPullRequest>(body) else {
                    return (400, "Bad Request", r#"{"error":"bad pull payload"}"#.into());
                };
                let cursors: BTreeMap<String, Hlc> = req.since.into_iter().collect();
                let mut matched: Vec<SyncOp> = state
                    .ops
                    .iter()
                    .filter(|(sender, op)| {
                        sender != &req.device_id
                            && cursors
                                .get(&op.hlc.device)
                                .is_none_or(|cursor| &op.hlc > cursor)
                    })
                    .map(|(_, op)| op.clone())
                    .collect();
                matched.sort_by(|a, b| a.hlc.cmp(&b.hlc));
                let resp = serde_json::to_string(&HttpPullResponse { ops: matched }).unwrap();
                (200, "OK", resp)
            }
            _ => (404, "Not Found", r#"{"error":"not found"}"#.into()),
        }
    }

    fn sample_op(device: &str, wall_ms: i64, counter: u32, entity_id: &str, val: bool) -> SyncOp {
        SyncOp {
            hlc: Hlc {
                wall_ms,
                counter,
                device: device.into(),
            },
            entity: EntityKind::TrackState,
            entity_id: entity_id.into(),
            field: "loved".into(),
            value: Some(serde_json::json!(val)),
        }
    }

    #[test]
    fn constructor_validates_inputs_and_normalizes_channel_name() {
        for bad_url in ["", "   ", "ftp://sync.example.com", "sync.example.com:4533"] {
            let err = HttpSyncChannel::new(bad_url, "tok", "dev-a").unwrap_err();
            assert_eq!(err.code, ErrorCode::InvalidArgument, "url={bad_url:?}");
        }
        for bad_dev in ["", "   "] {
            let err = HttpSyncChannel::new("http://127.0.0.1:4533", "tok", bad_dev).unwrap_err();
            assert_eq!(err.code, ErrorCode::InvalidArgument, "dev={bad_dev:?}");
        }

        let ch = HttpSyncChannel::new("  https://node.example.com///  ", "tok", "dev-a").unwrap();
        assert_eq!(ch.name(), "http:https://node.example.com");
    }

    #[tokio::test]
    async fn push_empty_ops_is_noop_without_hitting_network() {
        let state = Arc::new(Mutex::new(MockServerState::default()));
        let (base_url, handle) = spawn_mock_server(state.clone()).await;

        let ch = HttpSyncChannel::new(base_url, "secret", "dev-a").unwrap();
        ch.push(&[]).await.unwrap();

        assert!(
            state.lock().unwrap().requests.is_empty(),
            "empty push must not send an HTTP request"
        );
        handle.abort();
    }

    #[tokio::test]
    async fn push_pull_auth_and_incremental_cursor_persistence() {
        let state = Arc::new(Mutex::new(MockServerState {
            expected_token: Some("top-secret-token".into()),
            ..Default::default()
        }));
        let (base_url, handle) = spawn_mock_server(state.clone()).await;

        let ch_a = HttpSyncChannel::new(&base_url, "top-secret-token", "dev-a").unwrap();
        let ch_b = HttpSyncChannel::new(&base_url, "top-secret-token", "dev-b").unwrap();

        // Push initial batch from device A out of order; pull should return HLC-sorted ops.
        let op2 = sample_op("dev-a", 2_000, 0, "uid:2", true);
        let op1 = sample_op("dev-a", 1_000, 0, "uid:1", true);
        let op3 = sample_op("dev-a", 2_000, 1, "uid:3", false);
        ch_a.push(&[op2.clone(), op1.clone(), op3.clone()])
            .await
            .unwrap();

        // Device A pulling must not see its own pushed ops.
        assert!(ch_a.pull(&[]).await.unwrap().is_empty());

        // Device B initial pull with empty cursor receives all 3 ops in HLC ascending order.
        let pulled_first = ch_b.pull(&[]).await.unwrap();
        assert_eq!(pulled_first, vec![op1.clone(), op2.clone(), op3.clone()]);

        // Persist device B's cursor per remote device and re-pull -> 0 incremental ops.
        let mut cursors: BTreeMap<String, Hlc> = BTreeMap::new();
        for op in &pulled_first {
            cursors
                .entry(op.hlc.device.clone())
                .and_modify(|cur| {
                    if op.hlc > *cur {
                        *cur = op.hlc.clone();
                    }
                })
                .or_insert_with(|| op.hlc.clone());
        }
        let cursor_vec: Vec<(String, Hlc)> = cursors
            .iter()
            .map(|(k, v)| (k.clone(), v.clone()))
            .collect();
        assert!(ch_b.pull(&cursor_vec).await.unwrap().is_empty());

        // Device A pushes 2 newer ops; device B pulls using persisted cursor and receives only delta.
        let op4 = sample_op("dev-a", 3_000, 0, "uid:4", true);
        let op5 = sample_op("dev-a", 3_500, 0, "uid:1", false);
        ch_a.push(&[op4.clone(), op5.clone()]).await.unwrap();

        let pulled_delta = ch_b.pull(&cursor_vec).await.unwrap();
        assert_eq!(pulled_delta, vec![op4, op5]);

        // Verify every request used POST to `/api/sync/v1/*` with the expected Bearer header.
        let reqs = state.lock().unwrap().requests.clone();
        assert!(!reqs.is_empty());
        assert!(reqs.iter().all(|r| {
            r.method == "POST"
                && (r.path == "/api/sync/v1/push" || r.path == "/api/sync/v1/pull")
                && r.authorization.as_deref() == Some("Bearer top-secret-token")
        }));

        handle.abort();
    }

    #[tokio::test]
    async fn empty_token_omits_authorization_header() {
        let state = Arc::new(Mutex::new(MockServerState::default()));
        let (base_url, handle) = spawn_mock_server(state.clone()).await;

        let ch = HttpSyncChannel::new(&base_url, "", "dev-a").unwrap();
        ch.push(&[sample_op("dev-a", 1_000, 0, "uid:1", true)])
            .await
            .unwrap();
        let _ = ch.pull(&[]).await.unwrap();

        let reqs = state.lock().unwrap().requests.clone();
        assert_eq!(reqs.len(), 2);
        assert!(reqs.iter().all(|r| r.authorization.is_none()));
        handle.abort();
    }

    #[tokio::test]
    async fn auth_and_http_error_status_codes_map_to_lekis_error_codes() {
        let state = Arc::new(Mutex::new(MockServerState {
            expected_token: Some("expected-secret".into()),
            ..Default::default()
        }));
        let (base_url, handle) = spawn_mock_server(state.clone()).await;

        // Wrong token -> 401 -> ErrorCode::Auth on both push and pull.
        let unauth = HttpSyncChannel::new(&base_url, "wrong-secret", "dev-a").unwrap();
        let op = sample_op("dev-a", 1_000, 0, "uid:1", true);
        assert_eq!(
            unauth
                .push(std::slice::from_ref(&op))
                .await
                .unwrap_err()
                .code,
            ErrorCode::Auth
        );
        assert_eq!(unauth.pull(&[]).await.unwrap_err().code, ErrorCode::Auth);

        let authed = HttpSyncChannel::new(&base_url, "expected-secret", "dev-a").unwrap();
        for (status, expected_code) in [
            (400u16, ErrorCode::InvalidArgument),
            (401, ErrorCode::Auth),
            (403, ErrorCode::Auth),
            (404, ErrorCode::NotFound),
            (422, ErrorCode::InvalidArgument),
            (429, ErrorCode::RateLimited),
            (500, ErrorCode::Network),
            (503, ErrorCode::Network),
        ] {
            state.lock().unwrap().forced_status = Some((status, "{}".into()));
            let push_err = authed.push(std::slice::from_ref(&op)).await.unwrap_err();
            assert_eq!(push_err.code, expected_code, "push status {status}");
            let pull_err = authed.pull(&[]).await.unwrap_err();
            assert_eq!(pull_err.code, expected_code, "pull status {status}");
        }

        handle.abort();
    }

    #[tokio::test]
    async fn pull_malformed_json_returns_decode_error() {
        let state = Arc::new(Mutex::new(MockServerState {
            corrupt_pull_json: true,
            ..Default::default()
        }));
        let (base_url, handle) = spawn_mock_server(state).await;

        let ch = HttpSyncChannel::new(&base_url, "", "dev-a").unwrap();
        let err = ch.pull(&[]).await.unwrap_err();
        assert_eq!(err.code, ErrorCode::Decode);

        handle.abort();
    }

    #[tokio::test]
    async fn unreachable_endpoint_returns_network_error() {
        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let closed_addr = listener.local_addr().unwrap();
        drop(listener);

        let ch = HttpSyncChannel::new(format!("http://{closed_addr}"), "tok", "dev-a").unwrap();
        let op = sample_op("dev-a", 1_000, 0, "uid:1", true);
        assert_eq!(ch.push(&[op]).await.unwrap_err().code, ErrorCode::Network);
        assert_eq!(ch.pull(&[]).await.unwrap_err().code, ErrorCode::Network);
    }
}
