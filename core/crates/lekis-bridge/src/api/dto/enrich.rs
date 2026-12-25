//! 元数据补全、歌词与封面 DTO。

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
// 补全 / 歌词 / 封面（ENR-01/03/06/07）
// ---------------------------------------------------------------------------

/// 补全处理统计。
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct EnrichReportDto {
    /// 自动应用的条数。
    pub auto_applied: u32,
    /// 进待确认队列的条数。
    pub queued: u32,
    /// 丢弃的条数。
    pub discarded: u32,
}

impl From<lekis_core::EnrichReport> for EnrichReportDto {
    fn from(r: lekis_core::EnrichReport) -> Self {
        Self {
            auto_applied: r.auto_applied,
            queued: r.queued,
            discarded: r.discarded,
        }
    }
}

/// 待确认队列里的一条候选（ENR-06）。
#[derive(Debug, Clone)]
pub struct EnrichCandidateDto {
    /// 候选 ID。
    pub id: i64,
    /// 关联曲目。
    pub track_id: Option<i64>,
    /// 关联专辑。
    pub album_id: Option<i64>,
    /// 类型：`artwork` / `lyrics` / `tags`。
    pub kind: String,
    /// 提供方返回的原始 JSON。
    pub payload_json: String,
    /// 提供方标识。
    pub source: String,
    /// 匹配分（0..=1）。
    pub score: f64,
    /// 入队时间（Unix 毫秒）。
    pub created_at: i64,
}

impl From<lekis_library::EnrichCandidateRow> for EnrichCandidateDto {
    fn from(r: lekis_library::EnrichCandidateRow) -> Self {
        Self {
            id: r.id,
            track_id: r.track_id.map(|t| t.0),
            album_id: r.album_id.map(|a| a.0),
            kind: r.kind,
            payload_json: r.payload_json,
            source: r.source,
            score: f64::from(r.score),
            created_at: r.created_at,
        }
    }
}

/// 歌词格式。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum LyricsFormatDto {
    Plain,
    Lrc,
    EnhancedLrc,
    Ttml,
}

mirror_enum!(LyricsFormatDto <=> t::LyricsFormat { Plain, Lrc, EnhancedLrc, Ttml });

/// 歌词。
#[derive(Debug, Clone)]
pub struct LyricsDto {
    /// 格式。
    pub format: LyricsFormatDto,
    /// 原始内容。
    pub content: String,
    /// 来源（`embedded` / `sidecar` / `lrclib` / `manual`……）。
    pub source: String,
    /// 用户调整的整体偏移（毫秒）。
    pub offset_ms: i32,
    /// 匹配置信度（0..=1）。
    pub confidence: f64,
}

impl From<t::Lyrics> for LyricsDto {
    fn from(l: t::Lyrics) -> Self {
        Self {
            format: l.format.into(),
            content: l.content,
            source: l.source,
            offset_ms: l.offset_ms,
            confidence: f64::from(l.confidence),
        }
    }
}

impl From<LyricsDto> for t::Lyrics {
    fn from(l: LyricsDto) -> Self {
        Self {
            format: l.format.into(),
            content: l.content,
            source: l.source,
            offset_ms: l.offset_ms,
            confidence: l.confidence as f32,
        }
    }
}

/// 一首歌的一份歌词（可能有多份，按来源优先级排序）。
#[derive(Debug, Clone)]
pub struct LyricsRowDto {
    /// 这一份的 ID。
    pub id: i64,
    /// 曲目。
    pub track_id: i64,
    /// 内容。
    pub lyrics: LyricsDto,
    /// 是否是当前生效的那份。
    pub is_active: bool,
}

impl From<lekis_library::LyricsRow> for LyricsRowDto {
    fn from(r: lekis_library::LyricsRow) -> Self {
        Self {
            id: r.id,
            track_id: r.track_id.0,
            lyrics: r.lyrics.into(),
            is_active: r.is_active,
        }
    }
}

/// 封面调色板（ENR-12）。颜色是 `0xRRGGBB`。
#[derive(Debug, Clone)]
pub struct PaletteDto {
    /// 主色。
    pub primary: u32,
    /// 辅色。
    pub secondary: u32,
    /// 适合放在主色上的文字颜色。
    pub on_primary: u32,
    /// 背景渐变用的颜色。
    pub gradient: Vec<u32>,
}

impl From<t::Palette> for PaletteDto {
    fn from(p: t::Palette) -> Self {
        Self {
            primary: p.primary,
            secondary: p.secondary,
            on_primary: p.on_primary,
            gradient: p.gradient,
        }
    }
}

/// 封面元数据（图片字节按路径从缓存目录取）。
#[derive(Debug, Clone)]
pub struct ArtworkDto {
    /// 封面 ID。
    pub id: i64,
    /// 内容哈希（也是缓存文件名的前缀）。
    pub hash: String,
    /// 来源（`embedded` / `coverartarchive` / `itunes` / `manual`……）。
    pub source: String,
    /// 宽。
    pub width: Option<u32>,
    /// 高。
    pub height: Option<u32>,
    /// 主色调。
    pub palette: Option<PaletteDto>,
}

impl From<lekis_library::ArtworkRow> for ArtworkDto {
    fn from(a: lekis_library::ArtworkRow) -> Self {
        Self {
            id: a.id.0,
            hash: a.hash,
            source: a.source,
            width: a.width,
            height: a.height,
            palette: a.palette.map(Into::into),
        }
    }
}

/// 一次换封面的结果（撤销用）。
#[derive(Debug, Clone)]
pub struct ArtworkChangeDto {
    /// 新封面 ID。
    pub artwork_id: i64,
    /// 换了封面的曲目。
    pub track_ids: Vec<i64>,
    /// 这些曲目原来自己钉的封面（和 `track_ids` 一一对应）。
    pub previous_track_artwork: Vec<Option<i64>>,
    /// 换了封面的专辑。
    pub album_id: Option<i64>,
    /// 专辑原来的封面。
    pub previous_album_artwork: Option<i64>,
}

impl From<lekis_core::ArtworkChange> for ArtworkChangeDto {
    fn from(c: lekis_core::ArtworkChange) -> Self {
        let (track_ids, previous_track_artwork) = c
            .previous_tracks
            .into_iter()
            .map(|(t, a)| (t.0, a.map(|a| a.0)))
            .unzip();
        Self {
            artwork_id: c.artwork_id.0,
            track_ids,
            previous_track_artwork,
            album_id: c.previous_album.map(|(a, _)| a.0),
            previous_album_artwork: c.previous_album.and_then(|(_, p)| p.map(|p| p.0)),
        }
    }
}

impl From<ArtworkChangeDto> for lekis_core::ArtworkChange {
    fn from(d: ArtworkChangeDto) -> Self {
        use lekis_types::{AlbumId, ArtworkId, TrackId};
        Self {
            artwork_id: ArtworkId(d.artwork_id),
            previous_tracks: d
                .track_ids
                .into_iter()
                .zip(d.previous_track_artwork)
                .map(|(t, a)| (TrackId(t), a.map(ArtworkId)))
                .collect(),
            previous_album: d
                .album_id
                .map(|a| (AlbumId(a), d.previous_album_artwork.map(ArtworkId))),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn lyrics_and_artwork_change_dtos_roundtrip() {
        for fmt in [
            LyricsFormatDto::Plain,
            LyricsFormatDto::Lrc,
            LyricsFormatDto::EnhancedLrc,
            LyricsFormatDto::Ttml,
        ] {
            let dom: t::LyricsFormat = fmt.into();
            assert_eq!(LyricsFormatDto::from(dom), fmt);
        }

        let lyrics = LyricsDto {
            format: LyricsFormatDto::EnhancedLrc,
            content: "[00:01.00]Hello".into(),
            source: "lrclib".into(),
            offset_ms: -250,
            confidence: 0.95,
        };
        let dom_lyrics: t::Lyrics = lyrics.into();
        let back = LyricsDto::from(dom_lyrics);
        assert_eq!(back.format, LyricsFormatDto::EnhancedLrc);
        assert_eq!(back.offset_ms, -250);
        assert!((back.confidence - 0.95).abs() < 1e-4);

        let change = ArtworkChangeDto {
            artwork_id: 50,
            track_ids: vec![1, 2],
            previous_track_artwork: vec![Some(10), None],
            album_id: Some(3),
            previous_album_artwork: Some(4),
        };
        let dom_change: lekis_core::ArtworkChange = change.into();
        let back_change = ArtworkChangeDto::from(dom_change);
        assert_eq!(back_change.artwork_id, 50);
        assert_eq!(back_change.track_ids, vec![1, 2]);
        assert_eq!(back_change.previous_track_artwork, vec![Some(10), None]);
        assert_eq!(back_change.album_id, Some(3));
        assert_eq!(back_change.previous_album_artwork, Some(4));
    }
}
