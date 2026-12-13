part of 'now_playing_turntable.dart';

/// 33⅓ 电源状态灯 + 右侧唱臂停放卡扣（Arm Rest）。
class _TurntablePlinthPainter extends CustomPainter {
  const _TurntablePlinthPainter({
    required this.platterCenter,
    required this.platterRadius,
    required this.isPlaying,
    required this.accent,
  });

  final Offset platterCenter;
  final double platterRadius;
  final bool isPlaying;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final cornerR = w * 0.072;
    final deckRect = Offset.zero & size;
    final deckRRect = RRect.fromRectAndRadius(deckRect, Radius.circular(cornerR));

    // 1. 机身多层方向落地阴影（左上顶光 -> 右下投射）
    canvas.drawRRect(
      deckRRect.shift(Offset(w * 0.025, h * 0.042)),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.46)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * 0.065),
    );
    canvas.drawRRect(
      deckRRect.shift(Offset(w * 0.008, h * 0.015)),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.62)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * 0.018),
    );

    // 2. 哑光阳极氧化金属机身基底（左上受光微暖灰 -> 右下深邃石墨黑）
    canvas.drawRRect(
      deckRRect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFF2B2D36),
            Color(0xFF1B1C23),
            Color(0xFF121318),
          ],
          stops: [0.0, 0.48, 1.0],
        ).createShader(deckRect),
    );

    // 3. 机身表面极细腻水平金属拉丝微纹（仅在机身圆角内绘制）
    canvas.save();
    canvas.clipRRect(deckRRect);
    final brushPaint = Paint()
      ..strokeWidth = 0.75
      ..color = Colors.white.withValues(alpha: 0.018);
    final brushStep = math.max(3.0, h / 96.0);
    for (var y = 0.0; y < h; y += brushStep) {
      canvas.drawLine(Offset(0, y), Offset(w, y), brushPaint);
    }

    // 底部微暗倒角厚度边
    canvas.drawRect(
      Rect.fromLTWH(0, h * 0.94, w, h * 0.06),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.transparent,
            Colors.black.withValues(alpha: 0.45),
          ],
        ).createShader(Rect.fromLTWH(0, h * 0.94, w, h * 0.06)),
    );
    canvas.restore();

    // 4. 机身外缘锐利金属倒角高光（左上亮、右下暗）
    canvas.drawRRect(
      deckRRect.deflate(0.75),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.35
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: 0.28),
            Colors.white.withValues(alpha: 0.05),
            Colors.black.withValues(alpha: 0.55),
          ],
          stops: const [0.0, 0.46, 1.0],
        ).createShader(deckRect),
    );

    // 5. 凹陷转盘井（Platter Well，制造转盘嵌入机身的立体间隙）
    final wellR = platterRadius * 1.028;
    canvas.drawCircle(
      platterCenter,
      wellR,
      Paint()..color = const Color(0xFF0A0A0D),
    );
    canvas.drawCircle(
      platterCenter,
      wellR,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.black.withValues(alpha: 0.72),
            Colors.transparent,
            Colors.white.withValues(alpha: 0.16),
          ],
        ).createShader(Rect.fromCircle(center: platterCenter, radius: wellR)),
    );

    // 6. 左下角嵌入式光学频闪视窗（非按钮造型，仅在播放时向转盘边缘投射暖橙频闪光）
    final lampPos = Offset(w * 0.088, h * 0.892);
    final slitW = math.max(9.0, w * 0.036);
    final slitH = math.max(3.6, w * 0.013);
    canvas.save();
    canvas.translate(lampPos.dx, lampPos.dy);
    canvas.rotate(-math.pi / 4);
    final housingRect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset.zero, width: slitW, height: slitH),
      Radius.circular(slitH * 0.5),
    );
    canvas.drawRRect(
      housingRect.inflate(1.2),
      Paint()..color = const Color(0xFF0A0B0F),
    );
    canvas.drawRRect(
      housingRect.inflate(1.2),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.85
        ..color = Colors.white.withValues(alpha: 0.14),
    );
    if (isPlaying) {
      // 播放时点亮柔和暖橙频闪光晕（面向转盘外缘）
      canvas.drawCircle(
        Offset(0, -slitH * 0.6),
        slitW * 1.35,
        Paint()
          ..shader = RadialGradient(
            colors: [
              const Color(0xFFFF6A45).withValues(alpha: 0.42),
              const Color(0xFFFF4D24).withValues(alpha: 0.12),
              Colors.transparent,
            ],
            stops: const [0.0, 0.45, 1.0],
          ).createShader(
            Rect.fromCircle(center: Offset(0, -slitH * 0.6), radius: slitW * 1.35),
          ),
      );
      canvas.drawRRect(
        housingRect,
        Paint()..color = const Color(0xFFFF885C),
      );
      canvas.drawRRect(
        housingRect.deflate(slitH * 0.25),
        Paint()..color = const Color(0xFFFFE4D6),
      );
    } else {
      canvas.drawRRect(
        housingRect,
        Paint()..color = const Color(0xFF2B1B18),
      );
    }
    canvas.restore();

    // 7. 左上角齐平式状态微光指示点（去除凸起方键误导，仅保留极简运行指示灯）
    final ledCenter = Offset(w * 0.072, h * 0.072);
    final ledR = math.max(2.0, w * 0.0075);
    canvas.drawCircle(
      ledCenter,
      ledR * 1.55,
      Paint()..color = const Color(0xFF0A0B0F),
    );
    if (isPlaying) {
      canvas.drawCircle(
        ledCenter,
        ledR * 3.2,
        Paint()
          ..shader = RadialGradient(
            colors: [
              accent.withValues(alpha: 0.42),
              Colors.transparent,
            ],
          ).createShader(Rect.fromCircle(center: ledCenter, radius: ledR * 3.2)),
      );
    }
    canvas.drawCircle(
      ledCenter,
      ledR,
      Paint()
        ..color = isPlaying
            ? accent.withValues(alpha: 0.95)
            : Colors.white.withValues(alpha: 0.16),
    );

    // 8. 右侧唱臂停放卡扣（Arm Rest Clip，与暂停停放角 restTonearmAngleRad 的臂管精准对齐）
    final restPos = Offset(w * 0.938, h * 0.462);
    final restR = math.max(4.0, w * 0.016);
    canvas.drawCircle(
      restPos + const Offset(1.0, 2.0),
      restR * 1.15,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.55)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2),
    );
    canvas.drawCircle(
      restPos,
      restR,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF545866), Color(0xFF1E2028)],
        ).createShader(Rect.fromCircle(center: restPos, radius: restR)),
    );
    // U 型卡扣凹槽
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: restPos - Offset(restR * 0.25, 0),
          width: restR * 1.35,
          height: restR * 0.72,
        ),
        Radius.circular(restR * 0.25),
      ),
      Paint()..color = const Color(0xFF0E0F14),
    );
  }

  @override
  bool shouldRepaint(_TurntablePlinthPainter old) =>
      old.isPlaying != isPlaying ||
      old.accent != accent ||
      old.platterCenter != platterCenter ||
      old.platterRadius != platterRadius;
}

/// 机加工银铝斜边转盘（静止受光底环，让深黑胶唱片边缘产生极强的金属反衬）。
class _TurntablePlatterBevelPainter extends CustomPainter {
  const _TurntablePlatterBevelPainter({required this.isPlaying});

  final bool isPlaying;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.width / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);

    // 1. 银铝转盘斜坡底座（高质感冷银渐变，左上亮、右下沉稳枪灰）
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFFA7ABB6),
            Color(0xFF6B6F7B),
            Color(0xFF333640),
            Color(0xFF4A4D58),
          ],
          stops: [0.0, 0.34, 0.76, 1.0],
        ).createShader(rect),
    );

    // 2. 金属车削锥形反射（赋予铝盘斜坡圆锥立体感）
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = SweepGradient(
          transform: const GradientRotation(-math.pi * 0.72),
          colors: [
            Colors.black.withValues(alpha: 0.30),
            Colors.white.withValues(alpha: 0.26),
            Colors.black.withValues(alpha: 0.34),
            Colors.white.withValues(alpha: 0.18),
            Colors.black.withValues(alpha: 0.30),
          ],
          stops: const [0.0, 0.22, 0.50, 0.74, 1.0],
        ).createShader(rect),
    );

    // 3. 频闪点槽暗底带（承托三排凸起亮银频闪圆点）
    canvas.drawCircle(
      center,
      radius * 0.962,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = radius * 0.056
        ..color = const Color(0xFF191B21).withValues(alpha: 0.82),
    );

    // 4. 外缘 1px 机加工锐利高光边
    canvas.drawCircle(
      center,
      radius - 0.6,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: 0.55),
            Colors.white.withValues(alpha: 0.10),
            Colors.black.withValues(alpha: 0.55),
          ],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_TurntablePlatterBevelPainter old) =>
      old.isPlaying != isPlaying;
}

/// Technics SL-1200 经典三排交错银色频闪刻度点（随转盘一同旋转）。
class _PlatterStrobeDotsPainter extends CustomPainter {
  const _PlatterStrobeDotsPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.width / 2;

    final bigDot = Paint()..color = const Color(0xFFDDE1EB).withValues(alpha: 0.78);
    final smallDot = Paint()..color = const Color(0xFFB4BAC8).withValues(alpha: 0.56);

    const count = 72;
    final rMid = radius * 0.962;
    final rOuter = radius * 0.980;
    final rInner = radius * 0.944;
    final bigR = math.max(0.85, radius * 0.0072);
    final smallR = math.max(0.55, radius * 0.0046);

    for (var i = 0; i < count; i++) {
      final theta = (i / count) * math.pi * 2;
      final cosT = math.cos(theta);
      final sinT = math.sin(theta);
      // 中排大频闪点
      canvas.drawCircle(
        Offset(center.dx + cosT * rMid, center.dy + sinT * rMid),
        bigR,
        bigDot,
      );
      // 外排与内排半相位交错小频闪点
      final halfTheta = ((i + 0.5) / count) * math.pi * 2;
      final cosH = math.cos(halfTheta);
      final sinH = math.sin(halfTheta);
      canvas.drawCircle(
        Offset(center.dx + cosH * rOuter, center.dy + sinH * rOuter),
        smallR,
        smallDot,
      );
      canvas.drawCircle(
        Offset(center.dx + cosH * rInner, center.dy + sinH * rInner),
        smallR,
        smallDot,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _PlatterStrobeDotsPainter oldDelegate) => false;
}

/// 静止层：左下角频闪灯映照在旋转铝盘外缘的暖橙色反光弧。
class _PlatterStrobeGlowPainter extends CustomPainter {
  const _PlatterStrobeGlowPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.width / 2;
    final glowOrigin = Offset(center.dx - radius * 0.78, center.dy + radius * 0.72);
    canvas.drawCircle(
      center,
      radius * 0.962,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = radius * 0.065
        ..blendMode = BlendMode.screen
        ..shader = RadialGradient(
          colors: [
            const Color(0xFFFF6E42).withValues(alpha: 0.78),
            const Color(0xFFFF4D22).withValues(alpha: 0.24),
            Colors.transparent,
          ],
          stops: const [0.0, 0.45, 1.0],
        ).createShader(
          Rect.fromCircle(center: glowOrigin, radius: radius * 0.48),
        ),
    );
  }

  @override
  bool shouldRepaint(covariant _PlatterStrobeGlowPainter oldDelegate) => false;
}

