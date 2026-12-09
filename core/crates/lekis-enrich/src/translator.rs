//! 统一歌词翻译层（阶段 C1）：支持 OpenAI 兼容 / Ollama 接口与按需下载的本地
//! 第三方开源 `Hy-MT3 1.8B` GGUF（Apache-2.0，2026-11 发布，不内置于主安装包，
//! 与模型提供方无任何商业或利益关系）。
//!
//! - 整首歌作为上下文一次翻译，保证人称、意象与副歌译法一致；
//! - 严格提取并回填原始 `[mm:ss.xx]`（含多时间戳行如 `[00:12.00][01:02.00]`）与
//!   `[ar:]` / `[ti:]` / `[offset:]` 元数据头；
//! - 双语模式按“同时间戳先原文后译文”输出，直接兼容前端 `lyrics_parser.dart` 的 `_foldTimed`；
//! - 模型下载采用 `.part` 临时文件 + 可选 SHA-256 校验 + 原子改名，并提供低内存设备门槛提示。

use async_trait::async_trait;
use futures_util::StreamExt;
use lekis_types::{ErrorCode, LekisError, Result};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::collections::BTreeMap;
use std::path::{Path, PathBuf};
use std::time::Duration;

/// 规范化歌词文本（CRLF → LF、去首尾空白）后计算 SHA-256 十六进制摘要，用作 SQLite 缓存键。
pub fn lyrics_content_hash(content: &str) -> String {
    let normalized = content.replace("\r\n", "\n").replace('\r', "\n");
    let mut hasher = Sha256::new();
    hasher.update(normalized.trim().as_bytes());
    hex::encode(hasher.finalize())
}

/// 翻译请求参数。
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct TranslationRequest {
    /// 原始 LRC 或纯文本歌词。
    pub lyrics: String,
    /// 目标语言代码（例如 `zh-CN`、`en`、`ja`、`ko`）。
    pub target_lang: String,
    /// 可选歌曲标题（提供上下文，改善专有名词翻译）。
    pub title: Option<String>,
    /// 可选艺人名。
    pub artist: Option<String>,
    /// `true` 时输出同时间戳双语 LRC（原文 + 译文）；`false` 时仅输出译文。
    pub bilingual: bool,
}

/// 翻译结果。
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct TranslationResult {
    /// 后端标识（`openai_compatible` / `hy_mt_local`）。
    pub backend: String,
    /// 实际使用的模型名称。
    pub model: String,
    /// 保留时间轴后的翻译文本。
    pub translated_lrc: String,
    /// 成功对齐的行数。
    pub aligned_lines: usize,
    /// 总可翻译行数。
    pub total_lines: usize,
}

/// 统一歌词翻译后端抽象。
#[async_trait]
pub trait LyricsTranslator: Send + Sync {
    /// 后端标识名。
    fn backend_name(&self) -> &'static str;

    /// 模型名。
    fn model_name(&self) -> &str;

    /// 翻译整首歌词并严格保留原始时间戳。
    async fn translate(&self, request: &TranslationRequest) -> Result<TranslationResult>;
}

/// LRC 行的结构化拆分结果。
#[derive(Debug, Clone, PartialEq, Eq)]
enum TemplateLine {
    /// 原样保留的行（空行、`[ar:...]`/`[offset:...]` 元数据行、无歌词纯时间戳行）。
    Passthrough(String),
    /// 需要翻译的歌词行（`prefix` 为全部前导 `[mm:ss.xx]` 时间戳串）。
    Translatable {
        index: usize,
        prefix: String,
        text: String,
    },
}

/// 解析后的可回填 LRC 模板。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct LrcTemplate {
    lines: Vec<TemplateLine>,
    translatable: Vec<String>,
}

impl LrcTemplate {
    /// 从原始 LRC 或纯文本解析模板，提取所有可翻译行并保留前导时间戳与元数据标签。
    pub fn parse(raw: &str) -> Self {
        let normalized = raw.replace("\r\n", "\n").replace('\r', "\n");
        let mut lines = Vec::new();
        let mut translatable = Vec::new();

        for line in normalized.split('\n') {
            let trimmed = line.trim();
            if trimmed.is_empty() || is_metadata_tag_line(trimmed) {
                lines.push(TemplateLine::Passthrough(line.to_string()));
                continue;
            }
            let (prefix, body) = split_leading_timestamps(trimmed);
            let body_trimmed = body.trim();
            if body_trimmed.is_empty() {
                lines.push(TemplateLine::Passthrough(line.to_string()));
                continue;
            }
            let index = translatable.len() + 1;
            translatable.push(body_trimmed.to_string());
            lines.push(TemplateLine::Translatable {
                index,
                prefix: prefix.to_string(),
                text: body_trimmed.to_string(),
            });
        }
        Self {
            lines,
            translatable,
        }
    }

    /// 需要翻译的行数。
    pub fn translatable_count(&self) -> usize {
        self.translatable.len()
    }

    /// 构造整首歌上下文提示词（每行以 `编号| 原文` 标注，要求模型严格按同编号逐行返回）。
    pub fn build_prompt(
        &self,
        target_lang: &str,
        title: Option<&str>,
        artist: Option<&str>,
    ) -> (String, String) {
        let system = format!(
            "You are a professional lyric translator. Translate every numbered lyric line into \
             {target_lang} using the whole song as context so tone, metaphors, pronouns, and \
             repeated choruses stay natural and consistent.\n\
             Rules:\n\
             1. Keep EXACTLY the same line numbers in `N| translation` format (one per line).\n\
             2. Do NOT merge, split, omit, or reorder lines, and do NOT add explanations or timestamps.\n\
             3. If a line is already in {target_lang} or is purely vocalization (e.g. 'la la la'), keep it concise and natural."
        );
        let mut user = String::new();
        if let Some(t) = title.map(str::trim).filter(|s| !s.is_empty()) {
            user.push_str("Song: ");
            user.push_str(t);
            if let Some(a) = artist.map(str::trim).filter(|s| !s.is_empty()) {
                user.push_str(" - ");
                user.push_str(a);
            }
            user.push('\n');
        }
        user.push_str("Lyrics:\n");
        for (i, text) in self.translatable.iter().enumerate() {
            user.push_str(&format!("{}| {}\n", i + 1, text));
        }
        (system, user)
    }

    /// 解析模型返回文本并按严格编号回填原始 `[mm:ss.xx]` 时间戳。
    pub fn render(&self, model_output: &str, bilingual: bool) -> (String, usize) {
        let parsed = parse_numbered_output(model_output, self.translatable.len());
        let mut out = Vec::with_capacity(self.lines.len() * if bilingual { 2 } else { 1 });
        let mut aligned = 0usize;

        for item in &self.lines {
            match item {
                TemplateLine::Passthrough(raw) => out.push(raw.clone()),
                TemplateLine::Translatable {
                    index,
                    prefix,
                    text,
                } => {
                    let translated = parsed
                        .get(index)
                        .map(|s| s.trim())
                        .filter(|s| !s.is_empty());
                    if let Some(tr) = translated {
                        aligned += 1;
                        if bilingual {
                            out.push(format!("{prefix}{text}"));
                            // 若译文与原文完全一致，避免在界面上重复显示两行相同文字。
                            if !tr.eq_ignore_ascii_case(text) {
                                out.push(format!("{prefix}{tr}"));
                            }
                        } else {
                            out.push(format!("{prefix}{tr}"));
                        }
                    } else {
                        out.push(format!("{prefix}{text}"));
                    }
                }
            }
        }
        (out.join("\n"), aligned)
    }
}

fn is_metadata_tag_line(trimmed: &str) -> bool {
    let Some(inner) = trimmed.strip_prefix('[').and_then(|s| s.strip_suffix(']')) else {
        return false;
    };
    if inner.contains(']') || inner.contains('[') {
        return false;
    }
    let Some((key, _)) = inner.split_once(':') else {
        return false;
    };
    !key.is_empty() && key.bytes().all(|b| b.is_ascii_alphabetic() || b == b'#')
}

fn split_leading_timestamps(line: &str) -> (&str, &str) {
    let bytes = line.as_bytes();
    let mut pos = 0;
    while pos < bytes.len() && bytes[pos] == b'[' {
        let Some(rel_end) = line[pos + 1..].find(']') else {
            break;
        };
        let tag = &line[pos + 1..pos + 1 + rel_end];
        if !is_lrc_timestamp(tag) {
            break;
        }
        pos += rel_end + 2;
    }
    (&line[..pos], &line[pos..])
}

fn is_lrc_timestamp(tag: &str) -> bool {
    let Some((min, rest)) = tag.split_once(':') else {
        return false;
    };
    if !(1..=3).contains(&min.len()) || !min.bytes().all(|b| b.is_ascii_digit()) {
        return false;
    }
    let (sec, frac) = match rest.split_once(['.', ':']) {
        Some((s, f)) => (s, Some(f)),
        None => (rest, None),
    };
    if !(1..=2).contains(&sec.len()) || !sec.bytes().all(|b| b.is_ascii_digit()) {
        return false;
    }
    frac.is_none_or(|f| (1..=3).contains(&f.len()) && f.bytes().all(|b| b.is_ascii_digit()))
}

fn strip_think_blocks(raw: &str) -> String {
    let mut text = raw.to_string();
    while let (Some(start), Some(end)) = (text.find("<think>"), text.find("</think>")) {
        if end < start {
            break;
        }
        text.replace_range(start..end + "</think>".len(), "");
    }
    text
}

/// 容错解析模型输出的编号译文：支持 `1| ...`、`1. ...`、`1: ...` 与代码块包裹；
/// 若未带编号但非空行数与 `expected` 精确相等，则按顺序兜底对齐。
pub fn parse_numbered_output(raw: &str, expected: usize) -> BTreeMap<usize, String> {
    let cleaned = strip_think_blocks(raw);
    let mut map = BTreeMap::new();
    let mut plain_lines = Vec::new();

    for line in cleaned.replace("\r\n", "\n").lines() {
        let s = line.trim();
        if s.is_empty() || s.starts_with("```") {
            continue;
        }
        if let Some((num, rest)) = parse_numbered_prefix(s) {
            if num >= 1 && num <= expected {
                map.insert(num, rest.trim().to_string());
                continue;
            }
        }
        plain_lines.push(s.to_string());
    }

    if map.is_empty() && expected > 0 && plain_lines.len() == expected {
        for (i, line) in plain_lines.into_iter().enumerate() {
            map.insert(i + 1, line);
        }
    }
    map
}

fn parse_numbered_prefix(s: &str) -> Option<(usize, &str)> {
    let digits_len = s.bytes().take_while(u8::is_ascii_digit).count();
    if digits_len == 0 {
        return None;
    }
    let num = s[..digits_len].parse::<usize>().ok()?;
    let after = s[digits_len..].trim_start();
    let rest = after
        .strip_prefix('|')
        .or_else(|| after.strip_prefix('.'))
        .or_else(|| after.strip_prefix(':'))
        .or_else(|| after.strip_prefix(')'))
        .or_else(|| after.strip_prefix('、'))?;
    Some((num, rest))
}

/// OpenAI 兼容 / Ollama / 本地 `llama-server` 接口配置。
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct OpenAiTranslatorConfig {
    /// 基础 URL（例如 `http://127.0.0.1:11434/v1` 或 `https://api.openai.com/v1`）。
    pub base_url: String,
    /// 模型名称（例如 `hy-mt3-1.8b`、`qwen3:4b`、`gpt-4o-mini`）。
    pub model: String,
    /// 可选 API Key（本地 Ollama / llama-server 可留空）。
    pub api_key: Option<String>,
    /// 单次整首翻译超时秒数（默认 90 秒）。
    pub timeout_secs: u64,
}

impl Default for OpenAiTranslatorConfig {
    fn default() -> Self {
        Self {
            base_url: "http://127.0.0.1:11434/v1".into(),
            model: "hy-mt3-1.8b".into(),
            api_key: None,
            timeout_secs: 90,
        }
    }
}

/// OpenAI 兼容 Chat Completions 翻译器（支持 Ollama、vLLM、`llama-server` 及云端兼容接口）。
#[derive(Debug, Clone)]
pub struct OpenAiCompatibleTranslator {
    config: OpenAiTranslatorConfig,
    client: reqwest::Client,
    backend_label: &'static str,
}

impl OpenAiCompatibleTranslator {
    /// 创建客户端并校验 `base_url` 与 `model`。
    pub fn new(config: OpenAiTranslatorConfig) -> Result<Self> {
        Self::with_backend_label(config, "openai_compatible")
    }

    /// 创建指定后端标签的客户端（供本地 `llama-server` 复用）。
    pub fn with_backend_label(
        config: OpenAiTranslatorConfig,
        backend_label: &'static str,
    ) -> Result<Self> {
        let parsed = url::Url::parse(config.base_url.trim())
            .map_err(|_| LekisError::invalid("翻译接口地址格式无效"))?;
        if !matches!(parsed.scheme(), "http" | "https") {
            return Err(LekisError::invalid("翻译接口仅支持 http / https"));
        }
        if config.model.trim().is_empty() {
            return Err(LekisError::invalid("翻译模型名称不能为空"));
        }
        let timeout = Duration::from_secs(config.timeout_secs.clamp(5, 300));
        let client = reqwest::Client::builder()
            .timeout(timeout)
            .build()
            .map_err(|e| LekisError::internal(format!("初始化翻译 HTTP 客户端失败：{e}")))?;
        Ok(Self {
            config,
            client,
            backend_label,
        })
    }

    fn endpoint(&self) -> String {
        let trimmed = self.config.base_url.trim().trim_end_matches('/');
        if trimmed.ends_with("/chat/completions") {
            trimmed.to_string()
        } else {
            format!("{trimmed}/chat/completions")
        }
    }
}

#[derive(Deserialize)]
struct ChatCompletionResponse {
    choices: Vec<ChatChoice>,
}

#[derive(Deserialize)]
struct ChatChoice {
    message: ChatMessage,
}

#[derive(Deserialize)]
struct ChatMessage {
    #[serde(default)]
    content: Option<String>,
}

#[async_trait]
impl LyricsTranslator for OpenAiCompatibleTranslator {
    fn backend_name(&self) -> &'static str {
        self.backend_label
    }

    fn model_name(&self) -> &str {
        self.config.model.trim()
    }

    async fn translate(&self, request: &TranslationRequest) -> Result<TranslationResult> {
        let target_lang = request.target_lang.trim();
        if target_lang.is_empty() {
            return Err(LekisError::invalid("目标语言不能为空"));
        }
        let template = LrcTemplate::parse(&request.lyrics);
        let total = template.translatable_count();
        if total == 0 {
            return Ok(TranslationResult {
                backend: self.backend_label.to_string(),
                model: self.model_name().to_string(),
                translated_lrc: request.lyrics.clone(),
                aligned_lines: 0,
                total_lines: 0,
            });
        }
        let (system, user) = template.build_prompt(
            target_lang,
            request.title.as_deref(),
            request.artist.as_deref(),
        );
        let body = serde_json::json!({
            "model": self.model_name(),
            "temperature": 0.2,
            "messages": [
                { "role": "system", "content": system },
                { "role": "user", "content": user }
            ]
        });
        let mut req = self.client.post(self.endpoint()).json(&body);
        if let Some(key) = self
            .config
            .api_key
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty())
        {
            req = req.bearer_auth(key);
        }
        let resp = req
            .send()
            .await
            .map_err(|e| LekisError::new(ErrorCode::Network, format!("翻译请求失败：{e}")))?;
        let status = resp.status();
        if status == reqwest::StatusCode::UNAUTHORIZED || status == reqwest::StatusCode::FORBIDDEN {
            return Err(LekisError::new(
                ErrorCode::Auth,
                format!("翻译接口鉴权失败（HTTP {}）", status.as_u16()),
            ));
        }
        if status == reqwest::StatusCode::TOO_MANY_REQUESTS {
            return Err(LekisError::new(
                ErrorCode::RateLimited,
                "翻译接口触发限流（HTTP 429）",
            ));
        }
        if !status.is_success() {
            let err_body = resp.text().await.unwrap_or_default();
            let snippet: String = err_body.trim().chars().take(240).collect();
            let suffix = if snippet.is_empty() {
                String::new()
            } else {
                format!("：{snippet}")
            };
            return Err(LekisError::new(
                ErrorCode::Network,
                format!("翻译接口返回 HTTP {}{suffix}", status.as_u16()),
            ));
        }
        let payload: ChatCompletionResponse = resp
            .json()
            .await
            .map_err(|e| LekisError::new(ErrorCode::Decode, format!("翻译响应解析失败：{e}")))?;
        let content = payload
            .choices
            .into_iter()
            .next()
            .and_then(|c| c.message.content)
            .filter(|s| !s.trim().is_empty())
            .ok_or_else(|| LekisError::new(ErrorCode::Decode, "翻译响应缺少有效文本内容"))?;
        let (translated_lrc, aligned_lines) = template.render(&content, request.bilingual);
        if aligned_lines == 0 {
            return Err(LekisError::new(
                ErrorCode::Decode,
                "模型输出无法与歌词行号对齐",
            ));
        }
        Ok(TranslationResult {
            backend: self.backend_label.to_string(),
            model: self.model_name().to_string(),
            translated_lrc,
            aligned_lines,
            total_lines: total,
        })
    }
}

/// 可选离线翻译 GGUF 模型目录条目（绝不内置于主安装包，仅按需下载）。
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct HyMtModelSpec {
    /// 唯一 ID（同时用于文件名安全前缀）。
    pub id: String,
    /// 展示名。
    pub display_name: String,
    /// 量化后的文件名。
    pub file_name: String,
    /// 开源许可证（必须与 MPL-2.0 / `cargo-deny` 兼容）。
    pub license: String,
    /// 预计下载体积（MB）。
    pub approx_size_mb: u32,
    /// 建议最低设备内存（MB），安卓低端机据此提示防 OOM。
    pub min_ram_mb: u32,
    /// 可选官方下载地址（支持用户自定义镜像覆盖）。
    pub default_url: String,
    /// 可选 SHA-256 十六进制校验和（非空时强制校验）。
    pub sha256: Option<String>,
}

/// 默认推荐的 2026 轻量离线翻译模型 ID（`Hy-MT3 1.8B Q4_K_M`，Apache-2.0）。
pub const DEFAULT_HYMT_MODEL_ID: &str = "hy-mt3-1.8b-q4_k_m";

/// 返回精选的 2026 轻量开源离线翻译模型（单一推荐，避免冗余选择）。
///
/// 本项目及开发者与第三方模型提供方无任何商业或利益关系，仅基于体积、翻译质量、
/// 102 语种覆盖与 Apache-2.0 协议兼容性进行客观筛选；用户可随时替换自定义镜像 URL
/// 或改用 Ollama / OpenAI 兼容接口。
pub fn known_hymt_models() -> Vec<HyMtModelSpec> {
    vec![HyMtModelSpec {
        id: DEFAULT_HYMT_MODEL_ID.into(),
        display_name: "Hy-MT3 1.8B (Q4_K_M · 2026-11)".into(),
        file_name: "Hy-MT3-1.8B-Q4_K_M.gguf".into(),
        license: "Apache-2.0".into(),
        approx_size_mb: 1286,
        min_ram_mb: 4096,
        default_url:
            "https://huggingface.co/tencent/Hy-MT3-1.8B-GGUF/resolve/main/Hy-MT3-1.8B-Q4_K_M.gguf"
                .into(),
        sha256: Some("bae6e591103654ff43ef0de7d1492f6e6df1f955505f6bb2cc52e86fc399a942".into()),
    }]
}

/// 离线 GGUF 模型本地存储与下载管理器（按需下载、SHA-256 校验、删除释放空间）。
#[derive(Debug, Clone)]
pub struct HyMtModelManager {
    models_dir: PathBuf,
}

impl HyMtModelManager {
    /// 指定模型存放目录（通常为 `<app_data>/models/lyrics-translator`）。
    pub fn new(models_dir: impl Into<PathBuf>) -> Self {
        Self {
            models_dir: models_dir.into(),
        }
    }

    /// 校验文件名只包含单层安全路径段，防止路径穿越。
    pub fn model_path(&self, file_name: &str) -> Result<PathBuf> {
        let p = Path::new(file_name);
        let valid = !file_name.is_empty()
            && !file_name.contains(['/', '\\'])
            && matches!(
                p.components().collect::<Vec<_>>().as_slice(),
                [std::path::Component::Normal(_)]
            );
        if !valid {
            return Err(LekisError::invalid("模型文件名非法"));
        }
        Ok(self.models_dir.join(file_name))
    }

    /// 检查模型文件是否已下载且非空。
    pub fn is_installed(&self, file_name: &str) -> bool {
        self.model_path(file_name)
            .ok()
            .and_then(|p| std::fs::metadata(p).ok())
            .is_some_and(|m| m.is_file() && m.len() > 0)
    }

    /// 计算模型目录下所有 `.gguf` 文件占用的总字节数。
    pub fn installed_bytes(&self) -> u64 {
        let Ok(rd) = std::fs::read_dir(&self.models_dir) else {
            return 0;
        };
        rd.filter_map(|e| e.ok())
            .filter(|e| {
                e.path()
                    .extension()
                    .and_then(|s| s.to_str())
                    .is_some_and(|ext| ext.eq_ignore_ascii_case("gguf"))
            })
            .filter_map(|e| e.metadata().ok())
            .filter(|m| m.is_file())
            .map(|m| m.len())
            .sum()
    }

    /// 删除已下载的模型文件释放磁盘空间（同时清理残留 `.part`）。
    pub async fn delete_model(&self, file_name: &str) -> Result<()> {
        let path = self.model_path(file_name)?;
        let part = path.with_extension("gguf.part");
        for target in [path, part] {
            match tokio::fs::remove_file(&target).await {
                Ok(()) => {}
                Err(e) if e.kind() == std::io::ErrorKind::NotFound => {}
                Err(e) => return Err(e.into()),
            }
        }
        Ok(())
    }

    /// 流式下载模型到 `.part` 临时文件，实时回调 `(downloaded, total)`，校验 SHA-256 后原子落盘。
    pub async fn download_model<F>(
        &self,
        url: &str,
        file_name: &str,
        expected_sha256: Option<&str>,
        mut on_progress: F,
    ) -> Result<PathBuf>
    where
        F: FnMut(u64, Option<u64>),
    {
        let parsed =
            url::Url::parse(url.trim()).map_err(|_| LekisError::invalid("模型下载地址无效"))?;
        if !matches!(parsed.scheme(), "http" | "https") {
            return Err(LekisError::invalid("模型下载地址仅支持 http / https"));
        }
        let target = self.model_path(file_name)?;
        tokio::fs::create_dir_all(&self.models_dir).await?;
        let part = target.with_extension("gguf.part");

        let client = reqwest::Client::builder()
            .connect_timeout(Duration::from_secs(20))
            .build()
            .map_err(|e| LekisError::internal(format!("创建下载客户端失败：{e}")))?;
        let resp =
            client.get(parsed).send().await.map_err(|e| {
                LekisError::new(ErrorCode::Network, format!("模型下载请求失败：{e}"))
            })?;
        if !resp.status().is_success() {
            return Err(LekisError::new(
                ErrorCode::Network,
                format!("模型下载返回 HTTP {}", resp.status().as_u16()),
            ));
        }
        let total = resp.content_length();
        let mut file = tokio::fs::File::create(&part).await?;
        let mut hasher = Sha256::new();
        let mut downloaded = 0u64;
        let mut stream = resp.bytes_stream();
        while let Some(chunk) = stream.next().await {
            let chunk = chunk
                .map_err(|e| LekisError::new(ErrorCode::Network, format!("模型下载中断：{e}")))?;
            use tokio::io::AsyncWriteExt;
            file.write_all(&chunk).await?;
            hasher.update(&chunk);
            downloaded += chunk.len() as u64;
            on_progress(downloaded, total);
        }
        use tokio::io::AsyncWriteExt;
        file.flush().await?;
        drop(file);

        let actual_hex = hex::encode(hasher.finalize());
        if let Some(expected) = expected_sha256.map(str::trim).filter(|s| !s.is_empty()) {
            if !actual_hex.eq_ignore_ascii_case(expected) {
                let _ = tokio::fs::remove_file(&part).await;
                return Err(LekisError::new(
                    ErrorCode::Io,
                    format!("模型 SHA-256 校验失败：期望 {expected}，实际 {actual_hex}"),
                ));
            }
        }
        tokio::fs::rename(&part, &target).await?;
        Ok(target)
    }

    /// 校验本地已有模型文件的 SHA-256 摘要。
    pub async fn verify_sha256(path: &Path, expected_hex: &str) -> Result<bool> {
        let path = path.to_path_buf();
        let expected = expected_hex.trim().to_ascii_lowercase();
        let actual = tokio::task::spawn_blocking(move || -> std::io::Result<String> {
            use std::io::Read;
            let mut f = std::fs::File::open(&path)?;
            let mut hasher = Sha256::new();
            let mut buf = [0u8; 64 * 1024];
            loop {
                let n = f.read(&mut buf)?;
                if n == 0 {
                    break;
                }
                hasher.update(&buf[..n]);
            }
            Ok(hex::encode(hasher.finalize()))
        })
        .await
        .map_err(|e| LekisError::internal(format!("校验任务失败：{e}")))??;
        Ok(actual == expected)
    }
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used)]
mod tests {
    use super::*;

    #[test]
    fn content_hash_normalizes_line_endings() {
        assert_eq!(
            lyrics_content_hash("[00:01.00]a\r\n[00:02.00]b\r\n"),
            lyrics_content_hash("[00:01.00]a\n[00:02.00]b")
        );
    }

    #[test]
    fn template_preserves_metadata_multi_timestamps_and_bilingual_format() {
        let src = "[ti:Night]\n[offset:150]\n\n[00:04.00][01:04.00]Hello moon\n[00:08.50]\n[00:12.34]Stay with me";
        let tpl = LrcTemplate::parse(src);
        assert_eq!(tpl.translatable_count(), 2);

        let reply = "<think>reasoning</think>\n```text\n1| 你好月亮\n2. 留在我身边\n```";
        let (bi, aligned) = tpl.render(reply, true);
        assert_eq!(aligned, 2);
        assert_eq!(
            bi,
            "[ti:Night]\n[offset:150]\n\n\
             [00:04.00][01:04.00]Hello moon\n\
             [00:04.00][01:04.00]你好月亮\n\
             [00:08.50]\n\
             [00:12.34]Stay with me\n\
             [00:12.34]留在我身边"
        );

        let (mono, _) = tpl.render(reply, false);
        assert!(mono.contains("[00:04.00][01:04.00]你好月亮"));
        assert!(!mono.contains("Hello moon"));
    }

    #[test]
    fn plain_line_fallback_aligns_when_counts_match() {
        let parsed = parse_numbered_output("第一句\n第二句", 2);
        assert_eq!(parsed.get(&1).map(String::as_str), Some("第一句"));
        assert_eq!(parsed.get(&2).map(String::as_str), Some("第二句"));
        assert!(parse_numbered_output("只有一句", 2).is_empty());
    }

    #[tokio::test]
    async fn openai_compatible_translator_roundtrips_against_mock_server() {
        use tokio::io::{AsyncReadExt, AsyncWriteExt};
        let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
        let addr = listener.local_addr().unwrap();
        let server = tokio::spawn(async move {
            let (mut sock, _) = listener.accept().await.unwrap();
            let mut buf = [0u8; 4096];
            let _ = sock.read(&mut buf).await;
            let body = r#"{"choices":[{"message":{"content":"1| 月光落在海面上\n2| 直到天亮"}}]}"#;
            let resp = format!(
                "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}",
                body.len()
            );
            sock.write_all(resp.as_bytes()).await.unwrap();
        });

        let tr = OpenAiCompatibleTranslator::new(OpenAiTranslatorConfig {
            base_url: format!("http://{addr}/v1"),
            model: "hy-mt1.5-1.8b".into(),
            api_key: Some("local".into()),
            timeout_secs: 10,
        })
        .unwrap();
        let res = tr
            .translate(&TranslationRequest {
                lyrics: "[00:04.00]Moonlight on the sea\n[00:10.00]Until dawn".into(),
                target_lang: "zh-CN".into(),
                title: Some("Moon".into()),
                artist: None,
                bilingual: true,
            })
            .await
            .unwrap();
        assert_eq!(res.aligned_lines, 2);
        assert_eq!(res.total_lines, 2);
        assert!(res.translated_lrc.contains("[00:04.00]月光落在海面上"));
        assert!(res.translated_lrc.contains("[00:10.00]直到天亮"));
        server.await.unwrap();
    }

    #[tokio::test]
    async fn hymt_model_manager_downloads_verifies_sha256_and_deletes() {
        use tokio::io::{AsyncReadExt, AsyncWriteExt};
        let payload = b"fake-gguf-model-payload";
        let expected = hex::encode(Sha256::digest(payload));
        let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
        let addr = listener.local_addr().unwrap();
        let server = tokio::spawn(async move {
            let (mut sock, _) = listener.accept().await.unwrap();
            let mut buf = [0u8; 1024];
            let _ = sock.read(&mut buf).await;
            let header = format!(
                "HTTP/1.1 200 OK\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
                payload.len()
            );
            sock.write_all(header.as_bytes()).await.unwrap();
            sock.write_all(payload).await.unwrap();
        });

        let root = std::env::temp_dir().join(format!(
            "lekis-hymt-test-{}-{}",
            std::process::id(),
            std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        ));
        let mgr = HyMtModelManager::new(&root);
        assert!(mgr.model_path("../escape.gguf").is_err());

        let mut last_done = 0u64;
        let saved = mgr
            .download_model(
                &format!("http://{addr}/model.gguf"),
                "test.gguf",
                Some(&expected),
                |done, _| last_done = done,
            )
            .await
            .unwrap();
        assert_eq!(last_done, payload.len() as u64);
        assert!(mgr.is_installed("test.gguf"));
        assert_eq!(mgr.installed_bytes(), payload.len() as u64);
        assert!(HyMtModelManager::verify_sha256(&saved, &expected)
            .await
            .unwrap());

        mgr.delete_model("test.gguf").await.unwrap();
        assert!(!mgr.is_installed("test.gguf"));
        let _ = std::fs::remove_dir_all(&root);
        server.await.unwrap();
    }

    #[test]
    fn curated_catalog_exposes_single_latest_apache_model() {
        let models = known_hymt_models();
        assert_eq!(models.len(), 1);
        let m = &models[0];
        assert_eq!(m.id, DEFAULT_HYMT_MODEL_ID);
        assert_eq!(m.license, "Apache-2.0");
        assert!(m.sha256.as_deref().is_some_and(|s| s.len() == 64));
    }
}
