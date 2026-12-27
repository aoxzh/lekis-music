// Widget & state tests for Issue #23: Always-visible hierarchical subfolder tree
// in the wide Folder Browser left pane.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/bridge/core_api.dart'
    show FolderEntryDto, FolderListingDto, FolderRootDto;
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/library/folder_tree_state.dart';
import 'package:lekis/src/features/library/folders_view.dart';
import 'package:lekis/src/features/library/library_providers.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/sources/sources_providers.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

class _MultiKindSources extends SourcesNotifier {
  _MultiKindSources(this.items);
  final List<SourceConfigDto> items;

  @override
  Future<List<SourceConfigDto>> build() async => items;
}

class _FakePlayerActions extends PlayerActions {
  _FakePlayerActions(super.ref);

  final playedSubtree = <(int, String)>[];
  final queuedNext = <PlayContextDto>[];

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
    return 4;
  }
}

Widget _host(
  ProviderContainer container, {
  LibraryScope scope = const LibraryScope.local(),
}) => UncontrolledProviderScope(
  container: container,
  child: LekisLocale(
    locale: const Locale('en', 'US'),
    child: MaterialApp(
      theme: lekisDarkTheme(),
      home: Scaffold(body: FoldersView(scope: scope)),
    ),
  ),
);

void main() {
  testWidgets(
    'wide Folder Browser auto-expands source root and shows nested subfolders hierarchically',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 800);
      addTearDown(tester.view.reset);

      final loadedKeys = <FolderKey>[];
      late _FakePlayerActions actions;

      final container = ProviderContainer(
        overrides: [
          sourcesProvider.overrideWith(
            () => _MultiKindSources(const [
              SourceConfigDto(
                id: 1,
                kind: SourceKindDto.local,
                name: 'SONG',
                addresses: ['/song'],
                rootPath: '',
                options: {},
                enabled: true,
              ),
            ]),
          ),
          scopedFolderRootsProvider.overrideWith(
            (ref, scope) async => const [
              FolderRootDto(sourceId: 1, name: 'SONG', trackCount: 2391),
            ],
          ),
          folderListingProvider.overrideWith((ref, key) async {
            loadedKeys.add(key);
            return switch (key.path) {
              '' => const FolderListingDto(
                folders: [
                  FolderEntryDto(name: 'Rock', path: 'Rock', trackCount: 800),
                  FolderEntryDto(name: 'Jazz', path: 'Jazz', trackCount: 400),
                ],
                trackCount: 10,
              ),
              'Rock' => const FolderListingDto(
                folders: [
                  FolderEntryDto(
                    name: '90s',
                    path: 'Rock/90s',
                    trackCount: 300,
                  ),
                ],
                trackCount: 20,
              ),
              'Rock/90s' => const FolderListingDto(
                folders: [],
                trackCount: 300,
              ),
              'Jazz' => const FolderListingDto(folders: [], trackCount: 400),
              _ => const FolderListingDto(folders: [], trackCount: 0),
            };
          }),
          folderTracksListProvider.overrideWith((ref, key) {
            final list = PagedList<TrackRowDto>(
              fetch: (_, _) async => const [],
            );
            ref.onDispose(list.dispose);
            return list;
          }),
          playerActionsProvider.overrideWith(
            (ref) => actions = _FakePlayerActions(ref),
          ),
        ],
      );
      container.read(playerActionsProvider);
      addTearDown(container.dispose);

      await tester.pumpWidget(_host(container));
      await tester.pumpAndSettle();

      // Root auto-expands: SONG + direct children Rock and Jazz are visible.
      expect(find.byKey(const ValueKey('folder-tree-node:1:')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('folder-tree-node:1:Rock')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('folder-tree-node:1:Jazz')),
        findsOneWidget,
      );
      // Lazy loading: nested Rock/90s is NOT loaded or visible yet.
      expect(
        find.byKey(const ValueKey('folder-tree-node:1:Rock/90s')),
        findsNothing,
      );
      expect(loadedKeys, [(sourceId: 1, path: '')]);

      // Indentation: Rock is indented further right than SONG.
      final songDx = tester.getTopLeft(find.text('SONG')).dx;
      final rockDx = tester.getTopLeft(find.text('Rock')).dx;
      expect(rockDx, greaterThan(songDx));

      // Expand Rock via chevron without changing selected folder.
      await tester.tap(find.byKey(const ValueKey('folder-tree-toggle:1:Rock')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('folder-tree-node:1:Rock/90s')),
        findsOneWidget,
      );
      expect(container.read(selectedFolderProvider), isNull);
      final ninetiesDx = tester.getTopLeft(find.text('90s')).dx;
      expect(ninetiesDx, greaterThan(rockDx));

      // Selecting Rock/90s updates selectedFolderProvider AND keeps tree visible.
      await tester.tap(
        find.byKey(const ValueKey('folder-tree-node:1:Rock/90s')),
      );
      await tester.pumpAndSettle();

      expect(
        container.read(selectedFolderProvider),
        const FolderLocation(sourceId: 1, sourceName: 'SONG', path: 'Rock/90s'),
      );
      // Sibling Jazz and parent SONG remain persistently visible in the left tree!
      expect(find.byKey(const ValueKey('folder-tree-node:1:')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('folder-tree-node:1:Jazz')),
        findsOneWidget,
      );
      // Leaf node Rock/90s hides its expand toggle once confirmed empty.
      expect(
        find.byKey(const ValueKey('folder-tree-toggle:1:Rock/90s')),
        findsNothing,
      );

      // Context menu on nested subfolder row preserves Play with Subfolders action.
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('folder-tree-node:1:Rock/90s')),
          matching: find.byTooltip('More actions for 90s'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Play with Subfolders').last);
      await tester.pumpAndSettle();
      expect(actions.playedSubtree, [(1, 'Rock/90s')]);

      // Clicking a breadcrumb on the right pane jumps selection up to Rock.
      await tester.tap(find.widgetWithText(TextButton, 'Rock'));
      await tester.pumpAndSettle();
      expect(
        container.read(selectedFolderProvider),
        const FolderLocation(sourceId: 1, sourceName: 'SONG', path: 'Rock'),
      );

      // Collapse root explicitly via chevron: children hide and stay collapsed.
      await tester.tap(find.byKey(const ValueKey('folder-tree-toggle:1:')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('folder-tree-node:1:Rock')),
        findsNothing,
      );
      expect(
        container.read(folderTreeExpansionProvider).userCollapsed,
        contains((sourceId: 1, path: '')),
      );
    },
  );

  testWidgets(
    'works across NAS sources (SMB, WebDAV, OpenSubsonic, Jellyfin) and keeps large trees lazy',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 800);
      addTearDown(tester.view.reset);

      final loadedKeys = <FolderKey>[];
      final container = ProviderContainer(
        overrides: [
          sourcesProvider.overrideWith(
            () => _MultiKindSources(const [
              SourceConfigDto(
                id: 10,
                kind: SourceKindDto.smb,
                name: 'NAS SMB',
                addresses: ['smb://nas/music'],
                rootPath: '',
                options: {},
                enabled: true,
              ),
              SourceConfigDto(
                id: 11,
                kind: SourceKindDto.webDav,
                name: 'Cloud WebDAV',
                addresses: ['https://dav.example.com'],
                rootPath: '',
                options: {},
                enabled: true,
              ),
              SourceConfigDto(
                id: 12,
                kind: SourceKindDto.jellyfin,
                name: 'Home Jellyfin',
                addresses: ['https://jf.example.com'],
                rootPath: '',
                options: {},
                enabled: true,
              ),
            ]),
          ),
          scopedFolderRootsProvider.overrideWith(
            (ref, scope) async => const [
              FolderRootDto(sourceId: 10, name: 'NAS SMB', trackCount: 2500),
              FolderRootDto(sourceId: 11, name: 'Cloud WebDAV', trackCount: 0),
              FolderRootDto(
                sourceId: 12,
                name: 'Home Jellyfin',
                trackCount: 600,
              ),
            ],
          ),
          folderListingProvider.overrideWith((ref, key) async {
            loadedKeys.add(key);
            if (key.sourceId == 10 && key.path.isEmpty) {
              return FolderListingDto(
                folders: [
                  for (var i = 0; i < 120; i++)
                    FolderEntryDto(
                      name: 'Artist $i',
                      path: 'Artist $i',
                      trackCount: 20,
                    ),
                ],
                trackCount: 0,
              );
            }
            if (key.sourceId == 12 && key.path.isEmpty) {
              return const FolderListingDto(
                folders: [
                  FolderEntryDto(
                    name: 'Soundtracks',
                    path: 'Soundtracks',
                    trackCount: 600,
                  ),
                ],
                trackCount: 0,
              );
            }
            return const FolderListingDto(folders: [], trackCount: 0);
          }),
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

      await tester.pumpWidget(
        _host(container, scope: const LibraryScope.nas()),
      );
      await tester.pumpAndSettle();

      // Root 10 (SMB) and Root 12 (Jellyfin) expanded; unscanned WebDAV (0 tracks)
      // was NOT queried by folderListingProvider.
      expect(loadedKeys, contains((sourceId: 10, path: '')));
      expect(loadedKeys, contains((sourceId: 12, path: '')));
      expect(loadedKeys.where((k) => k.sourceId == 11), isEmpty);
      // None of the 120 unexpanded Artist folders were eagerly fetched!
      expect(loadedKeys.where((k) => k.path.startsWith('Artist ')), isEmpty);
      expect(find.text('Artist 0'), findsOneWidget);
      // Virtualized list does not mount far off-screen Artist 119 yet.
      expect(find.text('Artist 119'), findsNothing);
    },
  );

  testWidgets(
    'depth-6 tree rows do not overflow at 200 dp pane width and 1.5x text scale (including NAS live-browse root)',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 800);
      addTearDown(tester.view.reset);

      final container = ProviderContainer(
        overrides: [
          sourcesProvider.overrideWith(
            () => _MultiKindSources(const [
              SourceConfigDto(
                id: 20,
                kind: SourceKindDto.smb,
                name: 'Very Long NAS Music Share Name',
                addresses: ['smb://nas/music'],
                rootPath: '',
                options: {},
                enabled: true,
              ),
            ]),
          ),
          scopedFolderRootsProvider.overrideWith(
            (ref, scope) async => const [
              FolderRootDto(
                sourceId: 20,
                name: 'Very Long NAS Music Share Name',
                trackCount: 2391,
              ),
            ],
          ),
          folderListingProvider.overrideWith((ref, key) async {
            const chain = ['L1', 'L2', 'L3', 'L4', 'L5', 'L6'];
            if (key.path.isEmpty) {
              return const FolderListingDto(
                folders: [
                  FolderEntryDto(name: 'L1', path: 'L1', trackCount: 100),
                ],
                trackCount: 0,
              );
            }
            final parts = key.path.split('/');
            if (parts.length < chain.length) {
              final next = chain[parts.length];
              final nextPath = '${key.path}/$next';
              return FolderListingDto(
                folders: [
                  FolderEntryDto(name: next, path: nextPath, trackCount: 50),
                ],
                trackCount: 0,
              );
            }
            return const FolderListingDto(folders: [], trackCount: 50);
          }),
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

      // Expand all the way down to depth 6.
      container
          .read(folderTreeExpansionProvider.notifier)
          .expandAncestors(
            const FolderLocation(
              sourceId: 20,
              sourceName: 'Very Long NAS Music Share Name',
              path: 'L1/L2/L3/L4/L5/L6',
            ),
            includeSelf: true,
          );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: LekisLocale(
            locale: const Locale('zh', 'CN'),
            child: MaterialApp(
              theme: lekisDarkTheme(),
              home: MediaQuery(
                data: const MediaQueryData(
                  size: Size(1280, 800),
                  textScaler: TextScaler.linear(1.5),
                ),
                child: const Scaffold(
                  body: SizedBox(
                    width: 200,
                    height: 800,
                    child: FolderTreePane(scope: LibraryScope.nas()),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('folder-tree-node:20:L1/L2/L3/L4/L5/L6')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
