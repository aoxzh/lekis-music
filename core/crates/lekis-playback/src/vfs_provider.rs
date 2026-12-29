//! Instance-injected VFS resolution for playback decoders and engines.
//!
//! Replaces the legacy process-global `vfs_access` registry (`OnceLock<Mutex<Registry>>`):
//! every `PlaybackEngine`, `Session`, and `open_decoder` call receives an explicit
//! `Arc<dyn VfsProvider>` owned by the host (`lekis-core`), eliminating global mutable state,
//! cross-test `SourceId` collisions, and mutex-held resolver callbacks.

use async_trait::async_trait;
use lekis_types::{ErrorCode, LekisError, Result, SourceId};
use lekis_vfs::Vfs;
use std::collections::HashMap;
use std::sync::{Arc, RwLock};

/// Resolves [`lekis_vfs::Vfs`] handles by [`SourceId`] on demand.
#[async_trait]
pub trait VfsProvider: Send + Sync {
    /// Returns a ready [`Vfs`] for `source_id`, lazily opening and caching it if needed.
    async fn get_vfs(&self, source_id: SourceId) -> Result<Arc<dyn Vfs>>;

    /// Forces a fresh [`Vfs`] connection for `source_id`, atomically replacing any cached instance.
    async fn reopen_vfs(&self, source_id: SourceId) -> Result<Arc<dyn Vfs>> {
        self.get_vfs(source_id).await
    }

    /// Reopens `source_id` only if the cached instance is still `stale` (singleflight coalescing).
    ///
    /// When multiple concurrent requests fail on the same stale connection, only the first opens
    /// a replacement; subsequent callers receive the freshly opened instance instead of repeatedly
    /// tearing down connection pools and WebDAV Digest auth state.
    async fn reopen_if_stale(
        &self,
        source_id: SourceId,
        stale: &Arc<dyn Vfs>,
    ) -> Result<Arc<dyn Vfs>> {
        let _ = stale;
        self.reopen_vfs(source_id).await
    }

    /// Drops any cached [`Vfs`] instance for `source_id` (e.g., source updated or removed).
    fn evict(&self, _source_id: SourceId) {}
}

/// Stand-in provider for standalone decoder/CLI unit tests that only play local files or URLs.
#[derive(Debug, Default, Clone, Copy)]
pub struct NoopVfsProvider;

#[async_trait]
impl VfsProvider for NoopVfsProvider {
    async fn get_vfs(&self, source_id: SourceId) -> Result<Arc<dyn Vfs>> {
        Err(LekisError::new(
            ErrorCode::NotImplemented,
            format!(
                "音源连接未就绪（source {}），未配置 VFS 提供器",
                source_id.0
            ),
        ))
    }
}

/// Instance-scoped in-memory [`VfsProvider`] backed by a local `HashMap` (no global state).
///
/// Useful for isolated unit and integration tests that want to inject specific `LocalVfs` or
/// fault-injecting mock `Vfs` instances without a full `lekis-core` runtime.
#[derive(Default)]
pub struct MapVfsProvider {
    entries: RwLock<HashMap<SourceId, Arc<dyn Vfs>>>,
}

impl MapVfsProvider {
    /// Creates an empty in-memory VFS provider.
    pub fn new() -> Self {
        Self::default()
    }

    /// Inserts or replaces the VFS instance for `source_id`.
    pub fn insert(&self, source_id: SourceId, vfs: Arc<dyn Vfs>) {
        if let Ok(mut map) = self.entries.write() {
            map.insert(source_id, vfs);
        }
    }

    /// Removes the VFS instance for `source_id`.
    pub fn remove(&self, source_id: SourceId) {
        if let Ok(mut map) = self.entries.write() {
            map.remove(&source_id);
        }
    }
}

#[async_trait]
impl VfsProvider for MapVfsProvider {
    async fn get_vfs(&self, source_id: SourceId) -> Result<Arc<dyn Vfs>> {
        let found = self
            .entries
            .read()
            .ok()
            .and_then(|map| map.get(&source_id).cloned());
        found.ok_or_else(|| {
            LekisError::new(
                ErrorCode::NotImplemented,
                format!("音源连接未就绪（source {}）", source_id.0),
            )
        })
    }

    fn evict(&self, source_id: SourceId) {
        self.remove(source_id);
    }
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod tests {
    use super::*;
    use lekis_vfs::local::LocalVfs;

    #[tokio::test]
    async fn map_vfs_provider_is_isolated_per_instance() {
        let dir = std::env::temp_dir();
        let vfs: Arc<dyn Vfs> = Arc::new(LocalVfs::new(&dir).expect("absolute path"));
        let p1 = MapVfsProvider::new();
        let p2 = MapVfsProvider::new();
        let id = SourceId(1);

        p1.insert(id, vfs);
        assert!(p1.get_vfs(id).await.is_ok());
        assert!(p2.get_vfs(id).await.is_err());

        p1.evict(id);
        assert!(p1.get_vfs(id).await.is_err());
    }

    #[tokio::test]
    async fn noop_vfs_provider_returns_not_implemented() {
        let err = NoopVfsProvider
            .get_vfs(SourceId(7))
            .await
            .err()
            .expect("noop provider must fail");
        assert_eq!(err.code, ErrorCode::NotImplemented);
    }
}
