import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/bridge/core_events.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/desktop_lyrics/desktop_lyrics_controller.dart';
import 'package:lekis/src/features/downloads/downloads_providers.dart';
import 'package:lekis/src/features/enrich/enrich_providers.dart';
import 'package:lekis/src/features/now_playing/audio_spec_format.dart';
import 'package:lekis/src/features/now_playing/fullscreen_stage_page.dart';
import 'package:lekis/src/features/now_playing/lyrics_classic.dart';
import 'package:lekis/src/features/now_playing/lyrics_parser.dart';
import 'package:lekis/src/features/now_playing/now_playing_background.dart';
import 'package:lekis/src/features/now_playing/now_playing_page.dart';
import 'package:lekis/src/features/now_playing/now_playing_providers.dart';
import 'package:lekis/src/features/now_playing/now_playing_style.dart';
import 'package:lekis/src/features/now_playing/now_playing_tint.dart';
import 'package:lekis/src/features/now_playing/signal_path_credits_sheet.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/player/widgets/player_controls.dart';
import 'package:lekis/src/features/playlists/playlist_detail_page.dart';
import 'package:lekis/src/features/playlists/playlist_providers.dart';
import 'package:lekis/src/features/playlists/playlists_view.dart';
import 'package:lekis/src/features/plugins/plugins_providers.dart';
import 'package:lekis/src/features/search/search_page.dart';
import 'package:lekis/src/features/search/search_providers.dart';
import 'package:lekis/src/features/settings/equalizer_page.dart';
import 'package:lekis/src/features/settings/equalizer_providers.dart';
import 'package:lekis/src/features/settings/settings_page.dart';
import 'package:lekis/src/features/settings/settings_providers.dart';
import 'package:lekis/src/features/settings/usb_bit_perfect_providers.dart';
import 'package:lekis/src/features/sources/sources_providers.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/platform/ui_profile.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

class _FakePlayerActions extends PlayerActions {
  _FakePlayerActions(super.ref, {this.snapshot});

  SignalPathDto? snapshot;

  @override
  SignalPathDto? signalPath() => snapshot;

  @override
  double vocalReduction() => 0.0;
}

class _FakePlayback extends PlaybackController {
  _FakePlayback(this.initial);

  final PlaybackUiState initial;

  @override
  PlaybackUiState build() => initial;
}

class _FakePosition extends PositionController {
  @override
  int build() => 42000;
}

class _FixedStyle extends NowPlayingStyleNotifier {
  _FixedStyle(this.initial);

  final NowPlayingStyle initial;

  @override
  NowPlayingStyle build() => initial;
}

class _FakeSources extends SourcesNotifier {
  @override
  Future<List<SourceConfigDto>> build() async => const [
    SourceConfigDto(
      kind: SourceKindDto.local,
      name: 'Music',
      addresses: ['/music'],
      rootPath: '',
      options: {},
      enabled: true,
    ),
  ];
}

class _FakePending extends EnrichPendingCountNotifier {
  @override
  int? build() => 0;
}

class _FakeEqRepo extends EqualizerRepository {
  _FakeEqRepo(this.initial);

  final EqualizerState initial;

  @override
  Future<EqualizerState> load() async => initial;

  @override
  Future<void> save(EqualizerState state) async {}
}

class _FakePlugins extends PluginListNotifier {
  @override
  Future<List<PluginInfoDto>> build() async => const [];
}

SignalPathDto _dsdDopSignalPath({
  String codec = 'DSD',
  int? sourceRate = 2822400,
  int outputRate = 176400,
  bool isDop = true,
  bool isBitPerfect = true,
}) => SignalPathDto(
  sourceCodec: codec,
  sourceSampleRate: sourceRate,
  sourceBitsPerSample: 1,
  sourceChannels: 2,
  sourceBitrateKbps: 5644,
  isDop: isDop,
  isBitPerfect: isBitPerfect,
  resamplerActive: false,
  outputSampleRate: outputRate,
  outputBackend: isBitPerfect ? 'WASAPI Exclusive' : 'WASAPI',
  outputDevice: 'Topping E50 DAC',
  outputMode: isBitPerfect ? 'exclusive' : 'shared',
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

final _dsdTrack = TrackDto(
  id: 42,
  uid: 'track-dsd-42',
  title: 'Kind of Blue (DSD64 Master)',
  artists: const ['Miles Davis'],
  albumId: 9,
  albumTitle: 'Kind of Blue',
  durationMs: BigInt.from(322000),
  qualityBadge: 'DSD 1/2822.4',
  genres: const ['Jazz'],
  loved: true,
  playCount: 12,
  isLocal: true,
);

List<({String name, ThemeData theme})> _allThemes() => [
  (name: 'light', theme: lekisLightTheme()),
  (name: 'dark', theme: lekisDarkTheme()),
  (name: 'oled', theme: lekisDarkTheme(oled: true)),
];

void main() {
  group('audio_spec_format DSD/DoP & resampling rules', () {
    test(
      'derives DSD64/128/256/512/1024 from rate, codec, and DoP carrier',
      () {
        expect(deriveDsdTier(2822400, codec: 'DSD'), 'DSD64');
        expect(deriveDsdTier(3072000, codec: 'DSD'), 'DSD64');
        expect(deriveDsdTier(5644800, codec: 'DSD'), 'DSD128');
        expect(deriveDsdTier(11289600, codec: 'DSD'), 'DSD256');
        expect(deriveDsdTier(22579200, codec: 'DSD'), 'DSD512');
        expect(deriveDsdTier(45158400, codec: 'DSD'), 'DSD1024');
        expect(deriveDsdTier(null, codec: 'DSD128'), 'DSD128');
        expect(
          deriveDsdTier(null, codec: 'DSD', dopOutputRateHz: 176400),
          'DSD64',
        );
        expect(
          deriveDsdTier(null, codec: 'DSD', dopOutputRateHz: 352800),
          'DSD128',
        );
        expect(deriveDsdTier(null, codec: 'DSD'), 'DSD');
        expect(deriveDsdTier(96000, codec: 'FLAC'), isNull);
      },
    );

    test('formatDopBadgeLabel always shows DSD prominently alongside DoP', () {
      expect(formatDopBadgeLabel(_dsdDopSignalPath()), 'DSD64 · DoP');
      expect(
        formatDopBadgeLabel(
          _dsdDopSignalPath(sourceRate: 5644800, outputRate: 352800),
        ),
        'DSD128 · DoP',
      );
      expect(
        formatDopBadgeLabel(_dsdDopSignalPath(sourceRate: null, outputRate: 0)),
        'DSD · DoP',
      );
    });

    test(
      'isSignalPathResampled never flags bit-perfect DSD DoP as resampled',
      () {
        expect(isSignalPathResampled(_dsdDopSignalPath()), isFalse);
        expect(
          isSignalPathResampled(
            _dsdDopSignalPath(
              isDop: false,
              isBitPerfect: false,
              outputRate: 88200,
            ),
          ),
          isFalse,
        );
        const pcmResampled = SignalPathDto(
          sourceCodec: 'FLAC',
          sourceSampleRate: 44100,
          sourceBitsPerSample: 16,
          sourceChannels: 2,
          sourceBitrateKbps: 900,
          isDop: false,
          isBitPerfect: false,
          resamplerActive: true,
          outputSampleRate: 48000,
          outputBackend: 'WASAPI',
          outputDevice: null,
          outputMode: 'shared',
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
        expect(isSignalPathResampled(pcmResampled), isTrue);
      },
    );

    test('formatNowPlayingQualityBadge cleans raw DSD and raw DoP badges', () {
      expect(
        formatNowPlayingQualityBadge(
          rawQualityBadge: 'DSD 1/2822.4',
          signalPath: _dsdDopSignalPath(),
        ),
        'DSD64 · DoP',
      );
      expect(
        formatNowPlayingQualityBadge(
          rawQualityBadge: 'DSD 1/2822.4',
          signalPath: _dsdDopSignalPath(isDop: false, isBitPerfect: false),
        ),
        'DSD64 · PCM',
      );
      expect(
        formatNowPlayingQualityBadge(rawQualityBadge: 'DSD 1/2822.4'),
        'DSD64',
      );
      expect(
        formatNowPlayingQualityBadge(rawQualityBadge: 'DSD 1/5644.8'),
        'DSD128',
      );
      expect(formatNowPlayingQualityBadge(rawQualityBadge: 'DoP'), 'DSD · DoP');
      expect(
        formatNowPlayingQualityBadge(rawQualityBadge: 'FLAC 24/96'),
        'FLAC 24/96',
      );
    });

    test(
      'NowPlayingTint increases veil protection on high-contrast light covers',
      () {
        final scheme = lekisDarkTheme().colorScheme;
        final darkPalette = PaletteDto(
          primary: 0x161828,
          secondary: 0x24283D,
          onPrimary: 0xFFFFFF,
          gradient: Uint32List.fromList(const [0x121420, 0x1C2032, 0x10121C]),
        );
        final brightPalette = PaletteDto(
          primary: 0xF7F7FA,
          secondary: 0x262833,
          onPrimary: 0x111111,
          gradient: Uint32List.fromList(const [0xFFFFFF, 0xE8EAF0, 0x20222C]),
        );

        final darkTint = NowPlayingTint.resolve(darkPalette, scheme);
        final brightTint = NowPlayingTint.resolve(brightPalette, scheme);
        expect(
          brightTint.protectionOpacity,
          greaterThan(darkTint.protectionOpacity),
        );
        expect(
          contrastRatio(brightTint.primary, brightTint.scene),
          greaterThanOrEqualTo(4.5),
        );
      },
    );
  });

  group('Signal Path & Credits DAC properties across themes & 200% font scale', () {
    for (final entry in _allThemes()) {
      testWidgets(
        'renders DSD64 · DoP properties card and credits cleanly in ${entry.name} at 200% text scale',
        (tester) async {
          tester.view.physicalSize = const Size(390, 844);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);

          final sp = _dsdDopSignalPath();
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                playerActionsProvider.overrideWith(
                  (ref) => _FakePlayerActions(ref, snapshot: sp),
                ),
                playbackProvider.overrideWith(
                  () => _FakePlayback(
                    const PlaybackUiState(
                      state: PlaybackStateDto.playing,
                      trackId: 42,
                    ),
                  ),
                ),
                currentTrackProvider.overrideWith((ref) async => _dsdTrack),
              ],
              child: LekisLocale(
                locale: const Locale('en'),
                child: MaterialApp(
                  theme: entry.theme,
                  home: MediaQuery(
                    data: const MediaQueryData(
                      size: Size(390, 844),
                      textScaler: TextScaler.linear(2.0),
                      disableAnimations: true,
                    ),
                    child: Scaffold(
                      body: SignalPathCreditsSheet(
                        track: trackRowFromTrackDto(_dsdTrack),
                        credits: const TrackCreditsInfo(
                          title: 'Kind of Blue (DSD64 Master)',
                          artist: 'Miles Davis',
                          album: 'Kind of Blue',
                          year: 1959,
                          genres: ['Jazz'],
                          filePath: '/audiophile/KindOfBlue.dsf',
                          qualityBadge: 'DSD 1/2822.4',
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(
            find.byKey(const ValueKey('signal-path.properties-card')),
            findsOneWidget,
          );
          expect(find.text('DSD64 · DoP'), findsWidgets);
          expect(find.text('DoP'), findsNothing);
          expect(
            find.byKey(const ValueKey('signal-path.node.resampler')),
            findsNothing,
          );
          expect(find.textContaining('2.82 MHz'), findsWidgets);
          expect(find.textContaining('176.4 kHz (DoP)'), findsWidgets);
          expect(tester.takeException(), isNull);

          // Switch to Credits tab and verify audio stream card + stacked rows.
          await tester.tap(find.text('Credits'));
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('credits.audio-properties-card')),
            findsOneWidget,
          );
          expect(find.text('DSD64 · DoP'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }
  });

  group(
    'Now Playing, Background, Lyrics & Fullscreen Stage smoothness & layout',
    () {
      testWidgets(
        'NowPlayingPage shows DSD64 · DoP badge, isolates SeekBar in RepaintBoundary, and fits 200% text scale',
        (tester) async {
          tester.view.physicalSize = const Size(390, 844);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);

          final sp = _dsdDopSignalPath();
          final container = ProviderContainer(
            overrides: [
              coreEventSourceProvider.overrideWithValue(const Stream.empty()),
              playerActionsProvider.overrideWith(
                (ref) => _FakePlayerActions(ref, snapshot: sp),
              ),
              playbackProvider.overrideWith(
                () => _FakePlayback(
                  const PlaybackUiState(
                    state: PlaybackStateDto.playing,
                    trackId: 42,
                    durationMs: 322000,
                    queueLength: 2,
                    queueIndex: 0,
                  ),
                ),
              ),
              positionProvider.overrideWith(_FakePosition.new),
              currentTrackProvider.overrideWith((ref) async => _dsdTrack),
              currentArtworkProvider.overrideWith((ref) async => null),
              downloadStateProvider.overrideWith((ref, id) => null),
              downloadProgressProvider.overrideWith((ref, id) => null),
              nowPlayingStyleProvider.overrideWith(
                () => _FixedStyle(NowPlayingStyle.cover),
              ),
            ],
          );
          addTearDown(container.dispose);

          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: LekisLocale(
                locale: const Locale('en'),
                child: MaterialApp(
                  theme: lekisDarkTheme(oled: true),
                  home: const MediaQuery(
                    data: MediaQueryData(
                      size: Size(390, 844),
                      textScaler: TextScaler.linear(2.0),
                      disableAnimations: true,
                    ),
                    child: NowPlayingPage(),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(
            find.byKey(const ValueKey('now-playing.quality-badge')),
            findsOneWidget,
          );
          expect(find.text('DSD64 · DoP'), findsOneWidget);
          expect(find.text('DSD 1/2822.4'), findsNothing);
          expect(
            find.ancestor(
              of: find.byType(SeekBar),
              matching: find.byType(RepaintBoundary),
            ),
            findsWidgets,
          );
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'NowPlayingBackground pauses drift ticker when playback is paused',
        (tester) async {
          final container = ProviderContainer(
            overrides: [
              coreEventSourceProvider.overrideWithValue(const Stream.empty()),
              playbackProvider.overrideWith(
                () => _FakePlayback(
                  const PlaybackUiState(
                    state: PlaybackStateDto.paused,
                    trackId: 42,
                  ),
                ),
              ),
              currentArtworkProvider.overrideWith((ref) async => null),
              currentTrackProvider.overrideWith((ref) async => _dsdTrack),
            ],
          );
          addTearDown(container.dispose);

          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp(
                theme: lekisDarkTheme(),
                home: const Scaffold(
                  body: NowPlayingBackground(lowPower: false),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.binding.hasScheduledFrame, isFalse);
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'FullscreenStagePage avoids live BackdropFilter readbacks over animated background',
        (tester) async {
          UiProfile.debugOverride = UiProfile.desktop;
          addTearDown(() => UiProfile.debugOverride = null);
          tester.view.physicalSize = const Size(1280, 720);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);

          final container = ProviderContainer(
            overrides: [
              coreEventSourceProvider.overrideWithValue(const Stream.empty()),
              playbackProvider.overrideWith(
                () => _FakePlayback(
                  const PlaybackUiState(
                    state: PlaybackStateDto.paused,
                    trackId: 42,
                    durationMs: 322000,
                  ),
                ),
              ),
              positionProvider.overrideWith(_FakePosition.new),
              currentTrackProvider.overrideWith((ref) async => _dsdTrack),
              currentArtworkProvider.overrideWith((ref) async => null),
              lyricsProvider.overrideWith((ref, id) async => null),
            ],
          );
          addTearDown(container.dispose);

          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp(
                theme: lekisDarkTheme(),
                home: const MediaQuery(
                  data: MediaQueryData(
                    size: Size(1280, 720),
                    disableAnimations: true,
                  ),
                  child: FullscreenStagePage(),
                ),
              ),
            ),
          );
          await tester.pump();
          expect(find.byType(BackdropFilter), findsNothing);
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'ClassicLyrics settles cleanly in lowPower mode without overflow',
        (tester) async {
          final parsed = ParsedLyrics.parse(
            const LyricsDto(
              format: LyricsFormatDto.lrc,
              source: 'test',
              offsetMs: 0,
              confidence: 1.0,
              content: '[00:05.00]First lyric line\n[00:40.00]Active lyric line\n[00:50.00]Next lyric line\n',
            ),
          );
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                positionProvider.overrideWith(_FakePosition.new),
                playbackProvider.overrideWith(
                  () => _FakePlayback(
                    const PlaybackUiState(
                      state: PlaybackStateDto.paused,
                      trackId: 42,
                    ),
                  ),
                ),
              ],
              child: MaterialApp(
                theme: lekisDarkTheme(),
                home: Scaffold(
                  body: ClassicLyrics(
                    lyrics: parsed,
                    style: LekisText.lyricsActive.copyWith(color: Colors.white),
                    lowPower: true,
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text('Active lyric line'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    },
  );

  group(
    'Settings, Equalizer, Search & Playlists layout safety at 200% scale',
    () {
      for (final entry in _allThemes()) {
        testWidgets(
          'SettingsPage desktop fits ${entry.name} at 200% text scale',
          (tester) async {
            UiProfile.debugOverride = UiProfile.desktop;
            addTearDown(() => UiProfile.debugOverride = null);
            tester.view.physicalSize = const Size(1280, 820);
            tester.view.devicePixelRatio = 1;
            addTearDown(tester.view.reset);

            await tester.pumpWidget(
              ProviderScope(
                overrides: [
                  usbBitPerfectSupportedProvider.overrideWithValue(false),
                  desktopLyricsSupportedProvider.overrideWithValue(false),
                  sourcesProvider.overrideWith(_FakeSources.new),
                  enrichPendingCountProvider.overrideWith(_FakePending.new),
                  downloadsSummaryProvider.overrideWithValue((
                    readyCount: 0,
                    totalBytes: 0,
                    activeCount: 0,
                  )),
                  aboutInfoProvider.overrideWithValue(
                    const AboutInfo(coreVersion: '1.10.3', deviceId: 'dev-1'),
                  ),
                ],
                child: MaterialApp(
                  theme: entry.theme,
                  home: const MediaQuery(
                    data: MediaQueryData(
                      size: Size(1280, 820),
                      textScaler: TextScaler.linear(2.0),
                      disableAnimations: true,
                    ),
                    child: Material(child: SettingsPage()),
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
          },
        );
      }

      testWidgets(
        'EqualizerPage fits 390dp phone at 200% text scale without overflow',
        (tester) async {
          tester.view.physicalSize = const Size(390, 844);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);

          final repo = _FakeEqRepo(
            EqualizerState.fromDto(
              EqualizerDto(
                enabled: true,
                preampDb: -2.0,
                bandsDb: Float32List.fromList(const [
                  2.5,
                  1.5,
                  0.0,
                  -1.0,
                  0.0,
                  1.0,
                  2.0,
                  0.5,
                  0.0,
                  -0.5,
                ]),
                preset: null,
              ),
              const [],
            ),
          );
          await tester.pumpWidget(
            ProviderScope(
              overrides: [equalizerRepositoryProvider.overrideWithValue(repo)],
              child: MaterialApp(
                theme: lekisDarkTheme(oled: true),
                home: const MediaQuery(
                  data: MediaQueryData(
                    size: Size(390, 844),
                    textScaler: TextScaler.linear(2.0),
                    disableAnimations: true,
                  ),
                  child: EqualizerPage(),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'SearchPage results render cleanly with count pills at 200% scale',
        (tester) async {
          tester.view.physicalSize = const Size(390, 844);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);

          final trackRow = TrackRowDto(
            id: 42,
            title: 'Blue in Green',
            artistLine: 'Miles Davis',
            albumTitle: 'Kind of Blue',
            durationMs: BigInt.from(327000),
            qualityBadge: 'DSD64',
            loved: false,
            isLocal: true,
          );
          final searchResults = SearchResultsDto(
            tracks: [trackRow],
            albums: const [],
            artists: const [ArtistDto(id: 7, name: 'Miles Davis', aliases: [])],
          );

          final container = ProviderContainer(
            overrides: [
              coreEventSourceProvider.overrideWithValue(const Stream.empty()),
              pluginListProvider.overrideWith(_FakePlugins.new),
              searchResultsProvider.overrideWith((ref) async => searchResults),
              downloadStateProvider.overrideWith((ref, id) => null),
              downloadProgressProvider.overrideWith((ref, id) => null),
            ],
          );
          container.read(searchQueryProvider.notifier).set('Miles');
          addTearDown(container.dispose);

          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp(
                theme: lekisDarkTheme(),
                home: const MediaQuery(
                  data: MediaQueryData(
                    size: Size(390, 844),
                    textScaler: TextScaler.linear(2.0),
                    disableAnimations: true,
                  ),
                  child: SearchPage(),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('Blue in Green'), findsOneWidget);
          expect(find.text('Miles Davis'), findsWidgets);
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'PlaylistsView empty state and PlaylistDetailPage hero card render cleanly at 200% scale',
        (tester) async {
          tester.view.physicalSize = const Size(390, 844);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                playlistsProvider.overrideWith((ref) async => const []),
                playlistFoldersProvider.overrideWith((ref) async => const []),
                sourcesProvider.overrideWith(_FakeSources.new),
              ],
              child: MaterialApp(
                theme: lekisLightTheme(),
                home: const MediaQuery(
                  data: MediaQueryData(
                    size: Size(390, 844),
                    textScaler: TextScaler.linear(2.0),
                    disableAnimations: true,
                  ),
                  child: Scaffold(body: PlaylistsView()),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          const playlist = PlaylistDto(
            id: 5,
            uid: 'pl-5',
            name: 'Late Night Audiophile DSD',
            kind: PlaylistKindDto.static_,
            trackCount: 1,
            createdAt: 0,
            updatedAt: 0,
          );
          final entry = PlaylistEntryDto(
            positionKey: 'a',
            itemUid: 'item-1',
            trackUid: 'track-dsd-42',
            addedAt: 0,
            track: TrackRowDto(
              id: 42,
              title: 'So What',
              artistLine: 'Miles Davis',
              albumTitle: 'Kind of Blue',
              durationMs: BigInt.from(562000),
              qualityBadge: 'DSD64',
              loved: true,
              isLocal: true,
            ),
          );

          await tester.pumpWidget(
            ProviderScope(
              key: UniqueKey(),
              overrides: [
                coreEventSourceProvider.overrideWithValue(const Stream.empty()),
                playlistProvider(5).overrideWith((ref) async => playlist),
                playlistEntriesProvider(5).overrideWith((ref) async => [entry]),
                playlistsProvider.overrideWith((ref) async => const [playlist]),
                sourcesProvider.overrideWith(_FakeSources.new),
                downloadStateProvider.overrideWith((ref, id) => null),
                downloadProgressProvider.overrideWith((ref, id) => null),
              ],
              child: MaterialApp(
                theme: lekisDarkTheme(oled: true),
                home: const MediaQuery(
                  data: MediaQueryData(
                    size: Size(390, 844),
                    textScaler: TextScaler.linear(2.0),
                    disableAnimations: true,
                  ),
                  child: PlaylistDetailPage(playlistId: 5),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(
            find.byKey(const ValueKey('playlist.detail.hero-card')),
            findsOneWidget,
          );
          expect(find.text('Late Night Audiophile DSD'), findsOneWidget);
          expect(find.text('So What'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    },
  );
}
