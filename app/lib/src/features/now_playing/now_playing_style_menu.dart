import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/features/now_playing/now_playing_style.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

/// 正在播放页 / 歌词页通用的「切换播放样式」弹出菜单按钮：
/// 支持随时在「封面 / 磁带 / 随身听卡座 / CD 机」四种样式间一键切换。
class NowPlayingStyleMenuButton extends ConsumerWidget {
  const NowPlayingStyleMenuButton({
    super.key,
    this.iconColor,
    this.iconSize = 20,
    this.showLabel = false,
    this.buttonSize,
  });

  final Color? iconColor;
  final double iconSize;

  /// 宽屏顶栏展示“当前样式图标 + 样式名 + 下拉箭头”胶囊，消除纯图标语义不明。
  final bool showLabel;

  /// 纯图标模式下的按钮宽高（默认 `LekisSizes.touchTargetMin`，紧凑面板可对齐邻近按钮尺寸）。
  final double? buttonSize;

  static IconData iconFor(NowPlayingStyle style) => switch (style) {
    NowPlayingStyle.cover => Icons.image_outlined,
    NowPlayingStyle.cassette => Icons.voicemail_rounded,
    NowPlayingStyle.walkman => Icons.radio_outlined,
    NowPlayingStyle.cdPlayer => Icons.disc_full_outlined,
  };

  static String labelFor(L10n l10n, NowPlayingStyle style) => switch (style) {
    NowPlayingStyle.cover => l10n.styleCover,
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
        ref
            .read(nowPlayingStyleProvider.notifier)
            .set(style)
            .catchError((_) {});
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
      child: showLabel
          ? Container(
              height: 36,
              padding: const EdgeInsets.symmetric(horizontal: LekisSpacing.md),
              decoration: BoxDecoration(
                color: (iconColor ?? scheme.onSurface).withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(LekisRadius.pill),
                border: Border.all(
                  color: (iconColor ?? scheme.onSurface).withValues(
                    alpha: 0.18,
                  ),
                  width: 0.85,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    iconFor(current),
                    size: 17,
                    color: iconColor ?? scheme.onSurface,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    labelFor(l10n, current),
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: iconColor ?? scheme.onSurface,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(width: 2),
                  Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: 16,
                    color: (iconColor ?? scheme.onSurface).withValues(
                      alpha: 0.72,
                    ),
                  ),
                ],
              ),
            )
          : SizedBox(
              width: buttonSize ?? LekisSizes.touchTargetMin,
              height: buttonSize ?? LekisSizes.touchTargetMin,
              child: Center(
                child: Icon(
                  iconFor(current),
                  size: iconSize,
                  color: iconColor ?? scheme.onSurface,
                ),
              ),
            ),
    );
  }
}
