# Lekis Music v1.6.1 (2026-12-25)

**月兔音乐（Lekis Music）v1.6.1 发布！** 本次版本聚焦 **全站 UI 与按钮体系收口、桌面/移动跨平台人体工学打磨以及四语言界面文案精修**，让整体观感更克制统一、窄窗与触控交互更顺手、各语言文案更自然清晰。

---

## 中文更新说明

### UI 与控件体系全面统一

- **按钮、卡片与焦点规范**：按桌面端（`34dp` 高度 / `8dp` 圆角）与移动端（`40dp` 高度 / `14dp` 圆角）统一主按钮、次级按钮、危险确认按钮、分段控件、卡片描边与输入框焦点环，修正浅色激活态对比度。
- **统一徽章与交互组件**：新增 `LekisBadge` 统一替换正在播放页、曲库、歌单、互联、补全、播客、电台与插件页中风格各异的标签胶囊；统一全局 `LekisSlider` 与 `LekisChoiceChip`；移除侧边栏多余发光装饰及历史界面兼容层。

### 跨平台人体工学与布局修复

- **桌面端窄窗与设置页响应式升级**：桌面设置页支持 `>= 960dp`、`700–960dp` 与 `< 700dp` 单栏三段自适应切换；桌面底栏窄窗改用溢出菜单收纳次要按钮，修复 `480dp` 及大字号缩放下的布局溢出；有系统硬件音量键的平台自动隐藏重复音量浮层；窄窗迷你播放条补齐鼠标悬停反馈。
- **移动端触控与数值排版**：补齐移动端歌曲收藏/评分、播放控制与首页胶囊的 `>= 44–48dp` 触控热区；元信息补全批量按钮移入自适应换行工具栏防窄屏溢出；播放时长、均衡器 dB/Hz、听歌统计、存储空间、下载与桌面歌词数值统一改用等宽数字（Tabular Figures）。
- **车载模式与页面布局精修**：车载大屏模式对齐深色 OLED 主题令牌并新增 `Esc` 退出快捷键；重构在线目录搜索、社区合集与音源页顶栏操作层级。

### 四语言文案与术语统一

- **精简自然化界面文案**：逐项梳理 `English`、`简体中文`、`繁體中文`、`日本語` 全部词条，移除开发术语、过期说明与冗余措辞，并补全电台与 Scrobble 凭据多语言支持。
- **统一各语种术语**：完成 300+ 条繁体中文惯用语自然化（如`媒體庫`、`等化器`、`播放清單`、`快速鍵`、`自訂`），并统一简中、英文、日文的术语与标点规范。

## 下载产物

| 平台 | 文件 | 说明 |
| --- | --- | --- |
| Android（arm64） | `lekis-1.6.1-android-arm64.apk` | Android 8.0+ 手机 / 平板 / 折叠屏 / 车机（支持系统默认打开音频） |
| Windows x64 | `lekis-1.6.1-windows-x64-setup.exe` | 每用户安装器（内置音频文件关联注册、原子应用内更新、任务栏播控） |
| Windows x64 | `lekis-1.6.1-windows-x64.zip` | 便携版：解压即用（应用内亦支持一键注册默认音频播放器） |
| Linux x64 | `lekis-1.6.1-x86_64.AppImage` | 单文件自包含（glibc 2.35+），`chmod +x` 直接运行 |
| Linux x64 | `lekis-1.6.1-linux-amd64.deb` | Debian / Ubuntu 原生安装包 |
| Linux x64 | `lekis-1.6.1-1.x86_64.rpm` | Fedora / openSUSE / RHEL 原生安装包 |
| Linux x64 | `lekis-1.6.1-linux-x64.tar.gz` | 通用绿色压缩包 |
| macOS（Apple Silicon · **Beta**） | `lekis-1.6.1-macos-arm64.dmg` | Beta 版：拖入 Applications（未签名首次请右键 → 打开） |
| `lekis-node`（无头 NAS 中枢） | `lekis-node-1.6.1-*` / `ghcr.io/aoxzh/lekis-node:1.6.1` | 可选 OpenSubsonic + HTTP 同步中枢（`amd64` / `arm64`） |

所有文件均附带可验证的 `SHA256SUMS.txt`。

---

## English Release Notes

**Lekis Music v1.6.1** focuses on **app-wide UI & button unification, cross-platform desktop/mobile ergonomics, and a complete 4-language copywriting polish**.

### Unified UI & Controls

- **Consistent Buttons, Cards & Focus States**: Standardized primary, tonal, outlined, destructive, and segmented buttons along with card borders, corner radii (`34dp` / `8dp` on desktop, `40dp` / `14dp` on mobile), selected contrast, and input focus rings.
- **Shared Badges & Controls**: Introduced `LekisBadge` across Now Playing, Library, Playlists, Connect, Enrich, Podcasts, Radio, and Plugins; standardized `LekisSlider` and `LekisChoiceChip`; cleaned up stray sidebar/brand glow effects and removed legacy UI compatibility shims.

### Cross-Platform Ergonomics & Layout Fixes

- **Responsive Desktop Settings & Playback Bar**: Added a 3-tier responsive `DesktopSettingsView` (`>= 960dp`, `700–960dp`, and `< 700dp` single-pane fallback); replaced `PlayerBar` scaling on narrow windows with a responsive overflow menu, hid the redundant volume popover on platforms with hardware volume controls, and fixed `PlayerBar` overflow at `480dp` and `1.5×/2.0×` text scaling.
- **Touch Targets & Tabular Numerals**: Raised mobile touch targets to `>= 44–48dp` on track favorite/rating controls, playback buttons, and home pills; wrapped Enrich batch actions below the header on narrow screens; applied tabular figures across timers, EQ readouts, listening stats, storage totals, downloads, and desktop lyrics settings.
- **Car Mode & Page Polish**: Aligned Car Mode with the dark OLED Lekis theme tokens (with `Escape` to exit); tightened Catalog Search, Online Collections, and Sources header layouts.

### 4-Locale Copywriting & Terminology Polish

- Tightened UI copy across all four locales (`English`, `简体中文`, `繁體中文`, `日本語`), removing internal jargon, filler phrasing, and outdated notes while localizing remaining radio and scrobble labels.
- Naturalized 300+ Traditional Chinese (`zh_TW`) entries and unified terminology and punctuation across `en`, `zh`, `zh_TW`, and `ja`.
