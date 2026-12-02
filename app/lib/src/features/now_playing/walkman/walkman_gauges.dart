import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'cassette_painter.dart';
import 'reel_motion.dart';

part 'walkman_vu_meter.dart';

/// 3 位机械滚轮式磁带计数器（黑底白字，逢 9 进位同步滚动）。
class WalkmanTapeCounter extends StatelessWidget {
  const WalkmanTapeCounter({
    super.key,
    required this.reels,
    this.digitWidth = 17,
  });

  final ReelMotion reels;
  final double digitWidth;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: SizedBox(
        width: digitWidth * 3 + 10,
        height: digitWidth * 1.45,
        child: CustomPaint(painter: _TapeCounterPainter(reels)),
      ),
    );
  }
}

class _TapeCounterPainter extends CustomPainter {
  _TapeCounterPainter(this.reels) : super(repaint: reels);

  final ReelMotion reels;

  @override
  void paint(Canvas canvas, Size size) {
    final v = ((reels.counter % 1000.0) + 1000.0) % 1000.0;
    const pad = 3.0;
    final dw = (size.width - pad * 2) / 3.0;
    final dh = size.height - pad * 2;
    final r = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(3),
    );
    canvas.drawRRect(r, Paint()..color = const Color(0xFF070707));
    canvas.drawRRect(
      r,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.22)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9,
    );

    final style = TextStyle(
      fontFamily: 'monospace',
      fontWeight: FontWeight.w700,
      fontSize: dh * 0.62,
      color: const Color(0xFFF3EFE6),
    );
    final units = v % 10.0;
    for (int place = 0; place < 3; place++) {
      final scale = place == 0 ? 100.0 : (place == 1 ? 10.0 : 1.0);
      final whole = (v / scale).floor() % 10;
      final roll = switch (place) {
        2 => units - units.floorToDouble(),
        1 => (units - 9.0).clamp(0.0, 1.0),
        _ =>
          ((v / 10.0).floor() % 10 == 9)
              ? (units - 9.0).clamp(0.0, 1.0)
              : 0.0,
      };
      final x = pad + place * dw;
      final drumRect = Rect.fromLTWH(x + 1, pad, dw - 2, dh);
      canvas.save();
      canvas.clipRect(drumRect);
      canvas.drawRect(drumRect, Paint()..color = const Color(0xFF151515));
      for (int k = 0; k <= 1; k++) {
        final digit = '${(whole + k) % 10}';
        final tp = TextPainter(
          text: TextSpan(text: digit, style: style),
          textDirection: TextDirection.ltr,
        )..layout();
        final dy = pad + (dh - tp.height) / 2 + (k - roll) * dh;
        tp.paint(canvas, Offset(x + (dw - tp.width) / 2, dy));
      }
      // 滚轮圆柱明暗弧度
      canvas.drawRect(
        drumRect,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: const [0.0, 0.3, 0.7, 1.0],
            colors: [
              Colors.black.withValues(alpha: 0.85),
              Colors.transparent,
              Colors.transparent,
              Colors.black.withValues(alpha: 0.85),
            ],
          ).createShader(drumRect),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_TapeCounterPainter old) => old.reels != reels;
}

/// 机身运行指示红灯（播放常亮、暂停慢闪、快进/快退快闪、停止熄灭）。
class WalkmanStatusLed extends StatefulWidget {
  const WalkmanStatusLed({
    super.key,
    required this.transport,
    this.caption = 'OPERATE',
    this.captionColor = WalkmanColors.engrave,
  });

  final WalkmanTransport transport;
  final String caption;
  final Color captionColor;

  @override
  State<WalkmanStatusLed> createState() => _WalkmanStatusLedState();
}

class _WalkmanStatusLedState extends State<WalkmanStatusLed>
    with SingleTickerProviderStateMixin {
  late final AnimationController _blink = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1000),
  );

  @override
  void initState() {
    super.initState();
    _syncBlink();
  }

  @override
  void didUpdateWidget(WalkmanStatusLed oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.transport != widget.transport) _syncBlink();
  }

  void _syncBlink() {
    final needsBlink = widget.transport == WalkmanTransport.paused ||
        widget.transport == WalkmanTransport.rewinding ||
        widget.transport == WalkmanTransport.fastForwarding;
    if (needsBlink) {
      if (!_blink.isAnimating) _blink.repeat();
    } else {
      _blink.stop();
      _blink.value = 0;
    }
  }

  @override
  void dispose() {
    _blink.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedBuilder(
          animation: _blink,
          builder: (context, _) {
            final on = switch (widget.transport) {
              WalkmanTransport.playing => 1.0,
              WalkmanTransport.paused => _blink.value < 0.5 ? 1.0 : 0.1,
              WalkmanTransport.rewinding ||
              WalkmanTransport.fastForwarding =>
                ((_blink.value * 6).floor().isEven) ? 1.0 : 0.25,
              WalkmanTransport.stopped => 0.0,
            };
            return SizedBox.square(
              dimension: 14,
              child: CustomPaint(painter: _LedPainter(on)),
            );
          },
        ),
        Text(
          widget.caption,
          textScaler: TextScaler.noScaling,
          style: WalkmanColors.engravedCaps(
            color: widget.captionColor,
            fontSize: 6.5,
            letterSpacing: 0.9,
          ),
        ),
      ],
    );
  }
}

class _LedPainter extends CustomPainter {
  const _LedPainter(this.on);
  final double on;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    if (on > 0.05) {
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..shader = RadialGradient(
            colors: [
              WalkmanColors.led.withValues(alpha: 0.55 * on),
              Colors.transparent,
            ],
          ).createShader(Rect.fromCircle(center: c, radius: r)),
      );
    }
    canvas.drawCircle(c, r * 0.5, Paint()..color = const Color(0xFF2A0D08));
    canvas.drawCircle(
      c,
      r * 0.42,
      Paint()..color = WalkmanColors.led.withValues(alpha: on),
    );
    canvas.drawCircle(
      c - Offset(r * 0.14, r * 0.14),
      r * 0.14,
      Paint()..color = Colors.white.withValues(alpha: 0.25 + 0.5 * on),
    );
  }

  @override
  bool shouldRepaint(_LedPainter old) => old.on != on;
}

/// 垂直拉丝推子式音量滑杆。
class WalkmanVolumeSlider extends StatelessWidget {
  const WalkmanVolumeSlider({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final double value;
  final ValueChanged<double> onChanged;

  void _updateFromLocalY(double y, double height) {
    if (height <= 24) return;
    const pad = 12.0;
    final frac = 1.0 - ((y - pad) / (height - pad * 2)).clamp(0.0, 1.0);
    onChanged(frac);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final h = constraints.maxHeight;
        return Semantics(
          slider: true,
          label: 'Volume',
          value: '${(value * 100).round()}%',
          increasedValue: '${((value + 0.05).clamp(0.0, 1.0) * 100).round()}%',
          decreasedValue: '${((value - 0.05).clamp(0.0, 1.0) * 100).round()}%',
          onIncrease: () => onChanged((value + 0.05).clamp(0.0, 1.0)),
          onDecrease: () => onChanged((value - 0.05).clamp(0.0, 1.0)),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (d) => _updateFromLocalY(d.localPosition.dy, h),
            onVerticalDragUpdate: (d) =>
                _updateFromLocalY(d.localPosition.dy, h),
            child: CustomPaint(
              size: Size(constraints.maxWidth, h),
              painter: _VolumeSliderPainter(value.clamp(0.0, 1.0)),
            ),
          ),
        );
      },
    );
  }
}

class _VolumeSliderPainter extends CustomPainter {
  const _VolumeSliderPainter(this.value);
  final double value;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.height < 28) return;
    final cx = size.width / 2;
    const pad = 12.0;
    final trackTop = pad;
    final trackBot = size.height - pad;
    final trackH = trackBot - trackTop;

    // 刻度线
    final tickPaint = Paint()
      ..color = WalkmanColors.engrave.withValues(alpha: 0.45)
      ..strokeWidth = 1.0;
    for (int i = 0; i <= 10; i++) {
      final y = trackTop + trackH * (i / 10.0);
      final len = i % 5 == 0 ? 7.0 : 4.0;
      canvas.drawLine(Offset(cx - 8 - len, y), Offset(cx - 8, y), tickPaint);
      canvas.drawLine(Offset(cx + 8, y), Offset(cx + 8 + len, y), tickPaint);
    }

    // 凹槽轨道
    final slot = RRect.fromRectAndRadius(
      Rect.fromLTRB(cx - 2.5, trackTop, cx + 2.5, trackBot),
      const Radius.circular(2.5),
    );
    canvas.drawRRect(slot, Paint()..color = const Color(0xFF1D1E21));
    canvas.drawRRect(
      slot,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.3)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8,
    );

    // 金属推子键帽
    final thumbY = trackBot - trackH * value;
    final thumbRect = Rect.fromCenter(
      center: Offset(cx, thumbY),
      width: math.min(size.width * 0.74, 28.0),
      height: 18,
    );
    final thumbR = RRect.fromRectAndRadius(thumbRect, const Radius.circular(3));
    canvas.drawRRect(
      thumbR.shift(const Offset(0, 2)),
      Paint()..color = Colors.black.withValues(alpha: 0.42),
    );
    canvas.drawRRect(
      thumbR,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFF3F4F6), Color(0xFFC5C7CB), Color(0xFF8C9096)],
        ).createShader(thumbRect),
    );
    // 防滑刻槽与橙色中线
    for (final dy in [-4.5, 4.5]) {
      canvas.drawLine(
        Offset(thumbRect.left + 4, thumbY + dy),
        Offset(thumbRect.right - 4, thumbY + dy),
        Paint()
          ..color = Colors.black.withValues(alpha: 0.25)
          ..strokeWidth = 1,
      );
    }
    canvas.drawLine(
      Offset(thumbRect.left + 3, thumbY),
      Offset(thumbRect.right - 3, thumbY),
      Paint()
        ..color = WalkmanColors.accent
        ..strokeWidth = 2.0,
    );
  }

  @override
  bool shouldRepaint(_VolumeSliderPainter old) => old.value != value;
}

/// 机械两段式拨动开关（用于 CLICK 音效 / HAPTIC 震动）。
class WalkmanSlideSwitch extends StatelessWidget {
  const WalkmanSlideSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    required this.label,
    this.haptics = true,
  });

  final bool value;
  final ValueChanged<bool> onChanged;
  final String label;
  final bool haptics;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      toggled: value,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          if (haptics) HapticFeedback.selectionClick();
          onChanged(!value);
        },
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              textScaler: TextScaler.noScaling,
              style: WalkmanColors.engravedCaps(fontSize: 6.5),
              maxLines: 1,
            ),
            const SizedBox(height: 3),
            SizedBox(
              width: 22,
              height: 36,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: const Color(0xFF1A1B1E),
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.35),
                    width: 0.8,
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(2.5),
                  child: AnimatedAlign(
                    duration: const Duration(milliseconds: 120),
                    curve: Curves.easeOutCubic,
                    alignment: value
                        ? Alignment.topCenter
                        : Alignment.bottomCenter,
                    child: Container(
                      width: double.infinity,
                      height: 15,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(3),
                        gradient: const LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Color(0xFFF2F3F5), Color(0xFF9C9FA5)],
                        ),
                      ),
                      child: Center(
                        child: Container(
                          width: 10,
                          height: 2,
                          color: value
                              ? WalkmanColors.accent
                              : WalkmanColors.engraveLight,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              value ? 'ON' : 'OFF',
              textScaler: TextScaler.noScaling,
              style: WalkmanColors.engravedCaps(
                color: value
                    ? WalkmanColors.accentDeep
                    : WalkmanColors.engraveLight,
                fontSize: 6,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 机身话筒蜂窝网孔装饰。
class MicGrille extends StatelessWidget {
  const MicGrille({super.key, this.height = 22});
  final double height;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: height,
      child: CustomPaint(painter: _MicGrillePainter()),
    );
  }
}

class _MicGrillePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = const Color(0xFF2B2D31);
    const cols = 7;
    const rows = 3;
    final dx = size.width / (cols + 1);
    final dy = size.height / (rows + 1);
    for (int r = 1; r <= rows; r++) {
      for (int c = 1; c <= cols; c++) {
        canvas.drawCircle(Offset(c * dx, r * dy), 1.35, p);
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// 3.5 mm 耳机孔装饰。
class PhonesJack extends StatelessWidget {
  const PhonesJack({super.key, this.size = 18});
  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(painter: _PhonesJackPainter()),
    );
  }
}

class _PhonesJackPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFF0F1F3), Color(0xFF6B6E74)],
        ).createShader(Offset.zero & size),
    );
    canvas.drawCircle(c, r * 0.72, Paint()..color = const Color(0xFF141517));
    canvas.drawCircle(c, r * 0.45, Paint()..color = Colors.black);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// 金属压印弹仓三角按钮。
class EjectArrowButton extends StatelessWidget {
  const EjectArrowButton({
    super.key,
    required this.onTap,
    this.tooltip = 'Eject / Queue',
  });

  final VoidCallback onTap;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CustomPaint(
                size: const Size(16, 16),
                painter: _EjectIconPainter(),
              ),
              const SizedBox(height: 3),
              Text(
                'EJECT',
                textScaler: TextScaler.noScaling,
                style: WalkmanColors.engravedCaps(
                  color: WalkmanColors.onEnamel.withValues(alpha: 0.85),
                  fontSize: 6.5,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EjectIconPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = WalkmanColors.onEnamel;
    final tri = Path()
      ..moveTo(size.width / 2, 1)
      ..lineTo(size.width - 1, size.height * 0.62)
      ..lineTo(1, size.height * 0.62)
      ..close();
    canvas.drawPath(tri, paint);
    canvas.drawRect(
      Rect.fromLTWH(1, size.height * 0.76, size.width - 2, size.height * 0.18),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// 机身丝印品牌字标（LEKIS）。
class WalkmanWordmark extends StatelessWidget {
  const WalkmanWordmark({
    super.key,
    this.text = 'LEKIS',
    this.fontSize = 24,
  });

  final String text;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      textScaler: TextScaler.noScaling,
      style: TextStyle(
        fontFamily: 'serif',
        fontWeight: FontWeight.w900,
        fontStyle: FontStyle.italic,
        fontSize: fontSize,
        letterSpacing: 2.2,
        color: const Color(0xFFF1F3F6),
        shadows: [
          Shadow(
            color: Colors.black.withValues(alpha: 0.35),
            offset: const Offset(0, 1.5),
            blurRadius: 2,
          ),
        ],
      ),
    );
  }
}
