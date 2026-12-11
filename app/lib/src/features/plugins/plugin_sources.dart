// User-managed plugin sources.
//
// The app ships one built-in community catalog, which users may switch off;
// users may add more HTTPS catalog URLs (community mirrors or their own). The
// list and the switch are persisted in core settings and every enabled source
// is browsed on the Plugins page.

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../bridge/core_api.dart' as core;
import 'plugin_download.dart';
import 'plugin_registry.dart';

/// Core setting key holding a JSON array of custom catalog URLs.
const String kPluginSourcesSettingKey = 'plugins.sources';

/// Core setting key for the built-in community catalog switch: `true`
/// (default, also when unset) / `false`. When off the built-in catalog is
/// neither fetched nor listed; user-added sources and installed plugins are
/// unaffected.
const String kPluginBuiltinSourceEnabledKey = 'plugins.builtinSource.enabled';

/// Reads the persisted switch; anything but `false` means on.
bool parsePluginBuiltinSourceEnabled(String? raw) =>
    raw?.trim().toLowerCase() != 'false';

final pluginBuiltinSourceEnabledProvider =
    AsyncNotifierProvider<PluginBuiltinSourceNotifier, bool>(
      PluginBuiltinSourceNotifier.new,
    );

class PluginBuiltinSourceNotifier extends AsyncNotifier<bool> {
  @override
  Future<bool> build() async {
    try {
      return parsePluginBuiltinSourceEnabled(
        await core.getSetting(key: kPluginBuiltinSourceEnabledKey),
      );
    } catch (_) {
      // Core may not be available in tests.
      return true;
    }
  }

  Future<void> setEnabled(bool enabled) async {
    state = AsyncData(enabled);
    try {
      await core.setSetting(
        key: kPluginBuiltinSourceEnabledKey,
        value: enabled ? 'true' : 'false',
      );
    } catch (_) {
      // Keep the in-memory choice usable even when settings are unavailable.
    }
  }
}

/// The catalog that ships with the app (see `LEKIS_PLUGIN_REGISTRY_URL`).
String get defaultPluginSourceUrl => pluginRegistryUrl;

/// One browsable catalog: the built-in default or a user-added HTTPS URL.
class PluginSource {
  const PluginSource({required this.url, required this.builtIn});

  final String url;
  final bool builtIn;
}

/// Returns a canonical HTTPS URL, or null when [raw] is not a safe catalog
/// address (plain HTTP, credentials in the URL, or no host).
String? normalizePluginSourceUrl(String raw) {
  final uri = Uri.tryParse(raw.trim());
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty) {
    return null;
  }
  return uri.toString();
}

/// 解析用户输入的社区规则/插件仓库地址：
/// - 标准 HTTPS `index.json` / `catalog.json` URL 原样保留；
/// - GitHub 仓库地址 `https://github.com/owner/repo` 自动展开为
///   `https://raw.githubusercontent.com/owner/repo/main/index.json`；
/// - 简写 `owner/repo` 自动展开为同上地址。
String? resolveCommunitySourceInput(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  final shortRepo = RegExp(
    r'^([A-Za-z0-9_.-]+)/([A-Za-z0-9_.-]+)$',
  ).firstMatch(trimmed);
  if (shortRepo != null) {
    final owner = shortRepo.group(1)!;
    final repo = shortRepo.group(2)!.replaceFirst(RegExp(r'\.git$'), '');
    return 'https://raw.githubusercontent.com/$owner/$repo/main/index.json';
  }
  final uri = Uri.tryParse(trimmed);
  if (uri != null &&
      uri.scheme == 'https' &&
      uri.host.toLowerCase() == 'github.com' &&
      uri.userInfo.isEmpty &&
      uri.pathSegments.length == 2) {
    final owner = uri.pathSegments[0];
    final repo = uri.pathSegments[1].replaceFirst(RegExp(r'\.git$'), '');
    if (owner.isNotEmpty && repo.isNotEmpty) {
      return 'https://raw.githubusercontent.com/$owner/$repo/main/index.json';
    }
  }
  return normalizePluginSourceUrl(trimmed);
}

/// Parses the persisted URL list, dropping malformed entries.
List<String> parsePluginSourceUrls(String? raw) {
  if (raw == null || raw.trim().isEmpty) return const [];
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! List) return const [];
    final urls = <String>[];
    for (final value in decoded) {
      if (value is! String) continue;
      final url = normalizePluginSourceUrl(value);
      if (url != null && !urls.contains(url)) urls.add(url);
    }
    return urls;
  } catch (_) {
    return const [];
  }
}

final pluginSourcesProvider =
    AsyncNotifierProvider<PluginSourcesNotifier, List<PluginSource>>(
      PluginSourcesNotifier.new,
    );

/// Catalog entries for one user-added source URL.
/// 若指向 GitHub 仓库默认的 `/main/index.json` 返回 404，则自动回退尝试 `/main/catalog.json`。
final pluginSourceCatalogProvider = FutureProvider.autoDispose
    .family<List<RegistryPlugin>, String>((ref, url) async {
      Future<List<RegistryPlugin>> fetch(Uri target) => readPluginResource(
        target,
        byteLimit: 1024 * 1024,
        read: (uri, chunks) async =>
            parsePluginRegistry(await utf8.decoder.bind(chunks).join(), uri),
      );
      final primary = Uri.parse(url);
      try {
        return await fetch(primary);
      } catch (error) {
        if (primary.host == 'raw.githubusercontent.com' &&
            primary.path.endsWith('/main/index.json')) {
          final fallback = primary.replace(
            path: primary.path.replaceFirst(
              RegExp(r'/main/index\.json$'),
              '/main/catalog.json',
            ),
          );
          return fetch(fallback);
        }
        rethrow;
      }
    }, retry: (_, _) => null);

class PluginSourcesNotifier extends AsyncNotifier<List<PluginSource>> {
  var _builtinEnabled = true;

  @override
  Future<List<PluginSource>> build() async {
    // Flipping the switch only adds / drops the built-in entry; the custom
    // list is kept as is instead of being re-read from storage.
    ref.listen(pluginBuiltinSourceEnabledProvider, (_, next) {
      final enabled = next.value;
      if (enabled == null || enabled == _builtinEnabled) return;
      _builtinEnabled = enabled;
      final current = state.value;
      if (current != null) {
        state = AsyncData(
          _combine([
            for (final source in current)
              if (!source.builtIn) source.url,
          ]),
        );
      }
    });
    _builtinEnabled = await ref.read(pluginBuiltinSourceEnabledProvider.future);
    return _combine(await _loadCustom());
  }

  Future<List<String>> _loadCustom() async {
    try {
      return parsePluginSourceUrls(
        await core.getSetting(key: kPluginSourcesSettingKey),
      );
    } catch (_) {
      // Core may not be available in tests.
      return const [];
    }
  }

  /// The built-in URL is never kept as a custom source, even while the
  /// built-in catalog is switched off.
  List<PluginSource> _combine(List<String> custom) {
    final seen = <String>{defaultPluginSourceUrl};
    return [
      if (_builtinEnabled)
        PluginSource(url: defaultPluginSourceUrl, builtIn: true),
      for (final url in custom)
        if (seen.add(url)) PluginSource(url: url, builtIn: false),
    ];
  }

  /// Adds [raw] and returns false when it is invalid or already present.
  Future<bool> add(String raw) async {
    final url = normalizePluginSourceUrl(raw);
    if (url == null || url == defaultPluginSourceUrl) return false;
    final current = state.value ?? _combine(await _loadCustom());
    if (current.any((source) => source.url == url)) return false;
    final custom = [
      for (final source in current)
        if (!source.builtIn) source.url,
      url,
    ];
    await _save(custom);
    return true;
  }

  /// Removes a user-added source; the built-in source cannot be removed.
  Future<void> remove(String url) async {
    final current = state.value ?? _combine(await _loadCustom());
    final custom = [
      for (final source in current)
        if (!source.builtIn && source.url != url) source.url,
    ];
    await _save(custom);
  }

  Future<void> reload() async =>
      state = AsyncData(_combine(await _loadCustom()));

  Future<void> _save(List<String> custom) async {
    try {
      await core.setSetting(
        key: kPluginSourcesSettingKey,
        value: jsonEncode(custom),
      );
    } catch (_) {
      // Keep the in-memory list usable even when settings are unavailable.
    }
    state = AsyncData(_combine(custom));
  }
}
