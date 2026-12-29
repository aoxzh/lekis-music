//! 规则字段提取器、模板渲染、管道变换与 JSONPath-lite 求值引擎。

use super::runtime::{EvalContext, ResponsePayload};
use super::spec::{compile_regex, FieldExtractor, TransformOp};
use super::{MAX_EXTRACTED_ITEMS, MAX_TEMPLATE_BYTES, URL_ENCODE_SET};
use lekis_types::{LekisError, Result};
use percent_encoding::utf8_percent_encode;
use serde_json::{json, Value};

/// 执行字段提取器（JSONPath-lite / 线性正则 / 模板 / 管道变换）。
pub(super) fn eval_extractor(
    extractor: &FieldExtractor,
    payload: &ResponsePayload,
    item: Option<&Value>,
    ctx: &EvalContext<'_>,
) -> Result<Value> {
    let root = item.or(payload.parsed_json.as_ref());
    match extractor {
        FieldExtractor::Expr(expr) => {
            if expr.contains("{{") {
                let rendered = render_template(expr, ctx, root, None, false)?;
                return Ok(if rendered.is_empty() {
                    Value::Null
                } else {
                    Value::String(rendered)
                });
            }
            if expr.trim_start().starts_with('$') {
                return Ok(root
                    .map(|v| eval_json_path_chain(v, expr))
                    .unwrap_or(Value::Null));
            }
            Ok(Value::String(expr.clone()))
        }
        FieldExtractor::Detailed(det) => {
            let mut val = if let Some(path) = &det.path {
                root.map(|v| eval_json_path_chain(v, path))
                    .unwrap_or(Value::Null)
            } else if det.regex.is_some() {
                match item {
                    Some(Value::String(s)) => Value::String(s.clone()),
                    Some(other) => Value::String(other.to_string()),
                    None => Value::String(payload.text.clone()),
                }
            } else {
                Value::Null
            };

            if let Some(pattern) = &det.regex {
                let source_text = match &val {
                    Value::String(s) => s.clone(),
                    Value::Null => String::new(),
                    other => other.to_string(),
                };
                val = eval_regex(&source_text, pattern, det.group.as_ref(), det.all)?;
            }

            for op in &det.transform {
                val = apply_transform(val, op, ctx)?;
            }

            if let Some(tpl) = &det.template {
                let val_str = value_to_string_lossy(&val);
                let rendered = render_template(tpl, ctx, root, Some(&val_str), false)?;
                val = if rendered.is_empty() {
                    Value::Null
                } else {
                    Value::String(rendered)
                };
            }

            if is_empty_value(&val) {
                if let Some(default) = &det.default {
                    val = default.clone();
                }
            }
            Ok(val)
        }
    }
}

fn eval_regex(text: &str, pattern: &str, group: Option<&Value>, all: bool) -> Result<Value> {
    let re = compile_regex(pattern)?;
    if all {
        let mut matches = Vec::new();
        for caps in re.captures_iter(text).take(MAX_EXTRACTED_ITEMS) {
            if let Some(g) = group {
                if let Some(v) = extract_capture(&caps, g) {
                    matches.push(Value::String(v));
                }
            } else {
                let mut map = serde_json::Map::new();
                for idx in 0..caps.len() {
                    if let Some(m) = caps.get(idx) {
                        map.insert(idx.to_string(), Value::String(m.as_str().to_string()));
                    }
                }
                for name in re.capture_names().flatten() {
                    if let Some(m) = caps.name(name) {
                        map.insert(name.to_string(), Value::String(m.as_str().to_string()));
                    }
                }
                matches.push(Value::Object(map));
            }
        }
        return Ok(Value::Array(matches));
    }

    let Some(caps) = re.captures(text) else {
        return Ok(Value::Null);
    };
    if let Some(g) = group {
        return Ok(extract_capture(&caps, g)
            .map(Value::String)
            .unwrap_or(Value::Null));
    }
    let picked = if caps.len() > 1 {
        caps.get(1)
    } else {
        caps.get(0)
    };
    Ok(picked
        .map(|m| Value::String(m.as_str().to_string()))
        .unwrap_or(Value::Null))
}

fn extract_capture(caps: &regex::Captures<'_>, group: &Value) -> Option<String> {
    if let Some(idx) = group.as_u64() {
        return caps.get(idx as usize).map(|m| m.as_str().to_string());
    }
    if let Some(name) = group.as_str() {
        return caps.name(name).map(|m| m.as_str().to_string());
    }
    None
}

fn apply_transform(val: Value, op: &TransformOp, ctx: &EvalContext<'_>) -> Result<Value> {
    match op {
        TransformOp::Simple(name) => match name.as_str() {
            "trim" => Ok(map_string_value(val, |s| s.trim().to_string())),
            "lower" => Ok(map_string_value(val, |s| s.to_lowercase())),
            "upper" => Ok(map_string_value(val, |s| s.to_uppercase())),
            "htmlUnescape" => Ok(map_string_value(val, html_unescape)),
            "urlEncode" => Ok(map_string_value(val, |s| {
                utf8_percent_encode(s, URL_ENCODE_SET).to_string()
            })),
            "urlDecode" => Ok(map_string_value(val, |s| {
                percent_encoding::percent_decode_str(s)
                    .decode_utf8_lossy()
                    .into_owned()
            })),
            "secToMs" => Ok(value_to_f64(&val)
                .map(|s| json!((s.max(0.0) * 1000.0).round() as u64))
                .unwrap_or(Value::Null)),
            "mmssToMs" => Ok(parse_mmss_to_ms(&value_to_string_lossy(&val))
                .map(|ms| json!(ms))
                .unwrap_or(Value::Null)),
            "first" => Ok(match val {
                Value::Array(mut arr) => arr.drain(..).next().unwrap_or(Value::Null),
                other => other,
            }),
            "join" => Ok(join_value(val, ", ")),
            "jsonParse" => Ok(match val {
                Value::String(s) => serde_json::from_str::<Value>(&s).unwrap_or(Value::Null),
                other => other,
            }),
            "absUrl" => Ok(resolve_abs_url(val, ctx.spec.base_url.as_deref())),
            _ => Ok(val),
        },
        TransformOp::Param(map) => {
            let mut cur = val;
            for (k, arg) in map {
                cur = match k.as_str() {
                    "prefix" => {
                        let p = arg.as_str().unwrap_or("");
                        map_string_value(cur, |s| format!("{p}{s}"))
                    }
                    "suffix" => {
                        let suf = arg.as_str().unwrap_or("");
                        map_string_value(cur, |s| format!("{s}{suf}"))
                    }
                    "join" => join_value(cur, arg.as_str().unwrap_or(", ")),
                    "split" => {
                        let sep = arg.as_str().unwrap_or(",");
                        let text = value_to_string_lossy(&cur);
                        let parts: Vec<Value> = text
                            .split(sep)
                            .map(str::trim)
                            .filter(|s| !s.is_empty())
                            .map(|s| Value::String(s.to_string()))
                            .collect();
                        Value::Array(parts)
                    }
                    "replace" => {
                        if let Some(arr) = arg.as_array() {
                            let from = arr.first().and_then(Value::as_str).unwrap_or("");
                            let to = arr.get(1).and_then(Value::as_str).unwrap_or("");
                            map_string_value(cur, |s| s.replace(from, to))
                        } else {
                            cur
                        }
                    }
                    "regexReplace" => {
                        if let Some(arr) = arg.as_array() {
                            let pat = arr.first().and_then(Value::as_str).unwrap_or("");
                            let to = arr.get(1).and_then(Value::as_str).unwrap_or("");
                            let re = compile_regex(pat)?;
                            map_string_value(cur, |s| re.replace_all(s, to).into_owned())
                        } else {
                            cur
                        }
                    }
                    _ => cur,
                };
            }
            Ok(cur)
        }
    }
}

fn map_string_value<F: Fn(&str) -> String>(val: Value, f: F) -> Value {
    match val {
        Value::String(s) => Value::String(f(&s)),
        Value::Array(items) => Value::Array(
            items
                .into_iter()
                .map(|v| match v {
                    Value::String(s) => Value::String(f(&s)),
                    other => other,
                })
                .collect(),
        ),
        other => other,
    }
}

fn join_value(val: Value, sep: &str) -> Value {
    match val {
        Value::Array(items) => {
            let joined = items
                .iter()
                .filter_map(value_to_nonempty_string)
                .collect::<Vec<_>>()
                .join(sep);
            Value::String(joined)
        }
        other => other,
    }
}

pub(super) fn resolve_abs_url(val: Value, base_url: Option<&str>) -> Value {
    let Some(base) = base_url.and_then(|b| url::Url::parse(b).ok()) else {
        return val;
    };
    map_string_value(val, |s| {
        let trimmed = s.trim();
        if trimmed.is_empty() {
            return String::new();
        }
        if trimmed.starts_with("https://") || trimmed.starts_with("http://") {
            return trimmed.to_string();
        }
        base.join(trimmed)
            .map(|u| u.to_string())
            .unwrap_or_else(|_| trimmed.to_string())
    })
}

pub(super) fn html_unescape(input: &str) -> String {
    let mut out = input
        .replace("&amp;", "&")
        .replace("&lt;", "<")
        .replace("&gt;", ">")
        .replace("&quot;", "\"")
        .replace("&#39;", "'")
        .replace("&apos;", "'")
        .replace("&nbsp;", " ");
    // 解码常见数字字符实体（&#NNN; / &#xHHH;）。
    if out.contains("&#") {
        let mut decoded = String::with_capacity(out.len());
        let mut rest = out.as_str();
        while let Some(pos) = rest.find("&#") {
            decoded.push_str(&rest[..pos]);
            let after = &rest[pos + 2..];
            if let Some(end) = after.find(';') {
                let code_str = &after[..end];
                let ch = if let Some(hex) = code_str
                    .strip_prefix('x')
                    .or_else(|| code_str.strip_prefix('X'))
                {
                    u32::from_str_radix(hex, 16).ok().and_then(char::from_u32)
                } else {
                    code_str.parse::<u32>().ok().and_then(char::from_u32)
                };
                if let Some(c) = ch {
                    decoded.push(c);
                    rest = &after[end + 1..];
                    continue;
                }
            }
            decoded.push_str("&#");
            rest = after;
        }
        decoded.push_str(rest);
        out = decoded;
    }
    out
}

pub(super) fn parse_mmss_to_ms(input: &str) -> Option<u64> {
    let trimmed = input.trim();
    if trimmed.is_empty() {
        return None;
    }
    let parts: Vec<&str> = trimmed.split(':').collect();
    match parts.as_slice() {
        [m, s] => {
            let mins = m.trim().parse::<u64>().ok()?;
            let secs = s.trim().parse::<f64>().ok()?;
            Some((mins * 60_000).saturating_add((secs.max(0.0) * 1000.0).round() as u64))
        }
        [h, m, s] => {
            let hours = h.trim().parse::<u64>().ok()?;
            let mins = m.trim().parse::<u64>().ok()?;
            let secs = s.trim().parse::<f64>().ok()?;
            Some(
                (hours * 3_600_000)
                    .saturating_add(mins * 60_000)
                    .saturating_add((secs.max(0.0) * 1000.0).round() as u64),
            )
        }
        _ => None,
    }
}

/// 渲染 `{{...}}` 模板。`url_context == true` 时对非 `baseUrl` / 非 `|raw` 的值自动做 URL 编码。
pub(super) fn render_template(
    template: &str,
    ctx: &EvalContext<'_>,
    item: Option<&Value>,
    current_value: Option<&str>,
    url_context: bool,
) -> Result<String> {
    let mut out = String::with_capacity(template.len());
    let mut rest = template;
    while let Some(start) = rest.find("{{") {
        out.push_str(&rest[..start]);
        let after = &rest[start + 2..];
        let Some(end) = after.find("}}") else {
            out.push_str("{{");
            rest = after;
            break;
        };
        let token = after[..end].trim();
        let (key, modifier) = match token.split_once('|') {
            Some((k, m)) => (k.trim(), Some(m.trim())),
            None => (token, None),
        };
        let resolved = resolve_placeholder(key, ctx, item, current_value);
        let formatted = match modifier {
            Some("url") => utf8_percent_encode(&resolved, URL_ENCODE_SET).to_string(),
            Some("raw") => resolved,
            _ => {
                // 在 URL 路径/查询串模板中，自动对用户动态参数（如 query）编码，避免破坏 URL 结构；
                // baseUrl 与已明确以 https:// 开头的完整链接不编码。
                if url_context
                    && key != "baseUrl"
                    && !resolved.starts_with("https://")
                    && !resolved.starts_with("http://")
                {
                    utf8_percent_encode(&resolved, URL_ENCODE_SET).to_string()
                } else {
                    resolved
                }
            }
        };
        out.push_str(&formatted);
        if out.len() > MAX_TEMPLATE_BYTES {
            return Err(LekisError::invalid("规则模板展开超过 64 KiB 上限"));
        }
        rest = &after[end + 2..];
    }
    out.push_str(rest);
    if out.len() > MAX_TEMPLATE_BYTES {
        return Err(LekisError::invalid("规则模板展开超过 64 KiB 上限"));
    }
    Ok(out)
}

fn resolve_placeholder(
    key: &str,
    ctx: &EvalContext<'_>,
    item: Option<&Value>,
    current_value: Option<&str>,
) -> String {
    if key == "value" {
        return current_value.unwrap_or("").to_string();
    }
    if let Some(setting_key) = key.strip_prefix("setting.") {
        return ctx
            .host
            .setting_get(setting_key)
            .and_then(|raw| serde_json::from_str::<Value>(&raw).ok())
            .map(|v| value_to_string_lossy(&v))
            .unwrap_or_default();
    }
    if let Some(var_path) = key.strip_prefix("vars.") {
        let (var_name, sub) = match var_path.split_once('.') {
            Some((n, s)) => (n, Some(s)),
            None => (var_path, None),
        };
        if let Some(val) = ctx.vars.get(var_name) {
            return match sub {
                Some(rest) => value_to_string_lossy(&eval_json_path(val, &format!("$.{rest}"))),
                None => value_to_string_lossy(val),
            };
        }
        return String::new();
    }
    if key.starts_with('$') {
        return item
            .map(|v| value_to_string_lossy(&eval_json_path_chain(v, key)))
            .unwrap_or_default();
    }
    if let Some(item_path) = key.strip_prefix("item.") {
        return item
            .map(|v| value_to_string_lossy(&eval_json_path(v, &format!("$.{item_path}"))))
            .unwrap_or_default();
    }
    ctx.params.get(key).cloned().unwrap_or_default()
}

/// 支持 `||` 回退链的 JSONPath-lite 求值（如 `$.album.cover || $.cover`）。
pub(crate) fn eval_json_path_chain(root: &Value, expr: &str) -> Value {
    for candidate in expr.split("||") {
        let trimmed = candidate.trim();
        if trimmed.is_empty() {
            continue;
        }
        let val = eval_json_path(root, trimmed);
        if !is_empty_value(&val) {
            return val;
        }
    }
    Value::Null
}

#[derive(Debug)]
enum PathSegment {
    Field(String),
    Index(isize),
    Wildcard,
    RecursiveField(String),
}

/// 轻量 JSONPath 求值：支持 `$`、`.field`、`['field']`、`[0]`、`[-1]`、`[*]` 与 `..field`。
pub(crate) fn eval_json_path(root: &Value, path: &str) -> Value {
    let segments = parse_json_path(path);
    if segments.is_empty() {
        return if path.trim() == "$" {
            root.clone()
        } else {
            Value::Null
        };
    }
    let mut current: Vec<&Value> = vec![root];
    let mut expanded_many = false;

    for seg in &segments {
        let mut next = Vec::new();
        match seg {
            PathSegment::Field(name) => {
                for node in current {
                    if let Some(found) = node.as_object().and_then(|m| m.get(name)) {
                        next.push(found);
                    }
                }
            }
            PathSegment::Index(idx) => {
                for node in current {
                    if let Some(arr) = node.as_array() {
                        let resolved = if *idx < 0 {
                            arr.len().checked_sub(idx.unsigned_abs())
                        } else {
                            Some(*idx as usize)
                        };
                        if let Some(item) = resolved.and_then(|i| arr.get(i)) {
                            next.push(item);
                        }
                    }
                }
            }
            PathSegment::Wildcard => {
                expanded_many = true;
                for node in current {
                    match node {
                        Value::Array(arr) => next.extend(arr.iter()),
                        Value::Object(map) => next.extend(map.values()),
                        _ => {}
                    }
                }
            }
            PathSegment::RecursiveField(name) => {
                expanded_many = true;
                for node in current {
                    collect_recursive_field(node, name, &mut next, 0);
                }
            }
        }
        current = next;
        if current.is_empty() {
            return Value::Null;
        }
    }

    if expanded_many {
        Value::Array(current.into_iter().cloned().collect())
    } else {
        current.into_iter().next().cloned().unwrap_or(Value::Null)
    }
}

fn collect_recursive_field<'a>(
    node: &'a Value,
    target: &str,
    out: &mut Vec<&'a Value>,
    depth: usize,
) {
    if depth > 32 || out.len() >= MAX_EXTRACTED_ITEMS {
        return;
    }
    match node {
        Value::Object(map) => {
            if let Some(found) = map.get(target) {
                out.push(found);
            }
            for child in map.values() {
                collect_recursive_field(child, target, out, depth + 1);
            }
        }
        Value::Array(arr) => {
            for child in arr {
                collect_recursive_field(child, target, out, depth + 1);
            }
        }
        _ => {}
    }
}

fn parse_json_path(raw: &str) -> Vec<PathSegment> {
    let mut s = raw.trim();
    if let Some(stripped) = s.strip_prefix('$') {
        s = stripped;
    }
    let bytes = s.as_bytes();
    let mut i = 0;
    let mut segments = Vec::new();
    while i < bytes.len() {
        if bytes[i] == b'.' {
            if bytes.get(i + 1) == Some(&b'.') {
                i += 2;
                let start = i;
                while i < bytes.len() && bytes[i] != b'.' && bytes[i] != b'[' {
                    i += 1;
                }
                if i > start {
                    segments.push(PathSegment::RecursiveField(s[start..i].to_string()));
                }
            } else {
                i += 1;
                if bytes.get(i) == Some(&b'*') {
                    i += 1;
                    segments.push(PathSegment::Wildcard);
                    continue;
                }
                let start = i;
                while i < bytes.len() && bytes[i] != b'.' && bytes[i] != b'[' {
                    i += 1;
                }
                if i > start {
                    segments.push(PathSegment::Field(s[start..i].to_string()));
                }
            }
        } else if bytes[i] == b'[' {
            i += 1;
            let start = i;
            while i < bytes.len() && bytes[i] != b']' {
                i += 1;
            }
            let inner = s[start..i].trim();
            if i < bytes.len() && bytes[i] == b']' {
                i += 1;
            }
            if inner == "*" {
                segments.push(PathSegment::Wildcard);
            } else if let Some(quoted) = inner
                .strip_prefix('\'')
                .and_then(|v| v.strip_suffix('\''))
                .or_else(|| inner.strip_prefix('"').and_then(|v| v.strip_suffix('"')))
            {
                segments.push(PathSegment::Field(quoted.to_string()));
            } else if let Ok(idx) = inner.parse::<isize>() {
                segments.push(PathSegment::Index(idx));
            } else if !inner.is_empty() {
                segments.push(PathSegment::Field(inner.to_string()));
            }
        } else {
            let start = i;
            while i < bytes.len() && bytes[i] != b'.' && bytes[i] != b'[' {
                i += 1;
            }
            if i > start {
                segments.push(PathSegment::Field(s[start..i].to_string()));
            }
        }
    }
    segments
}

pub(super) fn is_empty_value(v: &Value) -> bool {
    match v {
        Value::Null => true,
        Value::String(s) => s.trim().is_empty(),
        Value::Array(a) => a.is_empty(),
        _ => false,
    }
}

fn value_to_string_lossy(v: &Value) -> String {
    match v {
        Value::Null => String::new(),
        Value::String(s) => s.clone(),
        Value::Number(n) => n.to_string(),
        Value::Bool(b) => b.to_string(),
        Value::Array(items) => items
            .iter()
            .filter_map(value_to_nonempty_string)
            .collect::<Vec<_>>()
            .join(", "),
        Value::Object(_) => v.to_string(),
    }
}

pub(super) fn value_to_nonempty_string(v: &Value) -> Option<String> {
    let s = value_to_string_lossy(v);
    let trimmed = s.trim();
    if trimmed.is_empty() {
        None
    } else {
        Some(trimmed.to_string())
    }
}

pub(super) fn value_to_artists(v: &Value) -> Vec<String> {
    match v {
        Value::Array(items) => items
            .iter()
            .filter_map(|item| match item {
                Value::String(s) => {
                    let t = s.trim();
                    (!t.is_empty()).then(|| t.to_string())
                }
                Value::Object(map) => map
                    .get("name")
                    .or_else(|| map.get("title"))
                    .and_then(Value::as_str)
                    .map(str::trim)
                    .filter(|s| !s.is_empty())
                    .map(str::to_string),
                _ => None,
            })
            .collect(),
        Value::String(s) => {
            let trimmed = s.trim();
            if trimmed.is_empty() {
                Vec::new()
            } else {
                vec![trimmed.to_string()]
            }
        }
        _ => Vec::new(),
    }
}

fn value_to_f64(v: &Value) -> Option<f64> {
    match v {
        Value::Number(n) => n.as_f64(),
        Value::String(s) => s.trim().parse::<f64>().ok(),
        _ => None,
    }
}

pub(super) fn value_to_u64(v: &Value) -> Option<u64> {
    match v {
        Value::Number(n) => n
            .as_u64()
            .or_else(|| n.as_f64().map(|f| f.max(0.0).round() as u64)),
        Value::String(s) => {
            let trimmed = s.trim();
            if let Some(ms) = parse_mmss_to_ms(trimmed) {
                return Some(ms);
            }
            trimmed.parse::<u64>().ok().or_else(|| {
                trimmed
                    .parse::<f64>()
                    .ok()
                    .map(|f| f.max(0.0).round() as u64)
            })
        }
        _ => None,
    }
}
