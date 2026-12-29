//! Automated Rust workspace architecture & maintainability guard (v2.0).
//!
//! Enforces the Rust invariants documented in `docs/ARCHITECTURE.md` and
//! `.agents/rules/architecture-governance.md`:
//! 1. Hand-written `.rs` files under `core/crates/` must be `<= 1,000` lines
//!    (target `<= 800`), except explicitly excluded generated/data files and
//!    existing legacy files under a strict non-growing ratchet (`LEGACY_RATCHET`).
//! 2. `core/crates/lekis-playback/src/` must not introduce new process-global
//!    mutable registries (`OnceLock<Mutex<...>>` / `LazyLock<Mutex<...>>`).
//! 3. Non-test `tokio::time::timeout` calls in `core/crates/lekis-playback/src/`
//!    must be centralized inside `lekis_playback::io_bridge` so OS decoder threads
//!    never construct Tokio timeouts outside an entered runtime context.

#![allow(clippy::unwrap_used, clippy::expect_used, clippy::panic)]

use std::collections::{BTreeMap, BTreeSet};
use std::fs;
use std::path::{Path, PathBuf};

/// Hard line ceiling for all new and non-ratcheted Rust files under `core/crates/`.
const MAX_LINES: usize = 1_000;

/// Generated or static lookup-table files exempt from the line-count guard.
const EXCLUDED_FILES: &[&str] = &[
    "core/crates/lekis-bridge/src/frb_generated.rs",
    "core/crates/lekis-enrich/src/ruby_ja_data.rs",
];

/// Ratchet caps for pre-existing Rust files exceeding `MAX_LINES`.
///
/// Rules:
/// - Existing ratcheted files may ONLY shrink, never grow past their recorded cap.
/// - Never add new files here or raise an existing cap.
/// - Once a file is split below `MAX_LINES` (or replaced by a submodule directory),
///   delete its entry from this table to lock in the `<= 1,000`-line limit.
const LEGACY_RATCHET: &[(&str, usize)] = &[
    // -------------------------------------------------------------------------
    // Temporary v2.0 mega-files being split in parallel sibling branches.
    // REMOVE ALL 10 ENTRIES upon merging `swarm/playback-vfs`, `swarm/playable-types`,
    // and `swarm/scanner-library` so every split submodule is strictly <= 1,000 lines!
    // -------------------------------------------------------------------------
    ("core/crates/lekis-playback/src/engine.rs", 4_867),
    ("core/crates/lekis-playback/src/session.rs", 3_651),
    ("core/crates/lekis-core/src/services/playback.rs", 2_870),
    ("core/crates/lekis-playback/src/decode/url_source.rs", 2_696),
    ("core/crates/lekis-plugin-host/src/rule.rs", 2_585),
    ("core/crates/lekis-core/src/runtime.rs", 2_513),
    ("core/crates/lekis-core/src/podcast.rs", 2_454),
    ("core/crates/lekis-library/src/library_health.rs", 2_351),
    ("core/crates/lekis-library/src/scanned.rs", 2_298),
    ("core/crates/lekis-library/src/tag_edit.rs", 2_288),
    // -------------------------------------------------------------------------
    // Remaining legacy files (1,001–2,192 lines): locked against growth.
    // Split into focused submodules when touching these areas, then delete entry.
    // -------------------------------------------------------------------------
    ("core/crates/lekis-enrich/src/scrobble.rs", 2_192),
    ("core/crates/lekis-playback/src/output/usb_direct.rs", 2_175),
    ("core/crates/lekis-core/src/plugins.rs", 2_095),
    ("core/crates/lekis-plugin-host/src/js_host.rs", 2_088),
    ("core/crates/lekis-vfs/src/webdav.rs", 2_069),
    ("core/crates/lekis-playback/src/eq.rs", 2_023),
    ("core/crates/lekis-bridge/src/global_hotkeys.rs", 1_996),
    ("core/crates/lekis-plugin-host/src/runtime.rs", 1_936),
    ("core/crates/lekis-core/src/resolver.rs", 1_896),
    ("core/crates/lekis-playback/src/session/tests.rs", 1_871),
    ("core/crates/lekis-library/src/smart.rs", 1_821),
    ("core/crates/lekis-core/src/connect/spatial_group.rs", 1_812),
    ("core/crates/lekis-scanner/src/tags.rs", 1_797),
    ("core/crates/lekis-enrich/src/providers_more.rs", 1_779),
    ("core/crates/lekis-sync/src/channel.rs", 1_779),
    ("core/crates/lekis-core/src/sync_engine.rs", 1_738),
    ("core/crates/lekis-scanner/src/lib.rs", 1_734),
    ("core/crates/lekis-core/src/plugins/tests.rs", 1_672),
    ("core/crates/lekis-library/src/tracks.rs", 1_669),
    ("core/crates/lekis-core/src/enrich.rs", 1_641),
    ("core/crates/lekis-core/tests/wave2_e2e_features.rs", 1_621),
    ("core/crates/lekis-core/src/services/source.rs", 1_598),
    ("core/crates/lekis-enrich/src/providers_extra.rs", 1_597),
    ("core/crates/lekis-core/src/services/library/mod.rs", 1_585),
    ("core/crates/lekis-desktop-lyrics/src/linux/mod.rs", 1_531),
    ("core/crates/lekis-library/src/playlists.rs", 1_518),
    ("core/crates/lekis-core/src/core_tests.rs", 1_515),
    ("core/crates/lekis-core/src/sidecars.rs", 1_513),
    ("core/crates/lekis-core/src/cast/chromecast.rs", 1_495),
    (
        "core/crates/lekis-playback/src/output/usb_uac/stream.rs",
        1_480,
    ),
    ("core/crates/lekis-core/src/artwork_local.rs", 1_470),
    ("core/crates/lekis-enrich/src/providers.rs", 1_435),
    ("core/crates/lekis-vfs/src/nfs.rs", 1_435),
    (
        "core/crates/lekis-playback/src/output/usb_uac/descriptor.rs",
        1_423,
    ),
    ("core/crates/lekis-library/src/unified.rs", 1_409),
    ("core/crates/lekis-core/tests/regression_library.rs", 1_400),
    (
        "core/crates/lekis-playback/src/output/cpal_output.rs",
        1_387,
    ),
    (
        "core/crates/lekis-core/src/services/library/enrich.rs",
        1_351,
    ),
    ("core/crates/lekis-library/src/playlist_io.rs", 1_345),
    ("core/crates/lekis-providers/src/plex.rs", 1_335),
    ("core/crates/lekis-playback/src/dsp.rs", 1_321),
    ("core/crates/lekis-bridge/src/credentials.rs", 1_311),
    ("core/crates/lekis-core/src/enrich_providers.rs", 1_286),
    (
        "core/crates/lekis-core/src/services/library/local_file.rs",
        1_267,
    ),
    ("core/crates/lekis-bridge/src/api/dto/library.rs", 1_229),
    ("core/crates/lekis-core/src/offline.rs", 1_224),
    ("core/crates/lekis-vfs/src/sftp.rs", 1_199),
    ("core/crates/lekis-providers/src/jellyfin.rs", 1_195),
    ("core/crates/lekis-library/src/smart/tests.rs", 1_191),
    (
        "core/crates/lekis-playback/examples/gapless_check.rs",
        1_178,
    ),
    ("core/crates/lekis-core/src/cast/mod.rs", 1_173),
    ("core/crates/lekis-scanner/src/shared_index.rs", 1_157),
    ("core/crates/lekis-core/src/connect/server.rs", 1_146),
    ("core/crates/lekis-enrich/src/translator.rs", 1_135),
    ("core/crates/lekis-playback/src/queue.rs", 1_132),
    ("core/crates/lekis-core/src/lyrics_translation.rs", 1_130),
    ("core/crates/lekis-core/src/scrobble.rs", 1_127),
    (
        "core/crates/lekis-playback/src/decode/symphonia_decoder.rs",
        1_123,
    ),
    (
        "core/crates/lekis-playback/src/decode/dsd_decoder.rs",
        1_089,
    ),
    ("core/crates/lekis-core/src/stream_cache.rs", 1_087),
    ("core/crates/lekis-providers/src/opensubsonic.rs", 1_078),
    ("core/crates/lekis-playback/src/sync_sink.rs", 1_062),
    ("core/crates/lekis-core/src/radio.rs", 1_047),
    ("core/crates/lekis-core/src/cast/transcode.rs", 1_043),
    ("core/crates/lekis-library/src/browse.rs", 1_039),
    ("core/crates/lekis-plugin-host/src/wasm.rs", 1_034),
    ("core/crates/lekis-core/src/connect/mod.rs", 1_030),
    ("core/crates/lekis-enrich/src/ruby_ja.rs", 1_028),
];

/// Allowlist for `OnceLock<Mutex<...>>` / `LazyLock<Mutex<...>>` inside
/// `core/crates/lekis-playback/src/`.
const PLAYBACK_GLOBAL_MUTEX_ALLOWLIST: &[&str] = &[
    // TEMPORARY: remove once `swarm/playback-vfs` deletes `vfs_access.rs` and
    // completes instance-injected `Arc<dyn VfsProvider>`.
    "core/crates/lekis-playback/src/vfs_access.rs",
    // Hardware-level Android USB DAC platform hook singleton (not a VFS/service registry).
    "core/crates/lekis-playback/src/output/usb_direct.rs",
];

/// Temporary allowlist for non-test `tokio::time::timeout` usage outside
/// `lekis_playback::io_bridge`.
///
/// REMOVE these entries upon integrating `swarm/playback-vfs` once all blocking
/// async I/O timeouts are routed through `lekis_playback::io_bridge::block_on_timeout`.
const PLAYBACK_TIMEOUT_LEGACY_ALLOWLIST: &[&str] = &[
    "core/crates/lekis-playback/src/decode.rs",
    "core/crates/lekis-playback/src/decode/media_source.rs",
    "core/crates/lekis-playback/src/decode/url_source.rs",
];

fn repo_root() -> PathBuf {
    let manifest_dir = Path::new(env!("CARGO_MANIFEST_DIR"));
    manifest_dir
        .parent()
        .and_then(Path::parent)
        .and_then(Path::parent)
        .expect("CARGO_MANIFEST_DIR should be <repo>/core/crates/lekis-core")
        .to_path_buf()
}

fn rel_posix(root: &Path, path: &Path) -> String {
    path.strip_prefix(root)
        .expect("path must be under repo root")
        .to_string_lossy()
        .replace('\\', "/")
}

fn collect_rs_files(dir: &Path, out: &mut Vec<PathBuf>) {
    let Ok(entries) = fs::read_dir(dir) else {
        panic!("failed to read directory {}", dir.display());
    };
    let mut paths: Vec<PathBuf> = entries
        .map(|e| e.expect("failed to read dir entry").path())
        .collect();
    paths.sort();

    for path in paths {
        if path.is_dir() {
            if path.file_name().is_some_and(|name| name == "target") {
                continue;
            }
            collect_rs_files(&path, out);
        } else if path.extension().is_some_and(|ext| ext == "rs") {
            out.push(path);
        }
    }
}

fn is_dedicated_test_file(rel: &str) -> bool {
    rel.ends_with("/tests.rs")
        || rel.ends_with("_tests.rs")
        || rel.contains("/tests/")
        || rel.contains("/examples/")
}

/// Yields non-comment production lines `(1-based line_no, code_without_line_comment)`
/// before any top-level `#[cfg(test)]` block.
fn production_code_lines(content: &str) -> Vec<(usize, &str)> {
    let mut out = Vec::new();
    for (idx, raw_line) in content.lines().enumerate() {
        let trimmed = raw_line.trim();
        // Stop scanning once the inline unit-test module starts at column 0.
        if !raw_line.starts_with(' ')
            && !raw_line.starts_with('\t')
            && trimmed.starts_with("#[cfg(test)]")
        {
            break;
        }
        let code = raw_line.split("//").next().unwrap_or("");
        if !code.trim().is_empty() {
            out.push((idx + 1, code));
        }
    }
    out
}

fn contains_global_mutex_cell(code: &str) -> bool {
    let compact: String = code.chars().filter(|c| !c.is_whitespace()).collect();
    for cell in ["OnceLock<", "LazyLock<"] {
        if let Some(idx) = compact.find(cell) {
            let after = &compact[idx + cell.len()..];
            if after.starts_with("Mutex<")
                || after.starts_with("std::sync::Mutex<")
                || after.starts_with("parking_lot::Mutex<")
                || after.starts_with("tokio::sync::Mutex<")
            {
                return true;
            }
        }
    }
    false
}

#[test]
fn legacy_ratchet_table_is_well_formed() {
    let mut seen = BTreeSet::new();
    let mut issues = Vec::new();

    for &(path, cap) in LEGACY_RATCHET {
        if !seen.insert(path) {
            issues.push(format!("duplicate LEGACY_RATCHET entry: {path}"));
        }
        if cap <= MAX_LINES {
            issues.push(format!(
                "LEGACY_RATCHET entry {path} has cap {cap} <= {MAX_LINES}; remove it instead"
            ));
        }
        if EXCLUDED_FILES.contains(&path) {
            issues.push(format!(
                "LEGACY_RATCHET entry {path} is already in EXCLUDED_FILES"
            ));
        }
    }

    assert!(
        issues.is_empty(),
        "Invalid LEGACY_RATCHET configuration:\n{}",
        issues.join("\n")
    );
}

#[test]
fn rust_source_files_obey_line_limit_and_ratchet() {
    let root = repo_root();
    let crates_dir = root.join("core/crates");
    assert!(
        crates_dir.is_dir(),
        "expected Rust workspace crates dir at {}",
        crates_dir.display()
    );

    let excluded: BTreeSet<&str> = EXCLUDED_FILES.iter().copied().collect();
    let ratchet: BTreeMap<&str, usize> = LEGACY_RATCHET.iter().copied().collect();

    let mut files = Vec::new();
    collect_rs_files(&crates_dir, &mut files);
    assert!(!files.is_empty(), "no .rs files found under core/crates/");

    let mut violations = Vec::new();
    for file in files {
        let rel = rel_posix(&root, &file);
        if excluded.contains(rel.as_str()) {
            continue;
        }
        let content = fs::read_to_string(&file)
            .unwrap_or_else(|e| panic!("failed to read {}: {e}", file.display()));
        let line_count = content.lines().count();

        if let Some(&cap) = ratchet.get(rel.as_str()) {
            if line_count > cap {
                violations.push(format!(
                    "{rel}: {line_count} lines > ratchet cap {cap} \
                     (legacy files may only shrink; split into submodules <= {MAX_LINES} lines)"
                ));
            }
        } else if line_count > MAX_LINES {
            violations.push(format!(
                "{rel}: {line_count} lines > hard ceiling {MAX_LINES} \
                 (target <= 800; split into focused submodules, see docs/ARCHITECTURE.md)"
            ));
        }
    }

    assert!(
        violations.is_empty(),
        "Rust workspace line-count guard failed:\n{}",
        violations.join("\n")
    );
}

#[test]
fn playback_forbids_new_global_mutex_registries() {
    let root = repo_root();
    let playback_src = root.join("core/crates/lekis-playback/src");
    assert!(
        playback_src.is_dir(),
        "expected lekis-playback src dir at {}",
        playback_src.display()
    );

    let allowlist: BTreeSet<&str> = PLAYBACK_GLOBAL_MUTEX_ALLOWLIST.iter().copied().collect();
    let mut files = Vec::new();
    collect_rs_files(&playback_src, &mut files);

    let mut violations = Vec::new();
    for file in files {
        let rel = rel_posix(&root, &file);
        if is_dedicated_test_file(&rel) || allowlist.contains(rel.as_str()) {
            continue;
        }
        let content = fs::read_to_string(&file)
            .unwrap_or_else(|e| panic!("failed to read {}: {e}", file.display()));
        let prod_lines = production_code_lines(&content);
        for (i, &(line_no, code)) in prod_lines.iter().enumerate() {
            if !code.contains("OnceLock") && !code.contains("LazyLock") {
                continue;
            }
            let window: String = prod_lines[i..(i + 3).min(prod_lines.len())]
                .iter()
                .map(|&(_, line)| line)
                .collect();
            if contains_global_mutex_cell(&window) {
                violations.push(format!(
                    "{rel}:{line_no}: forbidden process-global mutable registry (`OnceLock<Mutex<...>>` / `LazyLock<Mutex<...>>`); inject explicit dependencies (`Arc<dyn VfsProvider>`) instead"
                ));
            }
        }
    }

    assert!(
        violations.is_empty(),
        "lekis-playback global mutable registry guard failed:\n{}",
        violations.join("\n")
    );
}

#[test]
fn playback_scopes_tokio_timeout_to_io_bridge() {
    let root = repo_root();
    let playback_src = root.join("core/crates/lekis-playback/src");
    assert!(
        playback_src.is_dir(),
        "expected lekis-playback src dir at {}",
        playback_src.display()
    );

    let legacy_allowlist: BTreeSet<&str> =
        PLAYBACK_TIMEOUT_LEGACY_ALLOWLIST.iter().copied().collect();
    let mut files = Vec::new();
    collect_rs_files(&playback_src, &mut files);

    let mut violations = Vec::new();
    for file in files {
        let rel = rel_posix(&root, &file);
        if is_dedicated_test_file(&rel)
            || rel == "core/crates/lekis-playback/src/io_bridge.rs"
            || rel.starts_with("core/crates/lekis-playback/src/io_bridge/")
            || legacy_allowlist.contains(rel.as_str())
        {
            continue;
        }
        let content = fs::read_to_string(&file)
            .unwrap_or_else(|e| panic!("failed to read {}: {e}", file.display()));
        for (line_no, code) in production_code_lines(&content) {
            if code.contains("tokio::time::timeout") || code.contains("time::timeout(") {
                violations.push(format!(
                    "{rel}:{line_no}: direct `tokio::time::timeout` outside `lekis_playback::io_bridge`; route timed async I/O through `io_bridge::block_on_timeout`"
                ));
            }
        }
    }

    assert!(
        violations.is_empty(),
        "lekis-playback Tokio timeout guard failed:\n{}",
        violations.join("\n")
    );
}
