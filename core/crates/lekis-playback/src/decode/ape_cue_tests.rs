#![allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]

//! Regression tests for Issue #36 (`ape+cue: plays just a second of some tracks`).
//!
//! Synthesizes genuine multi-frame Monkey's Audio (APE v3990) bitstreams with
//! non-zero per-track waveforms and compressed frame sizes that straddle and exceed
//! 256 KiB chunk boundaries (plus non-4-byte-aligned `seek_remainder` offsets), then
//! verifies:
//! 1. `ApeAudioDecoder` decodes bit-identically across chunked `VfsMediaSource`,
//!    short-read readers, and full-buffer `Cursor`s (both f32 and bit-perfect i32);
//! 2. Large APE frames are yielded in bounded chunks (`<= 4,096` audio frames) so
//!    `decode_shared` / `BoundedDecoder` remain responsive;
//! 3. `BoundedDecoder` slices and seeks multi-track CUE ranges sample-accurately;
//! 4. End-to-end `PlaybackEngine` gapless playback of a 4-track APE+CUE album over
//!    `VfsMediaSource` plays every track in full without truncating or skipping tracks;
//! 5. Cooperative cancel (`ErrorKind::Interrupted` without OS error) and transient
//!    timeouts propagate immediately without spinning or masking as `ErrorCode::Decode`.

use super::ape_decoder::ApeAudioDecoder;
use super::bounded_decoder::BoundedDecoder;
use super::media_source::VfsMediaSource;
use super::{Decoder, PcmFormat};
use crate::engine::{EngineCommand, PlaybackEngine, ResolveRequest};
use crate::test_support::{temp_dir, NullOutputFactory};
use crate::vfs_provider::MapVfsProvider;
use crate::{MediaLocation, MediaSource};
use lekis_types::{ErrorCode, PlaybackState, SourceId, TrackId};
use lekis_vfs::{LocalVfs, Vfs, VfsPath};
use std::io::{self, Cursor, Read, Seek, SeekFrom};
use std::sync::Arc;
use std::time::{Duration, Instant};
use tokio::sync::mpsc;

// ---------------------------------------------------------------------------
// Minimal pure-Rust Monkey's Audio v3990 Fast (c1000) pseudo-stereo encoder
// for deterministic, bit-exact multi-frame APE test generation.
// ---------------------------------------------------------------------------

const APE_FORMAT_FLAG_CREATE_WAV_HEADER: u16 = 1 << 5;
const SPECIAL_FRAME_PSEUDO_STEREO: u32 = 4;
const TOP_VALUE: u32 = 1u32 << 31;
const BOTTOM_VALUE: u32 = TOP_VALUE >> 8;

const RANGE_TOTAL_2: [u32; 65] = [
    0, 19578, 36160, 48417, 56323, 60899, 63265, 64435, 64971, 65232, 65351, 65416, 65447, 65466,
    65476, 65482, 65485, 65488, 65490, 65491, 65492, 65493, 65494, 65495, 65496, 65497, 65498,
    65499, 65500, 65501, 65502, 65503, 65504, 65505, 65506, 65507, 65508, 65509, 65510, 65511,
    65512, 65513, 65514, 65515, 65516, 65517, 65518, 65519, 65520, 65521, 65522, 65523, 65524,
    65525, 65526, 65527, 65528, 65529, 65530, 65531, 65532, 65533, 65534, 65535, 65536,
];

const RANGE_WIDTH_2: [u32; 64] = [
    19578, 16582, 12257, 7906, 4576, 2366, 1170, 536, 261, 119, 65, 31, 19, 10, 6, 3, 3, 2, 1, 1,
    1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1,
    1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1,
];

const K_SUM_MIN_BOUNDARY: [u32; 32] = [
    0, 32, 64, 128, 256, 512, 1024, 2048, 4096, 8192, 16384, 32768, 65536, 131072, 262144, 524288,
    1048576, 2097152, 4194304, 8388608, 16777216, 33554432, 67108864, 134217728, 268435456,
    536870912, 1073741824, 2147483648, 0, 0, 0, 0,
];

fn ape_crc(data: &[u8]) -> u32 {
    let mut crc = 0xFFFF_FFFFu32;
    for &byte in data {
        crc ^= u32::from(byte);
        for _ in 0..8 {
            let mask = (crc & 1).wrapping_neg();
            crc = (crc >> 1) ^ (0xEDB8_8320 & mask);
        }
    }
    (!crc) >> 1
}

struct RangeEncoder {
    low: u32,
    range: u32,
    help: u32,
    buffer: u8,
    bytes: Vec<u8>,
}

impl RangeEncoder {
    fn new() -> Self {
        Self {
            low: 0,
            range: TOP_VALUE,
            help: 0,
            buffer: 0,
            bytes: Vec::new(),
        }
    }

    fn normalize(&mut self) {
        while self.range <= BOTTOM_VALUE {
            if self.low < (0xFF << 23) {
                self.bytes.push(self.buffer);
                self.bytes
                    .resize(self.bytes.len() + self.help as usize, 0xFF);
                self.help = 0;
                self.buffer = (self.low >> 23) as u8;
            } else if (self.low & TOP_VALUE) != 0 {
                self.bytes.push(self.buffer.wrapping_add(1));
                self.bytes
                    .resize(self.bytes.len() + self.help as usize, 0x00);
                self.help = 0;
                self.buffer = ((self.low >> 23) & 0xFF) as u8;
            } else {
                self.help += 1;
            }
            self.low = (self.low << 8) & (TOP_VALUE - 1);
            self.range <<= 8;
        }
    }

    fn encode_overflow(&mut self, overflow: u32) {
        assert!(overflow < 63, "synthetic test signal keeps overflow < 63");
        self.normalize();
        self.range >>= 16;
        self.low = self
            .low
            .wrapping_add(self.range.wrapping_mul(RANGE_TOTAL_2[overflow as usize]));
        self.range = self.range.wrapping_mul(RANGE_WIDTH_2[overflow as usize]);
    }

    fn encode_base(&mut self, base: u32, pivot: u32) {
        assert!(
            pivot < (1 << 16),
            "synthetic test signal keeps pivot < 65536"
        );
        self.normalize();
        self.range /= pivot;
        self.low = self.low.wrapping_add(self.range.wrapping_mul(base));
    }

    fn finish(mut self) -> Vec<u8> {
        self.normalize();
        let tmp = (self.low >> 23).wrapping_add(1);
        if tmp > 0xFF {
            self.bytes.push(self.buffer.wrapping_add(1));
            self.bytes
                .resize(self.bytes.len() + self.help as usize, 0x00);
        } else {
            self.bytes.push(self.buffer);
            self.bytes
                .resize(self.bytes.len() + self.help as usize, 0xFF);
        }
        self.bytes.push((tmp & 0xFF) as u8);
        self.bytes.extend_from_slice(&[0u8; 4]);
        self.bytes
    }
}

/// Encodes one pseudo-stereo 16-bit APE v3990 Fast (`c1000`) frame (L == R == `samples[i]`)
/// into logical MSB-first bytes, padded to at least `min_frame_bytes`.
fn encode_pseudo_stereo_frame(samples: &[i16], min_frame_bytes: usize) -> (Vec<u8>, Vec<i16>) {
    // Expected interleaved stereo PCM bytes for CRC verification.
    let mut expected_pcm = Vec::with_capacity(samples.len() * 4);
    let mut expected_stereo = Vec::with_capacity(samples.len() * 2);
    for &s in samples {
        expected_pcm.extend_from_slice(&s.to_le_bytes());
        expected_pcm.extend_from_slice(&s.to_le_bytes());
        expected_stereo.push(s);
        expected_stereo.push(s);
    }
    let crc = ape_crc(&expected_pcm);

    // Exact forward inverse of Predictor3950 (compression 1000 => no NNFilters, n_b == 0).
    let mut pred_hist = [0i32; 8];
    let mut adapt_hist = [0i32; 8];
    let mut ma: [i32; 4] = [360, 317, -109, 98];
    let mut last_stage1: i32 = 0;
    let mut last_value_a: i32 = 0;

    let mut rc = RangeEncoder::new();
    let mut k: u32 = 10;
    let mut k_sum: u32 = (1u32 << k) * 16;

    for &sample in samples {
        let target = i32::from(sample);
        let n_current_a = target.wrapping_sub(((i64::from(last_stage1) * 31) >> 5) as i32);
        last_stage1 = target;

        // Shift rolling history by 1 (index 0 = current, 1 = -1, 2 = -2, 3 = -3).
        pred_hist.rotate_right(1);
        adapt_hist.rotate_right(1);
        pred_hist[0] = last_value_a;
        pred_hist[1] = pred_hist[0].wrapping_sub(pred_hist[1]);

        let pred_a = pred_hist[0]
            .wrapping_mul(ma[0])
            .wrapping_add(pred_hist[1].wrapping_mul(ma[1]))
            .wrapping_add(pred_hist[2].wrapping_mul(ma[2]))
            .wrapping_add(pred_hist[3].wrapping_mul(ma[3]));
        let n_a = n_current_a.wrapping_sub(pred_a >> 10);

        adapt_hist[0] = if pred_hist[0] != 0 {
            ((pred_hist[0] >> 30) & 2) - 1
        } else {
            0
        };
        adapt_hist[1] = if pred_hist[1] != 0 {
            ((pred_hist[1] >> 30) & 2) - 1
        } else {
            0
        };

        let adapt_dir: i32 = i32::from(n_a < 0) - i32::from(n_a > 0);
        for i in 0..4 {
            ma[i] = ma[i].wrapping_add(adapt_hist[i].wrapping_mul(adapt_dir));
        }
        last_value_a = n_current_a;

        // Entropy + range encode `n_a`.
        let pivot = (k_sum / 32).max(1);
        let unsigned = if n_a > 0 {
            (n_a as u32) * 2 - 1
        } else {
            ((-n_a) as u32) * 2
        };
        let overflow = unsigned / pivot;
        let base = unsigned % pivot;
        rc.encode_overflow(overflow);
        rc.encode_base(base, pivot);

        k_sum = k_sum
            .wrapping_add(unsigned.div_ceil(2))
            .wrapping_sub((k_sum.wrapping_add(16)) >> 5);
        if k_sum < K_SUM_MIN_BOUNDARY[k as usize] {
            k -= 1;
        } else if K_SUM_MIN_BOUNDARY[(k + 1) as usize] != 0
            && k_sum >= K_SUM_MIN_BOUNDARY[(k + 1) as usize]
        {
            k += 1;
        }
    }

    let mut logical = Vec::with_capacity(min_frame_bytes.max(64));
    logical.extend_from_slice(&(crc | 0x8000_0000).to_be_bytes());
    logical.extend_from_slice(&SPECIAL_FRAME_PSEUDO_STEREO.to_be_bytes());
    logical.extend_from_slice(&rc.finish());
    if logical.len() < min_frame_bytes {
        logical.resize(min_frame_bytes, 0);
    }
    (logical, expected_stereo)
}

/// Builds a complete valid APE v3990 file with per-frame waveforms and explicit compressed
/// frame sizes (allowing exact testing of 256 KiB chunk boundary straddling, >256 KiB frames,
/// and non-zero `seek_remainder` alignments).
pub(super) fn build_synthetic_ape(
    sample_rate: u32,
    blocks_per_frame: u32,
    frame_specs: &[(&[i16], usize)],
) -> (Vec<u8>, Vec<i16>) {
    assert!(!frame_specs.is_empty());
    let total_frames = frame_specs.len() as u32;
    let final_frame_blocks = frame_specs.last().unwrap().0.len() as u32;
    let descriptor_bytes = 52u32;
    let header_bytes = 24u32;
    let seek_table_bytes = total_frames * 4;
    let audio_start = descriptor_bytes + header_bytes + seek_table_bytes;

    let mut seek_table = Vec::with_capacity(frame_specs.len());
    let mut logical_stream = Vec::new();
    let mut all_expected_stereo = Vec::new();

    for &(samples, min_bytes) in frame_specs {
        seek_table.push(audio_start + logical_stream.len() as u32);
        let (frame_logical, stereo) = encode_pseudo_stereo_frame(samples, min_bytes);
        logical_stream.extend_from_slice(&frame_logical);
        all_expected_stereo.extend_from_slice(&stereo);
    }

    // Pad logical stream to 4-byte multiple and convert each BE word into LE file bytes
    // (matching Monkey's Audio BitReader word layout).
    while logical_stream.len() % 4 != 0 {
        logical_stream.push(0);
    }
    let mut frame_data_le = Vec::with_capacity(logical_stream.len());
    for word in logical_stream.chunks_exact(4) {
        frame_data_le.extend_from_slice(&[word[3], word[2], word[1], word[0]]);
    }

    let mut file = Vec::with_capacity(audio_start as usize + frame_data_le.len());
    // Descriptor (52 bytes)
    file.extend_from_slice(b"MAC ");
    file.extend_from_slice(&3990u16.to_le_bytes()); // version
    file.extend_from_slice(&0u16.to_le_bytes()); // padding
    file.extend_from_slice(&descriptor_bytes.to_le_bytes());
    file.extend_from_slice(&header_bytes.to_le_bytes());
    file.extend_from_slice(&seek_table_bytes.to_le_bytes());
    file.extend_from_slice(&0u32.to_le_bytes()); // header_data_bytes
    file.extend_from_slice(&(frame_data_le.len() as u32).to_le_bytes()); // frame_data_bytes
    file.extend_from_slice(&0u32.to_le_bytes()); // frame_data_bytes_high
    file.extend_from_slice(&0u32.to_le_bytes()); // terminating_data_bytes
    file.extend_from_slice(&[0u8; 16]); // md5

    // Header (24 bytes)
    file.extend_from_slice(&1000u16.to_le_bytes()); // compression_level (Fast)
    file.extend_from_slice(&APE_FORMAT_FLAG_CREATE_WAV_HEADER.to_le_bytes());
    file.extend_from_slice(&blocks_per_frame.to_le_bytes());
    file.extend_from_slice(&final_frame_blocks.to_le_bytes());
    file.extend_from_slice(&total_frames.to_le_bytes());
    file.extend_from_slice(&16u16.to_le_bytes()); // bits_per_sample
    file.extend_from_slice(&2u16.to_le_bytes()); // channels
    file.extend_from_slice(&sample_rate.to_le_bytes());

    // Seek table
    for offset in seek_table {
        file.extend_from_slice(&offset.to_le_bytes());
    }
    // Frame data
    file.extend_from_slice(&frame_data_le);

    (file, all_expected_stereo)
}

/// Deterministic smooth non-zero waveform with a distinct amplitude & frequency per track/frame.
pub(super) fn tone_samples(len: usize, amplitude: f32, cycles_per_frame: f32) -> Vec<i16> {
    (0..len)
        .map(|i| {
            let phase = (i as f32 / len.max(1) as f32) * cycles_per_frame * std::f32::consts::TAU;
            (phase.sin() * amplitude).round() as i16
        })
        .collect()
}

/// Reader wrapper that deliberately caps every single `Read::read` call to `max_read` bytes
/// (simulating chunked VFS / HTTP / Android FUSE partial reads).
struct ShortReadCursor {
    inner: Cursor<Vec<u8>>,
    max_read: usize,
}

impl Read for ShortReadCursor {
    fn read(&mut self, buf: &mut [u8]) -> io::Result<usize> {
        let cap = buf.len().min(self.max_read);
        self.inner.read(&mut buf[..cap])
    }
}

impl Seek for ShortReadCursor {
    fn seek(&mut self, pos: SeekFrom) -> io::Result<u64> {
        self.inner.seek(pos)
    }
}

fn i16_to_f32_slice(samples: &[i16]) -> Vec<f32> {
    samples.iter().map(|&s| f32::from(s) / 32_768.0).collect()
}

fn i16_to_native_slice(samples: &[i16]) -> Vec<i32> {
    samples.iter().map(|&s| i32::from(s) << 16).collect()
}

/// Issue #36 core reproduction:
/// Multi-frame APE whose frames straddle 256 KiB chunk boundaries, exceed 256 KiB, and
/// start at non-4-byte-aligned `seek_remainder` offsets (0, 1, 3, 2) must decode bit-identically
/// through both `VfsMediaSource` (256 KiB aligned chunks) and a 4 KiB short-read reader,
/// in both f32 and bit-perfect i32 modes, while emitting bounded PCM chunks (`<= 4,096` frames).
#[test]
fn ape_decodes_multiframe_across_256k_vfs_chunks_and_short_reads() {
    // 4 frames × 8,000 blocks @ 8 kHz = 4.0 seconds total (final frame = 6,000 blocks => 3.75 s).
    // Frame byte sizes intentionally:
    // - Frame 0: 180,001 B -> fits inside chunk 0 [0..262,144), next offset remainder = 1
    // - Frame 1: 210,002 B -> straddles 256 KiB boundary, next offset remainder = 3
    // - Frame 2: 310,003 B -> EXCEEDS 256 KiB & crosses 512 KiB boundary, next remainder = 2
    // - Frame 3: 195,000 B -> final frame crossing 768 KiB boundary (asks +4 bytes past EOF)
    let f0 = tone_samples(8_000, 6_000.0, 20.0);
    let f1 = tone_samples(8_000, 10_000.0, 35.0);
    let f2 = tone_samples(8_000, 14_000.0, 50.0);
    let f3 = tone_samples(6_000, 18_000.0, 45.0);
    let (ape_bytes, expected_i16) = build_synthetic_ape(
        8_000,
        8_000,
        &[
            (&f0, 180_001),
            (&f1, 210_002),
            (&f2, 310_003),
            (&f3, 195_000),
        ],
    );
    let expected_f32 = i16_to_f32_slice(&expected_i16);
    let expected_native = i16_to_native_slice(&expected_i16);

    // 1) Short-read cursor (max 4 KiB per read) — f32 path + bounded chunk size check.
    let mut short_dec = ApeAudioDecoder::open(ShortReadCursor {
        inner: Cursor::new(ape_bytes.clone()),
        max_read: 4_096,
    })
    .expect("open ape on short-read cursor");
    let mut got_f32 = Vec::new();
    let mut chunk_count = 0usize;
    let mut chunk = Vec::new();
    while short_dec.decode_next(&mut chunk).expect("decode f32 chunk") {
        assert!(
            chunk.len() <= 4_096 * 2,
            "single decode_next call must emit bounded chunks (got {} samples)",
            chunk.len()
        );
        got_f32.extend_from_slice(&chunk);
        chunk.clear();
        chunk_count += 1;
    }
    assert!(
        chunk_count >= 8,
        "8,000-block frames should split into multiple <= 4,096-frame chunks (got {chunk_count})"
    );
    assert_eq!(got_f32, expected_f32);

    // 2) Real VfsMediaSource (256 KiB aligned chunks) — both f32 and native bit-perfect i32.
    let rt = tokio::runtime::Builder::new_multi_thread()
        .worker_threads(1)
        .enable_all()
        .build()
        .unwrap();
    let dir = temp_dir("ape-vfs-chunks");
    std::fs::create_dir_all(&dir).unwrap();
    std::fs::write(dir.join("album.ape"), &ape_bytes).unwrap();
    let vfs: Arc<dyn Vfs> = Arc::new(LocalVfs::new(&dir).unwrap());
    let vfs_path = VfsPath::parse("album.ape").unwrap();

    let vfs_src_f32 = VfsMediaSource::new(
        vfs.clone(),
        vfs_path.clone(),
        Some(ape_bytes.len() as u64),
        rt.handle().clone(),
    );
    let mut dec_f32 = ApeAudioDecoder::open(vfs_src_f32).expect("open ape via VfsMediaSource");
    let mut vfs_f32 = Vec::new();
    while dec_f32
        .decode_next(&mut vfs_f32)
        .expect("decode ape over VfsMediaSource")
    {}
    assert_eq!(vfs_f32, expected_f32);

    let vfs_src_native = VfsMediaSource::new(
        vfs,
        vfs_path,
        Some(ape_bytes.len() as u64),
        rt.handle().clone(),
    );
    let mut dec_native =
        ApeAudioDecoder::open(vfs_src_native).expect("open native ape via VfsMediaSource");
    let mut vfs_native = Vec::new();
    while dec_native
        .decode_next_native(&mut vfs_native)
        .expect("decode native ape over VfsMediaSource")
    {}
    assert_eq!(vfs_native, expected_native);

    let _ = std::fs::remove_dir_all(&dir);
}

/// Issue #36 CUE slicing & seeking regression:
/// Four CUE tracks slicing across frame & 256 KiB chunk boundaries must each decode exact
/// samples matching the underlying APE stream, and mid-track seeks must remain exact.
#[test]
fn ape_cue_bounded_decoder_slices_and_seeks_across_frames_over_vfs() {
    let f0 = tone_samples(8_000, 5_000.0, 15.0);
    let f1 = tone_samples(8_000, 9_000.0, 25.0);
    let f2 = tone_samples(8_000, 13_000.0, 35.0);
    let f3 = tone_samples(8_000, 17_000.0, 45.0);
    let (ape_bytes, expected_i16) = build_synthetic_ape(
        8_000,
        8_000,
        &[
            (&f0, 180_000),
            (&f1, 210_001),
            (&f2, 310_002),
            (&f3, 195_003),
        ],
    );
    let expected_f32 = i16_to_f32_slice(&expected_i16);

    let rt = tokio::runtime::Builder::new_multi_thread()
        .worker_threads(1)
        .enable_all()
        .build()
        .unwrap();
    let dir = temp_dir("ape-cue-bounded");
    std::fs::create_dir_all(&dir).unwrap();
    std::fs::write(dir.join("disc.ape"), &ape_bytes).unwrap();
    let vfs: Arc<dyn Vfs> = Arc::new(LocalVfs::new(&dir).unwrap());
    let vfs_path = VfsPath::parse("disc.ape").unwrap();

    // 4 CUE tracks (all crossing APE frame & 256 KiB chunk boundaries):
    // Track 1: [0ms, 1250ms)      -> frames 0..10_000 (crosses Frame 0 -> Frame 1)
    // Track 2: [1250ms, 2400ms)   -> frames 10_000..19_200 (starts mid Frame 1 -> Frame 2)
    // Track 3: [2400ms, 3300ms)   -> frames 19_200..26_400 (starts mid Frame 2 > 256 KiB -> Frame 3)
    // Track 4: [3300ms, None)     -> frames 26_400..32_000 (plays to EOF)
    let tracks: &[(u64, Option<u64>, usize, usize)] = &[
        (0, Some(1_250), 0, 10_000),
        (1_250, Some(2_400), 10_000, 19_200),
        (2_400, Some(3_300), 19_200, 26_400),
        (3_300, None, 26_400, 32_000),
    ];

    for &(start_ms, end_ms, start_frame, end_frame) in tracks {
        let src = VfsMediaSource::new(
            vfs.clone(),
            vfs_path.clone(),
            Some(ape_bytes.len() as u64),
            rt.handle().clone(),
        );
        let inner = Box::new(ApeAudioDecoder::open(src).expect("open ape"));
        let mut bounded = BoundedDecoder::new(inner, start_ms, end_ms).expect("bound cue track");
        let expected_dur = end_ms.unwrap_or(4_000) - start_ms;
        assert_eq!(bounded.duration_ms(), Some(expected_dur));

        let mut decoded = Vec::new();
        while bounded.decode_next(&mut decoded).expect("decode cue slice") {}
        assert_eq!(
            decoded,
            expected_f32[start_frame * 2..end_frame * 2],
            "CUE track [{start_ms}ms, {end_ms:?}) must match exact PCM slice"
        );

        // Seek within the CUE track (to 300ms relative) and verify remaining PCM matches exactly.
        let seeked_rel = bounded.seek(300).expect("seek inside cue track");
        assert_eq!(seeked_rel, 300);
        let mut after_seek = Vec::new();
        while bounded
            .decode_next(&mut after_seek)
            .expect("decode after seek")
        {}
        let seek_abs_frame = start_frame + 2_400; // 300 ms @ 8 kHz
        assert_eq!(
            after_seek,
            expected_f32[seek_abs_frame * 2..end_frame * 2],
            "post-seek slice for CUE track [{start_ms}ms, {end_ms:?}) must match exact PCM"
        );
    }

    let _ = std::fs::remove_dir_all(&dir);
}

/// Issue #36 end-to-end PlaybackEngine test:
/// Plays a 4-track APE+CUE album over `MediaLocation::Vfs` (`VfsMediaSource` with 256 KiB
/// chunks) and asserts that every track plays completely in sequence with ZERO skips and
/// full audio output (reproducing the exact user scenario where v2.0.2 played ~1s and jumped
/// 1–3 tracks forward until queue end).
#[tokio::test]
async fn playback_engine_plays_full_multitrack_ape_cue_album_over_vfs() {
    // 4 frames × 4,000 blocks @ 8 kHz = 2.0 seconds total; 4 CUE tracks of 500 ms each.
    // Compressed frame sizes intentionally cross 256 KiB and exceed 256 KiB:
    // Frame 0 fits inside chunk 0; Frame 1 crosses 256 KiB; Frame 2 > 256 KiB; Frame 3 crosses 768 KiB.
    let f0 = tone_samples(4_000, 7_000.0, 12.0);
    let f1 = tone_samples(4_000, 10_000.0, 18.0);
    let f2 = tone_samples(4_000, 13_000.0, 24.0);
    let f3 = tone_samples(4_000, 16_000.0, 30.0);
    let (ape_bytes, _expected) = build_synthetic_ape(
        8_000,
        4_000,
        &[
            (&f0, 180_000),
            (&f1, 210_000),
            (&f2, 300_000),
            (&f3, 190_000),
        ],
    );

    let dir = temp_dir("ape-cue-engine");
    std::fs::create_dir_all(&dir).unwrap();
    std::fs::write(dir.join("concert.ape"), &ape_bytes).unwrap();

    let source_id = SourceId(42);
    let provider = Arc::new(MapVfsProvider::new());
    provider.insert(source_id, Arc::new(LocalVfs::new(&dir).unwrap()));

    let cue_ranges: [(u64, Option<u64>); 4] = [
        (0, Some(500)),
        (500, Some(1_000)),
        (1_000, Some(1_500)),
        (1_500, None),
    ];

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
                    path: "concert.ape".to_string(),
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
            tracks: vec![TrackId(1), TrackId(2), TrackId(3), TrackId(4)],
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

    assert_eq!(
        engine.snapshot().state,
        PlaybackState::Ended,
        "4-track APE+CUE album should finish cleanly"
    );
    assert!(skips.try_recv().is_err(), "no CUE track may be skipped");
    assert_eq!(
        seen_tracks,
        vec![TrackId(1), TrackId(2), TrackId(3), TrackId(4)],
        "all 4 CUE tracks must play in order without jumping tracks"
    );

    // Total captured non-zero samples should span ~2.0 s @ 8 kHz stereo = 32,000 samples
    // (before the fix, Track 1 stopped at Frame 0 = 8,000 samples and Tracks 2..4 produced 0!).
    let captured = factory.captured();
    let first_nz = captured.iter().position(|s| s.abs() > 1e-6).unwrap_or(0);
    let last_nz = captured.iter().rposition(|s| s.abs() > 1e-6).unwrap_or(0);
    let played_samples = last_nz.saturating_sub(first_nz) + 1;
    assert!(
        played_samples >= 30_000,
        "expected ~32,000 stereo samples across all 4 APE+CUE tracks, got {played_samples}"
    );

    let _ = engine.send(EngineCommand::Shutdown);
    tokio::time::sleep(Duration::from_millis(50)).await;
    let _ = std::fs::remove_dir_all(&dir);
}

/// Verifies `FullReadSeek` propagates synthetic `ErrorKind::Interrupted` (cooperative cancel)
/// and `ErrorKind::TimedOut` immediately as `Cancelled` / `Network`, never spinning or
/// masking I/O errors as `ErrorCode::Decode`.
#[test]
fn ape_full_read_propagates_cancel_and_timeout_without_spinning() {
    struct FailAfterBytes {
        inner: Cursor<Vec<u8>>,
        fail_after: usize,
        kind: io::ErrorKind,
        reads_after_fail: usize,
    }

    impl Read for FailAfterBytes {
        fn read(&mut self, buf: &mut [u8]) -> io::Result<usize> {
            let pos = self.inner.position() as usize;
            if pos >= self.fail_after {
                self.reads_after_fail += 1;
                if self.reads_after_fail > 2 {
                    panic!("FullReadSeek spun on non-OS Interrupted error!");
                }
                return Err(io::Error::new(self.kind, "simulated cancel/timeout"));
            }
            let allow = (self.fail_after - pos).min(buf.len());
            self.inner.read(&mut buf[..allow])
        }
    }

    impl Seek for FailAfterBytes {
        fn seek(&mut self, pos: SeekFrom) -> io::Result<u64> {
            self.inner.seek(pos)
        }
    }

    let f0 = tone_samples(2_000, 5_000.0, 10.0);
    let f1 = tone_samples(2_000, 8_000.0, 15.0);
    let (ape_bytes, _) = build_synthetic_ape(8_000, 2_000, &[(&f0, 8_000), (&f1, 8_000)]);

    // Fail halfway through Frame 1 with synthetic Interrupted (cooperative cancel).
    let cancel_reader = FailAfterBytes {
        inner: Cursor::new(ape_bytes.clone()),
        fail_after: 12_000,
        kind: io::ErrorKind::Interrupted,
        reads_after_fail: 0,
    };
    let mut dec = ApeAudioDecoder::open(cancel_reader).expect("header fits before fail_after");
    let mut out = Vec::new();
    let err = loop {
        match dec.decode_next(&mut out) {
            Ok(true) => {}
            Ok(false) => panic!("expected cancellation error before EOF"),
            Err(e) => break e,
        }
    };
    assert_eq!(err.code, ErrorCode::Cancelled);

    // Fail halfway through Frame 1 with TimedOut -> must stay ErrorCode::Network (not Decode).
    let timeout_reader = FailAfterBytes {
        inner: Cursor::new(ape_bytes),
        fail_after: 12_000,
        kind: io::ErrorKind::TimedOut,
        reads_after_fail: 0,
    };
    let mut dec = ApeAudioDecoder::open(timeout_reader).expect("header fits before fail_after");
    let mut out = Vec::new();
    let err = loop {
        match dec.decode_next(&mut out) {
            Ok(true) => {}
            Ok(false) => panic!("expected timeout error before EOF"),
            Err(e) => break e,
        }
    };
    assert_eq!(err.code, ErrorCode::Network);
}

/// Verifies `FullReadSeek::read_exact` propagates synthetic `ErrorKind::Interrupted`
/// (cooperative cancel without OS errno) and `ErrorKind::TimedOut` immediately during
/// APE header parsing (`ape-decoder::format::parse` uses `read_exact`), never spinning,
/// and surfaces truncated headers cleanly.
#[test]
fn ape_full_read_exact_propagates_cancel_and_timeout_during_header_open() {
    use std::sync::atomic::{AtomicUsize, Ordering};

    struct HeaderFailReader {
        inner: Cursor<Vec<u8>>,
        fail_after: usize,
        kind: io::ErrorKind,
        reads_after_fail: Arc<AtomicUsize>,
    }

    impl Read for HeaderFailReader {
        fn read(&mut self, buf: &mut [u8]) -> io::Result<usize> {
            let pos = self.inner.position() as usize;
            if pos >= self.fail_after {
                let n = self.reads_after_fail.fetch_add(1, Ordering::SeqCst) + 1;
                if n > 2 {
                    panic!("FullReadSeek::read_exact spun on non-OS Interrupted error!");
                }
                return Err(io::Error::new(self.kind, "simulated header cancel/timeout"));
            }
            let allow = (self.fail_after - pos).min(buf.len());
            self.inner.read(&mut buf[..allow])
        }
    }

    impl Seek for HeaderFailReader {
        fn seek(&mut self, pos: SeekFrom) -> io::Result<u64> {
            self.inner.seek(pos)
        }
    }

    let f0 = tone_samples(1_000, 5_000.0, 10.0);
    let (ape_bytes, _) = build_synthetic_ape(8_000, 1_000, &[(&f0, 4_000)]);

    // Fail at byte 16 (inside the 52-byte APE descriptor parsed via `read_exact`).
    let cancel_reads = Arc::new(AtomicUsize::new(0));
    let cancel_err = match ApeAudioDecoder::open(HeaderFailReader {
        inner: Cursor::new(ape_bytes.clone()),
        fail_after: 16,
        kind: io::ErrorKind::Interrupted,
        reads_after_fail: cancel_reads.clone(),
    }) {
        Ok(_) => panic!("expected cooperative cancel during APE header open"),
        Err(e) => e,
    };
    assert_eq!(cancel_err.code, ErrorCode::Cancelled);
    assert_eq!(cancel_reads.load(Ordering::SeqCst), 1);

    // TimedOut during header `read_exact` preserves `ErrorCode::Network`.
    let timeout_reads = Arc::new(AtomicUsize::new(0));
    let timeout_err = match ApeAudioDecoder::open(HeaderFailReader {
        inner: Cursor::new(ape_bytes.clone()),
        fail_after: 16,
        kind: io::ErrorKind::TimedOut,
        reads_after_fail: timeout_reads.clone(),
    }) {
        Ok(_) => panic!("expected timeout during APE header open"),
        Err(e) => e,
    };
    assert_eq!(timeout_err.code, ErrorCode::Network);
    assert_eq!(timeout_reads.load(Ordering::SeqCst), 1);

    // Truncated header surfaces EOF cleanly without looping.
    assert!(ApeAudioDecoder::open(Cursor::new(ape_bytes[..16].to_vec())).is_err());
}

/// Verifies standard CD-rate (44.1 kHz) APE frames (`blocks_per_frame = 73_728`, ~1.67 s/frame)
/// with realistic fractional CUE `MM:SS:FF` timestamps (`1_493 ms`, `3_013 ms`), bounded chunk
/// emission, and clean EOF when seeking to `duration_ms`.
#[test]
fn ape_44100_standard_73728_block_frames_cue_and_eof_seek() {
    let f0 = tone_samples(73_728, 6_000.0, 40.0);
    let f1 = tone_samples(73_728, 11_000.0, 60.0);
    let (ape_bytes, expected_i16) =
        build_synthetic_ape(44_100, 73_728, &[(&f0, 200_000), (&f1, 220_000)]);
    let expected_f32 = i16_to_f32_slice(&expected_i16);

    // Slice [1_493 ms, 3_013 ms) across the 73,728-block (1,671.8 ms) frame boundary.
    let inner = Box::new(
        ApeAudioDecoder::open(ShortReadCursor {
            inner: Cursor::new(ape_bytes.clone()),
            max_read: 65_536,
        })
        .expect("open 44.1k ape"),
    );
    let mut bounded = BoundedDecoder::new(inner, 1_493, Some(3_013)).expect("bound 44.1k cue");
    assert_eq!(bounded.duration_ms(), Some(1_520));
    let mut out = Vec::new();
    let mut single = Vec::new();
    while bounded.decode_next(&mut single).expect("decode 44.1k cue") {
        assert!(single.len() <= 4_096 * 2);
        out.extend_from_slice(&single);
        single.clear();
    }
    let start_frame = (1_493u64 * 44_100 / 1_000) as usize;
    let span_frames = (1_520u64 * 44_100 / 1_000) as usize;
    assert_eq!(
        out,
        expected_f32[start_frame * 2..(start_frame + span_frames) * 2]
    );

    // Seeking directly to duration_ms reaches clean EOF with 0 trailing samples.
    let mut dec = ApeAudioDecoder::open(Cursor::new(ape_bytes)).expect("open ape");
    let dur = dec.duration_ms().unwrap();
    let landed = dec.seek(dur).expect("seek to end");
    assert_eq!(landed, dur);
    let mut tail = Vec::new();
    assert!(!dec.decode_next(&mut tail).expect("eof at end"));
    assert!(tail.is_empty());
}
