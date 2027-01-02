import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/bridge/core_api.dart' as core;
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/library/album_detail_page.dart';
import 'package:lekis/src/features/library/artist_detail_page.dart';
import 'package:lekis/src/features/library/library_providers.dart'
    show artistIdForNameProvider;
import 'package:lekis/src/features/library/local_file_actions.dart';
import 'package:lekis/src/features/library/widgets/artwork.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/player/queue_move_next.dart';
import 'package:lekis/src/features/player/queue_removals.dart';
import 'package:lekis/src/features/playlists/add_to_playlist_sheet.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/theme/tokens.dart';
import 'package:lekis/src/widgets/action_menu.dart';
import 'package:material_ui/material_ui.dart';

class QueueFilter extends ConsumerWidget {
  const QueueFilter({
    super.key,
    required this.controller,
    this.focusNode,
    this.showInput = true,
    this.onCloseInput,
    this.inputPadding = const EdgeInsets.symmetric(horizontal: LekisSpacing.sm),
    this.denseInput = false,
    required this.child,
  });

  final TextEditingController controller;
  final FocusNode? focusNode;

  /// When `false`, hides the text input row to reclaim vertical space on
  /// small screens while still showing active filter matches if any.
  final bool showInput;

  /// Optional callback invoked when the user closes a collapsible filter bar
  /// (via its close button or Escape on an empty input).
  final VoidCallback? onCloseInput;

  final EdgeInsetsGeometry inputPadding;
  final bool denseInput;
  final Widget child;

  void _handleEscape() {
    if (controller.text.isNotEmpty) {
      controller.clear();
    } else {
      focusNode?.unfocus();
      FocusManager.instance.primaryFocus?.unfocus();
      onCloseInput?.call();
    }
  }

  void _closeAndClear() {
    if (controller.text.isNotEmpty) {
      controller.clear();
    }
    focusNode?.unfocus();
    FocusManager.instance.primaryFocus?.unfocus();
    onCloseInput?.call();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final queue = ref.watch(
      playbackProvider.select(
        (state) => (state.queueVersion, state.queueLength),
      ),
    );
    final arb = context.l10n.arb;
    return ValueListenableBuilder(
      valueListenable: controller,
      child: child,
      builder: (context, value, unfiltered) {
        final query = value.text.trim().toLowerCase();
        Widget? suffixIcon;
        if (onCloseInput != null) {
          final closeButton = IconButton(
            key: const ValueKey('queue-filter.close'),
            tooltip: arb.connectClose,
            visualDensity: VisualDensity.compact,
            onPressed: _closeAndClear,
            icon: const Icon(Icons.close_rounded),
          );
          suffixIcon = value.text.isEmpty
              ? closeButton
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: arb.playerClearFilter,
                      visualDensity: VisualDensity.compact,
                      onPressed: controller.clear,
                      icon: const Icon(Icons.clear_rounded),
                    ),
                    closeButton,
                  ],
                );
        } else if (value.text.isNotEmpty) {
          suffixIcon = IconButton(
            tooltip: arb.playerClearFilter,
            onPressed: controller.clear,
            icon: const Icon(Icons.clear_rounded),
          );
        }
        return Column(
          children: [
            if (showInput)
              Padding(
                padding: inputPadding,
                child: CallbackShortcuts(
                  bindings: {
                    const SingleActivator(LogicalKeyboardKey.escape):
                        _handleEscape,
                  },
                  child: TextField(
                    key: const ValueKey('queue-filter.input'),
                    controller: controller,
                    focusNode: focusNode,
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      isDense: denseInput,
                      contentPadding: denseInput
                          ? const EdgeInsets.symmetric(
                              horizontal: LekisSpacing.sm,
                              vertical: LekisSpacing.xs + 2,
                            )
                          : null,
                      labelText: denseInput ? null : arb.playerFilterQueue,
                      hintText: denseInput ? arb.playerFilterQueue : null,
                      prefixIcon: const Icon(Icons.search_rounded),
                      suffixIcon: suffixIcon,
                    ),
                  ),
                ),
              ),
            Expanded(
              child: query.isEmpty
                  ? unfiltered!
                  : _QueueMatches(
                      key: ValueKey(queue),
                      query: query,
                      length: queue.$2,
                      version: queue.$1,
                    ),
            ),
          ],
        );
      },
    );
  }
}

enum _QueueFilterAction {
  next,
  album,
  artist,
  playlist,
  locateInLibraryFolder,
  revealInFolder,
  remove,
  deleteFromDisk,
}

class _QueueMatches extends ConsumerStatefulWidget {
  const _QueueMatches({
    required super.key,
    required this.query,
    required this.length,
    required this.version,
  });

  final String query;
  final int length;
  final int version;

  @override
  ConsumerState<_QueueMatches> createState() => _QueueMatchesState();
}

class _QueueMatchesState extends ConsumerState<_QueueMatches> {
  final _rows = <TrackRowDto>[];
  final _matches = <int>[];
  late StreamSubscription<List<TrackRowDto>> _scan;
  bool _loading = true;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  void _start() {
    _scan = queuePages(widget.length).listen(
      (rows) {
        setState(() {
          final offset = _rows.length;
          _rows.addAll(rows);
          _matchFrom(offset);
        });
      },
      onDone: () => setState(() => _loading = false),
      onError: (Object error) => setState(() {
        _failed = true;
        _loading = false;
      }),
      cancelOnError: true,
    );
  }

  void _matchFrom(int offset) {
    for (var index = offset; index < _rows.length; index++) {
      final row = _rows[index];
      if (row.title.toLowerCase().contains(widget.query) ||
          row.artistLine.toLowerCase().contains(widget.query)) {
        _matches.add(index);
      }
    }
  }

  @override
  void didUpdateWidget(_QueueMatches oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.query != widget.query) {
      _matches.clear();
      _matchFrom(0);
    }
  }

  @override
  void dispose() {
    _scan.cancel();
    super.dispose();
  }

  List<LekisMenuAction<_QueueFilterAction>> _actionsFor(
    BuildContext context,
    TrackRowDto row,
    VoidCallback? moveToNext,
  ) {
    final l10n = context.l10n.arb;
    final fileGateway = ref.read(localFileGatewayProvider);
    final currentTrack = ref.read(currentTrackProvider).value;
    final rowUid = currentTrack?.id == row.id ? currentTrack?.uid : null;
    final canLocate = canLocateTrackInFolder(row, trackUid: rowUid);
    final canReveal = canLocate && row.isLocal && fileGateway.canReveal;
    final canDeleteFile = canDeleteLocalFile(row, gateway: fileGateway);
    return [
      if (moveToNext != null)
        LekisMenuAction(
          _QueueFilterAction.next,
          Icons.queue_play_next_rounded,
          moveToNextLabel(context),
        ),
      if (row.albumTitle?.isNotEmpty == true)
        LekisMenuAction(
          _QueueFilterAction.album,
          Icons.album_outlined,
          l10n.downloadsViewAlbum,
        ),
      if (row.artistLine.isNotEmpty)
        LekisMenuAction(
          _QueueFilterAction.artist,
          Icons.person_outline_rounded,
          l10n.downloadsViewArtist,
        ),
      if (isLibraryTrackId(row.id))
        LekisMenuAction(
          _QueueFilterAction.playlist,
          Icons.playlist_add_rounded,
          l10n.playlistAddToPlaylist,
          startsGroup: true,
        ),
      if (canLocate)
        LekisMenuAction(
          _QueueFilterAction.locateInLibraryFolder,
          Icons.drive_file_move_outlined,
          l10n.localFileLocateInLibraryFolder,
          startsGroup: true,
        ),
      if (canReveal)
        LekisMenuAction(
          _QueueFilterAction.revealInFolder,
          Icons.folder_open_rounded,
          revealFileMenuLabel(context, gateway: fileGateway),
        ),
      LekisMenuAction(
        _QueueFilterAction.remove,
        Icons.close_rounded,
        l10n.playerRemoveFromQueue,
        destructive: true,
        startsGroup: true,
      ),
      if (canDeleteFile)
        LekisMenuAction(
          _QueueFilterAction.deleteFromDisk,
          Icons.delete_forever_outlined,
          l10n.localFileDeleteFromDisk,
          destructive: true,
        ),
    ];
  }

  Future<void> _handleAction(
    BuildContext context,
    _QueueFilterAction action,
    TrackRowDto row,
    int index,
    VoidCallback? moveToNext,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final l10n = context.l10n.arb;
    switch (action) {
      case _QueueFilterAction.next:
        moveToNext?.call();
      case _QueueFilterAction.album:
        try {
          final track = await core.getTrack(trackId: row.id);
          final albumId = track.albumId;
          if (albumId == null) {
            messenger
              ..hideCurrentSnackBar()
              ..showSnackBar(
                SnackBar(content: Text(l10n.playerThisTrackHasNoAlbum)),
              );
            return;
          }
          if (!context.mounted) return;
          await Navigator.of(context)
              .push(AlbumDetailPage.route(albumId.toInt()));
        } catch (e) {
          messenger
            ..hideCurrentSnackBar()
            ..showSnackBar(
              SnackBar(content: Text(l10n.playerFailedToOpenAlbum(e))),
            );
        }
      case _QueueFilterAction.artist:
        try {
          final name = row.artistLine.split(' / ').first.trim();
          final id = await ref.read(artistIdForNameProvider(name).future);
          if (id == null) {
            messenger
              ..hideCurrentSnackBar()
              ..showSnackBar(
                SnackBar(content: Text(l10n.downloadsArtistNotFoundInLibrary)),
              );
            return;
          }
          if (!context.mounted) return;
          await Navigator.of(context).push(ArtistDetailPage.route(id));
        } catch (e) {
          messenger
            ..hideCurrentSnackBar()
            ..showSnackBar(
              SnackBar(content: Text(l10n.playerFailedToOpenArtist(e))),
            );
        }
      case _QueueFilterAction.playlist:
        await showAddToPlaylistSheet(
          context,
          trackId: row.id,
          trackTitle: row.title,
        );
      case _QueueFilterAction.locateInLibraryFolder:
        await locateTrackInLibraryFolder(context, ref, row);
      case _QueueFilterAction.revealInFolder:
        await revealLocalTrack(context, ref, row.id);
      case _QueueFilterAction.deleteFromDisk:
        await deleteLocalTrackFileFlow(context, ref, row);
      case _QueueFilterAction.remove:
        if (mounted) {
          ref
              .read(queueRemovalsProvider.notifier)
              .remove(this.context, index, widget.version);
        }
    }
  }

  Future<void> _openContextMenu(
    BuildContext context,
    Offset pointer,
    TrackRowDto row,
    int index,
    VoidCallback? moveToNext,
  ) async {
    final chosen = await showLekisPointerMenu<_QueueFilterAction>(
      context,
      pointer,
      _actionsFor(context, row, moveToNext),
    );
    if (!context.mounted || chosen == null) return;
    await _handleAction(context, chosen, row, index, moveToNext);
  }

  @override
  Widget build(BuildContext context) {
    final current = ref.watch(
      playbackProvider.select((state) => state.queueIndex),
    );
    if (_failed) {
      return Center(
        child: TextButton(
          onPressed: () {
            setState(() {
              _failed = false;
              _loading = true;
              _rows.clear();
              _matches.clear();
            });
            _start();
          },
          child: Text(context.l10n.arb.playerFailedToLoadQueueRetry),
        ),
      );
    }
    if (!_loading && _matches.isEmpty) {
      return Center(child: Text(context.l10n.arb.playerNoMatchingTracks));
    }
    return Column(
      children: [
        if (_loading) const LinearProgressIndicator(),
        Expanded(
          child: ListView.builder(
            key: ValueKey(widget.query),
            itemCount: _matches.length,
            itemBuilder: (context, resultIndex) {
              final index = _matches[resultIndex];
              final row = _rows[index];
              final move = queueMoveToNext(ref, index);
              return GestureDetector(
                onSecondaryTapUp: (details) => unawaited(
                  _openContextMenu(
                    context,
                    details.globalPosition,
                    row,
                    index,
                    move,
                  ),
                ),
                child: ListTile(
                  key: ValueKey('queue-filter.row-$index'),
                  selected: index == current,
                  leading: SizedBox.square(
                    dimension: 36,
                    child: TrackArtwork(
                      trackId: row.id,
                      hasArtwork: row.artworkId != null || !row.isLocal,
                      radius: LekisRadius.artworkList,
                      placeholderLabel: row.title,
                    ),
                  ),
                  title: Text(
                    row.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    row.artistLine.isEmpty
                        ? '#${index + 1}'
                        : '#${index + 1} · ${row.artistLine}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onTap: () {
                    if (ref.read(playbackProvider).queueVersion ==
                        widget.version) {
                      ref
                          .read(playerActionsProvider)
                          .playQueueAt(
                            index,
                            loadedIds: _rows.map((row) => row.id),
                          );
                    }
                  },
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (move != null)
                        IconButton(
                          tooltip: moveToNextLabel(context),
                          icon: const Icon(Icons.queue_play_next_rounded),
                          onPressed: move,
                        ),
                      LekisActionMenuButton<_QueueFilterAction>(
                        title: row.title,
                        subtitle: row.artistLine,
                        compact: true,
                        tooltip: context.l10n.arb.playerQueueActions,
                        actions: () => _actionsFor(context, row, move),
                        onSelected: (action) => unawaited(
                          _handleAction(context, action, row, index, move),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
