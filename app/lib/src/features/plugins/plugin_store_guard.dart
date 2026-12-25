// Build-time Store edition guard.
//
// Pass `--dart-define=LEKIS_STORE_EDITION=true` when building for app stores
// that prohibit user-installed third-party online media source plugins.
// Built-in local/NAS/media-server playback and metadata/lyrics features remain
// unaffected.

/// Whether this binary was compiled as a Store-edition build.
const bool kStoreEdition = bool.fromEnvironment('LEKIS_STORE_EDITION');
