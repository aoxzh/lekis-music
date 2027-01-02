---
trigger: model_decision
description: Strict SemVer versioning policy and release checklist for Lekis Music. Activate whenever choosing a version number, bumping versions, writing release notes/changelogs, tagging, monitoring release CI, or replying to resolved issues.
---

# Versioning and Release Policy

Lekis Music follows **strict SemVer** (`MAJOR.MINOR.PATCH+BUILD`). Always increment the Android integer `+BUILD` number on every release tag, even for patch releases.

## 1. Version Number Rules

- **Patch (`x.y.Z`, default for routine iterations)**: bug fixes, 1–3 community issue responses, single focused setting or UX tweaks, stability/security hardening, localization updates, and layout polish.
- **Minor (`x.Y.0`)**: reserved for milestone features, new subsystems/audio sources/protocols, database or sync schema upgrades, or multi-feature weekly/bi-weekly bundles (target at most ~1 Minor per week).
- **Major (`X.0.0`)**: architectural overhauls, breaking storage/protocol changes, or generational redesigns.
- **Batching**: prefer batching non-blocking fixes on `main` rather than cutting multiple tags per day unless fixing a P0 regression or blocker.

## 2. Exact 23-File Version Bump Checklist

Update all 23 files atomically in a single release commit (`chore(release): <ver> — <summary>`):

1. `app/pubspec.yaml` (`version: <ver>+<build>`)
2. `app/lib/src/features/settings/app_updater.dart` (`kLekisAppVersion = '<ver>'`)
3. `core/Cargo.toml` (`[workspace.package] version = "<ver>"`)
4. `core/Cargo.lock` (run `cargo update --workspace --offline`)
5. `CHANGELOG.md` (new `## [<ver>] - YYYY-MM-DD` section)
6. `docs/releases/release-notes-<ver>.md` (bilingual CN/EN notes consumed by `release.yml`)
7. `fastlane/metadata/android/en-US/changelogs/<build>.txt` (≤ 500 chars)
8. `fastlane/metadata/android/zh-CN/changelogs/<build>.txt` (≤ 500 chars)
9. `README.md` (release badge, Installation heading, platform table)
10. `README.zh-CN.md` (release badge, 安装与下载 heading, platform table)
11. `llms.txt` (title & canonical version)
12. `website/index.html` (meta/JSON-LD, announcement bar, CTA, screenshot alt, plugins blurb, download section, release links)
13. `packaging/linux/dev.lekis.lekis.appdata.xml` (prepend `<release version="<ver>" date="YYYY-MM-DD"/>`)
14. `packaging/README.md` (aligned version & AUR instructions)
15. `packaging/aur/PKGBUILD` (`pkgver=<ver>`, comment, updated `appdata.xml` SHA-256)
16. `packaging/aur/.SRCINFO` (`pkgver = <ver>`, `v<ver>` URLs, updated `appdata.xml` SHA-256)
17. `packaging/flathub/dev.lekis.lekis.yml` (comment & archive URL)
18. `packaging/homebrew/Casks/lekis.rb` (`version "<ver>"` & comment)
19. `packaging/scoop/lekis.json` (`version`, `url`, `extract_dir`)
20. `packaging/winget/aoxzh.LekisMusic.yaml` (`PackageVersion`)
21. `packaging/winget/aoxzh.LekisMusic.installer.yaml` (`PackageVersion`, `InstallerUrl`, comment)
22. `packaging/winget/aoxzh.LekisMusic.locale.en-US.yaml` (`PackageVersion`, `ReleaseNotesUrl`)
23. `packaging/winget/aoxzh.LekisMusic.locale.zh-CN.yaml` (`PackageVersion`, `ReleaseNotesUrl`)

> Do not modify unrelated dependency versions that happen to match a release number (e.g., `source_span` in `cargokit`).

## 3. Local CI Parity & Release Flow

1. **Local checks before committing/pushing**:
   - Privacy: `.\tools\check-privacy.ps1` (or `./tools/check-privacy.sh`)
   - Rust: `cargo fmt --manifest-path core/Cargo.toml --all --check`, `cargo clippy --manifest-path core/Cargo.toml --workspace --all-targets -- -D warnings`, `cargo test --manifest-path core/Cargo.toml --workspace --no-fail-fast`, `RUSTDOCFLAGS="-D warnings" cargo doc --manifest-path core/Cargo.toml --workspace --no-deps`, and `cargo metadata --manifest-path core/Cargo.toml --locked --format-version 1`
   - Flutter: `cd app && dart format --output=none --set-exit-if-changed lib/ test/ && flutter analyze && flutter analyze integration_test/app_smoke_test.dart && flutter test`
   - Metadata: verify XML validity of `packaging/linux/dev.lekis.lekis.appdata.xml`, confirm its SHA-256 matches `packaging/aur/PKGBUILD` and `packaging/aur/.SRCINFO`, confirm Fastlane changelogs are ≤ 500 chars, and grep for stale previous-version strings across the 23 bumped files.
2. **Push `main` & watch CI**: push `origin main` and monitor `pages.yml`, `core.yml`, and `app.yml`.
3. **Tag & watch release build**: once CI is green (note: if `core.yml` only fails `test (macos-latest)` on GitHub hosted runner capacity timeouts after retry while `app.yml` macOS build passes, proceed), run `git tag v<ver> && git push origin v<ver>` and watch `release.yml`.
4. **macOS capacity fallback**: if the `macos arm64` job times out on runner capacity while `publish` succeeds, dispatch:
   ```bash
   gh workflow run release.yml -f macos_only_tag=v<ver>
   ```
   and wait until it attaches both macOS artifacts.
5. **Verify release assets**: confirm **14/14** assets (including `SHA256SUMS.txt`) are published via `gh release view v<ver>`.
6. **Publish / verify WinGet manifest update** (non-prerelease tags):
   - When the `WINGET_TOKEN` repository secret (classic PAT with `public_repo` scope) is configured, verify that the `publish-winget` job in `release.yml` opened the `microsoft/winget-pkgs` update PR cleanly.
   - Otherwise (or if `publish-winget` hit a transient error), submit the update locally via `wingetcreate`:
     ```powershell
     wingetcreate update aoxzh.LekisMusic --version <ver> --urls "https://github.com/aoxzh/lekis-music/releases/download/v<ver>/lekis-<ver>-windows-x64-setup.exe" --release-notes-url "https://github.com/aoxzh/lekis-music/releases/tag/v<ver>" --out <tmp-dir>
     # Verify ReleaseNotesUrl is updated to v<ver> in both en-US and zh-CN locale manifests, then:
     winget validate --manifest <tmp-dir>/manifests/a/aoxzh/LekisMusic/<ver>
     wingetcreate submit <tmp-dir>/manifests/a/aoxzh/LekisMusic/<ver> --token (gh auth token) --no-open
     ```
7. **Reply to resolved issues**: after assets are live, re-check `gh issue list --state open` and post concise replies linking to `v<ver>` on newly resolved issues. Keep issues open awaiting reporter confirmation.
8. **Clean local Rust build cache**: once the release is all green and verified, automatically run `cargo clean --manifest-path core/Cargo.toml` to reclaim `core/target` disk space (keep global `CARGO_HOME` registry cache intact so `cargo update --workspace --offline` continues to work) and report the reclaimed space.
