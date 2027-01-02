use super::tests::*;
use super::worker::*;
use super::*;
use crate::crossfade::CrossfadeSettings;
use crate::output::ring_source::ring_buffer_of;
use crate::test_support::{temp_dir, write_wav, NullOutputFactory};
use lekis_types::TrackId;
use std::sync::atomic::{AtomicBool, AtomicU32, AtomicU64, Ordering};
use std::sync::{mpsc, Arc, Mutex};
use std::time::{Duration, Instant};

#[tokio::test]
async fn pause_seek_resume_keeps_pushed_and_played_synced_without_truncation() {
    let dir = temp_dir("pause-seek-sync");
    let frames = 16_000usize; // 2.0 s @ 8 kHz
    let path = write_wav(&dir, "tone.wav", 8_000, 1, frames, 12_000);
    let format = PcmFormat {
        sample_rate: 8_000,
        channels: 1,
    };
    let factory = Arc::new(NullOutputFactory::new(format));
    let mut session = Session::start_with_all_controls(
        &cached_media(1, &path, 2_000),
        None,
        OutputMode::Shared,
        1.0,
        Handle::current(),
        Arc::new(EqControl::default()),
        Arc::new(CrossfadeControl::default()),
        Arc::new(TempoControl::default()),
        None,
        factory,
    )
    .await
    .expect("start session");

    let play_deadline = Instant::now() + Duration::from_secs(5);
    while session.progress.played_samples() < 1_600 && Instant::now() < play_deadline {
        tokio::time::sleep(Duration::from_millis(10)).await;
    }
    session.pause().expect("pause");
    tokio::time::sleep(Duration::from_millis(40)).await;

    // 暂停态 seek 到 1000 ms（剩 1000 ms = 8000 样本）；等待 250 ms flush 超时并重置样本计数，
    // 再多观察 120 ms 确认恢复前解码线程不会往未清空的环形缓冲里预推 post-seek 样本。
    session.seek(1_000).expect("seek while paused");
    let reset_deadline = Instant::now() + Duration::from_secs(2);
    while session.progress.pushed_samples() != 0 && Instant::now() < reset_deadline {
        tokio::time::sleep(Duration::from_millis(15)).await;
    }
    assert_eq!(
        session.progress.pushed_samples(),
        0,
        "paused seek must finish resetting pushed samples after flush wait"
    );
    tokio::time::sleep(Duration::from_millis(120)).await;

    // 恢复前解码线程不得往未清空的环形缓冲里预推 post-seek 样本。
    assert_eq!(
        session.progress.pushed_samples(),
        0,
        "decode thread must not push post-seek samples before flush ack"
    );
    let paused_pos = session.position_ms();
    assert!(
        (900..=1_100).contains(&paused_pos),
        "paused position after seek should reflect 1000 ms, got {paused_pos}"
    );

    session.resume().expect("resume");
    let finish_deadline = Instant::now() + Duration::from_secs(10);
    while !session.finished() && Instant::now() < finish_deadline {
        tokio::time::sleep(Duration::from_millis(15)).await;
    }
    assert!(session.finished(), "resumed track must finish cleanly");
    let pushed = session.progress.pushed_samples();
    let played = session.progress.played_samples();
    session.stop();
    let _ = std::fs::remove_dir_all(&dir);

    assert_eq!(
        pushed, played,
        "pushed and played must match exactly at EOF after pause-seek"
    );
    // 剩余 1.0 s @ 8 kHz ≈ 8000 样本，不能被截断成 < 6000 样本。
    assert!(
        (7_200..=8_800).contains(&played),
        "expected ~8000 post-seek samples played without truncation, got {played}"
    );
}

/// 暂停且环形缓冲完全写满时：
/// 1) 驱逐与当前会话无关的曲目必须零阻塞立刻返回 `NotHeld`（不得因满缓冲超时误判 `HeldByActive`）；
/// 2) 驱逐已预装的下一首必须通过 `evict_epoch` 唤醒解码线程返回 `ClearedNext`，且恢复播放后不丢失任何尾部样本。
#[tokio::test]
async fn evict_track_while_paused_with_full_ring_buffer_does_not_timeout_or_drop_samples() {
    let dir = temp_dir("pause-full-evict");
    // 2.0 s @ 8 kHz 单声道（16_000 样本 >> 300 ms 环形缓冲 2_400 样本，暂停后必写满缓冲）。
    let path_a = write_wav(&dir, "a.wav", 8_000, 1, 16_000, 12_000);
    let path_b = write_wav(&dir, "b.wav", 8_000, 1, 8_000, 8_000);
    let format = PcmFormat {
        sample_rate: 8_000,
        channels: 1,
    };
    let factory = Arc::new(NullOutputFactory::new(format));
    let mut session = Session::start_with_all_controls(
        &cached_media(1, &path_a, 2_000),
        None,
        OutputMode::Shared,
        1.0,
        Handle::current(),
        Arc::new(EqControl::default()),
        Arc::new(CrossfadeControl::default()),
        Arc::new(TempoControl::default()),
        None,
        factory,
    )
    .await
    .expect("start session");

    // 播一小段后暂停，并等待解码线程把环形缓冲彻底填满并停在 push_blocking_until。
    let play_deadline = Instant::now() + Duration::from_secs(5);
    while session.progress.played_samples() < 1_600 && Instant::now() < play_deadline {
        tokio::time::sleep(Duration::from_millis(10)).await;
    }
    session.pause().expect("pause");
    tokio::time::sleep(Duration::from_millis(150)).await;

    // 1) 无关曲目 999：快速短路，立刻返回 NotHeld。
    let t0 = Instant::now();
    let unrelated = session.evict_track_sync(TrackId(999));
    assert_eq!(unrelated, EvictSessionOutcome::NotHeld);
    assert!(
        t0.elapsed() < Duration::from_millis(100),
        "unrelated eviction should short-circuit without waiting: {:?}",
        t0.elapsed()
    );

    // 2) 在暂停满缓冲状态下预装曲目 2，再驱逐曲目 2：必须返回 ClearedNext 而非超时 HeldByActive，
    //    且底层文件句柄释放后可以直接从磁盘删除。
    session.queue_next(cached_media(2, &path_b, 1_000));
    tokio::time::sleep(Duration::from_millis(60)).await;
    let evicted_next = session.evict_track_sync(TrackId(2));
    assert_eq!(evicted_next, EvictSessionOutcome::ClearedNext);
    std::fs::remove_file(&path_b).expect("preloaded track file handle must be released");

    // 3) 恢复播放 Track 1：必须播完剩余全部样本且 pushed == played（无尾部丢样）。
    session.resume().expect("resume");
    let finish_deadline = Instant::now() + Duration::from_secs(10);
    while !session.finished() && Instant::now() < finish_deadline {
        tokio::time::sleep(Duration::from_millis(15)).await;
    }
    assert!(session.finished(), "resumed track must finish cleanly");
    let pushed = session.progress.pushed_samples();
    let played = session.progress.played_samples();
    session.stop();
    let _ = std::fs::remove_dir_all(&dir);

    assert_eq!(
        pushed, played,
        "no samples may be dropped on EvictNext wake"
    );
    assert!(
        (15_000..=16_500).contains(&played),
        "expected full 16000 samples played, got {played}"
    );
}

/// 回归验证（#24-1）：`PreparingTracker::push` 不得提前 reap 已结束的预装线程，
/// 避免其尚未被读取的 `PreparedResult` 脱离 `tracked_next` 追踪；
/// 只有在 Step 0 显式 `reap_finished()` 后同轮排空 `prepare_rx` 才释放追踪。
#[test]
fn preparing_tracker_push_keeps_finished_thread_until_step0_reap() {
    let (tx, rx) = mpsc::channel::<u32>();
    let mut tracker = PreparingTracker::new(rx, Arc::new(Mutex::new(None)));

    let tx_z = tx.clone();
    let handle_z = std::thread::spawn(move || {
        let _ = tx_z.send(10);
    });
    tracker.push(TrackId(10), handle_z);

    let deadline = Instant::now() + Duration::from_secs(2);
    while !tracker.threads[0].1.is_finished() && Instant::now() < deadline {
        std::thread::sleep(Duration::from_millis(2));
    }
    assert!(
        tracker.threads[0].1.is_finished(),
        "thread Z should have finished quickly"
    );

    let (gate_tx, gate_rx) = mpsc::channel::<()>();
    let tx_y = tx.clone();
    let handle_y = std::thread::spawn(move || {
        let _ = gate_rx.recv();
        let _ = tx_y.send(20);
    });
    tracker.push(TrackId(20), handle_y);

    // push(Y) 不得把已结束但结果仍在 prepare_rx 中的 Z 提前移除出追踪集合。
    assert!(
        tracker.track_ids().contains(&TrackId(10)),
        "finished thread Z must stay tracked until Step 0 reap + drain"
    );
    assert!(tracker.track_ids().contains(&TrackId(20)));

    // Step 0：先 reap 再同轮排空 prepare_rx。
    assert!(tracker.reap_finished());
    assert_eq!(tracker.try_recv().ok(), Some(10));
    assert!(!tracker.track_ids().contains(&TrackId(10)));
    assert!(tracker.track_ids().contains(&TrackId(20)));

    let _ = gate_tx.send(());
    assert!(tracker.join_track(TrackId(20)));
    assert_eq!(tracker.try_recv().ok(), Some(20));
    assert!(tracker.track_ids().is_empty());
}

/// 回归验证（#24-1）：暂停满缓冲时连续预装 Z 再预装 Y，即使 Z 的预装线程已完成并把结果放入 `prepare_rx`，
/// `evict_track_sync(Z)` 也必须确保释放 Z 的文件句柄（Windows 可立即删文件），且不误报 `HeldByActive`。
#[tokio::test]
async fn evict_next_releases_unread_prepared_result_after_second_queue_next_while_paused() {
    let dir = temp_dir("evict-unread-prepare-rx");
    let path_a = write_wav(&dir, "a.wav", 8_000, 1, 16_000, 12_000);
    let path_z = write_wav(&dir, "z.wav", 8_000, 1, 4_000, 8_000);
    let path_y = write_wav(&dir, "y.wav", 8_000, 1, 4_000, 6_000);
    let format = PcmFormat {
        sample_rate: 8_000,
        channels: 1,
    };
    let factory = Arc::new(NullOutputFactory::new(format));
    let mut session = Session::start_with_all_controls(
        &cached_media(1, &path_a, 2_000),
        None,
        OutputMode::Shared,
        1.0,
        Handle::current(),
        Arc::new(EqControl::default()),
        Arc::new(CrossfadeControl::default()),
        Arc::new(TempoControl::default()),
        None,
        factory,
    )
    .await
    .expect("start session");

    let play_deadline = Instant::now() + Duration::from_secs(5);
    while session.progress.played_samples() < 1_600 && Instant::now() < play_deadline {
        tokio::time::sleep(Duration::from_millis(10)).await;
    }
    session.pause().expect("pause");
    tokio::time::sleep(Duration::from_millis(120)).await;

    // 预装 Z 并等待其后台预装线程完成，然后立即用 Y 覆盖预装。
    session.queue_next(cached_media(2, &path_z, 500));
    tokio::time::sleep(Duration::from_millis(80)).await;
    session.queue_next(cached_media(3, &path_y, 500));

    let t0 = Instant::now();
    let res_z = session.evict_track_sync(TrackId(2));
    assert_ne!(
        res_z,
        EvictSessionOutcome::HeldByActive,
        "evicting replaced track Z must not time out or claim HeldByActive"
    );
    assert!(
        t0.elapsed() < Duration::from_millis(250),
        "evicting Z took too long: {:?}",
        t0.elapsed()
    );
    std::fs::remove_file(&path_z)
        .expect("track Z file handle must be released even after replacement QueueNext");

    let res_y = session.evict_track_sync(TrackId(3));
    assert_eq!(res_y, EvictSessionOutcome::ClearedNext);
    std::fs::remove_file(&path_y).expect("track Y file handle must be released");

    session.stop();
    let _ = std::fs::remove_dir_all(&dir);
}

/// 回归验证（#24-2）：暂停状态下曲目处于重采样 + 限幅器 EOF 尾音排空阶段且环形缓冲已满时，
/// `evict_track_sync` 必须立即返回而不会死锁到 500 ms 超时；且无论是直接恢复到 EOF 还是暂停态 seek 后恢复，
/// 均能无损完成播放。
#[tokio::test]
async fn evict_next_during_paused_eof_tail_flush_does_not_deadlock_and_supports_resume_or_seek() {
    let dir = temp_dir("pause-eof-evict");
    // 3_200 帧 @ 8 kHz 单声道 -> 重采样至 16 kHz 设备后约 6_400 样本，相对 300 ms 环形缓冲（4_800 样本）
    // + 暂停前已播样本（>= 320）+ 20 ms 淡出（320）留足余量，避免在暂停瞬间被提前排空导致解码线程退出。
    let path_a = write_wav(&dir, "a.wav", 8_000, 1, 3_200, 10_000);
    let path_b = write_wav(&dir, "b.wav", 8_000, 1, 2_000, 8_000);
    let device_fmt = PcmFormat {
        sample_rate: 16_000,
        channels: 1,
    };
    let factory = Arc::new(NullOutputFactory::new(device_fmt));
    let crossfade = Arc::new(CrossfadeControl::new(CrossfadeSettings::new(0, false)));
    crossfade.set_gapless(false);
    let mut session = Session::start_with_all_controls(
        &cached_media(1, &path_a, 400),
        None,
        OutputMode::Shared,
        1.0,
        Handle::current(),
        Arc::new(EqControl::default()),
        crossfade,
        Arc::new(TempoControl::default()),
        None,
        factory,
    )
    .await
    .expect("start resampled short session");

    // 播放一小段后立刻暂停，使解码线程把正文塞满缓冲并进入 EOF 尾音排空阻塞点。
    let play_deadline = Instant::now() + Duration::from_secs(3);
    while session.progress.played_samples() < 320 && Instant::now() < play_deadline {
        tokio::time::sleep(Duration::from_millis(2)).await;
    }
    session.pause().expect("pause near EOF");
    session.queue_next(cached_media(2, &path_b, 250));
    tokio::time::sleep(Duration::from_millis(80)).await;

    let t0 = Instant::now();
    let evicted = session.evict_track_sync(TrackId(2));
    assert_ne!(
        evicted,
        EvictSessionOutcome::HeldByActive,
        "EvictNext during paused EOF flush must not block until 500ms timeout"
    );
    assert!(
        t0.elapsed() < Duration::from_millis(250),
        "EvictNext during paused EOF flush took {:?}",
        t0.elapsed()
    );
    std::fs::remove_file(&path_b).expect("track B file handle must be released");

    // 先验证暂停态 seek(0) 能重置 `eof_flushed` 并按需重建重采样转换器，恢复后仍完整播完约 5_200 设备样本。
    session.seek(0).expect("seek back to 0 while paused at EOF");
    tokio::time::sleep(Duration::from_millis(40)).await;
    session.resume().expect("resume after seek");
    let finish_deadline = Instant::now() + Duration::from_secs(5);
    while !session.finished() && Instant::now() < finish_deadline {
        tokio::time::sleep(Duration::from_millis(10)).await;
    }
    assert!(session.finished(), "resumed track must finish cleanly");
    let pushed = session.progress.pushed_samples();
    let played = session.progress.played_samples();
    session.stop();
    let _ = std::fs::remove_dir_all(&dir);

    assert_eq!(pushed, played, "pushed and played must match at EOF");
    assert!(
        (5_800..=7_000).contains(&played),
        "expected ~6400 resampled 8k->16k samples after seek(0), got {played}"
    );
}

/// 回归验证（#24-2）：暂停状态下处于重采样 + 限幅器 EOF 尾音排空阶段且环形缓冲已满时，
/// `evict_track_sync` 必须立即返回而不死锁，随后直接 `resume()` 必须无损排空 `pending_pcm`
/// 并触发 `finished()` 且 `pushed == played`。
#[tokio::test]
async fn evict_next_during_paused_eof_tail_flush_resumes_cleanly_to_eof() {
    let dir = temp_dir("pause-eof-evict-resume");
    let path_a = write_wav(&dir, "a.wav", 8_000, 1, 3_200, 10_000);
    let path_b = write_wav(&dir, "b.wav", 8_000, 1, 2_000, 8_000);
    let device_fmt = PcmFormat {
        sample_rate: 16_000,
        channels: 1,
    };
    let factory = Arc::new(NullOutputFactory::new(device_fmt));
    let crossfade = Arc::new(CrossfadeControl::new(CrossfadeSettings::new(0, false)));
    crossfade.set_gapless(false);
    let mut session = Session::start_with_all_controls(
        &cached_media(1, &path_a, 400),
        None,
        OutputMode::Shared,
        1.0,
        Handle::current(),
        Arc::new(EqControl::default()),
        crossfade,
        Arc::new(TempoControl::default()),
        None,
        factory,
    )
    .await
    .expect("start resampled short session");

    let play_deadline = Instant::now() + Duration::from_secs(3);
    while session.progress.played_samples() < 320 && Instant::now() < play_deadline {
        tokio::time::sleep(Duration::from_millis(2)).await;
    }
    session.pause().expect("pause near EOF");
    session.queue_next(cached_media(2, &path_b, 250));
    tokio::time::sleep(Duration::from_millis(80)).await;

    let t0 = Instant::now();
    let evicted = session.evict_track_sync(TrackId(2));
    assert_ne!(
        evicted,
        EvictSessionOutcome::HeldByActive,
        "EvictNext during paused EOF flush must not block until 500ms timeout"
    );
    assert!(
        t0.elapsed() < Duration::from_millis(250),
        "EvictNext during paused EOF flush took {:?}",
        t0.elapsed()
    );
    std::fs::remove_file(&path_b).expect("track B file handle must be released");

    session.resume().expect("resume directly to EOF");
    let finish_deadline = Instant::now() + Duration::from_secs(5);
    while !session.finished() && Instant::now() < finish_deadline {
        tokio::time::sleep(Duration::from_millis(10)).await;
    }
    assert!(session.finished(), "resumed track must finish cleanly");
    let pushed = session.progress.pushed_samples();
    let played = session.progress.played_samples();
    session.stop();
    let _ = std::fs::remove_dir_all(&dir);

    assert_eq!(pushed, played, "pushed and played must match at EOF");
    assert!(
        (5_800..=7_000).contains(&played),
        "expected ~6400 resampled 8k->16k samples played losslessly, got {played}"
    );
}

/// 回归验证（#24-3）：`EvictNext` 唤醒满缓冲写入产生 `pending_pcm` 时，
/// `pushed_samples() + pending_pcm_len()` 精确等于已发射总样本数（确保时间轴边界不提前偏移），
/// 且恢复后 `drain_pending_pcm` 无损按原序推完所有样本。
#[test]
fn worker_ctx_pending_pcm_preserves_samples_and_boundary_math() {
    use crate::output::SampleSource;
    let (writer, mut reader, progress) = ring_buffer_of::<f32>(1_024, 1);
    let stop = Arc::new(AtomicBool::new(false));
    let evict_epoch = Arc::new(AtomicU64::new(0));
    let mut ctx = WorkerCtx {
        writer,
        progress: progress.clone(),
        stop,
        volume: Arc::new(AtomicU32::new(1.0f32.to_bits())),
        eof: Arc::new(AtomicBool::new(false)),
        timeline: TrackTimeline::new(
            TrackId(1),
            None,
            PcmFormat {
                sample_rate: 8_000,
                channels: 1,
            },
        ),
        decode_error: Arc::new(Mutex::new(None)),
        splices: Arc::new(AtomicU64::new(0)),
        next_token: Arc::new(AtomicU64::new(0)),
        seek_epoch: Arc::new(AtomicU64::new(0)),
        seen_seek_epoch: 0,
        evict_epoch: evict_epoch.clone(),
        seen_evict_epoch: 0,
        releasing_track: Arc::new(Mutex::new(None)),
        tracked_next: Arc::new(Mutex::new(TrackedNextTracks::default())),
        pending_pcm: Vec::new(),
        pending_pcm_offset: 0,
    };

    // 先填 1_016 样本，留出 8 个空槽（容量下限为 channels * 1024 = 1_024）。
    let first: Vec<f32> = (0..1_016).map(|i| i as f32).collect();
    ctx.push_samples(&first);
    assert_eq!(ctx.progress.pushed_samples(), 1_016);
    assert_eq!(ctx.pending_pcm_len(), 0);
    assert!(!ctx.has_pending_pcm());

    // 推入 20 个样本：先写满剩余 8 个槽位后阻塞，15 ms 后由模拟 `EvictNext` 线程递增 `evict_epoch` 唤醒，
    // 剩余 12 个样本必须无损存入 `pending_pcm`。
    let wake_epoch = evict_epoch.clone();
    let waker = std::thread::spawn(move || {
        std::thread::sleep(Duration::from_millis(15));
        wake_epoch.fetch_add(1, Ordering::AcqRel);
    });
    let second: Vec<f32> = (2_000..2_020).map(|i| i as f32).collect();
    ctx.push_samples(&second);
    let _ = waker.join();

    assert_eq!(ctx.progress.pushed_samples(), 1_024);
    assert!(ctx.has_pending_pcm());
    assert_eq!(ctx.pending_pcm_len(), 12);
    assert_eq!(
        ctx.progress
            .pushed_samples()
            .saturating_add(ctx.pending_pcm_len() as u64),
        1_036,
        "boundary position must account for pending_pcm_len()"
    );

    // 再次发射尾部块必须追加到 pending_pcm 末尾，保持样本严格有序。
    let third: Vec<f32> = (3_000..3_006).map(|i| i as f32).collect();
    ctx.push_samples(&third);
    assert_eq!(ctx.pending_pcm_len(), 18);
    assert_eq!(
        ctx.progress
            .pushed_samples()
            .saturating_add(ctx.pending_pcm_len() as u64),
        1_042
    );

    // 缓冲仍满时 drain_pending_pcm 非阻塞返回 false。
    ctx.seen_evict_epoch = 1;
    assert!(!ctx.drain_pending_pcm());

    // 消费者取走前 1_024 样本后，drain_pending_pcm 无损推入剩余 18 样本。
    let mut collected = vec![0.0f32; 1_024];
    assert_eq!(reader.fill(&mut collected), 1_024);
    assert!(ctx.drain_pending_pcm());
    assert!(!ctx.has_pending_pcm());
    assert_eq!(ctx.pending_pcm_len(), 0);
    assert_eq!(ctx.progress.pushed_samples(), 1_042);

    let mut rest = vec![0.0f32; 18];
    assert_eq!(reader.fill(&mut rest), 18);
    collected.extend_from_slice(&rest);

    let mut expected = Vec::new();
    expected.extend_from_slice(&first);
    expected.extend_from_slice(&second);
    expected.extend_from_slice(&third);
    assert_eq!(collected, expected);
}
