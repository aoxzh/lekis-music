---
trigger: always_on
description: Anti-spaghetti architecture governance, scope boundaries, Rule of Two Patches, file-size ratchets, and cross-runtime safety invariants for Lekis Music v2.0.
---

# Architecture Governance & Anti-Spaghetti Rules

These rules are binding for maintainers and AI coding agents across the entire Lekis Music repository. See [`docs/ARCHITECTURE.md`](../../docs/ARCHITECTURE.md) for the full v2.0 architecture specification.

## 1. Scope Tiering & Feature Freeze

Prioritize engineering effort strictly by tier and reject scope creep:

- **P0 — Core Correctness Invariants (Never Regress)**:
  - 4-layer identity separation: Physical File (`(source_id, path)` + zero-extra-I/O `file.content_sig`), Catalog Track (`LibraryTrackId` + conservative `CatalogIdentity`), Cross-Device Sync Key (`TrackUid` HLC-compatible), and Runtime Playback Target (`PlayableId` + `EphemeralMediaKind`).
  - Two-phase scanner (`file_ingest` with `missing_since` tombstones -> `UserDataMigrator` + end-of-scan `orphan_gc`).
  - VFS reliability (per-source singleflight lazy opening, transient network/timeout vs corrupt-file separation) and pure-Rust audio playback / cross-runtime safety.
- **P1 — Core Audio Product Experience**:
  - High-fidelity music library, gapless/exclusive playback, DSP/EQ, lyrics, podcasts/audiobooks, internet radio, LAN Cast/Connect, and HLC multi-device sync.
- **P2 — Frozen / Out-of-Scope (Do Not Add to This Repo)**:
  - **Video & Cinema**: Local/NAS 4K HDR playback, Blu-ray BDMV/ISO, NFO/TMDB scraping, poster walls, and `libmpv` / Media3 engines belong exclusively in sister project **[Fira Player](https://github.com/aoxzh/fira-player)**. Never introduce video tables, video UI spaces, or video decoder dependencies into Lekis Music.
  - **Non-Standard Third-Party Scrapers & Streaming Adapters**: Never hardcode bespoke third-party site scrapers or proprietary streaming adapters into `lekis-providers` or `lekis-enrich`. Non-standard integrations belong in sandboxed QuickJS/WASM plugins (`lekis-plugin-host`) and must respect MPL-2.0 and copyright red lines.

## 2. Rule of Two Patches (Anti-Spaghetti Convergence)

- Never stack a **3rd** heuristic `if` branch, string-prefix workaround (`"copy:"`, `"vfs:"`, `"drop:"`), retry band-aid, or ad-hoc SQL migration hack onto **identity resolution, scanner reconciliation, VFS lookup, or playback queue / auto-skip state**.
- Before writing a 3rd special-case patch, **stop and converge the underlying data model or state machine**:
  - Replace magic numbers / string prefixes with explicit enums (`PlayableId`, `EphemeralMediaKind`, `CatalogIdentity`).
  - Move shared parsing/normalization into one canonical function in `lekis-types` (Single Source of Truth — e.g., `lekis_types::filename_meta` shared by scanner fallback, ingest disambiguation, and SQLite UDFs).
  - Separate error classes at the type level (e.g., transient VFS/network timeout vs corrupt single track) instead of patching symptoms in the UI or skip loop.

## 3. File-Size Ceiling & Legacy Ratchet Discipline (Rust & Dart)

- **Hard ceiling: `<= 1,000` lines** (recommended target `<= 800` lines) for every hand-written source file:
  - **Rust**: enforced by `core/crates/lekis-core/tests/architecture_guard.rs` across `core/crates/**/*.rs` (excluding only `frb_generated.rs` and `ruby_ja_data.rs`).
  - **Flutter**: enforced by `app/test/architecture_guard_test.dart` across `app/lib/src/{features,theme,shell}/**/*.dart`, plus no duplicate `*_sheet.dart` or `*_dialog.dart` basenames across features.
- **Legacy ratchet rules**:
  - Files listed in `LEGACY_RATCHET` may **only shrink, never grow**.
  - Never add a new file to `LEGACY_RATCHET` and never raise an existing cap.
  - When splitting a legacy file below 1,000 lines, remove its entry from `LEGACY_RATCHET` in the same PR so the `<= 1,000` ceiling locks in permanently.

## 4. Permutation-Invariant Testing Mandate

- Any change to scanner ingestion, `file.content_sig`, `CatalogIdentity`, `TrackUid`, `UserDataMigrator`, `orphan_gc`, or filename metadata fallback MUST preserve and expand **permutation-invariant tests**.
- Tests must verify that scanning a mixed corpus (missing tags, numeric-only stems, same-album colliding titles with track-number prefixes, multi-format duplicates, and cross-batch path swaps) in **forward, reverse, shuffled, and 1-by-1 batch orders** produces the exact same `TrackUid` set and preserves `user_state` (loved/rating/playlists) identically.

## 5. Zero Global Mutable Registries & Cross-Runtime Safety

- **No process-global mutable service registries**: Never introduce `OnceLock<Mutex<...>>` or `LazyLock<Mutex<...>>` (or global `static Mutex`) for VFS access, service wiring, or cross-crate callbacks. Inject explicit trait objects (`Arc<dyn VfsProvider>`, etc.) via constructors and use per-key singleflight without holding global locks across I/O or DB calls.
- **No bare `tokio::time::timeout` outside entered runtime contexts**: Never construct `tokio::time::timeout` directly on dedicated OS decoder/audio threads before entering Tokio. All timed blocking async calls in `lekis-playback` MUST go through `lekis_playback::io_bridge::block_on_timeout` (enforced by `architecture_guard.rs`).
