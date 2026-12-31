//! 按领域隔离的核心服务层。
//!
//! 架构分层：
//! - **共享基础设施服务**：[`SourceService`]、[`SyncService`]、[`CastService`]、[`PluginService`]；
//! - **音乐领域服务**：[`LibraryService`]、[`PlaybackService`]；
//! - **播客 / 有声领域服务**：[`PodcastService`]。
//!
//! 所有服务都只是轻量的 `(Handle, Arc<Services>)` 或引用视图，由 [`crate::LekisCore`] 统一装配。

pub mod cast;
pub mod library;
pub mod playback;
pub mod plugin;
pub mod podcast;
pub mod source;
pub mod sync;

pub use cast::CastService;
pub use library::enrich::ArtworkChange;
pub use library::{DeleteLocalTrackResult, LibraryService, LocalTrackFileInfo, TrackStreamMeta};
pub use playback::{PlaybackService, QueueStashItem, SwitchQueueStashResult};
pub use plugin::PluginService;
pub use podcast::PodcastService;
pub use source::{SourceService, TrackSourceInfo};
pub use sync::{SyncCompactionReport, SyncService, SYNC_E2EE_PASSPHRASE_CREDENTIAL_KEY};
