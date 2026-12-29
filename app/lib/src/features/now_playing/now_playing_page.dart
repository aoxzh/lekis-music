import 'package:lekis/src/features/connect/device_picker.dart';

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/features/library/album_detail_page.dart';
import 'package:lekis/src/features/library/widgets/artwork.dart';
import 'package:lekis/src/features/now_playing/audio_spec_format.dart';
import 'package:lekis/src/features/now_playing/cover_wall.dart';
import 'package:lekis/src/features/now_playing/lyrics_view.dart';
import 'package:lekis/src/features/now_playing/now_playing_artwork.dart';
import 'package:lekis/src/features/now_playing/now_playing_background.dart';
import 'package:lekis/src/features/now_playing/now_playing_library_actions.dart';
import 'package:lekis/src/features/now_playing/now_playing_layout.dart';
import 'package:lekis/src/features/now_playing/now_playing_providers.dart';
import 'package:lekis/src/features/now_playing/now_playing_route.dart';
import 'package:lekis/src/features/now_playing/now_playing_style.dart';
import 'package:lekis/src/features/now_playing/now_playing_style_menu.dart';
import 'package:lekis/src/features/now_playing/now_playing_tint.dart';
import 'package:lekis/src/features/now_playing/playback_tools_sheet.dart';
import 'package:lekis/src/features/now_playing/widgets/spectrum_visualizer.dart';
import 'package:lekis/src/features/now_playing/cd_player/cd_player_deck_view.dart';
import 'package:lekis/src/features/now_playing/walkman/walkman_deck_view.dart';
import 'package:lekis/src/features/library/track_sources_sheet.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/player/queue_panel.dart';
import 'package:lekis/src/features/player/queue_view.dart';
import 'package:lekis/src/features/player/sleep_timer.dart';
import 'package:lekis/src/features/player/widgets/player_controls.dart';
import 'package:lekis/src/features/settings/equalizer_page.dart';
import 'package:lekis/src/features/settings/settings_providers.dart'
    show playbackOutputProvider, settingProvider, SettingKeys;
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/layout/adaptive_two_pane.dart';
import 'package:lekis/src/layout/fold.dart';
import 'package:lekis/src/layout/pane_layout_providers.dart';
import 'package:lekis/src/layout/resizable_pane_divider.dart';
import 'package:lekis/src/layout/window_size.dart';
import 'package:lekis/src/platform/ui_profile.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:lekis/src/widgets/lekis_badge.dart';
import 'package:lekis/src/widgets/marquee_text.dart';
import 'package:material_ui/material_ui.dart';

part 'now_playing_controls.dart';

/// Full-screen Now Playing.
///
/// Layouts (chosen from the window, never the device type):
/// * tabletop (half-open, horizontal hinge): artwork / wall / lyrics above
///   the crease, controls below; nothing on the crease.
/// * landscape-ish, short, or split by a vertical fold / hinge: regions
///   side by side – cover | controls; with lyrics or queue shown, cover +
///   controls | lyrics/queue (or cover | controls | lyrics/queue on very
///   wide windows). The split lands exactly on a vertical fold / hinge when
///   there is one.
/// * portrait: artwork / wall / lyrics above controls, with the cover wall
///   as a paged grid mode and the queue as a bottom sheet.
///
/// Drag down (outside the lyrics list) to push the page back into the mini
/// player; swipe the cover sideways to skip.
class NowPlayingPage extends ConsumerStatefulWidget {
  const NowPlayingPage({super.key});

  @override
  ConsumerState<NowPlayingPage> createState() => _NowPlayingPageState();
}

class _NowPlayingPageState extends ConsumerState<NowPlayingPage> {
  void _close() => Navigator.of(context).maybePop();

  void _onDragStart(DragStartDetails d) =>
      NowPlayingRoute.of(context)?.beginDrag(MediaQuery.sizeOf(context));

  void _onDragUpdate(DragUpdateDetails d) =>
      NowPlayingRoute.of(context)?.dragBy(d.delta.dy);

  void _onDragEnd(DragEndDetails d) {
    final v = d.primaryVelocity ?? 0;
    final route = NowPlayingRoute.of(context);
    if (route != null) {
      route.endDrag(v);
    } else if (v > LekisNowPlaying.dragCommitVelocity) {
      _close();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = ref.watch(nowPlayingPaletteProvider(theme.brightness));
    final lowPower = MediaQuery.disableAnimationsOf(context);
    final tint = NowPlayingTint.resolve(palette, theme.colorScheme);
    final lightForeground = tint.isLight;

    // One re-theme for the whole page and for everything opened from it:
    // dialogs, sheets and menus capture this theme, so an editor opened over
    // the artwork is the same dark glass as the page instead of a white
    // Material dialog. Text stays a contrast-checked near-black / near-white;
    // the cover's colour only drives the accent (play button, seek bar,
    // badges).
    final themed = lekisOnMediaTheme(
      scene: tint.scene,
      foreground: tint.foreground,
      accent: tint.primary,
      onAccent: tint.onPrimary,
    );

    return Theme(
      data: themed,
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: lightForeground
            ? SystemUiOverlayStyle.light
            : SystemUiOverlayStyle.dark,
        child: Focus(
          canRequestFocus: false,
          skipTraversal: true,
          includeSemantics: false,
          onKeyEvent: (_, event) {
            if (!const SingleActivator(LogicalKeyboardKey.escape)
                .accepts(event, HardwareKeyboard.instance)) {
              return KeyEventResult.ignored;
            }
            final editable = focusedEditableText();
            if (editable != null && !editable.widget.readOnly) {
              if (!editable.textEditingValue.composing.isCollapsed) {
                return KeyEventResult.ignored;
              }
              FocusManager.instance.primaryFocus?.unfocus();
              return KeyEventResult.handled;
            }
            _close();
            return KeyEventResult.handled;
          },
          child: PlayerShortcuts(
            autofocus: true,
            child: GestureDetector(
              onVerticalDragStart: _onDragStart,
              onVerticalDragUpdate: _onDragUpdate,
              onVerticalDragEnd: _onDragEnd,
              child: Semantics(
                namesRoute: true,
                label: context.l10n.arb.nowPlayingNowPlaying,
                // SnackBars raised from this page (library actions, downloads,
                // add to playlist) must land on the opaque Now Playing route,
                // not on the shell's Scaffold behind it: give the page its own
                // messenger. The Scaffold stays transparent and never resizes
                // for the keyboard, so the layout is unchanged.
                child: ScaffoldMessenger(
                  child: Scaffold(
                    backgroundColor: Colors.transparent,
                    resizeToAvoidBottomInset: false,
                    body: Material(
                      type: MaterialType.transparency,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          NowPlayingBackground(lowPower: lowPower),
                          _NowPlayingLayout(
                            lowPower: lowPower,
                            onClose: _close,
                          ),
                        ],
                      ),
                    ),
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

class _NowPlayingLayout extends ConsumerStatefulWidget {
  const _NowPlayingLayout({required this.lowPower, required this.onClose});

  final bool lowPower;
  final VoidCallback onClose;

  @override
  ConsumerState<_NowPlayingLayout> createState() => _NowPlayingLayoutState();
}

class _NowPlayingLayoutState extends ConsumerState<_NowPlayingLayout>
    with SingleTickerProviderStateMixin {
  late final AnimationController _coverFlight = AnimationController(
    vsync: this,
    duration: LekisMotion.slow,
  );
  OverlayEntry? _coverFlightEntry;
  AlbumDto? _flightAlbum;
  Rect _flightFrom = Rect.zero;
  Rect _flightTo = Rect.zero;

  @override
  void initState() {
    super.initState();
    _coverFlight.addStatusListener((status) {
      if (status == AnimationStatus.completed) _removeCoverFlight();
    });
  }

  @override
  void dispose() {
    _coverFlightEntry?.remove();
    _coverFlight.dispose();
    super.dispose();
  }

  void _removeCoverFlight() {
    _coverFlightEntry?.remove();
    _coverFlightEntry = null;
    _flightAlbum = null;
  }

  /// Cover-wall tap: play the album and fly the tapped cover into the large
  /// Now Playing artwork (shared-element style, no route push involved).
  void _playFromWall(AlbumDto album, Rect source) {
    ref.read(playerActionsProvider).playAlbum(album.id.toInt());
    final desktop = usesNowPlayingSidePanels(context);
    ref.read(nowPlayingPaneProvider.notifier).set(NowPlayingPane.cover);
    if (!desktop ||
        MediaQuery.disableAnimationsOf(context) ||
        source == Rect.zero ||
        _coverFlight.isAnimating) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _flyCover(album, source, _coverDestination());
    });
  }

  /// Where the large cover sits after the wall closes: the left half of a
  /// wide page, centered below the top bar and inside its 24 dp padding.
  Rect _coverDestination() {
    final size = MediaQuery.sizeOf(context);
    final padding = MediaQuery.paddingOf(context);
    final top = padding.top + LekisSizes.touchTargetMin + LekisSpacing.xs * 2;
    final left = Rect.fromLTRB(
      0,
      top,
      size.width * 0.5,
      size.height - padding.bottom,
    ).deflate(LekisSpacing.xl);
    final side = math.min(left.width, left.height);
    return Rect.fromCenter(center: left.center, width: side, height: side);
  }

  void _flyCover(AlbumDto album, Rect from, Rect to) {
    final overlay = Overlay.of(context, rootOverlay: true);
    _removeCoverFlight();
    _flightAlbum = album;
    _flightFrom = from;
    _flightTo = to;
    final entry = OverlayEntry(
      builder: (context) => IgnorePointer(
        child: AnimatedBuilder(
          animation: _coverFlight,
          builder: (context, _) {
            final t = Curves.easeOutCubic.transform(_coverFlight.value);
            final rect = Rect.lerp(_flightFrom, _flightTo, t)!;
            final radius = lerpDouble(
              LekisRadius.artworkGrid,
              LekisRadius.artworkFor(_flightTo.shortestSide),
              t,
            )!;
            return Stack(
              fit: StackFit.expand,
              children: [
                Positioned.fromRect(
                  rect: rect,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(radius),
                      boxShadow: [
                        BoxShadow(
                          color: context.lekisColors.scrim.withValues(
                            alpha: 0.4 * (1 - t),
                          ),
                          blurRadius: LekisSpacing.xxl * (1 - t),
                          offset: Offset(0, LekisSpacing.md * (1 - t)),
                        ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(radius),
                      child: AlbumArtwork(
                        album: _flightAlbum ?? album,
                        radius: 0,
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
    _coverFlightEntry = entry;
    overlay.insert(entry);
    _coverFlight.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final style = ref.watch(nowPlayingStyleProvider);
    if (style == NowPlayingStyle.walkman) {
      return WalkmanDeckView(
        lowPower: widget.lowPower,
        onClose: widget.onClose,
      );
    }
    if (style == NowPlayingStyle.cdPlayer) {
      return CdPlayerDeckView(
        lowPower: widget.lowPower,
        onClose: widget.onClose,
      );
    }

    final trackId = ref.watch(playbackProvider.select((s) => s.trackId));
    final pane = ref.watch(nowPlayingPaneProvider);
    final fold = context.fold;
    final size = MediaQuery.sizeOf(context);
    final short = context.heightClass < WindowHeightClass.medium;
    final verticalFold = fold.hasHinge && fold.hingeAxis == Axis.vertical;
    // 窗口宽度不足 720 dp 时自动回退为上下纵排，避免左右双栏在窄窗或方屏下挤压唱机与控制区。
    final landscapeish = size.width >= 720 && size.width >= size.height * 0.95;
    final desktopPanels = usesNowPlayingSidePanels(context);

    // Without a track the view shows its centred empty state instead of a
    // blank pane.
    Widget lyrics({bool compact = false}) => LyricsView(
      key: ValueKey('lyrics-$trackId'),
      trackId: trackId,
      compact: compact,
      lowPower: widget.lowPower,
    );

    final compact = context.widthClass == WindowWidthClass.compact;
    final artwork = Padding(
      padding: compact
          ? const EdgeInsets.fromLTRB(
              LekisSpacing.lg,
              LekisSpacing.xs,
              LekisSpacing.lg,
              LekisSpacing.sm,
            )
          : const EdgeInsets.all(LekisSpacing.xl),
      child: NowPlayingArtwork(showDial: pane == NowPlayingPane.dial),
    );

    Widget mainPane({required bool compact}) {
      if (pane == NowPlayingPane.wall) {
        return KeyedSubtree(
          key: const ValueKey('cover-wall'),
          child: CoverWall(onPlayAlbum: _playFromWall),
        );
      }
      if (!desktopPanels && pane == NowPlayingPane.lyrics) {
        return KeyedSubtree(
          key: const ValueKey('lyrics'),
          child: lyrics(compact: compact),
        );
      }
      return KeyedSubtree(key: const ValueKey('art'), child: artwork);
    }

    Widget switcher({required bool compact}) => AnimatedSwitcher(
      duration: widget.lowPower ? Duration.zero : LekisMotion.normal,
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      layoutBuilder: (current, previous) =>
          Stack(fit: StackFit.expand, children: [...previous, ?current]),
      child: mainPane(compact: compact),
    );

    // Vertically centred against the artwork next to it; the controls cap
    // their own width so the seek bar never spans a wide window.
    Widget controls() => const Center(
      child: SingleChildScrollView(
        primary: false,
        padding: EdgeInsets.symmetric(vertical: LekisSpacing.lg),
        child: NowPlayingControls(),
      ),
    );

    final topBar = _TopBar(onClose: widget.onClose);

    // Tabletop: top half = artwork / wall / lyrics, bottom half = controls.
    if (fold.isTabletop) {
      return AdaptiveTwoPane(
        primary: SafeArea(
          child: Column(
            children: [
              topBar,
              Expanded(child: switcher(compact: true)),
            ],
          ),
        ),
        secondary: SafeArea(child: controls()),
        primaryFraction: 0.5,
      );
    }

    // Regions side by side.
    if (short || landscapeish || verticalFold) {
      final sidePane = desktopPanels
          ? switch (pane) {
              NowPlayingPane.lyrics => lyrics(),
              NowPlayingPane.queue => _SidePaneEntrance(
                child: QueuePanel(
                  onClose: () => ref
                      .read(nowPlayingPaneProvider.notifier)
                      .set(NowPlayingPane.cover),
                ),
              ),
              _ => null,
            }
          : null;

      final String mode;
      final Widget regions;
      if (sidePane != null) {
        if (pane == NowPlayingPane.queue) {
          mode = 'cover|controls|queue';
          final roomyQueue = size.width >= 1360;
          final savedQueueWidth = ref.watch(
            paneLayoutProvider.select((s) => s.contextPanelWidth),
          );
          final layoutNotifier = ref.read(paneLayoutProvider.notifier);
          regions = LayoutBuilder(
            builder: (context, constraints) {
              final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
              final queueWidth = clampContextPanelWidth(
                savedQueueWidth,
                windowWidth: constraints.maxWidth,
                activeSidebarWidth: 0,
                textScale: textScale,
              );
              return Stack(
                children: [
                  Positioned.fill(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: roomyQueue
                              ? _Split(
                                  fraction: 0.55,
                                  first: artwork,
                                  second: controls(),
                                )
                              : const _DesktopArtworkControlsColumn(),
                        ),
                        SizedBox(width: queueWidth, child: sidePane),
                      ],
                    ),
                  ),
                  PositionedDirectional(
                    top: 0,
                    bottom: 0,
                    end: queueWidth - PaneResizeHandle.hitWidth / 2,
                    width: PaneResizeHandle.hitWidth,
                    child: PaneResizeHandle(
                      key: const ValueKey('now-playing-queue-resize-handle'),
                      currentExtent: queueWidth,
                      invertDelta: true,
                      semanticLabel:
                          context.l10n.arb.paneResizeContextPanelHint,
                      onExtentChanged: (next) =>
                          layoutNotifier.setContextPanelWidth(
                            clampContextPanelWidth(
                              next,
                              windowWidth: constraints.maxWidth,
                              activeSidebarWidth: 0,
                              textScale: textScale,
                            ),
                          ),
                      onExtentChangeEnd: () =>
                          unawaited(layoutNotifier.persist()),
                      onReset: layoutNotifier.resetContextPanelWidth,
                    ),
                  ),
                ],
              );
            },
          );
        } else {
          // 宽屏带歌词采用经典双栏：左侧居中的「封面/磁带 + 完整宽控制区」，
          // 右侧留出宽裕歌词区，不再挤成三窄栏截断标题。
          mode = 'desktop-cover+controls|lyrics';
          regions = _Split(
            fraction: 0.44,
            first: const _DesktopArtworkControlsColumn(),
            second: Padding(
              padding: const EdgeInsets.only(right: LekisSpacing.xl),
              child: sidePane,
            ),
          );
        }
      } else if (pane == NowPlayingPane.wall) {
        mode = 'wall|controls';
        regions = _Split(
          fraction: 0.68,
          first: CoverWall(onPlayAlbum: _playFromWall),
          second: controls(),
        );
      } else if (!desktopPanels && pane == NowPlayingPane.lyrics) {
        if (short) {
          // Too short to stack cover and controls: lyrics take the cover's
          // place.
          mode = 'controls|lyrics';
          regions = _Split(
            fraction: 0.5,
            first: controls(),
            second: lyrics(compact: true),
          );
        } else {
          mode = 'cover+controls|lyrics';
          regions = _Split(
            fraction: 0.45,
            first: Column(
              children: [
                Expanded(child: artwork),
                Flexible(
                  fit: FlexFit.loose,
                  child: SingleChildScrollView(
                    primary: false,
                    child: const NowPlayingControls(),
                  ),
                ),
                const SizedBox(height: LekisSpacing.xl),
              ],
            ),
            second: lyrics(),
          );
        }
      } else {
        mode = 'cover|controls';
        // 宽屏无侧栏时将双栏舞台居中约束在舒适宽度内并限制封面/唱机上限，
        // 消除超大屏幕下左重右轻与右上大面积死灰留白。
        final stageArtwork = LayoutBuilder(
          builder: (context, constraints) {
            final pad =
                (math.min(constraints.maxWidth, constraints.maxHeight) * 0.065)
                    .clamp(16.0, 36.0);
            return Padding(
              padding: EdgeInsets.all(pad),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: 460,
                    maxHeight: 460,
                  ),
                  child: NowPlayingArtwork(
                    showDial: pane == NowPlayingPane.dial,
                  ),
                ),
              ),
            );
          },
        );
        final split = _Split(
          fraction: 0.5,
          first: stageArtwork,
          second: controls(),
        );
        regions = verticalFold
            ? split
            : Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1120),
                  child: split,
                ),
              );
      }

      return SafeArea(
        child: Column(
          children: [
            topBar,
            Expanded(
              child: AnimatedSwitcher(
                duration: widget.lowPower ? Duration.zero : LekisMotion.normal,
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                layoutBuilder: (current, previous) => Stack(
                  fit: StackFit.expand,
                  children: [...previous, ?current],
                ),
                child: KeyedSubtree(key: ValueKey(mode), child: regions),
              ),
            ),
          ],
        ),
      );
    }

    // Portrait.
    return SafeArea(
      child: Center(
        child: ConstrainedBox(
          // Portrait tablets: keep the column a comfortable width.
          constraints: const BoxConstraints(
            maxWidth: LekisSizes.desktopSidebarWidth * 2.5,
          ),
          child: Column(
            children: [
              topBar,
              Expanded(child: switcher(compact: true)),
              Flexible(
                flex: 0,
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: size.height * 0.58),
                  child: const SingleChildScrollView(
                    primary: false,
                    child: NowPlayingControls(),
                  ),
                ),
              ),
              const SizedBox(height: LekisSpacing.sm),
            ],
          ),
        ),
      ),
    );
  }
}

/// 桌面宽屏在展示歌词或较窄队列时的左侧主栏：
/// 封面/磁带与完整宽度的控制区上下垂直居中对齐，避免三窄栏挤压标题。
class _DesktopArtworkControlsColumn extends StatelessWidget {
  const _DesktopArtworkControlsColumn();

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxArtWidth = math.max(
          180.0,
          math.min(
            constraints.maxWidth - LekisSpacing.xxl * 2,
            nowPlayingControlsMaxWidth - LekisSpacing.xxl,
          ),
        );
        final maxArtHeight = math.max(180.0, constraints.maxHeight - 360.0);
        final artSide = math.min(maxArtWidth, maxArtHeight).clamp(180.0, 380.0);
        return Center(
          child: SingleChildScrollView(
            primary: false,
            padding: const EdgeInsets.symmetric(
              horizontal: LekisSpacing.lg,
              vertical: LekisSpacing.md,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox.square(
                  dimension: artSide,
                  child: const NowPlayingArtwork(),
                ),
                const SizedBox(height: LekisSpacing.lg),
                const NowPlayingControls(),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Fade + short slide for the third pane when it opens.
class _SidePaneEntrance extends StatelessWidget {
  const _SidePaneEntrance({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: LekisMotion.normal,
      curve: Curves.easeOutCubic,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(LekisSpacing.lg * (1 - t), 0),
          child: child,
        ),
      ),
      child: child,
    );
  }
}

/// Two regions side by side. The split follows a vertical fold or hinge
/// when one crosses this widget (so nothing straddles it), otherwise
/// [fraction] of the width.
class _Split extends StatelessWidget {
  const _Split({
    required this.fraction,
    required this.first,
    required this.second,
  });

  final double fraction;
  final Widget first;
  final Widget second;

  @override
  Widget build(BuildContext context) {
    final fold = context.fold;
    final insetLeft = MediaQuery.paddingOf(context).left;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        var firstWidth = width * fraction;
        var gap = 0.0;
        final hinge = fold.hingeBounds;
        if (hinge != null && fold.hingeAxis == Axis.vertical) {
          // The hinge is in window coordinates and the page fills the
          // window, so only the horizontal safe-area inset shifts it.
          final left = hinge.left - insetLeft;
          if (left > 0 && left + hinge.width < width) {
            firstWidth = left;
            gap = hinge.width;
          }
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(width: firstWidth, child: first),
            SizedBox(width: gap),
            Expanded(child: second),
          ],
        );
      },
    );
  }
}

/// Close button (the down chevron doubles as the swipe-down hint). The pane
/// toggles (lyrics, cover wall, queue) are not up here: like Apple Music
/// they sit in a row under the transport, where the thumb / pointer already
/// is.
///
/// No centred grabber pill: it repeated the chevron, and on Samsung
/// foldables / tablets it sat directly under the system's multi-window
/// handle at the top centre of the screen.
