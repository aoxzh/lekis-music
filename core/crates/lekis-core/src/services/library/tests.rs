use super::*;
use crate::{CoreConfig, PlatformServices};

fn test_dir(name: &str) -> std::path::PathBuf {
    static SEQ: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);
    let dir = std::env::temp_dir().join(format!(
        "lekis-library-svc-{name}-{}-{}",
        std::process::id(),
        SEQ.fetch_add(1, std::sync::atomic::Ordering::Relaxed)
    ));
    let _ = std::fs::remove_dir_all(&dir);
    std::fs::create_dir_all(&dir).expect("mkdir");
    dir
}

#[tokio::test]
async fn source_scoped_artists_genres_and_loved_tracks_paginate_cleanly() -> Result<()> {
    let dir = test_dir("scoped");
    let core = LekisCore::new(CoreConfig::for_tests(&dir), PlatformServices::in_memory())?;

    let local_sid = core
        .add_source(SourceConfig {
            id: None,
            kind: SourceKind::Local,
            name: "Local".into(),
            addresses: vec![dir.to_string_lossy().into_owned()],
            root_path: dir.to_string_lossy().into_owned(),
            credential_ref: None,
            options: Default::default(),
            enabled: true,
        })
        .await?;
    let nas_sid = core
        .add_source(SourceConfig {
            id: None,
            kind: SourceKind::WebDav,
            name: "NAS".into(),
            addresses: vec!["http://127.0.0.1:8080/music".into()],
            root_path: String::new(),
            credential_ref: None,
            options: Default::default(),
            enabled: true,
        })
        .await?;

    let lib = core.library().services.library.clone();
    lib.upsert_scanned(vec![
        lekis_library::ScannedFile {
            source_id: local_sid,
            path: "a.flac".into(),
            size: 100,
            mtime_ms: 1,
            tags: lekis_library::ScannedTags {
                title: "Alpha".into(),
                artists: vec!["Local Artist A".into()],
                album: Some("Local Album".into()),
                genres: vec!["Jazz".into()],
                duration_ms: 180_000,
                ..Default::default()
            },
        },
        lekis_library::ScannedFile {
            source_id: local_sid,
            path: "b.flac".into(),
            size: 100,
            mtime_ms: 2,
            tags: lekis_library::ScannedTags {
                title: "Beta".into(),
                artists: vec!["Local Artist B".into()],
                album: Some("Local Album".into()),
                genres: vec!["Jazz".into(), "Ambient".into()],
                duration_ms: 200_000,
                ..Default::default()
            },
        },
        lekis_library::ScannedFile {
            source_id: nas_sid,
            path: "c.flac".into(),
            size: 100,
            mtime_ms: 3,
            tags: lekis_library::ScannedTags {
                title: "Gamma".into(),
                artists: vec!["NAS Artist".into()],
                album: Some("NAS Album".into()),
                genres: vec!["Classical".into()],
                duration_ms: 240_000,
                ..Default::default()
            },
        },
    ])
    .await?;

    let all = core
        .list_tracks(TrackQuery {
            sort: TrackSort::Title,
            offset: 0,
            limit: 10,
        })
        .await?;
    assert_eq!(all.len(), 3);
    let alpha_id = all.iter().find(|t| t.title == "Alpha").unwrap().id;
    let gamma_id = all.iter().find(|t| t.title == "Gamma").unwrap().id;

    // Mark one local track and one NAS track as loved + rate local track.
    core.set_loved(alpha_id, true).await?;
    core.set_loved(gamma_id, true).await?;
    core.set_rating(alpha_id, 5).await?;

    // Source-scoped artists: local only sees Local Artist A & B, paginated.
    let local_artists = core
        .list_artists_by_source(TrackSourceScope::Local, 0, 10)
        .await?;
    assert_eq!(local_artists.len(), 2);
    assert!(local_artists.iter().all(|a| a.name.starts_with("Local")));

    let page1 = core
        .list_artists_by_source(TrackSourceScope::Local, 0, 1)
        .await?;
    let page2 = core
        .list_artists_by_source(TrackSourceScope::Local, 1, 1)
        .await?;
    assert_eq!(page1.len(), 1);
    assert_eq!(page2.len(), 1);
    assert_ne!(page1[0].id, page2[0].id);

    let nas_artists = core
        .list_artists_by_source(TrackSourceScope::Nas, 0, 10)
        .await?;
    assert_eq!(nas_artists.len(), 1);
    assert_eq!(nas_artists[0].name, "NAS Artist");

    // Source-scoped genres: local sees Jazz (2) and Ambient (1); NAS sees Classical (1).
    let local_genres = core
        .list_genres_by_source(TrackSourceScope::Local, 0, 10)
        .await?;
    assert_eq!(local_genres.len(), 2);
    assert_eq!(local_genres[0].name, "Jazz");
    assert_eq!(local_genres[0].track_count, 2);

    let nas_genres = core
        .list_genres_by_source(TrackSourceScope::Nas, 0, 10)
        .await?;
    assert_eq!(nas_genres.len(), 1);
    assert_eq!(nas_genres[0].name, "Classical");

    // Source-scoped loved tracks: isolated per source scope.
    let local_loved = core
        .list_loved_tracks_by_source(TrackSourceScope::Local, 0, 10)
        .await?;
    assert_eq!(local_loved.len(), 1);
    assert_eq!(local_loved[0].id, alpha_id);
    assert!(local_loved[0].loved);

    let nas_loved = core
        .list_loved_tracks_by_source(TrackSourceScope::Nas, 0, 10)
        .await?;
    assert_eq!(nas_loved.len(), 1);
    assert_eq!(nas_loved[0].id, gamma_id);

    // Settings round-trip.
    core.set_setting("ui.test_key".into(), "42".into()).await?;
    assert_eq!(
        core.get_setting("ui.test_key".into()).await?.as_deref(),
        Some("42")
    );

    let _ = std::fs::remove_dir_all(&dir);
    Ok(())
}

#[tokio::test]
async fn catalog_mutation_guards_cover_every_playable_id_and_ephemeral_kind() -> Result<()> {
    let dir = test_dir("guards");
    let core = LekisCore::new(CoreConfig::for_tests(&dir), PlatformServices::in_memory())?;

    // 准备一个电台（验证 set_loved 对电台的收藏映射仍被保留）。
    let station = core
        .radio_add_custom(
            "Guard Radio".into(),
            "https://radio.example.com/stream.mp3".into(),
            None,
        )
        .await?;
    let radio_tid = station.id.track_id();
    assert_eq!(radio_tid.classify(), PlayableId::RadioStation(station.id));

    // 1) 电台收藏是刻意保留的合法路径。
    core.set_loved(radio_tid, true).await?;
    let (_, radio_state) = core.get_track_with_state(radio_tid).await?;
    assert!(
        radio_state.loved,
        "radio station favorite must be preserved"
    );
    core.set_loved(radio_tid, false).await?;

    // 2) 非资料库 ID（电台、播客、远端/临时媒体、非法边界值）在所有资料库写入接口上均统一返回 Unsupported。
    let podcast_tid = PodcastEpisodeId(17).track_id();
    let connect_tid = ConnectMediaId(23).track_id();
    let invalid_zero = TrackId(0);
    let invalid_min = TrackId(i64::MIN);
    let non_library_ids = [
        radio_tid,
        podcast_tid,
        connect_tid,
        invalid_zero,
        invalid_min,
    ];

    for tid in non_library_ids {
        assert_eq!(
            core.set_rating(tid, 5).await.unwrap_err().code,
            ErrorCode::Unsupported,
            "set_rating({tid:?})"
        );
        assert_eq!(
            core.set_track_overlay(tid, None).await.unwrap_err().code,
            ErrorCode::Unsupported,
            "set_track_overlay({tid:?})"
        );
        assert_eq!(
            core.set_track_tag_overrides(tid, TrackTagOverrides::default())
                .await
                .unwrap_err()
                .code,
            ErrorCode::Unsupported,
            "set_track_tag_overrides({tid:?})"
        );
        assert_eq!(
            core.clear_track_tag_overrides(tid).await.unwrap_err().code,
            ErrorCode::Unsupported,
            "clear_track_tag_overrides({tid:?})"
        );
        assert_eq!(
            core.read_track_file_tags(tid).await.unwrap_err().code,
            ErrorCode::Unsupported,
            "read_track_file_tags({tid:?})"
        );
        assert_eq!(
            core.write_track_tags(tid).await.unwrap_err().code,
            ErrorCode::Unsupported,
            "write_track_tags({tid:?})"
        );
        assert_eq!(
            core.restore_track_tags(tid).await.unwrap_err().code,
            ErrorCode::Unsupported,
            "restore_track_tags({tid:?})"
        );
        assert_eq!(
            core.delete_local_track_file(tid, false)
                .await
                .unwrap_err()
                .code,
            ErrorCode::Unsupported,
            "delete_local_track_file({tid:?})"
        );
        assert!(
            core.track_local_file_info(tid).await?.is_none(),
            "track_local_file_info({tid:?}) should be None"
        );
        assert!(
            core.track_tag_overrides(tid).await?.is_none(),
            "track_tag_overrides({tid:?}) should be None"
        );
        assert_eq!(
            core.set_lyrics(
                tid,
                Lyrics {
                    format: LyricsFormat::Plain,
                    content: "line".into(),
                    source: "manual".into(),
                    offset_ms: 0,
                    confidence: 1.0,
                },
            )
            .await
            .unwrap_err()
            .code,
            ErrorCode::Unsupported,
            "set_lyrics({tid:?})"
        );
        assert_eq!(
            core.set_lyrics_offset(tid, 100).await.unwrap_err().code,
            ErrorCode::Unsupported,
            "set_lyrics_offset({tid:?})"
        );
        assert_eq!(
            core.activate_lyrics(tid, 1).await.unwrap_err().code,
            ErrorCode::Unsupported,
            "activate_lyrics({tid:?})"
        );
        assert_eq!(
            core.search_lyric_versions(tid, "T".into(), "A".into())
                .await
                .unwrap_err()
                .code,
            ErrorCode::Unsupported,
            "search_lyric_versions({tid:?})"
        );
        assert_eq!(
            core.enrich_track(tid).await.unwrap_err().code,
            ErrorCode::Unsupported,
            "enrich_track({tid:?})"
        );
        assert_eq!(
            core.set_track_artwork(tid, None).await.unwrap_err().code,
            ErrorCode::Unsupported,
            "set_track_artwork({tid:?})"
        );
        assert_eq!(
            core.search_artwork_candidates(tid, "T".into(), "A".into(), None)
                .await
                .unwrap_err()
                .code,
            ErrorCode::Unsupported,
            "search_artwork_candidates({tid:?})"
        );
        assert_eq!(
            core.download_track(tid).await.unwrap_err().code,
            ErrorCode::Unsupported,
            "download_track({tid:?})"
        );
        assert_eq!(
            core.remove_download(tid).await.unwrap_err().code,
            ErrorCode::Unsupported,
            "remove_download({tid:?})"
        );
        assert!(core.offline_status(tid).await?.is_none());
        assert!(core.lyrics(tid).await?.is_none());
        assert!(core.lyrics_versions(tid).await?.is_empty());
        assert!(core.stored_lyric_versions(tid).await?.is_empty());
        assert!(core.artwork(tid).await?.is_none());
    }

    // 3) 非电台的非资料库 ID 调用 set_loved 应返回 Unsupported（不再静默成功）。
    for tid in [podcast_tid, connect_tid, invalid_zero, invalid_min] {
        assert_eq!(
            core.set_loved(tid, true).await.unwrap_err().code,
            ErrorCode::Unsupported,
            "set_loved({tid:?})"
        );
    }

    // 4) batch_write_track_tags 逐项报告 Unsupported，不中断整批。
    let batch = core
        .batch_write_track_tags(vec![radio_tid, podcast_tid, connect_tid, invalid_zero])
        .await?;
    assert_eq!(batch.len(), 4);
    assert!(batch
        .iter()
        .all(|item| item.result.is_none() && item.error_code == Some(ErrorCode::Unsupported)));

    // 5) add_to_playlist 拦截全部 5 种 EphemeralMediaKind + radio/podcast UID，允许标准目录 UID。
    let playlist = core.create_playlist("Guards".into()).await?;
    for kind in [
        EphemeralMediaKind::TrackCopy,
        EphemeralMediaKind::UnindexedVfs,
        EphemeralMediaKind::DroppedFile,
        EphemeralMediaKind::DlnaCast,
        EphemeralMediaKind::ConnectPeer,
    ] {
        let uid = format!("{}sample", kind.uid_prefix());
        assert_eq!(
            core.add_to_playlist(playlist, uid.clone(), None, None)
                .await
                .unwrap_err()
                .code,
            ErrorCode::Unsupported,
            "add_to_playlist({uid})"
        );
    }
    for uid in ["radio:1", "podcast:ep-1"] {
        assert_eq!(
            core.add_to_playlist(playlist, uid.to_string(), None, None)
                .await
                .unwrap_err()
                .code,
            ErrorCode::Unsupported,
            "add_to_playlist({uid})"
        );
    }
    assert!(core.playlist_items(playlist, 0, 20).await?.is_empty());

    let _ = std::fs::remove_dir_all(&dir);
    Ok(())
}
