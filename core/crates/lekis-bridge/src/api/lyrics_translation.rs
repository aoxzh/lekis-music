//! AI 歌词翻译与本地离线 `HY-MT 1.8B` 模型/进程管理桥接接口（阶段 C1）。
//!
//! 翻译接口 API Key 仍通过 `set_credential("lyrics.translator.api_key", secret)` 写入
//! 平台加密凭据库，此处只暴露 `has_api_key` 布尔标志，绝不向 Dart 回传明文。

use crate::api::error::CoreError;
use crate::internal::core;
use lekis_types::TrackId;

fn sat_i64(value: u64) -> i64 {
    i64::try_from(value).unwrap_or(i64::MAX)
}

/// 曲目歌词翻译结果。
#[derive(Debug, Clone)]
pub struct TrackLyricsTranslationDto {
    /// 曲目 ID。
    pub track_id: i64,
    /// 目标语言代码（例如 `zh-CN`、`en`、`ja`）。
    pub target_lang: String,
    /// 是否为同时间戳双语交错格式。
    pub bilingual: bool,
    /// 实际后端标识（`openai_compatible` / `hy_mt_local`）。
    pub backend: String,
    /// 实际使用的模型名称。
    pub model: String,
    /// 保留时间戳的翻译后 LRC 文本。
    pub translated_lrc: String,
    /// 是否命中 SQLite 永久缓存。
    pub from_cache: bool,
    /// 成功对齐的行数（命中缓存时为 `0`）。
    pub aligned_lines: u32,
    /// 总可翻译行数（命中缓存时为 `0`）。
    pub total_lines: u32,
}

impl From<lekis_core::TrackLyricsTranslation> for TrackLyricsTranslationDto {
    fn from(v: lekis_core::TrackLyricsTranslation) -> Self {
        Self {
            track_id: v.track_id,
            target_lang: v.target_lang,
            bilingual: v.bilingual,
            backend: v.backend,
            model: v.model,
            translated_lrc: v.translated_lrc,
            from_cache: v.from_cache,
            aligned_lines: v.aligned_lines,
            total_lines: v.total_lines,
        }
    }
}

/// 翻译缓存、凭据与本地 `llama-server` 综合状态。
#[derive(Debug, Clone)]
pub struct LyricsTranslationStatusDto {
    /// SQLite 永久缓存条数。
    pub cache_count: i64,
    /// 是否已在系统加密凭据库中保存 API Key（不回传明文）。
    pub has_api_key: bool,
    /// 本地 `llama-server` 是否正在运行。
    pub server_running: bool,
    /// 本地 `llama-server` 监听端口。
    pub server_port: Option<u16>,
    /// 本地 `llama-server` 当前加载的模型路径。
    pub server_model_path: Option<String>,
    /// 本地 `llama-server` 空闲秒数。
    pub server_idle_secs: Option<i64>,
    /// 设备总内存（MB，Linux/Android 从 `/proc/meminfo` 探测）。
    pub system_ram_mb: Option<i64>,
    /// 是否低于 4 GB 建议内存门槛。
    pub low_memory_warning: bool,
    /// 本地模型存放目录路径。
    pub models_dir: String,
    /// 已下载 `.gguf` 模型总占用字节数。
    pub installed_models_bytes: i64,
    /// 是否已检测到可用的本地 `llama-server` 可执行文件。
    pub llama_server_available: bool,
}

impl From<lekis_core::LyricsTranslationStatus> for LyricsTranslationStatusDto {
    fn from(v: lekis_core::LyricsTranslationStatus) -> Self {
        Self {
            cache_count: sat_i64(v.cache_count),
            has_api_key: v.has_api_key,
            server_running: v.server_running,
            server_port: v.server_port,
            server_model_path: v.server_model_path,
            server_idle_secs: v.server_idle_secs.map(sat_i64),
            system_ram_mb: v.system_ram_mb.map(sat_i64),
            low_memory_warning: v.low_memory_warning,
            models_dir: v.models_dir,
            installed_models_bytes: sat_i64(v.installed_models_bytes),
            llama_server_available: v.llama_server_available,
        }
    }
}

/// 单个可选离线 `HY-MT 1.8B` GGUF 模型状态。
#[derive(Debug, Clone)]
pub struct HyMtModelStatusDto {
    /// 模型唯一 ID。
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
    /// 本地已落盘文件大小（字节）。
    pub local_bytes: i64,
    /// 是否正在下载中。
    pub downloading: bool,
    /// 当前已下载字节数。
    pub downloaded_bytes: i64,
    /// 总字节数（可选）。
    pub total_bytes: Option<i64>,
    /// 最近一次下载失败原因。
    pub error: Option<String>,
}

impl From<lekis_core::HyMtModelStatus> for HyMtModelStatusDto {
    fn from(v: lekis_core::HyMtModelStatus) -> Self {
        Self {
            id: v.id,
            display_name: v.display_name,
            file_name: v.file_name,
            license: v.license,
            approx_size_mb: v.approx_size_mb,
            min_ram_mb: v.min_ram_mb,
            default_url: v.default_url,
            installed: v.installed,
            local_bytes: sat_i64(v.local_bytes),
            downloading: v.downloading,
            downloaded_bytes: sat_i64(v.downloaded_bytes),
            total_bytes: v.total_bytes.map(sat_i64),
            error: v.error,
        }
    }
}

/// 查询曲目当前歌词是否已有永久缓存的 AI 翻译（纯本地 SQLite）。
pub async fn cached_track_lyrics_translation(
    track_id: i64,
    target_lang: Option<String>,
) -> Result<Option<TrackLyricsTranslationDto>, CoreError> {
    Ok(core()
        .cached_track_lyrics_translation(TrackId(track_id), target_lang)
        .await?
        .map(Into::into))
}

/// 翻译曲目当前歌词（默认命中永久缓存；`force_refresh = true` 强制重新翻译并刷新缓存）。
pub async fn translate_track_lyrics(
    track_id: i64,
    target_lang: Option<String>,
    force_refresh: bool,
) -> Result<TrackLyricsTranslationDto, CoreError> {
    Ok(core()
        .translate_track_lyrics(TrackId(track_id), target_lang, force_refresh)
        .await?
        .into())
}

/// 读取 AI 歌词翻译缓存数、凭据状态、本地 `llama-server` 运行状态与内存预警。
pub async fn lyrics_translation_status() -> Result<LyricsTranslationStatusDto, CoreError> {
    Ok(core().lyrics_translation_status().await?.into())
}

/// 清空全部永久歌词翻译缓存，返回删除条数。
pub async fn clear_lyrics_translation_cache() -> Result<i64, CoreError> {
    Ok(sat_i64(core().clear_lyrics_translation_cache().await?))
}

/// 列出推荐离线 `HY-MT 1.8B` GGUF 模型及本地安装/下载进度。
pub async fn list_hymt_models() -> Result<Vec<HyMtModelStatusDto>, CoreError> {
    Ok(core()
        .list_hymt_models()
        .await?
        .into_iter()
        .map(Into::into)
        .collect())
}

/// 按需下载指定 `HY-MT 1.8B` GGUF 模型（支持自定义镜像 URL 覆盖）。
pub async fn download_hymt_model(
    model_id: String,
    custom_url: Option<String>,
) -> Result<HyMtModelStatusDto, CoreError> {
    Ok(core()
        .download_hymt_model(model_id, custom_url)
        .await?
        .into())
}

/// 删除已下载的指定 `HY-MT 1.8B` GGUF 模型释放磁盘空间。
pub async fn delete_hymt_model(model_id: String) -> Result<(), CoreError> {
    Ok(core().delete_hymt_model(model_id).await?)
}

/// 立即启动本地 `llama-server` 加载已下载的离线翻译模型并返回最新状态。
pub async fn start_hymt_server() -> Result<LyricsTranslationStatusDto, CoreError> {
    Ok(core().start_hymt_server().await?.into())
}

/// 立即卸载本地 `llama-server` 释放内存，返回之前是否在运行。
pub async fn stop_hymt_server() -> Result<bool, CoreError> {
    Ok(core().stop_hymt_server().await?)
}
