// 正在播放页可选复古载体样式：高拟真黑胶唱机（精密阳极氧化底座 + 银铝三排频闪转盘 +
// BlendMode.colorDodge 双色温各向异性蝴蝶高光 + 36.5% 真实 LP 纸标 + 电机惯性 + S 型配重唱臂）
// 与复古磁带（双卷轴 + 进度带轮）。
//
// 暂停时依靠转盘惯性平滑滑行停转并抬起唱臂归位卡扣；减少动态设置开启时不跑旋转 Ticker，节省电量。

import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

/// 高拟真黑胶唱机组件：
/// * 底层：阳极氧化哑光黑金属唱机底座（Plinth），带左下角暖橙 33⅓ 频闪指示灯与右侧唱臂停放卡扣；
/// * 转盘：机加工银铝斜边转盘与三排 Technics 风格旋转频闪点，受频闪灯暖橙光映照；
/// * 唱片：深邃漆黑 PVC 密纹 + 真实曲间静音黑带 + `BlendMode.colorDodge` 世界空间双色温蝴蝶高光 +
///   36.5% 真实比例双压痕纸标 + 拉丝不锈钢中轴；
/// * 唱臂：静止多级万向底座 + S 型不锈钢管身、配重锤与阳极黑唱头，随曲目进度平滑寻道。
class VinylRecordArtwork extends StatefulWidget {
  const VinylRecordArtwork({
    super.key,
    required this.cover,
    required this.isPlaying,
    required this.reducedMotion,
    this.accent = const Color(0xFF7C5CFF),
    this.progress = 0.0,
  });

  final Widget cover;
  final bool isPlaying;
  final bool reducedMotion;
  final Color accent;

  /// 当前曲目播放进度（0..1），用于驱动唱臂随播放从外圈沟槽微幅向内圈移动。
  final double progress;

  static const Key vinylKey = ValueKey('now-playing.style.vinyl');

  @override
  State<VinylRecordArtwork> createState() => _VinylRecordArtworkState();
}

class _VinylRecordArtworkState extends State<VinylRecordArtwork>
    with SingleTickerProviderStateMixin {
  /// 目标角速度（约 18 RPM，约 3.49 秒/圈），兼顾真实转速与频闪点视觉流动性。
  static const double _targetOmega = 1.80;

  /// 电机启动时间常数（秒，约 750ms 达到稳态转速）。
  static const double _spinUpTau = 0.26;

  /// 停机惯性滑行时间常数（秒，约 1050ms 优雅停稳）。
  static const double _coastDownTau = 0.36;

  late final Ticker _ticker;
  final ValueNotifier<double> _angle = ValueNotifier<double>(0.0);
  double _omega = 0.0;
  Duration _lastElapsed = Duration.zero;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
    _syncMotor();
  }

  @override
  void didUpdateWidget(covariant VinylRecordArtwork oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isPlaying != widget.isPlaying ||
        oldWidget.reducedMotion != widget.reducedMotion) {
      _syncMotor();
    }
  }

  void _syncMotor() {
    if (widget.reducedMotion) {
      _omega = 0.0;
      _ticker.stop();
      _lastElapsed = Duration.zero;
      return;
    }
    if (widget.isPlaying) {
      if (!_ticker.isActive) {
        _lastElapsed = Duration.zero;
        _ticker.start();
      }
    } else if (_omega <= 0.008) {
      _omega = 0.0;
      _ticker.stop();
      _lastElapsed = Duration.zero;
    }
  }

  void _onTick(Duration elapsed) {
    final dt = _lastElapsed == Duration.zero
        ? 0.016
        : ((elapsed - _lastElapsed).inMicroseconds / 1e6).clamp(0.0, 0.05);
    _lastElapsed = elapsed;

    final target = (widget.isPlaying && !widget.reducedMotion)
        ? _targetOmega
        : 0.0;
    final tau = target > _omega ? _spinUpTau : _coastDownTau;
    _omega += (target - _omega) * (1.0 - math.exp(-dt / tau));

    if (target == 0.0 && _omega < 0.008) {
      _omega = 0.0;
      _ticker.stop();
      _lastElapsed = Duration.zero;
      return;
    }

    _angle.value = (_angle.value + _omega * dt) % (math.pi * 2);
  }

  @override
  void dispose() {
    _ticker.dispose();
    _angle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      key: VinylRecordArtwork.vinylKey,
      builder: (context, constraints) {
        final side = math.min(constraints.maxWidth, constraints.maxHeight);
        if (side <= 0) return const SizedBox.shrink();

        // 转盘整体略微偏左，给右上角万向节唱臂与右侧停放卡扣留出真实唱机布局比例
        final platterCenterX = side * 0.465;
        final platterCenterY = side * 0.505;
        final platterSize = side * 0.84;
        final discSize = platterSize * 0.922;
        final labelSize = discSize * 0.365;
        final spindleSize = math.max(8.5, discSize * 0.044);

        final armWidth = side * 0.31;
        final armHeight = side * 0.68;

        // 播放时唱针落在外圈沟槽并随曲目进度向内移动；暂停时归位右侧停放卡扣。
        final trackProgress = widget.progress.clamp(0.0, 1.0);
        final armAngleRad = widget.isPlaying
            ? (0.27 + trackProgress * 0.19)
            : -0.05;

        return SizedBox.square(
          dimension: side,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              // 1. 精密阳极氧化唱机底座（Plinth）+ 凹槽转盘井 + 暖橙 33⅓ 频闪灯 + 停放卡扣
              Positioned.fill(
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: _TurntablePlinthPainter(
                      platterCenter: Offset(platterCenterX, platterCenterY),
                      platterRadius: platterSize * 0.5,
                      isPlaying: widget.isPlaying,
                      accent: widget.accent,
                    ),
                  ),
                ),
              ),

              // 2. 机加工银铝斜边转盘（静止金属受光底座 + 随转盘同步旋转的三排频闪点）
              Positioned(
                left: platterCenterX - platterSize / 2,
                top: platterCenterY - platterSize / 2,
                width: platterSize,
                height: platterSize,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    RepaintBoundary(
                      child: CustomPaint(
                        size: Size.square(platterSize),
                        painter: _TurntablePlatterBevelPainter(
                          isPlaying: widget.isPlaying,
                        ),
                      ),
                    ),
                    // 旋转的三排 Technics 频闪点（播放时产生真实铝盘转动光点感）
                    ValueListenableBuilder<double>(
                      valueListenable: _angle,
                      builder: (context, angle, child) => Transform.rotate(
                        angle: angle,
                        child: child,
                      ),
                      child: const RepaintBoundary(
                        child: CustomPaint(
                          size: Size.infinite,
                          painter: _PlatterStrobeDotsPainter(),
                        ),
                      ),
                    ),
                    // 频闪灯投射在转盘左下沿的静止暖橙色反光
                    if (widget.isPlaying)
                      const IgnorePointer(
                        child: RepaintBoundary(
                          child: CustomPaint(
                            size: Size.infinite,
                            painter: _PlatterStrobeGlowPainter(),
                          ),
                        ),
                      ),
                  ],
                ),
              ),

              // 3. 深邃漆黑 PVC 唱片本体（静态缓存：漆黑密纹 + 静音黑带 + colorDodge 双色温蝴蝶高光）
              Positioned(
                left: platterCenterX - discSize / 2,
                top: platterCenterY - discSize / 2,
                width: discSize,
                height: discSize,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    // 3a. 黑胶盘面 + colorDodge 蝴蝶高光在独立离屏图层中一次性合成并静态缓存！
                    //     colorDodge 仅提亮高对比密纹脊线，静音分轨带保持深邃漆黑，质感质变！
                    RepaintBoundary(
                      child: CustomPaint(
                        size: Size.square(discSize),
                        painter: _VinylDiscPhotorealPainter(
                          accent: widget.accent,
                        ),
                      ),
                    ),

                    // 3b. 旋转层：极微弱旋转颗粒 + 真实 36.5% 比例双压痕纸质封面标签
                    ValueListenableBuilder<double>(
                      valueListenable: _angle,
                      builder: (context, angle, child) => Transform.rotate(
                        angle: angle,
                        child: child,
                      ),
                      child: SizedBox.square(
                        dimension: discSize,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            const RepaintBoundary(
                              child: CustomPaint(
                                size: Size.infinite,
                                painter: _VinylRotatingGrainPainter(),
                              ),
                            ),
                            Container(
                              width: labelSize,
                              height: labelSize,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.72),
                                    blurRadius: discSize * 0.014,
                                    spreadRadius: 0.6,
                                  ),
                                ],
                              ),
                              child: ClipOval(
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    ColorFiltered(
                                      colorFilter: const ColorFilter.matrix([
                                        1.05, 0, 0, 0, -5,
                                        0, 1.04, 0, 0, -5,
                                        0, 0, 1.00, 0, -3,
                                        0, 0, 0, 1, 0,
                                      ]),
                                      child: widget.cover,
                                    ),
                                    const CustomPaint(
                                      painter: _VinylLabelOverlayPainter(),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                    // 3c. 静止层：覆盖纸标与最外沿的柔和棚拍环境受光（确保纸标光照方向也不随盘转）
                    IgnorePointer(
                      child: RepaintBoundary(
                        child: CustomPaint(
                          size: Size.square(discSize),
                          painter: const _VinylTopCoatPainter(),
                        ),
                      ),
                    ),

                    // 3d. 精密拉丝不锈钢中轴（带轴孔凹陷与右下长投影）
                    IgnorePointer(
                      child: CustomPaint(
                        size: Size.square(spindleSize * 2.1),
                        painter: _SpindlePainter(
                          spindleRadius: spindleSize * 0.5,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // 4. 唱臂总成：右上角静止多级万向底座 + 随进度平滑寻道的 S 型金属唱臂
              Positioned(
                top: side * 0.045,
                right: side * 0.025,
                child: IgnorePointer(
                  child: SizedBox(
                    width: armWidth,
                    height: armHeight,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        const Positioned.fill(
                          child: RepaintBoundary(
                            child: CustomPaint(
                              painter: _TonearmBasePainter(),
                            ),
                          ),
                        ),
                        Positioned.fill(
                          child: TweenAnimationBuilder<double>(
                            tween: Tween<double>(end: armAngleRad),
                            duration: widget.reducedMotion
                                ? Duration.zero
                                : const Duration(milliseconds: 520),
                            curve: Curves.easeOutCubic,
                            builder: (context, angle, _) =>
                                TweenAnimationBuilder<double>(
                                  tween: Tween<double>(
                                    end: widget.isPlaying ? 0.0 : 1.0,
                                  ),
                                  duration: widget.reducedMotion
                                      ? Duration.zero
                                      : const Duration(milliseconds: 360),
                                  curve: Curves.easeOutCubic,
                                  builder: (context, lift, _) => CustomPaint(
                                    painter: _TonearmArmPainter(
                                      angleRad: angle,
                                      lift: lift,
                                      accent: widget.accent,
                                    ),
                                  ),
                                ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// 精密阳极氧化唱机底座（Plinth）：
/// 哑光深钛灰拉丝机身 + 倒角高光 + 凹陷转盘井 + 左下角 Technics 暖橙频闪指示灯 +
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

    // 6. 左下角经典 Technics 风格频闪灯塔（Strobe Pilot Lamp）
    final lampPos = Offset(w * 0.095, h * 0.885);
    final lampR = math.max(5.5, w * 0.025);
    // 金属灯座阴影与外环
    canvas.drawCircle(
      lampPos + const Offset(1.5, 2.5),
      lampR * 1.25,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.65)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
    );
    canvas.drawCircle(
      lampPos,
      lampR * 1.2,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF4B4E5A), Color(0xFF1A1B22)],
        ).createShader(Rect.fromCircle(center: lampPos, radius: lampR * 1.2)),
    );
    if (isPlaying) {
      // 播放时点亮暖橙红频闪光晕（#FF6A45）
      canvas.drawCircle(
        lampPos,
        lampR * 2.8,
        Paint()
          ..shader = RadialGradient(
            colors: [
              const Color(0xFFFF6A45).withValues(alpha: 0.55),
              const Color(0xFFFF4D24).withValues(alpha: 0.16),
              Colors.transparent,
            ],
            stops: const [0.0, 0.45, 1.0],
          ).createShader(Rect.fromCircle(center: lampPos, radius: lampR * 2.8)),
      );
      canvas.drawCircle(
        lampPos,
        lampR * 0.62,
        Paint()..color = const Color(0xFFFF885C),
      );
      canvas.drawCircle(
        lampPos - Offset(lampR * 0.14, lampR * 0.14),
        lampR * 0.26,
        Paint()..color = const Color(0xFFFFE4D6),
      );
    } else {
      canvas.drawCircle(
        lampPos,
        lampR * 0.58,
        Paint()..color = const Color(0xFF3A221C),
      );
    }

    // 7. 左上角微型电源 / 33⅓ 转速指示灯 + 精密方键
    final btnRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.055, h * 0.055, w * 0.075, h * 0.044),
      Radius.circular(w * 0.012),
    );
    canvas.drawRRect(btnRect, Paint()..color = const Color(0xFF121318));
    canvas.drawRRect(
      btnRect.deflate(1.2),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF353844), Color(0xFF1D1F27)],
        ).createShader(btnRect.outerRect),
    );
    final ledCenter = Offset(w * 0.092, h * 0.077);
    canvas.drawCircle(
      ledCenter,
      math.max(1.8, w * 0.007),
      Paint()
        ..color = isPlaying
            ? accent.withValues(alpha: 0.95)
            : Colors.white.withValues(alpha: 0.18),
    );

    // 8. 右侧唱臂停放卡扣（Arm Rest Clip，对应暂停时唱臂归位位置）
    final restPos = Offset(w * 0.892, h * 0.485);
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
      ..addOval(Rect.fromCircle(center: center, radius: radius * 0.375));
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
    final labelRadius = (size.width / 2) * 0.365;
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

/// 复古磁带组件：半透明月夜外壳 + 专辑封面贴纸 + 随进度消长的双旋转卷轴。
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
        final w = constraints.maxWidth * 0.96;
        final h = math.min(constraints.maxHeight * 0.72, w / 1.56);
        final radius = h * 0.09;
        final p = widget.progress.clamp(0.0, 1.0);

        return Center(
          child: Container(
            width: w,
            height: h,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(radius),
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF232330), Color(0xFF14141C)],
              ),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.18),
                width: 1.4,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.46),
                  blurRadius: h * 0.14,
                  offset: Offset(0, h * 0.05),
                ),
              ],
            ),
            child: Stack(
              children: [
                // 封面标签贴纸区域
                Positioned(
                  left: w * 0.06,
                  right: w * 0.06,
                  top: h * 0.09,
                  bottom: h * 0.24,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(radius * 0.6),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Opacity(opacity: 0.85, child: widget.cover),
                        DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Colors.black.withValues(alpha: 0.42),
                                Colors.black.withValues(alpha: 0.18),
                                Colors.black.withValues(alpha: 0.55),
                              ],
                            ),
                          ),
                        ),
                        // 顶部标签文字条
                        Positioned(
                          left: w * 0.04,
                          right: w * 0.04,
                          top: h * 0.04,
                          child: Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: widget.accent.withValues(alpha: 0.85),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: const Text(
                                  'A',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                    height: 1.1,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  widget.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.92),
                                    fontSize: math.max(11, h * 0.065),
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        // 中间透明带仓与双卷轴
                        Center(
                          child: Container(
                            width: w * 0.64,
                            height: h * 0.30,
                            decoration: BoxDecoration(
                              color: const Color(0xFF0B0B10)
                                  .withValues(alpha: 0.84),
                              borderRadius: BorderRadius.circular(h * 0.15),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.22),
                              ),
                            ),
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
                      ],
                    ),
                  ),
                ),
                // 底部磁带梯形读写口
                Positioned(
                  left: w * 0.18,
                  right: w * 0.18,
                  bottom: 0,
                  height: h * 0.18,
                  child: Container(
                    decoration: BoxDecoration(
                      color: const Color(0xFF101017),
                      borderRadius: BorderRadius.vertical(
                        top: Radius.circular(radius * 0.65),
                      ),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.14),
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        _hole(h * 0.055),
                        _hole(h * 0.04),
                        _hole(h * 0.04),
                        _hole(h * 0.055),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _hole(double size) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: Colors.black.withValues(alpha: 0.72),
      border: Border.all(color: Colors.white.withValues(alpha: 0.15)),
    ),
  );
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
    final leftCenter = Offset(size.width * 0.25, cy);
    final rightCenter = Offset(size.width * 0.75, cy);
    final hubR = size.height * 0.29;
    final maxTapeR = size.height * 0.44;

    // 左卷随播放变薄，右卷随播放变厚
    final leftTapeR = hubR + (maxTapeR - hubR) * (1.0 - progress * 0.75);
    final rightTapeR = hubR + (maxTapeR - hubR) * (0.25 + progress * 0.75);

    final tapePaint = Paint()..color = const Color(0xFF3A2D28);
    canvas.drawCircle(leftCenter, leftTapeR, tapePaint);
    canvas.drawCircle(rightCenter, rightTapeR, tapePaint);

    // 进度刻度条
    final barRect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(size.width * 0.5, cy),
        width: size.width * 0.20,
        height: 4,
      ),
      const Radius.circular(2),
    );
    canvas.drawRRect(
      barRect,
      Paint()..color = Colors.white.withValues(alpha: 0.14),
    );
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

    _drawHub(canvas, leftCenter, hubR, angle);
    _drawHub(canvas, rightCenter, hubR, angle);
  }

  void _drawHub(Canvas canvas, Offset center, double radius, double angle) {
    canvas.drawCircle(center, radius, Paint()..color = const Color(0xFFE7EAF2));
    canvas.drawCircle(
      center,
      radius * 0.62,
      Paint()..color = const Color(0xFF15151E),
    );
    // 6 齿棘轮
    final toothPaint = Paint()
      ..color = const Color(0xFFE7EAF2)
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 6; i++) {
      final a = angle + i * (math.pi / 3);
      final p1 = Offset(
        center.dx + math.cos(a) * radius * 0.46,
        center.dy + math.sin(a) * radius * 0.46,
      );
      final p2 = Offset(
        center.dx + math.cos(a) * radius * 0.74,
        center.dy + math.sin(a) * radius * 0.74,
      );
      canvas.drawLine(p1, p2, toothPaint);
    }
  }

  @override
  bool shouldRepaint(_CassetteReelsPainter old) =>
      old.angle != angle || old.progress != progress || old.accent != accent;
}
