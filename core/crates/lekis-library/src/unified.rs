//! 统一资料库（SRC-13）：查看一首歌的全部来源、手动合并重复曲目、手动拆出误合并的来源。
//!
//! 多源同名/同 MBID 曲目在扫描入库时会自动归并到同一条 `track` 下（各自保留一行
//! `track_file`）；当标签略有差异没能自动合并，或者误合到一起时，由本模块提供原子
//! 级的合并与拆分操作，且全程不删除任何磁盘文件。

use crate::db::DbResultExt;
use crate::normalize::norm_key;
use crate::Library;
use lekis_types::{
    now_ms, AudioProps, LekisError, Result, SourceId, SourceKind, TrackId, TrackUid,
};
use rusqlite::{params, Connection, OptionalExtension, Transaction};
use std::collections::{BTreeMap, HashMap, HashSet};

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
    /// 查询曲目优先级最高的本地文件副本详情（Issue #23 展示路径与删除前安全检查）。
    ///
    /// - 合成曲目 ID（`track_id <= 0`）或无本地文件副本时返回 `Ok(None)`；
    /// - 复用 `check_file_copy_deletable` 判定 CUE 与多曲目共享保护。
    pub async fn local_track_file_copy(
        &self,
        track_id: TrackId,
    ) -> Result<Option<LocalTrackFileCopy>> {
        if track_id.0 <= 0 {
            return Ok(None);
        }
        self.read(move |conn| {
            struct LocalFileRow {
                source_id_raw: i64,
                root_path: String,
                options_json: String,
                file_id: i64,
                relative_path: String,
                size: i64,
                audio_json: Option<String>,
            }
            let row: Option<LocalFileRow> = conn
                .query_row(
                    "SELECT tf.source_id,
                            COALESCE(NULLIF(TRIM(s.root_path), ''), json_extract(s.addresses_json, '$[0]'), ''),
                            s.options_json,
                            f.id, f.path, COALESCE(f.size, 0), f.audio_json
                       FROM track_file tf
                       JOIN source s ON s.id = tf.source_id
                       JOIN file f ON f.id = tf.file_id
                      WHERE tf.track_id = ?1
                        AND s.kind = 'local'
                        AND tf.file_id IS NOT NULL
                   ORDER BY tf.quality_score DESC, f.id ASC
                      LIMIT 1",
                    params![track_id.0],
                    |r| {
                        Ok(LocalFileRow {
                            source_id_raw: r.get(0)?,
                            root_path: r.get(1)?,
                            options_json: r.get(2)?,
                            file_id: r.get(3)?,
                            relative_path: r.get(4)?,
                            size: r.get(5)?,
                            audio_json: r.get(6)?,
                        })
                    },
                )
                .optional()
                .db()?;
            let Some(LocalFileRow {
                source_id_raw,
                root_path,
                options_json,
                file_id,
                relative_path,
                size,
                audio_json,
            }) = row
            else {
                return Ok(None);
            };
            let source_id = SourceId(source_id_raw);
            let options: HashMap<String, String> =
                serde_json::from_str(&options_json).unwrap_or_default();
            let volume_id = options
                .get("volume_id")
                .map(|s| s.trim().to_string())
                .filter(|s| !s.is_empty());
            let volume_mount_point = options
                .get("volume_mount_point")
                .map(|s| s.trim().to_string())
                .filter(|s| !s.is_empty());
            let format = audio_json
                .as_deref()
                .and_then(|j| serde_json::from_str::<AudioProps>(j).ok())
                .map(|a| a.quality_badge());

            let (shared_track_count, is_cue): (i64, bool) = conn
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
            let other_source_count: i64 = conn
                .query_row(
                    "SELECT COUNT(*)
                       FROM track_file
                      WHERE track_id = ?1
                        AND NOT (source_id = ?2 AND file_id IS ?3)",
                    params![track_id.0, source_id.0, file_id],
                    |r| r.get(0),
                )
                .db()?;

            let (can_delete_file, delete_blocked_reason) =
                match check_file_copy_deletable(conn, source_id, &relative_path) {
                    Ok(Some(_)) => (true, None),
                    Ok(None) => (false, Some("资料库中未找到对应的本地文件记录".to_string())),
                    Err(e) => (false, Some(e.message)),
                };

            Ok(Some(LocalTrackFileCopy {
                source_id,
                root_path,
                volume_id,
                volume_mount_point,
                relative_path,
                size_bytes: size.max(0) as u64,
                format,
                shared_track_count: shared_track_count.max(0) as u32,
                is_cue,
                other_source_count: other_source_count.max(0) as u32,
                can_delete_file,
                delete_blocked_reason,
            }))
        })
        .await
    }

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

    /// 保存某个文件的音频指纹（十六进制编码的 Chromaprint u32 序列）。
    ///
    /// CUE 整轨文件与多曲目共享文件禁止写入单文件指纹，防止跨源自动合并把整张专辑塌缩成一首歌。
    pub async fn set_file_fingerprint(&self, file_id: i64, fingerprint: String) -> Result<()> {
        self.write(move |c| {
            c.execute(
                "UPDATE file
                    SET fingerprint = ?2
                  WHERE id = ?1
                    AND NOT EXISTS (
                        SELECT 1 FROM track_file tf
                         WHERE tf.file_id = file.id
                           AND ((tf.cue_path IS NOT NULL AND TRIM(tf.cue_path) <> '')
                                OR tf.start_ms > 0
                                OR tf.end_ms IS NOT NULL)
                    )
                    AND (SELECT COUNT(DISTINCT track_id) FROM track_file WHERE file_id = file.id) <= 1",
                params![file_id, fingerprint],
            )
            .db()?;
            Ok(())
        })
        .await
    }

    /// 列出已保存音频指纹的单曲文件（`(track_id, source_id, quality_score, fingerprint)`），
    /// 自动排除 CUE 整轨与多曲目共享文件。
    pub async fn track_fingerprints(&self) -> Result<Vec<(TrackId, SourceId, i64, String)>> {
        self.read(|c| {
            let mut stmt = c
                .prepare_cached(
                    "SELECT tf.track_id, tf.source_id, tf.quality_score, f.fingerprint
                       FROM track_file tf
                       JOIN file f ON f.id = tf.file_id
                      WHERE f.fingerprint IS NOT NULL AND f.fingerprint <> ''
                        AND (tf.cue_path IS NULL OR TRIM(tf.cue_path) = '')
                        AND tf.start_ms = 0
                        AND tf.end_ms IS NULL
                        AND (SELECT COUNT(DISTINCT tf2.track_id) FROM track_file tf2 WHERE tf2.file_id = f.id) = 1",
                )
                .db()?;
            let rows = stmt
                .query_map([], |r| {
                    Ok((
                        TrackId(r.get(0)?),
                        SourceId(r.get(1)?),
                        r.get::<_, i64>(2)?,
                        r.get::<_, String>(3)?,
                    ))
                })
                .db()?;
            rows.collect::<rusqlite::Result<Vec<_>>>().db()
        })
        .await
    }

    /// 找出跨源但尚未计算音频指纹的本地/文件系统单曲文件（按时长桶分组，仅取有跨源同时长候选的文件），
    /// 自动排除 CUE 整轨与多曲目共享文件。
    pub async fn fingerprint_candidates(&self, limit: u32) -> Result<Vec<FingerprintCandidate>> {
        self.read(move |c| {
            let mut stmt = c
                .prepare_cached(
                    "SELECT f.id, tf.track_id, tf.source_id, s.kind, f.path, t.duration_ms,
                            tf.start_ms, tf.end_ms
                       FROM file f
                       JOIN track_file tf ON tf.file_id = f.id
                       JOIN track t ON t.id = tf.track_id
                       JOIN source s ON s.id = tf.source_id
                      WHERE f.fingerprint IS NULL
                        AND t.duration_ms >= 15000
                        AND (tf.cue_path IS NULL OR TRIM(tf.cue_path) = '')
                        AND tf.start_ms = 0
                        AND tf.end_ms IS NULL
                        AND (SELECT COUNT(DISTINCT tf3.track_id) FROM track_file tf3 WHERE tf3.file_id = f.id) = 1
                        AND EXISTS (
                            SELECT 1
                              FROM track t2
                              JOIN track_file tf2 ON tf2.track_id = t2.id
                             WHERE t2.id <> t.id
                               AND tf2.source_id <> tf.source_id
                               AND ABS(t2.duration_ms - t.duration_ms) <= 3000
                        )
                      LIMIT ?1",
                )
                .db()?;
            let rows = stmt
                .query_map(params![limit], |r| {
                    let kind_raw: String = r.get(3)?;
                    let source_kind = serde_json::from_value(serde_json::Value::String(kind_raw))
                        .unwrap_or(SourceKind::Local);
                    Ok(FingerprintCandidate {
                        file_id: r.get(0)?,
                        track_id: TrackId(r.get(1)?),
                        source_id: SourceId(r.get(2)?),
                        source_kind,
                        path: r.get(4)?,
                        duration_ms: r.get::<_, i64>(5)?.max(0) as u64,
                        start_ms: r.get::<_, i64>(6)?.max(0) as u64,
                        end_ms: r.get::<_, Option<i64>>(7)?.map(|v| v.max(0) as u64),
                    })
                })
                .db()?;
            rows.collect::<rusqlite::Result<Vec<_>>>().db()
        })
        .await
    }

    /// 按已识别的候选匹配边（例如声学指纹命中对）执行安全跨源自动合并。
    ///
    /// 与 [`Self::auto_merge_cross_source_tracks`] 共享同一套整簇冲突校验逻辑：
    /// 校验整个候选集合的 `mbid_recording` 冲突、版本词隔离与用户手动拆分记录
    /// （`unified_split_pair`），无 MBID 曲目不会把多个互斥录音桥接合并成同一首。
    pub async fn auto_merge_matching_track_pairs(
        &self,
        pairs: Vec<(TrackId, TrackId)>,
    ) -> Result<UnifiedAutoMergeStats> {
        if pairs.is_empty() {
            return Ok(UnifiedAutoMergeStats::default());
        }
        let (nodes, split_pairs) = self.load_merge_cluster_nodes(false).await?;
        if nodes.len() < 2 {
            return Ok(UnifiedAutoMergeStats::default());
        }
        let index_by_id: HashMap<TrackId, usize> = nodes
            .iter()
            .enumerate()
            .map(|(idx, n)| (n.id, idx))
            .collect();

        let mut edges: Vec<(usize, usize)> = Vec::new();
        for (a, b) in pairs {
            if a == b {
                continue;
            }
            let (Some(&ia), Some(&ib)) = (index_by_id.get(&a), index_by_id.get(&b)) else {
                continue;
            };
            if has_distinct_sources(&nodes[ia].sources, &nodes[ib].sources) {
                edges.push((ia, ib));
            }
        }
        if edges.is_empty() {
            return Ok(UnifiedAutoMergeStats::default());
        }

        let clusters = resolve_safe_merge_clusters(&nodes, &edges, &split_pairs);
        self.apply_merge_clusters(&nodes, clusters).await
    }

    async fn load_merge_cluster_nodes(
        &self,
        positive_duration_only: bool,
    ) -> Result<(Vec<MergeClusterNode>, HashSet<(String, String)>)> {
        self.read(move |c| {
            let mut pairs = HashSet::new();
            {
                let mut stmt = c
                    .prepare_cached("SELECT uid_a, uid_b FROM unified_split_pair")
                    .db()?;
                let rows = stmt
                    .query_map([], |r| Ok((r.get::<_, String>(0)?, r.get::<_, String>(1)?)))
                    .db()?;
                for row in rows {
                    pairs.insert(row.db()?);
                }
            }

            let mut source_map: HashMap<i64, (HashSet<SourceId>, i64)> = HashMap::new();
            {
                let mut stmt = c
                    .prepare_cached("SELECT track_id, source_id, quality_score FROM track_file")
                    .db()?;
                let rows = stmt
                    .query_map([], |r| {
                        Ok((
                            r.get::<_, i64>(0)?,
                            SourceId(r.get(1)?),
                            r.get::<_, i64>(2)?,
                        ))
                    })
                    .db()?;
                for row in rows {
                    let (tid, sid, q) = row.db()?;
                    let entry = source_map
                        .entry(tid)
                        .or_insert_with(|| (HashSet::new(), i64::MIN));
                    entry.0.insert(sid);
                    entry.1 = entry.1.max(q);
                }
            }

            let sql = if positive_duration_only {
                "SELECT id, uid, title, artist_line, duration_ms, mbid_recording
                   FROM track
                  WHERE duration_ms > 0"
            } else {
                "SELECT id, uid, title, artist_line, duration_ms, mbid_recording
                   FROM track"
            };
            let mut stmt = c.prepare_cached(sql).db()?;
            let rows = stmt
                .query_map([], |r| {
                    let id: i64 = r.get(0)?;
                    let uid: String = r.get(1)?;
                    let title: String = r.get(2)?;
                    let artist: String = r.get(3)?;
                    let duration_ms: i64 = r.get(4)?;
                    let mbid: Option<String> = r.get(5)?;
                    Ok((id, uid, title, artist, duration_ms, mbid))
                })
                .db()?;

            let mut out = Vec::new();
            for row in rows {
                let (id, uid, title, artist, duration_ms, mbid) = row.db()?;
                let Some((sources, max_quality)) = source_map.remove(&id) else {
                    continue;
                };
                if sources.is_empty() {
                    continue;
                }
                out.push(MergeClusterNode {
                    id: TrackId(id),
                    uid,
                    version_tag: extract_version_tag(&title),
                    title_norm: norm_key(&title),
                    artist_norm: norm_key(&artist),
                    duration_ms,
                    mbid: mbid
                        .map(|s| s.trim().to_ascii_lowercase())
                        .filter(|s| !s.is_empty()),
                    max_quality,
                    sources,
                });
            }
            Ok((out, pairs))
        })
        .await
    }

    async fn apply_merge_clusters(
        &self,
        nodes: &[MergeClusterNode],
        clusters: Vec<Vec<usize>>,
    ) -> Result<UnifiedAutoMergeStats> {
        let mut stats = UnifiedAutoMergeStats::default();
        for indices in clusters {
            if indices.len() < 2 {
                continue;
            }
            // 保留音质最高（其次 ID 最小）的那一条。
            let Some(&keep_idx) = indices
                .iter()
                .max_by_key(|&&idx| (nodes[idx].max_quality, std::cmp::Reverse(nodes[idx].id.0)))
            else {
                continue;
            };
            let keep_id = nodes[keep_idx].id;
            let absorb: Vec<TrackId> = indices
                .iter()
                .filter(|&&idx| idx != keep_idx)
                .map(|&idx| nodes[idx].id)
                .collect();
            if absorb.is_empty() {
                continue;
            }
            let merged = self.merge_tracks(keep_id, absorb).await?;
            if merged > 0 {
                stats.groups += 1;
                stats.merged_tracks += merged;
            }
        }
        Ok(stats)
    }

    /// 跨音源自动合并同一首歌（SRC-13）：
    ///
    /// 扫描入库时完全一致的 `(artist, title, album, duration)` 已经自动归并；
    /// 本方法进一步处理跨音源常见的细微差异：
    /// - 相同 `mbid_recording`；
    /// - 时长相差 ≤ 3 秒，且规范化标题相似度 ≥ 0.92、规范化艺人相似度 ≥ 0.88（`strsim::jaro_winkler`），
    ///   同时在整个候选聚类上校验 `mbid_recording` 冲突、版本词隔离（Live / Remix / Instrumental /
    ///   Acoustic / Demo / Acapella）与用户手动拆分记录（`unified_split_pair`）；
    /// - 当无 MBID 曲目同时匹配多个互斥录音（或已手动拆分的曲目）时，绝不将其桥接合并，留待用户确认；
    /// - 仅合并来自**不同音源**的重复曲目，同音源内的重复文件保留给「资料库检查」供用户决策。
    pub async fn auto_merge_cross_source_tracks(&self) -> Result<UnifiedAutoMergeStats> {
        let (mut sorted, split_pairs) = self.load_merge_cluster_nodes(true).await?;

        if sorted.len() < 2 {
            return Ok(UnifiedAutoMergeStats::default());
        }

        // 先按时长排序，用双指针滑动窗口（≤ 3000ms）把比较复杂度从 O(N²) 降到近似 O(N)。
        sorted.sort_by_key(|c| (c.duration_ms, c.id.0));
        let n = sorted.len();
        let mut edges: Vec<(usize, usize)> = Vec::new();

        // 1) 同 MBID 跨源建立候选匹配边（全对全，确保与输入顺序无关）。
        let mut by_mbid: HashMap<&str, Vec<usize>> = HashMap::new();
        for (i, c) in sorted.iter().enumerate() {
            if let Some(m) = c.mbid.as_deref() {
                by_mbid.entry(m).or_default().push(i);
            }
        }
        for group in by_mbid.values() {
            for (pos, &i) in group.iter().enumerate() {
                for &j in &group[(pos + 1)..] {
                    if !nodes_conflict(&sorted[i], &sorted[j], &split_pairs)
                        && has_distinct_sources(&sorted[i].sources, &sorted[j].sources)
                    {
                        edges.push((i, j));
                    }
                }
            }
        }

        // 2) 3 秒时长窗口内做模糊标题 + 艺人相似度匹配。
        for i in 0..n {
            if sorted[i].title_norm.is_empty() || sorted[i].artist_norm.is_empty() {
                continue;
            }
            for j in (i + 1)..n {
                if sorted[j].duration_ms - sorted[i].duration_ms > 3_000 {
                    break;
                }
                let a = &sorted[i];
                let b = &sorted[j];
                if !has_distinct_sources(&a.sources, &b.sources) {
                    continue;
                }
                if nodes_conflict(a, b, &split_pairs) {
                    continue;
                }
                if b.title_norm.is_empty() || b.artist_norm.is_empty() {
                    continue;
                }
                let title_sim = strsim::jaro_winkler(&a.title_norm, &b.title_norm);
                if title_sim < 0.92 {
                    continue;
                }
                let artist_sim = strsim::jaro_winkler(&a.artist_norm, &b.artist_norm);
                if artist_sim < 0.88 {
                    continue;
                }
                edges.push((i, j));
            }
        }

        let clusters = resolve_safe_merge_clusters(&sorted, &edges, &split_pairs);
        self.apply_merge_clusters(&sorted, clusters).await
    }
}

#[derive(Clone)]
struct MergeClusterNode {
    id: TrackId,
    uid: String,
    title_norm: String,
    artist_norm: String,
    version_tag: &'static str,
    duration_ms: i64,
    mbid: Option<String>,
    max_quality: i64,
    sources: HashSet<SourceId>,
}

fn check_file_copy_deletable(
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

fn nodes_conflict(
    a: &MergeClusterNode,
    b: &MergeClusterNode,
    split_pairs: &HashSet<(String, String)>,
) -> bool {
    if a.version_tag != b.version_tag {
        return true;
    }
    if let (Some(ma), Some(mb)) = (a.mbid.as_deref(), b.mbid.as_deref()) {
        if ma != mb {
            return true;
        }
    }
    is_split_blocked(&a.uid, &b.uid, split_pairs)
}

fn cluster_is_conflict_free(
    indices: &[usize],
    nodes: &[MergeClusterNode],
    split_pairs: &HashSet<(String, String)>,
) -> bool {
    for (pos, &i) in indices.iter().enumerate() {
        for &j in &indices[(pos + 1)..] {
            if nodes_conflict(&nodes[i], &nodes[j], split_pairs) {
                return false;
            }
        }
    }
    true
}

fn cluster_has_multiple_sources(indices: &[usize], nodes: &[MergeClusterNode]) -> bool {
    let mut union: HashSet<SourceId> = HashSet::new();
    for &i in indices {
        union.extend(&nodes[i].sources);
        if union.len() >= 2 {
            return true;
        }
    }
    false
}

fn connected_components(node_indices: &[usize], edges: &[(usize, usize)]) -> Vec<Vec<usize>> {
    if node_indices.is_empty() {
        return Vec::new();
    }
    let pos_by_node: HashMap<usize, usize> = node_indices
        .iter()
        .enumerate()
        .map(|(pos, &idx)| (idx, pos))
        .collect();
    let m = node_indices.len();
    let mut parent: Vec<usize> = (0..m).collect();
    fn find(p: &mut [usize], mut x: usize) -> usize {
        while p[x] != x {
            p[x] = p[p[x]];
            x = p[x];
        }
        x
    }
    for &(u, v) in edges {
        let (Some(&pu), Some(&pv)) = (pos_by_node.get(&u), pos_by_node.get(&v)) else {
            continue;
        };
        let ru = find(&mut parent, pu);
        let rv = find(&mut parent, pv);
        if ru != rv {
            parent[rv] = ru;
        }
    }
    let mut groups: BTreeMap<usize, Vec<usize>> = BTreeMap::new();
    for (pos, &idx) in node_indices.iter().enumerate() {
        let root = find(&mut parent, pos);
        groups.entry(root).or_default().push(idx);
    }
    groups.into_values().collect()
}

/// 根据候选匹配边解析安全可合并的曲目簇（与输入顺序无关）：
/// - 对整个连通分量做全对全冲突检查（`mbid_recording`、`version_tag`、`unified_split_pair`）；
/// - 若整个连通分量无冲突且跨多个音源，则直接合并；
/// - 若分量存在冲突（例如无 MBID 曲目桥接了两个不同 MBID 录音，或第三方曲目桥接了一对手动拆分曲目），
///   则拒绝自动合并该分量中的无 MBID / 桥接曲目，仅允许同 MBID 内部且完全无冲突的跨源子簇合并。
fn resolve_safe_merge_clusters(
    nodes: &[MergeClusterNode],
    edges: &[(usize, usize)],
    split_pairs: &HashSet<(String, String)>,
) -> Vec<Vec<usize>> {
    let valid_edges: Vec<(usize, usize)> = edges
        .iter()
        .copied()
        .filter(|&(u, v)| u != v && !nodes_conflict(&nodes[u], &nodes[v], split_pairs))
        .collect();
    if valid_edges.is_empty() {
        return Vec::new();
    }

    let all_indices: Vec<usize> = (0..nodes.len()).collect();
    let mut out: Vec<Vec<usize>> = Vec::new();

    for comp in connected_components(&all_indices, &valid_edges) {
        if comp.len() < 2 {
            continue;
        }
        if cluster_is_conflict_free(&comp, nodes, split_pairs) {
            if cluster_has_multiple_sources(&comp, nodes) {
                out.push(comp);
            }
            continue;
        }

        // 存在簇内冲突：不合并无 MBID 曲目（避免把其错误归入任意一方或充当桥接节点），
        // 仅在各自明确相同 MBID 的节点子集内重新求连通分量并再次全簇校验。
        let mut by_mbid: BTreeMap<&str, Vec<usize>> = BTreeMap::new();
        for &idx in &comp {
            if let Some(m) = nodes[idx].mbid.as_deref() {
                by_mbid.entry(m).or_default().push(idx);
            }
        }
        for mbid_nodes in by_mbid.into_values() {
            if mbid_nodes.len() < 2 {
                continue;
            }
            for sub in connected_components(&mbid_nodes, &valid_edges) {
                if sub.len() >= 2
                    && cluster_is_conflict_free(&sub, nodes, split_pairs)
                    && cluster_has_multiple_sources(&sub, nodes)
                {
                    out.push(sub);
                }
            }
        }
    }

    out.sort_by_key(|c| {
        c.iter()
            .map(|&idx| nodes[idx].id.0)
            .min()
            .unwrap_or(i64::MAX)
    });
    out
}

fn ordered_uid_pair(a: &str, b: &str) -> (String, String) {
    if a <= b {
        (a.to_string(), b.to_string())
    } else {
        (b.to_string(), a.to_string())
    }
}

fn is_split_blocked(a: &str, b: &str, blocked: &HashSet<(String, String)>) -> bool {
    blocked.contains(&ordered_uid_pair(a, b))
}

fn has_distinct_sources(a: &HashSet<SourceId>, b: &HashSet<SourceId>) -> bool {
    a.iter().any(|s| !b.contains(s)) || b.iter().any(|s| !a.contains(s))
}

/// 提取会改变录音身份的版本关键词（避免把 Live / 伴奏 / Remix 和录音室版误合并）。
fn extract_version_tag(title: &str) -> &'static str {
    let lower = title.to_lowercase();
    for (kw, tag) in [
        ("live", "live"),
        ("现场", "live"),
        ("演唱會", "live"),
        ("演唱会", "live"),
        ("instrumental", "instrumental"),
        ("伴奏", "instrumental"),
        ("纯音乐", "instrumental"),
        ("off vocal", "instrumental"),
        ("remix", "remix"),
        ("acoustic", "acoustic"),
        ("unplugged", "acoustic"),
        ("acapella", "acapella"),
        ("a cappella", "acapella"),
        ("demo", "demo"),
    ] {
        if lower.contains(kw) {
            return tag;
        }
    }
    ""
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

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod tests {
    use super::*;
    use crate::db::test_util::temp_library;
    use crate::{RemoteTrackRow, ScannedFile, ScannedTags};
    use lekis_types::{Codec, SourceConfig, TrackQuery, TrackSort};
    use std::collections::BTreeMap;

    async fn add_src(lib: &Library, kind: SourceKind, name: &str) -> Result<SourceId> {
        lib.add_source(SourceConfig {
            id: None,
            kind,
            name: name.into(),
            addresses: vec!["/music".into()],
            root_path: String::new(),
            credential_ref: None,
            options: BTreeMap::new(),
            enabled: true,
        })
        .await
    }

    #[tokio::test]
    async fn merge_and_split_preserve_sources_and_user_data() -> Result<()> {
        let lib = temp_library("unified-merge-split")?;
        let local = add_src(&lib, SourceKind::Local, "本机").await?;
        let nas = add_src(&lib, SourceKind::Smb, "群晖 NAS").await?;
        let server = add_src(&lib, SourceKind::Jellyfin, "Jellyfin").await?;

        // 同一首歌因为时长差 1 秒产生了两条不同的 track。
        lib.upsert_scanned(vec![ScannedFile {
            source_id: local,
            path: "a.flac".into(),
            size: 30_000_000,
            mtime_ms: 1,
            tags: ScannedTags {
                title: "夜曲".into(),
                artists: vec!["周杰伦".into()],
                album: Some("十一月的萧邦".into()),
                duration_ms: 226_000,
                audio: Some(AudioProps {
                    codec: Codec::Flac,
                    sample_rate: 96_000,
                    bit_depth: Some(24),
                    channels: 2,
                    bitrate_kbps: Some(2800),
                }),
                ..Default::default()
            },
        }])
        .await?;
        lib.upsert_scanned(vec![ScannedFile {
            source_id: nas,
            path: "a.mp3".into(),
            size: 8_000_000,
            mtime_ms: 1,
            tags: ScannedTags {
                title: "夜曲".into(),
                artists: vec!["周杰伦".into()],
                album: Some("十一月的萧邦".into()),
                duration_ms: 227_000,
                audio: Some(AudioProps {
                    codec: Codec::Mp3,
                    sample_rate: 44_100,
                    bit_depth: None,
                    channels: 2,
                    bitrate_kbps: Some(320),
                }),
                ..Default::default()
            },
        }])
        .await?;
        // 服务器源和本机完全同元数据 → 自动归并。
        lib.upsert_remote_tracks(
            server,
            vec![RemoteTrackRow {
                external_album_id: None,
                album_artists: vec![],
                disc_no: None,
                track_no: None,
                external_id: "jf-1".into(),
                title: "夜曲".into(),
                artists: vec!["周杰伦".into()],
                album: Some("十一月的萧邦".into()),
                duration_ms: 226_000,
                mbid_recording: None,
                quality_score: 150,
            }],
        )
        .await?;

        let rows = lib
            .list_track_rows(TrackQuery {
                sort: TrackSort::Title,
                offset: 0,
                limit: 10,
            })
            .await?;
        assert_eq!(rows.len(), 2);
        let flac_id = rows
            .iter()
            .find(|r| r.quality_badge.as_deref() == Some("FLAC 24/96"))
            .unwrap()
            .id;
        let mp3_id = rows.iter().find(|r| r.id != flac_id).unwrap().id;

        // 给待合并的 MP3 打上喜欢并记播放次数，合并后不能丢。
        let mp3_uid = lib.get_track(mp3_id).await?.uid;
        lib.set_loved(mp3_uid.clone(), true).await?;
        lib.record_play(mp3_uid, "dev-1".into(), 200_000, now_ms())
            .await?;

        let merged = lib.merge_tracks(flac_id, vec![mp3_id]).await?;
        assert_eq!(merged, 1);

        let after_rows = lib
            .list_track_rows(TrackQuery {
                sort: TrackSort::Title,
                offset: 0,
                limit: 10,
            })
            .await?;
        assert_eq!(after_rows.len(), 1);
        assert!(after_rows[0].loved, "合并必须继承旧曲目的喜欢状态");

        let sources = lib.track_source_entries(flac_id).await?;
        assert_eq!(
            sources.len(),
            3,
            "本机 FLAC + NAS MP3 + Jellyfin 全部挂在一起"
        );
        assert_eq!(sources[0].source_id, local);
        assert_eq!(sources[0].format.as_deref(), Some("FLAC 24/96"));

        // 把 Jellyfin 那一份拆回独立曲目。
        let jf = sources.iter().find(|s| s.source_id == server).unwrap();
        let split_id = lib
            .split_track_source(flac_id, server, None, jf.external_id.clone())
            .await?;
        assert_ne!(split_id, flac_id);
        assert_eq!(lib.track_source_entries(flac_id).await?.len(), 2);
        assert_eq!(lib.track_source_entries(split_id).await?.len(), 1);

        // 单源曲目不允许再拆。
        let err = lib
            .split_track_source(split_id, server, None, jf.external_id.clone())
            .await
            .unwrap_err();
        assert_eq!(err.code, lekis_types::ErrorCode::InvalidArgument);
        Ok(())
    }

    #[test]
    fn resolve_safe_merge_clusters_blocks_bridges_and_merges_safe_mbid_subclusters() {
        let mk = |id: i64, uid: &str, mbid: Option<&str>, src: i64| MergeClusterNode {
            id: TrackId(id),
            uid: uid.into(),
            title_norm: "song".into(),
            artist_norm: "artist".into(),
            version_tag: "",
            duration_ms: 180_000,
            mbid: mbid.map(str::to_string),
            max_quality: 600,
            sources: [SourceId(src)].into_iter().collect(),
        };

        // 1) Two FIRST tracks + one SECOND track + one no-MBID bridge:
        //    Only the two FIRST tracks merge; SECOND and no-MBID stay isolated.
        let nodes = vec![
            mk(1, "u1", Some("first"), 1),
            mk(2, "u2", Some("first"), 2),
            mk(3, "u3", Some("second"), 3),
            mk(4, "u4", None, 4),
        ];
        let edges = vec![(0, 1), (0, 3), (1, 3), (2, 3)];
        let clusters = resolve_safe_merge_clusters(&nodes, &edges, &HashSet::new());
        assert_eq!(clusters, vec![vec![0, 1]]);

        // 2) Two-hop no-MBID bridge chain: FIRST -- None1 -- None2 -- SECOND -> zero merges.
        let chain = vec![
            mk(1, "u1", Some("first"), 1),
            mk(2, "u2", None, 2),
            mk(3, "u3", None, 3),
            mk(4, "u4", Some("second"), 4),
        ];
        let chain_edges = vec![(0, 1), (1, 2), (2, 3)];
        let chain_clusters = resolve_safe_merge_clusters(&chain, &chain_edges, &HashSet::new());
        assert!(chain_clusters.is_empty());

        // 3) Manual split pair (u1, u2) bridged by u3 -> zero merges.
        let split_nodes = vec![
            mk(1, "u1", None, 1),
            mk(2, "u2", None, 2),
            mk(3, "u3", None, 3),
        ];
        let mut splits = HashSet::new();
        splits.insert(ordered_uid_pair("u1", "u2"));
        let split_clusters = resolve_safe_merge_clusters(&split_nodes, &[(0, 2), (1, 2)], &splits);
        assert!(split_clusters.is_empty());
    }
}
