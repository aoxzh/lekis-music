import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/bridge/core_events.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/player/player_bar.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/player/timer_display_mode.dart';
import 'package:lekis/src/features/player/widgets/player_controls.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/platform/linux_window_chrome.dart';
import 'package:lekis/src/platform/ui_profile.dart';
import 'package:lekis/src/platform/window_caption.dart';
import 'package:lekis/src/shell/destinations.dart';
import 'package:lekis/src/shell/sidebar.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:window_manager/window_manager.dart' show ResizeEdge;

class _FixedPlayback extends PlaybackController {
  _FixedPlayback(this._state);
  final PlaybackUiState _state;

  @override
  PlaybackUiState build() => _state;
}

class _FixedPosition extends PositionController {
  _FixedPosition(this._posMs);
  final int _posMs;

  @override
  int build() => _posMs;
}

class _FixedShowRemaining extends ShowRemainingTimeNotifier {
  _FixedShowRemaining(this._initial);
  final bool _initial;

  @override
  bool build() => _initial;
}

class _FakeLinuxWindowGateway implements LinuxWindowChromeGateway {
  _FakeLinuxWindowGateway({this.canAttach = true});

  final bool canAttach;
  bool attached = false;
  bool focused = true;
  bool maximized = false;
  bool fullScreen = false;

  int attachCalls = 0;
  int dragCalls = 0;
  int toggleMaxCalls = 0;
  int minimizeCalls = 0;
  int maximizeCalls = 0;
  int unmaximizeCalls = 0;
  int closeCalls = 0;
  final List<Offset> systemMenuPositions = [];
  final List<ResizeEdge> resizeEdges = [];
  final List<VoidCallback> _listeners = [];

  @override
  bool get isAttached => attached;

  @override
  bool get isFocused => focused;

  @override
  bool get isMaximized => maximized;

  @override
  bool get isFullScreen => fullScreen;

  @override
  bool attach() {
    attachCalls++;
    if (!canAttach) return false;
    attached = true;
    return true;
  }

  @override
  VoidCallback? listen(VoidCallback onChanged) {
    _listeners.add(onChanged);
    return () => _listeners.remove(onChanged);
  }

  void emitChange() {
    for (final listener in List<VoidCallback>.from(_listeners)) {
      listener();
    }
  }

  @override
  void startDragging() => dragCalls++;

  @override
  void startResizing(ResizeEdge edge) => resizeEdges.add(edge);

  @override
  void toggleMaximize() => toggleMaxCalls++;

  @override
  void showSystemMenu(Offset globalPosition) =>
      systemMenuPositions.add(globalPosition);

  @override
  void minimize() => minimizeCalls++;

  @override
  void maximize() {
    maximizeCalls++;
    maximized = true;
    emitChange();
  }

  @override
  void unmaximize() {
    unmaximizeCalls++;
    maximized = false;
    emitChange();
  }

  @override
  void close() => closeCalls++;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Linux typography & font fallback', () {
    test('anchors Linux on sans-serif with broad CJK sans-serif fallbacks', () {
      expect(LekisSystemFonts.familyFor(TargetPlatform.linux), 'sans-serif');
      final fallback = LekisSystemFonts.fallbackFor(TargetPlatform.linux)!;

      // Covers Ubuntu / Linux Mint / Debian / Fedora / Arch / Adobe CJK sets.
      expect(
        fallback,
        containsAll(<String>[
          'Noto Sans CJK SC',
          'Noto Sans SC',
          'Source Han Sans CN',
          'Source Han Sans SC',
          'WenQuanYi Micro Hei',
          'WenQuanYi Zen Hei',
          'Droid Sans Fallback',
          'DejaVu Sans',
          'sans-serif',
          'Noto Color Emoji',
        ]),
      );

      // Must never include serif / Songti fallback families.
      for (final family in fallback) {
        final lower = family.toLowerCase();
        expect(
          lower == 'serif' ||
              lower.contains('song') ||
              lower.contains('ming') ||
              lower.contains('noto serif'),
          isFalse,
          reason: 'Unexpected serif fallback on Linux: $family',
        );
      }

      // Windows & macOS stacks stay intact.
      expect(
        LekisSystemFonts.familyFor(TargetPlatform.windows),
        'Segoe UI Variable Text',
      );
      expect(
        LekisSystemFonts.familyFor(TargetPlatform.macOS),
        '.AppleSystemUIFont',
      );
    });

    test(
      'applies uniform sans-serif stack & pill scrollbar theme on Linux',
      () {
        debugDefaultTargetPlatformOverride = TargetPlatform.linux;
        UiProfile.debugOverride = UiProfile.desktop;
        addTearDown(() {
          debugDefaultTargetPlatformOverride = null;
          UiProfile.debugOverride = null;
        });

        for (final theme in [lekisDarkTheme(), lekisLightTheme()]) {
          final body = theme.textTheme.bodyMedium!;
          final title = theme.textTheme.titleLarge!;
          expect(body.fontFamily, 'sans-serif');
          expect(title.fontFamily, 'sans-serif');
          expect(body.fontFamilyFallback, equals(title.fontFamilyFallback));
          expect(body.fontFamilyFallback, contains('WenQuanYi Zen Hei'));
          expect(body.fontFamilyFallback, contains('sans-serif'));
          expect(
            theme.scrollbarTheme.radius,
            const Radius.circular(LekisRadius.pill),
          );
        }
      },
    );
  });

  group('Non-wrapping player timestamps', () {
    for (final scale in const [1.0, 1.5, 1.8]) {
      testWidgets(
        'SeekBar inline times stay single-line at ${scale}x text scale',
        (tester) async {
          debugDefaultTargetPlatformOverride = TargetPlatform.linux;
          UiProfile.debugOverride = UiProfile.desktop;
          addTearDown(() {
            debugDefaultTargetPlatformOverride = null;
            UiProfile.debugOverride = null;
          });
          tester.view.physicalSize = const Size(900, 300);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);

          // 3:29 elapsed / 4:25 total -> `-0:56` remaining (exact issue #23 repro).
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                coreEventSourceProvider.overrideWithValue(const Stream.empty()),
                playbackProvider.overrideWith(
                  () => _FixedPlayback(
                    const PlaybackUiState(
                      state: PlaybackStateDto.playing,
                      trackId: 1,
                      durationMs: 265000,
                    ),
                  ),
                ),
                positionProvider.overrideWith(() => _FixedPosition(209000)),
                showRemainingTimeProvider.overrideWith(
                  () => _FixedShowRemaining(true),
                ),
              ],
              child: MaterialApp(
                theme: lekisDarkTheme(),
                home: MediaQuery(
                  data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                  child: const Scaffold(
                    body: Center(
                      child: SizedBox(
                        width: 420,
                        child: SeekBar(inlineTimes: true),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pump();
          expect(tester.takeException(), isNull);

          for (final label in const ['3:29', '-0:56']) {
            final finder = find.text(label);
            expect(finder, findsOneWidget);
            final textWidget = tester.widget<Text>(finder);
            expect(textWidget.maxLines, 1);
            expect(textWidget.softWrap, isFalse);
            expect(
              textWidget.style?.fontFeatures,
              contains(const FontFeature.tabularFigures()),
            );

            final paragraph = tester.renderObject<RenderParagraph>(finder);
            final lines = paragraph.getBoxesForSelection(
              TextSelection(baseOffset: 0, extentOffset: label.length),
            );
            // All glyphs of the timestamp must share one horizontal baseline.
            final uniqueTops = lines.map((b) => b.top.round()).toSet();
            expect(
              uniqueTops.length,
              1,
              reason: 'Timestamp "$label" wrapped at ${scale}x scale: $lines',
            );
          }
        },
      );
    }

    testWidgets('SeekBar keeps hour-long remaining timestamps on one line', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(900, 300);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            coreEventSourceProvider.overrideWithValue(const Stream.empty()),
            playbackProvider.overrideWith(
              () => _FixedPlayback(
                const PlaybackUiState(
                  state: PlaybackStateDto.playing,
                  trackId: 1,
                  durationMs: 5400000, // 1:30:00
                ),
              ),
            ),
            positionProvider.overrideWith(() => _FixedPosition(1477000)),
            showRemainingTimeProvider.overrideWith(
              () => _FixedShowRemaining(true),
            ),
          ],
          child: MaterialApp(
            theme: lekisDarkTheme(),
            home: const MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(1.5)),
              child: Scaffold(
                body: Center(
                  child: SizedBox(
                    width: 480,
                    child: SeekBar(inlineTimes: true),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);

      final remainingFinder = find.text('-1:05:23');
      expect(remainingFinder, findsOneWidget);
      final paragraph = tester.renderObject<RenderParagraph>(remainingFinder);
      final boxes = paragraph.getBoxesForSelection(
        const TextSelection(baseOffset: 0, extentOffset: 8),
      );
      expect(boxes.map((b) => b.top.round()).toSet().length, 1);
    });
  });

  group('Sidebar brand header fit', () {
    for (final scale in const [1.0, 1.5, 2.0]) {
      testWidgets(
        '月兔音乐 displays cleanly without ellipsis truncation at ${scale}x scale',
        (tester) async {
          debugDefaultTargetPlatformOverride = TargetPlatform.linux;
          UiProfile.debugOverride = UiProfile.desktop;
          addTearDown(() {
            debugDefaultTargetPlatformOverride = null;
            UiProfile.debugOverride = null;
          });
          tester.view.physicalSize = const Size(1280, 800);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);

          await tester.pumpWidget(
            MaterialApp(
              theme: lekisDarkTheme(),
              home: LekisLocale(
                locale: const Locale('zh', 'CN'),
                child: MediaQuery(
                  data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                  child: Scaffold(
                    body: Row(
                      children: [
                        LekisSidebar(
                          selected: LekisDestination.library,
                          onSelected: (_) {},
                        ),
                        const Expanded(child: SizedBox()),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          final brandFinder = find.byKey(const ValueKey('sidebar.brand-title'));
          expect(brandFinder, findsOneWidget);
          final brandText = tester.widget<Text>(brandFinder);
          expect(brandText.data, '月兔音乐');
          expect(brandText.maxLines, 1);
          expect(brandText.softWrap, isFalse);
          expect(brandText.overflow, isNot(TextOverflow.ellipsis));

          // Wrapped in FittedBox(scaleDown) so all 4 characters stay inside
          // the sidebar width without clipping to "月兔...".
          final fittedFinder = find.ancestor(
            of: brandFinder,
            matching: find.byType(FittedBox),
          );
          expect(fittedFinder, findsOneWidget);
          expect(tester.widget<FittedBox>(fittedFinder).fit, BoxFit.scaleDown);

          final sidebarRect = tester.getRect(find.byType(LekisSidebar));
          final fittedRect = tester.getRect(fittedFinder);
          expect(fittedRect.right, lessThanOrEqualTo(sidebarRect.right));
        },
      );
    }
  });

  group('Linux integrated window chrome', () {
    test(
      'shouldUseLinuxIntegratedChrome respects platform, WM & env overrides',
      () {
        expect(
          shouldUseLinuxIntegratedChrome(
            platform: TargetPlatform.windows,
            environment: const {},
          ),
          isFalse,
        );
        expect(
          shouldUseLinuxIntegratedChrome(
            platform: TargetPlatform.macOS,
            environment: const {},
          ),
          isFalse,
        );
        expect(
          shouldUseLinuxIntegratedChrome(
            platform: TargetPlatform.linux,
            environment: const {'XDG_CURRENT_DESKTOP': 'X-Cinnamon'},
          ),
          isTrue,
        );
        expect(
          shouldUseLinuxIntegratedChrome(
            platform: TargetPlatform.linux,
            environment: const {'XDG_CURRENT_DESKTOP': 'ubuntu:GNOME'},
          ),
          isTrue,
        );
        expect(
          shouldUseLinuxIntegratedChrome(
            platform: TargetPlatform.linux,
            environment: const {'XDG_CURRENT_DESKTOP': 'KDE'},
          ),
          isTrue,
        );

        // Tiling WMs keep native WM behavior.
        expect(
          shouldUseLinuxIntegratedChrome(
            platform: TargetPlatform.linux,
            environment: const {'XDG_CURRENT_DESKTOP': 'Hyprland'},
          ),
          isFalse,
        );
        expect(
          shouldUseLinuxIntegratedChrome(
            platform: TargetPlatform.linux,
            environment: const {'SWAYSOCK': '/run/user/1000/sway-ipc.sock'},
          ),
          isFalse,
        );
        expect(
          shouldUseLinuxIntegratedChrome(
            platform: TargetPlatform.linux,
            environment: const {'I3SOCK': '/run/user/1000/i3/ipc-socket'},
          ),
          isFalse,
        );
        expect(
          shouldUseLinuxIntegratedChrome(
            platform: TargetPlatform.linux,
            environment: const {'XDG_CURRENT_DESKTOP': 'wlroots:niri'},
          ),
          isFalse,
        );

        // Explicit env overrides win.
        expect(
          shouldUseLinuxIntegratedChrome(
            platform: TargetPlatform.linux,
            environment: const {
              'XDG_CURRENT_DESKTOP': 'X-Cinnamon',
              'LEKIS_NATIVE_TITLEBAR': '1',
            },
          ),
          isFalse,
        );
        expect(
          shouldUseLinuxIntegratedChrome(
            platform: TargetPlatform.linux,
            environment: const {
              'XDG_CURRENT_DESKTOP': 'X-Cinnamon',
              'LEKIS_LINUX_CSD': '0',
            },
          ),
          isFalse,
        );
        expect(
          shouldUseLinuxIntegratedChrome(
            platform: TargetPlatform.linux,
            environment: const {
              'XDG_CURRENT_DESKTOP': 'Hyprland',
              'LEKIS_LINUX_CSD': '1',
            },
          ),
          isTrue,
        );
      },
    );

    testWidgets('acts as passthrough when disabled', (tester) async {
      final gateway = _FakeLinuxWindowGateway();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            coreEventSourceProvider.overrideWithValue(const Stream.empty()),
            playbackProvider.overrideWith(
              () => _FixedPlayback(const PlaybackUiState()),
            ),
            currentTrackProvider.overrideWith((ref) async => null),
            currentArtworkProvider.overrideWith((ref) async => null),
          ],
          child: MaterialApp(
            theme: lekisDarkTheme(),
            home: LinuxWindowChrome(
              gateway: gateway,
              enabledOverride: false,
              child: const Scaffold(body: Text('Body')),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byKey(LinuxWindowChrome.titleBarKey), findsNothing);
      expect(find.text('Body'), findsOneWidget);
      expect(gateway.attachCalls, 0);
    });

    testWidgets(
      'renders titlebar controls, handles drag/double-click/menu & fullscreen',
      (tester) async {
        final gateway = _FakeLinuxWindowGateway();
        tester.view.physicalSize = const Size(1280, 720);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              coreEventSourceProvider.overrideWithValue(const Stream.empty()),
              playbackProvider.overrideWith(
                () => _FixedPlayback(const PlaybackUiState()),
              ),
              currentTrackProvider.overrideWith((ref) async => null),
              currentArtworkProvider.overrideWith((ref) async => null),
            ],
            child: MaterialApp(
              theme: lekisDarkTheme(),
              home: LekisLocale(
                locale: const Locale('zh', 'CN'),
                child: LinuxWindowChrome(
                  gateway: gateway,
                  enabledOverride: true,
                  child: const Scaffold(body: Text('Body')),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        expect(gateway.attachCalls, 1);
        expect(find.byKey(LinuxWindowChrome.titleBarKey), findsOneWidget);
        expect(find.byKey(LinuxWindowChrome.frameBorderKey), findsOneWidget);
        expect(find.text('月兔音乐'), findsOneWidget);

        // Minimize / maximize / restore / close buttons delegate cleanly.
        await tester.tap(find.byKey(LinuxWindowChrome.minimizeKey));
        await tester.pump();
        expect(gateway.minimizeCalls, 1);

        await tester.tap(find.byKey(LinuxWindowChrome.maximizeKey));
        await tester.pump();
        expect(gateway.maximizeCalls, 1);
        // Maximized removes outer 1 px frame border.
        expect(find.byKey(LinuxWindowChrome.frameBorderKey), findsNothing);

        await tester.tap(find.byKey(LinuxWindowChrome.maximizeKey));
        await tester.pump();
        expect(gateway.unmaximizeCalls, 1);
        expect(find.byKey(LinuxWindowChrome.frameBorderKey), findsOneWidget);

        await tester.tap(find.byKey(LinuxWindowChrome.closeKey));
        await tester.pump();
        expect(gateway.closeCalls, 1);

        // Right-click opens native system menu.
        await tester.tap(
          find.byKey(LinuxWindowChrome.dragAreaKey),
          buttons: kSecondaryButton,
        );
        await tester.pump();
        expect(gateway.systemMenuPositions, hasLength(1));

        // Dragging titlebar starts native window move.
        await tester.drag(
          find.byKey(LinuxWindowChrome.dragAreaKey),
          const Offset(40, 12),
        );
        await tester.pump();
        expect(gateway.dragCalls, 1);

        // Double-clicking titlebar toggles maximize.
        final center = tester.getCenter(
          find.byKey(LinuxWindowChrome.dragAreaKey),
        );
        await tester.tapAt(center);
        await tester.pump(const Duration(milliseconds: 50));
        await tester.tapAt(center);
        await tester.pumpAndSettle();
        expect(gateway.toggleMaxCalls, 1);

        // Fullscreen hides titlebar & border completely.
        gateway.fullScreen = true;
        gateway.emitChange();
        await tester.pump();
        expect(find.byKey(LinuxWindowChrome.titleBarKey), findsNothing);
        expect(find.byKey(LinuxWindowChrome.frameBorderKey), findsNothing);
        expect(find.text('Body'), findsOneWidget);
      },
    );

    testWidgets(
      'preserves stateful child across maximize -> restore -> fullscreen -> exit',
      (tester) async {
        final gateway = _FakeLinuxWindowGateway();
        tester.view.physicalSize = const Size(1280, 720);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              coreEventSourceProvider.overrideWithValue(const Stream.empty()),
              playbackProvider.overrideWith(
                () => _FixedPlayback(const PlaybackUiState()),
              ),
              currentTrackProvider.overrideWith((ref) async => null),
              currentArtworkProvider.overrideWith((ref) async => null),
            ],
            child: MaterialApp(
              theme: lekisDarkTheme(),
              home: LinuxWindowChrome(
                gateway: gateway,
                enabledOverride: true,
                child: const _StatefulProbe(),
              ),
            ),
          ),
        );
        await tester.pump();

        expect(find.text('count:0'), findsOneWidget);
        await tester.tap(find.byKey(_StatefulProbe.buttonKey));
        await tester.tap(find.byKey(_StatefulProbe.buttonKey));
        await tester.pump();
        expect(find.text('count:2'), findsOneWidget);

        // Maximize -> state survives.
        gateway.maximize();
        await tester.pump();
        expect(find.text('count:2'), findsOneWidget);

        // Restore -> state survives.
        gateway.unmaximize();
        await tester.pump();
        expect(find.text('count:2'), findsOneWidget);

        // Enter fullscreen -> state survives.
        gateway.fullScreen = true;
        gateway.emitChange();
        await tester.pump();
        expect(find.text('count:2'), findsOneWidget);

        // Exit fullscreen -> state survives.
        gateway.fullScreen = false;
        gateway.emitChange();
        await tester.pump();
        expect(find.text('count:2'), findsOneWidget);
      },
    );

    testWidgets(
      'perimeter resize handles invoke startResizing with no seam gap',
      (tester) async {
        final gateway = _FakeLinuxWindowGateway();
        tester.view.physicalSize = const Size(800, 600);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              coreEventSourceProvider.overrideWithValue(const Stream.empty()),
              playbackProvider.overrideWith(
                () => _FixedPlayback(const PlaybackUiState()),
              ),
              currentTrackProvider.overrideWith((ref) async => null),
              currentArtworkProvider.overrideWith((ref) async => null),
            ],
            child: MaterialApp(
              theme: lekisDarkTheme(),
              home: LinuxWindowChrome(
                gateway: gateway,
                enabledOverride: true,
                child: const Scaffold(body: Text('Body')),
              ),
            ),
          ),
        );
        await tester.pump();

        // Top and right edges meet flush with the 5x5 top-right corner (no 5 px gap).
        final topRect = tester.getRect(
          find.byKey(LinuxWindowChrome.resizeEdgeKey(ResizeEdge.top)),
        );
        final rightRect = tester.getRect(
          find.byKey(LinuxWindowChrome.resizeEdgeKey(ResizeEdge.right)),
        );
        final topRightRect = tester.getRect(
          find.byKey(LinuxWindowChrome.resizeEdgeKey(ResizeEdge.topRight)),
        );
        expect(topRect.right, topRightRect.left);
        expect(rightRect.top, topRightRect.bottom);

        for (final edge in const [
          ResizeEdge.top,
          ResizeEdge.right,
          ResizeEdge.bottomRight,
          ResizeEdge.topRight,
        ]) {
          await tester.drag(
            find.byKey(LinuxWindowChrome.resizeEdgeKey(edge)),
            const Offset(8, 8),
          );
          await tester.pump();
        }
        expect(
          gateway.resizeEdges,
          containsAll(<ResizeEdge>[
            ResizeEdge.top,
            ResizeEdge.right,
            ResizeEdge.bottomRight,
            ResizeEdge.topRight,
          ]),
        );
      },
    );

    testWidgets(
      'titlebar handles narrow windows and 2.0x text scale without overflow or pending timers',
      (tester) async {
        final gateway = _FakeLinuxWindowGateway(canAttach: false);
        tester.view.physicalSize = const Size(220, 400);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              coreEventSourceProvider.overrideWithValue(const Stream.empty()),
              playbackProvider.overrideWith(
                () => _FixedPlayback(const PlaybackUiState()),
              ),
              currentTrackProvider.overrideWith((ref) async => null),
              currentArtworkProvider.overrideWith((ref) async => null),
            ],
            child: MaterialApp(
              theme: lekisDarkTheme(),
              home: MediaQuery(
                data: const MediaQueryData(textScaler: TextScaler.linear(2.0)),
                child: LekisLocale(
                  locale: const Locale('zh', 'CN'),
                  child: LinuxWindowChrome(
                    gateway: gateway,
                    enabledOverride: true,
                    child: const Scaffold(body: Text('Body')),
                  ),
                ),
              ),
            ),
          ),
        );
        // One initial attempt + one post-frame retry, with zero pending Timers.
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(gateway.attachCalls, 2);
      },
    );

    testWidgets(
      'PlayerBar paints Material ink layer above ambient surface fill',
      (tester) async {
        UiProfile.debugOverride = UiProfile.desktop;
        addTearDown(() => UiProfile.debugOverride = null);
        tester.view.physicalSize = const Size(1280, 600);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              coreEventSourceProvider.overrideWithValue(const Stream.empty()),
              playbackProvider.overrideWith(
                () => _FixedPlayback(
                  const PlaybackUiState(
                    state: PlaybackStateDto.playing,
                    trackId: 1,
                    durationMs: 240000,
                  ),
                ),
              ),
              positionProvider.overrideWith(() => _FixedPosition(30000)),
              currentTrackProvider.overrideWith((ref) async => null),
              currentArtworkProvider.overrideWith((ref) async => null),
            ],
            child: MaterialApp(
              theme: lekisDarkTheme(),
              home: const Scaffold(
                body: Align(
                  alignment: Alignment.bottomCenter,
                  child: PlayerBar(),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        final barAnimated = find.descendant(
          of: find.byType(PlayerBar),
          matching: find.byType(AnimatedContainer),
        );
        expect(barAnimated, findsWidgets);
        final materialInsideFill = find.descendant(
          of: barAnimated.first,
          matching: find.byWidgetPredicate(
            (w) => w is Material && w.type == MaterialType.transparency,
          ),
        );
        expect(materialInsideFill, findsWidgets);
      },
    );

    testWidgets('WindowCaptionSync sends title & dark caption on Linux', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);

      final calls = <MethodCall>[];
      const channel = MethodChannel('lekis/window');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            return null;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: lekisDarkTheme(),
          builder: (context, child) => LekisLocale(
            locale: const Locale('zh', 'CN'),
            child: WindowCaptionSync(child: child ?? const SizedBox.shrink()),
          ),
          home: const Scaffold(body: Text('Linux')),
        ),
      );
      await tester.pump();

      expect(
        calls.where((c) => c.method == 'setWindowTitle').single.arguments,
        '月兔音乐',
      );
      expect(
        calls.where((c) => c.method == 'setDarkCaption').single.arguments,
        isTrue,
      );
      expect(calls.where((c) => c.method == 'setTaskbarLabels'), isEmpty);
    });

    testWidgets(
      'hovering close/minimize/maximize inside MaterialApp.builder (no Overlay ancestor) shows tooltip without crashing and still closes window',
      (tester) async {
        final gateway = _FakeLinuxWindowGateway();
        tester.view.physicalSize = const Size(1280, 720);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              coreEventSourceProvider.overrideWithValue(const Stream.empty()),
              playbackProvider.overrideWith(
                () => _FixedPlayback(const PlaybackUiState()),
              ),
              currentTrackProvider.overrideWith((ref) async => null),
              currentArtworkProvider.overrideWith((ref) async => null),
            ],
            child: MaterialApp(
              theme: lekisDarkTheme(),
              // Exact production wiring in LekisApp: LinuxWindowChrome sits
              // in MaterialApp.builder ABOVE Navigator & Overlay.
              builder: (context, child) => LekisLocale(
                locale: const Locale('zh', 'CN'),
                child: LinuxWindowChrome(
                  gateway: gateway,
                  enabledOverride: true,
                  child: child ?? const SizedBox.shrink(),
                ),
              ),
              home: const Scaffold(body: Text('Body')),
            ),
          ),
        );
        await tester.pump();

        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);
        addTearDown(mouse.removePointer);

        // Hover over Close button past the 500 ms tooltip wait duration.
        await mouse.moveTo(
          tester.getCenter(find.byKey(LinuxWindowChrome.closeKey)),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 650));

        expect(tester.takeException(), isNull);
        expect(find.byType(ErrorWidget), findsNothing);
        expect(find.byKey(LinuxWindowChrome.hoverTooltipKey), findsOneWidget);
        expect(find.text('关闭'), findsOneWidget);
        // Title area stays visible (not collapsed to 0 px by an ErrorWidget).
        expect(find.text('月兔音乐'), findsOneWidget);

        // Moving to Maximize shows the hover tooltip without crashing.
        await mouse.moveTo(
          tester.getCenter(find.byKey(LinuxWindowChrome.maximizeKey)),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        expect(tester.takeException(), isNull);
        expect(find.byType(ErrorWidget), findsNothing);
        expect(find.text('最大化'), findsOneWidget);

        // Moving to Minimize shows the hover tooltip without crashing.
        await mouse.moveTo(
          tester.getCenter(find.byKey(LinuxWindowChrome.minimizeKey)),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        expect(tester.takeException(), isNull);
        expect(find.byType(ErrorWidget), findsNothing);
        expect(find.text('最小化'), findsOneWidget);

        // Clicking Close after hovering dismisses tooltip and closes window.
        await mouse.moveTo(
          tester.getCenter(find.byKey(LinuxWindowChrome.closeKey)),
        );
        await tester.pump(const Duration(milliseconds: 600));
        await tester.tap(find.byKey(LinuxWindowChrome.closeKey));
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.byType(ErrorWidget), findsNothing);
        expect(find.byKey(LinuxWindowChrome.hoverTooltipKey), findsNothing);
        expect(gateway.closeCalls, 1);
      },
    );
  });
}

class _StatefulProbe extends StatefulWidget {
  const _StatefulProbe();

  static const Key buttonKey = ValueKey('stateful-probe.inc');

  @override
  State<_StatefulProbe> createState() => _StatefulProbeState();
}

class _StatefulProbeState extends State<_StatefulProbe> {
  int _count = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: TextButton(
          key: _StatefulProbe.buttonKey,
          onPressed: () => setState(() => _count++),
          child: Text('count:$_count'),
        ),
      ),
    );
  }
}
