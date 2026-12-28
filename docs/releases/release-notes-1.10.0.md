# Lekis Music v1.10.0 (2026-12-28)

**月兔音乐（Lekis Music）v1.10.0 正式发布！** 本版本完整落地社区需求 **#23（播放队列右键定位硬盘文件与安全删除本地歌曲）**，并同步带来目录树定位与重扫、批量删除本地文件、队列操作一键撤销、移动端队列双向翻页与定位当前曲目、桌面多选与可操作队列筛选，以及涵盖播放引擎/DSP、曲库/CUE 安全、跨设备同步、凭据/SFTP 安全加固与跨平台 UI 的数十项核心修复。

---

## 中文更新说明

### 本地文件定位、安全删除与目录联动（#23）

- **在文件管理器中定位歌曲与文件夹（#23）**：播放队列（接下来播放 / 播放历史 / 筛选结果）、移动端队列、曲目列表、正在播放更多菜单与制作信息（Credits）页、文件夹目录树/顶栏以及命令面板（`Ctrl+K` / `⌘+K`）均支持一键定位到硬盘文件/目录。升级跨平台实现：Windows 规范化路径并兼容含逗号文件名回退、Linux 通过 D-Bus `org.freedesktop.FileManager1.ShowItems` 高亮选中（失败自动回退 `xdg-open`）、macOS 支持 `open -R` 与存在性预检。新增**在资料库目录树中定位**（兼容本地与 NAS 音源）及快速重扫音源。
- **从磁盘安全删除本地歌曲（#23）**：桌面端默认移至系统回收站 / 废纸篓（支持切换为永久删除并附醒目警示；移动端仅提供永久删除）。确认弹窗展示完整可选中路径、大小、格式、多源保留及当前播放影响提示。核心层强制校验 CUE 整轨与多曲共享文件引用计数，删除前同步释放解码/预加载文件句柄（消除 Windows 占用报错），自动将曲目移出播放队列（清空时安全停止且不触发漫游续播）并清理离线下载与流媒体缓存，绝不误删 `cover.jpg` 等目录侧车文件；重复清理物理删除复用同一安全流程。
- **多选批量删除本地文件**：`PagedTrackList` 新增桌面 `Ctrl/⌘+Click` 切换、`Shift+Click` 连选与 `Esc` 清除选择；多选工具栏新增**批量删除本地文件**，汇总可删数量、预计释放空间及自动跳过的 CUE / 共享 / 远端 / 缺失条目。

### 播放队列、移动端与桌面交互升级

- **队列一键撤销与筛选增强**：清空后续曲目、去重与清空队列后提供 **撤销（Undo）** 提示条（完整还原顺序、当前下标、循环与随机模式）；队列筛选结果支持显示封面、右键与 `⋯` 操作菜单及 `Esc` 清空/失焦；修正弹窗确认后队列已变化与队首重复当前曲目清理偏差。
- **移动端队列双向翻页与定位当前曲目（#24 后续）**：突破 30 首预览窗口上限，支持向上「加载更早」与向下「加载更多」，顶栏新增「定位当前歌曲」按钮；扩大玻璃模式手柄热区至 `32dp`、优化平板弹窗边距并提升当前曲目文字对比度；修复 Android 返回键在窄窗文件夹页逐级退回根目录与 `AppShell` `PopScope` 陈旧状态。
- **桌面端与多语言精修**：全屏舞台封面自适应视口高度并接入 `PlayerShortcuts`；桌面正在播放右侧队列支持拖拽调宽并持久化；窄窗底栏睡眠定时打开完整菜单、音量浮层支持 `Esc` 关闭且防 `100%` 换行；修复 840–1199 dp 窗口误现不可关闭侧栏覆盖层；`PlayerShortcuts` 尊重自定义键位并优化 `readOnly`/IME 焦点；队列历史接入动态行高并移除 1.3× 上限；补齐剩余 43 处内联文案的四语言对齐。

### 曲库安全、同步与安全加固

- **CUE / 共享文件全方位保护**：声学指纹排除 CUE 与多曲共享文件，合并/拆分完整保留 `start_ms` / `end_ms` / `cue_path` 与古典作品字段；写回/恢复音频标签拒绝修改 CUE 或共享整轨底层文件（仅资料库覆盖层保持可用）。
- **扫描可靠性与跨批次路径对调**：修复根目录 `""` 更新与父目录 `mtime` 误剪枝漏扫问题，将孤儿清理延迟到整批扫描完成后执行以保护跨 500 条批次路径对调的曲目身份、歌词与封面；文件监听支持移动硬盘 `open_or_relink` 重定位。
- **安全与凭据保护**：SFTP 拒绝未经校验的 OpenSSH 主机证书；跨设备入站设置同步启用显式白名单（`sync.*` 与 `ui.*`，排除 `sync.field_hlc.*`）；钥匙串已有密文条目时禁止异常重建主密钥；播客下载增加 HTTP/前缀/长度校验、URL 脱敏与 Windows 原子覆盖重命名。
- **歌单、NAS 协议与 `lekis-node` 修复**：`PlaylistEntryDto` 暴露独立 `item_uid`，歌单增删移与 M3U8/XSPF 导出按 `item_uid` 精准操作与去重；修复 WebDAV Digest nonce 轮换、NFSv3 短写、SMB 列举、`VfsPath` 拼接校验及 `lekis-node` OpenSubsonic 分页/歌单封面标识/单曲用户状态。
- **备份、下载与客户端稳定性**：修复健康检查 WebDAV 筛选、补全队列接受与空专辑匹配、远端 FTS5 刷新、全量备份索引重建及歌单批量导出重名覆盖；完善设置备份导入后的全量状态同步；修复 `DownloadsController`/`LanDiscoveryNotifier` 误销毁、全局热键收藏同步、DLNA 接收端竞态、`page_transitions` 动画泄漏与设置页 `Ctrl+F` 误触发。

### 播放引擎、DSP 与投屏修复

- **无缝播放 / 交叉淡入淡出 / A-B 复读**：修复两首循环（`[A, B, A]`）预加载媒体误复用、交叉淡入淡出后半段 Seek/ClearNext/QueueNext 与格式变更重采样复用异常、暂停 Seek 截断与进度失同步、删除/移动队列项遗漏已拼接下一首，以及 A-B 复读回环被误清空的问题；`restore_playback_state` 保留随机队列顺序与非零游标，并修复 Autoplay 竞态误续播。
- **解码、DSP 与仪表精度**：修复 UTF-8 安全 JSON 错误前缀截取与流式短读累计、HTTP 206 / VFS 短读误判 EOF；新增 `TempoProcessor::flush` 保护无缝与结尾尾音；修正比特完美独占模式 VU/FFT 采样模式与空间声场独立 L/R 低通滤波。
- **投屏、编组与热键**：修复 DLNA 无缝复用同 `TrackId` 与锁竞争；空间声场部分加入失败时完整回滚状态；修复 Windows/Linux 热键重订阅、X11 修饰键精确匹配、Wayland D-Bus 信号释放及 `music_export` 侧车封面回退。

## 下载产物

| 平台 | 文件 | 说明 |
| --- | --- | --- |
| Android（arm64） | `lekis-1.10.0-android-arm64.apk` | Android 8.0+ 手机 / 平板 / 折叠屏 / 车机（支持系统默认打开音频） |
| Windows x64 | `lekis-1.10.0-windows-x64-setup.exe` | 每用户安装器（内置音频文件关联注册、原子应用内更新、任务栏播控） |
| Windows x64 | `lekis-1.10.0-windows-x64.zip` | 便携版：解压即用（应用内亦支持一键注册默认音频播放器） |
| Linux x64 | `lekis-1.10.0-x86_64.AppImage` | 单文件自包含（glibc 2.35+），`chmod +x` 直接运行 |
| Linux x64 | `lekis-1.10.0-linux-amd64.deb` | Debian / Ubuntu / Linux Mint 原生安装包 |
| Linux x64 | `lekis-1.10.0-1.x86_64.rpm` | Fedora / openSUSE / RHEL 原生安装包 |
| Linux x64 | `lekis-1.10.0-linux-x64.tar.gz` | 通用绿色压缩包 |
| macOS（Apple Silicon · **Beta**） | `lekis-1.10.0-macos-arm64.dmg` | Beta 版：拖入 Applications（未签名首次请右键 → 打开） |
| `lekis-node`（无头 NAS 中枢） | `lekis-node-1.10.0-*` / `ghcr.io/aoxzh/lekis-node:1.10.0` | 可选 OpenSubsonic + HTTP 同步中枢（`amd64` / `arm64`） |

所有文件均附带可验证的 `SHA256SUMS.txt`。

---

## English Release Notes

**Lekis Music v1.10.0** delivers community request **#23 (reveal local tracks in file manager & safe delete from disk)** along with Locate in Library Folder, batch local delete, one-tap queue Undo, full paged mobile queue navigation, desktop Ctrl/Shift multi-select, actionable queue search, and dozens of verified fixes across playback/DSP, CUE/library safety, sync, security, and cross-platform UI reliability.

### Local File Reveal, Safe Delete & Folder Integration (#23)

- **Show in File Manager & Locate in Library Folder (#23)**: Added across Queue (`Up Next`, `History`, `Filter`), mobile Queue sheet, `TrackTile` context menus, Now Playing More menu & Credits sheet, Folder Tree/headers, and Command Palette (`Ctrl+K` / `⌘+K`). Upgraded `reveal_file` cross-platform (Windows path normalization & comma-safe fallback, Linux D-Bus `org.freedesktop.FileManager1.ShowItems` with `xdg-open` fallback, macOS `open -R` & existence check). Added one-click **Locate in Library Folder** (local & NAS) and **Rescan Source**.
- **Safe Local File Deletion (#23)**: Defaults to OS Trash / Recycle Bin on desktop (optional permanent delete with warning; permanent-only on mobile) with a confirmation panel showing the full selectable path, size, format, remaining sources, and active-playback impact. Enforces CUE and shared-file refcount protection in core, synchronously releases decode/preload handles before deleting (eliminating Windows file-lock errors), evicts deleted tracks from the queue without triggering Auto-Continue, cleans offline and stream caches, and never touches folder sidecars like `cover.jpg`. Duplicate cleanup disk deletion reuses the same safe eviction and cache cleanup path.
- **Desktop Multi-Select & Batch Local Delete**: Adds `Ctrl/⌘+Click` toggle, `Shift+Click` range selection, `Escape` clear, and **Delete Local Files…** in `PagedTrackList` with a unified skip summary for CUE, shared, remote, and missing entries.

### Queue, Mobile & Desktop UX Upgrades

- **Queue Undo & Actionable Queue Filter**: One-tap **Undo** SnackBars for Clear Upcoming, Remove Duplicates, and Clear Queue (preserving exact order, index, shuffle, and repeat modes); Queue Filter displays artwork, right-click/`⋯` menus, and `Escape` to clear/unfocus; re-validates queue version after confirmation dialogs and deduplicates earlier occurrences of the playing track.
- **Paged Mobile Queue & Jump to Current Track (#24 follow-up)**: Adds bidirectional "Load earlier" / "Load more" paging beyond the 30-track preview cap, a header Jump to Current Track button, a wider 32 dp `SheetGrabber` hit target, improved active-track contrast, tablet sheet insets, step-by-step Android Back navigation inside narrow folders, and a fix for stale `AppShell` `PopScope` state.
- **Desktop & Localization Polish**: Viewport-responsive Fullscreen Stage artwork with `PlayerShortcuts`; persistent resizable Queue width in desktop Now Playing; full sleep-timer sheet in narrow player bar overflow and `Escape`-dismissible non-wrapping volume popover; suppresses un-toggleable overlay drawers on 840–1199 dp desktop windows; honors rebound `showShortcuts` keys and `readOnly`/IME focus; dynamic row heights without 1.3× clamp in Queue History; 4-locale parity across all 43 remaining inline UI strings.

### Library Safety, Sync & Security Hardening

- **End-to-End CUE & Shared-File Protection**: Excludes CUE/shared files from acoustic fingerprinting, preserves `start_ms` / `end_ms` / `cue_path` and classical tags across merges/splits, and blocks physical tag write/restore on CUE or shared source files (DB-only overrides remain supported).
- **Scanner Reliability & Cross-Batch Path Swaps**: Fixes root-path `""` touches and parent `mtime` pruning skips; defers orphan sweeps until scan completion so cross-500-batch path swaps preserve track identity, lyrics, and artwork; local watcher honors `open_or_relink` and scan policies.
- **Security & Keyring Safety**: Rejects unverified OpenSSH host certificates in SFTP; enforces an explicit allowlist for inbound synced settings (`sync.*` excluding `sync.field_hlc.*`, plus `ui.*`); refuses to overwrite/regenerate the keyring master key when existing ciphertext entries exist; hardens podcast downloads with audio validation, URL redaction, and Windows-safe overwrite rename.
- **Playlists, NAS Protocols & `lekis-node`**: Exposes `item_uid` on `PlaylistEntryDto` for exact move/remove and M3U8/XSPF export deduplication; fixes WebDAV Digest nonce rotation, NFSv3 short writes, SMB listing, `VfsPath` join checks, and `lekis-node` OpenSubsonic pagination, playlist cover prefixes, and `get_song` user state.
- **Backups, Downloads & App Stability**: Fixes WebDAV health filtering, enrich accept paging, remote FTS5 indexing, full-backup search re-indexing, unique M3U export filenames, complete preference/theme/shortcut/output re-hydration after settings backup import, `ref.mounted` lifecycle bugs in `DownloadsController`/`LanDiscoveryNotifier`, global hotkey favorite sync, DLNA receiver async guards, `page_transitions` animation leaks, and settings `Ctrl+F` route guards.

### Playback Engine, DSP & Casting Fixes

- **Gapless, Crossfade & A-B Loop**: Fixes 2-track `[A, B, A]` gapless media reuse, 2nd-half crossfade Seek/ClearNext/QueueNext & converter reuse guards, paused-seek truncation/desync, queue edits missing already-spliced tracks, and accidental A-B loop clearing; `restore_playback_state` restores shuffled order and non-zero queue index; fixes Autoplay race conditions.
- **Decoders, DSP & Metering**: Fixes UTF-8 safe JSON error prefix slicing, short-read header accumulation, capped HTTP 206 / VFS Range premature EOF, `TempoProcessor::flush` tail output, Bit-Perfect Exclusive VU/FFT metering (`Int32`/`Float32Bits`/DoP skip), and independent L/R surround LPFs.
- **DLNA, Spatial Group & Hotkeys**: Fixes DLNA gapless repeated `TrackId` handling & lock contention, rolls back partial spatial group joins, and fixes Windows/Linux global hotkey re-subscription, X11 modifier matching, Wayland D-Bus signal cleanup, and `music_export` sidecar artwork fallback.
