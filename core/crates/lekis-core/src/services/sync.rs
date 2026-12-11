//! 跨设备状态同步领域服务（共享基础设施层）。

use crate::{
    runtime::{run_on, Services},
    sync_engine, LekisCore,
};
use lekis_types::*;
use std::future::Future;
use std::sync::Arc;
use tokio::runtime::Handle;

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

    /// 手动跑一轮同步（SYN-01/02）。`share` 是 NAS 上共享目录的 Vfs。
    pub async fn sync_now(
        &self,
        share: Arc<dyn lekis_vfs::Vfs>,
    ) -> Result<sync_engine::SyncReport> {
        let s = self.services.clone();
        let channel = sync_engine::channel_for(share, &s.device_id.0);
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
        self.sync_now(vfs).await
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
    /// 手动跑一轮同步（SYN-01/02）。`share` 是 NAS 上共享目录的 Vfs。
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

    /// 连接 `lekis-node` HTTP 同步中枢跑一轮同步（SYN-04）。
    pub async fn sync_http(
        &self,
        base_url: String,
        token: Option<String>,
    ) -> Result<sync_engine::SyncReport> {
        self.sync().sync_http(base_url, token).await
    }
}
