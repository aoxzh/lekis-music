// 正在播放页可选复古载体样式：黑胶唱片（精密密纹 + 固定光源各向异性高光 + 物理启停惯性 + S 型唱臂）
// 与磁带（双卷轴 + 进度带轮）。
//
// 暂停时依靠转盘惯性平滑滑行停转并抬起唱臂；减少动态设置开启时不跑旋转 Ticker，节省电量。

import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

/// 黑胶唱片组件：铝制唱盘边缘 + 精密同心密纹/分轨带 + 世界空间静止蝴蝶高光 +
/// 压痕纸标与拉丝金属中轴 + 随播放状态与曲目进度平滑落针/寻道的 S 型金属唱臂。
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
  /// 目标角速度（约 16 RPM，约 3.75 秒/圈），兼顾真实转速感与封面辨识度。
  static const double _targetOmega = 1.68;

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

        final platterSize = side * 0.945;
        final discSize = side * 0.90;
        final labelSize = discSize * 0.425;
        final spindleSize = math.max(9.0, discSize * 0.046);
        final armWidth = side * 0.34;
        final armHeight = side * 0.64;

        // 播放时唱针落在外圈沟槽并随进度微微内移；暂停时归位停放区。
        final trackProgress = widget.progress.clamp(0.0, 1.0);
        final armAngleRad = widget.isPlaying
            ? (0.24 + trackProgress * 0.17)
            : -0.22;

        return SizedBox.square(
          dimension: side,
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              // 1. 静止层（底层）：世界空间多层方向阴影 + 精密铝制转盘底座外缘
              RepaintBoundary(
                child: CustomPaint(
                  size: Size.square(platterSize),
                  painter: _TurntablePlatterPainter(),
                ),
              ),

              // 2. 静止层（盘体）：黑胶 PVC 基底 + 极细密纹 + 分轨亮带 + Lead-in / Run-out 倒角
              //    （由于密纹呈严格同心圆，静态缓存于 RepaintBoundary，零逐帧重绘开销）
              RepaintBoundary(
                child: CustomPaint(
                  size: Size.square(discSize),
                  painter: const _VinylGroovesPainter(),
                ),
              ),

              // 3. 旋转层：极微弱表面旋转微纹理 + 压痕纸质封面标签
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
                      // 极微弱随盘转动的表面颗粒与径向微差，让肉眼自然感知黑胶盘面在旋转
                      const RepaintBoundary(
                        child: CustomPaint(
                          size: Size.infinite,
                          painter: _VinylRotatingGrainPainter(),
                        ),
                      ),
                      // 中央纸质封面标签（带实感压痕环与柔和印刷质感）
                      Container(
                        width: labelSize,
                        height: labelSize,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.55),
                              blurRadius: discSize * 0.014,
                              spreadRadius: 0.5,
                            ),
                          ],
                        ),
                        child: ClipOval(
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              ColorFiltered(
                                colorFilter: const ColorFilter.matrix([
                                  1.04, 0, 0, 0, -4,
                                  0, 1.03, 0, 0, -4,
                                  0, 0, 0.99, 0, -2,
                                  0, 0, 0, 1, 0,
                                ]),
                                child: widget.cover,
                              ),
                              // 纸标压痕环（Pressing Ring）+ 边缘微微暗角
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

              // 4. 静止层（顶层光学）：世界空间固定左上主光源的双对称蝴蝶各向异性反光 + 外圈倒角高光
              IgnorePointer(
                child: RepaintBoundary(
                  child: CustomPaint(
                    size: Size.square(discSize),
                    painter: _VinylOpticsOverlayPainter(accent: widget.accent),
                  ),
                ),
              ),

              // 5. 静止层：精密拉丝不锈钢中轴（带轴孔凹陷与右下投影）
              IgnorePointer(
                child: CustomPaint(
                  size: Size.square(spindleSize * 1.9),
                  painter: _SpindlePainter(spindleRadius: spindleSize * 0.5),
                ),
              ),

              // 6. 唱臂总成：固定式底座转塔 + 随播放状态平滑抬落与寻道的 S 型金属唱臂
              Positioned(
                top: side * 0.015,
                right: -side * 0.015,
                child: IgnorePointer(
                  child: SizedBox(
                    width: armWidth,
                    height: armHeight,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        // 静止的底座机械盘（确保底座左上高光与阴影不随唱臂乱转）
                        const Positioned.fill(
                          child: RepaintBoundary(
                            child: CustomPaint(
                              painter: _TonearmBasePainter(),
                            ),
                          ),
                        ),
                        // 旋转的 S 型唱臂、配重锤与唱头（暂停时抬起，阴影随之偏移扩散）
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

/// 底层静止转盘：世界空间多层方向阴影 + 阳极氧化铝转盘边缘与频闪刻度点。
class _TurntablePlatterPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.width / 2;

    // 远景环境漫射阴影（左上光 -> 右下投射）
    canvas.drawCircle(
      center + Offset(radius * 0.075, radius * 0.115),
      radius * 0.99,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.42)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, radius * 0.13),
    );
    // 中距实体深度阴影
    canvas.drawCircle(
      center + Offset(radius * 0.035, radius * 0.055),
      radius * 0.99,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.56)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, radius * 0.05),
    );
    // 近景紧实接触阴影
    canvas.drawCircle(
      center + Offset(radius * 0.008, radius * 0.016),
      radius * 1.002,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.68)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, radius * 0.014),
    );

    // 铝制唱盘外圈（带方向金属受光渐变）
    final platterPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color(0xFF474954),
          Color(0xFF282A32),
          Color(0xFF17181E),
          Color(0xFF23252D),
        ],
        stops: [0.0, 0.35, 0.78, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: radius));
    canvas.drawCircle(center, radius, platterPaint);

    // 唱盘外圈精细频闪刻度点（Technics 风格微距节奏点）
    final dotRadius = radius * 0.986;
    const dotCount = 96;
    final dotPaint = Paint()..style = PaintingStyle.fill;
    for (var i = 0; i < dotCount; i++) {
      final theta = (i / dotCount) * math.pi * 2;
      // 左上受光面刻度更亮，右下背光面更暗
      final light = (0.5 - 0.5 * math.cos(theta - math.pi * 0.75)).clamp(
        0.0,
        1.0,
      );
      dotPaint.color = Colors.white.withValues(alpha: 0.07 + 0.16 * light);
      final p = Offset(
        center.dx + math.cos(theta) * dotRadius,
        center.dy + math.sin(theta) * dotRadius,
      );
      canvas.drawCircle(p, math.max(0.65, radius * 0.0045), dotPaint);
    }

    // 唱盘最外缘 1px 金属倒角亮线
    canvas.drawCircle(
      center,
      radius - 0.6,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: 0.28),
            Colors.white.withValues(alpha: 0.04),
            Colors.black.withValues(alpha: 0.45),
          ],
          stops: const [0.0, 0.5, 1.0],
        ).createShader(Rect.fromCircle(center: center, radius: radius)),
    );
  }

  @override
  bool shouldRepaint(covariant _TurntablePlatterPainter oldDelegate) => false;
}

/// 静止黑胶本体：深邃 PVC 基底 + 极细密纹 + 真实曲间留白分轨带 + Lead-in / Dead-wax 区域。
class _VinylGroovesPainter extends CustomPainter {
  const _VinylGroovesPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.width / 2;

    // 1. 黑胶碟片对唱盘垫的近景接触阴影
    canvas.drawCircle(
      center + Offset(radius * 0.006, radius * 0.012),
      radius * 1.004,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.65)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, radius * 0.015),
    );

    // 2. 深邃聚氯乙烯黑胶本体渐变（含外沿倒角与内圈光滑 dead-wax 层次）
    final basePaint = Paint()
      ..shader = const RadialGradient(
        colors: [
          Color(0xFF0A0A0D), // 中心标签下方
          Color(0xFF141419), // Run-out dead wax 光滑区
          Color(0xFF0E0E12), // 音轨内侧
          Color(0xFF16161C), // 音轨中段
          Color(0xFF0D0D11), // 音轨外侧
          Color(0xFF1A1A20), // Lead-in 边缘微隆
          Color(0xFF09090C), // 极外侧黑边
        ],
        stops: [0.0, 0.46, 0.54, 0.72, 0.91, 0.972, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: radius));
    canvas.drawCircle(center, radius, basePaint);

    // 3. 极细密音轨纹路（从 dead-wax 外沿 r=0.535 到 lead-in 内沿 r=0.958）
    //    模拟真实 LP 唱片上的 4 首曲目段落与 3 条光滑分轨带（track bands）
    const bandCenters = [0.645, 0.765, 0.875];
    const bandHalfWidth = 0.011;

    final grooveLight = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.55;
    final grooveDark = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.65;

    final pitch = math.max(1.15, radius * 0.0105);
    var idx = 0;
    for (var r = radius * 0.535; r < radius * 0.958; r += pitch) {
      final frac = r / radius;
      var inBand = false;
      for (final b in bandCenters) {
        if ((frac - b).abs() < bandHalfWidth) {
          inBand = true;
          break;
        }
      }

      if (inBand) {
        // 曲间光滑分隔带：更深沉微亮的反光面
        grooveDark.color = Colors.black.withValues(alpha: 0.34);
        canvas.drawCircle(center, r, grooveDark);
      } else {
        // 音乐动态起伏带来的沟槽密度与深浅微差
        final mod =
            0.5 +
            0.3 * math.sin(idx * 0.73 + frac * 18.0) +
            0.2 * math.cos(idx * 1.91);
        grooveLight.color = Colors.white.withValues(
          alpha: 0.022 + 0.036 * mod.clamp(0.0, 1.0),
        );
        canvas.drawCircle(center, r, grooveLight);

        grooveDark.color = Colors.black.withValues(
          alpha: 0.24 + 0.16 * (1.0 - mod.clamp(0.0, 1.0)),
        );
        canvas.drawCircle(center, r + pitch * 0.48, grooveDark);
      }
      idx++;
    }

    // 4. 光滑 Dead-Wax 区域（标签与音轨之间）的一圈细微锁槽（run-out lock groove）
    canvas.drawCircle(
      center,
      radius * 0.485,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.75
        ..color = Colors.white.withValues(alpha: 0.055),
    );
    canvas.drawCircle(
      center,
      radius * 0.532,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9
        ..color = Colors.black.withValues(alpha: 0.48),
    );

    // 5. 外圈 Lead-in 引导槽环
    canvas.drawCircle(
      center,
      radius * 0.962,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9
        ..color = Colors.white.withValues(alpha: 0.065),
    );
  }

  @override
  bool shouldRepaint(covariant _VinylGroovesPainter oldDelegate) => false;
}

/// 极微弱随盘面旋转的微差纹理（不破坏固定光源，仅给视觉提供微妙的旋转锚点）。
class _VinylRotatingGrainPainter extends CustomPainter {
  const _VinylRotatingGrainPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.width / 2;

    // 极微弱的径向压制色差（透明度 < 0.035，保证不会像假高光一样转圈）
    final subtlePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = radius * 0.38
      ..shader = SweepGradient(
        colors: [
          Colors.transparent,
          Colors.white.withValues(alpha: 0.026),
          Colors.transparent,
          Colors.black.withValues(alpha: 0.045),
          Colors.transparent,
          Colors.white.withValues(alpha: 0.022),
          Colors.transparent,
        ],
        stops: const [0.0, 0.18, 0.35, 0.56, 0.72, 0.86, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: radius));
    canvas.drawCircle(center, radius * 0.73, subtlePaint);

    // Dead-wax 区域内一条极细的手刻矩阵编号弧线（Run-out matrix etching）
    final etchPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.65
      ..strokeCap = StrokeCap.round
      ..color = Colors.white.withValues(alpha: 0.09);
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius * 0.498),
      0.4,
      0.34,
      false,
      etchPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _VinylRotatingGrainPainter oldDelegate) => false;
}

/// 纸质中央标签叠加层：经典黑胶纸标压痕环（Pressing Ring）+ 外缘轻微暗角与纸质微噪感。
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
            Colors.black.withValues(alpha: 0.28),
          ],
          stops: const [0.0, 0.84, 1.0],
        ).createShader(Rect.fromCircle(center: center, radius: radius)),
    );

    // 经典黑胶冲压双压痕圈（约 66% 标签半径）
    final pressR = radius * 0.66;
    canvas.drawCircle(
      center,
      pressR,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = Colors.black.withValues(alpha: 0.28),
    );
    canvas.drawCircle(
      center,
      pressR + 1.0,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8
        ..color = Colors.white.withValues(alpha: 0.16),
    );

    // 纸标最外侧细微纸边线
    canvas.drawCircle(
      center,
      radius - 0.7,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = Colors.white.withValues(alpha: 0.14),
    );
  }

  @override
  bool shouldRepaint(covariant _VinylLabelOverlayPainter oldDelegate) => false;
}

/// 顶层静止光学层：世界空间固定左上主光源的双对称各向异性“蝴蝶高光” + 边缘立体倒角。
class _VinylOpticsOverlayPainter extends CustomPainter {
  const _VinylOpticsOverlayPainter({required this.accent});

  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.width / 2;
    final labelRadius = radius * 0.425;
    final rect = Rect.fromCircle(center: center, radius: radius);

    // 将蝴蝶高光裁切在黑胶环带（外沿至纸标外侧），避免把封面纸标洗白
    canvas.save();
    final ringPath = Path()
      ..fillType = PathFillType.evenOdd
      ..addOval(Rect.fromCircle(center: center, radius: radius * 0.992))
      ..addOval(Rect.fromCircle(center: center, radius: labelRadius + 0.5));
    canvas.clipPath(ringPath);

    // 1. 主各向异性蝴蝶高光（对角双高光扇叶 + 垂直方向双暗部吸光扇叶）
    //    参考真实黑胶微槽在左上顶光下的衍射分布
    final sheenPaint = Paint()
      ..shader = SweepGradient(
        transform: const GradientRotation(-math.pi * 0.76),
        colors: [
          Colors.black.withValues(alpha: 0.20),
          Colors.transparent,
          Colors.white.withValues(alpha: 0.05),
          const Color(0xFFF3F6FF).withValues(alpha: 0.24),
          accent.withValues(alpha: 0.10),
          Colors.white.withValues(alpha: 0.06),
          Colors.transparent,
          Colors.black.withValues(alpha: 0.26),
          Colors.transparent,
          Colors.white.withValues(alpha: 0.04),
          const Color(0xFFEAF2FF).withValues(alpha: 0.18),
          accent.withValues(alpha: 0.07),
          Colors.white.withValues(alpha: 0.04),
          Colors.transparent,
          Colors.black.withValues(alpha: 0.20),
        ],
        stops: const [
          0.0,
          0.08,
          0.14,
          0.20,
          0.235,
          0.28,
          0.35,
          0.46,
          0.58,
          0.64,
          0.70,
          0.735,
          0.78,
          0.86,
          1.0,
        ],
      ).createShader(rect);
    canvas.drawCircle(center, radius, sheenPaint);

    // 2. 第二层极锐利的细窄主光丝（模拟窗框/柔光箱的尖锐镜面反光）
    final razorSheen = Paint()
      ..shader = SweepGradient(
        transform: const GradientRotation(-math.pi * 0.76),
        colors: [
          Colors.transparent,
          Colors.white.withValues(alpha: 0.14),
          Colors.transparent,
          Colors.white.withValues(alpha: 0.09),
          Colors.transparent,
        ],
        stops: const [0.175, 0.202, 0.228, 0.702, 0.728],
      ).createShader(rect);
    canvas.drawCircle(center, radius, razorSheen);

    // 3. 左上顶光自然漫反射与右下轻微暗角（强化立体盘面感）
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: 0.07),
            Colors.transparent,
            Colors.black.withValues(alpha: 0.16),
          ],
          stops: const [0.0, 0.45, 1.0],
        ).createShader(rect),
    );
    canvas.restore();

    // 4. 纸标上极克制的哑光斜向环境受光（静止，不随封面转）
    canvas.drawCircle(
      center,
      labelRadius,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: 0.10),
            Colors.transparent,
            Colors.black.withValues(alpha: 0.14),
          ],
          stops: const [0.0, 0.48, 1.0],
        ).createShader(Rect.fromCircle(center: center, radius: labelRadius)),
    );

    // 5. 唱片外缘双层倒角高光（左上亮、右下暗，模拟真实 PVC 倒角边）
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
            Colors.white.withValues(alpha: 0.34),
            Colors.white.withValues(alpha: 0.08),
            Colors.black.withValues(alpha: 0.42),
            Colors.white.withValues(alpha: 0.10),
          ],
          stops: const [0.0, 0.35, 0.75, 1.0],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_VinylOpticsOverlayPainter old) => old.accent != accent;
}

/// 精密不锈钢唱盘中轴（静止光源：轴孔深影 + 金属柱体受光 + 向右下投射的细短阴影）。
class _SpindlePainter extends CustomPainter {
  const _SpindlePainter({required this.spindleRadius});

  final double spindleRadius;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final r = spindleRadius;

    // 中轴投射在纸标上的短斜阴影（左上光 -> 右下）
    final shadowPath = Path()
      ..addOval(
        Rect.fromCircle(
          center: center + Offset(r * 0.42, r * 0.52),
          radius: r * 1.05,
        ),
      );
    canvas.drawPath(
      shadowPath,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.50)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.45),
    );

    // 唱片中心轴孔黑边（微凹槽）
    canvas.drawCircle(
      center,
      r * 1.18,
      Paint()..color = const Color(0xFF0A0A0E),
    );
    canvas.drawCircle(
      center,
      r * 1.18,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.85
        ..color = Colors.white.withValues(alpha: 0.22),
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
            Color(0xFFF6F7FA),
            Color(0xFFC2C6D2),
            Color(0xFF5D616F),
            Color(0xFF2E303A),
          ],
          stops: [0.0, 0.34, 0.74, 1.0],
        ).createShader(Rect.fromCircle(center: center, radius: r)),
    );

    // 顶部倒角镜面圆点
    canvas.drawCircle(
      center - Offset(r * 0.26, r * 0.26),
      r * 0.34,
      Paint()..color = Colors.white.withValues(alpha: 0.58),
    );
  }

  @override
  bool shouldRepaint(_SpindlePainter old) => old.spindleRadius != spindleRadius;
}

/// 唱臂静止转塔底座（不随唱臂旋转，保持左上顶光方向稳定）。
class _TonearmBasePainter extends CustomPainter {
  const _TonearmBasePainter();

  static Offset pivotOf(Size size) =>
      Offset(size.width * 0.68, size.height * 0.20);

  @override
  void paint(Canvas canvas, Size size) {
    final pivot = pivotOf(size);
    final outerR = size.width * 0.27;

    // 底座投射阴影
    canvas.drawCircle(
      pivot + Offset(outerR * 0.14, outerR * 0.22),
      outerR * 1.04,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.48)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, outerR * 0.24),
    );

    // 外圈机械底座盘（深钛灰阳极氧化铝）
    canvas.drawCircle(
      pivot,
      outerR,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFF424552),
            Color(0xFF23252E),
            Color(0xFF14151B),
          ],
          stops: [0.0, 0.55, 1.0],
        ).createShader(Rect.fromCircle(center: pivot, radius: outerR)),
    );

    // 外圈精细高光倒角
    canvas.drawCircle(
      pivot,
      outerR - 0.6,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: 0.34),
            Colors.white.withValues(alpha: 0.06),
            Colors.black.withValues(alpha: 0.45),
          ],
        ).createShader(Rect.fromCircle(center: pivot, radius: outerR)),
    );

    // 内圈刻度防滑环（Anti-skate collar）
    final midR = outerR * 0.72;
    canvas.drawCircle(
      pivot,
      midR,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-0.3, -0.3),
          colors: [
            Color(0xFF333642),
            Color(0xFF1A1C23),
          ],
        ).createShader(Rect.fromCircle(center: pivot, radius: midR)),
    );
    canvas.drawCircle(
      pivot,
      midR,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9
        ..color = Colors.white.withValues(alpha: 0.16),
    );
  }

  @override
  bool shouldRepaint(covariant _TonearmBasePainter oldDelegate) => false;
}

/// 旋转的精密 S 型金属唱臂总成（配重锤 + 万向轴承盖 + 金属管身 + 阳极铝唱头与抬针杆）。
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

    // S 型唱臂路径（以 pivot 为局部原点，向下延伸并向内优雅弯曲）
    final tailEnd = Offset(0, -h * 0.145);
    final elbow1 = Offset(w * 0.03, h * 0.34);
    final elbow2 = Offset(-w * 0.02, h * 0.54);
    final collar = Offset(-w * 0.22, h * 0.67);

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

    final tubeWidth = math.max(3.4, w * 0.056);

    // 1. 唱臂分离阴影（抬起时阴影偏移更大、更柔）
    final shadowShift = Offset(3.0 + lift * 5.0, 5.0 + lift * 7.0);
    canvas.drawPath(
      armPath.shift(shadowShift),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = tubeWidth + 1.8
        ..strokeCap = StrokeCap.round
        ..color = Colors.black.withValues(alpha: 0.44 - lift * 0.12)
        ..maskFilter = MaskFilter.blur(
          BlurStyle.normal,
          2.6 + lift * 3.8,
        ),
    );

    // 2. 配重锤（Counterweight，位于转轴后方）
    final cwWidth = math.max(10.0, w * 0.165);
    final cwHeight = math.max(14.0, h * 0.095);
    final cwRect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(0, -h * 0.11),
        width: cwWidth,
        height: cwHeight,
      ),
      const Radius.circular(3.0),
    );
    canvas.drawRRect(
      cwRect.shift(shadowShift * 0.65),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.42)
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
            Color(0xFFE7EAF2),
            Color(0xFF646978),
            Color(0xFF2E313B),
          ],
          stops: [0.0, 0.30, 0.72, 1.0],
        ).createShader(cwRect.outerRect),
    );
    // 配重锤刻度环
    canvas.drawLine(
      Offset(-cwWidth * 0.48, -h * 0.075),
      Offset(cwWidth * 0.48, -h * 0.075),
      Paint()
        ..strokeWidth = 1.1
        ..color = Colors.black.withValues(alpha: 0.55),
    );

    // 3. 金属唱臂管身（暗描边 + 拉丝不锈钢主色 + 偏移镜面高光线）
    canvas.drawPath(
      armPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = tubeWidth + 1.2
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFF282B34),
    );
    canvas.drawPath(
      armPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = tubeWidth
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFFBFC5D4),
    );
    canvas.drawPath(
      armPath.shift(const Offset(-0.7, -0.5)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.1, tubeWidth * 0.30)
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFFF7F8FC).withValues(alpha: 0.85),
    );

    // 4. 万向节中心金属轴帽（覆盖管身穿过转轴处）
    final capR = w * 0.135;
    canvas.drawCircle(
      Offset.zero,
      capR,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFFE6E9F2),
            Color(0xFF9DA3B3),
            Color(0xFF474B58),
          ],
        ).createShader(Rect.fromCircle(center: Offset.zero, radius: capR)),
    );
    canvas.drawCircle(
      Offset.zero,
      capR * 0.44,
      Paint()..color = const Color(0xFF252832),
    );
    canvas.drawCircle(
      Offset(-capR * 0.12, -capR * 0.12),
      capR * 0.18,
      Paint()..color = Colors.white.withValues(alpha: 0.45),
    );

    // 5. 唱头与锁紧套环（Headshell + Cartridge + Finger Lift）
    canvas.save();
    canvas.translate(collar.dx, collar.dy);
    canvas.rotate(0.76);

    final hsWidth = math.max(12.5, w * 0.165);
    final hsHeight = math.max(23.0, h * 0.135);

    // 锁紧套环（Collar nut）
    final collarRect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(0, -hsHeight * 0.48),
        width: tubeWidth * 1.7,
        height: hsHeight * 0.22,
      ),
      const Radius.circular(1.5),
    );
    canvas.drawRRect(collarRect, Paint()..color = const Color(0xFFD5D9E4));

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
        ..color = const Color(0xFFD8DCE6),
    );

    // 唱头外壳阴影
    final hsRect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset.zero, width: hsWidth, height: hsHeight),
      const Radius.circular(3.5),
    );
    canvas.drawRRect(
      hsRect.shift(Offset(2.0 + lift * 3.5, 3.0 + lift * 4.5)),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.48 - lift * 0.12)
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
            Color(0xFF3E414E),
            Color(0xFF1F212A),
            Color(0xFF14151B),
          ],
        ).createShader(hsRect.outerRect),
    );
    // 唱头顶部边缘高光
    canvas.drawRRect(
      hsRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = Colors.white.withValues(alpha: 0.24),
    );

    // 双颗精密安装螺丝
    final screwPaint = Paint()..color = const Color(0xFFC8CDD9);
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

    // 唱针前端强调色指示条（借鉴博朗经典细橙/主题色点缀）
    final tipRect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(0, hsHeight * 0.36),
        width: hsWidth * 0.62,
        height: 2.6,
      ),
      const Radius.circular(1.3),
    );
    canvas.drawRRect(
      tipRect,
      Paint()..color = accent.withValues(alpha: 0.92),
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
