// Widget tests for Issue #22: Folder subtree play, Play Next & Add to Queue.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/bridge/core_api.dart'
    show FolderEntryDto, FolderListingDto, FolderRootDto;
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/library/folders_view.dart';
import 'package:lekis/src/features/library/library_providers.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/sources/sources_providers.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/rust/api/error.dart';
import 'package:lekis/src/rust/frb_generated.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

class _FakeSources extends SourcesNotifier {
  @override
  Future<List<SourceConfigDto>> build() async => const [
    SourceConfigDto(
      id: 1,
      kind: SourceKindDto.local,
      name: 'Music',
      addresses: ['/music'],
      rootPath: '',
      options: {},
      enabled: true,
    ),
  ];
}

class _FakePlayerActions extends PlayerActions {
  _FakePlayerActions(super.ref, {this.enqueueCount = 5});

  int enqueueCount;
  final playedDirect = <(int, String)>[];
  final playedSubtree = <(int, String)>[];
  final queuedNext = <PlayContextDto>[];
  final queuedEnd = <PlayContextDto>[];

  @override
  Future<bool> playFolder(int sourceId, String path) async {
    playedDirect.add((sourceId, path));
    return true;
  }

  @override
  Future<bool> playFolderSubtree(
    int sourceId,
    String path, {
    bool shuffle = false,
  }) async {
    playedSubtree.add((sourceId, path));
    return true;
  }

  @override
  Future<int> playContextNext(PlayContextDto context) async {
    queuedNext.add(context);
    return enqueueCount;
  }

  @override
  Future<int> addContextToQueue(PlayContextDto context) async {
    queuedEnd.add(context);
    return enqueueCount;
  }
}

(ProviderContainer, _FakePlayerActions) _makeContainer({
  required Map<String, FolderListingDto> listings,
  List<FolderRootDto> roots = const [
    FolderRootDto(sourceId: 1, name: 'Music', trackCount: 12),
  ],
  int enqueueCount = 5,
}) {
  late _FakePlayerActions actions;
  final container = ProviderContainer(
    overrides: [
      sourcesProvider.overrideWith(_FakeSources.new),
      scopedFolderRootsProvider.overrideWith((ref, scope) async => roots),
      folderListingProvider.overrideWith(
        (ref, key) async =>
            listings[key.path] ??
            const FolderListingDto(folders: [], trackCount: 0),
      ),
      folderTracksListProvider.overrideWith((ref, key) {
        final list = PagedList<TrackRowDto>(fetch: (_, _) async => const []);
        ref.onDispose(list.dispose);
        return list;
      }),
      playerActionsProvider.overrideWith(
        (ref) => actions = _FakePlayerActions(ref, enqueueCount: enqueueCount),
      ),
    ],
  );
  container.read(playerActionsProvider);
  return (container, actions);
}

Widget _host(ProviderContainer container) => UncontrolledProviderScope(
  container: container,
  child: LekisLocale(
    locale: const Locale('en', 'US'),
    child: MaterialApp(
      theme: lekisDarkTheme(),
      home: const Scaffold(body: FoldersView()),
    ),
  ),
);

void main() {
  testWidgets(
    'header play button is enabled when parent folder has 0 direct tracks but subfolder tracks exist',
    (tester) async {
      tester.view.physicalSize = const Size(500, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final (container, actions) = _makeContainer(
        listings: const {
          '': FolderListingDto(
            folders: [
              FolderEntryDto(name: 'Disc 1', path: 'Disc 1', trackCount: 6),
              FolderEntryDto(name: 'Disc 2', path: 'Disc 2', trackCount: 6),
            ],
            trackCount: 0,
          ),
          'Empty': FolderListingDto(
            folders: [
              FolderEntryDto(
                name: 'SubEmpty',
                path: 'Empty/SubEmpty',
                trackCount: 0,
              ),
            ],
            trackCount: 0,
          ),
        },
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(_host(container));
      await tester.pumpAndSettle();

      // Open the root folder (0 direct tracks, 12 tracks across subfolders).
      await tester.tap(find.text('Music'));
      await tester.pumpAndSettle();

      final playButton = find.byKey(const ValueKey('folder-header.play'));
      expect(playButton, findsOneWidget);
      final buttonWidget = tester.widget<FilledButton>(playButton);
      expect(buttonWidget.onPressed, isNotNull);
      expect(find.text('Play with Subfolders'), findsOneWidget);

      await tester.tap(playButton);
      await tester.pumpAndSettle();
      expect(actions.playedSubtree, [(1, '')]);
      expect(actions.playedDirect, isEmpty);

      // Header overflow menu offers Play Next subtree and Add subtree to queue,
      // and hides direct-only actions when direct trackCount == 0.
      await tester.tap(find.byKey(const ValueKey('folder-header.more')));
      await tester.pumpAndSettle();
      expect(find.text('Play Folder Only'), findsNothing);
      expect(find.text('Add Folder to Queue'), findsNothing);

      await tester.tap(find.text('Play Folder & Subfolders Next'));
      await tester.pumpAndSettle();
      expect(actions.queuedNext, [
        const PlayContextDto.folderSubtree(sourceId: 1, path: ''),
      ]);
      expect(find.text('Playing 5 tracks next'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('folder-header.more')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add Folder & Subfolders to Queue'));
      await tester.pumpAndSettle();
      expect(actions.queuedEnd, [
        const PlayContextDto.folderSubtree(sourceId: 1, path: ''),
      ]);
      expect(find.text('Added 5 tracks to queue'), findsOneWidget);
    },
  );

  testWidgets(
    'header menu supports Play Folder Only and Add Folder to Queue when direct tracks and subfolders both exist',
    (tester) async {
      tester.view.physicalSize = const Size(500, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final (container, actions) = _makeContainer(
        listings: const {
          '': FolderListingDto(
            folders: [
              FolderEntryDto(name: 'Bonus', path: 'Bonus', trackCount: 4),
            ],
            trackCount: 3,
          ),
        },
        enqueueCount: 3,
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(_host(container));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Music'));
      await tester.pumpAndSettle();

      // Play Folder Only.
      await tester.tap(find.byKey(const ValueKey('folder-header.more')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Play Folder Only'));
      await tester.pumpAndSettle();
      expect(actions.playedDirect, [(1, '')]);

      // Add Folder to Queue (direct tracks only).
      await tester.tap(find.byKey(const ValueKey('folder-header.more')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add Folder to Queue'));
      await tester.pumpAndSettle();
      expect(actions.queuedEnd, [
        const PlayContextDto.folder(sourceId: 1, path: ''),
      ]);
      expect(find.text('Added 3 tracks to queue'), findsOneWidget);
    },
  );

  testWidgets(
    'header play button is disabled when folder and all subfolders have 0 tracks',
    (tester) async {
      tester.view.physicalSize = const Size(500, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final (container, _) = _makeContainer(
        roots: const [
          FolderRootDto(sourceId: 1, name: 'EmptyRoot', trackCount: 0),
        ],
        listings: const {
          '': FolderListingDto(
            folders: [
              FolderEntryDto(name: 'EmptySub', path: 'EmptySub', trackCount: 0),
            ],
            trackCount: 0,
          ),
        },
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(_host(container));
      await tester.pumpAndSettle();

      await tester.tap(find.text('EmptyRoot'));
      await tester.pumpAndSettle();

      final playButton = tester.widget<FilledButton>(
        find.byKey(const ValueKey('folder-header.play')),
      );
      expect(playButton.onPressed, isNull);
    },
  );

  testWidgets(
    'folder row menu supports subtree play, direct play, play next subtree, and add to queue',
    (tester) async {
      tester.view.physicalSize = const Size(500, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final (container, actions) = _makeContainer(
        listings: const {
          '': FolderListingDto(
            folders: [
              FolderEntryDto(name: 'Artist', path: 'Artist', trackCount: 8),
            ],
            trackCount: 2,
          ),
          'Artist': FolderListingDto(
            folders: [
              FolderEntryDto(
                name: 'Album',
                path: 'Artist/Album',
                trackCount: 6,
              ),
            ],
            trackCount: 2,
          ),
        },
        enqueueCount: 8,
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(_host(container));
      await tester.pumpAndSettle();

      // Open source root row menu and tap Play with Subfolders.
      await tester.tap(find.byTooltip('More actions for Music'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Play with Subfolders'));
      await tester.pumpAndSettle();
      expect(actions.playedSubtree, [(1, '')]);

      // Enter Music to inspect subfolder row menu ("Artist").
      await tester.tap(find.text('Music'));
      await tester.pumpAndSettle();

      // Subfolder: Play with Subfolders.
      await tester.tap(find.byTooltip('More actions for Artist'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Play with Subfolders').last);
      await tester.pumpAndSettle();
      expect(actions.playedSubtree, [(1, ''), (1, 'Artist')]);

      // Subfolder: Play Folder Only.
      await tester.tap(find.byTooltip('More actions for Artist'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Play Folder Only'));
      await tester.pumpAndSettle();
      expect(actions.playedDirect, [(1, 'Artist')]);

      // Subfolder: Play Folder & Subfolders Next.
      await tester.tap(find.byTooltip('More actions for Artist'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Play Folder & Subfolders Next'));
      await tester.pumpAndSettle();
      expect(actions.queuedNext, [
        const PlayContextDto.folderSubtree(sourceId: 1, path: 'Artist'),
      ]);
      expect(find.text('Playing 8 tracks next'), findsOneWidget);

      // Subfolder: Add Folder & Subfolders to Queue.
      await tester.tap(find.byTooltip('More actions for Artist'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add Folder & Subfolders to Queue'));
      await tester.pumpAndSettle();
      expect(actions.queuedEnd, [
        const PlayContextDto.folderSubtree(sourceId: 1, path: 'Artist'),
      ]);
      expect(find.text('Added 8 tracks to queue'), findsOneWidget);

      // Subfolder: Add Folder to Queue (direct).
      await tester.tap(find.byTooltip('More actions for Artist'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add Folder to Queue'));
      await tester.pumpAndSettle();
      expect(actions.queuedEnd, [
        const PlayContextDto.folderSubtree(sourceId: 1, path: 'Artist'),
        const PlayContextDto.folder(sourceId: 1, path: 'Artist'),
      ]);
    },
  );

  testWidgets('queueContext shows empty subtree snackbar when count is 0', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(500, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final (container, _) = _makeContainer(
      listings: const {
        '': FolderListingDto(
          folders: [
            FolderEntryDto(name: 'Ghost', path: 'Ghost', trackCount: 2),
          ],
          trackCount: 0,
        ),
      },
      enqueueCount: 0,
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(_host(container));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('More actions for Music'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add Folder & Subfolders to Queue'));
    await tester.pumpAndSettle();

    expect(
      find.text('No tracks in this folder or its subfolders'),
      findsOneWidget,
    );
  });

  testWidgets(
    'folder play and queueContext do not mask CoreError with empty-folder toast',
    (tester) async {
      tester.view.physicalSize = const Size(500, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      RustLib.initMock(api: _FailingContextApi());
      addTearDown(RustLib.dispose);

      final container = ProviderContainer(
        overrides: [
          sourcesProvider.overrideWith(_FakeSources.new),
          scopedFolderRootsProvider.overrideWith(
            (ref, scope) async => const [
              FolderRootDto(sourceId: 1, name: 'Music', trackCount: 12),
            ],
          ),
          folderListingProvider.overrideWith(
            (ref, key) async => const FolderListingDto(
              folders: [
                FolderEntryDto(name: 'Sub', path: 'Sub', trackCount: 12),
              ],
              trackCount: 0,
            ),
          ),
          folderTracksListProvider.overrideWith((ref, key) {
            final list = PagedList<TrackRowDto>(
              fetch: (_, _) async => const [],
            );
            ref.onDispose(list.dispose);
            return list;
          }),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(_host(container));
      await tester.pumpAndSettle();

      // 1. Play with Subfolders throws CoreError -> reports playbackErrorProvider
      // and must NOT show "No tracks in this folder or its subfolders".
      await tester.tap(find.byTooltip('More actions for Music'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Play with Subfolders'));
      await tester.pumpAndSettle();

      expect(
        container.read(playbackErrorProvider)?.message,
        contains('WebDAV 503'),
      );
      expect(
        find.text('No tracks in this folder or its subfolders'),
        findsNothing,
      );

      // 2. Add Folder & Subfolders to Queue throws CoreError -> reports
      // playbackErrorProvider and must NOT overwrite with empty-folder toast.
      container.read(playbackErrorProvider.notifier).clear();
      await tester.tap(find.byTooltip('More actions for Music'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add Folder & Subfolders to Queue'));
      await tester.pumpAndSettle();

      expect(
        container.read(playbackErrorProvider)?.message,
        contains('WebDAV 503'),
      );
      expect(
        find.text('No tracks in this folder or its subfolders'),
        findsNothing,
      );
    },
  );
}

class _FailingContextApi implements RustLibApi {
  @override
  Future<int> crateApiCorePlaybackPlayContext({
    required PlayContextDto context,
    required int startIndex,
  }) async {
    throw const CoreError(
      kind: ErrorKind.network,
      detail: 'WebDAV 503 unavailable',
    );
  }

  @override
  Future<int> crateApiCorePlaybackAddContextToQueue({
    required PlayContextDto context,
  }) async {
    throw const CoreError(
      kind: ErrorKind.network,
      detail: 'WebDAV 503 unavailable',
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
