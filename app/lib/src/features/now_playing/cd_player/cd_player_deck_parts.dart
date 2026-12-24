part of 'cd_player_deck_view.dart';

/// 机身外壳倒角光影绘制器：模拟顶部/左侧亮边与底部/右侧 3D 厚度折边。
class _ChassisBevelPainter extends CustomPainter {
  const _ChassisBevelPainter({
    required this.palette,
    required this.cornerRadius,
    this.roundLeft = true,
    this.roundRight = true,
  });

  final CdPlayerPalette palette;
  final double cornerRadius;
  final bool roundLeft;
  final bool roundRight;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndCorners(
      rect.deflate(0.75),
      topLeft: roundLeft ? Radius.circular(cornerRadius) : Radius.zero,
      bottomLeft: roundLeft ? Radius.circular(cornerRadius) : Radius.zero,
      topRight: roundRight ? Radius.circular(cornerRadius) : Radius.zero,
      bottomRight: roundRight ? Radius.circular(cornerRadius) : Radius.zero,
    );

    // 底部与右侧物理厚度渐暗（底沿立体倒角）
    canvas.drawRect(
      Rect.fromLTWH(0, size.height * 0.94, size.width, size.height * 0.06),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.transparent,
            palette.chassisAoShadow.withValues(alpha: 0.65),
          ],
        ).createShader(
          Rect.fromLTWH(0, size.height * 0.94, size.width, size.height * 0.06),
        ),
    );

    // 顶部与左侧细锐高光描边
    canvas.drawRRect(
      rrect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            palette.chassisRimHighlight,
            Colors.transparent,
            palette.chassisAoShadow,
          ],
          stops: const [0.0, 0.46, 1.0],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_ChassisBevelPainter old) =>
      old.palette != palette || old.cornerRadius != cornerRadius;
}

/// 桌面底栏轻蚀刻细线进度条（支持点按与横向拖拽精准定位，保持博朗克制美学）。
class _CdDeskProgressBar extends StatefulWidget {
  const _CdDeskProgressBar({
    required this.palette,
    required this.progress,
    required this.onSeek,
  });

  final CdPlayerPalette palette;
  final double progress;
  final ValueChanged<double> onSeek;

  @override
  State<_CdDeskProgressBar> createState() => _CdDeskProgressBarState();
}

class _CdDeskProgressBarState extends State<_CdDeskProgressBar> {
  double? _dragFraction;

  void _updateAt(double localX, double width) {
    if (width <= 0) return;
    setState(() => _dragFraction = (localX / width).clamp(0.0, 1.0));
  }

  @override
  Widget build(BuildContext context) {
    final value = (_dragFraction ?? widget.progress).clamp(0.0, 1.0);
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 320),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final w = constraints.maxWidth;
          return GestureDetector(
            key: const ValueKey('cd-player.progress'),
            behavior: HitTestBehavior.opaque,
            onTapDown: (d) {
              if (w <= 0) return;
              widget.onSeek((d.localPosition.dx / w).clamp(0.0, 1.0));
            },
            onHorizontalDragStart: (d) => _updateAt(d.localPosition.dx, w),
            onHorizontalDragUpdate: (d) => _updateAt(d.localPosition.dx, w),
            onHorizontalDragEnd: (_) {
              final target = _dragFraction;
              setState(() => _dragFraction = null);
              if (target != null) widget.onSeek(target);
            },
            onHorizontalDragCancel: () => setState(() => _dragFraction = null),
            child: SizedBox(
              height: 34,
              child: Center(
                child: Stack(
                  clipBehavior: Clip.none,
                  alignment: Alignment.centerLeft,
                  children: [
                    Container(
                      height: 2.6,
                      width: w,
                      decoration: BoxDecoration(
                        color: widget.palette.deskText.withValues(alpha: 0.22),
                        borderRadius: BorderRadius.circular(1.3),
                      ),
                    ),
                    Container(
                      height: 2.6,
                      width: w * value,
                      decoration: BoxDecoration(
                        color: widget.palette.accentOrange,
                        borderRadius: BorderRadius.circular(1.3),
                      ),
                    ),
                    Positioned(
                      left: (w * value - (_dragFraction != null ? 6.0 : 4.0))
                          .clamp(0.0, math.max(0.0, w - 8.0)),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 90),
                        width: _dragFraction != null ? 12 : 8,
                        height: _dragFraction != null ? 12 : 8,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: widget.palette.accentOrange,
                          border: Border.all(
                            color: Colors.white.withValues(
                              alpha: _dragFraction != null ? 0.85 : 0.45,
                            ),
                            width: 1.0,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: widget.palette.accentOrange.withValues(
                                alpha: _dragFraction != null ? 0.45 : 0.0,
                              ),
                              blurRadius: _dragFraction != null ? 8 : 0,
                              spreadRadius: _dragFraction != null ? 1.5 : 0,
                            ),
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.28),
                              blurRadius: 3,
                              offset: const Offset(0, 1),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// CD 机桌面歌词浮层卡片（与浅木/胡桃木桌面融合的磨砂玻璃卡片）。
class _CdLyricsCard extends StatelessWidget {
  const _CdLyricsCard({
    required this.palette,
    required this.trackId,
    required this.lowPower,
  });

  final CdPlayerPalette palette;
  final int? trackId;
  final bool lowPower;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: palette.isDarkDesk
            ? const Color(0xD91A1410)
            : const Color(0xE0261C14),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.14),
          width: 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.30),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: Theme(
          data: lekisOnMediaTheme(
            scene: const Color(0xFF1A1410),
            foreground: const Color(0xFFF8F5FC),
            accent: palette.accentOrange,
            onAccent: const Color(0xFF1A1410),
          ),
          child: LyricsView(
            key: ValueKey('cd-lyrics-$trackId'),
            trackId: trackId,
            compact: true,
            lowPower: lowPower,
          ),
        ),
      ),
    );
  }
}
