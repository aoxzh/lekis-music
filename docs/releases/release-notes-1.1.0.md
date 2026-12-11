# Lekis Music v1.1.0 (2026-12-12)

**月兔音乐（Lekis Music）v1.1.0 发布！** 本次版本重点带来**类 Jellyfin 架构级元数据与封面补全提速**、**9 个新增专辑封面与歌词源**、**高级设置中的提供方优先级与自定义 HTTP API 源接入**，以及**长歌曲名平滑跑马灯滚动体验**。

> **平台说明**：Windows、Android（含车机与 Android Auto）、Linux 为正式版；macOS（Apple Silicon）当前随本版本以 **Beta** 形式发布。

---

## 中文更新说明

### 核心新特性与优化

- **类 Jellyfin 架构级封面补全提速**：
  - **专辑优先 + 4 路并发批处理**：批量补全下沉至 Rust 核心并发调度，按专辑去重（每专辑只由代表曲拉封面，同专辑曲目共享并仅补歌词），实时推送进度并支持随时取消。
  - **分层并发竞速 + 自动熔断 + MBID 持久化**：封面检索按梯队并发查询，高置信度封面落盘即停并持久化 `mbid_release`；连续超时/限流的提供方自动熔断冷却 5 分钟，不再拖垮整批任务。
  - **NAS 每专辑首曲提取内嵌封面**：NAS 目录缺少 `cover.jpg` 时仅轻读每张专辑第 1 首歌的文件头提取内嵌封面，大幅减少联网刮削。
  - **缓存、连接池与缩略图提速**：修复同专辑缓存键并加入短期负缓存、复用封面下载 HTTP 连接池与 4 路并发拉取、逐级向下缩放生成缩略图。
- **新增 9 个内置封面与歌词源**：
  - **免 Key 封面源**：QQ 音乐（800×800）、酷狗音乐、TheAudioDB（可填私有 Key）。
  - **用户自带 Key 官方封面源**：Last.fm、Discogs（黑胶/CD/古典）、fanart.tv（按 MBID 取高清封面）。
  - **免 Key / Key 歌词源**：酷我音乐（同步 LRC）、VocaDB（Vocaloid / 同人 / ACG）、Musixmatch（用户 API Key），并支持自定义 LRCLIB 镜像地址。
- **高级选项：元数据提供方管理 & 自定义 HTTP API 源**：
  - 在「设置 › 高级 › 服务 › 元数据与自定义 API 源」自由开关并调整封面/歌词提供方顺序、配置官方 Key、一键现场测试耗时与返回预览，并支持接入任意自己的 `GET`/`POST` 封面与歌词 HTTP API（占位符模板、Bearer/Header/Query 鉴权、JSON 路径/直出图片/纯文本解析），全部密钥仅通过系统加密钥匙串存储。
- **长歌曲名平滑跑马灯滚动**：
  - 歌曲列表、专辑歌曲列表（当前播放行 & 桌面悬停行）、底部播放条、迷你播放器与宽屏正在播放页支持超长歌名边缘渐隐平滑滚动，不溢出时零 Ticker 开销并遵循系统减少动效设置。

## 下载产物

| 平台 | 文件 | 说明 |
| --- | --- | --- |
| Android（arm64） | `lekis-1.1.0-android-arm64.apk` | Android 8.0+ 手机 / 平板 / 折叠屏 / 车机（含 Android Auto 与车载大屏模式） |
| Windows x64 | `lekis-1.1.0-windows-x64-setup.exe` | 每用户安装器，支持应用内更新、任务栏播控与开机自启 |
| Windows x64 | `lekis-1.1.0-windows-x64.zip` | 便携版：解压即用 |
| Linux x64 | `lekis-1.1.0-x86_64.AppImage` | 单文件自包含（glibc 2.35+），`chmod +x` 直接运行 |
| Linux x64 | `lekis-1.1.0-linux-amd64.deb` | Debian / Ubuntu 原生安装包 |
| Linux x64 | `lekis-1.1.0-1.x86_64.rpm` | Fedora / openSUSE / RHEL 原生安装包 |
| Linux x64 | `lekis-1.1.0-linux-x64.tar.gz` | 通用绿色压缩包 |
| macOS（Apple Silicon · **Beta**） | `lekis-1.1.0-macos-arm64.dmg` | Beta 版：拖入 Applications（未签名首次请右键 → 打开） |
| `lekis-node`（无头 NAS 中枢） | `lekis-node-1.1.0-*` / `ghcr.io/aoxzh/lekis-node:1.1.0` | 可选 OpenSubsonic + HTTP 同步中枢（`amd64` / `arm64`） |

所有文件均附带可验证的 `SHA256SUMS.txt`。

---

## English Release Notes

**Lekis Music v1.1.0** introduces a **Jellyfin-inspired high-speed metadata & cover enrichment engine**, **9 new built-in artwork and lyrics providers**, **Advanced Settings for provider priority & user-supplied Custom HTTP APIs**, and **smooth marquee scrolling for long track titles**.

### Highlights

- **Jellyfin-Style Fast Artwork & Metadata Enrichment**:
  - **Album-first 4-way concurrent core scheduler**: Deduplicates artwork fetches per album in Rust, streams real-time progress events with instant cancellation, and coalesces catalog refresh events.
  - **Tiered concurrent racing, circuit breakers & MBID persistence**: Fast sources race in parallel and stop immediately on the first high-confidence download; unreachable sources trip a 5-minute circuit breaker; discovered Release MBIDs persist on albums for direct future lookups.
  - **NAS first-track embedded cover extraction**: Reads only the first track's header per uncovered NAS album when no `cover.jpg` sidecar exists, eliminating redundant online lookups.
  - **Faster caching & image pipeline**: Album-level cache keys with negative caching, pooled concurrent cover downloads, and progressive thumbnail downscaling.
- **9 New Built-in Artwork & Lyrics Providers**:
  - **Artwork**: QQ Music (800×800), KuGou, TheAudioDB (free public key + optional private key), plus optional user-keyed **Last.fm**, **Discogs**, and **fanart.tv**.
  - **Lyrics**: KuWo (synced LRC), VocaDB (Vocaloid / Doujin / ACG), optional user-keyed **Musixmatch**, and custom **LRCLIB** mirror URL.
- **Advanced Settings › Metadata & Custom APIs**:
  - Enable/disable and reorder artwork & lyrics providers, manage OS-keychain encrypted API keys, live-test providers with latency & preview, and add custom `GET`/`POST` HTTP API artwork/lyrics sources with URL/body templates, auth modes, and JSON path / direct image / plain-text extraction.
- **Smooth Marquee Scrolling for Long Track Titles**:
  - Overlong titles smoothly scroll in track lists and album track lists (active playing row & desktop hover), player bar, mini player, and wide Now Playing, with zero ticker overhead when fitting and full Reduced Motion compliance.
