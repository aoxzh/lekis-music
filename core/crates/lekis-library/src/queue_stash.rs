//! 命名播放队列暂存（Issue #33：多队列 / 可恢复队列会话快照）。
//!
//! 本机表 `queue_stash` 不参与跨设备 HLC 同步，复用 [`crate::playback_state`] 的
//! `PlayableId` 过滤与游标修复规则，支持曲库曲目、网络电台与播客单集，并明确隔离
//! 仅内存存活的 `ConnectMedia`（拖放/副本/未入库 VFS/DLNA/接力）临时条目。

use crate::db::DbResultExt;
use crate::playback_state::{
    filter_persistable_queue, filter_valid_queue, parse_repeat, parse_shuffle, repeat_str,
    save_playback_state_row, shuffle_str, FilteredQueue, PlaybackStateRow,
};
use crate::tracks::{map_track_row, TRACK_ROW_COLUMNS};
use crate::Library;
use lekis_types::{
    ArtworkId, ErrorCode, LekisError, PlayableId, RepeatMode, Result, ShuffleMode, TrackId,
};
use rusqlite::{params, Connection, OptionalExtension};

/// 最多允许保存的命名队列暂存条数（防止异常脚本无限膨胀本地库）。
pub const MAX_QUEUE_STASHES: usize = 100;

/// 队列暂存名称最大字符数。
pub const MAX_QUEUE_STASH_NAME_CHARS: usize = 120;

/// 用于首页快捷恢复架与队列切换器展示的轻量暂存摘要。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct QueueStashSummary {
    /// 自增主键 ID。
    pub id: i64,
    /// 用户命名。
    pub name: String,
    /// 队列内可播放曲目总数。
    pub track_count: u32,
    /// 当前播放游标（0-based）。
    pub current_index: u32,
    /// 当前曲目进度（毫秒）。
    pub position_ms: u64,
    /// 随机模式。
    pub shuffle: ShuffleMode,
    /// 循环模式。
    pub repeat: RepeatMode,
    /// 当前曲目 ID（用于封面加载或区分电台/播客）。
    pub current_track_id: Option<TrackId>,
    /// 当前曲目标题。
    pub current_track_title: Option<String>,
    /// 当前曲目艺人 / 节目名。
    pub current_track_artist: Option<String>,
    /// 当前曲目总时长（毫秒；电台或未知时为 0）。
    pub current_track_duration_ms: u64,
    /// 当前曲目封面 ID（如有）。
    pub current_artwork_id: Option<ArtworkId>,
    /// 当前曲目是否有本地副本（供 UI 封面懒加载判定）。
    pub current_track_is_local: bool,
    /// 创建时间（Unix 毫秒）。
    pub created_at: i64,
    /// 最近使用 / 更新时间（Unix 毫秒）。
    pub updated_at: i64,
}

/// 切换暂存时读出的完整可恢复队列数据。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct QueueStashData {
    /// 自增主键 ID。
    pub id: i64,
    /// 用户命名。
    pub name: String,
    /// 按播放顺序排列的存活曲目 ID（若原队列曲目已被全部删除则为空）。
    pub queue: Vec<TrackId>,
    /// 修正后的当前下标。
    pub current_index: u32,
    /// 修正后的当前进度（毫秒；若原当前曲目已被删除则归零）。
    pub position_ms: u64,
    /// 随机模式。
    pub shuffle: ShuffleMode,
    /// 循环模式。
    pub repeat: RepeatMode,
    /// 读取时发现已从资料库删除并被剔除的曲目数。
    pub dropped_missing_tracks: u32,
    /// 创建时间（Unix 毫秒）。
    pub created_at: i64,
    /// 最近使用 / 更新时间（Unix 毫秒）。
    pub updated_at: i64,
}

/// 写入 / 更新一条队列暂存所需的原始快照输入。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct QueueStashWriteInput {
    /// 按播放顺序排列的原始队列（保存时会自动剔除临时媒体）。
    pub queue: Vec<TrackId>,
    /// 当前曲目下标。
    pub current_index: u32,
    /// 当前曲目进度（毫秒）。
    pub position_ms: u64,
    /// 随机模式。
    pub shuffle: ShuffleMode,
    /// 循环模式。
    pub repeat: RepeatMode,
    /// 时间戳（Unix 毫秒）。
    pub now_ms: i64,
}

struct RawStashRow {
    id: i64,
    name: String,
    queue_json: String,
    queue_index: i64,
    position_ms: i64,
    shuffle: String,
    repeat_mode: String,
    current_track_id: Option<i64>,
    track_count: i64,
    created_at: i64,
    updated_at: i64,
}

struct PlayablePreview {
    title: String,
    artist: String,
    duration_ms: u64,
    artwork_id: Option<ArtworkId>,
    is_local: bool,
}

impl Library {
    /// 列出全部命名队列暂存（按最近使用 / 更新时间倒序）。
    pub async fn list_queue_stashes(&self) -> Result<Vec<QueueStashSummary>> {
        self.read(|c| {
            let mut stmt = c
                .prepare_cached(
                    "SELECT id, name, queue_json, queue_index, position_ms, shuffle, repeat_mode,
                            current_track_id, track_count, created_at, updated_at
                     FROM queue_stash
                     ORDER BY updated_at DESC, id DESC",
                )
                .db()?;
            let raw_rows: Vec<RawStashRow> = stmt
                .query_map([], map_raw_stash_row)
                .db()?
                .collect::<rusqlite::Result<Vec<_>>>()
                .db()?;
            let mut out = Vec::with_capacity(raw_rows.len());
            for raw in raw_rows {
                out.push(build_summary_row(c, raw)?);
            }
            Ok(out)
        })
        .await
    }

    /// 读取单条队列暂存的摘要信息；不存在返回 `None`。
    pub async fn get_queue_stash_summary(&self, id: i64) -> Result<Option<QueueStashSummary>> {
        self.read(move |c| {
            let Some(raw) = load_raw_stash(c, id)? else {
                return Ok(None);
            };
            Ok(Some(build_summary_row(c, raw)?))
        })
        .await
    }

    /// 读取单条队列暂存的完整队列（自动过滤已删除曲目并修正游标）。
    pub async fn get_queue_stash(&self, id: i64) -> Result<Option<QueueStashData>> {
        self.read(move |c| {
            let Some(raw) = load_raw_stash(c, id)? else {
                return Ok(None);
            };
            let ids = parse_queue_json(&raw.queue_json)?;
            let orig_len = ids.len() as u32;
            let shuffle = parse_shuffle(&raw.shuffle);
            let repeat = parse_repeat(&raw.repeat_mode);
            let Some(filtered) = filter_valid_queue(c, ids, raw.queue_index, raw.position_ms)?
            else {
                return Ok(Some(QueueStashData {
                    id: raw.id,
                    name: raw.name,
                    queue: Vec::new(),
                    current_index: 0,
                    position_ms: 0,
                    shuffle,
                    repeat,
                    dropped_missing_tracks: orig_len,
                    created_at: raw.created_at,
                    updated_at: raw.updated_at,
                }));
            };
            Ok(Some(QueueStashData {
                id: raw.id,
                name: raw.name,
                queue: filtered.queue,
                current_index: filtered.current_index,
                position_ms: filtered.position_ms,
                shuffle,
                repeat,
                dropped_missing_tracks: filtered.dropped_count,
                created_at: raw.created_at,
                updated_at: raw.updated_at,
            }))
        })
        .await
    }

    /// 新建一条命名队列暂存。
    pub async fn create_queue_stash(
        &self,
        name: String,
        input: QueueStashWriteInput,
    ) -> Result<QueueStashSummary> {
        let name = normalize_stash_name(&name)?;
        let filtered = prepare_persistable_input(&input)?;
        let queue_json = serialize_queue(&filtered.queue)?;
        let current_track_id = filtered
            .queue
            .get(filtered.current_index as usize)
            .map(|t| t.0);
        let track_count = filtered.queue.len() as i64;
        let index = filtered.current_index as i64;
        let pos = filtered.position_ms.min(i64::MAX as u64) as i64;
        let shuffle = shuffle_str(input.shuffle);
        let repeat = repeat_str(input.repeat);
        let now = input.now_ms;

        self.write(move |c| {
            let existing_count: i64 = c
                .query_row("SELECT COUNT(*) FROM queue_stash", [], |r| r.get(0))
                .db()?;
            if existing_count as usize >= MAX_QUEUE_STASHES {
                return Err(LekisError::invalid(format!(
                    "已达到队列暂存上限（最多 {MAX_QUEUE_STASHES} 条），请先清理旧暂存"
                )));
            }
            c.execute(
                "INSERT INTO queue_stash
                   (name, queue_json, queue_index, position_ms, shuffle, repeat_mode,
                    current_track_id, track_count, created_at, updated_at)
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?9)",
                params![
                    name,
                    queue_json,
                    index,
                    pos,
                    shuffle,
                    repeat,
                    current_track_id,
                    track_count,
                    now
                ],
            )
            .db()?;
            let id = c.last_insert_rowid();
            let raw = load_raw_stash(c, id)?
                .ok_or_else(|| LekisError::internal("inserted queue_stash row missing"))?;
            build_summary_row(c, raw)
        })
        .await
    }

    /// 用新的队列快照覆写既有暂存（可选同时更新名称）。
    pub async fn overwrite_queue_stash(
        &self,
        id: i64,
        name: Option<String>,
        input: QueueStashWriteInput,
    ) -> Result<QueueStashSummary> {
        let normalized_name = match name {
            Some(raw) if !raw.trim().is_empty() => Some(normalize_stash_name(&raw)?),
            _ => None,
        };
        let filtered = prepare_persistable_input(&input)?;
        let queue_json = serialize_queue(&filtered.queue)?;
        let current_track_id = filtered
            .queue
            .get(filtered.current_index as usize)
            .map(|t| t.0);
        let track_count = filtered.queue.len() as i64;
        let index = filtered.current_index as i64;
        let pos = filtered.position_ms.min(i64::MAX as u64) as i64;
        let shuffle = shuffle_str(input.shuffle);
        let repeat = repeat_str(input.repeat);
        let now = input.now_ms;

        self.write(move |c| {
            let changed = if let Some(new_name) = normalized_name {
                c.execute(
                    "UPDATE queue_stash
                     SET name = ?2, queue_json = ?3, queue_index = ?4, position_ms = ?5,
                         shuffle = ?6, repeat_mode = ?7, current_track_id = ?8,
                         track_count = ?9, updated_at = ?10
                     WHERE id = ?1",
                    params![
                        id,
                        new_name,
                        queue_json,
                        index,
                        pos,
                        shuffle,
                        repeat,
                        current_track_id,
                        track_count,
                        now
                    ],
                )
                .db()?
            } else {
                c.execute(
                    "UPDATE queue_stash
                     SET queue_json = ?2, queue_index = ?3, position_ms = ?4,
                         shuffle = ?5, repeat_mode = ?6, current_track_id = ?7,
                         track_count = ?8, updated_at = ?9
                     WHERE id = ?1",
                    params![
                        id,
                        queue_json,
                        index,
                        pos,
                        shuffle,
                        repeat,
                        current_track_id,
                        track_count,
                        now
                    ],
                )
                .db()?
            };
            if changed == 0 {
                return Err(LekisError::not_found(format!("queue stash {id} not found")));
            }
            let raw = load_raw_stash(c, id)?
                .ok_or_else(|| LekisError::not_found(format!("queue stash {id} not found")))?;
            build_summary_row(c, raw)
        })
        .await
    }

    /// 将当前活跃播放状态回写到已绑定的队列暂存（过滤后为空则保持原记录不变）。
    pub async fn update_queue_stash_state(
        &self,
        id: i64,
        input: QueueStashWriteInput,
    ) -> Result<bool> {
        let Some(filtered) =
            filter_persistable_queue(&input.queue, input.current_index, input.position_ms)
        else {
            return Ok(false);
        };
        let queue_json = serialize_queue(&filtered.queue)?;
        let current_track_id = filtered
            .queue
            .get(filtered.current_index as usize)
            .map(|t| t.0);
        let track_count = filtered.queue.len() as i64;
        let index = filtered.current_index as i64;
        let pos = filtered.position_ms.min(i64::MAX as u64) as i64;
        let shuffle = shuffle_str(input.shuffle);
        let repeat = repeat_str(input.repeat);
        let now = input.now_ms;

        self.write(move |c| {
            let changed = c
                .execute(
                    "UPDATE queue_stash
                     SET queue_json = ?2, queue_index = ?3, position_ms = ?4,
                         shuffle = ?5, repeat_mode = ?6, current_track_id = ?7,
                         track_count = ?8, updated_at = ?9
                     WHERE id = ?1",
                    params![
                        id,
                        queue_json,
                        index,
                        pos,
                        shuffle,
                        repeat,
                        current_track_id,
                        track_count,
                        now
                    ],
                )
                .db()?;
            Ok(changed > 0)
        })
        .await
    }

    /// 更新指定暂存的最近使用时间戳（用于切换后上浮至列表首位）。
    pub async fn touch_queue_stash(&self, id: i64, updated_at: i64) -> Result<bool> {
        self.write(move |c| {
            let changed = c
                .execute(
                    "UPDATE queue_stash SET updated_at = ?2 WHERE id = ?1",
                    params![id, updated_at],
                )
                .db()?;
            Ok(changed > 0)
        })
        .await
    }

    /// 重命名一条队列暂存。
    pub async fn rename_queue_stash(
        &self,
        id: i64,
        name: String,
        updated_at: i64,
    ) -> Result<QueueStashSummary> {
        let name = normalize_stash_name(&name)?;
        self.write(move |c| {
            let changed = c
                .execute(
                    "UPDATE queue_stash SET name = ?2, updated_at = ?3 WHERE id = ?1",
                    params![id, name, updated_at],
                )
                .db()?;
            if changed == 0 {
                return Err(LekisError::not_found(format!("queue stash {id} not found")));
            }
            let raw = load_raw_stash(c, id)?
                .ok_or_else(|| LekisError::not_found(format!("queue stash {id} not found")))?;
            build_summary_row(c, raw)
        })
        .await
    }

    /// 删除一条队列暂存；若 `playback_state.active_stash_id` 指向该行则同步解除绑定。
    pub async fn delete_queue_stash(&self, id: i64) -> Result<()> {
        self.write(move |c| {
            let tx = c.transaction().db()?;
            tx.execute(
                "UPDATE playback_state SET active_stash_id = NULL
                 WHERE id = 1 AND active_stash_id = ?1",
                params![id],
            )
            .db()?;
            let changed = tx
                .execute("DELETE FROM queue_stash WHERE id = ?1", params![id])
                .db()?;
            tx.commit().db()?;
            if changed == 0 {
                return Err(LekisError::not_found(format!("queue stash {id} not found")));
            }
            Ok(())
        })
        .await
    }

    /// 在单次 SQLite 写事务中保存当前 `playback_state`，并在绑定了 `active_stash_id` 时
    /// 原子同步该暂存行的书签进度与队列内容。
    pub async fn save_playback_state_and_sync_stash(&self, state: PlaybackStateRow) -> Result<()> {
        self.write(move |c| {
            let tx = c.transaction().db()?;
            save_playback_state_row(&tx, &state)?;
            if let Some(stash_id) = state.active_stash_id {
                if let Some(filtered) =
                    filter_persistable_queue(&state.queue, state.current_index, state.position_ms)
                {
                    let queue_json = serialize_queue(&filtered.queue)?;
                    let current_track_id = filtered
                        .queue
                        .get(filtered.current_index as usize)
                        .map(|t| t.0);
                    let track_count = filtered.queue.len() as i64;
                    let index = filtered.current_index as i64;
                    let pos = filtered.position_ms.min(i64::MAX as u64) as i64;
                    tx.execute(
                        "UPDATE queue_stash
                         SET queue_json = ?2, queue_index = ?3, position_ms = ?4,
                             shuffle = ?5, repeat_mode = ?6, current_track_id = ?7,
                             track_count = ?8, updated_at = ?9
                         WHERE id = ?1",
                        params![
                            stash_id,
                            queue_json,
                            index,
                            pos,
                            shuffle_str(state.shuffle),
                            repeat_str(state.repeat),
                            current_track_id,
                            track_count,
                            state.updated_at
                        ],
                    )
                    .db()?;
                }
            }
            tx.commit().db()?;
            Ok(())
        })
        .await
    }
}

fn normalize_stash_name(raw: &str) -> Result<String> {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return Err(LekisError::invalid("队列暂存名称不能为空"));
    }
    if trimmed.chars().count() > MAX_QUEUE_STASH_NAME_CHARS {
        return Err(LekisError::invalid(format!(
            "队列暂存名称不能超过 {MAX_QUEUE_STASH_NAME_CHARS} 个字符"
        )));
    }
    Ok(trimmed.to_string())
}

fn prepare_persistable_input(input: &QueueStashWriteInput) -> Result<FilteredQueue> {
    if input.queue.is_empty() {
        return Err(LekisError::invalid("当前播放队列为空，无法暂存"));
    }
    filter_persistable_queue(&input.queue, input.current_index, input.position_ms)
        .ok_or_else(|| LekisError::unsupported("临时播放条目不支持暂存为队列会话"))
}

fn serialize_queue(queue: &[TrackId]) -> Result<String> {
    let ids: Vec<i64> = queue.iter().map(|id| id.0).collect();
    serde_json::to_string(&ids)
        .map_err(|e| LekisError::internal(format!("serialize queue stash: {e}")))
}

fn parse_queue_json(queue_json: &str) -> Result<Vec<i64>> {
    serde_json::from_str(queue_json).map_err(|e| {
        LekisError::new(
            ErrorCode::Database,
            format!("queue_stash.queue_json is not a JSON array: {e}"),
        )
    })
}

fn map_raw_stash_row(r: &rusqlite::Row<'_>) -> rusqlite::Result<RawStashRow> {
    Ok(RawStashRow {
        id: r.get(0)?,
        name: r.get(1)?,
        queue_json: r.get(2)?,
        queue_index: r.get(3)?,
        position_ms: r.get(4)?,
        shuffle: r.get(5)?,
        repeat_mode: r.get(6)?,
        current_track_id: r.get(7)?,
        track_count: r.get(8)?,
        created_at: r.get(9)?,
        updated_at: r.get(10)?,
    })
}

fn load_raw_stash(c: &Connection, id: i64) -> Result<Option<RawStashRow>> {
    c.query_row(
        "SELECT id, name, queue_json, queue_index, position_ms, shuffle, repeat_mode,
                current_track_id, track_count, created_at, updated_at
         FROM queue_stash
         WHERE id = ?1",
        params![id],
        map_raw_stash_row,
    )
    .optional()
    .db()
}

fn resolve_playable_preview(c: &Connection, id: TrackId) -> Result<Option<PlayablePreview>> {
    match id.classify() {
        PlayableId::LibraryTrack(lib_id) => {
            let sql = format!(
                "SELECT {TRACK_ROW_COLUMNS}
                 FROM track t
                 LEFT JOIN album a ON a.id = t.album_id
                 LEFT JOIN user_state u ON u.track_uid = t.uid
                 WHERE t.id = ?1"
            );
            let row = c
                .prepare_cached(&sql)
                .db()?
                .query_row(params![lib_id.0], map_track_row)
                .optional()
                .db()?;
            Ok(row.map(|r| PlayablePreview {
                title: r.title,
                artist: r.artist_line,
                duration_ms: r.duration_ms,
                artwork_id: r.artwork_id,
                is_local: r.is_local,
            }))
        }
        PlayableId::RadioStation(station_id) => {
            let row: Option<(String, Option<String>, Option<String>)> = c
                .prepare_cached("SELECT name, country, language FROM radio_station WHERE id = ?1")
                .db()?
                .query_row(params![station_id.0], |r| {
                    Ok((r.get(0)?, r.get(1)?, r.get(2)?))
                })
                .optional()
                .db()?;
            Ok(row.map(|(name, country, language)| {
                let artist = [country, language]
                    .into_iter()
                    .flatten()
                    .map(|s| s.trim().to_string())
                    .filter(|s| !s.is_empty())
                    .collect::<Vec<_>>()
                    .join(" · ");
                PlayablePreview {
                    title: name,
                    artist,
                    duration_ms: 0,
                    artwork_id: None,
                    is_local: false,
                }
            }))
        }
        PlayableId::PodcastEpisode(ep_id) => {
            let row: Option<(String, String, i64)> = c
                .prepare_cached(
                    "SELECT e.title, p.title, e.duration_ms
                     FROM podcast_episode e
                     JOIN podcast p ON p.id = e.podcast_id
                     WHERE e.id = ?1",
                )
                .db()?
                .query_row(params![ep_id.0], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)))
                .optional()
                .db()?;
            Ok(
                row.map(|(title, podcast_title, duration_ms)| PlayablePreview {
                    title,
                    artist: podcast_title,
                    duration_ms: duration_ms.max(0) as u64,
                    artwork_id: None,
                    is_local: false,
                }),
            )
        }
        PlayableId::ConnectMedia(_) | PlayableId::Invalid(_) => Ok(None),
    }
}

fn build_summary_row(c: &Connection, raw: RawStashRow) -> Result<QueueStashSummary> {
    let shuffle = parse_shuffle(&raw.shuffle);
    let repeat = parse_repeat(&raw.repeat_mode);
    // O(1) 快路径：优先直接按缓存的 `current_track_id` 查元数据，避免每次渲染首页反序列化大队列。
    if let Some(cur_raw) = raw.current_track_id {
        let tid = TrackId(cur_raw);
        if let Some(preview) = resolve_playable_preview(c, tid)? {
            return Ok(QueueStashSummary {
                id: raw.id,
                name: raw.name,
                track_count: raw.track_count.max(0) as u32,
                current_index: raw.queue_index.max(0) as u32,
                position_ms: raw.position_ms.max(0) as u64,
                shuffle,
                repeat,
                current_track_id: Some(tid),
                current_track_title: Some(preview.title),
                current_track_artist: (!preview.artist.is_empty()).then_some(preview.artist),
                current_track_duration_ms: preview.duration_ms,
                current_artwork_id: preview.artwork_id,
                current_track_is_local: preview.is_local,
                created_at: raw.created_at,
                updated_at: raw.updated_at,
            });
        }
    }

    // 兜底路径：缓存的当前曲目已被删除，按完整队列过滤得出下一首存活曲目。
    let ids = parse_queue_json(&raw.queue_json)?;
    if let Some(filtered) = filter_valid_queue(c, ids, raw.queue_index, raw.position_ms)? {
        let tid = filtered.queue[filtered.current_index as usize];
        let preview = resolve_playable_preview(c, tid)?;
        return Ok(QueueStashSummary {
            id: raw.id,
            name: raw.name,
            track_count: filtered.queue.len() as u32,
            current_index: filtered.current_index,
            position_ms: filtered.position_ms,
            shuffle,
            repeat,
            current_track_id: Some(tid),
            current_track_title: preview.as_ref().map(|p| p.title.clone()),
            current_track_artist: preview
                .as_ref()
                .filter(|p| !p.artist.is_empty())
                .map(|p| p.artist.clone()),
            current_track_duration_ms: preview.as_ref().map_or(0, |p| p.duration_ms),
            current_artwork_id: preview.as_ref().and_then(|p| p.artwork_id),
            current_track_is_local: preview.as_ref().is_some_and(|p| p.is_local),
            created_at: raw.created_at,
            updated_at: raw.updated_at,
        });
    }

    Ok(QueueStashSummary {
        id: raw.id,
        name: raw.name,
        track_count: 0,
        current_index: 0,
        position_ms: 0,
        shuffle,
        repeat,
        current_track_id: None,
        current_track_title: None,
        current_track_artist: None,
        current_track_duration_ms: 0,
        current_artwork_id: None,
        current_track_is_local: false,
        created_at: raw.created_at,
        updated_at: raw.updated_at,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::db::test_util::temp_library;
    use lekis_types::{ConnectMediaId, PodcastEpisodeId, RadioStationId};

    async fn seed_tracks(lib: &Library, ids: &[i64]) -> Result<()> {
        let ids = ids.to_vec();
        lib.write(move |c| {
            for id in ids {
                c.execute(
                    "INSERT INTO track (id, uid, title, artist_line, duration_ms, created_at, updated_at)
                     VALUES (?1, ?2, ?3, ?4, 180000, 0, 0)",
                    params![
                        id,
                        format!("test:stash:{id}"),
                        format!("Symphony {id}"),
                        format!("Orchestra {id}")
                    ],
                )
                .db()?;
            }
            Ok(())
        })
        .await
    }

    fn write_input(
        queue: &[TrackId],
        current_index: u32,
        position_ms: u64,
        now_ms: i64,
    ) -> QueueStashWriteInput {
        QueueStashWriteInput {
            queue: queue.to_vec(),
            current_index,
            position_ms,
            shuffle: ShuffleMode::Random,
            repeat: RepeatMode::All,
            now_ms,
        }
    }

    #[tokio::test]
    async fn crud_ordering_and_active_stash_delete_cleanup() -> Result<()> {
        let lib = temp_library("queue-stash-crud")?;
        seed_tracks(&lib, &[1, 2, 3]).await?;

        let first = lib
            .create_queue_stash(
                "  Mahler  ".into(),
                write_input(&[TrackId(1), TrackId(2)], 1, 45_000, 1_000),
            )
            .await?;
        assert_eq!(first.name, "Mahler");
        assert_eq!(first.track_count, 2);
        assert_eq!(first.current_index, 1);
        assert_eq!(first.position_ms, 45_000);
        assert_eq!(first.current_track_id, Some(TrackId(2)));
        assert_eq!(first.current_track_title.as_deref(), Some("Symphony 2"));
        assert_eq!(first.current_track_artist.as_deref(), Some("Orchestra 2"));
        assert_eq!(first.current_track_duration_ms, 180_000);

        let second = lib
            .create_queue_stash("Jazz".into(), write_input(&[TrackId(3)], 0, 12_000, 2_000))
            .await?;
        let listed = lib.list_queue_stashes().await?;
        assert_eq!(listed.len(), 2);
        assert_eq!(listed[0].id, second.id);
        assert_eq!(listed[1].id, first.id);

        // 重命名并自动上浮。
        let renamed = lib
            .rename_queue_stash(first.id, "Mahler No. 5".into(), 3_000)
            .await?;
        assert_eq!(renamed.name, "Mahler No. 5");
        let listed = lib.list_queue_stashes().await?;
        assert_eq!(listed[0].id, first.id);

        // 绑定到 playback_state 后原子同步书签。
        lib.save_playback_state_and_sync_stash(PlaybackStateRow {
            queue: vec![TrackId(1), TrackId(2), TrackId(3)],
            current_index: 2,
            position_ms: 99_000,
            shuffle: ShuffleMode::Smart,
            repeat: RepeatMode::One,
            volume: 0.7,
            updated_at: 4_000,
            active_stash_id: Some(first.id),
        })
        .await?;
        let loaded_state = lib.load_playback_state().await?.expect("state");
        assert_eq!(loaded_state.active_stash_id, Some(first.id));
        let loaded_stash = lib.get_queue_stash(first.id).await?.expect("stash");
        assert_eq!(loaded_stash.queue, vec![TrackId(1), TrackId(2), TrackId(3)]);
        assert_eq!(loaded_stash.current_index, 2);
        assert_eq!(loaded_stash.position_ms, 99_000);
        assert_eq!(loaded_stash.shuffle, ShuffleMode::Smart);
        assert_eq!(loaded_stash.repeat, RepeatMode::One);

        // 删除已绑定的暂存会同步清空 playback_state.active_stash_id。
        lib.delete_queue_stash(first.id).await?;
        let state_after = lib
            .load_playback_state()
            .await?
            .expect("state still present");
        assert_eq!(state_after.active_stash_id, None);
        assert_eq!(lib.get_queue_stash(first.id).await?, None);
        Ok(())
    }

    #[tokio::test]
    async fn ephemeral_and_deleted_tracks_are_handled_safely() -> Result<()> {
        let lib = temp_library("queue-stash-playable-filter")?;
        seed_tracks(&lib, &[10, 20]).await?;
        lib.write(|c| {
            c.execute(
                "INSERT INTO radio_station (id, name, url, country, created_at, updated_at)
                 VALUES (7, 'Classic FM', 'https://example.test/radio', 'UK', 0, 0)",
                [],
            )
            .db()?;
            c.execute(
                "INSERT INTO podcast (id, feed_url, title, created_at, updated_at)
                 VALUES (3, 'https://example.test/feed.xml', 'Tech Show', 0, 0)",
                [],
            )
            .db()?;
            c.execute(
                "INSERT INTO podcast_episode (id, podcast_id, guid, title, audio_url, duration_ms, created_at, updated_at)
                 VALUES (11, 3, 'ep-11', 'Episode 11', 'https://example.test/ep11.mp3', 600000, 0, 0)",
                [],
            )
            .db()?;
            Ok(())
        })
        .await?;

        // 纯临时媒体队列被拒绝并返回 Unsupported。
        let ephemeral = ConnectMediaId(1).track_id();
        let err = lib
            .create_queue_stash(
                "Dropped".into(),
                write_input(&[ephemeral, TrackId(0)], 0, 5_000, 100),
            )
            .await
            .unwrap_err();
        assert_eq!(err.code, ErrorCode::Unsupported);

        // 混合队列自动剥离临时项，保留曲库、电台、播客并修正游标。
        let radio = RadioStationId(7).track_id();
        let episode = PodcastEpisodeId(11).track_id();
        let mixed = lib
            .create_queue_stash(
                "Mixed".into(),
                write_input(&[ephemeral, TrackId(10), radio, episode], 3, 25_000, 200),
            )
            .await?;
        assert_eq!(mixed.track_count, 3);
        assert_eq!(mixed.current_index, 2);
        assert_eq!(mixed.position_ms, 25_000);
        assert_eq!(mixed.current_track_id, Some(episode));
        assert_eq!(mixed.current_track_title.as_deref(), Some("Episode 11"));
        assert_eq!(mixed.current_track_artist.as_deref(), Some("Tech Show"));

        // 删除当前曲目后，列表摘要与读取均回退到存活曲目且进度归零。
        let deleted_case = lib
            .create_queue_stash(
                "ToDelete".into(),
                write_input(&[TrackId(10), TrackId(20)], 0, 33_000, 300),
            )
            .await?;
        lib.write(|c| {
            c.execute("DELETE FROM track WHERE id = 10", []).db()?;
            Ok(())
        })
        .await?;
        let summary = lib
            .get_queue_stash_summary(deleted_case.id)
            .await?
            .expect("summary");
        assert_eq!(summary.track_count, 1);
        assert_eq!(summary.current_index, 0);
        assert_eq!(summary.position_ms, 0);
        assert_eq!(summary.current_track_id, Some(TrackId(20)));
        assert_eq!(summary.current_track_title.as_deref(), Some("Symphony 20"));

        let data = lib.get_queue_stash(deleted_case.id).await?.expect("data");
        assert_eq!(data.queue, vec![TrackId(20)]);
        assert_eq!(data.dropped_missing_tracks, 1);
        assert_eq!(data.position_ms, 0);

        // 全部删除后返回空队列而非报错，便于服务层给出清晰提示且不破坏当前队列。
        lib.write(|c| {
            c.execute("DELETE FROM track WHERE id = 20", []).db()?;
            Ok(())
        })
        .await?;
        let empty_data = lib.get_queue_stash(deleted_case.id).await?.expect("data");
        assert!(empty_data.queue.is_empty());
        assert_eq!(empty_data.dropped_missing_tracks, 2);
        Ok(())
    }
}
