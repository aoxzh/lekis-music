import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:lekis/src/bridge/core_api.dart' as core;
import 'package:lekis/src/bridge/dto.dart';

import 'cassette_painter.dart';
import 'reel_motion.dart';

/// 随身听琴键与微型按键符号。
enum WalkmanKeySymbol { stop, rew, play, ff, pause, prev, next }

/// 随身听触觉与机械音效统一触发器（测试 / 独占模式下自动静默容错）。
abstract final class WalkmanFeedback {
  static void playSound(MechSoundKindDto kind, {required bool enabled}) {
    if (!enabled) return;
    try {
      core.playMechSound(kind: kind);
    } catch (_) {
      // Widget 测试或桥接未初始化时静默忽略。
    }
  }

  static void hapticDown({required bool enabled}) {
    if (!enabled) return;
    HapticFeedback.mediumImpact();
  }

  static void hapticUp({required bool enabled}) {
    if (!enabled) return;
    HapticFeedback.lightImpact();
  }

  static void hapticTap({required bool enabled}) {
    if (!enabled) return;
    HapticFeedback.selectionClick();
  }
}

/// 机械锁止式琴键传输排键（REW / PLAY / FF / PAUSE / STOP·EJECT）。
///
/// 按下时 PLAY / PAUSE / REW / FF 会保持锁止下沉，松手或切换状态时带弹性回弹与机械音效；
/// [vertical] 为 `true` 时沿右侧银色饰条纵向排布（折叠屏 Cover 形态）。
class WalkmanTransportKeys extends StatelessWidget {
  const WalkmanTransportKeys({
    super.key,
    required this.transport,
    required this.onStop,
    required this.onRewind,
    required this.onPlay,
    required this.onFastForward,
    required this.onPause,
    this.keySounds = true,
    this.haptics = true,
    this.keyHeight = 58,
    this.vertical = false,
  });

  final WalkmanTransport transport;
  final VoidCallback onStop;
  final VoidCallback onRewind;
  final VoidCallback onPlay;
  final VoidCallback onFastForward;
  final VoidCallback onPause;
  final bool keySounds;
  final bool haptics;
  final double keyHeight;
  final bool vertical;

  @override
  Widget build(BuildContext context) {
    final cc = vertical ? WalkmanColors.engrave : const Color(0xFF9EA1A7);
    final keys = <Widget>[
      WalkmanDeckKey(
        key: const ValueKey('walkman.key.rew'),
        symbol: WalkmanKeySymbol.rew,
        caption: 'REW',
        latched: transport == WalkmanTransport.rewinding,
        onPress: onRewind,
        height: keyHeight,
        captionColor: cc,
        keySounds: keySounds,
        haptics: haptics,
      ),
      WalkmanDeckKey(
        key: const ValueKey('walkman.key.play'),
        symbol: WalkmanKeySymbol.play,
        caption: 'PLAY',
        latched:
            transport == WalkmanTransport.playing ||
            transport == WalkmanTransport.paused,
        onPress: onPlay,
        height: keyHeight,
        captionColor: cc,
        accent: true,
        keySounds: keySounds,
        haptics: haptics,
      ),
      WalkmanDeckKey(
        key: const ValueKey('walkman.key.ff'),
        symbol: WalkmanKeySymbol.ff,
        caption: 'FF',
        latched: transport == WalkmanTransport.fastForwarding,
        onPress: onFastForward,
        height: keyHeight,
        captionColor: cc,
        keySounds: keySounds,
        haptics: haptics,
      ),
      WalkmanDeckKey(
        key: const ValueKey('walkman.key.pause'),
        symbol: WalkmanKeySymbol.pause,
        caption: 'PAUSE',
        latched: transport == WalkmanTransport.paused,
        onPress: onPause,
        height: keyHeight,
        captionColor: cc,
        mark: const Color(0xFF3E9C5A),
        keySounds: keySounds,
        haptics: haptics,
      ),
      WalkmanDeckKey(
        key: const ValueKey('walkman.key.stop'),
        symbol: WalkmanKeySymbol.stop,
        caption: vertical ? 'STOP' : 'STOP·EJECT',
        latched: false,
        onPress: onStop,
        height: keyHeight,
        captionColor: cc,
        mark: const Color(0xFFC8352B),
        keySounds: keySounds,
        haptics: haptics,
      ),
    ];

    if (vertical) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (int i = 0; i < keys.length; i++) ...[
            if (i > 0) const SizedBox(height: 5),
            SizedBox(width: double.infinity, child: keys[i]),
          ],
        ],
      );
    }

    return RecessedBezel(
      borderRadius: 14,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
      child: Row(
        children: [
          for (int i = 0; i < keys.length; i++) ...[
            if (i > 0) const SizedBox(width: 6),
            Expanded(flex: i == 1 ? 135 : 100, child: keys[i]),
          ],
        ],
      ),
    );
  }
}

/// 单个金属琴键：按下瞬间即触发动作、震动与机械卡扣声，锁止态保持下压。
class WalkmanDeckKey extends StatefulWidget {
  const WalkmanDeckKey({
    super.key,
    required this.symbol,
    required this.caption,
    required this.latched,
    required this.onPress,
    this.height = 58,
    this.accent = false,
    this.mark,
    this.captionColor = const Color(0xFF9EA1A7),
    this.keySounds = true,
    this.haptics = true,
  });

  final WalkmanKeySymbol symbol;
  final String caption;
  final bool latched;
  final VoidCallback onPress;
  final double height;
  final bool accent;
  final Color? mark;
  final Color captionColor;
  final bool keySounds;
  final bool haptics;

  @override
  State<WalkmanDeckKey> createState() => _WalkmanDeckKeyState();
}

class _WalkmanDeckKeyState extends State<WalkmanDeckKey> {
  bool _pressed = false;

  void _handleDown() {
    setState(() => _pressed = true);
    WalkmanFeedback.hapticDown(enabled: widget.haptics);
    WalkmanFeedback.playSound(
      widget.symbol == WalkmanKeySymbol.stop
          ? MechSoundKindDto.autoStop
          : MechSoundKindDto.keyDown,
      enabled: widget.keySounds,
    );
    widget.onPress();
  }

  void _handleUp() {
    if (!_pressed) return;
    setState(() => _pressed = false);
    WalkmanFeedback.hapticUp(enabled: widget.haptics);
    WalkmanFeedback.playSound(
      MechSoundKindDto.keyUp,
      enabled: widget.keySounds,
    );
  }

  @override
  Widget build(BuildContext context) {
    final targetDepth = _pressed ? 1.0 : (widget.latched ? 0.72 : 0.0);
    return Semantics(
      button: true,
      label: widget.caption,
      selected: widget.latched,
      onTap: () {
        _handleDown();
        _handleUp();
      },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            widget.caption,
            textScaler: TextScaler.noScaling,
            style: WalkmanColors.engravedCaps(
              color: widget.captionColor,
              fontSize: 7.5,
              letterSpacing: 0.9,
            ),
            maxLines: 1,
            overflow: TextOverflow.fade,
            softWrap: false,
          ),
          const SizedBox(height: 3),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (_) => _handleDown(),
            onTapUp: (_) => _handleUp(),
            onTapCancel: _handleUp,
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: targetDepth),
              duration: const Duration(milliseconds: 90),
              curve: Curves.easeOutBack,
              builder: (context, depth, _) {
                return SizedBox(
                  width: double.infinity,
                  height: widget.height,
                  child: CustomPaint(
                    painter: _DeckKeyPainter(
                      symbol: widget.symbol,
                      depth: depth.clamp(0.0, 1.0),
                      accent: widget.accent,
                      latched: widget.latched,
                      mark: widget.mark,
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _DeckKeyPainter extends CustomPainter {
  const _DeckKeyPainter({
    required this.symbol,
    required this.depth,
    required this.accent,
    required this.latched,
    required this.mark,
  });

  final WalkmanKeySymbol symbol;
  final double depth;
  final bool accent;
  final bool latched;
  final Color? mark;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final travel = h * 0.16;
    final front = h * 0.17 * (1.0 - depth * 0.85);
    final top = travel * depth;
    final faceH = h - travel - h * 0.17;
    final rad = Radius.circular((w * 0.09).clamp(3.0, 8.0));

    // 键槽阴影
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(-1, top + 2, w + 2, faceH + front + 2),
        rad,
      ),
      Paint()..color = Colors.black.withValues(alpha: 0.7),
    );

    // 凸出前立面
    final frontRect = Rect.fromLTWH(
      0,
      top + faceH - rad.x,
      w,
      front + rad.x,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(frontRect, rad),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF8D9095), Color(0xFF55585C)],
        ).createShader(frontRect),
    );

    // 金属顶面
    final faceRect = Rect.fromLTWH(0, top, w, faceH);
    final faceR = RRect.fromRectAndRadius(faceRect, rad);
    final base = accent ? const Color(0xFFD9DBDE) : const Color(0xFFCFD1D5);
    final shade = 0.12 * depth;
    canvas.drawRRect(
      faceR,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color.lerp(const Color(0xFFF7F8F9), Colors.black, shade)!,
            Color.lerp(base, Colors.black, shade)!,
            Color.lerp(const Color(0xFFA9ACB1), Colors.black, shade)!,
          ],
        ).createShader(faceRect),
    );

    // 键帽顶部防滑细棱纹
    final ribPaint = Paint()
      ..color = Colors.black.withValues(alpha: 0.07)
      ..strokeWidth = 1.0;
    for (int i = 1; i <= 4; i++) {
      final y = top + faceH * 0.08 * i;
      canvas.drawLine(Offset(w * 0.12, y), Offset(w * 0.88, y), ribPaint);
    }

    // 键帽高光边框
    canvas.drawRRect(
      faceR.deflate(0.8),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1
        ..color = Colors.white.withValues(alpha: 0.78),
    );

    // 彩色标识条（PLAY 橙色 / PAUSE 绿色 / STOP 红色）
    if (accent || mark != null) {
      final barRect = Rect.fromLTWH(
        w * 0.18,
        top + faceH - h * 0.10,
        w * 0.64,
        math.max(2.0, h * 0.036),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(barRect, Radius.circular(h)),
        Paint()..color = mark ?? WalkmanColors.accent,
      );
    }

    // 键面符号
    final center = Offset(w / 2, top + faceH * 0.48);
    final s = math.min(w, faceH) * 0.17;
    final ink = (accent && latched)
        ? WalkmanColors.accentDeep
        : WalkmanColors.engrave;
    _drawKeySymbol(canvas, symbol, center, s, ink);
  }

  @override
  bool shouldRepaint(_DeckKeyPainter old) =>
      old.symbol != symbol ||
      old.depth != depth ||
      old.accent != accent ||
      old.latched != latched ||
      old.mark != mark;
}

/// 圆形镀铬微型点按按钮（AMS 切歌、计数器复位、曲目面板切换）。
class WalkmanMiniButton extends StatefulWidget {
  const WalkmanMiniButton({
    super.key,
    required this.caption,
    required this.onPress,
    this.symbol,
    this.icon,
    this.diameter = 30,
    this.enabled = true,
    this.active = false,
    this.captionColor = WalkmanColors.engrave,
    this.keySounds = true,
    this.haptics = true,
  });

  final String caption;
  final VoidCallback onPress;
  final WalkmanKeySymbol? symbol;
  final IconData? icon;
  final double diameter;
  final bool enabled;
  final bool active;
  final Color captionColor;
  final bool keySounds;
  final bool haptics;

  @override
  State<WalkmanMiniButton> createState() => _WalkmanMiniButtonState();
}

class _WalkmanMiniButtonState extends State<WalkmanMiniButton> {
  bool _pressed = false;

  void _triggerDown() {
    if (!widget.enabled) return;
    setState(() => _pressed = true);
    WalkmanFeedback.hapticTap(enabled: widget.haptics);
    WalkmanFeedback.playSound(
      MechSoundKindDto.keyUp,
      enabled: widget.keySounds,
    );
    widget.onPress();
  }

  void _triggerUp() {
    if (!_pressed) return;
    setState(() => _pressed = false);
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      enabled: widget.enabled,
      label: widget.caption,
      onTap: widget.enabled
          ? () {
              _triggerDown();
              _triggerUp();
            }
          : null,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (_) => _triggerDown(),
            onTapUp: (_) => _triggerUp(),
            onTapCancel: _triggerUp,
            child: SizedBox.square(
              dimension: widget.diameter,
              child: CustomPaint(
                painter: _MiniButtonPainter(
                  depth: _pressed ? 1.0 : 0.0,
                  symbol: widget.symbol,
                  enabled: widget.enabled,
                  active: widget.active,
                ),
                child: widget.icon == null
                    ? null
                    : Center(
                        child: Icon(
                          widget.icon,
                          size: widget.diameter * 0.46,
                          color: !widget.enabled
                              ? WalkmanColors.engraveLight
                              : (widget.active
                                    ? WalkmanColors.accentDeep
                                    : WalkmanColors.engrave),
                        ),
                      ),
              ),
            ),
          ),
          const SizedBox(height: 2.5),
          Text(
            widget.caption,
            textScaler: TextScaler.noScaling,
            style: WalkmanColors.engravedCaps(
              color: widget.captionColor,
              fontSize: 6.5,
              letterSpacing: 0.9,
            ),
            maxLines: 1,
          ),
        ],
      ),
    );
  }
}

class _MiniButtonPainter extends CustomPainter {
  const _MiniButtonPainter({
    required this.depth,
    required this.symbol,
    required this.enabled,
    required this.active,
  });

  final double depth;
  final WalkmanKeySymbol? symbol;
  final bool enabled;
  final bool active;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    canvas.drawCircle(
      c,
      r,
      Paint()..color = Colors.black.withValues(alpha: 0.6),
    );
    canvas.drawCircle(
      c + const Offset(0, 1.1),
      r,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9,
    );
    final capR = r * (0.84 - depth * 0.05);
    final capC = c + Offset(0, depth * 1.4);
    canvas.drawCircle(
      capC,
      capR,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.35, -0.45),
          radius: 1.3,
          colors: [
            Color.lerp(const Color(0xFFF2F3F5), Colors.black, depth * 0.15)!,
            const Color(0xFF9B9EA3),
          ],
        ).createShader(Rect.fromCircle(center: capC, radius: capR)),
    );
    if (symbol != null) {
      final ink = !enabled
          ? WalkmanColors.engraveLight
          : (active ? WalkmanColors.accentDeep : WalkmanColors.engrave);
      _drawKeySymbol(canvas, symbol!, capC, capR * 0.30, ink);
    }
  }

  @override
  bool shouldRepaint(_MiniButtonPainter old) =>
      old.depth != depth ||
      old.symbol != symbol ||
      old.enabled != enabled ||
      old.active != active;
}

void _drawKeySymbol(
  Canvas canvas,
  WalkmanKeySymbol symbol,
  Offset c,
  double s,
  Color ink,
) {
  final paint = Paint()..color = ink;
  Path tri(double cx, double dir) => Path()
    ..moveTo(cx - s * 0.8 * dir, c.dy - s)
    ..lineTo(cx + s * 0.8 * dir, c.dy)
    ..lineTo(cx - s * 0.8 * dir, c.dy + s)
    ..close();

  switch (symbol) {
    case WalkmanKeySymbol.stop:
      canvas.drawRect(
        Rect.fromLTWH(c.dx - s * 0.85, c.dy - s * 0.85, s * 1.7, s * 1.7),
        paint,
      );
    case WalkmanKeySymbol.play:
      canvas.drawPath(tri(c.dx + s * 0.1, 1), paint);
    case WalkmanKeySymbol.ff:
      canvas.drawPath(tri(c.dx - s * 0.7, 1), paint);
      canvas.drawPath(tri(c.dx + s * 0.7, 1), paint);
    case WalkmanKeySymbol.rew:
      canvas.drawPath(tri(c.dx - s * 0.7, -1), paint);
      canvas.drawPath(tri(c.dx + s * 0.7, -1), paint);
    case WalkmanKeySymbol.pause:
      canvas.drawRect(
        Rect.fromLTWH(c.dx - s * 0.8, c.dy - s, s * 0.55, s * 2),
        paint,
      );
      canvas.drawRect(
        Rect.fromLTWH(c.dx + s * 0.25, c.dy - s, s * 0.55, s * 2),
        paint,
      );
    case WalkmanKeySymbol.prev:
      canvas.drawRect(
        Rect.fromLTWH(c.dx - s * 1.25, c.dy - s, s * 0.3, s * 2),
        paint,
      );
      canvas.drawPath(tri(c.dx - s * 0.15, -1), paint);
      canvas.drawPath(tri(c.dx + s * 1.0, -1), paint);
    case WalkmanKeySymbol.next:
      canvas.drawPath(tri(c.dx - s * 1.0, 1), paint);
      canvas.drawPath(tri(c.dx + s * 0.15, 1), paint);
      canvas.drawRect(
        Rect.fromLTWH(c.dx + s * 0.95, c.dy - s, s * 0.3, s * 2),
        paint,
      );
  }
}
