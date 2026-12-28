part of 'folders_view.dart';

/// Persistent, lazy-loaded hierarchical folder tree for the wide Folder Browser
/// left pane. Renders all source roots and their expanded subfolders in a
/// single virtualized [ListView.builder] so large libraries (2,000+ tracks /
/// hundreds of folders) scroll at 60/120 fps without blocking UI.
class FolderTreePane extends ConsumerStatefulWidget {
  const FolderTreePane({super.key, required this.scope});

  final LibraryScope scope;

  static const int _maxAutoExpandRoots = 3;
  static const int _maxVisualDepth = 8;
  static const int _maxRecursionDepth = 32;

  @override
  ConsumerState<FolderTreePane> createState() => _FolderTreePaneState();
}

class _FolderTreePaneState extends ConsumerState<FolderTreePane> {
  FolderLocation? _lastRevealedSelection;

  @override
  Widget build(BuildContext context) {
    final scope = widget.scope;
    final rootsAsync = ref.watch(scopedFolderRootsProvider(scope));
    final selected = ref.watch(selectedFolderProvider);
    final expansion = ref.watch(folderTreeExpansionProvider);
    final sources =
        ref.watch(sourcesProvider).value ?? const <SourceConfigDto>[];

    return rootsAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => LoadErrorView(
        error: e,
        onRetry: () {
          ref.invalidate(folderRootsProvider);
          ref.invalidate(sourcesProvider);
        },
      ),
      data: (roots) {
        if (roots.isEmpty) {
          return LibraryEmptyState(
            title: context.l10n.arb.libraryNoBrowsableFoldersYet,
            message: context.l10n.arb.libraryAddAndScanAMusic,
          );
        }

        final sourceById = <int, SourceConfigDto>{
          for (final s in sources)
            if (s.id != null) s.id!.toInt(): s,
        };

        // Schedule auto-expansion of initial source roots and newly-selected
        // ancestors safely after the current frame without fighting manual
        // collapses of ancestors.
        _scheduleAutoExpansion(
          roots: roots,
          sourceById: sourceById,
          selected: selected,
          expansion: expansion,
        );

        final entries = <_FolderTreeEntry>[];
        final leafUpdates = <FolderKey, bool>{};

        void appendNode({
          required int sourceId,
          required String sourceName,
          required String path,
          required String name,
          required int trackCount,
          required int depth,
          required bool isRoot,
          SourceConfigDto? source,
        }) {
          if (depth > FolderTreePane._maxRecursionDepth) return;
          final key = (sourceId: sourceId, path: path);
          final canBrowseLive =
              isRoot &&
              source != null &&
              source.kind.isNetwork &&
              source.kind.isFilesystem;
          final canBrowseLiveOnly = canBrowseLive && trackCount == 0;
          final isExpanded = !canBrowseLiveOnly && expansion.isExpanded(key);

          AsyncValue<core.FolderListingDto>? listing;
          var isLoading = false;
          var isKnownLeaf = canBrowseLiveOnly || expansion.isKnownLeaf(key);

          if (isExpanded) {
            final fetched = ref.watch(folderListingProvider(key));
            listing = fetched;
            fetched.when(
              loading: () {
                isLoading = true;
              },
              error: (_, _) {},
              data: (data) {
                final hasChildren = data.folders.isNotEmpty;
                isKnownLeaf = !hasChildren;
                if (expansion.knownHasSubfolders[key] != hasChildren) {
                  leafUpdates[key] = hasChildren;
                }
              },
            );
          }

          final isSelected =
              selected != null &&
              selected.sourceId == sourceId &&
              selected.path == path;

          entries.add(
            _FolderTreeNodeEntry(
              sourceId: sourceId,
              sourceName: sourceName,
              path: path,
              name: name,
              trackCount: trackCount,
              depth: depth,
              isRoot: isRoot,
              isExpanded: isExpanded,
              isLoading: isLoading,
              isKnownLeaf: isKnownLeaf,
              isSelected: isSelected,
              source: source,
              canBrowseLive: canBrowseLive,
              canBrowseLiveOnly: canBrowseLiveOnly,
            ),
          );

          if (isExpanded && listing != null) {
            listing.when(
              loading: () {},
              error: (_, _) {
                entries.add(_FolderTreeErrorEntry(key: key, depth: depth + 1));
              },
              data: (data) {
                for (final child in data.folders) {
                  appendNode(
                    sourceId: sourceId,
                    sourceName: sourceName,
                    path: child.path,
                    name: child.name,
                    trackCount: child.trackCount,
                    depth: depth + 1,
                    isRoot: false,
                  );
                }
              },
            );
          }
        }

        for (final root in roots) {
          appendNode(
            sourceId: root.sourceId,
            sourceName: root.name,
            path: '',
            name: root.name,
            trackCount: root.trackCount,
            depth: 0,
            isRoot: true,
            source: sourceById[root.sourceId],
          );
        }

        if (leafUpdates.isNotEmpty) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            ref
                .read(folderTreeExpansionProvider.notifier)
                .recordHasSubfoldersBatch(leafUpdates);
          });
        }

        final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
        final baseRowExtent = UiProfile.current.isDesktop
            ? 40.0
            : LekisSizes.touchTargetMin;
        final rowExtent = math.max(baseRowExtent, 26.0 + 16.0 * textScale);
        const horizontalPad = LekisSpacing.sm;

        return LayoutBuilder(
          builder: (context, constraints) {
            final rowInnerWidth = math.max(
              0.0,
              constraints.maxWidth - horizontalPad * 2,
            );
            return ListView.builder(
              key: const ValueKey('folder-tree-list'),
              padding: EdgeInsets.fromLTRB(
                horizontalPad,
                LekisSpacing.xs,
                horizontalPad,
                scrollEndPadding(context),
              ),
              itemExtent: rowExtent,
              itemCount: entries.length,
              itemBuilder: (context, index) => switch (entries[index]) {
                _FolderTreeNodeEntry node => _FolderTreeRow(
                  node: node,
                  scope: scope,
                  maxVisualDepth: FolderTreePane._maxVisualDepth,
                  rowInnerWidth: rowInnerWidth,
                ),
                _FolderTreeErrorEntry err => _FolderTreeErrorRow(
                  folderKey: err.key,
                  depth: err.depth,
                  maxVisualDepth: FolderTreePane._maxVisualDepth,
                  rowInnerWidth: rowInnerWidth,
                ),
              },
            );
          },
        );
      },
    );
  }

  void _scheduleAutoExpansion({
    required List<core.FolderRootDto> roots,
    required Map<int, SourceConfigDto> sourceById,
    required FolderLocation? selected,
    required FolderTreeExpansionState expansion,
  }) {
    final pendingRoots = <FolderKey>[];
    final autoTargets = roots.length <= FolderTreePane._maxAutoExpandRoots
        ? roots
        : roots.take(1);
    for (final root in autoTargets) {
      final source = sourceById[root.sourceId];
      final liveOnly =
          source != null &&
          source.kind.isNetwork &&
          source.kind.isFilesystem &&
          root.trackCount == 0;
      if (liveOnly || root.trackCount == 0) continue;
      final key = (sourceId: root.sourceId, path: '');
      if (!expansion.isExpanded(key) &&
          !expansion.userCollapsed.contains(key)) {
        pendingRoots.add(key);
      }
    }

    final selectionChanged = selected != _lastRevealedSelection;
    final needsAncestors =
        selectionChanged &&
        selected != null &&
        roots.any((r) => r.sourceId == selected.sourceId);

    if (selectionChanged) {
      _lastRevealedSelection = selected;
    }

    if (pendingRoots.isEmpty && !needsAncestors) return;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final notifier = ref.read(folderTreeExpansionProvider.notifier);
      for (final rootKey in pendingRoots) {
        notifier.autoExpandRoot(rootKey);
      }
      if (needsAncestors) {
        notifier.expandAncestors(selected);
      }
    });
  }
}

sealed class _FolderTreeEntry {
  const _FolderTreeEntry();
}

final class _FolderTreeNodeEntry extends _FolderTreeEntry {
  const _FolderTreeNodeEntry({
    required this.sourceId,
    required this.sourceName,
    required this.path,
    required this.name,
    required this.trackCount,
    required this.depth,
    required this.isRoot,
    required this.isExpanded,
    required this.isLoading,
    required this.isKnownLeaf,
    required this.isSelected,
    required this.source,
    required this.canBrowseLive,
    required this.canBrowseLiveOnly,
  });

  final int sourceId;
  final String sourceName;
  final String path;
  final String name;
  final int trackCount;
  final int depth;
  final bool isRoot;
  final bool isExpanded;
  final bool isLoading;
  final bool isKnownLeaf;
  final bool isSelected;
  final SourceConfigDto? source;
  final bool canBrowseLive;
  final bool canBrowseLiveOnly;

  FolderKey get key => (sourceId: sourceId, path: path);
}

final class _FolderTreeErrorEntry extends _FolderTreeEntry {
  const _FolderTreeErrorEntry({required this.key, required this.depth});

  final FolderKey key;
  final int depth;
}

class _FolderTreeRow extends ConsumerWidget {
  const _FolderTreeRow({
    required this.node,
    required this.scope,
    required this.maxVisualDepth,
    required this.rowInnerWidth,
  });

  final _FolderTreeNodeEntry node;
  final LibraryScope scope;
  final int maxVisualDepth;
  final double rowInnerWidth;

  static const double _indentPerLevel = 16;
  static const double _chevronBox = 24;
  static const double _minLabelWidth = 44;

  IconData _icon() {
    if (node.isRoot) {
      if (scope.kind != LibraryScopeKind.local) {
        return node.source?.kind.icon ?? Icons.storage_rounded;
      }
      return (node.isExpanded || node.isSelected)
          ? Icons.folder_open_rounded
          : Icons.folder_outlined;
    }
    return (node.isSelected || node.isExpanded)
        ? Icons.folder_open_rounded
        : Icons.folder_outlined;
  }

  void _selectAndOpen(BuildContext context, WidgetRef ref) {
    if (node.canBrowseLiveOnly && node.source != null) {
      Navigator.of(context).push(RemoteSourceBrowserPage.route(node.source!));
      return;
    }
    ref
        .read(selectedFolderProvider.notifier)
        .set(
          FolderLocation(
            sourceId: node.sourceId,
            sourceName: node.sourceName,
            path: node.path,
          ),
        );
    if (!node.isExpanded && !node.isKnownLeaf) {
      ref.read(folderTreeExpansionProvider.notifier).expand(node.key);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = context.lekisColors;
    final arb = context.l10n.arb;
    final visualDepth = math.min(node.depth, maxVisualDepth);
    final radius = BorderRadius.circular(LekisRadius.sm);

    final menuWidth = UiProfile.current.isMobile
        ? LekisSizes.touchTargetMin
        : 36.0;
    final liveBrowseWidth = (node.canBrowseLive && node.source != null)
        ? 28.0
        : 0.0;
    // Fixed non-flex width: padding(8) + indicator(5) + chevron(26) +
    // folder icon(26) + optional live-browse button + action menu button.
    final fixedChrome = 65.0 + liveBrowseWidth + menuWidth;
    final maxIndentBudget = math.max(
      0.0,
      rowInnerWidth - fixedChrome - _minLabelWidth,
    );
    final effectiveIndentStep = visualDepth == 0
        ? 0.0
        : math.min(_indentPerLevel, maxIndentBudget / visualDepth);
    final indent = visualDepth * effectiveIndentStep;

    final countLabel = node.trackCount == 0 && node.canBrowseLive
        ? SourcesStrings.scanModeManual
        : arb.librarySongs4(node.trackCount);
    final textScale = MediaQuery.textScalerOf(context).scale(12) / 12;
    final estimatedCountWidth = (countLabel.length * 13.0 + 16.0) * textScale;
    final showCount =
        rowInnerWidth - fixedChrome - indent - 64.0 >= estimatedCountWidth;

    final Widget chevron;
    if (node.canBrowseLiveOnly || node.isKnownLeaf) {
      chevron = const SizedBox(width: _chevronBox, height: _chevronBox);
    } else if (node.isLoading) {
      chevron = const SizedBox(
        width: _chevronBox,
        height: _chevronBox,
        child: Center(
          child: SizedBox(
            width: 12,
            height: 12,
            child: CircularProgressIndicator(strokeWidth: 1.6),
          ),
        ),
      );
    } else {
      final tooltip = node.isExpanded
          ? arb.folderCollapseAction(node.name)
          : arb.folderExpandAction(node.name);
      chevron = Tooltip(
        message: tooltip,
        waitDuration: const Duration(milliseconds: 500),
        child: InkWell(
          key: ValueKey('folder-tree-toggle:${node.sourceId}:${node.path}'),
          borderRadius: BorderRadius.circular(LekisRadius.xs),
          onTap: () =>
              ref.read(folderTreeExpansionProvider.notifier).toggle(node.key),
          child: SizedBox(
            width: _chevronBox,
            height: _chevronBox,
            child: Center(
              child: AnimatedRotation(
                turns: node.isExpanded ? 0.25 : 0.0,
                duration: LekisMotion.fast,
                curve: Curves.easeOut,
                child: Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ),
      );
    }

    final baseTextStyle =
        (UiProfile.current.isDesktop
            ? theme.textTheme.bodyMedium
            : theme.textTheme.bodyLarge) ??
        const TextStyle();
    final labelStyle = baseTextStyle.copyWith(
      color: node.isSelected
          ? scheme.onSurface
          : (node.isRoot
                ? scheme.onSurface
                : scheme.onSurface.withValues(alpha: 0.9)),
      fontWeight: node.isSelected
          ? FontWeight.w600
          : (node.isRoot ? FontWeight.w500 : FontWeight.w400),
    );

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          key: ValueKey('folder-tree-node:${node.sourceId}:${node.path}'),
          borderRadius: radius,
          hoverColor: scheme.onSurface.withValues(alpha: 0.05),
          onTap: () => _selectAndOpen(context, ref),
          child: CustomPaint(
            painter: visualDepth > 0 && effectiveIndentStep >= 4
                ? _TreeGuidePainter(
                    depth: visualDepth,
                    indentPerLevel: effectiveIndentStep,
                    startOffset: LekisSpacing.sm + _chevronBox / 2,
                    color: colors.outline.withValues(alpha: 0.35),
                    isRtl: Directionality.of(context) == TextDirection.rtl,
                  )
                : null,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: node.isSelected ? colors.accentSoft : Colors.transparent,
                borderRadius: radius,
              ),
              child: Padding(
                padding: EdgeInsetsDirectional.only(
                  start: LekisSpacing.xs + indent,
                  end: LekisSpacing.xs,
                ),
                child: Row(
                  children: [
                    AnimatedContainer(
                      duration: LekisMotion.fast,
                      width: 3,
                      height: node.isSelected ? 18 : 0,
                      margin: const EdgeInsetsDirectional.only(end: 2),
                      decoration: BoxDecoration(
                        color: node.isSelected
                            ? colors.accent
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(LekisRadius.pill),
                      ),
                    ),
                    chevron,
                    const SizedBox(width: 2),
                    Icon(
                      _icon(),
                      size: 18,
                      color: (node.isSelected || node.isRoot)
                          ? colors.accent
                          : colors.onSurfaceVariant,
                    ),
                    const SizedBox(width: LekisSpacing.sm),
                    Expanded(
                      child: Text(
                        node.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: labelStyle,
                      ),
                    ),
                    if (showCount) ...[
                      const SizedBox(width: LekisSpacing.xs),
                      Text(
                        countLabel,
                        maxLines: 1,
                        softWrap: false,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                          fontFeatures: LekisText.tabularFigures,
                        ),
                      ),
                    ],
                    if (node.canBrowseLive && node.source != null)
                      IconButton(
                        tooltip: SourcesStrings.browseFiles,
                        visualDensity: VisualDensity.compact,
                        constraints: const BoxConstraints(
                          minWidth: 28,
                          minHeight: 28,
                        ),
                        padding: EdgeInsets.zero,
                        onPressed: () => Navigator.of(context)
                            .push(RemoteSourceBrowserPage.route(node.source!)),
                        icon: const Icon(Icons.cloud_queue_rounded, size: 17),
                      ),
                    LekisActionMenuButton<_FolderRowAction>(
                      title: node.name,
                      subtitle: arb.librarySongs5(node.trackCount),
                      tooltip: arb.libraryMoreActionsFor(node.name),
                      compact: true,
                      actions: () {
                        final hasTracks = node.trackCount > 0;
                        final fileGateway = ref.read(localFileGatewayProvider);
                        final isLocalSource =
                            node.source?.kind == SourceKindDto.local ||
                            scope == const LibraryScope.local();
                        final canReveal =
                            fileGateway.canReveal && isLocalSource;
                        return [
                          LekisMenuAction(
                            _FolderRowAction.open,
                            Icons.folder_open_rounded,
                            arb.libraryOpenFolder,
                          ),
                          if (canReveal)
                            LekisMenuAction(
                              _FolderRowAction.revealFolder,
                              Icons.folder_open_outlined,
                              revealFolderMenuLabel(
                                context,
                                gateway: fileGateway,
                              ),
                            ),
                          LekisMenuAction(
                            _FolderRowAction.playSubtree,
                            Icons.play_arrow_rounded,
                            arb.folderPlayWithSubfolders,
                            startsGroup: true,
                            enabled: hasTracks,
                          ),
                          LekisMenuAction(
                            _FolderRowAction.playDirect,
                            Icons.playlist_play_rounded,
                            arb.folderPlayFolderOnly,
                            enabled: hasTracks,
                          ),
                          LekisMenuAction(
                            _FolderRowAction.playNextSubtree,
                            Icons.queue_play_next_rounded,
                            arb.folderPlayNextWithSubfolders,
                            startsGroup: true,
                            enabled: hasTracks,
                          ),
                          LekisMenuAction(
                            _FolderRowAction.addDirectToQueue,
                            Icons.add_to_queue_rounded,
                            arb.folderAddToQueue,
                            enabled: hasTracks,
                          ),
                          LekisMenuAction(
                            _FolderRowAction.addSubtreeToQueue,
                            Icons.playlist_add_rounded,
                            arb.folderAddWithSubfoldersToQueue,
                            enabled: hasTracks,
                          ),
                          LekisMenuAction(
                            _FolderRowAction.rescanSource,
                            Icons.refresh_rounded,
                            arb.localFileRescanSource,
                            startsGroup: true,
                          ),
                        ];
                      },
                      onSelected: (action) {
                        final subtreeContext = PlayContextDto.folderSubtree(
                          sourceId: node.sourceId,
                          path: node.path,
                        );
                        final directContext = PlayContextDto.folder(
                          sourceId: node.sourceId,
                          path: node.path,
                        );
                        switch (action) {
                          case _FolderRowAction.open:
                            _selectAndOpen(context, ref);
                          case _FolderRowAction.revealFolder:
                            unawaited(
                              revealLocalFolder(
                                context,
                                ref,
                                node.sourceId,
                                node.path,
                              ),
                            );
                          case _FolderRowAction.rescanSource:
                            unawaited(
                              rescanFolderSource(
                                context,
                                ref,
                                node.sourceId,
                                node.sourceName,
                              ),
                            );
                          case _FolderRowAction.playSubtree:
                            _playFolderSubtree(
                              context,
                              ref,
                              node.sourceId,
                              node.path,
                            );
                          case _FolderRowAction.playDirect:
                            _playFolder(
                              context,
                              ref,
                              node.sourceId,
                              node.path,
                              checkContents: true,
                            );
                          case _FolderRowAction.playNextSubtree:
                            queueContext(
                              context,
                              ref,
                              subtreeContext,
                              where: QueuePlacement.next,
                            );
                          case _FolderRowAction.addDirectToQueue:
                            queueContext(
                              context,
                              ref,
                              directContext,
                              where: QueuePlacement.end,
                            );
                          case _FolderRowAction.addSubtreeToQueue:
                            queueContext(
                              context,
                              ref,
                              subtreeContext,
                              where: QueuePlacement.end,
                            );
                        }
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FolderTreeErrorRow extends ConsumerWidget {
  const _FolderTreeErrorRow({
    required this.folderKey,
    required this.depth,
    required this.maxVisualDepth,
    required this.rowInnerWidth,
  });

  final FolderKey folderKey;
  final int depth;
  final int maxVisualDepth;
  final double rowInnerWidth;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final visualDepth = math.min(depth, maxVisualDepth);
    final maxIndent = math.max(0.0, rowInnerWidth - 140.0);
    final indent = math.min(visualDepth * 16.0, maxIndent);
    return Padding(
      padding: EdgeInsetsDirectional.only(
        start: LekisSpacing.md + indent,
        end: LekisSpacing.sm,
      ),
      child: _InlineError(
        onRetry: () => ref.invalidate(folderListingProvider(folderKey)),
      ),
    );
  }
}

class _TreeGuidePainter extends CustomPainter {
  const _TreeGuidePainter({
    required this.depth,
    required this.indentPerLevel,
    required this.startOffset,
    required this.color,
    required this.isRtl,
  });

  final int depth;
  final double indentPerLevel;
  final double startOffset;
  final Color color;
  final bool isRtl;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1;
    for (var level = 0; level < depth; level++) {
      final offset = startOffset + level * indentPerLevel;
      final x = isRtl ? size.width - offset : offset;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
  }

  @override
  bool shouldRepaint(_TreeGuidePainter oldDelegate) =>
      depth != oldDelegate.depth ||
      indentPerLevel != oldDelegate.indentPerLevel ||
      startOffset != oldDelegate.startOffset ||
      color != oldDelegate.color ||
      isRtl != oldDelegate.isRtl;
}
