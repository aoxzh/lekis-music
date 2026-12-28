// Shared local-file & library-folder actions (Issue #23 & cohesive UX).
//
// Exposes an injectable [LocalFileGateway] so widget tests can exercise every
// reveal, locate, single-delete, CUE/shared-file block, and batch-delete flow
// without initializing native Rust FFI.

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/bridge/core_api.dart' as core;
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/downloads/downloads_models.dart'
    show formatBytes;
import 'package:lekis/src/features/library/folder_tree_state.dart';
import 'package:lekis/src/features/library/library_actions.dart'
    show describeCoreError;
import 'package:lekis/src/features/library/library_providers.dart'
    show
        FolderLocation,
        LibraryScope,
        LibrarySegment,
        librarySegmentProvider,
        librarySourceProvider,
        selectedFolderProvider;
import 'package:lekis/src/features/player/player_providers.dart'
    show playbackProvider;
import 'package:lekis/src/features/player/queue_history_list.dart'
    show queueHistoryProvider;
import 'package:lekis/src/features/player/video_target.dart'
    show PluginTrackRef;
import 'package:lekis/src/features/sources/source_kind_info.dart';
import 'package:lekis/src/features/sources/sources_providers.dart'
    show sourceActionsProvider, sourcesProvider;
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/platform/reveal_file.dart';
import 'package:lekis/src/shell/destinations.dart';
import 'package:lekis/src/shell/navigation_state.dart'
    show activeDestinationProvider;
import 'package:lekis/src/theme/theme.dart';
import 'package:lekis/src/widgets/adaptive_panel.dart';
import 'package:lekis/src/widgets/progress_dialog.dart';
import 'package:material_ui/material_ui.dart';

/// Injectable gateway over core local-file inspection/deletion APIs and OS
/// file manager helpers.
abstract interface class LocalFileGateway {
  bool get canReveal;
  bool get canDeleteLocalFiles;
  bool get isWindows;
  bool get isMacOS;

  Future<LocalTrackFileInfoDto?> trackLocalFileInfo(int trackId);
  Future<DeleteLocalTrackResultDto> deleteLocalTrackFile({
    required int trackId,
    required bool moveToTrash,
  });
  Future<String?> sourceLocalFolderPath({
    required int sourceId,
    required String relativePath,
  });
  Future<List<TrackSourceInfoDto>> trackSources(int trackId);
  Future<bool> revealFile(String path);
  Future<bool> revealDirectory(String path);
}

/// Whether the current platform allows direct disk deletion of local audio
/// files (desktop platforms only: Windows, macOS, Linux).
///
/// Android 11+ Scoped Storage and the iOS sandbox reject direct POSIX unlink
/// on shared media libraries without OS-mediated delete dialogs.
bool supportsLocalFileDelete({bool? isDesktopOverride}) {
  if (isDesktopOverride != null) return isDesktopOverride;
  return Platform.isWindows || Platform.isMacOS || Platform.isLinux;
}

/// Whether [row] should expose "Delete File from Disk" in track/queue menus.
bool canDeleteLocalFile(
  TrackRowDto row, {
  LocalFileGateway? gateway,
  bool onlinePlugin = false,
  bool? isDesktopOverride,
}) {
  if (onlinePlugin || row.id <= 0 || !row.isLocal) return false;
  if (isDesktopOverride != null) return isDesktopOverride;
  return gateway?.canDeleteLocalFiles ?? supportsLocalFileDelete();
}

/// Whether [row] can be located in Library → Folders.
///
/// Excludes synthetic negative IDs (podcasts/Connect) and online plugin tracks.
bool canLocateTrackInFolder(
  TrackRowDto row, {
  bool onlinePlugin = false,
  String? trackUid,
}) {
  if (onlinePlugin || row.id <= 0) return false;
  if (trackUid != null && PluginTrackRef.fromUid(trackUid) != null) {
    return false;
  }
  return true;
}

class _CoreLocalFileGateway implements LocalFileGateway {
  const _CoreLocalFileGateway();

  @override
  bool get canReveal => canRevealFiles;

  @override
  bool get canDeleteLocalFiles => supportsLocalFileDelete();

  @override
  bool get isWindows => Platform.isWindows;

  @override
  bool get isMacOS => Platform.isMacOS;

  @override
  Future<LocalTrackFileInfoDto?> trackLocalFileInfo(int trackId) =>
      core.trackLocalFileInfo(trackId: trackId);

  @override
  Future<DeleteLocalTrackResultDto> deleteLocalTrackFile({
    required int trackId,
    required bool moveToTrash,
  }) => core.deleteLocalTrackFile(trackId: trackId, moveToTrash: moveToTrash);

  @override
  Future<String?> sourceLocalFolderPath({
    required int sourceId,
    required String relativePath,
  }) => core.sourceLocalFolderPath(
    sourceId: sourceId,
    relativePath: relativePath,
  );

  @override
  Future<List<TrackSourceInfoDto>> trackSources(int trackId) =>
      core.trackSources(trackId: trackId);

  @override
  Future<bool> revealFile(String path) => revealFileInOs(path);

  @override
  Future<bool> revealDirectory(String path) => revealDirectoryInOs(path);
}

// Local wrappers avoid shadowing inside _CoreLocalFileGateway methods.
Future<bool> revealFileInOs(String path) => revealFile(path);
Future<bool> revealDirectoryInOs(String path) => revealDirectory(path);

final localFileGatewayProvider = Provider<LocalFileGateway>(
  (ref) => const _CoreLocalFileGateway(),
);

/// Platform-aware menu label for revealing a local audio file.
String revealFileMenuLabel(BuildContext context, {LocalFileGateway? gateway}) {
  final arb = context.l10n.arb;
  final isWin = gateway?.isWindows ?? Platform.isWindows;
  final isMac = gateway?.isMacOS ?? Platform.isMacOS;
  if (isWin) return arb.localFileShowInExplorer;
  if (isMac) return arb.localFileRevealInFinder;
  return arb.localFileShowInFileManager;
}

/// Platform-aware menu label for opening a local folder in the file manager.
String revealFolderMenuLabel(
  BuildContext context, {
  LocalFileGateway? gateway,
}) {
  final arb = context.l10n.arb;
  final isWin = gateway?.isWindows ?? Platform.isWindows;
  final isMac = gateway?.isMacOS ?? Platform.isMacOS;
  if (isWin) return arb.localFileShowFolderInExplorer;
  if (isMac) return arb.localFileRevealFolderInFinder;
  return arb.localFileShowFolderInFileManager;
}

/// Normalizes a VFS-relative file path to its parent directory path (`''` for
/// files stored directly at the source root).
@visibleForTesting
String parentVfsFolderPath(String relativePath) {
  final normalized = relativePath
      .replaceAll(r'\', '/')
      .replaceFirst(RegExp(r'^/+'), '');
  final slash = normalized.lastIndexOf('/');
  return slash <= 0 ? '' : normalized.substring(0, slash);
}

void _showSnack(BuildContext context, String message) {
  if (!context.mounted) return;
  _showSnackWithMessenger(ScaffoldMessenger.maybeOf(context), message);
}

void _showSnackWithMessenger(
  ScaffoldMessengerState? messenger,
  String message,
) {
  if (messenger == null || !messenger.mounted) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

String _deleteBlockedMessage(BuildContext context, LocalTrackFileInfoDto info) {
  final arb = context.l10n.arb;
  if (info.isCue) return arb.localFileDeleteBlockedCue;
  if (info.sharedTrackCount > 1) {
    return arb.localFileDeleteBlockedShared(info.sharedTrackCount);
  }
  final reason = info.deleteBlockedReason?.trim();
  if (reason != null && reason.isNotEmpty) return reason;
  return arb.localFileDeleteBlockedGeneric;
}

/// Reveals the highest-priority local file copy of [trackId] in the OS file
/// manager.
Future<bool> revealLocalTrack(
  BuildContext context,
  WidgetRef ref,
  int trackId,
) => revealLocalTrackWithContainer(
  context,
  ProviderScope.containerOf(context, listen: false),
  trackId,
);

/// Container-based variant safe to call after closing a modal overlay such as
/// the Command Palette.
Future<bool> revealLocalTrackWithContainer(
  BuildContext context,
  ProviderContainer container,
  int trackId,
) async {
  final gateway = container.read(localFileGatewayProvider);
  if (!gateway.canReveal || trackId <= 0) return false;
  final arb = context.l10n.arb;
  LocalTrackFileInfoDto? info;
  try {
    info = await gateway.trackLocalFileInfo(trackId);
  } catch (e) {
    if (context.mounted) {
      _showSnack(context, arb.localFileInspectFailed(describeCoreError(e)));
    }
    return false;
  }
  if (!context.mounted) return false;
  if (info == null || !info.existsOnDisk) {
    _showSnack(context, arb.localFileMissingOnDisk);
    return false;
  }
  final ok = await gateway.revealFile(info.absolutePath);
  if (!ok && context.mounted) {
    _showSnack(context, arb.localFileRevealFailed);
  }
  return ok;
}

/// Reveals a local source directory in the OS file manager.
Future<bool> revealLocalFolder(
  BuildContext context,
  WidgetRef ref,
  int sourceId,
  String relativePath,
) async {
  final gateway = ref.read(localFileGatewayProvider);
  if (!gateway.canReveal) return false;
  final arb = context.l10n.arb;
  String? absolutePath;
  try {
    absolutePath = await gateway.sourceLocalFolderPath(
      sourceId: sourceId,
      relativePath: relativePath,
    );
  } catch (e) {
    if (context.mounted) {
      _showSnack(context, arb.localFileRevealFailed);
    }
    return false;
  }
  if (!context.mounted) return false;
  if (absolutePath == null || absolutePath.isEmpty) {
    _showSnack(context, arb.localFileMissingOnDisk);
    return false;
  }
  final ok = await gateway.revealDirectory(absolutePath);
  if (!ok && context.mounted) {
    _showSnack(context, arb.localFileRevealFailed);
  }
  return ok;
}

/// Triggers a rescan of [sourceId] from a Folder Tree or Folder Header menu.
Future<void> rescanFolderSource(
  BuildContext context,
  WidgetRef ref,
  int sourceId,
  String sourceName,
) async {
  final arb = context.l10n.arb;
  try {
    await ref.read(sourceActionsProvider).rescan(sourceId);
    if (context.mounted) {
      _showSnack(context, arb.localFileRescanStarted(sourceName));
    }
  } catch (e) {
    if (context.mounted) {
      _showSnack(context, arb.localFileRescanFailed(describeCoreError(e)));
    }
  }
}

/// Jumps to Library → Folders and expands/selects the folder containing [row].
/// Works for both Local and NAS tracks on desktop and mobile.
Future<bool> locateTrackInLibraryFolder(
  BuildContext context,
  WidgetRef ref,
  TrackRowDto row,
) => locateTrackInLibraryFolderWithContainer(
  context,
  ProviderScope.containerOf(context, listen: false),
  row,
);

/// Container-based variant safe to call after closing a modal overlay such as
/// the Command Palette.
Future<bool> locateTrackInLibraryFolderWithContainer(
  BuildContext context,
  ProviderContainer container,
  TrackRowDto row,
) async {
  if (row.id <= 0) return false;
  final gateway = container.read(localFileGatewayProvider);
  final arb = context.l10n.arb;

  int? sourceId;
  String? sourceName;
  String? relativePath;
  SourceKindDto? sourceKind;

  if (row.isLocal) {
    try {
      final info = await gateway.trackLocalFileInfo(row.id);
      if (info != null) {
        sourceId = info.sourceId.toInt();
        relativePath = info.relativePath;
        sourceKind = SourceKindDto.local;
      }
    } catch (_) {
      // Fall through to trackSources.
    }
  }

  if (sourceId == null || relativePath == null) {
    try {
      final sources = await gateway.trackSources(row.id);
      final fsSources = [
        for (final s in sources)
          if (s.sourceKind.isFilesystem && s.path.trim().isNotEmpty) s,
      ];
      if (fsSources.isNotEmpty) {
        final chosen = fsSources.firstWhere(
          (s) => s.preferred,
          orElse: () => fsSources.first,
        );
        sourceId = chosen.sourceId.toInt();
        sourceName = chosen.sourceName;
        relativePath = chosen.path;
        sourceKind = chosen.sourceKind;
      }
    } catch (_) {
      // Handled by not-found message below.
    }
  }

  if (!context.mounted) return false;
  final targetScope = switch (sourceKind) {
    SourceKindDto.local => const LibraryScope.local(),
    SourceKindDto.smb ||
    SourceKindDto.webDav ||
    SourceKindDto.nfs ||
    SourceKindDto.sftp => const LibraryScope.nas(),
    _ => null,
  };
  if (sourceId == null || relativePath == null || targetScope == null) {
    _showSnack(context, arb.localFileFolderNotFound);
    return false;
  }

  if (sourceName == null || sourceName.isEmpty) {
    List<SourceConfigDto> configuredSources =
        container.read(sourcesProvider).value ?? const <SourceConfigDto>[];
    if (configuredSources.isEmpty) {
      try {
        configuredSources = await container.read(sourcesProvider.future);
      } catch (_) {}
    }
    for (final s in configuredSources) {
      if (s.id?.toInt() == sourceId) {
        sourceName = s.name;
        break;
      }
    }
  }
  if (!context.mounted) return false;
  final location = FolderLocation(
    sourceId: sourceId,
    sourceName: (sourceName == null || sourceName.isEmpty)
        ? 'Source $sourceId'
        : sourceName,
    path: parentVfsFolderPath(relativePath),
  );

  // Dismiss any active Now Playing route, sheet, or nested detail route.
  final localNav = Navigator.maybeOf(context);
  final rootNav = Navigator.maybeOf(context, rootNavigator: true);
  if (localNav != null && rootNav != null && !identical(localNav, rootNav)) {
    localNav.popUntil((route) => route.isFirst);
  }
  if (rootNav != null && rootNav.canPop()) {
    rootNav.popUntil((route) => route.isFirst);
  }

  // Apply destination, scope, tab, selection, and tree expansion.
  container.read(librarySourceProvider.notifier).set(targetScope);
  container.read(librarySegmentProvider.notifier).set(LibrarySegment.folders);
  container
      .read(folderTreeExpansionProvider.notifier)
      .expandAncestors(location, includeSelf: true);
  container.read(selectedFolderProvider.notifier).set(location);
  container
      .read(activeDestinationProvider.notifier)
      .set(LekisDestination.library);
  return true;
}

class _DeleteDialogResult {
  const _DeleteDialogResult({required this.moveToTrash});
  final bool moveToTrash;
}

/// Interactive confirmation flow to safely delete a single local audio file
/// from disk (with OS Trash default on desktop and CUE/shared-file protection).
Future<bool> deleteLocalTrackFileFlow(
  BuildContext context,
  WidgetRef ref,
  TrackRowDto row,
) async {
  // Capture container and messenger before the first await so unmounting the
  // originating row during EvictTrack/LibraryChanged cannot dispose `ref` or
  // drop the confirmation toast.
  final container = ProviderScope.containerOf(context, listen: false);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final gateway = container.read(localFileGatewayProvider);
  final arb = context.l10n.arb;

  if (!gateway.canDeleteLocalFiles) {
    _showSnack(context, arb.localFileDeleteBlockedGeneric);
    return false;
  }

  if (row.id <= 0 || !row.isLocal) {
    _showSnack(context, arb.localFileNotLocal);
    return false;
  }

  LocalTrackFileInfoDto? info;
  try {
    info = await gateway.trackLocalFileInfo(row.id);
  } catch (e) {
    if (context.mounted) {
      _showSnack(context, arb.localFileInspectFailed(describeCoreError(e)));
    }
    return false;
  }
  if (!context.mounted) return false;
  if (info == null) {
    _showSnack(context, arb.localFileNotLocal);
    return false;
  }

  if (!info.canDeleteFile) {
    final blocked = info;
    await showLekisPanel<void>(
      context,
      builder: (dialog) => LekisPanel(
        title: arb.localFileDeleteBlockedTitle,
        body: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(_deleteBlockedMessage(dialog, blocked)),
            const SizedBox(height: LekisSpacing.md),
            _PathPreviewCard(path: blocked.absolutePath),
          ],
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(dialog).pop(),
            child: Text(arb.playlistClose),
          ),
        ],
      ),
    );
    return false;
  }

  final isCurrent = container.read(playbackProvider).trackId == row.id;
  final result = await showLekisPanel<_DeleteDialogResult>(
    context,
    builder: (dialog) => _DeleteLocalTrackDialog(
      row: row,
      info: info!,
      isCurrent: isCurrent,
      supportsTrash: gateway.canReveal,
      isWindows: gateway.isWindows,
    ),
  );
  if (result == null || !context.mounted) return false;

  try {
    final outcome = await gateway.deleteLocalTrackFile(
      trackId: row.id,
      moveToTrash: result.moveToTrash,
    );
    container.invalidate(queueHistoryProvider);
    final title = row.title.isEmpty ? arb.playerDeleted : row.title;
    final msg = outcome.trashed
        ? (gateway.isWindows
              ? arb.localFileRecycled(title)
              : arb.localFileTrashed(title))
        : arb.localFileDeleted(title);
    _showSnackWithMessenger(messenger, msg);
    return true;
  } catch (e) {
    _showSnackWithMessenger(
      messenger,
      arb.localFileDeleteFailed(describeCoreError(e)),
    );
    return false;
  }
}

/// Summary confirmation flow to batch-delete selected local audio files while
/// automatically skipping CUE, shared, remote, and missing entries.
Future<bool> batchDeleteLocalTrackFilesFlow(
  BuildContext context,
  WidgetRef ref,
  List<TrackRowDto> rows,
) async {
  if (rows.isEmpty) return false;
  // Capture container and messenger before the first await so unmounting the
  // originating list during EvictTrack/LibraryChanged cannot dispose `ref` or
  // drop the summary toast.
  final container = ProviderScope.containerOf(context, listen: false);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final gateway = container.read(localFileGatewayProvider);
  final arb = context.l10n.arb;

  if (!gateway.canDeleteLocalFiles) {
    _showSnack(context, arb.localFileDeleteBlockedGeneric);
    return false;
  }

  final deletable = <({TrackRowDto row, LocalTrackFileInfoDto info})>[];
  var skipped = 0;
  var totalBytes = 0;

  for (final row in rows) {
    if (row.id <= 0 || !row.isLocal) {
      skipped++;
      continue;
    }
    try {
      final info = await gateway.trackLocalFileInfo(row.id);
      if (info == null || !info.canDeleteFile || !info.existsOnDisk) {
        skipped++;
        continue;
      }
      deletable.add((row: row, info: info));
      totalBytes += info.sizeBytes.toInt();
    } catch (_) {
      skipped++;
    }
  }

  if (!context.mounted) return false;
  if (deletable.isEmpty) {
    _showSnack(context, arb.localFileBatchDeleteNone);
    return false;
  }

  final result = await showLekisPanel<_DeleteDialogResult>(
    context,
    builder: (dialog) => _BatchDeleteLocalTracksDialog(
      count: deletable.length,
      totalBytes: totalBytes,
      skipped: skipped,
      supportsTrash: gateway.canReveal,
      isWindows: gateway.isWindows,
    ),
  );
  if (result == null || !context.mounted) return false;

  final progress = ValueNotifier<int>(0);
  final closeProgress = showProgressPanel(
    context,
    title: arb.localFileBatchDeleting,
    progress: progress,
    builder: (done) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        LinearProgressIndicator(
          value: deletable.isEmpty
              ? 0
              : (done / deletable.length).clamp(0.0, 1.0),
        ),
        const SizedBox(height: LekisSpacing.md),
        Text('$done / ${deletable.length}'),
      ],
    ),
  );

  var deleted = 0;
  var trashedCount = 0;
  var failed = 0;
  try {
    for (final item in deletable) {
      try {
        final outcome = await gateway.deleteLocalTrackFile(
          trackId: item.row.id,
          moveToTrash: result.moveToTrash,
        );
        deleted++;
        if (outcome.trashed) trashedCount++;
      } catch (_) {
        failed++;
      }
      progress.value++;
    }
  } finally {
    await closeProgress();
  }

  container.invalidate(queueHistoryProvider);
  final totalSkipped = skipped + failed;
  final msg = trashedCount > 0
      ? (gateway.isWindows
            ? arb.localFileBatchRecycledResult(deleted, totalSkipped)
            : arb.localFileBatchTrashedResult(deleted, totalSkipped))
      : arb.localFileBatchDeletedResult(deleted, totalSkipped);
  _showSnackWithMessenger(messenger, msg);
  return deleted > 0;
}

class _PathPreviewCard extends StatelessWidget {
  const _PathPreviewCard({required this.path});

  final String path;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(LekisSpacing.md),
      decoration: BoxDecoration(
        color: colors.surfaceVariant.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(LekisRadius.md),
        border: Border.all(color: colors.outline.withValues(alpha: 0.55)),
      ),
      child: SelectableText(
        path,
        style: theme.textTheme.bodySmall?.copyWith(
          fontFamily: 'monospace',
          height: 1.4,
        ),
      ),
    );
  }
}

class _DeleteLocalTrackDialog extends StatefulWidget {
  const _DeleteLocalTrackDialog({
    required this.row,
    required this.info,
    required this.isCurrent,
    required this.supportsTrash,
    required this.isWindows,
  });

  final TrackRowDto row;
  final LocalTrackFileInfoDto info;
  final bool isCurrent;
  final bool supportsTrash;
  final bool isWindows;

  @override
  State<_DeleteLocalTrackDialog> createState() =>
      _DeleteLocalTrackDialogState();
}

class _DeleteLocalTrackDialogState extends State<_DeleteLocalTrackDialog> {
  late bool _moveToTrash = widget.supportsTrash;

  @override
  Widget build(BuildContext context) {
    final arb = context.l10n.arb;
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    final format = widget.info.format?.trim().toUpperCase();
    final sizeText = formatBytes(widget.info.sizeBytes.toInt());
    final meta = [
      if (format != null && format.isNotEmpty) format,
      if (widget.info.sizeBytes > BigInt.zero) sizeText,
    ].join(' · ');

    final trashLabel = widget.isWindows
        ? arb.localFileMoveToRecycleBin
        : arb.localFileMoveToTrash;
    final trashHint = widget.isWindows
        ? arb.localFileRecycleBinHint
        : arb.localFileTrashHint;
    final confirmLabel = _moveToTrash
        ? (widget.isWindows
              ? arb.localFileConfirmRecycleBin
              : arb.localFileConfirmTrash)
        : arb.localFileConfirmDeletePermanently;

    return LekisPanel(
      title: arb.localFileDeleteTitle,
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.row.title,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          if (widget.row.artistLine.isNotEmpty)
            Text(
              widget.row.artistLine,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          if (meta.isNotEmpty) ...[
            const SizedBox(height: LekisSpacing.xs),
            Text(
              meta,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
                fontFeatures: LekisText.tabularFigures,
              ),
            ),
          ],
          const SizedBox(height: LekisSpacing.md),
          _PathPreviewCard(path: widget.info.absolutePath),
          if (widget.info.otherSourceCount > 0) ...[
            const SizedBox(height: LekisSpacing.md),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.info_outline_rounded,
                  size: 18,
                  color: colors.accent,
                ),
                const SizedBox(width: LekisSpacing.sm),
                Expanded(
                  child: Text(
                    arb.localFileDeleteOtherSourcesNote(
                      widget.info.otherSourceCount,
                    ),
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              ],
            ),
          ],
          if (widget.isCurrent) ...[
            const SizedBox(height: LekisSpacing.sm),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.graphic_eq_rounded,
                  size: 18,
                  color: colors.onSurfaceVariant,
                ),
                const SizedBox(width: LekisSpacing.sm),
                Expanded(
                  child: Text(
                    arb.localFileDeleteNowPlayingNote,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: LekisSpacing.md),
          if (widget.supportsTrash)
            CheckboxListTile(
              key: const ValueKey('local-delete.trash-toggle'),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _moveToTrash,
              onChanged: (value) =>
                  setState(() => _moveToTrash = value ?? true),
              title: Text(trashLabel),
              subtitle: Text(
                _moveToTrash ? trashHint : arb.localFilePermanentDeleteWarning,
                style: _moveToTrash
                    ? null
                    : theme.textTheme.bodySmall?.copyWith(color: colors.danger),
              ),
            )
          else
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.warning_amber_rounded,
                  size: 18,
                  color: colors.danger,
                ),
                const SizedBox(width: LekisSpacing.sm),
                Expanded(
                  child: Text(
                    arb.localFilePermanentDeleteWarning,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.danger,
                    ),
                  ),
                ),
              ],
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(arb.actionCancel),
        ),
        FilledButton(
          key: const ValueKey('local-delete.confirm'),
          style: _moveToTrash
              ? null
              : FilledButton.styleFrom(
                  backgroundColor: colors.danger,
                  foregroundColor: theme.colorScheme.onError,
                ),
          onPressed: () =>
              Navigator.of(context)
                  .pop(_DeleteDialogResult(moveToTrash: _moveToTrash)),
          child: Text(confirmLabel),
        ),
      ],
    );
  }
}

class _BatchDeleteLocalTracksDialog extends StatefulWidget {
  const _BatchDeleteLocalTracksDialog({
    required this.count,
    required this.totalBytes,
    required this.skipped,
    required this.supportsTrash,
    required this.isWindows,
  });

  final int count;
  final int totalBytes;
  final int skipped;
  final bool supportsTrash;
  final bool isWindows;

  @override
  State<_BatchDeleteLocalTracksDialog> createState() =>
      _BatchDeleteLocalTracksDialogState();
}

class _BatchDeleteLocalTracksDialogState
    extends State<_BatchDeleteLocalTracksDialog> {
  late bool _moveToTrash = widget.supportsTrash;

  @override
  Widget build(BuildContext context) {
    final arb = context.l10n.arb;
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    final trashLabel = widget.isWindows
        ? arb.localFileMoveToRecycleBin
        : arb.localFileMoveToTrash;
    final trashHint = widget.isWindows
        ? arb.localFileRecycleBinHint
        : arb.localFileTrashHint;
    final confirmLabel = _moveToTrash
        ? (widget.isWindows
              ? arb.localFileConfirmRecycleBin
              : arb.localFileConfirmTrash)
        : arb.localFileConfirmDeletePermanently;

    return LekisPanel(
      title: arb.localFileBatchDeleteTitle,
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            arb.localFileBatchDeleteSummary(
              widget.count,
              formatBytes(widget.totalBytes),
            ),
            style: theme.textTheme.bodyMedium,
          ),
          if (widget.skipped > 0) ...[
            const SizedBox(height: LekisSpacing.sm),
            Text(
              arb.localFileBatchDeleteSkipped(widget.skipped),
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
          const SizedBox(height: LekisSpacing.md),
          if (widget.supportsTrash)
            CheckboxListTile(
              key: const ValueKey('local-batch-delete.trash-toggle'),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _moveToTrash,
              onChanged: (value) =>
                  setState(() => _moveToTrash = value ?? true),
              title: Text(trashLabel),
              subtitle: Text(
                _moveToTrash ? trashHint : arb.localFilePermanentDeleteWarning,
                style: _moveToTrash
                    ? null
                    : theme.textTheme.bodySmall?.copyWith(color: colors.danger),
              ),
            )
          else
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.warning_amber_rounded,
                  size: 18,
                  color: colors.danger,
                ),
                const SizedBox(width: LekisSpacing.sm),
                Expanded(
                  child: Text(
                    arb.localFilePermanentDeleteWarning,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.danger,
                    ),
                  ),
                ),
              ],
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(arb.actionCancel),
        ),
        FilledButton(
          key: const ValueKey('local-batch-delete.confirm'),
          style: _moveToTrash
              ? null
              : FilledButton.styleFrom(
                  backgroundColor: colors.danger,
                  foregroundColor: theme.colorScheme.onError,
                ),
          onPressed: () =>
              Navigator.of(context)
                  .pop(_DeleteDialogResult(moveToTrash: _moveToTrash)),
          child: Text(confirmLabel),
        ),
      ],
    );
  }
}
