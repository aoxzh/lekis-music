# Lekis Music v2.1.0 (2026-12-31)

**月兔音乐（Lekis Music）v2.1.0** 是 v2.x 线的首个 Minor 特性版本，带来备受期待的 **Issue #33（命名队列暂存 / 多队列会话，SQLite v23）**，彻底修复 **Issue #36（APE + CUE 播放约 1 秒即连跳 1–3 首与定位异常）**，并在添加音源界面正式提供 **Issue #37（Emby 媒体服务器一等公民选项与四语配置引导）**。

---

## 中文更新说明

### 命名队列暂存 / 多队列会话（#33）

- **本地可恢复命名队列会话（SQLite v23）**：新增数据库迁移 **v23（`0023_queue_stash.sql`）** 引入本地 `queue_stash` 表与 `playback_state.active_stash_id`，支持保存、命名、一键切换、暂停载入、重命名、覆盖与删除多个播放队列暂存，完整保留精确曲目顺序、当前曲目、毫秒级播放时间戳以及随机/循环状态。
- **书签式零误覆盖同步**：播放、跳转与增删队列曲目时自动同步更新当前绑定的活跃暂存（像书签一样持续记住位置）；当你切去点播新专辑、歌单、网络电台或播客时，系统会自动把最新进度写回原暂存并安全解绑，绝不静默覆盖旧队列；若替换的是未保存队列，底部提示条提供一键「保存原队列」。
- **首页一键接续与跨端队列管理**：新增首页「暂存队列」快捷接续货架（尚无暂存时完全隐藏，有暂存时启动即点即播）与桌面端队列面板 / 移动端队列页统一的「队列暂存」状态栏与管理抽屉，完整本地化覆盖 EN / 简体中文 / 繁體中文 / 日本語；严格延续 v2.0 四层身份隔离，支持资料库曲目、网络电台与播客单集，并安全排除直接打开/拖放等临时播放项。

### APE + CUE 播放与定位修复（#36）

- **根治分块 VFS / Android FUSE 短读导致的首秒跳曲**：引入保留协作取消与超时传播语义的 `FullReadSeek` 包装器，解决 Monkey's Audio（`ape-decoder`）在音频帧跨越 256 KiB VFS / HTTP 分块边界或 Android FUSE 部分返回时过早报 `"short read on frame data"` 的缺陷，彻底修复 APE+CUE 整轨专辑只播约 1 秒甚至更短便连跳 1–3 首曲目的问题。
- **大帧有界 PCM 分块与 CUE 边界校准**：针对 Normal / High / Extra High / Insane 压缩档位的超大 APE 帧实施 `<= 4,096` 帧有界 PCM 分块输出，显著提升进度条拖拽与播控响应速度并降低 Android 内存占用，同时校准 `BoundedDecoder` 的 CUE 起始偏移与 EOF 结束处理。

### 添加音源原生展示 Emby 选项（#37）

- **一等公民媒体服务器入口**：在「添加音源 → 媒体服务器」选择列表中直接展示 **Emby**（与 OpenSubsonic、Jellyfin、Plex、DLNA 并列），无需再借道其他选项配置；同步在 EN / 简体中文 / 繁體中文 / 日本語四语表单中补齐专属 Emby 服务器地址提示（`http://host:8096` 或 `.../emby`）与 Emby 控制台 API 密钥获取引导。

## 下载产物

| 平台 | 文件 | 说明 |
| --- | --- | --- |
| Android（arm64） | `lekis-2.1.0-android-arm64.apk` | Android 8.0+ 手机 / 平板 / 折叠屏 / 车机（支持系统默认打开音频） |
| Windows x64 | `lekis-2.1.0-windows-x64-setup.exe` | 每用户安装器（内置音频文件关联注册、原子应用内更新、任务栏播控） |
| Windows x64 | `lekis-2.1.0-windows-x64.zip` | 便携版：解压即用（应用内亦支持一键注册默认音频播放器） |
| Linux x64 | `lekis-2.1.0-x86_64.AppImage` | 单文件自包含（glibc 2.35+），`chmod +x` 直接运行 |
| Linux x64 | `lekis-2.1.0-linux-amd64.deb` | Debian / Ubuntu / Linux Mint 原生安装包 |
| Linux x64 | `lekis-2.1.0-1.x86_64.rpm` | Fedora / openSUSE / RHEL 原生安装包 |
| Linux x64 | `lekis-2.1.0-linux-x64.tar.gz` | 通用绿色压缩包 |
| macOS（Apple Silicon · **Beta**） | `lekis-2.1.0-macos-arm64.dmg` | Beta 版：拖入 Applications（未签名首次请右键 → 打开） |
| `lekis-node`（无头 NAS 中枢） | `lekis-node-2.1.0-*` / `ghcr.io/aoxzh/lekis-node:2.1.0` | 可选 OpenSubsonic + HTTP 同步中枢（`amd64` / `arm64`） |

所有文件均附带可验证的 `SHA256SUMS.txt`。

---

## English Release Notes

**Lekis Music v2.1.0** is our first minor feature release on the v2.x series, introducing **Issue #33 (Named Queue Sessions / Queue Stash, SQLite v23)**, resolving **Issue #36 (APE + CUE ~1-second playback stalls and track-skipping)**, and exposing **Issue #37 (Emby as a first-class option in Add Source with localized setup hints)**.

### Named Queue Sessions / Queue Stash (#33)

- **Resumable Named Queue Sessions (SQLite v23)**: Adds local SQLite migration **v23 (`0023_queue_stash.sql`)** with `queue_stash` and `playback_state.active_stash_id`. Save, name, switch, load paused, rename, overwrite, and delete resumable playback queue sessions while preserving exact track order, active track, millisecond timestamp, and shuffle/repeat mode.
- **Zero-Clobber Active Bookmarking**: Playing, seeking, or editing tracks keeps your active saved session continuously updated like a bookmark, while starting a new album, playlist, radio station, or podcast automatically bookmarks and detaches the previous session without overwriting it. Replacing an unsaved queue offers a 1-tap **"Save previous"** SnackBar action.
- **Home Quick-Resume Shelf & Unified Switcher**: Adds a 1-click **Saved Queues** quick-resume shelf on Home (automatically hidden when no sessions are saved; instant resume from app launch) plus a unified **Queue Stash Bar & Sheet** across Desktop Queue Panel and Mobile Queue View, localized across EN / zh-CN / zh-TW / JA. Strictly preserves v2.0 4-layer identity isolation: supports library tracks, radio stations, and podcast episodes while safely excluding ephemeral direct-open and dropped items.

### APE + CUE Playback & Seeking Fix (#36)

- **Eliminated Partial-Read Premature Frame Errors**: Added `FullReadSeek` (preserving cooperative cancellation and timeout propagation) so Monkey's Audio (`ape-decoder`) no longer fails with premature `"short read on frame data"` errors when frames straddle 256 KiB VFS / HTTP chunk boundaries or Android FUSE partial reads—fixing APE+CUE albums playing ~1 second or less and skipping 1–3 tracks forward.
- **Bounded Large-Frame PCM Chunking & CUE Alignment**: Added `<= 4,096`-frame bounded PCM chunking for large APE frames (Normal / High / Extra High / Insane) for responsive transport/seeking and lower Android memory pressure, and aligned `BoundedDecoder` CUE start and EOF handling.

### First-Class Emby Source Option (#37)

- **Direct Emby Entry in Add Source**: Exposed **Emby** directly in the Add Source Media Servers chooser alongside OpenSubsonic, Jellyfin, Plex, and DLNA, complete with dedicated Emby server URL (`http://host:8096` or `.../emby`) and Emby Dashboard API Key hints across all 4 locales.
