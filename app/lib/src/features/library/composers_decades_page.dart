// 作曲家与年代浏览页（LIB-02 / LIB-06）。

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/bridge/core_api.dart' as core;
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/library/library_providers.dart';
import 'package:lekis/src/features/library/widgets/empty_state.dart';
import 'package:lekis/src/features/library/widgets/page_gutter.dart';
import 'package:lekis/src/features/library/widgets/track_tile.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

/// 作曲家与年代双标签浏览页。
class ComposersDecadesPage extends ConsumerStatefulWidget {
  const ComposersDecadesPage({super.key, this.initialTab = 0});

  final int initialTab;

  static Route<void> route({int initialTab = 0}) => MaterialPageRoute<void>(
    builder: (_) => ComposersDecadesPage(initialTab: initialTab),
  );

  @override
  ConsumerState<ComposersDecadesPage> createState() =>
      _ComposersDecadesPageState();
}

class _ComposersDecadesPageState extends ConsumerState<ComposersDecadesPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(
    length: 2,
    initialIndex: widget.initialTab,
    vsync: this,
  );

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.pick('作曲家与年代', 'Composers & Decades')),
        bottom: TabBar(
          controller: _tabs,
          tabs: [
            Tab(text: l10n.pick('作曲家', 'Composers')),
            Tab(text: l10n.pick('年代', 'Decades')),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabs,
        children: const [_ComposersTab(), _DecadesTab()],
      ),
    );
  }
}

class _ComposersTab extends ConsumerWidget {
  const _ComposersTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(composersProvider);
    final gutter = pageGutterOf(context);
    final l10n = context.l10n;
    return async.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => LoadErrorView(
        error: e,
        onRetry: () => ref.invalidate(composersProvider),
      ),
      data: (items) {
        if (items.isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(LekisSpacing.xl),
              child: Text(
                l10n.pick(
                  '曲库中暂无带作曲家（Composer）标签的曲目',
                  'No tracks with Composer metadata in your library yet',
                ),
                textAlign: TextAlign.center,
              ),
            ),
          );
        }
        return ListView.builder(
          padding: EdgeInsets.fromLTRB(
            gutter - LekisSpacing.sm,
            LekisSpacing.sm,
            gutter - LekisSpacing.sm,
            scrollEndPadding(context),
          ),
          itemCount: items.length,
          itemBuilder: (context, i) {
            final item = items[i];
            return ListTile(
              leading: CircleAvatar(
                backgroundColor: context.lekisColors.accentSoft,
                child: Icon(
                  Icons.music_note_rounded,
                  color: context.lekisColors.accent,
                ),
              ),
              title: Text(
                item.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                l10n.pick('${item.trackCount} 首曲目', '${item.trackCount} tracks'),
              ),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => Navigator.of(context).push(
                _FilteredTracksPage.route(
                  title: item.name,
                  loader: () => core.listComposerTracks(
                    composer: item.name,
                    offset: 0,
                    limit: 500,
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _DecadesTab extends ConsumerWidget {
  const _DecadesTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(decadesProvider);
    final gutter = pageGutterOf(context);
    final l10n = context.l10n;
    return async.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => LoadErrorView(
        error: e,
        onRetry: () => ref.invalidate(decadesProvider),
      ),
      data: (items) {
        if (items.isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(LekisSpacing.xl),
              child: Text(
                l10n.pick(
                  '曲库中暂无带年份标签的曲目',
                  'No tracks with Year metadata in your library yet',
                ),
                textAlign: TextAlign.center,
              ),
            ),
          );
        }
        return GridView.builder(
          padding: EdgeInsets.fromLTRB(
            gutter,
            LekisSpacing.md,
            gutter,
            scrollEndPadding(context),
          ),
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 200,
            mainAxisSpacing: LekisSpacing.md,
            crossAxisSpacing: LekisSpacing.md,
            childAspectRatio: 1.5,
          ),
          itemCount: items.length,
          itemBuilder: (context, i) {
            final item = items[i];
            final label = '${item.decade}s';
            return Card(
              elevation: 0,
              color: context.lekisColors.surfaceVariant.withValues(alpha: 0.45),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(LekisRadius.md),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => Navigator.of(context).push(
                  _FilteredTracksPage.route(
                    title: label,
                    loader: () => core.listDecadeTracks(
                      decadeStart: item.decade,
                      offset: 0,
                      limit: 500,
                    ),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(LekisSpacing.md),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        label,
                        style: Theme.of(context).textTheme.headlineSmall
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      Text(
                        l10n.pick(
                          '${item.trackCount} 首曲目',
                          '${item.trackCount} tracks',
                        ),
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: context.lekisColors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _FilteredTracksPage extends ConsumerStatefulWidget {
  const _FilteredTracksPage({required this.title, required this.loader});

  final String title;
  final Future<List<TrackRowDto>> Function() loader;

  static Route<void> route({
    required String title,
    required Future<List<TrackRowDto>> Function() loader,
  }) => MaterialPageRoute<void>(
    builder: (_) => _FilteredTracksPage(title: title, loader: loader),
  );

  @override
  ConsumerState<_FilteredTracksPage> createState() =>
      _FilteredTracksPageState();
}

class _FilteredTracksPageState extends ConsumerState<_FilteredTracksPage> {
  late Future<List<TrackRowDto>> _future = widget.loader();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final gutter = pageGutterOf(context);
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: FutureBuilder<List<TrackRowDto>>(
        future: _future,
        builder: (context, snap) {
          if (snap.hasError) {
            return LoadErrorView(
              error: snap.error!,
              onRetry: () => setState(() => _future = widget.loader()),
            );
          }
          final rows = snap.data;
          if (rows == null) {
            return const Center(child: CircularProgressIndicator());
          }
          if (rows.isEmpty) return const LibraryEmptyState();
          final actions = ref.read(playerActionsProvider);
          return ListView.builder(
            padding: EdgeInsets.fromLTRB(
              gutter - LekisSpacing.sm,
              LekisSpacing.sm,
              gutter - LekisSpacing.sm,
              scrollEndPadding(context),
            ),
            itemCount: rows.length + 1,
            itemBuilder: (context, index) {
              if (index == 0) {
                return Padding(
                  padding: const EdgeInsets.fromLTRB(
                    LekisSpacing.sm,
                    0,
                    LekisSpacing.sm,
                    LekisSpacing.md,
                  ),
                  child: Wrap(
                    spacing: LekisSpacing.sm,
                    children: [
                      FilledButton.icon(
                        onPressed: () => actions.playRows(rows),
                        icon: const Icon(Icons.play_arrow_rounded),
                        label: Text(l10n.pick('播放全部', 'Play all')),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => actions.playRows(rows, shuffle: true),
                        icon: const Icon(Icons.shuffle_rounded),
                        label: Text(l10n.pick('随机播放', 'Shuffle')),
                      ),
                    ],
                  ),
                );
              }
              return TrackTile(
                track: rows[index - 1],
                onTap: () => actions.playRows(rows, start: index - 1),
              );
            },
          );
        },
      ),
    );
  }
}
