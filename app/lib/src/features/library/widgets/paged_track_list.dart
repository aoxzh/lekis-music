import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/features/downloads/downloads_providers.dart';
import 'package:lekis/src/features/library/library_actions.dart';
import 'package:lekis/src/features/library/library_providers.dart';
import 'package:lekis/src/features/library/local_file_actions.dart';
import 'package:lekis/src/features/library/tag_editor_dialog.dart';
import 'package:lekis/src/features/library/widgets/alphabet_index_bar.dart';
import 'package:lekis/src/features/library/widgets/empty_state.dart';
import 'package:lekis/src/features/library/widgets/page_gutter.dart';
import 'package:lekis/src/features/library/widgets/track_tile.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/player/queue_actions.dart';
import 'package:lekis/src/features/playlists/add_to_playlist_sheet.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:lekis/src/widgets/liquid_glass.dart';
import 'package:lekis/src/widgets/skeleton.dart';
import 'package:material_ui/material_ui.dart';

export 'package:lekis/src/features/library/widgets/track_tile.dart'
    show SharedTrackMetadata, TrackQualityBadge;

/// A song list over a [PagedList] that stays smooth at 100k+ rows:
/// fixed `itemExtent`, pages fetched on demand, small thumbnails only.
class PagedTrackList extends ConsumerStatefulWidget {
  const PagedTrackList({
    super.key,
    required this.list,
    this.empty,
    this.header,
    this.showHeaderWhenEmpty = false,
    this.indexOffsets,
    this.playContext,
    this.pluginId,
    this.deduplicateSharedMetadata,
  });

  final PagedList<TrackRowDto> list;
  final Widget? empty;

  /// Optional fixed widget above the rows (scrolls with them).
  final Widget? header;

  /// 列表为空时是否仍然显示 [header]（文件夹视图的目录列表就在 header 里）。
  final bool showHeaderWhenEmpty;

  /// 首字母快速索引偏移（仅在按标题排序的长列表上传入，UIX-05）。
  final List<LetterOffsetDto>? indexOffsets;

  /// 列表对应的核心播放上下文。传入后，点击任意一行会从该行在完整
  /// 上下文中的位置开播，而不是只播放已加载的几页。
  final PlayContextDto? playContext;
  final String? pluginId;

  /// Whether to suppress per-row album / quality badge repetition when all
  /// tracks in the list share identical values. Defaults to `true` for folder
  /// track lists ([PlayContextDto_Folder]) and `false` elsewhere.
  final bool? deduplicateSharedMetadata;

  @override
  ConsumerState<PagedTrackList> createState() => _PagedTrackListState();
}

class _PagedTrackListState extends ConsumerState<PagedTrackList> {
  static const int _batchSelectCap = 2000;

  final _controller = ScrollController();
  final Map<int, TrackRowDto> _selected = <int, TrackRowDto>{};
  int? _selectionAnchor;
  bool _allSelected = false;
  bool _batchBusy = false;
  int _batchOpId = 0;
  Completer<void>? _pendingPageWait;
  PagedList<TrackRowDto>? _sharedMetaList;
  int _sharedMetaRevision = -1;
  SharedTrackMetadata _sharedMeta = SharedTrackMetadata.empty;

  SharedTrackMetadata _sharedMetadataFor(
    PagedList<TrackRowDto> list,
    bool deduplicate,
  ) {
    if (!deduplicate) return SharedTrackMetadata.empty;
    if (identical(_sharedMetaList, list) &&
        _sharedMetaRevision == list.revision) {
      return _sharedMeta;
    }
    _sharedMetaList = list;
    _sharedMetaRevision = list.revision;
    return _sharedMeta = SharedTrackMetadata.detectFromPagedList(list);
  }

  void _cancelPendingPageWait() {
    final wait = _pendingPageWait;
    _pendingPageWait = null;
    if (wait != null && !wait.isCompleted) {
      wait.complete();
    }
  }

  @override
  void didUpdateWidget(covariant PagedTrackList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.list != widget.list) {
      _selected.clear();
      _selectionAnchor = null;
      _allSelected = false;
      _batchBusy = false;
      _batchOpId++;
      _cancelPendingPageWait();
    }
  }

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_handleKeyEvent);
  }

  bool _handleKeyEvent(KeyEvent event) {
    if (!mounted || _selected.isEmpty) return false;
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.escape) {
      return false;
    }
    if (ModalRoute.of(context)?.isCurrent == false) return false;
    // Let focused text inputs handle Escape (e.g. search bar / filter).
    final focusCtx = FocusManager.instance.primaryFocus?.context;
    if (focusCtx != null &&
        focusCtx.mounted &&
        ((focusCtx is StatefulElement && focusCtx.state is EditableTextState) ||
            focusCtx.findAncestorStateOfType<EditableTextState>() != null)) {
      return false;
    }
    _clearSelection();
    return true;
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleKeyEvent);
    _cancelPendingPageWait();
    _controller.dispose();
    super.dispose();
  }

  void _toggleSelected(TrackRowDto row, {int? index}) {
    setState(() {
      if (_selected.containsKey(row.id)) {
        _selected.remove(row.id);
        _allSelected = false;
      } else {
        _selected[row.id] = row;
      }
      if (index != null) _selectionAnchor = index;
    });
  }

  void _selectRange(int from, int to) {
    final start = math.min(from, to);
    final end = math.max(from, to);
    setState(() {
      for (var i = start; i <= end; i++) {
        final item = widget.list.itemAt(i);
        if (item != null) _selected[item.id] = item;
      }
      _allSelected = false;
    });
  }

  void _clearSelection() {
    if (_selected.isEmpty) return;
    setState(() {
      _selected.clear();
      _selectionAnchor = null;
      _allSelected = false;
    });
  }

  void _onRowTap(int index, TrackRowDto row) {
    final keyboard = HardwareKeyboard.instance;
    final toggleMod = keyboard.isControlPressed || keyboard.isMetaPressed;
    final rangeMod = keyboard.isShiftPressed;
    if (rangeMod && _selectionAnchor != null) {
      _selectRange(_selectionAnchor!, index);
      return;
    }
    if (toggleMod) {
      _toggleSelected(row, index: index);
      return;
    }
    if (_selected.isNotEmpty) {
      _toggleSelected(row, index: index);
    } else {
      _selectionAnchor = index;
      _play(index);
    }
  }

  bool get _isAllSelected {
    if (_selected.isEmpty) return false;
    if (_allSelected) return true;
    final total = widget.list.itemCount;
    return total > 0 && _selected.length >= total;
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<({List<TrackRowDto> items, bool truncated})> _collectTracksUpTo(
    PagedList<TrackRowDto> list,
    int limit,
  ) async {
    final out = <TrackRowDto>[];
    final seen = <int>{};
    var index = 0;
    while (out.length < limit) {
      if (!mounted || widget.list != list || list.error != null) break;
      if (index >= list.itemCount) break;
      TrackRowDto? row;
      try {
        row = list.itemAt(index);
      } on FlutterError {
        break;
      }
      if (row == null) {
        // Wait for PagedList to finish loading the requested page, tolerating
        // unrelated notifications (e.g. _probeTotal or adjacent prefetches)
        // and safe against disposal if the caller swaps lists mid-flight.
        final deadline = DateTime.now().add(const Duration(seconds: 5));
        for (var waits = 0; waits < 8 && row == null; waits++) {
          final remaining = deadline.difference(DateTime.now());
          if (remaining <= Duration.zero) break;
          final completer = Completer<void>();
          _pendingPageWait = completer;
          void onChange() {
            if (!completer.isCompleted) completer.complete();
          }

          try {
            list.addListener(onChange);
          } on FlutterError {
            _pendingPageWait = null;
            break;
          }
          try {
            await completer.future.timeout(remaining, onTimeout: () {});
          } finally {
            if (identical(_pendingPageWait, completer)) {
              _pendingPageWait = null;
            }
            try {
              list.removeListener(onChange);
            } on FlutterError {
              // The previous PagedList was disposed while awaiting.
            }
          }
          if (!mounted || widget.list != list || list.error != null) break;
          if (index >= list.itemCount) break;
          try {
            row = list.itemAt(index);
          } on FlutterError {
            break;
          }
        }
      }
      if (row == null) break;
      if (seen.add(row.id)) out.add(row);
      index++;
    }
    final truncated =
        mounted &&
        widget.list == list &&
        out.length >= limit &&
        list.itemCount > out.length;
    return (items: out, truncated: truncated);
  }

  Future<void> _toggleSelectAll() async {
    if (_batchBusy) return;
    if (_isAllSelected) {
      _clearSelection();
      return;
    }
    final list = widget.list;
    final opId = ++_batchOpId;
    setState(() => _batchBusy = true);
    try {
      final result = await _collectTracksUpTo(list, _batchSelectCap);
      if (!mounted || widget.list != list || _batchOpId != opId) return;
      setState(() {
        _selected
          ..clear()
          ..addEntries(result.items.map((r) => MapEntry(r.id, r)));
        _allSelected = _selected.isNotEmpty;
      });
      if (result.truncated) {
        _showSnack(
          context.l10n.arb.libraryBatchSelectCapped(result.items.length),
        );
      }
    } catch (e) {
      if (mounted && widget.list == list && _batchOpId == opId) {
        _showSnack(describeCoreError(e));
      }
    } finally {
      if (mounted && _batchOpId == opId) {
        setState(() => _batchBusy = false);
      }
    }
  }

  bool _allSelectedLoved(Map<int, bool> overrides) {
    if (_selected.isEmpty) return false;
    return _selected.values.every((row) => overrides[row.id] ?? row.loved);
  }

  Future<void> _batchToggleFavorite() async {
    if (_batchBusy || _selected.isEmpty) return;
    final overrides = ref.read(lovedOverridesProvider);
    final rows = _selected.values.toList(growable: false);
    final targetLoved = !_allSelectedLoved(overrides);
    final toUpdate = [
      for (final row in rows)
        if ((overrides[row.id] ?? row.loved) != targetLoved) row.id,
    ];
    final ids = toUpdate.isEmpty ? [for (final row in rows) row.id] : toUpdate;
    final opId = ++_batchOpId;
    setState(() => _batchBusy = true);
    var succeeded = 0;
    var failed = 0;
    try {
      final actions = ref.read(libraryActionsProvider);
      const chunkSize = 16;
      for (var i = 0; i < ids.length; i += chunkSize) {
        if (!mounted || _batchOpId != opId) return;
        final chunk = ids.skip(i).take(chunkSize);
        final results = await Future.wait([
          for (final id in chunk) actions.setLoved(id, targetLoved),
        ]);
        if (!mounted || _batchOpId != opId) return;
        for (final ok in results) {
          if (ok) {
            succeeded++;
          } else {
            failed++;
          }
        }
      }
      if (!mounted || _batchOpId != opId) return;
      final arb = context.l10n.arb;
      if (succeeded > 0) {
        _showSnack(
          targetLoved
              ? arb.libraryBatchFavorited(succeeded)
              : arb.libraryBatchUnfavorited(succeeded),
        );
        if (failed == 0) _clearSelection();
      } else if (failed > 0) {
        _showSnack(arb.libraryFailedToUpdateFavoritePlease);
      }
    } finally {
      if (mounted && _batchOpId == opId) {
        setState(() => _batchBusy = false);
      }
    }
  }

  Future<void> _batchDownload() async {
    if (_batchBusy || _selected.isEmpty) return;
    // Match single-track download availability: local tracks are already on
    // disk and should not be counted as newly queued downloads.
    final downloadableIds = [
      for (final row in _selected.values)
        if (!row.isLocal) row.id,
    ];
    if (downloadableIds.isEmpty) {
      _showSnack(context.l10n.arb.libraryNoTracksAvailableToDownload);
      _clearSelection();
      return;
    }
    final opId = ++_batchOpId;
    setState(() => _batchBusy = true);
    try {
      final queued = await ref
          .read(downloadsProvider.notifier)
          .downloadTracks(downloadableIds);
      if (!mounted || _batchOpId != opId) return;
      final arb = context.l10n.arb;
      _showSnack(
        queued > 0
            ? arb.libraryBatchQueuedDownloads(queued)
            : arb.libraryBatchAlreadyDownloaded,
      );
      _clearSelection();
    } catch (e) {
      if (!mounted || _batchOpId != opId) return;
      _showSnack(
        context.l10n.arb.downloadsDownloadFailedDetail(describeCoreError(e)),
      );
    } finally {
      if (mounted && _batchOpId == opId) {
        setState(() => _batchBusy = false);
      }
    }
  }

  Future<void> _editSelectedTags() async {
    final ids = _selected.keys.toList(growable: false);
    if (ids.isEmpty) return;
    await showBatchTagEditor(context, trackIds: ids);
    if (mounted) _clearSelection();
  }

  Future<void> _deleteSelectedLocalFiles() async {
    final rows = _selected.values.toList(growable: false);
    if (rows.isEmpty) return;
    setState(() => _batchBusy = true);
    try {
      final deleted = await batchDeleteLocalTrackFilesFlow(context, ref, rows);
      if (mounted && deleted) _clearSelection();
    } finally {
      if (mounted) setState(() => _batchBusy = false);
    }
  }

  void _queueSelected(QueuePlacement where) {
    final ids = _selected.keys.toList(growable: false);
    if (ids.isEmpty) return;
    queueTracks(context, ids, where: where);
    _clearSelection();
  }

  Future<void> _addSelectedToPlaylist() async {
    final ids = _selected.keys.toList(growable: false);
    if (ids.isEmpty) return;
    final added = await showAddTracksToPlaylistSheet(
      context,
      ref,
      trackIds: ids,
    );
    if (mounted && added) _clearSelection();
  }

  void _play(int index) {
    final context = widget.playContext;
    if (context != null) {
      // The core expands the whole context itself, so a 100k-row library
      // does not need every id materialised in Dart.
      unawaited(
        ref.read(playerActionsProvider).playContext(context, startIndex: index),
      );
      return;
    }
    // Fallback for callers without a core context: play the loaded window
    // (up to ~3 pages) around the tapped row.
    final (rows, start) = widget.list.loadedWindow(index);
    ref.read(playerActionsProvider).playRows(rows, start: start);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.list,
      builder: (context, _) {
        final list = widget.list;
        final loading =
            list.isInitialLoading && list.error == null && !list.isEmpty;
        return LekisLoadingSwitcher(
          loading: loading,
          skeleton: SkeletonTrackListView(header: widget.header),
          child: loading ? const SizedBox.shrink() : _body(context),
        );
      },
    );
  }

  Widget _body(BuildContext context) {
    final gutter = pageGutterOf(context);
    final list = widget.list;
    if (list.error != null) {
      return LoadErrorView(error: list.error!, onRetry: list.retry);
    }
    if (list.isEmpty) {
      final empty = widget.empty ?? const LibraryEmptyState();
      if (widget.showHeaderWhenEmpty && widget.header != null) {
        return Scrollbar(
          controller: _controller,
          child: ListView(
            controller: _controller,
            padding: EdgeInsets.only(bottom: scrollEndPadding(context)),
            children: [widget.header!, empty],
          ),
        );
      }
      return empty;
    }
    final density = ref.watch(listDensityProvider);
    final rowExtent = TrackTile.extentFor(context, density: density);
    final deduplicate =
        widget.deduplicateSharedMetadata ??
        widget.playContext is PlayContextDto_Folder;
    final shared = _sharedMetadataFor(list, deduplicate);
    final offsets = widget.indexOffsets;
    final showIndex =
        offsets != null && offsets.length >= 2 && list.itemCount >= 15;
    final rows = SliverPadding(
      padding: EdgeInsets.fromLTRB(
        gutter - LekisSpacing.sm,
        0,
        gutter - LekisSpacing.sm + (showIndex ? LekisSpacing.xl : 0),
        0,
      ),
      sliver: SliverFixedExtentList.builder(
        itemExtent: rowExtent,
        itemCount: list.itemCount,
        itemBuilder: (context, i) {
          final row = list.itemAt(i);
          if (row == null) return SkeletonTrackTile(index: i);
          final hideAlbum =
              shared.albumTitle != null &&
              row.albumTitle?.trim() == shared.albumTitle;
          final hideQuality =
              shared.qualityBadge != null &&
              row.qualityBadge?.trim() == shared.qualityBadge;
          return TrackTile(
            track: row,
            density: density,
            extentOverride: rowExtent,
            showAlbum: !hideAlbum,
            showQualityBadge: !hideQuality,
            onlinePlugin: widget.pluginId != null,
            pluginId: widget.pluginId,
            selected: _selected.containsKey(row.id),
            onTap: () => _onRowTap(i, row),
            onLongPress: () => _toggleSelected(row, index: i),
          );
        },
      ),
    );
    final content = Scrollbar(
      controller: _controller,
      interactive: true,
      // Rows of pages still loading shimmer from one shared ticker.
      child: LekisShimmer(
        child: CustomScrollView(
          controller: _controller,
          scrollCacheExtent: const ScrollCacheExtent.pixels(300),
          slivers: [
            if (widget.header != null) SliverToBoxAdapter(child: widget.header),
            rows,
            SliverPadding(
              // 选择模式下底部浮着操作条，再多留出它的高度。
              padding: EdgeInsets.only(
                bottom:
                    scrollEndPadding(context) +
                    (_selected.isEmpty
                        ? 0
                        : LekisSizes.touchTargetMin * 2 + LekisSpacing.xl),
              ),
            ),
          ],
        ),
      ),
    );
    final flatChrome = _selected.isNotEmpty || showIndex;
    final arb = context.l10n.arb;
    final colors = context.lekisColors;
    final lovedOverrides = _selected.isEmpty
        ? const <int, bool>{}
        : ref.watch(lovedOverridesProvider);
    final allLoved = _allSelectedLoved(lovedOverrides);
    final allSelected = _isAllSelected;

    return Stack(
      children: [
        Positioned.fill(child: content),
        if (showIndex)
          Positioned.fill(
            child: Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: EdgeInsets.only(bottom: scrollEndPadding(context)),
                child: AlphabetIndexBar(
                  offsets: offsets,
                  flat: flatChrome,
                  onSelect: (row) => jumpScrollControllerToRow(
                    _controller,
                    rowIndex: row,
                    itemExtent: rowExtent,
                  ),
                ),
              ),
            ),
          ),
        if (_selected.isNotEmpty)
          Positioned(
            left: LekisSpacing.lg,
            right: LekisSpacing.lg,
            bottom: LekisSpacing.lg,
            child: SafeArea(
              top: false,
              child: Align(
                alignment: Alignment.bottomCenter,
                child: LekisGlassCapsule(
                  key: const ValueKey('paged-track-list.batch-toolbar'),
                  radius: LekisRadius.lg,
                  child: Material(
                    type: MaterialType.transparency,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: LekisSpacing.md,
                        vertical: LekisSpacing.sm,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Wrap(
                            crossAxisAlignment: WrapCrossAlignment.center,
                            alignment: WrapAlignment.center,
                            spacing: LekisSpacing.xs,
                            runSpacing: LekisSpacing.xs,
                            children: [
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: LekisSpacing.xs,
                                ),
                                child: Text(
                                  arb.librarySelected(_selected.length),
                                  style: Theme.of(context).textTheme.labelLarge
                                      ?.copyWith(
                                        fontWeight: FontWeight.w600,
                                        fontFeatures: LekisText.tabularFigures,
                                      ),
                                ),
                              ),
                              TextButton.icon(
                                key: const ValueKey(
                                  'paged-track-list.select-all',
                                ),
                                onPressed: _batchBusy ? null : _toggleSelectAll,
                                icon: Icon(
                                  allSelected
                                      ? Icons.deselect_rounded
                                      : Icons.done_all_rounded,
                                  size: 18,
                                ),
                                label: Text(
                                  allSelected
                                      ? arb.libraryDeselectAll
                                      : arb.librarySelectAll,
                                ),
                              ),
                              TextButton(
                                key: const ValueKey(
                                  'paged-track-list.clear-selection',
                                ),
                                onPressed: _batchBusy ? null : _clearSelection,
                                child: Text(arb.libraryClear),
                              ),
                            ],
                          ),
                          const SizedBox(height: LekisSpacing.xs),
                          Wrap(
                            crossAxisAlignment: WrapCrossAlignment.center,
                            alignment: WrapAlignment.center,
                            spacing: LekisSpacing.sm,
                            runSpacing: LekisSpacing.xs,
                            children: [
                              OutlinedButton.icon(
                                key: const ValueKey(
                                  'paged-track-list.batch-favorite',
                                ),
                                onPressed: _batchBusy
                                    ? null
                                    : _batchToggleFavorite,
                                icon: Icon(
                                  allLoved
                                      ? Icons.favorite_rounded
                                      : Icons.favorite_border_rounded,
                                  color: allLoved ? colors.accent : null,
                                ),
                                label: Text(
                                  allLoved
                                      ? arb.libraryUnlike
                                      : arb.libraryLike,
                                ),
                              ),
                              OutlinedButton.icon(
                                key: const ValueKey(
                                  'paged-track-list.batch-download',
                                ),
                                onPressed: _batchBusy ? null : _batchDownload,
                                icon: const Icon(
                                  Icons.download_for_offline_outlined,
                                ),
                                label: Text(arb.downloadsDownload),
                              ),
                              OutlinedButton.icon(
                                key: const ValueKey(
                                  'paged-track-list.batch-play-next',
                                ),
                                onPressed: _batchBusy
                                    ? null
                                    : () => _queueSelected(QueuePlacement.next),
                                icon: const Icon(Icons.queue_play_next_rounded),
                                label: Text(QueueStrings.playNext),
                              ),
                              OutlinedButton.icon(
                                key: const ValueKey(
                                  'paged-track-list.batch-add-queue',
                                ),
                                onPressed: _batchBusy
                                    ? null
                                    : () => _queueSelected(QueuePlacement.end),
                                icon: const Icon(Icons.add_to_queue_rounded),
                                label: Text(QueueStrings.addToQueue),
                              ),
                              OutlinedButton.icon(
                                key: const ValueKey(
                                  'paged-track-list.batch-add-playlist',
                                ),
                                onPressed: _batchBusy
                                    ? null
                                    : _addSelectedToPlaylist,
                                icon: const Icon(Icons.playlist_add_rounded),
                                label: Text(arb.homeAddToPlaylist),
                              ),
                              FilledButton.icon(
                                key: const ValueKey(
                                  'paged-track-list.batch-edit-tags',
                                ),
                                onPressed: _batchBusy
                                    ? null
                                    : _editSelectedTags,
                                icon: const Icon(Icons.edit_note_rounded),
                                label: Text(arb.libraryBatchEditTags),
                              ),
                              if (widget.pluginId == null &&
                                  _selected.values.any(
                                    (row) => canDeleteLocalFile(
                                      row,
                                      gateway: ref.read(
                                        localFileGatewayProvider,
                                      ),
                                    ),
                                  ))
                                OutlinedButton.icon(
                                  key: const ValueKey(
                                    'paged-track-list.batch-delete-local',
                                  ),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: colors.danger,
                                    side: BorderSide(color: colors.danger),
                                  ),
                                  onPressed: _batchBusy
                                      ? null
                                      : _deleteSelectedLocalFiles,
                                  icon: const Icon(
                                    Icons.delete_forever_outlined,
                                  ),
                                  label: Text(arb.localFileBatchDelete),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
