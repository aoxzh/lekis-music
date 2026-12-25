//! 声明式社区音源规则的预览、批量导入、分享导出与音源测试台（DEV-03）。

use super::{PluginInfo, PluginManager, PluginStream, SourceTrack};
use lekis_plugin_host::{
    decode_rule_import_bundle, encode_rule_share_code, Capability, Permissions, PluginRuntime,
    RuleRuntime, RuleSpec, RuntimeKind,
};
use lekis_types::{ErrorCode, LekisError, Result};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::collections::HashSet;
use std::fs;
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

/// 导入声明式规则前的预览摘要（在写盘前展示给用户确认网络权限域名）。
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RuleImportPreview {
    /// 规范化后的反向域名插件 ID。
    pub id: String,
    /// 展示名称。
    pub name: String,
    /// 版本号。
    pub version: String,
    /// 作者（可选）。
    pub author: Option<String>,
    /// 声明的插件类型（如 `["source", "lyrics"]`）。
    pub kinds: Vec<String>,
    /// 规则允许访问的 HTTPS 域名白名单。
    pub network: Vec<String>,
    /// 允许附加播放请求头的域名列表。
    pub request_header_hosts: Vec<String>,
    /// 当前是否已安装同 ID 插件（提示将覆盖更新）。
    pub already_installed: bool,
}

/// 音源测试台返回的单条只读曲目（不会写入用户资料库）。
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PluginTestTrack {
    /// 上游曲目 ID（可直接送入 `test_plugin_stream` 验证播放地址）。
    pub id: String,
    /// 曲目标题。
    pub title: String,
    /// 艺人列表。
    pub artists: Vec<String>,
    /// 专辑名（可选）。
    pub album: Option<String>,
    /// 时长（毫秒）。
    pub duration_ms: u64,
    /// 封面地址（可选）。
    pub artwork_url: Option<String>,
}

/// 音源搜索测试台结果。
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PluginSearchTestResult {
    /// 解析到的曲目列表。
    pub tracks: Vec<PluginTestTrack>,
    /// 下一页游标（若有）。
    pub next: Option<String>,
    /// 实测耗时（毫秒）。
    pub latency_ms: u64,
}

/// 播放流解析测试台结果。
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PluginStreamTestResult {
    /// 已通过网络权限校验的播放地址（HTTPS）。
    pub url: String,
    /// 播放地址主机名。
    pub host: String,
    /// 附带的请求头键名（脱敏：不暴露具体值）。
    pub header_keys: Vec<String>,
    /// MIME 类型（可选）。
    pub mime_type: Option<String>,
    /// 过期时间戳（Unix 毫秒，可选）。
    pub expires_at: Option<u64>,
    /// 实测耗时（毫秒）。
    pub latency_ms: u64,
}

#[derive(Deserialize)]
struct TestTrackPage {
    items: Vec<SourceTrack>,
    #[serde(default)]
    next: Option<String>,
}

impl PluginManager {
    /// 预解析单条/多条规则 JSON 或 `lekis://rule/...` 分享码，不写入磁盘，供界面确认权限后安装。
    pub async fn preview_rule_import(&self, raw_input: &str) -> Result<Vec<RuleImportPreview>> {
        let parsed = decode_rule_import_bundle(raw_input)?;
        let installed_ids: HashSet<String> = self.list().await?.into_iter().map(|p| p.id).collect();
        Ok(parsed
            .into_iter()
            .map(|(manifest, _)| RuleImportPreview {
                already_installed: installed_ids.contains(&manifest.id),
                id: manifest.id,
                name: manifest.name,
                version: manifest.version,
                author: manifest.author,
                kinds: manifest
                    .kinds
                    .iter()
                    .map(|k| k.as_str().to_string())
                    .collect(),
                network: manifest.permissions.network,
                request_header_hosts: manifest
                    .permissions
                    .request_headers
                    .keys()
                    .cloned()
                    .collect(),
            })
            .collect())
    }

    /// 导入单条或多条声明式规则（JSON 对象 / 数组 / `{ "rules": [...] }` / `lekis://rule/...` 分享码）。
    pub async fn install_rule_text(&self, raw_input: &str) -> Result<Vec<PluginInfo>> {
        let parsed = decode_rule_import_bundle(raw_input)?;
        let mut installed = Vec::with_capacity(parsed.len());
        let stamp = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map(|d| d.as_nanos())
            .unwrap_or(0);
        for (idx, (manifest, canonical_json)) in parsed.into_iter().enumerate() {
            let temp_dir = std::env::temp_dir().join(format!(
                "lekis-rule-import-{}-{stamp}-{idx}",
                std::process::id()
            ));
            let _ = fs::remove_dir_all(&temp_dir);
            fs::create_dir_all(&temp_dir)?;
            let write_res = fs::write(temp_dir.join("plugin.json"), &canonical_json);
            let install_res = match write_res {
                Ok(()) => self.install(&temp_dir).await,
                Err(err) => Err(err.into()),
            };
            let _ = fs::remove_dir_all(&temp_dir);
            match install_res {
                Ok(info) => installed.push(info),
                Err(err) => {
                    return Err(LekisError::new(
                        err.code,
                        format!("导入规则 {} 失败：{}", manifest.id, err.message),
                    ));
                }
            }
        }
        Ok(installed)
    }

    /// 导出已安装声明式规则插件的完整自包含 JSON（若规则存放在 `entry` 文件中会自动内联）。
    pub fn export_rule_json(&self, plugin_id: &str) -> Result<String> {
        let (directory, manifest) = self.find_installed(plugin_id)?;
        let mut manifest = manifest.ok_or_else(|| LekisError::invalid("插件清单无效"))?;
        if manifest.runtime != RuntimeKind::Rule {
            return Err(LekisError::unsupported("仅声明式规则插件支持导出 JSON"));
        }
        if manifest.rule.is_none() {
            let entry = manifest
                .entry
                .as_deref()
                .ok_or_else(|| LekisError::invalid("规则插件缺少 rule 定义与 entry 文件"))?;
            lekis_plugin_host::native::validate_plugin_entry(&directory, entry)?;
            let raw = fs::read_to_string(directory.join(entry))?;
            let val: Value = serde_json::from_str(&raw)
                .map_err(|e| LekisError::invalid(format!("规则文件 JSON 无效：{e}")))?;
            manifest.rule = Some(val);
            manifest.entry = None;
        }
        serde_json::to_string_pretty(&manifest)
            .map_err(|e| LekisError::internal(format!("规则序列化失败：{e}")))
    }

    /// 导出已安装声明式规则插件的 `lekis://rule/<base64url>` 社区分享码。
    pub fn export_rule_share_code(&self, plugin_id: &str) -> Result<String> {
        let raw = self.export_rule_json(plugin_id)?;
        encode_rule_share_code(&raw)
    }

    /// 只读测试已安装音源插件的搜索能力（不写入资料库，返回耗时与解析结果）。
    pub async fn test_plugin_search(
        &self,
        plugin_id: &str,
        query: &str,
        limit: u32,
    ) -> Result<PluginSearchTestResult> {
        let query = query.trim();
        if query.is_empty() {
            return Err(LekisError::invalid("测试搜索关键词不能为空"));
        }
        let (_, manifest) = self.find_installed(plugin_id)?;
        let manifest = manifest.ok_or_else(|| LekisError::invalid("插件清单无效"))?;
        if !manifest
            .kinds
            .contains(&lekis_plugin_host::PluginKind::Source)
        {
            return Err(LekisError::unsupported("该插件不是音源插件"));
        }
        let limit = limit.clamp(1, 30);
        let started = Instant::now();
        let value = self
            .call(
                plugin_id,
                Capability::Search,
                json!({ "query": query, "type": "track", "limit": limit }),
            )
            .await?;
        let latency_ms = started.elapsed().as_millis() as u64;
        parse_search_test_result(value, limit as usize, latency_ms)
    }

    /// 测试已安装音源插件的播放流解析（含完整网络域名、请求头与有效期权限检查）。
    pub async fn test_plugin_stream(
        &self,
        plugin_id: &str,
        track_id: &str,
    ) -> Result<PluginStreamTestResult> {
        let track_id = track_id.trim();
        if track_id.is_empty() {
            return Err(LekisError::invalid("测试曲目 ID 不能为空"));
        }
        let started = Instant::now();
        let stream = self.stream(plugin_id, track_id).await?;
        let latency_ms = started.elapsed().as_millis() as u64;
        stream_to_test_result(stream, latency_ms)
    }

    /// 内存热测未保存的声明式规则草稿的搜索能力（不落盘、不写库）。
    pub async fn test_rule_draft_search(
        &self,
        raw_rule_json: &str,
        query: &str,
        limit: u32,
    ) -> Result<PluginSearchTestResult> {
        let query = query.trim();
        if query.is_empty() {
            return Err(LekisError::invalid("测试搜索关键词不能为空"));
        }
        let (runtime, _) = build_draft_rule_runtime(raw_rule_json)?;
        let limit = limit.clamp(1, 30);
        let started = Instant::now();
        let value = runtime
            .call(
                Capability::Search,
                json!({ "query": query, "type": "track", "limit": limit }),
            )
            .await?;
        let latency_ms = started.elapsed().as_millis() as u64;
        parse_search_test_result(value, limit as usize, latency_ms)
    }

    /// 内存热测未保存的声明式规则草稿的播放流解析（含完整权限校验）。
    pub async fn test_rule_draft_stream(
        &self,
        raw_rule_json: &str,
        track_id: &str,
    ) -> Result<PluginStreamTestResult> {
        let track_id = track_id.trim();
        if track_id.is_empty() {
            return Err(LekisError::invalid("测试曲目 ID 不能为空"));
        }
        let (runtime, manifest) = build_draft_rule_runtime(raw_rule_json)?;
        let quality = self.preferred_stream_quality().await;
        let started = Instant::now();
        let value = runtime
            .call(
                Capability::Stream,
                json!({ "id": track_id, "quality": quality }),
            )
            .await?;
        let stream = super::validate_stream_result(value, &manifest)?;
        let latency_ms = started.elapsed().as_millis() as u64;
        stream_to_test_result(stream, latency_ms)
    }
}

fn build_draft_rule_runtime(
    raw_rule_json: &str,
) -> Result<(RuleRuntime, lekis_plugin_host::PluginManifest)> {
    let mut bundle = decode_rule_import_bundle(raw_rule_json)?;
    if bundle.len() != 1 {
        return Err(LekisError::invalid("规则测试台一次仅支持测试单条规则"));
    }
    let (manifest, _) = bundle.remove(0);
    let rule_val = manifest
        .rule
        .as_ref()
        .ok_or_else(|| LekisError::invalid("规则草稿缺少 rule 定义"))?;
    let spec = RuleSpec::parse(rule_val)?;
    let perms = Permissions::new(&manifest.permissions, &[]);
    let mut runtime = RuleRuntime::load(manifest.clone(), perms, spec)?;
    runtime.set_call_timeout(Duration::from_secs(30));
    Ok((runtime, manifest))
}

fn parse_search_test_result(
    value: Value,
    limit: usize,
    latency_ms: u64,
) -> Result<PluginSearchTestResult> {
    let page: TestTrackPage = serde_json::from_value(value)
        .map_err(|e| LekisError::invalid(format!("插件搜索返回结构无效：{e}")))?;
    let tracks = page
        .items
        .into_iter()
        .take(limit)
        .map(|t| PluginTestTrack {
            id: t.id,
            title: t.title,
            artists: t.artists,
            album: t.album,
            duration_ms: t.duration_ms,
            artwork_url: t.artwork_url,
        })
        .collect();
    Ok(PluginSearchTestResult {
        tracks,
        next: page.next,
        latency_ms,
    })
}

fn stream_to_test_result(stream: PluginStream, latency_ms: u64) -> Result<PluginStreamTestResult> {
    let parsed = url::Url::parse(&stream.url)
        .map_err(|e| LekisError::new(ErrorCode::Plugin, format!("播放地址无效：{e}")))?;
    let host = parsed.host_str().unwrap_or_default().to_string();
    Ok(PluginStreamTestResult {
        url: stream.url,
        host,
        header_keys: stream.headers.keys().cloned().collect(),
        mime_type: stream.mime_type,
        expires_at: stream.expires_at,
        latency_ms,
    })
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used)]
mod tests {
    use super::*;
    use lekis_library::Library;
    use std::path::PathBuf;
    use std::sync::atomic::{AtomicU32, Ordering};

    static SEQ: AtomicU32 = AtomicU32::new(0);

    fn temp_manager(tag: &str) -> (PathBuf, Library, PluginManager) {
        let id = SEQ.fetch_add(1, Ordering::SeqCst);
        let root =
            std::env::temp_dir().join(format!("lekis-rule-mgr-{tag}-{}-{id}", std::process::id()));
        let _ = fs::remove_dir_all(&root);
        fs::create_dir_all(&root).unwrap();
        let lib = Library::open(&root.join("library.sqlite")).unwrap();
        let mgr = PluginManager::new(&root, lib.clone());
        (root, lib, mgr)
    }

    #[tokio::test]
    async fn rule_preview_install_export_share_and_json_file_install_work_end_to_end() {
        let (root, _lib, mgr) = temp_manager("roundtrip");
        let rule_json = r#"{
            "schema": "lekis-rule/1",
            "id": "open-archive",
            "name": "Open Archive Demo",
            "version": "1.2.0",
            "author": "Community",
            "baseUrl": "https://archive.example.org",
            "stream": { "url": "{{baseUrl}}/download/{{id}}.flac" }
        }"#;

        let previews = mgr.preview_rule_import(rule_json).await.unwrap();
        assert_eq!(previews.len(), 1);
        assert_eq!(previews[0].id, "rule.open-archive");
        assert_eq!(previews[0].network, vec!["archive.example.org"]);
        assert!(!previews[0].already_installed);

        let installed = mgr.install_rule_text(rule_json).await.unwrap();
        assert_eq!(installed.len(), 1);
        assert_eq!(installed[0].id, "rule.open-archive");
        assert_eq!(installed[0].runtime, "rule");

        // 再次预览会提示已安装
        let previews2 = mgr.preview_rule_import(rule_json).await.unwrap();
        assert!(previews2[0].already_installed);

        // 导出 JSON 与分享码，并回环导入验证
        let exported = mgr.export_rule_json("rule.open-archive").unwrap();
        assert!(exported.contains("\"runtime\": \"rule\""));
        let share_code = mgr.export_rule_share_code("rule.open-archive").unwrap();
        assert!(share_code.starts_with("lekis://rule/"));
        let re_installed = mgr.install_rule_text(&share_code).await.unwrap();
        assert_eq!(re_installed[0].id, "rule.open-archive");

        // 直接通过 .json 单文件安装
        let json_file = root.join("single-rule.json");
        fs::write(
            &json_file,
            rule_json.replace("open-archive", "open-archive-file"),
        )
        .unwrap();
        let from_file = mgr.install(&json_file).await.unwrap();
        assert_eq!(from_file.id, "rule.open-archive-file");
        assert_eq!(from_file.runtime, "rule");

        // 直接 URL 模板规则无需联网也能通过测试台验证播放地址与域名白名单
        let stream_test = mgr
            .test_plugin_stream("rule.open-archive", "symphony-5")
            .await
            .unwrap();
        assert_eq!(
            stream_test.url,
            "https://archive.example.org/download/symphony-5.flac"
        );
        assert_eq!(stream_test.host, "archive.example.org");

        // 未保存草稿热测：越权域名必须被拦截
        let evil_draft = r#"{
            "schema": "lekis-rule/1",
            "id": "evil-draft",
            "name": "Evil Draft",
            "baseUrl": "https://good.example.org",
            "stream": { "url": "https://evil.example.net/{{id}}.mp3" }
        }"#;
        let err = mgr
            .test_rule_draft_stream(evil_draft, "x")
            .await
            .unwrap_err();
        assert_eq!(err.code, ErrorCode::Unsupported);

        let _ = fs::remove_dir_all(&root);
    }
}
