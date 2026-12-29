//! Wave 2 end-to-end Rust integration tests exercising real `LekisCore` + SQLite + local temp files.
//!
//! Covers:
//! 1. Scoped library browsing (`list_artists_by_source`, `list_genres_by_source`, `list_loved_tracks_by_source`)
//! 2. Sync HLC conflict protection + `SYN-05` segmented compaction + `SYN-07` E2EE round-trip across two devices
//! 3. Smart playlist `.nsp` new operators (`inTheLast`, `startsWith`, `endsWith`, `inPlaylist`, `limitPercent`)
//! 4. PEQ + AutoEQ import + per-device EQ persistence & recall across restarts
//! 5. Plugin dirty-flag storage + `host.crypto` + binary HTTP + capabilities (`Artwork`/`Scrobble`/`Metadata`)
//! 6. Native Opus decode & spectral fake-lossless verification on generated test audio buffers

#![allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]

use axum::{
    body::Bytes,
    routing::{get, post},
    Json, Router,
};
use lekis_core::{
    equalizer::{DeviceEqProfile, ParametricEqFilterKind},
    plugins::{PluginManager, PluginScrobbleEvent, PluginScrobbleKind},
    CoreConfig, CredentialStore, EqualizerSettings, EventListener, LekisCore,
    MemoryCredentialStore, PlatformServices,
};
use lekis_enrich::TrackHint;
use lekis_library::{Library, RemoteTrackRow, ScannedFile, ScannedTags, SmartRules};
use lekis_playback::{
    open_decoder, MediaLocation, MediaSource, NativeSampleFormat, PcmFormat,
    NATIVE_OPUS_DECODE_SUPPORTED,
};
use lekis_sync::{merge, CompactionConfig, EntityKind, Hlc, NasFolderChannel, SyncChannel, SyncOp};
use lekis_types::{
    AudioProps, Codec, CoreEvent, ErrorCode, SourceConfig, SourceId, SourceKind, TrackId,
    TrackQuery, TrackSort, TrackSourceScope,
};
use lekis_vfs::LocalVfs;
use serde_json::json;
use std::collections::BTreeMap;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU32, Ordering};
use std::sync::Arc;
use tokio::net::TcpListener;
use tokio::sync::mpsc;

static NEXT_TEMP_ID: AtomicU32 = AtomicU32::new(0);

fn temp_root(tag: &str) -> PathBuf {
    let n = NEXT_TEMP_ID.fetch_add(1, Ordering::SeqCst);
    let dir =
        std::env::temp_dir().join(format!("lekis-wave2-e2e-{tag}-{}-{n}", std::process::id()));
    let _ = std::fs::remove_dir_all(&dir);
    std::fs::create_dir_all(&dir).unwrap();
    dir
}

struct ChanListener(mpsc::UnboundedSender<CoreEvent>);
impl EventListener for ChanListener {
    fn on_event(&self, event: CoreEvent) {
        let _ = self.0.send(event);
    }
}

async fn wait_scan_done(
    core: &LekisCore,
    rx: &mut mpsc::UnboundedReceiver<CoreEvent>,
    source_id: SourceId,
) {
    core.start_scan(source_id).await.unwrap();
    let deadline = tokio::time::Instant::now() + std::time::Duration::from_secs(10);
    loop {
        let left = deadline.saturating_duration_since(tokio::time::Instant::now());
        let ev = tokio::time::timeout(left, rx.recv())
            .await
            .expect("scan timed out")
            .unwrap();
        match ev {
            CoreEvent::ScanFinished { source_id: s, .. } if s == source_id => break,
            CoreEvent::ScanFailed {
                source_id: s,
                detail,
                ..
            } if s == source_id => panic!("scan failed: {detail}"),
            _ => {}
        }
    }
}

/// Write a valid 44.1 kHz 16-bit stereo PCM WAV containing a sum of cosine/sine tones,
/// optionally appending a RIFF `LIST`/`INFO` chunk with title/artist/album/genre tags.
fn write_multitone_wav(
    path: &Path,
    sample_rate: u32,
    duration_ms: u32,
    freqs_hz: &[f64],
    riff_info: Option<(&str, &str, &str, &str)>,
) {
    let channels: u16 = 2;
    let bits_per_sample: u16 = 16;
    let total_frames = (u64::from(sample_rate) * u64::from(duration_ms) / 1000) as usize;
    let data_bytes = (total_frames * usize::from(channels) * 2) as u32;
    let byte_rate = sample_rate * u32::from(channels) * u32::from(bits_per_sample / 8);
    let block_align = channels * (bits_per_sample / 8);

    let mut info_chunk = Vec::new();
    if let Some((title, artist, album, genre)) = riff_info {
        let mut list_body = Vec::new();
        list_body.extend_from_slice(b"INFO");
        for (fourcc, val) in [
            (b"INAM", title),
            (b"IART", artist),
            (b"IPRD", album),
            (b"IGNR", genre),
        ] {
            let mut bytes = val.as_bytes().to_vec();
            bytes.push(0); // NUL-terminated ASCII/UTF-8 string
            list_body.extend_from_slice(fourcc);
            list_body.extend_from_slice(&(bytes.len() as u32).to_le_bytes());
            list_body.extend_from_slice(&bytes);
            if bytes.len() % 2 == 1 {
                list_body.push(0); // RIFF word alignment
            }
        }
        info_chunk.extend_from_slice(b"LIST");
        info_chunk.extend_from_slice(&(list_body.len() as u32).to_le_bytes());
        info_chunk.extend_from_slice(&list_body);
    }

    let riff_size = 4 + (8 + 16) + (8 + data_bytes) + info_chunk.len() as u32;
    let mut buf = Vec::with_capacity(8 + riff_size as usize);
    buf.extend_from_slice(b"RIFF");
    buf.extend_from_slice(&riff_size.to_le_bytes());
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

    let scale = if freqs_hz.is_empty() {
        0.0
    } else {
        0.7 / (freqs_hz.len() as f64)
    };
    for i in 0..total_frames {
        let t = (i as f64) / f64::from(sample_rate);
        let mut sum = 0.0f64;
        for (idx, &f) in freqs_hz.iter().enumerate() {
            let phase = (idx as f64) * 0.37;
            sum += (2.0 * std::f64::consts::PI * f * t + phase).sin();
        }
        let q = ((sum * scale).clamp(-1.0, 1.0) * f64::from(i16::MAX)).round() as i16;
        buf.extend_from_slice(&q.to_le_bytes());
        buf.extend_from_slice(&q.to_le_bytes());
    }
    buf.extend_from_slice(&info_chunk);
    std::fs::write(path, buf).unwrap();
}

/// RFC 3533 Ogg CRC32 (unreversed polynomial 0x04C11DB7).
fn ogg_crc32(data: &[u8]) -> u32 {
    let mut crc = 0u32;
    for &byte in data {
        crc ^= u32::from(byte) << 24;
        for _ in 0..8 {
            if crc & 0x8000_0000 != 0 {
                crc = (crc << 1) ^ 0x04C1_1DB7;
            } else {
                crc <<= 1;
            }
        }
    }
    crc
}

fn make_ogg_page(
    header_type: u8,
    granule: u64,
    serial: u32,
    seq: u32,
    packets: &[&[u8]],
) -> Vec<u8> {
    let mut lacing = Vec::new();
    let mut body_len = 0usize;
    for pkt in packets {
        let mut rem = pkt.len();
        while rem >= 255 {
            lacing.push(255u8);
            rem -= 255;
        }
        lacing.push(rem as u8);
        body_len += pkt.len();
    }
    let mut page = Vec::with_capacity(27 + lacing.len() + body_len);
    page.extend_from_slice(b"OggS");
    page.push(0);
    page.push(header_type);
    page.extend_from_slice(&granule.to_le_bytes());
    page.extend_from_slice(&serial.to_le_bytes());
    page.extend_from_slice(&seq.to_le_bytes());
    page.extend_from_slice(&0u32.to_le_bytes());
    page.push(lacing.len() as u8);
    page.extend_from_slice(&lacing);
    for pkt in packets {
        page.extend_from_slice(pkt);
    }
    let crc = ogg_crc32(&page);
    page[22..26].copy_from_slice(&crc.to_le_bytes());
    page
}

/// Build a valid RFC 7845 Ogg-Opus buffer containing `num_20ms_frames` 48 kHz stereo CELT-only frames.
fn build_valid_ogg_opus_buffer(num_20ms_frames: usize) -> Vec<u8> {
    const RATE: u32 = 48_000;
    const FRAME_SAMPLES: u64 = 960; // 20 ms @ 48 kHz
    const PRE_SKIP: u16 = 312;
    let serial = 0x51A0_2026u32;

    let mut head = Vec::with_capacity(19);
    head.extend_from_slice(b"OpusHead");
    head.push(1); // version
    head.push(2); // stereo
    head.extend_from_slice(&PRE_SKIP.to_le_bytes());
    head.extend_from_slice(&RATE.to_le_bytes());
    head.extend_from_slice(&0i16.to_le_bytes()); // output gain 0 dB
    head.push(0); // mapping family 0

    let mut tags = Vec::new();
    tags.extend_from_slice(b"OpusTags");
    let vendor = b"lekis-wave2-e2e";
    tags.extend_from_slice(&(vendor.len() as u32).to_le_bytes());
    tags.extend_from_slice(vendor);
    tags.extend_from_slice(&0u32.to_le_bytes());

    let mut out = Vec::new();
    out.extend_from_slice(&make_ogg_page(0x02, 0, serial, 0, &[&head]));
    out.extend_from_slice(&make_ogg_page(0x00, 0, serial, 1, &[&tags]));

    // RFC 6716 config 31 (CELT-only FB 20 ms, stereo, 1 frame): TOC = 0xFC.
    // CELT range decoder accepts any non-empty payload and produces finite 48 kHz stereo PCM.
    let celt_packet: [u8; 24] = [
        0xFC, 0x38, 0x91, 0x4A, 0x7E, 0x22, 0xC5, 0x10, 0x8B, 0x44, 0x6F, 0xA3, 0x19, 0xD2, 0x55,
        0x71, 0x30, 0xE8, 0x4C, 0x99, 0x2A, 0x61, 0xB0, 0x0F,
    ];
    let mut granule = 0u64;
    for (seq, idx) in (2u32..).zip(0..num_20ms_frames) {
        granule += FRAME_SAMPLES;
        let flags = if idx + 1 == num_20ms_frames {
            0x04
        } else {
            0x00
        };
        out.extend_from_slice(&make_ogg_page(flags, granule, serial, seq, &[&celt_packet]));
    }
    out
}

async fn spawn_mock_opensubsonic() -> (String, tokio::task::JoinHandle<()>) {
    let app = Router::new()
        .route(
            "/rest/ping.view",
            get(|| async {
                Json(json!({
                    "subsonic-response": { "status": "ok", "version": "1.16.1" }
                }))
            }),
        )
        .route(
            "/rest/search3.view",
            get(|| async {
                Json(json!({
                    "subsonic-response": {
                        "status": "ok",
                        "version": "1.16.1",
                        "searchResult3": {
                            "song": [
                                {
                                    "id": "sub-1",
                                    "title": "Server Jazz Night",
                                    "album": "Server Sessions",
                                    "artist": "Server Quartet",
                                    "artists": [{ "id": "ar-s1", "name": "Server Quartet" }],
                                    "duration": 210,
                                    "musicBrainzId": "mbid-server-jazz-1"
                                }
                            ]
                        }
                    }
                }))
            }),
        );
    let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
    let addr = listener.local_addr().unwrap();
    let handle = tokio::spawn(async move {
        let _ = axum::serve(listener, app).await;
    });
    (format!("http://{addr}"), handle)
}

// ============================================================================
// 1. Scoped library browsing (`list_artists_by_source`, `list_genres_by_source`,
//    `list_loved_tracks_by_source`)
// ============================================================================

#[tokio::test]
async fn scoped_library_browsing_by_source_artists_genres_and_loved() {
    let root = temp_root("scoped-browse");
    let local_dir = root.join("local_music");
    std::fs::create_dir_all(&local_dir).unwrap();
    write_multitone_wav(
        &local_dir.join("01. Local Dawn.wav"),
        44_100,
        400,
        &[440.0, 880.0],
        Some(("Local Dawn", "Local Artist A", "Local Album", "Ambient")),
    );
    write_multitone_wav(
        &local_dir.join("02. Local Dusk.wav"),
        44_100,
        400,
        &[520.0, 1040.0],
        Some(("Local Dusk", "Local Artist B", "Local Album", "Ambient")),
    );

    let (sub_url, sub_server) = spawn_mock_opensubsonic().await;
    let creds = Arc::new(MemoryCredentialStore::default());
    creds.set("sub-pass", "secret").unwrap();

    let core = LekisCore::with_runtime(
        CoreConfig::for_tests(&root),
        PlatformServices {
            credentials: creds.clone(),
        },
        tokio::runtime::Handle::current(),
    )
    .unwrap();
    let (tx, mut rx) = mpsc::unbounded_channel();
    core.add_listener(Arc::new(ChanListener(tx)));

    // 1) Local source scanned via real LekisCore::start_scan.
    let local_src = core
        .add_source(SourceConfig {
            id: None,
            kind: SourceKind::Local,
            name: "Local Disk".into(),
            addresses: vec![local_dir.to_string_lossy().into_owned()],
            root_path: local_dir.to_string_lossy().into_owned(),
            credential_ref: None,
            options: BTreeMap::new(),
            enabled: true,
        })
        .await
        .unwrap();
    wait_scan_done(&core, &mut rx, local_src).await;

    // 2) OpenSubsonic media server source scanned via real LekisCore::start_scan.
    let mut sub_opts = BTreeMap::new();
    sub_opts.insert("username".into(), "alice".into());
    let sub_src = core
        .add_source(SourceConfig {
            id: None,
            kind: SourceKind::OpenSubsonic,
            name: "Navidrome".into(),
            addresses: vec![sub_url],
            root_path: String::new(),
            credential_ref: Some("sub-pass".into()),
            options: sub_opts,
            enabled: true,
        })
        .await
        .unwrap();
    wait_scan_done(&core, &mut rx, sub_src).await;

    // 3) NAS (WebDAV) + Plugin sources seeded into the same SQLite DB with distinct artists & genres.
    let nas_src = core
        .add_source(SourceConfig {
            id: None,
            kind: SourceKind::WebDav,
            name: "Home NAS".into(),
            addresses: vec!["http://127.0.0.1:1/webdav".into()],
            root_path: "/music".into(),
            credential_ref: None,
            options: BTreeMap::new(),
            enabled: true,
        })
        .await
        .unwrap();
    let plugin_src = core
        .add_source(SourceConfig {
            id: None,
            kind: SourceKind::Plugin,
            name: "Scope Plugin".into(),
            addresses: vec!["plugin://dev.lekis.scope.plug".into()],
            root_path: "dev.lekis.scope.plug".into(),
            credential_ref: None,
            options: BTreeMap::new(),
            enabled: true,
        })
        .await
        .unwrap();

    let db = Library::open(&root.join("data").join("library.sqlite")).unwrap();
    db.upsert_scanned(vec![ScannedFile {
        source_id: nas_src,
        path: "nas/01. Synthwave.flac".into(),
        size: 8192,
        mtime_ms: 1,
        tags: ScannedTags {
            title: "NAS Synthwave".into(),
            artists: vec!["NAS Artist".into()],
            album: Some("NAS Tape".into()),
            genres: vec!["Synthwave".into()],
            duration_ms: 240_000,
            ..Default::default()
        },
    }])
    .await
    .unwrap();
    db.upsert_remote_tracks(
        plugin_src,
        vec![RemoteTrackRow {
            external_id: "plug-1".into(),
            title: "Plugin Cloud Drift".into(),
            artists: vec!["Cloud Artist".into()],
            album: Some("Cloud EP".into()),
            duration_ms: 195_000,
            quality_score: 500,
            ..Default::default()
        }],
    )
    .await
    .unwrap();

    // Love one Local track, one NAS track, and the Plugin track through LekisCore.
    let local_tracks = core
        .list_tracks_by_source(
            TrackSourceScope::Local,
            TrackQuery {
                sort: TrackSort::Title,
                offset: 0,
                limit: 20,
            },
        )
        .await
        .unwrap();
    assert_eq!(local_tracks.len(), 2);
    core.set_loved(local_tracks[0].id, true).await.unwrap();

    // TrackSourceScope::Nas includes network file shares (WebDAV) and media servers (OpenSubsonic).
    let nas_tracks = core
        .list_tracks_by_source(
            TrackSourceScope::Nas,
            TrackQuery {
                sort: TrackSort::Title,
                offset: 0,
                limit: 20,
            },
        )
        .await
        .unwrap();
    assert_eq!(nas_tracks.len(), 2);
    let nas_synth = nas_tracks
        .iter()
        .find(|t| t.title == "NAS Synthwave")
        .unwrap();
    core.set_loved(nas_synth.id, true).await.unwrap();

    let plugin_scope = TrackSourceScope::Plugin("dev.lekis.scope.plug".into());
    let plugin_tracks = core
        .list_tracks_by_source(
            plugin_scope.clone(),
            TrackQuery {
                sort: TrackSort::Title,
                offset: 0,
                limit: 20,
            },
        )
        .await
        .unwrap();
    assert_eq!(plugin_tracks.len(), 1);
    core.set_loved(plugin_tracks[0].id, true).await.unwrap();

    // Verify list_artists_by_source isolates each scope and paginates accurately.
    let local_artists_p1 = db
        .list_artists_by_source(TrackSourceScope::Local, 0, 1)
        .await
        .unwrap();
    let local_artists_p2 = db
        .list_artists_by_source(TrackSourceScope::Local, 1, 1)
        .await
        .unwrap();
    assert_eq!(local_artists_p1.len(), 1);
    assert_eq!(local_artists_p2.len(), 1);
    let local_artist_names: Vec<String> = local_artists_p1
        .into_iter()
        .chain(local_artists_p2)
        .map(|a| a.name)
        .collect();
    assert_eq!(local_artist_names, vec!["Local Artist A", "Local Artist B"]);

    let nas_artists: Vec<String> = db
        .list_artists_by_source(TrackSourceScope::Nas, 0, 20)
        .await
        .unwrap()
        .into_iter()
        .map(|a| a.name)
        .collect();
    assert_eq!(nas_artists, vec!["NAS Artist", "Server Quartet"]);

    let plugin_artists: Vec<String> = db
        .list_artists_by_source(plugin_scope.clone(), 0, 20)
        .await
        .unwrap()
        .into_iter()
        .map(|a| a.name)
        .collect();
    assert_eq!(plugin_artists, vec!["Cloud Artist"]);

    // Verify list_genres_by_source isolates genres per source.
    let local_genres = db
        .list_genres_by_source(TrackSourceScope::Local, 0, 20)
        .await
        .unwrap();
    assert_eq!(local_genres.len(), 1);
    assert_eq!(local_genres[0].name, "Ambient");
    assert_eq!(local_genres[0].track_count, 2);

    let nas_genres = db
        .list_genres_by_source(TrackSourceScope::Nas, 0, 20)
        .await
        .unwrap();
    assert_eq!(nas_genres.len(), 1);
    assert_eq!(nas_genres[0].name, "Synthwave");
    assert_eq!(nas_genres[0].track_count, 1);

    let plugin_genres = db
        .list_genres_by_source(plugin_scope.clone(), 0, 20)
        .await
        .unwrap();
    assert!(
        plugin_genres.is_empty(),
        "plugin scope must not leak genres from Local or Nas sources"
    );

    // Verify list_loved_tracks_by_source returns only loved tracks inside each scope.
    let loved_local = db
        .list_loved_tracks_by_source(TrackSourceScope::Local, 0, 20)
        .await
        .unwrap();
    assert_eq!(loved_local.len(), 1);
    assert_eq!(loved_local[0].id, local_tracks[0].id);

    let loved_nas = db
        .list_loved_tracks_by_source(TrackSourceScope::Nas, 0, 20)
        .await
        .unwrap();
    assert_eq!(loved_nas.len(), 1);
    assert_eq!(loved_nas[0].title, "NAS Synthwave");

    let loved_plugin = db
        .list_loved_tracks_by_source(plugin_scope, 0, 20)
        .await
        .unwrap();
    assert_eq!(loved_plugin.len(), 1);
    assert_eq!(loved_plugin[0].title, "Plugin Cloud Drift");

    sub_server.abort();
    drop(db);
    drop(core);
    let _ = std::fs::remove_dir_all(&root);
}

// ============================================================================
// 2. Sync HLC conflict protection + SYN-05 segmented compaction + SYN-07 E2EE
// ============================================================================

#[tokio::test]
async fn sync_hlc_conflict_protection_segmented_compaction_and_e2ee_roundtrip() {
    let root = temp_root("sync-hlc-e2ee");
    let share_plain = root.join("share_plain");
    let share_e2ee = root.join("share_e2ee");
    let music_dir = root.join("shared_music");
    let dev_a_dir = root.join("device_a");
    let dev_b_dir = root.join("device_b");
    for d in [
        &share_plain,
        &share_e2ee,
        &music_dir,
        &dev_a_dir,
        &dev_b_dir,
    ] {
        std::fs::create_dir_all(d).unwrap();
    }
    write_multitone_wav(
        &music_dir.join("01. Shared Song.wav"),
        44_100,
        400,
        &[440.0],
        Some(("Shared Song", "Duo", "Shared Album", "Pop")),
    );

    let core_a = LekisCore::with_runtime(
        CoreConfig::for_tests(&dev_a_dir),
        PlatformServices::in_memory(),
        tokio::runtime::Handle::current(),
    )
    .unwrap();
    let core_b = LekisCore::with_runtime(
        CoreConfig::for_tests(&dev_b_dir),
        PlatformServices::in_memory(),
        tokio::runtime::Handle::current(),
    )
    .unwrap();

    // Scan identical music folder on both devices so both share the exact same TrackUid.
    let (tx_a, mut rx_a) = mpsc::unbounded_channel();
    core_a.add_listener(Arc::new(ChanListener(tx_a)));
    let (tx_b, mut rx_b) = mpsc::unbounded_channel();
    core_b.add_listener(Arc::new(ChanListener(tx_b)));

    let src_cfg = SourceConfig {
        id: None,
        kind: SourceKind::Local,
        name: "Music".into(),
        addresses: vec![music_dir.to_string_lossy().into_owned()],
        root_path: music_dir.to_string_lossy().into_owned(),
        credential_ref: None,
        options: BTreeMap::new(),
        enabled: true,
    };
    let src_a = core_a.add_source(src_cfg.clone()).await.unwrap();
    let src_b = core_b.add_source(src_cfg).await.unwrap();
    wait_scan_done(&core_a, &mut rx_a, src_a).await;
    wait_scan_done(&core_b, &mut rx_b, src_b).await;

    let track_a = core_a
        .list_tracks(TrackQuery {
            sort: TrackSort::Title,
            offset: 0,
            limit: 10,
        })
        .await
        .unwrap()[0]
        .id;
    let track_b = core_b
        .list_tracks(TrackQuery {
            sort: TrackSort::Title,
            offset: 0,
            limit: 10,
        })
        .await
        .unwrap()[0]
        .id;
    let uid_b = core_b.get_track(track_b).await.unwrap().uid;
    assert_eq!(core_a.get_track(track_a).await.unwrap().uid, uid_b);

    // Part A: Real LekisCore::sync_now between two devices + stale HLC conflict protection.
    let share_vfs: Arc<dyn lekis_vfs::Vfs> = Arc::new(LocalVfs::new(&share_plain).unwrap());
    core_a.set_loved(track_a, true).await.unwrap();
    core_a.set_rating(track_a, 4).await.unwrap();
    let push_a = core_a.sync_now(share_vfs.clone()).await.unwrap();
    assert!(push_a.pushed >= 2);

    let pull_b = core_b.sync_now(share_vfs.clone()).await.unwrap();
    assert!(pull_b.pulled >= 2);
    let (_, state_b) = core_b.get_track_with_state(track_b).await.unwrap();
    assert!(state_b.loved);
    assert_eq!(state_b.rating, Some(4));

    // Device B updates rating to 5 locally and pushes.
    core_b.set_rating(track_b, 5).await.unwrap();
    let push_b = core_b.sync_now(share_vfs.clone()).await.unwrap();
    assert_eq!(push_b.pushed, 1);

    // Delayed third device injects older HLC ops (wall_ms = 1_000) trying to downgrade rating & unlove.
    let stale_channel = NasFolderChannel::new(share_vfs.clone(), "dev-stale");
    stale_channel
        .push(&[
            SyncOp {
                hlc: Hlc {
                    wall_ms: 1_000,
                    counter: 0,
                    device: "dev-stale".into(),
                },
                entity: EntityKind::TrackState,
                entity_id: uid_b.0.clone(),
                field: "loved".into(),
                value: Some(json!(false)),
            },
            SyncOp {
                hlc: Hlc {
                    wall_ms: 1_000,
                    counter: 1,
                    device: "dev-stale".into(),
                },
                entity: EntityKind::TrackState,
                entity_id: uid_b.0.clone(),
                field: "rating".into(),
                value: Some(json!(1)),
            },
        ])
        .await
        .unwrap();

    let after_stale = core_b.sync_now(share_vfs.clone()).await.unwrap();
    assert_eq!(after_stale.pulled, 2);
    assert_eq!(
        after_stale.applied, 0,
        "stale remote ops must not overwrite newer local HLC state"
    );
    let (_, protected) = core_b.get_track_with_state(track_b).await.unwrap();
    assert!(protected.loved);
    assert_eq!(protected.rating, Some(5));

    // Part B: SYN-05 segmented compaction + SYN-07 E2EE round-trip across two simulated devices.
    let e2ee_vfs: Arc<dyn lekis_vfs::Vfs> = Arc::new(LocalVfs::new(&share_e2ee).unwrap());
    let compaction_cfg = CompactionConfig {
        max_segments: 100, // manual compact below so we verify segment count directly
        max_total_bytes: 100 * 1024 * 1024,
        max_age_ms: 86_400_000,
    };
    let ch_a = NasFolderChannel::new(e2ee_vfs.clone(), "sim-dev-a")
        .with_passphrase("moon-e2ee-passphrase-2026")
        .unwrap()
        .with_compaction(compaction_cfg);
    assert!(ch_a.is_encrypted());

    // Push 5 encrypted segments overwriting the same setting/track fields + 2 append-only play events.
    for i in 1..=5i64 {
        let mut batch = vec![
            SyncOp {
                hlc: Hlc {
                    wall_ms: 10_000 + i * 100,
                    counter: 0,
                    device: "sim-dev-a".into(),
                },
                entity: EntityKind::Setting,
                entity_id: "secret.theme.key".into(),
                field: "value".into(),
                value: Some(json!(format!("secret-theme-value-{i}"))),
            },
            SyncOp {
                hlc: Hlc {
                    wall_ms: 10_000 + i * 100,
                    counter: 1,
                    device: "sim-dev-a".into(),
                },
                entity: EntityKind::TrackState,
                entity_id: "uid:e2ee-1".into(),
                field: "rating".into(),
                value: Some(json!(i)),
            },
        ];
        if i <= 2 {
            batch.push(SyncOp {
                hlc: Hlc {
                    wall_ms: 10_000 + i * 100,
                    counter: 2,
                    device: "sim-dev-a".into(),
                },
                entity: EntityKind::PlayEvent,
                entity_id: format!("evt-{i}"),
                field: "record".into(),
                value: Some(json!({"track_uid": "uid:e2ee-1", "ms_played": 180_000})),
            });
        }
        ch_a.push(&batch).await.unwrap();
    }

    // Verify on-disk encrypted segment files hide plaintext.
    let seg_dir = share_e2ee.join(".lekis").join("sync").join("sim-dev-a");
    let seg_files: Vec<PathBuf> = std::fs::read_dir(&seg_dir)
        .unwrap()
        .filter_map(|e| e.ok().map(|e| e.path()))
        .collect();
    assert_eq!(seg_files.len(), 5);
    for path in &seg_files {
        assert!(
            path.to_string_lossy().ends_with(".cbor.zst.enc"),
            "expected encrypted segment suffix, got {}",
            path.display()
        );
        let raw = std::fs::read(path).unwrap();
        assert!(
            !raw.windows(b"secret-theme-value".len())
                .any(|w| w == b"secret-theme-value"),
            "ciphertext must not leak plaintext"
        );
    }

    // Trigger SYN-05 compaction -> folds 5 segments into encrypted snapshot and deletes old segments.
    let report = ch_a.compact().await.unwrap();
    assert_eq!(report.compacted_segments, 5);
    assert_eq!(report.deleted_segments, 5);
    // 2 LWW final fields (setting + rating) + 2 append-only PlayEvents = 4 retained ops!
    assert_eq!(report.retained_ops, 4);

    let snap_path = seg_dir.join("snapshot.cbor.zst.enc");
    assert!(snap_path.is_file());
    let snap_raw = std::fs::read(&snap_path).unwrap();
    assert!(!snap_raw
        .windows(b"secret-theme-value".len())
        .any(|w| w == b"secret-theme-value"));

    // Push 1 post-compaction encrypted delta segment.
    ch_a.push(&[SyncOp {
        hlc: Hlc {
            wall_ms: 20_000,
            counter: 0,
            device: "sim-dev-a".into(),
        },
        entity: EntityKind::TrackState,
        entity_id: "uid:e2ee-1".into(),
        field: "loved".into(),
        value: Some(json!(true)),
    }])
    .await
    .unwrap();

    // Wrong passphrase fails to decrypt Device A's encrypted snapshot/segments.
    let wrong_b = NasFolderChannel::new(e2ee_vfs.clone(), "sim-dev-b")
        .with_passphrase("wrong-passphrase")
        .unwrap();
    assert!(wrong_b.pull(&[]).await.is_err());

    // Matching passphrase on Device B decrypts snapshot + post-compaction delta seamlessly.
    let ch_b = NasFolderChannel::new(e2ee_vfs, "sim-dev-b")
        .with_passphrase("moon-e2ee-passphrase-2026")
        .unwrap();
    let pulled = ch_b.pull(&[]).await.unwrap();
    assert_eq!(pulled.len(), 5);
    let merged = merge(pulled.iter());
    assert_eq!(
        merged[&(
            EntityKind::Setting,
            "secret.theme.key".into(),
            "value".into()
        )]
            .value,
        Some(json!("secret-theme-value-5"))
    );
    assert_eq!(
        merged[&(EntityKind::TrackState, "uid:e2ee-1".into(), "rating".into())].value,
        Some(json!(5))
    );
    assert_eq!(
        merged[&(EntityKind::TrackState, "uid:e2ee-1".into(), "loved".into())].value,
        Some(json!(true))
    );
    let play_event_count = pulled
        .iter()
        .filter(|op| op.entity == EntityKind::PlayEvent)
        .count();
    assert_eq!(play_event_count, 2);

    drop(core_a);
    drop(core_b);
    let _ = std::fs::remove_dir_all(&root);
}

// ============================================================================
// 3. Smart playlist `.nsp` new operators (`inTheLast`, `startsWith`,
//    `endsWith`, `inPlaylist`, `limitPercent`)
// ============================================================================

#[tokio::test]
async fn smart_playlist_nsp_new_operators_end_to_end() {
    let root = temp_root("smart-nsp");
    let core = LekisCore::with_runtime(
        CoreConfig::for_tests(&root),
        PlatformServices::in_memory(),
        tokio::runtime::Handle::current(),
    )
    .unwrap();

    let sid = core
        .add_source(SourceConfig {
            id: None,
            kind: SourceKind::Local,
            name: "Local".into(),
            addresses: vec![root.to_string_lossy().into_owned()],
            root_path: root.to_string_lossy().into_owned(),
            credential_ref: None,
            options: BTreeMap::new(),
            enabled: true,
        })
        .await
        .unwrap();

    let db = Library::open(&root.join("data").join("library.sqlite")).unwrap();
    db.upsert_scanned(vec![
        ScannedFile {
            source_id: sid,
            path: "01.flac".into(),
            size: 1000,
            mtime_ms: 1,
            tags: ScannedTags {
                title: "Alpha Sunrise".into(),
                artists: vec!["Luna".into()],
                duration_ms: 180_000,
                ..Default::default()
            },
        },
        ScannedFile {
            source_id: sid,
            path: "02.flac".into(),
            size: 1000,
            mtime_ms: 1,
            tags: ScannedTags {
                title: "Alpha Moon Song".into(),
                artists: vec!["Luna".into()],
                duration_ms: 200_000,
                ..Default::default()
            },
        },
        ScannedFile {
            source_id: sid,
            path: "03.flac".into(),
            size: 1000,
            mtime_ms: 1,
            tags: ScannedTags {
                title: "Beta Moon Song".into(),
                artists: vec!["Sol".into()],
                duration_ms: 210_000,
                ..Default::default()
            },
        },
        ScannedFile {
            source_id: sid,
            path: "04.flac".into(),
            size: 1000,
            mtime_ms: 1,
            tags: ScannedTags {
                title: "Gamma Echo".into(),
                artists: vec!["Nova".into()],
                duration_ms: 220_000,
                ..Default::default()
            },
        },
    ])
    .await
    .unwrap();

    let all_tracks = core
        .list_tracks(TrackQuery {
            sort: TrackSort::Title,
            offset: 0,
            limit: 20,
        })
        .await
        .unwrap();
    assert_eq!(all_tracks.len(), 4);
    let uid_of = |title: &str| {
        let tid = all_tracks.iter().find(|t| t.title == title).unwrap().id;
        tid
    };
    let t_alpha_sun = core.get_track(uid_of("Alpha Sunrise")).await.unwrap();
    let t_alpha_song = core.get_track(uid_of("Alpha Moon Song")).await.unwrap();
    let t_beta_song = core.get_track(uid_of("Beta Moon Song")).await.unwrap();

    // Record play events: two recent (2 days ago), one stale (45 days ago).
    let now = lekis_types::now_ms();
    let day_ms = 86_400_000i64;
    db.record_play(
        t_alpha_sun.uid.clone(),
        "dev".into(),
        180_000,
        now - 2 * day_ms,
    )
    .await
    .unwrap();
    db.record_play(t_beta_song.uid.clone(), "dev".into(), 210_000, now - day_ms)
        .await
        .unwrap();
    db.record_play(
        t_alpha_song.uid.clone(),
        "dev".into(),
        200_000,
        now - 45 * day_ms,
    )
    .await
    .unwrap();

    // Create a static playlist holding Alpha Sunrise & Gamma Echo for `inPlaylist`.
    let static_pl = core
        .create_playlist("Night Favorites".into())
        .await
        .unwrap();
    core.add_to_playlist(static_pl, t_alpha_sun.uid.0.clone(), None, None)
        .await
        .unwrap();
    let t_gamma = core.get_track(uid_of("Gamma Echo")).await.unwrap();
    core.add_to_playlist(static_pl, t_gamma.uid.0.clone(), None, None)
        .await
        .unwrap();
    let static_pl_meta = core.get_playlist(static_pl).await.unwrap();

    // 1. startsWith
    let sw_rules = SmartRules::parse(r#"{"startsWith": {"title": "Alpha"}}"#).unwrap();
    let sw_rows = core
        .evaluate_smart_rules(sw_rules.clone(), 0, 20)
        .await
        .unwrap();
    assert_eq!(sw_rows.len(), 2);
    assert!(sw_rows.iter().all(|r| r.title.starts_with("Alpha")));
    assert_eq!(core.count_smart_rules(sw_rules).await.unwrap(), 2);

    // 2. endsWith
    let ew_rules = SmartRules::parse(r#"{"endsWith": {"title": "Song"}}"#).unwrap();
    let ew_rows = core.evaluate_smart_rules(ew_rules, 0, 20).await.unwrap();
    assert_eq!(ew_rows.len(), 2);
    assert!(ew_rows.iter().all(|r| r.title.ends_with("Song")));

    // 3. inTheLast (last 7 days -> excludes 45-day-old & unplayed tracks)
    let recent_rules = SmartRules::parse(r#"{"inTheLast": {"lastPlayed": 7}}"#).unwrap();
    let recent_titles: Vec<String> = core
        .evaluate_smart_rules(recent_rules, 0, 20)
        .await
        .unwrap()
        .into_iter()
        .map(|r| r.title)
        .collect();
    assert_eq!(recent_titles, vec!["Alpha Sunrise", "Beta Moon Song"]);

    // 4. inPlaylist persisted into an actual smart playlist via LekisCore::set_playlist_rules.
    let smart_pl = core.create_playlist("Smart Subset".into()).await.unwrap();
    let in_pl_rules = SmartRules::parse(&format!(
        r#"{{"inPlaylist": {{"id": "{}"}}}}"#,
        static_pl_meta.uid
    ))
    .unwrap();
    core.set_playlist_rules(smart_pl, Some(in_pl_rules))
        .await
        .unwrap();
    let smart_rows: Vec<String> = core
        .smart_playlist_tracks(smart_pl, 0, 20)
        .await
        .unwrap()
        .into_iter()
        .map(|r| r.title)
        .collect();
    assert_eq!(smart_rows, vec!["Alpha Sunrise", "Gamma Echo"]);

    // 5. limitPercent (50% of 4 = 2; 25% of 4 = 1; combined with limit takes min; 0/101 rejected)
    let pct50 = SmartRules::parse(r#"{"all": [], "limitPercent": 50}"#).unwrap();
    assert_eq!(
        core.evaluate_smart_rules(pct50, 0, 20).await.unwrap().len(),
        2
    );

    let pct75_cap1 = SmartRules::parse(r#"{"all": [], "limitPercent": 75, "limit": 1}"#).unwrap();
    assert_eq!(
        core.evaluate_smart_rules(pct75_cap1, 0, 20)
            .await
            .unwrap()
            .len(),
        1
    );

    assert_eq!(
        SmartRules::parse(r#"{"all": [], "limitPercent": 0}"#)
            .unwrap_err()
            .code,
        ErrorCode::InvalidArgument
    );
    assert_eq!(
        SmartRules::parse(r#"{"all": [], "limitPercent": 101}"#)
            .unwrap_err()
            .code,
        ErrorCode::InvalidArgument
    );

    drop(db);
    drop(core);
    let _ = std::fs::remove_dir_all(&root);
}

// ============================================================================
// 4. PEQ + AutoEQ import + per-device EQ persistence & recall
// ============================================================================

#[tokio::test]
async fn peq_autoeq_import_and_per_device_eq_persistence_and_recall() {
    let root = temp_root("peq-autoeq");
    let autoeq_text = "\
Preamp: -6.2 dB
Filter 1: ON LSC Fc 105 Hz Gain 5.5 dB Q 0.71
Filter 2: ON PK Fc 2400 Hz Gain -3.1 dB Q 1.80
Filter 3: OFF PK Fc 6000 Hz Gain 2.0 dB Q 2.00
Filter 4: ON HSC Fc 10000 Hz Gain 1.5 dB Q 0.70
";

    {
        let core = LekisCore::with_runtime(
            CoreConfig::for_tests(&root),
            PlatformServices::in_memory(),
            tokio::runtime::Handle::current(),
        )
        .unwrap();

        // Import AutoEQ ParametricEQ.txt and verify parsed filters.
        let imported = core
            .import_autoeq_parametric_eq(autoeq_text.into(), Some("Sennheiser HD 600".into()))
            .await
            .unwrap();
        assert!(imported.enabled);
        assert!((imported.preamp_db - (-6.2)).abs() < 0.01);
        assert_eq!(imported.name.as_deref(), Some("Sennheiser HD 600"));
        assert_eq!(imported.filters.len(), 4);
        assert_eq!(imported.filters[0].kind, ParametricEqFilterKind::LowShelf);
        assert_eq!(imported.filters[1].kind, ParametricEqFilterKind::Peaking);
        assert!(!imported.filters[2].enabled);
        assert_eq!(imported.filters[3].kind, ParametricEqFilterKind::HighShelf);

        // Bind per-device EQ profiles for two distinct output devices.
        let dac_profile = DeviceEqProfile {
            device_id: "wasapi:usb-dac-01".into(),
            device_name: "Desktop USB DAC".into(),
            graphic: EqualizerSettings {
                enabled: true,
                preamp_db: -1.5,
                bands_db: vec![2.0, 1.0, 0.0, 0.0, -1.0, 0.0, 1.0, 2.0, 1.5, 0.5],
                preset: Some("custom-dac".into()),
            },
            parametric: imported.clone(),
        };
        let bt_peq = core
            .import_autoeq_parametric_eq(
                "Preamp: -3.0 dB\nFilter 1: ON PK Fc 120 Hz Gain -2.5 dB Q 1.2".into(),
                Some("BT IEM".into()),
            )
            .await
            .unwrap();
        let bt_profile = DeviceEqProfile {
            device_id: "bt:iem-02".into(),
            device_name: "Wireless IEM".into(),
            graphic: EqualizerSettings::default(),
            parametric: bt_peq,
        };

        core.set_device_eq_profile(dac_profile).await.unwrap();
        core.set_device_eq_profile(bt_profile).await.unwrap();
        // Restore global PEQ to HD 600 profile.
        core.set_parametric_eq(imported).await.unwrap();
    }

    // Reopen a fresh LekisCore on the exact same directory to prove SQLite persistence.
    let reopened = LekisCore::with_runtime(
        CoreConfig::for_tests(&root),
        PlatformServices::in_memory(),
        tokio::runtime::Handle::current(),
    )
    .unwrap();

    let persisted_peq = reopened.parametric_eq().await.unwrap();
    assert!(persisted_peq.enabled);
    assert_eq!(persisted_peq.name.as_deref(), Some("Sennheiser HD 600"));
    assert_eq!(persisted_peq.filters.len(), 4);

    let profiles = reopened.device_eq_profiles().await.unwrap();
    assert_eq!(profiles.len(), 2);
    assert!(profiles.iter().any(|p| p.device_id == "wasapi:usb-dac-01"));
    assert!(profiles.iter().any(|p| p.device_id == "bt:iem-02"));

    // Recall known device profiles vs fallback to global EQ on unknown device.
    assert!(reopened
        .apply_device_eq_profile(Some("wasapi:usb-dac-01".into()))
        .await
        .unwrap());
    assert!(reopened
        .apply_device_eq_profile(Some("bt:iem-02".into()))
        .await
        .unwrap());
    assert!(!reopened
        .apply_device_eq_profile(Some("unknown-speaker".into()))
        .await
        .unwrap());

    // Remove one device profile and verify recall returns false for it.
    reopened
        .remove_device_eq_profile("bt:iem-02".into())
        .await
        .unwrap();
    assert!(!reopened
        .apply_device_eq_profile(Some("bt:iem-02".into()))
        .await
        .unwrap());
    assert_eq!(reopened.device_eq_profiles().await.unwrap().len(), 1);

    drop(reopened);
    let _ = std::fs::remove_dir_all(&root);
}

// ============================================================================
// 5. Plugin dirty-flag storage + `host.crypto` + binary HTTP + capabilities
// ============================================================================

#[tokio::test]
async fn plugin_dirty_flag_storage_crypto_binary_http_and_capabilities() {
    let raw_binary: Vec<u8> = vec![0x89, 0x50, 0x4E, 0x47, 0x00, 0xFF, 0xFE, 0x01, 0x42];
    let raw_for_get = raw_binary.clone();
    let app = Router::new()
        .route(
            "/bin",
            get(move || {
                let data = raw_for_get.clone();
                async move { data }
            }),
        )
        .route(
            "/echo-bin",
            post(|body: Bytes| async move {
                Json(json!({
                    "len": body.len(),
                    "hex": hex::encode(&body),
                }))
            }),
        );
    let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
    let addr = listener.local_addr().unwrap();
    let server = tokio::spawn(async move {
        let _ = axum::serve(listener, app).await;
    });

    let root = temp_root("plugin-e2e");
    let pkg = root.join("wave2-plugin");
    std::fs::create_dir_all(&pkg).unwrap();
    std::fs::write(
        pkg.join("plugin.json"),
        r#"{
            "id": "dev.lekis.wave2.e2e",
            "name": "Wave 2 E2E Plugin",
            "version": "1.0.0",
            "apiVersion": "1.3",
            "minAppVersion": "0.1.0",
            "runtime": "js",
            "entry": "index.js",
            "kinds": ["source", "artwork", "metadata", "scrobbler"],
            "permissions": { "network": ["127.0.0.1", "cdn.example.com"], "storageKb": 512 }
        }"#,
    )
    .unwrap();
    std::fs::write(
        pkg.join("index.js"),
        format!(
            r#"
            const BASE = "http://{addr}";

            export async function search({{ query }}) {{
                if (query === "read") {{
                    const v = await host.storage.get("k");
                    return {{ items: [{{ id: "1", title: v || "empty", artists: ["P"] }}] }};
                }}
                if (query === "write") {{
                    await host.storage.set("k", "saved-v1");
                    return {{ items: [{{ id: "1", title: "written", artists: ["P"] }}] }};
                }}
                if (query === "same") {{
                    await host.storage.set("k", "saved-v1");
                    return {{ items: [{{ id: "1", title: "same", artists: ["P"] }}] }};
                }}
                if (query === "del") {{
                    await host.storage.delete("k");
                    return {{ items: [{{ id: "1", title: "deleted", artists: ["P"] }}] }};
                }}
                if (query === "crypto") {{
                    const md5 = host.crypto.md5("moon");
                    const sha = host.crypto.sha256("moon");
                    const hmac = host.crypto.hmacSha256("key", "moon");
                    const rnd = host.crypto.randomHex(16);
                    return {{ items: [{{ id: "c1", title: `${{md5}}|${{sha}}|${{hmac}}|${{rnd}}`, artists: ["Crypto"] }}] }};
                }}
                if (query === "binhttp") {{
                    const getRes = await host.http.get(`${{BASE}}/bin`);
                    const bytes = await getRes.bytes();
                    const postRes = await host.http.request(`${{BASE}}/echo-bin`, {{
                        method: "POST",
                        body: bytes,
                    }});
                    const echoed = await postRes.json();
                    return {{ items: [{{ id: "b1", title: `${{bytes.length}}:${{echoed.len}}:${{echoed.hex}}`, artists: ["Http"] }}] }};
                }}
                return {{ items: [] }};
            }}

            export async function artwork({{ track, minSize }}) {{
                return {{
                    url: `https://cdn.example.com/covers/${{encodeURIComponent(track.title)}}.jpg`,
                    width: minSize || 800,
                    height: minSize || 800,
                    confidence: 0.94,
                }};
            }}

            export async function scrobble(event) {{
                await host.storage.set("scrobbled_title", event.track.title);
            }}

            export async function metadata({{ track }}) {{
                return {{
                    title: track.title + " (Hi-Res)",
                    artists: ["Verified Artist"],
                    album: "Wave 2 Album",
                    year: 2026,
                    genres: ["Electronic"],
                    confidence: 0.92,
                }};
            }}
            "#
        ),
    )
    .unwrap();

    let core = LekisCore::with_runtime(
        CoreConfig::for_tests(&root),
        PlatformServices::in_memory(),
        tokio::runtime::Handle::current(),
    )
    .unwrap();
    let installed = core
        .install_plugin_from_path(pkg.to_string_lossy().into_owned())
        .await
        .unwrap();
    assert_eq!(installed.id, "dev.lekis.wave2.e2e");

    let storage_file = root
        .join("data")
        .join("plugin-data")
        .join("dev.lekis.wave2.e2e")
        .join("storage.json");

    // 1. Dirty-flag storage via LekisCore::test_plugin_search.
    let read_res = core
        .test_plugin_search("dev.lekis.wave2.e2e".into(), "read".into(), 5)
        .await
        .unwrap();
    assert_eq!(read_res.tracks[0].title, "empty");
    assert!(
        !storage_file.exists(),
        "read-only call must not flush storage.json"
    );

    let _ = core
        .test_plugin_search("dev.lekis.wave2.e2e".into(), "write".into(), 5)
        .await
        .unwrap();
    assert!(storage_file.exists());
    assert!(std::fs::read_to_string(&storage_file)
        .unwrap()
        .contains("\"saved-v1\""));

    // Remove storage.json manually; writing the identical value is a no-op so it stays clean.
    std::fs::remove_file(&storage_file).unwrap();
    let _ = core
        .test_plugin_search("dev.lekis.wave2.e2e".into(), "same".into(), 5)
        .await
        .unwrap();
    assert!(
        !storage_file.exists(),
        "no-op set of identical value must not mark storage dirty"
    );

    // Deleting an existing key marks dirty and flushes `{}`.
    let _ = core
        .test_plugin_search("dev.lekis.wave2.e2e".into(), "del".into(), 5)
        .await
        .unwrap();
    assert!(storage_file.exists());
    assert_eq!(std::fs::read_to_string(&storage_file).unwrap().trim(), "{}");

    // 2. host.crypto digests & randomness.
    let crypto_res = core
        .test_plugin_search("dev.lekis.wave2.e2e".into(), "crypto".into(), 5)
        .await
        .unwrap();
    let parts: Vec<&str> = crypto_res.tracks[0].title.split('|').collect();
    assert_eq!(parts.len(), 4);
    assert_eq!(parts[0], "6d4db5ff0c117864a02827bad3c361b9"); // md5("moon")
    assert_eq!(
        parts[1],
        "9e78b43ea00edcac8299e0cc8df7f6f913078171335f733a21d5d911b6999132"
    ); // sha256("moon")
    assert_eq!(
        parts[2],
        "70cf969d130c5b6a7038bac8bb1adffa2fe225125e64d97f7a9967cd5713229d"
    ); // hmac_sha256("key", "moon")
    assert_eq!(parts[3].len(), 32);
    assert!(parts[3].chars().all(|c| c.is_ascii_hexdigit()));

    // 3. Binary HTTP round-trip preserving raw non-UTF-8 bytes (0x00, 0xFF, 0xFE).
    let bin_res = core
        .test_plugin_search("dev.lekis.wave2.e2e".into(), "binhttp".into(), 5)
        .await
        .unwrap();
    assert_eq!(
        bin_res.tracks[0].title,
        format!(
            "{}:{}:{}",
            raw_binary.len(),
            raw_binary.len(),
            hex::encode(&raw_binary)
        )
    );

    // 4. Capabilities: Artwork, Scrobble, Metadata via PluginManager against the same data_dir & SQLite DB.
    let db = Library::open(&root.join("data").join("library.sqlite")).unwrap();
    let mgr = PluginManager::new(&root.join("data"), db);
    let hint = TrackHint {
        title: "Eclipse".into(),
        artists: vec!["Luna".into()],
        album: Some("Orbit".into()),
        duration_ms: 210_000,
        mbid_recording: None,
        mbid_release: None,
    };

    let artwork_cands = mgr
        .artwork_candidates_from_plugins(&hint, Some(1000))
        .await
        .unwrap();
    assert_eq!(artwork_cands.len(), 1);
    assert_eq!(
        artwork_cands[0].url,
        "https://cdn.example.com/covers/Eclipse.jpg"
    );
    assert_eq!(artwork_cands[0].width, Some(1000));

    let scrobble_outcomes = mgr
        .scrobble_all(&PluginScrobbleEvent {
            track: hint.clone(),
            started_at_ms: 1_700_000_000_000,
            played_ms: 160_000,
            kind: PluginScrobbleKind::Scrobble,
        })
        .await;
    assert_eq!(scrobble_outcomes.len(), 1);
    assert!(scrobble_outcomes[0].1.is_ok());
    assert!(std::fs::read_to_string(&storage_file)
        .unwrap()
        .contains("Eclipse"));

    let meta_cands = mgr.metadata_candidates_from_plugins(&hint).await.unwrap();
    assert_eq!(meta_cands.len(), 1);
    assert_eq!(meta_cands[0].title.as_deref(), Some("Eclipse (Hi-Res)"));
    assert_eq!(meta_cands[0].year, Some(2026));
    assert_eq!(meta_cands[0].genres, vec!["Electronic"]);

    server.abort();
    drop(core);
    let _ = std::fs::remove_dir_all(&root);
}

// ============================================================================
// 6. Native Opus decode & spectral fake-lossless verification
// ============================================================================

#[tokio::test]
async fn native_opus_decode_and_spectral_fake_lossless_verification() {
    const {
        assert!(
            NATIVE_OPUS_DECODE_SUPPORTED,
            "pure-Rust native Opus decoder must be enabled"
        );
    }

    let root = temp_root("opus-spectral");
    let music_dir = root.join("music");
    std::fs::create_dir_all(&music_dir).unwrap();

    // Part A: Native pure-Rust Opus decode + seek on a generated RFC 7845 Ogg-Opus file.
    let opus_path = root.join("generated.opus");
    let opus_bytes = build_valid_ogg_opus_buffer(25); // 25 * 20 ms = 500 ms
    std::fs::write(&opus_path, &opus_bytes).unwrap();

    let media = MediaSource {
        track_id: TrackId(1),
        location: MediaLocation::CachedFile {
            path: opus_path.to_string_lossy().into_owned(),
        },
        duration_hint_ms: 500,
        gain_db: None,
        range_ms: None,
    };
    let handle = tokio::runtime::Handle::current();
    let mut decoder = open_decoder(&media, &handle, Arc::new(lekis_playback::NoopVfsProvider))
        .expect("open native Opus decoder");
    assert_eq!(decoder.props().codec, Codec::Opus);
    assert_eq!(
        decoder.format(),
        PcmFormat {
            sample_rate: 48_000,
            channels: 2,
        }
    );
    assert_eq!(decoder.native_format(), Some(NativeSampleFormat::Float32));
    let dur = decoder.duration_ms().expect("opus duration_ms");
    assert!(
        (dur as i64 - 493).abs() <= 25,
        "expected ~493 ms after pre_skip=312, got {dur} ms"
    );

    let mut full_pcm = Vec::new();
    while decoder.decode_next(&mut full_pcm).expect("decode opus") {}
    assert!(!full_pcm.is_empty());
    assert!(full_pcm.iter().all(|s| s.is_finite()));

    let seek_ms = decoder.seek(240).expect("seek opus");
    assert!((seek_ms as i64 - 240).abs() <= 30, "seek_ms={seek_ms}");
    let mut tail_pcm = Vec::new();
    while decoder
        .decode_next(&mut tail_pcm)
        .expect("decode opus tail after seek")
    {}
    assert!(!tail_pcm.is_empty());
    assert!(tail_pcm.len() < full_pcm.len());

    // Part B: Spectral fake-lossless verification end-to-end through LekisCore + SQLite.
    // 1) Genuine broadband lossless WAV (strong energy across 2.5 kHz .. 19.8 kHz).
    write_multitone_wav(
        &music_dir.join("01. True Lossless.wav"),
        44_100,
        2_500,
        &[
            2_500.0, 6_000.0, 11_500.0, 13_500.0, 14_500.0, 17_500.0, 18_800.0, 19_800.0,
        ],
        Some(("True Lossless", "Studio", "Master", "Reference")),
    );
    // 2) Fake lossless WAV (brickwall cutoff above 15 kHz, mimicking 128 kbps MP3 transcode).
    write_multitone_wav(
        &music_dir.join("02. Fake Lossless.wav"),
        44_100,
        2_500,
        &[2_500.0, 6_000.0, 11_500.0, 13_500.0, 14_500.0],
        Some(("Fake Lossless", "Studio", "Master", "Reference")),
    );

    let core = LekisCore::with_runtime(
        CoreConfig::for_tests(&root),
        PlatformServices::in_memory(),
        tokio::runtime::Handle::current(),
    )
    .unwrap();
    let (tx, mut rx) = mpsc::unbounded_channel();
    core.add_listener(Arc::new(ChanListener(tx)));

    let local_src = core
        .add_source(SourceConfig {
            id: None,
            kind: SourceKind::Local,
            name: "Lossless Audit".into(),
            addresses: vec![music_dir.to_string_lossy().into_owned()],
            root_path: music_dir.to_string_lossy().into_owned(),
            credential_ref: None,
            options: BTreeMap::new(),
            enabled: true,
        })
        .await
        .unwrap();
    wait_scan_done(&core, &mut rx, local_src).await;

    let tracks = core
        .list_tracks(TrackQuery {
            sort: TrackSort::Title,
            offset: 0,
            limit: 10,
        })
        .await
        .unwrap();
    assert_eq!(tracks.len(), 2);
    let fake_track = tracks.iter().find(|t| t.title == "Fake Lossless").unwrap();
    let true_track = tracks.iter().find(|t| t.title == "True Lossless").unwrap();

    // Ensure lossless audio props are recorded in DB and run spectral verification via Library.
    let db = Library::open(&root.join("data").join("library.sqlite")).unwrap();
    let fake_spec = db
        .verify_fake_lossless_spectrum(fake_track.id)
        .await
        .unwrap()
        .expect("fake track spectral analysis");
    assert!(fake_spec.frames_analyzed > 0);
    assert!(
        fake_spec.likely_fake_lossless,
        "15 kHz brickwall WAV must be flagged as likely_fake_lossless: {fake_spec:?}"
    );
    assert!(fake_spec.estimated_cutoff_hz <= 16_500);
    assert!(fake_spec.shelf_drop_db >= 24.0);

    let true_spec = db
        .verify_fake_lossless_spectrum(true_track.id)
        .await
        .unwrap()
        .expect("true track spectral analysis");
    assert!(true_spec.frames_analyzed > 0);
    assert!(
        !true_spec.likely_fake_lossless,
        "full-bandwidth WAV must NOT be flagged as fake_lossless: {true_spec:?}"
    );
    assert!(true_spec.estimated_cutoff_hz >= 19_000);

    // Batch spectral scan detects the fake lossless track among local lossless files.
    let batch = db.scan_fake_lossless_spectral(20).await.unwrap();
    assert_eq!(batch.len(), 1);
    assert_eq!(batch[0].0, fake_track.id);
    assert!(batch[0].1.likely_fake_lossless);

    // Unused AudioProps check to ensure Codec::Wav lossless classification stays aligned.
    let wav_props = AudioProps {
        codec: Codec::Wav,
        sample_rate: 44_100,
        bit_depth: Some(16),
        channels: 2,
        bitrate_kbps: Some(1411),
    };
    assert!(wav_props.codec.is_lossless());

    drop(db);
    drop(core);
    let _ = std::fs::remove_dir_all(&root);
}
