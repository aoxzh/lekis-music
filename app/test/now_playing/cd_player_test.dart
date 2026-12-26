import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/bridge/core_events.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/now_playing/cd_player/cd_disc_widget.dart';
import 'package:lekis/src/features/now_playing/now_playing_page.dart';
import 'package:lekis/src/features/now_playing/now_playing_providers.dart';
import 'package:lekis/src/features/now_playing/now_playing_style.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

class _FakePlayback extends PlaybackController {
  @override
  PlaybackUiState build() => const PlaybackUiState(
    state: PlaybackStateDto.paused,
    trackId: 21,
    durationMs: 215000,
    queueLength: 4,
    queueIndex: 1,
    volume: 0.65,
  );
}

class _FakePosition extends PositionController {
  @override
  int build() => 48000;
}

class _FixedStyle extends NowPlayingStyleNotifier {
  _FixedStyle(this.initial);

  final NowPlayingStyle initial;
  NowPlayingStyle _prev = NowPlayingStyle.cover;

  @override
  NowPlayingStyle build() {
    if (!initial.isFullDeck) _prev = initial;
    return initial;
  }

  @override
  Future<void> set(NowPlayingStyle value) async {
    if (!value.isFullDeck) {
      _prev = value;
    } else if (!state.isFullDeck) {
      _prev = state;
    }
    state = value;
  }

  @override
  Future<void> enterCdPlayer() => set(NowPlayingStyle.cdPlayer);

  @override
  Future<void> exitFullDeck() => set(_prev);
}

class _FixedBool extends WalkmanBoolSettingNotifier {
  _FixedBool(bool initial) : super(settingKey: 'test', defaultValue: initial);

  @override
  Future<void> set(bool value) async => state = value;
}

final _sampleTrack = TrackDto(
  id: 21,
  uid: 'cd-test-21',
  title: 'Night Drive',
  artists: const ['Moon Quartet'],
  albumId: 9,
  albumTitle: 'Sessions 1701',
  durationMs: BigInt.from(215000),
  genres: const [],
  loved: false,
  playCount: 2,
  isLocal: true,
);

ProviderContainer _cdContainer({
  NowPlayingStyle style = NowPlayingStyle.cdPlayer,
}) => ProviderContainer(
  overrides: [
    coreEventSourceProvider.overrideWithValue(const Stream.empty()),
    playbackProvider.overrideWith(_FakePlayback.new),
    positionProvider.overrideWith(_FakePosition.new),
    currentTrackProvider.overrideWith((ref) async => _sampleTrack),
    currentArtworkProvider.overrideWith((ref) async => null),
    lyricsProvider.overrideWith((ref, id) async => null),
    nowPlayingStyleProvider.overrideWith(() => _FixedStyle(style)),
    walkmanKeySoundsProvider.overrideWith(() => _FixedBool(false)),
    walkmanHapticsProvider.overrideWith(() => _FixedBool(false)),
  ],
);

Widget _host({
  required ProviderContainer container,
  required Size size,
  bool disableAnimations = true,
}) {
  return UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      theme: lekisDarkTheme(),
      home: MediaQuery(
        data: MediaQueryData(size: size, disableAnimations: disableAnimations),
        child: const NowPlayingPage(),
      ),
    ),
  );
}

void main() {
  group('NowPlayingStyle.cdPlayer', () {
    test('round-trips storage value, reports isFullDeck, and migrates legacy vinyl', () {
      expect(
        NowPlayingStyle.fromStorage(NowPlayingStyle.cdPlayer.storageValue),
        NowPlayingStyle.cdPlayer,
      );
      expect(NowPlayingStyle.cdPlayer.storageValue, 'cd_player');
      expect(NowPlayingStyle.cdPlayer.isFullDeck, isTrue);
      expect(NowPlayingStyle.cover.isFullDeck, isFalse);
      // Unknown / legacy values (e.g. 'vinyl') fall back to the CD player default.
      expect(NowPlayingStyle.fromStorage('vinyl'), NowPlayingStyle.cdPlayer);
      expect(NowPlayingStyle.fromStorage(null), NowPlayingStyle.cdPlayer);
    });

    test('CD player is the default Now Playing style', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      expect(container.read(nowPlayingStyleProvider), NowPlayingStyle.cdPlayer);
    });

    test('open acrylic lid stays compact and resolution-independent across heights', () {
      for (final height in const [240.0, 380.0, 560.0, 900.0]) {
        final matrix = CdAcrylicLid.lidTransformFor(
          angleRad: CdAcrylicLid.openAngleRad,
          height: height,
        );
        // Project the lid's front edge corners (x = ±width/2, y = height, z = 0)
        // in topCenter pivot coordinates.
        final halfW = height * 0.95 / 2;
        final v = matrix.storage;
        // Column-major 4x4: x' = v[0]*x, y' = v[5]*y, w = v[7]*y + v[15]
        final projectedY = (v[5] * height) / (v[7] * height + v[15]);
        final projectedHalfW = (v[0] * halfW) / (v[7] * height + v[15]);

        // Open lid rises ~10% of chassis height above rear hinges (never huge).
        expect(-projectedY / height, inInclusiveRange(0.07, 0.13));
        // Perspective flare stays subtle (< 8% wider than chassis, never exploding).
        expect(projectedHalfW / halfW, inInclusiveRange(1.01, 1.08));
      }
    });

    testWidgets(
      'switches one-tap from standard Now Playing into CD Player and back',
      (tester) async {
        final container = _cdContainer(style: NowPlayingStyle.cassette);
        addTearDown(container.dispose);

        await tester.pumpWidget(
          _host(container: container, size: const Size(390, 844)),
        );
        await tester.pump();

        expect(
          find.byKey(const ValueKey('now-playing.top-bar.style')),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const ValueKey('now-playing.top-bar.style')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('now-playing.style-menu.cdPlayer')),
        );
        await tester.pumpAndSettle();

        expect(
          container.read(nowPlayingStyleProvider),
          NowPlayingStyle.cdPlayer,
        );
        expect(find.byKey(const ValueKey('cd-player.view')), findsOneWidget);
        expect(
          find.byKey(const ValueKey('cd-player.key.play')),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('cd-player.volume')), findsOneWidget);
        expect(find.byKey(const ValueKey('cd-player.lcd')), findsOneWidget);
        expect(
          find.byKey(const ValueKey('cd-player.progress')),
          findsOneWidget,
        );

        // 交互测试：点击 LCD 切换剩余时间、切换桌面材质、直接点掀开盖缘合盖并再点亚克力盖掀开
        await tester.tap(find.byKey(const ValueKey('cd-player.lcd')));
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('cd-player.toggle-desk')));
        await tester.pump();
        expect(
          find.byKey(const ValueKey('cd-player.lid.open-edge')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const ValueKey('cd-player.lid.open-edge')));
        await tester.pump();
        expect(
          find.byKey(const ValueKey('cd-player.lid.open-edge')),
          findsNothing,
        );
        await tester.tap(find.byKey(const ValueKey('cd-player.lid')));
        await tester.pump();
        expect(
          find.byKey(const ValueKey('cd-player.lid.open-edge')),
          findsOneWidget,
        );

        // 一键退出回原磁带样式
        await tester.tap(find.byKey(const ValueKey('cd-player.exit')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(
          container.read(nowPlayingStyleProvider),
          NowPlayingStyle.cassette,
        );
        expect(tester.takeException(), isNull);
      },
    );

    for (final viewport in const [
      Size(320, 640),
      Size(390, 844),
      Size(640, 320),
      Size(640, 360),
      Size(844, 390),
      Size(1024, 600),
      Size(1280, 820),
    ]) {
      testWidgets(
        'renders cleanly at ${viewport.width.toInt()}x${viewport.height.toInt()} without overflow',
        (tester) async {
          final container = _cdContainer();
          addTearDown(container.dispose);

          await tester.pumpWidget(_host(container: container, size: viewport));
          await tester.pump();

          expect(find.byKey(const ValueKey('cd-player.view')), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }

    for (final viewport in const [Size(390, 844), Size(844, 360)]) {
      testWidgets(
        'refined cassette style renders cleanly at ${viewport.width.toInt()}x${viewport.height.toInt()}',
        (tester) async {
          final container = _cdContainer(style: NowPlayingStyle.cassette);
          addTearDown(container.dispose);

          await tester.pumpWidget(_host(container: container, size: viewport));
          await tester.pump();

          expect(
            find.byKey(const ValueKey('now-playing.style.cassette')),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        },
      );
    }
  });
}
