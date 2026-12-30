part of 'lyrics_classic.dart';

/// Formats a lyric timestamp as `mm:ss` (or `h:mm:ss` for tracks >= 1 hour)
/// with tabular figures for crisp, non-jittering row hover timestamps.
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

/// A single synced lyric row with Apple Music / Spotify direct-click seek,
/// soft frosted hover glass pill (`14 dp` radius), progressive distance blur
/// that clears while hovering/browsing, and a clean trailing tabular-figures
/// timestamp on hover that never overlaps the lyric characters.
class _LyricLineTile extends StatefulWidget {
  const _LyricLineTile({
    super.key,
    required this.index,
    required this.line,
    required this.nextStartMs,
    required this.style,
    required this.distance,
    required this.blur,
    required this.browsing,
    required this.showHoverTimestamp,
    required this.lowPower,
    this.presentation = LyricsPresentation.classic,
    this.allowHoverHighlight = true,
    required this.onTap,
  });

  final int index;
  final LyricLine line;
  final int? nextStartMs;
  final TextStyle style;

  /// Line index minus the active index (`0` = currently playing).
  final int distance;
  final bool blur;

  /// True while the user is hovering the lyrics area or scrolling manually.
  final bool browsing;

  /// Reserves a neat trailing timestamp slot on desktop/wide viewports so
  /// hovering reveals the line's time without shifting or overlapping text.
  final bool showHoverTimestamp;
  final bool lowPower;
  final LyricsPresentation presentation;
  final bool allowHoverHighlight;
  final VoidCallback onTap;

  @override
  State<_LyricLineTile> createState() => _LyricLineTileState();
}

class _LyricLineTileState extends State<_LyricLineTile> {
  bool _hovered = false;
  bool _pressed = false;

  bool get _active => widget.distance == 0;
  bool get _isCdLiner => widget.presentation == LyricsPresentation.cdLiner;
  bool get _showHovered => _hovered && widget.allowHoverHighlight;

  double _targetOpacity() {
    if (_isCdLiner) {
      if (_active) return _cdLinerOpacity(0);
      if (_pressed) return 0.86;
      if (_showHovered) return 0.78;
      final base = _cdLinerOpacity(widget.distance);
      return widget.browsing ? math.max(base, 0.42) : base;
    }
    if (_active) return _lineOpacity(0);
    if (_hovered || _pressed) return 0.92;
    final base = _lineOpacity(widget.distance);
    return widget.browsing ? math.max(base, 0.52) : base;
  }

  @override
  Widget build(BuildContext context) {
    final line = widget.line;
    // Empty lines mark instrumental breaks: breathing dots when long enough.
    if (line.isInstrumental) {
      final end = widget.nextStartMs;
      if (end == null || end - line.startMs < _interludeMinMs) {
        return const SizedBox(height: LekisSpacing.lg);
      }
      return _InterludeDots(
        style: widget.style,
        active: _active,
        startMs: line.startMs,
        endMs: end,
      );
    }

    final translation = line.translation;
    final rawFg =
        widget.style.color ??
        DefaultTextStyle.of(context).style.color ??
        Colors.white;
    // In Classic mode, snap light ink to crisp pure white on dark backdrops;
    // in CD Liner mode preserve the warm ivory / deep espresso wood-desk ink.
    final fg = !_isCdLiner && rawFg.computeLuminance() > 0.5
        ? Colors.white
        : rawFg;
    final baseStyle = _isCdLiner
        ? widget.style.copyWith(
            fontWeight: _active ? FontWeight.w700 : FontWeight.w500,
            height: 1.42,
            letterSpacing: _active ? -0.15 : 0.0,
          )
        : widget.style.copyWith(
            fontWeight: _active ? FontWeight.w800 : FontWeight.w700,
            height: 1.28,
            letterSpacing: _active ? -0.3 : -0.15,
          );
    final lineStyle = lyricTextStyleFor(line.text, baseStyle);
    final translationBase = widget.style.copyWith(
      fontSize: (widget.style.fontSize ?? 32) * (_isCdLiner ? 0.72 : 0.60),
      fontWeight: _isCdLiner ? FontWeight.w400 : FontWeight.w600,
      height: _isCdLiner ? 1.42 : 1.32,
      letterSpacing: 0,
    );
    final translationStyle = translation == null
        ? translationBase
        : lyricTextStyleFor(translation, translationBase);

    // Subtle soft glow on the active line over dark blurred artwork.
    final activeGlow =
        _active && !widget.lowPower && fg.computeLuminance() > 0.5
        ? [
            Shadow(
              color: fg.withValues(alpha: _isCdLiner ? 0.14 : 0.18),
              blurRadius: _isCdLiner ? 12 : 16,
            ),
          ]
        : null;
    final focusedLineStyle = activeGlow == null
        ? lineStyle
        : lineStyle.copyWith(shadows: activeGlow);

    Widget content(double opacity) {
      final primary = _active && line.hasWordTimings
          ? _KaraokeLine(
              line: line,
              style: focusedLineStyle.copyWith(color: fg),
              lowPower: widget.lowPower,
            )
          : RubyLyricText(
              text: line.text,
              style: focusedLineStyle.copyWith(
                color: fg.withValues(alpha: opacity),
              ),
              opacity: opacity,
            );
      if (translation == null) return primary;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          primary,
          const SizedBox(height: LekisSpacing.xs + LekisSpacing.xxs),
          Text(
            translation,
            style: translationStyle.copyWith(
              color: fg.withValues(alpha: opacity * 0.78),
            ),
          ),
        ],
      );
    }

    Widget textBlock = TweenAnimationBuilder<double>(
      tween: Tween(end: _targetOpacity()),
      duration: widget.lowPower ? Duration.zero : LekisMotion.slow,
      curve: Curves.easeOutCubic,
      builder: (context, opacity, _) => content(opacity),
    );

    final sigma = widget.blur && widget.distance.abs() <= _blurWindow
        ? (_isCdLiner
              ? _cdLinerBlur(widget.distance)
              : _lineBlur(widget.distance))
        : 0.0;
    if (!widget.lowPower || sigma >= 0.05) {
      textBlock = TweenAnimationBuilder<double>(
        tween: Tween(end: sigma),
        duration: widget.lowPower ? Duration.zero : LekisMotion.normal,
        curve: Curves.easeOutCubic,
        builder: (context, s, child) => s < 0.05
            ? child!
            : RepaintBoundary(
                child: ImageFiltered(
                  imageFilter: ImageFilter.blur(sigmaX: s, sigmaY: s),
                  child: child,
                ),
              ),
        child: textBlock,
      );
    }

    final hoverAlpha = _isCdLiner
        ? (fg.computeLuminance() > 0.5 ? 0.045 : 0.055)
        : 0.08;
    final pressAlpha = _isCdLiner
        ? (fg.computeLuminance() > 0.5 ? 0.09 : 0.10)
        : 0.13;
    final pillFill = _pressed
        ? fg.withValues(alpha: pressAlpha)
        : _showHovered
        ? fg.withValues(alpha: hoverAlpha)
        : Colors.transparent;
    final instant = widget.lowPower || MediaQuery.disableAnimationsOf(context);
    final theme = Theme.of(context);
    final timestampStyle = theme.textTheme.labelSmall?.copyWith(
      fontSize: _isCdLiner ? 11.5 : 12,
      fontWeight: FontWeight.w500,
      color: fg.withValues(alpha: _isCdLiner ? 0.56 : 0.62),
      fontFeatures: LekisText.tabularFigures,
    );
    final tileContent = Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: AnimatedScale(
            scale: _active ? 1.0 : 0.96,
            alignment: Alignment.centerLeft,
            duration: instant
                ? Duration.zero
                : LekisMotion.settleDuration(LekisMotion.springStandard),
            curve: LekisSpringCurve(LekisMotion.springStandard),
            child: textBlock,
          ),
        ),
        if (widget.showHoverTimestamp) ...[
          const SizedBox(width: LekisSpacing.md),
          SizedBox(
            width: _isCdLiner ? 44 : 52,
            child: _showHovered
                ? Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: Text(
                      formatLyricTimestamp(line.startMs),
                      key: ValueKey('lyrics.line-timestamp-${widget.index}'),
                      maxLines: 1,
                      softWrap: false,
                      style: timestampStyle,
                    ),
                  )
                : null,
          ),
        ],
      ],
    );

    return Semantics(
      button: true,
      selected: _active,
      label: translation == null ? line.text : '${line.text}，$translation',
      excludeSemantics: true,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) {
          if (!_hovered) setState(() => _hovered = true);
        },
        onExit: (_) {
          if (_hovered || _pressed) {
            setState(() {
              _hovered = false;
              _pressed = false;
            });
          }
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          onTapDown: (_) {
            if (!_pressed) setState(() => _pressed = true);
          },
          onTapUp: (_) {
            if (_pressed) setState(() => _pressed = false);
          },
          onTapCancel: () {
            if (_pressed) setState(() => _pressed = false);
          },
          child: AnimatedContainer(
            key: ValueKey('lyrics.line-${widget.index}'),
            duration: instant ? Duration.zero : LekisMotion.fast,
            curve: Curves.easeOutCubic,
            decoration: BoxDecoration(
              color: pillFill,
              borderRadius: BorderRadius.circular(_isCdLiner ? 10 : 14),
            ),
            padding: _isCdLiner
                ? const EdgeInsetsDirectional.fromSTEB(14, 9, 10, 9)
                : const EdgeInsets.symmetric(
                    horizontal: LekisSpacing.md,
                    vertical: LekisSpacing.md,
                  ),
            child: _isCdLiner
                ? Stack(
                    clipBehavior: Clip.none,
                    children: [
                      PositionedDirectional(
                        start: -10,
                        top: 4,
                        bottom: 4,
                        width: 2.5,
                        child: AnimatedContainer(
                          duration: instant ? Duration.zero : LekisMotion.fast,
                          curve: Curves.easeOutCubic,
                          decoration: BoxDecoration(
                            color: theme.colorScheme.primary.withValues(
                              alpha: _active ? 0.90 : 0.0,
                            ),
                            borderRadius: BorderRadius.circular(1.5),
                          ),
                        ),
                      ),
                      tileContent,
                    ],
                  )
                : tileContent,
          ),
        ),
      ),
    );
  }
}
