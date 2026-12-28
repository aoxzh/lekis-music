// Unit and widget tests for Issue #23: Remember & restore last active view on
// exit/restart, with safe fallback when a saved source/folder no longer exists.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/bridge/core_api.dart'
    show FolderEntryDto, FolderListingDto, FolderRootDto;
import 'package:lekis/src/bridge/core_events.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/library/folder_tree_state.dart';
import 'package:lekis/src/features/library/folders_view.dart';
import 'package:lekis/src/features/library/library_providers.dart';
import 'package:lekis/src/features/player/player_bar.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/settings/settings_categories.dart';
import 'package:lekis/src/features/settings/settings_providers.dart';
import 'package:lekis/src/features/sources/discovery_providers.dart';
import 'package:lekis/src/features/sources/sources_providers.dart';
import 'package:lekis/src/features/sync/sync_providers.dart';
import 'package:lekis/src/shell/app_shell.dart';
import 'package:lekis/src/shell/nav_bar_position.dart';
import 'package:lekis/src/shell/navigation_state.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

class _FakeSources extends SourcesNotifier {
  @override
  Future<List<SourceConfigDto>> build() async => const [
    SourceConfigDto(
      id: 7,
      kind: SourceKindDto.local,
      name: 'SONG',
      addresses: ['/song'],
      rootPath: '',
      options: {},
      enabled: true,
    ),
  ];
}

class _DisabledSync extends SyncController {
  @override
  Future<SyncUiState> build() async => const SyncUiState();
}

class _FixedNavPos extends NavBarPositionNotifier {
  @override
  NavBarPosition build() => NavBarPosition.bottom;

  @override
  Future<void> set(NavBarPosition value) async => state = value;
}

class _IdlePlayer extends PlaybackController {
  @override
  PlaybackUiState build() => const PlaybackUiState();
}

void main() {
  testWidgets('regression_audit: phone opens the restored folder', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    const saved = LastViewSnapshot(
      destination: LekisDestination.library,
      libraryScope: LibraryScope.local(),
      librarySegment: LibrarySegment.folders,
      folderSourceId: 7,
      folderSourceName: 'SONG',
      folderPath: 'Pop',
    );
    const roots = [FolderRootDto(sourceId: 7, name: 'SONG', trackCount: 50)];
    const listing = FolderListingDto(folders: [], trackCount: 50);
    final container = ProviderContainer.test(
      overrides: [
        lastViewStorageProvider.overrideWithValue(
          LastViewStorage(
            readSetting: (key) async =>
                key == SettingKeys.lastViewState ? saved.toJsonString() : null,
            writeSetting: (key, value) async {},
            folderRoots: () async => roots,
            listSources: () async => const [
              SourceConfigDto(
                id: 7,
                kind: SourceKindDto.local,
                name: 'SONG',
                addresses: ['/song'],
                rootPath: '',
                options: {},
                enabled: true,
              ),
            ],
            listFolder: (sourceId, path) async => listing,
            listPlugins: () async => const [],
          ),
        ),
        coreEventSourceProvider.overrideWithValue(const Stream.empty()),
        playbackProvider.overrideWith(_IdlePlayer.new),
        libraryIsEmptyProvider.overrideWith((_) async => false),
        sourcesProvider.overrideWith(_FakeSources.new),
        scopedFolderRootsProvider.overrideWith((ref, scope) async => roots),
        folderListingProvider.overrideWith((ref, key) async => listing),
        folderTracksListProvider.overrideWith((ref, key) {
          final list = PagedList<TrackRowDto>(fetch: (_, _) async => []);
          ref.onDispose(list.dispose);
          return list;
        }),
        syncControllerProvider.overrideWith(_DisabledSync.new),
        lanScannerProvider.overrideWithValue(() async => []),
        navBarPositionProvider.overrideWith(_FixedNavPos.new),
      ],
    );
    await restoreLastViewState(container);
    expect(container.read(selectedFolderProvider)?.path, 'Pop');
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(theme: lekisDarkTheme(), home: const AppShell()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(FoldersView), findsOneWidget);
    expect(
      find.text('Pop'),
      findsWidgets,
      reason:
          'Restored Pop but found ${find.byType(FolderRootsList).evaluate().length} root list(s)',
    );
  });

  group('Case #14: responsive folder restoration & navigation (390 / 800 / 1280)', () {
    ProviderContainer makeResponsiveContainer({
      required LastViewSnapshot saved,
      List<FolderRootDto> roots = const [
        FolderRootDto(sourceId: 7, name: 'SONG', trackCount: 50),
      ],
    }) {
      return ProviderContainer.test(
        overrides: [
          lastViewStorageProvider.overrideWithValue(
            LastViewStorage(
              readSetting: (key) async => key == SettingKeys.lastViewState
                  ? saved.toJsonString()
                  : null,
              writeSetting: (key, value) async {},
              folderRoots: () async => roots,
              listSources: () async => const [
                SourceConfigDto(
                  id: 7,
                  kind: SourceKindDto.local,
                  name: 'SONG',
                  addresses: ['/song'],
                  rootPath: '',
                  options: {},
                  enabled: true,
                ),
              ],
              listFolder: (sourceId, path) async => switch (path) {
                '' => const FolderListingDto(
                  folders: [
                    FolderEntryDto(name: 'Rock', path: 'Rock', trackCount: 30),
                    FolderEntryDto(name: 'Pop', path: 'Pop', trackCount: 20),
                  ],
                  trackCount: 0,
                ),
                'Rock' => const FolderListingDto(
                  folders: [
                    FolderEntryDto(
                      name: '90s',
                      path: 'Rock/90s',
                      trackCount: 15,
                    ),
                  ],
                  trackCount: 15,
                ),
                'Rock/90s' => const FolderListingDto(
                  folders: [],
                  trackCount: 15,
                ),
                'Pop' => const FolderListingDto(folders: [], trackCount: 20),
                _ => const FolderListingDto(folders: [], trackCount: 0),
              },
              listPlugins: () async => const [],
            ),
          ),
          coreEventSourceProvider.overrideWithValue(const Stream.empty()),
          playbackProvider.overrideWith(_IdlePlayer.new),
          libraryIsEmptyProvider.overrideWith((_) async => false),
          sourcesProvider.overrideWith(_FakeSources.new),
          scopedFolderRootsProvider.overrideWith((ref, scope) async => roots),
          folderListingProvider.overrideWith(
            (ref, key) async => switch (key.path) {
              '' => const FolderListingDto(
                folders: [
                  FolderEntryDto(name: 'Rock', path: 'Rock', trackCount: 30),
                  FolderEntryDto(name: 'Pop', path: 'Pop', trackCount: 20),
                ],
                trackCount: 0,
              ),
              'Rock' => const FolderListingDto(
                folders: [
                  FolderEntryDto(name: '90s', path: 'Rock/90s', trackCount: 15),
                ],
                trackCount: 15,
              ),
              'Rock/90s' => const FolderListingDto(folders: [], trackCount: 15),
              'Pop' => const FolderListingDto(folders: [], trackCount: 20),
              _ => const FolderListingDto(folders: [], trackCount: 0),
            },
          ),
          folderTracksListProvider.overrideWith((ref, key) {
            final list = PagedList<TrackRowDto>(fetch: (_, _) async => []);
            ref.onDispose(list.dispose);
            return list;
          }),
          syncControllerProvider.overrideWith(_DisabledSync.new),
          lanScannerProvider.overrideWithValue(() async => []),
          navBarPositionProvider.overrideWith(_FixedNavPos.new),
        ],
      );
    }

    testWidgets(
      'phone (390) restores nested folder, supports Back & breadcrumbs, and syncs selectedFolderProvider',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(tester.view.reset);

        const saved = LastViewSnapshot(
          destination: LekisDestination.library,
          libraryScope: LibraryScope.local(),
          librarySegment: LibrarySegment.folders,
          folderSourceId: 7,
          folderSourceName: 'SONG',
          folderPath: 'Rock/90s',
        );
        final container = makeResponsiveContainer(saved: saved);
        await restoreLastViewState(container);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(theme: lekisDarkTheme(), home: const AppShell()),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(FoldersView), findsOneWidget);
        expect(find.text('90s'), findsWidgets);
        expect(find.byType(FolderRootsList), findsNothing);
        expect(container.read(selectedFolderProvider)?.path, 'Rock/90s');

        // Back from Rock/90s -> Rock.
        await tester.tap(find.byKey(const ValueKey('folder-narrow.back')));
        await tester.pumpAndSettle();
        expect(container.read(selectedFolderProvider)?.path, 'Rock');
        expect(find.text('Rock'), findsWidgets);

        // Entering 90s again updates selectedFolderProvider.
        await tester.tap(find.text('90s'));
        await tester.pumpAndSettle();
        expect(container.read(selectedFolderProvider)?.path, 'Rock/90s');

        // Breadcrumb to source root SONG updates selectedFolderProvider to ''.
        await tester.tap(find.widgetWithText(TextButton, 'SONG'));
        await tester.pumpAndSettle();
        expect(container.read(selectedFolderProvider)?.path, '');

        // Back from source root SONG returns to FolderRootsList and clears selection.
        await tester.tap(find.byKey(const ValueKey('folder-narrow.back')));
        await tester.pumpAndSettle();
        expect(container.read(selectedFolderProvider), isNull);
        expect(find.byType(FolderRootsList), findsOneWidget);
      },
    );

    testWidgets(
      'preserves restored folder seamlessly across 390 <-> 800 <-> 1280 width transitions',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(tester.view.reset);

        const saved = LastViewSnapshot(
          destination: LekisDestination.library,
          libraryScope: LibraryScope.local(),
          librarySegment: LibrarySegment.folders,
          folderSourceId: 7,
          folderSourceName: 'SONG',
          folderPath: 'Pop',
        );
        final container = makeResponsiveContainer(saved: saved);
        await restoreLastViewState(container);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(theme: lekisDarkTheme(), home: const AppShell()),
          ),
        );
        await tester.pumpAndSettle();

        // 390 (phone): shows Pop inline inside FoldersView.
        expect(find.byType(FoldersView), findsOneWidget);
        expect(find.text('Pop'), findsWidgets);
        expect(find.byType(FolderRootsList), findsNothing);

        // Resize to 800 (medium): still shows Pop in narrow navigator.
        tester.view.physicalSize = const Size(800, 900);
        await tester.pumpAndSettle();
        expect(find.byType(FoldersView), findsOneWidget);
        expect(find.text('Pop'), findsWidgets);
        expect(find.byType(FolderRootsList), findsNothing);

        // Resize to 1280 (wide): switches cleanly to two-pane tree + tracks.
        tester.view.physicalSize = const Size(1280, 900);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('folder-tree-node:7:Pop')),
          findsOneWidget,
        );
        expect(container.read(selectedFolderProvider)?.path, 'Pop');

        // Navigate in wide mode to Rock, then shrink back to 390.
        await tester.tap(find.byKey(const ValueKey('folder-tree-node:7:Rock')));
        await tester.pumpAndSettle();
        expect(container.read(selectedFolderProvider)?.path, 'Rock');

        tester.view.physicalSize = const Size(390, 844);
        await tester.pumpAndSettle();
        expect(find.byType(FoldersView), findsOneWidget);
        expect(find.text('Rock'), findsWidgets);
        expect(find.byType(FolderRootsList), findsNothing);
      },
    );

    testWidgets(
      'invalid or out-of-scope selectedFolderProvider falls back to FolderRootsList on phone',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(tester.view.reset);

        const saved = LastViewSnapshot(
          destination: LekisDestination.library,
          libraryScope: LibraryScope.local(),
          librarySegment: LibrarySegment.folders,
          folderSourceId: 999,
          folderSourceName: 'Gone',
          folderPath: 'Missing',
        );
        final container = makeResponsiveContainer(saved: saved);
        // Simulate a stale in-memory selection for a removed source.
        container
            .read(selectedFolderProvider.notifier)
            .set(
              const FolderLocation(
                sourceId: 999,
                sourceName: 'Gone',
                path: 'Missing',
              ),
            );

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: lekisDarkTheme(),
              home: const Scaffold(body: FoldersView()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(FolderRootsList), findsOneWidget);
        expect(find.text('SONG'), findsOneWidget);
        expect(find.text('Missing'), findsNothing);
      },
    );
  });

  group('LastViewSnapshot JSON serialization', () {
    test('round-trips full navigation state', () {
      const snap = LastViewSnapshot(
        destination: LekisDestination.library,
        libraryScope: LibraryScope.nas(),
        librarySegment: LibrarySegment.folders,
        folderSourceId: 9,
        folderSourceName: 'NAS Music',
        folderPath: 'Rock/90s',
        settingsCategoryName: 'appearance',
        desktopSidePane: DesktopSidePane.queue,
      );
      final parsed = LastViewSnapshot.fromJsonString(snap.toJsonString());
      expect(parsed, snap);
    });

    test('handles plugin scope and corrupt JSON safely', () {
      const pluginSnap = LastViewSnapshot(
        destination: LekisDestination.library,
        libraryScope: LibraryScope.plugin('netease'),
        librarySegment: LibrarySegment.playlists,
      );
      expect(
        LastViewSnapshot.fromJsonString(pluginSnap.toJsonString()),
        pluginSnap,
      );

      expect(LastViewSnapshot.fromJsonString(null), isNull);
      expect(LastViewSnapshot.fromJsonString('not-json'), isNull);
      expect(LastViewSnapshot.fromJsonString('123'), isNull);

      final unknown = LastViewSnapshot.fromJsonString(
        '{"destination":"bogus","libraryScopeKind":"plugin","libraryPluginId":"","librarySegment":"nope"}',
      );
      expect(unknown, isNotNull);
      expect(unknown!.destination, LekisDestination.home);
      expect(unknown.libraryScope, const LibraryScope.local());
      expect(unknown.librarySegment, LibrarySegment.albums);
    });
  });

  group('restoreLastViewState', () {
    test('restores tab, library segment, folder path, live source name, and expands ancestors', () async {
      const saved = LastViewSnapshot(
        destination: LekisDestination.library,
        libraryScope: LibraryScope.local(),
        librarySegment: LibrarySegment.folders,
        folderSourceId: 7,
        folderSourceName: 'OldName',
        folderPath: 'Rock/90s',
        settingsCategoryName: 'appearance',
        desktopSidePane: DesktopSidePane.queue,
      );
      final store = <String, String>{
        SettingKeys.lastViewState: saved.toJsonString(),
      };

      final container = ProviderContainer(
        overrides: [
          lastViewStorageProvider.overrideWithValue(
            LastViewStorage(
              readSetting: (k) async => store[k],
              writeSetting: (k, v) async => store[k] = v,
              folderRoots: () async => const [
                FolderRootDto(sourceId: 7, name: 'SONG', trackCount: 2391),
              ],
              listSources: () async => const [
                SourceConfigDto(
                  id: 7,
                  kind: SourceKindDto.local,
                  name: 'SONG',
                  addresses: ['/song'],
                  rootPath: '',
                  options: {},
                  enabled: true,
                ),
              ],
              listFolder: (sourceId, path) async {
                if (sourceId == 7 && path == 'Rock/90s') {
                  return const FolderListingDto(folders: [], trackCount: 42);
                }
                return const FolderListingDto(folders: [], trackCount: 0);
              },
              listPlugins: () async => const [],
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      await restoreLastViewState(container);

      expect(container.read(rememberLastViewProvider), isTrue);
      expect(
        container.read(activeDestinationProvider),
        LekisDestination.library,
      );
      expect(container.read(librarySegmentProvider), LibrarySegment.folders);
      expect(
        container.read(selectedFolderProvider),
        const FolderLocation(sourceId: 7, sourceName: 'SONG', path: 'Rock/90s'),
      );
      // All ancestors along the path are expanded in the folder tree.
      final expanded = container.read(folderTreeExpansionProvider).expanded;
      expect(
        expanded,
        containsAll(<FolderKey>[
          (sourceId: 7, path: ''),
          (sourceId: 7, path: 'Rock'),
          (sourceId: 7, path: 'Rock/90s'),
        ]),
      );
      expect(
        container.read(selectedSettingsCategoryNameProvider),
        'appearance',
      );
      expect(container.read(desktopSidePaneProvider), DesktopSidePane.queue);
    });

    test('walks up to nearest existing parent folder when saved subfolder was deleted', () async {
      const saved = LastViewSnapshot(
        destination: LekisDestination.library,
        libraryScope: LibraryScope.local(),
        librarySegment: LibrarySegment.folders,
        folderSourceId: 7,
        folderSourceName: 'SONG',
        folderPath: 'Rock/DeletedAlbum',
      );
      final store = <String, String>{
        SettingKeys.lastViewState: saved.toJsonString(),
      };

      final container = ProviderContainer(
        overrides: [
          lastViewStorageProvider.overrideWithValue(
            LastViewStorage(
              readSetting: (k) async => store[k],
              writeSetting: (k, v) async => store[k] = v,
              folderRoots: () async => const [
                FolderRootDto(sourceId: 7, name: 'SONG', trackCount: 100),
              ],
              listSources: () async => const [
                SourceConfigDto(
                  id: 7,
                  kind: SourceKindDto.local,
                  name: 'SONG',
                  addresses: ['/song'],
                  rootPath: '',
                  options: {},
                  enabled: true,
                ),
              ],
              listFolder: (sourceId, path) async {
                if (path == 'Rock') {
                  return const FolderListingDto(
                    folders: [
                      FolderEntryDto(
                        name: 'Other',
                        path: 'Rock/Other',
                        trackCount: 10,
                      ),
                    ],
                    trackCount: 0,
                  );
                }
                return const FolderListingDto(folders: [], trackCount: 0);
              },
              listPlugins: () async => const [],
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      await restoreLastViewState(container);

      expect(
        container.read(selectedFolderProvider),
        const FolderLocation(sourceId: 7, sourceName: 'SONG', path: 'Rock'),
      );
    });

    test(
      'falls back cleanly to Folders root when saved source was removed',
      () async {
        const saved = LastViewSnapshot(
          destination: LekisDestination.library,
          libraryScope: LibraryScope.local(),
          librarySegment: LibrarySegment.folders,
          folderSourceId: 999,
          folderSourceName: 'Removed',
          folderPath: 'Sub',
        );
        final store = <String, String>{
          SettingKeys.lastViewState: saved.toJsonString(),
        };

        final container = ProviderContainer(
          overrides: [
            lastViewStorageProvider.overrideWithValue(
              LastViewStorage(
                readSetting: (k) async => store[k],
                writeSetting: (k, v) async => store[k] = v,
                folderRoots: () async => const [],
                listSources: () async => const [],
                listFolder: (_, _) async =>
                    const FolderListingDto(folders: [], trackCount: 0),
                listPlugins: () async => const [],
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        await restoreLastViewState(container);

        expect(
          container.read(activeDestinationProvider),
          LekisDestination.library,
        );
        expect(container.read(librarySegmentProvider), LibrarySegment.folders);
        expect(container.read(selectedFolderProvider), isNull);
      },
    );

    test('stays on Home when rememberLastView setting is false', () async {
      const saved = LastViewSnapshot(
        destination: LekisDestination.library,
        librarySegment: LibrarySegment.folders,
      );
      final store = <String, String>{
        SettingKeys.rememberLastView: 'false',
        SettingKeys.lastViewState: saved.toJsonString(),
      };

      final container = ProviderContainer(
        overrides: [
          lastViewStorageProvider.overrideWithValue(
            LastViewStorage(
              readSetting: (k) async => store[k],
              writeSetting: (k, v) async => store[k] = v,
              folderRoots: () async => const [],
              listSources: () async => const [],
              listFolder: (_, _) async =>
                  const FolderListingDto(folders: [], trackCount: 0),
              listPlugins: () async => const [],
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      await restoreLastViewState(container);

      expect(container.read(rememberLastViewProvider), isFalse);
      expect(container.read(activeDestinationProvider), LekisDestination.home);
      expect(container.read(librarySegmentProvider), LibrarySegment.albums);
    });

    test('honors explicit startTabOverride over saved destination', () async {
      const saved = LastViewSnapshot(destination: LekisDestination.settings);
      final store = <String, String>{
        SettingKeys.lastViewState: saved.toJsonString(),
      };
      final container = ProviderContainer(
        overrides: [
          lastViewStorageProvider.overrideWithValue(
            LastViewStorage(
              readSetting: (k) async => store[k],
              writeSetting: (k, v) async => store[k] = v,
              folderRoots: () async => const [],
              listSources: () async => const [],
              listFolder: (_, _) async =>
                  const FolderListingDto(folders: [], trackCount: 0),
              listPlugins: () async => const [],
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      await restoreLastViewState(container, startTabOverride: 'search');
      expect(
        container.read(activeDestinationProvider),
        isNot(LekisDestination.settings),
      );
    });
  });

  group('Persistence controller & AppShell widget integration', () {
    testWidgets(
      'AppShell opens directly on restored Library -> Folders view and saves subsequent navigation',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(1280, 800);
        addTearDown(tester.view.reset);

        const initial = LastViewSnapshot(
          destination: LekisDestination.library,
          libraryScope: LibraryScope.local(),
          librarySegment: LibrarySegment.folders,
          folderSourceId: 7,
          folderSourceName: 'SONG',
          folderPath: 'Pop',
        );
        final store = <String, String>{
          SettingKeys.lastViewState: initial.toJsonString(),
        };

        final container = ProviderContainer(
          overrides: [
            lastViewStorageProvider.overrideWithValue(
              LastViewStorage(
                readSetting: (k) async => store[k],
                writeSetting: (k, v) async => store[k] = v,
                folderRoots: () async => const [
                  FolderRootDto(sourceId: 7, name: 'SONG', trackCount: 50),
                ],
                listSources: () async => const [
                  SourceConfigDto(
                    id: 7,
                    kind: SourceKindDto.local,
                    name: 'SONG',
                    addresses: ['/song'],
                    rootPath: '',
                    options: {},
                    enabled: true,
                  ),
                ],
                listFolder: (sourceId, path) async => switch (path) {
                  '' => const FolderListingDto(
                    folders: [
                      FolderEntryDto(name: 'Pop', path: 'Pop', trackCount: 50),
                    ],
                    trackCount: 0,
                  ),
                  'Pop' => const FolderListingDto(folders: [], trackCount: 50),
                  _ => const FolderListingDto(folders: [], trackCount: 0),
                },
                listPlugins: () async => const [],
              ),
            ),
            coreEventSourceProvider.overrideWithValue(const Stream.empty()),
            libraryIsEmptyProvider.overrideWith((_) async => false),
            sourcesProvider.overrideWith(_FakeSources.new),
            scopedFolderRootsProvider.overrideWith(
              (ref, scope) async => const [
                FolderRootDto(sourceId: 7, name: 'SONG', trackCount: 50),
              ],
            ),
            folderListingProvider.overrideWith((ref, key) async {
              return switch (key.path) {
                '' => const FolderListingDto(
                  folders: [
                    FolderEntryDto(name: 'Pop', path: 'Pop', trackCount: 50),
                  ],
                  trackCount: 0,
                ),
                'Pop' => const FolderListingDto(folders: [], trackCount: 50),
                _ => const FolderListingDto(folders: [], trackCount: 0),
              };
            }),
            folderTracksListProvider.overrideWith((ref, key) {
              final list = PagedList<TrackRowDto>(fetch: (_, _) async => []);
              ref.onDispose(list.dispose);
              return list;
            }),
            syncControllerProvider.overrideWith(_DisabledSync.new),
            lanScannerProvider.overrideWithValue(() async => []),
            navBarPositionProvider.overrideWith(_FixedNavPos.new),
          ],
        );
        addTearDown(container.dispose);

        await restoreLastViewState(container);
        final persistence = container.read(lastViewPersistenceProvider);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(theme: lekisDarkTheme(), home: const AppShell()),
          ),
        );
        await tester.pumpAndSettle();

        // AppShell landed directly on Library -> Folders with SONG/Pop visible.
        expect(
          find.byKey(const ValueKey('folder-tree-node:7:Pop')),
          findsOneWidget,
        );

        // Switching to Settings and triggering lifecycle hidden flushes immediately
        // without waiting for the 250 ms debounce timer.
        container
            .read(activeDestinationProvider.notifier)
            .set(LekisDestination.settings);
        persistence.didChangeAppLifecycleState(AppLifecycleState.hidden);
        await tester.pump();
        final savedAfter = LastViewSnapshot.fromJsonString(
          store[SettingKeys.lastViewState],
        );
        expect(savedAfter?.destination, LekisDestination.settings);
      },
    );

    testWidgets(
      'Appearance settings shows restore-last-view toggle enabled by default and persists changes',
      (tester) async {
        final store = <String, String>{};
        final container = ProviderContainer(
          overrides: [
            lastViewStorageProvider.overrideWithValue(
              LastViewStorage(
                readSetting: (k) async => store[k],
                writeSetting: (k, v) async => store[k] = v,
                folderRoots: () async => const [],
                listSources: () async => const [],
                listFolder: (_, _) async =>
                    const FolderListingDto(folders: [], trackCount: 0),
                listPlugins: () async => const [],
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: lekisDarkTheme(),
              home: SettingsCategoryPage(category: SettingsCategory.appearance),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final tile = find.byKey(const ValueKey('settings-remember-last-view'));
        await tester.scrollUntilVisible(tile, 200);
        await tester.pumpAndSettle();
        expect(tile, findsOneWidget);
        expect(container.read(rememberLastViewProvider), isTrue);

        await tester.tap(tile);
        await tester.pumpAndSettle();
        expect(container.read(rememberLastViewProvider), isFalse);
        expect(store[SettingKeys.rememberLastView], 'false');
      },
    );
  });
}
