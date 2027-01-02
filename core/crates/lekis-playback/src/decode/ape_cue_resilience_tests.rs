#![allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]

//! Regression tests for Issue #40 (`ape+cue: a track doesn't play completely`).
//!
//! Verifies that intermittent LAN/WebDAV network errors mid-track on APE+CUE albums:
//! 1. Do not advance `ApeAudioDecoder::next_frame` on failure so retrying decodes the
//!    exact same frame bit-identically with zero lost frames;
//! 2. Transparently recover in `VfsMediaSource` + `decode_shared` during full end-to-end
//!    `PlaybackEngine` multi-track APE+CUE playback without cutting off or skipping tracks;
//! 3. Even when a prolonged outage exhausts all in-stream retries while the next CUE track
//!    is already gapless-prepared, the engine does NOT silently jump to the next track —
//!    it reopens the same track at its current position and completes the album cleanly.

use super::ape_cue_tests::{build_synthetic_ape, tone_samples};
use super::ape_decoder::ApeAudioDecoder;
use super::{Decoder, PcmFormat};
use crate::engine::{EngineCommand, PlaybackEngine, ResolveRequest};
use crate::test_support::NullOutputFactory;
use crate::vfs_provider::MapVfsProvider;
use crate::{MediaLocation, MediaSource};
use bytes::Bytes;
use lekis_types::{ErrorCode, LekisError, PlaybackState, Result, SourceId, SourceKind, TrackId};
use lekis_vfs::{DirEntry, EntryKind, FileMeta, Vfs, VfsCapabilities, VfsPath};
use std::future::Future;
use std::io::{self, Cursor, Read, Seek, SeekFrom};
use std::ops::Range;
use std::pin::Pin;
use std::sync::atomic::{AtomicBool, AtomicUsize, Ordering};
use std::sync::Arc;
use std::time::{Duration, Instant};
use tokio::sync::mpsc;

/// Retrying `ApeAudioDecoder::decode_next` after a transient I/O error on frame 1 must
/// decode frame 1 bit-identically without skipping ahead to frame 2.
#[test]
fn ape_decoder_retries_same_frame_after_transient_io_error() {
    struct FailOnceAtOffset {
        inner: Cursor<Vec<u8>>,
        fail_at: u64,
        failed_once: bool,
    }

    impl Read for FailOnceAtOffset {
        fn read(&mut self, buf: &mut [u8]) -> io::Result<usize> {
            if !self.failed_once && self.inner.position() >= self.fail_at {
                self.failed_once = true;
                return Err(io::Error::new(
                    io::ErrorKind::ConnectionReset,
                    "simulated transient reset",
                ));
            }
            self.inner.read(buf)
        }
    }

    impl Seek for FailOnceAtOffset {
        fn seek(&mut self, pos: SeekFrom) -> io::Result<u64> {
            self.inner.seek(pos)
        }
    }

    let f0 = tone_samples(4_000, 6_000.0, 12.0);
    let f1 = tone_samples(4_000, 11_000.0, 22.0);
    let f2 = tone_samples(4_000, 15_000.0, 32.0);
    let (ape_bytes, expected_i16) =
        build_synthetic_ape(8_000, 4_000, &[(&f0, 8_000), (&f1, 8_000), (&f2, 8_000)]);
    let expected_f32: Vec<f32> = expected_i16
        .iter()
        .map(|&s| f32::from(s) / 32_768.0)
        .collect();

    let reader = FailOnceAtOffset {
        inner: Cursor::new(ape_bytes),
        fail_at: 8_200, // inside frame 1
        failed_once: false,
    };
    let mut dec = ApeAudioDecoder::open(reader).expect("open ape");
    let mut decoded = Vec::new();
    let mut saw_network_err = false;
    loop {
        match dec.decode_next(&mut decoded) {
            Ok(true) => {}
            Ok(false) => break,
            Err(e) if e.code == ErrorCode::Network && !saw_network_err => {
                saw_network_err = true;
            }
            Err(e) => panic!("unexpected error: {e}"),
        }
    }
    assert!(saw_network_err, "expected injected transient Network error");
    assert_eq!(
        decoded, expected_f32,
        "retrying after transient frame error must not drop or skip frame 1"
    );
}

/// Fault-injecting read-only WebDAV-like VFS that fails a specific chunk offset for a
/// configured number of reads before succeeding (simulating either a brief LAN hiccup
/// or a prolonged mid-track Wi-Fi drop).
struct FaultyWebDavVfs {
    data: Vec<u8>,
    fail_chunk_start: u64,
    remaining_failures: AtomicUsize,
    injected_failures: AtomicUsize,
    /// When set, only start injecting faults after the first chunk of the track has
    /// already been read (ensuring Track 1 is mid-playback and Track 2 is gapless-prepared).
    armed: AtomicBool,
}

impl Vfs for FaultyWebDavVfs {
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

    fn list_dir<'life0, 'life1, 'async_trait>(
        &'life0 self,
        _dir: &'life1 VfsPath,
    ) -> Pin<Box<dyn Future<Output = Result<Vec<DirEntry>>> + Send + 'async_trait>>
    where
        'life0: 'async_trait,
        'life1: 'async_trait,
        Self: 'async_trait,
    {
        Box::pin(async { Ok(Vec::new()) })
    }

    fn stat<'life0, 'life1, 'async_trait>(
        &'life0 self,
        _path: &'life1 VfsPath,
    ) -> Pin<Box<dyn Future<Output = Result<FileMeta>> + Send + 'async_trait>>
    where
        'life0: 'async_trait,
        'life1: 'async_trait,
        Self: 'async_trait,
    {
        let size = self.data.len() as u64;
        Box::pin(async move {
            Ok(FileMeta {
                kind: EntryKind::File,
                size,
                mtime_ms: 0,
            })
        })
    }

    fn read_range<'life0, 'life1, 'async_trait>(
        &'life0 self,
        _path: &'life1 VfsPath,
        range: Range<u64>,
    ) -> Pin<Box<dyn Future<Output = Result<Bytes>> + Send + 'async_trait>>
    where
        'life0: 'async_trait,
        'life1: 'async_trait,
        Self: 'async_trait,
    {
        if range.start == 0 {
            self.armed.store(true, Ordering::Release);
        }
        if self.armed.load(Ordering::Acquire) && range.start == self.fail_chunk_start {
            let mut cur = self.remaining_failures.load(Ordering::SeqCst);
            while cur > 0 {
                match self.remaining_failures.compare_exchange_weak(
                    cur,
                    cur - 1,
                    Ordering::SeqCst,
                    Ordering::SeqCst,
                ) {
                    Ok(_) => {
                        self.injected_failures.fetch_add(1, Ordering::SeqCst);
                        return Box::pin(async {
                            Err(LekisError::new(
                                ErrorCode::Network,
                                "simulated mid-track WebDAV keep-alive disconnect",
                            ))
                        });
                    }
                    Err(actual) => cur = actual,
                }
            }
        }
        let start = (range.start as usize).min(self.data.len());
        let end = (range.end as usize).min(self.data.len());
        let slice = Bytes::copy_from_slice(&self.data[start..end]);
        Box::pin(async move { Ok(slice) })
    }

    fn write_atomic<'life0, 'life1, 'async_trait>(
        &'life0 self,
        _path: &'life1 VfsPath,
        _data: Bytes,
    ) -> Pin<Box<dyn Future<Output = Result<()>> + Send + 'async_trait>>
    where
        'life0: 'async_trait,
        'life1: 'async_trait,
        Self: 'async_trait,
    {
        Box::pin(async { Err(LekisError::unsupported("read-only")) })
    }

    fn create_dir_all<'life0, 'life1, 'async_trait>(
        &'life0 self,
        _path: &'life1 VfsPath,
    ) -> Pin<Box<dyn Future<Output = Result<()>> + Send + 'async_trait>>
    where
        'life0: 'async_trait,
        'life1: 'async_trait,
        Self: 'async_trait,
    {
        Box::pin(async { Err(LekisError::unsupported("read-only")) })
    }
}

/// Issue #40 end-to-end PlaybackEngine test:
/// A 3-track APE+CUE album streamed over a read-only WebDAV-like VFS hits transient
/// network failures mid-Track 1 (at the 256 KiB chunk boundary while Track 2 is already
/// gapless-prepared). Every track must play completely in order with zero premature jumps.
#[tokio::test]
async fn playback_engine_ape_cue_recovers_mid_track_webdav_disconnect_without_skipping() {
    // 4 frames × 4,000 blocks @ 8 kHz = 2.0 s total.
    // Track 1: [0, 1000ms) spans Frame 0 (in chunk 0) and Frame 1 (crosses 256 KiB chunk 1).
    // Track 2: [1000ms, 1500ms) spans Frame 2.
    // Track 3: [1500ms, None) spans Frame 3.
    let f0 = tone_samples(4_000, 6_000.0, 12.0);
    let f1 = tone_samples(4_000, 10_000.0, 20.0);
    let f2 = tone_samples(4_000, 13_000.0, 28.0);
    let f3 = tone_samples(4_000, 16_000.0, 36.0);
    let (ape_bytes, _expected) = build_synthetic_ape(
        8_000,
        4_000,
        &[
            (&f0, 180_000),
            (&f1, 180_000),
            (&f2, 180_000),
            (&f3, 180_000),
        ],
    );

    // Inject 2 consecutive failures at 256 KiB (chunk 1, mid-Track 1).
    let vfs = Arc::new(FaultyWebDavVfs {
        data: ape_bytes,
        fail_chunk_start: 256 * 1024,
        remaining_failures: AtomicUsize::new(2),
        injected_failures: AtomicUsize::new(0),
        armed: AtomicBool::new(false),
    });

    let source_id = SourceId(77);
    let provider = Arc::new(MapVfsProvider::new());
    provider.insert(source_id, vfs.clone());

    let cue_ranges: [(u64, Option<u64>); 3] =
        [(0, Some(1_000)), (1_000, Some(1_500)), (1_500, None)];

    let (resolve_tx, mut resolve_rx) = mpsc::channel::<ResolveRequest>(32);
    tokio::spawn(async move {
        while let Some((track_id, reply)) = resolve_rx.recv().await {
            let idx = (track_id.0 - 1) as usize;
            let (start_ms, end_ms) = cue_ranges[idx];
            let dur_ms = end_ms.unwrap_or(2_000) - start_ms;
            let _ = reply.send(Ok(MediaSource {
                track_id,
                location: MediaLocation::Vfs {
                    source_id,
                    path: "album.ape".to_string(),
                },
                duration_hint_ms: dur_ms,
                gain_db: None,
                range_ms: Some((start_ms, end_ms)),
            }));
        }
    });

    let format = PcmFormat {
        sample_rate: 8_000,
        channels: 2,
    };
    let factory = Arc::new(NullOutputFactory::new(format));
    let engine =
        PlaybackEngine::spawn_with_test_output_and_vfs(resolve_tx, factory.clone(), provider);
    let mut skips = engine.subscribe_skips();
    let mut snap_rx = engine.subscribe();

    engine
        .send(EngineCommand::SetQueue {
            tracks: vec![TrackId(1), TrackId(2), TrackId(3)],
            start: 0,
        })
        .unwrap();

    let mut seen_tracks = Vec::new();
    let deadline = Instant::now() + Duration::from_secs(20);
    while Instant::now() < deadline {
        let snap = engine.snapshot();
        if let Some(tid) = snap.track_id {
            if seen_tracks.last() != Some(&tid) {
                seen_tracks.push(tid);
            }
        }
        if snap.state == PlaybackState::Ended {
            break;
        }
        let _ = tokio::time::timeout(Duration::from_millis(50), snap_rx.changed()).await;
    }

    assert_eq!(engine.snapshot().state, PlaybackState::Ended);
    assert_eq!(
        vfs.injected_failures.load(Ordering::SeqCst),
        2,
        "test must have actually hit both injected mid-track network failures"
    );
    assert!(skips.try_recv().is_err(), "no CUE track may be skipped");
    assert_eq!(seen_tracks, vec![TrackId(1), TrackId(2), TrackId(3)]);

    // Total captured samples across all 3 tracks (~2.0 s @ 8 kHz stereo = 32,000 samples).
    // Before Issue #40 fix, Track 1 cut off after Frame 0 (~8,000 samples) and jumped to Track 2.
    let captured = factory.captured();
    let non_zero = captured.iter().filter(|s| s.abs() > 1e-6).count();
    assert!(
        non_zero >= 28_000,
        "expected full ~32,000 non-zero stereo samples without mid-track truncation, got {non_zero}"
    );

    let _ = engine.send(EngineCommand::Shutdown);
    tokio::time::sleep(Duration::from_millis(50)).await;
}

/// Issue #40 prolonged outage test:
/// When a mid-track WebDAV outage outlasts every `VfsMediaSource` and in-worker retry
/// (so the decode thread must exit), the session must NOT silently splice the gapless-prepared
/// Track 2; instead `PlaybackEngine` reopens Track 1 at its last position and completes
/// Track 1 -> Track 2 -> Track 3 once the network recovers.
#[tokio::test]
async fn playback_engine_ape_cue_reopens_same_track_after_prolonged_mid_track_outage() {
    let f0 = tone_samples(4_000, 6_000.0, 12.0);
    let f1 = tone_samples(4_000, 10_000.0, 20.0);
    let f2 = tone_samples(4_000, 13_000.0, 28.0);
    let f3 = tone_samples(4_000, 16_000.0, 36.0);
    let (ape_bytes, _expected) = build_synthetic_ape(
        8_000,
        4_000,
        &[
            (&f0, 180_000),
            (&f1, 180_000),
            (&f2, 180_000),
            (&f3, 180_000),
        ],
    );

    // 16 failures on chunk 1 exhausts all in-stream retries:
    // - initial decode attempt: up to 1 prefetch + 4 foreground attempts (<= 5)
    // - decode_shared retry 1: 4 foreground attempts
    // - decode_shared retry 2: 4 foreground attempts (total <= 13)
    // -> worker exits with `decode_error = Some((TrackId(1), Network))`, then engine reopens Track 1
    //    at its current position and recovers once the remaining failures clear!
    let vfs = Arc::new(FaultyWebDavVfs {
        data: ape_bytes,
        fail_chunk_start: 256 * 1024,
        remaining_failures: AtomicUsize::new(16),
        injected_failures: AtomicUsize::new(0),
        armed: AtomicBool::new(false),
    });

    let source_id = SourceId(78);
    let provider = Arc::new(MapVfsProvider::new());
    provider.insert(source_id, vfs.clone());

    let cue_ranges: [(u64, Option<u64>); 3] =
        [(0, Some(1_000)), (1_000, Some(1_500)), (1_500, None)];

    let resolve_counts = Arc::new(AtomicUsize::new(0));
    let resolve_counts_bg = resolve_counts.clone();
    let (resolve_tx, mut resolve_rx) = mpsc::channel::<ResolveRequest>(32);
    tokio::spawn(async move {
        while let Some((track_id, reply)) = resolve_rx.recv().await {
            if track_id == TrackId(1) {
                resolve_counts_bg.fetch_add(1, Ordering::SeqCst);
            }
            let idx = (track_id.0 - 1) as usize;
            let (start_ms, end_ms) = cue_ranges[idx];
            let dur_ms = end_ms.unwrap_or(2_000) - start_ms;
            let _ = reply.send(Ok(MediaSource {
                track_id,
                location: MediaLocation::Vfs {
                    source_id,
                    path: "album.ape".to_string(),
                },
                duration_hint_ms: dur_ms,
                gain_db: None,
                range_ms: Some((start_ms, end_ms)),
            }));
        }
    });

    let format = PcmFormat {
        sample_rate: 8_000,
        channels: 2,
    };
    let factory = Arc::new(NullOutputFactory::new(format));
    let engine =
        PlaybackEngine::spawn_with_test_output_and_vfs(resolve_tx, factory.clone(), provider);
    let mut skips = engine.subscribe_skips();
    let mut snap_rx = engine.subscribe();

    engine
        .send(EngineCommand::SetQueue {
            tracks: vec![TrackId(1), TrackId(2), TrackId(3)],
            start: 0,
        })
        .unwrap();

    let mut seen_tracks = Vec::new();
    let deadline = Instant::now() + Duration::from_secs(30);
    while Instant::now() < deadline {
        let snap = engine.snapshot();
        if let Some(tid) = snap.track_id {
            if seen_tracks.last() != Some(&tid) {
                seen_tracks.push(tid);
            }
        }
        if snap.state == PlaybackState::Ended {
            break;
        }
        let _ = tokio::time::timeout(Duration::from_millis(50), snap_rx.changed()).await;
    }

    assert_eq!(engine.snapshot().state, PlaybackState::Ended);
    assert_eq!(vfs.injected_failures.load(Ordering::SeqCst), 16);
    assert!(
        resolve_counts.load(Ordering::SeqCst) >= 2,
        "engine must have reopened Track 1 after prolonged outage instead of jumping to Track 2"
    );
    assert!(skips.try_recv().is_err(), "no CUE track may be skipped");
    assert_eq!(seen_tracks, vec![TrackId(1), TrackId(2), TrackId(3)]);

    let _ = engine.send(EngineCommand::Shutdown);
    tokio::time::sleep(Duration::from_millis(50)).await;
}
