//! Regression tests for Library Protection & Identity (Review Cases #1 P0, #2 P1, #3 P1).
//!
//! Covers:
//! - Case #1 (P0): CUE shared file deletion protection (both `duplicate_groups` exclusion and
//!   `delete_duplicate_file` / `remove_file_copy` refusal, including actual scanner CUE scan)
//! - Case #2 (P1): Swapped file paths preserve UIDs, favorites, ratings, and playlist references
//!   (same-batch normal order, reverse order, cross-500-batch swaps with and without MBIDs,
//!   and conflicting MBID inheritance refusal)
//! - Case #3 (P1): Cross-source auto-merge preserves conflicting recordings across all input
//!   permutations, respects manual split records even with a third-source bridge, and enforces
//!   the same cluster-wide validation on fingerprint match pairs

#![allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]

use lekis_core::{CoreConfig, LekisCore, PlatformServices};
use lekis_library::{CueTrackSlice, Library, ScannedFile, ScannedTags};
use lekis_scanner::tags::LoftyTagReader;
use lekis_scanner::Scanner;
use lekis_types::{
    AudioProps, Codec, ErrorCode, PlaylistId, Result, SourceConfig, SourceId, SourceKind,
    TrackQuery, TrackRow, TrackSort,
};
use lekis_vfs::LocalVfs;
use std::collections::BTreeMap;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::Arc;

const FIRST: &str = "11111111-1111-4111-8111-111111111111";
const SECOND: &str = "22222222-2222-4222-8222-222222222222";

struct Sandbox(PathBuf);

impl Sandbox {
    fn new(tag: &str) -> Self {
        static NEXT: AtomicUsize = AtomicUsize::new(0);
        let id = NEXT.fetch_add(1, Ordering::Relaxed);
        let root = std::env::temp_dir().join(format!(
            "lekis-reg-lib-{tag}-{}-{}-{id}",
            std::process::id(),
            lekis_types::now_ms()
        ));
        std::fs::create_dir_all(&root).unwrap();
        Self(root)
    }

    fn core_and_lib(&self, name: &str) -> Result<(LekisCore, Library)> {
        let dir = self.0.join(name);
        let cfg = CoreConfig::for_tests(&dir);
        let core = LekisCore::new(cfg, PlatformServices::in_memory())?;
        let lib = core.library_handle();
        Ok((core, lib))
    }

    async fn local(&self, core: &LekisCore, name: &str) -> Result<(SourceId, PathBuf)> {
        let dir = self.0.join(name);
        std::fs::create_dir_all(&dir)?;
        let mut options = BTreeMap::new();
        // Tests populate synthetic rows via `Library` without creating matching files on disk;
        // use manual scan mode so OS directory-creation notifications (e.g. macOS FSEvents)
        // never trigger a background watcher scan that wipes synthetic rows.
        options.insert(
            lekis_core::source_browse::OPT_SCAN_MODE.into(),
            lekis_core::source_browse::SourceScanMode::Manual
                .as_str()
                .into(),
        );
        let src = core
            .add_source(SourceConfig {
                id: None,
                kind: SourceKind::Local,
                name: name.into(),
                addresses: vec![dir.to_string_lossy().into_owned()],
                root_path: dir.to_string_lossy().into_owned(),
                credential_ref: None,
                options,
                enabled: true,
            })
            .await?;
        Ok((src, dir))
    }
}

impl Drop for Sandbox {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.0);
    }
}

fn scanned_file(source_id: SourceId, path: &str, title: &str, mbid: Option<&str>) -> ScannedFile {
    ScannedFile {
        source_id,
        path: path.to_string(),
        size: if title == "A" { 5_000 } else { 7_000 },
        mtime_ms: 12_345,
        tags: ScannedTags {
            title: title.into(),
            artists: vec!["Artist".into()],
            album: Some("Album".into()),
            duration_ms: 180_000,
            mbid_recording: mbid.map(String::from),
            audio: Some(AudioProps {
                codec: Codec::Flac,
                sample_rate: 44_100,
                bit_depth: Some(16),
                channels: 2,
                bitrate_kbps: Some(900),
            }),
            ..Default::default()
        },
    }
}

async fn all_rows(core: &LekisCore) -> Result<Vec<TrackRow>> {
    let mut out = Vec::new();
    let mut offset = 0u32;
    loop {
        let page = core
            .list_tracks(TrackQuery {
                sort: TrackSort::Title,
                offset,
                limit: 500,
            })
            .await?;
        let n = page.len() as u32;
        out.extend(page);
        if n < 500 {
            break;
        }
        offset += n;
    }
    Ok(out)
}

async fn playlist_uids(core: &LekisCore, list: PlaylistId) -> Result<Vec<String>> {
    Ok(core
        .playlist_items(list, 0, 50)
        .await?
        .into_iter()
        .map(|e| e.item.track_uid)
        .collect())
}

/// Write a valid PCM WAV file with optional RIFF LIST/INFO tags (`INAM`, `IART`, `IPRD`) so
/// `LoftyTagReader` and `Scanner` read accurate duration and tags without external binaries.
fn write_tagged_wav(
    path: &Path,
    duration_secs: u32,
    sample_rate: u32,
    bits_per_sample: u16,
    tags: Option<(&str, &str, &str)>,
) -> Result<()> {
    let channels: u16 = 2;
    let bytes_per_sample = u32::from(bits_per_sample / 8);
    let block_align = channels * (bits_per_sample / 8);
    let byte_rate = sample_rate * u32::from(block_align);
    let data_bytes = duration_secs * sample_rate * u32::from(channels) * bytes_per_sample;

    let mut info_payload = Vec::new();
    if let Some((title, artist, album)) = tags {
        info_payload.extend_from_slice(b"INFO");
        for (fourcc, val) in [(b"INAM", title), (b"IART", artist), (b"IPRD", album)] {
            let mut raw = val.as_bytes().to_vec();
            raw.push(0); // NUL terminator
            info_payload.extend_from_slice(fourcc);
            info_payload.extend_from_slice(&(raw.len() as u32).to_le_bytes());
            info_payload.extend_from_slice(&raw);
            if raw.len() % 2 == 1 {
                info_payload.push(0); // RIFF word-alignment padding
            }
        }
    }

    let list_chunk_total = if info_payload.is_empty() {
        0u32
    } else {
        8 + info_payload.len() as u32
    };
    let riff_size = 4 + (8 + 16) + (8 + data_bytes) + list_chunk_total;

    let mut buf = Vec::with_capacity((8 + riff_size) as usize);
    buf.extend_from_slice(b"RIFF");
    buf.extend_from_slice(&riff_size.to_le_bytes());
    buf.extend_from_slice(b"WAVE");

    // fmt chunk
    buf.extend_from_slice(b"fmt ");
    buf.extend_from_slice(&16u32.to_le_bytes());
    buf.extend_from_slice(&1u16.to_le_bytes()); // PCM
    buf.extend_from_slice(&channels.to_le_bytes());
    buf.extend_from_slice(&sample_rate.to_le_bytes());
    buf.extend_from_slice(&byte_rate.to_le_bytes());
    buf.extend_from_slice(&block_align.to_le_bytes());
    buf.extend_from_slice(&bits_per_sample.to_le_bytes());

    // data chunk (silence)
    buf.extend_from_slice(b"data");
    buf.extend_from_slice(&data_bytes.to_le_bytes());
    buf.resize(buf.len() + data_bytes as usize, 0);

    // optional LIST/INFO chunk
    if !info_payload.is_empty() {
        buf.extend_from_slice(b"LIST");
        buf.extend_from_slice(&(info_payload.len() as u32).to_le_bytes());
        buf.extend_from_slice(&info_payload);
    }

    std::fs::write(path, buf)?;
    Ok(())
}

// ===========================================================================
// Case #1 (P0): CUE shared file deletion protection
// ===========================================================================

#[tokio::test]
async fn duplicate_cleanup_protects_other_cue_tracks() -> Result<()> {
    let sandbox = Sandbox::new("cue-cleanup");
    let (core, lib) = sandbox.core_and_lib("device")?;
    let (src, music) = sandbox.local(&core, "music").await?;

    let disc = music.join("disc.mp3");
    std::fs::write(&disc, b"synthetic two-track file")?;
    let single = scanned_file(src, "a.flac", "A", None);
    std::fs::write(music.join("a.flac"), b"synthetic single track")?;

    let mut first = single.tags.clone();
    first.audio = Some(AudioProps {
        codec: Codec::Mp3,
        sample_rate: 44_100,
        bit_depth: None,
        channels: 2,
        bitrate_kbps: Some(192),
    });
    let mut second = first.clone();
    second.title = "B".into();
    second.duration_ms = 205_000;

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

    let b = all_rows(&core)
        .await?
        .into_iter()
        .find(|row| row.title == "B")
        .unwrap();
    let pl = core.create_playlist("B only".into()).await?;
    core.add_to_playlist(pl, core.get_track(b.id).await?.uid.0, None, None)
        .await?;

    // 1) Duplicate groups must NOT propose the shared CUE backing file for deletion.
    let groups = core.duplicate_groups(0, 50).await?;
    for copy in groups
        .iter()
        .flat_map(|group| &group.tracks)
        .filter(|t| !t.suggested_keep)
    {
        assert_ne!(
            copy.path, "disc.mp3",
            "shared CUE file must not be proposed as a single-track duplicate deletion candidate"
        );
        let _ = core
            .delete_duplicate_file(src, copy.path.clone(), true)
            .await;
    }

    // 2) Direct calls to delete_duplicate_file must refuse physical AND library-only deletion,
    //    even with a leading slash.
    for (path, delete_disk) in [("disc.mp3", true), ("disc.mp3", false), ("/disc.mp3", true)] {
        let err = core
            .delete_duplicate_file(src, path.into(), delete_disk)
            .await
            .expect_err("direct deletion of shared CUE file must be refused");
        assert_eq!(err.code, ErrorCode::Unsupported);
    }

    let playable = core.playlist_items(pl, 0, 10).await?[0].track.is_some();
    assert!(
        disc.exists() && playable,
        "disc exists = {}, B resolved = {playable}",
        disc.exists()
    );
    Ok(())
}

#[tokio::test]
async fn scanning_actual_cue_protects_shared_file() -> Result<()> {
    let sandbox = Sandbox::new("cue-scan");
    let (core, lib) = sandbox.core_and_lib("device")?;
    let (src, music) = sandbox.local(&core, "music").await?;

    // Generate real WAV files (15s shared CUE image at 8 kHz 16-bit, 6s standalone high-res at
    // 44.1 kHz 24-bit so standalone A ranks strictly higher than the CUE slice).
    let disc = music.join("disc.wav");
    write_tagged_wav(&disc, 15, 8_000, 16, None)?;
    write_tagged_wav(
        &music.join("a.wav"),
        6,
        44_100,
        24,
        Some(("A", "Artist", "Album")),
    )?;
    // Also add a standalone lower-quality duplicate of A to prove normal duplicates still work.
    let standalone_low = music.join("a_low.wav");
    write_tagged_wav(
        &standalone_low,
        6,
        8_000,
        16,
        Some(("A", "Artist", "Album")),
    )?;

    std::fs::write(
        music.join("disc.cue"),
        r#"PERFORMER "Artist"
TITLE "Album"
FILE "disc.wav" WAVE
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

    let vfs = Arc::new(LocalVfs::new(&music)?);
    let scanner = Scanner::new(lib.clone(), Arc::new(LoftyTagReader));
    scanner.scan(src, vfs, Arc::new(|_| {})).await?;

    let before = all_rows(&core).await?;
    let b = before
        .iter()
        .find(|row| row.title == "B")
        .expect("second cue track")
        .id;
    let pl = core.create_playlist("B only".into()).await?;
    core.add_to_playlist(pl, core.get_track(b).await?.uid.0, None, None)
        .await?;

    let groups = core.duplicate_groups(0, 50).await?;
    // Standalone a.wav vs a_low.wav should still be grouped, while disc.wav is excluded.
    assert_eq!(groups.len(), 1);
    assert!(
        groups[0].tracks.iter().all(|t| t.path != "disc.wav"),
        "CUE backing file must be excluded from duplicate candidates: {:?}",
        groups[0].tracks
    );
    for copy in groups
        .iter()
        .flat_map(|group| &group.tracks)
        .filter(|t| !t.suggested_keep)
    {
        assert_eq!(copy.path, "a_low.wav");
        assert!(
            core.delete_duplicate_file(src, copy.path.clone(), true)
                .await?
        );
    }
    assert!(!standalone_low.exists(), "standalone duplicate was deleted");

    // Direct deletion attempt on scanned CUE backing file must fail and leave disc.wav + B intact.
    let err = core
        .delete_duplicate_file(src, "disc.wav".into(), true)
        .await
        .expect_err("direct deletion of scanned CUE file must be refused");
    assert_eq!(err.code, ErrorCode::Unsupported);

    let playable = core.playlist_items(pl, 0, 10).await?[0].track.is_some();
    assert!(
        disc.exists() && playable,
        "disc exists = {}, B resolved = {playable}",
        disc.exists()
    );
    Ok(())
}

// ===========================================================================
// Case #2 (P1): Swapped file paths preserve favorites, ratings & playlists
// ===========================================================================

#[tokio::test]
async fn swapped_paths_preserve_playlist_references() -> Result<()> {
    let sandbox = Sandbox::new("swap-normal");
    let (core, lib) = sandbox.core_and_lib("device")?;
    let (src, _) = sandbox.local(&core, "music").await?;

    let mut a = scanned_file(src, "01.flac", "A", Some(FIRST));
    let mut b = scanned_file(src, "02.flac", "B", Some(SECOND));
    lib.upsert_scanned(vec![a.clone(), b.clone()]).await?;

    let pl = core.create_playlist("Pair".into()).await?;
    for row in all_rows(&core).await? {
        core.add_to_playlist(pl, core.get_track(row.id).await?.uid.0, None, None)
            .await?;
        if row.title == "A" {
            core.set_loved(row.id, true).await?;
            core.set_rating(row.id, 5).await?;
        } else {
            core.set_rating(row.id, 2).await?;
        }
    }
    let before = playlist_uids(&core, pl).await?;
    assert_eq!(before.len(), 2);

    std::mem::swap(&mut a.path, &mut b.path);
    lib.upsert_scanned(vec![b, a]).await?;

    for row in all_rows(&core).await? {
        let (_, state) = core.get_track_with_state(row.id).await?;
        if row.title == "A" {
            assert!(state.loved, "A must remain loved");
            assert_eq!(state.rating, Some(5));
        } else if row.title == "B" {
            assert!(!state.loved, "B must not inherit A's loved status");
            assert_eq!(state.rating, Some(2));
        }
    }
    assert_eq!(playlist_uids(&core, pl).await?, before);
    let items = core.playlist_items(pl, 0, 10).await?;
    assert!(items.iter().all(|e| e.track.is_some()));
    Ok(())
}

#[tokio::test]
async fn reverse_order_swapped_paths_preserve_user_data() -> Result<()> {
    let sandbox = Sandbox::new("swap-reverse");
    let (core, lib) = sandbox.core_and_lib("device")?;
    let (src, _) = sandbox.local(&core, "music").await?;

    let mut a = scanned_file(src, "01.flac", "A", Some(FIRST));
    let mut b = scanned_file(src, "02.flac", "B", Some(SECOND));
    lib.upsert_scanned(vec![a.clone(), b.clone()]).await?;

    let pl = core.create_playlist("Reverse Pair".into()).await?;
    let mut uid_a = String::new();
    let mut uid_b = String::new();
    for row in all_rows(&core).await? {
        let uid = core.get_track(row.id).await?.uid.0;
        core.add_to_playlist(pl, uid.clone(), None, None).await?;
        if row.title == "A" {
            uid_a = uid;
            core.set_loved(row.id, true).await?;
            core.set_rating(row.id, 4).await?;
        } else {
            uid_b = uid;
            core.set_loved(row.id, false).await?;
            core.set_rating(row.id, 1).await?;
        }
    }
    let before = playlist_uids(&core, pl).await?;

    // Swap paths and feed in reverse order: [a (now at 02.flac), b (now at 01.flac)].
    std::mem::swap(&mut a.path, &mut b.path);
    lib.upsert_scanned(vec![a, b]).await?;

    for row in all_rows(&core).await? {
        let (track, state) = core.get_track_with_state(row.id).await?;
        if row.title == "A" {
            assert_eq!(track.uid.0, uid_a);
            assert!(state.loved);
            assert_eq!(state.rating, Some(4));
        } else {
            assert_eq!(track.uid.0, uid_b);
            assert!(!state.loved);
            assert_eq!(state.rating, Some(1));
        }
    }
    assert_eq!(playlist_uids(&core, pl).await?, before);
    Ok(())
}

#[tokio::test]
async fn cross_500_batch_swapped_paths_preserve_user_data() -> Result<()> {
    // Test both WITH MBIDs and WITHOUT MBIDs, and both normal and reverse batch order.
    for (case_name, use_mbids, reverse_batches) in [
        ("mbid-forward", true, false),
        ("mbid-reverse", true, true),
        ("nombid-forward", false, false),
        ("nombid-reverse", false, true),
    ] {
        let sandbox = Sandbox::new(&format!("swap-500-{case_name}"));
        let (core, lib) = sandbox.core_and_lib("device")?;
        let (src, _) = sandbox.local(&core, "music").await?;

        let mut files = Vec::with_capacity(502);
        files.push(scanned_file(
            src,
            "000.flac",
            "TrackA",
            use_mbids.then_some(FIRST),
        ));
        for i in 1..=500 {
            files.push(scanned_file(
                src,
                &format!("{i:03}.flac"),
                &format!("Filler-{i:03}"),
                None,
            ));
        }
        files.push(scanned_file(
            src,
            "501.flac",
            "TrackB",
            use_mbids.then_some(SECOND),
        ));

        lib.upsert_scanned(files[..500].to_vec()).await?;
        lib.upsert_scanned(files[500..].to_vec()).await?;

        let rows = all_rows(&core).await?;
        let row_a = rows.iter().find(|r| r.title == "TrackA").unwrap();
        let row_b = rows.iter().find(|r| r.title == "TrackB").unwrap();
        let uid_a = core.get_track(row_a.id).await?.uid.0;
        let uid_b = core.get_track(row_b.id).await?.uid.0;

        core.set_loved(row_a.id, true).await?;
        core.set_rating(row_a.id, 5).await?;
        core.set_loved(row_b.id, false).await?;
        core.set_rating(row_b.id, 2).await?;

        let pl = core.create_playlist("CrossBatch".into()).await?;
        core.add_to_playlist(pl, uid_a.clone(), None, None).await?;
        core.add_to_playlist(pl, uid_b.clone(), None, None).await?;
        let before = playlist_uids(&core, pl).await?;
        assert_eq!(before, vec![uid_a.clone(), uid_b.clone()]);

        // Swap paths of 000.flac (batch 1) and 501.flac (batch 2).
        let path_first = files[0].path.clone();
        let path_last = files[501].path.clone();
        files[0].path = path_last;
        files[501].path = path_first;
        files.sort_by(|x, y| x.path.cmp(&y.path));

        let batch1 = files[..500].to_vec();
        let batch2 = files[500..].to_vec();
        if reverse_batches {
            lib.upsert_scanned(batch2).await?;
            lib.upsert_scanned(batch1).await?;
        } else {
            lib.upsert_scanned(batch1).await?;
            lib.upsert_scanned(batch2).await?;
        }

        let after_rows = all_rows(&core).await?;
        assert_eq!(after_rows.len(), 502, "{case_name}: track count");
        let after_a = after_rows.iter().find(|r| r.title == "TrackA").unwrap();
        let after_b = after_rows.iter().find(|r| r.title == "TrackB").unwrap();
        let (track_a, state_a) = core.get_track_with_state(after_a.id).await?;
        let (track_b, state_b) = core.get_track_with_state(after_b.id).await?;

        assert_eq!(track_a.uid.0, uid_a, "{case_name}: A uid");
        assert_eq!(track_b.uid.0, uid_b, "{case_name}: B uid");
        assert!(state_a.loved, "{case_name}: A must stay loved");
        assert_eq!(state_a.rating, Some(5), "{case_name}: A rating");
        assert!(!state_b.loved, "{case_name}: B must stay unloved");
        assert_eq!(state_b.rating, Some(2), "{case_name}: B rating");
        assert_eq!(
            playlist_uids(&core, pl).await?,
            before,
            "{case_name}: playlist order"
        );
        let items = core.playlist_items(pl, 0, 10).await?;
        assert_eq!(
            items
                .iter()
                .map(|e| e.track.as_ref().map(|t| t.title.as_str()))
                .collect::<Vec<_>>(),
            vec![Some("TrackA"), Some("TrackB")],
            "{case_name}: playlist resolved titles"
        );
    }
    Ok(())
}

#[tokio::test]
async fn conflicting_mbid_forbids_automatic_user_data_inheritance() -> Result<()> {
    let sandbox = Sandbox::new("mbid-conflict-relink");
    let (core, lib) = sandbox.core_and_lib("device")?;
    let (src, _) = sandbox.local(&core, "music").await?;

    lib.upsert_scanned(vec![scanned_file(src, "01.flac", "A", Some(FIRST))])
        .await?;
    let row_a = all_rows(&core).await?.pop().unwrap();
    let uid_a = core.get_track(row_a.id).await?.uid.0;
    core.set_loved(row_a.id, true).await?;
    core.set_rating(row_a.id, 5).await?;
    let pl = core.create_playlist("OnlyA".into()).await?;
    core.add_to_playlist(pl, uid_a.clone(), None, None).await?;

    // Replace the file in place with a completely different recording MBID.
    lib.upsert_scanned(vec![scanned_file(src, "01.flac", "B", Some(SECOND))])
        .await?;
    let row_b = all_rows(&core).await?.pop().unwrap();
    let (track_b, state_b) = core.get_track_with_state(row_b.id).await?;

    assert_ne!(track_b.uid.0, uid_a);
    assert!(
        !state_b.loved,
        "conflicting MBID track must NOT inherit old recording's loved flag"
    );
    assert_eq!(
        state_b.rating, None,
        "conflicting MBID track must NOT inherit old recording's rating"
    );
    assert_eq!(
        playlist_uids(&core, pl).await?,
        vec![uid_a],
        "playlist must keep original recording UID instead of rewriting to conflicting recording"
    );
    Ok(())
}

// ===========================================================================
// Case #3 (P1): Cross-source auto-merge preserves conflicting recordings
// ===========================================================================

#[tokio::test]
async fn automatic_merge_preserves_conflicting_recordings() -> Result<()> {
    let sandbox = Sandbox::new("merge-conflict");
    let (core, lib) = sandbox.core_and_lib("device")?;
    for (source, mbid) in [("one", Some(FIRST)), ("two", Some(SECOND)), ("three", None)] {
        let (src, _) = sandbox.local(&core, source).await?;
        lib.upsert_scanned(vec![scanned_file(src, "song.flac", "Song", mbid)])
            .await?;
    }
    assert_eq!(core.count_tracks().await?, 3);
    let stats = lib.auto_merge_cross_source_tracks().await?;
    let count = core.count_tracks().await?;
    assert_eq!(stats.merged_tracks, 0);
    assert_eq!(count, 3, "{stats:?}; tracks remaining = {count}");
    Ok(())
}

#[tokio::test]
async fn automatic_merge_preserves_conflicting_recordings_all_permutations() -> Result<()> {
    let permutations: [[Option<&str>; 3]; 6] = [
        [Some(FIRST), Some(SECOND), None],
        [Some(FIRST), None, Some(SECOND)],
        [Some(SECOND), Some(FIRST), None],
        [Some(SECOND), None, Some(FIRST)],
        [None, Some(FIRST), Some(SECOND)],
        [None, Some(SECOND), Some(FIRST)],
    ];

    for (idx, order) in permutations.iter().enumerate() {
        let sandbox = Sandbox::new(&format!("merge-perm-{idx}"));
        let (core, lib) = sandbox.core_and_lib("device")?;
        for (s_idx, &mbid) in order.iter().enumerate() {
            let (src, _) = sandbox.local(&core, &format!("src-{s_idx}")).await?;
            lib.upsert_scanned(vec![scanned_file(src, "song.flac", "Song", mbid)])
                .await?;
        }
        assert_eq!(core.count_tracks().await?, 3);
        let stats = lib.auto_merge_cross_source_tracks().await?;
        assert_eq!(
            stats.merged_tracks, 0,
            "permutation {idx} ({order:?}) must not merge conflicting recordings"
        );
        assert_eq!(
            core.count_tracks().await?,
            3,
            "permutation {idx} ({order:?}) must keep all 3 tracks separate"
        );
    }
    Ok(())
}

#[tokio::test]
async fn automatic_merge_keeps_multi_source_mbid_and_isolates_ambiguous_no_mbid() -> Result<()> {
    let sandbox = Sandbox::new("merge-same-mbid-and-ambiguous");
    let (core, lib) = sandbox.core_and_lib("device")?;

    // 4 sources: two copies of FIRST (already unified by MBID on scan), one copy of SECOND,
    // and one ambiguous no-MBID track within the 3s fuzzy window of both.
    for (name, mbid, dur) in [
        ("s1", Some(FIRST), 180_000u64),
        ("s2", Some(FIRST), 181_000u64),
        ("s3", Some(SECOND), 180_500u64),
        ("s4", None, 182_000u64),
    ] {
        let (src, _) = sandbox.local(&core, name).await?;
        let mut f = scanned_file(src, "song.flac", "Song", mbid);
        f.tags.duration_ms = dur;
        lib.upsert_scanned(vec![f]).await?;
    }
    assert_eq!(core.count_tracks().await?, 3);

    let stats = lib.auto_merge_cross_source_tracks().await?;
    assert_eq!(stats.merged_tracks, 0);
    assert_eq!(core.count_tracks().await?, 3);

    // FIRST keeps its 2 sources; SECOND and None remain independent with 1 source each.
    let mut mbids = Vec::new();
    for row in all_rows(&core).await? {
        let track = core.get_track(row.id).await?;
        let sources = lib.track_source_entries(row.id).await?;
        if track.mbid_recording.as_deref() == Some(FIRST) {
            assert_eq!(sources.len(), 2);
        } else {
            assert_eq!(sources.len(), 1);
        }
        mbids.push(track.mbid_recording);
    }
    assert!(mbids.iter().any(|m| m.as_deref() == Some(FIRST)));
    assert!(mbids.iter().any(|m| m.as_deref() == Some(SECOND)));
    assert!(mbids.iter().any(|m| m.is_none()));
    Ok(())
}

#[tokio::test]
async fn automatic_merge_respects_manual_split_even_with_third_source_bridge() -> Result<()> {
    let sandbox = Sandbox::new("merge-manual-split");
    let (core, lib) = sandbox.core_and_lib("device")?;

    let (s1, _) = sandbox.local(&core, "s1").await?;
    let (s2, _) = sandbox.local(&core, "s2").await?;
    let (s3, _) = sandbox.local(&core, "s3").await?;

    // Differ by 2.5s (different TrackUid buckets on scan, within 3s auto-merge window).
    let mut f1 = scanned_file(s1, "song.flac", "Song", None);
    let mut f2 = scanned_file(s2, "song.flac", "Song", None);
    f1.tags.duration_ms = 180_000;
    f2.tags.duration_ms = 182_500;
    lib.upsert_scanned(vec![f1, f2]).await?;
    assert_eq!(core.count_tracks().await?, 2);

    // Merge s1 & s2, then manually split s2 out -> records unified_split_pair.
    let stats = lib.auto_merge_cross_source_tracks().await?;
    assert_eq!(stats.merged_tracks, 1);
    assert_eq!(core.count_tracks().await?, 1);

    let merged_id = all_rows(&core).await?[0].id;
    let entries = lib.track_source_entries(merged_id).await?;
    let s2_entry = entries.iter().find(|e| e.source_id == s2).unwrap();
    let split_id = core
        .split_track_source(
            merged_id,
            s2,
            s2_entry.file_id,
            s2_entry.external_id.clone(),
        )
        .await?;
    assert_ne!(split_id, merged_id);
    assert_eq!(core.count_tracks().await?, 2);

    // Add a 3rd source that matches BOTH split tracks -> must NOT bridge them back together!
    let mut f3 = scanned_file(s3, "song.flac", "Song", None);
    f3.tags.duration_ms = 181_500;
    lib.upsert_scanned(vec![f3]).await?;
    assert_eq!(core.count_tracks().await?, 3);

    let after_stats = lib.auto_merge_cross_source_tracks().await?;
    assert_eq!(
        after_stats.merged_tracks, 0,
        "third source must not bridge manually split tracks back together"
    );
    assert_eq!(core.count_tracks().await?, 3);
    Ok(())
}

#[tokio::test]
async fn fingerprint_pair_merge_respects_mbid_conflicts_and_manual_splits() -> Result<()> {
    let sandbox = Sandbox::new("fp-merge-conflict");
    let (core, lib) = sandbox.core_and_lib("device")?;

    let (s1, _) = sandbox.local(&core, "s1").await?;
    let (s2, _) = sandbox.local(&core, "s2").await?;
    let (s3, _) = sandbox.local(&core, "s3").await?;

    lib.upsert_scanned(vec![
        scanned_file(s1, "a.flac", "Alpha", Some(FIRST)),
        scanned_file(s2, "b.flac", "Beta", Some(SECOND)),
        scanned_file(s3, "c.flac", "Gamma", None),
    ])
    .await?;

    let rows = all_rows(&core).await?;
    let id_a = rows.iter().find(|r| r.title == "Alpha").unwrap().id;
    let id_b = rows.iter().find(|r| r.title == "Beta").unwrap().id;
    let id_c = rows.iter().find(|r| r.title == "Gamma").unwrap().id;

    // Even if acoustic fingerprints match (A, C), (B, C), and (A, B), cluster validation must
    // refuse merging conflicting MBIDs or letting C bridge them.
    let stats = lib
        .auto_merge_matching_track_pairs(vec![(id_a, id_c), (id_b, id_c), (id_a, id_b)])
        .await?;
    assert_eq!(stats.merged_tracks, 0);
    assert_eq!(core.count_tracks().await?, 3);

    // Now test manual split protection on fingerprint match pairs as well.
    let (s4, _) = sandbox.local(&core, "s4").await?;
    lib.upsert_scanned(vec![scanned_file(s4, "d.flac", "Delta", None)])
        .await?;
    let id_d = all_rows(&core)
        .await?
        .into_iter()
        .find(|r| r.title == "Delta")
        .unwrap()
        .id;

    // Merge C and D, then manually split D back out.
    let merged = lib
        .auto_merge_matching_track_pairs(vec![(id_c, id_d)])
        .await?;
    assert_eq!(merged.merged_tracks, 1);
    let combined_id = all_rows(&core)
        .await?
        .into_iter()
        .find(|r| r.title == "Gamma" || r.title == "Delta")
        .unwrap()
        .id;
    let d_entry = lib
        .track_source_entries(combined_id)
        .await?
        .into_iter()
        .find(|e| e.source_id == s4)
        .unwrap();
    let split_d = core
        .split_track_source(combined_id, s4, d_entry.file_id, d_entry.external_id)
        .await?;

    // Subsequent fingerprint match between the manually split pair must be blocked.
    let again = lib
        .auto_merge_matching_track_pairs(vec![(combined_id, split_d)])
        .await?;
    assert_eq!(again.merged_tracks, 0);
    assert_eq!(core.count_tracks().await?, 4);
    Ok(())
}

/// Issue #23: `local_track_file_copy` 精准解析本地最高优先级副本、多源计数与 CUE/共享删除保护。
#[tokio::test]
async fn local_track_file_copy_reports_normal_cue_and_multisource_tracks() -> Result<()> {
    let sandbox = Sandbox::new("local-track-file-copy");
    let (core, lib) = sandbox.core_and_lib("device")?;
    let (local_src, local_dir) = sandbox.local(&core, "music").await?;

    // 合成曲目 ID（电台/播客）直接返回 None。
    assert_eq!(
        lib.local_track_file_copy(lekis_types::TrackId(-1)).await?,
        None
    );
    assert_eq!(
        lib.local_track_file_copy(lekis_types::TrackId(0)).await?,
        None
    );

    // 1) 普通本地单曲：允许安全删除。
    lib.upsert_scanned(vec![scanned_file(local_src, "solo.flac", "Solo", None)])
        .await?;
    let solo_id = all_rows(&core)
        .await?
        .into_iter()
        .find(|r| r.title == "Solo")
        .unwrap()
        .id;
    let info = lib.local_track_file_copy(solo_id).await?.unwrap();
    assert_eq!(info.source_id, local_src);
    assert_eq!(info.root_path, local_dir.to_string_lossy());
    assert_eq!(info.relative_path, "solo.flac");
    assert_eq!(info.shared_track_count, 1);
    assert!(!info.is_cue);
    assert_eq!(info.other_source_count, 0);
    assert!(info.can_delete_file);
    assert!(info.delete_blocked_reason.is_none());

    // 2) CUE 整轨分轨：拒绝单曲删除，暴露原因与 shared_track_count。
    lib.upsert_cue_file(
        local_src,
        "album/disc.flac".into(),
        9_000,
        10,
        None,
        "album/disc.cue".into(),
        vec![
            CueTrackSlice {
                start_ms: 0,
                end_ms: Some(120_000),
                tags: ScannedTags {
                    title: "Cue One".into(),
                    artists: vec!["Band".into()],
                    album: Some("Live".into()),
                    duration_ms: 120_000,
                    ..Default::default()
                },
            },
            CueTrackSlice {
                start_ms: 120_000,
                end_ms: None,
                tags: ScannedTags {
                    title: "Cue Two".into(),
                    artists: vec!["Band".into()],
                    album: Some("Live".into()),
                    duration_ms: 140_000,
                    ..Default::default()
                },
            },
        ],
    )
    .await?;
    let cue_id = all_rows(&core)
        .await?
        .into_iter()
        .find(|r| r.title == "Cue One")
        .unwrap()
        .id;
    let cue_info = lib.local_track_file_copy(cue_id).await?.unwrap();
    assert!(cue_info.is_cue);
    assert_eq!(cue_info.shared_track_count, 2);
    assert!(!cue_info.can_delete_file);
    assert!(cue_info.delete_blocked_reason.is_some());

    // 3) 跨源曲目：本地 + 远端副本，other_source_count == 1。
    let remote_src = lib
        .add_source(SourceConfig {
            id: None,
            kind: SourceKind::OpenSubsonic,
            name: "Sub".into(),
            addresses: vec!["http://127.0.0.1:1".into()],
            root_path: String::new(),
            credential_ref: None,
            options: Default::default(),
            enabled: true,
        })
        .await?;
    lib.upsert_remote_tracks(
        remote_src,
        vec![lekis_library::RemoteTrackRow {
            external_id: "sub-solo".into(),
            title: "Solo".into(),
            artists: vec!["Artist".into()],
            album: Some("Album".into()),
            duration_ms: 180_000,
            quality_score: 500,
            ..Default::default()
        }],
    )
    .await?;
    let multi_info = lib.local_track_file_copy(solo_id).await?.unwrap();
    assert_eq!(multi_info.other_source_count, 1);
    assert!(multi_info.can_delete_file);
    Ok(())
}

/// P0 #1: CUE 整轨文件不得进入声学指纹候选或指纹匹配，且 `merge_tracks` 与 `split_track_source`
/// 必须保留 `start_ms`、`end_ms`、`cue_path` 与古典字段（`composer`/`work`/`movement`）。
#[tokio::test]
async fn cue_album_excluded_from_fingerprint_and_preserves_bounds_on_merge_split() -> Result<()> {
    let sandbox = Sandbox::new("cue-fp-merge-split");
    let (core, lib) = sandbox.core_and_lib("device")?;
    let (src_a, _) = sandbox.local(&core, "a").await?;
    let (src_b, _) = sandbox.local(&core, "b").await?;

    lib.upsert_cue_file(
        src_a,
        "symphony/disc.flac".into(),
        50_000,
        10,
        None,
        "symphony/disc.cue".into(),
        vec![
            CueTrackSlice {
                start_ms: 0,
                end_ms: Some(180_000),
                tags: ScannedTags {
                    title: "Allegro".into(),
                    artists: vec!["Orchestra".into()],
                    album: Some("Symphony No. 5".into()),
                    duration_ms: 180_000,
                    composer: Some("Beethoven".into()),
                    work: Some("Symphony No. 5".into()),
                    movement: Some("I. Allegro con brio".into()),
                    ..Default::default()
                },
            },
            CueTrackSlice {
                start_ms: 180_000,
                end_ms: None,
                tags: ScannedTags {
                    title: "Andante".into(),
                    artists: vec!["Orchestra".into()],
                    album: Some("Symphony No. 5".into()),
                    duration_ms: 180_000,
                    composer: Some("Beethoven".into()),
                    work: Some("Symphony No. 5".into()),
                    movement: Some("II. Andante con moto".into()),
                    ..Default::default()
                },
            },
        ],
    )
    .await?;

    // 另一来源有一首同时长的单曲：CUE 整轨绝不能被当作指纹候选或塌缩整张专辑。
    lib.upsert_scanned(vec![scanned_file(src_b, "other.flac", "Other Song", None)])
        .await?;

    assert!(
        lib.fingerprint_candidates(50)
            .await?
            .iter()
            .all(|c| c.path != "symphony/disc.flac"),
        "CUE disc image must be excluded from fingerprint_candidates"
    );

    let rows = all_rows(&core).await?;
    let allegro = rows.iter().find(|r| r.title == "Allegro").unwrap().id;
    let andante = rows.iter().find(|r| r.title == "Andante").unwrap().id;
    let other = rows.iter().find(|r| r.title == "Other Song").unwrap().id;

    // 即使显式写指纹，CUE 整轨文件也不会被写入或返回到 track_fingerprints。
    let cue_file_id = lib.track_source_entries(andante).await?[0].file_id.unwrap();
    lib.set_file_fingerprint(cue_file_id, "deadbeef".repeat(20))
        .await?;
    assert!(lib.track_fingerprints().await?.is_empty());

    // 手动把 `andante`（CUE 分轨 180s..None）合并到 `other`，再拆分出来，校验边界与古典字段均保留。
    core.merge_tracks(other, vec![andante]).await?;
    let merged_files = lib.track_files(other).await?;
    let moved_cue = merged_files
        .iter()
        .find(|f| f.source_id == src_a)
        .expect("CUE track_file moved onto keep track");
    assert_eq!(moved_cue.start_ms, 180_000);
    assert_eq!(moved_cue.end_ms, None);
    assert_eq!(moved_cue.cue_path.as_deref(), Some("symphony/disc.cue"));

    // 先把 classical 字段落在 `allegro` 上，再合并一个来源后拆出，验证 split 保留 cue 列与 classical 列。
    let src_c = lib
        .add_source(SourceConfig {
            id: None,
            kind: SourceKind::OpenSubsonic,
            name: "Sub".into(),
            addresses: vec!["http://127.0.0.1:1".into()],
            root_path: String::new(),
            credential_ref: None,
            options: Default::default(),
            enabled: true,
        })
        .await?;
    lib.upsert_remote_tracks(
        src_c,
        vec![lekis_library::RemoteTrackRow {
            external_id: "sub-allegro".into(),
            title: "Allegro".into(),
            artists: vec!["Orchestra".into()],
            album: Some("Symphony No. 5".into()),
            duration_ms: 180_000,
            quality_score: 500,
            ..Default::default()
        }],
    )
    .await?;
    let allegro_cue_entry = lib
        .track_source_entries(allegro)
        .await?
        .into_iter()
        .find(|e| e.source_id == src_a)
        .unwrap();
    let split_id = core
        .split_track_source(
            allegro,
            src_a,
            allegro_cue_entry.file_id,
            allegro_cue_entry.external_id,
        )
        .await?;
    let split_files = lib.track_files(split_id).await?;
    assert_eq!(split_files.len(), 1);
    assert_eq!(split_files[0].start_ms, 0);
    assert_eq!(split_files[0].end_ms, Some(180_000));
    assert_eq!(
        split_files[0].cue_path.as_deref(),
        Some("symphony/disc.cue")
    );

    let composer_tracks = lib.list_composer_tracks("Beethoven", 0, 10).await?;
    assert!(
        composer_tracks.iter().any(|r| r.id == split_id),
        "split track must preserve classical composer column"
    );
    Ok(())
}

/// P1 #7: 跨 500 条批次路径交换在延迟 `sweep_orphan_records` 下完整保留 `TrackId`、歌词、标签覆盖与封面引用。
#[tokio::test]
async fn cross_500_batch_deferred_sweep_preserves_track_id_and_bound_data() -> Result<()> {
    let sandbox = Sandbox::new("cross-batch-deferred-sweep");
    let (core, lib) = sandbox.core_and_lib("device")?;
    let (src, _) = sandbox.local(&core, "music").await?;

    let mut files = Vec::with_capacity(502);
    files.push(scanned_file(src, "000.flac", "TrackA", Some(FIRST)));
    for i in 1..=500 {
        files.push(scanned_file(
            src,
            &format!("{i:03}.flac"),
            &format!("Filler-{i:03}"),
            None,
        ));
    }
    files.push(scanned_file(src, "501.flac", "TrackB", Some(SECOND)));

    lib.upsert_scanned_batch(files[..500].to_vec(), false)
        .await?;
    lib.upsert_scanned_batch(files[500..].to_vec(), false)
        .await?;
    lib.sweep_orphan_records().await?;

    let rows = all_rows(&core).await?;
    let orig_a = rows.iter().find(|r| r.title == "TrackA").unwrap().id;
    let orig_b = rows.iter().find(|r| r.title == "TrackB").unwrap().id;

    // 绑定与 track.id 强相关的歌词、标签覆盖与封面。
    lib.save_lyrics(
        orig_a,
        lekis_types::Lyrics {
            format: lekis_types::LyricsFormat::Lrc,
            content: "[00:01.00]Keep me alive".into(),
            source: "manual".into(),
            offset_ms: 0,
            confidence: 1.0,
        },
    )
    .await?;
    lib.apply_sidecar_tag_overrides(
        orig_a,
        lekis_types::TrackTagOverrides {
            title: Some("TrackA Custom".into()),
            ..Default::default()
        },
    )
    .await?;
    let art_id = lib
        .upsert_artwork(
            "aabbccdd00112233".into(),
            "embedded".into(),
            Some(500),
            Some(500),
            None,
        )
        .await?;
    lib.set_track_artwork(orig_a, Some(art_id)).await?;

    // 跨批次互换 000.flac 与 501.flac。
    let p0 = files[0].path.clone();
    let p_last = files[501].path.clone();
    files[0].path = p_last;
    files[501].path = p0;
    files.sort_by(|x, y| x.path.cmp(&y.path));

    lib.upsert_scanned_batch(files[..500].to_vec(), false)
        .await?;
    lib.upsert_scanned_batch(files[500..].to_vec(), false)
        .await?;
    lib.sweep_orphan_records().await?;

    let after_a = core.get_track(orig_a).await?;
    let after_b = core.get_track(orig_b).await?;
    assert_eq!(
        after_a.id, orig_a,
        "TrackA id must survive cross-batch swap"
    );
    assert_eq!(
        after_b.id, orig_b,
        "TrackB id must survive cross-batch swap"
    );
    assert_eq!(after_a.artwork_id, Some(art_id));
    assert_eq!(
        lib.active_lyrics(orig_a).await?.map(|l| l.content),
        Some("[00:01.00]Keep me alive".to_string())
    );
    assert_eq!(
        lib.track_tag_overrides(orig_a).await?.and_then(|o| o.title),
        Some("TrackA Custom".to_string())
    );
    Ok(())
}

/// Issue #31:
/// 1) 扫描同目录下纯数字命名的无标签音频（`01.wav`、`02.wav`、`03.wav`）及不可读标签兜底文件
///    （`01.tta`、`02.tta`）必须保留各自独立标题与独立 `track_id`，绝不误判为重复歌曲；
/// 2) 针对旧版已误合并到同一 `track_id` 的空标题/同源多文件，`play_track_copy` 必须直接解析并播放
///    所请求的具体副本路径（而非永远播放主副本），且重扫时能通过 `zero_duration_paths` 自动拆回独立曲目。
#[tokio::test]
async fn issue_31_numeric_album_tracks_never_false_duplicate_and_play_exact_copy() -> Result<()> {
    let sandbox = Sandbox::new("issue-31-numeric");
    let (core, lib) = sandbox.core_and_lib("device")?;
    let (src, music) = sandbox.local(&core, "music").await?;

    let album_dir = music.join("NumberedAlbum");
    std::fs::create_dir_all(&album_dir)?;
    // 3 首无内嵌标签、时长相同的 WAV，文件名仅数字编号（模拟无标签同目录专辑）。
    write_tagged_wav(&album_dir.join("01.wav"), 4, 44_100, 16, None)?;
    write_tagged_wav(&album_dir.join("02.wav"), 4, 44_100, 16, None)?;
    write_tagged_wav(&album_dir.join("03.wav"), 4, 44_100, 16, None)?;
    // 2 首 lofty 不支持的纯数字文件名兜底文件（模拟 core-log 中 fallback: 12853 场景）。
    let fallback_dir = music.join("FallbackAlbum");
    std::fs::create_dir_all(&fallback_dir)?;
    std::fs::write(fallback_dir.join("01.tta"), b"not-a-valid-tta-header-1")?;
    std::fs::write(fallback_dir.join("02.tta"), b"not-a-valid-tta-header-2")?;

    let vfs = Arc::new(LocalVfs::new(&music)?);
    let scanner = Scanner::new(lib.clone(), Arc::new(LoftyTagReader));
    scanner.scan(src, vfs.clone(), Arc::new(|_| {})).await?;

    let rows = all_rows(&core).await?;
    assert_eq!(
        rows.len(),
        5,
        "all 5 numeric-named files must become 5 distinct tracks: {rows:?}"
    );
    let mut titles: Vec<String> = rows.iter().map(|r| r.title.clone()).collect();
    titles.sort();
    assert_eq!(titles, vec!["01", "01", "02", "02", "03"]);
    assert!(
        core.duplicate_groups(0, 50).await?.is_empty(),
        "distinct numeric tracks must never be flagged as duplicates"
    );

    // 模拟旧版已将两首不同文件误合入同一个 track_id 的场景（例如已合并的重复副本）：
    // play_track_copy 必须按显式 (source_id, path) 打开指定副本，而非回退到同一主副本。
    let first_wav_id = rows
        .iter()
        .find(|r| r.title == "01" && r.album_title.as_deref() == Some("NumberedAlbum"))
        .expect("01.wav track")
        .id;
    let second_wav_id = rows
        .iter()
        .find(|r| r.title == "02" && r.album_title.as_deref() == Some("NumberedAlbum"))
        .expect("02.wav track")
        .id;
    lib.merge_tracks(first_wav_id, vec![second_wav_id]).await?;

    core.play_track_copy(first_wav_id, Some(src), "NumberedAlbum/01.wav".to_string())
        .await?;
    let mut queued_first = Vec::new();
    for _ in 0..100 {
        queued_first = core.queue_items(0, 10).await?;
        if queued_first.len() == 1 {
            break;
        }
        tokio::time::sleep(std::time::Duration::from_millis(10)).await;
    }
    assert_eq!(queued_first.len(), 1);
    let first_copy_tid = queued_first[0].id;
    assert_ne!(first_copy_tid, first_wav_id);
    assert!(lekis_types::ConnectMediaId::from_track_id(first_copy_tid).is_some());
    assert!(core
        .get_track(first_copy_tid)
        .await?
        .uid
        .0
        .ends_with("NumberedAlbum/01.wav"));

    core.play_track_copy(first_wav_id, Some(src), "NumberedAlbum/02.wav".to_string())
        .await?;
    let mut queued_second = Vec::new();
    for _ in 0..100 {
        queued_second = core.queue_items(0, 10).await?;
        if queued_second.len() == 1 && queued_second[0].id != first_copy_tid {
            break;
        }
        tokio::time::sleep(std::time::Duration::from_millis(10)).await;
    }
    assert_eq!(queued_second.len(), 1);
    let second_copy_tid = queued_second[0].id;
    assert_ne!(
        second_copy_tid, first_wav_id,
        "play_track_copy must bypass unified track_id resolution"
    );
    assert_ne!(
        second_copy_tid, first_copy_tid,
        "distinct copy paths must resolve to distinct synthetic media entries"
    );
    assert!(
        lekis_types::ConnectMediaId::from_track_id(second_copy_tid).is_some(),
        "second_copy_tid must be a synthetic ConnectMediaId: {second_copy_tid:?}"
    );
    let copy_track = core.get_track(second_copy_tid).await?;
    assert!(
        copy_track.uid.0.ends_with("NumberedAlbum/02.wav"),
        "expected exact requested copy path in uid, got: {}",
        copy_track.uid.0
    );

    // 合成副本条目不得污染歌单，也不得对评分/歌词接口触发外键或 NotFound 异常。
    let pl = core.create_playlist("Audition".to_string()).await?;
    for ephemeral_uid in [
        copy_track.uid.0.clone(),
        "vfs:1:NumberedAlbum/02.wav".to_string(),
        "drop:/tmp/02.wav".to_string(),
        "dlna:http://127.0.0.1/a.flac".to_string(),
        "radio:42".to_string(),
        "podcast:guid-1".to_string(),
    ] {
        let err = core
            .add_to_playlist(pl, ephemeral_uid.clone(), None, None)
            .await
            .expect_err("ephemeral UID must be rejected by add_to_playlist");
        assert_eq!(
            err.code,
            lekis_types::ErrorCode::Unsupported,
            "uid={ephemeral_uid}, err={err:?}"
        );
    }
    assert!(
        core.playlist_items(pl, 0, 20).await?.is_empty(),
        "rejected ephemeral UIDs must not leave ghost items in playlist"
    );
    assert_eq!(
        core.set_rating(second_copy_tid, 5)
            .await
            .expect_err("rating synthetic copy must be unsupported")
            .code,
        lekis_types::ErrorCode::Unsupported
    );
    assert_eq!(
        core.set_lyrics_offset(second_copy_tid, 500)
            .await
            .expect_err("lyrics offset on synthetic copy must be unsupported")
            .code,
        lekis_types::ErrorCode::Unsupported
    );
    assert_eq!(
        core.set_lyrics(
            second_copy_tid,
            lekis_types::Lyrics {
                format: lekis_types::LyricsFormat::Plain,
                content: "hello".into(),
                source: "manual".into(),
                offset_ms: 0,
                confidence: 1.0,
            },
        )
        .await
        .expect_err("saving manual lyrics on synthetic copy must be unsupported")
        .code,
        lekis_types::ErrorCode::Unsupported
    );
    assert_eq!(
        core.search_lyric_versions(second_copy_tid, "02".into(), "Artist".into())
            .await
            .expect_err("searching lyrics for synthetic copy must be unsupported")
            .code,
        lekis_types::ErrorCode::Unsupported
    );
    assert!(core
        .stored_lyric_versions(second_copy_tid)
        .await?
        .is_empty());

    // 模拟旧版空标题遗留库：即使 duration_ms > 0，只要 title 为空，
    // duplicate_groups 也不应误报，且再次扫描后会自动拆回独立曲目。
    lib.write(move |c| {
        c.execute(
            "UPDATE track SET title = '' WHERE id = ?1",
            rusqlite::params![first_wav_id.0],
        )
        .map_err(|e| lekis_types::LekisError::internal(format!("sql: {e}")))?;
        Ok(())
    })
    .await?;
    assert!(
        core.duplicate_groups(0, 50).await?.is_empty(),
        "legacy collapsed empty-title track must not appear in duplicate_groups"
    );
    scanner.scan(src, vfs, Arc::new(|_| {})).await?;
    let healed = all_rows(&core).await?;
    assert_eq!(
        healed.len(),
        5,
        "rescanning must self-heal collapsed empty-title files back into 5 distinct tracks: {healed:?}"
    );
    assert!(healed.iter().all(|r| !r.title.trim().is_empty()));
    Ok(())
}
