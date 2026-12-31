//! Deterministic regression tests for Queue Stash invariants (macOS CI / Issue #33 follow-up).
//!
//! Reproduces and locks down every invariant deterministically on all OSes without relying on
//! platform-specific timing:
//! 1. Re-scanning / re-tagging files whose `TrackUid` changes (`UserDataMigrator::reconcile_relinks`
//!    and `sweep_orphans`) remaps `queue_stash` (`queue_json`, `current_track_id`) and
//!    `playback_state` (`queue_json`) onto the new `TrackId`s so stashes NEVER silently turn empty.
//! 2. Empty engine snapshots (via `play_tracks([])`, `queue_remove_indices`, or `save_playback_state`)
//!    can NEVER overwrite a saved `queue_stash` with `[]`.
//! 3. Back-to-back `queue_remove_indices` + `add_to_queue` / `play_next` (without waiting for the
//!    engine to publish an intermediate empty snapshot) still isolates the new queue lineage via
//!    `PlaybackSnapshot::queue_session_id` and NEVER clobbers the previously active stash.
//! 4. A queued `SetQueue` processed ahead of a concurrent `switch_queue_stash` (`RestoreQueue`)
//!    cannot match the target stash's pre-allocated `queue_session_id` and NEVER clobbers it.

#![allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]

use lekis_core::{CoreConfig, EventListener, LekisCore, PlatformServices};
use lekis_library::{PlaybackStateRow, ScannedFile, ScannedTags};
use lekis_types::{
    now_ms, CoreEvent, RepeatMode, Result, ShuffleMode, SourceConfig, SourceId, SourceKind,
    TrackId, TrackQuery, TrackSort,
};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

static REG_SEQ: AtomicU64 = AtomicU64::new(0);

fn test_root(tag: &str) -> PathBuf {
    let n = REG_SEQ.fetch_add(1, Ordering::Relaxed);
    let dir = std::env::temp_dir().join(format!(
        "lekis-queue-stash-reg-{tag}-{}-{n}",
        std::process::id()
    ));
    let _ = std::fs::remove_dir_all(&dir);
    std::fs::create_dir_all(&dir).unwrap();
    dir
}

fn write_silent_wav(path: &Path, duration_secs: u32) {
    let sample_rate: u32 = 8_000;
    let channels: u16 = 1;
    let bits_per_sample: u16 = 16;
    let num_samples = sample_rate * duration_secs;
    let data_bytes = num_samples * u32::from(channels) * u32::from(bits_per_sample / 8);
    let riff_size = 36 + data_bytes;
    let byte_rate = sample_rate * u32::from(channels) * u32::from(bits_per_sample / 8);
    let block_align = channels * (bits_per_sample / 8);

    let mut buf = Vec::with_capacity((44 + data_bytes) as usize);
    buf.extend_from_slice(b"RIFF");
    buf.extend_from_slice(&riff_size.to_le_bytes());
    buf.extend_from_slice(b"WAVE");
    buf.extend_from_slice(b"fmt ");
    buf.extend_from_slice(&16u32.to_le_bytes());
    buf.extend_from_slice(&1u16.to_le_bytes());
    buf.extend_from_slice(&channels.to_le_bytes());
    buf.extend_from_slice(&sample_rate.to_le_bytes());
    buf.extend_from_slice(&byte_rate.to_le_bytes());
    buf.extend_from_slice(&block_align.to_le_bytes());
    buf.extend_from_slice(&bits_per_sample.to_le_bytes());
    buf.extend_from_slice(b"data");
    buf.extend_from_slice(&data_bytes.to_le_bytes());
    buf.resize((44 + data_bytes) as usize, 0);
    std::fs::write(path, buf).unwrap();
}

async fn seed_manual_local_tracks(
    core: &LekisCore,
    music_dir: &Path,
    names: &[(&str, &str, &str)],
) -> Result<(SourceId, Vec<TrackId>)> {
    std::fs::create_dir_all(music_dir)?;
    let mut prepared = Vec::with_capacity(names.len());
    for (idx, &(file_name, title, artist)) in names.iter().enumerate() {
        let file_path = music_dir.join(file_name);
        write_silent_wav(&file_path, 30);
        let size = std::fs::metadata(&file_path)?.len();
        prepared.push((file_name, title, artist, size, 1_000 + idx as i64));
    }
    let root_str = music_dir.to_string_lossy().into_owned();
    let mut options = std::collections::BTreeMap::new();
    options.insert("scan_mode".into(), "manual".into());
    let source_id = core
        .add_source(SourceConfig {
            id: None,
            kind: SourceKind::Local,
            name: "Local Manual Test".into(),
            addresses: vec![root_str.clone()],
            root_path: root_str,
            credential_ref: None,
            options,
            enabled: true,
        })
        .await?;
    let scanned: Vec<ScannedFile> = prepared
        .into_iter()
        .map(|(file_name, title, artist, size, mtime_ms)| ScannedFile {
            source_id,
            path: file_name.into(),
            size,
            mtime_ms,
            tags: ScannedTags {
                title: title.into(),
                artists: vec![artist.into()],
                album: Some("Regression Album".into()),
                duration_ms: 30_000,
                ..Default::default()
            },
        })
        .collect();
    core.library_handle().upsert_scanned(scanned).await?;
    let rows = core
        .list_tracks(TrackQuery {
            sort: TrackSort::Title,
            offset: 0,
            limit: 50,
        })
        .await?;
    Ok((source_id, rows.into_iter().map(|r| r.id).collect()))
}

async fn wait_snapshot<F>(core: &LekisCore, pred: F)
where
    F: Fn(&lekis_core::PlaybackSnapshot) -> bool,
{
    let deadline = Instant::now() + Duration::from_secs(5);
    while Instant::now() < deadline {
        if pred(&core.playback_snapshot()) {
            return;
        }
        tokio::time::sleep(Duration::from_millis(10)).await;
    }
    panic!(
        "timed out waiting for playback snapshot; last = {:?}",
        core.playback_snapshot()
    );
}

#[tokio::test]
async fn rescan_retag_preserves_saved_queue_stash_and_playback_state() -> Result<()> {
    let root = test_root("rescan-retag");
    let music_dir = root.join("music");
    let core = LekisCore::new(CoreConfig::for_tests(&root), PlatformServices::in_memory())?;
    let (source_id, old_tracks) = seed_manual_local_tracks(
        &core,
        &music_dir,
        &[
            ("01.wav", "A - Original 1", "Original Artist"),
            ("02.wav", "B - Original 2", "Original Artist"),
        ],
    )
    .await?;

    let lib = core.library_handle();
    lib.save_playback_state(PlaybackStateRow {
        queue: vec![old_tracks[0], old_tracks[1]],
        current_index: 1,
        position_ms: 12_345,
        shuffle: ShuffleMode::Random,
        repeat: RepeatMode::All,
        volume: 0.8,
        updated_at: now_ms(),
        active_stash_id: None,
    })
    .await?;
    assert!(core.restore_playback_state().await?);
    let stash = core
        .stash_current_queue("Retagged Album".into(), None)
        .await?;

    // Simulate a re-scan (e.g. external tag edit or local folder watcher rescan) where both files
    // receive brand-new tags -> new TrackUids -> new TrackIds + orphan sweep of old TrackIds.
    let size0 = std::fs::metadata(music_dir.join("01.wav"))?.len();
    let size1 = std::fs::metadata(music_dir.join("02.wav"))?.len();
    lib.upsert_scanned(vec![
        ScannedFile {
            source_id,
            path: "01.wav".into(),
            size: size0,
            mtime_ms: 999_001,
            tags: ScannedTags {
                title: "01".into(),
                artists: Vec::new(),
                album: None,
                duration_ms: 30_000,
                ..Default::default()
            },
        },
        ScannedFile {
            source_id,
            path: "02.wav".into(),
            size: size1,
            mtime_ms: 999_002,
            tags: ScannedTags {
                title: "02".into(),
                artists: Vec::new(),
                album: None,
                duration_ms: 30_000,
                ..Default::default()
            },
        },
    ])
    .await?;

    let new_tracks: Vec<TrackId> = core
        .list_tracks(TrackQuery {
            sort: TrackSort::Title,
            offset: 0,
            limit: 10,
        })
        .await?
        .into_iter()
        .map(|r| r.id)
        .collect();
    assert_eq!(new_tracks.len(), 2);
    assert_ne!(
        new_tracks, old_tracks,
        "retagging must have created fresh TrackIds and swept old orphans"
    );

    // Saved stash & playback_state MUST have migrated to the new TrackIds instead of turning empty!
    let migrated_stash = lib
        .get_queue_stash(stash.summary.id)
        .await?
        .expect("stash survives retag");
    assert_eq!(migrated_stash.queue, new_tracks);
    assert_eq!(migrated_stash.dropped_missing_tracks, 0);
    assert_eq!(migrated_stash.current_index, 1);
    assert_eq!(migrated_stash.position_ms, 12_345);
    assert_eq!(migrated_stash.shuffle, ShuffleMode::Random);
    assert_eq!(migrated_stash.repeat, RepeatMode::All);

    let migrated_state = lib
        .load_playback_state()
        .await?
        .expect("playback_state survives retag");
    assert_eq!(migrated_state.queue, new_tracks);
    assert_eq!(migrated_state.active_stash_id, Some(stash.summary.id));

    // Switching to the migrated stash must succeed cleanly!
    core.start_new_queue(None).await?;
    let switched = core
        .switch_queue_stash(stash.summary.id, false, None)
        .await?;
    assert_eq!(switched.dropped_missing_tracks, 0);
    assert_eq!(switched.stash.summary.track_count, 2);
    assert_eq!(switched.stash.summary.current_track_id, Some(new_tracks[1]));

    drop(core);
    let _ = std::fs::remove_dir_all(&root);
    Ok(())
}

#[tokio::test]
async fn empty_snapshot_and_back_to_back_remove_enqueue_never_clobber_saved_stash() -> Result<()> {
    let root = test_root("empty-and-lineage-isolation");
    let music_dir = root.join("music");
    let core = Arc::new(LekisCore::new(
        CoreConfig::for_tests(&root),
        PlatformServices::in_memory(),
    )?);
    let (_source_id, tracks) = seed_manual_local_tracks(
        &core,
        &music_dir,
        &[
            ("01.wav", "A - Stash 1", "Artist A"),
            ("02.wav", "B - Stash 2", "Artist A"),
            ("03.wav", "C - Other 1", "Artist B"),
            ("04.wav", "D - Other 2", "Artist B"),
            ("05.wav", "E - Adhoc", "Artist C"),
        ],
    )
    .await?;

    let lib = core.library_handle();
    lib.save_playback_state(PlaybackStateRow {
        queue: vec![tracks[0], tracks[1]],
        current_index: 1,
        position_ms: 11_000,
        shuffle: ShuffleMode::Off,
        repeat: RepeatMode::All,
        volume: 0.75,
        updated_at: now_ms(),
        active_stash_id: None,
    })
    .await?;
    assert!(core.restore_playback_state().await?);
    let stash_a = core.stash_current_queue("Stash A".into(), None).await?;

    core.start_new_queue(None).await?;
    lib.save_playback_state(PlaybackStateRow {
        queue: vec![tracks[2], tracks[3]],
        current_index: 0,
        position_ms: 6_500,
        shuffle: ShuffleMode::Off,
        repeat: RepeatMode::One,
        volume: 0.75,
        updated_at: now_ms(),
        active_stash_id: None,
    })
    .await?;
    assert!(core.restore_playback_state().await?);
    let stash_b = core.stash_current_queue("Stash B".into(), None).await?;

    // 1. Replacing active Stash B with an empty queue (`play_tracks([], 0)`) + save must NEVER
    //    overwrite Stash B with `[]`.
    core.play_tracks(Vec::new(), 0)?;
    wait_snapshot(&core, |s| s.queue.is_empty()).await;
    assert_eq!(core.active_queue_stash_id(), None);
    core.save_playback_state().await?;

    let b_after_empty = lib
        .get_queue_stash(stash_b.summary.id)
        .await?
        .expect("Stash B intact after play_tracks([])");
    assert_eq!(b_after_empty.queue, vec![tracks[2], tracks[3]]);
    assert_eq!(b_after_empty.position_ms, 6_500);

    // 2. Back-to-back `queue_remove_indices([0, 1])` followed IMMEDIATELY (without awaiting an
    //    intermediate empty snapshot!) by `add_to_queue` and `play_next`: the engine's
    //    `queue_session_id` transitions on empty -> non-empty so Stash A is auto-detached and
    //    NEVER overwritten with `[tracks[4]]` when `save_playback_state()` runs!
    for use_play_next in [false, true] {
        core.switch_queue_stash(stash_a.summary.id, false, None)
            .await?;
        assert_eq!(core.active_queue_stash_id(), Some(stash_a.summary.id));

        core.queue_remove_indices(vec![0, 1])?;
        if use_play_next {
            core.play_next(vec![tracks[4]])?;
        } else {
            core.add_to_queue(vec![tracks[4]])?;
        }
        wait_snapshot(&core, |s| *s.queue == [tracks[4]]).await;
        core.pause()?;
        assert_eq!(core.active_queue_stash_id(), None);
        core.save_playback_state().await?;

        let a_preserved = lib
            .get_queue_stash(stash_a.summary.id)
            .await?
            .expect("Stash A preserved after back-to-back remove+enqueue");
        assert_eq!(a_preserved.queue, vec![tracks[0], tracks[1]]);
        assert_eq!(a_preserved.position_ms, 11_000);
    }

    // 3. Queue an adhoc `SetQueue([tracks[4]])` immediately ahead of `switch_queue_stash(B)` with
    //    an aggressive event-driven saver: `SetQueue`'s `queue_session_id` can NEVER match Stash B's
    //    pre-allocated `queue_session_id`, so Stash B is NEVER overwritten with `[tracks[4]]` or `[]`.
    struct SaveOnEvent {
        core: Arc<LekisCore>,
        handle: tokio::runtime::Handle,
        saves: Arc<Mutex<Vec<tokio::task::JoinHandle<Result<()>>>>>,
    }
    impl EventListener for SaveOnEvent {
        fn on_event(&self, event: CoreEvent) {
            if matches!(
                event,
                CoreEvent::QueueChanged { .. } | CoreEvent::PlaybackChanged { .. }
            ) {
                let core = self.core.clone();
                let task = self
                    .handle
                    .spawn(async move { core.save_playback_state().await });
                self.saves.lock().unwrap().push(task);
            }
        }
    }
    let saves = Arc::new(Mutex::new(Vec::new()));
    core.add_listener(Arc::new(SaveOnEvent {
        core: core.clone(),
        handle: tokio::runtime::Handle::current(),
        saves: saves.clone(),
    }));

    for _ in 0..5 {
        core.switch_queue_stash(stash_a.summary.id, false, None)
            .await?;
        core.play_tracks(vec![tracks[4]], 0)?;
        core.switch_queue_stash(stash_b.summary.id, false, None)
            .await?;
        core.save_playback_state().await?;
    }
    let pending: Vec<_> = std::mem::take(&mut *saves.lock().unwrap());
    for task in pending {
        task.await.unwrap()?;
    }

    let final_a = lib
        .get_queue_stash(stash_a.summary.id)
        .await?
        .expect("Stash A intact");
    let final_b = lib
        .get_queue_stash(stash_b.summary.id)
        .await?
        .expect("Stash B intact");
    assert_eq!(final_a.queue, vec![tracks[0], tracks[1]]);
    assert_eq!(final_b.queue, vec![tracks[2], tracks[3]]);

    drop(core);
    let _ = std::fs::remove_dir_all(&root);
    Ok(())
}

#[tokio::test]
async fn connect_play_index_preserves_active_queue_stash_and_shuffle_order() -> Result<()> {
    use lekis_core::connect::{
        ConnectEvent, ConnectListener, ConnectStartOptions, Control, PairStart,
    };

    struct ConnectEvents(Mutex<Vec<ConnectEvent>>);
    impl ConnectListener for ConnectEvents {
        fn on_connect_event(&self, event: ConnectEvent) {
            if let Ok(mut list) = self.0.lock() {
                list.push(event);
            }
        }
    }

    let server_root = test_root("connect-play-index-server");
    let client_root = test_root("connect-play-index-client");
    let music_dir = server_root.join("music");
    let server = LekisCore::new(
        CoreConfig::for_tests(&server_root),
        PlatformServices::in_memory(),
    )?;
    let client = LekisCore::new(
        CoreConfig::for_tests(&client_root),
        PlatformServices::in_memory(),
    )?;

    let (_src, tracks) = seed_manual_local_tracks(
        &server,
        &music_dir,
        &[
            ("01.wav", "A - One", "Artist"),
            ("02.wav", "B - Two", "Artist"),
            ("03.wav", "C - Three", "Artist"),
            ("04.wav", "D - Four", "Artist"),
            ("05.wav", "E - Five", "Artist"),
        ],
    )
    .await?;

    // Restore an explicit shuffled play order and bind it to an active queue stash.
    let shuffled_order = vec![tracks[3], tracks[1], tracks[4], tracks[0], tracks[2]];
    server
        .library_handle()
        .save_playback_state(PlaybackStateRow {
            queue: shuffled_order.clone(),
            current_index: 0,
            position_ms: 4_000,
            shuffle: ShuffleMode::Random,
            repeat: RepeatMode::All,
            volume: 0.7,
            updated_at: now_ms(),
            active_stash_id: None,
        })
        .await?;
    assert!(server.restore_playback_state().await?);
    wait_snapshot(&server, |s| {
        s.queue.as_ref() == shuffled_order.as_slice()
            && s.queue_index == Some(0)
            && s.shuffle == ShuffleMode::Random
    })
    .await;
    let stash = server
        .stash_current_queue("Shuffled Connect Stash".into(), None)
        .await?;
    let before_snap = server.playback_snapshot();
    assert_eq!(server.active_queue_stash_id(), Some(stash.summary.id));

    // Pair client -> server over loopback Connect socket.
    let events = Arc::new(ConnectEvents(Mutex::new(Vec::new())));
    server.add_connect_listener(events.clone());
    let port = server
        .connect_start(ConnectStartOptions {
            port: Some(0),
            mdns: false,
        })
        .await?;
    client
        .connect_start(ConnectStartOptions {
            port: Some(0),
            mdns: false,
        })
        .await?;
    let peer_id = client
        .connect_add_device("127.0.0.1".into(), port)
        .await?
        .device_id;
    assert_eq!(
        client.connect_pair(peer_id.clone()).await?,
        PairStart::NeedsCode
    );
    let code = {
        let deadline = Instant::now() + Duration::from_secs(5);
        let mut found = None;
        while Instant::now() < deadline {
            if let Some(c) = events.0.lock().unwrap().iter().find_map(|ev| match ev {
                ConnectEvent::PairingCode { code, .. } => Some(code.clone()),
                _ => None,
            }) {
                found = Some(c);
                break;
            }
            tokio::time::sleep(Duration::from_millis(20)).await;
        }
        found.expect("pairing code")
    };
    client.connect_pair_confirm(peer_id.clone(), code).await?;

    // Remote Control::PlayIndex { index: 3 } must jump in-place without detaching stash or reshuffling.
    client
        .connect_control(peer_id.clone(), Control::PlayIndex { index: 3 })
        .await?;
    wait_snapshot(&server, |s| s.queue_index == Some(3)).await;
    server.pause()?;

    let after_snap = server.playback_snapshot();
    assert_eq!(after_snap.queue.as_ref(), shuffled_order.as_slice());
    assert_eq!(after_snap.track_id, Some(shuffled_order[3]));
    assert_eq!(after_snap.shuffle, ShuffleMode::Random);
    assert_eq!(after_snap.queue_session_id, before_snap.queue_session_id);
    assert_eq!(server.active_queue_stash_id(), Some(stash.summary.id));

    // Saving playback state syncs the updated index into the still-active stash with order intact.
    server.save_playback_state().await?;
    let persisted = server
        .library_handle()
        .get_queue_stash(stash.summary.id)
        .await?
        .expect("stash persisted");
    assert_eq!(persisted.queue, shuffled_order);
    assert_eq!(persisted.current_index, 3);
    assert_eq!(persisted.shuffle, ShuffleMode::Random);

    // Out-of-range index clamps cleanly to the last track while still preserving stash & order.
    client
        .connect_control(peer_id.clone(), Control::PlayIndex { index: 999 })
        .await?;
    wait_snapshot(&server, |s| s.queue_index == Some(4)).await;
    server.pause()?;
    assert_eq!(
        server.playback_snapshot().queue.as_ref(),
        shuffled_order.as_slice()
    );
    assert_eq!(server.active_queue_stash_id(), Some(stash.summary.id));

    // Empty queue still returns an error.
    server.start_new_queue(None).await?;
    wait_snapshot(&server, |s| s.queue.is_empty()).await;
    assert!(client
        .connect_control(peer_id, Control::PlayIndex { index: 0 })
        .await
        .is_err());

    client.connect_stop().await?;
    server.connect_stop().await?;
    drop(client);
    drop(server);
    let _ = std::fs::remove_dir_all(&client_root);
    let _ = std::fs::remove_dir_all(&server_root);
    Ok(())
}
