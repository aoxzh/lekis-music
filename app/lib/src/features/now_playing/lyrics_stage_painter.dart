part of 'lyrics_stage.dart';

// ---------------------------------------------------------------------------
// 绘制
// ---------------------------------------------------------------------------

class _StagePainter extends CustomPainter {
  _StagePainter({
    required this.scene,
    required this.clock,
    required this.style,
    required this.sparks,
    required this.still,
    required this.browsing,
    required this.bright,
    required this.accent,
  }) : super(repaint: clock);

  final _Scene scene;
  final LyricsClock clock;
  final LyricsStageStyle style;
  final bool sparks;

  /// 减少动态：不弹、不转、不模糊，只按时间点亮。
  final bool still;

  /// 手动浏览：整句静态、全部点亮。
  final bool browsing;
  final Color bright;
  final Color accent;

  final Paint _line = Paint()
    ..strokeCap = StrokeCap.round
    ..style = PaintingStyle.stroke;
  final Paint _fill = Paint();

  @override
  void paint(Canvas canvas, Size size) {
    final t = clock.value / 1000;
    final cur = scene.current;
    if (browsing) {
      if (cur != null) _paintLine(canvas, size, cur, t, 1, settled: true);
      return;
    }
    // 上一句随新句到来淡出。
    final prev = scene.previous;
    if (prev != null && cur != null && !still) {
      final gone = (t - (cur.line.start - scene.lead)) / _lineGone;
      if (gone < 1) {
        _paintLine(canvas, size, prev, t, 1 - _easeOutCubic(gone));
      }
    }
    final interlude = scene.interludeAt(t);
    if (interlude != null) {
      _paintInterlude(canvas, size, t, interlude.$1, interlude.$2);
    } else if (cur != null) {
      _paintLine(canvas, size, cur, t, 1);
    }
  }

  void _paintLine(
    Canvas canvas,
    Size size,
    _LineArt art,
    double t,
    double fade, {
    bool settled = false,
  }) {
    if (fade <= 0.01) return;
    switch (style) {
      case LyricsStageStyle.flow:
        for (final p in art.words) {
          _paintWord(canvas, p, Offset.zero, t, art.fontSize, fade, settled);
        }
      case LyricsStageStyle.steps:
        _paintSteps(canvas, size, art, t, fade, settled);
      case LyricsStageStyle.tilt:
        _paintTilt(canvas, art, t, fade, settled);
      case LyricsStageStyle.facing:
        art.facing!.paint(
          canvas,
          t,
          still: still,
          browsing: settled,
          sparks: sparks,
        );
    }
  }

  /// 一个词此刻的样子：等待（不可见）、正在唱、唱完（mygo 的 stageWord）。
  void _paintWord(
    Canvas canvas,
    _Placed p,
    Offset shift,
    double t,
    double f,
    double fade,
    bool settled,
  ) {
    final w = p.word, s = p.shape, g = p.glyph;
    final origin = p.center + shift;
    if (settled || still) {
      final sung = settled || t >= w.start;
      canvas.save();
      canvas.translate(origin.dx + s.x, origin.dy + s.y);
      canvas.rotate(s.rot * _deg);
      canvas.scale(s.scale);
      g.paint(canvas, bright, (sung ? 0.9 : 0.35) * fade);
      canvas.restore();
      return;
    }
    final start = w.start - _flowLead;
    final end = w.sungEnd;
    final since = t - start;
    if (since <= 0) return;
    final after = t - end;
    final singing = math.max(0.08, end - w.start);

    // 等待的位置：偏到一边、半大、转着、模糊。
    var x = s.x + math.sin(s.y) * f * 1.6;
    var y = s.y + math.cos(s.x) * f * 0.8;
    final e = _springStep(since);
    x = _lerp(x, s.x, e);
    y = _lerp(y, s.y, e);
    var scale = _lerp(0.5, s.scale * 1.4, e);
    var rot = _lerp(s.rot + 20, s.rot, e);
    var opacity = _clamp01(since / 0.1);
    final blur = 10 * (1 - _clamp01(since / 0.2));
    var alpha = _lerp(0.5, 1, _clamp01(since / singing));
    var glow = _clamp01(since / math.max(0.08, 0.3 * singing));
    if (after > 0) {
      // 唱完：缩回、变暗、慢慢漂移。
      final q = _easeOutCubic(after / 0.5);
      scale = _lerp(s.scale * 1.4, s.scale, q);
      opacity = _lerp(1, 0.82, q);
      rot = s.rot + s.drift * _clamp01(after / 5);
      alpha = _lerp(1, 0.5, _easeOutCubic(after / 0.8));
      glow = 1 - _clamp01(after / 0.9);
    }
    final o = opacity * fade;
    if (o <= 0.01) return;
    final cx = origin.dx + x, cy = origin.dy + y;
    canvas.save();
    canvas.translate(cx, cy);
    canvas.rotate(rot * _deg);
    canvas.scale(scale);
    g.paint(canvas, bright, alpha * o, blur: blur);
    if (glow > 0.01) {
      // 光晕：同一个词，强调色，糊开罩在上面。
      g.paint(canvas, accent, 0.85 * glow * o, blur: f * 0.2, tone: 1);
    }
    canvas.restore();
    if (sparks) {
      _paintSparks(
        canvas,
        Offset(cx, cy),
        g.width * scale,
        g.height * scale,
        t - w.start,
        w.start * 1000,
        p.last,
        fade,
      );
    }
  }

  /// 阶梯：每行从引导线一侧滑入（mygo 的 partitaLine）。
  void _paintSteps(
    Canvas canvas,
    Size size,
    _LineArt art,
    double t,
    double fade,
    bool settled,
  ) {
    final grow = 1 + 0.05 * (1 - fade);
    canvas.save();
    if (grow != 1) {
      canvas.translate(size.width / 2, size.height / 2);
      canvas.scale(grow);
      canvas.translate(-size.width / 2, -size.height / 2);
    }
    final side = art.fontSize * 0.8;
    for (var r = 0; r < art.rows.length; r++) {
      final row = art.rows[r];
      final since = t - row.start;
      var x = row.offset.dx, scale = 1.0, opacity = 1.0;
      if (!settled && !still) {
        final from = row.offset.dx + (row.left ? -side : side);
        if (since <= 0) continue;
        final e = _springStep(since);
        x = _lerp(from, row.offset.dx, e);
        scale = _lerp(0.85, 1, e);
        opacity = _clamp01(since / 0.1);
      }
      final o = opacity * fade;
      if (o <= 0.01) continue;
      final c = row.rect.center;
      canvas.save();
      canvas.translate(c.dx + x, c.dy + row.offset.dy);
      canvas.scale(scale);
      canvas.translate(-c.dx, -c.dy);
      // 引导线：行尾下方的直角，进场时画出来，唱时亮起强调色。
      final guide = settled || still ? 1.0 : _easeOutCubic(since / 0.4);
      final Color color;
      if (settled || t >= row.end) {
        color = bright.withValues(alpha: bright.a * 0.22 * o * guide);
      } else if (since > 0) {
        color = accent.withValues(alpha: accent.a * o * guide);
      } else {
        color = bright.withValues(alpha: bright.a * 0.14 * o * guide);
      }
      if (guide > 0) _paintGuide(canvas, row, guide, color);
      for (final p in art.words) {
        if (p.row != r) continue;
        _paintWord(canvas, p, Offset.zero, t, art.fontSize, o, settled);
      }
      canvas.restore();
    }
    canvas.restore();
  }

  void _paintGuide(Canvas canvas, _Row row, double guide, Color color) {
    _line
      ..color = color
      ..strokeWidth = 1;
    final r = row.rect;
    final bottom = r.bottom;
    if (row.left) {
      canvas.drawLine(
        Offset(r.left - 8, bottom + 16),
        Offset(r.left - 8, bottom + 16 - 32 * guide),
        _line,
      );
      canvas.drawLine(
        Offset(r.left - 16, bottom + 8),
        Offset(r.left - 16 + (r.width + 36) * guide, bottom + 8),
        _line,
      );
    } else {
      canvas.drawLine(
        Offset(r.right + 8, bottom + 16),
        Offset(r.right + 8, bottom + 16 - 32 * guide),
        _line,
      );
      canvas.drawLine(
        Offset(r.right + 16, bottom + 8),
        Offset(r.right + 16 - (r.width + 36) * guide, bottom + 8),
        _line,
      );
    }
  }

  /// 倾斜：每行升起淡入，字在唱到时鼓起（mygo 的 tiltLine）。
  void _paintTilt(
    Canvas canvas,
    _LineArt art,
    double t,
    double fade,
    bool settled,
  ) {
    canvas.save();
    canvas.translate(0, -12 * (1 - fade));
    final size = art.fontSize;
    for (var pi = 0; pi < art.parts.length; pi++) {
      final part = art.parts[pi];
      final since = t - part.start;
      final lean = part.lean;
      final color = lean ? accent : bright;
      final tone = lean ? 1 : 0;
      final pulse = lean ? 0.18 : 0.15;
      final stagger = lean ? 0.05 : 0.04;
      var inT = 1.0, rise = 0.0, scale = 1.0;
      if (!settled && !still) {
        inT = _easeOutQuad(since / (lean ? 0.6 : 0.55));
        rise = (lean ? 24 : 20) * (1 - inT);
        if (lean) scale = 0.92 + 0.08 * inT;
      }
      if (inT <= 0.01) continue;
      final c = part.rect.center;
      canvas.save();
      canvas.translate(c.dx, c.dy + rise);
      canvas.scale(scale);
      canvas.translate(-c.dx, -c.dy);
      for (final ch in art.chars) {
        if (ch.part != pi) continue;
        var s = 1.0, shown = 1.0, alpha = 1.0;
        if (settled || still) {
          alpha = settled || t >= ch.start ? 0.92 : 0.4;
        } else {
          final d = ch.duration;
          final tt = t - ch.start;
          final double swell;
          if (tt < 0) {
            swell = 0;
          } else if (tt <= d) {
            swell = math.sin(tt / d * math.pi);
          } else {
            swell = 0.25 * _clamp01((tt - d) / (d * 1.2));
          }
          s = 1 + swell * pulse;
          shown = _easeOutQuad((since - ch.k * stagger) / 0.5);
        }
        final a = alpha * inT * shown * fade;
        if (a <= 0.01) continue;
        var y = 0.0;
        if (lean) {
          // 斜行的字上下交错，从两倍远处落下来。
          y = size / 6 * (2 - shown);
          if (ch.k.isEven) y = -y;
        }
        canvas.save();
        canvas.translate(ch.center.dx, ch.center.dy + y);
        if (s != 1) canvas.scale(s);
        ch.glyph.paint(canvas, color, a, tone: tone);
        canvas.restore();
        if (sparks && ch.spark && !settled) {
          _paintSparks(
            canvas,
            Offset(ch.center.dx, ch.center.dy + y),
            ch.glyph.width * s,
            ch.glyph.height * s,
            t - ch.start,
            ch.wordStart * 1000,
            ch.sparkLast,
            fade,
          );
        }
      }
      canvas.restore();
    }
    canvas.restore();
  }

  /// 火花：词落定时从边缘飞出几道强调色短线，先白后褪、越飞越短；句尾
  /// 的词更多更远（mygo 的 stageSparks）。只是 drawLine，很便宜。
  void _paintSparks(
    Canvas canvas,
    Offset c,
    double w,
    double h,
    double since,
    double seed,
    bool last,
    double fade,
  ) {
    if (since < 0 || since >= _sparkTime) return;
    final t = since / _sparkTime;
    var n = 9;
    var reach = math.max(w, h) * 0.75;
    if (last) {
      n = 16;
      reach *= 1.6;
    }
    final u = 1 - t;
    final out = 1 - u * u * u;
    final color = Color.lerp(accent, const Color(0xFFFFFFFF), 0.6 * u)!;
    _line
      ..color = color.withValues(alpha: 0.9 * u * u * fade)
      ..strokeWidth = 0.8 + 1.6 * u;
    for (var i = 0; i < n; i++) {
      final angle = 2 * math.pi * (i + _rand(seed, i.toDouble()) * 0.7) / n;
      final dx = math.cos(angle), dy = math.sin(angle);
      final edge = w / 2 * 0.7 * dx.abs() + h / 2 * 0.7 * dy.abs();
      final head = edge + reach * (0.55 + 0.45 * _rand(seed, i + 50.0)) * out;
      final tail = math.max(edge, head - reach * 0.3 * u);
      canvas.drawLine(
        Offset(c.dx + dx * tail, c.dy + dy * tail),
        Offset(c.dx + dx * head, c.dy + dy * head),
        _line,
      );
    }
  }

  /// 间奏：三颗呼吸的圆点，随下一句临近依次点亮。
  void _paintInterlude(
    Canvas canvas,
    Size size,
    double t,
    double from,
    double to,
  ) {
    final progress = _clamp01((t - from) / math.max(0.1, to - from));
    final breath = still ? 1.0 : 1 + 0.12 * math.sin(t * 1000 / 420);
    const r = 8.0, gap = 18.0;
    final cx = size.width / 2, cy = size.height / 2;
    for (var i = 0; i < 3; i++) {
      final lit = _clamp01(progress * 3 - i);
      _fill.color = bright.withValues(alpha: bright.a * (0.2 + 0.7 * lit));
      canvas.drawCircle(
        Offset(cx + (i - 1) * (2 * r + gap), cy),
        r * breath,
        _fill,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _StagePainter old) =>
      old.scene != scene ||
      old.clock != clock ||
      old.style != style ||
      old.sparks != sparks ||
      old.still != still ||
      old.browsing != browsing ||
      old.bright != bright ||
      old.accent != accent;
}

// ---------------------------------------------------------------------------
// 底部与浮层
// ---------------------------------------------------------------------------

/// 底部：这一句的翻译，和淡淡的下一句。
class _StageFooter extends StatelessWidget {
  const _StageFooter({
    required this.translation,
    required this.next,
    required this.lowPower,
  });

  final String? translation;
  final String? next;
  final bool lowPower;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fg = theme.colorScheme.onSurface;
    final duration = lowPower ? Duration.zero : LekisMotion.normal;
    final tr = translation?.trim();
    final nx = next?.trim();
    final hasTr = tr != null && tr.isNotEmpty;
    final hasNext = nx != null && nx.isNotEmpty;
    if (!hasTr && !hasNext) return const SizedBox.shrink();
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (hasTr)
          AnimatedSwitcher(
            duration: duration,
            child: Text(
              tr,
              key: ValueKey('tr-$tr'),
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: lyricTextStyleFor(
                tr,
                (theme.textTheme.titleMedium ?? const TextStyle()).copyWith(
                  color: fg.withValues(alpha: 0.72),
                  fontWeight: FontWeight.w600,
                  height: 1.35,
                ),
              ),
            ),
          ),
        if (hasTr && hasNext) const SizedBox(height: LekisSpacing.xs),
        if (hasNext)
          AnimatedSwitcher(
            duration: duration,
            child: Text(
              nx,
              key: ValueKey('next-$nx'),
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: lyricTextStyleFor(
                nx,
                (theme.textTheme.bodyMedium ?? const TextStyle()).copyWith(
                  color: fg.withValues(alpha: 0.32),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _ManualChip extends StatelessWidget {
  const _ManualChip({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = Theme.of(context).colorScheme.onSurface;
    // Same pill as every other chip: the chip theme owns the fill, shape and
    // label style; the button only adds the glyph.
    return ActionChip(
      avatar: Icon(Icons.my_location_rounded, size: LekisSpacing.lg),
      label: Text(
        context.l10n.pick('回到当前', 'Back to current'),
        style: TextStyle(color: fg),
      ),
      onPressed: onTap,
      visualDensity: VisualDensity.compact,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
  }
}
