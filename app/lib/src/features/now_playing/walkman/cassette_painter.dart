import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../../theme/theme.dart';
import 'reel_motion.dart';

part 'walkman_chassis.dart';

/// 月兔随身听卡座配色（月升紫烤漆机身 + 拉丝铝合金饰板 + 暖米色纸质标签）。
abstract final class WalkmanColors {
  static const Color backdrop = Color(0xFF0E0C18);
  static const Color backdropGlow = Color(0xFF231E3A);
  static const Color enamel = Color(0xFF5345B8);
  static const Color enamelHi = Color(0xFF6E5BF0);
  static const Color enamelLo = Color(0xFF362B80);
  static const Color metalHi = Color(0xFFE4E5E7);
  static const Color metal = Color(0xFFC3C5C9);
  static const Color metalMid = Color(0xFFB6B8BC);
  static const Color metalLo = Color(0xFF8F9297);
  static const Color recess = Color(0xFF1A1726);
  static const Color engrave = Color(0xFF3A3C41);
  static const Color engraveLight = Color(0xFF6B6E74);
  static const Color onEnamel = Color(0xFFEAE6FF);
  static const Color accent = Color(0xFFF0722B);
  static const Color accentDeep = Color(0xFFC4501A);
  static const Color led = Color(0xFFFF4A26);
  static const Color paper = Color(0xFFF2EBDC);
  static const Color paperLine = Color(0xFFC7BFE2);
  static const Color ink = Color(0xFF2A2522);
  static const Color tape = Color(0xFF3D2618);
  static const Color shellDefault = Color(0xFF332F44);

  static TextStyle engravedCaps({
    Color color = engrave,
    double fontSize = 8,
    double letterSpacing = 1.2,
  }) => TextStyle(
    fontFamily: 'monospace',
    fontWeight: FontWeight.w700,
    fontSize: fontSize,
    letterSpacing: letterSpacing,
    color: color,
    height: 1.1,
  );
}

/// 真实 Compact Cassette 视窗纵横比（84 mm × 36 mm）。
const double kTapeWindowAspect = 84.0 / 36.0;

/// 随身听磁带视窗：按 Compact Cassette 真实 100.4×63.8 mm 几何绘制。
///
/// [vertical] 为 `true` 时逆时针旋转 90°，适配折叠屏外屏竖握形态。
class WalkmanTapeWindow extends StatelessWidget {
  const WalkmanTapeWindow({
    super.key,
    required this.reels,
    required this.title,
    required this.artist,
    required this.shellColor,
    this.accentColor = WalkmanColors.accent,
    this.coverImage,
    this.vertical = false,
    this.insertProgress = 0.0,
    this.popProgress = 0.0,
  });

  final ReelMotion reels;
  final String title;
  final String artist;
  final Color shellColor;
  final Color accentColor;
  final ui.Image? coverImage;
  final bool vertical;
  final double insertProgress;
  final double popProgress;

  @override
  Widget build(BuildContext context) {
    final window = AspectRatio(
      aspectRatio: kTapeWindowAspect,
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _TapeWindowPainter(
            reels: reels,
            title: title,
            artist: artist,
            shellColor: shellColor,
            accentColor: accentColor,
            coverImage: coverImage,
            insertProgress: insertProgress,
            popProgress: popProgress,
          ),
        ),
      ),
    );
    if (!vertical) return window;
    return RotatedBox(quarterTurns: 3, child: window);
  }
}

class _TapeWindowPainter extends CustomPainter {
  _TapeWindowPainter({
    required this.reels,
    required this.title,
    required this.artist,
    required this.shellColor,
    required this.accentColor,
    required this.coverImage,
    required this.insertProgress,
    required this.popProgress,
  }) : super(repaint: reels);

  final ReelMotion reels;
  final String title;
  final String artist;
  final Color shellColor;
  final Color accentColor;
  final ui.Image? coverImage;
  final double insertProgress;
  final double popProgress;

  // Compact Cassette 真实毫米坐标（100.4 × 63.8 mm）
  static const Rect _crop = Rect.fromLTRB(8.0, 12.5, 92.0, 48.5);
  static const Offset _hubL = Offset(28.75, 32.0);
  static const Offset _hubR = Offset(71.25, 32.0);
  static const Rect _tapeWindow = Rect.fromLTRB(15.0, 22.0, 85.0, 42.5);

  @override
  void paint(Canvas canvas, Size size) {
    final u = size.width / _crop.width;
    final outerR = Radius.circular(3.2 * u);
    final rim = 1.1 * u;
    final fullRect = Offset.zero & size;

    // 窗口外阴影与镀铬金属外框
    canvas.drawRRect(
      RRect.fromRectAndRadius(fullRect.shift(Offset(0, rim * 0.6)), outerR),
      Paint()..color = Colors.black.withValues(alpha: 0.45),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(fullRect, outerR),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFF4F5F7), Color(0xFF8C9096), Color(0xFFDADCDF)],
        ).createShader(fullRect),
    );

    final innerRect = fullRect.deflate(rim);
    final innerR = RRect.fromRectAndRadius(
      innerRect,
      Radius.circular(2.4 * u),
    );
    canvas.drawRRect(innerR, Paint()..color = const Color(0xFF101114));

    canvas.save();
    canvas.clipRRect(innerR);

    // 换带入仓 / 弹仓微动位移
    final slideY = (insertProgress * -18.0 - popProgress * 4.0) * u;
    canvas.translate(-_crop.left * u, -_crop.top * u + slideY);

    _drawCassetteBody(canvas, u);
    _drawLabel(canvas, u);
    _drawCenterWindow(canvas, u);

    canvas.restore();

    // 视窗亚克力玻璃反光与暗边
    canvas.drawRRect(
      innerR,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          stops: const [0.0, 0.24, 0.45, 1.0],
          colors: [
            Colors.white.withValues(alpha: 0.22),
            Colors.white.withValues(alpha: 0.05),
            Colors.transparent,
            Colors.black.withValues(alpha: 0.18),
          ],
        ).createShader(innerRect),
    );
    canvas.drawRRect(
      innerR,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = Colors.black.withValues(alpha: 0.6),
    );
  }

  void _drawCassetteBody(Canvas canvas, double u) {
    final shellRect = Rect.fromLTWH(0, 0, 100.4 * u, 63.8 * u);
    final shellR = RRect.fromRectAndRadius(
      shellRect,
      Radius.circular(3.5 * u),
    );
    final hi = Color.lerp(shellColor, Colors.white, 0.14)!;
    final lo = Color.lerp(shellColor, Colors.black, 0.25)!;
    canvas.drawRRect(
      shellR,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [hi, shellColor, lo],
        ).createShader(shellRect),
    );
  }

  void _drawLabel(Canvas canvas, double u) {
    final labelRect = Rect.fromLTRB(9.5 * u, 13.5 * u, 90.9 * u, 47.0 * u);
    final labelR = RRect.fromRectAndRadius(
      labelRect,
      Radius.circular(2.0 * u),
    );
    canvas.drawRRect(labelR, Paint()..color = WalkmanColors.paper);

    canvas.save();
    canvas.clipRRect(labelR);

    // 顶部彩色横带（呼应专辑或橙色经典装饰线）
    final stripeRect = Rect.fromLTWH(
      labelRect.left,
      labelRect.top,
      labelRect.width,
      2.2 * u,
    );
    canvas.drawRect(stripeRect, Paint()..color = accentColor);

    // 纸质信签横格线
    final linePaint = Paint()
      ..color = WalkmanColors.paperLine.withValues(alpha: 0.75)
      ..strokeWidth = math.max(0.6, 0.22 * u);
    for (final yMm in [18.5, 21.0, 44.5]) {
      canvas.drawLine(
        Offset(labelRect.left + 2 * u, yMm * u),
        Offset(labelRect.right - 2 * u, yMm * u),
        linePaint,
      );
    }

    // 左侧专辑封面迷你贴纸
    double textLeftMm = 12.0;
    if (coverImage != null) {
      final artRect = Rect.fromLTWH(11.0 * u, 16.2 * u, 5.2 * u, 5.2 * u);
      canvas.save();
      canvas.clipRRect(
        RRect.fromRectAndRadius(artRect, Radius.circular(0.6 * u)),
      );
      paintImage(
        canvas: canvas,
        rect: artRect,
        image: coverImage!,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.medium,
      );
      canvas.restore();
      textLeftMm = 17.6;
    }

    // 右上角 SIDE A / C-90 徽标
    _drawSingleLineText(
      canvas,
      'A · C-90',
      Rect.fromLTRB(75.5 * u, 16.0 * u, 89.2 * u, 21.2 * u),
      TextStyle(
        fontFamily: 'monospace',
        fontWeight: FontWeight.w800,
        fontSize: math.max(5.5, 2.1 * u),
        color: accentColor,
      ),
      align: TextAlign.right,
    );

    // 曲名与艺人手写风印刷文字
    final displayTitle = title.trim().isEmpty ? 'LEKIS TAPE' : title.trim();
    final titleFont = LekisText.body;
    _drawSingleLineText(
      canvas,
      displayTitle,
      Rect.fromLTRB(textLeftMm * u, 15.8 * u, 74.5 * u, 19.0 * u),
      TextStyle(
        fontFamily: titleFont.fontFamily,
        fontFamilyFallback: titleFont.fontFamilyFallback,
        fontWeight: FontWeight.w700,
        fontSize: math.max(6.5, 2.55 * u),
        color: WalkmanColors.ink,
      ),
    );
    if (artist.trim().isNotEmpty) {
      _drawSingleLineText(
        canvas,
        artist.trim(),
        Rect.fromLTRB(textLeftMm * u, 18.8 * u, 74.5 * u, 21.6 * u),
        TextStyle(
          fontFamily: 'monospace',
          fontWeight: FontWeight.w500,
          fontSize: math.max(5.5, 1.9 * u),
          color: WalkmanColors.ink.withValues(alpha: 0.72),
        ),
      );
    }

    // 底部铭文
    _drawSingleLineText(
      canvas,
      'HIGH BIAS CrO2  ·  STEREO HI-FI',
      Rect.fromLTRB(12.0 * u, 43.4 * u, 88.5 * u, 46.5 * u),
      TextStyle(
        fontFamily: 'monospace',
        fontWeight: FontWeight.w700,
        fontSize: math.max(5.0, 1.65 * u),
        letterSpacing: 0.7,
        color: WalkmanColors.ink.withValues(alpha: 0.58),
      ),
      align: TextAlign.center,
    );

    canvas.restore();
  }

  void _drawCenterWindow(Canvas canvas, double u) {
    final winRect = Rect.fromLTRB(
      _tapeWindow.left * u,
      _tapeWindow.top * u,
      _tapeWindow.right * u,
      _tapeWindow.bottom * u,
    );
    final winR = RRect.fromRectAndRadius(winRect, Radius.circular(9.5 * u));
    canvas.drawRRect(winR, Paint()..color = const Color(0xFF141315));

    canvas.save();
    canvas.clipRRect(winR);

    // 左右两卷棕褐色磁带盘（半径面积守恒）
    _drawTapePack(canvas, _hubL * u, reels.leftRadius * u, u);
    _drawTapePack(canvas, _hubR * u, reels.rightRadius * u, u);

    // 旋转卷轴轮毂（含快进/快退动态模糊残影）
    _drawReelHub(canvas, _hubL * u, reels.leftAngle, reels.leftDelta, u);
    _drawReelHub(canvas, _hubR * u, reels.rightAngle, reels.rightDelta, u);

    // 中央带量刻度桥
    final bridgeRect = Rect.fromLTRB(39.0 * u, 25.0 * u, 61.4 * u, 39.0 * u);
    canvas.drawRRect(
      RRect.fromRectAndRadius(bridgeRect, Radius.circular(1.4 * u)),
      Paint()..color = Colors.black.withValues(alpha: 0.36),
    );
    final tickPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.45)
      ..strokeWidth = math.max(0.6, 0.25 * u);
    for (int i = 0; i <= 10; i++) {
      final x = (41.0 + i * 1.84) * u;
      final tall = i % 5 == 0;
      canvas.drawLine(
        Offset(x, (tall ? 27.5 : 29.2) * u),
        Offset(x, 31.8 * u),
        tickPaint,
      );
    }

    canvas.restore();

    // 视窗内沿高光
    canvas.drawRRect(
      winR,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.9, 0.45 * u)
        ..color = Colors.black.withValues(alpha: 0.72),
    );
  }

  void _drawTapePack(Canvas canvas, Offset center, double radius, double u) {
    canvas.drawCircle(center, radius, Paint()..color = WalkmanColors.tape);
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = RadialGradient(
          colors: [
            const Color(0xFF2B190F),
            WalkmanColors.tape,
            const Color(0xFF563724),
            const Color(0xFF28170D),
          ],
          stops: const [0.42, 0.65, 0.85, 1.0],
        ).createShader(Rect.fromCircle(center: center, radius: radius)),
    );
    // 细腻同心光泽环
    final ringPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(0.5, 0.22 * u)
      ..color = Colors.white.withValues(alpha: 0.08);
    for (double r = ReelMotion.hubRadiusMm * u + 1.4 * u;
        r < radius - 0.8 * u;
        r += 2.2 * u) {
      canvas.drawCircle(center, r, ringPaint);
    }
  }

  void _drawReelHub(
    Canvas canvas,
    Offset center,
    double angleDeg,
    double deltaDeg,
    double u,
  ) {
    final hubR = ReelMotion.hubRadiusMm * u;
    // 白色卡带轮盘外缘
    canvas.drawCircle(center, hubR, Paint()..color = const Color(0xFFE7E2D8));
    canvas.drawCircle(
      center,
      hubR * 0.84,
      Paint()..color = const Color(0xFF1A1B1E),
    );

    // 根据角速度绘制 1~3 层运动模糊残影
    final blurCount = (deltaDeg.abs() / 12.0).floor().clamp(0, 3);
    for (int b = blurCount; b >= 0; b--) {
      final a = (angleDeg - deltaDeg * (b / (blurCount + 1.0))) * math.pi / 180;
      final alpha = b == 0 ? 1.0 : 0.28 / (b + 0.5);
      _drawHubSpokes(canvas, center, hubR, a, alpha, u);
    }

    // 中心驱动轴孔
    canvas.drawCircle(
      center,
      hubR * 0.44,
      Paint()..color = const Color(0xFF111214),
    );
    canvas.drawCircle(
      center,
      hubR * 0.44,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.7, 0.35 * u)
        ..color = const Color(0xFF7B7D82),
    );
  }

  void _drawHubSpokes(
    Canvas canvas,
    Offset center,
    double hubR,
    double angleRad,
    double alpha,
    double u,
  ) {
    final toothPaint = Paint()
      ..color = const Color(0xFFEAE5DB).withValues(alpha: alpha)
      ..strokeWidth = math.max(1.2, 1.35 * u)
      ..strokeCap = StrokeCap.butt;
    final notchPaint = Paint()
      ..color = const Color(0xFFF3EFE6).withValues(alpha: alpha)
      ..strokeWidth = math.max(1.0, 0.9 * u)
      ..strokeCap = StrokeCap.round;

    // 6 个标准磁带驱动卡齿 + 3 根外圈辐条
    for (int i = 0; i < 6; i++) {
      final a = angleRad + i * math.pi / 3.0;
      final cosA = math.cos(a);
      final sinA = math.sin(a);
      canvas.drawLine(
        center + Offset(cosA * hubR * 0.44, sinA * hubR * 0.44),
        center + Offset(cosA * hubR * 0.68, sinA * hubR * 0.68),
        toothPaint,
      );
      if (i.isEven) {
        canvas.drawLine(
          center + Offset(cosA * hubR * 0.72, sinA * hubR * 0.72),
          center + Offset(cosA * hubR * 0.96, sinA * hubR * 0.96),
          notchPaint,
        );
      }
    }
  }

  void _drawSingleLineText(
    Canvas canvas,
    String text,
    Rect bounds,
    TextStyle style, {
    TextAlign align = TextAlign.left,
  }) {
    final tp = TextPainter(
      text: TextSpan(text: text, style: style),
      maxLines: 1,
      ellipsis: '…',
      textAlign: align,
      textDirection: TextDirection.ltr,
    )..layout(minWidth: bounds.width, maxWidth: bounds.width);
    final dy = bounds.top + (bounds.height - tp.height) / 2;
    tp.paint(canvas, Offset(bounds.left, dy));
  }

  @override
  bool shouldRepaint(_TapeWindowPainter old) =>
      old.title != title ||
      old.artist != artist ||
      old.shellColor != shellColor ||
      old.accentColor != accentColor ||
      old.coverImage != coverImage ||
      old.insertProgress != insertProgress ||
      old.popProgress != popProgress;
}

