import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/features/now_playing/now_playing_style.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

/// 正在播放页 / 歌词页通用的「切换播放样式」弹出菜单按钮：
/// 支持随时在「封面 / 黑胶唱片 / 磁带 / 随身听卡座 / CD 机」五种样式间一键切换。
class NowPlayingStyleMenuButton extends ConsumerWidget {
  const NowPlayingStyleMenuButton({
    super.key,
    this.iconColor,
    this.iconSize = 22,
  });

  final Color? iconColor;
  final double iconSize;

  static IconData iconFor(NowPlayingStyle style) => switch (style) {
    NowPlayingStyle.cover => Icons.image_outlined,
    NowPlayingStyle.vinyl => Icons.album_outlined,
    NowPlayingStyle.cassette => Icons.voicemail_rounded,
    NowPlayingStyle.walkman => Icons.radio_outlined,
    NowPlayingStyle.cdPlayer => Icons.disc_full_outlined,
  };

  static String labelFor(L10n l10n, NowPlayingStyle style) => switch (style) {
    NowPlayingStyle.cover => l10n.styleCover,
    NowPlayingStyle.vinyl => l10n.styleVinyl,
    NowPlayingStyle.cassette => l10n.styleCassette,
    NowPlayingStyle.walkman => l10n.styleWalkman,
    NowPlayingStyle.cdPlayer => l10n.styleCdPlayer,
  };

  static ValueKey<String> itemKey(NowPlayingStyle style) =>
      ValueKey('now-playing.style-menu.${style.name}');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(nowPlayingStyleProvider);
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;

    return PopupMenuButton<NowPlayingStyle>(
      tooltip: l10n.nowPlayingStyle,
      initialValue: current,
      onSelected: (style) {
        ref.read(nowPlayingStyleProvider.notifier).set(style).catchError((_) {});
      },
      constraints: const BoxConstraints(minWidth: 184),
      itemBuilder: (context) => [
        for (final style in NowPlayingStyle.values)
          PopupMenuItem<NowPlayingStyle>(
            key: itemKey(style),
            value: style,
            child: Row(
              children: [
                Icon(
                  iconFor(style),
                  size: 19,
                  color: style == current ? scheme.primary : scheme.onSurface,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    labelFor(l10n, style),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: style == current
                          ? FontWeight.w600
                          : FontWeight.w400,
                      color: style == current
                          ? scheme.primary
                          : scheme.onSurface,
                    ),
                  ),
                ),
                if (style == current) ...[
                  const SizedBox(width: 8),
                  Icon(Icons.check_rounded, size: 18, color: scheme.primary),
                ],
              ],
            ),
          ),
      ],
      child: SizedBox(
        width: LekisSizes.touchTargetMin,
        height: LekisSizes.touchTargetMin,
        child: Center(
          child: Icon(
            Icons.style_outlined,
            size: iconSize,
            color: iconColor ?? scheme.onSurface,
          ),
        ),
      ),
    );
  }
}
