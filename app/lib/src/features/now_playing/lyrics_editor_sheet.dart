// Manual lyrics editor (ENR-07): paste/import LRC, choose format, tune offset.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/features/now_playing/now_playing_providers.dart';
import 'package:lekis/src/features/now_playing/lyrics_parser.dart';
import 'package:lekis/src/features/now_playing/lyrics_sync_editor_sheet.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/bridge/core_api.dart' as core;
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/rust/api/error.dart';
import 'package:lekis/src/rust/api/lyric_search.dart' as search;
import 'package:lekis/src/theme/tokens.dart';
import 'package:lekis/src/widgets/adaptive_panel.dart';
import 'package:lekis/src/widgets/lekis_glass_controls.dart';
import 'package:lekis/src/widgets/lekis_slider.dart';
import 'package:material_ui/material_ui.dart';

/// Opens the lyrics editor: a dialog on wide windows, a bottom sheet on
/// phones (see [showLekisPanel]).
Future<void> showLyricsEditor(
  BuildContext context,
  WidgetRef ref,
  int trackId,
) async {
  final container = ProviderScope.containerOf(context, listen: false);
  await showLekisPanel<void>(
    context,
    dismissible: false,
    builder: (_) => _LyricsEditorSheet(trackId: trackId),
  );
  container.invalidate(lyricsProvider(trackId));
}

class _LyricsEditorSheet extends ConsumerStatefulWidget {
  const _LyricsEditorSheet({required this.trackId});

  final int trackId;

  @override
  ConsumerState<_LyricsEditorSheet> createState() => _LyricsEditorSheetState();
}

class _LyricsEditorSheetState extends ConsumerState<_LyricsEditorSheet> {
  final _content = TextEditingController();
  final _searchTitle = TextEditingController();
  final _searchArtist = TextEditingController();
  List<int> _hits = const [];
  Map<int, search.LyricSearchVersionDto> _recordings = const {};
  bool _searched = false;
  bool _searchExpanded = false;
  LyricsRowDto? _previewing;
  var _format = LyricsFormatDto.lrc;
  var _offset = 0;
  String _loadedContent = '';
  var _loadedFormat = LyricsFormatDto.lrc;
  var _loadedOffset = 0;
  var _loading = true;
  var _saving = false;
  String? _error;
  String? _notice;
  List<LyricsRowDto> _versions = const [];

  @override
  void initState() {
    super.initState();
    _load();
    _prefillQuery();
  }

  Future<void> _prefillQuery() async {
    try {
      final track = await core.getTrack(trackId: widget.trackId);
      if (!mounted ||
          _searchTitle.text.isNotEmpty ||
          _searchArtist.text.isNotEmpty) {
        return;
      }
      setState(() {
        _searchTitle.text = track.title;
        _searchArtist.text = track.artists.firstOrNull ?? '';
      });
    } catch (_) {
      // Query fields remain editable when the track tags are unavailable.
    }
  }

  Future<void> _search() async {
    final title = _searchTitle.text.trim();
    if (title.isEmpty || _saving) return;
    setState(() {
      _saving = true;
      _error = null;
      _notice = null;
      _hits = [];
      _searched = false;
    });
    try {
      final results = await search.searchLyricVersions(
        trackId: widget.trackId,
        title: title,
        artist: _searchArtist.text.trim(),
      );
      if (!mounted) return;
      setState(() {
        _searched = true;
        _hits = [for (final hit in results) hit.row.id];
        _recordings = {
          ..._recordings,
          for (final hit in results) hit.row.id: hit,
        };
        final rows = {
          for (final row in _versions) row.id: row,
          for (final hit in results) hit.row.id: hit.row,
        };
        _versions = rows.values.toList();
      });
    } catch (e) {
      if (mounted) setState(() => _error = _lookupError(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _lookupError(Object error) {
    if (error is CoreError && error.kind == ErrorKind.rateLimited) {
      return context.l10n.arb.nowPlayingLyricsSourceIsBusyPlease;
    }
    return context.l10n.arb.nowPlayingLyricsLookupFailedCheckYour;
  }

  Future<void> _load({bool preserveDraft = false}) async {
    try {
      final recordings = await search.storedLyricVersions(
        trackId: widget.trackId,
      );
      final versions = [for (final item in recordings) item.row];
      final active = versions.where((row) => row.isActive).firstOrNull?.lyrics;
      if (!mounted) return;
      setState(() {
        _versions = versions;
        _recordings = {for (final item in recordings) item.row.id: item};
        final hasDraft =
            _content.text != _loadedContent ||
            _format != _loadedFormat ||
            _offset != _loadedOffset;
        _loadedContent = active?.content ?? '';
        _loadedFormat = active?.format ?? LyricsFormatDto.lrc;
        _loadedOffset = active?.offsetMs ?? 0;
        if (!preserveDraft || !hasDraft) {
          _content.text = _loadedContent;
          _format = _loadedFormat;
          _offset = _loadedOffset;
        }
        _error = null;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = context.l10n.arb.nowPlayingCouldNotLoadLyricsVersions;
        _loading = false;
      });
    }
  }

  Widget _preview(LyricsRowDto version) {
    final parsed = ParsedLyrics.parse(version.lyrics);
    // The parser falls back to raw text for malformed TTML; do not show XML
    // markup as if it were lyrics.
    final lines =
        version.lyrics.format == LyricsFormatDto.ttml && !parsed.synced
        ? <LyricLine>[]
        : parsed.lines;
    return LekisPanel(
      step: 'preview',
      title: context.l10n.arb.nowPlayingLyricsPreview,
      body: lines.isEmpty
          ? Text(context.l10n.arb.nowPlayingThisLyricsVersionCannotBe)
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final line in lines) ...[
                  Text(line.text),
                  if (line.translation != null)
                    Text(
                      line.translation!,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                ],
              ],
            ),
      actions: [
        TextButton(
          onPressed: _leavePreview,
          child: Text(MaterialLocalizations.of(context).backButtonTooltip),
        ),
      ],
    );
  }

  void _leavePreview() => setState(() => _previewing = null);

  Future<void> _activate(LyricsRowDto version) async {
    final container = ProviderScope.containerOf(context, listen: false);
    final trackId = widget.trackId;
    setState(() {
      _saving = true;
      _error = null;
      _notice = null;
    });
    try {
      await core.activateLyrics(trackId: trackId, lyricsId: version.id);
      container.invalidate(lyricsProvider(trackId));
      if (!mounted) return;
      await _load();
    } catch (_) {
      if (!mounted) return;
      setState(
        () => _error = context.l10n.arb.nowPlayingCouldNotSwitchLyricsPlease,
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _retry() async {
    final container = ProviderScope.containerOf(context, listen: false);
    final trackId = widget.trackId;
    setState(() {
      _saving = true;
      _error = null;
      _notice = null;
    });
    try {
      final result = await core.retryLyrics(trackId: trackId);
      container.invalidate(lyricsProvider(trackId));
      if (!mounted) return;
      await _load(preserveDraft: true);
      if (!mounted) return;
      setState(
        () => _notice = result == null
            ? context.l10n.arb.nowPlayingNoAutomaticMatchSelectA
            : context.l10n.arb.nowPlayingLyricsVersionsRefreshedYourCurrent,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = _lookupError(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _save() async {
    final text = _content.text.trim();
    if (text.isEmpty) {
      setState(
        () => _error = context.l10n.arb.nowPlayingLyricsContentCannotBeEmpty,
      );
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await core.setLyrics(
        trackId: widget.trackId,
        lyrics: LyricsDto(
          format: _format,
          content: text,
          source: 'manual',
          offsetMs: _offset,
          confidence: 1,
        ),
      );
      if (!mounted) return;
      Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = context.l10n.arb.librarySaveFailed(e);
      });
    }
  }

  @override
  void dispose() {
    _searchTitle.dispose();
    _searchArtist.dispose();
    _content.dispose();
    super.dispose();
  }

  String get _offsetLabel => '${_offset >= 0 ? '+' : ''}${_offset}ms';

  @override
  Widget build(BuildContext context) {
    final version = _previewing;
    return PopScope<void>(
      canPop: !_saving && version == null,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && version != null) _leavePreview();
      },
      child: version == null ? _editor(context) : _preview(version),
    );
  }

  Widget _editor(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    final stored = _versions.where(
      (v) => !_searchExpanded || !_hits.contains(v.id),
    );
    final close = _saving ? null : () => Navigator.of(context).pop();
    return LekisPanel(
      step: 'editor',
      title: context.l10n.arb.nowPlayingEditLyrics,
      subtitle: context.l10n.arb.nowPlayingPasteLrcEnhancedLrcTtml,
      onClose: close,
      error: _error,
      actions: [
        TextButton.icon(
          key: const ValueKey('lyrics-editor.retry'),
          onPressed: _saving || _loading ? null : _retry,
          icon: const Icon(Icons.refresh_rounded),
          label: Text(context.l10n.arb.nowPlayingRetryLookup),
        ),
        TextButton(
          onPressed: close,
          child: Text(context.l10n.arb.actionCancel),
        ),
        FilledButton.icon(
          key: const ValueKey('lyrics-editor.save'),
          onPressed: _saving || _loading ? null : _save,
          icon: _saving
              ? const LekisPanelProgress()
              : const Icon(Icons.check_rounded),
          label: Text(context.l10n.arb.actionSave),
        ),
      ],
      body: _loading
          ? const SizedBox(
              height: LekisSizes.gridArtworkMin,
              child: Center(child: CircularProgressIndicator()),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                ExpansionTile(
                  key: const ValueKey('lyrics-editor.search'),
                  initiallyExpanded: _searchExpanded,
                  onExpansionChanged: (open) =>
                      setState(() => _searchExpanded = open),
                  title: Text(
                    context.l10n.arb.nowPlayingSearchByTitleAndArtist,
                  ),
                  children: [
                    TextField(
                      controller: _searchTitle,
                      enabled: !_saving,
                      maxLength: 512,
                      key: const ValueKey('lyrics-search.title'),
                      decoration: InputDecoration(
                        labelText: context.l10n.arb.nowPlayingSongTitle,
                        counterText: '',
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                    TextField(
                      controller: _searchArtist,
                      enabled: !_saving,
                      maxLength: 512,
                      key: const ValueKey('lyrics-search.artist'),
                      decoration: InputDecoration(
                        labelText: context.l10n.arb.nowPlayingArtistOptional,
                        counterText: '',
                      ),
                      onSubmitted: (_) => _search(),
                    ),
                    TextButton.icon(
                      key: const ValueKey('lyrics-search.submit'),
                      onPressed: _saving || _searchTitle.text.trim().isEmpty
                          ? null
                          : _search,
                      icon: const Icon(Icons.search),
                      label: Text(context.l10n.arb.nowPlayingSearchVersions),
                    ),
                    if (_searched && _hits.isEmpty)
                      Text(context.l10n.arb.nowPlayingNoMatchingVersions),
                    for (final id in _hits)
                      if (_recordings[id] case final hit?)
                        _versionTile(hit.row, result: true),
                  ],
                ),
                if (_notice != null) ...[
                  Text(
                    _notice!,
                    key: const ValueKey('lyrics-editor.notice'),
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: LekisSpacing.md),
                ],
                _Label(
                  context.l10n.arb.nowPlayingFormat,
                  theme: theme,
                  colors: colors,
                ),
                LekisSegmentedControl<LyricsFormatDto>(
                  segments: [
                    LekisSegmentItem(
                      value: LyricsFormatDto.lrc,
                      label: 'LRC',
                      enabled: !_saving,
                    ),
                    LekisSegmentItem(
                      value: LyricsFormatDto.enhancedLrc,
                      label: context.l10n.arb.nowPlayingWordByWord,
                      enabled: !_saving,
                    ),
                    LekisSegmentItem(
                      value: LyricsFormatDto.ttml,
                      label: 'TTML',
                      enabled: !_saving,
                    ),
                    LekisSegmentItem(
                      value: LyricsFormatDto.plain,
                      label: context.l10n.arb.nowPlayingPlainText,
                      enabled: !_saving,
                    ),
                  ],
                  selected: _format,
                  onSelected: (fmt) => setState(() => _format = fmt),
                ),
                const SizedBox(height: LekisSpacing.md),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: OutlinedButton.icon(
                    key: const ValueKey('lyrics-editor.sync-studio'),
                    onPressed: _saving
                        ? null
                        : () async {
                            final synced = await showLyricsSyncEditor(
                              context,
                              ref,
                              trackId: widget.trackId,
                              initialText: _content.text,
                            );
                            if (synced != null && mounted) {
                              setState(() {
                                _content.text = synced;
                                _format = LyricsFormatDto.lrc;
                              });
                            }
                          },
                    icon: const Icon(Icons.touch_app_outlined, size: 18),
                    label: Text(
                      context.l10n.pick(
                        '打开点拍打轴同步编辑器',
                        'Open Tap-to-Time Sync Studio',
                        zhTw: '開啟點拍打軸同步編輯器',
                        ja: 'タップ同期タイムスタンプエディターを開く',
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: LekisSpacing.md),
                TextField(
                  key: const ValueKey('lyrics-editor.content'),
                  controller: _content,
                  enabled: !_saving,
                  minLines: 8,
                  maxLines: 16,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontFamily: 'monospace',
                  ),
                  decoration: InputDecoration(
                    labelText: context.l10n.arb.nowPlayingLyricsContent,
                    hintText: context.l10n.arb.nowPlayingN00N01N00FirstLine,
                    alignLabelWithHint: true,
                  ),
                ),
                const SizedBox(height: LekisSpacing.lg),
                _Label(
                  context.l10n.arb.nowPlayingGlobalOffset,
                  theme: theme,
                  colors: colors,
                ),
                Row(
                  children: [
                    Expanded(
                      child: LekisSlider(
                        value: _offset.toDouble(),
                        min: -5000,
                        max: 5000,
                        divisions: 100,
                        label: _offsetLabel,
                        semanticFormatterCallback: (_) => _offsetLabel,
                        onChanged: _saving
                            ? null
                            : (v) => setState(() => _offset = v.round()),
                      ),
                    ),
                    SizedBox(
                      width: LekisSpacing.xxxl + LekisSpacing.xl,
                      child: Text(
                        _offsetLabel,
                        textAlign: TextAlign.end,
                        style: theme.textTheme.labelLarge?.copyWith(
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ),
                Text(
                  context.l10n.arb.nowPlayingPositiveValuesMakeLyricsAppear,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                if (stored.isNotEmpty) ...[
                  const SizedBox(height: LekisSpacing.xl),
                  _Label(
                    context.l10n.arb.nowPlayingExistingVersions,
                    theme: theme,
                    colors: colors,
                  ),
                  for (final v in stored) _versionTile(v),
                ],
              ],
            ),
    );
  }

  Widget _versionTile(LyricsRowDto v, {bool result = false}) {
    final colors = context.lekisColors;
    final metadata = _recordings[v.id];
    final duration = metadata?.durationMs;
    final detail = [
      if (metadata?.artists.isNotEmpty ?? false) metadata!.artists.join(' / '),
      if (metadata?.album case final String album) album,
      if (duration != null)
        '${duration ~/ 60000}:${(duration ~/ 1000 % 60).toString().padLeft(2, '0')}',
      context.l10n.lyricsSourceName(v.lyrics.source),
      v.lyrics.format.name,
    ].join(' · ');
    return ListTile(
      key: ValueKey('lyrics-editor.${result ? 'result' : 'version'}.${v.id}'),
      onTap: _saving || v.isActive ? null : () => _activate(v),
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        v.isActive ? Icons.check_circle_rounded : Icons.description_outlined,
        size: LekisSpacing.xl - LekisSpacing.xs,
        color: v.isActive ? colors.accent : colors.onSurfaceVariant,
      ),
      trailing: IconButton(
        key: ValueKey(
          'lyrics-editor.${result ? 'result-preview' : 'preview'}.${v.id}',
        ),
        tooltip: context.l10n.arb.nowPlayingPreviewLyrics,
        onPressed: _saving
            ? null
            : () {
                FocusScope.of(context).unfocus();
                setState(() => _previewing = v);
              },
        icon: const Icon(Icons.visibility_outlined),
      ),
      title: Text(metadata?.title ?? detail),
      subtitle: Text(
        metadata?.title != null
            ? detail
            : context.l10n.arb.nowPlayingChars(v.lyrics.content.length),
      ),
    );
  }
}

/// Small section label above a control (same as the tag editor's).
class _Label extends StatelessWidget {
  const _Label(this.text, {required this.theme, required this.colors});

  final String text;
  final ThemeData theme;
  final LekisColors colors;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: LekisSpacing.sm),
    child: Text(
      text,
      style: theme.textTheme.labelMedium?.copyWith(
        color: colors.onSurfaceVariant,
      ),
    ),
  );
}
