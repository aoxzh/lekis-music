//! 插件清单、权限、设置与扩展能力 DTO。

#[allow(unused_imports)]
use super::*;
#[allow(unused_imports)]
use lekis_types as t;
#[allow(unused_imports)]
use lekis_types::{
    LibraryScope, PlaybackState, RepeatMode, ScanPhase, ShuffleMode, SourceKind, SyncState,
    TrackSort,
};
#[allow(unused_imports)]
use std::collections::HashMap;
#[allow(unused_imports)]
use std::path::PathBuf;

// ---------------------------------------------------------------------------
// 本地插件（PLG-01~07）
// ---------------------------------------------------------------------------

/// 插件声明的权限摘要。
#[derive(Debug, Clone)]
pub struct PluginPermissionsDto {
    /// 允许访问的域名。
    pub network: Vec<String>,
    /// 允许启动的外部程序。
    pub process: Vec<String>,
    /// 需要附加请求头的域名（不包含头的值）。
    pub request_header_hosts: Vec<String>,
    /// 是否需要网页登录。
    pub web_sign_in: bool,
    /// Whether the plugin declares an Android native extension.
    pub native_android: bool,
    /// 存储配额（KB）。
    pub storage_kb: u32,
}

impl From<lekis_core::PluginPermissions> for PluginPermissionsDto {
    fn from(p: lekis_core::PluginPermissions) -> Self {
        Self {
            network: p.network,
            process: p.process,
            request_header_hosts: p.request_header_hosts,
            web_sign_in: p.web_sign_in,
            native_android: p.native_android,
            storage_kb: p.storage_kb,
        }
    }
}

/// 一个插件设置项及当前值。
#[derive(Debug, Clone)]
pub struct PluginSettingDto {
    /// 设置 key。
    pub key: String,
    /// 展示标签（可能是 locales 里的键）。
    pub label: String,
    /// 帮助文字（可能是 locales 里的键）。
    pub help: Option<String>,
    /// `string` / `password` / `boolean` / `select`。
    pub kind: String,
    /// 下拉选项。
    pub options: Vec<String>,
    /// 默认值（密码为空）。
    pub default_value: Option<String>,
    /// 当前值（密码永远为 `None`）。
    pub value: Option<String>,
    /// 是否已经保存过值。
    pub has_value: bool,
    /// 是否是密码项。
    pub secret: bool,
}

impl From<lekis_core::PluginSettingView> for PluginSettingDto {
    fn from(s: lekis_core::PluginSettingView) -> Self {
        Self {
            key: s.key,
            label: s.label,
            help: s.help,
            kind: s.kind,
            options: s.options,
            default_value: s.default,
            value: s.value,
            has_value: s.has_value,
            secret: s.secret,
        }
    }
}

/// A source-plugin folder or collection.
#[derive(Debug, Clone)]
pub struct PluginFolderDto {
    /// Opaque plugin browse path.
    pub id: String,
    /// Display title.
    pub title: String,
    /// Optional description.
    pub subtitle: Option<String>,
}

/// One source-plugin browse page, using ordinary playback track IDs.
#[derive(Debug, Clone)]
pub struct PluginBrowsePageDto {
    /// Navigable folders and collections.
    pub folders: Vec<PluginFolderDto>,
    /// Playable tracks.
    pub tracks: Vec<TrackRowDto>,
    /// Opaque next-page cursor.
    pub next: Option<String>,
}

impl From<lekis_core::PluginBrowsePage> for PluginBrowsePageDto {
    fn from(page: lekis_core::PluginBrowsePage) -> Self {
        Self {
            folders: page
                .folders
                .into_iter()
                .map(|folder| PluginFolderDto {
                    id: folder.id,
                    title: folder.title,
                    subtitle: folder.subtitle,
                })
                .collect(),
            tracks: page.tracks.into_iter().map(Into::into).collect(),
            next: page.next,
        }
    }
}

/// 已安装的本地插件。
#[derive(Debug, Clone)]
pub struct PluginInfoDto {
    /// 插件 id；清单损坏时是目录名。
    pub id: String,
    /// 名称；清单损坏时是目录名。
    pub name: String,
    /// 版本。
    pub version: String,
    /// 插件 API 版本。
    pub api_version: String,
    /// `js` / `wasm` / `none`。
    pub runtime: String,
    /// Optional foreign-plugin source protocol.
    pub compatibility: Option<String>,
    /// 插件类型。
    pub kinds: Vec<String>,
    /// 入口文件。
    pub entry: Option<String>,
    /// 是否启用。
    pub enabled: bool,
    /// Independent user grant to run Android native code.
    pub native_android_granted: bool,
    /// 清单错误（正常为 `None`）。
    pub error: Option<String>,
    /// 插件目录名。
    pub directory: String,
    /// 作者。
    pub author: Option<String>,
    /// 主页。
    pub homepage: Option<String>,
    /// 权限摘要。
    pub permissions: PluginPermissionsDto,
    /// 设置项。
    pub settings: Vec<PluginSettingDto>,
    /// Ed25519 清单签名状态：`unsigned` / `signed_valid` / `signed_invalid` / `signed_unverified`。
    pub signature_status: String,
    /// 是否在清单中声明了发布者 Ed25519 公钥。
    pub has_public_key: bool,
}

impl From<lekis_core::PluginInfo> for PluginInfoDto {
    fn from(p: lekis_core::PluginInfo) -> Self {
        Self {
            id: p.id,
            name: p.name,
            version: p.version,
            api_version: p.api_version,
            runtime: p.runtime,
            compatibility: p.compatibility,
            kinds: p.kinds,
            entry: p.entry,
            enabled: p.enabled,
            native_android_granted: p.native_android_granted,
            error: p.error,
            directory: p.directory,
            author: p.author,
            homepage: p.homepage,
            permissions: p.permissions.into(),
            settings: p.settings.into_iter().map(Into::into).collect(),
            signature_status: p.signature_status,
            has_public_key: p.has_public_key,
        }
    }
}

/// 从远端社区目录比对得到的可用插件更新（SemVer）。
#[derive(Debug, Clone)]
pub struct PluginUpdateInfoDto {
    /// 插件反向域名 ID。
    pub id: String,
    /// 当前已安装版本。
    pub current_version: String,
    /// 远端最新版本。
    pub latest_version: String,
    /// `.zip` 下载地址。
    pub download_url: String,
    /// 可选 SHA-256 校验和。
    pub sha256: Option<String>,
    /// 可选更新说明。
    pub changelog: Option<String>,
}

impl From<lekis_core::PluginUpdateInfo> for PluginUpdateInfoDto {
    fn from(u: lekis_core::PluginUpdateInfo) -> Self {
        Self {
            id: u.id,
            current_version: u.current_version,
            latest_version: u.latest_version,
            download_url: u.download_url,
            sha256: u.sha256,
            changelog: u.changelog,
        }
    }
}

/// 插件返回的官方视频页。
#[derive(Debug, Clone)]
pub struct VideoTargetDto {
    /// 官方页面地址（HTTPS）。
    pub url: String,
    /// 页面标题。
    pub title: Option<String>,
}

impl From<lekis_core::VideoTarget> for VideoTargetDto {
    fn from(v: lekis_core::VideoTarget) -> Self {
        Self {
            url: v.url,
            title: v.title,
        }
    }
}
