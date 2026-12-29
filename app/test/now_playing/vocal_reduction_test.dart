// Unit and widget tests for Apple Music Sing real-time vocal attenuation UI.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/now_playing/lyrics_parser.dart';
import 'package:lekis/src/features/now_playing/lyrics_view.dart';
import 'package:lekis/src/features/now_playing/now_playing_providers.dart';
import 'package:lekis/src/features/now_playing/playback_tools_sheet.dart';
import 'package:lekis/src/features/now_playing/vocal_reduction_provider.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/settings/settings_providers.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

class _FakePlayerActions extends PlayerActions {
  _FakePlayerActions(super.ref, {this.initialVocal = 0.0, this.snapshot});

  double initialVocal;
  SignalPathDto? snapshot;
  final List<double> recordedAmounts = [];

  @override
  double vocalReduction() => initialVocal;

  @override
  void setVocalReduction(double amount) {
    final clamped = amount.clamp(0.0, 1.0);
    initialVocal = clamped;
    recordedAmounts.add(clamped);
  }

  @override
  SignalPathDto? signalPath() => snapshot;
}

class _FakePlayback extends PlaybackController {
  @override
  PlaybackUiState build() => const PlaybackUiState(
    state: PlaybackStateDto.playing,
    trackId: 1,
    durationMs: 180000,
    queueLength: 1,
    queueIndex: 0,
  );
}

class _ZeroPosition extends PositionController {
  @override
  int build() => 0;
}

class _StaticSetting extends SettingNotifier {
  _StaticSetting(super.key, [this._values = const {}]);

  final Map<String, String?> _values;

  @override
  Future<String?> build() async => _values[key];
}

ParsedLyrics _sampleLyrics() => const ParsedLyrics(
  synced: false,
  source: 'embedded',
  format: LyricsFormatDto.plain,
  lines: [
    LyricLine(0, 'First line of the chorus'),
    LyricLine(4000, 'Second line fading into the night'),
  ],
);

const SignalPathDto _exclusiveSignalPath = SignalPathDto(
  sourceCodec: 'FLAC',
  sourceSampleRate: 96000,
  sourceBitsPerSample: 24,
  sourceChannels: 2,
  sourceBitrateKbps: 2600,
  isDop: false,
  isBitPerfect: true,
  resamplerActive: false,
  outputSampleRate: 96000,
  outputBackend: 'WASAPI Exclusive',
  outputDevice: 'USB DAC',
  outputMode: 'exclusive',
  replaygainDb: null,
  geqActive: false,
  peqActive: false,
  peqBandCount: 0,
  crossfeedActive: false,
  vocalReduction: 0.0,
  balance: 0.0,
  tempoSpeed: 1.0,
  pitchSemitones: 0.0,
  skipSilence: false,
  limiterActive: false,
);

const SignalPathDto _sharedSignalPath = SignalPathDto(
  sourceCodec: 'FLAC',
  sourceSampleRate: 44100,
  sourceBitsPerSample: 16,
  sourceChannels: 2,
  sourceBitrateKbps: 900,
  isDop: false,
  isBitPerfect: false,
  resamplerActive: false,
  outputSampleRate: 44100,
  outputBackend: 'WASAPI',
  outputDevice: null,
  outputMode: 'shared',
  replaygainDb: null,
  geqActive: false,
  peqActive: false,
  peqBandCount: 0,
  crossfeedActive: false,
  vocalReduction: 0.5,
  balance: 0.0,
  tempoSpeed: 1.0,
  pitchSemitones: 0.0,
  skipSilence: false,
  limiterActive: false,
);

void main() {
  test(
    'vocalReductionProvider initializes, clamps, and toggles 0.0 <-> 0.85',
    () {
      late _FakePlayerActions actions;
      final container = ProviderContainer(
        overrides: [
          playerActionsProvider.overrideWith((ref) {
            actions = _FakePlayerActions(ref, initialVocal: 1.5);
            return actions;
          }),
        ],
      );
      addTearDown(container.dispose);

      // Out-of-range initial value is clamped to 1.0.
      expect(container.read(vocalReductionProvider), 1.0);

      final notifier = container.read(vocalReductionProvider.notifier);
      notifier.setAmount(-0.4);
      expect(container.read(vocalReductionProvider), 0.0);
      expect(actions.recordedAmounts.last, 0.0);

      notifier.setAmount(2.3);
      expect(container.read(vocalReductionProvider), 1.0);
      expect(actions.recordedAmounts.last, 1.0);

      notifier.setAmount(double.nan);
      expect(container.read(vocalReductionProvider), 0.0);
      expect(actions.recordedAmounts.last, 0.0);

      // Toggle switches 0.0 -> 0.85 -> 0.0.
      notifier.toggle();
      expect(container.read(vocalReductionProvider), 0.85);
      expect(actions.recordedAmounts.last, 0.85);

      notifier.toggle();
      expect(container.read(vocalReductionProvider), 0.0);
      expect(actions.recordedAmounts.last, 0.0);
    },
  );

  testWidgets('LyricsView hides Sing pill by default when setting is off', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(480, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          playerActionsProvider.overrideWith(
            (ref) => _FakePlayerActions(
              ref,
              initialVocal: 0.0,
              snapshot: _sharedSignalPath,
            ),
          ),
          lyricsProvider(1).overrideWith((ref) async => _sampleLyrics()),
          lyricsPrefetchProvider.overrideWith((ref) {}),
          settingProvider.overrideWith2((k) => _StaticSetting(k)),
          positionProvider.overrideWith(_ZeroPosition.new),
          playbackProvider.overrideWith(_FakePlayback.new),
        ],
        child: LekisLocale(
          locale: const Locale('en'),
          child: MaterialApp(
            theme: lekisDarkTheme(),
            home: const Scaffold(body: LyricsView(trackId: 1)),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('lyrics.sing-button')), findsNothing);
    expect(find.byKey(const ValueKey('lyrics.sing-bar')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'LyricsView Sing pill opens inline slider bar and toggles vocals cleanly when enabled',
    (tester) async {
      late _FakePlayerActions actions;
      for (final size in [const Size(320, 640), const Size(960, 720)]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          ProviderScope(
            key: UniqueKey(),
            overrides: [
              playerActionsProvider.overrideWith((ref) {
                actions = _FakePlayerActions(
                  ref,
                  initialVocal: 0.0,
                  snapshot: _sharedSignalPath,
                );
                return actions;
              }),
              lyricsProvider(1).overrideWith((ref) async => _sampleLyrics()),
              lyricsPrefetchProvider.overrideWith((ref) {}),
              settingProvider.overrideWith2(
                (k) =>
                    _StaticSetting(k, {SettingKeys.lyricsSingButton: 'true'}),
              ),
              positionProvider.overrideWith(_ZeroPosition.new),
              playbackProvider.overrideWith(_FakePlayback.new),
            ],
            child: LekisLocale(
              locale: const Locale('en'),
              child: MaterialApp(
                theme: lekisDarkTheme(),
                home: MediaQuery(
                  data: MediaQueryData(size: size, disableAnimations: true),
                  child: const Scaffold(body: LyricsView(trackId: 1)),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Mic pill starts inactive and slider bar is closed.
        final singButton = find.byKey(const ValueKey('lyrics.sing-button'));
        expect(singButton, findsOneWidget);
        expect(find.byIcon(Icons.mic_none_rounded), findsOneWidget);
        expect(find.byKey(const ValueKey('lyrics.sing-bar')), findsNothing);

        // Tap Sing pill to open inline compact Sing slider bar.
        await tester.tap(singButton);
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('lyrics.sing-bar')), findsOneWidget);
        expect(
          find.byKey(const ValueKey('lyrics.sing-slider')),
          findsOneWidget,
        );
        expect(find.text('Off'), findsOneWidget);
        expect(find.text('Max'), findsOneWidget);

        // Quick toggle enables 85% and swaps icon to mic_off_rounded.
        await tester.tap(find.byKey(const ValueKey('lyrics.sing-toggle')));
        await tester.pumpAndSettle();

        expect(actions.recordedAmounts.last, closeTo(0.85, 0.001));
        expect(find.byIcon(Icons.mic_off_rounded), findsNWidgets(2));
        expect(find.text('85%'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'PlaybackToolsSheet renders Sing slider and exclusive bypass hint',
    (tester) async {
      tester.view.physicalSize = const Size(520, 820);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      late _FakePlayerActions actions;
      Future<void> openSheet({required SignalPathDto signalPath}) async {
        await tester.pumpWidget(
          ProviderScope(
            key: UniqueKey(),
            overrides: [
              playerActionsProvider.overrideWith((ref) {
                actions = _FakePlayerActions(
                  ref,
                  initialVocal: 0.0,
                  snapshot: signalPath,
                );
                return actions;
              }),
              playbackProvider.overrideWith(_FakePlayback.new),
              positionProvider.overrideWith(_ZeroPosition.new),
            ],
            child: LekisLocale(
              locale: const Locale('en'),
              child: MaterialApp(
                theme: lekisDarkTheme(),
                home: Scaffold(
                  body: Builder(
                    builder: (context) => FilledButton(
                      onPressed: () => showPlaybackToolsSheet(context),
                      child: const Text('Tools'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Tools'));
        await tester.pumpAndSettle();
      }

      // Shared mode: Sing controls present, no exclusive bypass hint.
      await openSheet(signalPath: _sharedSignalPath);
      expect(
        find.byKey(const ValueKey('playback-tools.sing-section')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('playback-tools.sing-slider')),
        findsOneWidget,
      );
      expect(find.text('Sing Mode'), findsOneWidget);
      expect(find.textContaining('Vocal Level'), findsOneWidget);
      expect(find.text('Off'), findsOneWidget);
      expect(find.text('Max'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('playback-tools.sing-exclusive-hint')),
        findsNothing,
      );

      // Toggle switch activates 85% vocal reduction.
      await tester.tap(
        find.byKey(const ValueKey('playback-tools.sing-switch')),
      );
      await tester.pumpAndSettle();
      expect(actions.recordedAmounts.last, closeTo(0.85, 0.001));
      expect(find.textContaining('85%'), findsOneWidget);

      // Exclusive bit-perfect mode: shows subtle bypass hint.
      await openSheet(signalPath: _exclusiveSignalPath);
      expect(
        find.byKey(const ValueKey('playback-tools.sing-exclusive-hint')),
        findsOneWidget,
      );
      expect(
        find.text('Bypassed in exclusive bit-perfect mode'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
