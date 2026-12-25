//! Per-song source selection. Only stable provider references are saved.

use crate::{LekisCore, Services};
use lekis_library::Library;
use lekis_playback::{EngineCommand, MediaLocation, MediaSource};
use lekis_types::{LekisError, Result, SourceKind, TrackId};
use serde::{Deserialize, Serialize};
use tokio::sync::oneshot;

/// Search result which the source plugin resolved to an allowed stream.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct AlternateSource {
    /// Installed source plugin.
    pub plugin_id: String,
    /// Opaque track ID in that plugin.
    pub external_id: String,
    /// Display title.
    pub title: String,
    /// Display artists.
    pub artist: String,
    /// Duration hint in milliseconds.
    pub duration_ms: u64,
}

#[derive(Default)]
pub(crate) struct PreviewState {
    serial: u32,
    active: Option<(u32, TrackId, String, AlternateSource)>,
}

fn key(uid: &str) -> String {
    format!("alternate_source.{uid}")
}

pub(crate) async fn save_binding(
    library: &Library,
    uid: &str,
    candidate: &AlternateSource,
) -> Result<()> {
    let json = serde_json::to_string(candidate)
        .map_err(|error| LekisError::internal(error.to_string()))?;
    library.set_setting(&key(uid), &json).await
}

pub(crate) async fn binding(library: &Library, track: TrackId) -> Result<Option<AlternateSource>> {
    let raw = library.track_alternate_source(track).await?;
    raw.map(|json| serde_json::from_str(&json).map_err(|_| LekisError::invalid("换源绑定无效")))
        .transpose()
}

impl AlternateSource {
    pub(crate) async fn media(
        &self,
        library: &Library,
        plugins: &crate::plugins::PluginManager,
        track: TrackId,
    ) -> Result<MediaSource> {
        let sources = library.list_sources().await?;
        if sources
            .iter()
            .any(|s| s.kind == SourceKind::Plugin && s.root_path == self.plugin_id && !s.enabled)
        {
            return Err(LekisError::unsupported("插件音源已停用"));
        }
        let stream = plugins.stream(&self.plugin_id, &self.external_id).await?;
        Ok(MediaSource {
            track_id: track,
            duration_hint_ms: self.duration_ms,
            gain_db: None,
            range_ms: None,
            location: MediaLocation::Url {
                url: stream.url,
                headers: stream.headers.into_iter().collect(),
            },
        })
    }
}

impl LekisCore {
    /// Search one provider without importing its results into the library.
    pub async fn search_alternate_sources(
        &self,
        track: TrackId,
        plugin: String,
        query: String,
    ) -> Result<Vec<AlternateSource>> {
        let s = self.services.clone();
        self.run(async move {
            if query.trim().is_empty() {
                return Ok(Vec::new());
            }
            let sources = s.library.list_sources().await?;
            let source = sources
                .iter()
                .find(|src| src.kind == SourceKind::Plugin && src.root_path == plugin);
            if source.is_some_and(|src| !src.enabled) {
                return Ok(Vec::new());
            }
            let files = s.library.track_files(track).await?;
            if !files.iter().any(|f| !f.source_kind.is_filesystem()) {
                return Err(LekisError::invalid("只有在线曲目支持换源"));
            }
            let original_ids = files
                .into_iter()
                .filter(|f| Some(f.source_id) == source.and_then(|s| s.id))
                .filter_map(|f| f.external_id)
                .collect::<Vec<_>>();
            s.plugins
                .alternate_candidates(&plugin, &query, &original_ids)
                .await
        })
        .await
    }

    /// Retrieve this song's saved choice.
    pub async fn get_alternate_source(&self, track: TrackId) -> Result<Option<AlternateSource>> {
        let s = self.services.clone();
        self.run(async move { binding(&s.library, track).await })
            .await
    }

    /// Start a reversible audition using the engine's configured audio output.
    pub async fn preview_alternate_source(
        &self,
        track: TrackId,
        candidate: AlternateSource,
    ) -> Result<u32> {
        let s = self.services.clone();
        self.run(async move {
            let mut state = s.alternate_preview.lock().await;
            if s.engine.snapshot().track_id != Some(track) {
                return Err(LekisError::invalid("当前曲目已变化"));
            }
            let uid = s.library.get_track(track).await?.uid;
            let media = candidate.media(&s.library, &s.plugins, track).await?;
            state.serial = state.serial.wrapping_add(1).max(1);
            let id = state.serial;
            let (reply, done) = oneshot::channel();
            s.engine
                .send(EngineCommand::PreviewSource { id, media, reply })?;
            done.await
                .map_err(|_| LekisError::internal("试听已中断"))??;
            state.active = Some((id, track, uid.0, candidate));
            Ok(id)
        })
        .await
    }

    /// Cancel an audition or commit the source for future playback.
    pub async fn finish_alternate_source_preview(&self, id: u32, remember: bool) -> Result<()> {
        let s = self.services.clone();
        self.run(async move {
            let mut state = s.alternate_preview.lock().await;
            let Some((_, track, uid, candidate)) = state.active.take_if(|(token, ..)| *token == id)
            else {
                return if remember {
                    Err(LekisError::invalid("试听已结束"))
                } else {
                    Ok(())
                };
            };
            if remember {
                finish(&s, id, true).await?;
                if let Err(error) = save_binding(&s.library, &uid, &candidate).await {
                    s.engine.send(EngineCommand::ReloadSource(track))?;
                    return Err(error);
                }
            } else {
                // Another transport command may already have cancelled this audition.
                let _ = finish(&s, id, false).await;
            }
            Ok(())
        })
        .await
    }

    /// Return to normal source selection, including offline copies.
    pub async fn reset_alternate_source(&self, track: TrackId) -> Result<()> {
        let s = self.services.clone();
        self.run(async move {
            let _guard = s.alternate_preview.lock().await;
            let uid = s.library.get_track(track).await?.uid;
            s.library.delete_setting(&key(&uid.0)).await?;
            s.engine.send(EngineCommand::ReloadSource(track))
        })
        .await
    }
}

async fn finish(s: &Services, id: u32, keep: bool) -> Result<()> {
    let (reply, done) = oneshot::channel();
    s.engine
        .send(EngineCommand::FinishSourcePreview { id, keep, reply })?;
    done.await.map_err(|_| LekisError::internal("试听已中断"))?
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod tests {
    use super::*;
    use crate::{CoreConfig, PlatformServices};
    use lekis_library::{ScannedFile, ScannedTags};
    use lekis_types::{ErrorCode, SourceConfig, TrackQuery, TrackSort};
    use std::collections::BTreeMap;
    use std::path::PathBuf;
    use std::sync::atomic::{AtomicU32, Ordering};

    static NEXT_DIR: AtomicU32 = AtomicU32::new(0);

    fn temp_root(tag: &str) -> PathBuf {
        let id = NEXT_DIR.fetch_add(1, Ordering::SeqCst);
        let root =
            std::env::temp_dir().join(format!("lekis-alt-src-{tag}-{}-{id}", std::process::id()));
        let _ = std::fs::remove_dir_all(&root);
        std::fs::create_dir_all(&root).unwrap();
        root
    }

    fn write_source_plugin(dir: &std::path::Path, plugin_id: &str, script: &str) -> PathBuf {
        let pkg = dir.join(format!("pkg-{plugin_id}"));
        std::fs::create_dir_all(&pkg).unwrap();
        std::fs::write(
            pkg.join("plugin.json"),
            format!(
                r#"{{
                    "id": "{plugin_id}",
                    "name": "Alt Source Test",
                    "version": "1.0.0",
                    "apiVersion": "1.2",
                    "minAppVersion": "0.1.0",
                    "runtime": "js",
                    "entry": "index.js",
                    "kinds": ["source"],
                    "permissions": {{
                        "network": ["cdn.example.com"],
                        "requestHeaders": {{ "cdn.example.com": {{}} }}
                    }}
                }}"#
            ),
        )
        .unwrap();
        std::fs::write(pkg.join("index.js"), script).unwrap();
        pkg
    }

    fn sample_candidate(plugin_id: &str, external_id: &str) -> AlternateSource {
        AlternateSource {
            plugin_id: plugin_id.into(),
            external_id: external_id.into(),
            title: "Starlight (FLAC)".into(),
            artist: "Luna".into(),
            duration_ms: 215_000,
        }
    }

    #[tokio::test]
    async fn save_binding_roundtrip_and_corrupt_json_rejection() {
        let root = temp_root("binding");
        let library = Library::open(&root.join("library.sqlite")).unwrap();
        let source_id = library
            .add_source(SourceConfig {
                id: None,
                kind: SourceKind::Local,
                name: "local".into(),
                addresses: vec![root.to_string_lossy().into_owned()],
                root_path: root.to_string_lossy().into_owned(),
                credential_ref: None,
                options: BTreeMap::new(),
                enabled: true,
            })
            .await
            .unwrap();
        library
            .upsert_scanned(vec![ScannedFile {
                source_id,
                path: "starlight.flac".into(),
                size: 1024,
                mtime_ms: 1,
                tags: ScannedTags {
                    title: "Starlight".into(),
                    artists: vec!["Luna".into()],
                    duration_ms: 215_000,
                    ..Default::default()
                },
            }])
            .await
            .unwrap();
        let track_id = library
            .list_track_rows(TrackQuery {
                sort: TrackSort::Title,
                offset: 0,
                limit: 10,
            })
            .await
            .unwrap()[0]
            .id;
        let uid = library.get_track(track_id).await.unwrap().uid.0;

        // Initially no alternate source binding exists.
        assert_eq!(binding(&library, track_id).await.unwrap(), None);

        // Saving a candidate makes binding return it verbatim.
        let cand = sample_candidate("dev.lekis.alt.one", "ext-42");
        save_binding(&library, &uid, &cand).await.unwrap();
        assert_eq!(binding(&library, track_id).await.unwrap(), Some(cand));

        // Corrupt JSON stored under the setting key surfaces InvalidArgument.
        library
            .set_setting(&key(&uid), "{corrupt-json")
            .await
            .unwrap();
        let err = binding(&library, track_id).await.unwrap_err();
        assert_eq!(err.code, ErrorCode::InvalidArgument);

        let _ = std::fs::remove_dir_all(&root);
    }

    #[tokio::test]
    async fn candidate_media_resolves_stream_headers_and_rejects_disabled_plugin_source() {
        let root = temp_root("media");
        let library = Library::open(&root.join("library.sqlite")).unwrap();
        let plugins = crate::plugins::PluginManager::new(&root, library.clone());
        let pkg = write_source_plugin(
            &root,
            "dev.lekis.alt.stream",
            r#"
            export function stream({ id }) {
                return {
                    url: `https://cdn.example.com/audio/${id}.flac`,
                    headers: { "X-Custom": "moon" },
                };
            }
            "#,
        );
        plugins.install(&pkg).await.unwrap();

        let cand = sample_candidate("dev.lekis.alt.stream", "song-9");
        let media = cand.media(&library, &plugins, TrackId(7)).await.unwrap();
        assert_eq!(media.track_id, TrackId(7));
        assert_eq!(media.duration_hint_ms, 215_000);
        match media.location {
            MediaLocation::Url { url, headers } => {
                assert_eq!(url, "https://cdn.example.com/audio/song-9.flac");
                assert!(headers.contains(&("X-Custom".into(), "moon".into())));
            }
            other => panic!("expected Url media location, got {other:?}"),
        }

        // Disabling the plugin source in library blocks media resolution.
        library
            .add_source(SourceConfig {
                id: None,
                kind: SourceKind::Plugin,
                name: "Disabled Plugin".into(),
                addresses: vec!["plugin://dev.lekis.alt.stream".into()],
                root_path: "dev.lekis.alt.stream".into(),
                credential_ref: None,
                options: BTreeMap::new(),
                enabled: false,
            })
            .await
            .unwrap();
        let err = cand
            .media(&library, &plugins, TrackId(7))
            .await
            .unwrap_err();
        assert_eq!(err.code, ErrorCode::Unsupported);

        let _ = std::fs::remove_dir_all(&root);
    }

    #[tokio::test]
    async fn core_search_reset_and_preview_guards_for_alternate_sources() {
        let root = temp_root("core-flow");
        let music = root.join("music");
        std::fs::create_dir_all(&music).unwrap();
        std::fs::write(music.join("local.flac"), b"dummy").unwrap();

        let core = LekisCore::with_runtime(
            CoreConfig::for_tests(&root),
            PlatformServices::in_memory(),
            tokio::runtime::Handle::current(),
        )
        .unwrap();

        let pkg = write_source_plugin(
            &root,
            "dev.lekis.alt.search",
            r#"
            export function search({ query }) {
                return {
                    items: [
                        { id: "orig-1", title: "Moon", artists: ["Luna"], durationMs: 200000 },
                        { id: "alt-1", title: "Moon (HQ)", artists: ["Luna"], durationMs: 201000 },
                        { id: "alt-1", title: "Moon (Dup)", artists: ["Luna"], durationMs: 201000 },
                        { id: "bad-stream", title: "Broken", artists: ["Luna"], durationMs: 200000 },
                        { id: "alt-2", title: "Moon (Master)", artists: ["Luna"], durationMs: 202000 },
                    ]
                };
            }
            export function stream({ id }) {
                if (id === "bad-stream") {
                    throw new Error("stream unavailable");
                }
                return { url: `https://cdn.example.com/${id}.flac` };
            }
            "#,
        );
        core.install_plugin_from_path(pkg.to_string_lossy().into_owned())
            .await
            .unwrap();

        // Import an online track via search_plugin (creates Plugin source with external_id "orig-1").
        let online_res = core
            .search_plugin("dev.lekis.alt.search".into(), "Moon".into(), 5)
            .await
            .unwrap();
        let online_track = online_res
            .tracks
            .iter()
            .find(|t| t.title == "Moon")
            .unwrap()
            .id;

        // Empty query short-circuits to empty list without hitting plugin.
        assert!(core
            .search_alternate_sources(online_track, "dev.lekis.alt.search".into(), "   ".into())
            .await
            .unwrap()
            .is_empty());

        // Online track search excludes original_id, deduplicates, and filters unstreamable candidates.
        let cands = core
            .search_alternate_sources(online_track, "dev.lekis.alt.search".into(), "Moon".into())
            .await
            .unwrap();
        let ids: Vec<&str> = cands.iter().map(|c| c.external_id.as_str()).collect();
        assert_eq!(ids, vec!["alt-1", "alt-2"]);

        // Add a local-only track and confirm search_alternate_sources rejects filesystem-only tracks.
        let local_src = core
            .add_source(SourceConfig {
                id: None,
                kind: SourceKind::Local,
                name: "Local".into(),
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
            .upsert_scanned(vec![ScannedFile {
                source_id: local_src,
                path: "local.flac".into(),
                size: 5,
                mtime_ms: 1,
                tags: ScannedTags {
                    title: "Local Only".into(),
                    artists: vec!["Disk".into()],
                    duration_ms: 120_000,
                    ..Default::default()
                },
            }])
            .await
            .unwrap();
        let local_track = core
            .list_tracks_by_source(
                lekis_types::TrackSourceScope::Local,
                TrackQuery {
                    sort: TrackSort::Title,
                    offset: 0,
                    limit: 10,
                },
            )
            .await
            .unwrap()[0]
            .id;
        let local_err = core
            .search_alternate_sources(local_track, "dev.lekis.alt.search".into(), "Moon".into())
            .await
            .unwrap_err();
        assert_eq!(local_err.code, ErrorCode::InvalidArgument);

        // Save binding directly, read through LekisCore, then reset and confirm cleared.
        let uid = core
            .services
            .library
            .get_track(online_track)
            .await
            .unwrap()
            .uid
            .0;
        save_binding(&core.services.library, &uid, &cands[0])
            .await
            .unwrap();
        assert_eq!(
            core.get_alternate_source(online_track).await.unwrap(),
            Some(cands[0].clone())
        );
        core.reset_alternate_source(online_track).await.unwrap();
        assert_eq!(core.get_alternate_source(online_track).await.unwrap(), None);

        // Preview when track is not currently playing -> InvalidArgument.
        let preview_err = core
            .preview_alternate_source(online_track, cands[0].clone())
            .await
            .unwrap_err();
        assert_eq!(preview_err.code, ErrorCode::InvalidArgument);

        // Finishing a non-existent preview: remember=false is Ok(()), remember=true is InvalidArgument.
        core.finish_alternate_source_preview(999, false)
            .await
            .unwrap();
        let commit_err = core
            .finish_alternate_source_preview(999, true)
            .await
            .unwrap_err();
        assert_eq!(commit_err.code, ErrorCode::InvalidArgument);

        drop(core);
        let _ = std::fs::remove_dir_all(&root);
    }
}
