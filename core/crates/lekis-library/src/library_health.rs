//! 重复检测与库健康报告（LIB-10 / LIB-11）。
//!
//! 两件事都直接在 SQL 里聚合，只把当前页需要的行取回 Rust：
//! - 重复检测先按规范化元数据 + 2 秒时长窗口分组，再在 Rust 里给每一组挑保留版本；
//! - 健康报告按问题类型分页查询，缺失封面 / 歌词 / 标签不需要把音频文件读进内存。
//!
//! 规范化键由 [`crate::normalize::norm_key`] 提供，通过 SQLite 标量函数 `lekis_norm`
//! 注册到每个连接上（见 [`crate::db`]）。MusicBrainz Recording ID 优先：
//! 同一组里出现多个不同的 Recording ID 时，认为它们是不同录音，不报告为重复。

use crate::db::DbResultExt;
use crate::Library;
use lekis_types::{
    AlbumId, AudioProps, Codec, ErrorCode, LekisError, Result, SourceId, TrackId, TrackQuery,
};
use rusqlite::{params, OptionalExtension, Row};
use std::path::{Component, Path, PathBuf};

/// 时长容差（毫秒）。同一组内相邻版本的时长相差不超过这个值。
pub const DUPLICATE_DURATION_TOLERANCE_MS: i64 = 2_000;

/// 重复组里的一个版本。
#[derive(Debug, Clone, PartialEq)]
pub struct DuplicateTrack {
    /// 曲目 ID。
    pub track_id: TrackId,
    /// 这个版本来自哪个音源（服务器曲目没有本地文件时仍会有值）。
    pub source_id: Option<SourceId>,
    /// 标题（可能因标签差异与同组其他版本不同）。
    pub title: String,
    /// 艺人署名。
    pub artist_line: String,
    /// 专辑。
    pub album_title: Option<String>,
    /// 专辑 ID。
    pub album_id: Option<AlbumId>,
    /// MusicBrainz Recording ID（没有时为 `None`）。
    pub mbid_recording: Option<String>,
    /// 文件路径；服务器曲目可能是 external id 或空串。
    pub path: String,
    /// 时长（毫秒）。
    pub duration_ms: u64,
    /// 文件大小（字节；未知为 0）。
    pub size_bytes: u64,
    /// 供 UI 显示的音质标签（如 `FLAC 24/96`、`MP3 320`）。
    pub format: Option<String>,
    /// 编码名（`flac`、`mp3`……）；没有音频属性时为 `None`。
    pub codec: Option<String>,
    /// 平均码率（kbps）。
    pub bitrate_kbps: Option<u32>,
    /// 位深。
    pub bit_depth: Option<u8>,
    /// 采样率（Hz）。
    pub sample_rate: Option<u32>,
    /// 资料库音质分（SRC-13）。
    pub quality_score: i64,
    /// 是否是建议保留的版本。每组恰好一个。
    pub suggested_keep: bool,
}

impl DuplicateTrack {
    fn keep_rank(&self) -> (bool, i64, u8, u32, u32, u64) {
        (
            self.codec_is_lossless(),
            self.quality_score,
            self.bit_depth.unwrap_or(0),
            self.sample_rate.unwrap_or(0),
            self.bitrate_kbps.unwrap_or(0),
            self.size_bytes,
        )
    }

    fn codec_is_lossless(&self) -> bool {
        matches!(
            self.codec.as_deref(),
            Some("flac" | "alac" | "wav" | "aiff" | "ape" | "wavpack" | "tta" | "dsd")
        )
    }
}

/// 一组重复曲目。
#[derive(Debug, Clone, PartialEq)]
pub struct DuplicateGroup {
    /// 分组用的规范化键（不展示给用户）。
    pub key: String,
    /// 代表标题（取自建议保留的版本）。
    pub title: String,
    /// 代表艺人署名。
    pub artist_line: String,
    /// 代表专辑。
    pub album_title: Option<String>,
    /// 代表专辑 ID。
    pub album_id: Option<AlbumId>,
    /// 组内一致的 MusicBrainz Recording ID（没有或冲突时为 `None`）。
    pub mbid_recording: Option<String>,
    /// 建议保留的曲目。
    pub keep_track_id: TrackId,
    /// 组内所有版本，按音质从高到低排列。
    pub tracks: Vec<DuplicateTrack>,
}

/// 库健康问题类型。
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum HealthIssueKind {
    /// 曲目和专辑都没有封面。
    MissingCover,
    /// 没有生效歌词。
    MissingLyrics,
    /// 标题或艺人缺失。
    MissingTags,
    /// 扩展名 / 编码是无损，但码率或文件大小异常低。
    FakeLossless,
    /// 上次健康扫描时打不开或读不了的文件。
    Unreadable,
}

impl HealthIssueKind {
    /// 稳定的字符串形式（日志、测试用）。
    pub fn as_str(self) -> &'static str {
        match self {
            Self::MissingCover => "missing_cover",
            Self::MissingLyrics => "missing_lyrics",
            Self::MissingTags => "missing_tags",
            Self::FakeLossless => "fake_lossless",
            Self::Unreadable => "unreadable",
        }
    }

    /// 从稳定字符串解析（不用 `FromStr`，避免和标准 trait 混淆）。
    pub fn parse(value: &str) -> Option<Self> {
        match value {
            "missing_cover" => Some(Self::MissingCover),
            "missing_lyrics" => Some(Self::MissingLyrics),
            "missing_tags" => Some(Self::MissingTags),
            "fake_lossless" => Some(Self::FakeLossless),
            "unreadable" => Some(Self::Unreadable),
            _ => None,
        }
    }
}

/// 库健康汇总。
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct LibraryHealthSummary {
    /// 曲目总数。
    pub total_tracks: u64,
    /// 重复组数量。
    pub duplicate_groups: u64,
    /// 缺封面的曲目数。
    pub missing_cover: u64,
    /// 缺歌词的曲目数。
    pub missing_lyrics: u64,
    /// 缺标题或艺人的曲目数。
    pub missing_tags: u64,
    /// 疑似假无损的曲目数。
    pub fake_lossless: u64,
    /// 扫描标记为不可读的文件数。
    pub unreadable_files: u64,
}

/// 健康报告里的一条。
#[derive(Debug, Clone, PartialEq)]
pub struct LibraryHealthEntry {
    /// 问题类型。
    pub kind: HealthIssueKind,
    /// 曲目 ID。
    pub track_id: TrackId,
    /// 标题。
    pub title: String,
    /// 艺人署名。
    pub artist_line: String,
    /// 专辑。
    pub album_title: Option<String>,
    /// 专辑 ID。
    pub album_id: Option<AlbumId>,
    /// 音源。
    pub source_id: Option<SourceId>,
    /// 文件路径。
    pub path: String,
    /// 音质标签。
    pub format: Option<String>,
    /// 编码名。
    pub codec: Option<String>,
    /// 平均码率（kbps）。
    pub bitrate_kbps: Option<u32>,
    /// 位深。
    pub bit_depth: Option<u8>,
    /// 采样率（Hz）。
    pub sample_rate: Option<u32>,
    /// 文件大小（字节）。
    pub size_bytes: u64,
    /// 时长（毫秒）。
    pub duration_ms: u64,
    /// 额外说明（不可读文件的错误信息）。
    pub detail: Option<String>,
}

/// 健康扫描时按源分页读取的文件。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HealthScanFile {
    /// `file` 表 ID。
    pub file_id: i64,
    /// 相对音源根目录的路径。
    pub path: String,
}

/// 无损音频频谱截断分析结果（LIB-11 假无损检测）。
#[derive(Debug, Clone, PartialEq)]
pub struct SpectralAnalysis {
    /// 音频采样率（Hz）。
    pub sample_rate: u32,
    /// 实际参与平均频谱的有效（非静音）FFT 帧数。
    pub frames_analyzed: usize,
    /// 估算的有效高频截止频率（Hz）。
    pub estimated_cutoff_hz: u32,
    /// 中频参考带（2–10 kHz）平均功率（dBFS）。
    pub mid_band_db: f32,
    /// 中高频带（10–15 kHz）平均功率（dBFS）。
    pub upper_mid_db: f32,
    /// 高频带（16.5–20.5 kHz）平均功率（dBFS）。
    pub high_band_db: f32,
    /// 10–15 kHz 到 16.5–20.5 kHz 的能量断崖跌落（dB，正值越大说明截断越陡峭）。
    pub shelf_drop_db: f32,
    /// 频谱特征是否呈现明显的有损转码低通截断（疑似假无损）。
    pub likely_fake_lossless: bool,
    /// 适合展示或记录的简短诊断说明。
    pub summary: String,
}

/// 一批健康扫描结果写入后的统计。
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct FileHealthUpdate {
    /// 新标记为不可读的文件数。
    pub marked: u64,
    /// 从不可读恢复成正常的文件数。
    pub cleared: u64,
}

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
/// 同时排除缺少标题或时长未知（`duration_ms <= 0`，通常为标签解析兜底行）且无 MBID 的曲目，
/// 以及同一专辑下标签或文件名明确显示不同曲号 / 碟号的曲目，防止误报重复（Issue #31）。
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
         CASE WHEN meta_key = LAG(meta_key) OVER (
                      ORDER BY meta_key, duration_ms, track_id, file_id
                    )
                   AND duration_ms - LAG(duration_ms) OVER (
                      ORDER BY meta_key, duration_ms, track_id, file_id
                    ) <= 2000
              THEN 0 ELSE 1 END AS is_new
  FROM versions
),
grouped AS (
  SELECT *,
         SUM(is_new) OVER (
           ORDER BY meta_key, duration_ms, track_id, file_id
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
     AND (
       lekis_norm(COALESCE(MAX(album_title), '')) = ''
       OR (
         COUNT(DISTINCT track_no) <= 1
         AND COUNT(DISTINCT disc_no) <= 1
         AND COUNT(DISTINCT path_track_no) <= 1
         AND COUNT(DISTINCT path_disc_no) <= 1
       )
     )
)
";

/// 缺封面检测条件（仅限本地音乐与 NAS 文件系统源，排除插件与媒体服务器音源）。
/// 插件与媒体服务器有自己的封面拉取机制，不应被计入「缺封面」或送入本地补全队列。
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
    ///
    /// 按规范化标题 / 艺人 / 专辑分组，组内相邻版本时长相差不超过
    /// [`DUPLICATE_DURATION_TOLERANCE_MS`]；同一组有多个不同 MusicBrainz
    /// Recording ID 时视为不同录音，不报告。每组的保留版本在 Rust 里按
    /// 无损 > 音质分 > 位深 / 采样率 / 码率 > 文件大小挑选。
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
                    .map_err(|e| lekis_types::LekisError::internal(format!("page ids: {e}")))?;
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
    ///
    /// `Unreadable` 的条目来自 `file.scan_state = 'error'`，需要先调用
    /// [`Library::record_file_health`] 或由核心的 `scan_library_health` 写入。
    /// `FakeLossless` 先由快速 SQL 码率预筛，对本地磁盘上实际存在的无损文件再追加
    /// 纯 Rust FFT 高频截止频谱核验（结果写入 `detail`）。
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
    ///
    /// 远程曲目或本地文件不存在时返回 `Ok(None)`。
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

    /// 批量扫描本地无损曲目的频谱截断（可检出高码率 WAV/FLAC 封装的假无损，不受低码率预筛限制）。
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

    async fn resolve_local_file_paths(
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
    ///
    /// `results` 是 `(file_id, None)` 表示读取成功，`(file_id, Some(error))`
    /// 表示打不开 / 读不了。成功只清除之前留下的错误状态，不会覆盖正常标签状态。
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
        return Err(lekis_types::LekisError::invalid(format!(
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

// ---------------------------------------------------------------------------
// 纯 Rust FFT 频谱高频截断分析器（LIB-11 假无损核验）
// ---------------------------------------------------------------------------

/// FFT 窗长（44.1 kHz 下每 bin 约 10.77 Hz 分辨率，足以分辨 16/18/19.5 kHz 砖墙滤波）。
const SPECTRUM_FFT_SIZE: usize = 4096;
/// 最多分析的活跃（非静音）重叠帧数（50% 重叠下约 2.2 秒有效音乐片段）。
const MAX_SPECTRUM_FRAMES: usize = 48;
/// 单帧有效信号 RMS 门槛（低于 -55 dBFS 视为静音 / 淡入段，不纳入统计）。
const MIN_ACTIVE_FRAME_RMS: f32 = 0.001_778; // 10^(-55/20)
/// 解码读取的最大单声道采样数上限（约 8 秒 @ 44.1 kHz，避免整首 10 分钟曲目耗尽时间）。
const MAX_DECODE_SAMPLES: usize = 44_100 * 8;
/// 功率对数换算底噪下限（-120 dBFS）。
const POWER_FLOOR: f64 = 1e-12;

fn safe_join_local(root: &str, relative: &str) -> Option<PathBuf> {
    if root.trim().is_empty() {
        return None;
    }
    let rel = Path::new(relative);
    if rel.is_absolute()
        || rel.components().any(|c| {
            matches!(
                c,
                Component::ParentDir | Component::RootDir | Component::Prefix(_)
            )
        })
    {
        return None;
    }
    Some(Path::new(root).join(rel))
}

/// 解码本地无损音频文件并运行 FFT 高频截止分析（LIB-11）。
pub fn analyze_lossless_file(path: &Path) -> Result<SpectralAnalysis> {
    use symphonia::core::codecs::audio::AudioDecoderOptions;
    use symphonia::core::errors::Error as SymphoniaError;
    use symphonia::core::formats::probe::Hint;
    use symphonia::core::formats::{FormatOptions, TrackType};
    use symphonia::core::io::{MediaSourceStream, MediaSourceStreamOptions};
    use symphonia::core::meta::MetadataOptions;

    let file = std::fs::File::open(path).map_err(|e| {
        LekisError::new(
            ErrorCode::Io,
            format!("无法打开音频文件进行频谱分析（{}）：{e}", path.display()),
        )
    })?;
    let mss = MediaSourceStream::new(Box::new(file), MediaSourceStreamOptions::default());
    let mut hint = Hint::new();
    if let Some(ext) = path.extension().and_then(|e| e.to_str()) {
        hint.with_extension(ext);
    }

    let mut format = symphonia::default::get_probe()
        .probe(
            &hint,
            mss,
            FormatOptions::default(),
            MetadataOptions::default(),
        )
        .map_err(|e| {
            LekisError::new(
                ErrorCode::Decode,
                format!("频谱分析探测音频格式失败（{}）：{e}", path.display()),
            )
        })?;
    let (track_id, codec_params) = {
        let track = format
            .default_track(TrackType::Audio)
            .ok_or_else(|| LekisError::new(ErrorCode::Decode, "音频文件没有可解码音轨"))?;
        let params = track
            .codec_params
            .as_ref()
            .and_then(|p| p.audio())
            .ok_or_else(|| LekisError::new(ErrorCode::Decode, "音频轨缺少编码参数"))?
            .clone();
        (track.id, params)
    };
    let mut decoder = symphonia::default::get_codecs()
        .make_audio_decoder(&codec_params, &AudioDecoderOptions::default())
        .map_err(|e| LekisError::new(ErrorCode::Decode, format!("创建频谱解码器失败：{e}")))?;

    let mut actual_rate = decoder
        .codec_params()
        .sample_rate
        .or(codec_params.sample_rate)
        .unwrap_or(0);
    let mut mono = Vec::with_capacity(SPECTRUM_FFT_SIZE * 8);
    let mut scratch: Vec<f32> = Vec::new();
    let mut active_samples = 0usize;
    let needed_active = SPECTRUM_FFT_SIZE * (MAX_SPECTRUM_FRAMES / 2 + 2);

    while mono.len() < MAX_DECODE_SAMPLES && active_samples < needed_active {
        let packet = match format.next_packet() {
            Ok(Some(pkt)) => pkt,
            Ok(None) => break,
            Err(SymphoniaError::ResetRequired) => {
                decoder.reset();
                continue;
            }
            Err(_) => break,
        };
        if packet.track_id != track_id {
            continue;
        }
        let decoded = match decoder.decode(&packet) {
            Ok(buf) => buf,
            Err(SymphoniaError::DecodeError(_)) => continue,
            Err(_) => break,
        };
        if decoded.frames() == 0 {
            continue;
        }
        let spec_rate = decoded.spec().rate();
        if actual_rate == 0 && spec_rate > 0 {
            actual_rate = spec_rate;
        }
        let channels = decoded.spec().channels().count().max(1);
        let total = decoded.samples_interleaved();
        scratch.resize(total, 0.0);
        decoded.copy_to_slice_interleaved(scratch.as_mut_slice());
        let frames = total / channels;
        for f in 0..frames {
            let mut sum = 0.0f32;
            for ch in 0..channels {
                sum += scratch[f * channels + ch];
            }
            let sample = sum / (channels as f32);
            if sample.abs() >= MIN_ACTIVE_FRAME_RMS {
                active_samples += 1;
            }
            mono.push(sample);
            if mono.len() >= MAX_DECODE_SAMPLES {
                break;
            }
        }
    }

    if actual_rate == 0 {
        return Err(LekisError::new(
            ErrorCode::Decode,
            "无法确定音频采样率，跳过频谱分析",
        ));
    }
    Ok(analyze_pcm_spectrum(&mono, actual_rate))
}

/// 对单声道归一化 PCM 样本（`[-1.0, 1.0]`）运行 Welch 平均功率谱与高频砖墙截断检测。
pub fn analyze_pcm_spectrum(samples: &[f32], sample_rate: u32) -> SpectralAnalysis {
    let nyquist = sample_rate / 2;
    if sample_rate < 44_100 || samples.len() < SPECTRUM_FFT_SIZE {
        return SpectralAnalysis {
            sample_rate,
            frames_analyzed: 0,
            estimated_cutoff_hz: nyquist,
            mid_band_db: -120.0,
            upper_mid_db: -120.0,
            high_band_db: -120.0,
            shelf_drop_db: 0.0,
            likely_fake_lossless: false,
            summary: format!("采样率 {sample_rate} Hz 或有效长度不足，未触发频谱截断判定"),
        };
    }

    // 预计算 Hann 窗与窗能量归一化系数。
    let mut window = vec![0.0f64; SPECTRUM_FFT_SIZE];
    let mut win_energy = 0.0f64;
    let denom = (SPECTRUM_FFT_SIZE - 1) as f64;
    for (i, w) in window.iter_mut().enumerate() {
        let val = 0.5 * (1.0 - (2.0 * std::f64::consts::PI * (i as f64) / denom).cos());
        *w = val;
        win_energy += val * val;
    }

    let half_bins = SPECTRUM_FFT_SIZE / 2 + 1;
    let mut avg_power = vec![0.0f64; half_bins];
    let mut re = vec![0.0f64; SPECTRUM_FFT_SIZE];
    let mut im = vec![0.0f64; SPECTRUM_FFT_SIZE];

    let hop = SPECTRUM_FFT_SIZE / 2;
    let mut frames_analyzed = 0usize;
    let mut pos = 0usize;
    while pos + SPECTRUM_FFT_SIZE <= samples.len() && frames_analyzed < MAX_SPECTRUM_FRAMES {
        let frame = &samples[pos..pos + SPECTRUM_FFT_SIZE];
        pos += hop;

        let mut rms_acc = 0.0f64;
        for &s in frame {
            let v = f64::from(s);
            rms_acc += v * v;
        }
        let rms = (rms_acc / (SPECTRUM_FFT_SIZE as f64)).sqrt() as f32;
        if rms < MIN_ACTIVE_FRAME_RMS {
            continue;
        }

        for i in 0..SPECTRUM_FFT_SIZE {
            re[i] = f64::from(frame[i]) * window[i];
            im[i] = 0.0;
        }
        fft_radix2_in_place(&mut re, &mut im);

        let scale = 2.0 / (win_energy * (SPECTRUM_FFT_SIZE as f64));
        for k in 0..half_bins {
            let p = (re[k] * re[k] + im[k] * im[k]) * scale;
            avg_power[k] += p;
        }
        frames_analyzed += 1;
    }

    if frames_analyzed == 0 {
        return SpectralAnalysis {
            sample_rate,
            frames_analyzed: 0,
            estimated_cutoff_hz: nyquist,
            mid_band_db: -120.0,
            upper_mid_db: -120.0,
            high_band_db: -120.0,
            shelf_drop_db: 0.0,
            likely_fake_lossless: false,
            summary: "音轨有效信号过弱，未触发频谱截断判定".to_string(),
        };
    }

    for p in &mut avg_power {
        *p /= frames_analyzed as f64;
    }

    let bin_hz = (sample_rate as f64) / (SPECTRUM_FFT_SIZE as f64);
    let band_db = |lo_hz: f64, hi_hz: f64| -> f32 {
        let lo = ((lo_hz / bin_hz).floor() as usize).clamp(1, half_bins - 1);
        let hi = ((hi_hz / bin_hz).ceil() as usize).clamp(lo + 1, half_bins);
        let sum: f64 = avg_power[lo..hi].iter().sum();
        let mean = (sum / ((hi - lo) as f64)).max(POWER_FLOOR);
        (10.0 * mean.log10()) as f32
    };

    let mid_band_db = band_db(2_000.0, 10_000.0);
    let upper_mid_db = band_db(10_000.0, 15_000.0);
    let high_hi = f64::from(nyquist.saturating_sub(500).min(20_500));
    let high_band_db = band_db(16_500.0, high_hi.max(17_000.0));
    let shelf_drop_db = upper_mid_db - high_band_db;

    // 从 12 kHz 到 min(22 kHz, nyquist - 500 Hz) 按 500 Hz 步长找最高有效能量带。
    let cutoff_threshold = (upper_mid_db - 26.0).max(-85.0);
    let scan_top = nyquist.saturating_sub(500).min(22_000);
    let mut estimated_cutoff_hz = 12_000u32;
    let mut f = 12_000u32;
    while f + 500 <= scan_top {
        let b_db = band_db(f64::from(f), f64::from(f + 500));
        if b_db >= cutoff_threshold {
            estimated_cutoff_hz = f + 500;
        }
        f += 500;
    }

    // 仅当中高频段（10-15 kHz）确实存在充分音乐能量时才判断高频砖墙断崖，
    // 防止对原本就没有高频成分的老录音 / 独奏低音乐器误报。
    let has_upper_mid_content = upper_mid_db > -65.0 && upper_mid_db > mid_band_db - 28.0;
    let likely_fake_lossless = has_upper_mid_content
        && shelf_drop_db >= 24.0
        && high_band_db <= -68.0
        && estimated_cutoff_hz <= 19_500;

    let summary = if likely_fake_lossless {
        format!(
            "频谱核验：高频在约 {:.1} kHz 处存在砖墙截断（跌落 {:.1} dB），疑似有损转码假无损",
            f64::from(estimated_cutoff_hz) / 1000.0,
            shelf_drop_db
        )
    } else {
        format!(
            "频谱核验：高频延伸至约 {:.1} kHz（10-15k vs 16.5-20.5k 差值 {:.1} dB）",
            f64::from(estimated_cutoff_hz) / 1000.0,
            shelf_drop_db
        )
    };

    SpectralAnalysis {
        sample_rate,
        frames_analyzed,
        estimated_cutoff_hz,
        mid_band_db,
        upper_mid_db,
        high_band_db,
        shelf_drop_db,
        likely_fake_lossless,
        summary,
    }
}

/// 纯 Rust 原地基-2 Cooley-Tukey 迭代 FFT（要求 `re.len() == im.len()` 且为 2 的幂）。
fn fft_radix2_in_place(re: &mut [f64], im: &mut [f64]) {
    let n = re.len();
    if n <= 1 || !n.is_power_of_two() || n != im.len() {
        return;
    }
    // 位反转重排。
    let mut j = 0usize;
    for i in 1..n {
        let mut bit = n >> 1;
        while j & bit != 0 {
            j ^= bit;
            bit >>= 1;
        }
        j ^= bit;
        if i < j {
            re.swap(i, j);
            im.swap(i, j);
        }
    }
    // 蝶形运算。
    let mut len = 2usize;
    while len <= n {
        let half = len >> 1;
        let angle = -2.0 * std::f64::consts::PI / (len as f64);
        let wlen_re = angle.cos();
        let wlen_im = angle.sin();
        let mut start = 0usize;
        while start < n {
            let mut w_re = 1.0f64;
            let mut w_im = 0.0f64;
            for k in 0..half {
                let u_idx = start + k;
                let v_idx = u_idx + half;
                let t_re = re[v_idx] * w_re - im[v_idx] * w_im;
                let t_im = re[v_idx] * w_im + im[v_idx] * w_re;
                re[v_idx] = re[u_idx] - t_re;
                im[v_idx] = im[u_idx] - t_im;
                re[u_idx] += t_re;
                im[u_idx] += t_im;
                let next_w_re = w_re * wlen_re - w_im * wlen_im;
                let next_w_im = w_re * wlen_im + w_im * wlen_re;
                w_re = next_w_re;
                w_im = next_w_im;
            }
            start += len;
        }
        len <<= 1;
    }
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod tests {
    use super::*;
    use crate::db::test_util::temp_library;
    use crate::{ScannedFile, ScannedTags};
    use lekis_types::{
        Codec, Lyrics, LyricsFormat, SourceConfig, SourceKind, TrackQuery, TrackSort,
    };
    use std::collections::BTreeMap;

    async fn source(lib: &Library) -> Result<SourceId> {
        lib.add_source(SourceConfig {
            id: None,
            kind: SourceKind::Local,
            name: "local".into(),
            addresses: vec![],
            root_path: "/music".into(),
            credential_ref: None,
            options: BTreeMap::new(),
            enabled: true,
        })
        .await
    }

    struct Seed<'a> {
        path: &'a str,
        title: &'a str,
        artist: &'a str,
        album: Option<&'a str>,
        duration_ms: u64,
        size: u64,
        mbid: Option<&'a str>,
        audio: Option<AudioProps>,
    }

    #[allow(clippy::too_many_arguments)]
    fn track<'a>(
        path: &'a str,
        title: &'a str,
        artist: &'a str,
        duration_ms: u64,
        codec: Codec,
        sample_rate: u32,
        bit_depth: Option<u8>,
        bitrate: Option<u32>,
        size: u64,
    ) -> Seed<'a> {
        let audio = AudioProps {
            codec,
            sample_rate,
            bit_depth,
            channels: 2,
            bitrate_kbps: bitrate,
        };
        Seed {
            path,
            title,
            artist,
            album: Some("叶惠美"),
            duration_ms,
            size,
            mbid: None,
            audio: Some(audio),
        }
    }

    async fn seed(lib: &Library, source: SourceId, files: Vec<Seed<'_>>) -> Result<()> {
        lib.upsert_scanned(
            files
                .into_iter()
                .map(|f| ScannedFile {
                    source_id: source,
                    path: f.path.into(),
                    size: f.size,
                    mtime_ms: 1,
                    tags: ScannedTags {
                        title: f.title.into(),
                        artists: if f.artist.is_empty() {
                            Vec::new()
                        } else {
                            vec![f.artist.into()]
                        },
                        album: f.album.map(str::to_string),
                        duration_ms: f.duration_ms,
                        mbid_recording: f.mbid.map(str::to_string),
                        audio: f.audio,
                        ..Default::default()
                    },
                })
                .collect(),
        )
        .await?;
        Ok(())
    }

    async fn row_id(lib: &Library, title: &str) -> Result<TrackId> {
        lib.list_track_rows(TrackQuery {
            sort: TrackSort::Title,
            offset: 0,
            limit: 100,
        })
        .await?
        .into_iter()
        .find(|r| r.title == title)
        .map(|r| r.id)
        .ok_or_else(|| lekis_types::LekisError::not_found(format!("track {title}")))
    }

    #[tokio::test]
    async fn empty_library_has_no_duplicates_or_problems() -> Result<()> {
        let lib = temp_library("health-empty")?;
        assert!(lib.duplicate_groups(0, 10).await?.is_empty());
        assert_eq!(lib.duplicate_group_count().await?, 0);
        let summary = lib.library_health_summary().await?;
        assert_eq!(summary, LibraryHealthSummary::default());
        assert!(lib
            .library_health_page(HealthIssueKind::MissingCover, 0, 10)
            .await?
            .is_empty());
        Ok(())
    }

    #[tokio::test]
    async fn duplicates_respect_metadata_duration_and_normalization() -> Result<()> {
        let lib = temp_library("health-duplicates")?;
        let src = source(&lib).await?;
        seed(
            &lib,
            src,
            vec![
                // 无损 + 24/96，应该保留。
                track(
                    "a/qingtian.flac",
                    "晴天",
                    "周杰伦",
                    200_000,
                    Codec::Flac,
                    96_000,
                    Some(24),
                    Some(2000),
                    30_000_000,
                ),
                // 有损，应该建议删除。
                track(
                    "b/qingtian.mp3",
                    "晴天",
                    "周杰伦",
                    201_500,
                    Codec::Mp3,
                    44_100,
                    None,
                    Some(320),
                    8_000_000,
                ),
                // 繁体 + 多余空白，规范化后仍是同一首。
                track(
                    "c/qingtian.flac",
                    "晴天 ",
                    "周杰倫",
                    200_500,
                    Codec::Flac,
                    44_100,
                    Some(16),
                    Some(900),
                    25_000_000,
                ),
                // 时长差 5 秒，不并进上面那组。
                track(
                    "d/qingtian-live.flac",
                    "晴天",
                    "周杰伦",
                    205_500,
                    Codec::Flac,
                    44_100,
                    Some(16),
                    Some(900),
                    25_000_000,
                ),
            ],
        )
        .await?;

        let groups = lib.duplicate_groups(0, 10).await?;
        assert_eq!(groups.len(), 1);
        assert_eq!(groups[0].tracks.len(), 3);
        assert_eq!(groups[0].title, "晴天");
        let keep = groups[0]
            .tracks
            .iter()
            .find(|t| t.suggested_keep)
            .expect("must keep one");
        assert_eq!(keep.path, "a/qingtian.flac");
        assert_eq!(keep.format.as_deref(), Some("FLAC 24/96"));
        assert_eq!(groups[0].keep_track_id, keep.track_id);
        Ok(())
    }

    #[tokio::test]
    async fn duplicate_group_picks_bigger_file_between_equal_lossy_versions() -> Result<()> {
        let lib = temp_library("health-duplicates-size")?;
        let src = source(&lib).await?;
        seed(
            &lib,
            src,
            vec![
                track(
                    "a/song.mp3",
                    "Song",
                    "Artist",
                    180_000,
                    Codec::Mp3,
                    44_100,
                    None,
                    Some(320),
                    6_000_000,
                ),
                track(
                    "b/song.mp3",
                    "Song",
                    "Artist",
                    180_000,
                    Codec::Mp3,
                    44_100,
                    None,
                    Some(320),
                    9_000_000,
                ),
            ],
        )
        .await?;
        let groups = lib.duplicate_groups(0, 10).await?;
        assert_eq!(groups.len(), 1);
        let keep = groups[0]
            .tracks
            .iter()
            .find(|t| t.suggested_keep)
            .expect("must keep one");
        assert_eq!(keep.path, "b/song.mp3");
        Ok(())
    }

    #[tokio::test]
    async fn duplicate_groups_are_paged_and_mbid_conflicts_are_skipped() -> Result<()> {
        let lib = temp_library("health-duplicates-pages")?;
        let src = source(&lib).await?;
        seed(
            &lib,
            src,
            vec![
                track(
                    "a/one.flac",
                    "One",
                    "A",
                    100_000,
                    Codec::Flac,
                    44_100,
                    Some(16),
                    Some(900),
                    10,
                ),
                track(
                    "a/one.mp3",
                    "One",
                    "A",
                    100_000,
                    Codec::Mp3,
                    44_100,
                    None,
                    Some(320),
                    5,
                ),
                track(
                    "a/two.flac",
                    "Two",
                    "B",
                    110_000,
                    Codec::Flac,
                    44_100,
                    Some(16),
                    Some(900),
                    10,
                ),
                track(
                    "a/two.mp3",
                    "Two",
                    "B",
                    110_000,
                    Codec::Mp3,
                    44_100,
                    None,
                    Some(320),
                    5,
                ),
                track(
                    "a/three.flac",
                    "Three",
                    "C",
                    120_000,
                    Codec::Flac,
                    44_100,
                    Some(16),
                    Some(900),
                    10,
                ),
                track(
                    "a/three.mp3",
                    "Three",
                    "C",
                    120_000,
                    Codec::Mp3,
                    44_100,
                    None,
                    Some(320),
                    5,
                ),
                // 同一元数据、不同 MBID：MBID 优先，两组都只有一个成员，不报告。
                Seed {
                    mbid: Some("mbid-a"),
                    ..track(
                        "a/conflict.flac",
                        "Conflict",
                        "D",
                        130_000,
                        Codec::Flac,
                        44_100,
                        Some(16),
                        Some(900),
                        10,
                    )
                },
                Seed {
                    mbid: Some("mbid-b"),
                    ..track(
                        "b/conflict.mp3",
                        "Conflict",
                        "D",
                        130_000,
                        Codec::Mp3,
                        44_100,
                        None,
                        Some(320),
                        5,
                    )
                },
            ],
        )
        .await?;

        assert_eq!(lib.duplicate_group_count().await?, 3);
        let first = lib.duplicate_groups(0, 2).await?;
        assert_eq!(first.len(), 2);
        let second = lib.duplicate_groups(2, 2).await?;
        assert_eq!(second.len(), 1);
        assert!(lib.duplicate_groups(99, 2).await?.is_empty());
        assert_eq!(
            lib.duplicate_groups(0, 0).await.unwrap_err().code,
            lekis_types::ErrorCode::InvalidArgument
        );
        Ok(())
    }

    #[tokio::test]
    async fn health_summary_and_pages_classify_issues() -> Result<()> {
        let lib = temp_library("health-report")?;
        let src = source(&lib).await?;
        seed(
            &lib,
            src,
            vec![
                // 正常曲目：稍后补封面和歌词。
                track(
                    "a/normal.flac",
                    "Normal",
                    "Artist",
                    200_000,
                    Codec::Flac,
                    96_000,
                    Some(24),
                    Some(2200),
                    60_000_000,
                ),
                // 疑似假无损：FLAC 44.1k、320 kbps。
                track(
                    "b/fake.flac",
                    "Fake",
                    "Artist",
                    200_000,
                    Codec::Flac,
                    44_100,
                    Some(16),
                    Some(320),
                    1_000_000,
                ),
                // 标签缺失。
                Seed {
                    artist: "",
                    ..track(
                        "c/untagged.mp3",
                        "",
                        "",
                        100_000,
                        Codec::Mp3,
                        44_100,
                        None,
                        Some(192),
                        2_000_000,
                    )
                },
            ],
        )
        .await?;

        let normal = row_id(&lib, "Normal").await?;
        let fake = row_id(&lib, "Fake").await?;
        let untagged = row_id(&lib, "").await?;

        let artwork = lib
            .upsert_artwork("hash-normal".into(), "test".into(), None, None, None)
            .await?;
        lib.set_track_artwork(normal, Some(artwork)).await?;
        lib.save_lyrics(
            normal,
            Lyrics {
                format: LyricsFormat::Plain,
                content: "hello".into(),
                source: "test".into(),
                offset_ms: 0,
                confidence: 1.0,
            },
        )
        .await?;

        let summary = lib.library_health_summary().await?;
        assert_eq!(summary.total_tracks, 3);
        assert_eq!(summary.missing_cover, 2);
        assert_eq!(summary.missing_lyrics, 2);
        assert_eq!(summary.missing_tags, 1);
        assert_eq!(summary.fake_lossless, 1);

        let covers = lib
            .library_health_page(HealthIssueKind::MissingCover, 0, 10)
            .await?;
        assert_eq!(covers.len(), 2);
        assert!(covers.iter().all(|e| e.track_id != normal));

        let fake_page = lib
            .library_health_page(HealthIssueKind::FakeLossless, 0, 10)
            .await?;
        assert_eq!(fake_page.len(), 1);
        assert_eq!(fake_page[0].track_id, fake);
        assert_eq!(fake_page[0].codec.as_deref(), Some("flac"));

        let tag_page = lib
            .library_health_page(HealthIssueKind::MissingTags, 0, 10)
            .await?;
        assert_eq!(tag_page.len(), 1);
        assert_eq!(tag_page[0].track_id, untagged);

        assert_eq!(
            lib.library_health_count(HealthIssueKind::MissingCover)
                .await?,
            2
        );
        Ok(())
    }

    #[tokio::test]
    async fn unreadable_files_are_paged_and_can_recover() -> Result<()> {
        let lib = temp_library("health-unreadable")?;
        let src = source(&lib).await?;
        seed(
            &lib,
            src,
            vec![
                track(
                    "a/one.flac",
                    "One",
                    "A",
                    100_000,
                    Codec::Flac,
                    44_100,
                    Some(16),
                    Some(900),
                    10,
                ),
                track(
                    "b/two.flac",
                    "Two",
                    "B",
                    100_000,
                    Codec::Flac,
                    44_100,
                    Some(16),
                    Some(900),
                    10,
                ),
            ],
        )
        .await?;

        let files = lib.files_for_health_scan(src, 0, 10).await?;
        assert_eq!(files.len(), 2);
        let bad_id = files[0].file_id;
        let good_id = files[1].file_id;

        let update = lib
            .record_file_health(vec![(bad_id, Some("cannot read".into()))])
            .await?;
        assert_eq!(update.marked, 1);
        assert_eq!(lib.library_health_summary().await?.unreadable_files, 1);
        let page = lib
            .library_health_page(HealthIssueKind::Unreadable, 0, 10)
            .await?;
        assert_eq!(page.len(), 1);
        assert_eq!(page[0].detail.as_deref(), Some("cannot read"));

        let update = lib
            .record_file_health(vec![(bad_id, None), (good_id, None)])
            .await?;
        assert_eq!(update.cleared, 1);
        assert_eq!(lib.library_health_summary().await?.unreadable_files, 0);
        Ok(())
    }

    #[tokio::test]
    async fn missing_cover_only_includes_local_and_nas_sources() -> Result<()> {
        let lib = temp_library("health-missing-cover-scope")?;
        let local_src = source(&lib).await?;
        let plugin_src = lib
            .add_source(SourceConfig {
                id: None,
                kind: SourceKind::Plugin,
                name: "online-plugin".into(),
                addresses: vec![],
                root_path: "example.plugin".into(),
                credential_ref: None,
                options: BTreeMap::new(),
                enabled: true,
            })
            .await?;
        let nas_src = lib
            .add_source(SourceConfig {
                id: None,
                kind: SourceKind::Smb,
                name: "nas".into(),
                addresses: vec!["smb://nas/music".into()],
                root_path: "/".into(),
                credential_ref: None,
                options: BTreeMap::new(),
                enabled: true,
            })
            .await?;

        seed(
            &lib,
            local_src,
            vec![track(
                "local.flac",
                "Local Song",
                "Artist",
                100_000,
                Codec::Flac,
                44_100,
                Some(16),
                Some(900),
                10,
            )],
        )
        .await?;
        seed(
            &lib,
            nas_src,
            vec![track(
                "nas.flac",
                "NAS Song",
                "Artist",
                100_000,
                Codec::Flac,
                44_100,
                Some(16),
                Some(900),
                10,
            )],
        )
        .await?;
        lib.append_plugin_tracks(
            plugin_src,
            vec![crate::RemoteTrackRow {
                external_album_id: None,
                album_artists: vec![],
                disc_no: None,
                track_no: None,
                external_id: "pl-1".into(),
                title: "Plugin Song".into(),
                artists: vec!["Artist".into()],
                album: None,
                duration_ms: 100_000,
                mbid_recording: None,
                quality_score: 50,
            }],
        )
        .await?;

        let summary = lib.library_health_summary().await?;
        assert_eq!(summary.total_tracks, 3);
        assert_eq!(
            summary.missing_cover, 2,
            "plugin track must not be counted in missing_cover"
        );
        let missing = lib
            .library_health_page(HealthIssueKind::MissingCover, 0, 10)
            .await?;
        assert_eq!(missing.len(), 2);
        assert!(missing.iter().all(|e| e.title != "Plugin Song"));
        Ok(())
    }

    /// 构造包含指定频率列表的合成单声道 PCM（44.1 kHz）。
    fn synth_multitone(sample_rate: u32, len: usize, freqs_hz: &[f64]) -> Vec<f32> {
        let amp = 0.6 / (freqs_hz.len().max(1) as f64);
        (0..len)
            .map(|i| {
                let t = (i as f64) / f64::from(sample_rate);
                let sum: f64 = freqs_hz
                    .iter()
                    .map(|&f| (2.0 * std::f64::consts::PI * f * t).sin())
                    .sum();
                (sum * amp) as f32
            })
            .collect()
    }

    #[test]
    fn spectral_analyzer_distinguishes_brickwall_cutoff_from_true_lossless() {
        let sr = 44_100u32;
        let len = SPECTRUM_FFT_SIZE * 4;

        // 1) 真实全频无损：2 kHz ~ 20.5 kHz 均存在丰富谐波能量。
        let full_freqs: Vec<f64> = (1..=41).map(|k| f64::from(k) * 500.0).collect();
        let full_pcm = synth_multitone(sr, len, &full_freqs);
        let full_res = analyze_pcm_spectrum(&full_pcm, sr);
        assert!(full_res.frames_analyzed >= 2);
        assert!(
            !full_res.likely_fake_lossless,
            "全频无损不应误报为假无损: {full_res:?}"
        );
        assert!(full_res.estimated_cutoff_hz >= 20_000);

        // 2) 模拟 128 kbps MP3 砖墙截断：16 kHz 以上完全被切掉。
        let mp3_freqs: Vec<f64> = (1..=31).map(|k| f64::from(k) * 500.0).collect();
        let cutoff_pcm = synth_multitone(sr, len, &mp3_freqs);
        let cutoff_res = analyze_pcm_spectrum(&cutoff_pcm, sr);
        assert!(
            cutoff_res.likely_fake_lossless,
            "16 kHz 砖墙截断应检出假无损: {cutoff_res:?}"
        );
        assert!(cutoff_res.estimated_cutoff_hz <= 16_500);
        assert!(cutoff_res.shelf_drop_db >= 24.0);

        // 3) 纯 440 Hz 正弦波（无中高频能量）：不应误报假无损。
        let pure_440 = synth_multitone(sr, len, &[440.0]);
        let pure_res = analyze_pcm_spectrum(&pure_440, sr);
        assert!(
            !pure_res.likely_fake_lossless,
            "纯低频声学信号不应误报假无损: {pure_res:?}"
        );
    }

    #[test]
    fn spectral_analyzer_decodes_real_local_wav_file() -> Result<()> {
        let sr = 44_100u32;
        let freqs: Vec<f64> = (1..=31).map(|k| f64::from(k) * 500.0).collect();
        let pcm = synth_multitone(sr, SPECTRUM_FFT_SIZE * 3, &freqs);

        // 写出合法 16-bit PCM WAV 到临时文件。
        let dir = std::env::temp_dir().join(format!("lekis-health-fft-{}", std::process::id()));
        std::fs::create_dir_all(&dir)?;
        let wav_path = dir.join("cutoff_16k.wav");
        let data_bytes = (pcm.len() * 2) as u32;
        let mut wav = Vec::with_capacity(44 + data_bytes as usize);
        wav.extend_from_slice(b"RIFF");
        wav.extend_from_slice(&(36 + data_bytes).to_le_bytes());
        wav.extend_from_slice(b"WAVE");
        wav.extend_from_slice(b"fmt ");
        wav.extend_from_slice(&16u32.to_le_bytes());
        wav.extend_from_slice(&1u16.to_le_bytes()); // PCM
        wav.extend_from_slice(&1u16.to_le_bytes()); // mono
        wav.extend_from_slice(&sr.to_le_bytes());
        wav.extend_from_slice(&(sr * 2).to_le_bytes());
        wav.extend_from_slice(&2u16.to_le_bytes());
        wav.extend_from_slice(&16u16.to_le_bytes());
        wav.extend_from_slice(b"data");
        wav.extend_from_slice(&data_bytes.to_le_bytes());
        for s in pcm {
            let i = (s.clamp(-1.0, 1.0) * 32767.0) as i16;
            wav.extend_from_slice(&i.to_le_bytes());
        }
        std::fs::write(&wav_path, &wav)?;

        let analysis = analyze_lossless_file(&wav_path)?;
        let _ = std::fs::remove_dir_all(&dir);
        assert_eq!(analysis.sample_rate, 44_100);
        assert!(
            analysis.likely_fake_lossless,
            "16 kHz 截断 WAV 应被频谱检测器识别: {analysis:?}"
        );
        Ok(())
    }

    /// Issue #23：旧数据库中本地音源 `root_path = ''` 时，`resolve_local_file_paths` 与
    /// `scan_fake_lossless_spectral` 必须回退到 `addresses_json[0]` 而不是静默跳过全部曲目。
    #[tokio::test]
    async fn local_health_queries_fall_back_to_addresses_when_root_path_is_empty() -> Result<()> {
        let lib = temp_library("health-empty-root-fallback")?;
        let dir =
            std::env::temp_dir().join(format!("lekis-health-empty-root-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir)?;

        let sr = 44_100u32;
        let freqs: Vec<f64> = (1..=31).map(|k| f64::from(k) * 500.0).collect();
        let pcm = synth_multitone(sr, SPECTRUM_FFT_SIZE * 3, &freqs);
        let wav_path = dir.join("cutoff_legacy.wav");
        let data_bytes = (pcm.len() * 2) as u32;
        let mut wav = Vec::with_capacity(44 + data_bytes as usize);
        wav.extend_from_slice(b"RIFF");
        wav.extend_from_slice(&(36 + data_bytes).to_le_bytes());
        wav.extend_from_slice(b"WAVE");
        wav.extend_from_slice(b"fmt ");
        wav.extend_from_slice(&16u32.to_le_bytes());
        wav.extend_from_slice(&1u16.to_le_bytes());
        wav.extend_from_slice(&1u16.to_le_bytes());
        wav.extend_from_slice(&sr.to_le_bytes());
        wav.extend_from_slice(&(sr * 2).to_le_bytes());
        wav.extend_from_slice(&2u16.to_le_bytes());
        wav.extend_from_slice(&16u16.to_le_bytes());
        wav.extend_from_slice(b"data");
        wav.extend_from_slice(&data_bytes.to_le_bytes());
        for s in pcm {
            let i = (s.clamp(-1.0, 1.0) * 32767.0) as i16;
            wav.extend_from_slice(&i.to_le_bytes());
        }
        std::fs::write(&wav_path, &wav)?;

        let root_str = dir.to_string_lossy().into_owned();
        let src = lib
            .add_source(SourceConfig {
                id: None,
                kind: SourceKind::Local,
                name: "LegacyLocal".into(),
                addresses: vec![root_str.clone()],
                root_path: String::new(),
                credential_ref: None,
                options: BTreeMap::new(),
                enabled: true,
            })
            .await?;
        // 强制清成旧库状态 root_path = ''，验证 SQL 查询级回退。
        lib.write(move |c| {
            c.execute(
                "UPDATE source SET root_path = '' WHERE id = ?1",
                params![src.0],
            )
            .db()?;
            Ok(())
        })
        .await?;

        lib.upsert_scanned(vec![ScannedFile {
            source_id: src,
            path: "cutoff_legacy.wav".into(),
            size: wav.len() as u64,
            mtime_ms: 1,
            tags: ScannedTags {
                title: "Cutoff Legacy".into(),
                artists: vec!["Artist".into()],
                album: Some("Album".into()),
                duration_ms: 1_000,
                audio: Some(AudioProps {
                    codec: Codec::Wav,
                    sample_rate: sr,
                    bit_depth: Some(16),
                    channels: 1,
                    bitrate_kbps: Some(705),
                }),
                ..Default::default()
            },
        }])
        .await?;
        let tid = lib
            .list_track_rows(lekis_types::TrackQuery {
                sort: lekis_types::TrackSort::Title,
                offset: 0,
                limit: 10,
            })
            .await?[0]
            .id;

        let resolved = lib.resolve_local_file_paths(vec![tid]).await?;
        assert_eq!(resolved, vec![(tid, wav_path.clone())]);

        let spectral = lib.scan_fake_lossless_spectral(10).await?;
        let _ = std::fs::remove_dir_all(&dir);
        assert_eq!(spectral.len(), 1);
        assert_eq!(spectral[0].0, tid);
        assert!(spectral[0].1.likely_fake_lossless);
        Ok(())
    }

    /// Issue #31: 空标题、0 时长兜底曲目以及同一专辑下不同曲号/碟号的曲目不应误合并或误判为重复歌曲。
    #[tokio::test]
    async fn empty_title_zero_duration_and_distinct_album_track_numbers_are_not_duplicates(
    ) -> Result<()> {
        let lib = temp_library("health-duplicates-issue-31")?;
        let src = source(&lib).await?;

        // 1) 同目录空标题曲目（即使时长相同或为 0）必须各自保留独立 track_id，且不出现在重复组中。
        seed(
            &lib,
            src,
            vec![
                Seed {
                    artist: "",
                    album: Some("Disc1"),
                    ..track(
                        "Disc1/01.mp3",
                        "",
                        "",
                        0,
                        Codec::Mp3,
                        44_100,
                        None,
                        Some(320),
                        4_000_000,
                    )
                },
                Seed {
                    artist: "",
                    album: Some("Disc1"),
                    ..track(
                        "Disc1/02.mp3",
                        "",
                        "",
                        0,
                        Codec::Mp3,
                        44_100,
                        None,
                        Some(320),
                        4_200_000,
                    )
                },
                // 2) 非空标题但时长为 0 的兜底文件也不应按 0-0<=2000 误判重复。
                Seed {
                    artist: "",
                    album: Some("Disc2"),
                    ..track(
                        "Disc2/01.ape",
                        "Track",
                        "",
                        0,
                        Codec::Ape,
                        44_100,
                        Some(16),
                        Some(900),
                        20_000_000,
                    )
                },
                Seed {
                    artist: "",
                    album: Some("Disc2"),
                    ..track(
                        "Disc2/02.ape",
                        "Track",
                        "",
                        0,
                        Codec::Ape,
                        44_100,
                        Some(16),
                        Some(900),
                        21_000_000,
                    )
                },
            ],
        )
        .await?;

        // 3) 同一专辑下占位标题相同但曲号不同（Track 1 vs Track 2）且时长接近：不应合并或判重。
        lib.upsert_scanned(vec![
            ScannedFile {
                source_id: src,
                path: "Disc3/01.flac".into(),
                size: 25_000_000,
                mtime_ms: 1,
                tags: ScannedTags {
                    title: "Untitled".into(),
                    artists: vec!["Artist".into()],
                    album: Some("Disc3".into()),
                    track_no: Some(1),
                    duration_ms: 180_000,
                    audio: Some(AudioProps {
                        codec: Codec::Flac,
                        sample_rate: 44_100,
                        bit_depth: Some(16),
                        channels: 2,
                        bitrate_kbps: Some(900),
                    }),
                    ..Default::default()
                },
            },
            ScannedFile {
                source_id: src,
                path: "Disc3/02.flac".into(),
                size: 26_000_000,
                mtime_ms: 1,
                tags: ScannedTags {
                    title: "Untitled".into(),
                    artists: vec!["Artist".into()],
                    album: Some("Disc3".into()),
                    track_no: Some(2),
                    duration_ms: 180_800,
                    audio: Some(AudioProps {
                        codec: Codec::Flac,
                        sample_rate: 44_100,
                        bit_depth: Some(16),
                        channels: 2,
                        bitrate_kbps: Some(900),
                    }),
                    ..Default::default()
                },
            },
        ])
        .await?;

        assert_eq!(
            lib.track_count().await?,
            6,
            "all 6 distinct files must remain 6 distinct tracks"
        );
        assert_eq!(lib.duplicate_group_count().await?, 0);
        assert!(lib.duplicate_groups(0, 10).await?.is_empty());

        // 空标题/0 时长路径都应被 zero_duration_paths 召回以便重扫自愈。
        let reread = lib.zero_duration_paths(src).await?;
        assert!(reread.contains(&"Disc1/01.mp3".to_string()));
        assert!(reread.contains(&"Disc1/02.mp3".to_string()));
        assert!(reread.contains(&"Disc2/01.ape".to_string()));
        assert!(reread.contains(&"Disc2/02.ape".to_string()));
        Ok(())
    }

    /// Issue #31 follow-up: embedded titles can be identical while the numbered file names
    /// clearly identify different album tracks, as in `03.99%` and `04.上弦の月`.
    #[tokio::test]
    async fn numbered_file_names_keep_same_title_album_tracks_separate() -> Result<()> {
        let lib = temp_library("health-duplicates-numbered-paths")?;
        let src = source(&lib).await?;
        seed(
            &lib,
            src,
            vec![
                track(
                    "Album/03.99% (インスト).mp3",
                    "(インスト)",
                    "游戏王",
                    199_000,
                    Codec::Mp3,
                    44_100,
                    None,
                    Some(192),
                    4_810_000,
                ),
                track(
                    "Album/04.上弦の月 (インスト).mp3",
                    "(インスト)",
                    "游戏王",
                    199_000,
                    Codec::Mp3,
                    44_100,
                    None,
                    Some(192),
                    4_790_000,
                ),
            ],
        )
        .await?;

        let rows = lib
            .list_track_rows(TrackQuery {
                sort: TrackSort::Title,
                offset: 0,
                limit: 10,
            })
            .await?;
        assert_eq!(rows.len(), 2, "different numbered files must stay separate");
        assert_eq!(lib.duplicate_group_count().await?, 0);
        assert!(lib.duplicate_groups(0, 10).await?.is_empty());
        Ok(())
    }
}
