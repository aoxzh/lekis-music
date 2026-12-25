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
    final epId = podcastEpisodeIdFromTrackId(trackId);
    if (epId != null) {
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

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final trackId = ref.watch(playbackProvider.select((s) => s.trackId));
    _ensureChapters(trackId);

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        LekisSpacing.lg,
        LekisSpacing.sm,
        LekisSpacing.lg,
        LekisSpacing.xl,
      ),
      children: [
        Text(
          l10n.pick(
            '倍速与播放工具',
            'Speed & Playback Tools',
            zhTw: '倍速與播放工具',
            ja: '再生速度とツール',
          ),
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: LekisSpacing.md),
        const _SpeedControlSection(),
        const SizedBox(height: LekisSpacing.md),
        const _SkipSilenceTile(),
        const Divider(height: LekisSpacing.xl),
        _AbLoopSection(fmtMs: _fmtMs),
        if (_chaptersFuture != null) ...[
          const Divider(height: LekisSpacing.xl),
          Text(
            l10n.pick(
              '单集章节',
              'Episode Chapters',
              zhTw: '單集章節',
              ja: 'エピソードのチャプター',
            ),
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
                  padding: const EdgeInsets.symmetric(
                    vertical: LekisSpacing.sm,
                  ),
                  child: Text(
                    l10n.pick(
                      '该单集未提供章节标记',
                      'No chapters in this episode',
                      zhTw: '此單集未提供章節標記',
                      ja: 'このエピソードにはチャプターがありません',
                    ),
                    style: theme.textTheme.bodySmall,
                  ),
                );
              }
              return _EpisodeChaptersList(chapters: chapters, fmtMs: _fmtMs);
            },
          ),
        ],
      ],
    );
  }
}

class _SpeedControlSection extends ConsumerWidget {
  const _SpeedControlSection();

  String _fmtSpeed(double speed) {
    return (speed * 10).roundToDouble() == speed * 10
        ? '${speed.toStringAsFixed(1)}×'
        : '${speed.toStringAsFixed(2)}×';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final playbackSpeed = ref.watch(
      playbackProvider.select((s) => s.playbackSpeed),
    );
    final actions = ref.read(playerActionsProvider);
    final speedChanged = (playbackSpeed - 1.0).abs() > 0.03;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                l10n.pick(
                  '播放倍速（${_fmtSpeed(playbackSpeed)}，变速不变调）',
                  'Playback speed (${_fmtSpeed(playbackSpeed)}, pitch preserved)',
                  zhTw: '播放倍速（${_fmtSpeed(playbackSpeed)}，變速不變調）',
                  ja: '再生速度（${_fmtSpeed(playbackSpeed)}、音程維持）',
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
                child: Text(
                  l10n.pick(
                    '重置 1.0×',
                    'Reset 1.0×',
                    zhTw: '重設 1.0×',
                    ja: '1.0× に戻す',
                  ),
                ),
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
                selected: (playbackSpeed - preset).abs() < 0.03,
                onSelected: (_) => actions.setPlaybackSpeed(preset),
              ),
          ],
        ),
      ],
    );
  }
}

class _SkipSilenceTile extends ConsumerWidget {
  const _SkipSilenceTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final skipSilence = ref.watch(
      playbackProvider.select((s) => s.skipSilence),
    );
    final actions = ref.read(playerActionsProvider);

    return LekisSwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(
        l10n.pick('跳过静音', 'Skip silence', zhTw: '跳過靜音', ja: '無音をスキップ'),
      ),
      subtitle: Text(
        l10n.pick(
          '播客或有声书长停顿时平滑提速跳过，不截断人声',
          'Smoothly accelerate long pauses without clipping speech',
          zhTw: 'Podcast 或有聲書長停頓時平滑提速跳過，不截斷人聲',
          ja: 'ポッドキャストや朗読の長い無音を声を途切れさせずに早送りします',
        ),
      ),
      value: skipSilence,
      onChanged: (v) => actions.setSkipSilence(v),
    );
  }
}

class _AbLoopSection extends ConsumerWidget {
  const _AbLoopSection({required this.fmtMs});

  final String Function(int ms) fmtMs;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final (hasTrack, abLoopAMs, abLoopBMs) = ref.watch(
      playbackProvider.select((s) => (s.hasTrack, s.abLoopAMs, s.abLoopBMs)),
    );
    final actions = ref.read(playerActionsProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l10n.pick(
            'A-B 区间复读',
            'A-B Repeat Loop',
            zhTw: 'A-B 區間複讀',
            ja: 'A-B リピート',
          ),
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
                abLoopAMs != null
                    ? 'A: ${fmtMs(abLoopAMs)}'
                    : l10n.pick(
                        '设为 A 点',
                        'Set A',
                        zhTw: '設為 A 點',
                        ja: 'A 点を設定',
                      ),
                style: const TextStyle(fontFeatures: LekisText.tabularFigures),
              ),
              onPressed: hasTrack
                  ? () {
                      final pos = ref.read(positionProvider);
                      final nextB = abLoopBMs != null && abLoopBMs > pos
                          ? abLoopBMs
                          : null;
                      actions.setAbLoop(pos, nextB);
                    }
                  : null,
            ),
            Consumer(
              builder: (context, ref, _) {
                final canSetB =
                    hasTrack &&
                    abLoopAMs != null &&
                    ref.watch(
                      positionProvider.select((pos) => pos > abLoopAMs),
                    );
                return FilledButton.tonalIcon(
                  icon: const Icon(Icons.outlined_flag_rounded, size: 18),
                  label: Text(
                    abLoopBMs != null
                        ? 'B: ${fmtMs(abLoopBMs)}'
                        : l10n.pick(
                            '设为 B 点',
                            'Set B',
                            zhTw: '設為 B 點',
                            ja: 'B 点を設定',
                          ),
                    style: const TextStyle(
                      fontFeatures: LekisText.tabularFigures,
                    ),
                  ),
                  onPressed: canSetB
                      ? () => actions.setAbLoop(
                          abLoopAMs,
                          ref.read(positionProvider),
                        )
                      : null,
                );
              },
            ),
            if (abLoopAMs != null || abLoopBMs != null)
              TextButton.icon(
                icon: const Icon(Icons.close_rounded, size: 18),
                label: Text(
                  l10n.pick(
                    '清除 A-B',
                    'Clear A-B',
                    zhTw: '清除 A-B',
                    ja: 'A-B をクリア',
                  ),
                ),
                onPressed: () => actions.setAbLoop(null, null),
              ),
          ],
        ),
      ],
    );
  }
}

class _EpisodeChaptersList extends ConsumerWidget {
  const _EpisodeChaptersList({required this.chapters, required this.fmtMs});

  final List<podcast_api.PodcastChapterDto> chapters;
  final String Function(int ms) fmtMs;

  int _activeChapterIndex(int positionMs) {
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
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    final actions = ref.read(playerActionsProvider);
    final activeIdx = ref.watch(positionProvider.select(_activeChapterIndex));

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
              fmtMs(chapters[i].startMs.toInt()),
              style: theme.textTheme.labelMedium?.copyWith(
                color: i == activeIdx ? colors.accent : colors.onSurfaceVariant,
                fontFeatures: LekisText.tabularFigures,
              ),
            ),
            title: Text(
              chapters[i].title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: i == activeIdx
                  ? TextStyle(color: colors.accent, fontWeight: FontWeight.w600)
                  : null,
            ),
            trailing: i == activeIdx
                ? Icon(Icons.graphic_eq_rounded, size: 16, color: colors.accent)
                : null,
            onTap: () {
              actions.seek(chapters[i].startMs.toInt());
              Navigator.of(context).pop();
            },
          ),
      ],
    );
  }
}
