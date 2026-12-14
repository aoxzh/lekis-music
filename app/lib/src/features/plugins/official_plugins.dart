import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../../bridge/core_api.dart' as core;

/// Official "视频播放" compatibility plugin bundled with the app.
const officialVideoPluginId = 'dev.lekis.video-playback';

/// Official "Internet Archive 开放音频" public-domain / CC audio source plugin.
const officialOpenArchivePluginId = 'dev.lekis.open-archive';

class _BundledOfficialPlugin {
  const _BundledOfficialPlugin({
    required this.id,
    required this.assetRoot,
    required this.entries,
  });

  final String id;
  final String assetRoot;
  final List<String> entries;
}

const _bundledOfficialPlugins = <_BundledOfficialPlugin>[
  _BundledOfficialPlugin(
    id: officialVideoPluginId,
    assetRoot: 'assets/plugins/video-playback',
    entries: ['plugin.json', 'index.js'],
  ),
  _BundledOfficialPlugin(
    id: officialOpenArchivePluginId,
    assetRoot: 'assets/plugins/open-archive',
    entries: [
      'plugin.json',
      'index.js',
      'locales/zh-CN.json',
      'locales/en.json',
    ],
  ),
];

/// Installs bundled official plugins once and enables them by default.
///
/// Existing installations (including a user-disabled one) are left untouched,
/// so each plugin's own switch keeps working after the first install.
Future<void> ensureOfficialPlugins() async {
  try {
    final installed = await core.plugins();
    final installedIds = {for (final plugin in installed) plugin.id};
    final temp = await getTemporaryDirectory();

    for (final spec in _bundledOfficialPlugins) {
      if (installedIds.contains(spec.id)) continue;
      await _installBundledPlugin(temp, spec);
    }
  } catch (error, stack) {
    debugPrint('official plugin install failed: $error\n$stack');
  }
}

Future<void> _installBundledPlugin(
  Directory temp,
  _BundledOfficialPlugin spec,
) async {
  Directory? staging;
  try {
    staging = Directory(
      '${temp.path}${Platform.pathSeparator}lekis-official-${spec.id}',
    );
    if (await staging.exists()) await staging.delete(recursive: true);
    await staging.create(recursive: true);
    for (final relPath in spec.entries) {
      final content = await rootBundle.loadString('${spec.assetRoot}/$relPath');
      final targetPath =
          '${staging.path}${Platform.pathSeparator}${relPath.replaceAll('/', Platform.pathSeparator)}';
      final file = File(targetPath);
      await file.parent.create(recursive: true);
      await file.writeAsString(content);
    }
    await core.installPluginFromPath(path: staging.path);
    await core.setPluginEnabled(pluginId: spec.id, enabled: true);
  } catch (error, stack) {
    debugPrint('official plugin ${spec.id} install failed: $error\n$stack');
  } finally {
    try {
      if (staging != null && await staging.exists()) {
        await staging.delete(recursive: true);
      }
    } catch (_) {
      // A stale temp directory is harmless; the next run removes it.
    }
  }
}
