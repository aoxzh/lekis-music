import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/features/now_playing/lyric_typography.dart';
import 'package:lekis/src/features/now_playing/lyrics_ai_translate.dart';
import 'package:lekis/src/features/now_playing/lyrics_classic.dart';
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
  });

  /// `null` when nothing is playing yet.
  final int? trackId;

  /// Smaller type for narrow windows.
  final bool compact;

  /// Reduce-motion / low-power: no springs, sparks or blur.
  final bool lowPower;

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
    final showOffsetBar =
        ref.watch(settingProvider(SettingKeys.lyricsOffsetBar)).value == 'true';
    final aiTranslateEnabled =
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
        onSearch: () => showLyricsEditor(context, ref, trackId),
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
            onSearch: () => showLyricsEditor(context, ref, trackId),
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
        final scale = (scaleValue ?? 1.0).clamp(0.7, 1.6);
        final style = base.copyWith(
          fontSize: (base.fontSize ?? 30) * (compact ? 0.8 : 1.0) * scale,
        );
        if (!display.synced) {
          return _PlainLyrics(
            key: const ValueKey('plain'),
            lyrics: display,
            style: style.copyWith(fontWeight: FontWeight.w600),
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
        if ((showSourceBadge && lyricsSource.isNotEmpty) || hasLyrics)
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

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_singBarOpen && widget.hasLyrics) ...[
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: const _LyricsSingSliderBar(),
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
                      if (widget.hasLyrics) ...[
                        _LyricsSingButton(
                          expanded: _singBarOpen,
                          onPressed: () =>
                              setState(() => _singBarOpen = !_singBarOpen),
                        ),
                        const SizedBox(width: LekisSpacing.xs),
                        _LyricsShareButton(
                          trackId: widget.trackId,
                          lyrics: widget.shareableLyrics,
                        ),
                      ],
                      if (widget.hasLyrics && widget.aiTranslateEnabled) ...[
                        const SizedBox(width: LekisSpacing.xs),
                        LyricsAiTranslateButton(
                          trackId: widget.trackId,
                          hasCached: widget.aiHasCached,
                          active: widget.aiActive,
                        ),
                      ],
                      if (widget.hasLyrics &&
                          widget.showOffsetBar &&
                          widget.synced) ...[
                        const SizedBox(width: LekisSpacing.xs),
                        _LyricsOffsetBar(
                          trackId: widget.trackId,
                          offsetMs: widget.offsetMs,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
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
    final amount = ref.watch(vocalReductionProvider);
    final active = amount > VocalReductionNotifier.activeThreshold;

    return Material(
      color: (active || expanded)
          ? colors.accentSoft.withValues(alpha: 0.92)
          : colors.surfaceElevated.withValues(alpha: 0.90),
      elevation: 0,
      shape: StadiumBorder(
        side: BorderSide(
          color: (active || expanded)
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
          color: (active || expanded) ? colors.accent : colors.onSurfaceVariant,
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
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: LekisSpacing.xs),
                SizedBox(
                  width: 34,
                  child: Text(
                    '${(amount * 100).round()}%',
                    textAlign: TextAlign.end,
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

/// Small always-available offset control over synced lyrics: nudge the
/// timestamps without opening the lyrics editor.
class _LyricsOffsetBar extends ConsumerWidget {
  const _LyricsOffsetBar({required this.trackId, required this.offsetMs});

  final int trackId;
  final int offsetMs;

  Future<void> _set(BuildContext context, WidgetRef ref, int next) async {
    final value = next.clamp(-60000, 60000);
    try {
      await core.setLyricsOffset(trackId: trackId, offsetMs: value);
      ref.invalidate(lyricsProvider(trackId));
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              context.l10n.arb.nowPlayingFailedToAdjustLyricsOffset(
                describeCoreErrorDetail(e),
              ),
            ),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.lekisColors;
    final theme = Theme.of(context);
    final seconds = (offsetMs / 1000).toStringAsFixed(1);
    final label = '${offsetMs >= 0 ? '+' : ''}${seconds}s';
    final l10n = context.l10n;
    final surface = context.lekisSurface;
    return Material(
      color: colors.surfaceElevated.withValues(alpha: 0.90),
      elevation: 0,
      shape: StadiumBorder(
        side: BorderSide(
          color: surface.onMedia ? surface.panelBorder : colors.outline,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: LekisSpacing.xxs),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: l10n.arb.nowPlayingLyricsN0N5sEarlier,
              style: LekisButtonStyles.compactIcon(context),
              onPressed: offsetMs >= 60000
                  ? null
                  : () => _set(context, ref, offsetMs + 500),
              icon: const Icon(Icons.fast_rewind_rounded),
            ),
            SizedBox(
              width: 48,
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurface,
                  fontFeatures: LekisText.tabularFigures,
                ),
              ),
            ),
            IconButton(
              tooltip: l10n.arb.nowPlayingLyricsN0N5sLater,
              style: LekisButtonStyles.compactIcon(context),
              onPressed: offsetMs <= -60000
                  ? null
                  : () => _set(context, ref, offsetMs - 500),
              icon: const Icon(Icons.fast_forward_rounded),
            ),
            IconButton(
              tooltip: l10n.arb.nowPlayingResetLyricsOffset,
              style: LekisButtonStyles.compactIcon(context),
              onPressed: offsetMs == 0 ? null : () => _set(context, ref, 0),
              icon: const Icon(Icons.restart_alt_rounded),
            ),
          ],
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
    stops: [0, 0.12, 0.85, 1],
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
  const _PlainLyrics({super.key, required this.lyrics, required this.style});
  final ParsedLyrics lyrics;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return _edgeFade(
      child: SingleChildScrollView(
        primary: false,
        padding: const EdgeInsets.symmetric(
          horizontal: LekisSpacing.xl,
          vertical: LekisSpacing.xxxl,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              context.l10n.arb.nowPlayingLyricsAreNotSyncedWith,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurface.withValues(
                  alpha: LekisType.lyricsInactiveOpacity,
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
                  fontSize: (style.fontSize ?? 30) * 0.75,
                  height: 1.5,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
