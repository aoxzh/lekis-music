//! 输出写入故障判定（Bug #11）。
//!
//! 直出后端（Linux ALSA `hw:` 等）在设备被永久移除（如 USB DAC 拔出，`ENODEV`）时，
//! 写入会一直失败且无法恢复。如果每次失败后立即回到 `source.fill`，音频线程会在
//! 零退避的紧循环里空转、占满一个 CPU 核心并把环形缓冲 / 队列飞快耗尽。
//!
//! [`WriteFaultTracker`] 是一个与平台无关的小状态机：记录连续失败次数，
//! 在「恢复与重新 prepare 都失败」或「连续失败过多」时判定设备已故障，
//! 后端据此停止消费样本、阻塞等待 `Stop`。放在独立模块里，这样所有平台都能跑单元测试。

#![cfg_attr(not(target_os = "linux"), allow(dead_code))]

use std::time::Duration;

/// 允许的连续写入失败次数；超过即视为设备已永久丢失。
pub(crate) const MAX_CONSECUTIVE_WRITE_FAILURES: u32 = 8;

/// 可恢复失败之后的退避时长，避免在 `try_recover` 成功但写入仍失败时空转。
pub(crate) const RECOVERED_FAILURE_BACKOFF: Duration = Duration::from_millis(5);

/// 一次写入失败后的恢复结果。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum RecoveryResult {
    /// `try_recover` 成功（如 underrun `EPIPE` / 挂起 `ESTRPIPE`）。
    Recovered,
    /// `try_recover` 失败，但随后 `prepare()` 成功。
    Reprepared,
    /// `try_recover` 与 `prepare()` 都失败：设备已不可用。
    Unrecoverable,
}

/// 写入失败后的下一步动作。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum FaultAction {
    /// 短暂退避后继续写入当前块。
    Retry,
    /// 放弃当前块，回到外层循环（短暂退避后再取下一块）。
    SkipChunk,
    /// 设备已故障：停止消费样本，等待 `Stop`。
    Faulted,
}

/// 连续写入失败计数器。
#[derive(Debug, Default)]
pub(crate) struct WriteFaultTracker {
    consecutive_failures: u32,
    faulted: bool,
}

impl WriteFaultTracker {
    /// 新建（无故障）。
    pub(crate) fn new() -> Self {
        Self::default()
    }

    /// 写入成功：清零连续失败计数。
    pub(crate) fn on_success(&mut self) {
        if !self.faulted {
            self.consecutive_failures = 0;
        }
    }

    /// 写入失败：根据恢复结果决定下一步。一旦判定故障就保持故障状态。
    pub(crate) fn on_failure(&mut self, recovery: RecoveryResult) -> FaultAction {
        if self.faulted {
            return FaultAction::Faulted;
        }
        self.consecutive_failures = self.consecutive_failures.saturating_add(1);
        let action = match recovery {
            RecoveryResult::Unrecoverable => FaultAction::Faulted,
            _ if self.consecutive_failures >= MAX_CONSECUTIVE_WRITE_FAILURES => {
                FaultAction::Faulted
            }
            RecoveryResult::Recovered => FaultAction::Retry,
            RecoveryResult::Reprepared => FaultAction::SkipChunk,
        };
        if action == FaultAction::Faulted {
            self.faulted = true;
        }
        action
    }

    /// 是否已判定设备故障。
    pub(crate) fn is_faulted(&self) -> bool {
        self.faulted
    }

    /// 当前连续失败次数。
    pub(crate) fn consecutive_failures(&self) -> u32 {
        self.consecutive_failures
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn unrecoverable_failure_faults_immediately() {
        let mut t = WriteFaultTracker::new();
        assert_eq!(
            t.on_failure(RecoveryResult::Unrecoverable),
            FaultAction::Faulted
        );
        assert!(t.is_faulted());
        // 故障是粘性的：成功回调也不能清除，后续失败继续报告故障。
        t.on_success();
        assert!(t.is_faulted());
        assert_eq!(
            t.on_failure(RecoveryResult::Recovered),
            FaultAction::Faulted
        );
    }

    #[test]
    fn transient_failures_are_retried_and_reset_on_success() {
        let mut t = WriteFaultTracker::new();
        assert_eq!(t.on_failure(RecoveryResult::Recovered), FaultAction::Retry);
        assert_eq!(
            t.on_failure(RecoveryResult::Reprepared),
            FaultAction::SkipChunk
        );
        assert_eq!(t.consecutive_failures(), 2);
        t.on_success();
        assert_eq!(t.consecutive_failures(), 0);
        assert!(!t.is_faulted());
    }

    #[test]
    fn repeated_recoverable_failures_eventually_fault() {
        let mut t = WriteFaultTracker::new();
        for _ in 1..MAX_CONSECUTIVE_WRITE_FAILURES {
            assert_ne!(
                t.on_failure(RecoveryResult::Recovered),
                FaultAction::Faulted
            );
        }
        assert_eq!(
            t.on_failure(RecoveryResult::Recovered),
            FaultAction::Faulted
        );
        assert!(t.is_faulted());
    }
}
