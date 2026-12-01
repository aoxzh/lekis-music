//! 播客 / 有声内容领域服务。
//!
//! 播客与音乐曲库属于不同的媒体域，独立封装在本服务下，便于后续演进倍速、
//! 单集离线下载以及与音乐 `TrackId` 彻底解耦。

use crate::podcast::{DirectoryPodcast, OpmlImportReport, PodcastRefreshReport};
use crate::LekisCore;
use lekis_types::{Podcast, PodcastEpisode, PodcastEpisodeId, PodcastId, Result};

/// 播客领域服务。
#[derive(Clone, Copy)]
pub struct PodcastService<'a> {
    core: &'a LekisCore,
}

impl<'a> PodcastService<'a> {
    pub(crate) fn new(core: &'a LekisCore) -> Self {
        Self { core }
    }

    /// 在目录中搜索播客节目。
    pub async fn search(
        &self,
        query: String,
        country: String,
        limit: u32,
    ) -> Result<Vec<DirectoryPodcast>> {
        self.core.podcast_search(query, country, limit).await
    }

    /// 获取指定国家/地区的播客排行榜。
    pub async fn top(
        &self,
        country: String,
        genre_id: Option<u32>,
        limit: u32,
    ) -> Result<Vec<DirectoryPodcast>> {
        self.core.podcast_top(country, genre_id, limit).await
    }

    /// 打开目录中的播客（自动查找并解析 RSS）。
    pub async fn open_directory(
        &self,
        itunes_id: Option<i64>,
        feed_url: Option<String>,
    ) -> Result<Podcast> {
        self.core.podcast_open_directory(itunes_id, feed_url).await
    }

    /// 直接通过 RSS / Atom 地址打开播客。
    pub async fn open_feed(&self, address: String) -> Result<Podcast> {
        self.core.podcast_open_feed(address).await
    }

    /// 刷新单个播客节目。
    pub async fn refresh(&self, id: PodcastId) -> Result<Podcast> {
        self.core.podcast_refresh(id).await
    }

    /// 刷新全部已订阅节目。
    pub async fn refresh_all(&self) -> Result<PodcastRefreshReport> {
        self.core.podcast_refresh_all().await
    }

    /// 订阅或取消订阅节目。
    pub async fn set_subscribed(&self, id: PodcastId, subscribed: bool) -> Result<()> {
        self.core.podcast_set_subscribed(id, subscribed).await
    }

    /// 列出已订阅节目。
    pub async fn subscriptions(&self) -> Result<Vec<Podcast>> {
        self.core.podcast_subscriptions().await
    }

    /// 获取单个节目详情。
    pub async fn get(&self, id: PodcastId) -> Result<Podcast> {
        self.core.podcast_get(id).await
    }

    /// 分页列出某节目的单集。
    pub async fn episodes(
        &self,
        id: PodcastId,
        offset: u32,
        limit: u32,
    ) -> Result<Vec<PodcastEpisode>> {
        self.core.podcast_episodes(id, offset, limit).await
    }

    /// 列出所有订阅节目的最新单集。
    pub async fn latest_episodes(&self, limit: u32) -> Result<Vec<PodcastEpisode>> {
        self.core.podcast_latest_episodes(limit).await
    }

    /// 列出正在收听中的单集。
    pub async fn in_progress(&self, limit: u32) -> Result<Vec<PodcastEpisode>> {
        self.core.podcast_in_progress(limit).await
    }

    /// 标记单集为已播 / 未播。
    pub async fn set_played(&self, id: PodcastEpisodeId, played: bool) -> Result<()> {
        self.core.podcast_set_played(id, played).await
    }

    /// 将整档节目全部单集标为已播。
    pub async fn mark_all_played(&self, id: PodcastId) -> Result<()> {
        self.core.podcast_mark_all_played(id).await
    }

    /// 播放一组播客单集。
    pub async fn play(&self, episodes: Vec<PodcastEpisodeId>, start: u32) -> Result<u32> {
        self.core.podcast_play(episodes, start).await
    }

    /// 导入 OPML 订阅列表。
    pub async fn import_opml(&self, text: String) -> Result<OpmlImportReport> {
        self.core.podcast_import_opml(text).await
    }

    /// 导出 OPML 订阅列表。
    pub async fn export_opml(&self) -> Result<String> {
        self.core.podcast_export_opml().await
    }
}
