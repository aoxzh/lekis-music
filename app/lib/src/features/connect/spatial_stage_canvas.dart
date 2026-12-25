// 多设备空间声场的交互式 2D 房间声场画布。
//
// 听音位固定在中心 `(0, 0)`：`+y` 为正前，`-y` 为正后，`+x` 为正右，`-x` 为正左。
// 每个参与声场的设备以可拖拽圆标显示：
//   - 点击节点：选中并触发该设备的定位测试音；
//   - 拖动节点：实时更新设备的 2D 房间坐标 `(x, y)`，切换为连续 VBAP 空间渲染。

import 'dart:math' as math;

import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../bridge/dto.dart' show SpatialRoleDto;
import '../../l10n/app_l10n.dart';
import '../../theme/theme.dart';
import 'connect_strings.dart';

/// 画布上的单个设备节点模型。
@immutable
class SpatialStageNode {
  const SpatialStageNode({
    required this.deviceId,
    required this.name,
    required this.role,
    required this.x,
    required this.y,
    required this.isLocal,
    required this.connected,
    required this.muted,
    this.rttMs,
  });

  final String deviceId;
  final String name;
  final SpatialRoleDto role;
  final double x;
  final double y;
  final bool isLocal;
  final bool connected;
  final bool muted;
  final int? rttMs;
}

/// 2D 房间声场雷达摆位画布。
class SpatialStageCanvas extends StatelessWidget {
  const SpatialStageCanvas({
    super.key,
    required this.nodes,
    required this.selectedId,
    required this.onSelect,
    required this.onMove,
    required this.onMoveEnd,
  });

  final List<SpatialStageNode> nodes;
  final String? selectedId;
  final ValueChanged<String> onSelect;
  final void Function(String deviceId, double x, double y) onMove;
  final VoidCallback onMoveEnd;

  @override
  Widget build(BuildContext context) {
    final colors = context.lekisColors;
    final theme = Theme.of(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final size = math.min(constraints.maxWidth, 240.0).clamp(180.0, 240.0);
        final half = size / 2;
        // 留出节点半径余量，避免贴边裁切。
        final usableRadius = half - 30.0;

        return Center(
          child: Semantics(
            container: true,
            explicitChildNodes: true,
            label: context.l10n.pick(
              '多设备空间声场平面图',
              'Multi-device spatial soundstage map',
              zhTw: '多裝置空間聲場平面圖',
              ja: 'マルチデバイス空間サウンドステージ',
            ),
            child: SizedBox(
              key: const ValueKey('spatial.stage-canvas'),
              width: size,
              height: size,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.surfaceVariant.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(LekisRadius.lg),
                  border: Border.all(
                    color: colors.outline.withValues(alpha: 0.7),
                  ),
                ),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(
                      child: CustomPaint(
                        painter: _StageGridPainter(
                          ringColor: colors.outline.withValues(alpha: 0.65),
                          accentColor: colors.accent,
                          nodes: nodes,
                          usableRadius: usableRadius,
                        ),
                      ),
                    ),
                    // 方位标记：前 / 后 / 左 / 右
                    _DirectionLabel(
                      alignment: Alignment.topCenter,
                      padding: const EdgeInsets.only(top: 6),
                      text: ConnectStrings.spatialFront,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    _DirectionLabel(
                      alignment: Alignment.bottomCenter,
                      padding: const EdgeInsets.only(bottom: 6),
                      text: ConnectStrings.spatialRear,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    _DirectionLabel(
                      alignment: Alignment.centerLeft,
                      padding: const EdgeInsets.only(left: 8),
                      text: ConnectStrings.spatialLeft,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    _DirectionLabel(
                      alignment: Alignment.centerRight,
                      padding: const EdgeInsets.only(right: 8),
                      text: ConnectStrings.spatialRight,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    // 中心听音位图标
                    Center(
                      child: Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: colors.accent.withValues(alpha: 0.14),
                          border: Border.all(
                            color: colors.accent.withValues(alpha: 0.45),
                          ),
                        ),
                        child: Icon(
                          Icons.headphones_rounded,
                          size: 18,
                          color: colors.accent,
                        ),
                      ),
                    ),
                    // 可拖拽设备节点
                    for (final node in nodes)
                      _DraggableSpeakerNode(
                        key: ValueKey('spatial.node.${node.deviceId}'),
                        node: node,
                        selected: node.deviceId == selectedId,
                        centerX: half,
                        centerY: half,
                        usableRadius: usableRadius,
                        onTap: () => onSelect(node.deviceId),
                        onDrag: (dx, dy) {
                          final nx = (node.x + dx / usableRadius).clamp(
                            -1.0,
                            1.0,
                          );
                          final ny = (node.y - dy / usableRadius).clamp(
                            -1.0,
                            1.0,
                          );
                          final r = math.sqrt(nx * nx + ny * ny);
                          if (r > 0.95) {
                            onMove(node.deviceId, nx / r * 0.95, ny / r * 0.95);
                          } else {
                            onMove(node.deviceId, nx, ny);
                          }
                        },
                        onDragEnd: onMoveEnd,
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _DirectionLabel extends StatelessWidget {
  const _DirectionLabel({
    required this.alignment,
    required this.padding,
    required this.text,
    required this.style,
  });

  final Alignment alignment;
  final EdgeInsets padding;
  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: alignment,
      child: Padding(
        padding: padding,
        child: Text(text, style: style),
      ),
    );
  }
}

class _DraggableSpeakerNode extends StatefulWidget {
  const _DraggableSpeakerNode({
    super.key,
    required this.node,
    required this.selected,
    required this.centerX,
    required this.centerY,
    required this.usableRadius,
    required this.onTap,
    required this.onDrag,
    required this.onDragEnd,
  });

  final SpatialStageNode node;
  final bool selected;
  final double centerX;
  final double centerY;
  final double usableRadius;
  final VoidCallback onTap;
  final void Function(double dx, double dy) onDrag;
  final VoidCallback onDragEnd;

  @override
  State<_DraggableSpeakerNode> createState() => _DraggableSpeakerNodeState();
}

class _DraggableSpeakerNodeState extends State<_DraggableSpeakerNode> {
  bool _focused = false;

  void _nudge(double dxNorm, double dyNorm) {
    widget.onDrag(dxNorm * widget.usableRadius, -dyNorm * widget.usableRadius);
    widget.onDragEnd();
  }

  KeyEventResult _handleKey(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    const step = 0.1;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.space) {
      widget.onTap();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft) {
      _nudge(-step, 0);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      _nudge(step, 0);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      _nudge(0, step);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      _nudge(0, -step);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final node = widget.node;
    final selected = widget.selected;
    final colors = context.lekisColors;
    final theme = Theme.of(context);
    const nodeWidth = 64.0;
    const nodeHeight = 52.0;

    final left = widget.centerX + node.x * widget.usableRadius - nodeWidth / 2;
    final top = widget.centerY - node.y * widget.usableRadius - 16.0;

    final badgeColor = node.muted
        ? colors.onSurfaceVariant.withValues(alpha: 0.45)
        : selected
        ? colors.accent
        : colors.surfaceElevated;
    final badgeTextColor = selected && !node.muted
        ? colors.onAccent
        : theme.colorScheme.onSurface;
    final borderColor = _focused || selected
        ? colors.accent
        : node.connected
        ? colors.accent.withValues(alpha: 0.55)
        : colors.outline;
    final posLabel =
        'X ${(node.x * 100).round()}%, Y ${(node.y * 100).round()}%';

    return Positioned(
      left: left,
      top: top,
      width: nodeWidth,
      height: nodeHeight,
      child: Focus(
        onFocusChange: (focused) => setState(() => _focused = focused),
        onKeyEvent: _handleKey,
        child: Semantics(
          button: true,
          selected: selected,
          label: '${node.name}, ${ConnectStrings.spatialRoleShort(node.role)}',
          value: node.muted
              ? '${l10n.pick('已静音', 'Muted', zhTw: '已靜音', ja: 'ミュート')} ($posLabel)'
              : posLabel,
          hint: l10n.pick(
            '点击选中并播放定位测试音，拖动或使用方向键移动声场位置',
            'Tap to select and ping speaker; drag or use arrow keys to reposition',
            zhTw: '點擊選取並播放定位測試音，拖曳或使用方向鍵移動聲場位置',
            ja: 'タップして選択・定位テスト音を再生、ドラッグまたは矢印キーで位置を調整',
          ),
          onTap: widget.onTap,
          customSemanticsActions: {
            CustomSemanticsAction(
              label: l10n.pick('向左移动', 'Move left', zhTw: '向左移動', ja: '左へ移動'),
            ): () =>
                _nudge(-0.15, 0),
            CustomSemanticsAction(
              label: l10n.pick('向右移动', 'Move right', zhTw: '向右移動', ja: '右へ移動'),
            ): () =>
                _nudge(0.15, 0),
            CustomSemanticsAction(
              label: l10n.pick(
                '向前移动',
                'Move forward',
                zhTw: '向前移動',
                ja: '前へ移動',
              ),
            ): () =>
                _nudge(0, 0.15),
            CustomSemanticsAction(
              label: l10n.pick('向后移动', 'Move back', zhTw: '向後移動', ja: '後ろへ移動'),
            ): () =>
                _nudge(0, -0.15),
          },
          excludeSemantics: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onTap,
            onPanUpdate: (details) =>
                widget.onDrag(details.delta.dx, details.delta.dy),
            onPanEnd: (_) => widget.onDragEnd(),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 120),
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: badgeColor,
                    border: Border.all(
                      color: borderColor,
                      width: _focused || selected ? 2.2 : 1.2,
                    ),
                    boxShadow: _focused || selected
                        ? [
                            BoxShadow(
                              color: colors.accent.withValues(alpha: 0.34),
                              blurRadius: 10,
                              spreadRadius: 1,
                            ),
                          ]
                        : null,
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    ConnectStrings.spatialRoleShort(node.role),
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: badgeTextColor,
                      fontWeight: FontWeight.w700,
                      fontSize: 10,
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  node.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontSize: 10,
                    color: selected
                        ? colors.accent
                        : theme.colorScheme.onSurface,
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

class _StageGridPainter extends CustomPainter {
  const _StageGridPainter({
    required this.ringColor,
    required this.accentColor,
    required this.nodes,
    required this.usableRadius,
  });

  final Color ringColor;
  final Color accentColor;
  final List<SpatialStageNode> nodes;
  final double usableRadius;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final ringPaint = Paint()
      ..color = ringColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;

    canvas.drawCircle(center, usableRadius * 0.5, ringPaint);
    canvas.drawCircle(center, usableRadius * 0.92, ringPaint);

    // 淡十字基准线
    final axisPaint = Paint()
      ..color = ringColor.withValues(alpha: 0.45)
      ..strokeWidth = 1;
    canvas.drawLine(
      Offset(center.dx - usableRadius * 0.92, center.dy),
      Offset(center.dx + usableRadius * 0.92, center.dy),
      axisPaint,
    );
    canvas.drawLine(
      Offset(center.dx, center.dy - usableRadius * 0.92),
      Offset(center.dx, center.dy + usableRadius * 0.92),
      axisPaint,
    );

    // 节点到中心听音位的声波指向连线
    final rayPaint = Paint()
      ..color = accentColor.withValues(alpha: 0.22)
      ..strokeWidth = 1.2;
    for (final n in nodes) {
      if (n.muted) continue;
      final pt = Offset(
        center.dx + n.x * usableRadius,
        center.dy - n.y * usableRadius,
      );
      canvas.drawLine(center, pt, rayPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _StageGridPainter oldDelegate) =>
      oldDelegate.ringColor != ringColor ||
      oldDelegate.accentColor != accentColor ||
      oldDelegate.nodes != nodes ||
      oldDelegate.usableRadius != usableRadius;
}
