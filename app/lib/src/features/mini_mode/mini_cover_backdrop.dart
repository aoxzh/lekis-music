import 'package:material_ui/material_ui.dart';

import '../../shell/nav_icon.dart' show lekisReduceMotion;
import '../../theme/theme.dart';
import '../player/widgets/current_track.dart';

/// 桌面迷你播放器封面背景层：
/// * 方形模式：完整无遮挡圆角唱片封面 + 柔和专辑氛围投影；
/// * 全景模式：封面平滑铺满左侧大半幅，通过五段平滑渐变自然融入右侧氛围底色，无生硬接缝。
class MiniCoverBackdrop extends StatelessWidget {
  const MiniCoverBackdrop({
    super.key,
    required this.panorama,
    required this.thumbnail,
    required this.width,
    required this.inset,
    this.surfaceColor,
    this.accentColor,
  });

  final bool panorama;
  final double thumbnail;
  final double width;
  final double inset;
  final Color? surfaceColor;
  final Color? accentColor;

  @override
  Widget build(BuildContext context) {
    final surface = surfaceColor ?? context.lekisColors.surfaceElevated;
    final accent = accentColor ?? context.lekisColors.accent;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final duration = lekisReduceMotion(context)
        ? Duration.zero
        : LekisMotion.normal;
    final artRadius = panorama ? 0.0 : (thumbnail >= 72 ? 12.0 : 8.0);

    return IgnorePointer(
      child: ExcludeSemantics(
        child: Stack(
          alignment: Alignment.centerLeft,
          children: [
            // 封面本体（方形 / 全景平滑展开）
            AnimatedPositioned(
              duration: duration,
              curve: Curves.easeOutCubic,
              left: panorama ? 0 : inset,
              width: panorama ? width : thumbnail,
              height: panorama ? width : thumbnail,
              child: DecoratedBox(
                decoration: panorama
                    ? const BoxDecoration()
                    : BoxDecoration(
                        borderRadius: BorderRadius.circular(artRadius),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(
                              alpha: isDark ? 0.42 : 0.16,
                            ),
                            blurRadius: 14,
                            offset: const Offset(0, 5),
                          ),
                          BoxShadow(
                            color: accent.withValues(
                              alpha: isDark ? 0.24 : 0.14,
                            ),
                            blurRadius: 20,
                            spreadRadius: -4,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                child: CurrentArtwork(radius: artRadius),
              ),
            ),

            // 全景模式五段顺滑过渡遮罩，确保右侧文字与控件高对比可读
            if (panorama)
              Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                width: width + 2,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        surface.withValues(alpha: isDark ? 0.10 : 0.04),
                        surface.withValues(alpha: isDark ? 0.22 : 0.12),
                        surface.withValues(alpha: isDark ? 0.68 : 0.62),
                        surface.withValues(alpha: 0.96),
                        surface,
                      ],
                      stops: const [0.0, 0.34, 0.62, 0.84, 1.0],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
