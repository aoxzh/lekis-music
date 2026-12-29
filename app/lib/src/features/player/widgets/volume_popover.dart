// Desktop player bar volume popover + scroll-wheel volume nudge.
//
// Extracted from player_bar.dart to keep player_bar.dart compact (< 800 lines)
// and isolate volume state updates from the rest of the bar.

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:lekis/src/widgets/lekis_slider.dart';
import 'package:material_ui/material_ui.dart';

/// 桌面播放条音量按钮：点击向上弹出浮动竖向音量条，窄窗口不再被裁切；
/// 滚轮悬停在按钮或浮层上同样可直接微调音量。
class PlayerBarVolumePopoverButton extends ConsumerStatefulWidget {
  const PlayerBarVolumePopoverButton({
    super.key,
    required this.popoverKey,
  });

  final Key popoverKey;

  @override
  ConsumerState<PlayerBarVolumePopoverButton> createState() =>
      _PlayerBarVolumePopoverButtonState();
}

class _PlayerBarVolumePopoverButtonState
    extends ConsumerState<PlayerBarVolumePopoverButton> {
  final OverlayPortalController _portal = OverlayPortalController();
  final LayerLink _link = LayerLink();
  final FocusNode _popoverFocus = FocusNode(debugLabel: 'volume-popover');
  double _beforeMute = 1;

  @override
  void dispose() {
    _popoverFocus.dispose();
    super.dispose();
  }

  IconData _iconFor(double volume) => volume == 0
      ? Icons.volume_off_rounded
      : volume < 0.5
      ? Icons.volume_down_rounded
      : Icons.volume_up_rounded;

  void _toggleMute(double volume) {
    final actions = ref.read(playerActionsProvider);
    if (volume == 0) {
      actions.setVolume(_beforeMute > 0 ? _beforeMute : 1);
    } else {
      _beforeMute = volume;
      actions.setVolume(0);
    }
  }

  void _togglePopover() {
    setState(() {
      if (_portal.isShowing) {
        _portal.hide();
      } else {
        _portal.show();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _portal.isShowing) {
            _popoverFocus.requestFocus();
          }
        });
      }
    });
  }

  void _hidePopover() {
    if (!_portal.isShowing) return;
    setState(() => _portal.hide());
  }

  @override
  Widget build(BuildContext context) {
    final volume = ref.watch(playbackProvider.select((s) => s.volume));
    final colors = context.lekisColors;
    final percent = (volume.clamp(0.0, 1.0) * 100).round();

    return CompositedTransformTarget(
      link: _link,
      child: OverlayPortal(
        controller: _portal,
        overlayChildBuilder: (context) {
          final currentVol = ref
              .watch(playbackProvider.select((s) => s.volume))
              .clamp(0.0, 1.0);
          final currentPct = (currentVol * 100).round();
          return CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.escape): _hidePopover,
            },
            child: Focus(
              focusNode: _popoverFocus,
              autofocus: true,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onTap: _hidePopover,
                    ),
                  ),
                  CompositedTransformFollower(
                    link: _link,
                    showWhenUnlinked: false,
                    targetAnchor: Alignment.topCenter,
                    followerAnchor: Alignment.bottomCenter,
                    offset: const Offset(0, -LekisSpacing.sm),
                    child: PlayerBarWheelVolume(
                      child: Material(
                        key: widget.popoverKey,
                        elevation: 10,
                        shadowColor: colors.scrim,
                        color: colors.surfaceElevated,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(LekisRadius.lg),
                          side: BorderSide(color: colors.outline),
                        ),
                        child: IntrinsicWidth(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(
                              minWidth: 52,
                              maxWidth: 96,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: LekisSpacing.xs,
                                vertical: LekisSpacing.sm,
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    '$currentPct%',
                                    maxLines: 1,
                                    softWrap: false,
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelSmall
                                        ?.copyWith(
                                          color: colors.onSurfaceVariant,
                                          fontFeatures:
                                              LekisText.tabularFigures,
                                        ),
                                  ),
                                  const SizedBox(height: LekisSpacing.xs),
                                  SizedBox(
                                    width: 40,
                                    height: 136,
                                    child: RotatedBox(
                                      quarterTurns: 3,
                                      child: LekisSlider(
                                        value: currentVol,
                                        semanticFormatterCallback: (v) =>
                                            context.l10n.arb.playerVolume(
                                              (v * 100).round(),
                                            ),
                                        onChanged: (v) => ref
                                            .read(playerActionsProvider)
                                            .setVolume(v),
                                        trackHeight: LekisSliderGeometry.track,
                                        dense: true,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: LekisSpacing.xs),
                                  IconButton(
                                    tooltip: currentVol == 0
                                        ? context.l10n.unmute
                                        : context.l10n.mute,
                                    style: LekisButtonStyles.compactIcon(
                                      context,
                                    ),
                                    onPressed: () => _toggleMute(currentVol),
                                    icon: Icon(
                                      _iconFor(currentVol),
                                      color: currentVol == 0
                                          ? colors.onSurfaceVariant
                                          : colors.accent,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
        child: IconButton(
          tooltip: context.l10n.volumeTooltip(percent),
          isSelected: _portal.isShowing,
          onPressed: _togglePopover,
          icon: Icon(_iconFor(volume)),
          selectedIcon: Icon(_iconFor(volume)),
        ),
      ),
    );
  }
}

/// Mouse wheel over the volume control nudges the volume (desktop habit).
class PlayerBarWheelVolume extends ConsumerWidget {
  const PlayerBarWheelVolume({super.key, required this.child});

  final Widget child;

  static const double _step = 0.05;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Listener(
      onPointerSignal: (event) {
        if (event is! PointerScrollEvent) return;
        GestureBinding.instance.pointerSignalResolver.register(event, (e) {
          final dy = (e as PointerScrollEvent).scrollDelta.dy;
          if (dy == 0) return;
          final volume = ref.read(playbackProvider).volume;
          ref
              .read(playerActionsProvider)
              .setVolume((volume + (dy < 0 ? _step : -_step)).clamp(0.0, 1.0));
        });
      },
      child: child,
    );
  }
}
