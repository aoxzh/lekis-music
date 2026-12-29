//! 声明式规则运行时与各能力执行器（搜索 / 播放流 / 浏览 / 歌词 / 视频）。

use super::eval::{
    eval_extractor, render_template, value_to_artists, value_to_nonempty_string, value_to_u64,
};
use super::spec::{
    BrowseFetchRule, FieldExtractor, HttpStepSpec, PageParamRule, RequestSpec, RuleSpec,
    TrackFieldsRule,
};
use super::MAX_EXTRACTED_ITEMS;
use crate::js_host::{HostBridge, HttpTransport, ReqwestTransport};
use crate::manifest::{Capability, PluginManifest, RuntimeKind};
use crate::permission::Permissions;
use crate::runtime::{plugin_error_from_code, PluginRuntime, DEFAULT_CALL_TIMEOUT};
use async_trait::async_trait;
use lekis_types::{ErrorCode, LekisError, Result};
use serde_json::{json, Value};
use std::collections::BTreeMap;
use std::sync::Arc;
use std::time::{Duration, Instant};

/// 声明式规则运行时（零任意代码执行，与 `JsRuntime`/`WasmRuntime` 共用 [`PluginRuntime`] 接口）。
pub struct RuleRuntime {
    manifest: PluginManifest,
    spec: Arc<RuleSpec>,
    capabilities: Vec<Capability>,
    host: Arc<HostBridge>,
    call_timeout: Duration,
}

impl std::fmt::Debug for RuleRuntime {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("RuleRuntime")
            .field("id", &self.manifest.id)
            .field("capabilities", &self.capabilities)
            .field("call_timeout", &self.call_timeout)
            .finish_non_exhaustive()
    }
}

impl RuleRuntime {
    /// 用默认 HTTP 传输层加载声明式规则。
    pub fn load(
        manifest: PluginManifest,
        permissions: Permissions,
        spec: RuleSpec,
    ) -> Result<Self> {
        Self::load_with_transport(
            manifest,
            permissions,
            spec,
            Arc::new(ReqwestTransport::new()),
        )
    }

    /// 使用自定义 [`HttpTransport`] 加载声明式规则（供单元测试注入 mock）。
    pub fn load_with_transport(
        manifest: PluginManifest,
        permissions: Permissions,
        spec: RuleSpec,
        transport: Arc<dyn HttpTransport>,
    ) -> Result<Self> {
        if manifest.runtime != RuntimeKind::Rule {
            return Err(LekisError::invalid(
                "RuleRuntime 仅接受 runtime == \"rule\" 的清单",
            ));
        }
        spec.validate()?;
        let capabilities = spec.capabilities();
        let host = Arc::new(HostBridge::new(&manifest, permissions, transport));
        Ok(Self {
            manifest,
            spec: Arc::new(spec),
            capabilities,
            host,
            call_timeout: DEFAULT_CALL_TIMEOUT,
        })
    }

    /// 设置单次调用超时时间。
    pub fn set_call_timeout(&mut self, timeout: Duration) {
        self.call_timeout = timeout;
    }

    /// 恢复私有存储（保持与 JS / WASM 运行时接口一致）。
    pub fn restore_storage(&self, entries: BTreeMap<String, String>) -> Result<()> {
        self.host.restore_storage(entries)
    }

    /// 快照私有存储。
    pub fn storage_snapshot(&self) -> Result<BTreeMap<String, String>> {
        self.host.storage_snapshot()
    }

    /// 私有存储自上次恢复或落盘后是否发生过变更。
    pub fn storage_dirty(&self) -> bool {
        self.host.storage_dirty()
    }

    /// 仅在私有存储发生过实质变更时返回 `(revision, snapshot)`。
    pub fn storage_snapshot_if_dirty(&self) -> Result<Option<(u64, BTreeMap<String, String>)>> {
        self.host.storage_snapshot_if_dirty()
    }

    /// 标记指定修订号及之前的存储快照已安全落盘。
    pub fn mark_storage_flushed(&self, revision: u64) -> Result<()> {
        self.host.mark_storage_flushed(revision)
    }

    /// 注入多语言词条。
    pub fn set_translations(&self, values: BTreeMap<String, String>) -> Result<()> {
        self.host.set_translations(values)
    }
}

#[async_trait]
impl PluginRuntime for RuleRuntime {
    fn manifest(&self) -> &PluginManifest {
        &self.manifest
    }

    fn capabilities(&self) -> &[Capability] {
        &self.capabilities
    }

    async fn call(&self, capability: Capability, params: Value) -> Result<Value> {
        let spec = self.spec.clone();
        let host = self.host.clone();
        let timeout = self.call_timeout;
        tokio::task::spawn_blocking(move || {
            execute_capability(&spec, &host, capability, params, timeout)
        })
        .await
        .map_err(|e| LekisError::internal(format!("规则执行任务异常：{e}")))?
    }
}

/// 规则执行上下文（参数、前置步骤变量、基础地址与设置访问）。
pub(super) struct EvalContext<'a> {
    pub(super) spec: &'a RuleSpec,
    pub(super) host: &'a HostBridge,
    pub(super) params: BTreeMap<String, String>,
    pub(super) vars: BTreeMap<String, Value>,
    pub(super) deadline: Instant,
}

impl<'a> EvalContext<'a> {
    fn new(spec: &'a RuleSpec, host: &'a HostBridge, timeout: Duration) -> Self {
        let mut params = BTreeMap::new();
        if let Some(base) = &spec.base_url {
            params.insert(
                "baseUrl".to_string(),
                base.trim().trim_end_matches('/').to_string(),
            );
        }
        Self {
            spec,
            host,
            params,
            vars: BTreeMap::new(),
            deadline: Instant::now() + timeout,
        }
    }

    fn remaining_ms(&self) -> Result<u64> {
        let now = Instant::now();
        if now >= self.deadline {
            return Err(LekisError::new(ErrorCode::Network, "规则调用超时"));
        }
        Ok(u64::try_from(self.deadline.duration_since(now).as_millis())
            .unwrap_or(60_000)
            .max(1))
    }

    fn fetch_request(&self, req: &RequestSpec) -> Result<ResponsePayload> {
        let url_rendered = render_template(&req.url, self, None, None, true)?;
        let mut headers = BTreeMap::new();
        for (k, v) in &self.spec.headers {
            headers.insert(k.clone(), render_template(v, self, None, None, false)?);
        }
        for (k, v) in &req.headers {
            headers.insert(k.clone(), render_template(v, self, None, None, false)?);
        }
        let mut query = serde_json::Map::new();
        for (k, v) in &req.query {
            let rendered = render_template(v, self, None, None, false)?;
            if !rendered.is_empty() {
                query.insert(k.clone(), Value::String(rendered));
            }
        }
        let body = match &req.body {
            Some(tpl) => Some(render_template(tpl, self, None, None, false)?),
            None => None,
        };
        let remaining = self.remaining_ms()?;
        let timeout_ms = req.timeout_ms.unwrap_or(15_000).min(remaining).min(60_000);
        let http_spec = json!({
            "url": url_rendered,
            "method": req.method.as_deref().unwrap_or("GET"),
            "headers": headers,
            "query": query,
            "body": body,
            "timeoutMs": timeout_ms,
        });
        let raw_resp = self.host.http_json(&http_spec.to_string()).map_err(|err| {
            plugin_error_from_code(err.code)
                .map(|pe| {
                    let base: LekisError = pe.into();
                    LekisError::new(base.code, err.message.clone())
                })
                .unwrap_or_else(|| LekisError::new(ErrorCode::Network, err.message))
        })?;
        let envelope: Value = serde_json::from_str(&raw_resp)
            .map_err(|e| LekisError::internal(format!("规则 HTTP 响应封装无效：{e}")))?;
        let status = envelope.get("status").and_then(Value::as_u64).unwrap_or(0);
        if status == 429 {
            return Err(LekisError::new(
                ErrorCode::RateLimited,
                "上游接口限流（HTTP 429）",
            ));
        }
        if status == 401 || status == 403 {
            return Err(LekisError::new(
                ErrorCode::Auth,
                format!("上游接口拒绝访问（HTTP {status}）"),
            ));
        }
        if !(200..300).contains(&status) {
            return Err(LekisError::new(
                ErrorCode::Network,
                format!("上游接口返回异常状态码 HTTP {status}"),
            ));
        }
        let text = envelope
            .get("text")
            .and_then(Value::as_str)
            .unwrap_or("")
            .to_string();
        let parsed_json = serde_json::from_str::<Value>(&text).ok();
        Ok(ResponsePayload { text, parsed_json })
    }

    fn run_steps(
        &mut self,
        steps: &[HttpStepSpec],
        main_request: Option<&RequestSpec>,
    ) -> Result<Option<ResponsePayload>> {
        let mut last = None;
        for step in steps {
            let payload = self.fetch_request(&step.request)?;
            for (var_name, extractor) in &step.extract {
                let extracted = eval_extractor(extractor, &payload, None, self)?;
                if !extracted.is_null() {
                    self.vars.insert(var_name.clone(), extracted);
                }
            }
            last = Some(payload);
        }
        if let Some(req) = main_request {
            last = Some(self.fetch_request(req)?);
        }
        Ok(last)
    }
}

pub(super) struct ResponsePayload {
    pub(super) text: String,
    pub(super) parsed_json: Option<Value>,
}

fn execute_capability(
    spec: &RuleSpec,
    host: &HostBridge,
    capability: Capability,
    params: Value,
    timeout: Duration,
) -> Result<Value> {
    let mut ctx = EvalContext::new(spec, host, timeout);
    match capability {
        Capability::Search => execute_search(spec, &mut ctx, &params),
        Capability::Stream => execute_stream(spec, &mut ctx, &params),
        Capability::Browse => execute_browse(spec, &mut ctx, &params),
        Capability::Lyrics => execute_lyrics(spec, &mut ctx, &params),
        Capability::Video => execute_video(spec, &mut ctx, &params),
        _ => Err(LekisError::unsupported("该声明式规则未实现此能力")),
    }
}

fn execute_search(spec: &RuleSpec, ctx: &mut EvalContext<'_>, params: &Value) -> Result<Value> {
    let search = spec
        .search
        .as_ref()
        .ok_or_else(|| LekisError::unsupported("规则未定义搜索能力"))?;
    let query = params
        .get("query")
        .and_then(Value::as_str)
        .unwrap_or("")
        .trim();
    let limit = params
        .get("limit")
        .and_then(Value::as_u64)
        .unwrap_or(25)
        .clamp(1, 100);
    let cursor = params
        .get("cursor")
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|s| !s.is_empty());

    let (page, offset) = compute_pagination(search.page_param.as_ref(), cursor, limit);
    ctx.params.insert("query".into(), query.to_string());
    ctx.params.insert("limit".into(), limit.to_string());
    ctx.params.insert("page".into(), page.to_string());
    ctx.params.insert("offset".into(), offset.to_string());
    if let Some(c) = cursor {
        ctx.params.insert("cursor".into(), c.to_string());
    }

    let payload = ctx
        .run_steps(&search.steps, search.request.as_ref())?
        .ok_or_else(|| LekisError::invalid("搜索规则缺少请求定义"))?;

    let list_val = eval_extractor(&search.list, &payload, None, ctx)?;
    let raw_items = match list_val {
        Value::Array(items) => items,
        Value::Null => Vec::new(),
        single => vec![single],
    };

    let mut tracks = Vec::new();
    for raw in raw_items.into_iter().take(MAX_EXTRACTED_ITEMS) {
        if let Some(track) = extract_track_item(&search.fields, &payload, &raw, ctx)? {
            tracks.push(track);
        }
    }

    let next = resolve_next_cursor(
        search.next_cursor.as_ref(),
        search.page_param.as_ref(),
        &payload,
        ctx,
        page,
        offset,
        limit,
        tracks.len(),
    )?;

    let mut out = json!({ "items": tracks });
    if let Some(next_cursor) = next {
        out["next"] = Value::String(next_cursor);
    }
    Ok(out)
}

fn execute_stream(spec: &RuleSpec, ctx: &mut EvalContext<'_>, params: &Value) -> Result<Value> {
    let stream = spec
        .stream
        .as_ref()
        .ok_or_else(|| LekisError::unsupported("规则未定义播放流解析能力"))?;
    let id = params
        .get("id")
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .ok_or_else(|| LekisError::invalid("stream 缺少曲目 id"))?;
    let raw_quality = params
        .get("quality")
        .and_then(Value::as_str)
        .unwrap_or("high");
    let mapped_quality = spec
        .quality_map
        .get(raw_quality)
        .map(String::as_str)
        .unwrap_or(raw_quality);

    ctx.params.insert("id".into(), id.to_string());
    ctx.params
        .insert("quality".into(), mapped_quality.to_string());
    ctx.params
        .insert("rawQuality".into(), raw_quality.to_string());

    let payload = ctx
        .run_steps(&stream.steps, stream.request.as_ref())?
        .unwrap_or(ResponsePayload {
            text: String::new(),
            parsed_json: None,
        });

    let url_val = eval_extractor(&stream.url, &payload, None, ctx)?;
    let url = value_to_nonempty_string(&url_val)
        .ok_or_else(|| LekisError::not_found("规则未能解析出有效的播放地址"))?;

    let mut headers = BTreeMap::new();
    for (k, v) in &stream.headers {
        let rendered = render_template(v, ctx, payload.parsed_json.as_ref(), None, false)?;
        if !rendered.is_empty() {
            headers.insert(k.clone(), rendered);
        }
    }

    let mut out = json!({ "url": url });
    if !headers.is_empty() {
        out["headers"] = json!(headers);
    }
    if let Some(mime_ext) = &stream.mime_type {
        let val = eval_extractor(mime_ext, &payload, None, ctx)?;
        if let Some(mime) = value_to_nonempty_string(&val) {
            out["mimeType"] = Value::String(mime);
        }
    }
    if let Some(expires_ext) = &stream.expires_at {
        let val = eval_extractor(expires_ext, &payload, None, ctx)?;
        let parsed = val
            .as_u64()
            .or_else(|| val.as_str().and_then(|s| s.trim().parse::<u64>().ok()));
        if let Some(expires) = parsed.filter(|&v| v > 0) {
            out["expiresAt"] = json!(expires);
        }
    }
    if out.get("expiresAt").is_none() {
        if let Some(ttl_sec) = stream.ttl_sec {
            let expires =
                (lekis_types::now_ms() as u64).saturating_add(ttl_sec.saturating_mul(1000));
            out["expiresAt"] = json!(expires);
        }
    }
    Ok(out)
}

fn execute_browse(spec: &RuleSpec, ctx: &mut EvalContext<'_>, params: &Value) -> Result<Value> {
    let browse = spec
        .browse
        .as_ref()
        .ok_or_else(|| LekisError::unsupported("规则未定义公开浏览能力"))?;
    let path = params
        .get("path")
        .and_then(Value::as_str)
        .unwrap_or("")
        .trim();
    let limit = params
        .get("limit")
        .and_then(Value::as_u64)
        .unwrap_or(100)
        .clamp(1, 200);
    let cursor = params
        .get("cursor")
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|s| !s.is_empty());

    ctx.params.insert("path".into(), path.to_string());
    ctx.params.insert("limit".into(), limit.to_string());
    if let Some(c) = cursor {
        ctx.params.insert("cursor".into(), c.to_string());
    }

    if path.is_empty() {
        let mut items: Vec<Value> = if cursor.is_none() {
            browse
                .root
                .iter()
                .map(|entry| {
                    let mut obj = json!({
                        "kind": entry.kind,
                        "id": entry.id,
                        "title": entry.title,
                    });
                    if let Some(sub) = &entry.subtitle {
                        obj["subtitle"] = Value::String(sub.clone());
                    }
                    if let Some(art) = &entry.artwork_url {
                        obj["artworkUrl"] = Value::String(art.clone());
                    }
                    obj
                })
                .collect()
        } else {
            Vec::new()
        };
        let mut next = None;
        if let Some(root_req) = &browse.root_request {
            let (fetched, next_cursor) = execute_browse_fetch(root_req, ctx, cursor, limit)?;
            items.extend(fetched);
            next = next_cursor;
        }
        let mut out = json!({ "items": items });
        if let Some(n) = next {
            out["next"] = Value::String(n);
        }
        return Ok(out);
    }

    // 优先匹配最长的前缀路由，避免空前缀吞掉精确前缀。
    let route = browse
        .routes
        .iter()
        .filter(|r| path.starts_with(&r.prefix))
        .max_by_key(|r| r.prefix.len())
        .ok_or_else(|| LekisError::not_found(format!("规则未匹配到浏览路径：{path}")))?;

    let suffix = path.strip_prefix(&route.prefix).unwrap_or("");
    ctx.params.insert("param".into(), suffix.to_string());
    ctx.params.insert("id".into(), suffix.to_string());

    let (items, next) = execute_browse_fetch(&route.fetch, ctx, cursor, limit)?;
    let mut out = json!({ "items": items });
    if let Some(n) = next {
        out["next"] = Value::String(n);
    }
    Ok(out)
}

fn execute_browse_fetch(
    fetch: &BrowseFetchRule,
    ctx: &mut EvalContext<'_>,
    cursor: Option<&str>,
    limit: u64,
) -> Result<(Vec<Value>, Option<String>)> {
    let (page, offset) = compute_pagination(fetch.page_param.as_ref(), cursor, limit);
    ctx.params.insert("page".into(), page.to_string());
    ctx.params.insert("offset".into(), offset.to_string());

    let payload = ctx
        .run_steps(&fetch.steps, fetch.request.as_ref())?
        .ok_or_else(|| LekisError::invalid("浏览规则缺少请求定义"))?;

    let list_val = eval_extractor(&fetch.list, &payload, None, ctx)?;
    let raw_items = match list_val {
        Value::Array(items) => items,
        Value::Null => Vec::new(),
        single => vec![single],
    };

    let mut out = Vec::new();
    for raw in raw_items.into_iter().take(MAX_EXTRACTED_ITEMS) {
        if fetch.item_kind == "track" {
            let Some(fields) = &fetch.track_fields else {
                continue;
            };
            if let Some(mut track) = extract_track_item(fields, &payload, &raw, ctx)? {
                track["kind"] = Value::String("track".to_string());
                out.push(track);
            }
        } else if let Some(fields) = &fetch.folder_fields {
            let id =
                value_to_nonempty_string(&eval_extractor(&fields.id, &payload, Some(&raw), ctx)?);
            let title = value_to_nonempty_string(&eval_extractor(
                &fields.title,
                &payload,
                Some(&raw),
                ctx,
            )?);
            let (Some(id), Some(title)) = (id, title) else {
                continue;
            };
            let kind = match &fields.kind {
                Some(ext) => {
                    value_to_nonempty_string(&eval_extractor(ext, &payload, Some(&raw), ctx)?)
                        .unwrap_or_else(|| fetch.item_kind.clone())
                }
                None => fetch.item_kind.clone(),
            };
            let mut obj = json!({
                "kind": kind,
                "id": id,
                "title": title,
            });
            if let Some(ext) = &fields.subtitle {
                if let Some(sub) =
                    value_to_nonempty_string(&eval_extractor(ext, &payload, Some(&raw), ctx)?)
                {
                    obj["subtitle"] = Value::String(sub);
                }
            }
            if let Some(ext) = &fields.artwork_url {
                if let Some(art) =
                    value_to_nonempty_string(&eval_extractor(ext, &payload, Some(&raw), ctx)?)
                {
                    obj["artworkUrl"] = Value::String(art);
                }
            }
            out.push(obj);
        }
    }

    let next = resolve_next_cursor(
        fetch.next_cursor.as_ref(),
        fetch.page_param.as_ref(),
        &payload,
        ctx,
        page,
        offset,
        limit,
        out.len(),
    )?;
    Ok((out, next))
}

fn execute_lyrics(spec: &RuleSpec, ctx: &mut EvalContext<'_>, params: &Value) -> Result<Value> {
    let lyrics = spec
        .lyrics
        .as_ref()
        .ok_or_else(|| LekisError::unsupported("规则未定义歌词能力"))?;
    if let Some(id) = params.get("id").and_then(Value::as_str) {
        ctx.params.insert("id".into(), id.to_string());
    }
    if let Some(track) = params.get("track").and_then(Value::as_object) {
        if let Some(title) = track.get("title").and_then(Value::as_str) {
            ctx.params.insert("title".into(), title.to_string());
        }
        if let Some(artists) = track.get("artists").and_then(Value::as_array) {
            let joined = artists
                .iter()
                .filter_map(Value::as_str)
                .collect::<Vec<_>>()
                .join(", ");
            ctx.params.insert("artist".into(), joined);
        }
        if let Some(album) = track.get("album").and_then(Value::as_str) {
            ctx.params.insert("album".into(), album.to_string());
        }
    }

    let payload = ctx
        .run_steps(&lyrics.steps, lyrics.request.as_ref())?
        .unwrap_or(ResponsePayload {
            text: String::new(),
            parsed_json: None,
        });
    let content = value_to_nonempty_string(&eval_extractor(&lyrics.content, &payload, None, ctx)?)
        .ok_or_else(|| LekisError::not_found("未匹配到歌词"))?;

    let translation = match &lyrics.translation {
        Some(ext) => value_to_nonempty_string(&eval_extractor(ext, &payload, None, ctx)?),
        None => None,
    };
    let merged = match translation {
        Some(t) => format!("{content}\n{t}"),
        None => content,
    };
    let format = lyrics.format.as_deref().unwrap_or("lrc");
    let mut out = json!({
        "format": format,
        "content": merged,
    });
    if let Some(conf) = lyrics.confidence {
        out["confidence"] = json!(conf.clamp(0.0, 1.0));
    }
    Ok(out)
}

fn execute_video(spec: &RuleSpec, ctx: &mut EvalContext<'_>, params: &Value) -> Result<Value> {
    let video = spec
        .video
        .as_ref()
        .ok_or_else(|| LekisError::unsupported("规则未定义官方视频页能力"))?;
    if let Some(id) = params
        .get("id")
        .or_else(|| params.get("externalId"))
        .and_then(Value::as_str)
    {
        ctx.params.insert("id".into(), id.to_string());
    }
    if let Some(title) = params.get("title").and_then(Value::as_str) {
        ctx.params.insert("title".into(), title.to_string());
    }
    let payload = ctx
        .run_steps(&video.steps, video.request.as_ref())?
        .unwrap_or(ResponsePayload {
            text: String::new(),
            parsed_json: None,
        });
    let url = value_to_nonempty_string(&eval_extractor(&video.url, &payload, None, ctx)?)
        .ok_or_else(|| LekisError::not_found("未能解析出视频页面地址"))?;
    let mut out = json!({ "url": url });
    if let Some(ext) = &video.title {
        if let Some(title) = value_to_nonempty_string(&eval_extractor(ext, &payload, None, ctx)?) {
            out["title"] = Value::String(title);
        }
    }
    Ok(out)
}

fn extract_track_item(
    fields: &TrackFieldsRule,
    payload: &ResponsePayload,
    item: &Value,
    ctx: &EvalContext<'_>,
) -> Result<Option<Value>> {
    let id = value_to_nonempty_string(&eval_extractor(&fields.id, payload, Some(item), ctx)?);
    let title = value_to_nonempty_string(&eval_extractor(&fields.title, payload, Some(item), ctx)?);
    let (Some(id), Some(title)) = (id, title) else {
        return Ok(None);
    };

    let artists = match &fields.artists {
        Some(ext) => value_to_artists(&eval_extractor(ext, payload, Some(item), ctx)?),
        None => Vec::new(),
    };
    let album = match &fields.album {
        Some(ext) => value_to_nonempty_string(&eval_extractor(ext, payload, Some(item), ctx)?),
        None => None,
    };
    let duration_ms = match &fields.duration_ms {
        Some(ext) => value_to_u64(&eval_extractor(ext, payload, Some(item), ctx)?).unwrap_or(0),
        None => 0,
    };
    let artwork_url = match &fields.artwork_url {
        Some(ext) => value_to_nonempty_string(&eval_extractor(ext, payload, Some(item), ctx)?),
        None => None,
    };
    let requires_sign_in = match &fields.requires_sign_in {
        Some(ext) => eval_extractor(ext, payload, Some(item), ctx)?
            .as_bool()
            .unwrap_or(false),
        None => false,
    };

    let mut obj = json!({
        "id": id,
        "title": title,
        "artists": artists,
        "durationMs": duration_ms,
    });
    if let Some(a) = album {
        obj["album"] = Value::String(a);
    }
    if let Some(art) = artwork_url {
        obj["artworkUrl"] = Value::String(art);
    }
    if requires_sign_in {
        obj["requiresSignIn"] = Value::Bool(true);
    }
    Ok(Some(obj))
}

fn compute_pagination(
    rule: Option<&PageParamRule>,
    cursor: Option<&str>,
    limit: u64,
) -> (u64, u64) {
    let start = rule.map_or(1, |r| r.start);
    let mode = rule.map_or("page", |r| r.mode.as_str());
    if let Some(parsed) = cursor.and_then(|c| c.parse::<u64>().ok()) {
        if mode == "offset" {
            let page = parsed / limit.max(1) + start;
            (page, parsed)
        } else {
            let offset = parsed.saturating_sub(start).saturating_mul(limit);
            (parsed, offset)
        }
    } else if mode == "offset" {
        (1, start)
    } else {
        (start, 0)
    }
}

#[allow(clippy::too_many_arguments)]
fn resolve_next_cursor(
    next_ext: Option<&FieldExtractor>,
    page_param: Option<&PageParamRule>,
    payload: &ResponsePayload,
    ctx: &EvalContext<'_>,
    page: u64,
    offset: u64,
    limit: u64,
    returned_count: usize,
) -> Result<Option<String>> {
    if let Some(ext) = next_ext {
        let val = eval_extractor(ext, payload, None, ctx)?;
        return Ok(value_to_nonempty_string(&val));
    }
    if let Some(pp) = page_param {
        if returned_count >= limit as usize && returned_count > 0 {
            if pp.mode == "offset" {
                return Ok(Some(
                    offset.saturating_add(returned_count as u64).to_string(),
                ));
            }
            return Ok(Some(page.saturating_add(1).to_string()));
        }
    }
    Ok(None)
}
