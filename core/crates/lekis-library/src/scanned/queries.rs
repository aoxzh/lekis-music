//! 扫描辅助查询、共享索引导出（`scannable_files`）与原地标签补全（`hydrate_track_tags_in_place`）。

use super::file_ingest::{upsert_album, upsert_artist};
use super::orphan_gc::sweep_orphans;
use super::{json_err, quality_score, ScannedFile, ScannedTags, SidecarHydrateTarget};
use crate::db::DbResultExt;
use crate::normalize::sort_key;
use crate::Library;
use lekis_types::{now_ms, AudioProps, ReplayGain, Result, SourceId};
use rusqlite::{params, OptionalExtension};
use std::collections::{HashMap, HashSet};

impl Library {
    /// 列出某个音源在本地库中已记录的 `(path, size, mtime_ms)`（增量扫描兜底用）。
    pub async fn source_file_index(&self, source_id: SourceId) -> Result<Vec<(String, u64, i64)>> {
        self.read(move |conn| {
            let mut stmt = conn
                .prepare_cached("SELECT path, size, mtime_ms FROM file WHERE source_id = ?1")
                .db()?;
            let rows = stmt
                .query_map(params![source_id.0], |r| {
                    Ok((
                        r.get::<_, String>(0)?,
                        r.get::<_, i64>(1)?.max(0) as u64,
                        r.get::<_, i64>(2)?,
                    ))
                })
                .db()?;
            rows.collect::<std::result::Result<Vec<_>, _>>().db()
        })
        .await
    }

    /// 列出某个音源下 `dir` 目录（不含更深子目录）中已入库文件的相对路径集合，
    /// 以及 `dir` 下已包含任意已入库文件的直属子文件夹名集合。
    pub async fn imported_in_dir(
        &self,
        source_id: SourceId,
        dir: &str,
    ) -> Result<(HashSet<String>, HashSet<String>)> {
        let dir = dir.trim_matches('/').to_string();
        let (prefix, lo, hi) = if dir.is_empty() {
            (String::new(), String::new(), char::MAX.to_string())
        } else {
            let p = format!("{dir}/");
            (p.clone(), p, format!("{dir}0"))
        };
        self.read(move |conn| {
            let mut stmt = conn
                .prepare_cached(
                    "SELECT f.path
                       FROM file f
                       JOIN track_file tf ON tf.file_id = f.id
                      WHERE f.source_id = ?1 AND f.path > ?2 AND f.path < ?3",
                )
                .db()?;
            let rows = stmt
                .query_map(params![source_id.0, lo, hi], |r| r.get::<_, String>(0))
                .db()?;
            let mut files = HashSet::new();
            let mut folders = HashSet::new();
            for row in rows {
                let path = row.db()?;
                let Some(rest) = path.strip_prefix(&prefix) else {
                    continue;
                };
                match rest.split_once('/') {
                    Some((child, _)) if !child.is_empty() => {
                        folders.insert(child.to_string());
                    }
                    Some(_) => {}
                    None => {
                        files.insert(path);
                    }
                }
            }
            Ok((files, folders))
        })
        .await
    }

    /// 按 `(source_id, path)` 批量查询已入库文件对应的首个 `TrackId`。
    pub async fn find_track_ids_by_paths(
        &self,
        source_id: SourceId,
        paths: Vec<String>,
    ) -> Result<HashMap<String, lekis_types::TrackId>> {
        if paths.is_empty() {
            return Ok(HashMap::new());
        }
        self.read(move |conn| {
            let mut stmt = conn
                .prepare_cached(
                    "SELECT tf.track_id
                       FROM file f
                       JOIN track_file tf ON tf.file_id = f.id
                      WHERE f.source_id = ?1 AND f.path = ?2
                      ORDER BY tf.track_id
                      LIMIT 1",
                )
                .db()?;
            let mut found = HashMap::new();
            for path in paths {
                if let Some(tid) = stmt
                    .query_row(params![source_id.0, &path], |r| r.get::<_, i64>(0))
                    .optional()
                    .db()?
                {
                    found.insert(path, lekis_types::TrackId(tid));
                }
            }
            Ok(found)
        })
        .await
    }

    /// 检查 `source_id` 的 `dir` 目录（不含子目录）中是否存在不属于 `album_id` 的曲目。
    pub async fn dir_has_other_album(
        &self,
        source_id: SourceId,
        dir: &str,
        album_id: lekis_types::AlbumId,
    ) -> Result<bool> {
        let dir = dir.trim_matches('/').to_string();
        self.read(move |conn| {
            let exists: bool = if dir.is_empty() {
                conn.query_row(
                    "SELECT EXISTS(
                       SELECT 1
                         FROM file f
                         JOIN track_file tf ON tf.file_id = f.id
                         JOIN track t ON t.id = tf.track_id
                        WHERE f.source_id = ?1
                          AND instr(f.path, '/') = 0
                          AND (t.album_id IS NULL OR t.album_id != ?2)
                     )",
                    params![source_id.0, album_id.0],
                    |r| r.get(0),
                )
                .db()?
            } else {
                let lo = format!("{dir}/");
                let hi = format!("{dir}0");
                conn.query_row(
                    "SELECT EXISTS(
                       SELECT 1
                         FROM file f
                         JOIN track_file tf ON tf.file_id = f.id
                         JOIN track t ON t.id = tf.track_id
                        WHERE f.source_id = ?1
                          AND f.path > ?2
                          AND f.path < ?3
                          AND instr(substr(f.path, length(?2) + 1), '/') = 0
                          AND (t.album_id IS NULL OR t.album_id != ?4)
                     )",
                    params![source_id.0, lo, hi, album_id.0],
                    |r| r.get(0),
                )
                .db()?
            };
            Ok(exists)
        })
        .await
    }

    /// 列出某文件系统源下需要检查侧车歌词 / `.lekis-meta.json` 的普通曲目文件（排除 CUE 分轨）。
    pub async fn sidecar_hydrate_targets(
        &self,
        source_id: SourceId,
        limit: Option<usize>,
    ) -> Result<Vec<SidecarHydrateTarget>> {
        self.read(move |conn| {
            let map_row = |r: &rusqlite::Row<'_>| {
                Ok(SidecarHydrateTarget {
                    track_id: lekis_types::TrackId(r.get(0)?),
                    path: r.get(1)?,
                    has_active_lyrics: r.get(2)?,
                    lyrics_offset_ms: r.get::<_, i64>(3)? as i32,
                    has_overlay: r.get(4)?,
                    has_tag_overrides: r.get(5)?,
                })
            };
            const BASE_SQL: &str = "SELECT t.id,
                                f.path,
                                EXISTS(
                                  SELECT 1 FROM lyrics l
                                   WHERE l.track_id = t.id AND l.is_active = 1
                                ) AS has_lyrics,
                                COALESCE(
                                  (SELECT l.offset_ms FROM lyrics l
                                    WHERE l.track_id = t.id AND l.is_active = 1
                                    ORDER BY l.created_at DESC, l.id DESC LIMIT 1),
                                  0
                                ) AS lyrics_offset_ms,
                                (t.overlay_json IS NOT NULL AND t.overlay_json != '') AS has_overlay,
                                (t.tag_overrides_json IS NOT NULL AND t.tag_overrides_json != '') AS has_tag_overrides
                           FROM file f
                           JOIN track_file tf ON tf.file_id = f.id
                           JOIN track t ON t.id = tf.track_id
                          WHERE tf.source_id = ?1
                            AND (tf.cue_path IS NULL OR tf.cue_path = '')
                            AND f.path != ''
                          ORDER BY f.path, t.id";
            if let Some(limit) = limit {
                let sql = format!("{BASE_SQL} LIMIT ?2");
                let mut stmt = conn.prepare_cached(&sql).db()?;
                let out = stmt
                    .query_map(params![source_id.0, limit as i64], map_row)
                    .db()?
                    .collect::<std::result::Result<Vec<_>, _>>()
                    .db()?;
                Ok(out)
            } else {
                let mut stmt = conn.prepare_cached(BASE_SQL).db()?;
                let out = stmt
                    .query_map(params![source_id.0], map_row)
                    .db()?
                    .collect::<std::result::Result<Vec<_>, _>>()
                    .db()?;
                Ok(out)
            }
        })
        .await
    }

    /// 这个音源里需要重读的文件路径：
    /// - 曲目时长为 0 或标题为空；
    /// - 升级自旧版本时非 CUE 文件在同一音源下共享同一个 `track_id`（`COUNT(*) > 1`）；
    /// - 或同专辑同名碰撞里缺少 `track_no` 但文件名带前导曲号的文件（Issue #31）。
    pub async fn zero_duration_paths(&self, source_id: SourceId) -> Result<Vec<String>> {
        self.read(move |conn| {
            let mut stmt = conn
                .prepare_cached(
                    "SELECT DISTINCT f.path FROM file f
                     JOIN track_file tf ON tf.file_id = f.id
                     JOIN track t ON t.id = tf.track_id
                     WHERE f.source_id = ?1
                       AND (
                         t.duration_ms <= 0
                         OR TRIM(t.title) = ''
                         OR (
                           (tf.cue_path IS NULL OR TRIM(tf.cue_path) = '')
                           AND tf.start_ms = 0
                           AND tf.end_ms IS NULL
                           AND (
                             EXISTS (
                               SELECT 1
                               FROM track_file tf2
                               WHERE tf2.track_id = tf.track_id
                                 AND tf2.source_id = tf.source_id
                                 AND tf2.file_id IS NOT NULL
                                 AND tf2.file_id <> tf.file_id
                                 AND (tf2.cue_path IS NULL OR TRIM(tf2.cue_path) = '')
                                 AND tf2.start_ms = 0
                                 AND tf2.end_ms IS NULL
                             )
                             OR (
                               t.track_no IS NULL
                               AND lekis_path_track_no(f.path) IS NOT NULL
                               AND EXISTS (
                                 SELECT 1
                                 FROM track t2
                                 JOIN track_file tf3 ON tf3.track_id = t2.id
                                 WHERE t2.id <> t.id
                                   AND tf3.source_id = tf.source_id
                                   AND COALESCE(t2.album_id, -1) = COALESCE(t.album_id, -1)
                                   AND lekis_norm(t2.title) = lekis_norm(t.title)
                                   AND lekis_norm(t2.artist_line) = lekis_norm(t.artist_line)
                                   AND (tf3.cue_path IS NULL OR TRIM(tf3.cue_path) = '')
                                   AND tf3.start_ms = 0
                                   AND tf3.end_ms IS NULL
                               )
                             )
                           )
                         )
                       )",
                )
                .db()?;
            let rows = stmt
                .query_map(params![source_id.0], |r| r.get::<_, String>(0))
                .db()?;
            rows.collect::<std::result::Result<Vec<_>, _>>().db()
        })
        .await
    }

    /// 读出一个音源下所有已入库文件及其标签（写 NAS 共享索引用，LIB-05）。
    pub async fn scannable_files(&self, source_id: SourceId) -> Result<Vec<ScannedFile>> {
        self.read(move |c| {
            let mut stmt = c
                .prepare_cached(
                    "SELECT f.id, f.path, f.size, f.mtime_ms, f.audio_json,
                            t.title, a.title, t.track_no, t.disc_no, t.year,
                            t.duration_ms, t.mbid_recording, t.replaygain_json, f.content_sig
                     FROM file f
                     LEFT JOIN track_file tf ON tf.file_id = f.id
                     LEFT JOIN track t ON t.id = tf.track_id
                     LEFT JOIN album a ON a.id = t.album_id
                     WHERE f.source_id = ?1
                       AND (tf.cue_path IS NULL OR tf.cue_path = '')
                     ORDER BY f.path",
                )
                .db()?;
            let mut files: Vec<ScannedFile> = stmt
                .query_map(params![source_id.0], |r| {
                    let audio_json: Option<String> = r.get(4)?;
                    let replaygain_json: Option<String> = r.get(12)?;
                    let audio: Option<AudioProps> = audio_json
                        .as_deref()
                        .and_then(|s| serde_json::from_str(s).ok());
                    let replaygain: ReplayGain = replaygain_json
                        .as_deref()
                        .and_then(|s| serde_json::from_str(s).ok())
                        .unwrap_or_default();
                    let duration_ms = r.get::<_, Option<i64>>(10)?.unwrap_or(0).max(0) as u64;
                    Ok(ScannedFile {
                        source_id,
                        path: r.get(1)?,
                        size: r.get::<_, i64>(2)?.max(0) as u64,
                        mtime_ms: r.get(3)?,
                        tags: ScannedTags {
                            title: r.get::<_, Option<String>>(5)?.unwrap_or_default(),
                            artists: Vec::new(),
                            album: r.get(6)?,
                            album_artists: Vec::new(),
                            track_no: r.get(7)?,
                            disc_no: r.get(8)?,
                            year: r.get(9)?,
                            genres: Vec::new(),
                            duration_ms,
                            mbid_recording: r.get(11)?,
                            audio,
                            replaygain,
                            content_sig: r.get(13)?,
                            ..Default::default()
                        },
                    })
                })
                .db()?
                .collect::<rusqlite::Result<Vec<_>>>()
                .db()?;

            files.sort_by(|a, b| a.path.cmp(&b.path));
            files.dedup_by(|a, b| a.path == b.path);
            if files.is_empty() {
                return Ok(files);
            }

            let mut artists: HashMap<String, Vec<String>> = HashMap::new();
            {
                let mut stmt = c
                    .prepare_cached(
                        "SELECT f.path, ar.name
                         FROM file f
                         JOIN track_file tf ON tf.file_id = f.id
                         JOIN track_artist ta ON ta.track_id = tf.track_id
                         JOIN artist ar ON ar.id = ta.artist_id
                         WHERE f.source_id = ?1 AND ta.role = 'main'
                         ORDER BY f.path, ta.position",
                    )
                    .db()?;
                let rows = stmt
                    .query_map(params![source_id.0], |r| {
                        Ok((r.get::<_, String>(0)?, r.get::<_, String>(1)?))
                    })
                    .db()?;
                for row in rows {
                    let (path, name) = row.db()?;
                    artists.entry(path).or_default().push(name);
                }
            }

            let mut album_artists: HashMap<String, Vec<String>> = HashMap::new();
            {
                let mut stmt = c
                    .prepare_cached(
                        "SELECT f.path, ar.name
                         FROM file f
                         JOIN track_file tf ON tf.file_id = f.id
                         JOIN track t ON t.id = tf.track_id
                         JOIN album_artist aa ON aa.album_id = t.album_id
                         JOIN artist ar ON ar.id = aa.artist_id
                         WHERE f.source_id = ?1
                         ORDER BY f.path, aa.position",
                    )
                    .db()?;
                let rows = stmt
                    .query_map(params![source_id.0], |r| {
                        Ok((r.get::<_, String>(0)?, r.get::<_, String>(1)?))
                    })
                    .db()?;
                for row in rows {
                    let (path, name) = row.db()?;
                    album_artists.entry(path).or_default().push(name);
                }
            }

            let mut genres: HashMap<String, Vec<String>> = HashMap::new();
            {
                let mut stmt = c
                    .prepare_cached(
                        "SELECT f.path, g.name
                         FROM file f
                         JOIN track_file tf ON tf.file_id = f.id
                         JOIN track_genre tg ON tg.track_id = tf.track_id
                         JOIN genre g ON g.id = tg.genre_id
                         WHERE f.source_id = ?1
                         ORDER BY f.path, g.name",
                    )
                    .db()?;
                let rows = stmt
                    .query_map(params![source_id.0], |r| {
                        Ok((r.get::<_, String>(0)?, r.get::<_, String>(1)?))
                    })
                    .db()?;
                for row in rows {
                    let (path, name) = row.db()?;
                    genres.entry(path).or_default().push(name);
                }
            }

            for file in &mut files {
                if let Some(list) = artists.remove(&file.path) {
                    file.tags.artists = list;
                }
                if let Some(list) = album_artists.remove(&file.path) {
                    file.tags.album_artists = list;
                }
                if let Some(list) = genres.remove(&file.path) {
                    file.tags.genres = list;
                }
            }
            Ok(files)
        })
        .await
    }

    /// 原地补全已入库曲目（如快速入库阶段仅按文件名生成的曲目）的真实音频标签，
    /// 不改变当前 `track.id`，避免打断正在播放的队列或 UI 引用。
    pub async fn hydrate_track_tags_in_place(
        &self,
        track_id: lekis_types::TrackId,
        source_id: SourceId,
        path: String,
        tags: ScannedTags,
    ) -> Result<bool> {
        self.write(move |conn| {
            let tx = conn.transaction().db()?;
            let exists: Option<i64> = tx
                .query_row(
                    "SELECT id FROM track WHERE id = ?1",
                    params![track_id.0],
                    |r| r.get(0),
                )
                .optional()
                .db()?;
            if exists.is_none() {
                return Ok(false);
            }
            let now = now_ms();
            let audio_json = tags
                .audio
                .as_ref()
                .map(serde_json::to_string)
                .transpose()
                .map_err(json_err)?;
            let replaygain_json = serde_json::to_string(&tags.replaygain).map_err(json_err)?;
            let quality_badge = tags.audio.as_ref().map(AudioProps::quality_badge);
            let artist_line = tags.artists.join(" / ");
            let album_artist_line = if tags.album_artists.is_empty() {
                artist_line.clone()
            } else {
                tags.album_artists.join(" / ")
            };
            let album_id = match &tags.album {
                Some(title) if !title.trim().is_empty() => Some(upsert_album(
                    &tx,
                    title,
                    &album_artist_line,
                    tags.year,
                    now,
                )?),
                _ => None,
            };

            tx.execute(
                "UPDATE track
                    SET title = ?2, title_sort_key = ?3, artist_line = ?4, album_id = ?5,
                        track_no = ?6, disc_no = ?7, year = ?8, duration_ms = ?9,
                        mbid_recording = COALESCE(?10, mbid_recording),
                        replaygain_json = ?11, quality_badge = ?12,
                        composer = COALESCE(?13, composer),
                        work = COALESCE(?14, work),
                        movement = COALESCE(?15, movement),
                        missing_since = NULL,
                        updated_at = ?16
                  WHERE id = ?1",
                params![
                    track_id.0,
                    tags.title,
                    sort_key(&tags.title),
                    artist_line,
                    album_id,
                    tags.track_no,
                    tags.disc_no,
                    tags.year,
                    tags.duration_ms as i64,
                    tags.mbid_recording,
                    replaygain_json,
                    quality_badge,
                    tags.composer,
                    tags.work,
                    tags.movement,
                    now,
                ],
            )
            .db()?;

            let score = quality_score(tags.audio.as_ref());
            if let Some(file_id) = tx
                .query_row(
                    "SELECT id FROM file WHERE source_id = ?1 AND path = ?2",
                    params![source_id.0, path],
                    |r| r.get::<_, i64>(0),
                )
                .optional()
                .db()?
            {
                tx.execute(
                    "UPDATE file
                        SET audio_json = ?2,
                            scan_state = 'tagged',
                            scan_error = NULL,
                            content_sig = COALESCE(?3, content_sig)
                      WHERE id = ?1",
                    params![file_id, audio_json, tags.content_sig],
                )
                .db()?;
                tx.execute(
                    "UPDATE track_file SET quality_score = ?3 WHERE track_id = ?1 AND file_id = ?2",
                    params![track_id.0, file_id, score],
                )
                .db()?;
            }

            tx.execute(
                "DELETE FROM track_artist WHERE track_id = ?1 AND role = 'main'",
                params![track_id.0],
            )
            .db()?;
            for (pos, name) in tags.artists.iter().enumerate() {
                if name.trim().is_empty() {
                    continue;
                }
                let artist_id = upsert_artist(&tx, name)?;
                tx.execute(
                    "INSERT OR IGNORE INTO track_artist (track_id, artist_id, role, position)
                     VALUES (?1, ?2, 'main', ?3)",
                    params![track_id.0, artist_id, pos as i64],
                )
                .db()?;
                crate::browse::ensure_artist_index(&tx, artist_id)?;
            }
            if let Some(aid) = album_id {
                for (pos, name) in tags.album_artists.iter().enumerate() {
                    if name.trim().is_empty() {
                        continue;
                    }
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
                params![track_id.0],
            )
            .db()?;
            for name in &tags.genres {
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
                    params![track_id.0, genre_id],
                )
                .db()?;
            }
            crate::browse::refresh_track_index(&tx, track_id.0)?;
            sweep_orphans(&tx)?;
            tx.commit().db()?;
            Ok(true)
        })
        .await
    }
}
