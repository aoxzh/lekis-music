#![allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]

use super::*;
use async_trait::async_trait;
use lekis_vfs::{DirEntry, FileMeta, VfsCapabilities};
use std::ops::Range;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::time::Duration;
use tokio::sync::Barrier;

fn unique_temp(tag: &str) -> std::path::PathBuf {
    let dir = std::env::temp_dir().join(format!(
        "lekis-sidecars-{tag}-{}-{}",
        std::process::id(),
        std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .unwrap()
            .as_nanos()
    ));
    std::fs::create_dir_all(&dir).unwrap();
    dir
}

/// 包装 `LocalVfs`，在 `write_atomic` 期间触发可选屏障并统计最大并发写数，用于验证按
/// `(SourceId, dir_path)` 细粒度门控的串行化与并发性。
struct InstrumentedVfs {
    inner: lekis_vfs::local::LocalVfs,
    in_flight_writes: AtomicUsize,
    max_in_flight_writes: AtomicUsize,
    write_delay: Option<Duration>,
    write_barrier: Option<Arc<Barrier>>,
}

impl InstrumentedVfs {
    fn new(
        root: &std::path::Path,
        write_delay: Option<Duration>,
        write_barrier: Option<Arc<Barrier>>,
    ) -> Self {
        Self {
            inner: lekis_vfs::local::LocalVfs::new(root).unwrap(),
            in_flight_writes: AtomicUsize::new(0),
            max_in_flight_writes: AtomicUsize::new(0),
            write_delay,
            write_barrier,
        }
    }

    fn max_in_flight(&self) -> usize {
        self.max_in_flight_writes.load(Ordering::Acquire)
    }
}

#[async_trait]
impl Vfs for InstrumentedVfs {
    fn kind(&self) -> lekis_types::SourceKind {
        self.inner.kind()
    }

    fn capabilities(&self) -> VfsCapabilities {
        self.inner.capabilities()
    }

    async fn list_dir(&self, dir: &VfsPath) -> Result<Vec<DirEntry>> {
        self.inner.list_dir(dir).await
    }

    async fn stat(&self, path: &VfsPath) -> Result<FileMeta> {
        self.inner.stat(path).await
    }

    async fn read_range(&self, path: &VfsPath, range: Range<u64>) -> Result<Bytes> {
        self.inner.read_range(path, range).await
    }

    async fn write_atomic(&self, path: &VfsPath, data: Bytes) -> Result<()> {
        let active = self.in_flight_writes.fetch_add(1, Ordering::AcqRel) + 1;
        self.max_in_flight_writes
            .fetch_max(active, Ordering::AcqRel);
        if let Some(barrier) = &self.write_barrier {
            barrier.wait().await;
        }
        if let Some(delay) = self.write_delay {
            tokio::time::sleep(delay).await;
        }
        let res = self.inner.write_atomic(path, data).await;
        self.in_flight_writes.fetch_sub(1, Ordering::AcqRel);
        res
    }

    async fn create_dir_all(&self, path: &VfsPath) -> Result<()> {
        self.inner.create_dir_all(path).await
    }

    async fn delete_file(&self, path: &VfsPath) -> Result<()> {
        self.inner.delete_file(path).await
    }
}

#[tokio::test]
async fn existing_vtt_blocks_automatic_lyrics_writeback() {
    let root = unique_temp("vtt-write");
    let audio = VfsPath::parse("song.flac").unwrap();
    let vfs = lekis_vfs::local::LocalVfs::new(&root).unwrap();
    let lyrics = Lyrics {
        format: LyricsFormat::Lrc,
        content: "[00:01.00]new".into(),
        source: "manual".into(),
        offset_ms: 0,
        confidence: 1.0,
    };
    for name in ["song.vtt", "song.VTT"] {
        std::fs::write(root.join(name), "original").unwrap();
        let names_lower = HashSet::from([name.to_ascii_lowercase()]);
        persist_lyrics(&vfs, &audio, &lyrics, &names_lower, false)
            .await
            .unwrap();
        assert!(!root.join("song.lrc").exists());
        persist_lyrics(&vfs, &audio, &lyrics, &names_lower, true)
            .await
            .unwrap();
        assert_eq!(
            std::fs::read_to_string(root.join("song.lrc")).unwrap(),
            lyrics.content
        );
        assert_eq!(
            std::fs::read_to_string(root.join(name)).unwrap(),
            "original"
        );
        std::fs::remove_file(root.join("song.lrc")).unwrap();
        std::fs::remove_file(root.join(name)).unwrap();
    }
    std::fs::remove_dir_all(root).unwrap();
}

#[tokio::test]
async fn dir_meta_round_trip_and_cleanup() {
    let root = unique_temp("dir-meta");
    let vfs = lekis_vfs::local::LocalVfs::new(&root).unwrap();
    let locks = DirMetaLocks::default();
    let dir = VfsPath::root();

    // 空更新不会在干净目录里创建多余的 .lekis-meta.json。
    update_dir_meta(
        &locks,
        SourceId(1),
        &vfs,
        &dir,
        "a.flac",
        MetaUpdate {
            overlay: None,
            tag_overrides: None,
            lyrics_offset_ms: None,
            clear_lyrics_miss: false,
            clear_artwork_miss: false,
            mark_lyrics_miss: false,
            mark_artwork_miss: false,
        },
    )
    .await
    .unwrap();
    assert!(!root.join(DIR_META_FILE).exists());

    // 写入手工标签覆盖层、歌词偏移与负缓存标记。
    let overrides = TrackTagOverrides {
        title: Some("晴天 (Live)".into()),
        year: Some(2004),
        ..Default::default()
    };
    update_dir_meta(
        &locks,
        SourceId(1),
        &vfs,
        &dir,
        "a.flac",
        MetaUpdate {
            overlay: None,
            tag_overrides: Some(overrides.clone()),
            lyrics_offset_ms: Some(-350),
            clear_lyrics_miss: false,
            clear_artwork_miss: false,
            mark_lyrics_miss: false,
            mark_artwork_miss: true,
        },
    )
    .await
    .unwrap();
    let loaded = read_dir_meta(&vfs, &dir).await.unwrap().unwrap();
    assert_eq!(loaded.version, DIR_META_VERSION);
    let entry = loaded.tracks.get("a.flac").unwrap();
    assert_eq!(entry.tag_overrides.as_ref(), Some(&overrides));
    assert_eq!(entry.lyrics_offset_ms, Some(-350));
    assert!(entry.artwork_missed_at_ms.is_some());

    // 清空全部字段后自动删掉空文件，保持目录整洁。
    update_dir_meta(
        &locks,
        SourceId(1),
        &vfs,
        &dir,
        "a.flac",
        MetaUpdate {
            overlay: None,
            tag_overrides: None,
            lyrics_offset_ms: None,
            clear_lyrics_miss: true,
            clear_artwork_miss: true,
            mark_lyrics_miss: false,
            mark_artwork_miss: false,
        },
    )
    .await
    .unwrap();
    assert!(!root.join(DIR_META_FILE).exists());

    std::fs::remove_dir_all(root).unwrap();
}

#[tokio::test]
async fn dir_meta_preserves_newer_format_version() {
    let root = unique_temp("dir-meta-future");
    let vfs = lekis_vfs::local::LocalVfs::new(&root).unwrap();
    let locks = DirMetaLocks::default();
    let raw = r#"{"version":99,"tracks":{"future.flac":{"updated_at_ms":1}}}"#;
    std::fs::write(root.join(DIR_META_FILE), raw).unwrap();

    assert!(read_dir_meta(&vfs, &VfsPath::root())
        .await
        .unwrap()
        .is_none());
    update_dir_meta(
        &locks,
        SourceId(1),
        &vfs,
        &VfsPath::root(),
        "a.flac",
        MetaUpdate {
            overlay: None,
            tag_overrides: None,
            lyrics_offset_ms: Some(120),
            clear_lyrics_miss: false,
            clear_artwork_miss: false,
            mark_lyrics_miss: false,
            mark_artwork_miss: false,
        },
    )
    .await
    .unwrap();
    assert_eq!(
        std::fs::read_to_string(root.join(DIR_META_FILE)).unwrap(),
        raw
    );

    std::fs::remove_dir_all(root).unwrap();
}

#[tokio::test]
async fn dir_meta_locks_serialize_same_source_and_dir() {
    let root = unique_temp("dir-meta-serial");
    let album = root.join("Album");
    std::fs::create_dir_all(&album).unwrap();
    let vfs = Arc::new(InstrumentedVfs::new(
        &root,
        Some(Duration::from_millis(40)),
        None,
    ));
    let locks = Arc::new(DirMetaLocks::default());
    let dir = VfsPath::parse("Album").unwrap();

    let mut handles = Vec::new();
    for (name, offset) in [("a.flac", 100), ("b.flac", 200), ("c.flac", 300)] {
        let locks = locks.clone();
        let vfs = vfs.clone();
        let dir = dir.clone();
        handles.push(tokio::spawn(async move {
            update_dir_meta(
                &locks,
                SourceId(7),
                vfs.as_ref(),
                &dir,
                name,
                MetaUpdate {
                    overlay: None,
                    tag_overrides: None,
                    lyrics_offset_ms: Some(offset),
                    clear_lyrics_miss: false,
                    clear_artwork_miss: false,
                    mark_lyrics_miss: false,
                    mark_artwork_miss: false,
                },
            )
            .await
            .unwrap();
        }));
    }
    for handle in handles {
        handle.await.unwrap();
    }

    assert_eq!(
        vfs.max_in_flight(),
        1,
        "same (source_id, dir) writes must be serialized"
    );
    let loaded = read_dir_meta(vfs.as_ref(), &dir).await.unwrap().unwrap();
    assert_eq!(loaded.tracks.len(), 3);
    assert_eq!(loaded.tracks["a.flac"].lyrics_offset_ms, Some(100));
    assert_eq!(loaded.tracks["b.flac"].lyrics_offset_ms, Some(200));
    assert_eq!(loaded.tracks["c.flac"].lyrics_offset_ms, Some(300));

    std::fs::remove_dir_all(root).unwrap();
}

#[tokio::test]
async fn dir_meta_locks_allow_concurrent_different_dirs_sources_and_instances() {
    let root = unique_temp("dir-meta-parallel");
    std::fs::create_dir_all(root.join("AlbumA")).unwrap();
    std::fs::create_dir_all(root.join("AlbumB")).unwrap();

    // 1. 同一音源不同目录必须可并发写入（用 2-party Barrier 验证，如被全局锁串行化则会超时）。
    {
        let barrier = Arc::new(Barrier::new(2));
        let vfs = Arc::new(InstrumentedVfs::new(&root, None, Some(barrier)));
        let locks = Arc::new(DirMetaLocks::default());
        let a = tokio::spawn({
            let locks = locks.clone();
            let vfs = vfs.clone();
            async move {
                update_dir_meta(
                    &locks,
                    SourceId(1),
                    vfs.as_ref(),
                    &VfsPath::parse("AlbumA").unwrap(),
                    "a.flac",
                    MetaUpdate {
                        overlay: None,
                        tag_overrides: None,
                        lyrics_offset_ms: Some(10),
                        clear_lyrics_miss: false,
                        clear_artwork_miss: false,
                        mark_lyrics_miss: false,
                        mark_artwork_miss: false,
                    },
                )
                .await
                .unwrap();
            }
        });
        let b = tokio::spawn({
            let locks = locks.clone();
            let vfs = vfs.clone();
            async move {
                update_dir_meta(
                    &locks,
                    SourceId(1),
                    vfs.as_ref(),
                    &VfsPath::parse("AlbumB").unwrap(),
                    "b.flac",
                    MetaUpdate {
                        overlay: None,
                        tag_overrides: None,
                        lyrics_offset_ms: Some(20),
                        clear_lyrics_miss: false,
                        clear_artwork_miss: false,
                        mark_lyrics_miss: false,
                        mark_artwork_miss: false,
                    },
                )
                .await
                .unwrap();
            }
        });
        tokio::time::timeout(Duration::from_secs(3), async {
            a.await.unwrap();
            b.await.unwrap();
        })
        .await
        .expect("different dirs on the same source must not block each other");
        assert_eq!(vfs.max_in_flight(), 2);
    }

    // 2. 不同音源同名目录必须可并发写入。
    {
        let root_src1 = root.join("src1");
        let root_src2 = root.join("src2");
        std::fs::create_dir_all(root_src1.join("Shared")).unwrap();
        std::fs::create_dir_all(root_src2.join("Shared")).unwrap();
        let barrier = Arc::new(Barrier::new(2));
        let vfs1 = Arc::new(InstrumentedVfs::new(
            &root_src1,
            None,
            Some(barrier.clone()),
        ));
        let vfs2 = Arc::new(InstrumentedVfs::new(&root_src2, None, Some(barrier)));
        let locks = Arc::new(DirMetaLocks::default());
        let dir = VfsPath::parse("Shared").unwrap();
        let a = tokio::spawn({
            let locks = locks.clone();
            let dir = dir.clone();
            async move {
                update_dir_meta(
                    &locks,
                    SourceId(10),
                    vfs1.as_ref(),
                    &dir,
                    "a.flac",
                    MetaUpdate {
                        overlay: None,
                        tag_overrides: None,
                        lyrics_offset_ms: Some(30),
                        clear_lyrics_miss: false,
                        clear_artwork_miss: false,
                        mark_lyrics_miss: false,
                        mark_artwork_miss: false,
                    },
                )
                .await
                .unwrap();
            }
        });
        let b = tokio::spawn({
            let locks = locks.clone();
            async move {
                update_dir_meta(
                    &locks,
                    SourceId(20),
                    vfs2.as_ref(),
                    &dir,
                    "b.flac",
                    MetaUpdate {
                        overlay: None,
                        tag_overrides: None,
                        lyrics_offset_ms: Some(40),
                        clear_lyrics_miss: false,
                        clear_artwork_miss: false,
                        mark_lyrics_miss: false,
                        mark_artwork_miss: false,
                    },
                )
                .await
                .unwrap();
            }
        });
        tokio::time::timeout(Duration::from_secs(3), async {
            a.await.unwrap();
            b.await.unwrap();
        })
        .await
        .expect("different sources with the same dir path must not block each other");
    }

    // 3. 不同 `DirMetaLocks` 实例互不干扰。
    {
        let root_inst1 = root.join("inst1");
        let root_inst2 = root.join("inst2");
        std::fs::create_dir_all(root_inst1.join("Same")).unwrap();
        std::fs::create_dir_all(root_inst2.join("Same")).unwrap();
        let barrier = Arc::new(Barrier::new(2));
        let vfs1 = Arc::new(InstrumentedVfs::new(
            &root_inst1,
            None,
            Some(barrier.clone()),
        ));
        let vfs2 = Arc::new(InstrumentedVfs::new(&root_inst2, None, Some(barrier)));
        let locks1 = Arc::new(DirMetaLocks::default());
        let locks2 = Arc::new(DirMetaLocks::default());
        let dir = VfsPath::parse("Same").unwrap();
        let a = tokio::spawn({
            let dir = dir.clone();
            async move {
                update_dir_meta(
                    &locks1,
                    SourceId(1),
                    vfs1.as_ref(),
                    &dir,
                    "a.flac",
                    MetaUpdate {
                        overlay: None,
                        tag_overrides: None,
                        lyrics_offset_ms: Some(50),
                        clear_lyrics_miss: false,
                        clear_artwork_miss: false,
                        mark_lyrics_miss: false,
                        mark_artwork_miss: false,
                    },
                )
                .await
                .unwrap();
            }
        });
        let b = tokio::spawn(async move {
            update_dir_meta(
                &locks2,
                SourceId(1),
                vfs2.as_ref(),
                &dir,
                "b.flac",
                MetaUpdate {
                    overlay: None,
                    tag_overrides: None,
                    lyrics_offset_ms: Some(60),
                    clear_lyrics_miss: false,
                    clear_artwork_miss: false,
                    mark_lyrics_miss: false,
                    mark_artwork_miss: false,
                },
            )
            .await
            .unwrap();
        });
        tokio::time::timeout(Duration::from_secs(3), async {
            a.await.unwrap();
            b.await.unwrap();
        })
        .await
        .expect("distinct DirMetaLocks instances must not block each other");
    }

    std::fs::remove_dir_all(root).unwrap();
}

#[tokio::test]
async fn dir_meta_locks_prunes_idle_entries() {
    let locks = DirMetaLocks::default();
    for i in 0..(DIR_META_LOCK_PRUNE_THRESHOLD * 2 + 10) {
        let dir = VfsPath::parse(&format!("dir-{i}")).unwrap();
        let guard = locks.lock(SourceId(1), &dir).await;
        drop(guard);
    }
    assert!(
        locks.tracked_entries() <= DIR_META_LOCK_PRUNE_THRESHOLD,
        "idle weak entries should be pruned (tracked={})",
        locks.tracked_entries()
    );
}

#[tokio::test]
async fn hydrate_source_after_scan_reuses_cover_lyrics_and_dir_meta_for_nas_mode() {
    let root = unique_temp("hydrate");
    let music = root.join("music");
    let album_dir = music.join("Jay").join("Yeh");
    std::fs::create_dir_all(&album_dir).unwrap();
    std::fs::write(album_dir.join("01.flac"), b"dummy-audio").unwrap();

    // 写一张合法的 JPEG cover.jpg + 同名 .lrc + .lekis-meta.json（模拟 A 设备落盘结果）。
    let img = image::RgbImage::from_fn(8, 8, |x, y| image::Rgb([x as u8 * 20, y as u8 * 20, 90]));
    let mut jpg = Vec::new();
    image::DynamicImage::ImageRgb8(img)
        .write_to(
            &mut std::io::Cursor::new(&mut jpg),
            image::ImageFormat::Jpeg,
        )
        .unwrap();
    std::fs::write(album_dir.join("cover.jpg"), &jpg).unwrap();
    std::fs::write(album_dir.join("01.lrc"), "[00:01.00]故事的小黄花\n").unwrap();
    let meta_json = serde_json::json!({
        "version": 1,
        "tracks": {
            "01.flac": {
                "tag_overrides": { "title": "晴天 (修)", "year": 2003 },
                "lyrics_offset_ms": 250,
                "updated_at_ms": 1700000000000i64
            }
        }
    });
    std::fs::write(
        album_dir.join(DIR_META_FILE),
        serde_json::to_vec_pretty(&meta_json).unwrap(),
    )
    .unwrap();

    let core = crate::LekisCore::with_runtime(
        crate::CoreConfig::for_tests(&root),
        crate::PlatformServices::in_memory(),
        tokio::runtime::Handle::current(),
    )
    .unwrap();
    let services = core.services.clone();
    let source_id = services
        .library
        .add_source(lekis_types::SourceConfig {
            id: None,
            kind: lekis_types::SourceKind::Smb,
            name: "nas".into(),
            addresses: vec!["smb://nas/music".into()],
            root_path: String::new(),
            credential_ref: None,
            options: BTreeMap::new(),
            enabled: true,
        })
        .await
        .unwrap();
    services
        .library
        .upsert_scanned(vec![lekis_library::ScannedFile {
            source_id,
            path: "Jay/Yeh/01.flac".into(),
            size: 11,
            mtime_ms: 100,
            tags: lekis_library::ScannedTags {
                title: "01".into(),
                artists: vec!["周杰伦".into()],
                album: Some("叶惠美".into()),
                duration_ms: 269_000,
                ..Default::default()
            },
        }])
        .await
        .unwrap();
    let tracks = services
        .library
        .list_track_rows(TrackQuery {
            sort: TrackSort::Title,
            offset: 0,
            limit: 10,
        })
        .await
        .unwrap();
    let track_id = tracks[0].id;
    let vfs: Arc<dyn Vfs> = Arc::new(lekis_vfs::local::LocalVfs::new(&music).unwrap());

    // 以 NAS 模式（include_embedded_artwork = false）执行扫描后侧车复用。
    hydrate_source_after_scan(
        services.clone(),
        source_id,
        lekis_types::SourceKind::WebDav,
        vfs,
        false,
        false,
        false,
        std::collections::HashMap::new(),
        Vec::new(),
        None,
    )
    .await
    .unwrap();

    assert!(
        services
            .library
            .effective_artwork(track_id)
            .await
            .unwrap()
            .is_some_and(|a| a.source == "sidecar"),
        "NAS scan should ingest cover.jpg sidecar"
    );
    let lyr = services
        .library
        .active_lyrics(track_id)
        .await
        .unwrap()
        .expect("NAS scan should ingest 01.lrc sidecar");
    assert_eq!(lyr.source, "sidecar");
    assert_eq!(lyr.offset_ms, 250);
    assert!(lyr.content.contains("故事的小黄花"));
    let track = services.library.get_track(track_id).await.unwrap();
    assert_eq!(track.title, "晴天 (修)");
    assert_eq!(track.year, Some(2003));

    drop(core);
    let _ = std::fs::remove_dir_all(root);
}

#[tokio::test]
async fn mixed_album_folder_writes_track_cover_instead_of_cover_jpg() {
    let root = unique_temp("mixed-dir");
    let music = root.join("music");
    let singles = music.join("Singles");
    std::fs::create_dir_all(&singles).unwrap();
    std::fs::write(singles.join("a.flac"), b"a").unwrap();
    std::fs::write(singles.join("b.flac"), b"b").unwrap();

    let core = crate::LekisCore::with_runtime(
        crate::CoreConfig::for_tests(&root),
        crate::PlatformServices::in_memory(),
        tokio::runtime::Handle::current(),
    )
    .unwrap();
    let services = core.services.clone();
    let source_id = services
        .library
        .add_source(lekis_types::SourceConfig {
            id: None,
            kind: lekis_types::SourceKind::Local,
            name: "local".into(),
            addresses: vec![music.to_string_lossy().into_owned()],
            root_path: String::new(),
            credential_ref: None,
            options: BTreeMap::new(),
            enabled: true,
        })
        .await
        .unwrap();
    services
        .library
        .upsert_scanned(vec![
            lekis_library::ScannedFile {
                source_id,
                path: "Singles/a.flac".into(),
                size: 1,
                mtime_ms: 1,
                tags: lekis_library::ScannedTags {
                    title: "Alpha".into(),
                    artists: vec!["Artist A".into()],
                    album: Some("Album A".into()),
                    duration_ms: 180_000,
                    ..Default::default()
                },
            },
            lekis_library::ScannedFile {
                source_id,
                path: "Singles/b.flac".into(),
                size: 1,
                mtime_ms: 1,
                tags: lekis_library::ScannedTags {
                    title: "Beta".into(),
                    artists: vec!["Artist B".into()],
                    album: Some("Album B".into()),
                    duration_ms: 200_000,
                    ..Default::default()
                },
            },
        ])
        .await
        .unwrap();
    let rows = services
        .library
        .list_track_rows(TrackQuery {
            sort: TrackSort::Title,
            offset: 0,
            limit: 10,
        })
        .await
        .unwrap();
    let track_a = services.library.get_track(rows[0].id).await.unwrap();
    let img = image::RgbImage::from_fn(8, 8, |x, y| image::Rgb([x as u8 * 10, y as u8 * 20, 40]));
    let mut png = Vec::new();
    image::DynamicImage::ImageRgb8(img)
        .write_to(&mut std::io::Cursor::new(&mut png), image::ImageFormat::Png)
        .unwrap();
    crate::enrich::store_artwork_bytes(
        &services.config.cache_dir,
        &services.library,
        crate::enrich::ArtworkTarget {
            track_id: Some(track_a.id),
            album_id: track_a.album_id,
            replace_album: true,
        },
        png,
        "itunes",
    )
    .await
    .unwrap();

    persist_for_track(&services, track_a.id, false)
        .await
        .unwrap();
    assert!(
        !singles.join("cover.jpg").exists(),
        "mixed-album directory must not get a shared cover.jpg"
    );
    assert!(
        singles.join("a.jpg").exists(),
        "mixed-album track should receive track-specific a.jpg"
    );

    drop(core);
    let _ = std::fs::remove_dir_all(root);
}

#[test]
fn jpeg_sidecar_round_trips_a_webp_image() {
    let source =
        image::RgbImage::from_fn(8, 8, |x, y| image::Rgb([x as u8 * 16, y as u8 * 16, 128]));
    let mut webp = Vec::new();
    image::DynamicImage::ImageRgb8(source)
        .write_to(
            &mut std::io::Cursor::new(&mut webp),
            image::ImageFormat::WebP,
        )
        .unwrap();
    let jpeg = webp_to_jpeg(&webp).unwrap();
    assert!(jpeg.starts_with(&[0xFF, 0xD8, 0xFF]));
    let decoded = image::load_from_memory_with_format(&jpeg, image::ImageFormat::Jpeg).unwrap();
    assert_eq!(decoded.width(), 8);
    assert_eq!(decoded.height(), 8);
}

#[tokio::test]
async fn concurrent_first_write_update_dir_meta_preserves_both_tracks() {
    let root = unique_temp("concurrent-first-meta");
    let album_dir = root.join("Album");
    std::fs::create_dir_all(&album_dir).unwrap();
    let vfs: Arc<dyn Vfs> = Arc::new(lekis_vfs::LocalVfs::new(&root).unwrap());
    let locks = Arc::new(DirMetaLocks::default());
    let dir = VfsPath::parse("Album").unwrap();
    let source_id = SourceId(9);

    let u1 = MetaUpdate {
        overlay: None,
        tag_overrides: None,
        lyrics_offset_ms: Some(150),
        clear_lyrics_miss: false,
        clear_artwork_miss: false,
        mark_lyrics_miss: false,
        mark_artwork_miss: false,
    };
    let u2 = MetaUpdate {
        overlay: None,
        tag_overrides: None,
        lyrics_offset_ms: Some(-250),
        clear_lyrics_miss: false,
        clear_artwork_miss: false,
        mark_lyrics_miss: false,
        mark_artwork_miss: false,
    };

    let (r1, r2) = tokio::join!(
        update_dir_meta(&locks, source_id, vfs.as_ref(), &dir, "01.flac", u1),
        update_dir_meta(&locks, source_id, vfs.as_ref(), &dir, "02.flac", u2),
    );
    r1.unwrap();
    r2.unwrap();

    let meta = read_dir_meta(vfs.as_ref(), &dir)
        .await
        .unwrap()
        .expect(".lekis-meta.json should exist");
    assert_eq!(
        meta.tracks.get("01.flac").and_then(|t| t.lyrics_offset_ms),
        Some(150)
    );
    assert_eq!(
        meta.tracks.get("02.flac").and_then(|t| t.lyrics_offset_ms),
        Some(-250)
    );

    let _ = std::fs::remove_dir_all(root);
}
