part of 'add_source.dart';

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
          SourceKindDto.emby,
          SourceKindDto.plex,
          SourceKindDto.dlna,
        ]),
      ],
    );
  }
}
