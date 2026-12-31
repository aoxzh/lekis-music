//! End-to-end integration tests for Issue #33 (Named Queue Sessions / Queue Stash).
//!
//! Verifies real `LekisCore` + SQLite migration 23 + `PlaybackEngine` behavior across:
//! - saving, listing, switching, and preserving exact play order / index / ms position / shuffle / repeat;
//! - atomic bookmark sync in `save_playback_state` and restoring `active_stash_id` across restarts;
//! - detaching & flushing the active stash before `play_tracks` so new playback never clobbers a saved stash;
//! - switching away from an unsaved queue (`has_previous_unsaved` + `stash_last_replaced_queue` & `stash_current_as`);
//! - `start_new_queue`, `rename_queue_stash`, and `delete_queue_stash` (clearing binding without stopping playback);
//! - rejecting ephemeral-only (`DroppedFile`) queues with `ErrorCode::Unsupported`;
//! - refusing to switch to an all-deleted stash without mutating the current queue, and reporting partial drops.

#![allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]

use lekis_core::{CoreConfig, LekisCore, PlatformServices};
use lekis_library::{PlaybackStateRow, ScannedFile, ScannedTags};
use lekis_types::{
    now_ms, ErrorCode, PlaybackState, RepeatMode, Result, ShuffleMode, SourceConfig, SourceKind,
    TrackId, TrackQuery, TrackSort,
};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};
use std::time::{Duration, Instant};

static TEST_SEQ: AtomicU64 = AtomicU64::new(0);

fn test_root(tag: &str) -> PathBuf {
    let n = TEST_SEQ.fetch_add(1, Ordering::Relaxed);
    let dir = std::env::temp_dir().join(format!(
        "lekis-queue-stash-{tag}-{}-{n}",
        std::process::id()
    ));
    let _ = std::fs::remove_dir_all(&dir);
    std::fs::create_dir_all(&dir).unwrap();
    dir
}

/// Write a tiny valid 2-second silent 44.1 kHz 16-bit stereo WAV file so the real decoder can
/// open, pre-seek, and pause cleanly on headless / CI machines without corrupt-file errors.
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
    buf.extend_from_slice(&1u16.to_le_bytes()); // PCM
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

async fn seed_local_tracks(
    core: &LekisCore,
    music_dir: &Path,
    names: &[(&str, &str, &str)],
) -> Result<Vec<TrackId>> {
    std::fs::create_dir_all(music_dir)?;
    let root_str = music_dir.to_string_lossy().into_owned();
    let source_id = core
        .add_source(SourceConfig {
            id: None,
            kind: SourceKind::Local,
            name: "Local Test".into(),
            addresses: vec![root_str.clone()],
            root_path: root_str,
            credential_ref: None,
            options: std::collections::BTreeMap::new(),
            enabled: true,
        })
        .await?;
    let mut scanned = Vec::with_capacity(names.len());
    for (idx, &(file_name, title, artist)) in names.iter().enumerate() {
        let file_path = music_dir.join(file_name);
        write_silent_wav(&file_path, 30);
        let size = std::fs::metadata(&file_path)?.len();
        scanned.push(ScannedFile {
            source_id,
            path: file_name.into(),
            size,
            mtime_ms: 1_000 + idx as i64,
            tags: ScannedTags {
                title: title.into(),
                artists: vec![artist.into()],
                album: Some("Test Suite".into()),
                duration_ms: 30_000,
                ..Default::default()
            },
        });
    }
    core.library_handle().upsert_scanned(scanned).await?;
    let rows = core
        .list_tracks(TrackQuery {
            sort: TrackSort::Title,
            offset: 0,
            limit: 50,
        })
        .await?;
    Ok(rows.into_iter().map(|r| r.id).collect())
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
        tokio::time::sleep(Duration::from_millis(15)).await;
    }
    panic!(
        "timed out waiting for playback snapshot; last = {:?}",
        core.playback_snapshot()
    );
}

#[tokio::test]
async fn save_switch_preserve_bookmarks_and_restore_active_across_restart() -> Result<()> {
    let root = test_root("bookmark-roundtrip");
    let music_dir = root.join("music");
    let core = LekisCore::new(CoreConfig::for_tests(&root), PlatformServices::in_memory())?;
    let tracks = seed_local_tracks(
        &core,
        &music_dir,
        &[
            ("01.wav", "A - Mahler 1", "Orchestra A"),
            ("02.wav", "B - Mahler 2", "Orchestra A"),
            ("03.wav", "C - Jazz 1", "Trio B"),
            ("04.wav", "D - Jazz 2", "Trio B"),
        ],
    )
    .await?;
    assert_eq!(tracks.len(), 4);

    // 1. Seed Book A via restored playback state with explicit non-zero ms position & modes, then stash it.
    let lib = core.library_handle();
    lib.save_playback_state(PlaybackStateRow {
        queue: vec![tracks[0], tracks[1]],
        current_index: 1,
        position_ms: 14_500,
        shuffle: ShuffleMode::Random,
        repeat: RepeatMode::All,
        volume: 0.75,
        updated_at: now_ms(),
        active_stash_id: None,
    })
    .await?;
    assert!(core.restore_playback_state().await?);
    wait_snapshot(&core, |s| {
        s.queue_len == 2 && s.queue_index == Some(1) && s.position_ms == 14_500
    })
    .await;

    let book_a = core.stash_current_queue("Mahler".into(), None).await?;
    assert!(book_a.is_active);
    assert_eq!(core.active_queue_stash_id(), Some(book_a.summary.id));
    assert_eq!(book_a.summary.current_index, 1);
    assert_eq!(book_a.summary.position_ms, 14_500);
    assert_eq!(book_a.summary.shuffle, ShuffleMode::Random);
    assert_eq!(book_a.summary.repeat, RepeatMode::All);

    // 2. Start a brand new queue for Book B (auto-saves Book A's bookmark first).
    assert!(core.start_new_queue(None).await?.is_none());
    assert_eq!(core.active_queue_stash_id(), None);
    wait_snapshot(&core, |s| s.queue_len == 0).await;

    lib.save_playback_state(PlaybackStateRow {
        queue: vec![tracks[2], tracks[3]],
        current_index: 0,
        position_ms: 8_200,
        shuffle: ShuffleMode::Off,
        repeat: RepeatMode::One,
        volume: 0.75,
        updated_at: now_ms(),
        active_stash_id: None,
    })
    .await?;
    assert!(core.restore_playback_state().await?);
    wait_snapshot(&core, |s| {
        s.queue_len == 2 && s.queue_index == Some(0) && s.position_ms == 8_200
    })
    .await;
    let book_b = core.stash_current_queue("Jazz Night".into(), None).await?;
    assert!(book_b.is_active);

    // 3. Advance/seek inside Book B and save_playback_state -> atomically updates Book B's bookmark.
    core.seek(19_000)?;
    wait_snapshot(&core, |s| s.position_ms == 19_000).await;
    core.save_playback_state().await?;

    // 4. Switch back to Book A (paused) -> Book B bookmark stays at 19_000, Book A resumes at 14_500!
    let switched = core
        .switch_queue_stash(book_a.summary.id, false, None)
        .await?;
    assert!(switched.stash.is_active);
    assert_eq!(switched.stash.summary.id, book_a.summary.id);
    assert_eq!(switched.dropped_missing_tracks, 0);
    assert!(!switched.has_previous_unsaved);
    wait_snapshot(&core, |s| {
        *s.queue == [tracks[0], tracks[1]]
            && s.queue_index == Some(1)
            && s.position_ms == 14_500
            && s.shuffle == ShuffleMode::Random
            && s.repeat == RepeatMode::All
            && s.state != PlaybackState::Playing
    })
    .await;

    let listed = core.list_queue_stashes().await?;
    assert_eq!(listed.len(), 2);
    assert_eq!(listed[0].summary.id, book_a.summary.id);
    assert!(listed[0].is_active);
    assert_eq!(listed[1].summary.id, book_b.summary.id);
    assert!(!listed[1].is_active);
    assert_eq!(listed[1].summary.position_ms, 19_000);

    // 5. Simulated cold restart: new LekisCore restores playback_state AND active_stash_id!
    drop(core);
    let restarted = LekisCore::new(CoreConfig::for_tests(&root), PlatformServices::in_memory())?;
    assert!(restarted.restore_playback_state().await?);
    assert_eq!(restarted.active_queue_stash_id(), Some(book_a.summary.id));
    wait_snapshot(&restarted, |s| {
        *s.queue == [tracks[0], tracks[1]] && s.queue_index == Some(1) && s.position_ms == 14_500
    })
    .await;

    drop(restarted);
    let _ = std::fs::remove_dir_all(&root);
    Ok(())
}

#[tokio::test]
async fn play_tracks_detaches_active_stash_without_clobbering_it() -> Result<()> {
    let root = test_root("detach-no-clobber");
    let music_dir = root.join("music");
    let core = LekisCore::new(CoreConfig::for_tests(&root), PlatformServices::in_memory())?;
    let tracks = seed_local_tracks(
        &core,
        &music_dir,
        &[
            ("01.wav", "A - Book Track 1", "Author"),
            ("02.wav", "B - Book Track 2", "Author"),
            ("03.wav", "C - Adhoc Song", "Pop"),
        ],
    )
    .await?;

    // Load and stash Book 1, then seek to 11_000 ms (paused).
    core.library_handle()
        .save_playback_state(PlaybackStateRow {
            queue: vec![tracks[0], tracks[1]],
            current_index: 0,
            position_ms: 5_000,
            shuffle: ShuffleMode::Off,
            repeat: RepeatMode::Off,
            volume: 0.8,
            updated_at: now_ms(),
            active_stash_id: None,
        })
        .await?;
    assert!(core.restore_playback_state().await?);
    wait_snapshot(&core, |s| s.queue_len == 2 && s.position_ms == 5_000).await;
    let book = core.stash_current_queue("Audiobook".into(), None).await?;
    core.seek(11_000)?;
    wait_snapshot(&core, |s| s.position_ms == 11_000).await;

    // Now the user plays an unrelated single track via `play_tracks`.
    // Must flush 11_000 ms to `Audiobook` AND detach so saving playback state never overwrites it!
    core.play_tracks(vec![tracks[2]], 0)?;
    assert_eq!(core.active_queue_stash_id(), None);
    wait_snapshot(&core, |s| *s.queue == [tracks[2]]).await;
    core.pause()?;
    core.save_playback_state().await?;

    let stashes = core.list_queue_stashes().await?;
    assert_eq!(stashes.len(), 1);
    assert_eq!(stashes[0].summary.id, book.summary.id);
    assert!(!stashes[0].is_active);
    assert_eq!(stashes[0].summary.track_count, 2);
    assert_eq!(stashes[0].summary.current_track_id, Some(tracks[0]));
    assert_eq!(stashes[0].summary.position_ms, 11_000);

    drop(core);
    let _ = std::fs::remove_dir_all(&root);
    Ok(())
}

#[tokio::test]
async fn switch_from_unsaved_supports_undo_stash_and_rename_delete_new_queue() -> Result<()> {
    let root = test_root("unsaved-rename-delete");
    let music_dir = root.join("music");
    let core = LekisCore::new(CoreConfig::for_tests(&root), PlatformServices::in_memory())?;
    let tracks = seed_local_tracks(
        &core,
        &music_dir,
        &[
            ("01.wav", "A - One", "Artist"),
            ("02.wav", "B - Two", "Artist"),
            ("03.wav", "C - Three", "Artist"),
        ],
    )
    .await?;

    // Save stash A (`[0]`).
    core.library_handle()
        .save_playback_state(PlaybackStateRow {
            queue: vec![tracks[0]],
            current_index: 0,
            position_ms: 4_000,
            shuffle: ShuffleMode::Off,
            repeat: RepeatMode::Off,
            volume: 0.9,
            updated_at: now_ms(),
            active_stash_id: None,
        })
        .await?;
    assert!(core.restore_playback_state().await?);
    wait_snapshot(&core, |s| s.queue_len == 1).await;
    let stash_a = core.stash_current_queue("Focus".into(), None).await?;

    // Load an unsaved ad-hoc queue (`[1, 2]` at index 1, 7_000 ms).
    core.start_new_queue(None).await?;
    core.library_handle()
        .save_playback_state(PlaybackStateRow {
            queue: vec![tracks[1], tracks[2]],
            current_index: 1,
            position_ms: 7_000,
            shuffle: ShuffleMode::Off,
            repeat: RepeatMode::All,
            volume: 0.9,
            updated_at: now_ms(),
            active_stash_id: None,
        })
        .await?;
    assert!(core.restore_playback_state().await?);
    wait_snapshot(&core, |s| s.queue_len == 2 && s.queue_index == Some(1)).await;
    assert_eq!(core.active_queue_stash_id(), None);

    // 1-click switch to Focus -> reports `has_previous_unsaved = true`!
    let res = core
        .switch_queue_stash(stash_a.summary.id, false, None)
        .await?;
    assert!(res.has_previous_unsaved);
    assert_eq!(core.active_queue_stash_id(), Some(stash_a.summary.id));

    // Invalid empty name does NOT discard the single-slot buffer.
    assert_eq!(
        core.stash_last_replaced_queue("   ".into())
            .await
            .unwrap_err()
            .code,
        ErrorCode::InvalidArgument
    );

    // Saving previous queue succeeds and keeps Focus active.
    let rescued = core
        .stash_last_replaced_queue("Rescued Queue".into())
        .await?;
    assert!(!rescued.is_active);
    assert_eq!(rescued.summary.track_count, 2);
    assert_eq!(rescued.summary.current_index, 1);
    assert_eq!(rescued.summary.position_ms, 7_000);
    assert_eq!(core.active_queue_stash_id(), Some(stash_a.summary.id));

    // Second call returns NotFound (buffer consumed).
    assert_eq!(
        core.stash_last_replaced_queue("Again".into())
            .await
            .unwrap_err()
            .code,
        ErrorCode::NotFound
    );

    // Rename active stash preserves active state.
    let renamed = core
        .rename_queue_stash(stash_a.summary.id, "Deep Focus".into())
        .await?;
    assert_eq!(renamed.summary.name, "Deep Focus");
    assert!(renamed.is_active);

    // Deleting active stash clears binding WITHOUT emptying the live playback queue.
    core.delete_queue_stash(stash_a.summary.id).await?;
    assert_eq!(core.active_queue_stash_id(), None);
    assert_eq!(core.playback_snapshot().queue_len, 1);

    // `start_new_queue(Some(name))` saves the now-unsaved current queue before clearing.
    let auto_saved = core
        .start_new_queue(Some("Before Clearing".into()))
        .await?
        .expect("created stash");
    assert_eq!(auto_saved.summary.name, "Before Clearing");
    assert!(!auto_saved.is_active);
    wait_snapshot(&core, |s| s.queue_len == 0).await;

    drop(core);
    let _ = std::fs::remove_dir_all(&root);
    Ok(())
}

#[tokio::test]
async fn ephemeral_only_rejected_and_all_deleted_stash_leaves_active_queue_intact() -> Result<()> {
    let root = test_root("ephemeral-and-deleted");
    let music_dir = root.join("music");
    let core = LekisCore::new(CoreConfig::for_tests(&root), PlatformServices::in_memory())?;
    let tracks = seed_local_tracks(
        &core,
        &music_dir,
        &[
            ("01.wav", "A - Keep", "Artist"),
            ("02.wav", "B - Delete1", "Artist"),
            ("03.wav", "C - Delete2", "Artist"),
        ],
    )
    .await?;

    // 1. Ephemeral dropped local file queue cannot be stashed -> ErrorCode::Unsupported.
    let dropped_wav = root.join("dropped.wav");
    write_silent_wav(&dropped_wav, 5);
    let count = core
        .play_local_files(vec![dropped_wav.to_string_lossy().into_owned()])
        .await?;
    assert_eq!(count, 1);
    wait_snapshot(&core, |s| s.queue_len == 1).await;
    core.pause()?;
    let err = core
        .stash_current_queue("Dropped".into(), None)
        .await
        .unwrap_err();
    assert_eq!(err.code, ErrorCode::Unsupported);

    // 2. Create two stashes: `Broken` (`[1, 2]`) and `Healthy` (`[0]`).
    core.library_handle()
        .save_playback_state(PlaybackStateRow {
            queue: vec![tracks[1], tracks[2]],
            current_index: 0,
            position_ms: 6_000,
            shuffle: ShuffleMode::Off,
            repeat: RepeatMode::Off,
            volume: 0.8,
            updated_at: now_ms(),
            active_stash_id: None,
        })
        .await?;
    assert!(core.restore_playback_state().await?);
    wait_snapshot(&core, |s| s.queue_len == 2).await;
    let broken = core.stash_current_queue("Broken".into(), None).await?;

    core.start_new_queue(None).await?;
    core.library_handle()
        .save_playback_state(PlaybackStateRow {
            queue: vec![tracks[0]],
            current_index: 0,
            position_ms: 2_000,
            shuffle: ShuffleMode::Off,
            repeat: RepeatMode::Off,
            volume: 0.8,
            updated_at: now_ms(),
            active_stash_id: None,
        })
        .await?;
    assert!(core.restore_playback_state().await?);
    wait_snapshot(&core, |s| s.queue_len == 1).await;
    let healthy = core.stash_current_queue("Healthy".into(), None).await?;

    // Delete one track from `Broken` -> switching drops 1 missing track and succeeds.
    core.library_handle()
        .write({
            let dead = tracks[1].0;
            move |c| {
                c.execute("DELETE FROM track WHERE id = ?1", [dead])
                    .map_err(|e| {
                        lekis_types::LekisError::new(ErrorCode::Database, e.to_string())
                    })?;
                Ok(())
            }
        })
        .await?;
    let partial = core
        .switch_queue_stash(broken.summary.id, false, None)
        .await?;
    assert_eq!(partial.dropped_missing_tracks, 1);
    assert_eq!(partial.stash.summary.track_count, 1);
    assert_eq!(partial.stash.summary.current_track_id, Some(tracks[2]));
    assert_eq!(partial.stash.summary.position_ms, 0);

    // Switch back to `Healthy`, then delete the remaining track in `Broken`.
    core.switch_queue_stash(healthy.summary.id, false, None)
        .await?;
    wait_snapshot(&core, |s| *s.queue == [tracks[0]]).await;
    core.library_handle()
        .write({
            let dead = tracks[2].0;
            move |c| {
                c.execute("DELETE FROM track WHERE id = ?1", [dead])
                    .map_err(|e| {
                        lekis_types::LekisError::new(ErrorCode::Database, e.to_string())
                    })?;
                Ok(())
            }
        })
        .await?;

    // Switching to all-deleted `Broken` MUST fail WITHOUT mutating active `Healthy` queue!
    let err = core
        .switch_queue_stash(broken.summary.id, false, None)
        .await
        .unwrap_err();
    assert_eq!(err.code, ErrorCode::InvalidArgument);
    assert_eq!(core.active_queue_stash_id(), Some(healthy.summary.id));
    assert_eq!(&*core.playback_snapshot().queue, &[tracks[0]]);

    drop(core);
    let _ = std::fs::remove_dir_all(&root);
    Ok(())
}
