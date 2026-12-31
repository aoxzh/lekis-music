//! Lekis 资料库。
//!
//! - 一个专用写线程串行执行所有写操作（[`Library::write`]）；
//! - 多个只读连接处理查询（[`Library::read`]），WAL 模式下读写互不阻塞；
//! - 表结构只能通过 `migrations/` 下的迁移文件修改。
//!
//! **数据库文件必须在本机**，不能放在网络共享上。

#![cfg_attr(test, allow(clippy::unwrap_used, clippy::expect_used, clippy::panic))]

mod artwork;
mod autoplay;
mod backup;
mod browse;
mod catalog;
mod connect_lookup;
mod db;
mod enrich_queue;
mod external_playlist_import;
mod folders;
mod library_health;
mod listening;
mod lyrics;
mod migrations;
pub mod normalize;
mod offline;
mod playback_state;
mod playlist_io;
mod playlists;
mod podcast;
mod position;
mod queue_stash;
mod radio;
mod remote;
mod scanned;
mod search;
mod settings;
mod smart;
mod sources;
mod stream_cache;
mod sync;
mod tag_edit;
mod tracks;
mod unified;

pub use artwork::{cache_relative_path, ArtworkCandidate, ArtworkCandidateCursor, ArtworkRow};
pub use autoplay::{AUTOPLAY_MAX_LIMIT, AUTOPLAY_RECENT_PLAYS};
pub use backup::{
    export_all_playlists_m3u, export_full_backup, import_full_backup, BackupPlayEvent,
    BackupPlaylist, BackupPlaylistFolder, BackupPlaylistItem, BackupRestoreReport,
    BackupTrackOverlay, BackupUserState, FullBackupDocument, FULL_BACKUP_VERSION,
};
pub use browse::{ComposerCount, DecadeCount, LetterOffset};
pub use db::{DbResultExt, Library};
pub use enrich_queue::{EnrichCandidateRow, NewEnrichCandidate};
pub use external_playlist_import::{
    parse_external_playlists, ExternalPlaylist, ExternalPlaylistFormat,
    ExternalPlaylistImportReport, ExternalTrackItem,
};
pub use folders::{normalize_folder_path, FolderEntry, FolderListing, FolderRoot};
pub use library_health::{
    analyze_lossless_file, analyze_pcm_spectrum, DuplicateGroup, DuplicateTrack, FileHealthUpdate,
    HealthIssueKind, HealthScanFile, LibraryHealthEntry, LibraryHealthSummary, SpectralAnalysis,
    DUPLICATE_DURATION_TOLERANCE_MS,
};
pub use listening::{
    AlbumListening, ArtistListening, ListeningBucket, ListeningSummary, TrackListening,
};
pub use lyrics::{LyricSearchVersion, LyricsRow, LyricsTranslationRow};
pub use offline::{OfflineDownload, OfflineStats};
pub use playback_state::PlaybackStateRow;
pub use playlist_io::{parse_m3u, M3uEntry, PlaylistImportReport};
pub use playlists::{
    Playlist, PlaylistEntry, PlaylistFolder, PlaylistItem, PlaylistItemPager, PlaylistKind,
};
pub use podcast::MAX_EPISODES_PER_FEED;
pub use queue_stash::{
    QueueStashData, QueueStashSummary, QueueStashWriteInput, MAX_QUEUE_STASHES,
    MAX_QUEUE_STASH_NAME_CHARS,
};
pub use remote::{RemoteTrackRow, RemoteUpsertStats};
pub use scanned::{
    quality_score, CatalogIdentity, CueTrackSlice, DisambiguationScope, ScannedFile, ScannedTags,
    SidecarHydrateTarget, UpsertStats,
};
pub use smart::{AllowedColumns, Rule, RuleField, RuleGroup, RuleOp, RuleValue, SmartRules};
pub use sources::SourceInfo;
pub use stream_cache::{StreamCacheEntry, StreamCacheStats};
pub use sync::OutboxEntry;
pub use tag_edit::{
    backup_path_for, set_tag_backup_dir, write_export_tags, BatchTagWriteItem, TagBackup,
    TagWriteResult, TAG_BACKUP_SUFFIX, TAG_BACKUP_VERSION,
};
pub use tracks::{TrackContext, TrackFile, TrackUserState};
pub use unified::{
    FingerprintCandidate, LocalTrackFileCopy, TrackSourceEntry, UnifiedAutoMergeStats,
};
