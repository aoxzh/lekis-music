import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/command_palette/command_palette.dart';
import 'package:lekis/src/features/downloads/downloads_providers.dart';
import 'package:lekis/src/features/library/folder_tree_state.dart';
import 'package:lekis/src/features/library/library_providers.dart';
import 'package:lekis/src/features/library/local_file_actions.dart';
import 'package:lekis/src/features/library/widgets/paged_track_list.dart';
import 'package:lekis/src/features/now_playing/now_playing_library_actions.dart';
import 'package:lekis/src/features/now_playing/now_playing_providers.dart';
import 'package:lekis/src/features/now_playing/signal_path_credits_sheet.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/player/queue_history_list.dart';
import 'package:lekis/src/features/player/queue_panel.dart';
import 'package:lekis/src/features/player/queue_view.dart';
import 'package:lekis/src/features/sources/sources_providers.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/l10n/generated/app_localizations.dart';
import 'package:lekis/src/rust/frb_generated.dart';
import 'package:lekis/src/shell/destinations.dart';
import 'package:lekis/src/shell/navigation_state.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

class _FakeLocalFileGateway implements LocalFileGateway {
  _FakeLocalFileGateway({
    this.canReveal = true,
    this.canDeleteLocalFiles = true,
    this.isWindows = true,
    Map<int, LocalTrackFileInfoDto?>? infos,
    Map<int, List<TrackSourceInfoDto>>? sources,
    this.folderPaths = const {},
  }) : infos = infos ?? {},
       sources = sources ?? {};

  @override
  final bool canReveal;
  @override
  final bool canDeleteLocalFiles;
  @override
  final bool isWindows;
  @override
  bool isMacOS = false;

  final Map<int, LocalTrackFileInfoDto?> infos;
  final Map<int, List<TrackSourceInfoDto>> sources;
  final Map<(int, String), String?> folderPaths;
  bool revealResult = true;

  final revealedFiles = <String>[];
  final revealedDirs = <String>[];
  final deletedCalls = <({int trackId, bool moveToTrash})>[];

  @override
  Future<LocalTrackFileInfoDto?> trackLocalFileInfo(int trackId) async =>
      infos[trackId];

  @override
  Future<DeleteLocalTrackResultDto> deleteLocalTrackFile({
    required int trackId,
    required bool moveToTrash,
  }) async {
    deletedCalls.add((trackId: trackId, moveToTrash: moveToTrash));
    final hook = onDeleteLocalTrackFile;
    if (hook != null) {
      await hook();
    }
    final path = infos[trackId]?.absolutePath ?? '';
    return DeleteLocalTrackResultDto(
      deletedPath: path,
      trashed: moveToTrash && canReveal,
      trackRemoved: (infos[trackId]?.otherSourceCount ?? 0) == 0,
      queueEvicted: true,
    );
  }

  Future<void> Function()? onDeleteLocalTrackFile;

  @override
  Future<String?> sourceLocalFolderPath({
    required int sourceId,
    required String relativePath,
  }) async => folderPaths[(sourceId, relativePath)];

  @override
  Future<List<TrackSourceInfoDto>> trackSources(int trackId) async =>
      sources[trackId] ?? const [];

  @override
  Future<bool> revealFile(String path) async {
    revealedFiles.add(path);
    return revealResult;
  }

  @override
  Future<bool> revealDirectory(String path) async {
    revealedDirs.add(path);
    return revealResult;
  }
}

class _StubPlayback extends PlaybackController {
  _StubPlayback([this.initial = const PlaybackUiState()]);
  final PlaybackUiState initial;

  @override
  PlaybackUiState build() => initial;
}

class _StaticSources extends SourcesNotifier {
  _StaticSources(this.items);
  final List<SourceConfigDto> items;

  @override
  Future<List<SourceConfigDto>> build() async => items;
}

TrackRowDto _track(int id, {String title = 'Track', bool isLocal = true}) =>
    TrackRowDto(
      id: id,
      title: title,
      artistLine: 'Artist $id',
      albumTitle: 'Album $id',
      durationMs: BigInt.from(200000),
      loved: false,
      isLocal: isLocal,
    );

LocalTrackFileInfoDto _localInfo(
  int sourceId, {
  String relativePath = 'Artist/Album/01.flac',
  String absolutePath = r'D:\Music\Artist\Album\01.flac',
  int sizeBytes = 25 * 1024 * 1024,
  String? format = 'flac',
  bool existsOnDisk = true,
  int sharedTrackCount = 1,
  bool isCue = false,
  int otherSourceCount = 0,
  bool canDeleteFile = true,
  String? deleteBlockedReason,
}) => LocalTrackFileInfoDto(
  sourceId: sourceId,
  relativePath: relativePath,
  absolutePath: absolutePath,
  sizeBytes: BigInt.from(sizeBytes),
  format: format,
  existsOnDisk: existsOnDisk,
  sharedTrackCount: sharedTrackCount,
  isCue: isCue,
  otherSourceCount: otherSourceCount,
  canDeleteFile: canDeleteFile,
  deleteBlockedReason: deleteBlockedReason,
);

Widget _harness({
  required _FakeLocalFileGateway gateway,
  required Widget Function(BuildContext, WidgetRef) builder,
  PlaybackUiState playback = const PlaybackUiState(),
  List<SourceConfigDto> sources = const [],
  List<TrackRowDto> queueRows = const [],
  List<TrackRowDto> historyRows = const [],
  Locale? locale,
}) {
  final paged = PagedList<TrackRowDto>(
    pageSize: 20,
    count: () async => queueRows.length,
    fetch: (offset, limit) async => queueRows.skip(offset).take(limit).toList(),
  );
  final effectiveLocale = locale ?? const Locale('en');
  return ProviderScope(
    key: UniqueKey(),
    overrides: [
      localFileGatewayProvider.overrideWithValue(gateway),
      playbackProvider.overrideWith(() => _StubPlayback(playback)),
      sourcesProvider.overrideWith(() => _StaticSources(sources)),
      downloadStateProvider.overrideWith((ref, id) => null),
      downloadProgressProvider.overrideWith((ref, id) => null),
      trackArtworkProvider.overrideWith((ref, id) async => null),
      queueHistoryProvider.overrideWith((ref) async => historyRows),
      queuePreviewProvider.overrideWith((ref) async => queueRows),
      queueListProvider.overrideWith((ref) {
        ref.onDispose(paged.dispose);
        return paged;
      }),
      currentTrackProvider.overrideWith((ref) async => null),
    ],
    child: LekisLocale(
      locale: effectiveLocale,
      child: MaterialApp(
        locale: effectiveLocale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: lekisDarkTheme(),
        home: Scaffold(
          body: Consumer(builder: (ctx, ref, _) => builder(ctx, ref)),
        ),
      ),
    ),
  );
}

void main() {
  test('parentVfsFolderPath normalizes slashes and root files', () {
    expect(parentVfsFolderPath('track.flac'), '');
    expect(parentVfsFolderPath('/Artist/Album/01.flac'), 'Artist/Album');
    expect(parentVfsFolderPath(r'Artist\Album\01.flac'), 'Artist/Album');
  });

  testWidgets('revealLocalTrack reveals existing file and reports missing', (
    tester,
  ) async {
    final gateway = _FakeLocalFileGateway(
      infos: {
        1: _localInfo(10, absolutePath: r'D:\Music\One.flac'),
        2: _localInfo(10, existsOnDisk: false),
      },
    );
    await tester.pumpWidget(
      _harness(
        gateway: gateway,
        locale: const Locale('en'),
        builder: (context, ref) => Column(
          children: [
            ElevatedButton(
              onPressed: () => revealLocalTrack(context, ref, 1),
              child: const Text('Reveal 1'),
            ),
            ElevatedButton(
              onPressed: () => revealLocalTrack(context, ref, 2),
              child: const Text('Reveal 2'),
            ),
          ],
        ),
      ),
    );

    await tester.tap(find.text('Reveal 1'));
    await tester.pumpAndSettle();
    expect(gateway.revealedFiles, [r'D:\Music\One.flac']);

    await tester.tap(find.text('Reveal 2'));
    await tester.pumpAndSettle();
    expect(find.text('File not found on disk'), findsOneWidget);
  });

  testWidgets('revealLocalFolder reveals directory path', (tester) async {
    final gateway = _FakeLocalFileGateway(
      folderPaths: {(10, 'Rock'): r'D:\Music\Rock'},
    );
    await tester.pumpWidget(
      _harness(
        gateway: gateway,
        locale: const Locale('en'),
        builder: (context, ref) => ElevatedButton(
          onPressed: () => revealLocalFolder(context, ref, 10, 'Rock'),
          child: const Text('Open Folder'),
        ),
      ),
    );

    await tester.tap(find.text('Open Folder'));
    await tester.pumpAndSettle();
    expect(gateway.revealedDirs, [r'D:\Music\Rock']);
  });

  testWidgets(
    'deleteLocalTrackFileFlow defaults to Recycle Bin on Windows and supports permanent toggle',
    (tester) async {
      final gateway = _FakeLocalFileGateway(
        isWindows: true,
        canReveal: true,
        infos: {
          1: _localInfo(
            10,
            absolutePath: r'D:\Music\Artist\Album\01.flac',
            otherSourceCount: 2,
          ),
        },
      );
      await tester.pumpWidget(
        _harness(
          gateway: gateway,
          locale: const Locale('en'),
          playback: const PlaybackUiState(trackId: 1),
          builder: (context, ref) => ElevatedButton(
            onPressed: () =>
                deleteLocalTrackFileFlow(context, ref, _track(1, title: 'One')),
            child: const Text('Delete'),
          ),
        ),
      );

      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(find.text(r'D:\Music\Artist\Album\01.flac'), findsOneWidget);
      expect(find.textContaining('2 other source(s) remain'), findsOneWidget);
      expect(find.textContaining('currently playing'), findsOneWidget);
      expect(find.text('Move to Recycle Bin'), findsNWidgets(2));

      // Default confirm uses moveToTrash: true.
      await tester.tap(find.byKey(const ValueKey('local-delete.confirm')));
      await tester.pumpAndSettle();
      expect(gateway.deletedCalls, [(trackId: 1, moveToTrash: true)]);
      expect(find.text('Moved "One" to Recycle Bin'), findsOneWidget);

      // Re-open, uncheck Trash toggle -> red permanent warning & moveToTrash: false.
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('local-delete.trash-toggle')));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('permanently delete the file'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('local-delete.confirm')));
      await tester.pumpAndSettle();
      expect(gateway.deletedCalls.last, (trackId: 1, moveToTrash: false));
    },
  );

  testWidgets('deleteLocalTrackFileFlow blocks CUE and shared files', (
    tester,
  ) async {
    final gateway = _FakeLocalFileGateway(
      infos: {
        1: _localInfo(10, isCue: true, canDeleteFile: false),
        2: _localInfo(10, sharedTrackCount: 3, canDeleteFile: false),
      },
    );
    await tester.pumpWidget(
      _harness(
        gateway: gateway,
        locale: const Locale('en'),
        builder: (context, ref) => Column(
          children: [
            ElevatedButton(
              onPressed: () =>
                  deleteLocalTrackFileFlow(context, ref, _track(1)),
              child: const Text('Delete CUE'),
            ),
            ElevatedButton(
              onPressed: () =>
                  deleteLocalTrackFileFlow(context, ref, _track(2)),
              child: const Text('Delete Shared'),
            ),
          ],
        ),
      ),
    );

    await tester.tap(find.text('Delete CUE'));
    await tester.pumpAndSettle();
    expect(find.text('Cannot Delete This File'), findsOneWidget);
    expect(find.textContaining('CUE disc image'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Delete Shared'));
    await tester.pumpAndSettle();
    expect(find.textContaining('shared by 3 tracks'), findsOneWidget);
    expect(gateway.deletedCalls, isEmpty);
  });

  testWidgets(
    'deleteLocalTrackFileFlow without trash support forces permanent delete',
    (tester) async {
      final gateway = _FakeLocalFileGateway(
        canReveal: false,
        canDeleteLocalFiles: true,
        isWindows: false,
      );
      gateway.infos[1] = _localInfo(10);
      await tester.pumpWidget(
        _harness(
          gateway: gateway,
          locale: const Locale('en'),
          builder: (context, ref) => ElevatedButton(
            onPressed: () => deleteLocalTrackFileFlow(context, ref, _track(1)),
            child: const Text('Delete No Trash'),
          ),
        ),
      );

      await tester.tap(find.text('Delete No Trash'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('local-delete.trash-toggle')),
        findsNothing,
      );
      expect(
        find.textContaining('permanently delete the file'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('local-delete.confirm')));
      await tester.pumpAndSettle();
      expect(gateway.deletedCalls, [(trackId: 1, moveToTrash: false)]);
    },
  );

  testWidgets('batchDeleteLocalTrackFilesFlow skips CUE/shared/remote', (
    tester,
  ) async {
    final gateway = _FakeLocalFileGateway(
      infos: {
        1: _localInfo(10, sizeBytes: 10 * 1024 * 1024),
        2: _localInfo(10, isCue: true, canDeleteFile: false),
        3: _localInfo(10, sharedTrackCount: 2, canDeleteFile: false),
        4: _localInfo(10, existsOnDisk: false),
      },
    );
    final rows = [
      _track(1, title: 'Ok'),
      _track(2, title: 'Cue'),
      _track(3, title: 'Shared'),
      _track(4, title: 'Missing'),
      _track(5, title: 'Remote', isLocal: false),
    ];
    await tester.pumpWidget(
      _harness(
        gateway: gateway,
        locale: const Locale('en'),
        builder: (context, ref) => ElevatedButton(
          onPressed: () => batchDeleteLocalTrackFilesFlow(context, ref, rows),
          child: const Text('Batch Delete'),
        ),
      ),
    );

    await tester.tap(find.text('Batch Delete'));
    await tester.pumpAndSettle();
    expect(find.textContaining('1 local file(s)'), findsOneWidget);
    expect(find.textContaining('4 item(s) will be skipped'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('local-batch-delete.confirm')));
    await tester.pumpAndSettle();
    expect(gateway.deletedCalls, [(trackId: 1, moveToTrash: true)]);
    expect(
      find.text('Moved 1 file(s) to Recycle Bin, skipped 4.'),
      findsOneWidget,
    );
  });

  testWidgets(
    'locateTrackInLibraryFolder switches to Library -> Folders for local and NAS',
    (tester) async {
      final gateway = _FakeLocalFileGateway(
        infos: {1: _localInfo(10, relativePath: 'Jazz/KindOfBlue/01.flac')},
        sources: {
          2: [
            TrackSourceInfoDto(
              sourceId: 20,
              sourceName: 'Home NAS',
              sourceKind: SourceKindDto.smb,
              path: 'Classical/Symphony/01.flac',
              sizeBytes: BigInt.from(100),
              qualityScore: 10,
              preferred: true,
            ),
          ],
        },
      );
      late WidgetRef capturedRef;
      await tester.pumpWidget(
        _harness(
          gateway: gateway,
          locale: const Locale('en'),
          sources: [
            SourceConfigDto(
              id: 10,
              name: 'Local SSD',
              kind: SourceKindDto.local,
              addresses: const [],
              rootPath: r'D:\Music',
              options: const {},
              enabled: true,
            ),
          ],
          builder: (context, ref) {
            capturedRef = ref;
            return Column(
              children: [
                ElevatedButton(
                  onPressed: () => locateTrackInLibraryFolder(
                    context,
                    ref,
                    _track(1, isLocal: true),
                  ),
                  child: const Text('Locate Local'),
                ),
                ElevatedButton(
                  onPressed: () => locateTrackInLibraryFolder(
                    context,
                    ref,
                    _track(2, isLocal: false),
                  ),
                  child: const Text('Locate NAS'),
                ),
              ],
            );
          },
        ),
      );

      await tester.tap(find.text('Locate Local'));
      await tester.pumpAndSettle();
      expect(
        capturedRef.read(activeDestinationProvider),
        LekisDestination.library,
      );
      expect(
        capturedRef.read(librarySourceProvider),
        const LibraryScope.local(),
      );
      expect(capturedRef.read(librarySegmentProvider), LibrarySegment.folders);
      expect(
        capturedRef.read(selectedFolderProvider),
        const FolderLocation(
          sourceId: 10,
          sourceName: 'Local SSD',
          path: 'Jazz/KindOfBlue',
        ),
      );
      expect(
        capturedRef.read(folderTreeExpansionProvider).isExpanded((
          sourceId: 10,
          path: 'Jazz',
        )),
        isTrue,
      );

      await tester.tap(find.text('Locate NAS'));
      await tester.pumpAndSettle();
      expect(capturedRef.read(librarySourceProvider), const LibraryScope.nas());
      expect(
        capturedRef.read(selectedFolderProvider),
        const FolderLocation(
          sourceId: 20,
          sourceName: 'Home NAS',
          path: 'Classical/Symphony',
        ),
      );
    },
  );

  testWidgets('QueueHistoryList context menu includes local file actions', (
    tester,
  ) async {
    final gateway = _FakeLocalFileGateway(
      isWindows: true,
      canReveal: true,
      infos: {1: _localInfo(10, absolutePath: r'D:\Music\Hist.flac')},
    );
    await tester.pumpWidget(
      _harness(
        gateway: gateway,
        locale: const Locale('en'),
        historyRows: [_track(1, title: 'Hist Track')],
        builder: (_, _) => const QueueHistoryList(compact: true),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Hist Track'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    expect(find.text('Locate in Library Folder'), findsOneWidget);
    expect(find.text('Show in Explorer'), findsOneWidget);
    expect(find.text('Delete File from Disk…'), findsOneWidget);
  });

  testWidgets('QueueView right-click menu exposes locate/reveal/delete', (
    tester,
  ) async {
    final gateway = _FakeLocalFileGateway(isWindows: true, canReveal: true);
    await tester.pumpWidget(
      _harness(
        gateway: gateway,
        locale: const Locale('en'),
        playback: const PlaybackUiState(queueIndex: 0, queueLength: 1),
        queueRows: [_track(1, title: 'Mobile Queue Row')],
        builder: (_, _) => const QueueList(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Mobile Queue Row'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    expect(find.text('Locate in Library Folder'), findsOneWidget);
    expect(find.text('Show in Explorer'), findsOneWidget);
    expect(find.text('Delete File from Disk…'), findsOneWidget);
  });

  testWidgets('PagedTrackList multi-select toolbar shows Delete Local Files…', (
    tester,
  ) async {
    final gateway = _FakeLocalFileGateway(
      infos: {1: _localInfo(10, absolutePath: r'D:\Music\Sel.flac')},
    );
    final rows = [_track(1, title: 'Selected Local')];
    final paged = PagedList<TrackRowDto>(
      pageSize: 20,
      count: () async => rows.length,
      fetch: (offset, limit) async => rows.skip(offset).take(limit).toList(),
    );
    addTearDown(paged.dispose);

    await tester.pumpWidget(
      _harness(
        gateway: gateway,
        locale: const Locale('en'),
        builder: (_, _) => PagedTrackList(list: paged),
      ),
    );
    await tester.pumpAndSettle();
    await tester.longPress(find.text('Selected Local'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('paged-track-list.batch-delete-local')),
      findsOneWidget,
    );
  });

  testWidgets('QueuePanel right-click menu exposes locate/reveal/delete', (
    tester,
  ) async {
    final gateway = _FakeLocalFileGateway(
      isWindows: true,
      canReveal: true,
      infos: {1: _localInfo(10, absolutePath: r'D:\Music\Panel.flac')},
    );
    await tester.pumpWidget(
      _harness(
        gateway: gateway,
        locale: const Locale('en'),
        playback: const PlaybackUiState(queueIndex: 0, queueLength: 1),
        queueRows: [_track(1, title: 'Panel Queue Row')],
        builder: (_, _) => const SizedBox(width: 340, child: QueuePanel()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Panel Queue Row'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    expect(find.text('Locate in Library Folder'), findsOneWidget);
    expect(find.text('Show in Explorer'), findsOneWidget);
    expect(find.text('Delete File from Disk…'), findsOneWidget);
  });

  testWidgets('revealLocalTrack shows failure SnackBar and macOS label', (
    tester,
  ) async {
    final gateway =
        _FakeLocalFileGateway(
            isWindows: false,
            canReveal: true,
            infos: {1: _localInfo(10, absolutePath: '/Music/One.flac')},
          )
          ..isMacOS = true
          ..revealResult = false;
    await tester.pumpWidget(
      _harness(
        gateway: gateway,
        locale: const Locale('en'),
        builder: (context, ref) => Column(
          children: [
            Text(revealFileMenuLabel(context, gateway: gateway)),
            ElevatedButton(
              onPressed: () => revealLocalTrack(context, ref, 1),
              child: const Text('Reveal Mac'),
            ),
          ],
        ),
      ),
    );
    expect(find.text('Reveal in Finder'), findsOneWidget);
    await tester.tap(find.text('Reveal Mac'));
    await tester.pumpAndSettle();
    expect(find.text('Could not open the file manager'), findsOneWidget);
  });

  testWidgets('SignalPathCreditsSheet credits tab shows reveal button', (
    tester,
  ) async {
    final gateway = _FakeLocalFileGateway(
      isWindows: true,
      canReveal: true,
      infos: {1: _localInfo(10, absolutePath: r'D:\Music\Credits.flac')},
    );
    await tester.pumpWidget(
      _harness(
        gateway: gateway,
        locale: const Locale('en'),
        builder: (_, _) => SignalPathCreditsSheet(
          track: _track(1, title: 'Credits Song'),
          credits: const TrackCreditsInfo(
            title: 'Credits Song',
            artist: 'Artist 1',
            filePath: r'D:\Music\Credits.flac',
          ),
          initialTab: 1,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('credits.reveal-path')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('credits.reveal-path')));
    await tester.pumpAndSettle();
    expect(gateway.revealedFiles, [r'D:\Music\Credits.flac']);
  });

  testWidgets(
    'deleteLocalTrackFileFlow survives caller unmount during delete',
    (tester) async {
      final gate = Completer<void>();
      final gateway = _FakeLocalFileGateway(
        infos: {1: _localInfo(10, absolutePath: r'D:\Music\Ephemeral.flac')},
      )..onDeleteLocalTrackFile = () => gate.future;
      final showCaller = ValueNotifier<bool>(true);
      var historyLoads = 0;
      Future<bool>? flowFuture;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localFileGatewayProvider.overrideWithValue(gateway),
            playbackProvider.overrideWith(
              () => _StubPlayback(const PlaybackUiState()),
            ),
            sourcesProvider.overrideWith(() => _StaticSources(const [])),
            queueHistoryProvider.overrideWith((ref) async {
              historyLoads++;
              return const <TrackRowDto>[];
            }),
          ],
          child: LekisLocale(
            locale: const Locale('en'),
            child: MaterialApp(
              locale: const Locale('en'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              theme: lekisDarkTheme(),
              home: Scaffold(
                body: Consumer(
                  builder: (context, ref, _) {
                    // Keep queueHistoryProvider watched outside the unmounted
                    // caller so invalidation triggers a fresh load.
                    ref.watch(queueHistoryProvider);
                    return ValueListenableBuilder<bool>(
                      valueListenable: showCaller,
                      builder: (_, visible, _) {
                        if (!visible) return const Text('Row removed');
                        return Consumer(
                          builder: (rowCtx, rowRef, _) => ElevatedButton(
                            onPressed: () {
                              flowFuture = deleteLocalTrackFileFlow(
                                rowCtx,
                                rowRef,
                                _track(1, title: 'Ephemeral'),
                              );
                            },
                            child: const Text('Delete Ephemeral'),
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(historyLoads, 1);

      await tester.tap(find.text('Delete Ephemeral'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('local-delete.confirm')));
      // Finish the dialog pop animation so deleteLocalTrackFile is in flight
      // and suspended on gate.future.
      await tester.pumpAndSettle();
      expect(gateway.deletedCalls, [(trackId: 1, moveToTrash: true)]);

      // Simulate EvictTrack / LibraryChanged unmounting the originating row
      // before deleteLocalTrackFile resolves.
      showCaller.value = false;
      await tester.pump();
      expect(find.text('Row removed'), findsOneWidget);

      gate.complete();
      final result = await flowFuture;
      await tester.pumpAndSettle();

      expect(result, isTrue);
      expect(tester.takeException(), isNull);
      expect(historyLoads, 2);
      expect(find.text('Moved "Ephemeral" to Recycle Bin'), findsOneWidget);
      showCaller.dispose();
    },
  );

  test('canDeleteLocalFile and canLocateTrackInFolder gate platforms and plugin tracks', () {
    final local = _track(1, isLocal: true);
    final remote = _track(2, isLocal: false);
    final synthetic = _track(-1, isLocal: true);

    expect(supportsLocalFileDelete(isDesktopOverride: true), isTrue);
    expect(supportsLocalFileDelete(isDesktopOverride: false), isFalse);
    expect(canDeleteLocalFile(local, isDesktopOverride: true), isTrue);
    expect(canDeleteLocalFile(local, isDesktopOverride: false), isFalse);
    expect(
      canDeleteLocalFile(local, isDesktopOverride: true, onlinePlugin: true),
      isFalse,
    );
    expect(canDeleteLocalFile(remote, isDesktopOverride: true), isFalse);
    expect(canDeleteLocalFile(synthetic, isDesktopOverride: true), isFalse);

    expect(canLocateTrackInFolder(local), isTrue);
    expect(canLocateTrackInFolder(local, onlinePlugin: true), isFalse);
    expect(
      canLocateTrackInFolder(remote, trackUid: 'plugin:bili:BV123'),
      isFalse,
    );
    expect(canLocateTrackInFolder(synthetic), isFalse);
  });

  testWidgets(
    'mobile (canDeleteLocalFiles=false) hides Delete from Disk across menus and blocks direct delete flow',
    (tester) async {
      final mobileGateway = _FakeLocalFileGateway(
        canReveal: false,
        canDeleteLocalFiles: false,
        isWindows: false,
        infos: {1: _localInfo(10)},
      );
      final rows = [_track(1, title: 'Mobile Local Track')];
      final paged = PagedList<TrackRowDto>(
        pageSize: 20,
        count: () async => rows.length,
        fetch: (offset, limit) async => rows.skip(offset).take(limit).toList(),
      );
      addTearDown(paged.dispose);

      // 1. Direct deleteLocalTrackFileFlow returns false without calling core.
      await tester.pumpWidget(
        _harness(
          gateway: mobileGateway,
          locale: const Locale('en'),
          builder: (context, ref) => ElevatedButton(
            onPressed: () => deleteLocalTrackFileFlow(context, ref, rows.first),
            child: const Text('Try Direct Delete'),
          ),
        ),
      );
      await tester.tap(find.text('Try Direct Delete'));
      await tester.pumpAndSettle();
      expect(mobileGateway.deletedCalls, isEmpty);
      expect(find.byKey(const ValueKey('local-delete.confirm')), findsNothing);

      // 2. TrackTile context menu & PagedTrackList batch toolbar hide delete.
      await tester.pumpWidget(
        _harness(
          gateway: mobileGateway,
          locale: const Locale('en'),
          builder: (_, _) => PagedTrackList(list: paged),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.text('Mobile Local Track'),
        buttons: kSecondaryButton,
      );
      await tester.pumpAndSettle();
      expect(find.text('Delete File from Disk…'), findsNothing);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();

      await tester.longPress(find.text('Mobile Local Track'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('paged-track-list.batch-delete-local')),
        findsNothing,
      );

      // 3. QueueList & QueueHistoryList hide delete.
      await tester.pumpWidget(
        _harness(
          gateway: mobileGateway,
          locale: const Locale('en'),
          playback: const PlaybackUiState(queueIndex: 0, queueLength: 1),
          queueRows: rows,
          historyRows: rows,
          builder: (_, _) => const Column(
            children: [
              Expanded(child: QueueList()),
              Expanded(child: QueueHistoryList(compact: true)),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(QueueList),
          matching: find.text('Mobile Local Track'),
        ),
        buttons: kSecondaryButton,
      );
      await tester.pumpAndSettle();
      expect(find.text('Delete File from Disk…'), findsNothing);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();

      await tester.tap(
        find.descendant(
          of: find.byType(QueueHistoryList),
          matching: find.text('Mobile Local Track'),
        ),
        buttons: kSecondaryButton,
      );
      await tester.pumpAndSettle();
      expect(find.text('Delete File from Disk…'), findsNothing);
    },
  );

  testWidgets(
    'locateTrackInLibraryFolder rejects plugin and non-filesystem sources without stranding user in NAS scope',
    (tester) async {
      final gateway = _FakeLocalFileGateway(
        sources: {
          10: [
            TrackSourceInfoDto(
              sourceId: 50,
              sourceName: 'Plugin Source',
              sourceKind: SourceKindDto.plugin,
              path: 'plugin/item/1',
              sizeBytes: BigInt.from(100),
              qualityScore: 10,
              preferred: true,
            ),
          ],
          11: [
            TrackSourceInfoDto(
              sourceId: 51,
              sourceName: 'Jellyfin',
              sourceKind: SourceKindDto.jellyfin,
              path: 'items/abc',
              sizeBytes: BigInt.from(100),
              qualityScore: 10,
              preferred: true,
            ),
          ],
        },
      );
      late WidgetRef capturedRef;
      await tester.pumpWidget(
        _harness(
          gateway: gateway,
          locale: const Locale('en'),
          builder: (context, ref) {
            capturedRef = ref;
            return Column(
              children: [
                ElevatedButton(
                  onPressed: () => locateTrackInLibraryFolder(
                    context,
                    ref,
                    _track(10, isLocal: false),
                  ),
                  child: const Text('Locate Plugin'),
                ),
                ElevatedButton(
                  onPressed: () => locateTrackInLibraryFolder(
                    context,
                    ref,
                    _track(11, isLocal: false),
                  ),
                  child: const Text('Locate Jellyfin'),
                ),
              ],
            );
          },
        ),
      );

      final initialScope = capturedRef.read(librarySourceProvider);
      await tester.tap(find.text('Locate Plugin'));
      await tester.pumpAndSettle();
      expect(capturedRef.read(librarySourceProvider), initialScope);
      expect(capturedRef.read(selectedFolderProvider), isNull);
      expect(
        find.text("Could not find this track's folder in the library"),
        findsOneWidget,
      );

      await tester.tap(find.text('Locate Jellyfin'));
      await tester.pumpAndSettle();
      expect(capturedRef.read(librarySourceProvider), initialScope);
      expect(capturedRef.read(selectedFolderProvider), isNull);
    },
  );

  testWidgets(
    'CommandPalette hides Locate and Reveal actions for plugin tracks',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final gateway = _FakeLocalFileGateway(canReveal: true, isWindows: true);
      final pluginTrack = TrackDto(
        id: 99,
        uid: 'plugin:bili:BV1xx',
        title: 'Online Plugin Song',
        artists: const ['Creator'],
        durationMs: BigInt.from(180000),
        genres: const [],
        loved: false,
        playCount: 0,
        isLocal: false,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localFileGatewayProvider.overrideWithValue(gateway),
            playbackProvider.overrideWith(
              () => _StubPlayback(const PlaybackUiState(trackId: 99)),
            ),
            currentTrackProvider.overrideWith((ref) async => pluginTrack),
          ],
          child: LekisLocale(
            locale: const Locale('en'),
            child: MaterialApp(
              locale: const Locale('en'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              theme: lekisDarkTheme(),
              home: Scaffold(
                body: Builder(
                  builder: (context) => ElevatedButton(
                    onPressed: () => showCommandPalette(context),
                    child: const Text('Open Palette'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Open Palette'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('command-palette.input')),
        'locate',
      );
      await tester.pumpAndSettle();
      expect(find.text('Locate Current Track in Library Folder'), findsNothing);
      expect(find.text('Show Current Track in File Manager'), findsNothing);
    },
  );

  testWidgets(
    'NowPlayingLibraryActions lyrics offset adjust survives widget unmount without disposed WidgetRef error',
    (tester) async {
      tester.view.physicalSize = const Size(800, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final offsetGate = Completer<void>();
      final fakeApi = _LyricsOffsetFakeApi(offsetGate);
      RustLib.initMock(api: fakeApi);
      addTearDown(RustLib.dispose);

      final gateway = _FakeLocalFileGateway(canDeleteLocalFiles: false);
      final showActions = ValueNotifier<bool>(true);
      addTearDown(showActions.dispose);
      var lyricsLoads = 0;

      final track = TrackDto(
        id: 7,
        uid: 'local:7',
        title: 'Midnight',
        artists: const ['Moon'],
        durationMs: BigInt.from(210000),
        genres: const [],
        loved: false,
        playCount: 1,
        isLocal: true,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localFileGatewayProvider.overrideWithValue(gateway),
            playbackProvider.overrideWith(
              () => _StubPlayback(const PlaybackUiState(trackId: 7)),
            ),
            currentTrackProvider.overrideWith((ref) async => track),
            downloadStateProvider.overrideWith((ref, id) => null),
            downloadProgressProvider.overrideWith((ref, id) => null),
            trackArtworkProvider.overrideWith((ref, id) async => null),
            lyricsProvider(7).overrideWith((ref) async {
              lyricsLoads++;
              return null;
            }),
          ],
          child: LekisLocale(
            locale: const Locale('en'),
            child: MaterialApp(
              locale: const Locale('en'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              theme: lekisDarkTheme(),
              home: Scaffold(
                body: Consumer(
                  builder: (context, ref, _) {
                    ref.watch(lyricsProvider(7));
                    return ValueListenableBuilder<bool>(
                      valueListenable: showActions,
                      builder: (_, visible, _) => visible
                          ? const NowPlayingLibraryActions()
                          : const Text('Unmounted'),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(lyricsLoads, 1);

      await tester.tap(find.byKey(const ValueKey('now-playing.more')));
      await tester.pumpAndSettle();
      // Mobile delete gate also hides Delete File from Disk in Now Playing.
      expect(find.text('Delete File from Disk…'), findsNothing);

      final earlierItem = find.text('Lyrics 0.5s earlier');
      expect(earlierItem, findsOneWidget);
      await tester.tap(earlierItem);
      await tester.pumpAndSettle();

      // Unmount NowPlayingLibraryActions while setLyricsOffset is still in flight.
      showActions.value = false;
      await tester.pump();
      expect(find.text('Unmounted'), findsOneWidget);

      offsetGate.complete();
      await tester.pumpAndSettle();

      expect(fakeApi.savedOffsetMs, 500);
      expect(lyricsLoads, 2);
      expect(tester.takeException(), isNull);
    },
  );
}

class _LyricsOffsetFakeApi implements RustLibApi {
  _LyricsOffsetFakeApi(this.offsetGate);
  final Completer<void> offsetGate;
  int? savedOffsetMs;

  @override
  Future<LyricsDto?> crateApiCoreEnrichLyrics({required int trackId}) async =>
      const LyricsDto(
        format: LyricsFormatDto.lrc,
        content: '[00:01.00]Hello',
        source: 'embedded',
        offsetMs: 0,
        confidence: 1.0,
      );

  @override
  Future<void> crateApiCoreEnrichSetLyricsOffset({
    required int trackId,
    required int offsetMs,
  }) async {
    savedOffsetMs = offsetMs;
    await offsetGate.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
