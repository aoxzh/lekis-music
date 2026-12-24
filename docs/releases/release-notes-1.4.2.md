# Lekis Music v1.4.2 (2026-12-24)

**月兔音乐（Lekis Music）v1.4.2 发布！** 本版本基于一次全仓深度代码审查，修复了**实时转码流与网络电台 30 秒超时断流**、**Plex 移动转码 / DLNA 封面与分页 / Jellyfin 上报 / 离线转码与缓存清理**等核心稳定性问题，新增**计费网络与低电量省流**开关，并全面升级了**复古磁带、便携 CD 机、随身听卡座与全屏舞台**的 UI 视觉质感。

---

## 中文更新说明

### 核心稳定性与协议修复

- **修复移动网络实时转码流与网络电台 30 秒必断流（重要，强烈建议 #20 用户升级）**：
  - 移除 `HttpRangeSource` 的客户端级 30 秒总时长超时限制（改为仅对 `HEAD` 与有界 256 KiB `Range` 请求设单次超时，长连接用 `tcp_keepalive` 保活），确保 Jellyfin / Emby / Plex / OpenSubsonic 移动网络转码与电台可持续稳定播放。
  - 修复 `Accept-Ranges: none` 误判、`PREFETCH_MARGIN` 预取偏移失效、不可 seek 流拒绝随机跳转，并对日志/错误信息中的 URL 凭据查询串进行脱敏。
- **修复 Plex / DLNA / Jellyfin / Failover 多处媒体服务器问题**：
  - 修正 Plex 通用音频转码请求路径（`/music/:/transcode/universal/start.mp3` + `path=/library/metadata/{id}` + `kbps` 码率单位 + `audioCodec=mp3`）。
  - 修复 DLNA 获取封面时误将整首 FLAC 音频直链当作封面下载以及 `TotalMatches = 0` 分页截断问题。
  - 修复 Jellyfin `scrobble` 优先走 `/Users/{uid}/PlayedItems/{id}`，避免 `PositionTicks: 0` 被服务端静默忽略。
  - 修复多地址 `FailoverServer` 遗漏转发收藏与歌单同步接口，以及多源回退跳过媒体服务器副本的问题。
- **修复离线转码、精准 Seek 与音源清理**：
  - 本机离线转码改为输出内置解码器稳定支持的 AAC（`.m4a`），避免服务端已转码的 MP3（含 Plex）被二次有损转码，并过滤 OpenSubsonic `/rest/stream.view` 非音频后缀。
  - 修复 `SymphoniaDecoder` 跨多包 `skip_frames` 精准 Seek 偏移、不可 seek 流失败跳转污染进度条/DSP/交叉淡入淡出、多源试听切源丢控制句柄，以及更新/删除音源时残留 VFS 句柄与孤立缓存文件的问题。

### 界面 Bug 修复与视觉精修

- **复古磁带样式质感重做**：修正宽扁视口横向拉伸，升级烟熏半透明聚碳酸酯外壳、四角金属十字螺丝、`A / C-90` 与 `HIGH BIAS · CrO₂` 纸质贴纸微印、玻璃反光带仓、同心光泽氧化铁卷盘与底部穿梭磁带丝带、梯形读写桥与压带毡垫。
- **便携 CD 机与随身听卡座精修**：
  - CD 机首次打开自动跟随当前深/浅色主题呈现深胡桃木或暖橡木桌面；极矮横屏右侧栏自动等比缩微防溢出；底部进度条扩大触控热区并增加拖拽光晕；音量滚轮补齐中英文无障碍语义与步进调节。
  - 随身听卡座修复无封面切歌时的同步 `setState` / 图像释放隐患、折叠分栏顶栏溢出与时间换行，外屏与悬停形态补齐样式切换菜单，状态灯遵循减少动态设置。
- **桌面全屏舞台视觉升级**：改用封面取色驱动的 `lekisOnMediaTheme` 与 `BackdropFilter` 磨砂玻璃浮条，退出按钮移入 `SafeArea`，矮屏封面自适应防溢出；`F11` 快捷键增加有曲目与防重复校验。
- **车载模式、播客、歌词与导航细节修复**：修复车载大屏窄屏溢出、切 Tab 竞态与队列点击截断；修复封面滑动 `NaN` 保护、遥控迷你条上滑误开本地播放页、播客 OPML 异步 `mounted` 校验与搜索词同步、倍速歌词时钟漂移及窄屏底栏溢出。
- **新增「计费网络与低电量省流」开关**：在「设置 › 播放」可控制计费热点或低电量时自动暂停后台整曲流媒体缓存（默认开启），并纳入设置搜索与备份。

## 下载产物

| 平台 | 文件 | 说明 |
| --- | --- | --- |
| Android（arm64） | `lekis-1.4.2-android-arm64.apk` | Android 8.0+ 手机 / 平板 / 折叠屏 / 车机（含 Android Auto 与车载大屏模式） |
| Windows x64 | `lekis-1.4.2-windows-x64-setup.exe` | 每用户安装器，支持原子应用内更新、单实例唤醒与任务栏播控 |
| Windows x64 | `lekis-1.4.2-windows-x64.zip` | 便携版：解压即用 |
| Linux x64 | `lekis-1.4.2-x86_64.AppImage` | 单文件自包含（glibc 2.35+），`chmod +x` 直接运行 |
| Linux x64 | `lekis-1.4.2-linux-amd64.deb` | Debian / Ubuntu 原生安装包 |
| Linux x64 | `lekis-1.4.2-1.x86_64.rpm` | Fedora / openSUSE / RHEL 原生安装包 |
| Linux x64 | `lekis-1.4.2-linux-x64.tar.gz` | 通用绿色压缩包 |
| macOS（Apple Silicon · **Beta**） | `lekis-1.4.2-macos-arm64.dmg` | Beta 版：拖入 Applications（未签名首次请右键 → 打开） |
| `lekis-node`（无头 NAS 中枢） | `lekis-node-1.4.2-*` / `ghcr.io/aoxzh/lekis-node:1.4.2` | 可选 OpenSubsonic + HTTP 同步中枢（`amd64` / `arm64`） |

所有文件均附带可验证的 `SHA256SUMS.txt`。

---

## English Release Notes

**Lekis Music v1.4.2** delivers a comprehensive core & UI stability pass — fixing a **30-second timeout cutoff on live transcode streams & internet radio**, fixing **Plex mobile transcoding, DLNA artwork/pagination, Jellyfin scrobbling, multi-source failover, offline transcoding & source cleanup**, adding a **Data Saver on Metered / Low Battery** toggle, and elevating the visual craft of **Cassette, Portable CD Player, Walkman Deck, and Fullscreen Stage**.

### Core & Protocol Fixes

- **Fixed 30s Timeout Cutoff on Live Transcodes & Radio**: Removed the client-wide 30s total request timeout on `HttpRangeSource` (keeping per-request 30s timeouts only on bounded `HEAD` and 256 KiB `Range` chunk requests, with `tcp_keepalive` for long-lived streams). Also fixed `Accept-Ranges: none`, prefetch offset calculation, unseekable stream `Seek` rejection, and URL query-credential redaction in logs/errors.
- **Fixed Plex, DLNA, Jellyfin & Multi-Address Failover**: Corrected Plex Universal Transcoder endpoint/path/kbps/codec parameters; fixed DLNA artwork lookup so full audio streams are never downloaded as images and fixed `TotalMatches = 0` pagination truncation; switched Jellyfin scrobbling to `/Users/{uid}/PlayedItems/{id}`; forwarded favorites & playlist sync methods through `FailoverServer`; enabled multi-source fallback across media server failures.
- **Fixed Decoding, Offline Transcoding & Cleanup**: Fixed multi-packet `skip_frames` seek accuracy, prevented failed seeks from corrupting progress/crossfade/DSP state, preserved all controls when promoting alternate-source previews, switched local offline transcoding from unsupported `.opus` to Symphonia-native AAC (`.m4a`) while skipping double-transcoding, filtered `.view` extensions, and uninstalled stale VFS handles + cleaned orphaned cache files on source removal.

### UI Fixes & Craft Polish

- **Redesigned Retro Cassette Style**: Fixed aspect-ratio stretching and upgraded to a translucent smoked shell with corner screws, ruled `A / C-90` & `HIGH BIAS · CrO₂` paper label, glass-sheen tape window, ferric-oxide tape coils with continuous ribbon, 6-spoke hubs, and sculpted head bridge.
- **Portable CD Player & Walkman Polish**: Auto-matches Warm Oak / Dark Walnut desk to active theme brightness on open, prevents right-rail overflow on compact mobile landscape, widens desk scrubber touch target to 34 dp with drag halo, localizes roller semantics; fixes Walkman cover-load `setState` in `build()`, unfolded fascia overflow, scrub timestamp wrap, reduced-motion LED blinking, and adds style-menu parity across all Walkman postures.
- **Fullscreen Stage, Car Mode, Lyrics, Podcasts & Settings**: Upgraded Fullscreen Stage to album-art `lekisOnMediaTheme` with frosted-glass controls inside `SafeArea`; fixed Car Mode overflows/races/queue tap, `NowPlayingArtwork` zero-width `NaN`, remote mini-player swipe-up, Podcasts OPML `mounted` check, speed-aware lyrics clock, and added the **Data Saver on Metered / Low Battery** (`network.pause_on_metered`) setting.
