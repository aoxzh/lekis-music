// Regression & craft tests for the v1.10.3 UI Shell, Player Chrome, Home,
// Detail Heroes & Shared Widgets polish swarm slice.

import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/bridge/core_events.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/desktop_lyrics/desktop_lyrics_controller.dart';
import 'package:lekis/src/features/downloads/downloads_providers.dart';
import 'package:lekis/src/features/home/home_page.dart';
import 'package:lekis/src/features/home/home_providers.dart';
import 'package:lekis/src/features/library/album_detail_page.dart';
import 'package:lekis/src/features/library/artist_detail_page.dart';
import 'package:lekis/src/features/library/library_providers.dart';
import 'package:lekis/src/features/library/widgets/press_feedback.dart';
import 'package:lekis/src/features/now_playing/signal_path_credits_sheet.dart';
import 'package:lekis/src/features/player/mini_player.dart';
import 'package:lekis/src/features/player/player_bar.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/player/widgets/audio_spec_badge.dart';
import 'package:lekis/src/features/player/widgets/player_controls.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/platform/ui_profile.dart';
import 'package:lekis/src/shell/destinations.dart';
import 'package:lekis/src/shell/sidebar.dart';
import 'package:lekis/src/shell/tab_bar.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:lekis/src/widgets/adaptive_panel.dart';
import 'package:material_ui/material_ui.dart';

class _FakePlayback extends PlaybackController {
  _FakePlayback([
    this._initial = const PlaybackUiState(
      state: PlaybackStateDto.playing,
      trackId: 42,
      durationMs: 240000,
      queueLength: 4,
      queueIndex: 1,
      volume: 0.75,
    ),
  ]);

  final PlaybackUiState _initial;

  @override
  PlaybackUiState build() => _initial;
}

class _FakePosition extends PositionController {
  @override
  int build() => 62000;
}

class _SignalPathPlayerActions extends PlayerActions {
  _SignalPathPlayerActions(super.ref, this._signalPath);

  final SignalPathDto? _signalPath;

  @override
  SignalPathDto? signalPath() => _signalPath;
}

SignalPathDto _makeSignalPath({
  String? sourceCodec = 'FLAC',
  int? sourceSampleRate = 96000,
  int? sourceBitsPerSample = 24,
  int? sourceChannels = 2,
  int? sourceBitrateKbps,
  bool isDop = false,
  bool isBitPerfect = false,
  bool resamplerActive = false,
  int? outputSampleRate = 96000,
  String outputBackend = 'WASAPI Exclusive',
  String? outputDevice = 'USB DAC',
  String outputMode = 'exclusive',
}) => SignalPathDto(
  sourceCodec: sourceCodec,
  sourceSampleRate: sourceSampleRate,
  sourceBitsPerSample: sourceBitsPerSample,
  sourceChannels: sourceChannels,
  sourceBitrateKbps: sourceBitrateKbps,
  isDop: isDop,
  isBitPerfect: isBitPerfect,
  resamplerActive: resamplerActive,
  outputSampleRate: outputSampleRate,
  outputBackend: outputBackend,
  outputDevice: outputDevice,
  outputMode: outputMode,
  geqActive: false,
  peqActive: false,
  peqBandCount: 0,
  crossfeedActive: false,
  vocalReduction: 0,
  balance: 0,
  tempoSpeed: 1,
  pitchSemitones: 0,
  skipSilence: false,
  limiterActive: false,
);

final _sampleTrack = TrackDto(
  id: 42,
  uid: 'uid-42',
  title: 'Moonlit Nocturne in C-Sharp Minor (Remastered High-Res Master)',
  artists: const ['Luna Ensemble', 'Velvet Strings'],
  albumId: 7,
  albumTitle: 'Lunar Reflections',
  durationMs: BigInt.from(240000),
  genres: const ['Classical', 'Ambient'],
  qualityBadge: 'FLAC 24/96',
  loved: true,
  playCount: 12,
  isLocal: true,
);

const _sampleAlbum = AlbumDto(
  id: 7,
  title: 'Lunar Reflections — Deluxe Edition',
  artistLine: 'Luna Ensemble',
  year: 2025,
  trackCount: 3,
);

const _sampleArtist = ArtistDto(
  id: 9,
  name: 'Luna Ensemble & Friends',
  aliases: [],
);

List<TrackRowDto> _sampleRows() => [
  for (var i = 0; i < 4; i++)
    TrackRowDto(
      id: 100 + i,
      title: 'Movement ${i + 1}: Starlight Overture',
      artistLine: 'Luna Ensemble',
      albumTitle: 'Lunar Reflections',
      durationMs: BigInt.from(195000 + i * 15000),
      qualityBadge: i == 0 ? 'DSD 1/2822.4' : 'FLAC 24/96',
      loved: i == 0,
      isLocal: true,
    ),
];

void main() {
  group('AudioSpecBadge formatting (Issue #23 DSD/DoP + PCM)', () {
    test('DSD64 over DoP always shows DSD64 · DoP and never bare DoP', () {
      final spec = formatAudioSpecBadge(
        signalPath: _makeSignalPath(
          sourceCodec: 'DSD',
          sourceSampleRate: 2822400,
          sourceBitsPerSample: 1,
          outputSampleRate: 176400,
          isDop: true,
          isBitPerfect: true,
        ),
      );
      expect(spec, isNotNull);
      expect(spec!.label, 'DSD64 · DoP');
      expect(spec.isDsd, isTrue);
      expect(spec.isDop, isTrue);
      expect(spec.isBitPerfect, isTrue);
      expect(spec.isResampled, isFalse);
      expect(spec.tier, AudioSpecTier.bitPerfect);
      expect(spec.detailSummary, contains('2.82 MHz'));
      expect(spec.detailSummary, contains('176.4 kHz'));
    });

    test('derives DSD128 / DSD256 / DSD512 from DoP carrier or native Hz', () {
      final dsd128Dop = formatAudioSpecBadge(
        signalPath: _makeSignalPath(
          sourceCodec: 'DSD',
          sourceSampleRate: null,
          sourceBitsPerSample: 1,
          outputSampleRate: 352800,
          isDop: true,
          isBitPerfect: false,
        ),
      );
      expect(dsd128Dop?.label, 'DSD128 · DoP');
      expect(dsd128Dop?.tier, AudioSpecTier.dsd);

      final dsd256Native = formatAudioSpecBadge(
        signalPath: _makeSignalPath(
          sourceCodec: 'DSD',
          sourceSampleRate: 11289600,
          sourceBitsPerSample: 1,
          outputSampleRate: 11289600,
          isDop: false,
          isBitPerfect: true,
        ),
      );
      expect(dsd256Native?.label, 'DSD256');
      expect(dsd256Native?.isDsd, isTrue);
      expect(dsd256Native?.isDop, isFalse);

      final dsd512Native = formatAudioSpecBadge(
        signalPath: _makeSignalPath(
          sourceCodec: 'DSF',
          sourceSampleRate: 22579200,
          sourceBitsPerSample: 1,
          outputSampleRate: 22579200,
          isDop: false,
          isBitPerfect: false,
        ),
      );
      expect(dsd512Native?.label, 'DSD512');

      final dsdSharedResampled = formatAudioSpecBadge(
        signalPath: _makeSignalPath(
          sourceCodec: 'DSD',
          sourceSampleRate: 2822400,
          sourceBitsPerSample: 1,
          outputSampleRate: 48000,
          isDop: false,
          isBitPerfect: false,
          resamplerActive: true,
          outputMode: 'shared',
        ),
      );
      expect(dsdSharedResampled?.label, 'DSD64');
      expect(dsdSharedResampled?.isDsd, isTrue);
      expect(dsdSharedResampled?.isResampled, isTrue);
      expect(dsdSharedResampled?.tier, AudioSpecTier.resampled);
    });

    test('raw DoP fallback badge is upgraded to DSD · DoP', () {
      final rawDop = formatAudioSpecBadge(fallbackQualityBadge: 'DoP');
      expect(rawDop, isNotNull);
      expect(rawDop!.label, 'DSD · DoP');
      expect(rawDop.isDsd, isTrue);
      expect(rawDop.isDop, isTrue);

      final legacyDsd = formatAudioSpecBadge(
        fallbackQualityBadge: 'DSD 1/2822.4',
      );
      expect(legacyDsd?.label, 'DSD64');
      expect(legacyDsd?.isDsd, isTrue);
    });

    test('formats Hi-Res PCM, resampled PCM, lossy and fallback badges', () {
      final hiRes = formatAudioSpecBadge(
        signalPath: _makeSignalPath(
          sourceCodec: 'FLAC',
          sourceSampleRate: 96000,
          sourceBitsPerSample: 24,
          outputSampleRate: 96000,
          isBitPerfect: false,
        ),
      );
      expect(hiRes?.label, 'FLAC · 24-bit / 96 kHz');
      expect(hiRes?.tier, AudioSpecTier.hiRes);

      final resampled = formatAudioSpecBadge(
        signalPath: _makeSignalPath(
          sourceCodec: 'FLAC',
          sourceSampleRate: 96000,
          sourceBitsPerSample: 24,
          outputSampleRate: 48000,
          resamplerActive: true,
          outputMode: 'shared',
        ),
      );
      expect(resampled?.label, 'FLAC · 24-bit / 96 kHz');
      expect(resampled?.tier, AudioSpecTier.resampled);
      expect(resampled?.isResampled, isTrue);
      expect(resampled?.detailSummary, contains('96 kHz → 48 kHz'));

      final lossy = formatAudioSpecBadge(
        signalPath: _makeSignalPath(
          sourceCodec: 'MP3',
          sourceSampleRate: 44100,
          sourceBitsPerSample: null,
          sourceBitrateKbps: 320,
          outputSampleRate: 44100,
          outputMode: 'shared',
        ),
      );
      expect(lossy?.label, 'MP3 · 320 kbps');
      expect(lossy?.tier, AudioSpecTier.standard);

      final fallbackPcm = formatAudioSpecBadge(
        fallbackQualityBadge: 'FLAC 24/192',
      );
      expect(fallbackPcm?.label, 'FLAC · 24-bit / 192 kHz');
      expect(fallbackPcm?.tier, AudioSpecTier.hiRes);
    });
  });

  group('Desktop PlayerBar audiophile spec pill & seekbar UX', () {
    testWidgets(
      'displays clickable DSD64 · DoP pill on wide desktop and opens Signal Path sheet',
      (tester) async {
        UiProfile.debugOverride = UiProfile.desktop;
        addTearDown(() => UiProfile.debugOverride = null);
        tester.view.physicalSize = const Size(1440, 860);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final dsdSignal = _makeSignalPath(
          sourceCodec: 'DSD',
          sourceSampleRate: 2822400,
          sourceBitsPerSample: 1,
          outputSampleRate: 176400,
          isDop: true,
          isBitPerfect: true,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              coreEventSourceProvider.overrideWithValue(const Stream.empty()),
              desktopLyricsSupportedProvider.overrideWithValue(false),
              playbackProvider.overrideWith(_FakePlayback.new),
              positionProvider.overrideWith(_FakePosition.new),
              playerActionsProvider.overrideWith(
                (ref) => _SignalPathPlayerActions(ref, dsdSignal),
              ),
              currentTrackProvider.overrideWith((ref) async => _sampleTrack),
              currentArtworkProvider.overrideWith((ref) async => null),
            ],
            child: LekisLocale(
              locale: const Locale('en'),
              child: MaterialApp(
                theme: lekisDarkTheme(),
                home: const Scaffold(
                  body: Align(
                    alignment: Alignment.bottomCenter,
                    child: PlayerBar(sidePanel: true),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final pill = find.byKey(PlayerBar.audioSpecKey);
        expect(pill, findsOneWidget);
        expect(find.text('DSD64 · DoP'), findsOneWidget);

        await tester.tap(pill);
        await tester.pumpAndSettle();
        expect(find.byType(SignalPathCreditsSheet), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'hides inline spec pill cleanly on narrow widths and 200% text scale without overflow',
      (tester) async {
        UiProfile.debugOverride = UiProfile.desktop;
        addTearDown(() => UiProfile.debugOverride = null);

        final flacSignal = _makeSignalPath(
          sourceCodec: 'FLAC',
          sourceSampleRate: 96000,
          sourceBitsPerSample: 24,
          outputSampleRate: 96000,
          isBitPerfect: true,
        );

        for (final (size, scale) in const [
          (Size(880, 640), 1.0),
          (Size(1280, 720), 2.0),
        ]) {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                coreEventSourceProvider.overrideWithValue(const Stream.empty()),
                desktopLyricsSupportedProvider.overrideWithValue(true),
                playbackProvider.overrideWith(_FakePlayback.new),
                positionProvider.overrideWith(_FakePosition.new),
                playerActionsProvider.overrideWith(
                  (ref) => _SignalPathPlayerActions(ref, flacSignal),
                ),
                currentTrackProvider.overrideWith((ref) async => _sampleTrack),
                currentArtworkProvider.overrideWith((ref) async => null),
              ],
              child: MediaQuery(
                data: MediaQueryData(
                  size: size,
                  textScaler: TextScaler.linear(scale),
                ),
                child: MaterialApp(
                  theme: lekisDarkTheme(oled: true),
                  home: const Scaffold(
                    body: Align(
                      alignment: Alignment.bottomCenter,
                      child: PlayerBar(),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 300));
          expect(find.byKey(PlayerBar.audioSpecKey), findsNothing);
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets(
      'desktop SeekBar shows hover timestamp preview on pointer hover',
      (tester) async {
        UiProfile.debugOverride = UiProfile.desktop;
        addTearDown(() => UiProfile.debugOverride = null);
        tester.view.physicalSize = const Size(1280, 720);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              coreEventSourceProvider.overrideWithValue(const Stream.empty()),
              playbackProvider.overrideWith(_FakePlayback.new),
              positionProvider.overrideWith(_FakePosition.new),
            ],
            child: MaterialApp(
              theme: lekisDarkTheme(),
              home: const Scaffold(
                body: Center(
                  child: SizedBox(
                    width: 480,
                    child: SeekBar(inlineTimes: true),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        expect(find.byKey(SeekBar.hoverPreviewKey), findsNothing);
        final sliderRect = tester.getRect(find.byType(Slider));
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);
        addTearDown(mouse.removePointer);

        await mouse.moveTo(sliderRect.center);
        await tester.pump();

        expect(find.byKey(SeekBar.hoverPreviewKey), findsOneWidget);
        // Center of a 4:00 (240s) track hovers near 2:00.
        expect(find.text('2:00'), findsOneWidget);

        await mouse.moveTo(const Offset(5, 5));
        await tester.pump();
        expect(find.byKey(SeekBar.hoverPreviewKey), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('Light, Dark & OLED shell chrome & RepaintBoundary isolation', () {
    for (final (name, theme) in [
      ('Light', lekisLightTheme()),
      ('Dark', lekisDarkTheme()),
      ('OLED Black', lekisDarkTheme(oled: true)),
    ]) {
      testWidgets(
        'Sidebar, TabBar and MiniPlayer render cleanly in $name theme',
        (tester) async {
          tester.view.physicalSize = const Size(1280, 800);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);

          var selected = LekisDestination.home;
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                coreEventSourceProvider.overrideWithValue(const Stream.empty()),
                playbackProvider.overrideWith(_FakePlayback.new),
                positionProvider.overrideWith(_FakePosition.new),
                currentTrackProvider.overrideWith((ref) async => _sampleTrack),
                currentArtworkProvider.overrideWith((ref) async => null),
              ],
              child: StatefulBuilder(
                builder: (context, setState) => MaterialApp(
                  theme: theme,
                  home: Scaffold(
                    body: Row(
                      children: [
                        LekisSidebar(
                          selected: selected,
                          onSelected: (d) => setState(() => selected = d),
                        ),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              const MiniPlayer(),
                              LekisTabBar(
                                selected: selected,
                                onSelected: (d) => setState(() => selected = d),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          // TabBar and MiniPlayer stay blur-free and isolated in RepaintBoundary.
          expect(find.byType(BackdropFilter), findsNothing);
          expect(
            find.ancestor(
              of: find.byKey(LekisTabBar.flatSurfaceKey),
              matching: find.byType(RepaintBoundary),
            ),
            findsWidgets,
          );
          expect(
            find.ancestor(
              of: find.byKey(MiniPlayerFace.cardKey),
              matching: find.byType(RepaintBoundary),
            ),
            findsWidgets,
          );

          // Tap Library tab and verify selection state updates cleanly.
          await tester.tap(
            find.byKey(LekisTabBar.tabKey(LekisDestination.library)),
          );
          await tester.pumpAndSettle();
          expect(selected, LekisDestination.library);
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets('vertical side tab bar exposes tooltips on icon-only tabs', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: lekisDarkTheme(),
          home: Scaffold(
            body: Center(
              child: LekisTabBar(
                selected: LekisDestination.home,
                onSelected: (_) {},
                axis: Axis.vertical,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byKey(LekisTabBar.tabKey(LekisDestination.home)),
          matching: find.byType(Tooltip),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'on-media LekisPanel skips BackdropFilter under reduced motion',
      (tester) async {
        UiProfile.debugOverride = UiProfile.mobile;
        addTearDown(() => UiProfile.debugOverride = null);

        final onMedia = lekisOnMediaTheme(
          scene: const Color(0xFF141222),
          foreground: Colors.white,
          accent: LekisPalette.darkAccent,
          onAccent: Colors.white,
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: onMedia,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: true),
              child: child!,
            ),
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showLekisPanel<void>(
                    context,
                    builder: (_) => const LekisPanel(
                      title: 'Glass Test',
                      body: Text('Body'),
                    ),
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        expect(find.text('Glass Test'), findsOneWidget);
        expect(find.byType(BackdropFilter), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('PressFeedback skips scale animation under reduced motion', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: lekisDarkTheme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: const Scaffold(
            body: Center(child: PressFeedback(child: Text('Row'))),
          ),
        ),
      );
      expect(find.byType(AnimatedScale), findsNothing);
      expect(find.text('Row'), findsOneWidget);
    });

    testWidgets(
      'LekisSidebar keyboard focus activates cleanly without errors',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: lekisDarkTheme(oled: true),
            home: Scaffold(
              body: LekisSidebar(
                selected: LekisDestination.home,
                onSelected: (_) {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('Home, Album Detail & Artist Detail at 200% font scale', () {
    testWidgets(
      'HomePage with ResumeHero & CompactTrackShelf has zero overflow at 320dp & 1280dp @ 200%',
      (tester) async {
        final rows = _sampleRows();
        for (final size in const [Size(320, 740), Size(1280, 820)]) {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                coreEventSourceProvider.overrideWithValue(const Stream.empty()),
                libraryIsEmptyProvider.overrideWith((_) async => false),
                playbackProvider.overrideWith(_FakePlayback.new),
                positionProvider.overrideWith(_FakePosition.new),
                currentTrackProvider.overrideWith((ref) async => _sampleTrack),
                currentArtworkProvider.overrideWith((ref) async => null),
                recentlyAddedAlbumsProvider.overrideWith(
                  (_) async => const [_sampleAlbum],
                ),
                recentlyAddedProvider.overrideWith((_) async => rows),
                recentlyPlayedProvider.overrideWith((_) async => rows),
                mostPlayedProvider.overrideWith((_) async => rows),
                lovedCountProvider.overrideWith((_) async => 5),
                homeQuickGenresProvider.overrideWith(
                  (_) async => const [
                    GenreCountDto(name: 'Classical', trackCount: 12),
                  ],
                ),
                downloadsSummaryProvider.overrideWithValue((
                  readyCount: 3,
                  totalBytes: 1024,
                  activeCount: 0,
                )),
              ],
              child: MediaQuery(
                data: MediaQueryData(
                  size: size,
                  textScaler: const TextScaler.linear(2.0),
                ),
                child: MaterialApp(
                  theme: lekisDarkTheme(oled: true),
                  home: const HomePage(),
                ),
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 300));
          expect(find.byType(CompactTrackShelf), findsOneWidget);
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets(
      'AlbumDetailView & ArtistDetailView render ambient headers cleanly at 200% scale',
      (tester) async {
        final rows = _sampleRows();
        for (final size in const [Size(360, 800), Size(1280, 800)]) {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);

          await tester.pumpWidget(
            ProviderScope(
              key: ValueKey('album-${size.width}'),
              overrides: [
                coreEventSourceProvider.overrideWithValue(const Stream.empty()),
                playbackProvider.overrideWith(_FakePlayback.new),
                albumProvider(7).overrideWith((_) async => _sampleAlbum),
                albumTracksProvider(7).overrideWith((_) async => rows),
                albumArtistsProvider(7)
                    .overrideWith((_) async => const [_sampleArtist]),
                albumArtworkProvider(7).overrideWith((_) async => null),
                artistAlbumsProvider(9)
                    .overrideWith((_) async => const [_sampleAlbum]),
                downloadStateProvider.overrideWith((ref, id) => null),
                downloadProgressProvider.overrideWith((ref, id) => null),
              ],
              child: MediaQuery(
                data: MediaQueryData(
                  size: size,
                  textScaler: const TextScaler.linear(2.0),
                ),
                child: MaterialApp(
                  theme: lekisLightTheme(),
                  home: const Scaffold(
                    body: AlbumDetailView(
                      albumId: 7,
                      initialAlbum: _sampleAlbum,
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 300));
          expect(find.text(_sampleAlbum.title), findsOneWidget);
          expect(tester.takeException(), isNull);

          await tester.pumpWidget(
            ProviderScope(
              key: ValueKey('artist-${size.width}'),
              overrides: [
                coreEventSourceProvider.overrideWithValue(const Stream.empty()),
                playbackProvider.overrideWith(_FakePlayback.new),
                artistProvider(9).overrideWith((_) async => _sampleArtist),
                artistAlbumsProvider(9)
                    .overrideWith((_) async => const [_sampleAlbum]),
                artistTracksProvider(9).overrideWith((_) async => rows),
                artistArtworkProvider(9).overrideWith((_) async => null),
                downloadStateProvider.overrideWith((ref, id) => null),
                downloadProgressProvider.overrideWith((ref, id) => null),
              ],
              child: MediaQuery(
                data: MediaQueryData(
                  size: size,
                  textScaler: const TextScaler.linear(2.0),
                ),
                child: MaterialApp(
                  theme: lekisDarkTheme(oled: true),
                  home: const Scaffold(body: ArtistDetailView(artistId: 9)),
                ),
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 300));
          expect(find.text(_sampleArtist.name), findsOneWidget);
          expect(tester.takeException(), isNull);
        }
      },
    );
  });
}
