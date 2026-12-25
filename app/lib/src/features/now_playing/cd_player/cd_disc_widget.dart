import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:material_ui/material_ui.dart';

import 'cd_player_theme.dart';

part 'cd_disc_painters.dart';

/// 博朗 CD 机碟仓组件：
/// * 底层：光学拾音头与凹陷碟盘托架（掀盖或换碟时清晰可见）
/// * 中层：全出血封面丝印旋转层 + 世界空间静止的双对称彩虹衍射高光（`.spectrum`）+
///   聚碳酸酯透明内环（`.clear-ring`）+ 三爪机械卡扣中轴（`.hub`）
/// * 顶层：带 3D 透视掀盖动画（`rotateX`）与金属合页的茶色半透明亚克力上盖
class CdBayWidget extends StatefulWidget {
  const CdBayWidget({
    super.key,
    required this.cover,
    required this.isPlaying,
    required this.hasTrack,
    required this.lidOpen,
    required this.reducedMotion,
    required this.palette,
    required this.onToggleLid,
    required this.onTapDisc,
    required this.onSwipeNext,
    required this.onSwipePrevious,
    this.mountPulse = 0.0,
  });

  final Widget cover;
  final bool isPlaying;
  final bool hasTrack;
  final bool lidOpen;
  final bool reducedMotion;
  final CdPlayerPalette palette;
  final VoidCallback onToggleLid;
  final VoidCallback onTapDisc;
  final VoidCallback onSwipeNext;
  final VoidCallback onSwipePrevious;

  /// 换碟落盘动画进度（0 = 正常落位，1 = 刚抬起悬浮）。
  final double mountPulse;

  @override
  State<CdBayWidget> createState() => _CdBayWidgetState();
}

class _CdBayWidgetState extends State<CdBayWidget>
    with TickerProviderStateMixin {
  /// 约 24.5 RPM（~2.45 秒/圈，复刻便携 CD 机丝滑视觉转速）。
  static const double _targetOmega = 2.56;

  /// 启动加速时间常数（约 760ms 达稳态）。
  static const double _spinUpTau = 0.26;

  /// 停机滑行时间常数（约 1050ms 优雅停稳）。
  static const double _coastDownTau = 0.37;

  late final Ticker _ticker;
  final ValueNotifier<double> _angle = ValueNotifier<double>(0.0);
  double _omega = 0.0;
  Duration _lastElapsed = Duration.zero;
  double _dragDx = 0.0;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
    _syncMotor();
  }

  @override
  void didUpdateWidget(covariant CdBayWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isPlaying != widget.isPlaying ||
        oldWidget.reducedMotion != widget.reducedMotion) {
      _syncMotor();
    }
  }

  void _syncMotor() {
    if (widget.reducedMotion) {
      _omega = 0.0;
      _ticker.stop();
      _lastElapsed = Duration.zero;
      return;
    }
    if (widget.isPlaying) {
      if (!_ticker.isActive) {
        _lastElapsed = Duration.zero;
        _ticker.start();
      }
    } else if (_omega <= 0.01) {
      _omega = 0.0;
      _ticker.stop();
      _lastElapsed = Duration.zero;
    }
  }

  void _onTick(Duration elapsed) {
    final dt = _lastElapsed == Duration.zero
        ? 0.016
        : ((elapsed - _lastElapsed).inMicroseconds / 1e6).clamp(0.0, 0.05);
    _lastElapsed = elapsed;

    final target = (widget.isPlaying && !widget.reducedMotion)
        ? _targetOmega
        : 0.0;
    final tau = target > _omega ? _spinUpTau : _coastDownTau;
    _omega += (target - _omega) * (1.0 - math.exp(-dt / tau));

    if (target == 0.0 && _omega < 0.01) {
      _omega = 0.0;
      _ticker.stop();
      _lastElapsed = Duration.zero;
      return;
    }

    _angle.value = (_angle.value + _omega * dt) % (math.pi * 2);
  }

  @override
  void dispose() {
    _ticker.dispose();
    _angle.dispose();
    super.dispose();
  }

  void _handleHorizontalDragUpdate(DragUpdateDetails details) {
    if (!widget.lidOpen) return;
    setState(() {
      _dragDx = (_dragDx + details.delta.dx).clamp(-44.0, 44.0);
    });
  }

  void _handleHorizontalDragEnd(DragEndDetails details) {
    if (!widget.lidOpen) return;
    final v = details.primaryVelocity ?? 0.0;
    final dx = _dragDx;
    setState(() => _dragDx = 0.0);
    if (dx < -22 || v < -420) {
      widget.onSwipeNext();
    } else if (dx > 22 || v > 420) {
      widget.onSwipePrevious();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return LayoutBuilder(
      builder: (context, constraints) {
        final baySize = math.min(constraints.maxWidth, constraints.maxHeight);
        if (baySize <= 0) return const SizedBox.shrink();

        final discSize = baySize * 0.914;
        final printSize = discSize * 0.94;
        final hubSize = baySize * 0.132;
        final mountLift = widget.mountPulse.clamp(0.0, 1.0);
        final dragTilt = (_dragDx / baySize) * 0.22;
        final discTap = widget.lidOpen ? widget.onTapDisc : widget.onToggleLid;

        return SizedBox.square(
          dimension: baySize,
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              // 1. 光学拾音托盘（凹槽、导轨、蓝紫镀膜激光头）
              RepaintBoundary(
                child: CustomPaint(
                  size: Size.square(baySize),
                  painter: _CdTrayPainter(palette: widget.palette),
                ),
              ),

              // 2. CD 光盘本体（无曲目时展示裸露光学托盘与激光头；开盖后支持点按播停、左右轻划切碟与键盘操作）
              if (widget.hasTrack)
                Focus(
                  onKeyEvent: (_, event) {
                    if (event is! KeyDownEvent) return KeyEventResult.ignored;
                    final key = event.logicalKey;
                    if (key == LogicalKeyboardKey.enter ||
                        key == LogicalKeyboardKey.space) {
                      discTap();
                      return KeyEventResult.handled;
                    }
                    if (widget.lidOpen &&
                        key == LogicalKeyboardKey.arrowRight) {
                      widget.onSwipeNext();
                      return KeyEventResult.handled;
                    }
                    if (widget.lidOpen && key == LogicalKeyboardKey.arrowLeft) {
                      widget.onSwipePrevious();
                      return KeyEventResult.handled;
                    }
                    return KeyEventResult.ignored;
                  },
                  child: Semantics(
                    button: true,
                    label: widget.isPlaying
                        ? l10n.pick(
                            '正在旋转的 CD 光盘，点按暂停',
                            'Spinning CD disc, tap to pause',
                            zhTw: '正在旋轉的 CD 光碟，點按暫停',
                            ja: '回転中の CD ディスク、タップで一時停止',
                          )
                        : l10n.pick(
                            'CD 光盘，点按播放',
                            'CD disc, tap to play',
                            zhTw: 'CD 光碟，點按播放',
                            ja: 'CD ディスク、タップで再生',
                          ),
                    hint: widget.lidOpen
                        ? l10n.pick(
                            '左右滑动或按左右方向键切换曲目',
                            'Swipe or press left/right arrows to change track',
                            zhTw: '左右滑動或按左右方向鍵切換曲目',
                            ja: '左右スワイプまたは矢印キーで曲を切り替え',
                          )
                        : l10n.pick(
                            '点按打开亚克力舱盖',
                            'Tap to open acrylic lid',
                            zhTw: '點按開啟壓克力艙蓋',
                            ja: 'タップしてアクリル蓋を開く',
                          ),
                    onTap: discTap,
                    customSemanticsActions: widget.lidOpen
                        ? {
                            CustomSemanticsAction(
                              label: l10n.pick(
                                '上一首',
                                'Previous track',
                                zhTw: '上一首',
                                ja: '前の曲',
                              ),
                            ): widget.onSwipePrevious,
                            CustomSemanticsAction(
                              label: l10n.pick(
                                '下一首',
                                'Next track',
                                zhTw: '下一首',
                                ja: '次の曲',
                              ),
                            ): widget.onSwipeNext,
                          }
                        : null,
                    excludeSemantics: true,
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onTap: discTap,
                      onHorizontalDragUpdate: _handleHorizontalDragUpdate,
                      onHorizontalDragEnd: _handleHorizontalDragEnd,
                      child: Transform.translate(
                        offset: Offset(
                          _dragDx * 0.45,
                          -mountLift * baySize * 0.045,
                        ),
                        child: Transform.scale(
                          scale: 1.0 + mountLift * 0.045,
                          child: Transform.rotate(
                            angle: dragTilt,
                            child: SizedBox.square(
                              dimension: discSize,
                              child: Stack(
                                alignment: Alignment.center,
                                children: [
                                  RepaintBoundary(
                                    child: CustomPaint(
                                      size: Size.square(discSize),
                                      painter: _CdDiscBasePainter(
                                        lift: mountLift,
                                      ),
                                    ),
                                  ),
                                  RepaintBoundary(
                                    child: ValueListenableBuilder<double>(
                                      valueListenable: _angle,
                                      builder: (context, angle, child) =>
                                          Transform.rotate(
                                            angle: angle,
                                            child: child,
                                          ),
                                      child: SizedBox.square(
                                        dimension: printSize,
                                        child: ClipOval(
                                          child: ColorFiltered(
                                            colorFilter:
                                                const ColorFilter.matrix([
                                                  1.08,
                                                  0.03,
                                                  0.01,
                                                  0,
                                                  -14,
                                                  0.03,
                                                  1.08,
                                                  0.01,
                                                  0,
                                                  -14,
                                                  0.03,
                                                  0.03,
                                                  1.06,
                                                  0,
                                                  -14,
                                                  0,
                                                  0,
                                                  0,
                                                  1,
                                                  0,
                                                ]),
                                            child: widget.cover,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  const IgnorePointer(
                                    child: RepaintBoundary(
                                      child: CustomPaint(
                                        size: Size.infinite,
                                        painter: _CdOpticalOverlayPainter(),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                )
              else
                Semantics(
                  button: true,
                  label: l10n.pick(
                    '空 CD 碟仓，点按打开播放队列',
                    'Empty CD bay, tap to open queue',
                    zhTw: '空 CD 碟倉，點按開啟播放佇列',
                    ja: '空の CD トレイ、タップしてキューを開く',
                  ),
                  onTap: discTap,
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onTap: discTap,
                    child: const SizedBox.expand(),
                  ),
                ),

              // 3. 静止层：博朗经典三爪机械中轴卡扣（.hub）
              IgnorePointer(
                child: RepaintBoundary(
                  child: CustomPaint(
                    size: Size.square(hubSize),
                    painter: _CdSpindleHubPainter(
                      palette: widget.palette,
                      crispLatches: widget.lidOpen,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// 顶层 3D 茶色半透明亚克力上盖（单一连贯 3D 盖体，带后部双金属合页、动态窗光与厚边高光）。
///
/// 使用与机身高度归一化的透视矩阵（`0.055 / height`），确保无论手机还是桌面大屏，
/// 掀开后上盖都以紧凑真实的 ~95.5° 倾角停靠在后沿合页上方（高约机身 10%，横向透视仅微张 ~3%），
/// 彻底避免固定像素透视在大尺寸下急剧炸裂变形，也与合盖落位完全统一。
class CdAcrylicLid extends StatelessWidget {
  const CdAcrylicLid({
    super.key,
    required this.isOpen,
    required this.reducedMotion,
    required this.palette,
    required this.onToggle,
    required this.width,
    required this.height,
    required this.cornerRadius,
    this.headroom = 0.0,
  });

  /// 掀开静止角（约 95.5°，微向后仰靠在双金属合页上）。
  static const double openAngleRad = 1.666;

  /// 计算高度归一化的 3D 掀盖透视矩阵（便于单测校验不同视口尺寸下无畸变）。
  static Matrix4 lidTransformFor({
    required double angleRad,
    required double height,
  }) {
    final perspective = 0.055 / math.max(height, 1.0);
    return Matrix4.identity()
      ..setEntry(3, 2, perspective)
      ..rotateX(-angleRad);
  }

  final bool isOpen;
  final bool reducedMotion;
  final CdPlayerPalette palette;
  final VoidCallback onToggle;
  final double width;
  final double height;
  final double cornerRadius;

  /// 上方为掀开状态预留的真实布局空间（让掀开后的盖缘完全位于 Stack 命中框内，真正可点按合盖）。
  final double headroom;

  @override
  Widget build(BuildContext context) {
    final targetAngle = isOpen ? openAngleRad : 0.0;
    final hingeWidth = (width * 0.044).clamp(10.0, 22.0);
    final hingeHeight = (height * 0.042).clamp(9.0, 20.0);

    return SizedBox(
      width: width,
      height: height + headroom,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // 后部两枚阳极氧化金属合页（锚定在机身顶沿转轴处）
          Positioned(
            top: headroom - hingeHeight * 0.42,
            left: width * 0.14,
            child: _MetalHinge(width: hingeWidth, height: hingeHeight),
          ),
          Positioned(
            top: headroom - hingeHeight * 0.42,
            right: width * 0.14,
            child: _MetalHinge(width: hingeWidth, height: hingeHeight),
          ),

          // 单一连贯 3D 旋转亚克力舱盖（合盖与掀开为同一块盖体，无拼接梯形跳变）
          Positioned(
            top: headroom,
            left: 0,
            width: width,
            height: height,
            child: TweenAnimationBuilder<double>(
              tween: Tween<double>(end: targetAngle),
              duration: reducedMotion
                  ? Duration.zero
                  : const Duration(milliseconds: 540),
              curve: const Cubic(0.26, 0.04, 0.12, 1.0),
              builder: (context, angle, child) {
                final openFraction = (angle / openAngleRad).clamp(0.0, 1.0);
                final matrix = lidTransformFor(angleRad: angle, height: height);
                // 合盖时向机身投射细腻贴合阴影，掀开时迅速收淡
                final shadowOpacity = (1.0 - openFraction * 2.1).clamp(
                  0.0,
                  1.0,
                );

                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    if (shadowOpacity > 0.01)
                      Positioned.fill(
                        child: IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.only(
                                topLeft: Radius.circular(cornerRadius),
                                bottomLeft: Radius.circular(cornerRadius),
                                topRight: const Radius.circular(1.5),
                                bottomRight: const Radius.circular(1.5),
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(
                                    alpha:
                                        (palette.isDarkDesk ? 0.34 : 0.16) *
                                        shadowOpacity,
                                  ),
                                  offset: const Offset(1.5, 2.5),
                                  blurRadius: 4.5,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    Transform(
                      alignment: Alignment.topCenter,
                      transform: matrix,
                      child: IgnorePointer(
                        // 掀开超过一半后把中间区域让给下方光盘交互；顶部露出的盖体由下方热区承接点击合盖
                        ignoring: openFraction > 0.55,
                        child: Semantics(
                          button: !isOpen,
                          toggled: isOpen,
                          label: context.l10n.pick(
                            '打开亚克力舱盖',
                            'Open acrylic lid',
                            zhTw: '開啟壓克力艙蓋',
                            ja: 'アクリル蓋を開く',
                          ),
                          onTap: !isOpen ? onToggle : null,
                          child: GestureDetector(
                            key: const ValueKey('cd-player.lid'),
                            onTap: onToggle,
                            child: RepaintBoundary(
                              child: CustomPaint(
                                size: Size(width, height),
                                painter: _AcrylicLidPainter(
                                  palette: palette,
                                  openFraction: openFraction,
                                  cornerRadius: cornerRadius,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),

          // 掀开状态下覆盖在真实 3D 盖缘上的可命中点击热区（完全在容器边界内）
          if (isOpen && headroom > 0)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: headroom + height * 0.02,
              child: Semantics(
                button: true,
                toggled: true,
                label: context.l10n.pick(
                  '合上亚克力舱盖',
                  'Close acrylic lid',
                  zhTw: '闔上壓克力艙蓋',
                  ja: 'アクリル蓋を閉じる',
                ),
                onTap: onToggle,
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    key: const ValueKey('cd-player.lid.open-edge'),
                    behavior: HitTestBehavior.opaque,
                    onTap: onToggle,
                    child: const SizedBox.expand(),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _MetalHinge extends StatelessWidget {
  const _MetalHinge({required this.width, required this.height});

  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(width * 0.22),
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xFF4C4740),
            Color(0xFF1F1D1A),
            Color(0xFF34302B),
            Color(0xFF12110F),
          ],
          stops: [0.0, 0.36, 0.68, 1.0],
        ),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.14),
          width: 0.6,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.36),
            blurRadius: 2.5,
            offset: const Offset(0.5, 1.2),
          ),
        ],
      ),
      child: Center(
        child: Container(
          width: width * 0.68,
          height: 1.4,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.26),
            borderRadius: BorderRadius.circular(1),
          ),
        ),
      ),
    );
  }
}
