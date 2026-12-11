//! 核心事件流 DTO。

#[allow(unused_imports)]
use super::*;
#[allow(unused_imports)]
use lekis_types as t;
#[allow(unused_imports)]
use lekis_types::{
    LibraryScope, PlaybackState, RepeatMode, ScanPhase, ShuffleMode, SourceKind, SyncState,
    TrackSort,
};
#[allow(unused_imports)]
use std::collections::HashMap;
#[allow(unused_imports)]
use std::path::PathBuf;

// ---------------------------------------------------------------------------
// 事件
// ---------------------------------------------------------------------------

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ScanPhaseDto {
    Walking,
    ReadingTags,
    Artwork,
    WritingSharedIndex,
}

mirror_enum!(ScanPhaseDto <=> ScanPhase { Walking, ReadingTags, Artwork, WritingSharedIndex });

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum LibraryScopeDto {
    Catalog,
    Playlists,
    UserState,
    Sources,
}

mirror_enum!(LibraryScopeDto <=> LibraryScope { Catalog, Playlists, UserState, Sources });

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SyncStateDto {
    Idle,
    Syncing,
    Unavailable,
}

mirror_enum!(SyncStateDto <=> SyncState { Idle, Syncing, Unavailable });

#[derive(Debug, Clone)]
pub enum CoreEventDto {
    PlaybackChanged {
        state: PlaybackStateDto,
        track_id: Option<i64>,
        position_ms: u64,
        duration_ms: u64,
    },
    PositionTick {
        position_ms: u64,
        buffered_ms: u64,
    },
    QueueChanged {
        length: u32,
        current_index: Option<u32>,
    },
    ScanProgress {
        source_id: i64,
        phase: ScanPhaseDto,
        done: u64,
        total: Option<u64>,
    },
    ScanFinished {
        source_id: i64,
        added: u64,
        updated: u64,
        removed: u64,
    },
    LibraryChanged {
        scope: LibraryScopeDto,
    },
    EnrichQueueChanged {
        pending: u32,
    },
    /// 批量元数据补全实时进度。
    EnrichProgress {
        completed: u32,
        total: u32,
        auto_applied: u32,
        queued: u32,
        current_title: Option<String>,
        done: bool,
        cancelled: bool,
    },
    SyncStatus {
        state: SyncStateDto,
    },
    SourceReachability {
        source_id: i64,
        reachable: bool,
    },
    /// 后台扫描 / 服务器同步失败（`start_scan` 已返回成功，失败只能靠这个事件通知）。
    ScanFailed {
        source_id: i64,
        /// 错误类别（UI 据此显示本地化提示）。
        kind: crate::api::error::ErrorKind,
        /// 给开发者看的详情（不直接展示给用户）。
        detail: String,
    },
    /// 循环 / 随机 / 音量 / 预解析下一首 变了。
    PlaybackOptionsChanged {
        repeat: RepeatModeDto,
        shuffle: ShuffleModeDto,
        volume: f32,
        gapless: bool,
    },
    /// 离线下载进度。
    OfflineProgress {
        track_id: i64,
        downloaded: u64,
        total: Option<u64>,
    },
    /// 离线下载状态变了。
    OfflineChanged {
        track_id: i64,
        state: OfflineStateDto,
        error: Option<String>,
    },
    /// 离线下载记录被删除。
    OfflineRemoved {
        track_id: i64,
    },
}

impl From<t::CoreEvent> for CoreEventDto {
    fn from(e: t::CoreEvent) -> Self {
        use t::CoreEvent as E;
        match e {
            E::PlaybackChanged {
                state,
                track_id,
                position_ms,
                duration_ms,
            } => Self::PlaybackChanged {
                state: state.into(),
                track_id: track_id.map(|t| t.0),
                position_ms,
                duration_ms,
            },
            E::PositionTick {
                position_ms,
                buffered_ms,
            } => Self::PositionTick {
                position_ms,
                buffered_ms,
            },
            E::QueueChanged {
                length,
                current_index,
            } => Self::QueueChanged {
                length,
                current_index,
            },
            E::ScanProgress {
                source_id,
                phase,
                done,
                total,
            } => Self::ScanProgress {
                source_id: source_id.0,
                phase: phase.into(),
                done,
                total,
            },
            E::ScanFinished {
                source_id,
                added,
                updated,
                removed,
            } => Self::ScanFinished {
                source_id: source_id.0,
                added,
                updated,
                removed,
            },
            E::LibraryChanged { scope } => Self::LibraryChanged {
                scope: scope.into(),
            },
            E::EnrichQueueChanged { pending } => Self::EnrichQueueChanged { pending },
            E::EnrichProgress {
                completed,
                total,
                auto_applied,
                queued,
                current_title,
                done,
                cancelled,
            } => Self::EnrichProgress {
                completed,
                total,
                auto_applied,
                queued,
                current_title,
                done,
                cancelled,
            },
            E::SyncStatus { state } => Self::SyncStatus {
                state: state.into(),
            },
            E::SourceReachability {
                source_id,
                reachable,
            } => Self::SourceReachability {
                source_id: source_id.0,
                reachable,
            },
            E::ScanFailed {
                source_id,
                code,
                detail,
            } => Self::ScanFailed {
                source_id: source_id.0,
                kind: code.into(),
                detail,
            },
            E::PlaybackOptionsChanged {
                repeat,
                shuffle,
                volume,
                gapless,
            } => Self::PlaybackOptionsChanged {
                repeat: repeat.into(),
                shuffle: shuffle.into(),
                volume,
                gapless,
            },
            E::OfflineProgress {
                track_id,
                downloaded,
                total,
            } => Self::OfflineProgress {
                track_id: track_id.0,
                downloaded,
                total,
            },
            E::OfflineChanged {
                track_id,
                state,
                error,
            } => Self::OfflineChanged {
                track_id: track_id.0,
                state: state.into(),
                error,
            },
            E::OfflineRemoved { track_id } => Self::OfflineRemoved {
                track_id: track_id.0,
            },
        }
    }
}
