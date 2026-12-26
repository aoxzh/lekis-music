// 播放工具面板：倍速（WSOLA 变速不变调）、变调（半音偏移）、跳过静音、A-B 复读与播客章节跳转。

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/bridge/core_api.dart' as core;
import 'package:lekis/src/features/now_playing/vocal_reduction_provider.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/rust/api/podcast.dart' as podcast_api;
import 'package:lekis/src/theme/theme.dart';
import 'package:lekis/src/widgets/adaptive_panel.dart';
import 'package:lekis/src/widgets/lekis_glass_controls.dart';
import 'package:lekis/src/widgets/lekis_slider.dart';
import 'package:material_ui/material_ui.dart';

const String _kPitchSemitonesSettingKey = 'playback.pitch_semitones';

/// 变调半音偏移状态（`-12.0..=+12.0`，默认 `0.0`，持久化至核心设置并实时下发到播放引擎）。
final pitchSemitonesProvider = NotifierProvider<PitchSemitonesNotifier, double>(
  PitchSemitonesNotifier.new,
);

class PitchSemitonesNotifier extends Notifier<double> {
  bool _loaded = false;

  @override
  double build() {
    if (!_loaded) {
      _loaded = true;
      unawaited(_restore());
    }
    return 0.0;
  }

  Future<void> _restore() async {
    try {
      final raw = await core.getSetting(key: _kPitchSemitonesSettingKey);
      if (raw == null || raw.isEmpty) return;
      final parsed = double.tryParse(raw.trim());
      if (parsed == null || !parsed.isFinite) return;
      final clamped = parsed.clamp(-12.0, 12.0);
      state = clamped;
      core.setPitchSemitones(semitones: clamped);
    } catch (_) {}
  }

  void setSemitones(double value, {bool persist = true}) {
    final clamped = (value.isFinite ? value : 0.0).clamp(-12.0, 12.0);
    final snapped = (clamped * 2).round() / 2.0;
    state = snapped;
    try {
      core.setPitchSemitones(semitones: snapped);
    } catch (_) {}
    if (persist) {
      unawaited(_persist(snapped));
    }
  }

  Future<void> _persist(double value) async {
    try {
      await core.setSetting(
        key: _kPitchSemitonesSettingKey,
        value: value.toStringAsFixed(1),
      );
    } catch (_) {}
  }
}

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
        const _PitchControlSection(),
        const SizedBox(height: LekisSpacing.md),
        const _SingModeSection(),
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

class _PitchControlSection extends ConsumerWidget {
  const _PitchControlSection();

  String _fmtSemitones(double st) {
    final sign = st > 0.05 ? '+' : '';
    final whole = st.roundToDouble() == st;
    final numStr = whole ? st.round().toString() : st.toStringAsFixed(1);
    return '$sign$numStr st';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final semitones = ref.watch(pitchSemitonesProvider);
    final notifier = ref.read(pitchSemitonesProvider.notifier);
    final changed = semitones.abs() > 0.05;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                l10n.pick(
                  '音高变调（${_fmtSemitones(semitones)}）',
                  'Pitch shift (${_fmtSemitones(semitones)})',
                  zhTw: '音高變調（${_fmtSemitones(semitones)}）',
                  ja: 'ピッチシフト（${_fmtSemitones(semitones)}）',
                ),
                style: theme.textTheme.labelLarge,
              ),
            ),
            if (changed)
              TextButton(
                key: const ValueKey('playback-tools.pitch-reset'),
                onPressed: () => notifier.setSemitones(0.0),
                child: Text(
                  l10n.pick('重置原调', 'Reset 0 st', zhTw: '重設原調', ja: '原音に戻す'),
                ),
              ),
          ],
        ),
        Row(
          children: [
            IconButton(
              key: const ValueKey('playback-tools.pitch-down'),
              tooltip: l10n.pick(
                '降 1 个半音',
                'Lower 1 semitone',
                zhTw: '降 1 個半音',
                ja: '半音下げる',
              ),
              icon: const Icon(Icons.remove_rounded, size: 18),
              onPressed: semitones <= -12.0
                  ? null
                  : () => notifier.setSemitones(semitones - 1.0),
            ),
            Expanded(
              child: LekisSlider(
                key: const ValueKey('playback-tools.pitch-slider'),
                semanticLabel: l10n.pick(
                  '音高变调半音数',
                  'Pitch shift semitones',
                  zhTw: '音高變調半音數',
                  ja: 'ピッチシフト半音',
                ),
                value: semitones.clamp(-12.0, 12.0),
                min: -12.0,
                max: 12.0,
                divisions: 48,
                label: _fmtSemitones(semitones),
                onChanged: (v) => notifier.setSemitones(v, persist: false),
                onChangeEnd: (v) => notifier.setSemitones(v, persist: true),
              ),
            ),
            IconButton(
              key: const ValueKey('playback-tools.pitch-up'),
              tooltip: l10n.pick(
                '升 1 个半音',
                'Raise 1 semitone',
                zhTw: '升 1 個半音',
                ja: '半音上げる',
              ),
              icon: const Icon(Icons.add_rounded, size: 18),
              onPressed: semitones >= 12.0
                  ? null
                  : () => notifier.setSemitones(semitones + 1.0),
            ),
          ],
        ),
      ],
    );
  }
}

class _SingModeSection extends ConsumerWidget {
  const _SingModeSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final arb = context.l10n.arb;
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    final amount = ref.watch(vocalReductionProvider);
    final notifier = ref.read(vocalReductionProvider.notifier);
    final active = amount > VocalReductionNotifier.activeThreshold;
    final pct = (amount.clamp(0.0, 1.0) * 100).round();
    final signalPath = ref.read(playerActionsProvider).signalPath();
    final isExclusiveBypass =
        signalPath != null &&
        (signalPath.isBitPerfect || signalPath.outputMode == 'exclusive');

    return Column(
      key: const ValueKey('playback-tools.sing-section'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              active ? Icons.mic_off_rounded : Icons.mic_none_rounded,
              size: 18,
              color: active ? colors.accent : colors.onSurfaceVariant,
            ),
            const SizedBox(width: LekisSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    arb.nowPlayingSingMode,
                    style: theme.textTheme.labelLarge,
                  ),
                  Text(
                    '${arb.nowPlayingVocalLevel} · $pct%',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontFeatures: LekisText.tabularFigures,
                    ),
                  ),
                ],
              ),
            ),
            LekisSwitch(
              key: const ValueKey('playback-tools.sing-switch'),
              semanticLabel: arb.nowPlayingSingMode,
              value: active,
              onChanged: (enabled) => notifier.setAmount(
                enabled ? VocalReductionNotifier.defaultActiveAmount : 0.0,
              ),
            ),
          ],
        ),
        const SizedBox(height: LekisSpacing.xs),
        Row(
          children: [
            Text(
              arb.nowPlayingVocalOff,
              style: theme.textTheme.labelSmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: LekisSpacing.xs,
                ),
                child: LekisSlider(
                  key: const ValueKey('playback-tools.sing-slider'),
                  semanticLabel: arb.nowPlayingVocalLevel,
                  value: amount.clamp(0.0, 1.0),
                  min: 0.0,
                  max: 1.0,
                  divisions: 100,
                  label: '$pct%',
                  onChanged: notifier.setAmount,
                ),
              ),
            ),
            Text(
              arb.nowPlayingVocalMax,
              style: theme.textTheme.labelSmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
        if (isExclusiveBypass) ...[
          const SizedBox(height: LekisSpacing.xs),
          Container(
            key: const ValueKey('playback-tools.sing-exclusive-hint'),
            padding: const EdgeInsets.symmetric(
              horizontal: LekisSpacing.md,
              vertical: LekisSpacing.sm,
            ),
            decoration: BoxDecoration(
              color: colors.surfaceVariant.withValues(alpha: 0.7),
              borderRadius: BorderRadius.circular(LekisRadius.sm),
              border: Border.all(color: colors.outline.withValues(alpha: 0.5)),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.info_outline_rounded,
                  size: 16,
                  color: colors.onSurfaceVariant,
                ),
                const SizedBox(width: LekisSpacing.sm),
                Expanded(
                  child: Text(
                    arb.nowPlayingVocalExclusiveBypassHint,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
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
