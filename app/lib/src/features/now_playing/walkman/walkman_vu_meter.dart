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

/// 暖钨丝背光专业模拟 VU 表（支持单声道 `channel: 0/1` 或双针立体声 `channel: null`）。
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

  static const Color _ink = Color(0xFF211B14);
  static const Color _red = Color(0xFFC4281E);
  static const double _startDeg = -136.0;
  static const double _sweepDeg = 92.0;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width < 12 || size.height < 12) return;
    final w = size.width;
    final h = size.height;
    final outerR = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(5),
    );

    // 仪表窗暗黑金属内框
    canvas.drawRRect(outerR, Paint()..color = const Color(0xFF07080A));

    const inset = 2.0;
    final faceRect = Rect.fromLTWH(inset, inset, w - inset * 2, h - inset * 2);
    final faceR = RRect.fromRectAndRadius(faceRect, const Radius.circular(3.5));

    // 暖钨丝复古表盘底纸（通电播放时更透亮温暖，停带时略暗呈羊皮纸质感）
    final dialColors = backlit
        ? const [Color(0xFFFAF0D4), Color(0xFFF0DFAF), Color(0xFFDFC487)]
        : const [Color(0xFFDCD3BE), Color(0xFFCEC3AA), Color(0xFFBBA98B)];
    canvas.drawRRect(
      faceR,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: dialColors,
        ).createShader(faceRect),
    );

    // 播放时底部暖琥珀钨丝灯源漫射
    if (backlit) {
      canvas.drawRRect(
        faceR,
        Paint()
          ..shader = const RadialGradient(
            center: Alignment(0.0, 0.95),
            radius: 0.95,
            colors: [Color(0x58FFB347), Color(0x18FFAE38), Colors.transparent],
            stops: [0.0, 0.55, 1.0],
          ).createShader(faceRect),
      );
    }

    canvas.save();
    canvas.clipRRect(faceR);

    final radius = math.min(h * 0.72, w * 0.46);
    final pivot = Offset(w / 2, h * 0.35 + radius);

    double angleAt(double d) => (_startDeg + _sweepDeg * d) * math.pi / 180.0;
    Offset point(double d, double r) {
      final a = angleAt(d);
      return Offset(pivot.dx + r * math.cos(a), pivot.dy + r * math.sin(a));
    }

    // 主刻度弧线（-20..0 VU 黑墨，0..+3 VU 红区加粗）
    final zero = VuNeedlePhysics.deflection(VuNeedlePhysics.dbToRms(0));
    final arcRect = Rect.fromCircle(center: pivot, radius: radius);
    canvas.drawArc(
      arcRect,
      _startDeg * math.pi / 180.0,
      _sweepDeg * zero * math.pi / 180.0,
      false,
      Paint()
        ..color = _ink.withValues(alpha: 0.85)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.15,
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

    // 细内弧线（经典录音室指针表特征）
    final innerArcRect = Rect.fromCircle(center: pivot, radius: radius * 0.93);
    canvas.drawArc(
      innerArcRect,
      _startDeg * math.pi / 180.0,
      _sweepDeg * math.pi / 180.0,
      false,
      Paint()
        ..color = _ink.withValues(alpha: 0.22)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.7,
    );

    // dB 刻度线与丝印读数
    final labelSize = (radius * 0.13).clamp(5.5, 9.5);
    const ticks = [-20.0, -10.0, -7.0, -5.0, -3.0, -1.0, 0.0, 1.0, 2.0, 3.0];
    for (final db in ticks) {
      final d = VuNeedlePhysics.deflection(VuNeedlePhysics.dbToRms(db));
      final isRed = db >= 0;
      final major = db == -20 || db == -10 || db == -5 || db == 0 || db == 3;
      canvas.drawLine(
        point(d, radius * 0.96),
        point(d, radius * (major ? 1.12 : 1.065)),
        Paint()
          ..color = isRed ? _red : _ink
          ..strokeWidth = major ? 1.25 : 0.9,
      );
      if (major) {
        final text = db > 0 ? '+${db.toInt()}' : '${db.toInt()}';
        _paintCenteredText(
          canvas,
          text,
          point(d, radius * 1.25),
          TextStyle(
            fontFamily: 'monospace',
            fontSize: labelSize,
            fontWeight: FontWeight.w700,
            color: isRed ? _red : _ink,
          ),
        );
      }
    }

    // VU 徽标与声道标记
    _paintCenteredText(
      canvas,
      'VU',
      Offset(w / 2, pivot.dy - radius * 0.56),
      TextStyle(
        fontFamily: 'serif',
        fontWeight: FontWeight.w900,
        fontSize: (radius * 0.20).clamp(7.0, 13.0),
        letterSpacing: 1.0,
        color: _ink.withValues(alpha: 0.88),
      ),
    );
    final lrSize = (h * 0.12).clamp(6.5, 10.0);
    if (channel == 0) {
      _paintCenteredText(
        canvas,
        'CH-L',
        Offset(inset + lrSize * 1.8, h * 0.80),
        TextStyle(
          fontFamily: 'monospace',
          fontSize: lrSize * 0.85,
          fontWeight: FontWeight.w800,
          color: _ink.withValues(alpha: 0.58),
        ),
      );
    } else if (channel == 1) {
      _paintCenteredText(
        canvas,
        'CH-R',
        Offset(w - inset - lrSize * 1.8, h * 0.80),
        TextStyle(
          fontFamily: 'monospace',
          fontSize: lrSize * 0.85,
          fontWeight: FontWeight.w800,
          color: _red.withValues(alpha: 0.72),
        ),
      );
    } else {
      _paintCenteredText(
        canvas,
        'L',
        Offset(inset + lrSize, h * 0.80),
        TextStyle(
          fontFamily: 'monospace',
          fontSize: lrSize,
          fontWeight: FontWeight.w800,
          color: _ink.withValues(alpha: 0.65),
        ),
      );
      _paintCenteredText(
        canvas,
        'R',
        Offset(w - inset - lrSize, h * 0.80),
        TextStyle(
          fontFamily: 'monospace',
          fontSize: lrSize,
          fontWeight: FontWeight.w800,
          color: _red.withValues(alpha: 0.78),
        ),
      );
    }

    // 渐细表针 + 表盘投影 + 金属枢轴帽
    final needles = switch (channel) {
      0 => [(controller.left, _ink)],
      1 => [(controller.right, _ink)],
      _ => [
        (controller.left, _ink),
        (controller.right, const Color(0xFFB52B20)),
      ],
    };
    for (final (value, color) in needles) {
      final a = angleAt(value);
      final tip = point(value, radius * 1.12);
      final perp = Offset(-math.sin(a), math.cos(a));
      Path taperedNeedle(Offset shift) => Path()
        ..moveTo(
          pivot.dx + shift.dx + perp.dx * 1.25,
          pivot.dy + shift.dy + perp.dy * 1.25,
        )
        ..lineTo(
          tip.dx + shift.dx + perp.dx * 0.35,
          tip.dy + shift.dy + perp.dy * 0.35,
        )
        ..lineTo(
          tip.dx + shift.dx - perp.dx * 0.35,
          tip.dy + shift.dy - perp.dy * 0.35,
        )
        ..lineTo(
          pivot.dx + shift.dx - perp.dx * 1.25,
          pivot.dy + shift.dy - perp.dy * 1.25,
        )
        ..close();

      canvas.drawPath(
        taperedNeedle(const Offset(1.8, 2.0)),
        Paint()..color = Colors.black.withValues(alpha: 0.22),
      );
      canvas.drawPath(taperedNeedle(Offset.zero), Paint()..color = color);
    }

    // 底部黑色金属枢轴罩
    final capR = radius * 0.16;
    canvas.drawCircle(
      pivot,
      capR,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-0.3, -0.4),
          colors: [Color(0xFF424650), Color(0xFF141518)],
        ).createShader(Rect.fromCircle(center: pivot, radius: capR)),
    );

    // 顶部表框真实遮光内阴影（消除平面贴纸感）
    final hoodH = math.min(9.0, h * 0.16);
    canvas.drawRect(
      Rect.fromLTWH(faceRect.left, faceRect.top, faceRect.width, hoodH),
      Paint()
        ..shader =
            LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.black.withValues(alpha: 0.42),
                Colors.transparent,
              ],
            ).createShader(
              Rect.fromLTWH(faceRect.left, faceRect.top, faceRect.width, hoodH),
            ),
    );

    // 表镜微弱斜向玻璃反光
    canvas.drawRect(
      faceRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          stops: const [0.0, 0.32, 0.5, 1.0],
          colors: [
            Colors.white.withValues(alpha: 0.20),
            Colors.white.withValues(alpha: 0.04),
            Colors.transparent,
            Colors.black.withValues(alpha: 0.12),
          ],
        ).createShader(faceRect),
    );
    canvas.restore();

    // 金属窗框微高光
    canvas.drawRRect(
      outerR.deflate(0.45),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8
        ..color = Colors.white.withValues(alpha: 0.10),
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
