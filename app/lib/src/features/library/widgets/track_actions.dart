// Reusable loved / rating controls.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/features/library/library_actions.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/bridge/core_api.dart' as core;
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/platform/ui_profile.dart';
import 'package:lekis/src/shell/nav_icon.dart' show lekisReduceMotion;
import 'package:lekis/src/theme/tokens.dart';
import 'package:lekis/src/widgets/adaptive_panel.dart';
import 'package:material_ui/material_ui.dart';

void _showActionFailure(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

/// 心形收藏按钮：先本地变红，失败回滚。
class LovedButton extends ConsumerWidget {
  const LovedButton({
    super.key,
    required this.trackId,
    required this.initialLoved,
    this.size = 20,
    this.compact = true,
  });

  final int trackId;
  final bool initialLoved;
  final double size;

  /// 行内紧凑模式（36×36 触摸区）；Now Playing 用非紧凑模式。
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.lekisColors;
    final loved =
        ref.watch(lovedOverridesProvider.select((m) => m[trackId])) ??
        initialLoved;
    final mobile = UiProfile.current.isMobile;
    final targetSide = compact
        ? (mobile ? 44.0 : 36.0)
        : LekisSizes.touchTargetMin;
    return IconButton(
      tooltip: loved
          ? context.l10n.arb.libraryUnlike
          : context.l10n.arb.libraryLike,
      style: IconButton.styleFrom(
        padding: EdgeInsets.zero,
        minimumSize: Size.square(targetSide),
        fixedSize: compact && !mobile ? Size.square(targetSide) : null,
        tapTargetSize: mobile
            ? MaterialTapTargetSize.padded
            : MaterialTapTargetSize.shrinkWrap,
        visualDensity: mobile ? VisualDensity.standard : VisualDensity.compact,
      ),
      onPressed: () async {
        final ok = await ref
            .read(libraryActionsProvider)
            .setLoved(trackId, !loved);
        if (!ok && context.mounted) {
          _showActionFailure(
            context,
            context.l10n.arb.libraryFailedToUpdateFavoritePlease,
          );
        }
      },
      icon: AnimatedSwitcher(
        duration: lekisReduceMotion(context)
            ? Duration.zero
            : _heartPopDuration,
        reverseDuration: lekisReduceMotion(context)
            ? Duration.zero
            : LekisMotion.fast,
        transitionBuilder: _heartTransition,
        child: Icon(
          loved ? Icons.favorite_rounded : Icons.favorite_border_rounded,
          key: ValueKey(loved),
          size: size,
          color: loved ? colors.accent : colors.onSurfaceVariant,
        ),
      ),
    );
  }

  static const Duration _heartPopDuration = Duration(milliseconds: 280);

  /// A filled heart pops in (0.7 → 1.15 → 1, no wobble); everything else
  /// just cross-fades.
  static final Animatable<double> _pop = TweenSequence<double>([
    TweenSequenceItem(
      tween: Tween(
        begin: 0.7,
        end: 1.15,
      ).chain(CurveTween(curve: Curves.easeOutCubic)),
      weight: 55,
    ),
    TweenSequenceItem(
      tween: Tween(
        begin: 1.15,
        end: 1.0,
      ).chain(CurveTween(curve: Curves.easeInOutCubic)),
      weight: 45,
    ),
  ]);

  static Widget _heartTransition(Widget child, Animation<double> animation) {
    final fade = FadeTransition(opacity: animation, child: child);
    if (child.key != const ValueKey(true)) return fade;
    return ScaleTransition(scale: _pop.animate(animation), child: fade);
  }
}

/// 0~5 星评分。点击当前星级会清除评分。
class RatingStars extends ConsumerWidget {
  const RatingStars({
    super.key,
    required this.trackId,
    required this.initialRating,
    this.size = 20,
    this.compact = true,
  });

  final int trackId;
  final int? initialRating;
  final double size;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.lekisColors;
    final rating = ratingOf(ref, trackId, initialRating) ?? 0;
    final mobile = UiProfile.current.isMobile;
    final targetSide = mobile ? 44.0 : (compact ? 30.0 : 36.0);
    final starStyle = IconButton.styleFrom(
      padding: EdgeInsets.zero,
      minimumSize: Size.square(targetSide),
      fixedSize: !mobile && compact ? Size.square(targetSide) : null,
      tapTargetSize: mobile
          ? MaterialTapTargetSize.padded
          : MaterialTapTargetSize.shrinkWrap,
      visualDensity: mobile ? VisualDensity.standard : VisualDensity.compact,
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var star = 1; star <= 5; star++)
          IconButton(
            tooltip: star == rating
                ? context.l10n.arb.libraryClearRating
                : context.l10n.arb.libraryStars(star),
            style: starStyle,
            onPressed: () async {
              final next = star == rating ? null : star;
              final ok = await ref
                  .read(libraryActionsProvider)
                  .setRating(trackId, next);
              if (!ok && context.mounted) {
                _showActionFailure(
                  context,
                  context.l10n.arb.libraryFailedToUpdateRatingPlease,
                );
              }
            },
            icon: Icon(
              star <= rating ? Icons.star_rounded : Icons.star_border_rounded,
              size: size,
              color: star <= rating
                  ? colors.accent
                  : colors.onSurfaceVariant.withValues(alpha: 0.6),
            ),
          ),
      ],
    );
  }
}

/// 从曲目行菜单打开评分面板。
Future<void> showTrackRatingSheet(
  BuildContext context, {
  required int trackId,
  String? title,
}) => showLekisSheet<void>(
  context,
  // Content-sized: the sheet hugs the title line and the stars.
  heightFactor: null,
  builder: (_) => _RatingSheet(trackId: trackId, title: title),
);

class _RatingSheet extends ConsumerStatefulWidget {
  const _RatingSheet({required this.trackId, this.title});

  final int trackId;
  final String? title;

  @override
  ConsumerState<_RatingSheet> createState() => _RatingSheetState();
}

class _RatingSheetState extends ConsumerState<_RatingSheet> {
  late Future<TrackDto> _future;

  @override
  void initState() {
    super.initState();
    _future = core.getTrack(trackId: widget.trackId);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    return FutureBuilder<TrackDto>(
      future: _future,
      builder: (context, snapshot) => Padding(
        padding: const EdgeInsets.fromLTRB(
          LekisSpacing.xl,
          0,
          LekisSpacing.xl,
          LekisSpacing.xxl,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.l10n.arb.libraryRate,
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: LekisSpacing.xs),
            if (widget.title != null)
              Text(
                widget.title!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            const SizedBox(height: LekisSpacing.lg),
            if (snapshot.connectionState == ConnectionState.waiting)
              // The sheet sizes to its content, so keep the loading state at
              // the height of the star row instead of filling the window.
              const SizedBox(
                height: LekisSizes.touchTargetMin,
                child: Center(child: CircularProgressIndicator()),
              )
            else if (snapshot.hasError)
              Text(
                context.l10n.arb.libraryLoadFailed2(
                  describeCoreError(snapshot.error!),
                ),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              )
            else
              RatingStars(
                trackId: widget.trackId,
                initialRating: snapshot.data!.rating?.toInt(),
                size: 32,
                compact: false,
              ),
          ],
        ),
      ),
    );
  }
}
