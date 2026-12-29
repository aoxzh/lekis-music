//! 本地文件副本安全检查与跨源声学指纹候选查询（SRC-13）。

use super::{check_file_copy_deletable, FingerprintCandidate, LocalTrackFileCopy};
use crate::db::DbResultExt;
use crate::Library;
use lekis_types::{AudioProps, Result, SourceId, SourceKind, TrackId};
use rusqlite::{params, OptionalExtension};
use std::collections::HashMap;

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
}
