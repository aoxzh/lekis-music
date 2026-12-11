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
