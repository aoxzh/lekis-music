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
                *guard = clock;
            }
            Ok(report)
        })
        .await
    }

    /// 用某个文件系统音源指向的共享目录跑一轮同步。
    ///
    /// 便利版 `sync_now`：音源必须在数据库里，凭据从平台钥匙串取。
    pub async fn sync_source(&self, source_id: SourceId) -> Result<sync_engine::SyncReport> {
        let vfs = self.open_sync_vfs(source_id).await?;
        self.sync_now(vfs).await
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
                *guard = clock;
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
}
