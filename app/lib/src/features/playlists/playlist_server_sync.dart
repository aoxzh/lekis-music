// MediaServer 歌单双向同步 UI 流程（阶段 A 收口）：
// - 从媒体服务器（OpenSubsonic / Jellyfin / Emby / Plex）主动拉取并关联远端歌单；
// - 把本地普通歌单推送创建到指定媒体服务器，并建立后续增删改双向写回绑定。

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/bridge/core_api.dart' as core;
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/playlists/playlist_actions.dart';
import 'package:lekis/src/features/playlists/playlist_providers.dart';
import 'package:lekis/src/features/playlists/playlist_strings.dart';
import 'package:lekis/src/features/sources/source_kind_info.dart';
import 'package:lekis/src/features/sources/sources_providers.dart';
import 'package:lekis/src/theme/tokens.dart';
import 'package:lekis/src/widgets/adaptive_panel.dart';
import 'package:material_ui/material_ui.dart';

/// 是否为支持歌单双向同步的媒体服务器音源类型。
bool isMediaServerKind(SourceKindDto kind) => switch (kind) {
  SourceKindDto.openSubsonic ||
  SourceKindDto.jellyfin ||
  SourceKindDto.emby ||
  SourceKindDto.plex => true,
  _ => false,
};

/// 过滤出已启用且有持久化 ID 的媒体服务器音源。
List<SourceConfigDto> filterMediaServerSources(
  Iterable<SourceConfigDto> sources,
) => [
  for (final source in sources)
    if (source.enabled && source.id != null && isMediaServerKind(source.kind))
      source,
];

/// 当前已配置的媒体服务器音源列表。
final mediaServerSourcesProvider = Provider<List<SourceConfigDto>>((ref) {
  final sources = ref.watch(sourcesProvider).value;
  if (sources == null) return const [];
  return filterMediaServerSources(sources);
});

/// 可在测试中替换的媒体服务器歌单同步接口。
abstract interface class PlaylistServerSyncApi {
  Future<int> syncSourcePlaylists(int sourceId);
  Future<String> pushPlaylistToSource(int playlistId, int sourceId);
}

class RustPlaylistServerSyncApi implements PlaylistServerSyncApi {
  const RustPlaylistServerSyncApi();

  @override
  Future<int> syncSourcePlaylists(int sourceId) =>
      core.syncSourcePlaylists(sourceId: sourceId);

  @override
  Future<String> pushPlaylistToSource(int playlistId, int sourceId) =>
      core.pushPlaylistToSource(playlistId: playlistId, sourceId: sourceId);
}

final playlistServerSyncApiProvider = Provider<PlaylistServerSyncApi>(
  (ref) => const RustPlaylistServerSyncApi(),
);

void _showSnack(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

/// 弹窗选择目标媒体服务器；`allowAll == true` 且多于 1 个服务器时额外提供「全部同步」。
Future<List<SourceConfigDto>?> _pickMediaServers(
  BuildContext context,
  List<SourceConfigDto> servers, {
  required String title,
  String? description,
  bool allowAll = false,
}) => showLekisPanel<List<SourceConfigDto>>(
  context,
  builder: (panel) => LekisPanel(
    title: title,
    body: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (description != null) ...[
          Text(
            description,
            style: Theme.of(panel).textTheme.bodySmall?.copyWith(
              color: Theme.of(panel).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: LekisSpacing.md),
        ],
        if (allowAll && servers.length > 1) ...[
          ListTile(
            leading: const Icon(Icons.sync_rounded),
            title: Text(PlaylistStrings.syncAllServers),
            subtitle: Text(PlaylistStrings.serverCount(servers.length)),
            onTap: () => Navigator.of(panel).pop(servers),
          ),
          const Divider(height: 1),
        ],
        for (final server in servers)
          ListTile(
            leading: Icon(server.kind.icon),
            title: Text(server.name),
            subtitle: Text(server.kind.label),
            onTap: () => Navigator.of(panel).pop([server]),
          ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(panel).pop(),
        child: Text(PlaylistStrings.cancel),
      ),
    ],
  ),
);

/// 从媒体服务器拉取并关联远端歌单。
Future<void> syncServerPlaylistsFlow(
  BuildContext context,
  WidgetRef ref,
) async {
  final servers = ref.read(mediaServerSourcesProvider);
  if (servers.isEmpty) {
    _showSnack(context, PlaylistStrings.noMediaServers);
    return;
  }
  final targets = servers.length == 1
      ? servers
      : await _pickMediaServers(
          context,
          servers,
          title: PlaylistStrings.syncFromServerTitle,
          description: PlaylistStrings.syncFromServerHint,
          allowAll: true,
        );
  if (targets == null || targets.isEmpty || !context.mounted) return;

  final api = ref.read(playlistServerSyncApiProvider);
  var totalSynced = 0;
  var failed = 0;
  Object? lastError;
  for (final server in targets) {
    try {
      totalSynced += await api.syncSourcePlaylists(server.id!.toInt());
    } catch (e) {
      failed++;
      lastError = e;
    }
  }
  if (!context.mounted) return;
  ref.invalidate(playlistsProvider);
  if (failed == targets.length && lastError != null) {
    showPlaylistError(context, lastError);
    return;
  }
  final label = targets.length == 1 ? targets.first.name : null;
  _showSnack(
    context,
    PlaylistStrings.syncedServerPlaylists(
      totalSynced,
      serverName: label,
      failedServers: failed,
    ),
  );
}

/// 把本地普通歌单推送创建到选定媒体服务器并建立双向写回绑定。
Future<void> pushPlaylistToServerFlow(
  BuildContext context,
  WidgetRef ref,
  PlaylistDto playlist,
) async {
  final servers = ref.read(mediaServerSourcesProvider);
  if (servers.isEmpty) {
    _showSnack(context, PlaylistStrings.noMediaServers);
    return;
  }
  final chosen = await _pickMediaServers(
    context,
    servers,
    title: PlaylistStrings.pushToServerTitle,
    description: PlaylistStrings.pushToServerHint(playlist.name),
  );
  if (chosen == null || chosen.isEmpty || !context.mounted) return;

  final server = chosen.first;
  final api = ref.read(playlistServerSyncApiProvider);
  try {
    await api.pushPlaylistToSource(
      playlist.id.toInt(),
      server.id!.toInt(),
    );
    if (!context.mounted) return;
    ref.invalidate(playlistsProvider);
    ref.invalidate(playlistProvider(playlist.id.toInt()));
    _showSnack(
      context,
      PlaylistStrings.pushedPlaylistToServer(playlist.name, server.name),
    );
  } catch (e) {
    if (context.mounted) showPlaylistError(context, e);
  }
}
