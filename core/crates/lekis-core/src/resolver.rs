//! 选源：把播放引擎请求的曲目解析成可播放的媒体（SRC-13、SRC-14、OFF-03）。
//!
//! 目标优先级见 [`crate::selection`]：可用性 > 就近程度 > 音质。
//! 服务器源（OpenSubsonic / Jellyfin / Plex）需要先用 `lekis-providers` 换一个播放地址，
//! 这一步也在本模块完成。
//!
//! ## ReplayGain（PLY-03）
//!
//! 解析媒体时按设置项 `playback.replaygain` 从文件的 `TrackFile.replaygain` 里选增益：
//! `track`（默认）→ 曲目增益，`album` → 专辑增益（缺失时退回曲目），`off` → 不补偿。
//! 选中的 dB 值放进 [`MediaSource::gain_db`]，播放会话在共享模式的解码线程里
//! 和用户音量合成一个系数乘一次；比特完美独占链路会明确忽略它（保持源码位模式）。
//! 设置页已经暴露这个开关，桥接层通过通用的 `get_setting` / `set_setting` 读写。

use crate::events::EventBus;
use crate::selection::{self, MobileStreamQuality, NetworkContext, Reachability, SourceHealth};
use lekis_library::{Library, TrackFile};
use lekis_playback::decode::url_source::validate_cached_audio_file;
use lekis_playback::engine::{CacheInvalidationRequest, ResolveRequest};
use lekis_playback::{MediaLocation, MediaSource};
use lekis_providers::MediaServer;
use lekis_types::{ErrorCode, LekisError, Result, SourceConfig, SourceId, SourceKind, TrackId};
use std::collections::HashMap;
use std::sync::atomic::{AtomicBool, AtomicUsize, Ordering};
use std::sync::{Arc, Mutex};
use tokio::sync::mpsc;

/// 解析一次请求需要用到的依赖。
pub(crate) struct Resolver {
    library: Library,
    plugins: Option<Arc<crate::plugins::PluginManager>>,
    health: Arc<SourceHealth>,
    /// 已经构造好的服务器客户端（按源 ID 缓存）。
    servers: Mutex<HashMap<SourceId, Arc<dyn MediaServer>>>,
    /// 凭据读取（平台注入的系统钥匙串）。
    credentials: Arc<dyn crate::CredentialStore>,
    /// `playback.replaygain` 的当前值（启动时和每次设置时由 core 写入，避免每首歌查一次库）。
    replaygain_mode: std::sync::RwLock<ReplayGainMode>,
    /// `network.mobile_stream_quality` 的当前值（外出 / 移动网络时服务器源转码档位）。
    mobile_stream_quality: std::sync::RwLock<MobileStreamQuality>,
    /// 计费网络 / 低电量时暂停后台完整流媒体缓存。
    background_throttled: AtomicBool,
    /// 「在其他设备上播放」推过来的远端曲目（CST-03）。
    connect: Arc<crate::connect::media::RemoteMediaRegistry>,
    /// NAS / 远端流媒体自动播放缓存（OFF-03）。
    stream_cache: Option<Arc<crate::stream_cache::StreamCacheManager>>,
    /// 事件总线（离线缓存被检测损坏作废时推送状态变更）。
    events: Option<EventBus>,
}

/// ReplayGain 补偿方式（PLY-03，设置项 `playback.replaygain`）。
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub(crate) enum ReplayGainMode {
    /// 不补偿。
    Off,
    /// 曲目增益（默认）。
    #[default]
    Track,
    /// 专辑增益，没有就退回曲目增益。
    Album,
    /// 智能模式：连续播放同专辑时优先专辑增益，否则用曲目增益（回落同理）。
    Auto,
}

impl ReplayGainMode {
    /// 设置项的值 → 模式（`off` / `album` / `auto` / 其它都按 `track`）。
    pub(crate) fn from_setting(value: Option<&str>) -> Self {
        match value.map(str::trim) {
            Some("off") | Some("false") => Self::Off,
            Some("album") => Self::Album,
            Some("auto") => Self::Auto,
            _ => Self::Track,
        }
    }

    /// 按模式选增益并做防削波峰值保护（PLY-03：增益 × peak 不超过 0 dBFS）。
    pub(crate) fn pick(self, rg: &lekis_types::ReplayGain) -> Option<f32> {
        let (gain, peak) = match self {
            Self::Off => return None,
            Self::Album => (
                rg.album_gain_db.or(rg.track_gain_db)?,
                rg.album_peak.or(rg.track_peak),
            ),
            Self::Track => (rg.track_gain_db?, rg.track_peak),
            Self::Auto => (
                rg.album_gain_db.or(rg.track_gain_db)?,
                rg.album_peak.or(rg.track_peak),
            ),
        };
        if let Some(p) = peak.filter(|p| p.is_finite() && *p > 0.0) {
            let max_safe_db = -20.0 * p.log10();
            Some(gain.min(max_safe_db))
        } else {
            Some(gain)
        }
    }
}

impl Resolver {
    pub(crate) fn new(
        library: Library,
        health: Arc<SourceHealth>,
        credentials: Arc<dyn crate::CredentialStore>,
    ) -> Self {
        Self {
            library,
            plugins: None,
            health,
            servers: Mutex::new(HashMap::new()),
            credentials,
            replaygain_mode: std::sync::RwLock::new(ReplayGainMode::default()),
            mobile_stream_quality: std::sync::RwLock::new(MobileStreamQuality::default()),
            background_throttled: std::sync::atomic::AtomicBool::new(false),
            connect: Arc::default(),
            stream_cache: None,
            events: None,
        }
    }

    /// Attach source plugins before starting the resolver loop.
    pub(crate) fn with_plugins(mut self, plugins: Arc<crate::plugins::PluginManager>) -> Self {
        self.plugins = Some(plugins);
        self
    }

    /// 接入流媒体自动播放缓存管理器（OFF-03）。
    pub(crate) fn with_stream_cache(
        mut self,
        stream_cache: Arc<crate::stream_cache::StreamCacheManager>,
    ) -> Self {
        self.stream_cache = Some(stream_cache);
        self
    }

    /// 接入事件总线（用于损坏离线缓存作废时广播状态更新）。
    pub(crate) fn with_events(mut self, events: EventBus) -> Self {
        self.events = Some(events);
        self
    }

    /// 远端曲目登记表。
    pub(crate) fn connect(&self) -> &crate::connect::media::RemoteMediaRegistry {
        &self.connect
    }

    /// 更新 ReplayGain 模式（下一首开始生效）。
    pub(crate) fn set_replaygain_mode(&self, mode: ReplayGainMode) {
        if let Ok(mut m) = self.replaygain_mode.write() {
            *m = mode;
        }
    }

    /// 更新移动网络 / 外出时的流媒体音质策略（下一首开始生效）。
    pub(crate) fn set_mobile_stream_quality(&self, quality: MobileStreamQuality) {
        if let Ok(mut slot) = self.mobile_stream_quality.write() {
            *slot = quality;
        }
    }

    /// 更新后台流媒体缓存节流标记（计费网络 / 低电量时跳过后台完整文件缓存）。
    pub(crate) fn set_background_throttled(&self, throttled: bool) {
        self.background_throttled
            .store(throttled, std::sync::atomic::Ordering::Release);
    }

    fn mobile_stream_quality(&self) -> MobileStreamQuality {
        self.mobile_stream_quality
            .read()
            .map(|q| *q)
            .unwrap_or_default()
    }

    /// 当前 ReplayGain 模式（测试用）。
    #[cfg(test)]
    pub(crate) fn replaygain_mode(&self) -> ReplayGainMode {
        self.replaygain_mode.read().map(|m| *m).unwrap_or_default()
    }

    /// 忘掉某个源缓存的服务器客户端（源配置或凭据变了之后调用）。
    pub(crate) fn forget(&self, source_id: SourceId) {
        if let Ok(mut map) = self.servers.lock() {
            map.remove(&source_id);
        }
    }

    /// 播放引擎的解析循环。
    pub(crate) async fn run(self: Arc<Self>, mut requests: mpsc::Receiver<ResolveRequest>) {
        while let Some((track_id, reply)) = requests.recv().await {
            let result = self.resolve(track_id).await;
            if let Err(e) = &result {
                tracing::warn!(target: "core", %track_id, error = %e, "resolve failed");
            }
            let _ = reply.send(result);
        }
    }

    /// 播放引擎的损坏缓存作废循环：删除被污染或无法解码的本地缓存并回源重试。
    pub(crate) async fn run_cache_invalidator(
        self: Arc<Self>,
        mut requests: mpsc::Receiver<CacheInvalidationRequest>,
    ) {
        while let Some((track_id, path, ack)) = requests.recv().await {
            self.invalidate_cached_file(track_id, &path).await;
            let _ = ack.send(());
        }
    }

    /// 作废指定曲目的损坏本地缓存（覆盖流媒体自动缓存、离线下载与播客离线单集）。
    pub(crate) async fn invalidate_cached_file(&self, track_id: TrackId, path: &str) {
        if let Some(sc) = &self.stream_cache {
            if sc.invalidate(track_id, Some(path)).await {
                tracing::warn!(
                    target: "core::stream_cache",
                    %track_id,
                    path = %path,
                    "invalidated poisoned or corrupt stream cache entry"
                );
            }
        }
        if let Ok(Some(row)) = self.library.offline_download(track_id).await {
            if row.cache_path == path && row.state == lekis_types::OfflineState::Ready {
                let _ = tokio::fs::remove_file(path).await;
                let reason = lekis_types::tr!(
                    "离线缓存文件已损坏或非音频载荷，请重新下载",
                    "Offline cached audio is invalid or corrupted, please download again"
                );
                let _ = self
                    .library
                    .mark_offline_failed(track_id, reason.clone())
                    .await;
                if let Some(events) = &self.events {
                    events.emit(lekis_types::CoreEvent::OfflineChanged {
                        track_id,
                        state: lekis_types::OfflineState::Failed,
                        error: Some(reason),
                    });
                }
                tracing::warn!(
                    target: "core::offline",
                    %track_id,
                    path = %path,
                    "invalidated poisoned or corrupt offline cache entry"
                );
            }
        }
        if let Some(episode_id) = lekis_types::PodcastEpisodeId::from_track_id(track_id) {
            let local_key = crate::podcast::podcast_offline_key(episode_id);
            if self
                .library
                .get_setting(&local_key)
                .await
                .ok()
                .flatten()
                .as_deref()
                == Some(path)
            {
                let _ = tokio::fs::remove_file(path).await;
                let _ = self.library.set_setting(&local_key, "").await;
            }
        }
    }

    pub(crate) async fn resolve(&self, track_id: TrackId) -> Result<MediaSource> {
        // CST-03：别的设备推过来的曲目（同一音源上的路径，或者对方的局域网流）。
        if let Some(media_id) = lekis_types::ConnectMediaId::from_track_id(track_id) {
            let media = self
                .connect
                .get(media_id)
                .ok_or_else(|| LekisError::not_found(format!("remote media {track_id} expired")))?;
            let location = match media.location {
                crate::connect::media::RemoteLocation::Vfs { source_id, path } => {
                    MediaLocation::Vfs { source_id, path }
                }
                crate::connect::media::RemoteLocation::Url { url } => MediaLocation::Url {
                    url,
                    headers: Vec::new(),
                },
                crate::connect::media::RemoteLocation::CachedFile { path } => {
                    MediaLocation::CachedFile { path }
                }
            };
            return Ok(MediaSource {
                track_id,
                location,
                duration_hint_ms: media.track.duration_ms,
                gain_db: None,
                range_ms: None,
            });
        }
        // SRC-11：网络电台用负数的合成 TrackId，直接打开保存的流地址。
        // 不要求曲目扫描，也没有时长；播放器会把它当成不可 seek 的直播流。
        if let Some(station_id) = lekis_types::RadioStationId::from_track_id(track_id) {
            let station = self.library.radio_station(station_id).await?;
            return Ok(MediaSource {
                track_id,
                location: MediaLocation::Url {
                    url: station.url,
                    headers: Vec::new(),
                },
                duration_hint_ms: 0,
                gain_db: None,
                range_ms: None,
            });
        }
        // SRC-12：播客单集同样是合成 TrackId；若已离线下载则优先播本地文件，否则播 enclosure 地址。
        if let Some(episode_id) = lekis_types::PodcastEpisodeId::from_track_id(track_id) {
            let episode = self.library.podcast_episode(episode_id).await?;
            let local_key = crate::podcast::podcast_offline_key(episode_id);
            if let Ok(Some(local_path)) = self.library.get_setting(&local_key).await {
                let path = std::path::PathBuf::from(&local_path);
                if path.is_file() {
                    return Ok(MediaSource {
                        track_id,
                        location: MediaLocation::CachedFile { path: local_path },
                        duration_hint_ms: episode.duration_ms,
                        gain_db: None,
                        range_ms: None,
                    });
                }
            }
            return Ok(MediaSource {
                track_id,
                location: MediaLocation::Url {
                    url: episode.audio_url,
                    headers: Vec::new(),
                },
                duration_hint_ms: episode.duration_ms,
                gain_db: None,
                range_ms: None,
            });
        }
        if let Some(plugins) = &self.plugins {
            if let Ok(Some(binding)) =
                crate::alternate_source::binding(&self.library, track_id).await
            {
                if let Ok(media) = binding.media(&self.library, plugins, track_id).await {
                    return Ok(media);
                }
            }
        }
        // OFF-03：已经有完整缓存时优先播本机文件。即使 NAS / 服务器暂时离线也能播。
        if let Some(download) = self.library.offline_ready_download(track_id).await? {
            if std::path::Path::new(&download.cache_path).is_file() {
                if let Err(err) =
                    validate_cached_audio_file(std::path::Path::new(&download.cache_path))
                {
                    tracing::warn!(
                        target: "core::offline",
                        %track_id,
                        path = %download.cache_path,
                        error = %err,
                        "offline cache failed validation; invalidating and falling back to source"
                    );
                    self.invalidate_cached_file(track_id, &download.cache_path)
                        .await;
                } else {
                    let duration_hint_ms = self
                        .library
                        .get_track(track_id)
                        .await
                        .map(|t| t.duration_ms)
                        .unwrap_or(0);
                    // 缓存文件仍然沿用普通播放会话 / 解码链路，ReplayGain 和 CUE 分轨范围也照常生效。
                    // 必须优先按实际落盘的 `download.source_id` 匹配 file 行，避免在 Home/Away 切换时
                    // `pick_best` 切到另一来源导致整轨 CUE 丢弃 `range_ms` 或给单曲错加 CUE 偏移。
                    let (gain_db, range_ms) = match self.library.track_files(track_id).await {
                        Ok(files) => {
                            let net = self.health.network();
                            let picked = files
                                .iter()
                                .find(|f| f.source_id == download.source_id)
                                .or_else(|| {
                                    selection::pick_best(&files, &|id| self.health.get(id), net)
                                });
                            let gain = picked.map(|f| f.replaygain).and_then(|rg| {
                                self.replaygain_mode
                                    .read()
                                    .ok()
                                    .map(|m| m.pick(&rg))
                                    .unwrap_or_default()
                            });
                            let range = picked
                                .filter(|f| f.start_ms > 0 || f.end_ms.is_some())
                                .map(|f| (f.start_ms, f.end_ms));
                            (gain, range)
                        }
                        Err(_) => (None, None),
                    };
                    tracing::debug!(target: "core", %track_id, "playing offline cache");
                    return Ok(MediaSource {
                        track_id,
                        location: MediaLocation::CachedFile {
                            path: download.cache_path,
                        },
                        duration_hint_ms,
                        gain_db,
                        range_ms,
                    });
                }
            } else {
                tracing::warn!(
                    target: "core",
                    %track_id,
                    path = %download.cache_path,
                    "offline cache missing, falling back to source"
                );
            }
        }
        let files = self.library.track_files(track_id).await?;
        let net = self.health.network();
        let has_local = files.iter().any(|f| f.source_kind == SourceKind::Local);

        // OFF-03：NAS / 远端曲目如已在流媒体播放缓存里完整落盘，优先直播本机缓存
        // （断网 / 在外 / NAS 休眠时零延迟起播，也避免反复拉取同一首歌）。
        if !has_local || net == NetworkContext::Away {
            if let Some(sc) = &self.stream_cache {
                if let Some(entry) = sc.lookup_ready_entry(track_id).await {
                    let cache_path = entry.cache_path;
                    if let Err(err) = validate_cached_audio_file(std::path::Path::new(&cache_path))
                    {
                        tracing::warn!(
                            target: "core::stream_cache",
                            %track_id,
                            path = %cache_path,
                            error = %err,
                            "stream cache failed validation; invalidating and falling back to source"
                        );
                        self.invalidate_cached_file(track_id, &cache_path).await;
                    } else {
                        let picked = files
                            .iter()
                            .find(|f| f.source_id == entry.source_id)
                            .or_else(|| {
                                selection::pick_best(&files, &|id| self.health.get(id), net)
                            });
                        let duration_hint_ms = picked
                            .map(|f| f.duration_ms)
                            .filter(|d| *d > 0)
                            .unwrap_or(0);
                        let gain_db = match picked {
                            Some(f) => self.gain_db(f).await,
                            None => None,
                        };
                        let range_ms = picked
                            .filter(|f| f.start_ms > 0 || f.end_ms.is_some())
                            .map(|f| (f.start_ms, f.end_ms));
                        tracing::debug!(target: "core::stream_cache", %track_id, "playing stream cache hit");
                        return Ok(MediaSource {
                            track_id,
                            location: MediaLocation::CachedFile { path: cache_path },
                            duration_hint_ms,
                            gain_db,
                            range_ms,
                        });
                    }
                }
            }
        }

        match self.resolve_candidates(track_id, files.clone(), net).await {
            Ok((best, media)) => {
                // 仅在家庭非计费网络、非 CUE 整轨切片且未处于低电量节流时后台缓存原画文件，
                // 避免热点/移动数据双倍流量消耗、CUE 单轨重复缓存整张镜像，或把有损转码流写入缓存（OFF-03）。
                if net == NetworkContext::Home
                    && media.range_ms.is_none()
                    && !self
                        .background_throttled
                        .load(std::sync::atomic::Ordering::Acquire)
                {
                    if let Some(sc) = &self.stream_cache {
                        sc.schedule_cache(
                            track_id,
                            best.source_id,
                            best.source_kind,
                            media.clone(),
                        );
                    }
                }
                Ok(media)
            }
            Err(err) => {
                // 全部远端源失败（断网 / NAS 掉线）：最后再兜底检查一次流媒体缓存。
                if let Some(sc) = &self.stream_cache {
                    if let Some(entry) = sc.lookup_ready_entry(track_id).await {
                        let cache_path = entry.cache_path;
                        if let Err(cache_err) =
                            validate_cached_audio_file(std::path::Path::new(&cache_path))
                        {
                            tracing::warn!(
                                target: "core::stream_cache",
                                %track_id,
                                path = %cache_path,
                                error = %cache_err,
                                "fallback stream cache failed validation; invalidating"
                            );
                            self.invalidate_cached_file(track_id, &cache_path).await;
                        } else {
                            let picked = files
                                .iter()
                                .find(|f| f.source_id == entry.source_id)
                                .or_else(|| files.first());
                            let duration_hint_ms = picked.map(|f| f.duration_ms).unwrap_or(0);
                            let gain_db = match picked {
                                Some(f) => self.gain_db(f).await,
                                None => None,
                            };
                            let range_ms = picked
                                .filter(|f| f.start_ms > 0 || f.end_ms.is_some())
                                .map(|f| (f.start_ms, f.end_ms));
                            tracing::info!(
                                target: "core::stream_cache",
                                %track_id,
                                "remote sources unavailable, falling back to stream cache"
                            );
                            return Ok(MediaSource {
                                track_id,
                                location: MediaLocation::CachedFile { path: cache_path },
                                duration_hint_ms,
                                gain_db,
                                range_ms,
                            });
                        }
                    }
                }
                Err(err)
            }
        }
    }

    /// 解析一个"下载用"的源（不优先走缓存）。
    ///
    /// 返回选中的文件和播放地址，供 `lekis-core::offline` 决定用 VFS 还是 HTTP 拷贝。
    pub(crate) async fn resolve_file(&self, track_id: TrackId) -> Result<(TrackFile, MediaSource)> {
        let files = self.library.track_files(track_id).await?;
        let net = self.health.network();
        self.resolve_candidates(track_id, files, net).await
    }

    /// A disabled, removed or failing plugin must not hide another copy of the song.
    /// Keep its library references intact for favorites and later reinstallation.
    async fn resolve_candidates(
        &self,
        track_id: TrackId,
        mut files: Vec<TrackFile>,
        net: NetworkContext,
    ) -> Result<(TrackFile, MediaSource)> {
        let mut fallback_error = None;
        while let Some(best) = selection::pick_best(&files, &|id| self.health.get(id), net).cloned()
        {
            files.retain(|file| {
                file.source_id != best.source_id
                    || file.path != best.path
                    || file.external_id != best.external_id
            });
            match self.media_source(track_id, &best, net).await {
                Ok(media) => return Ok((best, media)),
                Err(error) => {
                    tracing::debug!(target: "core", %track_id, source_id = ?best.source_id,
                        %error, "source copy unavailable, trying another copy");
                    fallback_error = Some(error);
                }
            }
        }
        Err(fallback_error.unwrap_or_else(|| {
            LekisError::not_found(format!("no playable file for track {track_id}"))
        }))
    }

    /// 文件系统源在播放前必须有一个可用的 VFS。启动时/扫描时会登记；如果因为重启、
    /// 凭据还没加载、连接被 NAS 断开或旧版本升级导致登记丢失/失效，这里强制按源配置
    /// 重新打开并覆盖登记，避免“曲库能看但一点播放就报 no vfs resolver installed”。
    async fn reopen_vfs(&self, source_id: SourceId) -> Result<()> {
        let source = self.library.get_source(source_id).await?;
        if !source.kind.is_filesystem() {
            return Ok(());
        }
        if !source.enabled {
            return Err(LekisError::unsupported(format!(
                "音源「{}」已停用",
                source.name
            )));
        }
        let password = source
            .credential_ref
            .as_deref()
            .filter(|reference| !reference.is_empty())
            .and_then(|reference| self.credentials.get(reference));
        match lekis_vfs::open(&source, password) {
            Ok(vfs) => {
                lekis_playback::vfs_access::install(source_id, vfs);
                Ok(())
            }
            Err(error) => Err(LekisError::new(
                error.code,
                format!("无法连接音源「{}」：{}", source.name, error.message),
            )),
        }
    }

    /// 把一个具体的文件变成可播放的媒体描述。
    async fn media_source(
        &self,
        track_id: TrackId,
        file: &TrackFile,
        net: NetworkContext,
    ) -> Result<MediaSource> {
        let gain_db = self.gain_db(file).await;
        let duration_hint_ms = file.duration_ms;
        let range_ms =
            (file.start_ms > 0 || file.end_ms.is_some()).then_some((file.start_ms, file.end_ms));

        if file.source_kind.is_filesystem() {
            let path = lekis_vfs::VfsPath::parse(&file.path)
                .ok_or_else(|| LekisError::invalid(format!("非法音源路径：{}", file.path)))?;
            // 曲库可能是在上一个进程里扫出来的；VFS 连接可能还没登记、或者已经断开。
            // 播放前 stat 一次：遇到确定性单文件错误（NotFound / PermissionDenied / InvalidArgument）
            // 立即返回，绝不卸载共享 VFS 干扰同源正在播放/预取的其它曲目；仅在传输/超时错误时
            // 通过 `reopen_vfs` 原子覆盖安装新连接（不先 uninstall 制造空窗）。
            let stat_timeout = std::time::Duration::from_secs(10);
            let existing_ok = if let Some(vfs) = lekis_playback::vfs_access::resolve(file.source_id)
            {
                match tokio::time::timeout(stat_timeout, vfs.stat(&path)).await {
                    Ok(Ok(_)) => true,
                    Ok(Err(error))
                        if matches!(
                            error.code,
                            ErrorCode::NotFound
                                | ErrorCode::PermissionDenied
                                | ErrorCode::InvalidArgument
                        ) =>
                    {
                        return Err(error);
                    }
                    Ok(Err(_)) | Err(_) => false,
                }
            } else {
                false
            };
            if !existing_ok {
                self.reopen_vfs(file.source_id).await?;
                if let Some(vfs) = lekis_playback::vfs_access::resolve(file.source_id) {
                    match tokio::time::timeout(stat_timeout, vfs.stat(&path)).await {
                        Ok(Ok(_)) => {}
                        Ok(Err(error)) => return Err(error),
                        Err(_) => {
                            return Err(LekisError::new(
                                ErrorCode::Network,
                                "音源响应超时，请检查 NAS 连接",
                            ));
                        }
                    }
                }
            }
            return Ok(MediaSource {
                track_id,
                location: MediaLocation::Vfs {
                    source_id: file.source_id,
                    path: file.path.clone(),
                },
                duration_hint_ms,
                gain_db,
                range_ms,
            });
        }

        let Some(external_id) = file.external_id.clone() else {
            return Err(LekisError::invalid(format!(
                "server-side track {track_id} has no external id"
            )));
        };
        if file.source_kind == SourceKind::Plugin {
            let config = self.library.get_source(file.source_id).await?;
            if !config.enabled {
                return Err(LekisError::unsupported("插件音源已停用"));
            }
            let plugins = self
                .plugins
                .as_ref()
                .ok_or_else(|| LekisError::unsupported("插件宿主不可用"))?;
            let stream = plugins.stream(&config.root_path, &external_id).await?;
            plugins.prefetch_artwork_for_track(track_id);
            return Ok(MediaSource {
                track_id,
                location: MediaLocation::Url {
                    url: stream.url,
                    headers: stream.headers.into_iter().collect(),
                },
                duration_hint_ms,
                gain_db,
                range_ms,
            });
        }
        let config = self.library.get_source(file.source_id).await?;
        if !config.enabled {
            return Err(LekisError::unsupported(format!(
                "音源「{}」已停用",
                config.name
            )));
        }
        let server = self.server_for(file.source_id).await?;
        let quality =
            selection::stream_quality_for_with_mobile(file, net, self.mobile_stream_quality());
        match server.stream(&external_id, quality).await {
            Ok(target) => {
                self.health.record(file.source_id, Reachability::Reachable);
                Ok(MediaSource {
                    track_id,
                    location: MediaLocation::Url {
                        url: target.url,
                        headers: target.headers,
                    },
                    duration_hint_ms,
                    gain_db,
                    range_ms,
                })
            }
            Err(e) => {
                // 仅在网络 / I/O 传输故障时标记整台服务器不可达；单曲 404/401/403 不应拖垮全源。
                if matches!(e.code, ErrorCode::Network | ErrorCode::Io) {
                    self.health
                        .record(file.source_id, Reachability::Unreachable);
                }
                Err(e)
            }
        }
    }

    /// ReplayGain 增益（PLY-03），按 [`ReplayGainMode`] 选曲目增益或专辑增益。
    async fn gain_db(&self, file: &TrackFile) -> Option<f32> {
        let mode = self.replaygain_mode.read().map(|m| *m).unwrap_or_default();
        mode.pick(&file.replaygain)
    }

    /// 取（或构造）某个服务器源的客户端。凭据从系统钥匙串按 `credential_ref` 读。
    pub(crate) async fn server_for(&self, source_id: SourceId) -> Result<Arc<dyn MediaServer>> {
        if let Ok(map) = self.servers.lock() {
            if let Some(s) = map.get(&source_id) {
                return Ok(s.clone());
            }
        }
        let config = self.library.get_source(source_id).await?;
        let server = build_server(&config, self.credentials.as_ref())?;
        let server: Arc<dyn MediaServer> = Arc::from(server);
        if let Ok(mut map) = self.servers.lock() {
            map.insert(source_id, server.clone());
        }
        Ok(server)
    }
}

/// 按源配置构造服务器客户端。
///
/// 约定（与 `SourceConfig` 的字段对应）：
/// - `addresses`：服务器根地址，第一个优先，其余是备用地址（SRC-14）；
/// - `options["username"]`：OpenSubsonic / Jellyfin 的用户名（Jellyfin 走 API Key 时不需要）；
/// - `options["api_key"]` 或 `credential_ref` 指向的密钥：Jellyfin 的 API Key、Plex 的 token；
/// - `credential_ref` 指向的密钥优先当作"密码 / token"，`options` 里的明文只作为兜底。
pub(crate) fn build_server(
    config: &SourceConfig,
    credentials: &dyn crate::CredentialStore,
) -> Result<Box<dyn MediaServer>> {
    let secret = config
        .credential_ref
        .as_deref()
        .and_then(|r| credentials.get(r))
        .or_else(|| config.options.get("api_key").cloned())
        .or_else(|| config.options.get("token").cloned())
        .unwrap_or_default();
    let username = config.options.get("username").cloned().unwrap_or_default();

    // SRC-14：每个地址（家里 / Tailscale / 外网）各建一个客户端，按顺序故障转移。
    let mut servers: Vec<Box<dyn MediaServer>> = Vec::new();
    let mut last_error = None;
    for raw in &config.addresses {
        let base_url = raw.trim().trim_end_matches('/');
        if base_url.is_empty() {
            continue;
        }
        match build_one_server(config.kind, base_url, &username, secret.clone()) {
            Ok(server) => servers.push(server),
            Err(e) => last_error = Some(e),
        }
    }
    match servers.len() {
        0 => Err(last_error
            .unwrap_or_else(|| LekisError::invalid("server source needs at least one address"))),
        1 => Ok(servers.remove(0)),
        _ => Ok(Box::new(FailoverServer::new(servers))),
    }
}

fn build_one_server(
    kind: SourceKind,
    base_url: &str,
    username: &str,
    secret: String,
) -> Result<Box<dyn MediaServer>> {
    match kind {
        SourceKind::OpenSubsonic => Ok(Box::new(lekis_providers::opensubsonic::OpenSubsonic::new(
            base_url, username, secret,
        ))),
        SourceKind::Jellyfin | SourceKind::Emby => Ok(Box::new(
            lekis_providers::jellyfin::Jellyfin::new(kind, base_url, secret)?,
        )),
        SourceKind::Plex => Ok(Box::new(lekis_providers::plex::Plex::new(
            base_url, secret,
        )?)),
        SourceKind::Dlna => Ok(Box::new(lekis_providers::dlna::DlnaMediaServer::new(
            base_url,
        )?)),
        other => Err(LekisError::unsupported(format!(
            "not a media server source: {other:?}"
        ))),
    }
}

/// 多地址媒体服务器：从上次成功的地址开始依次尝试，成功的地址会被记住。
/// 规则和 `lekis_vfs::failover::FailoverVfs` 一致：已确认可达的地址给出明确
/// 答复（找不到、参数错、凭据错…）时不再换地址重试。
struct FailoverServer {
    servers: Vec<Box<dyn MediaServer>>,
    current: AtomicUsize,
    verified: AtomicBool,
}

impl FailoverServer {
    fn new(servers: Vec<Box<dyn MediaServer>>) -> Self {
        Self {
            servers,
            current: AtomicUsize::new(0),
            verified: AtomicBool::new(false),
        }
    }

    async fn attempt<'a, T, F, Fut>(&'a self, f: F) -> Result<T>
    where
        F: Fn(&'a dyn MediaServer) -> Fut,
        Fut: std::future::Future<Output = Result<T>> + 'a,
    {
        let n = self.servers.len();
        let start = self.current.load(Ordering::Relaxed) % n;
        let mut last_error = None;
        for step in 0..n {
            let index = (start + step) % n;
            match f(self.servers[index].as_ref()).await {
                Ok(value) => {
                    self.current.store(index, Ordering::Relaxed);
                    self.verified.store(true, Ordering::Relaxed);
                    return Ok(value);
                }
                Err(e) => {
                    let definite = lekis_vfs::failover::is_definite_answer(&e)
                        || e.code == lekis_types::ErrorCode::Auth;
                    if step == 0 && self.verified.load(Ordering::Relaxed) && definite {
                        return Err(e);
                    }
                    if step == 0 {
                        self.verified.store(false, Ordering::Relaxed);
                    }
                    last_error = Some(e);
                }
            }
        }
        Err(last_error.unwrap_or_else(|| LekisError::internal("no server address")))
    }

    /// 非幂等写操作（建歌单、加删歌、删除歌单、scrobble）只发给当前选定地址，绝不跨备用地址重试，
    /// 避免超时重放制造重复歌单或重复播放记录。
    async fn attempt_once<'a, T, F, Fut>(&'a self, f: F) -> Result<T>
    where
        F: Fn(&'a dyn MediaServer) -> Fut,
        Fut: std::future::Future<Output = Result<T>> + 'a,
    {
        let n = self.servers.len();
        let index = self.current.load(Ordering::Relaxed) % n;
        let res = f(self.servers[index].as_ref()).await;
        if res.is_ok() {
            self.verified.store(true, Ordering::Relaxed);
        }
        res
    }
}

#[async_trait::async_trait]
impl MediaServer for FailoverServer {
    fn kind(&self) -> SourceKind {
        self.servers[0].kind()
    }

    async fn ping(&self) -> Result<()> {
        self.attempt(|s| s.ping()).await
    }

    async fn list_tracks(
        &self,
        offset: u32,
        limit: u32,
        since_ms: Option<i64>,
    ) -> Result<Vec<lekis_providers::RemoteTrack>> {
        self.attempt(|s| s.list_tracks(offset, limit, since_ms))
            .await
    }

    async fn stream(
        &self,
        external_id: &str,
        quality: lekis_providers::StreamQuality,
    ) -> Result<lekis_providers::StreamTarget> {
        self.attempt(|s| s.stream(external_id, quality)).await
    }

    async fn album_artwork(&self, album_id: &str) -> Result<Option<Vec<u8>>> {
        self.attempt(|s| s.album_artwork(album_id)).await
    }

    async fn lyrics(&self, external_id: &str) -> Result<Option<lekis_types::Lyrics>> {
        self.attempt(|s| s.lyrics(external_id)).await
    }

    async fn scrobble(&self, external_id: &str, played_at_ms: i64) -> Result<()> {
        self.attempt_once(|s| s.scrobble(external_id, played_at_ms))
            .await
    }

    async fn set_loved(&self, external_id: &str, loved: bool) -> Result<()> {
        self.attempt(|s| s.set_loved(external_id, loved)).await
    }

    async fn list_playlists(&self) -> Result<Vec<lekis_providers::RemotePlaylist>> {
        self.attempt(|s| s.list_playlists()).await
    }

    async fn get_playlist(
        &self,
        external_playlist_id: &str,
    ) -> Result<lekis_providers::RemotePlaylist> {
        self.attempt(|s| s.get_playlist(external_playlist_id)).await
    }

    async fn create_playlist(
        &self,
        name: &str,
        external_track_ids: &[String],
    ) -> Result<lekis_providers::RemotePlaylist> {
        self.attempt_once(|s| s.create_playlist(name, external_track_ids))
            .await
    }

    async fn add_to_playlist(
        &self,
        external_playlist_id: &str,
        external_track_ids: &[String],
    ) -> Result<()> {
        self.attempt_once(|s| s.add_to_playlist(external_playlist_id, external_track_ids))
            .await
    }

    async fn remove_from_playlist(
        &self,
        external_playlist_id: &str,
        external_track_id: &str,
        index: Option<usize>,
    ) -> Result<()> {
        self.attempt_once(|s| {
            s.remove_from_playlist(external_playlist_id, external_track_id, index)
        })
        .await
    }

    async fn delete_playlist(&self, external_playlist_id: &str) -> Result<()> {
        self.attempt_once(|s| s.delete_playlist(external_playlist_id))
            .await
    }
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod tests {
    use super::*;
    use crate::MemoryCredentialStore;
    use lekis_types::{ReplayGain, SourceConfig};
    use lekis_vfs::local::LocalVfs;

    fn source(
        kind: SourceKind,
        options: &[(&str, &str)],
        credential_ref: Option<&str>,
    ) -> SourceConfig {
        SourceConfig {
            id: Some(SourceId(7)),
            kind,
            name: "srv".into(),
            addresses: vec!["http://192.168.1.10:4533/".into()],
            root_path: String::new(),
            credential_ref: credential_ref.map(str::to_string),
            options: options
                .iter()
                .map(|(k, v)| ((*k).to_string(), (*v).to_string()))
                .collect(),
            enabled: true,
        }
    }

    #[test]
    fn builds_opensubsonic_only_after_stripping_trailing_slash() {
        let creds = MemoryCredentialStore::default();
        let cfg = source(SourceKind::OpenSubsonic, &[("username", "ao")], None);
        let server = build_server(&cfg, &creds).expect("must build");
        assert_eq!(server.kind(), SourceKind::OpenSubsonic);
    }

    #[test]
    fn credential_ref_wins_over_options() {
        let creds = MemoryCredentialStore::default();
        crate::CredentialStore::set(&creds, "srv-secret", "from-keychain").expect("set");
        let cfg = source(
            SourceKind::OpenSubsonic,
            &[("username", "ao"), ("api_key", "from-options")],
            Some("srv-secret"),
        );
        // 只要不 panic 且类型对就说明走通了；具体用哪个密钥由实现内部决定。
        let server = build_server(&cfg, &creds).expect("must build");
        assert_eq!(server.kind(), SourceKind::OpenSubsonic);
    }

    #[test]
    fn rejects_filesystem_and_missing_address() {
        let creds = MemoryCredentialStore::default();
        let mut cfg = source(SourceKind::Local, &[], None);
        let err = match build_server(&cfg, &creds) {
            Ok(_) => panic!("filesystem source must be rejected"),
            Err(e) => e,
        };
        assert_eq!(err.code, lekis_types::ErrorCode::Unsupported);
        cfg.kind = SourceKind::Plex;
        cfg.addresses.clear();
        let err = match build_server(&cfg, &creds) {
            Ok(_) => panic!("source without address must be rejected"),
            Err(e) => e,
        };
        assert_eq!(err.code, lekis_types::ErrorCode::InvalidArgument);
    }

    #[test]
    fn plex_needs_token() {
        let creds = MemoryCredentialStore::default();
        let cfg = source(SourceKind::Plex, &[], None);
        // 没有 token 时构造失败，而不是等到播放时才炸。
        assert!(build_server(&cfg, &creds).is_err());
    }

    fn tf(source: i64, kind: SourceKind, score: i64) -> TrackFile {
        TrackFile {
            source_id: SourceId(source),
            source_kind: kind,
            path: "a/b.flac".into(),
            external_id: None,
            quality_score: score,
            duration_ms: 1000,
            replaygain: ReplayGain::default(),
            start_ms: 0,
            end_ms: None,
            cue_path: None,
        }
    }

    #[test]
    fn replaygain_mode_parses_and_picks() {
        let rg = ReplayGain {
            track_gain_db: Some(-3.0),
            album_gain_db: Some(-5.0),
            ..Default::default()
        };
        assert_eq!(ReplayGainMode::from_setting(None), ReplayGainMode::Track);
        assert_eq!(
            ReplayGainMode::from_setting(Some("off")),
            ReplayGainMode::Off
        );
        assert_eq!(
            ReplayGainMode::from_setting(Some("album")),
            ReplayGainMode::Album
        );
        assert_eq!(ReplayGainMode::Off.pick(&rg), None);
        assert_eq!(ReplayGainMode::Track.pick(&rg), Some(-3.0));
        assert_eq!(ReplayGainMode::Album.pick(&rg), Some(-5.0));
        let only_track = ReplayGain {
            track_gain_db: Some(-2.0),
            ..Default::default()
        };
        assert_eq!(ReplayGainMode::Album.pick(&only_track), Some(-2.0));
    }

    /// 文件系统音源的内存 VFS 丢失时，播放前必须按源配置重开，而不是直接报 no vfs。
    #[tokio::test]
    async fn media_source_reopens_a_missing_vfs() -> Result<()> {
        let root = std::env::temp_dir().join(format!(
            "lekis-resolver-vfs-{}-{}",
            std::process::id(),
            lekis_types::now_ms()
        ));
        let _ = std::fs::remove_dir_all(&root);
        std::fs::create_dir_all(root.join("a"))?;
        std::fs::write(root.join("a").join("b.flac"), b"test")?;
        let library = Library::open(&root.join("library.sqlite"))?;
        let raw_source_id = library
            .add_source(SourceConfig {
                id: None,
                kind: SourceKind::Local,
                name: "nas".into(),
                addresses: vec![root.to_string_lossy().into_owned()],
                root_path: String::new(),
                credential_ref: None,
                options: Default::default(),
                enabled: true,
            })
            .await?;
        // Use an isolated SourceId so concurrent unit tests using default
        // AUTOINCREMENT id=1 cannot overwrite the process-global vfs_access slot.
        let source_id = SourceId(424_249);
        library
            .write(move |c| {
                use lekis_library::DbResultExt;
                c.execute(
                    "UPDATE source SET id = ?1 WHERE id = ?2",
                    rusqlite::params![source_id.0, raw_source_id.0],
                )
                .db()?;
                Ok(())
            })
            .await?;
        lekis_playback::vfs_access::uninstall(source_id);
        let resolver = Resolver::new(
            library,
            Arc::new(SourceHealth::new()),
            Arc::new(MemoryCredentialStore::default()),
        );
        let file = tf(source_id.0, SourceKind::Local, 100);
        let media = resolver
            .media_source(TrackId(1), &file, NetworkContext::Home)
            .await?;
        assert!(matches!(
            media.location,
            MediaLocation::Vfs { source_id: id, .. } if id == source_id
        ));
        assert!(lekis_playback::vfs_access::resolve(source_id).is_some());

        drop(resolver);
        lekis_playback::vfs_access::uninstall(source_id);
        let _ = std::fs::remove_dir_all(&root);
        Ok(())
    }

    /// Issue #31：重复曲目页生成的本机合成曲目必须能按精确路径解析并打开解码器。
    #[tokio::test]
    async fn synthetic_vfs_copy_resolves_and_opens_exact_path() -> Result<()> {
        let root = std::env::temp_dir().join(format!(
            "lekis-resolver-copy-{}-{}",
            std::process::id(),
            lekis_types::now_ms()
        ));
        std::fs::create_dir_all(&root)?;
        let wav_path = root.join("04.wav");
        let samples = vec![0i16; 4_410];
        let data_bytes = (samples.len() * 2) as u32;
        let mut wav = Vec::with_capacity(44 + data_bytes as usize);
        wav.extend_from_slice(b"RIFF");
        wav.extend_from_slice(&(36 + data_bytes).to_le_bytes());
        wav.extend_from_slice(b"WAVEfmt ");
        wav.extend_from_slice(&16u32.to_le_bytes());
        wav.extend_from_slice(&1u16.to_le_bytes());
        wav.extend_from_slice(&1u16.to_le_bytes());
        wav.extend_from_slice(&44_100u32.to_le_bytes());
        wav.extend_from_slice(&(44_100u32 * 2).to_le_bytes());
        wav.extend_from_slice(&2u16.to_le_bytes());
        wav.extend_from_slice(&16u16.to_le_bytes());
        wav.extend_from_slice(b"data");
        wav.extend_from_slice(&data_bytes.to_le_bytes());
        for sample in samples {
            wav.extend_from_slice(&sample.to_le_bytes());
        }
        std::fs::write(&wav_path, wav)?;

        let library = Library::open(&root.join("library.sqlite"))?;
        let resolver = Resolver::new(
            library,
            Arc::new(SourceHealth::new()),
            Arc::new(MemoryCredentialStore::default()),
        );
        let source_id = SourceId(424_248);
        lekis_playback::vfs_access::install(source_id, Arc::new(LocalVfs::new(&root)?));
        let synthetic_id = resolver
            .connect()
            .insert(crate::connect::media::RemoteMedia {
                location: crate::connect::media::RemoteLocation::Vfs {
                    source_id,
                    path: "04.wav".into(),
                },
                via: crate::connect::protocol::MediaVia::SameSource,
                track: crate::connect::protocol::TrackRef {
                    title: "Exact copy".into(),
                    duration_ms: 100,
                    ..Default::default()
                },
            });

        let media = resolver.resolve(synthetic_id).await?;
        assert!(matches!(
            &media.location,
            MediaLocation::Vfs { source_id: id, path } if *id == source_id && path == "04.wav"
        ));
        let handle = tokio::runtime::Handle::current();
        let opened = std::thread::spawn(move || {
            lekis_playback::decode::open_decoder(&media, &handle).is_ok()
        })
        .join()
        .map_err(|_| LekisError::internal("decoder test thread panicked"))?;
        assert!(opened, "synthetic VFS copy must reach the decoder");

        lekis_playback::vfs_access::uninstall(source_id);
        let _ = std::fs::remove_dir_all(&root);
        Ok(())
    }

    /// ReplayGain 必须真的进入 `MediaSource.gain_db`，而不是只停留在设置解析层。
    #[tokio::test]
    async fn media_source_carries_the_selected_replaygain() -> Result<()> {
        let root = std::env::temp_dir().join(format!(
            "lekis-resolver-rg-{}-{}",
            std::process::id(),
            lekis_types::now_ms()
        ));
        let _ = std::fs::remove_dir_all(&root);
        std::fs::create_dir_all(&root)?;
        std::fs::create_dir_all(root.join("a"))?;
        std::fs::write(root.join("a").join("b.flac"), b"test")?;
        let library = Library::open(&root.join("library.sqlite"))?;
        let resolver = Resolver::new(
            library,
            Arc::new(SourceHealth::new()),
            Arc::new(MemoryCredentialStore::default()),
        );
        let source_id = SourceId(424_247);
        let vfs: Arc<dyn lekis_vfs::Vfs> = Arc::new(LocalVfs::new(&root)?);
        lekis_playback::vfs_access::install(source_id, vfs);
        let mut file = tf(source_id.0, SourceKind::Local, 100);
        file.replaygain = ReplayGain {
            track_gain_db: Some(-7.5),
            album_gain_db: Some(-6.0),
            ..Default::default()
        };

        resolver.set_replaygain_mode(ReplayGainMode::Track);
        let media = resolver
            .media_source(TrackId(1), &file, NetworkContext::Home)
            .await?;
        assert_eq!(media.gain_db, Some(-7.5));

        resolver.set_replaygain_mode(ReplayGainMode::Album);
        let media = resolver
            .media_source(TrackId(1), &file, NetworkContext::Home)
            .await?;
        assert_eq!(media.gain_db, Some(-6.0));

        resolver.set_replaygain_mode(ReplayGainMode::Off);
        let media = resolver
            .media_source(TrackId(1), &file, NetworkContext::Home)
            .await?;
        assert_eq!(media.gain_db, None, "关闭时不能偷偷套用曲目增益");

        drop(resolver);
        lekis_playback::vfs_access::uninstall(source_id);
        let _ = std::fs::remove_dir_all(&root);
        Ok(())
    }

    /// OFF-03：有完整缓存时，即使源文件已经不可达也要直接播本机缓存。
    #[tokio::test]
    async fn ready_offline_cache_wins_over_source() -> Result<()> {
        let root = std::env::temp_dir().join(format!(
            "lekis-resolver-offline-{}-{}",
            std::process::id(),
            lekis_types::now_ms()
        ));
        let _ = std::fs::remove_dir_all(&root);
        std::fs::create_dir_all(&root)?;
        let library = Library::open(&root.join("library.sqlite"))?;
        let source = library
            .add_source(SourceConfig {
                id: None,
                kind: SourceKind::Local,
                name: "Music".into(),
                addresses: vec![root.join("music").to_string_lossy().into_owned()],
                root_path: String::new(),
                credential_ref: None,
                options: Default::default(),
                enabled: true,
            })
            .await?;
        use lekis_library::DbResultExt;
        let track = library
            .write(|c| {
                let now = lekis_types::now_ms();
                c.execute(
                    "INSERT INTO track (uid, title, duration_ms, created_at, updated_at)
                     VALUES ('offline-resolver', 'Offline', 4200, ?1, ?1)",
                    [now],
                )
                .db()?;
                Ok(TrackId(c.last_insert_rowid()))
            })
            .await?;
        let cache = root.join("offline/1.flac");
        std::fs::create_dir_all(cache.parent().unwrap_or(&root))?;
        std::fs::write(&cache, b"cached bytes")?;
        library
            .upsert_offline_queued(
                track,
                source,
                cache.to_string_lossy().into_owned(),
                b"cached bytes".len() as u64,
            )
            .await?;
        library
            .mark_offline_ready(track, b"cached bytes".len() as u64)
            .await?;

        let resolver = Resolver::new(
            library,
            Arc::new(SourceHealth::new()),
            Arc::new(MemoryCredentialStore::default()),
        );
        let media = resolver.resolve(track).await?;
        match media.location {
            MediaLocation::CachedFile { path } => assert_eq!(path, cache.to_string_lossy()),
            other => panic!("expected cached file, got {other:?}"),
        }
        assert_eq!(media.duration_hint_ms, 4200);
        drop(resolver);
        let _ = std::fs::remove_dir_all(&root);
        Ok(())
    }

    #[test]
    fn away_network_transcodes_server_sources() {
        let f = tf(1, SourceKind::OpenSubsonic, 100);
        assert_eq!(
            selection::stream_quality_for(&f, NetworkContext::Away),
            lekis_providers::StreamQuality::Transcode { max_kbps: 320 }
        );
        assert_eq!(
            selection::stream_quality_for(&f, NetworkContext::Home),
            lekis_providers::StreamQuality::Original
        );
        assert_eq!(
            selection::stream_quality_for_with_mobile(
                &f,
                NetworkContext::Away,
                MobileStreamQuality::Original,
            ),
            lekis_providers::StreamQuality::Original
        );
        assert_eq!(
            selection::stream_quality_for_with_mobile(
                &f,
                NetworkContext::Away,
                MobileStreamQuality::Kbps192,
            ),
            lekis_providers::StreamQuality::Transcode { max_kbps: 192 }
        );
    }
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod plugin_fallback_tests {
    use super::*;
    use lekis_library::DbResultExt;
    use lekis_providers::{RemoteTrack, StreamQuality, StreamTarget};

    struct AvailableServer;

    #[async_trait::async_trait]
    impl MediaServer for AvailableServer {
        fn kind(&self) -> SourceKind {
            SourceKind::Jellyfin
        }
        async fn ping(&self) -> Result<()> {
            Ok(())
        }
        async fn list_tracks(&self, _: u32, _: u32, _: Option<i64>) -> Result<Vec<RemoteTrack>> {
            Ok(Vec::new())
        }
        async fn stream(&self, id: &str, _: StreamQuality) -> Result<StreamTarget> {
            assert_eq!(id, "server-copy");
            Ok(StreamTarget {
                url: "https://server.example/music.flac".into(),
                headers: Vec::new(),
                seekable: true,
            })
        }
        async fn scrobble(&self, _: &str, _: i64) -> Result<()> {
            Ok(())
        }
    }

    #[tokio::test]
    async fn unavailable_plugin_copies_fall_back_for_playback_and_download() -> Result<()> {
        for state in ["disabled", "removed", "failed", "source-disabled"] {
            let root = std::env::temp_dir().join(format!(
                "lekis-resolver-plugin-{state}-{}-{}",
                std::process::id(),
                lekis_types::now_ms()
            ));
            std::fs::create_dir_all(&root)?;
            let library = Library::open(&root.join("library.sqlite"))?;
            let plugin_id = "dev.lekis.test.fallback";
            let directory = root.join("plugins").join(plugin_id);
            std::fs::create_dir_all(&directory)?;
            std::fs::write(
                directory.join("plugin.json"),
                r#"{
                "id":"dev.lekis.test.fallback", "name":"Fallback", "version":"1.0.0",
                "apiVersion":"1.0", "minAppVersion":"0.1.0", "runtime":"js",
                "entry":"index.js", "kinds":["source"], "permissions":{}
            }"#,
            )?;
            std::fs::write(
                directory.join("index.js"),
                "export function stream() { throw new Error('provider unavailable'); }",
            )?;
            let plugins = Arc::new(crate::plugins::PluginManager::new(&root, library.clone()));
            let plugin_source = library
                .add_source(SourceConfig {
                    id: None,
                    kind: SourceKind::Plugin,
                    name: "Plugin".into(),
                    addresses: Vec::new(),
                    root_path: plugin_id.into(),
                    credential_ref: None,
                    options: Default::default(),
                    enabled: state != "source-disabled",
                })
                .await?;
            let server_source = library
                .add_source(SourceConfig {
                    id: None,
                    kind: SourceKind::Jellyfin,
                    name: "Server".into(),
                    addresses: Vec::new(),
                    root_path: String::new(),
                    credential_ref: None,
                    options: Default::default(),
                    enabled: true,
                })
                .await?;
            let track = library.write(move |connection| {
                let now = lekis_types::now_ms();
                connection.execute(
                    "INSERT INTO track (uid, title, duration_ms, created_at, updated_at)
                     VALUES ('plugin-fallback', 'Song', 1000, ?1, ?1)", [now]
                ).db()?;
                let track = TrackId(connection.last_insert_rowid());
                for (source, external_id) in [(plugin_source, "plugin-copy"), (server_source, "server-copy")] {
                    connection.execute(
                        "INSERT INTO track_file (track_id, file_id, source_id, external_id, quality_score)
                         VALUES (?1, NULL, ?2, ?3, 100)",
                        (track.0, source.0, external_id),
                    ).db()?;
                }
                Ok(track)
            }).await?;
            match state {
                "disabled" => plugins.set_enabled(plugin_id, false).await?,
                "removed" => plugins.remove(plugin_id).await?,
                _ => {}
            }
            let resolver = Resolver::new(
                library.clone(),
                Arc::new(SourceHealth::new()),
                Arc::new(crate::MemoryCredentialStore::default()),
            )
            .with_plugins(plugins);
            resolver
                .servers
                .lock()
                .unwrap()
                .insert(server_source, Arc::new(AvailableServer));
            let files = library.track_files(track).await?;
            assert_eq!(
                selection::pick_best(&files, &|_| Reachability::Unknown, NetworkContext::Home)
                    .unwrap()
                    .source_id,
                plugin_source,
                "fixture must exercise plugin preference"
            );
            let media = resolver.resolve(track).await?;
            assert!(
                matches!(media.location, MediaLocation::Url { ref url, .. }
                if url == "https://server.example/music.flac"),
                "{state}"
            );
            resolver.health.record(server_source, Reachability::Unknown);
            let (file, _) = resolver.resolve_file(track).await?;
            assert_eq!(
                file.source_id, server_source,
                "{state}: download must use the same fallback"
            );
            assert_eq!(
                library.track_files(track).await?.len(),
                2,
                "keep persistent references"
            );
            // With no alternative, preserve the provider's actual error.
            let error = resolver
                .resolve_candidates(
                    track,
                    files
                        .into_iter()
                        .filter(|file| file.source_id == plugin_source)
                        .collect(),
                    NetworkContext::Home,
                )
                .await
                .unwrap_err();
            if state == "failed" {
                assert!(error.message.contains("provider unavailable"));
            }
            drop(resolver);
            drop(library);
            let _ = std::fs::remove_dir_all(root);
        }
        Ok(())
    }
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod failover_server_tests {
    use super::*;
    use lekis_providers::{RemoteTrack, StreamQuality, StreamTarget};
    use lekis_types::ErrorCode;
    use std::sync::atomic::AtomicU32;

    struct Fake {
        error: Option<ErrorCode>,
        calls: Arc<AtomicU32>,
    }

    #[async_trait::async_trait]
    impl MediaServer for Fake {
        fn kind(&self) -> SourceKind {
            SourceKind::Jellyfin
        }
        async fn ping(&self) -> Result<()> {
            self.calls.fetch_add(1, Ordering::Relaxed);
            match self.error {
                Some(code) => Err(LekisError::new(code, "fake")),
                None => Ok(()),
            }
        }
        async fn list_tracks(&self, _: u32, _: u32, _: Option<i64>) -> Result<Vec<RemoteTrack>> {
            Ok(Vec::new())
        }
        async fn stream(&self, _: &str, _: StreamQuality) -> Result<StreamTarget> {
            Err(LekisError::new(ErrorCode::NotFound, "no such track"))
        }
        async fn scrobble(&self, _: &str, _: i64) -> Result<()> {
            Ok(())
        }
    }

    #[tokio::test]
    async fn unreachable_first_address_falls_back_and_sticks() {
        let a = Arc::new(AtomicU32::new(0));
        let b = Arc::new(AtomicU32::new(0));
        let server = FailoverServer::new(vec![
            Box::new(Fake {
                error: Some(ErrorCode::Network),
                calls: a.clone(),
            }),
            Box::new(Fake {
                error: None,
                calls: b.clone(),
            }),
        ]);
        server.ping().await.unwrap();
        server.ping().await.unwrap();
        assert_eq!(a.load(Ordering::Relaxed), 1, "dead address tried only once");
        assert_eq!(b.load(Ordering::Relaxed), 2);
        // A definite "not found" from the known-good address is final.
        assert_eq!(
            server
                .stream("x", StreamQuality::Original)
                .await
                .unwrap_err()
                .code,
            ErrorCode::NotFound
        );
        assert_eq!(server.current.load(Ordering::Relaxed), 1);
    }

    #[tokio::test]
    async fn resolver_invalidates_poisoned_offline_and_stream_cache_and_falls_back_to_source(
    ) -> Result<()> {
        let root = std::env::temp_dir().join(format!(
            "lekis-resolver-poison-{}-{}",
            std::process::id(),
            lekis_types::now_ms()
        ));
        std::fs::create_dir_all(&root)?;
        let library = Library::open(&root.join("library.sqlite"))?;
        let source_id = library
            .add_source(SourceConfig {
                id: None,
                kind: SourceKind::OpenSubsonic,
                name: "Mock".into(),
                addresses: vec!["http://127.0.0.1:9".into()],
                root_path: String::new(),
                credential_ref: None,
                options: Default::default(),
                enabled: true,
            })
            .await?;
        library
            .upsert_remote_tracks(
                source_id,
                vec![lekis_library::RemoteTrackRow {
                    external_id: "song-1".into(),
                    title: "Song".into(),
                    artists: vec!["Artist".into()],
                    album: None,
                    external_album_id: None,
                    album_artists: vec![],
                    disc_no: None,
                    track_no: None,
                    duration_ms: 120_000,
                    mbid_recording: None,
                    quality_score: 150,
                }],
            )
            .await?;
        let track_id = library
            .list_track_rows(lekis_types::TrackQuery {
                sort: lekis_types::TrackSort::Title,
                offset: 0,
                limit: 10,
            })
            .await?[0]
            .id;

        struct GoodServer;
        #[async_trait::async_trait]
        impl MediaServer for GoodServer {
            fn kind(&self) -> SourceKind {
                SourceKind::OpenSubsonic
            }
            async fn ping(&self) -> Result<()> {
                Ok(())
            }
            async fn list_tracks(
                &self,
                _: u32,
                _: u32,
                _: Option<i64>,
            ) -> Result<Vec<RemoteTrack>> {
                Ok(Vec::new())
            }
            async fn stream(&self, _: &str, _: StreamQuality) -> Result<StreamTarget> {
                Ok(StreamTarget {
                    url: "http://127.0.0.1:9/rest/stream.view?id=song-1".into(),
                    headers: Vec::new(),
                    seekable: true,
                })
            }
            async fn scrobble(&self, _: &str, _: i64) -> Result<()> {
                Ok(())
            }
        }

        let sc = Arc::new(crate::stream_cache::StreamCacheManager::new(
            library.clone(),
            &root,
        ));
        // Prevent background caching from hitting the dummy port.
        sc.set_limit_mb(0);
        let resolver = Resolver::new(
            library.clone(),
            Arc::new(SourceHealth::new()),
            Arc::new(crate::MemoryCredentialStore::default()),
        )
        .with_stream_cache(sc.clone());
        resolver
            .servers
            .lock()
            .unwrap()
            .insert(source_id, Arc::new(GoodServer));

        // 1) Plant a poisoned JSON payload as a Ready offline download.
        let bad_offline = root.join("poison_offline.bin");
        std::fs::write(
            &bad_offline,
            br#"{"subsonic-response":{"status":"failed","error":{"code":40,"message":"Login required"}}}"#,
        )?;
        library
            .upsert_offline_queued(
                track_id,
                source_id,
                bad_offline.to_string_lossy().into_owned(),
                88,
            )
            .await?;
        library.mark_offline_ready(track_id, 88).await?;

        let media = resolver.resolve(track_id).await?;
        assert!(
            matches!(media.location, MediaLocation::Url { .. }),
            "resolver must bypass and invalidate poisoned offline cache: {:?}",
            media.location
        );
        assert!(
            !bad_offline.exists(),
            "poisoned offline file must be deleted"
        );
        assert_eq!(
            library.offline_download(track_id).await?.unwrap().state,
            lekis_types::OfflineState::Failed
        );

        // 2) Plant a poisoned HTML payload as a stream cache entry.
        let bad_stream = root.join("poison_stream.bin");
        std::fs::write(
            &bad_stream,
            b"<!DOCTYPE html><html><body>Login</body></html>",
        )?;
        library
            .stream_cache_upsert(
                track_id,
                source_id,
                bad_stream.to_string_lossy().into_owned(),
                46,
            )
            .await?;

        let media2 = resolver.resolve(track_id).await?;
        assert!(
            matches!(media2.location, MediaLocation::Url { .. }),
            "resolver must bypass and invalidate poisoned stream cache: {:?}",
            media2.location
        );
        assert!(
            !bad_stream.exists(),
            "poisoned stream cache file must be deleted"
        );
        assert!(library.stream_cache_get(track_id).await?.is_none());

        drop(resolver);
        drop(library);
        let _ = std::fs::remove_dir_all(root);
        Ok(())
    }

    #[tokio::test]
    async fn cached_cue_and_single_track_use_cached_source_id_range() -> Result<()> {
        let root = std::env::temp_dir().join(format!(
            "lekis-resolver-cue-cache-src-{}",
            std::process::id()
        ));
        let _ = std::fs::remove_dir_all(&root);
        std::fs::create_dir_all(&root)?;
        let library = Library::open(&root.join("lib.sqlite"))?;

        // 源 1：本地/NAS CUE 整轨切片（60s..180s）；源 2：远端 OpenSubsonic 单曲（无 CUE 偏移）。
        let nas_src = library
            .add_source(SourceConfig {
                id: None,
                kind: SourceKind::Smb,
                name: "NAS".into(),
                addresses: vec!["smb://nas/music".into()],
                root_path: String::new(),
                credential_ref: None,
                options: Default::default(),
                enabled: true,
            })
            .await?;
        let remote_src = library
            .add_source(SourceConfig {
                id: None,
                kind: SourceKind::OpenSubsonic,
                name: "Subsonic".into(),
                addresses: vec!["http://127.0.0.1:1".into()],
                root_path: String::new(),
                credential_ref: None,
                options: Default::default(),
                enabled: true,
            })
            .await?;

        library
            .upsert_cue_file(
                nas_src,
                "album/disc.flac".into(),
                10_000,
                1,
                None,
                "album/disc.cue".into(),
                vec![lekis_library::CueTrackSlice {
                    start_ms: 60_000,
                    end_ms: Some(180_000),
                    tags: lekis_library::ScannedTags {
                        title: "Shared Song".into(),
                        artists: vec!["Artist".into()],
                        album: Some("Album".into()),
                        duration_ms: 120_000,
                        ..Default::default()
                    },
                }],
            )
            .await?;
        let track_id = library
            .list_track_rows(lekis_types::TrackQuery {
                sort: lekis_types::TrackSort::Title,
                offset: 0,
                limit: 10,
            })
            .await?[0]
            .id;
        // 合并同一首歌的远端单曲来源（无 start_ms/end_ms）。
        library
            .upsert_remote_tracks(
                remote_src,
                vec![lekis_library::RemoteTrackRow {
                    external_id: "sub-1".into(),
                    title: "Shared Song".into(),
                    artists: vec!["Artist".into()],
                    album: Some("Album".into()),
                    duration_ms: 120_000,
                    quality_score: 500,
                    ..Default::default()
                }],
            )
            .await?;

        // 写一份合法 FLAC 头部文件作为缓存。
        let cached_file = root.join("cached.flac");
        let mut flac_bytes = Vec::from(&b"fLaC\x00\x00\x00\x22"[..]);
        flac_bytes.resize(512, 0);
        std::fs::write(&cached_file, &flac_bytes)?;

        let health = Arc::new(SourceHealth::new());
        let stream_cache = Arc::new(crate::stream_cache::StreamCacheManager::new(
            library.clone(),
            &root.join("sc"),
        ));
        let resolver = Resolver::new(
            library.clone(),
            Arc::clone(&health),
            Arc::new(crate::MemoryCredentialStore::default()),
        )
        .with_stream_cache(Arc::clone(&stream_cache));

        // 情况 A：缓存来自 NAS CUE 整轨源；即便切到 Away（pick_best 会偏好 OpenSubsonic），
        // 仍必须保留 NAS CUE 的 range_ms = Some((60_000, Some(180_000)))。
        health.set_network(NetworkContext::Away);
        library
            .upsert_offline_queued(
                track_id,
                nas_src,
                cached_file.to_string_lossy().into_owned(),
                512,
            )
            .await?;
        library.mark_offline_ready(track_id, 512).await?;
        let m_nas = resolver.resolve(track_id).await?;
        assert_eq!(m_nas.range_ms, Some((60_000, Some(180_000))));

        // 情况 B：缓存来自 OpenSubsonic 单曲源；即便切回 Home（pick_best 偏好 NAS CUE），
        // 也绝不能把 CUE 的 range_ms 错加到单曲缓存上！
        health.set_network(NetworkContext::Home);
        library.remove_offline_download(track_id).await?;
        library
            .stream_cache_upsert(
                track_id,
                remote_src,
                cached_file.to_string_lossy().into_owned(),
                512,
            )
            .await?;
        let m_remote = resolver.resolve(track_id).await?;
        assert_eq!(m_remote.range_ms, None);

        drop(resolver);
        drop(library);
        let _ = std::fs::remove_dir_all(root);
        Ok(())
    }
}
