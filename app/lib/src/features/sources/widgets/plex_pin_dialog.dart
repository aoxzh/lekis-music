// Plex PIN / 网页扫码授权向导（SRC-06）。
//
// 向 plex.tv 申请 4 位短码，展示授权链接与一键浏览器打开按钮，每 2.5 秒自动轮询；
// 授权成功后自动拉取用户账号下的 Plex Media Server 列表，点选一台即可回填地址与 Token。

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../bridge/core_api.dart' as core;
import '../../../bridge/dto.dart';
import '../../../l10n/app_l10n.dart';
import '../../../platform/external_url.dart';
import '../../../theme/theme.dart';
import '../../../widgets/adaptive_panel.dart';
import '../common.dart' show describeCoreError;

class PlexPinResult {
  const PlexPinResult({
    required this.url,
    required this.token,
    required this.name,
  });

  final String url;
  final String token;
  final String name;
}

Future<PlexPinResult?> showPlexPinLoginPanel(BuildContext context) {
  return showLekisPanel<PlexPinResult>(
    context,
    builder: (_) => const _PlexPinPanel(),
  );
}

class _PlexPinPanel extends StatefulWidget {
  const _PlexPinPanel();

  @override
  State<_PlexPinPanel> createState() => _PlexPinPanelState();
}

class _PlexPinPanelState extends State<_PlexPinPanel> {
  PlexPinDto? _pin;
  String? _token;
  List<PlexServerResourceDto> _servers = const [];
  String? _error;
  bool _loading = true;
  bool _polling = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    unawaited(_startPin());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _startPin() async {
    _timer?.cancel();
    setState(() {
      _loading = true;
      _error = null;
      _pin = null;
      _token = null;
      _servers = const [];
    });
    try {
      final pin = await core.plexCreatePin();
      if (!mounted) return;
      setState(() {
        _pin = pin;
        _loading = false;
      });
      _timer = Timer.periodic(
        const Duration(milliseconds: 2500),
        (_) => unawaited(_poll()),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = describeCoreError(e);
      });
    }
  }

  Future<void> _poll() async {
    final pin = _pin;
    if (pin == null || _polling || _token != null || !mounted) return;
    _polling = true;
    try {
      final status = await core.plexPollPin(
        pinId: pin.id,
        clientIdentifier: pin.clientIdentifier,
      );
      if (!mounted) return;
      if (status.authorized && status.authToken != null) {
        _timer?.cancel();
        final tok = status.authToken!;
        setState(() {
          _token = tok;
          _loading = true;
        });
        try {
          final servers = await core.plexDiscoverResources(
            authToken: tok,
            clientIdentifier: pin.clientIdentifier,
          );
          if (!mounted) return;
          if (servers.isEmpty) {
            Navigator.of(context).pop(
              PlexPinResult(url: '', token: tok, name: 'Plex'),
            );
            return;
          }
          setState(() {
            _servers = servers;
            _loading = false;
          });
        } catch (_) {
          if (!mounted) return;
          Navigator.of(context).pop(
            PlexPinResult(url: '', token: tok, name: 'Plex'),
          );
        }
      } else if (status.expiresIn <= 0) {
        _timer?.cancel();
        setState(() {
          _error = context.l10n.pick(
            '授权码已过期，请点击重新生成',
            'PIN expired. Tap refresh to generate a new one.',
          );
        });
      }
    } catch (_) {
      // 网络短暂抖动不中断轮询。
    } finally {
      _polling = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = context.lekisColors;

    return LekisPanel(
      title: l10n.pick('Plex 网页 / PIN 快捷登录', 'Sign in with Plex PIN'),
      body: _buildBody(context, l10n, theme, colors),
      actions: [
        if (_error != null)
          TextButton(
            onPressed: _startPin,
            child: Text(l10n.pick('重新生成', 'Retry')),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.pick('取消', 'Cancel')),
        ),
      ],
    );
  }

  Widget _buildBody(
    BuildContext context,
    L10n l10n,
    ThemeData theme,
    LekisColors colors,
  ) {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 28),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_error != null) {
      return Text(_error!, style: TextStyle(color: colors.danger));
    }
    if (_servers.isNotEmpty && _token != null) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l10n.pick(
              '已成功授权 Plex 账号，请选择要连接的服务器：',
              'Plex authorized. Choose a server to connect:',
            ),
          ),
          const SizedBox(height: LekisSpacing.md),
          for (final srv in _servers)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.dns_outlined),
              title: Text(srv.name),
              subtitle: Text(
                srv.connections.first,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => Navigator.of(context).pop(
                PlexPinResult(
                  url: srv.connections.first,
                  token: srv.accessToken ?? _token!,
                  name: srv.name,
                ),
              ),
            ),
        ],
      );
    }
    final pin = _pin;
    if (pin == null) return const SizedBox.shrink();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          l10n.pick(
            '在浏览器打开 plex.tv/link 输入下方 4 位授权码，或直接点击一键前往授权页：',
            'Open plex.tv/link and enter this 4-character code, or open the auth page directly:',
          ),
        ),
        const SizedBox(height: LekisSpacing.lg),
        Container(
          padding: const EdgeInsets.symmetric(vertical: 18),
          decoration: BoxDecoration(
            color: colors.surfaceVariant,
            borderRadius: BorderRadius.circular(LekisRadius.md),
          ),
          alignment: Alignment.center,
          child: SelectableText(
            pin.code.split('').join('  '),
            style: theme.textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.w800,
              letterSpacing: 4,
            ),
          ),
        ),
        const SizedBox(height: LekisSpacing.md),
        Wrap(
          spacing: LekisSpacing.sm,
          runSpacing: LekisSpacing.sm,
          alignment: WrapAlignment.center,
          children: [
            FilledButton.icon(
              onPressed: () => unawaited(openExternalUrl(pin.authUrl)),
              icon: const Icon(Icons.open_in_browser_rounded),
              label: Text(l10n.pick('打开 Plex 授权页', 'Open Plex Auth')),
            ),
            OutlinedButton.icon(
              onPressed: () {
                unawaited(Clipboard.setData(ClipboardData(text: pin.code)));
              },
              icon: const Icon(Icons.copy_rounded),
              label: Text(l10n.pick('复制短码', 'Copy code')),
            ),
          ],
        ),
        const SizedBox(height: LekisSpacing.md),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const SizedBox.square(
              dimension: 14,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 8),
            Text(
              l10n.pick('正在等待浏览器确认授权…', 'Waiting for authorization…'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ],
    );
  }
}
