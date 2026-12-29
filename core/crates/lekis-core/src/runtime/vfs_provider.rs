//! 实例注入的 VFS 提供器（替代全局 `vfs_access` 注册表）。
//!
//! - 持有 `Weak<Services>`，彻底消除 `Services ↔ VfsProvider` 循环强引用与进程级全局静态可变状态；
//! - 按 `SourceId` 维护细粒度异步单飞（singleflight）锁：并发请求同一 `SourceId` 时干净归并，
//!   **绝不**在持全局互斥锁期间执行数据库查询或打开 VFS；
//! - 缓存未命中时自动从 SQLite 读取已启用的文件系统音源并懒打开 VFS，确保绕过
//!   `Resolver::media_source` 的直播路径（`play_track_copy`、`play_source_files`、`stream_cache`、
//!   `connect/stream`、`unified`）永不报「音源连接未就绪」。

use crate::runtime::Services;
use async_trait::async_trait;
use lekis_playback::VfsProvider;
use lekis_types::{ErrorCode, LekisError, Result, SourceId};
use lekis_vfs::Vfs;
use std::collections::HashMap;
use std::sync::{Arc, Mutex, OnceLock, Weak};

/// `lekis-core` 侧的实例级 VFS 提供器。
#[derive(Default)]
pub(crate) struct CoreVfsProvider {
    services: OnceLock<Weak<Services>>,
    /// 按 `SourceId` 分配的异步单飞门控：外层 `std::sync::Mutex` 只做纳秒级 HashMap 查找，
    /// 绝不跨 `.await` 或持有到 `open_vfs` / SQLite 查询。
    source_locks: Mutex<HashMap<SourceId, Arc<tokio::sync::Mutex<()>>>>,
}

impl CoreVfsProvider {
    pub(crate) fn new() -> Self {
        Self::default()
    }

    /// 绑定所属 [`Services`] 的弱引用（在 `Arc::new(Services { ... })` 后调用一次）。
    pub(crate) fn bind(&self, services: Weak<Services>) {
        let _ = self.services.set(services);
    }

    fn upgrade_services(&self) -> Result<Arc<Services>> {
        self.services
            .get()
            .and_then(Weak::upgrade)
            .ok_or_else(|| LekisError::new(ErrorCode::Cancelled, "核心运行时已关闭"))
    }

    fn gate_for(&self, source_id: SourceId) -> Arc<tokio::sync::Mutex<()>> {
        let Ok(mut map) = self.source_locks.lock() else {
            return Arc::new(tokio::sync::Mutex::new(()));
        };
        map.entry(source_id)
            .or_insert_with(|| Arc::new(tokio::sync::Mutex::new(())))
            .clone()
    }

    async fn open_from_db(services: &Services, source_id: SourceId) -> Result<Arc<dyn Vfs>> {
        let source = services.library.get_source(source_id).await?;
        if !source.kind.is_filesystem() {
            return Err(LekisError::unsupported(format!(
                "音源「{}」不是文件系统音源",
                source.name
            )));
        }
        if !source.enabled {
            return Err(LekisError::unsupported(format!(
                "音源「{}」已停用",
                source.name
            )));
        }
        services.open_vfs(&source).map_err(|error| {
            LekisError::new(
                error.code,
                format!("无法连接音源「{}」：{}", source.name, error.message),
            )
        })
    }
}

const MAX_EPOCH_RETRIES: usize = 3;

#[async_trait]
impl VfsProvider for CoreVfsProvider {
    async fn get_vfs(&self, source_id: SourceId) -> Result<Arc<dyn Vfs>> {
        let services = self.upgrade_services()?;
        if let Some(vfs) = services.vfs_get(source_id) {
            return Ok(vfs);
        }
        let gate = self.gate_for(source_id);
        let _flight = gate.lock().await;
        for _ in 0..MAX_EPOCH_RETRIES {
            if let Some(vfs) = services.vfs_get(source_id) {
                return Ok(vfs);
            }
            let start_epoch = services.vfs_epoch(source_id);
            let vfs = Self::open_from_db(&services, source_id).await?;
            if let Some(installed) = services.vfs_put_for_epoch(source_id, start_epoch, vfs, false)
            {
                return Ok(installed);
            }
        }
        Err(LekisError::new(
            ErrorCode::Cancelled,
            "音源配置在连接过程中频繁变更，请重试",
        ))
    }

    async fn reopen_vfs(&self, source_id: SourceId) -> Result<Arc<dyn Vfs>> {
        let services = self.upgrade_services()?;
        let gate = self.gate_for(source_id);
        let _flight = gate.lock().await;
        for _ in 0..MAX_EPOCH_RETRIES {
            let start_epoch = services.vfs_epoch(source_id);
            let vfs = Self::open_from_db(&services, source_id).await?;
            // 仅在 epoch 未变更时原子覆盖安装，不覆盖更新后的配置/凭据或复活已删源。
            if let Some(installed) = services.vfs_put_for_epoch(source_id, start_epoch, vfs, true) {
                return Ok(installed);
            }
        }
        Err(LekisError::new(
            ErrorCode::Cancelled,
            "音源配置在重连过程中频繁变更，请重试",
        ))
    }

    async fn reopen_if_stale(
        &self,
        source_id: SourceId,
        stale: &Arc<dyn Vfs>,
    ) -> Result<Arc<dyn Vfs>> {
        let services = self.upgrade_services()?;
        let gate = self.gate_for(source_id);
        let _flight = gate.lock().await;
        for _ in 0..MAX_EPOCH_RETRIES {
            if let Some(current) = services.vfs_get(source_id) {
                if !Arc::ptr_eq(&current, stale) {
                    return Ok(current);
                }
            }
            let start_epoch = services.vfs_epoch(source_id);
            let vfs = Self::open_from_db(&services, source_id).await?;
            if let Some(installed) = services.vfs_put_for_epoch(source_id, start_epoch, vfs, true) {
                return Ok(installed);
            }
        }
        Err(LekisError::new(
            ErrorCode::Cancelled,
            "音源配置在重连过程中频繁变更，请重试",
        ))
    }

    fn evict(&self, source_id: SourceId) {
        if let Some(services) = self.services.get().and_then(Weak::upgrade) {
            services.vfs_bump_and_clear(source_id);
        }
        if let Ok(mut locks) = self.source_locks.lock() {
            if locks
                .get(&source_id)
                .is_some_and(|gate| Arc::strong_count(gate) == 1)
            {
                locks.remove(&source_id);
            }
        }
    }
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod tests {
    use super::*;
    use crate::{CoreConfig, LekisCore, PlatformServices};
    use lekis_types::{SourceConfig, SourceKind};
    use std::path::PathBuf;

    fn temp_root(tag: &str) -> PathBuf {
        let dir = std::env::temp_dir().join(format!(
            "lekis-core-vfs-provider-{tag}-{}-{}",
            std::process::id(),
            lekis_types::now_ms()
        ));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        dir
    }

    #[tokio::test]
    async fn core_vfs_provider_lazily_opens_and_coalesces_concurrent_callers() -> Result<()> {
        let root = temp_root("lazy-coalesce");
        let music = root.join("music");
        std::fs::create_dir_all(&music)?;
        let core = LekisCore::new(
            CoreConfig::for_tests(&root.join("core")),
            PlatformServices::in_memory(),
        )?;
        // 等待启动期后台 `list_sources` 预热完成，确保随后直接写入 DB 的音源不会被启动任务抢先预热。
        let _ = core
            .services
            .startup_vfs_ready
            .clone()
            .wait_for(|&ok| ok)
            .await;

        // 直接写入 DB，绕过 `register_vfs` 缓存，验证未预热时按需懒打开 + 单飞归并。
        let source_id = core
            .services
            .library
            .add_source(SourceConfig {
                id: None,
                kind: SourceKind::Local,
                name: "LazyLocal".into(),
                addresses: vec![music.to_string_lossy().into_owned()],
                root_path: String::new(),
                credential_ref: None,
                options: Default::default(),
                enabled: true,
            })
            .await?;
        assert!(core.services.vfs_get(source_id).is_none());

        let provider = core.services.vfs_provider.clone();
        let mut tasks = Vec::new();
        for _ in 0..8 {
            let p = provider.clone();
            tasks.push(tokio::spawn(async move { p.get_vfs(source_id).await }));
        }
        let mut instances = Vec::new();
        for t in tasks {
            instances.push(t.await.unwrap()?);
        }
        let first = &instances[0];
        for v in &instances[1..] {
            assert!(
                Arc::ptr_eq(first, v),
                "concurrent get_vfs calls for the same SourceId must coalesce to one VFS instance"
            );
        }

        // Concurrent `reopen_if_stale` against the same stale pointer must also coalesce cleanly.
        let stale = first.clone();
        let mut reopen_tasks = Vec::new();
        for _ in 0..6 {
            let p = provider.clone();
            let s = stale.clone();
            reopen_tasks.push(tokio::spawn(async move {
                p.reopen_if_stale(source_id, &s).await
            }));
        }
        let mut reopened = Vec::new();
        for t in reopen_tasks {
            reopened.push(t.await.unwrap()?);
        }
        let fresh = &reopened[0];
        assert!(!Arc::ptr_eq(&stale, fresh));
        for v in &reopened[1..] {
            assert!(
                Arc::ptr_eq(fresh, v),
                "concurrent reopen_if_stale calls must coalesce without thrashing connections"
            );
        }

        let _ = std::fs::remove_dir_all(&root);
        Ok(())
    }

    #[tokio::test]
    async fn core_vfs_provider_rejects_disabled_source() -> Result<()> {
        let root = temp_root("disabled");
        let music = root.join("music");
        std::fs::create_dir_all(&music)?;
        let core = LekisCore::new(
            CoreConfig::for_tests(&root.join("core")),
            PlatformServices::in_memory(),
        )?;

        let source_id = core
            .services
            .library
            .add_source(SourceConfig {
                id: None,
                kind: SourceKind::Local,
                name: "DisabledLocal".into(),
                addresses: vec![music.to_string_lossy().into_owned()],
                root_path: String::new(),
                credential_ref: None,
                options: Default::default(),
                enabled: false,
            })
            .await?;

        let vfs_arc = core
            .services
            .vfs_provider
            .get_vfs(source_id)
            .await
            .err()
            .expect("disabled source must fail");
        assert_eq!(vfs_arc.code, ErrorCode::Unsupported);

        let _ = std::fs::remove_dir_all(&root);
        Ok(())
    }

    #[tokio::test]
    async fn core_vfs_provider_evict_bumps_epoch_and_blocks_stale_install() -> Result<()> {
        let root = temp_root("epoch-fence");
        let music = root.join("music");
        std::fs::create_dir_all(&music)?;
        let core = LekisCore::new(
            CoreConfig::for_tests(&root.join("core")),
            PlatformServices::in_memory(),
        )?;
        let _ = core
            .services
            .startup_vfs_ready
            .clone()
            .wait_for(|&ok| ok)
            .await;

        let source_id = core
            .services
            .library
            .add_source(SourceConfig {
                id: None,
                kind: SourceKind::Local,
                name: "EpochLocal".into(),
                addresses: vec![music.to_string_lossy().into_owned()],
                root_path: String::new(),
                credential_ref: None,
                options: Default::default(),
                enabled: true,
            })
            .await?;

        let start_epoch = core.services.vfs_epoch(source_id);
        let stale_vfs = core.services.vfs_provider.get_vfs(source_id).await?;
        assert!(core.services.vfs_get(source_id).is_some());

        // Simulate concurrent update_source / remove_source / set_credential calling evict().
        core.services.vfs_provider.evict(source_id);
        assert!(core.services.vfs_epoch(source_id) > start_epoch);
        assert!(core.services.vfs_get(source_id).is_none());

        // A stale in-flight open holding `start_epoch` must NOT overwrite or resurrect the slot.
        assert!(core
            .services
            .vfs_put_for_epoch(source_id, start_epoch, stale_vfs.clone(), true)
            .is_none());
        assert!(core.services.vfs_get(source_id).is_none());

        // Installing under the current epoch succeeds.
        let current_epoch = core.services.vfs_epoch(source_id);
        assert!(core
            .services
            .vfs_put_for_epoch(source_id, current_epoch, stale_vfs, false)
            .is_some());
        assert!(core.services.vfs_get(source_id).is_some());

        let _ = std::fs::remove_dir_all(&root);
        Ok(())
    }
}
