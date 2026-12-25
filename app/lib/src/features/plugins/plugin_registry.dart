import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'plugin_download.dart';

const pluginRegistryUrl = String.fromEnvironment(
  'LEKIS_PLUGIN_REGISTRY_URL',
  defaultValue: 'https://raw.githubusercontent.com/hal-pixel/lekis-plugin-registry/main/catalog.json',
);

final pluginRegistryProvider = FutureProvider.autoDispose<List<RegistryPlugin>>(
  (ref) => readPluginResource(
    Uri.parse(pluginRegistryUrl),
    byteLimit: 1024 * 1024,
    read: (uri, chunks) async =>
        parsePluginRegistry(await utf8.decoder.bind(chunks).join(), uri),
  ),
  retry: (_, _) => null,
);

enum RegistryEntryKind { packageZip, ruleJson }

class RegistryPlugin {
  const RegistryPlugin({
    required this.id,
    required this.name,
    required this.description,
    required this.version,
    this.package,
    this.sha256,
    this.kind = RegistryEntryKind.packageZip,
    this.inlineRuleJson,
    this.author,
    this.network = const [],
    this.capabilities = const [],
  });

  final String id;
  final String name;
  final String description;
  final String version;
  final Uri? package;
  final String? sha256;
  final RegistryEntryKind kind;
  final String? inlineRuleJson;
  final String? author;
  final List<String> network;
  final List<String> capabilities;

  bool get isRule => kind == RegistryEntryKind.ruleJson;

  /// Whether this entry installs a third-party online media source.
  bool get providesSource =>
      isRule ||
      capabilities.any((c) => c.toLowerCase() == 'source') ||
      capabilities.isEmpty;

  factory RegistryPlugin.fromJson(
    Object? entry,
    Uri catalog, {
    bool allowLooseRule = false,
  }) {
    if (entry is! Map<String, dynamic>) {
      throw const FormatException('Expected a plugin entry');
    }
    String field(String key, {String? fallback}) {
      final value = entry[key];
      if (value is String &&
          (key == 'description' || value.trim().isNotEmpty)) {
        return value.trim();
      }
      if (fallback != null) return fallback;
      throw FormatException('Invalid plugin field: $key');
    }

    final rawRuntime = entry['runtime'] is String
        ? (entry['runtime'] as String).trim().toLowerCase()
        : null;
    final rawRule = entry['rule'];
    final rawRuleUrl = entry['ruleUrl'] is String
        ? (entry['ruleUrl'] as String).trim()
        : (rawRule is String ? rawRule.trim() : null);
    final rawPackage = entry['package'] is String
        ? (entry['package'] as String).trim()
        : null;

    final inlineRule = rawRule is Map<String, dynamic>
        ? jsonEncode(rawRule)
        : null;
    final rawUrl = rawRuleUrl ?? rawPackage;
    final looksJson =
        rawUrl != null &&
        rawUrl.split('?').first.toLowerCase().endsWith('.json');
    final isRule =
        rawRuntime == 'rule' ||
        rawRuleUrl != null ||
        inlineRule != null ||
        looksJson ||
        (allowLooseRule && rawRuntime == null && rawPackage == null);

    Uri? packageUri;
    if (rawUrl != null && rawUrl.isNotEmpty) {
      packageUri = pluginPackageUri(catalog.resolve(rawUrl).toString());
      if (packageUri == null) {
        throw const FormatException('Expected an HTTPS package URL');
      }
    } else if (inlineRule == null) {
      throw const FormatException('Invalid plugin field: package');
    }

    String? hash;
    final rawHash = entry['sha256'];
    if (rawHash is String && rawHash.trim().isNotEmpty) {
      final normalized = rawHash.trim().toLowerCase();
      if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(normalized)) {
        throw const FormatException('Invalid plugin SHA-256');
      }
      hash = normalized;
    } else if (!isRule) {
      throw const FormatException('Invalid plugin SHA-256');
    }

    final network = <String>[];
    final rawNetwork = entry['network'];
    if (rawNetwork is List) {
      for (final item in rawNetwork) {
        if (item is String && item.trim().isNotEmpty) {
          network.add(item.trim());
        }
      }
    }

    final capabilities = <String>[];
    final rawCaps = entry['capabilities'];
    if (rawCaps is List) {
      for (final item in rawCaps) {
        if (item is String && item.trim().isNotEmpty) {
          capabilities.add(item.trim().toLowerCase());
        }
      }
    }

    return RegistryPlugin(
      id: field('id'),
      name: field('name'),
      description: field('description', fallback: allowLooseRule ? '' : null),
      version: field('version', fallback: allowLooseRule ? '1.0.0' : null),
      package: packageUri,
      sha256: hash,
      kind: isRule ? RegistryEntryKind.ruleJson : RegistryEntryKind.packageZip,
      inlineRuleJson: inlineRule,
      author:
          entry['author'] is String &&
              (entry['author'] as String).trim().isNotEmpty
          ? (entry['author'] as String).trim()
          : null,
      network: network,
      capabilities: capabilities,
    );
  }
}

List<RegistryPlugin> parsePluginRegistry(String json, Uri catalog) {
  final document = jsonDecode(json);
  final List<dynamic> entries;
  final bool allowLooseRule;
  if (document case {'version': int version, 'plugins': List list}
      when version == 1) {
    entries = list;
    allowLooseRule = false;
  } else if (document is List) {
    // 兼容类 Kazumi 风格的扁平规则仓库 index.json 数组。
    entries = document;
    allowLooseRule = true;
  } else {
    throw const FormatException('Unsupported plugin registry');
  }

  final ids = <String>{};
  final plugins = <RegistryPlugin>[];
  for (final entry in entries) {
    final plugin = RegistryPlugin.fromJson(
      entry,
      catalog,
      allowLooseRule: allowLooseRule,
    );
    if (!ids.add(plugin.id)) {
      throw FormatException('Duplicate plugin ID: ${plugin.id}');
    }
    plugins.add(plugin);
  }
  return plugins;
}
