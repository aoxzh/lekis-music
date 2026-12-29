//! `.cue` 分轨表入库与增量指纹复用。

use super::file_ingest::{upsert_album, upsert_artist};
use super::migrator::{carry_over_user_data, UserDataMigrator};
use super::orphan_gc::sweep_orphans;
use super::{json_err, quality_score, CueTrackSlice, UpsertStats};
use crate::db::DbResultExt;
use crate::normalize::sort_key;
use crate::Library;
use lekis_types::{now_ms, AudioProps, Result, SourceId, TrackUid};
use rusqlite::{params, OptionalExtension};
use std::collections::{HashMap, HashSet};

impl Library {
    /// 将一个整轨音频文件按 `.cue` 拆成多首曲目写入（原子事务）。
    ///
    /// - 同一个底层 `file` 行会被所有分轨共享；
    /// - 之前挂在这个 `file_id` 下的旧整轨行或旧分轨行会被清理，孤儿曲目自动清扫；
    /// - 每条 `track_file` 写入 `start_ms` / `end_ms` / `cue_path`，播放时由 `BoundedDecoder` 精准裁剪。
    #[allow(clippy::too_many_arguments)]
    pub async fn upsert_cue_file(
        &self,
        source_id: SourceId,
        audio_path: String,
        size: u64,
        mtime_ms: i64,
        audio: Option<AudioProps>,
        cue_path: String,
        slices: Vec<CueTrackSlice>,
    ) -> Result<UpsertStats> {
        if slices.is_empty() {
            return Ok(UpsertStats::default());
        }
        self.write(move |conn| {
            let tx = conn.transaction().db()?;
            let now = now_ms();
            let audio_json = audio
                .as_ref()
                .map(serde_json::to_string)
                .transpose()
                .map_err(json_err)?;

            let existing: Option<i64> = tx
                .query_row(
                    "SELECT id FROM file WHERE source_id = ?1 AND path = ?2",
                    params![source_id.0, audio_path],
                    |r| r.get(0),
                )
                .optional()
                .db()?;
            let is_new = existing.is_none();

            let file_id: i64 = tx
                .query_row(
                    "INSERT INTO file (source_id, path, size, mtime_ms, scan_state, audio_json, last_seen_at)
                     VALUES (?1, ?2, ?3, ?4, 'tagged', ?5, ?6)
                     ON CONFLICT (source_id, path) DO UPDATE SET
                       size = excluded.size, mtime_ms = excluded.mtime_ms, scan_state = 'tagged',
                       scan_error = NULL, audio_json = excluded.audio_json, last_seen_at = excluded.last_seen_at
                     RETURNING id",
                    params![source_id.0, audio_path, size as i64, mtime_ms, audio_json, now],
                    |r| r.get(0),
                )
                .db()?;

            // 记录当前文件上原有 CUE 分轨（按 start_ms / track_no），以便在 .cue 元数据变更导致新 UID 时迁移用户数据。
            let old_slices: Vec<(i64, Option<i64>, Option<u32>)> = {
                let mut stmt = tx
                    .prepare_cached(
                        "SELECT tf.track_id, tf.start_ms, t.track_no
                         FROM track_file tf
                         JOIN track t ON t.id = tf.track_id
                         WHERE tf.file_id = ?1",
                    )
                    .db()?;
                let rows = stmt
                    .query_map(params![file_id], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)))
                    .db()?;
                rows.collect::<std::result::Result<Vec<_>, _>>().db()?
            };

            tx.execute(
                "DELETE FROM track_file WHERE file_id = ?1",
                params![file_id],
            )
            .db()?;

            let mut stats = UpsertStats::default();
            let mut matched_old_ids: HashSet<i64> = HashSet::new();
            let mut carry_over_pairs: Vec<(i64, i64)> = Vec::new();

            for slice in &slices {
                let t = &slice.tags;
                let artist_line = t.artists.join(" / ");
                let album_artist_line = if t.album_artists.is_empty() {
                    artist_line.clone()
                } else {
                    t.album_artists.join(" / ")
                };
                let album_id = match &t.album {
                    Some(title) if !title.trim().is_empty() => {
                        Some(upsert_album(&tx, title, &album_artist_line, t.year, now)?)
                    }
                    _ => None,
                };
                let uid = match &t.mbid_recording {
                    Some(mbid) => TrackUid::from_mbid(mbid),
                    None => TrackUid::from_metadata(
                        &artist_line,
                        &t.title,
                        t.album.as_deref().unwrap_or(""),
                        t.duration_ms,
                    ),
                };
                let replaygain_json = serde_json::to_string(&t.replaygain).map_err(json_err)?;
                let quality_badge = t
                    .audio
                    .as_ref()
                    .or(audio.as_ref())
                    .map(AudioProps::quality_badge);

                let track_id: i64 = tx
                    .query_row(
                        "INSERT INTO track (uid, title, title_sort_key, artist_line, album_id, track_no, disc_no,
                                            year, duration_ms, mbid_recording, replaygain_json, quality_badge,
                                            composer, work, movement, missing_since, created_at, updated_at)
                         VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13, ?14, ?15, NULL, ?16, ?16)
                         ON CONFLICT (uid) DO UPDATE SET
                           title = excluded.title, title_sort_key = excluded.title_sort_key,
                           artist_line = excluded.artist_line, album_id = excluded.album_id,
                           track_no = excluded.track_no, disc_no = excluded.disc_no, year = excluded.year,
                           duration_ms = excluded.duration_ms, replaygain_json = excluded.replaygain_json,
                           quality_badge = excluded.quality_badge,
                           composer = COALESCE(excluded.composer, track.composer),
                           work = COALESCE(excluded.work, track.work),
                           movement = COALESCE(excluded.movement, track.movement),
                           missing_since = NULL,
                           updated_at = excluded.updated_at
                         RETURNING id",
                        params![
                            uid.0,
                            t.title,
                            sort_key(&t.title),
                            artist_line,
                            album_id,
                            t.track_no,
                            t.disc_no,
                            t.year,
                            t.duration_ms as i64,
                            t.mbid_recording,
                            replaygain_json,
                            quality_badge,
                            t.composer,
                            t.work,
                            t.movement,
                            now
                        ],
                        |r| r.get(0),
                    )
                    .db()?;

                let matched_old = old_slices
                    .iter()
                    .find(|(oid, start_ms, _)| {
                        !matched_old_ids.contains(oid) && *start_ms == Some(slice.start_ms as i64)
                    })
                    .or_else(|| {
                        t.track_no.and_then(|tno| {
                            old_slices.iter().find(|(oid, _, old_tno)| {
                                !matched_old_ids.contains(oid) && *old_tno == Some(tno)
                            })
                        })
                    })
                    .map(|(oid, _, _)| *oid);
                if let Some(old_id) = matched_old {
                    matched_old_ids.insert(old_id);
                    if old_id != track_id {
                        carry_over_pairs.push((old_id, track_id));
                    }
                }

                let score = quality_score(t.audio.as_ref().or(audio.as_ref()));
                tx.execute(
                    "INSERT INTO track_file (track_id, file_id, source_id, external_id, quality_score, start_ms, end_ms, cue_path)
                     VALUES (?1, ?2, ?3, '', ?4, ?5, ?6, ?7)
                     ON CONFLICT (track_id, source_id, file_id, external_id)
                     DO UPDATE SET quality_score = excluded.quality_score,
                                   start_ms = excluded.start_ms,
                                   end_ms = excluded.end_ms,
                                   cue_path = excluded.cue_path",
                    params![
                        track_id,
                        file_id,
                        source_id.0,
                        score,
                        slice.start_ms as i64,
                        slice.end_ms.map(|v| v as i64),
                        cue_path,
                    ],
                )
                .db()?;

                tx.execute(
                    "DELETE FROM track_artist WHERE track_id = ?1",
                    params![track_id],
                )
                .db()?;
                for (pos, name) in t.artists.iter().enumerate() {
                    let artist_id = upsert_artist(&tx, name)?;
                    tx.execute(
                        "INSERT OR IGNORE INTO track_artist (track_id, artist_id, role, position)
                         VALUES (?1, ?2, 'main', ?3)",
                        params![track_id, artist_id, pos as i64],
                    )
                    .db()?;
                    crate::browse::ensure_artist_index(&tx, artist_id)?;
                }
                if let Some(aid) = album_id {
                    let aa_list = if t.album_artists.is_empty() {
                        &t.artists
                    } else {
                        &t.album_artists
                    };
                    for (pos, name) in aa_list.iter().enumerate() {
                        let artist_id = upsert_artist(&tx, name)?;
                        tx.execute(
                            "INSERT OR IGNORE INTO album_artist (album_id, artist_id, position)
                             VALUES (?1, ?2, ?3)",
                            params![aid, artist_id, pos as i64],
                        )
                        .db()?;
                        crate::browse::ensure_artist_index(&tx, artist_id)?;
                    }
                }
                crate::browse::ensure_album_index(&tx, album_id)?;
                tx.execute(
                    "DELETE FROM track_genre WHERE track_id = ?1",
                    params![track_id],
                )
                .db()?;
                for name in &t.genres {
                    let name = name.trim();
                    if name.is_empty() {
                        continue;
                    }
                    let genre_id: i64 = tx
                        .query_row(
                            "INSERT INTO genre (name) VALUES (?1)
                             ON CONFLICT (name) DO UPDATE SET name = genre.name
                             RETURNING id",
                            params![name],
                            |r| r.get(0),
                        )
                        .db()?;
                    tx.execute(
                        "INSERT OR IGNORE INTO track_genre (track_id, genre_id) VALUES (?1, ?2)",
                        params![track_id, genre_id],
                    )
                    .db()?;
                }
                crate::browse::refresh_track_index(&tx, track_id)?;
                if is_new {
                    stats.added += 1;
                } else {
                    stats.updated += 1;
                }
            }

            // 在清扫孤儿前把编辑 .cue 变更 UID 的分轨用户数据迁到新曲目（带 MBID 冲突守卫）。
            for (old_id, new_id) in carry_over_pairs {
                let still_linked: i64 = tx
                    .query_row(
                        "SELECT EXISTS(SELECT 1 FROM track_file WHERE track_id = ?1)",
                        params![old_id],
                        |r| r.get(0),
                    )
                    .db()?;
                if still_linked == 0 && !UserDataMigrator::has_conflicting_mbid(&tx, old_id, new_id)?
                {
                    carry_over_user_data(&tx, old_id, new_id)?;
                    crate::browse::refresh_track_index(&tx, new_id)?;
                }
            }

            sweep_orphans(&tx)?;
            tx.commit().db()?;
            Ok(stats)
        })
        .await
    }

    /// 增量扫描复用：若 `.cue` 的 `(size, mtime_ms)` 与上次记录一致，且关联的所有整轨音频文件
    /// `(size, mtime_ms)` 也未变更，则仅刷新 `file.last_seen_at` 并返回已被覆盖的音频路径列表。
    pub async fn touch_cue_sheet_if_unchanged(
        &self,
        source_id: SourceId,
        cue_path: String,
        cue_size: u64,
        cue_mtime_ms: i64,
        dir_audio: Vec<(String, u64, i64)>,
    ) -> Result<Option<Vec<String>>> {
        let fp_key = format!("cue.fp.{}.{cue_path}", source_id.0);
        let expected_fp = format!("{cue_size}:{cue_mtime_ms}");
        self.write(move |conn| {
            let tx = conn.transaction().db()?;
            let stored_fp: Option<String> = tx
                .query_row(
                    "SELECT value FROM kv WHERE key = ?1",
                    params![fp_key],
                    |r| r.get(0),
                )
                .optional()
                .db()?;
            if stored_fp.as_deref() != Some(expected_fp.as_str()) {
                return Ok(None);
            }
            let linked: Vec<(i64, String, u64, i64)> = {
                let mut stmt = tx
                    .prepare_cached(
                        "SELECT DISTINCT f.id, f.path, f.size, f.mtime_ms
                         FROM track_file tf
                         JOIN file f ON f.id = tf.file_id
                         WHERE tf.source_id = ?1 AND tf.cue_path = ?2",
                    )
                    .db()?;
                let rows = stmt
                    .query_map(params![source_id.0, cue_path], |r| {
                        Ok((
                            r.get::<_, i64>(0)?,
                            r.get::<_, String>(1)?,
                            r.get::<_, i64>(2)?.max(0) as u64,
                            r.get::<_, i64>(3)?,
                        ))
                    })
                    .db()?;
                rows.collect::<std::result::Result<Vec<_>, _>>().db()?
            };
            if linked.is_empty() {
                return Ok(None);
            }
            let audio_map: HashMap<&str, (u64, i64)> = dir_audio
                .iter()
                .map(|(p, sz, mt)| (p.as_str(), (*sz, *mt)))
                .collect();
            for (_, path, size, mtime_ms) in &linked {
                if audio_map.get(path.as_str()) != Some(&(*size, *mtime_ms)) {
                    return Ok(None);
                }
            }
            let now = now_ms();
            let mut covered = Vec::with_capacity(linked.len());
            {
                let mut update = tx
                    .prepare_cached("UPDATE file SET last_seen_at = ?2 WHERE id = ?1")
                    .db()?;
                for (file_id, path, _, _) in linked {
                    update.execute(params![file_id, now]).db()?;
                    covered.push(path);
                }
            }
            tx.commit().db()?;
            Ok(Some(covered))
        })
        .await
    }

    /// 记录成功解析入库的 `.cue` 文件 `(size, mtime_ms)` 指纹供后续增量扫描复用。
    pub async fn record_cue_fingerprint(
        &self,
        source_id: SourceId,
        cue_path: String,
        cue_size: u64,
        cue_mtime_ms: i64,
    ) -> Result<()> {
        let fp_key = format!("cue.fp.{}.{cue_path}", source_id.0);
        let fp_val = format!("{cue_size}:{cue_mtime_ms}");
        self.set_setting(&fp_key, &fp_val).await
    }
}
