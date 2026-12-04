<div align="center">

<img src="app/assets/brand/mark.png" alt="Lekis Music Logo" width="108" height="108" />

# Lekis Music

**Open-Source, Cross-Platform Local & NAS Hi-Fi Music Player — Zero Server Required**

[![Release](https://img.shields.io/github/v/release/aoxzh/lekis-music?color=6E5BF0&label=Release)](https://github.com/aoxzh/lekis-music/releases/latest)
[![License: MPL-2.0](https://img.shields.io/badge/License-MPL--2.0-3B82F6.svg)](LICENSE)
[![Core: Rust](https://img.shields.io/badge/Core-Rust-F97316.svg)](core/)
[![UI: Flutter](https://img.shields.io/badge/UI-Flutter-02569B.svg)](app/)
[![Platforms](https://img.shields.io/badge/Platforms-Android%20%7C%20Windows%20%7C%20macOS%20%7C%20Linux-10B981.svg)](#installation)

**English** · **[简体中文](README.zh-CN.md)** · **[🌐 Website](https://lekis.aoxzh.org)** · **[Releases](https://github.com/aoxzh/lekis-music/releases)** · **[Changelog](CHANGELOG.md)** · **[Plugin SDK](plugin-sdk/)**

</div>

<p align="center">
  <img src="docs/screenshots/hero-showcase.png" alt="Lekis Music Desktop & Mobile Showcase" width="100%" />
</p>

> **Lekis Music** (*月兔音乐*) is a privacy-first, open-source music player powered by a **Rust audio & library core** and a **Flutter UI**. Stream lossless audio directly from local folders or your NAS (**SMB / WebDAV / NFS / SFTP**) with **zero server setup** — or connect **Navidrome / OpenSubsonic, Jellyfin, Emby, and Plex** with two-way sync. Built for **100,000+ track libraries** (~0.3 s cold start), **sample-accurate gapless playback**, **bit-perfect output**, and **zero telemetry**.

---

## Key Highlights

<table>
<tr>
<td width="50%" valign="top">

### Zero-Server NAS Direct Play
Stream directly from **Local folders, SMB, WebDAV, NFSv3, and SFTP** with LAN auto-discovery (mDNS / WS-Discovery / SSDP), live local folder watching, and automatic **Home Wi-Fi SSID / Away** address failover.

</td>
<td width="50%" valign="top">

### Native Media Server Two-Way Sync
First-class client for **OpenSubsonic (Navidrome, Gonic), Jellyfin, Emby, and Plex**. Favorites and playlist edits write back automatically, with one-click playlist push/pull and unified cross-source deduplication.

</td>
</tr>
<tr>
<td width="50%" valign="top">

### Audiophile Rust Audio Engine
Native Symphonia decoding (**FLAC, ALAC, WAV, AIFF, Opus, Ogg, MP3, AAC, APE, TTA, DSD, CUE**), sample-accurate **gapless**, **Windows WASAPI Exclusive** & **Android 14+ USB DAC bit-perfect**, ReplayGain, 10-band EQ + AutoEq presets, and smart-silence crossfade.

</td>
<td width="50%" valign="top">

### Zero-Key Lyrics, Artwork & Desktop Lyrics
Cascading multi-source **artwork & word-by-word karaoke lyrics** enrichment (AMLL, LRCLIB, NetEase, QQ Music, KuGou, MusicBrainz, VocaDB) with CJK per-locale font fallback, local sidecar write-back, and **Windows native Direct2D floating lyrics**.

</td>
</tr>
<tr>
<td width="50%" valign="top">

### Podcasts, Vinyl, Walkman & LAN Connect
Pure-Rust **WSOLA pitch-preserving speed** (0.5×–3.0×), smart silence skipping, Podlove/JSON chapters, A-B loop, offline episodes, **Vinyl & Moonrise Walkman VU deck**, and **Lekis Connect** LAN remote control & queue streaming.

</td>
<td width="50%" valign="top">

### 100% Local, Private & Extensible
Licensed under **MPL-2.0**. No accounts, no ads, no telemetry, no Google Play Services. Credentials stay encrypted in your OS keystore, and local **JavaScript plugins** extend sources with explicit permissions.

</td>
</tr>
</table>

---

## Interface Gallery

### Dual-Column Karaoke Lyrics & Native Desktop Lyrics
<p align="center">
  <img src="docs/screenshots/desktop-now-playing-lyrics.png" alt="Dual-Column Karaoke Lyrics & Desktop Lyrics" width="100%" />
</p>

### Vinyl Turntable & Moonrise Violet Walkman Deck (Live Dual VU Meters)
<p align="center">
  <img src="docs/screenshots/desktop-now-playing-vinyl.png" alt="Vinyl Turntable and Moonrise Walkman Cassette Deck" width="100%" />
</p>

### Mobile: Unified Sources, USB DAC Bit-Perfect, 10-Band EQ, Podcasts & LAN Connect
<p align="center">
  <img src="docs/screenshots/mobile-showcase.png" alt="Mobile Features Showcase" width="100%" />
</p>

<details>
<summary><strong>▶ Watch the 60-second showcase video</strong></summary>
<p align="center">
  <a href="https://lekis.aoxzh.org/assets/video/lekis-60s-16x9.mp4">
    <img src="website/assets/video/lekis-60s-16x9-poster.webp" alt="Lekis Music 60s Showcase Video" width="100%" />
  </a>
</p>
</details>

---

<a id="installation"></a>
<a id="platforms"></a>

## Installation

All release artifacts are built automatically by GitHub Actions with verifiable `SHA256SUMS.txt`.

| Platform | Status | Download / Package Manager |
|---|---|---|
| **Windows** (10/11 x64) | Alpha Preview | [Installer EXE / Portable ZIP](https://github.com/aoxzh/lekis-music/releases/latest) · **Scoop** (`aoxzh/scoop-bucket`) |
| **macOS** (Apple Silicon) | Experimental Preview | [DMG / ZIP](https://github.com/aoxzh/lekis-music/releases/latest) · **Homebrew Tap** (`aoxzh/tap/lekis`) |
| **Linux** (x86_64) | Experimental Preview | [Self-contained `x86_64.AppImage`](https://github.com/aoxzh/lekis-music/releases/latest) (glibc 2.35+) · `.tar.gz` · [AUR / Flathub manifests](packaging/README.md) |
| **Android** (8.0+, arm64) | Alpha Preview | [Signed APK](https://github.com/aoxzh/lekis-music/releases/latest) (no Google Play Services required) |

```bash
# macOS (Apple Silicon) via Homebrew
brew install --cask aoxzh/tap/lekis

# Windows (x64) via Scoop
scoop bucket add aoxzh https://github.com/aoxzh/scoop-bucket
scoop install aoxzh/lekis
```

> See [`packaging/README.md`](packaging/README.md) for AUR (`lekis-bin`), Flathub, WinGet, and AppImageHub packaging guides.

---

## Specifications & Supported Formats

| Category | Details |
|---|---|
| **Audio Formats** | FLAC, ALAC, WAV, AIFF, Opus, Ogg Vorbis, MP3, AAC / M4A, APE, TTA, DSD (DSF / DFF), CUE sheets |
| **Local & NAS** | Local folders (live watcher), SMB, WebDAV, NFSv3, SFTP (password & OpenSSH key) |
| **Media Servers** | OpenSubsonic (Navidrome, Gonic, Airsonic), Jellyfin, Emby, Plex (two-way favorites & playlists) |
| **Output & DSP** | Sample-accurate gapless, equal-power crossfade, Windows WASAPI Exclusive, Android 14+ USB DAC bit-perfect, ReplayGain, 10-band EQ, WSOLA 0.5×–3.0× speed + skip silence, A-B loop, Chromecast / DLNA |
| **Library & Discovery** | 100k+ tracks (~0.3 s cold start), SQLite FTS + Pinyin/CJK search, Smart Playlists, M3U/XSPF, 1–5★ ratings, tag editor, low-quality duplicate cleanup, Last.fm / ListenBrainz / Libre.fm scrobbling |
| **Privacy** | 100% local SQLite & OS keystore credentials; zero accounts, zero analytics, zero ads |

---

## Architecture & Building from Source

| Layer | Technology | Path |
|---|---|---|
| **Audio & Domain Core** | Rust 2021, tokio, SQLite, Symphonia, cpal / WASAPI / AAudio | [`core/`](core/) |
| **FFI Bridge** | `flutter_rust_bridge` v2 | [`core/crates/lekis-bridge`](core/crates/lekis-bridge) |
| **Cross-Platform UI** | Flutter + Riverpod | [`app/`](app/) |
| **Desktop Lyrics** | Win32 Direct2D / DirectWrite & macOS native | [`core/crates/lekis-desktop-lyrics`](core/crates/lekis-desktop-lyrics) |
| **Plugin SDK** | JSON Schema, TypeScript, WIT | [`plugin-sdk/`](plugin-sdk/) |

<details>
<summary><strong>Repository Layout & Build Commands</strong></summary>

```text
core/                 Rust workspace (lekis-types, lekis-vfs, lekis-library, lekis-scanner,
                      lekis-providers, lekis-enrich, lekis-playback, lekis-desktop-lyrics,
                      lekis-plugin-host, lekis-core, lekis-bridge, lekis-node)
app/                  Flutter client (Android / Windows / macOS / Linux; Cargokit builds Rust)
packaging/            Homebrew, Scoop, WinGet, AUR, and Flathub manifests
plugin-sdk/           Community JS plugin protocol, schema & examples
design/               Cross-platform design tokens
docs/                 Architecture guide, screenshots & release notes
```

**Prerequisites:** Rust stable ([`core/rust-toolchain.toml`](core/rust-toolchain.toml)), Flutter stable (Dart `^3.14.0`), JDK 17 + NDK `28.2.13676358` (Android), Visual Studio C++ MSVC (Windows).

```bash
# Rust core: format, clippy, test
cd core && cargo fmt --all && cargo clippy --workspace --all-targets -- -D warnings && cargo test --workspace

# Flutter app: analyze & test
cd app && flutter pub get && flutter analyze && flutter test

# Release builds
cd app && flutter build apk --release --target-platform android-arm64
cd app && flutter build windows --release
cd app && flutter build linux --release
```

</details>

---

<a id="faq"></a>

## FAQ

<details>
<summary><strong>Do I need to run a server like Navidrome, Jellyfin, or Plex?</strong></summary>

**No.** Point Lekis Music directly at local folders or NAS shares via **SMB, WebDAV, NFS, or SFTP** with zero server software. If you already run Navidrome, Jellyfin, Emby, or Plex, Lekis connects natively and can merge them with your local/NAS library.

</details>

<details>
<summary><strong>Does it support bit-perfect and gapless lossless playback?</strong></summary>

**Yes.** The Rust engine decodes lossless formats natively with sample-accurate gapless transitions (stripping MP3/AAC encoder delay & padding). Windows supports **WASAPI Exclusive Mode**, and Android 14+ supports **USB DAC bit-perfect output** on devices whose Audio HAL advertises `MIXER_BEHAVIOR_BIT_PERFECT`.

</details>

<details>
<summary><strong>Where is my data stored?</strong></summary>

100% on your device (Windows: `%APPDATA%\dev.lekis\lekis\`; Android: `dev.lekis.music` private storage). Server passwords and keys are encrypted with your OS keystore and never sent to any third-party cloud.

</details>

<details>
<summary><strong>Why do notification media controls look basic on vivo / iQOO OriginOS?</strong></summary>

Lekis implements Android's standard `MediaSession` + `MediaStyle` protocol, which renders the modern media card on stock Android, Pixel, Samsung One UI, Xiaomi HyperOS, and OPPO ColorOS. On vivo / iQOO OriginOS, SystemUI restricts Origin Player / Origin Island to an OEM allowlist and falls back to a basic notification card for third-party open-source players.

</details>

---

## Documentation & License

- [Architecture Guide](docs/ARCHITECTURE.md) · [Changelog](CHANGELOG.md) · [Contributing](CONTRIBUTING.md) · [Plugin SDK](plugin-sdk/README.md) · [Packaging Guide](packaging/README.md)
- Licensed under the [Mozilla Public License 2.0 (MPL-2.0)](LICENSE).
