part of 'cd_controls.dart';

class _KnurledRollerPainter extends CustomPainter {
  const _KnurledRollerPainter({required this.volume});

  final double volume;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    // 1. 滚花圆柱基底
    canvas.drawRect(rect, Paint()..color = const Color(0xFF232220));

    // 2. 随音量上下滚动的水平细密滚花脊线（复刻 repeating-linear-gradient + --offset）
    final ridgePitch = math.max(3.0, size.height / 21.0);
    final offset = (-volume * ridgePitch * 14.0) % ridgePitch;
    final hiPaint = Paint()..color = const Color(0xFF3E3D3A);
    final loPaint = Paint()..color = const Color(0xFF121210);

    for (
      var y = offset - ridgePitch;
      y < size.height + ridgePitch;
      y += ridgePitch
    ) {
      canvas.drawRect(
        Rect.fromLTWH(0, y, size.width, ridgePitch * 0.36),
        hiPaint,
      );
      canvas.drawRect(
        Rect.fromLTWH(0, y + ridgePitch * 0.68, size.width, ridgePitch * 0.30),
        loPaint,
      );
    }

    // 3. 纵向圆柱受光曲面阴影（中间受光、上下两端压暗形成真实鼓面感）
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xD80A0A09),
            Color(0x400A0A09),
            Color(0x22FFFFFF),
            Color(0x00FFFFFF),
            Color(0x520A0A09),
            Color(0xE00A0A09),
          ],
          stops: [0.0, 0.16, 0.36, 0.56, 0.84, 1.0],
        ).createShader(rect),
    );

    // 4. 左侧微弱斜向环境反射
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [
            Colors.white.withValues(alpha: 0.12),
            Colors.transparent,
            Colors.black.withValues(alpha: 0.28),
          ],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_KnurledRollerPainter old) => old.volume != volume;
}

class _CdLcdPainter extends CustomPainter {
  const _CdLcdPainter({
    required this.palette,
    required this.isPlaying,
    required this.hasTrack,
    required this.trackIndex,
    required this.displaySeconds,
    required this.isRemaining,
    required this.volumePercent,
    required this.repeat,
    required this.shuffle,
  });

  final CdPlayerPalette palette;
  final bool isPlaying;
  final bool hasTrack;
  final int trackIndex;
  final int displaySeconds;
  final bool isRemaining;
  final int volumePercent;
  final RepeatModeDto repeat;
  final ShuffleModeDto shuffle;

  // 7 段码位图：bit 0=A(top), 1=B(topRight), 2=C(botRight), 3=D(bot), 4=E(botLeft), 5=F(topLeft), 6=G(mid)
  static const List<int> _digitMasks = [
    0x3F, // 0
    0x06, // 1
    0x5B, // 2
    0x4F, // 3
    0x66, // 4
    0x6D, // 5
    0x7D, // 6
    0x07, // 7
    0x7F, // 8
    0x6F, // 9
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    final onPaint = Paint()
      ..color = palette.lcdSegmentOn
      ..style = PaintingStyle.fill;
    final glowPaint = Paint()
      ..color = palette.lcdGlow
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, h * 0.06);
    final offPaint = Paint()
      ..color = palette.lcdSegmentOff
      ..style = PaintingStyle.fill;

    // 左上微弱背光渐变玻璃反射
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: 0.08),
            Colors.transparent,
            Colors.black.withValues(alpha: 0.16),
          ],
          stops: const [0.0, 0.42, 1.0],
        ).createShader(Offset.zero & size),
    );

    // 1. 左侧微状态栏：信号/模式格 + 播放/暂停小图标 + 3 位曲目编号（001）
    final barBaseY = h * 0.42;
    for (var i = 0; i < 4; i++) {
      final barH = h * (0.07 + i * 0.032);
      final active =
          hasTrack &&
          (i < 3 ||
              repeat != RepeatModeDto.off ||
              shuffle != ShuffleModeDto.off);
      canvas.drawRect(
        Rect.fromLTWH(
          w * (0.045 + i * 0.018),
          barBaseY - barH,
          w * 0.011,
          barH,
        ),
        active ? onPaint : offPaint,
      );
    }

    // 播放/暂停/停止微图标
    final statusRect = Rect.fromLTWH(w * 0.135, h * 0.21, w * 0.046, h * 0.21);
    if (isPlaying) {
      final tri = Path()
        ..moveTo(statusRect.left, statusRect.top)
        ..lineTo(statusRect.right, statusRect.center.dy)
        ..lineTo(statusRect.left, statusRect.bottom)
        ..close();
      canvas.drawPath(tri, onPaint);
    } else if (hasTrack) {
      canvas.drawRect(
        Rect.fromLTWH(
          statusRect.left,
          statusRect.top,
          statusRect.width * 0.34,
          statusRect.height,
        ),
        onPaint,
      );
      canvas.drawRect(
        Rect.fromLTWH(
          statusRect.left + statusRect.width * 0.56,
          statusRect.top,
          statusRect.width * 0.34,
          statusRect.height,
        ),
        onPaint,
      );
    } else {
      canvas.drawRect(
        Rect.fromCenter(
          center: statusRect.center,
          width: statusRect.height * 0.8,
          height: statusRect.height * 0.8,
        ),
        offPaint,
      );
    }

    // 3 位小曲目编号（左下：001）
    final clampedTrack = trackIndex.clamp(0, 999);
    final tDigits = [
      (clampedTrack ~/ 100) % 10,
      (clampedTrack ~/ 10) % 10,
      clampedTrack % 10,
    ];
    final smallW = w * 0.048;
    final smallH = h * 0.34;
    for (var i = 0; i < 3; i++) {
      _drawSevenSegDigit(
        canvas,
        Rect.fromLTWH(w * (0.045 + i * 0.060), h * 0.53, smallW, smallH),
        tDigits[i],
        onPaint,
        offPaint,
        glowPaint,
      );
    }

    // 2. 中央大 7 段计时器（MM:SS，剩余时间模式在左侧亮起负号横段）
    if (isRemaining) {
      final minusRect = RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.214, h * 0.47, w * 0.028, math.max(1.4, h * 0.07)),
        Radius.circular(h * 0.03),
      );
      canvas.drawRRect(minusRect, glowPaint);
      canvas.drawRRect(minusRect, onPaint);
    }
    final clampedSec = displaySeconds.clamp(0, 5999);
    final mins = (clampedSec ~/ 60).clamp(0, 99);
    final secs = clampedSec % 60;
    final bigW = w * 0.095;
    final bigH = h * 0.64;
    final bigY = h * 0.18;

    _drawSevenSegDigit(
      canvas,
      Rect.fromLTWH(w * 0.255, bigY, bigW, bigH),
      mins ~/ 10,
      onPaint,
      offPaint,
      glowPaint,
    );
    _drawSevenSegDigit(
      canvas,
      Rect.fromLTWH(w * 0.370, bigY, bigW, bigH),
      mins % 10,
      onPaint,
      offPaint,
      glowPaint,
    );

    // 冒号
    final colonX = w * 0.492;
    final dotR = h * 0.045;
    canvas.drawCircle(Offset(colonX, h * 0.38), dotR, onPaint);
    canvas.drawCircle(Offset(colonX, h * 0.64), dotR, onPaint);

    _drawSevenSegDigit(
      canvas,
      Rect.fromLTWH(w * 0.525, bigY, bigW, bigH),
      secs ~/ 10,
      onPaint,
      offPaint,
      glowPaint,
    );
    _drawSevenSegDigit(
      canvas,
      Rect.fromLTWH(w * 0.640, bigY, bigW, bigH),
      secs % 10,
      onPaint,
      offPaint,
      glowPaint,
    );

    // 3. 右侧音量与循环指示（顶部模式点 + 底部小喇叭与 2 位音量读数）
    final badgeRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.80, h * 0.19, w * 0.145, h * 0.20),
      Radius.circular(h * 0.04),
    );
    canvas.drawRRect(
      badgeRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9
        ..color = (repeat != RepeatModeDto.off || shuffle != ShuffleModeDto.off)
            ? palette.lcdSegmentOn
            : palette.lcdSegmentOff,
    );
    final fillBars = repeat == RepeatModeDto.one
        ? 3
        : (repeat == RepeatModeDto.all || shuffle != ShuffleModeDto.off
              ? 2
              : 1);
    for (var i = 0; i < 3; i++) {
      canvas.drawRect(
        Rect.fromLTWH(w * (0.816 + i * 0.038), h * 0.235, w * 0.026, h * 0.11),
        i < fillBars ? onPaint : offPaint,
      );
    }

    // 2 位音量数字（00..99）
    final vol = volumePercent.clamp(0, 99);
    _drawSevenSegDigit(
      canvas,
      Rect.fromLTWH(w * 0.822, h * 0.53, smallW, smallH),
      vol ~/ 10,
      onPaint,
      offPaint,
      glowPaint,
    );
    _drawSevenSegDigit(
      canvas,
      Rect.fromLTWH(w * 0.884, h * 0.53, smallW, smallH),
      vol % 10,
      onPaint,
      offPaint,
      glowPaint,
    );
  }

  void _drawSevenSegDigit(
    Canvas canvas,
    Rect rect,
    int digit,
    Paint onPaint,
    Paint offPaint,
    Paint glowPaint,
  ) {
    final mask = _digitMasks[digit.clamp(0, 9)];
    final t = math.max(1.2, rect.height * 0.13);
    final gap = t * 0.28;
    final halfH = rect.height / 2;

    canvas.save();
    // 复刻原版 skewX(-5deg) 液晶斜体
    canvas.translate(rect.center.dx, rect.center.dy);
    canvas.skew(-0.088, 0);
    canvas.translate(-rect.width / 2, -rect.height / 2);

    final segments = <RRect>[
      RRect.fromRectAndRadius(
        Rect.fromLTWH(gap, 0, rect.width - gap * 2, t),
        Radius.circular(t * 0.45),
      ),
      RRect.fromRectAndRadius(
        Rect.fromLTWH(rect.width - t, gap, t, halfH - gap * 1.4),
        Radius.circular(t * 0.45),
      ),
      RRect.fromRectAndRadius(
        Rect.fromLTWH(rect.width - t, halfH + gap * 0.4, t, halfH - gap * 1.4),
        Radius.circular(t * 0.45),
      ),
      RRect.fromRectAndRadius(
        Rect.fromLTWH(gap, rect.height - t, rect.width - gap * 2, t),
        Radius.circular(t * 0.45),
      ),
      RRect.fromRectAndRadius(
        Rect.fromLTWH(0, halfH + gap * 0.4, t, halfH - gap * 1.4),
        Radius.circular(t * 0.45),
      ),
      RRect.fromRectAndRadius(
        Rect.fromLTWH(0, gap, t, halfH - gap * 1.4),
        Radius.circular(t * 0.45),
      ),
      RRect.fromRectAndRadius(
        Rect.fromLTWH(gap, halfH - t * 0.5, rect.width - gap * 2, t),
        Radius.circular(t * 0.45),
      ),
    ];

    for (var i = 0; i < 7; i++) {
      final lit = (mask & (1 << i)) != 0;
      if (lit) {
        canvas.drawRRect(segments[i], glowPaint);
        canvas.drawRRect(segments[i], onPaint);
      } else {
        canvas.drawRRect(segments[i], offPaint);
      }
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(_CdLcdPainter old) =>
      old.palette != palette ||
      old.isPlaying != isPlaying ||
      old.hasTrack != hasTrack ||
      old.trackIndex != trackIndex ||
      old.displaySeconds != displaySeconds ||
      old.isRemaining != isRemaining ||
      old.volumePercent != volumePercent ||
      old.repeat != repeat ||
      old.shuffle != shuffle;
}

/// 程序化自然木纹桌面背景：有机木纹纤维 + 左上方向窗光（24% 18%）+ 斜向光带 + 四周暗角。
class WoodDeskPainter extends CustomPainter {
  const WoodDeskPainter({required this.palette});

  final CdPlayerPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;

    // 1. 木面底色 + 左上方向暖光漫射（24% 18%）
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.52, -0.64),
          radius: 1.35,
          colors: [palette.deskLight, palette.deskBase, palette.deskDark],
          stops: const [0.0, 0.52, 1.0],
        ).createShader(rect),
    );

    // 2. 轻柔有机木纹曲线（无外部大图依赖、零加载延迟）
    final grainPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    const bands = 28;
    for (var i = 0; i < bands; i++) {
      final frac = i / bands;
      final baseY = size.height * frac;
      final alpha = 0.035 + 0.045 * (0.5 + 0.5 * math.sin(i * 1.7));
      grainPaint.color = palette.deskGrain.withValues(alpha: alpha);

      final path = Path();
      final amp = size.height * (0.012 + 0.010 * math.sin(i * 0.9));
      final phase = i * 0.85;
      path.moveTo(0, baseY + math.sin(phase) * amp);
      for (var step = 1; step <= 8; step++) {
        final x = size.width * (step / 8);
        final y =
            baseY +
            math.sin(phase + step * 0.72) * amp +
            math.cos(phase * 0.5 + step * 1.15) * (amp * 0.4);
        path.lineTo(x, y);
      }
      canvas.drawPath(path, grainPaint);
    }

    // 3. 斜向窗光光带（121deg，复刻 .desk:before）
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: const Alignment(-0.85, -1.0),
          end: const Alignment(0.85, 1.0),
          colors: [
            Colors.white.withValues(alpha: palette.isDarkDesk ? 0.05 : 0.14),
            Colors.transparent,
            Colors.white.withValues(alpha: palette.isDarkDesk ? 0.02 : 0.06),
            Colors.transparent,
            palette.deskVignette.withValues(
              alpha: palette.isDarkDesk ? 0.34 : 0.22,
            ),
          ],
          stops: const [0.0, 0.28, 0.44, 0.65, 1.0],
        ).createShader(rect),
    );

    // 4. 柔和边缘暗角，聚拢视线到桌面中央 CD 机
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          center: Alignment.center,
          radius: 0.96,
          colors: [
            Colors.transparent,
            palette.deskVignette.withValues(
              alpha: palette.isDarkDesk ? 0.45 : 0.28,
            ),
          ],
          stops: const [0.58, 1.0],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(WoodDeskPainter old) => old.palette != palette;
}
