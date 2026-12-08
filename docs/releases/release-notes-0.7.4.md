月兔音乐（Lekis Music）0.7.4 **全站统一接入官方 `liquid_glass_widgets`（iOS 27 原生组件体系）** 解决液态与扁平按钮混排问题，并 **修复直板手机横屏打开随身听卡座时的 UI 崩溃**。有问题欢迎[提 issue](https://github.com/aoxzh/lekis-music/issues)。

## 重点更新

- **全站统一官方 `liquid_glass_widgets` 组件体系**：
  - 底部导航栏直接采用官方 `GlassTabBar.bottom`（原生 iOS 27 物理果冻透镜与滑动切换）；
  - 全应用所有开关（`GlassSwitch`）、分段选择器（`GlassSegmentedControl`）、筛选/选项胶囊（`GlassToggle.button`）与首页/专辑操作按钮（`GlassButton.custom`）通过全局 `LekisGlassStyleScope` 统一管理；
  - 在「液态玻璃」与「扁平」之间切换（或桌面端运行）时，全站控件同步一致切换，彻底消除半液态半扁平的割裂感。
- **修复直板手机横屏卡座崩溃与溢出**：
  - 修复常规直板手机横屏（如 844×390、800×360、667×340）下 `UnfoldedWalkmanLayout` 固定高度 `clamp` 越界抛 `ArgumentError` 崩溃的问题；
  - 为短横屏新增自适应紧凑卡座布局、紧凑单行底部进度控制条以及横屏歌词自适应排布。

## 下载

| 平台 | 文件 | 说明 |
| --- | --- | --- |
| Android（arm64） | `lekis-0.7.4-android-arm64.apk` | 64 位 ARM 手机 / 平板 / 折叠屏 |
| Windows x64 | `lekis-0.7.4-windows-x64-setup.exe` | 每用户安装器，支持在线更新 |
| Windows x64 | `lekis-0.7.4-windows-x64.zip` | 免安装：解压后运行 `lekis.exe` |
| macOS（Apple Silicon） | `lekis-0.7.4-macos-arm64.dmg` | 打开后拖入 Applications |
| macOS（Apple Silicon） | `lekis-0.7.4-macos-arm64.zip` | 应用内更新载荷，也可手动解压 |
| Linux x64 | `lekis-0.7.4-linux-x64.AppImage` | 单文件，`chmod +x` 后直接运行 |
| Linux x64 | `lekis-0.7.4-linux-x64.tar.gz` | 解压后运行目录里的 `lekis` |

`SHA256SUMS.txt` 包含所有文件的 SHA-256 校验和。

---

## English

Lekis Music 0.7.4 adopts the **official `liquid_glass_widgets` iOS 27 component suite app-wide** (eliminating mixed flat/glass buttons) and fixes the **slab phone landscape Walkman Deck UI crash**. Please [open an issue](https://github.com/aoxzh/lekis-music/issues) for problems.

**Highlights**

- **App-wide official `liquid_glass_widgets` iOS 27 components**:
  - Bottom navigation now uses `GlassTabBar.bottom` directly; all switches (`GlassSwitch`), segmented controls (`GlassSegmentedControl`), filter chips (`GlassToggle.button`), and primary/pill action buttons (`GlassButton.custom`) switch atomically via `LekisGlassStyleScope` between authentic iOS 27 Liquid Glass and flat Material 3.
- **Fixed slab phone landscape Walkman crash**:
  - Removed the invalid `deckHeight.clamp(240, maxHeight - 108)` bound that threw `ArgumentError` on short landscape phone screens (`844×390`, `800×360`, `667×340`).
  - Added a dedicated compact landscape layout with adaptive deck height, single-row scrub footer, and responsive lyrics layout.

**Downloads:** Android arm64 APK; Windows x64 installer or portable ZIP; macOS arm64 DMG or ZIP; Linux x64 AppImage or tar.gz. Checksums are in `SHA256SUMS.txt`.
