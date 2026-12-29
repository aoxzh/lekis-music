# Lekis Music v2.0.1 (2026-12-30)

**月兔音乐（Lekis Music）v2.0.1** 是针对 v2.0.0 的稳定修复版本，集中解决 **Issue #31（跨源自动合并、槽位消歧、重复检测 SQL 与升级重扫）**、**Issue #23（Linux ALSA DAC 启动恢复、关闭按钮与托盘隐藏判断）**、**Issue #32 / #26（VFS 代际栅栏与 DSD/APE 瞬时 I/O 错误分类）**，并加固应用内更新器 `lekis-node`/ABI 保护与 **macOS `arm64`-only CI 交叉编译链路**。

---

## 中文更新说明

### 资料库、重复检测与跨源合并修复（#31）

- **文件名兜底解析与全排列不变槽位身份**：增强 `lekis_types::filename_meta` 对 CJK 分隔符、括号前缀及 `CD`/`Disc`/`Disk` 父目录的识别并保留纯数字文件名主干；规范化碟号/曲号槽位（`None`/`0`/`Some(1)` 统一为 `slot:1:{track}`），补充无专辑同目录槽位消歧与多碟子目录区分，保持正序、逆序、随机及逐条分批扫描的全排列不变性。
- **修复重复检测 SQL 与误报/漏检**：重构 `DUPLICATE_CTE`（无槽位 `meta_key`、保留未编号曲目 `NULL` 碟号与窗口槽位边界），避免将 Disc 1 与 Disc 2 误合并或漏检相邻 Track 1 重复副本。
- **跨源自动合并防护与升级自动修复**：在 `unified` 合并器中增加专辑/槽位冲突保护与内嵌数字词元校验，防止不同曲目被跨源折叠或经同源桥接误并；共享索引 `FORMAT_VERSION` 升至 `2` 并扩展 `zero_duration_paths` 召回，升级重扫即可自动修复旧版历史共享 `track_id` 行及无标签编号碰撞。

### Linux DAC 启动恢复与窗口关闭/托盘修复（#23）

- **ALSA `cpal` 精确匹配、序号漂移防护与离线安全回退**：优先精确匹配设备 `id()`，其次回退同名/同前缀匹配，并在数字 `CARD=N` 漂移时严格校验设备名，防止拔除 USB DAC 后劫持板载声卡；保存的 DAC 启动时若暂时离线，安全回退为默认设备与共享模式（使用默认 EQ，不套用离线 DAC EQ 或独占锁定扬声器），并结合有界启动重探（`750ms` / `2000ms`）在设备上线后自动恢复。
- **修复 Linux 关闭按钮无响应与无面板“僵尸托盘”**：Linux 关闭与退出改为显式通过原生窗口通道执行，并在隐藏到托盘前校验 `IsStatusNotifierHostRegistered`，避免仅有后台监视器（如 `xapp-sn-watcher` / `kded`）但无活跃面板宿主时窗口关不了或隐藏后无法找回。

### VFS 代际栅栏与 DSD/APE 瞬时 I/O 分类（#32、#26）

- **VFS 单调代际栅栏（epoch fencing）**：为 `CoreVfsProvider` 与 `Services::vfs` 加入 `(epoch, Option<Arc<dyn Vfs>>)` 单调栅栏，在启动本地监听前重读音源配置，并让同步流程复用单飞 VFS 实例，消除并发重连竞态。
- **DSD/APE 瞬时 I/O 错误分类**：接入统一 `classify_io_error` 判定，将瞬时网络/I/O 故障与单曲损坏彻底分离，加固 #32 防连环跳过保护。

### 应用内更新器、界面缓存与 macOS `arm64` CI 加固

- **应用内更新器防错配守卫**：所有平台排除 `lekis-node` 无头服务归档；新增 Linux 与 macOS ABI 架构校验（阻止 `x64`/`arm64` 错配下载）；在匹配平台资产尚未发布时采用两阶段每日检查延迟提醒。
- **经典播放页背景缓存修复**：及时从 LRU 缓存驱逐失败的封面背景烘焙 Future，避免后续一直复用失败结果。
- **macOS `arm64`-only CI 与交叉编译加固**：`app.yml` 与 `release.yml` 全面对齐为 `arm64`-only 构建并断言主程序及全部内嵌框架架构；`release.yml` 默认使用 `macos-26` 并支持 `macos-26-intel` 交叉编译回退（含 `lekis-node` `--target aarch64-apple-darwin`、`strip -x` 与 ad-hoc `codesign` 校验），并加固 `lekis-desktop-lyrics/build.rs` 交叉编译环境检测。

## 下载产物

| 平台 | 文件 | 说明 |
| --- | --- | --- |
| Android（arm64） | `lekis-2.0.1-android-arm64.apk` | Android 8.0+ 手机 / 平板 / 折叠屏 / 车机（支持系统默认打开音频） |
| Windows x64 | `lekis-2.0.1-windows-x64-setup.exe` | 每用户安装器（内置音频文件关联注册、原子应用内更新、任务栏播控） |
| Windows x64 | `lekis-2.0.1-windows-x64.zip` | 便携版：解压即用（应用内亦支持一键注册默认音频播放器） |
| Linux x64 | `lekis-2.0.1-x86_64.AppImage` | 单文件自包含（glibc 2.35+），`chmod +x` 直接运行 |
| Linux x64 | `lekis-2.0.1-linux-amd64.deb` | Debian / Ubuntu / Linux Mint 原生安装包 |
| Linux x64 | `lekis-2.0.1-1.x86_64.rpm` | Fedora / openSUSE / RHEL 原生安装包 |
| Linux x64 | `lekis-2.0.1-linux-x64.tar.gz` | 通用绿色压缩包 |
| macOS（Apple Silicon · **Beta**） | `lekis-2.0.1-macos-arm64.dmg` | Beta 版：拖入 Applications（未签名首次请右键 → 打开） |
| `lekis-node`（无头 NAS 中枢） | `lekis-node-2.0.1-*` / `ghcr.io/aoxzh/lekis-node:2.0.1` | 可选 OpenSubsonic + HTTP 同步中枢（`amd64` / `arm64`） |

所有文件均附带可验证的 `SHA256SUMS.txt`。

---

## English Release Notes

**Lekis Music v2.0.1** is a focused patch release following v2.0.0, resolving edge cases in **Issue #31 (cross-source merge, slot disambiguation, duplicate SQL & upgrade rescan)**, **Issue #23 (Linux ALSA DAC startup restore, window close & tray guard)**, **Issues #32/#26 (VFS epoch fencing & DSD/APE transient I/O classification)**, **in-app updater `lekis-node`/ABI/two-stage guards**, and **macOS `arm64`-only CI hardening**.

### Library, Duplicate Detection & Cross-Source Merge Fixes (#31)

- **Filename Metadata & Permutation-Invariant Slot Identity**: Expanded `lekis_types::filename_meta` for CJK separators, bracketed prefixes, and `CD`/`Disc`/`Disk` parent hints while preserving pure numeric stems. Normalized canonical disc slots (`None`/`0`/`Some(1)` -> `slot:1:{track}`), added albumless same-directory slot disambiguation and multi-disc subfolder separation, keeping forward, reverse, shuffled, and 1-by-1 scan permutations invariant.
- **Duplicate SQL Fixes**: Updated `DUPLICATE_CTE` with slot-free `meta_key`, `NULL`-preserving `eff_disc_no` for unnumbered tracks, and window slot boundary breaks so Disc 1 and Disc 2 are never collapsed and adjacent Track 1 duplicates are preserved.
- **Cross-Source Auto-Merge Guards & Upgrade Rescan**: Added album/slot conflict and embedded digit-token guards in `unified` to block false cross-source collapses and transitive same-source bridging. Bumped shared index `FORMAT_VERSION` (`1 -> 2`) and expanded `zero_duration_paths` recall so rescanning after upgrade repairs legacy shared `track_id` rows and untagged path-numbered collisions.

### Linux DAC Restore, Window Close & Tray Fixes (#23)

- **ALSA `cpal` Matching, Card-Shift Protection & Offline-DAC Fallback**: Prefers exact `id()` match before named/prefix fallback, with strict `expected_name`-gated numeric `CARD=N` shifts so unplugging a USB DAC never hijacks onboard audio. When a saved DAC is offline at startup, playback safely falls back to the default device in Shared mode with Default EQ (avoiding applying the unplugged DAC's EQ or locking speakers exclusively), while bounded `[750ms, 2000ms]` startup re-probes restore the DAC when it comes online.
- **Linux Close Button & Headless Tray Guard**: Routed Linux close/quit explicitly through the native window channel before `cnativeapi` teardown, and checked `IsStatusNotifierHostRegistered` before hiding to tray so headless watchers (e.g. `xapp-sn-watcher`/`kded` without an active panel host) never trap the window in a zombie tray.

### VFS Epoch Fencing & DSD/APE Transient I/O Classification (#32, #26)

- **Monotonic VFS Epoch Fencing**: Added `(epoch, Option<Arc<dyn Vfs>>)` monotonic fencing to `CoreVfsProvider` and `Services::vfs`, re-read `get_source(id)` before starting local watchers, and reused singleflight VFS instances in sync flows.
- **DSD/APE Transient I/O Classification**: Wired `classify_io_error` into both DSD and APE decoders so transient I/O errors remain cleanly separated from corrupt tracks, strengthening #32 skip-storm protection.

### In-App Updater, Backdrop Cache & macOS `arm64` CI Hardening

- **Updater Guards**: Excluded `lekis-node` headless archives on every platform, added Linux/macOS ABI guards (rejecting `x64`/`arm64` mismatches), and added two-stage `assetName == null` deferral for daily update checks before platform assets publish.
- **Now Playing Backdrop LRU Fix**: Evicts rejected futures from the blur backdrop LRU cache instead of retaining failed entries.
- **macOS `arm64`-Only CI & Cross-Compile Hardening**: Aligned `app.yml` to `arm64`-only with main executable and embedded framework `lipo -archs` assertions; switched `release.yml` default to `macos-26` with `macos-26-intel` cross-compile fallback (including `lekis-node` `--target aarch64-apple-darwin`, `strip -x`, and ad-hoc `codesign` verification), and hardened `lekis-desktop-lyrics/build.rs` for cross-compilation.
