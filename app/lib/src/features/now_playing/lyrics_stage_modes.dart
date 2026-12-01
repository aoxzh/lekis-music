part of 'lyrics_stage.dart';

class _RowPlan {
  _RowPlan(this.from, this.to, this.x, this.y, this.scale, this.left);

  final int from, to;
  final double x, y, scale;
  final bool left;
}

/// mygo 的 partitaRows：像手写那样把一句不均匀地分成几行。
List<_RowPlan> _partitaRows(List<_Word> words, double seed, double h) {
  final units = _stageUnits(words);
  if (units.isEmpty) return const [];
  var k = 0.0;
  double random() {
    k++;
    return _rand(seed, k);
  }

  final count = math.min(units.length, math.max(1, (h * 0.65 / 100).floor()));
  final rows = <_RowPlan>[];
  var left = units.length, unit = 0;
  for (var i = 0; i < count; i++) {
    var n = left;
    if (i < count - 1) {
      final avg = left / (count - i);
      n = math.min(
        (avg * 1.5).ceil(),
        math.max(1, (avg + (random() - 0.5) * avg).round()),
      );
    }
    n = math.max(1, math.min(n, left - (count - i - 1)));
    final stagger = 20 + random() * 80;
    final isLeft = i.isEven;
    rows.add(
      _RowPlan(
        units[unit].$1,
        units[unit + n - 1].$2,
        isLeft ? -stagger : stagger,
        (i - (count - 1) / 2) * 2.5,
        0.8 + random() * 0.9,
        isLeft,
      ),
    );
    unit += n;
    left -= n;
  }
  return rows;
}

/// 阶梯：几行错落叠在中间，每行一条直角引导线。
_LineArt _layoutSteps(_StageLine l, Size size, TextStyle base, double f) {
  final style = _bare(base, f, FontWeight.w800);
  final plans = _partitaRows(l.words, l.start, size.height);
  final staggerScale = (size.width / 900).clamp(0.35, 1.0);
  final glyphs = <_Glyph>[];
  final placedRows = <List<(_Glyph, _Word, _Shape)>>[];
  final boxes = <Size>[];
  final margins = <(double, double)>[];
  final overhang = <double>[];
  for (final plan in plans) {
    final words = l.words.sublist(plan.from, plan.to);
    final seed = words.first.start;
    final j = f * 0.25;
    final items = <(_Glyph, _Word, _Shape)>[];
    for (var i = 0; i < words.length; i++) {
      final ws = seed + i * 7.13;
      final g = _Glyph(words[i].text, style);
      glyphs.add(g);
      items.add((
        g,
        words[i],
        _Shape(
          (_rand(ws, 1) - 0.5) * j,
          (_rand(ws, 2) - 0.5) * j,
          (_rand(ws, 3) - 0.5) * 6,
          plan.scale,
          (_rand(ws, 8) - 0.5) * 20,
        ),
      ));
    }
    final shapes = [for (final it in items) it.$3];
    _spaceWords(shapes, [for (final it in items) it.$1.width], f * 0.1);
    shapes.last.margin = 0;
    var w = 0.0, h = 0.0;
    for (final it in items) {
      w += it.$1.width + it.$3.margin;
      h = math.max(h, it.$1.height);
    }
    final grow = math.max(0.0, f * (plan.scale * 1.4 - 1) / 2);
    placedRows.add(items);
    boxes.add(Size(w + 16, h + 6));
    margins.add((grow, grow + 10));
    // 行首、行尾的词唱时放大，会伸出行框。
    final k = (plan.scale * 1.4 - 1) / 2;
    overhang.add((items.first.$1.width + items.last.$1.width) * k);
  }

  var total = 0.0, widest = 0.0;
  for (var r = 0; r < plans.length; r++) {
    total += margins[r].$1 + boxes[r].height + margins[r].$2;
    widest = math.max(
      widest,
      boxes[r].width + overhang[r] + 2 * plans[r].x.abs() * staggerScale + 40,
    );
  }
  var y = (size.height - total) / 2;
  final rows = <_Row>[];
  final placed = <_Placed>[];
  for (var r = 0; r < plans.length; r++) {
    y += margins[r].$1;
    final rect = Rect.fromLTWH(
      (size.width - boxes[r].width) / 2,
      y,
      boxes[r].width,
      boxes[r].height,
    );
    y += boxes[r].height + margins[r].$2;
    final items = placedRows[r];
    final first = items.first.$2, last = items.last.$2;
    rows.add(
      _Row(
        rect: rect,
        offset: Offset(plans[r].x * staggerScale, plans[r].y),
        left: plans[r].left,
        start: first.start - _flowLead,
        end: last.sungEnd,
      ),
    );
    var cursor = rect.left + 8;
    for (final it in items) {
      placed.add(
        _Placed(
          it.$1,
          it.$2,
          it.$3,
          Offset(cursor + it.$1.width / 2, rect.center.dy),
          row: r,
        ),
      );
      cursor += it.$1.width + it.$3.margin;
    }
  }
  if (placed.isNotEmpty) placed.last.last = true;

  final art = _LineArt(
    line: l,
    fontSize: f,
    glyphs: glyphs,
    words: placed,
    rows: rows,
    fit: math.min(
      1,
      math.min(
        size.width * 0.94 / math.max(widest, 1),
        size.height * 0.95 / math.max(total, 1),
      ),
    ),
  );
  _wordTimes(art, _flowLead);
  return art;
}

/// 倾斜的分行规划（词的下标区间）。
class _PartPlan {
  _PartPlan(this.from, this.to);

  final int from, to;
  bool lean = false;
  bool tail = false;
}

/// mygo 的 splitParts：在单位边界上切成 n 行，切点尽量平分字数，更愿意
/// 切在标点后。
List<_PartPlan> _splitParts(List<_Word> words, List<(int, int)> units, int n) {
  final total = _charCount(words).toDouble();
  final before = List<double>.filled(units.length + 1, 0);
  for (var i = 0; i < units.length; i++) {
    before[i + 1] =
        before[i] + _charCount(words.sublist(units[i].$1, units[i].$2));
  }
  final parts = <_PartPlan>[];
  var from = 0;
  for (var k = 1; k < n; k++) {
    var at = -1;
    var best = 0.0;
    for (var cut = from + 1; cut <= units.length - (n - k); cut++) {
      var d = (before[cut] - total * k / n).abs();
      final text = words[units[cut - 1].$2 - 1].text;
      final runes = text.runes;
      if (runes.isNotEmpty &&
          _punctRe.hasMatch(String.fromCharCode(runes.last))) {
        d -= total * 0.15;
      }
      if (at < 0 || d < best) {
        at = cut;
        best = d;
      }
    }
    parts.add(_PartPlan(units[from].$1, units[at - 1].$2));
    from = at;
  }
  parts.add(_PartPlan(units[from].$1, units.last.$2));
  return parts;
}

/// mygo 的 tiltParts：越长的句子分越多行（一到四行），约三行里一行倾斜；
/// 放不下就再多分一行。
List<_PartPlan> _tiltParts(
  List<_Word> words,
  double seed,
  bool Function(List<_PartPlan>) fits,
) {
  final units = _stageUnits(words);
  if (units.isEmpty) return const [];
  final chars = _charCount(words);
  final score =
      math.log(chars + 4) / math.log(24) * (_rand(seed, 1) * 0.6 + 0.7) * 0.75;
  var n = 4;
  const thresholds = [0.45, 1.05, 1.7];
  for (var i = 0; i < thresholds.length; i++) {
    if (score < thresholds[i]) {
      n = i + 1;
      break;
    }
  }
  List<_PartPlan> parts;
  while (true) {
    parts = _splitParts(words, units, math.min(n, units.length));
    final lean = <int>[
      for (var i = 0; i < parts.length; i++)
        if (_rand(seed, 100.0 + i) < 0.35) i,
    ];
    if (lean.isNotEmpty) {
      parts[lean[(_rand(seed, 200) * lean.length).floor()]].lean = true;
    }
    if (n >= 4 || n >= units.length || fits(parts)) break;
    n++;
  }
  final k = parts.length;
  if (k > 1 && !parts[k - 1].lean) {
    final last = _charCount(words.sublist(parts[k - 1].from, parts[k - 1].to));
    final before = _charCount(
      words.sublist(parts[k - 2].from, parts[k - 2].to),
    );
    parts[k - 1].tail = last <= 2 && last * 2 <= before;
  }
  return parts;
}

/// 倾斜：一到四个大号短行上下排在中间。
_LineArt _layoutTilt(_StageLine l, Size size, TextStyle base, double size0) {
  final avail = size.width * 0.85;
  final seed = l.start;
  TextStyle styleFor(bool lean, double s) => _bare(
    base,
    s,
    lean ? FontWeight.w300 : FontWeight.w400,
    height: lean ? 1.25 : 1.35,
    fontStyle: lean ? FontStyle.italic : null,
  );

  double partWidth(_PartPlan p, double s) {
    final buf = StringBuffer();
    for (var i = p.from; i < p.to; i++) {
      buf.write(l.words[i].text);
      if (l.words[i].spaceAfter) buf.write(' ');
    }
    final text = buf.toString().trim();
    final tp = TextPainter(
      text: TextSpan(text: text, style: styleFor(p.lean, s)),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    final w = tp.width;
    tp.dispose();
    return w + text.runes.length * s * (p.lean ? 0.15 : 0.08);
  }

  double widest(List<_PartPlan> parts, double s) {
    var m = 0.0;
    for (final p in parts) {
      m = math.max(m, partWidth(p, s));
    }
    return m;
  }

  final plans = _tiltParts(
    l.words,
    seed,
    (parts) => widest(parts, size0) <= avail,
  );
  var sz = size0;
  final m = widest(plans, sz);
  if (m > avail) sz *= math.max(0.5, avail / m);

  final glyphCache = <(String, bool, bool), _Glyph>{};
  final chars = <_TiltChar>[];
  final partRows = <(int, int, double, double)>[]; // 字区间、宽、高
  for (var pi = 0; pi < plans.length; pi++) {
    final plan = plans[pi];
    final s = plan.tail ? sz * 1.18 : sz;
    final style = styleFor(plan.lean, s);
    final spacing = plan.lean ? 0.15 : 0.08;
    final gap = plan.lean ? 0.35 : 0.25;
    final first = chars.length;
    var cursor = 0.0, height = 0.0, k = 0;
    for (var wi = plan.from; wi < plan.to; wi++) {
      final w = l.words[wi];
      final runes = w.text.runes.toList();
      final each = (w.end - w.start) / math.max(runes.length, 1);
      for (var i = 0; i < runes.length; i++) {
        if (_isSpaceRune(runes[i])) {
          cursor += s * gap;
          continue;
        }
        final ch = String.fromCharCode(runes[i]);
        final g = glyphCache[(ch, plan.lean, plan.tail)] ??= _Glyph(ch, style);
        height = math.max(height, g.height);
        chars.add(
          _TiltChar(
            glyph: g,
            part: pi,
            // 先记横向位置，纵向等整体排完再补。
            center: Offset(cursor + g.width / 2, 0),
            start: w.start + i * each,
            duration: each.clamp(0.2, 0.9),
            k: k,
            spark: i == 0,
            sparkLast: pi == plans.length - 1 && wi == plan.to - 1,
            wordStart: w.start,
          ),
        );
        cursor += g.width + s * spacing;
        k++;
      }
      if (w.spaceAfter && wi < plan.to - 1) cursor += s * gap;
    }
    final width = math.max(0.0, cursor - s * spacing);
    partRows.add((first, chars.length, width, height));
  }

  final gapY = sz * 0.22;
  var total = 0.0;
  for (final r in partRows) {
    total += r.$4;
  }
  total += gapY * math.max(0, partRows.length - 1);
  var y = (size.height - total) / 2;
  final parts = <_TiltPart>[];
  final placedChars = <_TiltChar>[];
  for (var pi = 0; pi < partRows.length; pi++) {
    final (from, to, width, height) = partRows[pi];
    final left = (size.width - width) / 2;
    final rect = Rect.fromLTWH(left, y, width, height);
    for (var c = from; c < to; c++) {
      final ch = chars[c];
      placedChars.add(
        _TiltChar(
          glyph: ch.glyph,
          part: pi,
          center: Offset(left + ch.center.dx, rect.center.dy),
          start: ch.start,
          duration: ch.duration,
          k: ch.k,
          spark: ch.spark,
          sparkLast: ch.sparkLast,
          wordStart: ch.wordStart,
        ),
      );
    }
    parts.add(
      _TiltPart(
        rect: rect,
        lean: plans[pi].lean,
        start: l.words[plans[pi].from].start - _tiltLead,
        chars: to - from,
      ),
    );
    y += height + gapY;
  }

  final art = _LineArt(
    line: l,
    fontSize: sz,
    glyphs: glyphCache.values.toList(),
    chars: placedChars,
    parts: parts,
    fit: math.min(1, size.height * 0.95 / math.max(total, 1)),
  );
  for (final p in parts) {
    art.hot.add((p.start, p.start + 0.65 + p.chars * 0.05 + 0.5));
  }
  for (final ch in placedChars) {
    final settle = ch.duration * 2.2 + 0.05;
    art.hot.add((ch.start, ch.start + math.max(settle, _sparkTime)));
  }
  return art;
}

