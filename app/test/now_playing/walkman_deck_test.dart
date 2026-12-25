import 'dart:ui' show DisplayFeature, DisplayFeatureState, DisplayFeatureType;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/bridge/core_events.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/now_playing/now_playing_page.dart';
import 'package:lekis/src/features/now_playing/now_playing_providers.dart';
import 'package:lekis/src/features/now_playing/now_playing_style.dart';
import 'package:lekis/src/features/now_playing/walkman/reel_motion.dart';
import 'package:lekis/src/features/now_playing/walkman/walkman_postures.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/layout/fold.dart';
import 'package:lekis/src/theme/theme.dart';

class _FakePlayback extends PlaybackController {
  @override
  PlaybackUiState build() => const PlaybackUiState(
    state: PlaybackStateDto.paused,
    trackId: 11,
    durationMs: 240000,
    queueLength: 2,
    queueIndex: 0,
    volume: 0.7,
  );
}

class _FakePosition extends PositionController {
  @override
  int build() => 60000;
}

class _FixedStyle extends NowPlayingStyleNotifier {
  _FixedStyle(this.initial);
  final NowPlayingStyle initial;
  NowPlayingStyle _prev = NowPlayingStyle.cover;

  @override
  NowPlayingStyle build() {
    if (initial != NowPlayingStyle.walkman) _prev = initial;
    return initial;
  }

  @override
  Future<void> set(NowPlayingStyle value) async {
    if (value != NowPlayingStyle.walkman) {
      _prev = value;
    } else if (state != NowPlayingStyle.walkman) {
      _prev = state;
    }
    state = value;
  }

  @override
  Future<void> enterWalkman() => set(NowPlayingStyle.walkman);

  @override
  Future<void> exitWalkman() => set(_prev);
}

class _FixedWalkmanBool extends WalkmanBoolSettingNotifier {
  _FixedWalkmanBool(bool initial)
    : super(settingKey: 'test', defaultValue: initial);

  @override
  Future<void> set(bool value) async => state = value;
}

final _sampleTrack = TrackDto(
  id: 11,
  uid: 'walkman-test-11',
  title: 'Plastic Love',
  artists: const ['Mariya Takeuchi'],
  albumId: 4,
  albumTitle: 'Variety',
  durationMs: BigInt.from(240000),
  genres: const [],
  loved: false,
  playCount: 3,
  isLocal: true,
);

ProviderContainer _walkmanContainer({
  NowPlayingStyle style = NowPlayingStyle.walkman,
}) => ProviderContainer(
  overrides: [
    coreEventSourceProvider.overrideWithValue(const Stream.empty()),
    playbackProvider.overrideWith(_FakePlayback.new),
    positionProvider.overrideWith(_FakePosition.new),
    currentTrackProvider.overrideWith((ref) async => _sampleTrack),
    currentArtworkProvider.overrideWith((ref) async => null),
    lyricsProvider.overrideWith((ref, id) async => null),
    nowPlayingStyleProvider.overrideWith(() => _FixedStyle(style)),
    walkmanKeySoundsProvider.overrideWith(() => _FixedWalkmanBool(false)),
    walkmanHapticsProvider.overrideWith(() => _FixedWalkmanBool(false)),
  ],
);

Widget _pumpableHost({
  required ProviderContainer container,
  required Size size,
  List<DisplayFeature> displayFeatures = const [],
}) {
  return UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      theme: lekisDarkTheme(),
      home: MediaQuery(
        data: MediaQueryData(
          size: size,
          displayFeatures: displayFeatures,
          disableAnimations: true,
        ),
        child: const NowPlayingPage(),
      ),
    ),
  );
}

void main() {
  group('NowPlayingStyle.walkman', () {
    test('storage roundtrip preserves walkman style', () {
      expect(
        NowPlayingStyle.fromStorage(NowPlayingStyle.walkman.storageValue),
        NowPlayingStyle.walkman,
      );
      expect(NowPlayingStyle.walkman.storageValue, 'walkman');
    });
  });

  group('ReelMotion physics', () {
    test('empty reel spins faster than full reel and counter advances', () {
      final reels = ReelMotion();
      // Start of tape (progress = 0): left pack full, right hub empty.
      for (int i = 0; i < 40; i++) {
        reels.step(0.016, WalkmanTransport.playing, 0.0);
      }
      expect(reels.leftRadius, greaterThan(reels.rightRadius));
      expect(reels.rightDelta.abs(), greaterThan(reels.leftDelta.abs()));
      expect(reels.counter, greaterThan(0.0));

      reels.resetCounter();
      expect(reels.counter, 0.0);
    });

    test('winding accelerates and pausing coasts smoothly to zero', () {
      final reels = ReelMotion();
      for (int i = 0; i < 60; i++) {
        reels.step(0.016, WalkmanTransport.fastForwarding, 0.5);
      }
      expect(reels.tapeSpeed, greaterThan(ReelMotion.playSpeedMmPerSec * 4));

      for (int i = 0; i < 120; i++) {
        reels.step(0.016, WalkmanTransport.paused, 0.5);
      }
      expect(reels.tapeSpeed, 0.0);
    });
  });

  group('VuNeedlePhysics', () {
    test('silence maps to 0 and loud RMS deflects toward 0..+3 VU', () {
      expect(VuNeedlePhysics.deflection(0.0), 0.0);
      final nominal = VuNeedlePhysics.deflection(VuNeedlePhysics.dbToRms(0.0));
      final hot = VuNeedlePhysics.deflection(VuNeedlePhysics.dbToRms(3.0));
      expect(nominal, closeTo(20.0 / 23.0, 0.02));
      expect(hot, closeTo(1.0, 0.02));

      final physics = VuNeedlePhysics();
      for (int i = 0; i < 60; i++) {
        physics.step(0.016, nominal, 0.4);
      }
      expect(physics.left, closeTo(nominal, 0.05));
      expect(physics.right, closeTo(0.4, 0.05));
    });
  });

  group('resolveWalkmanPosture', () {
    test('selects Cover, Tabletop, and Unfolded accurately', () {
      expect(
        resolveWalkmanPosture(FoldInfo.none, const Size(380, 820)),
        WalkmanPosture.cover,
      );
      expect(
        resolveWalkmanPosture(FoldInfo.none, const Size(840, 900)),
        WalkmanPosture.unfolded,
      );

      const tabletop = FoldInfo(
        hingeBounds: Rect.fromLTWH(0, 400, 800, 20),
        hingeAxis: Axis.horizontal,
        isHalfOpened: true,
        isSeparating: true,
      );
      expect(
        resolveWalkmanPosture(tabletop, const Size(800, 820)),
        WalkmanPosture.tabletop,
      );

      const book = FoldInfo(
        hingeBounds: Rect.fromLTWH(390, 0, 20, 800),
        hingeAxis: Axis.vertical,
        isHalfOpened: true,
        isSeparating: true,
      );
      expect(
        resolveWalkmanPosture(book, const Size(800, 800)),
        WalkmanPosture.unfolded,
      );
    });
  });

  group('WalkmanDeckView foldable widget postures', () {
    testWidgets(
      'renders Cover posture on narrow folded screen without errors',
      (tester) async {
        final container = _walkmanContainer();
        addTearDown(container.dispose);

        await tester.pumpWidget(
          _pumpableHost(container: container, size: const Size(390, 844)),
        );
        await tester.pump();

        expect(
          find.byKey(const ValueKey('walkman.posture.cover')),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('walkman.key.play')), findsOneWidget);
        expect(find.text('LEKIS'), findsOneWidget);
      },
    );

    testWidgets(
      'renders Tabletop posture strictly split across horizontal hinge',
      (tester) async {
        final container = _walkmanContainer();
        addTearDown(container.dispose);

        await tester.pumpWidget(
          _pumpableHost(
            container: container,
            size: const Size(760, 820),
            displayFeatures: const [
              DisplayFeature(
                bounds: Rect.fromLTWH(0, 400, 760, 20),
                type: DisplayFeatureType.hinge,
                state: DisplayFeatureState.postureHalfOpened,
              ),
            ],
          ),
        );
        await tester.pump();

        expect(
          find.byKey(const ValueKey('walkman.posture.tabletop')),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('walkman.key.play')), findsOneWidget);
      },
    );

    testWidgets(
      'renders Unfolded posture on wide inner foldable display without errors',
      (tester) async {
        final container = _walkmanContainer();
        addTearDown(container.dispose);

        await tester.pumpWidget(
          _pumpableHost(
            container: container,
            size: const Size(884, 760),
            displayFeatures: const [
              DisplayFeature(
                bounds: Rect.fromLTWH(432, 0, 20, 760),
                type: DisplayFeatureType.fold,
                state: DisplayFeatureState.postureFlat,
              ),
            ],
          ),
        );
        await tester.pump();

        expect(
          find.byKey(const ValueKey('walkman.posture.unfolded')),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('walkman.key.stop')), findsOneWidget);
      },
    );

    testWidgets(
      'switches one-tap from standard Now Playing into Walkman and back',
      (tester) async {
        final container = _walkmanContainer(style: NowPlayingStyle.cassette);
        addTearDown(container.dispose);

        await tester.pumpWidget(
          _pumpableHost(container: container, size: const Size(390, 844)),
        );
        await tester.pump();

        expect(
          find.byKey(const ValueKey('now-playing.top-bar.style')),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const ValueKey('now-playing.top-bar.style')),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        await tester.tap(
          find.byKey(const ValueKey('now-playing.style-menu.walkman')),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));

        expect(
          container.read(nowPlayingStyleProvider),
          NowPlayingStyle.walkman,
        );
        expect(find.byKey(const ValueKey('walkman.exit')), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('walkman.exit')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(
          container.read(nowPlayingStyleProvider),
          NowPlayingStyle.cassette,
        );
      },
    );

    for (final viewport in const [
      Size(844, 390),
      Size(800, 360),
      Size(667, 340),
    ]) {
      testWidgets(
        'slab phone landscape ${viewport.width.toInt()}x${viewport.height.toInt()} renders without crash or overflow',
        (tester) async {
          tester.view.physicalSize = viewport;
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);

          final container = _walkmanContainer();
          addTearDown(container.dispose);

          await tester.pumpWidget(
            _pumpableHost(container: container, size: viewport),
          );
          await tester.pump();
          expect(tester.takeException(), isNull);
          expect(
            find.byKey(const ValueKey('walkman.posture.unfolded')),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey('walkman.key.play')),
            findsOneWidget,
          );

          // Toggle lyrics on in compact landscape (side-by-side split).
          container.read(nowPlayingPaneProvider.notifier).state =
              NowPlayingPane.lyrics;
          await tester.pump();
          expect(tester.takeException(), isNull);
          expect(find.byKey(const ValueKey('walkman.exit')), findsOneWidget);
        },
      );
    }

    for (final viewport in const [Size(1280, 800), Size(1024, 680)]) {
      testWidgets(
        'desktop ${viewport.width.toInt()}x${viewport.height.toInt()} renders single-chassis deck and lyrics split cleanly',
        (tester) async {
          tester.view.physicalSize = viewport;
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);

          final container = _walkmanContainer();
          addTearDown(container.dispose);

          await tester.pumpWidget(
            _pumpableHost(container: container, size: viewport),
          );
          await tester.pump();
          expect(tester.takeException(), isNull);
          expect(
            find.byKey(const ValueKey('walkman.posture.unfolded')),
            findsOneWidget,
          );
          expect(find.text('LEKIS'), findsOneWidget);
          expect(
            find.byKey(const ValueKey('walkman.key.play')),
            findsOneWidget,
          );
          expect(find.byKey(const ValueKey('walkman.exit')), findsOneWidget);

          container.read(nowPlayingPaneProvider.notifier).state =
              NowPlayingPane.lyrics;
          await tester.pump();
          expect(tester.takeException(), isNull);
          expect(find.byKey(const ValueKey('walkman.exit')), findsOneWidget);
        },
      );
    }
  });
}
