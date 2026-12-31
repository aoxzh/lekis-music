use super::tests::*;
use super::*;
use crate::decode::PcmFormat;
use crate::test_support::{temp_dir, write_wav, NullOutputFactory};
use lekis_types::{LekisError, PlaybackState, RepeatMode, ShuffleMode, TrackId};
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::Arc;
use std::time::{Duration, Instant};
use tokio::sync::{mpsc, oneshot};

pub(super) async fn start_at_end(
    tag: &str,
    action: EngineCommand,
) -> (PlaybackSnapshot, PlaybackSnapshot) {
    let dir = temp_dir(tag);
    let a = write_wav(&dir, "a.wav", 8000, 1, 8000, 0);
    let b = write_wav(&dir, "b.wav", 8000, 1, 8000, 0);
    let output = Arc::new(NullOutputFactory::new(PcmFormat {
        sample_rate: 8000,
        channels: 1,
    }));
    let engine = PlaybackEngine::spawn_with_test_output(wav_resolver(a, b), output);
    engine
        .send(EngineCommand::SetQueue {
            tracks: vec![TrackId(1), TrackId(2)],
            start: 1,
        })
        .unwrap();
    wait_for_position(&engine, TrackId(2), 100).await;
    let end = Instant::now() + Duration::from_secs(4);
    while engine.snapshot().state != PlaybackState::Ended && Instant::now() < end {
        tokio::time::sleep(Duration::from_millis(20)).await;
    }
    let before = engine.snapshot();
    assert_eq!(before.state, PlaybackState::Ended);
    assert_eq!(before.queue_len, 2);
    assert_eq!(before.track_id, Some(TrackId(2)));
    assert_eq!(before.queue_index, Some(1));
    assert_eq!(
        engine.end_info().map(|i| i.reason),
        Some(PlaybackEndReason::Natural)
    );
    engine.send(action).unwrap();
    let end = Instant::now() + Duration::from_secs(2);
    while engine.snapshot().state != PlaybackState::Playing && Instant::now() < end {
        tokio::time::sleep(Duration::from_millis(10)).await;
    }
    let after = engine.snapshot();
    let _ = engine.send(EngineCommand::Shutdown);
    tokio::time::sleep(Duration::from_millis(40)).await;
    let _ = std::fs::remove_dir_all(&dir);
    assert_eq!(
        after.state,
        PlaybackState::Playing,
        "track = {:?}, index = {:?}, length = {}",
        after.track_id,
        after.queue_index,
        after.queue_len
    );
    (before, after)
}

#[tokio::test]
async fn play_after_natural_end() {
    let (_before, after) = start_at_end("after-end-play", EngineCommand::Play).await;
    assert_eq!(after.track_id, Some(TrackId(2)));
    assert_eq!(after.queue_index, Some(1));
}

#[tokio::test]
async fn previous_after_natural_end() {
    let (_before, after) = start_at_end("after-end-prev", EngineCommand::Previous).await;
    assert_eq!(after.track_id, Some(TrackId(1)));
    assert_eq!(after.queue_index, Some(0));
}

#[tokio::test]
async fn single_track_play_and_previous_after_natural_end() {
    let dir = temp_dir("single-after-end");
    let a = write_wav(&dir, "a.wav", 8000, 1, 4000, 0);
    let output = Arc::new(NullOutputFactory::new(PcmFormat {
        sample_rate: 8000,
        channels: 1,
    }));
    let engine = PlaybackEngine::spawn_with_test_output(wav_resolver(a.clone(), a), output);
    engine
        .send(EngineCommand::SetQueue {
            tracks: vec![TrackId(1)],
            start: 0,
        })
        .unwrap();
    wait_for_position(&engine, TrackId(1), 50).await;
    let deadline = Instant::now() + Duration::from_secs(4);
    while engine.snapshot().state != PlaybackState::Ended && Instant::now() < deadline {
        tokio::time::sleep(Duration::from_millis(20)).await;
    }
    let ended = engine.snapshot();
    assert_eq!(ended.state, PlaybackState::Ended);
    assert_eq!(ended.track_id, Some(TrackId(1)));
    assert_eq!(ended.queue_index, Some(0));

    // Play restarts the single track.
    engine.send(EngineCommand::Play).unwrap();
    wait_for_position(&engine, TrackId(1), 50).await;
    let deadline = Instant::now() + Duration::from_secs(4);
    while engine.snapshot().state != PlaybackState::Ended && Instant::now() < deadline {
        tokio::time::sleep(Duration::from_millis(20)).await;
    }
    assert_eq!(engine.snapshot().state, PlaybackState::Ended);

    // Previous also restarts the single track cleanly.
    engine.send(EngineCommand::Previous).unwrap();
    let deadline = Instant::now() + Duration::from_secs(2);
    while engine.snapshot().state != PlaybackState::Playing && Instant::now() < deadline {
        tokio::time::sleep(Duration::from_millis(10)).await;
    }
    let restarted = engine.snapshot();
    assert_eq!(restarted.state, PlaybackState::Playing);
    assert_eq!(restarted.track_id, Some(TrackId(1)));
    assert_eq!(restarted.queue_index, Some(0));

    let _ = engine.send(EngineCommand::Shutdown);
    tokio::time::sleep(Duration::from_millis(40)).await;
    let _ = std::fs::remove_dir_all(&dir);
}

#[tokio::test]
async fn shuffle_play_and_previous_after_natural_end() {
    let dir = temp_dir("shuffle-after-end");
    let a = write_wav(&dir, "a.wav", 8000, 1, 4000, 0);
    let b = write_wav(&dir, "b.wav", 8000, 1, 4000, 0);
    let output = Arc::new(NullOutputFactory::new(PcmFormat {
        sample_rate: 8000,
        channels: 1,
    }));
    let engine = PlaybackEngine::spawn_with_test_output(wav_resolver(a, b), output);
    engine
        .send(EngineCommand::SetShuffle(ShuffleMode::Random))
        .unwrap();
    engine
        .send(EngineCommand::SetQueue {
            tracks: vec![TrackId(1), TrackId(2), TrackId(3)],
            start: 0,
        })
        .unwrap();
    // Advance manually to the last item in shuffled play order and let it finish naturally.
    wait_for_position(&engine, TrackId(1), 50).await;
    let ordered: Vec<TrackId> = engine.snapshot().queue.to_vec();
    assert_eq!(ordered.len(), 3);
    engine.send(EngineCommand::Next).unwrap();
    tokio::time::sleep(Duration::from_millis(60)).await;
    engine.send(EngineCommand::Next).unwrap();

    let deadline = Instant::now() + Duration::from_secs(5);
    while engine.snapshot().state != PlaybackState::Ended && Instant::now() < deadline {
        tokio::time::sleep(Duration::from_millis(20)).await;
    }
    let ended = engine.snapshot();
    assert_eq!(ended.state, PlaybackState::Ended);
    assert_eq!(ended.queue_index, Some(2));
    assert_eq!(ended.track_id, Some(ordered[2]));

    // Previous steps back to ordered[1].
    engine.send(EngineCommand::Previous).unwrap();
    let deadline = Instant::now() + Duration::from_secs(2);
    while Instant::now() < deadline {
        let s = engine.snapshot();
        if s.state == PlaybackState::Playing && s.track_id == Some(ordered[1]) {
            break;
        }
        tokio::time::sleep(Duration::from_millis(10)).await;
    }
    let prev = engine.snapshot();
    assert_eq!(prev.state, PlaybackState::Playing);
    assert_eq!(prev.track_id, Some(ordered[1]));
    assert_eq!(prev.queue_index, Some(1));

    let _ = engine.send(EngineCommand::Shutdown);
    tokio::time::sleep(Duration::from_millis(40)).await;
    let _ = std::fs::remove_dir_all(&dir);
}

#[tokio::test]
async fn next_skips_missing_file_in_repeat_one() {
    let dir = temp_dir("repeat-one-next");
    let good = write_wav(&dir, "ok.wav", 8000, 1, 16000, 0);
    let (tx, mut rx) = mpsc::channel::<ResolveRequest>(8);
    tokio::spawn(async move {
        while let Some((id, reply)) = rx.recv().await {
            let media = if id == TrackId(2) {
                Err(LekisError::not_found("missing second file"))
            } else {
                Ok(media_for(id, &good, 2000))
            };
            let _ = reply.send(media);
        }
    });
    let output = Arc::new(NullOutputFactory::new(PcmFormat {
        sample_rate: 8000,
        channels: 1,
    }));
    let engine = PlaybackEngine::spawn_with_test_output(tx, output);
    let mut skips = engine.subscribe_skips();
    engine
        .send(EngineCommand::SetRepeat(RepeatMode::One))
        .unwrap();
    engine
        .send(EngineCommand::SetQueue {
            tracks: vec![TrackId(1), TrackId(2), TrackId(3)],
            start: 0,
        })
        .unwrap();
    wait_for_position(&engine, TrackId(1), 100).await;
    engine.send(EngineCommand::Next).unwrap();
    let end = Instant::now() + Duration::from_secs(2);
    while Instant::now() < end {
        let snap = engine.snapshot();
        if snap.state == PlaybackState::Paused
            || snap.track_id == Some(TrackId(3)) && snap.state == PlaybackState::Playing
        {
            break;
        }
        tokio::time::sleep(Duration::from_millis(10)).await;
    }
    let snap = engine.snapshot();
    let _ = engine.send(EngineCommand::Shutdown);
    tokio::time::sleep(Duration::from_millis(40)).await;
    let _ = std::fs::remove_dir_all(&dir);
    assert_eq!(
        (snap.track_id, snap.state, snap.repeat),
        (Some(TrackId(3)), PlaybackState::Playing, RepeatMode::One)
    );
    let notice = skips.try_recv().expect("expected single skip notice");
    assert_eq!(notice.track_id, TrackId(2));
    assert!(
        skips.try_recv().is_err(),
        "expected exactly one skip notice"
    );
}

#[tokio::test]
async fn repeat_one_all_unplayable_is_bounded() {
    let attempts = Arc::new(AtomicUsize::new(0));
    let attempts_bg = attempts.clone();
    let (tx, mut rx) = mpsc::channel::<ResolveRequest>(16);
    tokio::spawn(async move {
        while let Some((_id, reply)) = rx.recv().await {
            attempts_bg.fetch_add(1, Ordering::SeqCst);
            let _ = reply.send(Err(LekisError::not_found("all broken")));
        }
    });
    let output = Arc::new(NullOutputFactory::new(PcmFormat {
        sample_rate: 8000,
        channels: 1,
    }));
    let engine = PlaybackEngine::spawn_with_test_output(tx, output);
    engine
        .send(EngineCommand::SetRepeat(RepeatMode::One))
        .unwrap();
    engine
        .send(EngineCommand::SetQueue {
            tracks: vec![TrackId(1), TrackId(2), TrackId(3)],
            start: 0,
        })
        .unwrap();
    let deadline = Instant::now() + Duration::from_secs(2);
    while engine.snapshot().state != PlaybackState::Paused && Instant::now() < deadline {
        tokio::time::sleep(Duration::from_millis(10)).await;
    }
    let snap = engine.snapshot();
    let _ = engine.send(EngineCommand::Shutdown);
    assert_eq!(snap.state, PlaybackState::Paused);
    assert_eq!(snap.repeat, RepeatMode::One);
    assert_eq!(snap.track_id, Some(TrackId(1)));
    // 3 tracks -> tries each once (3 attempts total), never loops back onto Track 1.
    assert_eq!(attempts.load(Ordering::SeqCst), 3);
}

#[tokio::test]
async fn corrupt_cached_file_invalidates_and_retries_original_source_once() {
    let dir = temp_dir("corrupt-cache-retry");
    std::fs::create_dir_all(&dir).unwrap();
    let corrupt = dir.join("poisoned.flac");
    std::fs::write(
        &corrupt,
        b"not-valid-audio-bytes-corrupt-binary\x00\x01\x02",
    )
    .unwrap();
    let good = write_wav(&dir, "real.wav", 8000, 1, 16000, 4000);

    let invalidated = Arc::new(AtomicUsize::new(0));
    let invalidated_bg = invalidated.clone();
    let (inv_tx, mut inv_rx) = mpsc::channel::<CacheInvalidationRequest>(4);
    let corrupt_for_inv = corrupt.clone();
    tokio::spawn(async move {
        while let Some((track_id, path, ack)) = inv_rx.recv().await {
            assert_eq!(track_id, TrackId(1));
            assert_eq!(path, corrupt_for_inv.to_string_lossy());
            invalidated_bg.fetch_add(1, Ordering::SeqCst);
            let _ = std::fs::remove_file(&path);
            let _ = ack.send(());
        }
    });

    let resolve_calls = Arc::new(AtomicUsize::new(0));
    let resolve_calls_bg = resolve_calls.clone();
    let (res_tx, mut res_rx) = mpsc::channel::<ResolveRequest>(8);
    let corrupt_for_res = corrupt.clone();
    let good_for_res = good.clone();
    tokio::spawn(async move {
        while let Some((id, reply)) = res_rx.recv().await {
            let call = resolve_calls_bg.fetch_add(1, Ordering::SeqCst);
            let media = if call == 0 && corrupt_for_res.exists() {
                media_for(id, &corrupt_for_res, 2000)
            } else {
                media_for(id, &good_for_res, 2000)
            };
            let _ = reply.send(Ok(media));
        }
    });

    let output = Arc::new(NullOutputFactory::new(PcmFormat {
        sample_rate: 8000,
        channels: 1,
    }));
    let engine = PlaybackEngine::spawn_with_output_factory(res_tx, Some(inv_tx), output);
    engine
        .send(EngineCommand::SetQueue {
            tracks: vec![TrackId(1)],
            start: 0,
        })
        .unwrap();

    wait_for_position(&engine, TrackId(1), 50).await;
    let snap = engine.snapshot();
    assert_eq!(snap.state, PlaybackState::Playing);
    assert_eq!(snap.track_id, Some(TrackId(1)));
    assert_eq!(invalidated.load(Ordering::SeqCst), 1);
    assert_eq!(resolve_calls.load(Ordering::SeqCst), 2);
    assert!(!corrupt.exists());

    let _ = engine.send(EngineCommand::Shutdown);
    tokio::time::sleep(Duration::from_millis(40)).await;
    let _ = std::fs::remove_dir_all(&dir);
}

#[tokio::test]
async fn end_reason_distinguishes_cleared_from_natural_and_rejects_stale_auto_continue() {
    let dir = temp_dir("end-reason");
    let a = write_wav(&dir, "a.wav", 8000, 1, 16000, 0);
    let output = Arc::new(NullOutputFactory::new(PcmFormat {
        sample_rate: 8000,
        channels: 1,
    }));
    let engine = PlaybackEngine::spawn_with_test_output(wav_resolver(a.clone(), a), output);
    engine
        .send(EngineCommand::SetQueue {
            tracks: vec![TrackId(1)],
            start: 0,
        })
        .unwrap();
    wait_for_position(&engine, TrackId(1), 50).await;

    // Clearing queue records Cleared (never Natural).
    engine
        .send(EngineCommand::SetQueue {
            tracks: Vec::new(),
            start: 0,
        })
        .unwrap();
    let deadline = Instant::now() + Duration::from_secs(2);
    while engine.snapshot().queue_len != 0 && Instant::now() < deadline {
        tokio::time::sleep(Duration::from_millis(10)).await;
    }
    let snap = engine.snapshot();
    let info = engine.end_info().expect("cleared end info");
    assert_eq!(snap.queue_len, 0);
    assert_eq!(snap.track_id, None);
    assert_eq!(snap.queue_index, None);
    assert_eq!(info.reason, PlaybackEndReason::Cleared);

    // Stale AutoContinueQueue against a cleared queue is ignored.
    engine
        .send(EngineCommand::AutoContinueQueue {
            expected_queue_version: snap.queue_version,
            expected_end_seq: info.seq,
            tracks: vec![TrackId(2)],
        })
        .unwrap();
    tokio::time::sleep(Duration::from_millis(80)).await;
    assert_eq!(engine.snapshot().queue_len, 0);

    let _ = engine.send(EngineCommand::Shutdown);
    tokio::time::sleep(Duration::from_millis(40)).await;
    let _ = std::fs::remove_dir_all(&dir);
}

#[tokio::test]
async fn evict_track_synchronously_releases_handles_and_updates_queue_states() {
    let dir = temp_dir("evict-track");
    let file_a = write_wav(&dir, "a.wav", 8_000, 1, 24_000, 10_000);
    let file_b = write_wav(&dir, "b.wav", 8_000, 1, 24_000, 8_000);
    let file_c = write_wav(&dir, "c.wav", 8_000, 1, 24_000, 6_000);
    let file_d = write_wav(&dir, "d.wav", 8_000, 1, 24_000, 4_000);

    let paths = Arc::new(HashMap::from([
        (TrackId(1), file_a.clone()),
        (TrackId(2), file_b.clone()),
        (TrackId(3), file_c.clone()),
        (TrackId(4), file_d.clone()),
    ]));
    let paths_bg = paths.clone();
    let (res_tx, mut res_rx) = mpsc::channel::<ResolveRequest>(32);
    tokio::spawn(async move {
        while let Some((id, reply)) = res_rx.recv().await {
            let res = paths_bg
                .get(&id)
                .map(|p| media_for(id, p, 3_000))
                .ok_or_else(|| LekisError::not_found("missing"));
            let _ = reply.send(res);
        }
    });

    let output = Arc::new(NullOutputFactory::new(PcmFormat {
        sample_rate: 8_000,
        channels: 1,
    }));
    let engine = PlaybackEngine::spawn_with_test_output(res_tx, output);

    // 1) Playing [1, 2, 1]: evicting Track 1 removes all occurrences, releases handle, and advances to 2.
    engine
        .send(EngineCommand::SetQueue {
            tracks: vec![TrackId(1), TrackId(2), TrackId(1)],
            start: 0,
        })
        .unwrap();
    wait_for_position(&engine, TrackId(1), 60).await;

    let (tx, rx) = oneshot::channel();
    engine
        .send(EngineCommand::EvictTrack {
            track_id: TrackId(1),
            remove_from_queue: true,
            reply: tx,
        })
        .unwrap();
    assert!(rx.await.unwrap(), "Track 1 should report evicted");
    // Windows 文件锁验证：reply 回来后立刻删盘必须成功。
    std::fs::remove_file(&file_a).expect("delete file_a immediately after EvictTrack");
    wait_for_position(&engine, TrackId(2), 40).await;
    let snap = engine.snapshot();
    assert_eq!(snap.queue.as_ref(), &[TrackId(2)]);
    assert_eq!(snap.track_id, Some(TrackId(2)));
    assert_eq!(snap.state, PlaybackState::Playing);

    // 2) Gapless preloaded next track: add [3, 4], let Track 3 preload, evict Track 3 without stopping Track 2.
    engine
        .send(EngineCommand::AddToQueue(vec![TrackId(3), TrackId(4)]))
        .unwrap();
    tokio::time::sleep(Duration::from_millis(80)).await;
    let (tx, rx) = oneshot::channel();
    engine
        .send(EngineCommand::EvictTrack {
            track_id: TrackId(3),
            remove_from_queue: true,
            reply: tx,
        })
        .unwrap();
    assert!(rx.await.unwrap(), "preloaded Track 3 should report evicted");
    std::fs::remove_file(&file_c).expect("delete preloaded file_c immediately");
    let snap = engine.snapshot();
    assert_eq!(snap.track_id, Some(TrackId(2)));
    assert_eq!(snap.state, PlaybackState::Playing);
    assert_eq!(snap.queue.as_ref(), &[TrackId(2), TrackId(4)]);

    // 3) Paused current track: pause Track 2, evict Track 2 -> advances snap.track_id to 4 without auto-playing.
    engine.send(EngineCommand::Pause).unwrap();
    let deadline = Instant::now() + Duration::from_secs(2);
    while engine.snapshot().state != PlaybackState::Paused && Instant::now() < deadline {
        tokio::time::sleep(Duration::from_millis(10)).await;
    }
    let (tx, rx) = oneshot::channel();
    engine
        .send(EngineCommand::EvictTrack {
            track_id: TrackId(2),
            remove_from_queue: true,
            reply: tx,
        })
        .unwrap();
    assert!(rx.await.unwrap());
    std::fs::remove_file(&file_b).expect("delete paused file_b immediately");
    let snap = engine.snapshot();
    assert_eq!(snap.track_id, Some(TrackId(4)));
    assert_eq!(snap.state, PlaybackState::Paused);

    // 4) Resume Track 4, then EvictTrack with remove_from_queue = false (other sources remain).
    engine.send(EngineCommand::Play).unwrap();
    wait_for_position(&engine, TrackId(4), 40).await;
    let (tx, rx) = oneshot::channel();
    engine
        .send(EngineCommand::EvictTrack {
            track_id: TrackId(4),
            remove_from_queue: false,
            reply: tx,
        })
        .unwrap();
    assert!(rx.await.unwrap());
    let snap = engine.snapshot();
    assert_eq!(snap.queue.as_ref(), &[TrackId(4)]);
    assert_eq!(snap.track_id, Some(TrackId(4)));
    // 5) Evict last remaining track with remove_from_queue = true -> Idle + Cleared (no Auto-Continue hijack).
    let (tx, rx) = oneshot::channel();
    engine
        .send(EngineCommand::EvictTrack {
            track_id: TrackId(4),
            remove_from_queue: true,
            reply: tx,
        })
        .unwrap();
    assert!(rx.await.unwrap());
    std::fs::remove_file(&file_d).expect("delete file_d immediately");
    let snap = engine.snapshot();
    let end = engine.end_info().expect("end info recorded");
    assert_eq!(snap.state, PlaybackState::Idle);
    assert_eq!(snap.queue_len, 0);
    assert_eq!(snap.track_id, None);
    assert_eq!(end.reason, PlaybackEndReason::Cleared);

    let _ = engine.send(EngineCommand::Shutdown);
    tokio::time::sleep(Duration::from_millis(40)).await;
    let _ = std::fs::remove_dir_all(&dir);
}

#[tokio::test]
async fn autoplay_append_validates_version_empty_repeat_and_state_atomically() {
    let dir = temp_dir("autoplay-append-atomic");
    let a = write_wav(&dir, "a.wav", 8_000, 1, 16_000, 0);
    let short = write_wav(&dir, "short.wav", 8_000, 1, 2_400, 0);
    let (res_tx, mut res_rx) = mpsc::channel::<ResolveRequest>(32);
    let a_bg = a.clone();
    let short_bg = short.clone();
    tokio::spawn(async move {
        while let Some((id, reply)) = res_rx.recv().await {
            let (path, dur) = if id == TrackId(9) {
                (&short_bg, 300)
            } else {
                (&a_bg, 2_000)
            };
            let _ = reply.send(Ok(media_for(id, path, dur)));
        }
    });
    let output = Arc::new(NullOutputFactory::new(PcmFormat {
        sample_rate: 8_000,
        channels: 1,
    }));
    let engine = PlaybackEngine::spawn_with_test_output(res_tx, output);

    // 1) Matching queue_version while Playing with RepeatMode::Off appends cleanly.
    engine
        .send(EngineCommand::SetQueue {
            tracks: vec![TrackId(1)],
            start: 0,
        })
        .unwrap();
    wait_for_position(&engine, TrackId(1), 50).await;
    let v1 = engine.snapshot().queue_version;
    engine
        .send(EngineCommand::AutoplayAppend {
            expected_queue_version: v1,
            tracks: vec![TrackId(2)],
        })
        .unwrap();
    let deadline = Instant::now() + Duration::from_secs(2);
    while engine.snapshot().queue.as_ref() != [TrackId(1), TrackId(2)] && Instant::now() < deadline
    {
        tokio::time::sleep(Duration::from_millis(10)).await;
    }
    assert_eq!(engine.snapshot().queue.as_ref(), &[TrackId(1), TrackId(2)]);

    // 2) Stale AutoplayAppend queued right behind SetQueue([]) NEVER resurrects a cleared queue.
    let v2 = engine.snapshot().queue_version;
    engine
        .send(EngineCommand::SetQueue {
            tracks: Vec::new(),
            start: 0,
        })
        .unwrap();
    engine
        .send(EngineCommand::AutoplayAppend {
            expected_queue_version: v2,
            tracks: vec![TrackId(3)],
        })
        .unwrap();
    tokio::time::sleep(Duration::from_millis(120)).await;
    let cleared = engine.snapshot();
    assert_eq!(cleared.queue_len, 0);
    assert_ne!(cleared.state, PlaybackState::Playing);

    // 3) Stale AutoplayAppend queued right behind a replacement SetQueue NEVER pollutes it.
    engine
        .send(EngineCommand::SetQueue {
            tracks: vec![TrackId(1)],
            start: 0,
        })
        .unwrap();
    wait_for_position(&engine, TrackId(1), 50).await;
    let v_old = engine.snapshot().queue_version;
    engine
        .send(EngineCommand::SetQueue {
            tracks: vec![TrackId(4), TrackId(5)],
            start: 0,
        })
        .unwrap();
    engine
        .send(EngineCommand::AutoplayAppend {
            expected_queue_version: v_old,
            tracks: vec![TrackId(6)],
        })
        .unwrap();
    wait_for_position(&engine, TrackId(4), 50).await;
    tokio::time::sleep(Duration::from_millis(80)).await;
    assert_eq!(engine.snapshot().queue.as_ref(), &[TrackId(4), TrackId(5)]);

    // 4) RepeatMode != Off rejects AutoplayAppend even with matching queue_version.
    let v_repeat = engine.snapshot().queue_version;
    engine
        .send(EngineCommand::SetRepeat(RepeatMode::All))
        .unwrap();
    engine
        .send(EngineCommand::AutoplayAppend {
            expected_queue_version: v_repeat,
            tracks: vec![TrackId(7)],
        })
        .unwrap();
    tokio::time::sleep(Duration::from_millis(80)).await;
    assert_eq!(engine.snapshot().queue.as_ref(), &[TrackId(4), TrackId(5)]);

    // 5) PlaybackState::Ended (natural end, same queue_version) rejects AutoplayAppend.
    engine
        .send(EngineCommand::SetRepeat(RepeatMode::Off))
        .unwrap();
    engine
        .send(EngineCommand::SetQueue {
            tracks: vec![TrackId(9)],
            start: 0,
        })
        .unwrap();
    let deadline = Instant::now() + Duration::from_secs(4);
    while engine.snapshot().state != PlaybackState::Ended && Instant::now() < deadline {
        tokio::time::sleep(Duration::from_millis(20)).await;
    }
    let ended = engine.snapshot();
    assert_eq!(ended.state, PlaybackState::Ended);
    engine
        .send(EngineCommand::AutoplayAppend {
            expected_queue_version: ended.queue_version,
            tracks: vec![TrackId(8)],
        })
        .unwrap();
    tokio::time::sleep(Duration::from_millis(80)).await;
    assert_eq!(engine.snapshot().queue.as_ref(), &[TrackId(9)]);
    assert_eq!(engine.snapshot().state, PlaybackState::Ended);

    let _ = engine.send(EngineCommand::Shutdown);
    tokio::time::sleep(Duration::from_millis(40)).await;
    let _ = std::fs::remove_dir_all(&dir);
}
