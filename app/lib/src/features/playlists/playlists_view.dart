// 歌单列表：普通歌单 + 智能歌单。

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/features/library/library_actions.dart';
import 'package:lekis/src/features/library/library_providers.dart';
import 'package:lekis/src/features/library/widgets/page_gutter.dart';
import 'package:lekis/src/features/playlists/external_playlist_import_sheet.dart';
import 'package:lekis/src/features/playlists/playlist_actions.dart';
import 'package:lekis/src/features/playlists/playlist_cover.dart';
import 'package:lekis/src/features/playlists/playlist_detail_page.dart';
import 'package:lekis/src/features/playlists/playlist_m3u.dart';
import 'package:lekis/src/features/playlists/playlist_providers.dart';
import 'package:lekis/src/features/playlists/playlist_server_sync.dart';
import 'package:lekis/src/features/playlists/smart_playlist_editor_page.dart';
import 'package:lekis/src/features/playlists/smart_rules_model.dart';
import 'package:lekis/src/bridge/core_api.dart' as core;
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:lekis/src/widgets/mascot.dart';
import 'package:lekis/src/widgets/skeleton.dart';
import 'package:lekis/src/widgets/action_menu.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lekis/src/features/playlists/playlist_strings.dart';

import '../../l10n/app_l10n.dart';
import '../plugins/online_collections_page.dart';

class PlaylistsView extends ConsumerWidget {
  const PlaylistsView({super.key, this.scope});

  final LibraryScope? scope;

  Future<void> _create(
    BuildContext context,
    WidgetRef ref, {
    required bool smart,
  }) async {
    final name = await askPlaylistName(
      context,
      title: smart
          ? PlaylistStrings.newSmartPlaylist
          : PlaylistStrings.newPlaylist,
      confirm: PlaylistStrings.create,
    );
    if (name == null || !context.mounted) return;
    try {
      final id = await core.createPlaylist(name: name);
      if (smart) {
        await core.setPlaylistRules(
          playlistId: id,
          rules: smartBuildRules(root: smartEmptyGroup(RuleGroupKindDto.all)),
        );
        if (!context.mounted) return;
        Navigator.of(context)
            .push(SmartPlaylistEditorPage.route(id, name: name));
      } else {
        if (!context.mounted) return;
        Navigator.of(context).push(PlaylistDetailPage.route(id, scope: scope));
      }
    } catch (e) {
      if (context.mounted) showPlaylistError(context, e);
    }
  }

  Future<void> _import(BuildContext context, WidgetRef ref) async {
    await importPlaylistM3uFlow(context, ref, scope: scope);
  }

  Future<void> _importExternal(BuildContext context, WidgetRef ref) async {
    await showExternalPlaylistImportSheet(context, ref, scope: scope);
  }

  Future<void> _createFolder(BuildContext context, WidgetRef ref) async {
    final container = ProviderScope.containerOf(context, listen: false);
    final name = await askPlaylistName(
      context,
      title: context.l10n.arb.playlistNewPlaylistFolder,
      confirm: PlaylistStrings.create,
    );
    if (name == null || !context.mounted) return;
    try {
      await core.createPlaylistFolder(name: name);
      container.invalidate(playlistFoldersProvider);
    } catch (e) {
      if (context.mounted) showPlaylistError(context, e);
    }
  }

  Future<void> _renameFolder(
    BuildContext context,
    WidgetRef ref,
    PlaylistFolderDto folder,
  ) async {
    final container = ProviderScope.containerOf(context, listen: false);
    final name = await askPlaylistName(
      context,
      title: context.l10n.arb.playlistRenameFolder,
      initial: folder.name,
      confirm: PlaylistStrings.save,
    );
    if (name == null || !context.mounted) return;
    try {
      await core.renamePlaylistFolder(uid: folder.uid, name: name);
      container.invalidate(playlistFoldersProvider);
    } catch (e) {
      if (context.mounted) showPlaylistError(context, e);
    }
  }

  Future<void> _deleteFolder(
    BuildContext context,
    WidgetRef ref,
    PlaylistFolderDto folder,
  ) async {
    final container = ProviderScope.containerOf(context, listen: false);
    try {
      await core.deletePlaylistFolder(uid: folder.uid);
      container.invalidate(playlistFoldersProvider);
      container.invalidate(playlistsProvider);
    } catch (e) {
      if (context.mounted) showPlaylistError(context, e);
    }
  }

  Future<void> _moveToFolder(
    BuildContext context,
    WidgetRef ref,
    PlaylistDto playlist,
    List<PlaylistFolderDto> folders,
  ) async {
    final container = ProviderScope.containerOf(context, listen: false);
    const rootSentinel = '__root__';
    final picked = await showLekisActionList<String>(
      context,
      title: context.l10n.arb.playlistMoveToFolder,
      actions: [
        LekisMenuAction(
          rootSentinel,
          Icons.folder_off_outlined,
          context.l10n.arb.playlistRootNoFolder,
          enabled: playlist.folderUid != null,
        ),
        for (final folder in folders)
          LekisMenuAction(
            folder.uid,
            Icons.folder_outlined,
            folder.name,
            enabled: playlist.folderUid != folder.uid,
          ),
      ],
    );
    if (picked == null || !context.mounted) return;
    try {
      await core.setPlaylistFolder(
        playlistId: playlist.id,
        folderUid: picked == rootSentinel ? null : picked,
      );
      container.invalidate(playlistsProvider);
      container.invalidate(playlistFoldersProvider);
    } catch (e) {
      if (context.mounted) showPlaylistError(context, e);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    final gutter = pageGutterOf(context);
    final playlists = ref.watch(playlistsProvider);
    final folders =
        ref.watch(playlistFoldersProvider).value ?? const <PlaylistFolderDto>[];
    final mediaServers = ref.watch(mediaServerSourcesProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            gutter,
            LekisSpacing.sm,
            gutter,
            LekisSpacing.sm,
          ),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: LekisSpacing.md,
            runSpacing: LekisSpacing.sm,
            children: [
              Text(
                PlaylistStrings.myPlaylists,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              Wrap(
                spacing: LekisSpacing.sm,
                runSpacing: LekisSpacing.xs,
                children: [
                  OutlinedButton.icon(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            OnlineCollectionsPage(pluginId: scope?.pluginId),
                      ),
                    ),
                    icon: const Icon(Icons.public_rounded),
                    label: Text(context.l10n.arb.playlistOnlineCollections),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _create(context, ref, smart: false),
                    icon: const Icon(Icons.playlist_add_rounded),
                    label: Text(PlaylistStrings.newPlaylist),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: () => _create(context, ref, smart: true),
                    icon: const Icon(Icons.auto_awesome_rounded),
                    label: Text(PlaylistStrings.newSmartPlaylist),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _createFolder(context, ref),
                    icon: const Icon(Icons.create_new_folder_outlined),
                    label: Text(context.l10n.arb.playlistNewFolder),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _import(context, ref),
                    icon: const Icon(Icons.file_open_rounded),
                    label: Text(PlaylistStrings.importPlaylist),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _importExternal(context, ref),
                    icon: const Icon(Icons.library_add_rounded),
                    label: Text(context.l10n.arb.playlistImportItunesSpotify),
                  ),
                  if (mediaServers.isNotEmpty)
                    OutlinedButton.icon(
                      key: const ValueKey('playlists.sync-server'),
                      onPressed: () => syncServerPlaylistsFlow(context, ref),
                      icon: const Icon(Icons.cloud_sync_outlined),
                      label: Text(PlaylistStrings.syncFromServer),
                    ),
                ],
              ),
            ],
          ),
        ),
        Expanded(
          child: playlists.whenSkeleton(
            // ListTile with a subtitle (72) + the 1 px row padding each side.
            skeleton: SkeletonListView(
              padding: EdgeInsets.fromLTRB(
                gutter - LekisSpacing.sm,
                LekisSpacing.xs,
                gutter - LekisSpacing.sm,
                0,
              ),
              itemHeight: 74,
            ),
            error: (e, _) => Center(
              child: Padding(
                padding: const EdgeInsets.all(LekisSpacing.xl),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      PlaylistStrings.listLoadFailed,
                      style: theme.textTheme.titleMedium,
                    ),
                    const SizedBox(height: LekisSpacing.xs),
                    Text(
                      describeCoreError(e),
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: LekisSpacing.md),
                    OutlinedButton(
                      onPressed: () => ref.invalidate(playlistsProvider),
                      child: Text(PlaylistStrings.retry),
                    ),
                  ],
                ),
              ),
            ),
            data: (items) {
              if (items.isEmpty && folders.isEmpty) {
                return _EmptyPlaylists(
                  onCreatePlaylist: () => _create(context, ref, smart: false),
                  onCreateSmartPlaylist: () =>
                      _create(context, ref, smart: true),
                );
              }
              final folderUids = {for (final f in folders) f.uid};
              final byFolder = <String, List<PlaylistDto>>{
                for (final f in folders) f.uid: <PlaylistDto>[],
              };
              final rootItems = <PlaylistDto>[];
              for (final playlist in items) {
                final fuid = playlist.folderUid;
                if (fuid != null && folderUids.contains(fuid)) {
                  byFolder[fuid]!.add(playlist);
                } else {
                  rootItems.add(playlist);
                }
              }

              Widget buildTile(PlaylistDto playlist) => _PlaylistTile(
                playlist: playlist,
                onOpen: () => Navigator.of(context)
                    .push(PlaylistDetailPage.route(playlist.id, scope: scope)),
                onRename: () => renamePlaylistFlow(context, ref, playlist),
                onMoveToFolder: folders.isNotEmpty || playlist.folderUid != null
                    ? () => _moveToFolder(context, ref, playlist, folders)
                    : null,
                onDelete: () async {
                  final container = ProviderScope.containerOf(
                    context,
                    listen: false,
                  );
                  final deleted = await deletePlaylistFlow(
                    context,
                    ref,
                    playlist,
                  );
                  if (deleted) {
                    container.invalidate(playlistsProvider);
                    container.invalidate(playlistFoldersProvider);
                  }
                },
                onEditRules: playlist.kind == PlaylistKindDto.smart
                    ? () => Navigator.of(context).push(
                        SmartPlaylistEditorPage.route(
                          playlist.id,
                          name: playlist.name,
                        ),
                      )
                    : null,
              );

              return RefreshIndicator(
                onRefresh: () async {
                  ref.invalidate(playlistsProvider);
                  ref.invalidate(playlistFoldersProvider);
                },
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: EdgeInsets.fromLTRB(
                    gutter - LekisSpacing.sm,
                    LekisSpacing.xs,
                    gutter - LekisSpacing.sm,
                    scrollEndPadding(context),
                  ),
                  children: [
                    for (final folder in folders)
                      _PlaylistFolderGroup(
                        folder: folder,
                        playlists: byFolder[folder.uid] ?? const [],
                        tileBuilder: buildTile,
                        onRename: () => _renameFolder(context, ref, folder),
                        onDelete: () => _deleteFolder(context, ref, folder),
                      ),
                    for (final playlist in rootItems) buildTile(playlist),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _PlaylistFolderGroup extends StatelessWidget {
  const _PlaylistFolderGroup({
    required this.folder,
    required this.playlists,
    required this.tileBuilder,
    required this.onRename,
    required this.onDelete,
  });

  final PlaylistFolderDto folder;
  final List<PlaylistDto> playlists;
  final Widget Function(PlaylistDto) tileBuilder;
  final VoidCallback onRename;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    return Card(
      margin: const EdgeInsets.only(bottom: LekisSpacing.sm),
      elevation: 0,
      color: colors.surfaceElevated,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(LekisRadius.md),
        side: BorderSide(color: colors.outline.withValues(alpha: 0.65)),
      ),
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        initiallyExpanded: true,
        shape: const Border(),
        collapsedShape: const Border(),
        leading: Icon(Icons.folder_rounded, color: colors.accent),
        title: Text(
          '${folder.name} (${playlists.length})',
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            LekisActionMenuButton<String>(
              title: folder.name,
              tooltip: context.l10n.arb.playlistFolderActions,
              compact: true,
              onSelected: (value) {
                switch (value) {
                  case 'rename':
                    onRename();
                  case 'delete':
                    onDelete();
                }
              },
              actions: () => [
                LekisMenuAction(
                  'rename',
                  Icons.edit_outlined,
                  PlaylistStrings.rename,
                ),
                LekisMenuAction(
                  'delete',
                  Icons.delete_outline_rounded,
                  PlaylistStrings.delete,
                  startsGroup: true,
                  destructive: true,
                ),
              ],
            ),
            const Icon(Icons.expand_more_rounded),
          ],
        ),
        childrenPadding: const EdgeInsets.only(
          left: LekisSpacing.md,
          right: LekisSpacing.xs,
          bottom: LekisSpacing.xs,
        ),
        children: [
          if (playlists.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: LekisSpacing.sm),
              child: Text(
                context.l10n.arb.playlistNoPlaylistsInThisFolder,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            )
          else
            for (final playlist in playlists) tileBuilder(playlist),
        ],
      ),
    );
  }
}

class _PlaylistTile extends StatelessWidget {
  const _PlaylistTile({
    required this.playlist,
    required this.onOpen,
    required this.onRename,
    required this.onDelete,
    this.onMoveToFolder,
    this.onEditRules,
  });

  final PlaylistDto playlist;
  final VoidCallback onOpen;
  final VoidCallback onRename;
  final VoidCallback onDelete;
  final VoidCallback? onMoveToFolder;
  final VoidCallback? onEditRules;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: LekisSpacing.sm),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(LekisRadius.sm),
        ),
        hoverColor: colors.accentSoft.withValues(alpha: 0.5),
        onTap: onOpen,
        leading: PlaylistCover(
          playlist: playlist,
          size: 48,
          radius: LekisRadius.artworkList,
          iconSize: 24,
        ),
        title: Row(
          children: [
            Flexible(
              child: Text(
                playlist.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyLarge?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: LekisSpacing.sm),
            PlaylistKindChip(playlist: playlist),
          ],
        ),
        subtitle: Text(
          playlistSubtitle(playlist),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: LekisActionMenuButton<String>(
          title: playlist.name,
          tooltip: PlaylistStrings.playlistActions,
          onSelected: (value) {
            switch (value) {
              case 'open':
                onOpen();
              case 'rename':
                onRename();
              case 'move-folder':
                onMoveToFolder?.call();
              case 'rules':
                onEditRules?.call();
              case 'delete':
                onDelete();
            }
          },
          actions: () => [
            LekisMenuAction(
              'open',
              Icons.queue_music_rounded,
              PlaylistStrings.open,
            ),
            LekisMenuAction(
              'rename',
              Icons.edit_outlined,
              PlaylistStrings.rename,
            ),
            if (onMoveToFolder != null)
              LekisMenuAction(
                'move-folder',
                Icons.drive_file_move_outlined,
                context.l10n.arb.playlistMoveToFolder,
              ),
            if (onEditRules != null)
              LekisMenuAction(
                'rules',
                Icons.tune_rounded,
                PlaylistStrings.editRules,
              ),
            LekisMenuAction(
              'delete',
              Icons.delete_outline_rounded,
              PlaylistStrings.delete,
              startsGroup: true,
              destructive: true,
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyPlaylists extends StatelessWidget {
  const _EmptyPlaylists({
    required this.onCreatePlaylist,
    required this.onCreateSmartPlaylist,
  });

  final VoidCallback onCreatePlaylist;
  final VoidCallback onCreateSmartPlaylist;

  @override
  Widget build(BuildContext context) {
    final colors = context.lekisColors;
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(LekisSpacing.lg),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: LekisSpacing.xl,
              vertical: LekisSpacing.xl,
            ),
            decoration: BoxDecoration(
              color: colors.surfaceElevated.withValues(alpha: 0.72),
              borderRadius: BorderRadius.circular(LekisRadius.lg),
              border: Border.all(
                color: colors.outline.withValues(alpha: 0.55),
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const LekisMascot(pose: LekisMascotPose.sitting, size: 108),
                const SizedBox(height: LekisSpacing.md),
                Text(
                  PlaylistStrings.emptyTitle,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: LekisSpacing.xs),
                Text(
                  PlaylistStrings.emptyMessage,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: LekisSpacing.lg),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: LekisSpacing.sm,
                  runSpacing: LekisSpacing.xs,
                  children: [
                    FilledButton.icon(
                      onPressed: onCreatePlaylist,
                      icon: const Icon(Icons.playlist_add_rounded, size: 18),
                      label: Text(PlaylistStrings.newPlaylist),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: onCreateSmartPlaylist,
                      icon: const Icon(Icons.auto_awesome_rounded, size: 18),
                      label: Text(PlaylistStrings.newSmartPlaylist),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
