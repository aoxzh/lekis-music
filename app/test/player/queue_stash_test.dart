import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/bridge/core_events.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/downloads/downloads_providers.dart';
import 'package:lekis/src/features/home/home_page.dart';
import 'package:lekis/src/features/home/home_providers.dart';
import 'package:lekis/src/features/library/library_providers.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/player/queue_panel.dart';
import 'package:lekis/src/features/player/queue_stash_providers.dart';
import 'package:lekis/src/features/player/queue_stash_sheet.dart';
import 'package:lekis/src/features/player/queue_view.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

class _FakePlayback extends PlaybackController {
  _FakePlayback({
    this.initial = const PlaybackUiState(
      state: PlaybackStateDto.playing,
      trackId: 10,
      durationMs: 240000,
      queueLength: 5,
      queueIndex: 1,
    ),
  });

  final PlaybackUiState initial;

  @override
  PlaybackUiState build() => initial;

  void bumpQueueVersion({int? queueLength, int? queueIndex}) {
    state = state.copyWith(
      queueLength: queueLength ?? state.queueLength,
      queueIndex: queueIndex != null ? () => queueIndex : null,
      queueVersion: state.queueVersion + 1,
    );
  }
}

class _FakePosition extends PositionController {
  @override
  int build() => 45000;
}

class _FakeQueueStashGateway extends QueueStashGateway {
  _FakeQueueStashGateway({
    List<QueueStashSummaryDto>? initial,
    this.activeId,
    this.nextHasPreviousUnsaved = false,
    this.nextDroppedMissingTracks = 0,
  }) : stashes = List.of(initial ?? const []);

  final List<QueueStashSummaryDto> stashes;
  int? activeId;
  bool nextHasPreviousUnsaved;
  int nextDroppedMissingTracks;
  int _nextId = 100;

  int listCalls = 0;
  final savedCalls = <(String name, int? overwriteId)>[];
  final switchCalls = <(int id, bool autoPlay, String? stashCurrentAs)>[];
  final stashPreviousCalls = <String>[];
  final startNewCalls = <String?>[];
  final renameCalls = <(int id, String name)>[];
  final deleteCalls = <int>[];

  QueueStashSummaryDto _copy(
    QueueStashSummaryDto s, {
    String? name,
    bool? isActive,
    int? updatedAt,
  }) => QueueStashSummaryDto(
    id: s.id,
    name: name ?? s.name,
    trackCount: s.trackCount,
    currentIndex: s.currentIndex,
    positionMs: s.positionMs,
    shuffle: s.shuffle,
    repeat: s.repeat,
    currentTrackId: s.currentTrackId,
    currentTrackTitle: s.currentTrackTitle,
    currentTrackArtist: s.currentTrackArtist,
    currentTrackDurationMs: s.currentTrackDurationMs,
    currentArtworkId: s.currentArtworkId,
    currentTrackIsLocal: s.currentTrackIsLocal,
    isActive: isActive ?? (activeId == s.id),
    createdAt: s.createdAt,
    updatedAt: updatedAt ?? s.updatedAt,
  );

  @override
  int? activeQueueStashId() => activeId;

  @override
  Future<List<QueueStashSummaryDto>> listQueueStashes() async {
    listCalls++;
    return [for (final s in stashes) _copy(s)];
  }

  @override
  Future<QueueStashSummaryDto> stashCurrentQueue({
    required String name,
    int? overwriteId,
  }) async {
    savedCalls.add((name, overwriteId));
    if (overwriteId != null) {
      final idx = stashes.indexWhere((s) => s.id == overwriteId);
      if (idx != -1) {
        final updated = _copy(
          stashes[idx],
          name: name,
          isActive: true,
          updatedAt: stashes[idx].updatedAt + 1,
        );
        stashes[idx] = updated;
        activeId = updated.id;
        return updated;
      }
    }
    final created = _makeStash(
      id: _nextId++,
      name: name,
      trackCount: 5,
      currentIndex: 1,
      positionMs: 45000,
      isActive: true,
    );
    stashes.insert(0, created);
    activeId = created.id;
    return created;
  }

  @override
  Future<SwitchQueueStashResultDto> switchQueueStash({
    required int id,
    required bool autoPlay,
    String? stashCurrentAs,
  }) async {
    switchCalls.add((id, autoPlay, stashCurrentAs));
    final idx = stashes.indexWhere((s) => s.id == id);
    if (idx == -1) throw StateError('stash $id not found');
    activeId = id;
    return SwitchQueueStashResultDto(
      stash: _copy(stashes[idx]),
      droppedMissingTracks: nextDroppedMissingTracks,
      hasPreviousUnsaved: nextHasPreviousUnsaved,
    );
  }

  @override
  Future<QueueStashSummaryDto> stashLastReplacedQueue({
    required String name,
  }) async {
    stashPreviousCalls.add(name);
    final created = _makeStash(
      id: _nextId++,
      name: name,
      trackCount: 4,
      currentIndex: 0,
      positionMs: 12000,
      isActive: false,
    );
    stashes.add(created);
    return created;
  }

  @override
  Future<QueueStashSummaryDto?> startNewQueue({String? stashCurrentAs}) async {
    startNewCalls.add(stashCurrentAs);
    activeId = null;
    if (stashCurrentAs != null && stashCurrentAs.trim().isNotEmpty) {
      final created = _makeStash(
        id: _nextId++,
        name: stashCurrentAs.trim(),
        trackCount: 5,
        currentIndex: 1,
        positionMs: 45000,
        isActive: false,
      );
      stashes.insert(0, created);
      return created;
    }
    return null;
  }

  @override
  Future<QueueStashSummaryDto> renameQueueStash({
    required int id,
    required String name,
  }) async {
    renameCalls.add((id, name));
    final idx = stashes.indexWhere((s) => s.id == id);
    final renamed = _copy(
      stashes[idx],
      name: name,
      updatedAt: stashes[idx].updatedAt + 1,
    );
    stashes[idx] = renamed;
    return renamed;
  }

  @override
  Future<void> deleteQueueStash({required int id}) async {
    deleteCalls.add(id);
    stashes.removeWhere((s) => s.id == id);
    if (activeId == id) activeId = null;
  }
}

QueueStashSummaryDto _makeStash({
  required int id,
  required String name,
  int trackCount = 12,
  int currentIndex = 2,
  int positionMs = 95000,
  int durationMs = 240000,
  ShuffleModeDto shuffle = ShuffleModeDto.off,
  RepeatModeDto repeat = RepeatModeDto.off,
  int? currentTrackId = 50,
  String? currentTrackTitle = 'Moonlight Sonata',
  String? currentTrackArtist = 'Luna Trio',
  bool isActive = false,
}) => QueueStashSummaryDto(
  id: id,
  name: name,
  trackCount: trackCount,
  currentIndex: currentIndex,
  positionMs: BigInt.from(positionMs),
  shuffle: shuffle,
  repeat: repeat,
  currentTrackId: currentTrackId,
  currentTrackTitle: currentTrackTitle,
  currentTrackArtist: currentTrackArtist,
  currentTrackDurationMs: BigInt.from(durationMs),
  currentArtworkId: null,
  currentTrackIsLocal: true,
  isActive: isActive,
  createdAt: 1700000000000,
  updatedAt: 1700000005000,
);

TrackRowDto _trackRow(int index) => TrackRowDto(
  id: 300 + index,
  title: 'Queue Song ${index + 1}',
  artistLine: 'Artist ${index + 1}',
  albumTitle: 'Album A',
  durationMs: BigInt.from(210000),
  loved: false,
  isLocal: true,
);

PagedList<TrackRowDto> _pagedQueue(int count) => PagedList<TrackRowDto>(
  pageSize: 50,
  initialTotal: count,
  count: () async => count,
  fetch: (offset, limit) async {
    final end = (offset + limit).clamp(0, count);
    return [for (var i = offset; i < end; i++) _trackRow(i)];
  },
);

final _sampleTrack = TrackDto(
  id: 10,
  uid: 'uid-10',
  title: 'Starlight Prelude',
  artists: const ['Luna Trio'],
  albumId: 2,
  albumTitle: 'Midnight Echoes',
  durationMs: BigInt.from(240000),
  genres: const ['Ambient'],
  qualityBadge: 'FLAC',
  loved: false,
  playCount: 3,
  isLocal: true,
);

List<dynamic> _homeOverrides({
  required _FakeQueueStashGateway gateway,
  PlaybackUiState playback = const PlaybackUiState(),
  TrackDto? currentTrack,
  List<TrackRowDto>? recentlyPlayed,
}) => [
  coreEventSourceProvider.overrideWithValue(const Stream.empty()),
  libraryIsEmptyProvider.overrideWith((_) async => false),
  playbackProvider.overrideWith(() => _FakePlayback(initial: playback)),
  positionProvider.overrideWith(_FakePosition.new),
  currentTrackProvider.overrideWith((_) async => currentTrack),
  currentArtworkProvider.overrideWith((_) async => null),
  trackArtworkProvider.overrideWith((_, _) async => null),
  artworkByIdProvider.overrideWith((_, _) async => null),
  recentlyAddedAlbumsProvider.overrideWith(
    (_) async => const [
      AlbumDto(
        id: 1,
        title: 'Moonlight Echoes',
        artistLine: 'Luna Trio',
        year: 2025,
        trackCount: 10,
      ),
    ],
  ),
  recentlyAddedProvider.overrideWith((_) async => [_trackRow(0), _trackRow(1)]),
  recentlyPlayedProvider.overrideWith(
    (_) async => recentlyPlayed ?? [_trackRow(2)],
  ),
  mostPlayedProvider.overrideWith((_) async => const []),
  lovedCountProvider.overrideWith((_) async => 2),
  homeQuickGenresProvider.overrideWith((_) async => const []),
  downloadsSummaryProvider.overrideWithValue((
    readyCount: 0,
    totalBytes: 0,
    activeCount: 0,
  )),
  queueStashGatewayProvider.overrideWithValue(gateway),
];

void main() {
  group('Queue stash helpers & providers', () {
    test('suggestQueueStashName prefers album -> track -> timestamp', () {
      final now = DateTime(2026, 5, 12, 9, 7);
      expect(
        suggestQueueStashName(
          albumTitle: '  Midnight Echoes ',
          trackTitle: 'Starlight',
          fallbackPrefix: 'Queue',
          now: now,
        ),
        'Midnight Echoes',
      );
      expect(
        suggestQueueStashName(
          albumTitle: '   ',
          trackTitle: 'Starlight',
          fallbackPrefix: 'Queue',
          now: now,
        ),
        'Starlight',
      );
      expect(
        suggestQueueStashName(
          albumTitle: null,
          trackTitle: '',
          fallbackPrefix: 'Queue',
          now: now,
        ),
        'Queue 05-12 09:07',
      );
    });

    test('meta line and progress format 1-based index and mm:ss', () {
      final stash = _makeStash(
        id: 1,
        name: 'Jazz',
        trackCount: 20,
        currentIndex: 4,
        positionMs: 125000,
        durationMs: 250000,
      );
      expect(queueStashMetaLine(stash), '#5/20 · 2:05');
      expect(queueStashProgress(stash), closeTo(0.5, 0.0001));

      final empty = _makeStash(
        id: 2,
        name: 'Empty',
        trackCount: 0,
        currentIndex: 0,
        positionMs: 0,
        durationMs: 0,
      );
      expect(queueStashMetaLine(empty), isEmpty);
      expect(queueStashProgress(empty), 0.0);
    });

    test('providers fall back cleanly when core is uninitialized', () async {
      final container = ProviderContainer(
        overrides: [
          coreEventSourceProvider.overrideWithValue(const Stream.empty()),
          playbackProvider.overrideWith(_FakePlayback.new),
        ],
      );
      addTearDown(container.dispose);

      final stashes = await container.read(queueStashesProvider.future);
      expect(stashes, isEmpty);
      expect(container.read(activeQueueStashIdProvider), isNull);
    });

    test(
      'queueStashesProvider refreshes on revision and queueVersion',
      () async {
        final gateway = _FakeQueueStashGateway(
          initial: [_makeStash(id: 1, name: 'Work')],
        );
        final playback = _FakePlayback();
        final container = ProviderContainer(
          overrides: [
            coreEventSourceProvider.overrideWithValue(const Stream.empty()),
            playbackProvider.overrideWith(() => playback),
            queueStashGatewayProvider.overrideWithValue(gateway),
          ],
        );
        addTearDown(container.dispose);

        await container.read(queueStashesProvider.future);
        expect(gateway.listCalls, 1);

        container.read(queueStashesRevisionProvider.notifier).bump();
        await container.read(queueStashesProvider.future);
        expect(gateway.listCalls, 2);

        playback.bumpQueueVersion();
        await container.read(queueStashesProvider.future);
        expect(gateway.listCalls, 3);
      },
    );
  });

  group('Home QueueStashShelf', () {
    testWidgets('is completely hidden when 0 stashes exist', (tester) async {
      tester.view.physicalSize = const Size(1024, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final gateway = _FakeQueueStashGateway();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [..._homeOverrides(gateway: gateway)],
          child: LekisLocale(
            locale: const Locale('en'),
            child: MaterialApp(theme: lekisDarkTheme(), home: const HomePage()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('home.queue-stash-shelf')),
        findsNothing,
      );
      expect(find.text('Saved Queues'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'renders cards, 1-click switches with Save previous SnackBar, and opens Manage sheet',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final gateway = _FakeQueueStashGateway(
          initial: [
            _makeStash(
              id: 1,
              name: 'Late Night Jazz',
              trackCount: 15,
              currentIndex: 3,
              positionMs: 134000,
              shuffle: ShuffleModeDto.smart,
              repeat: RepeatModeDto.all,
              currentTrackTitle: 'Blue in Green',
              isActive: true,
            ),
            _makeStash(
              id: 2,
              name: 'Morning Run',
              trackCount: 8,
              currentIndex: 0,
              positionMs: 25000,
              shuffle: ShuffleModeDto.random,
              currentTrackTitle: 'Sunrise Sprint',
            ),
          ],
          activeId: 1,
          nextHasPreviousUnsaved: true,
          nextDroppedMissingTracks: 2,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [..._homeOverrides(gateway: gateway)],
            child: LekisLocale(
              locale: const Locale('en'),
              child: MaterialApp(
                theme: lekisDarkTheme(),
                home: const HomePage(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('home.queue-stash-shelf')),
          findsOneWidget,
        );
        expect(find.text('Saved Queues'), findsOneWidget);
        expect(find.text('Late Night Jazz'), findsOneWidget);
        expect(find.text('Blue in Green'), findsOneWidget);
        expect(find.text('#4/15 · 2:14'), findsOneWidget);
        expect(find.byIcon(Icons.auto_awesome_rounded), findsOneWidget);
        expect(find.byIcon(Icons.repeat_rounded), findsOneWidget);
        expect(find.byIcon(Icons.graphic_eq_rounded), findsOneWidget);

        // 1-click tap on card 2 immediately switches with autoPlay: true.
        await tester.tap(find.byKey(const ValueKey('home.queue-stash.card-2')));
        await tester.pumpAndSettle();

        expect(gateway.switchCalls, [(2, true, null)]);
        expect(
          find.text('Switched to "Morning Run" · 2 unavailable tracks skipped'),
          findsOneWidget,
        );
        expect(find.text('Save previous'), findsOneWidget);

        // Tapping [Save previous] saves the replaced unsaved queue.
        await tester.tap(find.text('Save previous'));
        await tester.pumpAndSettle();
        expect(gateway.stashPreviousCalls.length, 1);
        expect(gateway.stashPreviousCalls.first, startsWith('Previous Queue'));

        // Manage button opens the canonical QueueStashSheet.
        await tester.tap(find.byKey(const ValueKey('home.queue-stash.manage')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('queue-stash.sheet')), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('QueueStashBar & QueueStashSheet flows', () {
    testWidgets(
      'QueueStashBar shows unsaved count / active name and opens QueueStashSheet',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 820);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final gateway = _FakeQueueStashGateway(
          initial: [
            _makeStash(id: 1, name: 'Focus Beats'),
            _makeStash(id: 2, name: 'Audiobook Ch.4'),
          ],
          activeId: null,
        );
        final list = _pagedQueue(5);
        addTearDown(list.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              coreEventSourceProvider.overrideWithValue(const Stream.empty()),
              playbackProvider.overrideWith(_FakePlayback.new),
              positionProvider.overrideWith(_FakePosition.new),
              currentTrackProvider.overrideWith((_) async => _sampleTrack),
              currentArtworkProvider.overrideWith((_) async => null),
              queueListProvider.overrideWith((_) => list),
              downloadStateProvider.overrideWith((_, _) => null),
              trackArtworkProvider.overrideWith((_, _) async => null),
              queueStashGatewayProvider.overrideWithValue(gateway),
            ],
            child: LekisLocale(
              locale: const Locale('en'),
              child: MaterialApp(
                theme: lekisDarkTheme(),
                home: const Scaffold(
                  body: SizedBox(width: 320, child: QueuePanel()),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('queue-stash.bar')), findsOneWidget);
        expect(find.text('Unsaved Queue · 2 saved'), findsOneWidget);

        // Overflow menu also exposes "Save Queue Session".
        await tester.tap(find.byKey(const ValueKey('queue-panel.more')));
        await tester.pumpAndSettle();
        expect(find.text('Save Queue Session'), findsOneWidget);
        await tester.tap(find.text('Save Queue Session'));
        await tester.pumpAndSettle();

        // Prefilled smart default name from current track's album title.
        expect(find.text('Midnight Echoes'), findsOneWidget);
        await tester.tap(
          find.byKey(const ValueKey('queue-stash.name-dialog.confirm')),
        );
        await tester.pumpAndSettle();

        expect(gateway.savedCalls, [('Midnight Echoes', null)]);
        // Bar now shows the newly active stash name.
        expect(find.text('Midnight Echoes'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'QueueStashSheet supports save, rename, load paused, start new, and delete',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 820);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final gateway = _FakeQueueStashGateway(
          initial: [
            _makeStash(
              id: 10,
              name: 'Road Trip',
              trackCount: 24,
              currentIndex: 5,
              positionMs: 80000,
              currentTrackTitle: 'Highway Star',
            ),
          ],
          activeId: null,
        );

        var dismissedCount = 0;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              coreEventSourceProvider.overrideWithValue(const Stream.empty()),
              playbackProvider.overrideWith(_FakePlayback.new),
              positionProvider.overrideWith(_FakePosition.new),
              currentTrackProvider.overrideWith((_) async => _sampleTrack),
              trackArtworkProvider.overrideWith((_, _) async => null),
              queueStashGatewayProvider.overrideWithValue(gateway),
            ],
            child: LekisLocale(
              locale: const Locale('en'),
              child: MaterialApp(
                theme: lekisDarkTheme(),
                home: Scaffold(
                  body: QueueStashSheet(onClose: () => dismissedCount++),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Save current queue.
        await tester.tap(
          find.byKey(const ValueKey('queue-stash.sheet.save-current')),
        );
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextFormField), 'Evening Study');
        await tester.tap(
          find.byKey(const ValueKey('queue-stash.name-dialog.confirm')),
        );
        await tester.pumpAndSettle();
        expect(gateway.savedCalls, [('Evening Study', null)]);
        expect(find.text('Evening Study'), findsOneWidget);
        expect(find.text('Active'), findsOneWidget);

        // 2. Rename "Road Trip" -> "Coastal Drive".
        await tester.tap(
          find.byKey(const ValueKey('queue-stash.sheet.more-10')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Rename'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextFormField), 'Coastal Drive');
        await tester.tap(
          find.byKey(const ValueKey('queue-stash.name-dialog.confirm')),
        );
        await tester.pumpAndSettle();
        expect(gateway.renameCalls, [(10, 'Coastal Drive')]);
        expect(find.text('Coastal Drive'), findsOneWidget);

        // 3. Load Paused calls switchQueueStash(autoPlay: false) & dismisses sheet.
        await tester.tap(
          find.byKey(const ValueKey('queue-stash.sheet.more-10')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Load Paused'));
        await tester.pumpAndSettle();
        expect(gateway.switchCalls, [(10, false, null)]);
        expect(dismissedCount, 1);

        // 4. Delete "Coastal Drive".
        await tester.tap(
          find.byKey(const ValueKey('queue-stash.sheet.more-10')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Delete'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('queue-stash.delete-dialog.confirm')),
        );
        await tester.pumpAndSettle();
        expect(gateway.deleteCalls, [10]);
        expect(find.text('Coastal Drive'), findsNothing);

        // 5. Start New Empty Queue on unsaved queue offers Save & Start New / Start Empty.
        gateway.activeId = null;
        await tester.tap(
          find.byKey(const ValueKey('queue-stash.sheet.new-queue')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('queue-stash.new-queue.save-first')),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const ValueKey('queue-stash.new-queue.save-first')),
        );
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextFormField), 'Saved Before New');
        await tester.tap(
          find.byKey(const ValueKey('queue-stash.name-dialog.confirm')),
        );
        await tester.pumpAndSettle();
        expect(gateway.startNewCalls, ['Saved Before New']);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'QueueStashSheet supports update active, save copy, overwrite with current, and card overflow actions',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 820);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final gateway = _FakeQueueStashGateway(
          initial: [
            _makeStash(id: 1, name: 'Active Mix', isActive: true),
            _makeStash(id: 2, name: 'Backup Mix'),
          ],
          activeId: 1,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              coreEventSourceProvider.overrideWithValue(const Stream.empty()),
              playbackProvider.overrideWith(_FakePlayback.new),
              positionProvider.overrideWith(_FakePosition.new),
              currentTrackProvider.overrideWith((_) async => _sampleTrack),
              trackArtworkProvider.overrideWith((_, _) async => null),
              queueStashGatewayProvider.overrideWithValue(gateway),
            ],
            child: LekisLocale(
              locale: const Locale('en'),
              child: MaterialApp(
                theme: lekisDarkTheme(),
                home: Scaffold(body: QueueStashSheet(onClose: () {})),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Update Active stash in place.
        await tester.tap(
          find.byKey(const ValueKey('queue-stash.sheet.update-active')),
        );
        await tester.pumpAndSettle();
        expect(gateway.savedCalls, [('Active Mix', 1)]);

        // Save as New Copy.
        await tester.tap(
          find.byKey(const ValueKey('queue-stash.sheet.save-copy')),
        );
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextFormField), 'Active Mix Copy');
        await tester.tap(
          find.byKey(const ValueKey('queue-stash.name-dialog.confirm')),
        );
        await tester.pumpAndSettle();
        expect(gateway.savedCalls.last, ('Active Mix Copy', null));

        // Overwrite "Backup Mix" with current queue via overflow menu.
        await tester.tap(
          find.byKey(const ValueKey('queue-stash.sheet.more-2')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Overwrite with Current'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('queue-stash.overwrite-dialog.confirm')),
        );
        await tester.pumpAndSettle();
        expect(gateway.savedCalls.last, ('Backup Mix', 2));
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('TextScaler.linear(2.0) layout overflow guards', () {
    List<QueueStashSummaryDto> longStashes() => [
      _makeStash(
        id: 1,
        name: 'A Very Long Named Queue Session For Late Night Jazz & Vinyl',
        trackCount: 128,
        currentIndex: 41,
        positionMs: 3675000,
        durationMs: 4200000,
        shuffle: ShuffleModeDto.smart,
        repeat: RepeatModeDto.all,
        currentTrackTitle: 'An Equally Long Track Title That Must Ellipsize',
        currentTrackArtist: 'The Quartet Of Very Long Names',
        isActive: true,
      ),
      _makeStash(
        id: 2,
        name: 'Classical Symphony Collection',
        trackCount: 34,
        currentIndex: 9,
        positionMs: 185000,
        durationMs: 360000,
        shuffle: ShuffleModeDto.random,
        repeat: RepeatModeDto.one,
        currentTrackTitle: 'Movement II - Adagio Sostenuto',
      ),
    ];

    for (final size in const [
      Size(320, 640),
      Size(360, 740),
      Size(1280, 820),
    ]) {
      testWidgets(
        'HomePage with QueueStashShelf fits ${size.width.toInt()}x${size.height.toInt()} @2.0x',
        (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);

          final gateway = _FakeQueueStashGateway(
            initial: longStashes(),
            activeId: 1,
          );
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                ..._homeOverrides(
                  gateway: gateway,
                  playback: const PlaybackUiState(
                    state: PlaybackStateDto.playing,
                    trackId: 10,
                    durationMs: 240000,
                    queueLength: 10,
                    queueIndex: 2,
                  ),
                  currentTrack: _sampleTrack,
                  recentlyPlayed: size.width <= 320 ? const [] : null,
                ),
              ],
              child: MediaQuery(
                data: MediaQueryData(
                  size: size,
                  textScaler: const TextScaler.linear(2.0),
                ),
                child: LekisLocale(
                  locale: const Locale('en'),
                  child: MaterialApp(
                    theme: lekisDarkTheme(),
                    home: const HomePage(),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('home.queue-stash-shelf')),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'QueueStashSheet fits ${size.width.toInt()}x${size.height.toInt()} @2.0x',
        (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);

          final gateway = _FakeQueueStashGateway(
            initial: longStashes(),
            activeId: 1,
          );
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                coreEventSourceProvider.overrideWithValue(const Stream.empty()),
                playbackProvider.overrideWith(_FakePlayback.new),
                positionProvider.overrideWith(_FakePosition.new),
                currentTrackProvider.overrideWith((_) async => _sampleTrack),
                trackArtworkProvider.overrideWith((_, _) async => null),
                queueStashGatewayProvider.overrideWithValue(gateway),
              ],
              child: MediaQuery(
                data: MediaQueryData(
                  size: size,
                  textScaler: const TextScaler.linear(2.0),
                ),
                child: LekisLocale(
                  locale: const Locale('en'),
                  child: MaterialApp(
                    theme: lekisDarkTheme(),
                    home: Scaffold(body: QueueStashSheet(onClose: () {})),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('queue-stash.sheet')),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        },
      );
    }

    for (final size in const [Size(320, 640), Size(360, 740)]) {
      testWidgets(
        'QueuePanel and QueueView with QueueStashBar fit ${size.width.toInt()}dp @2.0x',
        (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);

          final gateway = _FakeQueueStashGateway(
            initial: longStashes(),
            activeId: 1,
          );
          final list = _pagedQueue(6);
          addTearDown(list.dispose);

          final overrides = [
            coreEventSourceProvider.overrideWithValue(const Stream.empty()),
            playbackProvider.overrideWith(_FakePlayback.new),
            positionProvider.overrideWith(_FakePosition.new),
            currentTrackProvider.overrideWith((_) async => _sampleTrack),
            currentArtworkProvider.overrideWith((_) async => null),
            queueListProvider.overrideWith((_) => list),
            downloadStateProvider.overrideWith((_, _) => null),
            trackArtworkProvider.overrideWith((_, _) async => null),
            queueStashGatewayProvider.overrideWithValue(gateway),
          ];

          await tester.pumpWidget(
            ProviderScope(
              overrides: overrides,
              child: MediaQuery(
                data: MediaQueryData(
                  size: size,
                  textScaler: const TextScaler.linear(2.0),
                ),
                child: LekisLocale(
                  locale: const Locale('en'),
                  child: MaterialApp(
                    theme: lekisDarkTheme(),
                    home: Scaffold(body: QueuePanel(onClose: () {})),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.byKey(const ValueKey('queue-stash.bar')), findsOneWidget);
          expect(tester.takeException(), isNull);

          await tester.pumpWidget(
            ProviderScope(
              overrides: overrides,
              child: MediaQuery(
                data: MediaQueryData(
                  size: size,
                  textScaler: const TextScaler.linear(2.0),
                ),
                child: LekisLocale(
                  locale: const Locale('en'),
                  child: MaterialApp(
                    theme: lekisDarkTheme(),
                    home: Scaffold(body: QueueView(onClose: () {})),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.byKey(const ValueKey('queue-stash.bar')), findsNothing);
          final stashButton = find.byKey(const ValueKey('queue-view.stash'));
          expect(stashButton, findsOneWidget);
          expect(tester.widget<IconButton>(stashButton).isSelected, isTrue);
          expect(tester.takeException(), isNull);
        },
      );
    }
  });
}
