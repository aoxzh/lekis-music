# Lekis Music 0.9.2 (2026-12-07)

月兔音乐（Lekis Music）0.9.2 重点修复 **多设备空间声场（Beta）** 在局域网播放时出现的卡顿断续、起播/跳转丢包与暂停恢复后失步问题，并在界面明确标示 Beta 测试状态。有问题欢迎[提 issue](https://github.com/aoxzh/lekis-music/issues)。

## 中文更新说明

### 修复与改进

- **彻底修复局域网多设备同步卡顿（"一卡一卡"）**：
  - 在音频输出环形缓冲满帧回调中无锁记录声卡播放原点 `playout_origin_us`，消除 Android AAudio `deep-buffer-playback`（40–80 ms 大块回调）带来的时间轴锯齿，不再在播放中途反复误插静音或丢弃音频帧；
  - 区分起播首次锁相与稳态跟踪：修正 PI 微速控制器增益并引入 ±1.5 ms 死区与 120 ms 持续 8 帧防抖阈值，从设备缓冲扩至 1.2 s / 128 帧，实测局域网双机双向连续播放 0 丢包、0 硬追赶、误差收敛在 ±1–5 ms。
- **修复暂停/恢复与跳转（Seek）后失步**：修复从设备收到 `FLAG_FLUSH` 时握手超时过短、遗漏重置样本计数以及空闲分支漏处理 `flush` 的问题；主机空间模式缓冲扩至 450 ms 并加入 240 ms 起播引导静音，避免起播首帧过期。
- **抗 Wi-Fi 抖动推流与时钟同步**：分包改为 20 ms（50 包/秒）+ 128 包发送队列、未建连不提前灌旧包；周期时钟同步升级为 5 次探测并过滤高于局域网基线 20 ms 的 Android Wi-Fi 省电 RTT 尖峰，单步平滑限幅。
- **多设备空间声场标为 Beta**：在设备选择器入口与空间声场配置面板加入 `Beta` 徽标与微调提示。

## 下载

| 平台 | 文件 | 说明 |
| --- | --- | --- |
| Android（arm64） | `lekis-0.9.2-android-arm64.apk` | 64 位 ARM 手机 / 平板 / 折叠屏 |
| Windows x64 | `lekis-0.9.2-windows-x64-setup.exe` | 每用户安装器，支持在线更新 |
| Windows x64 | `lekis-0.9.2-windows-x64.zip` | 免安装：解压后运行 `lekis.exe` |
| macOS（Apple Silicon） | `lekis-0.9.2-macos-arm64.dmg` | 打开后拖入 Applications |
| macOS（Apple Silicon） | `lekis-0.9.2-macos-arm64.zip` | 应用内更新载荷，也可手动解压 |
| Linux x64 | `lekis-0.9.2-x86_64.AppImage` | 单文件自包含（glibc 2.35+），`chmod +x` 直接运行 |
| Linux x64 | `lekis-0.9.2-linux-x64.tar.gz` | 解压后运行目录里的 `lekis` |

`SHA256SUMS.txt` 包含所有文件的 SHA-256 校验和。

---

## English Release Notes

### Fixes & Improvements

- **Fixed Stuttering / Choppy LAN Spatial Audio Playback**:
  - Added a lock-free `playout_origin_us` clock anchor inside the audio ring-buffer callback, eliminating the 40–80 ms sawtooth jitter on Android AAudio `deep-buffer-playback` that previously triggered repeated silence insertions and frame drops;
  - Separated initial timeline acquisition from steady-state tracking with recalibrated PI drift gains (±1.5 ms deadband, 120 ms sustained 8-frame resync guard) and expanded sink buffers to 1.2 s / 128 frames — verified over real Wi-Fi LAN with 0 drops, 0 catchups, and ±1–5 ms steady-state drift.
- **Fixed Pause / Resume & Seek Desync**: Fixed missing sample-counter reset on flush, increased flush handshake timeout to 250 ms, handled `flush` on idle receive wakeups, and added a 450 ms host spatial buffer with 240 ms lead-in preroll.
- **Wi-Fi Jitter-Resilient Streaming & Clock Sync**: Switched to 20 ms packets with a 128-packet send queue, skipped enqueuing stale packets before TCP connection completes, and filtered Android Wi-Fi power-save RTT spikes during periodic clock sync.
- **Marked Multi-Device Spatial Audio as Beta**: Added `Beta` badges and tuning guidance in the device picker and spatial configuration sheet.

**Downloads:** Android arm64 APK; Windows x64 installer or portable ZIP; macOS arm64 DMG or ZIP; Linux x86_64 AppImage or tar.gz. Checksums are in `SHA256SUMS.txt`.
