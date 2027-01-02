# Lekis Music v2.1.2 (2027-01-02)

**月兔音乐（Lekis Music）v2.1.2** 聚焦回应社区反馈 **Issue #39（移动端 / 国砖播放器精简队列顶部栏与全高「已暂存队列」抽屉）** 与 **Issue #38（正在播放三态可视化：新增音量包络波形模式）**，同时落地了 `lekis-core` 按目录细粒度实例锁与零全局互斥锁加固、双语隐私政策，以及 WinGet 1.28.0 正式上架与自动发布同步支持。

---

## 中文更新说明

### 社区反馈体验升级（#39、#38）

- **移动端与国砖精简队列顶部栏及全高「已暂存队列」抽屉（#39）**：
  - 将移动端/国砖 `QueueView` 原先分开堆叠的暂存栏、标签切换栏与常驻筛选框合并为单行响应式紧凑顶部栏（按屏宽自适应 `34×40`–`42×44` 按钮，兼容 `320×480` / `360×640` 小屏及 `2.0×` 字体缩放零溢出），为播放列表多释放约 `150 dp` 纵向可视空间。
  - 新增「已暂存队列」（激活态带强调圆点）、「播放历史」切换与可折叠内联筛选图标（展开自动聚焦、支持清空/关闭与 `Esc` 收起；定位当前曲目自动清除活动筛选）；移动端/国砖「已暂存队列 → 管理」抽屉（`showQueueStashSheet`）扩展至完整可用高度，桌面端保持原有边界弹窗与队列侧栏不变。
- **正在播放三态可视化与全新音量包络波形模式（#38）**：
  - 正在播放页与全屏舞台的可视化切换升级为三态循环：**关闭 → 频谱柱状（FFT）→ 音量包络波形（Volume Envelope）→ 关闭**，完整覆盖简/繁/英/日四语提示文案，并向下兼容旧版 `'true'` / `'false'` 持久化键值。
  - 全新音量包络滚动柱状轨迹采用固定长度 `Float32List` 环形缓冲与复用 `Path`/`Paint`/`Shader` 缓存（热绘制零分配），支持暂停平滑衰减自动停帧及低功耗模式零帧守卫。

### 核心并发加固、隐私合规与 WinGet 分发

- **按目录细粒度侧车锁与清零 `lekis-core` 全局互斥锁**：移除侧车全局 `OnceLock<Mutex>`、`static BACKFILL_RUNNING` 及播客全局 `PENDING_AUTO_DELETE` 静态注册表，全面收敛为 `Services` 实例级 `DirMetaLocks`（按 `(SourceId, dir)` 并发隔离、不跨 `.await` 持外锁并自动清理空闲弱引用）与 `PodcastClient` 实例状态；将全局互斥锁架构守护扩展至 `core/crates/lekis-core/src/`（零豁免），收紧 7 项历史文件行上限并同步 `docs/ARCHITECTURE.md` 与插件主页链接。
- **双语隐私政策与 WinGet 1.28.0 正式分发**：新增中英双语 `PRIVACY.md` 与官网隐私政策页（`https://lekis.aoxzh.org/privacy.html`），升级 WinGet 清单至 Schema `1.28.0` 并补齐 `PrivacyUrl`；在 `release.yml` 中新增配置 `WINGET_TOKEN` 时自动提交的 `publish-winget` 发布任务。

## 下载产物

| 平台 | 文件 | 说明 |
| --- | --- | --- |
| Android（arm64） | `lekis-2.1.2-android-arm64.apk` | Android 8.0+ 手机 / 平板 / 折叠屏 / 国砖 / 车机（支持系统默认打开音频） |
| Windows x64 | `lekis-2.1.2-windows-x64-setup.exe` | 每用户安装器（亦支持 `winget install aoxzh.LekisMusic`） |
| Windows x64 | `lekis-2.1.2-windows-x64.zip` | 便携版：解压即用（应用内亦支持一键注册默认音频播放器） |
| Linux x64 | `lekis-2.1.2-x86_64.AppImage` | 单文件自包含（glibc 2.35+），`chmod +x` 直接运行 |
| Linux x64 | `lekis-2.1.2-linux-amd64.deb` | Debian / Ubuntu / Linux Mint 原生安装包 |
| Linux x64 | `lekis-2.1.2-1.x86_64.rpm` | Fedora / openSUSE / RHEL 原生安装包 |
| Linux x64 | `lekis-2.1.2-linux-x64.tar.gz` | 通用绿色压缩包 |
| macOS（Apple Silicon · **Beta**） | `lekis-2.1.2-macos-arm64.dmg` | Beta 版：拖入 Applications（未签名首次请右键 → 打开） |
| `lekis-node`（无头 NAS 中枢） | `lekis-node-2.1.2-*` / `ghcr.io/aoxzh/lekis-node:2.1.2` | 可选 OpenSubsonic + HTTP 同步中枢（`amd64` / `arm64`） |

所有文件均附带可验证的 `SHA256SUMS.txt`。

---

## English Release Notes

**Lekis Music v2.1.2** delivers community requests **Issue #39 (compact mobile/DAP queue header & full-height Saved Queues sheet)** and **Issue #38 (3-state Now Playing visualizer with a new Volume Envelope mode)**, alongside per-directory sidecar concurrency locks, zero global mutex registries in `lekis-core`, bilingual Privacy Policy, and live WinGet 1.28.0 distribution.

### Community UX Improvements (#39, #38)

- **Compact Mobile / DAP Queue Header & Full-Height Saved Queues Sheet (#39)**:
  - Consolidated `QueueView`'s separate Saved Queues bar, Up Next/History tabs, and always-open search input into a single responsive compact header (`34×40`–`42×44` targets tested with zero overflow on `320×480` and `360×640` DAP screens at `1.0×` and `2.0×` text scale), reclaiming ~`150 dp` of vertical queue list space.
  - Added icon toggles for **Saved Queues** (with active accent dot), **History**, and a collapsible auto-focused inline **Filter** (clear/close buttons, `Esc` dismiss, and automatic filter clear on jump-to-current), while expanding `showQueueStashSheet` to full usable screen height on mobile/DAPs (desktop dialogs and `QueuePanel` remain unchanged).
- **3-State Now Playing Visualizer with Volume Envelope Mode (#38)**:
  - Upgraded the visualizer button in both `NowPlayingActions` and `FullscreenStagePage` to cycle through **Off → Spectrum FFT → Volume Envelope → Off**, with 4-locale tooltips (`EN`, `简体中文`, `繁體中文`, `日本語`) and backward-compatible `'true'`/`'false'` persistence.
  - Implemented a smooth scrolling Volume Envelope bar-trail renderer backed by a fixed `Float32List` ring buffer and cached `Path`/`Paint`/`Shader` objects (zero hot-loop allocations), complete with pause decay, ticker auto-stop, and `lowPower` zero-frame guards.

### Core Concurrency Hardening, Privacy & WinGet Distribution

- **Per-Directory Sidecar Locks & Zero Global Mutex Registries in `lekis-core`**: Replaced global `OnceLock<Mutex>` sidecar locks, `static BACKFILL_RUNNING`, and podcast `PENDING_AUTO_DELETE` with instance-scoped `DirMetaLocks` (fine-grained `(SourceId, dir)` serialization, never held across `.await`, with automatic weak-entry pruning) and `PodcastClient` state; extended `architecture_guard.rs` to cover `core/crates/lekis-core/src/` with an empty allowlist, tightened 7 `LEGACY_RATCHET` caps, and synced `docs/ARCHITECTURE.md` plus plugin manifest homepages.
- **Bilingual Privacy Policy & Live WinGet 1.28.0 Distribution**: Added bilingual `PRIVACY.md` and GitHub Pages privacy policy (`https://lekis.aoxzh.org/privacy.html`), upgraded WinGet manifests to Schema `1.28.0` with `PrivacyUrl`, and added an opt-in `publish-winget` release job when `WINGET_TOKEN` is configured.
