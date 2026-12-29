# Lekis Music v1.11.0 (2026-12-29)

**月兔音乐（Lekis Music）v1.11.0** 为重要功能、性能与全栈稳定性升级版本（Minor，含 SQLite **v21** 热路径索引迁移），带来 **DAC / DSD 实时音频规格胶囊与信号路径升级（#23）**、**全端视觉工艺与重绘隔离优化**，彻底解决 **#28（重扫完成永不停止与取消失效）**、**#29（2000 张封面上限）**、**#30（移动端队列下滑跳偏）** 与 **#26（只读 WebDAV 重扫提速）**，并对播放引擎、DSP、网络存储、多设备同步、插件宿主、投屏及客户端异步生命周期进行了全仓深度加固。

---

## 中文更新说明

### 音频规格直读、信号路径与界面精修（#23）

- **实时 DAC / DSD 音频规格胶囊与信号路径升级（#23）**：
  - 在底栏、正在播放页与音频信号路径页新增直观的实时格式/采样率/位深/声道与输出链路徽标，支持 **DSD64 / DSD128 / DSD256 / DSD512** 速率直显与 **`DSD · DoP`** 清晰标注，明确区分**比特完美直出**与**共享模式重采样**，便于与外接 DAC 面板实时核对。
- **全端视觉打磨与重绘性能隔离**：
  - 精修侧栏、导航栏、播控底栏、独立音量浮层、Mini 播放器、首页货架、正在播放页、全屏舞台、歌词、均衡器/PEQ、设置、搜索与歌单详情界面；引入按事件域拆分的 `core_events.dart` 重建隔离、封面路径 LRU 缓存与队列行高缓存，大曲库滑动与播放跳动更跟手。

### 社区反馈修复与大库性能优化（#28、#29、#30、#26、#25、#18）

- **重扫完成状态与即时取消全链路修复（#28）**：
  - 引入 RAII 扫描守卫 `ScanGuard` 与可唤醒取消句柄 `ScanCancelHandle`，将 `ScanFinished` 严格延后至共享索引写入及后置封面/侧车水合（`ScanPhase::Artwork`）全部完成后发出；在遍历、标签、索引、封面/侧车及媒体服务器同步（OpenSubsonic / Jellyfin / Emby / Plex）全面接入可中断 I/O，挂起的 WebDAV 请求亦可即时取消；修复本地监听重复事件与客户端取消状态兜底归位。
- **解除 2000 张封面上限、键集分页与有界并发入库（#29、#26）**：
  - 封面回填升级为键集分页（每批 256，恒定内存、彻底解除 2,000 上限）+ 1–8 路有界并发下载与 WebP 编码 + 共享侧车封面去重 + 批末单次过期清理 + 唯一临时文件原子落盘；同时移除侧车回填 10,000 条上限，并在选择性/增量扫描时跳过未遍历目录避免多余 `list_dir` / `PROPFIND`。
- **SQLite v21 热路径索引与只读 WebDAV 重扫提速（#26）**：
  - 新增数据库迁移 **v21**（10 条热路径二级索引）；BFS 目录遍历直接复用父目录 `list_dir` 返回的 `mtime_ms` 消除多余 `stat`，支持未变更 `.cue` 指纹跳过、并发标签读取与共享索引只读快速探测跳过。
- **移动端播放队列重构为完整平滑虚拟滚动列表（#30、#25）**：
  - 移除移动端 30 首预览窗口与分段按钮，统一复用 `queueListProvider`（`PagedList`）+ 固定行高 `ReorderableListView.builder` + 滚动条，根治中途下滑反向跳偏；支持按当前位置直接初始化滚动偏移（打开深索引长队列零误拉第 0 页）、O(1) 乐观拖拽高亮对齐、带 `initialTotal` 时的错误重试与同步后即时刷新。
- **冷启动外部打开与自启播放兼容（#18）**：外部「打开方式」或语音搜索冷启动起播时跳过旧会话覆盖，同时保留后续播放会话持久化。

### 播放核心、网络存储、插件、投屏与稳定性全面加固

- **音频核心与 DSP**：全面加固 `url_source` / `media_source` / `symphonia` / `opus` 解码、`f64` EQ、重采样器、CoreAudio 与 Android USB DAC 输出；DoP 开启时切至 DSD 曲目自动重协商独占流；启动前预定位（`start_paused` / `initial_position_ms`）消除恢复或切设备漏声。
- **存储、同步、插件、投屏与客户端**：加固 WebDAV / SMB / NFS / SFTP、媒体服务器与 `lekis-node`；升级多设备同步通道游标迁移防历史复活或播放次数翻倍；将平台密钥库注入 `PluginManager` 保护插件密码设置，并加固插件权限/签名、CUE 变更用户数据继承、标签写回、播客/电台、Chromecast/DLNA/Connect/SpatialGroup/Scrobble、全局热键及 Flutter 异步生命周期与 200% 大字号排版。

## 下载产物

| 平台 | 文件 | 说明 |
| --- | --- | --- |
| Android（arm64） | `lekis-1.11.0-android-arm64.apk` | Android 8.0+ 手机 / 平板 / 折叠屏 / 车机（支持系统默认打开音频） |
| Windows x64 | `lekis-1.11.0-windows-x64-setup.exe` | 每用户安装器（内置音频文件关联注册、原子应用内更新、任务栏播控） |
| Windows x64 | `lekis-1.11.0-windows-x64.zip` | 便携版：解压即用（应用内亦支持一键注册默认音频播放器） |
| Linux x64 | `lekis-1.11.0-x86_64.AppImage` | 单文件自包含（glibc 2.35+），`chmod +x` 直接运行 |
| Linux x64 | `lekis-1.11.0-linux-amd64.deb` | Debian / Ubuntu / Linux Mint 原生安装包 |
| Linux x64 | `lekis-1.11.0-1.x86_64.rpm` | Fedora / openSUSE / RHEL 原生安装包 |
| Linux x64 | `lekis-1.11.0-linux-x64.tar.gz` | 通用绿色压缩包 |
| macOS（Apple Silicon · **Beta**） | `lekis-1.11.0-macos-arm64.dmg` | Beta 版：拖入 Applications（未签名首次请右键 → 打开） |
| `lekis-node`（无头 NAS 中枢） | `lekis-node-1.11.0-*` / `ghcr.io/aoxzh/lekis-node:1.11.0` | 可选 OpenSubsonic + HTTP 同步中枢（`amd64` / `arm64`） |

所有文件均附带可验证的 `SHA256SUMS.txt`。

---

## English Release Notes

**Lekis Music v1.11.0** is a milestone feature, performance, and stability minor release (including SQLite schema migration **v21** with 10 hot-path secondary indexes). It introduces the live **DAC / DSD Audio Spec Pill & Signal Path upgrade (#23)**, comprehensive UI craft and rebuild-isolation polish, full resolutions for **#28 (rescan stuck active & cancellation)**, **#29 (2,000-album artwork scan cap)**, **#30 (mobile queue downward-swipe jump)**, and **#26 (faster read-only WebDAV/NAS rescans)**, plus deep workspace-wide hardening across playback, DSP, VFS, sync, plugins, casting, and Flutter lifecycle safety.

### Audio Spec Readout, Signal Path & UI Craft (#23)

- **Live DAC / DSD Audio Spec Pill & Signal Path Overhaul (#23)**:
  - Added an at-a-glance live format, sample-rate, bit-depth, channel, and output-path badge across the Player Bar, Now Playing, and Signal Path views (inspired by foobar2000 DAC verification workflows). Displays exact **DSD64 / DSD128 / DSD256 / DSD512** rates and **`DSD · DoP`** labels (instead of ambiguous `DoP`) while clearly distinguishing **Bit-Perfect** direct output from **Resampled** shared-mode output.
- **Cross-Platform UI Polish & Rebuild Isolation**:
  - Refined Sidebar, Tab Bar, Player Bar, floating Volume Popover, Mini Player, Home shelves, Now Playing (artwork, backdrop, controls, spectrum visualizer), Fullscreen Stage, Lyrics, EQ/PEQ editor, Settings, Search, and Playlists; introduced domain-split `core_events.dart` rebuild isolation, LRU artwork path caching, and memoized queue row heights.

### Community Fixes & Large-Library Performance (#28, #29, #30, #26, #25, #18)

- **Rescan Completion & Instant Cancellation Lifecycle (#28)**:
  - Added RAII `ScanGuard` and wakeable `ScanCancelHandle` (`AtomicBool` + `Notify`), deferring `ScanFinished` until after shared-index writing and post-scan artwork/sidecar hydration (`ScanPhase::Artwork`); wired cancellable I/O (`run_cancellable_io`) across directory walking, tag reading, shared-index writes, cover/sidecar hydration, and MediaServer syncs (OpenSubsonic / Jellyfin / Emby / Plex) so cancelling aborts hung WebDAV requests promptly; hardened local watcher terminal events and Flutter `cancelScan` UI fallback.
- **Unlimited Keyset-Paginated & Concurrent Artwork / Sidecar Scanning (#29, #26)**:
  - Replaced the 2,000-album SQL artwork cap with keyset pagination (`ARTWORK_BATCH_SIZE = 256`, bounded memory, no coverless-album starvation) combined with shared-cover deduplication, 1–8× bounded concurrent cover fetching/WebP encoding, single-pass batch-end `dismiss_stale_artwork_candidates()`, and unique atomic temp files; removed the 10,000 sidecar target cap and restricted selective/additive hydration to walked directories to avoid spurious `list_dir`/`PROPFIND` calls.
- **SQLite v21 Hot-Path Indexes & Faster Read-Only WebDAV Rescans (#26)**:
  - Added SQLite migration **v21** (`0021_hot_query_indexes.sql`, 10 composite/partial indexes); reused parent `list_dir` mtimes to eliminate per-subdirectory `stat` round-trips, added unchanged `.cue` fingerprint skipping, concurrent tag parsing, and fast read-only probing/caching on WebDAV shares.
- **Unified Full Scrollable Mobile Queue (#30, #25)**:
  - Replaced the 30-row preview window and Load buttons with desktop-parity `queueListProvider` (`PagedList`) inside a fixed-extent `ReorderableListView.builder` + `Scrollbar`, eliminating downward-swipe jumps; initializes scroll offset directly at the active track (zero wasted page-0 fetch on 2,000-track queues), fixes initial-error Retry with `initialTotal`, aligns optimistic drag-reorder highlight, and refreshes queue state after multi-device sync.
- **External Open-With Cold Start (#18)**: Skips restoring the previous session when launched via external audio Open-With or voice search while keeping subsequent autosaves active.

### Core, Storage, Plugins, Cast & Client Hardening

- **Playback & DSP**: Hardened `url_source`, `media_source`, Symphonia/Opus decoders, `f64` EQ, resampler, CoreAudio, and Android USB DAC; exits non-DoP gapless splice when advancing into DSD with DoP enabled; added pre-start `start_paused` and `initial_position_ms` seeking to prevent audible leaks on session restore or device switches.
- **VFS, Sync, Plugins, Cast & Flutter Safety**: Hardened WebDAV, SMB, NFS, SFTP, media servers, and `lekis-node`; migrated legacy `"nas-folder"` sync cursors to prevent resurrected play history or double play counts; wired OS keystore credentials into `PluginManager` for plugin password settings; hardened plugin permissions/signing, CUE edit user-data carry-over, tag writeback, podcasts/radio, Chromecast/DLNA/Connect/SpatialGroup/Scrobble, global hotkeys, disposed-ref async guards, and 200% text-scale layouts.
