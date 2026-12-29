// VLC-style proactive local music discovery & auto-scan.
//
// Discovers standard OS music folders (Desktop Music / OneDrive Music /
// Downloads with audio; Android Music / Download / popular Chinese music app
// download folders), skips directories already covered by existing local
// sources, adds newly discovered folders as local sources, and starts scanning
// newly added and existing enabled local sources.

import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../bridge/core_api.dart' as core;
import '../../bridge/dto.dart';
import '../../l10n/app_l10n.dart';
import '../settings/settings_providers.dart';
import 'common.dart';
import 'local_folder_access.dart';
import 'sources_providers.dart';
import 'strings.dart';

/// Audio file extensions recognized when probing local directories or opening
/// external audio files from the OS.
const Set<String> kSupportedAudioExtensions = {
  'mp3',
  'flac',
  'm4a',
  'aac',
  'wav',
  'ogg',
  'opus',
  'aiff',
  'aif',
  'ape',
  'wv',
  'tta',
  'dsf',
  'dff',
  'wma',
  'mka',
  'caf',
  'm4b',
  'mpc',
  'mp2',
  'spx',
};

/// Returns `true` if [path] ends with a supported audio file extension.
bool isSupportedAudioPath(String path) {
  final cleaned = path.trim();
  final dot = cleaned.lastIndexOf('.');
  if (dot < 0 || dot == cleaned.length - 1) return false;
  // Ensure the dot is in the filename, not a parent directory.
  final slash = cleaned.lastIndexOf('/');
  final backslash = cleaned.lastIndexOf('\\');
  if (dot < slash || dot < backslash) return false;
  final ext = cleaned.substring(dot + 1).toLowerCase();
  return kSupportedAudioExtensions.contains(ext);
}

@immutable
class DiscoveredMusicDir {
  const DiscoveredMusicDir({required this.path, required this.displayName});

  final String path;
  final String displayName;

  @override
  bool operator ==(Object other) =>
      other is DiscoveredMusicDir &&
      other.path == path &&
      other.displayName == displayName;

  @override
  int get hashCode => Object.hash(path, displayName);

  @override
  String toString() => 'DiscoveredMusicDir($displayName: $path)';
}

@immutable
class LocalAutoScanResult {
  const LocalAutoScanResult({
    this.addedDirectories = const [],
    this.rescannedExisting = 0,
    this.permissionDenied = false,
  });

  final List<DiscoveredMusicDir> addedDirectories;
  final int rescannedExisting;
  final bool permissionDenied;

  int get addedCount => addedDirectories.length;
  int get totalScanned => addedCount + rescannedExisting;
}

/// Normalizes a filesystem path for prefix / equality comparisons.
@visibleForTesting
String normalizeLocalDirPath(String raw, {required bool caseInsensitive}) {
  var p = raw.trim().replaceAll('\\', '/');
  while (p.length > 1 && p.endsWith('/')) {
    if (p.length == 3 && p[1] == ':') break; // Keep Windows drive root `C:/`.
    p = p.substring(0, p.length - 1);
  }
  return caseInsensitive ? p.toLowerCase() : p;
}

/// Returns `true` if [candidate] is identical to or nested inside [existing].
@visibleForTesting
bool isPathCoveredBy(
  String candidate,
  String existing, {
  required bool caseInsensitive,
}) {
  final c = normalizeLocalDirPath(candidate, caseInsensitive: caseInsensitive);
  final e = normalizeLocalDirPath(existing, caseInsensitive: caseInsensitive);
  if (c.isEmpty || e.isEmpty) return false;
  if (c == e) return true;
  final prefix = e.endsWith('/') ? e : '$e/';
  return c.startsWith(prefix);
}

/// Parses `XDG_MUSIC_DIR` from a Linux `~/.config/user-dirs.dirs` file.
@visibleForTesting
String? parseXdgMusicDir(String content, {required String home}) {
  final match = RegExp(
    r'^\s*XDG_MUSIC_DIR\s*=\s*"([^"]+)"',
    multiLine: true,
  ).firstMatch(content);
  if (match == null) return null;
  var value = match.group(1)?.trim() ?? '';
  if (value.isEmpty) return null;
  if (value.startsWith(r'$HOME/')) {
    value = '$home/${value.substring(6)}';
  } else if (value == r'$HOME') {
    value = home;
  }
  return value;
}

/// Builds the ordered list of standard local music directories for [osName].
@visibleForTesting
List<DiscoveredMusicDir> candidateMusicDirsForPlatform({
  required String osName,
  required Map<String, String> environment,
  String? xdgUserDirsContent,
  bool zhLabels = true,
  String? localeTag,
}) {
  final raw = <DiscoveredMusicDir>[];
  String label(
    String zh,
    String en, {
    required String zhTw,
    required String ja,
  }) {
    if (localeTag != null) {
      return switch (localeTag) {
        'ja-JP' => ja,
        'en-US' => en,
        'zh-TW' => zhTw,
        _ => zh,
      };
    }
    return zhLabels ? zh : en;
  }

  void addCandidate(String? path, String name) {
    final trimmed = path?.trim() ?? '';
    if (trimmed.isEmpty) return;
    raw.add(DiscoveredMusicDir(path: trimmed, displayName: name));
  }

  switch (osName) {
    case 'windows':
      final profile = environment['USERPROFILE'] ?? '';
      if (profile.isNotEmpty) {
        addCandidate(
          '$profile\\Music',
          label('本机音乐', 'Local Music', zhTw: '本機音樂', ja: 'ローカル音楽'),
        );
      }
      final oneDrive =
          environment['OneDrive'] ?? environment['OneDriveConsumer'] ?? '';
      if (oneDrive.isNotEmpty) {
        addCandidate(
          '$oneDrive\\Music',
          label(
            'OneDrive 音乐',
            'OneDrive Music',
            zhTw: 'OneDrive 音樂',
            ja: 'OneDrive ミュージック',
          ),
        );
      }
      if (profile.isNotEmpty) {
        addCandidate(
          '$profile\\Downloads',
          label('下载中的音乐', 'Downloads', zhTw: '下載中的音樂', ja: 'ダウンロード'),
        );
      }
    case 'macos':
      final home = environment['HOME'] ?? '';
      if (home.isNotEmpty) {
        addCandidate(
          '$home/Music',
          label('本机音乐', 'Local Music', zhTw: '本機音樂', ja: 'ローカル音楽'),
        );
        addCandidate(
          '$home/Downloads',
          label('下载中的音乐', 'Downloads', zhTw: '下載中的音樂', ja: 'ダウンロード'),
        );
      }
    case 'linux':
      final home = environment['HOME'] ?? '';
      if (home.isNotEmpty) {
        final xdgDir = xdgUserDirsContent != null
            ? parseXdgMusicDir(xdgUserDirsContent, home: home)
            : null;
        addCandidate(
          xdgDir ?? '$home/Music',
          label('本机音乐', 'Local Music', zhTw: '本機音樂', ja: 'ローカル音楽'),
        );
        addCandidate(
          '$home/Downloads',
          label('下载中的音乐', 'Downloads', zhTw: '下載中的音樂', ja: 'ダウンロード'),
        );
      }
    case 'android':
      const root = '/storage/emulated/0';
      addCandidate(
        '$root/Music',
        label('本机音乐', 'Local Music', zhTw: '本機音樂', ja: 'ローカル音楽'),
      );
      addCandidate(
        '$root/Audio',
        label('本机音频', 'Local Audio', zhTw: '本機音訊', ja: 'ローカルオーディオ'),
      );
      addCandidate(
        '$root/Download',
        label('下载中的音乐', 'Downloads', zhTw: '下載中的音樂', ja: 'ダウンロード'),
      );
      addCandidate(
        '$root/netease/cloudmusic/Music',
        label(
          '网易云本地音乐',
          'NetEase Local Music',
          zhTw: '網易雲本機音樂',
          ja: 'NetEase ローカル音楽',
        ),
      );
      addCandidate(
        '$root/qqmusic/song',
        label(
          'QQ 音乐本地',
          'QQ Music Local',
          zhTw: 'QQ 音樂本機',
          ja: 'QQ Music ローカル',
        ),
      );
      addCandidate(
        '$root/KGMusic/download',
        label(
          '酷狗本地音乐',
          'Kugou Local Music',
          zhTw: '酷狗本機音樂',
          ja: 'KuGou ローカル音楽',
        ),
      );
      addCandidate(
        '$root/KuwoMusic/music',
        label('酷我本地音乐', 'Kuwo Local Music', zhTw: '酷我本機音樂', ja: 'KuWo ローカル音楽'),
      );
      addCandidate(
        '$root/MIUI/music/mp3',
        label(
          '小米音乐本地',
          'Xiaomi Music Local',
          zhTw: '小米音樂本機',
          ja: 'Xiaomi ローカル音楽',
        ),
      );
      addCandidate(
        '$root/Huawei/Music',
        label(
          '华为音乐本地',
          'Huawei Music Local',
          zhTw: '華為音樂本機',
          ja: 'Huawei ローカル音楽',
        ),
      );
  }
  return raw;
}

/// Discovers local directories that exist, contain at least one audio file,
/// and are not already covered by [existingLocalRoots].
@visibleForTesting
List<DiscoveredMusicDir> discoverNewLocalMusicDirs({
  required String osName,
  required Map<String, String> environment,
  required Iterable<String> existingLocalRoots,
  required bool Function(String path) dirExists,
  required bool Function(String path) containsAudio,
  String? xdgUserDirsContent,
  bool zhLabels = true,
  String? localeTag,
}) {
  final caseInsensitive = osName == 'windows';
  final covered = existingLocalRoots.toList();
  final candidates = candidateMusicDirsForPlatform(
    osName: osName,
    environment: environment,
    xdgUserDirsContent: xdgUserDirsContent,
    zhLabels: zhLabels,
    localeTag: localeTag,
  );

  final discovered = <DiscoveredMusicDir>[];
  for (final candidate in candidates) {
    final alreadyCovered = covered.any(
      (root) => isPathCoveredBy(
        candidate.path,
        root,
        caseInsensitive: caseInsensitive,
      ),
    );
    if (alreadyCovered) continue;
    if (!dirExists(candidate.path)) continue;
    if (!containsAudio(candidate.path)) continue;
    discovered.add(candidate);
    covered.add(candidate.path);
  }
  return discovered;
}

/// Shallowly checks whether [dirPath] contains at least one supported audio
/// file without walking unbounded directory trees.
@visibleForTesting
bool directoryContainsAudioSync(
  String dirPath, {
  int maxDepth = 4,
  int maxEntriesVisited = 600,
}) {
  final root = Directory(dirPath);
  if (!root.existsSync()) return false;
  var visited = 0;
  final queue = <(Directory, int)>[(root, 0)];
  while (queue.isNotEmpty && visited < maxEntriesVisited) {
    final (dir, depth) = queue.removeAt(0);
    List<FileSystemEntity> entries;
    try {
      entries = dir.listSync(followLinks: false);
    } catch (_) {
      continue;
    }
    for (final entity in entries) {
      visited++;
      if (visited > maxEntriesVisited) return false;
      final name = entity.path
          .replaceAll('\\', '/')
          .split('/')
          .where((s) => s.isNotEmpty)
          .lastOrNull;
      if (name != null && name.startsWith('.')) continue;
      if (entity is File) {
        if (isSupportedAudioPath(entity.path)) return true;
      } else if (entity is Directory && depth < maxDepth) {
        queue.add((entity, depth + 1));
      }
    }
  }
  return false;
}

List<DiscoveredMusicDir> _probeLocalDirsOnHost({
  required String osName,
  required Map<String, String> environment,
  required List<String> existingRoots,
  required String localeTag,
}) {
  String? xdgContent;
  if (osName == 'linux') {
    final home = environment['HOME'] ?? '';
    final cfgHome = (environment['XDG_CONFIG_HOME'] ?? '').trim();
    final cfgPath = cfgHome.isNotEmpty
        ? '$cfgHome/user-dirs.dirs'
        : '$home/.config/user-dirs.dirs';
    try {
      final file = File(cfgPath);
      if (file.existsSync()) xdgContent = file.readAsStringSync();
    } catch (_) {}
  }
  return discoverNewLocalMusicDirs(
    osName: osName,
    environment: environment,
    existingLocalRoots: existingRoots,
    dirExists: (p) {
      try {
        return Directory(p).existsSync();
      } catch (_) {
        return false;
      }
    },
    containsAudio: directoryContainsAudioSync,
    xdgUserDirsContent: xdgContent,
    localeTag: localeTag,
  );
}

bool _autoScanInFlight = false;

Future<bool> _hasSilentAndroidAudioPermission() async {
  if (!Platform.isAndroid) return true;
  try {
    if (await Permission.audio.isGranted || await Permission.audio.isLimited) {
      return true;
    }
    return await Permission.storage.isGranted;
  } catch (_) {
    return false;
  }
}

/// Core local auto-scan runner shared by startup background scan and
/// interactive one-tap scan.
Future<LocalAutoScanResult> _runLocalAutoScan({
  required bool interactive,
  required VoidCallback onSourcesChanged,
  void Function(int sourceId)? onMarkScanStarting,
}) async {
  if (kIsWeb || _autoScanInFlight) return const LocalAutoScanResult();
  _autoScanInFlight = true;
  try {
    if (Platform.isAndroid) {
      final permitted = interactive
          ? await ensureAudioPermission()
          : await _hasSilentAndroidAudioPermission();
      if (!permitted) {
        return const LocalAutoScanResult(permissionDenied: true);
      }
    }

    final existingSources = await core.listSources();
    final existingLocalRoots = <String>[];
    final existingEnabledLocalIds = <int>[];
    for (final src in existingSources) {
      if (src.kind != SourceKindDto.local) continue;
      final root = src.rootPath.trim();
      if (root.isNotEmpty) {
        existingLocalRoots.add(root);
      } else if (src.addresses.isNotEmpty) {
        existingLocalRoots.add(src.addresses.first.trim());
      }
      if (src.enabled && src.id != null) {
        existingEnabledLocalIds.add(src.id!);
      }
    }

    final osName = Platform.operatingSystem;
    final env = Map<String, String>.from(Platform.environment);
    final localeTag = L10n.activeLocaleTag;

    final discovered = await Isolate.run(
      () => _probeLocalDirsOnHost(
        osName: osName,
        environment: env,
        existingRoots: existingLocalRoots,
        localeTag: localeTag,
      ),
    );

    final addedDirs = <DiscoveredMusicDir>[];
    final scanIds = <int>[];
    for (final dir in discovered) {
      try {
        final id = await core.addSource(
          source: SourceConfigDto(
            kind: SourceKindDto.local,
            name: dir.displayName,
            addresses: [dir.path],
            rootPath: dir.path,
            options: const {},
            enabled: true,
          ),
        );
        addedDirs.add(dir);
        scanIds.add(id);
      } catch (_) {}
    }

    if (addedDirs.isNotEmpty) {
      onSourcesChanged();
    }

    // Trigger incremental scans on newly added AND existing enabled local dirs.
    var rescannedExisting = 0;
    for (final id in scanIds) {
      onMarkScanStarting?.call(id);
      unawaited(core.startScan(sourceId: id).catchError((Object _) {}));
    }
    for (final id in existingEnabledLocalIds) {
      onMarkScanStarting?.call(id);
      unawaited(core.startScan(sourceId: id).catchError((Object _) {}));
      rescannedExisting++;
    }

    return LocalAutoScanResult(
      addedDirectories: addedDirs,
      rescannedExisting: rescannedExisting,
    );
  } finally {
    _autoScanInFlight = false;
  }
}

/// Schedules VLC-style proactive local music auto-discovery & incremental scan
/// shortly after app startup if `SettingKeys.autoScanLocalMusic` is enabled.
void scheduleProactiveLocalScan(ProviderContainer container) {
  if (kIsWeb) return;
  unawaited(
    Future<void>.delayed(const Duration(milliseconds: 1400), () async {
      try {
        final setting = await core.getSetting(
          key: SettingKeys.autoScanLocalMusic,
        );
        if (setting == 'false') return;
        await _runLocalAutoScan(
          interactive: false,
          onSourcesChanged: () => container.invalidate(sourcesProvider),
          onMarkScanStarting: (id) => container
              .read(sourceRuntimeProvider.notifier)
              .markScanStarting(id),
        );
      } catch (_) {}
    }),
  );
}

/// Runs an interactive one-tap local music discovery & scan with user feedback.
Future<LocalAutoScanResult> runInteractiveLocalAutoScan(
  BuildContext context,
  WidgetRef ref,
) async {
  final container = ProviderScope.containerOf(context, listen: false);
  try {
    final result = await _runLocalAutoScan(
      interactive: true,
      onSourcesChanged: () => container.invalidate(sourcesProvider),
      onMarkScanStarting: (id) =>
          container.read(sourceRuntimeProvider.notifier).markScanStarting(id),
    );
    if (!context.mounted) return result;
    final l10n = context.l10n;
    if (result.permissionDenied) {
      showFeatureSnack(context, SourcesStrings.audioPermissionDenied);
    } else if (result.addedCount > 0 && result.rescannedExisting > 0) {
      showFeatureSnack(
        context,
        l10n.arb.sourcesFoundLocalMusicFolderS(
          result.addedCount,
          result.rescannedExisting,
        ),
      );
    } else if (result.addedCount > 0) {
      showFeatureSnack(
        context,
        l10n.arb.sourcesFoundLocalMusicFolderS2(result.addedCount),
      );
    } else if (result.rescannedExisting > 0) {
      showFeatureSnack(
        context,
        l10n.arb.sourcesStartedScanningLocalMusicFolder(
          result.rescannedExisting,
        ),
      );
    } else {
      showFeatureSnack(context, l10n.arb.sourcesNoAudioFilesFoundIn);
    }
    return result;
  } catch (e) {
    if (context.mounted) showFeatureSnack(context, describeCoreError(e));
    return const LocalAutoScanResult();
  }
}

/// Reusable button to trigger VLC-style proactive local music auto-scan.
class AutoScanLocalMusicButton extends ConsumerStatefulWidget {
  const AutoScanLocalMusicButton({super.key, this.filled = false});

  final bool filled;

  @override
  ConsumerState<AutoScanLocalMusicButton> createState() =>
      _AutoScanLocalMusicButtonState();
}

class _AutoScanLocalMusicButtonState
    extends ConsumerState<AutoScanLocalMusicButton> {
  bool _scanning = false;

  Future<void> _onTap() async {
    if (_scanning) return;
    setState(() => _scanning = true);
    try {
      await runInteractiveLocalAutoScan(context, ref);
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final label = Text(
      _scanning
          ? l10n.arb.sourcesScanningLocalMusic
          : l10n.arb.sourcesAutoScanLocalMusic,
    );
    final icon = _scanning
        ? const SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : const Icon(Icons.radar_rounded);
    return widget.filled
        ? FilledButton.tonalIcon(
            onPressed: _scanning ? null : _onTap,
            icon: icon,
            label: label,
          )
        : OutlinedButton.icon(
            onPressed: _scanning ? null : _onTap,
            icon: icon,
            label: label,
          );
  }
}
