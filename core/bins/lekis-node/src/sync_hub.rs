//! 无 NAS 场景的轻量多设备同步中枢（`/api/sync/v1/*`，阶段 D1）。
//!
//! 复用 `lekis-sync::NasFolderChannel`（基于 ADR-0004 的每设备独占写 `.log.zst` 分片），
//! 存放在 `<LEKIS_DATA_DIR>/sync-hub/.lekis/sync/<device_id>/` 下。

use crate::{ApiError, AppState};
use axum::extract::State;
use axum::routing::{get, post};
use axum::{Json, Router};
use lekis_sync::{
    HttpPullRequest, HttpPullResponse, HttpPushRequest, HttpPushResponse, NasFolderChannel,
    SyncChannel,
};
use lekis_types::LekisError;
use lekis_vfs::local::LocalVfs;
use serde_json::{json, Value};
use std::sync::Arc;

/// 校验设备 ID 合法且不包含路径穿越字符。
fn validate_device_id(id: &str) -> lekis_types::Result<&str> {
    let trimmed = id.trim();
    if trimmed.is_empty()
        || trimmed.len() > 128
        || trimmed.contains(['/', '\\', '.'])
        || !trimmed
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_')
    {
        return Err(LekisError::invalid(
            "invalid device_id: use 1-128 ASCII letters, digits, '-' or '_'",
        ));
    }
    Ok(trimmed)
}

fn open_channel(state: &AppState, device_id: &str) -> lekis_types::Result<NasFolderChannel> {
    let dir = state.sync_dir.as_path();
    std::fs::create_dir_all(dir)?;
    // `LEKIS_DATA_DIR` 允许配置为相对路径，而 `LocalVfs::new` 要求绝对路径。
    let abs_dir = if dir.is_absolute() {
        dir.to_path_buf()
    } else {
        std::env::current_dir()?.join(dir)
    };
    let vfs = Arc::new(LocalVfs::new(&abs_dir)?);
    Ok(NasFolderChannel::new(vfs, device_id.to_string()))
}

async fn status() -> Json<Value> {
    Json(json!({
        "ok": true,
        "protocol_version": 1,
        "format": "cbor+zstd",
    }))
}

async fn push(
    State(state): State<AppState>,
    Json(body): Json<HttpPushRequest>,
) -> Result<Json<HttpPushResponse>, ApiError> {
    let device_id = validate_device_id(&body.device_id)?;
    if body.ops.len() > 10_000 {
        return Err(LekisError::invalid("too many sync ops in a single push (max 10000)").into());
    }
    let count = body.ops.len();
    if count > 0 {
        let ch = open_channel(&state, device_id)?;
        ch.push(&body.ops).await?;
    }
    Ok(Json(HttpPushResponse { accepted: count }))
}

async fn pull(
    State(state): State<AppState>,
    Json(body): Json<HttpPullRequest>,
) -> Result<Json<HttpPullResponse>, ApiError> {
    let device_id = validate_device_id(&body.device_id)?;
    let ch = open_channel(&state, device_id)?;
    let ops = ch.pull(&body.since).await?;
    Ok(Json(HttpPullResponse { ops }))
}

/// 组装 `/api/sync/v1` 子路由（由外层挂 `auth::require_api_token`）。
pub(crate) fn router() -> Router<AppState> {
    Router::new()
        .route("/status", get(status))
        .route("/push", post(push))
        .route("/pull", post(pull))
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used)]
mod tests {
    use lekis_sync::{EntityKind, Hlc, HttpSyncChannel, SyncChannel, SyncOp};
    use serde_json::json;

    #[tokio::test]
    async fn http_sync_channel_roundtrips_across_two_devices() {
        let test = crate::test_support::test_app("sync-hub");
        let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
        let addr = listener.local_addr().unwrap();
        let router = test.router.clone();
        let server = tokio::spawn(async move {
            axum::serve(listener, router).await.unwrap();
        });

        let base = format!("http://{addr}");
        let dev_a = HttpSyncChannel::new(&base, &test.api_token, "device-a").unwrap();
        let dev_b = HttpSyncChannel::new(&base, &test.api_token, "device-b").unwrap();

        let op = SyncOp {
            hlc: Hlc {
                wall_ms: 1_700_000_000_000,
                counter: 1,
                device: "device-a".into(),
            },
            entity: EntityKind::TrackState,
            entity_id: "track-uid-1".into(),
            field: "loved".into(),
            value: Some(json!(true)),
        };
        dev_a.push(std::slice::from_ref(&op)).await.unwrap();

        // device-b 能拉到 device-a 推送的操作；device-a 不会拉回自己的操作。
        let pulled_b = dev_b.pull(&[]).await.unwrap();
        assert_eq!(pulled_b, vec![op.clone()]);
        assert!(dev_a.pull(&[]).await.unwrap().is_empty());

        // 带游标增量拉取时不再重复返回。
        let pulled_again = dev_b
            .pull(&[("device-a".into(), op.hlc.clone())])
            .await
            .unwrap();
        assert!(pulled_again.is_empty());

        // 错误 token 被拒绝。
        let bad = HttpSyncChannel::new(&base, "wrong-token", "device-c").unwrap();
        assert!(bad.pull(&[]).await.is_err());

        server.abort();
    }
}
