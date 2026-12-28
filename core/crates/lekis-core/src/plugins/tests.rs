use super::*;
use std::io::Write;
use std::sync::atomic::{AtomicU32, Ordering};

static NEXT: AtomicU32 = AtomicU32::new(0);

fn test_root(name: &str) -> PathBuf {
    let id = NEXT.fetch_add(1, Ordering::SeqCst);
    let root = std::env::temp_dir().join(format!(
        "lekis-plugin-manager-{name}-{}-{id}",
        std::process::id()
    ));
    let _ = fs::remove_dir_all(&root);
    fs::create_dir_all(&root).unwrap();
    root
}

fn manifest_json(id: &str) -> String {
    format!(
        r#"{{
            "id": "{id}",
            "name": "测试插件",
            "version": "1.2.3",
            "apiVersion": "1.0",
            "minAppVersion": "0.1.0",
            "runtime": "js",
            "entry": "index.js",
            "kinds": ["lyrics"],
            "permissions": {{ "network": ["example.com"], "storageKb": 2048 }},
            "settings": [
                {{ "key": "preferSynced", "type": "boolean", "label": "优先同步歌词", "default": true }},
                {{ "key": "apiKey", "type": "password", "label": "API key" }}
            ]
        }}"#
    )
}

fn write_plugin(directory: &Path, id: &str) {
    fs::create_dir_all(directory).unwrap();
    fs::write(directory.join("plugin.json"), manifest_json(id)).unwrap();
    fs::write(
        directory.join("index.js"),
        "export function lyrics() { return null; }\n",
    )
    .unwrap();
}

fn open_manager(root: &Path) -> (Library, PluginManager) {
    let library = Library::open(&root.join("library.sqlite")).unwrap();
    let manager = PluginManager::new(root, library.clone());
    (library, manager)
}

fn write_zip(path: &Path, name: &str, id: &str, top_level_folder: bool) {
    let file = fs::File::create(path).unwrap();
    let mut zip = zip::ZipWriter::new(file);
    let options = zip::write::SimpleFileOptions::default();
    let prefix = if top_level_folder {
        format!("{name}/")
    } else {
        String::new()
    };
    zip.start_file(format!("{prefix}plugin.json"), options)
        .unwrap();
    zip.write_all(manifest_json(id).as_bytes()).unwrap();
    zip.start_file(format!("{prefix}index.js"), options)
        .unwrap();
    zip.write_all(b"export function lyrics() { return null; }\n")
        .unwrap();
    zip.finish().unwrap();
}

fn write_source_plugin(root: &Path, source: &str) -> PathBuf {
    write_source_plugin_process(root, source, "printf")
}

/// 同 [`write_source_plugin`]，但声明要启动的外部程序由调用方指定
/// （Windows 上没有 `printf`，测试要用 `cmd`）。
fn write_source_plugin_process(root: &Path, source: &str, process: &str) -> PathBuf {
    let directory = root.join("source");
    fs::create_dir_all(&directory).unwrap();
    fs::write(
        directory.join("plugin.json"),
        format!(
            r#"{{
        "id":"dev.lekis.test.source", "name":"Source", "version":"1.0.0",
        "apiVersion":"1.0", "minAppVersion":"0.1.0", "runtime":"js", "entry":"index.js",
        "kinds":["source"], "permissions":{{"network":["media.example.com"], "process":["{process}"],
            "requestHeaders":{{"media.example.com":{{}}}}}},
        "settings":[{{"key":"prefix","label":"Prefix","type":"string","default":"default"}}]
    }}"#
        ),
    )
    .unwrap();
    fs::write(directory.join("index.js"), source).unwrap();
    directory
}

#[tokio::test]
async fn video_pages_require_the_video_kind_and_a_permitted_https_url() -> Result<()> {
    let root = test_root("video-page");
    let directory = root.join("video");
    fs::create_dir_all(&directory)?;
    fs::write(
        directory.join("plugin.json"),
        r#"{
            "id":"dev.lekis.test.video", "name":"Video", "version":"1.0.0",
            "apiVersion":"1.2", "minAppVersion":"0.1.0", "runtime":"js", "entry":"index.js",
            "kinds":["source","video"],
            "permissions":{"network":["player.example.com"]}
        }"#,
    )?;
    fs::write(
        directory.join("index.js"),
        r#"export function video(p) {
            if (p.id === "good") return { url: "https://player.example.com/watch?id=good", title: " MV " };
            if (p.id === "http") return { url: "http://player.example.com/watch" };
            if (p.id === "other") return { url: "https://evil.example.net/watch" };
            if (p.id === "credentials") return { url: "https://user:pass@player.example.com/watch" };
            return { url: "not a url" };
        }"#,
    )?;
    let (_, manager) = open_manager(&root);
    manager.install(&directory).await?;
    let lyrics = root.join("lyrics");
    write_plugin(&lyrics, "dev.lekis.test.lyrics");
    manager.install(&lyrics).await?;

    let target = manager.video("dev.lekis.test.video", "good").await.unwrap();
    assert_eq!(target.url, "https://player.example.com/watch?id=good");
    assert_eq!(target.title.as_deref(), Some("MV"));
    for (id, code) in [
        ("http", ErrorCode::Unsupported),
        ("other", ErrorCode::Unsupported),
        ("credentials", ErrorCode::Unsupported),
        ("bad", ErrorCode::InvalidArgument),
    ] {
        assert_eq!(
            manager
                .video("dev.lekis.test.video", id)
                .await
                .unwrap_err()
                .code,
            code,
            "{id}"
        );
    }
    assert_eq!(
        manager
            .video("dev.lekis.test.lyrics", "good")
            .await
            .unwrap_err()
            .code,
        ErrorCode::Unsupported
    );
    Ok(())
}

#[tokio::test]
async fn video_playback_example_maps_bilibili_and_youtube() -> Result<()> {
    let root = test_root("video-playback-example");
    let example = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("../../../plugin-sdk/examples/video-playback");
    let (_, manager) = open_manager(&root);
    manager.install(&example).await?;

    let bilibili = manager
        .resolve_video(
            "dev.lekis.video-playback",
            "dev.mygo.bilibili",
            "BV1GJ411x7h7",
            None,
            &[],
        )
        .await?;
    assert_eq!(
        bilibili.url,
        "https://player.bilibili.com/player.html?bvid=BV1GJ411x7h7&p=1"
    );
    let youtube = manager
        .resolve_video(
            "dev.lekis.video-playback",
            "com.example.youtube-music",
            "abc123",
            None,
            &[],
        )
        .await?;
    assert_eq!(youtube.url, "https://www.youtube.com/watch?v=abc123");
    Ok(())
}

#[tokio::test]
async fn enabled_lyrics_plugins_receive_metadata_without_foreign_track_ids() -> Result<()> {
    let root = test_root("lyric-provider-flow");
    let source = write_source_plugin(&root, "export function search() { return {items:[{id:'ExactA',title:'Song',artists:['Singer']}]}; }");
    let (_, manager) = open_manager(&root);
    manager.install(&source).await?;
    let item = manager
        .search("dev.lekis.test.source", "Song", 1)
        .await?
        .tracks
        .remove(0);
    let plugin_id = "dev.lekis.test.lyrics";
    let directory = root.join("lyric-provider");
    write_plugin(&directory, plugin_id);
    fs::write(directory.join("index.js"), "export function lyrics(p) { return p.id == null && p.track.title === 'Song' ? {format:'lrc',content:'[00:01]sample',confidence:1} : null; }")?;
    manager.install(&directory).await?;
    let hint = lekis_enrich::TrackHint {
        title: "Song".into(),
        ..Default::default()
    };
    let rows = manager
        .lyric_candidates(manager.list().await?, item.id, &hint)
        .await?;
    assert_eq!(rows.len(), 1);
    assert_eq!(rows[0].payload.content, "[00:01]sample");
    assert!(rows[0].provider_confidence < lekis_enrich::AUTO_APPLY_THRESHOLD);
    manager.set_enabled(plugin_id, false).await?;
    assert!(manager
        .lyric_candidates(manager.list().await?, item.id, &hint)
        .await?
        .is_empty());
    Ok(())
}

#[tokio::test]
async fn builtin_qq_skips_only_its_legacy_example() -> Result<()> {
    let root = test_root("builtin-qq");
    let (library, manager) = open_manager(&root);
    let source = write_source_plugin(
        &root,
        "export function search() { return {items:[{id:'1',title:'Song'}]}; }",
    );
    manager.install(&source).await?;
    let track = manager
        .search("dev.lekis.test.source", "Song", 1)
        .await?
        .tracks
        .remove(0);
    for id in ["dev.lekis.example.qq-lyrics", "dev.lekis.test.other-lyrics"] {
        let directory = root.join(id);
        write_plugin(&directory, id);
        fs::write(
            directory.join("index.js"),
            "export function lyrics() { return {format:'lrc',content:'[00:01]sample'}; }",
        )?;
        manager.install(&directory).await?;
    }
    let pipeline = crate::enrich::EnrichPipeline::new(&crate::CoreConfig::for_tests(&root));
    pipeline
        .fetch_plugin_lyrics(&library, &manager, track.id)
        .await?;
    let versions = library.list_lyrics(track.id).await?;
    assert_eq!(versions.len(), 1);
    assert_eq!(
        versions[0].lyrics.source,
        "plugin:dev.lekis.test.other-lyrics"
    );
    Ok(())
}

#[tokio::test]
async fn source_search_keeps_queue_references_and_resolves_fresh_streams() -> Result<()> {
    let root = test_root("source-flow");
    let source = write_source_plugin(
        &root,
        r#"
        export function search(p) {
            return {items:[{id:p.query,title:host.setting('prefix') + p.query,artists:['Artist'],durationMs:12000}]};
        }
        export async function stream(p) {
            const count = Number(await host.storage.get('count') || 0) + 1;
            await host.storage.set('count', String(count));
            return {url:'https://media.example.com/' + p.id + '?call=' + count,headers:{'User-Agent':'Lekis'}};
        }
    "#,
    );
    let (library, manager) = open_manager(&root);
    manager.install(&source).await?;
    manager
        .set_setting("dev.lekis.test.source", "prefix", "saved-")
        .await?;
    let first = manager
        .search("dev.lekis.test.source", "one", 10)
        .await?
        .tracks;
    assert_eq!(first[0].title, "saved-one");
    let second = manager
        .search("dev.lekis.test.source", "two", 10)
        .await?
        .tracks;
    assert_ne!(first[0].id, second[0].id);
    assert_eq!(library.get_track(first[0].id).await?.title, "saved-one");
    assert_eq!(
        manager
            .search("dev.lekis.test.source", "one", 10)
            .await?
            .tracks[0]
            .id,
        first[0].id
    );
    let manager = Arc::new(manager);
    let resolver = crate::resolver::Resolver::new(
        library.clone(),
        Arc::new(crate::selection::SourceHealth::new()),
        Arc::new(crate::MemoryCredentialStore::default()),
    )
    .with_plugins(manager.clone());
    for call in 1..=2 {
        let media = resolver.resolve(first[0].id).await?;
        match media.location {
            lekis_playback::MediaLocation::Url { url, headers } => {
                assert_eq!(url, format!("https://media.example.com/one?call={call}"));
                assert_eq!(headers, vec![("User-Agent".into(), "Lekis".into())]);
            }
            _ => panic!("expected plugin URL"),
        }
        assert_eq!(media.duration_hint_ms, 12000);
    }
    manager.set_enabled("dev.lekis.test.source", false).await?;
    assert_eq!(
        resolver.resolve(first[0].id).await.unwrap_err().code,
        ErrorCode::Unsupported
    );
    let _ = fs::remove_dir_all(root);
    Ok(())
}

#[tokio::test]
async fn alternate_source_filters_and_resolves_after_restart() -> Result<()> {
    const ROOT_ENV: &str = "LEKIS_TEST_ALTERNATE_SOURCE_RESTART_DIR";
    let Some(root) = std::env::var_os(ROOT_ENV) else {
        let root = test_root("alternate-source");
        for phase in ["seed", "reopen"] {
            let output = std::process::Command::new(std::env::current_exe()?)
                .args([
                    "--exact",
                    "plugins::tests::alternate_source_filters_and_resolves_after_restart",
                ])
                .env(ROOT_ENV, &root)
                .output()?;
            assert!(
                output.status.success(),
                "{phase}: {}\n{}",
                String::from_utf8_lossy(&output.stdout),
                String::from_utf8_lossy(&output.stderr)
            );
            assert_eq!(root.join("expected.json").exists(), phase == "seed");
        }
        fs::remove_dir_all(root)?;
        return Ok(());
    };
    let root = PathBuf::from(root);
    let expected = root.join("expected.json");
    let plugin = "dev.lekis.test.source";
    let core = crate::LekisCore::with_runtime(
        crate::CoreConfig::for_tests(&root),
        crate::PlatformServices::in_memory(),
        tokio::runtime::Handle::current(),
    )?;
    if !expected.exists() {
        let source = write_source_plugin(
            &root,
            r#"
        export function search(p) {
            const ids = p.query === 'original' ? ['original'] :
                ['original','expired','forbidden','alternative','alternative','second'];
            return {items: ids.map(id => ({id,title:id,artists:['Artist'],durationMs:8000}))};
        }
        export function stream(p) {
            if (p.id === 'expired') return {url:'https://media.example.com/old',expiresAt:1};
            if (p.id === 'forbidden') return {url:'https://other.example.com/track'};
            const revision = host.setting('prefix');
            if (revision === 'offline' && p.id === 'alternative') throw new Error('unavailable');
            return {url:'https://media.example.com/'+p.id+'?rev='+revision,headers:{'User-Agent':'Lekis'}};
        }
    "#,
        );
        core.install_plugin_from_path(source.to_string_lossy().into_owned())
            .await?;
        let original = core
            .search_plugin(plugin.into(), "original".into(), 10)
            .await?
            .tracks
            .remove(0);
        let matches = core
            .search_alternate_sources(original.id, plugin.into(), "Artist".into())
            .await?;
        assert_eq!(
            matches
                .iter()
                .map(|row| row.external_id.as_str())
                .collect::<Vec<_>>(),
            ["alternative", "second"]
        );
        let source = core
            .services
            .library
            .track_files(original.id)
            .await?
            .remove(0)
            .source_id;
        assert_eq!(
            core.services
                .library
                .find_track_by_external(source, "original")
                .await?,
            Some(original.id)
        );
        for candidate in &matches {
            assert_eq!(
                core.services
                    .library
                    .find_track_by_external(source, &candidate.external_id)
                    .await?,
                None
            );
        }
        assert_eq!(core.get_alternate_source(original.id).await?, None);
        let uid = core.get_track(original.id).await?.uid;
        crate::alternate_source::save_binding(&core.services.library, &uid.0, &matches[0]).await?;
        fs::write(
            &expected,
            serde_json::to_vec(&(original.id, &matches[0])).map_err(std::io::Error::other)?,
        )?;
        return Ok(());
    }
    let (track, candidate) =
        serde_json::from_slice(&fs::read(&expected)?).map_err(std::io::Error::other)?;
    assert_eq!(core.get_alternate_source(track).await?, Some(candidate));
    for (revision, expected) in [("fresh", "alternative"), ("offline", "original")] {
        core.services
            .plugins
            .set_setting(plugin, "prefix", revision)
            .await?;
        let media = core.services.resolver.resolve(track).await?;
        assert_eq!(media.track_id, track);
        let lekis_playback::MediaLocation::Url { url, headers } = media.location else {
            panic!("expected stream")
        };
        assert_eq!(
            url,
            format!("https://media.example.com/{expected}?rev={revision}")
        );
        assert_eq!(headers, vec![("User-Agent".into(), "Lekis".into())]);
    }
    core.reset_alternate_source(track).await?;
    assert_eq!(core.get_alternate_source(track).await?, None);
    core.services
        .plugins
        .set_setting(plugin, "prefix", "restored")
        .await?;
    let lekis_playback::MediaLocation::Url { url, .. } =
        core.services.resolver.resolve(track).await?.location
    else {
        panic!("expected stream")
    };
    assert_eq!(url, "https://media.example.com/original?rev=restored");
    fs::remove_file(expected)?;
    Ok(())
}

#[tokio::test]
async fn storage_survives_restart_setting_changes_errors_and_concurrent_calls() -> Result<()> {
    let root = test_root("persistent-storage");
    let source = write_source_plugin(
        &root,
        r#"
        export async function stream(p) {
            const count = Number(await host.storage.get('count') || 0) + 1;
            await host.storage.set('count', String(count));
            if (p.id === 'fail') throw new Error('after saving');
            return {url:'https://media.example.com/' + count};
        }
    "#,
    );
    let (library, manager) = open_manager(&root);
    manager.install(&source).await?;
    assert!(manager
        .stream("dev.lekis.test.source", "fail")
        .await
        .is_err());
    let restarted = PluginManager::new(&root, library);
    assert!(restarted
        .stream("dev.lekis.test.source", "ok")
        .await?
        .url
        .ends_with("/2"));
    restarted
        .set_setting("dev.lekis.test.source", "prefix", "changed")
        .await?;
    assert!(restarted
        .stream("dev.lekis.test.source", "ok")
        .await?
        .url
        .ends_with("/3"));
    let (a, b) = tokio::join!(
        restarted.stream("dev.lekis.test.source", "a"),
        restarted.stream("dev.lekis.test.source", "b")
    );
    let urls = [a?.url, b?.url];
    assert!(urls.iter().any(|u| u.ends_with("/4")));
    assert!(urls.iter().any(|u| u.ends_with("/5")));
    restarted.remove("dev.lekis.test.source").await?;
    assert!(!restarted.storage_path("dev.lekis.test.source").exists());
    let _ = fs::remove_dir_all(root);
    Ok(())
}

#[tokio::test]
async fn cancelled_caller_does_not_abandon_storage_or_release_call_gate() -> Result<()> {
    let root = test_root("cancelled-caller");
    let source = write_source_plugin(
        &root,
        r#"
        export async function stream(p) {
            const count = Number(await host.storage.get('count') || 0) + 1;
            await host.storage.set('count', String(count));
            if (p.id === 'slow') {
                const until = Date.now() + 300;
                while (Date.now() < until) {}
            }
            return {url:'https://media.example.com/' + count};
        }
    "#,
    );
    let (_, manager) = open_manager(&root);
    manager.install(&source).await?;
    let active = manager.clone();
    let caller = tokio::spawn(async move { active.stream("dev.lekis.test.source", "slow").await });
    // Observe that the owned invocation has acquired its gate, rather than
    // assuming the executor has started it after a fixed delay.
    let gate = manager.call_gate("dev.lekis.test.source").await;
    tokio::time::timeout(std::time::Duration::from_secs(2), async {
        loop {
            if gate.try_lock().is_err() {
                break;
            }
            tokio::task::yield_now().await;
        }
    })
    .await
    .map_err(|_| LekisError::internal("call did not start"))?;
    caller.abort();
    assert!(manager
        .stream("dev.lekis.test.source", "next")
        .await?
        .url
        .ends_with("/2"));
    assert_eq!(
        manager
            .read_storage("dev.lekis.test.source")?
            .get("count")
            .map(String::as_str),
        Some("2")
    );
    let _ = fs::remove_dir_all(root);
    Ok(())
}

#[tokio::test]
async fn browse_preserves_folder_paths_cursors_and_track_identity() -> Result<()> {
    let root = test_root("browse");
    let source = write_source_plugin(
        &root,
        r#"
        export function browse(p) {
            if (!p.path) return {items:[{kind:'folder',id:'page:mix',title:'Mix'},{kind:'chart',id:'r:42',title:'Weekly'}]};
            return {items:[{kind:'track',id:'same',title:p.cursor ? 'Enriched' : 'Song',
                artists:['Artist'],durationMs:p.cursor ? 1000 : 0}],next:p.cursor ? null : 'next'};
        }
    "#,
    );
    let (library, manager) = open_manager(&root);
    manager.install(&source).await?;
    let home = manager.browse("dev.lekis.test.source", "", None).await?;
    assert_eq!(home.folders[0].id, "page:mix");
    assert_eq!(home.folders[1].id, "r:42");
    let first = manager
        .browse("dev.lekis.test.source", &home.folders[0].id, None)
        .await?;
    assert_eq!(first.next.as_deref(), Some("next"));
    let next = manager
        .browse("dev.lekis.test.source", "page:mix", first.next.as_deref())
        .await?;
    assert_eq!(first.tracks[0].id, next.tracks[0].id);
    assert_eq!(
        library.get_track(first.tracks[0].id).await?.title,
        "Enriched"
    );
    assert!(next.next.is_none());
    let _ = fs::remove_dir_all(root);
    Ok(())
}

#[tokio::test]
async fn rejects_invalid_stream_hosts_headers_and_expiry() -> Result<()> {
    for (name, stream) in [
        ("host", r#"{url:'https://evil.example.com/audio'}"#),
        ("http", r#"{url:'http://media.example.com/audio'}"#),
        (
            "expiry",
            r#"{url:'https://media.example.com/audio',expiresAt:1}"#,
        ),
    ] {
        let root = test_root(name);
        let source = write_source_plugin(
            &root,
            &format!("export function stream() {{ return {stream}; }}"),
        );
        let (_, manager) = open_manager(&root);
        manager.install(&source).await?;
        assert!(manager
            .stream("dev.lekis.test.source", "one")
            .await
            .is_err());
        let _ = fs::remove_dir_all(root);
    }
    let root = test_root("undeclared-header");
    let source = write_source_plugin(&root, "export function stream() {return {url:'https://media.example.com/a',headers:{Cookie:'private'}};}");
    let path = source.join("plugin.json");
    let mut manifest: Value = serde_json::from_str(&fs::read_to_string(&path)?).unwrap();
    manifest["permissions"]["requestHeaders"] = serde_json::json!({});
    fs::write(path, manifest.to_string())?;
    let (_, manager) = open_manager(&root);
    manager.install(&source).await?;
    assert_eq!(
        manager
            .stream("dev.lekis.test.source", "one")
            .await
            .unwrap_err()
            .code,
        ErrorCode::Unsupported
    );
    let _ = fs::remove_dir_all(root);
    Ok(())
}

fn write_native_source(root: &Path, source: &str) -> PathBuf {
    let directory = write_source_plugin(root, source);
    let path = directory.join("plugin.json");
    let mut manifest: Value = serde_json::from_str(&fs::read_to_string(&path).unwrap()).unwrap();
    manifest["apiVersion"] = serde_json::json!("1.2");
    manifest["native"] = serde_json::json!({"android":{"entry":"android/classes.dex","className":"dev.example.NativePlugin"}});
    fs::write(path, manifest.to_string()).unwrap();
    fs::create_dir_all(directory.join("android")).unwrap();
    fs::write(
        directory.join("android/classes.dex"),
        b"offline fake DEX fixture",
    )
    .unwrap();
    directory
}

#[tokio::test]
async fn cancelled_uninstall_finishes_cleanup_before_reinstall() -> Result<()> {
    let root = test_root("cancelled-uninstall");
    let source = write_native_source(&root, "export function search() { return {items:[]}; }");
    let (library, manager) = open_manager(&root);
    let id = "dev.lekis.test.source";
    manager.install(&source).await?;
    manager.set_native_android_allowed(id, true).await?;
    let process_key = format!("plugin.process.{id}.printf");
    library.set_setting(&process_key, "true").await?;
    manager.set_setting(id, "prefix", "old-install").await?;
    manager.write_storage(id, &BTreeMap::from([("old".into(), "data".into())]))?;

    // Hold the writer so removal cannot finish revoking grants. Observing
    // the acquired gate makes cancellation deterministic without sleeps.
    let (started_tx, started_rx) = tokio::sync::oneshot::channel();
    let (release_tx, release_rx) = std::sync::mpsc::channel();
    let blocked_library = library.clone();
    let blocker = tokio::spawn(async move {
        blocked_library
            .write(move |_| {
                let _ = started_tx.send(());
                release_rx
                    .recv()
                    .map_err(|e| LekisError::internal(e.to_string()))?;
                Ok(())
            })
            .await
    });
    started_rx.await.unwrap();
    let caller = {
        let manager = manager.clone();
        tokio::spawn(async move { manager.remove(id).await })
    };
    let gate = manager.call_gate(id).await;
    tokio::time::timeout(std::time::Duration::from_secs(2), async {
        while gate.try_lock().is_ok() {
            tokio::task::yield_now().await;
        }
    })
    .await
    .unwrap();
    assert!(manager.root.join(id).is_dir());
    caller.abort();
    assert!(caller.await.unwrap_err().is_cancelled());
    assert!(gate.try_lock().is_err());
    release_tx.send(()).unwrap();
    blocker.await.unwrap()?;

    // Installation takes the same gate and therefore sees completed cleanup.
    manager.install(&source).await?;
    assert!(!manager.native_android_allowed(id).await?);
    assert_eq!(library.get_setting(&process_key).await?, None);
    assert_eq!(
        library
            .get_setting(&format!("plugin.setting.{id}.prefix"))
            .await?,
        None
    );
    assert!(!manager.storage_path(id).exists());
    let _ = fs::remove_dir_all(root);
    Ok(())
}

#[tokio::test]
async fn fresh_install_resets_orphan_grants_but_failed_install_preserves_existing_grants(
) -> Result<()> {
    let root = test_root("install-grants");
    let source = write_native_source(&root, "export function search() { return {items:[]}; }");
    let (library, manager) = open_manager(&root);
    let id = "dev.lekis.test.source";
    let native_key = format!("plugin.native.{id}.android");
    let process_key = format!("plugin.process.{id}.printf");
    library.set_setting(&native_key, "true").await?;
    library.set_setting(&process_key, "true").await?;
    manager.install(&source).await?;
    assert!(!manager.native_android_allowed(id).await?);
    assert_eq!(library.get_setting(&process_key).await?, None);

    manager.set_native_android_allowed(id, true).await?;
    library.set_setting(&process_key, "true").await?;
    manager.install(&source).await?;
    assert!(manager.native_android_allowed(id).await?);
    assert_eq!(
        library.get_setting(&process_key).await?.as_deref(),
        Some("true")
    );
    fs::remove_file(source.join("android/classes.dex"))?;
    assert!(manager.install(&source).await.is_err());
    assert!(manager.native_android_allowed(id).await?);
    assert_eq!(
        library.get_setting(&process_key).await?.as_deref(),
        Some("true")
    );
    let _ = fs::remove_dir_all(root);
    Ok(())
}

#[tokio::test]
async fn startup_recovers_interrupted_upgrade() -> Result<()> {
    let root = test_root("upgrade-recovery");
    let source = write_source_plugin(&root, "export function search() { return {items:[]}; }");
    let (_, manager) = open_manager(&root);
    manager.install(&source).await?;
    let plugins = root.join("plugins");
    let installed = plugins.join("dev.lekis.test.source");
    let backup = plugins.join(".install-test.backup");
    let journal = plugins.join(".install-test.restore");
    fs::write(&journal, "dev.lekis.test.source")?;
    fs::rename(&installed, &backup)?;
    // Simulate a crash after the new package was moved into place.
    fs::create_dir_all(&installed)?;
    fs::write(installed.join("plugin.json"), "broken replacement")?;
    PluginManager::recover_interrupted_installs(&root)?;
    assert_eq!(manager.list().await?.pop().unwrap().version, "1.0.0");
    assert!(!backup.exists());
    assert!(!journal.exists());
    // Recovery is idempotent, including a crash after backup cleanup.
    fs::write(&journal, "dev.lekis.test.source")?;
    PluginManager::recover_interrupted_installs(&root)?;
    assert!(!journal.exists());
    let _ = fs::remove_dir_all(root);
    Ok(())
}

#[tokio::test]
async fn upgrade_restores_old_package_if_grant_update_fails() -> Result<()> {
    let root = test_root("upgrade-rollback");
    let source = write_native_source(&root, "export function search() { return {items:[]}; }");
    let (library, manager) = open_manager(&root);
    let id = "dev.lekis.test.source";
    manager.install(&source).await?;
    manager.set_native_android_allowed(id, true).await?;
    library.write(|connection| {
        connection.execute_batch("CREATE TRIGGER fail_grant_delete BEFORE DELETE ON kv WHEN OLD.key LIKE 'plugin.native.%' BEGIN SELECT RAISE(ABORT, 'test failure'); END;").db()?;
        Ok(())
    }).await?;
    let manifest_path = source.join("plugin.json");
    let mut manifest: serde_json::Value =
        serde_json::from_slice(&fs::read(&manifest_path)?).unwrap();
    manifest["version"] = serde_json::json!("2.0.0");
    fs::write(&manifest_path, serde_json::to_vec(&manifest).unwrap())?;
    assert!(manager.install(&source).await.is_err());
    assert_eq!(manager.list().await?.pop().unwrap().version, "1.0.0");
    assert!(manager.native_android_allowed(id).await?);
    let _ = fs::remove_dir_all(root);
    Ok(())
}

#[tokio::test]
async fn upgrade_preserves_data_and_revokes_changed_native_grant() -> Result<()> {
    let root = test_root("upgrade-data");
    let source = write_native_source(&root, "export function search() { return {items:[]}; }");
    let (library, manager) = open_manager(&root);
    let id = "dev.lekis.test.source";
    manager.install(&source).await?;
    manager.set_enabled(id, false).await?;
    manager.set_setting(id, "prefix", "kept").await?;
    manager.write_storage(id, &BTreeMap::from([("token".into(), "kept".into())]))?;
    manager.set_native_android_allowed(id, true).await?;
    library
        .set_setting(&format!("plugin.process.{id}.printf"), "true")
        .await?;

    let manifest_path = source.join("plugin.json");
    let mut manifest: serde_json::Value =
        serde_json::from_slice(&fs::read(&manifest_path)?).unwrap();
    manifest["version"] = serde_json::json!("2.0.0");
    manifest["permissions"]["process"] = serde_json::json!(["other"]);
    fs::write(&manifest_path, serde_json::to_vec(&manifest).unwrap())?;
    manager.install(&source).await?;
    let installed = manager.list().await?.pop().unwrap();
    assert_eq!(installed.version, "2.0.0");
    assert!(!installed.enabled);
    assert!(!manager.native_android_allowed(id).await?);
    assert_eq!(
        library
            .get_setting(&format!("plugin.process.{id}.printf"))
            .await?,
        None
    );
    assert_eq!(
        library
            .get_setting(&format!("plugin.process.{id}.other"))
            .await?,
        None
    );
    assert_eq!(
        library
            .get_setting(&format!("plugin.setting.{id}.prefix"))
            .await?
            .as_deref(),
        Some("\"kept\"")
    );
    assert_eq!(
        manager.read_storage(id)?.get("token").map(String::as_str),
        Some("kept")
    );

    fs::remove_file(source.join("android/classes.dex"))?;
    assert!(manager.install(&source).await.is_err());
    assert_eq!(manager.list().await?.pop().unwrap().version, "2.0.0");
    assert_eq!(
        manager.read_storage(id)?.get("token").map(String::as_str),
        Some("kept")
    );
    let _ = fs::remove_dir_all(root);
    Ok(())
}

#[tokio::test]
async fn native_grant_is_separate_persistent_and_part_of_runtime_cache() -> Result<()> {
    let root = test_root("native-grant");
    let source = write_native_source(
        &root,
        r#"export async function search() { const n=Number(await host.storage.get('n')||0)+1; await host.storage.set('n',String(n)); return {count:n,available:host.native.available}; }"#,
    );
    let (library, manager) = open_manager(&root);
    let installed = manager.install(&source).await?;
    assert!(installed.permissions.native_android);
    assert!(!installed.native_android_granted);
    let id = "dev.lekis.test.source";
    assert!(!manager.native_android_allowed(id).await?);
    assert_eq!(
        manager
            .call(id, Capability::Search, serde_json::json!({}))
            .await?["count"],
        1
    );
    let first = manager.runtimes.lock().await.get(id).unwrap().1.clone();
    // A directly persisted grant must also invalidate the cache fingerprint.
    library
        .set_setting(&format!("plugin.native.{id}.android"), "true")
        .await?;
    assert_eq!(
        manager
            .call(id, Capability::Search, serde_json::json!({}))
            .await?["count"],
        2
    );
    assert!(!Arc::ptr_eq(
        &first,
        &manager.runtimes.lock().await.get(id).unwrap().1
    ));
    assert!(manager.list().await?[0].native_android_granted);
    let restarted = PluginManager::new(&root, library.clone());
    assert!(restarted.native_android_allowed(id).await?);
    manager.set_native_android_allowed(id, false).await?;
    assert!(!manager.runtimes.lock().await.contains_key(id));
    assert!(!manager.native_android_allowed(id).await?);
    manager.set_native_android_allowed(id, true).await?;
    manager.remove(id).await?;
    assert!(library
        .get_setting(&format!("plugin.native.{id}.android"))
        .await?
        .is_none());
    manager.install(&source).await?;
    assert!(!manager.native_android_allowed(id).await?);
    let _ = fs::remove_dir_all(root);
    Ok(())
}

#[tokio::test]
async fn native_entry_install_validation_and_grant_revocation_wait_for_active_call() -> Result<()> {
    let root = test_root("native-boundaries");
    let source = write_native_source(
        &root,
        r#"export async function search() { await host.storage.set('started','true'); const until=Date.now()+150; while(Date.now()<until) {} await host.storage.set('finished','true'); return {items:[]}; }"#,
    );
    let (_, manager) = open_manager(&root);
    fs::remove_file(source.join("android/classes.dex"))?;
    assert!(manager.install(&source).await.is_err());
    fs::write(source.join("android/classes.dex"), b"fixture")?;
    manager.install(&source).await?;
    let id = "dev.lekis.test.source";
    manager.set_native_android_allowed(id, true).await?;
    let task = {
        let manager = manager.clone();
        tokio::spawn(async move {
            manager
                .call(id, Capability::Search, serde_json::json!({}))
                .await
        })
    };
    tokio::time::timeout(std::time::Duration::from_secs(2), async {
        while !manager.runtimes.lock().await.contains_key(id) {
            tokio::time::sleep(std::time::Duration::from_millis(1)).await;
        }
    })
    .await
    .unwrap();
    assert!(tokio::time::timeout(
        std::time::Duration::from_millis(10),
        manager.set_native_android_allowed(id, false)
    )
    .await
    .is_err());
    assert!(manager.native_android_allowed(id).await?);
    task.abort();
    manager.set_native_android_allowed(id, false).await?;
    assert_eq!(
        manager
            .read_storage(id)?
            .get("finished")
            .map(String::as_str),
        Some("true")
    );
    #[cfg(unix)]
    {
        fs::remove_file(manager.root.join(id).join("android/classes.dex"))?;
        std::os::unix::fs::symlink(
            "/etc/hosts",
            manager.root.join(id).join("android/classes.dex"),
        )?;
        assert!(manager
            .call(id, Capability::Search, serde_json::json!({}))
            .await
            .is_err());
    }
    let _ = fs::remove_dir_all(root);
    Ok(())
}

// 三个平台都跑：之前加了 `cfg(unix)`，Windows 上一直跳过，结果宿主里
// 「嵌套 Tokio 运行时」的 panic 没人发现（见 js_host.rs 的 run_program_blocking）。
#[cfg(not(any(target_os = "android", target_os = "ios")))]
#[tokio::test]
async fn process_requires_grant_and_revocation_takes_effect() -> Result<()> {
    let root = test_root("process-grant");
    // Windows 没有 printf；用 cmd /C echo 打同一段文本（多一个换行，下面 trim 掉）。
    let (program, args) = if cfg!(windows) {
        ("cmd", r#"["/C","echo","https://media.example.com/audio"]"#)
    } else {
        ("printf", r#"["https://media.example.com/audio"]"#)
    };
    let source = write_source_plugin_process(
        &root,
        &format!(
            r#"
        export async function stream() {{
            const result = await host.spawn({program:?}, {args});
            return {{url:result.stdout.trim()}};
        }}
    "#
        ),
        program,
    );
    let (library, manager) = open_manager(&root);
    manager.install(&source).await?;
    assert_eq!(
        manager
            .stream("dev.lekis.test.source", "x")
            .await
            .unwrap_err()
            .code,
        ErrorCode::InvalidArgument
    );
    let key = format!("plugin.process.dev.lekis.test.source.{program}");
    library.set_setting(&key, "true").await?;
    assert_eq!(
        manager.stream("dev.lekis.test.source", "x").await?.url,
        "https://media.example.com/audio"
    );
    library.set_setting(&key, "false").await?;
    assert!(manager.stream("dev.lekis.test.source", "x").await.is_err());
    manager.remove("dev.lekis.test.source").await?;
    assert_eq!(library.get_setting(&key).await?, None);
    let _ = fs::remove_dir_all(root);
    Ok(())
}

#[tokio::test]
async fn installs_from_folder_and_lists_metadata() -> Result<()> {
    let root = test_root("folder");
    let source = root.join("source");
    write_plugin(&source, "dev.lekis.test.folder");
    let (_, manager) = open_manager(&root);

    let info = manager.install(&source).await?;
    assert_eq!(info.id, "dev.lekis.test.folder");
    assert_eq!(info.name, "测试插件");
    assert_eq!(info.version, "1.2.3");
    assert_eq!(info.kinds, vec!["lyrics"]);
    assert!(info.enabled);
    assert!(info.error.is_none());
    assert_eq!(info.permissions.storage_kb, 2048);
    assert_eq!(info.permissions.network, vec!["example.com"]);
    assert!(root
        .join("plugins/dev.lekis.test.folder/plugin.json")
        .is_file());

    let listed = manager.list().await?;
    assert_eq!(listed.len(), 1);
    assert_eq!(listed[0].id, info.id);
    assert_eq!(listed[0].author, None);
    let _ = fs::remove_dir_all(root);
    Ok(())
}

#[tokio::test]
async fn installs_from_zip_with_root_or_single_folder() -> Result<()> {
    let root = test_root("zip");
    let (_, manager) = open_manager(&root);

    let root_zip = root.join("root.zip");
    write_zip(&root_zip, "ignored", "dev.lekis.test.zip-root", false);
    let root_info = manager.install(&root_zip).await?;
    assert_eq!(root_info.id, "dev.lekis.test.zip-root");

    let folder_zip = root.join("folder.zip");
    write_zip(&folder_zip, "pkg", "dev.lekis.test.zip-folder", true);
    let folder_info = manager.install(&folder_zip).await?;
    assert_eq!(folder_info.id, "dev.lekis.test.zip-folder");

    assert_eq!(manager.list().await?.len(), 2);
    let _ = fs::remove_dir_all(root);
    Ok(())
}

#[tokio::test]
async fn rejects_duplicate_and_invalid_install() -> Result<()> {
    let root = test_root("duplicate");
    let source = root.join("source");
    write_plugin(&source, "dev.lekis.test.duplicate");
    let (_, manager) = open_manager(&root);
    manager.install(&source).await?;

    manager.install(&source).await?;
    assert_eq!(manager.list().await?.len(), 1);

    let broken = root.join("broken");
    fs::create_dir_all(&broken).unwrap();
    fs::write(
        broken.join("plugin.json"),
        r#"{"id":"dev.lekis.test.broken","name":"x","version":"1.0.0",
            "apiVersion":"1.0","minAppVersion":"0.1.0","runtime":"js",
            "kinds":["lyrics"]}"#,
    )
    .unwrap();
    let error = manager.install(&broken).await.unwrap_err();
    assert_eq!(error.code, ErrorCode::InvalidArgument);
    assert!(!root.join("plugins/dev.lekis.test.broken").exists());
    let _ = fs::remove_dir_all(root);
    Ok(())
}

#[tokio::test]
async fn enable_disable_persists_in_database() -> Result<()> {
    let root = test_root("enabled");
    let source = root.join("source");
    write_plugin(&source, "dev.lekis.test.enabled");
    let (library, manager) = open_manager(&root);
    manager.install(&source).await?;
    manager.set_enabled("dev.lekis.test.enabled", false).await?;
    assert!(!manager.list().await?[0].enabled);

    drop(manager);
    drop(library);
    let (_, reopened) = open_manager(&root);
    assert!(!reopened.list().await?[0].enabled);
    reopened.set_enabled("dev.lekis.test.enabled", true).await?;
    assert!(reopened.list().await?[0].enabled);
    let _ = fs::remove_dir_all(root);
    Ok(())
}

#[tokio::test]
async fn saves_settings_without_returning_passwords() -> Result<()> {
    let root = test_root("settings");
    let source = root.join("source");
    write_plugin(&source, "dev.lekis.test.settings");
    let (_, manager) = open_manager(&root);
    manager.install(&source).await?;

    manager
        .set_setting("dev.lekis.test.settings", "preferSynced", "false")
        .await?;
    manager
        .set_setting("dev.lekis.test.settings", "apiKey", "top-secret")
        .await?;

    let settings = manager.settings("dev.lekis.test.settings").await?;
    let synced = settings.iter().find(|s| s.key == "preferSynced").unwrap();
    assert_eq!(synced.value.as_deref(), Some("false"));
    let secret = settings.iter().find(|s| s.key == "apiKey").unwrap();
    assert!(secret.secret);
    assert!(secret.has_value);
    assert!(secret.value.is_none());
    assert!(secret.default.is_none());

    let listed = manager.list().await?;
    let listed_synced = listed[0]
        .settings
        .iter()
        .find(|setting| setting.key == "preferSynced")
        .unwrap();
    assert_eq!(listed_synced.value.as_deref(), Some("false"));
    let listed_secret = listed[0]
        .settings
        .iter()
        .find(|setting| setting.key == "apiKey")
        .unwrap();
    assert!(listed_secret.value.is_none());
    assert!(listed_secret.has_value);
    assert_eq!(
        manager
            .set_setting("dev.lekis.test.settings", "preferSynced", "maybe")
            .await
            .unwrap_err()
            .code,
        ErrorCode::InvalidArgument
    );
    let _ = fs::remove_dir_all(root);
    Ok(())
}

#[tokio::test]
async fn removes_plugin_data_and_settings() -> Result<()> {
    let root = test_root("remove");
    let source = root.join("source");
    write_plugin(&source, "dev.lekis.test.remove");
    let (library, manager) = open_manager(&root);
    manager.install(&source).await?;
    manager.set_enabled("dev.lekis.test.remove", false).await?;
    let data = root.join("plugin-data/dev.lekis.test.remove");
    fs::create_dir_all(&data).unwrap();
    fs::write(data.join("cache.txt"), "x").unwrap();

    manager.remove("dev.lekis.test.remove").await?;
    assert!(!root.join("plugins/dev.lekis.test.remove").exists());
    assert!(!data.exists());
    assert!(manager.list().await?.is_empty());
    assert_eq!(
        library
            .get_setting("plugin.enabled.dev.lekis.test.remove")
            .await?,
        None
    );
    let _ = fs::remove_dir_all(root);
    Ok(())
}

#[tokio::test]
async fn malformed_manifest_is_listed_without_crashing() -> Result<()> {
    let root = test_root("malformed");
    let (_, manager) = open_manager(&root);
    let broken = root.join("plugins/broken-plugin");
    fs::create_dir_all(&broken).unwrap();
    fs::write(broken.join("plugin.json"), "{ not json").unwrap();

    let listed = manager.list().await?;
    assert_eq!(listed.len(), 1);
    assert_eq!(listed[0].id, "broken-plugin");
    assert_eq!(listed[0].name, "broken-plugin");
    assert!(!listed[0].enabled);
    assert!(listed[0].error.is_some());

    let error = manager
        .set_enabled("broken-plugin", true)
        .await
        .unwrap_err();
    assert_eq!(error.code, ErrorCode::InvalidArgument);
    // 清单损坏的目录仍然可以移除。
    manager.remove("broken-plugin").await?;
    assert!(!broken.exists());
    let _ = fs::remove_dir_all(root);
    Ok(())
}

#[tokio::test]
async fn storage_json_is_only_written_when_mutated() -> Result<()> {
    let root = test_root("storage-dirty");
    let source = write_source_plugin(
        &root,
        r#"
        export async function search({ query }) {
            if (query === "read") {
                const v = await host.storage.get("k");
                return { items: [{ id: "1", title: v || "empty", artists: ["A"] }] };
            }
            if (query === "write") {
                await host.storage.set("k", "saved");
                return { items: [{ id: "1", title: "written", artists: ["A"] }] };
            }
            if (query === "same") {
                await host.storage.set("k", "saved");
                return { items: [{ id: "1", title: "same", artists: ["A"] }] };
            }
            await host.storage.delete("k");
            return { items: [{ id: "1", title: "deleted", artists: ["A"] }] };
        }
        "#,
    );
    let (library, manager) = open_manager(&root);
    manager.install(&source).await?;
    let storage_file = root.join("plugin-data/dev.lekis.test.source/storage.json");

    // Read-only call must not create storage.json.
    let _ = manager.search("dev.lekis.test.source", "read", 5).await?;
    assert!(
        !storage_file.exists(),
        "read-only call must not write storage.json"
    );

    // Mutating call writes storage.json.
    let _ = manager.search("dev.lekis.test.source", "write", 5).await?;
    assert!(storage_file.exists());
    assert!(fs::read_to_string(&storage_file)?.contains("\"saved\""));

    // Remove file manually, then run a no-op set("k", "saved") and read:
    // because storage is not dirty, storage.json must NOT be rewritten.
    fs::remove_file(&storage_file)?;
    let _ = manager.search("dev.lekis.test.source", "same", 5).await?;
    let _ = manager.search("dev.lekis.test.source", "read", 5).await?;
    assert!(
        !storage_file.exists(),
        "no-op set/read must not flush storage.json"
    );

    // Deleting an existing key marks dirty and flushes.
    let _ = manager.search("dev.lekis.test.source", "del", 5).await?;
    assert!(storage_file.exists());
    assert_eq!(fs::read_to_string(&storage_file)?.trim(), "{}");

    // Verify clean restart restores persisted state.
    let _ = manager.search("dev.lekis.test.source", "write", 5).await?;
    let restarted = PluginManager::new(&root, library);
    let rows = restarted.search("dev.lekis.test.source", "read", 5).await?;
    assert_eq!(rows.tracks[0].title, "saved");

    let _ = fs::remove_dir_all(root);
    Ok(())
}

#[tokio::test]
async fn stream_passes_configured_quality_preference() -> Result<()> {
    let root = test_root("stream-quality");
    let source = write_source_plugin(
        &root,
        r#"
        export function stream({ id, quality }) {
            return { url: `https://media.example.com/${id}/${quality}.flac` };
        }
        "#,
    );
    let (library, manager) = open_manager(&root);
    manager.install(&source).await?;

    // Default is "high".
    let default_stream = manager.stream("dev.lekis.test.source", "t1").await?;
    assert_eq!(default_stream.url, "https://media.example.com/t1/high.flac");

    // Falls back to network.mobile_stream_quality when plugin.stream_quality is unset.
    library
        .set_setting(crate::settings::MOBILE_STREAM_QUALITY, "128")
        .await?;
    let low_stream = manager.stream("dev.lekis.test.source", "t1").await?;
    assert_eq!(low_stream.url, "https://media.example.com/t1/low.flac");

    library
        .set_setting(crate::settings::MOBILE_STREAM_QUALITY, "original")
        .await?;
    let lossless_stream = manager.stream("dev.lekis.test.source", "t1").await?;
    assert_eq!(
        lossless_stream.url,
        "https://media.example.com/t1/lossless.flac"
    );

    // Explicit plugin.stream_quality takes precedence.
    library
        .set_setting(PLUGIN_STREAM_QUALITY_SETTING, "normal")
        .await?;
    let normal_stream = manager.stream("dev.lekis.test.source", "t1").await?;
    assert_eq!(
        normal_stream.url,
        "https://media.example.com/t1/normal.flac"
    );

    let _ = fs::remove_dir_all(root);
    Ok(())
}

#[tokio::test]
async fn plugin_manager_wires_artwork_scrobble_metadata_playlist_import_and_open_url() -> Result<()>
{
    let root = test_root("capabilities");
    let pkg = root.join("all-caps");
    fs::create_dir_all(&pkg)?;
    fs::write(
        pkg.join("plugin.json"),
        r#"{
            "id": "dev.lekis.test.allcaps",
            "name": "All Capabilities",
            "version": "1.0.0",
            "apiVersion": "1.3",
            "minAppVersion": "0.1.0",
            "runtime": "js",
            "entry": "index.js",
            "kinds": ["source", "artwork", "metadata", "scrobbler", "playlist_importer"],
            "permissions": { "network": ["cdn.example.com", "open.example.com"] }
        }"#,
    )?;
    fs::write(
        pkg.join("index.js"),
        r#"
        export async function artwork({ track, minSize }) {
            if (track.title === "forbidden") {
                return { url: "https://evil.invalid/cover.jpg" };
            }
            if (track.title === "none") return null;
            return {
                url: `https://cdn.example.com/art/${encodeURIComponent(track.title)}.jpg`,
                width: minSize || 1000,
                height: minSize || 1000,
                confidence: 0.95,
            };
        }
        export async function scrobble(event) {
            await host.storage.set("last_scrobble", JSON.stringify(event));
            await host.openURL("https://open.example.com/scrobble");
        }
        export async function metadata({ track }) {
            return {
                title: track.title + " (Remastered)",
                artists: ["Normalized Artist"],
                album: "Moon Album",
                year: 2024,
                genres: ["Electronic", "Ambient"],
                trackNo: 2,
                discNo: 1,
                mbidRecording: "mbid-rec-1",
                confidence: 0.91,
            };
        }
        export async function playlist({ id }) {
            return {
                id,
                title: "Night Drive",
                description: "Late-night tracks",
                artworkUrl: "https://cdn.example.com/pl.jpg",
                tracks: [
                    { id: "trk-1", title: "Midnight", artists: ["Synth"], durationMs: 210000, artworkUrl: "https://evil.invalid/ignored.jpg" }
                ],
            };
        }
        export async function importPlaylist({ url, text }) {
            return {
                id: "imp-1",
                title: url ? "From URL" : "From Text",
                tracks: [
                    { title: url || text, artists: ["Importer"], durationMs: 180000 }
                ],
            };
        }
        export async function album({ id }) {
            return {
                id,
                title: "Full Moon",
                artists: ["Luna"],
                year: 2025,
                artworkUrl: "https://cdn.example.com/album.jpg",
                tracks: [{ id: "a1", title: "Phase 1", artists: ["Luna"], durationMs: 120000 }],
            };
        }
        export async function artist({ id }) {
            return {
                id,
                name: "Luna",
                imageUrl: "https://cdn.example.com/artist.jpg",
                tracks: [{ id: "a1", title: "Phase 1", artists: ["Luna"], durationMs: 120000 }],
                albums: [{ id: "alb-1", title: "Full Moon", artists: ["Luna"], year: 2025, artworkUrl: "https://cdn.example.com/album.jpg" }],
            };
        }
        "#,
    )?;

    let (_, manager) = open_manager(&root);
    manager.install(&pkg).await?;

    let hint = lekis_enrich::TrackHint {
        title: "Aurora".into(),
        artists: vec!["Luna".into()],
        album: Some("Sky".into()),
        duration_ms: 200_000,
        mbid_recording: None,
        mbid_release: None,
    };

    // Artwork
    let art = manager
        .artwork_from_plugin("dev.lekis.test.allcaps", &hint, Some(600))
        .await?
        .unwrap();
    assert_eq!(art.url, "https://cdn.example.com/art/Aurora.jpg");
    assert_eq!(art.width, Some(600));
    assert!((art.confidence - 0.95).abs() < 0.001);

    let fanout_art = manager.artwork_candidates_from_plugins(&hint, None).await?;
    assert_eq!(fanout_art.len(), 1);

    let forbidden_hint = lekis_enrich::TrackHint {
        title: "forbidden".into(),
        ..hint.clone()
    };
    assert_eq!(
        manager
            .artwork_from_plugin("dev.lekis.test.allcaps", &forbidden_hint, None)
            .await
            .unwrap_err()
            .code,
        ErrorCode::Unsupported
    );

    // Scrobble + openURL queue
    let event = PluginScrobbleEvent {
        track: hint.clone(),
        started_at_ms: 1_700_000_000_000,
        played_ms: 150_000,
        kind: PluginScrobbleKind::Scrobble,
    };
    let outcomes = manager.scrobble_all(&event).await;
    assert_eq!(outcomes.len(), 1);
    assert!(outcomes[0].1.is_ok());
    let pending_urls = manager.take_pending_open_urls();
    assert_eq!(
        pending_urls,
        vec![(
            "dev.lekis.test.allcaps".to_string(),
            "https://open.example.com/scrobble".to_string()
        )]
    );

    // Metadata
    let meta = manager.metadata_candidates_from_plugins(&hint).await?;
    assert_eq!(meta.len(), 1);
    assert_eq!(meta[0].title.as_deref(), Some("Aurora (Remastered)"));
    assert_eq!(meta[0].year, Some(2024));
    assert_eq!(meta[0].genres, vec!["Electronic", "Ambient"]);
    assert_eq!(meta[0].mbid_recording.as_deref(), Some("mbid-rec-1"));

    // Playlist (note: disallowed track artwork URL is stripped safely)
    let pl = manager.playlist("dev.lekis.test.allcaps", "pl-42").await?;
    assert_eq!(pl.id, "pl-42");
    assert_eq!(pl.title, "Night Drive");
    assert_eq!(
        pl.artwork_url.as_deref(),
        Some("https://cdn.example.com/pl.jpg")
    );
    assert_eq!(pl.tracks.len(), 1);
    assert_eq!(pl.tracks[0].artwork_url, None);

    // ImportPlaylist (URL & text forms)
    let imp_url = manager
        .import_playlist("dev.lekis.test.allcaps", "https://cdn.example.com/list/1")
        .await?;
    assert_eq!(imp_url.title, "From URL");
    assert_eq!(imp_url.tracks[0].title, "https://cdn.example.com/list/1");

    let imp_text = manager
        .import_playlist("dev.lekis.test.allcaps", "Track A - Artist B")
        .await?;
    assert_eq!(imp_text.title, "From Text");
    assert_eq!(imp_text.tracks[0].title, "Track A - Artist B");

    // Album & Artist detail
    let alb = manager
        .album_detail("dev.lekis.test.allcaps", "alb-1")
        .await?;
    assert_eq!(alb.title, "Full Moon");
    assert_eq!(alb.year, Some(2025));
    assert_eq!(alb.tracks.len(), 1);

    let art_detail = manager
        .artist_detail("dev.lekis.test.allcaps", "art-1")
        .await?;
    assert_eq!(art_detail.name, "Luna");
    assert_eq!(
        art_detail.image_url.as_deref(),
        Some("https://cdn.example.com/artist.jpg")
    );
    assert_eq!(art_detail.albums.len(), 1);
    assert_eq!(art_detail.albums[0].id, "alb-1");
    assert_eq!(art_detail.albums[0].title, "Full Moon");
    assert_eq!(
        art_detail.albums[0].artwork_url.as_deref(),
        Some("https://cdn.example.com/album.jpg")
    );

    let _ = fs::remove_dir_all(root);
    Ok(())
}

#[tokio::test]
async fn password_settings_use_credential_store_and_migrate_legacy_kv() -> Result<()> {
    let root = test_root("password-creds");
    let source = root.join("source");
    write_plugin(&source, "dev.lekis.test.secret");
    let library = Library::open(&root.join("library.sqlite"))?;
    let creds = Arc::new(crate::MemoryCredentialStore::default());
    let manager = PluginManager::new(&root, library.clone()).with_credentials(creds.clone());
    manager.install(&source).await?;

    // Writing a password setting stores it in CredentialStore and NOT in SQLite kv.
    manager
        .set_setting("dev.lekis.test.secret", "apiKey", "secret-token-1")
        .await?;
    let kv_key = "plugin.setting.dev.lekis.test.secret.apiKey";
    assert_eq!(library.get_setting(kv_key).await?, None);
    assert_eq!(
        crate::CredentialStore::get(creds.as_ref(), kv_key).as_deref(),
        Some("\"secret-token-1\"")
    );

    // Simulate a legacy plaintext SQLite kv entry and verify read migration.
    crate::CredentialStore::delete(creds.as_ref(), kv_key)?;
    library.set_setting(kv_key, "\"legacy-secret\"").await?;
    let settings = manager.settings("dev.lekis.test.secret").await?;
    let api_key = settings.iter().find(|s| s.key == "apiKey").unwrap();
    assert!(api_key.has_value);
    assert!(api_key.value.is_none());
    assert_eq!(library.get_setting(kv_key).await?, None);
    assert_eq!(
        crate::CredentialStore::get(creds.as_ref(), kv_key).as_deref(),
        Some("\"legacy-secret\"")
    );

    // Removing the plugin clears its secrets from CredentialStore too.
    manager.remove("dev.lekis.test.secret").await?;
    assert_eq!(crate::CredentialStore::get(creds.as_ref(), kv_key), None);

    let _ = fs::remove_dir_all(root);
    Ok(())
}

#[tokio::test]
async fn signature_status_distinguishes_self_signed_from_trusted_and_catches_entry_tampering(
) -> Result<()> {
    use base64::Engine as _;
    use ring::rand::SystemRandom;
    use ring::signature::{Ed25519KeyPair, KeyPair as _};

    let rng = SystemRandom::new();
    let pkcs8 = Ed25519KeyPair::generate_pkcs8(&rng).unwrap();
    let kp = Ed25519KeyPair::from_pkcs8(pkcs8.as_ref()).unwrap();
    let pub_b64 = base64::engine::general_purpose::STANDARD.encode(kp.public_key().as_ref());

    let root = test_root("signed-plugin");
    let pkg = root.join("pkg");
    fs::create_dir_all(&pkg)?;
    let entry_code = "export function lyrics() { return { format: 'lrc', content: '[00:01.00]Hello', translation: '[00:01.00]你好' }; }\n";
    fs::write(pkg.join("index.js"), entry_code)?;
    let entry_sha256 = lekis_plugin_host::sha256_file_hex(&pkg.join("index.js"))?;

    let unsigned_manifest = serde_json::json!({
        "id": "dev.lekis.test.signed",
        "name": "Signed Plugin",
        "version": "1.0.0",
        "apiVersion": "1.3",
        "minAppVersion": "0.1.0",
        "runtime": "js",
        "entry": "index.js",
        "entrySha256": entry_sha256,
        "kinds": ["lyrics"],
        "permissions": { "network": ["example.com"] },
        "publicKey": pub_b64,
    });
    let canonical = lekis_plugin_host::canonical_manifest_bytes(&unsigned_manifest.to_string())?;
    let sig_b64 = base64::engine::general_purpose::STANDARD.encode(kp.sign(&canonical).as_ref());
    let mut signed_manifest = unsigned_manifest;
    signed_manifest["signature"] = serde_json::Value::String(sig_b64);
    fs::write(pkg.join("plugin.json"), signed_manifest.to_string())?;

    let (library, manager) = open_manager(&root);
    let installed = manager.install(&pkg).await?;
    // Without host-pinned trusted keys, an embedded self-signed key must NOT be reported as "signed_valid".
    assert_eq!(installed.signature_status, "self_signed");

    // With host-pinned trusted publisher key, the same valid package is "signed_valid".
    let trusted_mgr =
        PluginManager::new(&root, library.clone()).with_trusted_public_keys(vec![pub_b64.clone()]);
    let listed = trusted_mgr.list().await?;
    assert_eq!(listed[0].signature_status, "signed_valid");
    assert!(trusted_mgr.verify_manifest_signature("dev.lekis.test.signed", &pub_b64)?);

    // Tampering with index.js on disk invalidates signature status AND blocks execution.
    fs::write(
        root.join("plugins/dev.lekis.test.signed/index.js"),
        b"export function lyrics() { return { format: 'plain', content: 'pwned' }; }\n",
    )?;
    let tampered_list = trusted_mgr.list().await?;
    assert_eq!(tampered_list[0].signature_status, "signed_invalid");
    assert!(!trusted_mgr.verify_manifest_signature("dev.lekis.test.signed", &pub_b64)?);
    assert!(trusted_mgr
        .call(
            "dev.lekis.test.signed",
            Capability::Lyrics,
            serde_json::json!({"track":{"title":"t","artists":["a"]}})
        )
        .await
        .is_err());

    let _ = fs::remove_dir_all(root);
    Ok(())
}

#[test]
fn plugin_lyrics_translation_merges_with_primary_lrc() {
    let merged = lyrics::merge_plugin_lyrics_translation(
        lekis_types::LyricsFormat::Lrc,
        "[00:01.00]Hello\n[00:05.50]World",
        "[00:01.000]你好\n[00:05.500]世界",
    );
    assert_eq!(
        merged,
        "[00:01.00]Hello\n[00:01.00]你好\n[00:05.50]World\n[00:05.50]世界"
    );
}
