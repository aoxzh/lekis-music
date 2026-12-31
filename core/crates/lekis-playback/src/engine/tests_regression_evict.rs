use super::tests::*;
use super::*;
use crate::decode::PcmFormat;
use crate::test_support::{temp_dir, write_wav, NullOutputFactory};
use lekis_types::{PlaybackState, RepeatMode, ShuffleMode, TrackId};
use std::sync::Arc;
use std::time::{Duration, Instant};
use tokio::sync::oneshot;

#[tokio::test]
async fn restore_queue_preserves_shuffled_order_and_exact_index() {
    let dir = temp_dir("restore-queue");
    let wav = write_wav(&dir, "a.wav", 8_000, 1, 16_000, 8_000);
    let output = Arc::new(NullOutputFactory::new(PcmFormat {
        sample_rate: 8_000,
        channels: 1,
    }));
    let engine = PlaybackEngine::spawn_with_test_output(wav_resolver(wav.clone(), wav), output);

    let saved = vec![TrackId(4), TrackId(2), TrackId(5), TrackId(1), TrackId(3)];
    engine
        .send(EngineCommand::RestoreQueue {
            tracks: saved.clone(),
            start: 2,
            shuffle: Some(ShuffleMode::Random),
            repeat: Some(RepeatMode::All),
            start_paused: false,
            initial_position_ms: None,
            preserve_current_if_same: false,
            queue_session_id: None,
        })
        .unwrap();
    wait_for_position(&engine, TrackId(5), 40).await;

    let snap = engine.snapshot();
    assert_eq!(snap.queue.as_ref(), saved.as_slice());
    assert_eq!(snap.queue_index, Some(2));
    assert_eq!(snap.track_id, Some(TrackId(5)));
    assert_eq!(snap.shuffle, ShuffleMode::Random);
    assert_eq!(snap.repeat, RepeatMode::All);

    let _ = engine.send(EngineCommand::Shutdown);
    tokio::time::sleep(Duration::from_millis(40)).await;
    let _ = std::fs::remove_dir_all(&dir);
}

/// Bug #8：A-B 复读到达 B 点跳回 A 后不得在下一个 tick 被 `handle_audible_boundary` 清空，
/// 且手动同曲 Seek 也应保留 A-B 复读区间。
#[tokio::test]
async fn ab_loop_repeats_multiple_times_and_survives_same_track_seek() {
    let dir = temp_dir("ab-loop-repeat");
    let wav = write_wav(&dir, "long.wav", 8_000, 1, 32_000, 8_000); // 4.0 s
    let output = Arc::new(NullOutputFactory::new(PcmFormat {
        sample_rate: 8_000,
        channels: 1,
    }));
    let engine = PlaybackEngine::spawn_with_test_output(wav_resolver(wav.clone(), wav), output);

    engine
        .send(EngineCommand::SetQueue {
            tracks: vec![TrackId(1)],
            start: 0,
        })
        .unwrap();
    wait_for_position(&engine, TrackId(1), 60).await;

    engine
        .send(EngineCommand::SetAbLoop {
            a_ms: Some(150),
            b_ms: Some(550),
        })
        .unwrap();

    let set_deadline = Instant::now() + Duration::from_secs(2);
    while engine.snapshot().ab_loop_b_ms != Some(550) && Instant::now() < set_deadline {
        tokio::time::sleep(Duration::from_millis(5)).await;
    }
    assert_eq!(engine.snapshot().ab_loop_a_ms, Some(150));
    assert_eq!(engine.snapshot().ab_loop_b_ms, Some(550));

    // 持续观察直到完成 >= 2 次 A->B 回跳：A-B 区间不得消失，且位置不得越界跑远。
    let mut loop_backs = 0usize;
    let mut prev_pos = 0u64;
    let end = Instant::now() + Duration::from_secs(4);
    while Instant::now() < end && loop_backs < 2 {
        let snap = engine.snapshot();
        assert_eq!(snap.ab_loop_a_ms, Some(150), "A-B loop A must survive");
        assert_eq!(snap.ab_loop_b_ms, Some(550), "A-B loop B must survive");
        assert!(
            snap.position_ms < 1_000,
            "A-B loop must not escape past B (550 ms), got {} ms",
            snap.position_ms
        );
        if prev_pos >= 250 && snap.position_ms + 80 < prev_pos {
            loop_backs += 1;
        }
        prev_pos = snap.position_ms;
        tokio::time::sleep(Duration::from_millis(20)).await;
    }
    assert!(
        loop_backs >= 2,
        "expected at least 2 A-B loop wrap-arounds, observed {loop_backs}"
    );

    // 同曲手动 Seek 也必须保留 A-B 复读区间。
    engine.send(EngineCommand::Seek(250)).unwrap();
    tokio::time::sleep(Duration::from_millis(300)).await;
    let snap = engine.snapshot();
    assert_eq!(snap.ab_loop_a_ms, Some(150));
    assert_eq!(snap.ab_loop_b_ms, Some(550));

    let _ = engine.send(EngineCommand::Shutdown);
    tokio::time::sleep(Duration::from_millis(40)).await;
    let _ = std::fs::remove_dir_all(&dir);
}

/// Bug #9：2 首曲目的 `RepeatMode::All` 队列无缝拼接必须按 `A -> B -> A -> B` 交替播放真实媒体，
/// 不得在 B 提前拼接后把 `media_B` 误当 `A` 无限循环。
#[tokio::test]
async fn two_track_repeat_all_gapless_alternates_media_a_b_a_b() {
    let dir = temp_dir("two-track-repeat-all");
    // A 幅值显著高于 B，便于从捕获波形验证第 3 段真的播回了 A 而非重复 B。
    let a = write_wav(&dir, "a.wav", 8_000, 1, 4_000, 20_000); // 0.5 s, amp ~0.61
    let b = write_wav(&dir, "b.wav", 8_000, 1, 4_000, 4_000); // 0.5 s, amp ~0.12
    let output = Arc::new(NullOutputFactory::new(PcmFormat {
        sample_rate: 8_000,
        channels: 1,
    }));
    let engine = PlaybackEngine::spawn_with_test_output(wav_resolver(a, b), output.clone());

    engine
        .send(EngineCommand::SetRepeat(RepeatMode::All))
        .unwrap();
    engine
        .send(EngineCommand::SetQueue {
            tracks: vec![TrackId(1), TrackId(2)],
            start: 0,
        })
        .unwrap();

    let mut sequence: Vec<TrackId> = Vec::new();
    let deadline = Instant::now() + Duration::from_secs(6);
    while Instant::now() < deadline && sequence.len() < 4 {
        if let Some(id) = engine.snapshot().track_id {
            if sequence.last() != Some(&id) {
                sequence.push(id);
            }
        }
        tokio::time::sleep(Duration::from_millis(20)).await;
    }
    // 再播 150 ms 确保第 4 段已进输出捕获。
    tokio::time::sleep(Duration::from_millis(150)).await;
    let _ = engine.send(EngineCommand::Shutdown);
    tokio::time::sleep(Duration::from_millis(40)).await;
    let captured = output.captured();
    let _ = std::fs::remove_dir_all(&dir);

    assert_eq!(
        sequence,
        vec![TrackId(1), TrackId(2), TrackId(1), TrackId(2)],
        "expected A -> B -> A -> B sequence"
    );
    // 抽样检查第 1 段（A）、第 2 段（B）、第 3 段（A）中段幅值：第 3 段必须回到高幅值 A！
    let avg_abs = |start: usize, len: usize| -> f32 {
        let slice = &captured[start.min(captured.len())..(start + len).min(captured.len())];
        if slice.is_empty() {
            return 0.0;
        }
        slice.iter().map(|s| s.abs()).sum::<f32>() / slice.len() as f32
    };
    let span_start = captured.iter().position(|&s| s.abs() > 0.05).unwrap_or(0);
    let seg1 = avg_abs(span_start + 1_500, 1_000);
    let seg2 = avg_abs(span_start + 5_500, 1_000);
    let seg3 = avg_abs(span_start + 9_500, 1_000);
    assert!(
        seg1 > 0.4 && seg2 < 0.25 && seg3 > 0.4,
        "3rd segment must play media A (~0.6), not repeat B (~0.12): seg1={seg1:.3}, seg2={seg2:.3}, seg3={seg3:.3}"
    );
}

/// Bug #17：在 2 曲 `RepeatMode::Off` 队列中，当 B 已经提前拼接进 300 ms 缓冲且
/// `queued_next == None` 时执行 `RemoveFromQueue(1)`，引擎必须重建会话使删除立刻生效，
/// 不得继续播完已被删除的 B。
#[tokio::test]
async fn remove_already_spliced_next_track_when_queued_next_is_none_honors_edit() {
    let dir = temp_dir("remove-spliced-next");
    let a = write_wav(&dir, "a.wav", 8_000, 1, 5_600, 16_000); // 0.7 s
    let b = write_wav(&dir, "b.wav", 8_000, 1, 8_000, 4_000); // 1.0 s
    let output = Arc::new(NullOutputFactory::new(PcmFormat {
        sample_rate: 8_000,
        channels: 1,
    }));
    let engine = PlaybackEngine::spawn_with_test_output(wav_resolver(a, b), output);

    engine
        .send(EngineCommand::SetQueue {
            tracks: vec![TrackId(1), TrackId(2)],
            start: 0,
        })
        .unwrap();
    // 等到 Track 1 播到约 450 ms（距结尾 ~250 ms < 300 ms 缓冲，解码器此时已提前拼接 B，
    // 且 RepeatMode::Off 下 B 之后无曲目，queued_next == None）。
    wait_for_position(&engine, TrackId(1), 430).await;

    engine.send(EngineCommand::RemoveFromQueue(1)).unwrap();

    let mut saw_track_2 = false;
    let deadline = Instant::now() + Duration::from_secs(4);
    while Instant::now() < deadline {
        let snap = engine.snapshot();
        if snap.track_id == Some(TrackId(2)) {
            saw_track_2 = true;
        }
        if snap.state == PlaybackState::Ended {
            break;
        }
        tokio::time::sleep(Duration::from_millis(15)).await;
    }
    let final_snap = engine.snapshot();
    let _ = engine.send(EngineCommand::Shutdown);
    tokio::time::sleep(Duration::from_millis(40)).await;
    let _ = std::fs::remove_dir_all(&dir);

    assert!(
        !saw_track_2,
        "deleted Track 2 must never become audible after RemoveFromQueue"
    );
    assert_eq!(final_snap.state, PlaybackState::Ended);
    assert_eq!(final_snap.queue.as_ref(), &[TrackId(1)]);
}

/// 暂停状态下驱逐无关曲目（含 `remove_from_queue = false` 与 `true`）绝不能因满缓冲超时
/// 拆毁当前暂停曲目的会话或将进度重置为 0。
#[tokio::test]
async fn evict_unrelated_track_while_paused_preserves_paused_track_and_position() {
    let dir = temp_dir("evict-paused-unrelated");
    let a = write_wav(&dir, "a.wav", 8_000, 1, 24_000, 12_000); // 3.0 s
    let b = write_wav(&dir, "b.wav", 8_000, 1, 8_000, 6_000); // 1.0 s
    let output = Arc::new(NullOutputFactory::new(PcmFormat {
        sample_rate: 8_000,
        channels: 1,
    }));
    let engine = PlaybackEngine::spawn_with_test_output(wav_resolver(a, b), output);

    engine
        .send(EngineCommand::SetQueue {
            tracks: vec![TrackId(1), TrackId(2)],
            start: 0,
        })
        .unwrap();
    wait_for_position(&engine, TrackId(1), 350).await;

    engine.send(EngineCommand::Pause).unwrap();
    let pause_deadline = Instant::now() + Duration::from_secs(2);
    while engine.snapshot().state != PlaybackState::Paused && Instant::now() < pause_deadline {
        tokio::time::sleep(Duration::from_millis(10)).await;
    }
    assert_eq!(engine.snapshot().state, PlaybackState::Paused);
    // 等解码线程填满暂停中的环形缓冲。
    tokio::time::sleep(Duration::from_millis(180)).await;
    let paused_pos = engine.snapshot().position_ms;
    assert!(
        paused_pos >= 300,
        "expected paused position >= 300ms, got {paused_pos}"
    );

    // 1) 驱逐队列外无关曲目（remove_from_queue = false）。
    let (tx1, rx1) = oneshot::channel();
    engine
        .send(EngineCommand::EvictTrack {
            track_id: TrackId(99),
            remove_from_queue: false,
            reply: tx1,
        })
        .unwrap();
    let evicted_unrelated = rx1.await.unwrap();
    assert!(!evicted_unrelated);

    // 2) 驱逐已预装的下一首（remove_from_queue = false，如存在其他音源副本）。
    let (tx2, rx2) = oneshot::channel();
    engine
        .send(EngineCommand::EvictTrack {
            track_id: TrackId(2),
            remove_from_queue: false,
            reply: tx2,
        })
        .unwrap();
    let _ = rx2.await.unwrap();

    let snap_after = engine.snapshot();
    assert_eq!(snap_after.state, PlaybackState::Paused);
    assert_eq!(snap_after.track_id, Some(TrackId(1)));
    assert!(
        snap_after.position_ms + 100 >= paused_pos,
        "paused position must not reset to 0: before={paused_pos}, after={}",
        snap_after.position_ms
    );

    // 3) 恢复播放必须从暂停位置继续前进，而非重头从 0 开始。
    engine.send(EngineCommand::Play).unwrap();
    tokio::time::sleep(Duration::from_millis(250)).await;
    let resumed = engine.snapshot();
    let _ = engine.send(EngineCommand::Shutdown);
    tokio::time::sleep(Duration::from_millis(40)).await;
    let _ = std::fs::remove_dir_all(&dir);

    assert_eq!(resumed.state, PlaybackState::Playing);
    assert_eq!(resumed.track_id, Some(TrackId(1)));
    assert!(
        resumed.position_ms >= paused_pos,
        "resumed position {} must continue from paused position {}",
        resumed.position_ms,
        paused_pos
    );
}

/// #19 A1 + #25: `RestoreQueue` 支持 `start_paused` + `initial_position_ms`（零漏声预定位）
/// 与 `preserve_current_if_same`（队列 Undo 不打断当前播放），`JumpToQueueIndex` 保留随机顺序。
#[tokio::test]
async fn restore_queue_start_paused_jump_and_atomic_batch_ops() {
    let dir = temp_dir("v1103-queue-restore-a1");
    let wav = write_wav(&dir, "a.wav", 8_000, 1, 24_000, 8_000); // 3.0 s
    let output = Arc::new(NullOutputFactory::new(PcmFormat {
        sample_rate: 8_000,
        channels: 1,
    }));
    let engine = PlaybackEngine::spawn_with_test_output(wav_resolver(wav.clone(), wav), output);

    // 1. RestoreQueue with start_paused + initial_position_ms starts paused right at 1200ms.
    let saved = vec![TrackId(10), TrackId(20), TrackId(30), TrackId(40)];
    engine
        .send(EngineCommand::RestoreQueue {
            tracks: saved.clone(),
            start: 1,
            shuffle: Some(ShuffleMode::Random),
            repeat: Some(RepeatMode::All),
            start_paused: true,
            initial_position_ms: Some(1_200),
            preserve_current_if_same: false,
            queue_session_id: None,
        })
        .unwrap();
    let deadline = Instant::now() + Duration::from_secs(3);
    while (engine.snapshot().queue_len != 4
        || engine.snapshot().state != PlaybackState::Paused
        || engine.snapshot().position_ms < 1_000)
        && Instant::now() < deadline
    {
        tokio::time::sleep(Duration::from_millis(15)).await;
    }
    let snap = engine.snapshot();
    assert_eq!(snap.state, PlaybackState::Paused);
    assert_eq!(snap.track_id, Some(TrackId(20)));
    assert_eq!(snap.queue_index, Some(1));
    assert!(
        snap.position_ms >= 1_000 && snap.position_ms <= 1_400,
        "expected pre-seeked paused position ~1200ms, got {}",
        snap.position_ms
    );

    // 2. JumpToQueueIndex preserves shuffled order & history.
    engine.send(EngineCommand::JumpToQueueIndex(3)).unwrap();
    wait_for_position(&engine, TrackId(40), 40).await;
    let jumped = engine.snapshot();
    assert_eq!(jumped.queue.as_ref(), saved.as_slice());
    assert_eq!(jumped.queue_index, Some(3));
    assert_eq!(jumped.shuffle, ShuffleMode::Random);

    // 3. Atomic ClearUpcoming / RemoveQueueIndices bump queue_version once.
    engine.send(EngineCommand::JumpToQueueIndex(1)).unwrap();
    wait_for_position(&engine, TrackId(20), 40).await;
    let ver_before = engine.snapshot().queue_version;
    engine.send(EngineCommand::ClearUpcoming).unwrap();
    let d2 = Instant::now() + Duration::from_secs(2);
    while engine.snapshot().queue_len != 2 && Instant::now() < d2 {
        tokio::time::sleep(Duration::from_millis(10)).await;
    }
    let after_clear = engine.snapshot();
    assert_eq!(after_clear.queue.as_ref(), &[TrackId(10), TrackId(20)]);
    assert_eq!(after_clear.queue_version, ver_before + 1);

    // 4. RestoreQueue with preserve_current_if_same keeps current track playing smoothly.
    let pos_before_undo = after_clear.position_ms;
    engine
        .send(EngineCommand::RestoreQueue {
            tracks: saved.clone(),
            start: 1,
            shuffle: None,
            repeat: None,
            start_paused: false,
            initial_position_ms: None,
            preserve_current_if_same: true,
            queue_session_id: None,
        })
        .unwrap();
    let d3 = Instant::now() + Duration::from_secs(2);
    while engine.snapshot().queue_len != 4 && Instant::now() < d3 {
        tokio::time::sleep(Duration::from_millis(10)).await;
    }
    let after_undo = engine.snapshot();
    assert_eq!(after_undo.queue.as_ref(), saved.as_slice());
    assert_eq!(after_undo.state, PlaybackState::Playing);
    assert!(
        after_undo.position_ms >= pos_before_undo,
        "Undo must not restart active track to 0: before={pos_before_undo}, after={}",
        after_undo.position_ms
    );

    // 5. RemoveFromQueue of current track while paused clears A-B loop (#19 A6).
    engine
        .send(EngineCommand::SetAbLoop {
            a_ms: Some(200),
            b_ms: Some(1_500),
        })
        .unwrap();
    engine.send(EngineCommand::Pause).unwrap();
    let d4 = Instant::now() + Duration::from_secs(2);
    while (engine.snapshot().state != PlaybackState::Paused
        || engine.snapshot().ab_loop_a_ms != Some(200))
        && Instant::now() < d4
    {
        tokio::time::sleep(Duration::from_millis(10)).await;
    }
    engine.send(EngineCommand::RemoveFromQueue(1)).unwrap();
    let d5 = Instant::now() + Duration::from_secs(2);
    while engine.snapshot().queue_len != 3 && Instant::now() < d5 {
        tokio::time::sleep(Duration::from_millis(10)).await;
    }
    let after_rm = engine.snapshot();
    assert_eq!(after_rm.ab_loop_a_ms, None);
    assert_eq!(after_rm.ab_loop_b_ms, None);

    let _ = engine.send(EngineCommand::Shutdown);
    tokio::time::sleep(Duration::from_millis(40)).await;
    let _ = std::fs::remove_dir_all(&dir);
}

/// #19 A3: `EngineCommand::Play` when `self.session.is_none()` preserves `snap.position_ms`
/// after `EvictTrack { remove_from_queue: false }`.
#[tokio::test]
async fn play_after_evict_current_preserves_paused_position() {
    let dir = temp_dir("v1103-a3-play-pos");
    let wav = write_wav(&dir, "a.wav", 8_000, 1, 24_000, 8_000); // 3.0 s
    let output = Arc::new(NullOutputFactory::new(PcmFormat {
        sample_rate: 8_000,
        channels: 1,
    }));
    let engine = PlaybackEngine::spawn_with_test_output(wav_resolver(wav.clone(), wav), output);

    engine
        .send(EngineCommand::SetQueue {
            tracks: vec![TrackId(1)],
            start: 0,
        })
        .unwrap();
    wait_for_position(&engine, TrackId(1), 600).await;

    let (tx, rx) = oneshot::channel();
    engine
        .send(EngineCommand::EvictTrack {
            track_id: TrackId(1),
            remove_from_queue: false,
            reply: tx,
        })
        .unwrap();
    assert!(rx.await.unwrap());
    let evicted_pos = engine.snapshot().position_ms;
    assert!(evicted_pos >= 500, "got {evicted_pos}");
    assert_eq!(engine.snapshot().state, PlaybackState::Paused);

    engine.send(EngineCommand::Play).unwrap();
    let d = Instant::now() + Duration::from_secs(2);
    while engine.snapshot().state != PlaybackState::Playing && Instant::now() < d {
        tokio::time::sleep(Duration::from_millis(15)).await;
    }
    tokio::time::sleep(Duration::from_millis(150)).await;
    let resumed = engine.snapshot();
    assert_eq!(resumed.state, PlaybackState::Playing);
    assert!(
        resumed.position_ms + 100 >= evicted_pos,
        "Play with session=None reset position: before={evicted_pos}, after={}",
        resumed.position_ms
    );

    let _ = engine.send(EngineCommand::Shutdown);
    tokio::time::sleep(Duration::from_millis(40)).await;
    let _ = std::fs::remove_dir_all(&dir);
}

/// #19 A2: A-B loop with B within 300ms of EOF stays on the same track and loops back to A.
#[tokio::test]
async fn ab_loop_near_eof_does_not_skip_to_next_track() {
    let dir = temp_dir("v1103-a2-ab-eof");
    let wav1 = write_wav(&dir, "a.wav", 8_000, 1, 12_000, 8_000); // 1.5 s
    let wav2 = write_wav(&dir, "b.wav", 8_000, 1, 12_000, 8_000); // 1.5 s
    let output = Arc::new(NullOutputFactory::new(PcmFormat {
        sample_rate: 8_000,
        channels: 1,
    }));
    let engine = PlaybackEngine::spawn_with_test_output(wav_resolver(wav1, wav2), output);

    engine
        .send(EngineCommand::SetQueue {
            tracks: vec![TrackId(1), TrackId(2)],
            start: 0,
        })
        .unwrap();
    wait_for_position(&engine, TrackId(1), 200).await;
    engine
        .send(EngineCommand::SetAbLoop {
            a_ms: Some(300),
            b_ms: Some(1_380), // within 120ms of 1500ms EOF (< 300ms BUFFER_MS!)
        })
        .unwrap();

    // Let playback run past 2.2s (> 1.5s track length): must stay on TrackId(1)!
    tokio::time::sleep(Duration::from_millis(2_200)).await;
    let snap = engine.snapshot();
    assert_eq!(snap.track_id, Some(TrackId(1)));
    assert_eq!(snap.state, PlaybackState::Playing);
    assert_eq!(snap.ab_loop_a_ms, Some(300));
    assert_eq!(snap.ab_loop_b_ms, Some(1_380));

    let _ = engine.send(EngineCommand::Shutdown);
    tokio::time::sleep(Duration::from_millis(40)).await;
    let _ = std::fs::remove_dir_all(&dir);
}
