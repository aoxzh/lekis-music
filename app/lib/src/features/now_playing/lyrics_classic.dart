// 经典歌词：Apple Music / Spotify 风格的逐行滚动视图（默认视图）。
//
// 当前句停留在视口 36% 的黄金阅读位置，上下非当前句采用纯净白色透明层级与
// 渐进景深模糊；鼠标悬停歌词区或手动滚动时平滑清除模糊、无任何侧边栏或
// 遮字横线，悬停行显示半透明玻璃圆角胶囊与右侧对齐时间戳，点击任意一句即刻
// 跳转并恢复平滑弹簧跟随。
//
// 性能：整个列表只在当前句或交互态变化时重建；逐字填充由 [LyricsClock] 驱动
// 独立 painter（按屏幕刷新率外推，不触发重建/重排）；行透明直接写进文字颜色
// 而非 Opacity 图层；模糊仅覆盖当前句附近的可见窗口，低电量与悬停/浏览时清零。

import 'dart:async';
import 'dart:math' as math;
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
import 'package:lekis/src/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

part 'lyrics_classic_karaoke.dart';
part 'lyrics_classic_scroll_seek.dart';

/// Visual presentation profile for synced and plain lyrics.
///
/// * [classic]: Apple Music / Spotify-style Classic Now Playing lyrics
///   (default, full-bleed fluid backdrop).
/// * [cdLiner]: Warm editorial liner-notes presentation for the Braun M-701
///   CD Player — responsive CJK-friendly sizing, crisp `w700` vs `w500`
///   weight hierarchy, Braun-accent active gutter tick, deliberate-motion
///   pointer hover guard, and gentler optical blur.
enum LyricsPresentation { classic, cdLiner }

/// Where the active line sits, as a fraction of the viewport height (~36% from
/// top gives upcoming lyrics generous breathing room like Apple Music).
const double _activeLineAnchor = 0.36;

/// Inactive lines further than this from the active one skip the blur layer
/// so offscreen lines do not allocate extra GPU layers.
const int _blurWindow = 5;

/// After the user scrolls manually, auto-follow resumes after this idle pause.
const Duration _resumeFollowAfter = Duration(milliseconds: 3500);

/// A gap at least this long before the first line (or on a blank
/// "instrumental" line) shows the breathing-dots interlude.
const int _interludeMinMs = 3000;

/// Widest a lyric line gets in the roomy layout; longer text wraps so wide
/// panes stay readable.
const double _maxLineWidth = 720;

/// Narrow windows (the split Now Playing pane) get a tighter column.
const double _compactMaxLineWidth = 560;

/// Pure-white alpha hierarchy for a line [distance] lines away from active
/// (`0` = active, positive = upcoming, negative = already sung).
double _lineOpacity(int distance) => switch (distance.abs()) {
  0 => 0.98,
  1 => distance > 0 ? 0.44 : 0.38,
  2 => 0.30,
  _ => 0.24,
};

/// Apple Music optical depth-of-field blur for a line [distance] lines away:
/// active line stays razor sharp (0 px), adjacent ~0.8 px, progressive up to
/// ~2.2 px for distant lines while auto-following.
double _lineBlur(int distance) => switch (distance.abs()) {
  0 => 0.0,
  1 => 0.8,
  2 => 1.5,
  _ => 2.2,
};

/// Gentler optical depth-of-field blur for [LyricsPresentation.cdLiner] so
/// distant lines stay clean and editorial on both warm oak and dark walnut.
double _cdLinerBlur(int distance) => switch (distance.abs()) {
  0 => 0.0,
  1 => 0.5,
  2 => 1.0,
  _ => 1.5,
};

/// Editorial opacity hierarchy for [LyricsPresentation.cdLiner].
double _cdLinerOpacity(int distance) => switch (distance.abs()) {
  0 => 0.98,
  1 => distance > 0 ? 0.46 : 0.36,
  2 => 0.30,
  _ => 0.22,
};

/// Responsive base font size for [LyricsPresentation.cdLiner], tuned so
/// typical 13–16 char CJK lyric lines fit cleanly on a single line at
/// narrow desktop & phone widths without single-character orphan wraps.
double _cdLinerFontSize(double width, double userScale) {
  final t = ((width - 320.0) / 220.0).clamp(0.0, 1.0);
  return (18.0 + t * 4.5) * userScale;
}

/// Soft top (~8%) / bottom (~14%) fade so lyrics melt organically into the
/// blurred album-artwork backdrop.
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
    stops: [0.0, 0.08, 0.86, 1.0],
  ).createShader(rect),
  blendMode: BlendMode.dstIn,
  child: child,
);

/// 经典（Apple Music / Spotify 风格）同步歌词视图：
/// 当前句停留在视口约 36% 处，其余句子按距离采用纯净白色透明层级与渐进景深模糊；
/// 隐藏滚动条与冗余侧边条，点击任意一句即刻跳转。
class ClassicLyrics extends ConsumerStatefulWidget {
  const ClassicLyrics({
    super.key,
    required this.lyrics,
    required this.style,
    this.compact = false,
    this.lowPower = false,
    this.presentation = LyricsPresentation.classic,
    this.fontScale = 1.0,
  });

  final ParsedLyrics lyrics;
  final TextStyle style;

  /// 窄窗口：行宽和左右留白收紧一点。
  final bool compact;

  /// 减少动态 / 低电量：不做逐行模糊与动画过渡。
  final bool lowPower;

  /// Visual presentation profile (default [LyricsPresentation.classic]).
  final LyricsPresentation presentation;

  /// User-configured lyrics font scale (used by responsive profiles).
  final double fontScale;

  @override
  ConsumerState<ClassicLyrics> createState() => _ClassicLyricsState();
}

class _ClassicLyricsState extends ConsumerState<ClassicLyrics>
    with SingleTickerProviderStateMixin {
  final _scroll = ScrollController();
  final _contentKey = GlobalKey();
  final _introKey = GlobalKey();
  late List<GlobalKey> _lineKeys = _keysFor(widget.lyrics);
  late final AnimationController _spring = AnimationController.unbounded(
    vsync: this,
  )..addListener(_onSpringTick);

  /// Active item: -1 = intro dots (or nothing yet), otherwise a line index.
  int? _active;
  bool _userScrolling = false;
  bool _pointerHovering = false;
  bool _hoverArmed = false;
  Offset? _lastPointerPos;
  bool _programmaticScroll = false;
  Timer? _resumeTimer;

  bool get _isCdLiner => widget.presentation == LyricsPresentation.cdLiner;

  static List<GlobalKey> _keysFor(ParsedLyrics l) =>
      List.generate(l.lines.length, (_) => GlobalKey());

  bool get _hasIntro =>
      widget.lyrics.lines.isNotEmpty &&
      widget.lyrics.lines.first.startMs >= _interludeMinMs;

  double get _lineWidth => _isCdLiner
      ? 560
      : (widget.compact ? _compactMaxLineWidth : _maxLineWidth);

  double _horizontalPaddingFor(double viewportWidth) {
    if (_isCdLiner) {
      return viewportWidth < 460 ? 10.0 : LekisSpacing.md;
    }
    return widget.compact ? LekisSpacing.md : LekisSpacing.lg;
  }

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
    }
  }

  @override
  void dispose() {
    _resumeTimer?.cancel();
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
      target = pos.minScrollExtent;
    } else {
      // Top padding equals viewport * _activeLineAnchor, so scrolling by the
      // item's offset inside the content column places it on the anchor.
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

  void _scheduleResume() {
    _resumeTimer?.cancel();
    _resumeTimer = Timer(_resumeFollowAfter, () {
      if (!mounted) return;
      setState(() => _userScrolling = false);
      _follow(_active ?? -1, animate: !widget.lowPower);
    });
  }

  void _beginUserScroll({bool scheduleResume = false}) {
    _spring.stop();
    _resumeTimer?.cancel();
    if (!_userScrolling) {
      // Manual browsing clears depth blur immediately so every line is crisp.
      setState(() => _userScrolling = true);
    }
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
    ref.read(playerActionsProvider).seek(targetMs);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => mounted ? _follow(index, animate: !widget.lowPower) : null,
    );
  }

  bool _onScrollNotification(ScrollNotification n) {
    if (_programmaticScroll) return false;
    if (n is ScrollStartNotification && n.dragDetails != null) {
      _beginUserScroll(scheduleResume: false);
    } else if (n is ScrollUpdateNotification &&
        !_userScrolling &&
        n.dragDetails != null) {
      _beginUserScroll(scheduleResume: false);
    } else if (n is ScrollEndNotification && _userScrolling) {
      _scheduleResume();
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final lyrics = widget.lyrics;
    // Rebuilds only when the active line index changes, not every tick.
    final active = ref.watch(positionProvider.select(lyrics.indexAt));
    if (active != _active) {
      final first = _active == null;
      _active = active;
      // In CD liner mode, auto-advancing to a new line disarms stationary-
      // pointer hover so the cursor never leaves a stuck highlight box on
      // whichever line scrolled underneath it.
      if (_isCdLiner && !first && !_userScrolling && _hoverArmed) {
        _hoverArmed = false;
        _pointerHovering = false;
      }
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => mounted ? _follow(active, animate: !first) : null,
      );
    }
    // 开关注音会改变每一行的高度（注音带）：当前句按新的布局重新对齐到锚点。
    ref.listen(lyricsRubyProvider, (_, _) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => mounted ? _follow(_active ?? -1, animate: false) : null,
      );
    });

    final allowHover = !_isCdLiner || _hoverArmed;
    final browsing = _userScrolling || (_pointerHovering && allowHover);
    // Smoothly clear depth-of-field blur while hovering or manually scrolling
    // so reading ahead/back is crystal clear; also skip during route flight.
    final blurOn =
        !widget.lowPower && !browsing && NowPlayingMotion.settledOf(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final h = constraints.maxHeight.isFinite
            ? constraints.maxHeight
            : MediaQuery.sizeOf(context).height;
        final w = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width;
        final showHoverTimestamp = _isCdLiner
            ? w >= 460
            : (!widget.compact && w >= 360);
        final effectiveStyle = _isCdLiner
            ? widget.style.copyWith(
                fontSize: _cdLinerFontSize(w, widget.fontScale),
              )
            : widget.style;
        final hPad = _horizontalPaddingFor(w);

        return MouseRegion(
          onEnter: (event) {
            if (_isCdLiner) {
              // Wait for deliberate pointer motion before showing hover
              // chrome so mounting over a stationary cursor stays calm.
              _lastPointerPos = event.position;
              return;
            }
            if (!_pointerHovering) setState(() => _pointerHovering = true);
          },
          onHover: _isCdLiner
              ? (event) {
                  final prev = _lastPointerPos;
                  _lastPointerPos = event.position;
                  if (!_hoverArmed &&
                      prev != null &&
                      (event.position - prev).distanceSquared >= 9.0) {
                    setState(() {
                      _hoverArmed = true;
                      _pointerHovering = true;
                    });
                  }
                }
              : null,
          onExit: (_) {
            _lastPointerPos = null;
            if (_pointerHovering || _hoverArmed) {
              setState(() {
                _pointerHovering = false;
                _hoverArmed = false;
              });
            }
          },
          child: Listener(
            onPointerSignal: (event) {
              if (event is PointerScrollEvent &&
                  event.scrollDelta.dy != 0 &&
                  _scroll.hasClients &&
                  _scroll.position.maxScrollExtent > 0) {
                _beginUserScroll(scheduleResume: true);
              }
            },
            child: NotificationListener<ScrollNotification>(
              onNotification: _onScrollNotification,
              child: _edgeFade(
                child: ScrollConfiguration(
                  behavior: ScrollConfiguration.of(context)
                      .copyWith(scrollbars: false),
                  child: SingleChildScrollView(
                    controller: _scroll,
                    padding: EdgeInsets.only(
                      top: h * _activeLineAnchor,
                      bottom: h * (1 - _activeLineAnchor),
                      left: hPad,
                      right: hPad,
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
                                  style: effectiveStyle,
                                  active: active < 0,
                                  startMs: 0,
                                  endMs: lyrics.lines.first.startMs,
                                ),
                              for (var i = 0; i < lyrics.lines.length; i++)
                                _LyricLineTile(
                                  key: _lineKeys[i],
                                  index: i,
                                  line: lyrics.lines[i],
                                  nextStartMs: i + 1 < lyrics.lines.length
                                      ? lyrics.lines[i + 1].startMs
                                      : null,
                                  style: effectiveStyle,
                                  distance: i - active,
                                  blur: blurOn,
                                  browsing: browsing,
                                  showHoverTimestamp: showHoverTimestamp,
                                  lowPower: widget.lowPower,
                                  presentation: widget.presentation,
                                  allowHoverHighlight: allowHover,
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
            ),
          ),
        );
      },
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
