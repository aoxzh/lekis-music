# Lekis Music v1.7.0 (2026-12-26)

**月兔音乐（Lekis Music）v1.7.0 正式发布！** 本次版本集中回应社区呼声最高的功能建议（**文件夹子树递归播放与入队 #22**、**右侧默认显示曲目总时长并支持点击切换剩余时长 #21**），将 **博朗风便携 CD 机（M-701）** 设为新安装默认播放页样式，带来 **无限随心听（Autoplay）、Apple Music Sing 实时人声衰减、端到端音频信号路径与曲目演职员检查器、可分享歌词海报卡片、队列播放历史标签** 五大新特性，并完成全栈 **11 项高优先级音频、同步与隐私缺陷修复**。

---

## 中文更新说明

### 社区需求落地（#22 / #21）与默认播放视图

- **文件夹子树递归播放与队列操作（#22）**：在资料库根目录、子目录及目录顶栏全面支持 **递归播放含子文件夹曲目**、**子文件夹下一首播放** 与 **将文件夹及子文件夹加入队列**（同时保留仅操作当前目录的选项），即使父目录本身不含散落音轨、仅包含嵌套子目录也可直接操作。
- **右侧进度计时器默认显示总时长（#21）**：桌面底栏、正在播放页、全屏舞台与局域网遥控器右侧计时器默认改为显示**曲目总时长**，点击即可在总时长与剩余时长间切换并持久化记住偏好。
- **默认采用博朗风便携 CD 机（M-701）播放页**：新安装的默认正在播放视图升级为博朗风便携 CD 机样式；老用户已保存的样式偏好完整保留，随时可在播放页自由切换。

### 五大全新播放与分享功能

- **无限随心听（Autoplay / Infinite Radio `∞`）**：内置离线本地曲库推荐引擎，播放队列结束时自动续播风格相近曲目；支持在队列顶栏一键切换 `∞` 开关及在播放设置中管理。
- **Apple Music Sing 实时人声衰减**：新增零堆分配 Mid-Side 频段选择性（250 Hz–4 kHz）人声衰减 DSP，歌词页与播放工具栏支持 0%–100% 实时滑动调节。
- **音频信号路径与曲目演职员检查器**：实时展示从 **音源 → 解码/DoP → 重采样 → DSP → 输出设备** 的完整链路与 Bit-Perfect / Lossless / Resampled 状态，同页提供完整曲目演职员元数据与一键复制文件路径。
- **可分享歌词海报 / 金句卡片**：支持勾选 1–5 行歌词（可选附带译文），提供 **专辑渐变、磨砂玻璃、博朗编辑、深色 OLED** 4 套主题与 `1:1` / `9:16` 画幅，一键导出高清 PNG 或复制文案。
- **队列播放历史标签**：桌面队列面板与移动端队列弹窗新增 `接下来播放 | 播放历史` 切换栏，随时回看与重播刚听过的曲目。
- **四语言完整对齐**：所有新增功能与界面文案均完成 `English`、`简体中文`、`繁體中文`、`日本語` 四语言全量适配。

### 11 项关键缺陷修复

- **音频与 DSP 管线**：修复 PEQ / AutoEQ 模式下 10 段 GEQ 与 PEQ 串联重复叠加的问题；修复启动恢复时将已保存的 `playback.speed` 覆盖回 `1.0×` 的问题，并补全启动恢复 PEQ、Crossfeed、声道平衡、DSD DoP、变调与 Autoplay 状态；修复 `EqControl` 无锁 seqlock 并发读写乱序/撕裂风险；修复交叉淡入淡出路径绕过 `TempoProcessor`（变速/变调）且将新曲起始进度锚定在 `0:00` 的问题；修复 Flutter `PlaybackController` 切歌后残留旧曲 A-B 复读区间的问题。
- **平台输出、投屏与配置**：修复 Linux ALSA `hw:` 直出在 DAC 永久拔出（`ENODEV`）时陷入 100% CPU 忙等的问题；修复 Chromecast mDNS 发现收到 100 ms 静默即提前中止而非等待完整超时的问题；修复系统默认音频设备按设备记忆 EQ 键值不一致（`__system_default__` 与 `None`）的问题。
- **跨设备同步与 E2EE 安全**：修复 `SyncService` 在异步同步 I/O 期间发生本地编辑导致 HLC 时钟回退的问题；修复 `HttpSyncChannel` 未随请求发送已保存远端同步游标（`since: []`）的问题；修复 NAS E2EE 日志压缩后遗留旧明文 `snapshot.cbor.zst` 以及在开启 E2EE 时仍吞入未认证明文快照的安全缺陷。

## 下载产物

| 平台 | 文件 | 说明 |
| --- | --- | --- |
| Android（arm64） | `lekis-1.7.0-android-arm64.apk` | Android 8.0+ 手机 / 平板 / 折叠屏 / 车机（支持系统默认打开音频） |
| Windows x64 | `lekis-1.7.0-windows-x64-setup.exe` | 每用户安装器（内置音频文件关联注册、原子应用内更新、任务栏播控） |
| Windows x64 | `lekis-1.7.0-windows-x64.zip` | 便携版：解压即用（应用内亦支持一键注册默认音频播放器） |
| Linux x64 | `lekis-1.7.0-x86_64.AppImage` | 单文件自包含（glibc 2.35+），`chmod +x` 直接运行 |
| Linux x64 | `lekis-1.7.0-linux-amd64.deb` | Debian / Ubuntu 原生安装包 |
| Linux x64 | `lekis-1.7.0-1.x86_64.rpm` | Fedora / openSUSE / RHEL 原生安装包 |
| Linux x64 | `lekis-1.7.0-linux-x64.tar.gz` | 通用绿色压缩包 |
| macOS（Apple Silicon · **Beta**） | `lekis-1.7.0-macos-arm64.dmg` | Beta 版：拖入 Applications（未签名首次请右键 → 打开） |
| `lekis-node`（无头 NAS 中枢） | `lekis-node-1.7.0-*` / `ghcr.io/aoxzh/lekis-node:1.7.0` | 可选 OpenSubsonic + HTTP 同步中枢（`amd64` / `arm64`） |

所有文件均附带可验证的 `SHA256SUMS.txt`。

---

## English Release Notes

**Lekis Music v1.7.0** ships top community requests (**recursive folder subtree queueing #22**, **total track length right timer by default #21**), makes the **Braun M-701 Portable CD Player** the default Now Playing style, introduces **Autoplay Infinite Radio, Real-Time Vocal Attenuation (Sing), Audio Signal Path & Song Credits Inspector, Shareable Lyrics Poster Cards, and a Queue Play History tab**, and fixes **11 verified audio, sync, and security bugs**.

### Community Requests (#22 / #21) & Default Now Playing Style

- **Recursive Folder Subtree Play & Queueing (#22)**: Play with subfolders, Play folder & subfolders next, and Add folder & subfolders to queue (alongside direct folder-only actions) across root folders, subfolders, and folder headers — including parent folders that only contain nested subfolders.
- **Total Track Length Timer by Default (#21)**: The right-hand progress timer now shows total track length by default across the desktop Player Bar, Now Playing, Fullscreen Stage, and Remote Control, with tap-to-toggle remaining time persisted across restarts.
- **Braun M-701 CD Player Default Style**: New installations now default to the Braun M-701 Portable CD Player display while respecting existing saved user preferences (switchable anytime).

### Five Major New Features

- **Autoplay / Infinite Radio (`∞`)**: Offline local-library recommendation engine that automatically queues related tracks when the queue ends, with a Queue header `∞` toggle and Playback setting.
- **Real-Time Vocal Attenuation (Apple Music Sing)**: Zero-allocation Mid-Side band-selective (250 Hz–4 kHz) vocal reduction DSP with a live 0%–100% slider in Lyrics view and Playback Tools.
- **Audio Signal Path & Song Credits Inspector**: Live end-to-end audio chain telemetry (`Source → Decoder/DoP → Resampler → DSP → Output` with Bit-Perfect / Lossless / Resampled status) alongside full track credits and a copyable file path.
- **Shareable Lyrics Poster / Quote Card**: Select 1–5 lyric lines (with optional translation), pick from 4 themes (Album Gradient, Frosted Glass, Braun Editorial, Dark OLED) and `1:1` / `9:16` ratios, and export a high-DPI PNG or copy the quote text.
- **Queue Play History Tab**: `Up Next | History` switcher in both the Desktop Queue Panel and Mobile Queue Sheet.
- **Full 4-Locale Parity**: Complete localization across `en`, `zh`, `zh_TW`, and `ja`.

### 11 Verified Bug Fixes

- **Audio & DSP**: Prevented PEQ / AutoEQ mode from double-applying 10-band GEQ and PEQ in series; stopped startup restore from clobbering persisted `playback.speed` back to `1.0×` and added startup restore for PEQ, Crossfeed, Balance, DSD DoP, Pitch, and Autoplay; fixed `EqControl` lock-free seqlock torn/reordered reads across concurrent EQ updates; fixed the crossfade path bypassing `TempoProcessor` (speed/pitch) and anchoring incoming track progress at `0:00`; cleared stale A-B loop bounds in Flutter `PlaybackController` across track changes.
- **Output, Casting & Device Profiles**: Fixed Linux ALSA `hw:` direct output spinning at 100% CPU after permanent DAC disconnect (`ENODEV`); fixed Chromecast mDNS discovery aborting after 100 ms silence instead of waiting for the full timeout; fixed per-device EQ profile key mismatch for System Default (`__system_default__` vs `None`).
- **Sync & E2EE Security**: Fixed `SyncService` HLC clock rollback when local edits occur during async sync I/O; fixed `HttpSyncChannel` failing to send saved remote sync cursors (`since: []`); fixed NAS E2EE compaction leaving legacy plaintext `snapshot.cbor.zst` behind and ingesting unauthenticated plaintext snapshots when E2EE is enabled.
