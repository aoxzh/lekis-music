part of 'cd_player_deck_view.dart';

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
            tooltip: l10n.pick('关闭', 'Close', zhTw: '關閉', ja: '閉じる'),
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
                    ? l10n.pick(
                        '合上亚克力舱盖',
                        'Close acrylic lid',
                        zhTw: '闔上壓克力艙蓋',
                        ja: 'アクリル蓋を閉じる',
                      )
                    : l10n.pick(
                        '打开亚克力舱盖',
                        'Open acrylic lid',
                        zhTw: '開啟壓克力艙蓋',
                        ja: 'アクリル蓋を開く',
                      ),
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
                    ? l10n.pick(
                        '切换原木浅色桌面',
                        'Switch to warm oak desk',
                        zhTw: '切換原木淺色桌面',
                        ja: 'オーク明色デスクに切替',
                      )
                    : l10n.pick(
                        '切换胡桃木深色桌面',
                        'Switch to dark walnut desk',
                        zhTw: '切換胡桃木深色桌面',
                        ja: 'ウォールナット暗色デスクに切替',
                      ),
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
                tooltip: l10n.pick(
                  '退出 CD 机模式',
                  'Exit CD Player mode',
                  zhTw: '退出 CD 機模式',
                  ja: 'CD プレーヤーモードを終了',
                ),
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

class _CdBaySlot extends ConsumerWidget {
  const _CdBaySlot({
    required this.lidOpen,
    required this.reducedMotion,
    required this.palette,
    required this.mountPulse,
    required this.onToggleLid,
    required this.onTapDisc,
    required this.onSwipeNext,
    required this.onSwipePrevious,
  });

  final bool lidOpen;
  final bool reducedMotion;
  final CdPlayerPalette palette;
  final double mountPulse;
  final VoidCallback onToggleLid;
  final VoidCallback onTapDisc;
  final VoidCallback onSwipeNext;
  final VoidCallback onSwipePrevious;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (isPlaying, hasTrack) = ref.watch(
      playbackProvider.select((s) => (s.isPlaying, s.hasTrack)),
    );
    final track = ref.watch(currentTrackProvider).value;
    final artwork = ref.watch(currentArtworkProvider).value;
    final coverWidget = ArtworkImage(
      hash: artwork?.hash,
      radius: 0,
      placeholderSeed: track?.id.hashCode ?? 0,
      placeholderLabel: track?.title,
    );

    return CdBayWidget(
      cover: coverWidget,
      isPlaying: isPlaying,
      hasTrack: hasTrack,
      lidOpen: lidOpen,
      reducedMotion: reducedMotion,
      palette: palette,
      mountPulse: mountPulse,
      onToggleLid: onToggleLid,
      onTapDisc: onTapDisc,
      onSwipeNext: onSwipeNext,
      onSwipePrevious: onSwipePrevious,
    );
  }
}

class _CdLcdSlot extends ConsumerWidget {
  const _CdLcdSlot({
    required this.palette,
    required this.showRemaining,
    required this.width,
    required this.height,
    required this.onTap,
  });

  final CdPlayerPalette palette;
  final bool showRemaining;
  final double width;
  final double height;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (
      isPlaying,
      hasTrack,
      queueIndex,
      durationMs,
      volume,
      repeat,
      shuffle,
    ) = ref.watch(
      playbackProvider.select(
        (s) => (
          s.isPlaying,
          s.hasTrack,
          s.queueIndex,
          s.durationMs,
          s.volume,
          s.repeat,
          s.shuffle,
        ),
      ),
    );
    final positionMs = ref.watch(
      throttledPositionProvider.select((ms) => (ms ~/ 1000) * 1000),
    );
    final elapsedSec = (positionMs / 1000).floor().clamp(0, 5999);
    final remainingSec = ((durationMs - positionMs) / 1000).ceil().clamp(
      0,
      5999,
    );
    final lcdSeconds = showRemaining && durationMs > 0
        ? remainingSec
        : elapsedSec;
    final trackNumber = (queueIndex ?? 0) + (hasTrack ? 1 : 0);
    final volumePercent = (volume * 99).round().clamp(0, 99);

    return CdLcdDisplay(
      palette: palette,
      isPlaying: isPlaying,
      hasTrack: hasTrack,
      trackIndex: trackNumber,
      displaySeconds: lcdSeconds,
      isRemaining: showRemaining && durationMs > 0,
      volumePercent: volumePercent,
      repeat: repeat,
      shuffle: shuffle,
      width: width,
      height: height,
      onTap: onTap,
    );
  }
}

class _CdModeKeySlot extends ConsumerWidget {
  const _CdModeKeySlot({
    required this.palette,
    required this.keySounds,
    required this.haptics,
    required this.unit,
    required this.onCycleMode,
  });

  final CdPlayerPalette palette;
  final bool keySounds;
  final bool haptics;
  final double unit;
  final VoidCallback onCycleMode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (repeat, shuffle) = ref.watch(
      playbackProvider.select((s) => (s.repeat, s.shuffle)),
    );
    final modeIcon = shuffle != ShuffleModeDto.off
        ? Icons.shuffle_rounded
        : switch (repeat) {
            RepeatModeDto.one => Icons.repeat_one_rounded,
            RepeatModeDto.all => Icons.repeat_rounded,
            RepeatModeDto.off => Icons.format_list_bulleted_rounded,
          };
    final modeActive =
        shuffle != ShuffleModeDto.off || repeat != RepeatModeDto.off;

    return CdPillKey(
      key: const ValueKey('cd-player.key.mode'),
      icon: modeIcon,
      tooltip: context.l10n.pick(
        '播放模式',
        'Play mode',
        zhTw: '播放模式',
        ja: '再生モード',
      ),
      palette: palette,
      active: modeActive,
      keySounds: keySounds,
      haptics: haptics,
      unit: unit,
      onPressed: onCycleMode,
    );
  }
}

class _CdPlayKeySlot extends ConsumerWidget {
  const _CdPlayKeySlot({
    required this.palette,
    required this.keySounds,
    required this.haptics,
    required this.unit,
    required this.onPlayPause,
  });

  final CdPlayerPalette palette;
  final bool keySounds;
  final bool haptics;
  final double unit;
  final VoidCallback onPlayPause;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isPlaying = ref.watch(playbackProvider.select((s) => s.isPlaying));
    return CdPillKey(
      key: const ValueKey('cd-player.key.play'),
      icon: isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
      tooltip: isPlaying
          ? context.l10n.pick('暂停', 'Pause', zhTw: '暫停', ja: '一時停止')
          : context.l10n.pick('播放', 'Play', zhTw: '播放', ja: '再生'),
      palette: palette,
      isAccent: true,
      keySounds: keySounds,
      haptics: haptics,
      unit: unit,
      onPressed: onPlayPause,
    );
  }
}

class _CdVolumeSlot extends ConsumerWidget {
  const _CdVolumeSlot({
    required this.palette,
    required this.haptics,
    required this.unit,
    required this.onChanged,
  });

  final CdPlayerPalette palette;
  final bool haptics;
  final double unit;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final volume = ref.watch(playbackProvider.select((s) => s.volume));
    return CdVolumeRoller(
      key: const ValueKey('cd-player.volume'),
      volume: volume,
      palette: palette,
      haptics: haptics,
      unit: unit,
      onChanged: onChanged,
    );
  }
}

class _CdLyricsSlot extends ConsumerWidget {
  const _CdLyricsSlot({required this.palette, required this.lowPower});

  final CdPlayerPalette palette;
  final bool lowPower;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trackId = ref.watch(playbackProvider.select((s) => s.trackId));
    return _CdLyricsCard(
      palette: palette,
      trackId: trackId,
      lowPower: lowPower,
    );
  }
}

class _CdDeskFooter extends ConsumerWidget {
  const _CdDeskFooter({
    required this.palette,
    required this.showLyrics,
    required this.keySounds,
    required this.haptics,
    required this.onOpenQueue,
    required this.onToggleLyrics,
  });

  final CdPlayerPalette palette;
  final bool showLyrics;
  final bool keySounds;
  final bool haptics;
  final VoidCallback onOpenQueue;
  final VoidCallback onToggleLyrics;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final track = ref.watch(currentTrackProvider).value;

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
      child: Row(
        children: [
          DeskCoinButton(
            key: const ValueKey('cd-player.coin.queue'),
            icon: Icons.album_outlined,
            tooltip: l10n.pick(
              '选碟与队列',
              'Discs & Queue',
              zhTw: '選碟與佇列',
              ja: 'ディスクとキュー',
            ),
            palette: palette,
            keySounds: keySounds,
            haptics: haptics,
            onPressed: onOpenQueue,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  track?.title ??
                      l10n.pick(
                        '未装载光盘',
                        'No Disc Loaded',
                        zhTw: '未裝載光碟',
                        ja: 'ディスクなし',
                      ),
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
                      color: palette.deskText.withValues(alpha: 0.72),
                    ),
                  ),
                _CdDeskProgressSlot(palette: palette),
              ],
            ),
          ),
          const SizedBox(width: 12),
          DeskCoinButton(
            key: const ValueKey('cd-player.coin.lyrics'),
            icon: showLyrics ? Icons.lyrics_rounded : Icons.lyrics_outlined,
            tooltip: showLyrics ? l10n.hideLyrics : l10n.lyrics,
            palette: palette,
            active: showLyrics,
            keySounds: keySounds,
            haptics: haptics,
            onPressed: onToggleLyrics,
          ),
        ],
      ),
    );
  }
}

class _CdDeskProgressSlot extends ConsumerWidget {
  const _CdDeskProgressSlot({required this.palette});

  final CdPlayerPalette palette;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (hasTrack, durationMs) = ref.watch(
      playbackProvider.select((s) => (s.hasTrack, s.durationMs)),
    );
    if (!hasTrack || durationMs <= 0) return const SizedBox.shrink();
    final positionMs = ref.watch(throttledPositionProvider);
    final actions = ref.read(playerActionsProvider);
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: _CdDeskProgressBar(
        palette: palette,
        progress: (positionMs / durationMs).clamp(0.0, 1.0),
        durationMs: durationMs,
        onSeek: (fraction) => actions.seek((fraction * durationMs).round()),
      ),
    );
  }
}

/// 机身外壳倒角光影绘制器：模拟顶部/左侧亮边与底部/右侧 3D 厚度折边。
class _ChassisBevelPainter extends CustomPainter {
  const _ChassisBevelPainter({
    required this.palette,
    required this.cornerRadius,
    this.roundLeft = true,
    this.roundRight = true,
  });

  final CdPlayerPalette palette;
  final double cornerRadius;
  final bool roundLeft;
  final bool roundRight;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndCorners(
      rect.deflate(0.75),
      topLeft: roundLeft ? Radius.circular(cornerRadius) : Radius.zero,
      bottomLeft: roundLeft ? Radius.circular(cornerRadius) : Radius.zero,
      topRight: roundRight ? Radius.circular(cornerRadius) : Radius.zero,
      bottomRight: roundRight ? Radius.circular(cornerRadius) : Radius.zero,
    );

    canvas.drawRect(
      Rect.fromLTWH(0, size.height * 0.94, size.width, size.height * 0.06),
      Paint()
        ..shader =
            LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.transparent,
                palette.chassisAoShadow.withValues(alpha: 0.65),
              ],
            ).createShader(
              Rect.fromLTWH(
                0,
                size.height * 0.94,
                size.width,
                size.height * 0.06,
              ),
            ),
    );

    canvas.drawRRect(
      rrect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            palette.chassisRimHighlight,
            Colors.transparent,
            palette.chassisAoShadow,
          ],
          stops: const [0.0, 0.46, 1.0],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_ChassisBevelPainter old) =>
      old.palette != palette || old.cornerRadius != cornerRadius;
}

/// 桌面底栏轻蚀刻细线进度条（支持点按、拖拽与键盘方向键精准定位）。
class _CdDeskProgressBar extends StatefulWidget {
  const _CdDeskProgressBar({
    required this.palette,
    required this.progress,
    required this.durationMs,
    required this.onSeek,
  });

  final CdPlayerPalette palette;
  final double progress;
  final int durationMs;
  final ValueChanged<double> onSeek;

  @override
  State<_CdDeskProgressBar> createState() => _CdDeskProgressBarState();
}

class _CdDeskProgressBarState extends State<_CdDeskProgressBar> {
  double? _dragFraction;

  void _updateAt(double localX, double width) {
    if (width <= 0) return;
    setState(() => _dragFraction = (localX / width).clamp(0.0, 1.0));
  }

  void _stepBy(double delta) {
    widget.onSeek((widget.progress + delta).clamp(0.0, 1.0));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final value = (_dragFraction ?? widget.progress).clamp(0.0, 1.0);
    final pct = (value * 100).round();

    return Focus(
      onKeyEvent: (_, event) {
        if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
          return KeyEventResult.ignored;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
          _stepBy(0.05);
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
          _stepBy(-0.05);
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Semantics(
        slider: true,
        label: l10n.pick('播放进度', 'Playback progress', zhTw: '播放進度', ja: '再生位置'),
        value: '$pct%',
        increasedValue: '${(pct + 5).clamp(0, 100)}%',
        decreasedValue: '${(pct - 5).clamp(0, 100)}%',
        onIncrease: () => _stepBy(0.05),
        onDecrease: () => _stepBy(-0.05),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 320),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final w = constraints.maxWidth;
              return GestureDetector(
                key: const ValueKey('cd-player.progress'),
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) {
                  if (w <= 0) return;
                  widget.onSeek((d.localPosition.dx / w).clamp(0.0, 1.0));
                },
                onHorizontalDragStart: (d) => _updateAt(d.localPosition.dx, w),
                onHorizontalDragUpdate: (d) => _updateAt(d.localPosition.dx, w),
                onHorizontalDragEnd: (_) {
                  final target = _dragFraction;
                  setState(() => _dragFraction = null);
                  if (target != null) widget.onSeek(target);
                },
                onHorizontalDragCancel: () =>
                    setState(() => _dragFraction = null),
                child: SizedBox(
                  height: 34,
                  child: Center(
                    child: Stack(
                      clipBehavior: Clip.none,
                      alignment: Alignment.centerLeft,
                      children: [
                        Container(
                          height: 2.6,
                          width: w,
                          decoration: BoxDecoration(
                            color: widget.palette.deskText.withValues(
                              alpha: 0.22,
                            ),
                            borderRadius: BorderRadius.circular(1.3),
                          ),
                        ),
                        Container(
                          height: 2.6,
                          width: w * value,
                          decoration: BoxDecoration(
                            color: widget.palette.accentOrange,
                            borderRadius: BorderRadius.circular(1.3),
                          ),
                        ),
                        Positioned(
                          left:
                              (w * value - (_dragFraction != null ? 6.0 : 4.0))
                                  .clamp(0.0, math.max(0.0, w - 8.0)),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 90),
                            width: _dragFraction != null ? 12 : 8,
                            height: _dragFraction != null ? 12 : 8,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: widget.palette.accentOrange,
                              border: Border.all(
                                color: Colors.white.withValues(
                                  alpha: _dragFraction != null ? 0.85 : 0.45,
                                ),
                                width: 1.0,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: widget.palette.accentOrange.withValues(
                                    alpha: _dragFraction != null ? 0.45 : 0.0,
                                  ),
                                  blurRadius: _dragFraction != null ? 8 : 0,
                                  spreadRadius: _dragFraction != null ? 1.5 : 0,
                                ),
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.28),
                                  blurRadius: 3,
                                  offset: const Offset(0, 1),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// CD 机桌面歌词浮层卡片（与浅木/胡桃木桌面融合的磨砂玻璃卡片）。
class _CdLyricsCard extends StatelessWidget {
  const _CdLyricsCard({
    required this.palette,
    required this.trackId,
    required this.lowPower,
  });

  final CdPlayerPalette palette;
  final int? trackId;
  final bool lowPower;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: palette.isDarkDesk
            ? const Color(0xD91A1410)
            : const Color(0xE0261C14),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.14),
          width: 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.30),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: Theme(
          data: lekisOnMediaTheme(
            scene: const Color(0xFF1A1410),
            foreground: const Color(0xFFF8F5FC),
            accent: palette.accentOrange,
            onAccent: const Color(0xFF1A1410),
          ),
          child: LyricsView(
            key: ValueKey('cd-lyrics-$trackId'),
            trackId: trackId,
            compact: true,
            lowPower: lowPower,
          ),
        ),
      ),
    );
  }
}
