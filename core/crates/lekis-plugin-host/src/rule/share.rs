//! 社区规则分享码（`lekis://rule/<base64url>`）与批量导入解析。

use super::spec::RuleSpec;
use super::{MAX_IMPORT_BATCH, MAX_SINGLE_RULE_BYTES, RULE_SHARE_PREFIX};
use crate::manifest::{PluginManifest, RuntimeKind};
use base64::Engine as _;
use lekis_types::{LekisError, Result};
use serde_json::Value;

// ---------------------------------------------------------------------------
// 社区规则分享码（lekis://rule/<base64url>）与批量导入解析
// ---------------------------------------------------------------------------

/// 将一条已校验的声明式规则 `plugin.json` 编码为 `lekis://rule/<base64url>` 分享码。
pub fn encode_rule_share_code(raw_manifest_json: &str) -> Result<String> {
    let (manifest, canonical_json) = normalize_and_validate_single_rule(raw_manifest_json)?;
    if manifest.runtime != RuntimeKind::Rule {
        return Err(LekisError::unsupported("仅声明式规则插件支持导出分享码"));
    }
    let encoded =
        base64::engine::general_purpose::URL_SAFE_NO_PAD.encode(canonical_json.as_bytes());
    Ok(format!("{RULE_SHARE_PREFIX}{encoded}"))
}

/// 解析用户粘贴或导入的规则文本：支持单条 JSON、规则数组、`{ "rules": [...] }`、
/// 或一行/多行 `lekis://rule/<base64url>` 分享链接。
///
/// 返回每条校验通过的 `(PluginManifest, canonical_plugin_json)`。
pub fn decode_rule_import_bundle(raw_input: &str) -> Result<Vec<(PluginManifest, String)>> {
    let trimmed = raw_input.trim();
    if trimmed.is_empty() {
        return Err(LekisError::invalid("规则内容为空"));
    }
    if trimmed.len() > MAX_SINGLE_RULE_BYTES * MAX_IMPORT_BATCH {
        return Err(LekisError::invalid("导入的规则文本体积过大"));
    }

    // 1. 支持单行或多行 `lekis://rule/<base64url>` 分享码。
    if trimmed.starts_with(RULE_SHARE_PREFIX) {
        let mut results = Vec::new();
        for line in trimmed.lines() {
            let line = line.trim();
            if line.is_empty() {
                continue;
            }
            let payload = line
                .strip_prefix(RULE_SHARE_PREFIX)
                .ok_or_else(|| LekisError::invalid(format!("无效的规则分享链接前缀：{line}")))?;
            let decoded = base64::engine::general_purpose::URL_SAFE_NO_PAD
                .decode(payload.trim())
                .or_else(|_| base64::engine::general_purpose::URL_SAFE.decode(payload.trim()))
                .or_else(|_| base64::engine::general_purpose::STANDARD.decode(payload.trim()))
                .map_err(|e| LekisError::invalid(format!("规则分享码 Base64 解码失败：{e}")))?;
            if decoded.len() > MAX_SINGLE_RULE_BYTES {
                return Err(LekisError::invalid("单条规则体积超过 512 KiB 上限"));
            }
            let json_str = String::from_utf8(decoded)
                .map_err(|e| LekisError::invalid(format!("规则分享码不是有效 UTF-8：{e}")))?;
            results.push(normalize_and_validate_single_rule(&json_str)?);
            if results.len() > MAX_IMPORT_BATCH {
                return Err(LekisError::invalid(format!(
                    "单次最多导入 {MAX_IMPORT_BATCH} 条规则"
                )));
            }
        }
        if results.is_empty() {
            return Err(LekisError::invalid("未找到有效的规则分享码"));
        }
        return Ok(results);
    }

    // 2. 支持单条 JSON 对象、JSON 数组或 `{ "rules": [...] }` 规则包。
    let doc: Value = serde_json::from_str(trimmed)
        .map_err(|e| LekisError::invalid(format!("规则 JSON 解析失败：{e}")))?;
    if let Some(arr) = doc.as_array() {
        return decode_rule_array(arr);
    }
    if let Some(arr) = doc.get("rules").and_then(Value::as_array) {
        return decode_rule_array(arr);
    }
    Ok(vec![normalize_and_validate_single_rule(trimmed)?])
}

fn decode_rule_array(items: &[Value]) -> Result<Vec<(PluginManifest, String)>> {
    if items.is_empty() {
        return Err(LekisError::invalid("规则列表为空"));
    }
    if items.len() > MAX_IMPORT_BATCH {
        return Err(LekisError::invalid(format!(
            "单次最多导入 {MAX_IMPORT_BATCH} 条规则"
        )));
    }
    let mut out = Vec::with_capacity(items.len());
    for item in items {
        let serialized = serde_json::to_string(item)
            .map_err(|e| LekisError::invalid(format!("规则序列化失败：{e}")))?;
        out.push(normalize_and_validate_single_rule(&serialized)?);
    }
    Ok(out)
}

fn normalize_and_validate_single_rule(raw_json: &str) -> Result<(PluginManifest, String)> {
    if raw_json.len() > MAX_SINGLE_RULE_BYTES {
        return Err(LekisError::invalid("单条规则体积超过 512 KiB 上限"));
    }
    let manifest = PluginManifest::parse(raw_json)?;
    if manifest.runtime != RuntimeKind::Rule {
        return Err(LekisError::invalid(
            "仅支持导入声明式规则（runtime: \"rule\"）",
        ));
    }
    let rule_val = manifest
        .rule
        .as_ref()
        .ok_or_else(|| LekisError::invalid("单文件规则导入必须包含内联 rule 定义"))?;
    let spec = RuleSpec::parse(rule_val)?;
    spec.validate()?;
    let canonical = serde_json::to_string_pretty(&manifest)
        .map_err(|e| LekisError::internal(format!("规则清单序列化失败：{e}")))?;
    Ok((manifest, canonical))
}
