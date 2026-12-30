import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/library/widgets/artwork.dart';
import 'package:lekis/src/features/now_playing/lyrics_view.dart';
import 'package:lekis/src/features/now_playing/now_playing_providers.dart';
import 'package:lekis/src/features/now_playing/now_playing_style.dart';
import 'package:lekis/src/features/now_playing/now_playing_style_menu.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/player/queue_view.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

import '../walkman/walkman_keys.dart';
import 'cd_controls.dart';
import 'cd_disc_widget.dart';
import 'cd_player_theme.dart';

part 'cd_player_deck_parts.dart';
part 'cd_lyrics_stage.dart';
part 'cd_lyrics_transport.dart';

/// 博朗工业设计风全屏便携 CD 机（`NowPlayingStyle.cdPlayer`，型号 M-701）。
///
/// 采用自然木纹桌面 + 奶油白/深胡桃木实体机身 + 左置 CD 碟仓 + 右置独立控键条
/// + 7 段斜体背光 LCD。所有高频状态（播放进度、音量、LCD 时间）均隔离在叶节点
/// `Consumer` 内，避免整机随进度条 tick 重建。
class CdPlayerDeckView extends ConsumerStatefulWidget {
  const CdPlayerDeckView({
    super.key,
    required this.lowPower,
    required this.onClose,
  });

  final bool lowPower;
  final VoidCallback onClose;

  @override
  ConsumerState<CdPlayerDeckView> createState() => _CdPlayerDeckViewState();
}

class _CdPlayerDeckViewState extends ConsumerState<CdPlayerDeckView>
    with SingleTickerProviderStateMixin {
  bool _lidOpen = true;
  bool _darkDesk = false;
  bool _deskInitialized = false;
  bool _showRemaining = false;

  late final AnimationController _mountAnim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );

  @override
  void initState() {
    super.initState();
    ref.listenManual<int?>(playbackProvider.select((s) => s.trackId), (
      prev,
      next,
    ) {
      if (prev != null && next != null && prev != next && mounted) {
        _triggerMountPulse(ref.read(walkmanKeySoundsProvider));
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_deskInitialized) {
      _deskInitialized = true;
      _darkDesk = Theme.of(context).brightness == Brightness.dark;
    }
  }

  @override
  void dispose() {
    _mountAnim.dispose();
    super.dispose();
  }

  void _triggerMountPulse(bool keySounds) {
    WalkmanFeedback.playSound(MechSoundKindDto.autoStop, enabled: keySounds);
    if (!widget.lowPower) {
      _mountAnim.forward(from: 0.0);
    }
  }

  void _toggleLid(bool keySounds, bool haptics) {
    setState(() => _lidOpen = !_lidOpen);
    WalkmanFeedback.playSound(
      _lidOpen ? MechSoundKindDto.keyUp : MechSoundKindDto.autoStop,
      enabled: keySounds,
    );
    WalkmanFeedback.hapticDown(enabled: haptics);
  }

  void _handlePlayPause() {
    final playback = ref.read(playbackProvider);
    if (!playback.hasTrack) {
      showQueueSheet(context);
      return;
    }
    ref.read(playerActionsProvider).playPause();
  }

  void _handleStop(bool keySounds) {
    final playback = ref.read(playbackProvider);
    if (playback.isPlaying) {
      ref.read(playerActionsProvider).pause();
      ref.read(playerActionsProvider).seek(0);
    } else {
      WalkmanFeedback.playSound(MechSoundKindDto.autoStop, enabled: keySounds);
      showQueueSheet(context);
    }
  }

  void _cyclePlayMode() {
    final playback = ref.read(playbackProvider);
    final actions = ref.read(playerActionsProvider);
    if (playback.shuffle != ShuffleModeDto.off) {
      actions.toggleShuffle();
      return;
    }
    if (playback.repeat == RepeatModeDto.one) {
      actions.cycleRepeat();
      actions.toggleShuffle();
    } else {
      actions.cycleRepeat();
    }
  }

  void _exitCdPlayer() {
    unawaited(
      ref
          .read(nowPlayingStyleProvider.notifier)
          .exitFullDeck()
          .catchError((_) {}),
    );
  }

  @override
  Widget build(BuildContext context) {
    final keySounds = ref.watch(walkmanKeySoundsProvider);
    final haptics = ref.watch(walkmanHapticsProvider);
    final showLyrics = ref.watch(
      nowPlayingPaneProvider.select((p) => p == NowPlayingPane.lyrics),
    );
    final actions = ref.read(playerActionsProvider);

    final palette = _darkDesk
        ? CdPlayerPalette.darkWalnut
        : CdPlayerPalette.warmOak;
    final instant = widget.lowPower || MediaQuery.disableAnimationsOf(context);

    void toggleLyrics() {
      final next = showLyrics ? NowPlayingPane.cover : NowPlayingPane.lyrics;
      ref.read(nowPlayingPaneProvider.notifier).set(next);
    }

    void toggleLcdTime() {
      WalkmanFeedback.hapticTap(enabled: haptics);
      setState(() => _showRemaining = !_showRemaining);
    }

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: palette.isDarkDesk
          ? SystemUiOverlayStyle.light
          : SystemUiOverlayStyle.dark,
      child: LayoutBuilder(
        builder: (context, viewport) {
          final sideBySideLyrics = showLyrics && viewport.maxWidth >= 760;
          final narrowLyrics = showLyrics && !sideBySideLyrics;
          final compactHeight = viewport.maxHeight < 460;

          return Stack(
            key: const ValueKey('cd-player.view'),
            fit: StackFit.expand,
            children: [
              RepaintBoundary(
                child: CustomPaint(painter: WoodDeskPainter(palette: palette)),
              ),
              _CdLyricsBackdropVeil(
                palette: palette,
                visible: showLyrics,
                sideBySide: sideBySideLyrics,
                lowPower: widget.lowPower,
              ),
              SafeArea(
                child: Column(
                  children: [
                    _CdTopBar(
                      palette: palette,
                      lidOpen: _lidOpen,
                      showLidToggle: !narrowLyrics,
                      useLyricsInk: narrowLyrics,
                      onClose: widget.onClose,
                      onToggleLid: () => _toggleLid(keySounds, haptics),
                      onToggleDesk: () {
                        WalkmanFeedback.playSound(
                          MechSoundKindDto.keyUp,
                          enabled: keySounds,
                        );
                        WalkmanFeedback.hapticTap(enabled: haptics);
                        setState(() => _darkDesk = !_darkDesk);
                      },
                      onExit: _exitCdPlayer,
                    ),
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          Widget buildDeckBody() {
                            final availW = math.max(
                              0.0,
                              constraints.maxWidth - 28,
                            );
                            final availH = math.max(
                              0.0,
                              constraints.maxHeight - 20,
                            );
                            const aspect = 1.19;
                            final maxChassisH = availH / 1.14;
                            final targetW = sideBySideLyrics
                                ? math
                                      .min(
                                        constraints.maxWidth * 0.50 - 24,
                                        maxChassisH * aspect,
                                      )
                                      .clamp(0.0, 540.0)
                                : math
                                      .min(availW, maxChassisH * aspect)
                                      .clamp(0.0, 600.0);
                            final targetH = targetW / aspect;
                            if (targetW < 60 || targetH < 50) {
                              return const SizedBox.shrink();
                            }

                            return AnimatedBuilder(
                              animation: _mountAnim,
                              builder: (context, _) {
                                final pulse = _mountAnim.isAnimating
                                    ? math.sin(_mountAnim.value * math.pi)
                                    : 0.0;
                                return MediaQuery.withClampedTextScaling(
                                  maxScaleFactor: 1.0,
                                  child: _BraunCdChassis(
                                    width: targetW,
                                    height: targetH,
                                    palette: palette,
                                    lidOpen: _lidOpen,
                                    reducedMotion: widget.lowPower,
                                    mountPulse: pulse,
                                    showRemaining: _showRemaining,
                                    keySounds: keySounds,
                                    haptics: haptics,
                                    onToggleLid: () =>
                                        _toggleLid(keySounds, haptics),
                                    onPlayPause: _handlePlayPause,
                                    onStop: () => _handleStop(keySounds),
                                    onPrevious: actions.previous,
                                    onNext: actions.next,
                                    onCycleMode: _cyclePlayMode,
                                    onVolumeChanged: actions.setVolume,
                                    onToggleLcdTime: toggleLcdTime,
                                  ),
                                );
                              },
                            );
                          }

                          if (sideBySideLyrics) {
                            return Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 20,
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    flex: 52,
                                    child: Center(child: buildDeckBody()),
                                  ),
                                  const SizedBox(width: 16),
                                  Expanded(
                                    flex: 48,
                                    child: _CdSideLyricsPane(
                                      palette: palette,
                                      lowPower: widget.lowPower,
                                    ),
                                  ),
                                ],
                              ),
                            );
                          }

                          return AnimatedSwitcher(
                            duration: instant
                                ? Duration.zero
                                : const Duration(milliseconds: 300),
                            switchInCurve: Curves.easeOutCubic,
                            switchOutCurve: Curves.easeInCubic,
                            layoutBuilder: (current, previous) => Stack(
                              fit: StackFit.expand,
                              alignment: Alignment.center,
                              children: [...previous, ?current],
                            ),
                            child: narrowLyrics
                                ? _CdNarrowLyricsStage(
                                    key: const ValueKey('cd-stage-lyrics'),
                                    palette: palette,
                                    lowPower: widget.lowPower,
                                    compactHeight: compactHeight,
                                    showRemaining: _showRemaining,
                                    onBackToDeck: toggleLyrics,
                                    onToggleLcdTime: toggleLcdTime,
                                  )
                                : Center(
                                    key: const ValueKey('cd-stage-deck'),
                                    child: buildDeckBody(),
                                  ),
                          );
                        },
                      ),
                    ),
                    AnimatedSwitcher(
                      duration: instant
                          ? Duration.zero
                          : const Duration(milliseconds: 240),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeInCubic,
                      child: narrowLyrics
                          ? _CdLyricsTransportFooter(
                              key: const ValueKey('cd-footer-lyrics'),
                              palette: palette,
                              compactHeight: compactHeight,
                              keySounds: keySounds,
                              haptics: haptics,
                              onOpenQueue: () => showQueueSheet(context),
                              onPrevious: actions.previous,
                              onPlayPause: _handlePlayPause,
                              onNext: actions.next,
                              onToggleLyrics: toggleLyrics,
                            )
                          : _CdDeskFooter(
                              key: const ValueKey('cd-footer-deck'),
                              palette: palette,
                              showLyrics: showLyrics,
                              keySounds: keySounds,
                              haptics: haptics,
                              onOpenQueue: () => showQueueSheet(context),
                              onToggleLyrics: toggleLyrics,
                            ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// 博朗 M-701 实体机身（高频动态组件由叶节点 Consumer 驱动）。
class _BraunCdChassis extends StatelessWidget {
  const _BraunCdChassis({
    required this.width,
    required this.height,
    required this.palette,
    required this.lidOpen,
    required this.reducedMotion,
    required this.mountPulse,
    required this.showRemaining,
    required this.keySounds,
    required this.haptics,
    required this.onToggleLid,
    required this.onPlayPause,
    required this.onStop,
    required this.onPrevious,
    required this.onNext,
    required this.onCycleMode,
    required this.onVolumeChanged,
    required this.onToggleLcdTime,
  });

  final double width;
  final double height;
  final CdPlayerPalette palette;
  final bool lidOpen;
  final bool reducedMotion;
  final double mountPulse;
  final bool showRemaining;
  final bool keySounds;
  final bool haptics;
  final VoidCallback onToggleLid;
  final VoidCallback onPlayPause;
  final VoidCallback onStop;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback onCycleMode;
  final ValueChanged<double> onVolumeChanged;
  final VoidCallback onToggleLcdTime;

  @override
  Widget build(BuildContext context) {
    final u = width / 100.0;
    final p = palette;
    final l10n = context.l10n;
    final radius = (u * 3.1).clamp(8.0, 20.0);
    final leftW = width * 0.808;
    final rightW = width - leftW;
    final lidHeadroom = height * 0.115;

    return SizedBox(
      width: width,
      height: height + lidHeadroom,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            top: lidHeadroom,
            left: 0,
            width: width,
            height: height,
            child: Container(
              width: width,
              height: height,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(radius),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(
                      alpha: p.isDarkDesk ? 0.58 : 0.24,
                    ),
                    offset: Offset(u * 4.5, u * 6.5),
                    blurRadius: u * 9.5,
                  ),
                  BoxShadow(
                    color: Colors.black.withValues(
                      alpha: p.isDarkDesk ? 0.50 : 0.22,
                    ),
                    offset: Offset(u * 1.4, u * 2.2),
                    blurRadius: u * 3.2,
                  ),
                  BoxShadow(
                    color: Colors.black.withValues(
                      alpha: p.isDarkDesk ? 0.45 : 0.24,
                    ),
                    offset: Offset(u * 0.35, u * 0.55),
                    blurRadius: u * 0.9,
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(radius),
                child: Row(
                  children: [
                    Container(
                      width: leftW,
                      height: height,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [p.chassisTop, p.chassisBottom],
                        ),
                      ),
                      child: Stack(
                        children: [
                          Positioned.fill(
                            child: IgnorePointer(
                              child: RepaintBoundary(
                                child: CustomPaint(
                                  painter: _ChassisBevelPainter(
                                    palette: p,
                                    cornerRadius: radius,
                                    roundRight: false,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          Positioned(
                            top: height * 0.048,
                            left: (leftW - height * 0.825) / 2,
                            width: height * 0.825,
                            height: height * 0.825,
                            child: RepaintBoundary(
                              child: _CdBaySlot(
                                lidOpen: lidOpen,
                                reducedMotion: reducedMotion,
                                palette: p,
                                mountPulse: mountPulse,
                                onToggleLid: onToggleLid,
                                onTapDisc: onPlayPause,
                                onSwipeNext: onNext,
                                onSwipePrevious: onPrevious,
                              ),
                            ),
                          ),
                          Positioned(
                            left: leftW * 0.068,
                            bottom: height * 0.048,
                            child: ExcludeSemantics(
                              child: RichText(
                                text: TextSpan(
                                  style: TextStyle(
                                    fontSize: (u * 3.3).clamp(11.0, 22.0),
                                    fontWeight: FontWeight.w600,
                                    letterSpacing: u * 0.24,
                                    height: 1.0,
                                  ),
                                  children: [
                                    TextSpan(
                                      text: 'M',
                                      style: TextStyle(color: p.accentOrange),
                                    ),
                                    TextSpan(
                                      text: '701',
                                      style: TextStyle(color: p.inkPrimary),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          Positioned(
                            right: leftW * 0.056,
                            bottom: height * 0.042,
                            child: RepaintBoundary(
                              child: _CdLcdSlot(
                                palette: p,
                                showRemaining: showRemaining,
                                width: leftW * 0.275,
                                height: height * 0.072,
                                onTap: onToggleLcdTime,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      width: (u * 0.55).clamp(1.5, 3.0),
                      height: height,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.centerLeft,
                          end: Alignment.centerRight,
                          colors: [p.seamDark, p.seamLight],
                        ),
                      ),
                    ),
                    Expanded(
                      child: Container(
                        height: height,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [p.chassisRailTop, p.chassisRailBottom],
                          ),
                        ),
                        child: Stack(
                          children: [
                            Positioned.fill(
                              child: IgnorePointer(
                                child: RepaintBoundary(
                                  child: CustomPaint(
                                    painter: _ChassisBevelPainter(
                                      palette: p,
                                      cornerRadius: radius,
                                      roundLeft: false,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            Padding(
                              padding: EdgeInsets.symmetric(
                                vertical: height * 0.08,
                                horizontal: rightW * 0.06,
                              ),
                              child: LayoutBuilder(
                                builder: (context, rail) {
                                  final keysColumn = Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      _CdModeKeySlot(
                                        palette: p,
                                        keySounds: keySounds,
                                        haptics: haptics,
                                        unit: u,
                                        onCycleMode: onCycleMode,
                                      ),
                                      CdPillKey(
                                        key: const ValueKey(
                                          'cd-player.key.stop',
                                        ),
                                        icon: Icons.stop_rounded,
                                        tooltip: l10n.pick(
                                          '停止 / 队列',
                                          'Stop / Queue',
                                          zhTw: '停止 / 佇列',
                                          ja: '停止 / キュー',
                                        ),
                                        palette: p,
                                        keySounds: keySounds,
                                        haptics: haptics,
                                        unit: u,
                                        onPressed: onStop,
                                      ),
                                      CdPillKey(
                                        key: const ValueKey(
                                          'cd-player.key.prev',
                                        ),
                                        icon: Icons.fast_rewind_rounded,
                                        tooltip: l10n.pick(
                                          '上一首',
                                          'Previous',
                                          zhTw: '上一首',
                                          ja: '前の曲',
                                        ),
                                        palette: p,
                                        keySounds: keySounds,
                                        haptics: haptics,
                                        unit: u,
                                        onPressed: onPrevious,
                                      ),
                                      CdPillKey(
                                        key: const ValueKey(
                                          'cd-player.key.next',
                                        ),
                                        icon: Icons.fast_forward_rounded,
                                        tooltip: l10n.pick(
                                          '下一首',
                                          'Next',
                                          zhTw: '下一首',
                                          ja: '次の曲',
                                        ),
                                        palette: p,
                                        keySounds: keySounds,
                                        haptics: haptics,
                                        unit: u,
                                        onPressed: onNext,
                                      ),
                                      _CdPlayKeySlot(
                                        palette: p,
                                        keySounds: keySounds,
                                        haptics: haptics,
                                        unit: u,
                                        onPlayPause: onPlayPause,
                                      ),
                                    ],
                                  );
                                  final volumeRoller = _CdVolumeSlot(
                                    palette: p,
                                    haptics: haptics,
                                    unit: u,
                                    onChanged: onVolumeChanged,
                                  );
                                  if (rail.maxHeight < 155) {
                                    return Center(
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: SizedBox(
                                          width: rail.maxWidth,
                                          child: Column(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              keysColumn,
                                              const SizedBox(height: 6),
                                              volumeRoller,
                                            ],
                                          ),
                                        ),
                                      ),
                                    );
                                  }
                                  return Column(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [keysColumn, volumeRoller],
                                  );
                                },
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            top: 0,
            left: 0,
            width: leftW,
            height: height + lidHeadroom,
            child: RepaintBoundary(
              child: CdAcrylicLid(
                isOpen: lidOpen,
                reducedMotion: reducedMotion,
                palette: p,
                onToggle: onToggleLid,
                width: leftW,
                height: height,
                cornerRadius: radius,
                headroom: lidHeadroom,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
