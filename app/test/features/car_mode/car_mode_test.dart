// Feature tests for Android Car Head-Unit Mode (CarModePage):
// widescreen & narrow layouts, tab switching, track/playlist selection, and
// steering-wheel media keys (no native FFI library required).

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/bridge/core_events.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/car_mode/car_mode_page.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/rust/frb_generated.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

TrackRowDto _track(int id, String title, String artist, {bool loved = false}) =>
    TrackRowDto(
      id: id,
      title: title,
      artistLine: artist,
      albumTitle: 'Highway Mix',
      durationMs: BigInt.from(205000),
      loved: loved,
      isLocal: true,
    );

class _FakeCarApi implements RustLibApi {
  _FakeCarApi({
    this.recent = const [],
    this.loved = const [],
    this.queue = const [],
    this.playlists = const [],
  });

  final List<TrackRowDto> recent;
  final List<TrackRowDto> loved;
  final List<TrackRowDto> queue;
  final List<PlaylistDto> playlists;
  final playedContexts = <PlayContextDto>[];

  @override
  Future<List<TrackRowDto>> crateApiCoreLibraryRecentlyPlayed({
    required int limit,
  }) async => recent;

  @override
  Future<List<TrackRowDto>> crateApiCoreLibraryLovedTracks({
    required int offset,
    required int limit,
  }) async => loved;

  @override
  Future<List<TrackRowDto>> crateApiCorePlaybackQueueItems({
    required int offset,
    required int limit,
  }) async {
    if (offset >= queue.length) return const [];
    final end = (offset + limit).clamp(0, queue.length);
    return queue.sublist(offset, end);
  }

  @override
  Future<List<PlaylistDto>> crateApiCorePlaylistsListPlaylists() async =>
      playlists;

  @override
  Future<int> crateApiCorePlaybackPlayContext({
    required PlayContextDto context,
    required int startIndex,
  }) async {
    playedContexts.add(context);
    return 1;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FixedPlayback extends PlaybackController {
  _FixedPlayback({this.queueLength = 2, this.queueIndex = 0, this.trackId = 1});

  final int queueLength;
  final int queueIndex;
  final int trackId;

  @override
  PlaybackUiState build() => PlaybackUiState(
    state: PlaybackStateDto.playing,
    trackId: trackId,
    durationMs: 205000,
    queueLength: queueLength,
    queueIndex: queueIndex,
  );
}

class _FixedPosition extends PositionController {
  @override
  int build() => 45000;
}

class _SpyCarActions extends PlayerActions {
  _SpyCarActions(super.ref);
  final calls = <String>[];

  @override
  void playPause() => calls.add('playPause');

  @override
  void next() => calls.add('next');

  @override
  void previous() => calls.add('previous');

  @override
  void playRows(List<TrackRowDto> rows, {int start = 0, bool shuffle = false}) {
    calls.add('playRows:${rows[start].id}:start=$start');
  }

  @override
  Future<void> playQueueAt(
    int index, {
    Iterable<int> loadedIds = const [],
  }) async {
    calls.add('playQueueAt:$index:${loadedIds.join(',')}');
  }
}

void main() {
  late _FakeCarApi api;

  setUp(() {
    api = _FakeCarApi(
      recent: [
        _track(1, 'Night Drive', 'Kavinsky'),
        _track(2, 'Coastline', 'Midnight Synth'),
      ],
      loved: [_track(10, 'Starlight', 'Luna', loved: true)],
      queue: [
        _track(1, 'Night Drive', 'Kavinsky'),
        _track(10, 'Starlight', 'Luna', loved: true),
      ],
      playlists: const [
        PlaylistDto(
          id: 5,
          uid: 'pl-5',
          name: 'Road Trip',
          kind: PlaylistKindDto.static_,
          trackCount: 18,
          createdAt: 0,
          updatedAt: 0,
        ),
      ],
    );
    RustLib.initMock(api: api);
  });

  tearDown(RustLib.dispose);

  Future<_SpyCarActions> pumpCarMode(
    WidgetTester tester, {
    Size size = const Size(1280, 720),
    int queueLength = 2,
    int queueIndex = 0,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);

    late ProviderContainer container;

    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          coreEventSourceProvider.overrideWithValue(const Stream.empty()),
          playbackProvider.overrideWith(
            () => _FixedPlayback(
              queueLength: queueLength,
              queueIndex: queueIndex,
              trackId: queueIndex + 1,
            ),
          ),
          positionProvider.overrideWith(_FixedPosition.new),
          playerActionsProvider.overrideWith(_SpyCarActions.new),
          currentTrackProvider.overrideWith(
            (_) async => TrackDto(
              id: 1,
              uid: 't-1',
              title: 'Night Drive',
              artists: const ['Kavinsky'],
              durationMs: BigInt.from(205000),
              genres: const [],
              loved: false,
              playCount: 1,
              isLocal: true,
            ),
          ),
          currentArtworkProvider.overrideWith((_) async => null),
        ],
        child: LekisLocale(
          locale: const Locale('en'),
          child: MaterialApp(
            theme: lekisDarkTheme(),
            home: Builder(
              builder: (context) {
                container = ProviderScope.containerOf(context);
                return const CarModePage();
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return container.read(playerActionsProvider) as _SpyCarActions;
  }

  testWidgets('loads Recent, Liked, Playlists, and Queue tabs cleanly', (
    tester,
  ) async {
    final actions = await pumpCarMode(tester);

    expect(find.text('Lekis Car Mode'), findsOneWidget);
    expect(find.text('Coastline'), findsOneWidget);

    await tester.tap(find.text('Coastline'));
    await tester.pump();
    expect(actions.calls, contains('playRows:2:start=1'));

    await tester.tap(find.text('Liked'));
    await tester.pumpAndSettle();
    expect(find.text('Starlight'), findsOneWidget);

    await tester.tap(find.text('Playlists'));
    await tester.pumpAndSettle();
    expect(find.text('Road Trip'), findsOneWidget);
    expect(find.text('18 tracks'), findsOneWidget);

    await tester.tap(find.text('Road Trip'));
    await tester.pump();
    expect(
      api.playedContexts,
      contains(const PlayContextDto.playlist(playlistId: 5)),
    );

    await tester.tap(find.text('Queue'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Starlight'));
    await tester.pump();
    expect(actions.calls, contains('playQueueAt:1:1,10'));
  });

  testWidgets(
    'responds to big transport buttons and steering-wheel media keys',
    (tester) async {
      final actions = await pumpCarMode(tester);

      await tester.tap(find.byIcon(Icons.pause_rounded));
      await tester.tap(find.byIcon(Icons.skip_next_rounded));
      await tester.tap(find.byIcon(Icons.skip_previous_rounded));
      await tester.pump();

      expect(actions.calls, ['playPause', 'next', 'previous']);

      await tester.sendKeyEvent(LogicalKeyboardKey.mediaPlayPause);
      await tester.sendKeyEvent(LogicalKeyboardKey.mediaTrackNext);
      await tester.sendKeyEvent(LogicalKeyboardKey.mediaTrackPrevious);
      await tester.pump();

      expect(actions.calls, [
        'playPause',
        'next',
        'previous',
        'playPause',
        'next',
        'previous',
      ]);
    },
  );

  testWidgets(
    'renders cleanly on narrow portrait and compact landscape head-units',
    (tester) async {
      await pumpCarMode(tester, size: const Size(480, 800));
      expect(tester.takeException(), isNull);
      expect(find.text('Recent'), findsOneWidget);

      await pumpCarMode(tester, size: const Size(900, 420));
      expect(tester.takeException(), isNull);
      expect(find.byIcon(Icons.pause_rounded), findsOneWidget);
    },
  );

  testWidgets(
    'queue tab pages beyond 80 tracks and jumps to playing track past index 80',
    (tester) async {
      final largeQueue = [
        for (var i = 0; i < 150; i++)
          _track(i + 1, 'Highway Track $i', 'Driver $i'),
      ];
      RustLib.dispose();
      RustLib.initMock(api: _FakeCarApi(queue: largeQueue));

      final actions = await pumpCarMode(
        tester,
        queueLength: largeQueue.length,
        queueIndex: 120,
      );

      await tester.tap(find.text('Queue'));
      await tester.pumpAndSettle();

      // Track 120 (well beyond the legacy 80-track cap) is immediately in view
      // and tappable.
      expect(find.text('Highway Track 120'), findsOneWidget);
      await tester.tap(find.text('Highway Track 121'));
      await tester.pump();
      expect(actions.calls.last, startsWith('playQueueAt:121:'));
      expect(tester.takeException(), isNull);
    },
  );
}
