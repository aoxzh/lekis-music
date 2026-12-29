//! 音源、凭据、扫描与统一曲源服务（共享基础设施层）。

use crate::{
    discovery, remote_scan, resolver,
    runtime::{run_on, Services},
    selection::{NetworkContext, Reachability},
    source_browse::{
        is_fast_scan, merge_selected_options, normalize_path_strings, parse_scan_scope,
        write_scan_scope_options, SourceListing, SourceScanMode,
    },
    unified, LekisCore,
};
use lekis_library::SourceInfo;
use lekis_scanner::{ScanOptions, ScanScope};
use lekis_types::*;
use lekis_vfs::{ShareInfo, VfsPath};
use std::future::Future;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;
use tokio::runtime::Handle;

/// `test_source` 的整体超时。
const TEST_SOURCE_TIMEOUT: std::time::Duration = std::time::Duration::from_secs(20);

/// 统一资料库里一首歌对应的某个可播放来源（含当前选源状态，SRC-13/SRC-14）。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct TrackSourceInfo {
    /// 所属音源 ID。
    pub source_id: SourceId,
    /// 音源名称。
    pub source_name: String,
    /// 音源类型。
    pub source_kind: SourceKind,
    /// 文件系统类音源的文件 ID；服务器源为 `None`。
    pub file_id: Option<i64>,
    /// 源内相对路径（服务器源为空串）。
    pub path: String,
    /// 服务器源的曲目 ID（文件系统源为 `None`）。
    pub external_id: Option<String>,
    /// 文件大小（字节；未知或服务器源为 0）。
    pub size_bytes: u64,
    /// 音质徽章（如 `FLAC 24/96`）。
    pub format: Option<String>,
    /// 音质分（越大越好）。
    pub quality_score: i64,
    /// 最近探测的可达性（`None` = 尚未探测）。
    pub reachable: Option<bool>,
    /// 按当前网络环境与可达性，现在点击播放是否会优先选中这一份。
    pub preferred: bool,
}

/// 音源、凭据、VFS 浏览、扫描与统一曲源领域服务。
#[derive(Clone)]
pub struct SourceService {
    handle: Handle,
    services: Arc<Services>,
}

impl SourceService {
    pub(crate) fn new(handle: Handle, services: Arc<Services>) -> Self {
        Self { handle, services }
    }

    async fn run<F, T>(&self, fut: F) -> Result<T>
    where
        F: Future<Output = Result<T>> + Send + 'static,
        T: Send + 'static,
    {
        run_on(&self.handle, fut).await
    }

    /// 添加音源。
    pub async fn add_source(&self, mut config: SourceConfig) -> Result<SourceId> {
        let s = self.services.clone();
        self.run(async move {
            if config.addresses.is_empty() {
                return Err(LekisError::invalid("source must have at least one address"));
            }
            reject_inline_secrets(&config)?;
            if let Some(root) = config.effective_local_root().map(str::to_string) {
                config.root_path = root;
            }
            let mut stored = config.clone();
            let id = s.library.add_source(config).await?;
            stored.id = Some(id);
            s.register_vfs(&stored);
            s.events.emit(CoreEvent::LibraryChanged {
                scope: LibraryScope::Sources,
            });
            Ok(id)
        })
        .await
    }

    /// 修改音源（`config.id` 必须有值）。旧的连接 / 客户端会被丢掉，下次按新配置重建。
    pub async fn update_source(&self, mut config: SourceConfig) -> Result<()> {
        let s = self.services.clone();
        self.run(async move {
            let id = config
                .id
                .ok_or_else(|| LekisError::invalid("update_source needs a source id"))?;
            if config.addresses.is_empty() {
                return Err(LekisError::invalid("source must have at least one address"));
            }
            reject_inline_secrets(&config)?;
            if let Some(root) = config.effective_local_root().map(str::to_string) {
                config.root_path = root;
            }
            s.library.update_source(config.clone()).await?;
            s.forget_source(id);
            s.register_vfs(&config);
            s.events.emit(CoreEvent::LibraryChanged {
                scope: LibraryScope::Sources,
            });
            Ok(())
        })
        .await
    }

    /// 删除音源以及它的曲目、索引行。不会删除钥匙串里的凭据（多个源可能共用一个引用），
    /// 需要时 UI 再调 [`Self::delete_credential`]。
    pub async fn remove_source(&self, source_id: SourceId) -> Result<()> {
        let s = self.services.clone();
        self.run(async move {
            // 在级联删除 DB 行之前，先收集归属该音源的离线缓存与流媒体缓存文件并取消进行中的下载，
            // 避免删除音源后在磁盘留下永久孤立文件。
            let offline_rows: Vec<_> = s
                .library
                .offline_downloads()
                .await
                .unwrap_or_default()
                .into_iter()
                .filter(|row| row.source_id == source_id)
                .collect();
            let stream_rows = s
                .library
                .stream_cache_for_source(source_id)
                .await
                .unwrap_or_default();
            if let Ok(map) = s.downloads.lock() {
                for row in &offline_rows {
                    if let Some(flag) = map.get(&row.track_id) {
                        flag.store(true, Ordering::Relaxed);
                    }
                }
            }

            s.library.remove_source(source_id).await?;
            s.forget_source(source_id);
            s.health.record(source_id, Reachability::Unknown);

            for row in offline_rows {
                let _ = tokio::fs::remove_file(&row.cache_path).await;
            }
            for row in stream_rows {
                let _ = tokio::fs::remove_file(&row.cache_path).await;
            }

            s.events.emit(CoreEvent::LibraryChanged {
                scope: LibraryScope::Sources,
            });
            s.events.emit(CoreEvent::LibraryChanged {
                scope: LibraryScope::Catalog,
            });
            Ok(())
        })
        .await
    }

    /// 试连一个音源（不保存）：文件系统源列根目录，服务器源 ping 并取一首曲目。
    ///
    /// 密码 / token 走 `credential_ref`：还没保存的源也可以先 [`Self::set_credential`] 再测试。
    pub async fn test_source(&self, config: SourceConfig) -> Result<()> {
        let s = self.services.clone();
        self.run(async move {
            if config.addresses.is_empty() {
                return Err(LekisError::invalid("source must have at least one address"));
            }
            let probe = async {
                if config.kind.is_filesystem() {
                    let vfs = s.open_vfs(&config)?;
                    vfs.list_dir(&lekis_vfs::VfsPath::root()).await.map(|_| ())
                } else {
                    let server = resolver::build_server(&config, s.platform.credentials.as_ref())?;
                    server.ping().await?;
                    server.list_tracks(0, 1, None).await.map(|_| ())
                }
            };
            tokio::time::timeout(TEST_SOURCE_TIMEOUT, probe)
                .await
                .map_err(|_| LekisError::new(ErrorCode::Network, "source test timed out"))?
        })
        .await
    }

    /// 列出一个**未保存**音源配置里某个目录下的子文件夹（「添加音源」时选子目录用）。
    ///
    /// `path` 相对于配置的根目录（SMB 是共享根，NFS 是导出根，WebDAV 是 URL，
    /// SFTP 是地址里的路径），`/` 分隔，空串是根。不包含 `..`。密码按
    /// `credential_ref` 读取，和 [`test_source`](Self::test_source) 一样。
    pub async fn browse_source(&self, config: SourceConfig, path: String) -> Result<SourceListing> {
        let s = self.services.clone();
        self.run(async move {
            if !config.kind.is_filesystem() || config.kind == SourceKind::Local {
                return Err(LekisError::new(
                    ErrorCode::Unsupported,
                    "only network filesystem sources can be browsed",
                ));
            }
            let dir = lekis_vfs::VfsPath::parse(&path)
                .ok_or_else(|| LekisError::invalid("browse path must not contain .."))?;
            let probe = async {
                let vfs = s.open_vfs(&config)?;
                vfs.list_dir(&dir).await
            };
            let entries = tokio::time::timeout(TEST_SOURCE_TIMEOUT, probe)
                .await
                .map_err(|_| LekisError::new(ErrorCode::Network, "browse timed out"))??;
            Ok(SourceListing::from_entries(entries))
        })
        .await
    }

    /// 列出**已保存**文件系统音源（WebDAV / SMB / NFS / SFTP / 本地）里某个目录下的子文件夹与音频文件，
    /// 复用已缓存的 VFS 连接，并标注哪些文件 / 子文件夹已入库。
    pub async fn browse_saved_source(
        &self,
        source_id: SourceId,
        path: String,
    ) -> Result<SourceListing> {
        let s = self.services.clone();
        self.run(async move {
            let source = s.library.get_source(source_id).await?;
            if !source.kind.is_filesystem() {
                return Err(LekisError::new(
                    ErrorCode::Unsupported,
                    "only filesystem sources can be browsed",
                ));
            }
            let dir = VfsPath::parse(&path)
                .ok_or_else(|| LekisError::invalid("browse path must not contain .."))?;
            let vfs = match s.vfs_get(source_id) {
                Some(v) => v,
                None => {
                    let v = s.open_vfs(&source)?;
                    s.vfs_put(source_id, v.clone());
                    v
                }
            };
            let entries = tokio::time::timeout(TEST_SOURCE_TIMEOUT, vfs.list_dir(&dir))
                .await
                .map_err(|_| LekisError::new(ErrorCode::Network, "browse timed out"))??;
            let (imported_files, imported_folders) = s
                .library
                .imported_in_dir(source_id, dir.as_str())
                .await
                .unwrap_or_default();
            Ok(SourceListing::from_entries_with_imported(
                entries,
                &imported_files,
                &imported_folders,
            ))
        })
        .await
    }

    /// 停止一个正在进行中的音源扫描。若当前确实在扫描返回 `true`。
    pub fn cancel_scan(&self, source_id: SourceId) -> bool {
        if let Ok(map) = self.services.scan_cancels.lock() {
            if let Some(flag) = map.get(&source_id) {
                flag.store(true, Ordering::Relaxed);
                return true;
            }
        }
        false
    }

    /// 更新文件系统音源的扫描策略与范围（全量 / 自选文件夹与单曲 / 仅手动浏览 + 快速入库开关），
    /// 可选择保存后是否立即触发扫描。
    pub async fn update_source_scan_scope(
        &self,
        source_id: SourceId,
        scan_mode: String,
        folders: Vec<String>,
        files: Vec<String>,
        fast_scan: bool,
        start_scan_now: bool,
    ) -> Result<()> {
        let s = self.services.clone();
        self.run(async move {
            let mut source = s.library.get_source(source_id).await?;
            if !source.kind.is_filesystem() {
                return Err(LekisError::unsupported(
                    "only filesystem sources support scan scope selection",
                ));
            }
            let mode = SourceScanMode::parse(Some(&scan_mode));
            write_scan_scope_options(&mut source.options, mode, &folders, &files, fast_scan);
            s.library.update_source(source).await?;
            s.events.emit(CoreEvent::LibraryChanged {
                scope: LibraryScope::Sources,
            });
            Ok(())
        })
        .await?;
        if start_scan_now {
            self.start_scan(source_id).await?;
        }
        Ok(())
    }

    /// 从远端文件浏览器增量导入选中的文件夹与单曲到资料库：
    /// 仅扫描本次新勾选的路径并合并进音源的自选范围，不影响已入库曲目。
    pub async fn import_source_items(
        &self,
        source_id: SourceId,
        folders: Vec<String>,
        files: Vec<String>,
    ) -> Result<()> {
        let norm_folders = normalize_path_strings(&folders);
        let norm_files: Vec<String> = normalize_path_strings(&files)
            .into_iter()
            .filter(|p| !p.is_empty())
            .collect();
        if norm_folders.is_empty() && norm_files.is_empty() {
            return Err(LekisError::invalid("请至少选择一个文件夹或音乐文件"));
        }
        let s = self.services.clone();
        let source = self
            .run({
                let s = s.clone();
                let norm_folders = norm_folders.clone();
                let norm_files = norm_files.clone();
                async move {
                    let mut source = s.library.get_source(source_id).await?;
                    if !source.kind.is_filesystem() {
                        return Err(LekisError::unsupported(
                            "only filesystem sources support selective import",
                        ));
                    }
                    merge_selected_options(&mut source.options, &norm_folders, &norm_files);
                    s.library.update_source(source.clone()).await?;
                    s.events.emit(CoreEvent::LibraryChanged {
                        scope: LibraryScope::Sources,
                    });
                    Ok(source)
                }
            })
            .await?;

        let scope = ScanScope::Selected {
            folders: norm_folders
                .iter()
                .filter_map(|p| VfsPath::parse(p))
                .collect(),
            files: norm_files
                .iter()
                .filter_map(|p| VfsPath::parse(p))
                .collect(),
        };
        self.spawn_filesystem_scan(source, scope, true).await
    }

    /// 列出服务器上的 SMB 共享 / NFS 导出（只用配置第一个地址的主机部分）。
    pub async fn list_shares(&self, config: SourceConfig) -> Result<Vec<ShareInfo>> {
        let s = self.services.clone();
        self.run(async move {
            let password = config
                .credential_ref
                .as_deref()
                .filter(|r| !r.is_empty())
                .and_then(|r| s.platform.credentials.get(r));
            tokio::time::timeout(
                TEST_SOURCE_TIMEOUT,
                lekis_vfs::list_shares(&config, password),
            )
            .await
            .map_err(|_| LekisError::new(ErrorCode::Network, "listing shares timed out"))?
        })
        .await
    }

    /// 局域网自动发现 SMB / WebDAV / DLNA 服务（一次性，`timeout` 后返回）。
    ///
    /// Android 上调用方要先拿到 `MulticastLock`，否则收不到 mDNS 应答。
    pub async fn discover_lan(
        &self,
        timeout: std::time::Duration,
    ) -> Vec<discovery::DiscoveredService> {
        self.run(async move { Ok(discovery::discover(timeout).await) })
            .await
            .unwrap_or_default()
    }

    /// 音源列表，带每个源最近一次扫描的时间和失败信息。
    pub async fn list_source_infos(&self) -> Result<Vec<SourceInfo>> {
        self.migrate_embedded_credentials().await;
        let s = self.services.clone();
        self.run(async move { s.library.list_source_infos().await })
            .await
    }

    /// 按引用保存一个密码 / token（`SourceConfig.credential_ref` 指向它）。
    ///
    /// 用到这个引用的源会丢掉旧连接，下次访问时用新密码重连。
    pub async fn set_credential(&self, credential_ref: String, secret: String) -> Result<()> {
        if credential_ref.trim().is_empty() {
            return Err(LekisError::invalid("credential_ref must not be empty"));
        }
        let s = self.services.clone();
        self.run(async move {
            s.platform.credentials.set(&credential_ref, &secret)?;
            forget_sources_using(&s, &credential_ref).await;
            Ok(())
        })
        .await
    }

    /// 删除一个凭据。
    pub async fn delete_credential(&self, credential_ref: String) -> Result<()> {
        let s = self.services.clone();
        self.run(async move {
            s.platform.credentials.delete(&credential_ref)?;
            forget_sources_using(&s, &credential_ref).await;
            Ok(())
        })
        .await
    }

    /// 某个引用当前有没有保存密码（UI 显示"已保存"用；不返回密码本身）。
    pub fn has_credential(&self, credential_ref: &str) -> bool {
        self.services
            .platform
            .credentials
            .get(credential_ref)
            .is_some()
    }

    /// 列出音源。
    pub async fn list_sources(&self) -> Result<Vec<SourceConfig>> {
        self.migrate_embedded_credentials().await;
        let s = self.services.clone();
        self.run(async move { s.library.list_sources().await })
            .await
    }

    /// 把旧版本直接写在地址 / options 里的密码迁到凭据库（SRC-15）。
    ///
    /// 这是尽力而为的兼容步骤：失败时只记日志，仍然返回原有列表，避免一个旧音源
    /// 让整个列表打不开。迁移成功后数据库里只剩 `credential_ref`。
    async fn migrate_embedded_credentials(&self) {
        let sources = match self.services.library.list_sources().await {
            Ok(s) => s,
            Err(e) => {
                tracing::warn!(target: "core", error = %e, "cannot inspect sources for embedded credentials");
                return;
            }
        };
        for mut config in sources {
            if config
                .credential_ref
                .as_deref()
                .is_some_and(|r| !r.trim().is_empty())
            {
                continue;
            }
            let Some(secret) = take_embedded_secret(&mut config) else {
                continue;
            };
            let Some(id) = config.id else { continue };
            let reference = format!("lekis.source.{}", id.0);
            if let Err(e) = self.services.platform.credentials.set(&reference, &secret) {
                tracing::warn!(target: "core", %id, error = %e, "cannot migrate embedded source credential");
                continue;
            }
            config.credential_ref = Some(reference.clone());
            if let Err(e) = self.services.library.update_source(config.clone()).await {
                let _ = self.services.platform.credentials.delete(&reference);
                tracing::warn!(target: "core", %id, error = %e, "cannot store migrated source credential");
                continue;
            }
            self.services.forget_source(id);
            self.services.register_vfs(&config);
            tracing::info!(target: "core", %id, "migrated embedded source credential");
        }
    }

    /// 在后台开始扫描一个音源，立即返回。进度通过 `ScanProgress` / `ScanFinished` 事件推送。
    pub async fn start_scan(&self, source_id: SourceId) -> Result<()> {
        let s = self.services.clone();
        let source = self
            .run({
                let s = s.clone();
                async move { s.library.get_source(source_id).await }
            })
            .await?;

        if !source.kind.is_filesystem() {
            // 服务器源（SRC-04~06）：没有文件和目录可遍历，直接拉曲目列表入库。
            let server = match self.server_for(&source) {
                Ok(server) => server,
                Err(e) => {
                    s.scan_failed(source_id, &e).await;
                    return Err(e);
                }
            };
            let cancel = Arc::new(AtomicBool::new(false));
            if let Ok(mut map) = s.scan_cancels.lock() {
                if let Some(prev) = map.insert(source_id, cancel.clone()) {
                    prev.store(true, Ordering::Relaxed);
                }
            }
            self.handle.spawn(async move {
                let outcome = remote_scan::sync_source_with_cancel(
                    server,
                    s.library.clone(),
                    source_id,
                    s.events.clone(),
                    Some(cancel.clone()),
                )
                .await;
                let was_active = release_scan_cancel(&s.scan_cancels, source_id, &cancel);
                match outcome {
                    Ok(total) => {
                        tracing::info!(target: "core", %source_id, total, "media server sync finished");
                        s.events.emit(CoreEvent::LibraryChanged {
                            scope: LibraryScope::Catalog,
                        });
                    }
                    Err(e) if e.code == ErrorCode::Cancelled => {
                        tracing::info!(target: "core", %source_id, "media server sync cancelled by user");
                        if was_active {
                            s.events.emit(CoreEvent::ScanFailed {
                                source_id,
                                code: ErrorCode::Cancelled,
                                detail: e.message,
                            });
                        }
                    }
                    Err(e) => {
                        if matches!(e.code, ErrorCode::Network) {
                            s.health.record(source_id, Reachability::Unreachable);
                            s.events.emit(CoreEvent::SourceReachability {
                                source_id,
                                reachable: false,
                            });
                        }
                        if was_active {
                            s.scan_failed(source_id, &e).await;
                        }
                    }
                }
            });
            return Ok(());
        }

        let scope = parse_scan_scope(&source);
        self.spawn_filesystem_scan(source, scope, false).await
    }

    async fn spawn_filesystem_scan(
        &self,
        source: SourceConfig,
        scope: ScanScope,
        additive: bool,
    ) -> Result<()> {
        let s = self.services.clone();
        let source_id = source
            .id
            .ok_or_else(|| LekisError::invalid("source missing id"))?;

        // 先打开 VFS（本地源会执行 `LocalVfs::open_or_relink`，支持移动硬盘换盘符/挂载点），
        // 再校验实际生效的根目录是否存在，避免把临时缺失目录误扫成空库，也不阻断卷重定位（SRC-01）。
        let vfs = match s.open_vfs(&source) {
            Ok(vfs) => vfs,
            Err(e) => {
                s.scan_failed(source_id, &e).await;
                return Err(e);
            }
        };
        if source.kind == SourceKind::Local {
            if let Some(address) = source.addresses.first() {
                let path = address.strip_prefix("file://").unwrap_or(address);
                if !path.contains("://") {
                    match vfs.stat(&lekis_vfs::VfsPath::root()).await {
                        Ok(meta) if meta.kind == lekis_vfs::EntryKind::Dir => {}
                        Ok(_) => {
                            let e = LekisError::new(
                                ErrorCode::NotFound,
                                format!("local source folder is missing: {path}"),
                            );
                            s.scan_failed(source_id, &e).await;
                            return Err(e);
                        }
                        Err(e) => {
                            let err = if e.code == ErrorCode::NotFound {
                                LekisError::new(
                                    ErrorCode::NotFound,
                                    format!("local source folder is missing: {path}"),
                                )
                            } else {
                                e
                            };
                            s.scan_failed(source_id, &err).await;
                            return Err(err);
                        }
                    }
                }
            }
        }
        // 播放引擎要按 Range 读这个音源里的音频文件，先登记进去。
        s.vfs_put(source_id, vfs.clone());

        let cancel = Arc::new(AtomicBool::new(false));
        if let Ok(mut map) = s.scan_cancels.lock() {
            if let Some(prev) = map.insert(source_id, cancel.clone()) {
                prev.store(true, Ordering::Relaxed);
            }
        }
        let fast_mode = is_fast_scan(&source);
        let source_kind = source.kind;
        let restrict_to_walked = additive || !matches!(scope, ScanScope::All);

        self.handle.spawn(async move {
            let events = s.events.clone();
            // 扫描器本身会在目录与标签阶段结束后发一次 `ScanFinished`；但后续还有共享索引与
            // 封面/侧车回填（会发 `ScanProgress(Artwork)`），因此在这里拦截掉中间的 `ScanFinished`，
            // 等整条扫描流水线真正全部结束（或被取消）时再统一发出终止事件，避免 UI 永久卡在扫描中。
            let progress: lekis_scanner::ProgressFn = Arc::new(move |e| {
                if !matches!(e, CoreEvent::ScanFinished { .. }) {
                    events.emit(e);
                }
            });
            // LIB-05：先看共享索引里有没有别的设备写好的扫描摘要（含 tags_blob），
            // 再合并本地库已有文件记录（即使共享只读或关闭共享索引，同设备重复扫描也走增量）。
            let mut previous = match lekis_scanner::shared_index::load_previous_scan(vfs.as_ref()).await {
                Ok(prev) => prev,
                Err(e) => {
                    tracing::warn!(target: "core", %source_id, error = %e, "shared index unreadable, falling back to local index");
                    None
                }
            };
            if previous.is_some() {
                tracing::info!(target: "core", %source_id, "reusing shared scan index");
            }
            if let Ok(local_files) = s.library.source_file_index(source_id).await {
                if !local_files.is_empty() {
                    let prev = previous.get_or_insert_with(lekis_scanner::PreviousScan::new);
                    for (path, size, mtime_ms) in local_files {
                        prev.files.entry(path).or_insert((size, mtime_ms));
                    }
                }
            }
            let incremental = previous.is_some();
            let options = ScanOptions {
                scope,
                additive,
                fast_mode,
                cancel: Some(cancel.clone()),
            };
            let outcome = s
                .scanner
                .scan_with_options(source_id, vfs.clone(), progress, previous.as_ref(), options)
                .await;
            match outcome {
                Ok(scan_result) => {
                    tracing::info!(
                        target: "core",
                        %source_id,
                        report = ?scan_result.report,
                        incremental,
                        fast_mode,
                        additive,
                        "scan finished"
                    );
                    if !cancel.load(Ordering::Relaxed) {
                        unified::run_auto_merge_if_enabled(&s).await;
                    }
                    // LIB-05：写回共享索引，供别的设备下次扫描时复用。
                    // 快速入库模式尚未读完整音频标签，不写回共享索引，避免覆盖别的设备的完整标签。
                    let write_index = !fast_mode
                        && !cancel.load(Ordering::Relaxed)
                        && s.library
                            .get_setting("scan.write_shared_index")
                            .await
                            .ok()
                            .flatten()
                            .map(|v| v != "false")
                            .unwrap_or(true);
                    if write_index {
                        match s
                            .scanner
                            .write_shared_index_with_cancel(
                                source_id,
                                vfs.clone(),
                                Some(cancel.as_ref()),
                            )
                            .await
                        {
                            Ok(n) if n > 0 => {
                                tracing::debug!(target: "core", %source_id, shards = n, "shared index written");
                            }
                            Ok(_) => {}
                            Err(e) => {
                                tracing::warn!(target: "core", %source_id, error = %e, "shared index write failed")
                            }
                        }
                    }
                    s.events.emit(CoreEvent::LibraryChanged {
                        scope: LibraryScope::Catalog,
                    });

                    // ENR-01 / 侧车复用：直接复用遍历阶段缓存的目录文件列表（消除二次 list_dir / PROPFIND），
                    // 本地磁盘回退读取内嵌封面；WebDAV 默认仅收轻量侧车图，内嵌封面留到播放时按需加载。
                    let include_embedded = source_kind == SourceKind::Local;
                    if let Err(e) = crate::sidecars::hydrate_source_after_scan(
                        s.clone(),
                        source_id,
                        source_kind,
                        vfs.clone(),
                        include_embedded,
                        fast_mode,
                        scan_result.dir_files,
                        &scan_result.incomplete_dirs,
                        restrict_to_walked,
                        Some(cancel.clone()),
                    )
                    .await
                    {
                        tracing::warn!(
                            target: "core",
                            %source_id,
                            error = %e,
                            "post-scan sidecar hydration failed"
                        );
                    }

                    let was_active = release_scan_cancel(&s.scan_cancels, source_id, &cancel);
                    if cancel.load(Ordering::Relaxed) {
                        tracing::info!(target: "core", %source_id, "scan cancelled during post-scan hydration");
                        if was_active {
                            s.events.emit(CoreEvent::ScanFailed {
                                source_id,
                                code: ErrorCode::Cancelled,
                                detail: "scan cancelled".into(),
                            });
                        }
                    } else if was_active {
                        s.events.emit(CoreEvent::ScanFinished {
                            source_id,
                            added: scan_result.report.added,
                            updated: scan_result.report.updated,
                            removed: scan_result.report.removed,
                        });
                    }
                }
                Err(e) if e.code == ErrorCode::Cancelled => {
                    let was_active = release_scan_cancel(&s.scan_cancels, source_id, &cancel);
                    tracing::info!(target: "core", %source_id, "scan cancelled by user");
                    if was_active {
                        s.events.emit(CoreEvent::ScanFailed {
                            source_id,
                            code: ErrorCode::Cancelled,
                            detail: e.message,
                        });
                    }
                    s.events.emit(CoreEvent::LibraryChanged {
                        scope: LibraryScope::Catalog,
                    });
                }
                Err(e) => {
                    let was_active = release_scan_cancel(&s.scan_cancels, source_id, &cancel);
                    if was_active {
                        s.scan_failed(source_id, &e).await;
                    }
                }
            }
        });
        Ok(())
    }

    /// 取（或构造）某个服务器源的客户端，并按可达性发事件。
    fn server_for(&self, source: &SourceConfig) -> Result<Arc<dyn lekis_providers::MediaServer>> {
        let s = &self.services;
        if let Ok(map) = s.servers.lock() {
            if let Some(id) = source.id {
                if let Some(server) = map.get(&id) {
                    return Ok(server.clone());
                }
            }
        }
        let server: Arc<dyn lekis_providers::MediaServer> = Arc::from(resolver::build_server(
            source,
            s.platform.credentials.as_ref(),
        )?);
        if let (Ok(mut map), Some(id)) = (s.servers.lock(), source.id) {
            map.insert(id, server.clone());
        }
        Ok(server)
    }

    /// 当前网络环境（SRC-14）。平台层在 Wi-Fi 切换时调用。
    pub fn set_network_context(&self, net: NetworkContext) {
        if let Ok(mut env) = self.services.network_env.write() {
            env.away = net == NetworkContext::Away;
        }
        self.services.health.set_network(net);
    }

    /// 精细网络与电量环境上报（SRC-14：结合家庭 SSID、计费网络、低电量判断在家/在外）。
    pub async fn set_network_environment(&self, env: crate::NetworkEnvironment) {
        let s = self.services.clone();
        let _ = self
            .run(async move {
                if let Ok(mut slot) = s.network_env.write() {
                    *slot = env.clone();
                }
                let home_ssids = s
                    .library
                    .get_setting(crate::settings::HOME_SSIDS)
                    .await
                    .ok()
                    .flatten();
                let away = crate::platform::evaluate_network_away(&env, home_ssids.as_deref());
                s.health.set_network(if away {
                    NetworkContext::Away
                } else {
                    NetworkContext::Home
                });
                s.refresh_background_throttle();
                Ok::<(), LekisError>(())
            })
            .await;
    }

    /// 记录一次源可达性探测结果（SRC-14）。
    pub fn report_source_reachability(&self, source_id: SourceId, reachable: bool) {
        let reach = if reachable {
            Reachability::Reachable
        } else {
            Reachability::Unreachable
        };
        self.services.health.record(source_id, reach);
        self.services.events.emit(CoreEvent::SourceReachability {
            source_id,
            reachable,
        });
    }

    /// 列出 `track_id` 关联的全部音源文件，并标注每个源的当前可达性以及
    /// 按当前网络环境（Home / Away）会优先播放哪一份。
    pub async fn track_sources(&self, track_id: TrackId) -> Result<Vec<TrackSourceInfo>> {
        let s = self.services.clone();
        self.run(async move {
            let entries = s.library.track_source_entries(track_id).await?;
            let files = s.library.track_files(track_id).await?;
            let chosen = s.health.pick(&files);
            let out = entries
                .into_iter()
                .map(|e| {
                    let reachable = match s.health.get(e.source_id) {
                        Reachability::Reachable => Some(true),
                        Reachability::Unreachable => Some(false),
                        Reachability::Unknown => None,
                    };
                    let preferred = chosen.is_some_and(|best| {
                        best.source_id == e.source_id
                            && best.path == e.path
                            && best.external_id == e.external_id
                    });
                    TrackSourceInfo {
                        source_id: e.source_id,
                        source_name: e.source_name,
                        source_kind: e.source_kind,
                        file_id: e.file_id,
                        path: e.path,
                        external_id: e.external_id,
                        size_bytes: e.size_bytes,
                        format: e.format,
                        quality_score: e.quality_score,
                        reachable,
                        preferred,
                    }
                })
                .collect();
            Ok(out)
        })
        .await
    }

    /// 把 `absorb_ids` 合并到 `keep_id` 下（SRC-13 手动合并），不删除磁盘文件。
    pub async fn merge_tracks(&self, keep_id: TrackId, absorb_ids: Vec<TrackId>) -> Result<u64> {
        let s = self.services.clone();
        self.run(async move {
            let n = s.library.merge_tracks(keep_id, absorb_ids).await?;
            if n > 0 {
                s.events.emit(CoreEvent::LibraryChanged {
                    scope: LibraryScope::Catalog,
                });
            }
            Ok(n)
        })
        .await
    }

    /// 删除重复歌曲中的一个低音质文件副本（可选同时删除磁盘 / NAS 源文件）。
    pub async fn delete_duplicate_file(
        &self,
        source_id: SourceId,
        path: String,
        delete_source_file: bool,
    ) -> Result<bool> {
        let s = self.services.clone();
        self.run(async move {
            // 统一规范化路径，避免前导斜杠等差异绕过资料库的共享文件 / CUE 检查。
            let normalized_path = lekis_vfs::VfsPath::parse(&path)
                .map(|p| p.as_str().to_string())
                .unwrap_or_else(|| path.clone());

            // 删除磁盘文件与清理资料库记录前，先校验该文件是否被多首曲目共享或属于 CUE 整轨。
            let exists_in_library = s
                .library
                .ensure_file_copy_deletable(source_id, normalized_path.clone())
                .await?;

            // 查出该文件唯一绑定的曲目及其余音源副本数，用于同步释放播放句柄与清理孤立缓存。
            let bound_track = if exists_in_library {
                let tid = s
                    .library
                    .find_track_ids_by_paths(source_id, vec![normalized_path.clone()])
                    .await?
                    .remove(&normalized_path);
                if let Some(tid) = tid {
                    let other_source_count = s
                        .library
                        .track_source_entries(tid)
                        .await
                        .unwrap_or_default()
                        .into_iter()
                        .filter(|e| !(e.source_id == source_id && e.path == normalized_path))
                        .count();
                    Some((tid, other_source_count))
                } else {
                    None
                }
            } else {
                None
            };

            if delete_source_file {
                let source = s
                    .library
                    .list_sources()
                    .await?
                    .into_iter()
                    .find(|src| src.id == Some(source_id))
                    .ok_or_else(|| LekisError::not_found(format!("source {source_id}")))?;
                if !matches!(
                    source.kind,
                    SourceKind::Local
                        | SourceKind::Smb
                        | SourceKind::WebDav
                        | SourceKind::Nfs
                        | SourceKind::Sftp
                ) {
                    return Err(LekisError::unsupported(
                        "媒体服务器来源不支持直接删除源文件，请取消勾选磁盘删除，仅从资料库移除",
                    ));
                }
                if !exists_in_library {
                    return Ok(false);
                }
                // 删除磁盘源文件前同步释放播放引擎句柄（解除 Windows 共享锁）。
                if let Some((tid, other_source_count)) = bound_track {
                    crate::services::library::local_file::evict_track_from_engine(
                        &s,
                        tid,
                        other_source_count == 0,
                    )
                    .await;
                }
                let vfs = match s.vfs_get(source_id) {
                    Some(v) => v,
                    None => {
                        let v = s.open_vfs(&source)?;
                        s.vfs_put(source_id, v.clone());
                        v
                    }
                };
                let vfs_path = lekis_vfs::VfsPath::parse(&normalized_path)
                    .ok_or_else(|| LekisError::invalid("文件路径非法"))?;
                vfs.delete_file(&vfs_path).await?;
            } else if let Some((tid, 0)) = bound_track {
                crate::services::library::local_file::evict_track_from_engine(&s, tid, true).await;
            }

            // 若该副本是曲目的唯一来源，先于 remove_file_copy 清理离线与流媒体磁盘缓存，
            // 避免 sweep_orphans 级联删行后在磁盘留下孤立缓存文件。
            if let Some((tid, 0)) = bound_track {
                crate::services::library::local_file::cleanup_removed_track_caches(&s, tid).await;
            }

            let removed = s
                .library
                .remove_file_copy(source_id, normalized_path)
                .await?;
            if removed {
                s.events.emit(CoreEvent::LibraryChanged {
                    scope: LibraryScope::Catalog,
                });
            }
            Ok(removed)
        })
        .await
    }

    /// 把 `track_id` 下的某一个来源拆成独立曲目（SRC-13 手动拆分）。
    pub async fn split_track_source(
        &self,
        track_id: TrackId,
        source_id: SourceId,
        file_id: Option<i64>,
        external_id: Option<String>,
    ) -> Result<TrackId> {
        let s = self.services.clone();
        self.run(async move {
            let new_id = s
                .library
                .split_track_source(track_id, source_id, file_id, external_id)
                .await?;
            s.events.emit(CoreEvent::LibraryChanged {
                scope: LibraryScope::Catalog,
            });
            Ok(new_id)
        })
        .await
    }

    /// 向 plex.tv 申请一个 PIN / 二维码授权会话（SRC-06）。
    pub async fn plex_create_pin(&self) -> Result<lekis_providers::plex::PlexPin> {
        self.run(async move { lekis_providers::plex::create_pin().await })
            .await
    }

    /// 轮询 Plex PIN 授权状态（SRC-06）。
    pub async fn plex_poll_pin(
        &self,
        pin_id: i64,
        client_identifier: String,
    ) -> Result<lekis_providers::plex::PlexPinStatus> {
        self.run(async move { lekis_providers::plex::poll_pin(pin_id, &client_identifier).await })
            .await
    }

    /// 使用 Plex Token 发现用户账号下全部 Plex Media Server（SRC-06）。
    pub async fn plex_discover_resources(
        &self,
        auth_token: String,
        client_identifier: String,
    ) -> Result<Vec<lekis_providers::plex::PlexServerResource>> {
        self.run(async move {
            lekis_providers::plex::discover_resources(&auth_token, &client_identifier).await
        })
        .await
    }
}

impl LekisCore {
    /// 添加音源。
    pub async fn add_source(&self, config: SourceConfig) -> Result<SourceId> {
        self.sources().add_source(config).await
    }

    /// 修改音源（`config.id` 必须有值）。旧的连接 / 客户端会被丢掉，下次按新配置重建。
    pub async fn update_source(&self, config: SourceConfig) -> Result<()> {
        self.sources().update_source(config).await
    }

    /// 删除音源以及它的曲目、索引行。不会删除钥匙串里的凭据（多个源可能共用一个引用），
    /// 需要时 UI 再调 [`Self::delete_credential`]。
    pub async fn remove_source(&self, source_id: SourceId) -> Result<()> {
        self.sources().remove_source(source_id).await
    }

    /// 试连一个音源（不保存）：文件系统源列根目录，服务器源 ping 并取一首曲目。
    ///
    /// 密码 / token 走 `credential_ref`：还没保存的源也可以先 [`Self::set_credential`] 再测试。
    pub async fn test_source(&self, config: SourceConfig) -> Result<()> {
        self.sources().test_source(config).await
    }

    /// 列出一个**未保存**音源配置里某个目录下的子文件夹和音频文件（「添加音源」时选目录/选歌用）。
    ///
    /// `path` 相对于配置的根目录（SMB 是共享根，NFS 是导出根，WebDAV 是 URL，
    /// SFTP 是地址里的路径），`/` 分隔，空串是根。不包含 `..`。密码按
    /// `credential_ref` 读取，和 [`test_source`](Self::test_source) 一样。
    pub async fn browse_source(&self, config: SourceConfig, path: String) -> Result<SourceListing> {
        self.sources().browse_source(config, path).await
    }

    /// 列出**已保存**文件系统音源下某个目录的子文件夹和音频文件（带已入库标记）。
    pub async fn browse_saved_source(
        &self,
        source_id: SourceId,
        path: String,
    ) -> Result<SourceListing> {
        self.sources().browse_saved_source(source_id, path).await
    }

    /// 停止一个正在进行的音源扫描。
    pub fn cancel_scan(&self, source_id: SourceId) -> bool {
        self.sources().cancel_scan(source_id)
    }

    /// 更新文件系统音源的扫描模式、已选文件夹/文件与快速入库设置，并可选立即触发扫描。
    pub async fn update_source_scan_scope(
        &self,
        source_id: SourceId,
        scan_mode: String,
        folders: Vec<String>,
        files: Vec<String>,
        fast_scan: bool,
        start_scan_now: bool,
    ) -> Result<()> {
        self.sources()
            .update_source_scan_scope(
                source_id,
                scan_mode,
                folders,
                files,
                fast_scan,
                start_scan_now,
            )
            .await
    }

    /// 增量导入已保存文件系统音源中选定的文件夹与单个音频文件。
    pub async fn import_source_items(
        &self,
        source_id: SourceId,
        folders: Vec<String>,
        files: Vec<String>,
    ) -> Result<()> {
        self.sources()
            .import_source_items(source_id, folders, files)
            .await
    }

    /// 列出服务器上的 SMB 共享 / NFS 导出（只用配置第一个地址的主机部分）。
    pub async fn list_shares(&self, config: SourceConfig) -> Result<Vec<ShareInfo>> {
        self.sources().list_shares(config).await
    }

    /// 局域网自动发现 SMB / WebDAV / DLNA 服务（一次性，`timeout` 后返回）。
    ///
    /// Android 上调用方要先拿到 `MulticastLock`，否则收不到 mDNS 应答。
    pub async fn discover_lan(
        &self,
        timeout: std::time::Duration,
    ) -> Vec<discovery::DiscoveredService> {
        self.sources().discover_lan(timeout).await
    }

    /// 音源列表，带每个源最近一次扫描的时间和失败信息。
    pub async fn list_source_infos(&self) -> Result<Vec<SourceInfo>> {
        self.sources().list_source_infos().await
    }

    /// 按引用保存一个密码 / token（`SourceConfig.credential_ref` 指向它）。
    ///
    /// 用到这个引用的源会丢掉旧连接，下次访问时用新密码重连。
    pub async fn set_credential(&self, credential_ref: String, secret: String) -> Result<()> {
        self.sources().set_credential(credential_ref, secret).await
    }

    /// 删除一个凭据。
    pub async fn delete_credential(&self, credential_ref: String) -> Result<()> {
        self.sources().delete_credential(credential_ref).await
    }

    /// 某个引用当前有没有保存密码（UI 显示"已保存"用；不返回密码本身）。
    pub fn has_credential(&self, credential_ref: &str) -> bool {
        self.sources().has_credential(credential_ref)
    }

    /// 列出音源。
    pub async fn list_sources(&self) -> Result<Vec<SourceConfig>> {
        self.sources().list_sources().await
    }

    /// 在后台开始扫描一个音源，立即返回。进度通过 `ScanProgress` / `ScanFinished` 事件推送。
    pub async fn start_scan(&self, source_id: SourceId) -> Result<()> {
        self.sources().start_scan(source_id).await
    }

    /// 当前网络环境（SRC-14）。平台层在 Wi-Fi 切换时调用。
    pub fn set_network_context(&self, net: NetworkContext) {
        self.sources().set_network_context(net)
    }

    /// 精细网络与电量环境上报（含家庭 SSID / 计费网络 / 低电量）。
    pub async fn set_network_environment(&self, env: crate::NetworkEnvironment) {
        self.sources().set_network_environment(env).await
    }

    /// 记录一次源可达性探测结果（SRC-14）。
    pub fn report_source_reachability(&self, source_id: SourceId, reachable: bool) {
        self.sources()
            .report_source_reachability(source_id, reachable)
    }

    /// 列出 `track_id` 关联的全部音源文件，并标注每个源的当前可达性以及
    /// 按当前网络环境（Home / Away）会优先播放哪一份。
    pub async fn track_sources(&self, track_id: TrackId) -> Result<Vec<TrackSourceInfo>> {
        self.sources().track_sources(track_id).await
    }

    /// 把 `absorb_ids` 合并到 `keep_id` 下（SRC-13 手动合并），不删除磁盘文件。
    pub async fn merge_tracks(&self, keep_id: TrackId, absorb_ids: Vec<TrackId>) -> Result<u64> {
        self.sources().merge_tracks(keep_id, absorb_ids).await
    }

    /// 删除重复歌曲中的一个低音质文件副本（可选同时删除磁盘 / NAS 源文件）。
    pub async fn delete_duplicate_file(
        &self,
        source_id: SourceId,
        path: String,
        delete_source_file: bool,
    ) -> Result<bool> {
        self.sources()
            .delete_duplicate_file(source_id, path, delete_source_file)
            .await
    }

    /// 把 `track_id` 下的某一个来源拆成独立曲目（SRC-13 手动拆分）。
    pub async fn split_track_source(
        &self,
        track_id: TrackId,
        source_id: SourceId,
        file_id: Option<i64>,
        external_id: Option<String>,
    ) -> Result<TrackId> {
        self.sources()
            .split_track_source(track_id, source_id, file_id, external_id)
            .await
    }

    /// 向 plex.tv 申请一个 PIN / 二维码授权会话（SRC-06）。
    pub async fn plex_create_pin(&self) -> Result<lekis_providers::plex::PlexPin> {
        self.sources().plex_create_pin().await
    }

    /// 轮询 Plex PIN 授权状态（SRC-06）。
    pub async fn plex_poll_pin(
        &self,
        pin_id: i64,
        client_identifier: String,
    ) -> Result<lekis_providers::plex::PlexPinStatus> {
        self.sources()
            .plex_poll_pin(pin_id, client_identifier)
            .await
    }

    /// 使用 Plex Token 发现用户账号下全部 Plex Media Server（SRC-06）。
    pub async fn plex_discover_resources(
        &self,
        auth_token: String,
        client_identifier: String,
    ) -> Result<Vec<lekis_providers::plex::PlexServerResource>> {
        self.sources()
            .plex_discover_resources(auth_token, client_identifier)
            .await
    }
}

/// 解码 URL userinfo 里的 percent 编码字节（无效序列原样保留）。
fn percent_decode_userinfo(raw: &str) -> String {
    let bytes = raw.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] == b'%' && i + 2 < bytes.len() {
            let hex = |b: u8| match b {
                b'0'..=b'9' => Some(b - b'0'),
                b'a'..=b'f' => Some(b - b'a' + 10),
                b'A'..=b'F' => Some(b - b'A' + 10),
                _ => None,
            };
            if let (Some(hi), Some(lo)) = (hex(bytes[i + 1]), hex(bytes[i + 2])) {
                out.push((hi << 4) | lo);
                i += 3;
                continue;
            }
        }
        out.push(bytes[i]);
        i += 1;
    }
    String::from_utf8(out).unwrap_or_else(|_| raw.to_string())
}

/// 从旧配置里剥出内嵌密码：地址 userinfo 优先，其次是 options 里的
/// `api_key` / `token`。会就地清理**全部**地址和 options，返回找到的明文。
fn take_embedded_secret(config: &mut SourceConfig) -> Option<String> {
    let mut secret = None;
    for address in &mut config.addresses {
        let Ok(mut url) = url::Url::parse(address) else {
            continue;
        };
        let Some(password) = url.password().map(percent_decode_userinfo) else {
            continue;
        };
        if secret.is_none() && !password.is_empty() {
            secret = Some(password);
        }
        let _ = url.set_password(None);
        *address = url.to_string();
    }
    // SFTP 私钥文件的 passphrase（`?key_passphrase=`）：同样搬进凭据库，
    // SFTP 用私钥文件登录时把凭据当成 passphrase。
    for address in &mut config.addresses {
        let Ok(mut url) = url::Url::parse(address) else {
            continue;
        };
        let mut found = None;
        let kept: Vec<(String, String)> = url
            .query_pairs()
            .filter_map(|(k, v)| {
                if matches!(k.as_ref(), "key_passphrase" | "passphrase") {
                    found = Some(v.into_owned());
                    None
                } else {
                    Some((k.into_owned(), v.into_owned()))
                }
            })
            .collect();
        let Some(passphrase) = found else { continue };
        if kept.is_empty() {
            url.set_query(None);
        } else {
            url.query_pairs_mut().clear().extend_pairs(kept);
        }
        *address = url.to_string();
        if secret.is_none() && !passphrase.is_empty() {
            secret = Some(passphrase);
        }
    }
    // 地址里已经有密码时也把 options 里的旧 token 清掉，避免数据库里残留明文。
    for key in ["api_key", "token"] {
        if let Some(value) = config.options.remove(key) {
            if secret.is_none() && !value.trim().is_empty() {
                secret = Some(value);
            }
        }
    }
    secret
}

/// 凭据变了：丢掉所有引用它的源的连接。
async fn forget_sources_using(s: &Services, credential_ref: &str) {
    if let Ok(sources) = s.library.list_sources().await {
        for src in sources {
            if src.credential_ref.as_deref() == Some(credential_ref) {
                if let Some(id) = src.id {
                    s.forget_source(id);
                    s.register_vfs(&src);
                }
            }
        }
    }
}

/// 保存音源前把关：地址里不能带密码一类的秘密（会原样进 `library.sqlite`）。
/// 界面总是把秘密放进凭据库；这里防的是手填 / 粘贴的地址。
fn reject_inline_secrets(config: &SourceConfig) -> Result<()> {
    if config
        .addresses
        .iter()
        .any(|a| lekis_vfs::address_has_secret(a))
    {
        return Err(LekisError::invalid(
            "密码 / 私钥密码不能写在地址里，请填到对应的密码栏（会加密保存）",
        ));
    }
    Ok(())
}

/// 释放 `scan_cancels` 中属于本次扫描的取消标记（仅在仍是同一把 `Arc` 时移除），并返回是否仍为当前活跃扫描。
fn release_scan_cancel(
    scan_cancels: &std::sync::Mutex<std::collections::HashMap<SourceId, Arc<AtomicBool>>>,
    source_id: SourceId,
    cancel: &Arc<AtomicBool>,
) -> bool {
    if let Ok(mut map) = scan_cancels.lock() {
        if map
            .get(&source_id)
            .is_some_and(|current| Arc::ptr_eq(current, cancel))
        {
            map.remove(&source_id);
            return true;
        }
    }
    false
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod tests {
    use super::*;
    use crate::{CoreConfig, PlatformServices};

    fn test_dir(name: &str) -> std::path::PathBuf {
        static SEQ: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);
        let dir = std::env::temp_dir().join(format!(
            "lekis-source-svc-{name}-{}-{}",
            std::process::id(),
            SEQ.fetch_add(1, std::sync::atomic::Ordering::Relaxed)
        ));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).expect("mkdir");
        dir
    }

    #[test]
    fn take_embedded_secret_strips_url_password_passphrase_and_options_token() {
        let mut cfg = SourceConfig {
            id: None,
            kind: SourceKind::Sftp,
            name: "NAS".into(),
            addresses: vec![
                "sftp://alice:s3cr3t@192.168.1.5/music?key_passphrase=kpw&timeout=5".into(),
            ],
            root_path: String::new(),
            credential_ref: None,
            options: [("token".into(), "tok-123".into())].into_iter().collect(),
            enabled: true,
        };
        let secret = take_embedded_secret(&mut cfg);
        assert_eq!(secret.as_deref(), Some("s3cr3t"));
        assert!(!cfg.addresses[0].contains("s3cr3t"));
        assert!(!cfg.addresses[0].contains("key_passphrase"));
        assert!(cfg.addresses[0].contains("timeout=5"));
        assert!(!cfg.options.contains_key("token"));
    }

    #[tokio::test]
    async fn source_crud_validation_and_credentials_roundtrip() -> Result<()> {
        let dir = test_dir("crud");
        let platform = PlatformServices::in_memory();
        let creds = platform.credentials.clone();
        let core = LekisCore::new(CoreConfig::for_tests(&dir), platform)?;

        // Empty addresses rejected.
        let err = core
            .add_source(SourceConfig {
                id: None,
                kind: SourceKind::Local,
                name: "Bad".into(),
                addresses: vec![],
                root_path: String::new(),
                credential_ref: None,
                options: Default::default(),
                enabled: true,
            })
            .await
            .unwrap_err();
        assert_eq!(err.code, ErrorCode::InvalidArgument);

        // Inline password in URL rejected.
        let err_secret = core
            .add_source(SourceConfig {
                id: None,
                kind: SourceKind::WebDav,
                name: "Leaky".into(),
                addresses: vec!["https://user:plaintext-pw@nas.local/music".into()],
                root_path: String::new(),
                credential_ref: None,
                options: Default::default(),
                enabled: true,
            })
            .await
            .unwrap_err();
        assert_eq!(err_secret.code, ErrorCode::InvalidArgument);

        // update_source without id rejected.
        let err_id = core
            .update_source(SourceConfig {
                id: None,
                kind: SourceKind::Local,
                name: "MissingId".into(),
                addresses: vec![dir.to_string_lossy().into_owned()],
                root_path: String::new(),
                credential_ref: None,
                options: Default::default(),
                enabled: true,
            })
            .await
            .unwrap_err();
        assert_eq!(err_id.code, ErrorCode::InvalidArgument);

        // Valid add -> list -> update -> credential store -> remove.
        let sid = core
            .add_source(SourceConfig {
                id: None,
                kind: SourceKind::Local,
                name: "Music".into(),
                addresses: vec![dir.to_string_lossy().into_owned()],
                root_path: dir.to_string_lossy().into_owned(),
                credential_ref: Some("cred:music".into()),
                options: Default::default(),
                enabled: true,
            })
            .await?;

        core.set_credential("cred:music".into(), "vault-secret".into())
            .await?;
        assert_eq!(creds.get("cred:music").as_deref(), Some("vault-secret"));

        let list = core.list_sources().await?;
        assert_eq!(list.len(), 1);
        assert_eq!(list[0].id, Some(sid));
        assert_eq!(list[0].name, "Music");

        let mut updated = list[0].clone();
        updated.name = "Music Renamed".into();
        core.update_source(updated).await?;
        assert_eq!(core.list_sources().await?[0].name, "Music Renamed");

        core.remove_source(sid).await?;
        assert!(core.list_sources().await?.is_empty());

        core.delete_credential("cred:music".into()).await?;
        assert_eq!(creds.get("cred:music"), None);

        let _ = std::fs::remove_dir_all(&dir);
        Ok(())
    }

    #[test]
    fn take_embedded_secret_strips_all_addresses_and_decodes_percent() {
        let mut cfg = SourceConfig {
            id: None,
            kind: SourceKind::WebDav,
            name: "DAV".into(),
            addresses: vec![
                "https://alice:p%40ss%2Fword%201@lan.local/dav".into(),
                "https://alice:second_secret@wan.example.com/dav".into(),
            ],
            root_path: String::new(),
            credential_ref: None,
            options: Default::default(),
            enabled: true,
        };
        let secret = take_embedded_secret(&mut cfg);
        assert_eq!(secret.as_deref(), Some("p@ss/word 1"));
        assert!(!cfg.addresses[0].contains("p%40ss"));
        assert!(
            !cfg.addresses[1].contains("second_secret"),
            "second address password must also be stripped: {}",
            cfg.addresses[1]
        );
    }

    /// Issue #28 regression: post-scan artwork hydration emits `ScanProgress(Artwork)`,
    /// and `ScanFinished` must be emitted strictly AFTER hydration finishes so the UI
    /// never gets stuck in `scanning: true` after artwork reaches `N/N`.
    #[tokio::test]
    async fn scan_emits_finished_strictly_after_artwork_hydration() -> Result<()> {
        let dir = test_dir("scan-artwork-finished-order");
        let music = dir.join("music");
        let album_dir = music.join("AlbumA");
        std::fs::create_dir_all(&album_dir).unwrap();

        // Minimal valid WAV file (16-bit PCM mono, 8000 Hz, 800 samples).
        let wav_path = album_dir.join("01 - Track.wav");
        let mut wav = Vec::new();
        let data_len: u32 = 1600;
        wav.extend_from_slice(b"RIFF");
        wav.extend_from_slice(&(36 + data_len).to_le_bytes());
        wav.extend_from_slice(b"WAVEfmt ");
        wav.extend_from_slice(&16u32.to_le_bytes());
        wav.extend_from_slice(&1u16.to_le_bytes());
        wav.extend_from_slice(&1u16.to_le_bytes());
        wav.extend_from_slice(&8000u32.to_le_bytes());
        wav.extend_from_slice(&16000u32.to_le_bytes());
        wav.extend_from_slice(&2u16.to_le_bytes());
        wav.extend_from_slice(&16u16.to_le_bytes());
        wav.extend_from_slice(b"data");
        wav.extend_from_slice(&data_len.to_le_bytes());
        wav.resize(wav.len() + data_len as usize, 0);
        std::fs::write(&wav_path, &wav).unwrap();

        // Valid 1x1 PNG sidecar cover.
        let mut img = image::RgbImage::new(2, 2);
        for p in img.pixels_mut() {
            *p = image::Rgb([120, 180, 240]);
        }
        img.save(album_dir.join("cover.png")).unwrap();

        let (tx, mut rx) = tokio::sync::mpsc::unbounded_channel();
        struct ChanListener(tokio::sync::mpsc::UnboundedSender<CoreEvent>);
        impl crate::EventListener for ChanListener {
            fn on_event(&self, event: CoreEvent) {
                let _ = self.0.send(event);
            }
        }
        let core = LekisCore::new(CoreConfig::for_tests(&dir), PlatformServices::in_memory())?;
        core.add_listener(Arc::new(ChanListener(tx)));
        let sid = core
            .add_source(SourceConfig {
                id: None,
                kind: SourceKind::Local,
                name: "LocalMusic".into(),
                addresses: vec![music.to_string_lossy().into_owned()],
                root_path: music.to_string_lossy().into_owned(),
                credential_ref: None,
                options: Default::default(),
                enabled: true,
            })
            .await?;

        core.start_scan(sid).await?;

        let mut saw_artwork_progress = false;
        let mut saw_finished = false;
        let deadline = tokio::time::Instant::now() + std::time::Duration::from_secs(10);
        while tokio::time::Instant::now() < deadline {
            match tokio::time::timeout(std::time::Duration::from_millis(200), rx.recv()).await {
                Ok(Some(CoreEvent::ScanProgress {
                    source_id, phase, ..
                })) if source_id == sid => {
                    assert!(
                        !saw_finished,
                        "ScanProgress({phase:?}) must never arrive after ScanFinished"
                    );
                    if phase == lekis_types::ScanPhase::Artwork {
                        saw_artwork_progress = true;
                    }
                }
                Ok(Some(CoreEvent::ScanFinished { source_id, .. })) if source_id == sid => {
                    saw_finished = true;
                    break;
                }
                Ok(Some(CoreEvent::ScanFailed {
                    source_id, detail, ..
                })) if source_id == sid => {
                    panic!("unexpected scan failure: {detail}");
                }
                Ok(Some(_)) | Ok(None) | Err(_) => {}
            }
        }
        assert!(
            saw_artwork_progress,
            "expected ScanPhase::Artwork progress before ScanFinished"
        );
        assert!(saw_finished, "expected terminal ScanFinished event");
        // Briefly drain any trailing events to prove no late ScanProgress arrives after ScanFinished.
        let drain_until = tokio::time::Instant::now() + std::time::Duration::from_millis(200);
        while tokio::time::Instant::now() < drain_until {
            if let Ok(Some(CoreEvent::ScanProgress {
                source_id, phase, ..
            })) = tokio::time::timeout(std::time::Duration::from_millis(50), rx.recv()).await
            {
                if source_id == sid {
                    panic!("unexpected trailing ScanProgress({phase:?}) after ScanFinished");
                }
            }
        }
        assert!(
            !core.cancel_scan(sid),
            "scan cancel slot must be released once ScanFinished is emitted"
        );

        let _ = std::fs::remove_dir_all(&dir);
        Ok(())
    }
}
