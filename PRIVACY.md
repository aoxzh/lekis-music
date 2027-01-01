# Privacy Policy · 隐私政策

**Effective Date / 生效日期:** 2027-01-01  
**Applies to / 适用产品:** Lekis Music（月兔音乐）— Desktop (Windows, macOS, Linux), Android, `lekis-node`, and [lekis.aoxzh.org](https://lekis.aoxzh.org/)  
**Web Version / 网页版:** [https://lekis.aoxzh.org/privacy.html](https://lekis.aoxzh.org/privacy.html)

---

## English

### Summary

**Lekis Music is privacy-first and collects zero personal data, zero analytics, and zero telemetry.**

- No user accounts or developer-operated cloud servers.
- No telemetry, usage analytics, crash-reporting trackers, advertisements, or Google Play Services.
- Your library database, playback history, playlists, and settings stay **100% on your device**.
- Media-server tokens, passwords, and SSH keys are stored in your **operating system's native keystore** and are never sent to any third-party cloud.

### 1. Data Stored Locally on Your Device

To provide music library management, gapless playback, and audio preferences, Lekis Music stores the following data strictly on your local device:

| Data Category | Purpose | Storage Location |
|---|---|---|
| Library index, playlists, favorites, play history, named queue sessions, EQ/DSP presets | Core player functionality & instant startup | Local SQLite database (`%APPDATA%\dev.lekis\lekis\` on Windows; `~/Library/Application Support/dev.lekis/` on macOS; `$XDG_DATA_HOME/dev.lekis/` on Linux; app-private storage `dev.lekis.music` on Android) |
| Cached album art, lyrics, and audio stream buffers | Offline display and smooth playback | Local application cache directory |
| Server passwords, API tokens, SSH private keys | Authenticating with user-configured NAS shares & media servers | OS native keystore (Windows Credential Manager / DPAPI, macOS Keychain, Linux Secret Service, Android Keystore) |
| Local diagnostic & crash logs (desktop) | Troubleshooting crashes if you choose to report an issue | Local log directory only, with automatic credential/token redaction; **never uploaded automatically** |

When signing in to Emby, Jellyfin, or Plex using a username and password, Lekis Music exchanges those credentials directly with your configured server to obtain an access token and stores only the token in your OS keystore.

### 2. Network Connections (Only When Configured or Triggered by You)

Lekis Music never contacts a developer telemetry server. Outbound network connections occur solely for features you explicitly configure or invoke:

1. **User-Configured NAS & Media Servers:** Direct connections to endpoints you enter, including **SMB, WebDAV, NFS, SFTP, DLNA**, and **OpenSubsonic / Navidrome, Jellyfin, Emby, and Plex** servers.
2. **LAN Connect / Cast & Optional Self-Hosted Sync:** Local network discovery (mDNS / UPnP / DLNA) for controlling playback across your devices, and optional multi-device HLC sync with your own self-hosted `lekis-node` instance (supporting end-to-end encryption).
3. **Optional Lyrics, Metadata, Podcasts & Radio:** Sent directly to the third-party provider or feed URL only when you explicitly request online lyrics/metadata enrichment, subscribe to a podcast RSS feed, or play an internet radio stream.
4. **Update Checks:** Checking for app updates fetches public release metadata from GitHub (`api.github.com/repos/aoxzh/lekis-music/releases`).
5. **Optional Community Plugins:** Third-party declarative JSON, JavaScript, or sandboxed `wasmi` WASM plugins are optional, declare explicit domain allowlists, and operate under their respective authors' and providers' privacy policies.

### 3. Website (`lekis.aoxzh.org`)

The official website hosted on GitHub Pages uses **no cookies, no analytics scripts, and no third-party tracking**. Theme and language preferences are saved solely in your browser's `localStorage`. Static font stylesheets may be loaded from Google Fonts.

### 4. Your Control & Data Deletion

Because all data lives on your device, you have complete control:

- Remove any music source or server inside the app to revoke its stored credentials from the OS keystore.
- Clear caches from **Settings** or delete the local application data directory to erase all library state.
- Uninstall the application at any time; no copy of your data exists on developer servers.

### 5. Changes & Contact

This policy is versioned transparently in the open-source repository. For privacy questions, open an issue at [github.com/aoxzh/lekis-music/issues](https://github.com/aoxzh/lekis-music/issues). For security vulnerabilities, see [SECURITY.md](SECURITY.md).

---

## 简体中文

### 核心承诺

**月兔音乐（Lekis Music）坚持隐私优先原则，零账号、零遥测、零统计分析、零广告。**

- 无开发者托管的云端账号或后台服务器。
- 不含任何使用统计、广告 SDK、崩溃自动上报服务或 Google Play Services。
- 您的曲库索引、播放历史、歌单、队列与设置 **100% 保存在本机**。
- 所有 NAS 与媒体服务器的密码、令牌和 SSH 私钥均通过**操作系统原生密钥链**加密存储，绝不上传至任何第三方云端。

### 1. 本机存储的数据

为提供本地曲库检索、无缝播放与音频偏好记忆，应用仅在您的设备本地存储以下数据：

| 数据类别 | 用途 | 存储位置 |
|---|---|---|
| 曲库索引、歌单、收藏、播放历史、队列暂存与 EQ/DSP 预设 | 核心播放与秒开体验 | 本机 SQLite 数据库（Windows：`%APPDATA%\dev.lekis\lekis\`；macOS：`~/Library/Application Support/dev.lekis/`；Linux：`$XDG_DATA_HOME/dev.lekis/`；Android：`dev.lekis.music` 应用私有目录） |
| 封面图、歌词与音频缓冲缓存 | 离线展示与流畅播放 | 本机应用缓存目录 |
| 服务器密码、API 令牌与 SSH 私钥 | 连接您自行配置的 NAS 与媒体服务器 | 系统原生密钥链（Windows 凭据管理器 / DPAPI、macOS 钥匙串、Linux Secret Service、Android Keystore） |
| 桌面端本地诊断与崩溃日志 | 供您在需要排查故障时主动提供 | 仅存于本机日志目录，并自动对令牌与凭据脱敏；**绝不自动上传** |

当您使用用户名和密码登录 Emby、Jellyfin 或 Plex 时，应用仅向您配置的服务器直连换取访问令牌，并在系统密钥链中保存令牌，不将明文密码写入数据库或日志。

### 2. 网络连接说明（仅在您配置或主动触发时发生）

应用不会向开发者发送任何遥测数据，所有对外网络请求均由您的配置或操作触发：

1. **您配置的 NAS 与媒体服务器**：直连您填写的 **SMB、WebDAV、NFS、SFTP、DLNA** 或 **OpenSubsonic / Navidrome、Jellyfin、Emby、Plex** 地址。
2. **局域网互联（Connect / Cast）与可选自托管同步**：局域网内设备发现（mDNS / UPnP / DLNA），以及可选连接您自建 `lekis-node` 的 HLC 跨端同步（支持端到端加密 E2EE）。
3. **可选的在线歌词、元数据、播客与电台**：仅在您主动触发歌词/元数据匹配、订阅播客 RSS 或收听网络电台时，直连对应的第三方接口或订阅源。
4. **版本更新检查**：检查新版本时仅向 GitHub 公开接口（`api.github.com/repos/aoxzh/lekis-music/releases`）拉取发布信息。
5. **可选社区插件**：第三方声明式 JSON、JS 或沙箱化 `wasmi` WASM 插件默认不强制安装，声明域名白名单运行，其在线服务受各自插件作者与服务提供方的隐私政策约束。

### 3. 官方网站（`lekis.aoxzh.org`）

托管于 GitHub Pages 的官方网站**不使用 Cookie、统计脚本或第三方追踪器**。界面主题与语言选择仅保存在浏览器本地 `localStorage` 中。

### 4. 数据控制与删除

所有数据均由您完全掌控：

- 在应用内移除音源即可同步清理系统密钥链中对应的服务器凭据。
- 在「设置」中清理缓存，或直接删除上述本机数据目录即可彻底清除曲库记录。
- 卸载应用后，开发者侧不留存任何用户数据副本。

### 5. 政策更新与联系方式

本隐私政策随开源仓库公开记录变更历史。如有隐私相关疑问，请前往 [GitHub Issues](https://github.com/aoxzh/lekis-music/issues) 反馈；安全漏洞披露请参阅 [SECURITY.md](SECURITY.md)。
