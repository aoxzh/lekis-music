// 歌单缺失 / 离线曲目占位行与「查找替代音源 / 重新绑定」弹层。
//
// 当歌单中的某条曲目因音源离线、文件移动或删除而变为 `entry.track == null`
// 时，以柔和占位徽章清晰标示状态，并提供一键曲库搜索并原地重新绑定到新曲目的能力，
// 避免死点击或直接丢失歌单排序位置。

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../bridge/core_api.dart' as core;
import '../../bridge/dto.dart';
import '../../l10n/app_l10n.dart';
import '../../theme/theme.dart';
import '../../widgets/action_menu.dart';
import '../../widgets/adaptive_panel.dart';
import '../../widgets/mascot.dart';
import '../library/widgets/track_tile.dart' show formatDuration;
import '../sources/common.dart';
import 'playlist_providers.dart';
import 'playlist_strings.dart';

/// 从 `trackUid` 中提取可供展示的简短提示（避免把长哈希直接塞进标题）。
String _readableUidHint(String trackUid) {
  final trimmed = trackUid.trim();
  if (trimmed.isEmpty) return '';
  final lastColon = trimmed.lastIndexOf(':');
  final tail = lastColon >= 0 && lastColon + 1 < trimmed.length
      ? trimmed.substring(lastColon + 1)
      : trimmed;
  return tail.length > 24 ? '${tail.substring(0, 24)}…' : tail;
}

/// 打开「查找替代曲目 / 重新绑定」面板，在原位置替换为曲库中的可用曲目。
Future<bool> showRebindMissingTrackPanel(
  BuildContext context,
  WidgetRef ref, {
  required int playlistId,
  required PlaylistEntryDto entry,
}) async {
  final rebound = await showLekisPanel<bool>(
    context,
    builder: (_) =>
        _RebindMissingTrackPanel(playlistId: playlistId, entry: entry),
  );
  if (rebound == true) {
    ref.invalidate(playlistEntriesProvider(playlistId));
    ref.invalidate(playlistsProvider);
    return true;
  }
  return false;
}

/// 歌单中不可用 / 离线曲目的占位展示行。
class PlaylistMissingTrackTile extends ConsumerWidget {
  const PlaylistMissingTrackTile({
    super.key,
    required this.playlistId,
    required this.entry,
    required this.index,
    required this.selecting,
    required this.selected,
    required this.canReorder,
    required this.onToggleSelect,
    required this.canMoveUp,
    required this.canMoveDown,
    required this.canMoveToTop,
    required this.canMoveToBottom,
    required this.onMoveUp,
    required this.onMoveDown,
    required this.onMoveToTop,
    required this.onMoveToBottom,
    required this.onRemove,
  });

  final int playlistId;
  final PlaylistEntryDto entry;
  final int index;
  final bool selecting;
  final bool selected;
  final bool canReorder;
  final VoidCallback onToggleSelect;
  final bool canMoveUp;
  final bool canMoveDown;
  final bool canMoveToTop;
  final bool canMoveToBottom;
  final VoidCallback onMoveUp;
  final VoidCallback onMoveDown;
  final VoidCallback onMoveToTop;
  final VoidCallback onMoveToBottom;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    final uidHint = _readableUidHint(entry.trackUid);

    Future<void> openRebind() async {
      await showRebindMissingTrackPanel(
        context,
        ref,
        playlistId: playlistId,
        entry: entry,
      );
    }

    return InkWell(
      key: ValueKey('playlist.missing.${entry.positionKey}'),
      onTap: selecting ? onToggleSelect : openRebind,
      onLongPress: onToggleSelect,
      borderRadius: BorderRadius.circular(LekisRadius.sm),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: LekisSpacing.sm,
          vertical: LekisSpacing.xs,
        ),
        child: Row(
          children: [
            if (selecting)
              SizedBox(
                width: 32,
                child: Checkbox(
                  value: selected,
                  onChanged: (_) => onToggleSelect(),
                ),
              )
            else if (canReorder)
              ReorderableDragStartListener(
                index: index,
                child: Padding(
                  padding: const EdgeInsets.only(right: LekisSpacing.xs),
                  child: Icon(
                    Icons.drag_indicator_rounded,
                    size: 18,
                    color: colors.onSurfaceVariant.withValues(alpha: 0.55),
                  ),
                ),
              ),
            SizedBox.square(
              dimension: LekisSizes.listArtwork,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.surfaceVariant.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(LekisRadius.artworkList),
                  border: Border.all(
                    color: colors.outline.withValues(alpha: 0.7),
                  ),
                ),
                child: Icon(
                  Icons.cloud_off_rounded,
                  size: 20,
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(width: LekisSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          PlaylistStrings.trackUnavailable,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colors.onSurfaceVariant,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      const SizedBox(width: LekisSpacing.xs),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: colors.surfaceVariant,
                          borderRadius: BorderRadius.circular(LekisRadius.pill),
                          border: Border.all(
                            color: colors.outline.withValues(alpha: 0.6),
                          ),
                        ),
                        child: Text(
                          l10n.pick(
                            '离线 / 缺失',
                            'Missing',
                            zhTw: '離線 / 缺失',
                            ja: 'オフライン / 不在',
                          ),
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: colors.onSurfaceVariant,
                            fontSize: 10,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (uidHint.isNotEmpty)
                    Text(
                      l10n.pick(
                        '原音源暂不可用（$uidHint）· 点击查找替代',
                        'Source unavailable ($uidHint) · Tap to rebind',
                        zhTw: '原音源暫不可用（$uidHint）· 點擊尋找替代',
                        ja: '元ソースが利用不可（$uidHint）・タップで再紐付け',
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant.withValues(alpha: 0.8),
                      ),
                    ),
                ],
              ),
            ),
            if (!selecting) ...[
              const SizedBox(width: LekisSpacing.xs),
              TextButton.icon(
                key: ValueKey('playlist.missing.rebind.${entry.positionKey}'),
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                onPressed: openRebind,
                icon: const Icon(Icons.find_replace_rounded, size: 16),
                label: Text(
                  l10n.pick('查找替代', 'Rebind', zhTw: '尋找替代', ja: '再紐付け'),
                ),
              ),
            ],
            LekisActionMenuButton<String>(
              tooltip: PlaylistStrings.entryActions,
              compact: true,
              title: PlaylistStrings.trackUnavailable,
              onSelected: (value) {
                switch (value) {
                  case 'rebind':
                    unawaited(openRebind());
                  case 'up':
                    onMoveUp();
                  case 'down':
                    onMoveDown();
                  case 'top':
                    onMoveToTop();
                  case 'bottom':
                    onMoveToBottom();
                  case 'remove':
                    onRemove();
                }
              },
              actions: () => [
                LekisMenuAction(
                  'rebind',
                  Icons.find_replace_rounded,
                  l10n.pick(
                    '查找替代曲目 / 重新绑定',
                    'Find alternate / Rebind',
                    zhTw: '尋找替代曲目 / 重新綁定',
                    ja: '代替トラックを検索 / 再紐付け',
                  ),
                ),
                LekisMenuAction(
                  'up',
                  Icons.arrow_upward_rounded,
                  PlaylistStrings.moveUp,
                  enabled: canMoveUp,
                  startsGroup: true,
                ),
                LekisMenuAction(
                  'down',
                  Icons.arrow_downward_rounded,
                  PlaylistStrings.moveDown,
                  enabled: canMoveDown,
                ),
                LekisMenuAction(
                  'top',
                  Icons.vertical_align_top_rounded,
                  PlaylistStrings.moveToTop,
                  enabled: canMoveToTop,
                ),
                LekisMenuAction(
                  'bottom',
                  Icons.vertical_align_bottom_rounded,
                  PlaylistStrings.moveToBottom,
                  enabled: canMoveToBottom,
                ),
                LekisMenuAction(
                  'remove',
                  Icons.playlist_remove_rounded,
                  PlaylistStrings.removeFromPlaylist,
                  startsGroup: true,
                  destructive: true,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _RebindMissingTrackPanel extends StatefulWidget {
  const _RebindMissingTrackPanel({
    required this.playlistId,
    required this.entry,
  });

  final int playlistId;
  final PlaylistEntryDto entry;

  @override
  State<_RebindMissingTrackPanel> createState() =>
      _RebindMissingTrackPanelState();
}

class _RebindMissingTrackPanelState extends State<_RebindMissingTrackPanel> {
  final TextEditingController _query = TextEditingController();
  List<TrackRowDto> _results = const [];
  bool _searching = false;
  bool _rebinding = false;
  String? _error;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _search(String raw) async {
    final text = raw.trim();
    if (text.isEmpty) {
      setState(() {
        _results = const [];
        _error = null;
      });
      return;
    }
    setState(() {
      _searching = true;
      _error = null;
    });
    try {
      final res = await core.search(text: text, limit: 30);
      if (mounted) {
        setState(() {
          _results = res.tracks;
          _searching = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _searching = false;
          _error = describeCoreError(e);
        });
      }
    }
  }

  Future<void> _rebindTo(TrackRowDto candidate) async {
    if (_rebinding) return;
    setState(() {
      _rebinding = true;
      _error = null;
    });
    try {
      final track = await core.getTrack(trackId: candidate.id);
      await core.addToPlaylist(
        playlistId: widget.playlistId,
        trackUid: track.uid,
        afterKey: widget.entry.positionKey,
      );
      await core.removeFromPlaylist(
        playlistId: widget.playlistId,
        positionKey: widget.entry.positionKey,
        expectedTrackUid: widget.entry.trackUid,
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _rebinding = false;
          _error = describeCoreError(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = context.lekisColors;

    return LekisPanel(
      title: l10n.pick(
        '查找替代曲目并重新绑定',
        'Find Alternate Source & Rebind',
        zhTw: '尋找替代曲目並重新綁定',
        ja: '代替トラックの検索と再紐付け',
      ),
      subtitle: l10n.pick(
        '搜索当前曲库中的可用曲目，并在歌单原位置替换这条缺失记录。',
        'Search available tracks in your library to replace this missing entry in place.',
        zhTw: '搜尋目前曲庫中的可用曲目，並在歌單原位置替換此缺失記錄。',
        ja: 'ライブラリから利用可能な曲を検索し、プレイリストの元の位置で置き換えます。',
      ),
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _query,
            autofocus: true,
            enabled: !_rebinding,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search_rounded),
              labelText: l10n.pick(
                '输入歌名或艺人搜索替代曲目',
                'Search by track title or artist',
                zhTw: '輸入歌名或藝人搜尋替代曲目',
                ja: '曲名やアーティスト名で検索',
              ),
            ),
            onSubmitted: _search,
            onChanged: (v) {
              if (v.trim().length >= 2) unawaited(_search(v));
            },
          ),
          if (_error != null) ...[
            const SizedBox(height: LekisSpacing.xs),
            Text(
              _error!,
              style: theme.textTheme.bodySmall?.copyWith(color: colors.danger),
            ),
          ],
          const SizedBox(height: LekisSpacing.sm),
          SizedBox(
            height: 240,
            child: _searching || _rebinding
                ? const Center(child: CircularProgressIndicator())
                : _results.isEmpty
                ? Center(
                    child: Text(
                      l10n.pick(
                        '输入关键词搜索可替换曲目',
                        'Enter keywords to find a replacement track',
                        zhTw: '輸入關鍵字搜尋可替換曲目',
                        ja: 'キーワードを入力して代替曲を検索',
                      ),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  )
                : ListView.separated(
                    itemCount: _results.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final row = _results[index];
                      return ListTile(
                        dense: true,
                        title: Text(
                          row.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          row.artistLine,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: Text(
                          formatDuration(row.durationMs.toInt()),
                          style: theme.textTheme.labelSmall?.copyWith(
                            fontFeatures: LekisText.tabularFigures,
                          ),
                        ),
                        onTap: () => _rebindTo(row),
                      );
                    },
                  ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: _rebinding ? null : () => Navigator.of(context).pop(false),
          child: Text(l10n.pick('取消', 'Cancel', zhTw: '取消', ja: 'キャンセル')),
        ),
      ],
    );
  }
}

/// 歌单行内迷你图标按钮。
class PlaylistMiniIconButton extends StatelessWidget {
  const PlaylistMiniIconButton({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tooltip,
    visualDensity: VisualDensity.compact,
    constraints: const BoxConstraints.tightFor(width: 32, height: 32),
    padding: EdgeInsets.zero,
    onPressed: onPressed,
    icon: Icon(icon, size: 20),
  );
}

/// 空歌单占位视图（智能歌单与普通歌单共用）。
class PlaylistEmptyBody extends StatelessWidget {
  const PlaylistEmptyBody({super.key, required this.isSmart});

  final bool isSmart;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(LekisSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            LekisMascot(
              pose: isSmart
                  ? LekisMascotPose.thinking
                  : LekisMascotPose.sitting,
              size: 112,
            ),
            const SizedBox(height: LekisSpacing.md),
            Text(
              isSmart
                  ? PlaylistStrings.smartEmpty
                  : PlaylistStrings.staticEmpty,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyLarge?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
