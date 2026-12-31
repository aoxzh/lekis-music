//! 配置、音源、局域网发现、VFS 浏览与统一曲源 DTO。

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
// 配置
// ---------------------------------------------------------------------------

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum PlatformDto {
    Android,
    Windows,
    MacOS,
    Linux,
}

#[derive(Debug, Clone)]
pub struct CoreConfigDto {
    pub data_dir: String,
    pub cache_dir: String,
    pub device_name: String,
    pub platform: PlatformDto,
}

impl From<CoreConfigDto> for lekis_core::CoreConfig {
    fn from(c: CoreConfigDto) -> Self {
        Self {
            data_dir: PathBuf::from(c.data_dir),
            cache_dir: PathBuf::from(c.cache_dir),
            device_name: c.device_name,
            platform: match c.platform {
                PlatformDto::Android => lekis_core::PlatformKind::Android,
                PlatformDto::Windows => lekis_core::PlatformKind::Windows,
                PlatformDto::MacOS => lekis_core::PlatformKind::MacOS,
                PlatformDto::Linux => lekis_core::PlatformKind::Linux,
            },
            worker_threads: None,
        }
    }
}

// ---------------------------------------------------------------------------
// 音源
// ---------------------------------------------------------------------------

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SourceKindDto {
    Local,
    Smb,
    WebDav,
    Nfs,
    Sftp,
    OpenSubsonic,
    Jellyfin,
    Emby,
    Plex,
    Dlna,
    Radio,
    Plugin,
}

mirror_enum!(SourceKindDto <=> SourceKind {
    Local, Smb, WebDav, Nfs, Sftp, OpenSubsonic, Jellyfin, Emby, Plex, Dlna, Radio, Plugin
});

#[derive(Debug, Clone)]
pub struct SourceConfigDto {
    pub id: Option<i64>,
    pub kind: SourceKindDto,
    pub name: String,
    pub addresses: Vec<String>,
    pub root_path: String,
    pub credential_ref: Option<String>,
    pub options: HashMap<String, String>,
    pub enabled: bool,
}

impl From<SourceConfigDto> for t::SourceConfig {
    fn from(s: SourceConfigDto) -> Self {
        Self {
            id: s.id.map(t::SourceId),
            kind: s.kind.into(),
            name: s.name,
            addresses: s.addresses,
            root_path: s.root_path,
            credential_ref: s.credential_ref,
            options: s.options.into_iter().collect(),
            enabled: s.enabled,
        }
    }
}

impl From<t::SourceConfig> for SourceConfigDto {
    fn from(s: t::SourceConfig) -> Self {
        Self {
            id: s.id.map(|i| i.0),
            kind: s.kind.into(),
            name: s.name,
            addresses: s.addresses,
            root_path: s.root_path,
            credential_ref: s.credential_ref,
            options: s.options.into_iter().collect(),
            enabled: s.enabled,
        }
    }
}

/// 音源 + 最近一次扫描的状态（音源列表页用）。
#[derive(Debug, Clone)]
pub struct SourceInfoDto {
    pub config: SourceConfigDto,
    /// 最近一次扫描结束的时间（Unix 毫秒），不论成功失败；从没扫过为 `None`。
    pub last_scan_at: Option<i64>,
    /// 最近一次扫描失败的错误类别；成功或从没扫过为 `None`。
    pub last_scan_error_kind: Option<crate::api::error::ErrorKind>,
    /// 最近一次扫描失败的详情（给开发者看，不直接展示）；成功或从没扫过为 `None`。
    pub last_scan_error: Option<String>,
}

impl From<lekis_core::SourceInfo> for SourceInfoDto {
    fn from(i: lekis_core::SourceInfo) -> Self {
        Self {
            config: i.config.into(),
            last_scan_at: i.last_scan_at,
            last_scan_error_kind: i.last_scan_error_code.map(Into::into),
            last_scan_error: i.last_scan_error,
        }
    }
}

// ---------------------------------------------------------------------------
// 局域网发现（SRC-01~03）
// ---------------------------------------------------------------------------

/// 发现到的服务类型。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum DiscoveredKindDto {
    /// SMB 文件共享（mDNS `_smb._tcp` 或 WS-Discovery）。
    Smb,
    /// WebDAV（http）。
    WebDav,
    /// WebDAV（https）。
    WebDavs,
    /// UPnP / DLNA 媒体服务器。Lekis 不直接把它当音源，只提示"可能提供 SMB 共享"。
    MediaServer,
}

mirror_enum!(DiscoveredKindDto <=> lekis_core::discovery::DiscoveredKind {
    Smb, WebDav, WebDavs, MediaServer
});

/// 通过哪种协议发现的。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum DiscoveryProtocolDto {
    /// mDNS / DNS-SD。
    Mdns,
    /// WS-Discovery。
    WsDiscovery,
    /// SSDP（UPnP / DLNA）。
    Ssdp,
}

mirror_enum!(DiscoveryProtocolDto <=> lekis_core::discovery::DiscoveryProtocol {
    Mdns, WsDiscovery, Ssdp
});

/// 一条局域网发现结果。
#[derive(Debug, Clone)]
pub struct DiscoveredServiceDto {
    /// 服务类型。
    pub kind: DiscoveredKindDto,
    /// 显示名称（mDNS 实例名 / DLNA friendlyName；拿不到时是主机地址）。
    pub name: String,
    /// 连接用的主机（优先 IPv4 字面量）。
    pub host: String,
    /// mDNS 主机名（`nas.local`），没有时为 `None`。
    pub hostname: Option<String>,
    /// 端口。
    pub port: u16,
    /// WebDAV 的 TXT `path`（如 `/music`），其他类型为 `None`。
    pub path: Option<String>,
    /// 发现途径。
    pub via: DiscoveryProtocolDto,
}

impl From<lekis_core::discovery::DiscoveredService> for DiscoveredServiceDto {
    fn from(s: lekis_core::discovery::DiscoveredService) -> Self {
        Self {
            kind: s.kind.into(),
            name: s.name,
            host: s.host,
            hostname: s.hostname,
            port: s.port,
            path: s.path,
            via: s.via.into(),
        }
    }
}

// ---------------------------------------------------------------------------
// 添加音源时的共享列表 / 目录浏览
// ---------------------------------------------------------------------------

/// 服务器上的一个 SMB 共享或 NFS 导出。
#[derive(Debug, Clone)]
pub struct ShareDto {
    /// 共享名（SMB）或导出路径（NFS）。
    pub name: String,
    /// 服务器给的备注，没有时为空串。
    pub comment: String,
}

impl From<lekis_core::ShareInfo> for ShareDto {
    fn from(s: lekis_core::ShareInfo) -> Self {
        Self {
            name: s.name,
            comment: s.comment,
        }
    }
}

/// 远端一层目录里的单个音频文件条目。
#[derive(Debug, Clone)]
pub struct SourceFileEntryDto {
    /// 文件名（保留原始大小写）。
    pub name: String,
    /// 相对音源根目录的路径（`/` 分隔）。
    pub path: String,
    /// 文件大小（字节；未知时为 0）。
    pub size: u64,
    /// 修改时间（Unix 毫秒；未知时为 0）。
    pub mtime_ms: i64,
    /// 是否已入库（浏览已保存音源时填充）。
    pub imported: bool,
}

impl From<lekis_core::SourceFileEntry> for SourceFileEntryDto {
    fn from(f: lekis_core::SourceFileEntry) -> Self {
        Self {
            name: f.name,
            path: f.path,
            size: f.size,
            mtime_ms: f.mtime_ms,
            imported: f.imported,
        }
    }
}

/// 远端一层目录的浏览结果。
#[derive(Debug, Clone)]
pub struct SourceListingDto {
    /// 子文件夹名（已去掉隐藏 / 系统目录，按名称排序）。
    pub folders: Vec<String>,
    /// 这一层直接包含的音频文件数。
    pub audio_files: u32,
    /// 这一层直接包含的音频文件列表。
    pub files: Vec<SourceFileEntryDto>,
    /// 这一层中已包含入库曲目的直属子文件夹名列表。
    pub imported_folders: Vec<String>,
}

impl From<lekis_core::SourceListing> for SourceListingDto {
    fn from(l: lekis_core::SourceListing) -> Self {
        Self {
            folders: l.folders,
            audio_files: l.audio_files,
            files: l.files.into_iter().map(Into::into).collect(),
            imported_folders: l.imported_folders,
        }
    }
}

/// 统一资料库里一首歌的某个来源（SRC-13）。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct TrackSourceInfoDto {
    pub source_id: i64,
    pub source_name: String,
    pub source_kind: SourceKindDto,
    pub file_id: Option<i64>,
    pub path: String,
    pub external_id: Option<String>,
    pub size_bytes: u64,
    pub format: Option<String>,
    pub quality_score: i64,
    pub reachable: Option<bool>,
    pub preferred: bool,
}

impl From<lekis_core::TrackSourceInfo> for TrackSourceInfoDto {
    fn from(s: lekis_core::TrackSourceInfo) -> Self {
        Self {
            source_id: s.source_id.0,
            source_name: s.source_name,
            source_kind: s.source_kind.into(),
            file_id: s.file_id,
            path: s.path,
            external_id: s.external_id,
            size_bytes: s.size_bytes,
            format: s.format,
            quality_score: s.quality_score,
            reachable: s.reachable,
            preferred: s.preferred,
        }
    }
}

/// Jellyfin / Emby 用户名密码登录结果（AccessToken 已在 Rust 侧加密落盘，绝不回传给 Dart）。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct MediaServerLoginDto {
    pub user_id: String,
    pub server_name: Option<String>,
    pub resolved_base_url: String,
}

impl From<lekis_core::services::source::MediaServerLoginResult> for MediaServerLoginDto {
    fn from(r: lekis_core::services::source::MediaServerLoginResult) -> Self {
        Self {
            user_id: r.user_id,
            server_name: r.server_name,
            resolved_base_url: r.resolved_base_url,
        }
    }
}

/// Plex PIN / 二维码授权会话（SRC-06）。
#[derive(Debug, Clone)]
pub struct PlexPinDto {
    pub id: i64,
    pub code: String,
    pub client_identifier: String,
    pub auth_url: String,
    pub expires_in: i64,
}

impl From<lekis_core::PlexPin> for PlexPinDto {
    fn from(p: lekis_core::PlexPin) -> Self {
        Self {
            id: p.id,
            code: p.code,
            client_identifier: p.client_identifier,
            auth_url: p.auth_url,
            expires_in: p.expires_in,
        }
    }
}

/// Plex PIN 授权轮询状态（SRC-06）。
#[derive(Debug, Clone)]
pub struct PlexPinStatusDto {
    pub authorized: bool,
    pub auth_token: Option<String>,
    pub expires_in: i64,
}

impl From<lekis_core::PlexPinStatus> for PlexPinStatusDto {
    fn from(s: lekis_core::PlexPinStatus) -> Self {
        Self {
            authorized: s.authorized,
            auth_token: s.auth_token,
            expires_in: s.expires_in,
        }
    }
}

/// Plex 账号下自动发现的一台媒体服务器（SRC-06）。
#[derive(Debug, Clone)]
pub struct PlexServerResourceDto {
    pub name: String,
    pub client_identifier: String,
    pub owned: bool,
    pub connections: Vec<String>,
    pub access_token: Option<String>,
}

impl From<lekis_core::PlexServerResource> for PlexServerResourceDto {
    fn from(r: lekis_core::PlexServerResource) -> Self {
        Self {
            name: r.name,
            client_identifier: r.client_identifier,
            owned: r.owned,
            connections: r.connections,
            access_token: r.access_token,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::api::error::ErrorKind;

    #[test]
    fn core_config_maps_all_platforms_including_macos() {
        for (dto, expected) in [
            (PlatformDto::Android, lekis_core::PlatformKind::Android),
            (PlatformDto::Windows, lekis_core::PlatformKind::Windows),
            (PlatformDto::MacOS, lekis_core::PlatformKind::MacOS),
            (PlatformDto::Linux, lekis_core::PlatformKind::Linux),
        ] {
            let cfg: lekis_core::CoreConfig = CoreConfigDto {
                data_dir: "/tmp/data".into(),
                cache_dir: "/tmp/cache".into(),
                device_name: "Studio".into(),
                platform: dto,
            }
            .into();
            assert_eq!(cfg.platform, expected);
            assert_eq!(cfg.data_dir, PathBuf::from("/tmp/data"));
            assert_eq!(cfg.cache_dir, PathBuf::from("/tmp/cache"));
            assert_eq!(cfg.device_name, "Studio");
            assert_eq!(cfg.worker_threads, None);
        }
    }

    #[test]
    fn source_kind_and_config_roundtrip() {
        for kind in [
            SourceKindDto::Local,
            SourceKindDto::Smb,
            SourceKindDto::WebDav,
            SourceKindDto::Nfs,
            SourceKindDto::Sftp,
            SourceKindDto::OpenSubsonic,
            SourceKindDto::Jellyfin,
            SourceKindDto::Emby,
            SourceKindDto::Plex,
            SourceKindDto::Dlna,
            SourceKindDto::Radio,
            SourceKindDto::Plugin,
        ] {
            let dom: SourceKind = kind.into();
            assert_eq!(SourceKindDto::from(dom), kind);
        }

        let mut options = HashMap::new();
        options.insert("user".into(), "alice".into());
        let dto = SourceConfigDto {
            id: Some(42),
            kind: SourceKindDto::WebDav,
            name: "NAS".into(),
            addresses: vec!["https://nas.local/music".into()],
            root_path: "/music".into(),
            credential_ref: Some("cred-1".into()),
            options,
            enabled: true,
        };
        let dom: t::SourceConfig = dto.into();
        assert_eq!(dom.id, Some(t::SourceId(42)));
        assert_eq!(dom.kind, SourceKind::WebDav);
        let back: SourceConfigDto = dom.into();
        assert_eq!(back.id, Some(42));
        assert_eq!(back.name, "NAS");
        assert_eq!(back.options.get("user").map(String::as_str), Some("alice"));
    }

    #[test]
    fn discovery_source_info_and_listing_dtos_preserve_fields() {
        let info = lekis_core::SourceInfo {
            config: t::SourceConfig {
                id: Some(t::SourceId(7)),
                kind: SourceKind::Smb,
                name: "SMB".into(),
                addresses: vec!["smb://10.0.0.2/share".into()],
                root_path: String::new(),
                credential_ref: None,
                options: Default::default(),
                enabled: true,
            },
            last_scan_at: Some(1_700_000_000_000),
            last_scan_error_code: Some(t::ErrorCode::Auth),
            last_scan_error: Some("bad password".into()),
        };
        let info_dto = SourceInfoDto::from(info);
        assert_eq!(info_dto.config.id, Some(7));
        assert_eq!(info_dto.last_scan_error_kind, Some(ErrorKind::Auth));
        assert_eq!(info_dto.last_scan_error.as_deref(), Some("bad password"));

        let svc = DiscoveredServiceDto::from(lekis_core::discovery::DiscoveredService {
            kind: lekis_core::discovery::DiscoveredKind::WebDavs,
            name: "Home NAS".into(),
            host: "192.168.1.10".into(),
            hostname: Some("nas.local".into()),
            port: 443,
            path: Some("/dav".into()),
            via: lekis_core::discovery::DiscoveryProtocol::Mdns,
        });
        assert_eq!(svc.kind, DiscoveredKindDto::WebDavs);
        assert_eq!(svc.via, DiscoveryProtocolDto::Mdns);
        assert_eq!(svc.port, 443);

        let listing = SourceListingDto::from(lekis_core::SourceListing {
            folders: vec!["Jazz".into()],
            audio_files: 1,
            files: vec![lekis_core::SourceFileEntry {
                name: "a.flac".into(),
                path: "Jazz/a.flac".into(),
                size: 1234,
                mtime_ms: 99,
                imported: true,
            }],
            imported_folders: vec!["Jazz".into()],
        });
        assert_eq!(listing.files.len(), 1);
        assert!(listing.files[0].imported);
    }
}
