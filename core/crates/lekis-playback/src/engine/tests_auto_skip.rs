use super::*;
use crate::decode::PcmFormat;
use crate::test_support::{temp_dir, write_wav, NullOutputFactory};
use crate::MediaLocation;
use lekis_types::{LekisError, PlaybackState, TrackId};
use std::sync::Arc;
use std::time::{Duration, Instant};
use tokio::sync::mpsc;

/// 信号路径遥测快照：空闲态、活跃共享播放（含重采样 / ReplayGain / GEQ / PEQ / 人声消减 / 交叉馈送 / 倍速变调）实时一致。
#[tokio::test]
async fn engine_signal_path_reflects_live_session_and_dsp_state() {
    use crate::eq::{EqSettings, PeqFilter, PeqFilterKind, PeqSettings};

    let dir = temp_dir("engine-signal-path");
    let path_a = write_wav(&dir, "a.wav", 8_000, 2, 16_000, 6_000); // 2 s @ 8 kHz 立体声
    let (tx, mut rx) = mpsc::channel::<ResolveRequest>(8);
    let path_clone = path_a.clone();
    tokio::spawn(async move {
        while let Some((track_id, reply)) = rx.recv().await {
            let _ = reply.send(Ok(MediaSource {
                track_id,
                location: MediaLocation::CachedFile {
                    path: path_clone.to_string_lossy().into_owned(),
                },
                duration_hint_ms: 2_000,
                gain_db: Some(-4.5),
                range_ms: None,
            }));
        }
    });

    let eq = Arc::new(EqControl::default());
    // 设备 16 kHz、音源 8 kHz → 触发重采样。
    let factory = Arc::new(NullOutputFactory::new(PcmFormat {
        sample_rate: 16_000,
        channels: 2,
    }));
    let engine = PlaybackEngine::spawn_with_output(
        tx,
        eq.clone(),
        Arc::new(CrossfadeControl::default()),
        None,
        None,
        factory,
    );

    // 1) 空闲态遥测。
    let idle = engine.signal_path();
    assert_eq!(idle.source_codec, None);
    assert_eq!(idle.output_sample_rate, None);
    assert_eq!(idle.output_backend, "Null");
    assert_eq!(idle.output_mode, "shared");
    assert!(!idle.is_bit_perfect);
    assert!(!idle.is_dop);
    assert!(!idle.resampler_active);
    assert!(!idle.limiter_active);
    assert_eq!(idle.replaygain_db, None);

    // 2) 开启各类 DSP 并开始播放。
    eq.set(EqSettings {
        enabled: true,
        preamp_db: -1.5,
        bands_db: [0.0; 10],
    });
    eq.set_peq(&PeqSettings {
        enabled: true,
        preamp_db: 0.0,
        filters: vec![
            PeqFilter {
                enabled: true,
                kind: PeqFilterKind::Peaking,
                frequency_hz: 500.0,
                gain_db: 2.0,
                q: 1.0,
            },
            PeqFilter {
                enabled: true,
                kind: PeqFilterKind::HighShelf,
                frequency_hz: 4_000.0,
                gain_db: -1.0,
                q: 0.7,
            },
        ],
    });
    engine
        .send(EngineCommand::SetVocalReduction(0.65))
        .expect("send vocal");
    engine
        .send(EngineCommand::SetCrossfeed {
            enabled: true,
            cutoff_hz: 700.0,
            feed_db: 4.5,
        })
        .expect("send crossfeed");
    engine
        .send(EngineCommand::SetBalance(0.2))
        .expect("send balance");
    engine
        .send(EngineCommand::SetTempo {
            speed: 1.5,
            skip_silence: true,
        })
        .expect("send tempo");
    engine
        .send(EngineCommand::SetPitch(-2.0))
        .expect("send pitch");
    engine
        .send(EngineCommand::SetQueue {
            tracks: vec![TrackId(1)],
            start: 0,
        })
        .expect("send queue");

    let deadline = Instant::now() + Duration::from_secs(5);
    while Instant::now() < deadline {
        if engine.snapshot().state == PlaybackState::Playing {
            break;
        }
        tokio::time::sleep(Duration::from_millis(20)).await;
    }
    assert_eq!(engine.snapshot().state, PlaybackState::Playing);
    assert!((engine.vocal_reduction() - 0.65).abs() < 1e-6);

    let path = engine.signal_path();
    assert_eq!(path.source_codec.as_deref(), Some("WAV"));
    assert_eq!(path.source_sample_rate, Some(8_000));
    assert_eq!(path.source_bits_per_sample, Some(16));
    assert_eq!(path.source_channels, Some(2));
    assert!(!path.is_dop);
    assert!(!path.is_bit_perfect);
    assert!(path.resampler_active);
    assert_eq!(path.output_sample_rate, Some(16_000));
    assert_eq!(path.output_backend, "Null");
    assert_eq!(path.output_mode, "shared");
    assert_eq!(path.replaygain_db, Some(-4.5));
    assert!(path.geq_active);
    assert!(path.peq_active);
    assert_eq!(path.peq_band_count, 2);
    assert!(path.crossfeed_active);
    assert!((path.vocal_reduction - 0.65).abs() < 1e-6);
    assert!((path.balance - 0.2).abs() < 1e-6);
    assert!((path.tempo_speed - 1.5).abs() < 1e-6);
    assert!((path.pitch_semitones - (-2.0)).abs() < 1e-6);
    assert!(path.skip_silence);
    assert!(path.limiter_active);

    let _ = engine.send(EngineCommand::Shutdown);
    tokio::time::sleep(Duration::from_millis(150)).await;
    let _ = std::fs::remove_dir_all(&dir);
}

#[tokio::test]
async fn auto_skip_advances_past_unplayable_tracks_and_emits_notices() {
    let dir = temp_dir("auto-skip-ok");
    let good_wav = write_wav(&dir, "good.wav", 8_000, 1, 1_600, 8_000);

    let (resolve_tx, mut resolve_rx) = mpsc::channel::<ResolveRequest>(16);
    let good_path = good_wav.to_string_lossy().into_owned();
    tokio::spawn(async move {
        while let Some((track, reply)) = resolve_rx.recv().await {
            match track.0 {
                1 => {
                    let _ = reply.send(Err(LekisError::not_found("missing file")));
                }
                2 => {
                    let _ = reply.send(Ok(MediaSource {
                        track_id: track,
                        location: MediaLocation::CachedFile {
                            path: "C:/definitely/broken-track-2.flac".into(),
                        },
                        duration_hint_ms: 1_000,
                        gain_db: None,
                        range_ms: None,
                    }));
                }
                3 => {
                    let _ = reply.send(Ok(MediaSource {
                        track_id: track,
                        location: MediaLocation::CachedFile {
                            path: good_path.clone(),
                        },
                        duration_hint_ms: 200,
                        gain_db: None,
                        range_ms: None,
                    }));
                }
                _ => {
                    let _ = reply.send(Err(LekisError::not_found("unexpected")));
                }
            }
        }
    });

    let factory = Arc::new(NullOutputFactory::new(PcmFormat {
        sample_rate: 8_000,
        channels: 1,
    }));
    let engine = PlaybackEngine::spawn_with_test_output(resolve_tx, factory);
    let mut skips = engine.subscribe_skips();

    engine
        .send(EngineCommand::SetQueue {
            tracks: vec![TrackId(1), TrackId(2), TrackId(3)],
            start: 0,
        })
        .expect("send queue");

    let deadline = Instant::now() + Duration::from_secs(5);
    while Instant::now() < deadline {
        let snap = engine.snapshot();
        if snap.track_id == Some(TrackId(3)) && snap.state == PlaybackState::Playing {
            break;
        }
        tokio::time::sleep(Duration::from_millis(20)).await;
    }
    let snap = engine.snapshot();
    assert_eq!(snap.track_id, Some(TrackId(3)));
    assert_eq!(snap.state, PlaybackState::Playing);

    let first = skips.try_recv().expect("skip notice for track 1");
    assert_eq!(first.track_id, TrackId(1));
    assert!(first.reason.contains("missing file"));
    let second = skips.try_recv().expect("skip notice for track 2");
    assert_eq!(second.track_id, TrackId(2));
    assert!(!second.reason.is_empty());

    let _ = engine.send(EngineCommand::Shutdown);
    tokio::time::sleep(Duration::from_millis(80)).await;
    let _ = std::fs::remove_dir_all(&dir);
}

#[tokio::test]
async fn auto_skip_respects_disabled_setting_and_consecutive_cap() {
    let (resolve_tx, mut resolve_rx) = mpsc::channel::<ResolveRequest>(32);
    let attempts = Arc::new(std::sync::atomic::AtomicUsize::new(0));
    let attempts_bg = attempts.clone();
    tokio::spawn(async move {
        while let Some((_track, reply)) = resolve_rx.recv().await {
            attempts_bg.fetch_add(1, std::sync::atomic::Ordering::SeqCst);
            let _ = reply.send(Err(LekisError::not_found("offline")));
        }
    });

    let factory = Arc::new(NullOutputFactory::new(PcmFormat {
        sample_rate: 8_000,
        channels: 1,
    }));
    let engine = PlaybackEngine::spawn_with_test_output(resolve_tx, factory);
    let mut skips = engine.subscribe_skips();

    // 15 bad tracks -> capped at MAX_CONSECUTIVE_SKIPS (10 skips = 11 attempts), pauses cleanly.
    let tracks: Vec<TrackId> = (1..=15).map(TrackId).collect();
    engine
        .send(EngineCommand::SetQueue { tracks, start: 0 })
        .expect("send queue");

    let deadline = Instant::now() + Duration::from_secs(3);
    while Instant::now() < deadline {
        if engine.snapshot().state == PlaybackState::Paused
            && attempts.load(std::sync::atomic::Ordering::SeqCst) > MAX_CONSECUTIVE_SKIPS
        {
            break;
        }
        tokio::time::sleep(Duration::from_millis(20)).await;
    }
    assert_eq!(engine.snapshot().state, PlaybackState::Paused);
    assert_eq!(
        attempts.load(std::sync::atomic::Ordering::SeqCst),
        MAX_CONSECUTIVE_SKIPS + 1
    );
    let mut notice_count = 0;
    while skips.try_recv().is_ok() {
        notice_count += 1;
    }
    assert_eq!(notice_count, MAX_CONSECUTIVE_SKIPS);

    // Disabling auto-skip pauses on the very first failed track without advancing.
    attempts.store(0, std::sync::atomic::Ordering::SeqCst);
    engine
        .send(EngineCommand::SetAutoSkipUnplayable(false))
        .expect("disable auto-skip");
    engine
        .send(EngineCommand::SetQueue {
            tracks: vec![TrackId(101), TrackId(102)],
            start: 0,
        })
        .expect("send queue");
    tokio::time::sleep(Duration::from_millis(120)).await;
    assert_eq!(engine.snapshot().track_id, Some(TrackId(101)));
    assert_eq!(engine.snapshot().state, PlaybackState::Paused);
    assert_eq!(attempts.load(std::sync::atomic::Ordering::SeqCst), 1);
    assert!(skips.try_recv().is_err());

    let _ = engine.send(EngineCommand::Shutdown);
}

#[tokio::test]
async fn last_track_failure_preserves_queue_cursor() {
    let dir = temp_dir("last-track-cursor");
    let good_wav = write_wav(&dir, "good.wav", 8_000, 1, 1_600, 8_000);
    let good_path = good_wav.to_string_lossy().into_owned();

    let (resolve_tx, mut resolve_rx) = mpsc::channel::<ResolveRequest>(16);
    tokio::spawn(async move {
        while let Some((track, reply)) = resolve_rx.recv().await {
            match track.0 {
                1 => {
                    let _ = reply.send(Ok(MediaSource {
                        track_id: track,
                        location: MediaLocation::CachedFile {
                            path: good_path.clone(),
                        },
                        duration_hint_ms: 200,
                        gain_db: None,
                        range_ms: None,
                    }));
                }
                _ => {
                    let _ = reply.send(Err(LekisError::not_found("missing last track")));
                }
            }
        }
    });

    let factory = Arc::new(NullOutputFactory::new(PcmFormat {
        sample_rate: 8_000,
        channels: 1,
    }));
    let engine = PlaybackEngine::spawn_with_test_output(resolve_tx, factory);

    // Start directly on the last track (index 1), which fails in RepeatMode::Off.
    engine
        .send(EngineCommand::SetQueue {
            tracks: vec![TrackId(1), TrackId(2)],
            start: 1,
        })
        .expect("send queue");

    let deadline = Instant::now() + Duration::from_secs(3);
    while Instant::now() < deadline {
        let snap = engine.snapshot();
        if snap.state == PlaybackState::Paused && snap.track_id == Some(TrackId(2)) {
            break;
        }
        tokio::time::sleep(Duration::from_millis(20)).await;
    }
    let snap = engine.snapshot();
    assert_eq!(snap.state, PlaybackState::Paused);
    assert_eq!(snap.track_id, Some(TrackId(2)));
    assert_eq!(
        snap.queue_index,
        Some(1),
        "failing on the last track must not wipe queue cursor to None"
    );

    // Previous must move cleanly to Track 1 and play rather than ending the queue.
    engine.send(EngineCommand::Previous).expect("send previous");
    let deadline = Instant::now() + Duration::from_secs(3);
    while Instant::now() < deadline {
        let snap = engine.snapshot();
        if snap.track_id == Some(TrackId(1)) && snap.state == PlaybackState::Playing {
            break;
        }
        tokio::time::sleep(Duration::from_millis(20)).await;
    }
    let snap = engine.snapshot();
    assert_eq!(snap.track_id, Some(TrackId(1)));
    assert_eq!(snap.queue_index, Some(0));
    assert_eq!(snap.state, PlaybackState::Playing);

    let _ = engine.send(EngineCommand::Shutdown);
    tokio::time::sleep(Duration::from_millis(80)).await;
    let _ = std::fs::remove_dir_all(&dir);
}

#[tokio::test]
async fn previous_auto_skips_backward_past_unplayable_track() {
    let dir = temp_dir("prev-auto-skip-back");
    let wav1 = write_wav(&dir, "t1.wav", 8_000, 1, 24_000, 8_000);
    let wav3 = write_wav(&dir, "t3.wav", 8_000, 1, 24_000, -8_000);
    let p1 = wav1.to_string_lossy().into_owned();
    let p3 = wav3.to_string_lossy().into_owned();

    let (resolve_tx, mut resolve_rx) = mpsc::channel::<ResolveRequest>(16);
    tokio::spawn(async move {
        while let Some((track, reply)) = resolve_rx.recv().await {
            match track.0 {
                1 => {
                    let _ = reply.send(Ok(MediaSource {
                        track_id: track,
                        location: MediaLocation::CachedFile { path: p1.clone() },
                        duration_hint_ms: 3_000,
                        gain_db: None,
                        range_ms: None,
                    }));
                }
                3 => {
                    let _ = reply.send(Ok(MediaSource {
                        track_id: track,
                        location: MediaLocation::CachedFile { path: p3.clone() },
                        duration_hint_ms: 3_000,
                        gain_db: None,
                        range_ms: None,
                    }));
                }
                _ => {
                    let _ = reply.send(Err(LekisError::not_found("broken middle track")));
                }
            }
        }
    });

    let factory = Arc::new(NullOutputFactory::new(PcmFormat {
        sample_rate: 8_000,
        channels: 1,
    }));
    let engine = PlaybackEngine::spawn_with_test_output(resolve_tx, factory);
    let mut skips = engine.subscribe_skips();

    // Start on Track 3 (index 2), then press Previous: Track 2 fails and skips backward to Track 1.
    engine
        .send(EngineCommand::SetQueue {
            tracks: vec![TrackId(1), TrackId(2), TrackId(3)],
            start: 2,
        })
        .expect("send queue");
    let deadline = Instant::now() + Duration::from_secs(3);
    while Instant::now() < deadline {
        let snap = engine.snapshot();
        if snap.track_id == Some(TrackId(3)) && snap.state == PlaybackState::Playing {
            break;
        }
        tokio::time::sleep(Duration::from_millis(20)).await;
    }
    assert_eq!(engine.snapshot().track_id, Some(TrackId(3)));

    engine.send(EngineCommand::Previous).expect("send previous");
    let deadline = Instant::now() + Duration::from_secs(3);
    while Instant::now() < deadline {
        let snap = engine.snapshot();
        if snap.track_id == Some(TrackId(1)) && snap.state == PlaybackState::Playing {
            break;
        }
        tokio::time::sleep(Duration::from_millis(20)).await;
    }
    let snap = engine.snapshot();
    assert_eq!(snap.track_id, Some(TrackId(1)));
    assert_eq!(snap.queue_index, Some(0));
    assert_eq!(snap.state, PlaybackState::Playing);

    let notice = skips.try_recv().expect("skip notice for middle track");
    assert_eq!(notice.track_id, TrackId(2));

    let _ = engine.send(EngineCommand::Shutdown);
    tokio::time::sleep(Duration::from_millis(80)).await;
    let _ = std::fs::remove_dir_all(&dir);
}
