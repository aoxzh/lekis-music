//! Jellyfin 风格的元数据提供方注册表、优先级/开关、熔断器与用户自定义 HTTP API 管理。

use crate::platform::CredentialStore;
use lekis_enrich::bangumi::BangumiArtwork;
use lekis_enrich::custom_api::{
    custom_api_credential_ref, validate_custom_api_config, CustomApiKind, CustomArtworkApiProvider,
    CustomEnrichApiConfig, CustomLyricsApiProvider,
};
use lekis_enrich::providers::{AmllLyrics, CoverArtArchive, ITunes, Lrclib};
use lekis_enrich::providers_extra::{
    DeezerArtwork, KugouLyrics, LyricsOvh, MusicBrainzCoverArt, NetEaseArtwork, NetEaseLyrics,
    VocaDbArtwork,
};
use lekis_enrich::providers_more::{
    DiscogsArtwork, FanartTvArtwork, KugouArtwork, KuwoLyrics, LastFmArtwork, MusixmatchLyrics,
    QqMusicArtwork, TheAudioDbArtwork, VocaDbLyrics,
};
use lekis_enrich::throttle::CircuitBreaker;
use lekis_enrich::{ArtworkProvider, LyricsProvider, QqLyrics, TrackHint};
use lekis_library::Library;
use lekis_types::{ErrorCode, LekisError, Result};
use std::collections::{HashMap, HashSet};
use std::sync::{Arc, Mutex};
use std::time::Instant;

/// 专辑封面提供方顺序设置键（JSON 字符串数组）。
pub const SETTING_ARTWORK_ORDER: &str = "enrich.artwork_providers.order";
/// 禁用的专辑封面提供方设置键（JSON 字符串数组）。
pub const SETTING_ARTWORK_DISABLED: &str = "enrich.artwork_providers.disabled";
/// 歌词提供方顺序设置键（JSON 字符串数组）。
pub const SETTING_LYRICS_ORDER: &str = "enrich.lyrics_providers.order";
/// 禁用的歌词提供方设置键（JSON 字符串数组）。
pub const SETTING_LYRICS_DISABLED: &str = "enrich.lyrics_providers.disabled";
/// 用户自定义 HTTP API 列表设置键（仅存非敏感元数据 JSON，密钥存加密凭据库）。
pub const SETTING_CUSTOM_APIS: &str = "enrich.custom_apis";
/// 可选自定义 LRCLIB 镜像地址设置键。
pub const SETTING_LRCLIB_BASE_URL: &str = "enrich.lrclib_base_url";
/// NAS 扫描是否每专辑抽首曲提取内嵌封面（`"true"` / `"false"`，默认开启）。
pub const SETTING_NAS_EMBEDDED_ARTWORK: &str = "scan.nas_embedded_artwork";

/// 内置需 Key 提供方对应的凭据引用键。
pub fn builtin_provider_credential_ref(provider_id: &str) -> Option<&'static str> {
    match provider_id {
        "lastfm" => Some("enrich.api_key.lastfm"),
        "discogs" => Some("enrich.api_key.discogs"),
        "fanarttv" => Some("enrich.api_key.fanarttv"),
        "theaudiodb" => Some("enrich.api_key.theaudiodb"),
        "musixmatch" => Some("enrich.api_key.musixmatch"),
        _ => None,
    }
}

/// 一条内置提供方的静态规格。
struct BuiltinSpec {
    id: &'static str,
    name: &'static str,
    kind: &'static str,
    tier: u8,
    requires_key: bool,
    optional_key: bool,
    description: &'static str,
}

const BUILTIN_ARTWORK_SPECS: &[BuiltinSpec] = &[
    BuiltinSpec {
        id: "coverartarchive",
        name: "Cover Art Archive (MBID)",
        kind: "artwork",
        tier: 0,
        requires_key: false,
        optional_key: false,
        description: "按 MusicBrainz Release MBID 精确获取正面封面",
    },
    BuiltinSpec {
        id: "qqmusic",
        name: "QQ 音乐",
        kind: "artwork",
        tier: 1,
        requires_key: false,
        optional_key: false,
        description: "免 Key，800×800 专辑封面，华语/日韩/ACG 响应极快",
    },
    BuiltinSpec {
        id: "netease",
        name: "网易云音乐",
        kind: "artwork",
        tier: 1,
        requires_key: false,
        optional_key: false,
        description: "免 Key，1000×1000 专辑封面，华语/日语/独立音乐覆盖广",
    },
    BuiltinSpec {
        id: "deezer",
        name: "Deezer",
        kind: "artwork",
        tier: 1,
        requires_key: false,
        optional_key: false,
        description: "免 Key，1000×1000 高清封面，欧美/日韩覆盖广",
    },
    BuiltinSpec {
        id: "kugou",
        name: "酷狗音乐",
        kind: "artwork",
        tier: 1,
        requires_key: false,
        optional_key: false,
        description: "免 Key，国内直连快，华语/流行/翻唱覆盖广",
    },
    BuiltinSpec {
        id: "theaudiodb",
        name: "TheAudioDB",
        kind: "artwork",
        tier: 1,
        requires_key: false,
        optional_key: true,
        description: "Jellyfin 常用开源音乐库，默认免 Key（可填私有 API Key 提额）",
    },
    BuiltinSpec {
        id: "itunes",
        name: "iTunes / Apple Store",
        kind: "artwork",
        tier: 2,
        requires_key: false,
        optional_key: false,
        description: "免 Key，含日区动漫 OST 检索，600×600 封面（官方限速 20 次/分）",
    },
    BuiltinSpec {
        id: "lastfm",
        name: "Last.fm",
        kind: "artwork",
        tier: 2,
        requires_key: true,
        optional_key: false,
        description: "需用户 API Key，欧美/独立/摇滚专辑资料丰富",
    },
    BuiltinSpec {
        id: "discogs",
        name: "Discogs",
        kind: "artwork",
        tier: 2,
        requires_key: true,
        optional_key: false,
        description: "需用户 Personal Token，黑胶/CD/古典与冷门实体发行极强",
    },
    BuiltinSpec {
        id: "fanarttv",
        name: "fanart.tv",
        kind: "artwork",
        tier: 2,
        requires_key: true,
        optional_key: false,
        description: "需用户 API Key（Jellyfin 标配），按 MBID 获取 1000×1000 高清封面",
    },
    BuiltinSpec {
        id: "musicbrainz",
        name: "MusicBrainz + CAA",
        kind: "artwork",
        tier: 2,
        requires_key: false,
        optional_key: false,
        description: "免 Key，无本地 MBID 时检索 Release 并拉取 Cover Art Archive",
    },
    BuiltinSpec {
        id: "vocadb",
        name: "VocaDB",
        kind: "artwork",
        tier: 2,
        requires_key: false,
        optional_key: false,
        description: "免 Key，Vocaloid / 同人 / 日语 ACG 独立专辑封面",
    },
    BuiltinSpec {
        id: "bangumi",
        name: "Bangumi 番组计划",
        kind: "artwork",
        tier: 2,
        requires_key: false,
        optional_key: false,
        description: "免 Key，ACG 专辑封面兜底（仅进入待确认队列）",
    },
];

const BUILTIN_LYRICS_SPECS: &[BuiltinSpec] = &[
    BuiltinSpec {
        id: "amll",
        name: "AMLL TTML",
        kind: "lyrics",
        tier: 0,
        requires_key: false,
        optional_key: false,
        description: "免 Key，逐字 TTML 歌词数据库",
    },
    BuiltinSpec {
        id: "lrclib",
        name: "LRCLIB",
        kind: "lyrics",
        tier: 0,
        requires_key: false,
        optional_key: false,
        description: "免 Key，开放逐行同步 LRC（支持配置自定义镜像地址）",
    },
    BuiltinSpec {
        id: "netease",
        name: "网易云音乐",
        kind: "lyrics",
        tier: 1,
        requires_key: false,
        optional_key: false,
        description: "免 Key，逐行同步 LRC 并自动合并中文翻译",
    },
    BuiltinSpec {
        id: "qqmusic",
        name: "QQ 音乐",
        kind: "lyrics",
        tier: 1,
        requires_key: false,
        optional_key: false,
        description: "免 Key，华语/日韩同步歌词覆盖广",
    },
    BuiltinSpec {
        id: "kugou",
        name: "酷狗音乐",
        kind: "lyrics",
        tier: 1,
        requires_key: false,
        optional_key: false,
        description: "免 Key，国内直连快，逐行 LRC 同步歌词",
    },
    BuiltinSpec {
        id: "kuwo",
        name: "酷我音乐",
        kind: "lyrics",
        tier: 1,
        requires_key: false,
        optional_key: false,
        description: "免 Key，补充华语与流行同步 LRC",
    },
    BuiltinSpec {
        id: "vocadb",
        name: "VocaDB",
        kind: "lyrics",
        tier: 2,
        requires_key: false,
        optional_key: false,
        description: "免 Key，Vocaloid / 日语同人 / ACG 原文歌词",
    },
    BuiltinSpec {
        id: "musixmatch",
        name: "Musixmatch",
        kind: "lyrics",
        tier: 2,
        requires_key: true,
        optional_key: false,
        description: "需用户 API Key，官方全球歌词匹配接口",
    },
    BuiltinSpec {
        id: "lyrics.ovh",
        name: "Lyrics.ovh",
        kind: "lyrics",
        tier: 2,
        requires_key: false,
        optional_key: false,
        description: "免 Key，欧美纯文本歌词兜底",
    },
];

/// 提供方状态快照（供设置页展示开关、优先级、API Key 与熔断状态）。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct EnrichProviderInfo {
    /// 稳定 ID（内置如 `qqmusic`、`discogs`；自定义如 `custom:my_api`）。
    pub id: String,
    /// 显示名称。
    pub name: String,
    /// `"artwork"` 或 `"lyrics"`。
    pub kind: String,
    /// 当前是否启用。
    pub enabled: bool,
    /// 优先级序号（越小越优先）。
    pub priority: u32,
    /// 是否必须配置 API Key 才会参与补全。
    pub requires_key: bool,
    /// 是否支持可选 API Key（免 Key 也能用）。
    pub optional_key: bool,
    /// 当前加密凭据库中是否已保存密钥。
    pub has_key: bool,
    /// 当前熔断器是否处于打开冷却状态。
    pub circuit_open: bool,
    /// 是否为用户自定义 HTTP API 源。
    pub is_custom: bool,
    /// 简要说明。
    pub description: String,
}

/// 单次提供方连通性 / 匹配测试结果。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct EnrichProviderTestResult {
    /// 提供方 ID。
    pub provider_id: String,
    /// `"artwork"` 或 `"lyrics"`。
    pub kind: String,
    /// 请求是否成功执行（即使 0 命中也为 `true`，便于区分网络错和无匹配）。
    pub ok: bool,
    /// 实际耗时（毫秒）。
    pub elapsed_ms: u64,
    /// 返回的候选数量。
    pub match_count: u32,
    /// 命中的首条预览（封面 URL 或歌词前几行片段）。
    pub preview: Option<String>,
    /// 错误摘要（失败时非空）。
    pub error: Option<String>,
}

type CachedArtworkMap = Mutex<HashMap<String, (String, Arc<dyn ArtworkProvider>)>>;
type CachedLyricsMap = Mutex<HashMap<String, (String, Arc<dyn LyricsProvider>)>>;

/// 进程内常驻的提供方池与熔断器注册表。
pub(crate) struct ProviderRegistry {
    builtin_artwork: HashMap<String, Arc<dyn ArtworkProvider>>,
    builtin_lyrics: HashMap<String, Arc<dyn LyricsProvider>>,
    dynamic_artwork: CachedArtworkMap,
    dynamic_lyrics: CachedLyricsMap,
    breakers: Mutex<HashMap<String, Arc<CircuitBreaker>>>,
}

impl ProviderRegistry {
    /// 构造所有内置免 Key 提供方实例（共享各自的连接池、限速器与内存缓存）。
    pub(crate) fn new() -> Self {
        let mut builtin_artwork: HashMap<String, Arc<dyn ArtworkProvider>> = HashMap::new();
        if let Ok(p) = CoverArtArchive::new() {
            builtin_artwork.insert("coverartarchive".into(), Arc::new(p));
        }
        if let Ok(p) = QqMusicArtwork::new() {
            builtin_artwork.insert("qqmusic".into(), Arc::new(p));
        }
        if let Ok(p) = NetEaseArtwork::new() {
            builtin_artwork.insert("netease".into(), Arc::new(p));
        }
        if let Ok(p) = DeezerArtwork::new() {
            builtin_artwork.insert("deezer".into(), Arc::new(p));
        }
        if let Ok(p) = KugouArtwork::new() {
            builtin_artwork.insert("kugou".into(), Arc::new(p));
        }
        if let Ok(p) = TheAudioDbArtwork::new() {
            builtin_artwork.insert("theaudiodb".into(), Arc::new(p));
        }
        if let Ok(p) = ITunes::new() {
            builtin_artwork.insert("itunes".into(), Arc::new(p));
        }
        if let Ok(p) = MusicBrainzCoverArt::new() {
            builtin_artwork.insert("musicbrainz".into(), Arc::new(p));
        }
        if let Ok(p) = VocaDbArtwork::new() {
            builtin_artwork.insert("vocadb".into(), Arc::new(p));
        }
        if let Ok(p) = BangumiArtwork::new() {
            builtin_artwork.insert("bangumi".into(), Arc::new(p));
        }

        let mut builtin_lyrics: HashMap<String, Arc<dyn LyricsProvider>> = HashMap::new();
        if let Ok(p) = AmllLyrics::new() {
            builtin_lyrics.insert("amll".into(), Arc::new(p));
        }
        if let Ok(p) = Lrclib::new() {
            builtin_lyrics.insert("lrclib".into(), Arc::new(p));
        }
        if let Ok(p) = NetEaseLyrics::new() {
            builtin_lyrics.insert("netease".into(), Arc::new(p));
        }
        if let Ok(p) = QqLyrics::new() {
            builtin_lyrics.insert("qqmusic".into(), Arc::new(p));
        }
        if let Ok(p) = KugouLyrics::new() {
            builtin_lyrics.insert("kugou".into(), Arc::new(p));
        }
        if let Ok(p) = KuwoLyrics::new() {
            builtin_lyrics.insert("kuwo".into(), Arc::new(p));
        }
        if let Ok(p) = VocaDbLyrics::new() {
            builtin_lyrics.insert("vocadb".into(), Arc::new(p));
        }
        if let Ok(p) = LyricsOvh::new() {
            builtin_lyrics.insert("lyrics.ovh".into(), Arc::new(p));
        }

        Self {
            builtin_artwork,
            builtin_lyrics,
            dynamic_artwork: Mutex::new(HashMap::new()),
            dynamic_lyrics: Mutex::new(HashMap::new()),
            breakers: Mutex::new(HashMap::new()),
        }
    }

    /// 获取或创建某个 `(kind, id)` 的熔断器。
    pub(crate) fn breaker_for(&self, kind: &str, id: &str) -> Arc<CircuitBreaker> {
        let key = format!("{kind}:{id}");
        if let Ok(mut map) = self.breakers.lock() {
            return map
                .entry(key)
                .or_insert_with(|| Arc::new(CircuitBreaker::default_policy()))
                .clone();
        }
        Arc::new(CircuitBreaker::default_policy())
    }

    /// 查询某个提供方当前是否被熔断。
    pub(crate) fn is_circuit_open(&self, kind: &str, id: &str) -> bool {
        let key = format!("{kind}:{id}");
        self.breakers
            .lock()
            .ok()
            .and_then(|m| m.get(&key).map(|b| b.is_open()))
            .unwrap_or(false)
    }

    /// 重置所有提供方的熔断器。
    pub(crate) fn reset_circuit_breakers(&self) {
        if let Ok(map) = self.breakers.lock() {
            for breaker in map.values() {
                breaker.reset();
            }
        }
    }

    /// 解析当前生效的封面提供方列表（已按用户优先级排序、过滤禁用与缺 Key 项）。
    ///
    /// 返回 `(provider_id, tier, provider)`，其中 `tier` 供流水线按梯队并发竞速。
    pub(crate) async fn resolve_artwork_chain(
        &self,
        library: &Library,
        credentials: &dyn CredentialStore,
    ) -> Vec<(String, u8, Arc<dyn ArtworkProvider>)> {
        let order = read_string_list(library, SETTING_ARTWORK_ORDER).await;
        let disabled: HashSet<String> = read_string_list(library, SETTING_ARTWORK_DISABLED)
            .await
            .into_iter()
            .collect();
        let custom_apis = load_custom_apis(library).await;

        let mut available: HashMap<String, (u8, Arc<dyn ArtworkProvider>)> = HashMap::new();
        let mut default_order: Vec<String> = Vec::new();

        // 自定义封面源默认优先级最高（Tier 0），用户仍可通过排序调整。
        for cfg in custom_apis
            .into_iter()
            .filter(|c| c.kind == CustomApiKind::Artwork && c.enabled)
        {
            let pid = cfg.provider_id();
            if disabled.contains(&pid) {
                continue;
            }
            let secret = credentials
                .get(&cfg.credential_ref())
                .filter(|s| !s.trim().is_empty());
            if let Some(provider) = self.get_or_build_custom_artwork(&cfg, secret) {
                default_order.push(pid.clone());
                available.insert(pid, (0, provider));
            }
        }

        for spec in BUILTIN_ARTWORK_SPECS {
            if disabled.contains(spec.id) {
                continue;
            }
            if let Some(provider) = self.get_builtin_artwork(spec.id, credentials) {
                default_order.push(spec.id.to_string());
                available.insert(spec.id.to_string(), (spec.tier, provider));
            }
        }

        let ordered_ids = merge_order(&order, &default_order);
        let custom_order_active = !order.is_empty();
        ordered_ids
            .into_iter()
            .enumerate()
            .filter_map(|(idx, id)| {
                let (default_tier, provider) = available.remove(&id)?;
                // 用户显式调整了顺序时，按位置每 3 个一组并发波次；否则沿用内置梯队。
                let tier = if custom_order_active {
                    (idx / 3) as u8
                } else {
                    default_tier
                };
                Some((id, tier, provider))
            })
            .collect()
    }

    /// 解析当前生效的歌词提供方列表（已按用户优先级排序、过滤禁用与缺 Key 项）。
    pub(crate) async fn resolve_lyrics_chain(
        &self,
        library: &Library,
        credentials: &dyn CredentialStore,
    ) -> Vec<(String, Arc<dyn LyricsProvider>)> {
        let order = read_string_list(library, SETTING_LYRICS_ORDER).await;
        let disabled: HashSet<String> = read_string_list(library, SETTING_LYRICS_DISABLED)
            .await
            .into_iter()
            .collect();
        let custom_apis = load_custom_apis(library).await;
        let lrclib_custom = library
            .get_setting(SETTING_LRCLIB_BASE_URL)
            .await
            .ok()
            .flatten()
            .map(|s| s.trim().to_string())
            .filter(|s| !s.is_empty());

        let mut available: HashMap<String, Arc<dyn LyricsProvider>> = HashMap::new();
        let mut default_order: Vec<String> = Vec::new();

        for cfg in custom_apis
            .into_iter()
            .filter(|c| c.kind == CustomApiKind::Lyrics && c.enabled)
        {
            let pid = cfg.provider_id();
            if disabled.contains(&pid) {
                continue;
            }
            let secret = credentials
                .get(&cfg.credential_ref())
                .filter(|s| !s.trim().is_empty());
            if let Some(provider) = self.get_or_build_custom_lyrics(&cfg, secret) {
                default_order.push(pid.clone());
                available.insert(pid, provider);
            }
        }

        for spec in BUILTIN_LYRICS_SPECS {
            if disabled.contains(spec.id) {
                continue;
            }
            if let Some(provider) =
                self.get_builtin_lyrics(spec.id, credentials, lrclib_custom.as_deref())
            {
                default_order.push(spec.id.to_string());
                available.insert(spec.id.to_string(), provider);
            }
        }

        merge_order(&order, &default_order)
            .into_iter()
            .filter_map(|id| available.remove(&id).map(|p| (id, p)))
            .collect()
    }

    /// 列出全部内置 + 自定义提供方的当前状态，供高级设置页展示与排序。
    pub(crate) async fn list_providers_status(
        &self,
        library: &Library,
        credentials: &dyn CredentialStore,
    ) -> Vec<EnrichProviderInfo> {
        let mut out = Vec::new();
        out.extend(
            self.list_kind_status(
                "artwork",
                BUILTIN_ARTWORK_SPECS,
                SETTING_ARTWORK_ORDER,
                SETTING_ARTWORK_DISABLED,
                library,
                credentials,
            )
            .await,
        );
        out.extend(
            self.list_kind_status(
                "lyrics",
                BUILTIN_LYRICS_SPECS,
                SETTING_LYRICS_ORDER,
                SETTING_LYRICS_DISABLED,
                library,
                credentials,
            )
            .await,
        );
        out
    }

    async fn list_kind_status(
        &self,
        kind: &str,
        specs: &[BuiltinSpec],
        order_key: &str,
        disabled_key: &str,
        library: &Library,
        credentials: &dyn CredentialStore,
    ) -> Vec<EnrichProviderInfo> {
        let order = read_string_list(library, order_key).await;
        let disabled: HashSet<String> = read_string_list(library, disabled_key)
            .await
            .into_iter()
            .collect();
        let custom_apis = load_custom_apis(library).await;

        let mut items: HashMap<String, EnrichProviderInfo> = HashMap::new();
        let mut default_order: Vec<String> = Vec::new();

        for cfg in custom_apis.into_iter().filter(|c| c.kind.as_str() == kind) {
            let pid = cfg.provider_id();
            let has_key = credentials
                .get(&cfg.credential_ref())
                .is_some_and(|s| !s.trim().is_empty());
            default_order.push(pid.clone());
            items.insert(
                pid.clone(),
                EnrichProviderInfo {
                    id: pid.clone(),
                    name: cfg.name.clone(),
                    kind: kind.to_string(),
                    enabled: cfg.enabled && !disabled.contains(&pid),
                    priority: 0,
                    requires_key: false,
                    optional_key: true,
                    has_key,
                    circuit_open: self.is_circuit_open(kind, &pid),
                    is_custom: true,
                    description: format!("{} {}", cfg.method.to_uppercase(), cfg.url_template),
                },
            );
        }

        for spec in specs {
            let has_key = builtin_provider_credential_ref(spec.id)
                .and_then(|r| credentials.get(r))
                .is_some_and(|s| !s.trim().is_empty());
            default_order.push(spec.id.to_string());
            items.insert(
                spec.id.to_string(),
                EnrichProviderInfo {
                    id: spec.id.to_string(),
                    name: spec.name.to_string(),
                    kind: spec.kind.to_string(),
                    enabled: !disabled.contains(spec.id),
                    priority: 0,
                    requires_key: spec.requires_key,
                    optional_key: spec.optional_key,
                    has_key,
                    circuit_open: self.is_circuit_open(kind, spec.id),
                    is_custom: false,
                    description: spec.description.to_string(),
                },
            );
        }

        merge_order(&order, &default_order)
            .into_iter()
            .enumerate()
            .filter_map(|(idx, id)| {
                let mut info = items.remove(&id)?;
                info.priority = idx as u32;
                Some(info)
            })
            .collect()
    }

    /// 现场测试指定提供方（内置或自定义），返回耗时、命中数、预览文本或错误详情。
    pub(crate) async fn test_provider(
        &self,
        library: &Library,
        credentials: &dyn CredentialStore,
        provider_id: &str,
        kind: &str,
        hint: TrackHint,
    ) -> EnrichProviderTestResult {
        let started = Instant::now();

        let custom_apis = load_custom_apis(library).await;
        if kind == "artwork" {
            let provider = if let Some(raw_id) = provider_id.strip_prefix("custom:") {
                match custom_apis
                    .into_iter()
                    .find(|c| c.id == raw_id && c.kind == CustomApiKind::Artwork)
                {
                    Some(cfg) => {
                        let secret = credentials
                            .get(&cfg.credential_ref())
                            .filter(|s| !s.trim().is_empty());
                        match CustomArtworkApiProvider::new(cfg, secret) {
                            Ok(p) => Some(Arc::new(p) as Arc<dyn ArtworkProvider>),
                            Err(e) => {
                                return test_err(provider_id, kind, started, e.message);
                            }
                        }
                    }
                    None => None,
                }
            } else {
                self.get_builtin_artwork(provider_id, credentials)
            };

            let Some(provider) = provider else {
                return test_err(
                    provider_id,
                    kind,
                    started,
                    "提供方未配置 API Key 或不存在".into(),
                );
            };
            match tokio::time::timeout(
                std::time::Duration::from_secs(12),
                provider.find_artwork(&hint),
            )
            .await
            {
                Ok(Ok(list)) => {
                    self.breaker_for(kind, provider_id).record_success();
                    EnrichProviderTestResult {
                        provider_id: provider_id.to_string(),
                        kind: kind.to_string(),
                        ok: true,
                        elapsed_ms: started.elapsed().as_millis() as u64,
                        match_count: list.len() as u32,
                        preview: list.first().map(|c| c.payload.url.clone()),
                        error: None,
                    }
                }
                Ok(Err(e)) => test_err(provider_id, kind, started, e.message),
                Err(_) => test_err(provider_id, kind, started, "请求超时（>12 秒）".into()),
            }
        } else {
            let lrclib_custom = library
                .get_setting(SETTING_LRCLIB_BASE_URL)
                .await
                .ok()
                .flatten()
                .map(|s| s.trim().to_string())
                .filter(|s| !s.is_empty());
            let provider = if let Some(raw_id) = provider_id.strip_prefix("custom:") {
                match custom_apis
                    .into_iter()
                    .find(|c| c.id == raw_id && c.kind == CustomApiKind::Lyrics)
                {
                    Some(cfg) => {
                        let secret = credentials
                            .get(&cfg.credential_ref())
                            .filter(|s| !s.trim().is_empty());
                        match CustomLyricsApiProvider::new(cfg, secret) {
                            Ok(p) => Some(Arc::new(p) as Arc<dyn LyricsProvider>),
                            Err(e) => {
                                return test_err(provider_id, kind, started, e.message);
                            }
                        }
                    }
                    None => None,
                }
            } else {
                self.get_builtin_lyrics(provider_id, credentials, lrclib_custom.as_deref())
            };

            let Some(provider) = provider else {
                return test_err(
                    provider_id,
                    kind,
                    started,
                    "提供方未配置 API Key 或不存在".into(),
                );
            };
            match tokio::time::timeout(
                std::time::Duration::from_secs(12),
                provider.find_lyrics(&hint),
            )
            .await
            {
                Ok(Ok(list)) => {
                    self.breaker_for(kind, provider_id).record_success();
                    let preview = list.first().map(|c| {
                        c.payload
                            .content
                            .lines()
                            .take(3)
                            .collect::<Vec<_>>()
                            .join(" / ")
                    });
                    EnrichProviderTestResult {
                        provider_id: provider_id.to_string(),
                        kind: kind.to_string(),
                        ok: true,
                        elapsed_ms: started.elapsed().as_millis() as u64,
                        match_count: list.len() as u32,
                        preview,
                        error: None,
                    }
                }
                Ok(Err(e)) => test_err(provider_id, kind, started, e.message),
                Err(_) => test_err(provider_id, kind, started, "请求超时（>12 秒）".into()),
            }
        }
    }

    fn get_builtin_artwork(
        &self,
        id: &str,
        credentials: &dyn CredentialStore,
    ) -> Option<Arc<dyn ArtworkProvider>> {
        match id {
            "theaudiodb" => {
                if let Some(key) = credentials
                    .get("enrich.api_key.theaudiodb")
                    .filter(|s| !s.trim().is_empty())
                {
                    let fp = fingerprint("theaudiodb", &key);
                    return self.get_or_build_dynamic_artwork("theaudiodb", &fp, || {
                        TheAudioDbArtwork::with_api_key(&key)
                            .ok()
                            .map(|p| Arc::new(p) as Arc<dyn ArtworkProvider>)
                    });
                }
                self.builtin_artwork.get("theaudiodb").cloned()
            }
            "lastfm" => {
                let key = credentials
                    .get("enrich.api_key.lastfm")
                    .filter(|s| !s.trim().is_empty())?;
                let fp = fingerprint("lastfm", &key);
                self.get_or_build_dynamic_artwork("lastfm", &fp, || {
                    LastFmArtwork::new(&key)
                        .ok()
                        .map(|p| Arc::new(p) as Arc<dyn ArtworkProvider>)
                })
            }
            "discogs" => {
                let token = credentials
                    .get("enrich.api_key.discogs")
                    .filter(|s| !s.trim().is_empty())?;
                let fp = fingerprint("discogs", &token);
                self.get_or_build_dynamic_artwork("discogs", &fp, || {
                    DiscogsArtwork::new(&token)
                        .ok()
                        .map(|p| Arc::new(p) as Arc<dyn ArtworkProvider>)
                })
            }
            "fanarttv" => {
                let key = credentials
                    .get("enrich.api_key.fanarttv")
                    .filter(|s| !s.trim().is_empty())?;
                let fp = fingerprint("fanarttv", &key);
                self.get_or_build_dynamic_artwork("fanarttv", &fp, || {
                    FanartTvArtwork::new(&key)
                        .ok()
                        .map(|p| Arc::new(p) as Arc<dyn ArtworkProvider>)
                })
            }
            _ => self.builtin_artwork.get(id).cloned(),
        }
    }

    fn get_builtin_lyrics(
        &self,
        id: &str,
        credentials: &dyn CredentialStore,
        lrclib_custom: Option<&str>,
    ) -> Option<Arc<dyn LyricsProvider>> {
        match id {
            "lrclib" => {
                if let Some(custom_url) = lrclib_custom {
                    let fp = fingerprint("lrclib", custom_url);
                    return self.get_or_build_dynamic_lyrics("lrclib", &fp, || {
                        Lrclib::with_base_url(custom_url)
                            .ok()
                            .map(|p| Arc::new(p) as Arc<dyn LyricsProvider>)
                    });
                }
                self.builtin_lyrics.get("lrclib").cloned()
            }
            "musixmatch" => {
                let key = credentials
                    .get("enrich.api_key.musixmatch")
                    .filter(|s| !s.trim().is_empty())?;
                let fp = fingerprint("musixmatch", &key);
                self.get_or_build_dynamic_lyrics("musixmatch", &fp, || {
                    MusixmatchLyrics::new(&key)
                        .ok()
                        .map(|p| Arc::new(p) as Arc<dyn LyricsProvider>)
                })
            }
            _ => self.builtin_lyrics.get(id).cloned(),
        }
    }

    fn get_or_build_dynamic_artwork<F>(
        &self,
        key: &str,
        fp: &str,
        build: F,
    ) -> Option<Arc<dyn ArtworkProvider>>
    where
        F: FnOnce() -> Option<Arc<dyn ArtworkProvider>>,
    {
        if let Ok(guard) = self.dynamic_artwork.lock() {
            if let Some((cached_fp, provider)) = guard.get(key) {
                if cached_fp == fp {
                    return Some(provider.clone());
                }
            }
        }
        let created = build()?;
        if let Ok(mut guard) = self.dynamic_artwork.lock() {
            guard.insert(key.to_string(), (fp.to_string(), created.clone()));
        }
        Some(created)
    }

    fn get_or_build_dynamic_lyrics<F>(
        &self,
        key: &str,
        fp: &str,
        build: F,
    ) -> Option<Arc<dyn LyricsProvider>>
    where
        F: FnOnce() -> Option<Arc<dyn LyricsProvider>>,
    {
        if let Ok(guard) = self.dynamic_lyrics.lock() {
            if let Some((cached_fp, provider)) = guard.get(key) {
                if cached_fp == fp {
                    return Some(provider.clone());
                }
            }
        }
        let created = build()?;
        if let Ok(mut guard) = self.dynamic_lyrics.lock() {
            guard.insert(key.to_string(), (fp.to_string(), created.clone()));
        }
        Some(created)
    }

    fn get_or_build_custom_artwork(
        &self,
        cfg: &CustomEnrichApiConfig,
        secret: Option<String>,
    ) -> Option<Arc<dyn ArtworkProvider>> {
        let cfg_json = serde_json::to_string(cfg).ok()?;
        let fp = fingerprint(&cfg_json, secret.as_deref().unwrap_or(""));
        let pid = cfg.provider_id();
        self.get_or_build_dynamic_artwork(&pid, &fp, || {
            CustomArtworkApiProvider::new(cfg.clone(), secret)
                .ok()
                .map(|p| Arc::new(p) as Arc<dyn ArtworkProvider>)
        })
    }

    fn get_or_build_custom_lyrics(
        &self,
        cfg: &CustomEnrichApiConfig,
        secret: Option<String>,
    ) -> Option<Arc<dyn LyricsProvider>> {
        let cfg_json = serde_json::to_string(cfg).ok()?;
        let fp = fingerprint(&cfg_json, secret.as_deref().unwrap_or(""));
        let pid = cfg.provider_id();
        self.get_or_build_dynamic_lyrics(&pid, &fp, || {
            CustomLyricsApiProvider::new(cfg.clone(), secret)
                .ok()
                .map(|p| Arc::new(p) as Arc<dyn LyricsProvider>)
        })
    }
}

fn test_err(
    provider_id: &str,
    kind: &str,
    started: Instant,
    error: String,
) -> EnrichProviderTestResult {
    EnrichProviderTestResult {
        provider_id: provider_id.to_string(),
        kind: kind.to_string(),
        ok: false,
        elapsed_ms: started.elapsed().as_millis() as u64,
        match_count: 0,
        preview: None,
        error: Some(error),
    }
}

fn fingerprint(a: &str, b: &str) -> String {
    let mut input = Vec::with_capacity(a.len() + b.len() + 1);
    input.extend_from_slice(a.as_bytes());
    input.push(0x1f);
    input.extend_from_slice(b.as_bytes());
    lekis_enrich::artwork_ingest::hash_bytes(&input)
}

async fn read_string_list(library: &Library, key: &str) -> Vec<String> {
    let raw = library.get_setting(key).await.ok().flatten();
    raw.and_then(|s| serde_json::from_str::<Vec<String>>(&s).ok())
        .unwrap_or_default()
}

fn merge_order(preferred: &[String], defaults: &[String]) -> Vec<String> {
    let mut out = Vec::with_capacity(defaults.len());
    let mut seen = HashSet::new();
    let valid: HashSet<&String> = defaults.iter().collect();
    for id in preferred {
        if valid.contains(id) && seen.insert(id.clone()) {
            out.push(id.clone());
        }
    }
    for id in defaults {
        if seen.insert(id.clone()) {
            out.push(id.clone());
        }
    }
    out
}

/// 读取用户配置的所有自定义 HTTP API（不含明文密钥）。
pub(crate) async fn load_custom_apis(library: &Library) -> Vec<CustomEnrichApiConfig> {
    let raw = library
        .get_setting(SETTING_CUSTOM_APIS)
        .await
        .ok()
        .flatten();
    raw.and_then(|s| serde_json::from_str::<Vec<CustomEnrichApiConfig>>(&s).ok())
        .unwrap_or_default()
}

/// 新增或更新一条自定义 HTTP API；若传入非空 `secret` 则加密写入系统钥匙串。
pub(crate) async fn upsert_custom_api(
    library: &Library,
    credentials: &dyn CredentialStore,
    mut cfg: CustomEnrichApiConfig,
    secret: Option<String>,
) -> Result<CustomEnrichApiConfig> {
    cfg.id = cfg.id.trim().to_string();
    cfg.name = cfg.name.trim().to_string();
    cfg.method = cfg.method.trim().to_ascii_uppercase();
    cfg.url_template = cfg.url_template.trim().to_string();
    cfg.confidence = cfg.confidence.clamp(0.55, 0.95);
    validate_custom_api_config(&cfg)?;

    let mut list = load_custom_apis(library).await;
    if let Some(existing) = list.iter_mut().find(|item| item.id == cfg.id) {
        *existing = cfg.clone();
    } else {
        if list.len() >= 32 {
            return Err(LekisError::invalid("最多支持配置 32 个自定义元数据 API"));
        }
        list.push(cfg.clone());
    }
    let json = serde_json::to_string(&list)
        .map_err(|e| LekisError::internal(format!("序列化自定义元数据 API 失败：{e}")))?;
    library.set_setting(SETTING_CUSTOM_APIS, &json).await?;

    if let Some(sec) = secret {
        let trimmed = sec.trim();
        let cred_ref = custom_api_credential_ref(&cfg.id);
        if trimmed.is_empty() {
            credentials.delete(&cred_ref)?;
        } else {
            credentials.set(&cred_ref, trimmed)?;
        }
    }
    Ok(cfg)
}

/// 删除一条自定义 HTTP API 及其加密密钥。
pub(crate) async fn delete_custom_api(
    library: &Library,
    credentials: &dyn CredentialStore,
    id: &str,
) -> Result<()> {
    let id = id.trim();
    let mut list = load_custom_apis(library).await;
    let before = list.len();
    list.retain(|item| item.id != id);
    if list.len() == before {
        return Err(LekisError::new(
            ErrorCode::NotFound,
            format!("未找到自定义元数据 API：{id}"),
        ));
    }
    let json = serde_json::to_string(&list)
        .map_err(|e| LekisError::internal(format!("序列化自定义元数据 API 失败：{e}")))?;
    library.set_setting(SETTING_CUSTOM_APIS, &json).await?;
    let _ = credentials.delete(&custom_api_credential_ref(id));
    Ok(())
}

/// 保存提供方启停列表与顺序（Jellyfin 风格元数据优先级设置）。
pub(crate) async fn save_provider_prefs(
    library: &Library,
    kind: &str,
    disabled_ids: Vec<String>,
    order_ids: Vec<String>,
) -> Result<()> {
    let (order_key, disabled_key) = match kind {
        "artwork" => (SETTING_ARTWORK_ORDER, SETTING_ARTWORK_DISABLED),
        "lyrics" => (SETTING_LYRICS_ORDER, SETTING_LYRICS_DISABLED),
        _ => return Err(LekisError::invalid("提供方类型必须是 artwork 或 lyrics")),
    };
    let order_json = serde_json::to_string(&order_ids)
        .map_err(|e| LekisError::internal(format!("序列化提供方顺序失败：{e}")))?;
    let disabled_json = serde_json::to_string(&disabled_ids)
        .map_err(|e| LekisError::internal(format!("序列化禁用提供方失败：{e}")))?;
    library.set_setting(order_key, &order_json).await?;
    library.set_setting(disabled_key, &disabled_json).await?;
    Ok(())
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used)]
mod tests {
    use super::*;
    use crate::platform::MemoryCredentialStore;
    use lekis_enrich::custom_api::{CustomApiAuthMode, CustomApiResponseMode};
    use std::collections::BTreeMap;

    async fn temp_lib(tag: &str) -> (std::path::PathBuf, Library) {
        let dir = std::env::temp_dir().join(format!(
            "lekis-enrich-prov-{tag}-{}-{}",
            std::process::id(),
            std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        ));
        std::fs::create_dir_all(&dir).unwrap();
        let lib = Library::open(&dir.join("library.sqlite")).unwrap();
        (dir, lib)
    }

    #[tokio::test]
    async fn keyed_providers_activate_only_when_secret_is_saved() {
        let (dir, lib) = temp_lib("keyed").await;
        let creds = MemoryCredentialStore::default();
        let reg = ProviderRegistry::new();

        let initial = reg.resolve_artwork_chain(&lib, &creds).await;
        let ids: Vec<&str> = initial.iter().map(|(id, _, _)| id.as_str()).collect();
        assert!(ids.contains(&"qqmusic"));
        assert!(ids.contains(&"kugou"));
        assert!(ids.contains(&"theaudiodb"));
        assert!(!ids.contains(&"discogs"));
        assert!(!ids.contains(&"lastfm"));

        creds
            .set(
                builtin_provider_credential_ref("discogs").unwrap(),
                "tok-123",
            )
            .unwrap();
        let after = reg.resolve_artwork_chain(&lib, &creds).await;
        assert!(after.iter().any(|(id, _, _)| id == "discogs"));

        let _ = std::fs::remove_dir_all(dir);
    }

    #[tokio::test]
    async fn custom_http_api_artwork_and_lyrics_roundtrip_and_live_test() {
        let (dir, lib) = temp_lib("custom-api").await;
        let creds = MemoryCredentialStore::default();
        let reg = ProviderRegistry::new();

        let router = axum::Router::new()
            .route(
                "/cover",
                axum::routing::get(|headers: axum::http::HeaderMap| async move {
                    if headers.get("x-api-key").and_then(|v| v.to_str().ok()) != Some("secret-42") {
                        return (
                            axum::http::StatusCode::UNAUTHORIZED,
                            "unauthorized".to_string(),
                        );
                    }
                    (
                        axum::http::StatusCode::OK,
                        r#"{"data":[{"cover":"https://img.example.com/album.jpg"}]}"#.to_string(),
                    )
                }),
            )
            .route(
                "/lyrics",
                axum::routing::get(|| async {
                    r#"{"synced":"[00:05.00]Hello custom lyrics"}"#.to_string()
                }),
            );
        let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
        let base = format!("http://{}", listener.local_addr().unwrap());
        let server = tokio::spawn(async move {
            axum::serve(listener, router).await.unwrap();
        });

        let cover_cfg = CustomEnrichApiConfig {
            id: "my_cover".into(),
            name: "My Cover API".into(),
            kind: CustomApiKind::Artwork,
            enabled: true,
            method: "GET".into(),
            url_template: format!("{base}/cover?album={{album}}&artist={{artist}}"),
            body_template: None,
            auth_mode: CustomApiAuthMode::Header,
            auth_param_name: Some("X-API-Key".into()),
            extra_headers: BTreeMap::new(),
            response_mode: CustomApiResponseMode::JsonPath,
            response_path: Some("data[0].cover".into()),
            confidence: 0.92,
        };
        upsert_custom_api(&lib, &creds, cover_cfg, Some("secret-42".into()))
            .await
            .unwrap();

        let lyric_cfg = CustomEnrichApiConfig {
            id: "my_lyrics".into(),
            name: "My Lyrics API".into(),
            kind: CustomApiKind::Lyrics,
            enabled: true,
            method: "GET".into(),
            url_template: format!("{base}/lyrics?title={{title}}"),
            body_template: None,
            auth_mode: CustomApiAuthMode::None,
            auth_param_name: None,
            extra_headers: BTreeMap::new(),
            response_mode: CustomApiResponseMode::JsonPath,
            response_path: Some("synced,plain".into()),
            confidence: 0.90,
        };
        upsert_custom_api(&lib, &creds, lyric_cfg, None)
            .await
            .unwrap();

        // 确认明文设置表不包含密钥。
        let stored_json = lib.get_setting(SETTING_CUSTOM_APIS).await.unwrap().unwrap();
        assert!(!stored_json.contains("secret-42"));

        let cover_res = reg
            .test_provider(
                &lib,
                &creds,
                "custom:my_cover",
                "artwork",
                TrackHint {
                    title: "晴天".into(),
                    artists: vec!["周杰伦".into()],
                    album: Some("叶惠美".into()),
                    ..Default::default()
                },
            )
            .await;
        assert!(cover_res.ok, "err={:?}", cover_res.error);
        assert_eq!(cover_res.match_count, 1);
        assert_eq!(
            cover_res.preview.as_deref(),
            Some("https://img.example.com/album.jpg")
        );

        let lyric_res = reg
            .test_provider(
                &lib,
                &creds,
                "custom:my_lyrics",
                "lyrics",
                TrackHint {
                    title: "晴天".into(),
                    artists: vec!["周杰伦".into()],
                    ..Default::default()
                },
            )
            .await;
        assert!(lyric_res.ok, "err={:?}", lyric_res.error);
        assert_eq!(lyric_res.match_count, 1);
        assert!(lyric_res
            .preview
            .as_deref()
            .is_some_and(|p| p.contains("Hello custom lyrics")));

        // 禁用与排序偏好生效。
        save_provider_prefs(
            &lib,
            "artwork",
            vec!["bangumi".into()],
            vec!["netease".into(), "qqmusic".into()],
        )
        .await
        .unwrap();
        let chain = reg.resolve_artwork_chain(&lib, &creds).await;
        assert_eq!(chain[0].0, "netease");
        assert!(!chain.iter().any(|(id, _, _)| id == "bangumi"));

        // 删除自定义源后同步清理凭据库。
        delete_custom_api(&lib, &creds, "my_cover").await.unwrap();
        assert!(creds.get(&custom_api_credential_ref("my_cover")).is_none());

        server.abort();
        let _ = std::fs::remove_dir_all(dir);
    }
}
