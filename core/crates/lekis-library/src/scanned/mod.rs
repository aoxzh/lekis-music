//! 扫描结果入库与两阶段对账（Two-Phase Reconcile）。
//!
//! 拆分为职责清晰的子模块：
//! - [`identity`]：强类型 [`CatalogIdentity`] 身份解析与对称碰撞消歧；
//! - [`file_ingest`]：Phase A 物理 `file` / `track_file` 绑定、内容签名移动识别与 `missing_since` 墓碑标记；
//! - [`migrator`]：Phase B [`UserDataMigrator`]，带严格 MBID / 既有曲目冲突守卫的用户数据迁移；
//! - [`orphan_gc`]：扫描结束后的孤儿曲目 / 专辑 / 艺人 / FTS5 索引清扫；
//! - [`cue_ingest`]：`.cue` 整轨分轨入库与增量指纹复用；
//! - [`queries`]：增量扫描索引、侧车回填、共享索引导出与原地标签补全。

mod cue_ingest;
mod file_ingest;
mod identity;
mod migrator;
mod orphan_gc;
mod queries;

#[cfg(test)]
mod tests;
#[cfg(test)]
mod tests_issue31;

pub(crate) use file_ingest::{upsert_album, upsert_artist};
pub use identity::{CatalogIdentity, DisambiguationScope};
pub(crate) use migrator::carry_over_user_data;
pub(crate) use orphan_gc::sweep_orphans;

use lekis_types::{AudioProps, ReplayGain, SourceId};
use serde::{Deserialize, Serialize};

/// 音质打分（SRC-13）。同一个曲目有多个文件时，`lekis-core` 按这个分数选源。
///
/// 分数只有相对意义：无损 > 有损，位深 / 采样率 / 码率越高越好。范围 0..=1000。
pub fn quality_score(audio: Option<&AudioProps>) -> i64 {
    let Some(a) = audio else {
        // 没有音频属性（例如服务器源只给了标题）：比任何已知的有损文件都低。
        return 10;
    };
    let mut score: i64 = if a.codec.is_lossless() { 600 } else { 200 };
    score += match a.bit_depth {
        Some(b) if b >= 32 => 120,
        Some(b) if b >= 24 => 100,
        Some(b) if b >= 16 => 60,
        Some(_) => 20,
        None => 0,
    };
    score += match a.sample_rate {
        sr if sr >= 192_000 => 180,
        sr if sr >= 96_000 => 140,
        sr if sr >= 88_200 => 120,
        sr if sr >= 48_000 => 80,
        sr if sr > 0 => 40,
        _ => 0,
    };
    if !a.codec.is_lossless() {
        // 有损格式的码率最多再补 200 分（1600kbps 封顶）。
        score += (i64::from(a.bitrate_kbps.unwrap_or(0)) / 8).min(200);
    }
    score.min(1000)
}

/// 从文件标签里读出来的信息（扫描器填充）。
///
/// 可以序列化，这样能原样写进 NAS 共享索引（`lekis-scanner::shared_index` 的
/// `ShardEntry::tags_blob` 就是它的 CBOR 编码）。
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
pub struct ScannedTags {
    /// 标题（没有标签时由扫描器用文件名代替）。
    pub title: String,
    /// 曲目艺人（多值标签已经拆分好）。
    pub artists: Vec<String>,
    /// 专辑。
    pub album: Option<String>,
    /// 专辑艺人。
    pub album_artists: Vec<String>,
    /// 曲目号。
    pub track_no: Option<u32>,
    /// 碟片号。
    pub disc_no: Option<u32>,
    /// 年份。
    pub year: Option<i32>,
    /// 流派。
    pub genres: Vec<String>,
    /// 作曲家（LIB-02 / 古典与原声）。
    #[serde(default)]
    pub composer: Option<String>,
    /// 作品名（古典音乐 Work / ContentGroup）。
    #[serde(default)]
    pub work: Option<String>,
    /// 乐章名（古典音乐 Movement）。
    #[serde(default)]
    pub movement: Option<String>,
    /// 时长（毫秒）。
    pub duration_ms: u64,
    /// MusicBrainz 录音 ID。
    pub mbid_recording: Option<String>,
    /// 音频属性。
    pub audio: Option<AudioProps>,
    /// ReplayGain。
    pub replaygain: ReplayGain,
    /// 物理文件内容签名（零额外 IO，基于 `(size, head, tail)` 计算），用于识别移动 / 重命名 / 路径交换。
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub content_sig: Option<String>,
}

/// 扫描到的一个文件。
#[derive(Debug, Clone)]
pub struct ScannedFile {
    /// 音源。
    pub source_id: SourceId,
    /// 相对路径（`VfsPath` 的字符串形式）。
    pub path: String,
    /// 大小。
    pub size: u64,
    /// 修改时间。
    pub mtime_ms: i64,
    /// 标签（含可选的物理文件内容签名 `tags.content_sig`）。
    pub tags: ScannedTags,
}

impl ScannedFile {
    /// 返回该文件的物理内容签名（如有）。
    pub fn content_sig(&self) -> Option<&str> {
        self.tags
            .content_sig
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty())
    }

    /// 便捷构造器：为已有的 [`ScannedFile`] 附加物理内容签名。
    pub fn with_content_sig(mut self, sig: Option<String>) -> Self {
        self.tags.content_sig = sig;
        self
    }
}

/// 入库统计。
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct UpsertStats {
    /// 新增文件。
    pub added: u64,
    /// 更新文件。
    pub updated: u64,
}

/// 扫描后侧车歌词 / `.lekis-meta.json` 回填目标。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SidecarHydrateTarget {
    /// 曲目 ID。
    pub track_id: lekis_types::TrackId,
    /// 相对音源根目录的文件路径。
    pub path: String,
    /// 是否已有生效歌词。
    pub has_active_lyrics: bool,
    /// 当前生效歌词的偏移（毫秒）。
    pub lyrics_offset_ms: i32,
    /// 是否已有补全覆盖层。
    pub has_overlay: bool,
    /// 是否已有手工标签覆盖层。
    pub has_tag_overrides: bool,
}

/// 一张 CUE 分轨表拆出来的单首分轨。
#[derive(Debug, Clone)]
pub struct CueTrackSlice {
    /// 分轨起始毫秒（`INDEX 01`）。
    pub start_ms: u64,
    /// 分轨结束毫秒（最后一首为 `None`，播放到整轨文件末尾）。
    pub end_ms: Option<u64>,
    /// 该分轨的元数据标签（已带分轨时长和整轨音频属性）。
    pub tags: ScannedTags,
}

pub(super) fn json_err(e: serde_json::Error) -> lekis_types::LekisError {
    lekis_types::LekisError::internal(format!("json: {e}"))
}
