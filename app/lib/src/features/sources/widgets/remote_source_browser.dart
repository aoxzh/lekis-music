// 已保存文件系统音源（WebDAV / SMB / NFS / SFTP / 本地）的实时远端文件浏览器：
// 无需先全量扫描，逐层按需列目录，点击歌曲直接 Range 流式播放，支持跨目录多选文件夹和单曲一键加入资料库。

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../bridge/dto.dart';
import '../../../theme/tokens.dart';
import '../common.dart';
import '../source_kind_info.dart';
import '../sources_providers.dart';
import '../strings.dart';
import 'remote_folder_picker.dart';

class RemoteSourceBrowserPage extends ConsumerStatefulWidget {
  const RemoteSourceBrowserPage({
    super.key,
    required this.source,
    this.initialPath = '',
    this.startInSelectMode = false,
  });

  final SourceConfigDto source;
  final String initialPath;
  final bool startInSelectMode;

  static Route<void> route(
    SourceConfigDto source, {
    String initialPath = '',
    bool startInSelectMode = false,
  }) => MaterialPageRoute<void>(
    builder: (_) => RemoteSourceBrowserPage(
      source: source,
      initialPath: initialPath,
      startInSelectMode: startInSelectMode,
    ),
  );

  @override
  ConsumerState<RemoteSourceBrowserPage> createState() =>
      _RemoteSourceBrowserPageState();
}

class _RemoteSourceBrowserPageState
    extends ConsumerState<RemoteSourceBrowserPage> {
  late String _path;
  SourceListingDto? _listing;
  Object? _error;
  bool _loading = false;
  bool _importing = false;
  bool _playing = false;
  late bool _selecting;
  int _run = 0;

  final Set<String> _selectedFolders = {};
  final Set<String> _selectedFiles = {};

  int get _sourceId => widget.source.id?.toInt() ?? 0;

  @override
  void initState() {
    super.initState();
    _path = normalizeRemotePath(widget.initialPath);
    _selecting = widget.startInSelectMode;
    _open(_path);
  }

  Future<void> _open(String path) async {
    final run = ++_run;
    setState(() {
      _path = path;
      _loading = true;
      _error = null;
      _listing = null;
    });
    try {
      final listing = await ref
          .read(sourceActionsProvider)
          .browseSaved(_sourceId, path);
      if (!mounted || run != _run) return;
      setState(() {
        _listing = listing;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || run != _run) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  String get _parent {
    final i = _path.lastIndexOf('/');
    return i < 0 ? '' : _path.substring(0, i);
  }

  String _child(String name) => _path.isEmpty ? name : '$_path/$name';

  bool _coveredBySelectedFolder(String itemPath) =>
      _selectedFolders.any((folder) => isPathUnderFolder(folder, itemPath));

  void _toggleFolder(String folderPath) {
    setState(() {
      if (_selectedFolders.contains(folderPath)) {
        _selectedFolders.remove(folderPath);
      } else {
        _selectedFolders.removeWhere((p) => isPathUnderFolder(folderPath, p));
        _selectedFiles.removeWhere((p) => isPathUnderFolder(folderPath, p));
        _selectedFolders.add(folderPath);
      }
      _selecting = true;
    });
  }

  void _toggleFile(String filePath) {
    if (_coveredBySelectedFolder(filePath)) return;
    setState(() {
      if (!_selectedFiles.remove(filePath)) {
        _selectedFiles.add(filePath);
      }
      _selecting = true;
    });
  }

  void _toggleAllHere(SourceListingDto listing) {
    final folderPaths = [for (final f in listing.folders) _child(f)];
    final filePaths = [for (final f in listing.files) f.path];
    final allChecked =
        folderPaths.every(
          (p) => _selectedFolders.contains(p) || _coveredBySelectedFolder(p),
        ) &&
        filePaths.every(
          (p) => _selectedFiles.contains(p) || _coveredBySelectedFolder(p),
        );
    setState(() {
      if (allChecked) {
        for (final p in folderPaths) {
          _selectedFolders.remove(p);
        }
        for (final p in filePaths) {
          _selectedFiles.remove(p);
        }
      } else {
        for (final p in folderPaths) {
          if (!_coveredBySelectedFolder(p)) {
            _selectedFolders.removeWhere((x) => isPathUnderFolder(p, x));
            _selectedFiles.removeWhere((x) => isPathUnderFolder(p, x));
            _selectedFolders.add(p);
          }
        }
        for (final p in filePaths) {
          if (!_coveredBySelectedFolder(p)) {
            _selectedFiles.add(p);
          }
        }
      }
      _selecting = true;
    });
  }

  Future<void> _playFileAt(List<SourceFileEntryDto> files, int index) async {
    if (_playing || files.isEmpty) return;
    setState(() => _playing = true);
    try {
      await ref
          .read(sourceActionsProvider)
          .playSourceFiles(
            _sourceId,
            [for (final f in files) f.path],
            index,
          );
    } catch (e) {
      if (mounted) showFeatureSnack(context, describeCoreError(e));
    } finally {
      if (mounted) setState(() => _playing = false);
    }
  }

  Future<void> _importSelection({
    List<String>? folders,
    List<String>? files,
  }) async {
    final targetFolders = folders ?? (_selectedFolders.toList()..sort());
    final targetFiles = files ?? (_selectedFiles.toList()..sort());
    if ((targetFolders.isEmpty && targetFiles.isEmpty) || _importing) return;
    setState(() => _importing = true);
    try {
      await ref
          .read(sourceActionsProvider)
          .importItems(
            _sourceId,
            folders: targetFolders,
            files: targetFiles,
          );
      if (!mounted) return;
      showFeatureSnack(context, SourcesStrings.importStarted);
      if (folders == null && files == null) {
        setState(() {
          _selectedFolders.clear();
          _selectedFiles.clear();
          _selecting = false;
        });
      }
    } catch (e) {
      if (mounted) showFeatureSnack(context, describeCoreError(e));
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    final listing = _listing;
    final hasSelection =
        _selectedFolders.isNotEmpty || _selectedFiles.isNotEmpty;

    return PopScope<void>(
      canPop: _path.isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _path.isNotEmpty) _open(_parent);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.source.name),
          actions: [
            if (listing != null && listing.files.isNotEmpty)
              IconButton(
                tooltip: SourcesStrings.playThisFolder,
                onPressed: _playing ? null : () => _playFileAt(listing.files, 0),
                icon: const Icon(Icons.play_arrow_rounded),
              ),
            IconButton(
              key: const ValueKey('remote-browser-toggle-select'),
              tooltip: _selecting
                  ? SourcesStrings.exitMultiSelect
                  : SourcesStrings.multiSelectImport,
              onPressed: () => setState(() {
                _selecting = !_selecting;
                if (!_selecting) {
                  _selectedFolders.clear();
                  _selectedFiles.clear();
                }
              }),
              icon: Icon(
                _selecting
                    ? Icons.check_box_rounded
                    : Icons.checklist_rounded,
              ),
            ),
            IconButton(
              tooltip: SourcesStrings.retry,
              onPressed: _loading ? null : () => _open(_path),
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildPathBar(context, listing),
            const Divider(height: 1),
            Expanded(child: _buildBody(context, listing)),
            if (_selecting || hasSelection)
              _buildSelectionBar(context, theme, colors, hasSelection),
          ],
        ),
      ),
    );
  }

  Widget _buildPathBar(BuildContext context, SourceListingDto? listing) {
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    final segments = _path.isEmpty ? const <String>[] : _path.split('/');
    final canSelectAll =
        _selecting &&
        listing != null &&
        (listing.folders.isNotEmpty || listing.files.isNotEmpty);

    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: context.featureGutter,
        vertical: LekisSpacing.xs,
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: SourcesStrings.browseUp,
            onPressed: _path.isEmpty ? null : () => _open(_parent),
            icon: const Icon(Icons.arrow_upward_rounded),
          ),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  TextButton(
                    onPressed: _path.isEmpty ? null : () => _open(''),
                    child: Text(SourcesStrings.browseRoot),
                  ),
                  for (var i = 0; i < segments.length; i++) ...[
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 16,
                      color: colors.onSurfaceVariant,
                    ),
                    TextButton(
                      onPressed: i == segments.length - 1
                          ? null
                          : () => _open(segments.take(i + 1).join('/')),
                      child: Text(
                        segments[i],
                        style: i == segments.length - 1
                            ? theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              )
                            : null,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (canSelectAll)
            TextButton(
              onPressed: () => _toggleAllHere(listing),
              child: Text(SourcesStrings.selectAllHere),
            ),
        ],
      ),
    );
  }

  Widget _buildBody(BuildContext context, SourceListingDto? listing) {
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
    );

    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: EdgeInsets.all(context.featureGutter),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '${SourcesStrings.browseFailed}：${describeCoreError(_error!)}',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.danger,
                ),
              ),
              const SizedBox(height: LekisSpacing.md),
              Wrap(
                spacing: LekisSpacing.sm,
                children: [
                  OutlinedButton(
                    onPressed: () => _open(_path),
                    child: Text(SourcesStrings.retry),
                  ),
                  if (_path.isNotEmpty)
                    TextButton(
                      onPressed: () => _open(''),
                      child: Text(SourcesStrings.browseRoot),
                    ),
                ],
              ),
            ],
          ),
        ),
      );
    }
    if (listing == null ||
        (listing.folders.isEmpty && listing.files.isEmpty)) {
      return Center(child: Text(SourcesStrings.remoteBrowserEmpty, style: muted));
    }

    final importedFolders = listing.importedFolders.toSet();
    final totalItems = listing.folders.length + listing.files.length;

    return ListView.builder(
      key: PageStorageKey('remote-browser:$_sourceId:$_path'),
      padding: EdgeInsets.only(bottom: LekisSpacing.xl),
      itemCount: totalItems + 1,
      itemBuilder: (context, index) {
        if (index == 0) {
          return Padding(
            padding: EdgeInsets.fromLTRB(
              context.featureGutter,
              LekisSpacing.sm,
              context.featureGutter,
              LekisSpacing.xs,
            ),
            child: Row(
              children: [
                Icon(
                  widget.source.kind.icon,
                  size: 16,
                  color: colors.onSurfaceVariant,
                ),
                const SizedBox(width: LekisSpacing.xs),
                Expanded(
                  child: Text(
                    SourcesStrings.remoteFolderSummary(
                      listing.folders.length,
                      listing.files.length,
                    ),
                    style: muted,
                  ),
                ),
              ],
            ),
          );
        }

        final itemIdx = index - 1;
        if (itemIdx < listing.folders.length) {
          final name = listing.folders[itemIdx];
          final folderPath = _child(name);
          final inherited = _coveredBySelectedFolder(folderPath);
          final checked = inherited || _selectedFolders.contains(folderPath);
          final imported = importedFolders.contains(name);

          return ListTile(
            key: ValueKey('live-folder:$folderPath'),
            minTileHeight: LekisSizes.touchTargetMin,
            leading: _selecting
                ? Checkbox(
                    value: checked,
                    onChanged: inherited ? null : (_) => _toggleFolder(folderPath),
                  )
                : Icon(Icons.folder_rounded, color: colors.accent),
            title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: inherited
                ? Text(SourcesStrings.includedByParent, style: muted)
                : imported
                ? Text(
                    SourcesStrings.importedBadge,
                    style: muted?.copyWith(color: colors.accent),
                  )
                : null,
            trailing: _selecting
                ? const Icon(Icons.chevron_right_rounded)
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: SourcesStrings.importToLibrary,
                        onPressed: _importing
                            ? null
                            : () => _importSelection(
                                folders: [folderPath],
                                files: const [],
                              ),
                        icon: Icon(
                          imported
                              ? Icons.library_add_check_outlined
                              : Icons.library_add_outlined,
                          size: 20,
                        ),
                      ),
                      const Icon(Icons.chevron_right_rounded),
                    ],
                  ),
            onTap: () => _open(folderPath),
            onLongPress: () => _toggleFolder(folderPath),
          );
        }

        final fileIdx = itemIdx - listing.folders.length;
        final file = listing.files[fileIdx];
        final inherited = _coveredBySelectedFolder(file.path);
        final checked = inherited || _selectedFiles.contains(file.path);
        final fmt = audioFormatLabel(file.name);
        final sizeText = formatRemoteFileSize(file.size);
        final metaParts = [
          if (fmt.isNotEmpty) fmt,
          if (sizeText.isNotEmpty) sizeText,
          if (inherited) SourcesStrings.includedByParent,
          if (file.imported) SourcesStrings.importedBadge,
        ];

        return ListTile(
          key: ValueKey('live-file:${file.path}'),
          minTileHeight: LekisSizes.touchTargetMin,
          leading: _selecting
              ? Checkbox(
                  value: checked,
                  onChanged: inherited ? null : (_) => _toggleFile(file.path),
                )
              : Icon(
                  Icons.music_note_rounded,
                  color: file.imported ? colors.accent : colors.onSurfaceVariant,
                ),
          title: Text(file.name, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: metaParts.isEmpty
              ? null
              : Text(metaParts.join(' · '), style: muted),
          trailing: _selecting
              ? IconButton(
                  tooltip: SourcesStrings.playNow,
                  onPressed: _playing
                      ? null
                      : () => _playFileAt(listing.files, fileIdx),
                  icon: const Icon(Icons.play_arrow_rounded),
                )
              : IconButton(
                  tooltip: file.imported
                      ? SourcesStrings.importedBadge
                      : SourcesStrings.importToLibrary,
                  onPressed: _importing
                      ? null
                      : () => _importSelection(
                          folders: const [],
                          files: [file.path],
                        ),
                  icon: Icon(
                    file.imported
                        ? Icons.library_add_check_rounded
                        : Icons.library_add_outlined,
                    size: 20,
                    color: file.imported ? colors.accent : null,
                  ),
                ),
          onTap: _selecting
              ? () => _toggleFile(file.path)
              : () => _playFileAt(listing.files, fileIdx),
          onLongPress: () => _toggleFile(file.path),
        );
      },
    );
  }

  Widget _buildSelectionBar(
    BuildContext context,
    ThemeData theme,
    LekisColors colors,
    bool hasSelection,
  ) {
    return Material(
      color: colors.surfaceVariant,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: context.featureGutter,
            vertical: LekisSpacing.sm,
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  SourcesStrings.selectedSummary(
                    _selectedFolders.length,
                    _selectedFiles.length,
                  ),
                  style: theme.textTheme.bodyMedium,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (hasSelection)
                TextButton(
                  onPressed: _importing
                      ? null
                      : () => setState(() {
                          _selectedFolders.clear();
                          _selectedFiles.clear();
                        }),
                  child: Text(SourcesStrings.clearSelection),
                ),
              const SizedBox(width: LekisSpacing.xs),
              FilledButton.icon(
                key: const ValueKey('remote-browser-import-selected'),
                onPressed: hasSelection && !_importing
                    ? () => _importSelection()
                    : null,
                icon: _importing
                    ? const SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.library_add_rounded),
                label: Text(SourcesStrings.importToLibrary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
