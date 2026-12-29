// DIS-06: listening statistics / year in review.
//
// The page intentionally uses only aggregate data from the core: a 100k-track
// library must not stream every play event into Dart.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/features/library/album_detail_page.dart';
import 'package:lekis/src/features/library/artist_detail_page.dart';
import 'package:lekis/src/features/library/library_providers.dart'
    show artistIdForNameProvider;
import 'package:lekis/src/features/library/widgets/empty_state.dart';
import 'package:lekis/src/features/library/widgets/page_gutter.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/settings/widgets/settings_widgets.dart';
import 'package:lekis/src/features/sources/common.dart';
import 'package:lekis/src/features/stats/listening_stats_providers.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/platform/ui_profile.dart';
import 'package:lekis/src/bridge/core_api.dart' as core;
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:lekis/src/widgets/skeleton.dart';
import 'package:material_ui/material_ui.dart';

class ListeningStatsPage extends ConsumerStatefulWidget {
  const ListeningStatsPage({super.key});

  @override
  ConsumerState<ListeningStatsPage> createState() => _ListeningStatsPageState();
}

class _ListeningStatsPageState extends ConsumerState<ListeningStatsPage> {
  int? _year;

  @override
  Widget build(BuildContext context) {
    final years = ref.watch(listeningYearsProvider);
    final summary = ref.watch(listeningSummaryProvider(_year));
    final theme = Theme.of(context);
    final colors = context.lekisColors;

    return SettingsScaffold(
      title: context.l10n.arb.statsListeningStats,
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(listeningYearsProvider);
          ref.invalidate(listeningSummaryProvider(_year));
          await ref.read(listeningSummaryProvider(_year).future);
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            pageGutterOf(context),
            LekisSpacing.sm,
            pageGutterOf(context),
            scrollEndPadding(context),
          ),
          children: [
            Align(
              alignment: AlignmentDirectional.topStart,
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: featureMaxContentWidth,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            context.l10n.arb.statsTimeRange,
                            style: theme.textTheme.bodyLarge,
                          ),
                        ),
                        years.when(
                          data: (items) => Flexible(
                            child: SettingsSelectField<int?>(
                              title: context.l10n.arb.statsTimeRange,
                              icon: Icons.calendar_month_outlined,
                              value: _year,
                              choices: [
                                SettingsChoice(
                                  null,
                                  context.l10n.arb.statsAllTime,
                                ),
                                for (final y in items)
                                  SettingsChoice(
                                    y,
                                    context.l10n.arb.statstext(y),
                                  ),
                              ],
                              onChanged: (year) => setState(() => _year = year),
                            ),
                          ),
                          loading: () => const SizedBox.shrink(),
                          error: (_, _) => TextButton.icon(
                            key: const ValueKey('stats.years-error-retry'),
                            onPressed: () =>
                                ref.invalidate(listeningYearsProvider),
                            icon: const Icon(Icons.refresh_rounded, size: 18),
                            label: Text(
                              context.l10n.pick(
                                '年份加载失败，重试',
                                'Failed to load years · Retry',
                                zhTw: '年份載入失敗，重試',
                                ja: '年の読み込みに失敗・再試行',
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: LekisSpacing.sm),
                    Text(
                      context.l10n.pick(
                        '统计来自本机播放记录；只在本地保存，不包含歌词或文件内容。',
                        'Based on local playback history; stored only on this device without lyrics or file contents.',
                        zhTw: '統計來自本機播放記錄；僅在本機保存，不包含歌詞或檔案內容。',
                        ja: 'ローカル再生履歴に基づく統計です。端末内のみに保存され、歌詞や音声ファイル内容は含みません。',
                      ),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: LekisSpacing.lg),
                    summary.whenSkeleton(
                      skeleton: const _StatsSkeleton(),
                      error: (e, _) => Card(
                        child: ListTile(
                          leading: const Icon(Icons.error_outline),
                          title: Text(
                            context.l10n.pick(
                              '读取听歌统计失败',
                              'Failed to load listening stats',
                              zhTw: '讀取聆聽統計失敗',
                              ja: '再生統計の読み込みに失敗しました',
                            ),
                          ),
                          subtitle: Text(describeCoreErrorDetail(e)),
                          trailing: TextButton.icon(
                            onPressed: () {
                              ref.invalidate(listeningYearsProvider);
                              ref.invalidate(listeningSummaryProvider(_year));
                            },
                            icon: const Icon(Icons.refresh_rounded, size: 18),
                            label: Text(
                              context.l10n.pick(
                                '重试',
                                'Retry',
                                zhTw: '重試',
                                ja: '再試行',
                              ),
                            ),
                          ),
                        ),
                      ),
                      data: (data) => data.totalPlays == BigInt.zero
                          ? const _EmptyStats()
                          : _StatsBody(summary: data),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Loading layout of [_StatsBody]: totals card, two bar charts, top list.
class _StatsSkeleton extends StatelessWidget {
  const _StatsSkeleton();

  @override
  Widget build(BuildContext context) {
    final card = UiProfile.current.isDesktop ? LekisRadius.sm : LekisRadius.md;
    Widget title(double width) => Padding(
      padding: const EdgeInsets.only(bottom: LekisSpacing.sm),
      child: LekisSkeleton.line(width: width, height: LekisSpacing.lg),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LekisSkeleton(height: 132, radius: card),
        const SizedBox(height: LekisSpacing.lg),
        title(72),
        LekisSkeleton(height: 144, radius: card),
        const SizedBox(height: LekisSpacing.lg),
        title(112),
        LekisSkeleton(height: 144, radius: card),
        const SizedBox(height: LekisSpacing.lg),
        title(96),
        for (var i = 0; i < 5; i++)
          SkeletonListTile(index: i, leadingSize: 40, circle: true),
      ],
    );
  }
}

class _EmptyStats extends StatelessWidget {
  const _EmptyStats();

  @override
  Widget build(BuildContext context) {
    return LekisEmptyState(
      mascot: LekisMascotPose.sitting,
      mascotSize: 112,
      title: context.l10n.arb.statsNoListeningHistoryYet,
      message: context.l10n.arb.statsPlayAFewTracksTo,
    );
  }
}

class _StatsBody extends ConsumerWidget {
  const _StatsBody({required this.summary});

  final ListeningSummaryDto summary;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final hours = summary.totalPlayedMs.toDouble() / 3600000;
    final boxRadius = UiProfile.current.isDesktop
        ? LekisRadius.sm
        : LekisRadius.md;
    const tabular = TextStyle(fontFeatures: LekisText.tabularFigures);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: double.infinity,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: context.lekisColors.surfaceVariant,
              borderRadius: BorderRadius.circular(boxRadius),
            ),
            child: Padding(
              padding: const EdgeInsets.all(LekisSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.l10n.arb.statsTotalTime,
                    style: theme.textTheme.bodyMedium,
                  ),
                  const SizedBox(height: LekisSpacing.xs),
                  Text(
                    _formatHours(hours),
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontFeatures: LekisText.tabularFigures,
                    ),
                  ),
                  const SizedBox(height: LekisSpacing.lg),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final minWidth = MediaQuery.textScalerOf(context)
                          .scale(72);
                      final columns = constraints.maxWidth >= 4 * minWidth
                          ? 4
                          : constraints.maxWidth >= 2 * minWidth
                          ? 2
                          : 1;
                      return Wrap(
                        runSpacing: LekisSpacing.md,
                        children: [
                          for (final (value, label) in [
                            (summary.totalPlays, context.l10n.arb.statsPlays),
                            (
                              summary.uniqueArtists,
                              context.l10n.arb.enrichTagArtists,
                            ),
                            (
                              summary.uniqueAlbums,
                              context.l10n.arb.libraryAlbums,
                            ),
                            (
                              summary.uniqueTracks,
                              context.l10n.arb.statsTracks,
                            ),
                          ])
                            SizedBox(
                              width: constraints.maxWidth / columns,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '$value',
                                    style: theme.textTheme.titleMedium
                                        ?.copyWith(
                                          fontFeatures:
                                              LekisText.tabularFigures,
                                        ),
                                  ),
                                  Text(label, style: theme.textTheme.bodySmall),
                                ],
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: LekisSpacing.lg),
        Text(
          context.l10n.arb.statsMonthlyListening,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: LekisSpacing.sm),
        _BucketBars(
          buckets: summary.months,
          labelFor: (i) => context.l10n.pick(
            '${i + 1}月',
            const [
              'Jan',
              'Feb',
              'Mar',
              'Apr',
              'May',
              'Jun',
              'Jul',
              'Aug',
              'Sep',
              'Oct',
              'Nov',
              'Dec',
            ][i],
            zhTw: '${i + 1}月',
            ja: '${i + 1}月',
          ),
          everyLabel: 2,
        ),
        const SizedBox(height: LekisSpacing.lg),
        Text(
          context.l10n.arb.statsListeningByHour,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: LekisSpacing.sm),
        _BucketBars(
          buckets: summary.hours,
          labelFor: (i) => '$i',
          everyLabel: 4,
        ),
        const SizedBox(height: LekisSpacing.lg),
        if (summary.topArtists.isNotEmpty) ...[
          Text(
            context.l10n.arb.statsTopArtists,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: LekisSpacing.sm),
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (final (i, a) in summary.topArtists.indexed)
                  ListTile(
                    leading: _Rank(index: i + 1),
                    title: Text(
                      a.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      '${context.l10n.arb.statsPlays2(a.plays)} · ${_formatHours(a.playedMs.toDouble() / 3600000)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: tabular,
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => _openArtist(context, ref, a.artist),
                  ),
              ],
            ),
          ),
          const SizedBox(height: LekisSpacing.lg),
        ],
        if (summary.topAlbums.isNotEmpty) ...[
          Text(
            context.l10n.arb.statsTopAlbums,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: LekisSpacing.sm),
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (final (i, a) in summary.topAlbums.indexed)
                  ListTile(
                    leading: _Rank(index: i + 1),
                    title: Text(
                      a.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      '${a.artist.isEmpty ? context.l10n.unknownArtist : a.artist} · ${context.l10n.arb.statsPlays2(a.plays)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: tabular,
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => _openAlbum(context, a),
                  ),
              ],
            ),
          ),
          const SizedBox(height: LekisSpacing.lg),
        ],
        if (summary.topTracks.isNotEmpty) ...[
          Row(
            children: [
              Expanded(
                child: Text(
                  context.l10n.arb.statsTopTracks,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              IconButton(
                tooltip: context.l10n.arb.homePlayAll,
                onPressed: () => _playAll(context, ref),
                icon: const Icon(Icons.play_arrow_rounded),
              ),
              IconButton(
                tooltip: context.l10n.arb.playlistShufflePlay,
                onPressed: () => _playAll(context, ref, shuffle: true),
                icon: const Icon(Icons.shuffle_rounded),
              ),
            ],
          ),
          const SizedBox(height: LekisSpacing.sm),
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (final (i, item) in summary.topTracks.indexed)
                  ListTile(
                    leading: _Rank(index: i + 1),
                    title: Text(
                      item.track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      '${item.track.artistLine.isEmpty ? context.l10n.unknownArtist : item.track.artistLine} · ${item.track.albumTitle ?? context.l10n.arb.statsUncategorized}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: Text(
                      context.l10n.arb.statsPlays2(item.plays),
                      style: tabular,
                    ),
                    onTap: () => _playFrom(context, ref, i),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Future<void> _openArtist(
    BuildContext context,
    WidgetRef ref,
    String name,
  ) async {
    try {
      final id = await ref.read(artistIdForNameProvider(name).future);
      if (!context.mounted) return;
      if (id == null) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(context.l10n.arb.downloadsArtistNotFoundInLibrary),
            ),
          );
        return;
      }
      await Navigator.of(context).push(ArtistDetailPage.route(id));
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              context.l10n.arb.playerFailedToOpenArtist(
                describeCoreErrorDetail(e),
              ),
            ),
          ),
        );
    }
  }

  Future<void> _openAlbum(BuildContext context, AlbumListeningDto album) async {
    try {
      final results = await core.search(text: album.title, limit: 20);
      AlbumDto? match;
      for (final candidate in results.albums) {
        if (candidate.title.toLowerCase() != album.title.toLowerCase()) {
          continue;
        }
        if (album.artist.isNotEmpty &&
            !candidate.artistLine.toLowerCase().contains(
              album.artist.toLowerCase(),
            )) {
          continue;
        }
        match = candidate;
        break;
      }
      if (!context.mounted) return;
      if (match == null) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(context.l10n.arb.statsAlbumNotFoundInLibrary),
            ),
          );
        return;
      }
      await Navigator.of(context).push(AlbumDetailPage.route(match.id.toInt()));
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              context.l10n.arb.playerFailedToOpenAlbum(
                describeCoreErrorDetail(e),
              ),
            ),
          ),
        );
    }
  }

  void _playAll(BuildContext context, WidgetRef ref, {bool shuffle = false}) {
    final tracks = summary.topTracks
        .map((item) => item.track)
        .toList(growable: false);
    if (tracks.isEmpty) return;
    ref.read(playerActionsProvider).playRows(tracks, shuffle: shuffle);
    Navigator.of(context).pop();
  }

  void _playFrom(BuildContext context, WidgetRef ref, int index) {
    final tracks = summary.topTracks.map((e) => e.track).toList();
    ref.read(playerActionsProvider).playRows(tracks, start: index);
    Navigator.of(context).pop();
  }
}

class _Rank extends StatelessWidget {
  const _Rank({required this.index});

  final int index;

  @override
  Widget build(BuildContext context) {
    final color = context.lekisColors.moon;
    return SizedBox(
      width: 28,
      child: Text(
        '$index',
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.titleMedium
            ?.copyWith(color: color, fontFeatures: LekisText.tabularFigures),
      ),
    );
  }
}

class _BucketBars extends StatelessWidget {
  const _BucketBars({
    required this.buckets,
    required this.labelFor,
    required this.everyLabel,
  });

  final List<ListeningBucketDto> buckets;
  final String Function(int index) labelFor;
  final int everyLabel;

  @override
  Widget build(BuildContext context) {
    final maxMs = buckets.fold<double>(
      0,
      (m, b) => b.playedMs.toDouble() > m ? b.playedMs.toDouble() : m,
    );
    final color = context.lekisColors.moon;
    final tickStyle = Theme.of(context).textTheme.labelSmall?.copyWith(
      color: context.lekisColors.onSurfaceVariant,
      fontFeatures: LekisText.tabularFigures,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: LekisSpacing.sm),
      child: Column(
        children: [
          SizedBox(
            height: 112,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (final (i, bucket) in buckets.indexed)
                  Expanded(
                    child: Tooltip(
                      message:
                          '${labelFor(i)} · ${context.l10n.arb.statsPlays2(bucket.plays)} · ${_formatHours(bucket.playedMs.toDouble() / 3600000)}',
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: LekisSpacing.xxs,
                        ),
                        child: Align(
                          alignment: Alignment.bottomCenter,
                          child: FractionallySizedBox(
                            heightFactor: maxMs == 0
                                ? 0
                                : bucket.playedMs.toDouble() / maxMs,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: color,
                                borderRadius: const BorderRadius.vertical(
                                  top: Radius.circular(LekisRadius.xs),
                                ),
                              ),
                              child: const SizedBox.expand(),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const Divider(height: 1),
          const SizedBox(height: LekisSpacing.xs),
          Row(
            children: [
              for (var i = 0; i < buckets.length; i += everyLabel)
                Expanded(
                  flex: (buckets.length - i).clamp(1, everyLabel),
                  child: Text(labelFor(i), style: tickStyle),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

String _formatHours(double hours) {
  final total = (hours * 60).round();
  if (total < 60) return L10n.arb.statsM(total);
  final whole = total ~/ 60;
  final minutes = total % 60;
  return minutes == 0
      ? L10n.arb.statsH(whole)
      : L10n.arb.statsHM(whole, minutes);
}
