//! 音源、凭据、扫描、文件夹浏览、网络状态与统一资料库桥接接口。

#[allow(unused_imports)]
use flutter_rust_bridge::frb;

#[allow(unused_imports)]
use crate::api::dto::*;
use crate::api::error::CoreError;
use crate::internal::core;

// ---- 音源 ----

pub async fn add_source(source: SourceConfigDto) -> Result<i64, CoreError> {
    Ok(core().sources().add_source(source.into()).await?.0)
}

pub async fn list_sources() -> Result<Vec<SourceConfigDto>, CoreError> {
    Ok(core()
        .list_sources()
        .await?
        .into_iter()
        .map(Into::into)
        .collect())
}

/// 修改音源（`source.id` 必须有值）。旧连接会被丢掉，下次按新配置重连。
pub async fn update_source(source: SourceConfigDto) -> Result<(), CoreError> {
    Ok(core().sources().update_source(source.into()).await?)
}

/// 删除音源及其曲目 / 索引行（发 `LibraryChanged`）。不删钥匙串里的凭据。
pub async fn remove_source(source_id: i64) -> Result<(), CoreError> {
    Ok(core()
        .remove_source(lekis_types::SourceId(source_id))
        .await?)
}

/// 试连一个音源（不保存）：文件系统源列根目录，服务器源 ping + 取一首。
/// 密码先用 `set_credential` 按 `credential_ref` 存好再测。
pub async fn test_source(source: SourceConfigDto) -> Result<(), CoreError> {
    Ok(core().sources().test_source(source.into()).await?)
}

/// 列出服务器上的 SMB 共享 / NFS 导出，供「添加音源」时点选。
///
/// 只用 `source.addresses[0]` 的主机部分（`smb://nas`、`nfs://nas` 即可），
/// 用户名在 `options["username"]`，密码按 `credential_ref` 先存好（和 `test_source` 一样）。
pub async fn list_shares(source: SourceConfigDto) -> Result<Vec<ShareDto>, CoreError> {
    Ok(core()
        .list_shares(source.into())
        .await?
        .into_iter()
        .map(Into::into)
        .collect())
}

/// 浏览一个未保存的网络音源配置里 `path` 下的子文件夹和音频文件（`/` 分隔，相对配置的根，空串是根）。
pub async fn browse_source(
    source: SourceConfigDto,
    path: String,
) -> Result<SourceListingDto, CoreError> {
    Ok(core()
        .sources()
        .browse_source(source.into(), path)
        .await?
        .into())
}

/// 浏览一个已保存文件系统音源下 `path` 的子文件夹和音频文件（复用 VFS 连接并附带已入库标记）。
pub async fn browse_saved_source(
    source_id: i64,
    path: String,
) -> Result<SourceListingDto, CoreError> {
    Ok(core()
        .sources()
        .browse_saved_source(lekis_types::SourceId(source_id), path)
        .await?
        .into())
}

/// 扫描局域网里的 SMB / WebDAV / DLNA 服务，`timeout_ms` 后返回。
///
/// 一次性扫描，不注册任何服务。各协议的错误只记日志，不会让整次扫描失败。
/// Android 上调用前需要持有 `WifiManager.MulticastLock`（由 Dart 侧平台通道
/// 包住这次调用），否则 mDNS / SSDP 的组播包收不到。
pub async fn discover_lan(timeout_ms: u32) -> Result<Vec<DiscoveredServiceDto>, CoreError> {
    let timeout = std::time::Duration::from_millis(u64::from(timeout_ms));
    Ok(core()
        .discover_lan(timeout)
        .await
        .into_iter()
        .map(Into::into)
        .collect())
}

/// 音源列表，带最近一次扫描的时间 / 失败信息。
pub async fn list_source_infos() -> Result<Vec<SourceInfoDto>, CoreError> {
    Ok(core()
        .list_source_infos()
        .await?
        .into_iter()
        .map(Into::into)
        .collect())
}

// ---- 凭据（SRC-15）----

/// 按引用保存密码 / token（`SourceConfigDto.credential_ref`）。明文不会再读回 Dart。
pub async fn set_credential(credential_ref: String, secret: String) -> Result<(), CoreError> {
    Ok(core()
        .sources()
        .set_credential(credential_ref, secret)
        .await?)
}

/// 删除一个凭据。
pub async fn delete_credential(credential_ref: String) -> Result<(), CoreError> {
    Ok(core().sources().delete_credential(credential_ref).await?)
}

/// 某个引用是否已经保存了凭据（不返回内容）。
#[frb(sync)]
pub fn has_credential(credential_ref: String) -> bool {
    core().sources().has_credential(&credential_ref)
}

/// 使用用户名和密码登录 Jellyfin / Emby 服务器，并将 AccessToken 直接加密写入 `credential_ref`。
///
/// 令牌不会跨越 FFI 返回给 Dart；返回解析到的 `user_id`、`server_name` 与探测后的 `resolved_base_url`。
pub async fn login_media_server(
    kind: SourceKindDto,
    base_url: String,
    username: String,
    password: String,
    credential_ref: String,
) -> Result<MediaServerLoginDto, CoreError> {
    Ok(core()
        .sources()
        .login_media_server(kind.into(), base_url, username, password, credential_ref)
        .await?
        .into())
}

pub async fn start_scan(source_id: i64) -> Result<(), CoreError> {
    Ok(core()
        .sources()
        .start_scan(lekis_types::SourceId(source_id))
        .await?)
}

/// 停止正在进行的音源扫描。若当时确实在扫描返回 `true`。
#[frb(sync)]
pub fn cancel_scan(source_id: i64) -> bool {
    core()
        .sources()
        .cancel_scan(lekis_types::SourceId(source_id))
}

/// 更新文件系统音源的扫描策略（`all` / `selected` / `manual`）、已选文件夹与单曲、快速入库开关，
/// 并可选择是否立即开始扫描。
pub async fn update_source_scan_scope(
    source_id: i64,
    scan_mode: String,
    folders: Vec<String>,
    files: Vec<String>,
    fast_scan: bool,
    start_scan_now: bool,
) -> Result<(), CoreError> {
    Ok(core()
        .sources()
        .update_source_scan_scope(
            lekis_types::SourceId(source_id),
            scan_mode,
            folders,
            files,
            fast_scan,
            start_scan_now,
        )
        .await?)
}

/// 增量导入已保存文件系统音源中选定的文件夹与单曲到资料库（不影响已入库的其它歌曲）。
pub async fn import_source_items(
    source_id: i64,
    folders: Vec<String>,
    files: Vec<String>,
) -> Result<(), CoreError> {
    Ok(core()
        .sources()
        .import_source_items(lekis_types::SourceId(source_id), folders, files)
        .await?)
}

// ---- 网络与同步 ----

/// 告诉核心当前的网络环境（`away = true` 表示离开了家庭网络）。
/// 平台层在 Wi-Fi 切换时调用（SRC-14）。
#[frb(sync)]
pub fn set_network_away(away: bool) {
    let net = if away {
        lekis_core::NetworkContext::Away
    } else {
        lekis_core::NetworkContext::Home
    };
    core().sources().set_network_context(net);
}

/// 上报一次音源可达性探测结果，核心据此调整选源顺序（SRC-14）。
#[frb(sync)]
pub fn report_source_reachability(source_id: i64, reachable: bool) {
    core()
        .sources()
        .report_source_reachability(lekis_types::SourceId(source_id), reachable);
}

// ---- 按文件夹浏览（LIB）----

/// 文件夹视图的第一层：一个有曲目的音源。
#[derive(Debug, Clone)]
pub struct FolderRootDto {
    pub source_id: i64,
    pub name: String,
    pub track_count: u32,
}

/// 一个子文件夹。`path` 相对音源根目录，用 `/` 分隔，传回 [`list_folder`] 继续往下走。
#[derive(Debug, Clone)]
pub struct FolderEntryDto {
    pub name: String,
    pub path: String,
    pub track_count: u32,
}

/// 一个目录的内容：子文件夹（自然排序）+ 直属曲目数（曲目本身用 [`folder_tracks`] 分页取）。
#[derive(Debug, Clone)]
pub struct FolderListingDto {
    pub folders: Vec<FolderEntryDto>,
    pub track_count: u32,
}

/// 有曲目的音源（文件夹视图的根）。
pub async fn folder_roots() -> Result<Vec<FolderRootDto>, CoreError> {
    Ok(core()
        .folder_roots()
        .await?
        .into_iter()
        .map(|r| FolderRootDto {
            source_id: r.source_id.0,
            name: r.name,
            track_count: r.track_count,
        })
        .collect())
}

/// 音源 `source_id` 下目录 `path`（`""` = 根目录）的子文件夹和直属曲目数。
pub async fn list_folder(source_id: i64, path: String) -> Result<FolderListingDto, CoreError> {
    let l = core()
        .list_folder(lekis_types::SourceId(source_id), path)
        .await?;
    Ok(FolderListingDto {
        folders: l
            .folders
            .into_iter()
            .map(|f| FolderEntryDto {
                name: f.name,
                path: f.path,
                track_count: f.track_count,
            })
            .collect(),
        track_count: l.track_count,
    })
}

/// 目录的直属曲目（按文件名），分页。整个目录播放用 `PlayContextDto::Folder`。
pub async fn folder_tracks(
    source_id: i64,
    path: String,
    offset: u32,
    limit: u32,
) -> Result<Vec<TrackRowDto>, CoreError> {
    Ok(core()
        .folder_tracks(lekis_types::SourceId(source_id), path, offset, limit)
        .await?
        .into_iter()
        .map(Into::into)
        .collect())
}

/// 目录及其全部子目录的曲目（按路径自然序），分页。整棵子树播放用 `PlayContextDto::FolderSubtree`。
pub async fn folder_subtree_tracks(
    source_id: i64,
    path: String,
    offset: u32,
    limit: u32,
) -> Result<Vec<TrackRowDto>, CoreError> {
    Ok(core()
        .folder_subtree_tracks(lekis_types::SourceId(source_id), path, offset, limit)
        .await?
        .into_iter()
        .map(Into::into)
        .collect())
}

// ---- 统一资料库（SRC-13）----

/// 列出曲目关联的全部来源文件与当前选源状态。
pub async fn track_sources(track_id: i64) -> Result<Vec<TrackSourceInfoDto>, CoreError> {
    Ok(core()
        .track_sources(lekis_types::TrackId(track_id))
        .await?
        .into_iter()
        .map(Into::into)
        .collect())
}

/// 把 `absorb_ids` 合并到 `keep_id` 下（保留所有音源文件与用户数据，不删磁盘文件）。
pub async fn merge_tracks(keep_id: i64, absorb_ids: Vec<i64>) -> Result<u64, CoreError> {
    let absorb = absorb_ids.into_iter().map(lekis_types::TrackId).collect();
    Ok(core()
        .merge_tracks(lekis_types::TrackId(keep_id), absorb)
        .await?)
}

/// 删除重复歌曲中的低音质版本（可选同时删除磁盘 / NAS 源文件）。
pub async fn delete_duplicate_file(
    source_id: i64,
    path: String,
    delete_source_file: bool,
) -> Result<bool, CoreError> {
    Ok(core()
        .delete_duplicate_file(lekis_types::SourceId(source_id), path, delete_source_file)
        .await?)
}

/// 把曲目下的某个来源拆分成一条独立曲目，返回新曲目 ID。
pub async fn split_track_source(
    track_id: i64,
    source_id: i64,
    file_id: Option<i64>,
    external_id: Option<String>,
) -> Result<i64, CoreError> {
    Ok(core()
        .split_track_source(
            lekis_types::TrackId(track_id),
            lekis_types::SourceId(source_id),
            file_id,
            external_id,
        )
        .await?
        .0)
}

/// 上报精细网络与电量环境（结合家庭 SSID 列表决定 Home/Away）。
pub async fn set_network_environment(
    away: bool,
    metered: bool,
    low_battery: bool,
    current_ssid: Option<String>,
) -> Result<(), CoreError> {
    core()
        .set_network_environment(lekis_core::NetworkEnvironment {
            away,
            metered,
            low_battery,
            current_ssid,
        })
        .await;
    Ok(())
}

// ---- Plex PIN / 二维码授权与服务器发现（SRC-06）----

/// 向 plex.tv 申请一个 4 位 PIN / 二维码授权会话。
pub async fn plex_create_pin() -> Result<PlexPinDto, CoreError> {
    Ok(core().plex_create_pin().await?.into())
}

/// 轮询 Plex PIN 是否已被用户授权确认。
pub async fn plex_poll_pin(
    pin_id: i64,
    client_identifier: String,
) -> Result<PlexPinStatusDto, CoreError> {
    Ok(core()
        .plex_poll_pin(pin_id, client_identifier)
        .await?
        .into())
}

/// 使用已授权的 Plex Token 发现用户账号下的所有 Plex Media Server。
pub async fn plex_discover_resources(
    auth_token: String,
    client_identifier: String,
) -> Result<Vec<PlexServerResourceDto>, CoreError> {
    Ok(core()
        .plex_discover_resources(auth_token, client_identifier)
        .await?
        .into_iter()
        .map(Into::into)
        .collect())
}
