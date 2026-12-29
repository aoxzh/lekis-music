//! 活跃扫描取消句柄与 RAII 守卫（保证终态事件严格至多发出一次）。

use crate::events::EventBus;
use crate::runtime::watchers::{release_watcher_scan, try_claim_watcher_scan};
use crate::runtime::Services;
use lekis_types::{CoreEvent, ErrorCode, LekisError, LibraryScope, SourceId};
use std::sync::Arc;

/// 一次活跃扫描的取消句柄：原子标记 + 即时异步唤醒通知。
#[derive(Debug, Default)]
pub(crate) struct ScanCancelHandle {
    pub(crate) flag: Arc<std::sync::atomic::AtomicBool>,
    pub(crate) notify: Arc<tokio::sync::Notify>,
}

impl ScanCancelHandle {
    pub(crate) fn new() -> Arc<Self> {
        Arc::new(Self {
            flag: Arc::new(std::sync::atomic::AtomicBool::new(false)),
            notify: Arc::new(tokio::sync::Notify::new()),
        })
    }

    /// 置取消位并立即唤醒所有挂起在 VFS / 网络 IO 上的等待者。
    pub(crate) fn cancel(&self) {
        self.flag.store(true, std::sync::atomic::Ordering::Release);
        self.notify.notify_waiters();
    }

    pub(crate) fn is_cancelled(&self) -> bool {
        self.flag.load(std::sync::atomic::Ordering::Acquire)
    }
}

pub(crate) type ScanCancelMap =
    Arc<std::sync::Mutex<std::collections::HashMap<SourceId, Arc<ScanCancelHandle>>>>;

/// 活跃扫描的 RAII 守卫：
/// - 任何退出路径（正常完成、用户取消、IO 失败、任务 panic/abort）都会在 Drop 时清理 `scan_cancels`；
/// - 保证终态事件（`ScanFinished` / `ScanFailed`）严格在扫后封面与侧车回填完成后至多发出一次；
/// - 若已被同 `source_id` 的新扫描接管，旧扫描静默退出，绝不误发终态事件覆盖新扫描进度。
pub(crate) struct ScanGuard {
    cancels: ScanCancelMap,
    events: EventBus,
    source_id: SourceId,
    handle: Arc<ScanCancelHandle>,
    terminal_emitted: bool,
}

impl ScanGuard {
    /// 登记一次新的主动扫描；若同 `source_id` 已有活跃扫描则先取消旧句柄再接管槽位。
    pub(crate) fn register_replacing(
        cancels: ScanCancelMap,
        events: EventBus,
        source_id: SourceId,
    ) -> Self {
        let handle = ScanCancelHandle::new();
        if let Ok(mut map) = cancels.lock() {
            if let Some(prev) = map.insert(source_id, handle.clone()) {
                prev.cancel();
            }
        }
        Self {
            cancels,
            events,
            source_id,
            handle,
            terminal_emitted: false,
        }
    }

    /// 尝试为后台监听扫描认领槽位；若该音源已有活跃扫描进行中返回 `None`。
    pub(crate) fn try_claim_if_idle(
        cancels: ScanCancelMap,
        events: EventBus,
        source_id: SourceId,
    ) -> Option<Self> {
        let handle = try_claim_watcher_scan(&cancels, source_id)?;
        Some(Self {
            cancels,
            events,
            source_id,
            handle,
            terminal_emitted: false,
        })
    }

    pub(crate) fn handle(&self) -> &Arc<ScanCancelHandle> {
        &self.handle
    }

    pub(crate) fn cancel_flag(&self) -> Arc<std::sync::atomic::AtomicBool> {
        self.handle.flag.clone()
    }

    pub(crate) fn cancel_notify(&self) -> Arc<tokio::sync::Notify> {
        self.handle.notify.clone()
    }

    pub(crate) fn is_cancelled(&self) -> bool {
        self.handle.is_cancelled()
    }

    fn release_if_owner(&self) -> bool {
        release_watcher_scan(&self.cancels, self.source_id, &self.handle)
    }

    /// 释放槽位并发送终态 `ScanFinished`（仅当本任务仍是该音源的当前扫描所有者）。
    pub(crate) fn finish(&mut self, added: u64, updated: u64, removed: u64) {
        if self.terminal_emitted {
            return;
        }
        self.terminal_emitted = true;
        if self.release_if_owner() {
            self.events.emit(CoreEvent::ScanFinished {
                source_id: self.source_id,
                added,
                updated,
                removed,
            });
        }
    }

    /// 释放槽位并发送终态 `ScanFailed(Cancelled)`（若已被新扫描接管则静默跳过）。
    pub(crate) fn cancel_finished(&mut self, detail: String, emit_catalog_changed: bool) {
        if self.terminal_emitted {
            return;
        }
        self.terminal_emitted = true;
        if self.release_if_owner() {
            self.events.emit(CoreEvent::ScanFailed {
                source_id: self.source_id,
                code: ErrorCode::Cancelled,
                detail,
            });
            if emit_catalog_changed {
                self.events.emit(CoreEvent::LibraryChanged {
                    scope: LibraryScope::Catalog,
                });
            }
        }
    }

    /// 释放槽位、持久化错误并发送终态 `ScanFailed`。
    pub(crate) async fn fail(&mut self, services: &Services, error: &LekisError) {
        if self.terminal_emitted {
            return;
        }
        self.terminal_emitted = true;
        if self.release_if_owner() {
            services.scan_failed(self.source_id, error).await;
        }
    }

    /// 释放槽位并仅推送 `ScanFailed` 事件（用于不覆写持久化错误字段的后台监听扫描）。
    pub(crate) fn fail_event_only(&mut self, code: ErrorCode, detail: String) {
        if self.terminal_emitted {
            return;
        }
        self.terminal_emitted = true;
        if self.release_if_owner() {
            self.events.emit(CoreEvent::ScanFailed {
                source_id: self.source_id,
                code,
                detail,
            });
        }
    }
}

impl Drop for ScanGuard {
    fn drop(&mut self) {
        let was_owner = self.release_if_owner();
        if was_owner && !self.terminal_emitted {
            let (code, detail) = if self.handle.is_cancelled() {
                (ErrorCode::Cancelled, "scan cancelled".to_string())
            } else {
                (
                    ErrorCode::Internal,
                    "scan task aborted unexpectedly".to_string(),
                )
            };
            self.events.emit(CoreEvent::ScanFailed {
                source_id: self.source_id,
                code,
                detail,
            });
        }
    }
}
