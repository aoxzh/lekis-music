// 经典歌词：Apple Music 式的逐行滚动视图（默认视图）。
//
// 当前句固定在视口 30% 的位置，上下相邻句按距离淡出 / 轻微模糊；用户手动
// 滚动后暂停自动跟随 3 秒，点按某句跳到该句。只有当前句会做逐字高亮
// （增强 LRC 带逐字时间时），其余行就是普通 Text，静止时不产生额外开销。
//
// 这个文件从最早的实现移植而来，刻意保持自包含：解析结果、文字样式和
// 低电量开关都从外面传进来，文件内不读歌词数据源。
//
// 性能：整个列表只在当前句变化时重建；逐字填充由 [LyricsClock] 驱动一个
// 独立的 painter（外推播放位置，按屏幕刷新率走，不触发重建 / 重新排版）；
// 行的明暗写进文字颜色而不是 Opacity 图层；模糊只给当前句附近的几行，
// 低电量和手动浏览时完全关闭；内容整体包在 RepaintBoundary 里，弹簧滚动
// 时只移动图层、不重绘文字。

import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart' show PointerScrollEvent;
import 'package:flutter/physics.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/features/now_playing/lyric_typography.dart';
import 'package:lekis/src/features/now_playing/lyrics_parser.dart';
import 'package:lekis/src/features/now_playing/lyrics_ruby.dart';
import 'package:lekis/src/features/now_playing/now_playing_route.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

part 'lyrics_classic_karaoke.dart';
part 'lyrics_classic_scroll_seek.dart';

/// Where the active line sits, as a fraction of the viewport height.
const double _activeLineAnchor = 0.24;

/// Inactive lines further than this from the active one skip the blur layer
/// (they have faded to the inactive opacity anyway; keeping this tight bounds
/// offscreen GPU layers during active-line transitions).
const int _blurWindow = 2;

/// After the user scrolls by hand, auto-follow resumes after this pause.
const Duration _resumeFollowAfter = Duration(seconds: 3);

/// A gap at least this long before the first line (or on a blank
/// "instrumental" line) shows the breathing-dots interlude.
const int _interludeMinMs = 3000;

/// Widest a lyric line gets in the roomy layout; longer text wraps so wide
/// panes stay readable.
const double _maxLineWidth = 680;

/// Narrow windows (the split Now Playing pane) get a tighter column.
const double _compactMaxLineWidth = 560;

/// Opacity for a line [distance] lines away from the active one
/// (negative = already sung). The far lines stay clearly below the active
/// one but readable: at 0.3 they disappeared into a bright cover.
double _lineOpacity(int distance) => switch (distance) {
  0 => 1,
  1 => 0.62,
  -1 => 0.45,
  _ => 0.38,
};

/// Blur for a line [distance] lines away: neighbours stay sharp, the rest
/// soften subtly so the eye lands on the active line without heavy GPU cost.
double _lineBlur(int distance) {
  final d = distance.abs();
  if (d <= 1) return 0;
  return ((d - 1) * 0.7).clamp(0.0, LekisType.lyricsInactiveBlur);
}

/// Soft top / bottom fade so lines dissolve into the edges.
Widget _edgeFade({required Widget child}) => ShaderMask(
  shaderCallback: (rect) => const LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    // Alpha-only mask; the hue is irrelevant.
    colors: [
      Color(0x00000000),
      Color(0xFF000000),
      Color(0xFF000000),
      Color(0x00000000),
    ],
    stops: [0, 0.12, 0.85, 1],
  ).createShader(rect),
  blendMode: BlendMode.dstIn,
  child: child,
);

/// 经典（Apple Music 风格）歌词：当前句停留在视口上部，其余句子按距离
/// 淡出，点按任意一句跳转。
///
/// 所有行始终参与布局和绘制，因此暂停（播放位置不再更新）时当前句仍然
/// 留在屏幕上、保持高亮。
class ClassicLyrics extends ConsumerStatefulWidget {
  const ClassicLyrics({
    super.key,
    required this.lyrics,
    required this.style,
    this.compact = false,
    this.lowPower = false,
  });

  final ParsedLyrics lyrics;
  final TextStyle style;

  /// 窄窗口：行宽和左右留白收紧一点。
  final bool compact;

  /// 减少动态 / 低电量：不做逐行模糊。
  final bool lowPower;

  @override
  ConsumerState<ClassicLyrics> createState() => _ClassicLyricsState();
}

class _ClassicLyricsState extends ConsumerState<ClassicLyrics>
    with SingleTickerProviderStateMixin {
  final _scroll = ScrollController();
  final _viewportKey = GlobalKey();
  final _contentKey = GlobalKey();
  final _introKey = GlobalKey();
  late List<GlobalKey> _lineKeys = _keysFor(widget.lyrics);
  late final AnimationController _spring = AnimationController.unbounded(
    vsync: this,
  )..addListener(_onSpringTick);

  /// Line index currently closest to the vertical center while the user
  /// manually scrolls the lyrics list. Kept in a [ValueNotifier] so the
  /// scroll-to-seek guide updates smoothly without rebuilding the lyrics column.
  final ValueNotifier<int?> _focusedLine = ValueNotifier<int?>(null);

  /// Active item: -1 = intro dots (or nothing yet), otherwise a line index.
  int? _active;
  bool _userScrolling = false;
  bool _programmaticScroll = false;
  Timer? _resumeTimer;

  static List<GlobalKey> _keysFor(ParsedLyrics l) =>
      List.generate(l.lines.length, (_) => GlobalKey());

  bool get _hasIntro =>
      widget.lyrics.lines.isNotEmpty &&
      widget.lyrics.lines.first.startMs >= _interludeMinMs;

  double get _lineWidth =>
      widget.compact ? _compactMaxLineWidth : _maxLineWidth;

  double get _horizontalPadding =>
      widget.compact ? LekisSpacing.md : LekisSpacing.lg;

  @override
  void didUpdateWidget(covariant ClassicLyrics old) {
    super.didUpdateWidget(old);
    if (old.lyrics != widget.lyrics) {
      _lineKeys = _keysFor(widget.lyrics);
      // 换了一份歌词（例如在线补全 / 手动编辑 / 偏移调整）：取消手动浏览状态并
      // 下一帧重新跟随当前句，否则会停在旧歌词的滚动位置。
      _resumeTimer?.cancel();
      _userScrolling = false;
      _active = null;
      _focusedLine.value = null;
    }
  }

  @override
  void dispose() {
    _resumeTimer?.cancel();
    _focusedLine.dispose();
    _spring.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _jumpProgrammatically(double offset) {
    _programmaticScroll = true;
    try {
      _scroll.jumpTo(offset);
    } finally {
      _programmaticScroll = false;
    }
  }

  void _onSpringTick() {
    if (!_scroll.hasClients || _userScrolling) return;
    final pos = _scroll.position;
    _jumpProgrammatically(
      _spring.value.clamp(pos.minScrollExtent, pos.maxScrollExtent),
    );
  }

  /// Spring-scroll so item [index] (-1 = intro) sits at [_activeLineAnchor].
  void _follow(int index, {bool animate = true}) {
    if (_userScrolling || !_scroll.hasClients) return;
    final key = index < 0
        ? _introKey
        : (index < _lineKeys.length ? _lineKeys[index] : null);
    final itemBox = key?.currentContext?.findRenderObject() as RenderBox?;
    final contentBox =
        _contentKey.currentContext?.findRenderObject() as RenderBox?;
    final pos = _scroll.position;
    double target;
    if (itemBox == null || contentBox == null || !itemBox.attached) {
      if (index >= 0) return;
      target = pos.minScrollExtent; // no intro widget: rest at the top
    } else {
      // The scroll view's top padding already equals the anchor
      // (viewport * _activeLineAnchor), so scrolling by the item's offset
      // inside the content column puts it exactly on the anchor.
      target = itemBox.localToGlobal(Offset.zero, ancestor: contentBox).dy;
    }
    target = target.clamp(pos.minScrollExtent, pos.maxScrollExtent);
    if (!animate) {
      _spring.stop();
      _jumpProgrammatically(target);
      return;
    }
    final velocity = _spring.isAnimating ? _spring.velocity : 0.0;
    _spring.value = pos.pixels;
    _spring.animateWith(
      SpringSimulation(
        LekisMotion.springLyricsScroll,
        pos.pixels,
        target,
        velocity,
      ),
    );
  }

  int? _findCenteredLineIndex() {
    final viewportBox =
        _viewportKey.currentContext?.findRenderObject() as RenderBox?;
    if (viewportBox == null || !viewportBox.attached || !viewportBox.hasSize) {
      return null;
    }
    final centerY = viewportBox.size.height * 0.5;
    int? bestIndex;
    var bestDistance = double.infinity;
    final lines = widget.lyrics.lines;
    for (var i = 0; i < lines.length && i < _lineKeys.length; i++) {
      if (lines[i].isInstrumental) continue;
      final box = _lineKeys[i].currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.attached || !box.hasSize) continue;
      final topLeft = box.localToGlobal(Offset.zero, ancestor: viewportBox);
      final lineCenterY = topLeft.dy + box.size.height * 0.5;
      final distance = (lineCenterY - centerY).abs();
      if (distance < bestDistance) {
        bestDistance = distance;
        bestIndex = i;
      }
    }
    return bestIndex;
  }

  void _updateFocusedLine() {
    if (!mounted || !_userScrolling) return;
    final next = _findCenteredLineIndex();
    if (next != null && _focusedLine.value != next) {
      _focusedLine.value = next;
    }
  }

  void _scheduleResume() {
    _resumeTimer?.cancel();
    _resumeTimer = Timer(_resumeFollowAfter, () {
      if (!mounted) return;
      setState(() => _userScrolling = false);
      _focusedLine.value = null;
      _follow(_active ?? -1);
    });
  }

  void _beginUserScroll({bool scheduleResume = false}) {
    _spring.stop();
    _resumeTimer?.cancel();
    if (!_userScrolling) {
      // Browsing by hand: drop the depth blur so every line is readable.
      setState(() => _userScrolling = true);
    }
    _updateFocusedLine();
    if (scheduleResume) {
      _scheduleResume();
    }
  }

  void _seekToLine(int index) {
    if (index < 0 || index >= widget.lyrics.lines.length) return;
    final targetMs = widget.lyrics.lines[index].startMs;
    _resumeTimer?.cancel();
    _spring.stop();
    if (_userScrolling) {
      setState(() => _userScrolling = false);
    }
    _focusedLine.value = null;
    ref.read(playerActionsProvider).seek(targetMs);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => mounted ? _follow(index, animate: !widget.lowPower) : null,
    );
  }

  bool _onScrollNotification(ScrollNotification n) {
    if (_programmaticScroll) return false;
    if (n is ScrollStartNotification && n.dragDetails != null) {
      _beginUserScroll(scheduleResume: false);
    } else if (n is ScrollUpdateNotification) {
      if (!_userScrolling && n.dragDetails != null) {
        _beginUserScroll(scheduleResume: false);
      } else if (_userScrolling) {
        _updateFocusedLine();
      }
    } else if (n is ScrollEndNotification && _userScrolling) {
      _updateFocusedLine();
      _scheduleResume();
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final lyrics = widget.lyrics;
    // Rebuilds only when the active line index changes, not every tick.
    // Paused playback stops ticking but keeps its position, so the current
    // line stays selected (and painted) while paused.
    final active = ref.watch(positionProvider.select(lyrics.indexAt));
    if (active != _active) {
      final first = _active == null;
      _active = active;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => mounted ? _follow(active, animate: !first) : null,
      );
    }
    // 开关注音会改变每一行的高度（注音带）：当前句按新的布局重新对齐到
    // 锚点，直接到位，不让高亮行被挤出视口中心。
    ref.listen(lyricsRubyProvider, (_, _) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => mounted ? _follow(_active ?? -1, animate: false) : null,
      );
    });

    // No depth blur while Now Playing is still flying in / out: every
    // blurred line is an offscreen layer re-rendered each frame.
    final blurOn =
        !widget.lowPower &&
        !_userScrolling &&
        NowPlayingMotion.settledOf(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final h = constraints.maxHeight.isFinite
            ? constraints.maxHeight
            : MediaQuery.sizeOf(context).height;
        return Listener(
          onPointerSignal: (event) {
            if (event is PointerScrollEvent &&
                event.scrollDelta.dy != 0 &&
                _scroll.hasClients &&
                _scroll.position.maxScrollExtent > 0) {
              _beginUserScroll(scheduleResume: true);
              WidgetsBinding.instance.addPostFrameCallback(
                (_) => _updateFocusedLine(),
              );
            }
          },
          child: Stack(
            key: _viewportKey,
            fit: StackFit.expand,
            children: [
              NotificationListener<ScrollNotification>(
                onNotification: _onScrollNotification,
                child: _edgeFade(
                  child: SingleChildScrollView(
                    controller: _scroll,
                    padding: EdgeInsets.only(
                      top: h * _activeLineAnchor,
                      bottom: h * (1 - _activeLineAnchor),
                      left: _horizontalPadding,
                      right: _horizontalPadding,
                    ),
                    child: Align(
                      alignment: Alignment.topLeft,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(maxWidth: _lineWidth),
                        // 弹簧滚动每帧只改偏移：内容自成一层，不必重绘。
                        child: RepaintBoundary(
                          child: Column(
                            key: _contentKey,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (_hasIntro)
                                _InterludeDots(
                                  key: _introKey,
                                  style: widget.style,
                                  active: active < 0,
                                  startMs: 0,
                                  endMs: lyrics.lines.first.startMs,
                                ),
                              for (var i = 0; i < lyrics.lines.length; i++)
                                _LyricLineTile(
                                  key: _lineKeys[i],
                                  line: lyrics.lines[i],
                                  nextStartMs: i + 1 < lyrics.lines.length
                                      ? lyrics.lines[i + 1].startMs
                                      : null,
                                  style: widget.style,
                                  // Before the first line, distances count from the
                                  // intro so the opening lines read as "upcoming".
                                  distance: i - active,
                                  blur: blurOn,
                                  lowPower: widget.lowPower,
                                  onTap: () => _seekToLine(i),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned.fill(
                child: Align(
                  alignment: Alignment.center,
                  child: _ScrollSeekGuide(
                    visible: _userScrolling,
                    focusedLine: _focusedLine,
                    lines: lyrics.lines,
                    horizontalPadding: _horizontalPadding,
                    lowPower: widget.lowPower,
                    onSeek: _seekToLine,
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

class _LyricLineTile extends StatelessWidget {
  const _LyricLineTile({
    super.key,
    required this.line,
    required this.nextStartMs,
    required this.style,
    required this.distance,
    required this.blur,
    required this.lowPower,
    required this.onTap,
  });

  final LyricLine line;
  final int? nextStartMs;
  final TextStyle style;

  /// Line index minus the active index (0 = playing now).
  final int distance;
  final bool blur;
  final bool lowPower;
  final VoidCallback onTap;

  bool get active => distance == 0;

  @override
  Widget build(BuildContext context) {
    // Empty lines mark instrumental breaks: breathing dots when long enough.
    if (line.isInstrumental) {
      final end = nextStartMs;
      if (end == null || end - line.startMs < _interludeMinMs) {
        return const SizedBox(height: LekisSpacing.lg);
      }
      return _InterludeDots(
        style: style,
        active: active,
        startMs: line.startMs,
        endMs: end,
      );
    }

    final translation = line.translation;
    final fg =
        style.color ??
        DefaultTextStyle.of(context).style.color ??
        const Color(0xFFFFFFFF);
    final lineStyle = lyricTextStyleFor(line.text, style);
    final translationBase = style.copyWith(
      fontSize: (style.fontSize ?? 32) * 0.62,
      fontWeight: FontWeight.w600,
      height: 1.3,
      letterSpacing: 0,
    );
    final translationStyle = translation == null
        ? translationBase
        : lyricTextStyleFor(translation, translationBase);

    // 透明度直接写进文字颜色，而不是包一层 Opacity：Opacity 介于 0 和 1
    // 之间时每行都要 saveLayer，几十行歌词滚动时就是几十个离屏层。颜色
    // 变化只触发重绘、不触发重新排版。
    final activeGlow = active && !lowPower && fg.computeLuminance() > 0.5
        ? [
            Shadow(
              color: fg.withValues(alpha: 0.16),
              blurRadius: 12,
            ),
          ]
        : null;
    final focusedLineStyle = activeGlow == null
        ? lineStyle
        : lineStyle.copyWith(shadows: activeGlow);

    Widget content(double opacity) {
      // Only the active line gets a word-by-word wipe; everything else is a
      // plain Text, so resting lines cost nothing extra per playback tick.
      final primary = active && line.hasWordTimings
          ? _KaraokeLine(
              line: line,
              style: focusedLineStyle,
              lowPower: lowPower,
            )
          : RubyLyricText(
              text: line.text,
              style: focusedLineStyle.copyWith(
                color: fg.withValues(alpha: fg.a * opacity),
              ),
              opacity: opacity,
            );
      if (translation == null) return primary;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          primary,
          const SizedBox(height: LekisSpacing.xs),
          Text(
            translation,
            style: translationStyle.copyWith(
              color: fg.withValues(alpha: fg.a * opacity * 0.85),
            ),
          ),
        ],
      );
    }

    Widget child = TweenAnimationBuilder<double>(
      tween: Tween(end: _lineOpacity(distance)),
      duration: lowPower ? Duration.zero : LekisMotion.slow,
      curve: Curves.easeOutCubic,
      builder: (context, opacity, _) => content(opacity),
    );
    final sigma = blur && distance.abs() <= _blurWindow
        ? _lineBlur(distance)
        : 0.0;
    if (!lowPower || sigma >= 0.05) {
      child = TweenAnimationBuilder<double>(
        tween: Tween(end: sigma),
        duration: lowPower ? Duration.zero : LekisMotion.normal,
        curve: Curves.easeOutCubic,
        builder: (context, s, child) => s < 0.05
            ? child!
            : RepaintBoundary(
                child: ImageFiltered(
                  imageFilter: ImageFilter.blur(sigmaX: s, sigmaY: s),
                  child: child,
                ),
              ),
        child: child,
      );
    }
    return Semantics(
      button: true,
      selected: active,
      label: translation == null ? line.text : '${line.text}，$translation',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(LekisRadius.md),
        splashColor: fg.withValues(alpha: 0.06),
        highlightColor: fg.withValues(alpha: 0.05),
        hoverColor: fg.withValues(alpha: 0.04),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: LekisSpacing.sm,
            vertical: LekisSpacing.md,
          ),
          child: AnimatedScale(
            scale: active ? 1 : 0.96,
            alignment: Alignment.centerLeft,
            duration: lowPower
                ? Duration.zero
                : LekisMotion.settleDuration(LekisMotion.springStandard),
            curve: LekisSpringCurve(LekisMotion.springStandard),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// 播放时钟。核心大约每 200ms 推一次播放位置；两次推送之间按真实流逝的
/// 时间外推，让逐字填充和歌词舞台按屏幕刷新率平滑地走，而不是 5fps 地跳。
///
/// 只有 [animate] 为 true 且正在播放时才跑 Ticker；其余时候只在位置推送
/// 到来（或调用 [refresh]）时通知一次。监听者通常是一个 `CustomPainter`
/// 的 `repaint`，所以每帧只有那一块画布重绘，不会重建任何 widget。
class LyricsClock extends ChangeNotifier implements ValueListenable<double> {
  LyricsClock(TickerProvider vsync) {
    _ticker = vsync.createTicker((_) => _update());
  }

  late final Ticker _ticker;
  final Stopwatch _watch = Stopwatch()..start();

  double _anchorMs = 0;
  Duration _anchorAt = Duration.zero;
  int? _reportedMs;
  bool _playing = false;
  double _speed = 1.0;
  bool _animate = false;
  double _value = 0;

  /// 当前（外推后的）播放位置，毫秒。
  @override
  double get value => _value;

  bool get playing => _playing;

  /// 是否需要逐帧推进（例如正在填充一个词、弹簧还没停）。
  bool get animate => _animate;
  set animate(bool value) {
    if (_animate == value) return;
    _animate = value;
    _syncTicker();
  }

  double _estimate() {
    if (!_playing) return _anchorMs;
    final elapsed = (_watch.elapsed - _anchorAt).inMicroseconds / 1000;
    // 外推最多走一秒（并按当前播放倍速缩放）：应用从后台回来时不会在旧锚点上跳得太远。
    return _anchorMs + elapsed.clamp(0.0, 1000.0) * _speed;
  }

  /// 喂入核心推来的位置、播放状态和倍速。
  void sync(int positionMs, bool playing, {double speed = 1.0}) {
    final safeSpeed = speed.clamp(0.5, 3.0);
    if (playing != _playing || (safeSpeed - _speed).abs() > 0.001) {
      _anchorMs = _estimate();
      _anchorAt = _watch.elapsed;
      _playing = playing;
      _speed = safeSpeed;
    }
    if (positionMs != _reportedMs) {
      final before = _estimate();
      _reportedMs = positionMs;
      _anchorMs = positionMs.toDouble();
      _anchorAt = _watch.elapsed;
      // 外推稍稍跑在核心前面（一次推送间隔以内）时保持单调，不让填充
      // 往回抖；差得多（拖动进度、切歌）就直接跳过去。
      if (_playing && before > _anchorMs && before - _anchorMs < 250) {
        _anchorMs = before;
      }
    }
    _syncTicker();
    _update();
  }

  /// 不等位置推送，按当前时间重新外推一次。
  void refresh() => _update();

  void _syncTicker() {
    final run = _animate && _playing;
    if (run && !_ticker.isActive) {
      _ticker.start();
    } else if (!run && _ticker.isActive) {
      _ticker.stop();
    }
  }

  void _update() {
    final v = _estimate();
    if (v == _value) return;
    _value = v;
    notifyListeners();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }
}
