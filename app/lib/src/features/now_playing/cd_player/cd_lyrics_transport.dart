part of 'cd_player_deck_view.dart';

/// Cohesive narrow lyrics bottom console: full-width etched seek bar with
/// tabular timestamps + balanced tactile transport controls & desk coins.
class _CdLyricsTransportFooter extends ConsumerWidget {
  const _CdLyricsTransportFooter({
    super.key,
    required this.palette,
    required this.compactHeight,
    required this.keySounds,
    required this.haptics,
    required this.onOpenQueue,
    required this.onPrevious,
    required this.onPlayPause,
    required this.onNext,
    required this.onToggleLyrics,
  });

  final CdPlayerPalette palette;
  final bool compactHeight;
  final bool keySounds;
  final bool haptics;
  final VoidCallback onOpenQueue;
  final VoidCallback onPrevious;
  final VoidCallback onPlayPause;
  final VoidCallback onNext;
  final VoidCallback onToggleLyrics;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final isPlaying = ref.watch(playbackProvider.select((s) => s.isPlaying));
    final sideButtonSize = compactHeight ? 36.0 : 40.0;
    final playButtonSize = compactHeight ? 42.0 : 48.0;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        compactHeight ? 2 : 4,
        20,
        compactHeight ? 8 : 14,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _CdLyricsProgressRow(palette: palette),
          SizedBox(height: compactHeight ? 2 : 4),
          Row(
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
              const Spacer(),
              _CdTactileTransportButton(
                key: const ValueKey('cd-player.lyrics.prev'),
                icon: Icons.skip_previous_rounded,
                tooltip: l10n.pick('上一首', 'Previous', zhTw: '上一首', ja: '前の曲'),
                size: sideButtonSize,
                palette: palette,
                keySounds: keySounds,
                haptics: haptics,
                onPressed: onPrevious,
              ),
              const SizedBox(width: 12),
              _CdTactileTransportButton(
                key: const ValueKey('cd-player.lyrics.play'),
                icon: isPlaying
                    ? Icons.pause_rounded
                    : Icons.play_arrow_rounded,
                tooltip: isPlaying
                    ? l10n.pick('暂停', 'Pause', zhTw: '暫停', ja: '一時停止')
                    : l10n.pick('播放', 'Play', zhTw: '播放', ja: '再生'),
                size: playButtonSize,
                isAccent: true,
                palette: palette,
                keySounds: keySounds,
                haptics: haptics,
                onPressed: onPlayPause,
              ),
              const SizedBox(width: 12),
              _CdTactileTransportButton(
                key: const ValueKey('cd-player.lyrics.next'),
                icon: Icons.skip_next_rounded,
                tooltip: l10n.pick('下一首', 'Next', zhTw: '下一首', ja: '次の曲'),
                size: sideButtonSize,
                palette: palette,
                keySounds: keySounds,
                haptics: haptics,
                onPressed: onNext,
              ),
              const Spacer(),
              DeskCoinButton(
                key: const ValueKey('cd-player.coin.lyrics'),
                icon: Icons.lyrics_rounded,
                tooltip: l10n.hideLyrics,
                palette: palette,
                active: true,
                keySounds: keySounds,
                haptics: haptics,
                onPressed: onToggleLyrics,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CdLyricsProgressRow extends ConsumerWidget {
  const _CdLyricsProgressRow({required this.palette});

  final CdPlayerPalette palette;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (hasTrack, durationMs) = ref.watch(
      playbackProvider.select((s) => (s.hasTrack, s.durationMs)),
    );
    if (!hasTrack || durationMs <= 0) return const SizedBox.shrink();
    final positionMs = ref.watch(throttledPositionProvider);
    final actions = ref.read(playerActionsProvider);
    final timeStyle = TextStyle(
      fontSize: 11,
      fontWeight: FontWeight.w500,
      fontFeatures: LekisText.tabularFigures,
      color: palette.lyricsInk.withValues(alpha: 0.64),
    );

    return Row(
      children: [
        SizedBox(
          width: 40,
          child: Text(
            formatLyricTimestamp(positionMs),
            maxLines: 1,
            softWrap: false,
            style: timeStyle,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _CdDeskProgressBar(
            palette: palette,
            progress: (positionMs / durationMs).clamp(0.0, 1.0),
            durationMs: durationMs,
            maxWidth: double.infinity,
            trackColor: palette.lyricsInk.withValues(alpha: 0.20),
            accentColor: palette.lyricsAccent,
            onSeek: (fraction) => actions.seek((fraction * durationMs).round()),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 40,
          child: Text(
            formatLyricTimestamp(durationMs),
            maxLines: 1,
            softWrap: false,
            textAlign: TextAlign.end,
            style: timeStyle,
          ),
        ),
      ],
    );
  }
}

/// Tactile Braun-styled circular transport key for narrow lyrics mode.
class _CdTactileTransportButton extends StatefulWidget {
  const _CdTactileTransportButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.size,
    required this.palette,
    required this.onPressed,
    this.isAccent = false,
    this.keySounds = true,
    this.haptics = true,
  });

  final IconData icon;
  final String tooltip;
  final double size;
  final CdPlayerPalette palette;
  final VoidCallback onPressed;
  final bool isAccent;
  final bool keySounds;
  final bool haptics;

  @override
  State<_CdTactileTransportButton> createState() =>
      _CdTactileTransportButtonState();
}

class _CdTactileTransportButtonState extends State<_CdTactileTransportButton> {
  bool _pressed = false;
  bool _focused = false;

  void _activate() {
    WalkmanFeedback.playSound(
      MechSoundKindDto.keyDown,
      enabled: widget.keySounds,
    );
    WalkmanFeedback.hapticDown(enabled: widget.haptics);
    widget.onPressed();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final size = widget.size;
    final decoration = widget.isAccent
        ? BoxDecoration(
            shape: BoxShape.circle,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: _pressed
                  ? [
                      Color.lerp(p.accentOrange, Colors.black, 0.14)!,
                      p.accentOrangeDeep,
                    ]
                  : [p.accentOrange, p.accentOrangeDeep],
            ),
            border: Border.all(
              color: _focused
                  ? Colors.white.withValues(alpha: 0.90)
                  : Colors.white.withValues(alpha: 0.28),
              width: _focused ? 1.8 : 1.0,
            ),
            boxShadow: _pressed
                ? [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.24),
                      offset: const Offset(0, 1),
                      blurRadius: 2,
                    ),
                  ]
                : [
                    BoxShadow(
                      color: p.accentOrangeDeep.withValues(alpha: 0.36),
                      offset: const Offset(0, 4),
                      blurRadius: 10,
                    ),
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.22),
                      offset: const Offset(0, 2),
                      blurRadius: 4,
                    ),
                  ],
          )
        : BoxDecoration(
            shape: BoxShape.circle,
            color: _pressed
                ? p.lyricsInk.withValues(alpha: 0.14)
                : p.lyricsInk.withValues(alpha: 0.06),
            border: Border.all(
              color: _focused
                  ? p.lyricsAccent
                  : p.lyricsInk.withValues(alpha: 0.12),
              width: _focused ? 1.6 : 0.9,
            ),
          );

    return Tooltip(
      message: widget.tooltip,
      child: FocusableActionDetector(
        onShowFocusHighlight: (focused) => setState(() => _focused = focused),
        shortcuts: const <ShortcutActivator, Intent>{
          SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
          SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
        },
        actions: <Type, Action<Intent>>{
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              _activate();
              return null;
            },
          ),
        },
        child: Semantics(
          button: true,
          label: widget.tooltip,
          onTap: _activate,
          excludeSemantics: true,
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (_) {
                setState(() => _pressed = true);
                WalkmanFeedback.playSound(
                  MechSoundKindDto.keyDown,
                  enabled: widget.keySounds,
                );
                WalkmanFeedback.hapticDown(enabled: widget.haptics);
              },
              onTapUp: (_) {
                setState(() => _pressed = false);
                WalkmanFeedback.playSound(
                  MechSoundKindDto.keyUp,
                  enabled: widget.keySounds,
                );
                WalkmanFeedback.hapticUp(enabled: widget.haptics);
                widget.onPressed();
              },
              onTapCancel: () {
                if (_pressed) setState(() => _pressed = false);
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 70),
                width: size,
                height: size,
                transform: Matrix4.translationValues(
                  0,
                  _pressed ? 1.0 : 0.0,
                  0,
                ),
                decoration: decoration,
                child: Icon(
                  widget.icon,
                  size: widget.isAccent ? size * 0.56 : size * 0.55,
                  color: widget.isAccent
                      ? Colors.white
                      : p.lyricsInk.withValues(alpha: 0.88),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
