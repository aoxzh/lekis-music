// 车载大屏模式（PTF-03）：专为小米澎湃车机、比亚迪 DiLink、理想/蔚来/小鹏及
// Android Automotive OS 横屏车机打造的高对比度防眩光大触控界面。
//
// 特点：
// - 全暗色防眩光背景 + 超大 68–76 dp 触控热区，单手盲操零误触；
// - 左侧大封面 + 歌名/艺人 + 进度条 + 方向盘级大尺寸播控键；
// - 右侧大号列表快速切换：最近播放 / 我喜欢的 / 歌单 / 当前队列；
// - 支持方向盘媒体键（MediaPlayPause / MediaTrackNext / MediaTrackPrevious）与空格/方向键。

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:lekis/src/bridge/core_api.dart' as core;
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/library/library_providers.dart'
    show PagedList;
import 'package:lekis/src/features/library/widgets/artwork.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/player/widgets/current_track.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:lekis/src/widgets/lekis_slider.dart';

enum _CarBrowseTab { recent, loved, playlists, queue }

class CarModePage extends ConsumerStatefulWidget {
  const CarModePage({super.key});

  static Route<void> route() => MaterialPageRoute<void>(
    settings: const RouteSettings(name: '/car-mode'),
    builder: (_) => const CarModePage(),
  );

  @override
  ConsumerState<CarModePage> createState() => _CarModePageState();
}

class _CarModePageState extends ConsumerState<CarModePage> {
  final _focusNode = FocusNode();
  final _queueScroll = ScrollController();
  _CarBrowseTab _tab = _CarBrowseTab.recent;
  List<TrackRowDto> _tracks = const [];
  List<PlaylistDto> _playlists = const [];
  bool _loading = true;
  bool _jumpedToQueueCurrent = false;
  int _loadSeq = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_loadTab(_tab));
  }

  @override
  void dispose() {
    _queueScroll.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  Future<void> _loadTab(_CarBrowseTab tab) async {
    final seq = ++_loadSeq;
    if (tab == _CarBrowseTab.queue) {
      setState(() {
        _tab = tab;
        _loading = false;
        _jumpedToQueueCurrent = false;
      });
      ref.invalidate(queueListProvider);
      return;
    }
    setState(() {
      _tab = tab;
      _loading = true;
    });
    try {
      switch (tab) {
        case _CarBrowseTab.recent:
          final rows = await core.recentlyPlayed(limit: 40);
          if (mounted && seq == _loadSeq) setState(() => _tracks = rows);
        case _CarBrowseTab.loved:
          final rows = await core.lovedTracks(offset: 0, limit: 80);
          if (mounted && seq == _loadSeq) setState(() => _tracks = rows);
        case _CarBrowseTab.queue:
          break;
        case _CarBrowseTab.playlists:
          final pls = await core.listPlaylists();
          if (mounted && seq == _loadSeq) setState(() => _playlists = pls);
      }
    } catch (_) {}
    if (mounted && seq == _loadSeq) setState(() => _loading = false);
  }

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      Navigator.of(context).maybePop();
      return KeyEventResult.handled;
    }
    final actions = ref.read(playerActionsProvider);
    if (key == LogicalKeyboardKey.mediaPlayPause ||
        key == LogicalKeyboardKey.space) {
      actions.playPause();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.mediaTrackNext ||
        key == LogicalKeyboardKey.arrowRight) {
      actions.next();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.mediaTrackPrevious ||
        key == LogicalKeyboardKey.arrowLeft) {
      actions.previous();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final wide = MediaQuery.sizeOf(context).width >= 780;
    final carTheme = lekisDarkTheme(oled: true);
    final colors = carTheme.extension<LekisColors>()!;
    final scheme = carTheme.colorScheme;
    final textTheme = carTheme.textTheme;

    return Focus(
      focusNode: _focusNode,
      autofocus: true,
      onKeyEvent: _handleKey,
      child: Theme(
        data: carTheme,
        child: Scaffold(
          backgroundColor: carTheme.scaffoldBackgroundColor,
          appBar: AppBar(
            backgroundColor: colors.surfaceElevated,
            toolbarHeight: 68,
            leadingWidth: 140,
            leading: Padding(
              padding: const EdgeInsets.only(left: LekisSpacing.md),
              child: TextButton.icon(
                style: TextButton.styleFrom(
                  foregroundColor: scheme.onSurface,
                  minimumSize: const Size(110, 52),
                ),
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.arrow_back_rounded, size: 28),
                label: Text(
                  l10n.arb.carModeExit,
                  maxLines: 1,
                  softWrap: false,
                  style: textTheme.titleMedium?.copyWith(
                    color: scheme.onSurface,
                  ),
                ),
              ),
            ),
            title: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.directions_car_filled_rounded, size: 26),
                const SizedBox(width: LekisSpacing.sm + LekisSpacing.xxs),
                Flexible(
                  child: Text(
                    l10n.arb.carModeLekisCarMode,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.titleLarge?.copyWith(
                      color: scheme.onSurface,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: LekisSpacing.lg),
                child: IconButton.filledTonal(
                  tooltip: l10n.arb.carModeRefresh,
                  iconSize: 28,
                  constraints: const BoxConstraints(
                    minWidth: 56,
                    minHeight: 56,
                  ),
                  onPressed: () => _loadTab(_tab),
                  icon: const Icon(Icons.refresh_rounded),
                ),
              ),
            ],
          ),
          body: SafeArea(
            child: wide
                ? Row(
                    children: [
                      const Expanded(flex: 5, child: _CarNowPlayingPane()),
                      VerticalDivider(width: 1, color: colors.outline),
                      Expanded(
                        flex: 6,
                        child: Builder(builder: _buildBrowsePane),
                      ),
                    ],
                  )
                : Column(
                    children: [
                      const Expanded(flex: 5, child: _CarNowPlayingPane()),
                      Divider(height: 1, color: colors.outline),
                      Expanded(
                        flex: 5,
                        child: Builder(builder: _buildBrowsePane),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }

  Widget _buildBrowsePane(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.lekisColors;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final actions = ref.read(playerActionsProvider);
    final tabs = [
      (_CarBrowseTab.recent, Icons.history_rounded, l10n.arb.radioTabRecent),
      (_CarBrowseTab.loved, Icons.favorite_rounded, l10n.arb.carModeLiked),
      (
        _CarBrowseTab.playlists,
        Icons.queue_music_rounded,
        l10n.arb.navPlaylists,
      ),
      (
        _CarBrowseTab.queue,
        Icons.format_list_bulleted_rounded,
        l10n.arb.carModeQueue,
      ),
    ];

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            LekisSpacing.lg,
            LekisSpacing.md + LekisSpacing.xxs,
            LekisSpacing.lg,
            LekisSpacing.sm + LekisSpacing.xxs,
          ),
          child: Row(
            children: [
              for (final (tab, icon, label) in tabs)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: LekisSpacing.xs,
                    ),
                    child: SizedBox(
                      height: 56,
                      child: FilledButton.tonal(
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: LekisSpacing.xs + LekisSpacing.xxs,
                          ),
                          backgroundColor: _tab == tab
                              ? colors.accent
                              : colors.surfaceVariant,
                          foregroundColor: _tab == tab
                              ? colors.onAccent
                              : scheme.onSurface,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(
                              LekisRadius.button,
                            ),
                          ),
                        ),
                        onPressed: () => _loadTab(tab),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(icon, size: 20),
                              const SizedBox(width: LekisSpacing.xs),
                              Text(
                                label,
                                maxLines: 1,
                                softWrap: false,
                                style: textTheme.titleMedium?.copyWith(
                                  color: _tab == tab
                                      ? colors.onAccent
                                      : scheme.onSurface,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: _tab == _CarBrowseTab.queue
              ? _buildQueueList(context, actions)
              : _loading
              ? const Center(child: CircularProgressIndicator())
              : _tab == _CarBrowseTab.playlists
              ? _buildPlaylistsGrid(context, actions)
              : _buildTracksList(context, actions),
        ),
      ],
    );
  }

  Widget _buildPlaylistsGrid(BuildContext context, PlayerActions actions) {
    final colors = context.lekisColors;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    if (_playlists.isEmpty) {
      return Center(
        child: Text(
          context.l10n.arb.carModeNoPlaylists,
          style: textTheme.titleLarge?.copyWith(color: colors.onSurfaceVariant),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(
        LekisSpacing.lg,
        LekisSpacing.xs + LekisSpacing.xxs,
        LekisSpacing.lg,
        LekisSpacing.xl,
      ),
      itemCount: _playlists.length,
      separatorBuilder: (_, _) =>
          const SizedBox(height: LekisSpacing.sm + LekisSpacing.xxs),
      itemBuilder: (context, index) {
        final pl = _playlists[index];
        return Material(
          color: colors.surfaceElevated,
          borderRadius: BorderRadius.circular(LekisRadius.lg),
          child: InkWell(
            borderRadius: BorderRadius.circular(LekisRadius.lg),
            onTap: () => unawaited(
              actions.playContext(
                PlayContextDto.playlist(playlistId: pl.id),
                startIndex: 0,
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: LekisSpacing.lg + LekisSpacing.xxs,
                vertical: LekisSpacing.lg,
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.queue_music_rounded,
                    size: 36,
                    color: colors.accent,
                  ),
                  const SizedBox(width: LekisSpacing.lg),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          pl.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.titleLarge?.copyWith(
                            color: scheme.onSurface,
                          ),
                        ),
                        Text(
                          context.l10n.arb.playerTracks(pl.trackCount),
                          style: textTheme.bodyLarge?.copyWith(
                            color: colors.onSurfaceVariant,
                            fontFeatures: LekisText.tabularFigures,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    Icons.play_arrow_rounded,
                    size: 36,
                    color: scheme.onSurface,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  double _queueRowExtent(BuildContext context, double itemGap) {
    final textTheme = Theme.of(context).textTheme;
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.maybeOf(context) ?? TextDirection.ltr;

    double measureLine(TextStyle? style, double fallbackSize) {
      final effective = style ?? TextStyle(fontSize: fallbackSize, height: 1.3);
      final painter = TextPainter(
        text: TextSpan(text: 'Ag中文日本語', style: effective),
        maxLines: 1,
        textDirection: direction,
        textScaler: scaler,
      )..layout();
      final height = painter.height;
      painter.dispose();
      return height;
    }

    final titleH = measureLine(textTheme.titleLarge, 22);
    final artistH = measureLine(textTheme.bodyLarge, 16);
    final cardHeight = math.max(
      84.0,
      (titleH + artistH + LekisSpacing.md * 2 + LekisSpacing.xxs + 8.0)
          .ceilToDouble(),
    );
    return cardHeight + itemGap;
  }

  Widget _buildQueueList(BuildContext context, PlayerActions actions) {
    final colors = context.lekisColors;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final queue = ref.watch(
      playbackProvider.select(
        (s) => (length: s.queueLength, index: s.queueIndex),
      ),
    );
    final PagedList<TrackRowDto> queueList = ref.watch(queueListProvider);
    const itemGap = LekisSpacing.sm + LekisSpacing.xxs;
    final rowExtent = _queueRowExtent(context, itemGap);

    return ListenableBuilder(
      listenable: queueList,
      builder: (context, _) {
        if (queue.length == 0 || queueList.isEmpty) {
          return Center(
            child: Text(
              context.l10n.arb.carModeNoTracks,
              style: textTheme.titleLarge?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          );
        }
        if (!_jumpedToQueueCurrent && queue.index != null) {
          _jumpedToQueueCurrent = true;
          final targetIndex = queue.index!.clamp(0, queue.length - 1);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted || !_queueScroll.hasClients) return;
            final target = ((targetIndex - 1).clamp(0, targetIndex) * rowExtent)
                .clamp(0.0, _queueScroll.position.maxScrollExtent)
                .toDouble();
            if ((_queueScroll.offset - target).abs() > 1) {
              _queueScroll.jumpTo(target);
            }
          });
        }
        return ListView.builder(
          key: const ValueKey('car-mode.queue-list'),
          controller: _queueScroll,
          padding: const EdgeInsets.fromLTRB(
            LekisSpacing.lg,
            LekisSpacing.xs + LekisSpacing.xxs,
            LekisSpacing.lg,
            LekisSpacing.xl,
          ),
          itemExtent: rowExtent,
          itemCount: queue.length,
          itemBuilder: (context, index) {
            final t = queueList.itemAt(index);
            final isCurrent = queue.index == index;
            if (t == null) {
              return Padding(
                padding: const EdgeInsets.only(bottom: itemGap),
                child: Material(
                  color: colors.surfaceElevated.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(LekisRadius.lg),
                ),
              );
            }
            return Padding(
              padding: const EdgeInsets.only(bottom: itemGap),
              child: _buildTrackCard(
                track: t,
                isCurrent: isCurrent,
                colors: colors,
                scheme: scheme,
                textTheme: textTheme,
                onTap: () {
                  final (loadedPrefix, _) = queueList.loadedWindow(0);
                  unawaited(
                    actions.playQueueAt(
                      index,
                      loadedIds: [for (final r in loadedPrefix) r.id],
                    ),
                  );
                },
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildTrackCard({
    required TrackRowDto track,
    required LekisColors colors,
    required ColorScheme scheme,
    required TextTheme textTheme,
    required VoidCallback onTap,
    bool isCurrent = false,
  }) {
    return Material(
      color: isCurrent ? colors.accentSoft : colors.surfaceElevated,
      borderRadius: BorderRadius.circular(LekisRadius.lg),
      child: InkWell(
        borderRadius: BorderRadius.circular(LekisRadius.lg),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: LekisSpacing.md + LekisSpacing.xxs,
            vertical: LekisSpacing.md,
          ),
          child: Row(
            children: [
              SizedBox.square(
                dimension: 58,
                child: TrackArtwork(
                  trackId: track.id,
                  hasArtwork: track.artworkId != null || !track.isLocal,
                  radius: LekisRadius.artworkGrid,
                  placeholderLabel: track.title,
                ),
              ),
              const SizedBox(width: LekisSpacing.lg),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.titleLarge?.copyWith(
                        color: isCurrent ? colors.accent : scheme.onSurface,
                        fontWeight: isCurrent ? FontWeight.w600 : null,
                      ),
                    ),
                    const SizedBox(height: LekisSpacing.xxs),
                    Text(
                      track.artistLine,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.bodyLarge?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (isCurrent)
                Padding(
                  padding: const EdgeInsets.only(right: LekisSpacing.sm),
                  child: Icon(
                    Icons.graphic_eq_rounded,
                    color: colors.accent,
                    size: 24,
                  ),
                ),
              if (track.loved)
                Padding(
                  padding: const EdgeInsets.only(right: LekisSpacing.sm),
                  child: Icon(
                    Icons.favorite_rounded,
                    color: colors.danger,
                    size: 24,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTracksList(BuildContext context, PlayerActions actions) {
    final colors = context.lekisColors;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    if (_tracks.isEmpty) {
      return Center(
        child: Text(
          context.l10n.arb.carModeNoTracks,
          style: textTheme.titleLarge?.copyWith(color: colors.onSurfaceVariant),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(
        LekisSpacing.lg,
        LekisSpacing.xs + LekisSpacing.xxs,
        LekisSpacing.lg,
        LekisSpacing.xl,
      ),
      itemCount: _tracks.length,
      separatorBuilder: (_, _) =>
          const SizedBox(height: LekisSpacing.sm + LekisSpacing.xxs),
      itemBuilder: (context, index) {
        final t = _tracks[index];
        return _buildTrackCard(
          track: t,
          colors: colors,
          scheme: scheme,
          textTheme: textTheme,
          onTap: () => actions.playRows(_tracks, start: index),
        );
      },
    );
  }
}

class _CarNowPlayingPane extends ConsumerWidget {
  const _CarNowPlayingPane();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final isPlaying = ref.watch(playbackProvider.select((s) => s.isPlaying));
    final actions = ref.read(playerActionsProvider);

    return LayoutBuilder(
      builder: (context, constraints) {
        final tight = constraints.maxHeight < 340;
        final btnSide = tight ? 56.0 : 72.0;
        final btnPlay = tight ? 66.0 : 84.0;
        final iconSide = tight ? 32.0 : 40.0;
        final iconPlay = tight ? 38.0 : 48.0;
        final gap = tight ? 8.0 : 16.0;
        final showArtwork = constraints.maxHeight >= 250;

        return Padding(
          padding: EdgeInsets.symmetric(
            horizontal: tight ? 18 : 28,
            vertical: tight ? 10 : 20,
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (showArtwork) ...[
                Expanded(
                  child: Center(
                    child: AspectRatio(
                      aspectRatio: 1,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          maxWidth: 280,
                          maxHeight: 280,
                        ),
                        child: const CurrentArtwork(
                          radius: LekisRadius.artworkNowPlaying,
                        ),
                      ),
                    ),
                  ),
                ),
                SizedBox(height: gap),
              ],
              const CurrentTrackText(alignment: CrossAxisAlignment.center),
              SizedBox(height: tight ? 4 : 14),
              _CarProgressSlider(tight: tight),
              SizedBox(height: tight ? 4 : 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _CarBigButton(
                    icon: Icons.skip_previous_rounded,
                    tooltip: l10n.pick(
                      '上一首',
                      'Previous',
                      zhTw: '上一首',
                      ja: '前の曲',
                    ),
                    size: btnSide,
                    iconSize: iconSide,
                    onPressed: actions.previous,
                  ),
                  SizedBox(width: tight ? 16 : 24),
                  _CarBigButton(
                    icon: isPlaying
                        ? Icons.pause_rounded
                        : Icons.play_arrow_rounded,
                    tooltip: isPlaying
                        ? l10n.pick('暂停', 'Pause', zhTw: '暫停', ja: '一時停止')
                        : l10n.pick('播放', 'Play', zhTw: '播放', ja: '再生'),
                    size: btnPlay,
                    iconSize: iconPlay,
                    primary: true,
                    onPressed: actions.playPause,
                  ),
                  SizedBox(width: tight ? 16 : 24),
                  _CarBigButton(
                    icon: Icons.skip_next_rounded,
                    tooltip: l10n.pick('下一首', 'Next', zhTw: '下一首', ja: '次の曲'),
                    size: btnSide,
                    iconSize: iconSide,
                    onPressed: actions.next,
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _CarProgressSlider extends ConsumerWidget {
  const _CarProgressSlider({required this.tight});

  final bool tight;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pos = ref.watch(throttledPositionProvider);
    final durationMs = ref.watch(playbackProvider.select((s) => s.durationMs));
    final actions = ref.read(playerActionsProvider);
    final dur = durationMs > 0 ? durationMs : 1;
    final progress = (pos / dur).clamp(0.0, 1.0);

    return LekisSlider(
      value: progress,
      trackHeight: tight ? 6 : 8,
      thumbRadius: tight ? 9 : 12,
      onChanged: durationMs > 0
          ? (v) => actions.seek((v * durationMs).round())
          : null,
    );
  }
}

class _CarBigButton extends StatelessWidget {
  const _CarBigButton({
    required this.icon,
    required this.tooltip,
    required this.size,
    required this.iconSize,
    required this.onPressed,
    this.primary = false,
  });

  final IconData icon;
  final String tooltip;
  final double size;
  final double iconSize;
  final VoidCallback onPressed;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final colors = context.lekisColors;
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: tooltip,
      child: Tooltip(
        message: tooltip,
        child: SizedBox.square(
          dimension: size,
          child: FilledButton(
            style: FilledButton.styleFrom(
              padding: EdgeInsets.zero,
              backgroundColor: primary ? colors.accent : colors.surfaceVariant,
              foregroundColor: primary ? colors.onAccent : scheme.onSurface,
              shape: const CircleBorder(),
            ),
            onPressed: onPressed,
            child: Icon(icon, size: iconSize),
          ),
        ),
      ),
    );
  }
}
