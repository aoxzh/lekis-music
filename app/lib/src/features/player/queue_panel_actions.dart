part of 'queue_panel.dart';

extension _QueuePanelActions on _QueuePanelState {
  Future<void> _clearUpcoming(BuildContext context) async {
    final playback = ref.read(playbackProvider);
    final current = playback.queueIndex;
    final length = playback.queueLength;
    if (current == null || current + 1 >= length) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(context.l10n.pick('没有未播放的曲目', 'No upcoming tracks')),
          ),
        );
      return;
    }
    final count = length - current - 1;
    final confirmed = await showLekisPanel<bool>(
      context,
      builder: (dialog) => LekisPanel(
        title: context.l10n.pick('清除未播放曲目？', 'Clear upcoming tracks?'),
        body: Text(
          context.l10n.pick(
            '将移除当前曲目之后的 $count 首，当前播放不会停止。',
            'This removes the $count tracks after the current one; playback keeps going.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: Text(context.l10n.pick('取消', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialog).pop(true),
            child: Text(context.l10n.pick('清除', 'Clear')),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;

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
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                failed == 0
                    ? context.l10n.pick('已清除未播放曲目', 'Upcoming tracks cleared')
                    : context.l10n.pick(
                        '已清除，$failed 首失败',
                        'Cleared with $failed failures',
                      ),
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
              content: Text(
                context.l10n.pick('清除队列失败：$e', 'Failed to clear queue: $e'),
              ),
            ),
          );
      }
    }
  }

  Future<void> _shuffleUpcoming(BuildContext context) async {
    final playback = ref.read(playbackProvider);
    final current = playback.queueIndex;
    final length = playback.queueLength;
    if (current == null || current + 2 >= length) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              context.l10n.pick('没有足够的未播放曲目', 'Not enough upcoming tracks'),
            ),
          ),
        );
      return;
    }
    final count = length - current - 1;
    final confirmed = await showLekisPanel<bool>(
      context,
      builder: (dialog) => LekisPanel(
        title: context.l10n.pick('打乱未播放曲目？', 'Shuffle upcoming tracks?'),
        body: Text(
          context.l10n.pick(
            '将随机重排当前曲目之后的 $count 首，当前播放不会中断。',
            'This randomly reorders the $count tracks after the current one; playback keeps going.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: Text(context.l10n.pick('取消', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialog).pop(true),
            child: Text(context.l10n.pick('打乱', 'Shuffle')),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;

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
                    ? context.l10n.pick(
                        '已打乱 $count 首',
                        'Shuffled $count tracks',
                      )
                    : context.l10n.pick(
                        '已打乱，$failed 首失败',
                        'Shuffled with $failed failures',
                      ),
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
              content: Text(
                context.l10n.pick('打乱队列失败：$e', 'Failed to shuffle queue: $e'),
              ),
            ),
          );
      }
    }
  }

  Future<void> _dedupeQueue(BuildContext context) async {
    final playback = ref.read(playbackProvider);
    final current = playback.queueIndex;
    final length = playback.queueLength;
    if (length < 2) return;

    final progress = ValueNotifier<int>(0);
    final closeProgress = showProgressPanel(
      context,
      title: context.l10n.pick('正在检查队列', 'Checking Queue'),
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
    try {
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
              content: Text(
                context.l10n.pick('检查队列失败：$e', 'Failed to check queue: $e'),
              ),
            ),
          );
      }
      return;
    }
    await closeProgress();
    if (!context.mounted) return;

    if (duplicates.isEmpty) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              context.l10n.pick('队列里没有重复曲目', 'No duplicate queue tracks'),
            ),
          ),
        );
      return;
    }

    final confirmed = await showLekisPanel<bool>(
      context,
      builder: (dialog) => LekisPanel(
        title: context.l10n.pick('移除重复曲目？', 'Remove duplicate tracks?'),
        body: Text(
          context.l10n.pick(
            '将移除 ${duplicates.length} 个重复条目，每个曲目保留第一次出现；正在播放的曲目不会移除。',
            'This removes ${duplicates.length} duplicate entries, keeping the first occurrence of each track; the currently playing track is never removed.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: Text(context.l10n.pick('取消', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialog).pop(true),
            child: Text(context.l10n.pick('移除', 'Remove')),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;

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
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              failed == 0
                  ? context.l10n.pick(
                      '已移除 $removed 个重复条目',
                      'Removed $removed duplicate entries',
                    )
                  : context.l10n.pick(
                      '已移除 $removed 个，$failed 个失败',
                      'Removed $removed; $failed failed',
                    ),
            ),
          ),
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
          l10n.pick('查看专辑', 'View Album'),
        ),
      if (row.artistLine.isNotEmpty)
        LekisMenuAction(
          _QueueRowAction.artist,
          Icons.person_outline_rounded,
          l10n.pick('查看艺人', 'View Artist'),
        ),
      LekisMenuAction(
        _QueueRowAction.love,
        loved ? Icons.favorite_rounded : Icons.favorite_border_rounded,
        loved ? l10n.pick('取消喜欢', 'Unlike') : l10n.pick('喜欢', 'Like'),
        startsGroup: true,
      ),
      LekisMenuAction(
        _QueueRowAction.playlist,
        Icons.playlist_add_rounded,
        l10n.pick('添加到歌单', 'Add to Playlist'),
      ),
      if (!row.isLocal || downloadState != null)
        LekisMenuAction(_QueueRowAction.download, switch (downloadState) {
          null => Icons.download_for_offline_outlined,
          OfflineStateDto.ready => Icons.delete_outline_rounded,
          OfflineStateDto.failed => Icons.refresh_rounded,
          OfflineStateDto.downloading => Icons.close_rounded,
          OfflineStateDto.queued => Icons.download_rounded,
        }, downloadMenuLabel(downloadState)),
      LekisMenuAction(
        _QueueRowAction.up,
        Icons.keyboard_arrow_up_rounded,
        l10n.pick('上移', 'Move up'),
        enabled: index > 0,
        startsGroup: true,
      ),
      LekisMenuAction(
        _QueueRowAction.down,
        Icons.keyboard_arrow_down_rounded,
        l10n.pick('下移', 'Move down'),
        enabled: index + 1 < length,
      ),
      LekisMenuAction(
        _QueueRowAction.top,
        Icons.vertical_align_top_rounded,
        l10n.pick('移到顶部', 'Move to top'),
        enabled: index > 0,
      ),
      LekisMenuAction(
        _QueueRowAction.bottom,
        Icons.vertical_align_bottom_rounded,
        l10n.pick('移到底部', 'Move to bottom'),
        enabled: index + 1 < length,
      ),
      LekisMenuAction(
        _QueueRowAction.remove,
        Icons.close_rounded,
        l10n.pick('从队列移除', 'Remove from Queue'),
        destructive: true,
        startsGroup: true,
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
                content: Text(
                  l10n.pick(
                    '更新收藏失败，请稍后再试',
                    'Failed to update favorite, please try again later',
                  ),
                ),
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
            SnackBar(
              content: Text(
                l10n.pick(
                  '队列已变化，请重新选择曲目',
                  'Queue changed. Select the track again.',
                ),
              ),
            ),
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
            SnackBar(
              content: Text(l10n.pick('这首歌没有关联专辑', 'This track has no album')),
            ),
          );
        return;
      }
      if (!context.mounted) return;
      await Navigator.of(context).push(AlbumDetailPage.route(albumId.toInt()));
    } catch (e) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(l10n.pick('打开专辑失败：$e', 'Failed to open album: $e')),
          ),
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
            SnackBar(
              content: Text(
                l10n.pick('资料库里没有这位艺人', 'Artist not found in library'),
              ),
            ),
          );
        return;
      }
      if (!context.mounted) return;
      await Navigator.of(context).push(ArtistDetailPage.route(id));
    } catch (e) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(l10n.pick('打开艺人失败：$e', 'Failed to open artist: $e')),
          ),
        );
    }
  }

  Future<void> _confirmClear(BuildContext context) async {
    final l10n = context.l10n;
    final confirmed = await showLekisPanel<bool>(
      context,
      builder: (dialog) => LekisPanel(
        title: l10n.pick('清空播放队列？', 'Clear the queue?'),
        body: Text(
          l10n.pick(
            '队列和当前播放都会停止。',
            'The queue and current playback will stop.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: Text(l10n.pick('取消', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialog).pop(true),
            child: Text(l10n.pick('清空', 'Clear')),
          ),
        ],
      ),
    );
    if (confirmed == true && context.mounted) {
      ref.read(playerActionsProvider).clearQueue();
    }
  }

  Future<void> _saveQueueAsPlaylist(BuildContext context) async {
    final length = ref.read(playbackProvider).queueLength;
    if (length == 0) return;
    final l10n = context.l10n;
    final name = await askPlaylistName(
      context,
      title: l10n.pick('保存为歌单', 'Save as Playlist'),
      initial:
          "${l10n.pick('播放队列', 'Queue')} ${DateTime.now().toString().substring(0, 16)}",
      confirm: l10n.pick('保存', 'Save'),
    );
    if (name == null || name.isEmpty || !context.mounted) return;
    if (!mounted) return;
    final progress = ValueNotifier<int>(0);
    final closeProgress = showProgressPanel(
      context,
      title: l10n.pick('正在保存歌单', 'Saving Playlist'),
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
                    ? l10n.pick('没有可保存的曲目', 'No tracks could be saved')
                    : failed == 0
                    ? l10n.pick(
                        '已保存 $saved 首到歌单「$name」',
                        'Saved $saved tracks to "$name"',
                      )
                    : l10n.pick(
                        '已保存 $saved 首到歌单「$name」，$failed 首失败',
                        'Saved $saved tracks to "$name"; $failed failed',
                      ),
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
              content: Text(
                l10n.pick('保存歌单失败：$e', 'Failed to save playlist: $e'),
              ),
            ),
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
                  ? l10n.pick(
                      '已复制前 $limit 首（共 $length 首）',
                      'Copied first $limit of $length tracks',
                    )
                  : l10n.pick(
                      '已复制队列（$length 首）',
                      'Copied $length queue tracks',
                    ),
            ),
          ),
        );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(l10n.pick('复制队列失败：$e', 'Failed to copy queue: $e')),
          ),
        );
    }
  }
}
