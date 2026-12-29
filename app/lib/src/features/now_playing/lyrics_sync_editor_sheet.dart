// 交互式点拍打轴歌词同步编辑器（实时跟播打点、逐行 ±100ms 微调、实时预览与 LRC 导出/保存）。

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../bridge/core_api.dart' as core;
import '../../bridge/dto.dart';
import '../../l10n/app_l10n.dart';
import '../../theme/theme.dart';
import '../../widgets/adaptive_panel.dart';
import '../../widgets/lekis_glass_controls.dart';
import '../player/player_providers.dart';
import '../sources/common.dart';
import 'now_playing_providers.dart';

/// 单行打轴模型。
class SyncLyricLine {
  SyncLyricLine({required this.text, this.timestampMs});

  final String text;
  int? timestampMs;
}

final RegExp _lrcLineTag = RegExp(
  r'^\[(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?\]\s*',
);

/// 将纯文本或 LRC 拆分为可逐行打轴的 [SyncLyricLine] 列表。
List<SyncLyricLine> parseLinesForSync(String raw) {
  final result = <SyncLyricLine>[];
  for (final rawLine in raw.replaceAll('\r\n', '\n').split('\n')) {
    var line = rawLine.trim();
    if (line.isEmpty) continue;
    // 跳过 LRC 元数据头（如 [ti:...]、[ar:...]、[offset:...]）。
    if (RegExp(r'^\[[a-zA-Z]+:.*\]$').hasMatch(line)) continue;
    int? ts;
    final match = _lrcLineTag.firstMatch(line);
    if (match != null) {
      final mins = int.tryParse(match.group(1)!) ?? 0;
      final secs = int.tryParse(match.group(2)!) ?? 0;
      final fracRaw = match.group(3) ?? '0';
      final fracMs = fracRaw.length == 1
          ? (int.tryParse(fracRaw) ?? 0) * 100
          : fracRaw.length == 2
          ? (int.tryParse(fracRaw) ?? 0) * 10
          : (int.tryParse(fracRaw.substring(0, 3)) ?? 0);
      ts = mins * 60000 + secs * 1000 + fracMs;
      line = line.substring(match.end).trim();
    }
    if (line.isEmpty) continue;
    result.add(SyncLyricLine(text: line, timestampMs: ts));
  }
  return result;
}

/// 格式化单行时间戳为标准 LRC `[mm:ss.xx]`。
String formatLrcTimestamp(int ms) {
  final clamped = ms.clamp(0, 5999999);
  final mins = clamped ~/ 60000;
  final secs = (clamped % 60000) ~/ 1000;
  final cs = (clamped % 1000) ~/ 10;
  return '[${mins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}.${cs.toString().padLeft(2, '0')}]';
}

/// 将打轴行列表导出为标准 LRC 字符串。
String exportSyncedLrc(List<SyncLyricLine> lines) {
  final buf = StringBuffer();
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    if (i > 0) buf.writeln();
    if (line.timestampMs != null) {
      buf.write(formatLrcTimestamp(line.timestampMs!));
    }
    buf.write(line.text);
  }
  return buf.toString();
}

/// 打开点拍打轴歌词同步编辑器。
/// 返回导出或保存后的 LRC 文本（用户取消则返回 `null`）。
Future<String?> showLyricsSyncEditor(
  BuildContext context,
  WidgetRef ref, {
  required int trackId,
  required String initialText,
}) {
  return showLekisPanel<String>(
    context,
    dismissible: false,
    builder: (_) =>
        _LyricsSyncEditorSheet(trackId: trackId, initialText: initialText),
  );
}

class _LyricsSyncEditorSheet extends ConsumerStatefulWidget {
  const _LyricsSyncEditorSheet({
    required this.trackId,
    required this.initialText,
  });

  final int trackId;
  final String initialText;

  @override
  ConsumerState<_LyricsSyncEditorSheet> createState() =>
      _LyricsSyncEditorSheetState();
}

class _LyricsSyncEditorSheetState
    extends ConsumerState<_LyricsSyncEditorSheet> {
  late final List<SyncLyricLine> _lines = parseLinesForSync(widget.initialText);
  final FocusNode _focusNode = FocusNode(debugLabel: 'lyrics-sync-editor');
  int _selectedIndex = 0;
  bool _previewMode = false;
  bool _saving = false;
  String? _notice;

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  void _stampCurrentLine() {
    if (_lines.isEmpty) return;
    final posMs = ref.read(positionProvider);
    setState(() {
      _lines[_selectedIndex].timestampMs = posMs;
      if (_selectedIndex + 1 < _lines.length) {
        _selectedIndex++;
      }
      _notice = null;
    });
  }

  void _nudgeLine(int index, int deltaMs) {
    if (index < 0 || index >= _lines.length) return;
    final current = _lines[index].timestampMs;
    if (current == null) return;
    setState(() {
      _lines[index].timestampMs = (current + deltaMs).clamp(0, 5999999);
      _notice = null;
    });
  }

  void _clearTimestamp(int index) {
    if (index < 0 || index >= _lines.length) return;
    setState(() => _lines[index].timestampMs = null);
  }

  Future<void> _copyLrc() async {
    final lrc = exportSyncedLrc(_lines);
    await Clipboard.setData(ClipboardData(text: lrc));
    if (!mounted) return;
    setState(() {
      _notice = context.l10n.pick(
        '已复制 LRC 歌词到剪贴板',
        'Copied LRC lyrics to clipboard',
        zhTw: '已複製 LRC 歌詞到剪貼簿',
        ja: 'LRC 歌詞をクリップボードにコピーしました',
      );
    });
  }

  Future<void> _saveToTrack() async {
    if (_saving) return;
    final container = ProviderScope.containerOf(context, listen: false);
    final trackId = widget.trackId;
    final lrc = exportSyncedLrc(_lines);
    setState(() {
      _saving = true;
      _notice = null;
    });
    try {
      await core.setLyrics(
        trackId: trackId,
        lyrics: LyricsDto(
          format: LyricsFormatDto.lrc,
          content: lrc,
          source: 'manual',
          offsetMs: 0,
          confidence: 1,
        ),
      );
      container.invalidate(lyricsProvider(trackId));
      if (mounted) Navigator.of(context).pop(lrc);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _notice = describeCoreError(e);
        });
      }
    }
  }

  KeyEventResult _handleKey(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (!_previewMode && key == LogicalKeyboardKey.space) {
      _stampCurrentLine();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp && _selectedIndex > 0) {
      setState(() => _selectedIndex--);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown &&
        _selectedIndex + 1 < _lines.length) {
      setState(() => _selectedIndex++);
      return KeyEventResult.handled;
    }
    if (!_previewMode && key == LogicalKeyboardKey.arrowLeft) {
      _nudgeLine(_selectedIndex, -100);
      return KeyEventResult.handled;
    }
    if (!_previewMode && key == LogicalKeyboardKey.arrowRight) {
      _nudgeLine(_selectedIndex, 100);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    final stampedCount = _lines.where((l) => l.timestampMs != null).length;

    return Focus(
      focusNode: _focusNode,
      autofocus: true,
      onKeyEvent: _handleKey,
      child: LekisPanel(
        title: l10n.pick(
          '歌词打轴同步编辑器',
          'Tap-to-Time Lyrics Sync',
          zhTw: '歌詞打軸同步編輯器',
          ja: '歌詞タイムスタンプ同期エディター',
        ),
        subtitle: l10n.pick(
          '播放时按空格或点击「打点」记录当前行时间（已同步 $stampedCount / ${_lines.length} 行）',
          'Press Space or tap Stamp while playing ($stampedCount / ${_lines.length} lines synced)',
          zhTw: '播放時按空白鍵或點擊「打點」記錄目前行時間（已同步 $stampedCount / ${_lines.length} 行）',
          ja: '再生中に Space または「スタンプ」で行の時間を記録（同期済み $stampedCount / ${_lines.length} 行）',
        ),
        body: _lines.isEmpty
            ? Padding(
                padding: const EdgeInsets.symmetric(vertical: LekisSpacing.xl),
                child: Text(
                  l10n.pick(
                    '请先在歌词编辑器中输入或粘贴歌词文本，再进入打轴同步。',
                    'Enter or paste lyrics text in the editor first before syncing timestamps.',
                    zhTw: '請先在歌詞編輯器中輸入或貼上歌詞文字，再進入打軸同步。',
                    ja: 'タイムスタンプ同期を始める前に、エディターに歌詞テキストを入力してください。',
                  ),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _SyncTransportBar(
                    previewMode: _previewMode,
                    onTogglePreview: () =>
                        setState(() => _previewMode = !_previewMode),
                  ),
                  const SizedBox(height: LekisSpacing.sm),
                  if (!_previewMode)
                    FilledButton.icon(
                      key: const ValueKey('lyrics-sync.stamp-button'),
                      onPressed: _stampCurrentLine,
                      icon: const Icon(Icons.touch_app_rounded),
                      label: Text(
                        l10n.pick(
                          '为第 ${_selectedIndex + 1} 行打点并跳到下一行 (Space)',
                          'Stamp Line ${_selectedIndex + 1} & Next (Space)',
                          zhTw: '為第 ${_selectedIndex + 1} 行打點並跳到下一行 (Space)',
                          ja: '${_selectedIndex + 1} 行目を記録して次へ (Space)',
                        ),
                      ),
                    ),
                  if (_notice != null) ...[
                    const SizedBox(height: LekisSpacing.xs),
                    Text(
                      _notice!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.accent,
                      ),
                    ),
                  ],
                  const SizedBox(height: LekisSpacing.sm),
                  SizedBox(
                    height: 300,
                    child: _previewMode
                        ? _LiveSyncPreviewList(lines: _lines)
                        : ListView.separated(
                            itemCount: _lines.length,
                            separatorBuilder: (_, _) =>
                                const Divider(height: 1),
                            itemBuilder: (context, index) {
                              final line = _lines[index];
                              final selected = index == _selectedIndex;
                              final ts = line.timestampMs;
                              return Material(
                                color: selected
                                    ? colors.accentSoft.withValues(alpha: 0.45)
                                    : Colors.transparent,
                                child: InkWell(
                                  onTap: () {
                                    setState(() => _selectedIndex = index);
                                    if (ts != null) {
                                      ref.read(playerActionsProvider).seek(ts);
                                    }
                                  },
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: LekisSpacing.sm,
                                      vertical: LekisSpacing.xs,
                                    ),
                                    child: Row(
                                      children: [
                                        SizedBox(
                                          width: 82,
                                          child: Text(
                                            ts != null
                                                ? formatLrcTimestamp(ts)
                                                : '[--:--.--]',
                                            style: theme.textTheme.labelSmall
                                                ?.copyWith(
                                                  color: ts != null
                                                      ? colors.accent
                                                      : colors.onSurfaceVariant,
                                                  fontFeatures:
                                                      LekisText.tabularFigures,
                                                ),
                                          ),
                                        ),
                                        Expanded(
                                          child: Text(
                                            line.text,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: theme.textTheme.bodyMedium
                                                ?.copyWith(
                                                  fontWeight: selected
                                                      ? FontWeight.w600
                                                      : null,
                                                ),
                                          ),
                                        ),
                                        if (ts != null) ...[
                                          IconButton(
                                            tooltip: '-100 ms',
                                            visualDensity:
                                                VisualDensity.compact,
                                            onPressed: () =>
                                                _nudgeLine(index, -100),
                                            icon: const Icon(
                                              Icons.remove_rounded,
                                              size: 16,
                                            ),
                                          ),
                                          IconButton(
                                            tooltip: '+100 ms',
                                            visualDensity:
                                                VisualDensity.compact,
                                            onPressed: () =>
                                                _nudgeLine(index, 100),
                                            icon: const Icon(
                                              Icons.add_rounded,
                                              size: 16,
                                            ),
                                          ),
                                          IconButton(
                                            tooltip: l10n.pick(
                                              '清除时间',
                                              'Clear timestamp',
                                              zhTw: '清除時間',
                                              ja: '時間をクリア',
                                            ),
                                            visualDensity:
                                                VisualDensity.compact,
                                            onPressed: () =>
                                                _clearTimestamp(index),
                                            icon: const Icon(
                                              Icons.close_rounded,
                                              size: 16,
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
        actions: [
          TextButton(
            onPressed: _saving ? null : () => Navigator.of(context).pop(),
            child: Text(l10n.pick('取消', 'Cancel', zhTw: '取消', ja: 'キャンセル')),
          ),
          if (_lines.isNotEmpty) ...[
            TextButton.icon(
              icon: const Icon(Icons.copy_rounded, size: 16),
              onPressed: _saving ? null : _copyLrc,
              label: Text(
                l10n.pick('复制 LRC', 'Copy LRC', zhTw: '複製 LRC', ja: 'LRC をコピー'),
              ),
            ),
            OutlinedButton(
              onPressed: _saving
                  ? null
                  : () => Navigator.of(context).pop(exportSyncedLrc(_lines)),
              child: Text(
                l10n.pick('应用到草稿', 'Apply Draft', zhTw: '套用到草稿', ja: '下書きに適用'),
              ),
            ),
            FilledButton(
              onPressed: _saving ? null : _saveToTrack,
              child: Text(
                l10n.pick('保存歌词', 'Save LRC', zhTw: '儲存歌詞', ja: 'LRC を保存'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SyncTransportBar extends ConsumerWidget {
  const _SyncTransportBar({
    required this.previewMode,
    required this.onTogglePreview,
  });

  final bool previewMode;
  final VoidCallback onTogglePreview;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final isPlaying = ref.watch(playbackProvider.select((s) => s.isPlaying));
    final actions = ref.read(playerActionsProvider);

    return Row(
      children: [
        IconButton.filledTonal(
          tooltip: l10n.pick('后退 3 秒', 'Back 3s', zhTw: '倒轉 3 秒', ja: '3 秒戻る'),
          onPressed: () => actions.seekRelative(const Duration(seconds: -3)),
          icon: const Icon(Icons.replay_5_rounded, size: 20),
        ),
        const SizedBox(width: LekisSpacing.xs),
        IconButton.filled(
          tooltip: isPlaying
              ? l10n.pick('暂停', 'Pause', zhTw: '暫停', ja: '一時停止')
              : l10n.pick('播放', 'Play', zhTw: '播放', ja: '再生'),
          onPressed: actions.playPause,
          icon: Icon(
            isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
          ),
        ),
        const SizedBox(width: LekisSpacing.xs),
        IconButton.filledTonal(
          tooltip: l10n.pick(
            '前进 3 秒',
            'Forward 3s',
            zhTw: '快轉 3 秒',
            ja: '3 秒進む',
          ),
          onPressed: () => actions.seekRelative(const Duration(seconds: 3)),
          icon: const Icon(Icons.forward_5_rounded, size: 20),
        ),
        const SizedBox(width: LekisSpacing.sm),
        const _LiveClockBadge(),
        const Spacer(),
        LekisChoiceChip(
          selected: previewMode,
          onSelected: (_) => onTogglePreview(),
          icon: previewMode
              ? Icons.visibility_rounded
              : Icons.visibility_outlined,
          label: l10n.pick(
            '实时预览',
            'Live Preview',
            zhTw: '即時預覽',
            ja: 'ライブプレビュー',
          ),
        ),
      ],
    );
  }
}

class _LiveClockBadge extends ConsumerWidget {
  const _LiveClockBadge();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final posMs = ref.watch(throttledPositionProvider);
    final theme = Theme.of(context);
    return Text(
      formatLrcTimestamp(posMs),
      style: theme.textTheme.labelLarge?.copyWith(
        fontFeatures: LekisText.tabularFigures,
        color: context.lekisColors.accent,
        fontWeight: FontWeight.w600,
      ),
    );
  }
}

class _LiveSyncPreviewList extends ConsumerWidget {
  const _LiveSyncPreviewList({required this.lines});

  final List<SyncLyricLine> lines;

  int _activeIndex(int posMs) {
    var active = -1;
    for (var i = 0; i < lines.length; i++) {
      final ts = lines[i].timestampMs;
      if (ts != null && ts <= posMs) active = i;
    }
    return active;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activeIdx = ref.watch(throttledPositionProvider.select(_activeIndex));
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    final actions = ref.read(playerActionsProvider);

    return ListView.builder(
      itemCount: lines.length,
      itemBuilder: (context, index) {
        final line = lines[index];
        final active = index == activeIdx;
        return ListTile(
          dense: true,
          selected: active,
          selectedTileColor: colors.accentSoft,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(LekisRadius.sm),
          ),
          title: Text(
            line.text,
            textAlign: TextAlign.center,
            style: active
                ? theme.textTheme.titleMedium?.copyWith(
                    color: colors.accent,
                    fontWeight: FontWeight.w700,
                  )
                : theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
          ),
          onTap: line.timestampMs != null
              ? () => actions.seek(line.timestampMs!)
              : null,
        );
      },
    );
  }
}
