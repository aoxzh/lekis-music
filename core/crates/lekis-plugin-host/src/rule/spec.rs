//! 声明式社区音源规则数据结构与静态校验。

use super::{MAX_HTTP_STEPS, MAX_REGEX_SIZE};
use crate::manifest::Capability;
use lekis_types::{LekisError, Result};
use regex::{Regex, RegexBuilder};
use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::collections::BTreeMap;

/// 声明式规则顶层定义（可内联于 `plugin.json` 的 `rule` 字段，或放在 `entry` 指向的 JSON 文件中）。
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RuleSpec {
    /// 规则站点基础地址（HTTPS，供 `{{baseUrl}}` 模板和相对链接补全使用）。
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub base_url: Option<String>,
    /// 所有请求默认附带的 HTTP 请求头。
    #[serde(default, skip_serializing_if = "BTreeMap::is_empty")]
    pub headers: BTreeMap<String, String>,
    /// 将 Lekis 标准音质（`lossless` / `high` / `normal` / `low`）映射为上游接口参数。
    #[serde(default, skip_serializing_if = "BTreeMap::is_empty")]
    pub quality_map: BTreeMap<String, String>,
    /// 搜索曲目规则。
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub search: Option<SearchRule>,
    /// 播放地址解析规则。
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub stream: Option<StreamRule>,
    /// 公开目录 / 榜单 / 歌单浏览规则。
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub browse: Option<BrowseRule>,
    /// 歌词解析规则。
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub lyrics: Option<LyricsRule>,
    /// 官方视频页规则（仅返回页面 HTTPS 链接）。
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub video: Option<VideoRule>,
}

/// 单次 HTTP 请求模板。
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RequestSpec {
    /// HTTP 方法（默认 `GET`）。
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub method: Option<String>,
    /// 目标 URL 模板（必须是已声明域名内的 HTTPS 地址）。
    pub url: String,
    /// 查询参数模板。
    #[serde(default, skip_serializing_if = "BTreeMap::is_empty")]
    pub query: BTreeMap<String, String>,
    /// 请求头模板（会与规则顶层 `headers` 合并）。
    #[serde(default, skip_serializing_if = "BTreeMap::is_empty")]
    pub headers: BTreeMap<String, String>,
    /// 可选请求体模板。
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub body: Option<String>,
    /// 可选单步超时（毫秒，最大 60000）。
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub timeout_ms: Option<u64>,
}

/// 链式请求中的前置步骤：发请求并提取变量写入 `{{vars.<key>}}`。
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct HttpStepSpec {
    /// 本步 HTTP 请求。
    pub request: RequestSpec,
    /// 从本步响应中提取变量供后续步骤使用。
    #[serde(default, skip_serializing_if = "BTreeMap::is_empty")]
    pub extract: BTreeMap<String, FieldExtractor>,
}

/// 分页参数策略。
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PageParamRule {
    /// 起始页码或偏移量（默认 `1`）。
    #[serde(default = "default_page_start")]
    pub start: u64,
    /// `"page"`（按页递增，默认）或 `"offset"`（按 `limit` 递增）。
    #[serde(default = "default_page_mode")]
    pub mode: String,
}

fn default_page_start() -> u64 {
    1
}

fn default_page_mode() -> String {
    "page".to_string()
}

/// 曲目字段映射。
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TrackFieldsRule {
    /// 上游曲目唯一 ID（必填）。
    pub id: FieldExtractor,
    /// 曲目标题（必填）。
    pub title: FieldExtractor,
    /// 艺人名（支持数组、字符串或逗号分隔）。
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub artists: Option<FieldExtractor>,
    /// 专辑名（可选）。
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub album: Option<FieldExtractor>,
    /// 时长（毫秒，可选；若是秒或 `mm:ss` 可配合 `transform: ["secToMs"]` / `["mmssToMs"]`）。
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub duration_ms: Option<FieldExtractor>,
    /// 封面 URL（可选）。
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub artwork_url: Option<FieldExtractor>,
    /// 是否需要登录（可选）。
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub requires_sign_in: Option<FieldExtractor>,
}

/// 搜索能力规则。
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SearchRule {
    /// 可选前置链式请求（例如先拿签名/令牌）。
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub steps: Vec<HttpStepSpec>,
    /// 主搜索请求。
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub request: Option<RequestSpec>,
    /// 从响应中提取曲目数组（JSONPath 如 `$.data.songs[*]`，或带 `all: true` 的正则）。
    pub list: FieldExtractor,
    /// 每条曲目的字段提取规则。
    pub fields: TrackFieldsRule,
    /// 可选下一页游标提取。
    #[serde(default, alias = "next", skip_serializing_if = "Option::is_none")]
    pub next_cursor: Option<FieldExtractor>,
    /// 可选页码/偏移量自动翻页规则。
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub page_param: Option<PageParamRule>,
}

/// 播放地址解析规则。
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct StreamRule {
    /// 可选前置链式请求。
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub steps: Vec<HttpStepSpec>,
    /// 可选单步请求（若同时省略 `steps` 与 `request`，则直接渲染 `url` 模板）。
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub request: Option<RequestSpec>,
    /// 最终音频流 URL 提取器（必须落在 `permissions.network` 声明的 HTTPS 域名内）。
    pub url: FieldExtractor,
    /// 可选音频流请求头模板（域名须在 `permissions.requestHeaders` 中声明）。
    #[serde(default, skip_serializing_if = "BTreeMap::is_empty")]
    pub headers: BTreeMap<String, String>,
    /// 可选 MIME 类型提取器。
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub mime_type: Option<FieldExtractor>,
    /// 可选签名有效期（秒，宿主自动换算为 `expiresAt` 毫秒时间戳）。
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub ttl_sec: Option<u64>,
    /// 可选过期时间戳提取器（Unix 毫秒时间戳；优先于 `ttlSec`）。
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub expires_at: Option<FieldExtractor>,
}

/// 浏览根目录下的静态入口项。
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct StaticBrowseItem {
    /// `"folder"` / `"playlist"` / `"chart"` / `"album"` / `"artist"`。
    #[serde(default = "default_folder_kind")]
    pub kind: String,
    /// 点击后传入 `browse({ path })` 的路径 ID。
    pub id: String,
    /// 展示标题。
    pub title: String,
    /// 可选副标题。
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub subtitle: Option<String>,
    /// 可选封面 URL。
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub artwork_url: Option<String>,
}

fn default_folder_kind() -> String {
    "folder".to_string()
}

/// 目录项字段映射（用于返回文件夹/榜单/歌单/专辑列表）。
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct FolderFieldsRule {
    /// 目录 ID / 路径。
    pub id: FieldExtractor,
    /// 标题。
    pub title: FieldExtractor,
    /// 可选副标题。
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub subtitle: Option<FieldExtractor>,
    /// 可选封面。
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub artwork_url: Option<FieldExtractor>,
    /// 可选动态项类型提取（覆盖 `itemKind`）。
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub kind: Option<FieldExtractor>,
}

/// 动态浏览抓取配置。
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BrowseFetchRule {
    /// 可选前置步骤。
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub steps: Vec<HttpStepSpec>,
    /// 抓取请求。
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub request: Option<RequestSpec>,
    /// 列表提取器。
    pub list: FieldExtractor,
    /// 列表项默认类型：`"track"` / `"folder"` / `"playlist"` / `"chart"` / `"album"` / `"artist"`。
    #[serde(default = "default_folder_kind")]
    pub item_kind: String,
    /// 当 `item_kind == "track"` 时使用的曲目字段映射。
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub track_fields: Option<TrackFieldsRule>,
    /// 当 `item_kind != "track"` 时使用的目录字段映射。
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub folder_fields: Option<FolderFieldsRule>,
    /// 可选下一页游标提取。
    #[serde(default, alias = "next", skip_serializing_if = "Option::is_none")]
    pub next_cursor: Option<FieldExtractor>,
    /// 可选页码翻页配置。
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub page_param: Option<PageParamRule>,
}

/// 路径前缀路由规则（例如 `prefix: "playlist:"` 匹配 `playlist:123`，`{{param}}` 为 `123`）。
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BrowseRouteRule {
    /// 匹配的路径前缀（空字符串作兜底）。
    pub prefix: String,
    /// 命中后的抓取与解析规则。
    #[serde(flatten)]
    pub fetch: BrowseFetchRule,
}

/// 公开浏览规则。
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BrowseRule {
    /// 根目录静态入口列表。
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub root: Vec<StaticBrowseItem>,
    /// 根目录动态抓取（可与 `root` 合并展示）。
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub root_request: Option<BrowseFetchRule>,
    /// 子路径前缀路由表。
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub routes: Vec<BrowseRouteRule>,
}

/// 歌词规则。
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LyricsRule {
    /// 可选前置步骤。
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub steps: Vec<HttpStepSpec>,
    /// 歌词请求。
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub request: Option<RequestSpec>,
    /// 歌词正文提取器。
    pub content: FieldExtractor,
    /// 可选翻译歌词提取器。
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub translation: Option<FieldExtractor>,
    /// 歌词格式：`"plain"` / `"lrc"`（默认）/ `"enhanced_lrc"` / `"ttml"`。
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub format: Option<String>,
    /// 可选置信度提示（0~1）。
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub confidence: Option<f32>,
}

/// 官方视频页规则。
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct VideoRule {
    /// 可选前置步骤。
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub steps: Vec<HttpStepSpec>,
    /// 可选请求。
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub request: Option<RequestSpec>,
    /// 官方视频页 HTTPS 链接提取器。
    pub url: FieldExtractor,
    /// 可选页面标题提取器。
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub title: Option<FieldExtractor>,
}

/// 字段提取器：既可简写为字符串（JSONPath / 模板 / 字面量），也可写成对象组合正则与变换管道。
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(untagged)]
pub enum FieldExtractor {
    /// 简写：`$.xxx` 走 JSONPath（支持 `||` 回退），含 `{{...}}` 走模板，其余为字面量。
    Expr(String),
    /// 完整提取器定义。
    Detailed(DetailedExtractor),
}

/// 完整字段提取器。
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DetailedExtractor {
    /// JSONPath 表达式（支持 `||` 备选链）。
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub path: Option<String>,
    /// Rust 线性时间正则（在原始文本或 `path` 结果字符串上匹配）。
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub regex: Option<String>,
    /// 正则捕获组编号（数字）或命名组名（字符串），默认捕获组 1（无捕获组时取组 0）。
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub group: Option<Value>,
    /// 是否提取所有正则匹配为数组（用于 HTML 页面列表抽取，每个匹配暴露 `"0"`, `"1"`, 命名组等键）。
    #[serde(default)]
    pub all: bool,
    /// 模板字符串（`{{value}}` 表示前置提取值，也可引用 `{{vars.*}}` / `{{setting.*}}` / `{{$.field}}`）。
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub template: Option<String>,
    /// 缺省值（提取为空时回退）。
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub default: Option<Value>,
    /// 顺序应用的变换管道。
    #[serde(default, alias = "transforms", skip_serializing_if = "Vec::is_empty")]
    pub transform: Vec<TransformOp>,
}

/// 字段变换操作。
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(untagged)]
pub enum TransformOp {
    /// 无参变换名称：`trim` / `htmlUnescape` / `urlEncode` / `urlDecode` / `lower` / `upper` /
    /// `secToMs` / `mmssToMs` / `first` / `jsonParse` / `absUrl` / `join`。
    Simple(String),
    /// 带参变换对象：`{ "prefix": "..." }` / `{ "suffix": "..." }` / `{ "join": ", " }` /
    /// `{ "split": "," }` / `{ "replace": ["from", "to"] }` / `{ "regexReplace": ["pat", "to"] }`。
    Param(BTreeMap<String, Value>),
}

impl RuleSpec {
    /// 解析并校验声明式规则 JSON。
    pub fn parse(value: &Value) -> Result<Self> {
        let spec: Self = serde_json::from_value(value.clone())
            .map_err(|e| LekisError::invalid(format!("声明式规则格式无效：{e}")))?;
        spec.validate()?;
        Ok(spec)
    }

    /// 静态校验：检查正则合法性、步数上限、必填字段与 HTTPS 约束。
    pub fn validate(&self) -> Result<()> {
        if let Some(base) = &self.base_url {
            validate_base_url(base)?;
        }
        if self.search.is_none()
            && self.stream.is_none()
            && self.browse.is_none()
            && self.lyrics.is_none()
            && self.video.is_none()
        {
            return Err(LekisError::invalid(
                "声明式规则至少需要定义 search、stream、browse、lyrics 或 video 之一",
            ));
        }
        if let Some(search) = &self.search {
            validate_steps(&search.steps, search.request.is_some())?;
            validate_extractor(&search.list)?;
            validate_track_fields(&search.fields)?;
            if let Some(next) = &search.next_cursor {
                validate_extractor(next)?;
            }
        }
        if let Some(stream) = &self.stream {
            if stream.steps.len() + usize::from(stream.request.is_some()) > MAX_HTTP_STEPS {
                return Err(LekisError::invalid(format!(
                    "stream 请求步数不能超过 {MAX_HTTP_STEPS}"
                )));
            }
            for step in &stream.steps {
                validate_step(step)?;
            }
            validate_extractor(&stream.url)?;
            if let Some(mime) = &stream.mime_type {
                validate_extractor(mime)?;
            }
            if let Some(expires_at) = &stream.expires_at {
                validate_extractor(expires_at)?;
            }
        }
        if let Some(browse) = &self.browse {
            if let Some(root_req) = &browse.root_request {
                validate_browse_fetch(root_req)?;
            }
            for route in &browse.routes {
                validate_browse_fetch(&route.fetch)?;
            }
        }
        if let Some(lyrics) = &self.lyrics {
            if lyrics.steps.len() + usize::from(lyrics.request.is_some()) > MAX_HTTP_STEPS {
                return Err(LekisError::invalid(format!(
                    "lyrics 请求步数不能超过 {MAX_HTTP_STEPS}"
                )));
            }
            for step in &lyrics.steps {
                validate_step(step)?;
            }
            validate_extractor(&lyrics.content)?;
            if let Some(t) = &lyrics.translation {
                validate_extractor(t)?;
            }
        }
        if let Some(video) = &self.video {
            if video.steps.len() + usize::from(video.request.is_some()) > MAX_HTTP_STEPS {
                return Err(LekisError::invalid(format!(
                    "video 请求步数不能超过 {MAX_HTTP_STEPS}"
                )));
            }
            for step in &video.steps {
                validate_step(step)?;
            }
            validate_extractor(&video.url)?;
            if let Some(t) = &video.title {
                validate_extractor(t)?;
            }
        }
        Ok(())
    }

    /// 本规则实际声明的能力集合。
    pub fn capabilities(&self) -> Vec<Capability> {
        let mut caps = Vec::new();
        if self.search.is_some() {
            caps.push(Capability::Search);
        }
        if self.browse.is_some() {
            caps.push(Capability::Browse);
        }
        if self.stream.is_some() {
            caps.push(Capability::Stream);
        }
        if self.lyrics.is_some() {
            caps.push(Capability::Lyrics);
        }
        if self.video.is_some() {
            caps.push(Capability::Video);
        }
        caps
    }
}

fn validate_base_url(raw: &str) -> Result<()> {
    let parsed = url::Url::parse(raw.trim())
        .map_err(|e| LekisError::invalid(format!("baseUrl 无效：{e}")))?;
    let host = parsed.host_str().unwrap_or_default();
    let is_local = host == "localhost" || host == "127.0.0.1";
    if parsed.scheme() != "https" && !(parsed.scheme() == "http" && is_local) {
        return Err(LekisError::invalid(
            "baseUrl 必须使用 HTTPS（或本地 localhost 调试地址）",
        ));
    }
    if !parsed.username().is_empty() || parsed.password().is_some() {
        return Err(LekisError::invalid("baseUrl 不能包含用户名或密码"));
    }
    Ok(())
}

fn validate_steps(steps: &[HttpStepSpec], has_main: bool) -> Result<()> {
    let total = steps.len() + usize::from(has_main);
    if total == 0 {
        return Err(LekisError::invalid(
            "搜索或动态浏览规则至少需要一个 HTTP 请求",
        ));
    }
    if total > MAX_HTTP_STEPS {
        return Err(LekisError::invalid(format!(
            "单次规则调用最多允许 {MAX_HTTP_STEPS} 步 HTTP 请求"
        )));
    }
    for step in steps {
        validate_step(step)?;
    }
    Ok(())
}

fn validate_step(step: &HttpStepSpec) -> Result<()> {
    if step.request.url.trim().is_empty() {
        return Err(LekisError::invalid("规则步骤的 request.url 不能为空"));
    }
    for extractor in step.extract.values() {
        validate_extractor(extractor)?;
    }
    Ok(())
}

fn validate_browse_fetch(fetch: &BrowseFetchRule) -> Result<()> {
    validate_steps(&fetch.steps, fetch.request.is_some())?;
    validate_extractor(&fetch.list)?;
    if let Some(tf) = &fetch.track_fields {
        validate_track_fields(tf)?;
    }
    if let Some(ff) = &fetch.folder_fields {
        validate_extractor(&ff.id)?;
        validate_extractor(&ff.title)?;
        if let Some(sub) = &ff.subtitle {
            validate_extractor(sub)?;
        }
        if let Some(art) = &ff.artwork_url {
            validate_extractor(art)?;
        }
        if let Some(kind) = &ff.kind {
            validate_extractor(kind)?;
        }
    }
    if fetch.item_kind == "track" && fetch.track_fields.is_none() {
        return Err(LekisError::invalid("浏览曲目列表需要提供 trackFields"));
    }
    if fetch.item_kind != "track" && fetch.folder_fields.is_none() {
        return Err(LekisError::invalid("浏览目录列表需要提供 folderFields"));
    }
    if let Some(next) = &fetch.next_cursor {
        validate_extractor(next)?;
    }
    Ok(())
}

fn validate_track_fields(fields: &TrackFieldsRule) -> Result<()> {
    validate_extractor(&fields.id)?;
    validate_extractor(&fields.title)?;
    if let Some(e) = &fields.artists {
        validate_extractor(e)?;
    }
    if let Some(e) = &fields.album {
        validate_extractor(e)?;
    }
    if let Some(e) = &fields.duration_ms {
        validate_extractor(e)?;
    }
    if let Some(e) = &fields.artwork_url {
        validate_extractor(e)?;
    }
    if let Some(e) = &fields.requires_sign_in {
        validate_extractor(e)?;
    }
    Ok(())
}

fn validate_extractor(ext: &FieldExtractor) -> Result<()> {
    if let FieldExtractor::Detailed(det) = ext {
        if let Some(pat) = &det.regex {
            compile_regex(pat)?;
        }
        for op in &det.transform {
            if let TransformOp::Param(map) = op {
                if let Some(Value::Array(pair)) = map.get("regexReplace") {
                    if let Some(pat) = pair.first().and_then(Value::as_str) {
                        compile_regex(pat)?;
                    }
                }
            }
        }
    }
    Ok(())
}

pub(super) fn compile_regex(pattern: &str) -> Result<Regex> {
    RegexBuilder::new(pattern)
        .size_limit(MAX_REGEX_SIZE)
        .dfa_size_limit(MAX_REGEX_SIZE)
        .build()
        .map_err(|e| LekisError::invalid(format!("规则正则表达式无效：{e}")))
}
