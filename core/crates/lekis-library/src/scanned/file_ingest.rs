//! Phase A：物理文件入库（`file` / `track_file` 绑定、`content_sig` 移动匹配与 `missing_since` 墓碑）。

use super::identity::resolve_catalog_identity;
use super::migrator::{MoveCandidate, RelinkCandidate, UserDataMigrator};
use super::orphan_gc::sweep_orphans;
use super::{json_err, quality_score, ScannedFile, UpsertStats};
use crate::db::DbResultExt;
use crate::normalize::{norm_key, sort_key};
use crate::Library;
use lekis_types::{now_ms, AudioProps, Result, SourceId};
use rusqlite::{params, OptionalExtension, Transaction};
use std::collections::HashSet;

/// [`upsert_one`] 的 Phase A 输出。
struct UpsertOutcome {
    /// 这个文件第一次入库。
    is_new: bool,
    /// 文件原来挂在另一首曲目上（标签或内容变化导致换绑），已经解开旧关联。
    relinked: bool,
    /// 本文件解绑旧曲目后产生的迁移候选，交由 Phase B [`UserDataMigrator`] 延迟评估。
    relink_candidates: Vec<RelinkCandidate>,
}

impl Library {
    /// 批量写入扫描结果（一个事务），并在本批发生文件换绑时立即清扫孤儿曲目。
    pub async fn upsert_scanned(&self, batch: Vec<ScannedFile>) -> Result<UpsertStats> {
        self.upsert_scanned_batch(batch, true).await
    }

    /// 批量写入扫描结果（一个事务）；当 `sweep == false` 时延迟孤儿清扫，
    /// 由扫描器在全部批次写入完成后统一调用 [`Self::sweep_orphan_records`]，
    /// 避免跨批次路径交换（如 `000.flac` ↔ `501.flac`）在第一批结束时误删尚待第二批重连的曲目。
    pub async fn upsert_scanned_batch(
        &self,
        batch: Vec<ScannedFile>,
        sweep: bool,
    ) -> Result<UpsertStats> {
        self.write(move |conn| {
            let tx = conn.transaction().db()?;
            let mut stats = UpsertStats::default();
            let mut relinked = false;
            let mut newly_created_tracks: HashSet<i64> = HashSet::new();
            let mut relink_candidates: Vec<RelinkCandidate> = Vec::new();

            // Phase A：更新所有物理 file / track_file 绑定，并为临时失联曲目打上 missing_since 墓碑。
            for file in &batch {
                let outcome = upsert_one(&tx, file, &mut newly_created_tracks)?;
                relinked |= outcome.relinked;
                relink_candidates.extend(outcome.relink_candidates);
                if outcome.is_new {
                    stats.added += 1;
                } else {
                    stats.updated += 1;
                }
            }

            // Phase B：整批物理绑定完成后再评估用户数据迁移，避免路径交换或重键造成误迁移。
            if !relink_candidates.is_empty() {
                UserDataMigrator::reconcile_relinks(&tx, &relink_candidates)?;
            }

            // 可选的孤儿清扫（多批次扫描时由扫描器收尾统一调用 sweep_orphan_records）。
            if sweep && relinked {
                sweep_orphans(&tx)?;
            }
            tx.commit().db()?;
            Ok(stats)
        })
        .await
    }

    /// 刷新已匹配 `(source_id, path, size, mtime_ms)` 的 `last_seen_at`，返回本地库里
    /// 缺失或版本不一致的路径列表（供扫描器按需从共享索引导入或重新读标签）。
    pub async fn touch_files_missing(
        &self,
        source_id: SourceId,
        files: Vec<(String, u64, i64)>,
    ) -> Result<Vec<String>> {
        if files.is_empty() {
            return Ok(Vec::new());
        }
        self.write(move |conn| {
            let tx = conn.transaction().db()?;
            let now = now_ms();
            let mut missing = Vec::new();
            {
                let mut stmt = tx
                    .prepare_cached(
                        "UPDATE file SET last_seen_at = ?5
                         WHERE source_id = ?1 AND path = ?2 AND size = ?3 AND mtime_ms = ?4",
                    )
                    .db()?;
                for (path, size, mtime_ms) in files {
                    let updated = stmt
                        .execute(params![source_id.0, &path, size as i64, mtime_ms, now])
                        .db()?;
                    if updated == 0 {
                        missing.push(path);
                    }
                }
            }
            tx.commit().db()?;
            Ok(missing)
        })
        .await
    }

    /// 刷新一批文件的 `last_seen_at`，不动标签（增量扫描用，LIB-04）。
    pub async fn touch_files(
        &self,
        source_id: SourceId,
        files: Vec<(String, u64, i64)>,
    ) -> Result<u64> {
        if files.is_empty() {
            return Ok(0);
        }
        self.write(move |conn| {
            let tx = conn.transaction().db()?;
            let now = now_ms();
            let mut touched = 0u64;
            {
                let mut stmt = tx
                    .prepare_cached(
                        "UPDATE file SET last_seen_at = ?3 WHERE source_id = ?1 AND path = ?2",
                    )
                    .db()?;
                for (path, _size, _mtime_ms) in &files {
                    touched += stmt.execute(params![source_id.0, path, now]).db()? as u64;
                }
            }
            tx.commit().db()?;
            Ok(touched)
        })
        .await
    }

    /// 把 `dirs` 这些目录下（含子目录）的文件都标成"这次见过"，返回刷新的行数。
    pub async fn touch_files_under(&self, source_id: SourceId, dirs: Vec<String>) -> Result<u64> {
        if dirs.is_empty() {
            return Ok(0);
        }
        self.write(move |conn| {
            let tx = conn.transaction().db()?;
            let now = now_ms();
            let mut touched = 0u64;
            {
                let mut stmt = tx
                    .prepare_cached(
                        "UPDATE file SET last_seen_at = ?4
                         WHERE source_id = ?1
                           AND path > ?2
                           AND path < ?3",
                    )
                    .db()?;
                for dir in &dirs {
                    let trimmed = dir.trim_matches('/');
                    if trimmed.is_empty() {
                        touched += tx
                            .execute(
                                "UPDATE file SET last_seen_at = ?2 WHERE source_id = ?1",
                                params![source_id.0, now],
                            )
                            .db()? as u64;
                        break;
                    }
                    let lo = format!("{trimmed}/");
                    let hi = format!("{trimmed}0");
                    touched += stmt.execute(params![source_id.0, lo, hi, now]).db()? as u64;
                }
            }
            tx.commit().db()?;
            Ok(touched)
        })
        .await
    }

    /// 删除某个音源下 `last_seen_at < before` 的文件（扫描结束后调用，清理已经不存在的文件）。
    ///
    /// 在删除前会基于 `(source_id, size, content_sig)` 匹配本次扫描已见的新路径，
    /// 若发现同一物理文件发生了移动/重命名且产生新 `TrackUid`，会先通过
    /// [`UserDataMigrator::reconcile_moved_files`] 迁移用户数据，再清扫剩余孤儿记录。
    pub async fn remove_unseen_files(&self, source_id: SourceId, before: i64) -> Result<u64> {
        self.write(move |conn| {
            let tx = conn.transaction().db()?;
            let now = now_ms();

            // 1. 找出本次未见文件及其关联曲目与物理内容签名。
            let unseen_links: Vec<(i64, i64, Option<String>)> = {
                let mut stmt = tx
                    .prepare_cached(
                        "SELECT tf.track_id, f.size, f.content_sig
                           FROM file f
                           JOIN track_file tf ON tf.file_id = f.id
                          WHERE f.source_id = ?1 AND f.last_seen_at < ?2",
                    )
                    .db()?;
                let rows = stmt
                    .query_map(params![source_id.0, before], |r| {
                        Ok((r.get(0)?, r.get(1)?, r.get(2)?))
                    })
                    .db()?;
                rows.collect::<rusqlite::Result<Vec<_>>>().db()?
            };

            let mut affected_tracks: HashSet<i64> = HashSet::new();
            let mut move_candidates: Vec<MoveCandidate> = Vec::new();
            {
                let mut seen_sig_stmt = tx
                    .prepare_cached(
                        "SELECT DISTINCT tf.track_id
                           FROM file f
                           JOIN track_file tf ON tf.file_id = f.id
                          WHERE f.source_id = ?1
                            AND f.last_seen_at >= ?2
                            AND f.size = ?3
                            AND f.content_sig = ?4",
                    )
                    .db()?;
                for (old_track_id, size, sig) in unseen_links {
                    affected_tracks.insert(old_track_id);
                    let Some(sig) = sig.as_deref().map(str::trim).filter(|s| !s.is_empty()) else {
                        continue;
                    };
                    let targets: Vec<i64> = seen_sig_stmt
                        .query_map(params![source_id.0, before, size, sig], |r| r.get(0))
                        .db()?
                        .collect::<rusqlite::Result<Vec<_>>>()
                        .db()?;
                    if targets.len() == 1 && targets[0] != old_track_id {
                        move_candidates.push(MoveCandidate {
                            old_track_id,
                            new_track_id: targets[0],
                        });
                    }
                }
            }

            // 2. 删除未见物理文件（级联删除其 track_file）。
            let n = tx
                .execute(
                    "DELETE FROM file WHERE source_id = ?1 AND last_seen_at < ?2",
                    params![source_id.0, before],
                )
                .db()?;

            if n > 0 {
                // 3. 标记失联曲目的 missing_since 墓碑。
                mark_orphaned_tracks_tombstone(&tx, &affected_tracks, now)?;

                // 4. 在清扫孤儿前把已确认物理移动/重命名的曲目用户数据迁移到新曲目。
                if !move_candidates.is_empty() {
                    UserDataMigrator::reconcile_moved_files(&tx, &move_candidates)?;
                }

                // 5. 清扫剩余无主孤儿。
                sweep_orphans(&tx)?;
            }
            tx.commit().db()?;
            Ok(n as u64)
        })
        .await
    }
}

fn upsert_one(
    tx: &Transaction<'_>,
    f: &ScannedFile,
    newly_created_tracks: &mut HashSet<i64>,
) -> Result<UpsertOutcome> {
    let now = now_ms();
    let t = &f.tags;
    let content_sig = f.content_sig();
    let audio_json = t
        .audio
        .as_ref()
        .map(serde_json::to_string)
        .transpose()
        .map_err(json_err)?;

    let existing: Option<i64> = tx
        .query_row(
            "SELECT id FROM file WHERE source_id = ?1 AND path = ?2",
            params![f.source_id.0, f.path],
            |r| r.get(0),
        )
        .optional()
        .db()?;
    let is_new = existing.is_none();

    let file_id: i64 = tx
        .query_row(
            "INSERT INTO file (source_id, path, size, mtime_ms, scan_state, audio_json, content_sig, last_seen_at)
             VALUES (?1, ?2, ?3, ?4, 'tagged', ?5, ?6, ?7)
             ON CONFLICT (source_id, path) DO UPDATE SET
               size = excluded.size,
               mtime_ms = excluded.mtime_ms,
               scan_state = 'tagged',
               scan_error = NULL,
               audio_json = excluded.audio_json,
               content_sig = CASE
                 WHEN excluded.content_sig IS NOT NULL THEN excluded.content_sig
                 WHEN file.size = excluded.size AND file.mtime_ms = excluded.mtime_ms THEN file.content_sig
                 ELSE NULL
               END,
               last_seen_at = excluded.last_seen_at
             RETURNING id",
            params![
                f.source_id.0,
                f.path,
                f.size as i64,
                f.mtime_ms,
                audio_json,
                content_sig,
                now
            ],
            |r| r.get(0),
        )
        .db()?;

    let artist_line = t.artists.join(" / ");
    let album_artist_line = if t.album_artists.is_empty() {
        artist_line.clone()
    } else {
        t.album_artists.join(" / ")
    };

    let album_id = match &t.album {
        Some(title) if !title.trim().is_empty() => {
            Some(upsert_album(tx, title, &album_artist_line, t.year, now)?)
        }
        _ => None,
    };

    let resolved = resolve_catalog_identity(tx, f, file_id, &artist_line, album_id)?;
    let _identity = resolved.identity;
    let uid = resolved.uid;
    let existing_track_id = resolved.existing_track_id;

    let replaygain_json = serde_json::to_string(&t.replaygain).map_err(json_err)?;
    let quality_badge = t.audio.as_ref().map(AudioProps::quality_badge);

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
    if existing_track_id.is_none() {
        newly_created_tracks.insert(track_id);
    }

    // 物理内容签名是否直接命中了绑定在 target track 上的另一物理文件（如路径交换 / 移动）。
    let matched_physical_target = match content_sig {
        Some(sig) => tx
            .query_row(
                "SELECT EXISTS (
                     SELECT 1
                       FROM file f2
                       JOIN track_file tf ON tf.file_id = f2.id
                      WHERE f2.source_id = ?1
                        AND f2.size = ?2
                        AND f2.content_sig = ?3
                        AND f2.id != ?4
                        AND tf.track_id = ?5
                 )",
                params![f.source_id.0, f.size as i64, sig, file_id, track_id],
                |r| r.get::<_, bool>(0),
            )
            .db()?,
        None => false,
    };

    // 在写入新 track_file 之前判断目标曲目是否原本就已存在且关联着其他文件。
    // 跨批次路径交换中（例如 000.flac 与 501.flac 对调，跨越 500 条批次边界），
    // 第 1 批处理 000.flac 指向曲目 B 时，B 仍关联着尚未处理的 501.flac，
    // 据此可立即识别出 B 是既有独立曲目，阻止把曲目 A 的用户数据误迁给 B。
    let target_was_preexisting = !newly_created_tracks.contains(&track_id)
        && tx
            .query_row(
                "SELECT EXISTS (
                     SELECT 1 FROM track_file
                      WHERE track_id = ?1 AND (file_id IS NULL OR file_id != ?2)
                 )",
                params![track_id, file_id],
                |r| r.get::<_, bool>(0),
            )
            .db()?;

    let score = quality_score(t.audio.as_ref());
    tx.execute(
        "INSERT INTO track_file (track_id, file_id, source_id, external_id, quality_score)
         VALUES (?1, ?2, ?3, '', ?4)
         ON CONFLICT (track_id, source_id, file_id, external_id)
         DO UPDATE SET quality_score = excluded.quality_score",
        params![track_id, file_id, f.source_id.0, score],
    )
    .db()?;

    let previous: Vec<i64> = {
        let mut stmt = tx
            .prepare_cached("SELECT track_id FROM track_file WHERE file_id = ?1 AND track_id != ?2")
            .db()?;
        let rows = stmt
            .query_map(params![file_id, track_id], |r| r.get(0))
            .db()?;
        rows.collect::<rusqlite::Result<_>>().db()?
    };
    let relinked = tx
        .execute(
            "DELETE FROM track_file WHERE file_id = ?1 AND track_id != ?2",
            params![file_id, track_id],
        )
        .db()?
        > 0;

    if !previous.is_empty() {
        let affected: HashSet<i64> = previous.iter().copied().collect();
        mark_orphaned_tracks_tombstone(tx, &affected, now)?;
    }

    let relink_candidates = previous
        .into_iter()
        .map(|old_track_id| RelinkCandidate {
            old_track_id,
            new_track_id: track_id,
            target_was_preexisting,
            matched_physical_target,
        })
        .collect();

    sync_track_relations(
        tx,
        track_id,
        album_id,
        &t.artists,
        &t.album_artists,
        &t.genres,
    )?;

    Ok(UpsertOutcome {
        is_new,
        relinked,
        relink_candidates,
    })
}

fn mark_orphaned_tracks_tombstone(
    tx: &Transaction<'_>,
    track_ids: &HashSet<i64>,
    now: i64,
) -> Result<()> {
    let mut stmt = tx
        .prepare_cached(
            "UPDATE track
                SET missing_since = COALESCE(missing_since, ?2)
              WHERE id = ?1
                AND NOT EXISTS (SELECT 1 FROM track_file WHERE track_id = ?1)",
        )
        .db()?;
    for &tid in track_ids {
        stmt.execute(params![tid, now]).db()?;
    }
    Ok(())
}

pub(super) fn sync_track_relations(
    tx: &Transaction<'_>,
    track_id: i64,
    album_id: Option<i64>,
    artists: &[String],
    album_artists: &[String],
    genres: &[String],
) -> Result<()> {
    for (pos, name) in artists.iter().enumerate() {
        let artist_id = upsert_artist(tx, name)?;
        tx.execute(
            "INSERT OR IGNORE INTO track_artist (track_id, artist_id, role, position)
             VALUES (?1, ?2, 'main', ?3)",
            params![track_id, artist_id, pos as i64],
        )
        .db()?;
        crate::browse::ensure_artist_index(tx, artist_id)?;
    }

    if let Some(aid) = album_id {
        let album_artist_names = if album_artists.is_empty() {
            artists
        } else {
            album_artists
        };
        for (pos, name) in album_artist_names.iter().enumerate() {
            let artist_id = upsert_artist(tx, name)?;
            tx.execute(
                "INSERT OR IGNORE INTO album_artist (album_id, artist_id, position)
                 VALUES (?1, ?2, ?3)",
                params![aid, artist_id, pos as i64],
            )
            .db()?;
            crate::browse::ensure_artist_index(tx, artist_id)?;
        }
    }

    crate::browse::ensure_album_index(tx, album_id)?;

    tx.execute(
        "DELETE FROM track_genre WHERE track_id = ?1",
        params![track_id],
    )
    .db()?;
    for name in genres {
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

    crate::browse::refresh_track_index(tx, track_id)?;
    Ok(())
}

pub(crate) fn upsert_artist(tx: &Transaction<'_>, name: &str) -> Result<i64> {
    tx.query_row(
        "INSERT INTO artist (name, sort_name, name_norm) VALUES (?1, ?2, ?3)
         ON CONFLICT (name_norm) DO UPDATE SET name = artist.name
         RETURNING id",
        params![name, sort_key(name), norm_key(name)],
        |r| r.get(0),
    )
    .db()
}

pub(crate) fn upsert_album(
    tx: &Transaction<'_>,
    title: &str,
    artist_line: &str,
    year: Option<i32>,
    now: i64,
) -> Result<i64> {
    tx.query_row(
        "INSERT INTO album (title, sort_title, title_norm, artist_line, artist_norm, year, created_at)
         VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7)
         ON CONFLICT (title_norm, artist_norm) DO UPDATE SET year = COALESCE(album.year, excluded.year)
         RETURNING id",
        params![
            title,
            sort_key(title),
            norm_key(title),
            artist_line,
            norm_key(artist_line),
            year,
            now
        ],
        |r| r.get(0),
    )
    .db()
}
