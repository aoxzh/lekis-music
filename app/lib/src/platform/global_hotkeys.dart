// 桌面端系统级全局快捷键订阅：窗口在后台或最小化到托盘时也可切歌、收藏、显隐/锁定桌面歌词、唤起窗口。

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/bridge/core_api.dart' as core;
import 'package:lekis/src/features/desktop_lyrics/desktop_lyrics_controller.dart';
import 'package:lekis/src/features/library/library_actions.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/settings/shortcuts_editor_dialog.dart';
import 'package:lekis/src/rust/api/global_hotkeys.dart' as hotkeys;
import 'package:window_manager/window_manager.dart';

/// 该平台是否支持桌面系统级全局快捷键（Windows / macOS / Linux）。
@visibleForTesting
bool isGlobalHotkeysSupportedPlatform(TargetPlatform platform) =>
    platform == TargetPlatform.windows ||
    platform == TargetPlatform.macOS ||
    platform == TargetPlatform.linux;

void _toggleMainWindow() {
  try {
    final window = WindowManager.instance.getCurrent();
    if (window == null) return;
    if (window.isVisible && !window.isMinimized) {
      window.hide();
    } else {
      if (window.isMinimized) window.restore();
      if (!window.isVisible) window.show();
      window.focus();
    }
  } catch (e) {
    debugPrint('global hotkey toggle_window failed: $e');
  }
}

/// 常驻服务：监听 Rust 层注册的系统级全局热键（Windows / macOS / Linux）并分派动作，
/// 同时把持久化的自定义全局快捷键配置同步并热重载到 Rust 注册表。
final globalHotkeysProvider = Provider<void>((ref) {
  if (kIsWeb || !isGlobalHotkeysSupportedPlatform(defaultTargetPlatform)) {
    return;
  }

  // 启动时加载并同步自定义全局快捷键；设置页修改后同步热重载。
  final initialConfig = ref.read(desktopShortcutsProvider);
  try {
    syncGlobalHotkeysToRust(initialConfig);
  } catch (e) {
    debugPrint('initial global hotkeys sync skipped: $e');
  }
  ref.listen<DesktopShortcutConfig>(desktopShortcutsProvider, (_, next) {
    try {
      syncGlobalHotkeysToRust(next);
    } catch (e) {
      debugPrint('global hotkeys hot-reload failed: $e');
    }
  });

  StreamSubscription<String>? sub;
  try {
    sub = hotkeys.subscribeGlobalHotkeys().listen((action) {
      final actions = ref.read(playerActionsProvider);
      switch (action) {
        case 'play_pause':
          actions.playPause();
        case 'next':
          actions.next();
        case 'previous':
          actions.previous();
        case 'toggle_loved':
          final trackId = ref.read(playbackProvider).trackId;
          if (trackId != null && trackId > 0) {
            unawaited(() async {
              try {
                final overrides = ref.read(lovedOverridesProvider);
                final currentLoved = overrides.containsKey(trackId)
                    ? overrides[trackId]!
                    : (await core.getTrack(trackId: trackId)).loved;
                await ref
                    .read(libraryActionsProvider)
                    .setLoved(trackId, !currentLoved);
              } catch (e) {
                debugPrint('global hotkey toggle_loved failed: $e');
              }
            }());
          }
        case 'toggle_lyrics':
          unawaited(ref.read(desktopLyricsProvider.notifier).toggleVisible());
        case 'toggle_lyrics_lock':
          final locked = ref.read(desktopLyricsProvider).locked;
          unawaited(
            ref.read(desktopLyricsProvider.notifier).setLocked(!locked),
          );
        case 'toggle_window':
          _toggleMainWindow();
      }
    }, onError: (Object e) => debugPrint('global hotkeys stream error: $e'));
  } catch (e) {
    debugPrint('global hotkeys unavailable: $e');
  }
  ref.onDispose(() => sub?.cancel());
});
