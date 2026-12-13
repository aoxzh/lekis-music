import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/bridge/core_events.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/now_playing/now_playing_page.dart';
import 'package:lekis/src/features/now_playing/now_playing_providers.dart';
import 'package:lekis/src/features/now_playing/now_playing_style.dart';
import 'package:lekis/src/features/now_playing/now_playing_turntable.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/player/widgets/player_controls.dart';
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
        data: MediaQueryData(
          size: size,
          disableAnimations: disableAnimations,
        ),
        child: const NowPlayingPage(),
      ),
    ),
  );
}

void main() {
  group('VinylRecordArtwork physics & reducedMotion', () {
    test('tonearm parks off-platter when paused and tracks grooves linearly', () {
      // Paused always returns to the arm rest regardless of track progress.
      for (final p in const [0.0, 0.35, 0.93, 1.0]) {
        expect(
          VinylRecordArtwork.tonearmAngleFor(isPlaying: false, progress: p),
          VinylRecordArtwork.restTonearmAngleRad,
        );
      }

      // Playing sweeps strictly linearly from outer groove to inner groove.
      final start = VinylRecordArtwork.tonearmAngleFor(
        isPlaying: true,
        progress: 0.0,
      );
      final mid = VinylRecordArtwork.tonearmAngleFor(
        isPlaying: true,
        progress: 0.5,
      );
      final end = VinylRecordArtwork.tonearmAngleFor(
        isPlaying: true,
        progress: 1.0,
      );
      expect(start, VinylRecordArtwork.playStartTonearmAngleRad);
      expect(end, VinylRecordArtwork.playEndTonearmAngleRad);
      expect(mid, closeTo((start + end) / 2, 1e-6));
      expect(VinylRecordArtwork.restTonearmAngleRad, lessThan(start));
      expect(start, lessThan(end));
    });

    testWidgets(
      'wide vinyl layout shows sleeve preview and aligns seek bar with volume',
      (tester) async {
        final container = _cdContainer(style: NowPlayingStyle.vinyl);
        addTearDown(container.dispose);

        tester.view.physicalSize = const Size(1280, 820);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          _host(container: container, size: const Size(1280, 820)),
        );
        await tester.pumpAndSettle();

        expect(find.byType(VinylRecordArtwork), findsOneWidget);
        expect(
          find.byKey(const ValueKey('now-playing.vinyl-sleeve')),
          findsOneWidget,
        );
        // SeekBar and VolumeControl share identical left and right alignment rails.
        final seekRect = tester.getRect(find.byType(SeekBar));
        final volumeFinder = find.byType(VolumeControl);
        if (volumeFinder.evaluate().isNotEmpty) {
          final volumeRect = tester.getRect(volumeFinder);
          expect(volumeRect.left, closeTo(seekRect.left, 1));
          expect(volumeRect.right, closeTo(seekRect.right, 1));
        }
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('spins with inertia and settles to zero frames after pause', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox.square(
                dimension: 280,
                child: VinylRecordArtwork(
                  cover: ColoredBox(color: Colors.amber),
                  isPlaying: true,
                  reducedMotion: false,
                  progress: 0.35,
                ),
              ),
            ),
          ),
        ),
      );

      // 播放中旋转 Ticker 运行，转动一段时间
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byKey(VinylRecordArtwork.vinylKey), findsOneWidget);

      // 切换暂停：惯性滑行后应自动停止 Ticker，不再持续调度帧
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox.square(
                dimension: 280,
                child: VinylRecordArtwork(
                  cover: ColoredBox(color: Colors.amber),
                  isPlaying: false,
                  reducedMotion: false,
                  progress: 0.35,
                ),
              ),
            ),
          ),
        ),
      );

      // 推进足够时间让惯性停稳且唱臂归位
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(tester.binding.hasScheduledFrame, isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('reducedMotion keeps vinyl completely still without ticker', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox.square(
                dimension: 260,
                child: VinylRecordArtwork(
                  cover: ColoredBox(color: Colors.teal),
                  isPlaying: true,
                  reducedMotion: true,
                ),
              ),
            ),
          ),
        ),
      );

      await tester.pump();
      expect(tester.binding.hasScheduledFrame, isFalse);
    });
  });

  group('NowPlayingStyle.cdPlayer', () {
    test('round-trips storage value and reports isFullDeck', () {
      expect(
        NowPlayingStyle.fromStorage(NowPlayingStyle.cdPlayer.storageValue),
        NowPlayingStyle.cdPlayer,
      );
      expect(NowPlayingStyle.cdPlayer.storageValue, 'cd_player');
      expect(NowPlayingStyle.cdPlayer.isFullDeck, isTrue);
      expect(NowPlayingStyle.vinyl.isFullDeck, isFalse);
    });

    testWidgets(
      'switches one-tap from standard Now Playing into CD Player and back',
      (tester) async {
        final container = _cdContainer(style: NowPlayingStyle.vinyl);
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
        expect(find.byKey(const ValueKey('cd-player.key.play')), findsOneWidget);
        expect(find.byKey(const ValueKey('cd-player.volume')), findsOneWidget);
        expect(find.byKey(const ValueKey('cd-player.lcd')), findsOneWidget);

        // 交互测试：开盖状态下点击 LCD 切换剩余时间、切换桌面材质、合盖并再次点击亚克力盖掀开
        await tester.tap(find.byKey(const ValueKey('cd-player.lcd')));
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('cd-player.toggle-desk')));
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('cd-player.toggle-lid')));
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('cd-player.lid')));
        await tester.pump();

        // 一键退出回原黑胶样式
        await tester.tap(find.byKey(const ValueKey('cd-player.exit')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(container.read(nowPlayingStyleProvider), NowPlayingStyle.vinyl);
        expect(tester.takeException(), isNull);
      },
    );

    for (final viewport in const [
      Size(320, 640),
      Size(390, 844),
      Size(844, 390),
      Size(1024, 600),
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
  });
}
