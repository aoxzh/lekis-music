part of 'lyrics_view.dart';

/// Persists a track's lyrics timing offset (overridable in widget tests).
typedef LyricsOffsetSetter = Future<void> Function(int trackId, int offsetMs);

final lyricsOffsetSetterProvider = Provider<LyricsOffsetSetter>(
  (_) =>
      (trackId, offsetMs) =>
          core.setLyricsOffset(trackId: trackId, offsetMs: offsetMs),
);

/// Compact pill toggle in the lyrics toolbar to open/collapse the inline
/// ±0.5s lyrics offset bar on demand without leaving Now Playing.
class _LyricsOffsetToggleButton extends StatelessWidget {
  const _LyricsOffsetToggleButton({
    required this.offsetMs,
    required this.expanded,
    required this.onPressed,
  });

  final int offsetMs;
  final bool expanded;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.lekisColors;
    final surface = context.lekisSurface;
    final theme = Theme.of(context);
    final active = offsetMs != 0;
    final highlighted = active || expanded;
    final label = active
        ? '${offsetMs > 0 ? '+' : ''}${(offsetMs / 1000).toStringAsFixed(1)}s'
        : '±0.5s';
    final bg = highlighted
        ? Color.alphaBlend(colors.accentSoft, colors.surfaceElevated)
        : colors.surfaceElevated.withValues(alpha: 0.90);
    final fg = highlighted
        ? theme.colorScheme.onSecondaryContainer
        : colors.onSurfaceVariant;

    return Tooltip(
      message: context.l10n.arb.nowPlayingLyricsTimingOffset,
      child: Material(
        key: const ValueKey('lyrics.offset-toggle-surface'),
        color: bg,
        elevation: 0,
        shape: StadiumBorder(
          side: BorderSide(
            color: highlighted
                ? colors.accent.withValues(alpha: 0.55)
                : (surface.onMedia ? surface.panelBorder : colors.outline),
          ),
        ),
        child: InkWell(
          key: const ValueKey('lyrics.offset-toggle'),
          customBorder: const StadiumBorder(),
          onTap: onPressed,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: LekisSpacing.sm + LekisSpacing.xxs,
              vertical: LekisSpacing.xs + LekisSpacing.xxs,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.tune_rounded, size: 15, color: fg),
                const SizedBox(width: LekisSpacing.xs),
                Text(
                  label,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: fg,
                    fontWeight: FontWeight.w600,
                    fontFeatures: LekisText.tabularFigures,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Opt-in offset control over synced lyrics (shown when
/// [SettingKeys.lyricsOffsetBar] is enabled): nudge the timestamps without
/// opening the lyrics editor.
class _LyricsOffsetBar extends ConsumerWidget {
  const _LyricsOffsetBar({required this.trackId, required this.offsetMs});

  final int trackId;
  final int offsetMs;

  Future<void> _set(BuildContext context, WidgetRef ref, int next) async {
    final container = ProviderScope.containerOf(context, listen: false);
    final value = next.clamp(-60000, 60000);
    try {
      await container.read(lyricsOffsetSetterProvider)(trackId, value);
      container.invalidate(lyricsProvider(trackId));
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
      key: const ValueKey('lyrics.offset-bar'),
      color: colors.surfaceElevated.withValues(alpha: 0.94),
      elevation: 0,
      shape: StadiumBorder(
        side: BorderSide(
          color: offsetMs != 0
              ? colors.accent.withValues(alpha: 0.45)
              : (surface.onMedia ? surface.panelBorder : colors.outline),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: LekisSpacing.xxs),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              key: const ValueKey('lyrics.offset-earlier'),
              tooltip: l10n.arb.nowPlayingLyricsN0N5sEarlier,
              style: LekisButtonStyles.compactIcon(context),
              onPressed: offsetMs >= 60000
                  ? null
                  : () => _set(context, ref, offsetMs + 500),
              icon: const Icon(Icons.fast_rewind_rounded),
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 52),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: LekisSpacing.xxs,
                ),
                child: Text(
                  label,
                  key: const ValueKey('lyrics.offset-value'),
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  softWrap: false,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: offsetMs != 0
                        ? theme.colorScheme.onSecondaryContainer
                        : theme.colorScheme.onSurface,
                    fontWeight: FontWeight.w600,
                    fontFeatures: LekisText.tabularFigures,
                  ),
                ),
              ),
            ),
            IconButton(
              key: const ValueKey('lyrics.offset-later'),
              tooltip: l10n.arb.nowPlayingLyricsN0N5sLater,
              style: LekisButtonStyles.compactIcon(context),
              onPressed: offsetMs <= -60000
                  ? null
                  : () => _set(context, ref, offsetMs - 500),
              icon: const Icon(Icons.fast_forward_rounded),
            ),
            IconButton(
              key: const ValueKey('lyrics.offset-reset'),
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
