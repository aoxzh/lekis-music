//! 外部播放器歌单导入（PL-03）：支持 iTunes / Apple Music XML 与 Spotify CSV / JSON 导出。
//!
//! 所有条目按规范化元数据（标题 + 艺人 + 专辑 + 时长 ±3s）优先精确匹配，
//! 未命中时退化到标题 + 艺人模糊匹配（`strsim::normalized_levenshtein >= 0.80`）；
//! 仍找不到本地曲目的条目可写入占位（PL-05）并在报告中返回精确匹配率。

use crate::db::DbResultExt;
use crate::normalize::norm_key;
use crate::playlists::new_playlist_uid;
use crate::position::key_between;
use crate::Library;
use lekis_types::{now_ms, LekisError, PlaylistId, Result};
use quick_xml::events::Event;
use quick_xml::Reader;
use rusqlite::params;
use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::collections::HashMap;
use strsim::normalized_levenshtein;

/// 外部歌单导入格式。
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ExternalPlaylistFormat {
    /// 自动探测（XML → iTunes；JSON → Spotify JSON；其余 → Spotify CSV）。
    Auto,
    /// Apple Music / iTunes `Library.xml`（plist XML）。
    ItunesXml,
    /// Spotify 官方数据导出 `Playlist1.json` / `YourLibrary.json`。
    SpotifyJson,
    /// Exportify 等工具导出的 Spotify `.csv`。
    SpotifyCsv,
}

/// 解析出的外部歌单条目。
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct ExternalTrackItem {
    /// 曲目标题。
    pub title: String,
    /// 艺人名。
    pub artist: String,
    /// 专辑名（可选）。
    pub album: Option<String>,
    /// 时长（毫秒，可选）。
    pub duration_ms: Option<u64>,
}

/// 解析出的单个外部歌单。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ExternalPlaylist {
    /// 歌单名称。
    pub name: String,
    /// 有序曲目列表。
    pub tracks: Vec<ExternalTrackItem>,
}

/// 单个外部歌单导入结果报告。
#[derive(Debug, Clone, PartialEq)]
pub struct ExternalPlaylistImportReport {
    /// 新建歌单的本机 ID。
    pub playlist_id: PlaylistId,
    /// 歌单名称。
    pub name: String,
    /// 成功匹配到本地库的曲目数。
    pub matched: u32,
    /// 外部歌单总条目数。
    pub total: u32,
    /// 匹配率（`0.0..=1.0`）。
    pub match_rate: f32,
    /// 未匹配到的条目展示名（`艺人 - 标题`）。
    pub missing: Vec<String>,
}

/// 自动或按指定格式解析外部歌单文本。
pub fn parse_external_playlists(
    content: &str,
    format: ExternalPlaylistFormat,
    fallback_name: &str,
) -> Result<Vec<ExternalPlaylist>> {
    let trimmed = content.trim_start_matches('\u{feff}').trim();
    if trimmed.is_empty() {
        return Err(LekisError::invalid("导入文件内容为空"));
    }
    let resolved = match format {
        ExternalPlaylistFormat::Auto => {
            if trimmed.starts_with('<') {
                ExternalPlaylistFormat::ItunesXml
            } else if trimmed.starts_with('{') || trimmed.starts_with('[') {
                ExternalPlaylistFormat::SpotifyJson
            } else {
                ExternalPlaylistFormat::SpotifyCsv
            }
        }
        other => other,
    };
    let playlists = match resolved {
        ExternalPlaylistFormat::ItunesXml => parse_itunes_xml(trimmed)?,
        ExternalPlaylistFormat::SpotifyJson => parse_spotify_json(trimmed, fallback_name)?,
        ExternalPlaylistFormat::SpotifyCsv => parse_spotify_csv(trimmed, fallback_name)?,
        ExternalPlaylistFormat::Auto => unreachable!(),
    };
    if playlists.is_empty() {
        return Err(LekisError::invalid("未能从文件中解析出任何歌单或曲目"));
    }
    Ok(playlists)
}

/// 解析 Apple Music / iTunes 导出的 plist `Library.xml`。
pub fn parse_itunes_xml(content: &str) -> Result<Vec<ExternalPlaylist>> {
    let root = parse_plist_value(content)?;
    let Some(root_dict) = root.as_object() else {
        return Err(LekisError::invalid("iTunes XML 根节点必须是 <dict>"));
    };

    let mut tracks_by_id: HashMap<String, ExternalTrackItem> = HashMap::new();
    if let Some(tracks_obj) = root_dict.get("Tracks").and_then(Value::as_object) {
        for (id_key, val) in tracks_obj {
            let Some(t) = val.as_object() else {
                continue;
            };
            let title = t
                .get("Name")
                .and_then(Value::as_str)
                .unwrap_or("")
                .trim()
                .to_string();
            if title.is_empty() {
                continue;
            }
            let artist = t
                .get("Artist")
                .and_then(Value::as_str)
                .unwrap_or("")
                .trim()
                .to_string();
            let album = t
                .get("Album")
                .and_then(Value::as_str)
                .map(str::trim)
                .filter(|s| !s.is_empty())
                .map(str::to_string);
            let duration_ms = t.get("Total Time").and_then(Value::as_u64);
            let tid = t
                .get("Track ID")
                .and_then(|v| {
                    v.as_u64()
                        .map(|n| n.to_string())
                        .or_else(|| v.as_str().map(str::to_string))
                })
                .unwrap_or_else(|| id_key.clone());
            tracks_by_id.insert(
                tid,
                ExternalTrackItem {
                    title,
                    artist,
                    album,
                    duration_ms,
                },
            );
        }
    }

    let mut out = Vec::new();
    if let Some(playlists) = root_dict.get("Playlists").and_then(Value::as_array) {
        for pl in playlists {
            let Some(pl_obj) = pl.as_object() else {
                continue;
            };
            // 跳过 iTunes 系统主资料库/内置分类列表。
            if pl_obj.get("Master").and_then(Value::as_bool) == Some(true)
                || pl_obj.get("Distinguished Kind").is_some()
            {
                continue;
            }
            let name = pl_obj
                .get("Name")
                .and_then(Value::as_str)
                .unwrap_or("")
                .trim()
                .to_string();
            if name.is_empty() {
                continue;
            }
            let mut items = Vec::new();
            if let Some(arr) = pl_obj.get("Playlist Items").and_then(Value::as_array) {
                for entry in arr {
                    let tid = entry.get("Track ID").and_then(|v| {
                        v.as_u64()
                            .map(|n| n.to_string())
                            .or_else(|| v.as_str().map(str::to_string))
                    });
                    if let Some(tid) = tid {
                        if let Some(track) = tracks_by_id.get(&tid) {
                            items.push(track.clone());
                        }
                    }
                }
            }
            if !items.is_empty() {
                out.push(ExternalPlaylist {
                    name,
                    tracks: items,
                });
            }
        }
    }

    // 若 XML 只有 Tracks 没有单独 Playlists，则打包成一个默认歌单。
    if out.is_empty() && !tracks_by_id.is_empty() {
        let mut items: Vec<ExternalTrackItem> = tracks_by_id.into_values().collect();
        items.sort_by(|a, b| a.title.cmp(&b.title));
        out.push(ExternalPlaylist {
            name: "iTunes Library".to_string(),
            tracks: items,
        });
    }
    Ok(out)
}

/// 轻量 Apple plist XML 解析器（基于 `quick-xml`，零额外依赖）。
fn parse_plist_value(xml: &str) -> Result<Value> {
    let mut reader = Reader::from_str(xml);
    reader.config_mut().trim_text(true);
    enum Frame {
        Dict {
            map: serde_json::Map<String, Value>,
            pending_key: Option<String>,
        },
        Array(Vec<Value>),
    }

    let mut stack: Vec<Frame> = Vec::new();
    let mut root: Option<Value> = None;
    let mut active_tag: Option<String> = None;
    let mut text_buf = String::new();

    let push_val =
        |val: Value, stack: &mut Vec<Frame>, root: &mut Option<Value>| match stack.last_mut() {
            Some(Frame::Dict { map, pending_key }) => {
                if let Some(k) = pending_key.take() {
                    map.insert(k, val);
                }
            }
            Some(Frame::Array(arr)) => arr.push(val),
            None => *root = Some(val),
        };

    loop {
        match reader
            .read_event()
            .map_err(|e| LekisError::invalid(format!("iTunes XML 解析失败：{e}")))?
        {
            Event::Start(e) => {
                let tag = e.local_name().as_ref().to_string();
                match tag.as_str() {
                    "dict" => stack.push(Frame::Dict {
                        map: serde_json::Map::new(),
                        pending_key: None,
                    }),
                    "array" => stack.push(Frame::Array(Vec::new())),
                    "key" | "string" | "integer" | "real" | "date" => {
                        active_tag = Some(tag);
                        text_buf.clear();
                    }
                    _ => {}
                }
            }
            Event::Empty(e) => {
                let name = e.local_name();
                match name.as_ref() {
                    "true" => push_val(Value::Bool(true), &mut stack, &mut root),
                    "false" => push_val(Value::Bool(false), &mut stack, &mut root),
                    "dict" => {
                        push_val(Value::Object(serde_json::Map::new()), &mut stack, &mut root)
                    }
                    "array" => push_val(Value::Array(Vec::new()), &mut stack, &mut root),
                    "string" => push_val(Value::String(String::new()), &mut stack, &mut root),
                    _ => {}
                }
            }
            Event::Text(e) => {
                if active_tag.is_some() {
                    text_buf.push_str(e.as_ref());
                }
            }
            Event::CData(e) => {
                if active_tag.is_some() {
                    text_buf.push_str(e.as_ref());
                }
            }
            Event::GeneralRef(reference) => {
                if active_tag.is_some() {
                    let raw = format!("&{};", reference.as_ref());
                    match quick_xml::escape::unescape(&raw) {
                        Ok(value) => text_buf.push_str(&value),
                        Err(_) => text_buf.push_str(&raw),
                    }
                }
            }
            Event::End(e) => {
                let name = e.local_name();
                match name.as_ref() {
                    "dict" => {
                        if let Some(Frame::Dict { map, .. }) = stack.pop() {
                            push_val(Value::Object(map), &mut stack, &mut root);
                        }
                    }
                    "array" => {
                        if let Some(Frame::Array(arr)) = stack.pop() {
                            push_val(Value::Array(arr), &mut stack, &mut root);
                        }
                    }
                    "key" => {
                        if let Some(Frame::Dict { pending_key, .. }) = stack.last_mut() {
                            *pending_key = Some(text_buf.clone());
                        }
                        active_tag = None;
                        text_buf.clear();
                    }
                    "string" | "date" => {
                        let s = text_buf.clone();
                        active_tag = None;
                        text_buf.clear();
                        push_val(Value::String(s), &mut stack, &mut root);
                    }
                    "integer" => {
                        let parsed = text_buf
                            .trim()
                            .parse::<i64>()
                            .map(Value::from)
                            .unwrap_or_else(|_| Value::String(text_buf.clone()));
                        active_tag = None;
                        text_buf.clear();
                        push_val(parsed, &mut stack, &mut root);
                    }
                    "real" => {
                        let parsed = text_buf
                            .trim()
                            .parse::<f64>()
                            .ok()
                            .and_then(serde_json::Number::from_f64)
                            .map(Value::Number)
                            .unwrap_or_else(|| Value::String(text_buf.clone()));
                        active_tag = None;
                        text_buf.clear();
                        push_val(parsed, &mut stack, &mut root);
                    }
                    _ => {}
                }
            }
            Event::Eof => break,
            _ => {}
        }
    }
    root.ok_or_else(|| LekisError::invalid("iTunes XML 缺少有效根节点"))
}

/// 解析 Spotify 数据导出 JSON（`Playlist1.json`、`YourLibrary.json` 或曲目数组）。
pub fn parse_spotify_json(content: &str, fallback_name: &str) -> Result<Vec<ExternalPlaylist>> {
    let doc: Value = serde_json::from_str(content)
        .map_err(|e| LekisError::invalid(format!("Spotify JSON 解析失败：{e}")))?;
    let mut out = Vec::new();

    // 1. Spotify 官方 `Playlist1.json`: `{ "playlists": [ { "name": "...", "items": [ { "track": { "trackName", "artistName", "albumName" } } ] } ] }`
    if let Some(playlists) = doc.get("playlists").and_then(Value::as_array) {
        for pl in playlists {
            let name = pl
                .get("name")
                .and_then(Value::as_str)
                .unwrap_or(fallback_name)
                .trim()
                .to_string();
            let mut tracks = Vec::new();
            if let Some(items) = pl
                .get("items")
                .or_else(|| pl.get("tracks"))
                .and_then(Value::as_array)
            {
                for item in items {
                    let node = item.get("track").unwrap_or(item);
                    if let Some(t) = spotify_node_to_item(node) {
                        tracks.push(t);
                    }
                }
            }
            if !tracks.is_empty() {
                out.push(ExternalPlaylist {
                    name: if name.is_empty() {
                        fallback_name.to_string()
                    } else {
                        name
                    },
                    tracks,
                });
            }
        }
        return Ok(out);
    }

    // 2. Spotify 官方 `YourLibrary.json`: `{ "tracks": [ { "artist", "album", "track" } ] }`
    if let Some(arr) = doc
        .get("tracks")
        .or_else(|| doc.get("items"))
        .and_then(Value::as_array)
        .or_else(|| doc.as_array())
    {
        let mut tracks = Vec::new();
        for item in arr {
            let node = item.get("track").unwrap_or(item);
            if let Some(t) = spotify_node_to_item(node) {
                tracks.push(t);
            }
        }
        if !tracks.is_empty() {
            out.push(ExternalPlaylist {
                name: fallback_name.to_string(),
                tracks,
            });
        }
    }
    Ok(out)
}

fn spotify_node_to_item(node: &Value) -> Option<ExternalTrackItem> {
    let obj = node.as_object()?;
    let title = obj
        .get("trackName")
        .or_else(|| obj.get("track"))
        .or_else(|| obj.get("name"))
        .or_else(|| obj.get("title"))
        .and_then(Value::as_str)?
        .trim()
        .to_string();
    if title.is_empty() {
        return None;
    }
    let artist = obj
        .get("artistName")
        .or_else(|| obj.get("artist"))
        .and_then(Value::as_str)
        .map(str::trim)
        .unwrap_or("")
        .to_string();
    let album = obj
        .get("albumName")
        .or_else(|| obj.get("album"))
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_string);
    let duration_ms = obj
        .get("duration_ms")
        .or_else(|| obj.get("durationMs"))
        .and_then(Value::as_u64);
    Some(ExternalTrackItem {
        title,
        artist,
        album,
        duration_ms,
    })
}

/// 解析 Exportify / Spotify CSV（支持带引号与内嵌逗号的 RFC 4180 行）。
pub fn parse_spotify_csv(content: &str, fallback_name: &str) -> Result<Vec<ExternalPlaylist>> {
    let mut rows = parse_csv_rows(content);
    if rows.len() < 2 {
        return Err(LekisError::invalid("CSV 缺少表头或曲目行"));
    }
    let header: Vec<String> = rows
        .remove(0)
        .into_iter()
        .map(|h| h.trim().to_ascii_lowercase())
        .collect();
    let col = |exact: &[&str], contains: &[&str]| -> Option<usize> {
        header
            .iter()
            .position(|h| exact.iter().any(|n| h == n))
            .or_else(|| {
                header
                    .iter()
                    .position(|h| contains.iter().any(|n| h.contains(n)))
            })
    };
    let title_col = col(
        &["track name", "song name", "song", "title", "name"],
        &["track name", "song name", "track title", "title"],
    )
    .ok_or_else(|| LekisError::invalid("CSV 缺少曲名列（Track Name / Title）"))?;
    let artist_col = col(
        &["artist name(s)", "artist name", "artist", "artists"],
        &["artist name", "artist"],
    );
    let album_col = col(&["album name", "album"], &["album name", "album"]);
    let duration_col = col(
        &["duration (ms)", "duration_ms", "duration"],
        &["duration (ms)", "duration_ms", "duration"],
    );

    let mut tracks = Vec::new();
    for row in rows {
        let title = row
            .get(title_col)
            .map(|s| s.trim())
            .unwrap_or("")
            .to_string();
        if title.is_empty() {
            continue;
        }
        let artist = artist_col
            .and_then(|i| row.get(i))
            .map(|s| s.trim().replace(';', " / "))
            .unwrap_or_default();
        let album = album_col
            .and_then(|i| row.get(i))
            .map(|s| s.trim())
            .filter(|s| !s.is_empty())
            .map(str::to_string);
        let duration_ms = duration_col
            .and_then(|i| row.get(i))
            .and_then(|s| s.trim().parse::<u64>().ok());
        tracks.push(ExternalTrackItem {
            title,
            artist,
            album,
            duration_ms,
        });
    }
    if tracks.is_empty() {
        return Err(LekisError::invalid("CSV 中没有有效曲目行"));
    }
    Ok(vec![ExternalPlaylist {
        name: fallback_name.to_string(),
        tracks,
    }])
}

fn parse_csv_rows(content: &str) -> Vec<Vec<String>> {
    let mut rows = Vec::new();
    let mut row = Vec::new();
    let mut field = String::new();
    let mut in_quotes = false;
    let mut chars = content.chars().peekable();
    while let Some(c) = chars.next() {
        if in_quotes {
            if c == '"' {
                if chars.peek() == Some(&'"') {
                    chars.next();
                    field.push('"');
                } else {
                    in_quotes = false;
                }
            } else {
                field.push(c);
            }
        } else {
            match c {
                '"' => in_quotes = true,
                ',' => {
                    row.push(std::mem::take(&mut field));
                }
                '\r' => {
                    if chars.peek() == Some(&'\n') {
                        chars.next();
                    }
                    row.push(std::mem::take(&mut field));
                    if row.iter().any(|s| !s.trim().is_empty()) {
                        rows.push(std::mem::take(&mut row));
                    } else {
                        row.clear();
                    }
                }
                '\n' => {
                    row.push(std::mem::take(&mut field));
                    if row.iter().any(|s| !s.trim().is_empty()) {
                        rows.push(std::mem::take(&mut row));
                    } else {
                        row.clear();
                    }
                }
                _ => field.push(c),
            }
        }
    }
    if !field.is_empty() || !row.is_empty() {
        row.push(field);
        if row.iter().any(|s| !s.trim().is_empty()) {
            rows.push(row);
        }
    }
    rows
}

struct LocalCandidate {
    uid: String,
    title_norm: String,
    artist_norm: String,
    album_norm: String,
    duration_ms: u64,
}

impl Library {
    /// 导入 iTunes XML / Spotify CSV / Spotify JSON 歌单并按元数据匹配到本地资料库（PL-03）。
    pub async fn import_external_playlists(
        &self,
        content: &str,
        format: ExternalPlaylistFormat,
        fallback_name: &str,
    ) -> Result<Vec<ExternalPlaylistImportReport>> {
        let fallback = if fallback_name.trim().is_empty() {
            "Imported Playlist"
        } else {
            fallback_name.trim()
        };
        let playlists = parse_external_playlists(content, format, fallback)?;
        self.write(move |conn| {
            let tx = conn.transaction().db()?;
            // 一次性拉取本地库曲目元数据建索引，支持百万级以内快速匹配。
            let candidates: Vec<LocalCandidate> = {
                let mut stmt = tx
                    .prepare(
                        "SELECT t.uid, t.title, t.artist_line, COALESCE(a.title, ''), t.duration_ms
                         FROM track t LEFT JOIN album a ON a.id = t.album_id",
                    )
                    .db()?;
                let rows = stmt
                    .query_map([], |r| {
                        Ok(LocalCandidate {
                            uid: r.get(0)?,
                            title_norm: norm_key(&r.get::<_, String>(1)?),
                            artist_norm: norm_key(&r.get::<_, String>(2)?),
                            album_norm: norm_key(&r.get::<_, String>(3)?),
                            duration_ms: r.get::<_, i64>(4)?.max(0) as u64,
                        })
                    })
                    .db()?;
                rows.collect::<rusqlite::Result<Vec<_>>>().db()?
            };
            let mut by_title: HashMap<&str, Vec<usize>> = HashMap::new();
            for (idx, c) in candidates.iter().enumerate() {
                by_title.entry(c.title_norm.as_str()).or_default().push(idx);
            }

            let now = now_ms();
            let mut reports = Vec::with_capacity(playlists.len());
            for pl in playlists {
                let uid = new_playlist_uid();
                tx.execute(
                    "INSERT INTO playlist (uid, name, kind, created_at, updated_at)
                     VALUES (?1, ?2, 'static', ?3, ?3)",
                    params![uid, pl.name, now],
                )
                .db()?;
                let playlist_id = PlaylistId(tx.last_insert_rowid());

                let mut last_key: Option<String> = None;
                let mut matched = 0u32;
                let mut missing = Vec::new();
                let total = pl.tracks.len() as u32;

                for item in &pl.tracks {
                    if let Some(found_uid) = match_external_track(item, &candidates, &by_title) {
                        let key = key_between(last_key.as_deref(), None);
                        tx.execute(
                            "INSERT INTO playlist_item (playlist_id, position_key, track_uid, added_at)
                             VALUES (?1, ?2, ?3, ?4)",
                            params![playlist_id.0, &key, found_uid, now],
                        )
                        .db()?;
                        last_key = Some(key);
                        matched += 1;
                    } else {
                        let label = if item.artist.is_empty() {
                            item.title.clone()
                        } else {
                            format!("{} - {}", item.artist, item.title)
                        };
                        missing.push(label);
                    }
                }

                let match_rate = if total == 0 {
                    0.0
                } else {
                    matched as f32 / total as f32
                };
                reports.push(ExternalPlaylistImportReport {
                    playlist_id,
                    name: pl.name,
                    matched,
                    total,
                    match_rate,
                    missing,
                });
            }
            tx.commit().db()?;
            Ok(reports)
        })
        .await
    }
}

fn match_external_track<'a>(
    item: &ExternalTrackItem,
    candidates: &'a [LocalCandidate],
    by_title: &HashMap<&str, Vec<usize>>,
) -> Option<&'a str> {
    let t_norm = norm_key(&item.title);
    let a_norm = norm_key(&item.artist);
    let al_norm = item.album.as_deref().map(norm_key).unwrap_or_default();
    if t_norm.is_empty() {
        return None;
    }

    // 1. 精确标题桶匹配（优先艺人/专辑/时长一致）。
    if let Some(indices) = by_title.get(t_norm.as_str()) {
        let mut best: Option<(f64, usize)> = None;
        for &idx in indices {
            let c = &candidates[idx];
            let mut score = 0.60;
            if !a_norm.is_empty() {
                if c.artist_norm == a_norm
                    || c.artist_norm.contains(&a_norm)
                    || a_norm.contains(&c.artist_norm)
                {
                    score += 0.25;
                } else {
                    score += 0.25 * normalized_levenshtein(&a_norm, &c.artist_norm);
                }
            }
            if !al_norm.is_empty() && !c.album_norm.is_empty() && c.album_norm == al_norm {
                score += 0.08;
            }
            if let Some(dur) = item.duration_ms {
                if c.duration_ms > 0 && c.duration_ms.abs_diff(dur) <= 3_000 {
                    score += 0.07;
                }
            }
            if best.is_none_or(|(s, _)| score > s) {
                best = Some((score, idx));
            }
        }
        if let Some((score, idx)) = best {
            if score >= 0.72 || (a_norm.is_empty() && indices.len() == 1) {
                return Some(candidates[idx].uid.as_str());
            }
        }
    }

    // 2. 模糊回退（处理括号后缀/重制版/微弱拼写差异）。
    let mut best: Option<(f64, usize)> = None;
    for (idx, c) in candidates.iter().enumerate() {
        let title_sim = normalized_levenshtein(&t_norm, &c.title_norm);
        if title_sim < 0.78 {
            continue;
        }
        let artist_sim = if a_norm.is_empty() {
            0.5
        } else if c.artist_norm.contains(&a_norm) || a_norm.contains(&c.artist_norm) {
            1.0
        } else {
            normalized_levenshtein(&a_norm, &c.artist_norm)
        };
        let combined = title_sim * 0.65 + artist_sim * 0.35;
        if combined >= 0.80 && best.is_none_or(|(s, _)| combined > s) {
            best = Some((combined, idx));
        }
    }
    best.map(|(_, idx)| candidates[idx].uid.as_str())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::db::test_util::temp_library;
    use crate::scanned::{ScannedFile, ScannedTags};
    use lekis_types::{SourceConfig, SourceKind};
    use std::collections::BTreeMap;

    #[tokio::test]
    async fn imports_itunes_xml_and_spotify_csv_with_match_rate() -> Result<()> {
        let lib = temp_library("ext-pl-import")?;
        let src = lib
            .add_source(SourceConfig {
                id: None,
                kind: SourceKind::Local,
                name: "local".into(),
                addresses: vec![],
                root_path: "/music".into(),
                credential_ref: None,
                options: BTreeMap::new(),
                enabled: true,
            })
            .await?;
        lib.upsert_scanned(vec![ScannedFile {
            source_id: src,
            path: "a.flac".into(),
            size: 10,
            mtime_ms: 1,
            tags: ScannedTags {
                title: "Bohemian Rhapsody".into(),
                artists: vec!["Queen".into()],
                album: Some("A Night at the Opera".into()),
                duration_ms: 354_000,
                ..Default::default()
            },
        }])
        .await?;

        let xml = r#"<?xml version="1.0" encoding="UTF-8"?>
        <plist version="1.0"><dict>
          <key>Tracks</key><dict>
            <key>101</key><dict>
              <key>Track ID</key><integer>101</integer>
              <key>Name</key><string>Bohemian Rhapsody</string>
              <key>Artist</key><string>Queen</string>
              <key>Total Time</key><integer>354000</integer>
            </dict>
            <key>102</key><dict>
              <key>Track ID</key><integer>102</integer>
              <key>Name</key><string>Missing Song</string>
              <key>Artist</key><string>Nobody</string>
            </dict>
          </dict>
          <key>Playlists</key><array>
            <dict>
              <key>Name</key><string>Classics</string>
              <key>Playlist Items</key><array>
                <dict><key>Track ID</key><integer>101</integer></dict>
                <dict><key>Track ID</key><integer>102</integer></dict>
              </array>
            </dict>
          </array>
        </dict></plist>"#;
        let reports = lib
            .import_external_playlists(xml, ExternalPlaylistFormat::Auto, "fallback")
            .await?;
        assert_eq!(reports.len(), 1);
        assert_eq!(reports[0].name, "Classics");
        assert_eq!(reports[0].matched, 1);
        assert_eq!(reports[0].total, 2);
        assert_eq!(reports[0].missing, vec!["Nobody - Missing Song"]);

        let csv = "Track Name,Artist Name(s),Album Name,Duration (ms)\n\"Bohemian Rhapsody\",\"Queen\",\"A Night at the Opera\",354000\n";
        let csv_reports = lib
            .import_external_playlists(csv, ExternalPlaylistFormat::Auto, "Spotify Mix")
            .await?;
        assert_eq!(csv_reports[0].matched, 1);
        assert_eq!(csv_reports[0].total, 1);

        // 表头中 `Playlist Name` / `Artist Name(s)` 出现在 `Track Name` 之前时，绝不能误匹配裸 `"name"` 子串。
        let reordered_csv = "Playlist Name,Artist Name(s),Track Name,Album Name\n\"My List\",\"Queen\",\"Bohemian Rhapsody\",\"A Night at the Opera\"\n";
        let parsed = parse_spotify_csv(reordered_csv, "Fallback")?;
        assert_eq!(parsed[0].tracks[0].title, "Bohemian Rhapsody");
        assert_eq!(parsed[0].tracks[0].artist, "Queen");
        Ok(())
    }
}
