#![allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]

use super::spectral::SPECTRUM_FFT_SIZE;
use super::tests_duplicates::{seed, source, track, Seed};
use super::*;
use crate::db::{test_util::temp_library, DbResultExt};
use crate::{Library, ScannedFile, ScannedTags};
use lekis_types::{
    AudioProps, Codec, Lyrics, LyricsFormat, Result, SourceConfig, SourceKind, TrackQuery,
    TrackSort,
};
use rusqlite::params;
use std::collections::BTreeMap;

async fn row_id(lib: &Library, title: &str) -> Result<TrackId> {
    lib.list_track_rows(TrackQuery {
        sort: TrackSort::Title,
        offset: 0,
        limit: 100,
    })
    .await?
    .into_iter()
    .find(|r| r.title == title)
    .map(|r| r.id)
    .ok_or_else(|| lekis_types::LekisError::not_found(format!("track {title}")))
}

#[tokio::test]
async fn health_summary_and_pages_classify_issues() -> Result<()> {
    let lib = temp_library("health-report")?;
    let src = source(&lib).await?;
    seed(
        &lib,
        src,
        vec![
            track(
                "a/normal.flac",
                "Normal",
                "Artist",
                200_000,
                Codec::Flac,
                96_000,
                Some(24),
                Some(2200),
                60_000_000,
            ),
            track(
                "b/fake.flac",
                "Fake",
                "Artist",
                200_000,
                Codec::Flac,
                44_100,
                Some(16),
                Some(320),
                1_000_000,
            ),
            Seed {
                artist: "",
                ..track(
                    "c/untagged.mp3",
                    "",
                    "",
                    100_000,
                    Codec::Mp3,
                    44_100,
                    None,
                    Some(192),
                    2_000_000,
                )
            },
        ],
    )
    .await?;

    let normal = row_id(&lib, "Normal").await?;
    let fake = row_id(&lib, "Fake").await?;
    let untagged = row_id(&lib, "").await?;

    let artwork = lib
        .upsert_artwork("hash-normal".into(), "test".into(), None, None, None)
        .await?;
    lib.set_track_artwork(normal, Some(artwork)).await?;
    lib.save_lyrics(
        normal,
        Lyrics {
            format: LyricsFormat::Plain,
            content: "hello".into(),
            source: "test".into(),
            offset_ms: 0,
            confidence: 1.0,
        },
    )
    .await?;

    let summary = lib.library_health_summary().await?;
    assert_eq!(summary.total_tracks, 3);
    assert_eq!(summary.missing_cover, 2);
    assert_eq!(summary.missing_lyrics, 2);
    assert_eq!(summary.missing_tags, 1);
    assert_eq!(summary.fake_lossless, 1);

    let covers = lib
        .library_health_page(HealthIssueKind::MissingCover, 0, 10)
        .await?;
    assert_eq!(covers.len(), 2);
    assert!(covers.iter().all(|e| e.track_id != normal));

    let fake_page = lib
        .library_health_page(HealthIssueKind::FakeLossless, 0, 10)
        .await?;
    assert_eq!(fake_page.len(), 1);
    assert_eq!(fake_page[0].track_id, fake);
    assert_eq!(fake_page[0].codec.as_deref(), Some("flac"));

    let tag_page = lib
        .library_health_page(HealthIssueKind::MissingTags, 0, 10)
        .await?;
    assert_eq!(tag_page.len(), 1);
    assert_eq!(tag_page[0].track_id, untagged);

    assert_eq!(
        lib.library_health_count(HealthIssueKind::MissingCover)
            .await?,
        2
    );
    Ok(())
}

#[tokio::test]
async fn unreadable_files_are_paged_and_can_recover() -> Result<()> {
    let lib = temp_library("health-unreadable")?;
    let src = source(&lib).await?;
    seed(
        &lib,
        src,
        vec![
            track(
                "a/one.flac",
                "One",
                "A",
                100_000,
                Codec::Flac,
                44_100,
                Some(16),
                Some(900),
                10,
            ),
            track(
                "b/two.flac",
                "Two",
                "B",
                100_000,
                Codec::Flac,
                44_100,
                Some(16),
                Some(900),
                10,
            ),
        ],
    )
    .await?;

    let files = lib.files_for_health_scan(src, 0, 10).await?;
    assert_eq!(files.len(), 2);
    let bad_id = files[0].file_id;
    let good_id = files[1].file_id;

    let update = lib
        .record_file_health(vec![(bad_id, Some("cannot read".into()))])
        .await?;
    assert_eq!(update.marked, 1);
    assert_eq!(lib.library_health_summary().await?.unreadable_files, 1);
    let page = lib
        .library_health_page(HealthIssueKind::Unreadable, 0, 10)
        .await?;
    assert_eq!(page.len(), 1);
    assert_eq!(page[0].detail.as_deref(), Some("cannot read"));

    let update = lib
        .record_file_health(vec![(bad_id, None), (good_id, None)])
        .await?;
    assert_eq!(update.cleared, 1);
    assert_eq!(lib.library_health_summary().await?.unreadable_files, 0);
    Ok(())
}

#[tokio::test]
async fn missing_cover_only_includes_local_and_nas_sources() -> Result<()> {
    let lib = temp_library("health-missing-cover-scope")?;
    let local_src = source(&lib).await?;
    let plugin_src = lib
        .add_source(SourceConfig {
            id: None,
            kind: SourceKind::Plugin,
            name: "online-plugin".into(),
            addresses: vec![],
            root_path: "example.plugin".into(),
            credential_ref: None,
            options: BTreeMap::new(),
            enabled: true,
        })
        .await?;
    let nas_src = lib
        .add_source(SourceConfig {
            id: None,
            kind: SourceKind::Smb,
            name: "nas".into(),
            addresses: vec!["smb://nas/music".into()],
            root_path: "/".into(),
            credential_ref: None,
            options: BTreeMap::new(),
            enabled: true,
        })
        .await?;

    seed(
        &lib,
        local_src,
        vec![track(
            "local.flac",
            "Local Song",
            "Artist",
            100_000,
            Codec::Flac,
            44_100,
            Some(16),
            Some(900),
            10,
        )],
    )
    .await?;
    seed(
        &lib,
        nas_src,
        vec![track(
            "nas.flac",
            "NAS Song",
            "Artist",
            100_000,
            Codec::Flac,
            44_100,
            Some(16),
            Some(900),
            10,
        )],
    )
    .await?;
    lib.append_plugin_tracks(
        plugin_src,
        vec![crate::RemoteTrackRow {
            external_album_id: None,
            album_artists: vec![],
            disc_no: None,
            track_no: None,
            external_id: "pl-1".into(),
            title: "Plugin Song".into(),
            artists: vec!["Artist".into()],
            album: None,
            duration_ms: 100_000,
            mbid_recording: None,
            quality_score: 50,
        }],
    )
    .await?;

    let summary = lib.library_health_summary().await?;
    assert_eq!(summary.total_tracks, 3);
    assert_eq!(
        summary.missing_cover, 2,
        "plugin track must not be counted in missing_cover"
    );
    let missing = lib
        .library_health_page(HealthIssueKind::MissingCover, 0, 10)
        .await?;
    assert_eq!(missing.len(), 2);
    assert!(missing.iter().all(|e| e.title != "Plugin Song"));
    Ok(())
}

fn synth_multitone(sample_rate: u32, len: usize, freqs_hz: &[f64]) -> Vec<f32> {
    let amp = 0.6 / (freqs_hz.len().max(1) as f64);
    (0..len)
        .map(|i| {
            let t = (i as f64) / f64::from(sample_rate);
            let sum: f64 = freqs_hz
                .iter()
                .map(|&f| (2.0 * std::f64::consts::PI * f * t).sin())
                .sum();
            (sum * amp) as f32
        })
        .collect()
}

#[test]
fn spectral_analyzer_distinguishes_brickwall_cutoff_from_true_lossless() {
    let sr = 44_100u32;
    let len = SPECTRUM_FFT_SIZE * 4;

    let full_freqs: Vec<f64> = (1..=41).map(|k| f64::from(k) * 500.0).collect();
    let full_pcm = synth_multitone(sr, len, &full_freqs);
    let full_res = analyze_pcm_spectrum(&full_pcm, sr);
    assert!(full_res.frames_analyzed >= 2);
    assert!(
        !full_res.likely_fake_lossless,
        "全频无损不应误报为假无损: {full_res:?}"
    );
    assert!(full_res.estimated_cutoff_hz >= 20_000);

    let mp3_freqs: Vec<f64> = (1..=31).map(|k| f64::from(k) * 500.0).collect();
    let cutoff_pcm = synth_multitone(sr, len, &mp3_freqs);
    let cutoff_res = analyze_pcm_spectrum(&cutoff_pcm, sr);
    assert!(
        cutoff_res.likely_fake_lossless,
        "16 kHz 砖墙截断应检出假无损: {cutoff_res:?}"
    );
    assert!(cutoff_res.estimated_cutoff_hz <= 16_500);
    assert!(cutoff_res.shelf_drop_db >= 24.0);

    let pure_440 = synth_multitone(sr, len, &[440.0]);
    let pure_res = analyze_pcm_spectrum(&pure_440, sr);
    assert!(
        !pure_res.likely_fake_lossless,
        "纯低频声学信号不应误报假无损: {pure_res:?}"
    );
}

#[test]
fn spectral_analyzer_decodes_real_local_wav_file() -> Result<()> {
    let sr = 44_100u32;
    let freqs: Vec<f64> = (1..=31).map(|k| f64::from(k) * 500.0).collect();
    let pcm = synth_multitone(sr, SPECTRUM_FFT_SIZE * 3, &freqs);

    let dir = std::env::temp_dir().join(format!("lekis-health-fft-{}", std::process::id()));
    std::fs::create_dir_all(&dir)?;
    let wav_path = dir.join("cutoff_16k.wav");
    let data_bytes = (pcm.len() * 2) as u32;
    let mut wav = Vec::with_capacity(44 + data_bytes as usize);
    wav.extend_from_slice(b"RIFF");
    wav.extend_from_slice(&(36 + data_bytes).to_le_bytes());
    wav.extend_from_slice(b"WAVE");
    wav.extend_from_slice(b"fmt ");
    wav.extend_from_slice(&16u32.to_le_bytes());
    wav.extend_from_slice(&1u16.to_le_bytes());
    wav.extend_from_slice(&1u16.to_le_bytes());
    wav.extend_from_slice(&sr.to_le_bytes());
    wav.extend_from_slice(&(sr * 2).to_le_bytes());
    wav.extend_from_slice(&2u16.to_le_bytes());
    wav.extend_from_slice(&16u16.to_le_bytes());
    wav.extend_from_slice(b"data");
    wav.extend_from_slice(&data_bytes.to_le_bytes());
    for s in pcm {
        let i = (s.clamp(-1.0, 1.0) * 32767.0) as i16;
        wav.extend_from_slice(&i.to_le_bytes());
    }
    std::fs::write(&wav_path, &wav)?;

    let analysis = analyze_lossless_file(&wav_path)?;
    let _ = std::fs::remove_dir_all(&dir);
    assert_eq!(analysis.sample_rate, 44_100);
    assert!(
        analysis.likely_fake_lossless,
        "16 kHz 截断 WAV 应被频谱检测器识别: {analysis:?}"
    );
    Ok(())
}

/// Issue #23：旧数据库中本地音源 `root_path = ''` 时，`resolve_local_file_paths` 与
/// `scan_fake_lossless_spectral` 必须回退到 `addresses_json[0]`。
#[tokio::test]
async fn local_health_queries_fall_back_to_addresses_when_root_path_is_empty() -> Result<()> {
    let lib = temp_library("health-empty-root-fallback")?;
    let dir = std::env::temp_dir().join(format!("lekis-health-empty-root-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&dir);
    std::fs::create_dir_all(&dir)?;

    let sr = 44_100u32;
    let freqs: Vec<f64> = (1..=31).map(|k| f64::from(k) * 500.0).collect();
    let pcm = synth_multitone(sr, SPECTRUM_FFT_SIZE * 3, &freqs);
    let wav_path = dir.join("cutoff_legacy.wav");
    let data_bytes = (pcm.len() * 2) as u32;
    let mut wav = Vec::with_capacity(44 + data_bytes as usize);
    wav.extend_from_slice(b"RIFF");
    wav.extend_from_slice(&(36 + data_bytes).to_le_bytes());
    wav.extend_from_slice(b"WAVE");
    wav.extend_from_slice(b"fmt ");
    wav.extend_from_slice(&16u32.to_le_bytes());
    wav.extend_from_slice(&1u16.to_le_bytes());
    wav.extend_from_slice(&1u16.to_le_bytes());
    wav.extend_from_slice(&sr.to_le_bytes());
    wav.extend_from_slice(&(sr * 2).to_le_bytes());
    wav.extend_from_slice(&2u16.to_le_bytes());
    wav.extend_from_slice(&16u16.to_le_bytes());
    wav.extend_from_slice(b"data");
    wav.extend_from_slice(&data_bytes.to_le_bytes());
    for s in pcm {
        let i = (s.clamp(-1.0, 1.0) * 32767.0) as i16;
        wav.extend_from_slice(&i.to_le_bytes());
    }
    std::fs::write(&wav_path, &wav)?;

    let root_str = dir.to_string_lossy().into_owned();
    let src = lib
        .add_source(SourceConfig {
            id: None,
            kind: SourceKind::Local,
            name: "LegacyLocal".into(),
            addresses: vec![root_str.clone()],
            root_path: String::new(),
            credential_ref: None,
            options: BTreeMap::new(),
            enabled: true,
        })
        .await?;
    lib.write(move |c| {
        c.execute(
            "UPDATE source SET root_path = '' WHERE id = ?1",
            params![src.0],
        )
        .db()?;
        Ok(())
    })
    .await?;

    lib.upsert_scanned(vec![ScannedFile {
        source_id: src,
        path: "cutoff_legacy.wav".into(),
        size: wav.len() as u64,
        mtime_ms: 1,
        tags: ScannedTags {
            title: "Cutoff Legacy".into(),
            artists: vec!["Artist".into()],
            album: Some("Album".into()),
            duration_ms: 1_000,
            audio: Some(AudioProps {
                codec: Codec::Wav,
                sample_rate: sr,
                bit_depth: Some(16),
                channels: 1,
                bitrate_kbps: Some(705),
            }),
            ..Default::default()
        },
    }])
    .await?;
    let tid = lib
        .list_track_rows(lekis_types::TrackQuery {
            sort: lekis_types::TrackSort::Title,
            offset: 0,
            limit: 10,
        })
        .await?[0]
        .id;

    let resolved = lib.resolve_local_file_paths(vec![tid]).await?;
    assert_eq!(resolved, vec![(tid, wav_path.clone())]);

    let spectral = lib.scan_fake_lossless_spectral(10).await?;
    let _ = std::fs::remove_dir_all(&dir);
    assert_eq!(spectral.len(), 1);
    assert_eq!(spectral[0].0, tid);
    assert!(spectral[0].1.likely_fake_lossless);
    Ok(())
}
