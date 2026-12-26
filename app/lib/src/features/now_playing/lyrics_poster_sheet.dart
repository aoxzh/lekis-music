// “Share Lyrics”: pick one to five lines, choose a look and a shape, then save
// the card as a PNG or copy the quote. A bottom sheet on phones, a two-column
// dialog on desktop and wide windows.

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/bridge/core_api.dart' as core;
import 'package:lekis/src/features/library/library_providers.dart'
    show trackArtworkProvider;
import 'package:lekis/src/features/now_playing/lyrics_parser.dart';
import 'package:lekis/src/features/now_playing/lyrics_poster_card.dart';
import 'package:lekis/src/features/now_playing/now_playing_providers.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/layout/window_size.dart';
import 'package:lekis/src/platform/ui_profile.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:lekis/src/widgets/adaptive_panel.dart';
import 'package:lekis/src/widgets/lekis_glass_controls.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

/// Lines worth putting on a card: non-blank, in lyric order.
List<LyricsPosterLine> lyricsPosterCandidates(ParsedLyrics lyrics) => [
  for (final line in lyrics.lines)
    if (!line.isInstrumental)
      LyricsPosterLine(
        line.text.trim(),
        translation: line.translation?.trim().isEmpty ?? true
            ? null
            : line.translation!.trim(),
      ),
];

/// Default selection: the playing line and the two after it, or the first
/// three lines when nothing is playing / the lyrics are not synced.
Set<int> lyricsPosterDefaultSelection(ParsedLyrics lyrics, int activeIndex) {
  var candidate = 0;
  var start = 0;
  if (lyrics.synced && activeIndex >= 0) {
    for (var i = 0; i < lyrics.lines.length; i++) {
      if (lyrics.lines[i].isInstrumental) continue;
      if (i >= activeIndex) {
        start = candidate;
        break;
      }
      candidate++;
    }
  }
  final total = lyrics.lines.where((l) => !l.isInstrumental).length;
  if (total == 0) return {};
  start = start.clamp(0, total - 1);
  return {for (var i = start; i < math.min(total, start + 3); i++) i};
}

/// Opens the lyrics card for [trackId], resolving its lyrics, title and the
/// line playing right now. Shows a snack bar when the track has no lyrics.
Future<void> openLyricsPoster(
  BuildContext context,
  WidgetRef ref, {
  required int trackId,
  ParsedLyrics? lyrics,
}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final l10n = context.l10n;
  void snack(String text) => messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  // Read everything from [ref] before the first await: the caller (a menu
  // or the lyrics pane) may rebuild away meanwhile.
  final cached = lyrics ?? ref.read(lyricsProvider(trackId)).value;
  final current = ref.read(currentTrackProvider).value;
  final playback = ref.read(playbackProvider);
  final positionMs = ref.read(positionProvider);
  try {
    var lyrics = cached;
    if (lyrics == null) {
      final dto = await core.lyrics(trackId: trackId);
      lyrics = dto == null || dto.content.trim().isEmpty
          ? null
          : ParsedLyrics.parse(dto);
    }
    if (lyrics == null || lyrics.lines.every((l) => l.isInstrumental)) {
      snack(l10n.arb.nowPlayingNoLyricsForThisTrack);
      return;
    }
    final track = current != null && current.id == trackId
        ? current
        : await core.getTrack(trackId: trackId);
    final active = playback.trackId == trackId
        ? lyrics.indexAt(positionMs)
        : -1;
    if (!context.mounted) return;
    await showLyricsPosterSheet(
      context,
      trackId: trackId,
      title: track.title,
      artist: track.artists.where((a) => a.trim().isNotEmpty).join(' / '),
      lyrics: lyrics,
      activeIndex: active,
    );
  } catch (_) {
    snack(l10n.arb.nowPlayingSomethingWentWrongWhileFetching);
  }
}

/// Presents [LyricsPosterSheet]: a sheet on phones, a dialog elsewhere.
Future<void> showLyricsPosterSheet(
  BuildContext context, {
  required int trackId,
  required String title,
  required String artist,
  required ParsedLyrics lyrics,
  int activeIndex = -1,
}) {
  Widget sheet() => LyricsPosterSheet(
    trackId: trackId,
    title: title,
    artist: artist,
    lyrics: lyrics,
    activeIndex: activeIndex,
  );
  final wide =
      !UiProfile.current.prefersSheets ||
      context.widthClass >= WindowWidthClass.expanded;
  if (!wide) {
    return showLekisSheet<void>(
      context,
      heightFactor: 0.92,
      builder: (_) => sheet(),
    );
  }
  final theme = Theme.of(context);
  return showDialog<void>(
    context: context,
    useRootNavigator: true,
    animationStyle: lekisPanelMotion(context),
    barrierColor: theme.dialogTheme.barrierColor,
    builder: (context) {
      final size = MediaQuery.sizeOf(context);
      return Theme(
        data: theme,
        child: Dialog(
          key: const ValueKey('lyrics-poster.dialog'),
          insetPadding: const EdgeInsets.all(LekisSpacing.xl),
          clipBehavior: Clip.antiAlias,
          child: SizedBox(
            width: math.min(900, size.width - LekisSpacing.xl * 2),
            height: math.min(700, size.height * 0.88),
            child: sheet(),
          ),
        ),
      );
    },
  );
}

/// The card editor: line picker, live preview, look / shape and export.
class LyricsPosterSheet extends ConsumerStatefulWidget {
  const LyricsPosterSheet({
    super.key,
    required this.trackId,
    required this.title,
    required this.artist,
    required this.lyrics,
    this.activeIndex = -1,
  });

  final int trackId;
  final String title;
  final String artist;
  final ParsedLyrics lyrics;

  /// Index into [ParsedLyrics.lines] of the line playing now; -1 for none.
  final int activeIndex;

  /// Width at which the editor puts the preview beside the controls.
  static const double wideBreakpoint = 640;

  @override
  ConsumerState<LyricsPosterSheet> createState() => _LyricsPosterSheetState();
}

class _LyricsPosterSheetState extends ConsumerState<LyricsPosterSheet> {
  final GlobalKey _boundary = GlobalKey();
  late final List<LyricsPosterLine> _candidates = lyricsPosterCandidates(
    widget.lyrics,
  );
  late final Set<int> _selected = lyricsPosterDefaultSelection(
    widget.lyrics,
    widget.activeIndex,
  );
  late final bool _hasTranslation = _candidates.any(
    (l) => l.translation != null,
  );
  late bool _translation = _hasTranslation;
  LyricsPosterTheme _theme = LyricsPosterTheme.albumGradient;
  LyricsPosterAspect _aspect = LyricsPosterAspect.square;
  bool _saving = false;
  bool _limitHit = false;
  String? _status;
  bool _statusError = false;
  Timer? _statusTimer;

  @override
  void dispose() {
    _statusTimer?.cancel();
    super.dispose();
  }

  List<LyricsPosterLine> get _lines {
    final indices = _selected.toList()..sort();
    return [for (final i in indices) _candidates[i]];
  }

  void _toggle(int index) {
    setState(() {
      if (_selected.contains(index)) {
        // A card always shows at least one line.
        if (_selected.length > 1) _selected.remove(index);
        _limitHit = false;
      } else if (_selected.length >= lyricsPosterMaxLines) {
        _limitHit = true;
      } else {
        _selected.add(index);
        _limitHit = false;
      }
    });
  }

  void _flash(String message, {bool error = false}) {
    _statusTimer?.cancel();
    setState(() {
      _status = message;
      _statusError = error;
    });
    _statusTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _status = null);
    });
  }

  Future<void> _copy() async {
    final l10n = context.l10n;
    final text = lyricsPosterQuote(
      _lines,
      title: widget.title,
      artist: widget.artist,
      includeTranslation: _translation,
    );
    try {
      await Clipboard.setData(ClipboardData(text: text));
      if (mounted) _flash(l10n.arb.nowPlayingLyricsPosterCopied);
    } catch (e) {
      if (mounted) _flash(l10n.arb.nowPlayingCopyFailed(e), error: true);
    }
  }

  Future<Uint8List?> _render() async {
    final boundary =
        _boundary.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) return null;
    final image = await boundary.toImage(pixelRatio: 3.0);
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      return data?.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  }

  String _fileName() {
    final base = [
      widget.title,
      widget.artist,
    ].where((s) => s.trim().isNotEmpty).join(' - ');
    final safe = base.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F]'), '_').trim();
    final trimmed = safe.length > 80 ? safe.substring(0, 80) : safe;
    return '${trimmed.isEmpty ? 'lyrics' : trimmed} (${_aspect.name}).png';
  }

  Future<bool> _saveBytes(String fileName, Uint8List bytes) async {
    final l10n = context.l10n;
    try {
      final saved = await FilePicker.saveFile(
        dialogTitle: l10n.arb.nowPlayingLyricsPosterSaveImage,
        fileName: fileName,
        bytes: bytes,
        mimeType: 'image/png',
      );
      return saved != null;
    } on UnimplementedError {
      return _saveToFallbackDir(fileName, bytes);
    } on MissingPluginException {
      return _saveToFallbackDir(fileName, bytes);
    }
  }

  Future<bool> _saveToFallbackDir(String fileName, Uint8List bytes) async {
    final dir =
        await getDownloadsDirectory() ??
        await getApplicationDocumentsDirectory();
    final target = File('${dir.path}${Platform.pathSeparator}$fileName');
    await target.writeAsBytes(bytes, flush: true);
    return true;
  }

  Future<void> _save() async {
    if (_saving) return;
    final l10n = context.l10n;
    setState(() => _saving = true);
    try {
      final bytes = await _render();
      if (bytes == null) throw StateError('no boundary');
      final saved = await _saveBytes(_fileName(), bytes);
      if (saved && mounted) {
        _flash(l10n.arb.nowPlayingLyricsPosterSaved);
      }
    } catch (_) {
      if (mounted) {
        _flash(l10n.arb.nowPlayingLyricsPosterSaveFailed, error: true);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final artwork = ref.watch(trackArtworkProvider(widget.trackId)).value;
    final card = LyricsPosterCard(
      key: const ValueKey('lyrics-poster.card'),
      lines: _lines,
      title: widget.title,
      artist: widget.artist,
      theme: _theme,
      aspect: _aspect,
      artworkHash: artwork?.hash,
      palette: artwork?.palette,
      placeholderSeed: widget.trackId,
      showTranslation: _translation && _hasTranslation,
    );
    final preview = _Preview(
      child: RepaintBoundary(key: _boundary, child: card),
    );
    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= LyricsPosterSheet.wideBreakpoint;
        final header = _Header(
          title: context.l10n.arb.nowPlayingShareLyricsTitle,
          subtitle: _limitHit
              ? context.l10n.arb.nowPlayingLyricsPosterLimit(
                  lyricsPosterMaxLines,
                )
              : context.l10n.arb.nowPlayingLyricsPosterPickLines(
                  lyricsPosterMaxLines,
                ),
          warn: _limitHit,
          onClose: wide ? () => Navigator.of(context).maybePop() : null,
        );
        final footer = _Footer(
          wide: wide,
          status: _status,
          statusError: _statusError,
          saving: _saving,
          onCopy: _selected.isEmpty ? null : _copy,
          onSave: _selected.isEmpty ? null : _save,
        );
        final options = _Options(
          theme: _theme,
          aspect: _aspect,
          showTranslationToggle: _hasTranslation,
          translation: _translation,
          onTheme: (t) => setState(() => _theme = t),
          onAspect: (a) => setState(() => _aspect = a),
          onTranslation: (v) => setState(() => _translation = v),
        );
        final picker = _LinePicker(
          lines: _candidates,
          selected: _selected,
          showTranslation: _translation && _hasTranslation,
          onToggle: _toggle,
        );
        if (wide) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              header,
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(
                          LekisSpacing.xl,
                          0,
                          LekisSpacing.md,
                          0,
                        ),
                        child: preview,
                      ),
                    ),
                    SizedBox(
                      width: 320,
                      child: Padding(
                        padding: const EdgeInsets.only(right: LekisSpacing.md),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            options,
                            const SizedBox(height: LekisSpacing.sm),
                            _LinesLabel(count: _selected.length),
                            Expanded(child: picker),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              footer,
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            header,
            Expanded(
              flex: 5,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: LekisSpacing.xl,
                ),
                child: preview,
              ),
            ),
            const SizedBox(height: LekisSpacing.sm),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: LekisSpacing.md),
              child: options,
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: LekisSpacing.md),
              child: _LinesLabel(count: _selected.length),
            ),
            Expanded(
              flex: 4,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: LekisSpacing.md,
                ),
                child: picker,
              ),
            ),
            footer,
          ],
        );
      },
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.title,
    required this.subtitle,
    required this.warn,
    this.onClose,
  });

  final String title;
  final String subtitle;
  final bool warn;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        LekisSpacing.xl,
        onClose == null ? 0 : LekisSpacing.lg,
        onClose == null ? LekisSpacing.xl : LekisSpacing.sm,
        LekisSpacing.md,
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleLarge,
                ),
                const SizedBox(height: LekisSpacing.xxs),
                AnimatedDefaultTextStyle(
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : LekisMotion.fast,
                  style: (theme.textTheme.bodySmall ?? const TextStyle())
                      .copyWith(
                        color: warn ? colors.danger : colors.onSurfaceVariant,
                      ),
                  child: Text(
                    subtitle,
                    key: const ValueKey('lyrics-poster.hint'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
          if (onClose != null)
            IconButton(
              tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
              style: LekisButtonStyles.compactIcon(context),
              onPressed: onClose,
              icon: const Icon(Icons.close_rounded),
            ),
        ],
      ),
    );
  }
}

/// The card scaled to fit its pane, on a soft well.
class _Preview extends StatelessWidget {
  const _Preview({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.lekisColors;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceVariant.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(LekisRadius.lg),
      ),
      child: Padding(
        padding: const EdgeInsets.all(LekisSpacing.md),
        child: Center(
          child: FittedBox(
            fit: BoxFit.contain,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(LekisRadius.xl),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x33000000),
                    blurRadius: 24,
                    offset: Offset(0, 10),
                  ),
                ],
              ),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

class _Options extends StatelessWidget {
  const _Options({
    required this.theme,
    required this.aspect,
    required this.showTranslationToggle,
    required this.translation,
    required this.onTheme,
    required this.onAspect,
    required this.onTranslation,
  });

  final LyricsPosterTheme theme;
  final LyricsPosterAspect aspect;
  final bool showTranslationToggle;
  final bool translation;
  final ValueChanged<LyricsPosterTheme> onTheme;
  final ValueChanged<LyricsPosterAspect> onAspect;
  final ValueChanged<bool> onTranslation;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n.arb;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            for (final t in LyricsPosterTheme.values)
              Expanded(
                child: _ThemeSwatch(
                  key: ValueKey('lyrics-poster.theme.${t.name}'),
                  theme: t,
                  label: switch (t) {
                    LyricsPosterTheme.albumGradient =>
                      l10n.nowPlayingLyricsPosterThemeAlbum,
                    LyricsPosterTheme.frostedGlass =>
                      l10n.nowPlayingLyricsPosterThemeGlass,
                    LyricsPosterTheme.braunEditorial =>
                      l10n.nowPlayingLyricsPosterThemeEditorial,
                    LyricsPosterTheme.darkOled =>
                      l10n.nowPlayingLyricsPosterThemeOled,
                  },
                  selected: t == theme,
                  onTap: () => onTheme(t),
                ),
              ),
          ],
        ),
        const SizedBox(height: LekisSpacing.sm),
        Row(
          children: [
            Expanded(
              child: LekisSegmentedControl<LyricsPosterAspect>(
                key: const ValueKey('lyrics-poster.aspect'),
                segments: [
                  LekisSegmentItem(
                    value: LyricsPosterAspect.square,
                    label: l10n.nowPlayingLyricsPosterSquare,
                    icon: Icons.crop_square_rounded,
                  ),
                  LekisSegmentItem(
                    value: LyricsPosterAspect.story,
                    label: l10n.nowPlayingLyricsPosterStory,
                    icon: Icons.crop_portrait_rounded,
                  ),
                ],
                selected: aspect,
                onSelected: onAspect,
              ),
            ),
          ],
        ),
        if (showTranslationToggle)
          LekisSwitchListTile(
            key: const ValueKey('lyrics-poster.translation'),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: LekisSpacing.xs,
            ),
            secondary: const Icon(Icons.translate_rounded),
            title: Text(
              l10n.nowPlayingLyricsPosterTranslation,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            value: translation,
            onChanged: onTranslation,
          ),
      ],
    );
  }
}

/// A tiny chip of each look: its background with two lines of “ink”.
class _ThemeSwatch extends StatelessWidget {
  const _ThemeSwatch({
    super.key,
    required this.theme,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final LyricsPosterTheme theme;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.lekisColors;
    final textTheme = Theme.of(context).textTheme;
    final (Decoration fill, Color ink, Color accent) = switch (theme) {
      LyricsPosterTheme.albumGradient => (
        BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              colors.accent,
              Color.lerp(colors.accent, Colors.black, 0.7)!,
            ],
          ),
        ),
        const Color(0xFFF8F5FC),
        colors.accentSoft,
      ),
      LyricsPosterTheme.frostedGlass => (
        BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              colors.aurora.withValues(alpha: 0.85),
              colors.accent.withValues(alpha: 0.7),
            ],
          ),
        ),
        const Color(0xFFFFFFFF),
        const Color(0x66FFFFFF),
      ),
      LyricsPosterTheme.braunEditorial => (
        const BoxDecoration(color: Color(0xFFF6F2E7)),
        const Color(0xFF2B2823),
        const Color(0xFFFF781C),
      ),
      LyricsPosterTheme.darkOled => (
        const BoxDecoration(color: Color(0xFF000000)),
        const Color(0xFFFFFFFF),
        const Color(0x66FFFFFF),
      ),
    };
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(LekisRadius.md),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: LekisSpacing.xs,
            vertical: LekisSpacing.xs,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedContainer(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : LekisMotion.fast,
                height: 40,
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(LekisRadius.md),
                  border: Border.all(
                    color: selected ? colors.accent : colors.outline,
                    width: selected ? 2 : 1,
                  ),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(LekisRadius.sm),
                  child: DecoratedBox(
                    decoration: fill,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: LekisSpacing.sm,
                        vertical: LekisSpacing.sm,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          FractionallySizedBox(
                            widthFactor: 0.8,
                            child: _Ink(color: ink, height: 3),
                          ),
                          const SizedBox(height: 3),
                          FractionallySizedBox(
                            widthFactor: 0.5,
                            child: _Ink(color: accent, height: 3),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: LekisSpacing.xs),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: textTheme.labelSmall?.copyWith(
                  color: selected ? colors.accent : colors.onSurfaceVariant,
                  fontWeight: selected ? FontWeight.w600 : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Ink extends StatelessWidget {
  const _Ink({required this.color, required this.height});

  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) => Container(
    height: height,
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(LekisRadius.pill),
    ),
  );
}

class _LinesLabel extends StatelessWidget {
  const _LinesLabel({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        LekisSpacing.xs,
        LekisSpacing.xs,
        LekisSpacing.xs,
        LekisSpacing.xs,
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              context.l10n.arb.nowPlayingLyricsPosterLines,
              style: theme.textTheme.labelLarge?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
          Text(
            '$count/$lyricsPosterMaxLines',
            key: const ValueKey('lyrics-poster.count'),
            style: theme.textTheme.labelMedium?.copyWith(
              color: colors.onSurfaceVariant,
              fontFeatures: LekisText.tabularFigures,
            ),
          ),
        ],
      ),
    );
  }
}

class _LinePicker extends StatelessWidget {
  const _LinePicker({
    required this.lines,
    required this.selected,
    required this.showTranslation,
    required this.onToggle,
  });

  final List<LyricsPosterLine> lines;
  final Set<int> selected;
  final bool showTranslation;
  final ValueChanged<int> onToggle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    final full = selected.length >= lyricsPosterMaxLines;
    return ListView.builder(
      key: const ValueKey('lyrics-poster.lines'),
      primary: false,
      padding: const EdgeInsets.only(bottom: LekisSpacing.sm),
      itemCount: lines.length,
      itemBuilder: (context, i) {
        final line = lines[i];
        final on = selected.contains(i);
        final dimmed = full && !on;
        final translation = showTranslation ? line.translation : null;
        return Semantics(
          button: true,
          selected: on,
          child: InkWell(
            key: ValueKey('lyrics-poster.line-$i'),
            borderRadius: BorderRadius.circular(LekisRadius.sm),
            onTap: () => onToggle(i),
            child: AnimatedContainer(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : LekisMotion.fast,
              margin: const EdgeInsets.symmetric(vertical: 1),
              padding: const EdgeInsets.symmetric(
                horizontal: LekisSpacing.sm,
                vertical: LekisSpacing.sm,
              ),
              decoration: BoxDecoration(
                color: on ? colors.accentSoft : null,
                borderRadius: BorderRadius.circular(LekisRadius.sm),
              ),
              child: Opacity(
                opacity: dimmed ? 0.45 : 1,
                child: Row(
                  children: [
                    Icon(
                      on
                          ? Icons.check_circle_rounded
                          : Icons.radio_button_unchecked_rounded,
                      size: 20,
                      color: on ? colors.accent : colors.onSurfaceVariant,
                    ),
                    const SizedBox(width: LekisSpacing.sm),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            line.text,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: on ? FontWeight.w600 : null,
                            ),
                          ),
                          if (translation != null)
                            Text(
                              translation,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Footer extends StatelessWidget {
  const _Footer({
    required this.wide,
    required this.status,
    required this.statusError,
    required this.saving,
    required this.onCopy,
    required this.onSave,
  });

  /// Desktop dialog: buttons on the right, status to their left. Phones:
  /// two equal buttons with the status above them.
  final bool wide;
  final String? status;
  final bool statusError;
  final bool saving;
  final VoidCallback? onCopy;
  final VoidCallback? onSave;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    final l10n = context.l10n.arb;
    final status = this.status;
    final copy = OutlinedButton.icon(
      key: const ValueKey('lyrics-poster.copy'),
      onPressed: onCopy,
      icon: const Icon(Icons.format_quote_rounded),
      label: Text(
        l10n.nowPlayingLyricsPosterCopyText,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
    final save = FilledButton.icon(
      key: const ValueKey('lyrics-poster.save'),
      onPressed: saving ? null : onSave,
      icon: saving
          ? const SizedBox.square(
              dimension: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.download_rounded),
      label: Text(
        l10n.nowPlayingLyricsPosterSaveImage,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
    final statusLine = AnimatedSwitcher(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : LekisMotion.fast,
      child: status == null
          ? const SizedBox.shrink()
          : Row(
              key: ValueKey(status),
              mainAxisSize: wide ? MainAxisSize.max : MainAxisSize.min,
              children: [
                Icon(
                  statusError
                      ? Icons.error_outline_rounded
                      : Icons.check_circle_outline_rounded,
                  size: 16,
                  color: statusError ? colors.danger : colors.aurora,
                ),
                const SizedBox(width: LekisSpacing.xs),
                Flexible(
                  child: Text(
                    status,
                    key: const ValueKey('lyrics-poster.status'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: statusError
                          ? colors.danger
                          : colors.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
    );
    const padding = EdgeInsets.fromLTRB(
      LekisSpacing.xl,
      LekisSpacing.sm,
      LekisSpacing.xl,
      LekisSpacing.lg,
    );
    if (wide) {
      return Padding(
        padding: padding,
        child: Row(
          children: [
            Expanded(child: statusLine),
            const SizedBox(width: LekisSpacing.sm),
            Flexible(child: copy),
            const SizedBox(width: LekisSpacing.sm),
            Flexible(child: save),
          ],
        ),
      );
    }
    return Padding(
      padding: padding,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(child: statusLine),
          if (status != null) const SizedBox(height: LekisSpacing.xs),
          Row(
            children: [
              Expanded(child: copy),
              const SizedBox(width: LekisSpacing.sm),
              Expanded(child: save),
            ],
          ),
        ],
      ),
    );
  }
}
