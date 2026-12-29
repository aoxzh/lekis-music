#![allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]

use super::file_io::{legacy_backup_path_for, read_backup, temp_path, FORCE_POST_WRITE_FAILURE};
use super::*;
use crate::db::{test_util::temp_library, DbResultExt};
use crate::{Library, ScannedFile, ScannedTags};
use lekis_types::{now_ms, SourceConfig, SourceId, SourceKind, TrackQuery, TrackSort};
use rusqlite::params;
use std::collections::BTreeMap;

const MP3_FIXTURE: &[u8] = include_bytes!("../../testdata/minimal.mp3");
const FLAC_FIXTURE: &[u8] = include_bytes!("../../testdata/minimal.flac");
const OPUS_FIXTURE: &[u8] = include_bytes!("../../testdata/minimal.opus");
const OGG_FIXTURE: &[u8] = include_bytes!("../../testdata/minimal.ogg");
const M4A_FIXTURE: &[u8] = include_bytes!("../../testdata/minimal.m4a");
const AAC_FIXTURE: &[u8] = include_bytes!("../../testdata/minimal.aac");

struct TestLibrary {
    library: Library,
    source_id: SourceId,
    root: PathBuf,
}

fn temp_root(name: &str) -> PathBuf {
    let root = std::env::temp_dir().join(format!(
        "lekis-tag-edit-{name}-{}-{}",
        std::process::id(),
        now_ms()
    ));
    let _ = std::fs::remove_dir_all(&root);
    std::fs::create_dir_all(&root).unwrap();
    root
}

async fn setup(name: &str, kind: SourceKind) -> TestLibrary {
    let library = temp_library(name).unwrap();
    let root = temp_root(name);
    let source_id = library
        .add_source(SourceConfig {
            id: None,
            kind,
            name: "local".into(),
            addresses: vec![],
            root_path: root.to_string_lossy().into_owned(),
            credential_ref: None,
            options: BTreeMap::new(),
            enabled: true,
        })
        .await
        .unwrap();
    TestLibrary {
        library,
        source_id,
        root,
    }
}

async fn add_file(env: &TestLibrary, name: &str, bytes: &[u8], title: &str) -> TrackId {
    let path = env.root.join(name);
    if let Some(parent) = path.parent() {
        std::fs::create_dir_all(parent).unwrap();
    }
    std::fs::write(&path, bytes).unwrap();
    let relative = name.replace('\\', "/");
    env.library
        .upsert_scanned(vec![ScannedFile {
            source_id: env.source_id,
            path: relative,
            size: bytes.len() as u64,
            mtime_ms: 1,
            tags: ScannedTags {
                title: title.into(),
                artists: vec!["原艺人".into()],
                album: Some("原专辑".into()),
                duration_ms: 1000,
                ..Default::default()
            },
        }])
        .await
        .unwrap();
    track_id_by_title(&env.library, title).await
}

async fn track_id_by_title(library: &Library, title: &str) -> TrackId {
    library
        .list_track_rows(TrackQuery {
            sort: TrackSort::Title,
            offset: 0,
            limit: 100,
        })
        .await
        .unwrap()
        .into_iter()
        .find(|row| row.title == title)
        .unwrap()
        .id
}

fn sample_overrides() -> TrackTagOverrides {
    TrackTagOverrides {
        title: Some("新标题".into()),
        artist: Some("新艺人 / 合作艺人".into()),
        album: Some("新专辑".into()),
        album_artist: Some("新专辑艺人".into()),
        track_no: Some(7),
        disc_no: Some(2),
        year: Some(2024),
        genre: Some("流行; 摇滚".into()),
        comment: Some("测试评论".into()),
        composer: Some("作曲人".into()),
        lyricist: Some("作词人".into()),
        musicbrainz_track_id: Some("11111111-1111-1111-1111-111111111111".into()),
        musicbrainz_album_id: Some("22222222-2222-2222-2222-222222222222".into()),
    }
}

#[tokio::test]
async fn overrides_win_in_rows_detail_and_search() {
    let env = setup("precedence", SourceKind::Local).await;
    let id = add_file(&env, "song.mp3", MP3_FIXTURE, "文件标题").await;

    let fields = TrackTagOverrides {
        title: Some("覆盖标题".into()),
        artist: Some("覆盖艺人".into()),
        album: Some("覆盖专辑".into()),
        genre: Some("流派甲; 流派乙".into()),
        year: Some(2020),
        track_no: Some(4),
        disc_no: Some(1),
        musicbrainz_track_id: Some("33333333-3333-3333-3333-333333333333".into()),
        ..Default::default()
    };
    env.library
        .set_track_tag_overrides(id, fields.clone())
        .await
        .unwrap();
    assert_eq!(
        env.library.track_tag_overrides(id).await.unwrap(),
        Some(fields)
    );

    let rows = env
        .library
        .list_track_rows(TrackQuery {
            sort: TrackSort::Title,
            offset: 0,
            limit: 10,
        })
        .await
        .unwrap();
    assert_eq!(rows[0].title, "覆盖标题");
    assert_eq!(rows[0].artist_line, "覆盖艺人");
    assert_eq!(rows[0].album_title.as_deref(), Some("覆盖专辑"));

    let track = env.library.get_track(id).await.unwrap();
    assert_eq!(track.title, "覆盖标题");
    assert_eq!(track.artists[0].name, "覆盖艺人");
    assert_eq!(track.year, Some(2020));
    assert_eq!(track.track_no, Some(4));
    assert_eq!(track.genres, vec!["流派甲", "流派乙"]);
    assert_eq!(
        track.mbid_recording.as_deref(),
        Some("33333333-3333-3333-3333-333333333333")
    );

    let found = env.library.search("覆盖标题", 10).await.unwrap();
    assert_eq!(found.tracks.len(), 1);
    assert_eq!(found.tracks[0].id, id);

    env.library.clear_track_tag_overrides(id).await.unwrap();
    assert!(env.library.track_tag_overrides(id).await.unwrap().is_none());
    assert_eq!(env.library.get_track(id).await.unwrap().title, "文件标题");
}

#[tokio::test]
async fn writes_all_supported_formats_with_backup_and_restore() {
    let cases: [(&str, &[u8]); 9] = [
        ("song.mp3", MP3_FIXTURE),
        ("song.flac", FLAC_FIXTURE),
        ("song.opus", OPUS_FIXTURE),
        ("song.ogg", OGG_FIXTURE),
        ("song.m4a", M4A_FIXTURE),
        ("song.aac", AAC_FIXTURE),
        ("song.wav", WAV_FIXTURE),
        ("song.aiff", AIFF_FIXTURE),
        ("song.ape", APE_FIXTURE),
    ];
    for (name, bytes) in cases {
        let env = setup(
            &format!("format-{}", name.replace('.', "-")),
            SourceKind::Local,
        )
        .await;
        let id = add_file(&env, name, bytes, "格式测试").await;
        let before = env.library.read_track_file_tags(id).await.unwrap();
        let audio_path = env.root.join(name);
        let backup_path = backup_path_for(&audio_path);
        let _ = std::fs::remove_file(&backup_path);
        assert!(!backup_path.exists());

        env.library
            .set_track_tag_overrides(id, sample_overrides())
            .await
            .unwrap();
        let result = env
            .library
            .write_track_tags(id)
            .await
            .unwrap_or_else(|e| panic!("{name} 写回失败: {e:?}"));
        assert_eq!(result.track_id, id);
        assert_eq!(result.fields.len(), 13);
        assert!(backup_path.exists(), "{name} 没有生成备份");
        assert_eq!(result.backup_path, backup_path.to_string_lossy());
        assert!(
            !legacy_backup_path_for(&audio_path).exists(),
            "备份不应污染用户音乐目录"
        );

        let after = env.library.read_track_file_tags(id).await.unwrap();
        assert_eq!(after, sample_overrides(), "{name} 写回后读出的标签不一致");
        let backup = read_backup(&backup_path).unwrap();
        assert_eq!(backup.tags, before);
        assert!(backup.file_size > 0);
        assert!(backup.file_mtime_ms > 0);

        env.library.restore_track_tags(id).await.unwrap();
        let restored = env.library.read_track_file_tags(id).await.unwrap();
        assert_eq!(restored, before, "{name} 恢复后不一致");
        assert!(env.library.track_tag_overrides(id).await.unwrap().is_none());
        let _ = std::fs::remove_file(&backup_path);
    }
}

#[tokio::test]
async fn batch_write_reports_per_item_failures() {
    let env = setup("batch", SourceKind::Local).await;
    let good = add_file(&env, "good.mp3", MP3_FIXTURE, "好文件").await;
    let bad = add_file(&env, "bad.dsf", DSF_FIXTURE, "不支持格式").await;
    env.library
        .set_track_tag_overrides(good, sample_overrides())
        .await
        .unwrap();
    env.library
        .set_track_tag_overrides(
            bad,
            TrackTagOverrides {
                title: Some("坏标题".into()),
                ..Default::default()
            },
        )
        .await
        .unwrap();

    let report = env
        .library
        .batch_write_track_tags(vec![good, bad, TrackId(999_999)])
        .await
        .unwrap();
    assert_eq!(report.len(), 3);
    assert!(report[0].result.is_some());
    assert_eq!(report[1].error_code, Some(ErrorCode::Unsupported));
    assert_eq!(report[2].error_code, Some(ErrorCode::NotFound));
}

#[tokio::test]
async fn remote_source_and_missing_file_are_rejected() {
    let env = setup("remote", SourceKind::OpenSubsonic).await;
    let path = env.root.join("remote.mp3");
    std::fs::write(&path, MP3_FIXTURE).unwrap();
    env.library
        .upsert_scanned(vec![ScannedFile {
            source_id: env.source_id,
            path: "remote.mp3".into(),
            size: MP3_FIXTURE.len() as u64,
            mtime_ms: 1,
            tags: ScannedTags {
                title: "远程曲目".into(),
                artists: vec!["远程艺人".into()],
                ..Default::default()
            },
        }])
        .await
        .unwrap();
    let id = track_id_by_title(&env.library, "远程曲目").await;
    let error = env
        .library
        .set_track_tag_overrides(
            id,
            TrackTagOverrides {
                title: Some("改不了".into()),
                ..Default::default()
            },
        )
        .await
        .unwrap_err();
    assert_eq!(error.code, ErrorCode::Unsupported);

    let local = setup("missing-file", SourceKind::Local).await;
    let id = add_file(&local, "gone.mp3", MP3_FIXTURE, "会消失").await;
    std::fs::remove_file(local.root.join("gone.mp3")).unwrap();
    let error = local
        .library
        .set_track_tag_overrides(
            id,
            TrackTagOverrides {
                title: Some("不存在".into()),
                ..Default::default()
            },
        )
        .await
        .unwrap_err();
    assert_eq!(error.code, ErrorCode::NotFound);
}

#[tokio::test]
async fn readonly_file_fails_without_touching_it() {
    let env = setup("readonly", SourceKind::Local).await;
    let id = add_file(&env, "readonly.mp3", MP3_FIXTURE, "只读文件").await;
    env.library
        .set_track_tag_overrides(
            id,
            TrackTagOverrides {
                title: Some("写不进去".into()),
                ..Default::default()
            },
        )
        .await
        .unwrap();
    let path = env.root.join("readonly.mp3");
    let before = std::fs::read(&path).unwrap();
    let mut permissions = std::fs::metadata(&path).unwrap().permissions();
    permissions.set_readonly(true);
    std::fs::set_permissions(&path, permissions).unwrap();

    let error = env.library.write_track_tags(id).await.unwrap_err();
    assert_eq!(error.code, ErrorCode::PermissionDenied);
    assert_eq!(std::fs::read(&path).unwrap(), before);

    let mut permissions = std::fs::metadata(&path).unwrap().permissions();
    #[allow(clippy::permissions_set_readonly_false)]
    permissions.set_readonly(false);
    std::fs::set_permissions(&path, permissions).unwrap();
}

#[tokio::test]
async fn failed_write_restores_from_backup() {
    let env = setup("rollback", SourceKind::Local).await;
    let id = add_file(&env, "rollback.mp3", MP3_FIXTURE, "回滚文件").await;
    let before = env.library.read_track_file_tags(id).await.unwrap();
    env.library
        .set_track_tag_overrides(
            id,
            TrackTagOverrides {
                title: Some("失败的标题".into()),
                ..Default::default()
            },
        )
        .await
        .unwrap();
    *FORCE_POST_WRITE_FAILURE.lock().unwrap() = Some(env.root.join("rollback.mp3"));
    let error = env.library.write_track_tags(id).await.unwrap_err();
    assert!(error.message.contains("forced post-write failure"));
    let after = env.library.read_track_file_tags(id).await.unwrap();
    assert_eq!(after, before, "失败后没有从备份恢复");
}

#[tokio::test]
async fn invalid_overrides_are_rejected() {
    let env = setup("validation", SourceKind::Local).await;
    let id = add_file(&env, "validation.mp3", MP3_FIXTURE, "校验").await;
    let nul = TrackTagOverrides {
        title: Some("坏\0标题".into()),
        ..Default::default()
    };
    assert_eq!(
        env.library
            .set_track_tag_overrides(id, nul)
            .await
            .unwrap_err()
            .code,
        ErrorCode::InvalidArgument
    );
    let year = TrackTagOverrides {
        year: Some(99),
        ..Default::default()
    };
    assert_eq!(
        env.library
            .set_track_tag_overrides(id, year)
            .await
            .unwrap_err()
            .code,
        ErrorCode::InvalidArgument
    );

    let broken = add_file(&env, "broken.mp3", b"not audio", "坏文件").await;
    assert_eq!(
        env.library
            .read_track_file_tags(broken)
            .await
            .unwrap_err()
            .code,
        ErrorCode::Decode
    );
    env.library
        .set_track_tag_overrides(
            broken,
            TrackTagOverrides {
                title: Some("坏标题".into()),
                ..Default::default()
            },
        )
        .await
        .unwrap();
    assert_eq!(
        env.library.write_track_tags(broken).await.unwrap_err().code,
        ErrorCode::Decode
    );
}

const WAV_FIXTURE: &[u8] = b"RIFF\x28\x00\x00\x00WAVEfmt \x10\x00\x00\x00\x01\x00\x01\x00\x44\xac\x00\x00\x88\x58\x01\x00\x02\x00\x10\x00data\x04\x00\x00\x00\x00\x00\x00\x00";

const AIFF_FIXTURE: &[u8] = &[
    b'F', b'O', b'R', b'M', 0, 0, 0, 48, b'A', b'I', b'F', b'F', b'C', b'O', b'M', b'M', 0, 0, 0,
    18, 0, 1, 0, 0, 0, 1, 0, 16, 0x40, 0x0e, 0xac, 0x44, 0, 0, 0, 0, 0, 0, b'S', b'S', b'N', b'D',
    0, 0, 0, 10, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
];

const APE_FIXTURE: &[u8] = &[
    b'M', b'A', b'C', b' ', 0x96, 0x0f, 0x00, 0x00, 52, 0, 0, 0, 24, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    0, 4, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0xd0,
    0x07, 0x00, 0x00, 0x00, 0x20, 0x00, 0x00, 0x10, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x10,
    0x00, 0x01, 0x00, 0x44, 0xac, 0x00, 0x00, 0, 0, 0, 0,
];

const DSF_FIXTURE: &[u8] = b"DSD \x1c\x00\x00\x00\x00\x00\x00\x00\x40\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00";

#[tokio::test]
async fn restore_falls_back_to_legacy_sidecar_backup_and_cleans_it_up() {
    let env = setup("legacy-restore", SourceKind::Local).await;
    let id = add_file(&env, "legacy.wav", WAV_FIXTURE, "旧备份测试").await;
    let audio_path = env.root.join("legacy.wav");
    let original = env.library.read_track_file_tags(id).await.unwrap();

    env.library
        .set_track_tag_overrides(
            id,
            TrackTagOverrides {
                title: Some("已修改标题".into()),
                ..Default::default()
            },
        )
        .await
        .unwrap();
    let written = env.library.write_track_tags(id).await.unwrap();
    let legacy_path = legacy_backup_path_for(&audio_path);
    std::fs::copy(&written.backup_path, &legacy_path).unwrap();
    std::fs::remove_file(&written.backup_path).unwrap();
    assert!(legacy_path.is_file());

    env.library.restore_track_tags(id).await.unwrap();
    assert_eq!(
        env.library.read_track_file_tags(id).await.unwrap(),
        original
    );
    assert!(
        !legacy_path.exists(),
        "恢复旧版备份后应自动清理音乐目录中的旧备份"
    );
}

#[tokio::test]
async fn write_and_restore_reject_cue_tracks_while_db_overrides_work() {
    let env = setup("cue-tag-guard", SourceKind::Local).await;
    std::fs::write(env.root.join("disc.wav"), WAV_FIXTURE).unwrap();
    env.library
        .upsert_cue_file(
            env.source_id,
            "disc.wav".into(),
            WAV_FIXTURE.len() as u64,
            10,
            None,
            "disc.cue".into(),
            vec![
                crate::CueTrackSlice {
                    start_ms: 0,
                    end_ms: Some(120_000),
                    tags: crate::ScannedTags {
                        title: "Track 1".into(),
                        artists: vec!["Artist".into()],
                        album: Some("Disc".into()),
                        duration_ms: 120_000,
                        ..Default::default()
                    },
                },
                crate::CueTrackSlice {
                    start_ms: 120_000,
                    end_ms: None,
                    tags: crate::ScannedTags {
                        title: "Track 2".into(),
                        artists: vec!["Artist".into()],
                        album: Some("Disc".into()),
                        duration_ms: 120_000,
                        ..Default::default()
                    },
                },
            ],
        )
        .await
        .unwrap();
    let rows = env
        .library
        .list_track_rows(lekis_types::TrackQuery {
            sort: lekis_types::TrackSort::Title,
            offset: 0,
            limit: 10,
        })
        .await
        .unwrap();
    let tid = rows[0].id;
    env.library
        .set_track_tag_overrides(
            tid,
            TrackTagOverrides {
                title: Some("Custom Cue Title".into()),
                ..Default::default()
            },
        )
        .await
        .unwrap();
    let write_err = env.library.write_track_tags(tid).await.unwrap_err();
    assert_eq!(write_err.code, lekis_types::ErrorCode::Unsupported);
    let restore_err = env.library.restore_track_tags(tid).await.unwrap_err();
    assert_eq!(restore_err.code, lekis_types::ErrorCode::Unsupported);
}

#[tokio::test]
async fn local_tag_target_falls_back_to_addresses_when_root_path_is_empty() {
    let env = setup("empty-root-fallback", SourceKind::Local).await;
    std::fs::write(env.root.join("song.wav"), WAV_FIXTURE).unwrap();
    let root_str = env.root.to_string_lossy().into_owned();
    let sid = env.source_id;
    env.library
        .write(move |c| {
            c.execute(
                "UPDATE source SET root_path = '', addresses_json = ?1 WHERE id = ?2",
                params![serde_json::to_string(&vec![root_str]).unwrap(), sid.0],
            )
            .db()?;
            Ok(())
        })
        .await
        .unwrap();
    env.library
        .upsert_scanned(vec![crate::ScannedFile {
            source_id: sid,
            path: "song.wav".into(),
            size: WAV_FIXTURE.len() as u64,
            mtime_ms: 10,
            tags: crate::ScannedTags {
                title: "Legacy".into(),
                artists: vec!["Artist".into()],
                album: Some("Album".into()),
                duration_ms: 1_000,
                ..Default::default()
            },
        }])
        .await
        .unwrap();
    let tid = env
        .library
        .list_track_rows(lekis_types::TrackQuery {
            sort: lekis_types::TrackSort::Title,
            offset: 0,
            limit: 10,
        })
        .await
        .unwrap()[0]
        .id;

    env.library
        .set_track_tag_overrides(
            tid,
            TrackTagOverrides {
                title: Some("Updated Title".into()),
                ..Default::default()
            },
        )
        .await
        .unwrap();
    let written = env
        .library
        .write_track_tags(tid)
        .await
        .expect("write_track_tags should resolve addresses[0] fallback");
    assert_eq!(written.track_id, tid);
    assert_eq!(
        std::path::PathBuf::from(&written.file_path),
        env.root.join("song.wav")
    );
}

#[tokio::test]
async fn write_track_tags_syncs_base_db_rows_and_long_cjk_names_stay_under_255_bytes() {
    let env = setup("base-sync-cjk", SourceKind::Local).await;
    let id = add_file(&env, "sync.mp3", MP3_FIXTURE, "原始标题").await;
    env.library
        .set_track_tag_overrides(
            id,
            TrackTagOverrides {
                title: Some("写回后的新标题".into()),
                artist: Some("新歌手".into()),
                album: Some("新专辑".into()),
                ..Default::default()
            },
        )
        .await
        .unwrap();
    env.library.write_track_tags(id).await.unwrap();
    env.library.clear_track_tag_overrides(id).await.unwrap();
    let row = env.library.track_row(id).await.unwrap();
    assert_eq!(row.title, "写回后的新标题");
    assert_eq!(row.artist_line, "新歌手");
    assert_eq!(row.album_title.as_deref(), Some("新专辑"));

    let long_cjk = format!("{}.flac", "测".repeat(80));
    let fake_path = env.root.join(&long_cjk);
    let backup = backup_path_for(&fake_path);
    let tmp = temp_path(&env.root, &fake_path).unwrap();
    assert!(
        backup.file_name().unwrap().len() <= 200,
        "backup filename too long: {}",
        backup.file_name().unwrap().len()
    );
    assert!(
        tmp.file_name().unwrap().len() <= 200,
        "temp filename too long: {}",
        tmp.file_name().unwrap().len()
    );
}
