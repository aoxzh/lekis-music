# Lekis Music v1.11.1 (2026-12-29)

**月兔音乐（Lekis Music）v1.11.1** 为社区缺陷修复修订版（Patch），重点彻底修复 **#31（「重复歌曲」对同目录纯数字编号曲目误判与误合并，以及重复歌曲单行试听按钮始终播放同一主副本的问题）**。

---

## 中文更新说明

### 社区反馈修复（#31）

- **修复同目录数字编号曲目被误合并并误判为「重复歌曲」（#31）**：
  - **文件名兜底解析修复**：`tags_from_file_name` 不再将纯数字或碟号-曲号文件名（如 `01.mp3`、`02.flac`、`1-01.wav`、`01 - 02.ape`）的前导数字全部剥空导致标题退化为 `""` 或撞成同一数字，改为完整保留原始文件名主干作为标题。
  - **扫描入库防碰撞与自动自愈**：`upsert_one` 对空标题、同一专辑下明确不同曲号/碟号（`track_no` / `disc_no`）以及同目录不同文件名主干的 0 时长兜底文件自动按路径消歧，杜绝将不同曲目折叠成同一个 `track_id`；`zero_duration_paths` 同步召回空标题历史记录，升级后执行一次重扫即可将旧版误合并的曲目自动拆回各自独立曲目。
  - **重复检测过滤收紧**：资料库「重复歌曲」查询（`DUPLICATE_CTE`）排除空标题与时长未知（`duration_ms <= 0`）的无 MBID 兜底曲目，以及同一专辑下曲号/碟号不同的曲目；升级后即使尚未重扫也会立即消除误报。
- **修复「重复歌曲」单行试听按钮总是播放同一首歌的问题（#31）**：
  - 新增 `play_track_copy` 核心与 FFI 接口，点击「重复歌曲」页每行右侧的「播放此副本」按钮时，直接按该行显式的 `(source_id, path)` 从 VFS 打开对应文件试听，绕过统一资料库自动选源与离线/流媒体缓存，确保听到的始终是该路径对应的真实音频，避免误删非重复文件。

## 下载产物

| 平台 | 文件 | 说明 |
| --- | --- | --- |
| Android（arm64） | `lekis-1.11.1-android-arm64.apk` | Android 8.0+ 手机 / 平板 / 折叠屏 / 车机（支持系统默认打开音频） |
| Windows x64 | `lekis-1.11.1-windows-x64-setup.exe` | 每用户安装器（内置音频文件关联注册、原子应用内更新、任务栏播控） |
| Windows x64 | `lekis-1.11.1-windows-x64.zip` | 便携版：解压即用（应用内亦支持一键注册默认音频播放器） |
| Linux x64 | `lekis-1.11.1-x86_64.AppImage` | 单文件自包含（glibc 2.35+），`chmod +x` 直接运行 |
| Linux x64 | `lekis-1.11.1-linux-amd64.deb` | Debian / Ubuntu / Linux Mint 原生安装包 |
| Linux x64 | `lekis-1.11.1-1.x86_64.rpm` | Fedora / openSUSE / RHEL 原生安装包 |
| Linux x64 | `lekis-1.11.1-linux-x64.tar.gz` | 通用绿色压缩包 |
| macOS（Apple Silicon · **Beta**） | `lekis-1.11.1-macos-arm64.dmg` | Beta 版：拖入 Applications（未签名首次请右键 → 打开） |
| `lekis-node`（无头 NAS 中枢） | `lekis-node-1.11.1-*` / `ghcr.io/aoxzh/lekis-node:1.11.1` | 可选 OpenSubsonic + HTTP 同步中枢（`amd64` / `arm64`） |

所有文件均附带可验证的 `SHA256SUMS.txt`。

---

## English Release Notes

**Lekis Music v1.11.1** is a focused patch release resolving **#31** (false duplicate detection & track collapsing for numeric-named songs in the same folder, plus the Duplicates audition button playing the same primary copy for every row).

### Community Fixes (#31)

- **Prevent False Duplicate Detection & Collapsing for Numeric-Named Album Tracks (#31)**:
  - **Filename fallback parser fix**: `tags_from_file_name` now preserves the full filename stem when stripping leading track digits would leave an empty or numeric-only remainder (e.g. `01.mp3`, `02.flac`, `1-01.wav`, `01 - 02.ape`), instead of stripping them all to `""` or colliding `1-01` and `2-01` onto `"01"`.
  - **Ingest UID collision guard & automatic self-healing**: `upsert_one` now disambiguates `TrackUid` by `(source_id, path)` whenever title is empty, when two tracks in the same album have distinct `track_no`/`disc_no`, or when zero-duration fallback files in the same directory have distinct filename stems; `zero_duration_paths` also recalls legacy empty-title rows so a single rescan automatically splits previously collapsed tracks back apart.
  - **Stricter duplicate grouping**: `DUPLICATE_CTE` excludes tracks with empty titles or unknown duration (`duration_ms <= 0`) when no MBID is present, as well as distinct `track_no`/`disc_no` entries within the same album, clearing legacy false positives immediately on upgrade.
- **Play Exact File Copy from Duplicates View (#31)**:
  - Added a dedicated `play_track_copy` core/FFI API and wired the Duplicates row **"Play this copy"** button to open the exact `(source_id, path)` via VFS directly — bypassing unified-track auto-selection and offline/stream caches so auditioning each copy always plays that file's actual audio even when copies share a unified `track_id`.
