//! 歌单（PL-01、PL-05）。
//!
//! 表结构见 `migrations/0001_init.sql` 的 `playlist` / `playlist_item`，这里只做读写，不建表：
//! - 歌单用 `uid`（UUIDv7 文本形式）跨设备标识，本机自增 `id` 只在本地有意义；
//! - 条目顺序由 `position_key` 决定（[`crate::position`] 的分数索引），拖动排序只改一条，
//!   多台设备同时改也不会把整个列表重排；
//! - 条目按 `track_uid` 引用曲目，找不到对应曲目时显示占位（PL-05），所以
//!   [`Library::playlist_items`] 用 LEFT JOIN，[`PlaylistEntry::track`] 是 `Option<TrackRow>`；
//! - 删除写墓碑（`deleted = 1`）而不是物理删，同步时才知道"这个歌单被删了"。

use crate::db::DbResultExt;
use crate::position::key_between;
use crate::tracks::{map_track_row, TRACK_ROW_COLUMNS};
use crate::Library;
use lekis_types::{
    now_ms, ArtworkId, LekisError, PlaylistId, Result, TrackQuery, TrackRow, TrackUid,
};
use rusqlite::{params, OptionalExtension, Row, Transaction};

/// 分页上限，和 `TrackQuery::MAX_LIMIT` 保持一致。
const MAX_LIMIT: u32 = TrackQuery::MAX_LIMIT;

const PLAYLIST_COLUMNS: &str = "p.id, p.uid, p.name, p.kind, p.folder_uid, p.artwork_id,
     (SELECT COUNT(*) FROM playlist_item pi WHERE pi.playlist_id = p.id),
     p.created_at, p.updated_at";

pub(crate) fn check_limit(limit: u32) -> Result<()> {
    if limit == 0 || limit > MAX_LIMIT {
        return Err(LekisError::invalid(format!(
            "limit must be 1..={MAX_LIMIT}"
        )));
    }
    Ok(())
}

/// 歌单类型。
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub enum PlaylistKind {
    /// 普通歌单：条目手动增删、手动排序。
    #[default]
    Static,
    /// 智能歌单：条目由 `rules_json` 里的规则实时求值（求值器尚未实现）。
    Smart,
}

impl PlaylistKind {
    /// 数据库里存的字符串（snake_case）。
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Static => "static",
            Self::Smart => "smart",
        }
    }

    /// 未知值按 `static` 处理（向前兼容：以后加新类型时旧版本不会报错）。
    fn from_db(value: &str) -> Self {
        match value {
            "smart" => Self::Smart,
            _ => Self::Static,
        }
    }
}

/// 歌单文件夹（PL-01）。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PlaylistFolder {
    /// 跨设备稳定 ID。
    pub uid: String,
    /// 显示名称。
    pub name: String,
    /// 排序权重。
    pub sort_order: i32,
    /// 归属该文件夹的歌单数量。
    pub playlist_count: u32,
}

/// 一个歌单。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Playlist {
    /// 本机 ID。
    pub id: PlaylistId,
    /// 跨设备稳定 ID（UUIDv7 文本形式）。
    pub uid: String,
    /// 显示名称。
    pub name: String,
    /// 类型。
    pub kind: PlaylistKind,
    /// 所属文件夹的 `uid`（`None` 表示在根目录）。
    pub folder_uid: Option<String>,
    /// 自定义封面。
    pub artwork_id: Option<ArtworkId>,
    /// 条目数（包括找不到曲目的占位条目）。
    pub track_count: u32,
    /// 创建时间（Unix 毫秒）。
    pub created_at: i64,
    /// 最后修改时间（Unix 毫秒）。
    pub updated_at: i64,
}

/// 歌单里的一个条目（不含曲目信息）。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PlaylistItem {
    /// 条目在歌单内的跨设备稳定唯一 ID（与排序位置键解耦）。
    pub item_uid: String,
    /// 曲目的跨设备稳定 ID。
    pub track_uid: String,
    /// 位置键：按字典序排序就是歌单顺序（同位置键按 `item_uid` 确定性次级排序）。
    pub position_key: String,
    /// 加入时间（Unix 毫秒）。
    pub added_at: i64,
}

/// 按合法页长（`<= TrackQuery::MAX_LIMIT`）分页读取歌单条目的共享迭代器。
///
/// 所有需要读取完整歌单条目的内部路径（服务器歌单拉取/推送、批量解析等）均应复用本迭代器，
/// 严格遵守分页上限，并在任何数据库读取失败时立即返回错误而非静默吞错。
pub struct PlaylistItemPager<'a> {
    library: &'a Library,
    playlist_id: PlaylistId,
    offset: u32,
    page_size: u32,
    done: bool,
}

impl<'a> PlaylistItemPager<'a> {
    /// 创建一个从头开始按最大合法页长分页读取指定歌单的迭代器。
    fn new(library: &'a Library, playlist_id: PlaylistId) -> Self {
        Self {
            library,
            playlist_id,
            offset: 0,
            page_size: MAX_LIMIT,
            done: false,
        }
    }

    /// 读取下一页条目；全部读完时返回 `Ok(None)`，任何错误直接返回给调用方。
    pub async fn next_page(&mut self) -> Result<Option<Vec<PlaylistEntry>>> {
        if self.done {
            return Ok(None);
        }
        let page = self
            .library
            .playlist_items(self.playlist_id, self.offset, self.page_size)
            .await?;
        let got = page.len() as u32;
        if got < self.page_size {
            self.done = true;
        } else {
            self.offset = self
                .offset
                .checked_add(got)
                .ok_or_else(|| LekisError::internal("playlist pagination offset overflow"))?;
        }
        if page.is_empty() {
            Ok(None)
        } else {
            Ok(Some(page))
        }
    }
}

/// 歌单里的一个条目，附带曲目信息（列表页直接渲染用）。
#[derive(Debug, Clone, PartialEq)]
pub struct PlaylistEntry {
    /// 条目本身（位置键、加入时间）。
    pub item: PlaylistItem,
    /// 对应的曲目；资料库里找不到时为 `None`，UI 显示占位（PL-05）。
    pub track: Option<TrackRow>,
}

fn map_playlist_row(r: &Row<'_>) -> rusqlite::Result<Playlist> {
    let kind: String = r.get(3)?;
    Ok(Playlist {
        id: PlaylistId(r.get(0)?),
        uid: r.get(1)?,
        name: r.get(2)?,
        kind: PlaylistKind::from_db(&kind),
        folder_uid: r.get(4)?,
        artwork_id: r.get::<_, Option<i64>>(5)?.map(ArtworkId),
        track_count: r.get::<_, i64>(6)?.max(0) as u32,
        created_at: r.get(7)?,
        updated_at: r.get(8)?,
    })
}

impl Library {
    /// 新建一个普通歌单，返回它的本机 ID。
    ///
    /// `uid` 是跨设备稳定 ID（UUIDv7 文本形式）；传 `None` 时由本机生成一个。
    /// 名字会去掉首尾空白；空名字、或者 `uid` 已被别的歌单（含墓碑）占用时返回
    /// [`LekisError::invalid`]。
    pub async fn create_playlist(&self, name: &str, uid: Option<String>) -> Result<PlaylistId> {
        let name = name.trim().to_string();
        if name.is_empty() {
            return Err(LekisError::invalid("playlist name must not be empty"));
        }
        let uid = uid.unwrap_or_else(new_playlist_uid);
        self.write(move |conn| {
            let tx = conn.transaction().db()?;
            let taken: Option<i64> = tx
                .query_row(
                    "SELECT id FROM playlist WHERE uid = ?1",
                    params![uid],
                    |r| r.get(0),
                )
                .optional()
                .db()?;
            if taken.is_some() {
                // 墓碑行的 uid 也算占用：uid 是跨设备身份，不能复用。
                return Err(LekisError::invalid(format!(
                    "playlist uid {uid} already exists"
                )));
            }
            let now = now_ms();
            tx.execute(
                "INSERT INTO playlist (uid, name, kind, created_at, updated_at)
                 VALUES (?1, ?2, 'static', ?3, ?3)",
                params![uid, name, now],
            )
            .db()?;
            let id = PlaylistId(tx.last_insert_rowid());
            tx.commit().db()?;
            Ok(id)
        })
        .await
    }

    /// 改名。歌单不存在（或已写墓碑）返回 [`LekisError::not_found`]。
    pub async fn rename_playlist(&self, id: PlaylistId, name: &str) -> Result<()> {
        let name = name.trim().to_string();
        if name.is_empty() {
            return Err(LekisError::invalid("playlist name must not be empty"));
        }
        self.write(move |conn| {
            let now = now_ms();
            let n = conn
                .execute(
                    "UPDATE playlist SET name = ?2, updated_at = ?3
                     WHERE id = ?1 AND deleted = 0",
                    params![id.0, name, now],
                )
                .db()?;
            if n == 0 {
                return Err(not_found(id));
            }
            Ok(())
        })
        .await
    }

    /// 设置 / 清除自定义封面。歌单不存在返回 [`LekisError::not_found`]。
    pub async fn set_playlist_artwork(
        &self,
        id: PlaylistId,
        artwork_id: Option<ArtworkId>,
    ) -> Result<()> {
        self.write(move |conn| {
            let now = now_ms();
            let n = conn
                .execute(
                    "UPDATE playlist SET artwork_id = ?2, updated_at = ?3
                     WHERE id = ?1 AND deleted = 0",
                    params![id.0, artwork_id.map(|a| a.0), now],
                )
                .db()?;
            if n == 0 {
                return Err(not_found(id));
            }
            Ok(())
        })
        .await
    }

    /// 删除歌单：写墓碑（`deleted = 1`），条目不物理删。
    ///
    /// 已经删过的歌单再次删除返回 [`LekisError::not_found`] —— 重复删除没有意义，
    /// 让调用方的 bug 早点暴露出来。
    pub async fn delete_playlist(&self, id: PlaylistId) -> Result<()> {
        self.write(move |conn| {
            let now = now_ms();
            let n = conn
                .execute(
                    "UPDATE playlist SET deleted = 1, updated_at = ?2
                     WHERE id = ?1 AND deleted = 0",
                    params![id.0, now],
                )
                .db()?;
            if n == 0 {
                return Err(not_found(id));
            }
            Ok(())
        })
        .await
    }

    /// 列出所有歌单（不含墓碑），按名称排序。
    pub async fn list_playlists(&self) -> Result<Vec<Playlist>> {
        let sql = format!(
            "SELECT {PLAYLIST_COLUMNS} FROM playlist p
             WHERE p.deleted = 0
             ORDER BY p.name COLLATE NOCASE, p.id"
        );
        self.read(move |c| {
            let mut stmt = c.prepare_cached(&sql).db()?;
            let rows = stmt.query_map([], map_playlist_row).db()?;
            rows.collect::<rusqlite::Result<Vec<_>>>().db()
        })
        .await
    }

    /// 取一个歌单。不存在或者已删除返回 [`LekisError::not_found`]。
    pub async fn get_playlist(&self, id: PlaylistId) -> Result<Playlist> {
        let sql =
            format!("SELECT {PLAYLIST_COLUMNS} FROM playlist p WHERE p.id = ?1 AND p.deleted = 0");
        self.read(move |c| {
            c.query_row(&sql, params![id.0], map_playlist_row)
                .optional()
                .db()?
                .ok_or_else(|| not_found(id))
        })
        .await
    }

    /// 分页取歌单条目（按位置键主序、`item_uid` 确定性次序排序），顺带 JOIN 出曲目信息。
    ///
    /// 找不到曲目的条目照样返回，`track` 为 `None`（PL-05 占位）。
    /// `limit` 必须在 `1..=TrackQuery::MAX_LIMIT`，否则返回 [`LekisError::invalid`]。
    pub async fn playlist_items(
        &self,
        id: PlaylistId,
        offset: u32,
        limit: u32,
    ) -> Result<Vec<PlaylistEntry>> {
        check_limit(limit)?;
        let sql = format!(
            "SELECT {TRACK_ROW_COLUMNS}, pi.item_uid, pi.track_uid, pi.position_key, pi.added_at
             FROM playlist_item pi
             LEFT JOIN track t ON t.uid = pi.track_uid
             LEFT JOIN album a ON a.id = t.album_id
             LEFT JOIN user_state u ON u.track_uid = t.uid
             WHERE pi.playlist_id = ?1
             ORDER BY pi.position_key, pi.item_uid
             LIMIT ?2 OFFSET ?3"
        );
        self.read(move |c| {
            ensure_playlist(c, id)?;
            let mut stmt = c.prepare_cached(&sql).db()?;
            let rows = stmt
                .query_map(params![id.0, limit, offset], |r| {
                    // 第 0 列是 t.id：LEFT JOIN 没命中时是 NULL。
                    let track_id: Option<i64> = r.get(0)?;
                    let item = PlaylistItem {
                        item_uid: r.get(11)?,
                        track_uid: r.get(12)?,
                        position_key: r.get(13)?,
                        added_at: r.get(14)?,
                    };
                    let track = match track_id {
                        Some(_) => Some(map_track_row(r)?),
                        None => None,
                    };
                    Ok(PlaylistEntry { item, track })
                })
                .db()?;
            rows.collect::<rusqlite::Result<Vec<_>>>().db()
        })
        .await
    }

    /// 返回按合法页长（`<= TrackQuery::MAX_LIMIT`）分页遍历歌单条目的共享迭代器。
    pub fn playlist_item_pager(&self, id: PlaylistId) -> PlaylistItemPager<'_> {
        PlaylistItemPager::new(self, id)
    }

    /// 通过共享分页迭代器完整读取歌单全部条目；任何读取错误都会直接返回，绝不静默吞错。
    pub async fn all_playlist_items(&self, id: PlaylistId) -> Result<Vec<PlaylistEntry>> {
        let mut pager = self.playlist_item_pager(id);
        let mut all = Vec::new();
        while let Some(page) = pager.next_page().await? {
            all.extend(page);
        }
        Ok(all)
    }

    /// 往歌单里加一首歌，返回新条目的位置键。
    ///
    /// `before_key` 是插入点**前**一个条目的位置键，`after_key` 是**后**一个条目的位置键：
    /// - 都为 `None`：追加到末尾（先查当前最后一个键，再生成一个更大的）；
    /// - 只有 `after_key`：插到最前面；
    /// - 只有 `before_key`：插到它后面；
    /// - 都有：夹在两者之间。
    ///
    /// 歌单不存在（或已删除）返回 [`LekisError::not_found`]。
    pub async fn add_to_playlist(
        &self,
        id: PlaylistId,
        track_uid: TrackUid,
        before_key: Option<&str>,
        after_key: Option<&str>,
    ) -> Result<String> {
        let item = self
            .add_to_playlist_inner(
                id,
                track_uid,
                before_key,
                after_key,
                None::<fn(&str, &PlaylistItem) -> Result<(String, String)>>,
            )
            .await?;
        Ok(item.position_key)
    }

    /// 往歌单里加一首歌，并在同一数据库事务内原子写入待发送同步操作，返回新建的 [`PlaylistItem`]。
    pub async fn add_to_playlist_with_sync<F>(
        &self,
        id: PlaylistId,
        track_uid: TrackUid,
        before_key: Option<&str>,
        after_key: Option<&str>,
        build_sync_op: F,
    ) -> Result<PlaylistItem>
    where
        F: FnOnce(&str, &PlaylistItem) -> Result<(String, String)> + Send + 'static,
    {
        self.add_to_playlist_inner(id, track_uid, before_key, after_key, Some(build_sync_op))
            .await
    }

    async fn add_to_playlist_inner<F>(
        &self,
        id: PlaylistId,
        track_uid: TrackUid,
        before_key: Option<&str>,
        after_key: Option<&str>,
        build_sync_op: Option<F>,
    ) -> Result<PlaylistItem>
    where
        F: FnOnce(&str, &PlaylistItem) -> Result<(String, String)> + Send + 'static,
    {
        let before = before_key.map(str::to_string);
        let after = after_key.map(str::to_string);
        let track_uid = track_uid.0;
        self.write(move |conn| {
            let tx = conn.transaction().db()?;
            let now = now_ms();
            let playlist_uid = ensure_playlist_uid(&tx, id)?;
            let position_key = insert_position(&tx, id, before.as_deref(), after.as_deref())?;
            let item_uid = new_playlist_uid();
            tx.execute(
                "INSERT INTO playlist_item (playlist_id, item_uid, position_key, track_uid, added_at)
                 VALUES (?1, ?2, ?3, ?4, ?5)",
                params![id.0, &item_uid, &position_key, &track_uid, now],
            )
            .db()?;
            touch(&tx, id, now)?;
            let item = PlaylistItem {
                item_uid,
                track_uid,
                position_key,
                added_at: now,
            };
            if let Some(build) = build_sync_op {
                let (hlc, op_json) = build(&playlist_uid, &item)?;
                enqueue_sync_op_tx(&tx, &hlc, &op_json, now)?;
            }
            tx.commit().db()?;
            Ok(item)
        })
        .await
    }

    /// 在单个事务内按顺序批量追加多首曲目到歌单末尾，返回新建的条目列表。
    pub async fn append_to_playlist(
        &self,
        id: PlaylistId,
        track_uids: Vec<TrackUid>,
    ) -> Result<Vec<PlaylistItem>> {
        if track_uids.is_empty() {
            return Ok(Vec::new());
        }
        self.write(move |conn| {
            let tx = conn.transaction().db()?;
            let now = now_ms();
            ensure_playlist(&tx, id)?;
            let mut last_key: Option<String> = tx
                .query_row(
                    "SELECT position_key FROM playlist_item WHERE playlist_id = ?1
                     ORDER BY position_key DESC, item_uid DESC LIMIT 1",
                    params![id.0],
                    |r| r.get(0),
                )
                .optional()
                .db()?;
            let mut added = Vec::with_capacity(track_uids.len());
            {
                let mut stmt = tx
                    .prepare_cached(
                        "INSERT INTO playlist_item (playlist_id, item_uid, position_key, track_uid, added_at)
                         VALUES (?1, ?2, ?3, ?4, ?5)",
                    )
                    .db()?;
                for uid in track_uids {
                    let position_key = key_between(last_key.as_deref(), None);
                    let item_uid = new_playlist_uid();
                    stmt.execute(params![id.0, &item_uid, &position_key, &uid.0, now])
                        .db()?;
                    last_key = Some(position_key.clone());
                    added.push(PlaylistItem {
                        item_uid,
                        track_uid: uid.0,
                        position_key,
                        added_at: now,
                    });
                }
            }
            touch(&tx, id, now)?;
            tx.commit().db()?;
            Ok(added)
        })
        .await
    }

    /// 按条目标识（优先匹配 `item_uid`，兼容匹配 `position_key`）删掉单个条目。
    ///
    /// 歌单或条目不存在返回 [`LekisError::not_found`]。
    pub async fn remove_from_playlist(
        &self,
        id: PlaylistId,
        position_key: &str,
        expected_track_uid: Option<&str>,
    ) -> Result<()> {
        let _ = self
            .remove_from_playlist_inner(
                id,
                position_key,
                expected_track_uid,
                None::<fn(&str, &PlaylistItem) -> Result<(String, String)>>,
            )
            .await?;
        Ok(())
    }

    /// 在同一事务内删除匹配的单个歌单条目并原子写入墓碑同步操作，返回被删除的 [`PlaylistItem`]。
    pub async fn remove_from_playlist_with_sync<F>(
        &self,
        id: PlaylistId,
        item_selector: &str,
        expected_track_uid: Option<&str>,
        build_sync_op: F,
    ) -> Result<PlaylistItem>
    where
        F: FnOnce(&str, &PlaylistItem) -> Result<(String, String)> + Send + 'static,
    {
        self.remove_from_playlist_inner(id, item_selector, expected_track_uid, Some(build_sync_op))
            .await
    }

    async fn remove_from_playlist_inner<F>(
        &self,
        id: PlaylistId,
        item_selector: &str,
        expected_track_uid: Option<&str>,
        build_sync_op: Option<F>,
    ) -> Result<PlaylistItem>
    where
        F: FnOnce(&str, &PlaylistItem) -> Result<(String, String)> + Send + 'static,
    {
        let selector = item_selector.to_string();
        let expected_track_uid = expected_track_uid.map(str::to_owned);
        self.write(move |conn| {
            let tx = conn.transaction().db()?;
            let now = now_ms();
            let playlist_uid = ensure_playlist_uid(&tx, id)?;
            let target = find_playlist_item(&tx, id, &selector, expected_track_uid.as_deref())?
                .ok_or_else(|| {
                    LekisError::not_found(format!("playlist item {selector} in playlist {id}"))
                })?;
            tx.execute(
                "DELETE FROM playlist_item WHERE playlist_id = ?1 AND item_uid = ?2",
                params![id.0, &target.item_uid],
            )
            .db()?;
            touch(&tx, id, now)?;
            if let Some(build) = build_sync_op {
                let (hlc, op_json) = build(&playlist_uid, &target)?;
                enqueue_sync_op_tx(&tx, &hlc, &op_json, now)?;
            }
            tx.commit().db()?;
            Ok(target)
        })
        .await
    }

    /// 把条目挪到 `before_key` 和 `after_key` 之间（参数语义同 [`Self::add_to_playlist`]）。
    ///
    /// 拖动排序、拖到列表末尾都用它。歌单或条目不存在返回 [`LekisError::not_found`]。
    pub async fn move_playlist_item(
        &self,
        id: PlaylistId,
        position_key: &str,
        before_key: Option<&str>,
        after_key: Option<&str>,
    ) -> Result<()> {
        let _ = self
            .move_playlist_item_inner(
                id,
                position_key,
                before_key,
                after_key,
                None::<fn(&str, &str, &PlaylistItem) -> Result<(String, String)>>,
            )
            .await?;
        Ok(())
    }

    /// 在同一事务内移动单个歌单条目并原子写入同步操作，返回移动后的 [`PlaylistItem`]。
    ///
    /// 回调参数依次为 `(playlist_uid, old_position_key, moved_item)`，避免外层通过翻页反查曲目。
    pub async fn move_playlist_item_with_sync<F>(
        &self,
        id: PlaylistId,
        item_selector: &str,
        before_key: Option<&str>,
        after_key: Option<&str>,
        build_sync_op: F,
    ) -> Result<PlaylistItem>
    where
        F: FnOnce(&str, &str, &PlaylistItem) -> Result<(String, String)> + Send + 'static,
    {
        self.move_playlist_item_inner(
            id,
            item_selector,
            before_key,
            after_key,
            Some(build_sync_op),
        )
        .await
    }

    async fn move_playlist_item_inner<F>(
        &self,
        id: PlaylistId,
        item_selector: &str,
        before_key: Option<&str>,
        after_key: Option<&str>,
        build_sync_op: Option<F>,
    ) -> Result<PlaylistItem>
    where
        F: FnOnce(&str, &str, &PlaylistItem) -> Result<(String, String)> + Send + 'static,
    {
        let selector = item_selector.to_string();
        let before = before_key.map(str::to_string);
        let after = after_key.map(str::to_string);
        self.write(move |conn| {
            let tx = conn.transaction().db()?;
            let now = now_ms();
            let playlist_uid = ensure_playlist_uid(&tx, id)?;
            let mut target = find_playlist_item(&tx, id, &selector, None)?.ok_or_else(|| {
                LekisError::not_found(format!("playlist item {selector} in playlist {id}"))
            })?;
            let old_position_key = target.position_key.clone();
            let new_key = insert_position(&tx, id, before.as_deref(), after.as_deref())?;
            tx.execute(
                "UPDATE playlist_item SET position_key = ?3
                 WHERE playlist_id = ?1 AND item_uid = ?2",
                params![id.0, &target.item_uid, &new_key],
            )
            .db()?;
            target.position_key = new_key;
            touch(&tx, id, now)?;
            if let Some(build) = build_sync_op {
                let (hlc, op_json) = build(&playlist_uid, &old_position_key, &target)?;
                enqueue_sync_op_tx(&tx, &hlc, &op_json, now)?;
            }
            tx.commit().db()?;
            Ok(target)
        })
        .await
    }

    // ---- 歌单文件夹（PL-01）与四图拼贴封面 ----

    /// 列出所有歌单文件夹（不含已删除墓碑）。
    pub async fn list_playlist_folders(&self) -> Result<Vec<PlaylistFolder>> {
        self.read(|c| {
            let mut stmt = c
                .prepare_cached(
                    "SELECT f.uid, f.name, f.sort_order,
                            (SELECT COUNT(*) FROM playlist p WHERE p.folder_uid = f.uid AND p.deleted = 0)
                     FROM playlist_folder f
                     WHERE f.deleted = 0
                     ORDER BY f.sort_order, f.name COLLATE NOCASE",
                )
                .db()?;
            let rows = stmt
                .query_map([], |r| {
                    Ok(PlaylistFolder {
                        uid: r.get(0)?,
                        name: r.get(1)?,
                        sort_order: r.get(2)?,
                        playlist_count: r.get::<_, i64>(3)?.max(0) as u32,
                    })
                })
                .db()?;
            rows.collect::<rusqlite::Result<Vec<_>>>().db()
        })
        .await
    }

    /// 新建歌单文件夹，返回跨设备稳定 UID。
    pub async fn create_playlist_folder(&self, name: &str) -> Result<String> {
        let name = name.trim().to_string();
        if name.is_empty() {
            return Err(LekisError::invalid("folder name must not be empty"));
        }
        let uid = format!("pf-{}", new_playlist_uid());
        self.write(move |conn| {
            let now = now_ms();
            conn.execute(
                "INSERT INTO playlist_folder (uid, name, sort_order, created_at, updated_at, deleted)
                 VALUES (?1, ?2, 0, ?3, ?3, 0)",
                params![uid, name, now],
            )
            .db()?;
            Ok(uid)
        })
        .await
    }

    /// 重命名歌单文件夹。
    pub async fn rename_playlist_folder(&self, uid: &str, name: &str) -> Result<()> {
        let name = name.trim().to_string();
        if name.is_empty() {
            return Err(LekisError::invalid("folder name must not be empty"));
        }
        let uid = uid.to_string();
        self.write(move |conn| {
            let n = conn
                .execute(
                    "UPDATE playlist_folder SET name = ?2, updated_at = ?3 WHERE uid = ?1 AND deleted = 0",
                    params![uid, name, now_ms()],
                )
                .db()?;
            if n == 0 {
                return Err(LekisError::not_found("playlist folder not found"));
            }
            Ok(())
        })
        .await
    }

    /// 删除歌单文件夹（写墓碑，并将下属歌单移回根目录）。
    pub async fn delete_playlist_folder(&self, uid: &str) -> Result<()> {
        let uid = uid.to_string();
        self.write(move |conn| {
            let tx = conn.transaction().db()?;
            let now = now_ms();
            tx.execute(
                "UPDATE playlist SET folder_uid = NULL, updated_at = ?2 WHERE folder_uid = ?1",
                params![uid, now],
            )
            .db()?;
            tx.execute(
                "UPDATE playlist_folder SET deleted = 1, updated_at = ?2 WHERE uid = ?1",
                params![uid, now],
            )
            .db()?;
            tx.commit().db()?;
            Ok(())
        })
        .await
    }

    /// 将歌单移动至指定文件夹（传 `None` 移回根目录）。
    pub async fn set_playlist_folder(
        &self,
        id: PlaylistId,
        folder_uid: Option<String>,
    ) -> Result<()> {
        self.write(move |conn| {
            let n = conn
                .execute(
                    "UPDATE playlist SET folder_uid = ?2, updated_at = ?3 WHERE id = ?1 AND deleted = 0",
                    params![id.0, folder_uid, now_ms()],
                )
                .db()?;
            if n == 0 {
                return Err(not_found(id));
            }
            Ok(())
        })
        .await
    }

    /// 返回歌单前 4 个不重复的曲目/专辑封面 ID（用于无自定义封面时的 2×2 四图拼贴，PL-01）。
    pub async fn playlist_collage_artwork_ids(&self, id: PlaylistId) -> Result<Vec<ArtworkId>> {
        self.read(move |c| {
            let mut stmt = c
                .prepare_cached(
                    "SELECT DISTINCT COALESCE(t.artwork_id, a.artwork_id) AS art
                     FROM playlist_item pi
                     JOIN track t ON t.uid = pi.track_uid
                     LEFT JOIN album a ON a.id = t.album_id
                     WHERE pi.playlist_id = ?1 AND art IS NOT NULL
                     ORDER BY pi.position_key, pi.item_uid
                     LIMIT 4",
                )
                .db()?;
            let rows = stmt
                .query_map(params![id.0], |r| Ok(ArtworkId(r.get(0)?)))
                .db()?;
            rows.collect::<rusqlite::Result<Vec<_>>>().db()
        })
        .await
    }

    // ---- SYN-01 HLC 多设备同步物化辅助 ----

    /// 从同步操作物化一条歌单元数据（不存在则创建，存在则增量更新字段）。
    pub async fn upsert_playlist_from_sync(
        &self,
        uid: String,
        name: Option<String>,
        kind: Option<String>,
        rules_json: Option<Option<String>>,
        folder_uid: Option<Option<String>>,
        deleted: Option<bool>,
    ) -> Result<()> {
        self.write(move |conn| {
            let tx = conn.transaction().db()?;
            let now = now_ms();
            let existing: Option<i64> = tx
                .query_row("SELECT id FROM playlist WHERE uid = ?1", params![uid], |r| {
                    r.get(0)
                })
                .optional()
                .db()?;
            if let Some(id) = existing {
                if let Some(n) = name {
                    tx.execute(
                        "UPDATE playlist SET name = ?2, updated_at = ?3 WHERE id = ?1",
                        params![id, n, now],
                    )
                    .db()?;
                }
                if let Some(k) = kind {
                    tx.execute(
                        "UPDATE playlist SET kind = ?2, updated_at = ?3 WHERE id = ?1",
                        params![id, k, now],
                    )
                    .db()?;
                }
                if let Some(rules) = rules_json {
                    tx.execute(
                        "UPDATE playlist SET rules_json = ?2, updated_at = ?3 WHERE id = ?1",
                        params![id, rules, now],
                    )
                    .db()?;
                }
                if let Some(folder) = folder_uid {
                    tx.execute(
                        "UPDATE playlist SET folder_uid = ?2, updated_at = ?3 WHERE id = ?1",
                        params![id, folder, now],
                    )
                    .db()?;
                }
                if let Some(del) = deleted {
                    tx.execute(
                        "UPDATE playlist SET deleted = ?2, updated_at = ?3 WHERE id = ?1",
                        params![id, i64::from(del), now],
                    )
                    .db()?;
                }
            } else {
                let final_name = name.unwrap_or_else(|| "Synced Playlist".to_string());
                let final_kind = kind.unwrap_or_else(|| "static".to_string());
                let final_rules = rules_json.flatten();
                let final_folder = folder_uid.flatten();
                let final_deleted = i64::from(deleted.unwrap_or(false));
                tx.execute(
                    "INSERT INTO playlist (uid, name, kind, rules_json, folder_uid, created_at, updated_at, deleted)
                     VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?6, ?7)",
                    params![
                        uid,
                        final_name,
                        final_kind,
                        final_rules,
                        final_folder,
                        now,
                        final_deleted
                    ],
                )
                .db()?;
            }
            tx.commit().db()?;
            Ok(())
        })
        .await
    }

    /// 从同步操作物化一条歌单条目（按独立 `item_uid` 新增/更新位置键，或 `track_uid == None` 墓碑删除）。
    ///
    /// 兼容旧版本同步操作：当 `position_key` 为 `None` 时回退使用 `item_uid` 作为位置键。
    pub async fn apply_playlist_item_from_sync(
        &self,
        playlist_uid: String,
        item_uid: String,
        position_key: Option<String>,
        track_uid: Option<String>,
        added_at: i64,
    ) -> Result<()> {
        self.write(move |conn| {
            let tx = conn.transaction().db()?;
            let now = now_ms();
            let pid: Option<i64> = tx
                .query_row(
                    "SELECT id FROM playlist WHERE uid = ?1",
                    params![playlist_uid],
                    |r| r.get(0),
                )
                .optional()
                .db()?;
            let pid = match pid {
                Some(id) => id,
                None => {
                    if track_uid.is_none() {
                        // 收到尚未在本地存在的歌单的墓碑操作：不要凭空造出幽灵 "Synced Playlist"。
                        tx.commit().db()?;
                        return Ok(());
                    }
                    tx.execute(
                        "INSERT INTO playlist (uid, name, kind, created_at, updated_at, deleted)
                         VALUES (?1, 'Synced Playlist', 'static', ?2, ?2, 0)",
                        params![playlist_uid, now],
                    )
                    .db()?;
                    tx.last_insert_rowid()
                }
            };
            if let Some(tuid) = track_uid {
                let pos_key = position_key.unwrap_or_else(|| item_uid.clone());
                tx.execute(
                    "INSERT INTO playlist_item (playlist_id, item_uid, position_key, track_uid, added_at)
                     VALUES (?1, ?2, ?3, ?4, ?5)
                     ON CONFLICT (playlist_id, item_uid) DO UPDATE SET
                       position_key = excluded.position_key,
                       track_uid = excluded.track_uid,
                       added_at = excluded.added_at",
                    params![pid, item_uid, pos_key, tuid, added_at],
                )
                .db()?;
            } else {
                tx.execute(
                    "DELETE FROM playlist_item WHERE playlist_id = ?1 AND item_uid = ?2",
                    params![pid, item_uid],
                )
                .db()?;
            }
            tx.execute(
                "UPDATE playlist SET updated_at = ?2 WHERE id = ?1",
                params![pid, now],
            )
            .db()?;
            tx.commit().db()?;
            Ok(())
        })
        .await
    }

    /// 从同步操作追加播放记录（按 `(track_uid, device_id, started_at)` 幂等去重，同步累计播放次数）。
    pub async fn record_play_event_from_sync(
        &self,
        track_uid: String,
        device_id: String,
        started_at: i64,
        played_ms: i64,
        completed: bool,
    ) -> Result<bool> {
        self.write(move |conn| {
            let tx = conn.transaction().db()?;
            let exists: Option<i64> = tx
                .query_row(
                    "SELECT id FROM play_event WHERE track_uid = ?1 AND device_id = ?2 AND started_at = ?3",
                    params![track_uid, device_id, started_at],
                    |r| r.get(0),
                )
                .optional()
                .db()?;
            if exists.is_some() {
                return Ok(false);
            }
            tx.execute(
                "INSERT INTO play_event (track_uid, device_id, started_at, played_ms, completed, scrobbled)
                 VALUES (?1, ?2, ?3, ?4, ?5, 1)",
                params![track_uid, device_id, started_at, played_ms, i64::from(completed)],
            )
            .db()?;
            if completed {
                tx.execute(
                    "INSERT INTO user_state (track_uid, play_count, last_played)
                     VALUES (?1, 1, ?2)
                     ON CONFLICT (track_uid) DO UPDATE SET
                       play_count = user_state.play_count + 1,
                       last_played = MAX(COALESCE(user_state.last_played, 0), excluded.last_played)",
                    params![track_uid, started_at],
                )
                .db()?;
            }
            tx.commit().db()?;
            Ok(true)
        })
        .await
    }

    /// 从同步操作应用曲目元数据覆盖层、手工标签覆盖层与歌词偏移。
    pub async fn apply_track_overlay_from_sync(
        &self,
        track_uid: String,
        overlay_json: Option<String>,
        tag_overrides_json: Option<String>,
        lyrics_offset_ms: Option<i64>,
    ) -> Result<bool> {
        self.write(move |conn| {
            let tx = conn.transaction().db()?;
            let track_id: Option<i64> = tx
                .query_row(
                    "SELECT id FROM track WHERE uid = ?1",
                    params![track_uid],
                    |r| r.get(0),
                )
                .optional()
                .db()?;
            let Some(tid) = track_id else {
                return Ok(false);
            };
            if let Some(ov) = overlay_json {
                tx.execute(
                    "UPDATE track SET overlay_json = ?2, updated_at = ?3 WHERE id = ?1",
                    params![tid, ov, now_ms()],
                )
                .db()?;
            }
            if let Some(tags) = tag_overrides_json {
                tx.execute(
                    "UPDATE track SET tag_overrides_json = ?2, updated_at = ?3 WHERE id = ?1",
                    params![tid, tags, now_ms()],
                )
                .db()?;
            }
            if let Some(offset) = lyrics_offset_ms {
                tx.execute(
                    "UPDATE lyrics SET offset_ms = ?2 WHERE track_id = ?1 AND is_active = 1",
                    params![tid, offset],
                )
                .db()?;
            }
            crate::browse::refresh_track_index(&tx, tid)?;
            tx.commit().db()?;
            Ok(true)
        })
        .await
    }

    /// 批量更新 `user_state`（同步或全量备份恢复使用，播放次数按较大值合并避免丢统计）。
    pub async fn merge_user_state(
        &self,
        track_uid: String,
        loved: Option<bool>,
        rating: Option<i64>,
        play_count: Option<i64>,
        last_played: Option<i64>,
    ) -> Result<()> {
        self.write(move |conn| {
            conn.execute(
                "INSERT INTO user_state (track_uid, loved, rating, play_count, last_played)
                 VALUES (?1, COALESCE(?2, 0), NULLIF(?3, 0), COALESCE(?4, 0), NULLIF(?5, 0))
                 ON CONFLICT (track_uid) DO UPDATE SET
                   loved = COALESCE(?2, user_state.loved),
                   rating = CASE WHEN ?3 IS NULL THEN user_state.rating ELSE NULLIF(?3, 0) END,
                   play_count = MAX(user_state.play_count, COALESCE(?4, 0)),
                   last_played = NULLIF(
                       MAX(COALESCE(user_state.last_played, 0), COALESCE(?5, 0)),
                       0
                   )",
                params![
                    track_uid,
                    loved.map(i64::from),
                    rating,
                    play_count,
                    last_played
                ],
            )
            .db()?;
            Ok(())
        })
        .await
    }
}

/// 生成一个排在 `before` / `after` 之间的新位置键（都为空时追加到末尾）。
fn insert_position(
    tx: &Transaction<'_>,
    id: PlaylistId,
    before: Option<&str>,
    after: Option<&str>,
) -> Result<String> {
    if let (Some(b), Some(a)) = (before, after) {
        if b < a {
            return Ok(key_between(Some(b), Some(a)));
        }
        // 相邻条目因并发追加共享相同 position_key 时，取下一个严格更大的位置键作为上界。
        let next_after: Option<String> = tx
            .query_row(
                "SELECT position_key FROM playlist_item
                 WHERE playlist_id = ?1 AND position_key > ?2
                 ORDER BY position_key ASC LIMIT 1",
                params![id.0, b],
                |r| r.get(0),
            )
            .optional()
            .db()?;
        return Ok(key_between(Some(b), next_after.as_deref()));
    }
    if before.is_some() || after.is_some() {
        return Ok(key_between(before, after));
    }
    // 追加到末尾：先取当前最后一个位置键。
    let last: Option<String> = tx
        .query_row(
            "SELECT position_key FROM playlist_item WHERE playlist_id = ?1
             ORDER BY position_key DESC, item_uid DESC LIMIT 1",
            params![id.0],
            |r| r.get(0),
        )
        .optional()
        .db()?;
    Ok(key_between(last.as_deref(), None))
}

/// 在事务内定位单个歌单条目：优先精确匹配 `item_uid`，找不到时兼容按 `position_key` 匹配第一条。
fn find_playlist_item(
    tx: &Transaction<'_>,
    id: PlaylistId,
    selector: &str,
    expected_track_uid: Option<&str>,
) -> Result<Option<PlaylistItem>> {
    let by_uid: Option<PlaylistItem> = tx
        .query_row(
            "SELECT item_uid, track_uid, position_key, added_at
             FROM playlist_item
             WHERE playlist_id = ?1 AND item_uid = ?2
               AND (?3 IS NULL OR track_uid = ?3)",
            params![id.0, selector, expected_track_uid],
            |r| {
                Ok(PlaylistItem {
                    item_uid: r.get(0)?,
                    track_uid: r.get(1)?,
                    position_key: r.get(2)?,
                    added_at: r.get(3)?,
                })
            },
        )
        .optional()
        .db()?;
    if by_uid.is_some() {
        return Ok(by_uid);
    }
    tx.query_row(
        "SELECT item_uid, track_uid, position_key, added_at
         FROM playlist_item
         WHERE playlist_id = ?1 AND position_key = ?2
           AND (?3 IS NULL OR track_uid = ?3)
         ORDER BY item_uid
         LIMIT 1",
        params![id.0, selector, expected_track_uid],
        |r| {
            Ok(PlaylistItem {
                item_uid: r.get(0)?,
                track_uid: r.get(1)?,
                position_key: r.get(2)?,
                added_at: r.get(3)?,
            })
        },
    )
    .optional()
    .db()
}

/// 在当前写事务内原子写入待发送同步操作。
fn enqueue_sync_op_tx(tx: &Transaction<'_>, hlc: &str, op_json: &str, now: i64) -> Result<()> {
    tx.execute(
        "INSERT OR IGNORE INTO sync_outbox (hlc, op_json, created_at) VALUES (?1, ?2, ?3)",
        params![hlc, op_json, now],
    )
    .db()?;
    Ok(())
}

/// 确认歌单存在且没被写墓碑并返回其跨设备稳定 UID。
fn ensure_playlist_uid(conn: &rusqlite::Connection, id: PlaylistId) -> Result<String> {
    conn.query_row(
        "SELECT uid FROM playlist WHERE id = ?1 AND deleted = 0",
        params![id.0],
        |r| r.get(0),
    )
    .optional()
    .db()?
    .ok_or_else(|| not_found(id))
}

/// 确认歌单存在且没被写墓碑（读写都先过这一关，错误语义才一致）。
fn ensure_playlist(conn: &rusqlite::Connection, id: PlaylistId) -> Result<()> {
    let _ = ensure_playlist_uid(conn, id)?;
    Ok(())
}

/// 写操作统一刷新 `updated_at`（同步时用来判断这个歌单变没变）。
fn touch(tx: &Transaction<'_>, id: PlaylistId, now: i64) -> Result<()> {
    tx.execute(
        "UPDATE playlist SET updated_at = ?2 WHERE id = ?1",
        params![id.0, now],
    )
    .db()?;
    Ok(())
}

fn not_found(id: PlaylistId) -> LekisError {
    LekisError::not_found(format!("playlist {id}"))
}

/// 生成歌单的跨设备稳定 ID（UUIDv7 文本形式）。
///
/// `lekis-library` 不依赖 `uuid` / `rand`（这个 crate 的依赖越少越好），所以用
/// `RandomState` 的随机种子做熵源：48 位毫秒时间戳 + 72 位随机数，按 v7 的位布局拼出来。
/// 只在新建歌单时调用一次，之后一直存在数据库里。
pub(crate) fn new_playlist_uid() -> String {
    use std::collections::hash_map::RandomState;
    use std::hash::{BuildHasher, Hasher};
    use std::sync::atomic::{AtomicU64, Ordering};

    static UID_SEQ: AtomicU64 = AtomicU64::new(0);

    fn random(seed: u64) -> u64 {
        let mut h = RandomState::new().build_hasher();
        h.write_u64(seed);
        h.finish()
    }

    let seq = UID_SEQ.fetch_add(1, Ordering::Relaxed);
    let ts = now_ms().max(0) as u64;
    let r1 = random(seq.wrapping_mul(3).wrapping_add(1));
    let r2 = random(seq.wrapping_mul(3).wrapping_add(2));
    let r3 = random(seq.wrapping_mul(3).wrapping_add(3));
    format!(
        "{:08x}-{:04x}-7{:03x}-{:04x}-{:012x}",
        (ts >> 16) as u32,
        ts & 0xffff,
        (r1 >> 52) as u16 & 0x0fff,
        0x8000 | ((r2 >> 52) as u16 & 0x3fff),
        r3 & 0xffff_ffff_ffff
    )
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::db::test_util::temp_library;
    use lekis_types::ErrorCode;

    /// 直接写一行 `track`（列表 JOIN 需要真实曲目；只填非空列）。
    async fn add_track(lib: &Library, uid: &str, title: &str) -> Result<()> {
        let uid = uid.to_string();
        let title = title.to_string();
        lib.write(move |c| {
            let now = now_ms();
            c.execute(
                "INSERT INTO track (uid, title, created_at, updated_at) VALUES (?1, ?2, ?3, ?3)",
                params![uid, title, now],
            )
            .db()?;
            Ok(())
        })
        .await
    }

    /// 错误的错误码（不是错误时返回 `None`，交给 assert 报错）。
    fn err_code<T>(result: Result<T>) -> Option<ErrorCode> {
        result.err().map(|e| e.code)
    }

    fn titles(items: &[PlaylistEntry]) -> Vec<String> {
        items
            .iter()
            .map(|e| match &e.track {
                Some(t) => t.title.clone(),
                None => format!("<占位 {}>", e.item.track_uid),
            })
            .collect()
    }

    /// 读一个条目的位置键（按曲目的 `track_uid` 找）。
    fn key_of(items: &[PlaylistEntry], track_uid: &str) -> String {
        match items.iter().find(|e| e.item.track_uid == track_uid) {
            Some(e) => e.item.position_key.clone(),
            None => String::new(),
        }
    }

    #[tokio::test]
    async fn reused_position_does_not_remove_a_different_track() -> Result<()> {
        let lib = temp_library("reused-playlist-position")?;
        let id = lib.create_playlist("Test", None).await?;
        let selected = lib
            .add_to_playlist(id, TrackUid("old".into()), None, None)
            .await?;
        lib.remove_from_playlist(id, &selected, Some("old")).await?;
        let replacement = lib
            .add_to_playlist(id, TrackUid("new".into()), None, None)
            .await?;
        assert_eq!(replacement, selected);
        assert_eq!(
            err_code(lib.remove_from_playlist(id, &selected, Some("old")).await),
            Some(ErrorCode::NotFound)
        );
        assert_eq!(lib.playlist_items(id, 0, 1).await?[0].item.track_uid, "new");
        Ok(())
    }

    #[tokio::test]
    async fn playlist_crud_and_ordering() -> Result<()> {
        let lib = temp_library("playlists-order")?;
        for (uid, title) in [("u-a", "A"), ("u-b", "B"), ("u-c", "C")] {
            add_track(&lib, uid, title).await?;
        }

        let id = lib.create_playlist("  我的歌单  ", None).await?;
        let p = lib.get_playlist(id).await?;
        assert_eq!(p.name, "我的歌单", "首尾空白应当被去掉");
        assert_eq!(p.kind, PlaylistKind::Static);
        assert_eq!(p.track_count, 0);
        assert_eq!(p.uid.len(), 36, "uid 应当是 UUID 文本形式: {}", p.uid);

        // 三次插入：追加到末尾 → 插到最前 → 夹在中间。
        let c = lib
            .add_to_playlist(id, TrackUid("u-c".into()), None, None)
            .await?;
        let a = lib
            .add_to_playlist(id, TrackUid("u-a".into()), None, Some(&c))
            .await?;
        let b = lib
            .add_to_playlist(id, TrackUid("u-b".into()), Some(&a), Some(&c))
            .await?;
        assert!(a < b && b < c, "位置键应当递增: {a} {b} {c}");

        let items = lib.playlist_items(id, 0, 10).await?;
        assert_eq!(titles(&items), vec!["A", "B", "C"]);
        assert_eq!(lib.get_playlist(id).await?.track_count, 3);

        // 把 C 拖到最前面（插在 A 之前）。
        lib.move_playlist_item(id, &c, None, Some(&a)).await?;
        let items = lib.playlist_items(id, 0, 10).await?;
        assert_eq!(titles(&items), vec!["C", "A", "B"]);

        // 把 A 拖到末尾（两个键都为 None = 追加）。
        let a_key = key_of(&items, "u-a");
        lib.move_playlist_item(id, &a_key, None, None).await?;
        let items = lib.playlist_items(id, 0, 10).await?;
        assert_eq!(titles(&items), vec!["C", "B", "A"]);

        // 删掉 B。
        let b_key = key_of(&items, "u-b");
        lib.remove_from_playlist(id, &b_key, None).await?;
        let items = lib.playlist_items(id, 0, 10).await?;
        assert_eq!(titles(&items), vec!["C", "A"]);
        assert_eq!(lib.get_playlist(id).await?.track_count, 2);

        // 改名 + 自定义封面（artwork 有外键，先插一行图片）。
        lib.rename_playlist(id, "改过的名字").await?;
        assert_eq!(lib.get_playlist(id).await?.name, "改过的名字");
        lib.write(|c| {
            let now = now_ms();
            c.execute(
                "INSERT INTO artwork (id, hash, source, created_at) VALUES (7, 'hash-7', 'embedded', ?1)",
                params![now],
            )
            .db()?;
            Ok(())
        })
        .await?;
        lib.set_playlist_artwork(id, Some(ArtworkId(7))).await?;
        assert_eq!(lib.get_playlist(id).await?.artwork_id, Some(ArtworkId(7)));
        lib.set_playlist_artwork(id, None).await?;
        assert_eq!(lib.get_playlist(id).await?.artwork_id, None);

        // 墓碑：list 里不出现，get / 列条目 / 加曲都报 not_found。
        let other = lib.create_playlist("另一个", None).await?;
        lib.delete_playlist(id).await?;
        let listed = lib.list_playlists().await?;
        assert_eq!(listed.len(), 1);
        assert_eq!(listed[0].id, other);
        assert_eq!(
            err_code(lib.get_playlist(id).await),
            Some(ErrorCode::NotFound)
        );
        assert_eq!(
            err_code(lib.playlist_items(id, 0, 10).await),
            Some(ErrorCode::NotFound)
        );
        assert_eq!(
            err_code(
                lib.add_to_playlist(id, TrackUid("u-a".into()), None, None)
                    .await
            ),
            Some(ErrorCode::NotFound)
        );
        Ok(())
    }

    #[tokio::test]
    async fn missing_track_is_a_placeholder() -> Result<()> {
        let lib = temp_library("playlists-placeholder")?;
        let id = lib.create_playlist("占位歌单", None).await?;
        lib.add_to_playlist(id, TrackUid("h:not-in-library".into()), None, None)
            .await?;

        let items = lib.playlist_items(id, 0, 10).await?;
        assert_eq!(items.len(), 1);
        assert_eq!(items[0].item.track_uid, "h:not-in-library");
        assert!(items[0].track.is_none(), "找不到曲目时应当是占位（PL-05）");
        // 占位条目照样算进曲目数。
        assert_eq!(lib.get_playlist(id).await?.track_count, 1);
        Ok(())
    }

    #[tokio::test]
    async fn playlist_uids_and_error_semantics() -> Result<()> {
        let lib = temp_library("playlists-errors")?;
        let a = lib.create_playlist("P1", Some("uid-1".into())).await?;
        let b = lib.create_playlist("P2", None).await?;
        assert_eq!(lib.get_playlist(a).await?.uid, "uid-1");
        // 自动生成的 uid 两个歌单不会撞。
        assert_ne!(
            lib.get_playlist(a).await?.uid,
            lib.get_playlist(b).await?.uid
        );

        // 重复 uid 被拒绝（invalid）。
        assert_eq!(
            err_code(lib.create_playlist("P3", Some("uid-1".into())).await),
            Some(ErrorCode::InvalidArgument)
        );
        // 空名字被拒绝。
        assert_eq!(
            err_code(lib.create_playlist("   ", None).await),
            Some(ErrorCode::InvalidArgument)
        );
        assert_eq!(
            err_code(lib.rename_playlist(a, "\t\n").await),
            Some(ErrorCode::InvalidArgument)
        );

        // limit 越界是 invalid。
        assert_eq!(
            err_code(lib.playlist_items(a, 0, 0).await),
            Some(ErrorCode::InvalidArgument)
        );
        assert_eq!(
            err_code(lib.playlist_items(a, 0, TrackQuery::MAX_LIMIT + 1).await),
            Some(ErrorCode::InvalidArgument)
        );

        // 不存在的歌单 / 条目都是 not_found。
        let ghost = PlaylistId(9999);
        assert_eq!(
            err_code(lib.get_playlist(ghost).await),
            Some(ErrorCode::NotFound)
        );
        assert_eq!(
            err_code(lib.delete_playlist(ghost).await),
            Some(ErrorCode::NotFound)
        );
        assert_eq!(
            err_code(lib.remove_from_playlist(a, "zzz", None).await),
            Some(ErrorCode::NotFound)
        );
        assert_eq!(
            err_code(lib.move_playlist_item(a, "zzz", None, None).await),
            Some(ErrorCode::NotFound)
        );

        // 重复删除墓碑 → not_found。
        lib.delete_playlist(b).await?;
        assert_eq!(
            err_code(lib.delete_playlist(b).await),
            Some(ErrorCode::NotFound)
        );
        Ok(())
    }

    #[tokio::test]
    async fn sync_tombstone_for_unknown_playlist_does_not_create_ghost_playlist() -> Result<()> {
        let lib = temp_library("playlists-sync-tombstone")?;
        lib.apply_playlist_item_from_sync(
            "pl-never-existed".into(),
            "item-dead".into(),
            None,
            None,
            1_000,
        )
        .await?;
        assert!(
            lib.list_playlists().await?.is_empty(),
            "orphan item tombstone must not create a ghost 'Synced Playlist'"
        );
        Ok(())
    }
}
