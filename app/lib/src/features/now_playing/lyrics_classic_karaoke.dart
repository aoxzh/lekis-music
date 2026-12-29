part of 'lyrics_classic.dart';

/// Active line with enhanced-LRC word timings.
///
/// Listens to the position itself (no rebuilds): a [LyricsClock] drives a
/// painter, so the fill moves at display refresh rate while the rest of the
/// list stays still. Ordinary lines never reach this widget.
class _KaraokeLine extends ConsumerStatefulWidget {
  const _KaraokeLine({
    required this.line,
    required this.style,
    required this.lowPower,
  });

  final LyricLine line;
  final TextStyle style;
  final bool lowPower;

  @override
  ConsumerState<_KaraokeLine> createState() => _KaraokeLineState();
}

class _KaraokeLineState extends ConsumerState<_KaraokeLine>
    with SingleTickerProviderStateMixin {
  late final LyricsClock _clock = LyricsClock(this)..addListener(_onClock);
  _KaraokeArt? _art;
  bool _reduceMotion = false;

  int get _endMs {
    final last = widget.line.words!.last.endMs;
    return last > widget.line.startMs ? last : widget.line.startMs;
  }

  @override
  void initState() {
    super.initState();
    ref.listenManual<int>(positionProvider, (_, _) => _sync());
    ref.listenManual<bool>(
      playbackProvider.select((s) => s.isPlaying),
      (_, _) => _sync(),
    );
    ref.listenManual<double>(
      playbackProvider.select((s) => s.playbackSpeed),
      (_, _) => _sync(),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = widget.lowPower || MediaQuery.disableAnimationsOf(context);
    _sync();
  }

  @override
  void didUpdateWidget(covariant _KaraokeLine old) {
    super.didUpdateWidget(old);
    _reduceMotion = widget.lowPower || MediaQuery.disableAnimationsOf(context);
    _sync();
  }

  void _sync() {
    final (isPlaying, speed) = ref.read(
      playbackProvider.select((s) => (s.isPlaying, s.playbackSpeed)),
    );
    _clock.sync(ref.read(positionProvider), isPlaying, speed: speed);
    _onClock();
  }

  void _onClock() {
    // 低电量：不逐帧推进，填充跟着 200ms 的位置推送一步一步走。
    _clock.animate =
        !_reduceMotion &&
        _clock.value >= widget.line.startMs - 400 &&
        _clock.value <= _endMs + 50;
  }

  @override
  void dispose() {
    _clock.dispose();
    _art?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fg =
        widget.style.color ??
        DefaultTextStyle.of(context).style.color ??
        const Color(0xFFFFFFFF);
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    final locale = Localizations.maybeLocaleOf(context);
    // 这一行有注音时，正文换成加了注音带行高的样式（和非当前句的
    // RubyLyricText 同一份），每个折行上方都留出注音的位置；没有注音时
    // inset 为 0、样式不变，和以前完全一样。
    final hasRuby = rubySpansFor(
      widget.line.text,
      ref.watch(lyricsRubyProvider),
    ).isNotEmpty;
    final rubyLayout = hasRuby ? rubyLineLayoutFor(widget.style, scaler) : null;
    final style = rubyLayout?.style ?? widget.style;
    final inset = rubyLayout?.inset ?? 0.0;
    final heightBehavior = rubyLayout == null
        ? null
        : RubyLineLayout.heightBehavior;
    var art = _art;
    if (art == null ||
        !art.matches(
          widget.line,
          style,
          fg,
          scaler,
          direction,
          locale,
          inset,
        )) {
      final old = art;
      art = _art = _KaraokeArt(
        line: widget.line,
        style: style,
        sungColor: fg.withValues(alpha: fg.a * 0.98),
        // Unsung words stay clean translucent white until the wipe reaches them.
        unsungColor: fg.withValues(alpha: fg.a * 0.42),
        textScaler: scaler,
        textDirection: direction,
        locale: locale,
        topInset: inset,
        textHeightBehavior: heightBehavior,
      );
      // 旧 painter 这一帧可能还在用，下一帧再释放。
      if (old != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
      }
    }
    return Stack(
      children: [
        // Only establishes the wrapped height. The visible glyphs are drawn
        // by the painter below so their fill can move inside a line.
        ExcludeSemantics(
          child: Opacity(
            opacity: 0,
            child: Padding(
              padding: EdgeInsets.only(top: inset),
              child: Text(
                widget.line.text,
                style: style,
                textScaler: scaler,
                textHeightBehavior: heightBehavior,
              ),
            ),
          ),
        ),
        Positioned.fill(
          child: RepaintBoundary(
            child: CustomPaint(
              painter: _KaraokePainter(art: art, clock: _clock),
            ),
          ),
        ),
        if (rubyLayout != null)
          Positioned.fill(
            child: RubyOverlay(
              text: widget.line.text,
              baseStyle: style,
              opacity: 1,
              topInset: inset,
            ),
          ),
      ],
    );
  }
}

/// 逐字填充用到的两份排版（暗 / 亮）和每个词的字框，按宽度缓存：每帧
/// 只拼一条裁剪路径，不再重新排版。
class _KaraokeArt {
  _KaraokeArt({
    required this.line,
    required this.style,
    required this.sungColor,
    required this.unsungColor,
    required this.textScaler,
    required this.textDirection,
    required this.locale,
    required this.topInset,
    this.textHeightBehavior,
  });

  final LyricLine line;
  final TextStyle style;
  final Color sungColor;
  final Color unsungColor;
  final TextScaler textScaler;
  final TextDirection textDirection;
  final Locale? locale;

  /// 正文上方为注音留出的高度（这一行没有注音时是 0）。
  final double topInset;

  /// 带注音时是 [RubyLineLayout.heightBehavior]，必须和占位 Text 一致。
  final TextHeightBehavior? textHeightBehavior;

  double? _width;
  TextPainter? _base;
  TextPainter? _bright;
  List<List<Rect>> _boxes = const [];

  bool matches(
    LyricLine line,
    TextStyle style,
    Color fg,
    TextScaler scaler,
    TextDirection direction,
    Locale? locale,
    double topInset,
  ) =>
      identical(line, this.line) &&
      style == this.style &&
      fg == sungColor &&
      scaler == textScaler &&
      direction == textDirection &&
      locale == this.locale &&
      topInset == this.topInset;

  TextPainter _layout(Color color, double width) => TextPainter(
    text: TextSpan(
      text: line.text,
      style: style.copyWith(color: color),
    ),
    textDirection: textDirection,
    textScaler: textScaler,
    locale: locale,
    textHeightBehavior: textHeightBehavior,
  )..layout(maxWidth: width);

  void _ensure(double width) {
    if (_width == width && _base != null) return;
    _base?.dispose();
    _bright?.dispose();
    _width = width;
    final base = _base = _layout(unsungColor, width);
    _bright = _layout(sungColor, width);
    final boxes = <List<Rect>>[];
    var offset = 0;
    for (final word in line.words!) {
      final start = offset;
      final end = offset + word.text.length;
      offset = end;
      boxes.add(
        start >= end
            ? const []
            : [
                for (final box in base.getBoxesForSelection(
                  TextSelection(baseOffset: start, extentOffset: end),
                ))
                  if (!box.toRect().isEmpty) box.toRect(),
              ],
      );
    }
    _boxes = boxes;
  }

  void paint(Canvas canvas, Size size, double positionMs) {
    _ensure(size.width);
    // 注音占用的上方空间：正文整体下移，裁剪路径保持同一坐标系。
    final shift = Offset(0, topInset);
    _base!.paint(canvas, shift);
    final words = line.words!;
    if (words.isEmpty || positionMs < words.first.startMs) return;
    final sung = Path();
    var any = false;
    for (var i = 0; i < words.length; i++) {
      final word = words[i];
      final span = word.endMs - word.startMs;
      final progress = span <= 0
          ? (positionMs >= word.endMs ? 1.0 : 0.0)
          : ((positionMs - word.startMs) / span).clamp(0.0, 1.0);
      if (progress <= 0) break; // 后面的词更晚，不用再看。
      for (final rect in _boxes[i]) {
        // RTL lyrics fill from the right edge of each word box; LTR from
        // the left. Either way progress moves inside the active line.
        final Rect filled;
        if (progress >= 1) {
          filled = rect;
        } else if (textDirection == TextDirection.rtl) {
          filled = Rect.fromLTRB(
            rect.right - rect.width * progress,
            rect.top,
            rect.right,
            rect.bottom,
          );
        } else {
          filled = Rect.fromLTRB(
            rect.left,
            rect.top,
            rect.left + rect.width * progress,
            rect.bottom,
          );
        }
        if (filled.isEmpty) continue;
        // A hair of vertical slack keeps anti-aliased glyph edges intact.
        sung.addRect(
          Rect.fromLTRB(
            filled.left,
            filled.top - 0.5,
            filled.right,
            filled.bottom + 0.5,
          ),
        );
        any = true;
      }
    }
    if (!any) return;
    canvas.save();
    canvas.translate(shift.dx, shift.dy);
    canvas.clipPath(sung);
    _bright!.paint(canvas, Offset.zero);
    canvas.restore();
  }

  void dispose() {
    _base?.dispose();
    _base = null;
    _bright?.dispose();
    _bright = null;
  }
}

class _KaraokePainter extends CustomPainter {
  _KaraokePainter({required this.art, required this.clock})
    : super(repaint: clock);

  final _KaraokeArt art;
  final LyricsClock clock;

  @override
  void paint(Canvas canvas, Size size) => art.paint(canvas, size, clock.value);

  @override
  bool shouldRepaint(covariant _KaraokePainter old) =>
      old.art != art || old.clock != clock;
}

/// Three breathing dots for the intro and long instrumental breaks. While
/// active they fill one by one as the break runs out, then shrink away.
class _InterludeDots extends ConsumerStatefulWidget {
  const _InterludeDots({
    super.key,
    required this.style,
    required this.active,
    required this.startMs,
    required this.endMs,
  });

  final TextStyle style;
  final bool active;
  final int startMs;
  final int endMs;

  @override
  ConsumerState<_InterludeDots> createState() => _InterludeDotsState();
}

class _InterludeDotsState extends ConsumerState<_InterludeDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController _breath = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant _InterludeDots old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    final animate = widget.active && !MediaQuery.disableAnimationsOf(context);
    if (animate && !_breath.isAnimating) {
      _breath.repeat(reverse: true);
    } else if (!animate && _breath.isAnimating) {
      _breath.stop();
    }
  }

  @override
  void dispose() {
    _breath.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fg = Theme.of(context).colorScheme.onSurface;
    final dot = (widget.style.fontSize ?? 32) * 0.36;
    // Only the active interlude follows the clock.
    final progress = widget.active
        ? ref.watch(
            positionProvider.select((p) {
              final span = widget.endMs - widget.startMs;
              if (span <= 0) return 1.0;
              // Quantised so this rebuilds a few dozen times per break.
              final f = ((p - widget.startMs) / span).clamp(0.0, 1.0);
              return (f * 60).floorToDouble() / 60;
            }),
          )
        : 0.0;
    // Last 8% of the break: the dots shrink away as the next line arrives.
    final exit = widget.active && progress > 0.92
        ? (1 - (progress - 0.92) / 0.08).clamp(0.0, 1.0)
        : 1.0;

    Widget dots = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var k = 0; k < 3; k++) ...[
          if (k > 0) SizedBox(width: dot * 0.7),
          TweenAnimationBuilder<double>(
            tween: Tween(
              end: widget.active ? (progress * 3 - k).clamp(0.0, 1.0) : 0.0,
            ),
            duration: LekisMotion.normal,
            builder: (context, fill, _) => Container(
              width: dot,
              height: dot,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: fg.withValues(alpha: 0.3 + 0.7 * fill),
              ),
            ),
          ),
        ],
      ],
    );
    dots = AnimatedBuilder(
      animation: _breath,
      builder: (context, child) => Transform.scale(
        scale:
            (widget.active
                ? 0.92 + 0.12 * Curves.easeInOut.transform(_breath.value)
                : 0.85) *
            exit,
        alignment: Alignment.centerLeft,
        child: child,
      ),
      child: dots,
    );
    return RepaintBoundary(
      child: AnimatedOpacity(
        opacity: widget.active ? 1 : 0.35,
        duration: LekisMotion.slow,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: LekisSpacing.sm,
            vertical: LekisSpacing.lg,
          ),
          child: Align(alignment: Alignment.centerLeft, child: dots),
        ),
      ),
    );
  }
}
