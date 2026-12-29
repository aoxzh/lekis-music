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
import 'package:lekis/src/features/library/local_file_actions.dart';
import 'package:lekis/src/features/now_playing/fullscreen_stage_page.dart';
import 'package:lekis/src/features/now_playing/now_playing_style.dart';
import 'package:lekis/src/features/now_playing/playback_tools_sheet.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/player/sleep_timer.dart';
import 'package:lekis/src/features/player/video_target.dart'
    show PluginTrackRef;
import 'package:lekis/src/features/settings/equalizer_page.dart';
import 'package:lekis/src/features/settings/shortcuts_editor_dialog.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:lekis/src/widgets/adaptive_panel.dart';
import 'package:material_ui/material_ui.dart';

part 'command_palette_shortcuts.dart';

bool _paletteOpen = false;

/// 打开快捷命令面板（同一时刻最多一个实例）。
Future<void> showCommandPalette(BuildContext context) async {
  if (_paletteOpen) return;
  final nav = Navigator.maybeOf(context, rootNavigator: true);
  if (nav == null) return;
  _paletteOpen = true;
  try {
    await showDialog<void>(
      context: nav.context,
      barrierColor: nav.context.lekisColors.scrim,
      builder: (_) => const _CommandPaletteDialog(),
    );
  } finally {
    _paletteOpen = false;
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
  final _itemKeys = <int, GlobalKey>{};

  Timer? _debounce;
  int _searchGen = 0;
  bool _searching = false;
  SearchResultsDto? _results;
  int _selectedIndex = 0;

  GlobalKey _keyForIndex(int index) =>
      _itemKeys.putIfAbsent(index, () => GlobalKey());

  void _scrollToSelected(int index, int count, {required bool movingDown}) {
    if (count <= 0) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      final position = _scrollController.position;
      if (index == 0) {
        _scrollController.jumpTo(position.minScrollExtent);
        return;
      }
      if (index >= count - 1) {
        _scrollController.jumpTo(position.maxScrollExtent);
        return;
      }
      final itemCtx = _itemKeys[index]?.currentContext;
      if (itemCtx != null && itemCtx.mounted) {
        unawaited(
          Scrollable.ensureVisible(
            itemCtx,
            alignmentPolicy: movingDown
                ? ScrollPositionAlignmentPolicy.keepVisibleAtEnd
                : ScrollPositionAlignmentPolicy.keepVisibleAtStart,
          ),
        );
        return;
      }
      final target = (position.maxScrollExtent * (index / (count - 1))).clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      );
      _scrollController.jumpTo(target);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final ctx = _itemKeys[index]?.currentContext;
        if (ctx != null && ctx.mounted) {
          unawaited(
            Scrollable.ensureVisible(
              ctx,
              alignmentPolicy: movingDown
                  ? ScrollPositionAlignmentPolicy.keepVisibleAtEnd
                  : ScrollPositionAlignmentPolicy.keepVisibleAtStart,
            ),
          );
        }
      });
    });
  }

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
    if (_scrollController.hasClients) {
      _scrollController.jumpTo(_scrollController.position.minScrollExtent);
    }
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
    final currentTrack = ref.read(currentTrackProvider).value;
    final fileGateway = ref.read(localFileGatewayProvider);
    final actions = ref.read(playerActionsProvider);
    final styleNotifier = ref.read(nowPlayingStyleProvider.notifier);
    final shortcuts = ref.watch(desktopShortcutsProvider);
    final isMac = defaultTargetPlatform == TargetPlatform.macOS;
    String shortcutOf(DesktopShortcutAction action) =>
        shortcuts.bindingFor(action).displayLabel(isMac: isMac);

    final quickActions = <_PaletteEntry>[
      _PaletteEntry(
        kind: _PaletteKind.action,
        icon: playback.isPlaying
            ? Icons.pause_rounded
            : Icons.play_arrow_rounded,
        title: playback.isPlaying
            ? L10n.arb.cmdPalettePausePlayback
            : L10n.arb.cmdPaletteResumePlayback,
        shortcut: shortcutOf(DesktopShortcutAction.playPause),
        keywords: 'play pause 播放 暂停',
        onRun: (_) => actions.playPause(),
      ),
      _PaletteEntry(
        kind: _PaletteKind.action,
        icon: Icons.skip_next_rounded,
        title: L10n.arb.cmdPaletteNextTrack,
        shortcut: shortcutOf(DesktopShortcutAction.nextTrack),
        keywords: 'next skip 下一首 切歌',
        onRun: (_) => actions.next(),
      ),
      _PaletteEntry(
        kind: _PaletteKind.action,
        icon: Icons.skip_previous_rounded,
        title: L10n.arb.cmdPalettePreviousTrack,
        shortcut: shortcutOf(DesktopShortcutAction.previousTrack),
        keywords: 'previous prev 上一首',
        onRun: (_) => actions.previous(),
      ),
      _PaletteEntry(
        kind: _PaletteKind.action,
        icon: playback.volume <= 0.001
            ? Icons.volume_up_rounded
            : Icons.volume_off_rounded,
        title: playback.volume <= 0.001
            ? L10n.arb.cmdPaletteUnmuteAudio
            : L10n.arb.cmdPaletteMuteAudio,
        shortcut: shortcutOf(DesktopShortcutAction.toggleMute),
        keywords: 'mute unmute volume 静音 音量',
        onRun: (_) => actions.toggleMute(),
      ),
      _PaletteEntry(
        kind: _PaletteKind.action,
        icon: Icons.speed_rounded,
        title: L10n.arb.cmdPaletteSpeedPlaybackTools,
        subtitle: L10n.arb.cmdPaletteTempoSkipSilenceAB,
        keywords: 'speed tempo silence ab loop podcast chapter 倍速 跳过静音 复读 章节',
        onRun: (ctx) => showPlaybackToolsSheet(ctx),
      ),
      _PaletteEntry(
        kind: _PaletteKind.action,
        icon: Icons.bedtime_outlined,
        title: L10n.arb.cmdPaletteCustomSleepTimer,
        subtitle: L10n.arb.cmdPaletteCountdownWithSmoothVolumeFade,
        keywords: 'sleep timer countdown bedtime 睡眠 定时 倒计时',
        onRun: (ctx) async {
          final container = ProviderScope.containerOf(ctx, listen: false);
          final mins = await showCustomSleepTimerDialog(ctx);
          if (mins != null) {
            container
                .read(sleepTimerProvider.notifier)
                .setCustom(Duration(minutes: mins));
          }
        },
      ),
      _PaletteEntry(
        kind: _PaletteKind.action,
        icon: Icons.graphic_eq_rounded,
        title: L10n.arb.cmdPaletteOpenEqualizerEq,
        keywords: 'equalizer eq audio 均衡器 音效',
        onRun: (ctx) => Navigator.of(
          ctx,
        ).push(MaterialPageRoute<void>(builder: (_) => const EqualizerPage())),
      ),
      _PaletteEntry(
        kind: _PaletteKind.action,
        icon: Icons.fullscreen_rounded,
        title: L10n.arb.cmdPaletteFullscreenStageMode,
        shortcut: shortcutOf(DesktopShortcutAction.fullscreenStage),
        keywords: 'fullscreen stage lyrics 全屏 舞台 歌词',
        onRun: (ctx) {
          final container = ProviderScope.containerOf(ctx, listen: false);
          if (!container.read(playbackProvider).hasTrack) return;
          final nav = Navigator.maybeOf(ctx, rootNavigator: true);
          if (nav == null) return;
          var alreadyOpen = false;
          nav.popUntil((route) {
            alreadyOpen = route.settings.name == '/fullscreen-stage';
            return true;
          });
          if (!alreadyOpen) {
            nav.push(FullscreenStagePage.route());
          }
        },
      ),
      _PaletteEntry(
        kind: _PaletteKind.action,
        icon: Icons.disc_full_rounded,
        title: L10n.arb.cmdPaletteSwitchStylePortableCdPlayer,
        keywords: 'style cd player disc 便携 cd 机 样式',
        onRun: (_) => styleNotifier.set(NowPlayingStyle.cdPlayer),
      ),
      _PaletteEntry(
        kind: _PaletteKind.action,
        icon: Icons.radio_outlined,
        title: L10n.arb.cmdPaletteSwitchStyleWalkmanDeck,
        keywords: 'style walkman cassette tape 随身听 卡座 磁带 样式',
        onRun: (_) => styleNotifier.set(NowPlayingStyle.walkman),
      ),
      _PaletteEntry(
        kind: _PaletteKind.action,
        icon: Icons.image_outlined,
        title: L10n.arb.cmdPaletteSwitchStyleArtworkCover,
        keywords: 'style cover artwork 封面 标准 样式',
        onRun: (_) => styleNotifier.set(NowPlayingStyle.cover),
      ),
      _PaletteEntry(
        kind: _PaletteKind.action,
        icon: Icons.directions_car_rounded,
        title: L10n.arb.cmdPaletteCarHeadUnitMode,
        keywords: 'car mode auto driving 车载 驾驶',
        onRun: (ctx) => Navigator.of(ctx).push(CarModePage.route()),
      ),
      if (currentTrack != null &&
          currentTrack.id > 0 &&
          PluginTrackRef.fromUid(currentTrack.uid) == null)
        _PaletteEntry(
          kind: _PaletteKind.action,
          icon: Icons.drive_file_move_outlined,
          title: L10n.arb.cmdPaletteLocateCurrentTrackInFolder,
          keywords: 'locate folder library directory 定位 文件夹 目录',
          onRun: (ctx) => locateTrackInLibraryFolderWithContainer(
            ctx,
            ProviderScope.containerOf(ctx, listen: false),
            TrackRowDto(
              id: currentTrack.id,
              title: currentTrack.title,
              artistLine: currentTrack.artists.join(' / '),
              albumTitle: currentTrack.albumTitle,
              durationMs: currentTrack.durationMs,
              artworkId: currentTrack.artworkId,
              qualityBadge: currentTrack.qualityBadge,
              loved: currentTrack.loved,
              isLocal: currentTrack.isLocal,
            ),
          ),
        ),
      if (currentTrack != null &&
          currentTrack.id > 0 &&
          PluginTrackRef.fromUid(currentTrack.uid) == null &&
          currentTrack.isLocal &&
          fileGateway.canReveal)
        _PaletteEntry(
          kind: _PaletteKind.action,
          icon: Icons.folder_open_rounded,
          title: L10n.arb.cmdPaletteShowCurrentTrackInFileManager,
          keywords: 'reveal show explorer finder file manager 文件管理器 资源管理器 访达',
          onRun: (ctx) => revealLocalTrackWithContainer(
            ctx,
            ProviderScope.containerOf(ctx, listen: false),
            currentTrack.id,
          ),
        ),
      _PaletteEntry(
        kind: _PaletteKind.action,
        icon: Icons.keyboard_rounded,
        title: L10n.arb.cmdPaletteKeyboardShortcuts,
        shortcut: shortcutOf(DesktopShortcutAction.showShortcuts),
        keywords: 'keyboard shortcuts hotkeys help 快捷键 帮助',
        onRun: (ctx) => showKeyboardShortcutsDialog(ctx),
      ),
    ];

    final query = _textController.text.trim().toLowerCase();
    final words = query.isEmpty
        ? const <String>[]
        : query.split(RegExp(r'\s+'));
    final matchedActions = words.isEmpty
        ? quickActions
        : quickActions.where((item) {
            final hay = '${item.title} ${item.subtitle ?? ''} ${item.keywords}'
                .toLowerCase();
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
                : L10n.arb.enrichTagAlbum,
            keywords: '',
            onRun: (ctx) =>
                Navigator.of(ctx).push(AlbumDetailPage.route(album.id.toInt())),
          ),
        );
      }
      for (final artist in res.artists.take(4)) {
        entries.add(
          _PaletteEntry(
            kind: _PaletteKind.artist,
            icon: Icons.person_outline_rounded,
            title: artist.name,
            subtitle: L10n.arb.cmdPaletteArtist,
            keywords: '',
            onRun: (ctx) =>
                Navigator.of(ctx)
                    .push(ArtistDetailPage.route(artist.id.toInt())),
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
          shadowColor: context.lekisColors.scrim,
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
                  final nextIndex = (safeIndex + 1) % entries.length;
                  setState(() {
                    _selectedIndex = nextIndex;
                  });
                  _scrollToSelected(
                    nextIndex,
                    entries.length,
                    movingDown: true,
                  );
                }
                return KeyEventResult.handled;
              }
              if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
                if (entries.isNotEmpty) {
                  final nextIndex =
                      (safeIndex - 1 + entries.length) % entries.length;
                  setState(() {
                    _selectedIndex = nextIndex;
                  });
                  _scrollToSelected(
                    nextIndex,
                    entries.length,
                    movingDown: false,
                  );
                }
                return KeyEventResult.handled;
              }
              if (event.logicalKey == LogicalKeyboardKey.enter ||
                  event.logicalKey == LogicalKeyboardKey.numpadEnter) {
                if (!_textController.value.composing.isCollapsed) {
                  return KeyEventResult.ignored;
                }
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
                            hintText:
                                L10n.arb.cmdPaletteSearchTracksAlbumsArtistsOr,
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
                          tooltip: L10n.arb.cmdPaletteClear,
                          icon: const Icon(Icons.close_rounded, size: 18),
                          onPressed: () {
                            _textController.clear();
                            _onQueryChanged('');
                          },
                        ),
                    ],
                  ),
                ),
                Divider(
                  height: 1,
                  color: scheme.outlineVariant.withValues(alpha: 0.6),
                ),
                Flexible(
                  child: entries.isEmpty
                      ? Padding(
                          padding: const EdgeInsets.all(LekisSpacing.xl),
                          child: Text(
                            L10n.arb.cmdPaletteNoMatchingTracksOrCommands,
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
                              key: _keyForIndex(index),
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
                Divider(
                  height: 1,
                  color: scheme.outlineVariant.withValues(alpha: 0.5),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: LekisSpacing.md,
                    vertical: LekisSpacing.xs,
                  ),
                  child: Row(
                    children: [
                      Flexible(
                        child: Text(
                          L10n.arb.cmdPaletteSelectEnterRunEscClose,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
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
