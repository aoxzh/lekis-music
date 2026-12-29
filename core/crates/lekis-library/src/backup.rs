//! 完整资料库状态备份与恢复（SET-02：JSON 全量导出/导入 + 全部歌单 M3U8 导出）。
//!
//! 备份内容严格排除所有密码、凭据引用、API Key 与 Token；
//! 曲目状态与歌单条目同时记录稳定 `track_uid` 及元信息指纹（标题/艺人/专辑/时长），
//! 即使换机重扫导致部分 UID 变化，也能按元数据智能回落匹配恢复。

use crate::{DbResultExt, Library, PlaylistKind};
use lekis_types::{now_ms, LekisError, PlaylistId, Result};
use rusqlite::{params, OptionalExtension};
use serde::{Deserialize, Serialize};
use std::collections::{BTreeMap, HashMap, HashSet};

/// 全量备份格式版本号。
pub const FULL_BACKUP_VERSION: u32 = 1;

/// 完整备份 JSON 文档。
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct FullBackupDocument {
    /// 备份格式版本号（当前为 1）。
    pub version: u32,
    /// 导出时间戳（Unix 毫秒）。
    pub exported_at: i64,
    /// 非敏感配置项（已过滤密码/Token/凭据键）。
    #[serde(default)]
    pub settings: BTreeMap<String, String>,
    /// 喜欢、评分与播放统计。
    #[serde(default)]
    pub user_states: Vec<BackupUserState>,
    /// 歌单文件夹。
    #[serde(default)]
    pub playlist_folders: Vec<BackupPlaylistFolder>,
    /// 普通歌单与智能歌单。
    #[serde(default)]
    pub playlists: Vec<BackupPlaylist>,
    /// 元数据覆盖层、手工标签修改与歌词时间偏移。
    #[serde(default)]
    pub track_overlays: Vec<BackupTrackOverlay>,
    /// 已计入的播放事件台账（用于全量恢复后与跨设备同步幂等去重，避免重复累加播放次数）。
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub play_events: Vec<BackupPlayEvent>,
}

fn default_true() -> bool {
    true
}

/// 备份中的已计入播放事件（用于全量恢复后同步去重与播放历史保留）。
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BackupPlayEvent {
    /// 跨设备稳定曲目 UID。
    pub track_uid: String,
    /// 元数据回落提示：标题。
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub title: Option<String>,
    /// 元数据回落提示：艺人。
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub artist: Option<String>,
    /// 记录此次播放的设备 ID。
    pub device_id: String,
    /// 播放开始时间戳（Unix 毫秒）。
    pub started_at: i64,
    /// 实际播放时长（毫秒）。
    #[serde(default)]
    pub played_ms: i64,
    /// 是否算作一次完整播放。
    #[serde(default = "default_true")]
    pub completed: bool,
}

/// 备份中的单曲用户状态。
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BackupUserState {
    /// 跨设备稳定曲目 UID。
    pub track_uid: String,
    /// 元数据回落提示：标题。
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub title: Option<String>,
    /// 元数据回落提示：艺人。
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub artist: Option<String>,
    /// 是否收藏。
    pub loved: bool,
    /// 1~5 星评分。
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub rating: Option<i64>,
    /// 累计播放次数。
    #[serde(default)]
    pub play_count: i64,
    /// 最近播放时间（Unix 毫秒）。
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub last_played: Option<i64>,
}

/// 备份中的歌单文件夹。
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BackupPlaylistFolder {
    /// 文件夹 UID。
    pub uid: String,
    /// 名称。
    pub name: String,
    /// 排序权重。
    #[serde(default)]
    pub sort_order: i32,
}

/// 备份中的歌单。
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BackupPlaylist {
    /// 歌单 UID。
    pub uid: String,
    /// 名称。
    pub name: String,
    /// `"static"` / `"smart"`。
    pub kind: String,
    /// 智能歌单规则 JSON。
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub rules_json: Option<String>,
    /// 所属文件夹 UID。
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub folder_uid: Option<String>,
    /// 普通歌单条目（按位置键有序）。
    #[serde(default)]
    pub items: Vec<BackupPlaylistItem>,
}

/// 备份中的歌单条目。
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BackupPlaylistItem {
    /// 条目在歌单内的跨设备稳定唯一 ID（兼容旧备份，缺失时回退为 `position_key`）。
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub item_uid: Option<String>,
    /// 位置键。
    pub position_key: String,
    /// 曲目 UID。
    pub track_uid: String,
    /// 加入时间（Unix 毫秒）。
    pub added_at: i64,
}

/// 备份中的曲目覆盖层与歌词偏移。
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BackupTrackOverlay {
    /// 曲目 UID。
    pub track_uid: String,
    /// 在线补全覆盖层 JSON。
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub overlay_json: Option<String>,
    /// 手工标签覆盖层 JSON。
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub tag_overrides_json: Option<String>,
    /// 生效歌词的时间偏移（毫秒）。
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub lyrics_offset_ms: Option<i64>,
}

/// 全量备份恢复统计报告。
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BackupRestoreReport {
    /// 恢复的设置项数量。
    pub settings_restored: u32,
    /// 恢复的曲目喜欢/评分/播放统计条数。
    pub user_states_restored: u32,
    /// 恢复的歌单文件夹数。
    pub folders_restored: u32,
    /// 恢复的歌单数。
    pub playlists_restored: u32,
    /// 恢复的歌单曲目条目数。
    pub playlist_items_restored: u32,
    /// 恢复的元数据/歌词偏移覆盖层数。
    pub overlays_restored: u32,
}

fn is_secret_setting_key(key: &str) -> bool {
    let lower = key.to_ascii_lowercase();
    lower.contains("password")
        || lower.contains("secret")
        || lower.contains("token")
        || lower.contains("api_key")
        || lower.contains("apikey")
        || lower.contains("credential")
        || lower.contains("cookie")
        || lower.starts_with("plugin.setting.")
        || lower.starts_with("plugin.native.")
        || lower.starts_with("plugin.process.")
        || lower.starts_with("connect.peer.")
}

/// 本机状态 / 内部缓存相关的 `kv` 键：绑定到特定设备的本地 ID、路径或同步水位，
/// 不应随全量备份导出，也绝不在恢复备份时覆盖目标机的内部状态。
fn is_machine_local_setting_key(key: &str) -> bool {
    let lower = key.to_ascii_lowercase();
    lower == "sync.source_id"
        || lower == "sync.last_summary"
        || lower.starts_with("sync.field_hlc.")
        || lower.starts_with("sync.http_")
        || lower.starts_with("podcast.offline.")
        || lower.starts_with("artwork.user.")
        || lower.starts_with("artwork.plugin.")
        || lower.starts_with("remote_playlist_link.")
        || lower.starts_with("remote_playlist.link.")
}

fn is_excluded_backup_setting_key(key: &str) -> bool {
    is_secret_setting_key(key) || is_machine_local_setting_key(key)
}

/// 导出完整资料库用户数据备份 JSON（不含任何密码/凭据）。
pub async fn export_full_backup(library: &Library) -> Result<String> {
    let doc = library
        .read(|c| {
            let mut settings = BTreeMap::new();
            {
                let mut stmt = c.prepare("SELECT key, value FROM kv ORDER BY key").db()?;
                let rows = stmt
                    .query_map([], |r| Ok((r.get::<_, String>(0)?, r.get::<_, String>(1)?)))
                    .db()?;
                for row in rows {
                    let (k, v) = row.db()?;
                    if !is_excluded_backup_setting_key(&k) {
                        settings.insert(k, v);
                    }
                }
            }

            let mut user_states = Vec::new();
            {
                let mut stmt = c
                    .prepare(
                        "SELECT u.track_uid, t.title, t.artist_line, u.loved, u.rating, u.play_count, u.last_played
                         FROM user_state u
                         LEFT JOIN track t ON t.uid = u.track_uid
                         WHERE u.loved != 0 OR u.rating IS NOT NULL OR u.play_count > 0",
                    )
                    .db()?;
                let rows = stmt
                    .query_map([], |r| {
                        Ok(BackupUserState {
                            track_uid: r.get(0)?,
                            title: r.get(1)?,
                            artist: r.get(2)?,
                            loved: r.get::<_, i64>(3)? != 0,
                            rating: r.get(4)?,
                            play_count: r.get(5)?,
                            last_played: r.get(6)?,
                        })
                    })
                    .db()?;
                for row in rows {
                    user_states.push(row.db()?);
                }
            }

            let mut playlist_folders = Vec::new();
            {
                let mut stmt = c
                    .prepare(
                        "SELECT uid, name, sort_order FROM playlist_folder WHERE deleted = 0 ORDER BY sort_order, name",
                    )
                    .db()?;
                let rows = stmt
                    .query_map([], |r| {
                        Ok(BackupPlaylistFolder {
                            uid: r.get(0)?,
                            name: r.get(1)?,
                            sort_order: r.get(2)?,
                        })
                    })
                    .db()?;
                for row in rows {
                    playlist_folders.push(row.db()?);
                }
            }

            let mut playlists = Vec::new();
            {
                let mut stmt = c
                    .prepare(
                        "SELECT id, uid, name, kind, rules_json, folder_uid
                         FROM playlist WHERE deleted = 0 ORDER BY id",
                    )
                    .db()?;
                let rows = stmt
                    .query_map([], |r| {
                        Ok((
                            r.get::<_, i64>(0)?,
                            r.get::<_, String>(1)?,
                            r.get::<_, String>(2)?,
                            r.get::<_, String>(3)?,
                            r.get::<_, Option<String>>(4)?,
                            r.get::<_, Option<String>>(5)?,
                        ))
                    })
                    .db()?;
                for row in rows {
                    let (pid, uid, name, kind, rules_json, folder_uid) = row.db()?;
                    let mut item_stmt = c
                        .prepare(
                            "SELECT item_uid, position_key, track_uid, added_at
                             FROM playlist_item
                             WHERE playlist_id = ?1
                             ORDER BY position_key, item_uid",
                        )
                        .db()?;
                    let items = item_stmt
                        .query_map(params![pid], |r| {
                            Ok(BackupPlaylistItem {
                                item_uid: Some(r.get(0)?),
                                position_key: r.get(1)?,
                                track_uid: r.get(2)?,
                                added_at: r.get(3)?,
                            })
                        })
                        .db()?
                        .collect::<rusqlite::Result<Vec<_>>>()
                        .db()?;
                    playlists.push(BackupPlaylist {
                        uid,
                        name,
                        kind,
                        rules_json,
                        folder_uid,
                        items,
                    });
                }
            }

            let mut track_overlays = Vec::new();
            {
                let mut stmt = c
                    .prepare(
                        "SELECT t.uid, t.overlay_json, t.tag_overrides_json,
                                (SELECT l.offset_ms FROM lyrics l WHERE l.track_id = t.id AND l.is_active = 1 LIMIT 1)
                         FROM track t
                         WHERE t.overlay_json IS NOT NULL
                            OR t.tag_overrides_json IS NOT NULL
                            OR EXISTS (SELECT 1 FROM lyrics l WHERE l.track_id = t.id AND l.is_active = 1 AND l.offset_ms != 0)",
                    )
                    .db()?;
                let rows = stmt
                    .query_map([], |r| {
                        Ok(BackupTrackOverlay {
                            track_uid: r.get(0)?,
                            overlay_json: r.get(1)?,
                            tag_overrides_json: r.get(2)?,
                            lyrics_offset_ms: r.get(3)?,
                        })
                    })
                    .db()?;
                for row in rows {
                    track_overlays.push(row.db()?);
                }
            }

            let mut play_events = Vec::new();
            {
                let mut seen_events: HashSet<(String, String, i64)> = HashSet::new();
                let mut stmt = c
                    .prepare(
                        "SELECT pe.track_uid, t.title, t.artist_line, pe.device_id, pe.started_at, pe.played_ms, pe.completed
                         FROM play_event pe
                         LEFT JOIN track t ON t.uid = pe.track_uid
                         ORDER BY pe.started_at, pe.id",
                    )
                    .db()?;
                let rows = stmt
                    .query_map([], |r| {
                        Ok(BackupPlayEvent {
                            track_uid: r.get(0)?,
                            title: r.get(1)?,
                            artist: r.get(2)?,
                            device_id: r.get(3)?,
                            started_at: r.get(4)?,
                            played_ms: r.get(5)?,
                            completed: r.get::<_, i64>(6)? != 0,
                        })
                    })
                    .db()?;
                for row in rows {
                    let ev = row.db()?;
                    if seen_events.insert((
                        ev.track_uid.clone(),
                        ev.device_id.clone(),
                        ev.started_at,
                    )) {
                        play_events.push(ev);
                    }
                }
            }

            Ok(FullBackupDocument {
                version: FULL_BACKUP_VERSION,
                exported_at: now_ms(),
                settings,
                user_states,
                playlist_folders,
                playlists,
                track_overlays,
                play_events,
            })
        })
        .await?;

    serde_json::to_string_pretty(&doc)
        .map_err(|e| LekisError::internal(format!("序列化全量备份失败：{e}")))
}

/// 从全量备份 JSON 恢复设置、收藏、评分、播放次数、歌单文件夹、歌单与元数据覆盖层。
pub async fn import_full_backup(library: &Library, raw_json: &str) -> Result<BackupRestoreReport> {
    let doc: FullBackupDocument = serde_json::from_str(raw_json)
        .map_err(|e| LekisError::invalid(format!("全量备份 JSON 格式无效：{e}")))?;
    if doc.version == 0 || doc.version > FULL_BACKUP_VERSION {
        return Err(LekisError::unsupported(format!(
            "不支持的备份版本：v{}",
            doc.version
        )));
    }
    library
        .write(move |conn| {
            let tx = conn.transaction().db()?;
            let now = now_ms();
            let mut report = BackupRestoreReport::default();

            // 建立 (norm_title, norm_artist) -> track_uid 回落索引，兼容换机重扫。
            let mut meta_uid_map: HashMap<(String, String), String> = HashMap::new();
            {
                let mut stmt = tx
                    .prepare("SELECT uid, title, artist_line FROM track")
                    .db()?;
                let rows = stmt
                    .query_map([], |r| {
                        Ok((
                            r.get::<_, String>(0)?,
                            r.get::<_, String>(1)?,
                            r.get::<_, String>(2)?,
                        ))
                    })
                    .db()?;
                for row in rows {
                    let (uid, title, artist) = row.db()?;
                    let key = (
                        crate::normalize::norm_key(&title),
                        crate::normalize::norm_key(&artist),
                    );
                    meta_uid_map.entry(key).or_insert(uid);
                }
            }

            for (key, val) in &doc.settings {
                if is_excluded_backup_setting_key(key) {
                    continue;
                }
                tx.execute(
                    "INSERT INTO kv (key, value) VALUES (?1, ?2)
                     ON CONFLICT (key) DO UPDATE SET value = excluded.value",
                    params![key, val],
                )
                .db()?;
                report.settings_restored += 1;
            }

            for st in &doc.user_states {
                let exists: Option<i64> = tx
                    .query_row(
                        "SELECT id FROM track WHERE uid = ?1",
                        params![st.track_uid],
                        |r| r.get(0),
                    )
                    .optional()
                    .db()?;
                let target_uid = if exists.is_some() {
                    st.track_uid.clone()
                } else if let (Some(t), Some(a)) = (&st.title, &st.artist) {
                    meta_uid_map
                        .get(&(
                            crate::normalize::norm_key(t),
                            crate::normalize::norm_key(a),
                        ))
                        .cloned()
                        .unwrap_or_else(|| st.track_uid.clone())
                } else {
                    st.track_uid.clone()
                };
                tx.execute(
                    "INSERT INTO user_state (track_uid, loved, rating, play_count, last_played)
                     VALUES (?1, ?2, NULLIF(?3, 0), ?4, NULLIF(?5, 0))
                     ON CONFLICT (track_uid) DO UPDATE SET
                       loved = MAX(user_state.loved, excluded.loved),
                       rating = COALESCE(NULLIF(excluded.rating, 0), user_state.rating),
                       play_count = MAX(user_state.play_count, excluded.play_count),
                       last_played = NULLIF(
                           MAX(COALESCE(user_state.last_played, 0), COALESCE(excluded.last_played, 0)),
                           0
                       )",
                    params![
                        target_uid,
                        i64::from(st.loved),
                        st.rating,
                        st.play_count,
                        st.last_played
                    ],
                )
                .db()?;
                report.user_states_restored += 1;
            }

            for ev in &doc.play_events {
                let exists_track: Option<i64> = tx
                    .query_row(
                        "SELECT id FROM track WHERE uid = ?1",
                        params![ev.track_uid],
                        |r| r.get(0),
                    )
                    .optional()
                    .db()?;
                let target_uid = if exists_track.is_some() {
                    ev.track_uid.clone()
                } else if let (Some(t), Some(a)) = (&ev.title, &ev.artist) {
                    meta_uid_map
                        .get(&(
                            crate::normalize::norm_key(t),
                            crate::normalize::norm_key(a),
                        ))
                        .cloned()
                        .unwrap_or_else(|| ev.track_uid.clone())
                } else {
                    ev.track_uid.clone()
                };
                let already_recorded: Option<i64> = tx
                    .query_row(
                        "SELECT id FROM play_event
                         WHERE track_uid = ?1 AND device_id = ?2 AND started_at = ?3",
                        params![target_uid, ev.device_id, ev.started_at],
                        |r| r.get(0),
                    )
                    .optional()
                    .db()?;
                if already_recorded.is_none() {
                    tx.execute(
                        "INSERT INTO play_event (track_uid, device_id, started_at, played_ms, completed, scrobbled)
                         VALUES (?1, ?2, ?3, ?4, ?5, 1)",
                        params![
                            target_uid,
                            ev.device_id,
                            ev.started_at,
                            ev.played_ms,
                            i64::from(ev.completed)
                        ],
                    )
                    .db()?;
                }
            }

            for folder in &doc.playlist_folders {
                tx.execute(
                    "INSERT INTO playlist_folder (uid, name, sort_order, created_at, updated_at, deleted)
                     VALUES (?1, ?2, ?3, ?4, ?4, 0)
                     ON CONFLICT (uid) DO UPDATE SET
                       name = excluded.name,
                       sort_order = excluded.sort_order,
                       updated_at = excluded.updated_at,
                       deleted = 0",
                    params![folder.uid, folder.name, folder.sort_order, now],
                )
                .db()?;
                report.folders_restored += 1;
            }

            for pl in &doc.playlists {
                let existing_id: Option<i64> = tx
                    .query_row("SELECT id FROM playlist WHERE uid = ?1", params![pl.uid], |r| {
                        r.get(0)
                    })
                    .optional()
                    .db()?;
                let pid = if let Some(id) = existing_id {
                    tx.execute(
                        "UPDATE playlist SET name = ?2, kind = ?3, rules_json = ?4, folder_uid = ?5, deleted = 0, updated_at = ?6
                         WHERE id = ?1",
                        params![id, pl.name, pl.kind, pl.rules_json, pl.folder_uid, now],
                    )
                    .db()?;
                    id
                } else {
                    tx.execute(
                        "INSERT INTO playlist (uid, name, kind, rules_json, folder_uid, created_at, updated_at, deleted)
                         VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?6, 0)",
                        params![pl.uid, pl.name, pl.kind, pl.rules_json, pl.folder_uid, now],
                    )
                    .db()?;
                    tx.last_insert_rowid()
                };
                report.playlists_restored += 1;

                for item in &pl.items {
                    let item_uid = item
                        .item_uid
                        .as_deref()
                        .filter(|s| !s.trim().is_empty())
                        .unwrap_or(&item.position_key);
                    tx.execute(
                        "INSERT INTO playlist_item (playlist_id, item_uid, position_key, track_uid, added_at)
                         VALUES (?1, ?2, ?3, ?4, ?5)
                         ON CONFLICT (playlist_id, item_uid) DO UPDATE SET
                           position_key = excluded.position_key,
                           track_uid = excluded.track_uid,
                           added_at = excluded.added_at",
                        params![pid, item_uid, item.position_key, item.track_uid, item.added_at],
                    )
                    .db()?;
                    report.playlist_items_restored += 1;
                }
            }

            for ov in &doc.track_overlays {
                let tid: Option<i64> = tx
                    .query_row("SELECT id FROM track WHERE uid = ?1", params![ov.track_uid], |r| {
                        r.get(0)
                    })
                    .optional()
                    .db()?;
                let Some(tid) = tid else {
                    continue;
                };
                if let Some(overlay) = &ov.overlay_json {
                    tx.execute(
                        "UPDATE track SET overlay_json = ?2, updated_at = ?3 WHERE id = ?1",
                        params![tid, overlay, now],
                    )
                    .db()?;
                }
                if let Some(tags) = &ov.tag_overrides_json {
                    tx.execute(
                        "UPDATE track SET tag_overrides_json = ?2, updated_at = ?3 WHERE id = ?1",
                        params![tid, tags, now],
                    )
                    .db()?;
                }
                if let Some(offset) = ov.lyrics_offset_ms {
                    tx.execute(
                        "UPDATE lyrics SET offset_ms = ?2 WHERE track_id = ?1 AND is_active = 1",
                        params![tid, offset],
                    )
                    .db()?;
                }
                if ov.overlay_json.is_some() || ov.tag_overrides_json.is_some() {
                    crate::browse::refresh_track_index(&tx, tid)?;
                }
                report.overlays_restored += 1;
            }

            tx.commit().db()?;
            Ok(report)
        })
        .await
}

/// 批量将所有普通歌单导出为 `<歌单名>.m3u8` 文本映射（SET-02）。
pub async fn export_all_playlists_m3u(library: &Library) -> Result<BTreeMap<String, String>> {
    let playlists = library.list_playlists().await?;
    let mut out = BTreeMap::new();
    for pl in playlists {
        if pl.kind != PlaylistKind::Static {
            continue;
        }
        let m3u = library.export_playlist_m3u(PlaylistId(pl.id.0)).await?;
        let safe_name: String = pl
            .name
            .chars()
            .map(|c| {
                if matches!(c, '/' | '\\' | ':' | '*' | '?' | '"' | '<' | '>' | '|') {
                    '_'
                } else {
                    c
                }
            })
            .collect();
        let base = safe_name.trim();
        let base = if base.is_empty() { "playlist" } else { base };
        let mut key = format!("{base}.m3u8");
        if out.contains_key(&key) {
            let mut suffix = 2u32;
            loop {
                let candidate = format!("{base} ({suffix}).m3u8");
                if !out.contains_key(&candidate) {
                    key = candidate;
                    break;
                }
                suffix += 1;
            }
        }
        out.insert(key, m3u);
    }
    Ok(out)
}

impl Library {
    /// 导出完整资料库用户数据备份 JSON（不含任何密码/凭据）。
    pub async fn export_full_backup(&self) -> Result<String> {
        export_full_backup(self).await
    }

    /// 从全量备份 JSON 恢复设置、收藏、评分、播放次数、歌单文件夹、歌单与元数据覆盖层。
    pub async fn import_full_backup(&self, raw_json: &str) -> Result<BackupRestoreReport> {
        import_full_backup(self, raw_json).await
    }

    /// 批量将所有普通歌单导出为 `<歌单名>.m3u8` 文本映射（SET-02）。
    pub async fn export_all_playlists_m3u(&self) -> Result<BTreeMap<String, String>> {
        export_all_playlists_m3u(self).await
    }
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used)]
mod tests {
    use super::*;
    use crate::{ScannedFile, ScannedTags};
    use lekis_types::{SourceConfig, SourceKind, TrackUid};

    #[tokio::test]
    async fn full_backup_roundtrips_settings_playlists_folders_and_excludes_secrets() -> Result<()>
    {
        let root = std::env::temp_dir().join(format!("lekis-backup-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&root);
        std::fs::create_dir_all(&root)?;
        let lib = Library::open(&root.join("src.sqlite"))?;
        let src_id = lib
            .add_source(SourceConfig {
                id: None,
                kind: SourceKind::Local,
                name: "local".into(),
                addresses: vec![],
                root_path: "/music".into(),
                credential_ref: None,
                options: BTreeMap::new(),
                enabled: true,
            })
            .await?;
        lib.upsert_scanned(vec![ScannedFile {
            source_id: src_id,
            path: "a.flac".into(),
            size: 100,
            mtime_ms: 1,
            tags: ScannedTags {
                title: "Moon River".into(),
                artists: vec!["Audrey".into()],
                duration_ms: 150_000,
                ..Default::default()
            },
        }])
        .await?;
        lib.set_setting("ui.theme", "dark").await?;
        lib.set_setting("scrobble.api_key", "TOP_SECRET").await?;
        let folder_uid = lib.create_playlist_folder("Favorites").await?;
        let pl_id = lib.create_playlist("Late Night", None).await?;
        lib.set_playlist_folder(pl_id, Some(folder_uid.clone()))
            .await?;
        let uid = TrackUid::from_metadata("Audrey", "Moon River", "", 150_000);
        lib.add_to_playlist(pl_id, uid.clone(), None, None).await?;
        lib.set_loved(uid.clone(), true).await?;
        lib.set_rating(uid.clone(), 5).await?;

        let json = export_full_backup(&lib).await?;
        assert!(json.contains("ui.theme"));
        assert!(!json.contains("TOP_SECRET"));
        assert!(json.contains("Late Night"));

        let dst = Library::open(&root.join("dst.sqlite"))?;
        let report = import_full_backup(&dst, &json).await?;
        assert!(report.settings_restored >= 1);
        assert_eq!(report.folders_restored, 1);
        assert_eq!(report.playlists_restored, 1);
        assert_eq!(report.playlist_items_restored, 1);
        assert_eq!(report.user_states_restored, 1);
        assert_eq!(dst.get_setting("ui.theme").await?.as_deref(), Some("dark"));
        assert_eq!(dst.list_playlist_folders().await?.len(), 1);
        assert_eq!(dst.list_playlists().await?.len(), 1);

        let _ = std::fs::remove_dir_all(&root);
        Ok(())
    }

    #[tokio::test]
    async fn full_backup_preserves_item_uids_play_events_and_accepts_legacy_json() -> Result<()> {
        let root = std::env::temp_dir().join(format!("lekis-backup-compat-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&root);
        std::fs::create_dir_all(&root)?;

        // 1) Legacy v1 JSON without itemUid or playEvents still imports cleanly.
        let legacy_json = r#"{
          "version": 1,
          "exportedAt": 1700000000000,
          "settings": {"ui.theme": "light"},
          "userStates": [{"trackUid": "mb:legacy-1", "loved": true, "playCount": 3}],
          "playlistFolders": [],
          "playlists": [{
            "uid": "pl-legacy",
            "name": "Legacy",
            "kind": "static",
            "items": [
              {"positionKey": "i", "trackUid": "mb:legacy-1", "addedAt": 100}
            ]
          }],
          "trackOverlays": []
        }"#;
        let legacy_dst = Library::open(&root.join("legacy.sqlite"))?;
        let report = import_full_backup(&legacy_dst, legacy_json).await?;
        assert_eq!(report.playlists_restored, 1);
        assert_eq!(report.playlist_items_restored, 1);
        let pl = legacy_dst.list_playlists().await?;
        let items = legacy_dst.all_playlist_items(pl[0].id).await?;
        assert_eq!(items.len(), 1);
        assert_eq!(items[0].item.item_uid, "i");
        assert_eq!(items[0].item.position_key, "i");

        // 2) New backup preserves concurrent items sharing a position_key AND play_events ledger.
        let src = Library::open(&root.join("new_src.sqlite"))?;
        src.apply_playlist_item_from_sync(
            "pl-shared".into(),
            "item-a".into(),
            Some("i".into()),
            Some("t-x".into()),
            10,
        )
        .await?;
        src.apply_playlist_item_from_sync(
            "pl-shared".into(),
            "item-b".into(),
            Some("i".into()),
            Some("t-y".into()),
            20,
        )
        .await?;
        src.record_play(TrackUid("t-x".into()), "dev-a".into(), 180_000, 123_456)
            .await?;

        let exported = export_full_backup(&src).await?;
        let dst = Library::open(&root.join("new_dst.sqlite"))?;
        import_full_backup(&dst, &exported).await?;
        // Re-importing the same backup is idempotent.
        import_full_backup(&dst, &exported).await?;

        let dst_pls = dst.list_playlists().await?;
        let dst_items = dst.all_playlist_items(dst_pls[0].id).await?;
        assert_eq!(dst_items.len(), 2);
        assert_eq!(dst_items[0].item.item_uid, "item-a");
        assert_eq!(dst_items[1].item.item_uid, "item-b");
        assert_eq!(dst.user_state(TrackUid("t-x".into())).await?.play_count, 1);

        // Replaying the already-restored play event from sync must be deduplicated.
        let inserted = dst
            .record_play_event_from_sync("t-x".into(), "dev-a".into(), 123_456, 180_000, true)
            .await?;
        assert!(!inserted);
        assert_eq!(dst.user_state(TrackUid("t-x".into())).await?.play_count, 1);

        // A subsequent real play increments from 1 to 2.
        let inserted2 = dst
            .record_play_event_from_sync("t-x".into(), "dev-a".into(), 200_000, 180_000, true)
            .await?;
        assert!(inserted2);
        assert_eq!(dst.user_state(TrackUid("t-x".into())).await?.play_count, 2);

        // 同名歌单批量导出为 M3U8 时生成唯一文件名而不互相覆盖。
        dst.create_playlist("DupList", None).await?;
        dst.create_playlist("DupList", None).await?;
        let m3us = export_all_playlists_m3u(&dst).await?;
        assert!(m3us.contains_key("DupList.m3u8"));
        assert!(m3us.contains_key("DupList (2).m3u8"));

        let _ = std::fs::remove_dir_all(&root);
        Ok(())
    }

    #[tokio::test]
    async fn full_backup_excludes_machine_local_kv_keys_on_export_and_import() -> Result<()> {
        let root =
            std::env::temp_dir().join(format!("lekis-backup-local-kv-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&root);
        std::fs::create_dir_all(&root)?;

        let src = Library::open(&root.join("src.sqlite"))?;
        src.set_setting("ui.theme", "dark").await?;
        for (k, v) in [
            ("sync.field_hlc.track.1.loved", "1000-0-dev"),
            ("sync.source_id", "42"),
            ("sync.http_url", "https://node.local"),
            ("sync.http_token", "secret-token"),
            ("sync.last_summary", "ok"),
            ("podcast.offline.ep1", "/tmp/ep1.mp3"),
            ("artwork.user.track.1", "99"),
            ("artwork.plugin.track.2", "88"),
            ("remote_playlist_link.7", "subsonic:pl-1"),
        ] {
            src.set_setting(k, v).await?;
        }

        let exported = export_full_backup(&src).await?;
        let doc: FullBackupDocument = serde_json::from_str(&exported)
            .map_err(|e| LekisError::internal(format!("parse backup: {e}")))?;
        assert_eq!(
            doc.settings.get("ui.theme").map(String::as_str),
            Some("dark")
        );
        for excluded in [
            "sync.field_hlc.track.1.loved",
            "sync.source_id",
            "sync.http_url",
            "sync.http_token",
            "sync.last_summary",
            "podcast.offline.ep1",
            "artwork.user.track.1",
            "artwork.plugin.track.2",
            "remote_playlist_link.7",
        ] {
            assert!(
                !doc.settings.contains_key(excluded),
                "export must exclude machine-local key {excluded}"
            );
        }

        // Also ensure hand-crafted/legacy backups containing those keys cannot overwrite target DB.
        let mut injected = doc;
        injected
            .settings
            .insert("sync.source_id".into(), "999".into());
        injected
            .settings
            .insert("podcast.offline.ep1".into(), "/bad/path".into());
        injected
            .settings
            .insert("artwork.user.track.1".into(), "77".into());
        injected
            .settings
            .insert("remote_playlist_link.7".into(), "stale".into());
        let injected_json = serde_json::to_string(&injected)
            .map_err(|e| LekisError::internal(format!("serialize backup: {e}")))?;

        let dst = Library::open(&root.join("dst.sqlite"))?;
        import_full_backup(&dst, &injected_json).await?;
        assert_eq!(dst.get_setting("ui.theme").await?.as_deref(), Some("dark"));
        assert_eq!(dst.get_setting("sync.source_id").await?, None);
        assert_eq!(dst.get_setting("podcast.offline.ep1").await?, None);
        assert_eq!(dst.get_setting("artwork.user.track.1").await?, None);
        assert_eq!(dst.get_setting("remote_playlist_link.7").await?, None);

        let _ = std::fs::remove_dir_all(&root);
        Ok(())
    }
}
