//! 命名播放队列暂存（Issue #33：多队列 / 队列会话快照）DTO。

use super::{RepeatModeDto, ShuffleModeDto};

/// 一条命名队列暂存的轻量摘要（供首页快捷恢复架与队列切换器使用）。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct QueueStashSummaryDto {
    /// 暂存 ID。
    pub id: i64,
    /// 用户自定义名称。
    pub name: String,
    /// 队列内有效曲目总数。
    pub track_count: u32,
    /// 当前曲目在队列里的下标（0-based）。
    pub current_index: u32,
    /// 当前曲目已播进度（毫秒）。
    pub position_ms: u64,
    /// 随机模式。
    pub shuffle: ShuffleModeDto,
    /// 循环模式。
    pub repeat: RepeatModeDto,
    /// 当前曲目 ID（用于封面加载与区分电台/播客）。
    pub current_track_id: Option<i64>,
    /// 当前曲目标题。
    pub current_track_title: Option<String>,
    /// 当前曲目艺人 / 节目名。
    pub current_track_artist: Option<String>,
    /// 当前曲目总时长（毫秒；电台或未知时为 0）。
    pub current_track_duration_ms: u64,
    /// 当前曲目封面 ID（如有）。
    pub current_artwork_id: Option<i64>,
    /// 当前曲目是否有本地副本。
    pub current_track_is_local: bool,
    /// 是否为当前活跃播放队列所绑定的暂存。
    pub is_active: bool,
    /// 创建时间（Unix 毫秒）。
    pub created_at: i64,
    /// 最近使用 / 更新时间（Unix 毫秒）。
    pub updated_at: i64,
}

impl From<lekis_core::QueueStashItem> for QueueStashSummaryDto {
    fn from(item: lekis_core::QueueStashItem) -> Self {
        let s = item.summary;
        Self {
            id: s.id,
            name: s.name,
            track_count: s.track_count,
            current_index: s.current_index,
            position_ms: s.position_ms,
            shuffle: s.shuffle.into(),
            repeat: s.repeat.into(),
            current_track_id: s.current_track_id.map(|id| id.0),
            current_track_title: s.current_track_title,
            current_track_artist: s.current_track_artist,
            current_track_duration_ms: s.current_track_duration_ms,
            current_artwork_id: s.current_artwork_id.map(|id| id.0),
            current_track_is_local: s.current_track_is_local,
            is_active: item.is_active,
            created_at: s.created_at,
            updated_at: s.updated_at,
        }
    }
}

/// 切换命名队列暂存的结果。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SwitchQueueStashResultDto {
    /// 切换后激活的暂存最新摘要。
    pub stash: QueueStashSummaryDto,
    /// 目标暂存中因曲目已从资料库删除而被剔除的条目数。
    pub dropped_missing_tracks: u32,
    /// 切走前的队列是否为非空未保存队列（可通过 `stash_last_replaced_queue` 一键补存）。
    pub has_previous_unsaved: bool,
}

impl From<lekis_core::SwitchQueueStashResult> for SwitchQueueStashResultDto {
    fn from(r: lekis_core::SwitchQueueStashResult) -> Self {
        Self {
            stash: r.stash.into(),
            dropped_missing_tracks: r.dropped_missing_tracks,
            has_previous_unsaved: r.has_previous_unsaved,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use lekis_types::{ArtworkId, RepeatMode, ShuffleMode, TrackId};

    #[test]
    fn queue_stash_dtos_convert_losslessly() {
        let item = lekis_core::QueueStashItem {
            summary: lekis_core::QueueStashSummary {
                id: 7,
                name: "Mahler Symphonies".into(),
                track_count: 12,
                current_index: 3,
                position_ms: 95_400,
                shuffle: ShuffleMode::Smart,
                repeat: RepeatMode::All,
                current_track_id: Some(TrackId(42)),
                current_track_title: Some("Adagietto".into()),
                current_track_artist: Some("Vienna Philharmonic".into()),
                current_track_duration_ms: 540_000,
                current_artwork_id: Some(ArtworkId(9)),
                current_track_is_local: true,
                created_at: 1_000,
                updated_at: 2_000,
            },
            is_active: true,
        };
        let result = lekis_core::SwitchQueueStashResult {
            stash: item,
            dropped_missing_tracks: 1,
            has_previous_unsaved: true,
        };
        let dto = SwitchQueueStashResultDto::from(result);
        assert_eq!(dto.stash.id, 7);
        assert_eq!(dto.stash.name, "Mahler Symphonies");
        assert_eq!(dto.stash.track_count, 12);
        assert_eq!(dto.stash.current_index, 3);
        assert_eq!(dto.stash.position_ms, 95_400);
        assert_eq!(dto.stash.shuffle, ShuffleModeDto::Smart);
        assert_eq!(dto.stash.repeat, RepeatModeDto::All);
        assert_eq!(dto.stash.current_track_id, Some(42));
        assert_eq!(dto.stash.current_artwork_id, Some(9));
        assert!(dto.stash.is_active);
        assert_eq!(dto.dropped_missing_tracks, 1);
        assert!(dto.has_previous_unsaved);
    }
}
