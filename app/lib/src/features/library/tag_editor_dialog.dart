// 标签编辑对话框（LIB-13 / ENR-08）。
//
// 两个动作严格分开：
//   * 仅保存到资料库：只写覆盖层，不碰音频文件；
//   * 写入文件：二次确认后由核心先备份、再临时文件 + 原子替换。

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge.dart' show Int64List;
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/features/library/library_actions.dart';
import 'package:lekis/src/features/library/tag_editor_model.dart';
import 'package:lekis/src/bridge/core_api.dart' as core;
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/rust/api/error.dart';
import 'package:lekis/src/theme/tokens.dart';
import 'package:lekis/src/widgets/adaptive_panel.dart';
import 'package:material_ui/material_ui.dart';

/// 打开单曲标签编辑。
Future<void> showTrackTagEditor(
  BuildContext context, {
  required int trackId,
  String? trackTitle,
}) {
  return showLekisPanel<void>(
    context,
    dismissible: false,
    builder: (_) => TagEditorDialog(trackIds: [trackId], title: trackTitle),
  );
}

/// 打开批量标签编辑。字段留空表示保持每首歌原来的值。
Future<void> showBatchTagEditor(
  BuildContext context, {
  required List<int> trackIds,
}) {
  return showLekisPanel<void>(
    context,
    dismissible: false,
    builder: (_) => TagEditorDialog(trackIds: trackIds),
  );
}

/// 单曲 / 批量共用的标签编辑面板：宽窗口是居中对话框，手机是底部面板。
class TagEditorDialog extends ConsumerStatefulWidget {
  const TagEditorDialog({super.key, required this.trackIds, this.title});

  final List<int> trackIds;
  final String? title;

  @override
  ConsumerState<TagEditorDialog> createState() => _TagEditorDialogState();
}

class _TagEditorDialogState extends ConsumerState<TagEditorDialog> {
  final _title = TextEditingController();
  final _artist = TextEditingController();
  final _album = TextEditingController();
  final _albumArtist = TextEditingController();
  final _trackNo = TextEditingController();
  final _discNo = TextEditingController();
  final _year = TextEditingController();
  final _genre = TextEditingController();
  final _comment = TextEditingController();
  final _composer = TextEditingController();
  final _lyricist = TextEditingController();
  final _musicbrainzTrackId = TextEditingController();
  final _musicbrainzAlbumId = TextEditingController();

  bool _loading = true;
  bool _busy = false;
  TagEditDraft? _pendingWrite;
  List<BatchTagWriteItemDto>? _results;

  /// 这首歌在资料库里有覆盖过的标签（"还原为文件标签"才有意义）。
  bool _hasOverrides = false;
  String? _loadError;
  String? _formError;

  bool get _batch => widget.trackIds.length > 1;
  int get _singleId => widget.trackIds.first;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final controller in [
      _title,
      _artist,
      _album,
      _albumArtist,
      _trackNo,
      _discNo,
      _year,
      _genre,
      _comment,
      _composer,
      _lyricist,
      _musicbrainzTrackId,
      _musicbrainzAlbumId,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    if (_batch) {
      setState(() => _loading = false);
      return;
    }
    try {
      final track = await core.getTrack(trackId: _singleId);
      final overrides = await core.trackTagOverrides(trackId: _singleId);
      _hasOverrides = overrides != null && _anyOverride(overrides);
      TrackTagOverridesDto? fileTags;
      try {
        fileTags = await core.readTrackFileTags(trackId: _singleId);
      } catch (_) {
        // 文件不可读时仍然可以编辑资料库覆盖层。
      }
      final draft = TagEditDraft.forTrack(
        track: track,
        overrides: overrides,
        fileTags: fileTags,
      );
      if (!mounted) return;
      _applyDraft(draft);
    } catch (error) {
      if (!mounted) return;
      _loadError = describeCoreError(error);
    }
    if (mounted) setState(() => _loading = false);
  }

  void _applyDraft(TagEditDraft draft) {
    _title.text = draft.title;
    _artist.text = draft.artist;
    _album.text = draft.album;
    _albumArtist.text = draft.albumArtist;
    _trackNo.text = draft.trackNo;
    _discNo.text = draft.discNo;
    _year.text = draft.year;
    _genre.text = draft.genre;
    _comment.text = draft.comment;
    _composer.text = draft.composer;
    _lyricist.text = draft.lyricist;
    _musicbrainzTrackId.text = draft.musicbrainzTrackId;
    _musicbrainzAlbumId.text = draft.musicbrainzAlbumId;
  }

  TagEditDraft _readDraft() => TagEditDraft(
    title: _title.text,
    artist: _artist.text,
    album: _album.text,
    albumArtist: _albumArtist.text,
    trackNo: _trackNo.text,
    discNo: _discNo.text,
    year: _year.text,
    genre: _genre.text,
    comment: _comment.text,
    composer: _composer.text,
    lyricist: _lyricist.text,
    musicbrainzTrackId: _musicbrainzTrackId.text,
    musicbrainzAlbumId: _musicbrainzAlbumId.text,
  );

  Future<void> _saveOnly() async {
    final draft = _readDraft();
    final error = draft.validate();
    if (error != null) {
      setState(() => _formError = error);
      return;
    }
    if (_batch && draft.isEmpty) {
      setState(() => _formError = L10n.arb.libraryFillInAtLeastOne);
      return;
    }
    setState(() {
      _busy = true;
      _formError = null;
    });
    try {
      if (_batch) {
        final failures = await _saveBatchOverrides(draft);
        if (!mounted) return;
        if (failures.isNotEmpty) {
          setState(
            () =>
                _formError = L10n.arb.libraryCouldntSaveSongs(failures.length),
          );
          return;
        }
      } else {
        await core.setTrackTagOverrides(
          trackId: _singleId,
          fields: draft.toOverrides(),
        );
      }
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      final count = widget.trackIds.length;
      Navigator.of(context).pop();
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              count == 1
                  ? L10n.arb.librarySavedToLibraryFileUnchanged
                  : L10n.arb.librarySavedTagsForSongsTo(count),
            ),
          ),
        );
    } catch (error) {
      if (mounted) setState(() => _formError = describeCoreError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<List<int>> _saveBatchOverrides(TagEditDraft draft) async {
    final failures = <int>[];
    for (final id in widget.trackIds) {
      try {
        final existing = await core.trackTagOverrides(trackId: id);
        final merged = draft.mergeInto(existing);
        await core.setTrackTagOverrides(
          trackId: id,
          fields: merged ?? const TrackTagOverridesDto(),
        );
      } catch (_) {
        failures.add(id);
      }
    }
    return failures;
  }

  static bool _anyOverride(TrackTagOverridesDto o) => [
    o.title,
    o.artist,
    o.album,
    o.albumArtist,
    o.trackNo,
    o.discNo,
    o.year,
    o.genre,
    o.comment,
    o.composer,
    o.lyricist,
    o.musicbrainzTrackId,
    o.musicbrainzAlbumId,
  ].any((v) => v != null);

  /// 丢掉资料库里的修改，回到文件本身的标签（不动文件）。
  Future<void> _clearOverrides() async {
    setState(() {
      _busy = true;
      _formError = null;
    });
    try {
      await core.clearTrackTagOverrides(trackId: _singleId);
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(L10n.arb.libraryRevertedToFileTags)),
        );
    } catch (error) {
      if (mounted) setState(() => _formError = describeCoreError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _writeFile() async {
    final draft = _readDraft();
    final error = draft.validate();
    if (error != null) {
      setState(() => _formError = error);
      return;
    }
    if (draft.isEmpty) {
      setState(() => _formError = L10n.arb.libraryFillInAtLeastOne2);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _pendingWrite = draft);
  }

  void _cancelWrite() => setState(() => _pendingWrite = null);

  Widget _confirmWrite(TagEditDraft draft) => LekisPanel(
    step: 'confirm',
    title: L10n.arb.libraryWriteToAudioFile,
    body: Text(L10n.arb.libraryThisChangesTheAudioFile),
    actions: [
      TextButton(
        onPressed: _busy ? null : _cancelWrite,
        child: Text(L10n.arb.actionCancel),
      ),
      FilledButton.icon(
        onPressed: _busy ? null : () => _commitWrite(draft),
        icon: _busy
            ? const LekisPanelProgress()
            : const Icon(Icons.save_rounded),
        label: Text(L10n.arb.libraryWrite),
      ),
    ],
  );

  Future<void> _commitWrite(TagEditDraft draft) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _formError = null;
    });
    try {
      // 先保存覆盖层，核心写文件时读的就是它。
      if (_batch) {
        final failures = await _saveBatchOverrides(draft);
        if (failures.isNotEmpty) {
          if (!mounted) return;
          setState(
            () => _formError = L10n.arb.libraryCouldntSaveEditsNothingWritten(
              failures.length,
            ),
          );
          return;
        }
      } else {
        await core.setTrackTagOverrides(
          trackId: _singleId,
          fields: draft.toOverrides(),
        );
      }
      if (!mounted) return;

      late final List<BatchTagWriteItemDto> items;
      if (_batch) {
        items = await core.batchWriteTrackTags(
          trackIds: Int64List.fromList(widget.trackIds),
        );
      } else {
        try {
          final result = await core.writeTrackTags(trackId: _singleId);
          items = [BatchTagWriteItemDto(trackId: _singleId, result: result)];
        } catch (error) {
          items = [
            BatchTagWriteItemDto(
              trackId: _singleId,
              errorKind: error is CoreError ? error.kind : ErrorKind.internal,
              error: error is CoreError ? error.detail : '$error',
            ),
          ];
        }
      }
      if (!mounted) return;
      setState(() => _results = items);
    } catch (error) {
      if (mounted) setState(() => _formError = describeCoreError(error));
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _pendingWrite = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final draft = _pendingWrite;
    final results = _results;
    return PopScope<void>(
      canPop: !_busy && draft == null,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && !_busy && draft != null) _cancelWrite();
      },
      child: results != null
          ? _TagWriteResultDialog(items: results)
          : draft != null
          ? _confirmWrite(draft)
          : _editor(context),
    );
  }

  Widget _editor(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    final close = _busy ? null : () => Navigator.of(context).pop();
    final ready = !_loading && _loadError == null;
    return LekisPanel(
      step: 'editor',
      title: _batch
          ? L10n.arb.libraryEditTagsForSelection
          : L10n.arb.libraryEditTags,
      subtitle: _batch
          ? L10n.arb.librarySongsSelectedEmptyFieldsStay(widget.trackIds.length)
          : widget.title,
      onClose: close,
      error: _formError,
      actions: [
        TextButton(onPressed: close, child: Text(L10n.arb.actionCancel)),
        if (!_batch && _hasOverrides)
          TextButton.icon(
            key: const ValueKey('tag-editor.clear-overrides'),
            onPressed: _busy || !ready ? null : _clearOverrides,
            icon: const Icon(Icons.restore_rounded),
            label: Text(L10n.arb.libraryRevertToFileTags),
          ),
        OutlinedButton.icon(
          key: const ValueKey('tag-editor.save-library'),
          onPressed: _busy || !ready ? null : _saveOnly,
          icon: const Icon(Icons.library_add_outlined),
          label: Text(L10n.arb.librarySaveToLibraryOnly),
        ),
        FilledButton.icon(
          key: const ValueKey('tag-editor.write-file'),
          onPressed: _busy || !ready ? null : _writeFile,
          icon: _busy
              ? const LekisPanelProgress()
              : const Icon(Icons.save_rounded),
          label: Text(L10n.arb.libraryWriteToFile),
        ),
      ],
      body: _buildBody(theme, colors),
    );
  }

  Widget _buildBody(ThemeData theme, LekisColors colors) {
    if (_loading) {
      return const SizedBox(
        height: LekisSizes.gridArtworkMin,
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_loadError != null) {
      return Text(
        L10n.arb.libraryCouldntLoad2(_loadError!),
        style: theme.textTheme.bodyMedium?.copyWith(color: colors.danger),
      );
    }
    Widget section(String label) => Padding(
      padding: const EdgeInsets.only(
        top: LekisSpacing.sm,
        bottom: LekisSpacing.sm,
      ),
      child: Text(
        label,
        style: theme.textTheme.labelMedium?.copyWith(
          color: colors.onSurfaceVariant,
        ),
      ),
    );
    const gap = SizedBox(width: LekisSpacing.md);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          _batch
              ? L10n.arb.libraryFillInTheFieldsTo
              : L10n.arb.librarySaveToLibraryOnlyChanges,
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: LekisSpacing.md),
        section(L10n.arb.libraryDetails),
        _field(_title, L10n.arb.enrichTagTitle),
        _field(
          _artist,
          L10n.arb.cmdPaletteArtist,
          hint: L10n.arb.librarySeparateMultipleArtistsWith,
        ),
        _field(_album, L10n.arb.enrichTagAlbum),
        _field(_albumArtist, L10n.arb.libraryAlbumArtist),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _field(_trackNo, L10n.arb.libraryTrack, number: true),
            ),
            gap,
            Expanded(
              child: _field(_discNo, L10n.arb.libraryDisc, number: true),
            ),
            gap,
            Expanded(
              child: _field(_year, L10n.arb.enrichTagYear, number: true),
            ),
          ],
        ),
        _field(
          _genre,
          L10n.arb.libraryGenre,
          hint: L10n.arb.librarySeparateMultipleGenresWith,
        ),
        section(L10n.arb.libraryCredits),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: _field(_composer, L10n.arb.libraryComposer)),
            gap,
            Expanded(child: _field(_lyricist, L10n.arb.libraryLyricist)),
          ],
        ),
        _field(_comment, L10n.arb.libraryComment, maxLines: 3),
        section('MusicBrainz'),
        _field(_musicbrainzTrackId, L10n.arb.libraryRecordingId),
        _field(_musicbrainzAlbumId, L10n.arb.libraryReleaseId),
        Text(
          L10n.arb.librarySupportsMp3FlacM4aAac,
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  /// Fields use the theme's filled style (same as every other form).
  Widget _field(
    TextEditingController controller,
    String label, {
    String? hint,
    bool number = false,
    int maxLines = 1,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: LekisPanel.fieldGap),
      child: TextField(
        controller: controller,
        enabled: !_busy,
        maxLines: maxLines,
        keyboardType: number ? TextInputType.number : TextInputType.text,
        decoration: InputDecoration(labelText: label, hintText: hint),
      ),
    );
  }
}

/// 写回 / 恢复结果。失败项提供“从备份恢复”。
Future<void> showTagWriteResultDialog(
  BuildContext context, {
  required List<BatchTagWriteItemDto> items,
}) {
  return showLekisPanel<void>(
    context,
    builder: (_) => _TagWriteResultDialog(items: items),
  );
}

class _TagWriteResultDialog extends StatefulWidget {
  const _TagWriteResultDialog({required this.items});

  final List<BatchTagWriteItemDto> items;

  @override
  State<_TagWriteResultDialog> createState() => _TagWriteResultDialogState();
}

class _TagWriteResultDialogState extends State<_TagWriteResultDialog> {
  final _restoring = <int>{};
  final _restored = <int>{};

  bool get _allSuccess =>
      widget.items.every((item) => item.result != null) &&
      widget.items.every((item) => !_restored.contains(_id(item)));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    final success = widget.items.where((item) => item.result != null).length;
    final failed = widget.items.length - success;
    return LekisPanel(
      step: 'result',
      title: failed == 0
          ? L10n.arb.libraryWrittenToFile
          : success == 0
          ? L10n.arb.libraryWriteFailed
          : L10n.arb.librarySomeWritesFailed,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            L10n.arb.librarySucceededFailed(success, failed),
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: LekisSpacing.md),
          for (final item in widget.items)
            _resultTile(context, item, theme, colors),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(
            _allSuccess ? L10n.arb.connectClose : L10n.arb.libraryLater,
          ),
        ),
      ],
    );
  }

  Widget _resultTile(
    BuildContext context,
    BatchTagWriteItemDto item,
    ThemeData theme,
    LekisColors colors,
  ) {
    final id = _id(item);
    final result = item.result;
    if (result != null) {
      return Padding(
        padding: const EdgeInsets.only(bottom: LekisSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _restored.contains(id)
                  ? L10n.arb.libraryTrackRestoredFromBackup(id)
                  : L10n.arb.libraryTrackWritten(id),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.accent,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (!_restored.contains(id)) ...[
              const SizedBox(height: LekisSpacing.xxs),
              SelectableText(
                L10n.arb.libraryFileBackup(result.filePath, result.backupPath),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              if (result.fields.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: LekisSpacing.xxs),
                  child: Text(
                    L10n.arb.libraryFieldsWritten(
                      result.fields
                          .map(tagFieldLabel)
                          .join(L10n.arb.libraryFieldListSeparator),
                    ),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _restoring.contains(id)
                      ? null
                      : () => _restore(id),
                  icon: _restoring.contains(id)
                      ? const SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.undo_rounded, size: 18),
                  label: Text(L10n.arb.libraryRestoreFromBackup),
                ),
              ),
            ],
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: LekisSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            L10n.arb.libraryTrack2(id, _kindLabel(item.errorKind)),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.error,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (item.error != null)
            Text(
              item.error!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _restored.contains(id) || _restoring.contains(id)
                  ? null
                  : () => _restore(id),
              icon: _restoring.contains(id)
                  ? const SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.restore_rounded, size: 18),
              label: Text(
                _restored.contains(id)
                    ? L10n.arb.libraryRestoredFromBackup
                    : L10n.arb.libraryRestoreFromBackup,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _restore(int trackId) async {
    setState(() => _restoring.add(trackId));
    try {
      final result = await core.restoreTrackTags(trackId: trackId);
      if (!mounted) return;
      setState(() => _restored.add(trackId));
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              L10n.arb.libraryRestoredFromBackup2(result.backupPath),
            ),
          ),
        );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              L10n.arb.libraryCouldntRestore(describeCoreError(error)),
            ),
          ),
        );
    } finally {
      if (mounted) setState(() => _restoring.remove(trackId));
    }
  }

  static int _id(BatchTagWriteItemDto item) => item.trackId;

  static String _kindLabel(ErrorKind? kind) => switch (kind) {
    ErrorKind.unsupported => L10n.arb.libraryFormatOrSourceNotSupported,
    ErrorKind.permissionDenied => L10n.arb.libraryNoWritePermissionOrThe,
    ErrorKind.notFound => L10n.arb.libraryFileOrTrackNotFound,
    ErrorKind.decode => L10n.arb.libraryCouldntWriteOrVerifyTags,
    ErrorKind.invalidArgument => L10n.arb.libraryInvalidInput,
    ErrorKind.io => L10n.arb.libraryCouldntReadOrWriteThe,
    ErrorKind.database => L10n.arb.libraryCouldntUpdateTheLibrary,
    _ => L10n.arb.libraryWriteFailed2,
  };
}
