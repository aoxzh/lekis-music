part of 'lyrics_poster_sheet.dart';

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
