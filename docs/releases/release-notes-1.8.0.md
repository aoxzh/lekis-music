# Lekis Music v1.8.0 (2026-12-27)

**月兔音乐（Lekis Music）v1.8.0 正式发布！** 本次版本全面落地社区高赞桌面端改进建议（**#23：可拖拽调整分栏宽度、常驻多级子文件夹目录树、重启恢复上次页面与目录**），彻底解决 **Linux 字体混杂宋体/黑体、厚重原生标题栏与高分屏排版溢出** 等视觉痛点，并一次性带来 **歌词滑动定位与快捷 `±0.5s` 偏移调节、视觉化流派卡片、首页最近添加歌曲与已下载快捷入口、批量全选/收藏/下载、不可播曲目自动跳过、9 套音乐风格 EQ 预设、自然数字排序 + 发行年份/修改时间排序、播放历史单删与清空** 八大高频体验升级。

---

## 中文更新说明

### 桌面端效率三件套（#23）

- **可拖拽调整分栏宽度**：左导航侧栏（`180–380 dp`）、文件夹目录树（`200–600 dp`）与右侧队列/歌词面板（`260–540 dp`）均支持拖拽边缘无级调宽，支持悬停高亮反馈、双击恢复默认宽度及防挤压自适应保护，偏好跨重启自动保存。
- **常驻多级文件夹目录树**：宽窗文件夹浏览器升级为可展开/折叠的层级目录树，按需懒加载子目录、自动展开常用根目录、保留本地/SMB/WebDAV/OpenSubsonic/Jellyfin 音源标识与右键子树播放，并在右侧附带可点击路径面包屑。
- **记忆并恢复上次活跃页面与目录**：重启后自动回到退出前的页面、资料库子标签、文件夹目录、桌面设置分类与右侧上下文面板；若旧子目录已被移除则自动回退到最近有效父目录。默认开启，可在 **设置 → 外观** 中切换，并已纳入设置搜索与备份。

### Linux 深度视觉打磨与高分屏修复

- **统一 Linux CJK 无衬线排版**：重写 Linux 字体回退栈并锚定 Fontconfig `sans-serif`，根治 Linux Mint / Ubuntu 等环境下中文在不同字重间混用宋体与黑体的问题；同步美化桌面滚动条。
- **Linux 一体化自绘标题栏**：在堆叠窗口管理器（Cinnamon / GNOME / KDE / XFCE 等）下启用 `34 dp` 专辑氛围一体化标题栏，消除厚重灰色原生标题栏与启动白屏闪烁；自动识别 i3 / Sway / Hyprland 等平铺窗口管理器并支持 `LEKIS_NATIVE_TITLEBAR=1` 环境变量回退。
- **高分屏文本缩放与窄窗适配**：修复 `1.5×/2.0×` 缩放下底栏计时器折行（`-0:5\n6`）、窄窗进度条溢出及侧栏 `月兔音乐` 标题截断问题，并提升侧栏与播放底栏的层次质感。

### 歌词、发现页、曲库与播放引擎全面升级

- **歌词滑动定位（Scroll-to-Seek）与快捷 `±0.5s` 偏移**：手动拖动或滚轮浏览经典歌词时自动显示居中时间戳定位线与播放按钮，一点即跳；同步歌词顶栏常驻 `±0.5s` 快捷胶囊，随时展开/收起偏移调节栏。
- **视觉化流派卡片网格**：流派页升级为 2–6 列响应式色彩渐变卡片，按中/繁/英/日流派名自动匹配主题渐变色与语义图标。
- **首页发现增强与完整批量操作**：首页并列展示**最近添加的专辑**与紧凑多行**最近添加的歌曲**，并在存在离线曲目时于快捷条展示**已下载**入口；曲库批量多选工具栏新增**全选/取消全选**、**批量收藏/取消收藏**与**批量下载**。
- **不可播曲目自动跳过**：队列遇到失效、损坏或离线不可播曲目时默认按切歌方向自动跳过（单次上限保护且可随时被用户操作打断）并给出简洁提示；可在 **设置 → 播放** 开关，并已接入设置搜索与备份。
- **9 套音乐风格 EQ 预设**：均衡器页升级为 `音乐风格 | 耳机型号` 分段切换，新增 **流行、摇滚、爵士、电子、人声、重低音、古典、原声、深夜** 9 套安全余量预设与一键平直复位，完整保留全部 10 套耳机 AutoEQ 预设。
- **自然数字排序与新排序维度**：SQLite 排序键与迁移（`0019`）升级为自然数字序（`Track 2 < Track 10`、`CD 2 < CD 10`、`第2章 < 第10章`），同步在资料库与智能歌单新增**发行年份**与**文件修改时间**排序。
- **播放历史清理**：支持单曲左滑、菜单或桌面行内按钮移除单条记录，以及确认后**清空播放历史**，不影响歌曲收藏、评分、总播放次数与歌单。
- **四语言完整对齐**：全部新增界面、预设名与提示语均已完成 `English`、`简体中文`、`繁體中文`、`日本語` 完整适配。

## 下载产物

| 平台 | 文件 | 说明 |
| --- | --- | --- |
| Android（arm64） | `lekis-1.8.0-android-arm64.apk` | Android 8.0+ 手机 / 平板 / 折叠屏 / 车机（支持系统默认打开音频） |
| Windows x64 | `lekis-1.8.0-windows-x64-setup.exe` | 每用户安装器（内置音频文件关联注册、原子应用内更新、任务栏播控） |
| Windows x64 | `lekis-1.8.0-windows-x64.zip` | 便携版：解压即用（应用内亦支持一键注册默认音频播放器） |
| Linux x64 | `lekis-1.8.0-x86_64.AppImage` | 单文件自包含（glibc 2.35+），`chmod +x` 直接运行 |
| Linux x64 | `lekis-1.8.0-linux-amd64.deb` | Debian / Ubuntu 原生安装包 |
| Linux x64 | `lekis-1.8.0-1.x86_64.rpm` | Fedora / openSUSE / RHEL 原生安装包 |
| Linux x64 | `lekis-1.8.0-linux-x64.tar.gz` | 通用绿色压缩包 |
| macOS（Apple Silicon · **Beta**） | `lekis-1.8.0-macos-arm64.dmg` | Beta 版：拖入 Applications（未签名首次请右键 → 打开） |
| `lekis-node`（无头 NAS 中枢） | `lekis-node-1.8.0-*` / `ghcr.io/aoxzh/lekis-node:1.8.0` | 可选 OpenSubsonic + HTTP 同步中枢（`amd64` / `arm64`） |

所有文件均附带可验证的 `SHA256SUMS.txt`。

---

## English Release Notes

**Lekis Music v1.8.0** delivers the top-requested desktop usability upgrades (**#23: resizable split panes, always-visible hierarchical folder tree, and automatic last-view restoration**), overhauls **Linux typography, integrated CSD window chrome, and HiDPI text scaling**, and ships **8 high-impact playback & library improvements**: Lyrics Scroll-to-Seek + instant `±0.5s` offset toggle, Visual Genre Cards, Home Recently Added Songs + Downloaded quick entry, full Batch Multi-Select actions, Auto-Skip Unplayable Tracks, 9 Sound-Style EQ presets, Natural Numeric Sorting + Release Year / File Modified sort modes, and Play History Hygiene.

### Desktop Ergonomics (#23)

- **Resizable Split Panes**: Drag to resize the Navigation Sidebar (`180–380 dp`), Folder Tree (`200–600 dp`), and Right Queue/Lyrics Panel (`260–540 dp`) with hover/drag highlights, double-click width reset, responsive center-pane protection, and persistent widths across restarts.
- **Always-Visible Hierarchical Folder Tree**: Upgraded desktop Folder Browser with a lazy-loaded, expandable/collapsible subfolder tree, source-kind icons, clickable breadcrumb navigation, and full subtree play/queue actions.
- **Remember & Restore Last Active View**: Restores the last active tab, Library segment, Folder source & path (safely walking up to the nearest valid parent if moved/deleted), Settings category, and right context pane before the first frame. Enabled by default with an Appearance toggle, Settings search entry, and Settings backup support.

### Linux Visual Polish & HiDPI Fixes

- **Uniform Linux CJK Sans-Serif Typography**: Rebuilt the Linux font stack anchored on Fontconfig `sans-serif` with comprehensive CJK sans-serif fallbacks, eliminating mixed serif/sans-serif glyphs on Linux Mint / Ubuntu, alongside pill-styled desktop scrollbars.
- **Integrated Linux Window Chrome**: Slim `34 dp` ambient-tinted integrated titlebar on stacking WMs eliminating the bulky gray native GTK titlebar and startup white flash, with automatic tiling-WM detection and `LEKIS_NATIVE_TITLEBAR=1` opt-out.
- **HiDPI Scaling & Narrow Layout Fixes**: Eliminated wrapped timestamps (`-0:5\n6`), squeezed PlayerBar seek overflow at `1.5×–2.0×` text scaling, and clipped sidebar brand titles, while adding subtle surface depth to the sidebar and player bar.

### Lyrics, Discovery, Library & Playback Upgrades

- **Lyrics Scroll-to-Seek & Instant `±0.5s` Offset**: Scrolling or wheeling through synced lyrics reveals a center timestamp guide and one-tap seek button; a compact `±0.5s` toolbar pill toggles the inline offset bar on demand.
- **Visual Genre Cards Grid**: Responsive 2–6 column gradient genre cards with curated palettes and semantic icons across EN / ZH / ZH-TW / JA genre names.
- **Home Discovery & Batch Multi-Select**: Home now displays both **Recently Added Albums** and a compact multi-row **Recently Added Songs** shelf plus a **Downloaded** quick-entry capsule when offline tracks exist; batch selection now supports **Select All / Deselect All**, **Batch Favorite / Unfavorite**, and **Batch Download**.
- **Auto-Skip Unplayable Tracks**: Automatically skips broken, missing, or unreachable tracks in the queue (direction-aware for Next/Previous, bounded, preemptible) with a concise toast and a **Playback** toggle wired into Settings search and backup.
- **9 Sound-Style EQ Presets**: Equalizer now offers `Sound Styles | Headphones` tabs with 9 headroom-safe presets (Pop, Rock, Jazz, Electronic, Vocal, Bass Boost, Classical, Acoustic, Late Night) and a quick Flat reset alongside all 10 existing Headphone AutoEQ presets.
- **Natural Numeric Sorting & New Sort Modes**: Natural numeric sort keys (`Track 2 < Track 10`, `CD 2 < CD 10`, `第2章 < 第10章`) with automatic DB migration (`0019`), plus **Release Year** and **File Modified** sort modes across Library and Smart Playlists.
- **Play History Hygiene**: Remove individual history items (swipe, menu, or inline desktop action) or **Clear All** with confirmation while preserving favorites, ratings, play counts, and playlists.
- **Full 4-Locale Parity**: Complete localization across `en`, `zh`, `zh_TW`, and `ja`.
