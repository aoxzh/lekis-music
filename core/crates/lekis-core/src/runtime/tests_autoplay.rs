use super::watchers::*;
use super::*;
use lekis_playback::EngineCommand;
use std::sync::atomic::Ordering;

#[test]
fn should_apply_autoplay_rejects_cleared_ended_or_replaced_queue() {
    let armed = lekis_playback::PlaybackSnapshot {
        state: PlaybackState::Playing,
        repeat: RepeatMode::Off,
        queue_version: 7,
        queue: Arc::from([TrackId(1)]),
        queue_len: 1,
        queue_index: Some(0),
        track_id: Some(TrackId(1)),
        ..Default::default()
    };

    // 正常同版本播放中：允许。
    assert!(should_apply_autoplay(&armed, &armed, true));
    // 关闭开关：拒绝。
    assert!(!should_apply_autoplay(&armed, &armed, false));

    // 用户清空了队列（queue_version 变化且队列为空 + Ended）：必须拒绝，绝不能复活播放。
    let mut cleared = armed.clone();
    cleared.queue_version = 8;
    cleared.queue = Arc::from([]);
    cleared.queue_len = 0;
    cleared.queue_index = None;
    cleared.track_id = None;
    cleared.state = PlaybackState::Ended;
    assert!(!should_apply_autoplay(&armed, &cleared, true));

    // 即使 queue_version 相同，只要已进入 Ended / Idle 或队列已空，也必须拒绝。
    let mut ended_same_ver = armed.clone();
    ended_same_ver.state = PlaybackState::Ended;
    assert!(!should_apply_autoplay(&armed, &ended_same_ver, true));

    let mut idle_same_ver = armed.clone();
    idle_same_ver.state = PlaybackState::Idle;
    assert!(!should_apply_autoplay(&armed, &idle_same_ver, true));

    // 用户换了新队列（queue_version 递增）：必须拒绝，避免旧推荐污染新队列。
    let mut replaced = armed.clone();
    replaced.queue_version = 9;
    replaced.queue = Arc::from([TrackId(99)]);
    replaced.track_id = Some(TrackId(99));
    assert!(!should_apply_autoplay(&armed, &replaced, true));
}

#[tokio::test]
async fn autoplay_watcher_does_not_resurrect_cleared_queue() {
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

    fn write_pcm_wav(path: &std::path::Path, frames: u32) {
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
        "lekis-autoplay-clear-headless-{}-{}",
        std::process::id(),
        now_ms()
    ));
    std::fs::create_dir_all(&dir).unwrap();
    let wav_a = dir.join("a.wav");
    let wav_b = dir.join("b.wav");
    let wav_c = dir.join("c.wav");
    let wav_d = dir.join("d.wav");
    let wav_e = dir.join("e.wav");
    write_pcm_wav(&wav_a, 32_000);
    write_pcm_wav(&wav_b, 32_000);
    write_pcm_wav(&wav_c, 32_000);
    write_pcm_wav(&wav_d, 32_000);
    write_pcm_wav(&wav_e, 32_000);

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
                path: "a.wav".into(),
                size: 64_044,
                mtime_ms: 1,
                tags: ScannedTags {
                    title: "Alpha".into(),
                    artists: vec!["Same Artist".into()],
                    genres: vec!["Jazz".into()],
                    duration_ms: 4_000,
                    ..Default::default()
                },
            },
            ScannedFile {
                source_id: src,
                path: "b.wav".into(),
                size: 64_044,
                mtime_ms: 1,
                tags: ScannedTags {
                    title: "Beta".into(),
                    artists: vec!["Same Artist".into()],
                    genres: vec!["Jazz".into()],
                    duration_ms: 4_000,
                    ..Default::default()
                },
            },
            ScannedFile {
                source_id: src,
                path: "c.wav".into(),
                size: 64_044,
                mtime_ms: 1,
                tags: ScannedTags {
                    title: "Gamma".into(),
                    artists: vec!["Other Artist".into()],
                    genres: vec!["Classical".into()],
                    duration_ms: 4_000,
                    ..Default::default()
                },
            },
            ScannedFile {
                source_id: src,
                path: "d.wav".into(),
                size: 64_044,
                mtime_ms: 1,
                tags: ScannedTags {
                    title: "Delta".into(),
                    artists: vec!["Other Artist".into()],
                    genres: vec!["Classical".into()],
                    duration_ms: 4_000,
                    ..Default::default()
                },
            },
            ScannedFile {
                source_id: src,
                path: "e.wav".into(),
                size: 64_044,
                mtime_ms: 1,
                tags: ScannedTags {
                    title: "Epsilon".into(),
                    artists: vec!["Other Artist".into()],
                    genres: vec!["Classical".into()],
                    duration_ms: 4_000,
                    ..Default::default()
                },
            },
        ])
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
    let a_id = rows.iter().find(|r| r.title == "Alpha").unwrap().id;
    let b_id = rows.iter().find(|r| r.title == "Beta").unwrap().id;
    let c_id = rows.iter().find(|r| r.title == "Gamma").unwrap().id;
    let d_id = rows.iter().find(|r| r.title == "Delta").unwrap().id;
    let e_id = rows.iter().find(|r| r.title == "Epsilon").unwrap().id;

    let (res_tx, mut res_rx) =
        tokio::sync::mpsc::channel::<lekis_playback::engine::ResolveRequest>(16);
    let paths = std::collections::HashMap::from([
        (a_id, wav_a.to_string_lossy().into_owned()),
        (b_id, wav_b.to_string_lossy().into_owned()),
        (c_id, wav_c.to_string_lossy().into_owned()),
        (d_id, wav_d.to_string_lossy().into_owned()),
        (e_id, wav_e.to_string_lossy().into_owned()),
    ]);
    tokio::spawn(async move {
        while let Some((tid, reply)) = res_rx.recv().await {
            let path = paths
                .get(&tid)
                .cloned()
                .unwrap_or_else(|| paths[&b_id].clone());
            let _ = reply.send(Ok(MediaSource {
                track_id: tid,
                location: MediaLocation::CachedFile { path },
                duration_hint_ms: 4_000,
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
    let autoplay_enabled = Arc::new(AtomicBool::new(true));
    let autoplay_notify = Arc::new(tokio::sync::Notify::new());
    let flag = autoplay_enabled.clone();
    let watcher = tokio::spawn(run_autoplay_watcher(
        engine.clone(),
        library.clone(),
        autoplay_notify.clone(),
        move || flag.load(std::sync::atomic::Ordering::Acquire),
    ));

    // 1) 入队 1 首曲目触发 Autoplay 后立刻清空队列（含 `close_session` 竞态窗口与在途旧版本追加）：
    //    队列必须保持为空，绝不能被异步推荐复活。
    for round in 0..3 {
        engine
            .send(EngineCommand::SetQueue {
                tracks: vec![a_id],
                start: 0,
            })
            .unwrap();
        if round > 0 {
            let deadline = Instant::now() + Duration::from_secs(2);
            while engine.snapshot().track_id != Some(a_id) && Instant::now() < deadline {
                tokio::time::sleep(Duration::from_millis(2)).await;
            }
        }
        let ver_before_clear = engine.snapshot().queue_version;
        autoplay_notify.notify_one();
        engine
            .send(EngineCommand::SetQueue {
                tracks: Vec::new(),
                start: 0,
            })
            .unwrap();
        engine
            .send(EngineCommand::AutoplayAppend {
                expected_queue_version: ver_before_clear,
                tracks: vec![b_id],
            })
            .unwrap();
        tokio::time::sleep(Duration::from_millis(180)).await;
        assert_eq!(engine.snapshot().queue_len, 0);
        assert_ne!(engine.snapshot().state, PlaybackState::Playing);
    }

    // 2) 入队 1 首曲目触发 Autoplay 后立刻替换为全新 3 曲队列（remaining == 2，不触发新一轮 Autoplay）：
    //    旧队列的异步推荐绝不能追加污染替换后的新队列。
    engine
        .send(EngineCommand::SetQueue {
            tracks: vec![a_id],
            start: 0,
        })
        .unwrap();
    let deadline = Instant::now() + Duration::from_secs(2);
    while engine.snapshot().track_id != Some(a_id) && Instant::now() < deadline {
        tokio::time::sleep(Duration::from_millis(2)).await;
    }
    let old_ver = engine.snapshot().queue_version;
    autoplay_notify.notify_one();
    engine
        .send(EngineCommand::SetQueue {
            tracks: vec![c_id, d_id, e_id],
            start: 0,
        })
        .unwrap();
    engine
        .send(EngineCommand::AutoplayAppend {
            expected_queue_version: old_ver,
            tracks: vec![b_id],
        })
        .unwrap();
    let deadline = Instant::now() + Duration::from_secs(2);
    while engine.snapshot().track_id != Some(c_id) && Instant::now() < deadline {
        tokio::time::sleep(Duration::from_millis(5)).await;
    }
    tokio::time::sleep(Duration::from_millis(180)).await;
    assert_eq!(engine.snapshot().queue.as_ref(), &[c_id, d_id, e_id]);

    // 3) 正常在队列播放到末尾且未清空时，Autoplay 仍然按预期追加候选曲目 b_id。
    engine
        .send(EngineCommand::SetQueue {
            tracks: vec![a_id],
            start: 0,
        })
        .unwrap();
    let deadline = Instant::now() + Duration::from_secs(3);
    while Instant::now() < deadline {
        if engine.snapshot().queue.contains(&b_id) {
            break;
        }
        tokio::time::sleep(Duration::from_millis(20)).await;
    }
    assert!(engine.snapshot().queue.contains(&b_id));

    watcher.abort();
    let _ = engine.send(EngineCommand::Shutdown);
    tokio::time::sleep(Duration::from_millis(60)).await;
    let _ = std::fs::remove_dir_all(&dir);
}

/// Issue #23：本地音源仅在 `addresses[0]` 配置目录而 `root_path == ""` 时，
/// `start_local_watcher` 必须通过 `effective_local_root()` 成功启动实时目录监听。
#[tokio::test]
async fn start_local_watcher_resolves_root_from_addresses_when_root_path_is_empty() {
    let dir = std::env::temp_dir().join(format!("lekis-watcher-empty-root-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&dir);
    let music = dir.join("music");
    std::fs::create_dir_all(&music).unwrap();
    let core = crate::LekisCore::new(
        crate::CoreConfig::for_tests(&dir),
        crate::PlatformServices::in_memory(),
    )
    .expect("create core");

    let sid = core
        .add_source(SourceConfig {
            id: None,
            kind: SourceKind::Local,
            name: "UI Local".into(),
            addresses: vec![music.to_string_lossy().into_owned()],
            root_path: String::new(),
            credential_ref: None,
            options: Default::default(),
            enabled: true,
        })
        .await
        .expect("add local source");
    assert!(
        core.services.watchers.lock().unwrap().contains_key(&sid),
        "watcher should start when add_source gets empty root_path"
    );

    // 也直接用 root_path == "" 的 SourceConfig 调 register_vfs（覆盖旧库启动恢复路径）。
    // 使用未落库的独立 SourceId，避免与 build_services 后台 list_sources 启动恢复任务竞态。
    let legacy_sid = SourceId(sid.0 + 10_000);
    assert!(!core
        .services
        .watchers
        .lock()
        .unwrap()
        .contains_key(&legacy_sid));
    let legacy_cfg = SourceConfig {
        id: Some(legacy_sid),
        kind: SourceKind::Local,
        name: "UI Local".into(),
        addresses: vec![music.to_string_lossy().into_owned()],
        root_path: String::new(),
        credential_ref: None,
        options: Default::default(),
        enabled: true,
    };
    let services = core.services.clone();
    core.run(async move {
        services.register_vfs(&legacy_cfg);
        Ok(())
    })
    .await
    .expect("register_vfs");
    assert!(
        core.services
            .watchers
            .lock()
            .unwrap()
            .contains_key(&legacy_sid),
        "watcher must also start for legacy SourceConfig with empty root_path"
    );
    core.services.forget_source(legacy_sid);
    assert!(!core
        .services
        .watchers
        .lock()
        .unwrap()
        .contains_key(&legacy_sid));

    drop(core);
    let _ = std::fs::remove_dir_all(&dir);
}

#[tokio::test]
async fn build_services_wires_platform_credentials_into_plugin_manager() {
    let dir =
        std::env::temp_dir().join(format!("lekis-runtime-plugin-creds-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&dir);
    let pkg = dir.join("pkg");
    std::fs::create_dir_all(&pkg).unwrap();
    std::fs::write(
        pkg.join("index.js"),
        "export function lyrics() { return null; }\n",
    )
    .unwrap();
    std::fs::write(
        pkg.join("plugin.json"),
        serde_json::json!({
            "id": "dev.lekis.runtime.credtest",
            "name": "Runtime Cred Test",
            "version": "1.0.0",
            "apiVersion": "1.0",
            "minAppVersion": "0.1.0",
            "runtime": "js",
            "entry": "index.js",
            "kinds": ["lyrics"],
            "permissions": {},
            "settings": [
                { "key": "apiKey", "label": "API Key", "type": "password" }
            ]
        })
        .to_string(),
    )
    .unwrap();

    let platform = crate::PlatformServices::in_memory();
    let creds = platform.credentials.clone();
    let core =
        crate::LekisCore::new(crate::CoreConfig::for_tests(&dir), platform).expect("create core");
    let plugins = core.services.plugins.clone();
    let library = core.services.library.clone();
    core.run(async move {
        plugins.install(&pkg).await?;
        plugins
            .set_setting("dev.lekis.runtime.credtest", "apiKey", "top-secret")
            .await?;
        Ok(())
    })
    .await
    .expect("install and set plugin password");

    let kv_key = "plugin.setting.dev.lekis.runtime.credtest.apiKey";
    assert_eq!(
        crate::CredentialStore::get(creds.as_ref(), kv_key).as_deref(),
        Some("\"top-secret\"")
    );
    assert_eq!(library.get_setting(kv_key).await.unwrap(), None);

    drop(core);
    let _ = std::fs::remove_dir_all(&dir);
}

/// Issue #28 回归测试：`ScanGuard` 在意外提前 drop（如任务 panic/abort）时必须自动释放
/// `scan_cancels` 并补发终态 `ScanFailed(Internal)`；若已被新扫描取代则静默退出，绝不误伤新扫描。
#[test]
fn scan_guard_raii_cleans_up_on_unexpected_drop_and_ignores_superseded_scan() {
    use crate::events::EventListener;
    use std::sync::Mutex;

    struct Rec(Mutex<Vec<CoreEvent>>);
    impl EventListener for Rec {
        fn on_event(&self, event: CoreEvent) {
            self.0.lock().unwrap().push(event);
        }
    }

    let cancels: ScanCancelMap = Arc::new(Mutex::new(std::collections::HashMap::new()));
    let bus = EventBus::default();
    let rec = Arc::new(Rec(Mutex::new(Vec::new())));
    bus.add(rec.clone());
    let sid = SourceId(42);

    // 1) 未显式调用 finish() 即 drop -> 必须释放槽位并补发 ScanFailed(Internal)
    {
        let _guard = ScanGuard::register_replacing(cancels.clone(), bus.clone(), sid);
        assert!(cancels.lock().unwrap().contains_key(&sid));
    }
    assert!(!cancels.lock().unwrap().contains_key(&sid));
    {
        let evs = rec.0.lock().unwrap();
        assert_eq!(evs.len(), 1);
        assert!(matches!(
            evs[0],
            CoreEvent::ScanFailed {
                source_id,
                code: ErrorCode::Internal,
                ..
            } if source_id == sid
        ));
    }
    rec.0.lock().unwrap().clear();

    // 2) 新扫描取代旧扫描：旧句柄立刻被置取消；旧 guard drop/cancel_finished 不得清除新槽位或发出终态事件。
    let mut old_guard = ScanGuard::register_replacing(cancels.clone(), bus.clone(), sid);
    let mut new_guard = ScanGuard::register_replacing(cancels.clone(), bus.clone(), sid);
    assert!(old_guard.is_cancelled());
    assert!(!new_guard.is_cancelled());

    old_guard.cancel_finished("superseded".into(), true);
    drop(old_guard);
    assert!(
        cancels.lock().unwrap().contains_key(&sid),
        "dropping superseded guard must not remove newer scan registration"
    );
    assert!(
        rec.0.lock().unwrap().is_empty(),
        "superseded scan must not emit terminal events that clobber the active scan"
    );

    new_guard.finish(3, 1, 0);
    drop(new_guard);
    assert!(!cancels.lock().unwrap().contains_key(&sid));
    let evs = rec.0.lock().unwrap();
    assert_eq!(evs.len(), 1);
    assert!(matches!(
        evs[0],
        CoreEvent::ScanFinished {
            source_id,
            added: 3,
            updated: 1,
            removed: 0,
        } if source_id == sid
    ));
}
