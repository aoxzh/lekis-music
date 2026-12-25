import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/app_l10n.dart';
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
    final sources = (plugins.value ?? [])
        .where(
          (plugin) =>
              (pluginId == null || plugin.id == pluginId) &&
              plugin.enabled &&
              plugin.error == null &&
              plugin.kinds.contains('source'),
        )
        .toList();
    final subscriptions = (saved.value ?? <OnlineCollection>[]).where(
      (item) => pluginId == null || item.plugin == pluginId,
    );
    return Scaffold(
      appBar: AppBar(title: Text(l10n.arb.playlistOnlineCollections)),
      body: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [
          ListTile(title: Text(l10n.arb.pluginSubscriptions)),
          if (saved.isLoading) const LinearProgressIndicator(),
          if (saved.hasError) Text(describeCoreError(saved.error!)),
          if (saved.hasValue && subscriptions.isEmpty)
            ListTile(subtitle: Text(l10n.arb.pluginOpenACollectionFromA)),
          for (final item in subscriptions)
            ListTile(
              leading: const Icon(Icons.bookmark_outlined),
              title: Text(item.title),
              subtitle: Text(
                sources.where((p) => p.id == item.plugin).firstOrNull?.name ??
                    (plugins.hasValue
                        ? l10n.arb.pluginSourceDisabledOrRemoved
                        : item.plugin),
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
          const Divider(),
          ListTile(title: Text(l10n.arb.pluginBrowseSourceCatalogs)),
          if (plugins.isLoading) const LinearProgressIndicator(),
          if (plugins.hasError) Text(describeCoreError(plugins.error!)),
          if (plugins.hasValue && sources.isEmpty)
            ListTile(subtitle: Text(l10n.arb.pluginEnableAMusicSourceIn)),
          for (final plugin in sources)
            ListTile(
              leading: const Icon(Icons.library_music_outlined),
              title: Text(plugin.name),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () =>
                  Navigator.of(context)
                      .push(PluginBrowsePage.route(plugin.id, plugin.name)),
            ),
        ],
      ),
    );
  }
}
