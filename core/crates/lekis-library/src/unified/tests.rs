#![allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]

use super::auto_merge::{extract_digit_tokens, resolve_safe_merge_clusters, MergeClusterNode};
use super::*;
use crate::db::test_util::temp_library;
use crate::{RemoteTrackRow, ScannedFile, ScannedTags};
use lekis_types::{Codec, SourceConfig, TrackQuery, TrackSort};
use std::collections::BTreeMap;

async fn add_src(lib: &Library, kind: SourceKind, name: &str) -> Result<SourceId> {
    lib.add_source(SourceConfig {
        id: None,
        kind,
        name: name.into(),
        addresses: vec!["/music".into()],
        root_path: String::new(),
        credential_ref: None,
        options: BTreeMap::new(),
        enabled: true,
    })
    .await
}

#[tokio::test]
async fn merge_and_split_preserve_sources_and_user_data() -> Result<()> {
    let lib = temp_library("unified-merge-split")?;
    let local = add_src(&lib, SourceKind::Local, "本机").await?;
    let nas = add_src(&lib, SourceKind::Smb, "群晖 NAS").await?;
    let server = add_src(&lib, SourceKind::Jellyfin, "Jellyfin").await?;

    // 同一首歌因为时长差 1 秒产生了两条不同的 track。
    lib.upsert_scanned(vec![ScannedFile {
        source_id: local,
        path: "a.flac".into(),
        size: 30_000_000,
        mtime_ms: 1,
        tags: ScannedTags {
            title: "夜曲".into(),
            artists: vec!["周杰伦".into()],
            album: Some("十一月的萧邦".into()),
            duration_ms: 226_000,
            audio: Some(AudioProps {
                codec: Codec::Flac,
                sample_rate: 96_000,
                bit_depth: Some(24),
                channels: 2,
                bitrate_kbps: Some(2800),
            }),
            ..Default::default()
        },
    }])
    .await?;
    lib.upsert_scanned(vec![ScannedFile {
        source_id: nas,
        path: "a.mp3".into(),
        size: 8_000_000,
        mtime_ms: 1,
        tags: ScannedTags {
            title: "夜曲".into(),
            artists: vec!["周杰伦".into()],
            album: Some("十一月的萧邦".into()),
            duration_ms: 227_000,
            audio: Some(AudioProps {
                codec: Codec::Mp3,
                sample_rate: 44_100,
                bit_depth: None,
                channels: 2,
                bitrate_kbps: Some(320),
            }),
            ..Default::default()
        },
    }])
    .await?;
    // 服务器源和本机完全同元数据 → 自动归并。
    lib.upsert_remote_tracks(
        server,
        vec![RemoteTrackRow {
            external_album_id: None,
            album_artists: vec![],
            disc_no: None,
            track_no: None,
            external_id: "jf-1".into(),
            title: "夜曲".into(),
            artists: vec!["周杰伦".into()],
            album: Some("十一月的萧邦".into()),
            duration_ms: 226_000,
            mbid_recording: None,
            quality_score: 150,
        }],
    )
    .await?;

    let rows = lib
        .list_track_rows(TrackQuery {
            sort: TrackSort::Title,
            offset: 0,
            limit: 10,
        })
        .await?;
    assert_eq!(rows.len(), 2);
    let flac_id = rows
        .iter()
        .find(|r| r.quality_badge.as_deref() == Some("FLAC 24/96"))
        .unwrap()
        .id;
    let mp3_id = rows.iter().find(|r| r.id != flac_id).unwrap().id;

    // 给待合并的 MP3 打上喜欢并记播放次数，合并后不能丢。
    let mp3_uid = lib.get_track(mp3_id).await?.uid;
    lib.set_loved(mp3_uid.clone(), true).await?;
    lib.record_play(mp3_uid, "dev-1".into(), 200_000, now_ms())
        .await?;

    let merged = lib.merge_tracks(flac_id, vec![mp3_id]).await?;
    assert_eq!(merged, 1);

    let after_rows = lib
        .list_track_rows(TrackQuery {
            sort: TrackSort::Title,
            offset: 0,
            limit: 10,
        })
        .await?;
    assert_eq!(after_rows.len(), 1);
    assert!(after_rows[0].loved, "合并必须继承旧曲目的喜欢状态");

    let sources = lib.track_source_entries(flac_id).await?;
    assert_eq!(
        sources.len(),
        3,
        "本机 FLAC + NAS MP3 + Jellyfin 全部挂在一起"
    );
    assert_eq!(sources[0].source_id, local);
    assert_eq!(sources[0].format.as_deref(), Some("FLAC 24/96"));

    // 把 Jellyfin 那一份拆回独立曲目。
    let jf = sources.iter().find(|s| s.source_id == server).unwrap();
    let split_id = lib
        .split_track_source(flac_id, server, None, jf.external_id.clone())
        .await?;
    assert_ne!(split_id, flac_id);
    assert_eq!(lib.track_source_entries(flac_id).await?.len(), 2);
    assert_eq!(lib.track_source_entries(split_id).await?.len(), 1);

    // 单源曲目不允许再拆。
    let err = lib
        .split_track_source(split_id, server, None, jf.external_id.clone())
        .await
        .unwrap_err();
    assert_eq!(err.code, lekis_types::ErrorCode::InvalidArgument);
    Ok(())
}

#[test]
fn resolve_safe_merge_clusters_blocks_bridges_and_merges_safe_mbid_subclusters() {
    let mk = |id: i64, uid: &str, mbid: Option<&str>, src: i64| MergeClusterNode {
        id: TrackId(id),
        uid: uid.into(),
        title_norm: "song".into(),
        artist_norm: "artist".into(),
        album_norm: "album".into(),
        eff_slot: None,
        digit_tokens: Vec::new(),
        version_tag: "",
        duration_ms: 180_000,
        mbid: mbid.map(str::to_string),
        max_quality: 600,
        sources: [SourceId(src)].into_iter().collect(),
    };

    // 1) Two FIRST tracks + one SECOND track + one no-MBID bridge:
    //    Only the two FIRST tracks merge; SECOND and no-MBID stay isolated.
    let nodes = vec![
        mk(1, "u1", Some("first"), 1),
        mk(2, "u2", Some("first"), 2),
        mk(3, "u3", Some("second"), 3),
        mk(4, "u4", None, 4),
    ];
    let edges = vec![(0, 1), (0, 3), (1, 3), (2, 3)];
    let clusters = resolve_safe_merge_clusters(&nodes, &edges, &HashSet::new());
    assert_eq!(clusters, vec![vec![0, 1]]);

    // 2) Two-hop no-MBID bridge chain: FIRST -- None1 -- None2 -- SECOND -> zero merges.
    let chain = vec![
        mk(1, "u1", Some("first"), 1),
        mk(2, "u2", None, 2),
        mk(3, "u3", None, 3),
        mk(4, "u4", Some("second"), 4),
    ];
    let chain_edges = vec![(0, 1), (1, 2), (2, 3)];
    let chain_clusters = resolve_safe_merge_clusters(&chain, &chain_edges, &HashSet::new());
    assert!(chain_clusters.is_empty());

    // 3) Manual split pair (u1, u2) bridged by u3 -> zero merges.
    let split_nodes = vec![
        mk(1, "u1", None, 1),
        mk(2, "u2", None, 2),
        mk(3, "u3", None, 3),
    ];
    let mut splits = HashSet::new();
    splits.insert(ordered_uid_pair("u1", "u2"));
    let split_clusters = resolve_safe_merge_clusters(&split_nodes, &[(0, 2), (1, 2)], &splits);
    assert!(split_clusters.is_empty());
}

/// Issue #31 regression: cross-source auto-merge must not collapse distinct numbered titles
/// (e.g. `Track 01` vs `Track 02`, `01-01` vs `01-02`, `第01首` vs `第02首`, `Variation 1` vs `2`)
/// and must not transitively bridge same-source tracks with different album slots.
#[tokio::test]
async fn auto_merge_preserves_distinct_numbered_titles_and_same_album_slots() -> Result<()> {
    let lib = temp_library("unified-issue31-auto-merge")?;
    let local = add_src(&lib, SourceKind::Local, "Local").await?;
    let smb = add_src(&lib, SourceKind::Smb, "SMB").await?;

    assert_eq!(extract_digit_tokens("track 01"), vec!["1"]);
    assert_eq!(extract_digit_tokens("track 02"), vec!["2"]);
    assert_eq!(extract_digit_tokens("01-01"), vec!["1", "1"]);
    assert_eq!(extract_digit_tokens("01-02"), vec!["1", "2"]);
    assert_eq!(extract_digit_tokens("第01首"), vec!["1"]);
    assert_eq!(extract_digit_tokens("第02首"), vec!["2"]);

    let flac = Some(AudioProps {
        codec: Codec::Flac,
        sample_rate: 44_100,
        bit_depth: Some(16),
        channels: 2,
        bitrate_kbps: Some(900),
    });

    // 1) Fuzzy-similar numbered titles across two sources within 3s duration window.
    lib.upsert_scanned(vec![
        ScannedFile {
            source_id: local,
            path: "OST/track 01.flac".into(),
            size: 10,
            mtime_ms: 1,
            tags: ScannedTags {
                title: "Track 01".into(),
                artists: vec!["Composer".into()],
                album: Some("OST".into()),
                duration_ms: 180_000,
                audio: flac.clone(),
                ..Default::default()
            },
        },
        ScannedFile {
            source_id: local,
            path: "OST/第01首.flac".into(),
            size: 10,
            mtime_ms: 1,
            tags: ScannedTags {
                title: "第01首".into(),
                artists: vec!["Composer".into()],
                album: Some("OST".into()),
                duration_ms: 190_000,
                audio: flac.clone(),
                ..Default::default()
            },
        },
        ScannedFile {
            source_id: local,
            path: "OST/01-01.flac".into(),
            size: 10,
            mtime_ms: 1,
            tags: ScannedTags {
                title: "01-01".into(),
                artists: vec!["Composer".into()],
                album: Some("OST".into()),
                duration_ms: 170_000,
                audio: flac.clone(),
                ..Default::default()
            },
        },
        ScannedFile {
            source_id: local,
            path: "OST/01. 无题.flac".into(),
            size: 10,
            mtime_ms: 1,
            tags: ScannedTags {
                title: "无题".into(),
                artists: vec!["Composer".into()],
                album: Some("OST".into()),
                duration_ms: 200_000,
                audio: flac.clone(),
                ..Default::default()
            },
        },
        ScannedFile {
            source_id: local,
            path: "OST/02. 无题.flac".into(),
            size: 10,
            mtime_ms: 1,
            tags: ScannedTags {
                title: "无题".into(),
                artists: vec!["Composer".into()],
                album: Some("OST".into()),
                duration_ms: 202_500,
                audio: flac.clone(),
                ..Default::default()
            },
        },
    ])
    .await?;

    lib.upsert_scanned(vec![
        ScannedFile {
            source_id: smb,
            path: "OST/track 02.flac".into(),
            size: 10,
            mtime_ms: 1,
            tags: ScannedTags {
                title: "Track 02".into(),
                artists: vec!["Composer".into()],
                album: Some("OST".into()),
                duration_ms: 180_500,
                audio: flac.clone(),
                ..Default::default()
            },
        },
        ScannedFile {
            source_id: smb,
            path: "OST/第02首.flac".into(),
            size: 10,
            mtime_ms: 1,
            tags: ScannedTags {
                title: "第02首".into(),
                artists: vec!["Composer".into()],
                album: Some("OST".into()),
                duration_ms: 190_500,
                audio: flac.clone(),
                ..Default::default()
            },
        },
        ScannedFile {
            source_id: smb,
            path: "OST/01-02.flac".into(),
            size: 10,
            mtime_ms: 1,
            tags: ScannedTags {
                title: "01-02".into(),
                artists: vec!["Composer".into()],
                album: Some("OST".into()),
                duration_ms: 170_500,
                audio: flac.clone(),
                ..Default::default()
            },
        },
        ScannedFile {
            source_id: smb,
            path: "OST/01. 无题.flac".into(),
            size: 10,
            mtime_ms: 1,
            tags: ScannedTags {
                title: "无题".into(),
                artists: vec!["Composer".into()],
                album: Some("OST".into()),
                duration_ms: 202_000,
                audio: flac.clone(),
                ..Default::default()
            },
        },
        ScannedFile {
            source_id: smb,
            path: "OST/02. 无题.flac".into(),
            size: 10,
            mtime_ms: 1,
            tags: ScannedTags {
                title: "无题".into(),
                artists: vec!["Composer".into()],
                album: Some("OST".into()),
                duration_ms: 204_500,
                audio: flac,
                ..Default::default()
            },
        },
    ])
    .await?;

    // Before auto-merge: 3*2 numbered titles + 2*2 colliding untitled tracks = 10 rows.
    assert_eq!(lib.track_count().await?, 10);

    let stats = lib.auto_merge_cross_source_tracks().await?;
    // Only the matching cross-source pairs (01+01 and 02+02) should merge.
    assert_eq!(stats.groups, 2);
    assert_eq!(stats.merged_tracks, 2);
    assert_eq!(lib.track_count().await?, 8);
    Ok(())
}
