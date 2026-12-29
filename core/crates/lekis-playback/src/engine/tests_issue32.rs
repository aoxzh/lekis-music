//! Regression tests for Issue #32 (`[Bug]: Playable Unplayable tracks`) and
//! instance-injected [`VfsProvider`] isolation.

use super::loader::is_transient_load_error;
use super::*;
use crate::decode::PcmFormat;
use crate::test_support::{temp_dir, write_wav, NullOutputFactory};
use crate::vfs_provider::MapVfsProvider;
use crate::MediaLocation;
use async_trait::async_trait;
use bytes::Bytes;
use lekis_types::{ErrorCode, LekisError, PlaybackState, Result, SourceId, SourceKind, TrackId};
use lekis_vfs::{DirEntry, EntryKind, FileMeta, LocalVfs, Vfs, VfsCapabilities, VfsPath};
use std::ops::Range;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::Arc;
use std::time::{Duration, Instant};
use tokio::sync::mpsc;

/// Mock remote/WebDAV VFS that fails the first `fail_count` `stat` or `read_range` calls
/// with a configurable [`ErrorCode`] (simulating WebDAV Digest auth / concurrency / timeout hiccups),
/// then serves real WAV bytes from an underlying `LocalVfs`.
struct FlakyWebDavVfs {
    inner: LocalVfs,
    fail_stat_limit: usize,
    fail_read_limit: usize,
    fail_code: ErrorCode,
    stat_calls: AtomicUsize,
    read_calls: AtomicUsize,
}

impl FlakyWebDavVfs {
    fn new(
        inner: LocalVfs,
        fail_stat_count: usize,
        fail_read_count: usize,
        fail_code: ErrorCode,
    ) -> Self {
        Self {
            inner,
            fail_stat_limit: fail_stat_count,
            fail_read_limit: fail_read_count,
            fail_code,
            stat_calls: AtomicUsize::new(0),
            read_calls: AtomicUsize::new(0),
        }
    }
}

#[async_trait]
impl Vfs for FlakyWebDavVfs {
    fn kind(&self) -> SourceKind {
        SourceKind::WebDav
    }

    fn capabilities(&self) -> VfsCapabilities {
        VfsCapabilities {
            writable: false,
            watch: false,
            reliable_dir_mtime: false,
            suggested_concurrency: 2,
        }
    }

    async fn list_dir(&self, dir: &VfsPath) -> Result<Vec<DirEntry>> {
        self.inner.list_dir(dir).await
    }

    async fn stat(&self, path: &VfsPath) -> Result<FileMeta> {
        let attempt = self.stat_calls.fetch_add(1, Ordering::SeqCst);
        if attempt < self.fail_stat_limit {
            return Err(LekisError::new(
                self.fail_code,
                format!("simulated transient webdav stat error on {path}"),
            ));
        }
        self.inner.stat(path).await
    }

    async fn read_range(&self, path: &VfsPath, range: Range<u64>) -> Result<Bytes> {
        let attempt = self.read_calls.fetch_add(1, Ordering::SeqCst);
        if attempt < self.fail_read_limit {
            return Err(LekisError::new(
                self.fail_code,
                format!("simulated transient webdav read_range error on {path}"),
            ));
        }
        self.inner.read_range(path, range).await
    }

    async fn write_atomic(&self, _path: &VfsPath, _data: Bytes) -> Result<()> {
        Err(LekisError::new(
            ErrorCode::PermissionDenied,
            "read-only webdav",
        ))
    }

    async fn create_dir_all(&self, _dir: &VfsPath) -> Result<()> {
        Err(LekisError::new(
            ErrorCode::PermissionDenied,
            "read-only webdav",
        ))
    }
}

fn spawn_vfs_folder_resolver(
    source_id: SourceId,
    files: Vec<String>,
) -> mpsc::Sender<ResolveRequest> {
    let (tx, mut rx) = mpsc::channel::<ResolveRequest>(32);
    tokio::spawn(async move {
        while let Some((track_id, reply)) = rx.recv().await {
            let idx = (track_id.0.saturating_sub(1)) as usize;
            if let Some(path) = files.get(idx) {
                let _ = reply.send(Ok(MediaSource {
                    track_id,
                    location: MediaLocation::Vfs {
                        source_id,
                        path: path.clone(),
                    },
                    duration_hint_ms: 500,
                    gain_db: None,
                    range_ms: None,
                }));
            } else {
                let _ = reply.send(Err(LekisError::not_found("unknown track")));
            }
        }
    });
    tx
}

#[test]
fn transient_error_classifier_separates_transport_from_corrupt_tracks() {
    let vfs_loc = MediaLocation::Vfs {
        source_id: SourceId(1),
        path: "album/01.wav".into(),
    };
    let local_loc = MediaLocation::CachedFile {
        path: "C:/music/01.wav".into(),
    };
    for code in [
        ErrorCode::Network,
        ErrorCode::RateLimited,
        ErrorCode::Auth,
        ErrorCode::Cancelled,
        ErrorCode::NotImplemented,
        ErrorCode::Database,
    ] {
        assert!(is_transient_load_error(
            &LekisError::new(code, "transient"),
            Some(&vfs_loc)
        ));
    }
    assert!(is_transient_load_error(
        &LekisError::new(ErrorCode::Io, "connection reset"),
        Some(&vfs_loc)
    ));
    assert!(!is_transient_load_error(
        &LekisError::new(ErrorCode::Io, "missing local file"),
        Some(&local_loc)
    ));
    for code in [
        ErrorCode::NotFound,
        ErrorCode::Decode,
        ErrorCode::Unsupported,
        ErrorCode::InvalidArgument,
        ErrorCode::PermissionDenied,
    ] {
        assert!(!is_transient_load_error(
            &LekisError::new(code, "per-track permanent"),
            Some(&vfs_loc)
        ));
    }
}

/// Issue #32 regression: a single transient WebDAV VFS `read_range` hiccup during multi-track
/// folder startup ("Play with subfolders") must retry once and play Track 1 with ZERO false
/// "unplayable track" skip notices.
#[tokio::test]
async fn transient_webdav_read_hiccup_retries_once_without_skip_cascade() {
    let dir = temp_dir("issue32-transient-recover");
    let mut files = Vec::new();
    for i in 1..=12 {
        let name = format!("track_{i:02}.wav");
        write_wav(&dir, &name, 8_000, 1, 8_000, 6_000);
        files.push(name);
    }

    let source_id = SourceId(1);
    let flaky = Arc::new(FlakyWebDavVfs::new(
        LocalVfs::new(&dir).unwrap(),
        0,
        1, // Fail the very first read_range during symphonia::probe with RateLimited (HTTP 429)
        ErrorCode::RateLimited,
    ));
    let provider = Arc::new(MapVfsProvider::new());
    provider.insert(source_id, flaky.clone());

    let resolve_tx = spawn_vfs_folder_resolver(source_id, files);
    let factory = Arc::new(NullOutputFactory::new(PcmFormat {
        sample_rate: 8_000,
        channels: 1,
    }));
    let engine = PlaybackEngine::spawn_with_test_output_and_vfs(resolve_tx, factory, provider);
    let mut skips = engine.subscribe_skips();

    let tracks: Vec<TrackId> = (1..=12).map(TrackId).collect();
    engine
        .send(EngineCommand::SetQueue { tracks, start: 0 })
        .unwrap();

    let deadline = Instant::now() + Duration::from_secs(5);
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
    assert!(
        skips.try_recv().is_err(),
        "transient WebDAV hiccup must NOT emit any SkippedTrackNotice"
    );
    assert!(engine.last_load_error().is_none());

    let _ = engine.send(EngineCommand::Shutdown);
    tokio::time::sleep(Duration::from_millis(60)).await;
    let _ = std::fs::remove_dir_all(&dir);
}

/// Issue #32 regression: when the WebDAV source is persistently unreachable/timed out during
/// "Play with subfolders" startup, the engine retries Track 1 once, records ONE transient load
/// error, and pauses on Track 1 without cascade-skipping tracks 2..12 or spamming skip toasts.
#[tokio::test]
async fn persistent_webdav_timeout_pauses_once_without_cascade_skipping_folder() {
    let dir = temp_dir("issue32-persistent-timeout");
    let mut files = Vec::new();
    for i in 1..=12 {
        let name = format!("track_{i:02}.wav");
        write_wav(&dir, &name, 8_000, 1, 4_000, 6_000);
        files.push(name);
    }

    let source_id = SourceId(1);
    let flaky = Arc::new(FlakyWebDavVfs::new(
        LocalVfs::new(&dir).unwrap(),
        99, // Persistent WebDAV timeout/network error on stat
        0,
        ErrorCode::Network,
    ));
    let provider = Arc::new(MapVfsProvider::new());
    provider.insert(source_id, flaky.clone());

    let resolve_tx = spawn_vfs_folder_resolver(source_id, files);
    let factory = Arc::new(NullOutputFactory::new(PcmFormat {
        sample_rate: 8_000,
        channels: 1,
    }));
    let engine = PlaybackEngine::spawn_with_test_output_and_vfs(resolve_tx, factory, provider);
    let mut skips = engine.subscribe_skips();
    let mut load_errors = engine.subscribe_load_errors();

    let tracks: Vec<TrackId> = (1..=12).map(TrackId).collect();
    engine
        .send(EngineCommand::SetQueue { tracks, start: 0 })
        .unwrap();

    let deadline = Instant::now() + Duration::from_secs(5);
    while Instant::now() < deadline {
        if engine.last_load_error().is_some() && engine.snapshot().state == PlaybackState::Paused {
            break;
        }
        tokio::time::sleep(Duration::from_millis(20)).await;
    }

    let snap = engine.snapshot();
    assert_eq!(snap.state, PlaybackState::Paused);
    assert_eq!(snap.track_id, Some(TrackId(1)));
    assert_eq!(snap.queue_index, Some(0));
    assert_eq!(
        flaky.stat_calls.load(Ordering::SeqCst),
        2,
        "must only attempt initial load + 1 retry on Track 1, never cascade to tracks 2..12"
    );
    assert!(
        skips.try_recv().is_err(),
        "persistent source outage must NOT emit SkippedTrackNotice toasts"
    );
    let err = load_errors
        .try_recv()
        .expect("expected single LoadErrorNotice");
    assert_eq!(err.track_id, TrackId(1));
    assert_eq!(err.code, ErrorCode::Network);
    assert!(err.transient);
    assert!(
        load_errors.try_recv().is_err(),
        "must surface exactly ONE load error"
    );

    let _ = engine.send(EngineCommand::Shutdown);
    tokio::time::sleep(Duration::from_millis(60)).await;
    let _ = std::fs::remove_dir_all(&dir);
}

/// Issue #32 mixed scenario: Track 1 is genuinely corrupt (`Decode`), while Track 2 hits a
/// one-time transient VFS error and is actually playable. Track 1 must be skipped cleanly,
/// and Track 2 must recover on retry and play without being falsely skipped.
#[tokio::test]
async fn corrupt_track_skips_while_next_playable_track_recovers_from_transient_vfs_error() {
    let dir = temp_dir("issue32-mixed-corrupt-and-transient");
    std::fs::create_dir_all(&dir).unwrap();
    std::fs::write(dir.join("01_corrupt.wav"), b"not-a-valid-audio-header").unwrap();
    write_wav(&dir, "02_good.wav", 8_000, 1, 8_000, 5_000);
    write_wav(&dir, "03_good.wav", 8_000, 1, 8_000, 5_000);

    let source_id = SourceId(1);
    let inner = LocalVfs::new(&dir).unwrap();
    // Fail only the first read_range for 02_good.wav, let 01_corrupt.wav fail genuinely as Decode.
    struct Track2FlakyVfs {
        inner: LocalVfs,
        failed_track2_once: AtomicUsize,
    }
    #[async_trait]
    impl Vfs for Track2FlakyVfs {
        fn kind(&self) -> SourceKind {
            SourceKind::WebDav
        }
        fn capabilities(&self) -> VfsCapabilities {
            VfsCapabilities {
                writable: false,
                watch: false,
                reliable_dir_mtime: false,
                suggested_concurrency: 2,
            }
        }
        async fn list_dir(&self, dir: &VfsPath) -> Result<Vec<DirEntry>> {
            self.inner.list_dir(dir).await
        }
        async fn stat(&self, path: &VfsPath) -> Result<FileMeta> {
            self.inner.stat(path).await
        }
        async fn read_range(&self, path: &VfsPath, range: Range<u64>) -> Result<Bytes> {
            if path.as_str() == "02_good.wav"
                && self.failed_track2_once.fetch_add(1, Ordering::SeqCst) == 0
            {
                return Err(LekisError::new(
                    ErrorCode::Network,
                    "transient webdav socket reset",
                ));
            }
            self.inner.read_range(path, range).await
        }
        async fn write_atomic(&self, _path: &VfsPath, _data: Bytes) -> Result<()> {
            Err(LekisError::new(ErrorCode::PermissionDenied, "read-only"))
        }
        async fn create_dir_all(&self, _dir: &VfsPath) -> Result<()> {
            Err(LekisError::new(ErrorCode::PermissionDenied, "read-only"))
        }
    }

    let provider = Arc::new(MapVfsProvider::new());
    provider.insert(
        source_id,
        Arc::new(Track2FlakyVfs {
            inner,
            failed_track2_once: AtomicUsize::new(0),
        }),
    );

    let resolve_tx = spawn_vfs_folder_resolver(
        source_id,
        vec![
            "01_corrupt.wav".into(),
            "02_good.wav".into(),
            "03_good.wav".into(),
        ],
    );
    let factory = Arc::new(NullOutputFactory::new(PcmFormat {
        sample_rate: 8_000,
        channels: 1,
    }));
    let engine = PlaybackEngine::spawn_with_test_output_and_vfs(resolve_tx, factory, provider);
    let mut skips = engine.subscribe_skips();

    engine
        .send(EngineCommand::SetQueue {
            tracks: vec![TrackId(1), TrackId(2), TrackId(3)],
            start: 0,
        })
        .unwrap();

    let deadline = Instant::now() + Duration::from_secs(5);
    while Instant::now() < deadline {
        let snap = engine.snapshot();
        if snap.track_id == Some(TrackId(2)) && snap.state == PlaybackState::Playing {
            break;
        }
        tokio::time::sleep(Duration::from_millis(20)).await;
    }

    let snap = engine.snapshot();
    assert_eq!(snap.track_id, Some(TrackId(2)));
    assert_eq!(snap.state, PlaybackState::Playing);
    let skip = skips
        .try_recv()
        .expect("corrupt Track 1 should emit SkippedTrackNotice");
    assert_eq!(skip.track_id, TrackId(1));
    assert!(
        skips.try_recv().is_err(),
        "playable Track 2 must NOT be skipped after transient VFS hiccup"
    );

    let _ = engine.send(EngineCommand::Shutdown);
    tokio::time::sleep(Duration::from_millis(60)).await;
    let _ = std::fs::remove_dir_all(&dir);
}

/// Verifies instance-injected `VfsProvider` isolation: two engines both using `SourceId(1)`
/// resolve completely independent VFS roots concurrently with zero global state collisions.
#[tokio::test]
async fn parallel_engines_isolate_same_source_id_via_injected_vfs_provider() {
    let dir_a = temp_dir("vfs-iso-a");
    let dir_b = temp_dir("vfs-iso-b");
    write_wav(&dir_a, "only_in_a.wav", 8_000, 1, 8_000, 4_000);
    write_wav(&dir_b, "only_in_b.wav", 8_000, 1, 8_000, -4_000);

    let shared_id = SourceId(1);
    let prov_a = Arc::new(MapVfsProvider::new());
    prov_a.insert(shared_id, Arc::new(LocalVfs::new(&dir_a).unwrap()));
    let prov_b = Arc::new(MapVfsProvider::new());
    prov_b.insert(shared_id, Arc::new(LocalVfs::new(&dir_b).unwrap()));

    let engine_a = PlaybackEngine::spawn_with_test_output_and_vfs(
        spawn_vfs_folder_resolver(shared_id, vec!["only_in_a.wav".into()]),
        Arc::new(NullOutputFactory::new(PcmFormat {
            sample_rate: 8_000,
            channels: 1,
        })),
        prov_a,
    );
    let engine_b = PlaybackEngine::spawn_with_test_output_and_vfs(
        spawn_vfs_folder_resolver(shared_id, vec!["only_in_b.wav".into()]),
        Arc::new(NullOutputFactory::new(PcmFormat {
            sample_rate: 8_000,
            channels: 1,
        })),
        prov_b,
    );

    engine_a
        .send(EngineCommand::SetQueue {
            tracks: vec![TrackId(1)],
            start: 0,
        })
        .unwrap();
    engine_b
        .send(EngineCommand::SetQueue {
            tracks: vec![TrackId(1)],
            start: 0,
        })
        .unwrap();

    let deadline = Instant::now() + Duration::from_secs(5);
    while Instant::now() < deadline {
        if engine_a.snapshot().state == PlaybackState::Playing
            && engine_b.snapshot().state == PlaybackState::Playing
        {
            break;
        }
        tokio::time::sleep(Duration::from_millis(20)).await;
    }

    assert_eq!(engine_a.snapshot().state, PlaybackState::Playing);
    assert_eq!(engine_b.snapshot().state, PlaybackState::Playing);
    let _ = EntryKind::File; // keep import warning-free

    let _ = engine_a.send(EngineCommand::Shutdown);
    let _ = engine_b.send(EngineCommand::Shutdown);
    tokio::time::sleep(Duration::from_millis(60)).await;
    let _ = std::fs::remove_dir_all(&dir_a);
    let _ = std::fs::remove_dir_all(&dir_b);
}

#[tokio::test]
async fn dsd_decoder_preserves_transient_io_error_code() {
    struct FailingReader {
        code: ErrorCode,
    }
    impl std::io::Read for FailingReader {
        fn read(&mut self, _buf: &mut [u8]) -> std::io::Result<usize> {
            Err(std::io::Error::other(LekisError::new(
                self.code,
                "transient nas hiccup",
            )))
        }
    }
    impl std::io::Seek for FailingReader {
        fn seek(&mut self, _pos: std::io::SeekFrom) -> std::io::Result<u64> {
            Err(std::io::Error::other(LekisError::new(
                self.code,
                "transient nas seek hiccup",
            )))
        }
    }

    let err = match crate::decode::DsdAudioDecoder::open(FailingReader {
        code: ErrorCode::Network,
    }) {
        Ok(_) => panic!("expected transient network error"),
        Err(err) => err,
    };
    assert_eq!(err.code, ErrorCode::Network);
}

#[tokio::test]
async fn pending_output_target_overlays_snapshot_synchronously() {
    let dir = temp_dir("pending-output-target");
    let source_id = SourceId(1);
    let provider = Arc::new(MapVfsProvider::new());
    let resolve_tx = spawn_vfs_folder_resolver(source_id, Vec::new());
    let factory = Arc::new(NullOutputFactory::new(PcmFormat {
        sample_rate: 44_100,
        channels: 2,
    }));
    let engine = PlaybackEngine::spawn_with_test_output_and_vfs(resolve_tx, factory, provider);

    engine
        .send(EngineCommand::SetOutputDevice(Some("dac-1".into())))
        .unwrap();
    engine
        .send(EngineCommand::SetOutputMode(
            crate::output::OutputMode::Exclusive,
        ))
        .unwrap();

    // Immediately after send (before engine task processes inbox), snapshot reflects targets.
    let snap = engine.snapshot();
    assert_eq!(snap.output_device.as_deref(), Some("dac-1"));
    assert_eq!(snap.output_mode, crate::output::OutputMode::Exclusive);

    let _ = engine.send(EngineCommand::Shutdown);
    tokio::time::sleep(Duration::from_millis(60)).await;
    let _ = std::fs::remove_dir_all(&dir);
}
