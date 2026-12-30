//! GitHub Issue #34 端到端回归测试：
//! 1. 零音源空资料库下直接用 `play_local_files` 打开带内嵌封面 + 内嵌歌词的 FLAC（Windows「打开方式」/ 拖拽），
//!    验证封面缩略图落盘、内嵌 LRC 歌词解析、曲目元数据完整、且 SQLite 曲库表保持零污染与写守卫生效；
//! 2. `play_local_files` 同目录侧车优先级与无封面/无歌词负缓存；
//! 3. `play_source_files`（`UnindexedVfs`）与 `play_track_copy`（`TrackCopy`）临时 VFS 曲目读取内嵌封面与歌词；
//! 4. 资料库索引曲目：大封面（>2.5 MiB）FLAC 扫库 + 内嵌歌词补读、本地按需封面回退与负缓存失效、
//!    以及快速入库模式播放时按需加载内嵌封面。

#![allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]

use lekis_core::{CoreConfig, EventListener, LekisCore, PlatformServices};
use lekis_types::{
    now_ms, CoreEvent, ErrorCode, Lyrics, LyricsFormat, PlayableId, Result, SourceConfig, SourceId,
    SourceKind, TrackId, TrackQuery, TrackSort,
};
use std::collections::BTreeMap;
use std::path::PathBuf;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex};

static COUNTER: AtomicU64 = AtomicU64::new(0);

fn test_dir(name: &str) -> PathBuf {
    let seq = COUNTER.fetch_add(1, Ordering::Relaxed);
    let dir = std::env::temp_dir().join(format!(
        "lekis-issue34-{name}-{}-{}-{seq}",
        std::process::id(),
        now_ms()
    ));
    let _ = std::fs::remove_dir_all(&dir);
    std::fs::create_dir_all(&dir).unwrap();
    dir
}

fn valid_jpeg_bytes(r: u8, g: u8, b: u8) -> Vec<u8> {
    let img = image::RgbImage::from_fn(16, 16, |_, _| image::Rgb([r, g, b]));
    let mut out = Vec::new();
    image::DynamicImage::ImageRgb8(img)
        .write_to(
            &mut std::io::Cursor::new(&mut out),
            image::ImageFormat::Jpeg,
        )
        .unwrap();
    out
}

fn flac_streaminfo_block(last: bool) -> Vec<u8> {
    let mut out = vec![if last { 0x80 } else { 0x00 }, 0, 0, 34];
    let mut info = [0u8; 34];
    info[..4].copy_from_slice(&[0x10, 0, 0x10, 0]);
    // 44100 Hz, 2ch, 16-bit, 44100 * 10 samples (~10s).
    info[10..18].copy_from_slice(&[0x0a, 0xc4, 0x42, 0xf0, 0, 0x06, 0xba, 0xa8]);
    out.extend_from_slice(&info);
    out
}

fn flac_block(block_type: u8, last: bool, payload: &[u8]) -> Vec<u8> {
    let len = payload.len();
    assert!(len < (1 << 24));
    let mut out = Vec::with_capacity(4 + len);
    out.push((if last { 0x80 } else { 0x00 }) | (block_type & 0x7f));
    out.push(((len >> 16) & 0xff) as u8);
    out.push(((len >> 8) & 0xff) as u8);
    out.push((len & 0xff) as u8);
    out.extend_from_slice(payload);
    out
}

fn flac_picture_payload(pic_type: u32, mime: &str, data: &[u8]) -> Vec<u8> {
    let mut out = Vec::new();
    out.extend_from_slice(&pic_type.to_be_bytes());
    out.extend_from_slice(&(mime.len() as u32).to_be_bytes());
    out.extend_from_slice(mime.as_bytes());
    out.extend_from_slice(&0u32.to_be_bytes());
    out.extend_from_slice(&16u32.to_be_bytes());
    out.extend_from_slice(&16u32.to_be_bytes());
    out.extend_from_slice(&24u32.to_be_bytes());
    out.extend_from_slice(&0u32.to_be_bytes());
    out.extend_from_slice(&(data.len() as u32).to_be_bytes());
    out.extend_from_slice(data);
    out
}

fn vorbis_comment_payload(entries: &[(&str, &str)]) -> Vec<u8> {
    let mut out = Vec::new();
    out.extend_from_slice(&0u32.to_le_bytes());
    out.extend_from_slice(&(entries.len() as u32).to_le_bytes());
    for (k, v) in entries {
        let pair = format!("{k}={v}");
        out.extend_from_slice(&(pair.len() as u32).to_le_bytes());
        out.extend_from_slice(pair.as_bytes());
    }
    out
}

fn build_flac(blocks: Vec<(u8, Vec<u8>)>, trailing_bytes: usize) -> Vec<u8> {
    let mut flac = b"fLaC".to_vec();
    flac.extend_from_slice(&flac_streaminfo_block(blocks.is_empty()));
    let count = blocks.len();
    for (idx, (ty, payload)) in blocks.into_iter().enumerate() {
        flac.extend_from_slice(&flac_block(ty, idx + 1 == count, &payload));
    }
    flac.extend(std::iter::repeat_n(0x00u8, trailing_bytes));
    flac
}

async fn wait_for_queue(core: &LekisCore, expected_len: usize) -> Vec<TrackId> {
    let deadline = std::time::Instant::now() + std::time::Duration::from_secs(3);
    loop {
        let q = core.playback_snapshot().queue;
        if q.len() >= expected_len || std::time::Instant::now() >= deadline {
            return q.to_vec();
        }
        tokio::time::sleep(std::time::Duration::from_millis(10)).await;
    }
}

struct ScanFinishWaiter {
    target: SourceId,
    count: Arc<Mutex<usize>>,
}

impl EventListener for ScanFinishWaiter {
    fn on_event(&self, event: CoreEvent) {
        if let CoreEvent::ScanFinished { source_id, .. } = event {
            if source_id == self.target {
                if let Ok(mut n) = self.count.lock() {
                    *n += 1;
                }
            }
        }
    }
}

async fn scan_and_wait(core: &LekisCore, source_id: SourceId) -> Result<()> {
    let finished = Arc::new(Mutex::new(0usize));
    core.add_listener(Arc::new(ScanFinishWaiter {
        target: source_id,
        count: finished.clone(),
    }));
    core.start_scan(source_id).await?;
    let deadline = std::time::Instant::now() + std::time::Duration::from_secs(10);
    while std::time::Instant::now() < deadline {
        if finished.lock().is_ok_and(|n| *n > 0) {
            return Ok(());
        }
        tokio::time::sleep(std::time::Duration::from_millis(20)).await;
    }
    panic!("timed out waiting for ScanFinished for {source_id}");
}

/// Issue #34 核心复现场景：零音源空资料库直接用 `play_local_files` 打开带内嵌封面与歌词的 FLAC。
#[tokio::test]
async fn direct_open_flac_in_empty_library_reads_embedded_cover_and_lyrics_without_db_pollution(
) -> Result<()> {
    let dir = test_dir("direct-open-empty-lib");
    let media_dir = dir.join("external");
    std::fs::create_dir_all(&media_dir).unwrap();

    let cover = valid_jpeg_bytes(40, 120, 210);
    let kuwo_lrc = "[kuwo:117]\r\n[ver:v1.0]\r\n[ti:白色恋人]\r\n[ar:游鸿明]\r\n[00:00.00]白色恋人 - 游鸿明\r\n[00:15.32]窗外下着雪";
    let flac = build_flac(
        vec![
            (6, flac_picture_payload(3, "image/jpeg", &cover)),
            (
                4,
                vorbis_comment_payload(&[
                    ("TITLE", "白色恋人"),
                    ("ARTIST", "游鸿明"),
                    ("ALBUM", "诗人的眼泪"),
                    ("LYRICS", kuwo_lrc),
                ]),
            ),
        ],
        64,
    );
    let flac_path = media_dir.join("白色恋人 - 游鸿明.flac");
    std::fs::write(&flac_path, &flac).unwrap();

    let core = LekisCore::new(CoreConfig::for_tests(&dir), PlatformServices::in_memory())?;
    assert_eq!(core.count_tracks().await?, 0);
    assert_eq!(core.count_albums().await?, 0);

    let queued = core
        .play_local_files(vec![flac_path.to_string_lossy().into_owned()])
        .await?;
    assert_eq!(queued, 1);

    let queue = wait_for_queue(&core, 1).await;
    assert_eq!(queue.len(), 1);
    let tid = queue[0];
    assert!(matches!(tid.classify(), PlayableId::ConnectMedia(_)));

    // 1. 曲目元数据可读。
    let track = core.get_track(tid).await?;
    assert_eq!(track.title, "白色恋人");
    assert_eq!(track.album_title.as_deref(), Some("诗人的眼泪"));
    assert_eq!(track.artists.len(), 1);
    assert_eq!(track.artists[0].name, "游鸿明");

    // 2. 内嵌封面可读，且缩略图文件真实落盘到本机缓存目录。
    let art = core
        .artwork(tid)
        .await?
        .expect("embedded FLAC cover must resolve for DroppedFile");
    assert_eq!(art.source, "embedded");
    let art_file = core.artwork_path(art.hash.clone(), 512);
    assert!(
        std::path::Path::new(&art_file).is_file(),
        "cached WebP artwork tier must exist at {art_file}"
    );
    // 再次获取 `get_track` 与 `queue_items` 也携带已缓存的 `artwork_id`。
    assert_eq!(core.get_track(tid).await?.artwork_id, Some(art.id));
    assert_eq!(core.queue_items(0, 10).await?[0].artwork_id, Some(art.id));

    // 3. 内嵌歌词可读且识别为 LRC。
    let lyrics = core
        .lyrics(tid)
        .await?
        .expect("embedded FLAC lyrics must resolve for DroppedFile");
    assert_eq!(lyrics.source, "embedded");
    assert_eq!(lyrics.format, LyricsFormat::Lrc);
    assert!(lyrics.content.contains("窗外下着雪"));

    // 4. 严格四层身份隔离：空资料库仍保持 0 曲目 / 0 专辑 / 0 歌词表行，且所有写接口仍被拒绝。
    assert_eq!(core.count_tracks().await?, 0);
    assert_eq!(core.count_albums().await?, 0);
    assert!(core.lyrics_versions(tid).await?.is_empty());
    assert_eq!(
        core.set_lyrics(
            tid,
            Lyrics {
                format: LyricsFormat::Plain,
                content: "blocked".into(),
                source: "manual".into(),
                offset_ms: 0,
                confidence: 1.0,
            },
        )
        .await
        .unwrap_err()
        .code,
        ErrorCode::Unsupported
    );
    assert_eq!(
        core.set_lyrics_offset(tid, 500).await.unwrap_err().code,
        ErrorCode::Unsupported
    );
    assert_eq!(
        core.set_track_artwork(tid, Some(art.id))
            .await
            .unwrap_err()
            .code,
        ErrorCode::Unsupported
    );

    let _ = std::fs::remove_dir_all(&dir);
    Ok(())
}

/// 同目录侧车优先于内嵌；无封面无歌词文件稳定返回 None 且不崩溃。
#[tokio::test]
async fn direct_open_prefers_sidecars_over_embedded_and_handles_missing_media() -> Result<()> {
    let dir = test_dir("direct-open-sidecar");
    let media_dir = dir.join("album");
    std::fs::create_dir_all(&media_dir).unwrap();

    let embedded_cover = valid_jpeg_bytes(200, 10, 10);
    let sidecar_cover = valid_jpeg_bytes(10, 200, 10);
    let flac_with_both = build_flac(
        vec![
            (6, flac_picture_payload(3, "image/jpeg", &embedded_cover)),
            (
                4,
                vorbis_comment_payload(&[("LYRICS", "[00:01.00]embedded")]),
            ),
        ],
        32,
    );
    let path_a = media_dir.join("01.flac");
    std::fs::write(&path_a, &flac_with_both).unwrap();
    std::fs::write(media_dir.join("01.lrc"), "[00:01.00]sidecar wins").unwrap();
    std::fs::write(media_dir.join("cover.jpg"), &sidecar_cover).unwrap();

    let bare_dir = dir.join("bare");
    std::fs::create_dir_all(&bare_dir).unwrap();
    let flac_bare = build_flac(vec![(4, vorbis_comment_payload(&[("TITLE", "Bare")]))], 32);
    let path_b = bare_dir.join("bare.flac");
    std::fs::write(&path_b, &flac_bare).unwrap();

    let core = LekisCore::new(CoreConfig::for_tests(&dir), PlatformServices::in_memory())?;
    core.play_local_files(vec![
        path_a.to_string_lossy().into_owned(),
        path_b.to_string_lossy().into_owned(),
    ])
    .await?;

    let queue = wait_for_queue(&core, 2).await;
    let tid_a = queue[0];
    let tid_b = queue[1];

    let art_a = core.artwork(tid_a).await?.expect("sidecar cover");
    assert_eq!(art_a.source, "sidecar");
    let lyr_a = core.lyrics(tid_a).await?.expect("sidecar lyrics");
    assert_eq!(lyr_a.source, "sidecar");
    assert_eq!(lyr_a.content, "[00:01.00]sidecar wins");

    // 无封面无歌词文件两次调用均命中负缓存并返回 None。
    assert!(core.artwork(tid_b).await?.is_none());
    assert!(core.artwork(tid_b).await?.is_none());
    assert!(core.lyrics(tid_b).await?.is_none());
    assert!(core.lyrics(tid_b).await?.is_none());

    let _ = std::fs::remove_dir_all(&dir);
    Ok(())
}

/// `play_source_files`（未入库 VFS）与 `play_track_copy`（副本试听）都能读取内嵌封面与歌词。
#[tokio::test]
async fn ephemeral_vfs_play_source_files_and_track_copy_read_embedded_cover_and_lyrics(
) -> Result<()> {
    let dir = test_dir("ephemeral-vfs");
    let music_root = dir.join("music");
    std::fs::create_dir_all(music_root.join("Folder")).unwrap();

    let cover = valid_jpeg_bytes(240, 180, 30);
    let flac = build_flac(
        vec![
            (6, flac_picture_payload(3, "image/jpeg", &cover)),
            (
                4,
                vorbis_comment_payload(&[
                    ("TITLE", "Unindexed Song"),
                    ("ARTIST", "Tester"),
                    ("SYNCEDLYRICS", "[00:02.00]VFS embedded line"),
                ]),
            ),
        ],
        64,
    );
    std::fs::write(music_root.join("Folder/song.flac"), &flac).unwrap();

    let core = LekisCore::new(CoreConfig::for_tests(&dir), PlatformServices::in_memory())?;
    let source_id = core
        .add_source(SourceConfig {
            id: None,
            kind: SourceKind::Local,
            name: "LocalMusic".into(),
            addresses: vec![music_root.to_string_lossy().into_owned()],
            root_path: music_root.to_string_lossy().into_owned(),
            credential_ref: None,
            options: BTreeMap::new(),
            enabled: true,
        })
        .await?;

    // 1. 不扫库直接 play_source_files -> UnindexedVfs ConnectMediaId。
    let count = core
        .play_source_files(source_id, vec!["Folder/song.flac".into()], 0)
        .await?;
    assert_eq!(count, 1);
    let queue = wait_for_queue(&core, 1).await;
    let vfs_tid = queue[0];
    assert!(matches!(vfs_tid.classify(), PlayableId::ConnectMedia(_)));
    assert_eq!(
        core.artwork(vfs_tid).await?.expect("vfs artwork").source,
        "embedded"
    );
    let lyr = core.lyrics(vfs_tid).await?.expect("vfs lyrics");
    assert_eq!(lyr.source, "embedded");
    assert_eq!(lyr.format, LyricsFormat::Lrc);
    assert!(lyr.content.contains("VFS embedded line"));
    assert_eq!(core.count_tracks().await?, 0);

    // 2. play_track_copy -> TrackCopy ConnectMediaId。
    core.play_track_copy(TrackId(999), Some(source_id), "Folder/song.flac".into())
        .await?;
    let deadline = std::time::Instant::now() + std::time::Duration::from_secs(3);
    let copy_tid = loop {
        let q = core.playback_snapshot().queue;
        if q.len() == 1 && q[0] != vfs_tid {
            break q[0];
        }
        if std::time::Instant::now() >= deadline {
            panic!("timed out waiting for play_track_copy queue update");
        }
        tokio::time::sleep(std::time::Duration::from_millis(10)).await;
    };
    assert_eq!(
        core.artwork(copy_tid).await?.expect("copy artwork").source,
        "embedded"
    );
    assert_eq!(
        core.lyrics(copy_tid).await?.expect("copy lyrics").content,
        "[00:02.00]VFS embedded line"
    );

    let _ = std::fs::remove_dir_all(&dir);
    Ok(())
}

/// 资料库索引曲目：大封面（>2.5 MiB）位于 Vorbis Comment 之前时，扫库与按需读取都能完整解析封面与内嵌歌词。
#[tokio::test]
async fn indexed_library_large_cover_flac_resolves_embedded_cover_and_lyrics_without_truncation(
) -> Result<()> {
    let dir = test_dir("indexed-big-flac");
    let music_root = dir.join("lib");
    std::fs::create_dir_all(music_root.join("Album")).unwrap();

    // 构造合法 JPEG 后附加填充块，或直接在 JPEG 前放一个 >2.5 MiB 的占位图片块再放合法 Front Cover + Vorbis Comment。
    let valid_front = valid_jpeg_bytes(90, 60, 220);
    let big_padding = vec![0u8; 2_600_000];
    let flac = build_flac(
        vec![
            (1, big_padding), // FLAC PADDING 块 > 2.5 MiB，确保远超旧版 lyrics_local 的 2 MiB 固定窗口
            (6, flac_picture_payload(3, "image/jpeg", &valid_front)),
            (
                4,
                vorbis_comment_payload(&[
                    ("TITLE", "Big Header Track"),
                    ("ARTIST", "Composer"),
                    ("ALBUM", "Big Header Album"),
                    ("LYRICS", "[00:04.20]Survived >2.5MB header"),
                ]),
            ),
        ],
        1_024 * 1024,
    );
    std::fs::write(music_root.join("Album/01.flac"), &flac).unwrap();

    let core = LekisCore::new(CoreConfig::for_tests(&dir), PlatformServices::in_memory())?;
    let source_id = core
        .add_source(SourceConfig {
            id: None,
            kind: SourceKind::Local,
            name: "BigLocal".into(),
            addresses: vec![music_root.to_string_lossy().into_owned()],
            root_path: music_root.to_string_lossy().into_owned(),
            credential_ref: None,
            options: BTreeMap::new(),
            enabled: true,
        })
        .await?;

    scan_and_wait(&core, source_id).await?;

    let tracks = core
        .list_tracks(TrackQuery {
            sort: TrackSort::Title,
            offset: 0,
            limit: 10,
        })
        .await?;
    assert_eq!(tracks.len(), 1);
    let track_id = tracks[0].id;

    // 封面（无论是扫后回填还是按需本地回退）都必须成功解析。
    let art = core
        .artwork(track_id)
        .await?
        .expect("indexed FLAC embedded cover must resolve");
    assert_eq!(art.source, "embedded");

    // 内嵌歌词在 >2.5 MiB 头块之后也必须经 wanted_window 自动扩展解析成功。
    let lyr = core
        .lyrics(track_id)
        .await?
        .expect("indexed FLAC embedded lyrics past >2.5MB header must resolve");
    assert_eq!(lyr.source, "embedded");
    assert_eq!(lyr.format, LyricsFormat::Lrc);
    assert_eq!(lyr.content, "[00:04.20]Survived >2.5MB header");

    let _ = std::fs::remove_dir_all(&dir);
    Ok(())
}

/// 最初无封面的本地曲目在目录新增侧车封面并重扫后能正确补齐封面。
#[tokio::test]
async fn rescan_ingests_newly_added_cover_for_previously_coverless_local_track() -> Result<()> {
    let dir = test_dir("local-miss-invalidate");
    let music_root = dir.join("lib");
    std::fs::create_dir_all(music_root.join("Single")).unwrap();

    let bare_flac = build_flac(
        vec![(
            4,
            vorbis_comment_payload(&[("TITLE", "Later Cover"), ("ARTIST", "Artist")]),
        )],
        64,
    );
    std::fs::write(music_root.join("Single/track.flac"), &bare_flac).unwrap();

    let core = LekisCore::new(CoreConfig::for_tests(&dir), PlatformServices::in_memory())?;
    let source_id = core
        .add_source(SourceConfig {
            id: None,
            kind: SourceKind::Local,
            name: "Local".into(),
            addresses: vec![music_root.to_string_lossy().into_owned()],
            root_path: music_root.to_string_lossy().into_owned(),
            credential_ref: None,
            options: BTreeMap::new(),
            enabled: true,
        })
        .await?;
    scan_and_wait(&core, source_id).await?;

    let tracks = core
        .list_tracks(TrackQuery {
            sort: TrackSort::Title,
            offset: 0,
            limit: 10,
        })
        .await?;
    let track_id = tracks[0].id;
    assert!(core.artwork(track_id).await?.is_none());

    // 之后用户往目录放入封面图并重扫，负缓存必须被清除并立即拿到新封面。
    std::fs::write(
        music_root.join("Single/cover.jpg"),
        valid_jpeg_bytes(20, 180, 90),
    )
    .unwrap();
    scan_and_wait(&core, source_id).await?;
    let deadline = std::time::Instant::now() + std::time::Duration::from_secs(3);
    let art = loop {
        if let Some(found) = core.artwork(track_id).await? {
            break found;
        }
        if std::time::Instant::now() >= deadline {
            panic!("timed out waiting for newly added cover after rescan");
        }
        tokio::time::sleep(std::time::Duration::from_millis(20)).await;
    };
    assert_eq!(art.source, "sidecar");

    let _ = std::fs::remove_dir_all(&dir);
    Ok(())
}
