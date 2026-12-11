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
use lekis_playback::{open_decoder, MediaLocation, MediaSource};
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
        let measured = tokio::task::spawn_blocking(move || measure_replaygain_blocking(&media, &h))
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
fn measure_replaygain_blocking(media: &MediaSource, handle: &Handle) -> Result<ReplayGain> {
    let mut decoder = open_decoder(media, handle)?;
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
    let raw_fp = tokio::task::spawn_blocking(move || compute_fingerprint_blocking(&media, &h))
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
