import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:material_ui/material_ui.dart';

import '../walkman/walkman_keys.dart';
import 'cd_player_theme.dart';

part 'cd_controls_painters.dart';

/// 博朗 CD 机右侧控制栏上的水平药丸按键（带深色凹槽、顶缘高光、按下行程、键盘焦点与机械卡扣音效）。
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
  bool _focused = false;

  void _activate() {
    WalkmanFeedback.playSound(
      MechSoundKindDto.keyDown,
      enabled: widget.keySounds,
    );
    WalkmanFeedback.hapticDown(enabled: widget.haptics);
    widget.onPressed();
  }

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
      child: FocusableActionDetector(
        onShowFocusHighlight: (focused) => setState(() => _focused = focused),
        shortcuts: const <ShortcutActivator, Intent>{
          SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
          SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
        },
        actions: <Type, Action<Intent>>{
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              _activate();
              return null;
            },
          ),
        },
        child: Semantics(
          button: true,
          selected: widget.active,
          label: widget.tooltip,
          onTap: _activate,
          excludeSemantics: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: _onTapDown,
            onTapUp: _onTapUp,
            onTapCancel: _onTapCancel,
            child: Padding(
              padding: EdgeInsets.symmetric(
                vertical: (u * 0.95).clamp(2.5, 8.0),
              ),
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
                    Container(
                      width: pillW,
                      height: pillH,
                      padding: EdgeInsets.all((u * 0.24).clamp(1.0, 1.8)),
                      decoration: BoxDecoration(
                        color: p.slotWell,
                        borderRadius: BorderRadius.circular(pillH * 0.5),
                        border: _focused
                            ? Border.all(color: p.accentOrange, width: 1.4)
                            : null,
                        boxShadow: [
                          BoxShadow(
                            color: p.chassisRimHighlight.withValues(
                              alpha: 0.72,
                            ),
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
      ),
    );
  }
}

/// 纵置滚花音量滚轮（`.wheel` / `.roller`）：
/// 支持上下拖拽、键盘方向键与桌面滚轮微调，水平滚花纹路随音量实时上下滚动。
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
  bool _focused = false;

  void _applyDelta(double deltaVolume) {
    final next = (widget.volume + deltaVolume).clamp(0.0, 1.0);
    final detent = (next * 20).round();
    if (detent != _lastDetent) {
      _lastDetent = detent;
      WalkmanFeedback.hapticTap(enabled: widget.haptics);
    }
    widget.onChanged(next);
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
      _applyDelta(0.05);
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
      _applyDelta(-0.05);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final u = widget.unit;
    final p = widget.palette;
    final wheelW = (u * 12.2).clamp(28.0, 82.0);
    final wheelH = (u * 15.6).clamp(38.0, 108.0);
    final labelSize = (u * 2.5).clamp(8.5, 16.0);

    return Focus(
      onFocusChange: (focused) => setState(() => _focused = focused),
      onKeyEvent: _onKey,
      child: Listener(
        onPointerSignal: (event) {
          if (event is PointerScrollEvent) {
            _applyDelta(-event.scrollDelta.dy / 600.0);
          }
        },
        child: Semantics(
          slider: true,
          label: l10n.pick('音量滚轮', 'Volume roller', zhTw: '音量滾輪', ja: '音量ローラー'),
          value: '${(widget.volume * 100).round()}%',
          increasedValue:
              '${((widget.volume + 0.05).clamp(0.0, 1.0) * 100).round()}%',
          decreasedValue:
              '${((widget.volume - 0.05).clamp(0.0, 1.0) * 100).round()}%',
          onIncrease: () => _applyDelta(0.05),
          onDecrease: () => _applyDelta(-0.05),
          excludeSemantics: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onVerticalDragUpdate: (d) =>
                _applyDelta(-d.delta.dy / (wheelH * 1.6)),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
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
                Container(
                  width: wheelW,
                  height: wheelH,
                  padding: EdgeInsets.all((u * 0.45).clamp(1.6, 3.2)),
                  decoration: BoxDecoration(
                    color: p.slotWell,
                    borderRadius: BorderRadius.circular(
                      (u * 1.1).clamp(3.0, 7.0),
                    ),
                    border: _focused
                        ? Border.all(color: p.accentOrange, width: 1.5)
                        : null,
                    boxShadow: [
                      BoxShadow(
                        color: p.chassisRimHighlight.withValues(alpha: 0.65),
                        offset: const Offset(0.5, 1.0),
                        blurRadius: 1.0,
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(
                      (u * 0.8).clamp(2.0, 5.0),
                    ),
                    child: RepaintBoundary(
                      child: CustomPaint(
                        painter: _KnurledRollerPainter(volume: widget.volume),
                      ),
                    ),
                  ),
                ),
                SizedBox(height: (u * 0.7).clamp(2.5, 6.0)),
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
      ),
    );
  }
}

/// 7 段斜体背光 LCD 液晶屏（曲目序号、播放状态、分秒计时、音量读数、循环/随机指示）。
class CdLcdDisplay extends StatefulWidget {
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
  State<CdLcdDisplay> createState() => _CdLcdDisplayState();
}

class _CdLcdDisplayState extends State<CdLcdDisplay> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final clampedSec = widget.displaySeconds.clamp(0, 5999);
    final mins = (clampedSec ~/ 60).clamp(0, 99);
    final secs = clampedSec % 60;
    final timeStr =
        '${widget.isRemaining ? '-' : ''}${mins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
    final stateStr = widget.isPlaying
        ? l10n.pick('播放中', 'Playing', zhTw: '播放中', ja: '再生中')
        : (widget.hasTrack
              ? l10n.pick('已暂停', 'Paused', zhTw: '已暫停', ja: '一時停止')
              : l10n.pick('停止', 'Stopped', zhTw: '停止', ja: '停止'));

    return FocusableActionDetector(
      onShowFocusHighlight: (focused) => setState(() => _focused = focused),
      shortcuts: const <ShortcutActivator, Intent>{
        SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
      },
      actions: <Type, Action<Intent>>{
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            widget.onTap();
            return null;
          },
        ),
      },
      child: Semantics(
        button: true,
        label: l10n.pick(
          'CD 液晶屏，第 ${widget.trackIndex} 轨，$stateStr',
          'CD LCD display, track ${widget.trackIndex}, $stateStr',
          zhTw: 'CD 液晶螢幕，第 ${widget.trackIndex} 軌，$stateStr',
          ja: 'CD 液晶ディスプレイ、トラック ${widget.trackIndex}、$stateStr',
        ),
        value: '$timeStr, ${widget.volumePercent}%',
        hint: l10n.pick(
          '点击切换已播时间与剩余时间',
          'Tap to toggle elapsed and remaining time',
          zhTw: '點擊切換已播時間與剩餘時間',
          ja: 'タップして経過時間と残り時間を切り替え',
        ),
        onTap: widget.onTap,
        excludeSemantics: true,
        child: GestureDetector(
          key: const ValueKey('cd-player.lcd'),
          onTap: widget.onTap,
          child: Container(
            width: widget.width,
            height: widget.height,
            decoration: BoxDecoration(
              color: widget.palette.lcdBg,
              borderRadius: BorderRadius.circular(widget.height * 0.14),
              border: Border.all(
                color: _focused
                    ? widget.palette.accentOrange
                    : Colors.black.withValues(alpha: 0.65),
                width: _focused ? 1.5 : 1.0,
              ),
              boxShadow: [
                BoxShadow(
                  color: widget.palette.chassisRimHighlight.withValues(
                    alpha: 0.72,
                  ),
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
              borderRadius: BorderRadius.circular(widget.height * 0.12),
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: _CdLcdPainter(
                    palette: widget.palette,
                    isPlaying: widget.isPlaying,
                    hasTrack: widget.hasTrack,
                    trackIndex: widget.trackIndex,
                    displaySeconds: widget.displaySeconds,
                    isRemaining: widget.isRemaining,
                    volumePercent: widget.volumePercent,
                    repeat: widget.repeat,
                    shuffle: widget.shuffle,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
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
  bool _focused = false;

  void _activate() {
    WalkmanFeedback.playSound(
      MechSoundKindDto.keyDown,
      enabled: widget.keySounds,
    );
    WalkmanFeedback.hapticTap(enabled: widget.haptics);
    widget.onPressed();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    return Tooltip(
      message: widget.tooltip,
      child: FocusableActionDetector(
        onShowFocusHighlight: (focused) => setState(() => _focused = focused),
        shortcuts: const <ShortcutActivator, Intent>{
          SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
          SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
        },
        actions: <Type, Action<Intent>>{
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              _activate();
              return null;
            },
          ),
        },
        child: Semantics(
          button: true,
          selected: widget.active,
          label: widget.tooltip,
          onTap: _activate,
          excludeSemantics: true,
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
                  color: _focused || widget.active
                      ? p.accentOrange.withValues(alpha: _focused ? 0.95 : 0.72)
                      : p.chassisRimHighlight.withValues(alpha: 0.35),
                  width: _focused ? 1.8 : 1.2,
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
                          color: Colors.white.withValues(
                            alpha: p.isDarkDesk ? 0.08 : 0.28,
                          ),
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
      ),
    );
  }
}
