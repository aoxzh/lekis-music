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

/// Resets cold-start external-open state for unit tests.
@visibleForTesting
void resetExternalAudioOpenHandlingForTest() {
  _externalOpenInitialized = false;
  _playingExternal = false;
  _coldStartArgs = const [];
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
///
/// Returns `true` when cold-start external audio playback or voice search took
/// over playback so startup session restore can avoid briefly playing the old
/// saved queue first.
Future<bool> initExternalAudioOpenHandling() async {
  if (kIsWeb || _externalOpenInitialized) return false;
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
    return _playExternalAudioPaths(initial);
  } else if (Platform.isAndroid) {
    try {
      final initialSearch = await _openAudioChannel.invokeMethod<dynamic>(
        'getInitialSearchQuery',
      );
      if (initialSearch != null) {
        _dispatchVoiceSearchPayload(initialSearch);
        return true;
      }
    } on MissingPluginException {
      // Unit-test binding.
    } catch (_) {}
  }
  return false;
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

Future<bool> _playExternalAudioPaths(List<String> paths) async {
  if (paths.isEmpty || _playingExternal) return false;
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
                zhTw: '已開始播放 $count 首外部音訊',
                ja: '$count 件の外部オーディオを再生しています',
              ),
            ),
          ),
        );
    }
    return count > 0;
  } catch (e) {
    final messenger = LekisApp.messengerKey.currentState;
    if (messenger != null) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(describeCoreError(e))));
    }
    return false;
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
            zhTw: '已註冊 MP3 / FLAC / M4A / WAV 等 17 種音訊格式，請在開啟的 Windows「預設應用程式」中選擇月兔音樂',
            ja: 'MP3 / FLAC / M4A / WAV など 17 種類のオーディオ形式を登録しました。開いた Windows の「既定のアプリ」で Lekis Music を選択してください',
          ),
        );
      } else if (registered) {
        showFeatureSnack(
          context,
          l10n.pick(
            '已注册音频格式，请前往 Windows「设置 → 应用 → 默认应用」选择月兔音乐',
            'Audio formats registered — open Windows Settings › Apps › Default apps to select Lekis Music',
            zhTw: '已註冊音訊格式，請前往 Windows「設定 → 應用程式 → 預設應用程式」選擇月兔音樂',
            ja: 'オーディオ形式を登録しました。Windows の「設定 → アプリ → 既定のアプリ」で Lekis Music を選択してください',
          ),
        );
      } else {
        showFeatureSnack(
          context,
          l10n.pick(
            '注册系统文件关联失败，请重试或使用安装包安装月兔音乐',
            'Failed to register file associations — retry or use the installer',
            zhTw: '註冊系統檔案關聯失敗，請重試或使用安裝程式安裝月兔音樂',
            ja: 'ファイルの関連付けに失敗しました。再試行するかインストーラーを使用してください',
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        showFeatureSnack(
          context,
          l10n.pick(
            '无法打开默认应用设置：$e',
            'Could not open Default Apps: $e',
            zhTw: '無法開啟預設應用程式設定：$e',
            ja: '既定のアプリ設定を開けませんでした：$e',
          ),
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
            zhTw: '已將月兔音樂設為 MP3 / FLAC / WAV / OGG 等格式的預設音樂播放器',
            ja: 'MP3 / FLAC / WAV / OGG などの既定の音楽プレーヤーとして Lekis Music を設定しました',
          ),
        );
      } else {
        showFeatureSnack(
          context,
          l10n.pick(
            '设置失败（xdg-mime 返回 ${res.exitCode}），请确认已安装桌面入口文件',
            'xdg-mime exited with ${res.exitCode} — check that dev.lekis.lekis.desktop is installed',
            zhTw: '設定失敗（xdg-mime 回傳 ${res.exitCode}），請確認已安裝桌面項目檔案',
            ja: '設定に失敗しました（xdg-mime 終了コード ${res.exitCode}）。dev.lekis.lekis.desktop がインストールされているか確認してください',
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
            zhTw: '找不到 xdg-mime 指令，請在桌面環境的「預設應用程式」中手動選擇月兔音樂',
            ja: 'xdg-mime が見つかりません。デスクトップ環境の「既定のアプリ」で Lekis Music を選択してください',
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
        title: l10n.pick(
          '设为默认音乐播放器',
          'Set as Default Music Player',
          zhTw: '設為預設音樂播放器',
          ja: '既定の音楽プレーヤーに設定',
        ),
        body: Text(
          l10n.pick(
            '月兔音乐已支持直接打开 MP3、FLAC、M4A、WAV、OGG、OPUS 等本地音频文件。\n\n'
                '1. 在系统文件管理器中点按任意音频文件，选择「月兔音乐」并勾选「始终」即可设为默认。\n'
                '2. 若之前已指定其他播放器，可点击下方按钮前往系统应用设置中管理或清除「默认打开」。',
            'Lekis Music handles local MP3, FLAC, M4A, WAV, OGG, and OPUS files directly.\n\n'
                '1. Tap any audio file in your file manager and choose Lekis Music › Always.\n'
                '2. You can also manage or clear defaults in Android App Settings below.',
            zhTw:
                '月兔音樂已支援直接開啟 MP3、FLAC、M4A、WAV、OGG、OPUS 等本機音訊檔案。\n\n'
                '1. 在系統檔案管理員中點按任意音訊檔案，選擇「月兔音樂」並勾選「一律」即可設為預設。\n'
                '2. 若先前已指定其他播放器，可點選下方按鈕前往系統應用程式設定中管理或清除「預設開啟」。',
            ja:
                'Lekis Music はローカルの MP3、FLAC、M4A、WAV、OGG、OPUS ファイルを直接再生できます。\n\n'
                '1. ファイルマネージャーで任意のオーディオファイルをタップし、「Lekis Music」→「常に」を選択してください。\n'
                '2. 他のプレーヤーが設定済みの場合は、下のボタンからアプリ設定で既定の動作を管理・クリアできます。',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: Text(l10n.pick('知道了', 'Got It', zhTw: '知道了', ja: 'OK')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialog).pop(true),
            child: Text(
              l10n.pick(
                '打开应用设置',
                'Open App Settings',
                zhTw: '開啟應用程式設定',
                ja: 'アプリ設定を開く',
              ),
            ),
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
        title: l10n.pick(
          '设为默认音乐播放器',
          'Set as Default Music Player',
          zhTw: '設為預設音樂播放器',
          ja: '既定の音楽プレーヤーに設定',
        ),
        body: Text(
          l10n.pick(
            '月兔音乐已注册支持 MP3、FLAC、M4A、WAV、AIFF、OGG、OPUS 等音频格式。\n\n'
                '在访达（Finder）中右键任意音频文件 →「显示简介」→「打开方式」选择「月兔音乐」→ 点击「全部更改…」，即可设为系统默认播放器。',
            'Lekis Music is registered for MP3, FLAC, M4A, WAV, AIFF, OGG, and OPUS files.\n\n'
                'In Finder, right-click any audio file › Get Info › Open with › select Lekis Music › click Change All…',
            zhTw:
                '月兔音樂已註冊支援 MP3、FLAC、M4A、WAV、AIFF、OGG、OPUS 等音訊格式。\n\n'
                '在 Finder 中對任意音訊檔案按右鍵 →「取得資訊」→「打開檔案的應用程式」選擇「月兔音樂」→ 點選「全部更改…」，即可設為系統預設播放器。',
            ja:
                'Lekis Music は MP3、FLAC、M4A、WAV、AIFF、OGG、OPUS 形式に対応しています。\n\n'
                'Finder で任意のオーディオファイルを右クリック →「情報を見る」→「このアプリケーションで開く」で「Lekis Music」を選択 →「すべてを変更…」をクリックしてください。',
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(dialog).pop(),
            child: Text(l10n.pick('知道了', 'Got It', zhTw: '知道了', ja: 'OK')),
          ),
        ],
      ),
    );
  }
}
