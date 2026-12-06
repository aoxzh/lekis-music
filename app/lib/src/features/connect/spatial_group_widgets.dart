part of 'spatial_group_sheet.dart';

class _BetaBadge extends StatelessWidget {
  const _BetaBadge();

  @override
  Widget build(BuildContext context) {
    final colors = context.lekisColors;
    final theme = Theme.of(context);
    return Container(
      key: const ValueKey('spatial.beta-badge'),
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: colors.accent.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(LekisRadius.pill),
        border: Border.all(color: colors.accent.withValues(alpha: 0.45)),
      ),
      child: Text(
        ConnectStrings.spatialBetaBadge,
        style: theme.textTheme.labelSmall?.copyWith(
          color: colors.accent,
          fontWeight: FontWeight.w600,
          height: 1.2,
        ),
      ),
    );
  }
}

class _DeviceTuningCard extends StatelessWidget {
  const _DeviceTuningCard({
    required this.deviceId,
    required this.title,
    required this.isLocal,
    required this.paired,
    required this.member,
    required this.status,
    required this.expanded,
    required this.onToggleInclude,
    required this.onSelectExpand,
    required this.onLocate,
    required this.onRoleChanged,
    required this.onGainChanged,
    required this.onDelayChanged,
    required this.onToggleMute,
  });

  final String deviceId;
  final String title;
  final bool isLocal;
  final bool paired;
  final _DraftMember? member;
  final dynamic status;
  final bool expanded;
  final VoidCallback onToggleInclude;
  final VoidCallback onSelectExpand;
  final VoidCallback onLocate;
  final ValueChanged<SpatialRoleDto> onRoleChanged;
  final ValueChanged<double> onGainChanged;
  final ValueChanged<int> onDelayChanged;
  final VoidCallback onToggleMute;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    final included = member != null;

    String subtitle() {
      if (!included) {
        return paired ? ConnectStrings.paired : ConnectStrings.notPaired;
      }
      final roleStr = ConnectStrings.spatialRoleLabel(member!.role);
      if (isLocal) return roleStr;
      final rtt = status?.rttMs as int?;
      final conn = (status?.connected as bool?) ?? false;
      if (conn && rtt != null) return '$roleStr · ${rtt}ms';
      if (conn) return '$roleStr · ${ConnectStrings.spatialSynced}';
      return roleStr;
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: LekisSpacing.xs),
      child: Material(
        color: included
            ? colors.accent.withValues(alpha: 0.06)
            : colors.surfaceVariant.withValues(alpha: 0.35),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(LekisRadius.md),
          side: BorderSide(
            color: included && expanded
                ? colors.accent.withValues(alpha: 0.5)
                : colors.outline.withValues(alpha: 0.55),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            ListTile(
              dense: true,
              leading: Checkbox(
                key: ValueKey('spatial.check.$deviceId'),
                value: included,
                onChanged: (_) => onToggleInclude(),
              ),
              title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(subtitle()),
              trailing: included
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: ConnectStrings.spatialLocate,
                          icon: const Icon(
                            Icons.notifications_active_outlined,
                            size: 18,
                          ),
                          onPressed: onLocate,
                        ),
                        IconButton(
                          icon: Icon(
                            member!.muted
                                ? Icons.volume_off_rounded
                                : Icons.volume_up_rounded,
                            size: 18,
                            color: member!.muted
                                ? colors.onSurfaceVariant
                                : null,
                          ),
                          onPressed: onToggleMute,
                        ),
                      ],
                    )
                  : null,
              onTap: included ? onSelectExpand : onToggleInclude,
            ),
            if (included && expanded)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  LekisSpacing.md,
                  0,
                  LekisSpacing.md,
                  LekisSpacing.sm,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        for (final role in SpatialRoleDto.values)
                          ChoiceChip(
                            label: Text(
                              ConnectStrings.spatialRoleLabel(role),
                              style: theme.textTheme.labelSmall,
                            ),
                            visualDensity: VisualDensity.compact,
                            selected: member!.role == role,
                            onSelected: (_) => onRoleChanged(role),
                          ),
                      ],
                    ),
                    const SizedBox(height: LekisSpacing.xs),
                    Row(
                      children: [
                        SizedBox(
                          width: 68,
                          child: Text(
                            '${ConnectStrings.spatialGain} ${(member!.gain * 100).round()}%',
                            style: theme.textTheme.labelSmall,
                          ),
                        ),
                        Expanded(
                          child: Slider(
                            value: member!.gain.clamp(0.0, 1.5),
                            min: 0.0,
                            max: 1.5,
                            onChanged: onGainChanged,
                          ),
                        ),
                      ],
                    ),
                    Row(
                      children: [
                        SizedBox(
                          width: 68,
                          child: Text(
                            '${member!.delayMs >= 0 ? '+' : ''}${member!.delayMs}ms',
                            style: theme.textTheme.labelSmall,
                          ),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.remove_rounded, size: 16),
                          onPressed: () => onDelayChanged(
                            (member!.delayMs - 5).clamp(-300, 300),
                          ),
                        ),
                        Expanded(
                          child: Slider(
                            value: member!.delayMs.toDouble().clamp(-300, 300),
                            min: -300,
                            max: 300,
                            divisions: 120,
                            onChanged: (v) => onDelayChanged(v.round()),
                          ),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.add_rounded, size: 16),
                          onPressed: () => onDelayChanged(
                            (member!.delayMs + 5).clamp(-300, 300),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _MemberActiveView extends StatelessWidget {
  const _MemberActiveView({
    required this.hostName,
    required this.role,
    this.nowPlayingTitle,
    required this.busy,
    required this.onLeave,
  });

  final String hostName;
  final SpatialRoleDto role;
  final String? nowPlayingTitle;
  final bool busy;
  final VoidCallback onLeave;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    return Padding(
      padding: const EdgeInsets.all(LekisSpacing.lg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.surround_sound_rounded, size: 42, color: colors.accent),
          const SizedBox(height: LekisSpacing.sm),
          Text(
            (nowPlayingTitle ?? '').trim().isNotEmpty
                ? nowPlayingTitle!
                : ConnectStrings.spatialTitle,
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: LekisSpacing.xs),
          Text(
            ConnectStrings.spatialActiveMember(hostName, role),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: LekisSpacing.lg),
          FilledButton.tonalIcon(
            key: const ValueKey('spatial.leave-button'),
            onPressed: busy ? null : onLeave,
            icon: const Icon(Icons.exit_to_app_rounded),
            label: Text(ConnectStrings.spatialLeave),
          ),
        ],
      ),
    );
  }
}
