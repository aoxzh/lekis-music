import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:material_ui/material_ui.dart';

import '../walkman/walkman_keys.dart';
import 'cd_player_theme.dart';

/// 博朗 CD 机右侧控制栏上的水平药丸按键（带深色凹槽、顶缘高光、按下行程与机械卡扣音效）。
class CdPillKey extends StatefulWidget {
  const CdPillKey({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.palette,
    required this.onPressed,
    this.isAccent = false,
    this.active = false,
    this.keySounds = true,
    this.haptics = true,
    this.unit = 1.0,
  });

  final IconData icon;
  final String tooltip;
  final CdPlayerPalette palette;
  final VoidCallback onPressed;
  final bool isAccent;
  final bool active;
  final bool keySounds;
  final bool haptics;

  /// 等比缩放单位（约等于机身宽度的 1%，类似 CSS `cqw`）。
  final double unit;

  @override
  State<CdPillKey> createState() => _CdPillKeyState();
}

class _CdPillKeyState extends State<CdPillKey> {
  bool _pressed = false;

  void _onTapDown(TapDownDetails _) {
    setState(() => _pressed = true);
    WalkmanFeedback.playSound(
      MechSoundKindDto.keyDown,
      enabled: widget.keySounds,
    );
    WalkmanFeedback.hapticDown(enabled: widget.haptics);
  }

  void _onTapUp(TapUpDetails _) {
    setState(() => _pressed = false);
    WalkmanFeedback.playSound(
      MechSoundKindDto.keyUp,
      enabled: widget.keySounds,
    );
    WalkmanFeedback.hapticUp(enabled: widget.haptics);
    widget.onPressed();
  }

  void _onTapCancel() {
    if (_pressed) setState(() => _pressed = false);
  }

  @override
  Widget build(BuildContext context) {
    final u = widget.unit;
    final p = widget.palette;
    final pillH = (u * 3.1).clamp(9.0, 22.0);
    final pillW = (u * 9.8).clamp(22.0, 68.0);
    final iconSize = (u * 2.75).clamp(9.0, 18.0);
    final iconBoxW = (u * 4.0).clamp(10.0, 26.0);
    final gapW = (u * 0.7).clamp(2.0, 6.0);

    final topColor = widget.isAccent ? p.accentOrange : p.keyDarkTop;
    final bottomColor = widget.isAccent ? p.accentOrangeDeep : p.keyDarkBottom;

    return Tooltip(
      message: widget.tooltip,
      child: Semantics(
        button: true,
        label: widget.tooltip,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: _onTapDown,
          onTapUp: _onTapUp,
          onTapCancel: _onTapCancel,
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: (u * 0.95).clamp(2.5, 8.0)),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: iconBoxW,
                    child: Center(
                      child: Icon(
                        widget.icon,
                        size: iconSize,
                        color: widget.isAccent || widget.active
                            ? p.accentOrange
                            : p.inkPrimary.withValues(alpha: 0.85),
                      ),
                    ),
                  ),
                  SizedBox(width: gapW),
                  // 深色凹槽 + 凸起药丸键帽
                  Container(
                    width: pillW,
                    height: pillH,
                    padding: EdgeInsets.all((u * 0.24).clamp(1.0, 1.8)),
                    decoration: BoxDecoration(
                      color: p.slotWell,
                      borderRadius: BorderRadius.circular(pillH * 0.5),
                      boxShadow: [
                        BoxShadow(
                          color: p.chassisRimHighlight.withValues(alpha: 0.72),
                          offset: const Offset(0, 1),
                          blurRadius: 0.5,
                        ),
                      ],
                    ),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 65),
                      transform: Matrix4.translationValues(
                        0,
                        _pressed ? 1.1 : 0.0,
                        0,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(pillH * 0.45),
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: _pressed
                              ? [
                                  Color.lerp(topColor, Colors.black, 0.22)!,
                                  bottomColor,
                                ]
                              : [topColor, bottomColor],
                        ),
                        border: Border.all(
                          color: Colors.white.withValues(
                            alpha: widget.isAccent ? 0.34 : 0.16,
                          ),
                          width: 0.7,
                        ),
                        boxShadow: _pressed
                            ? const []
                            : [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.48),
                                  offset: const Offset(0, 1.4),
                                  blurRadius: 2.2,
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
      ),
    );
  }
}

/// 纵置滚花音量滚轮（`.wheel` / `.roller`）：
/// 支持上下拖拽与桌面滚轮微调，水平滚花纹路随音量实时上下滚动。
class CdVolumeRoller extends StatefulWidget {
  const CdVolumeRoller({
    super.key,
    required this.volume,
    required this.palette,
    required this.onChanged,
    required this.unit,
    this.haptics = true,
  });

  final double volume;
  final CdPlayerPalette palette;
  final ValueChanged<double> onChanged;
  final double unit;
  final bool haptics;

  @override
  State<CdVolumeRoller> createState() => _CdVolumeRollerState();
}

class _CdVolumeRollerState extends State<CdVolumeRoller> {
  int _lastDetent = -1;

  void _applyDelta(double deltaVolume) {
    final next = (widget.volume + deltaVolume).clamp(0.0, 1.0);
    final detent = (next * 20).round();
    if (detent != _lastDetent) {
      _lastDetent = detent;
      WalkmanFeedback.hapticTap(enabled: widget.haptics);
    }
    widget.onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final u = widget.unit;
    final p = widget.palette;
    final wheelW = (u * 12.2).clamp(28.0, 82.0);
    final wheelH = (u * 15.6).clamp(38.0, 108.0);
    final labelSize = (u * 2.5).clamp(8.5, 16.0);

    return Listener(
      onPointerSignal: (event) {
        if (event is PointerScrollEvent) {
          _applyDelta(-event.scrollDelta.dy / 600.0);
        }
      },
      child: Semantics(
        slider: true,
        label: context.l10n.pick('音量', 'Volume'),
        value: '${(widget.volume * 100).round()}%',
        increasedValue:
            '${((widget.volume + 0.05).clamp(0.0, 1.0) * 100).round()}%',
        decreasedValue:
            '${((widget.volume - 0.05).clamp(0.0, 1.0) * 100).round()}%',
        onIncrease: () => _applyDelta(0.05),
        onDecrease: () => _applyDelta(-0.05),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onVerticalDragUpdate: (d) => _applyDelta(-d.delta.dy / (wheelH * 1.6)),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // 顶部 '+' 蚀刻符号
              Text(
                '+',
                style: TextStyle(
                  fontSize: labelSize,
                  fontWeight: FontWeight.w700,
                  height: 1.0,
                  color: p.inkPrimary.withValues(alpha: 0.78),
                ),
              ),
              SizedBox(height: (u * 0.7).clamp(2.5, 6.0)),
              // 凹槽 + 滚动滚花圆柱
              Container(
                width: wheelW,
                height: wheelH,
                padding: EdgeInsets.all((u * 0.45).clamp(1.6, 3.2)),
                decoration: BoxDecoration(
                  color: p.slotWell,
                  borderRadius: BorderRadius.circular((u * 1.1).clamp(3.0, 7.0)),
                  boxShadow: [
                    BoxShadow(
                      color: p.chassisRimHighlight.withValues(alpha: 0.65),
                      offset: const Offset(0.5, 1.0),
                      blurRadius: 1.0,
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular((u * 0.8).clamp(2.0, 5.0)),
                  child: CustomPaint(
                    painter: _KnurledRollerPainter(volume: widget.volume),
                  ),
                ),
              ),
              SizedBox(height: (u * 0.7).clamp(2.5, 6.0)),
              // 底部 '-' 蚀刻符号
              Text(
                '−',
                style: TextStyle(
                  fontSize: labelSize,
                  fontWeight: FontWeight.w700,
                  height: 1.0,
                  color: p.inkPrimary.withValues(alpha: 0.78),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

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

    for (var y = offset - ridgePitch; y < size.height + ridgePitch; y += ridgePitch) {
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

/// 7 段斜体背光 LCD 液晶屏（曲目序号、播放状态、分秒计时、音量读数、循环/随机指示）。
class CdLcdDisplay extends StatelessWidget {
  const CdLcdDisplay({
    super.key,
    required this.palette,
    required this.isPlaying,
    required this.hasTrack,
    required this.trackIndex,
    required this.displaySeconds,
    this.isRemaining = false,
    required this.volumePercent,
    required this.repeat,
    required this.shuffle,
    required this.width,
    required this.height,
    required this.onTap,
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
  final double width;
  final double height;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      key: const ValueKey('cd-player.lcd'),
      onTap: onTap,
      child: Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: palette.lcdBg,
          borderRadius: BorderRadius.circular(height * 0.14),
          border: Border.all(
            color: Colors.black.withValues(alpha: 0.65),
            width: 1.0,
          ),
          boxShadow: [
            BoxShadow(
              color: palette.chassisRimHighlight.withValues(alpha: 0.72),
              offset: const Offset(0, 1),
              blurRadius: 0.5,
            ),
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.45),
              offset: const Offset(0, -0.8),
              blurRadius: 1.0,
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(height * 0.12),
          child: CustomPaint(
            painter: _CdLcdPainter(
              palette: palette,
              isPlaying: isPlaying,
              hasTrack: hasTrack,
              trackIndex: trackIndex,
              displaySeconds: displaySeconds,
              isRemaining: isRemaining,
              volumePercent: volumePercent,
              repeat: repeat,
              shuffle: shuffle,
            ),
          ),
        ),
      ),
    );
  }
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
      final active = hasTrack && (i < 3 || repeat != RepeatModeDto.off || shuffle != ShuffleModeDto.off);
      canvas.drawRect(
        Rect.fromLTWH(w * (0.045 + i * 0.018), barBaseY - barH, w * 0.011, barH),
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
        Rect.fromLTWH(statusRect.left, statusRect.top, statusRect.width * 0.34, statusRect.height),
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
    // 内部小电量/循环格
    final fillBars = repeat == RepeatModeDto.one
        ? 3
        : (repeat == RepeatModeDto.all || shuffle != ShuffleModeDto.off ? 2 : 1);
    for (var i = 0; i < 3; i++) {
      canvas.drawRect(
        Rect.fromLTWH(
          w * (0.816 + i * 0.038),
          h * 0.235,
          w * 0.026,
          h * 0.11,
        ),
        i < fillBars ? onPaint : offPaint,
      );
    }

    // 2 位音量数字（00..99，100 显示 99 或 HI，保持 2 位紧凑对齐）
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
      // 0: A (top)
      RRect.fromRectAndRadius(
        Rect.fromLTWH(gap, 0, rect.width - gap * 2, t),
        Radius.circular(t * 0.45),
      ),
      // 1: B (top-right)
      RRect.fromRectAndRadius(
        Rect.fromLTWH(rect.width - t, gap, t, halfH - gap * 1.4),
        Radius.circular(t * 0.45),
      ),
      // 2: C (bottom-right)
      RRect.fromRectAndRadius(
        Rect.fromLTWH(rect.width - t, halfH + gap * 0.4, t, halfH - gap * 1.4),
        Radius.circular(t * 0.45),
      ),
      // 3: D (bottom)
      RRect.fromRectAndRadius(
        Rect.fromLTWH(gap, rect.height - t, rect.width - gap * 2, t),
        Radius.circular(t * 0.45),
      ),
      // 4: E (bottom-left)
      RRect.fromRectAndRadius(
        Rect.fromLTWH(0, halfH + gap * 0.4, t, halfH - gap * 1.4),
        Radius.circular(t * 0.45),
      ),
      // 5: F (top-left)
      RRect.fromRectAndRadius(
        Rect.fromLTWH(0, gap, t, halfH - gap * 1.4),
        Radius.circular(t * 0.45),
      ),
      // 6: G (middle)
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

/// 桌面底部圆形凹陷“木质硬币按钮”（复刻左下/右下触感圆钮）。
class DeskCoinButton extends StatefulWidget {
  const DeskCoinButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.palette,
    required this.onPressed,
    this.active = false,
    this.keySounds = true,
    this.haptics = true,
  });

  final IconData icon;
  final String tooltip;
  final CdPlayerPalette palette;
  final VoidCallback onPressed;
  final bool active;
  final bool keySounds;
  final bool haptics;

  @override
  State<DeskCoinButton> createState() => _DeskCoinButtonState();
}

class _DeskCoinButtonState extends State<DeskCoinButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    return Tooltip(
      message: widget.tooltip,
      child: Semantics(
        button: true,
        label: widget.tooltip,
        child: GestureDetector(
          onTapDown: (_) {
            setState(() => _pressed = true);
            WalkmanFeedback.playSound(
              MechSoundKindDto.keyDown,
              enabled: widget.keySounds,
            );
            WalkmanFeedback.hapticTap(enabled: widget.haptics);
          },
          onTapUp: (_) {
            setState(() => _pressed = false);
            widget.onPressed();
          },
          onTapCancel: () {
            if (_pressed) setState(() => _pressed = false);
          },
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 80),
            width: 44,
            height: 44,
            transform: Matrix4.translationValues(0, _pressed ? 1.0 : 0.0, 0),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [p.coinTop, p.coinBottom],
              ),
              border: Border.all(
                color: widget.active
                    ? p.accentOrange.withValues(alpha: 0.72)
                    : p.chassisRimHighlight.withValues(alpha: 0.35),
                width: 1.2,
              ),
              boxShadow: _pressed
                  ? [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.22),
                        offset: const Offset(0, 1),
                        blurRadius: 2,
                      ),
                    ]
                  : [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.28),
                        offset: const Offset(2, 3),
                        blurRadius: 6,
                      ),
                      BoxShadow(
                        color: Colors.white.withValues(alpha: p.isDarkDesk ? 0.08 : 0.28),
                        offset: const Offset(-1, -1),
                        blurRadius: 2,
                      ),
                    ],
            ),
            child: Icon(
              widget.icon,
              size: 20,
              color: widget.active ? p.accentOrange : p.coinIcon,
            ),
          ),
        ),
      ),
    );
  }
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
          colors: [
            palette.deskLight,
            palette.deskBase,
            palette.deskDark,
          ],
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
