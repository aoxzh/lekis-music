//! 重复检测与库健康报告（LIB-10 / LIB-11）。
//!
//! 拆分为职责清晰的子模块：
//! - [`queries`]：SQL 重复分组、健康汇总/分页查询、本地路径解析与健康扫描状态写回；
//! - [`spectral`]：纯 Rust FFT 高频砖墙截断频谱分析器（假无损核验）。

mod queries;
mod spectral;

#[cfg(test)]
mod tests_duplicates;
#[cfg(test)]
mod tests_health;

pub use spectral::{analyze_lossless_file, analyze_pcm_spectrum};

use lekis_types::{AlbumId, SourceId, TrackId};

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
    pub(super) fn keep_rank(&self) -> (bool, i64, u8, u32, u32, u64) {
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
