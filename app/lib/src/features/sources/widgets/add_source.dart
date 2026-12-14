// “添加音源”流程：先选类型，再填一个尽量短的表单，连接并保存后立即开始扫描。

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../bridge/dto.dart';
import '../../../l10n/app_l10n.dart';
import '../../../theme/tokens.dart';
import '../../../widgets/adaptive_panel.dart';
import '../../../widgets/lekis_glass_controls.dart';
import '../../plugins/plugins_page.dart';
import '../../plugins/strings.dart';
import '../../settings/widgets/settings_widgets.dart';
import '../common.dart';
import '../discovery_providers.dart';
import '../local_folder_access.dart';
import '../source_draft.dart';
import '../source_kind_info.dart';
import '../sources_providers.dart';
import '../strings.dart';
import 'lan_discovery.dart';
import 'plex_pin_dialog.dart';
import 'remote_folder_picker.dart';
import 'source_status.dart';

part 'add_source_fields.dart';

const _gap = SizedBox(height: LekisSpacing.md);

/// 添加音源的整个流程（可以嵌进双栏右侧，也可以包成独立页面）。
class AddSourcePane extends ConsumerStatefulWidget {
  const AddSourcePane({super.key, required this.onDone, this.onCancel});

  /// 保存成功后回调新音源的 ID。
  final ValueChanged<int> onDone;
  final VoidCallback? onCancel;

  @override
  ConsumerState<AddSourcePane> createState() => _AddSourcePaneState();
}

class _AddSourcePaneState extends ConsumerState<AddSourcePane> {
  SourceKindDto? _kind;
  SourceDraft? _prefill;

  void _chooseKind(SourceKindDto kind) {
    setState(() {
      _kind = kind;
      _prefill = null;
    });
  }

  void _chooseDiscovered(DiscoveredServiceDto service) {
    final draft = SourceDraft.fromDiscovered(service);
    setState(() {
      _kind = draft.kind;
      _prefill = draft;
    });
  }

  void _backToChooser() {
    setState(() {
      _kind = null;
      _prefill = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    // 进表单再返回时保留发现结果，不用每次重扫一遍。
    ref.watch(lanDiscoveryProvider.select((s) => s.hasScanned));
    final kind = _kind;
    return AnimatedSwitcher(
      duration: lekisPanelMotion(context).duration ?? Duration.zero,
      child: kind == null
          ? SourceKindChooser(
              key: const ValueKey('chooser'),
              onChoose: _chooseKind,
              onDiscovered: _chooseDiscovered,
              onCancel: widget.onCancel,
            )
          : SourceForm(
              key: ValueKey(kind),
              kind: kind,
              initial: _prefill,
              onBack: _backToChooser,
              onDone: widget.onDone,
            ),
    );
  }
}

/// 窄窗口里用的独立页面。
class AddSourcePage extends StatelessWidget {
  const AddSourcePage({super.key});

  Future<void> _openForm(
    BuildContext context,
    SourceKindDto kind, [
    SourceDraft? draft,
  ]) async {
    final id = await Navigator.of(context).push<int>(
      MaterialPageRoute(
        builder: (_) => SourceFormPage(kind: kind, initial: draft),
      ),
    );
    if (id != null && context.mounted) Navigator.of(context).pop(id);
  }

  @override
  Widget build(BuildContext context) => SettingsScaffold(
    title: SourcesStrings.addSource,
    body: SourceKindChooser(
      onChoose: (kind) => _openForm(context, kind),
      onDiscovered: (service) {
        final draft = SourceDraft.fromDiscovered(service);
        _openForm(context, draft.kind, draft);
      },
    ),
  );
}

/// A pushed form has a single page header. Embedded forms provide their own.
class SourceFormPage extends StatelessWidget {
  const SourceFormPage({super.key, required this.kind, this.initial});

  final SourceKindDto kind;
  final SourceDraft? initial;

  @override
  Widget build(BuildContext context) => SettingsScaffold(
    title: kind.label,
    body: SourceForm(
      kind: kind,
      initial: initial,
      showHeader: false,
      onBack: () => Navigator.of(context).pop(),
      onDone: (id) => Navigator.of(context).pop(id),
    ),
  );
}

/// 编辑已保存音源的独立页面。保存成功时返回 `true`。
class EditSourcePage extends StatelessWidget {
  const EditSourcePage({super.key, required this.source});

  final SourceConfigDto source;

  @override
  Widget build(BuildContext context) => SettingsScaffold(
    title: '${SourcesStrings.editSource} · ${source.kind.label}',
    body: SourceForm(
      kind: source.kind,
      existing: source,
      showHeader: false,
      onBack: () => Navigator.of(context).pop(false),
      onDone: (_) => Navigator.of(context).pop(true),
    ),
  );
}

class SourceKindChooser extends StatelessWidget {
  const SourceKindChooser({
    super.key,
    required this.onChoose,
    required this.onDiscovered,
    this.onCancel,
  });

  final ValueChanged<SourceKindDto> onChoose;

  /// 点了一条局域网发现结果：直接带着地址进入对应表单。
  final ValueChanged<DiscoveredServiceDto> onDiscovered;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    Widget group(String title, List<SourceKindDto> kinds) => SettingsSection(
      title: title,
      children: [
        for (final kind in kinds)
          SettingsTile(
            icon: kind.icon,
            title: kind.label,
            subtitle: kind.hint == null ? null : Text(kind.hint!),
            onTap: () => onChoose(kind),
            chevron: true,
          ),
      ],
    );

    return SettingsListView(
      children: [
        SettingsSection(
          title: SourcesStrings.chooseKind,
          trailing: onCancel == null
              ? null
              : IconButton(
                  tooltip: SourcesStrings.cancel,
                  onPressed: onCancel,
                  icon: const Icon(Icons.close_rounded),
                ),
          children: [
            SettingsTile(
              key: const ValueKey('add-source-local'),
              icon: SourceKindDto.local.icon,
              title: SourcesStrings.kindLocal,
              subtitle: Text(SourcesStrings.kindLocalFeaturedHint),
              annotation: SourcesStrings.recommended,
              chevron: true,
              onTap: () => onChoose(SourceKindDto.local),
            ),
            SettingsTile(
              icon: Icons.extension_outlined,
              title: PluginStrings.importSource,
              chevron: true,
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const PluginsPage()),
              ),
            ),
          ],
        ),
        LanDiscoverySection(onPick: onDiscovered),
        group(SourcesStrings.groupNetworkShare, const [
          SourceKindDto.smb,
          SourceKindDto.webDav,
          SourceKindDto.nfs,
          SourceKindDto.sftp,
        ]),
        group(SourcesStrings.groupMediaServer, const [
          SourceKindDto.openSubsonic,
          SourceKindDto.jellyfin,
          SourceKindDto.plex,
          SourceKindDto.dlna,
        ]),
      ],
    );
  }
}

/// 某一种音源的表单。
class SourceForm extends ConsumerStatefulWidget {
  const SourceForm({
    super.key,
    required this.kind,
    required this.onBack,
    required this.onDone,
    this.initial,
    this.existing,
    this.showHeader = true,
  });

  final SourceKindDto kind;
  final VoidCallback onBack;
  final ValueChanged<int> onDone;

  /// 从局域网发现结果带进来的预填值。
  final SourceDraft? initial;

  /// 编辑时传入已保存的配置；`null` 表示新建。
  final SourceConfigDto? existing;
  final bool showHeader;

  @override
  ConsumerState<SourceForm> createState() => _SourceFormState();
}

class _SourceFormState extends ConsumerState<SourceForm> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _host = TextEditingController();
  final _share = TextEditingController();
  final _path = TextEditingController();
  final _url = TextEditingController();
  final _username = TextEditingController();
  final _secret = TextEditingController();
  final _alternates = TextEditingController();
  final _port = TextEditingController();
  final _passphrase = TextEditingController();

  bool _guest = false;

  /// SFTP 用私钥登录。
  bool _useKey = false;

  /// 编辑时已保存的 SFTP 认证方式；切换方式后必须重新输入凭据。
  bool _savedUseKey = false;

  /// 「列出共享 / 导出」的结果；`null` 表示还没列过。
  List<ShareDto>? _shares;
  bool _loadingShares = false;
  String? _sharesError;
  bool _obscure = true;
  bool _busy = false;
  bool _testing = false;
  bool _picking = false;
  bool _credentialSaved = false;
  bool _replaceSecret = true;
  String? _localPath;
  String? _error;
  SourceScanMode _scanMode = SourceScanMode.all;
  List<String> _includeFolders = const [];
  List<String> _includeFiles = const [];
  bool _fastScan = false;

  SourceKindDto get _kind => widget.kind;
  SourceConfigDto? get _existing => widget.existing;
  bool get _isEdit => _existing != null;
  bool get _isRemoteFilesystem => _kind.isNetwork && _kind.isFilesystem;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    final initial = existing == null
        ? widget.initial
        : SourceDraft.fromConfig(existing);
    final credentialRef = existing?.credentialRef?.trim() ?? '';
    _credentialSaved =
        credentialRef.isNotEmpty &&
        ref.read(sourceActionsProvider).hasCredential(credentialRef);
    _replaceSecret = !_credentialSaved;
    if (initial == null) return;
    _name.text = initial.name;
    _host.text = initial.host;
    _share.text = initial.share;
    _path.text = initial.path;
    _url.text = initial.url;
    _username.text = initial.username;
    _guest = initial.guest;
    _port.text = initial.port;
    _useKey = initial.useKey;
    _savedUseKey = initial.useKey;
    _alternates.text = initial.alternateAddresses.join('\n');
    _localPath = initial.kind == SourceKindDto.local && initial.path.isNotEmpty
        ? initial.path
        : null;
    _scanMode = initial.scanMode;
    _includeFolders = List<String>.from(initial.includeFolders);
    _includeFiles = List<String>.from(initial.includeFiles);
    _fastScan = initial.fastScan;
  }

  @override
  void dispose() {
    _secret.clear();
    _passphrase.clear();
    for (final c in [
      _port,
      _passphrase,
      _name,
      _host,
      _share,
      _path,
      _url,
      _username,
      _secret,
      _alternates,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickFolder() async {
    setState(() {
      _picking = true;
      _error = null;
    });
    final result = await pickMusicFolder();
    if (!mounted) return;
    setState(() {
      _picking = false;
      switch (result) {
        case FolderPicked(:final path):
          _localPath = path;
        case FolderPickFailed(:final message):
          _error = message;
        case FolderPickCancelled():
          break;
      }
    });
  }

  bool get _canSubmit =>
      !_busy &&
      !_testing &&
      (_kind != SourceKindDto.local || _localPath != null);

  /// 编辑时密码已经保存在核心：没点“替换密码”就不带任何 secret。
  /// SFTP 换了认证方式（密码 ↔ 私钥）时旧凭据没法用，必须重新输入。
  bool get _useTypedSecret =>
      !_guest && (!_credentialSaved || _replaceSecret || _authModeChanged);

  bool get _authModeChanged =>
      _isEdit && _kind == SourceKindDto.sftp && _useKey != _savedUseKey;

  bool get _usesSecret => switch (_kind) {
    SourceKindDto.local || SourceKindDto.nfs => false,
    SourceKindDto.smb => !_guest,
    _ => true,
  };

  bool get _secretRequired => switch (_kind) {
    SourceKindDto.smb => !_guest,
    SourceKindDto.sftp ||
    SourceKindDto.openSubsonic ||
    SourceKindDto.jellyfin ||
    SourceKindDto.emby ||
    SourceKindDto.plex => true,
    _ => false,
  };

  SourceDraft _draft() => SourceDraft(
    kind: _kind,
    name: _name.text,
    host: _host.text,
    share: _share.text,
    path: _kind == SourceKindDto.local ? (_localPath ?? '') : _path.text,
    url: _url.text,
    username: _guest ? '' : _username.text,
    secret: _useTypedSecret ? _secret.text : '',
    guest: _guest,
    port: _port.text,
    useKey: _kind == SourceKindDto.sftp && _useKey,
    keyPassphrase: _useTypedSecret && _useKey ? _passphrase.text : '',
    // 备用地址只对网络音源有意义；本地文件夹永远只有一个路径。
    alternateAddresses: _isNetwork
        ? _alternates.text
              .split('\n')
              .map((s) => s.trim())
              .where((s) => s.isNotEmpty)
              .toList(growable: false)
        : const [],
    scanMode: _isRemoteFilesystem ? _scanMode : SourceScanMode.all,
    includeFolders: _isRemoteFilesystem ? _includeFolders : const [],
    includeFiles: _isRemoteFilesystem ? _includeFiles : const [],
    fastScan: _isRemoteFilesystem && _fastScan,
  );

  /// 只有网络音源才有“测试连接”、凭据和备用地址。
  bool get _isNetwork => _kind.isNetwork;

  Future<void> _submit() async {
    if (!_canSubmit) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final draft = _draft();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_isEdit) {
        final existing = _existing!;
        await ref.read(sourceActionsProvider).update(existing, draft);
        _secret.clear();
        _passphrase.clear();
        if (!mounted) return;
        showFeatureSnack(context, SourcesStrings.savedChanges);
        widget.onDone(existing.id?.toInt() ?? 0);
        return;
      }
      final result = await ref.read(sourceActionsProvider).add(draft);
      _secret.clear();
      _passphrase.clear();
      if (!mounted) return;
      final scanError = result.scanError;
      showFeatureSnack(
        context,
        scanError != null
            ? '${SourcesStrings.savedButScanFailed}：${describeCoreError(scanError)}'
            : result.scanStarted
            ? SourcesStrings.saved
            : SourcesStrings.savedNoScan,
      );
      widget.onDone(result.sourceId);
    } catch (e) {
      if (mounted) setState(() => _error = describeCoreError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _test() async {
    if (!_isNetwork || !_canSubmit) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final draft = _draft();
    setState(() {
      _testing = true;
      _error = null;
    });
    try {
      await ref
          .read(sourceActionsProvider)
          .testDraft(draft, existing: _existing);
      if (mounted) showFeatureSnack(context, SourcesStrings.testSuccess);
    } catch (e) {
      if (mounted) setState(() => _error = describeCoreError(e));
    } finally {
      draft.forgetSecret();
      if (mounted) setState(() => _testing = false);
    }
  }

  /// 列出主机上的 SMB 共享 / NFS 导出，结果显示成可点的标签。
  Future<void> _listShares() async {
    final hostError = SourceValidators.host(_host.text);
    final userError = _kind == SourceKindDto.smb && !_guest
        ? SourceValidators.username(_username.text)
        : null;
    if (hostError != null || userError != null) {
      setState(() => _sharesError = hostError ?? userError);
      return;
    }
    final draft = _draft()
      ..share = ''
      ..path = '';
    setState(() {
      _loadingShares = true;
      _sharesError = null;
    });
    try {
      final shares = await ref
          .read(sourceActionsProvider)
          .listShares(draft, existing: _existing);
      if (!mounted) return;
      setState(() {
        _shares = shares;
        // 只有一个共享时直接选上，少点一下。
        if (shares.length == 1 && _share.text.trim().isEmpty) {
          _share.text = shares.single.name;
        }
      });
    } catch (e) {
      if (mounted) {
        setState(
          () => _sharesError =
              '${SourcesStrings.sharesFailed}：${describeCoreError(e)}',
        );
      }
    } finally {
      draft.forgetSecret();
      if (mounted) setState(() => _loadingShares = false);
    }
  }

  void _pickShare(String name) {
    setState(() {
      if (_share.text.trim() != name) _path.clear();
      _share.text = name;
    });
  }

  /// 浏览前要先有的字段；缺了就返回提示。
  String? _browsePrerequisite() {
    switch (_kind) {
      case SourceKindDto.webDav:
        return SourceValidators.httpUrl(_url.text) == null
            ? null
            : SourcesStrings.browseNeedsUrl;
      case SourceKindDto.smb:
        if (SourceValidators.host(_host.text) != null) {
          return SourcesStrings.browseNeedsHost;
        }
        return _share.text.trim().isEmpty
            ? SourcesStrings.browseNeedsShare
            : null;
      case SourceKindDto.nfs:
        if (SourceValidators.host(_host.text) != null) {
          return SourcesStrings.browseNeedsHost;
        }
        return SourceValidators.nfsExport(_share.text) == null
            ? null
            : SourcesStrings.browseNeedsExport;
      default:
        return SourceValidators.host(_host.text) == null
            ? null
            : SourcesStrings.browseNeedsHost;
    }
  }

  /// 弹出远端文件夹浏览器。SMB / NFS / SFTP 选的是子目录；WebDAV 直接拼进地址。
  Future<void> _browse() async {
    final missing = _browsePrerequisite();
    if (missing != null) {
      setState(() => _error = missing);
      return;
    }
    FocusScope.of(context).unfocus();
    final webDav = _kind == SourceKindDto.webDav;
    final base = _draft();
    if (!webDav) base.path = '';
    setState(() => _error = null);
    final actions = ref.read(sourceActionsProvider);
    final existing = _existing;
    try {
      // 一次准备好配置，浏览器里点多少层都只用这一份临时凭据。
      final picked = await actions.withPreparedConfig(
        base,
        existing: existing,
        (config) => !mounted
            ? Future<String?>.value()
            : showRemoteFolderPicker(
                context,
                initialPath: webDav ? '' : _path.text,
                load: (path) => actions.browseConfig(config, path),
              ),
      );
      if (picked == null || !mounted) return;
      setState(() {
        if (webDav) {
          if (picked.isNotEmpty) {
            final encoded = picked
                .split('/')
                .map(Uri.encodeComponent)
                .join('/');
            _url.text = '${normalizeHttpUrl(_url.text)}/$encoded';
          }
        } else {
          _path.text = picked;
        }
      });
    } finally {
      base.forgetSecret();
    }
  }

  /// 多选远端文件夹与单首音乐文件（用于自选扫描范围，避免全盘扫描大曲库）。
  Future<void> _pickContent() async {
    final missing = _browsePrerequisite();
    if (missing != null) {
      setState(() => _error = missing);
      return;
    }
    FocusScope.of(context).unfocus();
    final base = _draft();
    setState(() => _error = null);
    final actions = ref.read(sourceActionsProvider);
    final existing = _existing;
    try {
      final picked = await actions.withPreparedConfig(
        base,
        existing: existing,
        (config) => !mounted
            ? Future<RemoteSelectionResult?>.value()
            : showRemoteContentPicker(
                context,
                initialFolders: _includeFolders,
                initialFiles: _includeFiles,
                load: (path) => actions.browseConfig(config, path),
              ),
      );
      if (picked == null || !mounted) return;
      setState(() {
        _includeFolders = picked.folders;
        _includeFiles = picked.files;
        _scanMode = SourceScanMode.selected;
      });
    } finally {
      base.forgetSecret();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    final error = _error;

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: featureMaxContentWidth),
        child: Form(
          key: _formKey,
          autovalidateMode: AutovalidateMode.onUserInteraction,
          child: AutofillGroup(
            child: ListView(
              padding: featureScrollPadding(context),
              children: [
                if (widget.showHeader) ...[
                  Row(
                    children: [
                      IconButton(
                        tooltip: SourcesStrings.back,
                        onPressed: _busy || _testing ? null : widget.onBack,
                        icon: const Icon(Icons.arrow_back),
                      ),
                      const SizedBox(width: LekisSpacing.sm),
                      SourceKindBadge(icon: _kind.icon),
                      const SizedBox(width: LekisSpacing.md),
                      Expanded(
                        child: Text(
                          _kind.label,
                          style: theme.textTheme.headlineSmall,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: LekisSpacing.xl),
                ],
                ..._fields(context),
                _gap,
                _text(
                  controller: _name,
                  label: SourcesStrings.fieldName,
                  hint: SourcesStrings.fieldNameHint,
                  action: TextInputAction.done,
                ),
                if (_isRemoteFilesystem) ...[
                  _gap,
                  _scanScopeSection(context),
                ],
                if (_isNetwork) ...[_gap, _moreOptions(context)],
                if (_usesSecret && _useTypedSecret) ...[
                  const SizedBox(height: LekisSpacing.md),
                  Row(
                    children: [
                      Icon(
                        Icons.lock_outline,
                        size: LekisSpacing.lg,
                        color: colors.onSurfaceVariant,
                      ),
                      const SizedBox(width: LekisSpacing.sm),
                      Expanded(
                        child: Text(
                          SourcesStrings.credentialNotice,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                if (error != null) ...[
                  const SizedBox(height: LekisSpacing.lg),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      error,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.danger,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: LekisSpacing.xl),
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: LekisSpacing.sm,
                  runSpacing: LekisSpacing.sm,
                  children: [
                    TextButton(
                      style: TextButton.styleFrom(
                        minimumSize: const Size(0, LekisSizes.touchTargetMin),
                      ),
                      onPressed: _busy || _testing ? null : widget.onBack,
                      child: Text(SourcesStrings.cancel),
                    ),
                    // 本地文件夹没有“连接”可测，选好文件夹直接添加即可。
                    if (_isNetwork)
                      OutlinedButton.icon(
                        key: const ValueKey('source-form-test'),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, LekisSizes.touchTargetMin),
                        ),
                        onPressed: _canSubmit ? _test : null,
                        icon: _testing
                            ? const SizedBox.square(
                                dimension: LekisSpacing.lg,
                                child: CircularProgressIndicator(
                                  strokeWidth: LekisSpacing.xxs,
                                ),
                              )
                            : const Icon(Icons.wifi_tethering),
                        label: Text(
                          _testing
                              ? SourcesStrings.testing
                              : SourcesStrings.testConnection,
                        ),
                      ),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, LekisSizes.touchTargetMin),
                      ),
                      onPressed: _canSubmit ? _submit : null,
                      icon: _busy
                          ? const SizedBox.square(
                              dimension: LekisSpacing.lg,
                              child: CircularProgressIndicator(
                                strokeWidth: LekisSpacing.xxs,
                              ),
                            )
                          : const Icon(Icons.check),
                      label: Text(_submitLabel),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String get _submitLabel {
    if (_isEdit) {
      return _busy ? SourcesStrings.savingChanges : SourcesStrings.saveChanges;
    }
    if (!_isNetwork) {
      return _busy ? SourcesStrings.adding : SourcesStrings.addAndScan;
    }
    if (_busy) return SourcesStrings.saving;
    if (_isRemoteFilesystem) {
      if (_scanMode == SourceScanMode.manual) {
        return SourcesStrings.saveOnly;
      }
      if (_scanMode == SourceScanMode.selected &&
          (_includeFolders.isNotEmpty || _includeFiles.isNotEmpty)) {
        return SourcesStrings.saveAndScanSelected;
      }
    }
    return SourcesStrings.testAndSave;
  }

  /// 网络音源的进阶字段（备用地址）。默认收起，已有备用地址时展开。

  void _updateState(VoidCallback fn) => setState(fn);
}
