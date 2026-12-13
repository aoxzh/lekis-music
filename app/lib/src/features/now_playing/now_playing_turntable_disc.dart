part of 'now_playing_turntable.dart';

/// 高拟真黑胶本体 + `BlendMode.colorDodge` 双色温棚拍各向异性蝴蝶高光（静态离屏缓存）：
/// 借鉴 `Gitguy268/realistic-vinyl-player` 与 `rauchg/vinyl` 物理光学模型：
/// 1. 底层为深邃漆黑 PVC（`#070709`）+ 动态起伏密纹脊线 + 3 条漆黑静音曲间带 + 光滑 dead-wax；
/// 2. 上层用 `BlendMode.colorDodge` 叠暖钨丝白 + 冷银蓝双对角高光扇叶，只提亮有调制密纹的区域，
///    静音分轨带保持深黑对比，产生真实的液态银丝光泽！
class _VinylDiscPhotorealPainter extends CustomPainter {
  const _VinylDiscPhotorealPainter({required this.accent});

  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.width / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);

    // 1. 黑胶碟片对银铝转盘的紧实接触阴影
    canvas.drawCircle(
      center + Offset(radius * 0.008, radius * 0.015),
      radius * 1.006,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.78)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, radius * 0.022),
    );

    // 2. 在独立离屏图层中合成黑胶 PVC + 密纹 + colorDodge 高光（避免影响底层转盘）
    canvas.saveLayer(rect.inflate(2), Paint());
    canvas.clipPath(Path()..addOval(rect));

    // 2a. 深邃漆黑聚氯乙烯 PVC 基底
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = const RadialGradient(
          colors: [
            Color(0xFF060608), // 中心标签下方
            Color(0xFF0D0E12), // Run-out dead wax 光滑区
            Color(0xFF09090C), // 内圈音轨起始
            Color(0xFF13141A), // 中段音轨
            Color(0xFF0B0C10), // 外圈音轨
            Color(0xFF1B1C24), // Lead-in 外沿微隆倒角
            Color(0xFF070709), // 最外侧黑边
          ],
          stops: [0.0, 0.42, 0.48, 0.70, 0.92, 0.976, 1.0],
        ).createShader(rect),
    );

    // 2b. 高动态密纹与 3 条真实曲间静音黑带（Silent Track Bands）
    //     静音带保持深黑（#050507），音轨区用微幅亮灰脊线供 colorDodge 捕捉银光！
    const bandCenters = [0.605, 0.735, 0.858];
    const bandHalfWidth = 0.012;

    final ridgePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.58;
    final troughPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.65;

    final pitch = math.max(1.05, radius * 0.0092);
    var idx = 0;
    for (var r = radius * 0.478; r < radius * 0.962; r += pitch) {
      final frac = r / radius;
      var inBand = false;
      for (final b in bandCenters) {
        if ((frac - b).abs() < bandHalfWidth) {
          inBand = true;
          break;
        }
      }

      if (inBand) {
        // 曲间静音分隔带：极深纯黑，让 colorDodge 穿过去后依然保持深黑断层！
        troughPaint.color = const Color(0xFF040406);
        canvas.drawCircle(center, r, troughPaint);
      } else {
        // 真实音乐响度起伏（低频强段落沟槽宽亮、安静段落细腻深沉）
        final phrase =
            0.5 +
            0.28 * math.sin(frac * 34.0 + 0.8) +
            0.22 * math.cos(idx * 1.37 + frac * 12.0);
        final v = (24 + 28 * phrase.clamp(0.0, 1.0)).round();
        ridgePaint.color = Color.fromARGB(255, v, v + 1, v + 5);
        canvas.drawCircle(center, r, ridgePaint);

        troughPaint.color = const Color(0xFF07070A);
        canvas.drawCircle(center, r + pitch * 0.5, troughPaint);
      }
      idx++;
    }

    // 2c. 光滑 Dead-Wax 区域（r=0.38..0.475）与锁槽（Run-out lock groove）
    canvas.drawCircle(
      center,
      radius * 0.432,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.7
        ..color = const Color(0xFF282A33),
    );
    canvas.drawCircle(
      center,
      radius * 0.474,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = const Color(0xFF040406),
    );

    // 2d. 核心：世界空间静止 `BlendMode.colorDodge` 双色温棚拍蝴蝶高光！
    //     主扇叶（左上暖钨丝柔光箱 `#C8BEB0`），对侧副扇叶（右下冷银蓝补光 `#8EA0B8`）
    canvas.save();
    final grooveRing = Path()
      ..fillType = PathFillType.evenOdd
      ..addOval(Rect.fromCircle(center: center, radius: radius * 0.992))
      ..addOval(
        Rect.fromCircle(
          center: center,
          radius: radius * (VinylRecordArtwork.labelRadiusFraction + 0.008),
        ),
      );
    canvas.clipPath(grooveRing);

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..blendMode = BlendMode.colorDodge
        ..shader = const SweepGradient(
          transform: GradientRotation(-math.pi * 0.77),
          colors: [
            Color(0xFF000000),
            Color(0xFF242220),
            Color(0xFFA89F92),
            Color(0xFFD6CCBE), // 暖钨丝主高光脊
            Color(0xFFA89F92),
            Color(0xFF242220),
            Color(0xFF000000),
            Color(0xFF000000),
            Color(0xFF181C22),
            Color(0xFF7C8CA2),
            Color(0xFFA2B4CC), // 冷银蓝对侧柔光带
            Color(0xFF7C8CA2),
            Color(0xFF181C22),
            Color(0xFF000000),
          ],
          stops: [
            0.0,
            0.06,
            0.12,
            0.15,
            0.18,
            0.24,
            0.30,
            0.50,
            0.57,
            0.625,
            0.65,
            0.675,
            0.73,
            0.80,
          ],
        ).createShader(rect),
    );

    // 2e. 第二层微弱清漆镜面细光丝 + 微量棱镜衍射色散（`BlendMode.screen`）
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..blendMode = BlendMode.screen
        ..shader = SweepGradient(
          transform: const GradientRotation(-math.pi * 0.77),
          colors: [
            Colors.transparent,
            const Color(0xFFFFF4E6).withValues(alpha: 0.16),
            accent.withValues(alpha: 0.08),
            Colors.transparent,
            const Color(0xFFD6E8FF).withValues(alpha: 0.11),
            Colors.transparent,
          ],
          stops: const [0.125, 0.148, 0.168, 0.21, 0.65, 0.70],
        ).createShader(rect),
    );
    canvas.restore();

    // 2f. 外缘 PVC 倒角清晰双高光（左上亮银、右下深黑）
    canvas.drawCircle(
      center,
      radius - 0.7,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: 0.36),
            Colors.white.withValues(alpha: 0.06),
            Colors.black.withValues(alpha: 0.55),
            Colors.white.withValues(alpha: 0.12),
          ],
          stops: const [0.0, 0.36, 0.74, 1.0],
        ).createShader(rect),
    );

    canvas.restore();
  }

  @override
  bool shouldRepaint(_VinylDiscPhotorealPainter old) => old.accent != accent;
}

/// 极微弱随盘面旋转的微差纹理与 dead-wax 手刻编号弧（不破坏固定光源）。
class _VinylRotatingGrainPainter extends CustomPainter {
  const _VinylRotatingGrainPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.width / 2;

    // 极微弱的压制反光微差（<= 0.025 alpha）
    canvas.drawCircle(
      center,
      radius * 0.71,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = radius * 0.42
        ..shader = SweepGradient(
          colors: [
            Colors.transparent,
            Colors.white.withValues(alpha: 0.022),
            Colors.transparent,
            Colors.black.withValues(alpha: 0.035),
            Colors.transparent,
          ],
          stops: const [0.0, 0.22, 0.44, 0.72, 1.0],
        ).createShader(Rect.fromCircle(center: center, radius: radius)),
    );

    // Dead-wax 手刻矩阵编号微弧（Matrix etching）
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius * 0.425),
      0.35,
      0.32,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.6
        ..strokeCap = StrokeCap.round
        ..color = Colors.white.withValues(alpha: 0.12),
    );
  }

  @override
  bool shouldRepaint(covariant _VinylRotatingGrainPainter oldDelegate) => false;
}

/// 纸质中央标签叠加层：经典 LP 冲压双压痕环（Pressing Ring）+ 外缘凹台暗角。
class _VinylLabelOverlayPainter extends CustomPainter {
  const _VinylLabelOverlayPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.width / 2;

    // 纸标边缘内阴影，模拟贴纸嵌入黑胶凹台
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = RadialGradient(
          colors: [
            Colors.transparent,
            Colors.transparent,
            Colors.black.withValues(alpha: 0.34),
          ],
          stops: const [0.0, 0.82, 1.0],
        ).createShader(Rect.fromCircle(center: center, radius: radius)),
    );

    // 经典黑胶冲压双压痕圈（约 66% 标签半径）
    final pressR = radius * 0.66;
    canvas.drawCircle(
      center,
      pressR,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.25
        ..color = Colors.black.withValues(alpha: 0.34),
    );
    canvas.drawCircle(
      center,
      pressR + 1.0,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8
        ..color = Colors.white.withValues(alpha: 0.18),
    );

    // 纸标最外侧细微纸边线
    canvas.drawCircle(
      center,
      radius - 0.6,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1
        ..color = Colors.white.withValues(alpha: 0.16),
    );
  }

  @override
  bool shouldRepaint(covariant _VinylLabelOverlayPainter oldDelegate) => false;
}

/// 顶层静止纸标环境受光罩层（让纸标左上受光、右下微暗，不随封面公转）。
class _VinylTopCoatPainter extends CustomPainter {
  const _VinylTopCoatPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final labelRadius =
        (size.width / 2) * VinylRecordArtwork.labelRadiusFraction;
    canvas.drawCircle(
      center,
      labelRadius,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: 0.11),
            Colors.transparent,
            Colors.black.withValues(alpha: 0.18),
          ],
          stops: const [0.0, 0.48, 1.0],
        ).createShader(Rect.fromCircle(center: center, radius: labelRadius)),
    );
  }

  @override
  bool shouldRepaint(covariant _VinylTopCoatPainter oldDelegate) => false;
}

/// 精密不锈钢唱盘中轴（静止光源：轴孔深影 + 金属柱体受光 + 向右下投射的短斜影）。
class _SpindlePainter extends CustomPainter {
  const _SpindlePainter({required this.spindleRadius});

  final double spindleRadius;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final r = spindleRadius;

    // 中轴投射在纸标上的短斜阴影（左上光 -> 右下）
    canvas.drawCircle(
      center + Offset(r * 0.45, r * 0.56),
      r * 1.08,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.56)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.42),
    );

    // 唱片中心轴孔黑边（微凹槽）
    canvas.drawCircle(
      center,
      r * 1.22,
      Paint()..color = const Color(0xFF07070A),
    );
    canvas.drawCircle(
      center,
      r * 1.22,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.85
        ..color = Colors.white.withValues(alpha: 0.24),
    );

    // 不锈钢中轴本体
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFFFAFBFE),
            Color(0xFFC5C9D6),
            Color(0xFF5D6270),
            Color(0xFF282A33),
          ],
          stops: [0.0, 0.34, 0.74, 1.0],
        ).createShader(Rect.fromCircle(center: center, radius: r)),
    );

    // 顶部倒角镜面圆点
    canvas.drawCircle(
      center - Offset(r * 0.25, r * 0.25),
      r * 0.34,
      Paint()..color = Colors.white.withValues(alpha: 0.68),
    );
  }

  @override
  bool shouldRepaint(_SpindlePainter old) => old.spindleRadius != spindleRadius;
}

/// 唱臂静止多级万向底座（含外圈机加工铝环、刻度防滑旋钮与抬臂拨杆）。
class _TonearmBasePainter extends CustomPainter {
  const _TonearmBasePainter();

  static Offset pivotOf(Size size) =>
      Offset(size.width * 0.62, size.height * 0.19);

  @override
  void paint(Canvas canvas, Size size) {
    final pivot = pivotOf(size);
    final outerR = size.width * 0.31;

    // 底座落地投影
    canvas.drawCircle(
      pivot + Offset(outerR * 0.14, outerR * 0.24),
      outerR * 1.05,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.56)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, outerR * 0.26),
    );

    // 外圈阳极黑底盘
    canvas.drawCircle(
      pivot,
      outerR,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFF474A57),
            Color(0xFF22242D),
            Color(0xFF101116),
          ],
          stops: [0.0, 0.55, 1.0],
        ).createShader(Rect.fromCircle(center: pivot, radius: outerR)),
    );

    // 外圈锐利倒角高光
    canvas.drawCircle(
      pivot,
      outerR - 0.6,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.25
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: 0.38),
            Colors.white.withValues(alpha: 0.06),
            Colors.black.withValues(alpha: 0.55),
          ],
        ).createShader(Rect.fromCircle(center: pivot, radius: outerR)),
    );

    // 内圈机加工亮银阶梯环
    final midR = outerR * 0.74;
    canvas.drawCircle(
      pivot,
      midR,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-0.35, -0.35),
          colors: [
            Color(0xFF3E424F),
            Color(0xFF1B1D25),
          ],
        ).createShader(Rect.fromCircle(center: pivot, radius: midR)),
    );
    canvas.drawCircle(
      pivot,
      midR,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = Colors.white.withValues(alpha: 0.22),
    );

    // 右侧微型防滑调节旋钮（Anti-skate dial）
    final dialPos = pivot + Offset(outerR * 0.78, outerR * 0.45);
    final dialR = outerR * 0.22;
    canvas.drawCircle(
      dialPos,
      dialR,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF9EA4B3), Color(0xFF2F323C)],
        ).createShader(Rect.fromCircle(center: dialPos, radius: dialR)),
    );
    canvas.drawLine(
      dialPos,
      dialPos + Offset(0, -dialR * 0.72),
      Paint()
        ..strokeWidth = 1.0
        ..color = const Color(0xFFFF781C),
    );
  }

  @override
  bool shouldRepaint(covariant _TonearmBasePainter oldDelegate) => false;
}

/// 旋转的精密 S 型金属唱臂总成（滚花配重锤 + 万向轴承盖 + 拉丝不锈钢管身 + 阳极铝唱头与抬针杆）。
class _TonearmArmPainter extends CustomPainter {
  const _TonearmArmPainter({
    required this.angleRad,
    required this.lift,
    required this.accent,
  });

  final double angleRad;

  /// 0.0 = 落针播放（阴影紧贴盘面），1.0 = 抬起归位（阴影下移并扩散）。
  final double lift;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final pivot = _TonearmBasePainter.pivotOf(size);
    final w = size.width;
    final h = size.height;

    canvas.save();
    canvas.translate(pivot.dx, pivot.dy);
    canvas.rotate(angleRad);

    final tailEnd = Offset(0, -h * 0.14);
    final elbow1 = Offset(w * 0.04, h * 0.32);
    final elbow2 = Offset(-w * 0.02, h * 0.52);
    final collar = Offset(-w * 0.22, h * 0.65);

    final armPath = Path()
      ..moveTo(tailEnd.dx, tailEnd.dy)
      ..lineTo(0, h * 0.12)
      ..cubicTo(
        elbow1.dx,
        elbow1.dy,
        elbow2.dx,
        elbow2.dy,
        collar.dx,
        collar.dy,
      );

    final tubeWidth = math.max(3.2, w * 0.058);

    // 1. 唱臂分离阴影（抬起时阴影偏移更大、更柔）
    final shadowShift = Offset(3.0 + lift * 5.0, 5.5 + lift * 7.0);
    canvas.drawPath(
      armPath.shift(shadowShift),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = tubeWidth + 1.8
        ..strokeCap = StrokeCap.round
        ..color = Colors.black.withValues(alpha: 0.48 - lift * 0.12)
        ..maskFilter = MaskFilter.blur(
          BlurStyle.normal,
          2.6 + lift * 3.8,
        ),
    );

    // 2. 精密滚花配重锤（Counterweight）
    final cwWidth = math.max(10.0, w * 0.18);
    final cwHeight = math.max(14.0, h * 0.092);
    final cwRect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(0, -h * 0.105),
        width: cwWidth,
        height: cwHeight,
      ),
      const Radius.circular(3.0),
    );
    canvas.drawRRect(
      cwRect.shift(shadowShift * 0.65),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.46)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5),
    );
    canvas.drawRRect(
      cwRect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [
            Color(0xFF9EA4B3),
            Color(0xFFF0F2F8),
            Color(0xFF646978),
            Color(0xFF282B34),
          ],
          stops: [0.0, 0.30, 0.72, 1.0],
        ).createShader(cwRect.outerRect),
    );
    // 配重刻度环（带细微橙色标线）
    canvas.drawLine(
      Offset(-cwWidth * 0.48, -h * 0.072),
      Offset(cwWidth * 0.48, -h * 0.072),
      Paint()
        ..strokeWidth = 1.15
        ..color = Colors.black.withValues(alpha: 0.58),
    );
    canvas.drawLine(
      Offset(-cwWidth * 0.14, -h * 0.072),
      Offset(cwWidth * 0.14, -h * 0.072),
      Paint()
        ..strokeWidth = 1.4
        ..color = const Color(0xFFFF781C),
    );

    // 3. 金属唱臂管身（暗描边 + 拉丝不锈钢主色 + 偏移镜面高光线）
    canvas.drawPath(
      armPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = tubeWidth + 1.2
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFF22252E),
    );
    canvas.drawPath(
      armPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = tubeWidth
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFFC5CBD8),
    );
    canvas.drawPath(
      armPath.shift(const Offset(-0.7, -0.5)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.1, tubeWidth * 0.30)
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFFFAFBFD).withValues(alpha: 0.90),
    );

    // 4. 万向节中心金属轴帽与轴承螺钉
    final capR = w * 0.15;
    canvas.drawCircle(
      Offset.zero,
      capR,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFFEEF0F7),
            Color(0xFF9EA4B4),
            Color(0xFF424653),
          ],
        ).createShader(Rect.fromCircle(center: Offset.zero, radius: capR)),
    );
    canvas.drawCircle(
      Offset.zero,
      capR * 0.44,
      Paint()..color = const Color(0xFF21242D),
    );
    canvas.drawCircle(
      Offset(-capR * 0.12, -capR * 0.12),
      capR * 0.18,
      Paint()..color = Colors.white.withValues(alpha: 0.50),
    );

    // 5. 唱头与锁紧套环（Headshell + Cartridge + Finger Lift）
    canvas.save();
    canvas.translate(collar.dx, collar.dy);
    canvas.rotate(0.76);

    final hsWidth = math.max(12.0, w * 0.175);
    final hsHeight = math.max(22.0, h * 0.128);

    // 锁紧套环（Collar nut）
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(0, -hsHeight * 0.48),
          width: tubeWidth * 1.75,
          height: hsHeight * 0.22,
        ),
        const Radius.circular(1.5),
      ),
      Paint()..color = const Color(0xFFDCE0EB),
    );

    // 手指抬针拨杆（Finger lift）
    final liftPath = Path()
      ..moveTo(hsWidth * 0.42, -hsHeight * 0.1)
      ..quadraticBezierTo(
        hsWidth * 0.98,
        -hsHeight * 0.05,
        hsWidth * 1.05,
        hsHeight * 0.18,
      );
    canvas.drawPath(
      liftPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFFE0E4EE),
    );

    // 唱头外壳阴影
    final hsRect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset.zero, width: hsWidth, height: hsHeight),
      const Radius.circular(3.5),
    );
    canvas.drawRRect(
      hsRect.shift(Offset(2.0 + lift * 3.5, 3.0 + lift * 4.5)),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.52 - lift * 0.12)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, 2.5 + lift * 2.5),
    );

    // 唱头阳极黑铝外壳
    canvas.drawRRect(
      hsRect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [
            Color(0xFF424552),
            Color(0xFF1E2029),
            Color(0xFF121319),
          ],
        ).createShader(hsRect.outerRect),
    );
    canvas.drawRRect(
      hsRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = Colors.white.withValues(alpha: 0.26),
    );

    // 双颗精密安装螺丝
    final screwPaint = Paint()..color = const Color(0xFFD0D5E2);
    canvas.drawCircle(
      Offset(-hsWidth * 0.20, -hsHeight * 0.14),
      1.25,
      screwPaint,
    );
    canvas.drawCircle(
      Offset(hsWidth * 0.20, -hsHeight * 0.14),
      1.25,
      screwPaint,
    );

    // 唱针前端强调色指示条
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(0, hsHeight * 0.36),
          width: hsWidth * 0.62,
          height: 2.6,
        ),
        const Radius.circular(1.3),
      ),
      Paint()..color = accent.withValues(alpha: 0.94),
    );

    canvas.restore();
    canvas.restore();
  }

  @override
  bool shouldRepaint(_TonearmArmPainter old) =>
      old.angleRad != angleRad || old.lift != lift || old.accent != accent;
}

