//! 统一资料库（SRC-13）：查看一首歌的全部来源、手动合并重复曲目、手动拆出误合并的来源。
//!
//! 多源同名/同 MBID 曲目在扫描入库时会自动归并到同一条 `track` 下（各自保留一行
//! `track_file`）；当标签略有差异没能自动合并，或者误合到一起时，由本模块提供原子
//! 级的合并与拆分操作，且全程不删除任何磁盘文件。

mod auto_merge;
mod local_copy;

#[cfg(test)]
mod tests;

use crate::db::DbResultExt;
use crate::Library;
use lekis_types::{
    now_ms, AudioProps, LekisError, Result, SourceId, SourceKind, TrackId, TrackUid,
};
use rusqlite::{params, Connection, OptionalExtension, Transaction};
use std::collections::HashSet;

/// 统一资料库自动合并结果统计（SRC-13）。
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct UnifiedAutoMergeStats {
    /// 合并的曲目组数。
    pub groups: u64,
    /// 被归并吸收掉的冗余曲目条数。
    pub merged_tracks: u64,
}

/// 待计算音频指纹的文件条目。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct FingerprintCandidate {
    /// `file.id`。
    pub file_id: i64,
    /// 关联曲目 ID。
    pub track_id: TrackId,
    /// 音源 ID。
    pub source_id: SourceId,
    /// 音源类型。
    pub source_kind: SourceKind,
    /// 相对路径。
    pub path: String,
    /// 曲目时长（毫秒）。
    pub duration_ms: u64,
    /// CUE 分轨起始毫秒。
    pub start_ms: u64,
    /// CUE 分轨结束毫秒。
    pub end_ms: Option<u64>,
}

/// 曲目优先级最高的本地文件副本详情（供「在文件管理器中显示」与「从磁盘安全删除」检查使用）。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct LocalTrackFileCopy {
    /// 所属本地音源 ID。
    pub source_id: SourceId,
    /// 音源配置的根目录路径。
    pub root_path: String,
    /// 可移动卷唯一标识（来自 `source.options_json.volume_id`，供 `LocalVfs::open_or_relink` 定位）。
    pub volume_id: Option<String>,
    /// 上次记录的卷挂载点（来自 `source.options_json.volume_mount_point`）。
    pub volume_mount_point: Option<String>,
    /// 源内规范化相对路径（`file.path`）。
    pub relative_path: String,
    /// 文件大小（字节）。
    pub size_bytes: u64,
    /// 音质徽章（如 `FLAC 24/96`）。
    pub format: Option<String>,
    /// 共享同一底层 `file.id` 的曲目总数（`> 1` 时拒绝单曲删除）。
    pub shared_track_count: u32,
    /// 是否属于 CUE 整轨分轨文件。
    pub is_cue: bool,
    /// 该曲目除当前本地副本之外的其他音源副本数（`> 0` 时删除本地副本不会移除曲目）。
    pub other_source_count: u32,
    /// 是否允许安全删除该本地文件副本。
    pub can_delete_file: bool,
    /// 若禁止删除，给出拦截原因。
    pub delete_blocked_reason: Option<String>,
}

/// 一首歌下面的一个可播放来源（本地文件 / NAS 文件 / 媒体服务器曲目）。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct TrackSourceEntry {
    /// 所属音源 ID。
    pub source_id: SourceId,
    /// 音源显示名称。
    pub source_name: String,
    /// 音源类型。
    pub source_kind: SourceKind,
    /// 文件系统类音源对应的 `file.id`；服务器源为 `None`。
    pub file_id: Option<i64>,
    /// 源内相对路径（服务器源为空串）。
    pub path: String,
    /// 服务器源的曲目 ID（文件系统源为 `None`）。
    pub external_id: Option<String>,
    /// 文件大小（字节；服务器源或未知为 0）。
    pub size_bytes: u64,
    /// 音质徽章（如 `FLAC 24/96`、`MP3 320`）。
    pub format: Option<String>,
    /// 选源打分用的音质分（越大越好）。
    pub quality_score: i64,
}

impl Library {
    /// 列出 `track_id` 关联的全部音源文件，按音质分降序排列。
    pub async fn track_source_entries(&self, track_id: TrackId) -> Result<Vec<TrackSourceEntry>> {
        self.read(move |conn| {
            let mut stmt = conn
                .prepare_cached(
                    "SELECT tf.source_id, s.name, s.kind, tf.file_id,
                            COALESCE(f.path, ''), tf.external_id,
                            COALESCE(f.size, 0), f.audio_json, tf.quality_score
                       FROM track_file tf
                       JOIN source s ON s.id = tf.source_id
                  LEFT JOIN file f ON f.id = tf.file_id
                      WHERE tf.track_id = ?1
                   ORDER BY tf.quality_score DESC, tf.source_id ASC",
                )
                .db()?;
            let rows = stmt
                .query_map(params![track_id.0], |r| {
                    let kind_raw: String = r.get(2)?;
                    let kind = serde_json::from_value(serde_json::Value::String(kind_raw))
                        .unwrap_or(SourceKind::Local);
                    let ext_raw: Option<String> = r.get(5)?;
                    let external_id = ext_raw.filter(|s| !s.is_empty());
                    let audio_json: Option<String> = r.get(7)?;
                    let format = audio_json
                        .as_deref()
                        .and_then(|j| serde_json::from_str::<AudioProps>(j).ok())
                        .map(|a| a.quality_badge());
                    Ok(TrackSourceEntry {
                        source_id: SourceId(r.get(0)?),
                        source_name: r.get(1)?,
                        source_kind: kind,
                        file_id: r.get(3)?,
                        path: r.get(4)?,
                        external_id,
                        size_bytes: r.get::<_, i64>(6)?.max(0) as u64,
                        format,
                        quality_score: r.get(8)?,
                    })
                })
                .db()?;
            rows.collect::<rusqlite::Result<Vec<_>>>().db()
        })
        .await
    }

    /// 把 `absorb_ids` 中的曲目合并到 `keep_id` 下（SRC-13 手动合并）。
    ///
    /// 所有 `track_file` 挪到 `keep_id`，用户数据（喜欢、评分、播放次数、歌单、封面、歌词、
    /// 离线下载）按新曲目优先规则合并，随后清理变空的旧曲目并刷新 `quality_badge`。
    /// 返回实际被合并掉的曲目数量。
    pub async fn merge_tracks(&self, keep_id: TrackId, absorb_ids: Vec<TrackId>) -> Result<u64> {
        self.write(move |conn| {
            let tx = conn.transaction().db()?;
            let exists: bool = tx
                .query_row(
                    "SELECT EXISTS (SELECT 1 FROM track WHERE id = ?1)",
                    params![keep_id.0],
                    |r| r.get(0),
                )
                .db()?;
            if !exists {
                return Err(LekisError::not_found(format!("track {keep_id}")));
            }

            let mut merged = 0u64;
            for old_id in absorb_ids {
                if old_id == keep_id {
                    continue;
                }
                let old_exists: bool = tx
                    .query_row(
                        "SELECT EXISTS (SELECT 1 FROM track WHERE id = ?1)",
                        params![old_id.0],
                        |r| r.get(0),
                    )
                    .db()?;
                if !old_exists {
                    continue;
                }

                // 挪移 track_file：保留 CUE 分轨边界（start_ms / end_ms / cue_path），
                // 遇到完全相同 (source, file, external) 时跳过避免主键冲突。
                tx.execute(
                    "INSERT OR IGNORE INTO track_file
                       (track_id, file_id, source_id, external_id, quality_score,
                        start_ms, end_ms, cue_path)
                     SELECT ?1, file_id, source_id, external_id, quality_score,
                            start_ms, end_ms, cue_path
                       FROM track_file WHERE track_id = ?2",
                    params![keep_id.0, old_id.0],
                )
                .db()?;
                tx.execute(
                    "DELETE FROM track_file WHERE track_id = ?1",
                    params![old_id.0],
                )
                .db()?;

                tx.execute(
                    "UPDATE track
                        SET mbid_recording = COALESCE(
                                NULLIF(TRIM(mbid_recording), ''),
                                (SELECT NULLIF(TRIM(mbid_recording), '') FROM track WHERE id = ?2)
                            )
                      WHERE id = ?1",
                    params![keep_id.0, old_id.0],
                )
                .db()?;

                crate::scanned::carry_over_user_data(&tx, old_id.0, keep_id.0)?;
                merged += 1;
            }

            if merged > 0 {
                refresh_best_quality_badge(&tx, keep_id.0)?;
                crate::scanned::sweep_orphans(&tx)?;
                crate::browse::refresh_track_index(&tx, keep_id.0)?;
            }
            tx.commit().db()?;
            Ok(merged)
        })
        .await
    }

    /// 把挂在 `track_id` 下的某一个来源拆成一条独立曲目（SRC-13 手动拆分）。
    ///
    /// 只有当该曲目关联至少 2 个来源时才允许拆分；返回新拆出来的 `TrackId`。
    pub async fn split_track_source(
        &self,
        track_id: TrackId,
        source_id: SourceId,
        file_id: Option<i64>,
        external_id: Option<String>,
    ) -> Result<TrackId> {
        self.write(move |conn| {
            let tx = conn.transaction().db()?;
            let count: i64 = tx
                .query_row(
                    "SELECT COUNT(*) FROM track_file WHERE track_id = ?1",
                    params![track_id.0],
                    |r| r.get(0),
                )
                .db()?;
            if count == 0 {
                return Err(LekisError::not_found(format!("track {track_id}")));
            }
            if count < 2 {
                return Err(LekisError::invalid(
                    "cannot split a track that only has one source",
                ));
            }

            let ext_key = external_id.clone().unwrap_or_default();
            let entry_meta: Option<(i64, i64, Option<i64>, Option<String>)> =
                if let Some(fid) = file_id {
                    tx.query_row(
                        "SELECT quality_score, start_ms, end_ms, cue_path FROM track_file
                          WHERE track_id = ?1 AND source_id = ?2 AND file_id = ?3",
                        params![track_id.0, source_id.0, fid],
                        |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?)),
                    )
                    .optional()
                    .db()?
                } else {
                    tx.query_row(
                        "SELECT quality_score, start_ms, end_ms, cue_path FROM track_file
                          WHERE track_id = ?1 AND source_id = ?2 AND file_id IS NULL
                            AND COALESCE(external_id, '') = ?3",
                        params![track_id.0, source_id.0, ext_key],
                        |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?)),
                    )
                    .optional()
                    .db()?
                };
            let Some((quality_score, start_ms, end_ms, cue_path)) = entry_meta else {
                return Err(LekisError::not_found("track source entry not found"));
            };

            let now = now_ms();
            // 生成稳定且不冲突的新 UID，避免撞上原曲目的 UNIQUE(uid)。
            let salt = format!(
                "split:{}:{}:{}:{}:{}",
                track_id.0,
                source_id.0,
                file_id.unwrap_or(0),
                ext_key,
                now
            );
            let new_uid = TrackUid::from_metadata(&salt, "split", "", now.max(0) as u64);

            let new_id: i64 = tx
                .query_row(
                    "INSERT INTO track
                       (uid, title, sort_title, title_sort_key, artist_line, album_id,
                        track_no, disc_no, year, duration_ms, mbid_recording,
                        replaygain_json, quality_badge, artwork_id,
                        composer, work, movement, created_at, updated_at)
                     SELECT ?1, title, sort_title, title_sort_key, artist_line, album_id,
                            track_no, disc_no, year, duration_ms, NULL,
                            replaygain_json, quality_badge, artwork_id,
                            composer, work, movement, ?2, ?2
                       FROM track WHERE id = ?3
                     RETURNING id",
                    params![new_uid.0, now, track_id.0],
                    |r| r.get(0),
                )
                .db()?;

            tx.execute(
                "INSERT OR IGNORE INTO track_artist (track_id, artist_id, role, position)
                 SELECT ?1, artist_id, role, position FROM track_artist WHERE track_id = ?2",
                params![new_id, track_id.0],
            )
            .db()?;
            tx.execute(
                "INSERT OR IGNORE INTO track_genre (track_id, genre_id)
                 SELECT ?1, genre_id FROM track_genre WHERE track_id = ?2",
                params![new_id, track_id.0],
            )
            .db()?;

            // 把目标 track_file 移到新曲目，完整保留 CUE 分轨字段（start_ms / end_ms / cue_path）。
            if let Some(fid) = file_id {
                tx.execute(
                    "DELETE FROM track_file
                      WHERE track_id = ?1 AND source_id = ?2 AND file_id = ?3",
                    params![track_id.0, source_id.0, fid],
                )
                .db()?;
                tx.execute(
                    "INSERT INTO track_file
                       (track_id, file_id, source_id, external_id, quality_score,
                        start_ms, end_ms, cue_path)
                     VALUES (?1, ?2, ?3, '', ?4, ?5, ?6, ?7)",
                    params![
                        new_id,
                        fid,
                        source_id.0,
                        quality_score,
                        start_ms,
                        end_ms,
                        cue_path
                    ],
                )
                .db()?;
            } else {
                tx.execute(
                    "DELETE FROM track_file
                      WHERE track_id = ?1 AND source_id = ?2 AND file_id IS NULL
                        AND COALESCE(external_id, '') = ?3",
                    params![track_id.0, source_id.0, ext_key],
                )
                .db()?;
                tx.execute(
                    "INSERT INTO track_file
                       (track_id, file_id, source_id, external_id, quality_score,
                        start_ms, end_ms, cue_path)
                     VALUES (?1, NULL, ?2, ?3, ?4, ?5, ?6, ?7)",
                    params![
                        new_id,
                        source_id.0,
                        ext_key,
                        quality_score,
                        start_ms,
                        end_ms,
                        cue_path
                    ],
                )
                .db()?;
            }

            refresh_best_quality_badge(&tx, track_id.0)?;
            refresh_best_quality_badge(&tx, new_id)?;
            crate::browse::refresh_track_index(&tx, new_id)?;
            // 记录手动拆分对，防止自动合并再次把用户拆开的两首歌合回去。
            let old_uid: String = tx
                .query_row(
                    "SELECT uid FROM track WHERE id = ?1",
                    params![track_id.0],
                    |r| r.get(0),
                )
                .db()?;
            let (ua, ub) = ordered_uid_pair(&old_uid, &new_uid.0);
            tx.execute(
                "INSERT OR IGNORE INTO unified_split_pair (uid_a, uid_b, created_at)
                 VALUES (?1, ?2, ?3)",
                params![ua, ub, now],
            )
            .db()?;
            tx.commit().db()?;
            Ok(TrackId(new_id))
        })
        .await
    }

    /// 删除重复副本前的安全检查：确认该文件未被多首曲目共享且不属于 CUE 分轨整轨文件。
    ///
    /// - 返回 `Ok(true)`：文件存在于资料库中，且仅绑定单一非 CUE 曲目，可安全执行单曲清理；
    /// - 返回 `Ok(false)`：资料库中不存在该 `(source_id, path)` 文件记录；
    /// - 返回 `Err(Unsupported)`：该文件关联了多首曲目或包含 CUE 分轨信息，拒绝单曲删除。
    pub async fn ensure_file_copy_deletable(
        &self,
        source_id: SourceId,
        path: String,
    ) -> Result<bool> {
        self.read(move |conn| {
            check_file_copy_deletable(conn, source_id, &path).map(|id| id.is_some())
        })
        .await
    }

    /// 从资料库移除某一个来源文件副本（`file` + `track_file`），
    /// 若该副本对应的曲目还有其他更高音质来源则只更新音质徽标，否则连带清理孤儿曲目/专辑/艺人。
    ///
    /// 若该文件被多首曲目共享或属于 CUE 分轨整轨文件，拒绝移除并返回错误以保护同文件其他曲目。
    pub async fn remove_file_copy(&self, source_id: SourceId, path: String) -> Result<bool> {
        self.write(move |conn| {
            let tx = conn.transaction().db()?;
            let Some(file_id) = check_file_copy_deletable(&tx, source_id, &path)? else {
                return Ok(false);
            };

            let affected_tracks: Vec<i64> = {
                let mut stmt = tx
                    .prepare("SELECT DISTINCT track_id FROM track_file WHERE file_id = ?1")
                    .db()?;
                let rows = stmt
                    .query_map(params![file_id], |r| r.get::<_, i64>(0))
                    .db()?;
                rows.collect::<rusqlite::Result<Vec<_>>>().db()?
            };

            tx.execute(
                "DELETE FROM track_file WHERE file_id = ?1",
                params![file_id],
            )
            .db()?;
            tx.execute("DELETE FROM file WHERE id = ?1", params![file_id])
                .db()?;

            crate::scanned::sweep_orphans(&tx)?;
            for tid in affected_tracks {
                let still_exists: bool = tx
                    .query_row(
                        "SELECT EXISTS (SELECT 1 FROM track WHERE id = ?1)",
                        params![tid],
                        |r| r.get(0),
                    )
                    .db()?;
                if still_exists {
                    refresh_best_quality_badge(&tx, tid)?;
                    crate::browse::refresh_track_index(&tx, tid)?;
                }
            }
            tx.commit().db()?;
            Ok(true)
        })
        .await
    }
}

pub(super) fn check_file_copy_deletable(
    conn: &Connection,
    source_id: SourceId,
    path: &str,
) -> Result<Option<i64>> {
    let file_id: Option<i64> = conn
        .query_row(
            "SELECT id FROM file WHERE source_id = ?1 AND path = ?2",
            params![source_id.0, path],
            |r| r.get(0),
        )
        .optional()
        .db()?;
    let Some(file_id) = file_id else {
        return Ok(None);
    };

    let (track_count, has_cue): (i64, bool) = conn
        .query_row(
            "SELECT COUNT(DISTINCT track_id),
                    COALESCE(MAX(CASE WHEN (cue_path IS NOT NULL AND TRIM(cue_path) <> '')
                                           OR start_ms > 0
                                           OR end_ms IS NOT NULL
                                      THEN 1 ELSE 0 END), 0)
               FROM track_file
              WHERE file_id = ?1",
            params![file_id],
            |r| Ok((r.get::<_, i64>(0)?, r.get::<_, i64>(1)? != 0)),
        )
        .db()?;

    if has_cue {
        return Err(LekisError::unsupported(format!(
            "该文件属于 CUE 整轨分轨文件（关联 {track_count} 首曲目），为保护同整轨的其他曲目，已拒绝单曲删除"
        )));
    }
    if track_count > 1 {
        return Err(LekisError::unsupported(format!(
            "该文件被 {track_count} 首曲目共同引用，为保护其他曲目，已拒绝单曲删除"
        )));
    }
    Ok(Some(file_id))
}

pub(super) fn ordered_uid_pair(a: &str, b: &str) -> (String, String) {
    if a <= b {
        (a.to_string(), b.to_string())
    } else {
        (b.to_string(), a.to_string())
    }
}

pub(super) fn is_split_blocked(a: &str, b: &str, blocked: &HashSet<(String, String)>) -> bool {
    blocked.contains(&ordered_uid_pair(a, b))
}

fn refresh_best_quality_badge(tx: &Transaction<'_>, track_id: i64) -> Result<()> {
    let best_audio: Option<String> = tx
        .query_row(
            "SELECT f.audio_json
               FROM track_file tf
          LEFT JOIN file f ON f.id = tf.file_id
              WHERE tf.track_id = ?1
           ORDER BY tf.quality_score DESC
              LIMIT 1",
            params![track_id],
            |r| r.get(0),
        )
        .optional()
        .db()?
        .flatten();
    let badge = best_audio
        .as_deref()
        .and_then(|j| serde_json::from_str::<AudioProps>(j).ok())
        .map(|a| a.quality_badge());
    tx.execute(
        "UPDATE track SET quality_badge = ?2 WHERE id = ?1",
        params![track_id, badge],
    )
    .db()?;
    Ok(())
}
