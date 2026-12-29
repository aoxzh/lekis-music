//! 元数据补全流水线（ENR-01~12）。
//!
//! 把 `lekis-enrich` 的提供方能力接进核心：
//!
//! ```text
//! Track → TrackHint → 并发问所有提供方 → 逐条打分（ENR-05）
//!       → ≥0.85 自动应用（写覆盖层 / 封面 / 歌词，不改原文件）
//!       → 0.5~0.85 进待确认队列（enrich_candidate）
//!       → <0.5 丢弃
//! ```
//!
//! 自动应用的封面会把图片下载下来、缩放成档位、编码 WebP 落到本机缓存目录
//! （数据库只存元数据），然后把 `artwork` 行和
//! 曲目/专辑的 `artwork_id` 一起写好。歌词直接进 `lyrics` 表。
//!
//! 所有网络失败都只记日志，不打断整批补全：一个提供方挂了不能影响另一个。

use crate::config::CoreConfig;
use crate::enrich_providers::{EnrichProviderInfo, EnrichProviderTestResult, ProviderRegistry};
use crate::platform::{CredentialStore, MemoryCredentialStore};
use lekis_enrich::artist_image::ArtistImages;
use lekis_enrich::artwork_ingest;
use lekis_enrich::{
    decide, ArtworkPayload, ArtworkProvider, Candidate, Decision, LyricsPayload, LyricsProvider,
    QqLyrics, TrackHint, AUTO_APPLY_THRESHOLD,
};
use lekis_library::{cache_relative_path, Library, NewEnrichCandidate};
use lekis_types::*;
use std::sync::Arc;

/// 在线查不到头像的艺人，隔多久再查一次（30 天）。
const ARTIST_MISS_RETRY_MS: i64 = 30 * 24 * 60 * 60 * 1000;

/// "群星" / "未知艺人" 这类占位名不去查头像。
fn is_placeholder_artist(name: &str) -> bool {
    let n = lekis_library::normalize::norm_key(name);
    n.is_empty()
        || matches!(
            n.as_str(),
            "various artists"
                | "various"
                | "va"
                | "unknown"
                | "unknown artist"
                | "群星"
                | "未知"
                | "未知艺人"
                | "未知歌手"
                | "佚名"
                | "[unknown]"
        )
}

/// 一次补全最多保留多少条候选。
const MAX_PROVIDERS_PER_KIND: usize = 8;

/// 按需播放/重试歌词时，强候选（例如 AMLL 无时长、视频标题推导出的身份）
/// 分数被压在自动应用阈值以下。这里允许它们直接显示，避免歌词面板空着；
/// 批量补全仍走 0.85 / 0.5 的自动应用与待确认流程。
const ON_DEMAND_REVIEW_ACTIVATION_THRESHOLD: f32 = 0.8;

const QQ_EXAMPLE_ID: &str = "dev.lekis.example.qq-lyrics";

fn lyrics_source_key(source: &str) -> &str {
    if source.strip_prefix("plugin:") == Some(QQ_EXAMPLE_ID) {
        QqLyrics::NAME
    } else {
        source
    }
}

/// 补全范围设置键：`all`（默认）/ `artwork`（仅封面）/ `lyrics`（仅歌词）。
const ENRICH_SCOPE_SETTING_KEY: &str = "enrich.scope";

/// 缓存里为每张封面生成的尺寸档位（ENR-12：列表 128/256、网格 512、正在播放页 1024）。
const ARTWORK_TIERS: [u32; 4] = artwork_ingest::THUMBNAIL_WIDTHS;

/// 单曲在线补全的“确实无匹配”标记（仅当所有提供方正常返回且既无自动应用也无待确认候选时置为 `true`）。
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub(crate) struct EnrichMisses {
    pub(crate) lyrics_missed: bool,
    pub(crate) artwork_missed: bool,
}

/// 控制单曲在线补全跳过哪些已被其它设备标记为近期无匹配的维度。
#[derive(Debug, Clone, Copy, Default)]
pub(crate) struct EnrichSkip {
    pub(crate) skip_lyrics: bool,
    pub(crate) skip_artwork: bool,
}

/// 一次补全的结果统计。
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct EnrichReport {
    /// 自动应用的条数（歌词 + 封面）。
    pub auto_applied: u32,
    /// 进入待确认队列的条数。
    pub queued: u32,
    /// 丢弃的条数。
    pub discarded: u32,
}

impl EnrichReport {
    /// 累加另一份统计（歌词、封面各跑一遍后合并）。
    fn absorb(&mut self, other: Self) {
        self.auto_applied += other.auto_applied;
        self.queued += other.queued;
        self.discarded += other.discarded;
    }
}

/// 补全流水线。持有所有免 Key 提供方实例（内部有连接池、限速器和缓存）以及动态注册表/熔断器。
pub(crate) struct EnrichPipeline {
    /// 测试注入用的歌词提供方列表；生产环境走 `registry`。
    lyrics_providers: Vec<Box<dyn LyricsProvider>>,
    /// 测试注入用的封面提供方列表；生产环境走 `registry`。
    artwork_providers: Vec<Box<dyn ArtworkProvider>>,
    /// 生产环境动态提供方注册表（含内置免 Key 源、用户 Key 源、自定义 HTTP API 与熔断器）。
    registry: Option<Arc<ProviderRegistry>>,
    /// 系统加密凭据库（读取用户配置的官方 API Key 与自定义源密钥）。
    credentials: Arc<dyn CredentialStore>,
    cache_dir: std::path::PathBuf,
    /// 艺人头像检索（网易云 / Deezer）。
    artist_images: Option<ArtistImages>,
    /// 串行化头像检索，避免列表和详情页同时为同一个艺人下载。
    artist_lock: tokio::sync::Mutex<()>,
    /// 本次运行已经试过的艺人（网络失败也不在同一次运行里反复重试）。
    artist_tried: std::sync::Mutex<std::collections::HashSet<ArtistId>>,
}

/// 手动搜索封面返回的一条候选。
#[derive(Debug, Clone)]
pub struct ArtworkSearchResult {
    /// 图片 URL（用于预览与下载入库）。
    pub url: String,
    /// 来源名（如 `itunes`、`deezer`、`netease`、`vocadb`、`coverartarchive`）。
    pub source: String,
    /// 宽度（提供方未给出时为 `None`）。
    pub width: Option<u32>,
    /// 高度（提供方未给出时为 `None`）。
    pub height: Option<u32>,
    /// 匹配到的曲目/专辑标题。
    pub title: Option<String>,
    /// 匹配到的艺人。
    pub artist: Option<String>,
    /// 匹配到的专辑。
    pub album: Option<String>,
    /// 匹配分数（`0.0..=1.0`）。
    pub score: f32,
}

impl EnrichPipeline {
    /// 构造流水线（测试默认内存凭据库）。
    #[allow(dead_code)]
    pub(crate) fn new(config: &CoreConfig) -> Self {
        Self::new_with_credentials(config, Arc::new(MemoryCredentialStore::default()))
    }

    /// 构造流水线并注入系统加密凭据库（支持内置需 Key 源与用户自定义 HTTP API）。
    pub(crate) fn new_with_credentials(
        config: &CoreConfig,
        credentials: Arc<dyn CredentialStore>,
    ) -> Self {
        Self {
            lyrics_providers: Vec::new(),
            artwork_providers: Vec::new(),
            registry: Some(Arc::new(ProviderRegistry::new())),
            credentials,
            cache_dir: config.cache_dir.clone(),
            artist_images: ArtistImages::new().ok(),
            artist_lock: tokio::sync::Mutex::new(()),
            artist_tried: Default::default(),
        }
    }

    /// 列出全部内置 + 自定义元数据提供方状态（供高级设置页展示）。
    pub(crate) async fn providers_status(&self, library: &Library) -> Vec<EnrichProviderInfo> {
        let Some(reg) = &self.registry else {
            return Vec::new();
        };
        reg.list_providers_status(library, self.credentials.as_ref())
            .await
    }

    /// 重置所有元数据提供方的熔断器。
    pub(crate) fn reset_circuit_breakers(&self) {
        if let Some(reg) = &self.registry {
            reg.reset_circuit_breakers();
        }
    }

    /// 现场测试指定封面或歌词提供方。
    pub(crate) async fn test_provider(
        &self,
        library: &Library,
        provider_id: &str,
        kind: &str,
        title: String,
        artist: String,
        album: Option<String>,
    ) -> Result<EnrichProviderTestResult> {
        let Some(reg) = &self.registry else {
            return Err(LekisError::unsupported("当前测试流水线不支持提供方检测"));
        };
        let hint = TrackHint {
            title: title.trim().to_string(),
            artists: if artist.trim().is_empty() {
                Vec::new()
            } else {
                vec![artist.trim().to_string()]
            },
            album: album
                .map(|a| a.trim().to_string())
                .filter(|a| !a.is_empty()),
            duration_ms: 0,
            mbid_recording: None,
            mbid_release: None,
        };
        Ok(reg
            .test_provider(library, self.credentials.as_ref(), provider_id, kind, hint)
            .await)
    }

    fn has_any_lyrics_provider(&self) -> bool {
        self.registry.is_some() || !self.lyrics_providers.is_empty()
    }

    fn has_any_artwork_provider(&self) -> bool {
        self.registry.is_some() || !self.artwork_providers.is_empty()
    }

    async fn query_lyrics_cascade_with_library(
        &self,
        library: Option<&Library>,
        hint: &TrackHint,
    ) -> Result<Vec<Candidate<LyricsPayload>>> {
        let mut all = Vec::new();
        let mut first_error = None;

        if let (Some(reg), Some(lib)) = (&self.registry, library) {
            let chain = reg
                .resolve_lyrics_chain(lib, self.credentials.as_ref())
                .await;
            for (id, provider) in chain {
                let breaker = reg.breaker_for("lyrics", &id);
                if !breaker.allow() {
                    tracing::debug!(target: "lekis_core::enrich", provider = %id, "歌词提供方处于熔断冷却期，跳过");
                    continue;
                }
                match tokio::time::timeout(
                    std::time::Duration::from_secs(12),
                    provider.find_lyrics(hint),
                )
                .await
                {
                    Ok(Ok(list)) => {
                        breaker.record_success();
                        let has_synced_hit = list.iter().any(|c| {
                            c.payload.format != LyricsFormat::Plain
                                && c.provider_confidence >= AUTO_APPLY_THRESHOLD
                        });
                        all.extend(list);
                        if has_synced_hit {
                            break;
                        }
                    }
                    Ok(Err(error)) => {
                        if matches!(error.code, ErrorCode::Network | ErrorCode::RateLimited) {
                            breaker.record_failure();
                        }
                        tracing::warn!(target: "lekis_core::enrich", provider = %id, code = %error.code.as_str(), "歌词提供方查询失败，继续下一个");
                        first_error.get_or_insert(error);
                    }
                    Err(_) => {
                        breaker.record_failure();
                        tracing::warn!(target: "lekis_core::enrich", provider = %id, "歌词提供方查询超时，继续下一个");
                        first_error.get_or_insert_with(|| {
                            LekisError::new(ErrorCode::Network, "lyric provider timeout")
                        });
                    }
                }
            }
        } else {
            for provider in &self.lyrics_providers {
                match provider.find_lyrics(hint).await {
                    Ok(list) => {
                        let has_synced_hit = list.iter().any(|c| {
                            c.payload.format != LyricsFormat::Plain
                                && c.provider_confidence >= AUTO_APPLY_THRESHOLD
                        });
                        all.extend(list);
                        if has_synced_hit {
                            break;
                        }
                    }
                    Err(error) => {
                        tracing::warn!(target: "lekis_core::enrich", provider = provider.name(), code = %error.code.as_str(), "歌词提供方查询失败，继续下一个");
                        first_error.get_or_insert(error);
                    }
                }
            }
        }

        all.sort_by(|a, b| {
            let rank = |c: &Candidate<LyricsPayload>| {
                (
                    c.provider_confidence >= AUTO_APPLY_THRESHOLD,
                    c.payload.format != LyricsFormat::Plain,
                )
            };
            rank(b)
                .cmp(&rank(a))
                .then_with(|| b.provider_confidence.total_cmp(&a.provider_confidence))
        });
        if all.is_empty() {
            if let Some(error) = first_error {
                return Err(error);
            }
        }
        Ok(all)
    }

    #[cfg(test)]
    async fn query_lyrics_cascade(
        &self,
        hint: &TrackHint,
    ) -> Result<Vec<Candidate<LyricsPayload>>> {
        self.query_lyrics_cascade_with_library(None, hint).await
    }

    pub(crate) async fn manual_lyric_search(
        &self,
        library: &Library,
        track_id: TrackId,
        title: String,
        artist: String,
    ) -> Result<Vec<lekis_library::LyricSearchVersion>> {
        use futures_util::{stream, StreamExt};
        let title = title.trim();
        let artist = artist.trim();
        if title.is_empty() || title.chars().count() > 512 || artist.chars().count() > 512 {
            return Err(LekisError::invalid("invalid lyric search title or artist"));
        }
        let track = library.get_track(track_id).await?;
        let hint = TrackHint {
            title: title.to_owned(),
            artists: if artist.is_empty() {
                vec![]
            } else {
                vec![artist.to_owned()]
            },
            duration_ms: track.duration_ms,
            ..Default::default()
        };
        let hint = &hint;
        let responses = if let Some(reg) = &self.registry {
            let chain = reg
                .resolve_lyrics_chain(library, self.credentials.as_ref())
                .await;
            let requests = chain
                .into_iter()
                .enumerate()
                .filter(|(_, (id, _))| id != "lyrics.ovh")
                .map(|(order, (_, provider))| async move {
                    let result = tokio::time::timeout(
                        std::time::Duration::from_secs(12),
                        provider.search_lyrics(hint),
                    )
                    .await
                    .map_err(|_| LekisError::new(ErrorCode::Network, "lyric provider timeout"))
                    .and_then(|r| r);
                    (order, result)
                })
                .collect::<Vec<_>>();
            stream::iter(requests)
                .buffer_unordered(4)
                .collect::<Vec<_>>()
                .await
        } else {
            let mut requests = Vec::new();
            for (order, provider) in self.lyrics_providers.iter().enumerate() {
                if provider.name() == "lyrics.ovh" {
                    continue;
                }
                requests.push(async move {
                    let result = tokio::time::timeout(
                        std::time::Duration::from_secs(12),
                        provider.search_lyrics(hint),
                    )
                    .await
                    .map_err(|_| LekisError::new(ErrorCode::Network, "lyric provider timeout"))
                    .and_then(|r| r);
                    (order, result)
                });
            }
            stream::iter(requests)
                .buffer_unordered(3)
                .collect::<Vec<_>>()
                .await
        };
        let mut candidates = Vec::new();
        let mut error = None;
        for (order, result) in responses {
            match result {
                Ok(list) => candidates.extend(list.into_iter().map(|candidate| (order, candidate))),
                Err(e) => {
                    error.get_or_insert(e);
                }
            }
        }
        if candidates.is_empty() {
            return error.map_or_else(|| Ok(Vec::new()), Err);
        }
        candidates.sort_by(|(order_a, a), (order_b, b)| {
            b.provider_confidence
                .total_cmp(&a.provider_confidence)
                .then(order_a.cmp(order_b))
        });
        let versions = candidates
            .into_iter()
            .take(20)
            .map(|(_, c)| lekis_library::LyricSearchVersion {
                row: lekis_library::LyricsRow {
                    id: 0,
                    track_id,
                    lyrics: Lyrics {
                        source: c.source,
                        format: c.payload.format,
                        content: c.payload.content,
                        offset_ms: 0,
                        confidence: c.provider_confidence,
                    },
                    is_active: false,
                    created_at: 0,
                },
                title: Some(c.matched.title).filter(|s| !s.trim().is_empty()),
                artists: c.matched.artists,
                album: c.matched.album,
                duration_ms: i64::try_from(c.matched.duration_ms).ok().filter(|d| *d > 0),
            })
            .collect();
        library.store_lyric_search(track_id, versions).await
    }

    // Stop only after an image has actually downloaded and decoded. A matching
    // MusicBrainz release can have no CAA image; its guessed URL is not success.
    // 生产流水线按梯队并发竞速（Jellyfin 思路）：同一梯队快源并行查，任一高置信度成功落盘即立刻终止，
    // 不可达源经熔断器快速跳过，并把识别出的 Release MBID 持久化回专辑供后续直连。
    async fn fill_artwork(
        &self,
        library: &Library,
        track: &Track,
        hint: &TrackHint,
    ) -> Result<(EnrichReport, bool)> {
        use futures_util::{stream, StreamExt};

        let mut report = EnrichReport::default();
        let mut any_error = false;

        if let Some(reg) = &self.registry {
            let chain = reg
                .resolve_artwork_chain(library, self.credentials.as_ref())
                .await;
            // 按 tier 顺序分组，每组内最多 4 路并发竞速。
            let mut waves: Vec<Vec<(String, Arc<dyn ArtworkProvider>)>> = Vec::new();
            let mut current_tier: Option<u8> = None;
            for (id, tier, provider) in chain {
                // 明确需要 MBID 的提供方在没有 MBID 时直接免调度。
                if matches!(id.as_str(), "coverartarchive" | "fanarttv")
                    && hint.mbid_release.is_none()
                {
                    continue;
                }
                if current_tier != Some(tier) {
                    waves.push(Vec::new());
                    current_tier = Some(tier);
                }
                if let Some(last) = waves.last_mut() {
                    last.push((id, provider));
                }
            }

            for wave in waves {
                let mut tasks = Vec::new();
                for (order, (id, provider)) in wave.into_iter().enumerate() {
                    let breaker = reg.breaker_for("artwork", &id);
                    if !breaker.allow() {
                        tracing::debug!(target: "lekis_core::enrich", provider = %id, "封面提供方处于熔断冷却期，跳过");
                        continue;
                    }
                    let hint_ref = hint;
                    tasks.push(async move {
                        let res = tokio::time::timeout(
                            std::time::Duration::from_secs(12),
                            provider.find_artwork(hint_ref),
                        )
                        .await;
                        (order, id, breaker, res)
                    });
                }
                if tasks.is_empty() {
                    continue;
                }
                let mut results = stream::iter(tasks)
                    .buffer_unordered(4)
                    .collect::<Vec<_>>()
                    .await;
                results.sort_by_key(|(order, _, _, _)| *order);

                let mut wave_candidates: Vec<Candidate<ArtworkPayload>> = Vec::new();
                for (_, id, breaker, outcome) in results {
                    match outcome {
                        Ok(Ok(list)) => {
                            breaker.record_success();
                            wave_candidates.extend(list);
                        }
                        Ok(Err(error)) => {
                            any_error = true;
                            if matches!(error.code, ErrorCode::Network | ErrorCode::RateLimited) {
                                breaker.record_failure();
                            }
                            tracing::warn!(target: "lekis_core::enrich", provider = %id, code = %error.code.as_str(), "封面来源暂不可用，继续下一个");
                        }
                        Err(_) => {
                            any_error = true;
                            breaker.record_failure();
                            tracing::warn!(target: "lekis_core::enrich", provider = %id, "封面来源超时，继续下一个");
                        }
                    }
                }

                // 波次内按置信度优先排序，高把握的封面最先下载落盘。
                wave_candidates
                    .sort_by(|a, b| b.provider_confidence.total_cmp(&a.provider_confidence));
                if !wave_candidates.is_empty() {
                    let result = self
                        .apply_artwork(library, track, hint, wave_candidates)
                        .await?;
                    let applied = result.auto_applied > 0;
                    report.absorb(result);
                    if applied {
                        break;
                    }
                }
            }
            return Ok((report, any_error));
        }

        // 测试注入的确定性串行分支。
        for provider in &self.artwork_providers {
            match provider.find_artwork(hint).await {
                Ok(candidates) => {
                    let result = self.apply_artwork(library, track, hint, candidates).await?;
                    let applied = result.auto_applied > 0;
                    report.absorb(result);
                    if applied {
                        break;
                    }
                }
                Err(error) => {
                    any_error = true;
                    tracing::warn!(target: "lekis_core::enrich", provider=provider.name(), code=%error.code.as_str(), "封面来源暂不可用，继续下一个")
                }
            }
        }
        Ok((report, any_error))
    }

    pub(crate) async fn fetch_plugin_lyrics(
        &self,
        library: &Library,
        manager: &crate::plugins::PluginManager,
        track_id: TrackId,
    ) -> Result<()> {
        let mut available = manager.list().await?;
        let has_builtin_qq = self.registry.is_some()
            || self
                .lyrics_providers
                .iter()
                .any(|p| p.name() == QqLyrics::NAME);
        if has_builtin_qq {
            available.retain(|plugin| plugin.id != QQ_EXAMPLE_ID);
        }
        if !available
            .iter()
            .any(|p| p.enabled && p.kinds.iter().any(|k| k == "lyrics" || k == "source"))
        {
            return Ok(());
        }
        let track = library.get_track(track_id).await?;
        let hint = hint_for(&track, library).await?;
        let candidates = manager.lyric_candidates(available, track_id, &hint).await?;
        if !candidates.is_empty() {
            self.apply_lyrics(library, track_id, &hint, candidates, false)
                .await?;
        }
        Ok(())
    }

    /// 只查歌词（按优先级级联所有免 Key 歌词源）。播放时按需调用，不碰封面。
    pub(crate) async fn fetch_lyrics(
        &self,
        library: &Library,
        track_id: TrackId,
        force: bool,
    ) -> Result<bool> {
        if !self.has_any_lyrics_provider() {
            return Ok(false);
        }
        if !force && library.active_lyrics(track_id).await?.is_some() {
            return Ok(false);
        }
        let track = library.get_track(track_id).await?;
        let hint = hint_for(&track, library).await?;
        let candidates = self
            .query_lyrics_cascade_with_library(Some(library), &hint)
            .await?;
        let found = !candidates.is_empty();
        self.apply_lyrics(library, track_id, &hint, candidates, true)
            .await?;
        Ok(found)
    }

    /// 对一首歌跑一次补全（遵守 `enrich.scope`：`all` / `artwork` / `lyrics`）。
    #[allow(dead_code)]
    pub(crate) async fn enrich_track(
        &self,
        library: &Library,
        track_id: TrackId,
    ) -> Result<EnrichReport> {
        let (report, _) = self
            .enrich_track_with_skip(library, track_id, EnrichSkip::default())
            .await?;
        Ok(report)
    }

    /// 对一首歌跑一次补全，同时支持跳过 `.lekis-meta.json` 近期负缓存并返回本次是否确无匹配。
    pub(crate) async fn enrich_track_with_skip(
        &self,
        library: &Library,
        track_id: TrackId,
        skip: EnrichSkip,
    ) -> Result<(EnrichReport, EnrichMisses)> {
        let scope = library
            .get_setting(ENRICH_SCOPE_SETTING_KEY)
            .await
            .ok()
            .flatten()
            .unwrap_or_else(|| "all".to_string());
        let want_lyrics = scope != "artwork" && !skip.skip_lyrics;
        let want_artwork = scope != "lyrics" && !skip.skip_artwork;

        let track = library.get_track(track_id).await?;
        let hint = hint_for(&track, library).await?;
        let mut report = EnrichReport::default();
        let mut misses = EnrichMisses::default();

        // ---- 歌词（ENR-03）----
        if want_lyrics && library.active_lyrics(track_id).await?.is_none() {
            match self
                .query_lyrics_cascade_with_library(Some(library), &hint)
                .await
            {
                Ok(candidates) => {
                    let r = self
                        .apply_lyrics(library, track_id, &hint, candidates, false)
                        .await?;
                    if r.auto_applied == 0 && r.queued == 0 && self.has_any_lyrics_provider() {
                        misses.lyrics_missed = true;
                    }
                    report.absorb(r);
                }
                // Batch enrichment should still fetch artwork when every lyrics
                // source is unavailable. Explicit fetch/retry keeps typed errors.
                Err(error) => {
                    tracing::warn!(target: "lekis_core::enrich", code = %error.code.as_str(), "歌词查询失败，继续补全封面")
                }
            }
        }

        // ---- 封面（ENR-01）：仅对本地音乐与 NAS 文件系统源补全，插件与媒体服务器使用自有封面逻辑 ----
        if want_artwork
            && track_allows_auto_artwork_enrich(library, track_id).await?
            && library.effective_artwork_id(track_id).await?.is_none()
        {
            let (r, any_error) = self.fill_artwork(library, &track, &hint).await?;
            if !any_error && r.auto_applied == 0 && r.queued == 0 && self.has_any_artwork_provider()
            {
                misses.artwork_missed = true;
            }
            report.absorb(r);
        }

        Ok((report, misses))
    }

    /// 逐条处理歌词候选。
    async fn apply_lyrics(
        &self,
        library: &Library,
        track_id: TrackId,
        _hint: &TrackHint,
        candidates: Vec<Candidate<LyricsPayload>>,
        activate_review: bool,
    ) -> Result<EnrichReport> {
        let mut report = EnrichReport::default();
        let mut queued: Vec<(i64, NewEnrichCandidate)> = Vec::new();
        let existing = library.list_lyrics(track_id).await?;
        let mut selected = existing.iter().find(|row| row.is_active).map(|row| row.id);
        let mut best_review: Option<(i64, f32, LyricsFormat)> = None;
        let mut seen = Vec::new();
        for candidate in &candidates {
            let identity = (lyrics_source_key(&candidate.source), &candidate.payload);
            if seen.contains(&identity) {
                continue;
            }
            if seen.len() == MAX_PROVIDERS_PER_KIND {
                break;
            }
            seen.push(identity);
            // Providers already combine metadata identity and their own reliability.
            let score = candidate.provider_confidence;
            let decision = decide(score);
            if matches!(decision, Decision::Discard) {
                report.discarded += 1;
                continue;
            }
            let lyrics = Lyrics {
                format: candidate.payload.format,
                content: candidate.payload.content.clone(),
                source: candidate.source.clone(),
                offset_ms: 0,
                confidence: score,
            };
            let existing_row = existing.iter().find(|row| {
                lyrics_source_key(&row.lyrics.source) == lyrics_source_key(&lyrics.source)
                    && row.lyrics.format == lyrics.format
                    && row.lyrics.content == lyrics.content
            });
            let id = if let Some(row) = existing_row {
                row.id
            } else {
                library
                    .save_lyrics_inactive(track_id, lyrics.clone())
                    .await?
            };
            match decision {
                Decision::AutoApply => {
                    if selected.is_none() {
                        selected = Some(id);
                        report.auto_applied += 1;
                    }
                }
                Decision::Review => {
                    let synced = lyrics.format != LyricsFormat::Plain;
                    let better = best_review.is_none_or(|(_, best_score, best_format)| {
                        let best_synced = best_format != LyricsFormat::Plain;
                        (synced && !best_synced) || (synced == best_synced && score > best_score)
                    });
                    if better {
                        best_review = Some((id, score, lyrics.format));
                    }
                    queued.push((id, NewEnrichCandidate {
                        track_id: Some(track_id), album_id: None, kind: "lyrics".into(),
                        payload_json: serde_json::json!({ "format": format_to_str(lyrics.format), "content": lyrics.content }).to_string(),
                        source: existing_row.map(|row| &row.lyrics.source).unwrap_or(&candidate.source).clone(), score,
                    }));
                }
                Decision::Discard => {}
            }
        }
        // On-demand playback/retry should show the best strong candidate instead
        // of leaving the lyrics pane empty. A user-selected version is never
        // replaced; batch enrichment still keeps review candidates for review.
        if selected.is_none() && activate_review {
            if let Some((id, score, _format)) = best_review {
                if score >= ON_DEMAND_REVIEW_ACTIVATION_THRESHOLD {
                    selected = Some(id);
                    report.auto_applied += 1;
                    queued.retain(|(candidate_id, _)| *candidate_id != id);
                }
            }
        }
        if let Some(id) = selected {
            library.activate_lyrics_if_empty(track_id, id).await?;
        }
        report.queued = library
            .insert_enrich_candidates(queued.into_iter().map(|(_, candidate)| candidate).collect())
            .await? as u32;
        Ok(report)
    }

    /// 逐条处理封面候选。
    async fn apply_artwork(
        &self,
        library: &Library,
        track: &Track,
        hint: &TrackHint,
        candidates: Vec<Candidate<ArtworkPayload>>,
    ) -> Result<EnrichReport> {
        let mut report = EnrichReport::default();
        let mut queued: Vec<NewEnrichCandidate> = Vec::new();
        let custom_apis = crate::enrich_providers::load_custom_apis(library).await;

        for candidate in candidates.into_iter().take(MAX_PROVIDERS_PER_KIND) {
            // Built-in providers already score metadata once (see providers.rs).
            let score = candidate.provider_confidence.clamp(0.0, 1.0);
            let custom_cfg = candidate.source.strip_prefix("custom:").and_then(|id| {
                custom_apis.iter().find(|c| {
                    c.id == id && c.kind == lekis_enrich::custom_api::CustomApiKind::Artwork
                })
            });
            let custom_secret =
                custom_cfg.and_then(|cfg| self.credentials.get(&cfg.credential_ref()));
            let safe_url = lekis_enrich::custom_api::redact_secret_from_url(
                &candidate.payload.url,
                custom_secret.as_deref(),
            );
            let payload_json = serde_json::json!({
                "url": safe_url,
                "width": candidate.payload.width,
                "height": candidate.payload.height,
            })
            .to_string();

            match decide(score) {
                Decision::AutoApply => {
                    let store_res = match custom_cfg {
                        Some(cfg)
                            if cfg.response_mode
                                == lekis_enrich::custom_api::CustomApiResponseMode::DirectImage =>
                        {
                            match lekis_enrich::custom_api::fetch_custom_direct_image(
                                cfg,
                                custom_secret.as_deref(),
                                hint,
                            )
                            .await
                            {
                                Ok(raw) => {
                                    store_artwork_bytes(
                                        &self.cache_dir,
                                        library,
                                        ArtworkTarget {
                                            track_id: None,
                                            album_id: None,
                                            replace_album: false,
                                        },
                                        raw,
                                        &candidate.source,
                                    )
                                    .await
                                }
                                Err(err) => Err(err),
                            }
                        }
                        _ => {
                            store_artwork(
                                &self.cache_dir,
                                library,
                                ArtworkTarget {
                                    track_id: None,
                                    album_id: None,
                                    replace_album: false,
                                },
                                &candidate.payload.url,
                                &candidate.source,
                            )
                            .await
                        }
                    };
                    match store_res {
                        Ok(artwork_id) => {
                            // The user may have selected a cover while the download was running.
                            // Attach only if both track and album are still uncovered.
                            if library
                                .set_track_artwork_if_missing(track.id, artwork_id)
                                .await?
                            {
                                report.auto_applied += 1;
                            }
                            // Jellyfin ProviderIds 思路：命中时把识别出的 Release MBID 持久化回专辑，
                            // 下次刷新或查高清封面（Cover Art Archive / fanart.tv）可直接直达。
                            if let (Some(album_id), Some(mbid)) =
                                (track.album_id, candidate.matched.mbid_release.as_ref())
                            {
                                let _ = library
                                    .set_album_mbid_release_if_missing(album_id, mbid.clone())
                                    .await;
                            }
                            break;
                        }
                        Err(e) => {
                            // 下载/解码失败的失效图直接跳过，避免把破图放进待确认误导用户。
                            tracing::warn!(
                                target: "lekis_core::enrich",
                                provider = %candidate.source,
                                code = %e.code.as_str(),
                                "高置信度封面下载/处理失败，跳过并尝试下一条候选"
                            );
                            report.discarded += 1;
                        }
                    }
                }
                Decision::Review => queued.push(NewEnrichCandidate {
                    track_id: Some(track.id),
                    album_id: track.album_id,
                    kind: "artwork".into(),
                    payload_json,
                    source: candidate.source,
                    score,
                }),
                Decision::Discard => report.discarded += 1,
            }
        }

        report.queued = library.insert_enrich_candidates(queued).await? as u32;
        Ok(report)
    }

    /// 艺人头像：已有就直接返回；没有就在线找一次（网易云 / Deezer，名字须一致），
    /// 下载进封面缓存并写回 `artist.artwork_id`。找不到的记一笔，[`ARTIST_MISS_RETRY_MS`] 内不再查。
    pub(crate) async fn artist_artwork(
        &self,
        library: &Library,
        id: ArtistId,
    ) -> Result<Option<lekis_library::ArtworkRow>> {
        if let Some(artwork_id) = library.get_artist(id).await?.artwork_id {
            return library.get_artwork(artwork_id).await.map(Some);
        }
        let Some(images) = &self.artist_images else {
            return Ok(None);
        };
        let _guard = self.artist_lock.lock().await;
        // 排队期间可能已经被别的调用补上了。
        let artist = library.get_artist(id).await?;
        if let Some(artwork_id) = artist.artwork_id {
            return library.get_artwork(artwork_id).await.map(Some);
        }
        if !self
            .artist_tried
            .lock()
            .map(|mut t| t.insert(id))
            .unwrap_or(false)
        {
            return Ok(None);
        }
        if is_placeholder_artist(&artist.name) {
            return Ok(None);
        }
        let miss_key = format!("artist.image.miss.{}", id.0);
        if let Some(at) = library.get_setting(&miss_key).await? {
            if now_ms() - at.parse::<i64>().unwrap_or(0) < ARTIST_MISS_RETRY_MS {
                return Ok(None);
            }
        }

        let same = |a: &str, b: &str| {
            lekis_library::normalize::norm_key(a) == lekis_library::normalize::norm_key(b)
        };
        let found = match images.find(&artist.name, same).await {
            Ok(found) => found,
            Err(error) => {
                // 网络问题：下次启动再试，不记"查无此人"。
                tracing::debug!(target: "lekis_core::enrich", code = %error.code.as_str(), "艺人头像检索失败");
                return Ok(None);
            }
        };
        let Some(image) = found else {
            library
                .set_setting(&miss_key, &now_ms().to_string())
                .await?;
            return Ok(None);
        };
        let target = ArtworkTarget {
            track_id: None,
            album_id: None,
            replace_album: false,
        };
        match store_artwork(&self.cache_dir, library, target, &image.url, image.source).await {
            Ok(artwork_id) => {
                library.set_artist_artwork(id, Some(artwork_id)).await?;
                let _ = library.delete_setting(&miss_key).await;
                library.get_artwork(artwork_id).await.map(Some)
            }
            Err(error) => {
                tracing::debug!(target: "lekis_core::enrich", source = image.source, code = %error.code.as_str(), "艺人头像下载失败");
                Ok(None)
            }
        }
    }

    /// 手动在线搜索封面候选（并行查询全部免 Key 封面提供方，按匹配分降序去重返回）。
    pub(crate) async fn manual_artwork_search(
        &self,
        library: &Library,
        track_id: TrackId,
        title: String,
        artist: String,
        album: Option<String>,
    ) -> Result<Vec<ArtworkSearchResult>> {
        use futures_util::{stream, StreamExt};
        let title = title.trim();
        let artist = artist.trim();
        let album_clean = album
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .map(str::to_owned);
        if title.is_empty() && album_clean.is_none() {
            return Err(LekisError::invalid("请输入歌曲名或专辑名再搜索封面"));
        }
        if title.chars().count() > 512
            || artist.chars().count() > 512
            || album_clean
                .as_ref()
                .is_some_and(|a| a.chars().count() > 512)
        {
            return Err(LekisError::invalid("搜索关键词过长"));
        }
        let duration_ms = library
            .get_track(track_id)
            .await
            .map(|t| t.duration_ms)
            .unwrap_or(0);
        let hint = TrackHint {
            title: title.to_owned(),
            artists: if artist.is_empty() {
                vec![]
            } else {
                vec![artist.to_owned()]
            },
            album: album_clean,
            duration_ms,
            ..Default::default()
        };
        let hint = &hint;
        let responses = if let Some(reg) = &self.registry {
            let chain = reg
                .resolve_artwork_chain(library, self.credentials.as_ref())
                .await;
            let requests = chain
                .into_iter()
                .enumerate()
                .filter(|(_, (id, _, _))| {
                    !matches!(id.as_str(), "coverartarchive" | "fanarttv")
                        || hint.mbid_release.is_some()
                })
                .map(|(order, (_, _, provider))| async move {
                    let result = tokio::time::timeout(
                        std::time::Duration::from_secs(12),
                        provider.find_artwork(hint),
                    )
                    .await
                    .map_err(|_| LekisError::new(ErrorCode::Network, "artwork provider timeout"))
                    .and_then(|r| r);
                    (order, result)
                })
                .collect::<Vec<_>>();
            stream::iter(requests)
                .buffer_unordered(5)
                .collect::<Vec<_>>()
                .await
        } else {
            let requests = self
                .artwork_providers
                .iter()
                .enumerate()
                .map(|(order, provider)| async move {
                    let result = tokio::time::timeout(
                        std::time::Duration::from_secs(12),
                        provider.find_artwork(hint),
                    )
                    .await
                    .map_err(|_| LekisError::new(ErrorCode::Network, "artwork provider timeout"))
                    .and_then(|r| r);
                    (order, result)
                })
                .collect::<Vec<_>>();
            stream::iter(requests)
                .buffer_unordered(4)
                .collect::<Vec<_>>()
                .await
        };

        let mut raw = Vec::new();
        let mut first_error = None;
        for (order, result) in responses {
            match result {
                Ok(list) => raw.extend(list.into_iter().map(|c| (order, c))),
                Err(e) => {
                    first_error.get_or_insert(e);
                }
            }
        }
        if raw.is_empty() {
            return first_error.map_or_else(|| Ok(Vec::new()), Err);
        }
        raw.sort_by(|(oa, a), (ob, b)| {
            b.provider_confidence
                .total_cmp(&a.provider_confidence)
                .then(oa.cmp(ob))
        });
        let mut seen = std::collections::HashSet::new();
        let mut out = Vec::new();
        for (_, c) in raw {
            let url = c.payload.url.trim().to_string();
            if url.is_empty() || !seen.insert(url.clone()) {
                continue;
            }
            let artist_line = {
                let joined = c.matched.artists.join(" / ");
                if joined.trim().is_empty() {
                    None
                } else {
                    Some(joined)
                }
            };
            out.push(ArtworkSearchResult {
                url,
                source: c.source,
                width: c.payload.width,
                height: c.payload.height,
                title: Some(c.matched.title).filter(|s| !s.trim().is_empty()),
                artist: artist_line,
                album: c.matched.album.filter(|s| !s.trim().is_empty()),
                score: c.provider_confidence.clamp(0.0, 1.0),
            });
            if out.len() >= 20 {
                break;
            }
        }
        Ok(out)
    }

    /// 应用一条已经入库的待确认候选（用户点"接受"时调）。
    pub(crate) async fn apply_candidate(
        &self,
        library: &Library,
        row: &lekis_library::EnrichCandidateRow,
    ) -> Result<()> {
        apply_candidate_with_credentials(
            &self.cache_dir,
            library,
            Some(self.credentials.as_ref()),
            row,
        )
        .await
    }
}

/// 自动补全封面仅限本地音乐与 NAS 文件系统源（`Local / Smb / WebDav / Nfs / Sftp`）。
///
/// 插件音源与媒体服务器自有封面拉取逻辑，不参与自动封面补全；
/// 没有任何 `track_file` 行的单元测试合成曲目默认允许。
async fn track_allows_auto_artwork_enrich(library: &Library, track_id: TrackId) -> Result<bool> {
    let files = library.track_files(track_id).await?;
    Ok(files.is_empty() || files.iter().any(|f| f.source_kind.is_filesystem()))
}

/// Plugin catalog entries get their artwork from the website, never album search.
async fn plugin_only_track(library: &Library, track_id: TrackId) -> Result<bool> {
    let files = library.track_files(track_id).await?;
    Ok(!files.is_empty() && files.iter().all(|f| f.source_kind == SourceKind::Plugin))
}

/// 下载一张在线封面图片字节（复用封面缓存与节流客户端）。
pub(crate) async fn fetch_artwork_bytes(url: &str) -> Result<Vec<u8>> {
    let parsed =
        url::Url::parse(url.trim()).map_err(|_| LekisError::invalid("封面图片链接格式不正确"))?;
    if !matches!(parsed.scheme(), "http" | "https") {
        return Err(LekisError::invalid("封面图片链接仅支持 http / https"));
    }
    Ok(artwork_ingest::fetch_image_cached(parsed.as_str())
        .await?
        .to_vec())
}

/// 封面要挂到哪里。
#[derive(Debug, Clone, Copy)]
pub(crate) struct ArtworkTarget {
    /// 曲目（有就总是设成曲目级封面）。
    pub(crate) track_id: Option<TrackId>,
    /// 专辑。
    pub(crate) album_id: Option<AlbumId>,
    /// `true`：无条件替换专辑封面；`false`：专辑没有封面时才补上。
    pub(crate) replace_album: bool,
}

/// 下载（带节流 + 缓存）→ 生成各档缩略图 → 落盘到封面缓存 → 入库 → 挂到曲目 / 专辑上。
///
/// 只写本机缓存目录和数据库，**从不改用户的原始音频文件**。返回封面 ID。
pub(crate) async fn store_artwork(
    cache_dir: &std::path::Path,
    library: &Library,
    target: ArtworkTarget,
    url: &str,
    source: &str,
) -> Result<ArtworkId> {
    let raw = artwork_ingest::fetch_image_cached(url).await?;
    store_artwork_bytes(cache_dir, library, target, raw.to_vec(), source).await
}

/// 和 [`store_artwork`] 一样，但输入已经是图片字节（本地内嵌 / 侧车封面用）。
pub(crate) async fn store_artwork_bytes(
    cache_dir: &std::path::Path,
    library: &Library,
    target: ArtworkTarget,
    raw: Vec<u8>,
    source: &str,
) -> Result<ArtworkId> {
    store_artwork_bytes_inner(cache_dir, library, target, raw, source, true).await
}

/// 批量回填封面时复用：写入缓存与数据库，但把 `dismiss_stale_artwork_candidates()` 推迟到整批结束，
/// 避免每张专辑各触发一次全表 SQLite 写事务（O(N²)）。
pub(crate) async fn store_artwork_bytes_batch_item(
    cache_dir: &std::path::Path,
    library: &Library,
    target: ArtworkTarget,
    raw: Vec<u8>,
    source: &str,
) -> Result<ArtworkId> {
    store_artwork_bytes_inner(cache_dir, library, target, raw, source, false).await
}

async fn store_artwork_bytes_inner(
    cache_dir: &std::path::Path,
    library: &Library,
    target: ArtworkTarget,
    raw: Vec<u8>,
    source: &str,
    dismiss_stale: bool,
) -> Result<ArtworkId> {
    let tiers =
        tokio::task::spawn_blocking(move || artwork_ingest::process_tiers(&raw, &ARTWORK_TIERS))
            .await
            .map_err(|e| LekisError::internal(format!("封面处理任务失败：{e}")))??;

    // 同哈希的文件已经在就不重写（同一张封面从不同提供方拿到时去重）。
    for (width, bytes) in &tiers.files {
        let path = cache_dir.join(cache_relative_path(&tiers.hash, *width));
        if let Some(parent) = path.parent() {
            tokio::fs::create_dir_all(parent).await?;
        }
        if !path.exists() {
            write_atomic(&path, bytes).await?;
        }
    }

    let artwork_id = library
        .upsert_artwork(
            tiers.hash,
            source.to_string(),
            Some(tiers.width),
            Some(tiers.height),
            Some(tiers.palette),
        )
        .await?;

    // 曲目级优先；同时给专辑打上，让别的曲目也能用（ENR-01）。
    if let Some(track_id) = target.track_id {
        if source == "user" {
            library.set_user_track_artwork(track_id, artwork_id).await?;
        } else {
            library
                .set_track_artwork(track_id, Some(artwork_id))
                .await?;
        }
    }
    if let Some(album_id) = target.album_id {
        if target.replace_album || library.get_album(album_id).await?.artwork_id.is_none() {
            library
                .set_album_artwork(album_id, Some(artwork_id))
                .await?;
            if source == "user" {
                library.set_user_album_artwork(album_id, artwork_id).await?;
            }
        }
    }
    if dismiss_stale {
        // 封面落盘生效后，自动清理该曲目及所属专辑下所有已过期的待确认封面候选。
        let _ = library.dismiss_stale_artwork_candidates().await;
    }
    Ok(artwork_id)
}

fn unique_webp_tmp_path(path: &std::path::Path) -> std::path::PathBuf {
    static SEQ: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);
    let seq = SEQ.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
    path.with_extension(format!("webp.{}.{seq}.tmp", std::process::id()))
}

/// 先写临时文件再改名，避免 UI 读到写了一半的图或并发写同档位时相互踩踏。
async fn write_atomic(path: &std::path::Path, bytes: &[u8]) -> Result<()> {
    let tmp = unique_webp_tmp_path(path);
    if let Err(e) = tokio::fs::write(&tmp, bytes).await {
        let _ = tokio::fs::remove_file(&tmp).await;
        return Err(e.into());
    }
    if let Err(e) = tokio::fs::rename(&tmp, path).await {
        let _ = tokio::fs::remove_file(&tmp).await;
        // 并发写同一张图时对方可能已经改名成功了。
        if !path.exists() {
            return Err(e.into());
        }
    }
    Ok(())
}

/// 把 `Library` 里的曲目信息转成提供方要的查询线索。
async fn hint_for(track: &Track, library: &Library) -> Result<TrackHint> {
    let mbid_release = match track.album_id {
        Some(id) => library
            .get_album(id)
            .await
            .ok()
            .and_then(|a| a.mbid_release),
        None => None,
    };
    Ok(TrackHint {
        title: track.title.clone(),
        artists: track.artists.iter().map(|a| a.name.clone()).collect(),
        album: track.album_title.clone(),
        duration_ms: track.duration_ms,
        mbid_recording: track.mbid_recording.clone(),
        mbid_release,
    })
}

/// `LyricsFormat` → 存进候选 JSON 的字符串。
fn format_to_str(format: LyricsFormat) -> &'static str {
    match format {
        LyricsFormat::Plain => "plain",
        LyricsFormat::Lrc => "lrc",
        LyricsFormat::EnhancedLrc => "enhanced_lrc",
        LyricsFormat::Ttml => "ttml",
    }
}

/// 候选 JSON 里的格式字符串 → `LyricsFormat`（未知按 LRC，逐行歌词最常见）。
fn format_from_str(raw: &str) -> LyricsFormat {
    match raw {
        "plain" => LyricsFormat::Plain,
        "enhanced_lrc" => LyricsFormat::EnhancedLrc,
        "ttml" => LyricsFormat::Ttml,
        _ => LyricsFormat::Lrc,
    }
}

/// 应用一条已经入库的待确认候选（用户点"接受"时调）。
///
/// 支持 `lyrics`（直接入库）、`tags`（写覆盖层）和 `artwork`（下载 → 缩略图 → 设成曲目 /
/// 专辑封面）；其余类型只改状态。
#[allow(dead_code)]
pub(crate) async fn apply_candidate(
    cache_dir: &std::path::Path,
    library: &Library,
    row: &lekis_library::EnrichCandidateRow,
) -> Result<()> {
    apply_candidate_with_credentials(cache_dir, library, None, row).await
}

async fn apply_candidate_with_credentials(
    cache_dir: &std::path::Path,
    library: &Library,
    credentials: Option<&dyn CredentialStore>,
    row: &lekis_library::EnrichCandidateRow,
) -> Result<()> {
    match row.kind.as_str() {
        "lyrics" => {
            let value: serde_json::Value = serde_json::from_str(&row.payload_json)
                .map_err(|e| LekisError::invalid(format!("候选内容不是合法 JSON：{e}")))?;
            let content = value
                .get("content")
                .and_then(|v| v.as_str())
                .ok_or_else(|| LekisError::invalid("歌词候选缺少 content"))?;
            let format = value
                .get("format")
                .and_then(|v| v.as_str())
                .map(format_from_str)
                .unwrap_or(LyricsFormat::Lrc);
            let Some(track_id) = row.track_id else {
                return Err(LekisError::invalid("歌词候选缺少曲目"));
            };
            library
                .save_selected_lyrics(
                    track_id,
                    Lyrics {
                        format,
                        content: content.to_string(),
                        source: row.source.clone(),
                        offset_ms: 0,
                        confidence: row.score,
                    },
                )
                .await?;
            Ok(())
        }
        "tags" => {
            let overlay: TrackOverlay = serde_json::from_str(&row.payload_json)
                .map_err(|e| LekisError::invalid(format!("覆盖层候选格式不对：{e}")))?;
            let Some(track_id) = row.track_id else {
                return Err(LekisError::invalid("覆盖层候选缺少曲目"));
            };
            library.set_track_overlay(track_id, Some(overlay)).await
        }
        "artwork" => {
            if let Some(id) = row.track_id {
                if plugin_only_track(library, id).await? {
                    return Err(LekisError::unsupported(
                        "在线音源使用网站封面，不应用本地专辑封面候选",
                    ));
                }
            }
            let value: serde_json::Value = serde_json::from_str(&row.payload_json)
                .map_err(|e| LekisError::invalid(format!("候选内容不是合法 JSON：{e}")))?;
            let url = value
                .get("url")
                .and_then(|v| v.as_str())
                .filter(|u| !u.is_empty())
                .ok_or_else(|| LekisError::invalid("封面候选缺少 url"))?;
            if row.track_id.is_none() && row.album_id.is_none() {
                return Err(LekisError::invalid("封面候选既没有曲目也没有专辑"));
            }
            // 用户亲手确认的：曲目封面总是替换；只针对专辑的候选替换专辑封面，
            // 针对曲目的候选只在专辑还没有封面时顺便补上。
            let target = ArtworkTarget {
                track_id: row.track_id,
                album_id: row.album_id,
                replace_album: row.track_id.is_none(),
            };
            // 若该候选来自自定义 DirectImage 源，使用完整鉴权客户端（Bearer/Header/Query/{api_key}）拉图。
            if let Some(custom_id) = row.source.strip_prefix("custom:") {
                let custom_apis = crate::enrich_providers::load_custom_apis(library).await;
                if let Some(cfg) = custom_apis.iter().find(|c| {
                    c.id == custom_id
                        && c.kind == lekis_enrich::custom_api::CustomApiKind::Artwork
                        && c.response_mode
                            == lekis_enrich::custom_api::CustomApiResponseMode::DirectImage
                }) {
                    let hint = if let Some(tid) = row.track_id {
                        let track = library.get_track(tid).await?;
                        hint_for(&track, library).await?
                    } else if let Some(aid) = row.album_id {
                        let album = library.get_album(aid).await?;
                        let artists = album
                            .artist_line
                            .split(" / ")
                            .map(str::trim)
                            .filter(|s| !s.is_empty())
                            .map(str::to_string)
                            .collect();
                        TrackHint {
                            title: String::new(),
                            artists,
                            album: Some(album.title),
                            duration_ms: 0,
                            mbid_recording: None,
                            mbid_release: album.mbid_release,
                        }
                    } else {
                        TrackHint::default()
                    };
                    let secret = credentials.and_then(|c| c.get(&cfg.credential_ref()));
                    let raw = lekis_enrich::custom_api::fetch_custom_direct_image(
                        cfg,
                        secret.as_deref(),
                        &hint,
                    )
                    .await?;
                    store_artwork_bytes(cache_dir, library, target, raw, "user").await?;
                    return Ok(());
                }
            }
            // Accepted artwork is an explicit user choice, protected from automatic replacement.
            store_artwork(cache_dir, library, target, url, "user").await?;
            Ok(())
        }
        _ => Ok(()),
    }
}

/// 不小于 `width` 的最近一档（超过最大档时取最大档）。
pub(crate) fn tier_for(width: u32) -> u32 {
    ARTWORK_TIERS
        .iter()
        .copied()
        .find(|t| *t >= width)
        .unwrap_or(ARTWORK_TIERS[ARTWORK_TIERS.len() - 1])
}

/// 封面在缓存目录里的绝对路径（UI 层拿到后直接读文件显示）。
///
/// 返回不小于 `width` 的最近一档；这一档的文件不存在时（老版本只存了一档），
/// 用缓存里已有的最大那份**就地生成**再返回。一份都没有时仍然返回预期路径，UI 显示占位图。
pub(crate) fn artwork_file_path(config: &CoreConfig, hash: &str, width: u32) -> std::path::PathBuf {
    let tier = tier_for(width);
    let path = config.cache_dir.join(cache_relative_path(hash, tier));
    if path.exists() || !is_hex(hash) {
        return path;
    }
    if let Err(e) = generate_tier(hash, tier, &path) {
        tracing::debug!(target: "lekis_core::enrich", code = %e.code.as_str(), "按需生成缩略图失败");
    }
    path
}

fn is_hex(s: &str) -> bool {
    !s.is_empty() && s.len() <= 128 && s.bytes().all(|b| b.is_ascii_hexdigit())
}

/// 从同一张封面已有的最大一份缓存文件缩放出 `tier` 档，写到 `out`。
fn generate_tier(hash: &str, tier: u32, out: &std::path::Path) -> Result<()> {
    let dir = out
        .parent()
        .ok_or_else(|| LekisError::internal("artwork path has no parent"))?;
    let prefix = format!("{hash}_");
    let mut best: Option<(u32, std::path::PathBuf)> = None;
    for entry in std::fs::read_dir(dir)?.flatten() {
        let name = entry.file_name();
        let Some(name) = name.to_str() else { continue };
        let Some(w) = name
            .strip_prefix(&prefix)
            .and_then(|rest| rest.strip_suffix(".webp"))
            .and_then(|w| w.parse::<u32>().ok())
        else {
            continue;
        };
        if best.as_ref().is_none_or(|(bw, _)| w > *bw) {
            best = Some((w, entry.path()));
        }
    }
    let (_, source) = best.ok_or_else(|| LekisError::not_found("no cached artwork to scale"))?;
    let bytes = std::fs::read(source)?;
    let tiers = artwork_ingest::process_tiers(&bytes, &[tier])?;
    let (_, webp) = tiers
        .files
        .into_iter()
        .next()
        .ok_or_else(|| LekisError::internal("no tier produced"))?;
    let tmp = unique_webp_tmp_path(out);
    if let Err(e) = std::fs::write(&tmp, webp) {
        let _ = std::fs::remove_file(&tmp);
        return Err(e.into());
    }
    if let Err(e) = std::fs::rename(&tmp, out) {
        let _ = std::fs::remove_file(&tmp);
        if !out.exists() {
            return Err(e.into());
        }
    }
    Ok(())
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod tests {
    use super::*;

    #[test]
    fn format_roundtrip() {
        for f in [
            LyricsFormat::Plain,
            LyricsFormat::Lrc,
            LyricsFormat::EnhancedLrc,
            LyricsFormat::Ttml,
        ] {
            assert_eq!(format_from_str(format_to_str(f)), f);
        }
        assert_eq!(format_from_str("unknown"), LyricsFormat::Lrc);
    }

    #[test]
    fn artwork_path_is_inside_cache_dir() {
        let config = CoreConfig::for_tests(std::path::Path::new("C:/tmp/lekis"));
        let path = artwork_file_path(&config, "abcdef0123456789", 1024);
        assert!(path.starts_with(&config.cache_dir));
        assert!(path
            .to_string_lossy()
            .ends_with("abcdef0123456789_1024.webp"));
    }

    #[test]
    fn tiers_round_up_to_nearest_generated_size() {
        assert_eq!(tier_for(1), 128);
        assert_eq!(tier_for(128), 128);
        assert_eq!(tier_for(129), 256);
        assert_eq!(tier_for(320), 512);
        assert_eq!(tier_for(600), 1024);
        assert_eq!(tier_for(4000), 1024);
    }

    fn png(w: u32, h: u32) -> Vec<u8> {
        let mut buf = std::io::Cursor::new(Vec::new());
        image::DynamicImage::ImageRgb8(image::RgbImage::from_pixel(
            w,
            h,
            image::Rgb([180, 40, 60]),
        ))
        .write_to(&mut buf, image::ImageFormat::Png)
        .expect("encode png");
        buf.into_inner()
    }

    #[test]
    fn missing_tier_is_generated_from_the_largest_cached_file() {
        let root = std::env::temp_dir().join(format!("lekis-core-tier-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&root);
        let config = CoreConfig::for_tests(&root);
        let hash = "ab12cd34";
        // 只放一份老版本留下的"实际宽度"文件。
        let legacy = config.cache_dir.join(cache_relative_path(hash, 700));
        std::fs::create_dir_all(legacy.parent().expect("parent")).expect("mkdir");
        std::fs::write(&legacy, png(700, 700)).expect("write legacy");

        let path = artwork_file_path(&config, hash, 200);
        assert!(path.to_string_lossy().ends_with("ab12cd34_256.webp"));
        assert!(path.exists(), "256 档应当按需生成");
        let img = image_dims(&path);
        assert_eq!(img, (256, 256));

        // 没有任何缓存文件时返回预期路径但不报错。
        let none = artwork_file_path(&config, "ffff0000", 1024);
        assert!(!none.exists());
        let _ = std::fs::remove_dir_all(&root);
    }

    fn image_dims(path: &std::path::Path) -> (u32, u32) {
        let img = image::load_from_memory(&std::fs::read(path).expect("read")).expect("decode");
        (img.width(), img.height())
    }
}

#[cfg(test)]
#[path = "enrich_lyrics_tests.rs"]
mod lyrics_tests;

#[cfg(test)]
#[path = "enrich_artwork_tests.rs"]
mod artwork_tests;
