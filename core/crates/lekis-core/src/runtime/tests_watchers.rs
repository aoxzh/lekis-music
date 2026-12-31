use super::watchers::*;
use super::*;
use lekis_playback::EngineCommand;
use std::path::PathBuf;
use std::sync::atomic::Ordering;

#[test]
fn dirty_dirs_marks_parent_chain_only() {
    let root = PathBuf::from("/music");
    let mut dirty = std::collections::HashSet::new();
    record_dirty_dirs(
        &root,
        &[PathBuf::from("/music/ArtistA/Album1/01.flac")],
        &mut dirty,
    );
    assert!(dirty.contains(""));
    assert!(dirty.contains("ArtistA"));
    assert!(dirty.contains("ArtistA/Album1"));
    assert!(!dirty.contains("ArtistB"));
    assert!(!dirty.contains("ArtistA/Album2"));
}

#[test]
fn watcher_scan_claim_deduplicates_active_scans() {
    let cancels = std::sync::Mutex::new(std::collections::HashMap::new());
    let src = SourceId(7);

    let first = try_claim_watcher_scan(&cancels, src);
    assert!(first.is_some());
    // 活跃扫描进行中时，监听扫描必须跳过/等待而不是并发双扫。
    assert!(try_claim_watcher_scan(&cancels, src).is_none());

    // 若外部已取消旧扫描，允许新的扫描接管。
    if let Some(handle) = &first {
        handle.cancel();
    }
    let second = try_claim_watcher_scan(&cancels, src);
    assert!(second.is_some());

    // 释放旧 handle 不应误删新 handle。
    if let Some(handle) = &first {
        assert!(!release_watcher_scan(&cancels, src, handle));
    }
    assert!(try_claim_watcher_scan(&cancels, src).is_none());

    if let Some(handle) = &second {
        assert!(release_watcher_scan(&cancels, src, handle));
    }
    assert!(try_claim_watcher_scan(&cancels, src).is_some());
}

#[test]
fn autoplay_guard_triggers_once_per_tail_and_respects_repeat_and_remaining() {
    let mut guard = AutoplayGuard::default();
    let mut snap = lekis_playback::PlaybackSnapshot {
        state: PlaybackState::Playing,
        track_id: Some(TrackId(1)),
        queue: Arc::from(vec![TrackId(1), TrackId(2), TrackId(3)]),
        queue_len: 3,
        queue_index: Some(0),
        queue_version: 1,
        repeat: RepeatMode::Off,
        ..Default::default()
    };

    // Remaining = 2 (> 1): must not trigger.
    assert_eq!(guard.check_and_arm(&snap, true), None);

    // Advance to index 1 -> remaining = 1 (<= 1): triggers with seed TrackId(2).
    snap.queue_index = Some(1);
    snap.track_id = Some(TrackId(2));
    // Disabled -> no trigger.
    assert_eq!(guard.check_and_arm(&snap, false), None);
    // Repeat On -> no trigger.
    snap.repeat = RepeatMode::All;
    assert_eq!(guard.check_and_arm(&snap, true), None);
    snap.repeat = RepeatMode::Off;

    // First trigger fires.
    assert_eq!(guard.check_and_arm(&snap, true), Some(TrackId(2)));
    // Duplicate rapid tick on the exact same queue tail must be suppressed.
    snap.position_ms = 5_000;
    assert_eq!(guard.check_and_arm(&snap, true), None);

    // Synthetic podcast / radio IDs must never seed autoplay.
    let mut pod_snap = snap.clone();
    pod_snap.queue_version = 2;
    pod_snap.track_id = Some(PodcastEpisodeId(5).track_id());
    assert_eq!(guard.check_and_arm(&pod_snap, true), None);

    // Once queue advances to a new tail (new version/len), guard arms again.
    snap.queue = Arc::from(vec![TrackId(1), TrackId(2), TrackId(3), TrackId(4)]);
    snap.queue_len = 4;
    snap.queue_version = 3;
    snap.queue_index = Some(3);
    snap.track_id = Some(TrackId(4));
    assert_eq!(guard.check_and_arm(&snap, true), Some(TrackId(4)));
    assert_eq!(guard.check_and_arm(&snap, true), None);

    // Toggling off resets the guard so re-enabling can trigger again.
    assert_eq!(guard.check_and_arm(&snap, false), None);
    assert_eq!(guard.check_and_arm(&snap, true), Some(TrackId(4)));
}

#[tokio::test]
async fn auto_continue_watcher_headless_respects_clear_pause_natural_and_override() {
    use lekis_library::{ScannedFile, ScannedTags};
    use lekis_playback::decode::PcmFormat;
    use lekis_playback::output::{AudioOutput, OutputDevice, OutputMode, SampleSource};
    use lekis_playback::session::OutputFactory;
    use lekis_playback::{MediaLocation, MediaSource};
    use std::sync::atomic::AtomicBool;
    use std::time::{Duration, Instant};

    struct HeadlessOutput {
        fmt: PcmFormat,
        stop: Arc<AtomicBool>,
        paused: Arc<AtomicBool>,
        worker: Option<std::thread::JoinHandle<()>>,
    }
    impl AudioOutput for HeadlessOutput {
        fn devices(&self) -> Result<Vec<OutputDevice>> {
            Ok(Vec::new())
        }
        fn start(
            &mut self,
            _device_id: Option<&str>,
            _format: PcmFormat,
            _mode: OutputMode,
            mut source: Box<dyn SampleSource>,
        ) -> Result<PcmFormat> {
            let stop = self.stop.clone();
            let paused = self.paused.clone();
            let fmt = self.fmt;
            self.worker = Some(std::thread::spawn(move || {
                std::thread::sleep(Duration::from_millis(30));
                let mut buf = vec![0.0f32; 400];
                while !stop.load(Ordering::Acquire) {
                    if paused.load(Ordering::Acquire) {
                        std::thread::sleep(Duration::from_millis(10));
                        continue;
                    }
                    source.fill(&mut buf);
                    std::thread::sleep(Duration::from_millis(20));
                }
            }));
            Ok(fmt)
        }
        fn pause(&mut self) -> Result<()> {
            self.paused.store(true, Ordering::Release);
            Ok(())
        }
        fn resume(&mut self) -> Result<()> {
            self.paused.store(false, Ordering::Release);
            Ok(())
        }
        fn stop(&mut self) -> Result<()> {
            self.stop.store(true, Ordering::Release);
            if let Some(h) = self.worker.take() {
                let _ = h.join();
            }
            Ok(())
        }
    }
    impl Drop for HeadlessOutput {
        fn drop(&mut self) {
            let _ = self.stop();
        }
    }
    struct HeadlessFactory(PcmFormat);
    impl OutputFactory for HeadlessFactory {
        fn plan_format(
            &self,
            _device_id: Option<&str>,
            _requested: PcmFormat,
        ) -> Result<PcmFormat> {
            Ok(self.0)
        }
        fn create(&self) -> Box<dyn AudioOutput> {
            Box::new(HeadlessOutput {
                fmt: self.0,
                stop: Arc::new(AtomicBool::new(false)),
                paused: Arc::new(AtomicBool::new(false)),
                worker: None,
            })
        }
        fn default_backend_name(&self) -> &'static str {
            "Headless"
        }
    }

    fn write_pcm_wav(path: &std::path::Path, frames: usize) {
        let sample_rate = 8_000u32;
        let channels = 1u16;
        let bits = 16u16;
        let block_align = channels * bits / 8;
        let data_len = (frames as u32) * u32::from(block_align);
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
        std::fs::write(path, buf).unwrap();
    }

    let dir = std::env::temp_dir().join(format!(
        "lekis-auto-continue-headless-{}-{}",
        std::process::id(),
        now_ms()
    ));
    std::fs::create_dir_all(&dir).unwrap();
    let wav_long = dir.join("long.wav");
    let wav_short = dir.join("short.wav");
    write_pcm_wav(&wav_long, 32_000); // ~4 s
    write_pcm_wav(&wav_short, 2_400); // ~0.3 s

    let library = Library::open(&dir.join("lib.sqlite")).unwrap();
    let src = library
        .add_source(SourceConfig {
            id: None,
            kind: SourceKind::Local,
            name: "Local".into(),
            addresses: vec![dir.to_string_lossy().into_owned()],
            root_path: dir.to_string_lossy().into_owned(),
            credential_ref: None,
            options: Default::default(),
            enabled: true,
        })
        .await
        .unwrap();
    library
        .upsert_scanned(vec![
            ScannedFile {
                source_id: src,
                path: "long.wav".into(),
                size: 64_044,
                mtime_ms: 1,
                tags: ScannedTags {
                    title: "Long".into(),
                    duration_ms: 4_000,
                    ..Default::default()
                },
            },
            ScannedFile {
                source_id: src,
                path: "short.wav".into(),
                size: 4_844,
                mtime_ms: 1,
                tags: ScannedTags {
                    title: "Short".into(),
                    duration_ms: 300,
                    ..Default::default()
                },
            },
        ])
        .await
        .unwrap();
    library
        .set_setting(settings::AUTO_CONTINUE, "true")
        .await
        .unwrap();
    let rows = library
        .list_track_rows(TrackQuery {
            sort: TrackSort::Title,
            offset: 0,
            limit: 10,
        })
        .await
        .unwrap();
    let long_id = rows.iter().find(|r| r.title == "Long").unwrap().id;
    let short_id = rows.iter().find(|r| r.title == "Short").unwrap().id;

    let (res_tx, mut res_rx) =
        tokio::sync::mpsc::channel::<lekis_playback::engine::ResolveRequest>(16);
    let p_long = wav_long.to_string_lossy().into_owned();
    let p_short = wav_short.to_string_lossy().into_owned();
    tokio::spawn(async move {
        while let Some((tid, reply)) = res_rx.recv().await {
            let path = if tid == long_id {
                p_long.clone()
            } else {
                p_short.clone()
            };
            let _ = reply.send(Ok(MediaSource {
                track_id: tid,
                location: MediaLocation::CachedFile { path },
                duration_hint_ms: if tid == long_id { 4_000 } else { 300 },
                gain_db: None,
                range_ms: None,
            }));
        }
    });

    let factory = Arc::new(HeadlessFactory(PcmFormat {
        sample_rate: 8_000,
        channels: 1,
    }));
    let engine = PlaybackEngine::spawn_with_output_factory(res_tx, None, factory);
    let watcher = tokio::spawn(run_auto_continue_watcher(engine.clone(), library.clone()));

    // 1) Clearing while Playing must stay stopped (queue_len == 0).
    engine
        .send(EngineCommand::SetQueue {
            tracks: vec![long_id],
            start: 0,
        })
        .unwrap();
    let deadline = Instant::now() + Duration::from_secs(3);
    while engine.snapshot().state != PlaybackState::Playing && Instant::now() < deadline {
        tokio::time::sleep(Duration::from_millis(15)).await;
    }
    assert_eq!(engine.snapshot().state, PlaybackState::Playing);
    engine
        .send(EngineCommand::SetQueue {
            tracks: Vec::new(),
            start: 0,
        })
        .unwrap();
    tokio::time::sleep(Duration::from_millis(300)).await;
    assert_eq!(engine.snapshot().queue_len, 0);

    // 2) Clearing while Paused must also stay stopped (queue_len == 0).
    engine
        .send(EngineCommand::SetQueue {
            tracks: vec![long_id],
            start: 0,
        })
        .unwrap();
    let deadline = Instant::now() + Duration::from_secs(3);
    while engine.snapshot().state != PlaybackState::Playing && Instant::now() < deadline {
        tokio::time::sleep(Duration::from_millis(15)).await;
    }
    engine.send(EngineCommand::Pause).unwrap();
    let deadline = Instant::now() + Duration::from_secs(2);
    while engine.snapshot().state != PlaybackState::Paused && Instant::now() < deadline {
        tokio::time::sleep(Duration::from_millis(15)).await;
    }
    engine
        .send(EngineCommand::SetQueue {
            tracks: Vec::new(),
            start: 0,
        })
        .unwrap();
    tokio::time::sleep(Duration::from_millis(300)).await;
    assert_eq!(engine.snapshot().queue_len, 0);

    // 3) Natural end DOES trigger auto-continue and loads the other library track (long_id).
    engine
        .send(EngineCommand::SetQueue {
            tracks: vec![short_id],
            start: 0,
        })
        .unwrap();
    let deadline = Instant::now() + Duration::from_secs(5);
    while Instant::now() < deadline {
        let s = engine.snapshot();
        if s.track_id == Some(long_id) && s.state == PlaybackState::Playing {
            break;
        }
        tokio::time::sleep(Duration::from_millis(20)).await;
    }
    let roaming = engine.snapshot();
    assert_eq!(roaming.track_id, Some(long_id));
    assert_eq!(roaming.state, PlaybackState::Playing);

    // 4) Clearing and immediately playing a chosen track is never overwritten.
    engine
        .send(EngineCommand::SetQueue {
            tracks: Vec::new(),
            start: 0,
        })
        .unwrap();
    engine
        .send(EngineCommand::SetQueue {
            tracks: vec![long_id],
            start: 0,
        })
        .unwrap();
    tokio::time::sleep(Duration::from_millis(300)).await;
    let overridden = engine.snapshot();
    assert_eq!(overridden.track_id, Some(long_id));
    assert_eq!(overridden.state, PlaybackState::Playing);

    watcher.abort();
    let _ = engine.send(EngineCommand::Shutdown);
    tokio::time::sleep(Duration::from_millis(60)).await;
    let _ = std::fs::remove_dir_all(&dir);
}

/// WebDAV 曲目在列表查询 `resolve_library_artwork` 时不会触发远端批量拉取，
/// 而在起播阶段通过 `artwork_local::find_and_store_on_playback` 按需提取内嵌封面并入库，
/// 同时 `lyrics_local::find_and_store` 能直接读出内嵌歌词。
#[tokio::test]
async fn webdav_track_skips_list_scroll_embedded_read_and_hydrates_on_playback() {
    let dir = std::env::temp_dir().join(format!(
        "lekis-webdav-playback-hydrate-{}-{}",
        std::process::id(),
        now_ms()
    ));
    let _ = std::fs::remove_dir_all(&dir);
    let remote_root = dir.join("remote");
    std::fs::create_dir_all(&remote_root).unwrap();

    // 构造带合法 JPEG 封面 + 内嵌 LRC 的 FLAC。
    let img = image::RgbImage::from_fn(8, 8, |_, _| image::Rgb([30, 140, 200]));
    let mut jpeg = Vec::new();
    image::DynamicImage::ImageRgb8(img)
        .write_to(
            &mut std::io::Cursor::new(&mut jpeg),
            image::ImageFormat::Jpeg,
        )
        .unwrap();
    let mut pic = Vec::new();
    pic.extend_from_slice(&3u32.to_be_bytes());
    pic.extend_from_slice(&10u32.to_be_bytes());
    pic.extend_from_slice(b"image/jpeg");
    pic.extend_from_slice(&0u32.to_be_bytes());
    pic.extend_from_slice(&8u32.to_be_bytes());
    pic.extend_from_slice(&8u32.to_be_bytes());
    pic.extend_from_slice(&24u32.to_be_bytes());
    pic.extend_from_slice(&0u32.to_be_bytes());
    pic.extend_from_slice(&(jpeg.len() as u32).to_be_bytes());
    pic.extend_from_slice(&jpeg);

    let pair = b"LYRICS=[00:01.00]WebDAV embedded lyric";
    let mut vc = Vec::new();
    vc.extend_from_slice(&0u32.to_le_bytes());
    vc.extend_from_slice(&1u32.to_le_bytes());
    vc.extend_from_slice(&(pair.len() as u32).to_le_bytes());
    vc.extend_from_slice(pair);

    let mut flac = b"fLaC\x00\x00\x00\x22".to_vec();
    let mut si = [0u8; 34];
    si[..4].copy_from_slice(&[0x10, 0, 0x10, 0]);
    si[10..18].copy_from_slice(&[0x0a, 0xc4, 0x42, 0xf0, 0, 0, 0xac, 0x44]);
    flac.extend_from_slice(&si);
    flac.extend_from_slice(&[
        0x06,
        ((pic.len() >> 16) & 0xff) as u8,
        ((pic.len() >> 8) & 0xff) as u8,
        (pic.len() & 0xff) as u8,
    ]);
    flac.extend_from_slice(&pic);
    flac.extend_from_slice(&[
        0x84,
        ((vc.len() >> 16) & 0xff) as u8,
        ((vc.len() >> 8) & 0xff) as u8,
        (vc.len() & 0xff) as u8,
    ]);
    flac.extend_from_slice(&vc);
    std::fs::write(remote_root.join("track.flac"), &flac).unwrap();

    let core = crate::LekisCore::new(
        CoreConfig::for_tests(&dir.join("core")),
        PlatformServices::in_memory(),
    )
    .unwrap();
    let source_id = core
        .services
        .library
        .add_source(SourceConfig {
            id: None,
            kind: SourceKind::WebDav,
            name: "MockDav".into(),
            addresses: vec!["http://127.0.0.1:1/dav".into()],
            root_path: String::new(),
            credential_ref: None,
            options: Default::default(),
            enabled: true,
        })
        .await
        .unwrap();
    let local_vfs: Arc<dyn lekis_vfs::Vfs> =
        Arc::new(lekis_vfs::local::LocalVfs::new(&remote_root).unwrap());
    let epoch = core.services.vfs_epoch(source_id);
    core.services
        .vfs_put_for_epoch(source_id, epoch, local_vfs, true);
    core.services
        .library
        .upsert_scanned(vec![lekis_library::ScannedFile {
            source_id,
            path: "track.flac".into(),
            size: flac.len() as u64,
            mtime_ms: 1,
            tags: lekis_library::ScannedTags {
                title: "WebDAV Song".into(),
                artists: vec!["Artist".into()],
                album: Some("WebDAV Album".into()),
                ..Default::default()
            },
        }])
        .await
        .unwrap();
    let track_id = core
        .list_tracks(TrackQuery {
            sort: TrackSort::Title,
            offset: 0,
            limit: 10,
        })
        .await
        .unwrap()[0]
        .id;

    // 1. 列表滚动调用 `artwork(track_id)` 不对 WebDAV 触发远端内嵌读取。
    assert!(core.artwork(track_id).await.unwrap().is_none());

    // 2. 起播后由 `find_and_store_on_playback` 按需提取并落库。
    assert!(
        crate::artwork_local::find_and_store_on_playback(&core.services, track_id)
            .await
            .unwrap()
    );
    let art = core
        .artwork(track_id)
        .await
        .unwrap()
        .expect("hydrated cover");
    assert_eq!(art.source, "embedded");

    // 3. 播放时歌词解析同样能从 WebDAV 读取内嵌 LRC。
    let lyr = core.lyrics(track_id).await.unwrap().expect("webdav lyrics");
    assert_eq!(lyr.source, "embedded");
    assert_eq!(lyr.format, LyricsFormat::Lrc);
    assert_eq!(lyr.content, "[00:01.00]WebDAV embedded lyric");

    let _ = std::fs::remove_dir_all(&dir);
}

/// 回归测试（Item 4）：`auto_continue_watcher` 在发送条件命令 `AutoContinueQueue` 前调用的
/// `flush_matching_active_stash` 绝不能清空不匹配的在途 `active_stash` 绑定（例如用户刚切换到
/// Stash B 且 `RestoreQueue(B)` 尚未发布快照），同时对真正匹配当前结束快照的 Stash A 仍能
/// 正确回写书签，且在条件命令被引擎拒绝时不会误解绑 Stash A。
#[tokio::test]
async fn auto_continue_flush_preserves_inflight_stash_and_flushes_matching_stash() {
    use lekis_library::{PlaybackStateRow, ScannedFile, ScannedTags};
    use std::time::{Duration, Instant};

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
        std::fs::write(path, buf).unwrap();
    }

    let dir = std::env::temp_dir().join(format!(
        "lekis-auto-continue-stash-guard-{}-{}",
        std::process::id(),
        now_ms()
    ));
    let _ = std::fs::remove_dir_all(&dir);
    let music = dir.join("music");
    std::fs::create_dir_all(&music).unwrap();
    write_silent_wav(&music.join("a.wav"), 24_000);
    write_silent_wav(&music.join("b.wav"), 24_000);
    write_silent_wav(&music.join("c.wav"), 24_000);

    let core = crate::LekisCore::new(
        CoreConfig::for_tests(&dir),
        crate::PlatformServices::in_memory(),
    )
    .unwrap();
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
        .await
        .unwrap();
    core.services
        .library
        .upsert_scanned(vec![
            ScannedFile {
                source_id: src,
                path: "a.wav".into(),
                size: 48_044,
                mtime_ms: 1,
                tags: ScannedTags {
                    title: "A - Stash A".into(),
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
                    title: "B - Stash B".into(),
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
                    title: "C - Roaming".into(),
                    duration_ms: 3_000,
                    ..Default::default()
                },
            },
        ])
        .await
        .unwrap();
    let tracks: Vec<TrackId> = core
        .list_tracks(TrackQuery {
            sort: TrackSort::Title,
            offset: 0,
            limit: 10,
        })
        .await
        .unwrap()
        .into_iter()
        .map(|r| r.id)
        .collect();
    let (track_a, track_b, track_c) = (tracks[0], tracks[1], tracks[2]);

    // Seed Stash A (`[track_a]`, pos 500) and Stash B (`[track_b]`, pos 1200).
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
        .await
        .unwrap();
    assert!(core.restore_playback_state().await.unwrap());
    let stash_a = core
        .stash_current_queue("Stash A".into(), None)
        .await
        .unwrap();

    core.start_new_queue(None).await.unwrap();
    core.services
        .library
        .save_playback_state(PlaybackStateRow {
            queue: vec![track_b],
            current_index: 0,
            position_ms: 1_200,
            shuffle: ShuffleMode::Off,
            repeat: RepeatMode::Off,
            volume: 0.8,
            updated_at: now_ms(),
            active_stash_id: None,
        })
        .await
        .unwrap();
    assert!(core.restore_playback_state().await.unwrap());
    let stash_b = core
        .stash_current_queue("Stash B".into(), None)
        .await
        .unwrap();

    // Switch back to Stash A so the engine snapshot is anchored to Stash A's queue_session_id.
    core.switch_queue_stash(stash_a.summary.id, false, None)
        .await
        .unwrap();
    let snap_a = core.playback_snapshot();
    assert_eq!(core.active_queue_stash_id(), Some(stash_a.summary.id));

    // 1) Simulate user switching to Stash B (`applied = false`, pre-allocated `session_b`)
    //    while `auto_continue_watcher` still holds stale `snap_a` before `RestoreQueue(B)` lands.
    let session_b = core.services.engine.alloc_queue_session_id();
    core.services
        .set_active_stash(Some(stash_b.summary.id), session_b, false);
    core.services.flush_matching_active_stash(&snap_a);
    core.services.drain_pending_stash_flushes().await;

    // Stash B's in-flight binding MUST remain untouched (NOT wiped!), and Stash B's DB row MUST stay `[track_b]`.
    assert_eq!(
        *core.services.active_stash.lock().unwrap(),
        ActiveStashBinding {
            id: Some(stash_b.summary.id),
            queue_session_id: session_b,
            applied: false,
        }
    );
    let b_row = core
        .services
        .library
        .get_queue_stash(stash_b.summary.id)
        .await
        .unwrap()
        .unwrap();
    assert_eq!(b_row.queue, vec![track_b]);
    assert_eq!(b_row.position_ms, 1_200);

    // Once RestoreQueue(B) lands with `session_b`, Stash B auto-promotes and stays active.
    core.services
        .engine
        .send(EngineCommand::RestoreQueue {
            tracks: vec![track_b],
            start: 0,
            shuffle: Some(ShuffleMode::Off),
            repeat: Some(RepeatMode::Off),
            start_paused: true,
            initial_position_ms: Some(1_200),
            preserve_current_if_same: false,
            queue_session_id: Some(session_b),
        })
        .unwrap();
    let deadline = Instant::now() + Duration::from_secs(2);
    while core.playback_snapshot().queue_session_id != session_b && Instant::now() < deadline {
        tokio::time::sleep(Duration::from_millis(10)).await;
    }
    assert_eq!(core.active_queue_stash_id(), Some(stash_b.summary.id));

    // 2) When `binding` DOES match `snap_a`, `flush_matching_active_stash` flushes Stash A's latest
    //    bookmark without prematurely detaching it if a conditional `AutoContinueQueue` is rejected.
    core.switch_queue_stash(stash_a.summary.id, false, None)
        .await
        .unwrap();
    let mut updated_snap_a = core.playback_snapshot();
    updated_snap_a.position_ms = 2_100;
    core.services.flush_matching_active_stash(&updated_snap_a);
    core.services.drain_pending_stash_flushes().await;

    let a_flushed = core
        .services
        .library
        .get_queue_stash(stash_a.summary.id)
        .await
        .unwrap()
        .unwrap();
    assert_eq!(a_flushed.position_ms, 2_100);
    // Stale/rejected AutoContinueQueue leaves Stash A bound!
    core.services
        .engine
        .send(EngineCommand::AutoContinueQueue {
            expected_queue_version: updated_snap_a.queue_version,
            expected_end_seq: 999_999,
            tracks: vec![track_c],
        })
        .unwrap();
    tokio::time::sleep(Duration::from_millis(60)).await;
    assert_eq!(core.active_queue_stash_id(), Some(stash_a.summary.id));

    // 3) Even if Stash A had `applied = false` prior to flush, a matching flush promotes `applied = true`,
    //    so once `AutoContinueQueue` is accepted (bumping `queue_session_id`), Stash A auto-detaches
    //    without ever being overwritten by the roaming tracks.
    core.services.set_active_stash(
        Some(stash_a.summary.id),
        updated_snap_a.queue_session_id,
        false,
    );
    core.services.flush_matching_active_stash(&updated_snap_a);
    core.services.drain_pending_stash_flushes().await;
    assert!(core.services.active_stash.lock().unwrap().applied);

    let mut roaming_snap = updated_snap_a.clone();
    roaming_snap.queue = Arc::from([track_c]);
    roaming_snap.queue_len = 1;
    roaming_snap.track_id = Some(track_c);
    roaming_snap.queue_session_id = core.services.engine.alloc_queue_session_id();
    assert_eq!(core.services.matching_active_stash_id(&roaming_snap), None);
    assert_eq!(
        *core.services.active_stash.lock().unwrap(),
        ActiveStashBinding::default()
    );

    drop(core);
    let _ = std::fs::remove_dir_all(&dir);
}
