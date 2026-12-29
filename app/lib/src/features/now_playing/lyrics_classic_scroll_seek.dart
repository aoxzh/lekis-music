part of 'lyrics_classic.dart';

/// Formats a lyric timestamp as `mm:ss` (or `h:mm:ss` for tracks >= 1 hour)
/// so the scroll-to-seek guide pill keeps a steady width while scrolling.
String formatLyricTimestamp(int ms) {
  final clamped = ms < 0 ? 0 : ms;
  final totalSeconds = clamped ~/ 1000;
  final hours = totalSeconds ~/ 3600;
  final minutes = (totalSeconds % 3600) ~/ 60;
  final seconds = totalSeconds % 60;
  final mm = minutes.toString().padLeft(2, '0');
  final ss = seconds.toString().padLeft(2, '0');
  return hours > 0 ? '$hours:$mm:$ss' : '$mm:$ss';
}

/// Center-line scroll-to-seek guide shown while the user manually scrolls
/// synced lyrics. Uses a dedicated [AnimationController] + [FadeTransition]
/// (unmounted when dismissed) so idle lyrics pay zero layer or ticker cost.
class _ScrollSeekGuide extends StatefulWidget {
  const _ScrollSeekGuide({
    required this.visible,
    required this.focusedLine,
    required this.lines,
    required this.horizontalPadding,
    required this.lowPower,
    required this.onSeek,
  });

  final bool visible;
  final ValueListenable<int?> focusedLine;
  final List<LyricLine> lines;
  final double horizontalPadding;
  final bool lowPower;
  final ValueChanged<int> onSeek;

  @override
  State<_ScrollSeekGuide> createState() => _ScrollSeekGuideState();
}

class _ScrollSeekGuideState extends State<_ScrollSeekGuide>
    with SingleTickerProviderStateMixin {
  late final AnimationController _fade = AnimationController(
    vsync: this,
    duration: LekisMotion.fast,
    value: widget.visible ? 1.0 : 0.0,
  )..addStatusListener(_onFadeStatus);

  late final CurvedAnimation _curvedFade = CurvedAnimation(
    parent: _fade,
    curve: Curves.easeOutCubic,
    reverseCurve: Curves.easeInCubic,
  );

  int? _lastLineIndex;

  @override
  void initState() {
    super.initState();
    _lastLineIndex = widget.focusedLine.value;
    widget.focusedLine.addListener(_onFocusedChange);
  }

  @override
  void didUpdateWidget(covariant _ScrollSeekGuide oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusedLine != widget.focusedLine) {
      oldWidget.focusedLine.removeListener(_onFocusedChange);
      widget.focusedLine.addListener(_onFocusedChange);
      _lastLineIndex = widget.focusedLine.value ?? _lastLineIndex;
    }
    if (oldWidget.visible != widget.visible) {
      final instant =
          widget.lowPower || MediaQuery.disableAnimationsOf(context);
      if (instant) {
        _fade.value = widget.visible ? 1.0 : 0.0;
      } else if (widget.visible) {
        _fade.forward();
      } else {
        _fade.reverse();
      }
    }
  }

  void _onFocusedChange() {
    final next = widget.focusedLine.value;
    if (next != null) {
      _lastLineIndex = next;
    }
  }

  void _onFadeStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed && mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    widget.focusedLine.removeListener(_onFocusedChange);
    _fade.removeStatusListener(_onFadeStatus);
    _curvedFade.dispose();
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.visible && _fade.isDismissed) {
      return const SizedBox.shrink();
    }
    final colors = context.lekisColors;
    final surface = context.lekisSurface;
    final theme = Theme.of(context);
    final hairlineColor = theme.colorScheme.onSurface;
    final borderColor = surface.onMedia ? surface.panelBorder : colors.outline;

    return RepaintBoundary(
      child: FadeTransition(
        opacity: _curvedFade,
        child: ValueListenableBuilder<int?>(
          valueListenable: widget.focusedLine,
          builder: (context, activeIdx, _) {
            final index = activeIdx ?? _lastLineIndex;
            if (index == null || index < 0 || index >= widget.lines.length) {
              return const SizedBox.shrink();
            }
            final line = widget.lines[index];
            final timestamp = formatLyricTimestamp(line.startMs);
            final seekLabel = context.l10n.arb.nowPlayingSeekToLyricLine(
              timestamp,
            );

            return Padding(
              key: const ValueKey('lyrics.scroll-seek-guide'),
              padding: EdgeInsets.symmetric(
                horizontal: widget.horizontalPadding * 0.75,
              ),
              child: Row(
                children: [
                  IgnorePointer(
                    child: Material(
                      key: const ValueKey('lyrics.scroll-seek-timestamp'),
                      color: colors.surfaceElevated.withValues(alpha: 0.92),
                      elevation: 0,
                      shape: StadiumBorder(
                        side: BorderSide(color: borderColor),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: LekisSpacing.sm + LekisSpacing.xxs,
                          vertical: LekisSpacing.xs,
                        ),
                        child: Text(
                          timestamp,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.onSurface,
                            fontWeight: FontWeight.w600,
                            fontFeatures: LekisText.tabularFigures,
                          ),
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: IgnorePointer(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: LekisSpacing.sm,
                        ),
                        child: SizedBox(
                          height: 1,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                colors: [
                                  hairlineColor.withValues(alpha: 0.28),
                                  hairlineColor.withValues(alpha: 0.08),
                                  hairlineColor.withValues(alpha: 0.08),
                                  hairlineColor.withValues(alpha: 0.28),
                                ],
                                stops: const [0.0, 0.22, 0.78, 1.0],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Semantics(
                    button: true,
                    label: seekLabel,
                    child: Tooltip(
                      message: seekLabel,
                      child: Material(
                        color: Color.alphaBlend(
                          colors.accentSoft,
                          colors.surfaceElevated,
                        ),
                        elevation: 0,
                        shape: StadiumBorder(
                          side: BorderSide(
                            color: colors.accent.withValues(alpha: 0.55),
                          ),
                        ),
                        child: InkWell(
                          key: const ValueKey('lyrics.scroll-seek-button'),
                          customBorder: const StadiumBorder(),
                          onTap: () => widget.onSeek(index),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(
                              minWidth: 40,
                              minHeight: 34,
                            ),
                            child: Center(
                              widthFactor: 1,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal:
                                      LekisSpacing.sm + LekisSpacing.xxs,
                                  vertical: LekisSpacing.xs + LekisSpacing.xxs,
                                ),
                                child: Icon(
                                  Icons.play_arrow_rounded,
                                  size: 18,
                                  color: theme.colorScheme.onSecondaryContainer,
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
            );
          },
        ),
      ),
    );
  }
}
