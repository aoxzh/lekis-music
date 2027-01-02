<div align="center">

<img src="app/assets/brand/mark.png" alt="Lekis Music Logo" width="108" height="108" />

# Lekis Music

**Open-Source, Cross-Platform Local & NAS Hi-Fi Music Player — Zero Server Required**

[![Release](https://img.shields.io/badge/Release-v2.1.2-6E5BF0.svg)](https://github.com/aoxzh/lekis-music/releases/latest)
[![License: MPL-2.0](https://img.shields.io/badge/License-MPL--2.0-3B82F6.svg)](LICENSE)
[![Core: Rust](https://img.shields.io/badge/Core-Rust-F97316.svg)](core/)
[![UI: Flutter](https://img.shields.io/badge/UI-Flutter-02569B.svg)](app/)
[![Platforms](https://img.shields.io/badge/Platforms-Windows%20%7C%20Android%20%26%20Car%20%7C%20Linux%20%7C%20macOS%20Beta-10B981.svg)](#installation)

**English** · **[简体中文](README.zh-CN.md)** · **[🌐 Website](https://lekis.aoxzh.org)** · **[Releases](https://github.com/aoxzh/lekis-music/releases)** · **[Changelog](CHANGELOG.md)** · **[Contributors](#contributors)** · **[Plugin SDK](plugin-sdk/)**

</div>

> **Lekis Music** (*月兔音乐*) is a privacy-first, open-source music player powered by a **Rust audio & library core** and a **Flutter UI**. Stream lossless audio directly from local folders or your NAS (**SMB / WebDAV / NFS / SFTP**) with **zero server setup** — including **on-demand remote folder browsing & instant streaming**, **VLC-style proactive local music auto-scan**, and **cross-platform Default Audio Player (17 formats)** — or connect **Navidrome / OpenSubsonic, Jellyfin, Emby, and Plex** with two-way sync. Built for **100,000+ track libraries** (~0.3 s cold start), **sample-accurate gapless playback**, **bit-perfect output**, and **zero telemetry**. Looking for video & home theater? Check out our sister project **[Fira Player](https://github.com/aoxzh/fira-player)** (*焰狮影院*) — a zero-server 4K HDR / Dolby Vision NAS media player & poster wall built with Rust & Flutter.

---

## Key Highlights

<table>
<tr>
<td width="50%" valign="top">

### Zero-Server NAS, Hierarchical Folder Tree & VLC-Style Auto-Scan
Stream directly from **Local folders, SMB, WebDAV, NFSv3, SFTP, and DLNA/UPnP MediaServers** with **on-demand remote file browsing & instant streaming** (no mandatory full-drive scan), an **always-visible hierarchical folder tree & recursive subtree queueing**, **natural numeric sorting** (+ Release Year / File Modified), **VLC-style proactive local music auto-scan** on startup, **cross-platform Default Audio Player & Open-With** for **17 audio formats** (`.mp3`, `.flac`, `.m4a`, `.wav`, `.ogg`, `.opus`, `.dsf`, etc.), desktop **drag-and-drop**, LAN auto-discovery, Home Wi-Fi failover, and **`.lekis/index` shared scan indexes**.

</td>
<td width="50%" valign="top">

### Media Servers, Cellular Quality, External Imports & Sync
First-class client for **OpenSubsonic (Navidrome, Gonic), Jellyfin, Emby, and Plex (4-digit PIN web login & server discovery)** with two-way sync, configurable **Cellular Streaming Quality** (Direct Play Original / 320 / 192 / 128 kbps) + metered/low-battery cache saver, **iTunes XML / Spotify JSON & CSV** playlist matching import, full **HLC multi-device sync** (NAS folder or **`lekis-node`** HTTP hub), and **full library JSON backup/restore**.

</td>
</tr>
<tr>
<td width="50%" valign="top">

### Audiophile Rust Audio Engine, Sing DSP & Signal Path
Native decoding (**FLAC, ALAC, WAV, AIFF, Opus, Ogg, MP3, AAC / HE-AAC, APE, TTA, DSD/DoP, CUE**), sample-accurate **gapless** with **unplayable-track auto-skip**, **Windows WASAPI Exclusive**, **Linux ALSA direct**, **macOS CoreAudio (Beta)**, **Android USB DAC bit-perfect output** (Android 14+ HAL + pure-Rust `usbfs` UAC1/UAC2), **Audio Signal Path & Song Credits Inspector**, **real-time Vocal Attenuation (Sing)**, background **EBU R128 loudness scan** + ReplayGain Auto anti-clipping, pure-Rust **WSOLA** speed (0.5×–3.0×), and 10-band GEQ / PEQ with **9 Sound-Style & 10 Headphone AutoEQ presets**.

</td>
<td width="50%" valign="top">

### Desktop Craft: Resizable Panes, Linux Chrome & Scroll-to-Seek Lyrics
**Resizable split panes** (sidebar, folder tree, right queue/lyrics panel) & **automatic last-view restoration**, integrated **Linux CSD window chrome & uniform CJK typography**, album-tinted **Desktop Mini Player**, **`Ctrl+K` / `⌘+K` Quick Command Palette**, **Lyrics Scroll-to-Seek & instant `±0.5s` offset toggle**, **Visual Genre Cards**, **Recently Added Songs & batch favorite/download**, **Play History cleanup**, zero-key **artwork & word-by-word karaoke lyrics** (**Windows Direct2D / Linux GTK3 / macOS floating lyrics** & **`F11` Fullscreen Stage**), opt-in **AI lyrics translation**, and **4-language UI** (EN / 简 / 繁 / 日本語).

</td>
</tr>
<tr>
<td width="50%" valign="top">

### Braun CD Player, Autoplay, Lyrics Cards & Car Mode
Four crafted Now Playing styles — **Braun-inspired Portable CD Player (M-701)** (default) with 3D acrylic lid & Warm Oak / Dark Walnut finishes, **Moonrise Walkman Dual-VU Deck**, **retro smoked-polycarbonate Cassette**, and **Modern Cover** — plus **Autoplay Infinite Radio (`∞`)**, **Queue Play History**, **Shareable Lyrics Poster Cards**, anti-glare **Car Head-Unit Mode** (Xiaomi HyperOS Car, BYD DiLink, AAOS), **Android Auto**, **Lekis Connect** LAN remote control, Chromecast/DLNA casting, and built-in **Local DLNA MediaRenderer Receiver**.

</td>
<td width="50%" valign="top">

### 100% Local, Built-In Internet Archive & Community Plugins
Licensed under **MPL-2.0**. No accounts, no ads, no telemetry, no Google Play Services. Ships with the official **Internet Archive Open Audio** plugin (public domain, CC audio, Live Music Archive & LibriVox) alongside **Kazumi-style Declarative JSON Rules (Plugin API 1.3)**, **JS**, and **sandboxed `wasmi` WASM plugins** with domain allowlists and Ed25519 signature verification (zero copyrighted third-party rules bundled).

</td>
</tr>
</table>

---

## Screenshots & Showcase

<p align="center">
  <a href="https://lekis.aoxzh.org/assets/video/lekis-60s-16x9.mp4">
    <img src="website/assets/video/lekis-60s-16x9-poster.webp" alt="Lekis Music 60-second official showcase" width="100%" />
  </a>
</p>

<table>
<tr>
<td width="50%" align="center">
<img src="docs/screenshots/hero-showcase.png" alt="Desktop Library & Multi-Device Showcase" width="100%" />
<br /><sub><strong>Desktop Library &amp; Multi-Device Overview</strong></sub>
</td>
<td width="50%" align="center">
<img src="docs/screenshots/desktop-now-playing-walkman.png" alt="Anodized Brushed-Aluminum Walkman Hi-Fi Deck" width="100%" />
<br /><sub><strong>Anodized Brushed-Aluminum Hi-Fi Walkman Deck (Dual Analog VU)</strong></sub>
</td>
</tr>
<tr>
<td width="50%" align="center">
<img src="docs/screenshots/desktop-now-playing-lyrics.png" alt="Desktop Dual-Column Synced Lyrics" width="100%" />
<br /><sub><strong>Dual-Column Synced &amp; Translated Lyrics</strong></sub>
</td>
<td width="50%" align="center">
<img src="docs/screenshots/car-mode-showcase.png" alt="Android Car Head-Unit Mode" width="100%" />
<br /><sub><strong>Android Car Head-Unit Mode (Xiaomi / BYD / AAOS)</strong></sub>
</td>
</tr>
</table>

---

<a id="installation"></a>
<a id="platforms"></a>

## Installation (v2.1.2)

All release artifacts are built automatically by GitHub Actions with verifiable `SHA256SUMS.txt`.

| Platform | Status | Download / Package Manager |
|---|---|---|
| **Windows** (10/11 x64) | **v2.1.2 Stable** | [Installer EXE / Portable ZIP](https://github.com/aoxzh/lekis-music/releases/latest) · **WinGet** (`aoxzh.LekisMusic`) |
| **Android** (8.0+, arm64 · Phone / Tablet / Car) | **v2.1.2 Stable** | [Signed APK](https://github.com/aoxzh/lekis-music/releases/latest) (Android Auto, Car Mode & Default Audio Open-With; no Google Play Services) |
| **Linux** (x86_64) | **v2.1.2 Stable** | [`x86_64.AppImage`](https://github.com/aoxzh/lekis-music/releases/latest) · **`.deb`** · **`.rpm`** · `.tar.gz` |
| **macOS** (Apple Silicon) | **v2.1.2 Beta** | [DMG / ZIP](https://github.com/aoxzh/lekis-music/releases/latest) *(CoreAudio auto sample-rate & Carbon hotkeys are Beta)* |
| **`lekis-node`** (Headless NAS Hub) | **v2.1.2 Stable** | [Linux / macOS / Windows binaries](https://github.com/aoxzh/lekis-music/releases/latest) · `ghcr.io/aoxzh/lekis-node:latest` (`amd64` / `arm64`) |

```powershell
winget install aoxzh.LekisMusic
```

> WinGet (`aoxzh.LekisMusic`) is live (merged via [microsoft/winget-pkgs#496948](https://github.com/microsoft/winget-pkgs/pull/496948)). New release updates on WinGet may lag briefly behind GitHub Releases during Microsoft's automated validation. macOS and Linux installs are the GitHub release files above. Personal Homebrew taps and Scoop buckets are not offered.

---

## Specifications & Supported Formats

| Category | Details |
|---|---|
| **Audio Formats** | FLAC, ALAC, WAV, AIFF, Opus, Ogg Vorbis, MP3, AAC / M4A / HE-AAC, APE, TTA, DSD (DSF / DFF), CUE sheets — plus **Default Audio Player / Open-With** registration for 17 audio formats across Windows, Android, macOS & Linux |
| **Local & NAS** | Local folders (VLC-style proactive auto-scan, live watcher & desktop drag-and-drop), SMB, WebDAV, NFSv3, SFTP (password & OpenSSH key), on-demand remote browsing & fast-index scanning, DLNA/UPnP MediaServer |
| **Media Servers** | OpenSubsonic (Navidrome, Gonic, Airsonic), Jellyfin, Emby, Plex (4-digit PIN login + two-way favorites & playlists), configurable cellular streaming quality & metered-network cache control |
| **Output & DSP** | Sample-accurate gapless, equal-power crossfade, Windows WASAPI Exclusive, Linux ALSA Direct, macOS CoreAudio (Beta), Android USB DAC bit-perfect (Android 14+ HAL + pure-Rust `usbfs` UAC1/UAC2), EBU R128 loudness scan + ReplayGain Auto anti-clipping, 10-band EQ, WSOLA 0.5×–3.0× speed + skip silence, A-B loop, Chromecast / DLNA cast & local DLNA MediaRenderer receiver, LAN Spatial Soundstage (Beta) |
| **Players, Lyrics & Desktop** | **Braun-style Portable CD Player (M-701)**, **Walkman Dual-VU Deck**, **retro Cassette**, **Modern Cover**; redesigned **album-tinted Desktop Mini Player**; **`Ctrl+K` / `⌘+K` Command Palette** & `Ctrl+/` shortcuts; multi-source synced & word-by-word karaoke lyrics + custom HTTP metadata APIs; Windows Direct2D / Linux GTK3 / macOS floating lyrics; `F11` Fullscreen Stage; Windows taskbar controls / Jump List / startup; Android Auto & Car Head-Unit Mode; opt-in AI lyrics translation (`Hy-MT3 1.8B` / Ollama / OpenAI) |
| **Library & Sync** | 100k+ tracks (~0.3 s cold start), Composer/Work/Movement tags, Composers & Decades browser, Album Artist filter, Japanese kana/romaji + typo-tolerant search, Playlist Folders, 2×2 collages & drag-reorder, iTunes XML / Spotify JSON & CSV import, M3U/XSPF, full HLC sync (NAS + `lekis-node` HTTP), full JSON backup/restore, AcoustID fingerprinting, offline transcode profiles |
| **Plugins, i18n & Privacy** | Built-in **Internet Archive Open Audio** & **Video Playback** plugins + Declarative JSON Rules (API 1.3) + local JS + sandboxed `wasmi` WASM plugins (Ed25519 verification; zero bundled copyrighted third-party rules); **4 languages** (English, 简体中文, 繁體中文, 日本語); 100% local SQLite & OS keystore encrypted credentials; zero accounts, zero analytics, zero ads |

---

## Architecture & Building from Source

| Layer | Technology | Path |
|---|---|---|
| **Audio & Domain Core** | Rust 2021, tokio, SQLite, Symphonia, cpal / WASAPI / AAudio / `usbfs` | [`core/`](core/) |
| **FFI Bridge** | `flutter_rust_bridge` v2 | [`core/crates/lekis-bridge`](core/crates/lekis-bridge) |
| **Cross-Platform UI** | Flutter + Riverpod (ARB l10n) | [`app/`](app/) |
| **Desktop Lyrics** | Win32 Direct2D / DirectWrite, Linux GTK3 & macOS AppKit | [`core/crates/lekis-desktop-lyrics`](core/crates/lekis-desktop-lyrics) |
| **Plugin Runtime & SDK** | QuickJS + `wasmi` WASM + Declarative Rules, JSON Schema, TypeScript, WIT | [`plugin-sdk/`](plugin-sdk/) |
| **Headless NAS Node** | Axum OpenSubsonic + Sync Hub (`lekis-node`) | [`core/bins/lekis-node`](core/bins/lekis-node) |

<details>
<summary><strong>Repository Layout & Build Commands</strong></summary>

```text
core/                 Rust workspace (lekis-types, lekis-vfs, lekis-library, lekis-scanner,
                      lekis-providers, lekis-enrich, lekis-playback, lekis-desktop-lyrics,
                      lekis-plugin-host, lekis-core, lekis-bridge, lekis-node)
app/                  Flutter client (Android / Windows / macOS / Linux; Cargokit builds Rust)
packaging/            WinGet, AUR, Flathub, Homebrew & Scoop manifests + Linux desktop metadata
plugin-sdk/           Community Rule / JS / WASM plugin protocol, schema, tests & examples
design/               Cross-platform design tokens (parity-checked by Flutter tests)
docs/                 Architecture guide, screenshots & release notes
```

**Prerequisites:** Rust stable ([`core/rust-toolchain.toml`](core/rust-toolchain.toml)), Flutter stable (Dart `^3.14.0`), JDK 17 + NDK `28.2.13676358` (Android), Visual Studio C++ MSVC (Windows).

```bash
# Rust core: format, clippy, test
cd core && cargo fmt --all && cargo clippy --workspace --all-targets -- -D warnings && cargo test --workspace

# Plugin SDK: Node tests
node --test plugin-sdk/tests/*.test.mjs

# Flutter app: analyze & test
cd app && flutter pub get && flutter analyze && flutter test

# Release builds
cd app && flutter build apk --release --target-platform android-arm64
cd app && flutter build windows --release
cd app && flutter build linux --release
cd app && flutter build macos --release
```

</details>

---

<a id="faq"></a>

## FAQ

<details>
<summary><strong>Do I need to run a server like Navidrome, Jellyfin, or Plex?</strong></summary>

**No.** Point Lekis Music directly at local folders or NAS shares via **SMB, WebDAV, NFS, or SFTP** with zero server software — you can even browse and stream remote NAS folders on demand without scanning the entire drive. If you already run Navidrome, Jellyfin, Emby, or Plex, Lekis connects natively and can merge them with your local/NAS library.

</details>

<details>
<summary><strong>Does it support bit-perfect and gapless lossless playback?</strong></summary>

**Yes.** The Rust engine decodes lossless formats natively with sample-accurate gapless transitions (stripping MP3/AAC encoder delay & padding). Windows supports **WASAPI Exclusive Mode**, Linux supports **ALSA Direct**, and Android supports **USB DAC bit-perfect output** via both Android 14+ `MIXER_BEHAVIOR_BIT_PERFECT` and a built-in pure-Rust **`usbfs` UAC1/UAC2 driver** (zero root, zero `libusb`, bypassing restricted OEM Audio HALs).

</details>

<details>
<summary><strong>Where is my data stored?</strong></summary>

100% on your device (Windows: `%APPDATA%\dev.lekis\lekis\`; Android: `dev.lekis.music` private storage). Server passwords and keys are encrypted with your OS keystore and never sent to any third-party cloud. See [PRIVACY.md](PRIVACY.md) or [lekis.aoxzh.org/privacy.html](https://lekis.aoxzh.org/privacy.html) for the full disclosure.

</details>

<details>
<summary><strong>Why do notification media controls look basic on vivo / iQOO OriginOS?</strong></summary>

Lekis implements Android's standard `MediaSession` + `MediaStyle` protocol, which renders the modern media card on stock Android, Pixel, Samsung One UI, Xiaomi HyperOS, and OPPO ColorOS. On vivo / iQOO OriginOS, SystemUI restricts Origin Player / Origin Island to an OEM allowlist and falls back to a basic notification card for third-party open-source players.

</details>

<details>
<summary><strong>How is Lekis Music related to Fira Player?</strong></summary>

**[Fira Player](https://github.com/aoxzh/fira-player)** (*焰狮影院*) is Lekis Music's sister project for local & NAS 4K HDR / Dolby Vision video playback and personal poster walls. Both are built with Rust and Flutter and share the same zero-server Rust VFS, HLC multi-device sync architecture, MPL-2.0 open-source philosophy, and zero-telemetry privacy guarantee.

</details>

---

## Sister Project, Documentation & License

- **Sister Project:** **[Fira Player (焰狮影院)](https://github.com/aoxzh/fira-player)** — Open-Source Zero-Server Local & NAS 4K HDR / Dolby Vision Media Player & Poster Wall
- **Docs & References:** [Privacy Policy](PRIVACY.md) · [Architecture Guide](docs/ARCHITECTURE.md) · [Changelog](CHANGELOG.md) · [Contributing](CONTRIBUTING.md) · [Plugin SDK](plugin-sdk/README.md) · [Packaging Guide](packaging/README.md) · [Third-Party Notices](THIRD_PARTY_NOTICES.md)
- Licensed under the [Mozilla Public License 2.0 (MPL-2.0)](LICENSE).

---

<a id="contributors"></a>

## Contributors

Lekis Music is shaped by everyone who tells us what broke, suggests what is missing, or contributes code. Thank you to our community contributors:

[Andrew Gaydenko](https://github.com/gaydenko) · [hal-pixel](https://github.com/hal-pixel) · [daguodong2024](https://github.com/daguodong2024) · [rbphadke](https://github.com/rbphadke) · [mrlvj](https://github.com/mrlvj) · [kelebaba1024-lang](https://github.com/kelebaba1024-lang) · [choosejin](https://github.com/wjingshan) · [diaomin07](https://github.com/diaomin07) · [Sunray](https://github.com/sunraysun) · [leh-bee](https://github.com/leh-bee) · [DongQing](https://github.com/SysDQ)

**How to become a contributor:**
- **Open an [Issue](https://github.com/aoxzh/lekis-music/issues/new/choose)** — report a bug or suggest a feature; once accepted and shipped as a code change, you will be listed here.
- **Submit a Pull Request** — contribute code, fixes, translations, or docs (see [CONTRIBUTING.md](CONTRIBUTING.md)); once merged, you will be listed here.

<sub>Maintainers and bots are not listed. If you want your name updated or removed, please <a href="https://github.com/aoxzh/lekis-music/issues/new">open an issue</a>.</sub>
