// 桌面端系统级全局快捷键订阅：窗口在后台或最小化到托盘时也可切歌、收藏、显隐/锁定桌面歌词。

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/bridge/core_api.dart' as core;
import 'package:lekis/src/features/desktop_lyrics/desktop_lyrics_controller.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/rust/api/global_hotkeys.dart' as hotkeys;

/// 该平台是否支持桌面系统级全局快捷键（Windows / macOS / Linux）。
@visibleForTesting
bool isGlobalHotkeysSupportedPlatform(TargetPlatform platform) =>
    platform == TargetPlatform.windows ||
    platform == TargetPlatform.macOS ||
    platform == TargetPlatform.linux;

/// 常驻服务：监听 Rust 层注册的系统级全局热键（Windows / macOS / Linux）并分派动作。
final globalHotkeysProvider = Provider<void>((ref) {
  if (kIsWeb || !isGlobalHotkeysSupportedPlatform(defaultTargetPlatform)) {
    return;
  }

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
            unawaited(
              core
                  .getTrack(trackId: trackId)
                  .then(
                    (track) =>
                        core.setLoved(trackId: trackId, loved: !track.loved),
                  )
                  .catchError((Object e) {
                    debugPrint('global hotkey toggle_loved failed: $e');
                  }),
            );
          }
        case 'toggle_lyrics':
          unawaited(ref.read(desktopLyricsProvider.notifier).toggleVisible());
        case 'toggle_lyrics_lock':
          final locked = ref.read(desktopLyricsProvider).locked;
          unawaited(
            ref.read(desktopLyricsProvider.notifier).setLocked(!locked),
          );
      }
    }, onError: (Object e) => debugPrint('global hotkeys stream error: $e'));
  } catch (e) {
    debugPrint('global hotkeys unavailable: $e');
  }
  ref.onDispose(() => sub?.cancel());
});
