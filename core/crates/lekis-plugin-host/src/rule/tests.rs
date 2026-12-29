use super::*;
use crate::js_host::{HostError, HttpRequest, HttpResponse, HttpTransport};
use crate::manifest::{Capability, PluginManifest, RuntimeKind};
use crate::permission::Permissions;
use crate::runtime::PluginRuntime;
use serde_json::{json, Value};
use std::collections::BTreeMap;
use std::sync::Arc;

struct MockTransport {
    handler: Box<dyn Fn(HttpRequest) -> std::result::Result<HttpResponse, HostError> + Send + Sync>,
}

impl HttpTransport for MockTransport {
    fn fetch(&self, request: HttpRequest) -> std::result::Result<HttpResponse, HostError> {
        (self.handler)(request)
    }
}

fn ok_json(body: Value) -> HttpResponse {
    HttpResponse::text(
        200,
        BTreeMap::from([("content-type".into(), "application/json".into())]),
        body.to_string(),
    )
}

#[tokio::test]
async fn json_api_rule_searches_streams_browses_and_fetches_lyrics() {
    let raw_rule = r#"{
        "schema": "lekis-rule/1",
        "id": "open-audio",
        "name": "Open Audio Rule",
        "version": "1.0.0",
        "author": "Community",
        "baseUrl": "https://api.openaudio.example",
        "permissions": {
            "network": ["api.openaudio.example", "cdn.openaudio.example"],
            "requestHeaders": { "cdn.openaudio.example": {} }
        },
        "qualityMap": { "lossless": "flac", "high": "320" },
        "search": {
            "request": {
                "url": "{{baseUrl}}/search",
                "query": { "q": "{{query}}", "limit": "{{limit}}", "page": "{{page}}" }
            },
            "list": "$.data.items[*]",
            "fields": {
                "id": "$.id",
                "title": "$.name",
                "artists": "$.artists[*].name || $.artist",
                "album": "$.album.title",
                "durationMs": { "path": "$.durationSec", "transform": ["secToMs"] },
                "artworkUrl": { "path": "$.cover", "transform": ["absUrl"] }
            },
            "nextCursor": "$.data.next"
        },
        "stream": {
            "steps": [
                {
                    "request": { "url": "{{baseUrl}}/token/{{id}}" },
                    "extract": { "tk": "$.token" }
                }
            ],
            "request": { "url": "{{baseUrl}}/play/{{id}}?q={{quality}}&t={{vars.tk}}" },
            "url": "$.streamUrl",
            "headers": { "Referer": "{{baseUrl}}/" },
            "mimeType": "$.mime",
            "ttlSec": 600
        },
        "browse": {
            "root": [
                { "kind": "chart", "id": "charts", "title": "精选榜单" }
            ],
            "routes": [
                {
                    "prefix": "charts",
                    "request": { "url": "{{baseUrl}}/charts" },
                    "list": "$.tracks[*]",
                    "itemKind": "track",
                    "trackFields": {
                        "id": "$.id",
                        "title": "$.title",
                        "artists": "$.artist",
                        "durationMs": { "path": "$.length", "transform": ["mmssToMs"] }
                    }
                }
            ]
        },
        "lyrics": {
            "request": { "url": "{{baseUrl}}/lyrics/{{id}}" },
            "content": "$.lrc",
            "translation": "$.tlyric"
        }
    }"#;

    let manifest = PluginManifest::parse(raw_rule).unwrap();
    assert_eq!(manifest.id, "rule.open-audio");
    assert_eq!(manifest.runtime, RuntimeKind::Rule);
    assert!(manifest.kinds.contains(&crate::PluginKind::Source));
    assert!(manifest.kinds.contains(&crate::PluginKind::Lyrics));

    let spec = RuleSpec::parse(manifest.rule.as_ref().unwrap()).unwrap();
    let perms = Permissions::new(&manifest.permissions, &[]);
    let transport = Arc::new(MockTransport {
        handler: Box::new(|req| {
            if req.url.contains("/search") {
                assert!(req.url.contains("q=moon"));
                Ok(ok_json(json!({
                    "data": {
                        "items": [{
                            "id": "trk-1",
                            "name": "Moonlight",
                            "artists": [{"name": "Luna"}, {"name": "Sol"}],
                            "album": {"title": "Night"},
                            "durationSec": 185.5,
                            "cover": "/covers/1.jpg"
                        }],
                        "next": "cursor-2"
                    }
                })))
            } else if req.url.contains("/token/trk-1") {
                Ok(ok_json(json!({ "token": "abc123" })))
            } else if req.url.contains("/play/trk-1") {
                assert!(req.url.contains("q=320"));
                assert!(req.url.contains("t=abc123"));
                Ok(ok_json(json!({
                    "streamUrl": "https://cdn.openaudio.example/audio/trk-1.flac",
                    "mime": "audio/flac"
                })))
            } else if req.url.contains("/charts") {
                Ok(ok_json(json!({
                    "tracks": [{
                        "id": "c-1",
                        "title": "Chart Song",
                        "artist": "Band",
                        "length": "03:45"
                    }]
                })))
            } else if req.url.contains("/lyrics/trk-1") {
                Ok(ok_json(json!({
                    "lrc": "[00:01.00]Hello",
                    "tlyric": "[00:01.00]你好"
                })))
            } else {
                Err(HostError::unavailable(format!(
                    "unexpected url {}",
                    req.url
                )))
            }
        }),
    });

    let runtime = RuleRuntime::load_with_transport(manifest, perms, spec, transport).unwrap();
    let search_res = runtime
        .call(Capability::Search, json!({ "query": "moon", "limit": 10 }))
        .await
        .unwrap();
    assert_eq!(search_res["next"], "cursor-2");
    assert_eq!(search_res["items"][0]["id"], "trk-1");
    assert_eq!(search_res["items"][0]["title"], "Moonlight");
    assert_eq!(search_res["items"][0]["artists"], json!(["Luna", "Sol"]));
    assert_eq!(search_res["items"][0]["durationMs"], 185500);
    assert_eq!(
        search_res["items"][0]["artworkUrl"],
        "https://api.openaudio.example/covers/1.jpg"
    );

    let stream_res = runtime
        .call(
            Capability::Stream,
            json!({ "id": "trk-1", "quality": "high" }),
        )
        .await
        .unwrap();
    assert_eq!(
        stream_res["url"],
        "https://cdn.openaudio.example/audio/trk-1.flac"
    );
    assert_eq!(
        stream_res["headers"]["Referer"],
        "https://api.openaudio.example/"
    );
    assert_eq!(stream_res["mimeType"], "audio/flac");
    assert!(stream_res["expiresAt"].as_u64().unwrap() > 0);

    let root_browse = runtime
        .call(Capability::Browse, json!({ "path": "" }))
        .await
        .unwrap();
    assert_eq!(root_browse["items"][0]["id"], "charts");

    let chart_browse = runtime
        .call(Capability::Browse, json!({ "path": "charts" }))
        .await
        .unwrap();
    assert_eq!(chart_browse["items"][0]["durationMs"], 225000);

    let lrc = runtime
        .call(Capability::Lyrics, json!({ "id": "trk-1" }))
        .await
        .unwrap();
    assert_eq!(lrc["content"], "[00:01.00]Hello\n[00:01.00]你好");
}

#[tokio::test]
async fn html_regex_rule_extracts_tracks_and_enforces_domain_permissions() {
    let raw_rule = r#"{
        "schema": "lekis-rule/1",
        "id": "community.html.demo",
        "name": "HTML Demo",
        "baseUrl": "https://music.example.org",
        "search": {
            "request": { "url": "{{baseUrl}}/s?k={{query}}" },
            "list": {
                "regex": "<li data-id=\"(?P<id>[^\"]+)\"><a[^>]*>(?P<title>[^<]+)</a><span>(?P<artist>[^<]+)</span></li>",
                "all": true
            },
            "fields": {
                "id": "$.id",
                "title": { "path": "$.title", "transform": ["htmlUnescape", "trim"] },
                "artists": { "path": "$.artist", "transform": ["htmlUnescape", "trim"] }
            }
        },
        "stream": {
            "url": "{{baseUrl}}/files/{{id}}.mp3"
        }
    }"#;

    let manifest = PluginManifest::parse(raw_rule).unwrap();
    // baseUrl 自动推导网络权限域名为 music.example.org
    assert_eq!(manifest.permissions.network, vec!["music.example.org"]);

    let spec = RuleSpec::parse(manifest.rule.as_ref().unwrap()).unwrap();
    let perms = Permissions::new(&manifest.permissions, &[]);
    let transport = Arc::new(MockTransport {
        handler: Box::new(|_| {
            Ok(HttpResponse::text(
                200,
                BTreeMap::new(),
                r#"<ul><li data-id="42"><a href="/42">Rock &amp; Roll </a><span> The Band </span></li></ul>"#,
            ))
        }),
    });
    let runtime = RuleRuntime::load_with_transport(manifest, perms, spec, transport).unwrap();
    let res = runtime
        .call(Capability::Search, json!({ "query": "rock" }))
        .await
        .unwrap();
    assert_eq!(res["items"][0]["id"], "42");
    assert_eq!(res["items"][0]["title"], "Rock & Roll");
    assert_eq!(res["items"][0]["artists"], json!(["The Band"]));

    let stream = runtime
        .call(Capability::Stream, json!({ "id": "42", "quality": "high" }))
        .await
        .unwrap();
    assert_eq!(stream["url"], "https://music.example.org/files/42.mp3");
}

#[test]
fn share_code_and_batch_import_roundtrip_and_reject_non_rules() {
    let raw = r#"{
        "schema": "lekis-rule/1",
        "id": "demo-share",
        "name": "Demo Share",
        "baseUrl": "https://audio.example.com",
        "stream": { "url": "{{baseUrl}}/{{id}}.flac" }
    }"#;
    let code = encode_rule_share_code(raw).unwrap();
    assert!(code.starts_with(RULE_SHARE_PREFIX));

    let decoded = decode_rule_import_bundle(&code).unwrap();
    assert_eq!(decoded.len(), 1);
    assert_eq!(decoded[0].0.id, "rule.demo-share");

    // 多行分享码批量导入
    let multi = format!("{code}\n{code}");
    assert_eq!(decode_rule_import_bundle(&multi).unwrap().len(), 2);

    // 拒绝 JS 插件冒充规则导入
    let js_plugin = r#"{
        "id": "dev.evil.js",
        "name": "Evil",
        "version": "1.0.0",
        "apiVersion": "1.0",
        "minAppVersion": "0.1.0",
        "runtime": "js",
        "entry": "index.js",
        "kinds": ["source"]
    }"#;
    assert!(decode_rule_import_bundle(js_plugin).is_err());
}

#[test]
fn example_open_rule_source_manifest_parses_and_validates() {
    let json = include_str!("../../../../../plugin-sdk/examples/open-rule-source/plugin.json");
    let manifest = PluginManifest::parse(json).unwrap();
    assert_eq!(manifest.id, "dev.lekis.example.open-archive-rule");
    assert_eq!(manifest.runtime, RuntimeKind::Rule);
    assert!(manifest
        .permissions
        .network
        .contains(&"archive.org".to_string()));
    let spec = RuleSpec::parse(manifest.rule.as_ref().unwrap()).unwrap();
    let caps = spec.capabilities();
    assert!(caps.contains(&Capability::Search));
    assert!(caps.contains(&Capability::Stream));
    assert!(caps.contains(&Capability::Browse));
}

#[tokio::test]
async fn accepts_sdk_aliases_transforms_next_and_expires_at() {
    let manifest = PluginManifest::parse(
        r#"{
            "id": "dev.lekis.test.sdkalias",
            "name": "SDK Alias",
            "version": "1.0.0",
            "apiVersion": "1.3",
            "minAppVersion": "0.1.0",
            "runtime": "rule",
            "kinds": ["source"],
            "permissions": { "network": ["api.example.com"] },
            "rule": {
                "baseUrl": "https://api.example.com",
                "search": {
                    "request": { "url": "{{baseUrl}}/search?q={{query}}" },
                    "list": "$.items[*]",
                    "fields": {
                        "id": "$.id",
                        "title": { "path": "$.name", "transforms": ["trim"] }
                    },
                    "next": "$.cursor"
                },
                "stream": {
                    "request": { "url": "{{baseUrl}}/stream/{{id}}" },
                    "url": "$.url",
                    "expiresAt": "$.exp"
                }
            }
        }"#,
    )
    .unwrap();
    let spec = RuleSpec::parse(manifest.rule.as_ref().unwrap()).unwrap();
    let perms = Permissions::new(&manifest.permissions, &[]);
    let transport = Arc::new(MockTransport {
        handler: Box::new(|req| {
            if req.url.contains("/search") {
                Ok(HttpResponse::text(
                    200,
                    BTreeMap::new(),
                    r#"{"items":[{"id":"1","name":"  Hello  "}],"cursor":"page-2"}"#,
                ))
            } else {
                Ok(HttpResponse::text(
                    200,
                    BTreeMap::new(),
                    r#"{"url":"https://api.example.com/1.flac","exp":4102444800000}"#,
                ))
            }
        }),
    });
    let runtime = RuleRuntime::load_with_transport(manifest, perms, spec, transport).unwrap();
    let search = runtime
        .call(Capability::Search, json!({ "query": "hi" }))
        .await
        .unwrap();
    assert_eq!(search["items"][0]["title"], "Hello");
    assert_eq!(search["next"], "page-2");

    let stream = runtime
        .call(Capability::Stream, json!({ "id": "1", "quality": "high" }))
        .await
        .unwrap();
    assert_eq!(stream["url"], "https://api.example.com/1.flac");
    assert_eq!(stream["expiresAt"], 4_102_444_800_000u64);
}
