# 软件源与商店分发指南（Windows / macOS / Linux）

本目录保存月兔音乐（Lekis Music）在各大软件源 / 应用目录的打包清单与发布指南。以下渠道**全部免费（\$0）**。

## 1. Windows — Scoop & WinGet

### Scoop（`aoxzh/scoop-bucket`，零门槛、立即生效）
文件：[scoop/lekis.json](scoop/lekis.json)

```powershell
scoop bucket add aoxzh https://github.com/aoxzh/scoop-bucket
scoop install aoxzh/lekis
```

清单内置 `checkver` 与 `autoupdate`，可直接根据 GitHub Releases 的 `SHA256SUMS.txt` 自动检测并更新版本。

### WinGet（`microsoft/winget-pkgs`）
文件：[winget/](winget/)（`aoxzh.LekisMusic` 四件套清单）

提交到微软官方 WinGet 仓库后，Windows 10/11 用户无需任何第三方包管理器即可运行 `winget install aoxzh.LekisMusic`：
```powershell
# 用官方 wingetcreate 工具一键提交 PR 到 microsoft/winget-pkgs：
wingetcreate submit packaging/winget
```

## 2. macOS — Homebrew（Apple Silicon）

文件：[homebrew/Casks/lekis.rb](homebrew/Casks/lekis.rb)

### 方案 A：自建 Homebrew Tap（`aoxzh/homebrew-tap`，零门槛、免费、无需 Apple 公证）
```bash
brew install --cask aoxzh/tap/lekis
```

### 方案 B：提交到官方 `homebrew/homebrew-cask` 主源（同样免费）
- 进入官方主源后用户可直接 `brew install --cask lekis`（无需 `brew tap`）。
- 官方主源有知名度要求（GitHub 满足以下其一：75+ stars / 30+ forks / 30+ watchers）且近期对 macOS 应用签名公证要求较严（Apple Developer Program 签名公证需 \$99/年）；在满足条件前建议先用方案 A 的自建 Tap。

## 3. Linux — AppImageHub / AUR / Flathub

### AppImageHub（Linux 通用 AppImage 目录）
- 目录仓库：`https://github.com/AppImage/appimage.github.io`（自动发现 PR #13010）
- 每次 GitHub Release 发布 `lekis-<version>-x86_64.AppImage` 后，AppImageHub 会自动跟踪最新 Release；在 PR 下评论 `/retest` 即可重新触发校验。

### AUR — `lekis-bin`（Arch / Manjaro / EndeavourOS / Hyprland）
文件：[aur/PKGBUILD](aur/PKGBUILD)

1. 在 https://aur.archlinux.org 注册免费账号并上传 SSH 公钥。
2. 克隆空包仓库并推送：
   ```bash
   git clone ssh://aur@aur.archlinux.org/lekis-bin.git
   cp packaging/aur/PKGBUILD lekis-bin/
   cd lekis-bin
   makepkg --printsrcinfo > .SRCINFO
   git add PKGBUILD .SRCINFO
   git commit -m "Initial upload: lekis-bin 0.8.12"
   git push
   ```
3. 上架后，Arch 系用户可直接安装：
   ```bash
   yay -S lekis-bin
   # 或
   paru -S lekis-bin
   ```

### Flathub — `dev.lekis.lekis`（GNOME Software / KDE Discover 等主流 Linux 软件商店）
文件：[flathub/dev.lekis.lekis.yml](flathub/dev.lekis.lekis.yml)

1. 在 `dev.lekis.lekis.appdata.xml` 中补充指向 `docs/screenshots/` 稳定 tag 的 `<screenshots>` 节点。
2. 在 Linux 上验证构建：
   ```bash
   flatpak-builder --force-clean --user --install build-dir packaging/flathub/dev.lekis.lekis.yml
   flatpak run dev.lekis.lekis
   ```
3. Fork `https://github.com/flathub/flathub`，切出 `new-pr` 分支并按 [Flathub Submission Guide](https://docs.flathub.org/docs/for-app-authors/submission) 提交审核 PR。审核通过后内置的 `x-checker-data` 会由 Flathub 机器人自动跟踪新版本。
