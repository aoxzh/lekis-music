//! 扫描结束后的孤儿清理（Orphan GC）。
//!
//! `track_file` / `track_artist` / `album_artist` / `track_genre` 均为 `ON DELETE CASCADE`，
//! 删除孤儿 `track` / `album` / `artist` 时关联表自动收缩；FTS5 虚表 `search_index` 需要显式清理。

use crate::db::DbResultExt;
use crate::Library;
use lekis_types::Result;
use rusqlite::Transaction;

impl Library {
    /// 统一清扫没有任何 `track_file` 关联的孤儿曲目、空专辑、空艺人及其 FTS5 索引行。
    pub async fn sweep_orphan_records(&self) -> Result<()> {
        self.write(move |conn| {
            let tx = conn.transaction().db()?;
            sweep_orphans(&tx)?;
            tx.commit().db()?;
            Ok(())
        })
        .await
    }
}

/// 清理孤儿行（LIB-04）：没有任何文件的曲目、没有曲目的专辑、没有曲目 / 专辑的艺人。
pub(crate) fn sweep_orphans(tx: &Transaction<'_>) -> Result<()> {
    // 顺序很重要：先删实体，再清索引，否则索引里还会指向刚被删掉的行。
    tx.execute(
        "DELETE FROM track WHERE id NOT IN (SELECT track_id FROM track_file)",
        [],
    )
    .db()?;
    // playlist_item 按 track_uid 引用、没有外键；被删掉的曲目在歌单里要显示占位（PL-05），
    // 所以这里故意不动 playlist_item。
    tx.execute(
        "DELETE FROM album
         WHERE id NOT IN (SELECT album_id FROM track WHERE album_id IS NOT NULL)",
        [],
    )
    .db()?;
    tx.execute(
        "DELETE FROM artist
         WHERE id NOT IN (SELECT artist_id FROM track_artist)
           AND id NOT IN (SELECT artist_id FROM album_artist)",
        [],
    )
    .db()?;
    // 按 rowid 编码（ref_id * 4 + 类型码）判断，不读 UNINDEXED 列；整表只扫一遍 rowid。
    tx.execute(
        "DELETE FROM search_index
         WHERE (rowid % 4 = 1 AND rowid / 4 NOT IN (SELECT id FROM track))
            OR (rowid % 4 = 2 AND rowid / 4 NOT IN (SELECT id FROM album))
            OR (rowid % 4 = 3 AND rowid / 4 NOT IN (SELECT id FROM artist))",
        [],
    )
    .db()?;
    Ok(())
}
