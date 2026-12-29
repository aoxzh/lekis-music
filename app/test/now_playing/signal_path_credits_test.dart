// Widget tests for the Audio Signal Path & Song Credits inspector sheet.

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/now_playing/signal_path_credits_sheet.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

class _FakePlayerActions extends PlayerActions {
  _FakePlayerActions(super.ref, {this.snapshot});

  SignalPathDto? snapshot;
  double _vocal = 0.0;

  @override
  double vocalReduction() => _vocal;

  @override
  void setVocalReduction(double amount) {
    _vocal = amount.clamp(0.0, 1.0);
  }

  @override
  SignalPathDto? signalPath() => snapshot;
}

class _FakePlayback extends PlaybackController {
  _FakePlayback([this.initial = const PlaybackUiState()]);

  final PlaybackUiState initial;

  @override
  PlaybackUiState build() => initial;
}

SignalPathDto _bitPerfectSignalPath({bool isDop = false}) => SignalPathDto(
  sourceCodec: isDop ? 'DSD64' : 'FLAC',
  sourceSampleRate: isDop ? 2822400 : 96000,
  sourceBitsPerSample: isDop ? 1 : 24,
  sourceChannels: 2,
  sourceBitrateKbps: isDop ? 5644 : 2800,
  isDop: isDop,
  isBitPerfect: true,
  resamplerActive: false,
  outputSampleRate: isDop ? 176400 : 96000,
  outputBackend: 'WASAPI Exclusive',
  outputDevice: 'Topping E50 DAC',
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

SignalPathDto _sharedWithDspSignalPath() => const SignalPathDto(
  sourceCodec: 'FLAC',
  sourceSampleRate: 44100,
  sourceBitsPerSample: 16,
  sourceChannels: 2,
  sourceBitrateKbps: 920,
  isDop: false,
  isBitPerfect: false,
  resamplerActive: true,
  outputSampleRate: 48000,
  outputBackend: 'WASAPI',
  outputDevice: null,
  outputMode: 'shared',
  replaygainDb: -5.4,
  geqActive: true,
  peqActive: true,
  peqBandCount: 5,
  crossfeedActive: true,
  vocalReduction: 0.75,
  balance: -0.25,
  tempoSpeed: 1.25,
  pitchSemitones: -2.0,
  skipSilence: true,
  limiterActive: true,
);

Widget _wrapSheet({
  SignalPathDto? signalPath,
  TrackRowDto? track,
  TrackCreditsInfo? credits,
  TrackDto? currentTrack,
  int initialTab = 0,
  Size size = const Size(520, 680),
}) {
  return ProviderScope(
    key: UniqueKey(),
    overrides: [
      playerActionsProvider.overrideWith(
        (ref) => _FakePlayerActions(ref, snapshot: signalPath),
      ),
      playbackProvider.overrideWith(
        () => _FakePlayback(
          PlaybackUiState(
            state: signalPath != null
                ? PlaybackStateDto.playing
                : PlaybackStateDto.idle,
            trackId: track?.id ?? currentTrack?.id,
          ),
        ),
      ),
      currentTrackProvider.overrideWith((ref) async => currentTrack),
    ],
    child: LekisLocale(
      locale: const Locale('en'),
      child: MaterialApp(
        theme: lekisDarkTheme(),
        home: MediaQuery(
          data: MediaQueryData(size: size, disableAnimations: true),
          child: Scaffold(
            body: SignalPathCreditsSheet(
              track: track,
              credits: credits,
              initialTab: initialTab,
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets(
    'renders Bit-Perfect signal path with exclusive output and DSP bypassed',
    (tester) async {
      tester.view.physicalSize = const Size(520, 680);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(_wrapSheet(signalPath: _bitPerfectSignalPath()));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('signal-path.status-badge')),
        findsOneWidget,
      );
      expect(find.text('Bit-Perfect'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('signal-path.node.source')),
        findsOneWidget,
      );
      expect(
        find.textContaining('FLAC · 24-bit · 96 kHz · Stereo · 2800 kbps'),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('signal-path.node.decoder')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('signal-path.node.resampler')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('signal-path.node.dsp')),
        findsOneWidget,
      );
      expect(find.text('Bypassed'), findsWidgets);
      expect(
        find.byKey(const ValueKey('signal-path.node.output')),
        findsOneWidget,
      );
      expect(find.text('Exclusive'), findsOneWidget);
      expect(find.textContaining('WASAPI Exclusive'), findsWidgets);
      expect(find.textContaining('Topping E50 DAC'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'renders DSD64 · DoP badge without false resampler when DoP is active',
    (tester) async {
      tester.view.physicalSize = const Size(520, 820);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        _wrapSheet(signalPath: _bitPerfectSignalPath(isDop: true)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Bit-Perfect'), findsOneWidget);
      expect(find.text('DSD64 · DoP'), findsWidgets);
      expect(find.text('DoP'), findsNothing);
      expect(
        find.byKey(const ValueKey('signal-path.node.resampler')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('signal-path.properties-card')),
        findsOneWidget,
      );
      expect(find.textContaining('DSD over PCM'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('renders Shared mode with Resampler and all active DSP nodes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(520, 820);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_wrapSheet(signalPath: _sharedWithDspSignalPath()));
    await tester.pumpAndSettle();

    expect(find.text('Resampled'), findsWidgets);
    expect(
      find.byKey(const ValueKey('signal-path.node.resampler')),
      findsOneWidget,
    );
    expect(find.text('44.1 kHz → 48 kHz'), findsOneWidget);

    expect(find.byKey(const ValueKey('signal-path.dsp-chips')), findsOneWidget);
    expect(find.text('ReplayGain (-5.4 dB)'), findsOneWidget);
    expect(find.text('10-Band EQ'), findsOneWidget);
    expect(find.text('Parametric EQ (5 bands)'), findsOneWidget);
    expect(find.text('Crossfeed'), findsOneWidget);
    expect(find.text('Sing Mode (75%)'), findsOneWidget);
    expect(find.text('Balance (L 25%)'), findsOneWidget);
    expect(find.text('Speed & Pitch (1.25× / -2 st)'), findsOneWidget);
    expect(find.text('Skip Silence'), findsOneWidget);
    expect(find.text('True Peak Limiter'), findsOneWidget);

    expect(find.text('Shared'), findsOneWidget);
    expect(find.textContaining('System Default'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('renders idle state when no audio is playing', (tester) async {
    await tester.pumpWidget(_wrapSheet(signalPath: null));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('signal-path.idle')), findsOneWidget);
    expect(find.text('No audio playing'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Credits tab renders full metadata, omits blanks, and copies file path',
    (tester) async {
      String? copiedPath;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copiedPath = (call.arguments as Map)['text'] as String?;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );

      tester.view.physicalSize = const Size(520, 820);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      const fullCredits = TrackCreditsInfo(
        title: 'Clair de Lune',
        artist: 'Claude Debussy / Seong-Jin Cho',
        album: 'Suite bergamasque',
        albumArtist: 'Seong-Jin Cho',
        composer: 'Claude Debussy',
        work: 'Suite bergamasque, L. 75',
        movement: 'III. Clair de lune',
        year: 2017,
        genres: ['Classical', 'Piano'],
        playCount: 42,
        filePath: '/music/Debussy/03-Clair-de-Lune.flac',
      );

      await tester.pumpWidget(
        _wrapSheet(
          signalPath: _sharedWithDspSignalPath(),
          credits: fullCredits,
          initialTab: 1,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Clair de Lune'), findsOneWidget);
      expect(find.text('Claude Debussy / Seong-Jin Cho'), findsOneWidget);
      expect(find.text('Suite bergamasque'), findsOneWidget);
      expect(find.text('Seong-Jin Cho'), findsOneWidget);
      expect(find.text('Claude Debussy'), findsOneWidget);
      expect(find.text('Suite bergamasque, L. 75'), findsOneWidget);
      expect(find.text('III. Clair de lune'), findsOneWidget);
      expect(find.text('2017'), findsOneWidget);
      expect(find.text('Classical, Piano'), findsOneWidget);
      expect(find.text('42'), findsOneWidget);
      expect(find.text('-5.4 dB'), findsOneWidget);
      expect(find.text('/music/Debussy/03-Clair-de-Lune.flac'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('credits.copy-path')),
        120,
        scrollable: find
            .descendant(
              of: find.byKey(const ValueKey('credits.list')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.tap(find.byKey(const ValueKey('credits.copy-path')));
      await tester.pumpAndSettle();

      expect(copiedPath, '/music/Debussy/03-Clair-de-Lune.flac');
      expect(find.text('Path copied'), findsOneWidget);

      // Blank optional fields are cleanly omitted.
      const sparseCredits = TrackCreditsInfo(
        title: 'Minimal Track',
        artist: 'Soloist',
        composer: '   ',
        work: '',
        movement: null,
      );
      await tester.pumpWidget(
        _wrapSheet(signalPath: null, credits: sparseCredits, initialTab: 1),
      );
      await tester.pumpAndSettle();

      expect(find.text('Minimal Track'), findsOneWidget);
      expect(find.text('Composer'), findsNothing);
      expect(find.text('Work'), findsNothing);
      expect(find.text('Movement'), findsNothing);
      expect(
        find.byKey(const ValueKey('credits.file-path-card')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'showSignalPathCreditsSheet opens cleanly on desktop and switches tabs',
    (tester) async {
      tester.view.physicalSize = const Size(1024, 768);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final trackRow = TrackRowDto(
        id: 9,
        title: 'Midnight Signal',
        artistLine: 'Luna Echo',
        albumTitle: 'Night Flights',
        durationMs: BigInt.from(210000),
        qualityBadge: 'FLAC 24/96',
        loved: false,
        isLocal: true,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            playerActionsProvider.overrideWith(
              (ref) =>
                  _FakePlayerActions(ref, snapshot: _bitPerfectSignalPath()),
            ),
            playbackProvider.overrideWith(
              () => _FakePlayback(
                const PlaybackUiState(
                  state: PlaybackStateDto.playing,
                  trackId: 9,
                ),
              ),
            ),
            currentTrackProvider.overrideWith((ref) async => null),
            trackCreditsProvider(9).overrideWith(
              (ref) async => const TrackCreditsInfo(
                title: 'Midnight Signal',
                artist: 'Luna Echo',
                album: 'Night Flights',
                year: 2026,
              ),
            ),
          ],
          child: LekisLocale(
            locale: const Locale('en'),
            child: MaterialApp(
              theme: lekisDarkTheme(),
              home: Scaffold(
                body: Consumer(
                  builder: (context, ref, _) => FilledButton(
                    onPressed: () => showSignalPathCreditsSheet(
                      context,
                      ref,
                      track: trackRow,
                    ),
                    child: const Text('Inspect'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Inspect'));
      await tester.pumpAndSettle();

      expect(find.text('Signal Path & Credits'), findsOneWidget);
      expect(find.text('Bit-Perfect'), findsOneWidget);

      await tester.tap(find.text('Credits'));
      await tester.pumpAndSettle();

      expect(find.text('Midnight Signal'), findsOneWidget);
      expect(find.text('Night Flights'), findsOneWidget);
      expect(find.text('2026'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
