//! 本地插件管理：扫描 `<data_dir>/plugins/*/plugin.json`，安装 / 移除，保存启用状态和设置。
//!
//! 管理器负责安装、设置和音源编排，JavaScript 执行由
//! `lekis-plugin-host` 负责。插件目录布局：
//!
//! ```text
//! <data_dir>/plugins/<plugin id>/plugin.json
//! <data_dir>/plugin-data/<plugin id>/        # 插件配额内的私有 JSON 存储
//! ```
//!
//! 安装时先复制 / 解压到 `plugins/` 下以 `.install-` 开头的临时目录，校验清单后再
//! `rename` 成最终目录，所以 App 不会看到半安装状态。清单无效的目录会出现在列表里，
//! 错误放在 `error` 字段，不影响其他插件。

mod artwork;
mod capabilities;
mod lyrics;
mod rules;

pub use capabilities::{
    PluginAlbumDetail, PluginAlbumSummary, PluginArtistDetail, PluginArtworkCandidate,
    PluginMetadataResult, PluginPlaylistDetail, PluginPlaylistTrack, PluginScrobbleEvent,
    PluginScrobbleKind,
};
pub use rules::{
    PluginSearchTestResult, PluginStreamTestResult, PluginTestTrack, RuleImportPreview,
};

use lekis_library::{DbResultExt, Library};
use lekis_plugin_host::manifest::{PluginManifest, SettingSpec, SettingType};
use lekis_plugin_host::{
    Capability, JsRuntime, Permissions, PluginRuntime, RuleRuntime, RuleSpec, RuntimeKind,
    WasmRuntime,
};
use lekis_types::{ErrorCode, LekisError, Result};
use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::collections::BTreeMap;
use std::fs;
use std::io::Read;
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::time::{SystemTime, UNIX_EPOCH};

/// 插件流媒体音质偏好在 kv 里的键（`lossless` / `high` / `normal` / `low`）。
pub const PLUGIN_STREAM_QUALITY_SETTING: &str = "plugin.stream_quality";
/// 启用状态在 kv 里的前缀，后面接插件 id。
const ENABLED_PREFIX: &str = "plugin.enabled.";
/// 插件设置项在 kv 里的前缀，后面接 `<插件 id>.<设置 key>`。
const SETTING_PREFIX: &str = "plugin.setting.";
/// 安装临时目录前缀。`list` 会跳过以 `.` 开头的目录。
const STAGING_PREFIX: &str = ".install-";
/// 一个 zip 最多包含的文件数，避免恶意包把设备塞满。
const MAX_ZIP_FILES: usize = 10_000;
/// 解压后的总大小上限（128 MB）。
const MAX_ZIP_BYTES: u64 = 128 * 1024 * 1024;

/// 插件声明的权限摘要（给设置页展示，不参与权限判断）。
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PluginPermissions {
    /// 允许访问的域名。
    pub network: Vec<String>,
    /// 允许启动的外部程序。
    pub process: Vec<String>,
    /// 需要附加请求头的域名（只展示域名，不展示头的值）。
    pub request_header_hosts: Vec<String>,
    /// 是否需要网页登录。
    pub web_sign_in: bool,
    /// 存储配额（KB）。
    pub storage_kb: u32,
    /// Declares application-privileged Android code; requires a separate user grant.
    pub native_android: bool,
}

/// 插件返回的官方视频页。
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct VideoTarget {
    /// 官方页面地址，必须是 HTTPS 且落在插件声明的网络权限内。
    pub url: String,
    /// 页面标题（可选）。
    pub title: Option<String>,
}

/// 一个设置项的当前值和展示信息。
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PluginSettingView {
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
    /// 默认值（已转成展示用的字符串；密码不返回）。
    pub default: Option<String>,
    /// 当前值（密码永远为 `None`）。
    pub value: Option<String>,
    /// 是否已经保存过值（或清单提供了默认值）。
    pub has_value: bool,
    /// 是否是密码项。界面不要回填、也不要记录它的值。
    pub secret: bool,
}

/// 已安装插件的信息。
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PluginInfo {
    /// 清单声明的反向域名 id；清单损坏时退化为目录名。
    pub id: String,
    /// 名称；清单损坏时退化为目录名。
    pub name: String,
    /// 版本。
    pub version: String,
    /// 插件 API 版本。
    pub api_version: String,
    /// `js` / `wasm` / `none`。
    pub runtime: String,
    /// Optional foreign-plugin protocol, currently `mygo`.
    pub compatibility: Option<String>,
    /// 插件类型列表。
    pub kinds: Vec<String>,
    /// 入口文件（相对插件目录）。
    pub entry: Option<String>,
    /// 是否启用。清单损坏时固定为 `false`。
    pub enabled: bool,
    /// Separate Android native-code grant, default false.
    pub native_android_granted: bool,
    /// 清单错误（损坏 / 不支持）。正常插件为 `None`。
    pub error: Option<String>,
    /// 插件目录名。
    pub directory: String,
    /// 作者。
    pub author: Option<String>,
    /// 主页。
    pub homepage: Option<String>,
    /// 权限摘要。
    pub permissions: PluginPermissions,
    /// 清单声明的设置项。
    pub settings: Vec<PluginSettingView>,
    /// Ed25519 清单签名状态：`unsigned` / `self_signed` / `signed_valid` / `signed_invalid` / `signed_unverified`。
    pub signature_status: String,
    /// 是否在清单中声明了发布者公钥。
    pub has_public_key: bool,
}

#[derive(Deserialize)]
struct TrackPage {
    items: Vec<SourceTrack>,
}

#[derive(Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
struct SourceTrack {
    id: String,
    title: String,
    #[serde(default)]
    artists: Vec<String>,
    album: Option<String>,
    #[serde(default)]
    duration_ms: u64,
    #[serde(default)]
    artwork_url: Option<String>,
}

/// A validated source-plugin stream, resolved at playback time.
#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PluginStream {
    /// HTTPS URL inside the plugin's declared hosts.
    pub url: String,
    /// Optional request headers, requiring a declared header host.
    #[serde(default)]
    pub headers: BTreeMap<String, String>,
    /// Optional MIME type reported by the plugin.
    #[serde(default)]
    pub mime_type: Option<String>,
    /// Signed URL expiry in Unix milliseconds.
    pub expires_at: Option<u64>,
}

/// A navigable source-plugin folder; its ID is an opaque browse path.
#[derive(Debug, Clone)]
pub struct PluginFolder {
    /// Opaque path supplied by the plugin.
    pub id: String,
    /// Display title.
    pub title: String,
    /// Optional descriptive text.
    pub subtitle: Option<String>,
}

/// One read-only page of a source plugin, with queue-compatible track rows.
#[derive(Debug, Clone, Default)]
pub struct PluginBrowsePage {
    /// Navigable folders, albums, artists and playlists.
    pub folders: Vec<PluginFolder>,
    /// Tracks imported with stable references.
    pub tracks: Vec<lekis_types::TrackRow>,
    /// Opaque next-page cursor.
    pub next: Option<String>,
}

enum LoadedRuntime {
    Js(JsRuntime),
    Wasm(WasmRuntime),
    Rule(RuleRuntime),
}

impl LoadedRuntime {
    fn restore_storage(&self, entries: BTreeMap<String, String>) -> Result<()> {
        match self {
            Self::Js(r) => r.restore_storage(entries),
            Self::Wasm(r) => r.restore_storage(entries),
            Self::Rule(r) => r.restore_storage(entries),
        }
    }

    fn storage_snapshot_if_dirty(&self) -> Result<Option<(u64, BTreeMap<String, String>)>> {
        match self {
            Self::Js(r) => r.storage_snapshot_if_dirty(),
            Self::Wasm(r) => r.storage_snapshot_if_dirty(),
            Self::Rule(r) => r.storage_snapshot_if_dirty(),
        }
    }

    fn mark_storage_flushed(&self, revision: u64) -> Result<()> {
        match self {
            Self::Js(r) => r.mark_storage_flushed(revision),
            Self::Wasm(r) => r.mark_storage_flushed(revision),
            Self::Rule(r) => r.mark_storage_flushed(revision),
        }
    }

    fn set_open_url_handler(&self, handler: Option<lekis_plugin_host::OpenUrlHandler>) {
        match self {
            Self::Js(r) => r.set_open_url_handler(handler),
            Self::Wasm(r) => r.set_open_url_handler(handler),
            Self::Rule(_) => {}
        }
    }

    fn take_pending_open_urls(&self) -> Vec<String> {
        match self {
            Self::Js(r) => r.take_pending_open_urls(),
            Self::Wasm(r) => r.take_pending_open_urls(),
            Self::Rule(_) => Vec::new(),
        }
    }

    fn set_translations(&self, values: BTreeMap<String, String>) -> Result<()> {
        match self {
            Self::Js(r) => r.set_translations(values),
            Self::Wasm(r) => r.set_translations(values),
            Self::Rule(r) => r.set_translations(values),
        }
    }

    async fn call(
        &self,
        capability: Capability,
        params: serde_json::Value,
    ) -> Result<serde_json::Value> {
        match self {
            Self::Js(r) => r.call(capability, params).await,
            Self::Wasm(r) => r.call(capability, params).await,
            Self::Rule(r) => r.call(capability, params).await,
        }
    }
}

type CallGates = BTreeMap<String, Arc<tokio::sync::Mutex<()>>>;
type RuntimeCache = BTreeMap<String, (String, Arc<LoadedRuntime>)>;
type ArtworkGates = BTreeMap<lekis_types::TrackId, std::sync::Weak<tokio::sync::Mutex<()>>>;

/// 文件系统插件管理器。可以廉价克隆，共享路径、资料库和运行时缓存。
#[derive(Clone)]
pub struct PluginManager {
    root: PathBuf,
    data_root: PathBuf,
    library: Library,
    credentials: Arc<dyn crate::CredentialStore>,
    /// 宿主固定信任的发布者 Ed25519 公钥列表（Base64，32 字节）；仅命中这些公钥才报告 `signed_valid`。
    trusted_public_keys: Arc<std::sync::Mutex<Vec<String>>>,
    execution: Arc<tokio::sync::Mutex<()>>,
    runtimes: Arc<tokio::sync::Mutex<RuntimeCache>>,
    call_gates: Arc<tokio::sync::Mutex<CallGates>>,
    artwork_cache: PathBuf,
    artwork_downloads: Arc<tokio::sync::Semaphore>,
    artwork_gates: Arc<tokio::sync::Mutex<ArtworkGates>>,
    artwork_events: Option<crate::events::EventBus>,
    artwork_retry_after:
        Arc<tokio::sync::Mutex<BTreeMap<lekis_types::TrackId, std::time::Instant>>>,
    /// 复用的连接池客户端：拉取远端插件目录更新。
    http_client: Arc<std::sync::OnceLock<reqwest::Client>>,
    /// 复用的连接池客户端：封面下载（禁用自动重定向以逐跳检查插件权限）。
    artwork_client: Arc<std::sync::OnceLock<reqwest::Client>>,
    /// `host.openURL` 回调钩子（注入给所有 JS / WASM 运行时）。
    open_url_handler: Arc<std::sync::Mutex<Option<lekis_plugin_host::OpenUrlHandler>>>,
    /// 未绑定外部回调时收集到的已校验 `(plugin_id, url)` 队列。
    pending_open_urls: Arc<std::sync::Mutex<Vec<(String, String)>>>,
}

impl PluginManager {
    /// 用数据目录和资料库创建管理器（不会创建目录，扫描 / 安装时再创建）。
    pub fn new(data_dir: &Path, library: Library) -> Self {
        Self {
            root: data_dir.join("plugins"),
            data_root: data_dir.join("plugin-data"),
            library,
            credentials: Arc::new(crate::MemoryCredentialStore::default()),
            trusted_public_keys: Arc::new(std::sync::Mutex::new(Vec::new())),
            execution: Arc::new(tokio::sync::Mutex::new(())),
            runtimes: Arc::default(),
            call_gates: Arc::default(),
            artwork_cache: data_dir.join("cache"),
            artwork_downloads: Arc::new(tokio::sync::Semaphore::new(4)),
            artwork_gates: Arc::default(),
            artwork_events: None,
            artwork_retry_after: Arc::default(),
            http_client: Arc::new(std::sync::OnceLock::new()),
            artwork_client: Arc::new(std::sync::OnceLock::new()),
            open_url_handler: Arc::new(std::sync::Mutex::new(None)),
            pending_open_urls: Arc::new(std::sync::Mutex::new(Vec::new())),
        }
    }

    /// 绑定平台加密凭据存储（用于 `SettingType::Password` 插件密钥持久化）。
    pub fn with_credentials(mut self, credentials: Arc<dyn crate::CredentialStore>) -> Self {
        self.credentials = credentials;
        self
    }

    /// 配置宿主固定信任的发布者 Ed25519 公钥集合（Base64，32 字节）。
    pub fn with_trusted_public_keys(self, keys: Vec<String>) -> Self {
        self.set_trusted_public_keys(keys);
        self
    }

    /// 运行期更新宿主固定信任的发布者 Ed25519 公钥集合。
    pub fn set_trusted_public_keys(&self, keys: Vec<String>) {
        if let Ok(mut slot) = self.trusted_public_keys.lock() {
            *slot = keys
                .into_iter()
                .map(|k| k.trim().to_string())
                .filter(|k| !k.is_empty())
                .collect();
        }
    }

    fn trusted_public_keys_snapshot(&self) -> Vec<String> {
        self.trusted_public_keys
            .lock()
            .map(|slot| slot.clone())
            .unwrap_or_default()
    }

    async fn read_password_setting(&self, plugin_id: &str, key: &str) -> Result<Option<String>> {
        let storage_key = format!("{SETTING_PREFIX}{plugin_id}.{key}");
        if let Some(secret) = self.credentials.get(&storage_key) {
            return Ok(Some(secret));
        }
        // Backward-compatibility migration: move legacy plaintext SQLite `kv` secrets into CredentialStore.
        if let Some(legacy) = self.library.get_setting(&storage_key).await? {
            self.credentials.set(&storage_key, &legacy)?;
            let _ = self.library.delete_setting(&storage_key).await;
            return Ok(Some(legacy));
        }
        Ok(None)
    }

    /// 绑定 `host.openURL` 回调钩子（构建期）。
    pub fn with_open_url_handler(self, handler: lekis_plugin_host::OpenUrlHandler) -> Self {
        self.set_open_url_handler(Some(handler));
        self
    }

    /// 运行期更新或移除 `host.openURL` 回调钩子。
    pub fn set_open_url_handler(&self, handler: Option<lekis_plugin_host::OpenUrlHandler>) {
        if let Ok(mut slot) = self.open_url_handler.lock() {
            *slot = handler;
        }
    }

    /// 取出在未绑定外部回调期间收集到的 `(plugin_id, url)` 队列。
    pub fn take_pending_open_urls(&self) -> Vec<(String, String)> {
        self.pending_open_urls
            .lock()
            .map(|mut q| std::mem::take(&mut *q))
            .unwrap_or_default()
    }

    fn http_client(&self) -> Result<&reqwest::Client> {
        if let Some(client) = self.http_client.get() {
            return Ok(client);
        }
        let built = reqwest::Client::builder()
            .timeout(std::time::Duration::from_secs(20))
            .build()
            .map_err(|e| LekisError::internal(format!("创建 HTTP 客户端失败：{e}")))?;
        Ok(self.http_client.get_or_init(|| built))
    }

    pub(super) fn artwork_http_client(&self) -> Result<&reqwest::Client> {
        if let Some(client) = self.artwork_client.get() {
            return Ok(client);
        }
        let built = reqwest::Client::builder()
            .redirect(reqwest::redirect::Policy::none())
            .timeout(std::time::Duration::from_secs(8))
            .build()
            .map_err(|_| LekisError::internal("封面客户端初始化失败"))?;
        Ok(self.artwork_client.get_or_init(|| built))
    }

    /// Restore an interrupted replacement before exposing plugins at startup.
    pub(crate) fn recover_interrupted_installs(data_dir: &Path) -> Result<()> {
        let root = data_dir.join("plugins");
        if !root.is_dir() {
            return Ok(());
        }
        for entry in fs::read_dir(&root)? {
            let entry = entry?;
            let path = entry.path();
            let name = entry.file_name();
            let name = name.to_string_lossy();
            if !name.starts_with(STAGING_PREFIX) || !name.ends_with(".restore") {
                continue;
            }
            let original = fs::read_to_string(&path)?;
            let mut components = Path::new(&original).components();
            if !matches!(components.next(), Some(std::path::Component::Normal(_)))
                || components.next().is_some()
                || original.starts_with('.')
            {
                return Err(LekisError::invalid("插件恢复记录无效"));
            }
            let backup = path.with_extension("backup");
            if backup.is_dir() {
                let destination = root.join(original);
                if destination.exists() {
                    fs::remove_dir_all(&destination)?;
                }
                fs::rename(&backup, &destination)?;
            }
            fs::remove_file(path)?;
        }
        Ok(())
    }

    /// 插件目录。
    pub fn root(&self) -> &Path {
        &self.root
    }

    async fn call_gate(&self, plugin_id: &str) -> Arc<tokio::sync::Mutex<()>> {
        self.call_gates
            .lock()
            .await
            .entry(plugin_id.to_string())
            .or_default()
            .clone()
    }

    fn storage_path(&self, plugin_id: &str) -> PathBuf {
        self.data_root.join(plugin_id).join("storage.json")
    }

    fn read_storage(&self, plugin_id: &str) -> Result<BTreeMap<String, String>> {
        let path = self.storage_path(plugin_id);
        if !path.exists() {
            return Ok(BTreeMap::new());
        }
        // Bound the serialized representation as well as the runtime's storage quota.
        let mut bytes = Vec::new();
        fs::File::open(path)?
            .take(16 * 1024 * 1024 + 1)
            .read_to_end(&mut bytes)?;
        if bytes.len() > 16 * 1024 * 1024 {
            return Err(LekisError::invalid("插件私有存储文件超过 16 MiB"));
        }
        serde_json::from_slice(&bytes)
            .map_err(|_| LekisError::invalid("插件私有存储文件损坏，请先备份并检查 plugin-data"))
    }

    fn write_storage(&self, plugin_id: &str, values: &BTreeMap<String, String>) -> Result<()> {
        let path = self.storage_path(plugin_id);
        let directory = path
            .parent()
            .ok_or_else(|| LekisError::internal("插件存储路径无效"))?;
        fs::create_dir_all(directory)?;
        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            fs::set_permissions(directory, fs::Permissions::from_mode(0o700))?;
        }
        let bytes = serde_json::to_vec(values).map_err(|e| LekisError::internal(e.to_string()))?;
        if bytes.len() > 16 * 1024 * 1024 {
            return Err(LekisError::invalid("插件私有存储文件超过 16 MiB"));
        }
        let temporary = directory.join("storage.tmp");
        #[cfg(unix)]
        {
            use std::io::Write;
            use std::os::unix::fs::OpenOptionsExt;
            let mut file = fs::OpenOptions::new()
                .create(true)
                .truncate(true)
                .write(true)
                .mode(0o600)
                .open(&temporary)?;
            file.write_all(&bytes)?;
            file.sync_all()?;
        }
        #[cfg(not(unix))]
        {
            fs::write(&temporary, bytes)?;
        }
        fs::rename(temporary, path)?;
        Ok(())
    }

    /// Invoke an installed plugin using current settings and separately granted processes.
    pub async fn call(
        &self,
        plugin_id: &str,
        capability: Capability,
        params: Value,
    ) -> Result<Value> {
        // The owned task finishes state persistence even when a UI request is
        // cancelled. Uninstall waits on the same per-plugin gate.
        let manager = self.clone();
        let plugin_id = plugin_id.to_owned();
        tokio::spawn(async move { manager.call_inner(&plugin_id, capability, params).await })
            .await
            .map_err(|e| LekisError::internal(format!("插件调用任务异常：{e}")))?
    }

    async fn call_inner(
        &self,
        plugin_id: &str,
        capability: Capability,
        params: Value,
    ) -> Result<Value> {
        let gate = self.call_gate(plugin_id).await;
        let _call_guard = gate.lock().await;
        let (directory, manifest) = self.find_installed(plugin_id)?;
        let mut manifest = manifest.ok_or_else(|| LekisError::invalid("插件清单无效"))?;
        validate_entry(&directory, &manifest)?;
        if self
            .library
            .get_setting(&format!("{ENABLED_PREFIX}{plugin_id}"))
            .await?
            .as_deref()
            == Some("false")
        {
            return Err(LekisError::unsupported("插件已停用"));
        }
        let mut allowed = Vec::new();
        for program in &manifest.permissions.process {
            if self
                .library
                .get_setting(&format!("plugin.process.{plugin_id}.{program}"))
                .await?
                .as_deref()
                == Some("true")
            {
                allowed.push(program.clone());
            }
        }
        for spec in &mut manifest.settings {
            let raw_value = if spec.kind == SettingType::Password {
                self.read_password_setting(plugin_id, &spec.key).await?
            } else {
                self.library
                    .get_setting(&format!("{SETTING_PREFIX}{plugin_id}.{}", spec.key))
                    .await?
            };
            if let Some(value) = raw_value {
                spec.default = Some(
                    serde_json::from_str(&value)
                        .map_err(|e| LekisError::invalid(format!("插件设置无效：{e}")))?,
                );
            }
        }
        let native_granted = self.native_android_allowed(plugin_id).await?;
        let permissions = Permissions::new(&manifest.permissions, &allowed);
        let entry_bytes = match manifest.runtime {
            RuntimeKind::Rule => {
                if let Some(inline_rule) = &manifest.rule {
                    serde_json::to_vec(inline_rule)
                        .map_err(|e| LekisError::invalid(format!("规则序列化失败：{e}")))?
                } else {
                    let entry = manifest.entry.as_deref().ok_or_else(|| {
                        LekisError::unsupported("规则插件缺少 rule 定义与入口文件")
                    })?;
                    fs::read(directory.join(entry))?
                }
            }
            RuntimeKind::Js | RuntimeKind::Wasm => {
                let entry = manifest
                    .entry
                    .as_deref()
                    .ok_or_else(|| LekisError::unsupported("插件没有入口"))?;
                fs::read(directory.join(entry))?
            }
            RuntimeKind::None => {
                return Err(LekisError::unsupported("主题/静态插件不支持执行代码"));
            }
        };
        // Keep host.storage between calls. Rebuild on code/settings/grant changes.
        let code_hash = hex::encode(ring::digest::digest(&ring::digest::SHA256, &entry_bytes));
        let signature = serde_json::to_string(&(&manifest, &code_hash, &allowed, native_granted))
            .map_err(|e| LekisError::internal(e.to_string()))?;
        let runtime = {
            let mut cache = self.runtimes.lock().await;
            if let Some((_, runtime)) = cache.get(plugin_id).filter(|(old, _)| old == &signature) {
                runtime.clone()
            } else {
                let native_root = directory.clone();
                let runtime = Arc::new(
                    tokio::task::spawn_blocking(move || match manifest.runtime {
                        RuntimeKind::Js => {
                            let source = String::from_utf8(entry_bytes).map_err(|e| {
                                LekisError::invalid(format!("JS 插件入口不是有效 UTF-8：{e}"))
                            })?;
                            let mut runtime = JsRuntime::load_with_native(
                                manifest,
                                permissions,
                                &source,
                                native_root,
                                native_granted,
                            )?;
                            runtime.set_call_timeout(std::time::Duration::from_secs(60));
                            Ok::<_, LekisError>(LoadedRuntime::Js(runtime))
                        }
                        RuntimeKind::Wasm => {
                            let mut runtime =
                                WasmRuntime::load(manifest, permissions, &entry_bytes)?;
                            runtime.set_call_timeout(std::time::Duration::from_secs(60));
                            Ok::<_, LekisError>(LoadedRuntime::Wasm(runtime))
                        }
                        RuntimeKind::Rule => {
                            let rule_val: Value = serde_json::from_slice(&entry_bytes)
                                .map_err(|e| LekisError::invalid(format!("规则 JSON 无效：{e}")))?;
                            let spec = RuleSpec::parse(&rule_val)?;
                            let mut runtime = RuleRuntime::load(manifest, permissions, spec)?;
                            runtime.set_call_timeout(std::time::Duration::from_secs(60));
                            Ok::<_, LekisError>(LoadedRuntime::Rule(runtime))
                        }
                        RuntimeKind::None => {
                            Err(LekisError::unsupported("主题/静态插件不支持执行代码"))
                        }
                    })
                    .await
                    .map_err(|e| LekisError::internal(e.to_string()))??,
                );
                runtime.restore_storage(self.read_storage(plugin_id)?)?;
                cache.insert(plugin_id.to_string(), (signature, runtime.clone()));
                runtime
            }
        };
        let locale = if lekis_types::i18n::is_english() {
            "en"
        } else {
            "zh-CN"
        };
        let translations = directory.join("locales").join(format!("{locale}.json"));
        let translations: BTreeMap<String, String> = if translations.is_file() {
            serde_json::from_slice(&fs::read(translations)?)
                .map_err(|_| LekisError::invalid("插件语言文件无效"))?
        } else {
            BTreeMap::new()
        };
        runtime.set_translations(translations)?;
        let open_url_handler = self
            .open_url_handler
            .lock()
            .ok()
            .and_then(|slot| slot.clone());
        runtime.set_open_url_handler(open_url_handler);
        let result = runtime.call(capability, params).await;
        let queued_urls = runtime.take_pending_open_urls();
        if !queued_urls.is_empty() {
            if let Ok(mut pending) = self.pending_open_urls.lock() {
                for url in queued_urls {
                    if pending.len() >= 32 {
                        pending.remove(0);
                    }
                    pending.push((plugin_id.to_string(), url));
                }
            }
        }
        // Only write + fsync storage.json when host.storage.{set,delete} actually mutated data.
        // State updates made before a structured error (e.g. visitor identity) still survive.
        if let Some((revision, snapshot)) = runtime.storage_snapshot_if_dirty()? {
            self.write_storage(plugin_id, &snapshot)?;
            runtime.mark_storage_flushed(revision)?;
        }
        result
    }

    /// Search one source plugin and persist stable references for playback, favorites and playlists.
    pub async fn search(
        &self,
        plugin_id: &str,
        query: &str,
        limit: u32,
    ) -> Result<lekis_types::SearchResults> {
        if query.trim().is_empty() || limit == 0 {
            return Ok(lekis_types::SearchResults::default());
        }
        let (_, manifest) = self.find_installed(plugin_id)?;
        let manifest = manifest.ok_or_else(|| LekisError::invalid("插件清单无效"))?;
        if !manifest
            .kinds
            .contains(&lekis_plugin_host::PluginKind::Source)
        {
            return Err(LekisError::unsupported("插件不是音源"));
        }
        let limit = limit.min(100);
        let items = self.search_items(plugin_id, query, limit).await?;
        Ok(lekis_types::SearchResults {
            tracks: self.import_tracks(plugin_id, manifest.name, items).await?,
            ..Default::default()
        })
    }

    async fn search_items(
        &self,
        plugin_id: &str,
        query: &str,
        limit: u32,
    ) -> Result<Vec<SourceTrack>> {
        let result = self
            .call(
                plugin_id,
                Capability::Search,
                serde_json::json!({"query":query.trim(), "type":"track", "limit":limit}),
            )
            .await?;
        let page: TrackPage = serde_json::from_value(result)
            .map_err(|e| LekisError::invalid(format!("插件搜索结果无效：{e}")))?;
        Ok(page.items.into_iter().take(limit as usize).collect())
    }

    /// 打开某首源曲目的官方视频页。插件只返回页面地址，宿主不解析视频流。
    pub async fn video(&self, plugin_id: &str, external_id: &str) -> Result<VideoTarget> {
        if external_id.trim().is_empty() {
            return Err(LekisError::invalid("视频曲目 ID 为空"));
        }
        let (_, manifest) = self.find_installed(plugin_id)?;
        let manifest = manifest.ok_or_else(|| LekisError::invalid("插件清单无效"))?;
        if !manifest
            .kinds
            .contains(&lekis_plugin_host::PluginKind::Video)
        {
            return Err(LekisError::unsupported("插件不提供视频"));
        }
        let result = self
            .call(
                plugin_id,
                Capability::Video,
                serde_json::json!({"id": external_id}),
            )
            .await?;
        parse_video_target(result, &manifest)
    }

    /// Ask an optional video-provider plugin to map another source's track to
    /// an official page. Used as a compatibility bridge for sources that do not
    /// export `video` themselves.
    pub async fn resolve_video(
        &self,
        resolver_id: &str,
        source_plugin_id: &str,
        external_id: &str,
        title: Option<&str>,
        artists: &[String],
    ) -> Result<VideoTarget> {
        if external_id.trim().is_empty() {
            return Err(LekisError::invalid("视频曲目 ID 为空"));
        }
        let (_, manifest) = self.find_installed(resolver_id)?;
        let manifest = manifest.ok_or_else(|| LekisError::invalid("插件清单无效"))?;
        if !manifest
            .kinds
            .contains(&lekis_plugin_host::PluginKind::Video)
        {
            return Err(LekisError::unsupported("插件不是视频提供方"));
        }
        let result = self
            .call(
                resolver_id,
                Capability::Video,
                serde_json::json!({
                    "sourcePluginId": source_plugin_id,
                    "externalId": external_id,
                    "title": title,
                    "artists": artists,
                }),
            )
            .await?;
        parse_video_target(result, &manifest)
    }

    pub(crate) async fn alternate_candidates(
        &self,
        plugin_id: &str,
        query: &str,
        original_ids: &[String],
    ) -> Result<Vec<crate::alternate_source::AlternateSource>> {
        let mut results = Vec::new();
        let mut seen = std::collections::HashSet::new();
        for track in self.search_items(plugin_id, query, 6).await? {
            if track.id.trim().is_empty()
                || track.title.trim().is_empty()
                || original_ids.contains(&track.id)
                || !seen.insert(track.id.clone())
            {
                continue;
            }
            if self.stream(plugin_id, &track.id).await.is_ok() {
                results.push(crate::alternate_source::AlternateSource {
                    plugin_id: plugin_id.to_owned(),
                    external_id: track.id,
                    title: track.title,
                    artist: track.artists.join(", "),
                    duration_ms: track.duration_ms,
                });
            }
            if results.len() == 3 {
                break;
            }
        }
        Ok(results)
    }

    async fn import_tracks(
        &self,
        plugin_id: &str,
        name: String,
        items: Vec<SourceTrack>,
    ) -> Result<Vec<lekis_types::TrackRow>> {
        let mut seen = std::collections::BTreeSet::new();
        let mut tracks = Vec::new();
        let mut artwork = BTreeMap::new();
        for track in items.into_iter().take(100) {
            if track.id.trim().is_empty()
                || track.title.trim().is_empty()
                || track.duration_ms > i64::MAX as u64
            {
                return Err(LekisError::invalid("插件返回了无效曲目"));
            }
            if seen.insert(track.id.clone()) {
                if let Some(url) = track.artwork_url {
                    artwork.insert(track.id.clone(), url);
                }
                tracks.push(lekis_library::RemoteTrackRow {
                    external_album_id: None,
                    album_artists: vec![],
                    disc_no: None,
                    track_no: None,
                    external_id: track.id,
                    title: track.title,
                    artists: track.artists,
                    album: track.album,
                    duration_ms: track.duration_ms,
                    mbid_recording: None,
                    quality_score: 100,
                });
            }
        }
        let _guard = self.execution.lock().await;
        let sources = self.library.list_sources().await?;
        let existing = sources
            .iter()
            .find(|s| s.kind == lekis_types::SourceKind::Plugin && s.root_path == plugin_id);
        let source_id = if let Some(source) = existing {
            if !source.enabled {
                return Err(LekisError::unsupported("插件音源已停用"));
            }
            source
                .id
                .ok_or_else(|| LekisError::internal("插件音源缺少 ID"))?
        } else {
            self.library
                .add_source(lekis_types::SourceConfig {
                    id: None,
                    kind: lekis_types::SourceKind::Plugin,
                    name,
                    addresses: Vec::new(),
                    root_path: plugin_id.to_string(),
                    credential_ref: None,
                    options: BTreeMap::new(),
                    enabled: true,
                })
                .await?
        };
        let external_ids: Vec<_> = tracks.iter().map(|t| t.external_id.clone()).collect();
        let rows = self.library.append_plugin_tracks(source_id, tracks).await?;
        for (row, external_id) in rows.iter().zip(external_ids.iter()) {
            if let Some(url) = artwork.get(external_id) {
                // Invalid/missing covers never hide otherwise playable songs.
                let _ = self
                    .remember_artwork(plugin_id, row.id, external_id, url)
                    .await;
            }
        }
        Ok(rows)
    }

    /// Browse a source's public home, collections or custom pages without remote mutations.
    pub async fn browse(
        &self,
        plugin_id: &str,
        path: &str,
        cursor: Option<&str>,
    ) -> Result<PluginBrowsePage> {
        let (_, manifest) = self.find_installed(plugin_id)?;
        let manifest = manifest.ok_or_else(|| LekisError::invalid("插件清单无效"))?;
        if !manifest
            .kinds
            .contains(&lekis_plugin_host::PluginKind::Source)
        {
            return Err(LekisError::unsupported("插件不是音源"));
        }
        let result = self
            .call(
                plugin_id,
                Capability::Browse,
                serde_json::json!({"path":path,"cursor":cursor,"limit":100}),
            )
            .await?;
        let entries = result
            .get("items")
            .and_then(Value::as_array)
            .ok_or_else(|| LekisError::invalid("插件浏览结果必须包含 items 数组"))?;
        let mut page = PluginBrowsePage {
            next: result
                .get("next")
                .and_then(Value::as_str)
                .map(str::to_owned),
            ..Default::default()
        };
        let mut tracks = Vec::new();
        for entry in entries.iter().take(500) {
            let kind = entry.get("kind").and_then(Value::as_str).unwrap_or("track");
            if kind == "track" {
                let mut track: SourceTrack = serde_json::from_value(entry.clone())
                    .map_err(|e| LekisError::invalid(format!("插件曲目无效：{e}")))?;
                if track.artists.is_empty() {
                    if let Some(subtitle) = entry.get("subtitle").and_then(Value::as_str) {
                        track.artists.push(subtitle.to_string());
                    }
                }
                tracks.push(track);
            } else if matches!(kind, "folder" | "album" | "playlist" | "artist" | "chart") {
                let id = entry
                    .get("id")
                    .and_then(Value::as_str)
                    .filter(|id| !id.is_empty())
                    .ok_or_else(|| LekisError::invalid("插件文件夹缺少 ID"))?;
                page.folders.push(PluginFolder {
                    id: id.to_string(),
                    title: entry
                        .get("title")
                        .and_then(Value::as_str)
                        .unwrap_or(id)
                        .to_string(),
                    subtitle: entry
                        .get("subtitle")
                        .and_then(Value::as_str)
                        .map(str::to_owned),
                });
            }
        }
        // Import in bounded chunks while preserving the provider's ordering.
        for chunk in tracks.chunks(100) {
            page.tracks.extend(
                self.import_tracks(plugin_id, manifest.name.clone(), chunk.to_vec())
                    .await?,
            );
        }
        Ok(page)
    }

    /// 读取用户配置的插件流媒体音质偏好（`lossless` / `high` / `normal` / `low`）。
    ///
    /// 优先读 `plugin.stream_quality`，未设置时回落到 `network.mobile_stream_quality`
    /// （`original`/`lossless` → `lossless`，`320` → `high`，`192` → `normal`，`128` → `low`），
    /// 否则默认 `high`。
    pub async fn preferred_stream_quality(&self) -> &'static str {
        if let Ok(Some(explicit)) = self
            .library
            .get_setting(PLUGIN_STREAM_QUALITY_SETTING)
            .await
        {
            if let Some(normalized) = normalize_plugin_quality(&explicit) {
                return normalized;
            }
        }
        if let Ok(Some(mobile)) = self
            .library
            .get_setting(crate::settings::MOBILE_STREAM_QUALITY)
            .await
        {
            if let Some(normalized) = normalize_plugin_quality(&mobile) {
                return normalized;
            }
        }
        "high"
    }

    /// Resolve just before playback: signed URLs are never stored in the library.
    pub async fn stream(&self, plugin_id: &str, id: &str) -> Result<PluginStream> {
        let quality = self.preferred_stream_quality().await;
        self.stream_with_quality(plugin_id, id, quality).await
    }

    /// 使用显式音质偏好解析插件播放地址（`lossless` / `high` / `normal` / `low`）。
    pub async fn stream_with_quality(
        &self,
        plugin_id: &str,
        id: &str,
        quality: &str,
    ) -> Result<PluginStream> {
        let quality = normalize_plugin_quality(quality).unwrap_or("high");
        let result = self
            .call(
                plugin_id,
                Capability::Stream,
                serde_json::json!({"id": id, "quality": quality}),
            )
            .await?;
        let (_, manifest) = self.find_installed(plugin_id)?;
        let manifest = manifest.ok_or_else(|| LekisError::invalid("插件清单无效"))?;
        validate_stream_result(result, &manifest)
    }

    /// 列出已安装插件。清单损坏的目录也会返回，错误放在 `error` 里，不会让整次扫描失败。
    pub async fn list(&self) -> Result<Vec<PluginInfo>> {
        fs::create_dir_all(&self.root)?;
        let enabled = rows_to_map(self.library.settings_with_prefix(ENABLED_PREFIX).await?);
        let values = rows_to_map(self.library.settings_with_prefix(SETTING_PREFIX).await?);

        let mut plugins = Vec::new();
        for entry in fs::read_dir(&self.root)? {
            let entry = entry?;
            let path = entry.path();
            if !path.is_dir() {
                continue;
            }
            let directory = entry.file_name().to_string_lossy().to_string();
            if directory.starts_with('.') || !path.join("plugin.json").is_file() {
                continue;
            }
            let mut info = self.read_info(&path, &directory, &enabled, &values);
            info.native_android_granted = self
                .library
                .get_setting(&format!("plugin.native.{}.android", info.id))
                .await?
                .as_deref()
                == Some("true");
            plugins.push(info);
        }
        plugins.sort_by(|a, b| {
            a.name
                .to_lowercase()
                .cmp(&b.name.to_lowercase())
                .then_with(|| a.id.cmp(&b.id))
        });
        Ok(plugins)
    }

    /// 从本地文件夹或 `.zip` 安装或更新插件，保留同 ID 的用户数据。
    pub async fn install(&self, source: &Path) -> Result<PluginInfo> {
        if !source.exists() {
            return Err(LekisError::not_found(format!(
                "plugin source does not exist: {}",
                source.display()
            )));
        }
        fs::create_dir_all(&self.root)?;
        let stamp = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map(|d| d.as_nanos())
            .unwrap_or(0);
        let staging = self
            .root
            .join(format!("{STAGING_PREFIX}{}-{stamp}", std::process::id()));
        let _ = fs::remove_dir_all(&staging);
        fs::create_dir_all(&staging)?;

        let manager = self.clone();
        let source = source.to_owned();
        let task_staging = staging.clone();
        let result = tokio::spawn(async move {
            let result = manager.install_staged(&source, &task_staging).await;
            if task_staging.exists() {
                let _ = fs::remove_dir_all(&task_staging);
            }
            result
        })
        .await
        .map_err(|e| LekisError::internal(format!("插件安装任务异常：{e}")))?;
        // 成功时 staging 已经被 rename 成最终目录；失败时清掉临时目录。
        if staging.exists() {
            let _ = fs::remove_dir_all(&staging);
        }
        result
    }

    /// 启用 / 停用一个插件。状态存在资料库的 kv 表里（`plugin.enabled.<id>`）。
    pub async fn set_enabled(&self, plugin_id: &str, enabled: bool) -> Result<()> {
        let (_, manifest) = self.find_installed(plugin_id)?;
        let Some(manifest) = manifest else {
            return Err(LekisError::invalid(format!(
                "插件 {plugin_id} 的清单无效，不能切换启用状态"
            )));
        };
        let value = if enabled { "true" } else { "false" };
        self.library
            .set_setting(&format!("{ENABLED_PREFIX}{}", manifest.id), value)
            .await
    }

    /// Read the separate Android code grant; only literal "true" authorizes it.
    pub async fn native_android_allowed(&self, plugin_id: &str) -> Result<bool> {
        Ok(self
            .library
            .get_setting(&format!("plugin.native.{plugin_id}.android"))
            .await?
            .as_deref()
            == Some("true"))
    }

    /// Grant application-privileged code separately; revocation waits for active work.
    pub async fn set_native_android_allowed(&self, plugin_id: &str, allowed: bool) -> Result<()> {
        let gate = self.call_gate(plugin_id).await;
        let _guard = gate.lock().await;
        let (_, manifest) = self.find_installed(plugin_id)?;
        let manifest = manifest.ok_or_else(|| LekisError::invalid("插件清单无效"))?;
        if manifest
            .native
            .as_ref()
            .and_then(|native| native.android.as_ref())
            .is_none()
        {
            return Err(LekisError::invalid("插件未声明 Android 原生扩展"));
        }
        self.library
            .set_setting(
                &format!("plugin.native.{plugin_id}.android"),
                if allowed { "true" } else { "false" },
            )
            .await?;
        self.runtimes.lock().await.remove(plugin_id);
        Ok(())
    }

    /// 移除插件目录、插件数据目录和相关的设置项。
    pub async fn remove(&self, plugin_id: &str) -> Result<()> {
        // Once uninstall starts, finish revocation and cleanup even if the UI
        // drops its request. Reinstallation waits on this same per-plugin gate.
        let manager = self.clone();
        let plugin_id = plugin_id.to_owned();
        tokio::spawn(async move { manager.remove_inner(&plugin_id).await })
            .await
            .map_err(|e| LekisError::internal(format!("插件移除任务异常：{e}")))?
    }

    async fn remove_inner(&self, plugin_id: &str) -> Result<()> {
        let gate = self.call_gate(plugin_id).await;
        let _call_guard = gate.lock().await;
        let (directory, manifest) = self.find_installed(plugin_id)?;
        let directory_name = directory
            .file_name()
            .map(|name| name.to_string_lossy().to_string())
            .ok_or_else(|| LekisError::internal("插件目录没有名字"))?;
        let id = manifest
            .as_ref()
            .map(|m| m.id.clone())
            .unwrap_or_else(|| directory_name.clone());

        self.runtimes.lock().await.remove(plugin_id);
        // Revoke privileges before deleting the installation, including when a
        // subsequent filesystem/data cleanup fails and the user reinstalls it.
        self.reset_host_grants(&id).await?;
        fs::remove_dir_all(&directory)?;
        for name in [&id, &directory_name] {
            let data = self.data_root.join(name);
            if data.exists() {
                fs::remove_dir_all(&data)?;
            }
        }

        let keys = self
            .library
            .settings_with_prefix(&format!("{SETTING_PREFIX}{id}."))
            .await?;
        for (key, _) in keys {
            self.library.delete_setting(&key).await?;
        }
        if let Some(manifest) = &manifest {
            for spec in &manifest.settings {
                if spec.kind == SettingType::Password {
                    let _ = self
                        .credentials
                        .delete(&format!("{SETTING_PREFIX}{id}.{}", spec.key));
                }
            }
        }
        self.library
            .delete_setting(&format!("{ENABLED_PREFIX}{id}"))
            .await?;
        if id != directory_name {
            self.library
                .delete_setting(&format!("{ENABLED_PREFIX}{directory_name}"))
                .await?;
        }
        Ok(())
    }

    async fn reset_host_grants(&self, plugin_id: &str) -> Result<()> {
        let native_key = format!("plugin.native.{plugin_id}.android");
        let process_prefix = format!("plugin.process.{plugin_id}.");
        self.library
            .write(move |connection| {
                // One statement revokes both grants atomically. Use a literal
                // prefix rather than LIKE so plugin IDs cannot act as patterns.
                connection
                    .execute(
                        "DELETE FROM kv WHERE key = ?1 OR substr(key, 1, length(?2)) = ?2",
                        [&native_key, &process_prefix],
                    )
                    .db()?;
                Ok(())
            })
            .await
    }

    /// 读一个插件的全部设置项（含当前值）。密码项不返回值。
    pub async fn settings(&self, plugin_id: &str) -> Result<Vec<PluginSettingView>> {
        let (_, manifest) = self.find_installed(plugin_id)?;
        let Some(manifest) = manifest else {
            return Err(LekisError::invalid(format!(
                "插件 {plugin_id} 的清单无效，无法读取设置"
            )));
        };
        let values = self
            .library
            .settings_with_prefix(&format!("{SETTING_PREFIX}{}.", manifest.id))
            .await?;
        let values = rows_to_map(values);
        let mut out = Vec::with_capacity(manifest.settings.len());
        for spec in &manifest.settings {
            let has_secret = if spec.kind == SettingType::Password {
                self.read_password_setting(&manifest.id, &spec.key)
                    .await?
                    .is_some()
            } else {
                false
            };
            out.push(setting_view(
                &manifest.id,
                spec,
                &values,
                if spec.kind == SettingType::Password {
                    Some(has_secret)
                } else {
                    None
                },
            ));
        }
        Ok(out)
    }

    /// 写一个设置项。值的格式按清单里的类型校验（布尔 / 下拉选项）；密码项写入加密凭据存储。
    pub async fn set_setting(&self, plugin_id: &str, key: &str, value: &str) -> Result<()> {
        let (_, manifest) = self.find_installed(plugin_id)?;
        let Some(manifest) = manifest else {
            return Err(LekisError::invalid(format!(
                "插件 {plugin_id} 的清单无效，无法保存设置"
            )));
        };
        let Some(spec) = manifest.settings.iter().find(|s| s.key == key) else {
            return Err(LekisError::not_found(format!(
                "插件 {} 没有设置项 {key}",
                manifest.id
            )));
        };
        let encoded = encode_setting_value(spec, value)?;
        let storage_key = format!("{SETTING_PREFIX}{}.{key}", manifest.id);
        if spec.kind == SettingType::Password {
            self.credentials.set(&storage_key, &encoded)?;
            // Ensure no plaintext copy remains in SQLite kv.
            let _ = self.library.delete_setting(&storage_key).await;
            Ok(())
        } else {
            self.library.set_setting(&storage_key, &encoded).await
        }
    }

    async fn install_staged(&self, source: &Path, staging: &Path) -> Result<PluginInfo> {
        if source.is_dir() {
            // 用户如果选了插件目录的父目录（甚至数据目录），直接拒绝，避免把临时目录也递归复制进去。
            let source = source.canonicalize()?;
            let target = staging.canonicalize()?;
            if target.starts_with(&source) {
                return Err(LekisError::invalid(
                    "不能从包含插件临时目录的文件夹安装插件",
                ));
            }
            copy_tree(&source, staging)?;
        } else if is_zip(source) {
            extract_zip(source, staging)?;
        } else if is_json(source) {
            let raw = fs::read_to_string(source)?;
            let mut bundle = lekis_plugin_host::decode_rule_import_bundle(&raw)?;
            if bundle.len() != 1 {
                return Err(LekisError::invalid(
                    "单文件安装仅支持一条规则，多条规则包请使用「导入规则」",
                ));
            }
            let (_, canonical_json) = bundle.remove(0);
            fs::write(staging.join("plugin.json"), canonical_json)?;
        } else {
            return Err(LekisError::invalid(
                "插件来源必须是文件夹、.zip 或 .json 规则文件",
            ));
        }

        let plugin_root = locate_plugin_root(staging)?;
        let manifest = read_manifest(&plugin_root)?;
        validate_entry(&plugin_root, &manifest)?;

        let gate = self.call_gate(&manifest.id).await;
        let _guard = gate.lock().await;
        let previous = match self.find_installed(&manifest.id) {
            Ok(installed) => Some(installed),
            Err(error) if error.code == ErrorCode::NotFound => None,
            Err(error) => return Err(error),
        };
        let final_dir = previous
            .as_ref()
            .map(|(path, _)| path.clone())
            .unwrap_or_else(|| self.root.join(&manifest.id));
        if previous.is_none() && final_dir.exists() {
            return Err(LekisError::invalid("插件目标目录已存在"));
        }
        // A backup sits beside hidden staging, on the same filesystem. Calls
        // hold this same gate, so no invocation can observe a partial package.
        let backup = staging.with_extension("backup");
        let journal = staging.with_extension("restore");
        if previous.is_some() {
            let name = final_dir
                .file_name()
                .and_then(|n| n.to_str())
                .ok_or_else(|| LekisError::invalid("插件目录名无法用于恢复"))?;
            fs::write(&journal, name)?;
        }
        let retain_native = previous.as_ref().is_some_and(|(path, old)| {
            old.as_ref() == Some(&manifest)
                && manifest.entry.as_ref().is_none_or(|entry| {
                    fs::read(path.join(entry)).ok() == fs::read(plugin_root.join(entry)).ok()
                })
                && manifest
                    .native
                    .as_ref()
                    .and_then(|n| n.android.as_ref())
                    .is_none_or(|n| {
                        fs::read(path.join(&n.entry)).ok()
                            == fs::read(plugin_root.join(&n.entry)).ok()
                    })
        });
        let retained_processes: Vec<String> = previous
            .as_ref()
            .and_then(|(_, old)| old.as_ref())
            .map(|old| {
                manifest
                    .permissions
                    .process
                    .iter()
                    .filter(|p| old.permissions.process.contains(p))
                    .cloned()
                    .collect()
            })
            .unwrap_or_default();
        if previous.is_some() {
            fs::rename(&final_dir, &backup)?;
        }
        if let Err(error) = fs::rename(&plugin_root, &final_dir) {
            if previous.is_some() {
                fs::rename(&backup, &final_dir)?;
            }
            return Err(error.into());
        }
        let id = manifest.id.clone();
        let grant_result = self
            .library
            .write(move |connection| {
                let tx = connection.transaction().db()?;
                if !retain_native {
                    tx.execute(
                        "DELETE FROM kv WHERE key = ?1",
                        [format!("plugin.native.{id}.android")],
                    )
                    .db()?;
                }
                let prefix = format!("plugin.process.{id}.");
                let keep: Vec<String> = retained_processes
                    .iter()
                    .map(|p| format!("{prefix}{p}"))
                    .collect();
                let keys = {
                    let mut query = tx
                        .prepare("SELECT key FROM kv WHERE substr(key, 1, length(?1)) = ?1")
                        .db()?;
                    let rows = query
                        .query_map([&prefix], |row| row.get::<_, String>(0))
                        .db()?;
                    rows.collect::<std::result::Result<Vec<_>, _>>().db()?
                };
                for key in keys {
                    if !keep.contains(&key) {
                        tx.execute("DELETE FROM kv WHERE key = ?1", [&key]).db()?;
                    }
                }
                tx.commit().db()?;
                Ok(())
            })
            .await;
        if let Err(error) = grant_result {
            fs::remove_dir_all(&final_dir)?;
            if previous.is_some() {
                fs::rename(&backup, &final_dir)?;
            }
            return Err(error);
        }
        self.runtimes.lock().await.remove(&manifest.id);
        if backup.exists() {
            fs::remove_dir_all(&backup)?;
        }
        if journal.exists() {
            fs::remove_file(&journal)?;
        }
        let raw_json = fs::read_to_string(final_dir.join("plugin.json")).ok();
        let trusted_keys = self.trusted_public_keys_snapshot();
        Ok(info_from_manifest(
            &final_dir,
            &manifest,
            raw_json.as_deref(),
            &manifest.id,
            &BTreeMap::new(),
            &BTreeMap::new(),
            &*self.credentials,
            &trusted_keys,
        ))
    }

    /// 找到插件目录。清单损坏时 `manifest` 为 `None`，仍可按目录名删除。
    fn find_installed(&self, plugin_id: &str) -> Result<(PathBuf, Option<PluginManifest>)> {
        if !self.root.is_dir() {
            return Err(not_installed(plugin_id));
        }
        for entry in fs::read_dir(&self.root)? {
            let entry = entry?;
            let path = entry.path();
            if !path.is_dir() {
                continue;
            }
            let directory = entry.file_name().to_string_lossy().to_string();
            if directory.starts_with('.') {
                continue;
            }
            let manifest = read_manifest(&path).ok();
            match &manifest {
                Some(manifest) if manifest.id == plugin_id => {
                    return Ok((path, Some(manifest.clone())));
                }
                None if directory == plugin_id => return Ok((path, None)),
                _ => {}
            }
        }
        Err(not_installed(plugin_id))
    }

    fn read_info(
        &self,
        path: &Path,
        directory: &str,
        enabled: &BTreeMap<String, String>,
        values: &BTreeMap<String, String>,
    ) -> PluginInfo {
        let trusted_keys = self.trusted_public_keys_snapshot();
        match read_manifest_with_raw(path) {
            Ok((manifest, raw)) => info_from_manifest(
                path,
                &manifest,
                Some(&raw),
                directory,
                enabled,
                values,
                &*self.credentials,
                &trusted_keys,
            ),
            Err(error) => PluginInfo {
                id: directory.to_string(),
                name: directory.to_string(),
                version: String::new(),
                api_version: String::new(),
                runtime: String::new(),
                compatibility: None,
                kinds: Vec::new(),
                entry: None,
                enabled: false,
                native_android_granted: false,
                error: Some(error.message),
                directory: directory.to_string(),
                author: None,
                homepage: None,
                permissions: PluginPermissions::default(),
                settings: Vec::new(),
                signature_status: "unsigned".to_string(),
                has_public_key: false,
            },
        }
    }

    /// 使用调用方指定的受信 Ed25519 公钥（base64，32 字节）校验已安装插件的 `plugin.json` 签名及入口文件完整性。
    pub fn verify_manifest_signature(
        &self,
        plugin_id: &str,
        trusted_public_key_b64: &str,
    ) -> Result<bool> {
        let (dir, manifest) = self.find_installed(plugin_id)?;
        let manifest = manifest.ok_or_else(|| LekisError::invalid("插件清单损坏"))?;
        if manifest
            .signature
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .is_none()
        {
            return Ok(false);
        }
        let raw = fs::read_to_string(dir.join("plugin.json"))?;
        match lekis_plugin_host::verify_package_signature(
            &dir,
            &raw,
            &manifest,
            trusted_public_key_b64,
        ) {
            Ok(()) => Ok(true),
            Err(err) if err.code == ErrorCode::PermissionDenied => Ok(false),
            Err(err) => Err(err),
        }
    }

    /// 拉取远端插件目录 JSON（HTTPS），使用 SemVer 规则比对已安装插件并返回可用更新。
    pub async fn check_updates(
        &self,
        catalog_url: &str,
    ) -> Result<Vec<lekis_plugin_host::PluginUpdateInfo>> {
        let parsed = url::Url::parse(catalog_url.trim())
            .map_err(|e| LekisError::invalid(format!("插件目录地址无效：{e}")))?;
        if !matches!(parsed.scheme(), "https" | "http") {
            return Err(LekisError::invalid("插件目录地址仅支持 http / https"));
        }
        let client = self.http_client()?;
        let resp =
            client.get(parsed.clone()).send().await.map_err(|e| {
                LekisError::new(ErrorCode::Network, format!("获取插件目录失败：{e}"))
            })?;
        if !resp.status().is_success() {
            return Err(LekisError::new(
                ErrorCode::Network,
                format!("插件目录返回 HTTP {}", resp.status().as_u16()),
            ));
        }
        let bytes = resp
            .bytes()
            .await
            .map_err(|e| LekisError::new(ErrorCode::Network, format!("读取插件目录失败：{e}")))?;
        if bytes.len() > 2 * 1024 * 1024 {
            return Err(LekisError::invalid("插件目录文件超过 2 MiB 上限"));
        }
        let entries = parse_catalog_entries(&bytes, &parsed)?;
        let installed: Vec<(String, String)> = self
            .list()
            .await?
            .into_iter()
            .filter(|p| p.error.is_none() && !p.version.is_empty())
            .map(|p| (p.id, p.version))
            .collect();
        Ok(lekis_plugin_host::find_available_updates(
            &installed, &entries,
        ))
    }
}

/// 兼容 `{ "plugins": [...] }`（字段 `package` / `downloadUrl`）与顶层 `[...]` 目录格式。
fn parse_catalog_entries(
    raw: &[u8],
    base_url: &url::Url,
) -> Result<Vec<lekis_plugin_host::CatalogPluginEntry>> {
    let doc: Value = serde_json::from_slice(raw)
        .map_err(|e| LekisError::invalid(format!("插件目录 JSON 无效：{e}")))?;
    let items = if let Some(arr) = doc.as_array() {
        arr
    } else if let Some(arr) = doc.get("plugins").and_then(Value::as_array) {
        arr
    } else {
        return Err(LekisError::invalid("插件目录缺少 plugins 数组"));
    };
    let mut out = Vec::with_capacity(items.len());
    for item in items {
        let Some(obj) = item.as_object() else {
            continue;
        };
        let Some(id) = obj.get("id").and_then(Value::as_str).map(str::trim) else {
            continue;
        };
        let Some(version) = obj.get("version").and_then(Value::as_str).map(str::trim) else {
            continue;
        };
        let raw_url = obj
            .get("downloadUrl")
            .or_else(|| obj.get("download_url"))
            .or_else(|| obj.get("package"))
            .or_else(|| obj.get("ruleUrl"))
            .or_else(|| obj.get("rule"))
            .and_then(Value::as_str)
            .map(str::trim)
            .unwrap_or("");
        if id.is_empty() || version.is_empty() || raw_url.is_empty() {
            continue;
        }
        let download_url = base_url
            .join(raw_url)
            .map(|u| u.to_string())
            .unwrap_or_else(|_| raw_url.to_string());
        out.push(lekis_plugin_host::CatalogPluginEntry {
            id: id.to_string(),
            version: version.to_string(),
            download_url,
            sha256: obj
                .get("sha256")
                .and_then(Value::as_str)
                .map(|s| s.trim().to_string())
                .filter(|s| !s.is_empty()),
            signature: obj
                .get("signature")
                .and_then(Value::as_str)
                .map(|s| s.trim().to_string())
                .filter(|s| !s.is_empty()),
            changelog: obj
                .get("changelog")
                .or_else(|| obj.get("description"))
                .and_then(Value::as_str)
                .map(|s| s.trim().to_string())
                .filter(|s| !s.is_empty()),
        });
    }
    Ok(out)
}

/// Trim and validate a plugin video result.
fn parse_video_target(result: Value, manifest: &PluginManifest) -> Result<VideoTarget> {
    let mut target: VideoTarget = serde_json::from_value(result)
        .map_err(|e| LekisError::invalid(format!("插件视频结果无效：{e}")))?;
    target.url = target.url.trim().to_string();
    if let Some(title) = &mut target.title {
        *title = title.trim().to_string();
        if title.is_empty() {
            target.title = None;
        }
    }
    validate_video_target(manifest, &target)?;
    Ok(target)
}

/// 官方视频页只接受 HTTPS、无凭据、且在插件网络权限内的地址。
fn validate_video_target(manifest: &PluginManifest, target: &VideoTarget) -> Result<()> {
    if target.url.is_empty() || target.url.len() > 4096 {
        return Err(LekisError::invalid("插件视频地址长度无效"));
    }
    if lekis_plugin_host::has_backslash_in_authority(&target.url) {
        return Err(LekisError::unsupported("视频地址超出插件声明的网络权限"));
    }
    let url = url::Url::parse(&target.url)
        .map_err(|e| LekisError::invalid(format!("插件视频地址无效：{e}")))?;
    if url.scheme() != "https" || !url.username().is_empty() || url.password().is_some() {
        return Err(LekisError::unsupported(
            "插件视频地址必须是 HTTPS 且不能包含凭据",
        ));
    }
    if url.host_str().is_none() {
        return Err(LekisError::invalid("插件视频地址缺少主机名"));
    }
    let permissions = Permissions::new(&manifest.permissions, &[]);
    if !permissions.allows_url(url.as_str()) {
        return Err(LekisError::unsupported("视频地址超出插件声明的网络权限"));
    }
    Ok(())
}

fn rows_to_map(rows: Vec<(String, String)>) -> BTreeMap<String, String> {
    rows.into_iter().collect()
}

fn not_installed(plugin_id: &str) -> LekisError {
    LekisError::not_found(format!("plugin {plugin_id} is not installed"))
}

fn evaluate_signature_status(
    plugin_root: &Path,
    manifest: &PluginManifest,
    raw_json: Option<&str>,
    trusted_keys: &[String],
) -> String {
    let sig = manifest
        .signature
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty());
    let Some(sig) = sig else {
        return "unsigned".to_string();
    };
    let Some(raw) = raw_json else {
        return "signed_unverified".to_string();
    };
    let entries_bound =
        match lekis_plugin_host::verify_entry_integrity(plugin_root, manifest, false) {
            Ok(lekis_plugin_host::EntryIntegrityStatus::Verified) => true,
            Ok(lekis_plugin_host::EntryIntegrityStatus::Unbound) => false,
            Err(_) => return "signed_invalid".to_string(),
        };
    // Only report "signed_valid" when verified against a host-pinned trusted publisher key
    // AND all executable entry files are covered by matching SHA-256 digests.
    if trusted_keys
        .iter()
        .any(|key| lekis_plugin_host::verify_manifest_signature(raw, sig, key).is_ok())
    {
        return if entries_bound {
            "signed_valid".to_string()
        } else {
            "signed_unverified".to_string()
        };
    }
    let pk = manifest
        .public_key
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty());
    match pk {
        None => "signed_unverified".to_string(),
        Some(pk) => {
            if lekis_plugin_host::verify_manifest_signature(raw, sig, pk).is_ok() {
                if entries_bound {
                    "self_signed".to_string()
                } else {
                    "signed_unverified".to_string()
                }
            } else {
                "signed_invalid".to_string()
            }
        }
    }
}

#[allow(clippy::too_many_arguments)]
fn info_from_manifest(
    plugin_root: &Path,
    manifest: &PluginManifest,
    raw_json: Option<&str>,
    directory: &str,
    enabled: &BTreeMap<String, String>,
    values: &BTreeMap<String, String>,
    credentials: &dyn crate::CredentialStore,
    trusted_keys: &[String],
) -> PluginInfo {
    let enabled = enabled
        .get(&format!("{ENABLED_PREFIX}{}", manifest.id))
        .map(|value| value != "false")
        .unwrap_or(true);
    let storage_kb = manifest.permissions.storage_kb.unwrap_or(1024);
    let signature_status = evaluate_signature_status(plugin_root, manifest, raw_json, trusted_keys);
    let has_public_key = manifest
        .public_key
        .as_deref()
        .is_some_and(|s| !s.trim().is_empty());
    PluginInfo {
        id: manifest.id.clone(),
        name: manifest.name.clone(),
        version: manifest.version.clone(),
        api_version: manifest.api_version.clone(),
        runtime: manifest.runtime.as_str().to_string(),
        compatibility: manifest
            .compatibility
            .map(|format| format.as_str().to_string()),
        kinds: manifest
            .kinds
            .iter()
            .map(|kind| kind.as_str().to_string())
            .collect(),
        entry: manifest.entry.clone(),
        enabled,
        native_android_granted: false,
        error: None,
        directory: directory.to_string(),
        author: manifest.author.clone(),
        homepage: manifest.homepage.clone(),
        permissions: PluginPermissions {
            network: manifest.permissions.network.clone(),
            process: manifest.permissions.process.clone(),
            request_header_hosts: manifest
                .permissions
                .request_headers
                .keys()
                .cloned()
                .collect(),
            web_sign_in: manifest.permissions.web_sign_in,
            storage_kb,
            native_android: manifest
                .native
                .as_ref()
                .and_then(|native| native.android.as_ref())
                .is_some(),
        },
        settings: manifest
            .settings
            .iter()
            .map(|spec| {
                let cred_override = if spec.kind == SettingType::Password {
                    let key = format!("{SETTING_PREFIX}{}.{}", manifest.id, spec.key);
                    Some(credentials.get(&key).is_some() || values.contains_key(&key))
                } else {
                    None
                };
                setting_view(&manifest.id, spec, values, cred_override)
            })
            .collect(),
        signature_status,
        has_public_key,
    }
}

fn setting_view(
    plugin_id: &str,
    spec: &SettingSpec,
    values: &BTreeMap<String, String>,
    secret_has_value_override: Option<bool>,
) -> PluginSettingView {
    let stored = values.get(&format!("{SETTING_PREFIX}{plugin_id}.{}", spec.key));
    let secret = spec.kind == SettingType::Password;
    let stored_value = stored.and_then(|raw| serde_json::from_str::<Value>(raw).ok());
    let has_stored = secret_has_value_override.unwrap_or_else(|| stored.is_some());
    PluginSettingView {
        key: spec.key.clone(),
        label: spec.label.clone(),
        help: spec.help.clone(),
        kind: spec.kind.as_str().to_string(),
        options: spec.options.clone(),
        default: if secret {
            None
        } else {
            spec.default.as_ref().map(display_value)
        },
        value: if secret {
            None
        } else {
            stored_value.as_ref().map(display_value)
        },
        has_value: has_stored || spec.default.is_some(),
        secret,
    }
}

fn display_value(value: &Value) -> String {
    match value {
        Value::String(text) => text.clone(),
        Value::Null => String::new(),
        other => other.to_string(),
    }
}

fn encode_setting_value(spec: &SettingSpec, value: &str) -> Result<String> {
    let value = match spec.kind {
        SettingType::Boolean => match value.trim() {
            "true" | "1" | "on" => Value::Bool(true),
            "false" | "0" | "off" => Value::Bool(false),
            _ => {
                return Err(LekisError::invalid(format!(
                    "设置项 {} 的值必须是 true 或 false",
                    spec.key
                )))
            }
        },
        SettingType::Select => {
            if !spec.options.iter().any(|option| option == value) {
                return Err(LekisError::invalid(format!(
                    "设置项 {} 的值不在可选范围内",
                    spec.key
                )));
            }
            Value::String(value.to_string())
        }
        SettingType::String | SettingType::Password => Value::String(value.to_string()),
    };
    serde_json::to_string(&value)
        .map_err(|error| LekisError::internal(format!("设置项 {} 无法序列化：{error}", spec.key)))
}

fn normalize_plugin_quality(raw: &str) -> Option<&'static str> {
    match raw.trim().to_ascii_lowercase().as_str() {
        "lossless" | "original" | "flac" => Some("lossless"),
        "high" | "320" => Some("high"),
        "normal" | "standard" | "192" => Some("normal"),
        "low" | "128" => Some("low"),
        _ => None,
    }
}

fn is_zip(path: &Path) -> bool {
    path.extension()
        .and_then(|extension| extension.to_str())
        .is_some_and(|extension| extension.eq_ignore_ascii_case("zip"))
}

fn is_json(path: &Path) -> bool {
    path.extension()
        .and_then(|extension| extension.to_str())
        .is_some_and(|extension| extension.eq_ignore_ascii_case("json"))
}

pub(super) fn validate_stream_result(
    result: Value,
    manifest: &PluginManifest,
) -> Result<PluginStream> {
    let mut stream: PluginStream = serde_json::from_value(result)
        .map_err(|e| LekisError::invalid(format!("插件播放地址无效：{e}")))?;
    let trimmed = stream.url.trim();
    if lekis_plugin_host::has_backslash_in_authority(trimmed) {
        return Err(LekisError::unsupported("播放地址超出插件声明的网络权限"));
    }
    let parsed = url::Url::parse(trimmed).map_err(|e| LekisError::invalid(e.to_string()))?;
    if !parsed.username().is_empty() || parsed.password().is_some() {
        return Err(LekisError::unsupported("播放地址不能包含登录凭据"));
    }
    let canonical_url = parsed.to_string();
    let permissions = Permissions::new(&manifest.permissions, &[]);
    if !permissions.allows_url(trimmed) || !permissions.allows_url(&canonical_url) {
        return Err(LekisError::unsupported("播放地址超出插件声明的网络权限"));
    }
    if stream
        .expires_at
        .is_some_and(|expiry| expiry <= lekis_types::now_ms() as u64 + 5_000)
    {
        return Err(LekisError::not_found("插件返回的播放地址已过期，请重试"));
    }
    if !stream.headers.is_empty() {
        let host = parsed.host_str().unwrap_or_default();
        if !manifest
            .permissions
            .request_headers
            .keys()
            .any(|pattern| lekis_plugin_host::host_matches_pattern(host, pattern))
        {
            return Err(LekisError::unsupported("插件未声明播放请求头权限"));
        }
    }
    stream.url = canonical_url;
    Ok(stream)
}

fn read_manifest_with_raw(plugin_root: &Path) -> Result<(PluginManifest, String)> {
    let file = plugin_root.join("plugin.json");
    let json = fs::read_to_string(&file)
        .map_err(|error| LekisError::invalid(format!("无法读取 {}：{error}", file.display())))?;
    let manifest = PluginManifest::parse(&json)?;
    Ok((manifest, json))
}

fn read_manifest(plugin_root: &Path) -> Result<PluginManifest> {
    read_manifest_with_raw(plugin_root).map(|(m, _)| m)
}

fn locate_plugin_root(staging: &Path) -> Result<PathBuf> {
    if staging.join("plugin.json").is_file() {
        return Ok(staging.to_path_buf());
    }
    let mut candidates = Vec::new();
    for entry in fs::read_dir(staging)? {
        let entry = entry?;
        let path = entry.path();
        let name = entry.file_name().to_string_lossy().to_string();
        if name.starts_with('.') {
            continue;
        }
        if path.is_dir() && path.join("plugin.json").is_file() {
            candidates.push(path);
        }
    }
    match candidates.len() {
        0 => Err(LekisError::invalid(
            "插件包根目录缺少 plugin.json（也不在唯一的顶层文件夹里）",
        )),
        1 => Ok(candidates.remove(0)),
        _ => Err(LekisError::invalid(
            "插件包里有多个顶层插件目录，无法确定要安装哪一个",
        )),
    }
}

fn validate_entry(plugin_root: &Path, manifest: &PluginManifest) -> Result<()> {
    if let Some(entry) = &manifest.entry {
        lekis_plugin_host::native::validate_plugin_entry(plugin_root, entry)?;
    }
    if let Some(spec) = manifest
        .native
        .as_ref()
        .and_then(|native| native.android.as_ref())
    {
        lekis_plugin_host::native::validate_native_entry(plugin_root, spec)?;
    }
    lekis_plugin_host::verify_entry_integrity(plugin_root, manifest, false)?;
    Ok(())
}

fn copy_tree(source: &Path, destination: &Path) -> Result<()> {
    fs::create_dir_all(destination)?;
    for entry in fs::read_dir(source)? {
        let entry = entry?;
        let file_type = entry.file_type()?;
        let target = destination.join(entry.file_name());
        if file_type.is_symlink() {
            return Err(LekisError::invalid("插件目录不能包含符号链接"));
        }
        if file_type.is_dir() {
            copy_tree(&entry.path(), &target)?;
        } else if file_type.is_file() {
            fs::copy(entry.path(), &target)?;
        }
    }
    Ok(())
}

fn extract_zip(zip_path: &Path, destination: &Path) -> Result<()> {
    let file = fs::File::open(zip_path)?;
    let mut archive = zip::ZipArchive::new(file)
        .map_err(|error| LekisError::invalid(format!("无法读取 zip：{error}")))?;
    if archive.len() > MAX_ZIP_FILES {
        return Err(LekisError::invalid("zip 里的文件太多"));
    }

    let mut total = 0u64;
    for index in 0..archive.len() {
        let entry = archive
            .by_index(index)
            .map_err(|error| LekisError::invalid(format!("无法读取 zip 条目：{error}")))?;
        let Some(relative) = entry.enclosed_name() else {
            return Err(LekisError::invalid("zip 包含不安全的路径"));
        };
        if relative.as_os_str().is_empty() {
            continue;
        }
        let target = destination.join(relative);
        if entry.is_dir() {
            fs::create_dir_all(&target)?;
            continue;
        }
        if let Some(parent) = target.parent() {
            fs::create_dir_all(parent)?;
        }
        let remaining = MAX_ZIP_BYTES.saturating_sub(total);
        let mut limited = entry.take(remaining.saturating_add(1));
        let mut output = fs::File::create(&target)?;
        let copied = std::io::copy(&mut limited, &mut output)?;
        if copied > remaining {
            return Err(LekisError::invalid("zip 解压后太大"));
        }
        total = total.saturating_add(copied);
    }
    Ok(())
}

#[cfg(test)]
mod tests;
