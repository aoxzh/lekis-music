#![allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]

use super::*;
use crate::db::test_util::temp_library;
use crate::{Library, ScannedFile, ScannedTags};
use lekis_types::{AudioProps, Codec, Result, SourceConfig, SourceKind, TrackQuery, TrackSort};
use std::collections::BTreeMap;

pub(super) async fn source(lib: &Library) -> Result<SourceId> {
    lib.add_source(SourceConfig {
        id: None,
        kind: SourceKind::Local,
        name: "local".into(),
        addresses: vec![],
        root_path: "/music".into(),
        credential_ref: None,
        options: BTreeMap::new(),
        enabled: true,
    })
    .await
}

pub(super) struct Seed<'a> {
    pub(super) path: &'a str,
    pub(super) title: &'a str,
    pub(super) artist: &'a str,
    pub(super) album: Option<&'a str>,
    pub(super) duration_ms: u64,
    pub(super) size: u64,
    pub(super) mbid: Option<&'a str>,
    pub(super) audio: Option<AudioProps>,
}

#[allow(clippy::too_many_arguments)]
pub(super) fn track<'a>(
    path: &'a str,
    title: &'a str,
    artist: &'a str,
    duration_ms: u64,
    codec: Codec,
    sample_rate: u32,
    bit_depth: Option<u8>,
    bitrate: Option<u32>,
    size: u64,
) -> Seed<'a> {
    let audio = AudioProps {
        codec,
        sample_rate,
        bit_depth,
        channels: 2,
        bitrate_kbps: bitrate,
    };
    Seed {
        path,
        title,
        artist,
        album: Some("叶惠美"),
        duration_ms,
        size,
        mbid: None,
        audio: Some(audio),
    }
}

pub(super) async fn seed(lib: &Library, source: SourceId, files: Vec<Seed<'_>>) -> Result<()> {
    lib.upsert_scanned(
        files
            .into_iter()
            .map(|f| ScannedFile {
                source_id: source,
                path: f.path.into(),
                size: f.size,
                mtime_ms: 1,
                tags: ScannedTags {
                    title: f.title.into(),
                    artists: if f.artist.is_empty() {
                        Vec::new()
                    } else {
                        vec![f.artist.into()]
                    },
                    album: f.album.map(str::to_string),
                    duration_ms: f.duration_ms,
                    mbid_recording: f.mbid.map(str::to_string),
                    audio: f.audio,
                    ..Default::default()
                },
            })
            .collect(),
    )
    .await?;
    Ok(())
}

#[tokio::test]
async fn empty_library_has_no_duplicates_or_problems() -> Result<()> {
    let lib = temp_library("health-empty")?;
    assert!(lib.duplicate_groups(0, 10).await?.is_empty());
    assert_eq!(lib.duplicate_group_count().await?, 0);
    let summary = lib.library_health_summary().await?;
    assert_eq!(summary, LibraryHealthSummary::default());
    assert!(lib
        .library_health_page(HealthIssueKind::MissingCover, 0, 10)
        .await?
        .is_empty());
    Ok(())
}

#[tokio::test]
async fn duplicates_respect_metadata_duration_and_normalization() -> Result<()> {
    let lib = temp_library("health-duplicates")?;
    let src = source(&lib).await?;
    seed(
        &lib,
        src,
        vec![
            track(
                "a/qingtian.flac",
                "晴天",
                "周杰伦",
                200_000,
                Codec::Flac,
                96_000,
                Some(24),
                Some(2000),
                30_000_000,
            ),
            track(
                "b/qingtian.mp3",
                "晴天",
                "周杰伦",
                201_500,
                Codec::Mp3,
                44_100,
                None,
                Some(320),
                8_000_000,
            ),
            track(
                "c/qingtian.flac",
                "晴天 ",
                "周杰倫",
                200_500,
                Codec::Flac,
                44_100,
                Some(16),
                Some(900),
                25_000_000,
            ),
            track(
                "d/qingtian-live.flac",
                "晴天",
                "周杰伦",
                205_500,
                Codec::Flac,
                44_100,
                Some(16),
                Some(900),
                25_000_000,
            ),
        ],
    )
    .await?;

    let groups = lib.duplicate_groups(0, 10).await?;
    assert_eq!(groups.len(), 1);
    assert_eq!(groups[0].tracks.len(), 3);
    assert_eq!(groups[0].title, "晴天");
    let keep = groups[0]
        .tracks
        .iter()
        .find(|t| t.suggested_keep)
        .expect("must keep one");
    assert_eq!(keep.path, "a/qingtian.flac");
    assert_eq!(keep.format.as_deref(), Some("FLAC 24/96"));
    assert_eq!(groups[0].keep_track_id, keep.track_id);
    Ok(())
}

#[tokio::test]
async fn duplicate_group_picks_bigger_file_between_equal_lossy_versions() -> Result<()> {
    let lib = temp_library("health-duplicates-size")?;
    let src = source(&lib).await?;
    seed(
        &lib,
        src,
        vec![
            track(
                "a/song.mp3",
                "Song",
                "Artist",
                180_000,
                Codec::Mp3,
                44_100,
                None,
                Some(320),
                6_000_000,
            ),
            track(
                "b/song.mp3",
                "Song",
                "Artist",
                180_000,
                Codec::Mp3,
                44_100,
                None,
                Some(320),
                9_000_000,
            ),
        ],
    )
    .await?;
    let groups = lib.duplicate_groups(0, 10).await?;
    assert_eq!(groups.len(), 1);
    let keep = groups[0]
        .tracks
        .iter()
        .find(|t| t.suggested_keep)
        .expect("must keep one");
    assert_eq!(keep.path, "b/song.mp3");
    Ok(())
}

#[tokio::test]
async fn duplicate_groups_are_paged_and_mbid_conflicts_are_skipped() -> Result<()> {
    let lib = temp_library("health-duplicates-pages")?;
    let src = source(&lib).await?;
    seed(
        &lib,
        src,
        vec![
            track(
                "a/one.flac",
                "One",
                "A",
                100_000,
                Codec::Flac,
                44_100,
                Some(16),
                Some(900),
                10,
            ),
            track(
                "a/one.mp3",
                "One",
                "A",
                100_000,
                Codec::Mp3,
                44_100,
                None,
                Some(320),
                5,
            ),
            track(
                "a/two.flac",
                "Two",
                "B",
                110_000,
                Codec::Flac,
                44_100,
                Some(16),
                Some(900),
                10,
            ),
            track(
                "a/two.mp3",
                "Two",
                "B",
                110_000,
                Codec::Mp3,
                44_100,
                None,
                Some(320),
                5,
            ),
            track(
                "a/three.flac",
                "Three",
                "C",
                120_000,
                Codec::Flac,
                44_100,
                Some(16),
                Some(900),
                10,
            ),
            track(
                "a/three.mp3",
                "Three",
                "C",
                120_000,
                Codec::Mp3,
                44_100,
                None,
                Some(320),
                5,
            ),
            Seed {
                mbid: Some("mbid-a"),
                ..track(
                    "a/conflict.flac",
                    "Conflict",
                    "D",
                    130_000,
                    Codec::Flac,
                    44_100,
                    Some(16),
                    Some(900),
                    10,
                )
            },
            Seed {
                mbid: Some("mbid-b"),
                ..track(
                    "b/conflict.mp3",
                    "Conflict",
                    "D",
                    130_000,
                    Codec::Mp3,
                    44_100,
                    None,
                    Some(320),
                    5,
                )
            },
        ],
    )
    .await?;

    assert_eq!(lib.duplicate_group_count().await?, 3);
    let first = lib.duplicate_groups(0, 2).await?;
    assert_eq!(first.len(), 2);
    let second = lib.duplicate_groups(2, 2).await?;
    assert_eq!(second.len(), 1);
    assert!(lib.duplicate_groups(99, 2).await?.is_empty());
    assert_eq!(
        lib.duplicate_groups(0, 0).await.unwrap_err().code,
        lekis_types::ErrorCode::InvalidArgument
    );
    Ok(())
}

/// Issue #31: 空标题、0 时长兜底曲目以及同一专辑下不同曲号/碟号的曲目不应误合并或误判为重复歌曲。
#[tokio::test]
async fn empty_title_zero_duration_and_distinct_album_track_numbers_are_not_duplicates(
) -> Result<()> {
    let lib = temp_library("health-duplicates-issue-31")?;
    let src = source(&lib).await?;

    seed(
        &lib,
        src,
        vec![
            Seed {
                artist: "",
                album: Some("Disc1"),
                ..track(
                    "Disc1/01.mp3",
                    "",
                    "",
                    0,
                    Codec::Mp3,
                    44_100,
                    None,
                    Some(320),
                    4_000_000,
                )
            },
            Seed {
                artist: "",
                album: Some("Disc1"),
                ..track(
                    "Disc1/02.mp3",
                    "",
                    "",
                    0,
                    Codec::Mp3,
                    44_100,
                    None,
                    Some(320),
                    4_200_000,
                )
            },
            Seed {
                artist: "",
                album: Some("Disc2"),
                ..track(
                    "Disc2/01.ape",
                    "Track",
                    "",
                    0,
                    Codec::Ape,
                    44_100,
                    Some(16),
                    Some(900),
                    20_000_000,
                )
            },
            Seed {
                artist: "",
                album: Some("Disc2"),
                ..track(
                    "Disc2/02.ape",
                    "Track",
                    "",
                    0,
                    Codec::Ape,
                    44_100,
                    Some(16),
                    Some(900),
                    21_000_000,
                )
            },
        ],
    )
    .await?;

    lib.upsert_scanned(vec![
        ScannedFile {
            source_id: src,
            path: "Disc3/01.flac".into(),
            size: 25_000_000,
            mtime_ms: 1,
            tags: ScannedTags {
                title: "Untitled".into(),
                artists: vec!["Artist".into()],
                album: Some("Disc3".into()),
                track_no: Some(1),
                duration_ms: 180_000,
                audio: Some(AudioProps {
                    codec: Codec::Flac,
                    sample_rate: 44_100,
                    bit_depth: Some(16),
                    channels: 2,
                    bitrate_kbps: Some(900),
                }),
                ..Default::default()
            },
        },
        ScannedFile {
            source_id: src,
            path: "Disc3/02.flac".into(),
            size: 26_000_000,
            mtime_ms: 1,
            tags: ScannedTags {
                title: "Untitled".into(),
                artists: vec!["Artist".into()],
                album: Some("Disc3".into()),
                track_no: Some(2),
                duration_ms: 180_800,
                audio: Some(AudioProps {
                    codec: Codec::Flac,
                    sample_rate: 44_100,
                    bit_depth: Some(16),
                    channels: 2,
                    bitrate_kbps: Some(900),
                }),
                ..Default::default()
            },
        },
    ])
    .await?;

    assert_eq!(
        lib.track_count().await?,
        6,
        "all 6 distinct files must remain 6 distinct tracks"
    );
    assert_eq!(lib.duplicate_group_count().await?, 0);
    assert!(lib.duplicate_groups(0, 10).await?.is_empty());

    let reread = lib.zero_duration_paths(src).await?;
    assert!(reread.contains(&"Disc1/01.mp3".to_string()));
    assert!(reread.contains(&"Disc1/02.mp3".to_string()));
    assert!(reread.contains(&"Disc2/01.ape".to_string()));
    assert!(reread.contains(&"Disc2/02.ape".to_string()));
    Ok(())
}

/// Issue #31 follow-up: embedded titles can be identical while the numbered file names
/// clearly identify different album tracks, as in `03.99%` and `04.上弦の月`.
#[tokio::test]
async fn numbered_file_names_keep_same_title_album_tracks_separate() -> Result<()> {
    let lib = temp_library("health-duplicates-numbered-paths")?;
    let src = source(&lib).await?;
    seed(
        &lib,
        src,
        vec![
            track(
                "Album/03.99% (インスト).mp3",
                "(インスト)",
                "游戏王",
                199_000,
                Codec::Mp3,
                44_100,
                None,
                Some(192),
                4_810_000,
            ),
            track(
                "Album/04.上弦の月 (インスト).mp3",
                "(インスト)",
                "游戏王",
                199_000,
                Codec::Mp3,
                44_100,
                None,
                Some(192),
                4_790_000,
            ),
        ],
    )
    .await?;

    let rows = lib
        .list_track_rows(TrackQuery {
            sort: TrackSort::Title,
            offset: 0,
            limit: 10,
        })
        .await?;
    assert_eq!(rows.len(), 2, "different numbered files must stay separate");
    assert_eq!(lib.duplicate_group_count().await?, 0);
    assert!(lib.duplicate_groups(0, 10).await?.is_empty());
    Ok(())
}

/// Issue #31 Bug 3:
/// 1. Empty album must NOT short-circuit distinct track numbers as duplicates;
/// 2. `disc_no = NULL` (Disc 1) vs `disc_no = 2` (Disc 2) must NOT be duplicates;
/// 3. `track_no = 1, path_track_no = NULL` vs `track_no = NULL, path_track_no = 2` must NOT be duplicates;
/// 4. Window chaining `[01. Prelude.flac 120.0s, 01. Prelude.mp3 120.05s, 02. Prelude.flac 121.5s]`
///    must still report Track 1 as a 2-file duplicate.
#[tokio::test]
async fn duplicate_cte_handles_empty_album_null_disc_coalesced_slot_and_window_chaining(
) -> Result<()> {
    let lib = temp_library("health-duplicates-issue-31-cte")?;
    let src = source(&lib).await?;

    let flac = Some(AudioProps {
        codec: Codec::Flac,
        sample_rate: 44_100,
        bit_depth: Some(16),
        channels: 2,
        bitrate_kbps: Some(900),
    });
    let mp3 = Some(AudioProps {
        codec: Codec::Mp3,
        sample_rate: 44_100,
        bit_depth: None,
        channels: 2,
        bitrate_kbps: Some(320),
    });

    lib.upsert_scanned(vec![
        // 1) Empty album with different track numbers.
        ScannedFile {
            source_id: src,
            path: "01 - 无题.mp3".into(),
            size: 5_000_000,
            mtime_ms: 1,
            tags: ScannedTags {
                title: "无题".into(),
                artists: vec!["A".into()],
                album: None,
                track_no: Some(1),
                duration_ms: 180_000,
                audio: mp3.clone(),
                ..Default::default()
            },
        },
        ScannedFile {
            source_id: src,
            path: "02 - 无题.mp3".into(),
            size: 5_000_000,
            mtime_ms: 1,
            tags: ScannedTags {
                title: "无题".into(),
                artists: vec!["A".into()],
                album: None,
                track_no: Some(2),
                duration_ms: 180_000,
                audio: mp3.clone(),
                ..Default::default()
            },
        },
        // 2) Disc 1 (NULL) vs Disc 2 (2).
        ScannedFile {
            source_id: src,
            path: "Multi/IntroA.flac".into(),
            size: 10_000_000,
            mtime_ms: 1,
            tags: ScannedTags {
                title: "MultiIntro".into(),
                artists: vec!["B".into()],
                album: Some("Box".into()),
                disc_no: None,
                track_no: Some(1),
                duration_ms: 100_000,
                audio: flac.clone(),
                ..Default::default()
            },
        },
        ScannedFile {
            source_id: src,
            path: "Multi/IntroB.flac".into(),
            size: 10_000_000,
            mtime_ms: 1,
            tags: ScannedTags {
                title: "MultiIntro".into(),
                artists: vec!["B".into()],
                album: Some("Box".into()),
                disc_no: Some(2),
                track_no: Some(1),
                duration_ms: 100_000,
                audio: flac.clone(),
                ..Default::default()
            },
        },
        // 3) Tagged track_no=1 (no filename number) vs untagged track_no=NULL (filename 02.).
        ScannedFile {
            source_id: src,
            path: "Coalesce/Theme.flac".into(),
            size: 10_000_000,
            mtime_ms: 1,
            tags: ScannedTags {
                title: "Theme".into(),
                artists: vec!["C".into()],
                album: Some("OST".into()),
                track_no: Some(1),
                duration_ms: 140_000,
                audio: flac.clone(),
                ..Default::default()
            },
        },
        ScannedFile {
            source_id: src,
            path: "Coalesce/02. Theme.flac".into(),
            size: 10_000_000,
            mtime_ms: 1,
            tags: ScannedTags {
                title: "Theme".into(),
                artists: vec!["C".into()],
                album: Some("OST".into()),
                track_no: None,
                duration_ms: 140_000,
                audio: flac.clone(),
                ..Default::default()
            },
        },
        // 4) Window chaining case: Track 1 has a real duplicate (FLAC + MP3), Track 2 is within 2s.
        ScannedFile {
            source_id: src,
            path: "Chain/01. Prelude.flac".into(),
            size: 12_000_000,
            mtime_ms: 1,
            tags: ScannedTags {
                title: "Prelude".into(),
                artists: vec!["D".into()],
                album: Some("Suite".into()),
                track_no: Some(1),
                duration_ms: 120_000,
                audio: flac.clone(),
                ..Default::default()
            },
        },
        ScannedFile {
            source_id: src,
            path: "Chain/01. Prelude.mp3".into(),
            size: 5_000_000,
            mtime_ms: 1,
            tags: ScannedTags {
                title: "Prelude".into(),
                artists: vec!["D".into()],
                album: Some("Suite".into()),
                track_no: Some(1),
                duration_ms: 120_050,
                audio: mp3,
                ..Default::default()
            },
        },
        ScannedFile {
            source_id: src,
            path: "Chain/02. Prelude.flac".into(),
            size: 12_500_000,
            mtime_ms: 1,
            tags: ScannedTags {
                title: "Prelude".into(),
                artists: vec!["D".into()],
                album: Some("Suite".into()),
                track_no: Some(2),
                duration_ms: 121_500,
                audio: flac,
                ..Default::default()
            },
        },
    ])
    .await?;

    let groups = lib.duplicate_groups(0, 10).await?;
    assert_eq!(
        groups.len(),
        1,
        "only Prelude track 1 should be a duplicate group"
    );
    assert_eq!(groups[0].title, "Prelude");
    assert_eq!(groups[0].tracks.len(), 2);
    Ok(())
}

/// Regression (#18): `{01. Song.flac (disc=2, track=1) + Song.mp3 (disc=NULL, track=NULL)}`
/// must still be detected as a duplicate, while `{01. Song.flac (disc=NULL, track=1) +
/// 2-01. Song.flac (disc=2, track=1)}` stays separate.
#[tokio::test]
async fn duplicate_cte_matches_numbered_copy_with_unnumbered_copy_without_merging_discs(
) -> Result<()> {
    let lib = temp_library("health-duplicates-numbered-vs-unnumbered")?;
    let src = source(&lib).await?;

    let flac = Some(AudioProps {
        codec: Codec::Flac,
        sample_rate: 44_100,
        bit_depth: Some(16),
        channels: 2,
        bitrate_kbps: Some(900),
    });
    let mp3 = Some(AudioProps {
        codec: Codec::Mp3,
        sample_rate: 44_100,
        bit_depth: None,
        channels: 2,
        bitrate_kbps: Some(320),
    });

    lib.upsert_scanned(vec![
        // Pair 1: numbered disc 2 track 1 + completely unnumbered copy -> DUPLICATE.
        ScannedFile {
            source_id: src,
            path: "Match/01. Song.flac".into(),
            size: 12_000_000,
            mtime_ms: 1,
            tags: ScannedTags {
                title: "Song".into(),
                artists: vec!["Artist".into()],
                album: Some("Double".into()),
                disc_no: Some(2),
                track_no: Some(1),
                duration_ms: 200_000,
                audio: flac.clone(),
                ..Default::default()
            },
        },
        ScannedFile {
            source_id: src,
            path: "Match/Song.mp3".into(),
            size: 5_000_000,
            mtime_ms: 1,
            tags: ScannedTags {
                title: "Song".into(),
                artists: vec!["Artist".into()],
                album: Some("Double".into()),
                disc_no: None,
                track_no: None,
                duration_ms: 200_000,
                audio: mp3,
                ..Default::default()
            },
        },
        // Pair 2: Disc 1 (disc=NULL, track=1) vs Disc 2 (disc=2, track=1) -> NOT duplicate.
        ScannedFile {
            source_id: src,
            path: "Split/01. Other.flac".into(),
            size: 12_000_000,
            mtime_ms: 1,
            tags: ScannedTags {
                title: "Other".into(),
                artists: vec!["Artist".into()],
                album: Some("Double".into()),
                disc_no: None,
                track_no: Some(1),
                duration_ms: 210_000,
                audio: flac.clone(),
                ..Default::default()
            },
        },
        ScannedFile {
            source_id: src,
            path: "Split/2-01. Other.flac".into(),
            size: 12_000_000,
            mtime_ms: 1,
            tags: ScannedTags {
                title: "Other".into(),
                artists: vec!["Artist".into()],
                album: Some("Double".into()),
                disc_no: Some(2),
                track_no: Some(1),
                duration_ms: 210_000,
                audio: flac,
                ..Default::default()
            },
        },
    ])
    .await?;

    let groups = lib.duplicate_groups(0, 10).await?;
    assert_eq!(groups.len(), 1);
    assert_eq!(groups[0].title, "Song");
    assert_eq!(groups[0].tracks.len(), 2);
    Ok(())
}
