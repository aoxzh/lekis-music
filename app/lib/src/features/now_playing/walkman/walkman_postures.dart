import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/layout/fold.dart';

import 'cassette_painter.dart';
import 'reel_motion.dart';
import 'walkman_gauges.dart';
import 'walkman_keys.dart';

part 'walkman_deck_layouts.dart';

/// 随身听卡座三形态（针对折叠屏与宽屏自适应）：
/// - [cover]：折叠外屏 / 竖屏单手握持，经典蓝色立式随身听 + 右侧银色键条；
/// - [unfolded]：折叠展开 / 平板 / 桌面，横置立体声卡座主机 + 曲目/歌词/队列区；
/// - [tabletop]：悬停半开（水平折痕 Flex 模式），上半屏卡座主机，下半屏琴键与歌词队列。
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
    required this.positionMs,
    required this.durationMs,
    required this.volume,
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
  final int positionMs;
  final int durationMs;
  final double volume;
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
    return parts.isEmpty ? 'NO TAPE' : parts.join('  —  ').toUpperCase();
  }
}

/// 形态 1：折叠屏外屏 / 竖屏单手便携立式随身听。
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
        final capH = (constraints.maxHeight * 0.11 + topPadding).clamp(
          56.0,
          104.0,
        );
        return EnamelBody(
          borderRadius: 0,
          topCapHeight: capH,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                flex: 72,
                child: Column(
                  children: [
                    // 顶部拉丝银端盖操作条
                    SizedBox(
                      height: capH,
                      child: SafeArea(
                        bottom: false,
                        right: false,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          child: Row(
                            children: [
                              IconButton(
                                key: const ValueKey('now-playing.top-bar.close'),
                                tooltip: l10n.pick('关闭', 'Close'),
                                onPressed: vm.onClose,
                                color: WalkmanColors.engrave,
                                icon: const Icon(
                                  Icons.keyboard_arrow_down_rounded,
                                ),
                              ),
                              const Spacer(),
                              IconButton(
                                tooltip: l10n.queue,
                                onPressed: vm.onOpenQueue,
                                color: WalkmanColors.engrave,
                                icon: const Icon(
                                  Icons.queue_music_rounded,
                                  size: 20,
                                ),
                              ),
                              IconButton(
                                tooltip: l10n.lyrics,
                                onPressed: vm.onToggleLyrics,
                                color: vm.showLyrics
                                    ? WalkmanColors.accentDeep
                                    : WalkmanColors.engrave,
                                icon: Icon(
                                  vm.showLyrics
                                      ? Icons.lyrics_rounded
                                      : Icons.lyrics_outlined,
                                  size: 20,
                                ),
                              ),
                              IconButton(
                                key: const ValueKey('walkman.exit'),
                                tooltip: l10n.pick(
                                  '返回常规播放页',
                                  'Back to standard player',
                                ),
                                onPressed: vm.onExitWalkman,
                                color: WalkmanColors.engrave,
                                icon: const Icon(Icons.album_outlined, size: 19),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    // 主蓝色机身区域
                    Expanded(
                      child: SafeArea(
                        top: false,
                        right: false,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 10, 10, 14),
                          child: vm.showLyrics
                              ? Column(
                                  children: [
                                    Expanded(
                                      child: RecessedBezel(
                                        borderRadius: 14,
                                        padding: const EdgeInsets.all(8),
                                        child: vm.lyricsBuilder(compact: true),
                                      ),
                                    ),
                                    const SizedBox(height: 10),
                                    _CompactDeckStrip(vm: vm),
                                  ],
                                )
                              : Column(
                                  children: [
                                    const Text(
                                      'STEREO',
                                      textScaler: TextScaler.noScaling,
                                      style: TextStyle(
                                        fontFamily: 'serif',
                                        fontWeight: FontWeight.w900,
                                        fontSize: 26,
                                        letterSpacing: 2.0,
                                        color: Color(0xFFF1F3F6),
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    // 紧凑双针 VU 表 + 3 位里程表计数器
                                    _CompactDeckStrip(vm: vm),
                                    const SizedBox(height: 10),
                                    // 立式磁带视窗 + 弹仓按钮
                                    Expanded(
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: Center(
                                              child: WalkmanTapeWindow(
                                                reels: vm.reels,
                                                title: vm.title,
                                                artist: vm.artist,
                                                shellColor: vm.shellColor,
                                                accentColor: vm.accentColor,
                                                coverImage: vm.coverImage,
                                                vertical: true,
                                                insertProgress:
                                                    vm.insertProgress,
                                                popProgress: vm.popProgress,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          EjectArrowButton(
                                            onTap: vm.onOpenQueue,
                                            tooltip: l10n.queue,
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(height: 10),
                                    _WalkmanScrubBar(vm: vm, onEnamel: true),
                                    const SizedBox(height: 6),
                                    Text(
                                      vm.displayLabel,
                                      style: WalkmanColors.engravedCaps(
                                        color: WalkmanColors.onEnamel,
                                        fontSize: 9,
                                        letterSpacing: 1.2,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    const SizedBox(height: 6),
                                    const WalkmanWordmark(fontSize: 30),
                                  ],
                                ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              // 右侧 28% 拉丝银机械操控条
              Expanded(
                flex: 28,
                child: _CoverSideStrip(vm: vm),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _CoverSideStrip extends StatelessWidget {
  const _CoverSideStrip({required this.vm});

  final WalkmanViewModel vm;

  @override
  Widget build(BuildContext context) {
    return BrushedChassis(
      borderRadius: 0,
      child: SafeArea(
        left: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final showVolume = constraints.maxHeight >= 590;
            final reserved = showVolume ? 310.0 : 215.0;
            final keyH = ((constraints.maxHeight - reserved) / 5).clamp(
              28.0,
              54.0,
            );
            return Padding(
              padding: const EdgeInsets.fromLTRB(6, 10, 8, 10),
              child: Column(
                children: [
                  const MicGrille(height: 16),
                  Text(
                    'MIC',
                    textScaler: TextScaler.noScaling,
                    style: WalkmanColors.engravedCaps(fontSize: 6.5),
                  ),
                  const SizedBox(height: 6),
                  WalkmanStatusLed(transport: vm.transport),
                  const SizedBox(height: 6),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        WalkmanMiniButton(
                          caption: 'AMS',
                          symbol: WalkmanKeySymbol.prev,
                          diameter: 24,
                          onPress: vm.onPrevious,
                          keySounds: vm.keySounds,
                          haptics: vm.haptics,
                        ),
                        const SizedBox(width: 6),
                        WalkmanMiniButton(
                          caption: 'AMS',
                          symbol: WalkmanKeySymbol.next,
                          diameter: 24,
                          enabled: vm.canGoNext,
                          onPress: vm.onNext,
                          keySounds: vm.keySounds,
                          haptics: vm.haptics,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 6),
                  WalkmanTransportKeys(
                    transport: vm.transport,
                    onStop: vm.onStop,
                    onRewind: vm.onRewind,
                    onPlay: vm.onPlay,
                    onFastForward: vm.onFastForward,
                    onPause: vm.onPause,
                    keySounds: vm.keySounds,
                    haptics: vm.haptics,
                    keyHeight: keyH,
                    vertical: true,
                  ),
                  if (showVolume) ...[
                    const SizedBox(height: 6),
                    Text(
                      'VOLUME',
                      textScaler: TextScaler.noScaling,
                      style: WalkmanColors.engravedCaps(fontSize: 6.5),
                    ),
                    Expanded(
                      child: WalkmanVolumeSlider(
                        value: vm.volume,
                        onChanged: vm.onVolumeChanged,
                      ),
                    ),
                  ] else
                    const Spacer(),
                  const SizedBox(height: 4),
                  const PhonesJack(size: 16),
                  Text(
                    'PHONES',
                    textScaler: TextScaler.noScaling,
                    style: WalkmanColors.engravedCaps(fontSize: 6),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

