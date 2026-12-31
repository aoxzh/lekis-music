import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/bridge/core_events.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/home/queue_stash_shelf.dart';
import 'package:lekis/src/features/library/library_providers.dart';
import 'package:lekis/src/features/player/playback_session.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/player/queue_stash_providers.dart';
import 'package:lekis/src/features/player/queue_stash_sheet.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/rust/frb_generated.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

class _StaticPlayback extends PlaybackController {
  _StaticPlayback(this._initial);

  final PlaybackUiState _initial;

  @override
  PlaybackUiState build() => _initial;
}

class _ZeroPosition extends PositionController {
  @override
  int build() => 0;
}

class _ZeroThrottledPosition extends ThrottledPositionController {
  @override
  int build() => 0;
}

class _SpyPlaybackSessionCoreApi implements RustLibApi {
  _SpyPlaybackSessionCoreApi({this.onRestore, this.onSave});

  final Future<bool> Function()? onRestore;
  final Future<void> Function()? onSave;

  int restoreCalls = 0;
  int saveCalls = 0;

  @override
  Future<bool> crateApiCorePlaybackRestorePlaybackState() async {
    restoreCalls++;
    return await onRestore?.call() ?? true;
  }

  @override
  Future<void> crateApiCorePlaybackSavePlaybackState() async {
    saveCalls++;
    await onSave?.call();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _TestQueueStashGateway extends QueueStashGateway {
  _TestQueueStashGateway({List<QueueStashSummaryDto>? stashes, this.activeId})
    : stashes = List.of(stashes ?? const []);

  final List<QueueStashSummaryDto> stashes;
  int? activeId;
  bool throwOnActiveId = false;
  int listCalls = 0;
  final savedCalls = <(String name, int? overwriteId)>[];

  @override
  int? activeQueueStashId() {
    if (throwOnActiveId) {
      throw StateError('core not initialized');
    }
    return activeId;
  }

  @override
  Future<List<QueueStashSummaryDto>> listQueueStashes() async {
    listCalls++;
    return List.of(stashes);
  }

  @override
  Future<QueueStashSummaryDto> stashCurrentQueue({
    required String name,
    int? overwriteId,
  }) async {
    savedCalls.add((name, overwriteId));
    final created = _stash(id: 99, name: name, isActive: true);
    stashes.insert(0, created);
    activeId = created.id;
    return created;
  }
}

QueueStashSummaryDto _stash({
  required int id,
  required String name,
  bool isActive = false,
  int currentIndex = 1,
  int positionMs = 42000,
}) => QueueStashSummaryDto(
  id: id,
  name: name,
  trackCount: 8,
  currentIndex: currentIndex,
  positionMs: BigInt.from(positionMs),
  shuffle: ShuffleModeDto.off,
  repeat: RepeatModeDto.off,
  currentTrackId: 10,
  currentTrackTitle: 'Nocturne',
  currentTrackArtist: 'Luna Trio',
  currentTrackDurationMs: BigInt.from(240000),
  currentArtworkId: null,
  currentTrackIsLocal: true,
  isActive: isActive,
  createdAt: 1700000000000,
  updatedAt: 1700000005000,
);

final _sampleTrack = TrackDto(
  id: 10,
  uid: 'uid-10',
  title: 'Nocturne',
  artists: const ['Luna Trio'],
  albumId: 2,
  albumTitle: 'Midnight Echoes',
  durationMs: BigInt.from(240000),
  genres: const ['Ambient'],
  qualityBadge: 'FLAC',
  loved: false,
  playCount: 1,
  isLocal: true,
);

void main() {
  group('Queue stash detach badge consistency', () {
    testWidgets(
      'QueueStashSheet clears Active badge immediately when activeQueueStashIdProvider is null despite stale DTO isActive == true',
      (tester) async {
        final staleActive = _stash(id: 1, name: 'Late Night', isActive: true);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              coreEventSourceProvider.overrideWithValue(const Stream.empty()),
              playbackProvider.overrideWith(
                () => _StaticPlayback(const PlaybackUiState(queueLength: 4)),
              ),
              queueStashesProvider.overrideWith((_) async => [staleActive]),
              activeQueueStashIdProvider.overrideWithValue(null),
              trackArtworkProvider.overrideWith((_, _) async => null),
            ],
            child: LekisLocale(
              locale: const Locale('en'),
              child: MaterialApp(
                theme: lekisDarkTheme(),
                home: const Scaffold(body: QueueStashSheet()),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Late Night'), findsOneWidget);
        expect(find.text('Active'), findsNothing);
        expect(find.byIcon(Icons.graphic_eq_rounded), findsNothing);
        expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'QueueStashShelf clears active indicator immediately when activeQueueStashIdProvider is null despite stale DTO isActive == true',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 600);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final staleActive = _stash(id: 1, name: 'Morning Mix', isActive: true);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              coreEventSourceProvider.overrideWithValue(const Stream.empty()),
              queueStashesProvider.overrideWith((_) async => [staleActive]),
              activeQueueStashIdProvider.overrideWithValue(null),
              trackArtworkProvider.overrideWith((_, _) async => null),
            ],
            child: LekisLocale(
              locale: const Locale('en'),
              child: MaterialApp(
                theme: lekisDarkTheme(),
                home: const Scaffold(body: QueueStashShelf()),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Morning Mix'), findsOneWidget);
        expect(find.byIcon(Icons.graphic_eq_rounded), findsNothing);
        expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('QueueStashBar bookmark quick-save & name limit', () {
    testWidgets(
      'bookmark button opens save dialog directly when unbound with non-empty queue and enforces maxLength 120',
      (tester) async {
        final gateway = _TestQueueStashGateway(
          stashes: [_stash(id: 1, name: 'Existing Session')],
          activeId: null,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              coreEventSourceProvider.overrideWithValue(const Stream.empty()),
              playbackProvider.overrideWith(
                () => _StaticPlayback(
                  const PlaybackUiState(
                    state: PlaybackStateDto.playing,
                    trackId: 10,
                    queueLength: 5,
                    queueIndex: 0,
                  ),
                ),
              ),
              currentTrackProvider.overrideWith((_) async => _sampleTrack),
              queueStashGatewayProvider.overrideWithValue(gateway),
            ],
            child: LekisLocale(
              locale: const Locale('en'),
              child: MaterialApp(
                theme: lekisDarkTheme(),
                home: const Scaffold(
                  body: SizedBox(width: 320, child: QueueStashBar()),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('queue-stash.bar-save')));
        await tester.pumpAndSettle();

        // Opened save dialog directly, NOT QueueStashSheet.
        expect(find.byKey(const ValueKey('queue-stash.sheet')), findsNothing);
        expect(
          find.byKey(const ValueKey('queue-stash.name-dialog.confirm')),
          findsOneWidget,
        );

        final field = tester.widget<TextField>(find.byType(TextField));
        expect(field.maxLength, maxQueueStashNameChars);
        expect(field.controller?.text, 'Midnight Echoes');

        await tester.tap(
          find.byKey(const ValueKey('queue-stash.name-dialog.confirm')),
        );
        await tester.pumpAndSettle();
        expect(gateway.savedCalls, [('Midnight Echoes', null)]);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'bookmark button opens QueueStashSheet when already bound to an active stash',
      (tester) async {
        final boundGateway = _TestQueueStashGateway(
          stashes: [_stash(id: 1, name: 'Bound Session', isActive: true)],
          activeId: 1,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              coreEventSourceProvider.overrideWithValue(const Stream.empty()),
              playbackProvider.overrideWith(
                () => _StaticPlayback(const PlaybackUiState(queueLength: 4)),
              ),
              trackArtworkProvider.overrideWith((_, _) async => null),
              queueStashGatewayProvider.overrideWithValue(boundGateway),
            ],
            child: LekisLocale(
              locale: const Locale('en'),
              child: MaterialApp(
                theme: lekisDarkTheme(),
                home: const Scaffold(
                  body: SizedBox(width: 320, child: QueueStashBar()),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('queue-stash.bar-save')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('queue-stash.sheet')), findsOneWidget);
        expect(
          find.byKey(const ValueKey('queue-stash.name-dialog.confirm')),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'bookmark button opens QueueStashSheet when unbound with an empty queue',
      (tester) async {
        final emptyQueueGateway = _TestQueueStashGateway(
          stashes: [_stash(id: 1, name: 'Saved Session')],
          activeId: null,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              coreEventSourceProvider.overrideWithValue(const Stream.empty()),
              playbackProvider.overrideWith(
                () => _StaticPlayback(const PlaybackUiState(queueLength: 0)),
              ),
              trackArtworkProvider.overrideWith((_, _) async => null),
              queueStashGatewayProvider.overrideWithValue(emptyQueueGateway),
            ],
            child: LekisLocale(
              locale: const Locale('en'),
              child: MaterialApp(
                theme: lekisDarkTheme(),
                home: const Scaffold(
                  body: SizedBox(width: 320, child: QueueStashBar()),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('queue-stash.bar-save')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('queue-stash.sheet')), findsOneWidget);
        expect(
          find.byKey(const ValueKey('queue-stash.name-dialog.confirm')),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'askQueueStashName clamps overlong initial values to 120 chars',
      (tester) async {
        String? submitted;
        final overlong = 'A' * 150;

        await tester.pumpWidget(
          LekisLocale(
            locale: const Locale('en'),
            child: MaterialApp(
              theme: lekisDarkTheme(),
              home: Builder(
                builder: (context) => Scaffold(
                  body: Center(
                    child: FilledButton(
                      onPressed: () async {
                        submitted = await askQueueStashName(
                          context,
                          title: 'Save Queue',
                          initial: overlong,
                        );
                      },
                      child: const Text('Open'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        final field = tester.widget<TextField>(find.byType(TextField));
        expect(field.maxLength, maxQueueStashNameChars);
        expect(field.controller?.text.length, maxQueueStashNameChars);

        await tester.tap(
          find.byKey(const ValueKey('queue-stash.name-dialog.confirm')),
        );
        await tester.pumpAndSettle();
        expect(submitted?.length, maxQueueStashNameChars);
      },
    );
  });

  group('PlaybackSessionController queue stash revision sync', () {
    test('saveNow bumps queueStashesRevisionProvider only when an active stash is bound and save succeeds', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      var shouldFailSave = false;
      final api = _SpyPlaybackSessionCoreApi(
        onSave: () async {
          if (shouldFailSave) throw StateError('save failed');
        },
      );
      RustLib.initMock(api: api);
      addTearDown(RustLib.dispose);

      final gateway = _TestQueueStashGateway(
        stashes: [_stash(id: 7, name: 'Focus', isActive: false)],
        activeId: null,
      );
      final container = ProviderContainer(
        overrides: [
          coreEventSourceProvider.overrideWithValue(const Stream.empty()),
          playbackProvider.overrideWith(
            () => _StaticPlayback(const PlaybackUiState()),
          ),
          positionProvider.overrideWith(_ZeroPosition.new),
          throttledPositionProvider.overrideWith(_ZeroThrottledPosition.new),
          queueStashGatewayProvider.overrideWithValue(gateway),
        ],
      );
      addTearDown(container.dispose);

      final session = container.read(playbackSessionProvider);
      await session.restore(skipRestore: true);
      await container.read(queueStashesProvider.future);
      expect(gateway.listCalls, 1);

      // Unbound queue: saveNow persists playback state without bumping stash revision.
      await session.saveNow();
      expect(api.saveCalls, 1);
      expect(container.read(queueStashesRevisionProvider), 0);

      // Bind an active stash and refresh provider so activeQueueStashIdProvider sees id 7.
      gateway.activeId = 7;
      container.invalidate(activeQueueStashIdProvider);
      expect(container.read(activeQueueStashIdProvider), 7);

      // Bound queue: saveNow bumps revision and refreshes queueStashesProvider.
      await session.saveNow();
      expect(api.saveCalls, 2);
      expect(container.read(queueStashesRevisionProvider), 1);
      await container.read(queueStashesProvider.future);
      expect(gateway.listCalls, 2);

      // Failed save does not bump revision.
      shouldFailSave = true;
      await session.saveNow();
      expect(api.saveCalls, 3);
      expect(container.read(queueStashesRevisionProvider), 1);

      // Uninitialized-core error in gateway is handled gracefully.
      shouldFailSave = false;
      gateway.throwOnActiveId = true;
      container.invalidate(activeQueueStashIdProvider);
      await session.saveNow();
      expect(api.saveCalls, 4);
    });

    test('restore bumps queueStashesRevisionProvider when restorePlaybackState returns true even if queueVersion stays 0', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final gateway = _TestQueueStashGateway(
        stashes: [_stash(id: 42, name: 'Commute')],
        activeId: null,
      );
      final api = _SpyPlaybackSessionCoreApi(
        onRestore: () async {
          gateway.activeId = 42;
          return true;
        },
      );
      RustLib.initMock(api: api);
      addTearDown(RustLib.dispose);

      final container = ProviderContainer(
        overrides: [
          coreEventSourceProvider.overrideWithValue(const Stream.empty()),
          playbackProvider.overrideWith(
            () => _StaticPlayback(const PlaybackUiState(queueVersion: 0)),
          ),
          positionProvider.overrideWith(_ZeroPosition.new),
          throttledPositionProvider.overrideWith(_ZeroThrottledPosition.new),
          queueStashGatewayProvider.overrideWithValue(gateway),
        ],
      );
      addTearDown(container.dispose);

      // Cold start reads before restore completes.
      expect(container.read(activeQueueStashIdProvider), isNull);
      expect(container.read(queueStashesRevisionProvider), 0);
      await container.read(queueStashesProvider.future);
      expect(gateway.listCalls, 1);

      final session = container.read(playbackSessionProvider);
      await session.restore();

      expect(api.restoreCalls, 1);
      expect(container.read(playbackProvider).queueVersion, 0);
      expect(container.read(queueStashesRevisionProvider), 1);
      expect(container.read(activeQueueStashIdProvider), 42);
      await container.read(queueStashesProvider.future);
      expect(gateway.listCalls, 2);
    });

    test('restore does not bump queueStashesRevisionProvider when restorePlaybackState returns false', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final gateway = _TestQueueStashGateway(activeId: null);
      final api = _SpyPlaybackSessionCoreApi(onRestore: () async => false);
      RustLib.initMock(api: api);
      addTearDown(RustLib.dispose);

      final container = ProviderContainer(
        overrides: [
          coreEventSourceProvider.overrideWithValue(const Stream.empty()),
          playbackProvider.overrideWith(
            () => _StaticPlayback(const PlaybackUiState()),
          ),
          positionProvider.overrideWith(_ZeroPosition.new),
          throttledPositionProvider.overrideWith(_ZeroThrottledPosition.new),
          queueStashGatewayProvider.overrideWithValue(gateway),
        ],
      );
      addTearDown(container.dispose);

      final session = container.read(playbackSessionProvider);
      await session.restore();

      expect(api.restoreCalls, 1);
      expect(container.read(queueStashesRevisionProvider), 0);
    });
  });
}
