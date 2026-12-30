# Lekis Music v2.0.2 (2026-12-30)

**月兔音乐（Lekis Music）v2.0.2** 是针对 v2.0 系列的稳定修复版本，集中解决 **Issue #34（直接打开本地文件与已入库曲目的内嵌封面与歌词读取）** 与 **Issue #35（资料库补全待确认队列「全部接受」失效返回 0 条）**，全新重做 **便携 CD 机（M-701）无边框木纹歌词舞台**，并同步升级 `zbus`/`zvariant`/`url` 安全依赖。

---

## 中文更新说明

### 内嵌封面与歌词全链路修复（#34）

- **统一内嵌媒体读取器（`lekis_scanner::embedded`）**：抽离单一真实来源解析模块，完整覆盖 FLAC 原生 `PICTURE` / Vorbis `METADATA_BLOCK_PICTURE` / `COVERART` / `LYRICS` / `UNSYNCEDLYRICS` / `SYNCEDLYRICS` / `LRC`、ID3v2 `APIC` / `USLT` / `SYLT`（毫秒时间戳转 LRC） / `TXXX`、MP4 `covr` / `©lyr`、APE、WAV/AIFF 及 DSF 尾部 ID3v2；优先选用 `CoverFront` 封面与同步歌词，提供原生文件直读与基于 `wanted_window` 的渐进式 VFS 读取，彻底修复 >2 MiB 大封面截断后续标签与歌词的问题。
- **直接打开与临时播放即刻显示封面与歌词**：新增会话级 `lekis_core::ephemeral_media` 解析（内存缓存与单飞去重，零全局静态锁），让通过系统「打开方式」双击打开本地音频、桌面拖放、远程文件夹直播与重复副本试听在首次播放时即刻加载同目录侧车及内嵌封面/歌词（同步显示于桌面 SMTC 媒体控制），同时严格维持四层身份边界，不向 SQLite 资料库、歌单或同步日志写入任何临时记录。
- **WebDAV / 极速模式按需补全封面与歌词解析加固**：在 `PlaybackState::Playing` 后通过 `lazy_tag_hydrator` 按需补全已入库曲目的缺失封面，避免列表滚动风暴，并保持 `LibraryService::artwork` 非修改读取以防止用户手动清除封面后被侧车图复活；同步兼容独立 `\r` 换行与酷我连写 LRC 元数据标签，在歌词页为临时曲目隐藏仅资料库可用的偏移微调与 AI 翻译按钮（保留复制与分享歌词）。

### 资料库补全「全部接受」与候选队列修复（#35）

- **根治「全部接受」返回 0 条失效**：移除误查 `SELECT status`（实际列名为 `state`）且吞掉 SQL 错误的旧查询，全面收敛至 `lekis-library` 键集分页（`list_pending_candidates_after`）与事务批量拒绝（`reject_candidates`），确保超过 500 条候选时仍按全局最高分排序且失败项不卡死队列。
- **类型化去重、有界并发与死链自动回退**：按 `CandidateTarget` 分组与专辑级封面去重，以 4 路有界并发拉取并写入侧车（I/O 全程不持 SQLite 锁）；单条封面 URL 失效时自动尝试同目标下一候选，并在清理过期候选前准确记录 `accepted` 状态，搭配实例级 `enrich_accept_lock` 杜绝并发竞争。
- **国内 CDN 封面兼容与界面防连点**：为 `music.126.net`、`y.gtimg.cn`、`kuwo.cn` 封面拉取与候选卡片预览添加按域名匹配的 `Referer` 请求头；为「全部接受」按钮补充加载态、禁用防重入及完成后待确认计数刷新。

### 便携 CD 机（M-701）开放式歌词舞台与依赖安全更新

- **CD 机无边框木纹歌词舞台**：移除旧版糊在 CD 机身上方的暗色边框浮卡，改为随木纹桌面自然融合的无边框柔光幕布（同时满足深胡桃木暗色与暖橡木亮色 WCAG AA 对比度）；窄屏新增可点击返回机身的旋转迷你 CD + 迷你 LCD 顶栏与含博朗橙播放键的完整播控底栏，宽屏调整为均衡 `52:48` 并排阅读布局。
- **CD 机专用排版与悬停修复**：引入独立 `.cdLiner` 排版配置（经典播放页完全不受影响），提供窄屏防孤字响应式字号、`w700`/`w500` 清晰字重对比（修复 Windows 微软雅黑粗细不分）、博朗橙当前行侧边竖标，以及按指针位移触发的悬停守卫（消除未移动光标或自动滚行时残留的灰色选中框）。
- **依赖安全更新**：升级 `zbus 5.19.2`、`zvariant 5.15.2`、`url 2.5.9` 与 `form_urlencoded 1.2.3`，修复 `RUSTSEC-2026-0740` / `0741` / `0724` / `0592`。

## 下载产物

| 平台 | 文件 | 说明 |
| --- | --- | --- |
| Android（arm64） | `lekis-2.0.2-android-arm64.apk` | Android 8.0+ 手机 / 平板 / 折叠屏 / 车机（支持系统默认打开音频） |
| Windows x64 | `lekis-2.0.2-windows-x64-setup.exe` | 每用户安装器（内置音频文件关联注册、原子应用内更新、任务栏播控） |
| Windows x64 | `lekis-2.0.2-windows-x64.zip` | 便携版：解压即用（应用内亦支持一键注册默认音频播放器） |
| Linux x64 | `lekis-2.0.2-x86_64.AppImage` | 单文件自包含（glibc 2.35+），`chmod +x` 直接运行 |
| Linux x64 | `lekis-2.0.2-linux-amd64.deb` | Debian / Ubuntu / Linux Mint 原生安装包 |
| Linux x64 | `lekis-2.0.2-1.x86_64.rpm` | Fedora / openSUSE / RHEL 原生安装包 |
| Linux x64 | `lekis-2.0.2-linux-x64.tar.gz` | 通用绿色压缩包 |
| macOS（Apple Silicon · **Beta**） | `lekis-2.0.2-macos-arm64.dmg` | Beta 版：拖入 Applications（未签名首次请右键 → 打开） |
| `lekis-node`（无头 NAS 中枢） | `lekis-node-2.0.2-*` / `ghcr.io/aoxzh/lekis-node:2.0.2` | 可选 OpenSubsonic + HTTP 同步中枢（`amd64` / `arm64`） |

所有文件均附带可验证的 `SHA256SUMS.txt`。

---

## English Release Notes

**Lekis Music v2.0.2** is a focused patch release following v2.0.1, resolving **Issue #34 (embedded cover art & lyrics for direct-open, drag-and-drop, and indexed files)** and **Issue #35 (Enrich Review "Accept All" returning 0 & candidate state machine convergence)**, redesigning the **M-701 Portable CD Player lyrics stage**, and updating Rust dependencies for recent RustSec advisories.

### Embedded Cover Art & Lyrics Fixes (#34)

- **Single-Source-of-Truth Embedded Reader (`lekis_scanner::embedded`)**: Unified embedded cover art and lyrics extraction across FLAC (`PICTURE`, Vorbis `METADATA_BLOCK_PICTURE`/`COVERART`, `LYRICS`/`UNSYNCEDLYRICS`/`SYNCEDLYRICS`/`LRC`), ID3v2 (`APIC`/`USLT`/`SYLT` ms-to-LRC/`TXXX`), MP4 (`covr`/`©lyr`), APE, WAV/AIFF, and DSF trailing ID3v2. Prefers `CoverFront` artwork and synced lyrics, provides native direct-path seeking plus `wanted_window`-guided progressive VFS reads, and eliminates >2 MiB cover header truncation.
- **Immediate Cover & Lyrics for Direct-Open / Ephemeral Playback**: Added session-scoped `lekis_core::ephemeral_media` resolution with in-memory hit/miss caching and per-item singleflight gates inside `RemoteMediaRegistry`. Files opened via OS Open-With (`play_local_files`), desktop drag-and-drop, remote folder browsing (`UnindexedVfs`), and duplicate copy preview (`TrackCopy`) now display sibling sidecars and embedded cover/lyrics immediately (including desktop SMTC) without touching SQLite library tables or sync state.
- **Playback-Time Hydration & LRC Compatibility**: `lazy_tag_hydrator` hydrates missing cover art for WebDAV and fast-scan tracks on `PlaybackState::Playing` while keeping `LibraryService::artwork` non-mutating so removed/undone covers are never resurrected. Added standalone `\r` line-ending and Kuwo/concatenated LRC tag support, and gated DB-only offset/AI translation controls for ephemeral tracks in `LyricsView` while preserving read-only copy/share.

### Enrich Review "Accept All" & Candidate Queue Fixes (#35)

- **Fixed "Accept All" Returning 0**: Removed the raw `SELECT status FROM enrich_candidate` query (wrong column vs `state` with swallowed errors) in `LibraryService::accept_all_candidates`, converging all candidate queries and mutations onto `lekis-library` keyset pagination (`list_pending_candidates_after`) and transactional rejection (`reject_candidates`) for accurate >500-item global score ranking without stalling on failed rows.
- **Typed Target Dedup, Bounded Concurrency & Dead-URL Fallback**: Grouped candidates by typed `CandidateTarget` with album-level artwork dedup, 4-way bounded concurrency with zero SQLite locks held across HTTP/sidecar I/O, automatic fallback to lower-ranked candidates on dead image URLs, `accepted`-before-dismiss state recording, and an instance-scoped `enrich_accept_lock`.
- **CN CDN Referer Compatibility & UI Busy Guard**: Added host-matched `Referer` headers (`music.126.net`, `y.gtimg.cn`, `kuwo.cn`) in both Rust `artwork_ingest` and Flutter candidate preview cards, plus a busy spinner, double-submit guard, and pending-count refresh on `EnrichReviewPage`.

### M-701 CD Player Open-Air Lyrics Redesign & Security Dependency Updates

- **Open-Air Wood Desk Lyrics Stage**: Replaced the bordered dark overlay card with a borderless atmospheric wood-desk veil across both Warm Oak (light) and Dark Walnut (dark) finishes at WCAG AA contrast, pairing a `52:48` wide side-by-side split with a clean narrow transition featuring a tappable spinning mini-CD + mini LCD header (tap to flip back to the deck) and a cohesive bottom transport console with Braun-orange Play/Pause, Prev/Next, and full-width timestamped progress bar.
- **CD-Tuned Typography & Hover Guard**: Introduced an isolated `.cdLiner` presentation (leaving Classic Now Playing untouched) with responsive CJK-friendly sizing eliminating single-character orphan wraps on narrow windows, genuine `w700`/`w500` active/inactive weight contrast on Windows, a Braun-orange active gutter accent, and a pointer-motion hover guard preventing phantom stuck pills on mount or auto-scroll.
- **RustSec Dependency Updates**: Updated `zbus` (`5.19.2`), `zvariant` (`5.15.2`), `url` (`2.5.9`), and `form_urlencoded` (`1.2.3`) resolving `RUSTSEC-2026-0740`, `RUSTSEC-2026-0741`, `RUSTSEC-2026-0724`, and `RUSTSEC-2026-0592`.
