import 'package:flutter/foundation.dart';
import 'package:lekis/src/features/sources/local_auto_scanner.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/rust/api/error.dart';
import 'package:lekis/src/shell/app_shell.dart';
import 'package:lekis/src/theme/tokens.dart';
import 'package:lekis/src/widgets/brand_mark.dart';
import 'package:lekis/src/widgets/mascot.dart';
import 'package:material_ui/material_ui.dart';

export 'package:lekis/src/widgets/mascot.dart'
    show LekisMascot, LekisMascotPose;

/// Shared empty / first-run state: a quiet moonrise instead of a bare icon.
class LekisEmptyState extends StatelessWidget {
  const LekisEmptyState({
    super.key,
    required this.title,
    this.message = '',
    this.eyebrow,
    this.action,
    this.maxWidth = 420,
    this.mascot,
    this.mascotSize = 128,
  });

  final String title;
  final String message;
  final String? eyebrow;
  final Widget? action;
  final double maxWidth;

  /// Shows this mascot pose instead of the brand mark. See [LekisMascotPose]
  /// for which pose fits which mood.
  final LekisMascotPose? mascot;
  final double mascotSize;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(LekisSpacing.xl),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (mascot case final pose?)
                LekisMascot(
                  key: const ValueKey('empty-state.mascot'),
                  pose: pose,
                  size: mascotSize,
                )
              else
                const _Moonrise(),
              if (eyebrow != null) ...[
                const SizedBox(height: LekisSpacing.xl),
                Text(
                  eyebrow!.toUpperCase(),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.moon,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 1.6,
                  ),
                ),
              ],
              const SizedBox(height: LekisSpacing.sm),
              Text(
                title,
                style: theme.textTheme.headlineMedium?.copyWith(
                  color: theme.colorScheme.onSurface,
                  letterSpacing: -0.2,
                ),
                textAlign: TextAlign.center,
              ),
              if (message.isNotEmpty) ...[
                const SizedBox(height: LekisSpacing.md),
                Text(
                  message,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                    height: 1.55,
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
              if (action != null) ...[
                const SizedBox(height: LekisSpacing.xl),
                action!,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Just the brand mark: no halo, frame or badges around it. Static, so it
/// costs nothing to keep on screen.
class _Moonrise extends StatelessWidget {
  const _Moonrise();

  /// Side of the mark in empty states.
  static const double size = 104;

  @override
  Widget build(BuildContext context) => const LekisBrandMark(
    key: ValueKey('empty-state.mark'),
    size: size,
    ring: false,
  );
}

class LibraryEmptyState extends StatelessWidget {
  const LibraryEmptyState({
    super.key,
    this.title,
    this.message,
    this.mascot = LekisMascotPose.jumping,
  });

  final String? title;
  final String? message;

  /// Defaults to the waving jump: this is the "welcome, let's start" state.
  final LekisMascotPose mascot;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return LekisEmptyState(
      mascot: mascot,
      eyebrow: l10n.arb.libraryGetStarted,
      title: title ?? l10n.arb.libraryYourLibraryIsEmpty,
      message: message ?? l10n.arb.libraryAddALocalFolderNas,
      action: Wrap(
        alignment: WrapAlignment.center,
        spacing: LekisSpacing.sm,
        runSpacing: LekisSpacing.sm,
        children: [
          FilledButton.icon(
            onPressed: () => AppShell.openAddSource(context),
            icon: const Icon(Icons.add_rounded),
            label: Text(l10n.arb.sourcesAddSource),
          ),
          const AutoScanLocalMusicButton(filled: false),
        ],
      ),
    );
  }
}

/// Generic error with retry.
class LoadErrorView extends StatelessWidget {
  const LoadErrorView({super.key, required this.error, this.onRetry});

  final Object error;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = context.lekisColors;
    final l10n = context.l10n;
    final detail = error is CoreError
        ? (kDebugMode
              ? '${(error as CoreError).kind.name}: ${(error as CoreError).detail}'
              : l10n.arb.libraryCoreReturnedAnError)
        : '$error';
    debugPrint('load failed: $detail');
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(LekisSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const LekisMascot(
              key: ValueKey('load-error.mascot'),
              pose: LekisMascotPose.thinking,
              size: 96,
            ),
            const SizedBox(height: LekisSpacing.md),
            Text(
              l10n.arb.libraryLoadFailed,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: LekisSpacing.sm),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.danger.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(LekisRadius.md),
                  border: Border.all(
                    color: colors.danger.withValues(alpha: 0.22),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: LekisSpacing.md,
                    vertical: LekisSpacing.sm,
                  ),
                  child: Text(
                    detail,
                    textAlign: TextAlign.center,
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ),
            if (onRetry != null) ...[
              const SizedBox(height: LekisSpacing.lg),
              OutlinedButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh_rounded),
                label: Text(l10n.arb.actionRetry),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
