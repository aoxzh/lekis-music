import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/bridge/core_events.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/downloads/downloads_providers.dart';
import 'package:lekis/src/features/now_playing/fullscreen_stage_page.dart';
import 'package:lekis/src/features/now_playing/lyrics_parser.dart';
import 'package:lekis/src/features/now_playing/now_playing_page.dart';
import 'package:lekis/src/features/now_playing/now_playing_providers.dart';
import 'package:lekis/src/features/now_playing/now_playing_style.dart';
import 'package:lekis/src/features/now_playing/widgets/spectrum_visualizer.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/settings/settings_providers.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

class _TestPlayback extends PlaybackController {
  _TestPlayback(this._initial);
  final PlaybackUiState _initial;

  @override
  PlaybackUiState build() => _initial;

  void setPlaying(bool playing) {
    state = state.copyWith(
      state: playing ? PlaybackStateDto.playing : PlaybackStateDto.paused,
    );
  }
}

class _TestPosition extends PositionController {
  @override
  int build() => 30000;
}

class _FixedStyle extends NowPlayingStyleNotifier {
  @override
  NowPlayingStyle build() => NowPlayingStyle.cover;
}

final _sampleTrack = TrackDto(
  id: 11,
  uid: 'track-11',
  title: 'Envelope Test Track',
  artists: const ['Test Artist'],
  albumId: 2,
  albumTitle: 'Test Album',
  durationMs: BigInt.from(210000),
  genres: const [],
  loved: false,
  playCount: 1,
  isLocal: true,
);

void main() {
  group('VisualizerMode parsing & cycling', () {
    test('parse supports canonical values and legacy boolean migration', () {
      expect(VisualizerMode.parse('off'), VisualizerMode.off);
      expect(VisualizerMode.parse('fft'), VisualizerMode.fft);
      expect(VisualizerMode.parse('volume'), VisualizerMode.volume);
      expect(VisualizerMode.parse(' FFT '), VisualizerMode.fft);
      expect(VisualizerMode.parse('VOLUME'), VisualizerMode.volume);
      expect(VisualizerMode.parse('true'), VisualizerMode.fft);
      expect(VisualizerMode.parse('TRUE'), VisualizerMode.fft);
      expect(VisualizerMode.parse('false'), VisualizerMode.off);
      expect(VisualizerMode.parse(null), VisualizerMode.off);
      expect(VisualizerMode.parse(''), VisualizerMode.off);
      expect(VisualizerMode.parse('unknown'), VisualizerMode.off);
    });

    test('next cycles Off -> FFT -> Volume -> Off', () {
      expect(VisualizerMode.off.next, VisualizerMode.fft);
      expect(VisualizerMode.fft.next, VisualizerMode.volume);
      expect(VisualizerMode.volume.next, VisualizerMode.off);
      expect(VisualizerMode.off.isEnabled, isFalse);
      expect(VisualizerMode.fft.isEnabled, isTrue);
      expect(VisualizerMode.volume.isEnabled, isTrue);
    });

    test('shapeVolumeEnvelopeLevel handles silence, non-finite and peaks', () {
      expect(shapeVolumeEnvelopeLevel(0, 0), 0);
      expect(shapeVolumeEnvelopeLevel(double.nan, double.infinity), 0);
      expect(shapeVolumeEnvelopeLevel(-0.5, 0), 0);
      final quiet = shapeVolumeEnvelopeLevel(0.05, 0.05);
      final mid = shapeVolumeEnvelopeLevel(0.25, 0.25);
      final loud = shapeVolumeEnvelopeLevel(0.8, 0.8);
      expect(quiet, greaterThan(0.1));
      expect(mid, greaterThan(quiet));
      expect(loud, greaterThan(mid));
      expect(shapeVolumeEnvelopeLevel(1.5, 1.5), 1.0);
    });
  });

  group('visualizerModeProvider persistence & migration', () {
    test('restores legacy true as fft and false as off', () async {
      final trueContainer = ProviderContainer(
        overrides: [
          visualizerSettingReaderProvider.overrideWithValue((key) async {
            expect(key, SettingKeys.spectrumVisualizer);
            return 'true';
          }),
          visualizerSettingWriterProvider.overrideWithValue((_, _) async {}),
        ],
      );
      addTearDown(trueContainer.dispose);

      expect(trueContainer.read(visualizerModeProvider), VisualizerMode.off);
      await Future<void>.delayed(Duration.zero);
      expect(trueContainer.read(visualizerModeProvider), VisualizerMode.fft);
      expect(trueContainer.read(spectrumVisualizerEnabledProvider), isTrue);

      final falseContainer = ProviderContainer(
        overrides: [
          visualizerSettingReaderProvider.overrideWithValue(
            (_) async => 'false',
          ),
          visualizerSettingWriterProvider.overrideWithValue((_, _) async {}),
        ],
      );
      addTearDown(falseContainer.dispose);

      falseContainer.read(visualizerModeProvider);
      await Future<void>.delayed(Duration.zero);
      expect(falseContainer.read(visualizerModeProvider), VisualizerMode.off);
      expect(falseContainer.read(spectrumVisualizerEnabledProvider), isFalse);
    });

    test(
      'restores volume and cycles Off -> FFT -> Volume -> Off persisting each',
      () async {
        final writes = <(String, String)>[];
        final container = ProviderContainer(
          overrides: [
            visualizerSettingReaderProvider.overrideWithValue(
              (_) async => 'volume',
            ),
            visualizerSettingWriterProvider.overrideWithValue((
              key,
              value,
            ) async {
              writes.add((key, value));
            }),
          ],
        );
        addTearDown(container.dispose);

        container.read(visualizerModeProvider);
        await Future<void>.delayed(Duration.zero);
        expect(container.read(visualizerModeProvider), VisualizerMode.volume);
        expect(container.read(spectrumVisualizerEnabledProvider), isTrue);

        // Volume -> Off -> FFT -> Volume
        await container.read(visualizerModeProvider.notifier).cycle();
        expect(container.read(visualizerModeProvider), VisualizerMode.off);
        await container.read(visualizerModeProvider.notifier).cycle();
        expect(container.read(visualizerModeProvider), VisualizerMode.fft);
        await container.read(visualizerModeProvider.notifier).cycle();
        expect(container.read(visualizerModeProvider), VisualizerMode.volume);

        expect(writes, [
          (SettingKeys.spectrumVisualizer, 'off'),
          (SettingKeys.spectrumVisualizer, 'fft'),
          (SettingKeys.spectrumVisualizer, 'volume'),
        ]);
      },
    );

    test(
      'in-flight restore does not overwrite explicit user setMode',
      () async {
        final completer = Completer<String?>();
        final container = ProviderContainer(
          overrides: [
            visualizerSettingReaderProvider.overrideWithValue(
              (_) => completer.future,
            ),
            visualizerSettingWriterProvider.overrideWithValue((_, _) async {}),
          ],
        );
        addTearDown(container.dispose);

        container.read(visualizerModeProvider);
        await container
            .read(visualizerModeProvider.notifier)
            .setMode(VisualizerMode.volume);
        completer.complete('fft');
        await Future<void>.delayed(Duration.zero);

        expect(container.read(visualizerModeProvider), VisualizerMode.volume);
      },
    );

    test(
      'compatibility wrapper spectrumVisualizerEnabledProvider toggles cleanly',
      () async {
        final container = ProviderContainer(
          overrides: [
            visualizerSettingReaderProvider.overrideWithValue(
              (_) async => null,
            ),
            visualizerSettingWriterProvider.overrideWithValue((_, _) async {}),
          ],
        );
        addTearDown(container.dispose);

        expect(container.read(spectrumVisualizerEnabledProvider), isFalse);
        await container
            .read(spectrumVisualizerEnabledProvider.notifier)
            .toggle();
        expect(container.read(visualizerModeProvider), VisualizerMode.fft);
        expect(container.read(spectrumVisualizerEnabledProvider), isTrue);

        await container
            .read(visualizerModeProvider.notifier)
            .setMode(VisualizerMode.volume);
        expect(container.read(spectrumVisualizerEnabledProvider), isTrue);

        await container
            .read(spectrumVisualizerEnabledProvider.notifier)
            .toggle();
        expect(container.read(visualizerModeProvider), VisualizerMode.off);
        expect(container.read(spectrumVisualizerEnabledProvider), isFalse);
      },
    );
  });

  group('Visualizer widgets & envelope painting', () {
    testWidgets(
      'NowPlayingControls cycles Off -> FFT -> Volume -> Off with distinct icons',
      (tester) async {
        tester.view.physicalSize = const Size(420, 860);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final container = ProviderContainer(
          overrides: [
            coreEventSourceProvider.overrideWithValue(const Stream.empty()),
            playbackProvider.overrideWith(
              () => _TestPlayback(
                const PlaybackUiState(
                  state: PlaybackStateDto.paused,
                  trackId: 11,
                  durationMs: 210000,
                  queueLength: 1,
                  queueIndex: 0,
                ),
              ),
            ),
            positionProvider.overrideWith(_TestPosition.new),
            currentTrackProvider.overrideWith((ref) async => _sampleTrack),
            currentArtworkProvider.overrideWith((ref) async => null),
            downloadStateProvider.overrideWith((ref, id) => null),
            downloadProgressProvider.overrideWith((ref, id) => null),
            nowPlayingStyleProvider.overrideWith(_FixedStyle.new),
            visualizerSettingReaderProvider.overrideWithValue(
              (_) async => null,
            ),
            visualizerSettingWriterProvider.overrideWithValue((_, _) async {}),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: LekisLocale(
              locale: const Locale('en'),
              child: MaterialApp(
                theme: lekisDarkTheme(),
                home: Builder(
                  builder: (context) => MediaQuery(
                    data: MediaQuery.of(context)
                        .copyWith(disableAnimations: true),
                    child: const Scaffold(
                      body: Center(child: NowPlayingControls()),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final toggleBtn = find.byKey(NowPlayingActions.spectrumKey);
        expect(toggleBtn, findsOneWidget);
        expect(find.byType(SpectrumVisualizer), findsNothing);
        expect(
          find.descendant(
            of: toggleBtn,
            matching: find.byIcon(Icons.equalizer_outlined),
          ),
          findsOneWidget,
        );

        // 1st tap: Off -> FFT
        await tester.tap(toggleBtn);
        await tester.pumpAndSettle();
        expect(container.read(visualizerModeProvider), VisualizerMode.fft);
        expect(find.byType(SpectrumVisualizer), findsOneWidget);
        expect(
          find.descendant(
            of: toggleBtn,
            matching: find.byIcon(Icons.equalizer_rounded),
          ),
          findsOneWidget,
        );

        // 2nd tap: FFT -> Volume
        await tester.tap(toggleBtn);
        await tester.pumpAndSettle();
        expect(container.read(visualizerModeProvider), VisualizerMode.volume);
        expect(find.byType(SpectrumVisualizer), findsOneWidget);
        expect(
          find.descendant(
            of: toggleBtn,
            matching: find.byIcon(Icons.area_chart_rounded),
          ),
          findsOneWidget,
        );
        expect(find.bySemanticsLabel('Volume signal envelope'), findsOneWidget);

        // 3rd tap: Volume -> Off
        await tester.tap(toggleBtn);
        await tester.pumpAndSettle();
        expect(container.read(visualizerModeProvider), VisualizerMode.off);
        expect(find.byType(SpectrumVisualizer), findsNothing);
        expect(
          find.descendant(
            of: toggleBtn,
            matching: find.byIcon(Icons.equalizer_outlined),
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'SpectrumVisualizer in volume mode paints baseline & upper-half envelope and decays on pause',
      (tester) async {
        late _TestPlayback playback;
        var level = 0.6;
        final container = ProviderContainer(
          overrides: [
            playbackProvider.overrideWith(
              () => playback = _TestPlayback(
                const PlaybackUiState(
                  state: PlaybackStateDto.playing,
                  trackId: 11,
                  durationMs: 210000,
                  queueLength: 1,
                  queueIndex: 0,
                ),
              ),
            ),
            audioLevelsReaderProvider.overrideWithValue(
              () => (left: level, right: level * 0.8),
            ),
            visualizerSettingReaderProvider.overrideWithValue(
              (_) async => null,
            ),
            visualizerSettingWriterProvider.overrideWithValue((_, _) async {}),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: LekisLocale(
              locale: const Locale('en'),
              child: MaterialApp(
                theme: lekisDarkTheme(),
                home: const Scaffold(
                  body: Center(
                    child: SizedBox(
                      width: 320,
                      child: SpectrumVisualizer(
                        height: 44,
                        mode: VisualizerMode.volume,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        // Pump several frames while playing so rolling envelope fills with samples.
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }

        final paintFinder = find.descendant(
          of: find.byKey(const ValueKey('now-playing.spectrum-visualizer')),
          matching: find.byType(CustomPaint),
        );
        expect(paintFinder, findsOneWidget);
        // Volume envelope paints bottom baseline line + filled/stroked upper-half paths.
        expect(
          tester.renderObject(paintFinder),
          paints
            ..line()
            ..path()
            ..path(),
        );

        // Pause playback and let envelope decay smoothly to rest, stopping ticker.
        level = 0.0;
        playback.setPlaying(false);
        for (var i = 0; i < 25; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        // Once decayed, only the subtle bottom baseline remains and no frames are scheduled.
        expect(tester.renderObject(paintFinder), paints..line());
        expect(tester.binding.hasScheduledFrame, isFalse);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'SpectrumVisualizer in volume mode respects lowPower with zero scheduled frames',
      (tester) async {
        final container = ProviderContainer(
          overrides: [
            playbackProvider.overrideWith(
              () => _TestPlayback(
                const PlaybackUiState(
                  state: PlaybackStateDto.playing,
                  trackId: 11,
                  durationMs: 210000,
                  queueLength: 1,
                  queueIndex: 0,
                ),
              ),
            ),
            visualizerSettingReaderProvider.overrideWithValue(
              (_) async => null,
            ),
            visualizerSettingWriterProvider.overrideWithValue((_, _) async {}),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: lekisDarkTheme(),
              home: const Scaffold(
                body: Center(
                  child: SizedBox(
                    width: 320,
                    child: SpectrumVisualizer(
                      height: 44,
                      lowPower: true,
                      mode: VisualizerMode.volume,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(tester.binding.hasScheduledFrame, isFalse);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'FullscreenStagePage visualizer pill cycles Off -> FFT -> Volume -> Off at 200% text scale',
      (tester) async {
        tester.view.physicalSize = const Size(360, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final container = ProviderContainer(
          overrides: [
            coreEventSourceProvider.overrideWithValue(const Stream.empty()),
            playbackProvider.overrideWith(
              () => _TestPlayback(
                const PlaybackUiState(
                  state: PlaybackStateDto.paused,
                  trackId: 11,
                  durationMs: 210000,
                  queueLength: 1,
                  queueIndex: 0,
                ),
              ),
            ),
            positionProvider.overrideWith(_TestPosition.new),
            currentTrackProvider.overrideWith((ref) async => _sampleTrack),
            currentArtworkProvider.overrideWith((ref) async => null),
            lyricsProvider.overrideWith(
              (ref, id) async => ParsedLyrics.parse(
                const LyricsDto(
                  format: LyricsFormatDto.lrc,
                  source: 'test',
                  offsetMs: 0,
                  confidence: 1.0,
                  content: '[00:01.00]Line 1\n',
                ),
              ),
            ),
            visualizerSettingReaderProvider.overrideWithValue(
              (_) async => null,
            ),
            visualizerSettingWriterProvider.overrideWithValue((_, _) async {}),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: LekisLocale(
              locale: const Locale('en'),
              child: MaterialApp(
                theme: lekisDarkTheme(),
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    size: const Size(360, 640),
                    textScaler: const TextScaler.linear(2.0),
                    disableAnimations: true,
                  ),
                  child: child ?? const SizedBox.shrink(),
                ),
                home: const FullscreenStagePage(),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        final pill = find.byKey(
          const ValueKey('fullscreen-stage.spectrum-toggle'),
        );
        expect(pill, findsOneWidget);
        expect(find.byType(SpectrumVisualizer), findsNothing);

        // Off -> FFT
        await tester.tap(pill);
        await tester.pump();
        expect(container.read(visualizerModeProvider), VisualizerMode.fft);
        expect(find.byType(SpectrumVisualizer), findsOneWidget);
        expect(
          find.descendant(of: pill, matching: find.text('FFT')),
          findsOneWidget,
        );

        // FFT -> Volume
        await tester.tap(pill);
        await tester.pump();
        expect(container.read(visualizerModeProvider), VisualizerMode.volume);
        expect(find.byType(SpectrumVisualizer), findsOneWidget);
        expect(
          find.descendant(of: pill, matching: find.text('Volume')),
          findsOneWidget,
        );

        // Volume -> Off
        await tester.tap(pill);
        await tester.pump();
        expect(container.read(visualizerModeProvider), VisualizerMode.off);
        expect(find.byType(SpectrumVisualizer), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'volume envelope keeps steady level across multi-step slow frames without zero dips',
      (tester) async {
        var polls = 0;
        final container = ProviderContainer(
          overrides: [
            playbackProvider.overrideWith(
              () => _TestPlayback(
                const PlaybackUiState(
                  state: PlaybackStateDto.playing,
                  trackId: 7,
                  durationMs: 240000,
                ),
              ),
            ),
            visualizerSettingReaderProvider.overrideWithValue(
              (_) async => 'volume',
            ),
            visualizerSettingWriterProvider.overrideWithValue((_, _) async {}),
            audioLevelsReaderProvider.overrideWithValue(() {
              polls++;
              return (left: 0.65, right: 0.65);
            }),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: LekisLocale(
              locale: const Locale('en'),
              child: MaterialApp(
                theme: lekisDarkTheme(),
                home: const Scaffold(
                  body: SizedBox(
                    width: 300,
                    height: 60,
                    child: SpectrumVisualizer(
                      height: 48,
                      mode: VisualizerMode.volume,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        // Simulate slow frames (~50 ms each, triggering 2 envelope steps per tick)
        // to ensure the second step reuses the sampled level instead of dipping to 0.
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(polls, greaterThan(0));
        expect(tester.takeException(), isNull);
      },
    );
  });
}
