// 复古高保真磁带组件：烟熏半透明聚碳酸酯外壳 + 四角十字螺丝 + 经典纸质封面贴纸 +
// 玻璃反光带仓 + 随进度动态消长的氧化铁磁带卷盘与磁带丝带 + 六齿棘轮卷轴。
// 减少动态设置开启时不跑旋转动画，节省电量。

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// 复古磁带组件：烟熏半透明月夜外壳 + 专辑封面贴纸 + 随进度消长的双旋转卷轴与磁带通路。
class CassetteArtwork extends StatefulWidget {
  const CassetteArtwork({
    super.key,
    required this.cover,
    required this.title,
    required this.isPlaying,
    required this.progress,
    required this.reducedMotion,
    this.accent = const Color(0xFF7C5CFF),
  });

  final Widget cover;
  final String title;
  final bool isPlaying;
  final double progress;
  final bool reducedMotion;
  final Color accent;

  static const Key cassetteKey = ValueKey('now-playing.style.cassette');

  @override
  State<CassetteArtwork> createState() => _CassetteArtworkState();
}

class _CassetteArtworkState extends State<CassetteArtwork>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spin = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 5),
  );

  @override
  void initState() {
    super.initState();
    _syncSpin();
  }

  @override
  void didUpdateWidget(covariant CassetteArtwork oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isPlaying != widget.isPlaying ||
        oldWidget.reducedMotion != widget.reducedMotion) {
      _syncSpin();
    }
  }

  void _syncSpin() {
    if (widget.isPlaying && !widget.reducedMotion) {
      if (!_spin.isAnimating) _spin.repeat();
    } else {
      _spin.stop();
    }
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      key: CassetteArtwork.cassetteKey,
      builder: (context, constraints) {
        // 严格保持标准磁带 1.56 : 1 宽高比，避免在扁宽容器中横向拉伸变形。
        const aspect = 1.56;
        final maxW = constraints.maxWidth * 0.96;
        final maxH = constraints.maxHeight * 0.78;
        final h = math.min(maxH, maxW / aspect);
        final w = h * aspect;
        if (w < 40 || h < 26) return const SizedBox.shrink();

        final radius = (h * 0.085).clamp(6.0, 20.0);
        final p = widget.progress.clamp(0.0, 1.0);
        final showMicroSpec = w >= 250;

        return Center(
          child: Container(
            width: w,
            height: h,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(radius),
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xFF2C2C3A),
                  Color(0xFF1A1A24),
                  Color(0xFF121219),
                ],
                stops: [0.0, 0.52, 1.0],
              ),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.22),
                width: 1.3,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.52),
                  blurRadius: h * 0.16,
                  offset: Offset(0, h * 0.065),
                ),
                BoxShadow(
                  color: widget.accent.withValues(alpha: 0.14),
                  blurRadius: h * 0.22,
                  spreadRadius: -h * 0.04,
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(radius - 0.8),
              child: Stack(
                children: [
                  // 1. 烟熏外壳微斜光与四角十字精密螺丝
                  Positioned.fill(
                    child: IgnorePointer(
                      child: CustomPaint(
                        painter: _CassetteShellPainter(radius: radius),
                      ),
                    ),
                  ),

                  // 2. 经典纸质封面标签贴纸区域
                  Positioned(
                    left: w * 0.065,
                    right: w * 0.065,
                    top: h * 0.088,
                    bottom: h * 0.245,
                    child: Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(radius * 0.55),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.20),
                          width: 0.9,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.36),
                            blurRadius: 4,
                            offset: const Offset(0, 1.5),
                          ),
                        ],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(radius * 0.50),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            Opacity(opacity: 0.88, child: widget.cover),
                            // 哑光纸质与可读性渐变遮罩
                            DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    const Color(0xFF101018)
                                        .withValues(alpha: 0.72),
                                    const Color(0xFF101018)
                                        .withValues(alpha: 0.22),
                                    const Color(0xFF101018)
                                        .withValues(alpha: 0.68),
                                  ],
                                  stops: const [0.0, 0.45, 1.0],
                                ),
                              ),
                            ),
                            // 顶部手写横线与 Side A / 曲目标题 / CrO2 标识
                            Positioned(
                              left: w * 0.038,
                              right: w * 0.038,
                              top: h * 0.036,
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Row(
                                    children: [
                                      Container(
                                        padding: EdgeInsets.symmetric(
                                          horizontal: (w * 0.018).clamp(
                                            4.0,
                                            7.0,
                                          ),
                                          vertical: 1.5,
                                        ),
                                        decoration: BoxDecoration(
                                          color: widget.accent.withValues(
                                            alpha: 0.92,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            3.5,
                                          ),
                                        ),
                                        child: Text(
                                          'A',
                                          textScaler: TextScaler.noScaling,
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontSize: (h * 0.052).clamp(
                                              8.0,
                                              11.0,
                                            ),
                                            fontWeight: FontWeight.w800,
                                            height: 1.05,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 7),
                                      Expanded(
                                        child: Text(
                                          widget.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: Colors.white.withValues(
                                              alpha: 0.95,
                                            ),
                                            fontSize: (h * 0.062).clamp(
                                              9.5,
                                              14.5,
                                            ),
                                            fontWeight: FontWeight.w600,
                                            letterSpacing: 0.15,
                                            height: 1.1,
                                          ),
                                        ),
                                      ),
                                      if (showMicroSpec) ...[
                                        const SizedBox(width: 6),
                                        Text(
                                          'C-90',
                                          textScaler: TextScaler.noScaling,
                                          style: TextStyle(
                                            color: Colors.white.withValues(
                                              alpha: 0.62,
                                            ),
                                            fontSize: (h * 0.042).clamp(
                                              7.5,
                                              10.0,
                                            ),
                                            fontWeight: FontWeight.w700,
                                            letterSpacing: 0.9,
                                            fontFeatures: const [
                                              FontFeature.tabularFigures(),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                  SizedBox(height: (h * 0.022).clamp(2.5, 5.0)),
                                  Container(
                                    height: 0.7,
                                    color: Colors.white.withValues(alpha: 0.24),
                                  ),
                                ],
                              ),
                            ),

                            // 中央内凹透明带仓 + 双卷轴 + 氧化铁磁带丝带
                            Align(
                              alignment: const Alignment(0, 0.16),
                              child: Container(
                                width: w * 0.66,
                                height: h * 0.32,
                                decoration: BoxDecoration(
                                  color: const Color(0xFF0A0A10)
                                      .withValues(alpha: 0.88),
                                  borderRadius: BorderRadius.circular(h * 0.16),
                                  border: Border.all(
                                    color: Colors.white.withValues(alpha: 0.24),
                                    width: 1.0,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withValues(
                                        alpha: 0.55,
                                      ),
                                      blurRadius: 6,
                                      offset: const Offset(0, 1.5),
                                    ),
                                  ],
                                ),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(
                                    h * 0.155,
                                  ),
                                  child: RepaintBoundary(
                                    child: AnimatedBuilder(
                                      animation: _spin,
                                      builder: (context, _) => CustomPaint(
                                        painter: _CassetteReelsPainter(
                                          angle: _spin.value * math.pi * 2,
                                          progress: p,
                                          accent: widget.accent,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),

                            // 贴纸底沿微印高偏压标识
                            if (showMicroSpec)
                              Positioned(
                                left: w * 0.045,
                                right: w * 0.045,
                                bottom: h * 0.022,
                                child: Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        'HIGH BIAS · CrO₂',
                                        textScaler: TextScaler.noScaling,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: Colors.white.withValues(
                                            alpha: 0.56,
                                          ),
                                          fontSize: (h * 0.036).clamp(6.8, 8.8),
                                          fontWeight: FontWeight.w700,
                                          letterSpacing: 0.9,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Flexible(
                                      child: Text(
                                        'LEKIS AUDIO',
                                        textScaler: TextScaler.noScaling,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        textAlign: TextAlign.end,
                                        style: TextStyle(
                                          color: Colors.white.withValues(
                                            alpha: 0.56,
                                          ),
                                          fontSize: (h * 0.036).clamp(6.8, 8.8),
                                          fontWeight: FontWeight.w700,
                                          letterSpacing: 0.9,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),

                  // 3. 底部梯形磁头读写桥（带压带海绵垫、双导轮孔与方定位孔）
                  Positioned(
                    left: w * 0.145,
                    right: w * 0.145,
                    bottom: 0,
                    height: h * 0.195,
                    child: CustomPaint(
                      painter: _CassetteBridgePainter(accent: widget.accent),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// 磁带外壳微斜高光、立体内倒角与四角十字螺丝。
class _CassetteShellPainter extends CustomPainter {
  const _CassetteShellPainter({required this.radius});

  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    // 左上至右下的半透明聚碳酸酯扫光
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: 0.10),
            Colors.transparent,
            Colors.white.withValues(alpha: 0.05),
            Colors.black.withValues(alpha: 0.24),
          ],
          stops: const [0.0, 0.30, 0.54, 1.0],
        ).createShader(rect),
    );

    // 顶部细亮倒角边
    canvas.drawLine(
      Offset(radius, 1.0),
      Offset(size.width - radius, 1.0),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.26)
        ..strokeWidth = 1.0,
    );

    // 四角精密十字螺丝
    final screwR = (size.height * 0.028).clamp(3.0, 5.5);
    final insetX = size.width * 0.038;
    final insetY = size.height * 0.062;
    final corners = [
      Offset(insetX, insetY),
      Offset(size.width - insetX, insetY),
      Offset(insetX, size.height - insetY),
      Offset(size.width - insetX, size.height - insetY),
    ];
    for (final c in corners) {
      _drawScrew(canvas, c, screwR);
    }
  }

  void _drawScrew(Canvas canvas, Offset c, double r) {
    canvas.drawCircle(
      c,
      r * 1.15,
      Paint()..color = Colors.black.withValues(alpha: 0.55),
    );
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.35, -0.35),
          colors: [
            const Color(0xFF7B7F8E),
            const Color(0xFF3E404C),
            const Color(0xFF20212A),
          ],
        ).createShader(Rect.fromCircle(center: c, radius: r)),
    );
    final slot = Paint()
      ..color = const Color(0xFF14151B)
      ..strokeWidth = (r * 0.34).clamp(0.8, 1.5)
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(c.dx - r * 0.52, c.dy),
      Offset(c.dx + r * 0.52, c.dy),
      slot,
    );
    canvas.drawLine(
      Offset(c.dx, c.dy - r * 0.52),
      Offset(c.dx, c.dy + r * 0.52),
      slot,
    );
  }

  @override
  bool shouldRepaint(_CassetteShellPainter old) => old.radius != radius;
}

/// 底部梯形读写桥（压带毡垫 + 双导轮圆孔 + 双定位方孔）。
class _CassetteBridgePainter extends CustomPainter {
  const _CassetteBridgePainter({required this.accent});

  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final slant = w * 0.055;
    final path = Path()
      ..moveTo(slant, 0)
      ..lineTo(w - slant, 0)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();

    canvas.drawPath(
      path,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF1E1E28), Color(0xFF101016)],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = Colors.white.withValues(alpha: 0.16),
    );

    // 左右外侧圆孔（主驱动轴定位孔）
    final outerR = (h * 0.24).clamp(3.2, 8.0);
    final innerR = (h * 0.17).clamp(2.4, 5.8);
    _drawHole(canvas, Offset(w * 0.17, h * 0.54), outerR);
    _drawHole(canvas, Offset(w * 0.83, h * 0.54), outerR);
    _drawHole(canvas, Offset(w * 0.34, h * 0.62), innerR);
    _drawHole(canvas, Offset(w * 0.66, h * 0.62), innerR);

    // 中央压带铜片与微弱反光
    final padW = w * 0.11;
    final padH = h * 0.26;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(w * 0.5, h * 0.72),
          width: padW,
          height: padH,
        ),
        const Radius.circular(1.5),
      ),
      Paint()..color = const Color(0xFF4A3B2E).withValues(alpha: 0.85),
    );
    // 顶沿一缕细微高光
    canvas.drawLine(
      Offset(slant + 2, 0.8),
      Offset(w - slant - 2, 0.8),
      Paint()
        ..color = accent.withValues(alpha: 0.22)
        ..strokeWidth = 1.0,
    );
  }

  void _drawHole(Canvas canvas, Offset center, double r) {
    canvas.drawCircle(
      center,
      r,
      Paint()..color = Colors.black.withValues(alpha: 0.78),
    );
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9
        ..color = Colors.white.withValues(alpha: 0.18),
    );
  }

  @override
  bool shouldRepaint(_CassetteBridgePainter old) => old.accent != accent;
}

class _CassetteReelsPainter extends CustomPainter {
  const _CassetteReelsPainter({
    required this.angle,
    required this.progress,
    required this.accent,
  });

  final double angle;
  final double progress;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final cy = size.height / 2;
    final leftCenter = Offset(size.width * 0.23, cy);
    final rightCenter = Offset(size.width * 0.77, cy);
    final hubR = size.height * 0.285;
    final maxTapeR = size.height * 0.455;

    // 左卷随播放变薄，右卷随播放变厚
    final leftTapeR = hubR + (maxTapeR - hubR) * (1.0 - progress * 0.76);
    final rightTapeR = hubR + (maxTapeR - hubR) * (0.24 + progress * 0.76);

    // 底部穿梭在左右两盘之间的磁带丝带
    final ribbonPaint = Paint()
      ..color = const Color(0xFF2D221D)
      ..strokeWidth = math.max(1.8, size.height * 0.04)
      ..style = PaintingStyle.stroke;
    final tapeRibbon = Path()
      ..moveTo(leftCenter.dx, leftCenter.dy + leftTapeR * 0.88)
      ..quadraticBezierTo(
        size.width * 0.5,
        size.height * 0.96,
        rightCenter.dx,
        rightCenter.dy + rightTapeR * 0.88,
      );
    canvas.drawPath(tapeRibbon, ribbonPaint);

    // 氧化铁磁带卷盘（带同心纹理光泽）
    _drawTapePack(canvas, leftCenter, leftTapeR);
    _drawTapePack(canvas, rightCenter, rightTapeR);

    // 中央透明观察窗刻度线与进度指示
    final gaugeW = size.width * 0.24;
    final gaugeLeft = (size.width - gaugeW) / 2;
    final tickPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.24)
      ..strokeWidth = 0.9;
    for (var i = 0; i <= 8; i++) {
      final x = gaugeLeft + gaugeW * (i / 8);
      final major = i % 4 == 0;
      final th = major ? size.height * 0.13 : size.height * 0.07;
      canvas.drawLine(
        Offset(x, cy - size.height * 0.22),
        Offset(x, cy - size.height * 0.22 + th),
        tickPaint,
      );
    }

    final barRect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(size.width * 0.5, cy + size.height * 0.08),
        width: gaugeW,
        height: math.max(3.2, size.height * 0.065),
      ),
      const Radius.circular(2),
    );
    canvas.drawRRect(
      barRect,
      Paint()..color = Colors.white.withValues(alpha: 0.15),
    );
    if (progress > 0.005) {
      final fillRect = RRect.fromRectAndRadius(
        Rect.fromLTWH(
          barRect.left,
          barRect.top,
          barRect.width * progress,
          barRect.height,
        ),
        const Radius.circular(2),
      );
      canvas.drawRRect(fillRect, Paint()..color = accent);
    }

    _drawHub(canvas, leftCenter, hubR, angle);
    _drawHub(canvas, rightCenter, hubR, angle);

    // 透明玻璃窗斜向反光扫光
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = LinearGradient(
          begin: const Alignment(-0.9, -1.0),
          end: const Alignment(0.7, 1.0),
          colors: [
            Colors.white.withValues(alpha: 0.11),
            Colors.transparent,
            Colors.white.withValues(alpha: 0.06),
            Colors.transparent,
          ],
          stops: const [0.0, 0.28, 0.44, 0.68],
        ).createShader(Offset.zero & size),
    );
  }

  void _drawTapePack(Canvas canvas, Offset center, double radius) {
    final rect = Rect.fromCircle(center: center, radius: radius);
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = RadialGradient(
          colors: const [
            Color(0xFF1F1714),
            Color(0xFF3E2F29),
            Color(0xFF281E1A),
            Color(0xFF473630),
            Color(0xFF1D1512),
          ],
          stops: const [0.48, 0.66, 0.78, 0.90, 1.0],
        ).createShader(rect),
    );
    // 外沿微弱反光圈
    canvas.drawCircle(
      center,
      radius - 0.5,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8
        ..color = Colors.white.withValues(alpha: 0.10),
    );
  }

  void _drawHub(Canvas canvas, Offset center, double radius, double angle) {
    // 卷轴外圈白壳 + 接触阴影
    canvas.drawCircle(
      center + const Offset(0, 1.0),
      radius * 1.04,
      Paint()..color = Colors.black.withValues(alpha: 0.48),
    );
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.25, -0.25),
          colors: const [Color(0xFFF6F7FB), Color(0xFFD5DAE6)],
        ).createShader(Rect.fromCircle(center: center, radius: radius)),
    );
    // 中心深孔
    canvas.drawCircle(
      center,
      radius * 0.60,
      Paint()..color = const Color(0xFF12121A),
    );
    // 6 齿棘轮
    final toothPaint = Paint()
      ..color = const Color(0xFFF0F2F8)
      ..strokeWidth = (radius * 0.14).clamp(1.6, 2.6)
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 6; i++) {
      final a = angle + i * (math.pi / 3);
      final p1 = Offset(
        center.dx + math.cos(a) * radius * 0.42,
        center.dy + math.sin(a) * radius * 0.42,
      );
      final p2 = Offset(
        center.dx + math.cos(a) * radius * 0.72,
        center.dy + math.sin(a) * radius * 0.72,
      );
      canvas.drawLine(p1, p2, toothPaint);
    }
  }

  @override
  bool shouldRepaint(_CassetteReelsPainter old) =>
      old.angle != angle || old.progress != progress || old.accent != accent;
}
