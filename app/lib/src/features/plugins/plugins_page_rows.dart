part of 'plugins_page.dart';

/// 一个插件占分组里的一行：名称、版本 / 类型、ID、权限或清单错误；
/// 右侧是启用开关和移除按钮。点整行打开详情与设置。
class _PluginRow extends StatelessWidget {
  const _PluginRow({
    super.key,
    required this.plugin,
    required this.busy,
    required this.onToggle,
    required this.onRemove,
    required this.onOpen,
  });

  final PluginInfoDto plugin;
  final bool busy;
  final ValueChanged<bool> onToggle;
  final VoidCallback onRemove;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    final hasError = plugin.error != null;
    final isRule = plugin.runtime == 'rule';
    return InkWell(
      onTap: onOpen,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: LekisSpacing.lg,
          vertical: LekisSpacing.md,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SettingsLeadingIcon(
              hasError
                  ? Icons.error_outline
                  : isRule
                  ? Icons.data_object_rounded
                  : Icons.extension_outlined,
              color: hasError ? colors.danger : null,
            ),
            const SizedBox(width: LekisSpacing.lg),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          plugin.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyLarge,
                        ),
                      ),
                      if (isRule && !hasError) ...[
                        const SizedBox(width: LekisSpacing.xs),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: LekisSpacing.xs,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: colors.accent.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(
                              LekisRadius.pill,
                            ),
                          ),
                          child: Text(
                            PluginStrings.ruleBadge,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: colors.accent,
                            ),
                          ),
                        ),
                      ],
                      if (hasError) ...[
                        const SizedBox(width: LekisSpacing.xs),
                        Text(
                          PluginStrings.manifestError,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: colors.danger,
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: LekisSpacing.xxs),
                  Text(
                    pluginSummaryLine(plugin),
                    style: theme.textTheme.bodySmall,
                  ),
                  Text(
                    plugin.id,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: LekisSpacing.xs),
                  if (hasError)
                    _InlineError(message: plugin.error!)
                  else
                    Text(
                      pluginPermissionSummary(plugin.permissions),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall,
                    ),
                ],
              ),
            ),
            const SizedBox(width: LekisSpacing.sm),
            if (busy)
              const Padding(
                padding: EdgeInsets.all(LekisSpacing.md),
                child: SizedBox.square(
                  dimension: LekisSpacing.lg,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              )
            else
              LekisSwitch(
                value: plugin.enabled,
                onChanged: hasError ? null : onToggle,
              ),
            settingsAlignTrailing(
              IconButton(
                tooltip: PluginStrings.remove,
                onPressed: busy ? null : onRemove,
                color: colors.onSurfaceVariant,
                icon: const Icon(Icons.delete_outline_rounded),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InlineError extends StatelessWidget {
  const _InlineError({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(LekisSpacing.sm),
      decoration: BoxDecoration(
        color: colors.danger.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(LekisRadius.sm),
      ),
      child: Text(
        message,
        maxLines: 4,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.bodySmall?.copyWith(color: colors.danger),
      ),
    );
  }
}

class _CatalogRow extends StatelessWidget {
  const _CatalogRow({
    required this.plugin,
    required this.installed,
    required this.available,
    required this.onInstall,
  });

  final RegistryPlugin plugin;
  final bool installed;
  final bool available;
  final VoidCallback onInstall;

  @override
  Widget build(BuildContext context) {
    return SettingsTile(
      icon: plugin.isRule
          ? Icons.data_object_rounded
          : Icons.extension_outlined,
      title: plugin.name,
      annotation: installed
          ? PluginStrings.installed
          : (plugin.isRule ? PluginStrings.ruleBadge : null),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            [
              'v${plugin.version}',
              if (plugin.author != null && plugin.author!.isNotEmpty)
                plugin.author!,
            ].join(' · '),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (plugin.description.isNotEmpty) ...[
            const SizedBox(height: LekisSpacing.xs),
            Text(plugin.description),
          ],
          if (plugin.network.isNotEmpty) ...[
            const SizedBox(height: LekisSpacing.xs),
            Text(
              '${PluginStrings.network}：${plugin.network.join('、')}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
          if (!installed) ...[
            const SizedBox(height: LekisSpacing.sm),
            OutlinedButton(
              onPressed: available ? onInstall : null,
              child: Text(PluginStrings.downloadInstall),
            ),
          ],
        ],
      ),
    );
  }
}

class _PluginEmptyState extends StatelessWidget {
  const _PluginEmptyState({
    required this.installing,
    required this.onImportRule,
    required this.onInstallZip,
    required this.onInstallLink,
    required this.onInstallFolder,
  });

  final bool installing;
  final VoidCallback onImportRule;
  final VoidCallback onInstallZip;
  final VoidCallback onInstallLink;
  final VoidCallback onInstallFolder;

  @override
  Widget build(BuildContext context) {
    if (kStoreEdition) {
      return LekisEmptyState(
        title: PluginStrings.emptyTitle,
        message: context.l10n.pick(
          '商店版已隐藏第三方在线音源插件安装。',
          'Third-party online source plugin installation is disabled in Store edition.',
          zhTw: '商店版已隱藏第三方線上音源外掛安裝。',
          ja: 'ストア版ではサードパーティ製音源プラグインの導入が無効になっています。',
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsSectionHeader(PluginStrings.emptyTitle),
        SettingsGroup(
          children: [
            SettingsTile(
              icon: Icons.data_object_rounded,
              title: PluginStrings.importRule,
              subtitle: Text(PluginStrings.importRuleSubtitle),
              chevron: true,
              onTap: installing ? null : onImportRule,
            ),
            SettingsTile(
              icon: Icons.folder_zip_outlined,
              title: PluginStrings.installZip,
              chevron: true,
              onTap: installing ? null : onInstallZip,
            ),
            SettingsTile(
              icon: Icons.link_rounded,
              title: PluginStrings.installLink,
              chevron: true,
              onTap: installing ? null : onInstallLink,
            ),
            SettingsTile(
              icon: Icons.folder_open_outlined,
              title: PluginStrings.installFolder,
              chevron: true,
              onTap: installing ? null : onInstallFolder,
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: settingsRowInset,
            vertical: LekisSpacing.sm,
          ),
          child: Text(
            PluginStrings.sourceHint,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      ],
    );
  }
}
