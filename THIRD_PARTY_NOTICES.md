# Third-party notices

Lekis itself is licensed under the Mozilla Public License 2.0 (see `LICENSE`).
This file lists the third-party components we deliberately depend on. It is a
summary of direct dependencies, not a replacement for the license text shipped
with each package. The Rust dependency graph is checked in CI with
`cargo-deny` against the allow-list in `core/deny.toml`.

## Rust workspace

| Component | License |
|---|---|
| symphonia | MPL-2.0 |
| cpal, ciborium, russh, russh-sftp, ferrous-opencc | Apache-2.0 |
| ring | Apache-2.0 AND ISC |
| rustls | Apache-2.0 OR ISC OR MIT |
| tokio, tokio-util, tracing, tracing-subscriber, tower, axum, pinyin, wana_kana, quick-xml, rubato, rusqlite, rquickjs, souvlaki, wasapi, oxideav-tta, rusty-chromaprint, ebur128, zip, strsim, flutter_rust_bridge (Rust crate) | MIT |
| wasmi, ape-decoder, dsd2pcm, rupnp, cue-rw, chardetng, tokio-rustls, parking_lot, ringbuf, regex, tempfile, lofty, mdns-sd, image, serde, serde_json, sha2, md-5, thiserror, url, uuid, windows, windows-sys, reqwest, base64, bytes, hex, httpdate, futures-util, async-trait, anyhow, percent-encoding, log, md5, smb2, android_logger, jni-sys, ndk-context, ndk, libc | MIT OR Apache-2.0 |
| encoding_rs | (Apache-2.0 OR MIT) AND BSD-3-Clause |
| miniz_oxide | MIT OR Zlib OR Apache-2.0 |
| zstd | BSD-3-Clause |
| notify | CC0-1.0 |
| nfs3_client | Unlicense |

`zhconv` is deliberately **not** used because it is GPL-2.0-or-later; simplified
/ traditional normalization uses `ferrous-opencc` instead.

## Flutter app

| Component | License |
|---|---|
| Flutter / material_ui / path_provider / path_provider_platform_interface / flutter_lints / build_runner / crypto / intl | BSD-3-Clause (Flutter Authors / Dart project authors) |
| connectivity_plus, home_widget | BSD-3-Clause |
| flutter_riverpod, freezed_annotation, freezed, flutter_rust_bridge | MIT |
| archive, xml, nativeapi | MIT |
| file_picker, audio_service, audio_session, permission_handler, tray_manager, window_manager, cupertino_icons | MIT |
| desktop_webview_window | Apache-2.0 |
| Microsoft Edge WebView2 (Windows runtime) | Microsoft proprietary runtime, redistributed by Microsoft |
| WebKitGTK (Linux runtime, dynamically linked) | LGPL-2.1-or-later |

## Vendored code and assets

| Component | License |
|---|---|
| `core/vendor/rquickjs-sys` (vendored crate) | MIT |
| QuickJS (inside rquickjs-sys) | MIT |
| Cargokit (`app/rust_builder/cargokit`) | MIT |
| Unihan database readings, generated into `core/crates/lekis-enrich/src/ruby_ja_data.rs` (Copyright © Unicode, Inc.) | Unicode License v3 |
| Lekis rabbit mascot artwork (`app/app_icon.png`, launcher icons) | original project asset, MPL-2.0 |
| Walkman cassette deck UI physics, gauges, layout concepts (`app/lib/src/features/now_playing/walkman/*`) and procedural mechanical key click synthesis parameters (`core/crates/lekis-playback/src/mech_sfx.rs`) — adapted from [Foldman](https://github.com/deveshrai/Foldman) (Copyright 2026 Devesh Rai) | Apache-2.0 |
| Website real-time SVG SDF displacement, 3-pass RGB chromatic dispersion, and specular rim Liquid Glass technique (`website/index.html`) — inspired by [@samasante/liquid-glass](https://github.com/samasante/liquid-glass) | MIT |

### Foldman notice (Apache License 2.0)

In accordance with Section 4(d) of the Apache License, Version 2.0, the following notice from Foldman is retained:

> Foldman
> Copyright 2026 Devesh Rai
>
> This product includes software developed by Devesh Rai (https://github.com/deveshrai/Foldman).
>
> Foldman is not affiliated with, endorsed by, or sponsored by Sony, Apple, Google, or Samsung.
> "Walkman" is a trademark of Sony Group Corporation.

### Unicode data license

The generated `core/crates/lekis-enrich/src/ruby_ja_data.rs` contains readings
derived from the Unicode Unihan database. Copyright © 1991-2026 Unicode, Inc.
Distributed under the [Unicode License v3](https://www.unicode.org/license.txt):

> Permission is hereby granted, free of charge, to any person obtaining a copy
> of data files and any associated documentation (the "Data Files") or software
> and any associated documentation (the "Software") to deal in the Data Files
> or Software without restriction, including without limitation the rights to
> use, copy, modify, merge, publish, distribute, and/or sell copies of the Data
> Files or Software, and to permit persons to whom the Data Files or Software
> are furnished to do so, provided that either (a) this copyright and permission
> notice appear with all copies of the Data Files or Software, or (b) this
> copyright and permission notice appear in associated Documentation.
>
> THE DATA FILES AND SOFTWARE ARE PROVIDED "AS IS", WITHOUT WARRANTY OF ANY
> KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
> MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT OF
> THIRD PARTY RIGHTS. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR HOLDERS INCLUDED
> IN THIS NOTICE BE LIABLE FOR ANY CLAIM, OR ANY SPECIAL INDIRECT OR
> CONSEQUENTIAL DAMAGES, OR ANY DAMAGES WHATSOEVER RESULTING FROM LOSS OF USE,
> DATA OR PROFITS, WHETHER IN AN ACTION OF CONTRACT, NEGLIGENCE OR OTHER
> TORTIOUS ACTION, ARISING OUT OF OR IN CONNECTION WITH THE USE OR PERFORMANCE
> OF THE DATA FILES OR SOFTWARE.
>
> Except as contained in this notice, the name of a copyright holder shall not
> be used in advertising or otherwise to promote the sale, use or other
> dealings in these Data Files or Software without prior written authorization
> of the copyright holder.

## Fonts and icons

- Material Icons: Apache-2.0.
- Cupertino Icons: MIT.

## Updating this file

When adding a direct dependency, add a row here and check that its license is in
the `allow` list in `core/deny.toml`. Run `cargo deny check licenses` (or the CI
`deny` job) before release.
