// Feature tests for the redesigned Desktop Mini Player (v1.5.0) and
// MiniModeController / MiniModeHost lifecycle (no FFI required).

import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/bridge/core_events.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/mini_mode/mini_cover_backdrop.dart';
import 'package:lekis/src/features/mini_mode/mini_mode_controller.dart';
import 'package:lekis/src/features/mini_mode/mini_player_window.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/platform/ui_profile.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

class _FakeMiniGateway implements MiniWindowGateway {
  final settings = <String, String>{};
  final calls = <String>[];
  Rect bounds = const Rect.fromLTWH(120, 80, 1280, 820);
  bool failRestoreOnce = false;
  void Function(Rect)? _onMoved;

  static const _snapshot = FullWindowSnapshot(
    bounds: Rect.fromLTWH(120, 80, 1280, 820),
    maximized: false,
    alwaysOnTop: false,
    resizable: true,
    maximizable: true,
    titleBarHidden: false,
    minimumSize: Size(480, 400),
  );

  @override
  bool get isAvailable => true;

  @override
  Future<FullWindowSnapshot> capture() async => _snapshot;

  @override
  List<Rect> workAreas() => const [Rect.fromLTWH(0, 0, 1920, 1040)];

  @override
  Future<void> applyMini(Rect b) async {
    calls.add('applyMini');
    bounds = b;
  }

  @override
  Future<void> restore(FullWindowSnapshot snapshot) async {
    if (failRestoreOnce) {
      failRestoreOnce = false;
      throw StateError('transient restore failure');
    }
    calls.add('restore');
    bounds = snapshot.bounds;
  }

  @override
  Rect? currentBounds() => bounds;

  @override
  void startDragging() => calls.add('drag');

  @override
  VoidCallback listenMoves(void Function(Rect bounds) onMoved) {
    _onMoved = onMoved;
    return () => _onMoved = null;
  }

  void simulateMove(Offset topLeft) {
    bounds = topLeft & bounds.size;
    _onMoved?.call(bounds);
  }

  @override
  Future<String?> getSetting(String key) async => settings[key];

  @override
  Future<void> setSetting(String key, String value) async {
    settings[key] = value;
  }
}

class _MutablePlayback extends PlaybackController {
  _MutablePlayback(this._initial);
  final PlaybackUiState _initial;

  @override
  PlaybackUiState build() => _initial;

  void setVolumeState(double v) => state = state.copyWith(volume: v);
}

class _FixedPosition extends PositionController {
  @override
  int build() => 76000;
}

class _SpyPlayerActions extends PlayerActions {
  _SpyPlayerActions(super.ref, this._playback);

  final _MutablePlayback _playback;
  final calls = <String>[];

  @override
  void playPause() => calls.add('playPause');

  @override
  void next() => calls.add('next');

  @override
  void previous() => calls.add('previous');

  @override
  void setVolume(double volume) {
    calls.add('volume:${volume.toStringAsFixed(2)}');
    _playback.setVolumeState(volume);
  }

  @override
  void toggleMute() {
    final next = _playback.state.volume <= 0.001 ? 0.8 : 0.0;
    calls.add('toggleMute->${next.toStringAsFixed(1)}');
    _playback.setVolumeState(next);
  }

  @override
  Future<void> setLoved(int trackId, bool loved) async {
    calls.add('love:$trackId:$loved');
  }
}

TrackDto _sampleTrack({bool loved = false}) => TrackDto(
  id: 42,
  uid: 'track-42',
  title: 'Moonlit Sonata',
  artists: const ['Luna Ensemble'],
  albumTitle: 'Night Studies',
  durationMs: BigInt.from(180000),
  genres: const ['Classical'],
  loved: loved,
  playCount: 3,
  isLocal: true,
);

void main() {
  group('MiniModeController & geometry', () {
    test(
      'enters, saves debounced moves, and recovers from failed restore',
      () async {
        final gateway = _FakeMiniGateway();
        final container = ProviderContainer(
          overrides: [
            miniWindowGatewayProvider.overrideWithValue(gateway),
            miniModeSupportedProvider.overrideWithValue(true),
          ],
        );
        addTearDown(container.dispose);

        final ctrl = container.read(miniModeProvider.notifier);
        await ctrl.enter();
        expect(container.read(miniModeProvider), isTrue);
        expect(gateway.bounds.size, kMiniWindowSize);

        gateway.simulateMove(const Offset(500, 260));
        await Future<void>.delayed(const Duration(milliseconds: 450));
        expect(gateway.settings[MiniModeSettingKeys.position], '500,260');

        gateway.failRestoreOnce = true;
        await ctrl.exit();
        expect(
          container.read(miniModeProvider),
          isTrue,
          reason: 'stays in mini mode if native restore throws transiently',
        );

        await ctrl.exit();
        expect(container.read(miniModeProvider), isFalse);
        expect(gateway.calls, contains('restore'));
      },
    );

    test(
      'placeMiniWindow falls back to work-area corner when saved is off-screen',
      () {
        const workAreas = [Rect.fromLTWH(0, 0, 1920, 1040)];
        final rect = placeMiniWindow(
          saved: const Offset(2800, 100),
          fullBounds: const Rect.fromLTWH(100, 100, 1280, 800),
          workAreas: workAreas,
        );
        expect(rect.size, kMiniWindowSize);
        expect(rect.right, 1920 - 24);
        expect(rect.bottom, 1040 - 24);
      },
    );
  });

  group('MiniPlayerView & MiniModeHost', () {
    Future<({_FakeMiniGateway gateway, _SpyPlayerActions actions})> pumpMini(
      WidgetTester tester, {
      Size size = kMiniWindowSize,
      bool loved = false,
      double volume = 0.72,
      double textScale = 1.0,
    }) async {
      UiProfile.debugOverride = UiProfile.desktop;
      addTearDown(() => UiProfile.debugOverride = null);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);

      final gateway = _FakeMiniGateway();
      late _MutablePlayback playback;
      late _SpyPlayerActions actions;

      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          retry: (_, _) => null,
          overrides: [
            coreEventSourceProvider.overrideWithValue(const Stream.empty()),
            miniWindowGatewayProvider.overrideWithValue(gateway),
            miniModeSupportedProvider.overrideWithValue(true),
            playbackProvider.overrideWith(
              () => playback = _MutablePlayback(
                PlaybackUiState(
                  state: PlaybackStateDto.playing,
                  trackId: 42,
                  durationMs: 180000,
                  queueLength: 4,
                  queueIndex: 1,
                  volume: volume,
                ),
              ),
            ),
            positionProvider.overrideWith(_FixedPosition.new),
            playerActionsProvider.overrideWith(
              (ref) => actions = _SpyPlayerActions(ref, playback),
            ),
            currentTrackProvider.overrideWith(
              (_) async => _sampleTrack(loved: loved),
            ),
            currentArtworkProvider.overrideWith((_) async => null),
          ],
          child: LekisLocale(
            locale: const Locale('en'),
            child: MaterialApp(
              theme: lekisDarkTheme(),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(textScale)),
                child: child ?? const SizedBox.shrink(),
              ),
              home: const MiniPlayerView(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return (gateway: gateway, actions: actions);
    }

    testWidgets(
      'displays track metadata, timestamps, love, mute, and panorama toggle',
      (tester) async {
        final ctx = await pumpMini(tester, volume: 0.60);

        expect(find.text('Moonlit Sonata'), findsOneWidget);
        expect(find.text('Luna Ensemble · Night Studies'), findsOneWidget);
        expect(find.text('1:16'), findsOneWidget);
        expect(find.text('3:00'), findsOneWidget);

        await tester.tap(find.byKey(MiniPlayerView.loveKey));
        await tester.pump();
        expect(ctx.actions.calls, contains('love:42:true'));

        await tester.tap(find.byKey(MiniPlayerView.muteKey));
        await tester.pump();
        expect(ctx.actions.calls, contains('toggleMute->0.0'));
        expect(find.text('0%'), findsOneWidget);

        // Volume HUD auto-dismisses after 1.2s.
        await tester.pump(const Duration(milliseconds: 1300));
        expect(find.text('0%'), findsNothing);

        await tester.tap(find.byKey(MiniPlayerView.coverToggleKey));
        await tester.pumpAndSettle();
        final backdrop = tester.widget<MiniCoverBackdrop>(
          find.byType(MiniCoverBackdrop),
        );
        expect(backdrop.panorama, isTrue);
        expect(
          ctx.gateway.settings['desktop.mini_player.cover_style'],
          'panorama',
        );
      },
    );

    testWidgets(
      'mouse wheel scroll adjusts volume and displays floating Volume HUD',
      (tester) async {
        final ctx = await pumpMini(tester, volume: 0.50);

        final center = tester.getCenter(find.byType(MiniPlayerView));
        final pointer = TestPointer(1, PointerDeviceKind.mouse);
        await tester.sendEventToBinding(pointer.hover(center));
        await tester.sendEventToBinding(pointer.scroll(const Offset(0, -120)));
        await tester.pump();

        expect(ctx.actions.calls, contains('volume:0.54'));
        expect(find.text('54%'), findsOneWidget);

        await tester.pump(const Duration(milliseconds: 1300));
        expect(find.text('54%'), findsNothing);
      },
    );

    testWidgets('compact 200x72 layout renders without overflow errors', (
      tester,
    ) async {
      await pumpMini(tester, size: const Size(200, 72));
      expect(tester.takeException(), isNull);
      expect(find.byKey(MiniPlayerView.expandKey), findsOneWidget);
      expect(find.byKey(MiniPlayerView.loveKey), findsNothing);
      expect(find.byKey(MiniPlayerView.muteKey), findsNothing);
    });

    testWidgets(
      'MiniPlayerView renders without overflow at 70%, 200%, and 250% font scale',
      (tester) async {
        for (final size in [kMiniWindowSize, const Size(200, 72)]) {
          for (final scale in [0.7, 2.0, 2.5]) {
            await pumpMini(tester, size: size, textScale: scale);
            expect(
              tester.takeException(),
              isNull,
              reason: 'size=$size scale=$scale',
            );
            expect(find.text('Moonlit Sonata'), findsOneWidget);
          }
        }
      },
    );

    testWidgets(
      'MiniModeHost preserves full-window widget state across enter/exit',
      (tester) async {
        UiProfile.debugOverride = UiProfile.desktop;
        addTearDown(() => UiProfile.debugOverride = null);
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(1024, 720);
        addTearDown(tester.view.reset);

        final gateway = _FakeMiniGateway();
        late ProviderContainer container;
        var counter = 0;

        await tester.pumpWidget(
          ProviderScope(
            retry: (_, _) => null,
            overrides: [
              coreEventSourceProvider.overrideWithValue(const Stream.empty()),
              miniWindowGatewayProvider.overrideWithValue(gateway),
              miniModeSupportedProvider.overrideWithValue(true),
              playbackProvider.overrideWith(
                () => _MutablePlayback(const PlaybackUiState()),
              ),
              positionProvider.overrideWith(_FixedPosition.new),
              currentTrackProvider.overrideWith((_) async => null),
              currentArtworkProvider.overrideWith((_) async => null),
            ],
            child: Consumer(
              builder: (context, ref, _) {
                container = ProviderScope.containerOf(context);
                return LekisLocale(
                  locale: const Locale('en'),
                  child: MaterialApp(
                    theme: lekisDarkTheme(),
                    builder: (context, child) => MiniModeHost(child: child!),
                    home: StatefulBuilder(
                      builder: (_, setState) => Scaffold(
                        body: TextButton(
                          onPressed: () => setState(() => counter++),
                          child: Text('clicks=$counter'),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('clicks=0'));
        await tester.pump();
        expect(find.text('clicks=1'), findsOneWidget);

        await container.read(miniModeProvider.notifier).enter();
        await tester.pumpAndSettle();
        expect(find.byType(MiniPlayerView), findsOneWidget);

        await tester.tap(find.byKey(MiniPlayerView.expandKey));
        await tester.pumpAndSettle();
        expect(find.byType(MiniPlayerView), findsNothing);
        expect(find.text('clicks=1'), findsOneWidget);
      },
    );
  });
}
