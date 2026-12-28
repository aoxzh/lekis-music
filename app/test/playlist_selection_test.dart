import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge.dart' show Int64List;
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/features/library/library_providers.dart';
import 'package:lekis/src/features/playlists/playlist_actions.dart';
import 'package:lekis/src/features/playlists/playlist_detail_page.dart';
import 'package:lekis/src/features/playlists/playlist_providers.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/rust/frb_generated.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('scoped playlist keeps order and duplicate matching entries', () async {
    const playlist = PlaylistDto(
      id: 8,
      uid: 'mixed',
      name: 'Mixed',
      kind: PlaylistKindDto.static_,
      trackCount: 4,
      createdAt: 0,
      updatedAt: 0,
    );
    final rows = [
      for (final id in [3, 2, 1, 3])
        TrackRowDto(
          id: id,
          title: '$id',
          artistLine: '',
          durationMs: BigInt.zero,
          loved: false,
          isLocal: true,
        ),
    ];
    final container = ProviderContainer.test(
      overrides: [
        playlistProvider(8).overrideWith((ref) async => playlist),
        playlistEntriesProvider(8).overrideWith(
          (ref) async => [
            for (final (index, row) in rows.indexed)
              PlaylistEntryDto(
                itemUid: 'item-$index',
                trackUid: '${row.id}',
                positionKey: '$index',
                addedAt: 0,
                track: row,
              ),
          ],
        ),
        playlistSourceFilterProvider.overrideWithValue(({
          required scope,
          required trackIds,
        }) async {
          expect(trackIds.map((id) => id.toInt()), [3, 2, 1, 3]);
          return Int64List.fromList(
            scope == const TrackSourceScopeDto.local() ? [1, 3] : [2],
          );
        }),
      ],
    );
    for (final (scope, ids) in [
      (const LibraryScope.local(), [3, 1, 3]),
      (const LibraryScope.nas(), [2]),
    ]) {
      final list = await container.read(
        scopedPlaylistTracksProvider((scope: scope, playlistId: 8)).future,
      );
      expect(list.map((row) => row.id), ids);
    }
  });

  testWidgets(
    'selecting filtered entries preserves selections outside the filter',
    (tester) async {
      tester.view.physicalSize = const Size(1000, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const playlist = PlaylistDto(
        id: 1,
        uid: 'playlist',
        name: 'Library mix',
        kind: PlaylistKindDto.static_,
        trackCount: 8,
        createdAt: 0,
        updatedAt: 0,
      );
      final entries = List.generate(
        8,
        (index) => PlaylistEntryDto(
          itemUid: 'item-$index',
          trackUid: index < 2 ? 'repeat' : 'track-$index',
          positionKey: 'pos-$index',
          addedAt: 0,
          track: TrackRowDto(
            id: index < 2 ? 0 : index,
            title: index < 2 ? 'Repeated' : 'Other $index',
            artistLine: 'Artist',
            durationMs: BigInt.zero,
            loved: false,
            isLocal: true,
          ),
        ),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            playlistProvider(1).overrideWith((ref) async => playlist),
            playlistsProvider.overrideWith((ref) async => [playlist]),
            playlistEntriesProvider(1).overrideWith((ref) async => entries),
          ],
          child: LekisLocale(
            locale: const Locale('en'),
            child: MaterialApp(
              theme: lekisLightTheme(),
              home: const PlaylistDetailPage(playlistId: 1),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.longPress(find.text('Other 2'));
      await tester.pumpAndSettle();
      expect(find.text('1 selected'), findsOneWidget);
      final filter = find.byType(TextField);
      await tester.enterText(filter, 'Repeated');
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Select all 2 listed entries'));
      await tester.pumpAndSettle();
      expect(find.text('3 selected'), findsOneWidget);
      await tester.tap(find.byTooltip('Deselect 2 listed entries'));
      await tester.pumpAndSettle();
      expect(find.text('1 selected'), findsOneWidget);
      await tester.enterText(filter, 'no match');
      await tester.pumpAndSettle();
      final selectAll = find.ancestor(
        of: find.byIcon(Icons.select_all_rounded),
        matching: find.byType(IconButton),
      );
      expect(tester.widget<IconButton>(selectAll).onPressed, isNull);
      await tester.enterText(filter, '');
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Select all 8 listed entries'));
      await tester.pumpAndSettle();
      expect(find.text('8 selected'), findsOneWidget);
    },
  );

  testWidgets(
    'colliding positionKey entries select and key independently by itemUid',
    (tester) async {
      tester.view.physicalSize = const Size(1000, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      const playlist = PlaylistDto(
        id: 2,
        uid: 'pl-collision',
        name: 'Synced Playlist',
        kind: PlaylistKindDto.static_,
        trackCount: 6,
        createdAt: 0,
        updatedAt: 0,
      );
      final entries = <PlaylistEntryDto>[
        // Same positionKey + same trackUid, distinct itemUid.
        PlaylistEntryDto(
          itemUid: 'uid-dup-1',
          trackUid: 'track-dup',
          positionKey: 'shared-pos',
          addedAt: 0,
          track: TrackRowDto(
            id: 101,
            title: 'Duplicate Song',
            artistLine: 'Artist A',
            durationMs: BigInt.from(180000),
            loved: false,
            isLocal: true,
          ),
        ),
        PlaylistEntryDto(
          itemUid: 'uid-dup-2',
          trackUid: 'track-dup',
          positionKey: 'shared-pos',
          addedAt: 1,
          track: TrackRowDto(
            id: 101,
            title: 'Duplicate Song',
            artistLine: 'Artist A',
            durationMs: BigInt.from(180000),
            loved: false,
            isLocal: true,
          ),
        ),
        // Same positionKey + different trackUids, distinct itemUid.
        PlaylistEntryDto(
          itemUid: 'uid-alpha',
          trackUid: 'track-alpha',
          positionKey: 'collide-diff',
          addedAt: 2,
          track: TrackRowDto(
            id: 102,
            title: 'Alpha Track',
            artistLine: 'Artist B',
            durationMs: BigInt.from(190000),
            loved: false,
            isLocal: true,
          ),
        ),
        PlaylistEntryDto(
          itemUid: 'uid-beta',
          trackUid: 'track-beta',
          positionKey: 'collide-diff',
          addedAt: 3,
          track: TrackRowDto(
            id: 103,
            title: 'Beta Track',
            artistLine: 'Artist C',
            durationMs: BigInt.from(200000),
            loved: false,
            isLocal: true,
          ),
        ),
        // Two missing entries colliding on positionKey with distinct itemUid.
        const PlaylistEntryDto(
          itemUid: 'uid-miss-1',
          trackUid: 'missing-1',
          positionKey: 'collide-missing',
          addedAt: 4,
        ),
        const PlaylistEntryDto(
          itemUid: 'uid-miss-2',
          trackUid: 'missing-2',
          positionKey: 'collide-missing',
          addedAt: 5,
        ),
      ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            playlistProvider(2).overrideWith((ref) async => playlist),
            playlistsProvider.overrideWith((ref) async => [playlist]),
            playlistEntriesProvider(2).overrideWith((ref) async => entries),
            trackArtworkProvider.overrideWith((ref, id) async => null),
          ],
          child: LekisLocale(
            locale: const Locale('en'),
            child: MaterialApp(
              theme: lekisLightTheme(),
              home: const PlaylistDetailPage(playlistId: 2),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Missing entries have distinct ValueKeys based on itemUid.
      expect(
        find.byKey(const ValueKey('playlist.missing.uid-miss-1')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('playlist.missing.uid-miss-2')),
        findsOneWidget,
      );

      // Selecting the first duplicate selects ONLY 1 row (not both).
      await tester.longPress(find.text('Duplicate Song').first);
      await tester.pumpAndSettle();
      expect(find.text('1 selected'), findsOneWidget);

      // Selecting Alpha then Beta (same positionKey, different trackUid) keeps
      // BOTH selected -> 3 selected total.
      await tester.tap(find.text('Alpha Track'));
      await tester.pumpAndSettle();
      expect(find.text('2 selected'), findsOneWidget);

      await tester.tap(find.text('Beta Track'));
      await tester.pumpAndSettle();
      expect(find.text('3 selected'), findsOneWidget);

      // Selecting first missing entry increments to 4 without colliding.
      await tester.tap(
        find.byKey(const ValueKey('playlist.missing.uid-miss-1')),
      );
      await tester.pumpAndSettle();
      expect(find.text('4 selected'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'sortPlaylistFlow compares itemUid so colliding positionKeys still trigger sort',
    (tester) async {
      final fakeApi = _SortMoveFakeApi();
      RustLib.initMock(api: fakeApi);
      addTearDown(RustLib.dispose);

      const playlist = PlaylistDto(
        id: 9,
        uid: 'pl-sort',
        name: 'Sort Collide',
        kind: PlaylistKindDto.static_,
        trackCount: 2,
        createdAt: 0,
        updatedAt: 0,
      );
      final rows = [
        PlaylistEntryDto(
          itemUid: 'uid-z',
          trackUid: 'track-z',
          positionKey: 'same-pos',
          addedAt: 0,
          track: TrackRowDto(
            id: 1,
            title: 'Zeta',
            artistLine: 'Artist',
            durationMs: BigInt.from(180000),
            loved: false,
            isLocal: true,
          ),
        ),
        PlaylistEntryDto(
          itemUid: 'uid-a',
          trackUid: 'track-a',
          positionKey: 'same-pos',
          addedAt: 1,
          track: TrackRowDto(
            id: 2,
            title: 'Alpha',
            artistLine: 'Artist',
            durationMs: BigInt.from(180000),
            loved: false,
            isLocal: true,
          ),
        ),
      ];

      await tester.pumpWidget(
        ProviderScope(
          child: LekisLocale(
            locale: const Locale('en'),
            child: MaterialApp(
              theme: lekisLightTheme(),
              home: Scaffold(
                body: Consumer(
                  builder: (context, ref, _) => ElevatedButton(
                    onPressed: () => sortPlaylistFlow(
                      context,
                      ref,
                      playlist,
                      rows,
                      PlaylistSortMode.title,
                    ),
                    child: const Text('Sort By Title'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Sort By Title'));
      await tester.pumpAndSettle();

      // Must show confirm dialog (NOT falsely claim "Already sorted").
      expect(find.text('Sort Playlist'), findsOneWidget);
      await tester.tap(find.text('Sort Playlist'));
      await tester.pumpAndSettle();

      expect(fakeApi.movedItemUids, ['uid-a', 'uid-z']);
    },
  );
}

class _SortMoveFakeApi implements RustLibApi {
  final movedItemUids = <String>[];

  @override
  Future<void> crateApiCorePlaylistsMovePlaylistItem({
    required int playlistId,
    required String positionKey,
    String? beforeKey,
    String? afterKey,
  }) async {
    movedItemUids.add(positionKey);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
