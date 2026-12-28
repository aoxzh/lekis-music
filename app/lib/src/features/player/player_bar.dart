import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/features/connect/connect_strings.dart';
import 'package:lekis/src/features/connect/device_picker.dart';
import 'package:lekis/src/features/connect/remote_now_playing_bar.dart';
import 'package:lekis/src/features/desktop_lyrics/desktop_lyrics_controller.dart';
import 'package:lekis/src/features/desktop_lyrics/desktop_lyrics_strings.dart';
import 'package:lekis/src/features/library/library_providers.dart'
    show SimpleValue;
import 'package:lekis/src/features/mini_mode/mini_mode_controller.dart';
import 'package:lekis/src/features/library/widgets/track_actions.dart'
    show LovedButton;
import 'package:lekis/src/features/now_playing/fullscreen_stage_page.dart';
import 'package:lekis/src/features/now_playing/now_playing_providers.dart';
import 'package:lekis/src/features/now_playing/now_playing_tint.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/player/queue_view.dart';
import 'package:lekis/src/features/player/sleep_timer.dart';
import 'package:lekis/src/features/player/widgets/current_track.dart';
import 'package:lekis/src/features/player/widgets/player_controls.dart';
import 'package:lekis/src/features/settings/settings_providers.dart'
    show playbackOutputProvider;
import 'package:lekis/src/bridge/dto.dart' show OutputModeDto;
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/platform/ui_profile.dart';
import 'package:lekis/src/shell/routes.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:lekis/src/widgets/lekis_slider.dart';
import 'package:lekis/src/widgets/action_menu.dart';
import 'package:material_ui/material_ui.dart';

/// What the desktop right-hand context panel shows (Spotify's "lyrics" /
/// "queue" buttons in the player bar toggle it). `null` = closed.
enum DesktopSidePane { lyrics, queue }

/// Open desktop side pane, toggled from the player bar.
final desktopSidePaneProvider =
    NotifierProvider<SimpleValue<DesktopSidePane?>, DesktopSidePane?>(
      () => SimpleValue<DesktopSidePane?>(null),
    );

/// Desktop player bar along the bottom of the window, Spotify / Apple Music
/// style:
/// `[artwork  title/artist  ♡] [transport + seek] [lyrics queue device volume]`.
///
/// Only the artwork / title block opens Now Playing; the rest of the bar is
/// controls, so a stray click between buttons does nothing.
class PlayerBar extends ConsumerWidget {
  const PlayerBar({super.key, this.sidePanel = false});

  /// Whether the window has the right-hand context panel. Then lyrics /
  /// queue toggle that panel in place; otherwise lyrics open Now Playing and
  /// the queue opens as a sheet.
  final bool sidePanel;

  static const Key lyricsKey = ValueKey('player-bar.lyrics');
  static const Key desktopLyricsKey = ValueKey('player-bar.desktop-lyrics');
  static const Key queueKey = ValueKey('player-bar.queue');
  static const Key devicesKey = ValueKey('player-bar.devices');
  static const Key volumeKey = ValueKey('player-bar.volume');
  static const Key volumePopoverKey = ValueKey('player-bar.volume-popover');
  static const Key miniModeKey = ValueKey('player-bar.mini-mode');
  static const Key moreKey = ValueKey('player-bar.more');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasTrack = ref.watch(playbackProvider.select((s) => s.hasTrack));
    final sidePane = sidePanel ? ref.watch(desktopSidePaneProvider) : null;
    final desktopLyricsSupported = ref.watch(desktopLyricsSupportedProvider);
    final miniModeSupported = ref.watch(miniModeSupportedProvider);
    final desktopLyricsVisible = desktopLyricsSupported
        ? ref.watch(desktopLyricsProvider.select((s) => s.visible))
        : false;
    final sleepTimerActive = ref.watch(
      sleepTimerProvider.select((s) => s.active),
    );
    final colors = context.lekisColors;
    final width = MediaQuery.sizeOf(context).width;
    // Secondary toggles (shuffle / repeat) fold away first when the bar gets
    // narrow, so the transport never clips. The bar proper only appears on
    // wide windows, but split-screen and freeform resizes can still squeeze
    // it.
    final compactBar = width < 900;
    // Between 840 and 1040 dp, fold secondary right-cluster actions into an
    // overflow menu instead of shrinking the whole row with FittedBox.
    final overflowSecondary = width < 1040;
    final hasSystemVolume = UiProfile.current.hasSystemVolume;
    // The artwork shrinks with the bar so the title link + heart still fit
    // the left third at the narrowest widths.
    final artSize = compactBar
        ? LekisSizes.listArtwork
        : LekisSizes.desktopPlayerBarHeight - LekisSpacing.lg * 2;

    void toggleSide(DesktopSidePane pane) => ref
        .read(desktopSidePaneProvider.notifier)
        .set(sidePane == pane ? null : pane);

    final left = Row(
      children: [
        Flexible(
          child: _NowPlayingLink(
            enabled: hasTrack,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox.square(
                  dimension: artSize,
                  child: const CurrentArtwork(radius: LekisRadius.artworkList),
                ),
                SizedBox(width: compactBar ? LekisSpacing.sm : LekisSpacing.md),
                const Flexible(child: CurrentTrackText()),
              ],
            ),
          ),
        ),
        const _CurrentLovedButton(),
      ],
    );

    final center = ConstrainedBox(
      constraints: const BoxConstraints(
        maxWidth: LekisSizes.desktopSidebarWidth * 3,
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        children: [
          TransportControls(showModes: !compactBar),
          const SeekBar(inlineTimes: true),
        ],
      ),
    );

    final right = LayoutBuilder(
      builder: (context, constraints) {
        final slot = UiProfile.current.isMobile
            ? LekisSizes.touchTargetMin
            : 36.0;
        final primaryCount = hasSystemVolume ? 4 : 5;
        final ultraCompact = constraints.maxWidth < slot * primaryCount;
        final showSecondaryInline = !overflowSecondary && !ultraCompact;
        return IconButtonTheme(
          data: IconButtonThemeData(
            style: LekisButtonStyles.compactIcon(context)
                .merge(Theme.of(context).iconButtonTheme.style),
          ),
          child: Align(
            alignment: Alignment.centerRight,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (!ultraCompact)
                  _BarToggle(
                    key: lyricsKey,
                    tooltip: sidePane == DesktopSidePane.lyrics
                        ? context.l10n.hideLyrics
                        : context.l10n.lyrics,
                    icon: Icons.lyrics_outlined,
                    selectedIcon: Icons.lyrics_rounded,
                    selected: sidePane == DesktopSidePane.lyrics,
                    onPressed: !hasTrack
                        ? null
                        : sidePanel
                        ? () => toggleSide(DesktopSidePane.lyrics)
                        : () {
                            ref
                                .read(nowPlayingPaneProvider.notifier)
                                .set(NowPlayingPane.lyrics);
                            openNowPlaying(context);
                          },
                  ),
                if (showSecondaryInline && desktopLyricsSupported)
                  _BarToggle(
                    key: desktopLyricsKey,
                    tooltip: DesktopLyricsStrings.toggleTooltip,
                    icon: Icons.subtitles_outlined,
                    selectedIcon: Icons.subtitles_rounded,
                    selected: desktopLyricsVisible,
                    onPressed: () => ref
                        .read(desktopLyricsProvider.notifier)
                        .toggleVisible(),
                  ),
                if (!ultraCompact)
                  _BarToggle(
                    key: queueKey,
                    tooltip: sidePane == DesktopSidePane.queue
                        ? context.l10n.hideQueue
                        : context.l10n.queue,
                    icon: Icons.queue_music_rounded,
                    selectedIcon: Icons.queue_music_rounded,
                    selected: sidePane == DesktopSidePane.queue,
                    onPressed: !hasTrack
                        ? null
                        : sidePanel
                        ? () => toggleSide(DesktopSidePane.queue)
                        : () => showQueueSheet(context),
                  ),
                if (showSecondaryInline) ...[
                  const ConnectDeviceButton(alwaysShow: true, compact: true),
                  const _ExclusiveModeButton(),
                  if (sleepTimerActive)
                    const SleepTimerButton(
                      key: ValueKey('player-bar.sleep-timer'),
                      compact: true,
                    ),
                ],
                if (!ultraCompact) const _OutputDeviceButton(key: devicesKey),
                if (!hasSystemVolume)
                  const _WheelVolume(
                    child: _VolumePopoverButton(key: volumeKey),
                  ),
                if (showSecondaryInline && miniModeSupported)
                  IconButton(
                    key: miniModeKey,
                    tooltip: context.l10n.miniPlayerMode,
                    onPressed: () =>
                        ref.read(miniModeProvider.notifier).enter(),
                    icon: const Icon(Icons.picture_in_picture_alt_rounded),
                  ),
                if (showSecondaryInline)
                  IconButton(
                    key: const ValueKey('player-bar.fullscreen-stage'),
                    tooltip: context.l10n.arb.playerFullscreenStageF11,
                    onPressed: !hasTrack
                        ? null
                        : () => Navigator.of(
                            context,
                            rootNavigator: true,
                          ).push(FullscreenStagePage.route()),
                    icon: const Icon(Icons.fullscreen_rounded),
                  ),
                if (!showSecondaryInline)
                  _SecondaryOverflowButton(
                    key: moreKey,
                    hasTrack: hasTrack,
                    desktopLyricsSupported: desktopLyricsSupported,
                    desktopLyricsVisible: desktopLyricsVisible,
                    miniModeSupported: miniModeSupported,
                    includePrimary: ultraCompact,
                    sidePanel: sidePanel,
                    sidePane: sidePane,
                    onToggleSide: toggleSide,
                  ),
              ],
            ),
          ),
        );
      },
    );

    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final palette = hasTrack
        ? ref.watch(nowPlayingPaletteProvider(theme.brightness))
        : null;
    final ambientPrimary = palette != null
        ? Color(0xFF000000 | (palette.primary & 0xFFFFFF))
        : null;
    final barSurface = ambientPrimary != null
        ? Color.alphaBlend(
            ambientPrimary.withValues(alpha: isDark ? 0.08 : 0.045),
            colors.surfaceElevated,
          )
        : colors.surfaceElevated;
    final barTopBorder = ambientPrimary != null
        ? Color.alphaBlend(
            ambientPrimary.withValues(alpha: isDark ? 0.24 : 0.16),
            colors.outline,
          )
        : colors.outline;

    return PlayerShortcuts(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // "正在 xx 上播放" while controlling another device (Connect).
          const ConnectRemoteStrip(),
          AnimatedContainer(
            duration: LekisMotion.normal,
            curve: Curves.easeOutCubic,
            // One hairline on top separates the bar from the content, tinted
            // gently by the active album artwork when playing. Placed outside
            // [Material] so ink highlights and ripples paint above the fill.
            decoration: BoxDecoration(
              color: barSurface,
              border: Border(top: BorderSide(color: barTopBorder)),
            ),
            child: Material(
              type: MaterialType.transparency,
              // The bar is at least the design height, but grows with the
              // system text size so the transport labels and the seek times
              // never clip (users who scale text up on the desktop still get
              // the whole bar). A fixed height overflowed at 1.3x and above.
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minHeight: LekisSizes.desktopPlayerBarHeight,
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: LekisSpacing.lg,
                    vertical: LekisSpacing.xs,
                  ),
                  child: Row(
                    children: [
                      Expanded(flex: 3, child: left),
                      const SizedBox(width: LekisSpacing.md),
                      Expanded(flex: 4, child: Center(child: center)),
                      const SizedBox(width: LekisSpacing.md),
                      Expanded(flex: 4, child: right),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Icon toggle in the right cluster: accent icon + soft disc when active.
class _BarToggle extends StatelessWidget {
  const _BarToggle({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.selectedIcon,
    required this.selected,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final IconData selectedIcon;
  final bool selected;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      isSelected: selected,
      onPressed: onPressed,
      icon: Icon(icon),
      selectedIcon: Icon(selectedIcon),
    );
  }
}

enum _SecondaryBarAction {
  lyrics,
  queue,
  desktopLyrics,
  connectDevice,
  exclusiveMode,
  sleepTimer,
  miniMode,
  fullscreenStage,
}

/// Overflow menu for secondary player-bar actions on 840–1040 dp windows so
/// primary controls keep full size without FittedBox shrinking.
class _SecondaryOverflowButton extends ConsumerWidget {
  const _SecondaryOverflowButton({
    super.key,
    required this.hasTrack,
    required this.desktopLyricsSupported,
    required this.desktopLyricsVisible,
    required this.miniModeSupported,
    required this.includePrimary,
    required this.sidePanel,
    required this.sidePane,
    required this.onToggleSide,
  });

  final bool hasTrack;
  final bool desktopLyricsSupported;
  final bool desktopLyricsVisible;
  final bool miniModeSupported;
  final bool includePrimary;
  final bool sidePanel;
  final DesktopSidePane? sidePane;
  final ValueChanged<DesktopSidePane> onToggleSide;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final output = ref.watch(playbackOutputProvider);
    final exclusive = output.mode == OutputModeDto.exclusive;
    final sleepTimer = ref.watch(sleepTimerProvider);

    return LekisActionMenuButton<_SecondaryBarAction>(
      title: context.l10n.arb.nowPlayingMoreActions,
      tooltip: context.l10n.arb.nowPlayingMoreActions,
      compact: true,
      actions: () => [
        if (includePrimary && hasTrack) ...[
          LekisMenuAction(
            _SecondaryBarAction.lyrics,
            sidePane == DesktopSidePane.lyrics
                ? Icons.lyrics_rounded
                : Icons.lyrics_outlined,
            sidePane == DesktopSidePane.lyrics
                ? context.l10n.hideLyrics
                : context.l10n.lyrics,
            selected: sidePane == DesktopSidePane.lyrics,
          ),
          LekisMenuAction(
            _SecondaryBarAction.queue,
            Icons.queue_music_rounded,
            sidePane == DesktopSidePane.queue
                ? context.l10n.hideQueue
                : context.l10n.queue,
            selected: sidePane == DesktopSidePane.queue,
          ),
        ],
        if (desktopLyricsSupported)
          LekisMenuAction(
            _SecondaryBarAction.desktopLyrics,
            desktopLyricsVisible
                ? Icons.subtitles_rounded
                : Icons.subtitles_outlined,
            DesktopLyricsStrings.toggleTooltip,
            selected: desktopLyricsVisible,
            startsGroup: includePrimary && hasTrack,
          ),
        LekisMenuAction(
          _SecondaryBarAction.connectDevice,
          Icons.devices_outlined,
          ConnectStrings.pickerTooltip,
          startsGroup: includePrimary && hasTrack && !desktopLyricsSupported,
        ),
        if (output.exclusiveSupported)
          LekisMenuAction(
            _SecondaryBarAction.exclusiveMode,
            exclusive
                ? Icons.high_quality_rounded
                : Icons.high_quality_outlined,
            exclusive
                ? context.l10n.arb.playerDisableExclusiveMode
                : context.l10n.arb.playerEnableExclusiveMode,
            selected: exclusive,
          ),
        if (sleepTimer.active)
          LekisMenuAction(
            _SecondaryBarAction.sleepTimer,
            Icons.bedtime_rounded,
            L10n.arb.playerSleepTimer(sleepTimer.displayLabel),
            selected: true,
          ),
        if (miniModeSupported)
          LekisMenuAction(
            _SecondaryBarAction.miniMode,
            Icons.picture_in_picture_alt_rounded,
            context.l10n.miniPlayerMode,
            startsGroup: true,
          ),
        if (hasTrack)
          LekisMenuAction(
            _SecondaryBarAction.fullscreenStage,
            Icons.fullscreen_rounded,
            context.l10n.arb.playerFullscreenStageF11,
            startsGroup: !miniModeSupported,
          ),
      ],
      onSelected: (action) async {
        switch (action) {
          case _SecondaryBarAction.lyrics:
            if (!hasTrack) return;
            if (sidePanel) {
              onToggleSide(DesktopSidePane.lyrics);
            } else {
              ref
                  .read(nowPlayingPaneProvider.notifier)
                  .set(NowPlayingPane.lyrics);
              openNowPlaying(context);
            }
          case _SecondaryBarAction.queue:
            if (!hasTrack) return;
            if (sidePanel) {
              onToggleSide(DesktopSidePane.queue);
            } else {
              await showQueueSheet(context);
            }
          case _SecondaryBarAction.desktopLyrics:
            ref.read(desktopLyricsProvider.notifier).toggleVisible();
          case _SecondaryBarAction.connectDevice:
            await showConnectDevicePicker(context, ref);
          case _SecondaryBarAction.exclusiveMode:
            try {
              await ref
                  .read(playbackOutputProvider.notifier)
                  .setMode(
                    exclusive ? OutputModeDto.shared : OutputModeDto.exclusive,
                  );
            } catch (_) {
              if (!context.mounted) return;
              ScaffoldMessenger.of(context)
                ..hideCurrentSnackBar()
                ..showSnackBar(
                  SnackBar(
                    content: Text(
                      context.l10n.arb.playerFailedToSwitchOutputMode,
                    ),
                  ),
                );
            }
          case _SecondaryBarAction.sleepTimer:
            final timer = ref.read(sleepTimerProvider);
            final chosen = await showLekisActionList<Object>(
              context,
              title: L10n.arb.playerSleepTimer2,
              actions: [
                for (final kind in SleepTimerKind.presets)
                  LekisMenuAction<Object>(
                    kind,
                    switch (kind) {
                      SleepTimerKind.off => Icons.timer_off_outlined,
                      SleepTimerKind.endOfTrack => Icons.skip_next_rounded,
                      _ => Icons.timer_outlined,
                    },
                    kind.label,
                    selected: kind == timer.kind,
                  ),
                LekisMenuAction<Object>(
                  'custom',
                  Icons.tune_rounded,
                  timer.kind == SleepTimerKind.custom
                      ? L10n.arb.playerCustom(timer.displayLabel)
                      : L10n.arb.playerCustomDuration,
                  selected: timer.kind == SleepTimerKind.custom,
                  startsGroup: true,
                ),
                if (timer.endsAt != null) ...[
                  LekisMenuAction<Object>(
                    'extend5',
                    Icons.more_time_rounded,
                    L10n.arb.playerExtendN5Min,
                    startsGroup: true,
                  ),
                  LekisMenuAction<Object>(
                    'extend15',
                    Icons.more_time_rounded,
                    L10n.arb.playerExtendN15Min,
                  ),
                ],
              ],
            );
            if (chosen == null || !context.mounted) return;
            final notifier = ref.read(sleepTimerProvider.notifier);
            if (chosen is SleepTimerKind) {
              notifier.set(chosen);
            } else if (chosen == 'custom') {
              final mins = await showCustomSleepTimerDialog(context);
              if (mins != null) {
                notifier.setCustom(Duration(minutes: mins));
              }
            } else if (chosen == 'extend5') {
              notifier.extend(const Duration(minutes: 5));
            } else if (chosen == 'extend15') {
              notifier.extend(const Duration(minutes: 15));
            }
          case _SecondaryBarAction.miniMode:
            ref.read(miniModeProvider.notifier).enter();
          case _SecondaryBarAction.fullscreenStage:
            if (!hasTrack) return;
            await Navigator.of(
              context,
              rootNavigator: true,
            ).push(FullscreenStagePage.route());
        }
      },
    );
  }
}

/// Heart for the playing track, right after its title (Spotify).
class _CurrentLovedButton extends ConsumerWidget {
  const _CurrentLovedButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final track = ref.watch(currentTrackProvider).value;
    if (track == null) return const SizedBox.shrink();
    return LovedButton(
      key: const ValueKey('player-bar.loved'),
      trackId: track.id,
      initialLoved: track.loved,
      compact: false,
    );
  }
}

/// Toggle bit-perfect exclusive output from the player bar when the current
/// device supports it. Hidden on devices/systems without exclusive support.
class _ExclusiveModeButton extends ConsumerWidget {
  const _ExclusiveModeButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final output = ref.watch(playbackOutputProvider);
    if (!output.exclusiveSupported) return const SizedBox.shrink();
    final exclusive = output.mode == OutputModeDto.exclusive;
    return _BarToggle(
      tooltip: exclusive
          ? context.l10n.arb.playerDisableExclusiveMode
          : context.l10n.arb.playerEnableExclusiveMode,
      icon: Icons.high_quality_outlined,
      selectedIcon: Icons.high_quality_rounded,
      selected: exclusive,
      onPressed: () async {
        try {
          await ref
              .read(playbackOutputProvider.notifier)
              .setMode(
                exclusive ? OutputModeDto.shared : OutputModeDto.exclusive,
              );
        } catch (_) {
          if (!context.mounted) return;
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              SnackBar(
                content: Text(context.l10n.arb.playerFailedToSwitchOutputMode),
              ),
            );
        }
      },
    );
  }
}

/// Output device picker (Spotify's "connect to a device" slot). Devices are
/// listed when the menu opens, never while building the bar.
class _OutputDeviceButton extends ConsumerWidget {
  const _OutputDeviceButton({super.key});

  /// Menu value for "follow the system default".
  static const String _systemDefault = '';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return LekisActionMenuButton<String>(
      title: context.l10n.outputDevice,
      tooltip: context.l10n.outputDevice,
      icon: Icons.speaker_group_outlined,
      compact: true,
      actions: () {
        ref.read(playbackOutputProvider.notifier).refresh();
        final state = ref.read(playbackOutputProvider);
        return [
          LekisMenuAction(
            _systemDefault,
            Icons.speaker_group_outlined,
            context.l10n.arb.playerSystemDefault,
            selected: state.selectedDeviceId == null,
          ),
          for (final (index, device) in state.devices.indexed)
            LekisMenuAction(
              device.id,
              Icons.speaker_outlined,
              device.name,
              selected: state.selectedDeviceId == device.id,
              startsGroup: index == 0,
            ),
        ];
      },
      onSelected: (id) async {
        try {
          await ref
              .read(playbackOutputProvider.notifier)
              .selectDevice(id == _systemDefault ? null : id);
        } catch (_) {
          if (!context.mounted) return;
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              SnackBar(
                content: Text(
                  context.l10n.arb.playerFailedToSwitchOutputDevice,
                ),
              ),
            );
        }
      },
    );
  }
}

/// Artwork + title block: hover highlight, click cursor, opens Now Playing.
class _NowPlayingLink extends StatelessWidget {
  const _NowPlayingLink({required this.enabled, required this.child});

  final bool enabled;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(LekisRadius.sm);
    final link = InkWell(
      borderRadius: radius,
      onTap: enabled ? () => openNowPlaying(context) : null,
      hoverColor: context.lekisColors.accentSoft.withValues(alpha: 0.45),
      child: Padding(
        padding: const EdgeInsets.all(LekisSpacing.xs),
        child: child,
      ),
    );
    if (!enabled) return link;
    return Tooltip(
      message: context.l10n.arb.playerOpenNowPlaying,
      waitDuration: LekisMotion.slow,
      child: link,
    );
  }
}

/// 桌面播放条音量按钮：点击向上弹出浮动竖向音量条，窄窗口不再被裁切；
/// 滚轮悬停在按钮或浮层上同样可直接微调音量。
class _VolumePopoverButton extends ConsumerStatefulWidget {
  const _VolumePopoverButton({super.key});

  @override
  ConsumerState<_VolumePopoverButton> createState() =>
      _VolumePopoverButtonState();
}

class _VolumePopoverButtonState extends ConsumerState<_VolumePopoverButton> {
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
                    child: _WheelVolume(
                      child: Material(
                        key: PlayerBar.volumePopoverKey,
                        elevation: 10,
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
        child: _BarToggle(
          tooltip: context.l10n.volumeTooltip(percent),
          icon: _iconFor(volume),
          selectedIcon: _iconFor(volume),
          selected: _portal.isShowing,
          onPressed: _togglePopover,
        ),
      ),
    );
  }
}

/// Mouse wheel over the volume control nudges the volume (desktop habit).
class _WheelVolume extends ConsumerWidget {
  const _WheelVolume({required this.child});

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
