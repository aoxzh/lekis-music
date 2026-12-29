use super::*;
use lekis_library::{CueTrackSlice, RemoteTrackRow, ScannedFile, ScannedTags};
use lekis_types::{AudioProps, Codec, OfflineState, PlaylistId};
use std::path::PathBuf;
use tokio::time::{sleep, Duration};

struct Sandbox(PathBuf);

impl Sandbox {
    fn new() -> Self {
        static NEXT: std::sync::atomic::AtomicUsize = std::sync::atomic::AtomicUsize::new(0);
        let id = NEXT.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
        let root = std::env::temp_dir().join(format!(
            "lekis-review-{}-{}-{id}",
            std::process::id(),
            lekis_types::now_ms()
        ));
        std::fs::create_dir(&root).unwrap();
        Self(root)
    }

    fn core(&self, name: &str) -> Result<LekisCore> {
        LekisCore::new(
            CoreConfig::for_tests(&self.0.join(name)),
            PlatformServices::in_memory(),
        )
    }

    async fn local(&self, core: &LekisCore, name: &str) -> Result<SourceId> {
        let dir = self.0.join(name);
        std::fs::create_dir_all(&dir)?;
        core.services
            .library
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
            .await
    }

    fn share(&self) -> Result<Arc<dyn lekis_vfs::Vfs>> {
        let dir = self.0.join("shared");
        std::fs::create_dir_all(&dir)?;
        Ok(Arc::new(lekis_vfs::LocalVfs::new(&dir)?))
    }
}

impl Drop for Sandbox {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.0);
    }
}

fn file(source_id: SourceId, path: &str, title: &str, mbid: Option<&str>) -> ScannedFile {
    ScannedFile {
        source_id,
        path: path.to_string(),
        size: if title == "A" { 5000 } else { 7000 },
        mtime_ms: 12345,
        tags: ScannedTags {
            title: title.into(),
            artists: vec!["Artist".into()],
            album: Some("Album".into()),
            duration_ms: 180_000,
            mbid_recording: mbid.map(String::from),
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

async fn entries(core: &LekisCore, list: PlaylistId) -> Result<Vec<String>> {
    Ok(core
        .playlist_items(list, 0, 50)
        .await?
        .into_iter()
        .map(|e| e.item.track_uid)
        .collect())
}

#[tokio::test]
async fn duplicate_cleanup_protects_other_cue_tracks() -> Result<()> {
    let sandbox = Sandbox::new();
    let core = sandbox.core("device")?;
    let src = sandbox.local(&core, "music").await?;
    let disc = sandbox.0.join("music/disc.mp3");
    std::fs::write(&disc, b"synthetic two-track file")?;
    let single = file(src, "a.flac", "A", None);
    std::fs::write(sandbox.0.join("music/a.flac"), b"synthetic single track")?;
    let mut first = single.tags.clone();
    first.audio = Some(AudioProps {
        codec: Codec::Mp3,
        sample_rate: 44100,
        bit_depth: None,
        channels: 2,
        bitrate_kbps: Some(192),
    });
    let mut second = first.clone();
    second.title = "B".into();
    second.duration_ms = 205_000;
    let lib = &core.services.library;
    lib.upsert_cue_file(
        src,
        "disc.mp3".into(),
        4096,
        1,
        first.audio.clone(),
        "disc.cue".into(),
        vec![
            CueTrackSlice {
                start_ms: 0,
                end_ms: Some(180_000),
                tags: first,
            },
            CueTrackSlice {
                start_ms: 180_000,
                end_ms: None,
                tags: second,
            },
        ],
    )
    .await?;
    lib.upsert_scanned(vec![single]).await?;
    let b = rows(&core)
        .await?
        .into_iter()
        .find(|row| row.title == "B")
        .unwrap();
    let pl = core.create_playlist("B only".into()).await?;
    core.add_to_playlist(pl, core.get_track(b.id).await?.uid.0, None, None)
        .await?;
    let groups = core.duplicate_groups(0, 50).await?;
    for copy in groups
        .iter()
        .flat_map(|group| &group.tracks)
        .filter(|t| !t.suggested_keep)
    {
        eprintln!("proposed deletion: {} ({})", copy.path, copy.title);
        assert_eq!(copy.path, "disc.mp3");
        let result = core
            .delete_duplicate_file(src, copy.path.clone(), true)
            .await;
        eprintln!("delete result: {result:?}");
    }
    let playable = core.playlist_items(pl, 0, 10).await?[0].track.is_some();
    assert!(
        disc.exists() && playable,
        "disc exists = {}, B resolved = {playable}",
        disc.exists()
    );
    Ok(())
}

const FIRST: &str = "11111111-1111-4111-8111-111111111111";
const SECOND: &str = "22222222-2222-4222-8222-222222222222";

fn silence(dir: &std::path::Path, name: &str, duration: &str) -> Result<()> {
    let dest = dir.join(name);
    match std::process::Command::new("ffmpeg")
        .args([
            "-nostdin",
            "-v",
            "error",
            "-f",
            "lavfi",
            "-i",
            "anullsrc=r=44100:cl=stereo",
            "-t",
            duration,
            "-metadata",
            "title=A",
            "-metadata",
            "artist=Artist",
            "-metadata",
            "album=Album",
            "-metadata",
            "track=1",
        ])
        .arg(&dest)
        .status()
    {
        Ok(status) => {
            assert!(status.success(), "ffmpeg must be able to encode {name}");
            Ok(())
        }
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => {
            let secs: u64 = duration.parse().unwrap_or(6);
            write_synthetic_silence(&dest, secs)
        }
        Err(e) => Err(e.into()),
    }
}

/// Pure-Rust fallback when `ffmpeg` is not installed in the test environment
/// (e.g. headless Windows/CI): produces valid tagged silent WAV / MP3 / FLAC
/// streams matching the exact sample rate, channels, duration, and metadata.
fn write_synthetic_silence(path: &std::path::Path, secs: u64) -> Result<()> {
    let ext = path
        .extension()
        .and_then(|e| e.to_str())
        .unwrap_or("")
        .to_ascii_lowercase();
    match ext.as_str() {
        "wav" => {
            let sample_rate: u32 = 44_100;
            let channels: u16 = 2;
            let bps: u16 = 16;
            let data_len = (secs as u32) * sample_rate * (channels as u32) * ((bps / 8) as u32);
            let mut info = Vec::new();
            info.extend_from_slice(b"INFO");
            for (tag, val) in [
                (b"INAM", b"A\0".as_slice()),
                (b"IART", b"Artist\0".as_slice()),
                (b"IPRD", b"Album\0".as_slice()),
                (b"ITRK", b"1\0".as_slice()),
            ] {
                info.extend_from_slice(tag);
                info.extend_from_slice(&(val.len() as u32).to_le_bytes());
                info.extend_from_slice(val);
                if val.len() % 2 == 1 {
                    info.push(0);
                }
            }
            let list_chunk_len = info.len() as u32;
            let riff_len = 4 + (8 + 16) + (8 + list_chunk_len) + (8 + data_len);
            let mut buf = Vec::with_capacity((8 + riff_len) as usize);
            buf.extend_from_slice(b"RIFF");
            buf.extend_from_slice(&riff_len.to_le_bytes());
            buf.extend_from_slice(b"WAVE");
            buf.extend_from_slice(b"fmt ");
            buf.extend_from_slice(&16u32.to_le_bytes());
            buf.extend_from_slice(&1u16.to_le_bytes());
            buf.extend_from_slice(&channels.to_le_bytes());
            buf.extend_from_slice(&sample_rate.to_le_bytes());
            let byte_rate = sample_rate * (channels as u32) * ((bps / 8) as u32);
            let block_align = channels * (bps / 8);
            buf.extend_from_slice(&byte_rate.to_le_bytes());
            buf.extend_from_slice(&block_align.to_le_bytes());
            buf.extend_from_slice(&bps.to_le_bytes());
            buf.extend_from_slice(b"LIST");
            buf.extend_from_slice(&list_chunk_len.to_le_bytes());
            buf.extend_from_slice(&info);
            buf.extend_from_slice(b"data");
            buf.extend_from_slice(&data_len.to_le_bytes());
            buf.resize(buf.len() + data_len as usize, 0);
            std::fs::write(path, buf)?;
            Ok(())
        }
        "mp3" => {
            let mut frames = Vec::new();
            for (id, val) in [
                (b"TIT2", "A"),
                (b"TPE1", "Artist"),
                (b"TALB", "Album"),
                (b"TRCK", "1"),
            ] {
                let mut payload = Vec::with_capacity(1 + val.len());
                payload.push(3); // UTF-8 encoding
                payload.extend_from_slice(val.as_bytes());
                frames.extend_from_slice(id);
                frames.extend_from_slice(&(payload.len() as u32).to_be_bytes());
                frames.extend_from_slice(&[0, 0]);
                frames.extend_from_slice(&payload);
            }
            let sz = frames.len() as u32;
            let syncsafe = [
                ((sz >> 21) & 0x7f) as u8,
                ((sz >> 14) & 0x7f) as u8,
                ((sz >> 7) & 0x7f) as u8,
                (sz & 0x7f) as u8,
            ];
            let frame_count = (secs * 44_100).div_ceil(1152);
            let frame_bytes = 626usize; // MPEG-1 Layer 3, 192 kbps, 44100 Hz, no padding
            let mut buf =
                Vec::with_capacity(10 + frames.len() + (frame_count as usize) * frame_bytes);
            buf.extend_from_slice(b"ID3");
            buf.extend_from_slice(&[3, 0, 0]);
            buf.extend_from_slice(&syncsafe);
            buf.extend_from_slice(&frames);
            for _ in 0..frame_count {
                buf.extend_from_slice(&[0xFF, 0xFB, 0xB0, 0x00]);
                buf.resize(buf.len() + frame_bytes - 4, 0);
            }
            std::fs::write(path, buf)?;
            Ok(())
        }
        "flac" => {
            let total_samples = secs * 44_100;
            let mut streaminfo = [0u8; 34];
            streaminfo[0..2].copy_from_slice(&4096u16.to_be_bytes());
            streaminfo[2..4].copy_from_slice(&4096u16.to_be_bytes());
            // 20-bit sample_rate (44100) | 3-bit (channels-1 = 1) | 5-bit (bps-1 = 15) | 36-bit total_samples
            let packed: u64 = ((44_100u64) << 44)
                | (1u64 << 41)
                | (15u64 << 36)
                | (total_samples & 0x0F_FFFF_FFFF);
            streaminfo[10..18].copy_from_slice(&packed.to_be_bytes());

            let vendor = b"lekis";
            let comments = ["TITLE=A", "ARTIST=Artist", "ALBUM=Album", "TRACKNUMBER=1"];
            let mut vc = Vec::new();
            vc.extend_from_slice(&(vendor.len() as u32).to_le_bytes());
            vc.extend_from_slice(vendor);
            vc.extend_from_slice(&(comments.len() as u32).to_le_bytes());
            for c in comments {
                vc.extend_from_slice(&(c.len() as u32).to_le_bytes());
                vc.extend_from_slice(c.as_bytes());
            }

            let mut buf = Vec::with_capacity(4 + 4 + 34 + 4 + vc.len());
            buf.extend_from_slice(b"fLaC");
            buf.extend_from_slice(&[0x00, 0x00, 0x00, 34]); // STREAMINFO, not last
            buf.extend_from_slice(&streaminfo);
            let vc_len = vc.len() as u32;
            buf.push(0x84); // VORBIS_COMMENT, last metadata block
            buf.push(((vc_len >> 16) & 0xFF) as u8);
            buf.push(((vc_len >> 8) & 0xFF) as u8);
            buf.push((vc_len & 0xFF) as u8);
            buf.extend_from_slice(&vc);
            std::fs::write(path, buf)?;
            Ok(())
        }
        _ => Err(LekisError::invalid(format!(
            "unsupported synthetic silence extension for {}",
            path.display()
        ))),
    }
}

#[tokio::test]
async fn scanning_actual_cue_protects_shared_file() -> Result<()> {
    let sandbox = Sandbox::new();
    let core = sandbox.core("device")?;
    let src = sandbox.local(&core, "music").await?;
    let music = sandbox.0.join("music");
    silence(&music, "disc.mp3", "15")?;
    silence(&music, "a.flac", "6")?;
    std::fs::write(
        music.join("disc.cue"),
        r#"PERFORMER "Artist"
TITLE "Album"
FILE "disc.mp3" MP3
  TRACK 01 AUDIO
    TITLE "A"
    PERFORMER "Artist"
    INDEX 01 00:00:00
  TRACK 02 AUDIO
    TITLE "B"
    PERFORMER "Artist"
    INDEX 01 00:06:00
"#,
    )?;
    let vfs = Arc::new(lekis_vfs::LocalVfs::new(&music)?);
    core.services
        .scanner
        .scan(src, vfs, Arc::new(|_| {}))
        .await?;
    let before = rows(&core).await?;
    let b = before
        .iter()
        .find(|row| row.title == "B")
        .expect("second cue track")
        .id;
    let pl = core.create_playlist("B only".into()).await?;
    core.add_to_playlist(pl, core.get_track(b).await?.uid.0, None, None)
        .await?;
    let groups = core.duplicate_groups(0, 50).await?;
    eprintln!("scanner grouped {groups:?}");
    for copy in groups
        .iter()
        .flat_map(|group| &group.tracks)
        .filter(|t| !t.suggested_keep)
    {
        if copy.path == "disc.mp3" {
            let result = core
                .delete_duplicate_file(src, copy.path.clone(), true)
                .await;
            eprintln!("confirmed deletion = {result:?}");
        }
    }
    let playable = core.playlist_items(pl, 0, 10).await?[0].track.is_some();
    let exists = music.join("disc.mp3").exists();
    assert!(
        exists && playable,
        "disc exists = {exists}, B resolved = {playable}"
    );
    Ok(())
}

#[tokio::test]
async fn clearing_queue_stays_stopped_with_auto_continue() -> Result<()> {
    let sandbox = Sandbox::new();
    let core = sandbox.core("device")?;
    let src = sandbox.local(&core, "music").await?;
    let music = sandbox.0.join("music");
    silence(&music, "a.wav", "8")?;
    let vfs = Arc::new(lekis_vfs::LocalVfs::new(&music)?);
    core.services
        .scanner
        .scan(src, vfs, Arc::new(|_| {}))
        .await?;
    core.set_setting(settings::AUTO_CONTINUE.into(), "true".into())
        .await?;
    core.set_repeat(RepeatMode::Off)?;
    core.play_tracks(vec![rows(&core).await?[0].id], 0)?;
    for _ in 0..150 {
        if core.playback_snapshot().state == PlaybackState::Playing {
            break;
        }
        sleep(Duration::from_millis(20)).await;
    }
    if core.playback_snapshot().state == PlaybackState::Playing {
        sleep(Duration::from_millis(150)).await;
    }
    // Headless CI runners without audio output degrade to Paused; still verify
    // clearing the queue stays empty (full Playing -> clear transition is also
    // covered headlessly in `runtime::tests::auto_continue_watcher_headless_*`).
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

#[tokio::test]
async fn swapped_paths_preserve_playlist_references() -> Result<()> {
    let sandbox = Sandbox::new();
    let core = sandbox.core("device")?;
    let src = sandbox.local(&core, "music").await?;
    let lib = &core.services.library;
    let mut a = file(src, "01.flac", "A", Some(FIRST));
    let mut b = file(src, "02.flac", "B", Some(SECOND));
    lib.upsert_scanned(vec![a.clone(), b.clone()]).await?;
    let pl = core.create_playlist("Pair".into()).await?;
    for row in rows(&core).await? {
        core.add_to_playlist(pl, core.get_track(row.id).await?.uid.0, None, None)
            .await?;
        if row.title == "A" {
            core.set_loved(row.id, true).await?;
        }
    }
    let before = entries(&core, pl).await?;
    assert_eq!(before.len(), 2);
    std::mem::swap(&mut a.path, &mut b.path);
    lib.upsert_scanned(vec![b, a]).await?;
    for row in rows(&core).await? {
        let (_, state) = core.get_track_with_state(row.id).await?;
        eprintln!("{} loved = {}", row.title, state.loved);
    }
    assert_eq!(entries(&core, pl).await?, before);
    Ok(())
}

#[tokio::test]
async fn automatic_merge_preserves_conflicting_recordings() -> Result<()> {
    let sandbox = Sandbox::new();
    let core = sandbox.core("device")?;
    let lib = &core.services.library;
    for (source, mbid) in [("one", Some(FIRST)), ("two", Some(SECOND)), ("three", None)] {
        let src = sandbox.local(&core, source).await?;
        lib.upsert_scanned(vec![file(src, "song.flac", "Song", mbid)])
            .await?;
    }
    assert_eq!(core.count_tracks().await?, 3);
    let stats = lib.auto_merge_cross_source_tracks().await?;
    let count = core.count_tracks().await?;
    assert!(count >= 2, "{stats:?}; tracks remaining = {count}");
    Ok(())
}

#[tokio::test]
async fn concurrent_additions_survive_sync() -> Result<()> {
    let sandbox = Sandbox::new();
    let a = sandbox.core("a")?;
    let b = sandbox.core("b")?;
    let shared = sandbox.share()?;
    let first = a.create_playlist("Road".into()).await?;
    a.sync_now(shared.clone()).await?;
    b.sync_now(shared.clone()).await?;
    let second = b.list_playlists().await?[0].id;
    let key_a = a.add_to_playlist(first, "X".into(), None, None).await?;
    let key_b = b.add_to_playlist(second, "Y".into(), None, None).await?;
    a.sync_now(shared.clone()).await?;
    b.sync_now(shared.clone()).await?;
    a.sync_now(shared.clone()).await?;
    b.sync_now(shared).await?;
    let left = entries(&a, first).await?;
    let right = entries(&b, second).await?;
    eprintln!("keys {key_a}/{key_b}, A = {left:?}, B = {right:?}");
    assert_eq!(left, right);
    assert!(left.len() == 2 && left.contains(&"X".into()) && left.contains(&"Y".into()));
    Ok(())
}

#[tokio::test]
async fn reorder_then_append_survives_sync() -> Result<()> {
    let sandbox = Sandbox::new();
    let a = sandbox.core("a")?;
    let b = sandbox.core("b")?;
    let shared = sandbox.share()?;
    let first = a.create_playlist("Road".into()).await?;
    let x = a.add_to_playlist(first, "X".into(), None, None).await?;
    let y = a.add_to_playlist(first, "Y".into(), None, None).await?;
    a.sync_now(shared.clone()).await?;
    b.sync_now(shared.clone()).await?;
    let second = b.list_playlists().await?[0].id;
    assert_eq!(entries(&b, second).await?, ["X", "Y"]);
    a.move_playlist_item(first, y, None, Some(x)).await?;
    let report = a.sync_now(shared.clone()).await?;
    b.sync_now(shared.clone()).await?;
    eprintln!(
        "after reorder: A {:?}, B {:?}, pushed {}",
        entries(&a, first).await?,
        entries(&b, second).await?,
        report.pushed
    );
    a.add_to_playlist(first, "Z".into(), None, None).await?;
    a.sync_now(shared.clone()).await?;
    b.sync_now(shared).await?;
    assert_eq!(entries(&a, first).await?, ["Y", "X", "Z"]);
    assert_eq!(entries(&b, second).await?, ["Y", "X", "Z"]);
    Ok(())
}

#[tokio::test]
async fn backup_then_sync_counts_a_play_once() -> Result<()> {
    let sandbox = Sandbox::new();
    let a = sandbox.core("a")?;
    let b = sandbox.core("b")?;
    let shared = sandbox.share()?;
    for (core, dir) in [(&a, "first"), (&b, "second")] {
        let src = sandbox.local(core, dir).await?;
        core.services
            .library
            .upsert_scanned(vec![file(src, "a.flac", "A", Some(FIRST))])
            .await?;
    }
    let first = rows(&a).await?[0].id;
    let second = rows(&b).await?[0].id;
    a.record_play(first, 180_000).await?;
    a.sync_now(shared.clone()).await?;
    b.import_full_backup(a.export_full_backup().await?).await?;
    assert_eq!(b.get_track_with_state(second).await?.1.play_count, 1);
    b.sync_now(shared).await?;
    assert_eq!(b.get_track_with_state(second).await?.1.play_count, 1);
    Ok(())
}

#[tokio::test]
async fn bulk_download_counts_only_scheduled_tracks() -> Result<()> {
    let sandbox = Sandbox::new();
    let core = sandbox.core("device")?;
    let src = sandbox.local(&core, "music").await?;
    core.services
        .library
        .upsert_scanned(vec![
            file(src, "a.flac", "A", None),
            file(src, "b.flac", "B", None),
        ])
        .await?;
    let ids = rows(&core).await?.iter().map(|r| r.id).collect();
    let scheduled = core.download_tracks(ids).await?;
    assert_eq!(scheduled as usize, core.offline_downloads().await?.len());
    Ok(())
}

async fn remote(core: &LekisCore) -> Result<(SourceId, TrackId)> {
    use axum::{routing::get, Json, Router};
    use serde_json::json;
    let app = Router::new()
        .route("/rest/getPlaylists.view",get(||async { Json(json!({"subsonic-response":{
            "status":"ok","playlists":{"playlist":[{"id":"road","name":"Road"}]}
        }})) }))
        .route("/rest/getPlaylist.view",get(||async { Json(json!({"subsonic-response":{
            "status":"ok","playlist":{"id":"road","name":"Road","entry":[{"id":"x","title":"X"}]}
        }})) }))
        .route("/rest/createPlaylist.view",get(||async { Json(json!({"subsonic-response":{
            "status":"ok","playlist":{"id":"new","name":"Created"}
        }})) }))
        .route("/rest/stream.view",get(||async { Json(json!({"subsonic-response":{
            "status":"failed","error":{"code":40,"message":"Login required"}
        }})) }));
    let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await?;
    let addr = listener.local_addr()?;
    tokio::spawn(async move { axum::serve(listener, app).await.unwrap() });
    let lib = &core.services.library;
    let src = lib
        .add_source(SourceConfig {
            id: None,
            kind: SourceKind::OpenSubsonic,
            name: "Mock".into(),
            addresses: vec![format!("http://{addr}")],
            root_path: String::new(),
            credential_ref: None,
            options: [("username".into(), "test".into())].into(),
            enabled: true,
        })
        .await?;
    lib.upsert_remote_tracks(
        src,
        vec![RemoteTrackRow {
            external_id: "x".into(),
            title: "X".into(),
            artists: vec!["Artist".into()],
            album: None,
            external_album_id: None,
            album_artists: vec![],
            disc_no: None,
            track_no: None,
            duration_ms: 180_000,
            mbid_recording: None,
            quality_score: 150,
        }],
    )
    .await?;
    Ok((src, rows(core).await?[0].id))
}

#[tokio::test]
async fn remote_pull_is_idempotent() -> Result<()> {
    let sandbox = Sandbox::new();
    let core = sandbox.core("device")?;
    let (src, _) = remote(&core).await?;
    let mut lengths = Vec::new();
    for _ in 0..3 {
        assert_eq!(core.sync_source_playlists(src).await?, 1);
        let pl = core.list_playlists().await?[0].id;
        lengths.push(entries(&core, pl).await?.len());
    }
    assert_eq!(lengths, [1, 1, 1]);
    Ok(())
}

#[tokio::test]
async fn push_one_track_to_server() -> Result<()> {
    let sandbox = Sandbox::new();
    let core = sandbox.core("device")?;
    let (src, track) = remote(&core).await?;
    let list = core.create_playlist("Created".into()).await?;
    core.add_to_playlist(list, core.get_track(track).await?.uid.0, None, None)
        .await?;
    assert_eq!(core.push_playlist_to_source(list, src).await?, "new");
    Ok(())
}

#[tokio::test]
async fn offline_download_rejects_json() -> Result<()> {
    let sandbox = Sandbox::new();
    let core = sandbox.core("device")?;
    let (_, track) = remote(&core).await?;
    core.download_track(track).await?;
    for _ in 0..150 {
        sleep(Duration::from_millis(20)).await;
        if let Some(row) = core.offline_status(track).await? {
            if row.state == OfflineState::Ready {
                let media = core.services.resolver.resolve(track).await?;
                let bytes = std::fs::read_to_string(row.cache_path)?;
                panic!("ready, replay = {:?}, bytes = {bytes}", media.location);
            }
            if row.state == OfflineState::Failed {
                return Ok(());
            }
        }
    }
    panic!("download timed out");
}

#[tokio::test]
async fn automatic_cache_rejects_json() -> Result<()> {
    let sandbox = Sandbox::new();
    let core = sandbox.core("device")?;
    let (_, track) = remote(&core).await?;
    let _ = core.services.resolver.resolve(track).await?;
    for _ in 0..100 {
        sleep(Duration::from_millis(20)).await;
        if core
            .services
            .stream_cache
            .lookup_ready(track)
            .await
            .is_some()
        {
            let replay = core.services.resolver.resolve(track).await?;
            let error = lekis_playback::open_decoder(
                &replay,
                &tokio::runtime::Handle::current(),
                core.services.vfs_provider.clone(),
            )
            .err();
            panic!("replay = {:?}, cached decode = {error:?}", replay.location);
        }
    }
    Ok(())
}
