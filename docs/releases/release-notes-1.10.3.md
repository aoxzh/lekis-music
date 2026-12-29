# Lekis Music v1.10.3 (2026-12-29)

**月兔音乐（Lekis Music）v1.10.3** 为稳定性与社区问题修订版（Patch），集中修复 **#28（重扫完成后 `Stop` 永不停止、`Rescan` 长期置灰，以及媒体服务器取消令牌与本地监听终止事件缺失）**、**#29（封面扫描被 `2000` 上限截断导致后续专辑饥饿）**、**#30（移动端队列中途下滑跳偏，重构为无按钮完整虚拟滚动列表）**，并针对 **#26（只读 WebDAV / NAS 重扫速度）** 优化目录遍历与封面并发入库，同时修复深索引队列首次定位截断等隐藏缺陷。

---

## 中文更新说明

### 社区反馈修复（#28、#29、#30、#26）

- **重扫完成状态与取消链路全面修复（#28）**：
  - 将文件系统扫描的 `ScanFinished` 事件严格延后至共享索引写入及后置封面/侧车水合（`ScanPhase::Artwork`）全部完成后发出，彻底解决封面扫完（如 `1234/1234`）后 `Stop` 仍亮起且点击无效、`Rescan` 需重启才恢复的问题。
  - 为后置水合与共享索引分片写入加入取消检查与活动扫描归属校验（防止被新扫描覆盖的旧任务误发终止事件），为媒体服务器同步（OpenSubsonic / Jellyfin / Emby / Plex）补齐可取消令牌，并修复本地文件监听重复发送 `ScanFinished` 及失败漏发 `ScanFailed` 的问题；客户端同步补强 `ScanFailed` 历史刷新与取消兜底归位。
- **解除 2000 张封面上限并并发加速入库（#29、#26）**：
  - 移除 `artwork_candidates` 的 `2000` 与 `sidecar_hydrate_targets` 的 `10,000` SQL 截断上限，大型曲库所有专辑均可完整扫描封面，不再被无封面专辑长期占满前 2000 名配额。
  - 对共享同一侧车封面文件（如 `cover.jpg`）的候选去重，并以有界并发（最多 8 路）拉取/编码入库；将原本每张封面执行一次的全表 `dismiss_stale_artwork_candidates()` 合并至批次末尾单次执行，并修复并发写入的原子临时文件名冲突。
- **只读 WebDAV / NAS 重扫目录遍历提速（#26）**：
  - 文件系统扫描直接复用父目录 `list_dir` 返回的子目录 `mtime_ms`，消除每个子目录一次多余的 `vfs.stat` 网络往返；增量/选择性后置水合仅扫描本次变更遍历到的目录，跳过未变化或未完整列举目录的额外网络探测。
- **移动端播放队列重构为完整平滑滚动列表（#30）**：
  - 移除移动端 `QueueList` 原有的 30 首预览窗口、`Load earlier` / `Load more` 分段按钮以及在可变行高下易算错偏移的手工跳滚逻辑，改用与桌面端一致的完整分页 `queueListProvider`（`PagedList`）与固定行高 `ReorderableListView.builder(itemExtent: ...)` + 滚动条，彻底修复在队列中间向下滑动反而跳到更下方的问题，支持任意长度队列流畅滑动、即时乐观拖拽重排及 200% 字号自适应。

### 核心与体验修复

- **深索引队列定位与无副作用读取**：为 `PagedList` 增加 `initialTotal`、`initialPage` 和只读 `peekAt`，修复桌面端与移动端打开超 200 首队列且当前播放位于靠后位置时首次自动跳转被截断在 ~200 行，以及 `ListMotion` 动画 diff 回调触发多余翻页请求的问题。

## 下载产物

| 平台 | 文件 | 说明 |
| --- | --- | --- |
| Android（arm64） | `lekis-1.10.3-android-arm64.apk` | Android 8.0+ 手机 / 平板 / 折叠屏 / 车机（支持系统默认打开音频） |
| Windows x64 | `lekis-1.10.3-windows-x64-setup.exe` | 每用户安装器（内置音频文件关联注册、原子应用内更新、任务栏播控） |
| Windows x64 | `lekis-1.10.3-windows-x64.zip` | 便携版：解压即用（应用内亦支持一键注册默认音频播放器） |
| Linux x64 | `lekis-1.10.3-x86_64.AppImage` | 单文件自包含（glibc 2.35+），`chmod +x` 直接运行 |
| Linux x64 | `lekis-1.10.3-linux-amd64.deb` | Debian / Ubuntu / Linux Mint 原生安装包 |
| Linux x64 | `lekis-1.10.3-1.x86_64.rpm` | Fedora / openSUSE / RHEL 原生安装包 |
| Linux x64 | `lekis-1.10.3-linux-x64.tar.gz` | 通用绿色压缩包 |
| macOS（Apple Silicon · **Beta**） | `lekis-1.10.3-macos-arm64.dmg` | Beta 版：拖入 Applications（未签名首次请右键 → 打开） |
| `lekis-node`（无头 NAS 中枢） | `lekis-node-1.10.3-*` / `ghcr.io/aoxzh/lekis-node:1.10.3` | 可选 OpenSubsonic + HTTP 同步中枢（`amd64` / `arm64`） |

所有文件均附带可验证的 `SHA256SUMS.txt`。

---

## English Release Notes

**Lekis Music v1.10.3** is a stability and community-fix patch release addressing **#28 (rescan stuck active with unresponsive `Stop` and disabled `Rescan` after artwork finishes, plus media-server cancel tokens & local watcher terminal events)**, **#29 (2,000-album artwork scan cap starving larger libraries)**, **#30 (mobile queue jumping downward on downward swipe — replaced with a unified full scrollable virtualized queue)**, and **#26 (faster read-only WebDAV/NAS rescans via zero-extra-stat directory walks & concurrent artwork ingestion)**, alongside deep-index queue scroll fixes.

### Community Fixes (#28, #29, #30, #26)

- **Rescan Completion & Cancellation Lifecycle (#28)**:
  - Deferred `ScanFinished` in filesystem scans until after shared-index writing and post-scan artwork/sidecar hydration (`ScanPhase::Artwork`) finish, preventing post-scan artwork progress from re-enabling the `scanning` spinner without a terminal event.
  - Added cooperative cancellation across post-scan hydration, shared-index shard writes, and MediaServer syncs (OpenSubsonic / Jellyfin / Emby / Plex), guarded against superseded-scan races, fixed local file watcher duplicate `ScanFinished` / missing `ScanFailed` events, and hardened Flutter scan-history refresh and `cancelScan` UI fallback.
- **Unlimited & Concurrent Artwork / Sidecar Scanning (#29, #26)**:
  - Removed the hardcoded `2000` SQL cap in `artwork_candidates` and `10,000` cap in `sidecar_hydrate_targets` so coverless albums can no longer permanently starve the rest of a large library.
  - Deduplicated shared directory cover files (e.g. `cover.jpg`), bounded concurrent cover fetching/encoding (up to 8 in-flight), batched `dismiss_stale_artwork_candidates()` once per ingest instead of per artwork, and eliminated concurrent temp-file collisions in atomic cover writes.
- **Faster Read-Only WebDAV & NAS Rescans (#26)**:
  - Reused `entry.meta.mtime_ms` already returned by parent `list_dir` calls during BFS traversal, eliminating one redundant `vfs.stat` network round-trip per subdirectory; scoped incremental post-scan hydration to walked directories to avoid unnecessary `PROPFIND`/`list_dir` calls.
- **Full Scrollable Mobile Queue (#30)**:
  - Replaced the 30-row mobile `QueueList` preview window, "Load earlier" / "Load more" buttons, and variable-height manual jump compensation with the same full-queue paged `queueListProvider` (`PagedList`) used on desktop inside a fixed-extent `ReorderableListView.builder` + `Scrollbar`, eliminating downward-swipe jump glitches while keeping O(1) optimistic drag-to-reorder and 200%+ font-scale support.

### Core & Client Fixes

- **Deep-Index Queue Jump & Side-Effect-Free Diffing**: Added `initialTotal`, `initialPage`, and side-effect-free `peekAt` to `PagedList`, fixing initial scroll clamping at ~200 rows when opening long queues at a deep index and preventing `ListMotion` diff callbacks from triggering spurious page fetches.
