//! 歌单、M3U/XSPF 导入导出与智能歌单桥接接口。

#[allow(unused_imports)]
use flutter_rust_bridge::frb;

#[allow(unused_imports)]
use crate::api::dto::*;
use crate::api::error::CoreError;
use crate::internal::core;

// ---- 歌单（PL-01/PL-05）----

/// 新建歌单，返回 ID。
pub async fn create_playlist(name: String) -> Result<i64, CoreError> {
    Ok(core().library().create_playlist(name).await?.0)
}

pub async fn rename_playlist(playlist_id: i64, name: String) -> Result<(), CoreError> {
    Ok(core()
        .rename_playlist(lekis_types::PlaylistId(playlist_id), name)
        .await?)
}

/// 删除歌单（墓碑，会同步到其它设备）。
pub async fn delete_playlist(playlist_id: i64) -> Result<(), CoreError> {
    Ok(core()
        .delete_playlist(lekis_types::PlaylistId(playlist_id))
        .await?)
}

pub async fn list_playlists() -> Result<Vec<PlaylistDto>, CoreError> {
    Ok(core()
        .list_playlists()
        .await?
        .into_iter()
        .map(Into::into)
        .collect())
}

pub async fn get_playlist(playlist_id: i64) -> Result<PlaylistDto, CoreError> {
    Ok(core()
        .get_playlist(lekis_types::PlaylistId(playlist_id))
        .await?
        .into())
}

/// 歌单内容。`track` 为 `None` 的条目是占位（曲目暂时不可用，PL-05）。
pub async fn playlist_items(
    playlist_id: i64,
    offset: u32,
    limit: u32,
) -> Result<Vec<PlaylistEntryDto>, CoreError> {
    Ok(core()
        .playlist_items(lekis_types::PlaylistId(playlist_id), offset, limit)
        .await?
        .into_iter()
        .map(Into::into)
        .collect())
}

/// 往歌单里插入一首，返回它的位置键。
pub async fn add_to_playlist(
    playlist_id: i64,
    track_uid: String,
    before_key: Option<String>,
    after_key: Option<String>,
) -> Result<String, CoreError> {
    Ok(core()
        .add_to_playlist(
            lekis_types::PlaylistId(playlist_id),
            track_uid,
            before_key,
            after_key,
        )
        .await?)
}

pub async fn remove_from_playlist(
    playlist_id: i64,
    position_key: String,
    expected_track_uid: Option<String>,
) -> Result<(), CoreError> {
    Ok(core()
        .remove_from_playlist(
            lekis_types::PlaylistId(playlist_id),
            position_key,
            expected_track_uid,
        )
        .await?)
}

pub async fn move_playlist_item(
    playlist_id: i64,
    position_key: String,
    before_key: Option<String>,
    after_key: Option<String>,
) -> Result<(), CoreError> {
    Ok(core()
        .move_playlist_item(
            lekis_types::PlaylistId(playlist_id),
            position_key,
            before_key,
            after_key,
        )
        .await?)
}

pub async fn set_playlist_artwork(
    playlist_id: i64,
    artwork_id: Option<i64>,
) -> Result<(), CoreError> {
    Ok(core()
        .set_playlist_artwork(
            lekis_types::PlaylistId(playlist_id),
            artwork_id.map(lekis_types::ArtworkId),
        )
        .await?)
}

/// 主动同步指定媒体服务器上的全部歌单到本地（建立双向写回关联），返回同步歌单数。
pub async fn sync_source_playlists(source_id: i64) -> Result<u32, CoreError> {
    Ok(core()
        .sync_source_playlists(lekis_types::SourceId(source_id))
        .await?)
}

/// 将本地歌单推送创建到指定媒体服务器，并建立双向写回关联，返回远端歌单 ID。
pub async fn push_playlist_to_source(
    playlist_id: i64,
    source_id: i64,
) -> Result<String, CoreError> {
    Ok(core()
        .push_playlist_to_source(
            lekis_types::PlaylistId(playlist_id),
            lekis_types::SourceId(source_id),
        )
        .await?)
}

// ---- M3U / M3U8 导入导出（PL-03）----

/// 把普通歌单导出成 M3U8 文本（UTF-8）。智能歌单会返回参数错误。
pub async fn export_playlist_m3u(playlist_id: i64) -> Result<String, CoreError> {
    Ok(core()
        .export_playlist_m3u(lekis_types::PlaylistId(playlist_id))
        .await?)
}

/// 从 M3U / M3U8 文本新建歌单，返回匹配数、缺失路径和新歌单 ID。
pub async fn import_playlist_m3u(
    name: String,
    content: String,
) -> Result<PlaylistImportReportDto, CoreError> {
    Ok(core()
        .library()
        .import_playlist_m3u(name, content)
        .await?
        .into())
}

/// 把普通歌单导出成 XSPF 1.0 文本；智能歌单返回参数错误。
pub async fn export_playlist_xspf(playlist_id: i64) -> Result<String, CoreError> {
    Ok(core()
        .export_playlist_xspf(lekis_types::PlaylistId(playlist_id))
        .await?)
}

/// 从 XSPF 文本新建歌单，返回匹配数和缺失路径。
pub async fn import_playlist_xspf(
    name: String,
    content: String,
) -> Result<PlaylistImportReportDto, CoreError> {
    Ok(core()
        .library()
        .import_playlist_xspf(name, content)
        .await?
        .into())
}

// ---- 智能歌单（DIS-01）----

/// 所有智能歌单。
pub async fn smart_playlists() -> Result<Vec<PlaylistDto>, CoreError> {
    Ok(core()
        .smart_playlists()
        .await?
        .into_iter()
        .map(Into::into)
        .collect())
}

/// 求值一个智能歌单，返回一页曲目。
pub async fn smart_playlist_tracks(
    playlist_id: i64,
    offset: u32,
    limit: u32,
) -> Result<Vec<TrackRowDto>, CoreError> {
    Ok(core()
        .smart_playlist_tracks(lekis_types::PlaylistId(playlist_id), offset, limit)
        .await?
        .into_iter()
        .map(Into::into)
        .collect())
}

/// 读歌单规则；普通歌单返回 `None`。
pub async fn get_playlist_rules(playlist_id: i64) -> Result<Option<SmartRulesDto>, CoreError> {
    Ok(core()
        .playlist_rules(lekis_types::PlaylistId(playlist_id))
        .await?
        .map(Into::into))
}

/// 设置 / 清除歌单规则；有规则时歌单自动变成智能歌单。
pub async fn set_playlist_rules(
    playlist_id: i64,
    rules: Option<SmartRulesDto>,
) -> Result<(), CoreError> {
    let rules = match rules {
        Some(rules) => Some(lekis_library::SmartRules::try_from(rules)?),
        None => None,
    };
    Ok(core()
        .set_playlist_rules(lekis_types::PlaylistId(playlist_id), rules)
        .await?)
}

/// 按规则预览曲目（不落库）。
pub async fn preview_smart_rules(
    rules: SmartRulesDto,
    offset: u32,
    limit: u32,
) -> Result<Vec<TrackRowDto>, CoreError> {
    let rules = lekis_library::SmartRules::try_from(rules)?;
    Ok(core()
        .evaluate_smart_rules(rules, offset, limit)
        .await?
        .into_iter()
        .map(Into::into)
        .collect())
}

/// 按规则统计匹配曲目数（规则编辑器预览用）。
pub async fn count_smart_rules(rules: SmartRulesDto) -> Result<u64, CoreError> {
    let rules = lekis_library::SmartRules::try_from(rules)?;
    Ok(core().library().count_smart_rules(rules).await?)
}

// ---- 歌单文件夹、四宫格拼贴与外部歌单导入（PL-01 / PL-03）----

/// 列出全部歌单文件夹。
pub async fn list_playlist_folders() -> Result<Vec<PlaylistFolderDto>, CoreError> {
    Ok(core()
        .list_playlist_folders()
        .await?
        .into_iter()
        .map(Into::into)
        .collect())
}

/// 创建歌单文件夹，返回文件夹 UID。
pub async fn create_playlist_folder(name: String) -> Result<String, CoreError> {
    Ok(core().create_playlist_folder(name).await?)
}

/// 重命名歌单文件夹。
pub async fn rename_playlist_folder(uid: String, name: String) -> Result<(), CoreError> {
    Ok(core().rename_playlist_folder(uid, name).await?)
}

/// 删除歌单文件夹（内部歌单退回根目录）。
pub async fn delete_playlist_folder(uid: String) -> Result<(), CoreError> {
    Ok(core().delete_playlist_folder(uid).await?)
}

/// 将歌单归入某个文件夹（`None` 移回根目录）。
pub async fn set_playlist_folder(
    playlist_id: i64,
    folder_uid: Option<String>,
) -> Result<(), CoreError> {
    Ok(core()
        .set_playlist_folder(lekis_types::PlaylistId(playlist_id), folder_uid)
        .await?)
}

/// 获取歌单最多 4 张不重复封面 ID，用于 2×2 四宫格拼贴。
pub async fn playlist_collage_artwork_ids(playlist_id: i64) -> Result<Vec<i64>, CoreError> {
    Ok(core()
        .playlist_collage_artwork_ids(lekis_types::PlaylistId(playlist_id))
        .await?
        .into_iter()
        .map(|a| a.0)
        .collect())
}

/// 从 iTunes XML / Spotify JSON / Spotify CSV 文本按元数据匹配导入歌单。
pub async fn import_external_playlists(
    format: ExternalPlaylistFormatDto,
    content: String,
    fallback_name: Option<String>,
) -> Result<Vec<ExternalPlaylistImportReportDto>, CoreError> {
    Ok(core()
        .import_external_playlists(format.into(), content, fallback_name)
        .await?
        .into_iter()
        .map(Into::into)
        .collect())
}
