// Default audio player registration & external Open-With file playback
// (Windows, Android, macOS, Linux).
//
// Handles:
// 1. Cold-start audio file arguments passed to `main(List<String> args)`
//    on Windows / Linux / macOS.
// 2. Native `dev.lekis/open_audio` events:
//    - Windows: secondary-instance Explorer Open-With paths via WM_COPYDATA
//    - Android: ACTION_VIEW / ACTION_SEND content:// & file:// audio intents
//    - macOS: NSApplicationDelegate.application(_:open:) URLs
// 3. In-app "Set as Default Audio Player" registration & OS settings launch.

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';

import '../app.dart';
import '../bridge/core_api.dart' as core;
import '../features/sources/common.dart'
    show describeCoreError, showFeatureSnack;
import '../features/sources/local_auto_scanner.dart' show isSupportedAudioPath;
import '../l10n/app_l10n.dart';
import '../widgets/adaptive_panel.dart';
import 'android_media_session.dart' show playFromMediaSearch;

const _openAudioChannel = MethodChannel('dev.lekis/open_audio');

/// Linux desktop MIME types registered when setting Lekis as default player.
const List<String> kLinuxAudioMimeTypes = [
  'audio/mpeg',
  'audio/mp3',
  'audio/flac',
  'audio/x-flac',
  'audio/mp4',
  'audio/x-m4a',
  'audio/aac',
  'audio/wav',
  'audio/x-wav',
  'audio/ogg',
  'audio/opus',
  'audio/aiff',
  'audio/x-aiff',
  'audio/x-ape',
  'audio/x-wavpack',
  'audio/x-tta',
  'audio/x-dsf',
  'audio/x-dff',
  'audio/x-ms-wma',
  'audio/x-matroska',
  'audio/x-caf',
];

List<String> _coldStartArgs = const [];
bool _externalOpenInitialized = false;
bool _playingExternal = false;

/// Captures CLI launch arguments from `main(List<String> args)` before UI init.
void captureLaunchArguments(List<String> args) {
  _coldStartArgs = List<String>.unmodifiable(args);
}

/// Extracts normalized local audio file paths from OS command-line arguments
/// or `file://` URIs, filtering out flags and non-audio paths.
@visibleForTesting
List<String> parseExternalAudioArgs(
  Iterable<String> args, {
  bool Function(String path)? fileExists,
}) {
  final out = <String>[];
  final seen = <String>{};
  for (final raw in args) {
    var token = raw.trim();
    if (token.isEmpty) continue;
    if ((token.startsWith('"') && token.endsWith('"')) ||
        (token.startsWith("'") && token.endsWith("'"))) {
      if (token.length >= 2) {
        token = token.substring(1, token.length - 1).trim();
      }
    }
    if (token.isEmpty || token.startsWith('-')) continue;
    if (token.toLowerCase().startsWith('file://')) {
      try {
        final uri = Uri.parse(token);
        final looksWindowsDrive = RegExp(r'^/[A-Za-z]:/').hasMatch(uri.path);
        final looksUnc = uri.host.isNotEmpty;
        token = uri.toFilePath(windows: looksWindowsDrive || looksUnc);
      } catch (_) {
        continue;
      }
    }
    if (!isSupportedAudioPath(token)) continue;
    if (fileExists != null && !fileExists(token)) continue;
    if (seen.add(token)) out.add(token);
  }
  return out;
}

/// Initializes native open-audio callbacks and plays any cold-start audio
/// files passed by the OS when Lekis was launched via Open-With / double-click.
Future<void> initExternalAudioOpenHandling() async {
  if (kIsWeb || _externalOpenInitialized) return;
  _externalOpenInitialized = true;

  _openAudioChannel.setMethodCallHandler((call) async {
    if (call.method == 'onOpenAudioFiles') {
      final raw = call.arguments;
      if (raw is! List) return null;
      final paths = parseExternalAudioArgs(
        raw.whereType<String>(),
        fileExists: _existsFileSafe,
      );
      if (paths.isNotEmpty) {
        unawaited(_playExternalAudioPaths(paths));
      }
      return null;
    }
    if (call.method == 'onPlayFromSearch') {
      _dispatchVoiceSearchPayload(call.arguments);
      return null;
    }
    return null;
  });

  final initial = <String>[];
  initial.addAll(
    parseExternalAudioArgs(_coldStartArgs, fileExists: _existsFileSafe),
  );
  _coldStartArgs = const [];

  try {
    final nativeInitial = await _openAudioChannel.invokeListMethod<String>(
      'getInitialFiles',
    );
    if (nativeInitial != null && nativeInitial.isNotEmpty) {
      for (final p in parseExternalAudioArgs(
        nativeInitial,
        fileExists: _existsFileSafe,
      )) {
        if (!initial.contains(p)) initial.add(p);
      }
    }
  } on MissingPluginException {
    // Unit-test binding or runner without native open-audio channel.
  } catch (_) {}

  if (initial.isNotEmpty) {
    await _playExternalAudioPaths(initial);
  } else if (Platform.isAndroid) {
    try {
      final initialSearch = await _openAudioChannel.invokeMethod<dynamic>(
        'getInitialSearchQuery',
      );
      if (initialSearch != null) {
        _dispatchVoiceSearchPayload(initialSearch);
      }
    } on MissingPluginException {
      // Unit-test binding.
    } catch (_) {}
  }
}

void _dispatchVoiceSearchPayload(dynamic payload) {
  if (payload is String) {
    unawaited(playFromMediaSearch(payload));
    return;
  }
  if (payload is Map) {
    final extras = <String, dynamic>{};
    for (final entry in payload.entries) {
      if (entry.key is String && entry.value != null) {
        extras[entry.key as String] = entry.value;
      }
    }
    final query = (extras['query'] as String?) ?? '';
    unawaited(playFromMediaSearch(query, extras: extras));
  }
}

bool _existsFileSafe(String path) {
  try {
    return File(path).existsSync();
  } catch (_) {
    return false;
  }
}

Future<void> _playExternalAudioPaths(List<String> paths) async {
  if (paths.isEmpty || _playingExternal) return;
  _playingExternal = true;
  try {
    final count = await core.playLocalFiles(paths: paths);
    final messenger = LekisApp.messengerKey.currentState;
    if (messenger != null && count > 0) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              L10n.tr(
                '已开始播放 $count 首外部音频',
                'Playing $count external audio track(s)',
              ),
            ),
          ),
        );
    }
  } catch (e) {
    final messenger = LekisApp.messengerKey.currentState;
    if (messenger != null) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(describeCoreError(e))));
    }
  } finally {
    _playingExternal = false;
  }
}

/// Registers Lekis Music as an audio file handler and guides the user to
/// select Lekis Music as the OS default music player for MP3 / FLAC / WAV etc.
Future<void> setAsDefaultAudioPlayer(BuildContext context) async {
  final l10n = context.l10n;
  if (kIsWeb) return;

  if (Platform.isWindows) {
    try {
      final registered =
          await _openAudioChannel.invokeMethod<bool>(
            'registerAudioAssociations',
          ) ??
          false;
      final opened =
          await _openAudioChannel.invokeMethod<bool>(
            'openDefaultAppsSettings',
          ) ??
          false;
      if (!context.mounted) return;
      if (registered && opened) {
        showFeatureSnack(
          context,
          l10n.pick(
            '已注册 MP3 / FLAC / M4A / WAV 等 17 种音频格式，请在打开的 Windows「默认应用」中选择月兔音乐',
            'Registered 17 audio formats (MP3, FLAC, M4A, WAV, etc.) — pick Lekis Music in Windows Default Apps',
          ),
        );
      } else if (registered) {
        showFeatureSnack(
          context,
          l10n.pick(
            '已注册音频格式，请前往 Windows「设置 → 应用 → 默认应用」选择月兔音乐',
            'Audio formats registered — open Windows Settings › Apps › Default apps to select Lekis Music',
          ),
        );
      } else {
        showFeatureSnack(
          context,
          l10n.pick(
            '注册系统文件关联失败，请重试或使用安装包安装月兔音乐',
            'Failed to register file associations — retry or use the installer',
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        showFeatureSnack(
          context,
          l10n.pick('无法打开默认应用设置：$e', 'Could not open Default Apps: $e'),
        );
      }
    }
    return;
  }

  if (Platform.isLinux) {
    try {
      final res = await Process.run('xdg-mime', [
        'default',
        'dev.lekis.lekis.desktop',
        ...kLinuxAudioMimeTypes,
      ]);
      if (!context.mounted) return;
      if (res.exitCode == 0) {
        showFeatureSnack(
          context,
          l10n.pick(
            '已将月兔音乐设为 MP3 / FLAC / WAV / OGG 等格式的默认音乐播放器',
            'Set Lekis Music as the default player for MP3, FLAC, WAV, OGG, and more',
          ),
        );
      } else {
        showFeatureSnack(
          context,
          l10n.pick(
            '设置失败（xdg-mime 返回 ${res.exitCode}），请确认已安装桌面入口文件',
            'xdg-mime exited with ${res.exitCode} — check that dev.lekis.lekis.desktop is installed',
          ),
        );
      }
    } catch (_) {
      if (context.mounted) {
        showFeatureSnack(
          context,
          l10n.pick(
            '未找到 xdg-mime 命令，请在桌面环境的「默认应用」中手动选择月兔音乐',
            'xdg-mime not found — select Lekis Music in your desktop environment Default Applications',
          ),
        );
      }
    }
    return;
  }

  if (Platform.isAndroid) {
    final openSettings = await showLekisPanel<bool>(
      context,
      builder: (dialog) => LekisPanel(
        title: l10n.pick('设为默认音乐播放器', 'Set as Default Music Player'),
        body: Text(
          l10n.pick(
            '月兔音乐已支持直接打开 MP3、FLAC、M4A、WAV、OGG、OPUS 等本地音频文件。\n\n'
                '1. 在系统文件管理器中点按任意音频文件，选择「月兔音乐」并勾选「始终」即可设为默认。\n'
                '2. 若之前已指定其他播放器，可点击下方按钮前往系统应用设置中管理或清除「默认打开」。',
            'Lekis Music handles local MP3, FLAC, M4A, WAV, OGG, and OPUS files directly.\n\n'
                '1. Tap any audio file in your file manager and choose Lekis Music › Always.\n'
                '2. You can also manage or clear defaults in Android App Settings below.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: Text(l10n.pick('知道了', 'Got It')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialog).pop(true),
            child: Text(l10n.pick('打开应用设置', 'Open App Settings')),
          ),
        ],
      ),
    );
    if (openSettings == true) {
      var opened = false;
      try {
        opened =
            await _openAudioChannel.invokeMethod<bool>(
              'openDefaultAppsSettings',
            ) ??
            false;
      } catch (_) {}
      if (!opened) {
        await openAppSettings();
      }
    }
    return;
  }

  if (Platform.isMacOS) {
    await showLekisPanel<void>(
      context,
      builder: (dialog) => LekisPanel(
        title: l10n.pick('设为默认音乐播放器', 'Set as Default Music Player'),
        body: Text(
          l10n.pick(
            '月兔音乐已注册支持 MP3、FLAC、M4A、WAV、AIFF、OGG、OPUS 等音频格式。\n\n'
                '在访达（Finder）中右键任意音频文件 →「显示简介」→「打开方式」选择「月兔音乐」→ 点击「全部更改…」，即可设为系统默认播放器。',
            'Lekis Music is registered for MP3, FLAC, M4A, WAV, AIFF, OGG, and OPUS files.\n\n'
                'In Finder, right-click any audio file › Get Info › Open with › select Lekis Music › click Change All…',
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(dialog).pop(),
            child: Text(l10n.pick('知道了', 'Got It')),
          ),
        ],
      ),
    );
  }
}
