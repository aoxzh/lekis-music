//! 后台 EBU R128 响度扫描（PLY-03）与 AcoustID 声学指纹识别（ENR-05）。
//!
//! - **EBU R128 响度扫描**：对尚未包含 ReplayGain 标签的本地曲目解码并计算整体响度（LUFS）
//!   与真实峰值（True Peak），按 ReplayGain 2.0 基准（`-18.0 LUFS`）换算 `track_gain_db` 与
//!   `track_peak` 写回数据库，不修改原始音频文件；
//! - **AcoustID 指纹识别**：使用 `rusty-chromaprint` 生成标准压缩 Chromaprint，
//!   查询 AcoustID 获取高置信度 MusicBrainz Recording MBID 并回写曲目元数据。

use crate::unified::compute_fingerprint_blocking;
use crate::Services;
use base64::Engine as _;
use ebur128::{EbuR128, Mode};
use lekis_enrich::{AcoustIdClient, AcoustIdMatch};
use lekis_playback::{open_decoder, MediaLocation, MediaSource, VfsProvider};
use lekis_types::{CoreEvent, LekisError, LibraryScope, ReplayGain, Result, TrackId};
use std::path::PathBuf;
use std::sync::Arc;
use tokio::runtime::Handle;

/// ReplayGain 2.0 参考目标响度（-18.0 LUFS）。
const REPLAYGAIN_TARGET_LUFS: f64 = -18.0;

/// 一次 EBU R128 响度扫描的统计报告。
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct LoudnessScanReport {
    /// 检查的未标记本地文件总数。
    pub scanned: u32,
    /// 成功计算并写入 ReplayGain 的文件数。
    pub updated: u32,
    /// 解码或计算失败被跳过的文件数。
    pub failed: u32,
}

/// 批量扫描尚未有 ReplayGain 标签的本地曲目并写入 EBU R128 响度结果（PLY-03）。
pub(crate) async fn scan_missing_loudness(
    s: &Arc<Services>,
    limit: u32,
    handle: &Handle,
) -> Result<LoudnessScanReport> {
    let pending = s
        .library
        .list_local_files_missing_replaygain(limit.clamp(1, 500))
        .await?;
    let mut report = LoudnessScanReport {
        scanned: pending.len() as u32,
        updated: 0,
        failed: 0,
    };
    for (file_id, track_id, _source_id, root_path, rel_path) in pending {
        let abs = join_local_path(&root_path, &rel_path);
        if !abs.is_file() {
            report.failed += 1;
            continue;
        }
        let media = MediaSource {
            track_id,
            location: MediaLocation::CachedFile {
                path: abs.to_string_lossy().into_owned(),
            },
            duration_hint_ms: 0,
            gain_db: None,
            range_ms: None,
        };
        let h = handle.clone();
        let vfs_provider: Arc<dyn VfsProvider> = s.vfs_provider.clone();
        let measured = tokio::task::spawn_blocking(move || {
            measure_replaygain_blocking(&media, &h, vfs_provider)
        })
        .await
        .map_err(|e| LekisError::internal(format!("loudness worker join: {e}")))?;
        match measured {
            Ok(rg) => {
                if s.library.update_file_replaygain(file_id, rg).await.is_ok() {
                    report.updated += 1;
                } else {
                    report.failed += 1;
                }
            }
            Err(e) => {
                tracing::debug!(
                    target: "core::loudness",
                    file_id,
                    error = %e,
                    "skipping unreadable file during EBU R128 loudness scan"
                );
                report.failed += 1;
            }
        }
    }
    if report.updated > 0 {
        s.events.emit(CoreEvent::LibraryChanged {
            scope: LibraryScope::Catalog,
        });
    }
    Ok(report)
}

/// 同步解码单个音频文件并计算 EBU R128 整体响度与真实峰值。
fn measure_replaygain_blocking(
    media: &MediaSource,
    handle: &Handle,
    vfs_provider: Arc<dyn VfsProvider>,
) -> Result<ReplayGain> {
    let mut decoder = open_decoder(media, handle, vfs_provider)?;
    let fmt = decoder.format();
    let sample_rate = fmt.sample_rate;
    let channels = fmt.channels;
    if sample_rate == 0 || channels == 0 {
        return Err(LekisError::invalid("empty pcm format for loudness scan"));
    }
    let mut meter = EbuR128::new(u32::from(channels), sample_rate, Mode::I | Mode::TRUE_PEAK)
        .map_err(|e| LekisError::internal(format!("ebur128 init: {e:?}")))?;
    let mut buf = Vec::with_capacity(usize::from(channels) * 4_096);
    let mut total_frames = 0u64;
    while decoder.decode_next(&mut buf)? {
        if !buf.is_empty() {
            meter
                .add_frames_f32(&buf)
                .map_err(|e| LekisError::internal(format!("ebur128 feed: {e:?}")))?;
            total_frames += (buf.len() / usize::from(channels)) as u64;
        }
        buf.clear();
    }
    if total_frames == 0 {
        return Err(LekisError::invalid("decoded 0 frames"));
    }
    let loudness = meter
        .loudness_global()
        .map_err(|e| LekisError::internal(format!("ebur128 global: {e:?}")))?;
    if !loudness.is_finite() {
        return Err(LekisError::invalid("silent track has no finite LUFS"));
    }
    let mut max_peak = 0.0f64;
    for ch in 0..u32::from(channels) {
        if let Ok(p) = meter.true_peak(ch) {
            if p.is_finite() && p > max_peak {
                max_peak = p;
            }
        }
    }
    let track_gain_db = ((REPLAYGAIN_TARGET_LUFS - loudness) as f32).clamp(-24.0, 24.0);
    let track_peak = (max_peak > 0.0).then_some(max_peak as f32);
    Ok(ReplayGain {
        track_gain_db: Some((track_gain_db * 100.0).round() / 100.0),
        track_peak,
        album_gain_db: None,
        album_peak: None,
    })
}

/// 对指定曲目计算 Chromaprint 指纹并通过 AcoustID 识别 MusicBrainz Recording ID（ENR-05）。
pub(crate) async fn identify_track_by_fingerprint(
    s: &Arc<Services>,
    track_id: TrackId,
    handle: &Handle,
) -> Result<Option<AcoustIdMatch>> {
    let api_key = s.platform.credentials.get("lekis.acoustid.api_key");
    let api_key = match api_key {
        Some(k) if !k.trim().is_empty() => k,
        _ => s
            .library
            .get_setting("enrich.acoustid_api_key")
            .await?
            .unwrap_or_default(),
    };
    let track = s.library.get_track(track_id).await?;
    let (_, media) = s.resolver.resolve_file(track_id).await?;
    let h = handle.clone();
    let vfs_provider: Arc<dyn VfsProvider> = s.vfs_provider.clone();
    let raw_fp =
        tokio::task::spawn_blocking(move || compute_fingerprint_blocking(&media, &h, vfs_provider))
            .await
            .map_err(|e| LekisError::internal(format!("fingerprint worker join: {e}")))??;
    if raw_fp.is_empty() {
        return Err(LekisError::invalid("未能生成有效的声学指纹"));
    }
    let config = rusty_chromaprint::Configuration::preset_test2();
    let compressed = rusty_chromaprint::FingerprintCompressor::from(&config).compress(&raw_fp);
    let encoded_fp = base64::engine::general_purpose::URL_SAFE_NO_PAD.encode(compressed);
    let duration_secs = ((track.duration_ms / 1000) as u32).max(1);

    let client = AcoustIdClient::new()?;
    let matches = client.lookup(&api_key, duration_secs, &encoded_fp).await?;
    let best = matches.into_iter().next();
    if let Some(m) = &best {
        s.library
            .update_track_acoustid_and_mbid(
                track_id,
                Some(encoded_fp),
                Some(m.recording_mbid.clone()),
            )
            .await?;
        s.events.emit(CoreEvent::LibraryChanged {
            scope: LibraryScope::Catalog,
        });
    }
    Ok(best)
}

fn join_local_path(root: &str, rel: &str) -> PathBuf {
    let mut path = PathBuf::from(root);
    for seg in rel.split('/').filter(|s| !s.is_empty() && *s != ".") {
        path.push(seg);
    }
    path
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod tests {
    use super::*;
    use crate::{CoreConfig, EventListener, LekisCore, PlatformServices};
    use lekis_library::{ScannedFile, ScannedTags};
    use lekis_types::{ErrorCode, SourceConfig, SourceKind, TrackQuery, TrackSort};
    use std::collections::BTreeMap;
    use std::path::Path;
    use std::sync::atomic::{AtomicU32, Ordering};
    use std::sync::Mutex;

    static NEXT_DIR: AtomicU32 = AtomicU32::new(0);

    fn temp_root(tag: &str) -> PathBuf {
        let id = NEXT_DIR.fetch_add(1, Ordering::SeqCst);
        let root =
            std::env::temp_dir().join(format!("lekis-loudness-{tag}-{}-{id}", std::process::id()));
        let _ = std::fs::remove_dir_all(&root);
        std::fs::create_dir_all(&root).unwrap();
        root
    }

    /// Generate a valid 16-bit PCM stereo WAV file at 44.1 kHz containing a pure sine tone.
    fn write_sine_wav(path: &Path, sample_rate: u32, duration_ms: u32, freq_hz: f32, amp: f32) {
        let channels: u16 = 2;
        let bits_per_sample: u16 = 16;
        let total_frames = (u64::from(sample_rate) * u64::from(duration_ms) / 1000) as usize;
        let data_bytes = (total_frames * usize::from(channels) * 2) as u32;
        let byte_rate = sample_rate * u32::from(channels) * u32::from(bits_per_sample / 8);
        let block_align = channels * (bits_per_sample / 8);

        let mut buf = Vec::with_capacity(44 + data_bytes as usize);
        buf.extend_from_slice(b"RIFF");
        buf.extend_from_slice(&(36 + data_bytes).to_le_bytes());
        buf.extend_from_slice(b"WAVE");
        buf.extend_from_slice(b"fmt ");
        buf.extend_from_slice(&16u32.to_le_bytes());
        buf.extend_from_slice(&1u16.to_le_bytes()); // PCM
        buf.extend_from_slice(&channels.to_le_bytes());
        buf.extend_from_slice(&sample_rate.to_le_bytes());
        buf.extend_from_slice(&byte_rate.to_le_bytes());
        buf.extend_from_slice(&block_align.to_le_bytes());
        buf.extend_from_slice(&bits_per_sample.to_le_bytes());
        buf.extend_from_slice(b"data");
        buf.extend_from_slice(&data_bytes.to_le_bytes());

        for i in 0..total_frames {
            let t = i as f32 / sample_rate as f32;
            let s = (2.0 * std::f32::consts::PI * freq_hz * t).sin() * amp;
            let q = (s.clamp(-1.0, 1.0) * i16::MAX as f32).round() as i16;
            buf.extend_from_slice(&q.to_le_bytes());
            buf.extend_from_slice(&q.to_le_bytes());
        }
        std::fs::write(path, buf).unwrap();
    }

    struct EventCollector(Mutex<Vec<CoreEvent>>);
    impl EventListener for EventCollector {
        fn on_event(&self, event: CoreEvent) {
            self.0.lock().unwrap().push(event);
        }
    }

    #[test]
    fn join_local_path_normalizes_slashes_and_dot_segments() {
        let joined = join_local_path("/music/lib", "./Artist//Album/01.wav");
        assert_eq!(
            joined,
            PathBuf::from("/music/lib")
                .join("Artist")
                .join("Album")
                .join("01.wav")
        );

        let simple = join_local_path("C:\\music", "track.flac");
        assert_eq!(simple, PathBuf::from("C:\\music").join("track.flac"));
    }

    #[tokio::test]
    async fn measure_replaygain_distinguishes_loud_quiet_silent_and_corrupt_audio() {
        let root = temp_root("measure");
        let loud_wav = root.join("loud.wav");
        let quiet_wav = root.join("quiet.wav");
        let silent_wav = root.join("silent.wav");
        let corrupt_wav = root.join("corrupt.wav");

        write_sine_wav(&loud_wav, 44_100, 1_500, 1_000.0, 0.8);
        write_sine_wav(&quiet_wav, 44_100, 1_500, 1_000.0, 0.04);
        write_sine_wav(&silent_wav, 44_100, 1_000, 1_000.0, 0.0);
        std::fs::write(&corrupt_wav, b"not a wav file").unwrap();

        let handle = tokio::runtime::Handle::current();
        let make_media = |p: &Path| MediaSource {
            track_id: TrackId(1),
            location: MediaLocation::CachedFile {
                path: p.to_string_lossy().into_owned(),
            },
            duration_hint_ms: 1_500,
            gain_db: None,
            range_ms: None,
        };

        let noop = Arc::new(lekis_playback::NoopVfsProvider);
        let rg_loud =
            measure_replaygain_blocking(&make_media(&loud_wav), &handle, noop.clone()).unwrap();
        let rg_quiet =
            measure_replaygain_blocking(&make_media(&quiet_wav), &handle, noop.clone()).unwrap();

        let loud_gain = rg_loud.track_gain_db.unwrap();
        let quiet_gain = rg_quiet.track_gain_db.unwrap();
        assert!(
            (-24.0..-5.0).contains(&loud_gain),
            "loud sine (-2 dBFS) should need negative ReplayGain, got {loud_gain}"
        );
        assert!(
            quiet_gain > 5.0 && quiet_gain <= 24.0,
            "quiet sine (-28 dBFS) should need positive ReplayGain, got {quiet_gain}"
        );
        assert!(
            rg_loud.track_peak.unwrap() > rg_quiet.track_peak.unwrap(),
            "loud peak {:?} should exceed quiet peak {:?}",
            rg_loud.track_peak,
            rg_quiet.track_peak
        );
        assert!(rg_loud.album_gain_db.is_none());
        assert!(rg_loud.album_peak.is_none());

        // Pure digital silence has -inf LUFS and must return InvalidArgument.
        let silent_err =
            measure_replaygain_blocking(&make_media(&silent_wav), &handle, noop.clone())
                .unwrap_err();
        assert_eq!(silent_err.code, ErrorCode::InvalidArgument);

        // Corrupt bytes fail cleanly.
        assert!(measure_replaygain_blocking(&make_media(&corrupt_wav), &handle, noop).is_err());

        let _ = std::fs::remove_dir_all(&root);
    }

    #[tokio::test]
    async fn scan_missing_loudness_updates_db_skips_failures_and_is_idempotent() {
        let root = temp_root("scan-batch");
        let music = root.join("music");
        std::fs::create_dir_all(&music).unwrap();
        let ok_wav = music.join("tone.wav");
        let bad_wav = music.join("corrupt.wav");
        write_sine_wav(&ok_wav, 44_100, 1_200, 1_000.0, 0.5);
        std::fs::write(&bad_wav, b"broken audio payload").unwrap();

        let core = LekisCore::with_runtime(
            CoreConfig::for_tests(&root),
            PlatformServices::in_memory(),
            tokio::runtime::Handle::current(),
        )
        .unwrap();
        let events = Arc::new(EventCollector(Mutex::new(Vec::new())));
        core.add_listener(events.clone());

        let source_id = core
            .add_source(SourceConfig {
                id: None,
                kind: SourceKind::Local,
                name: "Music".into(),
                addresses: vec![music.to_string_lossy().into_owned()],
                root_path: music.to_string_lossy().into_owned(),
                credential_ref: None,
                options: BTreeMap::new(),
                enabled: true,
            })
            .await
            .unwrap();

        core.services
            .library
            .upsert_scanned(vec![
                ScannedFile {
                    source_id,
                    path: "tone.wav".into(),
                    size: std::fs::metadata(&ok_wav).unwrap().len(),
                    mtime_ms: 1,
                    tags: ScannedTags {
                        title: "Valid Tone".into(),
                        artists: vec!["Synth".into()],
                        duration_ms: 1_200,
                        ..Default::default()
                    },
                },
                ScannedFile {
                    source_id,
                    path: "corrupt.wav".into(),
                    size: 20,
                    mtime_ms: 1,
                    tags: ScannedTags {
                        title: "Broken File".into(),
                        artists: vec!["Synth".into()],
                        duration_ms: 1_200,
                        ..Default::default()
                    },
                },
                ScannedFile {
                    source_id,
                    path: "missing.wav".into(),
                    size: 100,
                    mtime_ms: 1,
                    tags: ScannedTags {
                        title: "Missing File".into(),
                        artists: vec!["Synth".into()],
                        duration_ms: 1_200,
                        ..Default::default()
                    },
                },
            ])
            .await
            .unwrap();

        let report = core.scan_missing_loudness(50).await.unwrap();
        assert_eq!(report.scanned, 3);
        assert_eq!(report.updated, 1);
        assert_eq!(report.failed, 2);

        // Catalog change event emitted because updated > 0.
        assert!(events.0.lock().unwrap().iter().any(|e| matches!(
            e,
            CoreEvent::LibraryChanged {
                scope: LibraryScope::Catalog
            }
        )));

        // Verify persisted ReplayGain on the valid track.
        let rows = core
            .list_tracks(TrackQuery {
                sort: TrackSort::Title,
                offset: 0,
                limit: 10,
            })
            .await
            .unwrap();
        let valid_row = rows.iter().find(|r| r.title == "Valid Tone").unwrap();
        let files = core
            .services
            .library
            .track_files(valid_row.id)
            .await
            .unwrap();
        assert!(files[0].replaygain.track_gain_db.is_some());
        assert!(files[0].replaygain.track_peak.is_some());

        // Second pass skips the already-measured track (only the 2 failed files remain pending).
        events.0.lock().unwrap().clear();
        let second = core.scan_missing_loudness(50).await.unwrap();
        assert_eq!(second.scanned, 2);
        assert_eq!(second.updated, 0);
        assert_eq!(second.failed, 2);
        assert!(
            events.0.lock().unwrap().is_empty(),
            "no LibraryChanged event should fire when updated == 0"
        );

        // Identifying a nonexistent track surfaces NotFound cleanly.
        let err = core
            .identify_track_by_fingerprint(TrackId(999_999))
            .await
            .unwrap_err();
        assert_eq!(err.code, ErrorCode::NotFound);

        drop(core);
        let _ = std::fs::remove_dir_all(&root);
    }
}
