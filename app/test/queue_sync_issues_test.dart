// Regression tests for v1.10.3 queue, sync, SourceDetail, CarMode, and
// cold-start Open-With fixes (Issues #26, #25, #18, plus #15 #10d/#14b/#15).

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge.dart' show Int64List;
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/bridge/core_events.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/car_mode/car_mode_page.dart';
import 'package:lekis/src/features/library/library_providers.dart';
import 'package:lekis/src/features/player/playback_session.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/player/queue_view.dart';
import 'package:lekis/src/features/sources/sources_providers.dart';
import 'package:lekis/src/features/sources/widgets/source_detail.dart';
import 'package:lekis/src/features/sync/sync_providers.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/platform/default_audio_player.dart';
import 'package:lekis/src/rust/frb_generated.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

TrackRowDto _track(int index) => TrackRowDto(
  id: 100 + index,
  title: '曲目 $index — 長い日本語と中国語タイトル',
  artistLine: '月兔乐团 · テストアーティスト',
  albumTitle: '月面旅行',
  durationMs: BigInt.from(210000),
  loved: index.isEven,
  isLocal: true,
);

class _FakePlayback extends PlaybackController {
  _FakePlayback(this._initial);
  final PlaybackUiState _initial;

  @override
  PlaybackUiState build() => _initial;

  void updateState(PlaybackUiState next) => state = next;
}

class _SpyCoreApi implements RustLibApi {
  final List<int> jumpedIndices = [];
  final List<(List<int>, int)> restoredQueues = [];
  final List<List<String>> playedLocalFiles = [];
  int queueItemsCalls = 0;
  int restorePlaybackStateCalls = 0;
  int savePlaybackStateCalls = 0;

  @override
  Future<bool> crateApiCorePlaybackRestorePlaybackState() async {
    restorePlaybackStateCalls++;
    return true;
  }

  @override
  Future<void> crateApiCorePlaybackSavePlaybackState() async {
    savePlaybackStateCalls++;
  }

  @override
  void crateApiCorePlaybackPlayQueueIndex({required int index}) {
    jumpedIndices.add(index);
  }

  @override
  void crateApiCorePlaybackRestoreQueue({
    required Int64List trackIds,
    required int start,
  }) {
    restoredQueues.add((trackIds.map((e) => e.toInt()).toList(), start));
  }

  @override
  Future<List<TrackRowDto>> crateApiCorePlaybackQueueItems({
    required int offset,
    required int limit,
  }) async {
    queueItemsCalls++;
    return [for (var i = offset; i < offset + limit; i++) _track(i)];
  }

  @override
  Future<int> crateApiCorePlaybackPlayLocalFiles({
    required List<String> paths,
  }) async {
    playedLocalFiles.add(List<String>.from(paths));
    return paths.length;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSourcesError extends SourcesNotifier {
  @override
  Future<List<SourceConfigDto>> build() async =>
      Future<List<SourceConfigDto>>.error(StateError('db read error'));
}

class _FakeSourcesList extends SourcesNotifier {
  _FakeSourcesList(this.items);
  final List<SourceConfigDto> items;

  @override
  Future<List<SourceConfigDto>> build() async => items;
}

class _SpyActions extends PlayerActions {
  _SpyActions(super.ref);

  final List<(PlayContextDto, int)> contexts = [];

  @override
  Future<bool> playContext(
    PlayContextDto context, {
    int startIndex = 0,
    bool shuffle = false,
  }) async {
    contexts.add((context, startIndex));
    return true;
  }
}

void main() {
  testWidgets(
    'formatSyncReport explains read-only share & no-remote-logs instead of 0, 0, 0',
    (tester) async {
      await tester.pumpWidget(
        LekisLocale(
          locale: const Locale('en'),
          child: MaterialApp(theme: lekisDarkTheme(), home: const SizedBox()),
        ),
      );
      await tester.pump();

      final roPending = SyncReportDto(
        pushed: BigInt.zero,
        pulled: BigInt.zero,
        applied: BigInt.zero,
        pushSkippedReadOnly: true,
        pendingOutbox: BigInt.from(3),
        remoteDevices: 0,
      );
      expect(formatSyncReport(roPending), contains('Read-only share'));
      expect(formatSyncReport(roPending), contains('3'));
      expect(formatSyncReport(roPending), contains('no remote device'));

      final roPulled = SyncReportDto(
        pushed: BigInt.zero,
        pulled: BigInt.from(5),
        applied: BigInt.from(2),
        pushSkippedReadOnly: true,
        pendingOutbox: BigInt.from(1),
        remoteDevices: 1,
      );
      expect(formatSyncReport(roPulled), contains('Read-only share'));
      expect(formatSyncReport(roPulled), contains('5'));
      expect(formatSyncReport(roPulled), contains('2'));

      final noRemote = SyncReportDto(
        pushed: BigInt.zero,
        pulled: BigInt.zero,
        applied: BigInt.zero,
        pushSkippedReadOnly: false,
        pendingOutbox: BigInt.zero,
        remoteDevices: 0,
      );
      expect(formatSyncReport(noRemote), contains('No remote device'));
      expect(formatSyncReport(noRemote), contains('Rescan'));

      final upToDate = SyncReportDto(
        pushed: BigInt.zero,
        pulled: BigInt.zero,
        applied: BigInt.zero,
        pushSkippedReadOnly: false,
        pendingOutbox: BigInt.zero,
        remoteDevices: 2,
      );
      expect(formatSyncReport(upToDate), contains('Already up to date'));
    },
  );

  testWidgets(
    'SourceDetail distinguishes error (with Retry) and deleted source instead of spinning forever',
    (tester) async {
      // 1. Error state shows Retry button, not infinite spinner.
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            coreEventSourceProvider.overrideWithValue(const Stream.empty()),
            sourcesProvider.overrideWith(_FakeSourcesError.new),
          ],
          child: LekisLocale(
            locale: const Locale('en'),
            child: MaterialApp(
              theme: lekisDarkTheme(),
              home: const Scaffold(body: SourceDetail(sourceId: 7)),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.byKey(const ValueKey('source-detail.retry')), findsOneWidget);

      // 2. Deleted source (loaded list without sourceId) shows not-found message.
      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            coreEventSourceProvider.overrideWithValue(const Stream.empty()),
            sourcesProvider.overrideWith(() => _FakeSourcesList(const [])),
          ],
          child: LekisLocale(
            locale: const Locale('en'),
            child: MaterialApp(
              theme: lekisDarkTheme(),
              home: const Scaffold(body: SourceDetail(sourceId: 7)),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(
        find.byKey(const ValueKey('source-detail.not-found')),
        findsOneWidget,
      );
    },
  );

  test('PlayerActions.playQueueAt uses playQueueIndex without O(N) scan and restoreQueue uses core.restoreQueue', () async {
    final api = _SpyCoreApi();
    RustLib.initMock(api: api);
    addTearDown(RustLib.dispose);

    final container = ProviderContainer(
      overrides: [
        playbackProvider.overrideWith(
          () => _FakePlayback(
            const PlaybackUiState(
              state: PlaybackStateDto.playing,
              trackId: 100,
              queueIndex: 0,
              queueLength: 879,
              queueVersion: 3,
              shuffle: ShuffleModeDto.random,
            ),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);

    final actions = container.read(playerActionsProvider);
    await actions.playQueueAt(420);
    await Future<void>.delayed(Duration.zero);

    expect(api.jumpedIndices, [420]);
    expect(api.queueItemsCalls, 0);

    actions.restoreQueue([9, 4, 7, 1], startIndex: 2);
    await Future<void>.delayed(Duration.zero);

    expect(api.restoredQueues, hasLength(1));
    expect(api.restoredQueues.single.$1, [9, 4, 7, 1]);
    expect(api.restoredQueues.single.$2, 2);
  });

  testWidgets(
    'mobile QueueList error state exposes a Retry button that recovers',
    (tester) async {
      var shouldFail = true;
      final container = ProviderContainer(
        overrides: [
          playbackProvider.overrideWith(
            () => _FakePlayback(
              const PlaybackUiState(
                state: PlaybackStateDto.playing,
                trackId: 100,
                queueIndex: 0,
                queueLength: 3,
              ),
            ),
          ),
          queueListProvider.overrideWith((ref) {
            final list = PagedList<TrackRowDto>(
              fetch: (offset, limit) async {
                if (shouldFail) throw StateError('boom');
                return [_track(0), _track(1), _track(2)];
              },
              pageSize: 100,
              count: () async => 3,
              initialTotal: 3,
              initialPage: 0,
            );
            ref.onDispose(list.dispose);
            return list;
          }),
          trackArtworkProvider.overrideWith((ref, id) async => null),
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
              home: const Scaffold(body: QueueList()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final retry = find.byKey(const ValueKey('mobile-queue.retry'));
      expect(retry, findsOneWidget);

      shouldFail = false;
      await tester.tap(retry);
      await tester.pumpAndSettle();

      expect(retry, findsNothing);
      expect(find.text(_track(0).title), findsOneWidget);
    },
  );

  testWidgets(
    'CarModePage queue list does not overflow at 200% CJK text scale',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(420, 844);
      addTearDown(tester.view.reset);

      final list = PagedList<TrackRowDto>(
        pageSize: 20,
        count: () async => 5,
        fetch: (offset, limit) async => [
          for (var i = offset; i < (offset + limit).clamp(0, 5); i++) _track(i),
        ],
      );
      addTearDown(list.dispose);

      late _SpyActions spy;
      final container = ProviderContainer(
        overrides: [
          playbackProvider.overrideWith(
            () => _FakePlayback(
              const PlaybackUiState(
                state: PlaybackStateDto.playing,
                trackId: 100,
                queueIndex: 0,
                queueLength: 5,
              ),
            ),
          ),
          positionProvider.overrideWith(_ZeroPosition.new),
          throttledPositionProvider.overrideWith(_ZeroThrottledPosition.new),
          currentTrackProvider.overrideWith((ref) async => null),
          currentArtworkProvider.overrideWith((ref) async => null),
          queueListProvider.overrideWith((ref) => list),
          playerActionsProvider.overrideWith((ref) => spy = _SpyActions(ref)),
          trackArtworkProvider.overrideWith((ref, id) async => null),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: LekisLocale(
            locale: const Locale('zh'),
            child: MediaQuery(
              data: const MediaQueryData(
                size: Size(420, 844),
                textScaler: TextScaler.linear(2.0),
              ),
              child: MaterialApp(
                theme: lekisDarkTheme(),
                home: const CarModePage(),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Open the Queue browse tab in Car Mode.
      await tester.tap(find.byIcon(Icons.format_list_bulleted_rounded).first);
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('car-mode.queue-list')), findsOneWidget);
      expect(spy.contexts, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  test('initExternalAudioOpenHandling reports true when cold-start audio args start playback', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final api = _SpyCoreApi();
    RustLib.initMock(api: api);
    addTearDown(() {
      resetExternalAudioOpenHandlingForTest();
      RustLib.dispose();
    });

    final tempDir = Directory.systemTemp.createTempSync('lekis_open_with_');
    addTearDown(() => tempDir.deleteSync(recursive: true));
    final audioFile = File('${tempDir.path}${Platform.pathSeparator}song.flac')
      ..writeAsBytesSync(const [0, 1, 2, 3]);

    // 1. No external args -> returns false.
    resetExternalAudioOpenHandlingForTest();
    captureLaunchArguments(const []);
    expect(await initExternalAudioOpenHandling(), isFalse);
    expect(api.playedLocalFiles, isEmpty);

    // 2. Cold-start audio file arg -> plays external file and returns true.
    resetExternalAudioOpenHandlingForTest();
    captureLaunchArguments([audioFile.path]);
    expect(await initExternalAudioOpenHandling(), isTrue);
    expect(api.playedLocalFiles, [
      [audioFile.path],
    ]);
  });

  test('PlaybackSessionController.restore(skipRestore: true) keeps session persistence enabled', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final api = _SpyCoreApi();
    RustLib.initMock(api: api);
    addTearDown(RustLib.dispose);

    final container = ProviderContainer(
      overrides: [
        playbackProvider.overrideWith(
          () => _FakePlayback(const PlaybackUiState()),
        ),
      ],
    );
    addTearDown(container.dispose);

    final session = container.read(playbackSessionProvider);
    // Before restore(), saveNow() is gated off so empty engine never overwrites saved session.
    await session.saveNow();
    expect(api.savePlaybackStateCalls, 0);

    // Cold-start Open-With / voice search calls restore(skipRestore: true):
    // skips core.restorePlaybackState() while enabling subsequent saveNow() persistence.
    await session.restore(skipRestore: true);
    expect(api.restorePlaybackStateCalls, 0);

    await session.saveNow();
    expect(api.savePlaybackStateCalls, 1);
  });
}

class _ZeroPosition extends PositionController {
  @override
  int build() => 0;
}

class _ZeroThrottledPosition extends ThrottledPositionController {
  @override
  int build() => 0;
}
