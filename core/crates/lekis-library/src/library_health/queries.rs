//! 重复检测与库健康 SQL 聚合查询、分页和状态记录。

use super::spectral::{analyze_lossless_file, safe_join_local};
use super::{
    DuplicateGroup, DuplicateTrack, FileHealthUpdate, HealthIssueKind, HealthScanFile,
    LibraryHealthEntry, LibraryHealthSummary, SpectralAnalysis,
};
use crate::db::DbResultExt;
use crate::Library;
use lekis_types::{AlbumId, AudioProps, Codec, LekisError, Result, SourceId, TrackId, TrackQuery};
use rusqlite::{params, OptionalExtension, Row};
use std::path::PathBuf;

/// 带 `best` CTE 的公共前缀：每首曲目取音质最高的文件。
const BEST_FILE_CTE: &str = "
WITH ranked AS (
  SELECT tf.track_id,
         COALESCE(f.path, tf.external_id, '') AS path,
         COALESCE(f.size, 0) AS size,
         f.audio_json,
         tf.quality_score,
         tf.source_id,
         ROW_NUMBER() OVER (
           PARTITION BY tf.track_id
           ORDER BY tf.quality_score DESC, COALESCE(f.size, 0) DESC,
                    COALESCE(f.path, ''), tf.source_id
         ) AS rn
  FROM track_file tf
  LEFT JOIN file f ON f.id = tf.file_id
),
best AS (
  SELECT t.id AS track_id, t.title, t.title_sort_key, t.artist_line,
         t.album_id, a.title AS album_title,
         COALESCE(t.artwork_id, a.artwork_id) AS effective_artwork_id,
         t.duration_ms, t.mbid_recording,
         COALESCE(r.path, '') AS path, COALESCE(r.size, 0) AS size,
         r.audio_json, COALESCE(r.quality_score, 0) AS quality_score,
         r.source_id
  FROM track t
  LEFT JOIN album a ON a.id = t.album_id
  LEFT JOIN ranked r ON r.track_id = t.id AND r.rn = 1
)
";

/// 重复检测的公共 CTE，末尾的 `groups` 只包含真正要报告的重复组。
///
/// 共享底层文件（多首曲目共用同一个 `file_id`）以及 CUE 分轨整轨文件
/// （带有 `cue_path` / `start_ms` / `end_ms`）不能参与单曲重复清理候选，
/// 防止删除其中一首曲目的低音质副本时连带毁掉同整轨里的其他曲目。
/// 同时排除缺少标题或时长未知（`duration_ms <= 0`）且无 MBID 的曲目，
/// 以及同一专辑下标签或文件名明确显示不同曲号 / 碟号的曲目（Issue #31）。
const DUPLICATE_CTE: &str = "
WITH file_usage AS (
  SELECT file_id,
         COUNT(DISTINCT track_id) AS track_count,
         MAX(CASE WHEN (cue_path IS NOT NULL AND TRIM(cue_path) <> '')
                       OR start_ms > 0
                       OR end_ms IS NOT NULL
                  THEN 1 ELSE 0 END) AS is_cue
  FROM track_file
  WHERE file_id IS NOT NULL
  GROUP BY file_id
),
ranked_files AS (
  SELECT f.id AS file_id, t.id AS track_id, t.title, t.title_sort_key,
         t.artist_line, t.album_id, a.title AS album_title, t.duration_ms,
         t.mbid_recording, t.track_no, t.disc_no,
         f.path, lekis_path_track_no(f.path) AS path_track_no,
         lekis_path_disc_no(f.path) AS path_disc_no,
         f.size, f.audio_json, tf.quality_score, tf.source_id,
         ROW_NUMBER() OVER (
           PARTITION BY f.id ORDER BY tf.quality_score DESC, t.id
         ) AS rn
  FROM file f
  JOIN file_usage fu ON fu.file_id = f.id
  JOIN track_file tf ON tf.file_id = f.id
  JOIN track t ON t.id = tf.track_id
  LEFT JOIN album a ON a.id = t.album_id
  WHERE fu.track_count = 1 AND fu.is_cue = 0
),
versions AS (
  SELECT file_id, track_id, title, title_sort_key, artist_line, album_id,
         album_title, duration_ms, mbid_recording, track_no, disc_no,
         path_track_no, path_disc_no,
         COALESCE(track_no, path_track_no) AS eff_track_no,
         CASE WHEN COALESCE(disc_no, path_disc_no) IS NULL
                   AND COALESCE(track_no, path_track_no) IS NULL
              THEN NULL
              WHEN COALESCE(disc_no, path_disc_no, 1) <= 0
              THEN 1
              ELSE COALESCE(disc_no, path_disc_no, 1) END AS eff_disc_no,
         path, size, audio_json, quality_score, source_id,
         'meta:' || lekis_norm(title) || char(31)
                 || lekis_norm(artist_line) || char(31)
                 || lekis_norm(COALESCE(album_title, '')) AS meta_key
  FROM ranked_files
  WHERE rn = 1
    AND (
      (lekis_norm(title) <> '' AND duration_ms > 0)
      OR NULLIF(TRIM(mbid_recording), '') IS NOT NULL
    )
),
marked AS (
  SELECT *,
         CASE WHEN meta_key = LAG(meta_key) OVER w
                   AND duration_ms - LAG(duration_ms) OVER w <= 2000
                   AND NOT (
                     eff_track_no IS NOT NULL
                     AND LAG(eff_track_no) OVER w IS NOT NULL
                     AND (
                       eff_track_no <> LAG(eff_track_no) OVER w
                       OR COALESCE(eff_disc_no, 1) <> COALESCE(LAG(eff_disc_no) OVER w, 1)
                     )
                   )
                   AND NOT (
                     eff_disc_no IS NOT NULL
                     AND LAG(eff_disc_no) OVER w IS NOT NULL
                     AND eff_disc_no <> LAG(eff_disc_no) OVER w
                   )
              THEN 0 ELSE 1 END AS is_new
  FROM versions
  WINDOW w AS (
    ORDER BY meta_key, duration_ms, COALESCE(eff_disc_no, 0),
             COALESCE(eff_track_no, 0), track_id, file_id
  )
),
grouped AS (
  SELECT *,
         SUM(is_new) OVER (
           ORDER BY meta_key, duration_ms, COALESCE(eff_disc_no, 0),
                    COALESCE(eff_track_no, 0), track_id, file_id
           ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
         ) AS grp
  FROM marked
),
groups AS (
  SELECT grp, COUNT(*) AS n,
         COUNT(DISTINCT NULLIF(TRIM(mbid_recording), '')) AS mbids,
         MIN(title_sort_key) AS sort_key,
         MIN(track_id) AS first_id
  FROM grouped
  GROUP BY grp
  HAVING COUNT(*) > 1
     AND COUNT(DISTINCT NULLIF(TRIM(mbid_recording), '')) <= 1
     AND COUNT(DISTINCT eff_track_no) <= 1
     AND COUNT(DISTINCT eff_disc_no) <= 1
)
";

/// 缺封面检测条件（仅限本地音乐与 NAS 文件系统源，排除插件与媒体服务器音源）。
const MISSING_COVER_SQL: &str = "
  b.effective_artwork_id IS NULL
  AND (
    NOT EXISTS (SELECT 1 FROM track_file tf WHERE tf.track_id = b.track_id)
    OR EXISTS (
      SELECT 1
      FROM track_file tf
      JOIN source s ON s.id = tf.source_id
      WHERE tf.track_id = b.track_id
        AND s.kind IN ('local', 'smb', 'web_dav', 'nfs', 'sftp')
    )
  )
";

/// 假无损的简单启发式（别名必须是 `b`，表示 [`BEST_FILE_CTE`] 的 `best`）。
const FAKE_LOSSLESS_SQL: &str = "
  ((b.audio_json IS NOT NULL AND json_valid(b.audio_json)
    AND json_extract(b.audio_json, '$.codec') IN
        ('flac', 'alac', 'wav', 'aiff', 'ape', 'wavpack', 'tta', 'dsd')
    AND COALESCE(json_extract(b.audio_json, '$.sample_rate'), 0) <= 44100
    AND COALESCE(json_extract(b.audio_json, '$.bitrate_kbps'), 0) > 0
    AND json_extract(b.audio_json, '$.bitrate_kbps') < 500)
   OR
   (b.duration_ms >= 60000 AND b.size > 0
    AND (b.size * 8 / b.duration_ms) < 500
    AND (lower(b.path) LIKE '%.flac' OR lower(b.path) LIKE '%.alac'
         OR lower(b.path) LIKE '%.wav' OR lower(b.path) LIKE '%.aiff'
         OR lower(b.path) LIKE '%.ape' OR lower(b.path) LIKE '%.wv'
         OR lower(b.path) LIKE '%.tta' OR lower(b.path) LIKE '%.dsf'
         OR lower(b.path) LIKE '%.dff')))
";

impl Library {
    /// 分页列出重复组（LIB-10）。
    pub async fn duplicate_groups(&self, offset: u32, limit: u32) -> Result<Vec<DuplicateGroup>> {
        validate_page(limit)?;
        let sql_groups = format!(
            "{DUPLICATE_CTE}
             SELECT grp FROM groups ORDER BY sort_key, first_id LIMIT ?1 OFFSET ?2"
        );
        let sql_members = format!(
            "{DUPLICATE_CTE}
             SELECT grp, track_id, title, artist_line, album_title, album_id,
                    duration_ms, mbid_recording, path, size, audio_json,
                    quality_score, source_id, meta_key
             FROM grouped
             WHERE grp IN (SELECT value FROM json_each(?1))
             ORDER BY grp, quality_score DESC, size DESC, track_id"
        );
        let groups = self
            .read(move |c| {
                let page_ids: Vec<i64> = {
                    let mut stmt = c.prepare_cached(&sql_groups).db()?;
                    let rows = stmt
                        .query_map(params![limit, offset], |r| r.get::<_, i64>(0))
                        .db()?;
                    rows.collect::<rusqlite::Result<Vec<_>>>().db()?
                };
                if page_ids.is_empty() {
                    return Ok(Vec::new());
                }
                let ids = serde_json::to_string(&page_ids)
                    .map_err(|e| LekisError::internal(format!("page ids: {e}")))?;
                let mut stmt = c.prepare_cached(&sql_members).db()?;
                let rows = stmt.query_map(params![ids], map_duplicate_member).db()?;
                let mut out: Vec<DuplicateGroup> = Vec::new();
                let mut current_grp: Option<i64> = None;
                for row in rows {
                    let (grp, track, meta_key) = row.db()?;
                    if current_grp != Some(grp) {
                        current_grp = Some(grp);
                        out.push(DuplicateGroup {
                            key: meta_key,
                            title: String::new(),
                            artist_line: String::new(),
                            album_title: None,
                            album_id: None,
                            mbid_recording: None,
                            keep_track_id: track.track_id,
                            tracks: Vec::new(),
                        });
                    }
                    if let Some(group) = out.last_mut() {
                        group.tracks.push(track);
                    }
                }
                for group in &mut out {
                    finish_duplicate_group(group);
                }
                Ok(out)
            })
            .await?;
        Ok(groups)
    }

    /// 重复组总数（分页 / 汇总卡用）。
    pub async fn duplicate_group_count(&self) -> Result<u64> {
        let sql = format!("{DUPLICATE_CTE} SELECT COUNT(*) FROM groups");
        self.read(move |c| {
            c.query_row(&sql, [], |r| r.get::<_, i64>(0))
                .db()
                .map(|n| n.max(0) as u64)
        })
        .await
    }

    /// 库健康汇总（LIB-11）。损坏 / 不可读数量来自最近一次健康扫描。
    pub async fn library_health_summary(&self) -> Result<LibraryHealthSummary> {
        let sql = format!(
            "{BEST_FILE_CTE}
             SELECT COUNT(*),
                    COALESCE(SUM(CASE WHEN {MISSING_COVER_SQL} THEN 1 ELSE 0 END), 0),
                    COALESCE(SUM(CASE WHEN NOT EXISTS (
                        SELECT 1 FROM lyrics l
                        WHERE l.track_id = b.track_id AND l.is_active = 1
                    ) THEN 1 ELSE 0 END), 0),
                    COALESCE(SUM(CASE WHEN TRIM(b.title) = '' OR TRIM(b.artist_line) = ''
                                     THEN 1 ELSE 0 END), 0),
                    COALESCE(SUM(CASE WHEN {FAKE_LOSSLESS_SQL} THEN 1 ELSE 0 END), 0)
             FROM best b"
        );
        let unreadable_sql = "SELECT COUNT(*) FROM file WHERE scan_state = 'error'".to_string();
        let duplicate_groups = self.duplicate_group_count().await?;
        self.read(move |c| {
            let (total, missing_cover, missing_lyrics, missing_tags, fake_lossless) = c
                .query_row(&sql, [], |r| {
                    Ok((
                        r.get::<_, i64>(0)?.max(0) as u64,
                        r.get::<_, i64>(1)?.max(0) as u64,
                        r.get::<_, i64>(2)?.max(0) as u64,
                        r.get::<_, i64>(3)?.max(0) as u64,
                        r.get::<_, i64>(4)?.max(0) as u64,
                    ))
                })
                .db()?;
            let unreadable_files = c
                .query_row(&unreadable_sql, [], |r| r.get::<_, i64>(0))
                .db()?
                .max(0) as u64;
            Ok(LibraryHealthSummary {
                total_tracks: total,
                duplicate_groups,
                missing_cover,
                missing_lyrics,
                missing_tags,
                fake_lossless,
                unreadable_files,
            })
        })
        .await
    }

    /// 某一类健康问题的条目数。
    pub async fn library_health_count(&self, kind: HealthIssueKind) -> Result<u64> {
        let sql = health_count_sql(kind);
        self.read(move |c| {
            c.query_row(&sql, [], |r| r.get::<_, i64>(0))
                .db()
                .map(|n| n.max(0) as u64)
        })
        .await
    }

    /// 按问题类型分页列出健康报告条目。
    pub async fn library_health_page(
        &self,
        kind: HealthIssueKind,
        offset: u32,
        limit: u32,
    ) -> Result<Vec<LibraryHealthEntry>> {
        validate_page(limit)?;
        let sql = health_page_sql(kind);
        let mut entries = self
            .read(move |c| {
                let mut stmt = c.prepare_cached(&sql).db()?;
                let rows = stmt
                    .query_map(params![limit, offset], |r| map_health_entry(kind, r))
                    .db()?;
                rows.collect::<rusqlite::Result<Vec<_>>>().db()
            })
            .await?;

        if kind == HealthIssueKind::FakeLossless && !entries.is_empty() {
            let local_paths = self
                .resolve_local_file_paths(entries.iter().map(|e| e.track_id).collect())
                .await
                .unwrap_or_default();
            if !local_paths.is_empty() {
                let analyzed = tokio::task::spawn_blocking(move || {
                    let mut map = std::collections::HashMap::new();
                    for (track_id, path) in local_paths {
                        if path.is_file() {
                            if let Ok(analysis) = analyze_lossless_file(&path) {
                                map.insert(track_id, analysis.summary);
                            }
                        }
                    }
                    map
                })
                .await
                .unwrap_or_default();
                for entry in &mut entries {
                    if let Some(summary) = analyzed.get(&entry.track_id) {
                        entry.detail = Some(summary.clone());
                    }
                }
            }
        }
        Ok(entries)
    }

    /// 对单首本地无损曲目运行纯 Rust FFT 频谱高频截止分析（LIB-11）。
    pub async fn verify_fake_lossless_spectrum(
        &self,
        track_id: TrackId,
    ) -> Result<Option<SpectralAnalysis>> {
        let local_paths = self.resolve_local_file_paths(vec![track_id]).await?;
        let Some((_, path)) = local_paths.into_iter().next() else {
            return Ok(None);
        };
        if !path.is_file() {
            return Ok(None);
        }
        tokio::task::spawn_blocking(move || analyze_lossless_file(&path).map(Some))
            .await
            .map_err(|e| LekisError::internal(format!("spectral analysis task failed: {e}")))?
    }

    /// 批量扫描本地无损曲目的频谱截断（可检出高码率 WAV/FLAC 封装的假无损）。
    pub async fn scan_fake_lossless_spectral(
        &self,
        limit: u32,
    ) -> Result<Vec<(TrackId, SpectralAnalysis)>> {
        validate_page(limit)?;
        let candidates: Vec<(TrackId, PathBuf)> = self
            .read(move |c| {
                let mut stmt = c
                    .prepare_cached(
                        "SELECT tf.track_id,
                                COALESCE(NULLIF(TRIM(s.root_path), ''), json_extract(s.addresses_json, '$[0]'), ''),
                                f.path
                         FROM track_file tf
                         JOIN file f ON f.id = tf.file_id
                         JOIN source s ON s.id = tf.source_id
                         WHERE s.kind = 'local'
                           AND f.scan_state <> 'error'
                           AND (
                             (f.audio_json IS NOT NULL AND json_valid(f.audio_json)
                              AND json_extract(f.audio_json, '$.codec') IN
                                  ('flac', 'alac', 'wav', 'aiff', 'ape', 'wavpack', 'tta'))
                             OR lower(f.path) LIKE '%.flac'
                             OR lower(f.path) LIKE '%.alac'
                             OR lower(f.path) LIKE '%.wav'
                             OR lower(f.path) LIKE '%.aiff'
                             OR lower(f.path) LIKE '%.aif'
                           )
                         GROUP BY tf.track_id
                         ORDER BY tf.track_id
                         LIMIT ?1",
                    )
                    .db()?;
                let rows = stmt
                    .query_map(params![limit], |r| {
                        Ok((
                            TrackId(r.get::<_, i64>(0)?),
                            r.get::<_, String>(1)?,
                            r.get::<_, String>(2)?,
                        ))
                    })
                    .db()?;
                let mut out = Vec::new();
                for row in rows {
                    let (id, root, rel) = row.db()?;
                    if let Some(full) = safe_join_local(&root, &rel) {
                        out.push((id, full));
                    }
                }
                Ok(out)
            })
            .await?;

        tokio::task::spawn_blocking(move || {
            let mut results = Vec::new();
            for (id, path) in candidates {
                if !path.is_file() {
                    continue;
                }
                if let Ok(analysis) = analyze_lossless_file(&path) {
                    if analysis.likely_fake_lossless {
                        results.push((id, analysis));
                    }
                }
            }
            results
        })
        .await
        .map_err(|e| LekisError::internal(format!("spectral scan task failed: {e}")))
    }

    pub(super) async fn resolve_local_file_paths(
        &self,
        track_ids: Vec<TrackId>,
    ) -> Result<Vec<(TrackId, PathBuf)>> {
        if track_ids.is_empty() {
            return Ok(Vec::new());
        }
        self.read(move |c| {
            let mut stmt = c
                .prepare_cached(
                    "SELECT COALESCE(NULLIF(TRIM(s.root_path), ''), json_extract(s.addresses_json, '$[0]'), ''),
                            f.path
                     FROM track_file tf
                     JOIN file f ON f.id = tf.file_id
                     JOIN source s ON s.id = tf.source_id
                     WHERE tf.track_id = ?1 AND s.kind = 'local'
                     ORDER BY tf.quality_score DESC, f.id
                     LIMIT 1",
                )
                .db()?;
            let mut out = Vec::new();
            for id in track_ids {
                let row: Option<(String, String)> = stmt
                    .query_row(params![id.0], |r| Ok((r.get(0)?, r.get(1)?)))
                    .optional()
                    .db()?;
                if let Some((root, rel)) = row {
                    if let Some(full) = safe_join_local(&root, &rel) {
                        out.push((id, full));
                    }
                }
            }
            Ok(out)
        })
        .await
    }

    /// 有已入库文件的音源（按 ID 排序）。
    pub async fn file_sources(&self) -> Result<Vec<SourceId>> {
        self.read(|c| {
            let mut stmt = c
                .prepare_cached("SELECT DISTINCT source_id FROM file ORDER BY source_id")
                .db()?;
            let rows = stmt.query_map([], |r| r.get::<_, i64>(0)).db()?;
            Ok(rows
                .collect::<rusqlite::Result<Vec<_>>>()
                .db()?
                .into_iter()
                .map(SourceId)
                .collect())
        })
        .await
    }

    /// 健康扫描时按源、按页读取文件路径。
    pub async fn files_for_health_scan(
        &self,
        source_id: SourceId,
        offset: u32,
        limit: u32,
    ) -> Result<Vec<HealthScanFile>> {
        validate_page(limit)?;
        self.read(move |c| {
            let mut stmt = c
                .prepare_cached(
                    "SELECT id, path FROM file
                     WHERE source_id = ?1
                     ORDER BY path, id
                     LIMIT ?2 OFFSET ?3",
                )
                .db()?;
            let rows = stmt
                .query_map(params![source_id.0, limit, offset], |r| {
                    Ok(HealthScanFile {
                        file_id: r.get(0)?,
                        path: r.get(1)?,
                    })
                })
                .db()?;
            rows.collect::<rusqlite::Result<Vec<_>>>().db()
        })
        .await
    }

    /// 写入一批健康扫描结果。
    pub async fn record_file_health(
        &self,
        results: Vec<(i64, Option<String>)>,
    ) -> Result<FileHealthUpdate> {
        if results.is_empty() {
            return Ok(FileHealthUpdate::default());
        }
        self.write(move |conn| {
            let tx = conn.transaction().db()?;
            let mut update = FileHealthUpdate::default();
            {
                let mut bad = tx
                    .prepare_cached(
                        "UPDATE file SET scan_state = 'error', scan_error = ?2
                         WHERE id = ?1 AND (scan_state <> 'error' OR scan_error IS NOT ?2)",
                    )
                    .db()?;
                let mut good = tx
                    .prepare_cached(
                        "UPDATE file SET scan_state = 'tagged', scan_error = NULL
                         WHERE id = ?1 AND scan_state = 'error'",
                    )
                    .db()?;
                for (file_id, error) in results {
                    match error {
                        Some(message) => {
                            update.marked += bad.execute(params![file_id, message]).db()? as u64;
                        }
                        None => {
                            update.cleared += good.execute(params![file_id]).db()? as u64;
                        }
                    }
                }
            }
            tx.commit().db()?;
            Ok(update)
        })
        .await
    }
}

fn validate_page(limit: u32) -> Result<()> {
    if limit == 0 || limit > TrackQuery::MAX_LIMIT {
        return Err(LekisError::invalid(format!(
            "limit must be 1..={}",
            TrackQuery::MAX_LIMIT
        )));
    }
    Ok(())
}

fn map_duplicate_member(r: &Row<'_>) -> rusqlite::Result<(i64, DuplicateTrack, String)> {
    let duration_ms = r.get::<_, i64>(6)?.max(0) as u64;
    let size = r.get::<_, i64>(9)?.max(0) as u64;
    let audio_json: Option<String> = r.get(10)?;
    let audio = audio_json
        .as_deref()
        .and_then(|s| serde_json::from_str::<AudioProps>(s).ok());
    let AudioDisplay {
        format,
        codec,
        bitrate_kbps,
        bit_depth,
        sample_rate,
    } = audio_fields(audio.as_ref());
    Ok((
        r.get(0)?,
        DuplicateTrack {
            track_id: TrackId(r.get(1)?),
            source_id: r.get::<_, Option<i64>>(12)?.map(SourceId),
            title: r.get(2)?,
            artist_line: r.get(3)?,
            album_title: r.get(4)?,
            album_id: r.get::<_, Option<i64>>(5)?.map(AlbumId),
            mbid_recording: r.get(7)?,
            path: r.get(8)?,
            duration_ms,
            size_bytes: size,
            format,
            codec,
            bitrate_kbps,
            bit_depth,
            sample_rate,
            quality_score: r.get::<_, i64>(11)?,
            suggested_keep: false,
        },
        r.get(13)?,
    ))
}

fn finish_duplicate_group(group: &mut DuplicateGroup) {
    if group.tracks.is_empty() {
        return;
    }
    let keep = group
        .tracks
        .iter()
        .enumerate()
        .max_by(|(_, a), (_, b)| {
            a.keep_rank()
                .cmp(&b.keep_rank())
                .then_with(|| b.track_id.0.cmp(&a.track_id.0))
        })
        .map(|(index, _)| index)
        .unwrap_or(0);
    for (index, track) in group.tracks.iter_mut().enumerate() {
        track.suggested_keep = index == keep;
    }
    let kept = &group.tracks[keep];
    group.keep_track_id = kept.track_id;
    group.title = kept.title.clone();
    group.artist_line = kept.artist_line.clone();
    group.album_title = kept.album_title.clone();
    group.album_id = kept.album_id;
    group.mbid_recording = kept.mbid_recording.clone();
}

fn map_health_entry(kind: HealthIssueKind, r: &Row<'_>) -> rusqlite::Result<LibraryHealthEntry> {
    let audio_json: Option<String> = r.get(7)?;
    let audio = audio_json
        .as_deref()
        .and_then(|s| serde_json::from_str::<AudioProps>(s).ok());
    let AudioDisplay {
        format,
        codec,
        bitrate_kbps,
        bit_depth,
        sample_rate,
    } = audio_fields(audio.as_ref());
    Ok(LibraryHealthEntry {
        kind,
        track_id: TrackId(r.get(0)?),
        title: r.get(1)?,
        artist_line: r.get(2)?,
        album_title: r.get(3)?,
        album_id: r.get::<_, Option<i64>>(4)?.map(AlbumId),
        source_id: r.get::<_, Option<i64>>(10)?.map(SourceId),
        path: r.get::<_, Option<String>>(5)?.unwrap_or_default(),
        format,
        codec,
        bitrate_kbps,
        bit_depth,
        sample_rate,
        size_bytes: r.get::<_, i64>(6)?.max(0) as u64,
        duration_ms: r.get::<_, i64>(8)?.max(0) as u64,
        detail: r.get(9)?,
    })
}

struct AudioDisplay {
    format: Option<String>,
    codec: Option<String>,
    bitrate_kbps: Option<u32>,
    bit_depth: Option<u8>,
    sample_rate: Option<u32>,
}

fn audio_fields(audio: Option<&AudioProps>) -> AudioDisplay {
    match audio {
        Some(a) => AudioDisplay {
            format: Some(a.quality_badge()),
            codec: Some(codec_name(&a.codec).to_string()),
            bitrate_kbps: a.bitrate_kbps,
            bit_depth: a.bit_depth,
            sample_rate: Some(a.sample_rate),
        },
        None => AudioDisplay {
            format: None,
            codec: None,
            bitrate_kbps: None,
            bit_depth: None,
            sample_rate: None,
        },
    }
}

fn codec_name(codec: &Codec) -> &'static str {
    match codec {
        Codec::Mp3 => "mp3",
        Codec::Aac => "aac",
        Codec::Alac => "alac",
        Codec::Flac => "flac",
        Codec::Wav => "wav",
        Codec::Aiff => "aiff",
        Codec::Vorbis => "vorbis",
        Codec::Opus => "opus",
        Codec::Ape => "ape",
        Codec::WavPack => "wavpack",
        Codec::Tta => "tta",
        Codec::Dsd => "dsd",
        Codec::Other(_) => "other",
    }
}

fn health_condition(kind: HealthIssueKind) -> &'static str {
    match kind {
        HealthIssueKind::MissingCover => MISSING_COVER_SQL,
        HealthIssueKind::MissingLyrics => {
            "NOT EXISTS (SELECT 1 FROM lyrics l WHERE l.track_id = b.track_id AND l.is_active = 1)"
        }
        HealthIssueKind::MissingTags => "TRIM(b.title) = '' OR TRIM(b.artist_line) = ''",
        HealthIssueKind::FakeLossless => FAKE_LOSSLESS_SQL,
        HealthIssueKind::Unreadable => "1 = 0",
    }
}

fn health_count_sql(kind: HealthIssueKind) -> String {
    match kind {
        HealthIssueKind::Unreadable => {
            "SELECT COUNT(*) FROM file WHERE scan_state = 'error'".to_string()
        }
        _ => format!(
            "{BEST_FILE_CTE} SELECT COUNT(*) FROM best b WHERE {}",
            health_condition(kind)
        ),
    }
}

fn health_page_sql(kind: HealthIssueKind) -> String {
    if kind == HealthIssueKind::Unreadable {
        return "SELECT t.id, t.title, t.artist_line, a.title, t.album_id,
                       COALESCE(f.path, tf.external_id, ''), COALESCE(f.size, 0),
                       f.audio_json, t.duration_ms, f.scan_error,
                       f.source_id
                FROM file f
                JOIN track_file tf ON tf.file_id = f.id
                JOIN track t ON t.id = tf.track_id
                LEFT JOIN album a ON a.id = t.album_id
                WHERE f.scan_state = 'error'
                GROUP BY f.id, t.id
                ORDER BY f.path, t.id
                LIMIT ?1 OFFSET ?2"
            .to_string();
    }
    format!(
        "{BEST_FILE_CTE}
         SELECT b.track_id, b.title, b.artist_line, b.album_title, b.album_id,
                b.path, b.size, b.audio_json, b.duration_ms, NULL,
                b.source_id
         FROM best b
         WHERE {}
         ORDER BY b.title_sort_key, b.track_id
         LIMIT ?1 OFFSET ?2",
        health_condition(kind)
    )
}
