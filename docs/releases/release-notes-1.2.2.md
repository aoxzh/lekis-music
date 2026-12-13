# Lekis Music v1.2.2 (2026-12-13)

**月兔音乐（Lekis Music）v1.2.2 发布！** 本版本围绕**黑胶播放页物理逻辑与视觉精修**、**全站页面 UI 质感统一**以及**Windows / 桌面端稳态与后台内存占用瘦身**展开系统打磨。

> **平台说明**：Windows、Android（含车机与 Android Auto）、Linux 为正式版；macOS（Apple Silicon）当前随本版本以 **Beta** 形式发布。

---

## 中文更新说明

### 黑胶播放页与正在播放区精修

- **唱臂物理逻辑校准**：暂停时唱头完全抬离转盘边缘并精准落入右侧停放卡扣；播放时随曲目进度线性由最外圈音轨寻道至最内圈音轨（不触碰纸标）。机身左上角与左下角改为嵌入式运行微光点与光学频闪视窗，消除假按钮误导。
- **主次视觉层级与栅格对齐**：提升暗/灰封面下的强调色对比度，将主播放键升级为高对比立体圆盘锚点；修复随机/循环激活态“圆套方”冲突；消除滑块默认水平留白，使标题、进度条、等宽时间戳、通栏音量条与底栏 6 图标对齐同一组左右垂直基准线。
- **信息表达与宽屏平衡**：`FLAC 24/48` 等音频规格拆分为独立高对比描边胶囊标签；未评分曲目隐藏容易与喜欢混淆的空心五角星（入口保留在更多菜单，已评分曲目展示 `★ N`）；黑胶宽屏模式新增完整方形专辑封面预览并收敛双栏舞台比例；顶栏增加安全边距并升级为直观样式切换胶囊。

### 全站页面 UI 质感提升

- **封面墙与复古机身可读性修复**：修复封面墙在亮色专辑下暗遮罩叠黑字的缺陷并增加平滑悬停播放动效；为 CD 机与随身听卡座歌词卡片锁定深色主题，浅色应用模式下同样清晰易读。
- **桌面端交互与细节统一**：修复深色主题队列高亮、桌面底栏开关、歌曲行与首页胶囊对比度及撞色问题；统一桌面底栏右侧按钮间距与独占模式激活态，居中对齐音量浮层；为侧边栏与导航轨补全右侧 1px 分割线与标签右边距；优化歌曲行音质标签、固定时长列宽、歌词浮层防碰撞与书架翻页边界禁用；为随身听卡座补全等宽计时与统一样式切换菜单。

### 桌面端内存占用优化

- **图片与 GPU 纹理缓存瘦身**：将桌面 `imageCache` 上限由 `192 MB` 收敛至 `80 MB / 350 张` 并按缩略图桶量化 `cacheWidth`，避免窗口缩放与多视图重复缓存未压缩 RGBA 位图；窗口隐藏至托盘时自动释放图片与背景纹理缓存。
- **播放页背景与渲染层优化**：大幅缩减背景烘焙纹理尺寸（渐变 `256px`、顶栏遮罩 `1px` 宽、颗粒 `512px`）并补全 `Picture.dispose()`；收敛黑胶旋转层冗余离屏表面；补全在线封面、电台图标与候选预览图的 `cacheWidth` / `ResizeImage`。
- **按需挂载与 Rust 核心减负**：首页 6 个 Tab 改为首次访问再挂载，收敛分页缓存上限；SQLite 只读连接池收紧至 2 个并下调单连接页缓存与 mmap 上限；所有内置元信息提供方共享单个 `reqwest::Client` 与 TLS 根证书池。

## 下载产物

| 平台 | 文件 | 说明 |
| --- | --- | --- |
| Android（arm64） | `lekis-1.2.2-android-arm64.apk` | Android 8.0+ 手机 / 平板 / 折叠屏 / 车机（含 Android Auto 与车载大屏模式） |
| Windows x64 | `lekis-1.2.2-windows-x64-setup.exe` | 每用户安装器，支持应用内更新、任务栏播控与开机自启 |
| Windows x64 | `lekis-1.2.2-windows-x64.zip` | 便携版：解压即用 |
| Linux x64 | `lekis-1.2.2-x86_64.AppImage` | 单文件自包含（glibc 2.35+），`chmod +x` 直接运行 |
| Linux x64 | `lekis-1.2.2-linux-amd64.deb` | Debian / Ubuntu 原生安装包 |
| Linux x64 | `lekis-1.2.2-1.x86_64.rpm` | Fedora / openSUSE / RHEL 原生安装包 |
| Linux x64 | `lekis-1.2.2-linux-x64.tar.gz` | 通用绿色压缩包 |
| macOS（Apple Silicon · **Beta**） | `lekis-1.2.2-macos-arm64.dmg` | Beta 版：拖入 Applications（未签名首次请右键 → 打开） |
| `lekis-node`（无头 NAS 中枢） | `lekis-node-1.2.2-*` / `ghcr.io/aoxzh/lekis-node:1.2.2` | 可选 OpenSubsonic + HTTP 同步中枢（`amd64` / `arm64`） |

所有文件均附带可验证的 `SHA256SUMS.txt`。

---

## English Release Notes

**Lekis Music v1.2.2** brings precision **Vinyl Turntable physics & Now Playing grid alignment**, **cross-page UI craft & contrast fixes**, and **substantial desktop/Windows memory optimizations**.

### Highlights

- **Vinyl Now Playing Physics & Grid Overhaul**:
  - Calibrated tonearm rest angle (`-0.27 rad`, fully off-platter in the arm-rest clip when paused) and linear outer-to-inner groove tracking (`-0.05..+0.29 rad` when playing); replaced protruding fake buttons on the plinth with recessed status indicators.
  - Boosted low-saturation cover accent contrast, elevated the primary Play/Pause CTA with a crisp tactile finish, removed square-inside-circle Shuffle/Repeat icons, added flush edge-to-edge Seek & Volume sliders aligned strictly with Title and the bottom 6-icon toolbar, split Hi-Res audio badges into outlined capsules, hid ambiguous unrated inline stars, and added a crisp square album sleeve thumbnail in wide Vinyl mode.
- **Cross-Page UI Polish**:
  - Fixed Cover Wall black-on-dark-scrim text on bright covers, locked dark lyrics themes inside CD Player & Walkman cards, lifted dark-mode `accentSoft` text/icon contrast across Queue, Player Bar, Track Tile, Settings & Home pills, unified desktop Player Bar spacing & Exclusive active state, centered the volume popover, added 1 px Sidebar/NavRail seam borders, fixed TrackTile quality badge & duration column alignment, prevented Lyrics overlay collisions, disabled ArtworkShelf arrows at scroll ends, and added tabular timers & style switcher to Walkman.
- **Windows / Desktop Memory Optimization**:
  - Reduced desktop `imageCache` cap from `192 MB` to `80 MB / 350 entries`, quantized `ArtworkImage` `cacheWidth` to thumbnail buckets, and trimmed image & backdrop caches when hidden to tray.
  - Shrunk Now Playing baked backdrop textures up to 16× with proper `Picture.dispose()`, lazy-mounted unvisited tabs, tightened `PagedList` page caps, resized online image sites, tightened SQLite reader pool & cache/mmap pragmas, and shared a single `reqwest::Client` across all built-in enrichment providers.
