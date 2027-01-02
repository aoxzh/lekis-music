// 桌面独立全屏舞台模式（UIX-10）：沉浸式无边框大屏正在播放页。
//
// 桌面端（Windows / macOS / Linux）通过 `window_manager.setFullScreen(true)` 进入全屏，
// 左侧展示大尺寸唱片封面与流光背景，右侧展示同步大字歌词，底部控制栏静止 3 秒自动隐藏，
// 鼠标移动或按键即时唤出，按 Esc / F11 或点击右上角退出全屏恢复原窗口。

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:window_manager/window_manager.dart';

import 'package:lekis/src/features/now_playing/lyrics_view.dart';
import 'package:lekis/src/features/now_playing/now_playing_background.dart';
import 'package:lekis/src/features/now_playing/now_playing_tint.dart';
import 'package:lekis/src/features/now_playing/widgets/spectrum_visualizer.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/player/widgets/current_track.dart';
import 'package:lekis/src/features/player/widgets/player_controls.dart';
import 'package:lekis/src/features/settings/shortcuts_editor_dialog.dart';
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
    final shortcuts = ref.read(desktopShortcutsProvider);
    final keyboard = HardwareKeyboard.instance;
    if (key == LogicalKeyboardKey.escape ||
        shortcuts
            .bindingFor(DesktopShortcutAction.fullscreenStage)
            .toActivator()
            .accepts(event, keyboard)) {
      Navigator.of(context).pop();
      return KeyEventResult.handled;
    }
    if (shortcuts
        .bindingFor(DesktopShortcutAction.playPause)
        .toActivator()
        .accepts(event, keyboard)) {
      ref.read(playerActionsProvider).playPause();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final trackId = ref.watch(playbackProvider.select((s) => s.trackId));
    final palette = ref.watch(nowPlayingPaletteProvider(Brightness.dark));
    final tint = NowPlayingTint.resolve(palette, Theme.of(context).colorScheme);
    final stageTheme = lekisOnMediaTheme(
      scene: const Color(0xFF0A0B10),
      foreground: const Color(0xFFF6F7FB),
      accent: tint.primary,
      onAccent: tint.onPrimary,
    );
    final lowPower = MediaQuery.disableAnimationsOf(context);
    final visualizerMode = ref.watch(visualizerModeProvider);
    final showSpectrum = visualizerMode.isEnabled;
    final size = MediaQuery.sizeOf(context);
    final wide = size.width >= 900;

    return PlayerShortcuts(
      child: Focus(
        focusNode: _focusNode,
        autofocus: true,
        onKeyEvent: _handleKey,
        child: MouseRegion(
          onHover: (_) => _revealChrome(),
          cursor: _chromeVisible
              ? SystemMouseCursors.basic
              : SystemMouseCursors.none,
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: _revealChrome,
            child: Theme(
              data: stageTheme,
              child: AnnotatedRegion<SystemUiOverlayStyle>(
                value: SystemUiOverlayStyle.light,
                child: Scaffold(
                  backgroundColor: Colors.black,
                  body: Stack(
                    fit: StackFit.expand,
                    children: [
                      NowPlayingBackground(lowPower: lowPower),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.black.withValues(alpha: 0.36),
                              Colors.black.withValues(alpha: 0.24),
                              Colors.black.withValues(alpha: 0.48),
                            ],
                          ),
                        ),
                      ),
                      SafeArea(
                        child: Padding(
                          padding: EdgeInsets.fromLTRB(
                            wide ? 56 : 24,
                            wide ? 56 : 48,
                            wide ? 56 : 24,
                            wide ? 116 : 108,
                          ),
                          child: wide
                              ? Row(
                                  children: [
                                    Expanded(
                                      flex: 5,
                                      child: Center(
                                        child: LayoutBuilder(
                                          builder: (context, constraints) {
                                            // Reserve room for title, optional
                                            // spectrum, and spacing so wide
                                            // layouts never overflow vertically
                                            // at 1280×720, 900×580, or 200% text
                                            // scale.
                                            final textScale =
                                                MediaQuery.textScalerOf(context)
                                                    .scale(14) /
                                                14;
                                            final reserved =
                                                (showSpectrum ? 176.0 : 108.0) +
                                                44.0 *
                                                    (textScale - 1.0).clamp(
                                                      0.0,
                                                      1.5,
                                                    );
                                            final artSide = math
                                                .min(
                                                  math.min(
                                                    constraints.maxWidth,
                                                    440.0,
                                                  ),
                                                  math.max(
                                                    96.0,
                                                    constraints.maxHeight -
                                                        reserved,
                                                  ),
                                                )
                                                .toDouble();
                                            return SingleChildScrollView(
                                              primary: false,
                                              child: ConstrainedBox(
                                                constraints: BoxConstraints(
                                                  maxWidth: math.max(
                                                    artSide,
                                                    math.min(
                                                      constraints.maxWidth,
                                                      440.0,
                                                    ),
                                                  ),
                                                ),
                                                child: Column(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  children: [
                                                    SizedBox.square(
                                                      dimension: artSide,
                                                      child: DecoratedBox(
                                                        decoration: BoxDecoration(
                                                          borderRadius:
                                                              BorderRadius.circular(
                                                                LekisRadius.xl,
                                                              ),
                                                          boxShadow: [
                                                            BoxShadow(
                                                              color: Colors
                                                                  .black
                                                                  .withValues(
                                                                    alpha: 0.48,
                                                                  ),
                                                              blurRadius: 48,
                                                              offset:
                                                                  const Offset(
                                                                    0,
                                                                    20,
                                                                  ),
                                                            ),
                                                          ],
                                                        ),
                                                        child:
                                                            const CurrentArtwork(
                                                              radius:
                                                                  LekisRadius
                                                                      .xl,
                                                            ),
                                                      ),
                                                    ),
                                                    const SizedBox(height: 24),
                                                    const CurrentTrackText(
                                                      alignment:
                                                          CrossAxisAlignment
                                                              .center,
                                                    ),
                                                    if (showSpectrum) ...[
                                                      const SizedBox(
                                                        height: 16,
                                                      ),
                                                      SpectrumVisualizer(
                                                        height: 52,
                                                        lowPower: lowPower,
                                                        accentColor:
                                                            tint.primary,
                                                        mode: visualizerMode,
                                                      ),
                                                    ],
                                                  ],
                                                ),
                                              ),
                                            );
                                          },
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 48),
                                    Expanded(
                                      flex: 6,
                                      child: LyricsView(
                                        trackId: trackId,
                                        lowPower: lowPower,
                                      ),
                                    ),
                                  ],
                                )
                              : LayoutBuilder(
                                  builder: (context, constraints) {
                                    final artSide =
                                        (constraints.maxHeight * 0.34).clamp(
                                          88.0,
                                          220.0,
                                        );
                                    return Column(
                                      children: [
                                        SizedBox.square(
                                          dimension: artSide,
                                          child: DecoratedBox(
                                            decoration: BoxDecoration(
                                              borderRadius:
                                                  BorderRadius.circular(
                                                    LekisRadius.lg,
                                                  ),
                                              boxShadow: [
                                                BoxShadow(
                                                  color: Colors.black
                                                      .withValues(alpha: 0.42),
                                                  blurRadius: 28,
                                                  offset: const Offset(0, 12),
                                                ),
                                              ],
                                            ),
                                            child: const CurrentArtwork(
                                              radius: LekisRadius.lg,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(height: 14),
                                        const CurrentTrackText(
                                          alignment: CrossAxisAlignment.center,
                                        ),
                                        if (showSpectrum) ...[
                                          const SizedBox(height: 8),
                                          SpectrumVisualizer(
                                            height: 40,
                                            lowPower: lowPower,
                                            accentColor: tint.primary,
                                            mode: visualizerMode,
                                          ),
                                        ],
                                        const SizedBox(height: 12),
                                        Expanded(
                                          child: LyricsView(
                                            trackId: trackId,
                                            compact: true,
                                            lowPower: lowPower,
                                          ),
                                        ),
                                      ],
                                    );
                                  },
                                ),
                        ),
                      ),
                      // 顶部退出全屏 + 频谱开关磨砂浮条（位于 SafeArea 内，静止自动淡出）
                      SafeArea(
                        child: Align(
                          alignment: Alignment.topRight,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                            child: AnimatedOpacity(
                              duration: const Duration(milliseconds: 220),
                              opacity: _chromeVisible ? 1 : 0,
                              child: IgnorePointer(
                                ignoring: !_chromeVisible,
                                child: MediaQuery.withClampedTextScaling(
                                  maxScaleFactor: 1.25,
                                  child: Wrap(
                                    alignment: WrapAlignment.end,
                                    spacing: 10,
                                    runSpacing: 8,
                                    children: [
                                      RepaintBoundary(
                                        child: Material(
                                          color: showSpectrum
                                              ? Color.alphaBlend(
                                                  tint.primary.withValues(
                                                    alpha: 0.36,
                                                  ),
                                                  const Color(0xCC0D0E16),
                                                )
                                              : const Color(0xC20D0E16),
                                          shape: StadiumBorder(
                                            side: BorderSide(
                                              color: showSpectrum
                                                  ? tint.primary.withValues(
                                                      alpha: 0.55,
                                                    )
                                                  : Colors.white.withValues(
                                                      alpha: 0.18,
                                                    ),
                                            ),
                                          ),
                                          child: InkWell(
                                            key: const ValueKey(
                                              'fullscreen-stage.spectrum-toggle',
                                            ),
                                            customBorder: const StadiumBorder(),
                                            onTap: () => ref
                                                .read(
                                                  visualizerModeProvider
                                                      .notifier,
                                                )
                                                .cycle(),
                                            child: Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 12,
                                                    vertical: 9,
                                                  ),
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Icon(
                                                    switch (visualizerMode) {
                                                      VisualizerMode.off =>
                                                        Icons
                                                            .equalizer_outlined,
                                                      VisualizerMode.fft =>
                                                        Icons.equalizer_rounded,
                                                      VisualizerMode.volume =>
                                                        Icons
                                                            .area_chart_rounded,
                                                    },
                                                    size: 18,
                                                    color: Colors.white,
                                                  ),
                                                  const SizedBox(width: 6),
                                                  Flexible(
                                                    child: Text(
                                                      switch (visualizerMode) {
                                                        VisualizerMode.off =>
                                                          l10n.pick(
                                                            '频谱',
                                                            'Spectrum',
                                                            zhTw: '頻譜',
                                                            ja: 'スペクトラム',
                                                          ),
                                                        VisualizerMode.fft =>
                                                          'FFT',
                                                        VisualizerMode.volume =>
                                                          l10n.pick(
                                                            '音量',
                                                            'Volume',
                                                            zhTw: '音量',
                                                            ja: '音量',
                                                          ),
                                                      },
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: const TextStyle(
                                                        fontSize: 13,
                                                        fontWeight:
                                                            FontWeight.w600,
                                                        color: Colors.white,
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                      RepaintBoundary(
                                        child: Material(
                                          color: const Color(0xC20D0E16),
                                          shape: StadiumBorder(
                                            side: BorderSide(
                                              color: Colors.white.withValues(
                                                alpha: 0.18,
                                              ),
                                            ),
                                          ),
                                          child: InkWell(
                                            customBorder: const StadiumBorder(),
                                            onTap: () =>
                                                Navigator.of(context).pop(),
                                            child: Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 14,
                                                    vertical: 9,
                                                  ),
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  const Icon(
                                                    Icons
                                                        .fullscreen_exit_rounded,
                                                    size: 18,
                                                    color: Colors.white,
                                                  ),
                                                  const SizedBox(width: 6),
                                                  Flexible(
                                                    child: Text(
                                                      l10n.pick(
                                                        '退出全屏 (Esc)',
                                                        'Exit Fullscreen (Esc)',
                                                        zhTw: '退出全螢幕 (Esc)',
                                                        ja: '全画面を終了 (Esc)',
                                                      ),
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: const TextStyle(
                                                        fontSize: 13,
                                                        fontWeight:
                                                            FontWeight.w600,
                                                        color: Colors.white,
                                                      ),
                                                    ),
                                                  ),
                                                ],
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
                        ),
                      ),
                      // 底部磨砂悬浮播控坞（静止自动淡出）
                      SafeArea(
                        child: Align(
                          alignment: Alignment.bottomCenter,
                          child: Padding(
                            padding: const EdgeInsets.only(bottom: 16),
                            child: AnimatedOpacity(
                              duration: const Duration(milliseconds: 220),
                              opacity: _chromeVisible ? 1 : 0,
                              child: IgnorePointer(
                                ignoring: !_chromeVisible,
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 680,
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 20,
                                    ),
                                    child: RepaintBoundary(
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 22,
                                          vertical: 10,
                                        ),
                                        decoration: BoxDecoration(
                                          color: const Color(0xCC0D0E16),
                                          borderRadius: BorderRadius.circular(
                                            LekisRadius.lg,
                                          ),
                                          border: Border.all(
                                            color: Colors.white.withValues(
                                              alpha: 0.16,
                                            ),
                                          ),
                                          boxShadow: [
                                            BoxShadow(
                                              color: Colors.black.withValues(
                                                alpha: 0.42,
                                              ),
                                              blurRadius: 20,
                                              offset: const Offset(0, 8),
                                            ),
                                          ],
                                        ),
                                        child: const Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            FittedBox(
                                              fit: BoxFit.scaleDown,
                                              child: TransportControls(
                                                showModes: true,
                                              ),
                                            ),
                                            RepaintBoundary(
                                              child: SeekBar(inlineTimes: true),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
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
        ),
      ),
    );
  }
}
