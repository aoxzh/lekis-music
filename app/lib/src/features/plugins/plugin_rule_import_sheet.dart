// 类 Kazumi 风格的声明式社区音源规则导入面板。
//
// 支持：
// 1. 一键从剪贴板读取（自动识别单条 JSON、规则数组、`lekis://rule/...` 分享码或 HTTPS `.json` 链接）；
// 2. 选择本地 `.json` 规则文件；
// 3. 在写入磁盘前先展示每条规则的 ID、版本与允许访问的 HTTPS 域名白名单，确认后再原子安装。

import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../bridge/core_api.dart' as core;
import '../../bridge/dto.dart';
import '../../l10n/app_l10n.dart';
import '../../theme/tokens.dart';
import '../../widgets/adaptive_panel.dart';
import '../sources/common.dart';
import 'plugin_download.dart';
import 'plugin_format.dart';
import 'plugins_providers.dart';
import 'strings.dart';

/// 打开社区规则导入面板。成功安装后返回安装条数，取消返回 `null`。
Future<int?> showRuleImportSheet(
  BuildContext context,
  WidgetRef ref, {
  String? initialInput,
}) {
  return showLekisPanel<int>(
    context,
    builder: (dialog) => _RuleImportDialog(
      ref: ref,
      initialInput: initialInput,
      onDone: (count) => Navigator.of(dialog).pop(count),
      onCancel: () => Navigator.of(dialog).pop(),
    ),
  );
}

class _RuleImportDialog extends StatefulWidget {
  const _RuleImportDialog({
    required this.ref,
    required this.onDone,
    required this.onCancel,
    this.initialInput,
  });

  final WidgetRef ref;
  final String? initialInput;
  final ValueChanged<int> onDone;
  final VoidCallback onCancel;

  @override
  State<_RuleImportDialog> createState() => _RuleImportDialogState();
}

class _RuleImportDialogState extends State<_RuleImportDialog> {
  late final TextEditingController _input = TextEditingController(
    text: widget.initialInput ?? '',
  );
  bool _busy = false;
  String? _error;
  String? _resolvedPayload;
  List<RuleImportPreviewDto>? _previews;

  @override
  void initState() {
    super.initState();
    if (widget.initialInput != null && widget.initialInput!.trim().isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _preview());
    }
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _pasteClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (!mounted) return;
    if (text.isEmpty) {
      setState(() => _error = PluginStrings.clipboardEmpty);
      return;
    }
    setState(() {
      _input.text = text;
      _error = null;
      _previews = null;
      _resolvedPayload = null;
    });
    await _preview();
  }

  Future<void> _pickJsonFile() async {
    try {
      final files = await FilePicker.pickFiles(
        dialogTitle: PluginStrings.pickJsonFile,
        type: FileType.custom,
        allowedExtensions: const ['json'],
      );
      if (!mounted || files.isEmpty) return;
      final path = files.single.path;
      if (path == null) {
        setState(() => _error = PluginStrings.installNoPath);
        return;
      }
      final raw = await File(path).readAsString();
      if (!mounted) return;
      setState(() {
        _input.text = raw;
        _error = null;
        _previews = null;
        _resolvedPayload = null;
      });
      await _preview();
    } catch (error) {
      if (mounted) {
        setState(() => _error = describeCoreErrorDetail(error));
      }
    }
  }

  Future<void> _preview() async {
    final raw = _input.text.trim();
    if (raw.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      String payload = raw;
      final remote = pluginPackageUri(raw);
      if (remote != null) {
        payload = await readPluginResource<String>(
          remote,
          byteLimit: 2 * 1024 * 1024,
          read: (_, chunks) => utf8.decoder.bind(chunks).join(),
        );
      }
      final previews = await core.previewRuleImport(rawInput: payload);
      if (!mounted) return;
      setState(() {
        _resolvedPayload = payload;
        _previews = previews;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _previews = null;
        _resolvedPayload = null;
        _error = describeCoreErrorDetail(error);
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _install() async {
    final payload = _resolvedPayload;
    if (payload == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final installed = await widget.ref
          .read(pluginListProvider.notifier)
          .installRuleText(payload);
      if (!mounted) return;
      widget.onDone(installed.length);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = describeCoreErrorDetail(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    final previews = _previews;
    return LekisPanel(
      title: PluginStrings.importRule,
      subtitle: previews == null
          ? PluginStrings.importRuleSubtitle
          : PluginStrings.ruleZeroCodeNotice,
      body: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 420),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (previews == null) ...[
                Wrap(
                  spacing: LekisSpacing.sm,
                  runSpacing: LekisSpacing.xs,
                  children: [
                    OutlinedButton.icon(
                      key: const ValueKey('rule-import.paste'),
                      onPressed: _busy ? null : _pasteClipboard,
                      icon: const Icon(
                        Icons.content_paste_go_rounded,
                        size: 18,
                      ),
                      label: Text(PluginStrings.pasteClipboard),
                    ),
                    OutlinedButton.icon(
                      key: const ValueKey('rule-import.pick-json'),
                      onPressed: _busy ? null : _pickJsonFile,
                      icon: const Icon(Icons.data_object_rounded, size: 18),
                      label: Text(PluginStrings.pickJsonFile),
                    ),
                  ],
                ),
                const SizedBox(height: LekisSpacing.md),
                TextField(
                  key: const ValueKey('rule-import.input'),
                  controller: _input,
                  enabled: !_busy,
                  maxLines: 7,
                  minLines: 4,
                  autocorrect: false,
                  decoration: InputDecoration(
                    labelText: PluginStrings.ruleInputLabel,
                    alignLabelWithHint: true,
                  ),
                ),
              ] else ...[
                for (final item in previews)
                  Container(
                    margin: const EdgeInsets.only(bottom: LekisSpacing.sm),
                    padding: const EdgeInsets.all(LekisSpacing.md),
                    decoration: BoxDecoration(
                      color: colors.surfaceVariant,
                      borderRadius: BorderRadius.circular(LekisRadius.md),
                      border: Border.all(color: colors.outline),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${item.name} · v${item.version}',
                                style: theme.textTheme.titleSmall,
                              ),
                            ),
                            if (item.alreadyInstalled)
                              Text(
                                PluginStrings.ruleOverwriteHint,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: colors.moon,
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: LekisSpacing.xxs),
                        Text(
                          [
                            item.id,
                            pluginKindsLabel(item.kinds),
                            if (item.author != null && item.author!.isNotEmpty)
                              item.author!,
                          ].join(' · '),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: LekisSpacing.xs),
                        Text(
                          item.network.isEmpty
                              ? PluginStrings.noPermissions
                              : '${PluginStrings.network}：${item.network.join('、')}',
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
              ],
              if (_busy) ...[
                const SizedBox(height: LekisSpacing.md),
                const LinearProgressIndicator(minHeight: LekisSpacing.xxs),
              ],
              if (_error != null) ...[
                const SizedBox(height: LekisSpacing.md),
                Text(
                  _error!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.danger,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        if (previews != null)
          TextButton(
            onPressed: _busy
                ? null
                : () => setState(() {
                    _previews = null;
                    _resolvedPayload = null;
                    _error = null;
                  }),
            child: Text(L10n.tr('返回编辑', 'Back')),
          ),
        TextButton(
          onPressed: _busy ? null : widget.onCancel,
          child: Text(PluginStrings.cancel),
        ),
        if (previews == null)
          FilledButton(
            key: const ValueKey('rule-import.preview'),
            onPressed: _busy ? null : _preview,
            child: Text(PluginStrings.previewRule),
          )
        else
          FilledButton(
            key: const ValueKey('rule-import.confirm'),
            onPressed: _busy ? null : _install,
            child: Text(
              '${PluginStrings.confirmImportRules} (${previews.length})',
            ),
          ),
      ],
    );
  }
}
