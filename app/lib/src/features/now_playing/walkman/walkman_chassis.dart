part of 'cassette_painter.dart';

/// 拉丝铝合金面板容器（带细腻横向发丝纹、金属斜切高光与可选四角螺丝）。
class BrushedChassis extends StatelessWidget {
  const BrushedChassis({
    super.key,
    required this.child,
    this.borderRadius = 20,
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

    // 底部投影
    canvas.drawRRect(
      rrect.shift(const Offset(0, 4)),
      Paint()..color = Colors.black.withValues(alpha: 0.48),
    );

    // 金属渐变本体
    canvas.drawRRect(
      rrect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: [0.0, 0.18, 0.75, 1.0],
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

    // 确定性横向拉丝纹理
    final rnd = math.Random(7);
    final lightHair = Paint()
      ..color = Colors.white.withValues(alpha: 0.14)
      ..strokeWidth = 0.7;
    final darkHair = Paint()
      ..color = Colors.black.withValues(alpha: 0.07)
      ..strokeWidth = 0.7;
    double y = 0;
    while (y < size.height) {
      final x0 = rnd.nextDouble() * size.width * 0.25;
      final x1 = size.width - rnd.nextDouble() * size.width * 0.25;
      canvas.drawLine(
        Offset(x0, y),
        Offset(x1, y),
        rnd.nextBool() ? lightHair : darkHair,
      );
      y += 1.4 + rnd.nextDouble() * 1.8;
    }

    // 对角金属光泽
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          stops: const [0.0, 0.45, 0.55, 1.0],
          colors: [
            Colors.transparent,
            Colors.white.withValues(alpha: 0.16),
            Colors.transparent,
            Colors.transparent,
          ],
        ).createShader(rect),
    );
    canvas.restore();

    // 斜切描边
    canvas.drawRRect(
      rrect.deflate(0.75),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: 0.75),
            Colors.black.withValues(alpha: 0.28),
          ],
        ).createShader(rect),
    );

    if (screws && size.width > 80 && size.height > 80) {
      const inset = 14.0;
      for (final p in [
        const Offset(inset, inset),
        Offset(size.width - inset, inset),
        Offset(inset, size.height - inset),
        Offset(size.width - inset, size.height - inset),
      ]) {
        _drawScrew(canvas, p, 4.2);
      }
    }
  }

  @override
  bool shouldRepaint(_BrushedChassisPainter old) =>
      old.borderRadius != borderRadius || old.screws != screws;
}

/// 经典烤漆蓝色随身听机身容器（可选顶部银色端盖条）。
class EnamelBody extends StatelessWidget {
  const EnamelBody({
    super.key,
    required this.child,
    this.borderRadius = 22,
    this.topCapHeight = 0,
    this.color = WalkmanColors.enamel,
  });

  final Widget child;
  final double borderRadius;
  final double topCapHeight;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _EnamelBodyPainter(
        borderRadius: borderRadius,
        topCapHeight: topCapHeight,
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
    required this.color,
  });

  final double borderRadius;
  final double topCapHeight;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(rect, Radius.circular(borderRadius));

    if (borderRadius > 0) {
      canvas.drawRRect(
        rrect.shift(const Offset(0, 6)),
        Paint()..color = Colors.black.withValues(alpha: 0.55),
      );
    }

    final hi = Color.lerp(color, Colors.white, 0.14)!;
    final lo = Color.lerp(color, Colors.black, 0.26)!;
    canvas.drawRRect(
      rrect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          stops: const [0.0, 0.25, 0.8, 1.0],
          colors: [hi, color, color, lo],
        ).createShader(rect),
    );

    canvas.save();
    canvas.clipRRect(rrect);

    // 顶部经典拉丝银端盖（仅 Cover 竖握模式启用）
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
      canvas.drawLine(
        Offset(0, topCapHeight),
        Offset(size.width, topCapHeight),
        Paint()
          ..color = Colors.black.withValues(alpha: 0.45)
          ..strokeWidth = 1.5,
      );
      canvas.drawLine(
        Offset(0, topCapHeight + 1.5),
        Offset(size.width, topCapHeight + 1.5),
        Paint()
          ..color = Colors.white.withValues(alpha: 0.22)
          ..strokeWidth = 1,
      );
    }

    // 烤漆表面漫反射高光
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const [0.0, 0.35, 1.0],
          colors: [
            Colors.white.withValues(alpha: 0.12),
            Colors.transparent,
            Colors.black.withValues(alpha: 0.16),
          ],
        ).createShader(rect),
    );
    canvas.restore();

    if (borderRadius > 0) {
      canvas.drawRRect(
        rrect.deflate(0.8),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.3
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.white.withValues(alpha: 0.42),
              Colors.black.withValues(alpha: 0.45),
            ],
          ).createShader(rect),
      );
    }
  }

  @override
  bool shouldRepaint(_EnamelBodyPainter old) =>
      old.borderRadius != borderRadius ||
      old.topCapHeight != topCapHeight ||
      old.color != color;
}

/// 凹陷暗色仪表框（VU 表、计数器、键槽背景通用）。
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
    return DecoratedBox(
      decoration: BoxDecoration(
        color: WalkmanColors.recess,
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.16),
          width: 1,
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0xAA000000),
            blurRadius: 4,
            offset: Offset(0, 1.5),
          ),
        ],
      ),
      child: Padding(padding: padding, child: child),
    );
  }
}


void _drawScrew(Canvas canvas, Offset center, double radius) {
  canvas.drawCircle(
    center,
    radius,
    Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.35, -0.35),
        colors: const [Color(0xFFF0F1F3), Color(0xFF75787E)],
      ).createShader(Rect.fromCircle(center: center, radius: radius)),
  );
  canvas.drawLine(
    center + Offset(-radius * 0.55, -radius * 0.55),
    center + Offset(radius * 0.55, radius * 0.55),
    Paint()
      ..color = Colors.black.withValues(alpha: 0.55)
      ..strokeWidth = 1.1,
  );
}
