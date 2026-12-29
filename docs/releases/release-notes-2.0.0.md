# Lekis Music v2.0.0 (2026-12-29)

**月兔音乐（Lekis Music）v2.0.0** 是首个大版本（Major）架构演进里程碑，包含 **SQLite v22** 数据库迁移、**四层身份与内容签名两阶段扫描器**、**实例注入 `VfsProvider` 与 `io_bridge` 跨线程安全底座**、**Issue #32（WebDAV / 远端瞬时错误连环跳过）根治修复**、**类型化 `PlayableId` / `EphemeralMediaKind` 边界与 10 个 Rust 巨型文件模块化拆分**，以及全面焕新的 **Apple Music 风格「封面」播放页流体背景与极简歌词体验**。

---

## 中文更新说明

### v2.0 架构演进与领域聚焦

- **纯 Rust 高解析音频专注边界**：Lekis Music v2.0 专注本地与 NAS 无损音乐库、播客/有声书与网络电台；本地/NAS 4K HDR 影视与海报墙能力归属姐妹项目 [Fira Player](https://github.com/aoxzh/fira-player)。
- **10 个核心巨文件模块化拆分与自动化架构守卫**：将 `engine`、`session`、`services/playback`、`url_source`、`rule`、`runtime`、`podcast`、`library_health`、`scanned`、`tag_edit`（原 2,200–4,867 行）全部拆分为 `< 900` 行的聚焦子模块，并通过自动化 Rust 与 Flutter `architecture_guard` 守卫套件锁定 `<= 1,000` 行上限、零新增全局可变注册表与统一跨线程超时桥接。

### 四层身份模型与内容签名两阶段扫描器（SQLite v22）

- **四层身份严格分离**：
  - 物理文件：`(source_id, path)` + 零额外 I/O 内容签名 `file.content_sig`；
  - 资料库曲目：`LibraryTrackId` + 保守 `CatalogIdentity`；
  - 跨设备 HLC 同步键：`TrackUid`；
  - 运行时播放目标：类型化 `PlayableId` 与 `EphemeralMediaKind`（严格阻断 `copy:` / `vfs:` / `drop:` / `dlna:` / `radio:` / `podcast:` 等临时播放目标污染资料库、歌单与同步日志）。
- **两阶段扫描、软墓碑与排列不变性保证**：
  - 新增迁移 **v22（`0022_v2_file_sig_and_tombstone.sql`）** 引入 `file.content_sig` 与 `track.missing_since` 软墓碑；
  - 扫描分为 `file_ingest` 与 `UserDataMigrator` + 扫末 `orphan_gc` 两阶段，在文件移动、重命名或跨批路径互换后自动无损保留收藏、评分与歌单归属；
  - 统一 `lekis_types::filename_meta` 兜底元数据解析（扫描器、入库消歧与 SQLite UDF 单一事实来源），并通过正序、逆序、随机及单条分批的全排列不变性测试验证。

### 实例注入 VFS、跨线程超时安全与 #32 根治修复

- **实例注入 `Arc<dyn VfsProvider>`**：彻底删除全局静态 `vfs_access` 互斥注册表，改用按音源异步单飞（Singleflight）懒打开的依赖注入 `VfsProvider`，避免多音源竞态与绕过解析器时连接未就绪。
- **统一 `io_bridge` 超时桥接**：所有解码与远端流媒体 OS 线程上的定时阻塞异步调用全部收口至 `lekis_playback::io_bridge::block_on_timeout`，杜绝跨运行时超时 panic。
- **修复远端 / WebDAV 瞬时错误触发连环跳歌（#32）**：在类型层严格区分瞬时传输/认证/超时故障与损坏单曲；保留原始错误码，对远端/WebDAV 瞬时故障仅执行单次有界重试，失败后干净暂停并提示，不再将其误判为坏文件而触发整队列连环自动跳过风暴。

### 全新「封面」播放页流体模糊背景与极简歌词体验

- **Apple Music 风格流体专辑封面背景**：移除旧版粗糙颗粒噪点与浑浊底色，改用多层饱和度增强、重度高斯模糊的专辑封面流体层叠加自适应暗色遮罩与径向暗角，暂停/低功耗/减动效时自动停止动画（0% GPU 占用），搭配悬浮封面阴影与半透明磨砂白播控组件。
- **极简点按跳转同步歌词页**：彻底移除右侧多余竖条、贯穿横线、遮挡文字的时间戳胶囊与滚动条；支持点击任意歌词行直接跳转、悬停呈现半透明磨砂胶囊与尾部非遮挡等宽时间戳、上下 `ShaderMask` 渐变边缘、非当前行景深轻模糊（悬停或手动滚动时平滑清零）与 3.5 秒空闲自动恢复跟随，全面适配 70%–200% 字体缩放。

## 下载产物

| 平台 | 文件 | 说明 |
| --- | --- | --- |
| Android（arm64） | `lekis-2.0.0-android-arm64.apk` | Android 8.0+ 手机 / 平板 / 折叠屏 / 车机（支持系统默认打开音频） |
| Windows x64 | `lekis-2.0.0-windows-x64-setup.exe` | 每用户安装器（内置音频文件关联注册、原子应用内更新、任务栏播控） |
| Windows x64 | `lekis-2.0.0-windows-x64.zip` | 便携版：解压即用（应用内亦支持一键注册默认音频播放器） |
| Linux x64 | `lekis-2.0.0-x86_64.AppImage` | 单文件自包含（glibc 2.35+），`chmod +x` 直接运行 |
| Linux x64 | `lekis-2.0.0-linux-amd64.deb` | Debian / Ubuntu / Linux Mint 原生安装包 |
| Linux x64 | `lekis-2.0.0-1.x86_64.rpm` | Fedora / openSUSE / RHEL 原生安装包 |
| Linux x64 | `lekis-2.0.0-linux-x64.tar.gz` | 通用绿色压缩包 |
| macOS（Apple Silicon · **Beta**） | `lekis-2.0.0-macos-arm64.dmg` | Beta 版：拖入 Applications（未签名首次请右键 → 打开） |
| `lekis-node`（无头 NAS 中枢） | `lekis-node-2.0.0-*` / `ghcr.io/aoxzh/lekis-node:2.0.0` | 可选 OpenSubsonic + HTTP 同步中枢（`amd64` / `arm64`） |

所有文件均附带可验证的 `SHA256SUMS.txt`。

---

## English Release Notes

**Lekis Music v2.0.0** is our first major architectural milestone release, introducing SQLite schema **v22**, a **4-layer identity model with a two-phase content-signature scanner**, **instance-injected `VfsProvider` with per-source singleflight**, **OS-thread `io_bridge` timeout safety**, the **Issue #32 remote/WebDAV transient error guard**, **typed `PlayableId` / `EphemeralMediaKind` boundaries**, **10 modularized Rust subsystems under automated architecture guards**, and a redesigned **Apple Music-inspired Classic Now Playing backdrop & clean lyrics view**.

### v2.0 Architectural Overhaul & Domain Focus

- **Dedicated Pure-Rust Hi-Fi Audio Focus**: Lekis Music v2.0 focuses strictly on lossless local/NAS music libraries, podcasts/audiobooks, and internet radio; local/NAS 4K HDR video & cinema poster walls live in sister project [Fira Player](https://github.com/aoxzh/fira-player).
- **10 Rust Mega-Files Modularized + Automated Architecture Guards**: Split 10 legacy 2,200–4,867-line Rust files (`engine`, `session`, `services/playback`, `url_source`, `rule`, `runtime`, `podcast`, `library_health`, `scanned`, `tag_edit`) into focused `< 900`-line submodules, guarded by automated Rust & Flutter `architecture_guard` test suites enforcing the `<= 1,000`-line ceiling, zero new process-global mutable registries, and centralized `io_bridge` timeouts.

### 4-Layer Identity & Two-Phase Content-Signature Scanner (SQLite v22)

- **Strict 4-Layer Identity Separation**: Separates Physical File (`(source_id, path)` + zero-extra-I/O `file.content_sig`), Catalog Track (`LibraryTrackId` + conservative `CatalogIdentity`), Cross-Device HLC Sync Key (`TrackUid`), and Runtime Playback Target (`PlayableId` + `EphemeralMediaKind`), preventing ephemeral playback targets from leaking into library state, playlists, or sync logs.
- **Two-Phase Scanner, Soft Tombstones & Permutation Invariance**:
  - Adds SQLite migration **v22 (`0022_v2_file_sig_and_tombstone.sql`)** with `file.content_sig` and `track.missing_since` tombstones;
  - Two-phase reconciliation (`file_ingest` -> `UserDataMigrator` + end-of-scan `orphan_gc`) preserves favorites, ratings, and playlist membership across moves, renames, and cross-batch path swaps;
  - Unifies filename fallback metadata parsing in `lekis_types::filename_meta` (shared by scanner fallback, ingest disambiguation, and SQLite UDFs), verified by forward, reverse, shuffled, and 1-by-1 permutation-invariant scan tests.

### Instance-Injected VFS, `io_bridge` Safety & Issue #32 Fix

- **Instance-Injected `Arc<dyn VfsProvider>`**: Removed the process-global `vfs_access` static registry in favor of constructor-injected `VfsProvider` with per-source async singleflight lazy opening, eliminating global lock contention and missing-VFS errors.
- **Cross-Runtime `io_bridge` Timeout Safety**: Routed all timed blocking async I/O in `lekis-playback` through `lekis_playback::io_bridge::block_on_timeout`, preventing Tokio timeout panics on dedicated OS decoder threads.
- **Issue #32 Fix — Remote/WebDAV Transient Error Guard**: Preserves underlying remote/WebDAV error codes and separates transient transport/auth/timeout errors from corrupt single tracks; performs a single bounded retry and pauses cleanly on failure instead of triggering false "unplayable track" auto-skip storms across the queue.

### Redesigned Classic Now Playing Backdrop & Clean Lyrics View

- **Apple Music-Inspired Fluid Album-Art Backdrop**: Removed coarse film-grain noise and muddy tints in the Classic Now Playing view in favor of multi-layer saturation-boosted, heavily Gaussian-blurred album artwork under an adaptive dark contrast scrim and radial vignette (smooth breathing drift that pauses at 0% GPU when paused, low-power, or animations disabled), paired with floating artwork shadows and translucent frosted white controls.
- **Clean Tap-to-Seek Lyrics with Optical Depth-of-Field**: Completely removed the right-side vertical scroll-seek bar, hairline overlay, overlapping timestamp pill, and scrollbars; tap or click any lyric line to seek directly, with a translucent hover glass pill and trailing non-overlapping tabular timestamp, top/bottom `ShaderMask` edge fades, subtle progressive distance blur on inactive lines (clearing smoothly to `0px` on hover or manual scroll), `3.5s` idle auto-resume, and full `70%–200%` font-scale support.
