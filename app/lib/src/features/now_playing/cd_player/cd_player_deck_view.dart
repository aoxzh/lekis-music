import 'dart:async';
import 'dart:math' as math;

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

/// 博朗工业设计风全屏便携 CD 机（`NowPlayingStyle.cdPlayer`，型号 M-701）。
///
/// 采用自然木纹桌面 + 奶油白/深胡桃木实体机身 + 左置 CD 碟仓（固定光源蝴蝶彩虹衍射 +
/// 透明夹持环 + 三爪卡扣中轴 + 3D 透视茶色亚克力开合盖）+ 右置独立控键条
/// （5 枚凹槽药丸按键 + 纵置滚花音量轮）+ 7 段斜体背光 LCD。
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
  /// 默认掀盖呈现完整高光旋转碟面与三爪中轴；点击顶部亚克力边缘或顶栏按钮可优雅合盖。
  bool _lidOpen = true;

  /// 桌面色调：首次打开自动跟随当前深/浅主题（深色默认胡桃木、浅色默认暖橡木），支持手动切换。
  bool _darkDesk = false;
  bool _deskInitialized = false;

  /// 点击 LCD 在“已播时间 / 剩余时间”间切换。
  bool _showRemaining = false;

  /// 换碟落盘动画控制器（切歌时轻抬落回 + 触发机械落锁音效）。
  late final AnimationController _mountAnim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );

  int? _lastTrackId;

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
    // 顺序 -> 列表循环 -> 单曲循环 -> 随机 -> 顺序，与单颗 Mode 键自然对应
    if (playback.shuffle != ShuffleModeDto.off) {
      actions.toggleShuffle();
      return;
    }
    if (playback.repeat == RepeatModeDto.one) {
      actions.cycleRepeat(); // one -> off
      actions.toggleShuffle(); // off -> smart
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
    final playback = ref.watch(playbackProvider);
    final positionMs = ref.watch(throttledPositionProvider);
    final track = ref.watch(currentTrackProvider).value;
    final artwork = ref.watch(currentArtworkProvider).value;
    final keySounds = ref.watch(walkmanKeySoundsProvider);
    final haptics = ref.watch(walkmanHapticsProvider);
    final pane = ref.watch(nowPlayingPaneProvider);
    final actions = ref.read(playerActionsProvider);
    final l10n = context.l10n;

    if (playback.trackId != _lastTrackId) {
      final hadTrack = _lastTrackId != null;
      _lastTrackId = playback.trackId;
      if (hadTrack && playback.trackId != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _triggerMountPulse(keySounds);
        });
      }
    }

    final palette = _darkDesk
        ? CdPlayerPalette.darkWalnut
        : CdPlayerPalette.warmOak;
    final showLyrics = pane == NowPlayingPane.lyrics;

    final elapsedSec = (positionMs / 1000).floor().clamp(0, 5999);
    final remainingSec =
        ((playback.durationMs - positionMs) / 1000).ceil().clamp(0, 5999);
    final lcdSeconds = _showRemaining && playback.durationMs > 0
        ? remainingSec
        : elapsedSec;
    final trackNumber = (playback.queueIndex ?? 0) + (playback.hasTrack ? 1 : 0);
    final volumePercent = (playback.volume * 99).round().clamp(0, 99);

    final coverWidget = ArtworkImage(
      hash: artwork?.hash,
      radius: 0,
      placeholderSeed: track?.id.hashCode ?? 0,
      placeholderLabel: track?.title,
    );

    final modeIcon = playback.shuffle != ShuffleModeDto.off
        ? Icons.shuffle_rounded
        : switch (playback.repeat) {
            RepeatModeDto.one => Icons.repeat_one_rounded,
            RepeatModeDto.all => Icons.repeat_rounded,
            RepeatModeDto.off => Icons.format_list_bulleted_rounded,
          };
    final modeActive =
        playback.shuffle != ShuffleModeDto.off ||
        playback.repeat != RepeatModeDto.off;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: palette.isDarkDesk
          ? SystemUiOverlayStyle.light
          : SystemUiOverlayStyle.dark,
      child: Stack(
        key: const ValueKey('cd-player.view'),
        fit: StackFit.expand,
        children: [
          // 1. 程序化自然木纹桌面背景 + 左上方向窗光
          RepaintBoundary(
            child: CustomPaint(
              painter: WoodDeskPainter(palette: palette),
            ),
          ),

          // 2. 主界面三段式布局（顶栏 + 自适应缩放实体机身 + 底部桌面硬币按钮与曲目信息）
          SafeArea(
            child: Column(
              children: [
                _CdTopBar(
                  palette: palette,
                  lidOpen: _lidOpen,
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

                // 中央舞台：实体 CD 机机身（严格等比缩放，确保任意窗口及 2.0x 字体下零溢出）
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final availW = math.max(0.0, constraints.maxWidth - 28);
                      final availH = math.max(0.0, constraints.maxHeight - 20);
                      // 机身经典宽高比（左方碟仓 + 右侧竖条控键区 ≈ 1.19 : 1）
                      const aspect = 1.19;
                      // 顶部预留 14% 空间给 95.5° 掀开的亚克力上盖，确保永不碰顶栏
                      final maxChassisH = availH / 1.14;
                      final sideBySideLyrics =
                          showLyrics && constraints.maxWidth >= 760;

                      final targetW = sideBySideLyrics
                          ? math
                                .min(
                                  constraints.maxWidth * 0.54 - 24,
                                  maxChassisH * aspect,
                                )
                                .clamp(0.0, 560.0)
                          : math
                                .min(availW, maxChassisH * aspect)
                                .clamp(0.0, 600.0);
                      final targetH = targetW / aspect;
                      if (targetW < 60 || targetH < 50) {
                        return const SizedBox.shrink();
                      }

                      final deckBody = AnimatedBuilder(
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
                              cover: coverWidget,
                              isPlaying: playback.isPlaying,
                              hasTrack: playback.hasTrack,
                              lidOpen: _lidOpen,
                              reducedMotion: widget.lowPower,
                              mountPulse: pulse,
                              trackIndex: trackNumber,
                              lcdSeconds: lcdSeconds,
                              isRemainingTime:
                                  _showRemaining && playback.durationMs > 0,
                              volume: playback.volume,
                              volumePercent: volumePercent,
                              repeat: playback.repeat,
                              shuffle: playback.shuffle,
                              modeIcon: modeIcon,
                              modeActive: modeActive,
                              keySounds: keySounds,
                              haptics: haptics,
                              onToggleLid: () => _toggleLid(keySounds, haptics),
                              onPlayPause: _handlePlayPause,
                              onStop: () => _handleStop(keySounds),
                              onPrevious: actions.previous,
                              onNext: actions.next,
                              onCycleMode: _cyclePlayMode,
                              onVolumeChanged: actions.setVolume,
                              onToggleLcdTime: () {
                                WalkmanFeedback.hapticTap(enabled: haptics);
                                setState(
                                  () => _showRemaining = !_showRemaining,
                                );
                              },
                            ),
                          );
                        },
                      );

                      if (sideBySideLyrics) {
                        return Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 20),
                          child: Row(
                            children: [
                              Expanded(
                                flex: 6,
                                child: Center(child: deckBody),
                              ),
                              const SizedBox(width: 20),
                              Expanded(
                                flex: 4,
                                child: _CdLyricsCard(
                                  palette: palette,
                                  trackId: playback.trackId,
                                  lowPower: widget.lowPower,
                                ),
                              ),
                            ],
                          ),
                        );
                      }

                      return Stack(
                        alignment: Alignment.center,
                        children: [
                          deckBody,
                          if (showLyrics)
                            Positioned.fill(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 20,
                                  vertical: 8,
                                ),
                                child: _CdLyricsCard(
                                  palette: palette,
                                  trackId: playback.trackId,
                                  lowPower: widget.lowPower,
                                ),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ),

                // 底部桌面触感圆钮 + 轻蚀刻曲目信息与进度条
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
                  child: Row(
                    children: [
                      DeskCoinButton(
                        key: const ValueKey('cd-player.coin.queue'),
                        icon: Icons.album_outlined,
                        tooltip: l10n.pick('选碟与队列', 'Discs & Queue'),
                        palette: palette,
                        keySounds: keySounds,
                        haptics: haptics,
                        onPressed: () => showQueueSheet(context),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              track?.title ??
                                  l10n.pick('未装载光盘', 'No Disc Loaded'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                letterSpacing: 0.2,
                                color: palette.deskText,
                              ),
                            ),
                            if (track != null && track.artists.isNotEmpty)
                              Text(
                                track.artists.join(' / '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: palette.deskText.withValues(
                                    alpha: 0.72,
                                  ),
                                ),
                              ),
                            if (playback.hasTrack && playback.durationMs > 0)
                              Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: _CdDeskProgressBar(
                                  palette: palette,
                                  progress: (positionMs / playback.durationMs)
                                      .clamp(0.0, 1.0),
                                  onSeek: (fraction) => actions.seek(
                                    (fraction * playback.durationMs).round(),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      DeskCoinButton(
                        key: const ValueKey('cd-player.coin.lyrics'),
                        icon: showLyrics
                            ? Icons.lyrics_rounded
                            : Icons.lyrics_outlined,
                        tooltip: showLyrics ? l10n.hideLyrics : l10n.lyrics,
                        palette: palette,
                        active: showLyrics,
                        keySounds: keySounds,
                        haptics: haptics,
                        onPressed: () {
                          final next = showLyrics
                              ? NowPlayingPane.cover
                              : NowPlayingPane.lyrics;
                          ref.read(nowPlayingPaneProvider.notifier).set(next);
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 顶栏：关闭播放页、开/合亚克力盖、浅木/胡桃木桌面切换、退出 CD 机模式。
class _CdTopBar extends StatelessWidget {
  const _CdTopBar({
    required this.palette,
    required this.lidOpen,
    required this.onClose,
    required this.onToggleLid,
    required this.onToggleDesk,
    required this.onExit,
  });

  final CdPlayerPalette palette;
  final bool lidOpen;
  final VoidCallback onClose;
  final VoidCallback onToggleLid;
  final VoidCallback onToggleDesk;
  final VoidCallback onExit;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final fg = palette.deskText;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          IconButton(
            key: const ValueKey('cd-player.close'),
            tooltip: l10n.pick('关闭', 'Close'),
            color: fg,
            constraints: const BoxConstraints(
              minWidth: LekisSizes.touchTargetMin,
              minHeight: LekisSizes.touchTargetMin,
            ),
            onPressed: onClose,
            icon: const Icon(Icons.keyboard_arrow_down_rounded),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                key: const ValueKey('cd-player.toggle-lid'),
                tooltip: lidOpen
                    ? l10n.pick('合上亚克力舱盖', 'Close acrylic lid')
                    : l10n.pick('打开亚克力舱盖', 'Open acrylic lid'),
                color: fg,
                constraints: const BoxConstraints(
                  minWidth: LekisSizes.touchTargetMin,
                  minHeight: LekisSizes.touchTargetMin,
                ),
                onPressed: onToggleLid,
                icon: Icon(
                  lidOpen ? Icons.eject_outlined : Icons.layers_outlined,
                  size: 21,
                ),
              ),
              IconButton(
                key: const ValueKey('cd-player.toggle-desk'),
                tooltip: palette.isDarkDesk
                    ? l10n.pick('切换原木浅色桌面', 'Switch to warm oak desk')
                    : l10n.pick('切换胡桃木深色桌面', 'Switch to dark walnut desk'),
                color: fg,
                constraints: const BoxConstraints(
                  minWidth: LekisSizes.touchTargetMin,
                  minHeight: LekisSizes.touchTargetMin,
                ),
                onPressed: onToggleDesk,
                icon: Icon(
                  palette.isDarkDesk
                      ? Icons.wb_sunny_outlined
                      : Icons.dark_mode_outlined,
                  size: 20,
                ),
              ),
              NowPlayingStyleMenuButton(
                key: const ValueKey('cd-player.style-menu'),
                iconColor: fg,
                iconSize: 20,
              ),
              IconButton(
                key: const ValueKey('cd-player.exit'),
                tooltip: l10n.pick('退出 CD 机模式', 'Exit CD Player mode'),
                color: fg,
                constraints: const BoxConstraints(
                  minWidth: LekisSizes.touchTargetMin,
                  minHeight: LekisSizes.touchTargetMin,
                ),
                onPressed: onExit,
                icon: const Icon(Icons.close_fullscreen_rounded, size: 20),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 博朗 M-701 实体机身：
/// 左侧 82% 为方形碟仓机身（带 3D 亚克力盖、底部左侧型号丝印、底部右侧 7 段 LCD），
/// 中间一条精密分模缝，右侧 18% 为略微抬高的垂直控制条（5 枚药丸按键 + 滚花音量轮）。
class _BraunCdChassis extends StatelessWidget {
  const _BraunCdChassis({
    required this.width,
    required this.height,
    required this.palette,
    required this.cover,
    required this.isPlaying,
    required this.hasTrack,
    required this.lidOpen,
    required this.reducedMotion,
    required this.mountPulse,
    required this.trackIndex,
    required this.lcdSeconds,
    required this.isRemainingTime,
    required this.volume,
    required this.volumePercent,
    required this.repeat,
    required this.shuffle,
    required this.modeIcon,
    required this.modeActive,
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
  final Widget cover;
  final bool isPlaying;
  final bool hasTrack;
  final bool lidOpen;
  final bool reducedMotion;
  final double mountPulse;
  final int trackIndex;
  final int lcdSeconds;
  final bool isRemainingTime;
  final double volume;
  final int volumePercent;
  final RepeatModeDto repeat;
  final ShuffleModeDto shuffle;
  final IconData modeIcon;
  final bool modeActive;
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
    final u = width / 100.0; // 等效 CSS cqw
    final p = palette;
    final l10n = context.l10n;
    final radius = (u * 3.1).clamp(8.0, 20.0);
    final leftW = width * 0.808;
    final rightW = width - leftW;
    // 将掀盖所需的顶部净空纳进自身布局盒，确保掀开盖缘完全处于命中测试区域内。
    final lidHeadroom = height * 0.115;

    return SizedBox(
      width: width,
      height: height + lidHeadroom,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // 机身本体（含多层方向投影：复刻 0.35cqw .. 5cqw 7cqw 10cqw 实体厚度感）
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
                  color: Colors.black.withValues(alpha: p.isDarkDesk ? 0.58 : 0.24),
                  offset: Offset(u * 4.5, u * 6.5),
                  blurRadius: u * 9.5,
                ),
                BoxShadow(
                  color: Colors.black.withValues(alpha: p.isDarkDesk ? 0.50 : 0.22),
                  offset: Offset(u * 1.4, u * 2.2),
                  blurRadius: u * 3.2,
                ),
                BoxShadow(
                  color: Colors.black.withValues(alpha: p.isDarkDesk ? 0.45 : 0.24),
                  offset: Offset(u * 0.35, u * 0.55),
                  blurRadius: u * 0.9,
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(radius),
              child: Row(
                children: [
                  // 左侧方形碟仓主壳体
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
                        // 壳体边缘左上高光与右下 AO 厚度边
                        Positioned.fill(
                          child: IgnorePointer(
                            child: CustomPaint(
                              painter: _ChassisBevelPainter(
                                palette: p,
                                cornerRadius: radius,
                                roundRight: false,
                              ),
                            ),
                          ),
                        ),
                        // 中央偏上 CD 碟仓
                        Positioned(
                          top: height * 0.048,
                          left: (leftW - height * 0.825) / 2,
                          width: height * 0.825,
                          height: height * 0.825,
                          child: CdBayWidget(
                            cover: cover,
                            isPlaying: isPlaying,
                            hasTrack: hasTrack,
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
                        // 左下角博朗经典型号丝印：橙色 M + 深炭 701
                        Positioned(
                          left: leftW * 0.068,
                          bottom: height * 0.048,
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
                        // 右下角 7 段斜体背光 LCD 液晶屏
                        Positioned(
                          right: leftW * 0.056,
                          bottom: height * 0.042,
                          child: CdLcdDisplay(
                            palette: p,
                            isPlaying: isPlaying,
                            hasTrack: hasTrack,
                            trackIndex: trackIndex,
                            displaySeconds: lcdSeconds,
                            isRemaining: isRemainingTime,
                            volumePercent: volumePercent,
                            repeat: repeat,
                            shuffle: shuffle,
                            width: leftW * 0.275,
                            height: height * 0.072,
                            onTap: onToggleLcdTime,
                          ),
                        ),
                      ],
                    ),
                  ),

                  // 机身中部垂直分模缝（暗槽 + 右侧亮倒角，营造双模块拼装质感）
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

                  // 右侧微凸控制条（5 枚药丸按键 + 纵置滚花音量轮）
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
                              child: CustomPaint(
                                painter: _ChassisBevelPainter(
                                  palette: p,
                                  cornerRadius: radius,
                                  roundLeft: false,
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
                                final railBody = Column(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        CdPillKey(
                                          key: const ValueKey(
                                            'cd-player.key.mode',
                                          ),
                                          icon: modeIcon,
                                          tooltip: l10n.pick(
                                            '播放模式',
                                            'Play mode',
                                          ),
                                          palette: p,
                                          active: modeActive,
                                          keySounds: keySounds,
                                          haptics: haptics,
                                          unit: u,
                                          onPressed: onCycleMode,
                                        ),
                                        CdPillKey(
                                          key: const ValueKey(
                                            'cd-player.key.stop',
                                          ),
                                          icon: Icons.stop_rounded,
                                          tooltip: l10n.pick(
                                            '停止 / 队列',
                                            'Stop / Queue',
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
                                          tooltip: l10n.pick('下一首', 'Next'),
                                          palette: p,
                                          keySounds: keySounds,
                                          haptics: haptics,
                                          unit: u,
                                          onPressed: onNext,
                                        ),
                                        CdPillKey(
                                          key: const ValueKey(
                                            'cd-player.key.play',
                                          ),
                                          icon: isPlaying
                                              ? Icons.pause_rounded
                                              : Icons.play_arrow_rounded,
                                          tooltip: isPlaying
                                              ? l10n.pick('暂停', 'Pause')
                                              : l10n.pick('播放', 'Play'),
                                          palette: p,
                                          isAccent: true,
                                          keySounds: keySounds,
                                          haptics: haptics,
                                          unit: u,
                                          onPressed: onPlayPause,
                                        ),
                                      ],
                                    ),
                                    CdVolumeRoller(
                                      key: const ValueKey('cd-player.volume'),
                                      volume: volume,
                                      palette: p,
                                      haptics: haptics,
                                      unit: u,
                                      onChanged: onVolumeChanged,
                                    ),
                                  ],
                                );
                                // 极矮横屏窗口下自动等比缩微，确保右侧 5 键 + 滚轮永不溢出。
                                if (rail.maxHeight < 155) {
                                  return Center(
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: SizedBox(
                                        width: rail.maxWidth,
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            railBody.children.first,
                                            const SizedBox(height: 6),
                                            railBody.children.last,
                                          ],
                                        ),
                                      ),
                                    ),
                                  );
                                }
                                return railBody;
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

          // 顶层 3D 茶色半透明亚克力上盖（精准覆盖左侧方形碟仓壳体及上方掀开热区）
          Positioned(
            top: 0,
            left: 0,
            width: leftW,
            height: height + lidHeadroom,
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
        ],
      ),
    );
  }
}
