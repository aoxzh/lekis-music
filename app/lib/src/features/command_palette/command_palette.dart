// 桌面快捷命令面板（Ctrl+K / ⌘+K）与键盘快捷键速查表（Ctrl+/ / ?）。
//
// 支持在一个悬浮面板内快速检索曲库（歌曲 / 专辑 / 艺人）并执行常用播放、样式切换与工具指令，
// 全程支持方向键 + Enter + Esc 键盘操控。

import 'dart:async';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/bridge/core_api.dart' as core;
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/car_mode/car_mode_page.dart';
import 'package:lekis/src/features/library/album_detail_page.dart';
import 'package:lekis/src/features/library/artist_detail_page.dart';
import 'package:lekis/src/features/now_playing/fullscreen_stage_page.dart';
import 'package:lekis/src/features/now_playing/now_playing_style.dart';
import 'package:lekis/src/features/now_playing/playback_tools_sheet.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/player/sleep_timer.dart';
import 'package:lekis/src/features/settings/equalizer_page.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:lekis/src/widgets/adaptive_panel.dart';
import 'package:material_ui/material_ui.dart';

bool _paletteOpen = false;
bool _shortcutsOpen = false;

/// 打开快捷命令面板（同一时刻最多一个实例）。
Future<void> showCommandPalette(BuildContext context) async {
  if (_paletteOpen) return;
  final nav = Navigator.maybeOf(context, rootNavigator: true);
  if (nav == null) return;
  _paletteOpen = true;
  try {
    await showDialog<void>(
      context: nav.context,
      barrierColor: Colors.black.withValues(alpha: 0.48),
      builder: (_) => const _CommandPaletteDialog(),
    );
  } finally {
    _paletteOpen = false;
  }
}

/// 打开键盘快捷键速查表。
Future<void> showKeyboardShortcutsDialog(BuildContext context) async {
  if (_shortcutsOpen) return;
  final nav = Navigator.maybeOf(context, rootNavigator: true);
  if (nav == null) return;
  _shortcutsOpen = true;
  try {
    final isMac = defaultTargetPlatform == TargetPlatform.macOS;
    final mod = isMac ? '⌘' : 'Ctrl';
    final groups = <(String, List<(String, String)>)>[
      (
        L10n.tr('播放控制', 'Playback'),
        [
          (L10n.tr('Space', 'Space'), L10n.tr('播放 / 暂停', 'Play / Pause')),
          ('$mod + →', L10n.tr('下一首', 'Next track')),
          ('$mod + ←', L10n.tr('上一首', 'Previous track')),
          ('Shift + →', L10n.tr('快进 10 秒', 'Seek forward 10s')),
          ('Shift + ←', L10n.tr('快退 10 秒', 'Seek backward 10s')),
          ('$mod + ↑ / ↓', L10n.tr('增大 / 减小音量', 'Volume up / down')),
          ('M', L10n.tr('静音 / 取消静音', 'Mute / Unmute')),
        ],
      ),
      (
        L10n.tr('导航与模式', 'Navigation & Modes'),
        [
          ('$mod + K', L10n.tr('打开快捷命令面板', 'Open Quick Command Palette')),
          ('F11', L10n.tr('进入 / 退出全屏舞台模式', 'Toggle Fullscreen Stage')),
          ('$mod + F', L10n.tr('搜索页 / 设置页聚焦搜索框', 'Focus search field')),
          ('$mod + /  /  ?', L10n.tr('查看快捷键速查表', 'Show keyboard shortcuts')),
          ('Esc', L10n.tr('关闭当前弹层或退出全屏', 'Close overlay or exit fullscreen')),
        ],
      ),
    ];

    await showLekisPanel<void>(
      nav.context,
      builder: (dialog) {
        final theme = Theme.of(dialog);
        final scheme = theme.colorScheme;
        return LekisPanel(
          title: L10n.tr('键盘快捷键', 'Keyboard Shortcuts'),
          body: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var g = 0; g < groups.length; g++) ...[
                if (g > 0) const SizedBox(height: LekisSpacing.md),
                Text(
                  groups[g].$1,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: scheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: LekisSpacing.xs),
                for (final row in groups[g].$2)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(row.$2, style: theme.textTheme.bodyMedium),
                        ),
                        const SizedBox(width: LekisSpacing.md),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: LekisSpacing.sm,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: scheme.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(LekisRadius.xs),
                            border: Border.all(
                              color: scheme.outlineVariant,
                              width: 0.8,
                            ),
                          ),
                          child: Text(
                            row.$1,
                            style: theme.textTheme.labelSmall?.copyWith(
                              fontWeight: FontWeight.w600,
                              fontFeatures: LekisText.tabularFigures,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ],
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(dialog).pop(),
              child: Text(L10n.tr('知道了', 'Got it')),
            ),
          ],
        );
      },
    );
  } finally {
    _shortcutsOpen = false;
  }
}

enum _PaletteKind { action, track, album, artist }

class _PaletteEntry {
  const _PaletteEntry({
    required this.kind,
    required this.icon,
    required this.title,
    required this.keywords,
    required this.onRun,
    this.subtitle,
    this.shortcut,
  });

  final _PaletteKind kind;
  final IconData icon;
  final String title;
  final String? subtitle;
  final String? shortcut;
  final String keywords;
  final FutureOr<void> Function(BuildContext rootContext) onRun;
}

class _CommandPaletteDialog extends ConsumerStatefulWidget {
  const _CommandPaletteDialog();

  @override
  ConsumerState<_CommandPaletteDialog> createState() =>
      _CommandPaletteDialogState();
}

class _CommandPaletteDialogState extends ConsumerState<_CommandPaletteDialog> {
  final _textController = TextEditingController();
  final _focusNode = FocusNode(debugLabel: 'command-palette.input');
  final _scrollController = ScrollController();

  Timer? _debounce;
  int _searchGen = 0;
  bool _searching = false;
  SearchResultsDto? _results;
  int _selectedIndex = 0;

  @override
  void dispose() {
    _debounce?.cancel();
    _textController.dispose();
    _focusNode.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _onQueryChanged(String raw) {
    setState(() => _selectedIndex = 0);
    _debounce?.cancel();
    final q = raw.trim();
    if (q.isEmpty) {
      _searchGen++;
      setState(() {
        _searching = false;
        _results = null;
      });
      return;
    }
    final gen = ++_searchGen;
    setState(() => _searching = true);
    _debounce = Timer(const Duration(milliseconds: 180), () async {
      try {
        final res = await core.search(text: q, limit: 8);
        if (!mounted || gen != _searchGen) return;
        setState(() {
          _results = res;
          _searching = false;
          _selectedIndex = 0;
        });
      } catch (_) {
        if (!mounted || gen != _searchGen) return;
        setState(() {
          _results = null;
          _searching = false;
        });
      }
    });
  }

  List<_PaletteEntry> _buildEntries() {
    final playback = ref.read(playbackProvider);
    final actions = ref.read(playerActionsProvider);
    final styleNotifier = ref.read(nowPlayingStyleProvider.notifier);
    final isMac = defaultTargetPlatform == TargetPlatform.macOS;
    final mod = isMac ? '⌘' : 'Ctrl';

    final quickActions = <_PaletteEntry>[
      _PaletteEntry(
        kind: _PaletteKind.action,
        icon: playback.isPlaying
            ? Icons.pause_rounded
            : Icons.play_arrow_rounded,
        title: playback.isPlaying
            ? L10n.tr('暂停播放', 'Pause playback')
            : L10n.tr('继续播放', 'Resume playback'),
        shortcut: 'Space',
        keywords: 'play pause 播放 暂停',
        onRun: (_) => actions.playPause(),
      ),
      _PaletteEntry(
        kind: _PaletteKind.action,
        icon: Icons.skip_next_rounded,
        title: L10n.tr('下一首', 'Next track'),
        shortcut: '$mod+→',
        keywords: 'next skip 下一首 切歌',
        onRun: (_) => actions.next(),
      ),
      _PaletteEntry(
        kind: _PaletteKind.action,
        icon: Icons.skip_previous_rounded,
        title: L10n.tr('上一首', 'Previous track'),
        shortcut: '$mod+←',
        keywords: 'previous prev 上一首',
        onRun: (_) => actions.previous(),
      ),
      _PaletteEntry(
        kind: _PaletteKind.action,
        icon: playback.volume <= 0.001
            ? Icons.volume_up_rounded
            : Icons.volume_off_rounded,
        title: playback.volume <= 0.001
            ? L10n.tr('取消静音', 'Unmute audio')
            : L10n.tr('静音', 'Mute audio'),
        shortcut: 'M',
        keywords: 'mute unmute volume 静音 音量',
        onRun: (_) => actions.toggleMute(),
      ),
      _PaletteEntry(
        kind: _PaletteKind.action,
        icon: Icons.speed_rounded,
        title: L10n.tr('倍速与播放工具', 'Speed & Playback Tools'),
        subtitle: L10n.tr('倍速不变调、跳过静音、A-B 复读与播客章节', 'Tempo, skip silence, A-B loop & chapters'),
        keywords: 'speed tempo silence ab loop podcast chapter 倍速 跳过静音 复读 章节',
        onRun: (ctx) => showPlaybackToolsSheet(ctx),
      ),
      _PaletteEntry(
        kind: _PaletteKind.action,
        icon: Icons.bedtime_outlined,
        title: L10n.tr('自定义睡眠定时…', 'Custom Sleep Timer…'),
        subtitle: L10n.tr('设置 1–480 分钟倒计时，结束前自动淡出', 'Countdown with smooth volume fade-out'),
        keywords: 'sleep timer countdown bedtime 睡眠 定时 倒计时',
        onRun: (ctx) async {
          final mins = await showCustomSleepTimerDialog(ctx);
          if (mins != null) {
            ref
                .read(sleepTimerProvider.notifier)
                .setCustom(Duration(minutes: mins));
          }
        },
      ),
      _PaletteEntry(
        kind: _PaletteKind.action,
        icon: Icons.graphic_eq_rounded,
        title: L10n.tr('打开均衡器（EQ）', 'Open Equalizer (EQ)'),
        keywords: 'equalizer eq audio 均衡器 音效',
        onRun: (ctx) => Navigator.of(ctx).push(
          MaterialPageRoute<void>(builder: (_) => const EqualizerPage()),
        ),
      ),
      _PaletteEntry(
        kind: _PaletteKind.action,
        icon: Icons.fullscreen_rounded,
        title: L10n.tr('全屏舞台模式', 'Fullscreen Stage Mode'),
        shortcut: 'F11',
        keywords: 'fullscreen stage lyrics 全屏 舞台 歌词',
        onRun: (ctx) => Navigator.of(ctx).push(FullscreenStagePage.route()),
      ),
      _PaletteEntry(
        kind: _PaletteKind.action,
        icon: Icons.album_rounded,
        title: L10n.tr('切换播放样式：黑胶唱片', 'Switch style: Vinyl Turntable'),
        keywords: 'style vinyl turntable 黑胶 唱片 样式',
        onRun: (_) => styleNotifier.set(NowPlayingStyle.vinyl),
      ),
      _PaletteEntry(
        kind: _PaletteKind.action,
        icon: Icons.disc_full_rounded,
        title: L10n.tr('切换播放样式：便携 CD 机', 'Switch style: Portable CD Player'),
        keywords: 'style cd player disc 便携 cd 机 样式',
        onRun: (_) => styleNotifier.set(NowPlayingStyle.cdPlayer),
      ),
      _PaletteEntry(
        kind: _PaletteKind.action,
        icon: Icons.radio_outlined,
        title: L10n.tr('切换播放样式：随身听卡座', 'Switch style: Walkman Deck'),
        keywords: 'style walkman cassette tape 随身听 卡座 磁带 样式',
        onRun: (_) => styleNotifier.set(NowPlayingStyle.walkman),
      ),
      _PaletteEntry(
        kind: _PaletteKind.action,
        icon: Icons.image_outlined,
        title: L10n.tr('切换播放样式：标准封面', 'Switch style: Artwork Cover'),
        keywords: 'style cover artwork 封面 标准 样式',
        onRun: (_) => styleNotifier.set(NowPlayingStyle.cover),
      ),
      _PaletteEntry(
        kind: _PaletteKind.action,
        icon: Icons.directions_car_rounded,
        title: L10n.tr('车载大屏模式', 'Car Head-Unit Mode'),
        keywords: 'car mode auto driving 车载 驾驶',
        onRun: (ctx) => Navigator.of(ctx).push(CarModePage.route()),
      ),
      _PaletteEntry(
        kind: _PaletteKind.action,
        icon: Icons.keyboard_rounded,
        title: L10n.tr('查看键盘快捷键', 'Keyboard Shortcuts'),
        shortcut: '$mod+/',
        keywords: 'keyboard shortcuts hotkeys help 快捷键 帮助',
        onRun: (ctx) => showKeyboardShortcutsDialog(ctx),
      ),
    ];

    final query = _textController.text.trim().toLowerCase();
    final words = query.isEmpty ? const <String>[] : query.split(RegExp(r'\s+'));
    final matchedActions = words.isEmpty
        ? quickActions
        : quickActions.where((item) {
            final hay =
                '${item.title} ${item.subtitle ?? ''} ${item.keywords}'.toLowerCase();
            return words.every(hay.contains);
          }).toList();

    final entries = <_PaletteEntry>[];
    final res = _results;
    if (res != null && words.isNotEmpty) {
      for (final track in res.tracks.take(6)) {
        final artist = track.artistLine;
        entries.add(
          _PaletteEntry(
            kind: _PaletteKind.track,
            icon: Icons.music_note_rounded,
            title: track.title,
            subtitle: artist.isNotEmpty
                ? '$artist${track.albumTitle != null ? ' · ${track.albumTitle}' : ''}'
                : track.albumTitle,
            keywords: '',
            onRun: (_) => actions.playTracks([track.id.toInt()]),
          ),
        );
      }
      for (final album in res.albums.take(4)) {
        entries.add(
          _PaletteEntry(
            kind: _PaletteKind.album,
            icon: Icons.album_outlined,
            title: album.title,
            subtitle: album.artistLine.isNotEmpty
                ? album.artistLine
                : L10n.tr('专辑', 'Album'),
            keywords: '',
            onRun: (ctx) => Navigator.of(
              ctx,
            ).push(AlbumDetailPage.route(album.id.toInt())),
          ),
        );
      }
      for (final artist in res.artists.take(4)) {
        entries.add(
          _PaletteEntry(
            kind: _PaletteKind.artist,
            icon: Icons.person_outline_rounded,
            title: artist.name,
            subtitle: L10n.tr('艺人', 'Artist'),
            keywords: '',
            onRun: (ctx) => Navigator.of(
              ctx,
            ).push(ArtistDetailPage.route(artist.id.toInt())),
          ),
        );
      }
    }
    entries.addAll(matchedActions);
    return entries;
  }

  void _execute(_PaletteEntry entry) {
    final nav = Navigator.of(context, rootNavigator: true);
    Navigator.of(context).pop();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (nav.mounted) {
        entry.onRun(nav.context);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final entries = _buildEntries();
    final safeIndex = entries.isEmpty
        ? 0
        : _selectedIndex.clamp(0, entries.length - 1);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Align(
      alignment: const Alignment(0, -0.35),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 600, maxHeight: 500),
        child: Material(
          color: scheme.surfaceContainerHigh,
          elevation: 18,
          shadowColor: Colors.black.withValues(alpha: 0.45),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(LekisRadius.lg),
            side: BorderSide(
              color: scheme.outlineVariant.withValues(alpha: 0.65),
              width: 1,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: Focus(
            onKeyEvent: (_, event) {
              if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
                return KeyEventResult.ignored;
              }
              if (event.logicalKey == LogicalKeyboardKey.escape) {
                Navigator.of(context).pop();
                return KeyEventResult.handled;
              }
              if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
                if (entries.isNotEmpty) {
                  setState(() {
                    _selectedIndex = (safeIndex + 1) % entries.length;
                  });
                }
                return KeyEventResult.handled;
              }
              if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
                if (entries.isNotEmpty) {
                  setState(() {
                    _selectedIndex =
                        (safeIndex - 1 + entries.length) % entries.length;
                  });
                }
                return KeyEventResult.handled;
              }
              if (event.logicalKey == LogicalKeyboardKey.enter) {
                if (entries.isNotEmpty) {
                  _execute(entries[safeIndex]);
                }
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    LekisSpacing.md,
                    LekisSpacing.sm,
                    LekisSpacing.sm,
                    LekisSpacing.sm,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.search_rounded,
                        color: scheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: LekisSpacing.sm),
                      Expanded(
                        child: TextField(
                          key: const ValueKey('command-palette.input'),
                          controller: _textController,
                          focusNode: _focusNode,
                          autofocus: true,
                          onChanged: _onQueryChanged,
                          decoration: InputDecoration(
                            border: InputBorder.none,
                            isDense: true,
                            hintText: L10n.tr(
                              '搜索歌曲、专辑、艺人或输入命令…',
                              'Search tracks, albums, artists, or type a command…',
                            ),
                          ),
                        ),
                      ),
                      if (_searching)
                        const Padding(
                          padding: EdgeInsets.only(right: LekisSpacing.xs),
                          child: SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        ),
                      if (_textController.text.isNotEmpty)
                        IconButton(
                          tooltip: L10n.tr('清空', 'Clear'),
                          icon: const Icon(Icons.close_rounded, size: 18),
                          onPressed: () {
                            _textController.clear();
                            _onQueryChanged('');
                          },
                        ),
                    ],
                  ),
                ),
                Divider(height: 1, color: scheme.outlineVariant.withValues(alpha: 0.6)),
                Flexible(
                  child: entries.isEmpty
                      ? Padding(
                          padding: const EdgeInsets.all(LekisSpacing.xl),
                          child: Text(
                            L10n.tr('没有匹配的曲目或命令', 'No matching tracks or commands'),
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        )
                      : ListView.builder(
                          controller: _scrollController,
                          shrinkWrap: true,
                          padding: const EdgeInsets.symmetric(
                            vertical: LekisSpacing.xs,
                          ),
                          itemCount: entries.length,
                          itemBuilder: (context, index) {
                            final item = entries[index];
                            final selected = index == safeIndex;
                            return InkWell(
                              onTap: () => _execute(item),
                              onHover: (hovered) {
                                if (hovered && _selectedIndex != index) {
                                  setState(() => _selectedIndex = index);
                                }
                              },
                              child: Container(
                                color: selected
                                    ? scheme.primary.withValues(alpha: 0.14)
                                    : null,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: LekisSpacing.md,
                                  vertical: LekisSpacing.sm,
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      item.icon,
                                      size: 20,
                                      color: selected
                                          ? scheme.primary
                                          : scheme.onSurfaceVariant,
                                    ),
                                    const SizedBox(width: LekisSpacing.md),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(
                                            item.title,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: theme.textTheme.bodyMedium
                                                ?.copyWith(
                                                  fontWeight: selected
                                                      ? FontWeight.w600
                                                      : FontWeight.w500,
                                                ),
                                          ),
                                          if (item.subtitle != null &&
                                              item.subtitle!.isNotEmpty)
                                            Text(
                                              item.subtitle!,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: theme.textTheme.bodySmall
                                                  ?.copyWith(
                                                    color:
                                                        scheme.onSurfaceVariant,
                                                  ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    if (item.shortcut != null)
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: LekisSpacing.xs + 2,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: scheme.surfaceContainerHighest,
                                          borderRadius: BorderRadius.circular(
                                            LekisRadius.xs,
                                          ),
                                          border: Border.all(
                                            color: scheme.outlineVariant,
                                            width: 0.8,
                                          ),
                                        ),
                                        child: Text(
                                          item.shortcut!,
                                          style: theme.textTheme.labelSmall
                                              ?.copyWith(
                                                fontFeatures:
                                                    LekisText.tabularFigures,
                                              ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                ),
                Divider(height: 1, color: scheme.outlineVariant.withValues(alpha: 0.5)),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: LekisSpacing.md,
                    vertical: LekisSpacing.xs,
                  ),
                  child: Row(
                    children: [
                      Text(
                        L10n.tr(
                          '↑↓ 选择 · Enter 执行 · Esc 关闭',
                          '↑↓ Select · Enter Run · Esc Close',
                        ),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
