part of 'add_source.dart';

extension _SourceFormFieldBuilders on _SourceFormState {
  /// 网络文件系统音源（WebDAV / SMB / NFS / SFTP）的扫描方式与多选内容区。
  Widget _scanScopeSection(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    final disabled = _busy || _testing;
    final hasPicked = _includeFolders.isNotEmpty || _includeFiles.isNotEmpty;
    final modeHint = switch (_scanMode) {
      SourceScanMode.all => SourcesStrings.scanModeAllHint,
      SourceScanMode.selected => SourcesStrings.scanModeSelectedHint,
      SourceScanMode.manual => SourcesStrings.scanModeManualHint,
    };

    return Material(
      key: const ValueKey('source-scan-scope-section'),
      color: colors.surfaceVariant,
      borderRadius: BorderRadius.circular(LekisRadius.sm),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(LekisSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              SourcesStrings.scanScopeTitle,
              style: theme.textTheme.titleSmall,
            ),
            const SizedBox(height: LekisSpacing.sm),
            LekisSegmentedControl<SourceScanMode>(
              key: const ValueKey('source-scan-mode'),
              segments: [
                LekisSegmentItem(
                  value: SourceScanMode.all,
                  label: SourcesStrings.scanModeAll,
                  enabled: !disabled,
                ),
                LekisSegmentItem(
                  value: SourceScanMode.selected,
                  label: SourcesStrings.scanModeSelected,
                  enabled: !disabled,
                ),
                LekisSegmentItem(
                  value: SourceScanMode.manual,
                  label: SourcesStrings.scanModeManual,
                  enabled: !disabled,
                ),
              ],
              selected: _scanMode,
              onSelected: (mode) => _updateState(() => _scanMode = mode),
            ),
            const SizedBox(height: LekisSpacing.xs),
            Text(
              modeHint,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            if (_scanMode != SourceScanMode.all) ...[
              const SizedBox(height: LekisSpacing.sm),
              Wrap(
                spacing: LekisSpacing.sm,
                runSpacing: LekisSpacing.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  OutlinedButton.icon(
                    key: const ValueKey('source-pick-content'),
                    onPressed: disabled ? null : _pickContent,
                    icon: const Icon(Icons.checklist_rounded),
                    label: Text(
                      hasPicked
                          ? SourcesStrings.changeSelection
                          : SourcesStrings.pickFoldersAndSongs,
                    ),
                  ),
                  if (hasPicked)
                    TextButton(
                      onPressed: disabled
                          ? null
                          : () => _updateState(() {
                              _includeFolders = const [];
                              _includeFiles = const [];
                            }),
                      child: Text(SourcesStrings.clearSelection),
                    ),
                ],
              ),
              if (hasPicked) ...[
                const SizedBox(height: LekisSpacing.xs),
                Text(
                  SourcesStrings.selectedSummary(
                    _includeFolders.length,
                    _includeFiles.length,
                  ),
                  key: const ValueKey('source-selected-summary'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.accent,
                  ),
                ),
              ],
            ],
            const SizedBox(height: LekisSpacing.xs),
            LekisSwitchListTile(
              key: const ValueKey('source-fast-scan'),
              contentPadding: EdgeInsets.zero,
              title: Text(SourcesStrings.fastScanTitle),
              subtitle: Text(SourcesStrings.fastScanHint),
              value: _fastScan,
              onChanged: disabled
                  ? null
                  : (v) => _updateState(() => _fastScan = v),
            ),
          ],
        ),
      ),
    );
  }

  Widget _moreOptions(BuildContext context) {
    final hostBased =
        _kind == SourceKindDto.smb ||
        _kind == SourceKindDto.nfs ||
        _kind == SourceKindDto.sftp;
    return Theme(
      // 去掉 ExpansionTile 展开时上下出现的分隔线。
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        key: const ValueKey('source-more-options'),
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.only(bottom: LekisSpacing.sm),
        initiallyExpanded: _alternates.text.trim().isNotEmpty,
        maintainState: true,
        title: Text(SourcesStrings.moreOptions),
        subtitle: Text(SourcesStrings.moreOptionsHint),
        children: [
          TextFormField(
            key: const ValueKey('source-form-alternates'),
            controller: _alternates,
            enabled: !_busy && !_testing,
            keyboardType: TextInputType.multiline,
            minLines: 2,
            maxLines: 5,
            autocorrect: false,
            enableSuggestions: false,
            validator: (v) => SourceValidators.alternateAddresses(_kind, v),
            decoration: InputDecoration(
              labelText: SourcesStrings.fieldAlternates,
              hintText: hostBased
                  ? '${SourcesStrings.fieldAlternatesHint}\n${_alternateExample()}'
                  : '${SourcesStrings.fieldAlternatesHint}\nhttps://music.example.com',
              helperText: SourcesStrings.fieldAlternatesHelper,
            ),
          ),
        ],
      ),
    );
  }

  String _alternateExample() => switch (_kind) {
    SourceKindDto.nfs => 'nfs://100.64.0.2/volume1/music',
    SourceKindDto.sftp => 'sftp://100.64.0.2:22/volume1/music',
    _ => '100.64.0.2/music',
  };

  List<Widget> _fields(BuildContext context) => switch (_kind) {
    SourceKindDto.local => _localFields(context),
    SourceKindDto.smb => _smbFields(),
    SourceKindDto.nfs => _nfsFields(context),
    SourceKindDto.sftp => _sftpFields(),
    SourceKindDto.webDav => [
      _text(
        controller: _url,
        label: SourcesStrings.fieldUrl,
        hint: SourcesStrings.fieldWebDavUrlHint,
        keyboard: TextInputType.url,
        validator: SourceValidators.httpUrl,
        autofocus: true,
        suffix: _browseButton(),
      ),
      _gap,
      // WebDAV 允许匿名访问，账号密码都是可选的。
      _text(
        controller: _username,
        label: SourcesStrings.fieldUsername,
        autofill: const [AutofillHints.username],
      ),
      ..._credentialFields(
        label: SourcesStrings.fieldPassword,
        validator: SourceValidators.password,
      ),
    ],
    SourceKindDto.openSubsonic => [
      _text(
        controller: _url,
        label: SourcesStrings.fieldUrl,
        hint: SourcesStrings.fieldServerUrlHint,
        keyboard: TextInputType.url,
        validator: SourceValidators.httpUrl,
        autofocus: true,
      ),
      _gap,
      _text(
        controller: _username,
        label: SourcesStrings.fieldUsername,
        validator: SourceValidators.username,
        autofill: const [AutofillHints.username],
      ),
      ..._credentialFields(
        label: SourcesStrings.fieldPassword,
        validator: SourceValidators.password,
      ),
    ],
    SourceKindDto.jellyfin || SourceKindDto.emby => _embyJellyfinFields(),
    SourceKindDto.plex => [
      Align(
        alignment: Alignment.centerLeft,
        child: FilledButton.tonalIcon(
          key: const ValueKey('source.plex-pin-login'),
          onPressed: _busy || _testing
              ? null
              : () async {
                  final res = await showPlexPinLoginPanel(context);
                  if (res == null || !mounted) return;
                  _updateState(() {
                    if (res.url.isNotEmpty) _url.text = res.url;
                    _secret.text = res.token;
                    _replaceSecret = true;
                    if (_name.text.trim().isEmpty && res.name.isNotEmpty) {
                      _name.text = res.name;
                    }
                  });
                },
          icon: const Icon(Icons.qr_code_2_rounded),
          label: Text(context.l10n.arb.sourcesSignInWithPlexPin),
        ),
      ),
      _gap,
      _text(
        controller: _url,
        label: SourcesStrings.fieldUrl,
        hint: SourcesStrings.fieldServerUrlHint,
        keyboard: TextInputType.url,
        validator: SourceValidators.httpUrl,
        autofocus: true,
      ),
      ..._credentialFields(
        label: SourcesStrings.fieldPlexToken,
        validator: SourceValidators.token,
        hint: SourcesStrings.fieldPlexTokenHint,
      ),
    ],
    SourceKindDto.dlna => [
      _text(
        controller: _url,
        label: context.l10n.arb.sourcesDlnaDeviceDescriptionUrl,
        hint: 'http://192.168.1.10:8200/rootDesc.xml',
        keyboard: TextInputType.url,
        validator: SourceValidators.httpUrl,
        autofocus: true,
      ),
    ],
    _ => const [],
  };

  List<Widget> _embyJellyfinFields() {
    final isEmby = _kind == SourceKindDto.emby;
    final disabled = _busy || _testing;
    final allowBlankPassword =
        _isEdit && _credentialSaved && !_needsReauth && _usePasswordAuth;
    return [
      _text(
        controller: _url,
        label: SourcesStrings.fieldUrl,
        hint: isEmby
            ? SourcesStrings.fieldEmbyUrlHint
            : SourcesStrings.fieldServerUrlHint,
        keyboard: TextInputType.url,
        validator: SourceValidators.httpUrl,
        autofocus: true,
      ),
      _gap,
      Align(
        alignment: Alignment.centerLeft,
        child: LekisSegmentedControl<bool>(
          key: const ValueKey('media-server-auth-mode'),
          segments: [
            LekisSegmentItem(
              value: false,
              icon: Icons.vpn_key_outlined,
              label: SourcesStrings.authApiKey,
              enabled: !disabled,
            ),
            LekisSegmentItem(
              value: true,
              icon: Icons.person_outline,
              label: SourcesStrings.authUsernamePassword,
              enabled: !disabled,
            ),
          ],
          selected: _usePasswordAuth,
          onSelected: (usePassword) {
            if (usePassword == _usePasswordAuth) return;
            _updateState(() {
              _usePasswordAuth = usePassword;
              _secret.clear();
              _error = null;
            });
          },
        ),
      ),
      if (_usePasswordAuth) ...[
        _gap,
        _text(
          controller: _username,
          label: SourcesStrings.fieldUsername,
          validator: SourceValidators.username,
          autofill: const [AutofillHints.username],
          onChanged: (_) {
            final differs = _usernameChanged;
            if (differs != _lastUsernameChanged) {
              _updateState(() => _lastUsernameChanged = differs);
            }
          },
        ),
        ..._credentialFields(
          label: SourcesStrings.fieldPassword,
          validator: allowBlankPassword ? null : SourceValidators.password,
        ),
      ] else
        ..._credentialFields(
          label: SourcesStrings.fieldApiKey,
          validator: SourceValidators.apiKey,
          hint: isEmby
              ? SourcesStrings.fieldEmbyApiKeyHint
              : SourcesStrings.fieldApiKeyHint,
        ),
    ];
  }

  /// 凭据字段：已保存且没点“替换密码”时只显示状态，不显示输入框，
  /// 因此编辑音源不需要重新输入密码。
  List<Widget> _credentialFields({
    required String label,
    required FormFieldValidator<String>? validator,
    String? hint,
  }) {
    if (!_usesSecret) return const [];
    if (_credentialSaved && !_replaceSecret && !_needsReauth) {
      return [_gap, _savedCredentialTile()];
    }
    return [
      _gap,
      _secretField(
        _credentialSaved && !_needsReauth ? SourcesStrings.newPassword : label,
        _secretRequired ? validator : null,
        hint: hint,
      ),
      if (_credentialSaved && !_needsReauth) ...[
        const SizedBox(height: LekisSpacing.xs),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: _busy || _testing ? null : _cancelReplaceSecret,
            child: Text(SourcesStrings.keepPassword),
          ),
        ),
      ],
    ];
  }

  Widget _savedCredentialTile({String? notice, String? replaceLabel}) {
    final resolvedNotice = notice ?? SourcesStrings.credentialSavedNotice;
    final resolvedReplace = replaceLabel ?? SourcesStrings.replacePassword;
    final colors = context.lekisColors;
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(LekisSpacing.md),
      decoration: BoxDecoration(
        color: colors.surfaceVariant,
        borderRadius: BorderRadius.circular(LekisRadius.sm),
      ),
      child: Row(
        children: [
          Icon(Icons.lock_outline, color: colors.accent),
          const SizedBox(width: LekisSpacing.md),
          Expanded(
            child: Text(
              resolvedNotice,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(width: LekisSpacing.sm),
          TextButton(
            onPressed: _busy || _testing
                ? null
                : () => _updateState(() => _replaceSecret = true),
            child: Text(resolvedReplace),
          ),
        ],
      ),
    );
  }

  void _cancelReplaceSecret() {
    _secret.clear();
    _passphrase.clear();
    _updateState(() => _replaceSecret = false);
  }

  List<Widget> _localFields(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    final path = _localPath;
    return [
      Text(
        SourcesStrings.localFormBody,
        style: theme.textTheme.bodyMedium?.copyWith(
          color: colors.onSurfaceVariant,
        ),
      ),
      _gap,
      if (path != null) ...[
        Container(
          padding: const EdgeInsets.all(LekisSpacing.md),
          decoration: BoxDecoration(
            color: colors.surfaceVariant,
            borderRadius: BorderRadius.circular(LekisRadius.sm),
          ),
          child: Row(
            children: [
              Icon(Icons.folder, color: colors.accent),
              const SizedBox(width: LekisSpacing.md),
              Expanded(
                child: SelectableText(path, style: theme.textTheme.bodyMedium),
              ),
            ],
          ),
        ),
        _gap,
      ],
      Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton.icon(
          autofocus: path == null,
          onPressed: _picking || _busy || _testing ? null : _pickFolder,
          icon: const Icon(Icons.folder_open),
          label: Text(
            _picking ? SourcesStrings.pickingFolder : SourcesStrings.pickFolder,
          ),
        ),
      ),
      if (localFolderNeedsPermissionNotice) ...[
        _gap,
        Text(
          SourcesStrings.androidPermissionBody,
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
      ],
    ];
  }

  List<Widget> _smbFields() => [
    _text(
      controller: _host,
      label: SourcesStrings.fieldHost,
      hint: SourcesStrings.fieldHostHint,
      keyboard: TextInputType.url,
      validator: SourceValidators.host,
      autofocus: _host.text.isEmpty,
    ),
    _gap,
    // 先填账号，再列共享：枚举共享本身就要登录。
    LekisSwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(SourcesStrings.guest),
      subtitle: Text(SourcesStrings.guestHint),
      value: _guest,
      onChanged: _busy || _testing
          ? null
          : (v) => _updateState(() {
              _guest = v;
              if (v) _secret.clear();
            }),
    ),
    if (!_guest) ...[
      _gap,
      _text(
        controller: _username,
        label: SourcesStrings.fieldUsername,
        validator: SourceValidators.username,
        autofill: const [AutofillHints.username],
        autofocus: _host.text.isNotEmpty,
      ),
      ..._credentialFields(
        label: SourcesStrings.fieldPassword,
        validator: SourceValidators.password,
      ),
    ],
    _gap,
    _text(
      controller: _share,
      label: SourcesStrings.fieldShare,
      hint: SourcesStrings.fieldShareHint,
      validator: SourceValidators.share,
    ),
    ..._sharePicker(
      label: SourcesStrings.listShares,
      hint: SourcesStrings.sharesHint,
    ),
    _gap,
    _text(
      controller: _path,
      label: SourcesStrings.fieldPath,
      hint: SourcesStrings.fieldPathHint,
      validator: SourceValidators.subPath,
      suffix: _browseButton(),
    ),
  ];

  List<Widget> _nfsFields(BuildContext context) => [
    _text(
      controller: _host,
      label: SourcesStrings.fieldHost,
      hint: SourcesStrings.fieldNfsHostHint,
      keyboard: TextInputType.url,
      validator: SourceValidators.host,
      autofocus: _host.text.isEmpty,
    ),
    _gap,
    _text(
      controller: _share,
      label: SourcesStrings.fieldExport,
      hint: SourcesStrings.fieldExportHint,
      validator: SourceValidators.nfsExport,
    ),
    ..._sharePicker(
      label: SourcesStrings.listExports,
      hint: SourcesStrings.exportsHint,
    ),
    _gap,
    _text(
      controller: _path,
      label: SourcesStrings.fieldPath,
      hint: SourcesStrings.fieldPathHint,
      validator: SourceValidators.subPath,
      suffix: _browseButton(),
    ),
    _gap,
    Text(
      SourcesStrings.nfsNotice,
      style: Theme.of(context).textTheme.bodySmall
          ?.copyWith(color: context.lekisColors.onSurfaceVariant),
    ),
  ];

  List<Widget> _sftpFields() => [
    _text(
      controller: _host,
      label: SourcesStrings.fieldHost,
      hint: SourcesStrings.fieldHostHint,
      keyboard: TextInputType.url,
      validator: SourceValidators.host,
      autofocus: _host.text.isEmpty,
    ),
    _gap,
    _text(
      controller: _port,
      label: SourcesStrings.fieldPort,
      hint: SourcesStrings.fieldPortHint,
      keyboard: TextInputType.number,
      validator: SourceValidators.port,
    ),
    _gap,
    _text(
      controller: _username,
      label: SourcesStrings.fieldUsername,
      validator: SourceValidators.username,
      autofill: const [AutofillHints.username],
    ),
    _gap,
    Align(
      alignment: Alignment.centerLeft,
      child: LekisSegmentedControl<bool>(
        key: const ValueKey('sftp-auth-mode'),
        segments: [
          LekisSegmentItem(
            value: false,
            icon: Icons.password,
            label: SourcesStrings.authPassword,
            enabled: !(_busy || _testing),
          ),
          LekisSegmentItem(
            value: true,
            icon: Icons.key,
            label: SourcesStrings.authKey,
            enabled: !(_busy || _testing),
          ),
        ],
        selected: _useKey,
        onSelected: (useKey) => _updateState(() {
          _useKey = useKey;
          _secret.clear();
          _passphrase.clear();
        }),
      ),
    ),
    if (_useKey)
      ..._keyFields()
    else
      ..._credentialFields(
        label: SourcesStrings.fieldPassword,
        validator: SourceValidators.password,
      ),
    _gap,
    _text(
      controller: _path,
      label: SourcesStrings.fieldSftpPath,
      hint: SourcesStrings.fieldSftpPathHint,
      validator: SourceValidators.subPath,
      suffix: _browseButton(),
    ),
  ];

  /// SFTP 私钥：多行粘贴框 + 可选 passphrase。已保存且没要求替换时只显示状态。
  List<Widget> _keyFields() {
    if (_credentialSaved && !_replaceSecret && !_authModeChanged) {
      return [
        _gap,
        _savedCredentialTile(
          notice: SourcesStrings.keySavedNotice,
          replaceLabel: SourcesStrings.replaceKey,
        ),
      ];
    }
    final enabled = !_busy && !_testing;
    return [
      _gap,
      TextFormField(
        key: const ValueKey('sftp-private-key'),
        controller: _secret,
        enabled: enabled,
        minLines: 3,
        maxLines: 6,
        autocorrect: false,
        enableSuggestions: false,
        keyboardType: TextInputType.multiline,
        validator: SourceValidators.privateKey,
        style: const TextStyle(fontFamily: 'monospace'),
        decoration: InputDecoration(
          labelText: _credentialSaved
              ? SourcesStrings.newPrivateKey
              : SourcesStrings.fieldPrivateKey,
          hintText: SourcesStrings.fieldPrivateKeyHint,
          hintMaxLines: 3,
        ),
      ),
      _gap,
      TextFormField(
        controller: _passphrase,
        enabled: enabled,
        obscureText: _obscure,
        autocorrect: false,
        enableSuggestions: false,
        keyboardType: TextInputType.visiblePassword,
        decoration: InputDecoration(
          labelText: SourcesStrings.fieldKeyPassphrase,
          suffixIcon: _obscureToggle(),
        ),
      ),
      if (_credentialSaved && !_authModeChanged) ...[
        const SizedBox(height: LekisSpacing.xs),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: _busy || _testing ? null : _cancelReplaceSecret,
            child: Text(SourcesStrings.keepKey),
          ),
        ),
      ],
    ];
  }

  /// 「列出共享 / 导出」按钮 + 结果标签。点标签就填进上面的输入框。
  List<Widget> _sharePicker({required String label, required String hint}) {
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    final shares = _shares;
    final sharesError = _sharesError;
    final current = _share.text.trim();
    return [
      const SizedBox(height: LekisSpacing.sm),
      Row(
        children: [
          OutlinedButton.icon(
            key: const ValueKey('source-list-shares'),
            onPressed: _loadingShares || _busy || _testing ? null : _listShares,
            icon: _loadingShares
                ? const SizedBox.square(
                    dimension: LekisSpacing.lg,
                    child: CircularProgressIndicator(
                      strokeWidth: LekisSpacing.xxs,
                    ),
                  )
                : const Icon(Icons.list_alt),
            label: Text(_loadingShares ? SourcesStrings.listingShares : label),
          ),
        ],
      ),
      const SizedBox(height: LekisSpacing.xs),
      if (sharesError != null)
        Text(
          sharesError,
          style: theme.textTheme.bodySmall?.copyWith(color: colors.danger),
        )
      else if (shares == null)
        Text(
          hint,
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        )
      else if (shares.isEmpty)
        Text(
          SourcesStrings.noShares,
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        )
      else
        Wrap(
          spacing: LekisSpacing.sm,
          runSpacing: LekisSpacing.xs,
          children: [
            for (final share in shares)
              Tooltip(
                message: share.comment,
                child: LekisChoiceChip(
                  key: ValueKey('share:${share.name}'),
                  icon: Icons.folder_shared_outlined,
                  label: share.name,
                  selected: current == share.name,
                  onSelected: _busy || _testing
                      ? null
                      : (_) => _pickShare(share.name),
                ),
              ),
          ],
        ),
    ];
  }

  Widget _browseButton() => IconButton(
    key: const ValueKey('source-browse-folders'),
    tooltip: SourcesStrings.browseFolders,
    onPressed: _busy || _testing ? null : _browse,
    icon: const Icon(Icons.folder_open),
  );

  Widget _obscureToggle() => IconButton(
    tooltip: _obscure
        ? SourcesStrings.showPassword
        : SourcesStrings.hidePassword,
    onPressed: () => _updateState(() => _obscure = !_obscure),
    icon: Icon(
      _obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined,
    ),
  );

  Widget _text({
    required TextEditingController controller,
    required String label,
    String? hint,
    TextInputType? keyboard,
    FormFieldValidator<String>? validator,
    List<String>? autofill,
    TextInputAction action = TextInputAction.next,
    bool autofocus = false,
    Widget? suffix,
    ValueChanged<String>? onChanged,
  }) => TextFormField(
    controller: controller,
    enabled: !_busy && !_testing,
    autofocus: autofocus,
    keyboardType: keyboard,
    autocorrect: false,
    enableSuggestions: false,
    autofillHints: _useAutofill ? autofill : null,
    textInputAction: action,
    validator: validator,
    onChanged: onChanged,
    onFieldSubmitted: action == TextInputAction.done ? (_) => _submit() : null,
    decoration: InputDecoration(
      labelText: label,
      hintText: hint,
      suffixIcon: suffix,
    ),
  );

  Widget _secretField(
    String label,
    FormFieldValidator<String>? validator, {
    String? hint,
  }) => TextFormField(
    controller: _secret,
    enabled: !_busy && !_testing,
    obscureText: _obscure,
    autocorrect: false,
    enableSuggestions: false,
    autofillHints: _useAutofill ? const [AutofillHints.password] : null,
    keyboardType: TextInputType.visiblePassword,
    textInputAction: TextInputAction.next,
    validator: validator,
    decoration: InputDecoration(
      labelText: label,
      hintText: hint,
      suffixIcon: _obscureToggle(),
    ),
  );
}
