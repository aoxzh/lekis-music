part of 'cd_disc_widget.dart';

/// 光学拾音凹槽托架（内阴影 + 右侧弧形取碟缺口 + 蓝紫镀膜激光头透镜）。
class _CdTrayPainter extends CustomPainter {
  const _CdTrayPainter({required this.palette});

  final CdPlayerPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final outerR = size.width * 0.495;
    final wellR = size.width * 0.472;

    // 1. 碟仓外沿轻柔倒角高光（下右受光反射、上左微暗凹陷）
    canvas.drawCircle(
      center,
      outerR,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            palette.chassisAoShadow.withValues(alpha: 0.42),
            Colors.transparent,
            palette.trayRimHighlight,
          ],
          stops: const [0.0, 0.48, 1.0],
        ).createShader(Rect.fromCircle(center: center, radius: outerR)),
    );

    // 2. 碟仓凹坑底面
    canvas.drawCircle(
      center,
      wellR,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.18, -0.18),
          radius: 1.05,
          colors: [
            palette.trayBase,
            Color.lerp(palette.trayBase, palette.trayInnerDark, 0.55)!,
            palette.trayInnerDark,
          ],
          stops: const [0.0, 0.74, 1.0],
        ).createShader(Rect.fromCircle(center: center, radius: wellR)),
    );

    // 3. 右上侧经典取碟指槽切角（Finger notch）
    final notchPath = Path()
      ..moveTo(center.dx + wellR * 0.54, center.dy - wellR * 0.84)
      ..lineTo(center.dx + wellR * 0.94, center.dy - wellR * 0.44)
      ..lineTo(center.dx + wellR * 0.94, center.dy - wellR * 0.28)
      ..arcToPoint(
        Offset(center.dx + wellR * 0.46, center.dy - wellR * 0.88),
        radius: Radius.circular(wellR * 0.96),
        clockwise: false,
      )
      ..close();
    canvas.drawPath(
      notchPath,
      Paint()..color = palette.trayInnerDark.withValues(alpha: 0.32),
    );

    // 4. 光学拾音头滑槽与蓝紫镀膜激光透镜（右下方，在无盘或换碟瞬间露出精密机械感）
    canvas.save();
    canvas.clipPath(
      Path()..addOval(Rect.fromCircle(center: center, radius: wellR * 0.96)),
    );
    final sledRect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: center + Offset(wellR * 0.34, wellR * 0.28),
        width: wellR * 0.48,
        height: wellR * 0.24,
      ),
      Radius.circular(wellR * 0.04),
    );
    canvas.drawRRect(
      sledRect,
      Paint()..color = Colors.black.withValues(alpha: 0.26),
    );
    final lensCenter = center + Offset(wellR * 0.27, wellR * 0.28);
    final lensR = wellR * 0.065;
    canvas.drawCircle(
      lensCenter,
      lensR,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-0.3, -0.3),
          colors: [
            Color(0xFFAFC4D9),
            Color(0xFF473A68),
            Color(0xFF151018),
            Color(0xFF524A50),
          ],
          stops: [0.0, 0.35, 0.78, 1.0],
        ).createShader(Rect.fromCircle(center: lensCenter, radius: lensR)),
    );
    canvas.restore();

    // 5. 碟仓内壁深度内阴影（左上方向光源投在槽壁左上角）
    canvas.drawCircle(
      center,
      wellR - 0.5,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = size.width * 0.014
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.black.withValues(alpha: 0.30),
            Colors.transparent,
            Colors.white.withValues(alpha: 0.22),
          ],
          stops: const [0.0, 0.52, 1.0],
        ).createShader(Rect.fromCircle(center: center, radius: wellR)),
    );
  }

  @override
  bool shouldRepaint(_CdTrayPainter old) => old.palette != palette;
}

/// 静止 CD 基底：多层接触/漂浮投影 + 聚碳酸酯银边双描边 + 极细径向数据轨道微纹 + 金属全息底色。
class _CdDiscBasePainter extends CustomPainter {
  const _CdDiscBasePainter({required this.lift});

  final double lift;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.width / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);

    // 1. 双层方向阴影（复刻 .disc 的 0.18/0.6/0.5 + 1.15/1.55/1.6 阴影比例）
    canvas.drawCircle(
      center +
          Offset(
            radius * (0.028 + lift * 0.05),
            radius * (0.042 + lift * 0.065),
          ),
      radius * 0.995,
      Paint()
        ..color = const Color(0xFF110C08).withValues(alpha: 0.42 - lift * 0.10)
        ..maskFilter = MaskFilter.blur(
          BlurStyle.normal,
          radius * (0.052 + lift * 0.05),
        ),
    );
    canvas.drawCircle(
      center + Offset(radius * 0.008, radius * 0.016),
      radius * 1.002,
      Paint()
        ..color = const Color(0xFF100D09).withValues(alpha: 0.68 - lift * 0.20)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, radius * 0.016),
    );

    // 2. 光盘聚碳酸酯金属反光底盘（在外沿 3% 露出的银彩金属环）
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = const SweepGradient(
          transform: GradientRotation(math.pi / 6),
          colors: [
            Color(0xFF938E87),
            Color(0xFFFBFBF6),
            Color(0xFF9FC8D4),
            Color(0xFFE6CCC3),
            Color(0xFFD1C6A3),
            Color(0xFFA19F96),
            Color(0xFFE7F0F5),
            Color(0xFFF2EFFE),
            Color(0xFFE6AF9B),
            Color(0xFFFFFFC4),
            Color(0xFFA9A8A3),
            Color(0xFFAABDC6),
            Color(0xFFF7FFF9),
            Color(0xFFF3EEE9),
            Color(0xFF938E87),
          ],
        ).createShader(rect),
    );

    // 3. 外沿极细双边倒角（亮白外环 #F6F3EA + 暗灰外沿 #6C6A62）
    canvas.drawCircle(
      center,
      radius - 0.6,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = const Color(0xFF6C6A62).withValues(alpha: 0.82),
    );
    canvas.drawCircle(
      center,
      radius - 1.5,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1
        ..color = const Color(0xFFF6F3EA).withValues(alpha: 0.90),
    );
  }

  @override
  bool shouldRepaint(_CdDiscBasePainter old) => old.lift != lift;
}

/// 静止 CD 顶层光学层：
/// * 双对称蝴蝶形彩虹衍射高光（严格对齐 zhuang.bi `.spectrum` 色阶与角度）
/// * 极细数据轨道同心光纹
/// * 中心透明聚碳酸酯夹持环（`.clear-ring`）与边缘折射高光
class _CdOpticalOverlayPainter extends CustomPainter {
  const _CdOpticalOverlayPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.width / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);

    // 1. 极微弱同心数据轨道光丝（外缘至内夹持环）
    final trackPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.55
      ..color = Colors.white.withValues(alpha: 0.045);
    final step = math.max(2.2, radius * 0.022);
    for (var r = radius * 0.39; r < radius * 0.965; r += step) {
      canvas.drawCircle(center, r, trackPaint);
    }

    // 2. 双对称蝴蝶形彩虹衍射高光（.spectrum，径向裁切在外圈透明夹持环之外并向内柔和过渡）
    canvas.saveLayer(rect, Paint());
    canvas.drawCircle(
      center,
      radius * 0.988,
      Paint()
        ..shader = const SweepGradient(
          transform: GradientRotation(10 * math.pi / 180 - math.pi / 2),
          colors: [
            Color(0x00000000),
            Color(0x28FFFFFE),
            Color(0x78C7E7FF),
            Color(0x5CC7F5E9),
            Color(0x3EFAEBA9),
            Color(0x52FFB9BC),
            Color(0x00000000),
            Color(0x00000000),
            Color(0x2A292324),
            Color(0x00000000),
            Color(0x28FFFFFE),
            Color(0x78C7E7FF),
            Color(0x5CC7F5E9),
            Color(0x3EFAEBA9),
            Color(0x52FFB9BC),
            Color(0x00000000),
            Color(0x00000000),
            Color(0x22292324),
            Color(0x00000000),
          ],
          stops: [
            0.02,
            0.09,
            0.12,
            0.135,
            0.15,
            0.165,
            0.21,
            0.32,
            0.40,
            0.50,
            0.59,
            0.62,
            0.635,
            0.65,
            0.665,
            0.71,
            0.84,
            0.91,
            1.0,
          ],
        ).createShader(rect),
    );
    // 用 dstIn 径向遮罩模拟 mask: radial-gradient(#0002 13%, #0004 40%, #0009 64%, #000 66%)
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..blendMode = BlendMode.dstIn
        ..shader = const RadialGradient(
          colors: [
            Color(0x18000000),
            Color(0x50000000),
            Color(0xB8000000),
            Color(0xFF000000),
          ],
          stops: [0.16, 0.42, 0.64, 0.68],
        ).createShader(rect),
    );
    canvas.restore();

    // 3. 外圈聚碳酸酯折射内亮边（inset 0 0 .22cqw .14cqw #fdfdff 等三层效果）
    canvas.drawCircle(
      center,
      radius * 0.986,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.2, radius * 0.012)
        ..color = const Color(0xD8FDFDFF),
    );
    canvas.drawCircle(
      center,
      radius * 0.968,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.0, radius * 0.010)
        ..color = const Color(0x48292618),
    );
    canvas.drawCircle(
      center,
      radius * 0.954,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.8, radius * 0.007)
        ..color = const Color(0xC8FFFFFF),
    );

    // 4. 中央聚碳酸酯透明夹持环（.clear-ring，外径约 25.4% 碟径）
    final clearR = radius * 0.258;
    final clearRect = Rect.fromCircle(center: center, radius: clearR);
    // 半透明银灰光泽底环
    canvas.drawCircle(
      center,
      clearR,
      Paint()
        ..shader = RadialGradient(
          colors: [
            const Color(0xFF1A1816).withValues(alpha: 0.72),
            const Color(0xFFD5D1C8).withValues(alpha: 0.84),
            const Color(0xFFF3F1EB).withValues(alpha: 0.90),
            const Color(0xFFA7A299).withValues(alpha: 0.72),
            const Color(0xFF282420).withValues(alpha: 0.68),
          ],
          stops: const [0.0, 0.56, 0.76, 0.90, 1.0],
        ).createShader(clearRect),
    );
    // 夹持环上的锥形金属折射高光
    canvas.drawCircle(
      center,
      clearR,
      Paint()
        ..shader = SweepGradient(
          transform: const GradientRotation(-math.pi * 0.35),
          colors: [
            Colors.white.withValues(alpha: 0.42),
            Colors.transparent,
            Colors.black.withValues(alpha: 0.18),
            Colors.white.withValues(alpha: 0.35),
            Colors.transparent,
            Colors.black.withValues(alpha: 0.18),
            Colors.white.withValues(alpha: 0.42),
          ],
        ).createShader(clearRect),
    );
    // 夹持环阶梯暗线（Stacking Ring）
    canvas.drawCircle(
      center,
      clearR * 0.98,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = const Color(0xFF25211D).withValues(alpha: 0.72),
    );
    canvas.drawCircle(
      center,
      clearR * 0.80,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9
        ..color = Colors.white.withValues(alpha: 0.55),
    );
    canvas.drawCircle(
      center,
      clearR * 0.64,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = const Color(0xFF302C27).withValues(alpha: 0.62),
    );
  }

  @override
  bool shouldRepaint(covariant _CdOpticalOverlayPainter oldDelegate) => false;
}

/// 经典便携 CD 机三爪机械卡扣中轴（.hub）：143° 哑光机壳色 + 中心微凹点 + 3 枚 120° 博朗橙卡爪。
class _CdSpindleHubPainter extends CustomPainter {
  const _CdSpindleHubPainter({
    required this.palette,
    required this.crispLatches,
  });

  final CdPlayerPalette palette;
  final bool crispLatches;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final r = size.width / 2;
    final rect = Rect.fromCircle(center: center, radius: r);

    // 1. 中轴向右下投射的紧实阴影
    canvas.drawCircle(
      center + Offset(r * 0.08, r * 0.12),
      r * 1.02,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.42)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.14),
    );

    // 2. 哑光中轴本体（143° 左上受光渐变）
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..shader = LinearGradient(
          begin: const Alignment(-0.75, -0.65),
          end: const Alignment(0.75, 0.65),
          colors: [
            palette.chassisTop,
            palette.chassisBottom,
          ],
        ).createShader(rect),
    );

    // 中轴外缘倒角亮边与暗边
    canvas.drawCircle(
      center,
      r - 0.6,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            palette.chassisRimHighlight,
            palette.chassisAoShadow,
          ],
        ).createShader(rect),
    );

    // 中心定位小凹点
    canvas.drawCircle(
      center,
      r * 0.11,
      Paint()..color = palette.inkMuted.withValues(alpha: 0.65),
    );

    // 3. 三枚 120° 分布的机械锁扣与博朗橙卡爪（90°、210°、330°）
    final latchAlpha = crispLatches ? 1.0 : 0.72;
    for (final deg in const [0.0, 120.0, 240.0]) {
      final rad = deg * math.pi / 180.0;
      canvas.save();
      canvas.translate(center.dx, center.dy);
      canvas.rotate(rad);

      // 内侧暗色弹簧槽口
      final slotRect = RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(r * 0.36, 0),
          width: r * 0.19,
          height: r * 0.14,
        ),
        Radius.circular(r * 0.04),
      );
      canvas.drawRRect(
        slotRect,
        Paint()..color = const Color(0xFF1F1C18).withValues(alpha: latchAlpha),
      );

      // 外侧博朗橙弹性卡爪
      final pawlRect = RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(r * 0.72, 0),
          width: r * 0.25,
          height: r * 0.21,
        ),
        Radius.circular(r * 0.05),
      );
      canvas.drawRRect(
        pawlRect,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              palette.accentOrange.withValues(alpha: latchAlpha),
              palette.accentOrangeDeep.withValues(alpha: latchAlpha),
            ],
          ).createShader(pawlRect.outerRect),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_CdSpindleHubPainter old) =>
      old.palette != palette || old.crispLatches != crispLatches;
}

/// 闭合/运动/掀开共用同一块茶色半透明亚克力上盖绘制器。
///
/// 左侧圆角与机身主壳体严格对齐，右侧平直紧贴分模缝；随开合角度平滑移动镜面斜光，
/// 并在底沿（掀开时位于最上方可视棱边）呈现清晰的 3D 亚克力板材切面高光与指扣凹口。
class _AcrylicLidPainter extends CustomPainter {
  const _AcrylicLidPainter({
    required this.palette,
    required this.openFraction,
    required this.cornerRadius,
  });

  final CdPlayerPalette palette;
  final double openFraction;
  final double cornerRadius;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final seamR = const Radius.circular(1.5);
    final outerR = Radius.circular(cornerRadius);
    final rrect = RRect.fromRectAndCorners(
      rect,
      topLeft: outerR,
      bottomLeft: outerR,
      topRight: seamR,
      bottomRight: seamR,
    );

    // 1. 茶色半透明亚克力本体（掀开大斜角时因入射角增大而呈现更深沉的茶色折射）
    final lidColor = Color.lerp(
      palette.lidTint,
      palette.lidOpenGlaze,
      openFraction * 0.72,
    )!;
    canvas.drawRRect(rrect, Paint()..color = lidColor);

    // 2. 随角度移动的镜面窗光条（开合过程产生真实玻璃扫光）
    canvas.save();
    canvas.clipRRect(rrect);
    final shift = (openFraction - 0.5) * 0.22;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment(-0.85 + shift, -1.0),
          end: Alignment(0.95 + shift, 1.0),
          colors: [
            Colors.white.withValues(alpha: 0.20),
            Colors.white.withValues(alpha: 0.05),
            Colors.transparent,
            Colors.white.withValues(alpha: 0.16),
            Colors.white.withValues(alpha: 0.02),
            Colors.transparent,
            Colors.black.withValues(alpha: 0.12),
          ],
          stops: const [0.0, 0.15, 0.24, 0.37, 0.46, 0.70, 1.0],
        ).createShader(rect),
    );

    // 3. 底沿（前缘）亚克力板材切面厚度带：掀开后在顶沿呈现温润透光厚玻璃边
    final edgeBandH = (size.height * (0.016 + openFraction * 0.055)).clamp(
      3.0,
      26.0,
    );
    final frontEdgeRect = Rect.fromLTWH(
      0,
      size.height - edgeBandH,
      size.width,
      edgeBandH,
    );
    canvas.drawRect(
      frontEdgeRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.transparent,
            Colors.white.withValues(alpha: 0.14 + openFraction * 0.14),
            Colors.white.withValues(alpha: 0.36 + openFraction * 0.18),
          ],
          stops: const [0.0, 0.55, 1.0],
        ).createShader(frontEdgeRect),
    );
    canvas.restore();

    // 4. 亚克力板材立体高光描边（贴合左圆角 + 右平直分模缝）
    canvas.drawRRect(
      rrect.deflate(0.75),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: 0.50),
            Colors.white.withValues(alpha: 0.14),
            Colors.black.withValues(alpha: 0.20),
            Colors.white.withValues(alpha: 0.58),
          ],
          stops: const [0.0, 0.26, 0.84, 1.0],
        ).createShader(rect),
    );

    // 5. 前沿居中指扣凹槽（闭合时引导掀盖，掀开时成为顶沿精致折边指示）
    final gripW = (size.width * 0.15).clamp(24.0, 64.0);
    final gripH = (size.height * 0.011).clamp(2.2, 4.5);
    final gripRect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(size.width * 0.5, size.height - gripH * 2.1),
        width: gripW,
        height: gripH,
      ),
      Radius.circular(gripH * 0.5),
    );
    canvas.drawRRect(
      gripRect,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.34 + openFraction * 0.24),
    );

    // 6. 闭合时轻蚀刻精密型号微标（与机身左下 M701 呼应，掀开后自然淡隐）
    final logoAlpha = (1.0 - openFraction * 2.4).clamp(0.0, 1.0);
    if (logoAlpha > 0.02) {
      final fontSize = (size.width * 0.036).clamp(9.0, 14.0);
      final span = TextSpan(
        style: TextStyle(
          fontSize: fontSize,
          fontWeight: FontWeight.w600,
          letterSpacing: fontSize * 0.28,
          height: 1.0,
        ),
        children: [
          TextSpan(
            text: 'LEKIS ',
            style: TextStyle(
              color: const Color(0xFFFFFDF1).withValues(alpha: 0.72 * logoAlpha),
            ),
          ),
          TextSpan(
            text: '·',
            style: TextStyle(
              color: palette.accentOrange.withValues(alpha: 0.92 * logoAlpha),
            ),
          ),
          TextSpan(
            text: ' CD',
            style: TextStyle(
              color: const Color(0xFFFFFDF1).withValues(alpha: 0.72 * logoAlpha),
            ),
          ),
        ],
      );
      final tp = TextPainter(
        text: span,
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(
        canvas,
        Offset(
          (size.width - tp.width) / 2,
          size.height * 0.915 - tp.height / 2,
        ),
      );
    }
  }

  @override
  bool shouldRepaint(_AcrylicLidPainter old) =>
      old.palette != palette ||
      old.openFraction != openFraction ||
      old.cornerRadius != cornerRadius;
}
