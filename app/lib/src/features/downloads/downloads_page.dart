// 下载页：下载队列、已完成、失败和缓存总大小。

import 'package:lekis/src/widgets/adaptive_panel.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/features/downloads/download_status.dart';
import 'package:lekis/src/features/downloads/downloads_models.dart';
import 'package:lekis/src/features/downloads/downloads_providers.dart';
import 'package:lekis/src/features/library/album_detail_page.dart';
import 'package:lekis/src/features/library/artist_detail_page.dart';
import 'package:lekis/src/features/library/library_actions.dart';
import 'package:lekis/src/features/library/library_providers.dart'
    show artistIdForNameProvider;
import 'package:lekis/src/features/library/widgets/artwork.dart';
import 'package:lekis/src/features/library/widgets/empty_state.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/settings/widgets/settings_widgets.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/platform/reveal_file.dart';
import 'package:lekis/src/bridge/core_api.dart' as core;
import 'package:lekis/src/theme/theme.dart';
import 'package:lekis/src/widgets/action_menu.dart';
import 'package:lekis/src/widgets/lekis_glass_controls.dart';
import 'package:material_ui/material_ui.dart';

part 'downloads_tile.dart';

class DownloadsPage extends ConsumerWidget {
  const DownloadsPage({super.key});

  static const int _lovedBatchCap = 2000;

  Future<({List<int> ids, bool hadAny, bool truncated})> _lovedIds() async {
    final ids = <int>[];
    var offset = 0;
    var hadAny = false;
    var truncated = false;
    while (ids.length < _lovedBatchCap) {
      final page = await core.lovedTracks(offset: offset, limit: 200);
      if (page.isNotEmpty) hadAny = true;
      for (final track in page) {
        if (!track.isLocal) {
          ids.add(track.id);
          if (ids.length >= _lovedBatchCap) break;
        }
      }
      if (page.length < 200) break;
      offset += 200;
      if (ids.length >= _lovedBatchCap) {
        final probe = await core.lovedTracks(offset: offset, limit: 200);
        truncated = probe.any((track) => !track.isLocal);
        break;
      }
    }
    return (ids: ids, hadAny: hadAny, truncated: truncated);
  }

  Future<void> _downloadLoved(BuildContext context, WidgetRef ref) async {
    final l10n = context.l10n;
    final ({List<int> ids, bool hadAny, bool truncated}) batch;
    try {
      batch = await _lovedIds();
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              l10n.arb.downloadsDownloadFailedDetail(describeCoreError(e)),
            ),
          ),
        );
      return;
    }
    final ids = batch.ids;
    if (!context.mounted) return;
    if (ids.isEmpty) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              batch.hadAny
                  ? l10n.arb.libraryNoTracksAvailableToDownload
                  : l10n.pick(
                      '还没有喜欢的歌曲',
                      'No liked songs yet',
                      zhTw: '還沒有最愛歌曲',
                      ja: 'お気に入りの曲はまだありません',
                    ),
            ),
          ),
        );
      return;
    }
    final confirmed = await showLekisPanel<bool>(
      context,
      builder: (context) => LekisPanel(
        title: l10n.pick(
          '下载喜欢',
          'Download Liked',
          zhTw: '下載最愛',
          ja: 'お気に入りをダウンロード',
        ),
        body: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.pick(
                '把 ${ids.length} 首喜欢的歌曲加入离线队列？已下载的会跳过。',
                'Queue ${ids.length} liked tracks for offline? Already downloaded ones will be skipped.',
                zhTw: '把 ${ids.length} 首最愛歌曲加入離線佇列？已下載的會略過。',
                ja: 'お気に入りの曲 ${ids.length} 曲をオフラインキューに追加しますか？ダウンロード済みの曲はスキップされます。',
              ),
            ),
            if (batch.truncated) ...[
              const SizedBox(height: LekisSpacing.sm),
              Text(
                l10n.pick(
                  '注意：你的喜欢总数超过单次批量上限（$_lovedBatchCap 首），本次仅会加入前 $_lovedBatchCap 首，其余请稍后分批下载。',
                  'Note: You have more than $_lovedBatchCap liked tracks. Only the first $_lovedBatchCap will be queued in this batch.',
                  zhTw:
                      '注意：你的最愛總數超過單次批次上限（$_lovedBatchCap 首），本次僅會加入前 $_lovedBatchCap 首，其餘請稍後分批下載。',
                  ja: '注意：お気に入り曲が 1 回のバッチ上限（$_lovedBatchCap 曲）を超えています。今回は最初の $_lovedBatchCap 曲のみキューに追加されます。',
                ),
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: context.lekisColors.accent),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.pick('取消', 'Cancel', zhTw: '取消', ja: 'キャンセル')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(
              l10n.pick('加入下载', 'Download', zhTw: '加入下載', ja: 'ダウンロード'),
            ),
          ),
        ],
      ),
    );
    if (confirmed == true && context.mounted) {
      await startDownloads(context, ref, ids);
    }
  }

  Future<void> _downloadMostPlayed(BuildContext context, WidgetRef ref) async {
    final l10n = context.l10n;
    final List<int> ids;
    final bool hadAny;
    try {
      final tracks = await core.mostPlayed(limit: 50);
      hadAny = tracks.isNotEmpty;
      ids = [
        for (final track in tracks)
          if (!track.isLocal) track.id,
      ];
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              l10n.arb.downloadsDownloadFailedDetail(describeCoreError(e)),
            ),
          ),
        );
      return;
    }
    if (!context.mounted) return;
    if (ids.isEmpty) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              hadAny
                  ? l10n.arb.libraryNoTracksAvailableToDownload
                  : l10n.arb.downloadsNoPlaybackHistoryYet,
            ),
          ),
        );
      return;
    }
    await startDownloads(context, ref, ids);
  }

  Future<void> _retryFailed(BuildContext context, WidgetRef ref) async {
    final l10n = context.l10n;
    final count = ref.read(downloadsProvider).value?.failed.length ?? 0;
    if (count == 0) return;
    try {
      final retried = await ref.read(downloadsProvider.notifier).retryFailed();
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(l10n.arb.downloadsReQueuedDownloads(retried))),
        );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(l10n.arb.downloadsFailedToRetryDownloads(e))),
        );
    }
  }

  Future<void> _clearCompleted(BuildContext context, WidgetRef ref) async {
    final l10n = context.l10n;
    final count = ref.read(downloadsProvider).value?.ready.length ?? 0;
    if (count == 0) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(l10n.arb.downloadsNoCompletedDownloads)),
        );
      return;
    }
    final confirmed = await showLekisPanel<bool>(
      context,
      builder: (dialog) => LekisPanel(
        title: l10n.arb.downloadsClearCompletedDownloads,
        body: Text(l10n.arb.downloadsThisRemovesOfflineFilesYou(count)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: Text(l10n.arb.actionCancel),
          ),
          FilledButton(
            style: LekisButtonStyles.destructiveFilled(dialog),
            onPressed: () => Navigator.of(dialog).pop(true),
            child: Text(l10n.arb.settingsStorageClear),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    try {
      final removed = await ref
          .read(downloadsProvider.notifier)
          .clearCompleted();
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(l10n.arb.downloadsClearedDownloads(removed))),
        );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(l10n.arb.downloadsFailedToClearDownloads(e))),
        );
    }
  }

  Future<void> _clearFailed(BuildContext context, WidgetRef ref) async {
    final l10n = context.l10n;
    final count = ref.read(downloadsProvider).value?.failed.length ?? 0;
    if (count == 0) return;
    final confirmed = await showLekisPanel<bool>(
      context,
      builder: (dialog) => LekisPanel(
        title: l10n.arb.downloadsClearFailedDownloads,
        body: Text(l10n.arb.downloadsThisRemovesFailedRecordsCompleted(count)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: Text(l10n.arb.actionCancel),
          ),
          FilledButton(
            style: LekisButtonStyles.destructiveFilled(dialog),
            onPressed: () => Navigator.of(dialog).pop(true),
            child: Text(l10n.arb.settingsStorageClear),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    try {
      final removed = await ref.read(downloadsProvider.notifier).clearFailed();
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(l10n.arb.downloadsClearedFailedRecords(removed)),
          ),
        );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(l10n.arb.downloadsFailedToClearFailedRecords(e)),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final async = ref.watch(downloadsProvider);
    final sortMode = ref.watch(downloadSortProvider);
    final hasCompleted = async.value?.ready.isNotEmpty ?? false;
    final hasFailed = async.value?.failed.isNotEmpty ?? false;
    return SettingsScaffold(
      title: l10n.arb.settingsDownloads,
      actions: [
        LekisActionMenuButton<DownloadSortMode>(
          title: l10n.arb.playlistSort,
          tooltip: l10n.arb.playlistSort,
          icon: Icons.sort_rounded,
          onSelected: (value) =>
              ref.read(downloadSortProvider.notifier).set(value),
          actions: () => [
            LekisMenuAction(
              DownloadSortMode.default_,
              Icons.format_list_numbered_rounded,
              l10n.arb.radioSortDefault,
              selected: sortMode == DownloadSortMode.default_,
            ),
            LekisMenuAction(
              DownloadSortMode.title,
              Icons.sort_by_alpha_rounded,
              l10n.arb.playlistSortByTitle,
              selected: sortMode == DownloadSortMode.title,
            ),
            LekisMenuAction(
              DownloadSortMode.artist,
              Icons.person_outline_rounded,
              l10n.arb.playlistSortByArtist,
              selected: sortMode == DownloadSortMode.artist,
            ),
            LekisMenuAction(
              DownloadSortMode.album,
              Icons.album_outlined,
              l10n.arb.playlistSortByAlbum,
              selected: sortMode == DownloadSortMode.album,
            ),
            LekisMenuAction(
              DownloadSortMode.newest,
              Icons.schedule_rounded,
              l10n.arb.downloadsNewestFirst,
              selected: sortMode == DownloadSortMode.newest,
            ),
            LekisMenuAction(
              DownloadSortMode.largest,
              Icons.sd_storage_rounded,
              l10n.arb.downloadsLargestFirst,
              selected: sortMode == DownloadSortMode.largest,
            ),
          ],
        ),
        LekisActionMenuButton<String>(
          title: l10n.arb.downloadsBatchDownload,
          tooltip: l10n.arb.downloadsBatchDownload,
          onSelected: (value) {
            switch (value) {
              case 'loved':
                _downloadLoved(context, ref);
              case 'most-played':
                _downloadMostPlayed(context, ref);
              case 'clear-completed':
                _clearCompleted(context, ref);
              case 'play-downloaded':
                ref.read(downloadsProvider.notifier).playAllReady();
              case 'shuffle-downloaded':
                ref
                    .read(downloadsProvider.notifier)
                    .playAllReady(shuffle: true);
              case 'retry-failed':
                _retryFailed(context, ref);
              case 'clear-failed':
                _clearFailed(context, ref);
            }
          },
          actions: () => [
            LekisMenuAction(
              'loved',
              Icons.favorite_outline,
              l10n.arb.downloadsDownloadLiked,
            ),
            LekisMenuAction(
              'most-played',
              Icons.trending_up_rounded,
              l10n.arb.downloadsDownloadTopN50,
            ),
            if (hasCompleted)
              LekisMenuAction(
                'play-downloaded',
                Icons.play_arrow_rounded,
                l10n.arb.downloadsPlayDownloaded,
                startsGroup: true,
              ),
            if (hasCompleted)
              LekisMenuAction(
                'shuffle-downloaded',
                Icons.shuffle_rounded,
                l10n.arb.downloadsShuffleDownloaded,
              ),
            if (hasCompleted)
              LekisMenuAction(
                'clear-completed',
                Icons.delete_sweep_outlined,
                l10n.arb.downloadsClearCompletedDownloads2,
                startsGroup: true,
              ),
            if (hasFailed)
              LekisMenuAction(
                'retry-failed',
                Icons.refresh_rounded,
                l10n.arb.downloadsRetryAllFailed,
              ),
            if (hasFailed)
              LekisMenuAction(
                'clear-failed',
                Icons.error_outline_rounded,
                l10n.arb.downloadsClearFailedDownloads2,
              ),
          ],
        ),
        IconButton(
          tooltip: l10n.arb.pluginRefresh,
          onPressed: () => ref.read(downloadsProvider.notifier).refresh(),
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
      body: switch (async) {
        AsyncData(:final value) => _DownloadsBody(state: value),
        AsyncError(:final error) => LoadErrorView(
          error: error,
          onRetry: () => ref.read(downloadsProvider.notifier).refresh(),
        ),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }
}

/// 封面行的分隔线起点：与封面右侧的文字对齐。
const double _artworkTextInset =
    LekisSpacing.lg + LekisSizes.listArtwork + LekisSpacing.md;

enum _DownloadFilter { all, active, failed, ready }

class _DownloadsBody extends ConsumerStatefulWidget {
  const _DownloadsBody({required this.state});

  final DownloadsState state;

  @override
  ConsumerState<_DownloadsBody> createState() => _DownloadsBodyState();
}

class _DownloadsBodyState extends ConsumerState<_DownloadsBody> {
  _DownloadFilter _filter = _DownloadFilter.all;
  final TextEditingController _search = TextEditingController();
  String _query = '';
  int _viewVersion = -1;
  String _viewQuery = '';
  DownloadSortMode? _viewSort;
  List<int> _activeIds = const [];
  List<int> _failedIds = const [];
  List<int> _readyIds = const [];

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final state = widget.state;
    if (state.isEmpty) {
      return RefreshIndicator(
        onRefresh: () => ref.read(downloadsProvider.notifier).refresh(),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            SizedBox(
              height: 420,
              child: LekisEmptyState(
                mascot: LekisMascotPose.sitting,
                eyebrow: l10n.arb.downloadsOffline,
                title: l10n.arb.downloadsNoDownloadsYet,
                message: l10n.arb.downloadsTapDownloadOnASong,
              ),
            ),
          ],
        ),
      );
    }

    Widget section(String title, List<DownloadEntry> entries) =>
        SettingsSliverSection(
          title: title,
          itemCount: entries.length,
          dividerIndent: _artworkTextInset,
          itemBuilder: (_, i) => _DownloadTile(
            key: ValueKey(entries[i].trackId),
            entry: entries[i],
          ),
        );

    final hasQuery = _query.trim().isNotEmpty;
    final sortMode = ref.watch(downloadSortProvider);
    if (_viewVersion != state.structureVersion ||
        _viewQuery != _query ||
        _viewSort != sortMode) {
      _viewVersion = state.structureVersion;
      _viewQuery = _query;
      _viewSort = sortMode;
      final query = _query.trim().toLowerCase();
      bool matches(DownloadEntry entry) =>
          query.isEmpty ||
          entry.title.toLowerCase().contains(query) ||
          entry.subtitle.toLowerCase().contains(query);
      List<DownloadEntry> sorted(List<DownloadEntry> entries) {
        final list = [...entries];
        switch (sortMode) {
          case DownloadSortMode.default_:
            break;
          case DownloadSortMode.title:
            list.sort(
              (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
            );
          case DownloadSortMode.artist:
            list.sort((a, b) {
              final byArtist = a.subtitle.toLowerCase().compareTo(
                b.subtitle.toLowerCase(),
              );
              return byArtist != 0
                  ? byArtist
                  : a.title.toLowerCase().compareTo(b.title.toLowerCase());
            });
          case DownloadSortMode.album:
            list.sort((a, b) {
              final byAlbum = (a.track?.albumTitle ?? '')
                  .toLowerCase()
                  .compareTo((b.track?.albumTitle ?? '').toLowerCase());
              if (byAlbum != 0) return byAlbum;
              final byArtist = a.subtitle.toLowerCase().compareTo(
                b.subtitle.toLowerCase(),
              );
              return byArtist != 0
                  ? byArtist
                  : a.title.toLowerCase().compareTo(b.title.toLowerCase());
            });
          case DownloadSortMode.newest:
            list.sort(
              (a, b) => b.download.createdAt.toInt().compareTo(
                a.download.createdAt.toInt(),
              ),
            );
          case DownloadSortMode.largest:
            list.sort((a, b) => b.totalBytes.compareTo(a.totalBytes));
        }
        return list;
      }

      _activeIds = [
        for (final entry in sorted(
          state.active.where(matches).toList(growable: false),
        ))
          entry.trackId,
      ];
      _failedIds = [
        for (final entry in sorted(
          state.failed.where(matches).toList(growable: false),
        ))
          entry.trackId,
      ];
      _readyIds = [
        for (final entry in sorted(
          state.ready.where(matches).toList(growable: false),
        ))
          entry.trackId,
      ];
    }
    final active = _activeIds
        .map(state.entryFor)
        .whereType<DownloadEntry>()
        .toList(growable: false);
    final failed = _failedIds
        .map(state.entryFor)
        .whereType<DownloadEntry>()
        .toList(growable: false);
    final ready = _readyIds
        .map(state.entryFor)
        .whereType<DownloadEntry>()
        .toList(growable: false);
    final matchCount = active.length + failed.length + ready.length;

    final showAll = _filter == _DownloadFilter.all;
    final showActive = showAll || _filter == _DownloadFilter.active;
    final showFailed = showAll || _filter == _DownloadFilter.failed;
    final showReady = showAll || _filter == _DownloadFilter.ready;
    final anythingVisible =
        (showActive && active.isNotEmpty) ||
        (showFailed && failed.isNotEmpty) ||
        (showReady && ready.isNotEmpty);

    Widget chip(String label, _DownloadFilter value, int count) =>
        LekisChoiceChip(
          label: '$label $count',
          selected: _filter == value,
          onSelected: (_) => setState(() => _filter = value),
        );

    return RefreshIndicator(
      onRefresh: () => ref.read(downloadsProvider.notifier).refresh(),
      child: SettingsScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(child: _SummaryCard(state: state)),
          if (state.entries.length >= 8)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  LekisSpacing.xl,
                  0,
                  LekisSpacing.xl,
                  LekisSpacing.sm,
                ),
                child: TextField(
                  controller: _search,
                  textInputAction: TextInputAction.search,
                  onChanged: (value) => setState(() => _query = value),
                  decoration: InputDecoration(
                    hintText: l10n.arb.downloadsSearchDownloads,
                    prefixIcon: const Icon(Icons.search_rounded),
                    suffixIcon: _query.isEmpty
                        ? null
                        : IconButton(
                            tooltip: l10n.arb.playlistClearSearch,
                            onPressed: () {
                              _search.clear();
                              setState(() => _query = '');
                            },
                            icon: const Icon(Icons.close_rounded),
                          ),
                    isDense: true,
                  ),
                ),
              ),
            ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                LekisSpacing.xl,
                0,
                LekisSpacing.xl,
                LekisSpacing.md,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Wrap(
                      spacing: LekisSpacing.sm,
                      runSpacing: LekisSpacing.xs,
                      children: [
                        chip(
                          l10n.arb.podcastAllGenres,
                          _DownloadFilter.all,
                          matchCount,
                        ),
                        if (active.isNotEmpty)
                          chip(
                            l10n.arb.carModeQueue,
                            _DownloadFilter.active,
                            active.length,
                          ),
                        if (failed.isNotEmpty)
                          chip(
                            l10n.arb.downloadsFailed,
                            _DownloadFilter.failed,
                            failed.length,
                          ),
                        if (ready.isNotEmpty)
                          chip(
                            l10n.arb.downloadsDownloaded,
                            _DownloadFilter.ready,
                            ready.length,
                          ),
                      ],
                    ),
                  ),
                  if (showReady && ready.isNotEmpty) ...[
                    IconButton(
                      tooltip: l10n.arb.downloadsPlayFiltered,
                      onPressed: () =>
                          ref.read(playerActionsProvider).playTracks([
                            for (final entry in ready) entry.trackId,
                          ]),
                      icon: const Icon(Icons.play_arrow_rounded),
                    ),
                    IconButton(
                      tooltip: l10n.arb.downloadsShuffleFiltered,
                      onPressed: () =>
                          ref.read(playerActionsProvider).playTracks([
                            for (final entry in ready) entry.trackId,
                          ], shuffle: true),
                      icon: const Icon(Icons.shuffle_rounded),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (showActive && active.isNotEmpty)
            section(l10n.arb.downloadsQueue, active),
          if (showFailed && failed.isNotEmpty)
            section(l10n.arb.downloadsFailed, failed),
          if (showReady && ready.isNotEmpty)
            section(l10n.arb.downloadsDownloaded, ready),
          if (!anythingVisible)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.all(LekisSpacing.xl),
                child: Text(
                  hasQuery
                      ? l10n.arb.downloadsNoMatchingDownloads
                      : l10n.arb.downloadsNothingInFilter,
                  textAlign: TextAlign.center,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
