import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/features/command_palette/command_palette.dart';
import 'package:lekis/src/features/library/widgets/track_tile.dart'
    show formatDuration;
import 'package:lekis/src/features/now_playing/fullscreen_stage_page.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/player/timer_display_mode.dart';
import 'package:lekis/src/features/settings/shortcuts_editor_dialog.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/platform/ui_profile.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/shell/nav_icon.dart' show lekisReduceMotion;
import 'package:lekis/src/theme/theme.dart';
import 'package:lekis/src/widgets/lekis_slider.dart';
import 'package:material_ui/material_ui.dart';

part 'player_shortcuts.dart';

/// Whether the platform has its own hardware/system volume UI.
bool get platformHasSystemVolume => UiProfile.current.hasSystemVolume;

const BoxConstraints _touchTarget = BoxConstraints(
  minWidth: LekisSizes.touchTargetMin,
  minHeight: LekisSizes.touchTargetMin,
);

// ---------------------------------------------------------------------------
// Buttons
// ---------------------------------------------------------------------------

/// Play / pause with a morphing icon. [filled] draws the big round button.
class PlayPauseButton extends ConsumerWidget {
  const PlayPauseButton({super.key, this.size, this.filled = false});

  final double? size;
  final bool filled;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (isPlaying, hasTrack, buffering) = ref.watch(
      playbackProvider.select((s) => (s.isPlaying, s.hasTrack, s.isBuffering)),
    );
    final actions = ref.read(playerActionsProvider);
    // Glyph swap: a quick scale-from-0.6 + fade (from 0 read as a blink);
    // instant under reduced motion.
    final icon = AnimatedSwitcher(
      duration: lekisReduceMotion(context) ? Duration.zero : LekisMotion.fast,
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, anim) => FadeTransition(
        opacity: anim,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.6, end: 1).animate(anim),
          child: child,
        ),
      ),
      child: Icon(
        isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
        key: ValueKey(isPlaying),
        size: size,
      ),
    );
    final tooltip = isPlaying
        ? context.l10n.arb.actionPause
        : context.l10n.arb.actionPlay;
    final onPressed = hasTrack ? actions.playPause : null;
    final scheme = Theme.of(context).colorScheme;
    final onMedia = context.lekisSurface.onMedia;
    Widget button;
    if (filled) {
      if (onMedia) {
        // Apple Music-inspired clean white transport icon over blurred
        // artwork with a subtle frosted glass hover/press halo (no harsh
        // opaque white disc clashing with the cover art).
        button = IconButton(
          tooltip: tooltip,
          onPressed: onPressed,
          style: IconButton.styleFrom(
            foregroundColor: Colors.white.withValues(alpha: 0.96),
            disabledForegroundColor: Colors.white.withValues(alpha: 0.34),
            hoverColor: Colors.white.withValues(alpha: 0.12),
            highlightColor: Colors.white.withValues(alpha: 0.18),
            shape: const CircleBorder(),
            padding: const EdgeInsets.all(LekisSpacing.sm),
          ),
          constraints: const BoxConstraints(
            minWidth: LekisSizes.touchTargetMin + LekisSpacing.md,
            minHeight: LekisSizes.touchTargetMin + LekisSpacing.md,
          ),
          iconSize: size,
          icon: icon,
        );
      } else {
        button = IconButton.filled(
          tooltip: tooltip,
          onPressed: onPressed,
          style: IconButton.styleFrom(
            backgroundColor: scheme.primary,
            foregroundColor: scheme.onPrimary,
          ),
          constraints: _touchTarget,
          iconSize: size,
          icon: icon,
        );
      }
    } else {
      button = IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        constraints: _touchTarget,
        iconSize: size,
        icon: icon,
      );
    }
    if (!buffering) return button;
    return Stack(
      alignment: Alignment.center,
      children: [
        button,
        IgnorePointer(
          child: SizedBox.square(
            dimension: (size ?? LekisSpacing.xl) + LekisSpacing.xl,
            child: const CircularProgressIndicator(
              strokeWidth: LekisSpacing.xxs,
            ),
          ),
        ),
      ],
    );
  }
}

class NextButton extends ConsumerWidget {
  const NextButton({super.key, this.size});
  final double? size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enabled = ref.watch(playbackProvider.select((s) => s.hasTrack));
    final onMedia = context.lekisSurface.onMedia;
    return IconButton(
      tooltip: context.l10n.arb.nowPlayingNext2,
      constraints: _touchTarget,
      iconSize: size,
      style: onMedia
          ? IconButton.styleFrom(
              foregroundColor: Colors.white.withValues(alpha: 0.92),
              disabledForegroundColor: Colors.white.withValues(alpha: 0.30),
              hoverColor: Colors.white.withValues(alpha: 0.10),
              highlightColor: Colors.white.withValues(alpha: 0.16),
            )
          : null,
      onPressed: enabled ? ref.read(playerActionsProvider).next : null,
      icon: const Icon(Icons.skip_next_rounded),
    );
  }
}

class PreviousButton extends ConsumerWidget {
  const PreviousButton({super.key, this.size});
  final double? size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enabled = ref.watch(playbackProvider.select((s) => s.canGoPrevious));
    final onMedia = context.lekisSurface.onMedia;
    return IconButton(
      tooltip: context.l10n.arb.nowPlayingPrevious,
      constraints: _touchTarget,
      iconSize: size,
      style: onMedia
          ? IconButton.styleFrom(
              foregroundColor: Colors.white.withValues(alpha: 0.92),
              disabledForegroundColor: Colors.white.withValues(alpha: 0.30),
              hoverColor: Colors.white.withValues(alpha: 0.10),
              highlightColor: Colors.white.withValues(alpha: 0.16),
            )
          : null,
      onPressed: enabled ? ref.read(playerActionsProvider).previous : null,
      icon: const Icon(Icons.skip_previous_rounded),
    );
  }
}

class ShuffleButton extends ConsumerWidget {
  const ShuffleButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(playbackProvider.select((s) => s.shuffle));
    final on = mode != ShuffleModeDto.off;
    final scheme = Theme.of(context).colorScheme;
    final onMedia = context.lekisSurface.onMedia;
    final (selectedIcon, tip) = switch (mode) {
      ShuffleModeDto.off => (
        Icons.shuffle_rounded,
        context.l10n.arb.playerEnableSmartShuffle,
      ),
      ShuffleModeDto.smart => (
        Icons.auto_awesome_rounded,
        context.l10n.arb.playerSmartShuffleTapForRandom,
      ),
      ShuffleModeDto.random => (
        Icons.shuffle_rounded,
        context.l10n.arb.playerRandomShuffleTapToTurn,
      ),
    };
    return IconButton(
      tooltip: tip,
      isSelected: on,
      constraints: _touchTarget,
      style: onMedia
          ? IconButton.styleFrom(
              backgroundColor: on
                  ? Colors.white.withValues(alpha: 0.16)
                  : Colors.transparent,
              hoverColor: Colors.white.withValues(alpha: on ? 0.22 : 0.10),
            )
          : null,
      onPressed: ref.read(playerActionsProvider).toggleShuffle,
      icon: Icon(
        Icons.shuffle_rounded,
        color: onMedia
            ? Colors.white.withValues(alpha: 0.50)
            : scheme.onSurface.withValues(alpha: 0.68),
      ),
      selectedIcon: Icon(
        selectedIcon,
        color: onMedia ? Colors.white : scheme.primary,
      ),
    );
  }
}

class RepeatButton extends ConsumerWidget {
  const RepeatButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(playbackProvider.select((s) => s.repeat));
    final on = mode != RepeatModeDto.off;
    final scheme = Theme.of(context).colorScheme;
    final onMedia = context.lekisSurface.onMedia;
    final (icon, selectedIcon, tip) = switch (mode) {
      RepeatModeDto.off => (
        Icons.repeat_rounded,
        Icons.repeat_rounded,
        context.l10n.arb.playerRepeatAll,
      ),
      RepeatModeDto.all => (
        Icons.repeat_rounded,
        Icons.repeat_rounded,
        context.l10n.arb.playerRepeatAllTapForRepeat,
      ),
      RepeatModeDto.one => (
        Icons.repeat_one_rounded,
        Icons.repeat_one_rounded,
        context.l10n.arb.playerRepeatOneTapToTurn,
      ),
    };
    return IconButton(
      tooltip: tip,
      isSelected: on,
      constraints: _touchTarget,
      style: onMedia
          ? IconButton.styleFrom(
              backgroundColor: on
                  ? Colors.white.withValues(alpha: 0.16)
                  : Colors.transparent,
              hoverColor: Colors.white.withValues(alpha: on ? 0.22 : 0.10),
            )
          : null,
      onPressed: ref.read(playerActionsProvider).cycleRepeat,
      icon: Icon(
        icon,
        color: onMedia
            ? Colors.white.withValues(alpha: 0.50)
            : scheme.onSurface.withValues(alpha: 0.68),
      ),
      selectedIcon: Icon(
        selectedIcon,
        color: onMedia ? Colors.white : scheme.primary,
      ),
    );
  }
}

/// Shuffle · previous · play/pause · next · repeat.
///
/// When playing a podcast episode, replaces Shuffle / Repeat with `-10s` / `+30s`
/// quick skip controls so listeners can jump around spoken content effortlessly.
class TransportControls extends ConsumerWidget {
  const TransportControls({
    super.key,
    this.large = false,
    this.showModes = true,
  });

  final bool large;
  final bool showModes;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final skip = large ? LekisSpacing.xxl + LekisSpacing.xs : null;
    final play = large ? LekisSpacing.xxxl : LekisSpacing.xl + LekisSpacing.xs;
    final isPodcast =
        showModes && ref.watch(playbackProvider.select((s) => s.isPodcast));
    final actions = ref.read(playerActionsProvider);
    final scheme = Theme.of(context).colorScheme;
    final muted = scheme.onSurface.withValues(alpha: 0.78);
    return Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (showModes)
          isPodcast
              ? IconButton(
                  key: const ValueKey('transport.podcast-replay-10'),
                  tooltip: context.l10n.arb.playerReplayN10Seconds,
                  constraints: _touchTarget,
                  onPressed: () =>
                      actions.seekRelative(const Duration(seconds: -10)),
                  icon: Icon(Icons.replay_10_rounded, color: muted),
                )
              : const ShuffleButton(),
        if (showModes)
          SizedBox(width: large ? LekisSpacing.lg : LekisSpacing.xs),
        PreviousButton(size: skip),
        SizedBox(width: large ? LekisSpacing.lg : LekisSpacing.xs),
        PlayPauseButton(size: play, filled: true),
        SizedBox(width: large ? LekisSpacing.lg : LekisSpacing.xs),
        NextButton(size: skip),
        if (showModes)
          SizedBox(width: large ? LekisSpacing.lg : LekisSpacing.xs),
        if (showModes)
          isPodcast
              ? IconButton(
                  key: const ValueKey('transport.podcast-forward-30'),
                  tooltip: context.l10n.arb.playerForwardN30Seconds,
                  constraints: _touchTarget,
                  onPressed: () =>
                      actions.seekRelative(const Duration(seconds: 30)),
                  icon: Icon(Icons.forward_30_rounded, color: muted),
                )
              : const RepeatButton(),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Seek bar
// ---------------------------------------------------------------------------

/// Seek slider with elapsed time and a trailing time that shows the track
/// length by default; tapping it toggles to the remaining time (Issue #21).
///
/// Watches only [throttledPositionProvider], so it rebuilds a few times per
/// second at most; while dragging it shows the local drag value.
class SeekBar extends ConsumerStatefulWidget {
  const SeekBar({super.key, this.inlineTimes = false});

  /// `true`: `0:12 ───●─── 3:45` on one row (desktop bar).
  /// `false`: times below the slider (Now Playing).
  final bool inlineTimes;

  /// Hover timestamp preview bubble shown above the desktop seekbar on pointer
  /// hover. Exposed for widget tests.
  static const Key hoverPreviewKey = ValueKey('player.seek.hover-preview');

  @override
  ConsumerState<SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends ConsumerState<SeekBar> {
  double? _dragMs;
  double? _hoverFraction;
  bool _hovered = false;

  void _updateHover(double localDx, double width) {
    if (width <= 0) return;
    final fraction = (localDx / width).clamp(0.0, 1.0);
    if (_hoverFraction == null || (fraction - _hoverFraction!).abs() > 0.002) {
      setState(() {
        _hovered = true;
        _hoverFraction = fraction;
      });
    }
  }

  void _clearHover() {
    if (!_hovered && _hoverFraction == null) return;
    setState(() {
      _hovered = false;
      _hoverFraction = null;
    });
  }

  Widget _buildDesktopInteractiveSlider({
    required BuildContext context,
    required Widget slider,
    required int duration,
  }) {
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    final isDark = theme.brightness == Brightness.dark;
    final previewFraction = _dragMs != null && duration > 0
        ? (_dragMs! / duration).clamp(0.0, 1.0)
        : _hoverFraction;
    final showPreview =
        duration > 0 &&
        (_hovered || _dragMs != null) &&
        previewFraction != null;

    return LayoutBuilder(
      builder: (context, sliderConstraints) {
        final width = sliderConstraints.maxWidth;
        final previewMs = previewFraction != null
            ? (previewFraction * duration).round()
            : 0;
        const estimatedPillHalf = 28.0;
        final centerX = previewFraction != null ? previewFraction * width : 0.0;
        final clampedLeft = width > estimatedPillHalf * 2
            ? (centerX - estimatedPillHalf).clamp(
                0.0,
                width - estimatedPillHalf * 2,
              )
            : 0.0;

        return MouseRegion(
          cursor: duration > 0 ? SystemMouseCursors.click : MouseCursor.defer,
          onHover: duration > 0
              ? (event) => _updateHover(event.localPosition.dx, width)
              : null,
          onExit: (_) => _clearHover(),
          child: SizedBox(
            height: 24,
            child: Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: [
                slider,
                if (showPreview)
                  Positioned(
                    left: clampedLeft,
                    top: -26,
                    child: IgnorePointer(
                      child: ExcludeSemantics(
                        child: Container(
                          key: SeekBar.hoverPreviewKey,
                          padding: const EdgeInsets.symmetric(
                            horizontal: LekisSpacing.sm,
                            vertical: LekisSpacing.xxs,
                          ),
                          decoration: BoxDecoration(
                            color: colors.surfaceElevated,
                            borderRadius: BorderRadius.circular(
                              LekisRadius.pill,
                            ),
                            border: Border.all(
                              color: colors.accent.withValues(
                                alpha: isDark ? 0.36 : 0.28,
                              ),
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: colors.scrim.withValues(
                                  alpha: isDark ? 0.36 : 0.14,
                                ),
                                blurRadius: 10,
                                offset: const Offset(0, 3),
                              ),
                            ],
                          ),
                          child: Text(
                            formatDuration(previewMs),
                            maxLines: 1,
                            softWrap: false,
                            style: LekisText.microBadge.copyWith(
                              fontSize: 11,
                              color: theme.colorScheme.onSurface,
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
    );
  }

  @override
  Widget build(BuildContext context) {
    final duration = ref.watch(playbackProvider.select((s) => s.durationMs));
    final position = ref.watch(throttledPositionProvider);
    final shown = (_dragMs ?? position.toDouble()).clamp(
      0.0,
      duration > 0 ? duration.toDouble() : 0.0,
    );
    final theme = Theme.of(context);
    final onMedia = context.lekisSurface.onMedia;
    final baseTimeStyle = widget.inlineTimes
        ? theme.textTheme.labelSmall
        : theme.textTheme.labelMedium;
    final timeStyle = baseTimeStyle?.copyWith(
      fontWeight: widget.inlineTimes ? null : FontWeight.w500,
      color: widget.inlineTimes
          ? theme.colorScheme.onSurfaceVariant
          : onMedia
          ? Colors.white.withValues(alpha: 0.62)
          : theme.colorScheme.onSurface.withValues(alpha: 0.78),
      letterSpacing: 0,
      fontFeatures: LekisText.tabularFigures,
    );

    final active = _hovered || _dragMs != null;
    final rawSlider = LekisSlider(
      value: shown,
      max: duration > 0 ? duration.toDouble() : 1,
      semanticFormatterCallback: (v) =>
          '${formatDuration(v.round())} / ${formatDuration(duration)}',
      onChangeStart: duration > 0 ? (v) => setState(() => _dragMs = v) : null,
      onChanged: duration > 0 ? (v) => setState(() => _dragMs = v) : null,
      onChangeEnd: duration > 0
          ? (v) {
              ref.read(playerActionsProvider).seek(v.round());
              setState(() => _dragMs = null);
            }
          : null,
      trackHeight: widget.inlineTimes && active
          ? LekisSliderGeometry.track + 1.0
          : LekisSliderGeometry.track,
      thumbRadius: _dragMs != null
          ? LekisSliderGeometry.thumbDragging
          : widget.inlineTimes && _hovered
          ? LekisSliderGeometry.thumb + 1.0
          : LekisSliderGeometry.thumb,
      overlayRadius: LekisSliderGeometry.overlayDense,
      dense: widget.inlineTimes,
      flush: !widget.inlineTimes,
    );

    final slider = widget.inlineTimes
        ? _buildDesktopInteractiveSlider(
            context: context,
            slider: rawSlider,
            duration: duration,
          )
        : rawSlider;

    final elapsed = Text(
      formatDuration(shown.round()),
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.visible,
      style: timeStyle,
    );
    final remaining = TrailingTimeText(
      key: const ValueKey('player.seek.trailing-time'),
      positionMs: shown.round(),
      durationMs: duration,
      format: formatDuration,
      style: timeStyle,
    );

    if (widget.inlineTimes) {
      // Scale-aware minimum width so digits never jitter during playback and
      // never wrap to two lines (e.g. `-0:5\n6`) under HiDPI text scaling on
      // Linux or hour-long tracks (`-1:05:23`). When the desktop player bar is
      // squeezed (e.g. 480–600 dp at 1.5x–2.0x text scale), cap each time slot
      // with FittedBox(scaleDown) so the row never overflows horizontally.
      final baseSize = timeStyle?.fontSize ?? LekisType.caption.size;
      final scaledSize = MediaQuery.textScalerOf(context).scale(baseSize);
      final hasHours = duration >= 3600000;
      final minTimeWidth = math.max(
        LekisSpacing.xxxl,
        (scaledSize * (hasHours ? 5.2 : 4.2)).ceilToDouble(),
      );
      return RepaintBoundary(
        child: LayoutBuilder(
          builder: (context, constraints) {
            const minSliderWidth = 48.0;
            final maxWidth = constraints.maxWidth;
            final spacious =
                !constraints.hasBoundedWidth ||
                maxWidth >=
                    minTimeWidth * 2 + LekisSpacing.md * 2 + minSliderWidth;
            if (spacious) {
              return Row(
                children: [
                  ConstrainedBox(
                    constraints: BoxConstraints(minWidth: minTimeWidth),
                    child: Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: elapsed,
                    ),
                  ),
                  const SizedBox(width: LekisSpacing.md),
                  Expanded(child: slider),
                  const SizedBox(width: LekisSpacing.md),
                  ConstrainedBox(
                    constraints: BoxConstraints(minWidth: minTimeWidth),
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: remaining,
                    ),
                  ),
                ],
              );
            }
            if (maxWidth < minSliderWidth + LekisSpacing.sm * 4) {
              return slider;
            }
            final gap = maxWidth < 200 ? LekisSpacing.xs : LekisSpacing.sm;
            final slotWidth = math.max(
              0.0,
              (maxWidth - gap * 2 - minSliderWidth) / 2,
            );
            return Row(
              children: [
                SizedBox(
                  width: slotWidth,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerEnd,
                    child: elapsed,
                  ),
                ),
                SizedBox(width: gap),
                Expanded(child: slider),
                SizedBox(width: gap),
                SizedBox(
                  width: slotWidth,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: remaining,
                  ),
                ),
              ],
            );
          },
        ),
      );
    }
    return RepaintBoundary(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          slider,
          const SizedBox(height: LekisSpacing.xs),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [elapsed, remaining],
          ),
        ],
      ),
    );
  }
}

/// Thin progress line (mini player). When [interactive], tapping or dragging
/// seeks; supports hover/drag thickening and thumb preview when [polished] is on.
class ThinProgressBar extends ConsumerStatefulWidget {
  const ThinProgressBar({
    super.key,
    this.interactive = false,
    this.polished = false,
    this.accentColor,
    this.trackColor,
    this.hitHeight,
    this.onDragPreview,
  });

  final bool interactive;

  /// Rounded pill track with hover thickening & glowing scrub thumb (used by
  /// the redesigned desktop mini-player window).
  final bool polished;
  final Color? accentColor;
  final Color? trackColor;
  final double? hitHeight;

  /// Optional callback reporting live drag fraction (0..1) or `null` when idle,
  /// so flanking timestamps can live-update while scrubbing.
  final ValueChanged<double?>? onDragPreview;

  @override
  ConsumerState<ThinProgressBar> createState() => _ThinProgressBarState();
}

class _ThinProgressBarState extends ConsumerState<ThinProgressBar> {
  double? _dragProgress;
  bool _hovered = false;

  void _preview(double dx, double width) {
    if (width <= 0) return;
    final duration = ref.read(playbackProvider).durationMs;
    if (duration <= 0) return;
    final next = (dx / width).clamp(0.0, 1.0);
    setState(() => _dragProgress = next);
    widget.onDragPreview?.call(next);
  }

  void _commit() {
    final value = _dragProgress;
    final duration = ref.read(playbackProvider).durationMs;
    if (mounted) setState(() => _dragProgress = null);
    widget.onDragPreview?.call(null);
    if (value == null || duration <= 0) return;
    ref.read(playerActionsProvider).seek((value * duration).round());
  }

  void _cancel() {
    if (mounted) setState(() => _dragProgress = null);
    widget.onDragPreview?.call(null);
  }

  @override
  Widget build(BuildContext context) {
    final progress = ref.watch(progressProvider);
    final shown = (_dragProgress ?? progress).clamp(0.0, 1.0);
    final colors = context.lekisColors;
    final accent = widget.accentColor ?? colors.accent;
    final track = widget.trackColor ?? colors.outline;

    if (!widget.interactive && !widget.polished) {
      return LinearProgressIndicator(
        value: shown,
        minHeight: LekisSpacing.xxs,
        color: accent,
        backgroundColor: track,
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final active = _hovered || _dragProgress != null;
        final Widget visual;
        if (widget.polished) {
          final barH = active ? 4.5 : 3.0;
          final thumbSize = _dragProgress != null
              ? 11.0
              : (_hovered ? 9.0 : 0.0);
          final animDuration = lekisReduceMotion(context)
              ? Duration.zero
              : const Duration(milliseconds: 120);
          visual = RepaintBoundary(
            child: Center(
              child: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.centerLeft,
                children: [
                  AnimatedContainer(
                    duration: animDuration,
                    width: width,
                    height: barH,
                    decoration: BoxDecoration(
                      color: track,
                      borderRadius: BorderRadius.circular(LekisRadius.pill),
                    ),
                  ),
                  AnimatedContainer(
                    duration: animDuration,
                    width: width * shown,
                    height: barH,
                    decoration: BoxDecoration(
                      color: accent,
                      borderRadius: BorderRadius.circular(LekisRadius.pill),
                    ),
                  ),
                  if (thumbSize > 0 && width > thumbSize)
                    Positioned(
                      left: (width * shown - thumbSize / 2).clamp(
                        0.0,
                        width - thumbSize,
                      ),
                      child: Container(
                        width: thumbSize,
                        height: thumbSize,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: accent,
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.85),
                            width: 1.2,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: accent.withValues(alpha: 0.45),
                              blurRadius: 6,
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
        } else {
          visual = Align(
            alignment: Alignment.bottomCenter,
            child: LinearProgressIndicator(
              value: shown,
              minHeight: LekisSpacing.xxs,
              color: accent,
              backgroundColor: track,
            ),
          );
        }

        return MouseRegion(
          cursor: widget.interactive
              ? SystemMouseCursors.click
              : MouseCursor.defer,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: widget.interactive
                ? (details) {
                    _preview(details.localPosition.dx, width);
                    _commit();
                  }
                : null,
            onHorizontalDragStart: widget.interactive
                ? (details) => _preview(details.localPosition.dx, width)
                : null,
            onHorizontalDragUpdate: widget.interactive
                ? (details) => _preview(details.localPosition.dx, width)
                : null,
            onHorizontalDragEnd: widget.interactive ? (_) => _commit() : null,
            onHorizontalDragCancel: widget.interactive ? _cancel : null,
            child: SizedBox(
              height: widget.hitHeight ?? LekisSizes.touchTargetMin / 2,
              child: visual,
            ),
          ),
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// Volume
// ---------------------------------------------------------------------------

class VolumeControl extends ConsumerStatefulWidget {
  const VolumeControl({
    super.key,
    this.width,
    this.showSlider = true,
    this.expand = false,
  });

  final double? width;

  /// `false` keeps only the mute button (narrow desktop windows).
  final bool showSlider;

  /// `true` stretches the slider across the full column width so its left
  /// mute icon and right track end align strictly with [SeekBar].
  final bool expand;

  @override
  ConsumerState<VolumeControl> createState() => _VolumeControlState();
}

class _VolumeControlState extends ConsumerState<VolumeControl> {
  double _beforeMute = 1;

  @override
  Widget build(BuildContext context) {
    final volume = ref.watch(playbackProvider.select((s) => s.volume));
    final actions = ref.read(playerActionsProvider);
    final icon = volume == 0
        ? Icons.volume_off_rounded
        : volume < 0.5
        ? Icons.volume_down_rounded
        : Icons.volume_up_rounded;
    void toggleMute() {
      if (volume == 0) {
        actions.setVolume(_beforeMute > 0 ? _beforeMute : 1);
      } else {
        _beforeMute = volume;
        actions.setVolume(0);
      }
    }

    if (widget.expand) {
      final onMedia = context.lekisSurface.onMedia;
      final iconColor = onMedia
          ? Colors.white.withValues(alpha: 0.64)
          : Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.76);
      return Row(
        children: [
          IconButton(
            tooltip: volume == 0 ? context.l10n.unmute : context.l10n.mute,
            style: LekisButtonStyles.compactIcon(context)
                .copyWith(alignment: AlignmentDirectional.centerStart),
            color: iconColor,
            onPressed: toggleMute,
            icon: Icon(icon),
          ),
          const SizedBox(width: LekisSpacing.xs),
          if (widget.showSlider)
            Expanded(
              child: LekisSlider(
                value: volume.clamp(0.0, 1.0),
                semanticFormatterCallback: (v) =>
                    context.l10n.arb.playerVolume((v * 100).round()),
                onChanged: actions.setVolume,
                trackHeight: LekisSliderGeometry.track,
                thumbRadius: LekisSliderGeometry.thumb,
                overlayRadius: LekisSliderGeometry.overlayDense,
                flush: true,
              ),
            ),
        ],
      );
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: volume == 0 ? context.l10n.unmute : context.l10n.mute,
          constraints: _touchTarget,
          onPressed: toggleMute,
          icon: Icon(icon),
        ),
        if (widget.showSlider)
          SizedBox(
            width: widget.width ?? LekisSizes.gridArtworkMin * 0.75,
            child: LekisSlider(
              value: volume.clamp(0.0, 1.0),
              semanticFormatterCallback: (v) =>
                  context.l10n.arb.playerVolume((v * 100).round()),
              onChanged: actions.setVolume,
              trackHeight: LekisSliderGeometry.track,
            ),
          ),
      ],
    );
  }
}
