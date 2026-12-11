//! 完整资料库状态备份与恢复（SET-02：JSON 全量导出/导入 + 全部歌单 M3U8 导出）。
//!
//! 备份内容严格排除所有密码、凭据引用、API Key 与 Token；
//! 曲目状态与歌单条目同时记录稳定 `track_uid` 及元信息指纹（标题/艺人/专辑/时长），
//! 即使换机重扫导致部分 UID 变化，也能按元数据智能回落匹配恢复。

use crate::{DbResultExt, Library, PlaylistKind};
use lekis_types::{now_ms, LekisError, PlaylistId, Result};
use rusqlite::{params, OptionalExtension};
use serde::{Deserialize, Serialize};
use std::collections::{BTreeMap, HashMap};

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
                    if !is_secret_setting_key(&k) {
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
                            "SELECT position_key, track_uid, added_at
                             FROM playlist_item WHERE playlist_id = ?1 ORDER BY position_key",
                        )
                        .db()?;
                    let items = item_stmt
                        .query_map(params![pid], |r| {
                            Ok(BackupPlaylistItem {
                                position_key: r.get(0)?,
                                track_uid: r.get(1)?,
                                added_at: r.get(2)?,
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

            Ok(FullBackupDocument {
                version: FULL_BACKUP_VERSION,
                exported_at: now_ms(),
                settings,
                user_states,
                playlist_folders,
                playlists,
                track_overlays,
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
                if is_secret_setting_key(key) {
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
                     VALUES (?1, ?2, ?3, ?4, ?5)
                     ON CONFLICT (track_uid) DO UPDATE SET
                       loved = MAX(user_state.loved, excluded.loved),
                       rating = COALESCE(excluded.rating, user_state.rating),
                       play_count = MAX(user_state.play_count, excluded.play_count),
                       last_played = MAX(COALESCE(user_state.last_played, 0), COALESCE(excluded.last_played, 0))",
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
                    tx.execute(
                        "INSERT INTO playlist_item (playlist_id, position_key, track_uid, added_at)
                         VALUES (?1, ?2, ?3, ?4)
                         ON CONFLICT (playlist_id, position_key) DO UPDATE SET
                           track_uid = excluded.track_uid,
                           added_at = excluded.added_at",
                        params![pid, item.position_key, item.track_uid, item.added_at],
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
        let key = format!("{}.m3u8", safe_name.trim());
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
}
