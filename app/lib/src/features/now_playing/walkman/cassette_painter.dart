import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../../theme/theme.dart';
import 'reel_motion.dart';

part 'walkman_chassis.dart';

/// Hi-Fi 磁带卡座材质配色（阳极氧化曜石黑拉丝铝面板 + 钛灰倒角饰框 + 暖钨丝模拟仪表）。
abstract final class WalkmanColors {
  // 桌面/背景暗房光影
  static const Color backdrop = Color(0xFF07080B);
  static const Color backdropGlow = Color(0xFF161922);

  // 主机身：阳极氧化黑拉丝铝（Nakamichi / Sony ES 质感）
  static const Color enamelHi = Color(0xFF2C3039);
  static const Color enamel = Color(0xFF1E2128);
  static const Color enamelLo = Color(0xFF13151A);

  // 辅助金属面：CNC 倒角枪灰/拉丝钛银
  static const Color metalHi = Color(0xFF3E434E);
  static const Color metal = Color(0xFF2B2F37);
  static const Color metalMid = Color(0xFF22252C);
  static const Color metalLo = Color(0xFF17191E);

  // 镀铬与抛光铝高光
  static const Color chromeHi = Color(0xFFE6E9EF);
  static const Color chromeMid = Color(0xFF9BA1AD);
  static const Color chromeLo = Color(0xFF545A66);

  // 深凹槽与玻璃视窗底腔
  static const Color recess = Color(0xFF0B0C10);
  static const Color recessBorder = Color(0xFF2E323C);

  // 丝印与激光蚀刻文字
  static const Color engrave = Color(0xFFD5D9E2);
  static const Color engraveLight = Color(0xFF7D8391);
  static const Color engraveMuted = Color(0xFF575C68);
  static const Color onEnamel = Color(0xFFE6E9F0);

  // 暖钨丝仪表与状态指示灯
  static const Color accent = Color(0xFFE87A2E);
  static const Color accentDeep = Color(0xFFC75A18);
  static const Color amberGlow = Color(0xFFFFB24C);
  static const Color led = Color(0xFFFF5A26);
  static const Color ledGreen = Color(0xFF3DB870);
  static const Color stopRed = Color(0xFFD43C32);

  // 磁带本体与档案级标签纸
  static const Color paper = Color(0xFFEDE5D3);
  static const Color paperLine = Color(0xFFB9AF9A);
  static const Color ink = Color(0xFF1E1B18);
  static const Color tape = Color(0xFF3A2316);
  static const Color shellDefault = Color(0xFF23252C);

  static TextStyle engravedCaps({
    Color color = engraveLight,
    double fontSize = 8,
    double letterSpacing = 1.3,
  }) => TextStyle(
    fontFamily: 'monospace',
    fontWeight: FontWeight.w700,
    fontSize: fontSize,
    letterSpacing: letterSpacing,
    color: color,
    height: 1.1,
  );
}

/// 完整磁带仓视窗纵横比（完整 Compact Cassette 100.4×63.8 mm 加仓门留边）。
const double kTapeWindowAspect = 108.0 / 70.0;

/// 随身听磁带仓门：按 Compact Cassette 真实 100.4×63.8 mm 完整壳体几何绘制。
///
/// 包含阳极氧化金属门框、完整暗色烟熏磁带壳、五颗精密螺丝、底部磁头梯形窗与磁带通路、
/// 档案级纸质标签、双卷轴面积守恒转动与亚克力玻璃反光。
/// [vertical] 为 `true` 时逆时针旋转 90°，适配竖屏便携形态。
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
    this.backlit = false,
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
  final bool backlit;
  final double insertProgress;
  final double popProgress;

  @override
  Widget build(BuildContext context) {
    final baseText = Theme.of(context).textTheme.bodyMedium;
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
            backlit: backlit,
            insertProgress: insertProgress,
            popProgress: popProgress,
            labelFontFamily: baseText?.fontFamily ?? LekisText.body.fontFamily,
            labelFontFallback:
                baseText?.fontFamilyFallback ??
                LekisText.body.fontFamilyFallback,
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
    required this.backlit,
    required this.insertProgress,
    required this.popProgress,
    this.labelFontFamily,
    this.labelFontFallback,
  }) : super(repaint: reels);

  final ReelMotion reels;
  final String title;
  final String artist;
  final Color shellColor;
  final Color accentColor;
  final ui.Image? coverImage;
  final bool backlit;
  final double insertProgress;
  final double popProgress;
  final String? labelFontFamily;
  final List<String>? labelFontFallback;

  // 完整 Compact Cassette 100.4 × 63.8 mm 放在 108 × 70 mm 仓门内
  static const double _bayW = 108.0;
  static const double _bayH = 70.0;
  static const double _shellW = 100.4;
  static const double _shellH = 63.8;
  static const double _offsetX = (_bayW - _shellW) / 2.0;
  static const double _offsetY = (_bayH - _shellH) / 2.0;

  static const Offset _hubL = Offset(28.75, 30.8);
  static const Offset _hubR = Offset(71.25, 30.8);
  static const Rect _tapeWindow = Rect.fromLTRB(16.5, 21.4, 83.9, 40.2);

  @override
  void paint(Canvas canvas, Size size) {
    final u = size.width / _bayW;
    final fullRect = Offset.zero & size;
    final outerR = Radius.circular(3.6 * u);
    final rim = 1.6 * u;

    // 仓门外围微妙抬升投影与 CNC 倒角金属外框
    canvas.drawRRect(
      RRect.fromRectAndRadius(fullRect.shift(Offset(0, 0.9 * u)), outerR),
      Paint()..color = Colors.black.withValues(alpha: 0.65),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(fullRect, outerR),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: [0.0, 0.14, 0.86, 1.0],
          colors: [
            Color(0xFF494F5C),
            Color(0xFF23262E),
            Color(0xFF15171C),
            Color(0xFF383D47),
          ],
        ).createShader(fullRect),
    );

    final innerRect = fullRect.deflate(rim);
    final innerR = RRect.fromRectAndRadius(innerRect, Radius.circular(2.4 * u));

    // 磁带仓深色内腔底板
    canvas.drawRRect(innerR, Paint()..color = const Color(0xFF0A0B0E));

    canvas.save();
    canvas.clipRRect(innerR);

    // 仓腔背景机械背板细纹与播放时柔和暖钨丝漫射光
    if (backlit) {
      canvas.drawRect(
        innerRect,
        Paint()
          ..shader = RadialGradient(
            center: const Alignment(0, -0.05),
            radius: 0.72,
            colors: [
              WalkmanColors.amberGlow.withValues(alpha: 0.14),
              Colors.transparent,
            ],
          ).createShader(innerRect),
      );
    }

    // 换带入仓 / 弹仓微动位移
    final slideY = (insertProgress * -22.0 - popProgress * 5.0) * u;
    canvas.translate(_offsetX * u, _offsetY * u + slideY);

    _drawCassetteShell(canvas, u);
    _drawLabel(canvas, u);
    _drawCenterWindow(canvas, u);
    _drawHeadBridge(canvas, u);
    _drawShellScrews(canvas, u);

    canvas.restore();

    // 仓门顶部内阴影（营造真实深凹仓门空间）
    canvas.save();
    canvas.clipRRect(innerR);
    canvas.drawRect(
      Rect.fromLTWH(innerRect.left, innerRect.top, innerRect.width, 5.0 * u),
      Paint()
        ..shader =
            LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.black.withValues(alpha: 0.68),
                Colors.transparent,
              ],
            ).createShader(
              Rect.fromLTWH(
                innerRect.left,
                innerRect.top,
                innerRect.width,
                5.0 * u,
              ),
            ),
    );

    // 烟熏亚克力玻璃斜向光泽与边缘反光
    canvas.drawRect(
      innerRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          stops: const [0.0, 0.20, 0.36, 0.55, 1.0],
          colors: [
            Colors.white.withValues(alpha: 0.12),
            Colors.white.withValues(alpha: 0.04),
            Colors.transparent,
            Colors.transparent,
            Colors.black.withValues(alpha: 0.22),
          ],
        ).createShader(innerRect),
    );
    // 顶部玻璃切面细高光
    canvas.drawLine(
      Offset(innerRect.left + 2.5 * u, innerRect.top + 0.5 * u),
      Offset(innerRect.right - 2.5 * u, innerRect.top + 0.5 * u),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.14)
        ..strokeWidth = math.max(0.6, 0.3 * u),
    );
    canvas.restore();

    // 仓门内框暗边
    canvas.drawRRect(
      innerR,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.9, 0.45 * u)
        ..color = Colors.black.withValues(alpha: 0.8),
    );
  }

  void _drawCassetteShell(Canvas canvas, double u) {
    final shellRect = Rect.fromLTWH(0, 0, _shellW * u, _shellH * u);
    final shellR = RRect.fromRectAndRadius(shellRect, Radius.circular(2.6 * u));

    // 磁带壳落在仓腔上的贴边阴影
    canvas.drawRRect(
      shellR.shift(Offset(0, 0.9 * u)),
      Paint()..color = Colors.black.withValues(alpha: 0.65),
    );

    // 深色磨砂烟熏磁带壳本体
    final hi = Color.lerp(shellColor, Colors.white, 0.10)!;
    final lo = Color.lerp(shellColor, Colors.black, 0.36)!;
    canvas.drawRRect(
      shellR,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const [0.0, 0.16, 0.84, 1.0],
          colors: [hi, shellColor, Color.lerp(shellColor, lo, 0.55)!, lo],
        ).createShader(shellRect),
    );

    // 注塑壳体凹陷阶梯边框线
    canvas.drawRRect(
      shellR.deflate(1.6 * u),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.6, 0.32 * u)
        ..color = Colors.white.withValues(alpha: 0.06),
    );
    canvas.drawRRect(
      shellR.deflate(0.35 * u),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.7, 0.35 * u)
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: 0.22),
            Colors.black.withValues(alpha: 0.55),
          ],
        ).createShader(shellRect),
    );

    // 壳体左上/右上防误擦写识别槽
    final notchPaint = Paint()..color = const Color(0xFF0A0B0E);
    canvas.drawRect(Rect.fromLTWH(10.0 * u, 0, 5.2 * u, 1.6 * u), notchPaint);
    canvas.drawRect(
      Rect.fromLTWH((_shellW - 15.2) * u, 0, 5.2 * u, 1.6 * u),
      notchPaint,
    );
  }

  void _drawLabel(Canvas canvas, double u) {
    final labelRect = Rect.fromLTRB(7.6 * u, 6.2 * u, 92.8 * u, 46.2 * u);
    final labelR = RRect.fromRectAndRadius(labelRect, Radius.circular(1.8 * u));

    // 纸质标签贴边微影
    canvas.drawRRect(
      labelR.shift(Offset(0, 0.35 * u)),
      Paint()..color = Colors.black.withValues(alpha: 0.35),
    );
    canvas.drawRRect(
      labelR,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFF3ECDC), WalkmanColors.paper, Color(0xFFE3D8C2)],
        ).createShader(labelRect),
    );

    canvas.save();
    canvas.clipRRect(labelR);

    // 顶部经典单色装饰条 + 细双线（克制的工业印刷感）
    canvas.drawRect(
      Rect.fromLTWH(labelRect.left, labelRect.top, labelRect.width, 2.0 * u),
      Paint()..color = accentColor,
    );
    canvas.drawLine(
      Offset(labelRect.left, labelRect.top + 2.7 * u),
      Offset(labelRect.right, labelRect.top + 2.7 * u),
      Paint()
        ..color = WalkmanColors.ink.withValues(alpha: 0.22)
        ..strokeWidth = math.max(0.5, 0.25 * u),
    );

    // 档案信签横格线
    final linePaint = Paint()
      ..color = WalkmanColors.paperLine.withValues(alpha: 0.65)
      ..strokeWidth = math.max(0.5, 0.22 * u);
    for (final yMm in [14.4, 18.8, 42.4]) {
      canvas.drawLine(
        Offset(labelRect.left + 2.2 * u, yMm * u),
        Offset(labelRect.right - 2.2 * u, yMm * u),
        linePaint,
      );
    }

    // 左侧专辑封面贴纸
    double textLeftMm = 10.6;
    if (coverImage != null) {
      final artRect = Rect.fromLTWH(10.2 * u, 10.4 * u, 8.2 * u, 8.2 * u);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          artRect.shift(Offset(0, 0.35 * u)),
          Radius.circular(0.7 * u),
        ),
        Paint()..color = Colors.black.withValues(alpha: 0.25),
      );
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
      canvas.drawRRect(
        RRect.fromRectAndRadius(artRect, Radius.circular(0.6 * u)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(0.5, 0.25 * u)
          ..color = WalkmanColors.ink.withValues(alpha: 0.22),
      );
      textLeftMm = 20.4;
    }

    // 右上角线框 SIDE A 标志 + C-90
    final sideBox = Rect.fromLTRB(79.6 * u, 10.4 * u, 89.8 * u, 14.3 * u);
    canvas.drawRRect(
      RRect.fromRectAndRadius(sideBox, Radius.circular(0.6 * u)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.7, 0.35 * u)
        ..color = WalkmanColors.ink.withValues(alpha: 0.72),
    );
    _drawSingleLineText(
      canvas,
      'SIDE A',
      sideBox,
      TextStyle(
        fontFamily: 'monospace',
        fontWeight: FontWeight.w800,
        fontSize: math.max(5.0, 2.05 * u),
        letterSpacing: 0.4,
        color: WalkmanColors.ink,
      ),
      align: TextAlign.center,
    );
    _drawSingleLineText(
      canvas,
      'C-90',
      Rect.fromLTRB(79.6 * u, 15.0 * u, 89.8 * u, 18.4 * u),
      TextStyle(
        fontFamily: 'monospace',
        fontWeight: FontWeight.w800,
        fontSize: math.max(5.0, 2.0 * u),
        color: accentColor,
      ),
      align: TextAlign.center,
    );

    // 曲名与艺人
    final displayTitle = title.trim().isEmpty
        ? 'LEKIS MASTER TAPE'
        : title.trim();
    _drawSingleLineText(
      canvas,
      displayTitle,
      Rect.fromLTRB(textLeftMm * u, 10.2 * u, 77.5 * u, 14.4 * u),
      TextStyle(
        fontFamily: labelFontFamily,
        fontFamilyFallback: labelFontFallback,
        fontWeight: FontWeight.w700,
        fontSize: math.max(6.8, 2.85 * u),
        color: WalkmanColors.ink,
      ),
    );
    if (artist.trim().isNotEmpty) {
      _drawSingleLineText(
        canvas,
        artist.trim(),
        Rect.fromLTRB(textLeftMm * u, 14.8 * u, 77.5 * u, 18.6 * u),
        TextStyle(
          fontFamily: labelFontFamily,
          fontFamilyFallback: labelFontFallback,
          fontWeight: FontWeight.w500,
          fontSize: math.max(5.5, 2.15 * u),
          color: WalkmanColors.ink.withValues(alpha: 0.72),
        ),
      );
    }

    // 底部专业磁带规格印刷
    _drawSingleLineText(
      canvas,
      'TYPE II · HIGH BIAS CrO2 · 70µs EQ',
      Rect.fromLTRB(10.0 * u, 42.6 * u, 90.4 * u, 45.6 * u),
      TextStyle(
        fontFamily: 'monospace',
        fontWeight: FontWeight.w700,
        fontSize: math.max(4.8, 1.65 * u),
        letterSpacing: 0.8,
        color: WalkmanColors.ink.withValues(alpha: 0.62),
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
    final winR = RRect.fromRectAndRadius(winRect, Radius.circular(9.4 * u));

    // 深色内凹视窗底腔
    canvas.drawRRect(winR, Paint()..color = const Color(0xFF0E0E11));

    canvas.save();
    canvas.clipRRect(winR);

    // 播放时视窗内部柔和的暖色导光
    if (backlit) {
      canvas.drawRect(
        winRect,
        Paint()
          ..shader = RadialGradient(
            center: Alignment.center,
            radius: 0.75,
            colors: [
              WalkmanColors.amberGlow.withValues(alpha: 0.16),
              Colors.transparent,
            ],
          ).createShader(winRect),
      );
    }

    // 左右两卷棕褐色磁带盘（面积守恒真实半径）
    _drawTapePack(canvas, _hubL * u, reels.leftRadius * u, u);
    _drawTapePack(canvas, _hubR * u, reels.rightRadius * u, u);

    // 旋转卷轴轮毂（含快进/快退动态模糊残影）
    _drawReelHub(canvas, _hubL * u, reels.leftAngle, reels.leftDelta, u);
    _drawReelHub(canvas, _hubR * u, reels.rightAngle, reels.rightDelta, u);

    // 中央带量刻度桥（半透明烟熏桥 + 精密刻度线）
    final bridgeRect = Rect.fromLTRB(39.4 * u, 24.4 * u, 61.0 * u, 37.2 * u);
    canvas.drawRRect(
      RRect.fromRectAndRadius(bridgeRect, Radius.circular(1.4 * u)),
      Paint()..color = const Color(0xFF101116).withValues(alpha: 0.62),
    );
    final tickPaint = Paint()
      ..color = const Color(0xFFD8DCE3).withValues(alpha: 0.55)
      ..strokeWidth = math.max(0.55, 0.24 * u);
    for (int i = 0; i <= 10; i++) {
      final x = (41.4 + i * 1.76) * u;
      final tall = i % 5 == 0;
      canvas.drawLine(
        Offset(x, (tall ? 26.8 : 28.4) * u),
        Offset(x, 31.0 * u),
        tickPaint,
      );
    }
    _drawSingleLineText(
      canvas,
      '0      50      100',
      Rect.fromLTRB(39.8 * u, 32.0 * u, 60.6 * u, 35.8 * u),
      TextStyle(
        fontFamily: 'monospace',
        fontWeight: FontWeight.w700,
        fontSize: math.max(4.5, 1.55 * u),
        color: const Color(0xFFD8DCE3).withValues(alpha: 0.52),
      ),
      align: TextAlign.center,
    );

    canvas.restore();

    // 视窗内凹边缘立体高光与暗边
    canvas.drawRRect(
      winR,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.9, 0.45 * u)
        ..color = Colors.black.withValues(alpha: 0.85),
    );
    canvas.drawRRect(
      winR.inflate(0.35 * u),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.5, 0.25 * u)
        ..color = Colors.white.withValues(alpha: 0.14),
    );
  }

  /// 磁带壳底部经典的梯形磁头窗、导带柱孔与棕褐色磁带走带通路。
  void _drawHeadBridge(Canvas canvas, double u) {
    final trap = Path()
      ..moveTo(15.2 * u, _shellH * u)
      ..lineTo(18.6 * u, 49.4 * u)
      ..lineTo(81.8 * u, 49.4 * u)
      ..lineTo(85.2 * u, _shellH * u)
      ..close();

    final bridgeHi = Color.lerp(shellColor, Colors.white, 0.08)!;
    final bridgeLo = Color.lerp(shellColor, Colors.black, 0.34)!;
    canvas.drawPath(
      trap,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [bridgeHi, bridgeLo],
        ).createShader(Rect.fromLTRB(15 * u, 49 * u, 85 * u, _shellH * u)),
    );
    canvas.drawPath(
      trap,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.7, 0.35 * u)
        ..color = Colors.white.withValues(alpha: 0.16),
    );

    // 底部中心磁头窗口与穿过其中的棕褐色磁带条
    final headSlot = RRect.fromRectAndRadius(
      Rect.fromLTRB(42.5 * u, 57.6 * u, 57.9 * u, 63.2 * u),
      Radius.circular(0.8 * u),
    );
    canvas.drawRRect(headSlot, Paint()..color = const Color(0xFF0A0A0D));
    // 磁带走带条
    canvas.drawRect(
      Rect.fromLTRB(43.2 * u, 59.4 * u, 57.2 * u, 61.8 * u),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF28170E), Color(0xFF5A3924), Color(0xFF26150C)],
        ).createShader(Rect.fromLTRB(43.2 * u, 59.4 * u, 57.2 * u, 61.8 * u)),
    );
    // 铜色压带弹片微光
    canvas.drawRect(
      Rect.fromLTRB(48.2 * u, 58.2 * u, 52.2 * u, 59.3 * u),
      Paint()..color = const Color(0xFFB58A4A).withValues(alpha: 0.72),
    );

    // 左右主导轴孔与定位销孔（经典磁带结构特征）
    void drawHole(Offset center, double r) {
      canvas.drawCircle(center, r, Paint()..color = const Color(0xFF090A0D));
      canvas.drawCircle(
        center,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(0.5, 0.28 * u)
          ..color = Colors.white.withValues(alpha: 0.14),
      );
    }

    drawHole(Offset(25.8 * u, 56.8 * u), 2.1 * u);
    drawHole(Offset(74.6 * u, 56.8 * u), 2.1 * u);
    drawHole(Offset(34.6 * u, 58.4 * u), 1.45 * u);
    drawHole(Offset(65.8 * u, 58.4 * u), 1.45 * u);
  }

  void _drawShellScrews(Canvas canvas, double u) {
    final r = 1.65 * u;
    for (final p in [
      Offset(4.2 * u, 4.2 * u),
      Offset((_shellW - 4.2) * u, 4.2 * u),
      Offset(4.2 * u, (_shellH - 4.2) * u),
      Offset((_shellW - 4.2) * u, (_shellH - 4.2) * u),
      Offset((_shellW / 2) * u, 53.6 * u),
    ]) {
      _drawScrew(canvas, p, r);
    }
  }

  void _drawTapePack(Canvas canvas, Offset center, double radius, double u) {
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = const RadialGradient(
          colors: [
            Color(0xFF23140B),
            WalkmanColors.tape,
            Color(0xFF583823),
            Color(0xFF22130A),
          ],
          stops: [0.38, 0.62, 0.84, 1.0],
        ).createShader(Rect.fromCircle(center: center, radius: radius)),
    );
    // 细腻同心绕带光泽环
    final ringPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(0.45, 0.20 * u)
      ..color = Colors.white.withValues(alpha: 0.08);
    for (
      double r = ReelMotion.hubRadiusMm * u + 1.3 * u;
      r < radius - 0.7 * u;
      r += 2.0 * u
    ) {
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
    // 象牙白精密卡带轮盘外缘
    canvas.drawCircle(
      center,
      hubR,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-0.25, -0.25),
          colors: [Color(0xFFF2EDE2), Color(0xFFC8C2B5)],
        ).createShader(Rect.fromCircle(center: center, radius: hubR)),
    );
    canvas.drawCircle(
      center,
      hubR * 0.84,
      Paint()..color = const Color(0xFF15161A),
    );

    // 根据角速度绘制 1~3 层运动模糊残影
    final blurCount = (deltaDeg.abs() / 12.0).floor().clamp(0, 3);
    for (int b = blurCount; b >= 0; b--) {
      final a =
          (angleDeg - deltaDeg * (b / (blurCount + 1.0))) * math.pi / 180.0;
      final alpha = b == 0 ? 1.0 : 0.28 / (b + 0.5);
      _drawHubSpokes(canvas, center, hubR, a, alpha, u);
    }

    // 中心金属驱动轴与齿圈
    canvas.drawCircle(
      center,
      hubR * 0.44,
      Paint()..color = const Color(0xFF0E0F12),
    );
    canvas.drawCircle(
      center,
      hubR * 0.44,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.7, 0.35 * u)
        ..color = const Color(0xFF838894),
    );
    canvas.drawCircle(
      center,
      hubR * 0.16,
      Paint()..color = const Color(0xFF565B66),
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
      ..color = const Color(0xFFEBE6DC).withValues(alpha: alpha)
      ..strokeWidth = math.max(1.2, 1.3 * u)
      ..strokeCap = StrokeCap.butt;
    final notchPaint = Paint()
      ..color = const Color(0xFFF5F1E8).withValues(alpha: alpha)
      ..strokeWidth = math.max(0.95, 0.85 * u)
      ..strokeCap = StrokeCap.round;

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
      old.backlit != backlit ||
      old.insertProgress != insertProgress ||
      old.popProgress != popProgress;
}
