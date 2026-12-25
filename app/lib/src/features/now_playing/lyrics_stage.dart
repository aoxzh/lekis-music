// 歌词舞台（可选；默认是经典视图）。照 egoist/mygo-music 的舞台重做，那边
// 又源自 Folia 的可视化：
//
// * 流动（Flow）：一次只有一句，占满整个舞台。句子按种子靠左 / 居中 /
//   靠右，略高或略低；每个词有自己的随机偏移、倾角和大小。词在唱到时才
//   从侧边、半大、模糊、转着的样子弹簧般落位，放大到 1.4 倍、亮起并带一圈
//   强调色光晕；唱完后缩回、变暗，慢慢漂移着转一点角度。
// * 阶梯（Steps，mygo 的「云阶」）：一句拆成几行错落的台阶，每行在它的
//   第一个词到来时从引导线一侧滑入，行下画一个直角引导线，唱时亮起强调色。
// * 倾斜（Tilt，mygo 的「倾诉」）：一句拆成一到四个大号短行，其中一行是
//   细斜体的强调色、字上下交错；字在被唱到时鼓起再回落，略大一点停住。
//
// 上一句在新句到来时 0.4 秒内淡出；长间奏显示三颗随进度点亮的呼吸点；
// 底部是翻译和下一句。
//
// 性能（mygo 用的是「只在会变时才要下一帧」，这里同样）：
// * 每句只在切换时排版一次（每个词 / 字一个 TextPainter）；之后每帧只做
//   canvas 变换和 drawParagraph，不重建 widget、不做布局。
// * 透明度、模糊、光晕不用 saveLayer：同一个词按量化后的透明度 / 模糊
//   半径缓存几份段落（[_Glyph]），每帧挑一份画。整块舞台没有 ShaderMask。
// * 时钟 [LyricsClock] 外推播放位置；只有弹簧 / 光晕 / 火花在动时才跑
//   Ticker（按屏幕刷新率，不节流以免 120Hz 下抖动），漂移阶段 10fps，
//   静止时等到下一个词再醒。暂停、手动浏览、低电量都不跑 Ticker。
// * 画布包在 RepaintBoundary 里，只有它自己重绘。

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/features/now_playing/lyric_typography.dart';
import 'package:lekis/src/features/now_playing/lyrics_classic.dart'
    show LyricsClock;
import 'package:lekis/src/features/now_playing/lyrics_parser.dart';
import 'package:lekis/src/features/now_playing/lyrics_stage_settings.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:lekis/src/widgets/lekis_glass_controls.dart';
import 'package:material_ui/material_ui.dart';

part 'lyrics_stage_layout.dart';
part 'lyrics_stage_modes.dart';
part 'lyrics_stage_painter.dart';

part 'lyrics_stage_facing.dart';

/// 底部翻译 / 下一句预留的高度。
const double _footerReserve = 96;

/// 手动翻阅后自动回到当前句的等待时间。
const Duration _manualResume = Duration(seconds: 3);

/// 词提前多久开始进场（秒）。倾斜样式更早露出整行。
const double _flowLead = 0.08;
const double _tiltLead = 0.25;

/// 上一句淡出的时长（秒）。
const double _lineGone = 0.4;

/// 一个词的火花飞多久（秒）。
const double _sparkTime = 0.6;

/// 一句唱完后，离下一句还有这么久（秒）才显示间奏呼吸点。
const double _interludeGap = 4;

/// 透明度量化的级数：同一个词最多缓存这么多份不同透明度的段落。
const int _alphaSteps = 32;

const double _deg = math.pi / 180;

// ---------------------------------------------------------------------------
// 舞台
// ---------------------------------------------------------------------------

/// 逐字跟唱的歌词舞台。
class LyricsStage extends ConsumerStatefulWidget {
  const LyricsStage({
    super.key,
    required this.lyrics,
    required this.style,
    required this.sparks,
    this.baseStyle,
    this.compact = false,
    this.lowPower = false,
  });

  final ParsedLyrics lyrics;
  final LyricsStageStyle style;
  final bool sparks;

  /// 字体族 / 回退字体和颜色从这里取；字号由舞台按宽度决定。
  final TextStyle? baseStyle;
  final bool compact;

  /// 减少动态 / 低电量：静态排版，按位置推送一步步点亮，不跑 Ticker。
  final bool lowPower;

  @override
  ConsumerState<LyricsStage> createState() => _LyricsStageState();
}

/// 一帧需要的全部排版。
class _Scene {
  _Scene({
    required this.lines,
    required this.focus,
    required this.current,
    required this.previous,
    required this.lead,
  });

  final List<_StageLine> lines;
  final int focus;
  final _LineArt? current;
  final _LineArt? previous;
  final double lead;

  /// [t] 秒时要显示的间奏区间。
  (double, double)? interludeAt(double t) {
    if (lines.isEmpty) return null;
    if (focus < 0) return (0, lines.first.start);
    if (focus + 1 >= lines.length) return null;
    final cur = lines[focus], next = lines[focus + 1];
    if (t > cur.end + 1 && next.start - cur.end > _interludeGap) {
      return (cur.end, next.start);
    }
    return null;
  }
}

class _LyricsStageState extends ConsumerState<LyricsStage>
    with SingleTickerProviderStateMixin {
  late final LyricsClock _clock = LyricsClock(this)..addListener(_onClock);
  late List<_StageLine> _lines = _stageLines(widget.lyrics);

  int _active = -1;
  bool _interlude = false;
  int? _manual;
  Timer? _manualTimer;
  Timer? _wake;
  double _dragDy = 0;
  bool _reduce = false;
  bool _building = false;

  /// 排好的句子，按句子下标缓存；只留当前句和上一句。
  final Map<int, _LineArt> _arts = {};
  Object? _artsKey;
  _Scene? _scene;

  double get _lead => switch (widget.style) {
    LyricsStageStyle.facing => 0,
    LyricsStageStyle.tilt => _tiltLead,
    _ => _flowLead,
  };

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
    _reduce = widget.lowPower || MediaQuery.disableAnimationsOf(context);
    _building = true;
    _sync();
    _building = false;
  }

  @override
  void didUpdateWidget(covariant LyricsStage old) {
    super.didUpdateWidget(old);
    if (old.lyrics != widget.lyrics) {
      _lines = _stageLines(widget.lyrics);
      _manualTimer?.cancel();
      _manual = null;
      _clearArts();
    }
    _reduce = widget.lowPower || MediaQuery.disableAnimationsOf(context);
    _building = true;
    _sync();
    _building = false;
  }

  @override
  void dispose() {
    _manualTimer?.cancel();
    _wake?.cancel();
    _clock.dispose();
    _clearArts();
    super.dispose();
  }

  void _clearArts() {
    final old = _arts.values.toList();
    _arts.clear();
    _artsKey = null;
    if (old.isEmpty) return;
    // 这一帧的 painter 可能还拿着它们，下一帧再释放。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final a in old) {
        a.dispose();
      }
    });
  }

  void _sync() {
    final (isPlaying, speed) = ref.read(
      playbackProvider.select((s) => (s.isPlaying, s.playbackSpeed)),
    );
    _clock.sync(ref.read(positionProvider), isPlaying, speed: speed);
    _onClock();
  }

  /// 时钟每走一步：看要不要换句 / 切间奏（只有这时才重建），再决定下一帧
  /// 什么时候要。
  void _onClock() {
    if (!mounted) return;
    final ms = _clock.value;
    // 提前一点换句，让第一个词的进场从头开始。
    final active = _indexAt(_lines, ms + _lead * 1000);
    final scene = _scene;
    final interlude =
        scene != null &&
        scene.focus == active &&
        scene.interludeAt(ms / 1000) != null;
    if (active != _active || interlude != _interlude) {
      _active = active;
      _interlude = interlude;
      if (!_building) setState(() {});
    }
    _schedule();
  }

  void _schedule() {
    _wake?.cancel();
    _wake = null;
    final scene = _scene;
    if (!_clock.playing || _reduce || _manual != null || scene == null) {
      _clock.animate = false;
      return;
    }
    final t = _clock.value / 1000;
    var next = double.infinity;
    var slow = 0.0;

    bool scan(_LineArt? art) {
      if (art == null) return false;
      for (final (a, b) in art.hot) {
        if (t >= a && t < b) return true;
        if (a > t && a < next) next = a;
      }
      return false;
    }

    final cur = scene.current;
    var hot = scan(cur) || scan(scene.previous);
    if (!hot && cur != null && scene.previous != null) {
      hot = t < cur.line.start - _lead + _lineGone;
    }
    if (!hot) {
      final interlude = scene.interludeAt(t);
      if (interlude != null) {
        slow = 0.05; // 呼吸点
      } else if (cur != null) {
        for (final (a, b) in cur.drift) {
          if (t >= a && t < b) {
            slow = 0.1; // 唱完的词在慢慢漂移
            break;
          }
        }
        // 间奏到来的时刻。
        if (scene.focus + 1 < _lines.length) {
          final il = cur.line.end + 1;
          if (il > t && il < next) next = il;
        }
      }
      // 下一句换上来的时刻。
      final focus = scene.focus;
      if (focus + 1 < _lines.length) {
        final s = _lines[focus + 1].start - _lead;
        if (s > t && s < next) next = s;
      }
    }
    _clock.animate = hot;
    if (hot) return;
    var wait = slow > 0 ? slow : math.min(next - t, 0.25);
    if (!wait.isFinite || wait <= 0) wait = 0.016;
    _wake = Timer(Duration(microseconds: (wait * 1e6).round()), _clock.refresh);
  }

  int get _focus {
    final m = _manual;
    if (m != null && m >= 0 && m < _lines.length) return m;
    return _active;
  }

  void _browse(int delta) {
    if (_lines.isEmpty) return;
    final base = _focus < 0 ? 0 : _focus;
    final next = (base + delta).clamp(0, _lines.length - 1);
    if (next == base && _focus >= 0) return;
    _manualTimer?.cancel();
    _manualTimer = Timer(_manualResume, _resumeFollow);
    setState(() => _manual = next);
  }

  void _resumeFollow() {
    _manualTimer?.cancel();
    _manualTimer = null;
    if (_manual == null || !mounted) return;
    setState(() => _manual = null);
  }

  void _onDragEnd(DragEndDetails details) {
    final v = details.primaryVelocity ?? 0;
    final dy = _dragDy;
    _dragDy = 0;
    if (dy.abs() < 36 && v.abs() < 140) return;
    _browse(dy < 0 || v < 0 ? 1 : -1);
  }

  void _onPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    _browse(event.scrollDelta.dy > 0 ? 1 : -1);
  }

  void _onTap(Offset local) {
    final focus = _focus;
    if (focus < 0 || focus >= _lines.length) return;
    final art = _scene?.current;
    final target =
        art?.facing?.hit(local, _clock.value / 1000, _manual != null) ??
        art?.hit(local) ??
        _lines[focus].start;
    _resumeFollow();
    ref.read(playerActionsProvider).seek((target * 1000).round());
  }

  _LineArt? _art(
    int index,
    Size size,
    TextStyle base,
    Color bright,
    Color accent,
  ) {
    if (index < 0 || index >= _lines.length) return null;
    final cached = _arts[index];
    if (cached != null) return cached;
    final l = _lines[index];
    final minFont = widget.compact ? 24.0 : 30.0;
    var f = switch (widget.style) {
      // 窄屏上 mygo 的 6.9% 宽太小；至少比流动的字号再大一点。
      LyricsStageStyle.tilt =>
        math.min(size.width * 0.06875, 90.0).clamp(minFont * 1.15, 90.0),
      LyricsStageStyle.steps =>
        (size.width * 0.045).clamp(minFont, 64.0) *
            0.8 *
            (_charCount(l.words) > 40 ? 0.8 : 1.0),
      LyricsStageStyle.flow => (size.width * 0.045).clamp(minFont, 64.0),
      LyricsStageStyle.facing =>
        (size.width * 0.12).clamp(minFont, 96.0) *
            (base.fontSize ?? LekisType.lyrics.size) /
            LekisType.lyrics.size,
    };
    _LineArt art;
    final lineBase = lyricTextStyleFor(l.line.text, base);
    for (var attempt = 0; ; attempt++) {
      art = switch (widget.style) {
        LyricsStageStyle.flow => _layoutFlow(l, size, lineBase, f),
        LyricsStageStyle.steps => _layoutSteps(l, size, lineBase, f),
        LyricsStageStyle.tilt => _layoutTilt(l, size, lineBase, f),
        LyricsStageStyle.facing => _layoutFacing(
          _lines,
          index,
          size,
          base,
          f,
          bright,
          accent,
        ),
      };
      // 放不下就缩小字号重排，最多三次，最小一半。
      if (art.fit >= 0.999 || attempt >= 2 || f <= minFont * 0.5) break;
      art.dispose();
      f = math.max(minFont * 0.5, f * art.fit * 0.98);
    }
    _arts[index] = art;
    return art;
  }

  _Scene _sceneFor(Size size, TextStyle base, Color bright, Color accent) {
    final key = (
      size,
      widget.style,
      widget.compact,
      base.fontSize,
      base.fontFamily,
      base.fontFamilyFallback,
      bright,
      accent,
    );
    if (key != _artsKey) {
      _clearArts();
      _artsKey = key;
    }
    final focus = _focus;
    final browsing = _manual != null;
    final withPrevious = !browsing && widget.style != LyricsStageStyle.facing;
    final keep = {focus, if (withPrevious) focus - 1};
    final stale = [
      for (final e in _arts.entries)
        if (!keep.contains(e.key)) e,
    ];
    for (final e in stale) {
      _arts.remove(e.key);
      WidgetsBinding.instance.addPostFrameCallback((_) => e.value.dispose());
    }
    return _Scene(
      lines: _lines,
      focus: focus,
      current: _art(focus, size, base, bright, accent),
      previous: withPrevious
          ? _art(focus - 1, size, base, bright, accent)
          : null,
      lead: _lead,
    );
  }

  void _stepLine(int delta) {
    if (_lines.isEmpty) return;
    final current = _focus < 0 ? 0 : _focus;
    final target = (current + delta).clamp(0, _lines.length - 1);
    setState(() => _manual = target);
    _manualTimer?.cancel();
    _manualTimer = Timer(_manualResume, _resumeFollow);
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowUp) {
      _stepLine(-1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      _stepLine(1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter) {
      final focus = _focus;
      if (focus >= 0 && focus < _lines.length) {
        _resumeFollow();
        ref.read(playerActionsProvider).seek(_lines[focus].line.startMs);
        return KeyEventResult.handled;
      }
    }
    if (key == LogicalKeyboardKey.escape && _manual != null) {
      _resumeFollow();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bright = widget.baseStyle?.color ?? theme.colorScheme.onSurface;
    final base = widget.baseStyle ?? LekisText.lyricsActive;
    // 强调色（光晕、斜行、引导线）：主色往前景色提一点亮度，深色背景上
    // 也读得清。
    final accent = Color.lerp(theme.colorScheme.primary, bright, 0.3)!;
    final browsing = _manual != null;
    final focus = _focus;
    final line = focus >= 0 && focus < _lines.length ? _lines[focus] : null;
    final next = focus + 1 < _lines.length ? _lines[focus + 1] : null;

    return LayoutBuilder(
      builder: (context, constraints) {
        final full = constraints.biggest;
        final facing = widget.style == LyricsStageStyle.facing;
        final reserve = facing
            ? math.min(72.0, full.height * 0.25)
            : _footerReserve;
        final size = Size(full.width, math.max(0, full.height - reserve));
        final scene = size.width < 40 || size.height < 40
            ? null
            : _sceneFor(size, base, bright, accent);
        _scene = scene;
        // 第一次排版前时钟回调还拿不到场景，这里补算一次间奏。
        _interlude =
            scene != null && scene.interludeAt(_clock.value / 1000) != null;
        _schedule();

        return Focus(
          onKeyEvent: _onKey,
          child: Listener(
            onPointerSignal: _onPointerSignal,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (d) => _onTap(d.localPosition),
              onVerticalDragStart: (_) => _dragDy = 0,
              onVerticalDragUpdate: (d) => _dragDy += d.delta.dy,
              onVerticalDragEnd: _onDragEnd,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Positioned.fill(
                    bottom: reserve,
                    child: Semantics(
                      button: line != null,
                      selected: line != null,
                      label: line == null
                          ? null
                          : line.line.translation == null
                          ? line.line.text
                          : '${line.line.text}，${line.line.translation}',
                      hint:
                          facing && next != null && line != null && !_interlude
                          ? context.l10n.pick(
                              '下一句：${next.line.text}。上下滑动浏览歌词，点按跳到当前句',
                              'Up next: ${next.line.text}. Swipe to browse, tap to jump to the current line.',
                              zhTw: '下一句：${next.line.text}。上下滑動瀏覽歌詞，點按跳到目前句',
                              ja: '次：${next.line.text}。上下スワイプで閲覧、タップで現在の行へ移動',
                            )
                          : context.l10n.pick(
                              '上下滑动浏览歌词，点按跳到这一句',
                              'Swipe up or down to browse lyrics, tap to jump to this line',
                              zhTw: '上下滑動瀏覽歌詞，點按跳到這一句',
                              ja: '上下スワイプで歌詞を閲覧、タップでこの行へ移動',
                            ),
                      excludeSemantics: true,
                      customSemanticsActions: _lines.isEmpty
                          ? null
                          : {
                              CustomSemanticsAction(
                                label: context.l10n.pick(
                                  '上一句歌词',
                                  'Previous lyric line',
                                  zhTw: '上一句歌詞',
                                  ja: '前の歌詞行',
                                ),
                              ): () =>
                                  _stepLine(-1),
                              CustomSemanticsAction(
                                label: context.l10n.pick(
                                  '下一句歌词',
                                  'Next lyric line',
                                  zhTw: '下一句歌詞',
                                  ja: '次の歌詞行',
                                ),
                              ): () =>
                                  _stepLine(1),
                              if (browsing)
                                CustomSemanticsAction(
                                  label: context.l10n.pick(
                                    '回到当前播放行',
                                    'Follow current line',
                                    zhTw: '回到目前播放行',
                                    ja: '現在の行に追従',
                                  ),
                                ): _resumeFollow,
                            },
                      onTap: line == null
                          ? null
                          : () {
                              _resumeFollow();
                              ref
                                  .read(playerActionsProvider)
                                  .seek(line.line.startMs);
                            },
                      child: RepaintBoundary(
                        child: scene == null
                            ? const SizedBox.expand()
                            : CustomPaint(
                                painter: _StagePainter(
                                  scene: scene,
                                  clock: _clock,
                                  style: widget.style,
                                  sparks: widget.sparks && !_reduce,
                                  still: _reduce,
                                  browsing: browsing,
                                  bright: bright,
                                  accent: accent,
                                ),
                                isComplex: true,
                                willChange: true,
                                child: const SizedBox.expand(),
                              ),
                      ),
                    ),
                  ),
                  if (_interlude && !browsing)
                    Positioned.fill(
                      bottom: reserve,
                      child: Semantics(
                        key: const ValueKey('stage-interlude'),
                        container: true,
                        label: context.l10n.pick(
                          '间奏',
                          'Instrumental interlude',
                          zhTw: '間奏',
                          ja: '間奏',
                        ),
                        child: const SizedBox.expand(),
                      ),
                    ),
                  Positioned(
                    left: LekisSpacing.lg,
                    right: LekisSpacing.lg,
                    bottom: LekisSpacing.lg,
                    child: _StageFooter(
                      translation: line?.line.translation,
                      next: facing && line != null && (browsing || !_interlude)
                          ? null
                          : next?.line.text,
                      lowPower: _reduce,
                    ),
                  ),
                  if (browsing)
                    Positioned(
                      top: LekisSpacing.sm,
                      right: LekisSpacing.lg,
                      child: _ManualChip(onTap: _resumeFollow),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
