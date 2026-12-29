//! 本地音频标签编辑与写回（LIB-13 / ENR-08）。
//!
//! 拆分为职责清晰的子模块：
//! - [`db_ops`]：数据库覆盖层 CRUD、本地文件源解析、批量写回协调与基础表同步；
//! - [`file_io`]：基于 `lofty` 的原子文件标签读写、缓存备份与回滚恢复、导出标签写入。

mod db_ops;
mod file_io;

#[cfg(test)]
mod tests;

pub use file_io::{backup_path_for, write_export_tags};

use lekis_types::{ErrorCode, TrackId, TrackTagOverrides};
use lofty::tag::{ItemKey, ItemValue, Tag, TagItem};
use serde::{Deserialize, Serialize};
use std::path::{Path, PathBuf};

/// 备份 JSON 的格式版本。以后字段有变化时递增，旧版本仍然能读。
pub const TAG_BACKUP_VERSION: u32 = 1;

/// 备份文件的后缀（默认写入应用缓存/临时目录，不污染用户音乐目录）。
pub const TAG_BACKUP_SUFFIX: &str = ".lekis-tags-backup.json";

/// 自动清理标签备份的最长保留时间（30 天）。
pub(super) const BACKUP_MAX_AGE_SECS: u64 = 30 * 86_400;

/// 缓存目录中最多保留的备份文件数（超出时清理最旧文件）。
pub(super) const BACKUP_MAX_FILES: usize = 500;

/// 单个标签文本字段的最大长度。防手滑把整个文件贴进标签。
pub(super) const MAX_FIELD_CHARS: usize = 4096;

/// 应用缓存中的标签备份目录（由核心启动时通过 [`set_tag_backup_dir`] 配置）。
static TAG_BACKUP_DIR: std::sync::RwLock<Option<PathBuf>> = std::sync::RwLock::new(None);

/// 设置标签写回备份的存放目录（例如 `<cache_dir>/tag-backups`）。
///
/// 未显式设置时回退到系统临时目录下的 `lekis-tag-backups`，绝不污染用户音乐文件夹。
pub fn set_tag_backup_dir(dir: PathBuf) {
    if let Ok(mut slot) = TAG_BACKUP_DIR.write() {
        *slot = Some(dir);
    }
}

pub(super) fn effective_backup_dir() -> PathBuf {
    if let Ok(slot) = TAG_BACKUP_DIR.read() {
        if let Some(dir) = slot.as_ref() {
            return dir.clone();
        }
    }
    std::env::temp_dir().join("lekis-tag-backups")
}

/// FNV-1a 64-bit 哈希，用于给不同目录的同名音频生成无碰撞备份文件名。
pub(super) fn path_hash64(path: &Path) -> u64 {
    let mut hash: u64 = 0xcbf2_9ce4_8422_2325;
    for byte in path.to_string_lossy().as_bytes() {
        hash ^= u64::from(*byte);
        hash = hash.wrapping_mul(0x0000_0100_0000_01b3);
    }
    hash
}

/// 一次成功写回的结果。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct TagWriteResult {
    /// 曲目 ID。
    pub track_id: TrackId,
    /// 被修改的音频文件绝对路径。
    pub file_path: String,
    /// 备份文件路径。
    pub backup_path: String,
    /// 实际写入的字段（`title`、`artist`……）。
    pub fields: Vec<String>,
}

/// 批量写回时的一项结果。失败不会中断其余曲目。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct BatchTagWriteItem {
    /// 曲目 ID。
    pub track_id: TrackId,
    /// 成功时的结果。
    pub result: Option<TagWriteResult>,
    /// 失败时的错误码。
    pub error_code: Option<ErrorCode>,
    /// 失败时的详情（给开发者看）。
    pub error: Option<String>,
}

/// 备份文件里保存的原标签快照。
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct TagBackup {
    /// 格式版本。
    pub version: u32,
    /// 备份时间（Unix 毫秒）。
    pub created_at_ms: i64,
    /// 音频文件路径（写备份时的绝对路径）。
    pub file_path: String,
    /// 写备份时的文件大小。
    pub file_size: u64,
    /// 写备份时的 mtime（Unix 毫秒；平台拿不到时为 0）。
    pub file_mtime_ms: i64,
    /// 原标签快照。
    pub tags: TrackTagOverrides,
}

/// 本地文件源里的一个可写目标。
#[derive(Debug, Clone)]
pub(super) struct LocalTagTarget {
    pub(super) file_id: i64,
    pub(super) path: PathBuf,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(super) enum TagField {
    Title,
    Artist,
    Album,
    AlbumArtist,
    TrackNo,
    DiscNo,
    Year,
    Genre,
    Comment,
    Composer,
    Lyricist,
    MusicBrainzTrackId,
    MusicBrainzAlbumId,
}

pub(super) const FIELDS: [TagField; 13] = [
    TagField::Title,
    TagField::Artist,
    TagField::Album,
    TagField::AlbumArtist,
    TagField::TrackNo,
    TagField::DiscNo,
    TagField::Year,
    TagField::Genre,
    TagField::Comment,
    TagField::Composer,
    TagField::Lyricist,
    TagField::MusicBrainzTrackId,
    TagField::MusicBrainzAlbumId,
];

impl TagField {
    pub(super) fn key(self) -> &'static str {
        match self {
            Self::Title => "title",
            Self::Artist => "artist",
            Self::Album => "album",
            Self::AlbumArtist => "album_artist",
            Self::TrackNo => "track_no",
            Self::DiscNo => "disc_no",
            Self::Year => "year",
            Self::Genre => "genre",
            Self::Comment => "comment",
            Self::Composer => "composer",
            Self::Lyricist => "lyricist",
            Self::MusicBrainzTrackId => "musicbrainz_track_id",
            Self::MusicBrainzAlbumId => "musicbrainz_album_id",
        }
    }

    pub(super) fn value(self, values: &TrackTagOverrides) -> Option<&str> {
        match self {
            Self::Title => values.title.as_deref(),
            Self::Artist => values.artist.as_deref(),
            Self::Album => values.album.as_deref(),
            Self::AlbumArtist => values.album_artist.as_deref(),
            Self::TrackNo => values.track_no.map(|_| ""),
            Self::DiscNo => values.disc_no.map(|_| ""),
            Self::Year => values.year.map(|_| ""),
            Self::Genre => values.genre.as_deref(),
            Self::Comment => values.comment.as_deref(),
            Self::Composer => values.composer.as_deref(),
            Self::Lyricist => values.lyricist.as_deref(),
            Self::MusicBrainzTrackId => values.musicbrainz_track_id.as_deref(),
            Self::MusicBrainzAlbumId => values.musicbrainz_album_id.as_deref(),
        }
    }

    pub(super) fn is_set(self, values: &TrackTagOverrides) -> bool {
        match self {
            Self::TrackNo => values.track_no.is_some(),
            Self::DiscNo => values.disc_no.is_some(),
            Self::Year => values.year.is_some(),
            _ => self.value(values).is_some(),
        }
    }

    fn read_keys(self) -> &'static [ItemKey] {
        match self {
            Self::Title => &[ItemKey::TrackTitle],
            Self::Artist => &[ItemKey::TrackArtist, ItemKey::TrackArtists],
            Self::Album => &[ItemKey::AlbumTitle],
            Self::AlbumArtist => &[ItemKey::AlbumArtist, ItemKey::AlbumArtists],
            Self::TrackNo => &[ItemKey::TrackNumber],
            Self::DiscNo => &[ItemKey::DiscNumber],
            Self::Year => &[ItemKey::RecordingDate, ItemKey::Year],
            Self::Genre => &[ItemKey::Genre],
            Self::Comment => &[ItemKey::Comment],
            Self::Composer => &[ItemKey::Composer],
            Self::Lyricist => &[ItemKey::Lyricist],
            Self::MusicBrainzTrackId => &[ItemKey::MusicBrainzRecordingId],
            Self::MusicBrainzAlbumId => &[ItemKey::MusicBrainzReleaseId],
        }
    }

    fn write_key(self) -> ItemKey {
        match self {
            Self::Title => ItemKey::TrackTitle,
            Self::Artist => ItemKey::TrackArtist,
            Self::Album => ItemKey::AlbumTitle,
            Self::AlbumArtist => ItemKey::AlbumArtist,
            Self::TrackNo => ItemKey::TrackNumber,
            Self::DiscNo => ItemKey::DiscNumber,
            Self::Year => ItemKey::RecordingDate,
            Self::Genre => ItemKey::Genre,
            Self::Comment => ItemKey::Comment,
            Self::Composer => ItemKey::Composer,
            Self::Lyricist => ItemKey::Lyricist,
            Self::MusicBrainzTrackId => ItemKey::MusicBrainzRecordingId,
            Self::MusicBrainzAlbumId => ItemKey::MusicBrainzReleaseId,
        }
    }

    pub(super) fn split_values(self, value: &str) -> Vec<&str> {
        let parts: Vec<&str> = match self {
            Self::Artist | Self::AlbumArtist => value.split(" / ").collect(),
            Self::Genre => value.split(';').collect(),
            _ => vec![value],
        };
        parts
            .into_iter()
            .map(str::trim)
            .filter(|part| !part.is_empty())
            .collect()
    }

    pub(super) fn write(self, tag: &mut Tag, values: &TrackTagOverrides) -> bool {
        for key in self.read_keys() {
            tag.remove_key(*key);
        }
        match self {
            Self::TrackNo => match values.track_no {
                Some(value) => tag.insert_text(ItemKey::TrackNumber, value.to_string()),
                None => true,
            },
            Self::DiscNo => match values.disc_no {
                Some(value) => tag.insert_text(ItemKey::DiscNumber, value.to_string()),
                None => true,
            },
            Self::Year => match values.year {
                Some(value) => tag.insert_text(ItemKey::RecordingDate, value.to_string()),
                None => true,
            },
            _ => {
                let Some(value) = self.value(values) else {
                    return true;
                };
                let mut ok = true;
                for part in self.split_values(value) {
                    ok &= tag.push(TagItem::new(
                        self.write_key(),
                        ItemValue::Text(part.to_owned()),
                    ));
                }
                ok
            }
        }
    }
}
