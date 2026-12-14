// 「选择文件夹」：添加 NAS 音源时逐级浏览远端目录，点一下选中子文件夹，
// 不用手打路径。目录内容由调用方给的 `load` 从核心取（`browse_source`）。

import 'package:lekis/src/widgets/adaptive_panel.dart';
import 'package:material_ui/material_ui.dart';

import '../../../bridge/dto.dart';
import '../../../theme/tokens.dart';
import '../common.dart';
import '../strings.dart';

/// 读一层目录。`path` 相对于音源根目录，`/` 分隔，空串是根。
typedef RemoteFolderLoader = Future<SourceListingDto> Function(String path);

/// 多选远端文件夹与单曲的返回结果。
@immutable
class RemoteSelectionResult {
  const RemoteSelectionResult({required this.folders, required this.files});

  final List<String> folders;
  final List<String> files;

  bool get isEmpty => folders.isEmpty && files.isEmpty;
}

/// 弹出文件夹浏览器（单选根子目录）。选中时返回相对路径（根目录是空串），取消时返回 `null`。
Future<String?> showRemoteFolderPicker(
  BuildContext context, {
  required RemoteFolderLoader load,
  String initialPath = '',
}) => showLekisSheet<String>(
  context,
  heightFactor: 0.85,
  builder: (context) => RemoteFolderBrowser(
    load: load,
    initialPath: initialPath,
    onClose: () => Navigator.of(context).pop(),
    onPick: (path) => Navigator.of(context).pop(path),
  ),
);

/// 弹出远端内容多选浏览器：支持跨目录勾选多个文件夹和单首音乐文件。
Future<RemoteSelectionResult?> showRemoteContentPicker(
  BuildContext context, {
  required RemoteFolderLoader load,
  List<String> initialFolders = const [],
  List<String> initialFiles = const [],
  String? title,
  String? confirmLabel,
  bool allowEmptyConfirm = false,
}) => showLekisSheet<RemoteSelectionResult>(
  context,
  heightFactor: 0.88,
  builder: (context) => RemoteContentPicker(
    load: load,
    initialFolders: initialFolders,
    initialFiles: initialFiles,
    title: title,
    confirmLabel: confirmLabel,
    allowEmptyConfirm: allowEmptyConfirm,
    onClose: () => Navigator.of(context).pop(),
    onConfirm: (result) => Navigator.of(context).pop(result),
  ),
);

/// 判断 `path` 是否位于 `folder`（含子目录）之下。
bool isPathUnderFolder(String folder, String path) {
  if (folder.isEmpty) return path.isNotEmpty;
  return path.length > folder.length + 1 &&
      path.startsWith(folder) &&
      path.codeUnitAt(folder.length) == 0x2F; // '/'
}

/// 把文件字节大小格式化成紧凑可读文本（如 `32.4 MB`）。
String formatRemoteFileSize(BigInt bytes) {
  final value = bytes.toDouble();
  if (value <= 0) return '';
  const units = ['B', 'KB', 'MB', 'GB'];
  var size = value;
  var unit = 0;
  while (size >= 1024 && unit < units.length - 1) {
    size /= 1024;
    unit++;
  }
  final digits = unit <= 1 ? 0 : 1;
  return '${size.toStringAsFixed(digits)} ${units[unit]}';
}

/// 从音频文件名提取大写扩展名徽章（如 `FLAC`、`MP3`）。
String audioFormatLabel(String name) {
  final dot = name.lastIndexOf('.');
  if (dot < 0 || dot >= name.length - 1) return '';
  return name.substring(dot + 1).toUpperCase();
}

/// 把用户输入的子路径规范成 `a/b`（去掉首尾斜杠、`.` 和空段）。
String normalizeRemotePath(String raw) => raw
    .split(RegExp(r'[\\/]'))
    .where((s) => s.isNotEmpty && s != '.')
    .join('/');

class RemoteFolderBrowser extends StatefulWidget {
  const RemoteFolderBrowser({
    super.key,
    required this.load,
    required this.onPick,
    this.onClose,
    this.initialPath = '',
  });

  final RemoteFolderLoader load;
  final ValueChanged<String> onPick;
  final VoidCallback? onClose;
  final String initialPath;

  @override
  State<RemoteFolderBrowser> createState() => _RemoteFolderBrowserState();
}

class _RemoteFolderBrowserState extends State<RemoteFolderBrowser> {
  late String _path;
  SourceListingDto? _listing;
  Object? _error;
  bool _loading = false;

  /// 每次跳转的序号：快速连点时只认最后一次的结果。
  int _run = 0;

  @override
  void initState() {
    super.initState();
    _path = normalizeRemotePath(widget.initialPath);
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
      final listing = await widget.load(path);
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
    );
    final listing = _listing;
    final error = _error;

    return PopScope<String>(
      canPop: widget.onClose == null || _path.isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && widget.onClose != null && _path.isNotEmpty) {
          _open(_parent);
        }
      },
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          context.featureGutter,
          0,
          context.featureGutter,
          LekisSpacing.lg + MediaQuery.paddingOf(context).bottom,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    SourcesStrings.browseTitle,
                    style: theme.textTheme.titleLarge,
                  ),
                ),
                if (widget.onClose != null)
                  IconButton(
                    tooltip: MaterialLocalizations.of(context)
                        .closeButtonTooltip,
                    icon: const Icon(Icons.close_rounded),
                    onPressed: widget.onClose,
                  ),
              ],
            ),
            const SizedBox(height: LekisSpacing.sm),
            Row(
              children: [
                IconButton(
                  key: const ValueKey('remote-folder-up'),
                  tooltip: SourcesStrings.browseUp,
                  onPressed: _path.isEmpty ? null : () => _open(_parent),
                  icon: const Icon(Icons.arrow_upward),
                ),
                const SizedBox(width: LekisSpacing.xs),
                Expanded(
                  child: Text(
                    _path.isEmpty ? SourcesStrings.browseRoot : '/$_path',
                    key: const ValueKey('remote-folder-path'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
            const Divider(),
            Expanded(child: _body(context, listing, error, muted)),
            const SizedBox(height: LekisSpacing.sm),
            if (listing != null)
              Padding(
                padding: const EdgeInsets.only(bottom: LekisSpacing.sm),
                child: Text(
                  SourcesStrings.browseAudioCount(listing.audioFiles),
                  style: muted,
                ),
              ),
            FilledButton.icon(
              key: const ValueKey('remote-folder-pick'),
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, LekisSizes.touchTargetMin),
              ),
              onPressed: listing == null ? null : () => widget.onPick(_path),
              icon: const Icon(Icons.check),
              label: Text(SourcesStrings.browseUseThis),
            ),
          ],
        ),
      ),
    );
  }

  Widget _body(
    BuildContext context,
    SourceListingDto? listing,
    Object? error,
    TextStyle? muted,
  ) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '${SourcesStrings.browseFailed}：${describeCoreError(error)}',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: context.lekisColors.danger),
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
      );
    }
    final folders = listing?.folders ?? const <String>[];
    if (folders.isEmpty) {
      return Center(child: Text(SourcesStrings.browseEmpty, style: muted));
    }
    return TweenAnimationBuilder<double>(
      key: ValueKey(_path),
      duration: lekisPanelMotion(context).reverseDuration ?? Duration.zero,
      curve: Curves.easeOutCubic,
      tween: Tween(begin: 0.0, end: 1.0),
      builder: (_, opacity, child) => Opacity(opacity: opacity, child: child),
      child: ListView.builder(
        key: PageStorageKey(_path),
        itemCount: folders.length,
        itemBuilder: (context, i) {
          final name = folders[i];
          return ListTile(
            key: ValueKey('remote-folder:$name'),
            minTileHeight: LekisSizes.touchTargetMin,
            leading: Icon(Icons.folder, color: context.lekisColors.accent),
            title: Text(name),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _open(_child(name)),
          );
        },
      ),
    );
  }
}

/// 跨目录多选远端文件夹与单个音频文件的选择器（添加音源 / 管理扫描范围共用）。
class RemoteContentPicker extends StatefulWidget {
  const RemoteContentPicker({
    super.key,
    required this.load,
    required this.onConfirm,
    this.onClose,
    this.initialFolders = const [],
    this.initialFiles = const [],
    this.title,
    this.confirmLabel,
    this.allowEmptyConfirm = false,
  });

  final RemoteFolderLoader load;
  final ValueChanged<RemoteSelectionResult> onConfirm;
  final VoidCallback? onClose;
  final List<String> initialFolders;
  final List<String> initialFiles;
  final String? title;
  final String? confirmLabel;
  final bool allowEmptyConfirm;

  @override
  State<RemoteContentPicker> createState() => _RemoteContentPickerState();
}

class _RemoteContentPickerState extends State<RemoteContentPicker> {
  String _path = '';
  SourceListingDto? _listing;
  Object? _error;
  bool _loading = false;
  int _run = 0;

  late final Set<String> _selectedFolders;
  late final Set<String> _selectedFiles;

  @override
  void initState() {
    super.initState();
    _selectedFolders = {
      for (final f in widget.initialFolders)
        if (normalizeRemotePath(f).isNotEmpty) normalizeRemotePath(f),
    };
    _selectedFiles = {
      for (final f in widget.initialFiles)
        if (normalizeRemotePath(f).isNotEmpty) normalizeRemotePath(f),
    };
    _open('');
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
      final listing = await widget.load(path);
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
    });
  }

  void _toggleFile(String filePath) {
    if (_coveredBySelectedFolder(filePath)) return;
    setState(() {
      if (!_selectedFiles.remove(filePath)) {
        _selectedFiles.add(filePath);
      }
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
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
    );
    final listing = _listing;
    final hasSelection =
        _selectedFolders.isNotEmpty || _selectedFiles.isNotEmpty;
    final canConfirm = widget.allowEmptyConfirm || hasSelection;

    return PopScope<RemoteSelectionResult>(
      canPop: widget.onClose == null || _path.isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && widget.onClose != null && _path.isNotEmpty) {
          _open(_parent);
        }
      },
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          context.featureGutter,
          0,
          context.featureGutter,
          LekisSpacing.lg + MediaQuery.paddingOf(context).bottom,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    widget.title ?? SourcesStrings.pickFoldersAndSongs,
                    style: theme.textTheme.titleLarge,
                  ),
                ),
                if (widget.onClose != null)
                  IconButton(
                    tooltip: MaterialLocalizations.of(context)
                        .closeButtonTooltip,
                    icon: const Icon(Icons.close_rounded),
                    onPressed: widget.onClose,
                  ),
              ],
            ),
            const SizedBox(height: LekisSpacing.xs),
            Row(
              children: [
                IconButton(
                  key: const ValueKey('remote-content-up'),
                  tooltip: SourcesStrings.browseUp,
                  onPressed: _path.isEmpty ? null : () => _open(_parent),
                  icon: const Icon(Icons.arrow_upward),
                ),
                const SizedBox(width: LekisSpacing.xs),
                Expanded(
                  child: Text(
                    _path.isEmpty ? SourcesStrings.browseRoot : '/$_path',
                    key: const ValueKey('remote-content-path'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
                if (listing != null &&
                    (listing.folders.isNotEmpty || listing.files.isNotEmpty))
                  TextButton(
                    key: const ValueKey('remote-content-select-all'),
                    onPressed: () => _toggleAllHere(listing),
                    child: Text(SourcesStrings.selectAllHere),
                  ),
              ],
            ),
            const Divider(),
            Expanded(child: _body(context, listing, _error, muted)),
            const SizedBox(height: LekisSpacing.sm),
            Row(
              children: [
                Expanded(
                  child: Text(
                    SourcesStrings.selectedSummary(
                      _selectedFolders.length,
                      _selectedFiles.length,
                    ),
                    key: const ValueKey('remote-content-summary'),
                    style: muted,
                  ),
                ),
                if (hasSelection)
                  TextButton(
                    onPressed: () => setState(() {
                      _selectedFolders.clear();
                      _selectedFiles.clear();
                    }),
                    child: Text(SourcesStrings.clearSelection),
                  ),
              ],
            ),
            const SizedBox(height: LekisSpacing.xs),
            FilledButton.icon(
              key: const ValueKey('remote-content-confirm'),
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, LekisSizes.touchTargetMin),
              ),
              onPressed: canConfirm
                  ? () => widget.onConfirm(
                      RemoteSelectionResult(
                        folders: _selectedFolders.toList()..sort(),
                        files: _selectedFiles.toList()..sort(),
                      ),
                    )
                  : null,
              icon: const Icon(Icons.check),
              label: Text(
                widget.confirmLabel ?? SourcesStrings.confirmSelection,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _body(
    BuildContext context,
    SourceListingDto? listing,
    Object? error,
    TextStyle? muted,
  ) {
    final colors = context.lekisColors;
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '${SourcesStrings.browseFailed}：${describeCoreError(error)}',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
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
      );
    }
    if (listing == null ||
        (listing.folders.isEmpty && listing.files.isEmpty)) {
      return Center(
        child: Text(SourcesStrings.remoteBrowserEmpty, style: muted),
      );
    }
    final importedFolders = listing.importedFolders.toSet();
    final total = listing.folders.length + listing.files.length;
    return ListView.builder(
      key: PageStorageKey('content:$_path'),
      itemCount: total,
      itemBuilder: (context, i) {
        if (i < listing.folders.length) {
          final name = listing.folders[i];
          final folderPath = _child(name);
          final inherited = _coveredBySelectedFolder(folderPath);
          final checked = inherited || _selectedFolders.contains(folderPath);
          final imported = importedFolders.contains(name);
          return ListTile(
            key: ValueKey('pick-folder:$folderPath'),
            minTileHeight: LekisSizes.touchTargetMin,
            leading: Checkbox(
              key: ValueKey('pick-folder-cb:$folderPath'),
              value: checked,
              onChanged: inherited ? null : (_) => _toggleFolder(folderPath),
            ),
            title: Row(
              children: [
                Icon(Icons.folder_rounded, size: 20, color: colors.accent),
                const SizedBox(width: LekisSpacing.sm),
                Expanded(
                  child: Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            subtitle: inherited
                ? Text(SourcesStrings.includedByParent, style: muted)
                : imported
                ? Text(
                    SourcesStrings.importedBadge,
                    style: muted?.copyWith(color: colors.accent),
                  )
                : null,
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => _open(folderPath),
          );
        }

        final file = listing.files[i - listing.folders.length];
        final inherited = _coveredBySelectedFolder(file.path);
        final checked = inherited || _selectedFiles.contains(file.path);
        final fmt = audioFormatLabel(file.name);
        final size = formatRemoteFileSize(file.size);
        final meta = [
          if (fmt.isNotEmpty) fmt,
          if (size.isNotEmpty) size,
          if (inherited) SourcesStrings.includedByParent,
          if (file.imported) SourcesStrings.importedBadge,
        ];
        return ListTile(
          key: ValueKey('pick-file:${file.path}'),
          minTileHeight: LekisSizes.touchTargetMin,
          leading: Checkbox(
            key: ValueKey('pick-file-cb:${file.path}'),
            value: checked,
            onChanged: inherited ? null : (_) => _toggleFile(file.path),
          ),
          title: Text(
            file.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: meta.isEmpty ? null : Text(meta.join(' · '), style: muted),
          onTap: inherited ? null : () => _toggleFile(file.path),
        );
      },
    );
  }
}
