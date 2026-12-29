use super::*;
use crate::{
    equalizer::{self, DeviceEqProfile, EqualizerSettings, ParametricEqSettings},
    settings, CoreConfig, LekisCore, PlatformServices,
};

fn test_dir(name: &str) -> std::path::PathBuf {
    static SEQ: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);
    let dir = std::env::temp_dir().join(format!(
        "lekis-playback-svc-{name}-{}-{}",
        std::process::id(),
        SEQ.fetch_add(1, std::sync::atomic::Ordering::Relaxed)
    ));
    let _ = std::fs::remove_dir_all(&dir);
    std::fs::create_dir_all(&dir).expect("mkdir");
    dir
}

#[test]
fn queue_from_rows_skips_placeholders_and_clamps_start() {
    assert_eq!(queue_from_rows(vec![], 0), None);
    assert_eq!(queue_from_rows(vec![None, None], 0), None);

    let rows = vec![Some(TrackId(1)), None, Some(TrackId(2)), Some(TrackId(3))];
    assert_eq!(
        queue_from_rows(rows.clone(), 0),
        Some((vec![TrackId(1), TrackId(2), TrackId(3)], 0))
    );
    // Pointing at placeholder row 1 lands on the following playable track (index 1).
    assert_eq!(
        queue_from_rows(rows.clone(), 1),
        Some((vec![TrackId(1), TrackId(2), TrackId(3)], 1))
    );
    // Out-of-bounds start clamps to last track.
    assert_eq!(
        queue_from_rows(rows, 99),
        Some((vec![TrackId(1), TrackId(2), TrackId(3)], 2))
    );
}

#[tokio::test]
async fn peq_autoeq_device_profiles_and_dsp_controls_work_end_to_end() -> Result<()> {
    let dir = test_dir("dsp");
    let core = LekisCore::new(CoreConfig::for_tests(&dir), PlatformServices::in_memory())?;

    // 10-band GEQ sanitization + persistence.
    core.set_equalizer(EqualizerSettings {
        enabled: true,
        preamp_db: 50.0,
        bands_db: vec![-99.0, 99.0],
        preset: Some("  ".into()),
    })
    .await?;
    let geq = core.equalizer().await?;
    assert!(geq.enabled);
    assert_eq!(geq.preamp_db, 12.0);
    assert_eq!(geq.bands_db.len(), 10);
    assert_eq!(geq.bands_db[0], -12.0);
    assert_eq!(geq.bands_db[1], 12.0);
    assert_eq!(geq.preset, None);

    // AutoEQ ParametricEQ.txt import & invalid input rejection.
    let autoeq = "Preamp: -5.2 dB\nFilter 1: ON PK Fc 1000 Hz Gain 3.0 dB Q 1.41\nFilter 2: ON LSC Fc 105 Hz Gain 4.0 dB Q 0.71";
    let peq = core
        .import_autoeq_parametric_eq(autoeq.into(), Some("HD 600".into()))
        .await?;
    assert!(peq.enabled);
    assert_eq!(peq.filters.len(), 2);
    assert_eq!(peq.name.as_deref(), Some("HD 600"));
    assert_eq!(core.parametric_eq().await?, peq);

    assert!(core
        .import_autoeq_parametric_eq("not valid autoeq".into(), None)
        .await
        .is_err());

    // Per-device EQ profiles validation, save, apply (hit/miss), and remove.
    let bad_profile = DeviceEqProfile {
        device_id: "   ".into(),
        device_name: "Empty".into(),
        graphic: geq.clone(),
        parametric: peq.clone(),
    };
    assert_eq!(
        core.set_device_eq_profile(bad_profile)
            .await
            .unwrap_err()
            .code,
        ErrorCode::InvalidArgument
    );

    let dac_profile = DeviceEqProfile {
        device_id: "dac:usb-1".into(),
        device_name: "USB DAC".into(),
        graphic: geq,
        parametric: peq,
    };
    core.set_device_eq_profile(dac_profile.clone()).await?;
    assert_eq!(core.device_eq_profiles().await?.len(), 1);
    assert!(
        core.apply_device_eq_profile(Some("dac:usb-1".into()))
            .await?
    );
    assert!(!core.apply_device_eq_profile(Some("unknown".into())).await?);
    core.remove_device_eq_profile("dac:usb-1".into()).await?;
    assert!(core.device_eq_profiles().await?.is_empty());

    // Audiophile DSP controls + 64-band FFT spectrum snapshot.
    core.set_pitch_semitones(2.5)?;
    core.set_crossfeed(true, 700.0, 4.5)?;
    core.set_balance(-0.25)?;
    core.set_dop_enabled(true)?;
    core.set_ab_loop(Some(1_000), Some(5_000))?;
    core.set_playback_speed(1.5).await?;
    core.set_skip_silence(true).await?;
    assert_eq!(
        core.get_setting(crate::settings::PLAYBACK_SPEED.into())
            .await?
            .as_deref(),
        Some("1.50")
    );

    let spectrum = core.audio_spectrum();
    assert_eq!(spectrum.bands.len(), lekis_playback::SPECTRUM_BANDS);
    assert!(spectrum.sample_rate > 0);

    // Validation guards.
    assert_eq!(
        core.radio_play(vec![], 0).await.unwrap_err().code,
        ErrorCode::InvalidArgument
    );
    assert_eq!(
        core.play_local_files(vec![]).await.unwrap_err().code,
        ErrorCode::InvalidArgument
    );

    let _ = std::fs::remove_dir_all(&dir);
    Ok(())
}

/// Issue #22：`add_context_to_queue` 与 `play_context_next` 解析 `FolderSubtree` 并按预期顺序入队。
#[tokio::test]
async fn context_queue_append_and_play_next_work_for_folder_subtrees() -> Result<()> {
    use lekis_library::{ScannedFile, ScannedTags};

    let dir = test_dir("ctx-queue");
    let core = LekisCore::new(CoreConfig::for_tests(&dir), PlatformServices::in_memory())?;
    let src = core
        .add_source(SourceConfig {
            id: None,
            kind: SourceKind::Local,
            name: "Music".into(),
            addresses: vec![dir.to_string_lossy().into_owned()],
            root_path: dir.to_string_lossy().into_owned(),
            credential_ref: None,
            options: Default::default(),
            enabled: true,
        })
        .await?;

    let mk = |path: &str, title: &str| ScannedFile {
        source_id: src,
        path: path.into(),
        size: 1_000,
        mtime_ms: 1,
        tags: ScannedTags {
            title: title.into(),
            artists: vec!["Artist".into()],
            album: Some("Alb".into()),
            ..Default::default()
        },
    };
    core.services
        .library
        .upsert_scanned(vec![
            mk("Seed/01.flac", "Seed"),
            mk("Parent/Sub1/01.flac", "Sub1"),
            mk("Parent/Sub2/01.flac", "Sub2"),
            mk("Next/A/01.flac", "NextA"),
            mk("Next/B/01.flac", "NextB"),
        ])
        .await?;

    // Empty subtree returns 0 and leaves queue untouched.
    let empty = core
        .add_context_to_queue(TrackContext::FolderSubtree {
            source_id: src,
            path: "DoesNotExist".into(),
        })
        .await?;
    assert_eq!(empty, 0);

    // Start with Seed in the queue.
    let started = core
        .play_context(
            TrackContext::FolderSubtree {
                source_id: src,
                path: "Seed".into(),
            },
            0,
        )
        .await?;
    assert_eq!(started, 1);

    // Append Parent subtree (nested Sub1 + Sub2) to tail.
    let appended = core
        .add_context_to_queue(TrackContext::FolderSubtree {
            source_id: src,
            path: "Parent".into(),
        })
        .await?;
    assert_eq!(appended, 2);

    // Insert Next subtree right after current (index 0).
    let inserted = core
        .play_context_next(TrackContext::FolderSubtree {
            source_id: src,
            path: "Next".into(),
        })
        .await?;
    assert_eq!(inserted, 2);

    // Wait briefly for engine to process queued commands.
    let deadline = std::time::Instant::now() + std::time::Duration::from_secs(2);
    while core.playback_snapshot().queue.len() < 5 && std::time::Instant::now() < deadline {
        tokio::time::sleep(std::time::Duration::from_millis(10)).await;
    }
    let items = core.queue_items(0, 20).await?;
    let titles: Vec<&str> = items.iter().map(|r| r.title.as_str()).collect();
    assert_eq!(titles, ["Seed", "NextA", "NextB", "Sub1", "Sub2"]);

    let _ = std::fs::remove_dir_all(&dir);
    Ok(())
}

/// Issue #25：WebDAV 嵌套子文件夹超过 30 首与 500 首分页上限时，
/// `play_context`、`play_context_next` 与 `add_context_to_queue` 必须把全部曲目入队。
#[tokio::test]
async fn play_context_folder_subtree_queues_all_tracks_past_30_and_500() -> Result<()> {
    use lekis_library::{ScannedFile, ScannedTags};

    let dir = test_dir("ctx-queue-550");
    let core = LekisCore::new(CoreConfig::for_tests(&dir), PlatformServices::in_memory())?;
    let src = core
        .add_source(SourceConfig {
            id: None,
            kind: SourceKind::WebDav,
            name: "WebDAV".into(),
            addresses: vec!["https://example.invalid/dav".into()],
            root_path: String::new(),
            credential_ref: None,
            options: Default::default(),
            enabled: true,
        })
        .await?;

    let total = 550usize;
    let files: Vec<ScannedFile> = (0..total)
        .map(|i| ScannedFile {
            source_id: src,
            path: format!(
                "Root/Sub{:02}/Child{:02}/{:03}.flac",
                i / 50,
                (i / 10) % 5,
                i
            ),
            size: 1_000,
            mtime_ms: 1,
            tags: ScannedTags {
                title: format!("T{i:03}"),
                artists: vec!["Artist".into()],
                album: Some("Alb".into()),
                ..Default::default()
            },
        })
        .collect();
    core.services.library.upsert_scanned(files).await?;

    let ctx = TrackContext::FolderSubtree {
        source_id: src,
        path: "Root".into(),
    };
    let started = core.play_context(ctx.clone(), 0).await?;
    assert_eq!(started, total as u32);

    let deadline = std::time::Instant::now() + std::time::Duration::from_secs(2);
    while core.playback_snapshot().queue.len() < total && std::time::Instant::now() < deadline {
        tokio::time::sleep(std::time::Duration::from_millis(10)).await;
    }
    assert_eq!(core.playback_snapshot().queue.len(), total);

    let appended = core.add_context_to_queue(ctx.clone()).await?;
    assert_eq!(appended, total as u32);
    let inserted = core.play_context_next(ctx).await?;
    assert_eq!(inserted, total as u32);

    let expected = total * 3;
    let deadline = std::time::Instant::now() + std::time::Duration::from_secs(2);
    while core.playback_snapshot().queue.len() < expected && std::time::Instant::now() < deadline {
        tokio::time::sleep(std::time::Duration::from_millis(10)).await;
    }
    assert_eq!(core.playback_snapshot().queue.len(), expected);

    let _ = std::fs::remove_dir_all(&dir);
    Ok(())
}

/// Bug #2：重启恢复设置时保留非 1.0 倍速（不被紧随其后的 `skip_silence` 覆盖回 1.0），
/// 并恢复 PEQ、Crossfeed、Balance、DoP、Pitch 与 Autoplay。
#[tokio::test]
async fn startup_restore_preserves_speed_with_skip_silence_and_restores_all_dsp_settings(
) -> Result<()> {
    let dir = test_dir("startup-restore");
    {
        let core1 = LekisCore::new(CoreConfig::for_tests(&dir), PlatformServices::in_memory())?;
        core1.set_playback_speed(1.75).await?;
        core1.set_skip_silence(false).await?;
        core1
            .import_autoeq_parametric_eq(
                "Preamp: -3.5 dB\nFilter 1: ON PK Fc 1000 Hz Gain 2.5 dB Q 1.41".into(),
                Some("Studio".into()),
            )
            .await?;
        core1
            .set_setting(settings::CROSSFEED_ENABLED.into(), "true".into())
            .await?;
        core1
            .set_setting(settings::CROSSFEED_PRESET.into(), "jmeier".into())
            .await?;
        core1
            .set_setting(settings::BALANCE.into(), "-0.35".into())
            .await?;
        core1
            .set_setting(settings::DOP_ENABLED.into(), "true".into())
            .await?;
        core1
            .set_setting(settings::PITCH_SEMITONES.into(), "3.5".into())
            .await?;
        core1.set_autoplay_enabled(true).await?;
    }

    // Cold restart against the exact same data_dir.
    let core2 = LekisCore::new(CoreConfig::for_tests(&dir), PlatformServices::in_memory())?;
    let deadline = std::time::Instant::now() + std::time::Duration::from_secs(3);
    while std::time::Instant::now() < deadline {
        let snap = core2.playback_snapshot();
        let fx = core2.services.engine.dsp_fx();
        if (snap.playback_speed - 1.75).abs() < 1e-3
            && core2.autoplay_enabled()
            && fx.dop_enabled()
            && fx.crossfeed_enabled()
            && core2.services.eq.peq_settings().enabled
        {
            break;
        }
        tokio::time::sleep(std::time::Duration::from_millis(15)).await;
    }

    let snap = core2.playback_snapshot();
    assert!(
        (snap.playback_speed - 1.75).abs() < 1e-3,
        "expected restored speed 1.75, got {}",
        snap.playback_speed
    );
    assert!(!snap.skip_silence);

    let peq = core2.services.eq.peq_settings();
    assert!(peq.enabled, "PEQ must be restored on startup");
    assert!((peq.preamp_db - (-3.5)).abs() < 1e-3);
    assert_eq!(peq.filters.len(), 1);

    let fx = core2.services.engine.dsp_fx();
    assert!(fx.crossfeed_enabled(), "Crossfeed must be restored");
    assert!((fx.crossfeed_cutoff_hz() - 650.0).abs() < 1e-3);
    assert!((fx.crossfeed_feed_db() - 9.5).abs() < 1e-3);
    assert!((fx.balance() - (-0.35)).abs() < 1e-3);
    assert!(fx.dop_enabled(), "DoP must be restored");
    assert!((core2.services.engine.pitch_semitones() - 3.5).abs() < 1e-3);
    assert!(core2.autoplay_enabled(), "Autoplay must be restored");

    // Also test speed + skip_silence=true together.
    core2.set_playback_speed(1.5).await?;
    core2.set_skip_silence(true).await?;
    let deadline2 = std::time::Instant::now() + std::time::Duration::from_secs(2);
    while std::time::Instant::now() < deadline2 {
        let s = core2.playback_snapshot();
        if (s.playback_speed - 1.5).abs() < 1e-3 && s.skip_silence {
            break;
        }
        tokio::time::sleep(std::time::Duration::from_millis(10)).await;
    }
    let s = core2.playback_snapshot();
    assert!((s.playback_speed - 1.5).abs() < 1e-3);
    assert!(s.skip_silence);

    let _ = std::fs::remove_dir_all(&dir);
    Ok(())
}

/// Bug #8：System Default（`None` / `""`）与 `"__system_default__"` 键规范化后，
/// 系统默认输出的专属 EQ 配置能够立即生效、自动加载并在删除后回退全局 EQ。
#[tokio::test]
async fn system_default_device_eq_profile_applies_and_reverts_cleanly() -> Result<()> {
    let dir = test_dir("sys-default-eq");
    let core = LekisCore::new(CoreConfig::for_tests(&dir), PlatformServices::in_memory())?;

    // Global EQ: disabled, preamp 0.0.
    core.set_equalizer(EqualizerSettings {
        enabled: false,
        preamp_db: 0.0,
        bands_db: vec![0.0; 10],
        preset: None,
    })
    .await?;
    assert!(!core.services.eq.settings().enabled);

    // Save a per-device profile keyed under "__system_default__" while current device is None.
    let sys_geq = EqualizerSettings {
        enabled: true,
        preamp_db: -2.0,
        bands_db: vec![3.0, 2.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.0, 2.0],
        preset: None,
    };
    let sys_profile = DeviceEqProfile {
        device_id: equalizer::SYSTEM_DEFAULT_DEVICE_EQ_ID.into(),
        device_name: "System Default".into(),
        graphic: sys_geq,
        parametric: ParametricEqSettings::default(),
    };
    core.set_device_eq_profile(sys_profile).await?;

    // Because current output_device is None (System Default), it must have applied immediately.
    let active = core.services.eq.settings();
    assert!(
        active.enabled,
        "System Default profile should apply immediately"
    );
    assert!((active.preamp_db - (-2.0)).abs() < 1e-3);

    // Applying with None, empty string, or "__system_default__" all hit the profile.
    assert!(core.apply_device_eq_profile(None).await?);
    assert!(core.apply_device_eq_profile(Some("  ".into())).await?);
    assert!(
        core.apply_device_eq_profile(Some(equalizer::SYSTEM_DEFAULT_DEVICE_EQ_ID.into()))
            .await?
    );

    // Switching to an unknown device misses and restores global (disabled) EQ.
    assert!(
        !core
            .apply_device_eq_profile(Some("bt:headphones".into()))
            .await?
    );
    assert!(!core.services.eq.settings().enabled);

    // Switching back to System Default (None) hits and re-applies the profile.
    assert!(core.apply_device_eq_profile(None).await?);
    assert!(core.services.eq.settings().enabled);

    // Removing "__system_default__" while current device is None reverts to global EQ.
    core.remove_device_eq_profile(equalizer::SYSTEM_DEFAULT_DEVICE_EQ_ID.into())
        .await?;
    assert!(!core.services.eq.settings().enabled);
    assert!(!core.apply_device_eq_profile(None).await?);

    let _ = std::fs::remove_dir_all(&dir);
    Ok(())
}

/// Autoplay：开关持久化与队尾自动追加推荐曲目端到端验证。
#[tokio::test]
async fn autoplay_setting_persists_and_appends_candidates_near_queue_end() -> Result<()> {
    use lekis_library::{ScannedFile, ScannedTags};

    let dir = test_dir("autoplay-e2e");
    let core = LekisCore::new(CoreConfig::for_tests(&dir), PlatformServices::in_memory())?;
    assert!(!core.autoplay_enabled());

    let src = core
        .add_source(SourceConfig {
            id: None,
            kind: SourceKind::Local,
            name: "RadioLib".into(),
            addresses: vec![dir.to_string_lossy().into_owned()],
            root_path: dir.to_string_lossy().into_owned(),
            credential_ref: None,
            options: Default::default(),
            enabled: true,
        })
        .await?;

    let mut files = Vec::new();
    for i in 0..15 {
        files.push(ScannedFile {
            source_id: src,
            path: format!("Rock/Track{i:02}.flac"),
            size: 1_000,
            mtime_ms: 1,
            tags: ScannedTags {
                title: format!("Track {i:02}"),
                artists: vec![format!("Band {}", i % 5)],
                album: Some(format!("Album {i}")),
                genres: vec!["Rock".into()],
                year: Some(2000 + (i % 5)),
                ..Default::default()
            },
        });
    }
    core.services.library.upsert_scanned(files).await?;
    let first_id = core
        .services
        .library
        .folder_subtree_track_ids(src, "Rock", 0, 1)
        .await?[0];

    core.set_autoplay_enabled(true).await?;
    assert!(core.autoplay_enabled());
    assert_eq!(
        core.get_setting(settings::AUTOPLAY_ENABLED.into())
            .await?
            .as_deref(),
        Some("true")
    );

    // Starting a 1-track queue puts remaining == 0 (<= 1), triggering autoplay to append up to 10 tracks.
    core.play_tracks(vec![first_id], 0)?;
    let deadline = std::time::Instant::now() + std::time::Duration::from_secs(3);
    while core.playback_snapshot().queue.len() <= 1 && std::time::Instant::now() < deadline {
        tokio::time::sleep(std::time::Duration::from_millis(20)).await;
    }
    let q = core.playback_snapshot().queue;
    assert!(
        q.len() > 1 && q.len() <= 11,
        "expected autoplay to append 1..=10 tracks, got queue len {}",
        q.len()
    );
    assert_eq!(q[0], first_id);

    core.set_autoplay_enabled(false).await?;
    assert!(!core.autoplay_enabled());

    let _ = std::fs::remove_dir_all(&dir);
    Ok(())
}

/// 验证实时人声消减（`vocal_reduction` / `set_vocal_reduction`）与信号路径遥测（`signal_path`）
/// 在 `lekis-core` 中的端到端透传、钳制与不持久化语义。
#[tokio::test]
async fn vocal_reduction_and_signal_path_roundtrip_without_persisting() -> Result<()> {
    let dir = test_dir("vocal-signal-path");
    {
        let core = LekisCore::new(CoreConfig::for_tests(&dir), PlatformServices::in_memory())?;
        assert_eq!(core.vocal_reduction(), 0.0);

        // Clamps values above 1.0 and below 0.0, and maps NaN to 0.0.
        core.set_vocal_reduction(1.5)?;
        let deadline = std::time::Instant::now() + std::time::Duration::from_secs(2);
        while (core.vocal_reduction() - 1.0).abs() > 1e-6 && std::time::Instant::now() < deadline {
            tokio::time::sleep(std::time::Duration::from_millis(10)).await;
        }
        assert!((core.vocal_reduction() - 1.0).abs() < 1e-6);

        core.set_vocal_reduction(0.65)?;
        let deadline = std::time::Instant::now() + std::time::Duration::from_secs(2);
        while (core.vocal_reduction() - 0.65).abs() > 1e-6 && std::time::Instant::now() < deadline {
            tokio::time::sleep(std::time::Duration::from_millis(10)).await;
        }
        assert!((core.vocal_reduction() - 0.65).abs() < 1e-6);

        let path = core.signal_path();
        assert_eq!(path.output_mode, "shared");
        assert!(!path.is_bit_perfect);
        assert!((path.vocal_reduction - 0.65).abs() < 1e-6);

        core.set_vocal_reduction(f32::NAN)?;
        let deadline = std::time::Instant::now() + std::time::Duration::from_secs(2);
        while core.vocal_reduction().abs() > 1e-6 && std::time::Instant::now() < deadline {
            tokio::time::sleep(std::time::Duration::from_millis(10)).await;
        }
        assert_eq!(core.vocal_reduction(), 0.0);

        // Set non-zero right before dropping to confirm it does NOT persist across restarts.
        core.set_vocal_reduction(0.8)?;
        let deadline = std::time::Instant::now() + std::time::Duration::from_secs(2);
        while (core.vocal_reduction() - 0.8).abs() > 1e-6 && std::time::Instant::now() < deadline {
            tokio::time::sleep(std::time::Duration::from_millis(10)).await;
        }
    }

    let core_restarted =
        LekisCore::new(CoreConfig::for_tests(&dir), PlatformServices::in_memory())?;
    tokio::time::sleep(std::time::Duration::from_millis(50)).await;
    assert_eq!(
        core_restarted.vocal_reduction(),
        0.0,
        "vocal reduction must reset to 0.0 on restart"
    );
    assert_eq!(core_restarted.signal_path().vocal_reduction, 0.0);

    let _ = std::fs::remove_dir_all(&dir);
    Ok(())
}

#[tokio::test]
async fn remove_and_clear_play_history_update_recent_and_emit_user_state_event() -> Result<()> {
    let dir = test_dir("play-history-hygiene");
    let core = LekisCore::new(CoreConfig::for_tests(&dir), PlatformServices::in_memory())?;

    let source = core
        .add_source(SourceConfig {
            id: None,
            kind: SourceKind::Local,
            name: "local".into(),
            addresses: vec![dir.to_string_lossy().into_owned()],
            root_path: dir.to_string_lossy().into_owned(),
            credential_ref: None,
            options: Default::default(),
            enabled: true,
        })
        .await?;

    core.services
        .library
        .upsert_scanned(vec![
            lekis_library::ScannedFile {
                source_id: source,
                path: "a.flac".into(),
                size: 100,
                mtime_ms: 1,
                tags: lekis_library::ScannedTags {
                    title: "Alpha".into(),
                    artists: vec!["Artist".into()],
                    duration_ms: 120_000,
                    ..Default::default()
                },
            },
            lekis_library::ScannedFile {
                source_id: source,
                path: "b.flac".into(),
                size: 100,
                mtime_ms: 2,
                tags: lekis_library::ScannedTags {
                    title: "Beta".into(),
                    artists: vec!["Artist".into()],
                    duration_ms: 120_000,
                    ..Default::default()
                },
            },
        ])
        .await?;

    let tracks = core
        .list_tracks(TrackQuery {
            sort: TrackSort::Title,
            offset: 0,
            limit: 10,
        })
        .await?;
    assert_eq!(tracks.len(), 2);
    let a = tracks[0].id;
    let b = tracks[1].id;

    core.set_loved(a, true).await?;
    core.record_play(a, 60_000).await?;
    core.record_play(b, 60_000).await?;
    assert_eq!(core.recently_played(10).await?.len(), 2);

    let seen = Arc::new(std::sync::Mutex::new(Vec::<CoreEvent>::new()));
    struct Collector(Arc<std::sync::Mutex<Vec<CoreEvent>>>);
    impl crate::EventListener for Collector {
        fn on_event(&self, event: CoreEvent) {
            if let Ok(mut g) = self.0.lock() {
                g.push(event);
            }
        }
    }
    core.services.events.add(Arc::new(Collector(seen.clone())));

    core.remove_play_history_track(a).await?;
    let after_remove = core.recently_played(10).await?;
    assert_eq!(after_remove.len(), 1);
    assert_eq!(after_remove[0].id, b);
    assert_eq!(core.loved_tracks(0, 10).await?.len(), 1);

    core.clear_play_history().await?;
    assert!(core.recently_played(10).await?.is_empty());
    assert_eq!(core.loved_tracks(0, 10).await?.len(), 1);

    let user_state_events = seen
        .lock()
        .unwrap()
        .iter()
        .filter(|e| {
            matches!(
                e,
                CoreEvent::LibraryChanged {
                    scope: LibraryScope::UserState
                }
            )
        })
        .count();
    assert!(user_state_events >= 2);

    drop(core);
    let _ = std::fs::remove_dir_all(&dir);
    Ok(())
}

#[tokio::test]
async fn auto_skip_unplayable_emits_track_skipped_event_with_title_and_honors_setting() -> Result<()>
{
    let dir = test_dir("auto-skip-core");
    let core = LekisCore::new(CoreConfig::for_tests(&dir), PlatformServices::in_memory())?;

    let source = core
        .add_source(SourceConfig {
            id: None,
            kind: SourceKind::Local,
            name: "local".into(),
            addresses: vec![dir.to_string_lossy().into_owned()],
            root_path: dir.to_string_lossy().into_owned(),
            credential_ref: None,
            options: Default::default(),
            enabled: true,
        })
        .await?;

    // Both files are missing on disk, so Track 1 fails and auto-skips to Track 2, emitting TrackSkipped with Track 1's title.
    core.services
        .library
        .upsert_scanned(vec![
            lekis_library::ScannedFile {
                source_id: source,
                path: "missing_1.flac".into(),
                size: 100,
                mtime_ms: 1,
                tags: lekis_library::ScannedTags {
                    title: "Missing First Track".into(),
                    artists: vec!["Artist".into()],
                    duration_ms: 120_000,
                    ..Default::default()
                },
            },
            lekis_library::ScannedFile {
                source_id: source,
                path: "missing_2.flac".into(),
                size: 100,
                mtime_ms: 2,
                tags: lekis_library::ScannedTags {
                    title: "Missing Second Track".into(),
                    artists: vec!["Artist".into()],
                    duration_ms: 120_000,
                    ..Default::default()
                },
            },
        ])
        .await?;

    let tracks = core
        .list_tracks(TrackQuery {
            sort: TrackSort::Title,
            offset: 0,
            limit: 10,
        })
        .await?;
    assert_eq!(tracks.len(), 2);
    let first_id = tracks[0].id;
    let second_id = tracks[1].id;

    let seen = Arc::new(std::sync::Mutex::new(Vec::<CoreEvent>::new()));
    struct Collector(Arc<std::sync::Mutex<Vec<CoreEvent>>>);
    impl crate::EventListener for Collector {
        fn on_event(&self, event: CoreEvent) {
            if let Ok(mut g) = self.0.lock() {
                g.push(event);
            }
        }
    }
    core.services.events.add(Arc::new(Collector(seen.clone())));

    core.play_tracks(vec![first_id, second_id], 0)?;
    let deadline = std::time::Instant::now() + std::time::Duration::from_secs(3);
    while std::time::Instant::now() < deadline {
        let has_skip = seen.lock().unwrap().iter().any(|e| {
            matches!(
                e,
                CoreEvent::TrackSkipped { track_id, title, .. }
                    if *track_id == first_id && title == "Missing First Track"
            )
        });
        if has_skip {
            break;
        }
        tokio::time::sleep(std::time::Duration::from_millis(20)).await;
    }
    assert!(
        seen.lock().unwrap().iter().any(|e| {
            matches!(
                e,
                CoreEvent::TrackSkipped { track_id, title, reason }
                    if *track_id == first_id
                        && title == "Missing First Track"
                        && !reason.is_empty()
            )
        }),
        "expected TrackSkipped event with track title and non-empty reason"
    );

    // Disabling `playback.auto_skip_unplayable` prevents emitting TrackSkipped.
    core.set_setting(crate::settings::AUTO_SKIP_UNPLAYABLE.into(), "false".into())
        .await?;
    seen.lock().unwrap().clear();
    core.play_tracks(vec![first_id, second_id], 0)?;
    tokio::time::sleep(std::time::Duration::from_millis(200)).await;
    assert!(
        !seen
            .lock()
            .unwrap()
            .iter()
            .any(|e| matches!(e, CoreEvent::TrackSkipped { .. })),
        "auto-skip disabled should not emit TrackSkipped"
    );

    drop(core);
    let _ = std::fs::remove_dir_all(&dir);
    Ok(())
}
