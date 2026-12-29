#![allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]

//! Regression tests for Playback Engine, Offline Download & Stream Cache fixes
//! (Review Cases #8, #9, #10, #12, #13).

use axum::{
    body::Body,
    http::{header, HeaderValue, StatusCode},
    response::IntoResponse,
    routing::get,
    Json, Router,
};
use lekis_core::{settings, CoreConfig, LekisCore, PlatformServices};
use lekis_library::{Library, RemoteTrackRow, ScannedFile, ScannedTags};
use lekis_types::{
    AudioProps, Codec, OfflineState, PlaybackState, RepeatMode, Result, SourceConfig, SourceId,
    SourceKind, TrackId, TrackQuery, TrackSort,
};
use serde_json::json;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU8, AtomicUsize, Ordering};
use std::sync::Arc;
use tokio::time::{sleep, Duration};

struct Sandbox(PathBuf);

impl Sandbox {
    fn new() -> Self {
        static NEXT: AtomicUsize = AtomicUsize::new(0);
        let id = NEXT.fetch_add(1, Ordering::Relaxed);
        let root = std::env::temp_dir().join(format!(
            "lekis-playback-regression-{}-{}-{id}",
            std::process::id(),
            lekis_types::now_ms()
        ));
        std::fs::create_dir_all(&root).unwrap();
        Self(root)
    }

    fn core(&self, name: &str) -> Result<LekisCore> {
        LekisCore::new(
            CoreConfig::for_tests(&self.0.join(name)),
            PlatformServices::in_memory(),
        )
    }

    async fn local(&self, core: &LekisCore, name: &str) -> Result<(SourceId, PathBuf)> {
        let dir = self.0.join(name);
        std::fs::create_dir_all(&dir)?;
        let id = core
            .add_source(SourceConfig {
                id: None,
                kind: SourceKind::Local,
                name: name.into(),
                addresses: vec![dir.to_string_lossy().into_owned()],
                root_path: dir.to_string_lossy().into_owned(),
                credential_ref: None,
                options: Default::default(),
                enabled: true,
            })
            .await?;
        Ok((id, dir))
    }
}

impl Drop for Sandbox {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.0);
    }
}

fn wav_bytes(sample_rate: u32, channels: u16, frames: usize) -> Vec<u8> {
    let bits = 16u16;
    let block_align = channels * bits / 8;
    let data_len = (frames as u32) * u32::from(block_align);
    let mut buf = Vec::with_capacity(44 + data_len as usize);
    buf.extend_from_slice(b"RIFF");
    buf.extend_from_slice(&(36 + data_len).to_le_bytes());
    buf.extend_from_slice(b"WAVEfmt ");
    buf.extend_from_slice(&16u32.to_le_bytes());
    buf.extend_from_slice(&1u16.to_le_bytes()); // PCM
    buf.extend_from_slice(&channels.to_le_bytes());
    buf.extend_from_slice(&sample_rate.to_le_bytes());
    buf.extend_from_slice(&(sample_rate * u32::from(block_align)).to_le_bytes());
    buf.extend_from_slice(&block_align.to_le_bytes());
    buf.extend_from_slice(&bits.to_le_bytes());
    buf.extend_from_slice(b"data");
    buf.extend_from_slice(&data_len.to_le_bytes());
    buf.resize(44 + data_len as usize, 0);
    buf
}

fn write_wav_file(dir: &Path, name: &str, duration_secs: usize) -> Result<PathBuf> {
    let path = dir.join(name);
    std::fs::write(&path, wav_bytes(8_000, 1, 8_000 * duration_secs))?;
    Ok(path)
}

fn scanned_file(source_id: SourceId, path: &str, title: &str) -> ScannedFile {
    ScannedFile {
        source_id,
        path: path.to_string(),
        size: 5000,
        mtime_ms: 12345,
        tags: ScannedTags {
            title: title.into(),
            artists: vec!["Artist".into()],
            album: Some("Album".into()),
            duration_ms: 180_000,
            audio: Some(AudioProps {
                codec: Codec::Flac,
                sample_rate: 44100,
                bit_depth: Some(16),
                channels: 2,
                bitrate_kbps: Some(900),
            }),
            ..Default::default()
        },
    }
}

async fn rows(core: &LekisCore) -> Result<Vec<lekis_types::TrackRow>> {
    core.list_tracks(TrackQuery {
        sort: TrackSort::Title,
        offset: 0,
        limit: 50,
    })
    .await
}

/// Spawn a mock OpenSubsonic server whose `/rest/stream.view` response mode can be switched
/// dynamically at runtime:
/// - `0`: HTTP 200 `application/json` Subsonic error 40 ("Login required")
/// - `1`: HTTP 200 `application/octet-stream` containing Subsonic error JSON (spoofed generic MIME)
/// - `2`: HTTP 200 `application/octet-stream` containing HTML login page
/// - `3`: HTTP 200 `application/octet-stream` containing XML error payload
/// - `4`: HTTP 200 empty body
/// - `5`: HTTP 200 truncated body (`Content-Length: 4096`, closes after 16 bytes)
/// - `6`: HTTP 200 `application/octet-stream` containing valid WAV audio
async fn setup_mock_subsonic(core: &LekisCore, mode: Arc<AtomicU8>) -> Result<(SourceId, TrackId)> {
    let valid_wav = Arc::new(wav_bytes(8_000, 1, 8_000));
    let wav_for_route = valid_wav.clone();
    let mode_for_route = mode.clone();

    let app = Router::new().route(
        "/rest/stream.view",
        get(move || {
            let m = mode_for_route.load(Ordering::Acquire);
            let wav = wav_for_route.clone();
            async move {
                match m {
                    0 => Json(json!({
                        "subsonic-response": {
                            "status": "failed",
                            "error": { "code": 40, "message": "Login required" }
                        }
                    }))
                    .into_response(),
                    1 => (
                        StatusCode::OK,
                        [(
                            header::CONTENT_TYPE,
                            HeaderValue::from_static("application/octet-stream"),
                        )],
                        r#"{"subsonic-response":{"status":"failed","error":{"code":40,"message":"Login required"}}}"#,
                    )
                        .into_response(),
                    2 => (
                        StatusCode::OK,
                        [(
                            header::CONTENT_TYPE,
                            HeaderValue::from_static("application/octet-stream"),
                        )],
                        "<!DOCTYPE html><html><body>Login Portal</body></html>",
                    )
                        .into_response(),
                    3 => (
                        StatusCode::OK,
                        [(
                            header::CONTENT_TYPE,
                            HeaderValue::from_static("application/octet-stream"),
                        )],
                        r#"<?xml version="1.0" encoding="UTF-8"?><subsonic-response status="failed"/>"#,
                    )
                        .into_response(),
                    4 => (
                        StatusCode::OK,
                        [(
                            header::CONTENT_TYPE,
                            HeaderValue::from_static("audio/wav"),
                        )],
                        Vec::<u8>::new(),
                    )
                        .into_response(),
                    5 => {
                        let stream = futures_util::stream::iter(vec![Ok::<_, std::io::Error>(
                            bytes::Bytes::from_static(&[0x52, 0x49, 0x46, 0x46, 0, 0, 0, 0]),
                        )]);
                        axum::http::Response::builder()
                            .status(StatusCode::OK)
                            .header(header::CONTENT_TYPE, "application/octet-stream")
                            .header(header::CONTENT_LENGTH, "4096")
                            .body(Body::from_stream(stream))
                            .unwrap()
                    }
                    _ => (
                        StatusCode::OK,
                        [(
                            header::CONTENT_TYPE,
                            HeaderValue::from_static("application/octet-stream"),
                        )],
                        (*wav).clone(),
                    )
                        .into_response(),
                }
            }
        }),
    );

    let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await?;
    let addr = listener.local_addr()?;
    tokio::spawn(async move {
        let _ = axum::serve(listener, app).await;
    });

    let src = core
        .add_source(SourceConfig {
            id: None,
            kind: SourceKind::OpenSubsonic,
            name: "MockSubsonic".into(),
            addresses: vec![format!("http://{addr}")],
            root_path: String::new(),
            credential_ref: None,
            options: [("username".into(), "test".into())].into(),
            enabled: true,
        })
        .await?;

    let lib = Library::open(&core.config().data_dir.join("library.sqlite"))?;
    lib.upsert_remote_tracks(
        src,
        vec![RemoteTrackRow {
            external_id: "x".into(),
            title: "Remote Song".into(),
            artists: vec!["Artist".into()],
            album: None,
            external_album_id: None,
            album_artists: vec![],
            disc_no: None,
            track_no: None,
            duration_ms: 1_000,
            mbid_recording: None,
            quality_score: 150,
        }],
    )
    .await?;

    let track_id = rows(core)
        .await?
        .into_iter()
        .find(|r| r.title == "Remote Song")
        .unwrap()
        .id;
    Ok((src, track_id))
}

async fn wait_offline_terminal(core: &LekisCore, track: TrackId) -> OfflineState {
    for _ in 0..200 {
        sleep(Duration::from_millis(20)).await;
        if let Some(row) = core.offline_status(track).await.unwrap() {
            if matches!(row.state, OfflineState::Ready | OfflineState::Failed) {
                return row.state;
            }
        }
    }
    panic!("offline download did not reach terminal state");
}

// ---------------------------------------------------------------------------
// Case #8 (P1): Offline download & stream cache reject HTTP 200 error payloads
// ---------------------------------------------------------------------------

#[tokio::test]
async fn offline_download_rejects_json_and_recovers_on_real_audio() -> Result<()> {
    let sandbox = Sandbox::new();
    let core = sandbox.core("device")?;
    let mode = Arc::new(AtomicU8::new(0));
    let (_, track) = setup_mock_subsonic(&core, mode.clone()).await?;

    // Mode 0..5: JSON, octet-stream JSON/HTML/XML, empty, truncated must all FAIL (never Ready).
    for bad_mode in 0u8..=5 {
        mode.store(bad_mode, Ordering::Release);
        core.download_track(track).await?;
        let state = wait_offline_terminal(&core, track).await;
        assert_eq!(
            state,
            OfflineState::Failed,
            "bad response mode {bad_mode} must fail offline download"
        );
        // Remove record before next attempt so each mode is cleanly retried.
        core.remove_download(track).await?;
    }

    // Mode 6: valid WAV delivered as application/octet-stream succeeds and decodes cleanly.
    mode.store(6, Ordering::Release);
    core.download_track(track).await?;
    let state = wait_offline_terminal(&core, track).await;
    assert_eq!(state, OfflineState::Ready);

    let row = core.offline_status(track).await?.expect("ready row");
    let media = lekis_playback::MediaSource {
        track_id: track,
        location: lekis_playback::MediaLocation::CachedFile {
            path: row.cache_path,
        },
        duration_hint_ms: 1_000,
        gain_db: None,
        range_ms: None,
    };
    let handle = tokio::runtime::Handle::current();
    let decode_res = tokio::task::spawn_blocking(move || {
        lekis_playback::open_decoder(&media, &handle, Arc::new(lekis_playback::NoopVfsProvider))
    })
    .await
    .unwrap();
    assert!(
        decode_res.is_ok(),
        "recovered offline WAV should decode cleanly: {:?}",
        decode_res.err()
    );
    Ok(())
}

#[tokio::test]
async fn automatic_cache_rejects_json_and_recovers_on_real_audio() -> Result<()> {
    let sandbox = Sandbox::new();
    let core = sandbox.core("device")?;
    let mode = Arc::new(AtomicU8::new(0));
    let (_, track) = setup_mock_subsonic(&core, mode.clone()).await?;

    // Play the track while the server returns HTTP 200 error JSON:
    // the background stream cache must NOT record a ready cache entry.
    core.play_tracks(vec![track], 0)?;
    sleep(Duration::from_millis(500)).await;
    let lib = Library::open(&core.config().data_dir.join("library.sqlite"))?;
    assert!(
        lib.stream_cache_get(track).await?.is_none(),
        "stream cache must not be poisoned by HTTP 200 JSON error"
    );

    // Also verify spoofed octet-stream JSON does not poison stream cache.
    mode.store(1, Ordering::Release);
    core.play_tracks(vec![track], 0)?;
    sleep(Duration::from_millis(500)).await;
    assert!(
        lib.stream_cache_get(track).await?.is_none(),
        "stream cache must not be poisoned by octet-stream JSON error"
    );

    // Switch server to real WAV audio (application/octet-stream): stream cache populates and decodes.
    mode.store(6, Ordering::Release);
    core.play_tracks(vec![track], 0)?;
    let mut cached_path = None;
    for _ in 0..100 {
        if let Some(entry) = lib.stream_cache_get(track).await? {
            cached_path = Some(entry.cache_path);
            break;
        }
        sleep(Duration::from_millis(25)).await;
    }
    let cached_path = cached_path.expect("stream cache should populate once real audio is served");
    let media = lekis_playback::MediaSource {
        track_id: track,
        location: lekis_playback::MediaLocation::CachedFile { path: cached_path },
        duration_hint_ms: 1_000,
        gain_db: None,
        range_ms: None,
    };
    let handle = tokio::runtime::Handle::current();
    let decode_res = tokio::task::spawn_blocking(move || {
        lekis_playback::open_decoder(&media, &handle, Arc::new(lekis_playback::NoopVfsProvider))
    })
    .await
    .unwrap();
    assert!(
        decode_res.is_ok(),
        "recovered stream cache file should decode cleanly: {:?}",
        decode_res.err()
    );
    Ok(())
}

// ---------------------------------------------------------------------------
// Case #9 (P1): Clearing queue manually must NOT trigger Auto-Continue
// ---------------------------------------------------------------------------

#[tokio::test]
async fn clearing_queue_stays_stopped_with_auto_continue() -> Result<()> {
    let sandbox = Sandbox::new();
    let core = sandbox.core("device")?;
    let (src, music) = sandbox.local(&core, "music").await?;
    write_wav_file(&music, "a.wav", 8)?;
    let lib = Library::open(&core.config().data_dir.join("library.sqlite"))?;
    let scanner = lekis_scanner::Scanner::new(lib, Arc::new(lekis_scanner::tags::LoftyTagReader));
    let vfs = Arc::new(lekis_vfs::LocalVfs::new(&music)?);
    scanner.scan(src, vfs, Arc::new(|_| {})).await?;

    core.set_setting(settings::AUTO_CONTINUE.into(), "true".into())
        .await?;
    core.set_repeat(RepeatMode::Off)?;
    let track_id = rows(&core).await?[0].id;
    core.play_tracks(vec![track_id], 0)?;

    for _ in 0..150 {
        if core.playback_snapshot().state == PlaybackState::Playing {
            break;
        }
        sleep(Duration::from_millis(20)).await;
    }
    if core.playback_snapshot().state != PlaybackState::Playing {
        // Headless environment without audio hardware: the full headless scenario is covered
        // in `runtime::tests::auto_continue_watcher_headless_respects_clear_pause_natural_and_override`.
        return Ok(());
    }
    sleep(Duration::from_millis(150)).await;
    core.play_tracks(vec![], 0)?;
    sleep(Duration::from_millis(800)).await;
    let snap = core.playback_snapshot();
    assert_eq!(
        snap.queue_len, 0,
        "after clear: state = {:?}, queue = {:?}",
        snap.state, snap.queue
    );
    Ok(())
}

// ---------------------------------------------------------------------------
// Case #13 (P2): Bulk download counts only newly scheduled remote tracks
// ---------------------------------------------------------------------------

#[tokio::test]
async fn bulk_download_counts_only_scheduled_tracks() -> Result<()> {
    let sandbox = Sandbox::new();
    let core = sandbox.core("device")?;
    let (local_src, _) = sandbox.local(&core, "music").await?;
    let lib = Library::open(&core.config().data_dir.join("library.sqlite"))?;
    lib.upsert_scanned(vec![
        scanned_file(local_src, "a.flac", "A"),
        scanned_file(local_src, "b.flac", "B"),
    ])
    .await?;

    // Pure-local selection: 0 scheduled, 0 offline download records.
    let local_ids: Vec<TrackId> = rows(&core).await?.iter().map(|r| r.id).collect();
    assert_eq!(local_ids.len(), 2);
    let scheduled_local = core.download_tracks(local_ids.clone()).await?;
    assert_eq!(scheduled_local, 0);
    assert_eq!(
        scheduled_local as usize,
        core.offline_downloads().await?.len()
    );

    // Mixed selection (2 local + 1 remote): returns exactly 1 newly scheduled track.
    let mode = Arc::new(AtomicU8::new(6));
    let (_, remote_id) = setup_mock_subsonic(&core, mode).await?;
    let mut mixed = local_ids;
    mixed.push(remote_id);
    let scheduled_mixed = core.download_tracks(mixed.clone()).await?;
    assert_eq!(scheduled_mixed, 1);

    // Wait for remote track to finish, then re-running bulk download returns 0 (already ready).
    let state = wait_offline_terminal(&core, remote_id).await;
    assert_eq!(state, OfflineState::Ready);
    let scheduled_again = core.download_tracks(mixed).await?;
    assert_eq!(scheduled_again, 0);
    Ok(())
}
