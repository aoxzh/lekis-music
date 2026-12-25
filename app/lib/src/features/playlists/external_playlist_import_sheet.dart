// 外部歌单导入（PL-03）：iTunes / Apple Music XML、Spotify JSON 与 Exportify CSV。

import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/bridge/core_api.dart' as core;
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/library/library_actions.dart';
import 'package:lekis/src/features/library/library_providers.dart';
import 'package:lekis/src/features/playlists/playlist_detail_page.dart';
import 'package:lekis/src/features/playlists/playlist_m3u.dart';
import 'package:lekis/src/features/playlists/playlist_providers.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:lekis/src/widgets/adaptive_panel.dart';
import 'package:material_ui/material_ui.dart';

/// 弹出 iTunes XML / Spotify JSON & CSV 歌单按元数据匹配导入面板。
Future<void> showExternalPlaylistImportSheet(
  BuildContext context,
  WidgetRef ref, {
  LibraryScope? scope,
}) async {
  final openedPlaylistId = await showLekisPanel<int>(
    context,
    dismissible: false,
    builder: (_) => const _ExternalPlaylistImportPanel(),
  );
  if (openedPlaylistId == null || !context.mounted) return;
  await Navigator.of(context)
      .push(PlaylistDetailPage.route(openedPlaylistId, scope: scope));
}

class _ExternalPlaylistImportPanel extends ConsumerStatefulWidget {
  const _ExternalPlaylistImportPanel();

  @override
  ConsumerState<_ExternalPlaylistImportPanel> createState() =>
      _ExternalPlaylistImportPanelState();
}

class _ExternalPlaylistImportPanelState
    extends ConsumerState<_ExternalPlaylistImportPanel> {
  final _fallbackName = TextEditingController();
  final _content = TextEditingController();
  ExternalPlaylistFormatDto _format = ExternalPlaylistFormatDto.auto;
  bool _busy = false;
  String? _error;
  List<ExternalPlaylistImportReportDto>? _reports;

  @override
  void dispose() {
    _fallbackName.dispose();
    _content.dispose();
    super.dispose();
  }

  Future<void> _pickFile() async {
    try {
      final file = await FilePicker.pickFile(
        dialogTitle: context.l10n.arb.playlistPickItunesSpotifyExportFile,
        type: FileType.custom,
        allowedExtensions: const ['xml', 'json', 'csv'],
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      final text = utf8.decode(bytes, allowMalformed: true);
      if (!mounted) return;
      final lower = file.name.toLowerCase();
      setState(() {
        _content.text = text;
        if (_fallbackName.text.trim().isEmpty) {
          _fallbackName.text = playlistNameFromM3uFile(file.name);
        }
        if (lower.endsWith('.xml')) {
          _format = ExternalPlaylistFormatDto.itunesXml;
        } else if (lower.endsWith('.json')) {
          _format = ExternalPlaylistFormatDto.spotifyJson;
        } else if (lower.endsWith('.csv')) {
          _format = ExternalPlaylistFormatDto.spotifyCsv;
        } else {
          _format = ExternalPlaylistFormatDto.auto;
        }
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = context.l10n.arb.playlistFailedToReadFile(e));
    }
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    if (text == null || text.isEmpty || !mounted) return;
    setState(() {
      _content.text = text;
      _error = null;
    });
  }

  Future<void> _submit() async {
    final content = _content.text;
    if (content.trim().isEmpty) {
      setState(() => _error = context.l10n.arb.playlistChooseAFileOrPaste);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final fallback = _fallbackName.text.trim();
      final reports = await core.importExternalPlaylists(
        format: _format,
        content: content,
        fallbackName: fallback.isEmpty ? null : fallback,
      );
      if (!mounted) return;
      ref.invalidate(playlistsProvider);
      FocusScope.of(context).unfocus();
      setState(() {
        _busy = false;
        _reports = reports;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = describeCoreError(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final reports = _reports;
    if (reports != null) {
      return _buildReport(context, reports);
    }

    return PopScope<int>(
      canPop: !_busy,
      child: LekisPanel(
        step: 'external-import',
        title: l10n.arb.playlistImportItunesSpotifyPlaylists,
        error: _error,
        body: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.arb.playlistMatchesTracksAgainstYourLibrary,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: context.lekisColors.onSurfaceVariant),
            ),
            const SizedBox(height: LekisSpacing.md),
            DropdownButtonFormField<ExternalPlaylistFormatDto>(
              initialValue: _format,
              decoration: InputDecoration(
                labelText: l10n.arb.playlistExportFormat2,
              ),
              items: [
                DropdownMenuItem(
                  value: ExternalPlaylistFormatDto.auto,
                  child: Text(l10n.arb.playlistAutoDetect),
                ),
                const DropdownMenuItem(
                  value: ExternalPlaylistFormatDto.itunesXml,
                  child: Text('iTunes / Apple Music XML'),
                ),
                const DropdownMenuItem(
                  value: ExternalPlaylistFormatDto.spotifyJson,
                  child: Text('Spotify JSON (Playlist1.json)'),
                ),
                const DropdownMenuItem(
                  value: ExternalPlaylistFormatDto.spotifyCsv,
                  child: Text('Spotify / Exportify CSV'),
                ),
              ],
              onChanged: _busy
                  ? null
                  : (value) {
                      if (value != null) setState(() => _format = value);
                    },
            ),
            const SizedBox(height: LekisSpacing.sm),
            TextField(
              controller: _fallbackName,
              enabled: !_busy,
              decoration: InputDecoration(
                labelText: l10n.arb.playlistFallbackPlaylistNameForCsv,
              ),
            ),
            const SizedBox(height: LekisSpacing.md),
            Wrap(
              spacing: LekisSpacing.sm,
              children: [
                OutlinedButton.icon(
                  onPressed: _busy ? null : _pickFile,
                  icon: const Icon(Icons.folder_open_rounded),
                  label: Text(l10n.arb.playlistChooseFile2),
                ),
                TextButton.icon(
                  onPressed: _busy ? null : _paste,
                  icon: const Icon(Icons.content_paste_rounded),
                  label: Text(l10n.arb.playlistPasteClipboard),
                ),
              ],
            ),
            const SizedBox(height: LekisSpacing.sm),
            TextField(
              controller: _content,
              enabled: !_busy,
              minLines: 3,
              maxLines: 8,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(fontFamily: 'monospace'),
              decoration: InputDecoration(
                hintText: l10n.arb.playlistPickAXmlJsonCsv,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: _busy ? null : () => Navigator.of(context).pop(),
            child: Text(l10n.arb.actionCancel),
          ),
          FilledButton.icon(
            onPressed: _busy ? null : _submit,
            icon: _busy
                ? const SizedBox.square(
                    dimension: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.playlist_add_check_rounded),
            label: Text(
              _busy ? l10n.arb.playlistMatching : l10n.arb.playlistMatchImport,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildReport(
    BuildContext context,
    List<ExternalPlaylistImportReportDto> reports,
  ) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    final totalMatched = reports.fold<int>(0, (s, r) => s + r.matched);
    final totalTracks = reports.fold<int>(0, (s, r) => s + r.total);
    final overallRate = totalTracks == 0
        ? 0
        : ((totalMatched * 100) / totalTracks).round();

    return LekisPanel(
      step: 'external-report',
      title: l10n.arb.playlistImportComplete,
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l10n.arb.playlistImportedPlaylistSMatchedTracks(
              reports.length,
              totalMatched,
              totalTracks,
              overallRate,
            ),
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: LekisSpacing.md),
          for (final report in reports) ...[
            Container(
              margin: const EdgeInsets.only(bottom: LekisSpacing.sm),
              padding: const EdgeInsets.all(LekisSpacing.sm),
              decoration: BoxDecoration(
                color: colors.surfaceVariant.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(LekisRadius.sm),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          report.name,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      Text(
                        '${report.matched}/${report.total} (${(report.matchRate * 100).round()}%)',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: colors.accent,
                        ),
                      ),
                      const SizedBox(width: LekisSpacing.xs),
                      TextButton(
                        onPressed: () =>
                            Navigator.of(context).pop(report.playlistId),
                        child: Text(l10n.arb.playlistOpen),
                      ),
                    ],
                  ),
                  if (report.missing.isNotEmpty) ...[
                    const SizedBox(height: LekisSpacing.xs),
                    Text(
                      l10n.arb.playlistUnmatched(report.missing.length),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 4),
                    SelectableText(
                      report.missing.take(20).join('\n') +
                          (report.missing.length > 20
                              ? '\n… (+${report.missing.length - 20})'
                              : ''),
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontFamily: 'monospace',
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.arb.connectClose),
        ),
        if (reports.isNotEmpty)
          FilledButton(
            onPressed: () =>
                Navigator.of(context).pop(reports.first.playlistId),
            child: Text(l10n.arb.playlistOpenFirstPlaylist),
          ),
      ],
    );
  }
}
