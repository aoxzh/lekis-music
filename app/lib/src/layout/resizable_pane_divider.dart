// Draggable vertical divider handle for desktop split panes.
//
// Sits as a thin transparent overlay strip centered directly over an existing
// 1 dp hairline seam so idle layout is untouched (zero double borders, zero
// layout shift). Hovering shows the resizeColumn cursor and a subtle accent
// highlight; dragging smoothly updates the pane extent; double-clicking resets
// the pane to its default width.

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:material_ui/material_ui.dart';

import '../theme/theme.dart';

/// Interactive vertical sash handle for resizing an adjacent horizontal pane.
class PaneResizeHandle extends StatefulWidget {
  const PaneResizeHandle({
    super.key,
    required this.currentExtent,
    required this.onExtentChanged,
    this.onExtentChangeEnd,
    this.onReset,
    this.invertDelta = false,
    this.semanticLabel,
  });

  /// Hit area width in logical pixels, centered over the 1 dp seam.
  static const double hitWidth = 9;

  /// Current clamped logical width of the pane being resized.
  final double currentExtent;

  /// Called smoothly during drag with the desired unclamped target width.
  final ValueChanged<double> onExtentChanged;

  /// Called once when the horizontal drag completes or cancels.
  final VoidCallback? onExtentChangeEnd;

  /// Called on double-click to restore the default pane width.
  final VoidCallback? onReset;

  /// Set `true` for a right-edge pane (dragging right shrinks the pane).
  final bool invertDelta;

  /// Optional accessibility label describing what this divider resizes.
  final String? semanticLabel;

  @override
  State<PaneResizeHandle> createState() => _PaneResizeHandleState();
}

class _PaneResizeHandleState extends State<PaneResizeHandle> {
  bool _hovering = false;
  bool _dragging = false;
  double _dragStartExtent = 0;
  double _dragStartGlobalX = 0;

  void _handleDragStart(DragStartDetails details) {
    setState(() => _dragging = true);
    _dragStartExtent = widget.currentExtent;
    _dragStartGlobalX = details.globalPosition.dx;
  }

  void _handleDragUpdate(DragUpdateDetails details) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final rawDelta = details.globalPosition.dx - _dragStartGlobalX;
    final sign = (widget.invertDelta ? -1.0 : 1.0) * (rtl ? -1.0 : 1.0);
    widget.onExtentChanged(_dragStartExtent + rawDelta * sign);
  }

  void _handleDragEnd([DragEndDetails? _]) {
    if (_dragging) {
      setState(() => _dragging = false);
    }
    widget.onExtentChangeEnd?.call();
  }

  void _handleDragCancel() {
    if (_dragging) {
      setState(() => _dragging = false);
    }
    widget.onExtentChangeEnd?.call();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.lekisColors;
    final active = _hovering || _dragging;
    final lineWidth = _dragging ? 3.0 : (_hovering ? 2.0 : 0.0);
    final lineColor = _dragging
        ? colors.accent
        : colors.accent.withValues(alpha: 0.65);

    return Semantics(
      label: widget.semanticLabel,
      child: MouseRegion(
        cursor: SystemMouseCursors.resizeColumn,
        onEnter: (_) => setState(() => _hovering = true),
        onExit: (_) => setState(() => _hovering = false),
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          dragStartBehavior: DragStartBehavior.down,
          onHorizontalDragStart: _handleDragStart,
          onHorizontalDragUpdate: _handleDragUpdate,
          onHorizontalDragEnd: _handleDragEnd,
          onHorizontalDragCancel: _handleDragCancel,
          onDoubleTap: widget.onReset,
          child: SizedBox(
            width: PaneResizeHandle.hitWidth,
            child: Center(
              child: AnimatedContainer(
                duration: LekisMotion.fast,
                curve: Curves.easeOut,
                width: lineWidth,
                decoration: BoxDecoration(
                  color: active ? lineColor : Colors.transparent,
                ),
                child: active
                    ? Center(
                        child: Container(
                          width: _dragging ? 4 : 3,
                          height: 32,
                          decoration: BoxDecoration(
                            color: colors.accent,
                            borderRadius: BorderRadius.circular(
                              LekisRadius.pill,
                            ),
                          ),
                        ),
                      )
                    : null,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
