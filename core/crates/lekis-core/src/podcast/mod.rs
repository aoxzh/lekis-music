//! 播客（SRC-12）：目录检索、RSS 解析、OPML 导入导出、订阅与播放进度。
//!
//! 数据来源都不需要账号或密钥（和 AntennaPod / Podcini / Kasts 的默认路径一致）：
//!
//! - **Apple Podcasts 目录**：`itunes.apple.com/search?media=podcast` 搜索，
//!   `/lookup?id=` 按目录 ID 取 RSS 地址，`/{国家}/rss/toppodcasts` 取分地区排行榜。
//!   这是覆盖最全、按地区排行（含中国区）最稳定的免费目录。
//! - **RSS / Atom**：节目和单集都直接从节目自己的 RSS 读（enclosure、`itunes:*`、
//!   `podcast:*` 常用字段），目录只用来"找到 RSS 地址"。
//! - **OPML**：和其它播客客户端互相迁移订阅。
//!
//! 单集用 [`PodcastEpisodeId::track_id`] 映射成合成 `TrackId`，播放走普通的 URL 源：
//! 支持 HTTP Range 的服务器可以 seek，播放进度在 [`crate::LekisCore::save_playback_state`]
//! 时顺带写回单集。

mod client;
mod facade;
mod feed;
mod opml;
mod util;

pub(crate) use client::PodcastClient;
pub use client::{parse_itunes_results, parse_itunes_top};
pub(crate) use facade::save_progress;
pub use feed::parse_feed;
pub use opml::{export_opml, parse_opml};
pub use util::{html_to_text, normalize_feed_input, parse_date_ms, parse_duration_ms};

#[cfg(test)]
#[allow(unused_imports)]
use client::decode_text_bytes;
#[cfg(test)]
#[allow(unused_imports)]
use feed::{empty_episode, empty_podcast};
#[cfg(test)]
#[allow(unused_imports)]
use util::{apple_podcast_id, format_date, resolve_url};

use lekis_types::{
    ArtistCredit, ArtistRole, Podcast, PodcastEpisode, PodcastEpisodeId, PodcastId, Track,
    TrackRow, TrackUid,
};
use serde::{Deserialize, Serialize};
use std::time::Duration;

/// Apple 目录接口根地址。
pub(super) const ITUNES_BASE: &str = "https://itunes.apple.com";
/// 目录请求超时。
pub(super) const DIRECTORY_TIMEOUT: Duration = Duration::from_secs(12);
/// RSS 抓取超时（有些节目几千集，文件好几 MB）。
pub(super) const FEED_TIMEOUT: Duration = Duration::from_secs(30);
/// 建连超时。
pub(super) const CONNECT_TIMEOUT: Duration = Duration::from_secs(8);
/// RSS 最大体积。
pub(super) const MAX_FEED_BYTES: usize = 32 * 1024 * 1024;
/// 单集离线下载最大体积（1 GiB）。
pub(super) const MAX_EPISODE_BYTES: u64 = 1024 * 1024 * 1024;
/// 单集离线下载流式空闲超时。
pub(super) const DOWNLOAD_IDLE_TIMEOUT: Duration = Duration::from_secs(30);
/// 外部 JSON 章节请求超时与体积上限。
pub(super) const CHAPTERS_TIMEOUT: Duration = Duration::from_secs(15);
pub(super) const MAX_CHAPTERS_BYTES: usize = 2 * 1024 * 1024;
/// 单集时长上限（1000 小时），防止异常/无穷大 `itunes:duration` 导致溢出。
pub(super) const MAX_DURATION_MS: u64 = 1_000 * 3_600 * 1_000;
/// 简介最多保留多少字符。
pub(super) const MAX_DESCRIPTION_CHARS: usize = 4000;
/// 用户代理（部分托管平台拒绝空 UA）。
pub(super) const USER_AGENT: &str = "Lekis/0.1 (podcast; +https://github.com/lekis-music)";
/// 目录一次最多返回多少条。
pub const PODCAST_DIRECTORY_MAX: u32 = 200;
/// 同时刷新多少个节目。
pub(super) const REFRESH_CONCURRENCY: usize = 4;
/// 打开节目时，最近这么久内刷新过就直接用缓存。
pub(super) const OPEN_CACHE_MS: i64 = 15 * 60 * 1000;
/// 剩余不到这么久就算听完。
pub(super) const PLAYED_REMAINING_MS: u64 = 20_000;

// ---------------------------------------------------------------------------
// 公开类型
// ---------------------------------------------------------------------------

/// 目录（搜索 / 排行榜）里的一档节目。还没有抓 RSS，不在本地库里。
#[derive(Debug, Clone, PartialEq, Default)]
pub struct DirectoryPodcast {
    /// Apple 目录 ID。
    pub itunes_id: Option<i64>,
    /// 标题。
    pub title: String,
    /// 作者。
    pub author: Option<String>,
    /// 封面地址（尽量取 600px）。
    pub artwork_url: Option<String>,
    /// RSS 地址（排行榜不带，打开时再 lookup）。
    pub feed_url: Option<String>,
    /// 主分类。
    pub genre: Option<String>,
    /// 集数。
    pub episode_count: Option<u32>,
    /// 已经在本地库里时的本机 ID。
    pub local_id: Option<PodcastId>,
    /// 已订阅。
    pub subscribed: bool,
}

/// 播客单集章节（来自 Podlove Simple Chapters `psc:chapters` 或 Podcasting 2.0 JSON chapters）。
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct PodcastChapter {
    /// 章节起始时间（毫秒）。
    pub start_ms: u64,
    /// 章节标题。
    pub title: String,
    /// 可选外链。
    pub url: Option<String>,
    /// 可选章节配图。
    pub img: Option<String>,
}

/// 播客离线单集本地路径在 `setting` 表中的键。
pub(crate) fn podcast_offline_key(id: PodcastEpisodeId) -> String {
    format!("podcast.offline.{}", id.0)
}

fn fnv1a_hex(input: &str) -> String {
    let mut hash: u64 = 0xcbf29ce484222325;
    for b in input.as_bytes() {
        hash ^= u64::from(*b);
        hash = hash.wrapping_mul(0x100000001b3);
    }
    format!("{hash:016x}")
}

pub(super) fn podcast_chapters_key(podcast_id: PodcastId, guid: &str) -> String {
    format!("podcast.chapters.{}.{}", podcast_id.0, fnv1a_hex(guid))
}

pub(super) fn podcast_chapters_url_key(podcast_id: PodcastId, guid: &str) -> String {
    format!("podcast.chapters_url.{}.{}", podcast_id.0, fnv1a_hex(guid))
}

/// 等待当前播客单集停止/切歌后再自动删除离线文件的队列（避免在 Windows 播放中直接 unlink 导致文件锁孤儿）。
static PENDING_AUTO_DELETE: std::sync::LazyLock<
    std::sync::Mutex<std::collections::HashSet<PodcastEpisodeId>>,
> = std::sync::LazyLock::new(|| std::sync::Mutex::new(std::collections::HashSet::new()));

pub(super) fn schedule_pending_auto_delete(id: PodcastEpisodeId) {
    if let Ok(mut set) = PENDING_AUTO_DELETE.lock() {
        set.insert(id);
    }
}

pub(super) fn cancel_pending_auto_delete(id: PodcastEpisodeId) {
    if let Ok(mut set) = PENDING_AUTO_DELETE.lock() {
        set.remove(&id);
    }
}

pub(super) fn snapshot_pending_auto_deletes(
    active_episode: Option<PodcastEpisodeId>,
    active_released: bool,
) -> Vec<PodcastEpisodeId> {
    let Ok(set) = PENDING_AUTO_DELETE.lock() else {
        return Vec::new();
    };
    set.iter()
        .copied()
        .filter(|id| active_released || Some(*id) != active_episode)
        .collect()
}

/// 临时 `.part` 下载文件守卫：任务被取消或提前返回时自动删除残余文件。
pub(super) struct PartFileGuard(Option<std::path::PathBuf>);

impl PartFileGuard {
    pub(super) fn new(path: std::path::PathBuf) -> Self {
        Self(Some(path))
    }

    pub(super) fn disarm(&mut self) {
        self.0 = None;
    }
}

impl Drop for PartFileGuard {
    fn drop(&mut self) {
        if let Some(path) = self.0.take() {
            let _ = std::fs::remove_file(path);
        }
    }
}

/// 解析后的 RSS。
#[derive(Debug, Clone, PartialEq)]
pub struct ParsedFeed {
    /// 节目（`id` 为 0，`feed_url` 为抓取地址）。
    pub podcast: Podcast,
    /// 单集（新的在前，`id` 为 0）。
    pub episodes: Vec<PodcastEpisode>,
    /// 按单集 `guid` 索引的内嵌章节列表（Podlove Simple Chapters）。
    pub chapters: std::collections::HashMap<String, Vec<PodcastChapter>>,
    /// 按单集 `guid` 索引的外部 JSON 章节 URL（`podcast:chapters`）。
    pub chapters_urls: std::collections::HashMap<String, String>,
}

/// OPML 里的一条订阅。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct OpmlEntry {
    /// 标题。
    pub title: String,
    /// RSS 地址。
    pub feed_url: String,
}

/// OPML 导入结果。
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct OpmlImportReport {
    /// OPML 里的有效条目数。
    pub total: u32,
    /// 新订阅的。
    pub added: u32,
    /// 原本就订阅了的。
    pub already_subscribed: u32,
    /// RSS 抓取失败的（仍然订阅，下次刷新再试）。
    pub failed: u32,
}

/// 刷新全部订阅的结果。
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct PodcastRefreshReport {
    /// 刷新成功的节目数。
    pub refreshed: u32,
    /// 失败的节目数。
    pub failed: u32,
    /// 新增单集数。
    pub new_episodes: u32,
}

// ---------------------------------------------------------------------------
// 合成曲目（播放队列 / 正在播放）
// ---------------------------------------------------------------------------

/// 单集在「正在播放」里的合成曲目。
pub(crate) fn episode_track(episode: &PodcastEpisode) -> Track {
    Track {
        id: episode.id.track_id(),
        uid: TrackUid(format!("podcast:{}", episode.guid)),
        title: episode.title.clone(),
        sort_title: None,
        artists: vec![ArtistCredit {
            artist_id: None,
            name: episode.podcast_title.clone(),
            role: ArtistRole::Main,
        }],
        album_id: None,
        album_title: Some(episode.podcast_title.clone()),
        track_no: episode.episode_no,
        disc_no: episode.season_no,
        year: None,
        duration_ms: episode.duration_ms,
        genres: vec!["Podcast".to_string()],
        mbid_recording: None,
        audio: None,
        replaygain: Default::default(),
        artwork_id: None,
        overlay: None,
        is_local: false,
    }
}

/// 单集在播放队列里的列表行。
pub(crate) fn episode_track_row(episode: &PodcastEpisode) -> TrackRow {
    TrackRow {
        id: episode.id.track_id(),
        title: episode.title.clone(),
        artist_line: episode.podcast_title.clone(),
        album_title: Some(episode.podcast_title.clone()),
        duration_ms: episode.duration_ms,
        artwork_id: None,
        quality_badge: None,
        loved: false,
        is_local: false,
    }
}

/// 根据当前进度判断是否算「听完」。
pub(crate) fn is_finished(position_ms: u64, duration_ms: u64) -> bool {
    duration_ms > 0
        && (position_ms.saturating_add(PLAYED_REMAINING_MS) >= duration_ms
            || u128::from(position_ms) * 100 >= u128::from(duration_ms) * 97)
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod tests;

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod podcast_reliability_tests {
    use super::*;

    #[test]
    fn parse_duration_ms_rejects_inf_nan_and_huge_values_and_is_finished_never_overflows() {
        assert_eq!(parse_duration_ms("inf"), None);
        assert_eq!(parse_duration_ms("infinity"), None);
        assert_eq!(parse_duration_ms("NaN"), None);
        assert_eq!(parse_duration_ms("-5"), None);
        assert_eq!(parse_duration_ms("99999999999999999999"), None);
        assert_eq!(parse_duration_ms("01:02:03"), Some(3_723_000));
        // Even with u64::MAX, is_finished must never overflow.
        assert!(!is_finished(1000, u64::MAX));
        assert!(is_finished(u64::MAX, u64::MAX));
    }

    #[test]
    fn html_to_text_preserves_angle_brackets_in_titles_while_stripping_real_tags() {
        assert_eq!(html_to_text("A < B"), "A < B");
        assert_eq!(
            html_to_text("Top 5 < 10 &amp; C++ <3 Rust"),
            "Top 5 < 10 & C++ <3 Rust"
        );
        assert_eq!(html_to_text("1 < 2 and 3 > 2"), "1 < 2 and 3 > 2");
        assert_eq!(html_to_text("Hello <b>World</b>!"), "Hello World!");
        assert_eq!(
            html_to_text("Unclosed <tag without close"),
            "Unclosed <tag without close"
        );
    }

    #[test]
    fn chapter_keys_are_scoped_by_podcast_id_and_guid() {
        assert_ne!(
            podcast_chapters_key(PodcastId(1), "ep-1"),
            podcast_chapters_key(PodcastId(2), "ep-1")
        );
        assert_ne!(
            podcast_chapters_url_key(PodcastId(1), "ep-1"),
            podcast_chapters_url_key(PodcastId(2), "ep-1")
        );
    }

    #[test]
    fn decode_text_bytes_handles_non_utf8_xml_encoding() {
        let (gbk_bytes, _, _) = encoding_rs::GBK
            .encode("<?xml version=\"1.0\" encoding=\"GBK\"?><rss><title>中文播客</title></rss>");
        let decoded = decode_text_bytes(&gbk_bytes, None);
        assert!(decoded.contains("中文播客"), "decoded={decoded}");
    }
}
