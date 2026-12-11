// 音源插件与声明式规则实时测试台（DEV-03）。
//
// 支持两种入口：
// 1. 已安装的任意音源插件（`pluginId != null`，覆盖 rule / js / wasm / mygo）；
// 2. 编辑器中尚未保存的声明式规则草稿（`draftRuleJson != null`）。
// 所有搜索调用均在内存中只读执行，绝不污染用户的本地资料库。

import 'package:material_ui/material_ui.dart';

import '../../bridge/core_api.dart' as core;
import '../../bridge/dto.dart';
import '../../l10n/app_l10n.dart';
import '../../platform/ui_profile.dart';
import '../../theme/tokens.dart';
import '../../widgets/adaptive_panel.dart';
import '../library/widgets/page_gutter.dart';
import '../settings/widgets/settings_widgets.dart';
import '../sources/common.dart';
import 'strings.dart';

/// 打开音源实时测试台（移动端整页推入，桌面端居中 Sheet）。
Future<void> showPluginTestSheet(
  BuildContext context, {
  required String title,
  String? pluginId,
  String? draftRuleJson,
}) {
  assert(
    pluginId != null || draftRuleJson != null,
    'Either pluginId or draftRuleJson must be provided',
  );
  if (UiProfile.current.prefersSheets) {
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => SettingsScaffold(
          title: '${PluginStrings.testSource} · $title',
          body: _PluginTestBody(
            title: title,
            pluginId: pluginId,
            draftRuleJson: draftRuleJson,
            fullPage: true,
          ),
        ),
      ),
    );
  }
  return showLekisSheet<void>(
    context,
    heightFactor: 0.88,
    builder: (_) => _PluginTestBody(
      title: title,
      pluginId: pluginId,
      draftRuleJson: draftRuleJson,
    ),
  );
}

class _PluginTestBody extends StatefulWidget {
  const _PluginTestBody({
    required this.title,
    this.pluginId,
    this.draftRuleJson,
    this.fullPage = false,
  });

  final String title;
  final String? pluginId;
  final String? draftRuleJson;
  final bool fullPage;

  @override
  State<_PluginTestBody> createState() => _PluginTestBodyState();
}

class _PluginTestBodyState extends State<_PluginTestBody> {
  final _queryController = TextEditingController();
  final _trackIdController = TextEditingController();
  bool _searching = false;
  PluginSearchTestResultDto? _searchResult;
  String? _searchError;

  String? _testingTrackId;
  PluginStreamTestResultDto? _streamResult;
  String? _streamError;

  @override
  void dispose() {
    _queryController.dispose();
    _trackIdController.dispose();
    super.dispose();
  }

  Future<void> _runSearch() async {
    final query = _queryController.text.trim();
    if (query.isEmpty) return;
    setState(() {
      _searching = true;
      _searchError = null;
      _streamResult = null;
      _streamError = null;
    });
    try {
      final result = widget.draftRuleJson != null
          ? await core.testRuleDraftSearch(
              rawRuleJson: widget.draftRuleJson!,
              query: query,
              limit: 15,
            )
          : await core.testPluginSearch(
              pluginId: widget.pluginId!,
              query: query,
              limit: 15,
            );
      if (!mounted) return;
      setState(() => _searchResult = result);
    } catch (error) {
      if (!mounted) return;
      setState(() => _searchError = describeCoreErrorDetail(error));
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  Future<void> _runStream(String trackId) async {
    final id = trackId.trim();
    if (id.isEmpty) return;
    setState(() {
      _testingTrackId = id;
      _streamResult = null;
      _streamError = null;
    });
    try {
      final result = widget.draftRuleJson != null
          ? await core.testRuleDraftStream(
              rawRuleJson: widget.draftRuleJson!,
              trackId: id,
            )
          : await core.testPluginStream(
              pluginId: widget.pluginId!,
              trackId: id,
            );
      if (!mounted) return;
      setState(() => _streamResult = result);
    } catch (error) {
      if (!mounted) return;
      setState(() => _streamError = describeCoreErrorDetail(error));
    } finally {
      if (mounted) setState(() => _testingTrackId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        context.featureGutter,
        widget.fullPage ? LekisSpacing.md : 0,
        context.featureGutter,
        widget.fullPage ? scrollEndPadding(context) : LekisSpacing.xl,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!widget.fullPage)
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${PluginStrings.testSource} · ${widget.title}',
                    style: theme.textTheme.titleLarge,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                IconButton(
                  tooltip: PluginStrings.close,
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
          Text(
            L10n.tr(
              '仅在内存中测试搜索与播放地址权限校验，不会向资料库写入任何曲目。',
              'Runs read-only search and stream permission validation without writing to your library.',
            ),
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: LekisSpacing.md),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _queryController,
                  decoration: InputDecoration(
                    hintText: PluginStrings.testSearchHint,
                    prefixIcon: const Icon(Icons.search_rounded),
                  ),
                  onSubmitted: (_) => _runSearch(),
                ),
              ),
              const SizedBox(width: LekisSpacing.sm),
              FilledButton(
                onPressed: _searching ? null : _runSearch,
                child: Text(PluginStrings.runSearchTest),
              ),
            ],
          ),
          const SizedBox(height: LekisSpacing.sm),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _trackIdController,
                  decoration: InputDecoration(
                    hintText: L10n.tr(
                      '或直接输入曲目 ID 测试播放解析…',
                      'Or enter a track ID to test stream directly…',
                    ),
                    prefixIcon: const Icon(Icons.play_arrow_rounded),
                  ),
                  onSubmitted: _runStream,
                ),
              ),
              const SizedBox(width: LekisSpacing.sm),
              OutlinedButton(
                onPressed: _testingTrackId != null
                    ? null
                    : () => _runStream(_trackIdController.text),
                child: Text(PluginStrings.testStream),
              ),
            ],
          ),
          if (_searching || _testingTrackId != null) ...[
            const SizedBox(height: LekisSpacing.md),
            const LinearProgressIndicator(minHeight: LekisSpacing.xxs),
          ],
          if (_streamError != null) ...[
            const SizedBox(height: LekisSpacing.md),
            _StatusCard(
              title: L10n.tr('播放地址解析失败', 'Stream Resolution Failed'),
              message: _streamError!,
              isError: true,
            ),
          ],
          if (_streamResult != null) ...[
            const SizedBox(height: LekisSpacing.md),
            _StreamResultCard(result: _streamResult!),
          ],
          if (_searchError != null) ...[
            const SizedBox(height: LekisSpacing.md),
            _StatusCard(
              title: L10n.tr('搜索测试失败', 'Search Test Failed'),
              message: _searchError!,
              isError: true,
            ),
          ],
          if (_searchResult != null) ...[
            const SizedBox(height: LekisSpacing.lg),
            SettingsSectionHeader(
              L10n.tr(
                '搜索结果：${_searchResult!.tracks.length} 首（${_searchResult!.latencyMs} ms）',
                'Results: ${_searchResult!.tracks.length} tracks (${_searchResult!.latencyMs} ms)',
              ),
            ),
            if (_searchResult!.tracks.isEmpty)
              Text(
                L10n.tr('没有匹配到曲目。', 'No tracks matched.'),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              )
            else
              SettingsGroup(
                children: [
                  for (final track in _searchResult!.tracks)
                    ListTile(
                      title: Text(
                        track.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        [
                          if (track.artists.isNotEmpty)
                            track.artists.join(' / '),
                          if (track.album != null && track.album!.isNotEmpty)
                            track.album!,
                          if (track.durationMs > BigInt.zero)
                            _formatTrackDuration(track.durationMs.toInt()),
                          'ID: ${track.id}',
                        ].join(' · '),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: OutlinedButton(
                        onPressed: _testingTrackId != null
                            ? null
                            : () => _runStream(track.id),
                        child: Text(PluginStrings.testStream),
                      ),
                    ),
                ],
              ),
          ],
        ],
      ),
    );
  }
}

class _StreamResultCard extends StatelessWidget {
  const _StreamResultCard({required this.result});

  final PluginStreamTestResultDto result;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    return Container(
      padding: const EdgeInsets.all(LekisSpacing.md),
      decoration: BoxDecoration(
        color: colors.aurora.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(LekisRadius.md),
        border: Border.all(color: colors.aurora.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.check_circle_outline_rounded, color: colors.aurora),
              const SizedBox(width: LekisSpacing.xs),
              Text(
                '${PluginStrings.streamOk} · ${result.latencyMs} ms',
                style: theme.textTheme.labelLarge?.copyWith(
                  color: colors.aurora,
                ),
              ),
            ],
          ),
          const SizedBox(height: LekisSpacing.xs),
          SelectableText(result.url, style: theme.textTheme.bodySmall),
          const SizedBox(height: LekisSpacing.xs),
          Text(
            [
              'Host: ${result.host}',
              if (result.mimeType != null) 'MIME: ${result.mimeType}',
              if (result.headerKeys.isNotEmpty)
                'Headers: ${result.headerKeys.join(', ')}',
            ].join(' · '),
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({
    required this.title,
    required this.message,
    required this.isError,
  });

  final String title;
  final String message;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    final tint = isError ? colors.danger : colors.aurora;
    return Container(
      padding: const EdgeInsets.all(LekisSpacing.md),
      decoration: BoxDecoration(
        color: tint.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(LekisRadius.md),
        border: Border.all(color: tint.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: theme.textTheme.labelLarge?.copyWith(color: tint)),
          const SizedBox(height: LekisSpacing.xxs),
          SelectableText(
            message,
            style: theme.textTheme.bodySmall?.copyWith(color: tint),
          ),
        ],
      ),
    );
  }
}

String _formatTrackDuration(int ms) {
  final totalSeconds = (ms / 1000).round();
  final hours = totalSeconds ~/ 3600;
  final minutes = (totalSeconds % 3600) ~/ 60;
  final seconds = totalSeconds % 60;
  final mm = minutes.toString().padLeft(hours > 0 ? 2 : 1, '0');
  final ss = seconds.toString().padLeft(2, '0');
  return hours > 0 ? '$hours:$mm:$ss' : '$mm:$ss';
}
