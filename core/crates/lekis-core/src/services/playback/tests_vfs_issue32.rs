//! Core integration tests for instance-injected `CoreVfsProvider` lazy opening and
//! Issue #32 (`[Bug]: Playable Unplayable tracks`) during multi-track folder playback.

use crate::{CoreConfig, LekisCore, PlatformServices};
use lekis_library::TrackContext;
use lekis_playback::VfsProvider as _;
use lekis_types::{CoreEvent, PlaybackState, Result, SourceConfig, SourceKind};
use std::path::PathBuf;
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

fn test_root(name: &str) -> PathBuf {
    let dir = std::env::temp_dir().join(format!(
        "lekis-playback-vfs-{name}-{}-{}",
        std::process::id(),
        lekis_types::now_ms()
    ));
    let _ = std::fs::remove_dir_all(&dir);
    std::fs::create_dir_all(&dir).unwrap();
    dir
}

fn write_tiny_wav(path: &std::path::Path) {
    let samples = vec![2_000i16; 8_000]; // 1 s @ 8 kHz mono
    let data_bytes = (samples.len() * 2) as u32;
    let mut wav = Vec::with_capacity(44 + data_bytes as usize);
    wav.extend_from_slice(b"RIFF");
    wav.extend_from_slice(&(36 + data_bytes).to_le_bytes());
    wav.extend_from_slice(b"WAVEfmt ");
    wav.extend_from_slice(&16u32.to_le_bytes());
    wav.extend_from_slice(&1u16.to_le_bytes());
    wav.extend_from_slice(&1u16.to_le_bytes());
    wav.extend_from_slice(&8_000u32.to_le_bytes());
    wav.extend_from_slice(&(8_000u32 * 2).to_le_bytes());
    wav.extend_from_slice(&2u16.to_le_bytes());
    wav.extend_from_slice(&16u16.to_le_bytes());
    wav.extend_from_slice(b"data");
    wav.extend_from_slice(&data_bytes.to_le_bytes());
    for s in samples {
        wav.extend_from_slice(&s.to_le_bytes());
    }
    std::fs::write(path, wav).unwrap();
}

struct EventCollector(Arc<Mutex<Vec<CoreEvent>>>);
impl crate::EventListener for EventCollector {
    fn on_event(&self, event: CoreEvent) {
        if let Ok(mut list) = self.0.lock() {
            list.push(event);
        }
    }
}

/// Verifies that `play_source_files` and `open_decoder` work cleanly via instance-injected
/// `CoreVfsProvider` even when the source was never pre-registered in `Services::vfs` and even
/// after `evict()` clears the cache.
#[tokio::test]
async fn play_source_files_and_decoder_lazily_open_vfs_without_global_registry() -> Result<()> {
    let root = test_root("lazy-direct-play");
    let music = root.join("music");
    std::fs::create_dir_all(&music)?;
    write_tiny_wav(&music.join("01.wav"));

    let core = LekisCore::new(
        CoreConfig::for_tests(&root.join("core")),
        PlatformServices::in_memory(),
    )?;
    // Wait for background startup `list_sources` prewarm to finish so the subsequently seeded
    // DB source cannot be pre-registered before we assert `vfs_get(source_id).is_none()`.
    let _ = core
        .services
        .startup_vfs_ready
        .clone()
        .wait_for(|&ok| ok)
        .await;

    // Seed source directly in SQLite (simulating restart before background `register_vfs` ran).
    let source_id = core
        .services
        .library
        .add_source(SourceConfig {
            id: None,
            kind: SourceKind::Local,
            name: "DirectSource".into(),
            addresses: vec![music.to_string_lossy().into_owned()],
            root_path: String::new(),
            credential_ref: None,
            options: Default::default(),
            enabled: true,
        })
        .await?;
    assert!(core.services.vfs_get(source_id).is_none());

    // Queue synthetic VFS track via `play_source_files` and wait for engine snapshot to reflect it.
    let count = core
        .play_source_files(source_id, vec!["01.wav".into()], 0)
        .await?;
    assert_eq!(count, 1);

    let deadline = Instant::now() + Duration::from_secs(5);
    let mut tid = None;
    while Instant::now() < deadline {
        let snap = core.playback_snapshot();
        if let Some(id) = snap.track_id {
            tid = Some(id);
            if snap.state != PlaybackState::Loading && core.services.vfs_get(source_id).is_some() {
                break;
            }
        }
        tokio::time::sleep(Duration::from_millis(20)).await;
    }
    let tid = tid.expect("queued synthetic track");
    assert_ne!(
        core.playback_snapshot().state,
        PlaybackState::Loading,
        "engine initial load should settle before evicting VFS"
    );

    // Explicitly evict the cached VFS before opening the decoder to prove `open_decoder`
    // lazily re-opens the enabled filesystem source via `CoreVfsProvider`.
    core.services.vfs_provider.evict(source_id);
    assert!(core.services.vfs_get(source_id).is_none());

    let media = core.services.resolver.resolve(tid).await?;
    let handle = tokio::runtime::Handle::current();
    let provider = core.services.vfs_provider.clone();
    let decoded =
        std::thread::spawn(move || lekis_playback::open_decoder(&media, &handle, provider).is_ok())
            .join()
            .unwrap();
    assert!(decoded, "decoder must lazily open VFS via CoreVfsProvider");
    assert!(core.services.vfs_get(source_id).is_some());

    let _ = std::fs::remove_dir_all(&root);
    Ok(())
}

/// Issue #32 core-level regression: "Play with subfolders" (`TrackContext::FolderSubtree`) on an
/// unreachable WebDAV source (network/connection error) must NOT cascade-skip across all folder
/// tracks emitting a storm of `CoreEvent::TrackSkipped` ("Skipped unplayable track") toasts!
#[tokio::test]
async fn folder_subtree_on_unreachable_webdav_does_not_emit_unplayable_track_toast_storm(
) -> Result<()> {
    let root = test_root("issue32-webdav-subtree");
    let core = LekisCore::new(
        CoreConfig::for_tests(&root.join("core")),
        PlatformServices::in_memory(),
    )?;
    let events = Arc::new(Mutex::new(Vec::<CoreEvent>::new()));
    core.services
        .events
        .add(Arc::new(EventCollector(events.clone())));

    // Spin up a local mock WebDAV server that responds immediately with 503 Service Unavailable
    // (avoiding multi-second Windows TCP SYN retry delays on closed ports while exercising the
    // full WebDavVfs -> Resolver -> CoreVfsProvider -> PlaybackEngine error path).
    let listener = tokio::net::TcpListener::bind(("127.0.0.1", 0))
        .await
        .unwrap();
    let port = listener.local_addr().unwrap().port();
    let server_task = tokio::spawn(async move {
        use tokio::io::{AsyncReadExt, AsyncWriteExt};
        while let Ok((mut stream, _)) = listener.accept().await {
            tokio::spawn(async move {
                let mut buf = [0u8; 2048];
                let _ = stream.read(&mut buf).await;
                let _ = stream
                    .write_all(
                        b"HTTP/1.1 503 Service Unavailable\r\nContent-Length: 0\r\nConnection: close\r\n\r\n",
                    )
                    .await;
            });
        }
    });
    let source_id = core
        .add_source(SourceConfig {
            id: None,
            kind: SourceKind::WebDav,
            name: "ReadOnlyWebDav".into(),
            addresses: vec![format!("http://127.0.0.1:{port}/music")],
            root_path: String::new(),
            credential_ref: None,
            options: Default::default(),
            enabled: true,
        })
        .await?;

    // Seed 12 tracks across subfolders ("Album/CD1/01..06.flac", "Album/CD2/07..12.flac").
    let batch: Vec<lekis_library::ScannedFile> = (1..=12u32)
        .map(|i| {
            let disc = if i <= 6 { "CD1" } else { "CD2" };
            lekis_library::ScannedFile {
                source_id,
                path: format!("Album/{disc}/{i:02}.flac"),
                size: 4096,
                mtime_ms: 1,
                tags: lekis_library::ScannedTags {
                    title: format!("WebDAV Song {i}"),
                    artists: vec!["WebDAV Artist".into()],
                    album: Some("WebDAV Album".into()),
                    track_no: Some(i),
                    duration_ms: 180_000,
                    ..Default::default()
                },
            }
        })
        .collect();
    core.services.library.upsert_scanned(batch).await?;

    // Trigger "Play with subfolders".
    let queued = core
        .play_context(
            TrackContext::FolderSubtree {
                source_id,
                path: "Album".into(),
            },
            0,
        )
        .await?;
    assert_eq!(queued, 12);

    // Wait for engine to finish initial attempt + 1 bounded retry and settle in Paused.
    let deadline = Instant::now() + Duration::from_secs(6);
    while Instant::now() < deadline {
        if core.services.engine.last_load_error().is_some()
            && core.playback_snapshot().state == PlaybackState::Paused
        {
            break;
        }
        tokio::time::sleep(Duration::from_millis(25)).await;
    }

    let snap = core.playback_snapshot();
    assert_eq!(snap.state, PlaybackState::Paused);
    assert_eq!(
        snap.queue_index,
        Some(0),
        "queue cursor must stay on Track 1 instead of cascading through subfolders"
    );
    let load_err = core
        .services
        .engine
        .last_load_error()
        .expect("expected single transient load error");
    assert!(load_err.transient);

    // Give event forwarder a moment to flush any pending notifications.
    tokio::time::sleep(Duration::from_millis(80)).await;
    let skipped_events: Vec<_> = events
        .lock()
        .unwrap()
        .iter()
        .filter(|e| matches!(e, CoreEvent::TrackSkipped { .. }))
        .cloned()
        .collect();
    assert!(
        skipped_events.is_empty(),
        "unreachable WebDAV folder must NOT emit TrackSkipped toasts, got: {skipped_events:?}"
    );

    server_task.abort();
    let _ = std::fs::remove_dir_all(&root);
    Ok(())
}
