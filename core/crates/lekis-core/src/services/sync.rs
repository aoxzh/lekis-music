//! 跨设备状态同步领域服务（共享基础设施层）。

use crate::{
    runtime::{run_on, Services},
    sync_engine, LekisCore,
};
use lekis_types::*;
use std::future::Future;
use std::sync::Arc;
use tokio::runtime::Handle;

/// 多端同步端到端加密（SYN-07）口令在平台加密凭据库中的固定引用键。
///
/// 口令仅存于操作系统安全凭据存储（Windows DPAPI / macOS Keychain / Linux Secret Service /
/// Android Keystore），绝不写入 `library.sqlite` 或明文 JSON 备份。
pub const SYNC_E2EE_PASSPHRASE_CREDENTIAL_KEY: &str = "sync.e2ee.passphrase";

/// 一次同步日志快照压缩的结果统计（SYN-05）。
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct SyncCompactionReport {
    /// 被折入快照的日志分片数。
    pub compacted_segments: u64,
    /// 合并后写入快照的字段 / 事件操作总数。
    pub retained_ops: u64,
    /// 成功清理的旧分片数。
    pub deleted_segments: u64,
}

impl From<lekis_sync::channel::CompactionReport> for SyncCompactionReport {
    fn from(r: lekis_sync::channel::CompactionReport) -> Self {
        Self {
            compacted_segments: r.compacted_segments as u64,
            retained_ops: r.retained_ops as u64,
            deleted_segments: r.deleted_segments as u64,
        }
    }
}

/// HLC 操作日志与多端同步领域服务。
#[derive(Clone)]
pub struct SyncService {
    handle: Handle,
    services: Arc<Services>,
}

impl SyncService {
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

    /// 是否已在系统安全凭据库中配置同步端到端加密口令（SYN-07）。
    pub fn has_sync_passphrase(&self) -> bool {
        self.stored_passphrase().is_some()
    }

    /// 设置或清除同步端到端加密口令（SYN-07）。
    ///
    /// - `None` 或仅含空白字符：从平台安全凭据库删除口令并停用端到端加密；
    /// - 非空字符串：校验口令合法性后写入平台安全凭据库（绝不写入 SQLite 或 JSON 备份）。
    pub fn set_sync_passphrase(&self, passphrase: Option<String>) -> Result<()> {
        let trimmed = passphrase
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty());
        match trimmed {
            None => self
                .services
                .platform
                .credentials
                .delete(SYNC_E2EE_PASSPHRASE_CREDENTIAL_KEY),
            Some(pass) => {
                // 先在同步加密配置里校验口令有效性，再落入系统安全凭据库。
                lekis_sync::SyncEncryptionConfig::from_passphrase(pass)?;
                self.services
                    .platform
                    .credentials
                    .set(SYNC_E2EE_PASSPHRASE_CREDENTIAL_KEY, pass)
            }
        }
    }

    fn stored_passphrase(&self) -> Option<String> {
        self.services
            .platform
            .credentials
            .get(SYNC_E2EE_PASSPHRASE_CREDENTIAL_KEY)
            .map(|p| p.trim().to_string())
            .filter(|p| !p.is_empty())
    }

    /// 手动跑一轮同步（SYN-01/02/07）。`share` 是 NAS 上共享目录的 Vfs。
    ///
    /// 若已通过 [`Self::set_sync_passphrase`] 配置口令，自动启用 AES-256-GCM 端到端加密通道。
    pub async fn sync_now(
        &self,
        share: Arc<dyn lekis_vfs::Vfs>,
    ) -> Result<sync_engine::SyncReport> {
        let s = self.services.clone();
        let passphrase = self.stored_passphrase();
        let channel = match passphrase.as_deref() {
            Some(pass) => {
                sync_engine::channel_for_with_passphrase(share, &s.device_id.0, Some(pass))?
            }
            None => sync_engine::channel_for(share, &s.device_id.0),
        };
        self.sync_with_channel(channel).await
    }

    /// 用某个文件系统音源指向的共享目录跑一轮同步。
    ///
    /// 便利版 `sync_now`：音源必须在数据库里，凭据从平台钥匙串取；按音源 ID 隔离
    /// `sync_cursor` 通道命名空间（`nas-folder:<source_id>`），避免多共享目录互相覆盖游标。
    /// 若该音源是升级前在 `sync.source_id` 中配置的旧同步源，会自动把遗留 `"nas-folder"`
    /// 游标迁移至 `nas-folder:<source_id>`，避免升级后重拉历史分片。
    pub async fn sync_source(&self, source_id: SourceId) -> Result<sync_engine::SyncReport> {
        let vfs = self.open_sync_vfs(source_id).await?;
        self.migrate_legacy_nas_cursors_if_needed(source_id).await?;
        let s = self.services.clone();
        let passphrase = self.stored_passphrase();
        let channel = sync_engine::channel_for_source_with_passphrase(
            vfs,
            &s.device_id.0,
            source_id,
            passphrase.as_deref(),
        )?;
        self.sync_with_channel(channel).await
    }

    /// 首次从 v1.10.2 升级后，将配置在 `sync.source_id` 下的旧 `"nas-folder"` 游标平滑迁移至
    /// `nas-folder:<source_id>`，防止清空过的历史播放记录被历史重拉复活或重复累计 `play_count`。
    async fn migrate_legacy_nas_cursors_if_needed(&self, source_id: SourceId) -> Result<()> {
        let s = self.services.clone();
        self.run(async move {
            let scoped_channel = format!("nas-folder:{}", source_id.0);
            if !s
                .library
                .sync_cursors_for_channel(&scoped_channel)
                .await?
                .is_empty()
            {
                return Ok(());
            }
            let configured = s
                .library
                .get_setting("sync.source_id")
                .await?
                .and_then(|v| v.trim().parse::<i64>().ok());
            if configured != Some(source_id.0) {
                return Ok(());
            }
            let legacy = s.library.sync_cursors_for_channel("nas-folder").await?;
            for (device_id, last_hlc) in legacy {
                s.library
                    .set_sync_cursor(&scoped_channel, &device_id, &last_hlc)
                    .await?;
            }
            Ok(())
        })
        .await
    }

    async fn sync_with_channel(
        &self,
        channel: Arc<dyn lekis_sync::SyncChannel>,
    ) -> Result<sync_engine::SyncReport> {
        let s = self.services.clone();
        self.run(async move {
            let mut clock = match s.clock.lock() {
                Ok(c) => c.clone(),
                Err(_) => return Err(LekisError::internal("sync clock poisoned")),
            };
            let report = sync_engine::sync_once(
                channel.as_ref(),
                &s.library,
                &s.device_id.0,
                &mut clock,
                &s.events,
            )
            .await?;
            if let Ok(mut guard) = s.clock.lock() {
                guard.observe(clock.last(), now_ms());
            }
            Ok(report)
        })
        .await
    }

    /// 手动对共享目录执行一次本机同步日志快照压缩与旧分片清理（SYN-05）。
    pub async fn compact_sync_share(
        &self,
        share: Arc<dyn lekis_vfs::Vfs>,
    ) -> Result<SyncCompactionReport> {
        let s = self.services.clone();
        let passphrase = self.stored_passphrase();
        self.run(async move {
            let channel = lekis_sync::channel::NasFolderChannel::new(share, &s.device_id.0);
            let channel = match passphrase.as_deref() {
                Some(pass) => channel.with_passphrase(pass)?,
                None => channel,
            };
            let report = channel.compact().await?;
            Ok(report.into())
        })
        .await
    }

    /// 手动对某个文件系统音源指向的同步目录执行一次快照压缩（SYN-05）。
    pub async fn compact_sync_source(&self, source_id: SourceId) -> Result<SyncCompactionReport> {
        let vfs = self.open_sync_vfs(source_id).await?;
        self.compact_sync_share(vfs).await
    }

    async fn open_sync_vfs(&self, source_id: SourceId) -> Result<Arc<dyn lekis_vfs::Vfs>> {
        let s = self.services.clone();
        let source = self
            .run({
                let s = s.clone();
                async move { s.library.get_source(source_id).await }
            })
            .await?;
        if !source.kind.is_filesystem() {
            return Err(LekisError::invalid(
                "sync needs a filesystem source (local folder, SMB or WebDAV share)",
            ));
        }
        let vfs = s.open_vfs(&source)?;
        s.vfs_put(source_id, vfs.clone());
        Ok(vfs)
    }

    /// 连接无头节点 `lekis-node` 的 HTTP 同步中枢跑一轮同步（SYN-04）。
    pub async fn sync_http(
        &self,
        base_url: String,
        token: Option<String>,
    ) -> Result<sync_engine::SyncReport> {
        let s = self.services.clone();
        let channel = sync_engine::http_channel_for(&base_url, token, &s.device_id.0)?;
        self.run(async move {
            let mut clock = match s.clock.lock() {
                Ok(c) => c.clone(),
                Err(_) => return Err(LekisError::internal("sync clock poisoned")),
            };
            let report = sync_engine::sync_once(
                channel.as_ref(),
                &s.library,
                &s.device_id.0,
                &mut clock,
                &s.events,
            )
            .await?;
            if let Ok(mut guard) = s.clock.lock() {
                guard.observe(clock.last(), now_ms());
            }
            Ok(report)
        })
        .await
    }
}

impl LekisCore {
    /// 是否已启用同步端到端加密（SYN-07）。
    pub fn has_sync_passphrase(&self) -> bool {
        self.sync().has_sync_passphrase()
    }

    /// 设置或清除同步端到端加密口令（仅存系统安全凭据库，SYN-07）。
    pub fn set_sync_passphrase(&self, passphrase: Option<String>) -> Result<()> {
        self.sync().set_sync_passphrase(passphrase)
    }

    /// 手动跑一轮同步（SYN-01/02/07）。`share` 是 NAS 上共享目录的 Vfs。
    pub async fn sync_now(
        &self,
        share: Arc<dyn lekis_vfs::Vfs>,
    ) -> Result<sync_engine::SyncReport> {
        self.sync().sync_now(share).await
    }

    /// 用某个文件系统音源指向的共享目录跑一轮同步。
    ///
    /// 便利版 `sync_now`：音源必须在数据库里，凭据从平台钥匙串取。
    pub async fn sync_source(&self, source_id: SourceId) -> Result<sync_engine::SyncReport> {
        self.sync().sync_source(source_id).await
    }

    /// 手动压缩某个文件系统音源的同步日志快照并清理旧分片（SYN-05）。
    pub async fn compact_sync_source(&self, source_id: SourceId) -> Result<SyncCompactionReport> {
        self.sync().compact_sync_source(source_id).await
    }

    /// 连接 `lekis-node` HTTP 同步中枢跑一轮同步（SYN-04）。
    pub async fn sync_http(
        &self,
        base_url: String,
        token: Option<String>,
    ) -> Result<sync_engine::SyncReport> {
        self.sync().sync_http(base_url, token).await
    }
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod tests {
    use super::*;
    use crate::{CoreConfig, PlatformServices};

    fn test_dir(name: &str) -> std::path::PathBuf {
        static SEQ: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);
        let dir = std::env::temp_dir().join(format!(
            "lekis-sync-svc-{name}-{}-{}",
            std::process::id(),
            SEQ.fetch_add(1, std::sync::atomic::Ordering::Relaxed)
        ));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).expect("mkdir");
        dir
    }

    #[tokio::test]
    async fn e2ee_passphrase_stored_only_in_credentials_and_never_in_backup() -> Result<()> {
        let dir = test_dir("cred-only");
        let platform = PlatformServices::in_memory();
        let creds = platform.credentials.clone();
        let core = LekisCore::new(CoreConfig::for_tests(&dir), platform)?;

        assert!(!core.has_sync_passphrase());
        core.set_sync_passphrase(Some("  super-secret-passphrase  ".into()))?;
        assert!(core.has_sync_passphrase());
        assert_eq!(
            creds.get(SYNC_E2EE_PASSPHRASE_CREDENTIAL_KEY).as_deref(),
            Some("super-secret-passphrase")
        );

        // Must never leak into SQLite kv or full plaintext JSON backup.
        assert_eq!(
            core.get_setting(SYNC_E2EE_PASSPHRASE_CREDENTIAL_KEY.into())
                .await?,
            None
        );
        let backup = core.export_full_backup().await?;
        assert!(
            !backup.contains("super-secret-passphrase"),
            "sync E2EE passphrase must never appear in JSON backup"
        );

        // Blank/None clears credential.
        core.set_sync_passphrase(Some("   ".into()))?;
        assert!(!core.has_sync_passphrase());
        assert_eq!(creds.get(SYNC_E2EE_PASSPHRASE_CREDENTIAL_KEY), None);

        let _ = std::fs::remove_dir_all(&dir);
        Ok(())
    }

    #[tokio::test]
    async fn sync_source_and_compact_reject_non_filesystem_source() -> Result<()> {
        let dir = test_dir("non-fs");
        let core = LekisCore::new(CoreConfig::for_tests(&dir), PlatformServices::in_memory())?;
        let sid = core
            .add_source(SourceConfig {
                id: None,
                kind: SourceKind::Jellyfin,
                name: "JF".into(),
                addresses: vec!["http://127.0.0.1:8096".into()],
                root_path: String::new(),
                credential_ref: None,
                options: Default::default(),
                enabled: true,
            })
            .await?;

        let err = core.sync_source(sid).await.unwrap_err();
        assert_eq!(err.code, ErrorCode::InvalidArgument);
        let err_compact = core.compact_sync_source(sid).await.unwrap_err();
        assert_eq!(err_compact.code, ErrorCode::InvalidArgument);

        let _ = std::fs::remove_dir_all(&dir);
        Ok(())
    }

    #[tokio::test]
    async fn e2ee_sync_and_manual_compaction_roundtrip_across_two_cores() -> Result<()> {
        let share = test_dir("share");
        let dir_a = test_dir("core-a");
        let dir_b = test_dir("core-b");
        let core_a = LekisCore::new(CoreConfig::for_tests(&dir_a), PlatformServices::in_memory())?;
        let core_b = LekisCore::new(CoreConfig::for_tests(&dir_b), PlatformServices::in_memory())?;

        let local_src = || SourceConfig {
            id: None,
            kind: SourceKind::Local,
            name: "SyncShare".into(),
            addresses: vec![share.to_string_lossy().into_owned()],
            root_path: share.to_string_lossy().into_owned(),
            credential_ref: None,
            options: Default::default(),
            enabled: true,
        };
        let sid_a = core_a.add_source(local_src()).await?;
        let sid_b = core_b.add_source(local_src()).await?;

        core_a.set_sync_passphrase(Some("shared-e2ee-key".into()))?;
        core_b.set_sync_passphrase(Some("shared-e2ee-key".into()))?;

        let pl_id = core_a.create_playlist("Encrypted Mix".into()).await?;
        core_a
            .rename_playlist(pl_id, "Encrypted Mix v2".into())
            .await?;

        let r_push = core_a.sync_source(sid_a).await?;
        assert!(r_push.pushed >= 2);

        let compact = core_a.compact_sync_source(sid_a).await?;
        assert!(compact.compacted_segments >= 1);
        assert!(compact.retained_ops >= 1);

        let r_pull = core_b.sync_source(sid_b).await?;
        assert!(r_pull.pulled >= 1);
        let playlists_b = core_b.list_playlists().await?;
        assert!(playlists_b.iter().any(|p| p.name == "Encrypted Mix v2"));

        let _ = std::fs::remove_dir_all(&share);
        let _ = std::fs::remove_dir_all(&dir_a);
        let _ = std::fs::remove_dir_all(&dir_b);
        Ok(())
    }

    /// Bug #4：异步同步 I/O 期间发生的本地时钟推进绝不能在同步结束时被旧克隆覆盖回滚。
    #[tokio::test]
    async fn sync_now_merges_clock_without_rolling_back_concurrent_local_ticks() -> Result<()> {
        use async_trait::async_trait;
        use bytes::Bytes;
        use lekis_vfs::{DirEntry, FileMeta, Vfs, VfsCapabilities, VfsPath};
        use std::ops::Range;
        use tokio::sync::Notify;

        struct DelayedListVfs {
            inner: Arc<dyn Vfs>,
            entered: Arc<Notify>,
            release: Arc<Notify>,
            gate_once: std::sync::atomic::AtomicBool,
        }

        #[async_trait]
        impl Vfs for DelayedListVfs {
            fn kind(&self) -> SourceKind {
                self.inner.kind()
            }
            fn capabilities(&self) -> VfsCapabilities {
                self.inner.capabilities()
            }
            async fn list_dir(&self, dir: &VfsPath) -> Result<Vec<DirEntry>> {
                if self
                    .gate_once
                    .swap(false, std::sync::atomic::Ordering::AcqRel)
                {
                    self.entered.notify_one();
                    self.release.notified().await;
                }
                self.inner.list_dir(dir).await
            }
            async fn stat(&self, path: &VfsPath) -> Result<FileMeta> {
                self.inner.stat(path).await
            }
            async fn read_range(&self, path: &VfsPath, range: Range<u64>) -> Result<Bytes> {
                self.inner.read_range(path, range).await
            }
            async fn write_atomic(&self, path: &VfsPath, data: Bytes) -> Result<()> {
                self.inner.write_atomic(path, data).await
            }
            async fn create_dir_all(&self, dir: &VfsPath) -> Result<()> {
                self.inner.create_dir_all(dir).await
            }
            async fn delete_file(&self, path: &VfsPath) -> Result<()> {
                self.inner.delete_file(path).await
            }
        }

        let share = test_dir("clock-share");
        let dir = test_dir("clock-core");
        let core = LekisCore::new(CoreConfig::for_tests(&dir), PlatformServices::in_memory())?;
        let inner_vfs: Arc<dyn Vfs> = Arc::new(lekis_vfs::local::LocalVfs::new(&share)?);
        let entered = Arc::new(Notify::new());
        let release = Arc::new(Notify::new());
        let slow_vfs: Arc<dyn Vfs> = Arc::new(DelayedListVfs {
            inner: inner_vfs,
            entered: entered.clone(),
            release: release.clone(),
            gate_once: std::sync::atomic::AtomicBool::new(true),
        });

        let sync_svc = core.sync();
        let sync_task = tokio::spawn(async move { sync_svc.sync_now(slow_vfs).await });

        // Wait until `sync_now` has cloned `s.clock` and entered async VFS I/O.
        entered.notified().await;

        // Advance the shared clock far into the future while sync I/O is in flight.
        let future_ms = now_ms() + 60_000;
        let local_tick = {
            let mut guard = core.services.clock.lock().unwrap();
            guard.tick(future_ms)
        };

        release.notify_one();
        sync_task.await.unwrap()?;

        // After sync finishes, the shared clock must still be >= local_tick and next tick strictly > local_tick.
        let after_last = core.services.clock.lock().unwrap().last().clone();
        assert!(
            after_last >= local_tick,
            "sync_now rolled back shared clock: after={after_last} < local={local_tick}"
        );
        let next_tick = core.services.clock.lock().unwrap().tick(now_ms());
        assert!(
            next_tick > local_tick,
            "subsequent tick must stay strictly monotonic: next={next_tick} <= local={local_tick}"
        );

        let _ = std::fs::remove_dir_all(&share);
        let _ = std::fs::remove_dir_all(&dir);
        Ok(())
    }

    #[tokio::test]
    async fn sync_source_isolates_sync_cursors_per_source_id() -> Result<()> {
        let share_1 = test_dir("iso-share-1");
        let share_2 = test_dir("iso-share-2");
        let dir_remote = test_dir("iso-remote");
        let dir_local = test_dir("iso-local");
        let remote = LekisCore::new(
            CoreConfig::for_tests(&dir_remote),
            PlatformServices::in_memory(),
        )?;
        let local = LekisCore::new(
            CoreConfig::for_tests(&dir_local),
            PlatformServices::in_memory(),
        )?;

        let make_src = |name: &str, path: &std::path::Path| SourceConfig {
            id: None,
            kind: SourceKind::Local,
            name: name.into(),
            addresses: vec![path.to_string_lossy().into_owned()],
            root_path: path.to_string_lossy().into_owned(),
            credential_ref: None,
            options: Default::default(),
            enabled: true,
        };
        let pad_source_ids = |core: &LekisCore, base_id: i64| {
            let lib = core.services.library.clone();
            async move {
                lib.write(move |c| {
                    c.execute(
                        "INSERT INTO source (id, kind, name, addresses_json, root_path, options_json, enabled, created_at)
                         VALUES (?1, 'local', 'pad', '[\"/tmp\"]', '', '{}', 0, 0)",
                        [base_id],
                    )
                    .map_err(|e| LekisError::internal(e.to_string()))?;
                    Ok(())
                })
                .await
            }
        };
        pad_source_ids(&remote, 9200).await?;
        pad_source_ids(&local, 9210).await?;

        let remote_sid_1 = remote.add_source(make_src("S1", &share_1)).await?;
        let remote_sid_2 = remote.add_source(make_src("S2", &share_2)).await?;
        let local_sid_1 = local.add_source(make_src("S1", &share_1)).await?;
        let local_sid_2 = local.add_source(make_src("S2", &share_2)).await?;

        // Remote writes an earlier op to share_2, then a later op to share_1.
        remote.create_playlist("From Share Two".into()).await?;
        remote.sync_source(remote_sid_2).await?;
        remote.create_playlist("From Share One".into()).await?;
        remote.sync_source(remote_sid_1).await?;

        // Local syncs share_1 first (higher HLC), then share_2 (lower HLC).
        // Per-source cursors ensure share_1 never advances share_2's cursor past its earlier op.
        let r1 = local.sync_source(local_sid_1).await?;
        assert!(r1.pulled >= 1);
        let r2 = local.sync_source(local_sid_2).await?;
        assert!(r2.pulled >= 1);

        let playlists = local.list_playlists().await?;
        assert!(playlists.iter().any(|p| p.name == "From Share One"));
        assert!(playlists.iter().any(|p| p.name == "From Share Two"));

        let cur_1 = local
            .services
            .library
            .sync_cursors_for_channel(&format!("nas-folder:{}", local_sid_1.0))
            .await?;
        let cur_2 = local
            .services
            .library
            .sync_cursors_for_channel(&format!("nas-folder:{}", local_sid_2.0))
            .await?;
        assert!(!cur_1.is_empty());
        assert!(!cur_2.is_empty());

        lekis_playback::vfs_access::uninstall(remote_sid_1);
        lekis_playback::vfs_access::uninstall(remote_sid_2);
        lekis_playback::vfs_access::uninstall(local_sid_1);
        lekis_playback::vfs_access::uninstall(local_sid_2);
        let _ = std::fs::remove_dir_all(&share_1);
        let _ = std::fs::remove_dir_all(&share_2);
        let _ = std::fs::remove_dir_all(&dir_remote);
        let _ = std::fs::remove_dir_all(&dir_local);
        Ok(())
    }

    #[tokio::test]
    async fn sync_source_migrates_legacy_nas_cursor_without_resurrecting_cleared_play_history(
    ) -> Result<()> {
        let share = test_dir("upgrade-share");
        let dir_remote = test_dir("upgrade-remote");
        let dir_local = test_dir("upgrade-local");
        let remote = LekisCore::new(
            CoreConfig::for_tests(&dir_remote),
            PlatformServices::in_memory(),
        )?;
        let local = LekisCore::new(
            CoreConfig::for_tests(&dir_local),
            PlatformServices::in_memory(),
        )?;

        let share_src = SourceConfig {
            id: None,
            kind: SourceKind::Local,
            name: "LegacyShare".into(),
            addresses: vec![share.to_string_lossy().into_owned()],
            root_path: share.to_string_lossy().into_owned(),
            credential_ref: None,
            options: Default::default(),
            enabled: true,
        };
        for (core, base_id) in [(&remote, 9300i64), (&local, 9310i64)] {
            core.services
                .library
                .write(move |c| {
                    c.execute(
                        "INSERT INTO source (id, kind, name, addresses_json, root_path, options_json, enabled, created_at)
                         VALUES (?1, 'local', 'pad', '[\"/tmp\"]', '', '{}', 0, 0)",
                        [base_id],
                    )
                    .map_err(|e| LekisError::internal(e.to_string()))?;
                    Ok(())
                })
                .await?;
        }

        let remote_sid = remote.add_source(share_src.clone()).await?;
        let local_sid = local.add_source(share_src).await?;

        let scanned = |sid: SourceId| lekis_library::ScannedFile {
            source_id: sid,
            path: "song.flac".into(),
            size: 1234,
            mtime_ms: 1000,
            tags: lekis_library::ScannedTags {
                title: "Upgrade Song".into(),
                artists: vec!["Artist".into()],
                album: Some("Album".into()),
                duration_ms: 180_000,
                mbid_recording: Some("11111111-2222-3333-4444-555555555555".into()),
                audio: Some(AudioProps {
                    codec: Codec::Flac,
                    sample_rate: 44100,
                    bit_depth: Some(16),
                    channels: 2,
                    bitrate_kbps: Some(900),
                }),
                ..Default::default()
            },
        };
        remote
            .services
            .library
            .upsert_scanned(vec![scanned(remote_sid)])
            .await?;
        local
            .services
            .library
            .upsert_scanned(vec![scanned(local_sid)])
            .await?;

        let remote_tid = remote
            .list_tracks(TrackQuery {
                sort: TrackSort::Title,
                offset: 0,
                limit: 10,
            })
            .await?[0]
            .id;
        let local_tid = local
            .list_tracks(TrackQuery {
                sort: TrackSort::Title,
                offset: 0,
                limit: 10,
            })
            .await?[0]
            .id;
        let local_track_uid = local.get_track(local_tid).await?.uid.0;

        // Simulate v1.10.2: remote records a play event and pushes; local syncs via legacy `"nas-folder"`
        // channel, configures `sync.source_id`, and then clears its play history.
        let vfs: Arc<dyn lekis_vfs::Vfs> = Arc::new(lekis_vfs::local::LocalVfs::new(&share)?);
        remote.record_play(remote_tid, 120_000).await?;
        remote.sync_now(vfs.clone()).await?;
        local.sync_now(vfs).await?;
        local
            .set_setting("sync.source_id".into(), local_sid.0.to_string())
            .await?;

        let count_before: i64 = local
            .services
            .library
            .read({
                let uid = local_track_uid.clone();
                move |c| {
                    c.query_row(
                        "SELECT play_count FROM user_state WHERE track_uid = ?1",
                        [uid],
                        |r| r.get(0),
                    )
                    .map_err(|e| LekisError::internal(e.to_string()))
                }
            })
            .await?;
        assert_eq!(count_before, 1);

        local.clear_play_history().await?;

        // Upgrade to v1.10.3: `sync_source(local_sid)` must migrate the legacy `"nas-folder"` cursor
        // into `nas-folder:<local_sid>` so cleared play history is NOT resurrected or double-counted.
        let report = local.sync_source(local_sid).await?;
        assert_eq!(report.pulled, 0);

        let (events_after, count_after): (i64, i64) = local
            .services
            .library
            .read({
                let uid = local_track_uid.clone();
                move |c| {
                    let ev: i64 = c
                        .query_row("SELECT COUNT(*) FROM play_event", [], |r| r.get(0))
                        .map_err(|e| LekisError::internal(e.to_string()))?;
                    let cnt: i64 = c
                        .query_row(
                            "SELECT play_count FROM user_state WHERE track_uid = ?1",
                            [uid],
                            |r| r.get(0),
                        )
                        .map_err(|e| LekisError::internal(e.to_string()))?;
                    Ok((ev, cnt))
                }
            })
            .await?;
        assert_eq!(events_after, 0, "cleared play history must stay cleared");
        assert_eq!(
            count_after, 1,
            "play_count must not double-count on upgrade"
        );

        let migrated = local
            .services
            .library
            .sync_cursors_for_channel(&format!("nas-folder:{}", local_sid.0))
            .await?;
        assert!(!migrated.is_empty());

        lekis_playback::vfs_access::uninstall(remote_sid);
        lekis_playback::vfs_access::uninstall(local_sid);
        let _ = std::fs::remove_dir_all(&share);
        let _ = std::fs::remove_dir_all(&dir_remote);
        let _ = std::fs::remove_dir_all(&dir_local);
        Ok(())
    }
}
