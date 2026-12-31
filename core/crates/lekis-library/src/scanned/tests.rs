use super::*;
use crate::db::{test_util::temp_library, DbResultExt};
use crate::Library;
use lekis_types::filename_meta::parse_path_dir_and_numbers;
use lekis_types::{
    AudioProps, Codec, RepeatMode, Result, ShuffleMode, SourceConfig, SourceKind, TrackId,
    TrackQuery, TrackSort, TrackUid,
};
use rusqlite::params;
use std::collections::{BTreeMap, BTreeSet};

async fn add_local_source(lib: &Library) -> Result<SourceId> {
    lib.add_source(SourceConfig {
        id: None,
        kind: SourceKind::Local,
        name: "Music".into(),
        addresses: vec!["/music".into()],
        root_path: String::new(),
        credential_ref: None,
        options: BTreeMap::new(),
        enabled: true,
    })
    .await
}

fn sample(source_id: SourceId, path: &str, title: &str) -> ScannedFile {
    ScannedFile {
        source_id,
        path: path.into(),
        size: 1000,
        mtime_ms: 1,
        tags: ScannedTags {
            title: title.into(),
            artists: vec!["周杰伦".into()],
            album: Some("叶惠美".into()),
            duration_ms: 269_000,
            ..Default::default()
        },
    }
}

#[test]
fn parses_track_numbers_from_file_names_without_confusing_same_track_copies() {
    assert_eq!(
        parse_path_dir_and_numbers("Album/03.99%.mp3"),
        ("Album".to_string(), Some((None, 3)))
    );
    assert_eq!(
        parse_path_dir_and_numbers("Album/1-02.flac"),
        ("Album".to_string(), Some((Some(1), 2)))
    );
    assert_eq!(
        parse_path_dir_and_numbers("Album/01 - 02.ape"),
        ("Album".to_string(), Some((Some(1), 2)))
    );
    assert_eq!(
        parse_path_dir_and_numbers("Album/03.flac"),
        parse_path_dir_and_numbers("Album/03.mp3")
    );
}

#[tokio::test]
async fn upsert_then_list_and_search() -> Result<()> {
    let lib = temp_library("upsert")?;
    let source_id = add_local_source(&lib).await?;

    let stats = lib
        .upsert_scanned(vec![
            sample(source_id, "a/晴天.flac", "晴天"),
            sample(source_id, "a/以父之名.flac", "以父之名"),
        ])
        .await?;
    assert_eq!(
        stats,
        UpsertStats {
            added: 2,
            updated: 0
        }
    );

    let again = lib
        .upsert_scanned(vec![sample(source_id, "a/晴天.flac", "晴天")])
        .await?;
    assert_eq!(
        again,
        UpsertStats {
            added: 0,
            updated: 1
        }
    );

    let rows = lib
        .list_track_rows(TrackQuery {
            sort: TrackSort::Title,
            offset: 0,
            limit: 50,
        })
        .await?;
    assert_eq!(rows.len(), 2);
    assert!(rows.iter().all(|r| r.artist_line == "周杰伦"));

    let found = lib.search("晴天", 10).await?;
    assert_eq!(found.tracks.len(), 1);
    Ok(())
}

/// 同一个文件换了标签（uid 变了）：喜欢、播放次数和歌单条目跟着新曲目走，
/// 不会因为旧曲目被清理而丢掉。
#[tokio::test]
async fn retagged_file_keeps_user_data() -> Result<()> {
    let lib = temp_library("retag")?;
    let source_id = add_local_source(&lib).await?;

    let mut fallback = sample(source_id, "a/01 qing tian.flac", "01 qing tian");
    fallback.tags.album = None;
    fallback.tags.duration_ms = 0;
    lib.upsert_scanned(vec![fallback]).await?;
    let old = lib
        .list_track_rows(TrackQuery {
            sort: TrackSort::Title,
            offset: 0,
            limit: 10,
        })
        .await?;
    let old_uid = lib.get_track(old[0].id).await?.uid;
    lib.set_loved(old_uid.clone(), true).await?;
    let playlist = lib.create_playlist("mix", None).await?;
    lib.add_to_playlist(playlist, old_uid.clone(), None, None)
        .await?;

    lib.upsert_scanned(vec![sample(source_id, "a/01 qing tian.flac", "晴天")])
        .await?;
    let rows = lib
        .list_track_rows(TrackQuery {
            sort: TrackSort::Title,
            offset: 0,
            limit: 10,
        })
        .await?;
    assert_eq!(rows.len(), 1);
    assert_eq!(rows[0].title, "晴天");
    let new_uid = lib.get_track(rows[0].id).await?.uid;
    assert_ne!(new_uid, old_uid);

    assert!(lib.user_state(new_uid.clone()).await?.loved);
    let items = lib.playlist_items(playlist, 0, 10).await?;
    assert_eq!(items.len(), 1);
    assert_eq!(items[0].item.track_uid, new_uid.0);
    assert_eq!(items[0].track.as_ref().map(|t| t.id), Some(rows[0].id));
    Ok(())
}

/// 同一首歌的两个文件（同一源）都能入库：track 合并成一行，track_file 各留一行。
#[tokio::test]
async fn same_track_from_two_files_is_allowed() -> Result<()> {
    let lib = temp_library("two-files")?;
    let source_id = add_local_source(&lib).await?;

    lib.upsert_scanned(vec![
        sample(source_id, "a/晴天.flac", "晴天"),
        sample(source_id, "b/晴天.flac", "晴天"),
    ])
    .await?;

    let rows = lib
        .list_track_rows(TrackQuery {
            sort: TrackSort::Title,
            offset: 0,
            limit: 50,
        })
        .await?;
    assert_eq!(rows.len(), 1, "同一首歌只应有一条 track");
    Ok(())
}

#[tokio::test]
async fn touch_files_only_refreshes_last_seen() -> Result<()> {
    let lib = temp_library("touch")?;
    let source_id = add_local_source(&lib).await?;

    lib.upsert_scanned(vec![sample(source_id, "a.flac", "晴天")])
        .await?;
    assert_eq!(lib.touch_files(source_id, vec![]).await?, 0);
    assert_eq!(
        lib.touch_files(
            source_id,
            vec![("a.flac".into(), 1000, 1), ("missing.flac".into(), 500, 2),]
        )
        .await?,
        1
    );
    Ok(())
}

#[tokio::test]
async fn scannable_files_roundtrips_tags_and_content_sig() -> Result<()> {
    let lib = temp_library("scannable-roundtrip")?;
    let source_id = add_local_source(&lib).await?;

    let mut file = sample(source_id, "dir/01.flac", "晴天");
    file.tags.artists = vec!["周杰伦".into(), "费玉清".into()];
    file.tags.album_artists = vec!["周杰伦".into()];
    file.tags.genres = vec!["Pop".into(), "Mandopop".into()];
    file.tags.track_no = Some(3);
    file.tags.disc_no = Some(1);
    file.tags.year = Some(2003);
    file.tags.content_sig = Some("deadbeef00112233445566778899aabb".into());
    lib.upsert_scanned(vec![file.clone()]).await?;

    let back = lib.scannable_files(source_id).await?;
    assert_eq!(back.len(), 1);
    assert_eq!(back[0].path, "dir/01.flac");
    assert_eq!(back[0].tags.title, "晴天");
    assert_eq!(back[0].tags.artists, vec!["周杰伦", "费玉清"]);
    assert_eq!(back[0].tags.album_artists, vec!["周杰伦"]);
    assert_eq!(back[0].tags.track_no, Some(3));
    assert_eq!(back[0].tags.disc_no, Some(1));
    assert_eq!(back[0].tags.year, Some(2003));
    assert_eq!(
        back[0].content_sig(),
        Some("deadbeef00112233445566778899aabb")
    );
    Ok(())
}

#[tokio::test]
async fn touch_files_under_root_preserves_all_files_against_remove_unseen() -> Result<()> {
    let lib = temp_library("touch-under-root")?;
    let source_id = add_local_source(&lib).await?;

    lib.upsert_scanned(vec![
        sample(source_id, "root.flac", "Root Song"),
        sample(source_id, "sub/child.flac", "Child Song"),
    ])
    .await?;

    let cutoff = lekis_types::now_ms() + 1_000;
    // Wait or touch with current time; verify touch_files_under("") hits all rows.
    let touched = lib
        .touch_files_under(source_id, vec![String::new()])
        .await?;
    assert_eq!(touched, 2);

    // Ensure cutoff before touch preserves both rows.
    let removed = lib.remove_unseen_files(source_id, 0).await?;
    assert_eq!(removed, 0);
    assert_eq!(lib.track_count().await?, 2);

    // Cutoff in future removes unseen rows cleanly.
    let removed_future = lib.remove_unseen_files(source_id, cutoff).await?;
    assert_eq!(removed_future, 2);
    assert_eq!(lib.track_count().await?, 0);
    Ok(())
}

/// 构造包含各种边界情况的混合测试语料：
/// - 缺失标题/0 时长兜底文件；
/// - 纯数字文件名（`01.mp3` / `02.mp3` / `1-01.wav`）；
/// - 同专辑相同内嵌标题但不同前导曲号（`03.99% (インスト).mp3` / `04.上弦の月 (インスト).mp3`）；
/// - 同曲多格式副本（`03.99% (インスト).flac` 与 `03.99% (インスト).mp3`）；
/// - 普通带 MBID 曲目及用于跨批路径交换的 `000.flac` / `501.flac`。
fn mixed_permutation_corpus(source_id: SourceId) -> Vec<ScannedFile> {
    let flac_audio = Some(AudioProps {
        codec: Codec::Flac,
        sample_rate: 44_100,
        bit_depth: Some(16),
        channels: 2,
        bitrate_kbps: Some(900),
    });
    let mp3_audio = Some(AudioProps {
        codec: Codec::Mp3,
        sample_rate: 44_100,
        bit_depth: None,
        channels: 2,
        bitrate_kbps: Some(320),
    });

    vec![
        // 1. 缺失标题文件（同目录不同文件名）
        ScannedFile {
            source_id,
            path: "Missing/01.mp3".into(),
            size: 3_000_000,
            mtime_ms: 10,
            tags: ScannedTags {
                title: String::new(),
                album: Some("Missing".into()),
                duration_ms: 0,
                audio: mp3_audio.clone(),
                content_sig: Some("sig-missing-01".into()),
                ..Default::default()
            },
        },
        ScannedFile {
            source_id,
            path: "Missing/02.mp3".into(),
            size: 3_100_000,
            mtime_ms: 10,
            tags: ScannedTags {
                title: String::new(),
                album: Some("Missing".into()),
                duration_ms: 0,
                audio: mp3_audio.clone(),
                content_sig: Some("sig-missing-02".into()),
                ..Default::default()
            },
        },
        // 2. 纯数字文件名（保留原始 stem 作为标题）
        ScannedFile {
            source_id,
            path: "Numeric/01.mp3".into(),
            size: 4_000_000,
            mtime_ms: 10,
            tags: ScannedTags {
                title: "01".into(),
                album: Some("Numeric".into()),
                track_no: Some(1),
                duration_ms: 120_000,
                audio: mp3_audio.clone(),
                content_sig: Some("sig-num-01".into()),
                ..Default::default()
            },
        },
        ScannedFile {
            source_id,
            path: "Numeric/1-01.wav".into(),
            size: 14_000_000,
            mtime_ms: 10,
            tags: ScannedTags {
                title: "1-01".into(),
                album: Some("Numeric".into()),
                disc_no: Some(1),
                track_no: Some(1),
                duration_ms: 120_000,
                audio: flac_audio.clone(),
                content_sig: Some("sig-num-1-01".into()),
                ..Default::default()
            },
        },
        // 3. 同专辑同标题 + 不同前导曲号 + 同曲多格式副本 (03.flac + 03.mp3 合并, 04.mp3 独立)
        ScannedFile {
            source_id,
            path: "OST/03.99% (インスト).flac".into(),
            size: 24_000_000,
            mtime_ms: 10,
            tags: ScannedTags {
                title: "(インスト)".into(),
                artists: vec!["OST Composer".into()],
                album: Some("OST".into()),
                duration_ms: 199_000,
                audio: flac_audio.clone(),
                content_sig: Some("sig-ost-03-flac".into()),
                ..Default::default()
            },
        },
        ScannedFile {
            source_id,
            path: "OST/03.99% (インスト).mp3".into(),
            size: 4_800_000,
            mtime_ms: 10,
            tags: ScannedTags {
                title: "(インスト)".into(),
                artists: vec!["OST Composer".into()],
                album: Some("OST".into()),
                duration_ms: 199_400,
                audio: mp3_audio.clone(),
                content_sig: Some("sig-ost-03-mp3".into()),
                ..Default::default()
            },
        },
        ScannedFile {
            source_id,
            path: "OST/04.上弦の月 (インスト).mp3".into(),
            size: 4_790_000,
            mtime_ms: 10,
            tags: ScannedTags {
                title: "(インスト)".into(),
                artists: vec!["OST Composer".into()],
                album: Some("OST".into()),
                duration_ms: 199_200,
                audio: mp3_audio.clone(),
                content_sig: Some("sig-ost-04-mp3".into()),
                ..Default::default()
            },
        },
        // 4. 跨批次路径交换目标（000.flac 与 501.flac）
        ScannedFile {
            source_id,
            path: "Swap/000.flac".into(),
            size: 20_000_000,
            mtime_ms: 10,
            tags: ScannedTags {
                title: "Track Alpha".into(),
                artists: vec!["Swap Artist".into()],
                album: Some("Swap Album".into()),
                duration_ms: 210_000,
                audio: flac_audio.clone(),
                content_sig: Some("sig-swap-alpha".into()),
                ..Default::default()
            },
        },
        ScannedFile {
            source_id,
            path: "Swap/501.flac".into(),
            size: 22_000_000,
            mtime_ms: 10,
            tags: ScannedTags {
                title: "Track Beta".into(),
                artists: vec!["Swap Artist".into()],
                album: Some("Swap Album".into()),
                duration_ms: 225_000,
                audio: flac_audio,
                content_sig: Some("sig-swap-beta".into()),
                ..Default::default()
            },
        },
    ]
}

async fn snapshot_uid_to_paths(lib: &Library) -> Result<BTreeMap<String, BTreeSet<String>>> {
    lib.read(|conn| {
        let mut stmt = conn
            .prepare(
                "SELECT t.uid, f.path
                   FROM track t
                   JOIN track_file tf ON tf.track_id = t.id
                   JOIN file f ON f.id = tf.file_id",
            )
            .db()?;
        let mut map: BTreeMap<String, BTreeSet<String>> = BTreeMap::new();
        let rows = stmt
            .query_map([], |r| Ok((r.get::<_, String>(0)?, r.get::<_, String>(1)?)))
            .db()?;
        for row in rows {
            let (uid, path) = row.db()?;
            map.entry(uid).or_default().insert(path);
        }
        Ok(map)
    })
    .await
}

/// 排列不变性测试（Permutation Invariant Test）：
/// 对混合语料（空标题、纯数字文件名、同专辑同标题 `03.`/`04.`、多格式 `03.flac`+`03.mp3`、
/// `000.flac <-> 501.flac` 跨批交换），分别以正序、逆序、单条分批、乱序入库，
/// 必须产出完全一致的 `TrackUid -> paths` 映射，且在跨批交换后完整保留 `user_state` 与歌单。
#[tokio::test]
async fn permutation_invariant_uids_and_user_state_across_orders_and_swaps() -> Result<()> {
    // 1. 正序全量扫描作为基准。
    let base_lib = temp_library("perm-forward")?;
    let base_src = add_local_source(&base_lib).await?;
    let corpus = mixed_permutation_corpus(base_src);
    base_lib.upsert_scanned(corpus.clone()).await?;
    let expected = snapshot_uid_to_paths(&base_lib).await?;
    // 9 个文件中 OST/03.flac + OST/03.mp3 合并成 1 首，共 8 首曲目。
    assert_eq!(expected.len(), 8);
    assert!(
        expected.values().any(|paths| {
            paths.contains("OST/03.99% (インスト).flac")
                && paths.contains("OST/03.99% (インスト).mp3")
                && paths.len() == 2
        }),
        "03.flac and 03.mp3 must merge onto the same TrackUid"
    );

    // 2. 逆序全量扫描。
    let rev_lib = temp_library("perm-reverse")?;
    let rev_src = add_local_source(&rev_lib).await?;
    let mut rev_corpus = mixed_permutation_corpus(rev_src);
    rev_corpus.reverse();
    rev_lib.upsert_scanned(rev_corpus).await?;
    assert_eq!(
        snapshot_uid_to_paths(&rev_lib).await?,
        expected,
        "reverse order must produce identical TrackUid set"
    );

    // 3. 1-by-1 单条分批扫描（每次一个独立事务，中间不 sweep，末尾统一 sweep）。
    let one_lib = temp_library("perm-one-by-one")?;
    let one_src = add_local_source(&one_lib).await?;
    let one_corpus = mixed_permutation_corpus(one_src);
    for item in one_corpus {
        one_lib.upsert_scanned_batch(vec![item], false).await?;
    }
    one_lib.sweep_orphan_records().await?;
    assert_eq!(
        snapshot_uid_to_paths(&one_lib).await?,
        expected,
        "1-by-1 batches must produce identical TrackUid set"
    );

    // 4. 固定种子伪随机乱序扫描（把 04 放在 03.mp3 之前、03.flac 放在最后）。
    let shuf_lib = temp_library("perm-shuffled")?;
    let shuf_src = add_local_source(&shuf_lib).await?;
    let raw = mixed_permutation_corpus(shuf_src);
    let order = [6, 8, 1, 5, 3, 7, 0, 2, 4];
    for idx in order {
        shuf_lib
            .upsert_scanned_batch(vec![raw[idx].clone()], false)
            .await?;
    }
    shuf_lib.sweep_orphan_records().await?;
    assert_eq!(
        snapshot_uid_to_paths(&shuf_lib).await?,
        expected,
        "shuffled order must produce identical TrackUid set"
    );

    // 5. 验证跨批次 000.flac <-> 501.flac 路径交换后，TrackUid、loved、rating、playlist 全部原样保留。
    let alpha_uid = expected
        .iter()
        .find_map(|(uid, paths)| {
            paths
                .contains("Swap/000.flac")
                .then(|| TrackUid(uid.clone()))
        })
        .unwrap();
    let beta_uid = expected
        .iter()
        .find_map(|(uid, paths)| {
            paths
                .contains("Swap/501.flac")
                .then(|| TrackUid(uid.clone()))
        })
        .unwrap();
    base_lib.set_loved(alpha_uid.clone(), true).await?;
    base_lib.set_rating(alpha_uid.clone(), 5).await?;
    base_lib.set_rating(beta_uid.clone(), 2).await?;
    let pl = base_lib.create_playlist("Favorites", None).await?;
    base_lib
        .add_to_playlist(pl, alpha_uid.clone(), None, None)
        .await?;

    // 同时创建指向 Alpha / Beta 的队列暂存，验证跨批路径对调不会交叉污染或清空暂存。
    let alpha_id: TrackId = base_lib
        .read({
            let uid = alpha_uid.0.clone();
            move |c| {
                c.query_row("SELECT id FROM track WHERE uid = ?1", params![uid], |r| {
                    Ok(TrackId(r.get(0)?))
                })
                .db()
            }
        })
        .await?;
    let beta_id: TrackId = base_lib
        .read({
            let uid = beta_uid.0.clone();
            move |c| {
                c.query_row("SELECT id FROM track WHERE uid = ?1", params![uid], |r| {
                    Ok(TrackId(r.get(0)?))
                })
                .db()
            }
        })
        .await?;
    let alpha_stash = base_lib
        .create_queue_stash(
            "Alpha Stash".into(),
            crate::QueueStashWriteInput {
                queue: vec![alpha_id],
                current_index: 0,
                position_ms: 12_300,
                shuffle: ShuffleMode::Off,
                repeat: RepeatMode::Off,
                now_ms: 1_000,
            },
        )
        .await?;
    let beta_stash = base_lib
        .create_queue_stash(
            "Beta Stash".into(),
            crate::QueueStashWriteInput {
                queue: vec![beta_id],
                current_index: 0,
                position_ms: 4_500,
                shuffle: ShuffleMode::Off,
                repeat: RepeatMode::Off,
                now_ms: 1_100,
            },
        )
        .await?;

    // 构造交换后的两批：Batch 1 先扫 000.flac（现在是 Beta 的内容），Batch 2 再扫 501.flac（现在是 Alpha 的内容）。
    let mut swapped_000 = corpus[8].clone();
    swapped_000.path = "Swap/000.flac".into();
    swapped_000.mtime_ms = 20;
    let mut swapped_501 = corpus[7].clone();
    swapped_501.path = "Swap/501.flac".into();
    swapped_501.mtime_ms = 20;

    // Batch 1：Alpha 暂时失去唯一文件，应仅打上 missing_since 墓碑而不被误删。
    base_lib
        .upsert_scanned_batch(vec![swapped_000], false)
        .await?;
    let alpha_tombstone: Option<i64> = base_lib
        .read({
            let uid = alpha_uid.0.clone();
            move |c| {
                c.query_row(
                    "SELECT missing_since FROM track WHERE uid = ?1",
                    params![uid],
                    |r| r.get(0),
                )
                .db()
            }
        })
        .await?;
    assert!(
        alpha_tombstone.is_some(),
        "temporarily unlinked track during cross-batch swap must be tombstoned, not deleted"
    );

    // Batch 2：Alpha 在新路径 501.flac 重新挂载，墓碑清零。
    base_lib
        .upsert_scanned_batch(vec![swapped_501], false)
        .await?;
    base_lib.sweep_orphan_records().await?;

    let alpha_tombstone_after: Option<i64> = base_lib
        .read({
            let uid = alpha_uid.0.clone();
            move |c| {
                c.query_row(
                    "SELECT missing_since FROM track WHERE uid = ?1",
                    params![uid],
                    |r| r.get(0),
                )
                .db()
            }
        })
        .await?;
    assert_eq!(alpha_tombstone_after, None);

    let alpha_state = base_lib.user_state(alpha_uid.clone()).await?;
    let beta_state = base_lib.user_state(beta_uid.clone()).await?;
    assert!(alpha_state.loved);
    assert_eq!(alpha_state.rating, Some(5));
    assert!(!beta_state.loved);
    assert_eq!(beta_state.rating, Some(2));

    let items = base_lib.playlist_items(pl, 0, 10).await?;
    assert_eq!(items.len(), 1);
    assert_eq!(items[0].item.track_uid, alpha_uid.0);

    let alpha_stash_after = base_lib
        .get_queue_stash(alpha_stash.id)
        .await?
        .expect("alpha stash preserved");
    let beta_stash_after = base_lib
        .get_queue_stash(beta_stash.id)
        .await?
        .expect("beta stash preserved");
    assert_eq!(alpha_stash_after.queue, vec![alpha_id]);
    assert_eq!(alpha_stash_after.position_ms, 12_300);
    assert_eq!(beta_stash_after.queue, vec![beta_id]);
    assert_eq!(beta_stash_after.position_ms, 4_500);
    Ok(())
}

/// 物理文件移动并改名（无内嵌标签，导致文件名兜底标题与专辑改变、生成新 UID）：
/// 依靠 `content_sig` 在 `remove_unseen_files` 阶段自动迁移 loved / rating / playlist。
#[tokio::test]
async fn content_sig_preserves_user_data_across_fallback_move_and_rename() -> Result<()> {
    let lib = temp_library("content-sig-move")?;
    let source_id = add_local_source(&lib).await?;

    let original = ScannedFile {
        source_id,
        path: "Inbox/01.flac".into(),
        size: 12_345,
        mtime_ms: 100,
        tags: ScannedTags {
            title: "01".into(),
            album: Some("Inbox".into()),
            duration_ms: 180_000,
            content_sig: Some("aabbccddeeff00112233445566778899".into()),
            ..Default::default()
        },
    };
    lib.upsert_scanned(vec![original]).await?;
    let rows = lib
        .list_track_rows(TrackQuery {
            sort: TrackSort::Title,
            offset: 0,
            limit: 10,
        })
        .await?;
    let old_uid = lib.get_track(rows[0].id).await?.uid;
    lib.set_loved(old_uid.clone(), true).await?;
    lib.set_rating(old_uid.clone(), 4).await?;
    let pl = lib.create_playlist("Moved", None).await?;
    lib.add_to_playlist(pl, old_uid.clone(), None, None).await?;
    let old_track_id = rows[0].id;
    let moved_stash = lib
        .create_queue_stash(
            "Moved Stash".into(),
            crate::QueueStashWriteInput {
                queue: vec![old_track_id],
                current_index: 0,
                position_ms: 21_000,
                shuffle: ShuffleMode::Off,
                repeat: RepeatMode::All,
                now_ms: 5_000,
            },
        )
        .await?;
    lib.save_playback_state(crate::PlaybackStateRow {
        queue: vec![old_track_id],
        current_index: 0,
        position_ms: 21_000,
        shuffle: ShuffleMode::Off,
        repeat: RepeatMode::All,
        volume: 0.8,
        updated_at: 5_000,
        active_stash_id: Some(moved_stash.id),
    })
    .await?;

    // 模拟重扫：先在新路径看到同一物理文件（同 size + content_sig），再清理旧路径。
    let scan_started_at = lekis_types::now_ms() + 10;
    // 确保新文件 last_seen_at >= scan_started_at，这里通过直接睡眠 15ms 保证单调时钟递增。
    tokio::time::sleep(std::time::Duration::from_millis(15)).await;
    let moved = ScannedFile {
        source_id,
        path: "Favorites/My Renamed Track.flac".into(),
        size: 12_345,
        mtime_ms: 100,
        tags: ScannedTags {
            title: "My Renamed Track".into(),
            album: Some("Favorites".into()),
            duration_ms: 180_000,
            content_sig: Some("aabbccddeeff00112233445566778899".into()),
            ..Default::default()
        },
    };
    lib.upsert_scanned_batch(vec![moved], false).await?;
    let removed = lib.remove_unseen_files(source_id, scan_started_at).await?;
    assert_eq!(removed, 1);

    let after_rows = lib
        .list_track_rows(TrackQuery {
            sort: TrackSort::Title,
            offset: 0,
            limit: 10,
        })
        .await?;
    assert_eq!(after_rows.len(), 1);
    assert_eq!(after_rows[0].title, "My Renamed Track");
    let new_track_id = after_rows[0].id;
    let migrated_stash = lib
        .get_queue_stash(moved_stash.id)
        .await?
        .expect("moved stash preserved");
    assert_eq!(migrated_stash.queue, vec![new_track_id]);
    assert_eq!(migrated_stash.position_ms, 21_000);
    assert_eq!(migrated_stash.dropped_missing_tracks, 0);
    let migrated_summary = lib
        .get_queue_stash_summary(moved_stash.id)
        .await?
        .expect("moved stash summary");
    assert_eq!(migrated_summary.current_track_id, Some(new_track_id));
    let migrated_state = lib
        .load_playback_state()
        .await?
        .expect("playback_state preserved");
    assert_eq!(migrated_state.queue, vec![new_track_id]);
    assert_eq!(migrated_state.active_stash_id, Some(moved_stash.id));
    let new_uid = lib.get_track(after_rows[0].id).await?.uid;
    assert_ne!(new_uid, old_uid);

    let state = lib.user_state(new_uid.clone()).await?;
    assert!(
        state.loved,
        "loved flag must migrate across content_sig move"
    );
    assert_eq!(state.rating, Some(4));
    let items = lib.playlist_items(pl, 0, 10).await?;
    assert_eq!(items.len(), 1);
    assert_eq!(items[0].item.track_uid, new_uid.0);
    Ok(())
}

/// 回归测试：当源 A 上存在已被 `AlbumSlot` 消歧的曲目（`03.` 与 `04.`），且源 B 上恰好有另一首
/// 占用未消歧 `base_uid` 的同名曲目时，源 A 上 `03.` 凭 `content_sig` 发生重命名/复制，
/// 必须精确绑定回 `03.` 自身的 `AlbumSlot` 曲目，不能被源 B 占用的 `base_uid` 劫持。
#[tokio::test]
async fn content_sig_match_targets_disambiguated_slot_member_not_base_uid_track() -> Result<()> {
    let lib = temp_library("content-sig-slot-vs-base")?;
    let src_a = add_local_source(&lib).await?;
    let src_b = lib
        .add_source(SourceConfig {
            id: None,
            kind: SourceKind::Local,
            name: "Music B".into(),
            addresses: vec!["/music-b".into()],
            root_path: String::new(),
            credential_ref: None,
            options: BTreeMap::new(),
            enabled: true,
        })
        .await?;

    let mp3 = Some(AudioProps {
        codec: Codec::Mp3,
        sample_rate: 44_100,
        bit_depth: None,
        channels: 2,
        bitrate_kbps: Some(192),
    });

    // 1. 源 A 入库同专辑同标题的 03 与 04：两者对称消歧为各自的 AlbumSlot UID。
    lib.upsert_scanned(vec![
        ScannedFile {
            source_id: src_a,
            path: "OST/03.99% (インスト).mp3".into(),
            size: 4_810_000,
            mtime_ms: 10,
            tags: ScannedTags {
                title: "(インスト)".into(),
                artists: vec!["Composer".into()],
                album: Some("OST".into()),
                duration_ms: 199_000,
                audio: mp3.clone(),
                content_sig: Some("sig-slot-03".into()),
                ..Default::default()
            },
        },
        ScannedFile {
            source_id: src_a,
            path: "OST/04.上弦の月 (インスト).mp3".into(),
            size: 4_790_000,
            mtime_ms: 10,
            tags: ScannedTags {
                title: "(インスト)".into(),
                artists: vec!["Composer".into()],
                album: Some("OST".into()),
                duration_ms: 199_000,
                audio: mp3.clone(),
                content_sig: Some("sig-slot-04".into()),
                ..Default::default()
            },
        },
    ])
    .await?;

    // 2. 源 B 入库一首无曲号且占着未消歧 base_uid 的同名曲目。
    lib.upsert_scanned(vec![ScannedFile {
        source_id: src_b,
        path: "Misc/Bonus.mp3".into(),
        size: 5_000_000,
        mtime_ms: 10,
        tags: ScannedTags {
            title: "(インスト)".into(),
            artists: vec!["Composer".into()],
            album: Some("OST".into()),
            duration_ms: 199_000,
            audio: mp3.clone(),
            content_sig: Some("sig-other-source-base".into()),
            ..Default::default()
        },
    }])
    .await?;

    let before = snapshot_uid_to_paths(&lib).await?;
    assert_eq!(before.len(), 3);
    let slot03_uid = before
        .iter()
        .find_map(|(uid, paths)| {
            paths
                .contains("OST/03.99% (インスト).mp3")
                .then(|| uid.clone())
        })
        .unwrap();
    let base_uid = TrackUid::from_metadata("Composer", "(インスト)", "OST", 199_000).0;
    assert_ne!(slot03_uid, base_uid);
    assert!(
        before
            .get(&base_uid)
            .is_some_and(|p| p.contains("Misc/Bonus.mp3")),
        "source B track should hold base_uid"
    );

    // 3. 源 A 上 03 被复制/重命名为无曲号新路径，携带相同的 (source_id, size, content_sig)。
    lib.upsert_scanned(vec![ScannedFile {
        source_id: src_a,
        path: "OST/Renamed Copy.mp3".into(),
        size: 4_810_000,
        mtime_ms: 20,
        tags: ScannedTags {
            title: "(インスト)".into(),
            artists: vec!["Composer".into()],
            album: Some("OST".into()),
            duration_ms: 199_000,
            audio: mp3,
            content_sig: Some("sig-slot-03".into()),
            ..Default::default()
        },
    }])
    .await?;

    let after = snapshot_uid_to_paths(&lib).await?;
    assert_eq!(after.len(), 3);
    assert!(
        after
            .get(&slot03_uid)
            .is_some_and(|p| p.contains("OST/Renamed Copy.mp3")),
        "content_sig match must bind to the disambiguated slot-03 track"
    );
    assert!(
        !after
            .get(&base_uid)
            .is_some_and(|p| p.contains("OST/Renamed Copy.mp3")),
        "content_sig match must not be hijacked by an unrelated base_uid track"
    );
    Ok(())
}
