# 软件源分发

只走官方目录。不维护、也不在安装说明里提供自建 Homebrew Tap 或 Scoop bucket。

> 所有清单已对齐至 `2.1.3`。在向对应上游软件源提交更新 PR 前，请将清单中标注的发行包 SHA-256 占位值替换为 GitHub Release `v2.1.3` 产出的真实 `SHA256SUMS.txt` 校验和。

## Windows — WinGet

包标识：`aoxzh.LekisMusic`  
清单：[winget/](winget/)（Schema `1.28.0`，含 `PrivacyUrl: https://lekis.aoxzh.org/privacy.html`，对齐 `2.1.3`；`InstallerSha256` 需在正式发布后填入 `SHA256SUMS.txt` 对应值并用 `winget validate --manifest packaging/winget` 校验）

首次上架 PR：[microsoft/winget-pkgs#496948](https://github.com/microsoft/winget-pkgs/pull/496948)（`0.8.12`，已合并入库）

直接安装：

```powershell
winget install aoxzh.LekisMusic
```

后续版本更新（推荐使用最新官方 `wingetcreate` 工作流，自动下载校验 SHA-256 并按 1.28.0 Schema 开更新 PR；仓库另提供配置 `WINGET_TOKEN` 后自动触发的 `publish-winget` 发布任务）：

```powershell
wingetcreate update aoxzh.LekisMusic --version 2.1.3 --urls https://github.com/aoxzh/lekis-music/releases/download/v2.1.3/lekis-2.1.3-windows-x64-setup.exe --release-notes-url https://github.com/aoxzh/lekis-music/releases/tag/v2.1.3 --submit
```

安装器是 Inno Setup、当前用户安装，对应 `lekis-<version>-windows-x64-setup.exe`。发布者字段与安装包里的 `Lekis Music` 一致。

## Linux — AUR `lekis-bin`

清单：[aur/PKGBUILD](aur/PKGBUILD)、[aur/.SRCINFO](aur/.SRCINFO)（`2.1.3`）

这是 Arch 社区源上的二进制包，安装的是 GitHub Release 的 `lekis-<version>-linux-x64.tar.gz`，并带上桌面项（含 17 种音频格式的完整 `MimeType=` 关联与 `Icon=dev.lekis.lekis`）、AppStream 元数据和图标。仓库内附属文件（`.desktop`、`appdata.xml`、`mark.png`）的 SHA-256 已与当前树对齐；推送到 AUR 前请将 `lekis-2.1.3-linux-x64.tar.gz` 的 `SKIP` 替换为 `v2.1.3` 的 `SHA256SUMS.txt` 实际校验和并重新生成 `.SRCINFO`。运行依赖按二进制的 `DT_NEEDED` 写：GTK3、WebKitGTK 4.1、libsoup3、ALSA、fontconfig、X11，托盘图标另依赖 `libayatana-appindicator`。

包名 `lekis-bin` 目前没被占用，但本机没有登录 AUR 的 SSH 密钥，所以还没推上去。账号就绪后：

```bash
git clone ssh://aur@aur.archlinux.org/lekis-bin.git
cp packaging/aur/PKGBUILD packaging/aur/.SRCINFO lekis-bin/
cd lekis-bin
git add PKGBUILD .SRCINFO
git commit -m "lekis-bin: update to 2.1.3"
git push -u origin master
```

上架后：`yay -S lekis-bin` 或 `paru -S lekis-bin`。

## 先不发布

这些清单还在仓库里，已同步至 `2.1.3` 作为以后进官方源的草稿，不是现在的安装方式。

- Homebrew 官方 cask：仓库所有者自交的门槛是 225 star，或 90 fork，或 90 watcher，而且仓库未满 30 天。见 [homebrew/Casks/lekis.rb](homebrew/Casks/lekis.rb)。
- Scoop 官方 extras：大约要 100 star，并且是稳定版。见 [scoop/lekis.json](scoop/lekis.json)。
- Flathub：现有清单是预编译包解压，开源应用要改成沙箱内源码构建后才能交。见 [flathub/dev.lekis.lekis.yml](flathub/dev.lekis.lekis.yml)。
