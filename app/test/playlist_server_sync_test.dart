import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/playlists/playlist_providers.dart';
import 'package:lekis/src/features/playlists/playlist_server_sync.dart';
import 'package:lekis/src/features/playlists/playlists_view.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

class _FakeServerSyncApi implements PlaylistServerSyncApi {
  final List<int> syncedSources = [];
  final List<(int, int)> pushed = [];
  int syncReturnCount = 3;

  @override
  Future<int> syncSourcePlaylists(int sourceId) async {
    syncedSources.add(sourceId);
    return syncReturnCount;
  }

  @override
  Future<String> pushPlaylistToSource(int playlistId, int sourceId) async {
    pushed.add((playlistId, sourceId));
    return 'remote-$playlistId-$sourceId';
  }
}

SourceConfigDto _source(
  int? id,
  SourceKindDto kind,
  String name, {
  bool enabled = true,
}) => SourceConfigDto(
  id: id,
  kind: kind,
  name: name,
  addresses: const ['https://music.example.com'],
  rootPath: '/',
  options: const {},
  enabled: enabled,
);

PlaylistDto _playlist(int id, String name) => PlaylistDto(
  id: id,
  uid: 'pl-$id',
  name: name,
  kind: PlaylistKindDto.static_,
  trackCount: 4,
  createdAt: 1,
  updatedAt: 2,
);

void main() {
  test(
    'filterMediaServerSources keeps only enabled media servers with ids',
    () {
      final result = filterMediaServerSources([
        _source(1, SourceKindDto.local, 'Local'),
        _source(2, SourceKindDto.smb, 'NAS'),
        _source(3, SourceKindDto.openSubsonic, 'Navidrome'),
        _source(4, SourceKindDto.jellyfin, 'Jellyfin'),
        _source(5, SourceKindDto.emby, 'Emby', enabled: false),
        _source(null, SourceKindDto.plex, 'Unsaved Plex'),
        _source(6, SourceKindDto.plex, 'Plex'),
      ]);
      expect(result.map((s) => s.name).toList(), [
        'Navidrome',
        'Jellyfin',
        'Plex',
      ]);
    },
  );

  testWidgets(
    'PlaylistsView hides sync button without servers and syncs single server directly',
    (tester) async {
      final api = _FakeServerSyncApi();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            playlistsProvider.overrideWith((ref) async => const []),
            mediaServerSourcesProvider.overrideWithValue(const []),
            playlistServerSyncApiProvider.overrideWithValue(api),
          ],
          child: MaterialApp(
            theme: lekisDarkTheme(),
            home: const Scaffold(body: PlaylistsView()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('playlists.sync-server')), findsNothing);

      final navidrome = _source(7, SourceKindDto.openSubsonic, 'Navidrome');
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            playlistsProvider.overrideWith((ref) async => const []),
            mediaServerSourcesProvider.overrideWithValue([navidrome]),
            playlistServerSyncApiProvider.overrideWithValue(api),
          ],
          child: MaterialApp(
            theme: lekisDarkTheme(),
            home: const Scaffold(body: PlaylistsView()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final button = find.byKey(const ValueKey('playlists.sync-server'));
      expect(button, findsOneWidget);
      await tester.tap(button);
      await tester.pumpAndSettle();

      expect(api.syncedSources, [7]);
      expect(find.textContaining('Navidrome'), findsOneWidget);
    },
  );

  testWidgets('pushPlaylistToServerFlow lets user choose a media server', (
    tester,
  ) async {
    final api = _FakeServerSyncApi();
    final servers = [
      _source(10, SourceKindDto.openSubsonic, 'Navidrome'),
      _source(11, SourceKindDto.jellyfin, 'Home Jellyfin'),
    ];
    final playlist = _playlist(42, 'Late Night');

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          playlistsProvider.overrideWith((ref) async => [playlist]),
          mediaServerSourcesProvider.overrideWithValue(servers),
          playlistServerSyncApiProvider.overrideWithValue(api),
        ],
        child: MaterialApp(
          theme: lekisDarkTheme(),
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => FilledButton(
                onPressed: () =>
                    pushPlaylistToServerFlow(context, ref, playlist),
                child: const Text('Push'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Push'));
    await tester.pumpAndSettle();

    expect(find.text('Navidrome'), findsOneWidget);
    expect(find.text('Home Jellyfin'), findsOneWidget);

    await tester.tap(find.text('Home Jellyfin'));
    await tester.pumpAndSettle();

    expect(api.pushed, [(42, 11)]);
    expect(find.textContaining('Home Jellyfin'), findsOneWidget);
  });
}
