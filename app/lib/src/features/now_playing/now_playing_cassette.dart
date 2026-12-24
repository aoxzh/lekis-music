// 复古磁带组件：半透明月夜外壳 + 专辑封面贴纸 + 随进度消长的双旋转卷轴。
// 减少动态设置开启时不跑旋转动画，节省电量。

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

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
