import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:lekis/src/features/plugins/plugins_providers.dart';

import '../plugins/plugin_browse_page.dart';
import '../settings/widgets/settings_widgets.dart';
import 'spotify_catalog_page.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/features/downloads/download_status.dart';
import 'package:lekis/src/features/library/album_detail_page.dart';
import 'package:lekis/src/features/library/artist_detail_page.dart';
import 'package:lekis/src/features/library/widgets/album_card.dart';
import 'package:lekis/src/features/library/widgets/artwork.dart';
import 'package:lekis/src/features/library/widgets/empty_state.dart';
import 'package:lekis/src/features/library/widgets/page_gutter.dart';
import 'package:lekis/src/features/library/widgets/shelf.dart';
import 'package:lekis/src/features/library/widgets/track_tile.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/playlists/playlist_actions.dart';
import 'package:lekis/src/features/search/search_providers.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/platform/ui_profile.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/bridge/core_api.dart' as core;
import 'package:lekis/src/theme/theme.dart';
import 'package:lekis/src/widgets/skeleton.dart';
import 'package:lekis/src/widgets/action_menu.dart';
import 'package:lekis/src/widgets/lekis_glass_controls.dart';
import 'package:material_ui/material_ui.dart';

part 'search_page_widgets.dart';

/// Which search result group is shown. The chips only appear when more than
/// one group has hits, so simple searches keep the full list.
enum _SearchFilter { all, tracks, albums, artists }

const _searchPaneWidth = 880.0;

/// Search across songs, albums and artists (debounced).
class SearchPage extends ConsumerStatefulWidget {
  const SearchPage({super.key, this.pluginId});

  /// Fixed source for Library. Its query/results are independent of Search.
  final String? pluginId;

  @override
  ConsumerState<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends ConsumerState<SearchPage> {
  static const _recentKey = 'search.recent';
  static const _maxRecent = 8;

  final _searchFocus = FocusNode(debugLabel: 'search.query');
  late final TextEditingController _text = TextEditingController(
    text: widget.pluginId == null ? ref.read(searchQueryProvider) : '',
  );
  List<String> _recent = const [];
  _SearchFilter _filter = _SearchFilter.all;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_handleFind);
    if (widget.pluginId == null) unawaited(_loadRecent());
  }

  bool _handleFind(KeyEvent event) {
    if (!_isDesktop || event is! KeyDownEvent) return false;
    final keyboard = HardwareKeyboard.instance;
    if (!const SingleActivator(
          LogicalKeyboardKey.keyF,
          control: true,
        ).accepts(event, keyboard) &&
        !const SingleActivator(
          LogicalKeyboardKey.keyF,
          meta: true,
        ).accepts(event, keyboard)) {
      return false;
    }
    if (!TickerMode.valuesOf(context).enabled ||
        !_searchFocus.canRequestFocus ||
        ModalRoute.isCurrentOf(context) == false ||
        ModalRoute.isCurrentOf(Navigator.of(context).context) == false) {
      return false;
    }
    _searchFocus.requestFocus();
    _text.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _text.text.length,
    );
    return true;
  }

  Future<void> _loadRecent() async {
    try {
      final raw = await core.getSetting(key: _recentKey);
      if (!mounted || raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! List) return;
      final queries = decoded
          .whereType<String>()
          .map((q) => q.trim())
          .where((q) => q.isNotEmpty)
          .take(_maxRecent)
          .toList(growable: false);
      if (queries.isNotEmpty) setState(() => _recent = queries);
    } catch (_) {
      // A missing or malformed setting is the same as no history.
    }
  }

  Future<void> _saveRecent() async {
    try {
      await core.setSetting(key: _recentKey, value: jsonEncode(_recent));
    } catch (_) {
      // Search still works if history cannot be persisted.
    }
  }

  void _remember(String value) {
    final query = value.trim();
    if (query.isEmpty) return;
    final next = [
      query,
      ..._recent.where((q) => q.toLowerCase() != query.toLowerCase()),
    ].take(_maxRecent).toList(growable: false);
    setState(() => _recent = next);
    unawaited(_saveRecent());
  }

  void _clearRecent() {
    setState(() => _recent = const []);
    unawaited(_saveRecent());
  }

  void _forgetRecent(String query) {
    final next = [
      for (final q in _recent)
        if (q != query) q,
    ];
    setState(() => _recent = next);
    unawaited(_saveRecent());
  }

  void _pickRecent(String query) {
    _text.text = query;
    _text.selection = TextSelection.collapsed(offset: query.length);
    _set(query);
    _remember(query);
  }

  @override
  void didUpdateWidget(covariant SearchPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pluginId != widget.pluginId) {
      _text.text = widget.pluginId == null ? ref.read(searchQueryProvider) : '';
      _filter = _SearchFilter.all;
      if (widget.pluginId == null) unawaited(_loadRecent());
    }
  }

  bool get _isDesktop => UiProfile.current.pointerFirst;

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleFind);
    _searchFocus.dispose();
    _text.dispose();
    super.dispose();
  }

  void _set(String v) {
    _filter = _SearchFilter.all;
    if (widget.pluginId == null) {
      ref.read(searchLimitProvider.notifier).reset();
      ref.read(searchQueryProvider.notifier).set(v);
    } else {
      setState(() {});
    }
  }

  void _submit(String v) {
    _set(v);
    if (widget.pluginId == null) _remember(v);
  }

  void _clearQuery() {
    _text.clear();
    _set('');
    _searchFocus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final gutter = pageGutterOf(context);
    final fixedSource = widget.pluginId;
    final query = fixedSource == null
        ? ref.watch(searchQueryProvider)
        : _text.text;
    final results = fixedSource == null
        ? ref.watch(searchResultsProvider)
        : ref.watch(librarySourceSearchProvider((fixedSource, query)));
    final source = fixedSource ?? ref.watch(searchSourceProvider);
    final sources = (ref.watch(pluginListProvider).value ?? <PluginInfoDto>[])
        .where(
          (plugin) =>
              plugin.enabled &&
              plugin.error == null &&
              plugin.kinds.contains('source'),
        )
        .toList();

    final theme = Theme.of(context);
    final colors = context.lekisColors;
    final field = Focus(
      canRequestFocus: false,
      onKeyEvent: (_, event) {
        if (event is KeyDownEvent &&
            event.logicalKey == LogicalKeyboardKey.escape &&
            _text.value.composing.isCollapsed) {
          if (_text.text.isNotEmpty) {
            _clearQuery();
          } else {
            _searchFocus.unfocus();
          }
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: SearchBar(
        controller: _text,
        focusNode: _searchFocus,
        autoFocus: _isDesktop,
        constraints: const BoxConstraints(minHeight: 48),
        elevation: const WidgetStatePropertyAll(0),
        backgroundColor: WidgetStatePropertyAll(colors.surfaceElevated),
        padding: const WidgetStatePropertyAll(
          EdgeInsetsDirectional.only(start: 14, end: 4),
        ),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(LekisRadius.md),
          ),
        ),
        side: WidgetStateProperty.resolveWith(
          (states) => BorderSide(
            color: states.contains(WidgetState.focused)
                ? theme.colorScheme.primary
                : colors.outline,
          ),
        ),
        textStyle: WidgetStatePropertyAll(theme.textTheme.bodyLarge),
        hintStyle: WidgetStatePropertyAll(
          theme.textTheme.bodyLarge?.copyWith(color: colors.onSurfaceVariant),
        ),
        hintText: source == null
            ? l10n.pick('歌曲、专辑、艺人', 'Songs, albums, artists')
            : l10n.pick('搜索歌曲', 'Search songs'),
        leading: Icon(
          Icons.search_rounded,
          size: 21,
          color: colors.onSurfaceVariant,
        ),
        trailing: [
          if (query.isNotEmpty)
            IconButton(
              tooltip: l10n.pick('清除', 'Clear'),
              onPressed: _clearQuery,
              icon: const Icon(Icons.close_rounded),
            ),
        ],
        onChanged: _set,
        onSubmitted: _submit,
        textInputAction: TextInputAction.search,
      ),
    );

    Widget body;
    var loading = false;
    if (query.trim().isEmpty) {
      body = fixedSource == null && _recent.isNotEmpty
          ? _RecentSearches(
              queries: _recent,
              onPick: _pickRecent,
              onRemove: _forgetRecent,
              onClear: _clearRecent,
            )
          : _Hint(
              icon: source == null
                  ? Icons.library_music_outlined
                  : Icons.travel_explore_rounded,
              text: source == null
                  ? l10n.pick('搜索你的资料库', 'Search Your Library')
                  : l10n.pick('搜索在线音乐', 'Search online music'),
              message: source == null
                  ? l10n.pick(
                      '中文名称也支持拼音搜索。',
                      'You can also search Chinese names using pinyin.',
                    )
                  : l10n.pick(
                      '输入歌名、艺人或歌曲链接。',
                      'Enter a song, artist, or song URL.',
                    ),
            );
    } else {
      final data = results.value;
      // Riverpod retains previous data while refreshing and after a failure.
      // Only a completed, successful request may expose playable results.
      if (results.hasError && !results.isLoading) {
        body = LoadErrorView(
          error: results.error!,
          onRetry: () {
            if (fixedSource == null) {
              ref.invalidate(searchResultsProvider);
            } else {
              ref.invalidate(librarySourceSearchProvider((fixedSource, query)));
            }
          },
        );
      } else if (results.isLoading || data == null) {
        loading = true;
        body = const SizedBox.shrink();
      } else if (data.tracks.isEmpty &&
          data.albums.isEmpty &&
          data.artists.isEmpty) {
        body = _Hint(
          icon: Icons.search_off_rounded,
          mascot: LekisMascotPose.thinking,
          text: l10n.pick(
            '没有找到“${query.trim()}”',
            'No results for "${query.trim()}"',
          ),
          message: l10n.pick(
            '换一个关键词，或检查一下拼写。',
            'Try another keyword or check spelling.',
          ),
          actions: [
            if (source == null)
              for (final plugin in sources)
                TextButton.icon(
                  icon: const Icon(Icons.travel_explore_rounded, size: 18),
                  label: Text(
                    l10n.pick(
                      '在 ${plugin.name} 搜索“${query.trim()}”',
                      'Search ${plugin.name} for “${query.trim()}”',
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onPressed: () {
                    ref.read(searchLimitProvider.notifier).reset();
                    ref.read(searchSourceProvider.notifier).set(plugin.id);
                  },
                ),
          ],
        );
      } else {
        body = _Results(
          results: data,
          pluginId: source,
          filter: _filter,
          onFilter: (value) => setState(() => _filter = value),
        );
      }
    }

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(gutter, 16, gutter, 0),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: _searchPaneWidth),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      field,
                      const SizedBox(height: 4),
                      _SearchTools(
                        source: source,
                        fixed: fixedSource != null,
                        sources: sources,
                        onSelect: (value) => ref
                            .read(searchSourceProvider.notifier)
                            .set(value.isEmpty ? null : value),
                      ),
                      const Divider(height: 1),
                    ],
                  ),
                ),
              ),
            ),
            Expanded(
              child: LekisLoadingSwitcher(
                // Do not retain the previous request's interactive content
                // during the switcher's delayed skeleton or outgoing fade.
                key: ValueKey((query.trim(), source, loading)),
                loading: loading,
                skeleton: SkeletonTrackListView(
                  header: Padding(
                    padding: EdgeInsets.fromLTRB(
                      gutter,
                      LekisSpacing.xl,
                      gutter,
                      LekisSpacing.sm,
                    ),
                    child: const SizedBox(
                      height: LekisSpacing.xl + LekisSpacing.xs,
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: LekisSkeleton.line(
                          width: LekisSpacing.xxxl,
                          height: LekisSpacing.lg + LekisSpacing.xxs,
                        ),
                      ),
                    ),
                  ),
                ),
                child: body,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
