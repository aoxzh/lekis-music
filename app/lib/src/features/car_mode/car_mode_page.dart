// 车载大屏模式（PTF-03）：专为小米澎湃车机、比亚迪 DiLink、理想/蔚来/小鹏及
// Android Automotive OS 横屏车机打造的高对比度防眩光大触控界面。
//
// 特点：
// - 全暗色防眩光背景 + 超大 68–76 dp 触控热区，单手盲操零误触；
// - 左侧大封面 + 歌名/艺人 + 进度条 + 方向盘级大尺寸播控键；
// - 右侧大号列表快速切换：最近播放 / 我喜欢的 / 歌单 / 当前队列；
// - 支持方向盘媒体键（MediaPlayPause / MediaTrackNext / MediaTrackPrevious）与空格/方向键。

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:lekis/src/bridge/core_api.dart' as core;
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/library/widgets/artwork.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/player/widgets/current_track.dart';
import 'package:lekis/src/l10n/app_l10n.dart';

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
  _CarBrowseTab _tab = _CarBrowseTab.recent;
  List<TrackRowDto> _tracks = const [];
  List<PlaylistDto> _playlists = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    unawaited(_loadTab(_tab));
  }

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  Future<void> _loadTab(_CarBrowseTab tab) async {
    setState(() {
      _tab = tab;
      _loading = true;
    });
    try {
      switch (tab) {
        case _CarBrowseTab.recent:
          final rows = await core.recentlyPlayed(limit: 40);
          if (mounted) setState(() => _tracks = rows);
        case _CarBrowseTab.loved:
          final rows = await core.lovedTracks(offset: 0, limit: 80);
          if (mounted) setState(() => _tracks = rows);
        case _CarBrowseTab.queue:
          final rows = await core.queueItems(offset: 0, limit: 80);
          if (mounted) setState(() => _tracks = rows);
        case _CarBrowseTab.playlists:
          final pls = await core.listPlaylists();
          if (mounted) setState(() => _playlists = pls);
      }
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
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
    final playback = ref.watch(playbackProvider);
    final actions = ref.read(playerActionsProvider);

    return Focus(
      focusNode: _focusNode,
      autofocus: true,
      onKeyEvent: _handleKey,
      child: Theme(
        data: ThemeData.dark(useMaterial3: true).copyWith(
          scaffoldBackgroundColor: const Color(0xFF0A0C10),
          colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xFF64B5F6),
            brightness: Brightness.dark,
          ),
        ),
        child: Scaffold(
          backgroundColor: const Color(0xFF0A0C10),
          appBar: AppBar(
            backgroundColor: const Color(0xFF10141C),
            toolbarHeight: 68,
            leadingWidth: 140,
            leading: Padding(
              padding: const EdgeInsets.only(left: 12),
              child: TextButton.icon(
                style: TextButton.styleFrom(
                  foregroundColor: Colors.white,
                  minimumSize: const Size(110, 52),
                ),
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.arrow_back_rounded, size: 28),
                label: Text(
                  l10n.pick('退出', 'Exit'),
                  maxLines: 1,
                  softWrap: false,
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                ),
              ),
            ),
            title: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.directions_car_filled_rounded, size: 26),
                const SizedBox(width: 10),
                Text(
                  l10n.pick('月兔车机模式', 'Lekis Car Mode'),
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: 16),
                child: IconButton.filledTonal(
                  tooltip: l10n.pick('刷新列表', 'Refresh'),
                  iconSize: 28,
                  constraints: const BoxConstraints(minWidth: 56, minHeight: 56),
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
                      Expanded(
                        flex: 5,
                        child: _CarNowPlayingPane(
                          playback: playback,
                          actions: actions,
                        ),
                      ),
                      const VerticalDivider(
                        width: 1,
                        color: Color(0xFF222A36),
                      ),
                      Expanded(
                        flex: 6,
                        child: _buildBrowsePane(context),
                      ),
                    ],
                  )
                : Column(
                    children: [
                      Expanded(
                        flex: 5,
                        child: _CarNowPlayingPane(
                          playback: playback,
                          actions: actions,
                        ),
                      ),
                      const Divider(height: 1, color: Color(0xFF222A36)),
                      Expanded(
                        flex: 5,
                        child: _buildBrowsePane(context),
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
    final actions = ref.read(playerActionsProvider);
    final tabs = [
      (_CarBrowseTab.recent, Icons.history_rounded, l10n.pick('最近', 'Recent')),
      (_CarBrowseTab.loved, Icons.favorite_rounded, l10n.pick('喜欢', 'Liked')),
      (_CarBrowseTab.playlists, Icons.queue_music_rounded, l10n.pick('歌单', 'Playlists')),
      (_CarBrowseTab.queue, Icons.format_list_bulleted_rounded, l10n.pick('队列', 'Queue')),
    ];

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
          child: Row(
            children: [
              for (final (tab, icon, label) in tabs)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: SizedBox(
                      height: 60,
                      child: FilledButton.tonal(
                        style: FilledButton.styleFrom(
                          backgroundColor: _tab == tab
                              ? const Color(0xFF2563EB)
                              : const Color(0xFF1A202C),
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        onPressed: () => _loadTab(tab),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(icon, size: 22),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _tab == _CarBrowseTab.playlists
                  ? _buildPlaylistsGrid(actions)
                  : _buildTracksList(actions),
        ),
      ],
    );
  }

  Widget _buildPlaylistsGrid(PlayerActions actions) {
    if (_playlists.isEmpty) {
      return Center(
        child: Text(
          context.l10n.pick('暂无歌单', 'No playlists'),
          style: const TextStyle(fontSize: 20, color: Colors.white54),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
      itemCount: _playlists.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final pl = _playlists[index];
        return Material(
          color: const Color(0xFF151B24),
          borderRadius: BorderRadius.circular(18),
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: () => unawaited(
              core.playContext(
                context: PlayContextDto.playlist(playlistId: pl.id),
                startIndex: 0,
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
              child: Row(
                children: [
                  const Icon(
                    Icons.queue_music_rounded,
                    size: 36,
                    color: Color(0xFF64B5F6),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          pl.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                        Text(
                          '${pl.trackCount} ${context.l10n.pick('首', 'tracks')}',
                          style: const TextStyle(
                            fontSize: 15,
                            color: Colors.white60,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.play_arrow_rounded, size: 36, color: Colors.white),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildTracksList(PlayerActions actions) {
    if (_tracks.isEmpty) {
      return Center(
        child: Text(
          context.l10n.pick('暂无曲目', 'No tracks'),
          style: const TextStyle(fontSize: 20, color: Colors.white54),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
      itemCount: _tracks.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final t = _tracks[index];
        return Material(
          color: const Color(0xFF151B24),
          borderRadius: BorderRadius.circular(18),
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: () => actions.playRows(_tracks, start: index),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  SizedBox.square(
                    dimension: 58,
                    child: TrackArtwork(
                      trackId: t.id,
                      hasArtwork: t.artworkId != null || !t.isLocal,
                      radius: 12,
                      placeholderLabel: t.title,
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          t.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          t.artistLine,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 15,
                            color: Colors.white70,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (t.loved)
                    const Padding(
                      padding: EdgeInsets.only(right: 8),
                      child: Icon(
                        Icons.favorite_rounded,
                        color: Color(0xFFFF5C77),
                        size: 24,
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _CarNowPlayingPane extends ConsumerWidget {
  const _CarNowPlayingPane({required this.playback, required this.actions});

  final PlaybackUiState playback;
  final PlayerActions actions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pos = ref.watch(throttledPositionProvider);
    final dur = playback.durationMs > 0 ? playback.durationMs : 1;
    final progress = (pos / dur).clamp(0.0, 1.0);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 20),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Expanded(
            child: Center(
              child: AspectRatio(
                aspectRatio: 1,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 280, maxHeight: 280),
                  child: const CurrentArtwork(radius: 24),
                ),
              ),
            ),
          ),
          const SizedBox(height: 18),
          const DefaultTextStyle(
            style: TextStyle(color: Colors.white),
            child: CurrentTrackText(alignment: CrossAxisAlignment.center),
          ),
          const SizedBox(height: 16),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 8,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 12),
            ),
            child: Slider(
              value: progress,
              onChanged: playback.durationMs > 0
                  ? (v) => actions.seek((v * playback.durationMs).round())
                  : null,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _CarBigButton(
                icon: Icons.skip_previous_rounded,
                size: 72,
                iconSize: 40,
                onPressed: actions.previous,
              ),
              const SizedBox(width: 24),
              _CarBigButton(
                icon: playback.isPlaying
                    ? Icons.pause_rounded
                    : Icons.play_arrow_rounded,
                size: 84,
                iconSize: 48,
                primary: true,
                onPressed: actions.playPause,
              ),
              const SizedBox(width: 24),
              _CarBigButton(
                icon: Icons.skip_next_rounded,
                size: 72,
                iconSize: 40,
                onPressed: actions.next,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CarBigButton extends StatelessWidget {
  const _CarBigButton({
    required this.icon,
    required this.size,
    required this.iconSize,
    required this.onPressed,
    this.primary = false,
  });

  final IconData icon;
  final double size;
  final double iconSize;
  final VoidCallback onPressed;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: size,
      child: FilledButton(
        style: FilledButton.styleFrom(
          padding: EdgeInsets.zero,
          backgroundColor:
              primary ? const Color(0xFF2563EB) : const Color(0xFF1F2733),
          foregroundColor: Colors.white,
          shape: const CircleBorder(),
        ),
        onPressed: onPressed,
        child: Icon(icon, size: iconSize),
      ),
    );
  }
}
