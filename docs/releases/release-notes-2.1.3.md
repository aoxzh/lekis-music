# Lekis Music v2.1.3 (2027-01-03)

**月兔音乐（Lekis Music）v2.1.3** 聚焦修复社区反馈 **Issue #40（WebDAV / NAS 流式播放 APE+CUE 专辑偶发未播完直接跳到下一首）**，从 WebDAV HTTP 连接池、VFS 分块预取、APE/TTA 帧级解码到播放会话/引擎四层全链路收敛了播放中途瞬态断链的容错与原地恢复能力；同时修复了近期审查发现的同目录侧车首写竞态、音量包络慢帧抖动与发版标签排序问题。

---

## 中文更新说明

### APE+CUE 与 WebDAV / VFS 播放稳定性修复（#40）

- **WebDAV 连接池与分块读取容错加固**：
  - 为 `WebDavVfs` 启用 `pool_idle_timeout(20s)` 与 `tcp_keepalive(15s)`，降低复用服务器端已关闭空闲 Keep-Alive 连接的概率。
  - 修复 `reqwest` 在 `206 Partial Content` 响应体中途断链时将错误标记为 `is_decode()` 导致被误归类为 `ErrorCode::Decode` 的问题，统一归类为 `ErrorCode::Network`；为幂等读请求增加过期连接瞬时重试，并为 `read_range` 增加对 206 空体/截断、5xx 与断链的有界指数退避重试（404/401 及跨源重定向拒绝不重试）。
- **VFS 分块缓存与预取容错**：
  - `VfsMediaSource` 后台预取遇到瞬态失败或空块时不再直接报错，自动回落前台重试；`fetch_chunk` 在单次 `io_timeout` 总预算内支持协作可取消的指数退避重试，并在已知文件长度且未达 EOF 收到空块时按瞬态网络截断处理，杜绝伪造 EOF。
- **APE / TTA 重试安全与播放中途原地恢复**：
  - `ApeAudioDecoder` 与 `TtaAudioDecoder` 改为仅在帧解码成功后推进 `next_frame`，确保重试不丢帧、不跳帧。
  - `decode_shared` / `decode_native` 遇到播放中途瞬态网络/I/O 错误时不再静默当作本曲结束并拼接/跳至下一首，而是先在解码线程内可打断退避重试；若持续断网耗尽重试，则携带出错曲目 ID 交回播放引擎，在当前位置原地重连恢复（或暂停于当前曲目并提示错误）。

### 近期回归加固

- **同目录 `.lekis-meta.json` 并发首写修复**：将 `update_dir_meta` 的文件存在性探测移入 `DirMetaLocks` 锁内，避免同目录两首曲目首次并发写入时相互覆盖。
- **音量包络慢帧多步推进修复**：`SpectrumVisualizer` 音量包络在慢帧触发多步推进时不再于第一步提前清零 `_pendingEnvelopeMax`，消除虚假跌零毛刺。
- **发版工作流标签排序修正**：`release.yml` 统一使用 `git -c versionsort.suffix=-`，并令 `publish-winget` 仅比对正式 SemVer 标签。

## 下载产物

| 平台 | 文件 | 说明 |
| --- | --- | --- |
| Android（arm64） | `lekis-2.1.3-android-arm64.apk` | Android 8.0+ 手机 / 平板 / 折叠屏 / 国砖 / 车机（支持系统默认打开音频） |
| Windows x64 | `lekis-2.1.3-windows-x64-setup.exe` | 每用户安装器（亦支持 `winget install aoxzh.LekisMusic`） |
| Windows x64 | `lekis-2.1.3-windows-x64.zip` | 便携版：解压即用（应用内亦支持一键注册默认音频播放器） |
| Linux x64 | `lekis-2.1.3-x86_64.AppImage` | 单文件自包含（glibc 2.35+），`chmod +x` 直接运行 |
| Linux x64 | `lekis-2.1.3-linux-amd64.deb` | Debian / Ubuntu / Linux Mint 原生安装包 |
| Linux x64 | `lekis-2.1.3-1.x86_64.rpm` | Fedora / openSUSE / RHEL 原生安装包 |
| Linux x64 | `lekis-2.1.3-linux-x64.tar.gz` | 通用绿色压缩包 |
| macOS（Apple Silicon · **Beta**） | `lekis-2.1.3-macos-arm64.dmg` | Beta 版：拖入 Applications（未签名首次请右键 → 打开） |
| `lekis-node`（无头 NAS 中枢） | `lekis-node-2.1.3-*` / `ghcr.io/aoxzh/lekis-node:2.1.3` | 可选 OpenSubsonic + HTTP 同步中枢（`amd64` / `arm64`） |

所有文件均附带可验证的 `SHA256SUMS.txt`。

---

## English Release Notes

**Lekis Music v2.1.3** resolves **Issue #40 (intermittent premature track jumps when streaming APE+CUE albums over read-only WebDAV/NAS)** with end-to-end transient fault resilience across WebDAV HTTP pooling, VFS chunk prefetching, APE/TTA frame decoding, and playback session recovery, plus fixes for three regressions caught during recent code audits.

### APE+CUE & WebDAV / VFS Playback Resilience (#40)

- **Hardened WebDAV Transport & Pooling**:
  - Configured `WebDavVfs` with `pool_idle_timeout(20s)` and `tcp_keepalive(15s)` to prevent reusing stale server-closed keep-alive sockets.
  - Fixed `reqwest` mid-body TCP disconnects (`is_decode()` on truncated HTTP 206 bodies) being misclassified as `ErrorCode::Decode`; unified them under `ErrorCode::Network`, added immediate fresh-connection retry for idempotent reads, and added bounded exponential-backoff retries in `read_range` for truncated/empty 206 responses, 5xx glitches, and socket resets (definite 404/401 and cross-origin redirect rejections never retry).
- **Resilient VFS Chunk Cache & Prefetch**:
  - `VfsMediaSource` falls back to foreground retries when a background prefetch hits a transient error or empty body, retries transient chunk errors and pre-EOF empty reads with cooperative cancellation inside the `io_timeout` budget, and never fakes clean EOF before known file length.
- **Retry-Safe APE / TTA Decoding & In-Place Engine Recovery**:
  - `ApeAudioDecoder` and `TtaAudioDecoder` now advance `next_frame` only after a frame decodes successfully so retries never skip a frame.
  - `decode_shared` / `decode_native` no longer treat mid-track transient network/I/O errors as `at_end` to silently splice or jump to the next track; they perform interruptible in-worker retries first, and if an outage persists, report the failing `TrackId` back to `PlaybackEngine` so the same track reopens at its last position (or pauses cleanly on that track).

### Recent Audit Hardening

- **Concurrent First-Write Sidecar Lock Fix**: Moved `.lekis-meta.json` existence checks inside `DirMetaLocks` in `update_dir_meta` so two concurrent tracks writing a directory's first metadata sidecar no longer overwrite each other.
- **Volume Envelope Multi-Step Stability**: Preserved the sampled level across multi-step slow frames in `SpectrumVisualizer` before clearing `_pendingEnvelopeMax`, eliminating spurious zero dips.
- **Release Tag Sorting**: Updated `release.yml` superseded-tag checks to use `git -c versionsort.suffix=-` and restricted `publish-winget` comparison to stable SemVer tags.
