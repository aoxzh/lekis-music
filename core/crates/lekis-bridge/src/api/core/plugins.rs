//! 插件生命周期、权限、设置与扩展检索/浏览/视频桥接接口。

use std::sync::Arc;

use flutter_rust_bridge::frb;

use crate::api::dto::*;
use crate::api::error::CoreError;
use crate::frb_generated::StreamSink;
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

// ---- 声明式社区规则与音源测试台（API 1.3）----

/// 预解析单条/多条声明式规则 JSON 或 `lekis://rule/...` 分享码（不写入磁盘）。
pub async fn preview_rule_import(
    raw_input: String,
) -> Result<Vec<RuleImportPreviewDto>, CoreError> {
    Ok(core()
        .plugin_service()
        .preview_rule_import(raw_input)
        .await?
        .into_iter()
        .map(Into::into)
        .collect())
}

/// 导入单条或多条声明式社区音源规则（JSON / 规则数组 / `lekis://rule/...` 分享码）。
pub async fn install_rule_text(raw_input: String) -> Result<Vec<PluginInfoDto>, CoreError> {
    Ok(core()
        .plugin_service()
        .install_rule_text(raw_input)
        .await?
        .into_iter()
        .map(Into::into)
        .collect())
}

/// 导出已安装声明式规则插件的完整自包含 JSON。
pub async fn export_rule_json(plugin_id: String) -> Result<String, CoreError> {
    Ok(core().plugin_service().export_rule_json(plugin_id).await?)
}

/// 导出已安装声明式规则插件的 `lekis://rule/...` 分享码。
pub async fn export_rule_share_code(plugin_id: String) -> Result<String, CoreError> {
    Ok(core()
        .plugin_service()
        .export_rule_share_code(plugin_id)
        .await?)
}

/// 只读测试已安装音源插件的搜索能力（不写入资料库）。
pub async fn test_plugin_search(
    plugin_id: String,
    query: String,
    limit: u32,
) -> Result<PluginSearchTestResultDto, CoreError> {
    Ok(core()
        .plugin_service()
        .test_plugin_search(plugin_id, query, limit)
        .await?
        .into())
}

/// 测试已安装音源插件的播放流解析与权限校验。
pub async fn test_plugin_stream(
    plugin_id: String,
    track_id: String,
) -> Result<PluginStreamTestResultDto, CoreError> {
    Ok(core()
        .plugin_service()
        .test_plugin_stream(plugin_id, track_id)
        .await?
        .into())
}

/// 内存热测未保存的声明式规则草稿的搜索能力。
pub async fn test_rule_draft_search(
    raw_rule_json: String,
    query: String,
    limit: u32,
) -> Result<PluginSearchTestResultDto, CoreError> {
    Ok(core()
        .plugin_service()
        .test_rule_draft_search(raw_rule_json, query, limit)
        .await?
        .into())
}

/// 内存热测未保存的声明式规则草稿的播放流解析。
pub async fn test_rule_draft_stream(
    raw_rule_json: String,
    track_id: String,
) -> Result<PluginStreamTestResultDto, CoreError> {
    Ok(core()
        .plugin_service()
        .test_rule_draft_stream(raw_rule_json, track_id)
        .await?
        .into())
}

/// 取出插件通过 `host.openURL` 排队的已校验 HTTPS 外链请求并清空队列。
#[frb(sync)]
pub fn drain_plugin_open_urls() -> Vec<PluginOpenUrlRequestDto> {
    core()
        .plugin_service()
        .drain_pending_open_urls()
        .into_iter()
        .map(|(plugin_id, url)| PluginOpenUrlRequestDto { plugin_id, url })
        .collect()
}

/// 订阅插件 `host.openURL` 外部链接打开请求流（仅包含已校验网络权限的 HTTPS 链接）。
///
/// 订阅后会先冲刷此前积压的待打开队列，并在后续插件调用 `host.openURL` 时实时推送给前端。
pub fn subscribe_plugin_open_urls(sink: StreamSink<PluginOpenUrlRequestDto>) {
    for (plugin_id, url) in core().plugin_service().drain_pending_open_urls() {
        let _ = sink.add(PluginOpenUrlRequestDto { plugin_id, url });
    }
    let handler = Arc::new(move |plugin_id: &str, url: &str| {
        sink.add(PluginOpenUrlRequestDto {
            plugin_id: plugin_id.to_string(),
            url: url.to_string(),
        })
        .map_err(|_| "openURL listener closed".to_string())
    });
    core().plugin_service().set_open_url_handler(Some(handler));
}
