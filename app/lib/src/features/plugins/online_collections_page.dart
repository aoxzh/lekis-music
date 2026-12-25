import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/app_l10n.dart';
import '../../theme/tokens.dart';
import '../settings/widgets/settings_widgets.dart';
import '../sources/common.dart';
import 'collection_subscriptions.dart';
import 'plugin_browse_page.dart';
import 'plugins_providers.dart';

class OnlineCollectionsPage extends ConsumerWidget {
  const OnlineCollectionsPage({super.key, this.pluginId});

  final String? pluginId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plugins = ref.watch(pluginListProvider);
    final saved = ref.watch(collectionSubscriptionsProvider);
    final l10n = context.l10n;
    final colors = context.lekisColors;
    final theme = Theme.of(context);
    final sources = (plugins.value ?? [])
        .where(
          (plugin) =>
              (pluginId == null || plugin.id == pluginId) &&
              plugin.enabled &&
              plugin.error == null &&
              plugin.kinds.contains('source'),
        )
        .toList();
    final subscriptions = (saved.value ?? <OnlineCollection>[])
        .where((item) => pluginId == null || item.plugin == pluginId)
        .toList();

    final subscriptionChildren = <Widget>[
      if (saved.isLoading)
        const Padding(
          padding: EdgeInsets.all(LekisSpacing.lg),
          child: LinearProgressIndicator(),
        ),
      if (saved.hasError)
        Padding(
          padding: const EdgeInsets.all(LekisSpacing.lg),
          child: Text(
            describeCoreError(saved.error!),
            style: theme.textTheme.bodyMedium?.copyWith(color: colors.danger),
          ),
        ),
      if (saved.hasValue && subscriptions.isEmpty)
        Padding(
          padding: const EdgeInsets.all(LekisSpacing.lg),
          child: Text(
            l10n.arb.pluginOpenACollectionFromA,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ),
      for (final item in subscriptions)
        ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: settingsRowInset,
          ),
          leading: const SettingsLeadingIcon(Icons.bookmark_outlined),
          title: Text(
            item.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(
            sources.where((p) => p.id == item.plugin).firstOrNull?.name ??
                (plugins.hasValue
                    ? l10n.arb.pluginSourceDisabledOrRemoved
                    : item.plugin),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          onTap: sources.any((p) => p.id == item.plugin)
              ? () => Navigator.of(context).push(
                  PluginBrowsePage.route(
                    item.plugin,
                    item.title,
                    path: item.path,
                  ),
                )
              : null,
          trailing: IconButton(
            tooltip: l10n.arb.podcastUnsubscribe,
            icon: const Icon(Icons.bookmark_remove_outlined),
            onPressed: () async {
              try {
                await ref
                    .read(collectionSubscriptionsProvider.notifier)
                    .setSubscribed(item, false);
              } catch (error) {
                if (context.mounted) {
                  showFeatureSnack(context, describeCoreError(error));
                }
              }
            },
          ),
        ),
    ];

    final catalogChildren = <Widget>[
      if (plugins.isLoading)
        const Padding(
          padding: EdgeInsets.all(LekisSpacing.lg),
          child: LinearProgressIndicator(),
        ),
      if (plugins.hasError)
        Padding(
          padding: const EdgeInsets.all(LekisSpacing.lg),
          child: Text(
            describeCoreError(plugins.error!),
            style: theme.textTheme.bodyMedium?.copyWith(color: colors.danger),
          ),
        ),
      if (plugins.hasValue && sources.isEmpty)
        Padding(
          padding: const EdgeInsets.all(LekisSpacing.lg),
          child: Text(
            l10n.arb.pluginEnableAMusicSourceIn,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ),
      for (final plugin in sources)
        ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: settingsRowInset,
          ),
          leading: const SettingsLeadingIcon(Icons.library_music_outlined),
          title: Text(
            plugin.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => Navigator.of(
            context,
          ).push(PluginBrowsePage.route(plugin.id, plugin.name)),
        ),
    ];

    return SettingsScaffold(
      title: l10n.arb.playlistOnlineCollections,
      body: SettingsListView(
        children: [
          SettingsSection(
            title: l10n.arb.pluginSubscriptions,
            children: subscriptionChildren,
          ),
          SettingsSection(
            title: l10n.arb.pluginBrowseSourceCatalogs,
            children: catalogChildren,
          ),
        ],
      ),
    );
  }
}
