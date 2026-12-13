// 正在播放页可选复古载体样式：高拟真黑胶唱机（精密阳极氧化底座 + 银铝三排频闪转盘 +
// BlendMode.colorDodge 双色温各向异性蝴蝶高光 + 36.5% 真实 LP 纸标 + 电机惯性 + S 型配重唱臂）
// 与复古磁带（双卷轴 + 进度带轮）。
//
// 暂停时依靠转盘惯性平滑滑行停转并抬起唱臂归位卡扣；减少动态设置开启时不跑旋转 Ticker，节省电量。

import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';


part 'now_playing_turntable_platter.dart';
part 'now_playing_turntable_disc.dart';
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

  /// 纸标占黑胶唱片直径的比例（略大于经典 33% 比例以兼顾封面可读性与黑胶比例）。
  static const double labelRadiusFraction = 0.395;

  /// 暂停停放角（唱头完全离开转盘边缘，臂管精准落入右侧 U 型卡扣）。
  static const double restTonearmAngleRad = -0.27;

  /// 播放起始角（0% 进度，唱针精准落在最外圈音轨沟槽）。
  static const double playStartTonearmAngleRad = -0.05;

  /// 播放结束角（100% 进度，唱针停在最内圈音轨，不触碰纸标）。
  static const double playEndTonearmAngleRad = 0.29;

  /// 根据播放状态与曲目进度计算唱臂偏转角（弧度）。
  static double tonearmAngleFor({
    required bool isPlaying,
    required double progress,
  }) {
    if (!isPlaying) return restTonearmAngleRad;
    final p = progress.clamp(0.0, 1.0);
    return playStartTonearmAngleRad +
        p * (playEndTonearmAngleRad - playStartTonearmAngleRad);
  }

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
        final labelSize = discSize * VinylRecordArtwork.labelRadiusFraction;
        final spindleSize = math.max(7.5, discSize * 0.036);

        final armWidth = side * 0.31;
        final armHeight = side * 0.68;

        // 播放时唱针落在外圈沟槽并随曲目进度线性向内寻道；暂停时完全抬离盘面并归位右侧卡扣。
        final armAngleRad = VinylRecordArtwork.tonearmAngleFor(
          isPlaying: widget.isPlaying,
          progress: widget.progress,
        );

        return RepaintBoundary(
          child: SizedBox.square(
            dimension: side,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                // 1. 精密阳极氧化唱机底座（Plinth）+ 凹槽转盘井 + 频闪视窗 + 停放卡扣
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
                      // 旋转的三排 Technics 频闪点（仅在 child 侧保留 RepaintBoundary，GPU 直接旋转缓存纹理）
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
                      // 3a. 黑胶盘面 + colorDodge 蝴蝶高光在独立离屏图层中一次性合成并静态缓存
                      RepaintBoundary(
                        child: CustomPaint(
                          size: Size.square(discSize),
                          painter: _VinylDiscPhotorealPainter(
                            accent: widget.accent,
                          ),
                        ),
                      ),

                      // 3b. 旋转层：仅缓存旋转内容纹理，避免外层额外分配离屏帧缓冲
                      ValueListenableBuilder<double>(
                        valueListenable: _angle,
                        builder: (context, angle, child) => Transform.rotate(
                          angle: angle,
                          child: child,
                        ),
                        child: RepaintBoundary(
                          child: SizedBox.square(
                            dimension: discSize,
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                const CustomPaint(
                                  size: Size.infinite,
                                  painter: _VinylRotatingGrainPainter(),
                                ),
                                Container(
                                  width: labelSize,
                                  height: labelSize,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black.withValues(
                                          alpha: 0.72,
                                        ),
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
                                          colorFilter:
                                              const ColorFilter.matrix([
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
                        child: RepaintBoundary(
                          child: CustomPaint(
                            size: Size.square(spindleSize * 2.1),
                            painter: _SpindlePainter(
                              spindleRadius: spindleSize * 0.5,
                            ),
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
                            child: RepaintBoundary(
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
                                      builder: (context, lift, _) =>
                                          CustomPaint(
                                            painter: _TonearmArmPainter(
                                              angleRad: angle,
                                              lift: lift,
                                              accent: widget.accent,
                                            ),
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
          ),
        );
      },
    );
  }
}

/// 精密阳极氧化唱机底座（Plinth）：
/// 哑光深钛灰拉丝机身 + 倒角高光 + 凹陷转盘井 + 左下角 Technics 暖橙频闪指示灯 +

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
