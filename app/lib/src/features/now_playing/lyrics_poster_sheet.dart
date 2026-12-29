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
import 'package:lekis/src/features/now_playing/lyrics_ai_translate.dart';
import 'package:lekis/src/features/now_playing/lyrics_parser.dart';
import 'package:lekis/src/features/now_playing/lyrics_poster_card.dart';
import 'package:lekis/src/features/now_playing/now_playing_providers.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/settings/settings_providers.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/layout/window_size.dart';
import 'package:lekis/src/platform/ui_profile.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:lekis/src/widgets/adaptive_panel.dart';
import 'package:lekis/src/widgets/lekis_glass_controls.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

part 'lyrics_poster_controls.dart';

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
  final showTranslation =
      ref.read(settingProvider(SettingKeys.lyricsTranslation)).value != 'false';
  final aiTranslateEnabled =
      ref.read(settingProvider(SettingKeys.lyricsTranslatorEnabled)).value ==
      'true';
  final aiTranslation = lyrics == null && aiTranslateEnabled
      ? ref.read(lyricsAiTranslationProvider(trackId)).value
      : null;
  final aiHidden = ref.read(lyricsAiHiddenTracksProvider).contains(trackId);
  final current = ref.read(currentTrackProvider).value;
  final playback = ref.read(playbackProvider);
  final positionMs = ref.read(positionProvider);
  try {
    var resolved = cached;
    if (resolved == null) {
      final dto = await core.lyrics(trackId: trackId);
      resolved = dto == null || dto.content.trim().isEmpty
          ? null
          : ParsedLyrics.parse(dto);
    }
    if (resolved == null || resolved.lines.every((l) => l.isInstrumental)) {
      snack(l10n.arb.nowPlayingNoLyricsForThisTrack);
      return;
    }
    if (lyrics == null &&
        showTranslation &&
        aiTranslation != null &&
        !aiHidden) {
      resolved = parseAiTranslatedLyrics(resolved, aiTranslation);
    }
    final track = current != null && current.id == trackId
        ? current
        : await core.getTrack(trackId: trackId);
    final active = playback.trackId == trackId
        ? resolved.indexAt(positionMs)
        : -1;
    if (!context.mounted) return;
    await showLyricsPosterSheet(
      context,
      trackId: trackId,
      title: track.title,
      artist: track.artists.where((a) => a.trim().isNotEmpty).join(' / '),
      lyrics: resolved,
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
