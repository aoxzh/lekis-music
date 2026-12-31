//! Regression tests for Item 5: never prematurely mark `active_stash.applied = true`
//! when `wait_for(queue_session_id == target_session_id)` times out during slow `close_session()`.

use super::*;
use crate::runtime::ActiveStashBinding;
use crate::{CoreConfig, LekisCore, PlatformServices};
use lekis_library::{PlaybackStateRow, ScannedFile, ScannedTags};
use std::time::{Duration, Instant};

fn test_dir(tag: &str) -> std::path::PathBuf {
    static SEQ: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);
    let dir = std::env::temp_dir().join(format!(
        "lekis-stash-restore-{tag}-{}-{}",
        std::process::id(),
        SEQ.fetch_add(1, std::sync::atomic::Ordering::Relaxed)
    ));
    let _ = std::fs::remove_dir_all(&dir);
    std::fs::create_dir_all(&dir).expect("mkdir");
    dir
}

fn write_silent_wav(path: &std::path::Path, frames: u32) {
    let sample_rate = 8_000u32;
    let channels = 1u16;
    let bits = 16u16;
    let block_align = channels * (bits / 8);
    let data_len = frames * u32::from(block_align);
    let mut buf = Vec::with_capacity(44 + data_len as usize);
    buf.extend_from_slice(b"RIFF");
    buf.extend_from_slice(&(36 + data_len).to_le_bytes());
    buf.extend_from_slice(b"WAVEfmt ");
    buf.extend_from_slice(&16u32.to_le_bytes());
    buf.extend_from_slice(&1u16.to_le_bytes());
    buf.extend_from_slice(&channels.to_le_bytes());
    buf.extend_from_slice(&sample_rate.to_le_bytes());
    buf.extend_from_slice(&(sample_rate * u32::from(block_align)).to_le_bytes());
    buf.extend_from_slice(&block_align.to_le_bytes());
    buf.extend_from_slice(&bits.to_le_bytes());
    buf.extend_from_slice(b"data");
    buf.extend_from_slice(&data_len.to_le_bytes());
    buf.resize(44 + data_len as usize, 0);
    std::fs::write(path, buf).expect("write wav");
}

#[tokio::test]
async fn restore_wait_timeout_keeps_applied_false_and_auto_promotes_on_first_match() -> Result<()> {
    let dir = test_dir("timeout-no-premature-applied");
    let music = dir.join("music");
    std::fs::create_dir_all(&music)?;
    write_silent_wav(&music.join("a.wav"), 24_000);
    write_silent_wav(&music.join("b.wav"), 24_000);
    write_silent_wav(&music.join("c.wav"), 24_000);

    let core = LekisCore::new(CoreConfig::for_tests(&dir), PlatformServices::in_memory())?;
    let mut opts = std::collections::BTreeMap::new();
    opts.insert("scan_mode".into(), "manual".into());
    let src = core
        .add_source(SourceConfig {
            id: None,
            kind: SourceKind::Local,
            name: "Manual".into(),
            addresses: vec![music.to_string_lossy().into_owned()],
            root_path: music.to_string_lossy().into_owned(),
            credential_ref: None,
            options: opts,
            enabled: true,
        })
        .await?;
    core.services
        .library
        .upsert_scanned(vec![
            ScannedFile {
                source_id: src,
                path: "a.wav".into(),
                size: 48_044,
                mtime_ms: 1,
                tags: ScannedTags {
                    title: "A - Old".into(),
                    duration_ms: 3_000,
                    ..Default::default()
                },
            },
            ScannedFile {
                source_id: src,
                path: "b.wav".into(),
                size: 48_044,
                mtime_ms: 2,
                tags: ScannedTags {
                    title: "B - Target".into(),
                    duration_ms: 3_000,
                    ..Default::default()
                },
            },
            ScannedFile {
                source_id: src,
                path: "c.wav".into(),
                size: 48_044,
                mtime_ms: 3,
                tags: ScannedTags {
                    title: "C - Preempt".into(),
                    duration_ms: 3_000,
                    ..Default::default()
                },
            },
        ])
        .await?;
    let tracks: Vec<TrackId> = core
        .list_tracks(TrackQuery {
            sort: TrackSort::Title,
            offset: 0,
            limit: 10,
        })
        .await?
        .into_iter()
        .map(|r| r.id)
        .collect();
    let (track_a, track_b, track_c) = (tracks[0], tracks[1], tracks[2]);

    // Seed and save Stash B (`[track_b]`, pos 1_500), then load `[track_a]` on session_a.
    core.services
        .library
        .save_playback_state(PlaybackStateRow {
            queue: vec![track_b],
            current_index: 0,
            position_ms: 1_500,
            shuffle: ShuffleMode::Off,
            repeat: RepeatMode::Off,
            volume: 0.8,
            updated_at: now_ms(),
            active_stash_id: None,
        })
        .await?;
    assert!(core.restore_playback_state().await?);
    let stash_b = core.stash_current_queue("Stash B".into(), None).await?;

    core.start_new_queue(None).await?;
    core.services
        .library
        .save_playback_state(PlaybackStateRow {
            queue: vec![track_a],
            current_index: 0,
            position_ms: 500,
            shuffle: ShuffleMode::Off,
            repeat: RepeatMode::Off,
            volume: 0.8,
            updated_at: now_ms(),
            active_stash_id: None,
        })
        .await?;
    assert!(core.restore_playback_state().await?);
    let old_snap = core.playback_snapshot();
    assert_eq!(old_snap.queue.as_ref(), &[track_a]);

    // 1) Timeout before target_session_id publishes (simulating `close_session()` > 2s):
    //    binding MUST remain `applied = false`, NOT detach on intermediate snapshots,
    //    and auto-promote to `applied = true` on the first matching snapshot.
    let target_session_id = core.services.engine.alloc_queue_session_id();
    core.services
        .set_active_stash(Some(stash_b.summary.id), target_session_id, false);
    let snap_rx = core.services.engine.subscribe();
    let still_bound = core
        .playback()
        .wait_and_finalize_restored_stash(
            snap_rx,
            old_snap.queue_version,
            Some(stash_b.summary.id),
            target_session_id,
            Duration::from_millis(30),
        )
        .await?;
    assert!(
        still_bound,
        "timeout must still report bound while target binding is untouched"
    );
    assert_eq!(
        *core.services.active_stash.lock().unwrap(),
        ActiveStashBinding {
            id: Some(stash_b.summary.id),
            queue_session_id: target_session_id,
            applied: false,
        },
        "timeout must NOT prematurely flip applied = true"
    );

    // Calling active_queue_stash_id() and save_playback_state() while engine is still on old_snap
    // must NOT detach Stash B and must NOT overwrite Stash B with [track_a].
    assert_eq!(core.active_queue_stash_id(), None);
    core.save_playback_state().await?;
    assert_eq!(
        *core.services.active_stash.lock().unwrap(),
        ActiveStashBinding {
            id: Some(stash_b.summary.id),
            queue_session_id: target_session_id,
            applied: false,
        }
    );
    let b_intact = core
        .services
        .library
        .get_queue_stash(stash_b.summary.id)
        .await?
        .expect("Stash B intact");
    assert_eq!(b_intact.queue, vec![track_b]);
    assert_eq!(b_intact.position_ms, 1_500);

    // Once RestoreQueue finally publishes target_session_id, first match auto-promotes `applied = true`.
    core.services.engine.send(EngineCommand::RestoreQueue {
        tracks: vec![track_b],
        start: 0,
        shuffle: Some(ShuffleMode::Off),
        repeat: Some(RepeatMode::Off),
        start_paused: true,
        initial_position_ms: Some(1_500),
        preserve_current_if_same: false,
        queue_session_id: Some(target_session_id),
    })?;
    let deadline = Instant::now() + Duration::from_secs(2);
    while core.playback_snapshot().queue_session_id != target_session_id
        && Instant::now() < deadline
    {
        tokio::time::sleep(Duration::from_millis(10)).await;
    }
    assert_eq!(core.active_queue_stash_id(), Some(stash_b.summary.id));
    assert_eq!(
        *core.services.active_stash.lock().unwrap(),
        ActiveStashBinding {
            id: Some(stash_b.summary.id),
            queue_session_id: target_session_id,
            applied: true,
        }
    );

    // 2) Normal observed path: when wait_for observes target_session_id, `applied` flips true immediately.
    let target_session_2 = core.services.engine.alloc_queue_session_id();
    let prev_ver = core.playback_snapshot().queue_version;
    let snap_rx_2 = core.services.engine.subscribe();
    core.services
        .set_active_stash(Some(stash_b.summary.id), target_session_2, false);
    core.services.engine.send(EngineCommand::RestoreQueue {
        tracks: vec![track_b],
        start: 0,
        shuffle: Some(ShuffleMode::Off),
        repeat: Some(RepeatMode::Off),
        start_paused: true,
        initial_position_ms: Some(1_500),
        preserve_current_if_same: false,
        queue_session_id: Some(target_session_2),
    })?;
    let bound_2 = core
        .playback()
        .wait_and_finalize_restored_stash(
            snap_rx_2,
            prev_ver,
            Some(stash_b.summary.id),
            target_session_2,
            Duration::from_secs(2),
        )
        .await?;
    assert!(bound_2);
    assert_eq!(
        *core.services.active_stash.lock().unwrap(),
        ActiveStashBinding {
            id: Some(stash_b.summary.id),
            queue_session_id: target_session_2,
            applied: true,
        }
    );

    // 3) Preempted path: concurrent play_tracks detaches target binding -> returns false without re-binding.
    let target_session_3 = core.services.engine.alloc_queue_session_id();
    let prev_ver_3 = core.playback_snapshot().queue_version;
    let snap_rx_3 = core.services.engine.subscribe();
    core.services
        .set_active_stash(Some(stash_b.summary.id), target_session_3, false);
    core.play_tracks(vec![track_c], 0)?;
    let bound_3 = core
        .playback()
        .wait_and_finalize_restored_stash(
            snap_rx_3,
            prev_ver_3,
            Some(stash_b.summary.id),
            target_session_3,
            Duration::from_secs(2),
        )
        .await?;
    assert!(!bound_3);
    assert_eq!(core.active_queue_stash_id(), None);
    core.pause()?;

    drop(core);
    let _ = std::fs::remove_dir_all(&dir);
    Ok(())
}
