part of 'walkman_postures.dart';

/// 形态 2：折叠屏悬停模式（水平折痕 Flex Mode）。
///
/// 上半屏（折痕之上）：纯视觉 Hi-Fi 卡座主机（完整磁带仓 + 双 VU 指针 + 计数器）；
/// 下半屏（折痕之下）：精密拉丝操控台（曲目进度 + 金属传输键排 + 歌词/队列切换），严格避开折痕区。
class TabletopWalkmanLayout extends StatelessWidget {
  const TabletopWalkmanLayout({
    super.key,
    required this.vm,
    required this.fold,
  });

  final WalkmanViewModel vm;
  final FoldInfo fold;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final hinge = fold.hingeBounds;
    final maxTop = math.max(110.0, size.height - 170.0);
    final minTop = math.min(130.0, maxTop);
    final topHeight = hinge != null
        ? hinge.top.clamp(minTop, maxTop)
        : size.height * 0.5;
    final hingeGap = hinge != null ? hinge.height.clamp(0.0, 64.0) : 0.0;

    return Column(
      key: const ValueKey('walkman.posture.tabletop'),
      children: [
        // 折痕上半屏：纯视觉卡座仪表与磁带仓
        SizedBox(
          height: topHeight,
          width: double.infinity,
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
              child: _HorizontalDeckBand(
                vm: vm,
                includeTransportKeys: false,
                includeTopUtilityButtons: false,
              ),
            ),
          ),
        ),
        SizedBox(height: hingeGap),
        // 折痕下半屏：桌面操控台
        Expanded(
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
              child: BrushedChassis(
                borderRadius: 16,
                screws: true,
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            vm.displayLabel,
                            style: const TextStyle(
                              color: WalkmanColors.engrave,
                              fontWeight: FontWeight.w600,
                              fontSize: 12.5,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 8),
                        WalkmanMiniButton(
                          caption: 'LYRICS',
                          icon: Icons.lyrics_outlined,
                          diameter: 28,
                          active: vm.showLyrics,
                          showCaption: false,
                          onPress: vm.onToggleLyrics,
                          keySounds: vm.keySounds,
                          haptics: vm.haptics,
                        ),
                        const SizedBox(width: 8),
                        WalkmanMiniButton(
                          caption: 'QUEUE',
                          icon: Icons.queue_music_rounded,
                          diameter: 28,
                          showCaption: false,
                          onPress: vm.onOpenQueue,
                          keySounds: vm.keySounds,
                          haptics: vm.haptics,
                        ),
                        const SizedBox(width: 6),
                        const NowPlayingStyleMenuButton(
                          key: ValueKey('walkman.style-menu'),
                          iconColor: WalkmanColors.engrave,
                          iconSize: 18,
                          buttonSize: 28,
                        ),
                        const SizedBox(width: 6),
                        WalkmanMiniButton(
                          key: const ValueKey('walkman.exit'),
                          caption: 'STD',
                          icon: Icons.album_outlined,
                          diameter: 28,
                          showCaption: false,
                          onPress: vm.onExitWalkman,
                          keySounds: vm.keySounds,
                          haptics: vm.haptics,
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    _WalkmanScrubBar(vm: vm, compact: true),
                    const SizedBox(height: 8),
                    if (vm.showLyrics)
                      Expanded(
                        child: RecessedBezel(
                          borderRadius: 12,
                          padding: const EdgeInsets.all(8),
                          child: vm.lyricsBuilder(compact: true),
                        ),
                      )
                    else
                      Expanded(
                        child: LayoutBuilder(
                          builder: (context, c) {
                            final keyH = (c.maxHeight - 16).clamp(34.0, 56.0);
                            return Center(
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  WalkmanMiniButton(
                                    caption: 'PREV',
                                    symbol: WalkmanKeySymbol.prev,
                                    diameter: 32,
                                    showCaption: false,
                                    onPress: vm.onPrevious,
                                    keySounds: vm.keySounds,
                                    haptics: vm.haptics,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: WalkmanTransportKeys(
                                      transport: vm.transport,
                                      onStop: vm.onStop,
                                      onRewind: vm.onRewind,
                                      onPlay: vm.onPlay,
                                      onFastForward: vm.onFastForward,
                                      onPause: vm.onPause,
                                      keySounds: vm.keySounds,
                                      haptics: vm.haptics,
                                      keyHeight: keyH,
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  WalkmanMiniButton(
                                    caption: 'NEXT',
                                    symbol: WalkmanKeySymbol.next,
                                    diameter: 32,
                                    showCaption: false,
                                    enabled: vm.canGoNext,
                                    onPress: vm.onNext,
                                    keySounds: vm.keySounds,
                                    haptics: vm.haptics,
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// 形态 3：桌面 / 平板 / 展开态折叠屏 — 一体式阳极氧化铝 Hi-Fi 立体声磁带卡座。
class UnfoldedWalkmanLayout extends StatelessWidget {
  const UnfoldedWalkmanLayout({
    super.key,
    required this.vm,
    required this.fold,
  });

  final WalkmanViewModel vm;
  final FoldInfo fold;

  @override
  Widget build(BuildContext context) {
    final hasVerticalHinge =
        fold.hasHinge &&
        fold.hingeAxis == Axis.vertical &&
        fold.hingeBounds != null;

    return SafeArea(
      key: const ValueKey('walkman.posture.unfolded'),
      child: LayoutBuilder(
        builder: (context, outer) {
          final compact = outer.maxHeight < 460;
          final pad = compact
              ? const EdgeInsets.fromLTRB(10, 6, 10, 6)
              : const EdgeInsets.fromLTRB(20, 16, 20, 18);

          return Padding(
            padding: pad,
            child: LayoutBuilder(
              builder: (context, constraints) {
                // 歌词分栏模式（展开折叠屏 / 宽屏桌面 / 宽横屏手机）
                if (vm.showLyrics &&
                    (hasVerticalHinge ||
                        constraints.maxWidth >= 900 ||
                        (compact && constraints.maxWidth >= 720))) {
                  final gap = hasVerticalHinge
                      ? fold.hingeBounds!.width + 12
                      : (compact ? 10.0 : 18.0);
                  final maxLeft = math.max(
                    280.0,
                    constraints.maxWidth - gap - 220.0,
                  );
                  final minLeft = math.min(320.0, maxLeft);
                  final leftW = hasVerticalHinge
                      ? (fold.hingeBounds!.left - 16).clamp(minLeft, maxLeft)
                      : (constraints.maxWidth * (compact ? 0.62 : 0.60)).clamp(
                          minLeft,
                          maxLeft,
                        );
                  return Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        maxWidth: 1220,
                        maxHeight: 620,
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(
                            width: leftW,
                            child: _HorizontalDeckBand(
                              vm: vm,
                              includeTransportKeys: true,
                              includeTopUtilityButtons: true,
                            ),
                          ),
                          SizedBox(width: gap),
                          Expanded(
                            child: RecessedBezel(
                              borderRadius: compact ? 14 : 18,
                              padding: EdgeInsets.all(compact ? 10 : 16),
                              child: vm.lyricsBuilder(compact: compact),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }

                // 直板手机窄高横屏（如 667×340）：全一体卡座撑满可视区，避免溢出
                if (compact) {
                  return Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 960),
                      child: vm.showLyrics
                          ? _CompactLyricsOverlayDeck(vm: vm)
                          : _HorizontalDeckBand(
                              vm: vm,
                              includeTransportKeys: true,
                              includeTopUtilityButtons: true,
                            ),
                    ),
                  );
                }

                // 窄平板开启歌词时：上方卡座、下方暗玻歌词窗
                if (vm.showLyrics) {
                  final deckH = math
                      .min(constraints.maxHeight * 0.58, 460.0)
                      .clamp(
                        240.0,
                        math.max(240.0, constraints.maxHeight - 130.0),
                      )
                      .toDouble();
                  return Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 960),
                      child: Column(
                        children: [
                          SizedBox(
                            height: deckH,
                            width: double.infinity,
                            child: _HorizontalDeckBand(
                              vm: vm,
                              includeTransportKeys: true,
                              includeTopUtilityButtons: true,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Expanded(
                            child: RecessedBezel(
                              borderRadius: 16,
                              padding: const EdgeInsets.all(14),
                              child: vm.lyricsBuilder(compact: true),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }

                // 标准桌面 / 平板：一台黄金比例、居中安放的一体式旗舰 Hi-Fi 磁带卡座
                final deckW = math.min(constraints.maxWidth, 940.0);
                final idealH = (deckW * 0.56).clamp(360.0, 520.0);
                final deckH = math.min(constraints.maxHeight, idealH);

                return Center(
                  child: SizedBox(
                    width: deckW,
                    height: deckH,
                    child: _HorizontalDeckBand(
                      vm: vm,
                      includeTransportKeys: true,
                      includeTopUtilityButtons: true,
                    ),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}

/// 紧凑横屏下歌词切换壳（保留顶栏退出/切回按钮，杜绝无出口或竖向溢出）。
class _CompactLyricsOverlayDeck extends StatelessWidget {
  const _CompactLyricsOverlayDeck({required this.vm});

  final WalkmanViewModel vm;

  @override
  Widget build(BuildContext context) {
    return EnamelBody(
      borderRadius: 14,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
        child: Column(
          children: [
            _DeckTopFascia(vm: vm, tight: true, showUtility: true),
            const DeckSeam(margin: EdgeInsets.symmetric(vertical: 4)),
            Expanded(
              child: RecessedBezel(
                borderRadius: 10,
                padding: const EdgeInsets.all(8),
                child: vm.lyricsBuilder(compact: true),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 一体式旗舰 Hi-Fi 横置磁带卡座机身（阳极氧化黑铝 + 完整磁带仓 + 双 VU 仪表台 + 机械键排）。
class _HorizontalDeckBand extends StatelessWidget {
  const _HorizontalDeckBand({
    required this.vm,
    required this.includeTransportKeys,
    required this.includeTopUtilityButtons,
  });

  final WalkmanViewModel vm;
  final bool includeTransportKeys;
  final bool includeTopUtilityButtons;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, band) {
        final tight = band.maxHeight < 340;
        final ultraTight = band.maxHeight < 275;
        final showVolume = !ultraTight && band.maxHeight >= 310;
        final hPad = tight ? 12.0 : 20.0;
        final vPad = ultraTight ? 6.0 : (tight ? 10.0 : 14.0);

        return EnamelBody(
          borderRadius: tight ? 14 : 20,
          screws: !tight,
          child: Padding(
            padding: EdgeInsets.fromLTRB(hPad, vPad, hPad, vPad),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 1. 顶部精密铭牌与功能栏
                _DeckTopFascia(
                  vm: vm,
                  tight: tight,
                  showUtility: includeTopUtilityButtons,
                ),
                DeckSeam(
                  margin: EdgeInsets.symmetric(vertical: ultraTight ? 4 : 8),
                ),

                // 2. 主面板双区：左 54% 完整磁带仓门 | 右 46% 模拟双 VU 仪表与输出台
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, stage) {
                      final gap = stage.maxWidth < 540 ? 10.0 : 18.0;
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // 左侧：完整 Compact Cassette 仓门 + 一体化弹仓键
                          Expanded(
                            flex: 54,
                            child: _CassetteDoorBay(
                              vm: vm,
                              tight: tight,
                            ),
                          ),
                          SizedBox(width: gap),
                          // 右侧：录音室双 VU 表 + 机械 3 位计数器 + 输出电平滑杆
                          Expanded(
                            flex: 46,
                            child: _StudioMeterConsole(
                              vm: vm,
                              tight: tight,
                              showVolume: showVolume,
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),

                // 3. 底部一体化曲目进度条与机械传输键排
                if (includeTransportKeys) ...[
                  DeckSeam(
                    margin: EdgeInsets.symmetric(vertical: ultraTight ? 4 : 8),
                  ),
                  _TrackScrubConsole(vm: vm, compact: tight),
                  SizedBox(height: ultraTight ? 4 : 8),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      WalkmanMiniButton(
                        caption: 'PREV',
                        symbol: WalkmanKeySymbol.prev,
                        diameter: ultraTight ? 26 : (tight ? 30 : 34),
                        showCaption: false,
                        onPress: vm.onPrevious,
                        keySounds: vm.keySounds,
                        haptics: vm.haptics,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: WalkmanTransportKeys(
                          transport: vm.transport,
                          onStop: vm.onStop,
                          onRewind: vm.onRewind,
                          onPlay: vm.onPlay,
                          onFastForward: vm.onFastForward,
                          onPause: vm.onPause,
                          keySounds: vm.keySounds,
                          haptics: vm.haptics,
                          keyHeight: ultraTight ? 34 : (tight ? 42 : 50),
                        ),
                      ),
                      const SizedBox(width: 8),
                      WalkmanMiniButton(
                        caption: 'NEXT',
                        symbol: WalkmanKeySymbol.next,
                        diameter: ultraTight ? 26 : (tight ? 30 : 34),
                        showCaption: false,
                        enabled: vm.canGoNext,
                        onPress: vm.onNext,
                        keySounds: vm.keySounds,
                        haptics: vm.haptics,
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

