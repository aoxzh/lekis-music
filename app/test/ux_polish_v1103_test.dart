// Focused regression tests for v1.10.3 Flutter UX & Polish fixes (Areas A-G).

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show Int64List;
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/bridge/core_api.dart' as core;
import 'package:lekis/src/bridge/core_events.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/command_palette/command_palette.dart';
import 'package:lekis/src/features/connect/connect_gateway.dart';
import 'package:lekis/src/features/connect/spatial_group_sheet.dart';
import 'package:lekis/src/features/desktop_lyrics/desktop_lyrics_controller.dart';
import 'package:lekis/src/features/downloads/downloads_providers.dart';
import 'package:lekis/src/features/enrich/enrich_providers.dart';
import 'package:lekis/src/features/home/playback_history_page.dart';
import 'package:lekis/src/features/library/artist_detail_page.dart';
import 'package:lekis/src/features/library/composers_decades_page.dart';
import 'package:lekis/src/features/library/library_actions.dart';
import 'package:lekis/src/features/library/library_providers.dart';
import 'package:lekis/src/features/library/track_sources_sheet.dart';
import 'package:lekis/src/features/now_playing/artwork_editor_sheet.dart';
import 'package:lekis/src/features/now_playing/fullscreen_stage_page.dart';
import 'package:lekis/src/features/now_playing/lyrics_stage_settings.dart';
import 'package:lekis/src/features/now_playing/now_playing_style.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/player/sleep_timer.dart';
import 'package:lekis/src/features/player/widgets/player_controls.dart';
import 'package:lekis/src/features/podcasts/podcast_detail_page.dart';
import 'package:lekis/src/features/podcasts/podcast_providers.dart';
import 'package:lekis/src/features/settings/desktop_settings_view.dart';
import 'package:lekis/src/features/settings/enrich_providers_gateway.dart';
import 'package:lekis/src/features/settings/enrich_providers_page.dart';
import 'package:lekis/src/features/settings/settings_backup.dart';
import 'package:lekis/src/features/settings/settings_categories.dart';
import 'package:lekis/src/features/settings/settings_providers.dart';
import 'package:lekis/src/features/settings/shortcuts_editor_dialog.dart';
import 'package:lekis/src/features/settings/usb_bit_perfect_providers.dart';
import 'package:lekis/src/features/sources/sources_providers.dart';
import 'package:lekis/src/features/sync/sync_providers.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/platform/ui_profile.dart';
import 'package:lekis/src/rust/api/artwork_search.dart';
import 'package:lekis/src/rust/api/error.dart';
import 'package:lekis/src/rust/frb_generated.dart';
import 'package:lekis/src/shell/destinations.dart';
import 'package:lekis/src/shell/navigation_state.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

import 'connect/fake_connect_gateway.dart';

class _FakeUxSyncGateway implements SyncGateway {
  _FakeUxSyncGateway({required this.applied});
  final int applied;

  @override
  Future<String?> getSetting(String key) async => null;

  @override
  Future<void> setSetting(String key, String value) async {}

  @override
  Future<SyncReportDto> syncNow(int sourceId) async => SyncReportDto(
    pushed: BigInt.zero,
    pulled: BigInt.from(applied),
    applied: BigInt.from(applied),
    pushSkippedReadOnly: false,
    pendingOutbox: BigInt.zero,
    remoteDevices: 1,
  );

  @override
  Future<SyncReportDto> syncHttp(String baseUrl, String? token) => syncNow(0);
}

class _MutablePlayback extends PlaybackController {
  _MutablePlayback(this._initial);
  final PlaybackUiState _initial;

  @override
  PlaybackUiState build() => _initial;

  void emit(PlaybackUiState next) => state = next;
}

class _MutablePosition extends PositionController {
  _MutablePosition(this._initial);
  final int _initial;

  @override
  int build() => _initial;

  void emit(int ms) => state = ms;
}

class _SpyPlayerActions extends PlayerActions {
  _SpyPlayerActions(super.ref);
  final calls = <String>[];
  int pauseCount = 0;
  final restoredVolumes = <double>[];

  @override
  void playPause() => calls.add('playPause');

  @override
  void pause() {
    pauseCount++;
    calls.add('pause');
  }

  @override
  void fadeVolume(double volume) => calls.add('fade:$volume');

  @override
  void restoreVolume(double volume) {
    restoredVolumes.add(volume);
    calls.add('restore:$volume');
  }
}

class _StaticStyleNotifier extends NowPlayingStyleNotifier {
  @override
  NowPlayingStyle build() => NowPlayingStyle.cover;
}

class _StaticShortcutsNotifier extends DesktopShortcutsNotifier {
  _StaticShortcutsNotifier(this._config);
  final DesktopShortcutConfig _config;

  @override
  DesktopShortcutConfig build() => _config;
}

class _MockUxApi implements RustLibApi {
  final setLovedCompleters = <int, Completer<void>>{};
  final setRatingCompleters = <int, Completer<void>>{};
  int restoreArtworkCalls = 0;
  ArtworkChangeDto? lastRestoredChange;

  @override
  Future<void> crateApiCoreLibrarySetLoved({
    required int trackId,
    required bool loved,
  }) async {
    final c = setLovedCompleters[trackId];
    if (c != null) return c.future;
  }

  @override
  Future<void> crateApiCoreLibrarySetRating({
    required int trackId,
    required int rating,
  }) async {
    final c = setRatingCompleters[trackId];
    if (c != null) return c.future;
  }

  @override
  Future<ArtworkChangeDto> crateApiArtworkSearchSetArtworkFromUrl({
    required String url,
    required Int64List trackIds,
    int? albumId,
  }) async {
    return ArtworkChangeDto(
      artworkId: 99,
      trackIds: trackIds,
      previousTrackArtwork: [null],
      albumId: albumId,
      previousAlbumArtwork: null,
    );
  }

  @override
  Future<void> crateApiCoreEnrichRestoreArtwork({
    required ArtworkChangeDto change,
  }) async {
    restoreArtworkCalls++;
    lastRestoredChange = change;
  }

  @override
  Future<List<ArtworkSearchResultDto>>
  crateApiArtworkSearchSearchArtworkCandidates({
    required int trackId,
    required String title,
    required String artist,
    String? album,
  }) async => const [];

  @override
  Future<SearchResultsDto> crateApiCoreLibrarySearch({
    required String text,
    required int limit,
  }) async => const SearchResultsDto(tracks: [], albums: [], artists: []);

  @override
  Future<String?> crateApiCoreLibraryGetSetting({required String key}) async =>
      null;

  @override
  Future<void> crateApiCoreLibrarySetSetting({
    required String key,
    required String value,
  }) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakePodcastApi implements PodcastApi {
  _FakePodcastApi({
    this.failPage2 = false,
    this.detailError,
    this.episodesError,
  });

  bool failPage2;
  Object? detailError;
  Object? episodesError;
  int page2Calls = 0;
  int latestCalls = 0;
  int inProgressCalls = 0;

  static PodcastEpisodeDto ep(int id) => PodcastEpisodeDto(
    id: id,
    trackId: -(podcastEpisodeTrackOffset + id),
    podcastId: 1,
    podcastTitle: 'Tech Show',
    title: 'Episode $id',
    audioUrl: 'https://example.test/$id.mp3',
    durationMs: BigInt.from(1800000),
    publishedAt: DateTime(2026, 6, 1).millisecondsSinceEpoch,
    positionMs: BigInt.zero,
    played: false,
  );

  @override
  Future<PodcastDto> get(int id) async {
    if (detailError != null) throw detailError!;
    return PodcastDto(
      id: id,
      feedUrl: 'https://example.test/feed.xml',
      title: 'Tech Show',
      author: 'Host',
      categories: const ['Tech'],
      subscribed: true,
      episodeCount: 60,
      unplayedCount: 60,
      latestPublishedAt: DateTime(2026, 6, 1).millisecondsSinceEpoch,
    );
  }

  @override
  Future<List<PodcastEpisodeDto>> episodes(
    int id,
    int offset,
    int limit,
  ) async {
    if (episodesError != null) throw episodesError!;
    if (offset == 0) {
      return [for (var i = 1; i <= podcastEpisodePageSize; i++) ep(i)];
    }
    page2Calls++;
    if (failPage2) {
      throw const CoreError(kind: ErrorKind.network, detail: 'Feed timeout');
    }
    return [ep(podcastEpisodePageSize + 1)];
  }

  @override
  Future<List<PodcastEpisodeDto>> latest(int limit) async {
    latestCalls++;
    return [ep(1)];
  }

  @override
  Future<List<PodcastEpisodeDto>> inProgress(int limit) async {
    inProgressCalls++;
    return [ep(1)];
  }

  @override
  Future<List<DirectoryPodcastDto>> search(String term, String country) async =>
      const [];

  @override
  Future<List<DirectoryPodcastDto>> top(String country, int? genreId) async =>
      const [];

  @override
  Future<PodcastDto> openDirectory(DirectoryPodcastDto podcast) => get(1);

  @override
  Future<PodcastDto> openFeed(String address) => get(1);

  @override
  Future<PodcastDto> refresh(int id) => get(id);

  @override
  Future<PodcastRefreshReportDto> refreshAll() async =>
      const PodcastRefreshReportDto(refreshed: 0, failed: 0, newEpisodes: 0);

  @override
  Future<void> setSubscribed(int id, bool subscribed) async {}

  @override
  Future<List<PodcastDto>> subscriptions() async => const [];

  @override
  Future<void> setPlayed(int episodeId, bool played) async {}

  @override
  Future<void> markAllPlayed(int podcastId) async {}

  @override
  Future<void> play(List<PodcastEpisodeDto> episodes, int start) async {}

  @override
  Future<OpmlImportReportDto> importOpml(String text) async =>
      const OpmlImportReportDto(
        total: 0,
        added: 0,
        alreadySubscribed: 0,
        failed: 0,
      );

  @override
  Future<String> exportOpml() async => '';

  @override
  Future<String?> loadRegion() async => 'US';

  @override
  Future<void> saveRegion(String region) async {}
}

class _DelayedEnrichGateway extends EnrichProvidersGateway {
  _DelayedEnrichGateway(this.testCompleter);
  final Completer<core.EnrichProviderTestResultDto> testCompleter;

  @override
  Future<List<core.EnrichProviderInfoDto>> listProvidersStatus() async =>
      const [
        core.EnrichProviderInfoDto(
          id: 'lrclib',
          name: 'LRCLIB',
          kind: 'lyrics',
          enabled: true,
          priority: 0,
          requiresKey: false,
          optionalKey: false,
          hasKey: false,
          circuitOpen: false,
          isCustom: false,
          description: 'Synced lyrics',
        ),
      ];

  @override
  Future<List<core.CustomEnrichApiDto>> listCustomApis() async => const [];

  @override
  Future<core.EnrichProviderTestResultDto> testProvider({
    required String providerId,
    required String kind,
    required String title,
    required String artist,
    String? album,
  }) => testCompleter.future;

  @override
  Future<void> saveProviderPrefs({
    required String kind,
    required List<String> disabledIds,
    required List<String> orderIds,
  }) async {}

  @override
  Future<void> saveProviderKey({
    required String providerId,
    required String secret,
  }) async {}

  @override
  Future<core.CustomEnrichApiDto> upsertCustomApi({
    required core.CustomEnrichApiDto config,
    String? secret,
  }) => throw UnimplementedError();

  @override
  Future<void> deleteCustomApi({required String id}) async {}

  @override
  void resetCircuitBreakers() {}
}

class _FakeSourcesNotifier extends SourcesNotifier {
  @override
  Future<List<SourceConfigDto>> build() async => const [];
}

class _FakePendingNotifier extends EnrichPendingCountNotifier {
  @override
  int? build() => 0;
}

class _FailingThenRecoveringHistoryRepo extends PlaybackHistoryRepository {
  bool shouldFail = true;

  @override
  Future<List<TrackRowDto>> load({int limit = 500}) async {
    if (shouldFail) {
      throw const CoreError(kind: ErrorKind.io, detail: 'History disk busy');
    }
    return [
      TrackRowDto(
        id: 1,
        title: 'Recovered Track',
        artistLine: 'Artist',
        durationMs: BigInt.from(180000),
        loved: false,
        isLocal: true,
      ),
    ];
  }
}

class _FailingThenRecoveringUnifiedGateway implements UnifiedLibraryGateway {
  bool shouldFail = true;

  @override
  Future<List<TrackSourceInfoDto>> trackSources(int trackId) async {
    if (shouldFail) {
      throw const CoreError(kind: ErrorKind.network, detail: 'Sources offline');
    }
    return [
      TrackSourceInfoDto(
        sourceId: 1,
        sourceName: 'Local',
        sourceKind: SourceKindDto.local,
        path: '/music/a.flac',
        format: 'FLAC',
        sizeBytes: BigInt.from(30000000),
        qualityScore: 900,
        preferred: true,
        reachable: true,
      ),
    ];
  }

  @override
  Future<int> mergeTracks(int keepId, List<int> absorbIds) async => 0;

  @override
  Future<int> splitTrackSource({
    required int trackId,
    required int sourceId,
    int? fileId,
    String? externalId,
  }) async => 0;

  @override
  Future<bool> deleteDuplicateFile({
    required int sourceId,
    required String path,
    required bool deleteSourceFile,
  }) async => false;
}

void main() {
  group('Area A — Command Palette, Shortcuts & Mini/Fullscreen', () {
    testWidgets(
      'Custom sleep timer from Command Palette works without disposed WidgetRef crash',
      (tester) async {
        final mockApi = _MockUxApi();
        RustLib.initMock(api: mockApi);
        addTearDown(RustLib.dispose);

        tester.view.physicalSize = const Size(1024, 720);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        late ProviderContainer container;
        await tester.pumpWidget(
          ProviderScope(
            retry: (_, _) => null,
            overrides: [
              coreEventSourceProvider.overrideWithValue(const Stream.empty()),
              playbackProvider.overrideWith(
                () => _MutablePlayback(
                  const PlaybackUiState(
                    state: PlaybackStateDto.playing,
                    trackId: 1,
                  ),
                ),
              ),
              playerActionsProvider.overrideWith(_SpyPlayerActions.new),
              nowPlayingStyleProvider.overrideWith(_StaticStyleNotifier.new),
              desktopShortcutsProvider.overrideWith(
                () =>
                    _StaticShortcutsNotifier(DesktopShortcutConfig.defaults()),
              ),
            ],
            child: LekisLocale(
              locale: const Locale('en'),
              child: MaterialApp(
                theme: lekisDarkTheme(),
                home: Builder(
                  builder: (context) {
                    container = ProviderScope.containerOf(context);
                    return Scaffold(
                      body: FilledButton(
                        onPressed: () => showCommandPalette(context),
                        child: const Text('Open'),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey('command-palette.input')),
          'sleep',
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text(L10n.arb.cmdPaletteCustomSleepTimer));
        await tester.pumpAndSettle();

        // Confirm default custom sleep timer dialog.
        final confirmButton = find.byType(FilledButton).last;
        await tester.tap(confirmButton);
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        final timerState = container.read(sleepTimerProvider);
        expect(timerState.kind, SleepTimerKind.custom);
        expect(timerState.active, isTrue);
        container.read(sleepTimerProvider.notifier).cancel();
      },
    );

    testWidgets(
      'Command Palette guards IME Enter, supports numpadEnter, shows custom shortcuts, and fits at 200% font scale',
      (tester) async {
        final mockApi = _MockUxApi();
        RustLib.initMock(api: mockApi);
        addTearDown(RustLib.dispose);

        tester.view.physicalSize = const Size(800, 700);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final customShortcuts = DesktopShortcutConfig.defaults()
            .copyWithBinding(
              DesktopShortcutAction.playPause,
              ShortcutBinding(keyId: LogicalKeyboardKey.keyP.keyId, ctrl: true),
            );
        late _SpyPlayerActions actions;

        await tester.pumpWidget(
          ProviderScope(
            retry: (_, _) => null,
            overrides: [
              coreEventSourceProvider.overrideWithValue(const Stream.empty()),
              playbackProvider.overrideWith(
                () => _MutablePlayback(
                  const PlaybackUiState(
                    state: PlaybackStateDto.playing,
                    trackId: 1,
                  ),
                ),
              ),
              playerActionsProvider.overrideWith(
                (ref) => actions = _SpyPlayerActions(ref),
              ),
              nowPlayingStyleProvider.overrideWith(_StaticStyleNotifier.new),
              desktopShortcutsProvider.overrideWith(
                () => _StaticShortcutsNotifier(customShortcuts),
              ),
            ],
            child: LekisLocale(
              locale: const Locale('en'),
              child: MediaQuery(
                data: const MediaQueryData(
                  size: Size(800, 700),
                  textScaler: TextScaler.linear(2.0),
                ),
                child: MaterialApp(
                  theme: lekisDarkTheme(),
                  home: Builder(
                    builder: (context) => Scaffold(
                      body: FilledButton(
                        onPressed: () => showCommandPalette(context),
                        child: const Text('Open'),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        // Zero overflow at 200% font scale and custom shortcut label shown.
        expect(tester.takeException(), isNull);
        final expectedLabel = customShortcuts
            .bindingFor(DesktopShortcutAction.playPause)
            .displayLabel(isMac: false);
        expect(find.text(expectedLabel), findsOneWidget);

        // Active IME composing + Enter must NOT trigger command execution.
        tester.testTextInput.updateEditingValue(
          const TextEditingValue(
            text: 'bo',
            selection: TextSelection.collapsed(offset: 2),
            composing: TextRange(start: 0, end: 2),
          ),
        );
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('command-palette.input')),
          findsOneWidget,
        );
        expect(actions.calls, isEmpty);

        // Clear composing and press numpadEnter -> executes first action.
        tester.testTextInput.updateEditingValue(
          const TextEditingValue(
            text: '',
            selection: TextSelection.collapsed(offset: 0),
          ),
        );
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.numpadEnter);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('command-palette.input')),
          findsNothing,
        );
        expect(actions.calls, contains('playPause'));
      },
    );

    testWidgets(
      'PlayerShortcuts(enableGlobalOverlays: false) blocks Ctrl+K and F11 while keeping Space',
      (tester) async {
        UiProfile.debugOverride = UiProfile.desktop;
        addTearDown(() => UiProfile.debugOverride = null);

        late _SpyPlayerActions actions;
        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('scope-artist'),
            overrides: [
              coreEventSourceProvider.overrideWithValue(const Stream.empty()),
              playbackProvider.overrideWith(
                () => _MutablePlayback(
                  const PlaybackUiState(
                    state: PlaybackStateDto.playing,
                    trackId: 1,
                  ),
                ),
              ),
              playerActionsProvider.overrideWith(
                (ref) => actions = _SpyPlayerActions(ref),
              ),
              desktopShortcutsProvider.overrideWith(
                () =>
                    _StaticShortcutsNotifier(DesktopShortcutConfig.defaults()),
              ),
            ],
            child: MaterialApp(
              theme: lekisDarkTheme(),
              home: const PlayerShortcuts(
                autofocus: true,
                enableGlobalOverlays: false,
                child: Scaffold(body: Text('Mini')),
              ),
            ),
          ),
        );
        await tester.pump();

        // F11 should NOT push FullscreenStagePage.
        await tester.sendKeyEvent(LogicalKeyboardKey.f11);
        await tester.pumpAndSettle();
        expect(find.byType(FullscreenStagePage), findsNothing);

        // Ctrl+K should NOT open Command Palette.
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('command-palette.input')),
          findsNothing,
        );

        // Space still controls playback.
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pump();
        expect(actions.calls, ['playPause']);
      },
    );
  });

  group('Area B — Artwork Editor Undo SnackBar', () {
    testWidgets(
      'tapping Undo after Artwork Editor pops restores artwork without disposed WidgetRef crash',
      (tester) async {
        final mockApi = _MockUxApi();
        RustLib.initMock(api: mockApi);
        addTearDown(RustLib.dispose);

        tester.view.physicalSize = const Size(900, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final track = TrackDto(
          id: 42,
          uid: 't-42',
          title: 'Song',
          artists: const ['Artist'],
          albumTitle: 'Album',
          durationMs: BigInt.from(200000),
          genres: const [],
          artworkId: 7,
          loved: false,
          playCount: 0,
          isLocal: true,
        );

        await tester.pumpWidget(
          ProviderScope(
            retry: (_, _) => null,
            overrides: [
              coreEventSourceProvider.overrideWithValue(const Stream.empty()),
              currentArtworkProvider.overrideWith((ref) async => null),
              currentTrackProvider.overrideWith((ref) async => track),
            ],
            child: LekisLocale(
              locale: const Locale('en'),
              child: MaterialApp(
                theme: lekisDarkTheme(),
                home: Scaffold(
                  body: Consumer(
                    builder: (context, ref, _) => FilledButton(
                      onPressed: () => showArtworkEditor(context, ref, track),
                      child: const Text('Edit Art'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Edit Art'));
        await tester.pumpAndSettle();

        // Open URL input and apply an artwork URL -> pops sheet and shows Undo snackbar.
        await tester.tap(
          find.byKey(const ValueKey('artwork-editor.url-toggle')),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey('artwork-editor.url-input')),
          'https://example.test/cover.jpg',
        );
        await tester.pump();
        await tester.tap(find.text(L10n.arb.nowPlayingApply));
        await tester.pumpAndSettle();

        expect(find.byType(SnackBarAction), findsOneWidget);
        await tester.tap(find.byType(SnackBarAction));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(mockApi.restoreArtworkCalls, 1);
        expect(mockApi.lastRestoredChange?.artworkId, 99);
      },
    );
  });

  group('Area C — Sleep Timer & Optimistic Library Overrides', () {
    test(
      'endOfTrack pauses and restores volume on Repeat One EOF wrap-around',
      () async {
        late _MutablePlayback playback;
        late _MutablePosition position;
        final container = ProviderContainer(
          overrides: [
            playbackProvider.overrideWith(() {
              playback = _MutablePlayback(
                const PlaybackUiState(
                  state: PlaybackStateDto.playing,
                  trackId: 10,
                  durationMs: 180000,
                  queueIndex: 0,
                  queueLength: 1,
                  volume: 0.8,
                  repeat: RepeatModeDto.one,
                ),
              );
              return playback;
            }),
            positionProvider.overrideWith(() {
              position = _MutablePosition(178500);
              return position;
            }),
            playerActionsProvider.overrideWith(_SpyPlayerActions.new),
          ],
        );
        addTearDown(container.dispose);
        final actions =
            container.read(playerActionsProvider) as _SpyPlayerActions;

        container
            .read(sleepTimerProvider.notifier)
            .set(SleepTimerKind.endOfTrack);
        // Let the 500ms end-of-track watcher sample position near EOF and start fade.
        await Future<void>.delayed(const Duration(milliseconds: 650));
        expect(actions.pauseCount, 0);

        // Simulate seamless Repeat One loop back to 0:00.
        position.emit(150);
        await Future<void>.delayed(const Duration(milliseconds: 650));

        expect(actions.pauseCount, 1);
        expect(actions.restoredVolumes, isNotEmpty);
        expect(container.read(sleepTimerProvider).kind, SleepTimerKind.off);
      },
    );

    test('endOfTrack clears timer when playback ends and extend() preserves customDuration', () {
      late _MutablePlayback playback;
      final container = ProviderContainer(
        overrides: [
          playbackProvider.overrideWith(() {
            playback = _MutablePlayback(
              const PlaybackUiState(
                state: PlaybackStateDto.playing,
                trackId: 10,
                queueIndex: 0,
                queueLength: 1,
              ),
            );
            return playback;
          }),
          playerActionsProvider.overrideWith(_SpyPlayerActions.new),
        ],
      );
      addTearDown(container.dispose);
      final actions =
          container.read(playerActionsProvider) as _SpyPlayerActions;

      container
          .read(sleepTimerProvider.notifier)
          .set(SleepTimerKind.endOfTrack);
      playback.emit(
        const PlaybackUiState(
          state: PlaybackStateDto.ended,
          trackId: 10,
          queueIndex: 0,
          queueLength: 1,
        ),
      );
      expect(actions.pauseCount, 1);
      expect(container.read(sleepTimerProvider).active, isFalse);

      // Extend custom timer preserves customDuration.
      container
          .read(sleepTimerProvider.notifier)
          .setCustom(const Duration(minutes: 20));
      container
          .read(sleepTimerProvider.notifier)
          .extend(const Duration(minutes: 10));
      final extended = container.read(sleepTimerProvider);
      expect(extended.kind, SleepTimerKind.custom);
      expect(extended.customDuration, isNotNull);
      expect(extended.customDuration!.inMinutes, greaterThanOrEqualTo(29));
      container.read(sleepTimerProvider.notifier).cancel();
    });

    test('lovedOverridesProvider and ratingOverridesProvider survive userState events, prune on catalog/sync, and roll back ratings per track', () async {
      final mockApi = _MockUxApi();
      RustLib.initMock(api: mockApi);
      addTearDown(RustLib.dispose);

      final events = StreamController<CoreEventDto>.broadcast();
      addTearDown(events.close);

      final fakeSync = _FakeUxSyncGateway(applied: 1);
      final container = ProviderContainer(
        overrides: [
          coreEventSourceProvider.overrideWithValue(events.stream),
          syncGatewayProvider.overrideWithValue(fakeSync),
        ],
      );
      addTearDown(container.dispose);
      container.listen(lovedOverridesProvider, (_, _) {});
      container.listen(ratingOverridesProvider, (_, _) {});
      await container.read(syncControllerProvider.future);

      // Settle track 1 loved, keep track 2 loved in-flight.
      final track2Flight = Completer<void>();
      mockApi.setLovedCompleters[2] = track2Flight;

      expect(
        await container.read(libraryActionsProvider).setLoved(1, true),
        isTrue,
      );
      final inFlightLoved = container
          .read(libraryActionsProvider)
          .setLoved(2, true);

      expect(container.read(lovedOverridesProvider), {1: true, 2: true});

      // Production core.setLoved emits LibraryChanged(userState): overrides MUST
      // remain intact so Player Bar / All Songs / Queue do not snap back to stale state!
      events.add(
        const CoreEventDto_LibraryChanged(scope: LibraryScopeDto.userState),
      );
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(container.read(lovedOverridesProvider), {1: true, 2: true});

      // Catalog reload prunes settled track 1 while keeping in-flight track 2 intact.
      events.add(
        const CoreEventDto_LibraryChanged(scope: LibraryScopeDto.catalog),
      );
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(container.read(lovedOverridesProvider), {2: true});

      track2Flight.complete();
      await inFlightLoved;
      // External sync with report.applied > 0 prunes settled overrides.
      await container.read(syncControllerProvider.notifier).syncSource(1);
      expect(container.read(lovedOverridesProvider), isEmpty);

      // Concurrent ratings: track 10 fails while track 11 succeeds -> track 11 must survive!
      final failTrack10 = Completer<void>();
      final okTrack11 = Completer<void>();
      mockApi.setRatingCompleters[10] = failTrack10;
      mockApi.setRatingCompleters[11] = okTrack11;

      final f10 = container.read(libraryActionsProvider).setRating(10, 4);
      final f11 = container.read(libraryActionsProvider).setRating(11, 5);
      expect(container.read(ratingOverridesProvider), {10: 4, 11: 5});

      okTrack11.complete();
      expect(await f11, isTrue);

      failTrack10.completeError(
        const CoreError(kind: ErrorKind.io, detail: 'write failed'),
      );
      expect(await f10, isFalse);

      // Per-track rollback removed only track 10, preserving track 11!
      expect(container.read(ratingOverridesProvider), {11: 5});

      // userState from setRating keeps track 11's optimistic rating intact.
      events.add(
        const CoreEventDto_LibraryChanged(scope: LibraryScopeDto.userState),
      );
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(container.read(ratingOverridesProvider), {11: 5});

      // Catalog reload prunes settled track 11.
      events.add(
        const CoreEventDto_LibraryChanged(scope: LibraryScopeDto.catalog),
      );
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(container.read(ratingOverridesProvider), isEmpty);
    });
  });

  group('Area D — 200% Font-Scale Layouts', () {
    testWidgets(
      'Decades grid, Artist Detail header, and Spatial Group presets do not overflow at 200% font scale on 360dp phone',
      (tester) async {
        tester.view.physicalSize = const Size(360, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        // 1. Decades grid at 200% scale.
        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('scope-decades'),
            overrides: [
              coreEventSourceProvider.overrideWithValue(const Stream.empty()),
              decadesProvider.overrideWith(
                (ref) async => const [
                  DecadeCountDto(decade: 1990, trackCount: 120),
                  DecadeCountDto(decade: 2000, trackCount: 345),
                  DecadeCountDto(decade: 2010, trackCount: 89),
                  DecadeCountDto(decade: 2020, trackCount: 412),
                ],
              ),
              composersProvider.overrideWith((ref) async => const []),
            ],
            child: MediaQuery(
              data: const MediaQueryData(
                size: Size(360, 640),
                textScaler: TextScaler.linear(2.0),
              ),
              child: LekisLocale(
                locale: const Locale('en'),
                child: MaterialApp(
                  theme: lekisDarkTheme(),
                  home: const ComposersDecadesPage(initialTab: 1),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('1990s'), findsOneWidget);

        // 2. ArtistDetailView with >50 songs at 200% scale.
        final manyTracks = [
          for (var i = 1; i <= 60; i++)
            TrackRowDto(
              id: i,
              title: 'Track $i',
              artistLine: 'Prolific Artist',
              durationMs: BigInt.from(200000),
              loved: false,
              isLocal: true,
            ),
        ];
        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('scope-artist'),
            overrides: [
              coreEventSourceProvider.overrideWithValue(const Stream.empty()),
              playbackProvider.overrideWith(
                () => _MutablePlayback(const PlaybackUiState()),
              ),
              downloadStateProvider.overrideWith((ref, id) => null),
              downloadProgressProvider.overrideWith((ref, id) => null),
              artistProvider(7).overrideWith(
                (ref) async => const ArtistDto(
                  id: 7,
                  name: 'Prolific Artist',
                  aliases: [],
                ),
              ),
              artistAlbumsProvider(7).overrideWith((ref) async => const []),
              artistTracksProvider(7).overrideWith((ref) async => manyTracks),
            ],
            child: MediaQuery(
              data: const MediaQueryData(
                size: Size(360, 640),
                textScaler: TextScaler.linear(2.0),
              ),
              child: LekisLocale(
                locale: const Locale('en'),
                child: MaterialApp(
                  theme: lekisDarkTheme(),
                  home: const ArtistDetailPage(artistId: 7),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          find.byKey(const ValueKey('artist-songs-toggle')),
          findsOneWidget,
        );

        // 3. Spatial Group presets strip at 160% scale (no fixed 40dp clip/overflow).
        final gateway = FakeConnectGateway(
          devices: [
            fakeDevice(id: 'pc', name: 'Desktop'),
            fakeDevice(id: 'pad', name: 'Tablet', platform: 'android'),
          ],
        );
        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('scope-spatial'),
            overrides: [
              coreEventSourceProvider.overrideWithValue(const Stream.empty()),
              connectGatewayProvider.overrideWithValue(gateway),
              playbackProvider.overrideWith(
                () => _MutablePlayback(
                  const PlaybackUiState(
                    state: PlaybackStateDto.playing,
                    trackId: 1,
                    durationMs: 180000,
                    queueLength: 2,
                    queueIndex: 0,
                  ),
                ),
              ),
            ],
            child: MediaQuery(
              data: const MediaQueryData(
                size: Size(360, 640),
                textScaler: TextScaler.linear(1.35),
              ),
              child: MaterialApp(
                theme: lekisDarkTheme(),
                home: Scaffold(
                  body: Consumer(
                    builder: (context, ref, _) => FilledButton(
                      onPressed: () => showSpatialGroupSheet(context, ref),
                      child: const Text('Open Spatial'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Open Spatial'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final presetFinder = find.byKey(
          const ValueKey('spatial.preset.surround30'),
        );
        expect(presetFinder, findsOneWidget);
        expect(
          find.ancestor(
            of: presetFinder,
            matching: find.byType(SingleChildScrollView),
          ),
          findsWidgets,
        );
      },
    );
  });

  group('Area E — Podcasts Pagination, Freshness & Retry', () {
    test('PodcastEpisodesNotifier.loadMore handles errors without unhandled rethrow or retry storm', () async {
      final api = _FakePodcastApi(failPage2: true);
      final container = ProviderContainer(
        overrides: [
          coreEventSourceProvider.overrideWithValue(const Stream.empty()),
          podcastApiProvider.overrideWithValue(api),
        ],
      );
      addTearDown(container.dispose);

      final first = await container.read(podcastEpisodesProvider(1).future);
      expect(first.episodes.length, podcastEpisodePageSize);
      expect(first.hasMore, isTrue);

      // Failing loadMore stores loadMoreError without throwing.
      await container.read(podcastEpisodesProvider(1).notifier).loadMore();
      final afterError = container.read(podcastEpisodesProvider(1)).value!;
      expect(afterError.loadMoreError, isNotNull);
      expect(api.page2Calls, 1);

      // Subsequent non-retry scroll call is suppressed (no infinite retry storm).
      await container.read(podcastEpisodesProvider(1).notifier).loadMore();
      expect(api.page2Calls, 1);

      // Explicit retry recovers and appends page 2.
      api.failPage2 = false;
      await container
          .read(podcastEpisodesProvider(1).notifier)
          .loadMore(retry: true);
      final afterRetry = container.read(podcastEpisodesProvider(1)).value!;
      expect(afterRetry.loadMoreError, isNull);
      expect(afterRetry.episodes.length, podcastEpisodePageSize + 1);
      expect(afterRetry.hasMore, isFalse);
    });

    test('podcastInProgressProvider and podcastLatestProvider invalidate when podcast pauses or switches', () async {
      final api = _FakePodcastApi();
      late _MutablePlayback playback;
      final epTrackId = -(podcastEpisodeTrackOffset + 1);

      final container = ProviderContainer(
        overrides: [
          coreEventSourceProvider.overrideWithValue(const Stream.empty()),
          podcastApiProvider.overrideWithValue(api),
          playbackProvider.overrideWith(() {
            playback = _MutablePlayback(
              PlaybackUiState(
                state: PlaybackStateDto.playing,
                trackId: epTrackId,
              ),
            );
            return playback;
          }),
        ],
      );
      addTearDown(container.dispose);

      await container.read(podcastInProgressProvider.future);
      await container.read(podcastLatestProvider.future);
      expect(api.inProgressCalls, 1);
      expect(api.latestCalls, 1);

      // Pausing the podcast episode invalidates both providers.
      playback.emit(
        PlaybackUiState(state: PlaybackStateDto.paused, trackId: epTrackId),
      );
      await container.read(podcastInProgressProvider.future);
      await container.read(podcastLatestProvider.future);
      expect(api.inProgressCalls, 2);
      expect(api.latestCalls, 2);
    });

    testWidgets(
      'PodcastDetailPage exposes Retry buttons on detail and episodes load errors',
      (tester) async {
        final api = _FakePodcastApi(
          detailError: const CoreError(
            kind: ErrorKind.network,
            detail: 'Offline',
          ),
          episodesError: const CoreError(
            kind: ErrorKind.network,
            detail: 'Offline',
          ),
        );
        await tester.pumpWidget(
          ProviderScope(
            retry: (_, _) => null,
            overrides: [
              coreEventSourceProvider.overrideWithValue(const Stream.empty()),
              podcastApiProvider.overrideWithValue(api),
              podcastNowPlayingTrackIdProvider.overrideWithValue(null),
            ],
            child: MaterialApp(
              theme: lekisDarkTheme(),
              home: const PodcastDetailPage(podcastId: 1),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('podcast.detail.retry')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('podcast.episodes.retry')),
          findsOneWidget,
        );
      },
    );
  });

  group(
    'Area F — Enrich Dialog Dispose, Settings Backup & Narrow Settings Back',
    () {
      testWidgets(
        'Closing Enrich Test Provider dialog mid-request does not throw setState after dispose',
        (tester) async {
          final completer = Completer<core.EnrichProviderTestResultDto>();
          final gateway = _DelayedEnrichGateway(completer);

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                coreEventSourceProvider.overrideWithValue(const Stream.empty()),
                enrichProvidersGatewayProvider.overrideWithValue(gateway),
              ],
              child: LekisLocale(
                locale: const Locale('en'),
                child: MaterialApp(
                  theme: lekisDarkTheme(),
                  home: const EnrichProvidersPage(),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          // Switch to lyrics tab and tap test button on LRCLIB.
          await tester.tap(find.text(L10n.arb.settingsLyricsSources));
          await tester.pumpAndSettle();
          await tester.tap(find.byIcon(Icons.bolt_rounded).first);
          await tester.pumpAndSettle();

          // Start test inside dialog, then close dialog while request is in-flight.
          await tester.tap(find.text(L10n.arb.settingsRunTest));
          await tester.pump();
          await tester.tap(find.text(L10n.arb.connectClose));
          await tester.pumpAndSettle();

          // Complete the HTTP test after dialog is gone.
          completer.complete(
            core.EnrichProviderTestResultDto(
              providerId: 'lrclib',
              kind: 'lyrics',
              ok: true,
              elapsedMs: BigInt.from(42),
              matchCount: 1,
            ),
          );
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
        },
      );

      test('settingsBackupKeys includes desktopShortcuts', () {
        expect(settingsBackupKeys, contains(SettingKeys.desktopShortcuts));
      });

      testWidgets(
        'Narrow DesktopSettingsView registers detail state with tabSubBackProvider',
        (tester) async {
          UiProfile.debugOverride = UiProfile.desktop;
          addTearDown(() => UiProfile.debugOverride = null);
          tester.view.physicalSize = const Size(520, 720);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);

          final container = ProviderContainer(
            overrides: [
              coreEventSourceProvider.overrideWithValue(const Stream.empty()),
              usbBitPerfectSupportedProvider.overrideWithValue(false),
              desktopLyricsSupportedProvider.overrideWithValue(false),
              lyricsStyleProvider.overrideWithValue(LyricsStyle.classic),
              sourcesProvider.overrideWith(_FakeSourcesNotifier.new),
              enrichPendingCountProvider.overrideWith(_FakePendingNotifier.new),
              downloadsSummaryProvider.overrideWithValue((
                readyCount: 0,
                totalBytes: 0,
                activeCount: 0,
              )),
              aboutInfoProvider.overrideWithValue(
                const AboutInfo(coreVersion: '1.10.3', deviceId: 'dev-1'),
              ),
            ],
          );
          addTearDown(container.dispose);

          var selected = SettingsCategory.playback;
          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp(
                theme: lekisDarkTheme(),
                home: StatefulBuilder(
                  builder: (context, setLocal) => DesktopSettingsView(
                    selected: selected,
                    onSelected: (c) => setLocal(() => selected = c),
                    onSearchSelected: (item) =>
                        setLocal(() => selected = item.category),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          final subBack = container.read(tabSubBackProvider);
          expect(subBack.canPop(LekisDestination.settings), isFalse);

          await tester.tap(
            find.byKey(const ValueKey('settings-category-playback')),
          );
          await tester.pumpAndSettle();
          expect(subBack.canPop(LekisDestination.settings), isTrue);

          // System back returns to category list.
          expect(subBack.pop(LekisDestination.settings), isTrue);
          await tester.pumpAndSettle();
          expect(subBack.canPop(LekisDestination.settings), isFalse);
          expect(
            find.byKey(const ValueKey('settings-category-playback')),
            findsOneWidget,
          );
        },
      );
    },
  );

  group('Area G — Error Formatting & Retry Recovery', () {
    testWidgets(
      'PlaybackHistoryPage formats CoreError cleanly and recovers on Retry',
      (tester) async {
        final repo = _FailingThenRecoveringHistoryRepo();
        await tester.pumpWidget(
          ProviderScope(
            retry: (_, _) => null,
            overrides: [
              coreEventSourceProvider.overrideWithValue(const Stream.empty()),
              playbackHistoryRepositoryProvider.overrideWithValue(repo),
            ],
            child: LekisLocale(
              locale: const Locale('en'),
              child: MaterialApp(
                theme: lekisLightTheme(),
                home: const PlaybackHistoryPage(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('History disk busy'), findsOneWidget);
        expect(find.textContaining("Instance of 'CoreError'"), findsNothing);
        expect(find.byKey(const ValueKey('history.retry')), findsOneWidget);

        repo.shouldFail = false;
        await tester.tap(find.byKey(const ValueKey('history.retry')));
        await tester.pumpAndSettle();

        expect(find.text('Recovered Track'), findsOneWidget);
      },
    );

    testWidgets(
      'TrackSourcesView offers Retry on load error and recovers cleanly',
      (tester) async {
        final gateway = _FailingThenRecoveringUnifiedGateway();
        await tester.pumpWidget(
          ProviderScope(
            retry: (_, _) => null,
            overrides: [
              coreEventSourceProvider.overrideWithValue(const Stream.empty()),
              unifiedLibraryGatewayProvider.overrideWithValue(gateway),
            ],
            child: LekisLocale(
              locale: const Locale('en'),
              child: MaterialApp(
                theme: lekisDarkTheme(),
                home: const Scaffold(
                  body: TrackSourcesView(trackId: 1, trackTitle: 'Song'),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('track-sources.retry')),
          findsOneWidget,
        );

        gateway.shouldFail = false;
        await tester.tap(find.byKey(const ValueKey('track-sources.retry')));
        await tester.pumpAndSettle();

        expect(find.text('Local'), findsOneWidget);
      },
    );
  });
}
