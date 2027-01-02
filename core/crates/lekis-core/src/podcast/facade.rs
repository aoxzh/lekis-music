//! `LekisCore` 播客领域门面与离线下载、进度写回和章节解析。

use super::opml::{export_opml, parse_opml};
use super::util::{apple_podcast_id, normalize_feed_input, validate_http_url};
use super::{
    is_finished, podcast_chapters_key, podcast_chapters_url_key, podcast_offline_key,
    DirectoryPodcast, OpmlImportReport, PartFileGuard, PodcastChapter, PodcastRefreshReport,
    CHAPTERS_TIMEOUT, DOWNLOAD_IDLE_TIMEOUT, MAX_CHAPTERS_BYTES, MAX_DURATION_MS,
    MAX_EPISODE_BYTES, OPEN_CACHE_MS, REFRESH_CONCURRENCY,
};
use crate::LekisCore;
use lekis_types::{
    now_ms, CoreEvent, ErrorCode, LekisError, LibraryScope, Podcast, PodcastEpisode,
    PodcastEpisodeId, PodcastId, Result, TrackId,
};
use serde::Deserialize;
use std::time::Duration;
use url::Url;

// ---------------------------------------------------------------------------
// LekisCore 门面
// ---------------------------------------------------------------------------

fn user_state_event() -> CoreEvent {
    CoreEvent::LibraryChanged {
        scope: LibraryScope::UserState,
    }
}

impl LekisCore {
    /// 在 Apple 目录里搜索节目。`country` 是 ISO 3166-1 二位代码（决定用哪个区的目录）。
    pub async fn podcast_search(
        &self,
        term: String,
        country: String,
        limit: u32,
    ) -> Result<Vec<DirectoryPodcast>> {
        let term = term.trim().to_string();
        if term.is_empty() {
            return Ok(Vec::new());
        }
        let s = self.services.clone();
        self.run(async move {
            // 直接粘贴 RSS / Apple 链接时不走搜索。
            if let Some(id) = apple_podcast_id(&term) {
                let found = s.podcast.lookup(id).await?;
                return annotate(&s.library, vec![found]).await;
            }
            let found = s.podcast.search(&term, &country, limit).await?;
            annotate(&s.library, found).await
        })
        .await
    }

    /// 分地区排行榜。`genre_id` 是 Apple 的播客分类 ID（例如 1318 = 科技）。
    pub async fn podcast_top(
        &self,
        country: String,
        genre_id: Option<u32>,
        limit: u32,
    ) -> Result<Vec<DirectoryPodcast>> {
        let s = self.services.clone();
        self.run(async move {
            let found = s.podcast.top(&country, genre_id, limit).await?;
            annotate(&s.library, found).await
        })
        .await
    }

    /// 打开目录里的一档节目：必要时 lookup RSS 地址，抓取并缓存到本地（不自动订阅）。
    pub async fn podcast_open_directory(
        &self,
        itunes_id: Option<i64>,
        feed_url: Option<String>,
    ) -> Result<Podcast> {
        let s = self.services.clone();
        self.run(async move {
            // 本地已有、刚刷新过：直接用缓存。
            let existing = match (itunes_id, feed_url.as_deref()) {
                (_, Some(url)) => s.library.podcast_by_feed_url(url).await?,
                (Some(id), None) => s.library.podcast_by_itunes_id(id).await?,
                (None, None) => {
                    return Err(LekisError::invalid("need an iTunes id or a feed url"));
                }
            };
            if let Some(p) = &existing {
                if p.last_refreshed_at
                    .is_some_and(|t| now_ms() - t < OPEN_CACHE_MS)
                {
                    return Ok(p.clone());
                }
            }
            let feed_url = match (feed_url, existing.as_ref()) {
                (Some(url), _) => validate_http_url(&url)?,
                (None, Some(p)) => p.feed_url.clone(),
                (None, None) => {
                    let id = itunes_id.unwrap_or_default();
                    s.podcast
                        .lookup(id)
                        .await?
                        .feed_url
                        .ok_or_else(|| LekisError::not_found("podcast has no RSS feed"))?
                }
            };
            fetch_and_store(&s, &feed_url, itunes_id).await
        })
        .await
    }

    /// 按 RSS 地址（或 Apple Podcasts 网页地址）添加节目：抓取并缓存，不自动订阅。
    pub async fn podcast_open_feed(&self, address: String) -> Result<Podcast> {
        if let Some(id) = apple_podcast_id(&address) {
            return self.podcast_open_directory(Some(id), None).await;
        }
        let feed_url = normalize_feed_input(&address)?;
        let s = self.services.clone();
        self.run(async move { fetch_and_store(&s, &feed_url, None).await })
            .await
    }

    /// 重新抓取一个节目的 RSS。
    pub async fn podcast_refresh(&self, id: PodcastId) -> Result<Podcast> {
        let s = self.services.clone();
        self.run(async move {
            let podcast = s.library.podcast(id).await?;
            fetch_and_store(&s, &podcast.feed_url, None).await
        })
        .await
    }

    /// 刷新所有订阅（并发 `REFRESH_CONCURRENCY` 个）。
    pub async fn podcast_refresh_all(&self) -> Result<PodcastRefreshReport> {
        let s = self.services.clone();
        let report = self
            .run(async move {
                let subs = s.library.podcast_subscriptions().await?;
                refresh_many(&s, subs).await
            })
            .await?;
        self.services.events.emit(user_state_event());
        Ok(report)
    }

    /// 订阅 / 取消订阅。
    pub async fn podcast_set_subscribed(&self, id: PodcastId, subscribed: bool) -> Result<()> {
        let s = self.services.clone();
        self.run(async move { s.library.podcast_set_subscribed(id, subscribed).await })
            .await?;
        self.services.events.emit(user_state_event());
        Ok(())
    }

    /// 已订阅的节目。
    pub async fn podcast_subscriptions(&self) -> Result<Vec<Podcast>> {
        let s = self.services.clone();
        self.run(async move { s.library.podcast_subscriptions().await })
            .await
    }

    /// 本地缓存的节目。
    pub async fn podcast_get(&self, id: PodcastId) -> Result<Podcast> {
        let s = self.services.clone();
        self.run(async move { s.library.podcast(id).await }).await
    }

    /// 节目的单集（新的在前）。
    pub async fn podcast_episodes(
        &self,
        id: PodcastId,
        offset: u32,
        limit: u32,
    ) -> Result<Vec<PodcastEpisode>> {
        let s = self.services.clone();
        self.run(async move { s.library.podcast_episodes(id, offset, limit).await })
            .await
    }

    /// 订阅里最新的单集。
    pub async fn podcast_latest_episodes(&self, limit: u32) -> Result<Vec<PodcastEpisode>> {
        let s = self.services.clone();
        self.run(async move { s.library.podcast_latest_episodes(limit).await })
            .await
    }

    /// 听到一半的单集。
    pub async fn podcast_in_progress(&self, limit: u32) -> Result<Vec<PodcastEpisode>> {
        let s = self.services.clone();
        self.run(async move { s.library.podcast_in_progress(limit).await })
            .await
    }

    /// 标记单集已播放 / 未播放。
    pub async fn podcast_set_played(&self, id: PodcastEpisodeId, played: bool) -> Result<()> {
        let s = self.services.clone();
        self.run(async move { s.library.podcast_set_played(id, played).await })
            .await?;
        self.services.events.emit(user_state_event());
        Ok(())
    }

    /// 把节目的所有单集标记为已播放。
    pub async fn podcast_mark_all_played(&self, id: PodcastId) -> Result<()> {
        let s = self.services.clone();
        self.run(async move { s.library.podcast_mark_all_played(id).await })
            .await?;
        self.services.events.emit(user_state_event());
        Ok(())
    }

    /// 用一组单集替换播放队列，从 `start` 开始播放；有保存的进度时从那里接着放。
    pub async fn podcast_play(&self, episodes: Vec<PodcastEpisodeId>, start: u32) -> Result<u32> {
        if episodes.is_empty() {
            return Err(LekisError::invalid("podcast queue must not be empty"));
        }
        let s = self.services.clone();
        let (tracks, start, resume_ms) = self
            .run(async move {
                let start = (start as usize).min(episodes.len() - 1);
                let first = s.library.podcast_episode(episodes[start]).await?;
                s.podcast.cancel_pending_auto_delete(first.id);
                let resume = if first.played { 0 } else { first.position_ms };
                let played_flag = if first.played { Some(false) } else { None };
                s.library
                    .podcast_update_progress(first.id, resume, played_flag, now_ms())
                    .await?;
                let tracks: Vec<TrackId> = episodes.iter().map(|id| id.track_id()).collect();
                Ok((tracks, start, resume))
            })
            .await?;
        let len = tracks.len() as u32;
        self.services.replace_queue(tracks, start)?;
        let engine = &self.services.engine;
        if resume_ms > 5_000 {
            // 回退几秒，方便接上上下文。
            engine.send(lekis_playback::EngineCommand::Seek(resume_ms - 3_000))?;
        }
        self.services.events.emit(user_state_event());
        Ok(len)
    }

    /// 导入 OPML：全部订阅，然后并发抓取 RSS。
    pub async fn podcast_import_opml(&self, text: String) -> Result<OpmlImportReport> {
        let entries = parse_opml(&text)?;
        let s = self.services.clone();
        let report = self
            .run(async move {
                let mut report = OpmlImportReport {
                    total: entries.len() as u32,
                    ..Default::default()
                };
                let mut to_fetch = Vec::new();
                for entry in entries {
                    let podcast = s
                        .library
                        .podcast_ensure(&entry.feed_url, &entry.title, None)
                        .await?;
                    if podcast.subscribed {
                        report.already_subscribed += 1;
                        continue;
                    }
                    s.library.podcast_set_subscribed(podcast.id, true).await?;
                    report.added += 1;
                    to_fetch.push(podcast);
                }
                let refreshed = refresh_many(&s, to_fetch).await?;
                report.failed = refreshed.failed;
                Ok(report)
            })
            .await?;
        self.services.events.emit(user_state_event());
        Ok(report)
    }

    /// 导出所有订阅为 OPML 2.0 文本。
    pub async fn podcast_export_opml(&self) -> Result<String> {
        let subs = self.podcast_subscriptions().await?;
        Ok(export_opml(&subs))
    }

    /// 读取播客单集的章节列表（优先返回 RSS 内嵌 Podlove 章节，否则按需拉取 `podcast:chapters` JSON 并缓存）。
    pub async fn podcast_episode_chapters(
        &self,
        episode_id: PodcastEpisodeId,
    ) -> Result<Vec<PodcastChapter>> {
        let s = self.services.clone();
        self.run(async move {
            let ep = s.library.podcast_episode(episode_id).await?;
            let key = podcast_chapters_key(ep.podcast_id, &ep.guid);
            if let Ok(Some(raw)) = s.library.get_setting(&key).await {
                if let Ok(list) = serde_json::from_str::<Vec<PodcastChapter>>(&raw) {
                    return Ok(list);
                }
            }
            let url_key = podcast_chapters_url_key(ep.podcast_id, &ep.guid);
            let Some(url) = s.library.get_setting(&url_key).await.ok().flatten() else {
                return Ok(Vec::new());
            };
            let url = validate_http_url(&url)?;
            let mut resp = tokio::time::timeout(
                CHAPTERS_TIMEOUT,
                s.podcast.client.get(&url).timeout(CHAPTERS_TIMEOUT).send(),
            )
            .await
            .map_err(|_| LekisError::new(ErrorCode::Network, "fetch podcast chapters timed out"))?
            .map_err(|e| {
                LekisError::new(ErrorCode::Network, format!("fetch podcast chapters: {e}"))
            })?;
            if !resp.status().is_success() {
                return Ok(Vec::new());
            }
            if resp
                .content_length()
                .is_some_and(|len| len > MAX_CHAPTERS_BYTES as u64)
            {
                return Err(LekisError::invalid("podcast chapters file is too large"));
            }
            let mut bytes = Vec::new();
            while let Some(chunk) = tokio::time::timeout(CHAPTERS_TIMEOUT, resp.chunk())
                .await
                .map_err(|_| {
                    LekisError::new(ErrorCode::Network, "read podcast chapters timed out")
                })?
                .map_err(|e| {
                    LekisError::new(ErrorCode::Network, format!("read podcast chapters: {e}"))
                })?
            {
                if bytes.len() + chunk.len() > MAX_CHAPTERS_BYTES {
                    return Err(LekisError::invalid("podcast chapters file is too large"));
                }
                bytes.extend_from_slice(&chunk);
            }
            let body = String::from_utf8_lossy(&bytes);
            #[derive(Deserialize)]
            struct JsonChaptersDoc {
                #[serde(default)]
                chapters: Vec<JsonChapterItem>,
            }
            #[derive(Deserialize)]
            #[serde(rename_all = "camelCase")]
            struct JsonChapterItem {
                start_time: f64,
                #[serde(default)]
                title: String,
                url: Option<String>,
                img: Option<String>,
            }
            let parsed: JsonChaptersDoc = match serde_json::from_str(&body) {
                Ok(doc) => doc,
                Err(_) => return Ok(Vec::new()),
            };
            let mut chapters: Vec<PodcastChapter> = parsed
                .chapters
                .into_iter()
                .filter(|c| {
                    !c.title.trim().is_empty()
                        && c.start_time.is_finite()
                        && c.start_time >= 0.0
                        && c.start_time * 1_000.0 <= MAX_DURATION_MS as f64
                })
                .map(|c| PodcastChapter {
                    start_ms: (c.start_time * 1_000.0) as u64,
                    title: c.title.trim().to_string(),
                    url: c.url,
                    img: c.img,
                })
                .collect();
            chapters.sort_by_key(|c| c.start_ms);
            if let Ok(raw) = serde_json::to_string(&chapters) {
                let _ = s.library.set_setting(&key, &raw).await;
            }
            Ok(chapters)
        })
        .await
    }

    /// 离线下载播客单集音频到本地目录（原子 `.part` 写入，播放时优先本地零流量播放）。
    pub async fn podcast_download_episode(&self, episode_id: PodcastEpisodeId) -> Result<String> {
        let s = self.services.clone();
        let path = self
            .run(async move {
                s.podcast.cancel_pending_auto_delete(episode_id);
                let ep = s.library.podcast_episode(episode_id).await?;
                let dir = s.config.data_dir.join("podcast_offline");
                tokio::fs::create_dir_all(&dir).await?;
                let ext = Url::parse(&ep.audio_url)
                    .ok()
                    .and_then(|u| {
                        u.path_segments()
                            .and_then(|mut segs| segs.next_back().map(str::to_string))
                    })
                    .and_then(|name| {
                        std::path::Path::new(&name)
                            .extension()
                            .and_then(|e| e.to_str())
                            .map(|e| e.to_ascii_lowercase())
                    })
                    .filter(|e| {
                        matches!(
                            e.as_str(),
                            "mp3" | "m4a" | "aac" | "ogg" | "opus" | "flac" | "wav"
                        )
                    })
                    .unwrap_or_else(|| "mp3".to_string());
                let final_path = dir.join(format!("ep-{}.{}", episode_id.0, ext));
                let part_path = dir.join(format!("ep-{}.{}.part", episode_id.0, now_ms()));
                let mut part_guard = PartFileGuard::new(part_path.clone());

                let mut resp = tokio::time::timeout(
                    DOWNLOAD_IDLE_TIMEOUT,
                    s.podcast.client.get(&ep.audio_url).send(),
                )
                .await
                .map_err(|_| {
                    LekisError::new(ErrorCode::Network, "podcast download request timed out")
                })?
                .map_err(|e| {
                    LekisError::new(
                        ErrorCode::Network,
                        format!("podcast download: {}", e.without_url()),
                    )
                })?;
                let expected_len =
                    lekis_playback::decode::url_source::validate_audio_response_headers(
                        resp.status(),
                        resp.headers(),
                        true,
                    )?;
                if expected_len.is_some_and(|n| n > MAX_EPISODE_BYTES) {
                    return Err(LekisError::invalid("podcast episode exceeds 1 GiB size cap"));
                }
                use tokio::io::AsyncWriteExt;
                let mut file = tokio::fs::File::create(&part_path).await?;
                let mut sniff_buf = Vec::with_capacity(512);
                let mut sniff_checked = false;
                let mut written: u64 = 0;
                loop {
                    let next_chunk =
                        tokio::time::timeout(DOWNLOAD_IDLE_TIMEOUT, resp.chunk()).await;
                    match next_chunk {
                        Ok(Ok(Some(bytes))) => {
                            if written.saturating_add(bytes.len() as u64) > MAX_EPISODE_BYTES {
                                drop(file);
                                return Err(LekisError::invalid(
                                    "podcast episode exceeds 1 GiB size cap",
                                ));
                            }
                            if !sniff_checked {
                                let take = (512 - sniff_buf.len()).min(bytes.len());
                                sniff_buf.extend_from_slice(&bytes[..take]);
                                if sniff_buf.len() >= 512 {
                                    lekis_playback::decode::url_source::validate_audio_payload_prefix(&sniff_buf)?;
                                    sniff_checked = true;
                                }
                            }
                            file.write_all(&bytes).await?;
                            written = written.saturating_add(bytes.len() as u64);
                        }
                        Ok(Ok(None)) => break,
                        Ok(Err(e)) => {
                            drop(file);
                            return Err(LekisError::new(
                                ErrorCode::Network,
                                format!("podcast download stream: {}", e.without_url()),
                            ));
                        }
                        Err(_) => {
                            drop(file);
                            return Err(LekisError::new(
                                ErrorCode::Network,
                                "podcast download idle timed out",
                            ));
                        }
                    }
                }
                if !sniff_checked {
                    lekis_playback::decode::url_source::validate_audio_payload_prefix(&sniff_buf)?;
                }
                lekis_playback::decode::url_source::validate_audio_transfer_len(
                    written,
                    expected_len,
                )?;
                file.flush().await?;
                drop(file);

                let offline_key = podcast_offline_key(episode_id);
                let previous_path = s
                    .library
                    .get_setting(&offline_key)
                    .await
                    .ok()
                    .flatten()
                    .map(|p| p.trim().to_string())
                    .filter(|p| !p.is_empty());

                // 若该单集正在播放且目标文件已存在，先释放播放句柄再覆盖，避免 Windows 共享违例。
                if final_path.exists()
                    && s.engine.snapshot().track_id == Some(episode_id.track_id())
                {
                    evict_episode_playback_handle(&s, episode_id).await;
                }
                if final_path.exists() {
                    if let Err(err) = tokio::fs::remove_file(&final_path).await {
                        if err.kind() != std::io::ErrorKind::NotFound {
                            return Err(err.into());
                        }
                    }
                }
                tokio::fs::rename(&part_path, &final_path).await?;
                part_guard.disarm();
                let path_str = final_path.to_string_lossy().to_string();
                s.library.set_setting(&offline_key, &path_str).await?;

                // 若重下后扩展名变化（例如 `.mp3` -> `.m4a`），顺手清理旧扩展名文件以免孤儿残留。
                if let Some(prev) = previous_path {
                    let prev_path = std::path::PathBuf::from(&prev);
                    if prev_path != final_path {
                        let _ = tokio::fs::remove_file(&prev_path).await;
                    }
                }
                Ok(path_str)
            })
            .await?;
        self.services.events.emit(user_state_event());
        Ok(path)
    }

    /// 删除已离线下载的播客单集本地文件。
    ///
    /// 删除前先驱逐活跃播放句柄（解决 Windows 文件锁）；仅在文件成功移除或已不存在时才清除离线记录键。
    pub async fn podcast_delete_episode_download(
        &self,
        episode_id: PodcastEpisodeId,
    ) -> Result<()> {
        let s = self.services.clone();
        self.run(async move {
            s.podcast.cancel_pending_auto_delete(episode_id);
            let key = podcast_offline_key(episode_id);
            let Some(path) = s
                .library
                .get_setting(&key)
                .await?
                .map(|p| p.trim().to_string())
                .filter(|p| !p.is_empty())
            else {
                return Ok(());
            };
            // 先释放可能持有该文件的解码器/输出句柄，再删除磁盘文件。
            evict_episode_playback_handle(&s, episode_id).await;
            match tokio::fs::remove_file(&path).await {
                Ok(()) => {
                    s.library.set_setting(&key, "").await?;
                }
                Err(e) if e.kind() == std::io::ErrorKind::NotFound => {
                    s.library.set_setting(&key, "").await?;
                }
                Err(e) => {
                    return Err(LekisError::new(
                        ErrorCode::Io,
                        format!("failed to remove downloaded podcast file {path}: {e}"),
                    ));
                }
            }
            Ok(())
        })
        .await?;
        self.services.events.emit(user_state_event());
        Ok(())
    }

    /// 查询播客单集是否已有本地离线文件（文件存在时返回绝对路径）。
    pub async fn podcast_episode_local_path(
        &self,
        episode_id: PodcastEpisodeId,
    ) -> Result<Option<String>> {
        let s = self.services.clone();
        self.run(async move {
            let key = podcast_offline_key(episode_id);
            let Some(path) = s.library.get_setting(&key).await? else {
                return Ok(None);
            };
            if path.trim().is_empty() || !std::path::Path::new(&path).is_file() {
                return Ok(None);
            }
            Ok(Some(path))
        })
        .await
    }

    /// 保存播放会话时顺带写回播客进度（由 `save_playback_state` 调用）。
    #[allow(dead_code)]
    pub(crate) async fn podcast_save_progress(&self, snap: &crate::PlaybackSnapshot) -> Result<()> {
        save_progress(&self.handle, &self.services, snap).await
    }
}

async fn evict_episode_playback_handle(
    s: &std::sync::Arc<crate::Services>,
    episode_id: PodcastEpisodeId,
) {
    let (tx, rx) = tokio::sync::oneshot::channel();
    if s.engine
        .send(lekis_playback::EngineCommand::EvictTrack {
            track_id: episode_id.track_id(),
            remove_from_queue: false,
            reply: tx,
        })
        .is_ok()
    {
        let _ = tokio::time::timeout(Duration::from_secs(5), rx).await;
    }
}

async fn try_remove_offline_episode_file(
    library: &lekis_library::Library,
    episode_id: PodcastEpisodeId,
) -> bool {
    let key = podcast_offline_key(episode_id);
    let Ok(Some(path)) = library.get_setting(&key).await else {
        return true;
    };
    let path = path.trim().to_string();
    if path.is_empty() {
        return true;
    }
    match tokio::fs::remove_file(&path).await {
        Ok(()) => {
            let _ = library.set_setting(&key, "").await;
            true
        }
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => {
            let _ = library.set_setting(&key, "").await;
            true
        }
        Err(e) => {
            tracing::debug!(
                target: "core::podcast",
                episode_id = episode_id.0,
                error = %e,
                "deferred podcast offline cleanup still blocked by open handle"
            );
            false
        }
    }
}

/// 保存播放会话时顺带写回播客进度（供 `PlaybackService` 调用）。
pub(crate) async fn save_progress(
    handle: &tokio::runtime::Handle,
    services: &std::sync::Arc<crate::Services>,
    snap: &crate::PlaybackSnapshot,
) -> Result<()> {
    let current_episode = snap.track_id.and_then(PodcastEpisodeId::from_track_id);
    let state = snap.state;
    let position = snap.position_ms;
    let ended = state == lekis_types::PlaybackState::Ended;
    let inactive = matches!(
        state,
        lekis_types::PlaybackState::Ended | lekis_types::PlaybackState::Idle
    );
    let duration = snap.duration_ms;
    let s = services.clone();
    let finished = crate::run_on(handle, async move {
        // 先处理已切歌或已结束的延迟自动清理单集（不在播放中删文件，且仅在 remove_file 成功/NotFound 时清键）。
        for pending_id in s
            .podcast
            .snapshot_pending_auto_deletes(current_episode, inactive)
        {
            if Some(pending_id) == current_episode && ended {
                evict_episode_playback_handle(&s, pending_id).await;
            }
            if try_remove_offline_episode_file(&s.library, pending_id).await {
                s.podcast.cancel_pending_auto_delete(pending_id);
            }
        }

        let Some(episode_id) = current_episode else {
            return Ok(false);
        };
        let episode = s.library.podcast_episode(episode_id).await?;
        let duration = if duration > 0 {
            duration
        } else {
            episode.duration_ms
        };
        let finished = ended || is_finished(position, duration);
        if finished {
            s.library
                .podcast_update_progress(episode_id, 0, Some(true), now_ms())
                .await?;
            // 播客已听单集自动清理离线文件（默认开启，节省存储空间）：
            // 不在 97% 播放中直接 unlink（避免 Windows 文件锁孤儿 / Unix 倒带失败），
            // 仅在 Ended 时立刻释放句柄删除，播放中则延迟到 Ended 或切歌后清理。
            let auto_clean = s
                .library
                .get_setting(crate::settings::PODCAST_AUTO_DELETE_PLAYED)
                .await
                .ok()
                .flatten()
                .map(|v| v.trim() != "false" && v.trim() != "0")
                .unwrap_or(true);
            if auto_clean {
                if ended {
                    evict_episode_playback_handle(&s, episode_id).await;
                    if try_remove_offline_episode_file(&s.library, episode_id).await {
                        s.podcast.cancel_pending_auto_delete(episode_id);
                    } else {
                        s.podcast.schedule_pending_auto_delete(episode_id);
                    }
                } else {
                    s.podcast.schedule_pending_auto_delete(episode_id);
                }
            }
        } else if position > 0 {
            s.podcast.cancel_pending_auto_delete(episode_id);
            let clear_played = if episode.played { Some(false) } else { None };
            s.library
                .podcast_update_progress(episode_id, position, clear_played, now_ms())
                .await?;
        }
        Ok(finished && !episode.played)
    })
    .await?;
    if finished {
        services.events.emit(user_state_event());
    }
    Ok(())
}

/// 标注目录结果是否已经在本地 / 已订阅。
async fn annotate(
    library: &lekis_library::Library,
    mut items: Vec<DirectoryPodcast>,
) -> Result<Vec<DirectoryPodcast>> {
    for item in &mut items {
        let local = match (&item.feed_url, item.itunes_id) {
            (Some(url), _) => library.podcast_by_feed_url(url).await?,
            (None, Some(id)) => library.podcast_by_itunes_id(id).await?,
            _ => None,
        };
        let local = match (local, item.itunes_id) {
            (None, Some(id)) if item.feed_url.is_some() => library.podcast_by_itunes_id(id).await?,
            (local, _) => local,
        };
        if let Some(p) = local {
            item.local_id = Some(p.id);
            item.subscribed = p.subscribed;
        }
    }
    Ok(items)
}

async fn fetch_and_store(
    s: &std::sync::Arc<crate::Services>,
    feed_url: &str,
    itunes_id: Option<i64>,
) -> Result<Podcast> {
    match s.podcast.fetch_feed(feed_url).await {
        Ok(mut parsed) => {
            parsed.podcast.itunes_id = itunes_id;
            let chapters = std::mem::take(&mut parsed.chapters);
            let chapters_urls = std::mem::take(&mut parsed.chapters_urls);
            let stored = s
                .library
                .podcast_store_feed(parsed.podcast, parsed.episodes)
                .await?;
            for (guid, list) in chapters {
                if let Ok(raw) = serde_json::to_string(&list) {
                    let _ = s
                        .library
                        .set_setting(&podcast_chapters_key(stored.id, &guid), &raw)
                        .await;
                }
            }
            for (guid, url) in chapters_urls {
                let _ = s
                    .library
                    .set_setting(&podcast_chapters_url_key(stored.id, &guid), &url)
                    .await;
            }
            Ok(stored)
        }
        Err(e) => {
            if let Some(p) = s.library.podcast_by_feed_url(feed_url).await? {
                s.library
                    .podcast_set_error(p.id, Some(e.message.clone()))
                    .await?;
            }
            Err(e)
        }
    }
}

async fn refresh_many(
    s: &std::sync::Arc<crate::Services>,
    podcasts: Vec<Podcast>,
) -> Result<PodcastRefreshReport> {
    let mut report = PodcastRefreshReport::default();
    for chunk in podcasts.chunks(REFRESH_CONCURRENCY) {
        let mut set = tokio::task::JoinSet::new();
        for p in chunk {
            let s = s.clone();
            let p = p.clone();
            set.spawn(async move {
                let before = p.episode_count;
                fetch_and_store(&s, &p.feed_url, None)
                    .await
                    .map(|after| after.episode_count.saturating_sub(before))
            });
        }
        while let Some(result) = set.join_next().await {
            match result {
                Ok(Ok(new)) => {
                    report.refreshed += 1;
                    report.new_episodes += new;
                }
                Ok(Err(e)) => {
                    tracing::debug!(target: "core::podcast", error = %e.message, "feed refresh failed");
                    report.failed += 1;
                }
                Err(e) => {
                    tracing::warn!(target: "core::podcast", error = %e, "feed refresh task failed");
                    report.failed += 1;
                }
            }
        }
    }
    Ok(report)
}
