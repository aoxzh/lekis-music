# Lekis Music 0.11.3 (2026-12-10)

月兔音乐（Lekis Music）0.11.3 重点修复 **Windows / macOS / Linux 三端桌面快捷键劫持搜索框与输入法（IME）的问题**，并全面重塑 **Hi-Fi 磁带卡座（Walkman）播放界面的硬件质感与一体化结构**，让卡座更接近真实经典磁带机。有问题欢迎[提 issue](https://github.com/aoxzh/lekis-music/issues)。

## 中文更新说明

### 修复与改进

- **修复三端桌面（Windows / macOS / Linux）快捷键劫持输入法与文本输入**：
  - 修复 `PlayerShortcuts` 在搜索框及所有文本输入框（`SearchBar`、`TextField`、`TextFormField`）聚焦时劫持 `Space`、`Shift + ←/→`、`Ctrl/⌘ + ←/→/↑/↓` 的问题；现在在中文/日文/韩文等输入法组合选词按空格上屏、输入空格或用方向键选区移动光标时，不再误触播放/暂停、快进或切歌。
  - 专用硬件媒体键（播放/暂停、上一首、下一首）在输入时继续保持生效；只读 `SelectableText`（如非同步歌词）仍支持空格播放/暂停。
  - 优化焦点闭环：搜索框为空时按 `Esc` 自动失焦并将焦点稳定回落至 `PlayerShortcuts` 作用域，离开输入框或切换页面后空格播放/暂停即刻可用；正在播放页 `Esc` 在输入法组合态下不再误关页面，`SourcesPage` 的 `Ctrl+N` 在输入表单时不再误触发。
- **全新一体式 Hi-Fi 磁带卡座（Walkman）视觉与质感重塑**：
  - **阳极氧化黑拉丝铝一体机身**：告别杂乱的多色拼块与非真实装饰，采用深邃阳极氧化曜石黑拉丝铝面板、CNC 倒角高光、面板分模缝与真实内凹暗腔，将顶栏铭牌、主仪表仓、曲目进度与机械传输键整合为一台精致的一体式桌面磁带卡座（同时优化竖屏便携与折叠屏悬停布局）。
  - **完整 Compact Cassette 磁带仓门**：完整绘制 100.4×63.8 mm 烟熏磁带壳、五颗精密十字螺丝、底部梯形磁头窗与导带孔、棕褐色磁带走带条、档案纸质标签与播放时柔和暖钨丝仓腔背光。
  - **录音室模拟仪表与精密机械键排**：升级宽幅双独立 L/R 模拟 VU 表（顶部真实遮光内影、渐细指针与投影、通电暖钨丝背光）、3 位滚轮计数器与横向精密 `OUTPUT LEVEL` 推子；传输键排改用暗金属 CNC 倒角键帽配嵌入式微光 LED 缝灯。

## 下载

| 平台 | 文件 | 说明 |
| --- | --- | --- |
| Android（arm64） | `lekis-0.11.3-android-arm64.apk` | 64 位 ARM 手机 / 平板 / 折叠屏 |
| Windows x64 | `lekis-0.11.3-windows-x64-setup.exe` | 每用户安装器，支持在线更新 |
| Windows x64 | `lekis-0.11.3-windows-x64.zip` | 免安装：解压后运行 `lekis.exe` |
| macOS（Apple Silicon） | `lekis-0.11.3-macos-arm64.dmg` | 打开后拖入 Applications |
| macOS（Apple Silicon） | `lekis-0.11.3-macos-arm64.zip` | 应用内更新载荷，也可手动解压 |
| Linux x64 | `lekis-0.11.3-x86_64.AppImage` | 单文件自包含（glibc 2.35+），`chmod +x` 直接运行 |
| Linux x64 | `lekis-0.11.3-linux-x64.tar.gz` | 解压后运行目录里的 `lekis` |
| `lekis-node`（Linux / macOS / Windows） | `lekis-node-0.11.3-*.{tar.gz,zip}` | 无头 NAS 服务端（OpenSubsonic + 同步中枢），另提供 `ghcr.io/aoxzh/lekis-node:0.11.3` |

`SHA256SUMS.txt` 包含所有文件的 SHA-256 校验和。

---

## English Release Notes

### Fixes & Improvements

- **Fixed Desktop Keyboard Shortcuts Hijacking Text Input & CJK IME (Windows / macOS / Linux)**:
  - `PlayerShortcuts` now inspects the focused `EditableTextState` and yields `Space`, `Shift + Left/Right`, and `Ctrl/Cmd + Arrow` keys (returning `KeyEventResult.ignored`) whenever an editable text field (`SearchBar`, `TextField`, `TextFormField`) has focus. Pressing Space to type spaces or confirm CJK IME candidates no longer pauses playback, and text selection / cursor navigation shortcuts work as expected.
  - Dedicated hardware media keys remain active while typing, and read-only `SelectableText` (e.g., unsynced lyrics) still allows Space to play/pause.
  - Polished desktop focus handling: pressing `Escape` in an empty search box unfocuses cleanly back into `PlayerShortcuts`'s `FocusScope` so Space play/pause works immediately again; `Escape` on Now Playing leaves active IME composition intact; `Ctrl+N` on Sources yields while editing form fields.
- **Redesigned Hi-Fi Walkman Cassette Deck UI & Material Craft**:
  - **Unified Anodized Brushed-Aluminum Chassis**: Replaced the cluttered multi-block layout with a cohesive anodized obsidian brushed-aluminum Hi-Fi cassette deck featuring CNC parting seams, beveled edges, true inset cavities, and clean single-chassis ergonomics across desktop/unfolded, portrait cover, and foldable tabletop postures.
  - **Full Compact Cassette Bay**: Renders the complete 100.4×63.8 mm smoked cassette shell inside a recessed glass bay with five micro screws, bottom trapezoidal head bridge, capstan/guide holes, visible magnetic tape path, archival paper label, and warm tungsten bay illumination during playback.
  - **Studio Analog VU Meters & Machined Transport Keys**: Upgraded wide dual L/R analog VU meters (realistic top bezel hood shadow, tapered needles with dial shadow, tungsten backlight), 3-digit mechanical counter, horizontal calibrated `OUTPUT LEVEL` fader, and dark-anodized beveled transport keys with recessed micro LED status pips.

**Downloads:** Android arm64 APK; Windows x64 installer or portable ZIP; macOS arm64 DMG or ZIP; Linux x86_64 AppImage or tar.gz; `lekis-node` binaries (`linux-x64`, `linux-arm64`, `macos-arm64`, `windows-x64`) & `ghcr.io/aoxzh/lekis-node`. Checksums are in `SHA256SUMS.txt`.
