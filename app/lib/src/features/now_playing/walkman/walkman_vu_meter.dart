part of 'walkman_gauges.dart';

/// 共享的模拟 VU 表状态控制器，由卡座单帧 Ticker 统一驱动。
class WalkmanVuController extends ChangeNotifier {
  final VuNeedlePhysics _physics = VuNeedlePhysics();

  double get left => _physics.left;
  double get right => _physics.right;
  bool get isAtRest => _physics.isAtRest;

  /// 根据当前左右声道 RMS 电平（0..1）步进欠阻尼表针弹簧。
  void step(
    double dt, {
    required bool active,
    required double rmsLeft,
    required double rmsRight,
  }) {
    final tl = active ? VuNeedlePhysics.deflection(rmsLeft) : 0.0;
    final tr = active ? VuNeedlePhysics.deflection(rmsRight) : 0.0;
    final prevL = _physics.left;
    final prevR = _physics.right;
    _physics.step(dt, tl, tr);
    if ((_physics.left - prevL).abs() > 1e-4 ||
        (_physics.right - prevR).abs() > 1e-4) {
      notifyListeners();
    }
  }

  void snapToZero() {
    if (_physics.left == 0 && _physics.right == 0) return;
    _physics.snapToZero();
    notifyListeners();
  }
}

/// 暖色背光模拟 VU 表（支持单声道 `channel: 0/1` 或双针立体声 `channel: null`）。
class WalkmanVuMeter extends StatelessWidget {
  const WalkmanVuMeter({
    super.key,
    required this.controller,
    required this.backlit,
    this.channel,
  });

  final WalkmanVuController controller;
  final bool backlit;

  /// `0` = 左声道 L，`1` = 右声道 R，`null` = 同盘双指针 L+R。
  final int? channel;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: CustomPaint(
        size: Size.infinite,
        painter: _VuMeterPainter(
          controller: controller,
          backlit: backlit,
          channel: channel,
        ),
      ),
    );
  }
}

class _VuMeterPainter extends CustomPainter {
  _VuMeterPainter({
    required this.controller,
    required this.backlit,
    required this.channel,
  }) : super(repaint: controller);

  final WalkmanVuController controller;
  final bool backlit;
  final int? channel;

  static const Color _ink = Color(0xFF262019);
  static const Color _red = Color(0xFFC8261B);
  static const double _startDeg = -138.0;
  static const double _sweepDeg = 96.0;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width < 12 || size.height < 12) return;
    final w = size.width;
    final h = size.height;
    final outerR = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(5),
    );
    canvas.drawRRect(outerR, Paint()..color = const Color(0xFF0A0A0A));

    const inset = 2.5;
    final faceRect = Rect.fromLTWH(inset, inset, w - inset * 2, h - inset * 2);
    final faceR = RRect.fromRectAndRadius(faceRect, const Radius.circular(3));

    // 暖米色表盘底纸
    canvas.drawRRect(
      faceR,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFFFF4D6), Color(0xFFF2E2B8), Color(0xFFE2CC97)],
        ).createShader(faceRect),
    );

    // 电机运转时底部暖琥珀背光
    if (backlit) {
      canvas.drawRRect(
        faceR,
        Paint()
          ..shader = RadialGradient(
            center: Alignment.bottomCenter,
            radius: 0.9,
            colors: const [Color(0x48FFB040), Colors.transparent],
          ).createShader(faceRect),
      );
    }

    final radius = math.min(h * 0.80, w * 0.48);
    final pivot = Offset(w / 2, h * 0.28 + radius);

    double angleAt(double d) => (_startDeg + _sweepDeg * d) * math.pi / 180.0;
    Offset point(double d, double r) {
      final a = angleAt(d);
      return Offset(pivot.dx + r * math.cos(a), pivot.dy + r * math.sin(a));
    }

    // 刻度弧线（-20..0 VU 为黑墨，0..+3 VU 为红区）
    final zero = VuNeedlePhysics.deflection(VuNeedlePhysics.dbToRms(0));
    final arcRect = Rect.fromCircle(center: pivot, radius: radius);
    canvas.drawArc(
      arcRect,
      _startDeg * math.pi / 180.0,
      _sweepDeg * zero * math.pi / 180.0,
      false,
      Paint()
        ..color = _ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
    canvas.drawArc(
      arcRect,
      (_startDeg + _sweepDeg * zero) * math.pi / 180.0,
      _sweepDeg * (1.0 - zero) * math.pi / 180.0,
      false,
      Paint()
        ..color = _red
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.2,
    );

    // dB 刻度线与数字
    final labelSize = (radius * 0.13).clamp(5.5, 9.5);
    const ticks = [-20.0, -10.0, -7.0, -5.0, -3.0, -1.0, 0.0, 1.0, 2.0, 3.0];
    for (final db in ticks) {
      final d = VuNeedlePhysics.deflection(VuNeedlePhysics.dbToRms(db));
      final isRed = db >= 0;
      final major = db % 5 == 0 || db == 3;
      canvas.drawLine(
        point(d, radius),
        point(d, radius * (major ? 1.11 : 1.065)),
        Paint()
          ..color = isRed ? _red : _ink
          ..strokeWidth = 1.2,
      );
      if (db == -20 || db == -10 || db == -5 || db == 0 || db == 3) {
        final text = db > 0 ? '+${db.toInt()}' : '${db.toInt()}';
        _paintCenteredText(
          canvas,
          text,
          point(d, radius * 1.24),
          TextStyle(
            fontSize: labelSize,
            fontWeight: FontWeight.w700,
            color: isRed ? _red : _ink,
          ),
        );
      }
    }

    // VU 徽标与 L / R 标记
    _paintCenteredText(
      canvas,
      'VU',
      Offset(w / 2, pivot.dy - radius * 0.56),
      TextStyle(
        fontFamily: 'serif',
        fontWeight: FontWeight.w900,
        fontSize: (radius * 0.21).clamp(7.0, 14.0),
        color: _ink,
      ),
    );
    final lrSize = (h * 0.11).clamp(6.0, 10.0);
    if (channel != 1) {
      _paintCenteredText(
        canvas,
        'L',
        Offset(inset + lrSize, h * 0.78),
        TextStyle(
          fontSize: lrSize,
          fontWeight: FontWeight.w800,
          color: _ink.withValues(alpha: 0.65),
        ),
      );
    }
    if (channel != 0) {
      _paintCenteredText(
        canvas,
        'R',
        Offset(w - inset - lrSize, h * 0.78),
        TextStyle(
          fontSize: lrSize,
          fontWeight: FontWeight.w800,
          color: _red.withValues(alpha: 0.75),
        ),
      );
    }

    // 表针与枢轴帽（裁切在表盘窗内）
    canvas.save();
    canvas.clipRRect(faceR);
    final needles = switch (channel) {
      0 => [(controller.left, _ink)],
      1 => [(controller.right, _ink)],
      _ => [(controller.left, _ink), (controller.right, const Color(0xFFB0281E))],
    };
    for (final (value, color) in needles) {
      final tip = point(value, radius * 1.1);
      canvas.drawLine(
        pivot + const Offset(1.8, 1.8),
        tip + const Offset(1.8, 1.8),
        Paint()
          ..color = Colors.black.withValues(alpha: 0.18)
          ..strokeWidth = 1.5
          ..strokeCap = StrokeCap.round,
      );
      canvas.drawLine(
        pivot,
        tip,
        Paint()
          ..color = color
          ..strokeWidth = 1.6
          ..strokeCap = StrokeCap.round,
      );
    }
    canvas.drawCircle(
      pivot,
      radius * 0.15,
      Paint()..color = const Color(0xFF1A1A1A),
    );
    canvas.restore();

    // 玻璃斜向反光
    canvas.drawRRect(
      faceR,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          stops: const [0.0, 0.45, 1.0],
          colors: [
            Colors.white.withValues(alpha: 0.28),
            Colors.transparent,
            Colors.transparent,
          ],
        ).createShader(faceRect),
    );
  }

  void _paintCenteredText(
    Canvas canvas,
    String text,
    Offset center,
    TextStyle style,
  ) {
    final tp = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(
      canvas,
      Offset(center.dx - tp.width / 2, center.dy - tp.height / 2),
    );
  }

  @override
  bool shouldRepaint(_VuMeterPainter old) =>
      old.backlit != backlit || old.channel != channel;
}

