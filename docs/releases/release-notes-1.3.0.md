# Lekis Music v1.3.0 (2026-12-14)

**月兔音乐（Lekis Music）v1.3.0 发布！** 本版本针对海量曲库 NAS / WebDAV 用户痛点，全面推出**按需选定文件夹与单曲扫描、免扫描实时远程浏览直播、极速文件名索引与随时取消扫描**，并随客户端预装全新合规官方插件 **「Internet Archive 开放音频」**。

> **平台说明**：Windows、Android（含车机与 Android Auto）、Linux 为正式版；macOS（Apple Silicon）当前随本版本以 **Beta** 形式发布。

---

## 中文更新说明

### WebDAV / SMB / NFS / SFTP 选曲扫描与实时浏览直播

- **自由选择文件夹与歌曲（拒绝强制扫全盘）**：添加或调整 WebDAV、SMB、NFS、SFTP 音源时，支持三种模式切换——「**扫描全部**」「**仅选定文件夹与歌曲**」「**不自动扫描（按需浏览）**」。在选定模式下，可跨多层目录任意勾选需要的专辑文件夹或单首音频文件，随时可在音源详情页通过「扫描范围」调整。
- **免扫描实时浏览与流式直播**：在音源详情页点击「浏览并播放」，或在「曲库 › 文件夹」中直接点开任意未扫描的 WebDAV / NAS 音源，即可实时浏览远程目录：
  - 点击任意音频文件立即直接流式播放（无需先导入曲库），也支持一键播放当前文件夹。
  - 支持对单曲一键「加入曲库」，或开启多选跨目录勾选中意的文件夹与歌曲批量增量导入。
- **海量曲库扫描提速与随时停止**：
  - 新增**极速索引模式**（按目录结构与文件名秒级建库，跳过逐文件远程读头）；播放时核心后台自动按需补读真实标签并原地无感更新。
  - 扫描过程支持在音源卡片与详情页随时点击「**停止扫描**」安全取消。
  - 遍历目录时复用同级非音频文件清单，消除封面与歌词 sidecar 重复 `PROPFIND` / `list_dir` 请求；WebDAV 批量扫库默认跳过逐专辑远程抓取内嵌封面，显著减少网络请求量。

### 新增内置官方插件：Internet Archive 开放音频

- 随客户端预装官方开源音频源插件 **`dev.lekis.open-archive`**（完全遵循开放版权规范，接入 Internet Archive 公共领域音乐、Creative Commons 开放曲库、Live Music Archive 开源现场录音与 LibriVox 有声读物）。
- 在「扩展」页即可直接浏览推荐分类、搜索关键词并流式播放 FLAC / MP3 音轨，支持在插件设置中配置「优先无损音质」与默认排序方式。

### 其他修复

- 修复 QuickJS 插件宿主在 ES 模块正则字面量包含引号时的模块模式检测问题。
- 修复 macOS CI 环境下 `BurstyOutput` 音频时钟单测偶发抖动。

## 下载产物

| 平台 | 文件 | 说明 |
| --- | --- | --- |
| Android（arm64） | `lekis-1.3.0-android-arm64.apk` | Android 8.0+ 手机 / 平板 / 折叠屏 / 车机（含 Android Auto 与车载大屏模式） |
| Windows x64 | `lekis-1.3.0-windows-x64-setup.exe` | 每用户安装器，支持应用内更新、任务栏播控与开机自启 |
| Windows x64 | `lekis-1.3.0-windows-x64.zip` | 便携版：解压即用 |
| Linux x64 | `lekis-1.3.0-x86_64.AppImage` | 单文件自包含（glibc 2.35+），`chmod +x` 直接运行 |
| Linux x64 | `lekis-1.3.0-linux-amd64.deb` | Debian / Ubuntu 原生安装包 |
| Linux x64 | `lekis-1.3.0-1.x86_64.rpm` | Fedora / openSUSE / RHEL 原生安装包 |
| Linux x64 | `lekis-1.3.0-linux-x64.tar.gz` | 通用绿色压缩包 |
| macOS（Apple Silicon · **Beta**） | `lekis-1.3.0-macos-arm64.dmg` | Beta 版：拖入 Applications（未签名首次请右键 → 打开） |
| `lekis-node`（无头 NAS 中枢） | `lekis-node-1.3.0-*` / `ghcr.io/aoxzh/lekis-node:1.3.0` | 可选 OpenSubsonic + HTTP 同步中枢（`amd64` / `arm64`） |

所有文件均附带可验证的 `SHA256SUMS.txt`。

---

## English Release Notes

**Lekis Music v1.3.0** introduces **selective folder & song scanning**, **live remote file browsing with direct zero-scan streaming**, **fast filename-first indexing with lazy on-play tag hydration & scan cancellation** across WebDAV, SMB, NFS, and SFTP sources, plus a new bundled official plugin: **Internet Archive Open Audio (`dev.lekis.open-archive`)**.

### Highlights

- **Selective Scan & Live Remote Browsing (WebDAV / SMB / NFS / SFTP)**:
  - **Three scan modes**: Choose **Scan All**, **Selected Folders & Songs** (cross-directory multi-select picker for both folders and individual tracks), or **Manual (Browse On-Demand)** when adding or editing any network filesystem source.
  - **Live Remote Explorer & Direct Streaming**: Open any saved WebDAV/NAS source from Source Detail ("Browse & Play") or **Library › Folders** — even with zero scanned tracks — to browse directories live, tap any song to stream immediately over VFS without scanning, play the whole folder, or additively import single tracks or cross-directory selections into your library.
  - **Large-Library Scan Speedups & Cancellation**: New **Fast Scan** mode indexes huge shares by folder/filename in seconds and lazily hydrates full audio tags in the background when tracks are played; scans can be cancelled cleanly at any time; directory walk listings are reused for cover/lyric sidecar discovery (eliminating redundant `PROPFIND`/`list_dir` round-trips), and WebDAV batch scans skip remote embedded artwork extraction by default.
- **New Bundled Official Plugin — Internet Archive Open Audio (`dev.lekis.open-archive`)**:
  - Ships pre-installed out of the box with curated public-domain, Creative Commons, Live Music Archive, and LibriVox audio collections — browse categories, search, and stream FLAC or VBR MP3 directly with lossless-preference and sort settings.
- **Fixes**:
  - Fixed QuickJS ES module detection fallback when regex literals contain quotes.
  - Stabilized `BurstyOutput` playback unit test pacing on macOS CI runners.
