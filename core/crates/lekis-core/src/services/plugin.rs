//! 插件管理、权限与插件扩展能力服务（共享基础设施层）。

use crate::{
    plugins,
    runtime::{run_on, Services},
    LekisCore, VideoTarget,
};
use lekis_types::*;
use std::future::Future;
use std::sync::Arc;
use tokio::runtime::Handle;

/// 插件生命周期、权限与扩展能力领域服务。
#[derive(Clone)]
pub struct PluginService {
    handle: Handle,
    services: Arc<Services>,
}

impl PluginService {
    pub(crate) fn new(handle: Handle, services: Arc<Services>) -> Self {
        Self { handle, services }
    }

    async fn run<F, T>(&self, fut: F) -> Result<T>
    where
        F: Future<Output = Result<T>> + Send + 'static,
        T: Send + 'static,
    {
        run_on(&self.handle, fut).await
    }

    /// Search a specific enabled source plugin; results use ordinary queue-compatible IDs.
    pub async fn search_plugin(
        &self,
        plugin_id: String,
        query: String,
        limit: u32,
    ) -> Result<SearchResults> {
        let s = self.services.clone();
        self.run(async move {
            let results = s.plugins.search(&plugin_id, &query, limit).await?;
            if !results.tracks.is_empty() {
                s.events.emit(CoreEvent::LibraryChanged {
                    scope: LibraryScope::Catalog,
                });
                s.events.emit(CoreEvent::LibraryChanged {
                    scope: LibraryScope::Sources,
                });
            }
            Ok(results)
        })
        .await
    }

    /// 打开某首源曲目的官方视频页；插件只返回页面地址，不返回视频流。
    pub async fn plugin_video(
        &self,
        plugin_id: String,
        external_id: String,
    ) -> Result<VideoTarget> {
        let s = self.services.clone();
        self.run(async move { s.plugins.video(&plugin_id, &external_id).await })
            .await
    }

    /// 让可选的视频提供方插件把其他音源的曲目映射到官方视频页。
    pub async fn plugin_resolve_video(
        &self,
        resolver_id: String,
        source_plugin_id: String,
        external_id: String,
        title: Option<String>,
        artists: Vec<String>,
    ) -> Result<VideoTarget> {
        let s = self.services.clone();
        self.run(async move {
            s.plugins
                .resolve_video(
                    &resolver_id,
                    &source_plugin_id,
                    &external_id,
                    title.as_deref(),
                    &artists,
                )
                .await
        })
        .await
    }

    /// Browse a source plugin's home, folders and collections.
    pub async fn browse_plugin(
        &self,
        plugin_id: String,
        path: String,
        cursor: Option<String>,
    ) -> Result<plugins::PluginBrowsePage> {
        let s = self.services.clone();
        self.run(async move {
            let page = s
                .plugins
                .browse(&plugin_id, &path, cursor.as_deref())
                .await?;
            if !page.tracks.is_empty() {
                s.events.emit(CoreEvent::LibraryChanged {
                    scope: LibraryScope::Catalog,
                });
            }
            Ok(page)
        })
        .await
    }

    /// 本地插件目录（`<data_dir>/plugins`）。设置页可以展示或复制这个路径。
    pub fn plugins_dir(&self) -> String {
        self.services.plugins.root().to_string_lossy().into_owned()
    }

    /// 运行期注册或清除插件 `host.openURL` 回调钩子（回调仅接收已校验域名权限的 HTTPS URL）。
    pub fn set_open_url_handler(&self, handler: Option<lekis_plugin_host::OpenUrlHandler>) {
        self.services.plugins.set_open_url_handler(handler);
    }

    /// 取出在未注册实时回调期间插件通过 `host.openURL` 排队的 `(plugin_id, url)` 列表。
    pub fn drain_pending_open_urls(&self) -> Vec<(String, String)> {
        self.services.plugins.take_pending_open_urls()
    }

    /// 已安装插件列表。清单损坏的插件也会返回，错误放在 `error` 字段。
    pub async fn plugins(&self) -> Result<Vec<plugins::PluginInfo>> {
        self.services.plugins.list().await
    }

    /// 从本地文件夹或 `.zip` 安装插件。
    pub async fn install_plugin_from_path(&self, path: String) -> Result<plugins::PluginInfo> {
        self.services
            .plugins
            .install(std::path::Path::new(&path))
            .await
    }

    /// 启用 / 停用插件。状态持久化在资料库设置里。
    pub async fn set_plugin_enabled(&self, plugin_id: String, enabled: bool) -> Result<()> {
        self.services.plugins.set_enabled(&plugin_id, enabled).await
    }

    /// Grant or revoke execution of a plugin's declared Android native extension.
    pub async fn set_plugin_native_android_allowed(
        &self,
        plugin_id: String,
        allowed: bool,
    ) -> Result<()> {
        self.services
            .plugins
            .set_native_android_allowed(&plugin_id, allowed)
            .await
    }

    /// 移除插件目录、插件数据和相关设置。
    pub async fn remove_plugin(&self, plugin_id: String) -> Result<()> {
        self.services.plugins.remove(&plugin_id).await
    }

    /// 插件声明的设置项及当前值（密码项不回传值）。
    pub async fn plugin_settings(
        &self,
        plugin_id: String,
    ) -> Result<Vec<plugins::PluginSettingView>> {
        self.services.plugins.settings(&plugin_id).await
    }

    /// 保存一个插件设置项。
    pub async fn set_plugin_setting(
        &self,
        plugin_id: String,
        key: String,
        value: String,
    ) -> Result<()> {
        self.services
            .plugins
            .set_setting(&plugin_id, &key, &value)
            .await
    }

    /// 检查社区目录中是否有已安装插件的 SemVer 新版本。
    pub async fn check_plugin_updates(
        &self,
        catalog_url: String,
    ) -> Result<Vec<lekis_plugin_host::PluginUpdateInfo>> {
        let s = self.services.clone();
        self.run(async move { s.plugins.check_updates(&catalog_url).await })
            .await
    }

    /// 使用受信 Ed25519 公钥（base64，32 字节）校验已安装插件的清单签名。
    pub async fn verify_plugin_manifest_signature(
        &self,
        plugin_id: String,
        trusted_public_key_b64: String,
    ) -> Result<bool> {
        let s = self.services.clone();
        self.run(async move {
            s.plugins
                .verify_manifest_signature(&plugin_id, &trusted_public_key_b64)
        })
        .await
    }

    /// 预解析单条/多条声明式规则 JSON 或 `lekis://rule/...` 分享码（不写入磁盘）。
    pub async fn preview_rule_import(
        &self,
        raw_input: String,
    ) -> Result<Vec<plugins::RuleImportPreview>> {
        let s = self.services.clone();
        self.run(async move { s.plugins.preview_rule_import(&raw_input).await })
            .await
    }

    /// 导入单条或多条声明式社区音源规则（JSON / 规则数组 / `lekis://rule/...` 分享码）。
    pub async fn install_rule_text(&self, raw_input: String) -> Result<Vec<plugins::PluginInfo>> {
        let s = self.services.clone();
        self.run(async move { s.plugins.install_rule_text(&raw_input).await })
            .await
    }

    /// 导出已安装声明式规则插件的完整自包含 JSON。
    pub async fn export_rule_json(&self, plugin_id: String) -> Result<String> {
        let s = self.services.clone();
        self.run(async move { s.plugins.export_rule_json(&plugin_id) })
            .await
    }

    /// 导出已安装声明式规则插件的 `lekis://rule/...` 分享码。
    pub async fn export_rule_share_code(&self, plugin_id: String) -> Result<String> {
        let s = self.services.clone();
        self.run(async move { s.plugins.export_rule_share_code(&plugin_id) })
            .await
    }

    /// 只读测试已安装音源插件的搜索能力（不污染资料库）。
    pub async fn test_plugin_search(
        &self,
        plugin_id: String,
        query: String,
        limit: u32,
    ) -> Result<plugins::PluginSearchTestResult> {
        let s = self.services.clone();
        self.run(async move {
            s.plugins
                .test_plugin_search(&plugin_id, &query, limit)
                .await
        })
        .await
    }

    /// 测试已安装音源插件的播放流解析与域名权限校验。
    pub async fn test_plugin_stream(
        &self,
        plugin_id: String,
        track_id: String,
    ) -> Result<plugins::PluginStreamTestResult> {
        let s = self.services.clone();
        self.run(async move { s.plugins.test_plugin_stream(&plugin_id, &track_id).await })
            .await
    }

    /// 内存热测未保存的声明式规则草稿的搜索能力。
    pub async fn test_rule_draft_search(
        &self,
        raw_rule_json: String,
        query: String,
        limit: u32,
    ) -> Result<plugins::PluginSearchTestResult> {
        let s = self.services.clone();
        self.run(async move {
            s.plugins
                .test_rule_draft_search(&raw_rule_json, &query, limit)
                .await
        })
        .await
    }

    /// 内存热测未保存的声明式规则草稿的播放流解析。
    pub async fn test_rule_draft_stream(
        &self,
        raw_rule_json: String,
        track_id: String,
    ) -> Result<plugins::PluginStreamTestResult> {
        let s = self.services.clone();
        self.run(async move {
            s.plugins
                .test_rule_draft_stream(&raw_rule_json, &track_id)
                .await
        })
        .await
    }
}

impl LekisCore {
    /// Search a specific enabled source plugin; results use ordinary queue-compatible IDs.
    pub async fn search_plugin(
        &self,
        plugin_id: String,
        query: String,
        limit: u32,
    ) -> Result<SearchResults> {
        self.plugin_service()
            .search_plugin(plugin_id, query, limit)
            .await
    }

    /// 打开某首源曲目的官方视频页；插件只返回页面地址，不返回视频流。
    pub async fn plugin_video(
        &self,
        plugin_id: String,
        external_id: String,
    ) -> Result<VideoTarget> {
        self.plugin_service()
            .plugin_video(plugin_id, external_id)
            .await
    }

    /// 让可选的视频提供方插件把其他音源的曲目映射到官方视频页。
    pub async fn plugin_resolve_video(
        &self,
        resolver_id: String,
        source_plugin_id: String,
        external_id: String,
        title: Option<String>,
        artists: Vec<String>,
    ) -> Result<VideoTarget> {
        self.plugin_service()
            .plugin_resolve_video(resolver_id, source_plugin_id, external_id, title, artists)
            .await
    }

    /// Browse a source plugin's home, folders and collections.
    pub async fn browse_plugin(
        &self,
        plugin_id: String,
        path: String,
        cursor: Option<String>,
    ) -> Result<plugins::PluginBrowsePage> {
        self.plugin_service()
            .browse_plugin(plugin_id, path, cursor)
            .await
    }

    /// 本地插件目录（`<data_dir>/plugins`）。设置页可以展示或复制这个路径。
    pub fn plugins_dir(&self) -> String {
        self.plugin_service().plugins_dir()
    }

    /// 运行期注册或清除插件 `host.openURL` 回调钩子。
    pub fn set_plugin_open_url_handler(&self, handler: Option<lekis_plugin_host::OpenUrlHandler>) {
        self.plugin_service().set_open_url_handler(handler);
    }

    /// 取出插件通过 `host.openURL` 排队的 `(plugin_id, url)` 列表。
    pub fn drain_plugin_open_urls(&self) -> Vec<(String, String)> {
        self.plugin_service().drain_pending_open_urls()
    }

    /// 已安装插件列表。清单损坏的插件也会返回，错误放在 `error` 字段。
    pub async fn plugins(&self) -> Result<Vec<plugins::PluginInfo>> {
        self.plugin_service().plugins().await
    }

    /// 从本地文件夹或 `.zip` 安装插件。
    pub async fn install_plugin_from_path(&self, path: String) -> Result<plugins::PluginInfo> {
        self.plugin_service().install_plugin_from_path(path).await
    }

    /// 启用 / 停用插件。状态持久化在资料库设置里。
    pub async fn set_plugin_enabled(&self, plugin_id: String, enabled: bool) -> Result<()> {
        self.plugin_service()
            .set_plugin_enabled(plugin_id, enabled)
            .await
    }

    /// Grant or revoke execution of a plugin's declared Android native extension.
    pub async fn set_plugin_native_android_allowed(
        &self,
        plugin_id: String,
        allowed: bool,
    ) -> Result<()> {
        self.plugin_service()
            .set_plugin_native_android_allowed(plugin_id, allowed)
            .await
    }

    /// 移除插件目录、插件数据和相关设置。
    pub async fn remove_plugin(&self, plugin_id: String) -> Result<()> {
        self.plugin_service().remove_plugin(plugin_id).await
    }

    /// 插件声明的设置项及当前值（密码项不回传值）。
    pub async fn plugin_settings(
        &self,
        plugin_id: String,
    ) -> Result<Vec<plugins::PluginSettingView>> {
        self.plugin_service().plugin_settings(plugin_id).await
    }

    /// 保存一个插件设置项。
    pub async fn set_plugin_setting(
        &self,
        plugin_id: String,
        key: String,
        value: String,
    ) -> Result<()> {
        self.plugin_service()
            .set_plugin_setting(plugin_id, key, value)
            .await
    }

    /// 检查社区目录中是否有已安装插件的 SemVer 新版本。
    pub async fn check_plugin_updates(
        &self,
        catalog_url: String,
    ) -> Result<Vec<lekis_plugin_host::PluginUpdateInfo>> {
        self.plugin_service()
            .check_plugin_updates(catalog_url)
            .await
    }

    /// 使用受信 Ed25519 公钥（base64，32 字节）校验已安装插件的清单签名。
    pub async fn verify_plugin_manifest_signature(
        &self,
        plugin_id: String,
        trusted_public_key_b64: String,
    ) -> Result<bool> {
        self.plugin_service()
            .verify_plugin_manifest_signature(plugin_id, trusted_public_key_b64)
            .await
    }

    /// 预解析单条/多条声明式规则 JSON 或 `lekis://rule/...` 分享码（不写入磁盘）。
    pub async fn preview_rule_import(
        &self,
        raw_input: String,
    ) -> Result<Vec<plugins::RuleImportPreview>> {
        self.plugin_service().preview_rule_import(raw_input).await
    }

    /// 导入单条或多条声明式社区音源规则。
    pub async fn install_rule_text(&self, raw_input: String) -> Result<Vec<plugins::PluginInfo>> {
        self.plugin_service().install_rule_text(raw_input).await
    }

    /// 导出已安装声明式规则插件的完整自包含 JSON。
    pub async fn export_rule_json(&self, plugin_id: String) -> Result<String> {
        self.plugin_service().export_rule_json(plugin_id).await
    }

    /// 导出已安装声明式规则插件的 `lekis://rule/...` 分享码。
    pub async fn export_rule_share_code(&self, plugin_id: String) -> Result<String> {
        self.plugin_service()
            .export_rule_share_code(plugin_id)
            .await
    }

    /// 只读测试已安装音源插件的搜索能力。
    pub async fn test_plugin_search(
        &self,
        plugin_id: String,
        query: String,
        limit: u32,
    ) -> Result<plugins::PluginSearchTestResult> {
        self.plugin_service()
            .test_plugin_search(plugin_id, query, limit)
            .await
    }

    /// 测试已安装音源插件的播放流解析。
    pub async fn test_plugin_stream(
        &self,
        plugin_id: String,
        track_id: String,
    ) -> Result<plugins::PluginStreamTestResult> {
        self.plugin_service()
            .test_plugin_stream(plugin_id, track_id)
            .await
    }

    /// 内存热测未保存的声明式规则草稿的搜索能力。
    pub async fn test_rule_draft_search(
        &self,
        raw_rule_json: String,
        query: String,
        limit: u32,
    ) -> Result<plugins::PluginSearchTestResult> {
        self.plugin_service()
            .test_rule_draft_search(raw_rule_json, query, limit)
            .await
    }

    /// 内存热测未保存的声明式规则草稿的播放流解析。
    pub async fn test_rule_draft_stream(
        &self,
        raw_rule_json: String,
        track_id: String,
    ) -> Result<plugins::PluginStreamTestResult> {
        self.plugin_service()
            .test_rule_draft_stream(raw_rule_json, track_id)
            .await
    }
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod tests {
    use super::*;
    use crate::{CoreConfig, PlatformServices};

    #[tokio::test]
    async fn plugin_service_open_url_and_missing_plugin_errors() -> Result<()> {
        static SEQ: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);
        let dir = std::env::temp_dir().join(format!(
            "lekis-plugin-svc-{}-{}",
            std::process::id(),
            SEQ.fetch_add(1, std::sync::atomic::Ordering::Relaxed)
        ));
        std::fs::create_dir_all(&dir).expect("mkdir");
        let core = LekisCore::new(CoreConfig::for_tests(&dir), PlatformServices::in_memory())?;
        let svc = core.plugin_service();

        assert!(svc.plugins_dir().ends_with("plugins"));
        assert!(svc.plugins().await?.is_empty());
        assert!(svc.drain_pending_open_urls().is_empty());

        let called = Arc::new(std::sync::Mutex::new(Vec::<(String, String)>::new()));
        let called_clone = called.clone();
        svc.set_open_url_handler(Some(Arc::new(move |pid, url| {
            called_clone
                .lock()
                .unwrap()
                .push((pid.to_string(), url.to_string()));
            Ok(())
        })));
        svc.set_open_url_handler(None);
        assert!(called.lock().unwrap().is_empty());

        assert!(svc.plugin_settings("missing.plugin".into()).await.is_err());

        let _ = std::fs::remove_dir_all(&dir);
        Ok(())
    }
}
