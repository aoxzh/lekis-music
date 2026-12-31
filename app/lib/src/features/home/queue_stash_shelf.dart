// Home Quick-Resume Shelf for Named Queue Sessions / Queue Stash (Issue #33).
//
// Hidden completely when 0 queue stashes exist so users who do not use
// multi-queues experience zero visual clutter.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/library/widgets/page_gutter.dart';
import 'package:lekis/src/features/player/queue_stash_providers.dart';
import 'package:lekis/src/features/player/queue_stash_sheet.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/platform/ui_profile.dart';
import 'package:lekis/src/shell/nav_icon.dart'
    show lekisNavForeground, lekisReduceMotion;
import 'package:lekis/src/theme/theme.dart';
import 'package:lekis/src/widgets/action_menu.dart';
import 'package:material_ui/material_ui.dart';

/// Horizontal quick-resume shelf of saved queue sessions on the Home page.
///
/// Tapping any card immediately resumes that queue session with 1 click
/// (auto-bookmarking the outgoing active session or offering a `[Save previous]`
/// SnackBar action if the outgoing queue was unsaved).
class QueueStashShelf extends ConsumerStatefulWidget {
  const QueueStashShelf({super.key});

  @override
  ConsumerState<QueueStashShelf> createState() => _QueueStashShelfState();
}

class _QueueStashShelfState extends ConsumerState<QueueStashShelf> {
  final _controller = ScrollController();
  bool _canPrev = false;
  bool _canNext = true;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_syncEdges);
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncEdges());
  }

  void _syncEdges() {
    if (!mounted || !_controller.hasClients) return;
    final pos = _controller.position;
    final prev = pos.pixels > pos.minScrollExtent + 1;
    final next = pos.pixels < pos.maxScrollExtent - 1;
    if (prev != _canPrev || next != _canNext) {
      setState(() {
        _canPrev = prev;
        _canNext = next;
      });
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_syncEdges);
    _controller.dispose();
    super.dispose();
  }

  void _page(int direction) {
    if (!_controller.hasClients) return;
    final pos = _controller.position;
    final target = (pos.pixels + direction * pos.viewportDimension * 0.8).clamp(
      pos.minScrollExtent,
      pos.maxScrollExtent,
    );
    _controller.animateTo(
      target,
      duration: LekisMotion.settleDuration(LekisMotion.springStandard),
      curve: LekisSpringCurve(LekisMotion.springStandard),
    );
  }

  @override
  Widget build(BuildContext context) {
    final stashes = ref.watch(queueStashesProvider).value ?? const [];
    if (stashes.isEmpty) return const SizedBox.shrink();

    final activeId = ref.watch(activeQueueStashIdProvider);
    final switchingId = ref.watch(queueStashSwitchingIdProvider);
    final gutter = pageGutterOf(context);
    final safe = MediaQuery.paddingOf(context);
    final startPad = gutter + safe.left;
    final endPad = gutter + safe.right;
    final arb = context.l10n.arb;

    WidgetsBinding.instance.addPostFrameCallback((_) => _syncEdges());

    return LayoutBuilder(
      key: const ValueKey('home.queue-stash-shelf'),
      builder: (context, constraints) {
        final available = math.max(
          0.0,
          constraints.maxWidth - startPad - endPad,
        );
        final textScale = MediaQuery.textScalerOf(context).scale(14) / 14.0;
        final desiredWidth =
            (256.0 * (1.0 + (textScale - 1.0).clamp(0.0, 1.0) * 0.25)).clamp(
              256.0,
              320.0,
            );
        final cardWidth = available <= 260
            ? math.max(180.0, available)
            : math.min(desiredWidth, math.max(256.0, available * 0.88));
        final contentWidth =
            stashes.length * (cardWidth + LekisSpacing.md) - LekisSpacing.md;
        final overflows = contentWidth > available + 0.5;
        final showArrows = overflows && !UiProfile.current.isMobile;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(
                startPad,
                LekisSpacing.xl,
                endPad - LekisSpacing.sm,
                LekisSpacing.sm,
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minHeight: LekisSizes.touchTargetMin,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(
                          arb.queueStashSectionTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                    ),
                    TextButton(
                      key: const ValueKey('home.queue-stash.manage'),
                      onPressed: () => showQueueStashSheet(context),
                      child: Text(
                        arb.queueStashManage,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (showArrows) ...[
                      IconButton(
                        tooltip: arb.libraryPreviousPage,
                        style: LekisButtonStyles.compactIcon(context),
                        onPressed: _canPrev ? () => _page(-1) : null,
                        icon: const Icon(Icons.chevron_left_rounded),
                      ),
                      IconButton(
                        tooltip: arb.libraryNextPage,
                        style: LekisButtonStyles.compactIcon(context),
                        onPressed: _canNext ? () => _page(1) : null,
                        icon: const Icon(Icons.chevron_right_rounded),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            RepaintBoundary(
              child: ScrollConfiguration(
                behavior: ScrollConfiguration.of(context).copyWith(
                  dragDevices: const {
                    PointerDeviceKind.touch,
                    PointerDeviceKind.mouse,
                    PointerDeviceKind.trackpad,
                    PointerDeviceKind.stylus,
                  },
                ),
                child: SingleChildScrollView(
                  controller: _controller,
                  scrollDirection: Axis.horizontal,
                  padding: EdgeInsets.only(left: startPad, right: endPad),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (var i = 0; i < stashes.length; i++) ...[
                        if (i > 0) const SizedBox(width: LekisSpacing.md),
                        SizedBox(
                          width: cardWidth,
                          child: _QueueStashShelfCard(
                            key: ValueKey(
                              'home.queue-stash.card-${stashes[i].id}',
                            ),
                            stash: stashes[i],
                            isActive: activeId == stashes[i].id,
                            isSwitching: switchingId != null,
                            isSwitchingThis: switchingId == stashes[i].id,
                            onTap: () => unawaited(
                              ref
                                  .read(queueStashActionsProvider)
                                  .switchTo(
                                    context,
                                    stashes[i],
                                    autoPlay: true,
                                  ),
                            ),
                            onLoadPaused: () => unawaited(
                              ref
                                  .read(queueStashActionsProvider)
                                  .switchTo(
                                    context,
                                    stashes[i],
                                    autoPlay: false,
                                  ),
                            ),
                            onRename: () => unawaited(
                              showRenameQueueStashDialog(
                                context,
                                ref,
                                stashes[i],
                              ),
                            ),
                            onDelete: () => unawaited(
                              confirmDeleteQueueStash(context, ref, stashes[i]),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

enum _ShelfCardAction { resume, loadPaused, rename, delete }

class _QueueStashShelfCard extends StatefulWidget {
  const _QueueStashShelfCard({
    super.key,
    required this.stash,
    required this.isActive,
    required this.isSwitching,
    this.isSwitchingThis = false,
    required this.onTap,
    required this.onLoadPaused,
    required this.onRename,
    required this.onDelete,
  });

  final QueueStashSummaryDto stash;
  final bool isActive;
  final bool isSwitching;
  final bool isSwitchingThis;
  final VoidCallback onTap;
  final VoidCallback onLoadPaused;
  final VoidCallback onRename;
  final VoidCallback onDelete;

  @override
  State<_QueueStashShelfCard> createState() => _QueueStashShelfCardState();
}

class _QueueStashShelfCardState extends State<_QueueStashShelfCard> {
  bool _hovered = false;

  List<LekisMenuAction<_ShelfCardAction>> _menuActions(BuildContext context) {
    final arb = context.l10n.arb;
    return [
      LekisMenuAction(
        _ShelfCardAction.resume,
        Icons.play_arrow_rounded,
        arb.queueStashResume,
        enabled: !widget.isSwitching,
      ),
      LekisMenuAction(
        _ShelfCardAction.loadPaused,
        Icons.pause_circle_outline_rounded,
        arb.queueStashLoadPaused,
        enabled: !widget.isSwitching,
      ),
      LekisMenuAction(
        _ShelfCardAction.rename,
        Icons.edit_outlined,
        arb.queueStashRename,
        startsGroup: true,
      ),
      LekisMenuAction(
        _ShelfCardAction.delete,
        Icons.delete_outline_rounded,
        arb.playlistDelete,
        destructive: true,
        startsGroup: true,
      ),
    ];
  }

  void _handleAction(_ShelfCardAction action) {
    switch (action) {
      case _ShelfCardAction.resume:
        widget.onTap();
      case _ShelfCardAction.loadPaused:
        widget.onLoadPaused();
      case _ShelfCardAction.rename:
        widget.onRename();
      case _ShelfCardAction.delete:
        widget.onDelete();
    }
  }

  Future<void> _openContextMenu(BuildContext context, Offset? pointer) async {
    final actions = _menuActions(context);
    final subtitle = widget.stash.currentTrackTitle?.trim();
    final chosen = pointer != null
        ? await showLekisPointerMenu<_ShelfCardAction>(
            context,
            pointer,
            actions,
          )
        : await showLekisActionList<_ShelfCardAction>(
            context,
            title: widget.stash.name,
            subtitle: (subtitle != null && subtitle.isNotEmpty)
                ? subtitle
                : null,
            actions: actions,
          );
    if (!context.mounted) return;
    if (chosen != null) _handleAction(chosen);
  }

  @override
  Widget build(BuildContext context) {
    final stash = widget.stash;
    final isActive = widget.isActive;
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    final isDark = theme.brightness == Brightness.dark;
    final reduceMotion = lekisReduceMotion(context);
    final arb = context.l10n.arb;
    final radius = BorderRadius.circular(LekisRadius.md);
    final shuffleIcon = queueStashShuffleIcon(stash.shuffle);
    final repeatIcon = queueStashRepeatIcon(stash.repeat);
    final progress = queueStashProgress(stash);
    final meta = queueStashMetaLine(stash);
    final trackTitle = (stash.currentTrackTitle?.trim().isNotEmpty ?? false)
        ? stash.currentTrackTitle!.trim()
        : '—';

    final bgColor = isActive
        ? Color.alphaBlend(
            colors.accent.withValues(alpha: isDark ? 0.16 : 0.09),
            colors.surfaceElevated,
          )
        : _hovered
        ? Color.alphaBlend(
            colors.accent.withValues(alpha: isDark ? 0.08 : 0.05),
            colors.surfaceElevated,
          )
        : colors.surfaceElevated.withValues(alpha: isDark ? 0.72 : 0.90);

    final borderColor = isActive
        ? colors.accent.withValues(alpha: isDark ? 0.52 : 0.38)
        : _hovered
        ? colors.accent.withValues(alpha: isDark ? 0.36 : 0.28)
        : colors.outline.withValues(alpha: 0.65);

    return Semantics(
      button: true,
      selected: isActive,
      label: '${stash.name}, $trackTitle${meta.isEmpty ? '' : ', $meta'}',
      child: AnimatedContainer(
        duration: reduceMotion ? Duration.zero : LekisMotion.fast,
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: radius,
          border: Border.all(color: borderColor),
        ),
        clipBehavior: Clip.antiAlias,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: radius,
            hoverColor: Colors.transparent,
            focusColor: colors.accent.withValues(alpha: 0.14),
            onHover: (v) {
              if (_hovered != v) setState(() => _hovered = v);
            },
            onTap: widget.isSwitching ? null : widget.onTap,
            onLongPress: () => unawaited(_openContextMenu(context, null)),
            onSecondaryTapUp: (e) =>
                unawaited(_openContextMenu(context, e.globalPosition)),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                LekisSpacing.md,
                LekisSpacing.sm + 2,
                LekisSpacing.xs + 2,
                LekisSpacing.sm + 2,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      QueueStashArtwork(
                        stash: stash,
                        size: LekisSizes.listArtwork,
                      ),
                      const SizedBox(width: LekisSpacing.sm + 2),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              children: [
                                if (isActive) ...[
                                  Container(
                                    width: 6,
                                    height: 6,
                                    decoration: BoxDecoration(
                                      color: colors.accent,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: LekisSpacing.xs + 1),
                                ],
                                Expanded(
                                  child: Text(
                                    stash.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.titleSmall?.copyWith(
                                      color: isActive
                                          ? lekisNavForeground(context)
                                          : null,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                if (shuffleIcon != null) ...[
                                  const SizedBox(width: LekisSpacing.xs),
                                  Icon(
                                    shuffleIcon,
                                    size: 13,
                                    color: colors.onSurfaceVariant,
                                  ),
                                ],
                                if (repeatIcon != null) ...[
                                  const SizedBox(width: LekisSpacing.xxs),
                                  Icon(
                                    repeatIcon,
                                    size: 13,
                                    color: colors.onSurfaceVariant,
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: LekisSpacing.xxs),
                            Text(
                              trackTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: LekisSpacing.xs),
                      Padding(
                        padding: const EdgeInsets.only(right: LekisSpacing.xxs),
                        child: widget.isSwitchingThis
                            ? const SizedBox.square(
                                dimension: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : Icon(
                                isActive
                                    ? Icons.graphic_eq_rounded
                                    : Icons.play_arrow_rounded,
                                size: isActive ? 18 : 20,
                                color: colors.accent,
                              ),
                      ),
                      LekisActionMenuButton<_ShelfCardAction>(
                        key: ValueKey('home.queue-stash.more-${stash.id}'),
                        title: stash.name,
                        subtitle: trackTitle,
                        compact: true,
                        tooltip: arb.queueStashMoreActions,
                        onSelected: _handleAction,
                        actions: () => _menuActions(context),
                      ),
                    ],
                  ),
                  const SizedBox(height: LekisSpacing.sm),
                  Padding(
                    padding: const EdgeInsets.only(right: LekisSpacing.xs + 2),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(LekisRadius.pill),
                          child: LinearProgressIndicator(
                            value: progress,
                            minHeight: 3,
                            color: isActive
                                ? colors.accent
                                : colors.accent.withValues(alpha: 0.72),
                            backgroundColor: colors.outline.withValues(
                              alpha: 0.45,
                            ),
                          ),
                        ),
                        const SizedBox(height: LekisSpacing.xs),
                        Text(
                          meta.isEmpty ? '—' : meta,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: colors.onSurfaceVariant,
                            fontFeatures: LekisText.tabularFigures,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
