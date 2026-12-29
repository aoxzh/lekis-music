import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/features/library/widgets/artwork.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/shell/nav_icon.dart' show lekisReduceMotion;
import 'package:lekis/src/theme/theme.dart';
import 'package:lekis/src/widgets/marquee_text.dart';
import 'package:material_ui/material_ui.dart';

/// Artwork of the current track; cross-fades on track change.
class CurrentArtwork extends ConsumerWidget {
  const CurrentArtwork({super.key, this.radius});

  final double? radius;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hash = ref.watch(currentArtworkProvider.select((a) => a.value?.hash));
    final trackMeta = ref.watch(
      currentTrackProvider.select(
        (a) => a.value == null ? null : (a.value!.id, a.value!.title),
      ),
    );
    final reduceMotion = lekisReduceMotion(context);
    return AnimatedSwitcher(
      duration: reduceMotion ? Duration.zero : LekisMotion.normal,
      child: ArtworkImage(
        key: ValueKey(hash),
        hash: hash,
        radius: radius,
        placeholderSeed: trackMeta?.$1.hashCode ?? 0,
        placeholderLabel: trackMeta?.$2,
      ),
    );
  }
}

/// Title + artist of the current track.
class CurrentTrackText extends ConsumerWidget {
  const CurrentTrackText({
    super.key,
    this.titleStyle,
    this.subtitleStyle,
    this.alignment = CrossAxisAlignment.start,
  });

  final TextStyle? titleStyle;
  final TextStyle? subtitleStyle;
  final CrossAxisAlignment alignment;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final meta = ref.watch(
      currentTrackProvider.select((a) {
        final t = a.value;
        if (t == null) return null;
        return (t.title, t.artists.join(' / '), t.albumTitle);
      }),
    );
    final title = meta?.$1 ?? context.l10n.notPlaying;
    final subtitle = meta == null
        ? ''
        : [
            meta.$2,
            ?meta.$3,
          ].where((s) => s.isNotEmpty).join(' — ');
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: alignment,
      children: [
        LekisMarqueeText(
          title,
          active: meta != null,
          style: titleStyle ?? theme.textTheme.titleSmall,
        ),
        if (subtitle.isNotEmpty)
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style:
                subtitleStyle ??
                theme.textTheme.bodySmall?.copyWith(
                  color: context.lekisColors.onSurfaceVariant,
                ),
          ),
      ],
    );
  }
}
