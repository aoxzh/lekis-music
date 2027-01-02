//! 核心运行时上下文与内部服务装配（共享基础设施 + 领域状态容器）。
//!
//! [`Services`] 持有所有子系统的共享句柄；对外能力按领域拆在 [`crate::services`] 中。

use crate::{
    alternate_source, cast, config, connect, enrich, events, events::EventBus, logs, lyrics_lookup,
    offline, platform::PlatformServices, plugins, podcast, radio, resolver, scrobble,
    selection::SourceHealth, settings, sidecars, stream_cache, CoreConfig,
};
use lekis_library::Library;
use lekis_playback::{CrossfadeControl, EqControl, PlaybackEngine};
use lekis_scanner::{tags::LoftyTagReader, Scanner};
use lekis_types::*;
use std::future::Future;
use std::sync::Arc;
use tokio::runtime::Handle;

mod scan_guard;
mod settings_apply;
pub(crate) mod vfs_provider;
mod watchers;

#[cfg(test)]
mod tests_autoplay;
#[cfg(test)]
mod tests_watchers;

use lekis_playback::VfsProvider as _;
pub(crate) use scan_guard::{ScanCancelHandle, ScanCancelMap, ScanGuard};
pub(crate) use vfs_provider::CoreVfsProvider;
use watchers::{auto_continue_watcher, autoplay_watcher, lazy_tag_hydrator};
#[allow(unused_imports)]
pub(crate) use watchers::{
    run_auto_continue_watcher, run_autoplay_watcher, should_apply_autoplay,
    should_trigger_auto_continue, AutoplayGuard,
};

/// `(epoch, vfs)` entry stored per `SourceId` so stale opens cannot overwrite newer config/evictions.
pub(crate) type VfsCacheEntry = (u64, Option<Arc<dyn lekis_vfs::Vfs>>);

/// 当前活跃队列绑定的命名暂存及其精确锚定的引擎 `queue_session_id`。
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub(crate) struct ActiveStashBinding {
    pub(crate) id: Option<i64>,
    pub(crate) queue_session_id: u64,
    /// `true` 表示引擎已真正应用并发布过 `queue_session_id`；`false` 表示 `RestoreQueue` 仍在途。
    pub(crate) applied: bool,
}

impl ActiveStashBinding {
    pub(crate) fn matches(self, snap: &lekis_playback::PlaybackSnapshot) -> bool {
        self.id.is_some()
            && self.queue_session_id != 0
            && !snap.queue.is_empty()
            && snap.queue_session_id == self.queue_session_id
    }
}

pub(crate) struct Services {
    pub(crate) config: CoreConfig,
    pub(crate) device_id: DeviceId,
    pub(crate) library: Library,
    pub(crate) scanner: Scanner,
    pub(crate) engine: PlaybackEngine,
    pub(crate) alternate_preview: tokio::sync::Mutex<alternate_source::PreviewState>,
    pub(crate) events: EventBus,
    pub(crate) platform: PlatformServices,
    /// 音源可达性与网络环境（SRC-14）。
    pub(crate) health: Arc<SourceHealth>,
    /// 已经构造好的服务器客户端缓存（SRC-04~06）。
    pub(crate) servers: std::sync::Mutex<
        std::collections::HashMap<SourceId, Arc<dyn lekis_providers::MediaServer>>,
    >,
    /// HLC 时钟（SYN-01）。
    pub(crate) clock: std::sync::Mutex<lekis_sync::HlcClock>,
    /// 元数据补全流水线（ENR-01/03/06）。
    pub(crate) enrich: Arc<enrich::EnrichPipeline>,
    /// 批量元数据补全取消标记。
    pub(crate) enrich_cancel: Arc<std::sync::atomic::AtomicBool>,
    /// 串行化「全部接受」批量候选应用，避免重复点击并发重入。
    pub(crate) enrich_accept_lock: Arc<tokio::sync::Mutex<()>>,
    pub(crate) lyrics_lookup: lyrics_lookup::LyricsLookup,
    /// 已经打开的 VFS 缓存及其单调递增 epoch（由 [`CoreVfsProvider`] 单飞管理）。
    pub(crate) vfs: std::sync::Mutex<std::collections::HashMap<SourceId, VfsCacheEntry>>,
    /// 实例注入的 VFS 提供器（替代旧的全局 `vfs_access` 注册表）。
    pub(crate) vfs_provider: Arc<CoreVfsProvider>,
    /// 选源器（持有服务器客户端缓存和 ReplayGain 模式）。
    pub(crate) resolver: Arc<resolver::Resolver>,
    /// 第三方听歌记录上报（DIS-07）。
    pub(crate) scrobble: Arc<scrobble::Scrobbler>,
    /// 网络电台（SRC-11）：Radio Browser 客户端和筛选缓存。
    pub(crate) radio: radio::RadioBrowser,
    /// 播客（SRC-12）：Apple 目录 + RSS 抓取。
    pub(crate) podcast: podcast::PodcastClient,
    /// 正在进行的离线下载（曲目 → 取消标记）。
    pub(crate) downloads:
        std::sync::Mutex<std::collections::HashMap<TrackId, Arc<std::sync::atomic::AtomicBool>>>,
    /// 正在进行的音源扫描（音源 → 取消句柄）。
    pub(crate) scan_cancels: ScanCancelMap,
    /// NAS / 远端流媒体自动播放缓存（OFF-03）。
    pub(crate) stream_cache: Arc<stream_cache::StreamCacheManager>,
    /// 本地插件管理（PLG-01~07）。
    pub(crate) plugins: Arc<plugins::PluginManager>,
    /// 10 段均衡器参数（PLY-04）；和播放引擎共享，设置后立即生效。
    pub(crate) eq: Arc<EqControl>,
    /// 交叉淡入淡出控制（PLY-02）；和播放引擎共享，设置后下一首切歌立即生效。
    pub(crate) crossfade: Arc<CrossfadeControl>,
    /// 「在其他设备上播放」/ 遥控（CST-01~06）。
    pub(crate) connect: connect::ConnectHub,
    /// 媒体投放：Chromecast 与 DLNA 音箱/功放。
    pub(crate) cast: cast::CastHub,
    /// 本地文件夹实时监听句柄（LIB-04）：音源更新 / 删除时自动停止。
    pub(crate) watchers: std::sync::Mutex<
        std::collections::HashMap<
            SourceId,
            (lekis_vfs::LocalFolderWatcher, tokio::task::JoinHandle<()>),
        >,
    >,
    /// 精细网络与电量环境状态（SRC-14）。
    pub(crate) network_env: std::sync::RwLock<crate::platform::NetworkEnvironment>,
    /// 计费网络 / 低电量下是否暂停后台缓存与重型任务（`network.pause_on_metered`，默认开）。
    pub(crate) pause_on_metered: std::sync::atomic::AtomicBool,
    /// 已下发的播放倍速（`f32::to_bits`），避免 `apply_setting` 读到异步 `engine.snapshot()` 的旧值。
    pub(crate) playback_speed_bits: std::sync::atomic::AtomicU32,
    /// 已下发的跳过静音开关，与 `playback_speed_bits` 配套避免互相覆盖。
    pub(crate) skip_silence: std::sync::atomic::AtomicBool,
    /// 已下发的 BS2B 耳机交叉馈送开关与预设名。
    pub(crate) crossfeed_enabled: std::sync::atomic::AtomicBool,
    pub(crate) crossfeed_preset: std::sync::Mutex<String>,
    /// Autoplay / 无限电台（`∞`）开关（`playback.autoplay_enabled`，默认关）。
    pub(crate) autoplay_enabled: std::sync::atomic::AtomicBool,
    /// Autoplay 开关打开时立即唤醒后台监听任务检查当前队尾。
    pub(crate) autoplay_notify: Arc<tokio::sync::Notify>,
    /// 外部调用方已显式更新过 EQ（避免后台启动恢复任务晚到时覆盖刚设置的设备 EQ）。
    pub(crate) eq_overridden: std::sync::atomic::AtomicBool,
    /// 本地离线 `HY-MT 1.8B` `llama-server` 进程管理器（阶段 C1）。
    pub(crate) hymt_server: Arc<lekis_enrich::HyMtServerManager>,
    /// 正在进行的 `HY-MT` 模型下载进度表。
    pub(crate) hymt_downloads: Arc<
        tokio::sync::Mutex<
            std::collections::BTreeMap<String, crate::lyrics_translation::HyMtDownloadProgress>,
        >,
    >,
    /// 指向自身的弱引用，便于本地目录监听等 `&self` 路径在需要时升级为 `Arc<Services>` 调用侧车回填。
    pub(crate) self_weak: std::sync::OnceLock<std::sync::Weak<Services>>,
    /// 单调递增的智能随机提示请求代数，用于淘汰过期的异步 SQLite 查询。
    pub(crate) smart_shuffle_gen: std::sync::atomic::AtomicU64,
    /// 核心 tokio 运行时句柄，供同步播放替换路径异步落盘旧暂存书签。
    pub(crate) runtime_handle: Handle,
    /// 当前活跃队列绑定的 `queue_stash.id` 与生效所需的最低 `queue_version`（原子读取/更新/解绑）。
    pub(crate) active_stash: std::sync::Mutex<ActiveStashBinding>,
    /// 串行化命名队列暂存变更与 `save_playback_state`，防止并发切换/保存/删除互相覆写。
    pub(crate) stash_op_lock: tokio::sync::Mutex<()>,
    /// 上一次从首页一键切换暂存时被替换掉的非空未保存队列（单槽内存缓冲，供 SnackBar 一键补存）。
    pub(crate) last_unsaved_queue: std::sync::Mutex<Option<lekis_library::PlaybackStateRow>>,
    /// 同步 `SetQueue` 路径派发的旧暂存书签回写句柄，供后续暂存读写前排空以确保严格顺序。
    pub(crate) pending_stash_flushes: std::sync::Mutex<Vec<tokio::task::JoinHandle<()>>>,
    /// 启动期核心播放设置（ReplayGain / DoP / Gapless / Crossfade / 倍速 / EQ）就绪信号。
    pub(crate) playback_settings_ready: tokio::sync::watch::Receiver<bool>,
    /// 启动期后台 `list_sources` VFS 预热完成信号。
    #[cfg_attr(not(test), allow(dead_code))]
    pub(crate) startup_vfs_ready: tokio::sync::watch::Receiver<bool>,
    /// 实例级按 `(SourceId, dir_path)` 串行化 `.lekis-meta.json` 侧车读改写门控。
    pub(crate) sidecar_dir_locks: sidecars::DirMetaLocks,
    /// 实例级侧车全库回填防重入标记。
    pub(crate) sidecar_backfill_running: std::sync::atomic::AtomicBool,
}

impl Services {
    /// 等待启动期核心播放设置加载并应用完成（若已就绪则零等待直接返回）。
    pub(crate) async fn wait_playback_settings_ready(&self) {
        let mut rx = self.playback_settings_ready.clone();
        if *rx.borrow() {
            return;
        }
        let _ = rx.wait_for(|&ready| ready).await;
    }

    /// 读取当前活跃队列绑定的命名队列暂存 ID（`None` 表示当前为未命名临时队列或队列已被清空/替换）。
    pub(crate) fn active_stash_id(&self) -> Option<i64> {
        let snap = self.engine.snapshot();
        self.matching_active_stash_id(&snap)
    }

    /// 原子更新当前活跃队列绑定的命名队列暂存 ID 及其精确 `queue_session_id`，返回旧绑定。
    pub(crate) fn set_active_stash(
        &self,
        id: Option<i64>,
        queue_session_id: u64,
        applied: bool,
    ) -> ActiveStashBinding {
        let normalized = id.filter(|&v| v > 0 && queue_session_id != 0);
        let next = ActiveStashBinding {
            id: normalized,
            queue_session_id: if normalized.is_some() {
                queue_session_id
            } else {
                0
            },
            applied: normalized.is_some() && applied,
        };
        let mut binding = self.active_stash.lock().unwrap_or_else(|e| e.into_inner());
        std::mem::replace(&mut *binding, next)
    }

    /// 检查当前绑定是否仍指向目标 `(id, queue_session_id)`（不受 `applied` 幂等推进影响）。
    pub(crate) fn is_active_stash_target(&self, id: i64, queue_session_id: u64) -> bool {
        let binding = self.active_stash.lock().unwrap_or_else(|e| e.into_inner());
        binding.id == Some(id) && binding.queue_session_id == queue_session_id
    }

    /// 若当前绑定仍指向 `(id, queue_session_id)`，将其标记为已生效并返回 `true`。
    pub(crate) fn mark_active_stash_applied(&self, id: i64, queue_session_id: u64) -> bool {
        let mut binding = self.active_stash.lock().unwrap_or_else(|e| e.into_inner());
        if binding.id == Some(id) && binding.queue_session_id == queue_session_id {
            binding.applied = true;
            true
        } else {
            false
        }
    }

    /// 仅当当前绑定仍指向 `(id, queue_session_id)` 时回滚为 `restore`（用于命令发送失败回退）。
    pub(crate) fn rollback_active_stash_if(
        &self,
        id: Option<i64>,
        queue_session_id: u64,
        restore: ActiveStashBinding,
    ) {
        let mut binding = self.active_stash.lock().unwrap_or_else(|e| e.into_inner());
        if binding.id == id && binding.queue_session_id == queue_session_id {
            *binding = restore;
        }
    }

    /// 仅当当前活跃暂存仍绑定到 `id` 时原子解除绑定。
    pub(crate) fn clear_active_stash_if(&self, id: i64) -> bool {
        let mut binding = self.active_stash.lock().unwrap_or_else(|e| e.into_inner());
        if binding.id == Some(id) {
            *binding = ActiveStashBinding::default();
            true
        } else {
            false
        }
    }

    /// 原子取出并清空当前活跃暂存绑定。
    pub(crate) fn take_active_stash(&self) -> ActiveStashBinding {
        let mut binding = self.active_stash.lock().unwrap_or_else(|e| e.into_inner());
        std::mem::take(&mut *binding)
    }

    /// 原子校验快照 `queue_session_id` 是否精确命中当前活跃暂存绑定；
    /// - 命中且队列非空时顺带推进 `applied = true` 并返回暂存 ID；
    /// - 若绑定已生效但引擎已切入其他会话（清空、整队替换、空后起播），自动解除绑定并返回 `None`。
    pub(crate) fn matching_active_stash_id(
        &self,
        snap: &lekis_playback::PlaybackSnapshot,
    ) -> Option<i64> {
        let mut binding = self.active_stash.lock().unwrap_or_else(|e| e.into_inner());
        let id = binding.id?;
        if binding.matches(snap) {
            binding.applied = true;
            return Some(id);
        }
        if binding.applied {
            *binding = ActiveStashBinding::default();
        }
        None
    }

    /// 当给定快照为空队列且当前活跃暂存绑定已生效时，原子解除绑定（绝不向暂存回写空队列）。
    pub(crate) fn detach_active_stash_if_empty_snapshot(
        &self,
        snap: &lekis_playback::PlaybackSnapshot,
    ) -> bool {
        if !snap.queue.is_empty() {
            return false;
        }
        let mut binding = self.active_stash.lock().unwrap_or_else(|e| e.into_inner());
        if binding.id.is_some() && binding.applied {
            *binding = ActiveStashBinding::default();
            true
        } else {
            false
        }
    }

    /// 保存空队列会话时原子检查活跃暂存绑定：
    /// - 若有在途的暂存恢复/切换尚未生效（`!binding.applied`），返回 `false`，
    ///   不解绑且跳过清空 `playback_state`；
    /// - 否则若当前仍绑定活跃暂存则原子解绑，并返回 `true` 允许清空 `playback_state`。
    pub(crate) fn detach_active_stash_on_empty_save(
        &self,
        snap: &lekis_playback::PlaybackSnapshot,
    ) -> bool {
        if !snap.queue.is_empty() {
            return true;
        }
        let mut binding = self.active_stash.lock().unwrap_or_else(|e| e.into_inner());
        if binding.id.is_some() {
            if !binding.applied {
                return false;
            }
            *binding = ActiveStashBinding::default();
        }
        true
    }

    fn spawn_stash_flush(&self, stash_id: i64, snap: &lekis_playback::PlaybackSnapshot) {
        let input = lekis_library::QueueStashWriteInput {
            queue: snap.queue.to_vec(),
            current_index: snap.queue_index.unwrap_or(0),
            position_ms: snap.position_ms,
            shuffle: snap.shuffle,
            repeat: snap.repeat,
            now_ms: now_ms(),
        };
        let library = self.library.clone();
        let task = self.runtime_handle.spawn(async move {
            if let Err(e) = library.update_queue_stash_state(stash_id, input).await {
                tracing::debug!(
                    target: "core::queue_stash",
                    stash_id,
                    error = %e.message,
                    "flush detached queue stash failed"
                );
            }
        });
        if let Ok(mut pending) = self.pending_stash_flushes.lock() {
            pending.retain(|h| !h.is_finished());
            pending.push(task);
        }
    }

    /// 仅当当前活跃暂存绑定精确匹配 `snap` 时回写其书签（顺带将 `applied` 晋升为 `true`），
    /// 绝不清空不匹配的在途暂存绑定，也不在条件命令（如 `AutoContinueQueue`）尚未被引擎接纳前
    /// 提前解绑；引擎接纳 `AutoContinueQueue` 时会分配新 `queue_session_id`，原绑定将自动解绑。
    pub(crate) fn flush_matching_active_stash(&self, snap: &lekis_playback::PlaybackSnapshot) {
        let Some(stash_id) = ({
            let mut binding = self.active_stash.lock().unwrap_or_else(|e| e.into_inner());
            if binding.matches(snap) {
                binding.applied = true;
                binding.id
            } else {
                None
            }
        }) else {
            return;
        };
        self.spawn_stash_flush(stash_id, snap);
    }

    /// 在整队替换为新曲目之前，解除当前活跃暂存绑定并把替换前的精确书签异步回写到旧暂存行，
    /// 保证在曲库中点播新专辑/歌曲绝不会覆盖用户已保存的队列暂存。
    pub(crate) fn detach_active_stash_and_flush(&self) {
        // 先采快照再原子取出 `(id, queue_session_id)`：
        // - 若并发 `SetQueue` 先解绑并发布了新队列，这里会拿到 `None` 而不会误写；
        // - 若并发 `RestoreQueue` 先把绑定切到了新暂存并分配了新 `queue_session_id`，
        //   旧快照的 `queue_session_id != prev.queue_session_id` 会拦截跨暂存误写；
        // - 空快照永远被 `prev.matches(&snap)` 拦截，绝不会把 `[]` 写进任何暂存。
        let snap = self.engine.snapshot();
        let prev = self.take_active_stash();
        if !prev.matches(&snap) {
            return;
        }
        let Some(prev_id) = prev.id else {
            return;
        };
        self.spawn_stash_flush(prev_id, &snap);
    }

    /// 等待此前由同步 `SetQueue` 路径派发的旧暂存书签回写全部落盘。
    pub(crate) async fn drain_pending_stash_flushes(&self) {
        let handles = match self.pending_stash_flushes.lock() {
            Ok(mut pending) => std::mem::take(&mut *pending),
            Err(_) => Vec::new(),
        };
        for handle in handles {
            let _ = handle.await;
        }
    }

    /// 先保存并解绑旧暂存书签，再用全新曲目列表替换播放引擎队列。
    pub(crate) fn replace_queue(&self, tracks: Vec<TrackId>, start: usize) -> Result<()> {
        self.detach_active_stash_and_flush();
        self.engine
            .send(lekis_playback::EngineCommand::SetQueue { tracks, start })
    }

    pub(crate) fn vfs_get(&self, source_id: SourceId) -> Option<Arc<dyn lekis_vfs::Vfs>> {
        self.vfs.lock().ok()?.get(&source_id)?.1.clone()
    }

    pub(crate) fn vfs_epoch(&self, source_id: SourceId) -> u64 {
        self.vfs
            .lock()
            .ok()
            .and_then(|map| map.get(&source_id).map(|(epoch, _)| *epoch))
            .unwrap_or(0)
    }

    pub(crate) fn vfs_bump_and_clear(&self, source_id: SourceId) -> u64 {
        if let Ok(mut map) = self.vfs.lock() {
            let entry = map.entry(source_id).or_insert((0, None));
            entry.0 = entry.0.wrapping_add(1);
            entry.1 = None;
            return entry.0;
        }
        0
    }

    /// 仅当 `source_id` 的当前 epoch 仍等于 `expected_epoch` 时安装 `vfs`；
    /// 否则返回 `None`，防止过期异步打开覆盖新配置/新凭据或复活已删除音源。
    pub(crate) fn vfs_put_for_epoch(
        &self,
        source_id: SourceId,
        expected_epoch: u64,
        vfs: Arc<dyn lekis_vfs::Vfs>,
        overwrite: bool,
    ) -> Option<Arc<dyn lekis_vfs::Vfs>> {
        if let Ok(mut map) = self.vfs.lock() {
            let entry = map.entry(source_id).or_insert((0, None));
            if entry.0 != expected_epoch {
                return None;
            }
            if overwrite || entry.1.is_none() {
                entry.1 = Some(vfs);
            }
            return entry.1.clone();
        }
        None
    }

    /// 按源配置打开 VFS；密码按 `credential_ref` 从平台钥匙串读（没有引用时退回地址里的密码）。
    pub(crate) fn open_vfs(&self, source: &SourceConfig) -> Result<Arc<dyn lekis_vfs::Vfs>> {
        let password = source
            .credential_ref
            .as_deref()
            .filter(|r| !r.is_empty())
            .and_then(|r| self.platform.credentials.get(r));
        lekis_vfs::open(source, password)
    }

    /// 源配置或凭据变了：丢掉所有按旧配置构造的客户端与文件监听，下次用到时重建。
    pub(crate) fn forget_source(&self, source_id: SourceId) {
        let cancelled_active = if let Ok(mut map) = self.scan_cancels.lock() {
            if let Some(handle) = map.remove(&source_id) {
                handle.cancel();
                true
            } else {
                false
            }
        } else {
            false
        };
        if cancelled_active {
            self.events.emit(CoreEvent::ScanFailed {
                source_id,
                code: ErrorCode::Cancelled,
                detail: "source updated or removed".to_string(),
            });
        }
        if let Ok(mut map) = self.watchers.lock() {
            if let Some((_guard, task)) = map.remove(&source_id) {
                task.abort();
            }
        }
        self.vfs_provider.evict(source_id);
        if let Ok(mut map) = self.servers.lock() {
            map.remove(&source_id);
        }
        self.resolver.forget(source_id);
    }

    /// 按最新网络环境与 `pause_on_metered` 偏好同步后台缓存节流状态。
    pub(crate) fn refresh_background_throttle(&self) {
        let pause_on_metered = self
            .pause_on_metered
            .load(std::sync::atomic::Ordering::Acquire);
        let throttled = self
            .network_env
            .read()
            .map(|env| env.should_throttle_background(pause_on_metered))
            .unwrap_or(false);
        self.resolver.set_background_throttled(throttled);
    }

    /// 文件系统源：预先登记 VFS（不发网络请求），并为本地源启动实时文件监听（LIB-04）。
    ///
    /// 若该音源已被 `CoreVfsProvider` 按需懒打开，保留既有实例不覆盖，避免后台启动预热
    /// 与并发重连（`reopen_if_stale`）竞态覆写正在使用的 VFS 连接。
    pub(crate) fn register_vfs(&self, source: &SourceConfig) {
        let Some(id) = source.id else { return };
        if !source.kind.is_filesystem() || !source.enabled {
            return;
        }
        let epoch = self.vfs_epoch(id);
        let vfs = if let Some(existing) = self.vfs_get(id) {
            existing
        } else {
            match self.open_vfs(source) {
                Ok(opened) => match self.vfs_put_for_epoch(id, epoch, opened, false) {
                    Some(installed) => installed,
                    None => return,
                },
                Err(e) => {
                    tracing::debug!(target: "core", %id, code = %e.code.as_str(), "cannot pre-open source");
                    return;
                }
            }
        };
        if source.kind == SourceKind::Local
            && crate::source_browse::scan_mode(source)
                != crate::source_browse::SourceScanMode::Manual
        {
            self.start_local_watcher(id, source, vfs);
        }
    }

    /// 记录一次后台扫描失败：持久化到音源上，并推 `ScanFailed` 事件。
    pub(crate) async fn scan_failed(&self, source_id: SourceId, error: &LekisError) {
        tracing::warn!(target: "core", %source_id, error = %error, "scan failed");
        if let Err(e) = self.library.mark_scan_failed(source_id, error).await {
            tracing::warn!(target: "core", %source_id, error = %e, "cannot persist scan failure");
        }
        self.events.emit(CoreEvent::ScanFailed {
            source_id,
            code: error.code,
            detail: error.message.clone(),
        });
        self.events.emit(CoreEvent::LibraryChanged {
            scope: LibraryScope::Sources,
        });
    }
}

impl Services {
    pub(crate) fn emit_library_changed(&self) {
        self.events.emit(CoreEvent::LibraryChanged {
            scope: LibraryScope::Catalog,
        });
    }
}

/// 在核心 tokio 运行时上执行异步任务并等待结果。
pub(crate) async fn run_on<F, T>(handle: &Handle, fut: F) -> Result<T>
where
    F: Future<Output = Result<T>> + Send + 'static,
    T: Send + 'static,
{
    handle
        .spawn(fut)
        .await
        .map_err(|e| LekisError::internal(format!("core task failed: {e}")))?
}

/// 把一条 `SyncOp` 序列化成写进 outbox 的 JSON 文本。
pub(crate) fn op_json(op: &lekis_sync::SyncOp) -> Result<String> {
    serde_json::to_string(op).map_err(|e| LekisError::internal(format!("serialize sync op: {e}")))
}

pub(crate) fn build_services(
    config: CoreConfig,
    platform: PlatformServices,
    handle: &Handle,
) -> Result<Arc<Services>> {
    logs::init();
    std::fs::create_dir_all(&config.data_dir)?;
    std::fs::create_dir_all(&config.cache_dir)?;
    // SFTP 首次连接学到的主机密钥记在这里（TOFU），之后必须一致。
    lekis_vfs::sftp::set_known_hosts_path(config.data_dir.join("ssh_known_hosts"));
    // 本地标签写回备份统一存放到应用缓存目录，不污染用户音乐目录。
    lekis_library::Library::set_tag_backup_dir(config.cache_dir.join("tag-backups"));
    let device_id = config::load_or_create_device_id(&config.data_dir)?;
    tracing::info!(target: "core", %device_id, platform = ?config.platform, "starting lekis core");

    let library = Library::open(&config.data_dir.join("library.sqlite"))?;
    let scanner = Scanner::new(library.clone(), Arc::new(LoftyTagReader));
    let events = EventBus::default();
    let health = Arc::new(SourceHealth::new());
    let clock = std::sync::Mutex::new(lekis_sync::HlcClock::new(device_id.0.clone()));
    let enrich = Arc::new(enrich::EnrichPipeline::new_with_credentials(
        &config,
        platform.credentials.clone(),
    ));

    // 记录调用方是否已处于 tokio 运行时内（必须在 `handle.enter()` 之前检测）。
    let caller_in_tokio = tokio::runtime::Handle::try_current().is_ok();
    let (settings_ready_tx, settings_ready_rx) = tokio::sync::watch::channel(false);
    let (startup_vfs_tx, startup_vfs_rx) = tokio::sync::watch::channel(false);

    // 播放引擎和后台任务都要在运行时上下文里创建。
    let _guard = handle.enter();
    let (resolve_tx, resolve_rx) = tokio::sync::mpsc::channel(16);
    let (invalidate_tx, invalidate_rx) = tokio::sync::mpsc::channel(16);
    let eq = Arc::new(EqControl::default());
    let crossfade = Arc::new(CrossfadeControl::default());
    let vfs_provider = Arc::new(CoreVfsProvider::new());
    let vfs_provider_dyn: Arc<dyn lekis_playback::VfsProvider> = vfs_provider.clone();
    let connect = connect::ConnectHub::new(&config.data_dir, platform.credentials.clone());
    let engine = PlaybackEngine::spawn_with_controls_tap_cache_and_vfs(
        resolve_tx,
        eq.clone(),
        crossfade.clone(),
        Some(connect.spatial_tap()),
        Some(invalidate_tx),
        vfs_provider_dyn.clone(),
    );
    plugins::PluginManager::recover_interrupted_installs(&config.data_dir)?;
    let plugins = Arc::new(
        plugins::PluginManager::new(&config.data_dir, library.clone())
            .with_credentials(platform.credentials.clone())
            .with_artwork_cache(&config.cache_dir)
            .with_artwork_events(events.clone()),
    );
    let stream_cache = Arc::new(
        stream_cache::StreamCacheManager::new(library.clone(), &config.cache_dir)
            .with_vfs_provider(vfs_provider_dyn.clone()),
    );
    let resolver = Arc::new(
        resolver::Resolver::new(
            library.clone(),
            health.clone(),
            platform.credentials.clone(),
        )
        .with_vfs_provider(vfs_provider_dyn)
        .with_plugins(plugins.clone())
        .with_stream_cache(stream_cache.clone())
        .with_events(events.clone()),
    );
    // 门控 resolver：确保首次解析曲目之前 ReplayGain / 流缓存 / 播放速度等核心播放设置已加载完毕。
    handle.spawn({
        let resolver = resolver.clone();
        let mut ready = settings_ready_rx.clone();
        async move {
            let _ = ready.wait_for(|&ok| ok).await;
            resolver.run(resolve_rx).await;
        }
    });
    handle.spawn(resolver.clone().run_cache_invalidator(invalidate_rx));
    handle.spawn(events::forward_playback(engine.subscribe(), events.clone()));
    handle.spawn(events::forward_skipped_tracks(
        engine.subscribe_skips(),
        library.clone(),
        events.clone(),
    ));
    let scrobbler = Arc::new(scrobble::Scrobbler::new(
        library.clone(),
        platform.credentials.clone(),
        &config.data_dir,
    ));
    let radio = radio::RadioBrowser::new()?;
    let podcast = podcast::PodcastClient::new()?;
    let cast = cast::CastHub::new();

    let services = Arc::new(Services {
        config,
        device_id,
        library,
        scanner,
        engine,
        alternate_preview: Default::default(),
        events,
        platform,
        health,
        servers: std::sync::Mutex::new(std::collections::HashMap::new()),
        clock,
        enrich,
        enrich_cancel: Arc::new(std::sync::atomic::AtomicBool::new(false)),
        enrich_accept_lock: Arc::new(tokio::sync::Mutex::new(())),
        lyrics_lookup: lyrics_lookup::LyricsLookup::default(),
        vfs: std::sync::Mutex::new(std::collections::HashMap::new()),
        vfs_provider: vfs_provider.clone(),
        resolver,
        scrobble: scrobbler,
        radio,
        podcast,
        downloads: std::sync::Mutex::new(std::collections::HashMap::new()),
        scan_cancels: Arc::new(std::sync::Mutex::new(std::collections::HashMap::new())),
        stream_cache,
        plugins,
        eq,
        crossfade,
        connect,
        cast,
        watchers: std::sync::Mutex::new(std::collections::HashMap::new()),
        network_env: std::sync::RwLock::new(crate::platform::NetworkEnvironment::default()),
        pause_on_metered: std::sync::atomic::AtomicBool::new(true),
        playback_speed_bits: std::sync::atomic::AtomicU32::new(1.0f32.to_bits()),
        skip_silence: std::sync::atomic::AtomicBool::new(false),
        crossfeed_enabled: std::sync::atomic::AtomicBool::new(false),
        crossfeed_preset: std::sync::Mutex::new("default".into()),
        autoplay_enabled: std::sync::atomic::AtomicBool::new(false),
        autoplay_notify: Arc::new(tokio::sync::Notify::new()),
        eq_overridden: std::sync::atomic::AtomicBool::new(false),
        hymt_server: Arc::new(lekis_enrich::HyMtServerManager::new()),
        hymt_downloads: Arc::default(),
        self_weak: std::sync::OnceLock::new(),
        smart_shuffle_gen: std::sync::atomic::AtomicU64::new(0),
        runtime_handle: handle.clone(),
        active_stash: std::sync::Mutex::new(ActiveStashBinding::default()),
        stash_op_lock: tokio::sync::Mutex::new(()),
        last_unsaved_queue: std::sync::Mutex::new(None),
        pending_stash_flushes: std::sync::Mutex::new(Vec::new()),
        playback_settings_ready: settings_ready_rx,
        startup_vfs_ready: startup_vfs_rx,
        sidecar_dir_locks: sidecars::DirMetaLocks::default(),
        sidecar_backfill_running: std::sync::atomic::AtomicBool::new(false),
    });
    let _ = services.self_weak.set(Arc::downgrade(&services));
    vfs_provider.bind(Arc::downgrade(&services));

    // 启动期核心播放设置加载：若调用方不在 tokio 上下文中（如生产 `LekisCore::new`）则同步加载完毕
    // 再返回；若在异步运行时内（如测试 / FRB 异步初始化）则立即派发并通过 `playback_settings_ready`
    // 严格门控首次曲目解析与 `restore_playback_state`，消除设置竞态。
    let load_core_settings = {
        let s = services.clone();
        async move {
            for key in [
                settings::GAPLESS,
                settings::AUTO_SKIP_UNPLAYABLE,
                settings::REPLAYGAIN,
                settings::EQ_BANDS,
                settings::EQ_PREAMP,
                settings::EQ_ENABLED,
                crate::equalizer::SETTING_PEQ,
                settings::CROSSFADE_SMART_SILENCE,
                settings::CROSSFADE_MS,
                settings::STREAM_CACHE_LIMIT_MB,
                settings::PLAYBACK_SPEED,
                settings::SKIP_SILENCE,
                settings::PITCH_SEMITONES,
                settings::CROSSFEED_PRESET,
                settings::CROSSFEED_ENABLED,
                settings::BALANCE,
                settings::DOP_ENABLED,
                settings::AUTOPLAY_ENABLED,
                settings::HOME_SSIDS,
                settings::MOBILE_STREAM_QUALITY,
                settings::PAUSE_ON_METERED,
            ] {
                if matches!(
                    key,
                    settings::EQ_BANDS
                        | settings::EQ_PREAMP
                        | settings::EQ_ENABLED
                        | crate::equalizer::SETTING_PEQ
                ) && s.eq_overridden.load(std::sync::atomic::Ordering::Acquire)
                {
                    continue;
                }
                if let Some(value) = s.library.get_setting(key).await.ok().flatten() {
                    s.apply_setting(key, Some(value.as_str()));
                }
            }
            // 先恢复输出设备与输出模式，再按恢复后的设备加载专属 EQ 配置，避免启动时落回默认 EQ。
            let saved_device_id = s
                .library
                .get_setting(settings::OUTPUT_DEVICE)
                .await
                .ok()
                .flatten()
                .map(|v| v.trim().to_string())
                .filter(|v| !v.is_empty());
            let saved_device_name = s
                .library
                .get_setting(settings::OUTPUT_DEVICE_NAME)
                .await
                .ok()
                .flatten()
                .map(|v| v.trim().to_string())
                .filter(|v| !v.is_empty());
            let mode_raw = s
                .library
                .get_setting(settings::OUTPUT_MODE)
                .await
                .ok()
                .flatten();
            let want_exclusive = mode_raw
                .as_deref()
                .is_some_and(|v| v.trim().eq_ignore_ascii_case("exclusive"));
            let devices = lekis_playback::list_output_devices().unwrap_or_default();
            let (restored_device, allow_exclusive) = settings_apply::resolve_startup_output_target(
                saved_device_id.as_deref(),
                saved_device_name.as_deref(),
                want_exclusive,
                &devices,
            );
            if let Some(ref dev) = restored_device {
                s.apply_setting(settings::OUTPUT_DEVICE, Some(dev.as_str()));
            }
            if mode_raw.is_some() {
                let mode_str = if allow_exclusive {
                    "exclusive"
                } else {
                    "shared"
                };
                s.apply_setting(settings::OUTPUT_MODE, Some(mode_str));
            }
            // 若用户为恢复后的输出设备（或系统默认输出）保存了专属 EQ 配置，且启动期间外部尚未改写 EQ，则直接应用。
            if !s.eq_overridden.load(std::sync::atomic::Ordering::Acquire) {
                let _ = crate::services::playback::apply_eq_for_device_inner(
                    &s,
                    restored_device.as_deref(),
                )
                .await;
            }
            let _ = settings_ready_tx.send(true);
        }
    };
    drop(_guard);
    if !caller_in_tokio {
        handle.block_on(load_core_settings);
    } else {
        handle.spawn(load_core_settings);
    }

    // 其余低优先级启动维护任务仍在后台运行，不阻塞首帧。
    {
        let s = services.clone();
        handle.spawn(async move {
            // 上报设置 / 凭据 / 待补报队列在后台读入，不阻塞启动。
            s.scrobble.load().await;
            match s.library.list_sources().await {
                Ok(sources) => {
                    for src in &sources {
                        if !src.kind.is_filesystem() || !src.enabled {
                            continue;
                        }
                        let Some(id) = src.id else { continue };
                        // 经由 `CoreVfsProvider` 按音源单飞预热，避免绕过单飞门控与并发播放/重连竞态。
                        if let Ok(vfs) = s.vfs_provider.get_vfs(id).await {
                            if let Ok(latest) = s.library.get_source(id).await {
                                if latest.enabled
                                    && latest.kind == SourceKind::Local
                                    && crate::source_browse::scan_mode(&latest)
                                        != crate::source_browse::SourceScanMode::Manual
                                {
                                    s.start_local_watcher(id, &latest, vfs);
                                }
                            }
                        }
                    }
                }
                Err(e) => {
                    tracing::warn!(target: "core", error = %e, "cannot list sources at startup")
                }
            }
            let _ = startup_vfs_tx.send(true);
            // OFF-04：上次进程中断留下的 downloading 行改回 queued；不自动继续。
            offline::recover(s.clone()).await;
            // 旧版本只把封面 / 歌词放在缓存里；新版本第一次启动时后台写回源目录。
            if let Err(error) = sidecars::backfill_if_needed(&s).await {
                tracing::debug!(
                    target: "core::sidecars",
                    code = %error.code.as_str(),
                    "sidecar backfill skipped"
                );
            }
        });
    }

    // DIS-07：播放监听 + 后台补报。都只读快照 / 队列，不阻塞播放。
    handle.spawn(services.scrobble.clone().run_worker());
    handle.spawn(scrobble::track_playback(
        services.engine.subscribe(),
        services.scrobble.clone(),
        services.library.clone(),
    ));
    // Autoplay / 无限电台（`playback.autoplay_enabled = true` 时在队列临近末尾自动追加推荐曲目）。
    handle.spawn(autoplay_watcher(services.clone()));
    // 队列播完自动漫游续播（`playback.auto_continue = true` 时生效）。
    handle.spawn(auto_continue_watcher(services.clone()));
    // 快速入库曲目（时长为 0 的文件名兜底行）在首次起播时后台按需补读真实标签。
    handle.spawn(lazy_tag_hydrator(services.clone()));

    Ok(services)
}
