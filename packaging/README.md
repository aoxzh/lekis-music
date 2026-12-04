# 软件源分发

只走官方目录。不维护、也不在安装说明里提供自建 Homebrew Tap 或 Scoop bucket。

## Windows — WinGet

包标识：`aoxzh.LekisMusic`  
清单：[winget/](winget/)（0.8.12，已用 `winget validate --manifest` 通过）

提交：[microsoft/winget-pkgs#496948](https://github.com/microsoft/winget-pkgs/pull/496948)

合并之后：

```powershell
winget install aoxzh.LekisMusic
```

安装器是 Inno Setup、当前用户安装，对应 `lekis-<version>-windows-x64-setup.exe`。发布者字段与安装包里的 `Lekis Music` 一致。

## Linux — AUR `lekis-bin`

清单：[aur/PKGBUILD](aur/PKGBUILD)、[aur/.SRCINFO](aur/.SRCINFO)

这是 Arch 社区源上的二进制包，安装的是 GitHub Release 的 `lekis-<version>-linux-x64.tar.gz`，并带上桌面项、AppStream 元数据和图标。校验和已对过 v0.8.12 的 `SHA256SUMS.txt` 和标签上的附属文件。运行依赖按二进制的 `DT_NEEDED` 写：GTK3、WebKitGTK 4.1、libsoup3、ALSA、fontconfig、X11，托盘图标另依赖 `libayatana-appindicator`。

包名 `lekis-bin` 目前没被占用，但本机没有登录 AUR 的 SSH 密钥，所以还没推上去。账号就绪后：

```bash
git clone ssh://aur@aur.archlinux.org/lekis-bin.git
cp packaging/aur/PKGBUILD packaging/aur/.SRCINFO lekis-bin/
cd lekis-bin
git add PKGBUILD .SRCINFO
git commit -m "lekis-bin: add version 0.8.12"
git push -u origin master
```

上架后：`yay -S lekis-bin` 或 `paru -S lekis-bin`。

## 先不发布

这些清单还在仓库里，只作为以后进官方源的草稿，不是现在的安装方式。

- Homebrew 官方 cask：仓库所有者自交的门槛是 225 star，或 90 fork，或 90 watcher，而且仓库未满 30 天。见 [homebrew/Casks/lekis.rb](homebrew/Casks/lekis.rb)。
- Scoop 官方 extras：大约要 100 star，并且是稳定版。见 [scoop/lekis.json](scoop/lekis.json)。
- Flathub：现有清单是预编译包解压，开源应用要改成沙箱内源码构建后才能交。见 [flathub/dev.lekis.lekis.yml](flathub/dev.lekis.lekis.yml)。
