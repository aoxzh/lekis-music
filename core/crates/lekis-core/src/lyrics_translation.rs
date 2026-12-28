//! AI 歌词翻译协调层与本地 `HY-MT 1.8B` 模型/进程管理（阶段 C1）。
//!
//! - 优先读取 SQLite `lyrics_translation_cache` 永久缓存（命中即可完全离线展示）；
//! - 支持 `ollama`、`openai_compatible` 与按需拉起/空闲卸载的 `hy_mt_local`（`llama-server`）；
//! - API Key 仅从 `PlatformServices::credentials` 读取（引用键 [`TRANSLATOR_API_KEY_REF`]），
//!   绝不存入明文设置表，也不向前端回传明文。

use crate::runtime::Services;
use crate::{LekisCore, LibraryService};
use lekis_enrich::{
    known_hymt_models, lyrics_content_hash, resolve_llama_server_binary, HyMtModelManager,
    HyMtModelSpec, HyMtServerConfig, LyricsTranslator, OpenAiCompatibleTranslator,
    OpenAiTranslatorConfig, TranslationRequest, DEFAULT_HYMT_MODEL_ID, DEFAULT_IDLE_UNLOAD_SECS,
};
use lekis_types::{LekisError, Result, TrackId};
use serde::{Deserialize, Serialize};
use std::path::{Path, PathBuf};
use std::sync::Arc;

/// 凭据库中保存翻译接口 API Key 的固定引用键（仅写不回传）。
pub const TRANSLATOR_API_KEY_REF: &str = "lyrics.translator.api_key";

/// 翻译相关 SQLite 设置键。
pub mod setting_keys {
    /// AI 歌词翻译总开关（`"true"` / `"false"`，默认 `"false"`）。
    pub const ENABLED: &str = "lyrics.translator.enabled";
    /// 后端模式：`ollama`（默认）/ `openai_compatible` / `hy_mt_local`。
    pub const PROVIDER: &str = "lyrics.translator.provider";
    /// OpenAI 兼容或 Ollama 接口基地址。
    pub const BASE_URL: &str = "lyrics.translator.base_url";
    /// 模型名称。
    pub const MODEL: &str = "lyrics.translator.model";
    /// 默认目标语言代码（如 `zh-CN`、`en`、`ja`）。
    pub const TARGET_LANG: &str = "lyrics.translator.target_lang";
    /// 是否输出同时间戳双语 LRC（`"true"` / `"false"`，默认 `"true"`）。
    pub const BILINGUAL: &str = "lyrics.translator.bilingual";
    /// 本地离线 `HY-MT` 选中的模型 ID。
    pub const HYMT_MODEL_ID: &str = "lyrics.translator.hymt_model_id";
    /// 可选自定义 `llama-server` 可执行文件路径。
    pub const LLAMA_SERVER_PATH: &str = "lyrics.translator.llama_server_path";
    /// 本地 `llama-server` 空闲自动卸载秒数（默认 `300`，`0` 表示不自动卸载）。
    pub const IDLE_UNLOAD_SECS: &str = "lyrics.translator.idle_unload_secs";
}

/// 单个正在下载中的 `HY-MT` 模型进度快照。
#[derive(Debug, Clone, Default)]
pub(crate) struct HyMtDownloadProgress {
    pub downloading: bool,
    pub downloaded_bytes: u64,
    pub total_bytes: Option<u64>,
    pub error: Option<String>,
}

/// 曲目歌词翻译结果（命中缓存或实时调用后端）。
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct TrackLyricsTranslation {
    /// 曲目 ID。
    pub track_id: i64,
    /// 规范化后的目标语言代码。
    pub target_lang: String,
    /// 是否为双语交错格式。
    pub bilingual: bool,
    /// 后端标识（`openai_compatible` / `hy_mt_local`）。
    pub backend: String,
    /// 实际使用的模型名称。
    pub model: String,
    /// 保留时间戳的翻译 LRC 文本。
    pub translated_lrc: String,
    /// 是否直接命中 SQLite 永久缓存。
    pub from_cache: bool,
    /// 成功对齐的行数（命中缓存时为 `0`）。
    pub aligned_lines: u32,
    /// 总可翻译行数（命中缓存时为 `0`）。
    pub total_lines: u32,
}

/// 翻译服务与本地 `llama-server` 综合状态。
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct LyricsTranslationStatus {
    /// SQLite 永久缓存总条数。
    pub cache_count: u64,
    /// 是否已在系统安全凭据库中保存 API Key（不回传明文）。
    pub has_api_key: bool,
    /// 本地 `llama-server` 是否正在运行。
    pub server_running: bool,
    /// 本地 `llama-server` 监听端口。
    pub server_port: Option<u16>,
    /// 本地 `llama-server` 当前加载的模型路径。
    pub server_model_path: Option<String>,
    /// 本地 `llama-server` 空闲秒数。
    pub server_idle_secs: Option<u64>,
    /// 设备总内存（MB，Linux/Android 从 `/proc/meminfo` 读取）。
    pub system_ram_mb: Option<u64>,
    /// 是否低于 4 GB 建议内存门槛。
    pub low_memory_warning: bool,
    /// 本地模型存放目录路径。
    pub models_dir: String,
    /// 已下载 `.gguf` 模型总占用字节数。
    pub installed_models_bytes: u64,
    /// 是否已检测到可用的本地 `llama-server` 可执行文件。
    pub llama_server_available: bool,
}

/// 单个可选离线 `HY-MT 1.8B` GGUF 模型的安装与下载状态。
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct HyMtModelStatus {
    /// 模型 ID。
    pub id: String,
    /// 展示名。
    pub display_name: String,
    /// 文件名。
    pub file_name: String,
    /// 开源许可证。
    pub license: String,
    /// 预计下载体积（MB）。
    pub approx_size_mb: u32,
    /// 建议最低设备内存（MB）。
    pub min_ram_mb: u32,
    /// 默认官方下载地址。
    pub default_url: String,
    /// 是否已下载可用。
    pub installed: bool,
    /// 已落盘文件大小（字节）。
    pub local_bytes: u64,
    /// 是否正在下载中。
    pub downloading: bool,
    /// 当前已下载字节数。
    pub downloaded_bytes: u64,
    /// 总字节数（若服务端提供 `Content-Length`）。
    pub total_bytes: Option<u64>,
    /// 最近一次下载失败原因。
    pub error: Option<String>,
}

/// 离线模型存放目录：`<data_dir>/models/lyrics-translator`。
pub fn models_dir_for(data_dir: &Path) -> PathBuf {
    data_dir.join("models").join("lyrics-translator")
}

/// 构造缓存键语言标签（区分双语与纯译文，避免覆盖）。
fn cache_lang_key(target_lang: &str, bilingual: bool) -> String {
    let base = target_lang.trim().to_ascii_lowercase();
    if bilingual {
        base
    } else {
        format!("{base}::tr")
    }
}

async fn read_setting_or(services: &Services, key: &str, default: &str) -> String {
    services
        .library
        .get_setting(key)
        .await
        .ok()
        .flatten()
        .map(|v| v.trim().to_string())
        .filter(|v| !v.is_empty())
        .unwrap_or_else(|| default.to_string())
}

async fn resolve_target_lang(services: &Services, override_lang: Option<String>) -> String {
    if let Some(lang) = override_lang.map(|s| s.trim().to_string()) {
        if !lang.is_empty() {
            return lang;
        }
    }
    read_setting_or(services, setting_keys::TARGET_LANG, "zh-CN").await
}

async fn resolve_bilingual(services: &Services) -> bool {
    services
        .library
        .get_setting(setting_keys::BILINGUAL)
        .await
        .ok()
        .flatten()
        .map(|v| v.trim() != "false" && v.trim() != "0")
        .unwrap_or(true)
}

async fn cached_translation(
    services: Arc<Services>,
    track_id: TrackId,
    target_lang: Option<String>,
) -> Result<Option<TrackLyricsTranslation>> {
    let Some(lyrics) = services.library.active_lyrics(track_id).await? else {
        return Ok(None);
    };
    if lyrics.content.trim().is_empty() {
        return Ok(None);
    }
    let lang = resolve_target_lang(&services, target_lang).await;
    let bilingual = resolve_bilingual(&services).await;
    let hash = lyrics_content_hash(&lyrics.content);
    let key = cache_lang_key(&lang, bilingual);
    let Some(row) = services.library.get_lyrics_translation(&hash, &key).await? else {
        return Ok(None);
    };
    Ok(Some(TrackLyricsTranslation {
        track_id: track_id.0,
        target_lang: lang,
        bilingual,
        backend: row.backend,
        model: row.model,
        translated_lrc: row.translated_lrc,
        from_cache: true,
        aligned_lines: 0,
        total_lines: 0,
    }))
}

async fn read_llama_server_path(services: &Services) -> Option<PathBuf> {
    services
        .library
        .get_setting(setting_keys::LLAMA_SERVER_PATH)
        .await
        .ok()
        .flatten()
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty())
        .map(PathBuf::from)
}

fn resolve_hymt_spec(model_id: &str) -> Result<HyMtModelSpec> {
    let models = known_hymt_models();
    if let Some(found) = models.iter().find(|m| m.id == model_id) {
        return Ok(found.clone());
    }
    models
        .into_iter()
        .next()
        .ok_or_else(|| LekisError::invalid(format!("未知离线模型 ID：{model_id}")))
}

async fn build_hymt_server_config(
    services: &Services,
    spec: &HyMtModelSpec,
) -> Result<HyMtServerConfig> {
    let mgr = HyMtModelManager::new(models_dir_for(&services.config.data_dir));
    let model_path = mgr.model_path(&spec.file_name)?;
    let binary_path = read_llama_server_path(services).await;
    let idle_unload_secs = services
        .library
        .get_setting(setting_keys::IDLE_UNLOAD_SECS)
        .await
        .ok()
        .flatten()
        .and_then(|s| s.trim().parse::<u64>().ok())
        .unwrap_or(DEFAULT_IDLE_UNLOAD_SECS);
    Ok(HyMtServerConfig {
        binary_path,
        model_path,
        idle_unload_secs,
        ctx_size: 4096,
        threads: None,
    })
}

async fn translate_track(
    services: Arc<Services>,
    track_id: TrackId,
    target_lang: Option<String>,
    force_refresh: bool,
) -> Result<TrackLyricsTranslation> {
    let lyrics = services
        .library
        .active_lyrics(track_id)
        .await?
        .filter(|l| !l.content.trim().is_empty())
        .ok_or_else(|| LekisError::not_found("当前曲目暂无可翻译的歌词"))?;

    let lang = resolve_target_lang(&services, target_lang).await;
    let bilingual = resolve_bilingual(&services).await;
    let hash = lyrics_content_hash(&lyrics.content);
    let key = cache_lang_key(&lang, bilingual);

    if !force_refresh {
        if let Some(row) = services.library.get_lyrics_translation(&hash, &key).await? {
            // 旧版本曾把原始 TTML XML 整段送去翻译并缓存为破损 XML；命中此类脏缓存时自动忽略并重新翻译。
            let cached_head = row
                .translated_lrc
                .trim_start_matches('\u{feff}')
                .trim_start();
            let looks_corrupt_xml = lyrics.format == lekis_types::LyricsFormat::Ttml
                && (cached_head.starts_with("<?xml")
                    || cached_head.starts_with("<tt")
                    || row.translated_lrc.contains("</p>"));
            if !looks_corrupt_xml {
                return Ok(TrackLyricsTranslation {
                    track_id: track_id.0,
                    target_lang: lang,
                    bilingual,
                    backend: row.backend,
                    model: row.model,
                    translated_lrc: row.translated_lrc,
                    from_cache: true,
                    aligned_lines: 0,
                    total_lines: 0,
                });
            }
        }
    }

    let (title, artist) = match services.library.get_track(track_id).await {
        Ok(track) => {
            let title = (!track.title.trim().is_empty()).then_some(track.title);
            let names: Vec<String> = track
                .artists
                .into_iter()
                .map(|a| a.name)
                .filter(|n| !n.trim().is_empty())
                .collect();
            let artist = (!names.is_empty()).then(|| names.join(", "));
            (title, artist)
        }
        Err(_) => (None, None),
    };

    let provider = read_setting_or(&services, setting_keys::PROVIDER, "ollama").await;
    let req = TranslationRequest {
        lyrics: lyrics.content,
        target_lang: lang.clone(),
        title,
        artist,
        bilingual,
    };

    let result = if provider == "hy_mt_local" {
        let model_id = read_setting_or(
            &services,
            setting_keys::HYMT_MODEL_ID,
            DEFAULT_HYMT_MODEL_ID,
        )
        .await;
        let spec = resolve_hymt_spec(&model_id)?;
        let cfg = build_hymt_server_config(&services, &spec).await?;
        let base_url = services.hymt_server.ensure_running(&cfg).await?;
        let translator = OpenAiCompatibleTranslator::with_backend_label(
            OpenAiTranslatorConfig {
                base_url,
                model: spec.id.clone(),
                api_key: None,
                timeout_secs: 180,
            },
            "hy_mt_local",
        )?;
        let res = translator.translate(&req).await;
        services.hymt_server.touch().await;
        res?
    } else {
        let default_url = if provider == "openai_compatible" {
            "https://api.openai.com/v1"
        } else {
            "http://127.0.0.1:11434/v1"
        };
        let default_model = if provider == "openai_compatible" {
            "gpt-4o-mini"
        } else {
            "hy-mt3-1.8b"
        };
        let base_url = read_setting_or(&services, setting_keys::BASE_URL, default_url).await;
        let model = read_setting_or(&services, setting_keys::MODEL, default_model).await;
        let api_key = if provider == "openai_compatible" {
            services.platform.credentials.get(TRANSLATOR_API_KEY_REF)
        } else {
            services
                .platform
                .credentials
                .get(TRANSLATOR_API_KEY_REF)
                .filter(|k| !k.trim().is_empty())
        };
        let translator = OpenAiCompatibleTranslator::new(OpenAiTranslatorConfig {
            base_url,
            model,
            api_key,
            timeout_secs: 90,
        })?;
        translator.translate(&req).await?
    };

    services
        .library
        .save_lyrics_translation(
            &hash,
            &key,
            &result.backend,
            &result.model,
            &result.translated_lrc,
        )
        .await?;

    Ok(TrackLyricsTranslation {
        track_id: track_id.0,
        target_lang: lang,
        bilingual,
        backend: result.backend,
        model: result.model,
        translated_lrc: result.translated_lrc,
        from_cache: false,
        aligned_lines: u32::try_from(result.aligned_lines).unwrap_or(u32::MAX),
        total_lines: u32::try_from(result.total_lines).unwrap_or(u32::MAX),
    })
}

async fn status_snapshot(services: Arc<Services>) -> Result<LyricsTranslationStatus> {
    let cache_count = services.library.lyrics_translation_cache_count().await?;
    let has_api_key = services
        .platform
        .credentials
        .get(TRANSLATOR_API_KEY_REF)
        .is_some_and(|v| !v.trim().is_empty());
    let server = services.hymt_server.status().await;
    let dir = models_dir_for(&services.config.data_dir);
    let mgr = HyMtModelManager::new(&dir);
    let installed_models_bytes = mgr.installed_bytes();
    let binary_path = read_llama_server_path(&services).await;
    let llama_server_available =
        resolve_llama_server_binary(binary_path.as_deref(), Some(&dir)).is_ok();
    Ok(LyricsTranslationStatus {
        cache_count,
        has_api_key,
        server_running: server.running,
        server_port: server.port,
        server_model_path: server.model_path,
        server_idle_secs: server.idle_secs,
        system_ram_mb: server.system_ram_mb,
        low_memory_warning: server.low_memory_warning,
        models_dir: dir.to_string_lossy().into_owned(),
        installed_models_bytes,
        llama_server_available,
    })
}

async fn start_server(services: Arc<Services>) -> Result<LyricsTranslationStatus> {
    let model_id = read_setting_or(
        &services,
        setting_keys::HYMT_MODEL_ID,
        DEFAULT_HYMT_MODEL_ID,
    )
    .await;
    let spec = resolve_hymt_spec(&model_id)?;
    let cfg = build_hymt_server_config(&services, &spec).await?;
    services.hymt_server.ensure_running(&cfg).await?;
    status_snapshot(services).await
}

async fn list_models(services: Arc<Services>) -> Result<Vec<HyMtModelStatus>> {
    let dir = models_dir_for(&services.config.data_dir);
    let mgr = HyMtModelManager::new(&dir);
    let progress_map = services.hymt_downloads.lock().await.clone();
    let mut out = Vec::new();
    for spec in known_hymt_models() {
        let local_bytes = mgr
            .model_path(&spec.file_name)
            .ok()
            .and_then(|p| std::fs::metadata(p).ok())
            .filter(|m| m.is_file())
            .map(|m| m.len())
            .unwrap_or(0);
        let prog = progress_map.get(&spec.id).cloned().unwrap_or_default();
        out.push(HyMtModelStatus {
            id: spec.id,
            display_name: spec.display_name,
            file_name: spec.file_name,
            license: spec.license,
            approx_size_mb: spec.approx_size_mb,
            min_ram_mb: spec.min_ram_mb,
            default_url: spec.default_url,
            installed: local_bytes > 0,
            local_bytes,
            downloading: prog.downloading,
            downloaded_bytes: prog.downloaded_bytes,
            total_bytes: prog.total_bytes,
            error: prog.error,
        });
    }
    Ok(out)
}

async fn download_model(
    services: Arc<Services>,
    model_id: String,
    custom_url: Option<String>,
) -> Result<HyMtModelStatus> {
    let spec = known_hymt_models()
        .into_iter()
        .find(|m| m.id == model_id)
        .ok_or_else(|| LekisError::invalid(format!("未知离线模型 ID：{model_id}")))?;
    let custom_override = custom_url
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty() && s.as_str() != spec.default_url);
    let expected_sha256 = if custom_override.is_some() {
        None
    } else {
        spec.sha256.as_deref()
    };
    let url = custom_override.unwrap_or_else(|| spec.default_url.clone());

    {
        let mut map = services.hymt_downloads.lock().await;
        if map.get(&spec.id).is_some_and(|p| p.downloading) {
            return Err(LekisError::invalid(format!(
                "模型 {} 正在下载中",
                spec.display_name
            )));
        }
        map.insert(
            spec.id.clone(),
            HyMtDownloadProgress {
                downloading: true,
                downloaded_bytes: 0,
                total_bytes: None,
                error: None,
            },
        );
    }

    let mgr = HyMtModelManager::new(models_dir_for(&services.config.data_dir));
    let progress_ref = Arc::clone(&services.hymt_downloads);
    let id_for_cb = spec.id.clone();
    let res = mgr
        .download_model(&url, &spec.file_name, expected_sha256, |dl, total| {
            if let Ok(mut map) = progress_ref.try_lock() {
                if let Some(entry) = map.get_mut(&id_for_cb) {
                    entry.downloaded_bytes = dl;
                    entry.total_bytes = total;
                }
            }
        })
        .await;

    match res {
        Ok(path) => {
            let size = std::fs::metadata(&path).map(|m| m.len()).unwrap_or(0);
            services.hymt_downloads.lock().await.insert(
                spec.id.clone(),
                HyMtDownloadProgress {
                    downloading: false,
                    downloaded_bytes: size,
                    total_bytes: Some(size),
                    error: None,
                },
            );
            let models = list_models(services).await?;
            models
                .into_iter()
                .find(|m| m.id == spec.id)
                .ok_or_else(|| LekisError::internal("downloaded model disappeared from catalog"))
        }
        Err(err) => {
            services.hymt_downloads.lock().await.insert(
                spec.id.clone(),
                HyMtDownloadProgress {
                    downloading: false,
                    downloaded_bytes: 0,
                    total_bytes: None,
                    error: Some(err.message.clone()),
                },
            );
            Err(err)
        }
    }
}

async fn delete_model(services: Arc<Services>, model_id: String) -> Result<()> {
    let spec = known_hymt_models()
        .into_iter()
        .find(|m| m.id == model_id)
        .ok_or_else(|| LekisError::invalid(format!("未知离线模型 ID：{model_id}")))?;
    let mgr = HyMtModelManager::new(models_dir_for(&services.config.data_dir));
    let target = mgr.model_path(&spec.file_name)?;
    // 若该模型正被本地 llama-server 占用，先卸载进程避免 Windows 文件占用删除失败。
    let st = services.hymt_server.status().await;
    if st
        .model_path
        .as_deref()
        .is_some_and(|p| Path::new(p) == target.as_path())
    {
        let _ = services.hymt_server.stop().await;
    }
    mgr.delete_model(&spec.file_name).await?;
    services.hymt_downloads.lock().await.remove(&spec.id);
    Ok(())
}

impl LibraryService {
    /// 查询曲目当前歌词是否已有永久缓存的 AI 翻译（纯本地 SQLite，零网络）。
    pub async fn cached_track_lyrics_translation(
        &self,
        track_id: TrackId,
        target_lang: Option<String>,
    ) -> Result<Option<TrackLyricsTranslation>> {
        let s = self.services.clone();
        self.run(cached_translation(s, track_id, target_lang)).await
    }

    /// 翻译曲目当前歌词（默认优先命中 SQLite 永久缓存；`force_refresh = true` 强制重译）。
    pub async fn translate_track_lyrics(
        &self,
        track_id: TrackId,
        target_lang: Option<String>,
        force_refresh: bool,
    ) -> Result<TrackLyricsTranslation> {
        let s = self.services.clone();
        self.run(translate_track(s, track_id, target_lang, force_refresh))
            .await
    }

    /// 返回 AI 歌词翻译缓存数、凭据存在标志、本地 `llama-server` 状态与内存预警。
    pub async fn lyrics_translation_status(&self) -> Result<LyricsTranslationStatus> {
        let s = self.services.clone();
        self.run(status_snapshot(s)).await
    }

    /// 清空全部永久歌词翻译缓存，返回删除条数。
    pub async fn clear_lyrics_translation_cache(&self) -> Result<u64> {
        let s = self.services.clone();
        self.run(async move { s.library.clear_lyrics_translations().await })
            .await
    }

    /// 列出可选离线 `HY-MT 1.8B` GGUF 模型及本地安装/下载进度。
    pub async fn list_hymt_models(&self) -> Result<Vec<HyMtModelStatus>> {
        let s = self.services.clone();
        self.run(list_models(s)).await
    }

    /// 按需下载指定 `HY-MT 1.8B` GGUF 模型（支持自定义镜像 URL 覆盖）。
    pub async fn download_hymt_model(
        &self,
        model_id: String,
        custom_url: Option<String>,
    ) -> Result<HyMtModelStatus> {
        let s = self.services.clone();
        self.run(download_model(s, model_id, custom_url)).await
    }

    /// 删除指定已下载的 `HY-MT 1.8B` GGUF 模型释放磁盘空间。
    pub async fn delete_hymt_model(&self, model_id: String) -> Result<()> {
        let s = self.services.clone();
        self.run(delete_model(s, model_id)).await
    }

    /// 立即启动本地 `llama-server` 并加载已下载的离线翻译模型，返回最新状态快照。
    pub async fn start_hymt_server(&self) -> Result<LyricsTranslationStatus> {
        let s = self.services.clone();
        self.run(start_server(s)).await
    }

    /// 立即卸载本地 `llama-server` 释放内存，返回之前是否在运行。
    pub async fn stop_hymt_server(&self) -> Result<bool> {
        let s = self.services.clone();
        self.run(async move { s.hymt_server.stop().await }).await
    }
}

impl LekisCore {
    /// 见 [`LibraryService::cached_track_lyrics_translation`]。
    pub async fn cached_track_lyrics_translation(
        &self,
        track_id: TrackId,
        target_lang: Option<String>,
    ) -> Result<Option<TrackLyricsTranslation>> {
        self.library()
            .cached_track_lyrics_translation(track_id, target_lang)
            .await
    }

    /// 见 [`LibraryService::translate_track_lyrics`]。
    pub async fn translate_track_lyrics(
        &self,
        track_id: TrackId,
        target_lang: Option<String>,
        force_refresh: bool,
    ) -> Result<TrackLyricsTranslation> {
        self.library()
            .translate_track_lyrics(track_id, target_lang, force_refresh)
            .await
    }

    /// 见 [`LibraryService::lyrics_translation_status`]。
    pub async fn lyrics_translation_status(&self) -> Result<LyricsTranslationStatus> {
        self.library().lyrics_translation_status().await
    }

    /// 见 [`LibraryService::clear_lyrics_translation_cache`]。
    pub async fn clear_lyrics_translation_cache(&self) -> Result<u64> {
        self.library().clear_lyrics_translation_cache().await
    }

    /// 见 [`LibraryService::list_hymt_models`]。
    pub async fn list_hymt_models(&self) -> Result<Vec<HyMtModelStatus>> {
        self.library().list_hymt_models().await
    }

    /// 见 [`LibraryService::download_hymt_model`]。
    pub async fn download_hymt_model(
        &self,
        model_id: String,
        custom_url: Option<String>,
    ) -> Result<HyMtModelStatus> {
        self.library()
            .download_hymt_model(model_id, custom_url)
            .await
    }

    /// 见 [`LibraryService::delete_hymt_model`]。
    pub async fn delete_hymt_model(&self, model_id: String) -> Result<()> {
        self.library().delete_hymt_model(model_id).await
    }

    /// 见 [`LibraryService::start_hymt_server`]。
    pub async fn start_hymt_server(&self) -> Result<LyricsTranslationStatus> {
        self.library().start_hymt_server().await
    }

    /// 见 [`LibraryService::stop_hymt_server`]。
    pub async fn stop_hymt_server(&self) -> Result<bool> {
        self.library().stop_hymt_server().await
    }
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod tests {
    use super::*;
    use crate::{CoreConfig, CredentialStore, MemoryCredentialStore, PlatformServices};
    use axum::{
        http::{HeaderMap, StatusCode},
        routing::post,
        Json, Router,
    };
    use lekis_library::{ScannedFile, ScannedTags};
    use lekis_types::{
        ErrorCode, Lyrics, LyricsFormat, SourceConfig, SourceKind, TrackQuery, TrackSort,
    };
    use serde_json::json;
    use std::collections::BTreeMap;
    use std::sync::atomic::{AtomicU32, AtomicUsize, Ordering};
    use std::sync::Mutex;
    use tokio::net::TcpListener;

    static NEXT_DIR: AtomicU32 = AtomicU32::new(0);

    fn temp_root(tag: &str) -> PathBuf {
        let id = NEXT_DIR.fetch_add(1, Ordering::SeqCst);
        let root =
            std::env::temp_dir().join(format!("lekis-lyrics-tr-{tag}-{}-{id}", std::process::id()));
        let _ = std::fs::remove_dir_all(&root);
        std::fs::create_dir_all(&root).unwrap();
        root
    }

    async fn seed_track_with_lyrics(core: &LekisCore, root: &Path, lrc: Option<&str>) -> TrackId {
        let sid = core
            .add_source(SourceConfig {
                id: None,
                kind: SourceKind::Local,
                name: "Music".into(),
                addresses: vec![root.to_string_lossy().into_owned()],
                root_path: root.to_string_lossy().into_owned(),
                credential_ref: None,
                options: BTreeMap::new(),
                enabled: true,
            })
            .await
            .unwrap();
        core.services
            .library
            .upsert_scanned(vec![ScannedFile {
                source_id: sid,
                path: "moon.flac".into(),
                size: 1024,
                mtime_ms: 1,
                tags: ScannedTags {
                    title: "Moonlight".into(),
                    artists: vec!["Luna".into()],
                    duration_ms: 180_000,
                    ..Default::default()
                },
            }])
            .await
            .unwrap();
        let track_id = core
            .list_tracks(TrackQuery {
                sort: TrackSort::Title,
                offset: 0,
                limit: 10,
            })
            .await
            .unwrap()[0]
            .id;
        if let Some(content) = lrc {
            core.services
                .library
                .save_lyrics(
                    track_id,
                    Lyrics {
                        format: LyricsFormat::Lrc,
                        content: content.into(),
                        source: "embedded".into(),
                        offset_ms: 0,
                        confidence: 1.0,
                    },
                )
                .await
                .unwrap();
        }
        track_id
    }

    #[test]
    fn helpers_build_expected_paths_cache_keys_and_model_fallback() {
        assert_eq!(
            models_dir_for(Path::new("/data/lekis")),
            PathBuf::from("/data/lekis")
                .join("models")
                .join("lyrics-translator")
        );
        assert_eq!(cache_lang_key("  ZH-CN ", true), "zh-cn");
        assert_eq!(cache_lang_key("  ZH-CN ", false), "zh-cn::tr");
        assert_ne!(cache_lang_key("ja", true), cache_lang_key("ja", false));

        let known = known_hymt_models();
        assert!(!known.is_empty());
        assert_eq!(resolve_hymt_spec(&known[0].id).unwrap().id, known[0].id);
        // Unknown model ID gracefully falls back to the first catalog entry.
        assert_eq!(
            resolve_hymt_spec("nonexistent-model").unwrap().id,
            known[0].id
        );
    }

    #[tokio::test]
    async fn cache_hit_miss_timestamp_preservation_and_force_refresh() {
        let calls = Arc::new(AtomicUsize::new(0));
        let seen_auth = Arc::new(Mutex::new(Vec::<Option<String>>::new()));
        let calls_ref = calls.clone();
        let auth_ref = seen_auth.clone();

        let app = Router::new().route(
            "/v1/chat/completions",
            post(
                move |headers: HeaderMap, Json(_body): Json<serde_json::Value>| {
                    let calls = calls_ref.clone();
                    let seen_auth = auth_ref.clone();
                    async move {
                        let count = calls.fetch_add(1, Ordering::SeqCst) + 1;
                        let auth = headers
                            .get("authorization")
                            .and_then(|v| v.to_str().ok())
                            .map(str::to_string);
                        seen_auth.lock().unwrap().push(auth);
                        let content = if count == 1 {
                            "1| 你好世界\n2| 星光之夜"
                        } else {
                            "1| 你好世界（刷新）\n2| 星光之夜（刷新）"
                        };
                        Json(json!({
                            "choices": [{
                                "message": { "content": content }
                            }]
                        }))
                    }
                },
            ),
        );
        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let addr = listener.local_addr().unwrap();
        let server = tokio::spawn(async move {
            let _ = axum::serve(listener, app).await;
        });

        let root = temp_root("cache-timestamps");
        let creds = Arc::new(MemoryCredentialStore::default());
        creds.set(TRANSLATOR_API_KEY_REF, "sk-moon-secret").unwrap();
        let core = LekisCore::with_runtime(
            CoreConfig::for_tests(&root),
            PlatformServices {
                credentials: creds.clone(),
            },
            tokio::runtime::Handle::current(),
        )
        .unwrap();

        let source_lrc =
            "[ti:Moonlight]\n[ar:Luna]\n[00:01.20]Hello world\n[00:05.50][00:06.00]Starlight night";
        let track_id = seed_track_with_lyrics(&core, &root, Some(source_lrc)).await;

        core.set_setting(setting_keys::PROVIDER.into(), "openai_compatible".into())
            .await
            .unwrap();
        core.set_setting(setting_keys::BASE_URL.into(), format!("http://{addr}/v1"))
            .await
            .unwrap();
        core.set_setting(setting_keys::MODEL.into(), "mock-translator".into())
            .await
            .unwrap();
        core.set_setting(setting_keys::TARGET_LANG.into(), "zh-CN".into())
            .await
            .unwrap();
        core.set_setting(setting_keys::BILINGUAL.into(), "true".into())
            .await
            .unwrap();

        // Cache miss before first translation.
        assert!(core
            .cached_track_lyrics_translation(track_id, None)
            .await
            .unwrap()
            .is_none());

        // First translation hits mock backend and preserves metadata + multi-timestamps.
        let first = core
            .translate_track_lyrics(track_id, None, false)
            .await
            .unwrap();
        assert!(!first.from_cache);
        assert_eq!(first.backend, "openai_compatible");
        assert_eq!(first.model, "mock-translator");
        assert_eq!(first.aligned_lines, 2);
        assert_eq!(first.total_lines, 2);
        assert!(first.bilingual);
        assert_eq!(
            first.translated_lrc,
            "[ti:Moonlight]\n[ar:Luna]\n[00:01.20]Hello world\n[00:01.20]你好世界\n[00:05.50][00:06.00]Starlight night\n[00:05.50][00:06.00]星光之夜"
        );
        assert_eq!(calls.load(Ordering::SeqCst), 1);
        assert_eq!(
            seen_auth.lock().unwrap()[0].as_deref(),
            Some("Bearer sk-moon-secret")
        );

        // Pure-local cache query hits SQLite without calling the network.
        let cached = core
            .cached_track_lyrics_translation(track_id, None)
            .await
            .unwrap()
            .unwrap();
        assert!(cached.from_cache);
        assert_eq!(cached.translated_lrc, first.translated_lrc);
        assert_eq!(calls.load(Ordering::SeqCst), 1);

        // translate_track_lyrics with force_refresh=false also serves cache.
        let second = core
            .translate_track_lyrics(track_id, None, false)
            .await
            .unwrap();
        assert!(second.from_cache);
        assert_eq!(second.translated_lrc, first.translated_lrc);
        assert_eq!(calls.load(Ordering::SeqCst), 1);

        // force_refresh=true bypasses cache and overwrites cached content.
        let refreshed = core
            .translate_track_lyrics(track_id, None, true)
            .await
            .unwrap();
        assert!(!refreshed.from_cache);
        assert!(refreshed
            .translated_lrc
            .contains("[00:01.20]你好世界（刷新）"));
        assert_eq!(calls.load(Ordering::SeqCst), 2);

        // Switching bilingual=false uses separate cache key (`zh-cn::tr`) and preserves timestamps without duplicating source lines.
        core.set_setting(setting_keys::BILINGUAL.into(), "false".into())
            .await
            .unwrap();
        assert!(core
            .cached_track_lyrics_translation(track_id, None)
            .await
            .unwrap()
            .is_none());
        let tr_only = core
            .translate_track_lyrics(track_id, None, false)
            .await
            .unwrap();
        assert!(!tr_only.from_cache);
        assert!(!tr_only.bilingual);
        assert_eq!(
            tr_only.translated_lrc,
            "[ti:Moonlight]\n[ar:Luna]\n[00:01.20]你好世界（刷新）\n[00:05.50][00:06.00]星光之夜（刷新）"
        );
        assert_eq!(calls.load(Ordering::SeqCst), 3);

        // Status snapshot reflects cache entries and credential presence, and clear resets cache.
        let st = core.lyrics_translation_status().await.unwrap();
        assert_eq!(st.cache_count, 2);
        assert!(st.has_api_key);
        assert!(!st.server_running);

        let cleared = core.clear_lyrics_translation_cache().await.unwrap();
        assert_eq!(cleared, 2);
        assert_eq!(
            core.lyrics_translation_status().await.unwrap().cache_count,
            0
        );

        server.abort();
        drop(core);
        let _ = std::fs::remove_dir_all(&root);
    }

    #[tokio::test]
    async fn error_surfacing_for_missing_lyrics_http_errors_and_invalid_models() {
        let status_code = Arc::new(AtomicU32::new(401));
        let status_ref = status_code.clone();

        let app = Router::new().route(
            "/v1/chat/completions",
            post(move || {
                let code = status_ref.load(Ordering::SeqCst) as u16;
                async move {
                    (
                        StatusCode::from_u16(code).unwrap_or(StatusCode::INTERNAL_SERVER_ERROR),
                        "mock backend failure",
                    )
                }
            }),
        );
        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let addr = listener.local_addr().unwrap();
        let server = tokio::spawn(async move {
            let _ = axum::serve(listener, app).await;
        });

        let root = temp_root("errors");
        let core = LekisCore::with_runtime(
            CoreConfig::for_tests(&root),
            PlatformServices::in_memory(),
            tokio::runtime::Handle::current(),
        )
        .unwrap();

        // 1. Track with no lyrics -> cached returns None, translate returns NotFound.
        let no_lrc_track = seed_track_with_lyrics(&core, &root, None).await;
        assert!(core
            .cached_track_lyrics_translation(no_lrc_track, None)
            .await
            .unwrap()
            .is_none());
        let missing_err = core
            .translate_track_lyrics(no_lrc_track, None, false)
            .await
            .unwrap_err();
        assert_eq!(missing_err.code, ErrorCode::NotFound);

        // Attach synced lyrics to test backend error mapping.
        core.services
            .library
            .save_lyrics(
                no_lrc_track,
                Lyrics {
                    format: LyricsFormat::Lrc,
                    content: "[00:01.00]Moon".into(),
                    source: "embedded".into(),
                    offset_ms: 0,
                    confidence: 1.0,
                },
            )
            .await
            .unwrap();
        core.set_setting(setting_keys::PROVIDER.into(), "openai_compatible".into())
            .await
            .unwrap();
        core.set_setting(setting_keys::BASE_URL.into(), format!("http://{addr}/v1"))
            .await
            .unwrap();
        core.set_setting(setting_keys::MODEL.into(), "mock".into())
            .await
            .unwrap();

        // 2. HTTP 401 -> ErrorCode::Auth.
        status_code.store(401, Ordering::SeqCst);
        let auth_err = core
            .translate_track_lyrics(no_lrc_track, None, false)
            .await
            .unwrap_err();
        assert_eq!(auth_err.code, ErrorCode::Auth);

        // 3. HTTP 429 -> ErrorCode::RateLimited.
        status_code.store(429, Ordering::SeqCst);
        let rate_err = core
            .translate_track_lyrics(no_lrc_track, None, false)
            .await
            .unwrap_err();
        assert_eq!(rate_err.code, ErrorCode::RateLimited);

        // 4. HTTP 500 -> ErrorCode::Network.
        status_code.store(500, Ordering::SeqCst);
        let srv_err = core
            .translate_track_lyrics(no_lrc_track, None, false)
            .await
            .unwrap_err();
        assert_eq!(srv_err.code, ErrorCode::Network);

        // 5. Invalid BASE_URL scheme -> ErrorCode::InvalidArgument.
        core.set_setting(setting_keys::BASE_URL.into(), "ftp://bad.host/v1".into())
            .await
            .unwrap();
        let url_err = core
            .translate_track_lyrics(no_lrc_track, None, false)
            .await
            .unwrap_err();
        assert_eq!(url_err.code, ErrorCode::InvalidArgument);

        // 6. HY-MT model listing & unknown ID error surfacing.
        let models = core.list_hymt_models().await.unwrap();
        assert!(!models.is_empty());
        assert!(models.iter().all(|m| !m.installed && !m.downloading));
        assert_eq!(
            core.download_hymt_model("unknown-model-id".into(), None)
                .await
                .unwrap_err()
                .code,
            ErrorCode::InvalidArgument
        );
        assert_eq!(
            core.delete_hymt_model("unknown-model-id".into())
                .await
                .unwrap_err()
                .code,
            ErrorCode::InvalidArgument
        );

        server.abort();
        drop(core);
        let _ = std::fs::remove_dir_all(&root);
    }
}
