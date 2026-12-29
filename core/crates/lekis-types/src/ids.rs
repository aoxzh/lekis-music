//! 强类型 ID。
//!
//! - 数据库自增 ID（`SourceId`、`TrackId`……）只在**本机**有意义，不能写进同步日志或共享索引。
//! - 跨设备、跨源稳定的 ID 用 [`TrackUid`]、[`DeviceId`] 这类字符串 ID。

use crate::error::{LekisError, Result};
use serde::{Deserialize, Serialize};
use std::fmt;

macro_rules! local_id {
    ($(#[$doc:meta] $name:ident),* $(,)?) => {$(
        #[$doc]
        #[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, PartialOrd, Ord, Serialize, Deserialize)]
        #[serde(transparent)]
        pub struct $name(pub i64);

        impl fmt::Display for $name {
            fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
                write!(f, "{}", self.0)
            }
        }
    )*};
}

local_id! {
    /// 音源（本地文件夹、SMB 共享、服务器……）。
    SourceId,
    /// 文件（某个源里的某个音频文件）。
    FileId,
    /// 曲目（统一资料库里的一首歌，可能对应多个文件）。
    TrackId,
    /// 专辑。
    AlbumId,
    /// 艺人。
    ArtistId,
    /// 歌单。
    PlaylistId,
    /// 封面 / 图片。
    ArtworkId,
    /// 网络电台（本地收藏 / 自定义）。
    RadioStationId,
    /// 播客节目（订阅 / 预览过的 RSS 源）。
    PodcastId,
    /// 播客单集。
    PodcastEpisodeId,
}

/// 播客单集合成 `TrackId` 的偏移量。
///
/// 电台占用 `-1 ..= -(2^40 - 1)`，单集占用 `-(2^40 + id)`，两段互不重叠，
/// 都避开资料库里永远为正的 `track.id`。
pub const PODCAST_EPISODE_TRACK_OFFSET: i64 = 1 << 40;

/// 保证指向本机资料库真实曲目行的强类型 ID（`id > 0`）。
///
/// 用于把「资料库持久化曲目」与播放队列里的电台 / 播客 / 远端临时曲目合成 ID
/// 在类型层面明确隔离，避免把负数合成 ID 传进评分、歌词、标签、歌单等资料库写入路径。
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, PartialOrd, Ord, Serialize, Deserialize)]
#[serde(transparent)]
pub struct LibraryTrackId(pub i64);

impl LibraryTrackId {
    /// 仅当 `id > 0` 时构造；`0` 或负数合成 ID 返回 `None`。
    pub const fn new(id: i64) -> Option<Self> {
        if id > 0 {
            Some(Self(id))
        } else {
            None
        }
    }

    /// 从通用 [`TrackId`] 提取真实资料库曲目 ID；非正数返回 `None`。
    pub const fn from_track_id(track_id: TrackId) -> Option<Self> {
        Self::new(track_id.0)
    }

    /// 转回播放队列与库接口通用的 [`TrackId`]。
    pub const fn track_id(self) -> TrackId {
        TrackId(self.0)
    }
}

impl From<LibraryTrackId> for TrackId {
    fn from(id: LibraryTrackId) -> Self {
        id.track_id()
    }
}

impl fmt::Display for LibraryTrackId {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "{}", self.0)
    }
}

/// 播放队列中任意 `TrackId` 的强类型归类边界。
///
/// 取代散落各处的 `id.0 <= 0` / 手工负数区间判断，把资料库曲目、网络电台、
/// 播客单集、远端临时媒体和非法保留值收口到单一 Exhaustive `match` 上。
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(tag = "kind", content = "id", rename_all = "snake_case")]
pub enum PlayableId {
    /// 本机资料库里的真实曲目（`id > 0`）。
    LibraryTrack(LibraryTrackId),
    /// 网络电台合成 ID（`-1 ..= -(2^40 - 1)`）。
    RadioStation(RadioStationId),
    /// 播客单集合成 ID（`-(2^40 + id)`，`id > 0`）。
    PodcastEpisode(PodcastEpisodeId),
    /// 远端 / 临时会话媒体合成 ID（`-(2^50 + id)`，`id > 0`）。
    ConnectMedia(ConnectMediaId),
    /// 非法或保留边界 ID（如 `0`、`-2^40`、`-2^50`、`i64::MIN`）。
    Invalid(i64),
}

impl PlayableId {
    /// 按唯一权威规则将 [`TrackId`] 归类为 [`PlayableId`]。
    pub fn from_track_id(track_id: TrackId) -> Self {
        if let Some(lib_id) = LibraryTrackId::from_track_id(track_id) {
            return Self::LibraryTrack(lib_id);
        }
        if let Some(station_id) = RadioStationId::from_track_id(track_id) {
            return Self::RadioStation(station_id);
        }
        if let Some(episode_id) = PodcastEpisodeId::from_track_id(track_id) {
            return Self::PodcastEpisode(episode_id);
        }
        if let Some(media_id) = ConnectMediaId::from_track_id(track_id) {
            return Self::ConnectMedia(media_id);
        }
        Self::Invalid(track_id.0)
    }

    /// 还原为播放队列使用的 [`TrackId`]。
    pub fn track_id(self) -> TrackId {
        match self {
            Self::LibraryTrack(id) => id.track_id(),
            Self::RadioStation(id) => id.track_id(),
            Self::PodcastEpisode(id) => id.track_id(),
            Self::ConnectMedia(id) => id.track_id(),
            Self::Invalid(raw) => TrackId(raw),
        }
    }

    /// 若为本机资料库曲目则返回 [`LibraryTrackId`]，否则返回 `None`。
    pub const fn as_library_track(self) -> Option<LibraryTrackId> {
        match self {
            Self::LibraryTrack(id) => Some(id),
            Self::RadioStation(_)
            | Self::PodcastEpisode(_)
            | Self::ConnectMedia(_)
            | Self::Invalid(_) => None,
        }
    }

    /// 是否为本机资料库曲目。
    pub const fn is_library_track(self) -> bool {
        matches!(self, Self::LibraryTrack(_))
    }

    /// 是否为合法的负数合成播放项（电台 / 播客单集 / 远端或临时媒体）。
    pub const fn is_synthetic(self) -> bool {
        matches!(
            self,
            Self::RadioStation(_) | Self::PodcastEpisode(_) | Self::ConnectMedia(_)
        )
    }

    /// 可读类型标签，供错误提示与日志使用。
    pub const fn label(self) -> &'static str {
        match self {
            Self::LibraryTrack(_) => "资料库曲目",
            Self::RadioStation(_) => "网络电台",
            Self::PodcastEpisode(_) => "播客单集",
            Self::ConnectMedia(_) => "临时/远端播放条目",
            Self::Invalid(_) => "无效曲目条目",
        }
    }
}

impl From<TrackId> for PlayableId {
    fn from(id: TrackId) -> Self {
        Self::from_track_id(id)
    }
}

impl From<PlayableId> for TrackId {
    fn from(id: PlayableId) -> Self {
        id.track_id()
    }
}

impl TrackId {
    /// 将本 ID 归类为强类型 [`PlayableId`]。
    pub fn classify(self) -> PlayableId {
        PlayableId::from_track_id(self)
    }

    /// 仅当指向资料库真实曲目时返回 [`LibraryTrackId`]。
    pub fn as_library_track(self) -> Option<LibraryTrackId> {
        self.classify().as_library_track()
    }

    /// 校验当前 ID 必须指向资料库真实曲目；对电台、播客、临时/远端或非法 ID 统一返回
    /// `ErrorCode::Unsupported`，避免落入 SQLite 外键错误或误报 `NotFound`。
    pub fn require_library_track(self, action_desc: &str) -> Result<LibraryTrackId> {
        match self.classify() {
            PlayableId::LibraryTrack(id) => Ok(id),
            other => Err(LekisError::unsupported(format!(
                "{}不支持{}",
                other.label(),
                action_desc
            ))),
        }
    }
}

/// 不在资料库中持久化的临时 / 会话级媒体类别。
///
/// 用于在运行时显式标识每条合成 `ConnectMediaId` 媒体的来源，取代散落的
/// `"copy:"` / `"vfs:"` / `"drop:"` / `"dlna:"` 字符串前缀硬编码判断。
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum EphemeralMediaKind {
    /// 「重复歌曲」页直接试听的单个文件副本（`copy:`）。
    TrackCopy,
    /// 未扫描入库的文件系统路径直接流式播放（`vfs:`）。
    UnindexedVfs,
    /// 桌面拖放或系统打开的本机临时音频文件（`drop:`）。
    DroppedFile,
    /// DLNA / UPnP 接收端推送的临时流（`dlna:`）。
    DlnaCast,
    /// Lekis Connect 多设备接力传入的远端曲目（`connect:`）。
    ConnectPeer,
}

impl EphemeralMediaKind {
    /// 该临时媒体类别对应的规范 UID 前缀（含冒号）。
    pub const fn uid_prefix(self) -> &'static str {
        match self {
            Self::TrackCopy => "copy:",
            Self::UnindexedVfs => "vfs:",
            Self::DroppedFile => "drop:",
            Self::DlnaCast => "dlna:",
            Self::ConnectPeer => "connect:",
        }
    }

    /// 从合成 UID 前缀识别临时媒体类别；非临时 UID（如 `mb:` / `ac:` / `h:`）返回 `None`。
    pub fn from_uid_prefix(uid: &str) -> Option<Self> {
        let (prefix, _) = uid.split_once(':')?;
        match prefix {
            "copy" => Some(Self::TrackCopy),
            "vfs" => Some(Self::UnindexedVfs),
            "drop" => Some(Self::DroppedFile),
            "dlna" => Some(Self::DlnaCast),
            "connect" => Some(Self::ConnectPeer),
            _ => None,
        }
    }

    /// 可读类别名称，供错误消息与日志输出使用。
    pub const fn label(self) -> &'static str {
        match self {
            Self::TrackCopy => "重复曲目试听副本",
            Self::UnindexedVfs => "未入库文件系统条目",
            Self::DroppedFile => "拖放临时文件",
            Self::DlnaCast => "DLNA 投屏流",
            Self::ConnectPeer => "多设备接力远端曲目",
        }
    }
}

/// [`TrackUid`] 的归类结果：区分可持久化资料库曲目与各类合成/临时播放项 UID。
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum TrackUidKind {
    /// 资料库可持久化曲目 UID（`mb:` / `ac:` / `h:` 等）。
    Catalog,
    /// 网络电台合成 UID（`radio:`）。
    RadioStation,
    /// 播客单集合成 UID（`podcast:`）。
    PodcastEpisode,
    /// 临时 / 会话级媒体 UID。
    Ephemeral(EphemeralMediaKind),
}

impl PodcastEpisodeId {
    /// 单集在播放队列里使用的合成曲目 ID。
    pub fn track_id(self) -> TrackId {
        TrackId(-(PODCAST_EPISODE_TRACK_OFFSET + self.0))
    }

    /// 从合成曲目 ID 还原单集 ID；其他曲目返回 `None`。
    pub fn from_track_id(track_id: TrackId) -> Option<Self> {
        if !(track_id.0 <= -PODCAST_EPISODE_TRACK_OFFSET
            && track_id.0 > -CONNECT_MEDIA_TRACK_OFFSET)
        {
            return None;
        }
        track_id
            .0
            .checked_neg()
            .and_then(|n| n.checked_sub(PODCAST_EPISODE_TRACK_OFFSET))
            .filter(|&id| id > 0)
            .map(Self)
    }
}

/// 「在其他设备上播放」收到的远端曲目合成 `TrackId` 的偏移量（`-(2^50 + n)`）。
///
/// 这些曲目不在本机资料库里（同一音源上的路径、或者控制端推过来的局域网流），
/// 元数据只存在内存里，重启后失效。单集占用 `-(2^40 ..2^50)`，互不重叠。
pub const CONNECT_MEDIA_TRACK_OFFSET: i64 = 1 << 50;

/// 远端曲目的本机临时编号（见 [`CONNECT_MEDIA_TRACK_OFFSET`]）。
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, PartialOrd, Ord, Serialize, Deserialize)]
pub struct ConnectMediaId(pub i64);

impl ConnectMediaId {
    /// 在播放队列里使用的合成曲目 ID。
    pub fn track_id(self) -> TrackId {
        TrackId(-(CONNECT_MEDIA_TRACK_OFFSET + self.0))
    }

    /// 从合成曲目 ID 还原；其他曲目返回 `None`。
    pub fn from_track_id(track_id: TrackId) -> Option<Self> {
        if track_id.0 > -CONNECT_MEDIA_TRACK_OFFSET {
            return None;
        }
        track_id
            .0
            .checked_neg()
            .and_then(|n| n.checked_sub(CONNECT_MEDIA_TRACK_OFFSET))
            .filter(|&id| id > 0)
            .map(Self)
    }
}

impl RadioStationId {
    /// 电台在播放队列里使用的合成曲目 ID。
    ///
    /// 用负数避开资料库自增的 `track.id`（永远为正），这样播放引擎、队列和
    /// 「正在播放」界面都不用为电台单独开一条路径。
    pub fn track_id(self) -> TrackId {
        TrackId(-self.0)
    }

    /// 从合成曲目 ID 还原电台 ID；普通曲目返回 `None`。
    pub fn from_track_id(track_id: TrackId) -> Option<Self> {
        if !(track_id.0 < 0 && track_id.0 > -PODCAST_EPISODE_TRACK_OFFSET) {
            return None;
        }
        track_id.0.checked_neg().map(Self)
    }
}

/// 跨设备、跨源稳定的曲目身份。
///
/// 生成优先级：`mb:<MusicBrainz 录音 ID>` > `ac:<AcoustID>` >
/// `h:<规范化的 艺人+标题+专辑+时长(取整到 2 秒) 的哈希>`。
/// 同步日志、歌单、播放历史里引用曲目时**必须**用它。
#[derive(Debug, Clone, PartialEq, Eq, Hash, PartialOrd, Ord, Serialize, Deserialize)]
#[serde(transparent)]
pub struct TrackUid(pub String);

impl TrackUid {
    /// 由 MusicBrainz 录音 ID 生成。
    pub fn from_mbid(mbid: &str) -> Self {
        Self(format!("mb:{}", mbid.to_ascii_lowercase()))
    }

    /// 由 AcoustID 生成。
    pub fn from_acoustid(id: &str) -> Self {
        Self(format!("ac:{}", id.to_ascii_lowercase()))
    }

    /// 由元数据哈希生成（哈希由调用方计算，这里只负责加前缀）。
    pub fn from_meta_hash(hex: &str) -> Self {
        Self(format!("h:{hex}"))
    }

    /// 没有 MBID / AcoustID 时，用元数据生成稳定 ID。
    ///
    /// 规范化：小写、折叠空白；时长取整到 2 秒，吸收不同编码之间的细微差异。
    /// 哈希用 FNV-1a 64 位——**算法和规范化规则一旦发布就不能改**，否则所有设备上的 ID 都会变。
    pub fn from_metadata(artist: &str, title: &str, album: &str, duration_ms: u64) -> Self {
        fn norm(s: &str) -> String {
            s.split_whitespace()
                .collect::<Vec<_>>()
                .join(" ")
                .to_lowercase()
        }
        let key = format!(
            "{}\u{1f}{}\u{1f}{}\u{1f}{}",
            norm(artist),
            norm(title),
            norm(album),
            (duration_ms + 1000) / 2000
        );
        let mut hash: u64 = 0xcbf2_9ce4_8422_2325;
        for byte in key.as_bytes() {
            hash ^= u64::from(*byte);
            hash = hash.wrapping_mul(0x0100_0000_01b3);
        }
        Self::from_meta_hash(&format!("{hash:016x}"))
    }

    /// 识别一个原始 UID 字符串是否属于可持久化资料库曲目，还是电台 / 播客 / 临时媒体。
    pub fn classify_str(uid: &str) -> TrackUidKind {
        if let Some(kind) = EphemeralMediaKind::from_uid_prefix(uid) {
            return TrackUidKind::Ephemeral(kind);
        }
        match uid.split_once(':').map(|(prefix, _)| prefix) {
            Some("radio") => TrackUidKind::RadioStation,
            Some("podcast") => TrackUidKind::PodcastEpisode,
            _ => TrackUidKind::Catalog,
        }
    }

    /// 归类当前 `TrackUid`。
    pub fn classify(&self) -> TrackUidKind {
        Self::classify_str(&self.0)
    }

    /// 若当前 `TrackUid` 表示临时 / 会话级媒体，返回对应的 [`EphemeralMediaKind`]。
    pub fn ephemeral_kind(&self) -> Option<EphemeralMediaKind> {
        EphemeralMediaKind::from_uid_prefix(&self.0)
    }

    /// 是否属于可写入歌单与同步日志的资料库曲目 UID。
    pub fn is_catalog_str(uid: &str) -> bool {
        matches!(Self::classify_str(uid), TrackUidKind::Catalog)
    }

    /// 校验 `uid` 必须为资料库曲目 UID；对临时/电台/播客合成 UID 统一返回 `ErrorCode::Unsupported`。
    pub fn require_catalog_str(uid: &str, action_desc: &str) -> Result<()> {
        match Self::classify_str(uid) {
            TrackUidKind::Catalog => Ok(()),
            TrackUidKind::RadioStation => Err(LekisError::unsupported(format!(
                "网络电台不在资料库中，无法{action_desc}"
            ))),
            TrackUidKind::PodcastEpisode => Err(LekisError::unsupported(format!(
                "播客单集不在资料库中，无法{action_desc}"
            ))),
            TrackUidKind::Ephemeral(kind) => Err(LekisError::unsupported(format!(
                "{}不在资料库中，无法{action_desc}",
                kind.label()
            ))),
        }
    }

    /// 校验当前 `TrackUid` 必须为资料库曲目 UID。
    pub fn require_catalog(&self, action_desc: &str) -> Result<()> {
        Self::require_catalog_str(&self.0, action_desc)
    }
}

/// 设备 ID（首次启动时生成，存在本机数据目录）。
#[derive(Debug, Clone, PartialEq, Eq, Hash, PartialOrd, Ord, Serialize, Deserialize)]
#[serde(transparent)]
pub struct DeviceId(pub String);

impl DeviceId {
    /// 生成一个新的设备 ID（UUIDv7，带时间顺序）。
    pub fn generate() -> Self {
        Self(uuid::Uuid::now_v7().to_string())
    }
}

/// 插件 ID（反向域名格式，例如 `com.example.lrclib`）。
#[derive(Debug, Clone, PartialEq, Eq, Hash, PartialOrd, Ord, Serialize, Deserialize)]
#[serde(transparent)]
pub struct PluginId(pub String);

impl fmt::Display for TrackUid {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(&self.0)
    }
}

impl fmt::Display for DeviceId {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(&self.0)
    }
}

impl fmt::Display for PluginId {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(&self.0)
    }
}

#[cfg(test)]
#[allow(clippy::unwrap_used)]
mod tests {
    use super::*;

    #[test]
    fn podcast_episode_track_id_does_not_collide_with_radio() {
        let episode = PodcastEpisodeId(7);
        let track = episode.track_id();
        assert!(track.0 < 0);
        assert_eq!(PodcastEpisodeId::from_track_id(track), Some(episode));
        assert_eq!(RadioStationId::from_track_id(track), None);
        assert_eq!(PodcastEpisodeId::from_track_id(TrackId(-7)), None);
        assert_eq!(PodcastEpisodeId::from_track_id(TrackId(7)), None);
    }

    #[test]
    fn connect_media_ids_do_not_overlap_podcasts() {
        let media = ConnectMediaId(3);
        let track = media.track_id();
        assert_eq!(ConnectMediaId::from_track_id(track), Some(media));
        assert_eq!(PodcastEpisodeId::from_track_id(track), None);
        assert_eq!(RadioStationId::from_track_id(track), None);
        let episode = PodcastEpisodeId(3).track_id();
        assert_eq!(ConnectMediaId::from_track_id(episode), None);
    }

    #[test]
    fn radio_track_id_is_negative_and_roundtrips() {
        let station = RadioStationId(7);
        assert_eq!(station.track_id(), TrackId(-7));
        assert_eq!(RadioStationId::from_track_id(TrackId(-7)), Some(station));
        assert_eq!(RadioStationId::from_track_id(TrackId(7)), None);
    }

    #[test]
    fn metadata_uid_is_stable_and_normalized() {
        let a = TrackUid::from_metadata("Jay  Chou", "晴天", "叶惠美", 269_400);
        let b = TrackUid::from_metadata("jay chou", "晴天", "叶惠美", 269_900);
        assert_eq!(a, b);
        assert!(a.0.starts_with("h:"));
        // 固定值：防止有人无意中改了算法。
        assert_eq!(
            a,
            TrackUid::from_metadata("JAY CHOU", "晴天", "叶惠美", 269_000)
        );
        // 字面量：TrackUid 会写进同步日志和共享索引，算法一旦改变，所有设备的数据都会对不上。
        // 如果这条断言失败，说明你改了算法——这需要一个 ADR 和迁移方案，而不是改这个值。
        assert_eq!(a.0, "h:47f8b2199bcdc0d5");
    }

    #[test]
    fn playable_id_classifies_all_ranges_and_boundary_invalids() {
        let lib = TrackId(42);
        assert_eq!(lib.classify(), PlayableId::LibraryTrack(LibraryTrackId(42)));
        assert_eq!(lib.as_library_track(), Some(LibraryTrackId(42)));
        assert_eq!(
            lib.require_library_track("评分").unwrap(),
            LibraryTrackId(42)
        );
        assert_eq!(PlayableId::LibraryTrack(LibraryTrackId(42)).track_id(), lib);

        let radio = RadioStationId(9).track_id();
        assert_eq!(
            radio.classify(),
            PlayableId::RadioStation(RadioStationId(9))
        );
        assert_eq!(radio.as_library_track(), None);
        assert_eq!(
            radio.require_library_track("评分").unwrap_err().code,
            crate::ErrorCode::Unsupported
        );

        let podcast = PodcastEpisodeId(11).track_id();
        assert_eq!(
            podcast.classify(),
            PlayableId::PodcastEpisode(PodcastEpisodeId(11))
        );
        assert_eq!(podcast.as_library_track(), None);
        assert_eq!(
            podcast.require_library_track("编辑歌词").unwrap_err().code,
            crate::ErrorCode::Unsupported
        );

        let connect = ConnectMediaId(5).track_id();
        assert_eq!(
            connect.classify(),
            PlayableId::ConnectMedia(ConnectMediaId(5))
        );
        assert_eq!(connect.as_library_track(), None);
        assert_eq!(
            connect.require_library_track("编辑标签").unwrap_err().code,
            crate::ErrorCode::Unsupported
        );

        // 边界非法值（含 0、偏移零点、i64::MIN）均安全落入 Invalid 且不溢出。
        for raw in [
            0,
            -PODCAST_EPISODE_TRACK_OFFSET,
            -CONNECT_MEDIA_TRACK_OFFSET,
            i64::MIN,
        ] {
            let tid = TrackId(raw);
            assert_eq!(tid.classify(), PlayableId::Invalid(raw));
            assert_eq!(tid.as_library_track(), None);
            assert_eq!(
                tid.require_library_track("评分").unwrap_err().code,
                crate::ErrorCode::Unsupported
            );
        }
    }

    #[test]
    fn ephemeral_media_kind_and_track_uid_classification_cover_every_variant() {
        let cases = [
            ("copy:1:2:foo.flac", EphemeralMediaKind::TrackCopy),
            ("vfs:3:sub/a.mp3", EphemeralMediaKind::UnindexedVfs),
            ("drop:/tmp/a.wav", EphemeralMediaKind::DroppedFile),
            ("dlna:http://127.0.0.1/a.flac", EphemeralMediaKind::DlnaCast),
            ("connect:peer-1:track", EphemeralMediaKind::ConnectPeer),
        ];
        for (uid, expected) in cases {
            assert_eq!(EphemeralMediaKind::from_uid_prefix(uid), Some(expected));
            assert!(uid.starts_with(expected.uid_prefix()));
            assert_eq!(
                TrackUid::classify_str(uid),
                TrackUidKind::Ephemeral(expected)
            );
            assert!(!TrackUid::is_catalog_str(uid));
            assert_eq!(
                TrackUid::require_catalog_str(uid, "添加到歌单")
                    .unwrap_err()
                    .code,
                crate::ErrorCode::Unsupported
            );
        }

        assert_eq!(
            TrackUid::classify_str("radio:42"),
            TrackUidKind::RadioStation
        );
        assert_eq!(
            TrackUid::classify_str("podcast:guid-1"),
            TrackUidKind::PodcastEpisode
        );
        assert_eq!(
            TrackUid::require_catalog_str("radio:42", "添加到歌单")
                .unwrap_err()
                .code,
            crate::ErrorCode::Unsupported
        );
        assert_eq!(
            TrackUid::require_catalog_str("podcast:guid-1", "添加到歌单")
                .unwrap_err()
                .code,
            crate::ErrorCode::Unsupported
        );

        for catalog_uid in [
            "mb:550e8400-e29b-41d4-a716-446655440000",
            "ac:abc123",
            "h:47f8b2199bcdc0d5",
        ] {
            assert_eq!(EphemeralMediaKind::from_uid_prefix(catalog_uid), None);
            assert_eq!(TrackUid::classify_str(catalog_uid), TrackUidKind::Catalog);
            assert!(TrackUid::is_catalog_str(catalog_uid));
            assert!(TrackUid::require_catalog_str(catalog_uid, "添加到歌单").is_ok());
        }
    }
}
