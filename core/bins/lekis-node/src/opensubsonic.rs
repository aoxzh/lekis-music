//! OpenSubsonic API（NOD-03）。规范：<https://opensubsonic.netlify.app/>
//!
//! 目标：现有的 Subsonic / OpenSubsonic 客户端（Symfonium、Feishin、Supersonic、play:Sub……）
//! 把 `http://<nas>:4533/rest` 填进服务器地址就能直接用。
//!
//! # 约定
//!
//! - 每个接口同时注册 `/xxx` 和 `/xxx.view` 两种路径（老客户端会带 `.view` 后缀）。
//! - 所有响应都是 `{"subsonic-response": {...}}` 外壳（见 [`envelope`]）。
//! - **错误也返回 HTTP 200**，用外壳里的 `status: "failed"` + `error.code` 表达，
//!   这是 Subsonic 协议的要求（客户端只看响应体，不看状态码）。
//!   唯二例外见下面「图片 / 音频流」。
//! - id 一律用本机自增 id 的十进制字符串（`TrackId(pub i64)` 的 `.0`），稳定、无需编码。
//! - 查询参数用 [`Params`] 宽容解析：未知参数（`c`、`v`、`f`、`callback`……）全部忽略，
//!   重复键保留（`star?id=1&id=2`），坏数字退化成默认值而不是报错。
//!
//! # 实现说明
//!
//! - `stream` / `download`：通过 `LekisCore::stat_track_stream` + `read_track_range` 流式输出，
//!   支持 HTTP `Range` / `206 Partial Content` / `416`；`stream` 还支持可选 `maxBitRate` /
//!   `format` 参数通过本机 `ffmpeg` 实时转码（未安装 `ffmpeg` 时自动平滑回退到直出原流）。
//! - `getCoverArt`：支持曲目（`t<id>` 或裸数字）、专辑（`a<id>`）与艺人（`ar<id>`）封面；
//!   图片为缓存目录里的 WebP 缩略图，不存在时返回**真正的 HTTP 404**（避免客户端把
//!   200 + JSON 当成坏图反复重试）。
//! - `getPlaylists` / `getPlaylist`：已接 `LekisCore::list_playlists` / `get_playlist` /
//!   `playlist_items`。条目里 `track` 为 `None` 的占位条会被跳过（Subsonic 没有占位概念）。
//! - `scrobble`：`submission=true`（或省略）时用 `LekisCore::record_play` 落库，
//!   `submission=false`（正在播放）只校验曲目存在，不写播放历史。
//! - `star` / `unstar` / `getStarred2`：曲目走 `LekisCore::set_loved` / `loved_tracks`，
//!   专辑与艺人收藏持久化在资料库 `kv` 表中。
//! - `getAlbumList2`：完整支持 `newest` / `recent` / `frequent` / `alphabeticalByName` /
//!   `alphabeticalByArtist` / `random`（SQL `ORDER BY RANDOM()`）/ `starred` /
//!   `highest`（按评分聚合）/ `byYear` / `byGenre`。
//! - `getRandomSongs`：走 SQL `ORDER BY RANDOM()`（支持可选 `genre` / `fromYear` / `toYear`）。
//! - `getIndexes`：返回真实的资料库最后修改毫秒时间戳（`lastModified`）。
//! - `getArtistInfo2`：基于本地资料库生成艺人简介、封面地址与同流派相似艺人列表。
//! - `startScan`/`getScanStatus` 的进度来自 [`crate::scan::ScanTracker`]（事件监听）。
//! - 所有 `/rest/*` 接口同时支持 `GET` 与 `POST`（`application/x-www-form-urlencoded` 表单）。

use crate::datetime::{iso8601_ms, now_ms};
use crate::params::Params;
use crate::scan;
use crate::AppState;
use axum::body::Body;
use axum::extract::{RawQuery, State};
use axum::http::{header, HeaderMap, HeaderValue, StatusCode};
use axum::response::{IntoResponse, Response};
use axum::routing::get;
use axum::{Json, Router};
use lekis_types::{
    Album, Artist, Codec, ErrorCode, LekisError, Result, Track, TrackRow, TrackSort,
};
use rusqlite::{Connection, OpenFlags};
use serde_json::{json, Value};
use std::collections::{BTreeMap, HashMap, HashSet};
use std::path::{Path, PathBuf};
use std::process::Stdio;
use std::sync::OnceLock;
use tokio::io::{AsyncReadExt, AsyncWriteExt};
use tokio::sync::{OwnedSemaphorePermit, Semaphore};
use tokio::task::JoinHandle;

/// 专辑收藏在 `kv` 表中的键（JSON 对象：`{ "<album_id>": <starred_unix_ms> }`）。
const STARRED_ALBUMS_KEY: &str = "node.subsonic.starred.albums";

/// 艺人收藏在 `kv` 表中的键（JSON 对象：`{ "<artist_id>": <starred_unix_ms> }`）。
const STARRED_ARTISTS_KEY: &str = "node.subsonic.starred.artists";

/// 自定义艺人简介在 `kv` 表中的键前缀（后接艺人数字 ID）。
const ARTIST_BIO_PREFIX: &str = "node.artist.bio.";

/// 可选覆盖 `ffmpeg` 可执行路径的环境变量。
const FFMPEG_PATH_ENV: &str = "LEKIS_FFMPEG_PATH";

/// 我们实现的 Subsonic API 版本。
const API_VERSION: &str = "1.16.1";

/// 排序时忽略的前缀冠词（Subsonic 的 `ignoredArticles`）。
const IGNORED_ARTICLES: &str = "The El La Los Las Le Les";

/// 单页最大条数。`lekis-library` 的浏览接口要求 1..=500，超了会 `invalid_argument`。
const MAX_PAGE: u32 = 500;

/// 封面缓存的最大边长档位。`lekis-core` 的补全管线按长边 1024 落盘，
/// 元数据里没写宽度时用它兜底（`cache_relative_path` 自己会夹到 96..=4096）。
const MAX_ARTWORK_PX: u32 = 1024;

// ---------------------------------------------------------------------------
// 响应外壳
// ---------------------------------------------------------------------------

/// 组装 `{"subsonic-response": {status: "ok", ...payload}}`。
fn envelope(payload: Value) -> Value {
    let mut body = json!({
        "status": "ok",
        "version": API_VERSION,
        "type": "lekis",
        "serverVersion": env!("CARGO_PKG_VERSION"),
        "openSubsonic": true,
    });
    if let (Some(obj), Some(payload)) = (body.as_object_mut(), payload.as_object()) {
        obj.extend(payload.clone());
    }
    json!({ "subsonic-response": body })
}

/// 组装失败外壳（Subsonic 的错误永远是 HTTP 200 + `status: "failed"`）。
fn failed_body(code: u32, message: &str) -> Value {
    json!({
        "subsonic-response": {
            "status": "failed",
            "version": API_VERSION,
            "type": "lekis",
            "serverVersion": env!("CARGO_PKG_VERSION"),
            "openSubsonic": true,
            "error": { "code": code, "message": message },
        }
    })
}

/// 成功响应（handler 里直接 `Ok(ok(json!({...})))`）。
fn ok(payload: Value) -> Json<Value> {
    Json(envelope(payload))
}

/// 把核心错误映射成 Subsonic 错误码。
///
/// 见 <https://opensubsonic.netlify.app/docs/errorcodes/>：
/// 0 通用、10 缺参数/参数错、20 客户端版本太老、30 服务器版本太老、
/// 40 认证失败、50 无权限、60 不支持该接口、70 资源不存在。
fn subsonic_code(code: ErrorCode) -> u32 {
    match code {
        ErrorCode::InvalidArgument => 10,
        ErrorCode::Auth => 40,
        ErrorCode::PermissionDenied => 50,
        ErrorCode::NotFound => 70,
        ErrorCode::NotImplemented | ErrorCode::Unsupported => 60,
        _ => 0,
    }
}

/// 核心错误 → HTTP 200 + `status: "failed"`。
///
/// `crate::auth::subsonic_auth` 也用它（认证失败要按 Subsonic 的错误格式回）。
pub(crate) fn error_response(error: &LekisError) -> Response {
    (
        StatusCode::OK,
        Json(failed_body(subsonic_code(error.code), &error.message)),
    )
        .into_response()
}

/// `?` 友好的错误包装：`Result<_, SubsonicError>` 的 handler 直接 `?` 核心错误。
pub(crate) struct SubsonicError(LekisError);

impl From<LekisError> for SubsonicError {
    fn from(error: LekisError) -> Self {
        Self(error)
    }
}

impl IntoResponse for SubsonicError {
    fn into_response(self) -> Response {
        error_response(&self.0)
    }
}

/// 指定 HTTP 状态码 + Subsonic 错误码的响应。
///
/// 只给 `/rest` 里那两个「必须用真状态码」的接口用（`stream` / `getCoverArt`），
/// 其余接口的错误一律走 [`error_response`]（HTTP 200）。
fn failed_response(status: StatusCode, code: u32, message: &str) -> Response {
    (status, Json(failed_body(code, message))).into_response()
}

// ---------------------------------------------------------------------------
// 参数与分页
// ---------------------------------------------------------------------------

/// 取一个必需的 id 参数（十进制 i64）。
fn required_id(params: &Params, key: &str) -> Result<i64> {
    let raw = params.require(key)?;
    raw.trim().parse::<i64>().map_err(|_| {
        LekisError::invalid(format!(
            "parameter {key}: expected a numeric id, got {raw:?}"
        ))
    })
}

/// Subsonic 的分页参数（`size` / `offset`）。
#[derive(Debug, Clone, Copy)]
struct Paging {
    offset: u32,
    size: u32,
}

impl Paging {
    /// 读 `size`（默认 `default_size`）+ `offset`，并把 size 夹到 1..=`MAX_PAGE`。
    ///
    /// 夹取是必须的：客户端会传 `size=0` 或 `size=-1`，而 `lekis-library` 对 0 / >500
    /// 会直接 `invalid_argument`。
    fn new(params: &Params, default_size: u32) -> Self {
        let requested = params.u32_or("size", default_size);
        let size = if requested == 0 {
            default_size
        } else {
            requested
        };
        Self {
            offset: params.u32_or("offset", 0),
            size: size.clamp(1, MAX_PAGE),
        }
    }
}

// ---------------------------------------------------------------------------
// JSON 构造
// ---------------------------------------------------------------------------

/// 毫秒 → 秒（Subsonic 的 `duration` 是整数秒）。
fn seconds(ms: u64) -> u64 {
    ms / 1000
}

/// 只在 `value` 是 `Some` 时写入字段（Subsonic 客户端对 `null` 比缺字段更敏感）。
fn set_opt(obj: &mut Value, key: &str, value: Option<Value>) {
    if let Some(value) = value {
        obj[key] = value;
    }
}

/// 编码格式 → 文件后缀。
fn codec_suffix(codec: &Codec) -> &str {
    match codec {
        Codec::Mp3 => "mp3",
        Codec::Aac => "m4a",
        Codec::Alac => "m4a",
        Codec::Flac => "flac",
        Codec::Wav => "wav",
        Codec::Aiff => "aiff",
        Codec::Vorbis => "ogg",
        Codec::Opus => "opus",
        Codec::Ape => "ape",
        Codec::WavPack => "wv",
        Codec::Tta => "tta",
        Codec::Dsd => "dsf",
        Codec::Other(other) => other.as_str(),
    }
}

/// 编码格式 → MIME。
fn codec_content_type(codec: &Codec) -> &str {
    match codec {
        Codec::Mp3 => "audio/mpeg",
        Codec::Aac | Codec::Alac => "audio/mp4",
        Codec::Flac => "audio/flac",
        Codec::Wav => "audio/wav",
        Codec::Aiff => "audio/aiff",
        Codec::Vorbis => "audio/ogg",
        Codec::Opus => "audio/opus",
        Codec::Ape => "audio/x-ape",
        Codec::WavPack => "audio/x-wavpack",
        Codec::Tta => "audio/x-tta",
        Codec::Dsd => "audio/x-dsf",
        Codec::Other(_) => "application/octet-stream",
    }
}

/// 曲目的封面 id：`t<曲目 id>`。
///
/// Subsonic 的 id 是不透明字符串，客户端只会原样传回 `getCoverArt`，所以加个单字母
/// 前缀就能区分命名空间 —— 曲目和专辑各自自增，光靠数字会重号（`t1` 是第 1 首歌，
/// `a1` 是第 1 张专辑）。
fn cover_art_track(id: lekis_types::TrackId) -> String {
    format!("t{}", id.0)
}

/// 专辑的封面 id：`a<专辑 id>`。
fn cover_art_album(id: lekis_types::AlbumId) -> String {
    format!("a{}", id.0)
}

/// 艺人的封面 id：`ar<艺人 id>`。
fn cover_art_artist(id: lekis_types::ArtistId) -> String {
    format!("ar{}", id.0)
}

/// 歌单/直指封面行 id：`aw<artwork id>`（避免与裸数字曲目 ID 冲突）。
fn cover_art_artwork(id: lekis_types::ArtworkId) -> String {
    format!("aw{}", id.0)
}

/// `getCoverArt` 里解的 id 指向哪种实体。
#[derive(Debug, Clone, Copy)]
enum CoverArtRef {
    /// 曲目（`t12`，或没有前缀的裸数字，兼容手填的客户端）。
    Track(lekis_types::TrackId),
    /// 专辑（`a3`）。
    Album(lekis_types::AlbumId),
    /// 艺人（`ar5`）。
    Artist(lekis_types::ArtistId),
    /// 封面行（`aw7`，供歌单封面使用）。
    Artwork(lekis_types::ArtworkId),
    /// 歌单（`pl9`）。
    Playlist(lekis_types::PlaylistId),
}

/// 解析 `getCoverArt?id=`。
fn parse_cover_art_id(raw: &str) -> Result<CoverArtRef> {
    let raw = raw.trim();
    let invalid = || {
        LekisError::invalid(format!(
            "parameter id: expected a cover art id like t12 / a3 / ar5 / aw7 / pl9, got {raw:?}"
        ))
    };
    if let Some(rest) = raw.strip_prefix("ar") {
        let id = rest.parse::<i64>().map_err(|_| invalid())?;
        return Ok(CoverArtRef::Artist(lekis_types::ArtistId(id)));
    }
    if let Some(rest) = raw.strip_prefix("aw") {
        let id = rest.parse::<i64>().map_err(|_| invalid())?;
        return Ok(CoverArtRef::Artwork(lekis_types::ArtworkId(id)));
    }
    if let Some(rest) = raw.strip_prefix("pl") {
        let id = rest.parse::<i64>().map_err(|_| invalid())?;
        return Ok(CoverArtRef::Playlist(lekis_types::PlaylistId(id)));
    }
    if let Some(rest) = raw.strip_prefix('a') {
        let id = rest.parse::<i64>().map_err(|_| invalid())?;
        return Ok(CoverArtRef::Album(lekis_types::AlbumId(id)));
    }
    let digits = raw.strip_prefix('t').unwrap_or(raw);
    let id = digits.parse::<i64>().map_err(|_| invalid())?;
    Ok(CoverArtRef::Track(lekis_types::TrackId(id)))
}

// ---------------------------------------------------------------------------
// 只读 SQLite 查询辅助与实体收藏持久化
// ---------------------------------------------------------------------------

/// 打开只读 SQLite 连接，供 `ORDER BY RANDOM()`、评分排行、资料库修改时间与相似艺人查询复用。
fn open_readonly_db(path: &Path) -> std::result::Result<Connection, rusqlite::Error> {
    let conn = Connection::open_with_flags(
        path,
        OpenFlags::SQLITE_OPEN_READ_ONLY | OpenFlags::SQLITE_OPEN_NO_MUTEX,
    )?;
    conn.execute_batch("PRAGMA busy_timeout = 5000; PRAGMA query_only = ON;")?;
    Ok(conn)
}

/// 查询资料库最后修改时间（Unix 毫秒）；空库返回 0。
pub(crate) async fn library_last_modified_ms(db_path: &Path) -> i64 {
    let path = db_path.to_path_buf();
    tokio::task::spawn_blocking(move || -> i64 {
        let Ok(conn) = open_readonly_db(&path) else {
            return 0;
        };
        conn.query_row(
            "SELECT COALESCE(MAX(ts), 0) FROM (
                SELECT MAX(updated_at) AS ts FROM track
                UNION ALL
                SELECT MAX(created_at) AS ts FROM album
                UNION ALL
                SELECT MAX(last_scan_at) AS ts FROM source
                UNION ALL
                SELECT MAX(updated_at) AS ts FROM playlist WHERE deleted = 0
            )",
            [],
            |r| r.get::<_, i64>(0),
        )
        .unwrap_or(0)
        .max(0)
    })
    .await
    .unwrap_or(0)
}

/// 使用 SQL `ORDER BY RANDOM()` 抽取随机曲目 ID（支持可选流派与年份范围过滤）。
async fn random_track_ids(
    db_path: PathBuf,
    limit: u32,
    genre: Option<String>,
    from_year: Option<i32>,
    to_year: Option<i32>,
) -> Result<Vec<i64>> {
    tokio::task::spawn_blocking(move || -> Result<Vec<i64>> {
        let conn = open_readonly_db(&db_path)
            .map_err(|e| LekisError::new(ErrorCode::Database, e.to_string()))?;
        let mut sql = String::from("SELECT DISTINCT t.id FROM track t");
        let mut params: Vec<rusqlite::types::Value> = Vec::new();
        if let Some(g) = genre {
            sql.push_str(
                " JOIN track_genre tg ON tg.track_id = t.id \
                 JOIN genre g ON g.id = tg.genre_id",
            );
            sql.push_str(" WHERE LOWER(g.name) = LOWER(?)");
            params.push(rusqlite::types::Value::Text(g));
        } else {
            sql.push_str(" WHERE 1=1");
        }
        if let Some(y) = from_year {
            sql.push_str(" AND t.year IS NOT NULL AND t.year >= ?");
            params.push(rusqlite::types::Value::Integer(i64::from(y)));
        }
        if let Some(y) = to_year {
            sql.push_str(" AND t.year IS NOT NULL AND t.year <= ?");
            params.push(rusqlite::types::Value::Integer(i64::from(y)));
        }
        sql.push_str(" ORDER BY RANDOM() LIMIT ?");
        params.push(rusqlite::types::Value::Integer(i64::from(limit)));

        let mut stmt = conn
            .prepare(&sql)
            .map_err(|e| LekisError::new(ErrorCode::Database, e.to_string()))?;
        let rows = stmt
            .query_map(rusqlite::params_from_iter(params), |r| r.get::<_, i64>(0))
            .map_err(|e| LekisError::new(ErrorCode::Database, e.to_string()))?;
        let mut ids = Vec::new();
        for row in rows {
            ids.push(row.map_err(|e| LekisError::new(ErrorCode::Database, e.to_string()))?);
        }
        Ok(ids)
    })
    .await
    .map_err(|e| LekisError::internal(format!("random_track_ids task failed: {e}")))?
}

/// 使用 SQL `ORDER BY RANDOM()` 抽取随机专辑 ID。
async fn random_album_ids(db_path: PathBuf, limit: u32) -> Result<Vec<i64>> {
    tokio::task::spawn_blocking(move || -> Result<Vec<i64>> {
        let conn = open_readonly_db(&db_path)
            .map_err(|e| LekisError::new(ErrorCode::Database, e.to_string()))?;
        let mut stmt = conn
            .prepare("SELECT id FROM album ORDER BY RANDOM() LIMIT ?1")
            .map_err(|e| LekisError::new(ErrorCode::Database, e.to_string()))?;
        let rows = stmt
            .query_map([i64::from(limit)], |r| r.get::<_, i64>(0))
            .map_err(|e| LekisError::new(ErrorCode::Database, e.to_string()))?;
        let mut ids = Vec::new();
        for row in rows {
            ids.push(row.map_err(|e| LekisError::new(ErrorCode::Database, e.to_string()))?);
        }
        Ok(ids)
    })
    .await
    .map_err(|e| LekisError::internal(format!("random_album_ids task failed: {e}")))?
}

/// 按曲目平均评分降序查询最高评分专辑 ID。
async fn highest_rated_album_ids(db_path: PathBuf, offset: u32, limit: u32) -> Result<Vec<i64>> {
    tokio::task::spawn_blocking(move || -> Result<Vec<i64>> {
        let conn = open_readonly_db(&db_path)
            .map_err(|e| LekisError::new(ErrorCode::Database, e.to_string()))?;
        let mut stmt = conn
            .prepare(
                "SELECT t.album_id
                 FROM track t
                 JOIN user_state u ON u.track_uid = t.uid
                 WHERE t.album_id IS NOT NULL AND u.rating IS NOT NULL AND u.rating > 0
                 GROUP BY t.album_id
                 ORDER BY AVG(u.rating) DESC, MAX(u.rating) DESC, COUNT(*) DESC, t.album_id ASC
                 LIMIT ?1 OFFSET ?2",
            )
            .map_err(|e| LekisError::new(ErrorCode::Database, e.to_string()))?;
        let rows = stmt
            .query_map([i64::from(limit), i64::from(offset)], |r| {
                r.get::<_, i64>(0)
            })
            .map_err(|e| LekisError::new(ErrorCode::Database, e.to_string()))?;
        let mut ids = Vec::new();
        for row in rows {
            ids.push(row.map_err(|e| LekisError::new(ErrorCode::Database, e.to_string()))?);
        }
        Ok(ids)
    })
    .await
    .map_err(|e| LekisError::internal(format!("highest_rated_album_ids task failed: {e}")))?
}

/// 查询与指定艺人共享流派的本地相似艺人 ID（按共享曲目数降序）。
async fn similar_artist_ids(db_path: PathBuf, artist_id: i64, limit: u32) -> Vec<i64> {
    tokio::task::spawn_blocking(move || -> Vec<i64> {
        let Ok(conn) = open_readonly_db(&db_path) else {
            return Vec::new();
        };
        let Ok(mut stmt) = conn.prepare(
            "SELECT ta2.artist_id
             FROM track_artist ta1
             JOIN track_genre tg1 ON tg1.track_id = ta1.track_id
             JOIN track_genre tg2 ON tg2.genre_id = tg1.genre_id
             JOIN track_artist ta2 ON ta2.track_id = tg2.track_id
             WHERE ta1.artist_id = ?1 AND ta2.artist_id != ?1
             GROUP BY ta2.artist_id
             ORDER BY COUNT(DISTINCT tg1.genre_id) DESC, COUNT(*) DESC, ta2.artist_id ASC
             LIMIT ?2",
        ) else {
            return Vec::new();
        };
        let Ok(rows) = stmt.query_map([artist_id, i64::from(limit)], |r| r.get::<_, i64>(0)) else {
            return Vec::new();
        };
        rows.flatten().collect()
    })
    .await
    .unwrap_or_default()
}

/// 读取某位艺人在本地资料库中的年份跨度与主要流派（供 `getArtistInfo2` 本地简介合成）。
async fn artist_local_profile(
    db_path: PathBuf,
    artist_id: i64,
) -> (Option<i32>, Option<i32>, Vec<String>) {
    tokio::task::spawn_blocking(move || -> (Option<i32>, Option<i32>, Vec<String>) {
        let Ok(conn) = open_readonly_db(&db_path) else {
            return (None, None, Vec::new());
        };
        let (min_year, max_year) = conn
            .query_row(
                "SELECT MIN(t.year), MAX(t.year)
                 FROM track t
                 JOIN track_artist ta ON ta.track_id = t.id
                 WHERE ta.artist_id = ?1 AND t.year IS NOT NULL AND t.year > 0",
                [artist_id],
                |r| Ok((r.get::<_, Option<i32>>(0)?, r.get::<_, Option<i32>>(1)?)),
            )
            .unwrap_or((None, None));
        let mut genres = Vec::new();
        if let Ok(mut stmt) = conn.prepare(
            "SELECT g.name
             FROM track_artist ta
             JOIN track_genre tg ON tg.track_id = ta.track_id
             JOIN genre g ON g.id = tg.genre_id
             WHERE ta.artist_id = ?1
             GROUP BY g.id, g.name
             ORDER BY COUNT(*) DESC, g.name ASC
             LIMIT 5",
        ) {
            if let Ok(rows) = stmt.query_map([artist_id], |r| r.get::<_, String>(0)) {
                genres.extend(rows.flatten());
            }
        }
        (min_year, max_year, genres)
    })
    .await
    .unwrap_or((None, None, Vec::new()))
}

/// 批量读取哪些艺人拥有可解析的本地封面（自身 `artwork_id` 或其专辑拥有封面）。
async fn artist_cover_flags(db_path: PathBuf) -> HashSet<i64> {
    tokio::task::spawn_blocking(move || -> HashSet<i64> {
        let Ok(conn) = open_readonly_db(&db_path) else {
            return HashSet::new();
        };
        let Ok(mut stmt) = conn.prepare(
            "SELECT id FROM artist WHERE artwork_id IS NOT NULL
             UNION
             SELECT aa.artist_id FROM album_artist aa
             JOIN album a ON a.id = aa.album_id
             WHERE a.artwork_id IS NOT NULL
             UNION
             SELECT ta.artist_id FROM track_artist ta
             JOIN track t ON t.id = ta.track_id
             LEFT JOIN album a ON a.id = t.album_id
             WHERE COALESCE(t.artwork_id, a.artwork_id) IS NOT NULL",
        ) else {
            return HashSet::new();
        };
        let Ok(rows) = stmt.query_map([], |r| r.get::<_, i64>(0)) else {
            return HashSet::new();
        };
        rows.flatten().collect()
    })
    .await
    .unwrap_or_default()
}

/// 从 `kv` 表读取实体收藏映射（`id -> starred_ms`）。
async fn load_starred_map(state: &AppState, key: &str) -> HashMap<i64, i64> {
    let Ok(Some(raw)) = state.core.get_setting(key.to_string()).await else {
        return HashMap::new();
    };
    let Ok(parsed) = serde_json::from_str::<BTreeMap<String, i64>>(&raw) else {
        return HashMap::new();
    };
    parsed
        .into_iter()
        .filter_map(|(k, ts)| k.parse::<i64>().ok().map(|id| (id, ts)))
        .collect()
}

/// 将实体收藏映射写回 `kv` 表。
async fn save_starred_map(state: &AppState, key: &str, map: &HashMap<i64, i64>) -> Result<()> {
    let ordered: BTreeMap<String, i64> = map.iter().map(|(id, ts)| (id.to_string(), *ts)).collect();
    let encoded = serde_json::to_string(&ordered)
        .map_err(|e| LekisError::internal(format!("serialize starred map failed: {e}")))?;
    state.core.set_setting(key.to_string(), encoded).await
}

/// 构造一个 `song` 对象。
///
/// `row` 是列表查询必定拿得到的那部分；`full` 是 `core.get_track()` 的完整信息，
/// 有就补上曲号、碟号、年份、码率、MusicBrainz ID 等可选字段。
fn song(row: &TrackRow, full: Option<&Track>) -> Value {
    let mut obj = json!({
        "id": row.id.0.to_string(),
        "title": row.title,
        "isDir": false,
        "mediaType": "song",
        "duration": seconds(row.duration_ms),
    });
    if !row.artist_line.is_empty() {
        obj["artist"] = json!(row.artist_line);
    }
    set_opt(
        &mut obj,
        "album",
        row.album_title.as_ref().map(|v| json!(v)),
    );
    // 只有真有封面才给 coverArt：没有的话给出一个必然 404 的 id，客户端会反复重试。
    set_opt(
        &mut obj,
        "coverArt",
        row.artwork_id.map(|_| json!(cover_art_track(row.id))),
    );
    if row.loved {
        // Subsonic 里只要 `starred` 存在就算收藏，值只是时间戳。
        obj["starred"] = json!(iso8601_ms(now_ms()));
    }

    let Some(track) = full else {
        return obj;
    };
    set_opt(
        &mut obj,
        "parent",
        track.album_id.map(|id| json!(id.0.to_string())),
    );
    set_opt(
        &mut obj,
        "albumId",
        track.album_id.map(|id| json!(id.0.to_string())),
    );
    set_opt(
        &mut obj,
        "sortName",
        track.sort_title.as_ref().map(|v| json!(v)),
    );
    set_opt(&mut obj, "track", track.track_no.map(|v| json!(v)));
    set_opt(&mut obj, "discNumber", track.disc_no.map(|v| json!(v)));
    set_opt(&mut obj, "year", track.year.map(|v| json!(v)));
    set_opt(
        &mut obj,
        "musicBrainzId",
        track.mbid_recording.as_ref().map(|v| json!(v)),
    );
    if !track.genres.is_empty() {
        obj["genre"] = json!(track.genres.join(", "));
        obj["genres"] = json!(track
            .genres
            .iter()
            .map(|name| json!({ "name": name }))
            .collect::<Vec<_>>());
    }
    if !track.artists.is_empty() {
        obj["artists"] = json!(track
            .artists
            .iter()
            .map(|credit| {
                let mut entry = json!({ "name": credit.name });
                if let Some(id) = credit.artist_id {
                    entry["id"] = json!(id.0.to_string());
                }
                entry
            })
            .collect::<Vec<_>>());
    }
    if let Some(audio) = &track.audio {
        obj["suffix"] = json!(codec_suffix(&audio.codec));
        obj["contentType"] = json!(codec_content_type(&audio.codec));
        obj["samplingRate"] = json!(audio.sample_rate);
        obj["channelCount"] = json!(audio.channels);
        set_opt(&mut obj, "bitDepth", audio.bit_depth.map(|v| json!(v)));
        set_opt(&mut obj, "bitRate", audio.bitrate_kbps.map(|v| json!(v)));
    }
    let gain = &track.replaygain;
    if gain.track_gain_db.is_some() || gain.album_gain_db.is_some() {
        // OpenSubsonic 的 replayGain 扩展。
        obj["replayGain"] = json!({
            "trackGain": gain.track_gain_db,
            "trackPeak": gain.track_peak,
            "albumGain": gain.album_gain_db,
            "albumPeak": gain.album_peak,
        });
    }
    obj
}

/// 构造一个 `album` 对象。
fn album(album: &Album) -> Value {
    album_with_star(album, None)
}

/// 构造一个带可选收藏时间戳的 `album` 对象。
fn album_with_star(album: &Album, starred_ms: Option<i64>) -> Value {
    let mut obj = json!({
        "id": album.id.0.to_string(),
        "name": album.title,
        "isDir": true,
        "songCount": album.track_count,
    });
    if !album.artist_line.is_empty() {
        obj["artist"] = json!(album.artist_line);
    }
    set_opt(&mut obj, "year", album.year.map(|v| json!(v)));
    // 只有真有封面才给 coverArt（见 `song` 里的说明）。
    set_opt(
        &mut obj,
        "coverArt",
        album.artwork_id.map(|_| json!(cover_art_album(album.id))),
    );
    set_opt(
        &mut obj,
        "musicBrainzId",
        album.mbid_release.as_ref().map(|v| json!(v)),
    );
    if let Some(ts) = starred_ms {
        obj["starred"] = json!(iso8601_ms(ts));
    }
    obj
}

/// 构造一个 `artist` 对象。
fn artist(artist: &Artist) -> Value {
    artist_with_meta(artist, None, artist.artwork_id.is_some())
}

/// 构造一个带可选收藏时间戳与封面标记的 `artist` 对象。
fn artist_with_meta(artist: &Artist, starred_ms: Option<i64>, has_cover_art: bool) -> Value {
    let mut obj = json!({
        "id": artist.id.0.to_string(),
        "name": artist.name,
    });
    set_opt(
        &mut obj,
        "sortName",
        artist.sort_name.as_ref().map(|v| json!(v)),
    );
    if has_cover_art || artist.artwork_id.is_some() {
        obj["coverArt"] = json!(cover_art_artist(artist.id));
    }
    set_opt(
        &mut obj,
        "musicBrainzId",
        artist.mbid.as_ref().map(|v| json!(v)),
    );
    if !artist.aliases.is_empty() {
        obj["aliases"] = json!(artist.aliases);
    }
    if let Some(ts) = starred_ms {
        obj["starred"] = json!(iso8601_ms(ts));
    }
    obj
}

/// 艺术家首字母分组的 key：`A`..`Z`，其余（数字、标点、CJK）归到 `#`。
fn index_letter(name: &str) -> String {
    match name.trim().chars().next() {
        Some(first) if first.is_ascii_alphabetic() => first.to_ascii_uppercase().to_string(),
        _ => "#".to_string(),
    }
}

/// 把艺人列表按首字母分成 Subsonic 的 `index` 数组。
fn artist_indexes(artists: &[Artist], starred: &HashMap<i64, i64>, covers: &HashSet<i64>) -> Value {
    let mut groups: BTreeMap<String, Vec<Value>> = BTreeMap::new();
    for entry in artists {
        let key = index_letter(entry.sort_name.as_deref().unwrap_or(&entry.name));
        let star_ts = starred.get(&entry.id.0).copied();
        let has_cover = entry.artwork_id.is_some() || covers.contains(&entry.id.0);
        groups
            .entry(key)
            .or_default()
            .push(artist_with_meta(entry, star_ts, has_cover));
    }
    json!(groups
        .into_iter()
        .map(|(name, artist)| json!({ "name": name, "artist": artist }))
        .collect::<Vec<_>>())
}

/// 把一批 `TrackRow` 变成 `song` 数组。
///
/// `enrich` 为真时逐条 `get_track()` 补全曲号等字段——专辑详情页需要曲号排序，
/// 但那是 N 次查询，所以只对列表很小（专辑）的场景打开。
async fn songs(state: &AppState, rows: &[TrackRow], enrich: bool) -> Vec<Value> {
    // 超过这个条数就不做补全了（一次专辑很少超过 200 首，列表接口则可能到 500）。
    const ENRICH_LIMIT: usize = 200;
    let enrich = enrich && rows.len() <= ENRICH_LIMIT;
    let mut songs = Vec::with_capacity(rows.len());
    for row in rows {
        if enrich {
            // 补全失败（比如查询期间曲目被删）就退回 row 里已有的字段，不影响整页。
            let full = state.core.get_track(row.id).await.ok();
            songs.push(song(row, full.as_ref()));
        } else {
            songs.push(song(row, None));
        }
    }
    songs
}

// ---------------------------------------------------------------------------
// 基础接口
// ---------------------------------------------------------------------------

/// `ping`：客户端用来验证地址 + 凭据。
async fn ping() -> Json<Value> {
    ok(json!({}))
}

/// `getLicense`：我们没有授权概念，永远有效。
async fn get_license() -> Json<Value> {
    ok(json!({ "license": { "valid": true } }))
}

/// `getOpenSubsonicExtensions`：声明支持的 OpenSubsonic 扩展。暂时一个都没有。
async fn extensions() -> Json<Value> {
    ok(json!({ "openSubsonicExtensions": [] }))
}

/// `getUser`：客户端登录后会拉一次（判断角色 / 能做什么）。
async fn get_user(State(state): State<AppState>) -> Json<Value> {
    ok(json!({
        "user": {
            "username": state.auth.subsonic_user(),
            "email": "",
            "scrobblingEnabled": true,
            "adminRole": true,
            "settingsRole": true,
            "downloadRole": true,
            "uploadRole": false,
            "playlistRole": true,
            "coverArtRole": true,
            "commentRole": false,
            "podcastRole": false,
            "streamRole": true,
            "jukeboxRole": false,
            "shareRole": false,
            "videoConversionRole": false,
        }
    }))
}

/// `getMusicFolders`：Subsonic 的「音乐文件夹」对应我们的音源。
async fn get_music_folders(
    State(state): State<AppState>,
) -> std::result::Result<Json<Value>, SubsonicError> {
    let sources = state.core.list_sources().await?;
    let folders = sources
        .iter()
        .filter(|source| source.enabled)
        .filter_map(|source| {
            source
                .id
                .map(|id| json!({ "id": id.0, "name": source.name }))
        })
        .collect::<Vec<_>>();
    Ok(ok(json!({ "musicFolders": { "musicFolder": folders } })))
}

// ---------------------------------------------------------------------------
// 艺人
// ---------------------------------------------------------------------------

/// 拉取全部艺人（循环翻页，不因 `MAX_PAGE = 500` 截断大曲库）。
async fn fetch_all_artists(state: &AppState) -> Result<Vec<Artist>> {
    let mut all = Vec::new();
    let mut offset = 0u32;
    loop {
        let batch = state.core.list_artists(offset, MAX_PAGE).await?;
        let n = batch.len() as u32;
        all.extend(batch);
        if n < MAX_PAGE {
            break;
        }
        offset = offset.saturating_add(n);
    }
    Ok(all)
}

/// `getArtists`：按首字母分组的艺人列表（ID3 版本）。
async fn get_artists(
    State(state): State<AppState>,
) -> std::result::Result<Json<Value>, SubsonicError> {
    let artists = fetch_all_artists(&state).await?;
    let starred = load_starred_map(&state, STARRED_ARTISTS_KEY).await;
    let covers = artist_cover_flags(state.library_db_path.clone()).await;
    Ok(ok(json!({
        "artists": {
            "ignoredArticles": IGNORED_ARTICLES,
            "index": artist_indexes(&artists, &starred, &covers),
        }
    })))
}

/// `getIndexes`：和 `getArtists` 同一份数据，外壳不同（给老客户端），带真实资料库修改时间。
async fn get_indexes(
    State(state): State<AppState>,
) -> std::result::Result<Json<Value>, SubsonicError> {
    let artists = fetch_all_artists(&state).await?;
    let starred = load_starred_map(&state, STARRED_ARTISTS_KEY).await;
    let covers = artist_cover_flags(state.library_db_path.clone()).await;
    let last_modified = library_last_modified_ms(&state.library_db_path).await;
    Ok(ok(json!({
        "indexes": {
            "lastModified": last_modified,
            "ignoredArticles": IGNORED_ARTICLES,
            "index": artist_indexes(&artists, &starred, &covers),
        }
    })))
}

/// `getArtist?id=`：艺人详情 + 其专辑列表。
async fn get_artist(
    State(state): State<AppState>,
    RawQuery(raw): RawQuery,
) -> std::result::Result<Json<Value>, SubsonicError> {
    let params = Params::from_raw(&raw);
    let id = required_id(&params, "id")?;
    let artist_id = lekis_types::ArtistId(id);
    let artist_detail = state.core.get_artist(artist_id).await?;
    let mut albums = Vec::new();
    let mut offset = 0u32;
    loop {
        let batch = state
            .core
            .artist_albums(artist_id, offset, MAX_PAGE)
            .await?;
        let n = batch.len() as u32;
        albums.extend(batch);
        if n < MAX_PAGE {
            break;
        }
        offset = offset.saturating_add(n);
    }
    let starred_artists = load_starred_map(&state, STARRED_ARTISTS_KEY).await;
    let starred_albums = load_starred_map(&state, STARRED_ALBUMS_KEY).await;
    let has_cover =
        artist_detail.artwork_id.is_some() || albums.iter().any(|a| a.artwork_id.is_some());

    let mut payload = artist_with_meta(
        &artist_detail,
        starred_artists.get(&artist_id.0).copied(),
        has_cover,
    );
    payload["albumCount"] = json!(albums.len());
    payload["album"] = json!(albums
        .iter()
        .map(|alb| album_with_star(alb, starred_albums.get(&alb.id.0).copied()))
        .collect::<Vec<_>>());
    Ok(ok(json!({ "artist": payload })))
}

/// `getArtistInfo2?id=&count=`：基于本地资料库生成艺人简介、封面地址与同流派相似艺人列表。
async fn get_artist_info2(
    State(state): State<AppState>,
    RawQuery(raw): RawQuery,
) -> std::result::Result<Json<Value>, SubsonicError> {
    let params = Params::from_raw(&raw);
    let id = required_id(&params, "id")?;
    let count = params.u32_or("count", 20).clamp(1, 50);
    let artist_id = lekis_types::ArtistId(id);
    let artist_detail = state.core.get_artist(artist_id).await?;
    let albums = state.core.artist_albums(artist_id, 0, MAX_PAGE).await?;
    let tracks = state.core.artist_tracks(artist_id, 0, MAX_PAGE).await?;

    let custom_bio = state
        .core
        .get_setting(format!("{ARTIST_BIO_PREFIX}{id}"))
        .await
        .ok()
        .flatten()
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty());

    let biography = if let Some(bio) = custom_bio {
        bio
    } else {
        let (min_y, max_y, genres) = artist_local_profile(state.library_db_path.clone(), id).await;
        let mut parts = Vec::new();
        let album_label = if albums.len() == 1 { "album" } else { "albums" };
        let track_label = if tracks.len() == 1 { "track" } else { "tracks" };
        parts.push(format!(
            "{} {album_label}, {} {track_label} in local library",
            albums.len(),
            tracks.len()
        ));
        match (min_y, max_y) {
            (Some(a), Some(b)) if a == b => parts.push(format!("({a})")),
            (Some(a), Some(b)) => parts.push(format!("({a}-{b})")),
            _ => {}
        }
        if !genres.is_empty() {
            parts.push(format!("Genres: {}", genres.join(", ")));
        }
        parts.join(" · ")
    };

    let has_cover = artist_detail.artwork_id.is_some()
        || albums.iter().any(|a| a.artwork_id.is_some())
        || tracks.iter().any(|t| t.artwork_id.is_some());
    let (small_img, medium_img, large_img) = if has_cover {
        let art_id = cover_art_artist(artist_id);
        (
            format!("/rest/getCoverArt?id={art_id}&size=256"),
            format!("/rest/getCoverArt?id={art_id}&size=512"),
            format!("/rest/getCoverArt?id={art_id}&size=1024"),
        )
    } else {
        (String::new(), String::new(), String::new())
    };

    let similar_ids = similar_artist_ids(state.library_db_path.clone(), id, count).await;
    let starred_artists = load_starred_map(&state, STARRED_ARTISTS_KEY).await;
    let covers = artist_cover_flags(state.library_db_path.clone()).await;
    let mut similar = Vec::with_capacity(similar_ids.len());
    for sim_id in similar_ids {
        if let Ok(sim_artist) = state.core.get_artist(lekis_types::ArtistId(sim_id)).await {
            let has_sim_cover = sim_artist.artwork_id.is_some() || covers.contains(&sim_id);
            similar.push(artist_with_meta(
                &sim_artist,
                starred_artists.get(&sim_id).copied(),
                has_sim_cover,
            ));
        }
    }

    Ok(ok(json!({
        "artistInfo2": {
            "biography": biography,
            "musicBrainzId": artist_detail.mbid.clone().unwrap_or_default(),
            "smallImageUrl": small_img,
            "mediumImageUrl": medium_img,
            "largeImageUrl": large_img,
            "similarArtist": similar,
        }
    })))
}

// ---------------------------------------------------------------------------
// 专辑
// ---------------------------------------------------------------------------

/// `getAlbum?id=`：专辑详情 + 歌曲列表。
async fn get_album(
    State(state): State<AppState>,
    RawQuery(raw): RawQuery,
) -> std::result::Result<Json<Value>, SubsonicError> {
    let params = Params::from_raw(&raw);
    let id = required_id(&params, "id")?;
    let album_id = lekis_types::AlbumId(id);
    let album_detail = state.core.get_album(album_id).await?;
    let rows = state.core.album_tracks(album_id, 0, MAX_PAGE).await?;
    let starred_albums = load_starred_map(&state, STARRED_ALBUMS_KEY).await;

    let duration: u64 = rows.iter().map(|row| seconds(row.duration_ms)).sum();
    let mut payload = album_with_star(&album_detail, starred_albums.get(&album_id.0).copied());
    payload["duration"] = json!(duration);
    payload["songCount"] = json!(rows.len());
    payload["song"] = json!(songs(&state, &rows, true).await);
    Ok(ok(json!({ "album": payload })))
}

/// `getAlbumInfo2?id=`：专辑简介。同样先返回空。
async fn get_album_info2(
    State(state): State<AppState>,
    RawQuery(raw): RawQuery,
) -> std::result::Result<Json<Value>, SubsonicError> {
    let params = Params::from_raw(&raw);
    let id = required_id(&params, "id")?;
    let album_detail = state.core.get_album(lekis_types::AlbumId(id)).await?;
    Ok(ok(json!({
        "albumInfo": {
            "notes": "",
            "musicBrainzId": album_detail.mbid_release.clone().unwrap_or_default(),
        }
    })))
}

/// `getAlbumList2?type=&size=&offset=`：按不同维度列专辑（ID3 版本）。
async fn get_album_list2(
    State(state): State<AppState>,
    RawQuery(raw): RawQuery,
) -> std::result::Result<Json<Value>, SubsonicError> {
    let params = Params::from_raw(&raw);
    let kind = params.get("type").unwrap_or("newest");
    let paging = Paging::new(&params, 10);
    let starred_albums = load_starred_map(&state, STARRED_ALBUMS_KEY).await;

    let sort = match kind {
        "newest" | "recent" => TrackSort::RecentlyAdded,
        "frequent" => TrackSort::MostPlayed,
        "alphabeticalByName" => TrackSort::Title,
        "alphabeticalByArtist" => TrackSort::Artist,
        "random" => {
            let ids = random_album_ids(state.library_db_path.clone(), paging.size).await?;
            let mut list = Vec::with_capacity(ids.len());
            for id in ids {
                if let Ok(alb) = state.core.get_album(lekis_types::AlbumId(id)).await {
                    list.push(album_with_star(&alb, starred_albums.get(&id).copied()));
                }
            }
            return Ok(ok(json!({ "albumList2": { "album": list } })));
        }
        "starred" => {
            let mut seen = HashSet::new();
            let mut items: Vec<(Album, Option<i64>)> = Vec::new();
            // 优先返回显式收藏的专辑（最近收藏在前）。
            let mut explicit: Vec<(i64, i64)> =
                starred_albums.iter().map(|(&id, &ts)| (id, ts)).collect();
            explicit.sort_by(|a, b| b.1.cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
            for (aid, ts) in explicit {
                let id = lekis_types::AlbumId(aid);
                if seen.insert(id) {
                    if let Ok(alb) = state.core.get_album(id).await {
                        items.push((alb, Some(ts)));
                    }
                }
            }
            // 再合并包含已收藏曲目的专辑（循环翻页避免超过 500 首收藏被截断）。
            let mut loved_offset = 0u32;
            loop {
                let loved = state.core.loved_tracks(loved_offset, MAX_PAGE).await?;
                let n = loved.len() as u32;
                for row in loved {
                    if let Ok(track) = state.core.get_track(row.id).await {
                        if let Some(aid) = track.album_id {
                            if seen.insert(aid) {
                                if let Ok(alb) = state.core.get_album(aid).await {
                                    items.push((alb, starred_albums.get(&aid.0).copied()));
                                }
                            }
                        }
                    }
                }
                if n < MAX_PAGE {
                    break;
                }
                loved_offset = loved_offset.saturating_add(n);
            }
            let page: Vec<Value> = items
                .iter()
                .skip(paging.offset as usize)
                .take(paging.size as usize)
                .map(|(alb, ts)| album_with_star(alb, *ts))
                .collect();
            return Ok(ok(json!({ "albumList2": { "album": page } })));
        }
        "highest" => {
            let ids =
                highest_rated_album_ids(state.library_db_path.clone(), paging.offset, paging.size)
                    .await?;
            let mut list = Vec::with_capacity(ids.len());
            for id in ids {
                if let Ok(alb) = state.core.get_album(lekis_types::AlbumId(id)).await {
                    list.push(album_with_star(&alb, starred_albums.get(&id).copied()));
                }
            }
            return Ok(ok(json!({ "albumList2": { "album": list } })));
        }
        "byYear" => {
            let from_year = params.get("fromYear").and_then(|s| s.parse::<i32>().ok());
            let to_year = params.get("toYear").and_then(|s| s.parse::<i32>().ok());
            let (Some(from_y), Some(to_y)) = (from_year, to_year) else {
                return Err(LekisError::invalid(
                    "byYear requires integer fromYear and toYear parameters",
                )
                .into());
            };
            let (lo, hi, desc) = if from_y <= to_y {
                (from_y, to_y, false)
            } else {
                (to_y, from_y, true)
            };
            let mut all = Vec::new();
            let mut scan_offset = 0u32;
            loop {
                let batch = state
                    .core
                    .list_albums(TrackSort::Title, scan_offset, MAX_PAGE)
                    .await?;
                let n = batch.len() as u32;
                all.extend(
                    batch
                        .into_iter()
                        .filter(|a| a.year.is_some_and(|y| y >= lo && y <= hi)),
                );
                if n < MAX_PAGE {
                    break;
                }
                scan_offset = scan_offset.saturating_add(n);
            }
            all.sort_by(|a, b| {
                let cmp = a.year.cmp(&b.year);
                let cmp = if desc { cmp.reverse() } else { cmp };
                cmp.then_with(|| a.title.cmp(&b.title))
            });
            let page: Vec<Value> = all
                .iter()
                .skip(paging.offset as usize)
                .take(paging.size as usize)
                .map(|alb| album_with_star(alb, starred_albums.get(&alb.id.0).copied()))
                .collect();
            return Ok(ok(json!({ "albumList2": { "album": page } })));
        }
        "byGenre" => {
            let Some(genre) = params.get("genre").map(str::trim).filter(|s| !s.is_empty()) else {
                return Err(LekisError::invalid("missing parameter: genre").into());
            };
            let mut seen = HashSet::new();
            let mut albums = Vec::new();
            let mut genre_offset = 0u32;
            loop {
                let tracks = state
                    .core
                    .genre_tracks(genre.to_string(), genre_offset, MAX_PAGE)
                    .await?;
                let n = tracks.len() as u32;
                for row in tracks {
                    if let Ok(track) = state.core.get_track(row.id).await {
                        if let Some(aid) = track.album_id {
                            if seen.insert(aid) {
                                if let Ok(alb) = state.core.get_album(aid).await {
                                    albums.push(alb);
                                }
                            }
                        }
                    }
                }
                if n < MAX_PAGE {
                    break;
                }
                genre_offset = genre_offset.saturating_add(n);
            }
            let page: Vec<Value> = albums
                .iter()
                .skip(paging.offset as usize)
                .take(paging.size as usize)
                .map(|alb| album_with_star(alb, starred_albums.get(&alb.id.0).copied()))
                .collect();
            return Ok(ok(json!({ "albumList2": { "album": page } })));
        }
        other => {
            return Err(LekisError::invalid(format!(
                "parameter type: unknown album list type {other:?}"
            ))
            .into())
        }
    };

    let albums = state
        .core
        .list_albums(sort, paging.offset, paging.size)
        .await?;
    Ok(ok(json!({
        "albumList2": {
            "album": albums
                .iter()
                .map(|alb| album_with_star(alb, starred_albums.get(&alb.id.0).copied()))
                .collect::<Vec<_>>()
        }
    })))
}

// ---------------------------------------------------------------------------
// 曲目
// ---------------------------------------------------------------------------

/// `getSong?id=`：单曲详情（附带用户收藏、评分与播放次数）。
async fn get_song(
    State(state): State<AppState>,
    RawQuery(raw): RawQuery,
) -> std::result::Result<Json<Value>, SubsonicError> {
    let params = Params::from_raw(&raw);
    let id = required_id(&params, "id")?;
    let (track, user_state) = state
        .core
        .get_track_with_state(lekis_types::TrackId(id))
        .await?;
    let row = TrackRow {
        id: track.id,
        title: track.title.clone(),
        artist_line: track
            .artists
            .iter()
            .map(|credit| credit.name.clone())
            .collect::<Vec<_>>()
            .join(", "),
        album_title: track.album_title.clone(),
        duration_ms: track.duration_ms,
        artwork_id: track.artwork_id,
        quality_badge: track
            .audio
            .as_ref()
            .map(lekis_types::AudioProps::quality_badge),
        loved: user_state.loved,
        is_local: false,
    };
    let mut obj = song(&row, Some(&track));
    if let Some(rating) = user_state.rating {
        obj["userRating"] = json!(rating);
    }
    if user_state.play_count > 0 {
        obj["playCount"] = json!(user_state.play_count);
    }
    Ok(ok(json!({ "song": obj })))
}

/// `getRandomSongs?size=&genre=&fromYear=&toYear=`：基于 SQL `ORDER BY RANDOM()` 抽取随机曲目。
async fn get_random_songs(
    State(state): State<AppState>,
    RawQuery(raw): RawQuery,
) -> std::result::Result<Json<Value>, SubsonicError> {
    let params = Params::from_raw(&raw);
    let paging = Paging::new(&params, 10);
    let genre = params
        .get("genre")
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_string);
    let from_year = params
        .get("fromYear")
        .and_then(|s| s.trim().parse::<i32>().ok());
    let to_year = params
        .get("toYear")
        .and_then(|s| s.trim().parse::<i32>().ok());

    let ids = random_track_ids(
        state.library_db_path.clone(),
        paging.size,
        genre,
        from_year,
        to_year,
    )
    .await?;
    let mut list = Vec::with_capacity(ids.len());
    for id in ids {
        if let Ok((track, user_state)) = state
            .core
            .get_track_with_state(lekis_types::TrackId(id))
            .await
        {
            let row = TrackRow {
                id: track.id,
                title: track.title.clone(),
                artist_line: track
                    .artists
                    .iter()
                    .map(|credit| credit.name.clone())
                    .collect::<Vec<_>>()
                    .join(", "),
                album_title: track.album_title.clone(),
                duration_ms: track.duration_ms,
                artwork_id: track.artwork_id,
                quality_badge: track
                    .audio
                    .as_ref()
                    .map(lekis_types::AudioProps::quality_badge),
                loved: user_state.loved,
                is_local: false,
            };
            list.push(song(&row, Some(&track)));
        }
    }
    Ok(ok(json!({ "randomSongs": { "song": list } })))
}

/// `getGenres`：流派列表。
async fn get_genres(
    State(state): State<AppState>,
) -> std::result::Result<Json<Value>, SubsonicError> {
    let genres = state.core.list_genres(MAX_PAGE).await?;
    let list = genres
        .iter()
        .map(|genre| {
            json!({
                "value": genre.name,
                "songCount": genre.track_count,
                // 我们没有「流派下的专辑数」统计。
                "albumCount": 0,
            })
        })
        .collect::<Vec<_>>();
    Ok(ok(json!({ "genres": { "genre": list } })))
}

/// `getSongsByGenre?genre=&count=&offset=`：某个流派的曲目。
async fn get_songs_by_genre(
    State(state): State<AppState>,
    RawQuery(raw): RawQuery,
) -> std::result::Result<Json<Value>, SubsonicError> {
    let params = Params::from_raw(&raw);
    let genre = params.require("genre")?.to_string();
    let size = params.u32_or("count", 10);
    let size = if size == 0 { 10 } else { size }.clamp(1, MAX_PAGE);
    let offset = params.u32_or("offset", 0);
    let rows = state.core.genre_tracks(genre, offset, size).await?;
    Ok(ok(json!({
        "songsByGenre": { "song": songs(&state, &rows, false).await }
    })))
}

// ---------------------------------------------------------------------------
// 搜索
// ---------------------------------------------------------------------------

/// 批量从只读 SQLite 补全 `search3` 曲目的核心元数据（`albumId`、`track`、`discNumber`、
/// `year`、`musicBrainzId`、`artists`、`albumArtists`），避免 N+1 `get_track` 查询，
/// 同时确保 Lekis ↔ `lekis-node` 多艺人/专辑同步不丢失关键字段。
async fn batch_enriched_songs(state: &AppState, rows: &[TrackRow]) -> Vec<Value> {
    if rows.is_empty() {
        return Vec::new();
    }
    #[derive(Default)]
    struct BatchTrackMeta {
        album_id: Option<i64>,
        sort_title: Option<String>,
        track_no: Option<u32>,
        disc_no: Option<u32>,
        year: Option<i32>,
        mbid_recording: Option<String>,
        artists: Vec<(i64, String)>,
        album_artists: Vec<(i64, String)>,
    }

    let db_path = state.library_db_path.clone();
    let track_ids: Vec<i64> = rows.iter().map(|r| r.id.0).collect();
    let meta_map = tokio::task::spawn_blocking(move || -> HashMap<i64, BatchTrackMeta> {
        let mut out: HashMap<i64, BatchTrackMeta> = HashMap::new();
        let Ok(conn) = open_readonly_db(&db_path) else {
            return out;
        };
        let placeholders = vec!["?"; track_ids.len()].join(",");
        let track_sql = format!(
            "SELECT id, album_id, sort_title, track_no, disc_no, year, mbid_recording
               FROM track
              WHERE id IN ({placeholders})"
        );
        let mut album_ids: HashSet<i64> = HashSet::new();
        if let Ok(mut stmt) = conn.prepare(&track_sql) {
            let params = track_ids
                .iter()
                .map(|&id| rusqlite::types::Value::Integer(id));
            if let Ok(mapped) = stmt.query_map(rusqlite::params_from_iter(params), |r| {
                Ok((
                    r.get::<_, i64>(0)?,
                    r.get::<_, Option<i64>>(1)?,
                    r.get::<_, Option<String>>(2)?,
                    r.get::<_, Option<i64>>(3)?
                        .and_then(|v| u32::try_from(v).ok()),
                    r.get::<_, Option<i64>>(4)?
                        .and_then(|v| u32::try_from(v).ok()),
                    r.get::<_, Option<i32>>(5)?,
                    r.get::<_, Option<String>>(6)?,
                ))
            }) {
                for row in mapped.flatten() {
                    let (id, album_id, sort_title, track_no, disc_no, year, mbid_recording) = row;
                    if let Some(aid) = album_id {
                        album_ids.insert(aid);
                    }
                    out.insert(
                        id,
                        BatchTrackMeta {
                            album_id,
                            sort_title,
                            track_no,
                            disc_no,
                            year,
                            mbid_recording,
                            artists: Vec::new(),
                            album_artists: Vec::new(),
                        },
                    );
                }
            }
        }

        let artist_sql = format!(
            "SELECT ta.track_id, a.id, a.name
               FROM track_artist ta
               JOIN artist a ON a.id = ta.artist_id
              WHERE ta.track_id IN ({placeholders})
              ORDER BY ta.track_id, ta.position"
        );
        if let Ok(mut stmt) = conn.prepare(&artist_sql) {
            let params = track_ids
                .iter()
                .map(|&id| rusqlite::types::Value::Integer(id));
            if let Ok(mapped) = stmt.query_map(rusqlite::params_from_iter(params), |r| {
                Ok((
                    r.get::<_, i64>(0)?,
                    r.get::<_, i64>(1)?,
                    r.get::<_, String>(2)?,
                ))
            }) {
                for (tid, aid, name) in mapped.flatten() {
                    if let Some(meta) = out.get_mut(&tid) {
                        if !meta.artists.iter().any(|(existing, _)| *existing == aid) {
                            meta.artists.push((aid, name));
                        }
                    }
                }
            }
        }

        if !album_ids.is_empty() {
            let album_vec: Vec<i64> = album_ids.into_iter().collect();
            let album_ph = vec!["?"; album_vec.len()].join(",");
            let aa_sql = format!(
                "SELECT aa.album_id, a.id, a.name
                   FROM album_artist aa
                   JOIN artist a ON a.id = aa.artist_id
                  WHERE aa.album_id IN ({album_ph})
                  ORDER BY aa.album_id, aa.position"
            );
            let mut aa_by_album: HashMap<i64, Vec<(i64, String)>> = HashMap::new();
            if let Ok(mut stmt) = conn.prepare(&aa_sql) {
                let params = album_vec
                    .iter()
                    .map(|&id| rusqlite::types::Value::Integer(id));
                if let Ok(mapped) = stmt.query_map(rusqlite::params_from_iter(params), |r| {
                    Ok((
                        r.get::<_, i64>(0)?,
                        r.get::<_, i64>(1)?,
                        r.get::<_, String>(2)?,
                    ))
                }) {
                    for (album_id, aid, name) in mapped.flatten() {
                        aa_by_album.entry(album_id).or_default().push((aid, name));
                    }
                }
            }
            for meta in out.values_mut() {
                if let Some(aid) = meta.album_id {
                    if let Some(list) = aa_by_album.get(&aid) {
                        meta.album_artists = list.clone();
                    }
                }
            }
        }

        out
    })
    .await
    .unwrap_or_default();

    rows.iter()
        .map(|row| {
            let mut obj = song(row, None);
            if let Some(meta) = meta_map.get(&row.id.0) {
                set_opt(
                    &mut obj,
                    "parent",
                    meta.album_id.map(|id| json!(id.to_string())),
                );
                set_opt(
                    &mut obj,
                    "albumId",
                    meta.album_id.map(|id| json!(id.to_string())),
                );
                set_opt(
                    &mut obj,
                    "sortName",
                    meta.sort_title.as_ref().map(|v| json!(v)),
                );
                set_opt(&mut obj, "track", meta.track_no.map(|v| json!(v)));
                set_opt(&mut obj, "discNumber", meta.disc_no.map(|v| json!(v)));
                set_opt(&mut obj, "year", meta.year.map(|v| json!(v)));
                set_opt(
                    &mut obj,
                    "musicBrainzId",
                    meta.mbid_recording.as_ref().map(|v| json!(v)),
                );
                if !meta.artists.is_empty() {
                    obj["artists"] = json!(meta
                        .artists
                        .iter()
                        .map(|(id, name)| json!({ "id": id.to_string(), "name": name }))
                        .collect::<Vec<_>>());
                }
                if !meta.album_artists.is_empty() {
                    obj["albumArtists"] = json!(meta
                        .album_artists
                        .iter()
                        .map(|(id, name)| json!({ "id": id.to_string(), "name": name }))
                        .collect::<Vec<_>>());
                }
            }
            obj
        })
        .collect()
}

/// `search3?query=&...`：同时搜艺人 / 专辑 / 曲目（ID3 版本）。
async fn search3(
    State(state): State<AppState>,
    RawQuery(raw): RawQuery,
) -> std::result::Result<Json<Value>, SubsonicError> {
    let params = Params::from_raw(&raw);
    let query = params.get("query").unwrap_or_default().to_string();
    // 统一将分页上限夹在 MAX_PAGE（500），防止大 `songCount` 触发全库单次 OOM。
    let song_count = params.u32_or("songCount", 20).min(MAX_PAGE);
    let song_offset = params.u32_or("songOffset", 0);
    let album_count = params.u32_or("albumCount", 20).min(MAX_PAGE);
    let album_offset = params.u32_or("albumOffset", 0);
    let artist_count = params.u32_or("artistCount", 20).min(MAX_PAGE);
    let artist_offset = params.u32_or("artistOffset", 0);

    if query.trim().is_empty() {
        // OpenSubsonic 规范：`query=""`（或空字符串）用于全库分页同步，按 offset/count
        // 返回曲目/专辑/艺人，同时严格尊重显式传入的 `0`（例如 `artistCount=0&albumCount=0`）。
        let artist_rows = if artist_count > 0 {
            state.core.list_artists(artist_offset, artist_count).await?
        } else {
            Vec::new()
        };

        let album_rows = if album_count > 0 {
            state
                .core
                .list_albums(TrackSort::Title, album_offset, album_count)
                .await?
        } else {
            Vec::new()
        };

        let song_rows = if song_count > 0 {
            state
                .core
                .list_tracks(lekis_types::TrackQuery {
                    sort: TrackSort::Title,
                    offset: song_offset,
                    limit: song_count,
                })
                .await?
        } else {
            Vec::new()
        };

        return Ok(ok(json!({
            "searchResult3": {
                "artist": artist_rows.iter().map(artist).collect::<Vec<_>>(),
                "album": album_rows.iter().map(album).collect::<Vec<_>>(),
                "song": batch_enriched_songs(&state, &song_rows).await,
            }
        })));
    }

    // `core.search` 内部把 limit 夹到 100，所以先取一大页再在内存里做子分页。
    let results = state.core.search(query, 100).await?;
    let slice = |len: usize, offset: u32, count: u32| -> (usize, usize) {
        let start = (offset as usize).min(len);
        let end = (start + count as usize).min(len);
        (start, end)
    };

    let (start, end) = slice(results.tracks.len(), song_offset, song_count);
    let song_rows = &results.tracks[start..end];
    let (start, end) = slice(results.albums.len(), album_offset, album_count);
    let albums = &results.albums[start..end];
    let (start, end) = slice(results.artists.len(), artist_offset, artist_count);
    let artists = &results.artists[start..end];

    Ok(ok(json!({
        "searchResult3": {
            "artist": artists.iter().map(artist).collect::<Vec<_>>(),
            "album": albums.iter().map(album).collect::<Vec<_>>(),
            "song": batch_enriched_songs(&state, song_rows).await,
        }
    })))
}

// ---------------------------------------------------------------------------
// 收藏 / 评分 / 播放上报
// ---------------------------------------------------------------------------

/// `setRating?id=&rating=`：`rating` 0..=5，0 表示清除。
async fn set_rating(
    State(state): State<AppState>,
    RawQuery(raw): RawQuery,
) -> std::result::Result<Json<Value>, SubsonicError> {
    let params = Params::from_raw(&raw);
    let id = required_id(&params, "id")?;
    let rating = params.u32_or("rating", 0);
    if rating > 5 {
        return Err(
            LekisError::invalid(format!("parameter rating: must be 0..=5, got {rating}")).into(),
        );
    }
    state
        .core
        .set_rating(lekis_types::TrackId(id), i64::from(rating))
        .await?;
    Ok(ok(json!({})))
}

/// `star` / `unstar`：支持曲目（`id`）、专辑（`albumId`）与艺人（`artistId`）收藏与取消收藏。
async fn star_impl(
    state: &AppState,
    params: &Params,
    loved: bool,
) -> std::result::Result<Json<Value>, SubsonicError> {
    let ids = params.get_all("id");
    let album_ids = params.get_all("albumId");
    let artist_ids = params.get_all("artistId");
    if ids.is_empty() && album_ids.is_empty() && artist_ids.is_empty() {
        return Err(LekisError::invalid("missing parameter: id").into());
    }

    for raw in ids {
        let id = raw.trim().parse::<i64>().map_err(|_| {
            LekisError::invalid(format!("parameter id: expected a numeric id, got {raw:?}"))
        })?;
        state
            .core
            .set_loved(lekis_types::TrackId(id), loved)
            .await?;
    }

    if !album_ids.is_empty() || !artist_ids.is_empty() {
        let _guard = state.star_lock.lock().await;
        let ts = now_ms();

        if !album_ids.is_empty() {
            let mut starred_albums = load_starred_map(state, STARRED_ALBUMS_KEY).await;
            for raw in album_ids {
                let id = raw.trim().parse::<i64>().map_err(|_| {
                    LekisError::invalid(format!(
                        "parameter albumId: expected a numeric id, got {raw:?}"
                    ))
                })?;
                // 确认专辑存在（不存在时与 `star?id=` 保持一致返回 70）。
                let _ = state.core.get_album(lekis_types::AlbumId(id)).await?;
                if loved {
                    starred_albums.insert(id, ts);
                } else {
                    starred_albums.remove(&id);
                }
            }
            save_starred_map(state, STARRED_ALBUMS_KEY, &starred_albums).await?;
        }

        if !artist_ids.is_empty() {
            let mut starred_artists = load_starred_map(state, STARRED_ARTISTS_KEY).await;
            for raw in artist_ids {
                let id = raw.trim().parse::<i64>().map_err(|_| {
                    LekisError::invalid(format!(
                        "parameter artistId: expected a numeric id, got {raw:?}"
                    ))
                })?;
                let _ = state.core.get_artist(lekis_types::ArtistId(id)).await?;
                if loved {
                    starred_artists.insert(id, ts);
                } else {
                    starred_artists.remove(&id);
                }
            }
            save_starred_map(state, STARRED_ARTISTS_KEY, &starred_artists).await?;
        }
    }
    Ok(ok(json!({})))
}

/// `star`。
async fn star(
    State(state): State<AppState>,
    RawQuery(raw): RawQuery,
) -> std::result::Result<Json<Value>, SubsonicError> {
    let params = Params::from_raw(&raw);
    star_impl(&state, &params, true).await
}

/// `unstar`。
async fn unstar(
    State(state): State<AppState>,
    RawQuery(raw): RawQuery,
) -> std::result::Result<Json<Value>, SubsonicError> {
    let params = Params::from_raw(&raw);
    star_impl(&state, &params, false).await
}

/// `getStarred2`：收藏列表（汇总曲目红心与持久化专辑 / 艺人收藏）。
async fn get_starred2(
    State(state): State<AppState>,
    RawQuery(raw): RawQuery,
) -> std::result::Result<Json<Value>, SubsonicError> {
    let params = Params::from_raw(&raw);
    let paging = Paging::new(&params, MAX_PAGE);
    let rows = state.core.loved_tracks(paging.offset, paging.size).await?;
    let explicit_albums = load_starred_map(&state, STARRED_ALBUMS_KEY).await;
    let explicit_artists = load_starred_map(&state, STARRED_ARTISTS_KEY).await;
    let covers = artist_cover_flags(state.library_db_path.clone()).await;

    let mut seen_albums = HashSet::new();
    let mut seen_artists = HashSet::new();
    let mut starred_albums = Vec::new();
    let mut starred_artists = Vec::new();

    // 显式收藏的专辑（最近收藏在前）。
    let mut ordered_albums: Vec<(i64, i64)> =
        explicit_albums.iter().map(|(&id, &ts)| (id, ts)).collect();
    ordered_albums.sort_by(|a, b| b.1.cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
    for (aid, ts) in ordered_albums {
        let album_id = lekis_types::AlbumId(aid);
        if seen_albums.insert(album_id) {
            if let Ok(alb) = state.core.get_album(album_id).await {
                starred_albums.push(album_with_star(&alb, Some(ts)));
            }
        }
    }

    // 显式收藏的艺人（最近收藏在前）。
    let mut ordered_artists: Vec<(i64, i64)> =
        explicit_artists.iter().map(|(&id, &ts)| (id, ts)).collect();
    ordered_artists.sort_by(|a, b| b.1.cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
    for (arid, ts) in ordered_artists {
        let artist_id = lekis_types::ArtistId(arid);
        if seen_artists.insert(artist_id) {
            if let Ok(ar) = state.core.get_artist(artist_id).await {
                let has_cover = ar.artwork_id.is_some() || covers.contains(&arid);
                starred_artists.push(artist_with_meta(&ar, Some(ts), has_cover));
            }
        }
    }

    // 补充已收藏曲目所属专辑与艺人（去重）。
    for row in &rows {
        if let Ok(track) = state.core.get_track(row.id).await {
            if let Some(aid) = track.album_id {
                if seen_albums.insert(aid) {
                    if let Ok(alb) = state.core.get_album(aid).await {
                        starred_albums
                            .push(album_with_star(&alb, explicit_albums.get(&aid.0).copied()));
                    }
                }
            }
            for credit in &track.artists {
                if let Some(arid) = credit.artist_id {
                    if seen_artists.insert(arid) {
                        if let Ok(ar) = state.core.get_artist(arid).await {
                            let has_cover = ar.artwork_id.is_some() || covers.contains(&arid.0);
                            starred_artists.push(artist_with_meta(
                                &ar,
                                explicit_artists.get(&arid.0).copied(),
                                has_cover,
                            ));
                        }
                    }
                }
            }
        }
    }
    Ok(ok(json!({
        "starred2": {
            "artist": starred_artists,
            "album": starred_albums,
            "song": songs(&state, &rows, true).await,
        }
    })))
}

/// `scrobble?id=&submission=&time=`：播放上报。
///
/// - `submission=true`（默认）：播放完成，落一条播放记录（`LekisCore::record_play`）。
/// - `submission=false`：刚开始播放。Subsonic 的 "now playing" 我们没有单独的表，
///   写播放历史反而会污染统计，所以只校验曲目存在。
async fn scrobble(
    State(state): State<AppState>,
    RawQuery(raw): RawQuery,
) -> std::result::Result<Json<Value>, SubsonicError> {
    let params = Params::from_raw(&raw);
    // 校验一下参数形态，这样客户端配置错的时候能立刻看到错误码。
    let ids = params.get_all("id");
    if ids.is_empty() {
        return Err(LekisError::invalid("missing parameter: id").into());
    }
    let submission = params.bool_or("submission", true);
    for raw in ids {
        let id = raw.trim().parse::<i64>().map_err(|_| {
            LekisError::invalid(format!("parameter id: expected a numeric id, got {raw:?}"))
        })?;
        let track_id = lekis_types::TrackId(id);
        if submission {
            // 客户端不告诉我们听了多久（`time` 是上报时刻，不是时长），
            // 用曲目时长当播放时长：能走到这里的本来就是"听完了"。
            let track = state.core.get_track(track_id).await?;
            state.core.record_play(track_id, track.duration_ms).await?;
        } else {
            let _ = state.core.get_track(track_id).await?;
        }
    }
    Ok(ok(json!({})))
}

// ---------------------------------------------------------------------------
// 歌单
// ---------------------------------------------------------------------------

/// 构造一个 `playlist` 对象（`getPlaylists` / `getPlaylist` 共用）。
fn playlist_object(playlist: &lekis_library::Playlist) -> Value {
    let mut obj = json!({
        "id": playlist.id.0.to_string(),
        "name": playlist.name,
        "owner": "",
        "public": false,
        "songCount": playlist.track_count,
        "duration": 0,
        "created": iso8601_ms(playlist.created_at),
        "changed": iso8601_ms(playlist.updated_at),
    });
    set_opt(
        &mut obj,
        "coverArt",
        playlist.artwork_id.map(|id| json!(cover_art_artwork(id))),
    );
    obj
}

/// `getPlaylists`：歌单列表。
async fn get_playlists(
    State(state): State<AppState>,
) -> std::result::Result<Json<Value>, SubsonicError> {
    let playlists = state.core.list_playlists().await?;
    Ok(ok(json!({
        "playlists": {
            "playlist": playlists.iter().map(playlist_object).collect::<Vec<_>>(),
        }
    })))
}

/// `getPlaylist?id=`：歌单详情 + 条目。
async fn get_playlist(
    State(state): State<AppState>,
    RawQuery(raw): RawQuery,
) -> std::result::Result<Json<Value>, SubsonicError> {
    let params = Params::from_raw(&raw);
    let id = required_id(&params, "id")?;
    let playlist_id = lekis_types::PlaylistId(id);
    let playlist = state.core.get_playlist(playlist_id).await?;
    let mut entries = Vec::new();
    let mut offset = 0u32;
    loop {
        let batch = state
            .core
            .playlist_items(playlist_id, offset, MAX_PAGE)
            .await?;
        let n = batch.len() as u32;
        entries.extend(batch);
        if n < MAX_PAGE {
            break;
        }
        offset = offset.saturating_add(n);
    }

    // `track: None` 是「曲目已不在库里」的占位条目，Subsonic 没有这个概念，跳过。
    let rows = entries
        .iter()
        .filter_map(|entry| entry.track.clone())
        .collect::<Vec<_>>();
    let duration: u64 = rows.iter().map(|row| seconds(row.duration_ms)).sum();

    let mut payload = playlist_object(&playlist);
    payload["duration"] = json!(duration);
    payload["songCount"] = json!(rows.len());
    payload["entry"] = json!(songs(&state, &rows, true).await);
    Ok(ok(json!({ "playlist": payload })))
}

// ---------------------------------------------------------------------------
// 歌词
// ---------------------------------------------------------------------------

/// 解析一个 LRC 时间标签（`mm:ss`、`mm:ss.xx`、`mm:ss:xx`）成毫秒。
fn parse_lrc_timestamp(tag: &str) -> Option<u64> {
    let (minutes, rest) = tag.split_once(':')?;
    let minutes = minutes.trim().parse::<u64>().ok()?;
    // 秒的小数部分可能用 `.` 或 `:` 分隔（两种写法都有实现）。
    let (seconds, fraction) = match rest.split_once(['.', ':']) {
        Some((seconds, fraction)) => (seconds, Some(fraction)),
        None => (rest, None),
    };
    let seconds = seconds.trim().parse::<u64>().ok()?;
    if seconds >= 60 {
        return None;
    }
    let millis = match fraction {
        None => 0,
        Some(fraction) => {
            let fraction = fraction.trim();
            if fraction.is_empty() || !fraction.bytes().all(|b| b.is_ascii_digit()) {
                return None;
            }
            let value = fraction.parse::<u64>().ok()?;
            // `.5` = 500ms，`.50` = 500ms，`.500` = 500ms。
            match fraction.len() {
                1 => value * 100,
                2 => value * 10,
                3 => value,
                _ => return None,
            }
        }
    };
    Some(minutes * 60_000 + seconds * 1000 + millis)
}

/// 把一份歌词转成 OpenSubsonic 的 `structuredLyrics` 对象。
///
/// - `Plain`：逐行输出，`synced: false`。
/// - `Lrc` / `EnhancedLrc`：按行首的 `[mm:ss.xx]` 标签取时间轴，`synced: true`；
///   一行可以有多个标签（`[00:01.00][00:05.00]副歌`）。没有标签的正文行没有 `start`。
/// - `Ttml`：解析 XML 超出本模块范围（会被当成标签行跳过），只输出纯文本行。
fn structured_lyrics(lyrics: &lekis_types::Lyrics) -> Value {
    use lekis_types::LyricsFormat;
    let offset = i64::from(lyrics.offset_ms);
    let mut lines = Vec::new();

    if matches!(lyrics.format, LyricsFormat::Lrc | LyricsFormat::EnhancedLrc) {
        for raw in lyrics.content.lines() {
            let text = raw.trim();
            if text.is_empty() {
                continue;
            }
            let mut rest = text;
            let mut starts = Vec::new();
            while let Some(stripped) = rest.strip_prefix('[') {
                let Some((tag, tail)) = stripped.split_once(']') else {
                    break;
                };
                match parse_lrc_timestamp(tag) {
                    Some(ms) => {
                        starts.push(ms);
                        rest = tail;
                    }
                    // 不是时间标签（`[ar:...]` / `[ti:...]` 之类的元信息）：跳过整行。
                    None => {
                        starts.clear();
                        break;
                    }
                }
            }
            let value = rest.trim();
            if value.is_empty() {
                continue;
            }
            if starts.is_empty() {
                // 元信息行（`[ar:xxx]`）没有正文，`rest` 还是原串；丢弃。
                if text.starts_with('[') {
                    continue;
                }
                lines.push(json!({ "value": value }));
                continue;
            }
            for start in starts {
                let start = (start as i64 + offset).max(0) as u64;
                lines.push(json!({ "start": start, "value": value }));
            }
        }
    } else {
        for raw in lyrics.content.lines() {
            let value = raw.trim();
            if value.is_empty() {
                continue;
            }
            lines.push(json!({ "value": value }));
        }
    }

    let synced = lines.iter().any(|line| line.get("start").is_some());
    json!({
        "displayArtist": "",
        "displayTitle": "",
        "lang": "und",
        "synced": synced,
        "line": lines,
    })
}

/// `getLyricsBySongId?id=`：结构化歌词。
///
/// 没有歌词时返回空 `structuredLyrics`（合法响应，客户端会显示"无歌词"）；
/// 曲目不存在时回错误码 70（让客户端能区分"歌没了"和"没歌词"）。
async fn get_lyrics_by_song_id(
    State(state): State<AppState>,
    RawQuery(raw): RawQuery,
) -> std::result::Result<Json<Value>, SubsonicError> {
    let params = Params::from_raw(&raw);
    let id = required_id(&params, "id")?;
    let track_id = lekis_types::TrackId(id);
    let _ = state.core.get_track(track_id).await?;
    let structured = match state.core.lyrics(track_id).await? {
        Some(lyrics) => vec![structured_lyrics(&lyrics)],
        None => Vec::new(),
    };
    Ok(ok(
        json!({ "lyricsList": { "structuredLyrics": structured } }),
    ))
}

// ---------------------------------------------------------------------------
// 扫描
// ---------------------------------------------------------------------------

/// `getScanStatus`：扫描进度。
async fn get_scan_status(State(state): State<AppState>) -> Json<Value> {
    let (done, _total) = state.scan.progress();
    ok(json!({
        "scanStatus": {
            "scanning": state.scan.scanning(),
            "count": done,
        }
    }))
}

/// `startScan`：触发所有启用音源的扫描，返回当前状态。
async fn start_scan(
    State(state): State<AppState>,
) -> std::result::Result<Json<Value>, SubsonicError> {
    let started = scan::start_all(&state).await?;
    if started == 0 {
        tracing::info!(target: "node", "startScan: 没有启用的音源，未发起扫描");
    }
    let (done, _total) = state.scan.progress();
    Ok(ok(json!({
        "scanStatus": {
            "scanning": state.scan.scanning(),
            "count": done,
        }
    })))
}

// ---------------------------------------------------------------------------
// 图片 / 音频流
// ---------------------------------------------------------------------------

/// Subsonic 的 `size` 参数（像素边长）。`0` / 非数字 / 缺失都当作"没指定"。
///
/// 我们只回缓存里已有的那一档（见 [`get_cover_art`]），这个值只用于日志。
fn requested_width(params: &Params) -> Option<u32> {
    let raw = params.get("size")?;
    let value = raw.trim().parse::<u32>().ok()?;
    if value == 0 {
        None
    } else {
        Some(value)
    }
}

/// 解析封面 id 到「artwork 元数据」。
///
/// 曲目走 `LekisCore::artwork(TrackId)`（曲目级 → 专辑级回落）；
/// 专辑走「专辑的第一首曲目的生效封面」——核心没有 `artwork(AlbumId)`，
/// 而同专辑曲目的 `effective_artwork` 本来就回落到专辑封面，所以结果一致。
async fn resolve_cover_art(
    state: &AppState,
    reference: CoverArtRef,
) -> std::result::Result<Option<lekis_library::ArtworkRow>, LekisError> {
    match reference {
        CoverArtRef::Track(track_id) => {
            // 先确认曲目存在：不存在要给 70，而不是「没有封面」。
            state.core.get_track(track_id).await?;
            state.core.artwork(track_id).await
        }
        CoverArtRef::Album(album_id) => {
            state.core.get_album(album_id).await?;
            let rows = state.core.album_tracks(album_id, 0, 1).await?;
            let Some(row) = rows.first() else {
                return Ok(None);
            };
            state.core.artwork(row.id).await
        }
        CoverArtRef::Artist(artist_id) => {
            let artist_detail = state.core.get_artist(artist_id).await?;
            if let Some(artwork_id) = artist_detail.artwork_id {
                if let Ok(row) = state.core.get_artwork(artwork_id).await {
                    return Ok(Some(row));
                }
            }
            let albums = state.core.artist_albums(artist_id, 0, 5).await?;
            for alb in albums {
                if let Some(artwork_id) = alb.artwork_id {
                    if let Ok(row) = state.core.get_artwork(artwork_id).await {
                        return Ok(Some(row));
                    }
                }
                let tracks = state.core.album_tracks(alb.id, 0, 1).await?;
                if let Some(first) = tracks.first() {
                    if let Ok(Some(row)) = state.core.artwork(first.id).await {
                        return Ok(Some(row));
                    }
                }
            }
            let tracks = state.core.artist_tracks(artist_id, 0, 5).await?;
            for row in tracks {
                if let Ok(Some(art)) = state.core.artwork(row.id).await {
                    return Ok(Some(art));
                }
            }
            Ok(None)
        }
        CoverArtRef::Artwork(artwork_id) => state.core.get_artwork(artwork_id).await.map(Some),
        CoverArtRef::Playlist(playlist_id) => {
            let playlist = state.core.get_playlist(playlist_id).await?;
            match playlist.artwork_id {
                Some(artwork_id) => state.core.get_artwork(artwork_id).await.map(Some),
                None => Ok(None),
            }
        }
    }
}

/// `getCoverArt?id=&size=`：封面（缓存目录里的 WebP 缩略图）。
///
/// - 没有封面 / 缓存文件还没生成：**真 HTTP 404**（见模块头部对「为什么这里不用 200」）。
/// - `size` 参数被忽略：缓存里只有一档（`lekis-core` 补全管线按长边 1024 落盘，小图不放大），
///   运行时缩放需要图像处理依赖，`lekis-node` 不引。客户端拿到大图自己会缩。
async fn get_cover_art(State(state): State<AppState>, RawQuery(raw): RawQuery) -> Response {
    let params = Params::from_raw(&raw);
    let requested = requested_width(&params);
    let id = match params.require("id") {
        Ok(id) => id.to_string(),
        Err(error) => return error_response(&error),
    };
    let reference = match parse_cover_art_id(&id) {
        Ok(reference) => reference,
        Err(error) => return error_response(&error),
    };
    let artwork = match resolve_cover_art(&state, reference).await {
        Ok(Some(artwork)) => artwork,
        Ok(None) => {
            return failed_response(
                StatusCode::NOT_FOUND,
                70,
                "getCoverArt: no artwork for this item",
            )
        }
        Err(error) if error.code == ErrorCode::NotFound => {
            return failed_response(StatusCode::NOT_FOUND, 70, &error.message)
        }
        Err(error) => return error_response(&error),
    };

    // 文件名里的宽度是「写盘时的实际宽度」(`process_image` 不放大，可能小于 1024)，
    // 所以必须用元数据里的 width 反推路径，不能直接用 `size` 参数。
    let width = artwork.width.unwrap_or(MAX_ARTWORK_PX);
    if let Some(requested) = requested.filter(|requested| *requested != width) {
        tracing::debug!(
            target: "node",
            requested,
            available = width,
            "getCoverArt: 只有一档缩放缓存，忽略 size 参数",
        );
    }
    let path = state.core.artwork_path(artwork.hash.clone(), width);
    match tokio::fs::read(&path).await {
        Ok(bytes) => (
            StatusCode::OK,
            [
                (axum::http::header::CONTENT_TYPE, "image/webp"),
                (axum::http::header::CACHE_CONTROL, "public, max-age=86400"),
            ],
            bytes,
        )
            .into_response(),
        Err(error) => {
            tracing::debug!(
                target: "node",
                path = %path,
                error = %error,
                "getCoverArt: 封面缓存文件不存在，先回 404（等补全管线生成缩略图）",
            );
            failed_response(
                StatusCode::NOT_FOUND,
                70,
                "getCoverArt: the artwork file is not in the cache directory yet",
            )
        }
    }
}

/// 解析单个 HTTP `Range: bytes=...` 请求头，返回闭区间 `(start, end_inclusive)`。
///
/// 不合法或超出 `total` 时返回 `Err(())`（调用方回 HTTP 416）。
fn parse_byte_range(header_val: &str, total: u64) -> std::result::Result<(u64, u64), ()> {
    if total == 0 {
        return Err(());
    }
    let spec = header_val.trim().strip_prefix("bytes=").ok_or(())?.trim();
    // 多区间请求不展开，取首段失败直接按 416 处理。
    if spec.contains(',') {
        return Err(());
    }
    let (start_s, end_s) = spec.split_once('-').ok_or(())?;
    let start_s = start_s.trim();
    let end_s = end_s.trim();
    if start_s.is_empty() {
        let suffix = end_s.parse::<u64>().map_err(|_| ())?;
        if suffix == 0 {
            return Err(());
        }
        let start = total.saturating_sub(suffix);
        return Ok((start, total - 1));
    }
    let start = start_s.parse::<u64>().map_err(|_| ())?;
    if start >= total {
        return Err(());
    }
    let end = if end_s.is_empty() {
        total - 1
    } else {
        let parsed = end_s.parse::<u64>().map_err(|_| ())?;
        if parsed < start {
            return Err(());
        }
        parsed.min(total - 1)
    };
    Ok((start, end))
}

fn content_type_for_track<'a>(track: &'a Track, file_name: &str) -> &'a str {
    if let Some(audio) = &track.audio {
        let ct = codec_content_type(&audio.codec);
        if ct != "application/octet-stream" {
            return ct;
        }
    }
    let ext = file_name
        .rsplit_once('.')
        .map(|(_, e)| e.to_ascii_lowercase())
        .unwrap_or_default();
    match ext.as_str() {
        "flac" => "audio/flac",
        "mp3" => "audio/mpeg",
        "m4a" | "mp4" | "aac" => "audio/mp4",
        "ogg" | "oga" => "audio/ogg",
        "opus" => "audio/opus",
        "wav" => "audio/wav",
        "wv" => "audio/x-wavpack",
        "aif" | "aiff" => "audio/aiff",
        "dsf" | "dff" => "audio/dsd",
        _ => "application/octet-stream",
    }
}

/// 服务端可选转码计划（由 `stream` 的 `maxBitRate` / `format` 推导）。
#[derive(Debug, Clone, PartialEq, Eq)]
struct TranscodePlan {
    ffmpeg_codec: &'static str,
    ffmpeg_format: &'static str,
    content_type: &'static str,
    bitrate_kbps: Option<u32>,
}

/// 解析客户端请求是否需要服务端转码。
fn select_transcode_plan(
    params: &Params,
    source_codec: Option<&Codec>,
    as_attachment: bool,
) -> Option<TranscodePlan> {
    if as_attachment {
        return None;
    }
    let requested_format = params
        .get("format")
        .map(|s| s.trim().to_ascii_lowercase())
        .filter(|s| !s.is_empty());
    if requested_format.as_deref() == Some("raw") {
        return None;
    }
    let max_bitrate = params.u32_or("maxBitRate", 0);
    let source_suffix = source_codec.map(codec_suffix);
    let format_differs = requested_format
        .as_deref()
        .is_some_and(|fmt| Some(fmt) != source_suffix);
    if max_bitrate == 0 && !format_differs {
        return None;
    }

    let target = requested_format.as_deref().unwrap_or("mp3");
    let (ffmpeg_codec, ffmpeg_format, content_type, lossy) = match target {
        "mp3" => ("libmp3lame", "mp3", "audio/mpeg", true),
        "opus" => ("libopus", "ogg", "audio/ogg", true),
        "ogg" | "vorbis" => ("libvorbis", "ogg", "audio/ogg", true),
        "aac" | "m4a" => ("aac", "adts", "audio/aac", true),
        "flac" => ("flac", "flac", "audio/flac", false),
        _ => return None,
    };
    let bitrate_kbps = if lossy {
        let kbps = if max_bitrate == 0 { 192 } else { max_bitrate };
        Some(kbps.clamp(32, 512))
    } else {
        None
    };
    Some(TranscodePlan {
        ffmpeg_codec,
        ffmpeg_format,
        content_type,
        bitrate_kbps,
    })
}

fn ffmpeg_binary() -> String {
    std::env::var(FFMPEG_PATH_ENV)
        .ok()
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| "ffmpeg".to_string())
}

/// 探测当前主机是否安装并可执行 `ffmpeg`（面板展示与状态检查用，结果进程内缓存）。
pub(crate) fn ffmpeg_available() -> bool {
    static DETECTED: OnceLock<bool> = OnceLock::new();
    *DETECTED.get_or_init(|| {
        std::process::Command::new(ffmpeg_binary())
            .arg("-version")
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .status()
            .is_ok_and(|s| s.success())
    })
}

/// 服务端实时转码并发上限，防止客户端并发拖动/连点把 CPU 拖死。
const MAX_CONCURRENT_TRANSCODES: usize = 4;

fn transcode_semaphore() -> &'static std::sync::Arc<Semaphore> {
    static SEM: OnceLock<std::sync::Arc<Semaphore>> = OnceLock::new();
    SEM.get_or_init(|| std::sync::Arc::new(Semaphore::new(MAX_CONCURRENT_TRANSCODES)))
}

/// 将 `ffmpeg` 子进程、stdin 喂数任务与并发槽位绑定到 HTTP 响应流生命周期：
/// 客户端断开或拖动时响应流被 drop，立即中止 VFS 读任务、杀死 `ffmpeg` 并释放信号量。
struct TranscodeGuard {
    _child: tokio::process::Child,
    feed_task: JoinHandle<()>,
    _permit: OwnedSemaphorePermit,
}

impl Drop for TranscodeGuard {
    fn drop(&mut self) {
        self.feed_task.abort();
    }
}

/// 尝试通过 `ffmpeg` 对曲目进行实时流式转码；`ffmpeg` 不存在、并发已满或首个输出分片
/// 失败/空 EOF 时返回 `None`，调用方平滑回退到原文件直出。
async fn try_transcode_stream(
    state: &AppState,
    meta: &lekis_core::TrackStreamMeta,
    plan: &TranscodePlan,
) -> Option<Response> {
    const CHUNK_SIZE: u64 = 256 * 1024;
    const STDOUT_CHUNK_SIZE: usize = 32 * 1024;
    let permit = match tokio::time::timeout(
        std::time::Duration::from_secs(2),
        std::sync::Arc::clone(transcode_semaphore()).acquire_owned(),
    )
    .await
    {
        Ok(Ok(permit)) => permit,
        _ => {
            tracing::debug!(
                target: "node",
                "transcode concurrency limit reached; falling back to direct stream"
            );
            return None;
        }
    };

    let bin = ffmpeg_binary();
    let mut cmd = tokio::process::Command::new(&bin);
    cmd.args([
        "-hide_banner",
        "-v",
        "error",
        "-i",
        "pipe:0",
        "-vn",
        "-map",
        "0:a:0",
        "-c:a",
        plan.ffmpeg_codec,
    ]);
    if let Some(kbps) = plan.bitrate_kbps {
        cmd.args(["-b:a", &format!("{kbps}k")]);
    }
    cmd.args(["-f", plan.ffmpeg_format, "pipe:1"])
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .kill_on_drop(true);
    #[cfg(windows)]
    {
        const CREATE_NO_WINDOW: u32 = 0x0800_0000;
        cmd.creation_flags(CREATE_NO_WINDOW);
    }

    let mut child = match cmd.spawn() {
        Ok(child) => child,
        Err(err) => {
            tracing::debug!(
                target: "node",
                binary = %bin,
                error = %err,
                "ffmpeg unavailable; falling back to direct stream"
            );
            return None;
        }
    };
    let mut stdin = child.stdin.take()?;
    let mut stdout = child.stdout.take()?;

    let core = state.core.clone();
    let source_id = meta.source_id;
    let path = meta.path.clone();
    let total = meta.size;
    let feed_task = tokio::spawn(async move {
        let mut pos = 0u64;
        while pos < total {
            let next = (pos + CHUNK_SIZE).min(total);
            match core
                .read_track_range(source_id, path.clone(), pos..next)
                .await
            {
                Ok(chunk) if chunk.is_empty() => break,
                Ok(chunk) => {
                    pos = pos.saturating_add(chunk.len() as u64);
                    if stdin.write_all(&chunk).await.is_err() {
                        break;
                    }
                }
                Err(_) => break,
            }
        }
        let _ = stdin.shutdown().await;
    });

    let guard = TranscodeGuard {
        _child: child,
        feed_task,
        _permit: permit,
    };

    // 发送 HTTP 200 前先读到第一个非空音频分片：若 `ffmpeg` 无法解码 `pipe:0`（如非 faststart MP4）
    // 立即返回 None 回落原流，而不是发 200 OK + 0 字节。
    let mut first_buf = vec![0u8; STDOUT_CHUNK_SIZE];
    let first_n = match tokio::time::timeout(
        std::time::Duration::from_secs(10),
        stdout.read(&mut first_buf),
    )
    .await
    {
        Ok(Ok(n)) if n > 0 => n,
        _ => {
            drop(guard);
            return None;
        }
    };
    first_buf.truncate(first_n);
    let first_chunk = bytes::Bytes::from(first_buf);

    let stream = futures_util::stream::unfold(
        (Some(first_chunk), stdout, guard),
        |(pending, mut stdout, guard)| async move {
            if let Some(chunk) = pending {
                return Some((
                    Ok::<bytes::Bytes, std::io::Error>(chunk),
                    (None, stdout, guard),
                ));
            }
            let mut buf = vec![0u8; STDOUT_CHUNK_SIZE];
            match stdout.read(&mut buf).await {
                Ok(0) => None,
                Ok(n) => {
                    buf.truncate(n);
                    Some((Ok(bytes::Bytes::from(buf)), (None, stdout, guard)))
                }
                Err(err) => Some((Err(err), (None, stdout, guard))),
            }
        },
    );

    Response::builder()
        .status(StatusCode::OK)
        .header(header::CONTENT_TYPE, plan.content_type)
        .header(header::ACCEPT_RANGES, "none")
        .body(Body::from_stream(stream))
        .ok()
}

/// 构造 RFC 6266 + RFC 5987 兼容的 `Content-Disposition` 头值（全 ASCII，永不触发 `InvalidHeaderValue`）。
fn content_disposition_attachment(file_name: &str) -> String {
    let cleaned = file_name.replace(['\r', '\n', '/', '\\'], "_");
    let cleaned = if cleaned.is_empty() {
        "audio".to_string()
    } else {
        cleaned
    };
    let ascii_fallback: String = cleaned
        .chars()
        .map(|c| {
            if c.is_ascii() && !c.is_ascii_control() && !matches!(c, '"' | '\\' | ';') {
                c
            } else {
                '_'
            }
        })
        .collect();
    let ascii_fallback = if ascii_fallback.trim_matches('_').is_empty() {
        if let Some((_, ext)) = cleaned.rsplit_once('.') {
            let safe_ext: String = ext.chars().filter(|c| c.is_ascii_alphanumeric()).collect();
            if safe_ext.is_empty() {
                "audio".to_string()
            } else {
                format!("audio.{safe_ext}")
            }
        } else {
            "audio".to_string()
        }
    } else {
        ascii_fallback
    };

    // RFC 5987 attr-char: ALPHA / DIGIT / "!" / "#" / "$" / "&" / "+" / "-" / "." / "^" / "_" / "`" / "|" / "~"
    let mut encoded = String::with_capacity(cleaned.len() * 3);
    for &b in cleaned.as_bytes() {
        let is_attr_char = b.is_ascii_alphanumeric()
            || matches!(
                b,
                b'!' | b'#' | b'$' | b'&' | b'+' | b'-' | b'.' | b'^' | b'_' | b'`' | b'|' | b'~'
            );
        if is_attr_char {
            encoded.push(b as char);
        } else {
            use std::fmt::Write;
            let _ = write!(&mut encoded, "%{b:02X}");
        }
    }
    format!("attachment; filename=\"{ascii_fallback}\"; filename*=UTF-8''{encoded}")
}

async fn serve_audio(
    state: AppState,
    raw: Option<String>,
    headers: HeaderMap,
    as_attachment: bool,
) -> Response {
    const CHUNK_SIZE: u64 = 256 * 1024;
    let params = Params::from_raw(&raw);
    let id = match required_id(&params, "id") {
        Ok(id) => id,
        Err(error) => return error_response(&error),
    };
    let track_id = lekis_types::TrackId(id);
    let track = match state.core.get_track(track_id).await {
        Ok(track) => track,
        Err(error) => return error_response(&error),
    };
    let meta = match state.core.stat_track_stream(track_id).await {
        Ok(meta) => meta,
        Err(error) if error.code == ErrorCode::NotFound => {
            return failed_response(StatusCode::NOT_FOUND, 70, &error.message);
        }
        Err(error) => {
            return failed_response(StatusCode::NOT_IMPLEMENTED, 60, &error.message);
        }
    };

    // 若客户端显式请求转码（`maxBitRate` / `format`）且本机存在 `ffmpeg`，执行流式转码；
    // 否则平滑回退到原文件直出（保留 HTTP Range 支持）。
    let source_codec = track.audio.as_ref().map(|a| &a.codec);
    if let Some(plan) = select_transcode_plan(&params, source_codec, as_attachment) {
        if let Some(resp) = try_transcode_stream(&state, &meta, &plan).await {
            return resp;
        }
    }

    let range_hdr = headers.get(header::RANGE).and_then(|v| v.to_str().ok());
    let (status, start, end_exclusive) = if let Some(raw_range) = range_hdr {
        match parse_byte_range(raw_range, meta.size) {
            Ok((s, e_incl)) => (StatusCode::PARTIAL_CONTENT, s, e_incl + 1),
            Err(()) => {
                let mut resp = StatusCode::RANGE_NOT_SATISFIABLE.into_response();
                if let Ok(v) = HeaderValue::from_str(&format!("bytes */{}", meta.size)) {
                    resp.headers_mut().insert(header::CONTENT_RANGE, v);
                }
                return resp;
            }
        }
    } else {
        (StatusCode::OK, 0, meta.size)
    };

    let length = end_exclusive.saturating_sub(start);
    let core = state.core.clone();
    let source_id = meta.source_id;
    let path = meta.path.clone();
    let body_stream = futures_util::stream::unfold(start, move |pos| {
        let core = core.clone();
        let path = path.clone();
        async move {
            if pos >= end_exclusive {
                return None;
            }
            let next = (pos + CHUNK_SIZE).min(end_exclusive);
            match core.read_track_range(source_id, path, pos..next).await {
                Ok(chunk) if chunk.is_empty() => None,
                Ok(chunk) => {
                    let advanced = pos + chunk.len() as u64;
                    Some((Ok::<bytes::Bytes, std::io::Error>(chunk), advanced))
                }
                Err(err) => Some((Err(std::io::Error::other(err.message)), end_exclusive)),
            }
        }
    });

    let mut resp = Response::builder()
        .status(status)
        .header(
            header::CONTENT_TYPE,
            content_type_for_track(&track, &meta.file_name),
        )
        .header(header::ACCEPT_RANGES, "bytes")
        .header(header::CONTENT_LENGTH, length.to_string());
    if status == StatusCode::PARTIAL_CONTENT {
        resp = resp.header(
            header::CONTENT_RANGE,
            format!("bytes {start}-{}/{}", end_exclusive - 1, meta.size),
        );
    }
    if as_attachment {
        resp = resp.header(
            header::CONTENT_DISPOSITION,
            content_disposition_attachment(&meta.file_name),
        );
    }
    resp.body(Body::from_stream(body_stream))
        .unwrap_or_else(|_| StatusCode::INTERNAL_SERVER_ERROR.into_response())
}

/// `stream?id=`：按字节流式输出音频（支持 HTTP `Range` / `206 Partial Content`，NOD-06）。
async fn stream(
    State(state): State<AppState>,
    RawQuery(raw): RawQuery,
    headers: HeaderMap,
) -> Response {
    serve_audio(state, raw, headers, false).await
}

/// `download?id=`：带 `Content-Disposition: attachment` 的原文件下载（同样支持 `Range`）。
async fn download(
    State(state): State<AppState>,
    RawQuery(raw): RawQuery,
    headers: HeaderMap,
) -> Response {
    serve_audio(state, raw, headers, true).await
}

// ---------------------------------------------------------------------------
// 路由
// ---------------------------------------------------------------------------

/// 注册一个接口的两个路径变体（`/xxx` 与 `/xxx.view`），同时支持 `GET` 与 `POST` 表单。
macro_rules! route_pair {
    ($router:expr, $path:literal, $handler:expr) => {
        $router
            .route($path, get($handler).post($handler))
            .route(concat!($path, ".view"), get($handler).post($handler))
    };
}

/// `/rest` 下的全部路由（外层会挂 Subsonic 认证中间件）。
pub fn router() -> Router<AppState> {
    let router = Router::new();
    let router = route_pair!(router, "/ping", ping);
    let router = route_pair!(router, "/getLicense", get_license);
    let router = route_pair!(router, "/getOpenSubsonicExtensions", extensions);
    let router = route_pair!(router, "/getUser", get_user);
    let router = route_pair!(router, "/getMusicFolders", get_music_folders);

    let router = route_pair!(router, "/getArtists", get_artists);
    let router = route_pair!(router, "/getIndexes", get_indexes);
    let router = route_pair!(router, "/getArtist", get_artist);
    let router = route_pair!(router, "/getArtistInfo2", get_artist_info2);

    let router = route_pair!(router, "/getAlbum", get_album);
    let router = route_pair!(router, "/getAlbumInfo2", get_album_info2);
    let router = route_pair!(router, "/getAlbumList2", get_album_list2);

    let router = route_pair!(router, "/getSong", get_song);
    let router = route_pair!(router, "/getRandomSongs", get_random_songs);
    let router = route_pair!(router, "/getGenres", get_genres);
    let router = route_pair!(router, "/getSongsByGenre", get_songs_by_genre);
    let router = route_pair!(router, "/search3", search3);

    let router = route_pair!(router, "/setRating", set_rating);
    let router = route_pair!(router, "/star", star);
    let router = route_pair!(router, "/unstar", unstar);
    let router = route_pair!(router, "/getStarred2", get_starred2);
    let router = route_pair!(router, "/scrobble", scrobble);

    let router = route_pair!(router, "/getPlaylists", get_playlists);
    let router = route_pair!(router, "/getPlaylist", get_playlist);
    let router = route_pair!(router, "/getLyricsBySongId", get_lyrics_by_song_id);

    let router = route_pair!(router, "/getScanStatus", get_scan_status);
    let router = route_pair!(router, "/startScan", start_scan);

    let router = route_pair!(router, "/getCoverArt", get_cover_art);
    let router = route_pair!(router, "/download", download);
    route_pair!(router, "/stream", stream)
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod tests {
    use super::*;
    use crate::md5;
    use crate::test_support::TestApp;
    use axum::body::{to_bytes, Body};
    use axum::http::Request;
    use serde_json::Value as JsonValue;
    use tower::ServiceExt;

    /// 起一个 `Router` 并打一次 GET，返回 (HTTP 状态, 解析后的 body)。
    async fn call(app: &TestApp, uri: &str) -> (StatusCode, JsonValue) {
        let response = app
            .router
            .clone()
            .oneshot(Request::builder().uri(uri).body(Body::empty()).unwrap())
            .await
            .unwrap();
        let status = response.status();
        let bytes = to_bytes(response.into_body(), 1 << 20).await.unwrap();
        let body = serde_json::from_slice(&bytes).unwrap_or(JsonValue::Null);
        (status, body)
    }

    /// 打一个 `/rest` 接口（带上通过明文密码认证的参数；`for_tests` 打开了明文认证）。
    async fn rest(app: &TestApp, endpoint: &str) -> (StatusCode, JsonValue) {
        call(app, &app.rest_uri(endpoint, "")).await
    }

    /// 取 `subsonic-response` 外壳。
    fn payload(body: &JsonValue) -> &JsonValue {
        &body["subsonic-response"]
    }

    #[tokio::test]
    async fn ping_succeeds_with_valid_credentials() {
        let app = crate::test_support::test_app("os-ping");
        let (status, body) = rest(&app, "ping").await;
        assert_eq!(status, StatusCode::OK);
        assert_eq!(payload(&body)["status"], "ok");
        assert_eq!(payload(&body)["version"], API_VERSION);
        assert_eq!(payload(&body)["type"], "lekis");
        assert_eq!(payload(&body)["openSubsonic"], true);
    }

    #[tokio::test]
    async fn view_suffix_is_registered_for_every_endpoint() {
        let app = crate::test_support::test_app("os-view");
        let (status, body) = rest(&app, "ping.view").await;
        assert_eq!(status, StatusCode::OK);
        assert_eq!(payload(&body)["status"], "ok");

        // 抽查两个真正干活的接口。
        let (status, _) = rest(&app, "getLicense.view").await;
        assert_eq!(status, StatusCode::OK);
        let (status, _) = rest(&app, "getScanStatus.view").await;
        assert_eq!(status, StatusCode::OK);
    }

    #[tokio::test]
    async fn missing_credentials_fail_with_http_200_and_code_10() {
        let app = crate::test_support::test_app("os-noauth");
        let (status, body) = call(&app, "/rest/ping?c=test&v=1.16.1&f=json").await;
        // Subsonic 协议：错误也是 HTTP 200。
        assert_eq!(status, StatusCode::OK);
        assert_eq!(payload(&body)["status"], "failed");
        assert_eq!(payload(&body)["error"]["code"], 10);
    }

    #[tokio::test]
    async fn wrong_token_fails_with_code_40() {
        let app = crate::test_support::test_app("os-badtoken");
        let uri =
            "/rest/ping?u=admin&t=deadbeefdeadbeefdeadbeefdeadbeef&s=abc&v=1.16.1&c=test&f=json";
        let (status, body) = call(&app, uri).await;
        assert_eq!(status, StatusCode::OK);
        assert_eq!(payload(&body)["status"], "failed");
        assert_eq!(payload(&body)["error"]["code"], 40);
    }

    #[tokio::test]
    async fn token_authentication_works() {
        let app = crate::test_support::test_app("os-token");
        let salt = "s4lt";
        let password = app.auth.subsonic_password();
        let hash = md5::hex_digest(format!("{password}{salt}").as_bytes());
        let uri = format!("/rest/ping?u=admin&t={hash}&s={salt}&v=1.16.1&c=test&f=json");
        let (status, body) = call(&app, &uri).await;
        assert_eq!(status, StatusCode::OK);
        assert_eq!(payload(&body)["status"], "ok");
    }

    #[tokio::test]
    async fn api_key_authentication_works() {
        let app = crate::test_support::test_app("os-apikey");
        let token = app.auth.api_token().to_string();
        let uri = format!("/rest/ping?apiKey={token}&v=1.16.1&c=test&f=json");
        let (_, body) = call(&app, &uri).await;
        assert_eq!(payload(&body)["status"], "ok");
    }

    #[tokio::test]
    async fn unknown_endpoint_is_404_without_requiring_auth() {
        // 认证是 `route_layer`，只包已注册的路由；未注册的路径应当干净地 404，
        // 而不是先被认证中间件拦成 200 + failed。
        let app = crate::test_support::test_app("os-404");
        let (status, _) = call(&app, "/rest/thisEndpointDoesNotExist").await;
        assert_eq!(status, StatusCode::NOT_FOUND);
    }

    #[tokio::test]
    async fn get_license_is_always_valid() {
        let app = crate::test_support::test_app("os-license");
        let (_, body) = rest(&app, "getLicense").await;
        assert_eq!(payload(&body)["license"]["valid"], true);
    }

    #[tokio::test]
    async fn get_user_reports_the_configured_username() {
        let app = crate::test_support::test_app("os-user");
        let (_, body) = rest(&app, "getUser").await;
        let user = &payload(&body)["user"];
        assert_eq!(user["username"], "admin");
        assert_eq!(user["streamRole"], true);
        assert_eq!(user["downloadRole"], true);
        assert_eq!(user["coverArtRole"], true);
        assert_eq!(user["scrobblingEnabled"], true);
        assert_eq!(user["playlistRole"], true);
        assert_eq!(user["uploadRole"], false);
        assert_eq!(user["jukeboxRole"], false);
        assert_eq!(user["shareRole"], false);
    }

    #[tokio::test]
    async fn empty_library_still_returns_well_formed_payloads() {
        let app = crate::test_support::test_app("os-empty");

        let (_, body_json) = rest(&app, "getMusicFolders").await;
        assert_eq!(
            payload(&body_json)["musicFolders"]["musicFolder"],
            json!([])
        );

        let (_, body_json) = rest(&app, "getArtists").await;
        assert_eq!(payload(&body_json)["artists"]["index"], json!([]));

        let (_, body_json) = rest(&app, "getAlbumList2?type=newest").await;
        assert_eq!(payload(&body_json)["albumList2"]["album"], json!([]));

        let (_, body_json) = rest(&app, "search3?query=jay").await;
        assert_eq!(payload(&body_json)["searchResult3"]["song"], json!([]));

        let (_, body_json) = rest(&app, "getGenres").await;
        assert_eq!(payload(&body_json)["genres"]["genre"], json!([]));

        let (_, body_json) = rest(&app, "getPlaylists").await;
        assert_eq!(payload(&body_json)["playlists"]["playlist"], json!([]));

        let (_, body_json) = rest(&app, "getStarred2").await;
        assert_eq!(payload(&body_json)["starred2"]["song"], json!([]));
    }

    #[tokio::test]
    async fn empty_search_query_short_circuits() {
        let app = crate::test_support::test_app("os-emptysearch");
        let (status, body) = rest(&app, "search3?query=").await;
        assert_eq!(status, StatusCode::OK);
        assert_eq!(payload(&body)["status"], "ok");
        assert_eq!(payload(&body)["searchResult3"]["artist"], json!([]));
    }

    #[tokio::test]
    async fn scan_status_reports_idle() {
        let app = crate::test_support::test_app("os-scan");
        let (_, body) = rest(&app, "getScanStatus").await;
        assert_eq!(payload(&body)["scanStatus"]["scanning"], false);
        assert_eq!(payload(&body)["scanStatus"]["count"], 0);

        // 没有配置音源时 `startScan` 也是成功的（只是没扫任何东西）。
        let (status, body) = rest(&app, "startScan").await;
        assert_eq!(status, StatusCode::OK);
        assert_eq!(payload(&body)["status"], "ok");
        assert_eq!(payload(&body)["scanStatus"]["scanning"], false);
    }

    #[tokio::test]
    async fn missing_required_parameter_is_code_10() {
        let app = crate::test_support::test_app("os-noparam");
        for endpoint in ["getAlbum", "getArtist", "getSong", "getCoverArt"] {
            let (status, body) = rest(&app, endpoint).await;
            assert_eq!(status, StatusCode::OK, "{endpoint} 的错误也是 HTTP 200");
            assert_eq!(payload(&body)["status"], "failed", "{endpoint}");
            assert_eq!(payload(&body)["error"]["code"], 10, "{endpoint} 缺少 id");
        }
    }
    #[tokio::test]
    async fn nonexistent_entities_are_code_70() {
        let app = crate::test_support::test_app("os-notfound");
        for endpoint in ["getAlbum?id=9999", "getArtist?id=9999", "getSong?id=9999"] {
            let (status, body) = rest(&app, endpoint).await;
            assert_eq!(status, StatusCode::OK);
            assert_eq!(payload(&body)["status"], "failed", "{endpoint}");
            assert_eq!(payload(&body)["error"]["code"], 70, "{endpoint}");
        }
    }

    #[tokio::test]
    async fn star_requires_at_least_one_id() {
        let app = crate::test_support::test_app("os-star");
        let (_, body) = rest(&app, "star").await;
        assert_eq!(payload(&body)["error"]["code"], 10);
        // 给了 id 但曲目不存在 → 70（不是 500）。
        let (_, body) = rest(&app, "star?id=9999").await;
        assert_eq!(payload(&body)["error"]["code"], 70);
        // 不存在的 albumId / artistId 与不存在的曲目一致返回 70。
        let (_, body) = rest(&app, "star?albumId=9999").await;
        assert_eq!(payload(&body)["error"]["code"], 70);
        let (_, body) = rest(&app, "star?artistId=9999").await;
        assert_eq!(payload(&body)["error"]["code"], 70);
    }

    #[tokio::test]
    async fn set_rating_validates_range() {
        let app = crate::test_support::test_app("os-rating");
        let (_, body) = rest(&app, "setRating?id=9999&rating=9").await;
        assert_eq!(payload(&body)["error"]["code"], 10);
        let (_, body) = rest(&app, "setRating?id=9999&rating=3").await;
        assert_eq!(payload(&body)["error"]["code"], 70);
    }

    #[tokio::test]
    async fn scrobble_validates_id() {
        let app = crate::test_support::test_app("os-scrobble");
        let (_, body) = rest(&app, "scrobble").await;
        assert_eq!(payload(&body)["error"]["code"], 10);
        // 现在 scrobble 会真的落一条播放记录，所以曲目不存在就必须报 70，
        // 而不是假装成功（否则客户端以为上报成功，统计里却没有这条）。
        let (_, body) = rest(&app, "scrobble?id=1&submission=true").await;
        assert_eq!(payload(&body)["status"], "failed");
        assert_eq!(payload(&body)["error"]["code"], 70);
        let (_, body) = rest(&app, "scrobble?id=1&submission=false").await;
        assert_eq!(payload(&body)["error"]["code"], 70);
    }

    #[tokio::test]
    async fn unsupported_album_list_type_is_rejected() {
        let app = crate::test_support::test_app("os-badtype");
        let (_, body) = rest(&app, "getAlbumList2?type=nonsense").await;
        assert_eq!(payload(&body)["error"]["code"], 10);
        // 知道但不支持的维度给空列表 + note，不报错。
        let (_, body) = rest(&app, "getAlbumList2?type=starred").await;
        assert_eq!(payload(&body)["status"], "ok");
        assert_eq!(payload(&body)["albumList2"]["album"], json!([]));
    }

    #[tokio::test]
    async fn get_playlist_and_get_playlists_hit_the_core() {
        let app = crate::test_support::test_app("os-playlist");
        // 空库里没有歌单：列表是空的，详情是不存在（70），都不是 500 / 60。
        let (status, body) = rest(&app, "getPlaylists").await;
        assert_eq!(status, StatusCode::OK);
        assert_eq!(payload(&body)["status"], "ok");
        assert_eq!(payload(&body)["playlists"]["playlist"], json!([]));

        let (status, body) = rest(&app, "getPlaylist?id=1").await;
        assert_eq!(status, StatusCode::OK);
        assert_eq!(payload(&body)["status"], "failed");
        assert_eq!(payload(&body)["error"]["code"], 70);
    }

    #[tokio::test]
    async fn lyrics_are_empty_for_existing_songs_only() {
        let app = crate::test_support::test_app("os-lyrics");
        // 曲目不存在 → 70（客户端能把这条记录标坏）。
        let (_, body) = rest(&app, "getLyricsBySongId?id=9999").await;
        assert_eq!(payload(&body)["error"]["code"], 70);
        // 缺少 id → 10。
        let (_, body) = rest(&app, "getLyricsBySongId").await;
        assert_eq!(payload(&body)["error"]["code"], 10);
    }

    #[test]
    fn lrc_timestamps_parse_the_common_variants() {
        assert_eq!(parse_lrc_timestamp("00:01"), Some(1_000));
        assert_eq!(parse_lrc_timestamp("01:02.5"), Some(62_500));
        assert_eq!(parse_lrc_timestamp("01:02.50"), Some(62_500));
        assert_eq!(parse_lrc_timestamp("01:02.500"), Some(62_500));
        // 有的实现用 `:` 分隔小数。
        assert_eq!(parse_lrc_timestamp("00:03:25"), Some(3_250));
        assert_eq!(parse_lrc_timestamp("10:00"), Some(600_000));
        // 秒必须 < 60，小数最多 3 位。
        assert_eq!(parse_lrc_timestamp("00:60"), None);
        assert_eq!(parse_lrc_timestamp("00:01.5000"), None);
        // 元信息标签不是时间。
        assert_eq!(parse_lrc_timestamp("ar:周杰伦"), None);
        assert_eq!(parse_lrc_timestamp(""), None);
    }

    #[test]
    fn structured_lyrics_parses_lrc_timelines() {
        let lyrics = lekis_types::Lyrics {
            format: lekis_types::LyricsFormat::Lrc,
            content: "[ar:周杰伦]\n[00:01.00]第一行\n[00:05.50][00:10.00]副歌\n\n".into(),
            source: "test".into(),
            offset_ms: 0,
            confidence: 1.0,
        };
        let value = structured_lyrics(&lyrics);
        assert_eq!(value["synced"], true);
        let lines = value["line"].as_array().unwrap();
        // `[ar:...]` 是元信息，丢掉；多标签的一行展开成多行。
        assert_eq!(lines.len(), 3);
        assert_eq!(lines[0]["start"], 1_000);
        assert_eq!(lines[0]["value"], "第一行");
        assert_eq!(lines[1]["start"], 5_500);
        assert_eq!(lines[2]["start"], 10_000);
        assert_eq!(lines[2]["value"], "副歌");
    }

    #[test]
    fn structured_lyrics_offsets_and_plain_text() {
        let shifted = lekis_types::Lyrics {
            format: lekis_types::LyricsFormat::Lrc,
            content: "[00:00.20]早".into(),
            source: "test".into(),
            offset_ms: -500,
            confidence: 1.0,
        };
        // 负偏移被夹到 0（Subsonic 的 `start` 不能是负数）。
        assert_eq!(structured_lyrics(&shifted)["line"][0]["start"], 0);

        let plain = lekis_types::Lyrics {
            format: lekis_types::LyricsFormat::Plain,
            content: "第一行\n\n第二行\n".into(),
            source: "test".into(),
            offset_ms: 0,
            confidence: 1.0,
        };
        let value = structured_lyrics(&plain);
        assert_eq!(value["synced"], false);
        let lines = value["line"].as_array().unwrap();
        assert_eq!(lines.len(), 2, "空行要丢掉");
        assert!(lines[0].get("start").is_none(), "纯文本没有时间轴");
    }

    #[test]
    fn cover_art_ids_are_namespaced() {
        assert!(matches!(
            parse_cover_art_id("t12"),
            Ok(CoverArtRef::Track(lekis_types::TrackId(12)))
        ));
        // 裸数字当成曲目（兼容手填的客户端）。
        assert!(matches!(
            parse_cover_art_id("7"),
            Ok(CoverArtRef::Track(lekis_types::TrackId(7)))
        ));
        assert!(matches!(
            parse_cover_art_id("a3"),
            Ok(CoverArtRef::Album(lekis_types::AlbumId(3)))
        ));
        assert!(matches!(
            parse_cover_art_id("ar5"),
            Ok(CoverArtRef::Artist(lekis_types::ArtistId(5)))
        ));
        assert!(matches!(
            parse_cover_art_id("aw7"),
            Ok(CoverArtRef::Artwork(lekis_types::ArtworkId(7)))
        ));
        assert!(matches!(
            parse_cover_art_id("pl9"),
            Ok(CoverArtRef::Playlist(lekis_types::PlaylistId(9)))
        ));
        assert!(parse_cover_art_id("t").is_err());
        assert!(parse_cover_art_id("a").is_err());
        assert!(parse_cover_art_id("ar").is_err());
        assert!(parse_cover_art_id("aw").is_err());
        assert!(parse_cover_art_id("pl").is_err());
        assert!(parse_cover_art_id("t12x").is_err());
        // 曲目、专辑、艺人与歌单封面用不同前缀，所以 id 不会撞车。
        assert_eq!(cover_art_track(lekis_types::TrackId(1)), "t1");
        assert_eq!(cover_art_album(lekis_types::AlbumId(1)), "a1");
        assert_eq!(cover_art_artist(lekis_types::ArtistId(1)), "ar1");
        assert_eq!(cover_art_artwork(lekis_types::ArtworkId(1)), "aw1");
    }

    #[tokio::test]
    async fn cover_art_and_stream_are_not_500() {
        let app = crate::test_support::test_app("os-media");
        // 封面：曲目不存在 → 真 404 + 70（浏览器会把响应体当图片渲染，
        // 200 + JSON 会被当成坏图反复重试）。
        let (status, body) = rest(&app, "getCoverArt?id=t1").await;
        assert_eq!(status, StatusCode::NOT_FOUND);
        assert_eq!(payload(&body)["error"]["code"], 70);

        // 非法的封面 id → 200 + 10（参数错误，不是资源不存在）。
        let (status, body) = rest(&app, "getCoverArt?id=t12x").await;
        assert_eq!(status, StatusCode::OK);
        assert_eq!(payload(&body)["error"]["code"], 10);

        // 音频流：不存在的曲目先回 70。
        let (status, body) = rest(&app, "stream?id=9999").await;
        assert_eq!(status, StatusCode::OK, "不存在的曲目先回 70");
        assert_eq!(payload(&body)["error"]["code"], 70);
    }

    #[test]
    fn byte_range_parser_handles_open_closed_suffix_and_invalid() {
        assert_eq!(parse_byte_range("bytes=0-9", 100), Ok((0, 9)));
        assert_eq!(parse_byte_range("bytes=90-999", 100), Ok((90, 99)));
        assert_eq!(parse_byte_range("bytes=50-", 100), Ok((50, 99)));
        assert_eq!(parse_byte_range("bytes=-10", 100), Ok((90, 99)));
        assert!(parse_byte_range("bytes=100-110", 100).is_err());
        assert!(parse_byte_range("bytes=20-10", 100).is_err());
        assert!(parse_byte_range("bytes=0-1,2-3", 100).is_err());
        assert!(parse_byte_range("bytes=0-0", 0).is_err());
    }

    #[tokio::test]
    async fn post_form_urlencoded_works_for_auth_and_params() {
        let app = crate::test_support::test_app("os-post-form");
        let form = format!(
            "u=admin&p={}&v=1.16.1&c=test&f=json",
            app.auth.subsonic_password()
        );
        let resp = app
            .router
            .clone()
            .oneshot(
                Request::builder()
                    .method("POST")
                    .uri("/rest/ping.view")
                    .header(header::CONTENT_TYPE, "application/x-www-form-urlencoded")
                    .body(Body::from(form))
                    .unwrap(),
            )
            .await
            .unwrap();
        assert_eq!(resp.status(), StatusCode::OK);
        let bytes = to_bytes(resp.into_body(), 1 << 20).await.unwrap();
        let body: JsonValue = serde_json::from_slice(&bytes).unwrap();
        assert_eq!(payload(&body)["status"], "ok");
    }

    #[tokio::test]
    async fn stream_and_download_serve_full_and_range_responses() {
        let app = crate::test_support::test_app("os-stream-range");
        let music = app.root.join("music");
        std::fs::create_dir_all(&music).unwrap();
        let audio_bytes = b"0123456789abcdefghijklmnopqrstuvwxyz";
        std::fs::write(music.join("demo.mp3"), audio_bytes).unwrap();

        let source_id = app
            .core
            .add_source(lekis_types::SourceConfig {
                id: None,
                kind: lekis_types::SourceKind::Local,
                name: "local".into(),
                addresses: vec![music.to_string_lossy().into_owned()],
                root_path: String::new(),
                credential_ref: None,
                options: Default::default(),
                enabled: true,
            })
            .await
            .unwrap();
        app.core.start_scan(source_id).await.unwrap();
        let mut tracks = Vec::new();
        for _ in 0..40 {
            tracks = app
                .core
                .list_tracks(lekis_types::TrackQuery {
                    sort: TrackSort::Title,
                    offset: 0,
                    limit: 10,
                })
                .await
                .unwrap();
            if !tracks.is_empty() {
                break;
            }
            tokio::time::sleep(std::time::Duration::from_millis(50)).await;
        }
        let id = tracks[0].id.0;

        // 200 完整流
        let resp = app
            .router
            .clone()
            .oneshot(
                Request::builder()
                    .uri(app.rest_uri(&format!("stream?id={id}"), ""))
                    .body(Body::empty())
                    .unwrap(),
            )
            .await
            .unwrap();
        assert_eq!(resp.status(), StatusCode::OK);
        assert_eq!(resp.headers()[header::ACCEPT_RANGES], "bytes");
        assert_eq!(resp.headers()[header::CONTENT_TYPE], "audio/mpeg");
        let full = to_bytes(resp.into_body(), 1 << 20).await.unwrap();
        assert_eq!(&full[..], audio_bytes);

        // 206 Range 片段
        let resp = app
            .router
            .clone()
            .oneshot(
                Request::builder()
                    .uri(app.rest_uri(&format!("stream?id={id}"), ""))
                    .header(header::RANGE, "bytes=10-19")
                    .body(Body::empty())
                    .unwrap(),
            )
            .await
            .unwrap();
        assert_eq!(resp.status(), StatusCode::PARTIAL_CONTENT);
        assert_eq!(
            resp.headers()[header::CONTENT_RANGE],
            format!("bytes 10-19/{}", audio_bytes.len())
        );
        let part = to_bytes(resp.into_body(), 1 << 20).await.unwrap();
        assert_eq!(&part[..], b"abcdefghij");

        // 416 越界 Range
        let resp = app
            .router
            .clone()
            .oneshot(
                Request::builder()
                    .uri(app.rest_uri(&format!("stream?id={id}"), ""))
                    .header(header::RANGE, "bytes=999-")
                    .body(Body::empty())
                    .unwrap(),
            )
            .await
            .unwrap();
        assert_eq!(resp.status(), StatusCode::RANGE_NOT_SATISFIABLE);

        // download 带 Content-Disposition
        let resp = app
            .router
            .clone()
            .oneshot(
                Request::builder()
                    .uri(app.rest_uri(&format!("download?id={id}"), ""))
                    .body(Body::empty())
                    .unwrap(),
            )
            .await
            .unwrap();
        assert_eq!(resp.status(), StatusCode::OK);
        let cd = resp.headers()[header::CONTENT_DISPOSITION]
            .to_str()
            .unwrap();
        assert!(cd.contains("demo.mp3"));
        assert!(cd.contains("filename*=UTF-8''demo.mp3"));

        // Non-ASCII filename must return 200 OK with RFC 5987 Content-Disposition (not HTTP 500).
        let cjk_cd = content_disposition_attachment("周杰伦 - 晴天.flac");
        assert!(HeaderValue::from_str(&cjk_cd).is_ok());
        assert!(cjk_cd.contains("filename*=UTF-8''"));
        assert!(cjk_cd.contains(".flac"));

        // POST form body with raw spaces and UTF-8 must authenticate and reach search3 cleanly.
        let form = format!(
            "u=admin&p={}&v=1.16.1&c=test&f=json&query=周杰伦 晴天",
            app.auth.subsonic_password()
        );
        let post_resp = app
            .router
            .clone()
            .oneshot(
                Request::builder()
                    .method("POST")
                    .uri("/rest/search3.view")
                    .header(header::CONTENT_TYPE, "application/x-www-form-urlencoded")
                    .body(Body::from(form))
                    .unwrap(),
            )
            .await
            .unwrap();
        assert_eq!(post_resp.status(), StatusCode::OK);
        let post_bytes = to_bytes(post_resp.into_body(), 1 << 20).await.unwrap();
        let post_json: JsonValue = serde_json::from_slice(&post_bytes).unwrap();
        assert_eq!(payload(&post_json)["status"], "ok");
    }

    #[test]
    fn requested_width_is_tolerant() {
        assert_eq!(requested_width(&Params::parse("size=0")), None);
        assert_eq!(requested_width(&Params::parse("size=320")), Some(320));
        assert_eq!(requested_width(&Params::parse("size=abc")), None);
        assert_eq!(requested_width(&Params::parse("")), None);
    }
    #[tokio::test]
    async fn tolerant_to_unknown_parameters() {
        let app = crate::test_support::test_app("os-tolerant");
        // 客户端会塞一大堆我们不看的东西。
        let uri = app.rest_uri(
            "ping",
            "c=jellyfin-subsonic&v=1.16.1&f=json&callback=cb&_=1700000000000&format=raw",
        );
        let (status, body) = call(&app, &uri).await;
        assert_eq!(status, StatusCode::OK);
        assert_eq!(payload(&body)["status"], "ok");
    }

    #[test]
    fn index_letters_group_non_ascii_and_symbols() {
        assert_eq!(index_letter("Beatles"), "B");
        assert_eq!(index_letter("  abbey road"), "A");
        // CJK 和其它非 ASCII 首字符归到 `#`（Subsonic 客户端能接受）。
        assert_eq!(index_letter("《无与伦比》"), "#");
        assert_eq!(index_letter("周杰伦"), "#");
        assert_eq!(index_letter(""), "#");
        assert_eq!(index_letter("123"), "#");
    }

    #[test]
    fn error_codes_follow_the_subsonic_table() {
        assert_eq!(subsonic_code(ErrorCode::InvalidArgument), 10);
        assert_eq!(subsonic_code(ErrorCode::Auth), 40);
        assert_eq!(subsonic_code(ErrorCode::PermissionDenied), 50);
        assert_eq!(subsonic_code(ErrorCode::NotImplemented), 60);
        assert_eq!(subsonic_code(ErrorCode::Unsupported), 60);
        assert_eq!(subsonic_code(ErrorCode::NotFound), 70);
        assert_eq!(subsonic_code(ErrorCode::Internal), 0);
    }

    #[test]
    fn paging_is_clamped_to_the_library_limits() {
        let params = Params::parse("size=0");
        assert_eq!(Paging::new(&params, 10).size, 10);
        let params = Params::parse("size=-5");
        assert_eq!(Paging::new(&params, 10).size, 10);
        let params = Params::parse("size=99999");
        assert_eq!(Paging::new(&params, 10).size, MAX_PAGE);
        let params = Params::parse("size=25&offset=50");
        let paging = Paging::new(&params, 10);
        assert_eq!((paging.size, paging.offset), (25, 50));
    }

    #[test]
    fn songs_omit_absent_fields_instead_of_emitting_null() {
        let row = TrackRow {
            id: lekis_types::TrackId(7),
            title: "夜曲".into(),
            artist_line: "周杰伦".into(),
            album_title: None,
            duration_ms: 226_000,
            artwork_id: None,
            quality_badge: None,
            loved: false,
            is_local: false,
        };
        let value = song(&row, None);
        assert_eq!(value["id"], "7");
        assert_eq!(value["duration"], 226);
        assert_eq!(value["artist"], "周杰伦");
        assert!(value.get("album").is_none(), "没有专辑就不要写 null");
        assert!(value.get("coverArt").is_none());
        assert!(value.get("starred").is_none());
    }

    #[test]
    fn transcode_plan_respects_format_max_bitrate_and_raw_bypass() {
        assert_eq!(
            select_transcode_plan(&Params::parse("id=1"), Some(&Codec::Flac), false),
            None
        );
        assert_eq!(
            select_transcode_plan(
                &Params::parse("id=1&maxBitRate=128&format=raw"),
                Some(&Codec::Flac),
                false
            ),
            None
        );
        assert_eq!(
            select_transcode_plan(
                &Params::parse("id=1&maxBitRate=128"),
                Some(&Codec::Flac),
                true
            ),
            None,
            "download attachment never transcodes"
        );
        let mp3 = select_transcode_plan(
            &Params::parse("id=1&maxBitRate=128"),
            Some(&Codec::Flac),
            false,
        )
        .unwrap();
        assert_eq!(mp3.ffmpeg_codec, "libmp3lame");
        assert_eq!(mp3.content_type, "audio/mpeg");
        assert_eq!(mp3.bitrate_kbps, Some(128));

        let opus = select_transcode_plan(
            &Params::parse("id=1&format=opus&maxBitRate=96"),
            Some(&Codec::Flac),
            false,
        )
        .unwrap();
        assert_eq!(opus.ffmpeg_codec, "libopus");
        assert_eq!(opus.content_type, "audio/ogg");
        assert_eq!(opus.bitrate_kbps, Some(96));

        let flac =
            select_transcode_plan(&Params::parse("id=1&format=flac"), Some(&Codec::Mp3), false)
                .unwrap();
        assert_eq!(flac.ffmpeg_codec, "flac");
        assert_eq!(flac.bitrate_kbps, None);
    }

    #[tokio::test]
    async fn random_songs_album_lists_entity_starring_artist_info_and_last_modified_work() {
        let app = crate::test_support::test_app("os-full-gaps");
        // Seed SQLite directly with two artists, two albums, shared genre, artwork and tracks.
        let conn = Connection::open(app.root.join("data").join("library.sqlite")).unwrap();
        conn.execute_batch(
            "INSERT INTO artwork(id, hash, source, width, height, created_at) VALUES (1, 'deadbeef', 'embedded', 512, 512, 1700000000000);
             INSERT INTO artist(id, name, sort_name, name_norm, artwork_id) VALUES
                (1, 'Luna', 'Luna', 'luna', 1),
                (2, 'Sol', 'Sol', 'sol', NULL);
             INSERT INTO album(id, title, title_norm, artist_line, artist_norm, year, artwork_id, created_at) VALUES
                (1, 'Moonlight', 'moonlight', 'Luna', 'luna', 2022, 1, 1700000001000),
                (2, 'Sunlight', 'sunlight', 'Sol', 'sol', 2024, NULL, 1700000002000);
             INSERT INTO album_artist(album_id, artist_id, position) VALUES (1, 1, 0), (2, 2, 0);
             INSERT INTO track(id, uid, title, title_sort_key, artist_line, album_id, year, duration_ms, artwork_id, created_at, updated_at) VALUES
                (1, 'uid-1', 'Nocturne', 'nocturne', 'Luna', 1, 2022, 200000, 1, 1700000001000, 1700000005000),
                (2, 'uid-2', 'Eclipse', 'eclipse', 'Luna', 1, 2022, 180000, 1, 1700000001500, 1700000006000),
                (3, 'uid-3', 'Daybreak', 'daybreak', 'Sol', 2, 2024, 210000, NULL, 1700000002000, 1700000007000);
             INSERT INTO track_artist(track_id, artist_id, role, position) VALUES
                (1, 1, 'artist', 0), (2, 1, 'artist', 0), (3, 2, 'artist', 0);
             INSERT INTO genre(id, name) VALUES (1, 'Ambient');
             INSERT INTO track_genre(track_id, genre_id) VALUES (1, 1), (2, 1), (3, 1);",
        )
        .unwrap();
        drop(conn);

        // Real lastModified timestamp instead of 0.
        let (_, indexes) = rest(&app, "getIndexes").await;
        assert_eq!(
            payload(&indexes)["indexes"]["lastModified"],
            1700000007000i64
        );

        // Real getRandomSongs with optional year / genre filter.
        let (_, rand_all) = rest(&app, "getRandomSongs?size=10").await;
        assert_eq!(
            payload(&rand_all)["randomSongs"]["song"]
                .as_array()
                .unwrap()
                .len(),
            3
        );
        let (_, rand_2024) = rest(
            &app,
            "getRandomSongs?size=10&fromYear=2024&toYear=2024&genre=Ambient",
        )
        .await;
        let songs_2024 = payload(&rand_2024)["randomSongs"]["song"]
            .as_array()
            .unwrap();
        assert_eq!(songs_2024.len(), 1);
        assert_eq!(songs_2024[0]["title"], "Daybreak");

        // Star album 1 and artist 2, then verify getStarred2 & getAlbumList2?type=starred.
        let (_, star_res) = rest(&app, "star?albumId=1&artistId=2").await;
        assert_eq!(payload(&star_res)["status"], "ok");

        let (_, starred2) = rest(&app, "getStarred2").await;
        let st_albums = payload(&starred2)["starred2"]["album"].as_array().unwrap();
        let st_artists = payload(&starred2)["starred2"]["artist"].as_array().unwrap();
        assert_eq!(st_albums.len(), 1);
        assert_eq!(st_albums[0]["id"], "1");
        assert!(st_albums[0].get("starred").is_some());
        assert_eq!(st_artists.len(), 1);
        assert_eq!(st_artists[0]["id"], "2");
        assert!(st_artists[0].get("starred").is_some());

        let (_, starred_list) = rest(&app, "getAlbumList2?type=starred").await;
        assert_eq!(payload(&starred_list)["albumList2"]["album"][0]["id"], "1");

        // Unstar album 1 and verify removal.
        let (_, unstar_res) = rest(&app, "unstar?albumId=1").await;
        assert_eq!(payload(&unstar_res)["status"], "ok");
        let (_, starred_after) = rest(&app, "getAlbumList2?type=starred").await;
        assert_eq!(payload(&starred_after)["albumList2"]["album"], json!([]));

        // Rate track 3 (album 2) higher than track 1 (album 1) -> highest puts album 2 first.
        let (_, _) = rest(&app, "setRating?id=1&rating=2").await;
        let (_, _) = rest(&app, "setRating?id=3&rating=5").await;
        let (_, highest) = rest(&app, "getAlbumList2?type=highest").await;
        let hi_albums = payload(&highest)["albumList2"]["album"].as_array().unwrap();
        assert_eq!(hi_albums.len(), 2);
        assert_eq!(hi_albums[0]["id"], "2");
        assert_eq!(hi_albums[1]["id"], "1");

        // byYear, byGenre, and random album lists.
        let (_, by_year) = rest(&app, "getAlbumList2?type=byYear&fromYear=2023&toYear=2025").await;
        assert_eq!(
            payload(&by_year)["albumList2"]["album"]
                .as_array()
                .unwrap()
                .len(),
            1
        );
        assert_eq!(payload(&by_year)["albumList2"]["album"][0]["id"], "2");

        let (_, by_genre) = rest(&app, "getAlbumList2?type=byGenre&genre=Ambient").await;
        assert_eq!(
            payload(&by_genre)["albumList2"]["album"]
                .as_array()
                .unwrap()
                .len(),
            2
        );

        let (_, random_albums) = rest(&app, "getAlbumList2?type=random&size=2").await;
        assert_eq!(
            payload(&random_albums)["albumList2"]["album"]
                .as_array()
                .unwrap()
                .len(),
            2
        );

        // Artist coverArt & getArtistInfo2 (local bio, coverArt URLs, similar artist).
        let (_, art1) = rest(&app, "getArtist?id=1").await;
        assert_eq!(payload(&art1)["artist"]["coverArt"], "ar1");

        let (_, info1) = rest(&app, "getArtistInfo2?id=1").await;
        let info = &payload(&info1)["artistInfo2"];
        assert!(info["biography"].as_str().unwrap().contains("Ambient"));
        assert!(info["biography"].as_str().unwrap().contains("2022"));
        assert_eq!(info["largeImageUrl"], "/rest/getCoverArt?id=ar1&size=1024");
        let similar = info["similarArtist"].as_array().unwrap();
        assert_eq!(similar.len(), 1);
        assert_eq!(similar[0]["name"], "Sol");
    }
}
