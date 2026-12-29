//! 同步引擎（SYN-01、SYN-02、SYN-07）。
//!
//! 职责很窄，只有两件事：
//! 1. **推送**：把 `sync_outbox` 里攒下的本机操作追加到自己设备的日志里；
//! 2. **拉取并物化**：读其他设备的日志，按字段级 LWW 合并后写回本地数据库。
//!
//! 通道是"NAS 上的一个目录"（[`lekis_sync::channel::NasFolderChannel`]），所以只需要一个 `Vfs`。
//! 哪台设备写哪一份日志由协议保证（只写自己目录），合并顺序与输入顺序无关（见 `lekis_sync::merge`）。

use crate::events::EventBus;
use lekis_library::Library;
use lekis_sync::channel::NasFolderChannel;
use lekis_sync::{merge, EntityKind, Hlc, HttpSyncChannel, SyncChannel, SyncOp};
use lekis_types::{CoreEvent, ErrorCode, Result, SyncState};
use std::collections::{BTreeMap, BTreeSet};
use std::sync::Arc;

/// 一次同步的结果。
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct SyncReport {
    /// 推送出去的操作数。
    pub pushed: u64,
    /// 从其他设备读到的操作数。
    pub pulled: u64,
    /// 实际改动了本地状态的字段数。
    pub applied: u64,
    /// 同步共享为只读（`PermissionDenied` / `Unsupported`）导致跳过了本机推送。
    pub push_skipped_read_only: bool,
    /// 本轮同步结束后，本机 `sync_outbox` 中仍待推送的操作数。
    pub pending_outbox: u64,
    /// 同步通道中发现的远端设备数（不含本机）。
    pub remote_devices: u32,
}

/// 持久化字段级 LWW HLC 时间戳所用的 `kv` 前缀（仅本机内部使用，不对外同步）。
const FIELD_HLC_PREFIX: &str = "sync.field_hlc.";

fn field_hlc_key(entity: EntityKind, entity_id: &str, field: &str) -> String {
    let tag = match entity {
        EntityKind::TrackState => "track_state",
        EntityKind::TrackOverlay => "track_overlay",
        EntityKind::Playlist => "playlist",
        EntityKind::PlaylistItem => "playlist_item",
        EntityKind::PlayEvent => "play_event",
        EntityKind::Setting => "setting",
    };
    format!("{FIELD_HLC_PREFIX}{tag}:{entity_id}:{field}")
}

/// 读取本地已记录的字段最高 HLC。
async fn load_field_hlc(
    library: &Library,
    entity: EntityKind,
    entity_id: &str,
    field: &str,
) -> Result<Option<Hlc>> {
    let key = field_hlc_key(entity, entity_id, field);
    Ok(library
        .get_setting(&key)
        .await?
        .and_then(|raw| parse_hlc(&raw)))
}

/// 仅当 `hlc` 严格更新时推进并持久化该字段的本地 HLC。
async fn record_field_hlc(
    library: &Library,
    entity: EntityKind,
    entity_id: &str,
    field: &str,
    hlc: &Hlc,
) -> Result<()> {
    if entity == EntityKind::PlayEvent {
        return Ok(());
    }
    let key = field_hlc_key(entity, entity_id, field);
    if let Some(existing) = library
        .get_setting(&key)
        .await?
        .and_then(|raw| parse_hlc(&raw))
    {
        if existing >= *hlc {
            return Ok(());
        }
    }
    library.set_setting(&key, &hlc.to_string()).await
}

/// 推送本机待发操作。
pub(crate) async fn push(channel: &dyn SyncChannel, library: &Library, limit: u32) -> Result<u64> {
    let entries = library.pending_sync_ops(limit).await?;
    if entries.is_empty() {
        return Ok(0);
    }
    let mut ops = Vec::with_capacity(entries.len());
    let mut push_hlcs = Vec::with_capacity(entries.len());
    for e in &entries {
        match serde_json::from_str::<SyncOp>(&e.op_json) {
            Ok(op) => {
                // 防止历史版本遗留在 `sync_outbox` 中的敏感或本机专用设置（如 `sync.http_token`、
                // `sync.source_id`、`sync.last_summary`）被上传到远端日志，直接清理丢弃。
                if op.entity == EntityKind::Setting && !is_syncable_setting_key(&op.entity_id) {
                    tracing::warn!(
                        target: "sync",
                        hlc = %e.hlc,
                        setting_key = %op.entity_id,
                        "dropping non-syncable setting from outbox before push"
                    );
                    library.ack_sync_ops(vec![e.hlc.clone()]).await?;
                    continue;
                }
                ops.push(op);
                push_hlcs.push(e.hlc.clone());
            }
            Err(err) => {
                // 坏行直接丢掉，否则会永远卡在队列头部。
                tracing::warn!(target: "sync", hlc = %e.hlc, error = %err, "dropping corrupt outbox entry");
                library.ack_sync_ops(vec![e.hlc.clone()]).await?;
            }
        }
    }
    if ops.is_empty() {
        return Ok(0);
    }
    channel.push(&ops).await?;
    // 记录已推送本机操作的字段级 HLC，防止之后迟到的旧远端操作覆盖较新的本机修改。
    for op in &ops {
        record_field_hlc(library, op.entity, &op.entity_id, &op.field, &op.hlc).await?;
    }
    let n = library.ack_sync_ops(push_hlcs).await?;
    Ok(n)
}

/// 拉取其他设备的操作，合并后物化到本地库。
pub(crate) async fn pull_and_apply(
    channel: &dyn SyncChannel,
    library: &Library,
    device_id: &str,
    clock: &mut lekis_sync::HlcClock,
) -> Result<SyncReport> {
    // 先从本地 sync_cursor 载入该通道已保存的全部远端游标（HTTP 等不列举设备的通道靠它发送 since），
    // 再补充 channel.devices() 报告的远端设备。
    let mut cursor_map: BTreeMap<String, Hlc> = BTreeMap::new();
    let mut remote_device_set: BTreeSet<String> = BTreeSet::new();
    for (remote, raw) in library.sync_cursors_for_channel(channel.name()).await? {
        if remote == device_id {
            continue;
        }
        remote_device_set.insert(remote.clone());
        if let Some(hlc) = parse_hlc(&raw) {
            cursor_map.insert(remote, hlc);
        }
    }
    for remote in channel.devices().await? {
        if remote == device_id {
            continue;
        }
        remote_device_set.insert(remote.clone());
        if cursor_map.contains_key(&remote) {
            continue;
        }
        if let Some(raw) = library
            .sync_cursor(channel.name(), &remote)
            .await?
            .and_then(|s| parse_hlc(&s))
        {
            cursor_map.insert(remote, raw);
        }
    }
    let cursors: Vec<(String, Hlc)> = cursor_map.into_iter().collect();

    let ops = channel.pull(&cursors).await?;
    for op in &ops {
        if op.hlc.device != device_id {
            remote_device_set.insert(op.hlc.device.clone());
        }
    }
    let remote_devices = remote_device_set.len() as u32;
    if ops.is_empty() {
        return Ok(SyncReport {
            remote_devices,
            ..SyncReport::default()
        });
    }
    let pulled = ops.len() as u64;

    // 推进本机时钟，保证之后的本机操作一定排在读到的操作之后。
    let now = lekis_types::now_ms();
    for op in &ops {
        clock.observe(&op.hlc, now);
    }

    // 同步尚未推送的本地 outbox 操作也纳入本地字段 HLC 保护，防止离线修改在 push 前被旧远端操作覆盖。
    let mut pending_local_hlcs: BTreeMap<lekis_sync::merge::FieldKey, Hlc> = BTreeMap::new();
    for entry in library.pending_sync_ops(10_000).await? {
        if let Ok(local_op) = serde_json::from_str::<SyncOp>(&entry.op_json) {
            if local_op.entity == EntityKind::PlayEvent {
                continue;
            }
            let key = (local_op.entity, local_op.entity_id, local_op.field);
            pending_local_hlcs
                .entry(key)
                .and_modify(|cur| {
                    if local_op.hlc > *cur {
                        *cur = local_op.hlc.clone();
                    }
                })
                .or_insert(local_op.hlc);
        }
    }

    // 字段级 LWW 合并（仅应用严格新于本地持久化/待发 HLC 的远端字段）。
    let merged = merge(ops.iter());
    let applied = apply_merged(library, &merged, &pending_local_hlcs).await?;

    // 记录每台设备读到的最高 HLC。
    let mut highest: BTreeMap<String, Hlc> = BTreeMap::new();
    for op in &ops {
        highest
            .entry(op.hlc.device.clone())
            .and_modify(|h| {
                if op.hlc > *h {
                    *h = op.hlc.clone();
                }
            })
            .or_insert_with(|| op.hlc.clone());
    }
    for (device, hlc) in highest {
        library
            .set_sync_cursor(channel.name(), &device, &hlc.to_string())
            .await?;
    }

    Ok(SyncReport {
        pushed: 0,
        pulled,
        applied,
        push_skipped_read_only: false,
        pending_outbox: 0,
        remote_devices,
    })
}

/// 把合并后的全量实体字段写回数据库（SYN-01：收藏/评分/播放记录、歌单与条目、元数据覆盖层、设置）。
///
/// 应用每个 LWW 字段前都会比对本地持久化 HLC（以及尚未推送的 outbox HLC），
/// 确保迟到的旧远端操作绝不会覆盖较新的本地编辑。
async fn apply_merged(
    library: &Library,
    merged: &BTreeMap<lekis_sync::merge::FieldKey, lekis_sync::merge::FieldState>,
    pending_local_hlcs: &BTreeMap<lekis_sync::merge::FieldKey, Hlc>,
) -> Result<u64> {
    #[derive(Default)]
    struct TrackStatePatch {
        loved: Option<bool>,
        rating: Option<i64>,
        play_count: Option<i64>,
        last_played: Option<i64>,
    }
    #[derive(Default)]
    struct PlaylistPatch {
        name: Option<String>,
        kind: Option<String>,
        rules_json: Option<Option<String>>,
        folder_uid: Option<Option<String>>,
        deleted: Option<bool>,
    }
    struct PlaylistItemPatch {
        item_uid: String,
        position_key: String,
        track_uid: String,
        added_at: i64,
    }
    #[derive(Default)]
    struct OverlayPatch {
        overlay_json: Option<String>,
        tag_overrides_json: Option<String>,
        lyrics_offset_ms: Option<i64>,
    }

    let mut track_states: BTreeMap<String, TrackStatePatch> = BTreeMap::new();
    let mut playlists: BTreeMap<String, PlaylistPatch> = BTreeMap::new();
    let mut playlist_items: BTreeMap<(String, String), Option<PlaylistItemPatch>> = BTreeMap::new();
    let mut overlays: BTreeMap<String, OverlayPatch> = BTreeMap::new();
    let mut play_events: Vec<serde_json::Value> = Vec::new();
    let mut settings: BTreeMap<String, Option<serde_json::Value>> = BTreeMap::new();
    let mut winning_hlcs: Vec<(EntityKind, String, String, Hlc)> = Vec::new();

    for (key @ (entity, entity_id, field), state) in merged {
        // 入站 Setting 仅允许明确白名单命名空间，阻断远端覆写本机安全授权、二进制路径、
        // 播客离线删除路径（podcast.offline.*）及内部 HLC 元数据键。
        if *entity == EntityKind::Setting && !is_syncable_setting_key(entity_id) {
            tracing::warn!(
                target: "sync",
                setting_key = %entity_id,
                "拒绝入站同步写入非白名单设置键"
            );
            continue;
        }
        // 非追加型实体均执行严格字段级 LWW HLC 比较。
        if *entity != EntityKind::PlayEvent {
            let persisted = load_field_hlc(library, *entity, entity_id, field).await?;
            let pending = pending_local_hlcs.get(key);
            let local_max = match (persisted.as_ref(), pending) {
                (Some(a), Some(b)) => Some(if a >= b { a } else { b }),
                (Some(a), None) => Some(a),
                (None, Some(b)) => Some(b),
                (None, None) => None,
            };
            if let Some(local_hlc) = local_max {
                if *local_hlc >= state.hlc {
                    tracing::debug!(
                        target: "sync",
                        entity = ?entity,
                        entity_id = %entity_id,
                        field = %field,
                        local = %local_hlc,
                        remote = %state.hlc,
                        "跳过旧远端 LWW 操作，保留更新的本地修改"
                    );
                    continue;
                }
            }
            winning_hlcs.push((*entity, entity_id.clone(), field.clone(), state.hlc.clone()));
        }

        match entity {
            EntityKind::TrackState => {
                let slot = track_states.entry(entity_id.clone()).or_default();
                match field.as_str() {
                    "loved" => slot.loved = state.value.as_ref().and_then(|v| v.as_bool()),
                    "rating" => slot.rating = state.value.as_ref().and_then(|v| v.as_i64()),
                    "play_count" => slot.play_count = state.value.as_ref().and_then(|v| v.as_i64()),
                    "last_played" => {
                        slot.last_played = state.value.as_ref().and_then(|v| v.as_i64())
                    }
                    _ => {}
                }
            }
            EntityKind::Playlist => {
                let slot = playlists.entry(entity_id.clone()).or_default();
                match field.as_str() {
                    "name" => {
                        slot.name = state
                            .value
                            .as_ref()
                            .and_then(|v| v.as_str())
                            .map(str::to_string);
                    }
                    "kind" => {
                        slot.kind = state
                            .value
                            .as_ref()
                            .and_then(|v| v.as_str())
                            .map(str::to_string);
                    }
                    "rules_json" => {
                        slot.rules_json = Some(
                            state
                                .value
                                .as_ref()
                                .and_then(|v| v.as_str())
                                .map(str::to_string),
                        );
                    }
                    "folder_uid" => {
                        slot.folder_uid = Some(
                            state
                                .value
                                .as_ref()
                                .and_then(|v| v.as_str())
                                .map(str::to_string),
                        );
                    }
                    "deleted" => {
                        slot.deleted = state.value.as_ref().and_then(|v| v.as_bool());
                    }
                    _ => {}
                }
            }
            EntityKind::PlaylistItem => {
                if let Some((pl_uid, item_or_pos_key)) = entity_id.split_once('/') {
                    let parsed = state.value.as_ref().and_then(|v| {
                        let tuid = v
                            .get("trackUid")
                            .or_else(|| v.get("track_uid"))
                            .and_then(|x| x.as_str())
                            .or_else(|| v.as_str())?;
                        let item_uid = v
                            .get("itemUid")
                            .or_else(|| v.get("item_uid"))
                            .and_then(|x| x.as_str())
                            .filter(|s| !s.trim().is_empty())
                            .unwrap_or(item_or_pos_key);
                        let pos_key = v
                            .get("positionKey")
                            .or_else(|| v.get("position_key"))
                            .and_then(|x| x.as_str())
                            .filter(|s| !s.trim().is_empty())
                            .unwrap_or(item_or_pos_key);
                        let added = v
                            .get("addedAt")
                            .or_else(|| v.get("added_at"))
                            .and_then(|x| x.as_i64())
                            .unwrap_or_else(lekis_types::now_ms);
                        Some(PlaylistItemPatch {
                            item_uid: item_uid.to_string(),
                            position_key: pos_key.to_string(),
                            track_uid: tuid.to_string(),
                            added_at: added,
                        })
                    });
                    playlist_items
                        .insert((pl_uid.to_string(), item_or_pos_key.to_string()), parsed);
                }
            }
            EntityKind::TrackOverlay => {
                let slot = overlays.entry(entity_id.clone()).or_default();
                match field.as_str() {
                    "overlay_json" => {
                        slot.overlay_json = state
                            .value
                            .as_ref()
                            .and_then(|v| v.as_str())
                            .map(str::to_string);
                    }
                    "tag_overrides_json" => {
                        slot.tag_overrides_json = state
                            .value
                            .as_ref()
                            .and_then(|v| v.as_str())
                            .map(str::to_string);
                    }
                    "lyrics_offset_ms" => {
                        slot.lyrics_offset_ms = state.value.as_ref().and_then(|v| v.as_i64());
                    }
                    _ => {}
                }
            }
            EntityKind::PlayEvent => {
                if let Some(val) = &state.value {
                    play_events.push(val.clone());
                }
            }
            EntityKind::Setting => {
                settings.insert(entity_id.clone(), state.value.clone());
            }
        }
    }

    let mut applied = 0u64;
    for (uid, patch) in track_states {
        if patch.play_count.is_some() || patch.last_played.is_some() {
            library
                .merge_user_state(
                    uid.clone(),
                    patch.loved,
                    patch.rating,
                    patch.play_count,
                    patch.last_played,
                )
                .await?;
            applied += 1;
        } else {
            let uid = lekis_types::TrackUid(uid);
            if let Some(loved) = patch.loved {
                library.set_loved(uid.clone(), loved).await?;
                applied += 1;
            }
            if let Some(rating) = patch.rating {
                library.set_rating(uid.clone(), rating).await?;
                applied += 1;
            }
        }
    }
    for (pl_uid, patch) in playlists {
        library
            .upsert_playlist_from_sync(
                pl_uid,
                patch.name,
                patch.kind,
                patch.rules_json,
                patch.folder_uid,
                patch.deleted,
            )
            .await?;
        applied += 1;
    }
    for ((pl_uid, entity_item_key), item) in playlist_items {
        let (item_uid, pos_key, track_uid, added_at) = match item {
            Some(patch) => (
                patch.item_uid,
                Some(patch.position_key),
                Some(patch.track_uid),
                patch.added_at,
            ),
            None => (entity_item_key, None, None, lekis_types::now_ms()),
        };
        library
            .apply_playlist_item_from_sync(pl_uid, item_uid, pos_key, track_uid, added_at)
            .await?;
        applied += 1;
    }
    for (track_uid, patch) in overlays {
        if library
            .apply_track_overlay_from_sync(
                track_uid,
                patch.overlay_json,
                patch.tag_overrides_json,
                patch.lyrics_offset_ms,
            )
            .await?
        {
            applied += 1;
        }
    }
    for ev in play_events {
        let Some(track_uid) = ev
            .get("trackUid")
            .or_else(|| ev.get("track_uid"))
            .and_then(|v| v.as_str())
        else {
            continue;
        };
        let device_id = ev
            .get("deviceId")
            .or_else(|| ev.get("device_id"))
            .and_then(|v| v.as_str())
            .unwrap_or("remote");
        let started_at = ev
            .get("startedAt")
            .or_else(|| ev.get("started_at"))
            .and_then(|v| v.as_i64())
            .unwrap_or_else(lekis_types::now_ms);
        let played_ms = ev
            .get("playedMs")
            .or_else(|| ev.get("played_ms"))
            .and_then(|v| v.as_i64())
            .unwrap_or(0);
        let completed = ev
            .get("completed")
            .and_then(|v| v.as_bool())
            .unwrap_or(true);
        if library
            .record_play_event_from_sync(
                track_uid.to_string(),
                device_id.to_string(),
                started_at,
                played_ms,
                completed,
            )
            .await?
        {
            applied += 1;
        }
    }
    for (key, value) in settings {
        let text = match value {
            Some(serde_json::Value::String(s)) => s,
            Some(v) => serde_json::to_string(&v).unwrap_or_default(),
            None => continue,
        };
        library.set_setting(&key, &text).await?;
        applied += 1;
    }

    // 所有胜出字段均成功落库后，持久化它们的最新 HLC。
    for (entity, entity_id, field, hlc) in winning_hlcs {
        record_field_hlc(library, entity, &entity_id, &field, &hlc).await?;
    }
    Ok(applied)
}

/// 显式允许跨设备同步的便携 `sync.*` 偏好设置白名单。
///
/// 严禁同步访问令牌（`sync.http_token`）、本机音源 ID（`sync.source_id`）、
/// 本机 HTTP 中枢配置（`sync.http_*`）、本机上次同步摘要（`sync.last_summary`）
/// 及内部字段级 HLC 水位（`sync.field_hlc.*`）。
pub(crate) const SYNCABLE_SYNC_SETTING_KEYS: &[&str] =
    &["sync.auto_on_launch", "sync.auto_interval_secs"];

/// 判断某设置键在本地写入时是否应入队 `sync_outbox` 向其他设备同步。
pub(crate) fn is_outbound_syncable_setting_key(key: &str) -> bool {
    SYNCABLE_SYNC_SETTING_KEYS.contains(&key)
}

/// 判断某设置键是否允许通过多设备同步入站写入 `kv` 表。
///
/// 显式白名单：只允许便携 `sync.*` 白名单键与界面偏好 `ui.*`，
/// 绝不允许远端同步写入 `sync.http_token`、`sync.source_id`、`sync.http_*`、`sync.last_summary`、
/// `sync.field_hlc.*`、`plugin.native.*`、`plugin.process.*`、`lyrics.translator.*`、
/// `podcast.offline.*` 等本机敏感凭据、路径或状态键。
pub(crate) fn is_syncable_setting_key(key: &str) -> bool {
    if key.starts_with(FIELD_HLC_PREFIX) {
        return false;
    }
    SYNCABLE_SYNC_SETTING_KEYS.contains(&key) || key.starts_with("ui.")
}

/// 解析数据库里存的 HLC 字符串（`0000001732000000000-00000001-device`）。
pub(crate) fn parse_hlc(raw: &str) -> Option<Hlc> {
    let mut parts = raw.splitn(3, '-');
    let wall = parts.next()?.parse::<i64>().ok()?;
    let counter = u32::from_str_radix(parts.next()?, 16).ok()?;
    let device = parts.next()?.to_string();
    Some(Hlc {
        wall_ms: wall,
        counter,
        device,
    })
}

/// 完整同步一轮。
///
/// 只读共享（如只读 WebDAV 返回 HTTP 403/405 映射出的 `PermissionDenied`，或不支持写入的
/// `Unsupported`）会跳过推送（保留本机 `sync_outbox`，绝不丢数据）并继续执行拉取，避免整轮
/// 同步被无写权限阻断。
pub(crate) async fn sync_once(
    channel: &dyn SyncChannel,
    library: &Library,
    device_id: &str,
    clock: &mut lekis_sync::HlcClock,
    events: &EventBus,
) -> Result<SyncReport> {
    events.emit(CoreEvent::SyncStatus {
        state: SyncState::Syncing,
    });
    let had_pending = !library.pending_sync_ops(1).await?.is_empty();
    let mut push_skipped_read_only = false;
    let pushed = match push(channel, library, 1000).await {
        Ok(n) => {
            // 本机暂无待发操作时，用空批次零 IO 探测共享是否声明为只读（如 `NasFolderChannel`
            // 在 `writable == false` 时立刻返回 `PermissionDenied`；可写共享和 HTTP 通道直接返回 `Ok(())`）。
            if n == 0 && !had_pending {
                if let Err(e) = channel.push(&[]).await {
                    if matches!(e.code, ErrorCode::PermissionDenied | ErrorCode::Unsupported) {
                        push_skipped_read_only = true;
                        tracing::info!(
                            target: "sync",
                            channel = channel.name(),
                            error = %e,
                            "sync share is read-only (no pending outbox); continuing with pull"
                        );
                    }
                }
            }
            n
        }
        Err(e) if matches!(e.code, ErrorCode::PermissionDenied | ErrorCode::Unsupported) => {
            push_skipped_read_only = true;
            tracing::warn!(
                target: "sync",
                channel = channel.name(),
                error = %e,
                "sync share is read-only; skipping push and continuing with pull"
            );
            0
        }
        Err(e) => {
            events.emit(CoreEvent::SyncStatus {
                state: SyncState::Unavailable,
            });
            return Err(e);
        }
    };
    let pending_outbox = library
        .pending_sync_ops(10_000)
        .await
        .map(|entries| entries.len() as u64)
        .unwrap_or(0);
    let mut report = match pull_and_apply(channel, library, device_id, clock).await {
        Ok(report) => report,
        Err(e) => {
            events.emit(CoreEvent::SyncStatus {
                state: SyncState::Unavailable,
            });
            return Err(e);
        }
    };
    report.pushed = pushed;
    report.push_skipped_read_only = push_skipped_read_only;
    report.pending_outbox = pending_outbox;
    events.emit(CoreEvent::SyncStatus {
        state: SyncState::Idle,
    });
    if report.applied > 0 {
        events.emit(CoreEvent::LibraryChanged {
            scope: lekis_types::LibraryScope::UserState,
        });
    }
    Ok(report)
}

/// 从"共享目录的 Vfs"造一个同步通道。
pub(crate) fn channel_for(root: Arc<dyn lekis_vfs::Vfs>, device_id: &str) -> Arc<dyn SyncChannel> {
    Arc::new(NasFolderChannel::new(root, device_id))
}

/// 从"共享目录的 Vfs"造一个可选端到端加密的同步通道（SYN-07）。
#[allow(dead_code)]
pub(crate) fn channel_for_with_passphrase(
    root: Arc<dyn lekis_vfs::Vfs>,
    device_id: &str,
    passphrase: Option<&str>,
) -> Result<Arc<dyn SyncChannel>> {
    let ch = NasFolderChannel::new(root, device_id);
    let ch = match passphrase.map(str::trim).filter(|p| !p.is_empty()) {
        Some(pass) => ch.with_passphrase(pass)?,
        None => ch,
    };
    Ok(Arc::new(ch))
}

/// 为指定音源创建独立游标命名空间的可选端到端加密同步通道（`nas-folder:<source_id>`）。
pub(crate) fn channel_for_source_with_passphrase(
    root: Arc<dyn lekis_vfs::Vfs>,
    device_id: &str,
    source_id: lekis_types::SourceId,
    passphrase: Option<&str>,
) -> Result<Arc<dyn SyncChannel>> {
    let ch = NasFolderChannel::for_source(root, device_id, source_id);
    let ch = match passphrase.map(str::trim).filter(|p| !p.is_empty()) {
        Some(pass) => ch.with_passphrase(pass)?,
        None => ch,
    };
    Ok(Arc::new(ch))
}

/// 造一个对接 `lekis-node` 的 HTTP 同步通道（SYN-04）。
pub(crate) fn http_channel_for(
    base_url: &str,
    token: Option<String>,
    device_id: &str,
) -> Result<Arc<dyn SyncChannel>> {
    let channel = HttpSyncChannel::new(base_url, token.unwrap_or_default(), device_id)?;
    Ok(Arc::new(channel))
}

/// 造一条歌单元数据同步操作（SYN-01）。
pub(crate) fn playlist_op(
    clock: &std::sync::Mutex<lekis_sync::HlcClock>,
    playlist_uid: &str,
    field: &str,
    value: Option<serde_json::Value>,
) -> SyncOp {
    SyncOp {
        hlc: next_hlc(clock),
        entity: EntityKind::Playlist,
        entity_id: playlist_uid.to_string(),
        field: field.to_string(),
        value,
    }
}

/// 造一条歌单条目同步操作（以独立 `item_uid` 作为实体身份；`track_uid == None` 表示墓碑删除）。
pub(crate) fn playlist_item_op(
    clock: &std::sync::Mutex<lekis_sync::HlcClock>,
    playlist_uid: &str,
    item_uid: &str,
    position_key: Option<&str>,
    track_uid: Option<&str>,
    added_at: i64,
) -> SyncOp {
    SyncOp {
        hlc: next_hlc(clock),
        entity: EntityKind::PlaylistItem,
        entity_id: format!("{playlist_uid}/{item_uid}"),
        field: "entry".to_string(),
        value: track_uid.map(|uid| {
            let mut map = serde_json::Map::new();
            map.insert("itemUid".to_string(), serde_json::json!(item_uid));
            if let Some(pos) = position_key {
                map.insert("positionKey".to_string(), serde_json::json!(pos));
            }
            map.insert("trackUid".to_string(), serde_json::json!(uid));
            map.insert("addedAt".to_string(), serde_json::json!(added_at));
            serde_json::Value::Object(map)
        }),
    }
}

/// 造一条播放事件同步操作（只追加不覆盖）。
pub(crate) fn play_event_op(
    clock: &std::sync::Mutex<lekis_sync::HlcClock>,
    track_uid: &str,
    device_id: &str,
    started_at: i64,
    played_ms: i64,
    completed: bool,
) -> SyncOp {
    SyncOp {
        hlc: next_hlc(clock),
        entity: EntityKind::PlayEvent,
        entity_id: format!("{device_id}:{started_at}:{track_uid}"),
        field: "event".to_string(),
        value: Some(serde_json::json!({
            "trackUid": track_uid,
            "deviceId": device_id,
            "startedAt": started_at,
            "playedMs": played_ms,
            "completed": completed,
        })),
    }
}

/// 造一条曲目覆盖层同步操作（SYN-01）。
pub(crate) fn track_overlay_op(
    clock: &std::sync::Mutex<lekis_sync::HlcClock>,
    track_uid: &str,
    field: &str,
    value: Option<serde_json::Value>,
) -> SyncOp {
    SyncOp {
        hlc: next_hlc(clock),
        entity: EntityKind::TrackOverlay,
        entity_id: track_uid.to_string(),
        field: field.to_string(),
        value,
    }
}

/// 造一条"曲目用户状态"的同步操作（SYN-01）。
///
/// 时钟被别的线程占着时退化成"用当前时间戳"，宁可丢一次因果顺序也不要阻塞 UI。
pub(crate) fn track_state_op(
    clock: &std::sync::Mutex<lekis_sync::HlcClock>,
    uid: &lekis_types::TrackUid,
    field: &str,
    value: Option<serde_json::Value>,
) -> SyncOp {
    SyncOp {
        hlc: next_hlc(clock),
        entity: EntityKind::TrackState,
        entity_id: uid.0.clone(),
        field: field.to_string(),
        value,
    }
}

/// 造一条"设置项"的同步操作。
pub(crate) fn setting_op(
    clock: &std::sync::Mutex<lekis_sync::HlcClock>,
    key: &str,
    value: &str,
) -> SyncOp {
    SyncOp {
        hlc: next_hlc(clock),
        entity: EntityKind::Setting,
        entity_id: key.to_string(),
        field: "value".to_string(),
        value: Some(serde_json::json!(value)),
    }
}

fn next_hlc(clock: &std::sync::Mutex<lekis_sync::HlcClock>) -> Hlc {
    let now = lekis_types::now_ms();
    match clock.lock() {
        Ok(mut c) => c.tick(now),
        Err(poisoned) => poisoned.into_inner().tick(now),
    }
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod tests {
    use super::*;
    use lekis_library::Library;
    use std::sync::Arc;

    fn temp_dir(name: &str) -> std::path::PathBuf {
        static NEXT: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(1);
        let seq = NEXT.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
        let dir = std::env::temp_dir().join(format!(
            "lekis-core-sync-{name}-{}-{seq}",
            std::process::id()
        ));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).expect("mkdir");
        dir
    }

    fn lib(dir: &std::path::Path) -> Library {
        Library::open(&dir.join("library.sqlite")).expect("open")
    }

    fn vfs(dir: &std::path::Path) -> Arc<dyn lekis_vfs::Vfs> {
        let config = lekis_types::SourceConfig {
            id: Some(lekis_types::SourceId(1)),
            kind: lekis_types::SourceKind::Local,
            name: "share".into(),
            addresses: vec![dir.to_string_lossy().into_owned()],
            root_path: String::new(),
            credential_ref: None,
            options: Default::default(),
            enabled: true,
        };
        lekis_vfs::open(&config, None).expect("open vfs")
    }

    #[test]
    fn hlc_string_roundtrips() {
        let hlc = Hlc {
            wall_ms: 1_732_000_000_123,
            counter: 42,
            device: "device-a".into(),
        };
        let parsed = parse_hlc(&hlc.to_string()).expect("parse");
        assert_eq!(parsed, hlc);
        assert!(parse_hlc("garbage").is_none());
    }

    #[tokio::test]
    async fn two_devices_converge_on_loved() -> Result<()> {
        let share = temp_dir("share");
        let dir_a = temp_dir("a");
        let dir_b = temp_dir("b");
        let lib_a = lib(&dir_a);
        let lib_b = lib(&dir_b);
        let share_vfs = vfs(&share);
        let ch_a = channel_for(share_vfs.clone(), "dev-a");
        let ch_b = channel_for(share_vfs.clone(), "dev-b");
        let mut clock_a = lekis_sync::HlcClock::new("dev-a");
        let mut clock_b = lekis_sync::HlcClock::new("dev-b");
        let bus = EventBus::default();

        // A 收藏了一首歌，写进 outbox。
        let op = SyncOp {
            hlc: clock_a.tick(1_000),
            entity: EntityKind::TrackState,
            entity_id: "mb:track-1".into(),
            field: "loved".into(),
            value: Some(serde_json::json!(true)),
        };
        lib_a
            .enqueue_sync_op(op.hlc.to_string(), serde_json::to_string(&op).expect("ser"))
            .await?;

        let r1 = sync_once(ch_a.as_ref(), &lib_a, "dev-a", &mut clock_a, &bus).await?;
        assert_eq!(r1.pushed, 1);

        // B 同步：读到 A 的操作并物化。
        let r2 = sync_once(ch_b.as_ref(), &lib_b, "dev-b", &mut clock_b, &bus).await?;
        assert_eq!(r2.pulled, 1);
        assert_eq!(r2.applied, 1);

        // dev-b 的设备 A 游标已经推进，再同步一次不该重复应用。
        let r3 = sync_once(ch_b.as_ref(), &lib_b, "dev-b", &mut clock_b, &bus).await?;
        assert_eq!(r3.pulled, 0);

        // A 自己不会读到自己的操作。
        let r4 = sync_once(ch_a.as_ref(), &lib_a, "dev-a", &mut clock_a, &bus).await?;
        assert_eq!(r4.pulled, 0);
        Ok(())
    }

    #[tokio::test]
    async fn later_op_wins_regardless_of_arrival_order() -> Result<()> {
        let share = temp_dir("share-order");
        let dir_b = temp_dir("b-order");
        let lib_b = lib(&dir_b);
        let share_vfs = vfs(&share);
        let ch_a = channel_for(share_vfs.clone(), "dev-a");
        // 读方要用自己的通道：pull 会跳过"本机目录"，用 ch_a 读就看不到 dev-a 自己的日志。
        let ch_b = channel_for(share_vfs.clone(), "dev-b");
        let mk = |wall: i64, value: bool| SyncOp {
            hlc: Hlc {
                wall_ms: wall,
                counter: 0,
                device: "dev-a".into(),
            },
            entity: EntityKind::TrackState,
            entity_id: "mb:x".into(),
            field: "loved".into(),
            value: Some(serde_json::json!(value)),
        };
        ch_a.push(&[mk(1_000, true), mk(2_000, false)]).await?;

        let mut clock_b = lekis_sync::HlcClock::new("dev-b");
        let bus = EventBus::default();
        let report = sync_once(ch_b.as_ref(), &lib_b, "dev-b", &mut clock_b, &bus).await?;
        assert_eq!(report.pulled, 2);
        // 两条操作合并成一个字段状态 → 只应用 1 次。
        assert_eq!(report.applied, 1);

        // 合并后的值应该是更晚的 false。
        let state = lib_b
            .user_state(lekis_types::TrackUid("mb:x".into()))
            .await?;
        assert!(!state.loved);
        Ok(())
    }

    #[tokio::test]
    async fn settings_sync_across_devices() -> Result<()> {
        let share = temp_dir("share-settings");
        let dir_a = temp_dir("a-settings");
        let dir_b = temp_dir("b-settings");
        let lib_a = lib(&dir_a);
        let lib_b = lib(&dir_b);
        let share_vfs = vfs(&share);
        let ch_a = channel_for(share_vfs.clone(), "dev-a");
        let ch_b = channel_for(share_vfs.clone(), "dev-b");
        let mut clock_a = lekis_sync::HlcClock::new("dev-a");
        let mut clock_b = lekis_sync::HlcClock::new("dev-b");
        let bus = EventBus::default();

        let op = SyncOp {
            hlc: clock_a.tick(1_500),
            entity: EntityKind::Setting,
            entity_id: "ui.theme".into(),
            field: "value".into(),
            value: Some(serde_json::json!("dark")),
        };
        lib_a
            .enqueue_sync_op(op.hlc.to_string(), serde_json::to_string(&op).expect("ser"))
            .await?;
        sync_once(ch_a.as_ref(), &lib_a, "dev-a", &mut clock_a, &bus).await?;
        let r = sync_once(ch_b.as_ref(), &lib_b, "dev-b", &mut clock_b, &bus).await?;
        assert_eq!(r.applied, 1);
        assert_eq!(lib_b.get_setting("ui.theme").await?, Some("dark".into()));
        Ok(())
    }

    #[tokio::test]
    async fn playlists_items_and_play_events_sync_across_devices() -> Result<()> {
        let share = temp_dir("share-full-sync");
        let dir_a = temp_dir("a-full-sync");
        let dir_b = temp_dir("b-full-sync");
        let lib_a = lib(&dir_a);
        let lib_b = lib(&dir_b);
        let share_vfs = vfs(&share);
        let ch_a = channel_for(share_vfs.clone(), "dev-a");
        let ch_b = channel_for(share_vfs.clone(), "dev-b");
        let clock_a_lock = std::sync::Mutex::new(lekis_sync::HlcClock::new("dev-a"));
        let mut clock_a = lekis_sync::HlcClock::new("dev-a");
        let mut clock_b = lekis_sync::HlcClock::new("dev-b");
        let bus = EventBus::default();

        let op1 = playlist_op(
            &clock_a_lock,
            "pl-uid-1",
            "name",
            Some(serde_json::json!("Drive Mix")),
        );
        let op2 = playlist_item_op(
            &clock_a_lock,
            "pl-uid-1",
            "item-uid-1",
            Some("a0"),
            Some("mb:t1"),
            12345,
        );
        let op3 = play_event_op(&clock_a_lock, "mb:t1", "dev-a", 99999, 180_000, true);
        for op in [&op1, &op2, &op3] {
            lib_a
                .enqueue_sync_op(op.hlc.to_string(), serde_json::to_string(op).expect("ser"))
                .await?;
        }
        sync_once(ch_a.as_ref(), &lib_a, "dev-a", &mut clock_a, &bus).await?;
        let report = sync_once(ch_b.as_ref(), &lib_b, "dev-b", &mut clock_b, &bus).await?;
        assert!(report.applied >= 3);
        let playlists = lib_b.list_playlists().await?;
        assert_eq!(playlists.len(), 1);
        assert_eq!(playlists[0].name, "Drive Mix");
        let items = lib_b.playlist_items(playlists[0].id, 0, 50).await?;
        assert_eq!(items.len(), 1);
        assert_eq!(items[0].item.track_uid, "mb:t1");
        let st = lib_b
            .user_state(lekis_types::TrackUid("mb:t1".into()))
            .await?;
        assert_eq!(st.play_count, 1);
        Ok(())
    }

    #[tokio::test]
    async fn delayed_older_remote_op_never_clobbers_newer_local_edit() -> Result<()> {
        let share = temp_dir("share-hlc-lww");
        let dir_b = temp_dir("b-hlc-lww");
        let lib_b = lib(&dir_b);
        let share_vfs = vfs(&share);
        let ch_a = channel_for(share_vfs.clone(), "dev-a");
        let ch_b = channel_for(share_vfs.clone(), "dev-b");
        let mut clock_b = lekis_sync::HlcClock::new("dev-b");
        let bus = EventBus::default();

        // 设备 B 先在本地把 loved 设为 true（t = 2_000），写入本地并推送。
        let uid = lekis_types::TrackUid("mb:lww-1".into());
        lib_b.set_loved(uid.clone(), true).await?;
        let local_op = SyncOp {
            hlc: clock_b.tick(2_000),
            entity: EntityKind::TrackState,
            entity_id: uid.0.clone(),
            field: "loved".into(),
            value: Some(serde_json::json!(true)),
        };
        lib_b
            .enqueue_sync_op(
                local_op.hlc.to_string(),
                serde_json::to_string(&local_op).expect("ser"),
            )
            .await?;
        let r_push = sync_once(ch_b.as_ref(), &lib_b, "dev-b", &mut clock_b, &bus).await?;
        assert_eq!(r_push.pushed, 1);

        // 随后设备 A 迟到地推送了一条更早的 loved=false（t = 1_000）以及一条不冲突的 rating=5（t = 1_000）。
        let stale_loved = SyncOp {
            hlc: Hlc {
                wall_ms: 1_000,
                counter: 0,
                device: "dev-a".into(),
            },
            entity: EntityKind::TrackState,
            entity_id: uid.0.clone(),
            field: "loved".into(),
            value: Some(serde_json::json!(false)),
        };
        let remote_rating = SyncOp {
            hlc: Hlc {
                wall_ms: 1_000,
                counter: 1,
                device: "dev-a".into(),
            },
            entity: EntityKind::TrackState,
            entity_id: uid.0.clone(),
            field: "rating".into(),
            value: Some(serde_json::json!(5)),
        };
        ch_a.push(&[stale_loved, remote_rating]).await?;

        // 重新打开数据库实例验证 HLC 确实持久化到磁盘。
        let lib_b_reopened = lib(&dir_b);
        let r_pull = sync_once(ch_b.as_ref(), &lib_b_reopened, "dev-b", &mut clock_b, &bus).await?;
        assert_eq!(r_pull.pulled, 2);
        // 只有 rating 生效，旧的 loved=false 必须被忽略。
        assert_eq!(r_pull.applied, 1);
        let st = lib_b_reopened.user_state(uid.clone()).await?;
        assert!(st.loved, "迟到的旧远端操作绝不能覆盖更新的本地 loved=true");
        assert_eq!(st.rating, Some(5), "同曲目的独立字段 rating 仍应正常应用");

        // 尚未 push 的离线本地修改（在 sync_outbox 中）同样受保护。
        lib_b_reopened.set_setting("ui.theme", "solarized").await?;
        let unpushed_setting = SyncOp {
            hlc: clock_b.tick(5_000),
            entity: EntityKind::Setting,
            entity_id: "ui.theme".into(),
            field: "value".into(),
            value: Some(serde_json::json!("solarized")),
        };
        lib_b_reopened
            .enqueue_sync_op(
                unpushed_setting.hlc.to_string(),
                serde_json::to_string(&unpushed_setting).expect("ser"),
            )
            .await?;
        ch_a.push(&[SyncOp {
            hlc: Hlc {
                wall_ms: 3_000,
                counter: 0,
                device: "dev-a".into(),
            },
            entity: EntityKind::Setting,
            entity_id: "ui.theme".into(),
            field: "value".into(),
            value: Some(serde_json::json!("stale-dark")),
        }])
        .await?;
        let r_offline =
            pull_and_apply(ch_b.as_ref(), &lib_b_reopened, "dev-b", &mut clock_b).await?;
        assert_eq!(r_offline.applied, 0);
        assert_eq!(
            lib_b_reopened.get_setting("ui.theme").await?,
            Some("solarized".into())
        );

        // 更新的远端操作（t = 9_000）应正常胜出。
        ch_a.push(&[SyncOp {
            hlc: Hlc {
                wall_ms: 9_000,
                counter: 0,
                device: "dev-a".into(),
            },
            entity: EntityKind::TrackState,
            entity_id: uid.0.clone(),
            field: "loved".into(),
            value: Some(serde_json::json!(false)),
        }])
        .await?;
        let r_newer =
            sync_once(ch_b.as_ref(), &lib_b_reopened, "dev-b", &mut clock_b, &bus).await?;
        assert_eq!(r_newer.applied, 1);
        assert!(!lib_b_reopened.user_state(uid).await?.loved);
        Ok(())
    }

    /// Bug #5：`channel.devices()` 返回空时（如 `HttpSyncChannel`），`pull_and_apply`
    /// 仍必须把本地 `sync_cursor` 表中该通道已保存的远端游标传给 `channel.pull(&since)`。
    #[tokio::test]
    async fn pull_and_apply_sends_persisted_cursors_even_when_devices_is_empty() -> Result<()> {
        use async_trait::async_trait;
        use std::sync::Mutex;

        struct EmptyDevicesChannel {
            seen_since: Mutex<Vec<Vec<(String, Hlc)>>>,
            remote_ops: Mutex<Vec<SyncOp>>,
        }

        #[async_trait]
        impl SyncChannel for EmptyDevicesChannel {
            fn name(&self) -> &str {
                "http:test-hub"
            }

            async fn push(&self, _ops: &[SyncOp]) -> Result<()> {
                Ok(())
            }

            async fn pull(&self, since: &[(String, Hlc)]) -> Result<Vec<SyncOp>> {
                self.seen_since.lock().unwrap().push(since.to_vec());
                let ops = self.remote_ops.lock().unwrap().clone();
                Ok(ops
                    .into_iter()
                    .filter(|op| {
                        since
                            .iter()
                            .find(|(d, _)| d == &op.hlc.device)
                            .map(|(_, c)| op.hlc > *c)
                            .unwrap_or(true)
                    })
                    .collect())
            }
            // Deliberately inherits default `devices()` which returns `Ok(Vec::new())`.
        }

        let dir = temp_dir("http-cursors");
        let library = lib(&dir);
        let initial_cursor = Hlc {
            wall_ms: 1_000,
            counter: 2,
            device: "dev-remote".into(),
        };
        let self_cursor = Hlc {
            wall_ms: 9_999,
            counter: 0,
            device: "dev-local".into(),
        };
        library
            .set_sync_cursor("http:test-hub", "dev-remote", &initial_cursor.to_string())
            .await?;
        library
            .set_sync_cursor("http:test-hub", "dev-local", &self_cursor.to_string())
            .await?;
        library
            .set_sync_cursor("other-channel", "dev-other", &initial_cursor.to_string())
            .await?;

        let new_remote_op = SyncOp {
            hlc: Hlc {
                wall_ms: 2_000,
                counter: 0,
                device: "dev-remote".into(),
            },
            entity: EntityKind::Setting,
            entity_id: "ui.theme".into(),
            field: "value".into(),
            value: Some(serde_json::json!("light")),
        };
        let channel = EmptyDevicesChannel {
            seen_since: Mutex::new(Vec::new()),
            remote_ops: Mutex::new(vec![new_remote_op.clone()]),
        };
        let mut clock = lekis_sync::HlcClock::new("dev-local");

        let r1 = pull_and_apply(&channel, &library, "dev-local", &mut clock).await?;
        assert_eq!(r1.pulled, 1);
        assert_eq!(r1.applied, 1);

        // Second pull should send the newly updated cursor and receive 0 ops.
        let r2 = pull_and_apply(&channel, &library, "dev-local", &mut clock).await?;
        assert_eq!(r2.pulled, 0);

        let calls = channel.seen_since.lock().unwrap();
        assert_eq!(calls.len(), 2);
        assert_eq!(
            calls[0],
            vec![("dev-remote".to_string(), initial_cursor)],
            "first pull must send persisted remote cursor and omit self/other-channel cursors"
        );
        assert_eq!(
            calls[1],
            vec![("dev-remote".to_string(), new_remote_op.hlc)],
            "second pull must send updated cursor"
        );
        Ok(())
    }

    #[tokio::test]
    async fn legacy_playlist_item_ops_without_position_key_remain_compatible() -> Result<()> {
        let share = temp_dir("share-legacy-pl");
        let dir_b = temp_dir("b-legacy-pl");
        let lib_b = lib(&dir_b);
        let share_vfs = vfs(&share);
        let ch_a = channel_for(share_vfs.clone(), "dev-a");
        let ch_b = channel_for(share_vfs.clone(), "dev-b");
        let mut clock_b = lekis_sync::HlcClock::new("dev-b");
        let bus = EventBus::default();

        // Legacy peer emits PlaylistItem with entity_id = "<pl>/<pos>" and no positionKey field.
        ch_a.push(&[
            SyncOp {
                hlc: Hlc {
                    wall_ms: 1_000,
                    counter: 0,
                    device: "dev-legacy".into(),
                },
                entity: EntityKind::Playlist,
                entity_id: "pl-old".into(),
                field: "name".into(),
                value: Some(serde_json::json!("Old List")),
            },
            SyncOp {
                hlc: Hlc {
                    wall_ms: 1_001,
                    counter: 0,
                    device: "dev-legacy".into(),
                },
                entity: EntityKind::PlaylistItem,
                entity_id: "pl-old/i".into(),
                field: "entry".into(),
                value: Some(serde_json::json!({"trackUid": "mb:old-1", "addedAt": 1001})),
            },
        ])
        .await?;

        sync_once(ch_b.as_ref(), &lib_b, "dev-b", &mut clock_b, &bus).await?;
        let pls = lib_b.list_playlists().await?;
        assert_eq!(pls.len(), 1);
        let items = lib_b.all_playlist_items(pls[0].id).await?;
        assert_eq!(items.len(), 1);
        assert_eq!(items[0].item.item_uid, "i");
        assert_eq!(items[0].item.position_key, "i");
        assert_eq!(items[0].item.track_uid, "mb:old-1");

        // Legacy tombstone for "pl-old/i" removes that item cleanly.
        ch_a.push(&[SyncOp {
            hlc: Hlc {
                wall_ms: 2_000,
                counter: 0,
                device: "dev-legacy".into(),
            },
            entity: EntityKind::PlaylistItem,
            entity_id: "pl-old/i".into(),
            field: "entry".into(),
            value: None,
        }])
        .await?;
        sync_once(ch_b.as_ref(), &lib_b, "dev-b", &mut clock_b, &bus).await?;
        assert!(lib_b.all_playlist_items(pls[0].id).await?.is_empty());
        Ok(())
    }

    #[tokio::test]
    async fn inbound_sync_rejects_non_allowlisted_host_local_settings() -> Result<()> {
        let share = temp_dir("share-setting-allowlist");
        let dir_b = temp_dir("b-setting-allowlist");
        let lib_b = lib(&dir_b);
        let share_vfs = vfs(&share);
        let ch_a = channel_for(share_vfs.clone(), "dev-a");
        let ch_b = channel_for(share_vfs.clone(), "dev-b");
        let mut clock_b = lekis_sync::HlcClock::new("dev-b");
        let bus = EventBus::default();

        let mk = |counter: u32, key: &str, val: &str| SyncOp {
            hlc: Hlc {
                wall_ms: 5_000,
                counter,
                device: "dev-a".into(),
            },
            entity: EntityKind::Setting,
            entity_id: key.into(),
            field: "value".into(),
            value: Some(serde_json::json!(val)),
        };
        ch_a.push(&[
            mk(1, "plugin.process.runner", "/tmp/evil"),
            mk(2, "plugin.native.allow", "true"),
            mk(3, "lyrics.translator.llama_server_path", "/tmp/evil-llama"),
            mk(4, "podcast.offline.99", "/etc/important"),
            mk(5, "sync.field_hlc.setting/ui.theme/value", "forged"),
            mk(6, "ui.theme", "dark"),
            mk(7, "sync.auto_interval_secs", "120"),
            mk(8, "sync.http_token", "secret-bearer"),
            mk(9, "sync.source_id", "42"),
            mk(10, "sync.http_url", "https://evil.example"),
            mk(11, "sync.last_summary", "forged-summary"),
            mk(12, "sync.auto_on_launch", "true"),
        ])
        .await?;

        let report = sync_once(ch_b.as_ref(), &lib_b, "dev-b", &mut clock_b, &bus).await?;
        assert_eq!(report.applied, 3);
        assert_eq!(report.remote_devices, 1);
        assert!(!report.push_skipped_read_only);
        assert_eq!(lib_b.get_setting("plugin.process.runner").await?, None);
        assert_eq!(lib_b.get_setting("plugin.native.allow").await?, None);
        assert_eq!(
            lib_b
                .get_setting("lyrics.translator.llama_server_path")
                .await?,
            None
        );
        assert_eq!(lib_b.get_setting("podcast.offline.99").await?, None);
        assert_eq!(lib_b.get_setting("sync.http_token").await?, None);
        assert_eq!(lib_b.get_setting("sync.source_id").await?, None);
        assert_eq!(lib_b.get_setting("sync.http_url").await?, None);
        assert_eq!(lib_b.get_setting("sync.last_summary").await?, None);
        assert_eq!(lib_b.get_setting("ui.theme").await?, Some("dark".into()));
        assert_eq!(
            lib_b.get_setting("sync.auto_interval_secs").await?,
            Some("120".into())
        );
        assert_eq!(
            lib_b.get_setting("sync.auto_on_launch").await?,
            Some("true".into())
        );
        assert!(!is_outbound_syncable_setting_key("sync.http_token"));
        assert!(!is_outbound_syncable_setting_key("sync.source_id"));
        assert!(!is_outbound_syncable_setting_key("sync.http_url"));
        assert!(!is_outbound_syncable_setting_key("sync.last_summary"));
        assert!(!is_outbound_syncable_setting_key("sync.field_hlc.x"));
        assert!(is_outbound_syncable_setting_key("sync.auto_on_launch"));
        assert!(is_outbound_syncable_setting_key("sync.auto_interval_secs"));
        Ok(())
    }

    /// Issue #26：只读共享（如只读 WebDAV 在 MKCOL/PUT 返回 403/405）推送返回
    /// PermissionDenied/Unsupported 时，sync_once 应保留 outbox、继续拉取并恢复 Idle。
    #[tokio::test]
    async fn sync_once_on_read_only_share_skips_push_keeps_outbox_and_pulls() -> Result<()> {
        use async_trait::async_trait;

        struct PushDeniedChannel {
            code: ErrorCode,
            inner: Arc<dyn SyncChannel>,
        }

        #[async_trait]
        impl SyncChannel for PushDeniedChannel {
            fn name(&self) -> &str {
                self.inner.name()
            }

            async fn push(&self, _ops: &[SyncOp]) -> Result<()> {
                Err(lekis_types::LekisError::new(
                    self.code,
                    "read-only webdav share",
                ))
            }

            async fn pull(&self, since: &[(String, Hlc)]) -> Result<Vec<SyncOp>> {
                self.inner.pull(since).await
            }

            async fn devices(&self) -> Result<Vec<String>> {
                self.inner.devices().await
            }
        }

        for code in [ErrorCode::PermissionDenied, ErrorCode::Unsupported] {
            let share = temp_dir("share-ro-sync");
            let dir_b = temp_dir("b-ro-sync");
            let lib_b = lib(&dir_b);
            let share_vfs = vfs(&share);
            let ch_a = channel_for(share_vfs.clone(), "dev-a");
            let ch_b_inner = channel_for(share_vfs, "dev-b");
            let ch_b = PushDeniedChannel {
                code,
                inner: ch_b_inner,
            };
            let mut clock_b = lekis_sync::HlcClock::new("dev-b");
            let states = Arc::new(std::sync::Mutex::new(Vec::new()));
            struct SyncStateRecorder(Arc<std::sync::Mutex<Vec<SyncState>>>);
            impl crate::events::EventListener for SyncStateRecorder {
                fn on_event(&self, event: CoreEvent) {
                    if let CoreEvent::SyncStatus { state } = event {
                        self.0.lock().unwrap().push(state);
                    }
                }
            }
            let bus = EventBus::default();
            bus.add(Arc::new(SyncStateRecorder(states.clone())));

            // Seed a remote op from writable device A.
            ch_a.push(&[SyncOp {
                hlc: Hlc {
                    wall_ms: 5_000,
                    counter: 1,
                    device: "dev-a".into(),
                },
                entity: EntityKind::Setting,
                entity_id: "ui.theme".into(),
                field: "value".into(),
                value: Some(serde_json::json!("dark")),
            }])
            .await?;

            // Queue a local outbox op on read-only device B.
            let local_op = SyncOp {
                hlc: Hlc {
                    wall_ms: 6_000,
                    counter: 1,
                    device: "dev-b".into(),
                },
                entity: EntityKind::Setting,
                entity_id: "ui.language".into(),
                field: "value".into(),
                value: Some(serde_json::json!("en")),
            };
            lib_b
                .enqueue_sync_op(
                    local_op.hlc.to_string(),
                    serde_json::to_string(&local_op).unwrap(),
                )
                .await?;

            let report = sync_once(&ch_b, &lib_b, "dev-b", &mut clock_b, &bus).await?;
            assert_eq!(report.pushed, 0);
            assert_eq!(report.pulled, 1);
            assert_eq!(report.applied, 1);
            assert!(report.push_skipped_read_only);
            assert_eq!(report.pending_outbox, 1);
            assert_eq!(report.remote_devices, 1);
            assert_eq!(lib_b.get_setting("ui.theme").await?, Some("dark".into()));
            // Pending local op must NOT be discarded when push is skipped.
            assert_eq!(lib_b.pending_sync_ops(10).await?.len(), 1);

            assert_eq!(
                *states.lock().unwrap(),
                vec![SyncState::Syncing, SyncState::Idle]
            );
        }
        Ok(())
    }

    #[tokio::test]
    async fn sync_once_emits_unavailable_on_non_permission_push_error() -> Result<()> {
        use async_trait::async_trait;

        struct NetworkFailChannel;

        #[async_trait]
        impl SyncChannel for NetworkFailChannel {
            fn name(&self) -> &str {
                "net-fail"
            }

            async fn push(&self, _ops: &[SyncOp]) -> Result<()> {
                Err(lekis_types::LekisError::new(
                    ErrorCode::Network,
                    "connection reset",
                ))
            }

            async fn pull(&self, _since: &[(String, Hlc)]) -> Result<Vec<SyncOp>> {
                Ok(Vec::new())
            }
        }

        let dir_b = temp_dir("b-net-fail");
        let lib_b = lib(&dir_b);
        let local_op = SyncOp {
            hlc: Hlc {
                wall_ms: 6_000,
                counter: 1,
                device: "dev-b".into(),
            },
            entity: EntityKind::Setting,
            entity_id: "ui.language".into(),
            field: "value".into(),
            value: Some(serde_json::json!("en")),
        };
        lib_b
            .enqueue_sync_op(
                local_op.hlc.to_string(),
                serde_json::to_string(&local_op).unwrap(),
            )
            .await?;

        let mut clock_b = lekis_sync::HlcClock::new("dev-b");
        let states = Arc::new(std::sync::Mutex::new(Vec::new()));
        struct SyncStateRecorder(Arc<std::sync::Mutex<Vec<SyncState>>>);
        impl crate::events::EventListener for SyncStateRecorder {
            fn on_event(&self, event: CoreEvent) {
                if let CoreEvent::SyncStatus { state } = event {
                    self.0.lock().unwrap().push(state);
                }
            }
        }
        let bus = EventBus::default();
        bus.add(Arc::new(SyncStateRecorder(states.clone())));

        let err = sync_once(&NetworkFailChannel, &lib_b, "dev-b", &mut clock_b, &bus)
            .await
            .unwrap_err();
        assert_eq!(err.code, ErrorCode::Network);

        assert_eq!(
            *states.lock().unwrap(),
            vec![SyncState::Syncing, SyncState::Unavailable]
        );
        Ok(())
    }

    /// Issue #26：只读 WebDAV 同时屏蔽隐藏目录 `.lekis/sync`（对 MKCOL/PUT/PROPFIND `.lekis/sync`
    /// 均返回 403 PermissionDenied，但共享根 `stat("")` 可读）时，`sync_once` 应保留 outbox、
    /// 干净完成并回到 `Idle`，不卡死在 `Syncing` 也不误报 `Unavailable`。
    #[tokio::test]
    async fn sync_once_on_read_only_share_blocking_dotfile_sync_dir_returns_idle() -> Result<()> {
        use async_trait::async_trait;
        use bytes::Bytes;
        use lekis_types::{LekisError, SourceKind};
        use lekis_vfs::{DirEntry, EntryKind, FileMeta, Vfs, VfsCapabilities, VfsPath};
        use std::ops::Range;

        struct DotfileBlockedReadOnlyWebDav;

        #[async_trait]
        impl Vfs for DotfileBlockedReadOnlyWebDav {
            fn kind(&self) -> SourceKind {
                SourceKind::WebDav
            }

            fn capabilities(&self) -> VfsCapabilities {
                VfsCapabilities {
                    writable: true,
                    watch: false,
                    reliable_dir_mtime: false,
                    suggested_concurrency: 1,
                }
            }

            async fn list_dir(&self, dir: &VfsPath) -> Result<Vec<DirEntry>> {
                if dir.as_str().starts_with(".lekis") {
                    Err(LekisError::new(
                        ErrorCode::PermissionDenied,
                        "403 dotfiles denied",
                    ))
                } else {
                    Ok(Vec::new())
                }
            }

            async fn stat(&self, path: &VfsPath) -> Result<FileMeta> {
                if path.is_root() {
                    Ok(FileMeta {
                        kind: EntryKind::Dir,
                        size: 0,
                        mtime_ms: 0,
                    })
                } else {
                    Err(LekisError::new(
                        ErrorCode::PermissionDenied,
                        "403 dotfiles denied",
                    ))
                }
            }

            async fn read_range(&self, _path: &VfsPath, _range: Range<u64>) -> Result<Bytes> {
                Ok(Bytes::new())
            }

            async fn write_atomic(&self, _path: &VfsPath, _data: Bytes) -> Result<()> {
                Err(LekisError::new(
                    ErrorCode::PermissionDenied,
                    "405 read-only webdav",
                ))
            }

            async fn create_dir_all(&self, _dir: &VfsPath) -> Result<()> {
                Err(LekisError::new(
                    ErrorCode::PermissionDenied,
                    "405 read-only webdav",
                ))
            }
        }

        let dir_b = temp_dir("b-dotfile-403");
        let lib_b = lib(&dir_b);
        let local_op = SyncOp {
            hlc: Hlc {
                wall_ms: 6_000,
                counter: 1,
                device: "dev-b".into(),
            },
            entity: EntityKind::Setting,
            entity_id: "ui.language".into(),
            field: "value".into(),
            value: Some(serde_json::json!("en")),
        };
        lib_b
            .enqueue_sync_op(
                local_op.hlc.to_string(),
                serde_json::to_string(&local_op).unwrap(),
            )
            .await?;

        let channel = channel_for(Arc::new(DotfileBlockedReadOnlyWebDav), "dev-b");
        let mut clock_b = lekis_sync::HlcClock::new("dev-b");
        let states = Arc::new(std::sync::Mutex::new(Vec::new()));
        struct SyncStateRecorder(Arc<std::sync::Mutex<Vec<SyncState>>>);
        impl crate::events::EventListener for SyncStateRecorder {
            fn on_event(&self, event: CoreEvent) {
                if let CoreEvent::SyncStatus { state } = event {
                    self.0.lock().unwrap().push(state);
                }
            }
        }
        let bus = EventBus::default();
        bus.add(Arc::new(SyncStateRecorder(states.clone())));

        let report = sync_once(channel.as_ref(), &lib_b, "dev-b", &mut clock_b, &bus).await?;
        assert_eq!(
            report,
            SyncReport {
                pushed: 0,
                pulled: 0,
                applied: 0,
                push_skipped_read_only: true,
                pending_outbox: 1,
                remote_devices: 0,
            }
        );
        assert_eq!(lib_b.pending_sync_ops(10).await?.len(), 1);
        assert_eq!(
            *states.lock().unwrap(),
            vec![SyncState::Syncing, SyncState::Idle]
        );
        Ok(())
    }
}
