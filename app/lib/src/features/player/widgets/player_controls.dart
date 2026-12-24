import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/features/command_palette/command_palette.dart';
import 'package:lekis/src/features/library/widgets/track_tile.dart'
    show formatDuration;
import 'package:lekis/src/features/now_playing/fullscreen_stage_page.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/platform/ui_profile.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/shell/nav_icon.dart' show lekisReduceMotion;
import 'package:lekis/src/theme/theme.dart';
import 'package:lekis/src/widgets/lekis_slider.dart';
import 'package:material_ui/material_ui.dart';

/// Whether the platform has its own hardware/system volume UI.
bool get platformHasSystemVolume => UiProfile.current.hasSystemVolume;

const BoxConstraints _touchTarget = BoxConstraints(
  minWidth: LekisSizes.touchTargetMin,
  minHeight: LekisSizes.touchTargetMin,
);

// ---------------------------------------------------------------------------
// Keyboard
// ---------------------------------------------------------------------------

/// Returns the [EditableTextState] owning [FocusManager.primaryFocus], if any.
///
/// Flutter dispatches key events up the focus tree before handing unhandled
/// keys to [WidgetsApp]'s [DefaultTextEditingShortcuts] and the platform
/// text-input / IME pipeline. Ancestor shortcuts must check this and return
/// [KeyEventResult.ignored] while a text field is focused; otherwise keys like
/// Space (including CJK IME candidate confirmation) and arrow navigation are
/// swallowed before reaching the editor or OS IME.
EditableTextState? focusedEditableText() {
  final ctx = FocusManager.instance.primaryFocus?.context;
  if (ctx == null || !ctx.mounted) return null;
  if (ctx is StatefulElement && ctx.state is EditableTextState) {
    return ctx.state as EditableTextState;
  }
  return ctx.findAncestorStateOfType<EditableTextState>();
}

/// Media keys for a subtree: Space = play/pause, Ctrl/⌘+←/→ = previous/next,
/// Shift+←/→ = seek ∓10 s, Ctrl/⌘+↑/↓ = volume.
///
/// Yields Space and arrow-based shortcuts while a text field has focus so the
/// editor and platform IME (Windows / macOS / Linux) receive them untouched.
/// Dedicated hardware media keys remain active even while typing.
class PlayerShortcuts extends ConsumerWidget {
  const PlayerShortcuts({
    super.key,
    required this.child,
    this.autofocus = false,
  });

  final Widget child;
  final bool autofocus;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final actions = ref.read(playerActionsProvider);
    void volume(double delta) =>
        actions.setVolume(ref.read(playbackProvider).volume + delta);
    final mod = defaultTargetPlatform == TargetPlatform.macOS
        ? (LogicalKeyboardKey k) => SingleActivator(k, meta: true)
        : (LogicalKeyboardKey k) => SingleActivator(k, control: true);

    final mediaBindings = <ShortcutActivator, VoidCallback>{
      const SingleActivator(LogicalKeyboardKey.mediaPlayPause):
          actions.playPause,
      const SingleActivator(LogicalKeyboardKey.mediaTrackNext): actions.next,
      const SingleActivator(LogicalKeyboardKey.mediaTrackPrevious):
          actions.previous,
    };
    final navigationBindings = <ShortcutActivator, VoidCallback>{
      mod(LogicalKeyboardKey.arrowRight): actions.next,
      mod(LogicalKeyboardKey.arrowLeft): actions.previous,
      mod(LogicalKeyboardKey.arrowUp): () => volume(0.05),
      mod(LogicalKeyboardKey.arrowDown): () => volume(-0.05),
      const SingleActivator(LogicalKeyboardKey.arrowRight, shift: true): () =>
          actions.seekRelative(const Duration(seconds: 10)),
      const SingleActivator(LogicalKeyboardKey.arrowLeft, shift: true): () =>
          actions.seekRelative(const Duration(seconds: -10)),
      const SingleActivator(LogicalKeyboardKey.keyM): actions.toggleMute,
      if (UiProfile.current.isDesktop) ...{
        mod(LogicalKeyboardKey.keyK): () => showCommandPalette(context),
        mod(LogicalKeyboardKey.slash): () =>
            showKeyboardShortcutsDialog(context),
        const SingleActivator(LogicalKeyboardKey.slash, shift: true): () =>
            showKeyboardShortcutsDialog(context),
        const SingleActivator(LogicalKeyboardKey.f11): () {
          if (!ref.read(playbackProvider).hasTrack) return;
          final nav = Navigator.maybeOf(context, rootNavigator: true);
          if (nav == null) return;
          var alreadyOpen = false;
          nav.popUntil((route) {
            alreadyOpen = route.settings.name == '/fullscreen-stage';
            return true;
          });
          if (!alreadyOpen) {
            nav.push(FullscreenStagePage.route());
          }
        },
      },
    };
    const spaceActivator = SingleActivator(LogicalKeyboardKey.space);

    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      includeSemantics: false,
      onKeyEvent: (_, event) {
        final keyboard = HardwareKeyboard.instance;
        for (final entry in mediaBindings.entries) {
          if (entry.key.accepts(event, keyboard)) {
            entry.value();
            return KeyEventResult.handled;
          }
        }
        final editable = focusedEditableText();
        final isTextInput = editable != null && !editable.widget.readOnly;
        if (!isTextInput && spaceActivator.accepts(event, keyboard)) {
          actions.playPause();
          return KeyEventResult.handled;
        }
        if (editable != null) return KeyEventResult.ignored;
        for (final entry in navigationBindings.entries) {
          if (entry.key.accepts(event, keyboard)) {
            entry.value();
            return KeyEventResult.handled;
          }
        }
        return KeyEventResult.ignored;
      },
      child: Focus(autofocus: autofocus, child: child),
    );
  }
}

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
        ? context.l10n.pick('暂停', 'Pause')
        : context.l10n.pick('播放', 'Play');
    final onPressed = hasTrack ? actions.playPause : null;
    final scheme = Theme.of(context).colorScheme;
    final onMedia = context.lekisSurface.onMedia;
    Widget button;
    if (filled) {
      // 播放页深色媒体背景上使用高对比近白主圆盘 + 深色图标，并配轻微立体光边与投影，
      // 让主 CTA 成为清晰视觉锚点。
      final bg = onMedia ? scheme.onSurface : scheme.primary;
      final fg = onMedia ? scheme.surfaceDim : scheme.onPrimary;
      final filledButton = IconButton.filled(
        tooltip: tooltip,
        onPressed: onPressed,
        style: IconButton.styleFrom(
          backgroundColor: bg,
          foregroundColor: fg,
          side: onMedia
              ? BorderSide(
                  color: Colors.white.withValues(alpha: 0.45),
                  width: 0.8,
                )
              : null,
        ),
        constraints: _touchTarget,
        iconSize: size,
        icon: icon,
      );
      button = onMedia
          ? DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.38),
                    blurRadius: 18,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: filledButton,
            )
          : filledButton;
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
    return IconButton(
      tooltip: context.l10n.pick('下一首', 'Next'),
      constraints: _touchTarget,
      iconSize: size,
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
    return IconButton(
      tooltip: context.l10n.pick('上一首', 'Previous'),
      constraints: _touchTarget,
      iconSize: size,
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
    final (selectedIcon, tip) = switch (mode) {
      ShuffleModeDto.off => (
        Icons.shuffle_rounded,
        context.l10n.pick('开启智能随机', 'Enable smart shuffle'),
      ),
      ShuffleModeDto.smart => (
        Icons.auto_awesome_rounded,
        context.l10n.pick('智能随机（点击切纯随机）', 'Smart shuffle (tap for random)'),
      ),
      ShuffleModeDto.random => (
        Icons.shuffle_rounded,
        context.l10n.pick('纯随机（点击关闭）', 'Random shuffle (tap to turn off)'),
      ),
    };
    return IconButton(
      tooltip: tip,
      isSelected: on,
      constraints: _touchTarget,
      onPressed: ref.read(playerActionsProvider).toggleShuffle,
      icon: Icon(
        Icons.shuffle_rounded,
        color: scheme.onSurface.withValues(alpha: 0.68),
      ),
      selectedIcon: Icon(selectedIcon, color: scheme.primary),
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
    final (icon, selectedIcon, tip) = switch (mode) {
      RepeatModeDto.off => (
        Icons.repeat_rounded,
        Icons.repeat_rounded,
        context.l10n.pick('列表循环', 'Repeat all'),
      ),
      RepeatModeDto.all => (
        Icons.repeat_rounded,
        Icons.repeat_rounded,
        context.l10n.pick('列表循环（点击切单曲循环）', 'Repeat all (tap for repeat one)'),
      ),
      RepeatModeDto.one => (
        Icons.repeat_one_rounded,
        Icons.repeat_one_rounded,
        context.l10n.pick('单曲循环（点击关闭）', 'Repeat one (tap to turn off)'),
      ),
    };
    return IconButton(
      tooltip: tip,
      isSelected: on,
      constraints: _touchTarget,
      onPressed: ref.read(playerActionsProvider).cycleRepeat,
      icon: Icon(icon, color: scheme.onSurface.withValues(alpha: 0.68)),
      selectedIcon: Icon(selectedIcon, color: scheme.primary),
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
    final isPodcast = showModes &&
        ref.watch(playbackProvider.select((s) => s.isPodcast));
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
                  tooltip: context.l10n.pick('快退 10 秒', 'Replay 10 seconds'),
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
                  tooltip: context.l10n.pick('快进 30 秒', 'Forward 30 seconds'),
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

/// Seek slider with elapsed / remaining times.
///
/// Watches only [throttledPositionProvider], so it rebuilds a few times per
/// second at most; while dragging it shows the local drag value.
class SeekBar extends ConsumerStatefulWidget {
  const SeekBar({super.key, this.inlineTimes = false});

  /// `true`: `0:12 ───●─── 3:45` on one row (desktop bar).
  /// `false`: times below the slider (Now Playing).
  final bool inlineTimes;

  @override
  ConsumerState<SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends ConsumerState<SeekBar> {
  double? _dragMs;

  @override
  Widget build(BuildContext context) {
    final duration = ref.watch(playbackProvider.select((s) => s.durationMs));
    final position = ref.watch(throttledPositionProvider);
    final shown = (_dragMs ?? position.toDouble()).clamp(
      0.0,
      duration > 0 ? duration.toDouble() : 0.0,
    );
    final theme = Theme.of(context);
    final timeStyle = theme.textTheme.labelSmall?.copyWith(
      fontSize: widget.inlineTimes ? null : 12,
      fontWeight: widget.inlineTimes ? null : FontWeight.w500,
      color: widget.inlineTimes
          ? theme.colorScheme.onSurfaceVariant
          : theme.colorScheme.onSurface.withValues(alpha: 0.78),
      fontFeatures: LekisText.tabularFigures,
    );

    final slider = LekisSlider(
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
      trackHeight: LekisSliderGeometry.track,
      thumbRadius: _dragMs != null
          ? LekisSliderGeometry.thumbDragging
          : LekisSliderGeometry.thumb,
      overlayRadius: widget.inlineTimes
          ? LekisSliderGeometry.overlayDense
          : LekisSliderGeometry.overlayDense,
      dense: widget.inlineTimes,
      flush: !widget.inlineTimes,
    );

    final elapsed = Text(formatDuration(shown.round()), style: timeStyle);
    final remaining = Text(
      duration > 0 ? '-${formatDuration(duration - shown.round())}' : '--:--',
      style: timeStyle,
    );

    if (widget.inlineTimes) {
      // Fixed-width time labels with a gap, so the thumb never runs into the
      // text and the track doesn't jitter as the digits change.
      const timeWidth = LekisSpacing.xxxl;
      return Row(
        children: [
          SizedBox(
            width: timeWidth,
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: elapsed,
            ),
          ),
          const SizedBox(width: LekisSpacing.md),
          Expanded(child: slider),
          const SizedBox(width: LekisSpacing.md),
          SizedBox(
            width: timeWidth,
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: remaining,
            ),
          ),
        ],
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        slider,
        const SizedBox(height: LekisSpacing.xs),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [elapsed, remaining],
        ),
      ],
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
          final thumbSize = _dragProgress != null ? 11.0 : (_hovered ? 9.0 : 0.0);
          visual = Center(
            child: Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.centerLeft,
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 120),
                  width: width,
                  height: barH,
                  decoration: BoxDecoration(
                    color: track,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 120),
                  width: width * shown,
                  height: barH,
                  decoration: BoxDecoration(
                    color: accent,
                    borderRadius: BorderRadius.circular(99),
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
      final iconColor = Theme.of(
        context,
      ).colorScheme.onSurface.withValues(alpha: 0.76);
      return Row(
        children: [
          IconButton(
            tooltip: volume == 0 ? context.l10n.unmute : context.l10n.mute,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 36),
            padding: EdgeInsets.zero,
            alignment: AlignmentDirectional.centerStart,
            iconSize: 20,
            color: iconColor,
            onPressed: toggleMute,
            icon: Icon(icon),
          ),
          const SizedBox(width: LekisSpacing.xs),
          if (widget.showSlider)
            Expanded(
              child: LekisSlider(
                value: volume.clamp(0.0, 1.0),
                semanticFormatterCallback: (v) => context.l10n.pick(
                  '音量 ${(v * 100).round()}%',
                  'Volume ${(v * 100).round()}%',
                ),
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
              semanticFormatterCallback: (v) => context.l10n.pick(
                '音量 ${(v * 100).round()}%',
                'Volume ${(v * 100).round()}%',
              ),
              onChanged: actions.setVolume,
              trackHeight: LekisSliderGeometry.track,
            ),
          ),
      ],
    );
  }
}
