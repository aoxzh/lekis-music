import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/features/downloads/download_status.dart';
import 'package:lekis/src/features/library/album_detail_page.dart'
    show PlayShuffleButtons;
import 'package:lekis/src/features/library/library_providers.dart';
import 'package:lekis/src/features/library/widgets/empty_state.dart';
import 'package:lekis/src/features/library/widgets/page_gutter.dart';
import 'package:lekis/src/features/library/widgets/paged_track_list.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/bridge/core_api.dart' as core;
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/shell/nav_icon.dart' show lekisReduceMotion;
import 'package:lekis/src/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

/// Maximum card width before adding another column in the genre cards grid.
const double _genreCardMaxExtent = 236;

/// Responsive column count for [GenreList] inside [width] logical pixels.
int genreGridColumns(double width) {
  if (!width.isFinite || width <= 0) return 2;
  const spacing = LekisSpacing.md;
  return (((width + spacing) / (_genreCardMaxExtent + spacing)).ceil()).clamp(
    2,
    6,
  );
}

/// Responsive card height for [GenreCard] grids, scaled with system text size.
double genreCardHeight(BuildContext context) {
  final theme = Theme.of(context);
  final scaler = MediaQuery.textScalerOf(context);
  final titleLine =
      scaler.scale(theme.textTheme.titleMedium?.fontSize ?? 16) * 1.2;
  final countLine =
      scaler.scale(theme.textTheme.labelSmall?.fontSize ?? 11) * 1.35;
  return math.max(
    118.0,
    LekisSpacing.md * 2 +
        28 +
        10 +
        titleLine * 2 +
        LekisSpacing.xxs +
        countLine,
  );
}

/// Curated visual style (gradient pair + semantic icon) for a genre card.
@immutable
class GenreCardStyle {
  const GenreCardStyle({
    required this.start,
    required this.end,
    required this.icon,
  });

  final Color start;
  final Color end;
  final IconData icon;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GenreCardStyle &&
          start == other.start &&
          end == other.end &&
          icon == other.icon;

  @override
  int get hashCode => Object.hash(start, end, icon);
}

const List<({Color start, Color end})> _genrePalettes = [
  // Ember crimson (Rock / Metal)
  (start: Color(0xFFA92746), end: Color(0xFF5D132A)),
  // Velvet rose (Pop)
  (start: Color(0xFFC2366D), end: Color(0xFF6B1B4B)),
  // Deep aurora cyan (Electronic)
  (start: Color(0xFF15768E), end: Color(0xFF143563)),
  // Ultraviolet indigo (Hip-Hop / R&B)
  (start: Color(0xFF6435A8), end: Color(0xFF2D195E)),
  // Midnight amber (Jazz / Blues)
  (start: Color(0xFFA66321), end: Color(0xFF472515)),
  // Antique bronze (Classical)
  (start: Color(0xFF8C5B2B), end: Color(0xFF3E261B)),
  // Forest jade (Folk / Acoustic)
  (start: Color(0xFF21755B), end: Color(0xFF123B35)),
  // Cobalt cinema (Soundtrack / OST / Anime)
  (start: Color(0xFF25599C), end: Color(0xFF162757)),
  // Quiet teal (Ambient / Lo-Fi / Chill)
  (start: Color(0xFF1F7A78), end: Color(0xFF163D4A)),
  // Plum coral (Vocal / Opera)
  (start: Color(0xFFA33E5F), end: Color(0xFF4C1C3C)),
  // Terracotta dusk (World / Traditional)
  (start: Color(0xFFB04F2F), end: Color(0xFF542219)),
  // Royal magenta (Dance / Disco)
  (start: Color(0xFF9E2B86), end: Color(0xFF451654)),
];

/// Stable FNV-1a hash so the same genre always gets the same palette across runs.
int _stableGenreHash(String input) {
  var hash = 0x811c9dc5;
  for (final unit in input.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0x7fffffff;
  }
  return hash;
}

bool _matchesAny(String normalized, List<String> keywords) {
  for (final k in keywords) {
    if (normalized.contains(k)) return true;
  }
  return false;
}

/// Deterministically resolves a curated palette + icon for [genreName].
GenreCardStyle genreCardStyleFor(String genreName) {
  final normalized = genreName.trim().toLowerCase();
  if (_matchesAny(normalized, const [
    'rock',
    'metal',
    'punk',
    'grunge',
    'indie',
    'alt',
    '摇滚',
    '搖滾',
    '金属',
    '金屬',
    '朋克',
    'ロック',
    'メタル',
  ])) {
    final p = _genrePalettes[0];
    return GenreCardStyle(
      start: p.start,
      end: p.end,
      icon: Icons.electric_bolt_rounded,
    );
  }
  if (_matchesAny(normalized, const [
    'pop',
    'mandopop',
    'cantopop',
    '流行',
    '华语',
    '華語',
    '粤语',
    '粵語',
    'ポップ',
  ])) {
    final p = _genrePalettes[1];
    return GenreCardStyle(
      start: p.start,
      end: p.end,
      icon: Icons.auto_awesome_rounded,
    );
  }
  if (_matchesAny(normalized, const [
    'electronic',
    'edm',
    'house',
    'techno',
    'trance',
    'synth',
    'dubstep',
    'drum',
    '电子',
    '電子',
    '电音',
    '電音',
    'エレクトロ',
  ])) {
    final p = _genrePalettes[2];
    return GenreCardStyle(
      start: p.start,
      end: p.end,
      icon: Icons.graphic_eq_rounded,
    );
  }
  if (_matchesAny(normalized, const [
    'hip',
    'rap',
    'trap',
    'r&b',
    'rnb',
    'funk',
    '嘻哈',
    '说唱',
    '說唱',
    '节奏布鲁斯',
    'ヒップホップ',
  ])) {
    final p = _genrePalettes[3];
    return GenreCardStyle(
      start: p.start,
      end: p.end,
      icon: Icons.headphones_rounded,
    );
  }
  if (_matchesAny(normalized, const [
    'jazz',
    'blues',
    'soul',
    'swing',
    'bossa',
    '爵士',
    '蓝调',
    '藍調',
    '灵魂',
    '靈魂',
    'ジャズ',
    'ブルース',
  ])) {
    final p = _genrePalettes[4];
    return GenreCardStyle(
      start: p.start,
      end: p.end,
      icon: Icons.nightlight_round,
    );
  }
  if (_matchesAny(normalized, const [
    'classical',
    'orchestra',
    'symphony',
    'piano',
    'baroque',
    'chamber',
    'violin',
    'instrumental',
    '古典',
    '交响',
    '交響',
    '钢琴',
    '鋼琴',
    '纯音乐',
    '純音樂',
    'クラシック',
  ])) {
    final p = _genrePalettes[5];
    return GenreCardStyle(
      start: p.start,
      end: p.end,
      icon: Icons.piano_rounded,
    );
  }
  if (_matchesAny(normalized, const [
    'folk',
    'acoustic',
    'country',
    'ballad',
    'singer',
    '民谣',
    '民謠',
    '乡村',
    '鄉村',
    'フォーク',
    'カントリー',
  ])) {
    final p = _genrePalettes[6];
    return GenreCardStyle(start: p.start, end: p.end, icon: Icons.park_rounded);
  }
  if (_matchesAny(normalized, const [
    'game',
    'vgm',
    'chiptune',
    '游戏',
    '遊戲',
    'ゲーム',
  ])) {
    final p = _genrePalettes[7];
    return GenreCardStyle(
      start: p.start,
      end: p.end,
      icon: Icons.sports_esports_rounded,
    );
  }
  if (_matchesAny(normalized, const [
    'soundtrack',
    'ost',
    'score',
    'film',
    'cinema',
    'anime',
    'acg',
    '原声',
    '原聲',
    '影视',
    '影視',
    '动漫',
    '動漫',
    'サントラ',
    'アニメ',
  ])) {
    final p = _genrePalettes[7];
    return GenreCardStyle(
      start: p.start,
      end: p.end,
      icon: Icons.movie_rounded,
    );
  }
  if (_matchesAny(normalized, const [
    'ambient',
    'chill',
    'lo-fi',
    'lofi',
    'new age',
    'sleep',
    'meditation',
    '轻音乐',
    '輕音樂',
    '氛围',
    '氛圍',
    '治愈',
    '治癒',
    'アンビエント',
  ])) {
    final p = _genrePalettes[8];
    return GenreCardStyle(start: p.start, end: p.end, icon: Icons.spa_rounded);
  }
  if (_matchesAny(normalized, const [
    'vocal',
    'opera',
    'choir',
    'cappella',
    '人声',
    '人聲',
    '歌剧',
    '歌劇',
    '合唱',
    'ボーカル',
  ])) {
    final p = _genrePalettes[9];
    return GenreCardStyle(start: p.start, end: p.end, icon: Icons.mic_rounded);
  }
  if (_matchesAny(normalized, const [
    'world',
    'latin',
    'reggae',
    'ethnic',
    'traditional',
    '国风',
    '國風',
    '古风',
    '古風',
    '民族',
    '世界',
    'ラテン',
  ])) {
    final p = _genrePalettes[10];
    return GenreCardStyle(
      start: p.start,
      end: p.end,
      icon: Icons.public_rounded,
    );
  }
  if (_matchesAny(normalized, const [
    'dance',
    'disco',
    'club',
    '舞曲',
    '迪斯科',
    'ダンス',
  ])) {
    final p = _genrePalettes[11];
    return GenreCardStyle(
      start: p.start,
      end: p.end,
      icon: Icons.album_rounded,
    );
  }
  if (_matchesAny(normalized, const [
    'podcast',
    'spoken',
    'audiobook',
    '播客',
    '有声',
    '有聲',
    'ポッドキャスト',
  ])) {
    final p = _genrePalettes[8];
    return GenreCardStyle(
      start: p.start,
      end: p.end,
      icon: Icons.podcasts_rounded,
    );
  }

  final p =
      _genrePalettes[_stableGenreHash(normalized) % _genrePalettes.length];
  return GenreCardStyle(
    start: p.start,
    end: p.end,
    icon: Icons.music_note_rounded,
  );
}

/// Reusable responsive grid of [GenreCard]s shared by [GenreList] and
/// [ScopedLibraryView].
class GenreCardsGrid extends StatefulWidget {
  const GenreCardsGrid({
    super.key,
    required this.itemCount,
    required this.itemAt,
    required this.onTap,
  });

  final int itemCount;
  final GenreCountDto? Function(int index) itemAt;
  final ValueChanged<GenreCountDto> onTap;

  @override
  State<GenreCardsGrid> createState() => _GenreCardsGridState();
}

class _GenreCardsGridState extends State<GenreCardsGrid> {
  final _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final gutter = pageGutterOf(context);
    final colors = context.lekisColors;
    final cardHeight = genreCardHeight(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final innerWidth = math.max(0.0, constraints.maxWidth - gutter * 2);
        final columns = genreGridColumns(innerWidth);
        return Scrollbar(
          controller: _controller,
          interactive: true,
          child: GridView.builder(
            key: const ValueKey('genres.grid'),
            controller: _controller,
            padding: EdgeInsets.fromLTRB(
              gutter,
              LekisSpacing.sm,
              gutter,
              scrollEndPadding(context),
            ),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              crossAxisSpacing: LekisSpacing.md,
              mainAxisSpacing: LekisSpacing.md,
              mainAxisExtent: cardHeight,
            ),
            itemCount: widget.itemCount,
            itemBuilder: (context, i) {
              final genre = widget.itemAt(i);
              if (genre == null) {
                return DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.surfaceElevated,
                    borderRadius: BorderRadius.circular(LekisRadius.lg),
                  ),
                );
              }
              return GenreCard(
                key: ValueKey('genre-card.${genre.name}'),
                genre: genre,
                onTap: () => widget.onTap(genre),
              );
            },
          ),
        );
      },
    );
  }
}

/// Paged wrapper over [GenreCardsGrid] for source-scoped genre browsing.
class PagedGenreCardsGrid extends StatelessWidget {
  const PagedGenreCardsGrid({
    super.key,
    required this.list,
    required this.empty,
    required this.onTap,
  });

  final PagedList<GenreCountDto> list;
  final Widget empty;
  final ValueChanged<GenreCountDto> onTap;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: list,
    builder: (context, _) {
      if (list.isInitialLoading) {
        return const Center(child: CircularProgressIndicator());
      }
      if (list.error != null) {
        return LoadErrorView(error: list.error!, onRetry: list.retry);
      }
      if (list.isEmpty) return empty;
      return GenreCardsGrid(
        itemCount: list.itemCount,
        itemAt: list.itemAt,
        onTap: onTap,
      );
    },
  );
}

class GenreList extends ConsumerWidget {
  const GenreList({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final genres = ref.watch(genresProvider);
    return genres.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => LoadErrorView(
        error: e,
        onRetry: () => ref.invalidate(genresProvider),
      ),
      data: (genres) {
        if (genres.isEmpty) return const LibraryEmptyState();
        return GenreCardsGrid(
          itemCount: genres.length,
          itemAt: (i) => genres[i],
          onTap: (genre) =>
              Navigator.of(context).push(GenreDetailPage.route(genre.name)),
        );
      },
    );
  }
}

/// Visual gradient genre card with deterministic palette, genre-matched icon,
/// track count metadata, hover lift, and press feedback.
class GenreCard extends StatefulWidget {
  const GenreCard({super.key, required this.genre, required this.onTap});

  final GenreCountDto genre;
  final VoidCallback onTap;

  @override
  State<GenreCard> createState() => _GenreCardState();
}

class _GenreCardState extends State<GenreCard> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = genreCardStyleFor(widget.genre.name);
    final countLabel = context.l10n.arb.librarySongs(widget.genre.trackCount);
    final reduceMotion = lekisReduceMotion(context);
    final scale = _pressed
        ? 0.97
        : _hovered
        ? 1.015
        : 1.0;
    final radius = BorderRadius.circular(LekisRadius.lg);

    return Semantics(
      button: true,
      label: '${widget.genre.name}, $countLabel',
      child: FocusableActionDetector(
        onShowHoverHighlight: (v) => setState(() => _hovered = v),
        onShowFocusHighlight: (v) => setState(() => _hovered = v),
        mouseCursor: SystemMouseCursors.click,
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.onTap();
              return null;
            },
          ),
        },
        child: AnimatedScale(
          scale: scale,
          duration: reduceMotion ? Duration.zero : LekisMotion.fast,
          curve: Curves.easeOutCubic,
          child: AnimatedContainer(
            duration: reduceMotion ? Duration.zero : LekisMotion.fast,
            curve: Curves.easeOutCubic,
            transform: Matrix4.translationValues(
              0,
              (_hovered && !_pressed && !reduceMotion) ? -2.0 : 0.0,
              0,
            ),
            decoration: BoxDecoration(
              borderRadius: radius,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [style.start, style.end],
              ),
              border: Border.all(
                color: Colors.white.withValues(alpha: _hovered ? 0.34 : 0.14),
                width: 1,
              ),
              boxShadow: _hovered
                  ? [
                      BoxShadow(
                        color: style.start.withValues(alpha: 0.32),
                        blurRadius: 16,
                        offset: const Offset(0, 6),
                      ),
                    ]
                  : const [],
            ),
            child: ClipRRect(
              borderRadius: radius,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // Soft radial top-left sheen for tactile depth.
                  const IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: RadialGradient(
                          center: Alignment(-0.85, -0.9),
                          radius: 1.25,
                          colors: [Color(0x28FFFFFF), Color(0x00FFFFFF)],
                        ),
                      ),
                    ),
                  ),
                  // Large rotated watermark icon tucked into the bottom-right.
                  Positioned(
                    right: -10,
                    bottom: -14,
                    child: IgnorePointer(
                      child: Transform.rotate(
                        angle: -0.22,
                        child: Icon(
                          style.icon,
                          size: 74,
                          color: Colors.white.withValues(
                            alpha: _hovered ? 0.22 : 0.16,
                          ),
                        ),
                      ),
                    ),
                  ),
                  // Subtle bottom scrim guaranteeing crisp text contrast.
                  const IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Color(0x00000000), Color(0x36000000)],
                          stops: [0.35, 1.0],
                        ),
                      ),
                    ),
                  ),
                  Material(
                    type: MaterialType.transparency,
                    child: InkWell(
                      canRequestFocus: false,
                      borderRadius: radius,
                      splashColor: Colors.white.withValues(alpha: 0.14),
                      highlightColor: Colors.white.withValues(alpha: 0.08),
                      onHighlightChanged: (v) {
                        if (_pressed != v) setState(() => _pressed = v);
                      },
                      onTap: widget.onTap,
                      child: Padding(
                        padding: const EdgeInsets.all(LekisSpacing.md),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            DecoratedBox(
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(
                                  LekisRadius.sm,
                                ),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(6),
                                child: Icon(
                                  style.icon,
                                  size: 16,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                            const Spacer(),
                            Text(
                              widget.genre.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleMedium?.copyWith(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                                height: 1.15,
                              ),
                            ),
                            const SizedBox(height: LekisSpacing.xxs),
                            Text(
                              countLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: Colors.white.withValues(alpha: 0.86),
                                fontWeight: FontWeight.w500,
                                fontFeatures: LekisText.tabularFigures,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class GenreDetailPage extends ConsumerWidget {
  const GenreDetailPage({super.key, required this.genre});

  final String genre;

  static Route<void> route(String genre) => MaterialPageRoute<void>(
    settings: RouteSettings(name: '/genre/$genre'),
    builder: (_) => GenreDetailPage(genre: genre),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(genreTracksListProvider(genre));
    final actions = ref.read(playerActionsProvider);
    void playAll({bool shuffle = false}) {
      unawaited(
        actions.playContext(
          PlayContextDto.genre(name: genre),
          shuffle: shuffle,
        ),
      );
    }

    Future<void> downloadAll() async {
      final l10n = context.l10n;
      final messenger = ScaffoldMessenger.of(context);
      final ids = <int>[];
      var offset = 0;
      const batch = 500;
      try {
        while (true) {
          final rows = await core.genreTracks(
            name: genre,
            offset: offset,
            limit: batch,
          );
          if (rows.isEmpty) break;
          ids.addAll([for (final row in rows) row.id]);
          if (rows.length < batch) break;
          offset += rows.length;
        }
      } catch (e) {
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(content: Text(l10n.arb.libraryFailedToLoadGenreSongs(e))),
          );
        return;
      }
      if (!context.mounted || ids.isEmpty) return;
      await startDownloads(context, ref, ids);
    }

    return Scaffold(
      appBar: AppBar(title: Text(genre)),
      body: PagedTrackList(
        list: list,
        playContext: PlayContextDto.genre(name: genre),
        header: Padding(
          padding: const EdgeInsets.all(LekisSpacing.lg),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              PlayShuffleButtons(
                onPlay: playAll,
                onShuffle: () => playAll(shuffle: true),
              ),
              const SizedBox(width: LekisSpacing.sm),
              IconButton(
                key: const ValueKey('genre-download-all'),
                tooltip: context.l10n.arb.libraryDownloadAllSongs,
                onPressed: downloadAll,
                icon: const Icon(Icons.download_for_offline_outlined),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
