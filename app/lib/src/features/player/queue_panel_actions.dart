part of 'queue_panel.dart';

extension _QueuePanelActions on _QueuePanelState {
  void _showQueueUndoSnack(
    BuildContext context,
    String message,
    ({List<int> ids, int startIndex})? snapshot,
  ) {
    if (!context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final actions = ref.read(playerActionsProvider);
    final undoLabel = context.l10n.arb.libraryUndo;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          action: snapshot == null
              ? null
              : SnackBarAction(
                  label: undoLabel,
                  onPressed: () => actions.restoreQueue(
                    snapshot.ids,
                    startIndex: snapshot.startIndex,
                  ),
                ),
        ),
      );
  }

  Future<void> _clearUpcoming(BuildContext context) async {
    final playback = ref.read(playbackProvider);
    final initialCurrent = playback.queueIndex;
    final initialLength = playback.queueLength;
    if (initialCurrent == null || initialCurrent + 1 >= initialLength) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(context.l10n.arb.playerNoUpcomingTracks)),
        );
      return;
    }
    final initialCount = initialLength - initialCurrent - 1;
    final confirmed = await showLekisPanel<bool>(
      context,
      builder: (dialog) => LekisPanel(
        title: context.l10n.arb.playerClearUpcomingTracks,
        body: Text(
          context.l10n.arb.playerThisRemovesTheTracksAfter(initialCount),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: Text(context.l10n.arb.actionCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialog).pop(true),
            child: Text(context.l10n.arb.playlistClearSearch),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;

    // Re-read live queue state after the async confirmation dialog so a track
    // advance or queue edit never shifts removal onto the wrong indices.
    final latest = ref.read(playbackProvider);
    final current = latest.queueIndex;
    final length = latest.queueLength;
    if (current == null || current + 1 >= length) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(context.l10n.arb.playerNoUpcomingTracks)),
        );
      return;
    }

    final snapshot = await ref
        .read(playerActionsProvider)
        .captureQueueSnapshot();
    if (!context.mounted) return;

    var failed = 0;
    try {
      for (var i = length - 1; i > current; i--) {
        try {
          core.queueRemove(index: i);
        } catch (_) {
          failed++;
        }
      }
      if (context.mounted) {
        _showQueueUndoSnack(
          context,
          failed == 0
              ? context.l10n.arb.playerUpcomingTracksCleared
              : context.l10n.arb.playerClearedWithFailures(failed),
          snapshot,
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(context.l10n.arb.playerFailedToClearQueue(e)),
            ),
          );
      }
    }
  }

  Future<void> _shuffleUpcoming(BuildContext context) async {
    final playback = ref.read(playbackProvider);
    final initialCurrent = playback.queueIndex;
    final initialLength = playback.queueLength;
    if (initialCurrent == null || initialCurrent + 2 >= initialLength) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(context.l10n.arb.playerNotEnoughUpcomingTracks),
          ),
        );
      return;
    }
    final initialCount = initialLength - initialCurrent - 1;
    final confirmed = await showLekisPanel<bool>(
      context,
      builder: (dialog) => LekisPanel(
        title: context.l10n.arb.playerShuffleUpcomingTracks,
        body: Text(
          context.l10n.arb.playerThisRandomlyReordersTheTracks(initialCount),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: Text(context.l10n.arb.actionCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialog).pop(true),
            child: Text(context.l10n.arb.playerShuffle),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;

    // Re-read live queue state after confirmation so we never move the active
    // track or read past the end of a shrunken queue.
    final latest = ref.read(playbackProvider);
    final current = latest.queueIndex;
    final length = latest.queueLength;
    if (current == null || current + 2 >= length) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(context.l10n.arb.playerNotEnoughUpcomingTracks),
          ),
        );
      return;
    }
    final count = length - current - 1;

    final random = math.Random();
    var failed = 0;
    try {
      for (var i = current + 1; i < length; i++) {
        final j = i + random.nextInt(length - i);
        if (j == i) continue;
        try {
          core.queueMove(from: j, to: i);
        } catch (_) {
          failed++;
        }
      }
      if (context.mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                failed == 0
                    ? context.l10n.arb.playerShuffledTracks(count)
                    : context.l10n.arb.playerShuffledWithFailures(failed),
              ),
            ),
          );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(context.l10n.arb.playerFailedToShuffleQueue(e)),
            ),
          );
      }
    }
  }

  Future<void> _dedupeQueue(BuildContext context) async {
    final playback = ref.read(playbackProvider);
    final startVersion = playback.queueVersion;
    final current = playback.queueIndex;
    final length = playback.queueLength;
    if (length < 2) return;

    final progress = ValueNotifier<int>(0);
    final closeProgress = showProgressPanel(
      context,
      title: context.l10n.arb.playerCheckingQueue,
      progress: progress,
      builder: (done) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          LinearProgressIndicator(value: length == 0 ? 0 : done / length),
          const SizedBox(height: LekisSpacing.md),
          Text('$done / $length'),
        ],
      ),
    );

    final seen = <int>{};
    final duplicates = <int>[];
    final scannedIds = length <= PlayerActions.maxUndoSnapshotSize
        ? <int>[]
        : null;
    try {
      // Pre-seed seen with the currently playing track ID so earlier
      // duplicates of the current track are removed too (while keeping the
      // playing row itself).
      if (current != null && current >= 0 && current < length) {
        final currentRow = await core.queueItems(offset: current, limit: 1);
        if (currentRow.isNotEmpty) {
          seen.add(currentRow.first.id);
        }
      }
      var offset = 0;
      while (offset < length) {
        final page = await core.queueItems(
          offset: offset,
          limit: math.min(500, length - offset),
        );
        if (page.isEmpty) break;
        for (var i = 0; i < page.length; i++) {
          final index = offset + i;
          final id = page[i].id;
          scannedIds?.add(id);
          if (index == current) {
            // Never remove the row that is currently playing.
            seen.add(id);
            continue;
          }
          if (!seen.add(id)) duplicates.add(index);
        }
        offset += page.length;
        progress.value = math.min(offset, length);
        if (page.length < 500) break;
      }
    } catch (e) {
      await closeProgress();
      if (context.mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(context.l10n.arb.playerFailedToCheckQueue(e)),
            ),
          );
      }
      return;
    }
    await closeProgress();
    if (!context.mounted) return;

    if (ref.read(playbackProvider).queueVersion != startVersion) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(context.l10n.arb.playerQueueChangedSelectTheTrack),
          ),
        );
      return;
    }

    if (duplicates.isEmpty) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(context.l10n.arb.playerNoDuplicateQueueTracks),
          ),
        );
      return;
    }

    final confirmed = await showLekisPanel<bool>(
      context,
      builder: (dialog) => LekisPanel(
        title: context.l10n.arb.playerRemoveDuplicateTracks,
        body: Text(
          context.l10n.arb.playerThisRemovesDuplicateEntriesKeeping(
            duplicates.length,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: Text(context.l10n.arb.actionCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialog).pop(true),
            child: Text(context.l10n.arb.pluginConfirmRemove),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;

    if (ref.read(playbackProvider).queueVersion != startVersion) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(context.l10n.arb.playerQueueChangedSelectTheTrack),
          ),
        );
      return;
    }

    final snapshot = scannedIds != null && scannedIds.isNotEmpty
        ? (
            ids: scannedIds,
            startIndex: (current ?? 0).clamp(0, scannedIds.length - 1),
          )
        : null;

    duplicates.sort((a, b) => b.compareTo(a));
    var removed = 0;
    var failed = 0;
    for (final index in duplicates) {
      try {
        core.queueRemove(index: index);
        removed++;
      } catch (_) {
        failed++;
      }
    }
    if (context.mounted) {
      _showQueueUndoSnack(
        context,
        failed == 0
            ? context.l10n.arb.playerRemovedDuplicateEntries(removed)
            : context.l10n.arb.playerRemovedFailed(removed, failed),
        snapshot,
      );
    }
  }

  Future<void> _showQueueInfo(BuildContext context) async {
    final playback = ref.read(playbackProvider);
    if (playback.queueLength == 0) return;
    await showLekisSheet<void>(
      context,
      heightFactor: null,
      builder: (_) => _QueueInfoSheet(
        length: playback.queueLength,
        currentIndex: playback.queueIndex,
      ),
    );
  }

  Future<void> _showRowMenu(
    BuildContext context,
    TrackRowDto row,
    int index,
    VoidCallback? moveToNext,
    VoidCallback remove,
    int shownVersion,
    Offset? pointer,
  ) async {
    final length = ref.read(playbackProvider).queueLength;
    final loved = ref.read(lovedOverridesProvider)[row.id] ?? row.loved;
    final downloadState = ref.read(downloadStateProvider(row.id));
    final fileGateway = ref.read(localFileGatewayProvider);
    final currentTrack = ref.read(currentTrackProvider).value;
    final rowUid = currentTrack?.id == row.id ? currentTrack?.uid : null;
    final canLocate = canLocateTrackInFolder(row, trackUid: rowUid);
    final canReveal = canLocate && row.isLocal && fileGateway.canReveal;
    final canDeleteFile = canDeleteLocalFile(row, gateway: fileGateway);
    final messenger = ScaffoldMessenger.of(context);
    final l10n = context.l10n;
    final actions = [
      if (moveToNext != null)
        LekisMenuAction(
          _QueueRowAction.next,
          Icons.queue_play_next_rounded,
          moveToNextLabel(context),
        ),
      if (row.albumTitle?.isNotEmpty == true)
        LekisMenuAction(
          _QueueRowAction.album,
          Icons.album_outlined,
          l10n.arb.downloadsViewAlbum,
        ),
      if (row.artistLine.isNotEmpty)
        LekisMenuAction(
          _QueueRowAction.artist,
          Icons.person_outline_rounded,
          l10n.arb.downloadsViewArtist,
        ),
      LekisMenuAction(
        _QueueRowAction.love,
        loved ? Icons.favorite_rounded : Icons.favorite_border_rounded,
        loved ? l10n.arb.libraryUnlike : l10n.arb.libraryLike,
        startsGroup: true,
      ),
      LekisMenuAction(
        _QueueRowAction.playlist,
        Icons.playlist_add_rounded,
        l10n.arb.playlistAddToPlaylist,
      ),
      if (!row.isLocal || downloadState != null)
        LekisMenuAction(_QueueRowAction.download, switch (downloadState) {
          null => Icons.download_for_offline_outlined,
          OfflineStateDto.ready => Icons.delete_outline_rounded,
          OfflineStateDto.failed => Icons.refresh_rounded,
          OfflineStateDto.downloading => Icons.close_rounded,
          OfflineStateDto.queued => Icons.download_rounded,
        }, downloadMenuLabel(downloadState)),
      if (canLocate)
        LekisMenuAction(
          _QueueRowAction.locateInLibraryFolder,
          Icons.drive_file_move_outlined,
          l10n.arb.localFileLocateInLibraryFolder,
          startsGroup: true,
        ),
      if (canReveal)
        LekisMenuAction(
          _QueueRowAction.revealInFolder,
          Icons.folder_open_rounded,
          revealFileMenuLabel(context, gateway: fileGateway),
        ),
      LekisMenuAction(
        _QueueRowAction.up,
        Icons.keyboard_arrow_up_rounded,
        l10n.arb.playerMoveUp,
        enabled: index > 0,
        startsGroup: true,
      ),
      LekisMenuAction(
        _QueueRowAction.down,
        Icons.keyboard_arrow_down_rounded,
        l10n.arb.playerMoveDown,
        enabled: index + 1 < length,
      ),
      LekisMenuAction(
        _QueueRowAction.top,
        Icons.vertical_align_top_rounded,
        l10n.arb.playerMoveToTop,
        enabled: index > 0,
      ),
      LekisMenuAction(
        _QueueRowAction.bottom,
        Icons.vertical_align_bottom_rounded,
        l10n.arb.playerMoveToBottom,
        enabled: index + 1 < length,
      ),
      LekisMenuAction(
        _QueueRowAction.remove,
        Icons.close_rounded,
        l10n.arb.playerRemoveFromQueue,
        destructive: true,
        startsGroup: true,
      ),
      if (canDeleteFile)
        LekisMenuAction(
          _QueueRowAction.deleteFromDisk,
          Icons.delete_forever_outlined,
          l10n.arb.localFileDeleteFromDisk,
          destructive: true,
        ),
    ];
    final action = pointer == null
        ? await showLekisActionList(
            context,
            title: row.title,
            subtitle: row.artistLine,
            actions: actions,
          )
        : await showLekisPointerMenu(context, pointer, actions);
    if (!mounted || !context.mounted || action == null) return;
    switch (action) {
      case _QueueRowAction.next:
        moveToNext?.call();
      case _QueueRowAction.album:
        await _openAlbum(context, row, messenger);
      case _QueueRowAction.artist:
        await _openArtist(context, row, messenger);
      case _QueueRowAction.love:
        final ok = await ref
            .read(libraryActionsProvider)
            .setLoved(row.id, !loved);
        if (!ok && messenger.mounted) {
          messenger
            ..hideCurrentSnackBar()
            ..showSnackBar(
              SnackBar(
                content: Text(l10n.arb.libraryFailedToUpdateFavoritePlease),
              ),
            );
        }
      case _QueueRowAction.playlist:
        await showAddToPlaylistSheet(
          context,
          trackId: row.id,
          trackTitle: row.title,
        );
      case _QueueRowAction.download:
        await runDownloadMenuAction(context, ref, row.id, downloadState);
      case _QueueRowAction.locateInLibraryFolder:
        await locateTrackInLibraryFolder(context, ref, row);
      case _QueueRowAction.revealInFolder:
        await revealLocalTrack(context, ref, row.id);
      case _QueueRowAction.deleteFromDisk:
        await deleteLocalTrackFileFlow(context, ref, row);
      case _QueueRowAction.remove:
        remove();
      case _QueueRowAction.up ||
          _QueueRowAction.down ||
          _QueueRowAction.top ||
          _QueueRowAction.bottom:
        final latest = ref.read(playbackProvider);
        if (latest.queueVersion != shownVersion ||
            latest.queueLength != length) {
          messenger.showSnackBar(
            SnackBar(content: Text(l10n.arb.playerQueueChangedSelectTheTrack)),
          );
          return;
        }
        final to = switch (action) {
          _QueueRowAction.up => index - 1,
          _QueueRowAction.down => index + 1,
          _QueueRowAction.top => 0,
          _ => length - 1,
        };
        ref.read(playerActionsProvider).moveQueueItem(index, to);
    }
  }

  Future<void> _openAlbum(
    BuildContext context,
    TrackRowDto row,
    ScaffoldMessengerState messenger,
  ) async {
    final l10n = context.l10n;
    try {
      final track = await core.getTrack(trackId: row.id);
      final albumId = track.albumId;
      if (albumId == null) {
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(content: Text(l10n.arb.playerThisTrackHasNoAlbum)),
          );
        return;
      }
      if (!context.mounted) return;
      await Navigator.of(context).push(AlbumDetailPage.route(albumId.toInt()));
    } catch (e) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(l10n.arb.playerFailedToOpenAlbum(e))),
        );
    }
  }

  Future<void> _openArtist(
    BuildContext context,
    TrackRowDto row,
    ScaffoldMessengerState messenger,
  ) async {
    final l10n = context.l10n;
    try {
      final name = row.artistLine.split(' / ').first.trim();
      final id = await ref.read(artistIdForNameProvider(name).future);
      if (id == null) {
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(content: Text(l10n.arb.downloadsArtistNotFoundInLibrary)),
          );
        return;
      }
      if (!context.mounted) return;
      await Navigator.of(context).push(ArtistDetailPage.route(id));
    } catch (e) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(l10n.arb.playerFailedToOpenArtist(e))),
        );
    }
  }

  Future<void> _confirmClear(BuildContext context) async {
    final l10n = context.l10n;
    final confirmed = await showLekisPanel<bool>(
      context,
      builder: (dialog) => LekisPanel(
        title: l10n.arb.playerClearTheQueue,
        body: Text(l10n.arb.playerTheQueueAndCurrentPlayback),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: Text(l10n.arb.actionCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialog).pop(true),
            child: Text(l10n.arb.cmdPaletteClear),
          ),
        ],
      ),
    );
    if (confirmed == true && context.mounted) {
      final actions = ref.read(playerActionsProvider);
      final snapshot = await actions.captureQueueSnapshot();
      if (!context.mounted) return;
      actions.clearQueue();
      _showQueueUndoSnack(context, l10n.arb.playerClearQueue, snapshot);
    }
  }

  Future<void> _saveQueueAsPlaylist(BuildContext context) async {
    final length = ref.read(playbackProvider).queueLength;
    if (length == 0) return;
    final l10n = context.l10n;
    final name = await askPlaylistName(
      context,
      title: l10n.arb.playlistSaveAsPlaylist,
      initial: '${l10n.queue} ${DateTime.now().toString().substring(0, 16)}',
      confirm: l10n.arb.actionSave,
    );
    if (name == null || name.isEmpty || !context.mounted) return;
    if (!mounted) return;
    final progress = ValueNotifier<int>(0);
    final closeProgress = showProgressPanel(
      context,
      title: l10n.arb.playlistSavingPlaylist,
      progress: progress,
      builder: (done) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          LinearProgressIndicator(value: (done / length).clamp(0.0, 1.0)),
          const SizedBox(height: LekisSpacing.md),
          Text('$done / $length'),
        ],
      ),
    );
    var saved = 0;
    var failed = 0;
    try {
      final playlistId = await core.createPlaylist(name: name);
      var offset = 0;
      while (offset < length) {
        final rows = await core.queueItems(offset: offset, limit: 200);
        if (rows.isEmpty) break;
        for (final row in rows) {
          try {
            final track = await core.getTrack(trackId: row.id);
            await core.addToPlaylist(
              playlistId: playlistId,
              trackUid: track.uid,
            );
            saved++;
          } catch (_) {
            failed++;
          }
          progress.value = (progress.value + 1).clamp(0, length);
        }
        offset += rows.length;
      }
      if (saved == 0) {
        try {
          await core.deletePlaylist(playlistId: playlistId);
        } catch (_) {
          // Best-effort cleanup; the error below is the useful one.
        }
      }
      if (context.mounted) {
        ref.invalidate(playlistsProvider);
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                saved == 0
                    ? l10n.arb.playerNoTracksCouldBeSaved
                    : failed == 0
                    ? l10n.arb.playerSavedTracksTo(saved, name)
                    : l10n.arb.playerSavedTracksToFailed(saved, name, failed),
              ),
            ),
          );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(content: Text(l10n.arb.playerFailedToSavePlaylist(e))),
          );
      }
    } finally {
      await closeProgress();
    }
  }

  Future<void> _copyQueue(BuildContext context) async {
    final length = ref.read(playbackProvider).queueLength;
    if (length == 0) return;
    final l10n = context.l10n;
    final limit = math.min(length, 500);
    try {
      final rows = await core.queueItems(offset: 0, limit: limit);
      final text = [
        for (var i = 0; i < rows.length; i++)
          '${i + 1}. ${rows[i].title}'
              '${rows[i].artistLine.isEmpty ? '' : ' — ${rows[i].artistLine}'}',
      ].join('\n');
      await Clipboard.setData(ClipboardData(text: text));
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              length > limit
                  ? l10n.arb.playerCopiedFirstOfTracks(limit, length)
                  : l10n.arb.playerCopiedQueueTracks(length),
            ),
          ),
        );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(l10n.arb.playerFailedToCopyQueue(e))),
        );
    }
  }
}
