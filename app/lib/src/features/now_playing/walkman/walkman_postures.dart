import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lekis/src/features/now_playing/now_playing_style_menu.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/layout/fold.dart';

import 'cassette_painter.dart';
import 'reel_motion.dart';
import 'walkman_gauges.dart';
import 'walkman_keys.dart';

part 'walkman_deck_layouts.dart';
part 'walkman_deck_sections.dart';

/// 随身听卡座三形态（针对折叠屏与宽屏自适应）：
/// - [cover]：折叠外屏 / 竖屏单手便携阳极金属随身听；
/// - [unfolded]：折叠展开 / 平板 / 桌面一体式 Hi-Fi 横置立体声卡座；
/// - [tabletop]：悬停半开（水平折痕 Flex 模式），上半屏卡座仪表与磁带仓，下半屏操控台。
enum WalkmanPosture { cover, unfolded, tabletop }

/// 根据当前窗口尺寸与折痕状态解析随身听形态。
WalkmanPosture resolveWalkmanPosture(FoldInfo fold, Size size) {
  if (fold.isTabletop) return WalkmanPosture.tabletop;
  if (fold.hasHinge && fold.hingeAxis == Axis.vertical) {
    return WalkmanPosture.unfolded;
  }
  if (size.width >= 600 && size.width > size.height * 0.72) {
    return WalkmanPosture.unfolded;
  }
  return WalkmanPosture.cover;
}

/// 传递给各形态布局的随身听当前状态与动作集合。
class WalkmanViewModel {
  const WalkmanViewModel({
    required this.transport,
    required this.reels,
    required this.vu,
    required this.title,
    required this.artist,
    required this.canGoNext,
    required this.keySounds,
    required this.haptics,
    required this.shellColor,
    required this.accentColor,
    required this.coverImage,
    required this.insertProgress,
    required this.popProgress,
    required this.showLyrics,
    required this.onClose,
    required this.onPlay,
    required this.onPause,
    required this.onStop,
    required this.onRewind,
    required this.onFastForward,
    required this.onPrevious,
    required this.onNext,
    required this.onSeek,
    required this.onVolumeChanged,
    required this.onKeySoundsChanged,
    required this.onHapticsChanged,
    required this.onOpenQueue,
    required this.onToggleLyrics,
    required this.onExitWalkman,
    required this.lyricsBuilder,
  });

  final WalkmanTransport transport;
  final ReelMotion reels;
  final WalkmanVuController vu;
  final String title;
  final String artist;
  final bool canGoNext;
  final bool keySounds;
  final bool haptics;
  final Color shellColor;
  final Color accentColor;
  final ui.Image? coverImage;
  final double insertProgress;
  final double popProgress;
  final bool showLyrics;
  final VoidCallback onClose;
  final VoidCallback onPlay;
  final VoidCallback onPause;
  final VoidCallback onStop;
  final VoidCallback onRewind;
  final VoidCallback onFastForward;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final ValueChanged<int> onSeek;
  final ValueChanged<double> onVolumeChanged;
  final ValueChanged<bool> onKeySoundsChanged;
  final ValueChanged<bool> onHapticsChanged;
  final VoidCallback onOpenQueue;
  final VoidCallback onToggleLyrics;
  final VoidCallback onExitWalkman;
  final Widget Function({required bool compact}) lyricsBuilder;

  String get displayLabel {
    final parts = [title, artist].where((s) => s.trim().isNotEmpty).toList();
    return parts.isEmpty ? 'NO TAPE' : parts.join('  ·  ');
  }
}

/// 形态 1：折叠屏外屏 / 竖屏单手便携阳极金属随身听。
class CoverWalkmanLayout extends StatelessWidget {
  const CoverWalkmanLayout({super.key, required this.vm});

  final WalkmanViewModel vm;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return LayoutBuilder(
      key: const ValueKey('walkman.posture.cover'),
      builder: (context, constraints) {
        final topPadding = MediaQuery.paddingOf(context).top;
        final capH = (topPadding + 48.0).clamp(52.0, 96.0);
        final tight = constraints.maxHeight < 640;
        final narrow = constraints.maxWidth < 360;
        final btnStyle = IconButton.styleFrom(
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          minimumSize: const Size.square(36),
          fixedSize: const Size.square(36),
          padding: EdgeInsets.zero,
        );

        return EnamelBody(
          borderRadius: 0,
          topCapHeight: capH,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 顶部拉丝钛灰端盖操作栏
              SizedBox(
                height: capH,
                child: SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Row(
                      children: [
                        IconButton(
                          key: const ValueKey('now-playing.top-bar.close'),
                          tooltip: l10n.pick('关闭', 'Close'),
                          style: btnStyle,
                          onPressed: vm.onClose,
                          color: WalkmanColors.engrave,
                          icon: const Icon(Icons.keyboard_arrow_down_rounded),
                        ),
                        const SizedBox(width: 4),
                        const WalkmanWordmark(fontSize: 15),
                        if (!narrow) ...[
                          const SizedBox(width: 8),
                          WalkmanStatusLed(
                            transport: vm.transport,
                            caption: 'ON',
                            inline: true,
                          ),
                        ],
                        const Spacer(),
                        IconButton(
                          tooltip: l10n.queue,
                          style: btnStyle,
                          onPressed: vm.onOpenQueue,
                          color: WalkmanColors.engrave,
                          icon: const Icon(Icons.queue_music_rounded, size: 20),
                        ),
                        IconButton(
                          tooltip: l10n.lyrics,
                          style: btnStyle,
                          onPressed: vm.onToggleLyrics,
                          color: vm.showLyrics
                              ? WalkmanColors.accent
                              : WalkmanColors.engrave,
                          icon: Icon(
                            vm.showLyrics
                                ? Icons.lyrics_rounded
                                : Icons.lyrics_outlined,
                            size: 20,
                          ),
                        ),
                        NowPlayingStyleMenuButton(
                          key: const ValueKey('walkman.style-menu'),
                          iconColor: WalkmanColors.engrave,
                          iconSize: 20,
                          buttonSize: 36,
                        ),
                        IconButton(
                          key: const ValueKey('walkman.exit'),
                          tooltip: l10n.pick(
                            '返回常规播放页',
                            'Back to standard player',
                          ),
                          style: btnStyle,
                          onPressed: vm.onExitWalkman,
                          color: WalkmanColors.engrave,
                          icon: const Icon(Icons.album_outlined, size: 19),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              // 中部主仓与底部操控台
              Expanded(
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      14,
                      tight ? 8 : 12,
                      14,
                      tight ? 10 : 14,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // 紧凑模拟仪表条：双针 VU 表 + 3 位滚轮计数器
                        _CompactDeckStrip(vm: vm),
                        SizedBox(height: tight ? 8 : 12),

                        // 核心主视觉区：完整竖置磁带仓门 或 歌词凹窗
                        Expanded(
                          child: vm.showLyrics
                              ? RecessedBezel(
                                  borderRadius: 12,
                                  padding: const EdgeInsets.all(10),
                                  child: vm.lyricsBuilder(compact: true),
                                )
                              : Stack(
                                  alignment: Alignment.center,
                                  children: [
                                    Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                      ),
                                      child: RepaintBoundary(
                                        child: Semantics(
                                          label: vm.displayLabel,
                                          child: WalkmanTapeWindow(
                                            reels: vm.reels,
                                            title: vm.title,
                                            artist: vm.artist,
                                            shellColor: vm.shellColor,
                                            accentColor: vm.accentColor,
                                            coverImage: vm.coverImage,
                                            vertical: true,
                                            backlit: vm.transport.isMoving,
                                            insertProgress: vm.insertProgress,
                                            popProgress: vm.popProgress,
                                          ),
                                        ),
                                      ),
                                    ),
                                    Positioned(
                                      right: 0,
                                      bottom: 2,
                                      child: EjectArrowButton(
                                        onTap: vm.onOpenQueue,
                                        tooltip: l10n.queue,
                                        compact: true,
                                      ),
                                    ),
                                  ],
                                ),
                        ),

                        SizedBox(height: tight ? 8 : 12),
                        const DeckSeam(),
                        SizedBox(height: tight ? 8 : 10),

                        // 曲目与进度条内嵌条
                        _TrackScrubConsole(vm: vm, compact: tight),
                        SizedBox(height: tight ? 8 : 10),

                        // 底部精密金属传输键排（单手拇指区）
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            WalkmanMiniButton(
                              caption: 'PREV',
                              symbol: WalkmanKeySymbol.prev,
                              diameter: tight ? 28 : 32,
                              showCaption: false,
                              onPress: vm.onPrevious,
                              keySounds: vm.keySounds,
                              haptics: vm.haptics,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: WalkmanTransportKeys(
                                transport: vm.transport,
                                onStop: vm.onStop,
                                onRewind: vm.onRewind,
                                onPlay: vm.onPlay,
                                onFastForward: vm.onFastForward,
                                onPause: vm.onPause,
                                keySounds: vm.keySounds,
                                haptics: vm.haptics,
                                keyHeight: tight ? 40 : 48,
                              ),
                            ),
                            const SizedBox(width: 8),
                            WalkmanMiniButton(
                              caption: 'NEXT',
                              symbol: WalkmanKeySymbol.next,
                              diameter: tight ? 28 : 32,
                              showCaption: false,
                              enabled: vm.canGoNext,
                              onPress: vm.onNext,
                              keySounds: vm.keySounds,
                              haptics: vm.haptics,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
