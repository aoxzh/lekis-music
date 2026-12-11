// 用户自定义 HTTP API 专辑封面 / 歌词源编辑弹窗。
//
// 密钥仅通过加密凭据库单向保存，不在设置表留存明文也不回显。

import 'package:lekis/src/bridge/core_api.dart' as core;
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/theme/tokens.dart';
import 'package:lekis/src/widgets/adaptive_panel.dart';
import 'package:lekis/src/widgets/lekis_glass_controls.dart';
import 'package:material_ui/material_ui.dart';

/// 弹窗保存后的返回载荷（配置 + 可选待写入/清空的密钥）。
class CustomApiDraftResult {
  const CustomApiDraftResult({required this.config, this.secret});

  final core.CustomEnrichApiDto config;

  /// `null` 表示保持原密钥不变；空串表示清除密钥；非空字符串表示覆盖保存。
  final String? secret;
}

const List<String> _kPlaceholders = [
  '{title}',
  '{artist}',
  '{album}',
  '{duration_sec}',
  '{mbid_release}',
];

/// 打开新增或编辑自定义元数据 HTTP API 的弹窗。
Future<CustomApiDraftResult?> showCustomEnrichApiSheet(
  BuildContext context, {
  core.CustomEnrichApiDto? existing,
  required String defaultKind,
  bool hasExistingSecret = false,
}) {
  return showLekisPanel<CustomApiDraftResult>(
    context,
    builder: (_) => _CustomEnrichApiPanel(
      existing: existing,
      defaultKind: defaultKind,
      hasExistingSecret: hasExistingSecret,
    ),
  );
}

class _CustomEnrichApiPanel extends StatefulWidget {
  const _CustomEnrichApiPanel({
    this.existing,
    required this.defaultKind,
    required this.hasExistingSecret,
  });

  final core.CustomEnrichApiDto? existing;
  final String defaultKind;
  final bool hasExistingSecret;

  @override
  State<_CustomEnrichApiPanel> createState() => _CustomEnrichApiPanelState();
}

class _CustomEnrichApiPanelState extends State<_CustomEnrichApiPanel> {
  late final TextEditingController _name;
  late final TextEditingController _url;
  late final TextEditingController _authParam;
  late final TextEditingController _secret;
  late final TextEditingController _responsePath;
  late final TextEditingController _bodyTemplate;
  late final TextEditingController _extraHeaders;

  late String _kind;
  late String _method;
  late String _authMode;
  late String _responseMode;
  late double _confidence;
  bool _clearSecret = false;
  String? _validationError;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _kind = e?.kind ?? widget.defaultKind;
    _method = (e?.method ?? 'GET').toUpperCase();
    _authMode = e?.authMode ?? 'none';
    _responseMode = e?.responseMode ?? 'json_path';
    _confidence = (e?.confidence ?? 0.90).clamp(0.55, 0.95);

    _name = TextEditingController(text: e?.name ?? '');
    _url = TextEditingController(text: e?.urlTemplate ?? '');
    _authParam = TextEditingController(
      text:
          e?.authParamName ?? (_authMode == 'header' ? 'X-API-Key' : 'apikey'),
    );
    _secret = TextEditingController();
    _responsePath = TextEditingController(
      text:
          e?.responsePath ??
          (_kind == 'artwork'
              ? 'data.0.cover,cover'
              : 'syncedLyrics,plainLyrics'),
    );
    _bodyTemplate = TextEditingController(
      text:
          e?.bodyTemplate ??
          '{"title":"{title}","artist":"{artist}","album":"{album}"}',
    );
    _extraHeaders = TextEditingController(
      text: (e?.extraHeaders ?? const <(String, String)>[])
          .map((pair) => '${pair.$1}: ${pair.$2}')
          .join('\n'),
    );
  }

  @override
  void dispose() {
    _name.dispose();
    _url.dispose();
    _authParam.dispose();
    _secret.dispose();
    _responsePath.dispose();
    _bodyTemplate.dispose();
    _extraHeaders.dispose();
    super.dispose();
  }

  void _insertPlaceholder(String token) {
    final text = _url.text;
    final sel = _url.selection;
    final start = sel.isValid && sel.start >= 0 ? sel.start : text.length;
    final end = sel.isValid && sel.end >= 0 ? sel.end : text.length;
    final updated = text.replaceRange(start, end, token);
    _url.value = TextEditingValue(
      text: updated,
      selection: TextSelection.collapsed(offset: start + token.length),
    );
  }

  String _generateId(String name) {
    final cleaned = name
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9_-]+'), '_')
        .replaceAll(RegExp(r'_+'), '_')
        .replaceAll(RegExp(r'^_|_$'), '');
    final suffix = (DateTime.now().millisecondsSinceEpoch % 100000).toString();
    final base = cleaned.isEmpty ? 'api' : cleaned;
    final clipped = base.length > 48 ? base.substring(0, 48) : base;
    return '${clipped}_$suffix';
  }

  List<(String, String)> _parseHeaders() {
    final out = <(String, String)>[];
    for (final line in _extraHeaders.text.split('\n')) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      final idx = trimmed.indexOf(':');
      if (idx <= 0) continue;
      final k = trimmed.substring(0, idx).trim();
      final v = trimmed.substring(idx + 1).trim();
      if (k.isNotEmpty) out.add((k, v));
    }
    return out;
  }

  void _submit() {
    final l10n = context.l10n;
    final name = _name.text.trim();
    final url = _url.text.trim();
    if (name.isEmpty) {
      setState(
        () => _validationError = l10n.pick('请填写 API 名称', 'Please enter a name'),
      );
      return;
    }
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      setState(
        () => _validationError = l10n.pick(
          'URL 模板必须以 http:// 或 https:// 开头',
          'URL template must start with http:// or https://',
        ),
      );
      return;
    }
    if ((_authMode == 'header' || _authMode == 'query') &&
        _authParam.text.trim().isEmpty) {
      setState(
        () => _validationError = l10n.pick(
          '请填写鉴权头名称或 Query 参数名',
          'Please enter the auth header or query parameter name',
        ),
      );
      return;
    }
    if (_responseMode == 'json_path' && _responsePath.text.trim().isEmpty) {
      setState(
        () => _validationError = l10n.pick(
          'JSON 路径模式需要填写提取路径',
          'JSON path mode requires a field path',
        ),
      );
      return;
    }

    final id = widget.existing?.id ?? _generateId(name);
    final config = core.CustomEnrichApiDto(
      id: id,
      name: name,
      kind: _kind,
      enabled: widget.existing?.enabled ?? true,
      method: _method,
      urlTemplate: url,
      bodyTemplate: _method == 'POST' && _bodyTemplate.text.trim().isNotEmpty
          ? _bodyTemplate.text.trim()
          : null,
      authMode: _authMode,
      authParamName: (_authMode == 'header' || _authMode == 'query')
          ? _authParam.text.trim()
          : null,
      extraHeaders: _parseHeaders(),
      responseMode: _responseMode,
      responsePath: _responseMode == 'json_path'
          ? _responsePath.text.trim()
          : null,
      confidence: _confidence,
    );

    final rawSecret = _secret.text.trim();
    final String? secretArg;
    if (_clearSecret) {
      secretArg = '';
    } else if (rawSecret.isNotEmpty) {
      secretArg = rawSecret;
    } else {
      secretArg = null;
    }

    Navigator.of(context)
        .pop(CustomApiDraftResult(config: config, secret: secretArg));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.lekisColors;
    final theme = Theme.of(context);
    final isEdit = widget.existing != null;

    return LekisPanel(
      title: isEdit
          ? l10n.pick('编辑自定义 API 源', 'Edit Custom API Source')
          : l10n.pick('添加自定义 API 源', 'Add Custom API Source'),
      subtitle: l10n.pick(
        '接入你自己的专辑封面或歌词接口；API Key 仅加密保存在系统钥匙串中。',
        'Connect your own artwork or lyrics HTTP API. Secrets are stored encrypted in the OS keychain.',
      ),
      body: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!isEdit) ...[
              LekisSegmentedControl<String>(
                segments: [
                  LekisSegmentItem(
                    value: 'artwork',
                    label: l10n.pick('专辑封面源', 'Artwork API'),
                    icon: Icons.album_outlined,
                  ),
                  LekisSegmentItem(
                    value: 'lyrics',
                    label: l10n.pick('歌词源', 'Lyrics API'),
                    icon: Icons.lyrics_outlined,
                  ),
                ],
                selected: _kind,
                onSelected: (v) {
                  setState(() {
                    _kind = v;
                    if (_kind == 'artwork' && _responseMode == 'plain_text') {
                      _responseMode = 'json_path';
                    } else if (_kind == 'lyrics' &&
                        _responseMode == 'direct_image') {
                      _responseMode = 'json_path';
                    }
                    if (widget.existing == null) {
                      _responsePath.text = _kind == 'artwork'
                          ? 'data.0.cover,cover'
                          : 'syncedLyrics,plainLyrics';
                    }
                  });
                },
              ),
              const SizedBox(height: LekisSpacing.md),
            ],
            TextField(
              key: const ValueKey('custom-api.name'),
              controller: _name,
              decoration: InputDecoration(
                labelText: l10n.pick('名称', 'Name'),
                hintText: _kind == 'artwork'
                    ? l10n.pick('例如：我的封面服务', 'e.g. My Cover Service')
                    : l10n.pick('例如：我的歌词服务', 'e.g. My Lyrics Service'),
              ),
            ),
            const SizedBox(height: LekisSpacing.md),
            Row(
              children: [
                Text(
                  l10n.pick('请求方式', 'HTTP Method'),
                  style: theme.textTheme.labelLarge,
                ),
                const Spacer(),
                SizedBox(
                  width: 170,
                  child: LekisSegmentedControl<String>(
                    segments: const [
                      LekisSegmentItem(value: 'GET', label: 'GET'),
                      LekisSegmentItem(value: 'POST', label: 'POST'),
                    ],
                    selected: _method,
                    onSelected: (v) => setState(() => _method = v),
                  ),
                ),
              ],
            ),
            const SizedBox(height: LekisSpacing.sm),
            TextField(
              key: const ValueKey('custom-api.url'),
              controller: _url,
              autocorrect: false,
              decoration: InputDecoration(
                labelText: l10n.pick('URL 模板', 'URL Template'),
                hintText: _kind == 'artwork'
                    ? 'https://api.example.com/cover?album={album}&artist={artist}'
                    : 'https://api.example.com/lyrics?title={title}&artist={artist}',
              ),
            ),
            const SizedBox(height: LekisSpacing.xs),
            Wrap(
              spacing: LekisSpacing.xs,
              runSpacing: LekisSpacing.xs,
              children: [
                for (final token in _kPlaceholders)
                  ActionChip(
                    visualDensity: VisualDensity.compact,
                    label: Text(token, style: theme.textTheme.labelSmall),
                    onPressed: () => _insertPlaceholder(token),
                  ),
              ],
            ),
            if (_method == 'POST') ...[
              const SizedBox(height: LekisSpacing.md),
              TextField(
                controller: _bodyTemplate,
                autocorrect: false,
                maxLines: 3,
                decoration: InputDecoration(
                  labelText: l10n.pick('POST JSON 请求体模板', 'POST JSON Body'),
                ),
              ),
            ],
            const SizedBox(height: LekisSpacing.md),
            Text(
              l10n.pick('鉴权方式', 'Authentication'),
              style: theme.textTheme.labelLarge,
            ),
            const SizedBox(height: LekisSpacing.xs),
            LekisSegmentedControl<String>(
              segments: [
                LekisSegmentItem(value: 'none', label: l10n.pick('无', 'None')),
                const LekisSegmentItem(value: 'bearer', label: 'Bearer'),
                const LekisSegmentItem(value: 'header', label: 'Header'),
                const LekisSegmentItem(value: 'query', label: 'Query'),
              ],
              selected: _authMode,
              onSelected: (v) => setState(() {
                _authMode = v;
                if (v == 'header' && _authParam.text.trim().isEmpty) {
                  _authParam.text = 'X-API-Key';
                } else if (v == 'query' && _authParam.text.trim().isEmpty) {
                  _authParam.text = 'apikey';
                }
              }),
            ),
            if (_authMode == 'header' || _authMode == 'query') ...[
              const SizedBox(height: LekisSpacing.sm),
              TextField(
                controller: _authParam,
                autocorrect: false,
                decoration: InputDecoration(
                  labelText: _authMode == 'header'
                      ? l10n.pick('请求头名称', 'Header Name')
                      : l10n.pick('Query 参数名', 'Query Parameter Name'),
                  hintText: _authMode == 'header' ? 'X-API-Key' : 'apikey',
                ),
              ),
            ],
            if (_authMode != 'none') ...[
              const SizedBox(height: LekisSpacing.sm),
              TextField(
                key: const ValueKey('custom-api.secret'),
                controller: _secret,
                obscureText: true,
                autocorrect: false,
                enabled: !_clearSecret,
                decoration: InputDecoration(
                  labelText: l10n.pick('API Key / Token', 'API Key / Token'),
                  hintText: widget.hasExistingSecret
                      ? l10n.pick(
                          '留空保持已保存密钥，输入新值可覆盖',
                          'Leave blank to keep existing key, or enter new one',
                        )
                      : l10n.pick(
                          '加密保存至系统钥匙串',
                          'Saved encrypted in OS credential store',
                        ),
                ),
              ),
              if (widget.hasExistingSecret)
                CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  value: _clearSecret,
                  title: Text(
                    l10n.pick('清除已保存的密钥', 'Clear saved secret'),
                    style: theme.textTheme.bodySmall,
                  ),
                  onChanged: (v) => setState(() => _clearSecret = v ?? false),
                ),
            ],
            const SizedBox(height: LekisSpacing.md),
            Text(
              l10n.pick('响应解析模式', 'Response Parsing'),
              style: theme.textTheme.labelLarge,
            ),
            const SizedBox(height: LekisSpacing.xs),
            LekisSegmentedControl<String>(
              segments: [
                LekisSegmentItem(
                  value: 'json_path',
                  label: l10n.pick('JSON 字段路径', 'JSON Path'),
                ),
                if (_kind == 'artwork')
                  LekisSegmentItem(
                    value: 'direct_image',
                    label: l10n.pick('URL 直出图片', 'Direct Image'),
                  )
                else
                  LekisSegmentItem(
                    value: 'plain_text',
                    label: l10n.pick('纯文本 / LRC', 'Plain / LRC'),
                  ),
              ],
              selected: _responseMode,
              onSelected: (v) => setState(() => _responseMode = v),
            ),
            if (_responseMode == 'json_path') ...[
              const SizedBox(height: LekisSpacing.sm),
              TextField(
                key: const ValueKey('custom-api.response-path'),
                controller: _responsePath,
                autocorrect: false,
                decoration: InputDecoration(
                  labelText: l10n.pick(
                    'JSON 提取路径（逗号分隔备用路径）',
                    'JSON Path (comma-separated fallbacks)',
                  ),
                  hintText: _kind == 'artwork'
                      ? 'data.0.cover_xl,results[0].artworkUrl100'
                      : 'syncedLyrics,lrc.lyric,plainLyrics',
                ),
              ),
            ],
            const SizedBox(height: LekisSpacing.md),
            Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.pick(
                      '可信度：${(_confidence * 100).round()}%（${_confidence >= 0.85 ? '自动应用' : '进入待确认'}）',
                      'Confidence: ${(_confidence * 100).round()}% (${_confidence >= 0.85 ? 'Auto-apply' : 'Review queue'})',
                    ),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
            Slider(
              value: _confidence,
              min: 0.55,
              max: 0.95,
              divisions: 8,
              onChanged: (v) => setState(() => _confidence = v),
            ),
            const SizedBox(height: LekisSpacing.xs),
            TextField(
              controller: _extraHeaders,
              autocorrect: false,
              maxLines: 2,
              decoration: InputDecoration(
                labelText: l10n.pick(
                  '附加请求头（可选，每行 Key: Value）',
                  'Extra Headers (optional, Key: Value per line)',
                ),
                hintText: 'Referer: https://example.com/',
              ),
            ),
            if (_validationError != null) ...[
              const SizedBox(height: LekisSpacing.sm),
              Text(
                _validationError!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.danger,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.pick('取消', 'Cancel')),
        ),
        FilledButton(
          key: const ValueKey('custom-api.save'),
          onPressed: _submit,
          child: Text(l10n.pick('保存', 'Save')),
        ),
      ],
    );
  }
}
