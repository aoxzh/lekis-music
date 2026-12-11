// 歌单封面：用户选过图就显示那张图；否则普通歌单自动拼贴最多 4 张曲目封面（2×2），
// 无可用封面时退回按歌单类型的图标方块。

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/features/library/library_providers.dart';
import 'package:lekis/src/features/library/widgets/artwork.dart';
import 'package:lekis/src/features/playlists/playlist_providers.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

class PlaylistCover extends ConsumerWidget {
  const PlaylistCover({
    super.key,
    required this.playlist,
    required this.size,
    required this.radius,
    required this.iconSize,
  });

  final PlaylistDto playlist;
  final double size;
  final double radius;
  final double iconSize;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final artworkId = playlist.artworkId;
    final hash = artworkId == null
        ? null
        : ref.watch(artworkByIdProvider(artworkId.toInt())).value?.hash;
    if (hash != null) {
      return SizedBox.square(
        dimension: size,
        child: ArtworkImage(hash: hash, radius: radius),
      );
    }

    if (artworkId == null && playlist.kind == PlaylistKindDto.static_) {
      final collageIds =
          ref.watch(playlistCollageProvider(playlist.id)).value ??
          const <int>[];
      if (collageIds.length == 1) {
        final singleHash = ref
            .watch(artworkByIdProvider(collageIds.first))
            .value
            ?.hash;
        if (singleHash != null) {
          return SizedBox.square(
            dimension: size,
            child: ArtworkImage(hash: singleHash, radius: radius),
          );
        }
      } else if (collageIds.length >= 2) {
        final slots = switch (collageIds.length) {
          2 => [collageIds[0], collageIds[1], collageIds[1], collageIds[0]],
          3 => [collageIds[0], collageIds[1], collageIds[2], collageIds[0]],
          _ => collageIds.take(4).toList(growable: false),
        };
        return _PlaylistCollageGrid(
          artworkIds: slots,
          size: size,
          radius: radius,
        );
      }
    }

    final colors = context.lekisColors;
    final smart = playlist.kind == PlaylistKindDto.smart;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: smart
            ? colors.accentSoft
            : colors.surfaceVariant.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(radius),
      ),
      child: Icon(
        smart ? Icons.auto_awesome_rounded : Icons.queue_music_rounded,
        size: iconSize,
        color: smart ? colors.accent : colors.onSurfaceVariant,
      ),
    );
  }
}

class _PlaylistCollageGrid extends StatelessWidget {
  const _PlaylistCollageGrid({
    required this.artworkIds,
    required this.size,
    required this.radius,
  });

  final List<int> artworkIds;
  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final colors = context.lekisColors;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Container(
        width: size,
        height: size,
        color: colors.surfaceVariant.withValues(alpha: 0.6),
        child: Column(
          children: [
            Expanded(
              child: Row(
                children: [
                  Expanded(child: _CollageCell(artworkId: artworkIds[0])),
                  const SizedBox(width: 1),
                  Expanded(child: _CollageCell(artworkId: artworkIds[1])),
                ],
              ),
            ),
            const SizedBox(height: 1),
            Expanded(
              child: Row(
                children: [
                  Expanded(child: _CollageCell(artworkId: artworkIds[2])),
                  const SizedBox(width: 1),
                  Expanded(child: _CollageCell(artworkId: artworkIds[3])),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CollageCell extends ConsumerWidget {
  const _CollageCell({required this.artworkId});

  final int artworkId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hash = ref.watch(artworkByIdProvider(artworkId)).value?.hash;
    if (hash == null) {
      return ColoredBox(
        color: context.lekisColors.surfaceVariant.withValues(alpha: 0.5),
      );
    }
    return ArtworkImage(hash: hash, radius: 0);
  }
}
