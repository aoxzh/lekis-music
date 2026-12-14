//! 远端目录浏览与选择性扫描范围配置：给界面提供当前层的子文件夹与音频文件列表，
//! 并把用户勾选的扫描模式 / 文件夹 / 单曲持久化到 `SourceConfig.options`（零表结构变更）。

use lekis_scanner::ScanScope;
use lekis_types::SourceConfig;
use lekis_vfs::{DirEntry, EntryKind, VfsPath};
use std::collections::{BTreeMap, BTreeSet, HashSet};

/// 音源选项键：扫描模式（`"all"` | `"selected"` | `"manual"`）。
pub const OPT_SCAN_MODE: &str = "scan_mode";
/// 音源选项键：自选模式下要递归扫描的子文件夹相对路径 JSON 数组。
pub const OPT_INCLUDE_FOLDERS: &str = "include_folders";
/// 音源选项键：自选模式下要扫描的单个音频文件相对路径 JSON 数组。
pub const OPT_INCLUDE_FILES: &str = "include_files";
/// 音源选项键：快速入库模式（`"true"` 时按文件名/目录快速索引，播放时再按需补读标签）。
pub const OPT_FAST_SCAN: &str = "fast_scan";

/// 音源扫描模式。
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum SourceScanMode {
    /// 扫描音源根目录下的全部文件（默认，兼容历史音源）。
    #[default]
    All,
    /// 仅扫描用户勾选的文件夹与单个音频文件。
    Selected,
    /// 仅连接不自动扫描，用户在远端文件浏览里按需播放或手动导入。
    Manual,
}

impl SourceScanMode {
    /// 从字符串解析模式，未知值回落为 [`Self::All`]。
    pub fn parse(raw: Option<&str>) -> Self {
        match raw.map(str::trim) {
            Some("selected") => Self::Selected,
            Some("manual") => Self::Manual,
            _ => Self::All,
        }
    }

    /// 持久化到 `SourceConfig.options` 的稳定字符串。
    pub fn as_str(self) -> &'static str {
        match self {
            Self::All => "all",
            Self::Selected => "selected",
            Self::Manual => "manual",
        }
    }
}

/// 远端一层目录里的单个音频文件条目。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SourceFileEntry {
    /// 文件名（保留原始大小写）。
    pub name: String,
    /// 相对音源根目录的路径（`/` 分隔）。
    pub path: String,
    /// 文件大小（字节；未知时为 0）。
    pub size: u64,
    /// 修改时间（Unix 毫秒；未知时为 0）。
    pub mtime_ms: i64,
    /// 是否已经导入资料库（浏览已保存音源时填充）。
    pub imported: bool,
}

/// 一层目录的浏览结果。
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct SourceListing {
    /// 子文件夹名（不含隐藏 / 系统目录），按名称不区分大小写排序。
    pub folders: Vec<String>,
    /// 这一层直接包含的音频文件数（不递归）。
    pub audio_files: u32,
    /// 这一层直接包含的音频文件列表（按名称不区分大小写排序）。
    pub files: Vec<SourceFileEntry>,
    /// 这一层里已有已入库曲目的直属子文件夹名集合（浏览已保存音源时填充）。
    pub imported_folders: Vec<String>,
}

/// NAS 和操作系统自己的目录，选音乐文件夹时只会添乱。
const SYSTEM_DIRS: &[&str] = &[
    "@eaDir",
    "#recycle",
    "#snapshot",
    "$RECYCLE.BIN",
    "System Volume Information",
    "lost+found",
];

fn is_hidden(name: &str) -> bool {
    name.starts_with('.') || SYSTEM_DIRS.iter().any(|d| d.eq_ignore_ascii_case(name))
}

impl SourceListing {
    /// 从 `list_dir` 的结果整理出文件夹列表和音频文件列表。
    pub fn from_entries(entries: Vec<DirEntry>) -> Self {
        Self::from_entries_with_imported(entries, &HashSet::new(), &HashSet::new())
    }

    /// 从 `list_dir` 结果整理出文件夹与音频文件列表，并附带已入库标记。
    pub fn from_entries_with_imported(
        entries: Vec<DirEntry>,
        imported_files: &HashSet<String>,
        imported_folder_names: &HashSet<String>,
    ) -> Self {
        let mut folders = Vec::new();
        let mut files = Vec::new();
        for entry in entries {
            let Some(name) = entry.path.file_name().map(str::to_string) else {
                continue;
            };
            match entry.meta.kind {
                EntryKind::Dir if !is_hidden(&name) => folders.push(name),
                EntryKind::File if !is_hidden(&name) && lekis_vfs::is_audio_file(&entry.path) => {
                    let path_str = entry.path.as_str().to_string();
                    let imported = imported_files.contains(&path_str);
                    files.push(SourceFileEntry {
                        name,
                        path: path_str,
                        size: entry.meta.size,
                        mtime_ms: entry.meta.mtime_ms,
                        imported,
                    });
                }
                _ => {}
            }
        }
        folders.sort_by_key(|n| n.to_lowercase());
        folders.dedup();
        files.sort_by(|a, b| {
            a.name
                .to_lowercase()
                .cmp(&b.name.to_lowercase())
                .then_with(|| a.path.cmp(&b.path))
        });
        files.dedup_by(|a, b| a.path == b.path);
        let imported_folders: Vec<String> = folders
            .iter()
            .filter(|f| imported_folder_names.contains(*f))
            .cloned()
            .collect();
        let audio_files = files.len().min(u32::MAX as usize) as u32;
        Self {
            folders,
            audio_files,
            files,
            imported_folders,
        }
    }
}

/// 读取音源配置的扫描模式。
pub fn scan_mode(config: &SourceConfig) -> SourceScanMode {
    SourceScanMode::parse(config.options.get(OPT_SCAN_MODE).map(String::as_str))
}

/// 读取音源是否开启了快速入库模式。
pub fn is_fast_scan(config: &SourceConfig) -> bool {
    config
        .options
        .get(OPT_FAST_SCAN)
        .is_some_and(|v| v.trim() == "true" || v.trim() == "1")
}

/// 解析 `options` 里的 JSON 路径列表，过滤非法路径并去重。
pub fn parse_option_paths(options: &BTreeMap<String, String>, key: &str) -> Vec<String> {
    let Some(raw) = options.get(key) else {
        return Vec::new();
    };
    let Ok(items) = serde_json::from_str::<Vec<String>>(raw) else {
        return Vec::new();
    };
    normalize_path_strings(&items)
}

/// 规范化一组相对路径字符串（去掉首尾斜杠、重复分隔符与含 `..` 的非法路径）。
pub fn normalize_path_strings(raw: &[String]) -> Vec<String> {
    let mut set = BTreeSet::new();
    for item in raw {
        let trimmed = item.trim().replace('\\', "/");
        let trimmed = trimmed.trim_matches('/');
        if trimmed.is_empty() {
            set.insert(String::new());
            continue;
        }
        if let Some(parsed) = VfsPath::parse(trimmed) {
            set.insert(parsed.as_str().to_string());
        }
    }
    set.into_iter().collect()
}

/// 从 `SourceConfig` 解析出扫描器用的 [`ScanScope`]。
pub fn parse_scan_scope(config: &SourceConfig) -> ScanScope {
    let mode = scan_mode(config);
    let folders = parse_option_paths(&config.options, OPT_INCLUDE_FOLDERS);
    let files = parse_option_paths(&config.options, OPT_INCLUDE_FILES);
    match mode {
        SourceScanMode::All => ScanScope::All,
        SourceScanMode::Selected | SourceScanMode::Manual => {
            let folder_paths: Vec<VfsPath> =
                folders.iter().filter_map(|p| VfsPath::parse(p)).collect();
            let file_paths: Vec<VfsPath> = files
                .iter()
                .filter(|p| !p.is_empty())
                .filter_map(|p| VfsPath::parse(p))
                .collect();
            ScanScope::Selected {
                folders: folder_paths,
                files: file_paths,
            }
        }
    }
}

/// 把扫描模式、已选文件夹/文件与快速入库开关写回 `options`。
pub fn write_scan_scope_options(
    options: &mut BTreeMap<String, String>,
    mode: SourceScanMode,
    folders: &[String],
    files: &[String],
    fast_scan: bool,
) {
    if mode == SourceScanMode::All {
        options.remove(OPT_SCAN_MODE);
        options.remove(OPT_INCLUDE_FOLDERS);
        options.remove(OPT_INCLUDE_FILES);
    } else {
        options.insert(OPT_SCAN_MODE.into(), mode.as_str().into());
        let norm_folders = normalize_path_strings(folders);
        let norm_files: Vec<String> = normalize_path_strings(files)
            .into_iter()
            .filter(|p| !p.is_empty())
            .collect();
        if norm_folders.is_empty() {
            options.remove(OPT_INCLUDE_FOLDERS);
        } else if let Ok(json) = serde_json::to_string(&norm_folders) {
            options.insert(OPT_INCLUDE_FOLDERS.into(), json);
        }
        if norm_files.is_empty() {
            options.remove(OPT_INCLUDE_FILES);
        } else if let Ok(json) = serde_json::to_string(&norm_files) {
            options.insert(OPT_INCLUDE_FILES.into(), json);
        }
    }
    if fast_scan {
        options.insert(OPT_FAST_SCAN.into(), "true".into());
    } else {
        options.remove(OPT_FAST_SCAN);
    }
}

/// 追加合并新勾选的文件夹和单曲到 `options`（仅在 `manual` / `selected` 模式下更新已选列表）。
pub fn merge_selected_options(
    options: &mut BTreeMap<String, String>,
    add_folders: &[String],
    add_files: &[String],
) {
    let current_mode = SourceScanMode::parse(options.get(OPT_SCAN_MODE).map(String::as_str));
    if current_mode == SourceScanMode::All {
        // 全量扫描模式已经覆盖所有目录，无需降级为部分选择。
        return;
    }
    let mut folders = parse_option_paths(options, OPT_INCLUDE_FOLDERS);
    folders.extend(add_folders.iter().cloned());
    let mut files = parse_option_paths(options, OPT_INCLUDE_FILES);
    files.extend(add_files.iter().cloned());
    let fast = options
        .get(OPT_FAST_SCAN)
        .is_some_and(|v| v.trim() == "true" || v.trim() == "1");
    write_scan_scope_options(options, SourceScanMode::Selected, &folders, &files, fast);
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]
mod tests {
    use super::*;
    use lekis_types::SourceKind;
    use lekis_vfs::{FileMeta, VfsPath};

    fn entry(path: &str, kind: EntryKind) -> DirEntry {
        DirEntry {
            path: VfsPath::parse(path).expect("path"),
            meta: FileMeta {
                kind,
                size: 1024,
                mtime_ms: 100,
            },
        }
    }

    #[test]
    fn keeps_visible_folders_and_lists_audio_files() {
        let imported_files: HashSet<String> = ["Music/a.flac".to_string()].into_iter().collect();
        let imported_folders: HashSet<String> = ["Jazz".to_string()].into_iter().collect();
        let listing = SourceListing::from_entries_with_imported(
            vec![
                entry("Music/rock", EntryKind::Dir),
                entry("Music/Jazz", EntryKind::Dir),
                entry("Music/@eaDir", EntryKind::Dir),
                entry("Music/.lekis", EntryKind::Dir),
                entry("Music/#recycle", EntryKind::Dir),
                entry("Music/b.MP3", EntryKind::File),
                entry("Music/a.flac", EntryKind::File),
                entry("Music/._hidden.flac", EntryKind::File),
                entry("Music/cover.jpg", EntryKind::File),
                entry("Music/link", EntryKind::Other),
            ],
            &imported_files,
            &imported_folders,
        );
        assert_eq!(listing.folders, vec!["Jazz", "rock"]);
        assert_eq!(listing.audio_files, 2);
        assert_eq!(listing.files.len(), 2);
        assert_eq!(listing.files[0].name, "a.flac");
        assert!(listing.files[0].imported);
        assert_eq!(listing.files[1].name, "b.MP3");
        assert!(!listing.files[1].imported);
        assert_eq!(listing.imported_folders, vec!["Jazz"]);
    }

    #[test]
    fn scan_scope_options_roundtrip_and_merge() {
        let mut cfg = SourceConfig {
            id: None,
            kind: SourceKind::WebDav,
            name: "dav".into(),
            addresses: vec!["https://nas.local/dav".into()],
            root_path: String::new(),
            credential_ref: None,
            options: BTreeMap::new(),
            enabled: true,
        };
        assert_eq!(parse_scan_scope(&cfg), ScanScope::All);
        write_scan_scope_options(&mut cfg.options, SourceScanMode::Manual, &[], &[], true);
        assert!(is_fast_scan(&cfg));
        merge_selected_options(
            &mut cfg.options,
            &["/Music/Pop/".into()],
            &["Singles/song.flac".into()],
        );
        assert_eq!(scan_mode(&cfg), SourceScanMode::Selected);
        match parse_scan_scope(&cfg) {
            ScanScope::Selected { folders, files } => {
                assert_eq!(folders, vec![VfsPath::parse("Music/Pop").unwrap()]);
                assert_eq!(files, vec![VfsPath::parse("Singles/song.flac").unwrap()]);
            }
            ScanScope::All => panic!("expected selected scope"),
        }
    }
}
