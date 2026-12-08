//! 插件生命周期、权限、设置与扩展检索/浏览/视频桥接接口。

#[allow(unused_imports)]
use flutter_rust_bridge::frb;

#[allow(unused_imports)]
use crate::api::dto::*;
use crate::api::error::CoreError;
use crate::internal::core;

/// Search an enabled source plugin for playable tracks.
pub async fn search_plugin(
    plugin_id: String,
    query: String,
    limit: u32,
) -> Result<SearchResultsDto, CoreError> {
    Ok(core()
        .plugin_service()
        .search_plugin(plugin_id, query, limit)
        .await?
        .into())
}

/// Open a source plugin's official video page for one track.
pub async fn plugin_video(
    plugin_id: String,
    external_id: String,
) -> Result<VideoTargetDto, CoreError> {
    Ok(core()
        .plugin_service()
        .plugin_video(plugin_id, external_id)
        .await?
        .into())
}

/// Ask an optional video-provider plugin to resolve another source's track.
pub async fn plugin_resolve_video(
    resolver_id: String,
    source_plugin_id: String,
    external_id: String,
    title: Option<String>,
    artists: Vec<String>,
) -> Result<VideoTargetDto, CoreError> {
    Ok(core()
        .plugin_resolve_video(resolver_id, source_plugin_id, external_id, title, artists)
        .await?
        .into())
}

/// Browse an enabled source plugin's public pages and collections.
pub async fn browse_plugin(
    plugin_id: String,
    path: String,
    cursor: Option<String>,
) -> Result<PluginBrowsePageDto, CoreError> {
    Ok(core()
        .plugin_service()
        .browse_plugin(plugin_id, path, cursor)
        .await?
        .into())
}

// ---- 本地插件 ----

/// 已安装插件列表。清单损坏的插件也会返回，错误放在 `error` 字段。
pub async fn plugins() -> Result<Vec<PluginInfoDto>, CoreError> {
    Ok(core()
        .plugins()
        .await?
        .into_iter()
        .map(Into::into)
        .collect())
}

/// 从本地文件夹或 `.zip` 安装插件。
pub async fn install_plugin_from_path(path: String) -> Result<PluginInfoDto, CoreError> {
    Ok(core()
        .plugin_service()
        .install_plugin_from_path(path)
        .await?
        .into())
}

/// 启用 / 停用插件（状态持久化）。
pub async fn set_plugin_enabled(plugin_id: String, enabled: bool) -> Result<(), CoreError> {
    Ok(core()
        .plugin_service()
        .set_plugin_enabled(plugin_id, enabled)
        .await?)
}

/// Grant or revoke Android native code execution independently of plugin settings.
pub async fn set_plugin_native_android_allowed(
    plugin_id: String,
    allowed: bool,
) -> Result<(), CoreError> {
    Ok(core()
        .set_plugin_native_android_allowed(plugin_id, allowed)
        .await?)
}

/// 移除插件及其数据目录和设置。
pub async fn remove_plugin(plugin_id: String) -> Result<(), CoreError> {
    Ok(core().plugin_service().remove_plugin(plugin_id).await?)
}

/// 插件的设置项及当前值（密码项不回传值）。
pub async fn plugin_settings(plugin_id: String) -> Result<Vec<PluginSettingDto>, CoreError> {
    Ok(core()
        .plugin_settings(plugin_id)
        .await?
        .into_iter()
        .map(Into::into)
        .collect())
}

/// 保存一个插件设置项。
pub async fn set_plugin_setting(
    plugin_id: String,
    key: String,
    value: String,
) -> Result<(), CoreError> {
    Ok(core()
        .plugin_service()
        .set_plugin_setting(plugin_id, key, value)
        .await?)
}

/// 本地插件目录（设置页可以复制路径）。
#[frb(sync)]
pub fn plugins_dir() -> String {
    core().plugin_service().plugins_dir()
}

/// 从社区目录 JSON 检查已安装插件的 SemVer 新版本。
pub async fn check_plugin_updates(
    catalog_url: String,
) -> Result<Vec<PluginUpdateInfoDto>, CoreError> {
    Ok(core()
        .plugin_service()
        .check_plugin_updates(catalog_url)
        .await?
        .into_iter()
        .map(Into::into)
        .collect())
}

/// 使用受信 Ed25519 公钥（base64，32 字节）校验已安装插件清单的签名。
pub async fn verify_plugin_manifest_signature(
    plugin_id: String,
    trusted_public_key_b64: String,
) -> Result<bool, CoreError> {
    Ok(core()
        .plugin_service()
        .verify_plugin_manifest_signature(plugin_id, trusted_public_key_b64)
        .await?)
}
