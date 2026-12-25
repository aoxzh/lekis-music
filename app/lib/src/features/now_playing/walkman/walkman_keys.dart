import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:lekis/src/bridge/core_api.dart' as core;
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/l10n/app_l10n.dart';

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

/// Hi-Fi 卡座轻触式精密金属传输键排（REW / PLAY / FF / PAUSE / STOP·EJECT）。
///
/// 按下时 PLAY / PAUSE / REW / FF 保持锁止下沉并点亮键帽微光 LED 缝灯，
/// 松手或切换状态时带阻尼回弹与机械卡扣音效。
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
    this.keyHeight = 46,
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
    final keys = <Widget>[
      WalkmanDeckKey(
        key: const ValueKey('walkman.key.rew'),
        symbol: WalkmanKeySymbol.rew,
        caption: 'REW',
        latched: transport == WalkmanTransport.rewinding,
        onPress: onRewind,
        height: keyHeight,
        mark: WalkmanColors.amberGlow,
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
        accent: true,
        mark: WalkmanColors.accent,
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
        mark: WalkmanColors.amberGlow,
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
        mark: WalkmanColors.ledGreen,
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
        mark: WalkmanColors.stopRed,
        permanentMark: true,
        keySounds: keySounds,
        haptics: haptics,
      ),
    ];

    if (vertical) {
      return RecessedBezel(
        borderRadius: 10,
        padding: const EdgeInsets.all(4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (int i = 0; i < keys.length; i++) ...[
              if (i > 0) const SizedBox(height: 4),
              SizedBox(width: double.infinity, child: keys[i]),
            ],
          ],
        ),
      );
    }

    return RecessedBezel(
      borderRadius: 10,
      padding: const EdgeInsets.fromLTRB(5, 5, 5, 5),
      child: Row(
        children: [
          for (int i = 0; i < keys.length; i++) ...[
            if (i > 0) const SizedBox(width: 4),
            Expanded(flex: i == 1 ? 132 : 100, child: keys[i]),
          ],
        ],
      ),
    );
  }
}

/// 单个阳极氧化深灰金属键帽（CNC 倒角 + 柔和凹面反光 + 嵌入式微光 LED 缝灯）。
class WalkmanDeckKey extends StatefulWidget {
  const WalkmanDeckKey({
    super.key,
    required this.symbol,
    required this.caption,
    required this.latched,
    required this.onPress,
    this.height = 46,
    this.accent = false,
    this.mark,
    this.permanentMark = false,
    this.captionColor = WalkmanColors.engraveLight,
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
  final bool permanentMark;
  final Color captionColor;
  final bool keySounds;
  final bool haptics;

  @override
  State<WalkmanDeckKey> createState() => _WalkmanDeckKeyState();
}

class _WalkmanDeckKeyState extends State<WalkmanDeckKey> {
  bool _pressed = false;
  bool _focused = false;

  String _semanticLabel(BuildContext context) {
    final l10n = context.l10n;
    return switch (widget.symbol) {
      WalkmanKeySymbol.rew => l10n.pick('快退', 'Rewind', zhTw: '倒轉', ja: '巻き戻し'),
      WalkmanKeySymbol.play => l10n.pick('播放', 'Play', zhTw: '播放', ja: '再生'),
      WalkmanKeySymbol.ff => l10n.pick(
        '快进',
        'Fast forward',
        zhTw: '快轉',
        ja: '早送り',
      ),
      WalkmanKeySymbol.pause => l10n.pick(
        '暂停',
        'Pause',
        zhTw: '暫停',
        ja: '一時停止',
      ),
      WalkmanKeySymbol.stop => l10n.pick(
        '停止 / 弹仓',
        'Stop / Eject',
        zhTw: '停止 / 退帶',
        ja: '停止 / イジェクト',
      ),
      WalkmanKeySymbol.prev => l10n.pick(
        '上一首',
        'Previous track',
        zhTw: '上一首',
        ja: '前の曲',
      ),
      WalkmanKeySymbol.next => l10n.pick(
        '下一首',
        'Next track',
        zhTw: '下一首',
        ja: '次の曲',
      ),
    };
  }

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
    final targetDepth = _pressed ? 1.0 : (widget.latched ? 0.68 : 0.0);
    final label = '${_semanticLabel(context)} (${widget.caption})';
    return FocusableActionDetector(
      onShowFocusHighlight: (focused) => setState(() => _focused = focused),
      shortcuts: const <ShortcutActivator, Intent>{
        SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
      },
      actions: <Type, Action<Intent>>{
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            _handleDown();
            _handleUp();
            return null;
          },
        ),
      },
      child: Semantics(
        button: true,
        label: label,
        selected: widget.latched,
        onTap: () {
          _handleDown();
          _handleUp();
        },
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => _handleDown(),
          onTapUp: (_) => _handleUp(),
          onTapCancel: _handleUp,
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: targetDepth),
            duration: const Duration(milliseconds: 95),
            curve: Curves.easeOutCubic,
            builder: (context, depth, _) {
              return DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(6),
                  border: _focused
                      ? Border.all(color: WalkmanColors.accent, width: 1.4)
                      : null,
                ),
                child: SizedBox(
                  width: double.infinity,
                  height: widget.height,
                  child: CustomPaint(
                    painter: _DeckKeyPainter(
                      symbol: widget.symbol,
                      caption: widget.caption,
                      depth: depth.clamp(0.0, 1.0),
                      accent: widget.accent,
                      latched: widget.latched,
                      mark: widget.mark,
                      permanentMark: widget.permanentMark,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _DeckKeyPainter extends CustomPainter {
  const _DeckKeyPainter({
    required this.symbol,
    required this.caption,
    required this.depth,
    required this.accent,
    required this.latched,
    required this.mark,
    required this.permanentMark,
  });

  final WalkmanKeySymbol symbol;
  final String caption;
  final double depth;
  final bool accent;
  final bool latched;
  final Color? mark;
  final bool permanentMark;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final travel = math.min(3.5, h * 0.09);
    final skirt = math.min(5.0, h * 0.12) * (1.0 - depth * 0.78);
    final top = travel * depth;
    final faceH = math.max(18.0, h - travel - math.min(5.0, h * 0.12));
    final rad = Radius.circular((math.min(w, h) * 0.11).clamp(3.0, 6.0));

    // 键槽底影
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(0, top + 1.5, w, faceH + skirt + 1.0),
        rad,
      ),
      Paint()..color = Colors.black.withValues(alpha: 0.78),
    );

    // 金属键帽前立面裙边
    final skirtRect = Rect.fromLTWH(0, top + faceH - rad.x, w, skirt + rad.x);
    canvas.drawRRect(
      RRect.fromRectAndRadius(skirtRect, rad),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF1A1D24), Color(0xFF0E1014)],
        ).createShader(skirtRect),
    );

    // 阳极氧化暗金属键帽顶面（按下时略暗，模拟沉入键槽阴影）
    final faceRect = Rect.fromLTWH(0, top, w, faceH);
    final faceR = RRect.fromRectAndRadius(faceRect, rad);
    final shade = 0.18 * depth;
    final topCol = accent ? const Color(0xFF3C414D) : const Color(0xFF333741);
    final midCol = accent ? const Color(0xFF2B2F39) : const Color(0xFF262932);
    final botCol = accent ? const Color(0xFF21242C) : const Color(0xFF1D2027);
    canvas.drawRRect(
      faceR,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color.lerp(topCol, Colors.black, shade)!,
            Color.lerp(midCol, Colors.black, shade)!,
            Color.lerp(botCol, Colors.black, shade)!,
          ],
        ).createShader(faceRect),
    );

    // CNC 顶部切边微高光
    canvas.drawRRect(
      faceR.deflate(0.55),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: 0.22 * (1.0 - depth * 0.4)),
            Colors.white.withValues(alpha: 0.04),
            Colors.black.withValues(alpha: 0.45),
          ],
        ).createShader(faceRect),
    );

    // 顶部细长微光 LED 状态缝灯（或 STOP 经典暗红丝印条）
    if (mark != null) {
      final pipW = math.min(w * 0.28, 16.0);
      final pipH = 2.2;
      final pipRect = Rect.fromCenter(
        center: Offset(w / 2, top + math.max(5.0, faceH * 0.17)),
        width: pipW,
        height: pipH,
      );
      final pipR = RRect.fromRectAndRadius(pipRect, const Radius.circular(1.5));
      if (latched) {
        canvas.drawRRect(
          pipR.inflate(2.5),
          Paint()
            ..color = mark!.withValues(alpha: 0.35)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
        );
        canvas.drawRRect(pipR, Paint()..color = mark!);
      } else if (permanentMark) {
        canvas.drawRRect(pipR, Paint()..color = mark!.withValues(alpha: 0.65));
      } else {
        canvas.drawRRect(pipR, Paint()..color = const Color(0xFF13151A));
      }
    }

    // 激光蚀刻功能符号
    final showCaption = faceH >= 34 && w >= 42;
    final symbolY = top + faceH * (showCaption ? 0.50 : 0.58);
    final s = math.min(w, faceH) * (showCaption ? 0.15 : 0.18);
    final ink = latched
        ? (mark ?? WalkmanColors.chromeHi)
        : (accent ? WalkmanColors.chromeHi : WalkmanColors.engrave);
    _drawKeySymbol(canvas, symbol, Offset(w / 2, symbolY), s, ink);

    // 键帽下方激光蚀刻微字标（如 PLAY / REW / STOP·EJECT）
    if (showCaption) {
      final tp = TextPainter(
        text: TextSpan(
          text: caption,
          style: WalkmanColors.engravedCaps(
            color: latched
                ? WalkmanColors.chromeHi.withValues(alpha: 0.9)
                : WalkmanColors.engraveLight,
            fontSize: (faceH * 0.15).clamp(6.0, 7.2),
            letterSpacing: 0.8,
          ),
        ),
        maxLines: 1,
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: w - 6);
      tp.paint(
        canvas,
        Offset((w - tp.width) / 2, top + faceH - tp.height - 4.0),
      );
    }
  }

  @override
  bool shouldRepaint(_DeckKeyPainter old) =>
      old.symbol != symbol ||
      old.caption != caption ||
      old.depth != depth ||
      old.accent != accent ||
      old.latched != latched ||
      old.mark != mark ||
      old.permanentMark != permanentMark;
}

/// 圆形阳极氧化微型点按按钮（AMS 切歌、计数器复位、顶栏功能键）。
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
    this.captionColor = WalkmanColors.engraveLight,
    this.showCaption = true,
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
  final bool showCaption;
  final bool keySounds;
  final bool haptics;

  @override
  State<WalkmanMiniButton> createState() => _WalkmanMiniButtonState();
}

class _WalkmanMiniButtonState extends State<WalkmanMiniButton> {
  bool _pressed = false;
  bool _focused = false;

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
    final btn = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => _triggerDown(),
      onTapUp: (_) => _triggerUp(),
      onTapCancel: _triggerUp,
      child: Container(
        width: widget.diameter,
        height: widget.diameter,
        decoration: _focused
            ? BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: WalkmanColors.accent, width: 1.5),
              )
            : null,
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
                        ? WalkmanColors.engraveMuted
                        : (widget.active
                              ? WalkmanColors.accent
                              : WalkmanColors.engrave),
                  ),
                ),
        ),
      ),
    );
    return FocusableActionDetector(
      enabled: widget.enabled,
      onShowFocusHighlight: (focused) => setState(() => _focused = focused),
      shortcuts: const <ShortcutActivator, Intent>{
        SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
      },
      actions: <Type, Action<Intent>>{
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            _triggerDown();
            _triggerUp();
            return null;
          },
        ),
      },
      child: Semantics(
        button: true,
        enabled: widget.enabled,
        selected: widget.active,
        label: widget.caption,
        onTap: widget.enabled
            ? () {
                _triggerDown();
                _triggerUp();
              }
            : null,
        excludeSemantics: true,
        child: widget.showCaption
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  btn,
                  const SizedBox(height: 2.5),
                  Text(
                    widget.caption,
                    textScaler: TextScaler.noScaling,
                    style: WalkmanColors.engravedCaps(
                      color: widget.active
                          ? WalkmanColors.accent
                          : widget.captionColor,
                      fontSize: 6.5,
                      letterSpacing: 0.9,
                    ),
                    maxLines: 1,
                  ),
                ],
              )
            : Tooltip(message: widget.caption, child: btn),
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

    // 圆形沉孔暗环
    canvas.drawCircle(c, r, Paint()..color = const Color(0xFF0A0B0E));
    canvas.drawCircle(
      c + const Offset(0, 0.7),
      r - 0.5,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.14)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8,
    );

    final capR = r * (0.86 - depth * 0.04);
    final capC = c + Offset(0, depth * 1.1);
    canvas.drawCircle(
      capC,
      capR,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.3, -0.45),
          radius: 1.25,
          colors: [
            Color.lerp(const Color(0xFF434855), Colors.black, depth * 0.2)!,
            const Color(0xFF23262F),
            const Color(0xFF171920),
          ],
        ).createShader(Rect.fromCircle(center: capC, radius: capR)),
    );
    canvas.drawCircle(
      capC,
      capR - 0.5,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.85
        ..color = active
            ? WalkmanColors.accent.withValues(alpha: 0.65)
            : Colors.white.withValues(alpha: 0.18),
    );

    if (symbol != null) {
      final ink = !enabled
          ? WalkmanColors.engraveMuted
          : (active ? WalkmanColors.accent : WalkmanColors.engrave);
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
        Rect.fromLTWH(c.dx - s * 0.82, c.dy - s * 0.82, s * 1.64, s * 1.64),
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
        Rect.fromLTWH(c.dx - s * 0.8, c.dy - s, s * 0.52, s * 2),
        paint,
      );
      canvas.drawRect(
        Rect.fromLTWH(c.dx + s * 0.28, c.dy - s, s * 0.52, s * 2),
        paint,
      );
    case WalkmanKeySymbol.prev:
      canvas.drawRect(
        Rect.fromLTWH(c.dx - s * 1.25, c.dy - s, s * 0.28, s * 2),
        paint,
      );
      canvas.drawPath(tri(c.dx - s * 0.15, -1), paint);
      canvas.drawPath(tri(c.dx + s * 1.0, -1), paint);
    case WalkmanKeySymbol.next:
      canvas.drawPath(tri(c.dx - s * 1.0, 1), paint);
      canvas.drawPath(tri(c.dx + s * 0.15, 1), paint);
      canvas.drawRect(
        Rect.fromLTWH(c.dx + s * 0.97, c.dy - s, s * 0.28, s * 2),
        paint,
      );
  }
}
