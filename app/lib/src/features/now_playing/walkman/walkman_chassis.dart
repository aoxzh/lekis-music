part of 'cassette_painter.dart';

/// 阳极氧化拉丝铝面板容器（细腻微米级横向拉丝 + CNC 顶部斜切高光 + 可选精密内六角/一字螺丝）。
class BrushedChassis extends StatelessWidget {
  const BrushedChassis({
    super.key,
    required this.child,
    this.borderRadius = 16,
    this.screws = false,
    this.padding = EdgeInsets.zero,
  });

  final Widget child;
  final double borderRadius;
  final bool screws;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _BrushedChassisPainter(
        borderRadius: borderRadius,
        screws: screws,
      ),
      child: Padding(padding: padding, child: child),
    );
  }
}

class _BrushedChassisPainter extends CustomPainter {
  const _BrushedChassisPainter({
    required this.borderRadius,
    required this.screws,
  });

  final double borderRadius;
  final bool screws;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(rect, Radius.circular(borderRadius));

    if (borderRadius > 0) {
      // 双层真实物理投影（环境漫射影 + 贴地接触影）
      canvas.drawRRect(
        rrect.shift(const Offset(0, 12)),
        Paint()
          ..color = Colors.black.withValues(alpha: 0.45)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 18),
      );
      canvas.drawRRect(
        rrect.shift(const Offset(0, 3)),
        Paint()..color = Colors.black.withValues(alpha: 0.65),
      );
    }

    // 阳极氧化深灰铝材渐变本体
    canvas.drawRRect(
      rrect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: [0.0, 0.08, 0.65, 1.0],
          colors: [
            WalkmanColors.metalHi,
            WalkmanColors.metal,
            WalkmanColors.metalMid,
            WalkmanColors.metalLo,
          ],
        ).createShader(rect),
    );

    canvas.save();
    canvas.clipRRect(rrect);

    // 细腻横向阳极氧化发丝纹（克制不杂乱）
    final rnd = math.Random(19);
    final lightHair = Paint()
      ..color = Colors.white.withValues(alpha: 0.032)
      ..strokeWidth = 0.65;
    final darkHair = Paint()
      ..color = Colors.black.withValues(alpha: 0.055)
      ..strokeWidth = 0.65;
    double y = 0;
    while (y < size.height) {
      final x0 = rnd.nextDouble() * size.width * 0.2;
      final x1 = size.width - rnd.nextDouble() * size.width * 0.2;
      canvas.drawLine(
        Offset(x0, y),
        Offset(x1, y),
        rnd.nextBool() ? lightHair : darkHair,
      );
      y += 1.6 + rnd.nextDouble() * 2.0;
    }

    // 柔和顶部缎面金属漫反射
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          stops: const [0.0, 0.35, 0.65, 1.0],
          colors: [
            Colors.white.withValues(alpha: 0.06),
            Colors.transparent,
            Colors.transparent,
            Colors.black.withValues(alpha: 0.16),
          ],
        ).createShader(rect),
    );
    canvas.restore();

    // CNC 倒角边框高光
    canvas.drawRRect(
      rrect.deflate(0.65),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const [0.0, 0.2, 0.85, 1.0],
          colors: [
            Colors.white.withValues(alpha: 0.24),
            Colors.white.withValues(alpha: 0.07),
            Colors.black.withValues(alpha: 0.35),
            Colors.black.withValues(alpha: 0.65),
          ],
        ).createShader(rect),
    );

    if (screws && size.width > 120 && size.height > 100) {
      const inset = 12.0;
      for (final p in [
        const Offset(inset, inset),
        Offset(size.width - inset, inset),
        Offset(inset, size.height - inset),
        Offset(size.width - inset, size.height - inset),
      ]) {
        _drawScrew(canvas, p, 3.6);
      }
    }
  }

  @override
  bool shouldRepaint(_BrushedChassisPainter old) =>
      old.borderRadius != borderRadius || old.screws != screws;
}

/// 旗舰卡座阳极氧化黑铝机身容器（可选顶部钛灰饰带与四角精密螺丝）。
class EnamelBody extends StatelessWidget {
  const EnamelBody({
    super.key,
    required this.child,
    this.borderRadius = 18,
    this.topCapHeight = 0,
    this.screws = false,
    this.color = WalkmanColors.enamel,
  });

  final Widget child;
  final double borderRadius;
  final double topCapHeight;
  final bool screws;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _EnamelBodyPainter(
        borderRadius: borderRadius,
        topCapHeight: topCapHeight,
        screws: screws,
        color: color,
      ),
      child: child,
    );
  }
}

class _EnamelBodyPainter extends CustomPainter {
  const _EnamelBodyPainter({
    required this.borderRadius,
    required this.topCapHeight,
    required this.screws,
    required this.color,
  });

  final double borderRadius;
  final double topCapHeight;
  final bool screws;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(rect, Radius.circular(borderRadius));

    if (borderRadius > 0) {
      canvas.drawRRect(
        rrect.shift(const Offset(0, 14)),
        Paint()
          ..color = Colors.black.withValues(alpha: 0.52)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 22),
      );
      canvas.drawRRect(
        rrect.shift(const Offset(0, 4)),
        Paint()..color = Colors.black.withValues(alpha: 0.72),
      );
    }

    final hi = Color.lerp(color, Colors.white, 0.08)!;
    final lo = Color.lerp(color, Colors.black, 0.34)!;
    canvas.drawRRect(
      rrect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const [0.0, 0.14, 0.78, 1.0],
          colors: [hi, color, Color.lerp(color, lo, 0.45)!, lo],
        ).createShader(rect),
    );

    canvas.save();
    canvas.clipRRect(rrect);

    // 细腻阳极氧化横向微拉丝纹理
    final rnd = math.Random(11);
    final lightHair = Paint()
      ..color = Colors.white.withValues(alpha: 0.028)
      ..strokeWidth = 0.65;
    final darkHair = Paint()
      ..color = Colors.black.withValues(alpha: 0.05)
      ..strokeWidth = 0.65;
    double y = 0;
    while (y < size.height) {
      final x0 = rnd.nextDouble() * size.width * 0.22;
      final x1 = size.width - rnd.nextDouble() * size.width * 0.22;
      canvas.drawLine(
        Offset(x0, y),
        Offset(x1, y),
        rnd.nextBool() ? lightHair : darkHair,
      );
      y += 1.8 + rnd.nextDouble() * 2.2;
    }

    // 顶部拉丝钛灰端盖（Cover 竖握模式启用）
    if (topCapHeight > 0) {
      final capRect = Rect.fromLTWH(0, 0, size.width, topCapHeight);
      canvas.drawRect(
        capRect,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              WalkmanColors.metalHi,
              WalkmanColors.metal,
              WalkmanColors.metalLo,
            ],
          ).createShader(capRect),
      );
      // 机械分模线（暗槽 + 亮边）
      canvas.drawLine(
        Offset(0, topCapHeight),
        Offset(size.width, topCapHeight),
        Paint()
          ..color = Colors.black.withValues(alpha: 0.72)
          ..strokeWidth = 1.2,
      );
      canvas.drawLine(
        Offset(0, topCapHeight + 1.2),
        Offset(size.width, topCapHeight + 1.2),
        Paint()
          ..color = Colors.white.withValues(alpha: 0.12)
          ..strokeWidth = 0.9,
      );
    }

    // 顶部缎面铝反射光
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const [0.0, 0.25, 1.0],
          colors: [
            Colors.white.withValues(alpha: 0.06),
            Colors.transparent,
            Colors.black.withValues(alpha: 0.18),
          ],
        ).createShader(rect),
    );
    canvas.restore();

    if (borderRadius > 0) {
      canvas.drawRRect(
        rrect.deflate(0.75),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: const [0.0, 0.18, 0.88, 1.0],
            colors: [
              Colors.white.withValues(alpha: 0.24),
              Colors.white.withValues(alpha: 0.06),
              Colors.black.withValues(alpha: 0.45),
              Colors.black.withValues(alpha: 0.72),
            ],
          ).createShader(rect),
      );
    }

    if (screws && size.width > 160 && size.height > 120) {
      const inset = 11.0;
      for (final p in [
        const Offset(inset, inset),
        Offset(size.width - inset, inset),
        Offset(inset, size.height - inset),
        Offset(size.width - inset, size.height - inset),
      ]) {
        _drawScrew(canvas, p, 3.4);
      }
    }
  }

  @override
  bool shouldRepaint(_EnamelBodyPainter old) =>
      old.borderRadius != borderRadius ||
      old.topCapHeight != topCapHeight ||
      old.screws != screws ||
      old.color != color;
}

/// CNC 金属面板分模缝（1px 深暗沟槽 + 1px 底部倒角反光，强化整机硬件结构感）。
class DeckSeam extends StatelessWidget {
  const DeckSeam({super.key, this.margin = EdgeInsets.zero});

  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: margin,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(height: 1.0, color: Colors.black.withValues(alpha: 0.68)),
          Container(height: 0.9, color: Colors.white.withValues(alpha: 0.08)),
        ],
      ),
    );
  }
}

/// 真实内凹暗色仪表窗 / 键槽框（带内顶阴影 + 底部高光倒角）。
class RecessedBezel extends StatelessWidget {
  const RecessedBezel({
    super.key,
    required this.child,
    this.borderRadius = 10,
    this.padding = const EdgeInsets.all(6),
  });

  final Widget child;
  final double borderRadius;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _RecessedBezelPainter(borderRadius: borderRadius),
      child: Padding(padding: padding, child: child),
    );
  }
}

class _RecessedBezelPainter extends CustomPainter {
  const _RecessedBezelPainter({required this.borderRadius});

  final double borderRadius;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(rect, Radius.circular(borderRadius));

    // 深暗底腔
    canvas.drawRRect(rrect, Paint()..color = WalkmanColors.recess);

    // 内部顶部阴影（真实内陷感）
    canvas.save();
    canvas.clipRRect(rrect);
    final shadowH = math.min(12.0, size.height * 0.35);
    canvas.drawRect(
      Rect.fromLTWH(0, 0, size.width, shadowH),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.black.withValues(alpha: 0.72),
            Colors.transparent,
          ],
        ).createShader(Rect.fromLTWH(0, 0, size.width, shadowH)),
    );
    canvas.restore();

    // 上暗下亮的内凹倒角描边
    canvas.drawRRect(
      rrect.deflate(0.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.black.withValues(alpha: 0.85),
            Colors.black.withValues(alpha: 0.35),
            Colors.white.withValues(alpha: 0.14),
          ],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_RecessedBezelPainter old) =>
      old.borderRadius != borderRadius;
}

void _drawScrew(Canvas canvas, Offset center, double radius) {
  // 螺丝沉孔暗环
  canvas.drawCircle(
    center,
    radius * 1.18,
    Paint()..color = Colors.black.withValues(alpha: 0.55),
  );
  // 阳极枪灰精密螺丝头
  canvas.drawCircle(
    center,
    radius,
    Paint()
      ..shader = const RadialGradient(
        center: Alignment(-0.35, -0.35),
        colors: [Color(0xFF7B818E), Color(0xFF393D47), Color(0xFF1F2228)],
      ).createShader(Rect.fromCircle(center: center, radius: radius)),
  );
  // 十字槽
  final slotPaint = Paint()
    ..color = Colors.black.withValues(alpha: 0.72)
    ..strokeWidth = math.max(0.7, radius * 0.28)
    ..strokeCap = StrokeCap.round;
  canvas.drawLine(
    center + Offset(-radius * 0.52, -radius * 0.52),
    center + Offset(radius * 0.52, radius * 0.52),
    slotPaint,
  );
  canvas.drawLine(
    center + Offset(radius * 0.52, -radius * 0.52),
    center + Offset(-radius * 0.52, radius * 0.52),
    slotPaint,
  );
}
