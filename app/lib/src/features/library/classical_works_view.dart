// 古典音乐「作曲家 → 作品 → 乐章」分级折叠视图（Classical Work → Movement Hierarchy）。
//
// 根据曲目标题中的标准乐章分隔模式（如 `Work: I. Allegro`、`Work - 2. Adagio`、
// `作品：第一乐章`）及所属专辑自动聚类为可折叠的作品卡片，支持按作品播放、
// 全部展开/收起及与平铺曲目列表无缝切换。

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../bridge/core_api.dart' as core;
import '../../bridge/dto.dart';
import '../../l10n/app_l10n.dart';
import '../../theme/theme.dart';
import '../player/player_providers.dart';
import 'widgets/empty_state.dart';
import 'widgets/page_gutter.dart';
import 'widgets/track_tile.dart';

/// 作品中的单个乐章条目。
@immutable
class ClassicalMovementEntry {
  const ClassicalMovementEntry({
    required this.track,
    required this.movementTitle,
    required this.globalIndex,
  });

  final TrackRowDto track;
  final String movementTitle;
  final int globalIndex;
}

/// 一部古典作品及其有序乐章集合。
@immutable
class ClassicalWorkGroup {
  const ClassicalWorkGroup({
    required this.workTitle,
    required this.movements,
    this.albumHint,
  });

  final String workTitle;
  final List<ClassicalMovementEntry> movements;
  final String? albumHint;

  int get totalDurationMs =>
      movements.fold<int>(0, (sum, m) => sum + m.track.durationMs.toInt());
}

final RegExp _workColonPattern = RegExp(
  r'^(.+?)\s*[:：]\s*((?:[IVXLCDM]+\.|No\.\s*\d+|\d+[.)、]|Movement\s+\d+|Mov\.\s*\d+|第[一二三四五六七八九十\d]+[乐樂]章).*)$',
  caseSensitive: false,
);

final RegExp _workDashPattern = RegExp(
  r'^(.+?)\s+[-–—]\s+((?:[IVXLCDM]+\.|No\.\s*\d+|\d+[.)、]|Movement\s+\d+|Mov\.\s*\d+|第[一二三四五六七八九十\d]+[乐樂]章).*)$',
  caseSensitive: false,
);

final RegExp _simpleColonPattern = RegExp(r'^(.{4,}?)\s*[:：]\s*(.+)$');

/// 将同一作曲家下的曲目按「作品 → 乐章」聚类。
List<ClassicalWorkGroup> groupClassicalWorks(List<TrackRowDto> tracks) {
  final workOrder = <String>[];
  final buckets = <String, List<ClassicalMovementEntry>>{};
  final albumHints = <String, String?>{};

  for (var i = 0; i < tracks.length; i++) {
    final track = tracks[i];
    final parsed = _splitWorkAndMovement(track);
    final key = parsed.workTitle;
    if (!buckets.containsKey(key)) {
      workOrder.add(key);
      buckets[key] = <ClassicalMovementEntry>[];
      albumHints[key] = track.albumTitle;
    }
    buckets[key]!.add(
      ClassicalMovementEntry(
        track: track,
        movementTitle: parsed.movementTitle,
        globalIndex: i,
      ),
    );
  }

  return [
    for (final key in workOrder)
      ClassicalWorkGroup(
        workTitle: key,
        movements: List<ClassicalMovementEntry>.unmodifiable(buckets[key]!),
        albumHint: albumHints[key],
      ),
  ];
}

({String workTitle, String movementTitle}) _splitWorkAndMovement(
  TrackRowDto track,
) {
  final raw = track.title.trim();
  for (final pattern in [_workColonPattern, _workDashPattern]) {
    final m = pattern.firstMatch(raw);
    if (m != null) {
      final work = m.group(1)!.trim();
      final mov = m.group(2)!.trim();
      if (work.isNotEmpty && mov.isNotEmpty) {
        return (workTitle: work, movementTitle: mov);
      }
    }
  }
  final simple = _simpleColonPattern.firstMatch(raw);
  if (simple != null) {
    final work = simple.group(1)!.trim();
    final mov = simple.group(2)!.trim();
    if (work.isNotEmpty && mov.isNotEmpty) {
      return (workTitle: work, movementTitle: mov);
    }
  }
  final album = track.albumTitle?.trim();
  if (album != null && album.isNotEmpty) {
    return (workTitle: album, movementTitle: raw);
  }
  return (workTitle: raw, movementTitle: raw);
}

/// 单个作曲家下的「作品 → 乐章」层级浏览页（内置作品树 / 平铺曲目切换）。
class ClassicalComposerWorksPage extends ConsumerStatefulWidget {
  const ClassicalComposerWorksPage({super.key, required this.composer});

  final String composer;

  static Route<void> route({required String composer}) =>
      MaterialPageRoute<void>(
        builder: (_) => ClassicalComposerWorksPage(composer: composer),
      );

  @override
  ConsumerState<ClassicalComposerWorksPage> createState() =>
      _ClassicalComposerWorksPageState();
}

class _ClassicalComposerWorksPageState
    extends ConsumerState<ClassicalComposerWorksPage> {
  late Future<List<TrackRowDto>> _future = _load();
  bool _groupedView = true;
  final Set<String> _collapsedWorks = {};

  Future<List<TrackRowDto>> _load() =>
      core.listComposerTracks(composer: widget.composer, offset: 0, limit: 500);

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final gutter = pageGutterOf(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.composer),
        actions: [
          IconButton(
            key: const ValueKey('classical-works.toggle-view'),
            tooltip: _groupedView
                ? l10n.pick(
                    '切换为曲目列表',
                    'Switch to flat track list',
                    zhTw: '切換為曲目清單',
                    ja: 'フラット曲リストに切替',
                  )
                : l10n.pick(
                    '切换为作品 / 乐章树',
                    'Switch to Works & Movements view',
                    zhTw: '切換為作品 / 樂章樹',
                    ja: '作品・楽章ツリーに切替',
                  ),
            onPressed: () => setState(() => _groupedView = !_groupedView),
            icon: Icon(
              _groupedView
                  ? Icons.format_list_bulleted_rounded
                  : Icons.account_tree_outlined,
            ),
          ),
        ],
      ),
      body: FutureBuilder<List<TrackRowDto>>(
        future: _future,
        builder: (context, snap) {
          if (snap.hasError) {
            return LoadErrorView(
              error: snap.error!,
              onRetry: () => setState(() => _future = _load()),
            );
          }
          final rows = snap.data;
          if (rows == null) {
            return const Center(child: CircularProgressIndicator());
          }
          if (rows.isEmpty) return const LibraryEmptyState();

          final actions = ref.read(playerActionsProvider);
          final works = groupClassicalWorks(rows);

          return ListView(
            padding: EdgeInsets.fromLTRB(
              gutter - LekisSpacing.sm,
              LekisSpacing.sm,
              gutter - LekisSpacing.sm,
              scrollEndPadding(context),
            ),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  LekisSpacing.sm,
                  0,
                  LekisSpacing.sm,
                  LekisSpacing.md,
                ),
                child: Wrap(
                  spacing: LekisSpacing.sm,
                  runSpacing: LekisSpacing.xs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    FilledButton.icon(
                      onPressed: () => actions.playRows(rows),
                      icon: const Icon(Icons.play_arrow_rounded),
                      label: Text(
                        l10n.pick(
                          '播放全部',
                          'Play all',
                          zhTw: '播放全部',
                          ja: 'すべて再生',
                        ),
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => actions.playRows(rows, shuffle: true),
                      icon: const Icon(Icons.shuffle_rounded),
                      label: Text(
                        l10n.pick('随机播放', 'Shuffle', zhTw: '隨機播放', ja: 'シャッフル'),
                      ),
                    ),
                    if (_groupedView && works.length > 1)
                      TextButton.icon(
                        onPressed: () => setState(() {
                          if (_collapsedWorks.length == works.length) {
                            _collapsedWorks.clear();
                          } else {
                            _collapsedWorks
                              ..clear()
                              ..addAll(works.map((w) => w.workTitle));
                          }
                        }),
                        icon: Icon(
                          _collapsedWorks.length == works.length
                              ? Icons.unfold_more_rounded
                              : Icons.unfold_less_rounded,
                          size: 18,
                        ),
                        label: Text(
                          _collapsedWorks.length == works.length
                              ? l10n.pick(
                                  '全部展开',
                                  'Expand all',
                                  zhTw: '全部展開',
                                  ja: 'すべて展開',
                                )
                              : l10n.pick(
                                  '全部收起',
                                  'Collapse all',
                                  zhTw: '全部收合',
                                  ja: 'すべて折りたたむ',
                                ),
                        ),
                      ),
                  ],
                ),
              ),
              if (_groupedView)
                for (final work in works)
                  _ClassicalWorkCard(
                    work: work,
                    expanded: !_collapsedWorks.contains(work.workTitle),
                    onToggleExpanded: () => setState(() {
                      if (!_collapsedWorks.remove(work.workTitle)) {
                        _collapsedWorks.add(work.workTitle);
                      }
                    }),
                    onPlayWork: () => actions.playRows([
                      for (final m in work.movements) m.track,
                    ]),
                    onPlayMovement: (idx) => actions.playRows([
                      for (final m in work.movements) m.track,
                    ], start: idx),
                  )
              else
                for (var i = 0; i < rows.length; i++)
                  TrackTile(
                    track: rows[i],
                    onTap: () => actions.playRows(rows, start: i),
                  ),
            ],
          );
        },
      ),
    );
  }
}

class _ClassicalWorkCard extends StatelessWidget {
  const _ClassicalWorkCard({
    required this.work,
    required this.expanded,
    required this.onToggleExpanded,
    required this.onPlayWork,
    required this.onPlayMovement,
  });

  final ClassicalWorkGroup work;
  final bool expanded;
  final VoidCallback onToggleExpanded;
  final VoidCallback onPlayWork;
  final ValueChanged<int> onPlayMovement;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    final count = work.movements.length;

    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: LekisSpacing.md),
      color: colors.surfaceVariant.withValues(alpha: 0.35),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(LekisRadius.md),
        side: BorderSide(color: colors.outline.withValues(alpha: 0.45)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: onToggleExpanded,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                LekisSpacing.md,
                LekisSpacing.md,
                LekisSpacing.sm,
                LekisSpacing.md,
              ),
              child: Row(
                children: [
                  Icon(
                    expanded
                        ? Icons.expand_more_rounded
                        : Icons.chevron_right_rounded,
                    color: colors.onSurfaceVariant,
                  ),
                  const SizedBox(width: LekisSpacing.xs),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          work.workTitle,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${l10n.pick('$count 个乐章', '$count movements', zhTw: '$count 個樂章', ja: '$count 楽章')} · ${formatDuration(work.totalDurationMs)}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                            fontFeatures: LekisText.tabularFigures,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton.filledTonal(
                    tooltip: l10n.pick(
                      '播放该作品',
                      'Play work',
                      zhTw: '播放此作品',
                      ja: 'この作品を再生',
                    ),
                    onPressed: onPlayWork,
                    icon: const Icon(Icons.play_arrow_rounded, size: 20),
                  ),
                ],
              ),
            ),
          ),
          if (expanded) ...[
            const Divider(height: 1),
            for (var i = 0; i < work.movements.length; i++)
              ListTile(
                dense: true,
                leading: SizedBox(
                  width: 28,
                  child: Text(
                    '${i + 1}.',
                    textAlign: TextAlign.end,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontFeatures: LekisText.tabularFigures,
                    ),
                  ),
                ),
                title: Text(
                  work.movements[i].movementTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: work.movements[i].track.artistLine.isNotEmpty
                    ? Text(
                        work.movements[i].track.artistLine,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      )
                    : null,
                trailing: Text(
                  formatDuration(work.movements[i].track.durationMs.toInt()),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.onSurfaceVariant,
                    fontFeatures: LekisText.tabularFigures,
                  ),
                ),
                onTap: () => onPlayMovement(i),
              ),
          ],
        ],
      ),
    );
  }
}
