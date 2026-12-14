# Lekis Music v1.3.1 (2026-12-14)

**月兔音乐（Lekis Music）v1.3.1 维护更新发布！** 本版本重点加固 Windows 桌面端的**在线自更新可靠性**与**单实例运行体验**，彻底消除更新过程中因文件映射/多开进程占用导致的半覆盖启动报错问题。

> **升级提示（Windows 旧版用户）**：如果您在从 `v1.2.x` 在线更新到 `v1.3.0` 时遇到 `Content hash on Dart side ... is different from Rust side` 报错，请先彻底退出系统托盘中的月兔音乐，然后直接下载运行下方的 `lekis-1.3.1-windows-x64-setup.exe` 覆盖安装即可恢复（本地曲库与配置完全保留）。升级到 `v1.3.1` 后，后续所有在线更新都将使用新的原子替换与自动回滚机制。

---

## 中文更新说明

### Windows 在线自更新加固（原子替换 + 失败回滚）

- **自动清理同目录残留进程**：自更新辅助脚本在主进程退出后，会检测并终止同一安装目录下残留的其他 `lekis.exe` 实例（例如隐藏在系统托盘中的第二个窗口），防止 `lekis_bridge.dll` / `icudtl.dat` 被长期占用。
- **两阶段原子替换与自动回滚**：将原先的就地 `Copy-Item` 覆盖升级为「先将旧文件移入同卷备份目录 → 再写入新文件」：
  - 即使 Windows 仍残留只读内存映射视图，NTFS 移走旧文件也能避免 `ERROR_USER_MAPPED_FILE` 导致复制卡死；
  - 若任意文件仍被独占锁定，脚本会自动完整回滚至旧版，杜绝只更新了 `data\app.so` 却残留旧版 `lekis_bridge.dll` 的混合损坏状态。
- **精准日志诊断**：`%LOCALAPPDATA%\Lekis\update.log` 在失败时会记录具体的相对文件路径。

### Windows 单实例互斥锁与窗口唤醒

- **单实例保护**：Windows 原生 runner 新增每用户会话单实例互斥锁；重复打开应用时自动唤醒已有窗口（包括已隐藏到托盘或最小化的窗口）并前置聚焦，不再同时运行多个实例。
- **任务栏 Jump List 直通**：右键任务栏图标触发的「播放 / 暂停」「下一首」「正在播放舞台」直接转发给正在运行的实例处理。
- **安装器联动检测**：Windows 安装器（Inno Setup）同步配置 `AppMutex`，覆盖安装或卸载时可准确识别托盘运行中的实例。

## 下载产物

| 平台 | 文件 | 说明 |
| --- | --- | --- |
| Android（arm64） | `lekis-1.3.1-android-arm64.apk` | Android 8.0+ 手机 / 平板 / 折叠屏 / 车机（含 Android Auto 与车载大屏模式） |
| Windows x64 | `lekis-1.3.1-windows-x64-setup.exe` | 每用户安装器，支持原子应用内更新、单实例唤醒与任务栏播控 |
| Windows x64 | `lekis-1.3.1-windows-x64.zip` | 便携版：解压即用 |
| Linux x64 | `lekis-1.3.1-x86_64.AppImage` | 单文件自包含（glibc 2.35+），`chmod +x` 直接运行 |
| Linux x64 | `lekis-1.3.1-linux-amd64.deb` | Debian / Ubuntu 原生安装包 |
| Linux x64 | `lekis-1.3.1-1.x86_64.rpm` | Fedora / openSUSE / RHEL 原生安装包 |
| Linux x64 | `lekis-1.3.1-linux-x64.tar.gz` | 通用绿色压缩包 |
| macOS（Apple Silicon · **Beta**） | `lekis-1.3.1-macos-arm64.dmg` | Beta 版：拖入 Applications（未签名首次请右键 → 打开） |
| `lekis-node`（无头 NAS 中枢） | `lekis-node-1.3.1-*` / `ghcr.io/aoxzh/lekis-node:1.3.1` | 可选 OpenSubsonic + HTTP 同步中枢（`amd64` / `arm64`） |

所有文件均附带可验证的 `SHA256SUMS.txt`。

---

## English Release Notes

**Lekis Music v1.3.1** is a maintenance release focused on **Windows self-updater reliability** and **single-instance window handling**.

### Fixes & Improvements

- **Atomic Two-Phase Windows Self-Updater with Rollback**:
  - Automatically terminates any sibling `lekis.exe` processes running from the same install folder (e.g. a tray-minimized duplicate) before replacing files.
  - Moves existing target files into a same-volume backup folder before copying new files into fresh paths — avoiding `ERROR_USER_MAPPED_FILE` on lingering memory-mapped sections (`icudtl.dat` / DLLs) and rolling back cleanly on any exclusive lock so `data\app.so` and `lekis_bridge.dll` can never end up mismatched.
  - Logs the exact failing relative file path in `update.log`.
- **Windows Single-Instance Lock & Wake-Up**:
  - Added a per-session named mutex in the native Windows runner; secondary launches now restore and focus the existing window (even when hidden to the system tray) and forward Windows Taskbar Jump List actions (`Play / Pause`, `Next Track`, `Now Playing Stage`) directly to the running instance.
  - Configured `AppMutex` in the Inno Setup installer so upgrades and uninstalls reliably detect tray-minimized instances.
