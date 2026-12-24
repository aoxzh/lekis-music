import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'cassette_painter.dart';
import 'reel_motion.dart';

part 'walkman_vu_meter.dart';

/// 3 位机械滚轮式磁带计数器（黑底象牙白数字，逢 9 进位同步滚动）。
class WalkmanTapeCounter extends StatelessWidget {
  const WalkmanTapeCounter({
    super.key,
    required this.reels,
    this.digitWidth = 16,
  });

  final ReelMotion reels;
  final double digitWidth;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: SizedBox(
        width: digitWidth * 3 + 10,
        height: digitWidth * 1.42,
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
    const pad = 2.5;
    final dw = (size.width - pad * 2) / 3.0;
    final dh = size.height - pad * 2;
    final r = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(3.5),
    );
    canvas.drawRRect(r, Paint()..color = const Color(0xFF060709));

    final style = TextStyle(
      fontFamily: 'monospace',
      fontWeight: FontWeight.w700,
      fontSize: dh * 0.62,
      color: const Color(0xFFF0EBE0),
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
      final drumRect = Rect.fromLTWH(x + 0.8, pad, dw - 1.6, dh);
      canvas.save();
      canvas.clipRect(drumRect);
      canvas.drawRect(drumRect, Paint()..color = const Color(0xFF14161B));
      for (int k = 0; k <= 1; k++) {
        final digit = '${(whole + k) % 10}';
        final tp = TextPainter(
          text: TextSpan(text: digit, style: style),
          textDirection: TextDirection.ltr,
        )..layout();
        final dy = pad + (dh - tp.height) / 2 + (k - roll) * dh;
        tp.paint(canvas, Offset(x + (dw - tp.width) / 2, dy));
      }
      // 滚轮圆柱上下明暗弧度
      canvas.drawRect(
        drumRect,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: const [0.0, 0.28, 0.72, 1.0],
            colors: [
              Colors.black.withValues(alpha: 0.86),
              Colors.transparent,
              Colors.transparent,
              Colors.black.withValues(alpha: 0.86),
            ],
          ).createShader(drumRect),
      );
      canvas.restore();
    }

    // 顶部玻璃反光条与金属细边框
    canvas.drawLine(
      Offset(pad, pad + 0.6),
      Offset(size.width - pad, pad + 0.6),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.12)
        ..strokeWidth = 0.8,
    );
    canvas.drawRRect(
      r.deflate(0.45),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.14)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.85,
    );
  }

  @override
  bool shouldRepaint(_TapeCounterPainter old) => old.reels != reels;
}

/// 机身运行状态微灯（播放常亮暖橙红、暂停呼吸慢闪、快进/快退快闪、停止熄灭）。
class WalkmanStatusLed extends StatefulWidget {
  const WalkmanStatusLed({
    super.key,
    required this.transport,
    this.caption = 'OPERATE',
    this.captionColor = WalkmanColors.engraveLight,
    this.inline = false,
  });

  final WalkmanTransport transport;
  final String caption;
  final Color captionColor;
  final bool inline;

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
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncBlink();
  }

  @override
  void didUpdateWidget(WalkmanStatusLed oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.transport != widget.transport) _syncBlink();
  }

  void _syncBlink() {
    final reducedMotion =
        mounted && MediaQuery.disableAnimationsOf(context);
    final needsBlink =
        !reducedMotion &&
        (widget.transport == WalkmanTransport.paused ||
            widget.transport == WalkmanTransport.rewinding ||
            widget.transport == WalkmanTransport.fastForwarding);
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
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final lamp = AnimatedBuilder(
      animation: _blink,
      builder: (context, _) {
        final on = switch (widget.transport) {
          WalkmanTransport.playing => 1.0,
          WalkmanTransport.paused =>
            reducedMotion ? 0.55 : (_blink.value < 0.5 ? 1.0 : 0.15),
          WalkmanTransport.rewinding ||
          WalkmanTransport.fastForwarding =>
            reducedMotion
                ? 0.85
                : (((_blink.value * 6).floor().isEven) ? 1.0 : 0.25),
          WalkmanTransport.stopped => 0.0,
        };
        return SizedBox.square(
          dimension: 12,
          child: CustomPaint(painter: _LedPainter(on)),
        );
      },
    );
    if (widget.caption.isEmpty) {
      return lamp;
    }
    final label = Text(
      widget.caption,
      textScaler: TextScaler.noScaling,
      style: WalkmanColors.engravedCaps(
        color: widget.captionColor,
        fontSize: 6.5,
        letterSpacing: 1.0,
      ),
    );
    if (widget.inline) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [lamp, const SizedBox(width: 4), label],
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [lamp, const SizedBox(height: 1), label],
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
              WalkmanColors.led.withValues(alpha: 0.65 * on),
              Colors.transparent,
            ],
          ).createShader(Rect.fromCircle(center: c, radius: r)),
      );
    }
    canvas.drawCircle(c, r * 0.54, Paint()..color = const Color(0xFF1A0A07));
    canvas.drawCircle(
      c,
      r * 0.42,
      Paint()..color = WalkmanColors.led.withValues(alpha: on),
    );
    canvas.drawCircle(
      c - Offset(r * 0.14, r * 0.14),
      r * 0.13,
      Paint()..color = Colors.white.withValues(alpha: 0.2 + 0.55 * on),
    );
  }

  @override
  bool shouldRepaint(_LedPainter old) => old.on != on;
}

/// 精密 CNC 推子式输出电平滑杆（支持横向桌面卡座与纵向便携两种方向）。
class WalkmanVolumeSlider extends StatelessWidget {
  const WalkmanVolumeSlider({
    super.key,
    required this.value,
    required this.onChanged,
    this.axis = Axis.vertical,
  });

  final double value;
  final ValueChanged<double> onChanged;
  final Axis axis;

  void _updateHorizontal(double x, double width) {
    if (width <= 28) return;
    const pad = 14.0;
    final frac = ((x - pad) / (width - pad * 2)).clamp(0.0, 1.0);
    onChanged(frac);
  }

  void _updateVertical(double y, double height) {
    if (height <= 24) return;
    const pad = 12.0;
    final frac = 1.0 - ((y - pad) / (height - pad * 2)).clamp(0.0, 1.0);
    onChanged(frac);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final h = constraints.maxHeight;
        final horizontal = axis == Axis.horizontal;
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
            onTapDown: (d) => horizontal
                ? _updateHorizontal(d.localPosition.dx, w)
                : _updateVertical(d.localPosition.dy, h),
            onHorizontalDragUpdate: horizontal
                ? (d) => _updateHorizontal(d.localPosition.dx, w)
                : null,
            onVerticalDragUpdate: horizontal
                ? null
                : (d) => _updateVertical(d.localPosition.dy, h),
            child: CustomPaint(
              size: Size(w, h),
              painter: _VolumeSliderPainter(
                value.clamp(0.0, 1.0),
                horizontal: horizontal,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _VolumeSliderPainter extends CustomPainter {
  const _VolumeSliderPainter(this.value, {required this.horizontal});
  final double value;
  final bool horizontal;

  @override
  void paint(Canvas canvas, Size size) {
    if (horizontal) {
      _paintHorizontal(canvas, size);
    } else {
      _paintVertical(canvas, size);
    }
  }

  void _paintHorizontal(Canvas canvas, Size size) {
    if (size.width < 32) return;
    final cy = size.height * 0.56;
    const pad = 14.0;
    final left = pad;
    final right = size.width - pad;
    final span = right - left;

    // 精密刻度线
    final tickPaint = Paint()
      ..color = WalkmanColors.engraveLight.withValues(alpha: 0.45)
      ..strokeWidth = 0.9;
    for (int i = 0; i <= 10; i++) {
      final x = left + span * (i / 10.0);
      final major = i % 5 == 0;
      final len = major ? 5.0 : 3.0;
      canvas.drawLine(
        Offset(x, cy - 8.5 - len),
        Offset(x, cy - 8.5),
        tickPaint,
      );
    }

    // 铣削凹槽轨道
    final slot = RRect.fromRectAndRadius(
      Rect.fromLTRB(left, cy - 2.2, right, cy + 2.2),
      const Radius.circular(2.2),
    );
    canvas.drawRRect(slot, Paint()..color = const Color(0xFF090A0D));

    // 电平微光指示条
    final thumbX = left + span * value;
    if (value > 0.01) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(left + 1, cy - 1.2, thumbX, cy + 1.2),
          const Radius.circular(1.2),
        ),
        Paint()..color = WalkmanColors.accent.withValues(alpha: 0.78),
      );
    }
    canvas.drawRRect(
      slot,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.14)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8,
    );

    // 阳极氧化滚花金属推子帽
    final thumbRect = Rect.fromCenter(
      center: Offset(thumbX, cy),
      width: 22,
      height: math.min(size.height * 0.72, 20.0),
    );
    final thumbR = RRect.fromRectAndRadius(thumbRect, const Radius.circular(3));
    canvas.drawRRect(
      thumbR.shift(const Offset(0, 2)),
      Paint()..color = Colors.black.withValues(alpha: 0.62),
    );
    canvas.drawRRect(
      thumbR,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF565C68), Color(0xFF2F333C), Color(0xFF1D2027)],
        ).createShader(thumbRect),
    );
    canvas.drawRRect(
      thumbR.deflate(0.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.85
        ..color = Colors.white.withValues(alpha: 0.24),
    );
    // 防滑刻槽与橙色精准中线
    for (final dx in [-5.0, 5.0]) {
      canvas.drawLine(
        Offset(thumbX + dx, thumbRect.top + 3.5),
        Offset(thumbX + dx, thumbRect.bottom - 3.5),
        Paint()
          ..color = Colors.black.withValues(alpha: 0.45)
          ..strokeWidth = 1.0,
      );
    }
    canvas.drawLine(
      Offset(thumbX, thumbRect.top + 2.5),
      Offset(thumbX, thumbRect.bottom - 2.5),
      Paint()
        ..color = WalkmanColors.accent
        ..strokeWidth = 1.8,
    );
  }

  void _paintVertical(Canvas canvas, Size size) {
    if (size.height < 28) return;
    final cx = size.width / 2;
    const pad = 12.0;
    final trackTop = pad;
    final trackBot = size.height - pad;
    final trackH = trackBot - trackTop;

    final tickPaint = Paint()
      ..color = WalkmanColors.engraveLight.withValues(alpha: 0.45)
      ..strokeWidth = 0.9;
    for (int i = 0; i <= 10; i++) {
      final y = trackTop + trackH * (i / 10.0);
      final len = i % 5 == 0 ? 6.0 : 3.5;
      canvas.drawLine(Offset(cx - 8 - len, y), Offset(cx - 8, y), tickPaint);
      canvas.drawLine(Offset(cx + 8, y), Offset(cx + 8 + len, y), tickPaint);
    }

    final slot = RRect.fromRectAndRadius(
      Rect.fromLTRB(cx - 2.2, trackTop, cx + 2.2, trackBot),
      const Radius.circular(2.2),
    );
    canvas.drawRRect(slot, Paint()..color = const Color(0xFF090A0D));

    final thumbY = trackBot - trackH * value;
    if (value > 0.01) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(cx - 1.1, thumbY, cx + 1.1, trackBot - 1),
          const Radius.circular(1.1),
        ),
        Paint()..color = WalkmanColors.accent.withValues(alpha: 0.78),
      );
    }
    canvas.drawRRect(
      slot,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.14)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8,
    );

    final thumbRect = Rect.fromCenter(
      center: Offset(cx, thumbY),
      width: math.min(size.width * 0.72, 26.0),
      height: 16,
    );
    final thumbR = RRect.fromRectAndRadius(thumbRect, const Radius.circular(3));
    canvas.drawRRect(
      thumbR.shift(const Offset(0, 2)),
      Paint()..color = Colors.black.withValues(alpha: 0.62),
    );
    canvas.drawRRect(
      thumbR,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF565C68), Color(0xFF2F333C), Color(0xFF1D2027)],
        ).createShader(thumbRect),
    );
    canvas.drawRRect(
      thumbR.deflate(0.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.85
        ..color = Colors.white.withValues(alpha: 0.24),
    );
    canvas.drawLine(
      Offset(thumbRect.left + 3, thumbY),
      Offset(thumbRect.right - 3, thumbY),
      Paint()
        ..color = WalkmanColors.accent
        ..strokeWidth = 1.8,
    );
  }

  @override
  bool shouldRepaint(_VolumeSliderPainter old) =>
      old.value != value || old.horizontal != horizontal;
}

/// 精简阳极金属微型开关（顶栏机械音效 / 震动触感，不抢占前主面板）。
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
      child: InkWell(
        onTap: () {
          if (haptics) HapticFeedback.selectionClick();
          onChanged(!value);
        },
        borderRadius: BorderRadius.circular(5),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
          decoration: BoxDecoration(
            color: WalkmanColors.recess,
            borderRadius: BorderRadius.circular(5),
            border: Border.all(
              color: value
                  ? WalkmanColors.accent.withValues(alpha: 0.48)
                  : Colors.white.withValues(alpha: 0.12),
              width: 0.9,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 5,
                height: 5,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: value
                      ? WalkmanColors.accent
                      : WalkmanColors.engraveMuted,
                  boxShadow: value
                      ? [
                          BoxShadow(
                            color: WalkmanColors.accent.withValues(alpha: 0.7),
                            blurRadius: 4,
                          ),
                        ]
                      : null,
                ),
              ),
              const SizedBox(width: 5),
              Text(
                label,
                textScaler: TextScaler.noScaling,
                style: WalkmanColors.engravedCaps(
                  color: value
                      ? WalkmanColors.engrave
                      : WalkmanColors.engraveLight,
                  fontSize: 7,
                  letterSpacing: 1.0,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 精密阳极金属弹仓键（与磁带仓门齐平整合）。
class EjectArrowButton extends StatelessWidget {
  const EjectArrowButton({
    super.key,
    required this.onTap,
    this.tooltip = 'Eject / Queue',
    this.compact = false,
  });

  final VoidCallback onTap;
  final String tooltip;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 6 : 8,
            vertical: compact ? 4 : 5,
          ),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF31353F), Color(0xFF1F222A)],
            ),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.14),
              width: 0.85,
            ),
            boxShadow: const [
              BoxShadow(
                color: Color(0x80000000),
                blurRadius: 3,
                offset: Offset(0, 1.5),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              CustomPaint(
                size: Size(compact ? 10 : 11, compact ? 10 : 11),
                painter: _EjectIconPainter(),
              ),
              const SizedBox(width: 4),
              Text(
                'EJECT',
                textScaler: TextScaler.noScaling,
                style: WalkmanColors.engravedCaps(
                  color: WalkmanColors.engrave,
                  fontSize: compact ? 6.5 : 7.0,
                  letterSpacing: 1.0,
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
    final paint = Paint()..color = WalkmanColors.engrave;
    final tri = Path()
      ..moveTo(size.width / 2, 0.8)
      ..lineTo(size.width - 0.8, size.height * 0.62)
      ..lineTo(0.8, size.height * 0.62)
      ..close();
    canvas.drawPath(tri, paint);
    canvas.drawRect(
      Rect.fromLTWH(0.8, size.height * 0.76, size.width - 1.6, size.height * 0.18),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// 机身精密激光蚀刻品牌铭牌（LEKIS）。
class WalkmanWordmark extends StatelessWidget {
  const WalkmanWordmark({
    super.key,
    this.text = 'LEKIS',
    this.fontSize = 16,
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
        fontWeight: FontWeight.w800,
        fontSize: fontSize,
        letterSpacing: fontSize * 0.24,
        color: WalkmanColors.chromeHi,
        height: 1.0,
        shadows: [
          Shadow(
            color: Colors.black.withValues(alpha: 0.7),
            offset: const Offset(0, 1.2),
            blurRadius: 1.5,
          ),
        ],
      ),
    );
  }
}
