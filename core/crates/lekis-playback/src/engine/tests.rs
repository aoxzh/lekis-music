use super::state::State;
use super::*;
use crate::decode::PcmFormat;
use crate::test_support::{nonzero_span, temp_dir, write_wav, NullOutputFactory};
use crate::MediaLocation;
use lekis_types::{LekisError, PlaybackState, RepeatMode, TrackId};
use std::path::Path;
use std::sync::Arc;
use std::time::{Duration, Instant};
use tokio::runtime::Handle;
use tokio::sync::{broadcast, mpsc, oneshot, watch};

/// 搭一个引擎 + 一个"永远解析失败"的 resolver，验证命令不会 panic、状态会退化。
#[tokio::test]
async fn engine_degrades_without_playable_media() {
    let (resolve_tx, mut resolve_rx) = mpsc::channel::<ResolveRequest>(8);
    tokio::spawn(async move {
        while let Some((_track, reply)) = resolve_rx.recv().await {
            let _ = reply.send(Err(LekisError::not_found("no such file")));
        }
    });
    let engine = PlaybackEngine::spawn(resolve_tx);
    engine
        .send(EngineCommand::SetQueue {
            tracks: vec![TrackId(1), TrackId(2)],
            start: 0,
        })
        .expect("send");
    // 等引擎跑完一轮命令循环。
    tokio::time::sleep(Duration::from_millis(120)).await;
    let snap = engine.snapshot();
    assert_eq!(snap.queue_len, 2);
    assert_eq!(snap.track_id, Some(TrackId(1)));
    assert_eq!(
        snap.state,
        PlaybackState::Paused,
        "解析失败必须退化成暂停而不是 panic"
    );

    engine.send(EngineCommand::SetVolume(0.5)).expect("send");
    engine.send(EngineCommand::Next).expect("send");
    engine.send(EngineCommand::Shutdown).expect("send");
    tokio::time::sleep(Duration::from_millis(120)).await;
    assert_eq!(engine.snapshot().volume, 0.5);
    // 引擎退出后命令通道关闭。
    assert!(engine.send(EngineCommand::Play).is_err());
}

/// 网络源连不上时打开会话要等到超时：这期间音量 / 暂停 / 跳转要立刻反映到快照，
/// 换歌要直接放弃这次加载，而不是把命令全堵在后面（Connect 遥控时尤其明显）。
#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn commands_are_not_stuck_behind_a_slow_load() {
    // 只接受连接、从不回复的"串流服务器"。
    let listener = std::net::TcpListener::bind("127.0.0.1:0").expect("bind");
    let addr = listener.local_addr().expect("addr");
    std::thread::spawn(move || {
        let mut held = Vec::new();
        for stream in listener.incoming().flatten() {
            held.push(stream);
        }
    });
    let url = format!("http://{addr}/stream/track.flac");
    let (resolve_tx, mut resolve_rx) = mpsc::channel::<ResolveRequest>(8);
    tokio::spawn(async move {
        while let Some((track, reply)) = resolve_rx.recv().await {
            let _ = reply.send(Ok(MediaSource {
                track_id: track,
                location: MediaLocation::Url {
                    url: url.clone(),
                    headers: Vec::new(),
                },
                duration_hint_ms: 200_000,
                gain_db: None,
                range_ms: None,
            }));
        }
    });
    let engine = PlaybackEngine::spawn(resolve_tx);
    engine
        .send(EngineCommand::SetQueue {
            tracks: vec![TrackId(1), TrackId(2), TrackId(3)],
            start: 0,
        })
        .expect("send");
    tokio::time::sleep(Duration::from_millis(200)).await;
    assert_eq!(engine.snapshot().state, PlaybackState::Loading);

    engine.send(EngineCommand::SetVolume(0.4)).expect("send");
    engine.send(EngineCommand::Pause).expect("send");
    engine.send(EngineCommand::Seek(30_000)).expect("send");
    tokio::time::sleep(Duration::from_millis(200)).await;
    let snap = engine.snapshot();
    assert_eq!(snap.volume, 0.4);
    assert_eq!(snap.state, PlaybackState::Paused);
    assert_eq!(snap.position_ms, 30_000);

    engine.send(EngineCommand::Next).expect("send");
    tokio::time::sleep(Duration::from_millis(200)).await;
    let snap = engine.snapshot();
    assert_eq!(snap.track_id, Some(TrackId(2)), "换歌不能等前一首超时");
    assert_eq!(snap.volume, 0.4);

    engine.send(EngineCommand::Shutdown).expect("send");
    tokio::time::sleep(Duration::from_millis(200)).await;
    assert!(
        engine.send(EngineCommand::Play).is_err(),
        "退出也不能等加载超时"
    );
}

/// 闪避只压实际输出，不改快照里的用户音量；闪避期间改音量，恢复后保留新值。
#[tokio::test]
async fn duck_does_not_touch_the_user_volume() {
    let (resolve_tx, mut resolve_rx) = mpsc::channel::<ResolveRequest>(8);
    tokio::spawn(async move {
        while let Some((_track, reply)) = resolve_rx.recv().await {
            let _ = reply.send(Err(LekisError::not_found("none")));
        }
    });
    let engine = PlaybackEngine::spawn(resolve_tx);
    engine.send(EngineCommand::SetVolume(0.8)).expect("send");
    engine.send(EngineCommand::SetDuck(0.3)).expect("send");
    tokio::time::sleep(Duration::from_millis(80)).await;
    assert_eq!(engine.snapshot().volume, 0.8);
    engine.send(EngineCommand::SetVolume(0.6)).expect("send");
    engine.send(EngineCommand::SetDuck(1.0)).expect("send");
    tokio::time::sleep(Duration::from_millis(80)).await;
    assert_eq!(engine.snapshot().volume, 0.6);
    let _ = engine.send(EngineCommand::Shutdown);
}

/// 空队列：状态直接是 Ended，不 panic。
#[tokio::test]
async fn empty_queue_is_ended() {
    let (resolve_tx, mut resolve_rx) = mpsc::channel::<ResolveRequest>(8);
    tokio::spawn(async move {
        while let Some((_track, reply)) = resolve_rx.recv().await {
            let _ = reply.send(Err(LekisError::not_found("nothing")));
        }
    });
    let engine = PlaybackEngine::spawn(resolve_tx);
    engine
        .send(EngineCommand::SetQueue {
            tracks: Vec::new(),
            start: 0,
        })
        .expect("send");
    tokio::time::sleep(Duration::from_millis(80)).await;
    let snap = engine.snapshot();
    assert_eq!(snap.state, PlaybackState::Ended);
    assert_eq!(snap.track_id, None);
    let _ = engine.send(EngineCommand::Shutdown);
}

/// 指向不存在的缓存文件：Session 启动失败，但引擎照常继续（不 panic）。
#[tokio::test]
async fn missing_cached_file_does_not_panic() {
    let (resolve_tx, mut resolve_rx) = mpsc::channel::<ResolveRequest>(8);
    tokio::spawn(async move {
        while let Some((track, reply)) = resolve_rx.recv().await {
            let _ = reply.send(Ok(MediaSource {
                track_id: track,
                location: MediaLocation::CachedFile {
                    path: "C:/definitely/not/here.flac".to_string(),
                },
                duration_hint_ms: 1_000,
                gain_db: None,
                range_ms: None,
            }));
        }
    });
    let engine = PlaybackEngine::spawn(resolve_tx);
    engine
        .send(EngineCommand::SetQueue {
            tracks: vec![TrackId(7)],
            start: 0,
        })
        .expect("send");
    let deadline = Instant::now() + Duration::from_secs(3);
    let snap = loop {
        let s = engine.snapshot();
        if (s.track_id == Some(TrackId(7)) && s.state == PlaybackState::Paused)
            || Instant::now() >= deadline
        {
            break s;
        }
        tokio::time::sleep(Duration::from_millis(20)).await;
    };
    assert_eq!(snap.track_id, Some(TrackId(7)));
    assert_eq!(snap.state, PlaybackState::Paused);
    let _ = engine.send(EngineCommand::Shutdown);
}

/// 默认快照：跟随系统默认设备、共享模式。
#[test]
fn default_snapshot_follows_system_default_device() {
    let snap = PlaybackSnapshot::default();
    assert_eq!(snap.output_device, None);
    assert_eq!(snap.output_mode, OutputMode::Shared);
}

/// 枚举设备的公开入口在没有音频设备时必须优雅返回（空列表或错误，不能 panic）。
#[test]
fn list_output_devices_never_panics() {
    match list_output_devices() {
        Ok(devices) => {
            // 真机上应该至少有一个设备；headless 下为空也合法。
            for device in &devices {
                assert!(!device.id.is_empty(), "设备 ID 不能为空");
            }
        }
        Err(e) => {
            // 枚举失败也是允许的（没有音频主机），只要不是 panic。
            assert!(!e.to_string().is_empty());
        }
    }
}

/// 选输出设备 / 换模式都要写进快照，并且在没有会话时也不能 panic。
#[tokio::test]
async fn output_selection_is_reflected_in_snapshot() {
    let (resolve_tx, mut resolve_rx) = mpsc::channel::<ResolveRequest>(8);
    tokio::spawn(async move {
        while let Some((_track, reply)) = resolve_rx.recv().await {
            let _ = reply.send(Err(LekisError::not_found("nothing to play")));
        }
    });
    let engine = PlaybackEngine::spawn(resolve_tx);

    // 没在播任何东西时换设备：只是记下选择。
    engine
        .send(EngineCommand::SetOutputDevice(Some(
            "default-device-id".to_string(),
        )))
        .expect("send");
    engine
        .send(EngineCommand::SetOutputMode(OutputMode::Exclusive))
        .expect("send");
    tokio::time::sleep(Duration::from_millis(120)).await;

    let snap = engine.snapshot();
    // 本机若真的没有这个 ID 的设备，引擎会保留原选择（None），两种都可以接受。
    assert!(
        snap.output_device.is_none() || snap.output_device.as_deref() == Some("default-device-id")
    );
    assert_eq!(
        snap.output_mode,
        OutputMode::Exclusive,
        "模式切换必须写回快照"
    );

    // 换回系统默认设备 + 共享模式。
    engine
        .send(EngineCommand::SetOutputDevice(None))
        .expect("send");
    engine
        .send(EngineCommand::SetOutputMode(OutputMode::Shared))
        .expect("send");
    tokio::time::sleep(Duration::from_millis(120)).await;
    let snap = engine.snapshot();
    assert_eq!(snap.output_device, None);
    assert_eq!(snap.output_mode, OutputMode::Shared);
    let _ = engine.send(EngineCommand::Shutdown);
}

/// 播放中换模式不能中断播放：状态仍是 Playing，曲目不变。
#[tokio::test]
async fn switching_mode_keeps_the_track() {
    let (resolve_tx, mut resolve_rx) = mpsc::channel::<ResolveRequest>(8);
    tokio::spawn(async move {
        while let Some((track, reply)) = resolve_rx.recv().await {
            let _ = reply.send(Ok(MediaSource {
                track_id: track,
                location: MediaLocation::CachedFile {
                    path: "C:/definitely/not/here.flac".to_string(),
                },
                duration_hint_ms: 1_000,
                gain_db: None,
                range_ms: None,
            }));
        }
    });
    let engine = PlaybackEngine::spawn(resolve_tx);
    engine
        .send(EngineCommand::SetQueue {
            tracks: vec![TrackId(3)],
            start: 0,
        })
        .expect("send");
    tokio::time::sleep(Duration::from_millis(200)).await;

    engine
        .send(EngineCommand::SetOutputMode(OutputMode::Exclusive))
        .expect("send");
    let deadline = Instant::now() + Duration::from_secs(3);
    let snap = loop {
        let s = engine.snapshot();
        if (s.track_id == Some(TrackId(3)) && s.output_mode == OutputMode::Exclusive)
            || Instant::now() >= deadline
        {
            break s;
        }
        tokio::time::sleep(Duration::from_millis(20)).await;
    };
    assert_eq!(snap.track_id, Some(TrackId(3)), "换模式不该丢掉当前曲目");
    assert_eq!(snap.output_mode, OutputMode::Exclusive);
    let _ = engine.send(EngineCommand::Shutdown);
}

pub(super) fn media_for(track: TrackId, path: &Path, duration_hint_ms: u64) -> MediaSource {
    MediaSource {
        track_id: track,
        location: MediaLocation::CachedFile {
            path: path.to_string_lossy().into_owned(),
        },
        duration_hint_ms,
        gain_db: None,
        range_ms: None,
    }
}

pub(super) fn longest_zero_run(samples: &[f32]) -> usize {
    let mut run = 0usize;
    let mut longest = 0usize;
    for sample in samples {
        if *sample == 0.0 {
            run += 1;
            longest = longest.max(run);
        } else {
            run = 0;
        }
    }
    longest
}

/// 搭一个按 TrackId 返回本地 WAV 的 resolver。
pub(super) fn wav_resolver(
    path_a: std::path::PathBuf,
    path_b: std::path::PathBuf,
) -> mpsc::Sender<ResolveRequest> {
    let (resolve_tx, mut resolve_rx) = mpsc::channel::<ResolveRequest>(8);
    tokio::spawn(async move {
        while let Some((track, reply)) = resolve_rx.recv().await {
            let media = if track == TrackId(1) {
                media_for(track, &path_a, 1_000)
            } else {
                media_for(track, &path_b, 1_000)
            };
            let _ = reply.send(Ok(media));
        }
    });
    resolve_tx
}

#[tokio::test]
async fn alternate_source_preview_restores_transport_and_keeps_queue_identity() {
    let root = temp_dir("alternate-source-preview");
    let original = write_wav(&root, "original.wav", 8000, 1, 40000, 8000);
    let alternate = write_wav(&root, "alternate.wav", 8000, 1, 40000, -8000);
    let factory = Arc::new(NullOutputFactory::new(PcmFormat {
        sample_rate: 8000,
        channels: 1,
    }));
    let (_commands, inbox) = mpsc::unbounded_channel();
    let (snapshots, _) = watch::channel(PlaybackSnapshot::default());
    let (signals, _) = watch::channel(SessionSignalInfo::idle("Null", OutputMode::Shared));
    let (end_info_tx, _) = watch::channel(None);
    let (skipped_tx, _) = broadcast::channel(SKIPPED_CHANNEL_CAP);
    let (load_err_watch_tx, _load_err_watch_rx) = watch::channel(None);
    let (load_err_tx, _load_err_rx) = broadcast::channel(SKIPPED_CHANNEL_CAP);
    let mut state = State::new(
        wav_resolver(original.clone(), original),
        None,
        Handle::current(),
        PlaybackSnapshot::default(),
        Arc::default(),
        Arc::default(),
        Arc::default(),
        Arc::default(),
        Arc::default(),
        Arc::default(),
        None,
        factory.clone(),
        Arc::new(NoopVfsProvider),
        inbox,
        snapshots,
        Arc::new(PendingOutputTarget::default()),
        Arc::new(std::sync::atomic::AtomicU64::new(1)),
        signals,
        end_info_tx,
        skipped_tx,
        load_err_watch_tx,
        load_err_tx,
    );
    let track = TrackId(1);
    state
        .handle(EngineCommand::SetQueue {
            tracks: vec![track, track, TrackId(2)],
            start: 1,
        })
        .await;
    let queue = state.snap.queue.clone();
    async fn samples(factory: &NullOutputFactory, from: usize, sign: f32) {
        tokio::time::timeout(Duration::from_secs(3), async {
            while !factory.captured()[from..]
                .iter()
                .any(|sample| sample * sign > 0.01)
            {
                tokio::time::sleep(Duration::from_millis(10)).await;
            }
        })
        .await
        .unwrap();
    }
    samples(&factory, 0, 1.0).await;
    let media = media_for(track, &alternate, 5000);
    assert!(state
        .start_preview(1, media_for(track, &root.join("missing.wav"), 0))
        .await
        .is_err());
    samples(&factory, factory.captured().len(), 1.0).await;
    state.start_preview(2, media.clone()).await.unwrap();
    samples(&factory, 0, -1.0).await;
    let position = state.snap.position_ms;
    state.finish_preview(false).unwrap();
    assert_eq!(state.snap.state, PlaybackState::Playing);
    assert_eq!(state.snap.position_ms, position);
    samples(&factory, factory.captured().len(), 1.0).await;

    state.handle(EngineCommand::Pause).await;
    state.start_preview(3, media.clone()).await.unwrap();
    let position = state.snap.position_ms;
    state.finish_preview(false).unwrap();
    assert_eq!(state.snap.state, PlaybackState::Paused);
    assert_eq!(state.snap.position_ms, position);
    state.start_preview(4, media.clone()).await.unwrap();
    state.finish_preview(true).unwrap();
    assert_eq!(state.snap.state, PlaybackState::Paused);
    assert_eq!(state.snap.position_ms, position);
    assert_eq!(state.snap.queue, queue);
    assert_eq!(state.snap.queue_index, Some(1));
    state.handle(EngineCommand::Play).await;
    samples(&factory, factory.captured().len(), -1.0).await;

    state.start_preview(5, media).await.unwrap();
    state.handle(EngineCommand::Next).await;
    let (reply, result) = oneshot::channel();
    state
        .handle(EngineCommand::FinishSourcePreview {
            id: 5,
            keep: true,
            reply,
        })
        .await;
    assert!(result.await.unwrap().is_err());
    assert_eq!(state.snap.track_id, Some(TrackId(2)));
    assert_eq!(state.snap.queue, queue);
    drop(state);
    std::fs::remove_dir_all(root).unwrap();
}

/// 引擎级 PLY-01：两首 500 ms 的 WAV 顺序播放，队列自动推进且样本零断点。
#[tokio::test]
async fn engine_splices_album_tracks_without_a_gap() {
    let dir = temp_dir("engine-gapless");
    let frames = 4_000usize; // 500 ms @ 8 kHz 单声道
    let path_a = write_wav(&dir, "a.wav", 8_000, 1, frames, 8_000);
    let path_b = write_wav(&dir, "b.wav", 8_000, 1, frames, -8_000);
    let factory = Arc::new(NullOutputFactory::new(PcmFormat {
        sample_rate: 8_000,
        channels: 1,
    }));
    let engine =
        PlaybackEngine::spawn_with_test_output(wav_resolver(path_a, path_b), factory.clone());
    engine
        .send(EngineCommand::SetQueue {
            tracks: vec![TrackId(1), TrackId(2)],
            start: 0,
        })
        .expect("send");

    let deadline = Instant::now() + Duration::from_secs(10);
    let mut snap = engine.snapshot();
    while Instant::now() < deadline
        && !(snap.track_id == Some(TrackId(2)) && snap.position_ms >= 80)
    {
        tokio::time::sleep(Duration::from_millis(20)).await;
        snap = engine.snapshot();
    }
    assert_eq!(
        snap.track_id,
        Some(TrackId(2)),
        "自然播完必须自动切到第二首"
    );
    assert_eq!(snap.queue_index, Some(1), "队列游标要跟着推进");
    assert_eq!(snap.state, PlaybackState::Playing);
    let _ = engine.send(EngineCommand::Shutdown);
    tokio::time::sleep(Duration::from_millis(150)).await;

    let captured = factory.captured();
    let span = nonzero_span(&captured);
    assert!(
        span.len() > frames + 400,
        "第二首至少播放了一段，实际 {} 帧",
        span.len()
    );
    assert!(span.len() <= frames * 2, "不能多出静音填充");
    assert_eq!(longest_zero_run(span), 0, "曲目边界不能有任何静音样本");
    assert!(
        span[..frames].iter().all(|s| *s > 0.0),
        "前 500 ms 必须是第一首"
    );
    assert!(
        span[frames..].iter().all(|s| *s < 0.0),
        "接缝之后必须立刻是第二首"
    );
    let _ = std::fs::remove_dir_all(&dir);
}

/// 等第一首播到 `ms`，返回当时的快照。
pub(super) async fn wait_for_position(engine: &PlaybackEngine, track: TrackId, ms: u64) {
    let deadline = Instant::now() + Duration::from_secs(5);
    while Instant::now() < deadline {
        let snap = engine.snapshot();
        if snap.track_id == Some(track) && snap.position_ms >= ms {
            return;
        }
        tokio::time::sleep(Duration::from_millis(10)).await;
    }
    panic!("track {track} never reached {ms} ms");
}

/// 等第二首真正出声一段，然后关掉引擎，返回录到的样本。
pub(super) async fn play_until_second_track(
    engine: &PlaybackEngine,
    factory: &NullOutputFactory,
) -> Vec<f32> {
    let deadline = Instant::now() + Duration::from_secs(10);
    let mut snap = engine.snapshot();
    while Instant::now() < deadline
        && !(snap.track_id == Some(TrackId(2)) && snap.position_ms >= 80)
    {
        tokio::time::sleep(Duration::from_millis(20)).await;
        snap = engine.snapshot();
    }
    assert_eq!(snap.track_id, Some(TrackId(2)), "自然播完必须切到第二首");
    assert_eq!(snap.queue_index, Some(1));
    assert_eq!(snap.state, PlaybackState::Playing);
    let _ = engine.send(EngineCommand::Shutdown);
    tokio::time::sleep(Duration::from_millis(150)).await;
    factory.captured()
}

/// 关闭无缝播放（播放中切换、立即生效）：第一首播完、缓冲放空，
/// 重新开一条输出流播第二首，中间是一段正常的换曲间隔。
#[tokio::test]
async fn engine_gapless_off_restarts_the_output_between_tracks() {
    let dir = temp_dir("engine-gapless-off");
    // 2 s at 8 kHz: long enough that the test can toggle gapless while the
    // first track is still playing even on a loaded CI machine.  A 0.5 s
    // track made the command race the natural EOF.
    let frames = 16_000usize;
    let path_a = write_wav(&dir, "a.wav", 8_000, 1, frames, 8_000);
    let path_b = write_wav(&dir, "b.wav", 8_000, 1, frames, -8_000);
    let factory = Arc::new(NullOutputFactory::new(PcmFormat {
        sample_rate: 8_000,
        channels: 1,
    }));
    let engine =
        PlaybackEngine::spawn_with_test_output(wav_resolver(path_a, path_b), factory.clone());
    engine
        .send(EngineCommand::SetQueue {
            tracks: vec![TrackId(1), TrackId(2)],
            start: 0,
        })
        .expect("send");
    // 先按默认（开）播起来、下一首已经预装，再在播放中关掉。
    wait_for_position(&engine, TrackId(1), 100).await;
    engine.send(EngineCommand::SetGapless(false)).expect("send");
    tokio::time::sleep(Duration::from_millis(30)).await;
    assert!(!engine.snapshot().gapless);

    let captured = play_until_second_track(&engine, &factory).await;
    assert_eq!(factory.created_count(), 2, "关闭无缝后换曲要重新开流");
    let span = nonzero_span(&captured);
    let first_negative = span.iter().position(|s| *s < 0.0).expect("第二首出声");
    assert!(
        span[..first_negative].iter().all(|s| *s >= 0.0),
        "第二首之前只能是第一首和静音"
    );
    assert_eq!(
        span[..first_negative].iter().filter(|s| **s > 0.0).count(),
        frames,
        "第一首必须完整播完（不截断、不重叠）"
    );
    let _ = std::fs::remove_dir_all(&dir);
}

/// 关闭无缝 + 开着交叉淡入淡出：为混音预装了下一首，但曲目太短不触发淡变时，
/// EOF 也不能偷偷样本级拼接，要走正常换曲。
#[tokio::test]
async fn engine_gapless_off_with_crossfade_does_not_splice_at_eof() {
    let dir = temp_dir("engine-gapless-off-xfade");
    // 1.5 s at 8 kHz: longer than the 100 ms check but still shorter than
    // 2 × 1 s, so the crossfade trigger never fires.
    let frames = 12_000usize;
    let path_a = write_wav(&dir, "a.wav", 8_000, 1, frames, 8_000);
    let path_b = write_wav(&dir, "b.wav", 8_000, 1, frames, -8_000);
    let factory = Arc::new(NullOutputFactory::new(PcmFormat {
        sample_rate: 8_000,
        channels: 1,
    }));
    let engine =
        PlaybackEngine::spawn_with_test_output(wav_resolver(path_a, path_b), factory.clone());
    engine
        .send(EngineCommand::SetCrossfade {
            duration_ms: 1_000,
            smart_silence: false,
        })
        .expect("send");
    engine
        .send(EngineCommand::SetQueue {
            tracks: vec![TrackId(1), TrackId(2)],
            start: 0,
        })
        .expect("send");
    wait_for_position(&engine, TrackId(1), 100).await;
    engine.send(EngineCommand::SetGapless(false)).expect("send");

    let captured = play_until_second_track(&engine, &factory).await;
    assert_eq!(factory.created_count(), 2, "EOF 不能拼接，必须重新开流");
    let span = nonzero_span(&captured);
    let first_negative = span.iter().position(|s| *s < 0.0).expect("第二首出声");
    assert_eq!(
        span[..first_negative].iter().filter(|s| **s > 0.0).count(),
        frames
    );
    let _ = std::fs::remove_dir_all(&dir);
}

/// 对照：开着交叉淡入淡出但曲目太短时，默认（无缝开）仍在同一条流里零间隔拼接。
#[tokio::test]
async fn engine_gapless_on_with_crossfade_still_splices_short_tracks() {
    let dir = temp_dir("engine-gapless-on-xfade");
    let frames = 3_900usize;
    let path_a = write_wav(&dir, "a.wav", 8_000, 1, frames, 8_000);
    let path_b = write_wav(&dir, "b.wav", 8_000, 1, frames, -8_000);
    let factory = Arc::new(NullOutputFactory::new(PcmFormat {
        sample_rate: 8_000,
        channels: 1,
    }));
    let engine =
        PlaybackEngine::spawn_with_test_output(wav_resolver(path_a, path_b), factory.clone());
    engine
        .send(EngineCommand::SetCrossfade {
            duration_ms: 1_000,
            smart_silence: false,
        })
        .expect("send");
    engine
        .send(EngineCommand::SetQueue {
            tracks: vec![TrackId(1), TrackId(2)],
            start: 0,
        })
        .expect("send");

    let captured = play_until_second_track(&engine, &factory).await;
    assert_eq!(factory.created_count(), 1, "无缝开启时不重建输出流");
    let span = nonzero_span(&captured);
    assert_eq!(longest_zero_run(span), 0, "曲目边界不能有静音");
    assert!(span[..frames].iter().all(|s| *s > 0.0));
    assert!(span[frames..].iter().all(|s| *s < 0.0));
    let _ = std::fs::remove_dir_all(&dir);
}

/// 单曲循环也必须无缝：重复的是同一首，中间不能重建会话。
#[tokio::test]
async fn engine_repeat_one_splices_the_same_track_without_a_gap() {
    let dir = temp_dir("engine-repeat-one");
    let frames = 3_200usize; // 400 ms @ 8 kHz
    let path_a = write_wav(&dir, "a.wav", 8_000, 1, frames, 8_000);
    let factory = Arc::new(NullOutputFactory::new(PcmFormat {
        sample_rate: 8_000,
        channels: 1,
    }));
    let engine = PlaybackEngine::spawn_with_test_output(
        wav_resolver(path_a.clone(), path_a),
        factory.clone(),
    );
    engine
        .send(EngineCommand::SetQueue {
            tracks: vec![TrackId(1)],
            start: 0,
        })
        .expect("send");
    engine
        .send(EngineCommand::SetRepeat(RepeatMode::One))
        .expect("send");

    let deadline = Instant::now() + Duration::from_secs(10);
    let mut played = 0usize;
    while Instant::now() < deadline && played < frames * 2 + 400 {
        tokio::time::sleep(Duration::from_millis(20)).await;
        played = factory
            .captured()
            .iter()
            .filter(|sample| **sample != 0.0)
            .count();
    }
    assert!(
        played >= frames * 2,
        "单曲循环至少应该播完两遍，实际 {played} 帧"
    );
    let snap = engine.snapshot();
    assert_eq!(snap.track_id, Some(TrackId(1)));
    assert_eq!(snap.repeat, RepeatMode::One);
    let _ = engine.send(EngineCommand::Shutdown);
    tokio::time::sleep(Duration::from_millis(150)).await;

    let captured = factory.captured();
    let span = nonzero_span(&captured);
    assert_eq!(longest_zero_run(span), 0, "循环边界不能有静音");
    assert!(span.iter().all(|s| *s > 0.0));
    let _ = std::fs::remove_dir_all(&dir);
}

/// 手动「下一首」仍然立即切歌，不能等当前曲目自然播完。
#[tokio::test]
async fn engine_manual_next_cuts_immediately() {
    let dir = temp_dir("engine-manual-next");
    let path_a = write_wav(&dir, "a.wav", 8_000, 1, 8_000, 8_000); // 1 秒
    let path_b = write_wav(&dir, "b.wav", 8_000, 1, 4_000, -8_000);
    let factory = Arc::new(NullOutputFactory::new(PcmFormat {
        sample_rate: 8_000,
        channels: 1,
    }));
    let engine =
        PlaybackEngine::spawn_with_test_output(wav_resolver(path_a, path_b), factory.clone());
    engine
        .send(EngineCommand::SetQueue {
            tracks: vec![TrackId(1), TrackId(2)],
            start: 0,
        })
        .expect("send");

    let deadline = Instant::now() + Duration::from_secs(5);
    while Instant::now() < deadline {
        let snap = engine.snapshot();
        if snap.track_id == Some(TrackId(1)) && snap.position_ms >= 200 {
            break;
        }
        tokio::time::sleep(Duration::from_millis(20)).await;
    }
    let began = Instant::now();
    engine.send(EngineCommand::Next).expect("send");
    let deadline = Instant::now() + Duration::from_secs(3);
    let mut snap = engine.snapshot();
    while Instant::now() < deadline && snap.track_id != Some(TrackId(2)) {
        tokio::time::sleep(Duration::from_millis(20)).await;
        snap = engine.snapshot();
    }
    assert_eq!(snap.track_id, Some(TrackId(2)), "手动下一首要立即生效");
    assert!(
        began.elapsed() < Duration::from_millis(700),
        "不能等到第一首自然结束：耗时 {:?}",
        began.elapsed()
    );
    let _ = engine.send(EngineCommand::Shutdown);
    tokio::time::sleep(Duration::from_millis(150)).await;
    let _ = std::fs::remove_dir_all(&dir);
}
