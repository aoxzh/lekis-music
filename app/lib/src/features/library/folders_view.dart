// 资料库的「文件夹」视图：按音源 → 目录 → 子目录浏览，不查整个资料库。
//
// 窄窗口一列到底（面包屑 + 子文件夹 + 直属曲目）；宽窗口左边是目录导航、
// 右边是当前目录的曲目。曲目列表复用 PagedTrackList，目录再大也只按页取。

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/features/library/folder_tree_state.dart';
import 'package:lekis/src/features/library/library_providers.dart';
import 'package:lekis/src/features/library/local_file_actions.dart';
import 'package:lekis/src/features/library/widgets/empty_state.dart';
import 'package:lekis/src/features/library/widgets/page_gutter.dart';
import 'package:lekis/src/features/library/widgets/paged_track_list.dart';
import 'package:lekis/src/features/library/widgets/press_feedback.dart';
import 'package:lekis/src/features/player/player_providers.dart';
import 'package:lekis/src/features/player/queue_actions.dart';
import 'package:lekis/src/features/sources/source_kind_info.dart';
import 'package:lekis/src/features/sources/sources_providers.dart';
import 'package:lekis/src/features/sources/strings.dart';
import 'package:lekis/src/features/sources/widgets/remote_source_browser.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/layout/adaptive_two_pane.dart';
import 'package:lekis/src/layout/fold.dart';
import 'package:lekis/src/layout/pane_layout_providers.dart';
import 'package:lekis/src/platform/ui_profile.dart';
import 'package:lekis/src/bridge/core_api.dart' as core;
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/shell/destinations.dart';
import 'package:lekis/src/shell/navigation_state.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:lekis/src/widgets/action_menu.dart';
import 'package:material_ui/material_ui.dart';

part 'folder_tree.dart';
part 'folders_view_widgets.dart';

FolderLocation? _parentFolderOf(FolderLocation location) {
  if (location.path.isEmpty) return null;
  final segments = location.segments;
  if (segments.length <= 1) {
    return FolderLocation(
      sourceId: location.sourceId,
      sourceName: location.sourceName,
      path: '',
    );
  }
  return FolderLocation(
    sourceId: location.sourceId,
    sourceName: location.sourceName,
    path: location.pathAt(segments.length - 1),
  );
}

void _selectFolderLocation(WidgetRef ref, FolderLocation? next) {
  ref.read(selectedFolderProvider.notifier).set(next);
  if (next != null) {
    ref
        .read(folderTreeExpansionProvider.notifier)
        .expandAncestors(next, includeSelf: true);
  }
}

/// Resolves [selected] against [rootsAsync] so deleted or out-of-scope folders
/// fall back cleanly to the root list instead of stranding the user.
FolderLocation? _resolveActiveFolder(
  FolderLocation? selected,
  AsyncValue<List<core.FolderRootDto>> rootsAsync,
) {
  if (selected == null) return null;
  if (rootsAsync.hasError) return null;
  final roots = rootsAsync.value;
  if (roots == null) return selected;
  final match = roots.where((r) => r.sourceId == selected.sourceId).firstOrNull;
  if (match == null) return null;
  if (match.name == selected.sourceName) return selected;
  return FolderLocation(
    sourceId: match.sourceId,
    sourceName: match.name,
    path: selected.path,
  );
}

class FoldersView extends ConsumerWidget {
  const FoldersView({super.key, this.scope = const LibraryScope.local()});

  final LibraryScope scope;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(selectedFolderProvider);
    final rootsAsync = ref.watch(scopedFolderRootsProvider(scope));
    final activeFolder = _resolveActiveFolder(selected, rootsAsync);
    final twoPane = isWideLayout(context) || context.fold.isSeparating;

    if (!twoPane) {
      return _NarrowFoldersNavigator(
        scope: scope,
        activeFolder: activeFolder,
        onSelect: (next) => _selectFolderLocation(ref, next),
      );
    }

    final folderTreeWidth = ref.watch(
      paneLayoutProvider.select((s) => s.folderTreeWidth),
    );
    final layoutNotifier = ref.read(paneLayoutProvider.notifier);

    return AdaptiveTwoPane(
      primaryFraction: 0.36,
      resizable: true,
      primaryWidth: folderTreeWidth,
      minPrimaryWidth: PaneLayoutBounds.folderTreeMin,
      maxPrimaryWidth: PaneLayoutBounds.folderTreeMax,
      minSecondaryWidth: PaneLayoutBounds.folderTracksMin,
      dividerKey: const ValueKey('folder-pane-resize-handle'),
      dividerSemanticLabel: context.l10n.arb.paneResizeFolderTreeHint,
      onPrimaryWidthChanged: layoutNotifier.setFolderTreeWidth,
      onPrimaryWidthChangeEnd: () => unawaited(layoutNotifier.persist()),
      onResetPrimaryWidth: layoutNotifier.resetFolderTreeWidth,
      primary: FolderTreePane(scope: scope),
      secondary: activeFolder == null
          ? const _PickPrompt()
          : _FolderTracksView(
              key: ValueKey('${activeFolder.sourceId}:${activeFolder.path}'),
              location: activeFolder,
            ),
    );
  }
}

final scopedFolderRootsProvider = FutureProvider.autoDispose
    .family<List<core.FolderRootDto>, LibraryScope>((ref, scope) async {
      final roots = ref.watch(folderRootsProvider.future);
      final sources = ref.watch(sourcesProvider.future);
      final (rows, configs) = await (roots, sources).wait;
      final matchedSources = <int, SourceConfigDto>{
        for (final source in configs)
          if (source.id != null &&
              switch (scope.kind) {
                LibraryScopeKind.local => source.kind == SourceKindDto.local,
                LibraryScopeKind.nas =>
                  source.kind != SourceKindDto.local &&
                      source.kind != SourceKindDto.radio &&
                      source.kind != SourceKindDto.plugin,
                LibraryScopeKind.plugin =>
                  source.kind == SourceKindDto.plugin &&
                      source.rootPath == scope.pluginId,
              })
            source.id!.toInt(): source,
      };
      final out = <core.FolderRootDto>[
        for (final root in rows)
          if (matchedSources.containsKey(root.sourceId)) root,
      ];
      // NAS 下的网络文件系统音源（WebDAV / SMB / NFS / SFTP）即使尚未扫描（曲目数为 0），
      // 也在文件夹视图列出，方便用户直接点进去按需浏览点播或勾选导入。
      if (scope.kind == LibraryScopeKind.nas) {
        final seen = {for (final r in out) r.sourceId};
        for (final entry in matchedSources.entries) {
          final source = entry.value;
          if (!source.enabled || !source.kind.isFilesystem) continue;
          if (seen.contains(entry.key)) continue;
          out.add(
            core.FolderRootDto(
              sourceId: entry.key,
              name: source.name,
              trackCount: 0,
            ),
          );
        }
      }
      return out;
    });

/// 第一层：有曲目的音源。
class FolderRootsList extends ConsumerWidget {
  const FolderRootsList({super.key, required this.scope, required this.onOpen});

  final LibraryScope scope;
  final ValueChanged<core.FolderRootDto> onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = scopedFolderRootsProvider(scope);
    final roots = ref.watch(provider);
    final gutter = pageGutterOf(context);
    return roots.when(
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
        final sourceById = {
          for (final s
              in ref.watch(sourcesProvider).value ?? const <SourceConfigDto>[])
            if (s.id != null) s.id!.toInt(): s,
        };
        final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
        final rowExtent = math.max(
          LekisSizes.touchTargetMin + LekisSpacing.md,
          24.0 + 22.0 * textScale,
        );
        return ListView.builder(
          padding: EdgeInsets.fromLTRB(
            gutter - LekisSpacing.sm,
            LekisSpacing.sm,
            gutter - LekisSpacing.sm,
            scrollEndPadding(context),
          ),
          itemExtent: rowExtent,
          itemCount: roots.length,
          itemBuilder: (context, i) {
            final root = roots[i];
            final source = sourceById[root.sourceId];
            final canBrowseLive =
                source != null &&
                source.kind.isNetwork &&
                source.kind.isFilesystem;
            return _FolderRow(
              icon: scope.kind == LibraryScopeKind.local
                  ? Icons.folder_outlined
                  : (source?.kind.icon ?? Icons.storage_rounded),
              sourceId: root.sourceId,
              path: '',
              name: root.name,
              count: root.trackCount,
              onBrowseRemote: canBrowseLive
                  ? () => Navigator.of(
                      context,
                      rootNavigator: true,
                    ).push(RemoteSourceBrowserPage.route(source))
                  : null,
              onTap: () {
                if (canBrowseLive && root.trackCount == 0) {
                  Navigator.of(
                    context,
                    rootNavigator: true,
                  ).push(RemoteSourceBrowserPage.route(source));
                } else {
                  onOpen(root);
                }
              },
            );
          },
        );
      },
    );
  }
}

/// 面包屑：音源 › 来源名 › 一级目录 › 二级目录……
class FolderBreadcrumb extends StatelessWidget {
  const FolderBreadcrumb({
    super.key,
    required this.location,
    required this.onRoots,
    required this.onSourceRoot,
    required this.onPath,
  });

  final FolderLocation location;
  final VoidCallback onRoots;
  final VoidCallback onSourceRoot;
  final ValueChanged<String> onPath;

  @override
  Widget build(BuildContext context) {
    final colors = context.lekisColors;
    final theme = Theme.of(context);
    final segments = location.segments;

    Widget crumb(String label, VoidCallback onTap) => TextButton(
      style: TextButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: LekisSpacing.sm),
        foregroundColor: colors.onSurfaceVariant,
        textStyle: theme.textTheme.bodyMedium,
      ),
      onPressed: onTap,
      child: Text(label),
    );

    final children = <Widget>[
      crumb(context.l10n.arb.navSources, onRoots),
      Icon(
        Icons.chevron_right_rounded,
        size: LekisSpacing.lg,
        color: colors.onSurfaceVariant,
      ),
    ];

    if (segments.isEmpty) {
      children.add(
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: LekisSpacing.sm),
          child: Text(
            location.sourceName,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      );
    } else {
      children.add(crumb(location.sourceName, onSourceRoot));
      for (var i = 1; i <= segments.length; i++) {
        children.add(
          Icon(
            Icons.chevron_right_rounded,
            size: LekisSpacing.lg,
            color: colors.onSurfaceVariant,
          ),
        );
        final label = segments[i - 1];
        if (i == segments.length) {
          children.add(
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: LekisSpacing.sm),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          );
        } else {
          final path = location.pathAt(i);
          children.add(crumb(label, () => onPath(path)));
        }
      }
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(children: children),
    );
  }
}

class _FolderRoutePage extends MaterialPage<void> {
  const _FolderRoutePage({
    required super.key,
    required this.location,
    required super.child,
  });

  final FolderLocation location;
}

class _NarrowFoldersNavigator extends ConsumerStatefulWidget {
  const _NarrowFoldersNavigator({
    required this.scope,
    required this.activeFolder,
    required this.onSelect,
  });

  final LibraryScope scope;
  final FolderLocation? activeFolder;
  final ValueChanged<FolderLocation?> onSelect;

  @override
  ConsumerState<_NarrowFoldersNavigator> createState() =>
      _NarrowFoldersNavigatorState();
}

class _NarrowFoldersNavigatorState
    extends ConsumerState<_NarrowFoldersNavigator> {
  final _navKey = GlobalKey<NavigatorState>(debugLabel: 'folders-narrow-nav');
  late final TabSubBackRegistry _registry;
  late final TabSubBackHandler _handler;

  @override
  void initState() {
    super.initState();
    _registry = ref.read(tabSubBackProvider);
    _handler = TabSubBackHandler(
      canPop: () =>
          (_navKey.currentState?.canPop() ?? false) ||
          widget.activeFolder != null,
      pop: () {
        final nav = _navKey.currentState;
        if (nav != null && nav.canPop()) {
          nav.pop();
          return true;
        }
        final folder = widget.activeFolder;
        if (folder != null) {
          widget.onSelect(_parentFolderOf(folder));
          return true;
        }
        return false;
      },
      popToRoot: () {
        _navKey.currentState?.popUntil((route) => route.isFirst);
        if (widget.activeFolder != null) {
          widget.onSelect(null);
        }
      },
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _registry.register(LekisDestination.library, _handler);
    });
  }

  @override
  void didUpdateWidget(covariant _NarrowFoldersNavigator oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.activeFolder != widget.activeFolder) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _registry.notifyChanged();
      });
    }
  }

  @override
  void dispose() {
    _registry.unregister(LekisDestination.library, _handler);
    super.dispose();
  }

  List<Page<void>> _buildPages() {
    final pages = <Page<void>>[
      MaterialPage<void>(
        key: ValueKey('folder-roots:${widget.scope}'),
        child: FolderRootsList(
          scope: widget.scope,
          onOpen: (root) => widget.onSelect(
            FolderLocation(
              sourceId: root.sourceId,
              sourceName: root.name,
              path: '',
            ),
          ),
        ),
      ),
    ];
    final folder = widget.activeFolder;
    if (folder == null) return pages;

    final segments = folder.segments;
    for (var depth = 0; depth <= segments.length; depth++) {
      final loc = FolderLocation(
        sourceId: folder.sourceId,
        sourceName: folder.sourceName,
        path: depth == 0 ? '' : folder.pathAt(depth),
      );
      pages.add(
        _FolderRoutePage(
          key: ValueKey('folder-page:${loc.sourceId}:${loc.path}'),
          location: loc,
          child: _NarrowFolderPage(location: loc, onSelect: widget.onSelect),
        ),
      );
    }
    return pages;
  }

  @override
  Widget build(BuildContext context) {
    final folder = widget.activeFolder;
    return PopScope(
      canPop: folder == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && folder != null) {
          widget.onSelect(_parentFolderOf(folder));
        }
      },
      child: Navigator(
        key: _navKey,
        pages: _buildPages(),
        onDidRemovePage: (page) {
          if (page is _FolderRoutePage) {
            final current = ref.read(selectedFolderProvider);
            if (current != null &&
                current.sourceId == page.location.sourceId &&
                current.path == page.location.path) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (!mounted) return;
                final latest = ref.read(selectedFolderProvider);
                if (latest != null &&
                    latest.sourceId == page.location.sourceId &&
                    latest.path == page.location.path) {
                  widget.onSelect(_parentFolderOf(page.location));
                }
              });
            }
          }
        },
      ),
    );
  }
}

class _NarrowFolderPage extends ConsumerWidget {
  const _NarrowFolderPage({required this.location, required this.onSelect});

  final FolderLocation location;
  final ValueChanged<FolderLocation?> onSelect;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    FolderLocation at(String path) => FolderLocation(
      sourceId: location.sourceId,
      sourceName: location.sourceName,
      path: path,
    );
    void navigateTo(String? path) => onSelect(path == null ? null : at(path));

    return Material(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              BackButton(
                key: const ValueKey('folder-narrow.back'),
                onPressed: () => onSelect(_parentFolderOf(location)),
              ),
              Expanded(
                child: Text(
                  location.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
            ],
          ),
          Expanded(
            child: PagedTrackList(
              list: ref.watch(folderTracksListProvider(folderKeyOf(location))),
              showHeaderWhenEmpty: true,
              playContext: PlayContextDto.folder(
                sourceId: location.sourceId,
                path: location.path,
              ),
              header: _FolderHeader(
                location: location,
                onBackTo: navigateTo,
                onOpen: (path) => onSelect(at(path)),
              ),
              empty: const _NoDirectTracks(),
            ),
          ),
        ],
      ),
    );
  }
}

class _FolderTracksView extends ConsumerWidget {
  const _FolderTracksView({super.key, required this.location});

  final FolderLocation location;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final key = folderKeyOf(location);
    final list = ref.watch(folderTracksListProvider(key));
    void navigateTo(String? path) {
      if (path == null) {
        ref.read(selectedFolderProvider.notifier).set(null);
        return;
      }
      final next = FolderLocation(
        sourceId: location.sourceId,
        sourceName: location.sourceName,
        path: path,
      );
      ref.read(selectedFolderProvider.notifier).set(next);
      ref
          .read(folderTreeExpansionProvider.notifier)
          .expandAncestors(next, includeSelf: true);
    }

    return PagedTrackList(
      list: list,
      showHeaderWhenEmpty: true,
      playContext: PlayContextDto.folder(
        sourceId: location.sourceId,
        path: location.path,
      ),
      header: Padding(
        padding: const EdgeInsets.only(top: LekisSpacing.xs),
        child: _FolderHeader(location: location, onBackTo: navigateTo),
      ),
      empty: const _NoDirectTracks(),
    );
  }
}
