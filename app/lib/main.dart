import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:lekis/src/app.dart';
import 'package:lekis/src/bridge/core_init.dart';
import 'package:lekis/src/features/library/library_providers.dart';
import 'package:lekis/src/features/now_playing/now_playing_style.dart';
import 'package:lekis/src/features/player/playback_session.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/plugins/official_plugins.dart';
import 'package:lekis/src/features/settings/app_updater_provider.dart';
import 'package:lekis/src/features/settings/desktop_tray_settings.dart';
import 'package:lekis/src/features/settings/settings_providers.dart';
import 'package:lekis/src/features/settings/theme_preference.dart';
import 'package:lekis/src/features/sources/local_auto_scanner.dart';
import 'package:lekis/src/l10n/app_locale.dart';
import 'package:lekis/src/layout/pane_layout_providers.dart';
import 'package:lekis/src/platform/default_audio_player.dart';
import 'package:lekis/src/platform/desktop_tray/desktop_tray_controller.dart';
import 'package:lekis/src/platform/android_home_widget.dart';
import 'package:lekis/src/platform/media_session.dart';
import 'package:lekis/src/rust/frb_generated.dart';
import 'package:lekis/src/shell/nav_bar_position.dart';
import 'package:lekis/src/shell/navigation_state.dart';

/// Installs process-wide Dart / Flutter unhandled error logging without
/// swallowing fatal debug assertions or disrupting test error collectors.
@visibleForTesting
void installUnhandledErrorLogging({
  void Function(String message)? log,
  bool isDebugMode = kDebugMode,
}) {
  final emit = log ?? debugPrint;
  final previousFlutterOnError = FlutterError.onError;
  FlutterError.onError = (FlutterErrorDetails details) {
    if (previousFlutterOnError != null) {
      previousFlutterOnError(details);
    } else {
      FlutterError.presentError(details);
    }
    if (!isDebugMode) {
      final stack = details.stack;
      emit(
        '[Lekis][FlutterError] ${details.exceptionAsString()}'
        '${stack != null ? '\n$stack' : ''}',
      );
    }
  };

  final previousPlatformOnError = PlatformDispatcher.instance.onError;
  PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
    emit('[Lekis][UnhandledError] $error\n$stack');
    if (previousPlatformOnError != null) {
      return previousPlatformOnError(error, stack);
    }
    // Let fatal assertions surface loudly in debug mode; in release/profile
    // builds, keep stray uncaught async errors logged instead of dying silently.
    return !isDebugMode;
  };
}

Future<void> main(List<String> args) async {
  captureLaunchArguments(args);
  WidgetsFlutterBinding.ensureInitialized();
  installUnhandledErrorLogging();
  // Desktop album walls reuse quantized thumbnail buckets (128–1024 px);
  // 80 MB / 350 entries holds ~250–300 decoded grid covers smoothly without
  // letting uncompressed RGBA textures bloat Windows RAM past 400–500 MB.
  if (defaultTargetPlatform == TargetPlatform.windows ||
      defaultTargetPlatform == TargetPlatform.macOS ||
      defaultTargetPlatform == TargetPlatform.linux) {
    PaintingBinding.instance.imageCache
      ..maximumSizeBytes = 80 * 1024 * 1024
      ..maximumSize = 350;
  }
  // Draw behind system bars on Android; no orientation lock anywhere.
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);

  try {
    await RustLib.init();
    await initLekisCore();
    await ensureOfficialPlugins();
  } catch (error, stack) {
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: error,
        stack: stack,
        library: 'lekis',
        context: ErrorDescription('while starting the Lekis core'),
      ),
    );
    runApp(LekisStartupErrorApp(error: error));
    return;
  }

  // 主题、语言、分栏宽度、上次视图和桌面托盘开关要在首帧前恢复，避免闪一下默认值；
  // 播放输出和媒体会话不阻塞首帧，runApp 之后再初始化。
  final container = ProviderContainer();
  await Future.wait([
    restoreThemePreference(container),
    restoreAppLocale(container),
    restoreNowPlayingStyle(container),
    restoreNavBarPosition(container),
    restoreAlbumViewMode(container),
    restoreDesktopTraySettings(container),
    restorePaneLayout(container),
    restoreLastViewState(container),
    restoreListDensity(container),
    restoreFontScale(container),
  ]);

  // 先把窗口关闭钩子挂上（同步），保证第一下关闭按钮就遵守“最小化到托盘”；
  // 真正的托盘图标在首帧后创建，失败只记日志。
  final desktopTray = container.read(desktopTrayControllerProvider);
  desktopTray.installCloseHandler();

  runApp(
    UncontrolledProviderScope(container: container, child: const LekisApp()),
  );

  // 播放输出和锁屏 / 通知栏 / 系统媒体控制可以晚于首帧初始化。
  // 失败只记日志，不影响界面；这样冷启动只等核心和主题。
  unawaited(_startBackgroundServices(container, desktopTray));
}

Future<void> _startBackgroundServices(
  ProviderContainer container,
  DesktopTrayController desktopTray,
) async {
  try {
    await Future.wait([
      restorePlaybackOutput(container),
      initSystemMediaSession(),
      desktopTray.initialize(),
    ]);
  } catch (error, stack) {
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: error,
        stack: stack,
        library: 'lekis',
        context: ErrorDescription(
          'while starting background playback services',
        ),
      ),
    );
  }

  // 若通过双击 MP3/FLAC 或系统「打开方式」启动，优先检查并接管外部音频，
  // 避免开启 autoPlayOnStartup 时先短暂播起旧会话再被外部文件覆盖（Issue #18）。
  // 同时注册运行期外部打开监听。
  final handledExternalOpen = await initExternalAudioOpenHandling();

  // 首帧之后再恢复上次的播放会话（输出设备/模式已就绪）。
  // 若外部 Open-With / 系统语音搜索已接管冷启动，先同步 playbackProvider 使界面立即反映曲目，
  // 并以 `skipRestore: true` 跳过旧会话恢复、同时标记 `_restored = true` 保证后续播放会话持久化保持生效。
  if (handledExternalOpen) {
    for (var i = 0; i < 10; i++) {
      container.invalidate(playbackProvider);
      if (container.read(playbackProvider).hasTrack) break;
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
  }
  await container
      .read(playbackSessionProvider)
      .restore(skipRestore: handledExternalOpen);

  // 从桌面小组件打开时（「播放」或点按主体），会话恢复后再处理。
  await startHomeWidgetLaunchHandling();

  // 类似 VLC：启动后静默发现本机常见音乐目录并增量扫描（可在设置中关闭）。
  scheduleProactiveLocalScan(container);

  // 桌面端启动后静默检查一次新版本，不阻塞首帧。
  scheduleStartupUpdateCheck(container);
}
