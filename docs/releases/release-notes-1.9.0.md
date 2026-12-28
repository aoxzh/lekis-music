# Lekis Music v1.9.0 (2026-12-28)

**月兔音乐（Lekis Music）v1.9.0 正式发布！** 本版本全面完成 v1.8.1 深度审查报告中的全部 15 项缺陷修复（含 P0 级 CUE 整轨文件保护、歌单跨设备同步与服务器分页、播放引擎与缓存鲁棒性、桌面大字号与 Linux 四栏排版优化）及社区需求 **#24（移动端播放队列全屏高度）**，并随仓落地全部 18 项回归测试与扩展自动化验证。

---

## 中文更新说明

### 曲库安全保护与身份修复

- **P0 · CUE 整轨与多曲共享文件删除保护**：查重 SQL 自动排除多首曲目共享的底层文件及 CUE 整轨文件；核心删除接口在执行 VFS 磁盘删除前规范化路径并强制校验关联曲目数与 CUE 分轨状态，拒绝单曲删除共享文件；资料库重复清理弹窗默认关闭「删除磁盘文件」（改为仅从资料库移除），对 CUE/共享候选展示明确保护提示。
- **P1 · 文件路径对调保留收藏与歌单引用**：扫描入库将用户数据迁移延迟到整批路径更新完毕后再判定，禁止已知 `mbid_recording` 冲突或既有独立曲目之间的误继承，覆盖顺序、反向及跨 500 条扫描批次的路径对调。
- **P1 · 跨源自动合并整簇冲突校验**：元数据与声学指纹跨源合并均改为顺序无关的连通分量全簇校验，严格检查 `mbid_recording` 冲突、版本词隔离与用户手动拆分记录（`unified_split_pair`），无 MBID 曲目不再把互斥录音错误桥接合并。

### 歌单同步、服务器分页与备份去重

- **P1 · 歌单条目独立 `item_uid`（数据库迁移 v20）**：解耦条目身份 `item_uid` 与排序键 `position_key`（同位置按 `item_uid` 确定性排序，兼容旧数据与旧节点），两台设备离线并发追加歌曲在任意同步顺序与日志压缩后均完整保留且顺序一致。
- **P1 · 歌单重排同步事务化**：在单次 SQLite 事务内原子更新条目并写入 `sync_outbox`，消除越界 `5000` 条整页读取导致的同步漏发，兼容歌单内重复曲目与超 500 首大歌单。
- **P1 · 媒体服务器歌单拉取幂等与分页推送**：共享合法分页迭代器（每页 `<= 500`，读取失败立即中止）使 `sync_source_playlists` 多次拉取 1 / 500 / 501 / 1,001 首远端歌单保持幂等并保留有意重复曲目；修复本地歌单推送报 `limit must be 1..=500` 的问题，分页解析并以 200 首/批稳定推送至媒体服务器。
- **P2 · 备份还原后同步播放次数去重**：全量 JSON 备份新增 `play_events` 事件台账（兼容旧备份），恢复后首次同步不再重复累加已计入的播放次数，后续真实播放正常递增。

### 播放引擎、离线下载与流媒体缓存

- **P1 · 拦截 HTTP 200 非音频错误载荷**：离线下载器、流媒体自动缓存与网络解码共用响应校验（拦截 JSON/HTML/XML/纯文本、空响应、不完整 206 与截断传输，保留二进制音频探测）；已损坏缓存自动作废并执行一次有界回源重试。
- **P1 · 清空队列不再触发漫游续播**：区分 `Natural` / `Cleared` / `Stopped` 结束原因并以原子条件命令校验队列版本与结束序号，手动清空队列或切选新曲目不会被异步漫游续播覆盖。
- **P1 · 队尾自然结束后恢复播放与上一首**：自然结束时保留可恢复的末曲游标并统一快照曲目与索引，顺序、单曲与随机队列均支持直接点击播放重播或点击上一首回退。
- **P2 · 单曲循环手动切歌自动跳过坏歌**：`RepeatMode::One` 下手动下一首/上一首遇不可播曲目时，按用户方向越过坏歌寻找不同候选曲目（带上限与单次提示）并保持单曲循环状态。
- **P2 · 批量下载精确统计新建任务数**：区分 `Queued` / `AlreadyAvailable` / `Skipped`，纯本地曲目批量下载提示「已可离线使用」，混合选择仅统计实际新建入队的远端任务。

### 桌面大字号 / Linux 排版与移动端界面升级

- **桌面端 100%–200% 大字号适配与独立「列表密度」**：文件夹标题按实际字体测量自动将操作按钮换行，确保长专辑/年份名不被截断；四栏空间不足时自动将队列收折为右侧抽屉且保留用户拖宽设置；取消曲目与队列 1.3× 字号截断并基于真实字体度量动态计算行高（同步覆盖播放历史、专辑、艺人、歌单、搜索及队列「定位当前歌曲」），新增 **设置 → 外观 → 列表密度（舒适 / 紧凑）**。
- **文件夹公共元信息去重与队列行精修**：同专辑同音质文件夹在顶栏汇总显示一次并减少逐行重复；桌面队列行支持悬停/聚焦展开移动与移除操作、强化当前播放紫调高亮并柔和分隔线。
- **移动端播放队列全屏高度（#24）**：移动端播放队列弹窗由固定 62% 高度升级为全屏可用高度，保留当前曲目与列表滚动位置并支持关闭按钮与下拉收起。
- **手机宽度恢复上次目录 & 正式资料库流派卡片网格**：窄窗文件夹页改用声明式嵌套路由联动 `selectedFolderProvider`，手机冷启动直达上次目录并支持返回与 390/800/1280 跨宽切换；资料库流派入口正式接入响应式 `GenreCard` 网格并保持按音源范围筛选。

## 下载产物

| 平台 | 文件 | 说明 |
| --- | --- | --- |
| Android（arm64） | `lekis-1.9.0-android-arm64.apk` | Android 8.0+ 手机 / 平板 / 折叠屏 / 车机（支持系统默认打开音频） |
| Windows x64 | `lekis-1.9.0-windows-x64-setup.exe` | 每用户安装器（内置音频文件关联注册、原子应用内更新、任务栏播控） |
| Windows x64 | `lekis-1.9.0-windows-x64.zip` | 便携版：解压即用（应用内亦支持一键注册默认音频播放器） |
| Linux x64 | `lekis-1.9.0-x86_64.AppImage` | 单文件自包含（glibc 2.35+），`chmod +x` 直接运行 |
| Linux x64 | `lekis-1.9.0-linux-amd64.deb` | Debian / Ubuntu / Linux Mint 原生安装包 |
| Linux x64 | `lekis-1.9.0-1.x86_64.rpm` | Fedora / openSUSE / RHEL 原生安装包 |
| Linux x64 | `lekis-1.9.0-linux-x64.tar.gz` | 通用绿色压缩包 |
| macOS（Apple Silicon · **Beta**） | `lekis-1.9.0-macos-arm64.dmg` | Beta 版：拖入 Applications（未签名首次请右键 → 打开） |
| `lekis-node`（无头 NAS 中枢） | `lekis-node-1.9.0-*` / `ghcr.io/aoxzh/lekis-node:1.9.0` | 可选 OpenSubsonic + HTTP 同步中枢（`amd64` / `arm64`） |

所有文件均附带可验证的 `SHA256SUMS.txt`。

---

## English Release Notes

**Lekis Music v1.9.0** delivers all 15 audit fixes from the v1.8.1 deep review (including P0 CUE shared-file deletion protection, playlist sync item identity & server pagination fixes, playback/cache resilience, desktop large-text & Linux 4-pane typography polish) plus community feature **#24 (full-screen mobile queue sheet)**, backed by all 18 official regression tests and expanded automated test suites.

### Library Protection & Track Identity

- **P0 · CUE & Shared Multi-Track File Protection**: Excludes shared files (`COUNT(DISTINCT track_id) > 1`) and CUE-backed files from duplicate deletion candidates, enforces normalized path & shared/CUE checks in core before any VFS deletion, defaults duplicate cleanup UI to library-only removal (`deleteDisk = false`), and blocks/warns on CUE/shared entries.
- **P1 · Swapped File Paths Preserve Favorites, Ratings & Playlists**: Defers relink user-data migration until batch completion and blocks automatic inheritance across conflicting `mbid_recording` or preexisting distinct tracks, covering normal, reverse, and cross-500-batch swaps.
- **P1 · Cluster-Wide Cross-Source Auto-Merge Validation**: Validates `mbid_recording`, version tags, and manual split records (`unified_split_pair`) across entire connected components (for both metadata and acoustic fingerprint merges) so no-MBID tracks can never bridge distinct recordings.

### Playlist Sync, Pagination & Backup Deduplication

- **P1 · Independent Playlist `item_uid` (Schema Migration v20)**: Decouples globally unique `item_uid` from `position_key` with deterministic `(position_key, item_uid)` ordering and automatic legacy backfill so concurrent offline additions survive sync and compaction in any order.
- **P1 · Transactional Playlist Reorder Sync**: Atomically updates playlist items and enqueues sync ops inside the same SQLite transaction, removing out-of-range 5,000-row reads and supporting duplicate tracks and >500-item playlists.
- **P1 · Idempotent Remote Playlist Pull & Batched Server Push**: Shared `<= 500` `PlaylistItemPager` (never swallowing read errors) makes repeated pulls idempotent across 1/500/501/1,001 tracks while preserving intentional duplicates, and fixes pushing local playlists to OpenSubsonic/media servers with batched 200-track writes.
- **P2 · Play Event Deduplication Ledger in Full Backups**: Persists applied `play_events` in full JSON backups (backward-compatible with older backups) so post-restore sync never double-counts plays while subsequent real plays increment normally.

### Playback Engine, Offline Downloads & Stream Cache

- **P1 · Reject HTTP 200 Non-Audio Payloads & Recover Corrupt Caches**: Shared HTTP header, prefix sniffing, and transfer-length validation across offline downloads, automatic stream cache, and direct streaming; corrupt/poisoned cached files are invalidated with a bounded retry against the original source.
- **P1 · Manual Queue Clear Never Triggers Auto-Continue**: Tracks explicit `PlaybackEndReason` (`Natural`, `Cleared`, `Stopped`) and validates queue version & end sequence atomically before applying Auto-Continue queues.
- **P1 · Play & Previous Work After Natural End of Queue**: Preserves a recoverable tail cursor and consistent snapshot `track_id`/`queue_index` across single-track, sequential, and shuffle queues.
- **P2 · Manual Next Auto-Skips Unplayable Tracks in Repeat One**: Advances past broken tracks in the user's requested direction without self-looping while keeping `RepeatMode::One` active and bounded.
- **P2 · Accurate Bulk Download Scheduling Counts**: Distinguishes `Queued`, `AlreadyAvailable`, and `Skipped` so pure-local bulk downloads report already available offline and mixed selections report only newly queued remote tracks.

### Desktop Large-Text, Linux UI & Mobile Enhancements

- **Desktop 100%–200% Large-Text Layout & Independent List Density**: Wraps `_FolderHeader` actions cleanly below long titles (e.g. `1.绝对的声音-TAS 1996`), collapses squeezed 4-pane queue panels into an overlay drawer while preserving custom pane widths, removes 1.3x text clamping in `TrackTile` and `QueuePanel` using shared font-metric dynamic row heights (across folders, library, albums, artists, playlists, search, playback history, and Queue Locate Current Track), and adds **Settings → Appearance → List density (Comfortable / Compact)**.
- **Folder Metadata Deduplication & Queue Row Polish**: Shows uniform album/quality metadata once in folder headers instead of repeating per row; reveals queue move/remove controls on hover or keyboard focus with stronger accent highlight for the playing track.
- **Full-Screen Mobile Queue Sheet (#24)**: Expands mobile queue sheet from 62% to full usable safe-area screen height with scroll preservation, close button, and drag-to-dismiss.
- **Phone Folder Restoration & Scoped `GenreCard` Grid**: Declarative nested narrow folder navigation synced with `selectedFolderProvider` across 390/800/1280 widths; wires responsive `GenreCard` grid into `ScopedLibraryView` preserving source-scoped filtering.
