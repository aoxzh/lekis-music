import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/features/now_playing/lyric_typography.dart';
import 'package:lekis/src/features/now_playing/lyrics_ai_translate.dart';
import 'package:lekis/src/features/now_playing/lyrics_classic.dart';

export 'package:lekis/src/features/now_playing/lyrics_classic.dart'
    show LyricsPresentation, formatLyricTimestamp;
import 'package:lekis/src/features/now_playing/lyrics_editor_sheet.dart';
import 'package:lekis/src/features/now_playing/lyrics_parser.dart';
import 'package:lekis/src/features/now_playing/lyrics_poster_sheet.dart';
import 'package:lekis/src/features/now_playing/lyrics_stage.dart';
import 'package:lekis/src/features/now_playing/lyrics_ensemble.dart';
import 'package:lekis/src/features/now_playing/lyrics_stage_settings.dart';
import 'package:lekis/src/features/now_playing/now_playing_providers.dart';
import 'package:lekis/src/features/now_playing/vocal_reduction_provider.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/settings/settings_providers.dart';
import 'package:lekis/src/features/sources/common.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/bridge/core_api.dart' as core;
import 'package:lekis/src/bridge/dto.dart' show LyricsFormatDto;
import 'package:lekis/src/theme/theme.dart';
import 'package:lekis/src/widgets/lekis_slider.dart';
import 'package:material_ui/material_ui.dart';

part 'lyrics_offset_controls.dart';

/// Lyrics for [trackId]: the Apple Music-style classic view (default), the
/// opt-in word-by-word stage, plain text, or an empty state.
///
/// The searching / empty / error states are centred in the pane (a lyrics
/// pane never shows up as a big blank area).
class LyricsView extends ConsumerWidget {
  const LyricsView({
    super.key,
    required this.trackId,
    this.compact = false,
    this.lowPower = false,
    this.presentation = LyricsPresentation.classic,
  });

  /// `null` when nothing is playing yet.
  final int? trackId;

  /// Smaller type for narrow windows.
  final bool compact;

  /// Reduce-motion / low-power: no springs, sparks or blur.
  final bool lowPower;

  /// Visual presentation profile (defaults to Classic Now Playing).
  final LyricsPresentation presentation;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final trackId = this.trackId;
    if (trackId == null) {
      return _Message(
        key: const ValueKey('idle'),
        icon: Icons.lyrics_outlined,
        title: l10n.noLyrics,
        detail: l10n.arb.nowPlayingLyricsWillAppearOncePlayback,
      );
    }
    // Keep the next track's lyrics warm while this pane is visible.
    ref.watch(lyricsPrefetchProvider);
    final lyrics = ref.watch(lyricsProvider(trackId));
    final lyricsStyle = ref.watch(lyricsStyleProvider);
    final showSourceBadge =
        ref.watch(settingProvider(SettingKeys.lyricsSourceBadge)).value ==
        'true';
    final showSingButton =
        ref.watch(settingProvider(SettingKeys.lyricsSingButton)).value ==
        'true';
    final showShareButton =
        ref.watch(settingProvider(SettingKeys.lyricsShareButton)).value ==
        'true';
    final libraryTrack = isLibraryTrackId(trackId);
    final showOffsetBar =
        libraryTrack &&
        ref.watch(settingProvider(SettingKeys.lyricsOffsetBar)).value == 'true';
    final aiTranslateEnabled =
        libraryTrack &&
        ref.watch(settingProvider(SettingKeys.lyricsTranslatorEnabled)).value ==
            'true';
    final aiTranslation = aiTranslateEnabled
        ? ref.watch(lyricsAiTranslationProvider(trackId)).value
        : null;
    final aiHidden = ref.watch(lyricsAiHiddenTracksProvider).contains(trackId);
    final theme = Theme.of(context);
    var synced = false;
    var hasLyrics = false;
    var aiActive = false;
    var offsetMs = 0;
    var lyricsSource = '';
    LyricsFormatDto? lyricsFormat;
    ParsedLyrics? shareableLyrics;
    final Widget body = lyrics.when(
      // An online lookup can take a few seconds; local ones are instant, so
      // the searching state only appears after a short pause.
      loading: () => const _Searching(key: ValueKey('loading')),
      error: (e, _) => _Message(
        key: const ValueKey('error'),
        icon: Icons.lyrics_outlined,
        title: l10n.noLyrics,
        detail: l10n.arb.nowPlayingSomethingWentWrongWhileFetching,
        onSearch: isLibraryTrackId(trackId)
            ? () => showLyricsEditor(context, ref, trackId)
            : null,
      ),
      data: (parsed) {
        // Lyrics made only of blank / instrumental lines would render as an
        // empty stage.
        if (parsed == null || parsed.lines.every((l) => l.isInstrumental)) {
          return _Message(
            key: const ValueKey('empty'),
            icon: Icons.lyrics_outlined,
            title: l10n.noLyrics,
            detail: l10n.arb.nowPlayingNoLyricsSelectedCheckAvailable,
            onSearch: isLibraryTrackId(trackId)
                ? () => showLyricsEditor(context, ref, trackId)
                : null,
          );
        }
        hasLyrics = true;
        synced = parsed.synced;
        offsetMs = parsed.offsetMs;
        lyricsSource = parsed.source;
        lyricsFormat = parsed.format;
        final showTranslation =
            ref.watch(settingProvider(SettingKeys.lyricsTranslation)).value !=
            'false';
        final effectiveParsed =
            (showTranslation && aiTranslation != null && !aiHidden)
            ? parseAiTranslatedLyrics(parsed, aiTranslation)
            : parsed;
        shareableLyrics = effectiveParsed;
        aiActive = showTranslation && aiTranslation != null && !aiHidden;
        final display =
            showTranslation ||
                lyricsStyle == LyricsStyle.ensemble && effectiveParsed.synced
            ? effectiveParsed
            : ParsedLyrics(
                lines: [
                  for (final line in effectiveParsed.lines)
                    LyricLine(line.startMs, line.text, words: line.words),
                ],
                synced: effectiveParsed.synced,
                offsetMs: effectiveParsed.offsetMs,
                source: effectiveParsed.source,
                format: effectiveParsed.format,
              );
        final base = LekisText.lyricsActive.copyWith(
          color: theme.colorScheme.onSurface,
        );
        final scaleValue = double.tryParse(
          ref.watch(settingProvider(SettingKeys.lyricsFontScale)).value ?? '',
        );
        final scale = (scaleValue ?? 1.0).clamp(0.7, 2.0);
        final isCdLiner = presentation == LyricsPresentation.cdLiner;
        final style = base.copyWith(
          fontSize: isCdLiner
              ? (compact ? 20.0 : 22.0) * scale
              : (base.fontSize ?? 30) * (compact ? 0.8 : 1.0) * scale,
        );
        if (!display.synced) {
          return _PlainLyrics(
            key: const ValueKey('plain'),
            lyrics: display,
            style: style.copyWith(
              fontWeight: isCdLiner ? FontWeight.w400 : FontWeight.w600,
            ),
            presentation: presentation,
          );
        }
        if (lyricsStyle == LyricsStyle.ensemble) {
          return EnsembleLyrics(
            key: ValueKey('ensemble-$trackId'),
            lyrics: effectiveParsed,
            style: style,
            translation: showTranslation,
            reduceMotion: lowPower,
          );
        }
        // 经典视图是默认；只有用户显式选了舞台样式才走逐字舞台。
        final stageStyle = lyricsStyle.stage;
        if (stageStyle == null) {
          return ClassicLyrics(
            key: ValueKey('classic-$trackId'),
            lyrics: display,
            style: style,
            compact: compact,
            lowPower: lowPower,
            presentation: presentation,
            fontScale: scale,
          );
        }
        return LyricsStage(
          key: ValueKey('stage-$trackId'),
          lyrics: display,
          style: stageStyle,
          sparks: ref.watch(lyricsSparksProvider),
          baseStyle: style,
          compact: compact,
          lowPower: lowPower,
        );
      },
    );
    // Searching → lyrics / empty cross-fades instead of popping in.
    //
    // No floating edit button over the first lyric line any more: 编辑歌词
    // lives in the title row's “更多” menu (now_playing_library_actions).
    final showToolbar =
        (showSourceBadge && lyricsSource.isNotEmpty) ||
        (hasLyrics &&
            (showSingButton ||
                showShareButton ||
                aiTranslateEnabled ||
                (synced && showOffsetBar)));
    return Stack(
      fit: StackFit.expand,
      children: [
        AnimatedSwitcher(
          duration: lowPower || MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : LekisMotion.normal,
          layoutBuilder: (current, previous) =>
              Stack(fit: StackFit.expand, children: [...previous, ?current]),
          child: body,
        ),
        if (showToolbar)
          Positioned(
            left: LekisSpacing.md,
            right: LekisSpacing.md,
            bottom: LekisSpacing.md,
            child: _LyricsToolbarOverlay(
              trackId: trackId,
              hasLyrics: hasLyrics,
              synced: synced,
              offsetMs: offsetMs,
              showSourceBadge: showSourceBadge,
              lyricsSource: lyricsSource,
              lyricsFormat: lyricsFormat,
              shareableLyrics: shareableLyrics,
              showSingButton: showSingButton,
              showShareButton: showShareButton,
              aiTranslateEnabled: aiTranslateEnabled,
              aiHasCached: aiTranslation != null,
              aiActive: aiActive,
              showOffsetBar: showOffsetBar,
            ),
          ),
      ],
    );
  }
}

/// Bottom overlay toolbar for lyrics: source badge, Sing vocal reduction
/// toggle + inline slider bar, share card, AI translation, and offset nudge.
class _LyricsToolbarOverlay extends ConsumerStatefulWidget {
  const _LyricsToolbarOverlay({
    required this.trackId,
    required this.hasLyrics,
    required this.synced,
    required this.offsetMs,
    required this.showSourceBadge,
    required this.lyricsSource,
    required this.lyricsFormat,
    required this.shareableLyrics,
    required this.showSingButton,
    required this.showShareButton,
    required this.aiTranslateEnabled,
    required this.aiHasCached,
    required this.aiActive,
    required this.showOffsetBar,
  });

  final int trackId;
  final bool hasLyrics;
  final bool synced;
  final int offsetMs;
  final bool showSourceBadge;
  final String lyricsSource;
  final LyricsFormatDto? lyricsFormat;
  final ParsedLyrics? shareableLyrics;
  final bool showSingButton;
  final bool showShareButton;
  final bool aiTranslateEnabled;
  final bool aiHasCached;
  final bool aiActive;
  final bool showOffsetBar;

  @override
  ConsumerState<_LyricsToolbarOverlay> createState() =>
      _LyricsToolbarOverlayState();
}

class _LyricsToolbarOverlayState extends ConsumerState<_LyricsToolbarOverlay> {
  bool _singBarOpen = false;
  late bool _offsetBarOpen = widget.showOffsetBar;

  @override
  void didUpdateWidget(covariant _LyricsToolbarOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.showSingButton && _singBarOpen) {
      _singBarOpen = false;
    }
    if (oldWidget.showOffsetBar != widget.showOffsetBar) {
      _offsetBarOpen = widget.showOffsetBar;
      if (_offsetBarOpen) _singBarOpen = false;
    }
  }

  void _toggleSingBar() {
    setState(() {
      _singBarOpen = !_singBarOpen;
      if (_singBarOpen) _offsetBarOpen = false;
    });
  }

  void _toggleOffsetBar() {
    setState(() {
      _offsetBarOpen = !_offsetBarOpen;
      if (_offsetBarOpen) _singBarOpen = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final actions = <Widget>[
      if (widget.hasLyrics && widget.showSingButton)
        _LyricsSingButton(expanded: _singBarOpen, onPressed: _toggleSingBar),
      if (widget.hasLyrics && widget.showShareButton)
        _LyricsShareButton(
          trackId: widget.trackId,
          lyrics: widget.shareableLyrics,
        ),
      if (widget.hasLyrics && widget.aiTranslateEnabled)
        LyricsAiTranslateButton(
          trackId: widget.trackId,
          hasCached: widget.aiHasCached,
          active: widget.aiActive,
        ),
      if (widget.hasLyrics && widget.synced && widget.showOffsetBar)
        _LyricsOffsetToggleButton(
          offsetMs: widget.offsetMs,
          expanded: _offsetBarOpen,
          onPressed: _toggleOffsetBar,
        ),
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_singBarOpen && widget.hasLyrics && widget.showSingButton) ...[
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: const RepaintBoundary(child: _LyricsSingSliderBar()),
            ),
          ),
          const SizedBox(height: LekisSpacing.xs),
        ],
        if (_offsetBarOpen &&
            widget.hasLyrics &&
            widget.synced &&
            widget.showOffsetBar) ...[
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerEnd,
              child: _LyricsOffsetBar(
                trackId: widget.trackId,
                offsetMs: widget.offsetMs,
              ),
            ),
          ),
          const SizedBox(height: LekisSpacing.xs),
        ],
        Row(
          children: [
            if (widget.showSourceBadge && widget.lyricsSource.isNotEmpty)
              Flexible(
                child: _LyricsSourceBadge(
                  source: widget.lyricsSource,
                  format: widget.lyricsFormat,
                ),
              ),
            if (actions.isNotEmpty) ...[
              const SizedBox(width: LekisSpacing.xs),
              Expanded(
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerEnd,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (var i = 0; i < actions.length; i++) ...[
                          if (i > 0) const SizedBox(width: LekisSpacing.xs),
                          actions[i],
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

/// Compact pill button in the lyrics toolbar to toggle the inline Sing slider.
class _LyricsSingButton extends ConsumerWidget {
  const _LyricsSingButton({required this.expanded, required this.onPressed});

  final bool expanded;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.lekisColors;
    final surface = context.lekisSurface;
    final theme = Theme.of(context);
    final amount = ref.watch(vocalReductionProvider);
    final active = amount > VocalReductionNotifier.activeThreshold;
    final highlighted = active || expanded;

    return Material(
      color: highlighted
          ? Color.alphaBlend(colors.accentSoft, colors.surfaceElevated)
          : colors.surfaceElevated.withValues(alpha: 0.90),
      elevation: 0,
      shape: StadiumBorder(
        side: BorderSide(
          color: highlighted
              ? colors.accent.withValues(alpha: 0.55)
              : (surface.onMedia ? surface.panelBorder : colors.outline),
        ),
      ),
      child: IconButton(
        key: const ValueKey('lyrics.sing-button'),
        tooltip: context.l10n.arb.nowPlayingSingMode,
        style: LekisButtonStyles.compactIcon(context),
        onPressed: onPressed,
        icon: Icon(
          active ? Icons.mic_off_rounded : Icons.mic_none_rounded,
          size: 16,
          color: highlighted
              ? theme.colorScheme.onSecondaryContainer
              : colors.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// Inline compact Sing vocal attenuation bar shown above the lyrics toolbar.
class _LyricsSingSliderBar extends ConsumerWidget {
  const _LyricsSingSliderBar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final arb = context.l10n.arb;
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    final surface = context.lekisSurface;
    final amount = ref.watch(vocalReductionProvider);
    final notifier = ref.read(vocalReductionProvider.notifier);
    final active = amount > VocalReductionNotifier.activeThreshold;
    ref.watch(playbackOutputProvider);
    final sp = ref.read(playerActionsProvider).signalPath();
    final exclusiveBypass =
        sp != null && (sp.isBitPerfect || sp.outputMode == 'exclusive');

    return Material(
      key: const ValueKey('lyrics.sing-bar'),
      color: colors.surfaceElevated.withValues(alpha: 0.94),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(LekisRadius.lg),
        side: BorderSide(
          color: active
              ? colors.accent.withValues(alpha: 0.45)
              : (surface.onMedia ? surface.panelBorder : colors.outline),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: LekisSpacing.sm,
          vertical: LekisSpacing.xs,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                IconButton(
                  key: const ValueKey('lyrics.sing-toggle'),
                  tooltip: arb.nowPlayingSingMode,
                  style: LekisButtonStyles.compactIcon(context),
                  onPressed: notifier.toggle,
                  icon: Icon(
                    active ? Icons.mic_off_rounded : Icons.mic_none_rounded,
                    size: 16,
                    color: active ? colors.accent : colors.onSurfaceVariant,
                  ),
                ),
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
                      key: const ValueKey('lyrics.sing-slider'),
                      semanticLabel: arb.nowPlayingVocalReduction,
                      value: amount.clamp(0.0, 1.0),
                      min: 0.0,
                      max: 1.0,
                      dense: true,
                      label: '${(amount * 100).round()}%',
                      onChanged: notifier.setAmount,
                    ),
                  ),
                ),
                Text(
                  arb.nowPlayingVocalMax,
                  maxLines: 1,
                  softWrap: false,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: LekisSpacing.xs),
                ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 36),
                  child: Text(
                    '${(amount * 100).round()}%',
                    textAlign: TextAlign.end,
                    maxLines: 1,
                    softWrap: false,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: active ? colors.accent : colors.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                      fontFeatures: LekisText.tabularFigures,
                    ),
                  ),
                ),
              ],
            ),
            if (exclusiveBypass)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  LekisSpacing.xs,
                  0,
                  LekisSpacing.xs,
                  LekisSpacing.xxs,
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.info_outline_rounded,
                      size: 13,
                      color: colors.onSurfaceVariant,
                    ),
                    const SizedBox(width: LekisSpacing.xs),
                    Expanded(
                      child: Text(
                        arb.nowPlayingVocalExclusiveBypassHint,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Compact pill button in the lyrics toolbar to open the shareable lyrics card.
class _LyricsShareButton extends ConsumerWidget {
  const _LyricsShareButton({required this.trackId, this.lyrics});

  final int trackId;
  final ParsedLyrics? lyrics;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.lekisColors;
    final surface = context.lekisSurface;
    return Material(
      color: colors.surfaceElevated.withValues(alpha: 0.90),
      elevation: 0,
      shape: StadiumBorder(
        side: BorderSide(
          color: surface.onMedia ? surface.panelBorder : colors.outline,
        ),
      ),
      child: IconButton(
        key: const ValueKey('lyrics.share-card'),
        tooltip: context.l10n.arb.nowPlayingShareLyricsCard,
        style: LekisButtonStyles.compactIcon(context),
        onPressed: () => unawaited(
          openLyricsPoster(context, ref, trackId: trackId, lyrics: lyrics),
        ),
        icon: Icon(
          Icons.ios_share_rounded,
          size: 16,
          color: colors.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// Small provenance badge over the lyrics: embedded, sidecar, online, manual.
class _LyricsSourceBadge extends StatelessWidget {
  const _LyricsSourceBadge({required this.source, this.format});

  final String source;
  final LyricsFormatDto? format;

  @override
  Widget build(BuildContext context) {
    final colors = context.lekisColors;
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final sourceLabel = switch (source) {
      'embedded' => l10n.arb.nowPlayingEmbedded,
      'sidecar' => l10n.arb.nowPlayingSidecar,
      'lrclib' => l10n.arb.nowPlayingOnline,
      'manual' => l10n.arb.nowPlayingManual,
      _ => l10n.lyricsSourceName(source),
    };
    final formatLabel = switch (format) {
      LyricsFormatDto.lrc => 'LRC',
      LyricsFormatDto.enhancedLrc => 'Enhanced LRC',
      LyricsFormatDto.ttml => 'TTML',
      LyricsFormatDto.plain => 'Text',
      null => null,
    };
    final label = formatLabel == null
        ? sourceLabel
        : '$sourceLabel · $formatLabel';
    final surface = context.lekisSurface;
    return Material(
      color: colors.surfaceElevated.withValues(alpha: 0.90),
      elevation: 0,
      shape: StadiumBorder(
        side: BorderSide(
          color: surface.onMedia ? surface.panelBorder : colors.outline,
        ),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 220),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: LekisSpacing.sm,
            vertical: LekisSpacing.xxs,
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelSmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}

/// Soft top / bottom fade so lines dissolve into the edges.
Widget _edgeFade({required Widget child}) => ShaderMask(
  shaderCallback: (rect) => const LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    // Alpha-only mask; the hue is irrelevant.
    colors: [
      Color(0x00000000),
      Color(0xFF000000),
      Color(0xFF000000),
      Color(0x00000000),
    ],
    stops: [0.0, 0.08, 0.86, 1.0],
  ).createShader(rect),
  blendMode: BlendMode.dstIn,
  child: child,
);

/// Shown while the core looks for lyrics (sidecar, tags, then online).
class _Searching extends StatefulWidget {
  const _Searching({super.key});

  @override
  State<_Searching> createState() => _SearchingState();
}

class _SearchingState extends State<_Searching> {
  /// Below this, a spinner would only flicker.
  static const _delay = Duration(milliseconds: 350);

  Timer? _timer;
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer(_delay, () {
      if (mounted) setState(() => _visible = true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fg = Theme.of(context).colorScheme.onSurface;
    return AnimatedOpacity(
      opacity: _visible ? 1 : 0,
      duration: LekisMotion.normal,
      child: _LyricsState(
        leading: SizedBox.square(
          dimension: LekisSpacing.xl,
          child: CircularProgressIndicator(
            strokeWidth: LekisSpacing.xxs,
            color: fg.withValues(alpha: LekisType.lyricsInactiveOpacity * 2),
          ),
        ),
        title: context.l10n.arb.nowPlayingSearchingForLyrics,
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({
    super.key,
    required this.icon,
    required this.title,
    this.detail,
    this.onSearch,
  });

  final IconData icon;
  final String title;
  final String? detail;
  final VoidCallback? onSearch;

  @override
  Widget build(BuildContext context) {
    final fg = Theme.of(context).colorScheme.onSurface;
    return _LyricsState(
      leading: Icon(
        icon,
        size: LekisSpacing.xxxl,
        color: fg.withValues(alpha: LekisType.lyricsInactiveOpacity),
      ),
      title: title,
      detail: detail,
      action: onSearch == null
          ? null
          : TextButton(
              style: TextButton.styleFrom(foregroundColor: fg),
              onPressed: onSearch,
              child: Text(context.l10n.arb.nowPlayingFindLyricsVersions),
            ),
    );
  }
}

/// Shared layout of the searching / empty / error states: a 48 dp leading
/// slot, a title and optional detail and action, centred in the pane.
class _LyricsState extends StatelessWidget {
  const _LyricsState({
    required this.leading,
    required this.title,
    this.detail,
    this.action,
  });

  final Widget leading;
  final String title;
  final String? detail;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fg = theme.colorScheme.onSurface;
    final muted = fg.withValues(alpha: LekisType.lyricsInactiveOpacity * 2);
    return Center(
      child: SingleChildScrollView(
        primary: false,
        padding: const EdgeInsets.all(LekisSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox.square(
              dimension: LekisSpacing.xxxl,
              child: Center(child: leading),
            ),
            const SizedBox(height: LekisSpacing.md),
            Text(
              title,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium?.copyWith(color: muted),
            ),
            if (detail != null) ...[
              const SizedBox(height: LekisSpacing.xs),
              Text(
                detail!,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: fg.withValues(alpha: 0.68),
                ),
              ),
            ],
            if (action != null) ...[
              const SizedBox(height: LekisSpacing.md),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}

/// Unsynced lyrics: static, selectable, a little smaller than synced ones.
class _PlainLyrics extends StatelessWidget {
  const _PlainLyrics({
    super.key,
    required this.lyrics,
    required this.style,
    this.presentation = LyricsPresentation.classic,
  });
  final ParsedLyrics lyrics;
  final TextStyle style;
  final LyricsPresentation presentation;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isCdLiner = presentation == LyricsPresentation.cdLiner;
    return _edgeFade(
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
        child: SingleChildScrollView(
          primary: false,
          padding: EdgeInsets.symmetric(
            horizontal: isCdLiner ? 20 : LekisSpacing.xl,
            vertical: isCdLiner ? LekisSpacing.xxl : LekisSpacing.xxxl,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                context.l10n.arb.nowPlayingLyricsAreNotSyncedWith,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurface.withValues(
                    alpha: isCdLiner ? 0.50 : LekisType.lyricsInactiveOpacity,
                  ),
                  letterSpacing: 1.2,
                ),
              ),
              const SizedBox(height: LekisSpacing.md),
              SelectableText(
                lyrics.lines.map((l) => l.text).join('\n'),
                style: lyricTextStyleFor(
                  lyrics.lines.map((l) => l.text).join('\n'),
                  style.copyWith(
                    fontSize:
                        (style.fontSize ?? 30) * (isCdLiner ? 0.85 : 0.75),
                    height: isCdLiner ? 1.65 : 1.5,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
