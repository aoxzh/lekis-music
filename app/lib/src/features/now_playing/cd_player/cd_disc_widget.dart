import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import 'cd_player_theme.dart';

/// 博朗 CD 机碟仓组件：
/// * 底层：光学拾音头与凹陷碟盘托架（掀盖或换碟时清晰可见）
/// * 中层：全出血封面丝印旋转层 + 世界空间静止的双对称彩虹衍射高光（`.spectrum`）+
///   聚碳酸酯透明内环（`.clear-ring`）+ 三爪机械卡扣中轴（`.hub`）
/// * 顶层：带 3D 透视掀盖动画（`rotateX`）与金属合页的茶色半透明亚克力上盖
class CdBayWidget extends StatefulWidget {
  const CdBayWidget({
    super.key,
    required this.cover,
    required this.isPlaying,
    required this.lidOpen,
    required this.reducedMotion,
    required this.palette,
    required this.onToggleLid,
    required this.onTapDisc,
    required this.onSwipeNext,
    required this.onSwipePrevious,
    this.mountPulse = 0.0,
  });

  final Widget cover;
  final bool isPlaying;
  final bool lidOpen;
  final bool reducedMotion;
  final CdPlayerPalette palette;
  final VoidCallback onToggleLid;
  final VoidCallback onTapDisc;
  final VoidCallback onSwipeNext;
  final VoidCallback onSwipePrevious;

  /// 换碟落盘动画进度（0 = 正常落位，1 = 刚抬起悬浮）。
  final double mountPulse;

  @override
  State<CdBayWidget> createState() => _CdBayWidgetState();
}

class _CdBayWidgetState extends State<CdBayWidget>
    with TickerProviderStateMixin {
  /// 约 24.5 RPM（~2.45 秒/圈，复刻便携 CD 机丝滑视觉转速）。
  static const double _targetOmega = 2.56;

  /// 启动加速时间常数（约 760ms 达稳态）。
  static const double _spinUpTau = 0.26;

  /// 停机滑行时间常数（约 1050ms 优雅停稳）。
  static const double _coastDownTau = 0.37;

  late final Ticker _ticker;
  final ValueNotifier<double> _angle = ValueNotifier<double>(0.0);
  double _omega = 0.0;
  Duration _lastElapsed = Duration.zero;
  double _dragDx = 0.0;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
    _syncMotor();
  }

  @override
  void didUpdateWidget(covariant CdBayWidget oldWidget) {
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
    } else if (_omega <= 0.01) {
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

    if (target == 0.0 && _omega < 0.01) {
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

  void _handleHorizontalDragUpdate(DragUpdateDetails details) {
    if (!widget.lidOpen) return;
    setState(() {
      _dragDx = (_dragDx + details.delta.dx).clamp(-44.0, 44.0);
    });
  }

  void _handleHorizontalDragEnd(DragEndDetails details) {
    if (!widget.lidOpen) return;
    final v = details.primaryVelocity ?? 0.0;
    final dx = _dragDx;
    setState(() => _dragDx = 0.0);
    if (dx < -22 || v < -420) {
      widget.onSwipeNext();
    } else if (dx > 22 || v > 420) {
      widget.onSwipePrevious();
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final baySize = math.min(constraints.maxWidth, constraints.maxHeight);
        if (baySize <= 0) return const SizedBox.shrink();

        final discSize = baySize * 0.914;
        final printSize = discSize * 0.94;
        final hubSize = baySize * 0.132;
        final mountLift = widget.mountPulse.clamp(0.0, 1.0);
        final dragTilt = (_dragDx / baySize) * 0.22;

        return SizedBox.square(
          dimension: baySize,
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              // 1. 光学拾音托盘（凹槽、导轨、蓝紫镀膜激光头）
              RepaintBoundary(
                child: CustomPaint(
                  size: Size.square(baySize),
                  painter: _CdTrayPainter(palette: widget.palette),
                ),
              ),

              // 2. CD 光盘本体（开盖后支持点按播停、左右轻划切碟）
              GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: widget.lidOpen ? widget.onTapDisc : widget.onToggleLid,
                onHorizontalDragUpdate: _handleHorizontalDragUpdate,
                onHorizontalDragEnd: _handleHorizontalDragEnd,
                child: Transform.translate(
                  offset: Offset(_dragDx * 0.45, -mountLift * baySize * 0.045),
                  child: Transform.scale(
                    scale: 1.0 + mountLift * 0.045,
                    child: Transform.rotate(
                      angle: dragTilt,
                      child: SizedBox.square(
                        dimension: discSize,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            // 2a. 静止层：光盘多层方向阴影 + 金属聚碳酸酯基底与外沿微纹
                            RepaintBoundary(
                              child: CustomPaint(
                                size: Size.square(discSize),
                                painter: _CdDiscBasePainter(
                                  lift: mountLift,
                                ),
                              ),
                            ),

                            // 2b. 旋转层：仅碟面丝印封面旋转（contrast 112% / saturate 89%）
                            ValueListenableBuilder<double>(
                              valueListenable: _angle,
                              builder: (context, angle, child) =>
                                  Transform.rotate(
                                    angle: angle,
                                    child: child,
                                  ),
                              child: SizedBox.square(
                                dimension: printSize,
                                child: ClipOval(
                                  child: ColorFiltered(
                                    // 近似 CSS contrast(112%) saturate(89%) 印刷哑光质感
                                    colorFilter: const ColorFilter.matrix([
                                      1.08, 0.03, 0.01, 0, -14,
                                      0.03, 1.08, 0.01, 0, -14,
                                      0.03, 0.03, 1.06, 0, -14,
                                      0, 0, 0, 1, 0,
                                    ]),
                                    child: widget.cover,
                                  ),
                                ),
                              ),
                            ),

                            // 2c. 静止层：世界空间双对称彩虹衍射高光（.spectrum）+ 聚碳酸酯透明夹持环（.clear-ring）
                            const IgnorePointer(
                              child: RepaintBoundary(
                                child: CustomPaint(
                                  size: Size.infinite,
                                  painter: _CdOpticalOverlayPainter(),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),

              // 3. 静止层：博朗经典三爪机械中轴卡扣（.hub）
              IgnorePointer(
                child: RepaintBoundary(
                  child: CustomPaint(
                    size: Size.square(hubSize),
                    painter: _CdSpindleHubPainter(
                      palette: widget.palette,
                      crispLatches: widget.lidOpen,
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

/// 顶层 3D 茶色半透明亚克力上盖（带后部双金属合页、对角窗光条、边缘折射高光）。
class CdAcrylicLid extends StatelessWidget {
  const CdAcrylicLid({
    super.key,
    required this.isOpen,
    required this.reducedMotion,
    required this.palette,
    required this.onToggle,
    required this.width,
    required this.height,
  });

  final bool isOpen;
  final bool reducedMotion;
  final CdPlayerPalette palette;
  final VoidCallback onToggle;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final targetAngle = isOpen ? 1.56 : 0.0; // ~89.5° 向上掀开（3D 透视下露出厚度边）
    final hingeWidth = width * 0.038;
    final hingeHeight = height * 0.068;

    return Stack(
      clipBehavior: Clip.none,
      children: [
        // 后部两枚深色金属合页（静止锚定在机身顶部边缘）
        Positioned(
          top: -hingeHeight * 0.22,
          left: width * 0.14,
          child: _MetalHinge(width: hingeWidth, height: hingeHeight),
        ),
        Positioned(
          top: -hingeHeight * 0.22,
          right: width * 0.14,
          child: _MetalHinge(width: hingeWidth, height: hingeHeight),
        ),

        // 3D 旋转亚克力舱盖
        TweenAnimationBuilder<double>(
          tween: Tween<double>(end: targetAngle),
          duration: reducedMotion
              ? Duration.zero
              : const Duration(milliseconds: 520),
          curve: const Cubic(0.33, 0.05, 0.15, 1.0),
          builder: (context, angle, child) {
            final openFraction = (angle / 1.56).clamp(0.0, 1.0);
            final matrix = Matrix4.identity()
              ..setEntry(3, 2, 0.0014)
              ..rotateX(-angle);

            return Transform(
              alignment: const Alignment(0.0, -0.985),
              transform: matrix,
              child: IgnorePointer(
                // 掀开超过一半后不再阻挡下方光盘交互，保留顶部边缘可点击合盖
                ignoring: openFraction > 0.65,
                child: GestureDetector(
                  key: const ValueKey('cd-player.lid'),
                  onTap: onToggle,
                  child: CustomPaint(
                    size: Size(width, height),
                    painter: _AcrylicLidPainter(
                      palette: palette,
                      openFraction: openFraction,
                    ),
                  ),
                ),
              ),
            );
          },
        ),

        // 掀开状态下在顶部露出一条可视可点按的“亚克力盖缘”，方便一键合盖
        if (isOpen)
          Positioned(
            top: -height * 0.085,
            left: width * 0.02,
            right: width * 0.02,
            height: height * 0.10,
            child: GestureDetector(
              key: const ValueKey('cd-player.lid.open-edge'),
              behavior: HitTestBehavior.opaque,
              onTap: onToggle,
              child: CustomPaint(
                painter: _OpenLidEdgePainter(palette: palette),
              ),
            ),
          ),
      ],
    );
  }
}

class _MetalHinge extends StatelessWidget {
  const _MetalHinge({required this.width, required this.height});

  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(width * 0.24),
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xFF423E38),
            Color(0xFF1A1815),
            Color(0xFF2D2A26),
            Color(0xFF11100E),
          ],
          stops: [0.0, 0.35, 0.7, 1.0],
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.38),
            blurRadius: 3,
            offset: const Offset(0.5, 1.5),
          ),
        ],
      ),
    );
  }
}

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

/// 闭合/运动中的茶色半透明亚克力上盖绘制器。
class _AcrylicLidPainter extends CustomPainter {
  const _AcrylicLidPainter({
    required this.palette,
    required this.openFraction,
  });

  final CdPlayerPalette palette;
  final double openFraction;

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.width * 0.042;
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(rect, Radius.circular(r));

    // 1. 茶色半透明亚克力底色（随开合在通透与深茶色间微调）
    final lidColor = Color.lerp(
      palette.lidTint,
      palette.lidOpenGlaze,
      openFraction * 0.65,
    )!;
    canvas.drawRRect(rrect, Paint()..color = lidColor);

    // 2. 对角窗光反光条（复刻 .lid:before 的玻璃镜面斜光）
    canvas.save();
    canvas.clipRRect(rrect);
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: const Alignment(-0.85, -1.0),
          end: const Alignment(0.95, 1.0),
          colors: [
            Colors.white.withValues(alpha: 0.22),
            Colors.white.withValues(alpha: 0.06),
            Colors.transparent,
            Colors.white.withValues(alpha: 0.14),
            Colors.white.withValues(alpha: 0.02),
            Colors.transparent,
            Colors.black.withValues(alpha: 0.10),
          ],
          stops: const [0.0, 0.16, 0.24, 0.36, 0.45, 0.68, 1.0],
        ).createShader(rect),
    );
    canvas.restore();

    // 3. 亚克力厚边立体高光描边（顶部和底部更锐利）
    canvas.drawRRect(
      rrect.deflate(0.75),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: 0.56),
            Colors.white.withValues(alpha: 0.14),
            Colors.black.withValues(alpha: 0.22),
            Colors.white.withValues(alpha: 0.42),
          ],
          stops: const [0.0, 0.25, 0.85, 1.0],
        ).createShader(rect),
    );

    // 4. 闭合时居中的蚀刻品牌徽标（M&M 风格，橙色中间点缀）
    final logoAlpha = (1.0 - openFraction * 2.2).clamp(0.0, 1.0);
    if (logoAlpha > 0.02) {
      final fontSize = (size.width * 0.065).clamp(11.0, 24.0);
      final span = TextSpan(
        style: TextStyle(
          fontSize: fontSize,
          fontWeight: FontWeight.w700,
          letterSpacing: fontSize * 0.08,
          height: 1.0,
        ),
        children: [
          TextSpan(
            text: 'M',
            style: TextStyle(
              color: const Color(0xFFFFFDF1).withValues(alpha: 0.90 * logoAlpha),
            ),
          ),
          TextSpan(
            text: '&',
            style: TextStyle(
              color: palette.accentOrange.withValues(alpha: 0.95 * logoAlpha),
            ),
          ),
          TextSpan(
            text: 'M',
            style: TextStyle(
              color: const Color(0xFFFFFDF1).withValues(alpha: 0.90 * logoAlpha),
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
          size.height * 0.865 - tp.height / 2,
        ),
      );
    }
  }

  @override
  bool shouldRepaint(_AcrylicLidPainter old) =>
      old.palette != palette || old.openFraction != openFraction;
}

/// 舱盖掀开后顶部可见的梯形透视茶色亚克力折边（还原截图顶部掀开状态）。
class _OpenLidEdgePainter extends CustomPainter {
  const _OpenLidEdgePainter({required this.palette});

  final CdPlayerPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final inset = size.width * 0.04;
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width - inset, size.height)
      ..lineTo(inset, size.height)
      ..close();

    canvas.drawPath(
      path,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            palette.lidOpenGlaze.withValues(alpha: 0.85),
            palette.lidOpenGlaze.withValues(alpha: 0.55),
            const Color(0xFF3E2918).withValues(alpha: 0.78),
          ],
        ).createShader(Offset.zero & size),
    );

    // 顶部锐利透光玻璃边
    canvas.drawLine(
      const Offset(0, 0.75),
      Offset(size.width, 0.75),
      Paint()
        ..strokeWidth = 1.4
        ..color = Colors.white.withValues(alpha: 0.55),
    );
    // 两侧透视棱边
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = Colors.white.withValues(alpha: 0.26),
    );
  }

  @override
  bool shouldRepaint(_OpenLidEdgePainter old) => old.palette != palette;
}
