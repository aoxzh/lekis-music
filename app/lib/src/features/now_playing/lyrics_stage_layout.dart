part of 'lyrics_stage.dart';

double _clamp01(double v) => v < 0 ? 0 : (v > 1 ? 1 : v);

double _lerp(double a, double b, double t) => a + (b - a) * t;

double _easeOutCubic(double t) {
  t = _clamp01(t);
  final u = 1 - t;
  return 1 - u * u * u;
}

double _easeOutQuad(double t) {
  t = _clamp01(t);
  return 1 - (1 - t) * (1 - t);
}

/// 刚度 200、阻尼 20 的弹簧（Folia / mygo 的参数）：略过冲，约半秒停稳。
double _springStep(double t) {
  if (t <= 0) return 0;
  final e = math.exp(-10 * t);
  return 1 - e * (math.cos(10 * t) + math.sin(10 * t));
}

/// 以句子和词为种子的小随机数：同一句每次出现都排得一样。
double _rand(double seed, double offset) {
  final x = math.sin(seed + offset) * 10000;
  return x - x.floorToDouble();
}

final RegExp _markRe = RegExp(r'[\p{P}\p{Z}\s]', unicode: true);
final RegExp _onlyMarksRe = RegExp(r'^[\p{P}\p{Z}\s]*$', unicode: true);
final RegExp _punctRe = RegExp(r'\p{P}', unicode: true);

bool _isSpaceRune(int r) => r == 0x20 || r == 0x09 || r == 0x3000;

bool _isCjk(int r) =>
    (r >= 0x3040 && r <= 0x30ff) || // かな
    (r >= 0x3400 && r <= 0x9fff) || // 汉字
    (r >= 0xac00 && r <= 0xd7af) || // 谚文
    (r >= 0xf900 && r <= 0xfaff);

// ---------------------------------------------------------------------------
// 时间轴
// ---------------------------------------------------------------------------

/// 舞台上的一个词，时间以秒计。
class _Word {
  const _Word(this.text, this.start, this.end, {required this.spaceAfter});

  final String text;
  final double start;
  final double end;

  /// 原文里这个词后面有空格（英文词之间）。
  final bool spaceAfter;

  /// 至少唱 0.15 秒。
  double get sungEnd => math.max(end, start + 0.15);
}

/// 舞台上的一句（空行已去掉）。
class _StageLine {
  _StageLine(this.line, this.words, this.end);

  final LyricLine line;
  final List<_Word> words;

  /// 这一句唱完的时间（秒）。
  final double end;

  double get start => line.startMs / 1000;
}

/// 没有逐字时间的行：中日韩每个字一个词，其余按空格分词，按字数分掉这句
/// 85% 的时长（最后一点留给换气，mygo 的做法）。
List<_Word> _spreadWords(String text, double start, double end) {
  final words = <(String, bool)>[];
  final cur = StringBuffer();
  void flush(bool space) {
    if (cur.isEmpty) return;
    words.add((cur.toString(), space));
    cur.clear();
  }

  for (final r in text.runes) {
    if (_isSpaceRune(r)) {
      flush(true);
    } else if (_isCjk(r)) {
      flush(false);
      words.add((String.fromCharCode(r), false));
    } else {
      cur.writeCharCode(r);
    }
  }
  flush(false);
  if (words.isEmpty) return const [];
  var total = 0;
  for (final w in words) {
    total += w.$1.runes.length;
  }
  final span = (end - start) * 0.85;
  var at = start;
  return [
    for (final w in words)
      () {
        final d = span * w.$1.runes.length / math.max(total, 1);
        final word = _Word(w.$1, at, at + d, spaceAfter: w.$2);
        at += d;
        return word;
      }(),
  ];
}

List<_StageLine> _stageLines(ParsedLyrics lyrics) {
  final src = lyrics.lines;
  final out = <_StageLine>[];
  for (var i = 0; i < src.length; i++) {
    final line = src[i];
    if (line.isInstrumental || line.startMs < 0) continue;
    final start = line.startMs / 1000;
    // 下一行（包括空行：空行就是这一句结束的地方）。
    final next = i + 1 < src.length ? src[i + 1].startMs / 1000 : null;
    var words = <_Word>[];
    if (line.hasWordTimings) {
      final raw = line.words!;
      for (var k = 0; k < raw.length; k++) {
        final w = raw[k];
        final text = w.text.trim();
        if (text.isEmpty) {
          if (words.isNotEmpty) {
            final last = words.removeLast();
            words.add(_Word(last.text, last.start, last.end, spaceAfter: true));
          }
          continue;
        }
        var end = w.endMs / 1000;
        // 句尾词的结束时间常被推到下一句；给它一个自然的上限。
        if (k == raw.length - 1) end = math.min(end, w.startMs / 1000 + 2.5);
        words.add(
          _Word(
            text,
            w.startMs / 1000,
            math.max(end, w.startMs / 1000),
            spaceAfter: w.text != w.text.trimRight(),
          ),
        );
      }
    }
    if (words.isEmpty) {
      final end = math.min(start + 6, next ?? start + 6);
      words = _spreadWords(line.text.trim(), start, math.max(end, start + 1));
    }
    if (words.isEmpty) continue;
    out.add(_StageLine(line, words, words.last.sungEnd));
  }
  return out;
}

/// [ms] 时刻在唱的句子；-1 表示第一句之前。
int _indexAt(List<_StageLine> lines, double ms) {
  var lo = 0, hi = lines.length - 1, ans = -1;
  while (lo <= hi) {
    final mid = (lo + hi) >> 1;
    if (lines[mid].line.startMs <= ms) {
      ans = mid;
      lo = mid + 1;
    } else {
      hi = mid - 1;
    }
  }
  return ans;
}

int _charCount(Iterable<_Word> words) {
  var n = 0;
  for (final w in words) {
    n += w.text.runes.length;
  }
  return n;
}

// ---------------------------------------------------------------------------
// 字形缓存
// ---------------------------------------------------------------------------

/// 去掉颜色的文字样式（颜色 / 前景画笔在 [_Glyph] 里按需填）。
TextStyle _bare(
  TextStyle base,
  double size,
  FontWeight weight, {
  double height = 1.15,
  FontStyle? fontStyle,
}) => TextStyle(
  fontFamily: base.fontFamily,
  fontFamilyFallback: base.fontFamilyFallback,
  locale: base.locale,
  fontSize: size,
  fontWeight: weight,
  fontStyle: fontStyle,
  height: height,
  letterSpacing: 0,
);

/// 一个词（或一个字）的排版。尺寸只量一次；画的时候按量化后的颜色透明度
/// 和模糊半径取一份缓存的段落，代替每帧 saveLayer。
class _Glyph {
  _Glyph(this.text, this.style) {
    final probe = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    width = probe.width;
    height = probe.height;
    probe.dispose();
  }

  final String text;
  final TextStyle style;
  late final double width;
  late final double height;
  final Map<int, TextPainter> _cache = {};

  Offset get _origin => Offset(-width / 2, -height / 2);

  /// 以原点为中心，用 [color] × [alpha] 画出来；[blur] 是遮罩模糊的
  /// sigma。[tone] 区分不同颜色来源（正文 / 强调色），缓存按它分开。
  void paint(
    Canvas canvas,
    Color color,
    double alpha, {
    double blur = 0,
    int tone = 0,
  }) {
    final a = (_clamp01(alpha) * _alphaSteps).round();
    if (a <= 0) return;
    final b = blur < 0.4 ? 0 : blur.round().clamp(1, 24);
    final key = (tone << 16) | (b << 8) | a;
    final painter = _cache[key] ??= _make(
      color.withValues(alpha: color.a * a / _alphaSteps),
      b,
    );
    painter.paint(canvas, _origin);
  }

  TextPainter _make(Color color, int blur) {
    final s = blur == 0
        ? style.copyWith(color: color)
        : style.copyWith(
            foreground: Paint()
              ..color = color
              ..maskFilter = MaskFilter.blur(BlurStyle.normal, blur.toDouble()),
          );
    return TextPainter(
      text: TextSpan(text: text, style: s),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
  }

  void dispose() {
    for (final p in _cache.values) {
      p.dispose();
    }
    _cache.clear();
  }
}

// ---------------------------------------------------------------------------
// 排版
// ---------------------------------------------------------------------------

/// 一个词的站位：偏移、倾角（度）、大小、唱完后的漂移角（度）和右边距。
class _Shape {
  _Shape(this.x, this.y, this.rot, this.scale, this.drift);

  final double x, y, rot, scale, drift;
  double margin = 0;
}

/// 给每个词后面留出位置：唱时放大 1.4 倍不会撞到下一个词（mygo 的
/// spaceWords）。
void _spaceWords(List<_Shape> shapes, List<double> widths, double gap) {
  for (var i = 0; i < shapes.length; i++) {
    final grow = widths[i] * (shapes[i].scale * 1.4 - 1) / 2;
    var next = 0.0, toward = 0.0;
    if (i + 1 < shapes.length) {
      next = widths[i + 1] * (shapes[i + 1].scale * 1.4 - 1) / 2;
      toward = shapes[i].x - shapes[i + 1].x;
    }
    shapes[i].margin = math.max(2 * gap, grow + next + toward + gap);
  }
}

/// 流动 / 阶梯里的一个词。
class _Placed {
  _Placed(this.glyph, this.word, this.shape, this.center, {this.row = 0});

  final _Glyph glyph;
  final _Word word;
  final _Shape shape;

  /// 排版位置的中心（阶梯里不含行的错位）。
  final Offset center;
  final int row;
  bool last = false;
}

/// 阶梯的一行。
class _Row {
  _Row({
    required this.rect,
    required this.offset,
    required this.left,
    required this.start,
    required this.end,
  });

  /// 排版位置（含内边距），错位前。
  final Rect rect;

  /// 静止时相对排版位置的错位。
  final Offset offset;

  /// 引导线在左边，从左边滑入。
  final bool left;

  /// 第一个词进场（已减去提前量） / 最后一个词唱完的时间。
  final double start;
  final double end;
}

/// 倾斜里的一个字。
class _TiltChar {
  _TiltChar({
    required this.glyph,
    required this.part,
    required this.center,
    required this.start,
    required this.duration,
    required this.k,
    required this.spark,
    required this.sparkLast,
    required this.wordStart,
  });

  final _Glyph glyph;
  final int part;
  final Offset center;

  /// 这个字被唱到的时间、鼓起的时长（秒）。
  final double start;
  final double duration;

  /// 在这一行里是第几个字（依次淡入）。
  final int k;
  final bool spark;
  final bool sparkLast;
  final double wordStart;
}

/// 倾斜的一行。
class _TiltPart {
  _TiltPart({
    required this.rect,
    required this.lean,
    required this.start,
    required this.chars,
  });

  final Rect rect;
  final bool lean;

  /// 这一行开始进场的时间（第一个词前 [_tiltLead]）。
  final double start;
  final int chars;
}

/// 一句排好的样子。
class _LineArt {
  _LineArt({
    required this.line,
    required this.fontSize,
    required this.glyphs,
    this.words = const [],
    this.rows = const [],
    this.chars = const [],
    this.parts = const [],
    this.facing,
    this.fit = 1,
  });

  final _StageLine line;
  final double fontSize;
  final List<_Glyph> glyphs;
  final List<_Placed> words;
  final List<_Row> rows;
  final List<_TiltChar> chars;
  final List<_TiltPart> parts;
  final _FacingPages? facing;

  /// 小于 1 表示放不下，需要按这个比例缩小字号重排。
  final double fit;

  /// 需要逐帧绘制的时间段（弹簧、光晕、火花），以及只需慢速刷新的漂移段。
  final List<(double, double)> hot = [];
  final List<(double, double)> drift = [];

  /// 点中的词的开始时间（秒）。
  double? hit(Offset p) {
    for (final w in words) {
      final rowOffset = rows.isEmpty ? Offset.zero : rows[w.row].offset;
      final c = w.center + rowOffset + Offset(w.shape.x, w.shape.y);
      final r = Rect.fromCenter(
        center: c,
        width: w.glyph.width * w.shape.scale,
        height: w.glyph.height * w.shape.scale,
      ).inflate(10);
      if (r.contains(p)) return w.word.start;
    }
    for (final ch in chars) {
      final r = Rect.fromCenter(
        center: ch.center,
        width: ch.glyph.width,
        height: ch.glyph.height,
      ).inflate(8);
      if (r.contains(p)) return ch.wordStart;
    }
    return null;
  }

  void dispose() {
    facing?.dispose();
    for (final g in glyphs) {
      g.dispose();
    }
  }
}

/// 流动：词按种子散开，整句靠左 / 居中 / 靠右，略高或略低。
_LineArt _layoutFlow(_StageLine l, Size size, TextStyle base, double f) {
  final style = _bare(base, f, FontWeight.w800);
  final seed = l.line.startMs.toDouble();
  final glyphs = [for (final w in l.words) _Glyph(w.text, style)];
  final widths = [for (final g in glyphs) g.width];
  final j = f * 0.6;
  final shapes = [
    for (var i = 0; i < glyphs.length; i++)
      _Shape(
        (_rand(seed + i, 1) - 0.5) * j,
        (_rand(seed + i, 2) - 0.5) * j,
        (_rand(seed + i, 3) - 0.5) * 10,
        1.1 + _rand(seed + i, 4) * 0.2,
        (_rand(seed + i, 5) - 0.5) * 10,
      ),
  ];
  _spaceWords(shapes, widths, f * 0.08);

  // 折行：左右各留 10%。
  final pad = size.width * 0.1;
  final avail = size.width - 2 * pad;
  final rows = <List<int>>[];
  var cur = <int>[];
  var x = 0.0;
  for (var i = 0; i < glyphs.length; i++) {
    if (cur.isNotEmpty && x + widths[i] > avail) {
      rows.add(cur);
      cur = [];
      x = 0;
    }
    cur.add(i);
    x += widths[i] + shapes[i].margin;
  }
  if (cur.isNotEmpty) rows.add(cur);

  double rowWidth(List<int> r) {
    var w = 0.0;
    for (final i in r) {
      w += widths[i] + shapes[i].margin;
    }
    return w - shapes[r.last].margin;
  }

  final rowGap = f * 0.3;
  var total = 0.0, widest = 0.0;
  final heights = <double>[];
  for (final r in rows) {
    var h = 0.0;
    for (final i in r) {
      h = math.max(h, glyphs[i].height);
    }
    heights.add(h);
    total += h;
    widest = math.max(widest, rowWidth(r));
  }
  total += rowGap * math.max(0, rows.length - 1);

  final justify = l.line.startMs % 3;
  const lifts = [-0.14, 0.0, 0.12];
  final lift = lifts[(l.line.startMs * 2) % 3] * size.height;
  final margin = f * 0.9;
  var top = (size.height - total) / 2 + lift;
  top = top.clamp(margin, math.max(margin, size.height - total - margin));

  final placed = <_Placed>[];
  var y = top;
  for (var r = 0; r < rows.length; r++) {
    final rw = rowWidth(rows[r]);
    var cursor = switch (justify) {
      0 => pad,
      1 => (size.width - rw) / 2,
      _ => size.width - pad - rw,
    };
    for (final i in rows[r]) {
      placed.add(
        _Placed(
          glyphs[i],
          l.words[i],
          shapes[i],
          Offset(cursor + widths[i] / 2, y + heights[r] / 2),
        ),
      );
      cursor += widths[i] + shapes[i].margin;
    }
    y += heights[r] + rowGap;
  }
  if (placed.isNotEmpty) placed.last.last = true;

  final art = _LineArt(
    line: l,
    fontSize: f,
    glyphs: glyphs,
    words: placed,
    fit: math.min(
      1,
      math.min(avail / math.max(widest, 1), size.height * 0.8 / total),
    ),
  );
  _wordTimes(art, _flowLead);
  return art;
}

/// 一个词从进场到光晕散尽要逐帧画；之后五秒在慢慢漂移。
void _wordTimes(_LineArt art, double lead) {
  for (final p in art.words) {
    final w = p.word;
    final start = w.start - lead;
    art.hot.add((start, math.max(start + 0.7, w.sungEnd + 0.9)));
    art.drift.add((w.sungEnd, w.sungEnd + 5));
  }
}

/// mygo 的 stageUnits：把一句切成「单位」，英文一个词一个，中日文到空格
/// 或标点为止的一段（长的四个字一切）。标点跟着前一个单位。
List<(int, int)> _stageUnits(List<_Word> words) {
  final units = <(int, int)>[];
  void phrase(int from, int to) {
    var n = (to - from + 3) ~/ 4;
    if (to - from <= 6) n = 1;
    for (var k = 0; k < n; k++) {
      units.add((
        from + (to - from) * k ~/ n,
        from + (to - from) * (k + 1) ~/ n,
      ));
    }
  }

  var from = 0;
  for (var i = 0; i < words.length; i++) {
    final w = words[i];
    if (i == from && units.isNotEmpty && _onlyMarksRe.hasMatch(w.text)) {
      units[units.length - 1] = (units.last.$1, i + 1);
      from = i + 1;
      continue;
    }
    final runes = w.text.runes;
    final last = runes.isEmpty ? '' : String.fromCharCode(runes.last);
    // 撇号和连字符把词连到下一个（It’s）。
    final joins = "'’-".contains(last) && last.isNotEmpty;
    final breaks = w.spaceAfter || (_markRe.hasMatch(last) && !joins);
    if (i + 1 == words.length || breaks) {
      phrase(from, i + 1);
      from = i + 1;
    }
  }
  return units;
}

/// 阶梯的行规划。
