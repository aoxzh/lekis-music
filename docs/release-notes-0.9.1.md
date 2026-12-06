# Lekis Music 0.9.1 (2026-12-06)

月兔音乐（Lekis Music）0.9.1 重点修复 **多设备空间声场编组** 在 Tailscale / VPN / 多网卡环境下从设备无法回连音频流、以及两端可各自独立播放的问题。有问题欢迎[提 issue](https://github.com/aoxzh/lekis-music/issues)。

## 中文更新说明

### 修复与改进

- **主控直推 PCM 音频流（`PUT /spatial-in/<token>`）**：主控端直接沿着已连通的控制通道目标地址向从设备推送实时声道流，不再依赖从设备按主机本机 IP 反向建连，彻底修复主机开启 Tailscale / Clash TUN / 多网卡或防火墙时从设备收不到音频并静默退出声场的问题。
- **主从播放权锁定**：设备作为从设备加入空间声场后自动暂停并锁定独立本地播放，明确由主控设备统一驱动播放/暂停/切歌/跳转，杜绝两端各自不同步播放。
- **全端空间声场状态条**：从设备迷你播放器自动替换为「声场跟随胶囊」，实时展示主控端当前播放曲目、本机声道角色与一键「退出声场」；桌面端播放条上方同步展示主控/成员声场状态条。
- **同步对齐缓冲优化**：从设备同步输出缓冲扩至 500 ms，起播对齐更平稳。

## 下载

| 平台 | 文件 | 说明 |
| --- | --- | --- |
| Android（arm64） | `lekis-0.9.1-android-arm64.apk` | 64 位 ARM 手机 / 平板 / 折叠屏 |
| Windows x64 | `lekis-0.9.1-windows-x64-setup.exe` | 每用户安装器，支持在线更新 |
| Windows x64 | `lekis-0.9.1-windows-x64.zip` | 免安装：解压后运行 `lekis.exe` |
| macOS（Apple Silicon） | `lekis-0.9.1-macos-arm64.dmg` | 打开后拖入 Applications |
| macOS（Apple Silicon） | `lekis-0.9.1-macos-arm64.zip` | 应用内更新载荷，也可手动解压 |
| Linux x64 | `lekis-0.9.1-x86_64.AppImage` | 单文件自包含（glibc 2.35+），`chmod +x` 直接运行 |
| Linux x64 | `lekis-0.9.1-linux-x64.tar.gz` | 解压后运行目录里的 `lekis` |

`SHA256SUMS.txt` 包含所有文件的 SHA-256 校验和。

---

## English Release Notes

### Fixes & Improvements

- **Host-Push Spatial PCM Transport (`PUT /spatial-in/<token>`)**: The host now pushes the real-time per-channel PCM stream directly to each member's verified reachable address instead of requiring members to dial back to the host's local IP — fixing silent disconnects caused by Tailscale, VPN/TUN adapters, multi-NIC routing, or inbound firewalls.
- **Master/Slave Playback Lock**: Member devices now pause and lock local independent playback while participating in a spatial soundfield so the host strictly controls synchronized playback across all speakers.
- **Spatial Member Mini Player & Desktop Strip**: Member devices replace the local mini player with a Spatial Member capsule showing the host's currently playing track, assigned channel role, and a one-tap Leave button; desktop adds a top soundfield status strip for both host and member modes.
- **Smoother Startup Alignment**: Increased the synchronized sink ring buffer to 500 ms for jitter-free startup alignment.

**Downloads:** Android arm64 APK; Windows x64 installer or portable ZIP; macOS arm64 DMG or ZIP; Linux x86_64 AppImage or tar.gz. Checksums are in `SHA256SUMS.txt`.
