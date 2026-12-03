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
    final total = (ms / 1000).floor();
    final m = total ~/ 60;
    final s = total % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final playback = ref.watch(playbackProvider);
    final positionMs = ref.watch(positionProvider);
    final actions = ref.read(playerActionsProvider);
    _ensureChapters(playback.trackId);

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
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: LekisSpacing.md),
        Text(
          l10n.pick(
            '播放倍速（${playback.playbackSpeed.toStringAsFixed(2)}×，变速不变调）',
            'Playback speed (${playback.playbackSpeed.toStringAsFixed(2)}×, pitch preserved)',
          ),
          style: Theme.of(context).textTheme.labelLarge,
        ),
        const SizedBox(height: LekisSpacing.sm),
        Wrap(
          spacing: LekisSpacing.xs,
          runSpacing: LekisSpacing.xs,
          children: [
            for (final preset in _speedPresets)
              LekisChoiceChip(
                label: '${preset == preset.roundToDouble() ? preset.toStringAsFixed(1) : preset}×',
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
          style: Theme.of(context).textTheme.labelLarge,
        ),
        const SizedBox(height: LekisSpacing.sm),
        Wrap(
          spacing: LekisSpacing.sm,
          runSpacing: LekisSpacing.xs,
          children: [
            FilledButton.tonalIcon(
              icon: const Icon(Icons.flag_outlined, size: 18),
              label: Text(
                playback.abLoopAMs != null
                    ? 'A: ${_fmtMs(playback.abLoopAMs!)}'
                    : l10n.pick('设为 A 点', 'Set A'),
              ),
              onPressed: playback.hasTrack
                  ? () => actions.setAbLoop(positionMs, playback.abLoopBMs)
                  : null,
            ),
            FilledButton.tonalIcon(
              icon: const Icon(Icons.outlined_flag_rounded, size: 18),
              label: Text(
                playback.abLoopBMs != null
                    ? 'B: ${_fmtMs(playback.abLoopBMs!)}'
                    : l10n.pick('设为 B 点', 'Set B'),
              ),
              onPressed: playback.hasTrack && playback.abLoopAMs != null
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
            style: Theme.of(context).textTheme.labelLarge,
          ),
          const SizedBox(height: LekisSpacing.xs),
          FutureBuilder<List<podcast_api.PodcastChapterDto>>(
            future: _chaptersFuture,
            builder: (context, snapshot) {
              final chapters = snapshot.data ?? const [];
              if (chapters.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: LekisSpacing.sm),
                  child: Text(
                    l10n.pick('该单集未提供章节标记', 'No chapters in this episode'),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                );
              }
              return Column(
                children: [
                  for (final ch in chapters)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Text(
                        _fmtMs(ch.startMs.toInt()),
                        style: Theme.of(context).textTheme.labelMedium,
                      ),
                      title: Text(
                        ch.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onTap: () {
                        actions.seek(ch.startMs.toInt());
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
