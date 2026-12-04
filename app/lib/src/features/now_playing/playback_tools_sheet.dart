// 播放工具面板：倍速（WSOLA 变速不变调）、跳过静音、A-B 复读与播客章节跳转。

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/rust/api/podcast.dart' as podcast_api;
import 'package:lekis/src/theme/theme.dart';
import 'package:lekis/src/widgets/adaptive_panel.dart';
import 'package:lekis/src/widgets/lekis_glass_controls.dart';
import 'package:material_ui/material_ui.dart';

const List<double> _speedPresets = [
  0.5,
  0.75,
  1.0,
  1.25,
  1.5,
  1.75,
  2.0,
  2.5,
  3.0,
];

/// 打开倍速 / 跳过静音 / A-B 复读 / 播客章节面板。
Future<void> showPlaybackToolsSheet(BuildContext context) {
  return showLekisSheet<void>(
    context,
    heightFactor: 0.65,
    builder: (_) => const _PlaybackToolsContent(),
  );
}

class _PlaybackToolsContent extends ConsumerStatefulWidget {
  const _PlaybackToolsContent();

  @override
  ConsumerState<_PlaybackToolsContent> createState() =>
      _PlaybackToolsContentState();
}

class _PlaybackToolsContentState extends ConsumerState<_PlaybackToolsContent> {
  Future<List<podcast_api.PodcastChapterDto>>? _chaptersFuture;
  int? _chaptersTrackId;

  void _ensureChapters(int? trackId) {
    if (trackId == _chaptersTrackId) return;
    _chaptersTrackId = trackId;
    // 播客单集使用合成负 TrackId（在 PodcastEpisodeId 区间内）。
    if (trackId != null && trackId < 0) {
      final epId = -trackId;
      _chaptersFuture = podcast_api
          .podcastEpisodeChapters(episodeId: epId)
          .catchError((Object _) => const <podcast_api.PodcastChapterDto>[]);
    } else {
      _chaptersFuture = null;
    }
  }

  String _fmtMs(int ms) {
    final total = (ms / 1000).floor().clamp(0, 1 << 30);
    final h = total ~/ 3600;
    final m = (total % 3600) ~/ 60;
    final s = total % 60;
    if (h > 0) {
      return '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
    }
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  String _fmtSpeed(double speed) {
    return (speed * 10).roundToDouble() == speed * 10
        ? '${speed.toStringAsFixed(1)}×'
        : '${speed.toStringAsFixed(2)}×';
  }

  int _activeChapterIndex(
    List<podcast_api.PodcastChapterDto> chapters,
    int positionMs,
  ) {
    var active = -1;
    for (var i = 0; i < chapters.length; i++) {
      if (positionMs >= chapters[i].startMs.toInt()) {
        active = i;
      } else {
        break;
      }
    }
    return active;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    final playback = ref.watch(playbackProvider);
    final positionMs = ref.watch(positionProvider);
    final actions = ref.read(playerActionsProvider);
    _ensureChapters(playback.trackId);
    final speedChanged = (playback.playbackSpeed - 1.0).abs() > 0.03;

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        LekisSpacing.lg,
        LekisSpacing.sm,
        LekisSpacing.lg,
        LekisSpacing.xl,
      ),
      children: [
        Text(
          l10n.pick('倍速与播放工具', 'Speed & Playback Tools'),
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: LekisSpacing.md),
        Row(
          children: [
            Expanded(
              child: Text(
                l10n.pick(
                  '播放倍速（${_fmtSpeed(playback.playbackSpeed)}，变速不变调）',
                  'Playback speed (${_fmtSpeed(playback.playbackSpeed)}, pitch preserved)',
                ),
                style: theme.textTheme.labelLarge,
              ),
            ),
            if (speedChanged)
              TextButton(
                onPressed: () => actions.setPlaybackSpeed(1.0),
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                child: Text(l10n.pick('重置 1.0×', 'Reset 1.0×')),
              ),
          ],
        ),
        const SizedBox(height: LekisSpacing.sm),
        Wrap(
          spacing: LekisSpacing.xs,
          runSpacing: LekisSpacing.xs,
          children: [
            for (final preset in _speedPresets)
              LekisChoiceChip(
                label: _fmtSpeed(preset),
                selected: (playback.playbackSpeed - preset).abs() < 0.03,
                onSelected: (_) => actions.setPlaybackSpeed(preset),
              ),
          ],
        ),
        const SizedBox(height: LekisSpacing.md),
        LekisSwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(l10n.pick('跳过静音', 'Skip silence')),
          subtitle: Text(
            l10n.pick(
              '播客或有声书长停顿时平滑提速跳过，不截断人声',
              'Smoothly accelerate long pauses without clipping speech',
            ),
          ),
          value: playback.skipSilence,
          onChanged: (v) => actions.setSkipSilence(v),
        ),
        const Divider(height: LekisSpacing.xl),
        Text(
          l10n.pick('A-B 区间复读', 'A-B Repeat Loop'),
          style: theme.textTheme.labelLarge,
        ),
        const SizedBox(height: LekisSpacing.sm),
        Wrap(
          spacing: LekisSpacing.sm,
          runSpacing: LekisSpacing.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            FilledButton.tonalIcon(
              icon: const Icon(Icons.flag_outlined, size: 18),
              label: Text(
                playback.abLoopAMs != null
                    ? 'A: ${_fmtMs(playback.abLoopAMs!)}'
                    : l10n.pick('设为 A 点', 'Set A'),
                style: const TextStyle(fontFeatures: LekisText.tabularFigures),
              ),
              onPressed: playback.hasTrack
                  ? () {
                      final nextB =
                          playback.abLoopBMs != null &&
                              playback.abLoopBMs! > positionMs
                          ? playback.abLoopBMs
                          : null;
                      actions.setAbLoop(positionMs, nextB);
                    }
                  : null,
            ),
            FilledButton.tonalIcon(
              icon: const Icon(Icons.outlined_flag_rounded, size: 18),
              label: Text(
                playback.abLoopBMs != null
                    ? 'B: ${_fmtMs(playback.abLoopBMs!)}'
                    : l10n.pick('设为 B 点', 'Set B'),
                style: const TextStyle(fontFeatures: LekisText.tabularFigures),
              ),
              onPressed:
                  playback.hasTrack &&
                      playback.abLoopAMs != null &&
                      positionMs > playback.abLoopAMs!
                  ? () => actions.setAbLoop(playback.abLoopAMs, positionMs)
                  : null,
            ),
            if (playback.abLoopAMs != null || playback.abLoopBMs != null)
              TextButton.icon(
                icon: const Icon(Icons.close_rounded, size: 18),
                label: Text(l10n.pick('清除 A-B', 'Clear A-B')),
                onPressed: () => actions.setAbLoop(null, null),
              ),
          ],
        ),
        if (_chaptersFuture != null) ...[
          const Divider(height: LekisSpacing.xl),
          Text(
            l10n.pick('单集章节', 'Episode Chapters'),
            style: theme.textTheme.labelLarge,
          ),
          const SizedBox(height: LekisSpacing.xs),
          FutureBuilder<List<podcast_api.PodcastChapterDto>>(
            future: _chaptersFuture,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: LekisSpacing.md),
                  child: Center(
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                );
              }
              final chapters = snapshot.data ?? const [];
              if (chapters.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: LekisSpacing.sm),
                  child: Text(
                    l10n.pick('该单集未提供章节标记', 'No chapters in this episode'),
                    style: theme.textTheme.bodySmall,
                  ),
                );
              }
              final activeIdx = _activeChapterIndex(chapters, positionMs);
              return Column(
                children: [
                  for (var i = 0; i < chapters.length; i++)
                    ListTile(
                      dense: true,
                      selected: i == activeIdx,
                      selectedTileColor: colors.accentSoft,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(LekisRadius.sm),
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: LekisSpacing.sm,
                      ),
                      leading: Text(
                        _fmtMs(chapters[i].startMs.toInt()),
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: i == activeIdx
                              ? colors.accent
                              : colors.onSurfaceVariant,
                          fontFeatures: LekisText.tabularFigures,
                        ),
                      ),
                      title: Text(
                        chapters[i].title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: i == activeIdx
                            ? TextStyle(
                                color: colors.accent,
                                fontWeight: FontWeight.w600,
                              )
                            : null,
                      ),
                      trailing: i == activeIdx
                          ? Icon(
                              Icons.graphic_eq_rounded,
                              size: 16,
                              color: colors.accent,
                            )
                          : null,
                      onTap: () {
                        actions.seek(chapters[i].startMs.toInt());
                        Navigator.of(context).pop();
                      },
                    ),
                ],
              );
            },
          ),
        ],
      ],
    );
  }
}
