# Lekis Music v1.11.2 (2026-12-29)

**月兔音乐（Lekis Music）v1.11.2** 为体验优化与缺陷修复修订版（Patch），将歌词页右下角全部浮层按钮接入「设置 → 外观 → 歌词」开关控制（默认保持干净无遮挡），同时修复临时合成曲目（含重复歌曲副本试听）在歌单与播放页操作中的越界问题、设置搜索定位高亮缺失及更多菜单分享歌词未带入 AI 译文的细节。

---

## 中文更新说明

### 外观控制与体验修复

- **歌词页右下角浮层按钮接入外观开关控制**：
  - `±0.5s` 偏移胶囊与偏移快捷条严格统一受 **设置 → 外观 → 歌词 → 显示歌词偏移快捷条** 控制，关闭时两者一并隐藏。
  - 伴奏跟唱按钮（`🎤`）与分享歌词按钮（`⬆️`）分别新增 **显示伴奏跟唱按钮**（`ui.lyrics_sing_button`）与 **显示分享歌词按钮**（`ui.lyrics_share_button`），均默认隐藏，完整接入外观设置页、设置搜索、快捷设置备份及四语言文案。
  - 当歌词浮层开关与 AI 翻译均为关闭时，歌词页底部不再渲染任何悬浮按钮；对应功能入口仍在「更多」菜单与播放工具中可用，且从「更多」菜单打开「分享歌词卡片」现在也会保留当前已启用的 AI 双语译文。
- **加固临时/合成曲目交互，杜绝歌单幽灵条目与底层报错**：
  - 核心层 `add_to_playlist` 拦截不可持久化的临时/合成曲目 UID（`copy:`、`vfs:`、`drop:`、`dlna:`、`radio:`、`podcast:`），防止试听「重复歌曲」具体副本、直接播放未入库文件或收听电台/播客时向歌单与同步队列写入无法播放的幽灵条目；评分与歌词编辑接口对非资料库合成 ID 返回规范的 `Unsupported` 提示，不再触发 `NotFound` 或 SQLite 外键约束错误。
  - 客户端在正在播放页、底栏、播放队列、队列搜索、保存队列为歌单及歌词页中统一隐藏对当前临时曲目不适用的操作（电台仍保留收藏红心）。
- **修复设置搜索定位高亮**：修复在设置中搜索并跳转「字体大小」与「存储管理」时无法高亮目标行并自动滚动到可见区域的问题。

## 下载产物

| 平台 | 文件 | 说明 |
| --- | --- | --- |
| Android（arm64） | `lekis-1.11.2-android-arm64.apk` | Android 8.0+ 手机 / 平板 / 折叠屏 / 车机（支持系统默认打开音频） |
| Windows x64 | `lekis-1.11.2-windows-x64-setup.exe` | 每用户安装器（内置音频文件关联注册、原子应用内更新、任务栏播控） |
| Windows x64 | `lekis-1.11.2-windows-x64.zip` | 便携版：解压即用（应用内亦支持一键注册默认音频播放器） |
| Linux x64 | `lekis-1.11.2-x86_64.AppImage` | 单文件自包含（glibc 2.35+），`chmod +x` 直接运行 |
| Linux x64 | `lekis-1.11.2-linux-amd64.deb` | Debian / Ubuntu / Linux Mint 原生安装包 |
| Linux x64 | `lekis-1.11.2-1.x86_64.rpm` | Fedora / openSUSE / RHEL 原生安装包 |
| Linux x64 | `lekis-1.11.2-linux-x64.tar.gz` | 通用绿色压缩包 |
| macOS（Apple Silicon · **Beta**） | `lekis-1.11.2-macos-arm64.dmg` | Beta 版：拖入 Applications（未签名首次请右键 → 打开） |
| `lekis-node`（无头 NAS 中枢） | `lekis-node-1.11.2-*` / `ghcr.io/aoxzh/lekis-node:1.11.2` | 可选 OpenSubsonic + HTTP 同步中枢（`amd64` / `arm64`） |

所有文件均附带可验证的 `SHA256SUMS.txt`。

---

## English Release Notes

**Lekis Music v1.11.2** is a polish and bug-fix patch release that puts every bottom-right lyrics overlay button under **Settings → Appearance → Lyrics** toggles (clean by default), hardens synthetic/ephemeral tracks (including Duplicates copy audition) against playlist corruption and raw errors, fixes Settings search reveal for Font Scale and Storage, and ensures sharing lyrics from the More menu preserves active AI translations.

### Appearance Controls & Bug Fixes

- **Lyrics Bottom-Right Overlay Buttons Gated Behind Appearance Settings**:
  - Both the `±0.5s` offset toggle pill and the inline offset bar are now strictly governed by **Settings → Appearance → Lyrics → Show lyrics offset bar** (both hide when off).
  - Added **Show Sing button** (`ui.lyrics_sing_button`) and **Show share lyrics button** (`ui.lyrics_share_button`), both hidden by default, wired across Appearance settings, Settings search, quick settings backup, and all 4 locales.
  - When all lyrics overlay toggles and AI translation are off, no floating controls render over the bottom of the lyrics pane; the corresponding features remain accessible via the **More** menu and **Playback Tools**, and **More → Share Lyrics Card** now preserves active cached AI translations.
- **Harden Synthetic / Ephemeral Tracks Across Core & UI**:
  - Core `add_to_playlist` rejects ephemeral synthetic UIDs (`copy:`, `vfs:`, `drop:`, `dlna:`, `radio:`, `podcast:`) so auditioning duplicate copies, playing dropped/unindexed files, or listening to radio/podcasts can never persist unplayable ghost rows into playlists or sync logs; rating and lyrics-edit endpoints return clean `Unsupported` errors instead of raw `NotFound` or SQLite foreign-key failures.
  - Now Playing, Player Bar, Mobile & Desktop Queue menus, Queue Filter, Save Queue as Playlist, and the empty-lyrics search button now consistently hide library-only actions for synthetic negative IDs (while preserving radio station favorites).
- **Fix Settings Search Highlight & Scroll-to-Reveal**: Promoted the `settings-font-scale` and `settings.storage` keys onto their outer setting tiles so jumping to **Font Size** or **Storage** from Settings search highlights and scrolls the target row into view.
