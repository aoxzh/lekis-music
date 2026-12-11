// 声明式社区音源规则编辑器：新建模板、查看/编辑 JSON、格式化与实时草稿测试。

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../bridge/core_api.dart' as core;
import '../../l10n/app_l10n.dart';
import '../../platform/ui_profile.dart';
import '../../theme/tokens.dart';
import '../../widgets/adaptive_panel.dart';
import '../library/widgets/page_gutter.dart';
import '../settings/widgets/settings_widgets.dart';
import '../sources/common.dart';
import 'plugin_test_sheet.dart';
import 'plugins_providers.dart';
import 'strings.dart';

const String kStarterRuleTemplate = '''{
  "schema": "lekis-rule/1",
  "id": "my-open-source",
  "name": "My Open Audio Source",
  "version": "1.0.0",
  "author": "Community",
  "baseUrl": "https://api.example.org",
  "permissions": {
    "network": ["api.example.org", "cdn.example.org"]
  },
  "search": {
    "request": {
      "method": "GET",
      "url": "{{baseUrl}}/v1/search",
      "query": {
        "q": "{{query}}",
        "limit": "{{limit}}",
        "page": "{{page}}"
      }
    },
    "list": "\$.data.tracks[*]",
    "fields": {
      "id": "\$.id",
      "title": "\$.title",
      "artists": "\$.artists[*].name || \$.artist",
      "album": "\$.album.title || \$.album",
      "durationMs": { "path": "\$.duration", "transform": ["secToMs"] },
      "artworkUrl": { "path": "\$.cover", "transform": ["absUrl"] }
    },
    "pageParam": { "start": 1, "mode": "page" }
  },
  "stream": {
    "request": {
      "url": "{{baseUrl}}/v1/tracks/{{id}}/stream?q={{quality}}"
    },
    "url": "\$.url",
    "mimeType": "\$.mimeType",
    "ttlSec": 1800
  }
}''';

/// 打开声明式规则编辑器（`pluginId == null` 时以模板新建）。保存成功返回 `true`。
Future<bool?> showRuleEditorSheet(
  BuildContext context,
  WidgetRef ref, {
  String? pluginId,
  String? pluginName,
}) {
  final title = pluginId == null
      ? PluginStrings.createRule
      : '${PluginStrings.editRule} · ${pluginName ?? pluginId}';
  if (UiProfile.current.prefersSheets) {
    return Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => SettingsScaffold(
          title: title,
          body: _RuleEditorBody(
            ref: ref,
            pluginId: pluginId,
            title: title,
            fullPage: true,
          ),
        ),
      ),
    );
  }
  return showLekisSheet<bool>(
    context,
    heightFactor: 0.92,
    builder: (_) => _RuleEditorBody(
      ref: ref,
      pluginId: pluginId,
      title: title,
    ),
  );
}

class _RuleEditorBody extends StatefulWidget {
  const _RuleEditorBody({
    required this.ref,
    required this.title,
    this.pluginId,
    this.fullPage = false,
  });

  final WidgetRef ref;
  final String? pluginId;
  final String title;
  final bool fullPage;

  @override
  State<_RuleEditorBody> createState() => _RuleEditorBodyState();
}

class _RuleEditorBodyState extends State<_RuleEditorBody> {
  final _controller = TextEditingController();
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadInitial();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _loadInitial() async {
    if (widget.pluginId == null) {
      _controller.text = kStarterRuleTemplate;
      setState(() => _loading = false);
      return;
    }
    try {
      final raw = await core.exportRuleJson(pluginId: widget.pluginId!);
      if (!mounted) return;
      _controller.text = raw;
      setState(() => _loading = false);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = describeCoreErrorDetail(error);
        _loading = false;
      });
    }
  }

  void _format() {
    try {
      final decoded = jsonDecode(_controller.text);
      _controller.text = const JsonEncoder.withIndent('  ').convert(decoded);
      setState(() => _error = null);
    } catch (error) {
      setState(() => _error = 'JSON 格式错误：$error');
    }
  }

  Future<void> _testDraft() async {
    final raw = _controller.text.trim();
    if (raw.isEmpty) return;
    try {
      await core.previewRuleImport(rawInput: raw);
      if (!mounted) return;
      setState(() => _error = null);
      await showPluginTestSheet(
        context,
        title: L10n.tr('规则草稿', 'Rule Draft'),
        draftRuleJson: raw,
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = describeCoreErrorDetail(error));
    }
  }

  Future<void> _save() async {
    final raw = _controller.text.trim();
    if (raw.isEmpty) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.ref.read(pluginListProvider.notifier).installRuleText(raw);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = describeCoreErrorDetail(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    return Padding(
      padding: EdgeInsets.fromLTRB(
        context.featureGutter,
        widget.fullPage ? LekisSpacing.md : 0,
        context.featureGutter,
        widget.fullPage ? scrollEndPadding(context) : LekisSpacing.lg,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!widget.fullPage)
            Row(
              children: [
                Expanded(
                  child: Text(
                    widget.title,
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
          Wrap(
            spacing: LekisSpacing.sm,
            runSpacing: LekisSpacing.xs,
            children: [
              OutlinedButton.icon(
                onPressed: _saving ? null : _format,
                icon: const Icon(Icons.auto_fix_high_rounded, size: 18),
                label: Text(PluginStrings.formatJson),
              ),
              OutlinedButton.icon(
                onPressed: _saving ? null : _testDraft,
                icon: const Icon(Icons.science_outlined, size: 18),
                label: Text(PluginStrings.testRuleDraft),
              ),
              FilledButton.icon(
                onPressed: _saving ? null : _save,
                icon: _saving
                    ? const SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.save_outlined, size: 18),
                label: Text(PluginStrings.saveRule),
              ),
            ],
          ),
          if (_error != null) ...[
            const SizedBox(height: LekisSpacing.sm),
            Text(
              _error!,
              style: theme.textTheme.bodySmall?.copyWith(color: colors.danger),
            ),
          ],
          const SizedBox(height: LekisSpacing.md),
          Expanded(
            child: TextField(
              controller: _controller,
              enabled: !_saving,
              expands: true,
              maxLines: null,
              minLines: null,
              autocorrect: false,
              textAlignVertical: TextAlignVertical.top,
              style: theme.textTheme.bodySmall?.copyWith(
                fontFamily: 'monospace',
                height: 1.45,
              ),
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                contentPadding: EdgeInsets.all(LekisSpacing.md),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
