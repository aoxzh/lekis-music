//! AcoustID 声学指纹在线识别（ENR-05：Chromaprint -> AcoustID -> MusicBrainz Recording MBID）。
//!
//! 客户端仅将纯音频指纹与曲目时长发往 `https://api.acoustid.org/v2/lookup`，
//! 不上传音频文件或本地路径；遵守 AcoustID 每秒不超过 3 次的官方限速。

use crate::http;
use crate::throttle::RateLimiter;
use lekis_types::{LekisError, Result};
use std::time::Duration;

/// AcoustID 识别出的录音匹配条目。
#[derive(Debug, Clone, PartialEq)]
pub struct AcoustIdMatch {
    /// AcoustID 置信度（`0.0..=1.0`）。
    pub score: f32,
    /// MusicBrainz Recording ID（UUID）。
    pub recording_mbid: String,
    /// 录音标题（若 AcoustID 返回了 recordings 元数据）。
    pub title: Option<String>,
    /// 艺人列表。
    pub artists: Vec<String>,
    /// 录音时长（秒）。
    pub duration_secs: Option<u32>,
}

/// AcoustID v2 API 客户端。
pub struct AcoustIdClient {
    client: reqwest::Client,
    limiter: RateLimiter,
    endpoint: String,
}

impl AcoustIdClient {
    /// 创建指向官方 `https://api.acoustid.org/v2/lookup` 的客户端。
    pub fn new() -> Result<Self> {
        Self::with_endpoint("https://api.acoustid.org/v2/lookup")
    }

    /// 指定自定义端点（单元测试用）。
    pub fn with_endpoint(endpoint: impl Into<String>) -> Result<Self> {
        Ok(Self {
            client: http::client()?,
            limiter: RateLimiter::new(Duration::from_millis(350)),
            endpoint: endpoint.into(),
        })
    }

    /// 用 Chromaprint 指纹字符串与时长（秒）查询 MusicBrainz Recording ID。
    pub async fn lookup(
        &self,
        api_key: &str,
        duration_secs: u32,
        fingerprint: &str,
    ) -> Result<Vec<AcoustIdMatch>> {
        let key = api_key.trim();
        if key.is_empty() {
            return Err(LekisError::invalid(
                "请先在设置中填写 AcoustID API Key（可在 acoustid.org 免费申请）",
            ));
        }
        if duration_secs == 0 || fingerprint.trim().is_empty() {
            return Err(LekisError::invalid("音频指纹或时长无效"));
        }
        self.limiter.acquire().await;
        let resp = self
            .client
            .post(&self.endpoint)
            .form(&[
                ("client", key),
                ("meta", "recordings"),
                ("duration", &duration_secs.to_string()),
                ("fingerprint", fingerprint.trim()),
            ])
            .send()
            .await
            .map_err(http::network)?;
        if !resp.status().is_success() {
            return Err(http::status(resp.status().as_u16(), "acoustid lookup"));
        }
        let body: serde_json::Value = resp.json().await.map_err(http::network)?;
        if body.get("status").and_then(|v| v.as_str()) != Some("ok") {
            let msg = body
                .pointer("/error/message")
                .and_then(|v| v.as_str())
                .unwrap_or("acoustid lookup failed");
            return Err(LekisError::invalid(msg.to_string()));
        }
        Ok(parse_acoustid_results(&body))
    }
}

fn parse_acoustid_results(body: &serde_json::Value) -> Vec<AcoustIdMatch> {
    let mut out = Vec::new();
    let Some(results) = body.get("results").and_then(|v| v.as_array()) else {
        return out;
    };
    for item in results {
        let score = item
            .get("score")
            .and_then(|v| v.as_f64())
            .unwrap_or(0.0)
            .clamp(0.0, 1.0) as f32;
        let Some(recordings) = item.get("recordings").and_then(|v| v.as_array()) else {
            continue;
        };
        for rec in recordings {
            let Some(mbid) = rec
                .get("id")
                .and_then(|v| v.as_str())
                .map(str::trim)
                .filter(|s| !s.is_empty())
            else {
                continue;
            };
            let title = rec
                .get("title")
                .and_then(|v| v.as_str())
                .map(str::trim)
                .filter(|s| !s.is_empty())
                .map(str::to_string);
            let duration_secs = rec
                .get("duration")
                .and_then(|v| v.as_f64())
                .filter(|d| d.is_finite() && *d > 0.0)
                .map(|d| d.round() as u32);
            let artists = rec
                .get("artists")
                .and_then(|v| v.as_array())
                .map(|arr| {
                    arr.iter()
                        .filter_map(|a| {
                            a.get("name")
                                .and_then(|v| v.as_str())
                                .map(str::trim)
                                .filter(|s| !s.is_empty())
                                .map(str::to_string)
                        })
                        .collect()
                })
                .unwrap_or_default();
            out.push(AcoustIdMatch {
                score,
                recording_mbid: mbid.to_string(),
                title,
                artists,
                duration_secs,
            });
        }
    }
    out.sort_by(|a, b| b.score.total_cmp(&a.score));
    out
}

#[cfg(test)]
#[allow(clippy::unwrap_used)]
mod tests {
    use super::*;

    #[test]
    fn parses_acoustid_lookup_response() {
        let sample = serde_json::json!({
            "status": "ok",
            "results": [{
                "score": 0.96,
                "recordings": [{
                    "id": "550e8400-e29b-41d4-a716-446655440000",
                    "title": "Nocturne",
                    "duration": 241.4,
                    "artists": [{"name": "Jay Chou"}]
                }]
            }]
        });
        let matches = parse_acoustid_results(&sample);
        assert_eq!(matches.len(), 1);
        assert_eq!(
            matches[0].recording_mbid,
            "550e8400-e29b-41d4-a716-446655440000"
        );
        assert_eq!(matches[0].title.as_deref(), Some("Nocturne"));
        assert_eq!(matches[0].artists, vec!["Jay Chou"]);
        assert_eq!(matches[0].duration_secs, Some(241));
    }
}
