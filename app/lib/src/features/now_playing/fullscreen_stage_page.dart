// 桌面独立全屏舞台模式（UIX-10）：沉浸式无边框大屏正在播放页。
//
// 桌面端（Windows / macOS / Linux）通过 `window_manager.setFullScreen(true)` 进入全屏，
// 左侧展示大尺寸唱片封面与流光背景，右侧展示同步大字歌词，底部控制栏静止 3 秒自动隐藏，
// 鼠标移动或按键即时唤出，按 Esc / F11 或点击右上角退出全屏恢复原窗口。

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:window_manager/window_manager.dart';

import 'package:lekis/src/features/now_playing/lyrics_view.dart';
import 'package:lekis/src/features/now_playing/now_playing_background.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/player/widgets/current_track.dart';
import 'package:lekis/src/features/player/widgets/player_controls.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/theme/theme.dart';

bool _isDesktopPlatform() =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.macOS ||
        defaultTargetPlatform == TargetPlatform.linux);

class FullscreenStagePage extends ConsumerStatefulWidget {
  const FullscreenStagePage({super.key});

  static Route<void> route() => PageRouteBuilder<void>(
    settings: const RouteSettings(name: '/fullscreen-stage'),
    pageBuilder: (_, _, _) => const FullscreenStagePage(),
    transitionsBuilder: (_, anim, _, child) =>
        FadeTransition(opacity: anim, child: child),
  );

  @override
  ConsumerState<FullscreenStagePage> createState() =>
      _FullscreenStagePageState();
}

class _FullscreenStagePageState extends ConsumerState<FullscreenStagePage> {
  final _focusNode = FocusNode();
  bool _chromeVisible = true;
  bool _wasFullScreen = false;
  Timer? _hideTimer;

  @override
  void initState() {
    super.initState();
    unawaited(_enterFullScreen());
    _scheduleHide();
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _focusNode.dispose();
    unawaited(_restoreFullScreen());
    super.dispose();
  }

  Future<void> _enterFullScreen() async {
    if (!_isDesktopPlatform()) return;
    try {
      final w = WindowManager.instance.getCurrent();
      if (w == null) return;
      _wasFullScreen = w.isFullScreen;
      if (!_wasFullScreen) {
        w.isFullScreen = true;
      }
    } catch (_) {}
  }

  Future<void> _restoreFullScreen() async {
    if (!_isDesktopPlatform()) return;
    try {
      final w = WindowManager.instance.getCurrent();
      if (w == null) return;
      if (!_wasFullScreen && w.isFullScreen) {
        w.isFullScreen = false;
      }
    } catch (_) {}
  }

  void _revealChrome() {
    if (!_chromeVisible) setState(() => _chromeVisible = true);
    _scheduleHide();
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _chromeVisible = false);
    });
  }

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    _revealChrome();
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape || key == LogicalKeyboardKey.f11) {
      Navigator.of(context).pop();
      return KeyEventResult.handled;
    }
    final actions = ref.read(playerActionsProvider);
    if (key == LogicalKeyboardKey.space) {
      actions.playPause();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      actions.next();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft) {
      actions.previous();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final trackId = ref.watch(playbackProvider.select((s) => s.trackId));
    final size = MediaQuery.sizeOf(context);
    final wide = size.width >= 900;

    return Focus(
      focusNode: _focusNode,
      autofocus: true,
      onKeyEvent: _handleKey,
      child: MouseRegion(
        onHover: (_) => _revealChrome(),
        cursor: _chromeVisible ? SystemMouseCursors.basic : SystemMouseCursors.none,
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: _revealChrome,
          child: Theme(
            data: ThemeData.dark(useMaterial3: true),
            child: Scaffold(
              backgroundColor: Colors.black,
              body: Stack(
                fit: StackFit.expand,
                children: [
                  const NowPlayingBackground(lowPower: false),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.32),
                    ),
                  ),
                  SafeArea(
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        wide ? 56 : 24,
                        56,
                        wide ? 56 : 24,
                        116,
                      ),
                      child: wide
                          ? Row(
                              children: [
                                Expanded(
                                  flex: 5,
                                  child: Center(
                                    child: ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        maxWidth: 440,
                                      ),
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          AspectRatio(
                                            aspectRatio: 1,
                                            child: DecoratedBox(
                                              decoration: BoxDecoration(
                                                borderRadius:
                                                    BorderRadius.circular(24),
                                                boxShadow: [
                                                  BoxShadow(
                                                    color: Colors.black
                                                        .withValues(alpha: 0.45),
                                                    blurRadius: 48,
                                                    offset: const Offset(0, 20),
                                                  ),
                                                ],
                                              ),
                                              child: const CurrentArtwork(
                                                radius: 24,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(height: 28),
                                          const CurrentTrackText(),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 48),
                                Expanded(
                                  flex: 6,
                                  child: LyricsView(trackId: trackId),
                                ),
                              ],
                            )
                          : Column(
                              children: [
                                SizedBox.square(
                                  dimension: 220,
                                  child: const CurrentArtwork(radius: 20),
                                ),
                                const SizedBox(height: 16),
                                const CurrentTrackText(),
                                const SizedBox(height: 16),
                                Expanded(child: LyricsView(trackId: trackId)),
                              ],
                            ),
                    ),
                  ),
                  // 顶部退出全屏浮条（静止自动淡出）
                  Positioned(
                    top: 16,
                    right: 20,
                    child: AnimatedOpacity(
                      duration: const Duration(milliseconds: 220),
                      opacity: _chromeVisible ? 1 : 0,
                      child: IgnorePointer(
                        ignoring: !_chromeVisible,
                        child: FilledButton.tonalIcon(
                          onPressed: () => Navigator.of(context).pop(),
                          icon: const Icon(Icons.fullscreen_exit_rounded),
                          label: Text(
                            l10n.pick('退出全屏 (Esc)', 'Exit Fullscreen (Esc)'),
                          ),
                        ),
                      ),
                    ),
                  ),
                  // 底部悬浮播控栏（静止自动淡出）
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 20,
                    child: AnimatedOpacity(
                      duration: const Duration(milliseconds: 220),
                      opacity: _chromeVisible ? 1 : 0,
                      child: IgnorePointer(
                        ignoring: !_chromeVisible,
                        child: Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 680),
                            child: Container(
                              margin: const EdgeInsets.symmetric(horizontal: 24),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 24,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.52),
                                borderRadius: BorderRadius.circular(LekisRadius.lg),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.14),
                                ),
                              ),
                              child: const Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  TransportControls(showModes: true),
                                  SeekBar(inlineTimes: true),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
