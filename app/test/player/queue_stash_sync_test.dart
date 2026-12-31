import 'dart:async';

import 'package:flutter/gestures.dart';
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
import 'package:lekis/src/l10n/generated/app_localizations_en.dart';
import 'package:lekis/src/l10n/generated/app_localizations_ja.dart';
import 'package:lekis/src/l10n/generated/app_localizations_zh.dart';
import 'package:lekis/src/rust/api/error.dart';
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
  _TestQueueStashGateway({
    List<QueueStashSummaryDto>? stashes,
    this.activeId,
    this.onSwitch,
  }) : stashes = List.of(stashes ?? const []);

  final List<QueueStashSummaryDto> stashes;
  int? activeId;
  bool throwOnActiveId = false;
  int listCalls = 0;
  final savedCalls = <(String name, int? overwriteId)>[];
  final switchCalls = <(int id, bool autoPlay, String? stashCurrentAs)>[];
  final Future<SwitchQueueStashResultDto> Function(
    int id,
    bool autoPlay,
    String? stashCurrentAs,
  )?
  onSwitch;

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

  @override
  Future<SwitchQueueStashResultDto> switchQueueStash({
    required int id,
    required bool autoPlay,
    String? stashCurrentAs,
  }) async {
    switchCalls.add((id, autoPlay, stashCurrentAs));
    final handler = onSwitch;
    if (handler != null) {
      return handler(id, autoPlay, stashCurrentAs);
    }
    final target = stashes.firstWhere((s) => s.id == id);
    final wasUnsaved = activeId == null;
    activeId = id;
    return SwitchQueueStashResultDto(
      stash: target,
      droppedMissingTracks: 0,
      hasPreviousUnsaved: wasUnsaved,
    );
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

  group('Queue stash double-tap re-entrancy guard', () {
    testWidgets(
      'double-tapping a QueueStashShelf card ignores duplicate switch and preserves Save previous SnackBar',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 600);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final switchCompleter = Completer<SwitchQueueStashResultDto>();
        final stashA = _stash(id: 1, name: 'Focus Jazz');
        final stashB = _stash(id: 2, name: 'Morning Run');
        final gateway = _TestQueueStashGateway(
          stashes: [stashA, stashB],
          activeId: null,
          onSwitch: (id, autoPlay, stashCurrentAs) => switchCompleter.future,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              coreEventSourceProvider.overrideWithValue(const Stream.empty()),
              playbackProvider.overrideWith(
                () => _StaticPlayback(const PlaybackUiState(queueLength: 5)),
              ),
              trackArtworkProvider.overrideWith((_, _) async => null),
              queueStashGatewayProvider.overrideWithValue(gateway),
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

        final card2 = find.byKey(const ValueKey('home.queue-stash.card-2'));
        await tester.tap(card2);
        await tester.pump();

        // Second tap on card 2 (and tap on card 1) while switch is in flight must be ignored.
        await tester.tap(card2, warnIfMissed: false);
        await tester.tap(
          find.byKey(const ValueKey('home.queue-stash.card-1')),
          warnIfMissed: false,
        );
        await tester.pump();

        expect(gateway.switchCalls, [(2, true, null)]);

        gateway.activeId = 2;
        switchCompleter.complete(
          SwitchQueueStashResultDto(
            stash: stashB,
            droppedMissingTracks: 0,
            hasPreviousUnsaved: true,
          ),
        );
        await tester.pumpAndSettle();

        expect(gateway.switchCalls, [(2, true, null)]);
        expect(find.text('Switched to "Morning Run"'), findsOneWidget);
        expect(find.text('Save previous'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'double-tapping a QueueStashSheet item ignores duplicate switch and preserves Save previous SnackBar',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final switchCompleter = Completer<SwitchQueueStashResultDto>();
        final stash = _stash(id: 5, name: 'Night Drive');
        final gateway = _TestQueueStashGateway(
          stashes: [stash],
          activeId: null,
          onSwitch: (id, autoPlay, stashCurrentAs) => switchCompleter.future,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              coreEventSourceProvider.overrideWithValue(const Stream.empty()),
              playbackProvider.overrideWith(
                () => _StaticPlayback(const PlaybackUiState(queueLength: 5)),
              ),
              trackArtworkProvider.overrideWith((_, _) async => null),
              queueStashGatewayProvider.overrideWithValue(gateway),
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

        final playButton = find.byKey(
          const ValueKey('queue-stash.sheet.play-5'),
        );
        await tester.tap(playButton);
        await tester.pump();
        await tester.tap(playButton, warnIfMissed: false);
        await tester.tap(
          find.byKey(const ValueKey('queue-stash.sheet.item-5')),
          warnIfMissed: false,
        );
        await tester.pump();

        expect(gateway.switchCalls, [(5, true, null)]);

        gateway.activeId = 5;
        switchCompleter.complete(
          SwitchQueueStashResultDto(
            stash: stash,
            droppedMissingTracks: 0,
            hasPreviousUnsaved: true,
          ),
        );
        await tester.pumpAndSettle();

        expect(gateway.switchCalls, [(5, true, null)]);
        expect(find.text('Switched to "Night Drive"'), findsOneWidget);
        expect(find.text('Save previous'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'switchTo resets isSwitching and queueStashSwitchingIdProvider on gateway error and unmounted context',
      (tester) async {
        final stashA = _stash(id: 1, name: 'Focus Jazz');
        final stashB = _stash(id: 2, name: 'Morning Run');
        var failNext = true;
        final gateway = _TestQueueStashGateway(
          stashes: [stashA, stashB],
          activeId: null,
          onSwitch: (id, autoPlay, stashCurrentAs) async {
            if (failNext) {
              throw const CoreError(
                kind: ErrorKind.notFound,
                detail: 'queue stash 1 not found',
              );
            }
            final target = id == 1 ? stashA : stashB;
            return SwitchQueueStashResultDto(
              stash: target,
              droppedMissingTracks: 0,
              hasPreviousUnsaved: false,
            );
          },
        );

        final container = ProviderContainer(
          overrides: [
            coreEventSourceProvider.overrideWithValue(const Stream.empty()),
            playbackProvider.overrideWith(
              () => _StaticPlayback(const PlaybackUiState(queueLength: 5)),
            ),
            queueStashGatewayProvider.overrideWithValue(gateway),
          ],
        );
        addTearDown(container.dispose);

        BuildContext? capturedContext;
        final showChild = ValueNotifier<bool>(true);
        addTearDown(showChild.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: LekisLocale(
              locale: const Locale('en'),
              child: MaterialApp(
                theme: lekisDarkTheme(),
                home: Scaffold(
                  body: ValueListenableBuilder<bool>(
                    valueListenable: showChild,
                    builder: (_, visible, _) => visible
                        ? Builder(
                            builder: (ctx) {
                              capturedContext = ctx;
                              return const SizedBox.shrink();
                            },
                          )
                        : const SizedBox.shrink(),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final actions = container.read(queueStashActionsProvider);

        // 1. Gateway error unwinds _switching and queueStashSwitchingIdProvider.
        final errRes = await actions.switchTo(
          capturedContext!,
          stashA,
          autoPlay: true,
        );
        await tester.pumpAndSettle();
        expect(errRes, isNull);
        expect(actions.isSwitching, isFalse);
        expect(container.read(queueStashSwitchingIdProvider), isNull);
        expect(
          find.text(AppLocalizationsEn().queueStashErrNotFound),
          findsOneWidget,
        );

        // 2. Unmounted context returns null cleanly without deadlocking.
        final staleContext = capturedContext!;
        showChild.value = false;
        await tester.pump();
        expect(staleContext.mounted, isFalse);

        failNext = false;
        final unmountedRes = await actions.switchTo(
          staleContext,
          stashB,
          autoPlay: true,
        );
        expect(unmountedRes, isNull);
        expect(actions.isSwitching, isFalse);
        expect(container.read(queueStashSwitchingIdProvider), isNull);
        expect(gateway.switchCalls, [(1, true, null)]);

        // 3. Subsequent switch with a mounted context still succeeds cleanly.
        showChild.value = true;
        await tester.pump();
        final okRes = await actions.switchTo(
          capturedContext!,
          stashB,
          autoPlay: true,
        );
        await tester.pumpAndSettle();
        expect(okRes?.stash.id, 2);
        expect(actions.isSwitching, isFalse);
        expect(container.read(queueStashSwitchingIdProvider), isNull);
        expect(gateway.switchCalls, [(1, true, null), (2, true, null)]);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'unmounting QueueStashShelf or QueueStashSheet while context menu is open does not throw or deadlock switch state',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final stash = _stash(id: 7, name: 'Late Night');
        final gateway = _TestQueueStashGateway(
          stashes: [stash],
          activeId: null,
        );
        final container = ProviderContainer(
          overrides: [
            coreEventSourceProvider.overrideWithValue(const Stream.empty()),
            playbackProvider.overrideWith(
              () => _StaticPlayback(const PlaybackUiState(queueLength: 5)),
            ),
            trackArtworkProvider.overrideWith((_, _) async => null),
            queueStashGatewayProvider.overrideWithValue(gateway),
          ],
        );
        addTearDown(container.dispose);

        for (final useSheet in [false, true]) {
          for (final usePointerMenu in [false, true]) {
            final showWidget = ValueNotifier<bool>(true);
            addTearDown(showWidget.dispose);

            await tester.pumpWidget(
              UncontrolledProviderScope(
                container: container,
                child: LekisLocale(
                  locale: const Locale('en'),
                  child: MaterialApp(
                    theme: lekisDarkTheme(),
                    home: Scaffold(
                      body: ValueListenableBuilder<bool>(
                        valueListenable: showWidget,
                        builder: (_, visible, _) => visible
                            ? (useSheet
                                  ? const QueueStashSheet()
                                  : const QueueStashShelf())
                            : const SizedBox.shrink(),
                      ),
                    ),
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();

            final target = find.byKey(
              ValueKey(
                useSheet
                    ? 'queue-stash.sheet.item-7'
                    : 'home.queue-stash.card-7',
              ),
            );
            if (usePointerMenu) {
              await tester.tap(target, buttons: kSecondaryMouseButton);
            } else {
              await tester.longPress(target);
            }
            await tester.pumpAndSettle();
            expect(find.text('Resume'), findsOneWidget);

            // Unmount the underlying shelf/sheet while the menu is still open.
            showWidget.value = false;
            await tester.pump();

            await tester.tap(find.text('Resume'));
            await tester.pumpAndSettle();

            expect(tester.takeException(), isNull);
            expect(
              container.read(queueStashActionsProvider).isSwitching,
              isFalse,
            );
            expect(container.read(queueStashSwitchingIdProvider), isNull);
            expect(gateway.switchCalls, isEmpty);
          }
        }
      },
    );
  });

  group('Queue stash dialog pre-selection', () {
    testWidgets('save and rename dialogs initially select all suggested text', (
      tester,
    ) async {
      final existing = _stash(id: 1, name: 'Road Trip');
      final gateway = _TestQueueStashGateway(
        stashes: [existing],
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
            trackArtworkProvider.overrideWith((_, _) async => null),
            queueStashGatewayProvider.overrideWithValue(gateway),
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

      // 1. Save dialog selects all suggested album title text.
      await tester.tap(
        find.byKey(const ValueKey('queue-stash.sheet.save-current')),
      );
      await tester.pumpAndSettle();

      final saveField = tester.widget<TextField>(find.byType(TextField));
      expect(saveField.controller?.text, 'Midnight Echoes');
      expect(
        saveField.controller?.selection,
        const TextSelection(
          baseOffset: 0,
          extentOffset: 'Midnight Echoes'.length,
        ),
      );

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      // 2. Rename dialog selects all existing stash name text.
      await tester.tap(find.byKey(const ValueKey('queue-stash.sheet.more-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rename'));
      await tester.pumpAndSettle();

      final renameField = tester.widget<TextField>(find.byType(TextField));
      expect(renameField.controller?.text, 'Road Trip');
      expect(
        renameField.controller?.selection,
        const TextSelection(baseOffset: 0, extentOffset: 'Road Trip'.length),
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('Localized queue stash error formatting', () {
    test(
      'maps CoreError kinds and known queue stash details across all 4 locales',
      () {
        final locales = {
          'en': AppLocalizationsEn(),
          'ja': AppLocalizationsJa(),
          'zh': AppLocalizationsZh(),
          'zh_TW': AppLocalizationsZhTw(),
        };

        const allRemovedError = CoreError(
          kind: ErrorKind.invalidArgument,
          detail: '该队列暂存中的曲目已全部从资料库移除，无法恢复',
        );
        const spatialError = CoreError(
          kind: ErrorKind.invalidArgument,
          detail: 'spatial_member_active: leave the spatial soundfield before playing locally',
        );
        const notFoundError = CoreError(
          kind: ErrorKind.notFound,
          detail: 'queue stash 42 not found',
        );
        const noPrevError = CoreError(
          kind: ErrorKind.notFound,
          detail: '没有可补存的上一次临时队列',
        );
        const limitError = CoreError(
          kind: ErrorKind.invalidArgument,
          detail: '已达到队列暂存上限（最多 100 条），请先清理旧暂存',
        );
        const emptyQueueError = CoreError(
          kind: ErrorKind.invalidArgument,
          detail: '当前播放队列为空，无法暂存',
        );
        const nameTooLongError = CoreError(
          kind: ErrorKind.invalidArgument,
          detail: '队列暂存名称不能超过 120 个字符',
        );
        const unsupportedError = CoreError(
          kind: ErrorKind.unsupported,
          detail: '临时播放条目不支持暂存为队列会话',
        );
        const dbError = CoreError(
          kind: ErrorKind.database,
          detail: 'raw sqlite detail',
        );
        final unknownError = StateError('raw dart exception');

        for (final entry in locales.entries) {
          final code = entry.key;
          final arb = entry.value;

          expect(
            formatQueueStashError(allRemovedError, arb),
            arb.queueStashErrAllTracksRemoved,
            reason: code,
          );
          expect(
            formatQueueStashError(spatialError, arb),
            arb.queueStashErrSpatialMemberActive,
            reason: code,
          );
          expect(
            formatQueueStashError(notFoundError, arb),
            arb.queueStashErrNotFound,
            reason: code,
          );
          expect(
            formatQueueStashError(noPrevError, arb),
            arb.queueStashErrNoPreviousQueue,
            reason: code,
          );
          expect(
            formatQueueStashError(limitError, arb),
            arb.queueStashErrLimitReached(maxQueueStashes),
            reason: code,
          );
          expect(
            formatQueueStashError(emptyQueueError, arb),
            arb.queueStashCurrentQueueEmpty,
            reason: code,
          );
          expect(
            formatQueueStashError(nameTooLongError, arb),
            arb.queueStashErrNameTooLong(maxQueueStashNameChars),
            reason: code,
          );
          expect(
            formatQueueStashError(unsupportedError, arb),
            arb.queueStashUnsupportedTracks,
            reason: code,
          );
          expect(
            formatQueueStashError(dbError, arb),
            arb.queueStashActionFailed(arb.sourcesErrDatabase),
            reason: code,
          );
          expect(
            formatQueueStashError(unknownError, arb),
            arb.queueStashActionFailed(arb.sourcesErrUnknown),
            reason: code,
          );

          // Raw Rust/Dart diagnostic strings must never leak into user UI text.
          for (final err in [
            allRemovedError,
            spatialError,
            notFoundError,
            noPrevError,
            dbError,
            unknownError,
          ]) {
            final formatted = formatQueueStashError(err, arb);
            expect(formatted, isNot(contains('spatial_member_active')));
            expect(formatted, isNot(contains('queue stash 42')));
            expect(formatted, isNot(contains('raw sqlite detail')));
            expect(formatted, isNot(contains('raw dart exception')));
            if (code != 'zh') {
              expect(formatted, isNot(contains('资料库')));
              expect(formatted, isNot(contains('没有可补存')));
            }
          }
        }
      },
    );
  });
}
