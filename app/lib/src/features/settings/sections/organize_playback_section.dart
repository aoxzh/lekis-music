part of '../settings_categories.dart';

// ---------------------------------------------------------------------------
// 整理资料库
// ---------------------------------------------------------------------------

class _OrganizeSection extends ConsumerStatefulWidget {
  const _OrganizeSection();

  @override
  ConsumerState<_OrganizeSection> createState() => _OrganizeSectionState();
}

class _OrganizeSectionState extends ConsumerState<_OrganizeSection> {
  bool _merging = false;

  Future<void> _showMergeDialog() async {
    if (_merging) return;
    final useFingerprints = await showLekisPanel<bool>(
      context,
      builder: (dialog) => LekisPanel(
        title: SettingsStrings.unifiedMergeDialogTitle,
        body: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(SettingsStrings.unifiedMergeDialogBody),
            const SizedBox(height: LekisSpacing.md),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.merge_type_rounded),
              title: Text(SettingsStrings.unifiedMergeQuick),
              subtitle: Text(SettingsStrings.unifiedMergeQuickHint),
              onTap: () => Navigator.of(dialog).pop(false),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.graphic_eq_rounded),
              title: Text(SettingsStrings.unifiedMergeFingerprint),
              subtitle: Text(SettingsStrings.unifiedMergeFingerprintHint),
              onTap: () => Navigator.of(dialog).pop(true),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(),
            child: Text(SettingsStrings.cancel),
          ),
        ],
      ),
    );
    if (useFingerprints == null || !mounted) return;
    setState(() => _merging = true);
    try {
      final report = await storage_api.autoMergeUnifiedLibrary(
        useFingerprints: useFingerprints,
      );
      if (!mounted) return;
      final groups = report.mergedGroups.toInt();
      final tracks = report.mergedTracks.toInt();
      final fingerprinted = report.fingerprintedFiles.toInt();
      showFeatureSnack(
        context,
        tracks > 0 || fingerprinted > 0
            ? SettingsStrings.unifiedMergeDone(groups, tracks, fingerprinted)
            : SettingsStrings.unifiedMergeNone,
      );
    } catch (e) {
      if (mounted) showFeatureSnack(context, describeCoreError(e));
    } finally {
      if (mounted) setState(() => _merging = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pending = ref.watch(enrichPendingCountProvider);
    final writeSidecars = ref.watch(
      settingProvider(SettingKeys.writeEnrichSidecars),
    );
    final backfill = ref.watch(settingProvider(SettingKeys.sidecarBackfill));
    final autoMerge = ref.watch(settingProvider(SettingKeys.unifiedAutoMerge));
    final sidecarEnabled = writeSidecars.value != 'false';
    final sidecarHint = !sidecarEnabled
        ? SettingsStrings.writeEnrichSidecarsHint
        : backfill.value == 'done'
        ? SettingsStrings.sidecarBackfillDone
        : SettingsStrings.sidecarBackfillPending;
    return SettingsSection(
      title: SettingsStrings.organize,
      children: [
        SettingsTile(
          icon: Icons.health_and_safety_outlined,
          title: SettingsStrings.libraryHealth,
          subtitle: Text(SettingsStrings.libraryHealthHint),
          chevron: true,
          onTap: () => Navigator.of(context).push(LibraryHealthPage.route()),
        ),
        SettingsSwitchTile(
          key: const ValueKey('library.unified-auto-merge'),
          icon: Icons.merge_rounded,
          title: SettingsStrings.unifiedAutoMerge,
          subtitle: SettingsStrings.unifiedAutoMergeHint,
          value: autoMerge.value != 'false',
          onChanged: autoMerge.isLoading
              ? null
              : (v) => settingsGuard(
                  context,
                  () => ref
                      .read(
                        settingProvider(SettingKeys.unifiedAutoMerge).notifier,
                      )
                      .set(v ? 'true' : 'false'),
                ),
        ),
        SettingsTile(
          key: const ValueKey('library.unified-merge-now'),
          icon: Icons.compare_arrows_rounded,
          title: SettingsStrings.unifiedMergeNow,
          subtitle: Text(
            _merging
                ? SettingsStrings.unifiedMergeRunning
                : SettingsStrings.unifiedMergeNowHint,
          ),
          trailing: _merging
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : null,
          chevron: !_merging,
          onTap: _merging ? null : _showMergeDialog,
        ),
        SettingsSwitchTile(
          icon: Icons.save_alt_rounded,
          title: SettingsStrings.writeEnrichSidecars,
          subtitle: sidecarHint,
          value: sidecarEnabled,
          onChanged: writeSidecars.isLoading
              ? null
              : (v) => settingsGuard(
                  context,
                  () => ref
                      .read(
                        settingProvider(SettingKeys.writeEnrichSidecars)
                            .notifier,
                      )
                      .set(v ? 'true' : 'false'),
                ),
        ),
        SettingsTile(
          icon: Icons.auto_fix_high_outlined,
          title: SettingsStrings.enrichReview,
          subtitle: Text(
            pending != null && pending > 0
                ? SettingsStrings.pendingCount(pending)
                : SettingsStrings.enrichReviewHint,
          ),
          trailing: pending != null && pending > 0
              ? Badge.count(count: pending)
              : null,
          chevron: true,
          onTap: () => openEnrichReview(context),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// 播放：普通用户会碰的几项
// ---------------------------------------------------------------------------

class _PlaybackSection extends ConsumerWidget {
  const _PlaybackSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final output = ref.watch(playbackOutputProvider);
    final notifier = ref.read(playbackOutputProvider.notifier);
    final gapless = ref.watch(settingProvider(SettingKeys.gapless));
    final crossfadeSetting = ref.watch(
      settingProvider(SettingKeys.crossfadeMs),
    );
    final smartSilenceSetting = ref.watch(
      settingProvider(SettingKeys.crossfadeSmartSilence),
    );
    const crossfadeOptionsMs = [0, 1000, 2000, 3000, 5000, 8000, 12000];
    final rawCrossfadeMs = int.tryParse(crossfadeSetting.value ?? '') ?? 0;
    final crossfadeMs = crossfadeOptionsMs.contains(rawCrossfadeMs)
        ? rawCrossfadeMs
        : (rawCrossfadeMs > 0 ? 3000 : 0);
    String crossfadeLabel(int ms) => ms <= 0
        ? SettingsStrings.crossfadeOff
        : SettingsStrings.crossfadeSeconds(ms ~/ 1000);
    final video = ref.watch(settingProvider(SettingKeys.video));
    final replayGain = ref.watch(settingProvider(SettingKeys.replayGain));
    final rgMode = ReplayGainMode.fromStorage(replayGain.value);
    final colors = context.lekisColors;
    final text = Theme.of(context).textTheme;
    final error = output.error;

    final desktop = UiProfile.current.desktopSettings;
    final sleep = ref.watch(sleepTimerProvider).kind;

    return SettingsSection(
      title: SettingsStrings.playback,
      children: [
        if (desktop && error == null && output.devices.isNotEmpty)
          SettingsDropdownTile<String?>(
            key: const ValueKey('audio.device'),
            icon: Icons.speaker_outlined,
            title: SettingsStrings.outputDevice,
            value: output.selectedDeviceId,
            leading: [
              IconButton(
                tooltip: SettingsStrings.refreshDevices,
                onPressed: notifier.refresh,
                icon: const Icon(Icons.refresh_rounded),
              ),
              const SizedBox(width: LekisSpacing.xs),
            ],
            choices: [
              SettingsChoice<String?>(null, SettingsStrings.systemDefault),
              for (final d in output.devices)
                SettingsChoice<String?>(
                  d.id,
                  d.isDefault ? SettingsStrings.defaultSuffix(d.name) : d.name,
                ),
            ],
            onChanged: (id) =>
                settingsGuard(context, () => notifier.selectDevice(id)),
          )
        else
          SettingsBlockTile(
            key: const ValueKey('audio.device'),
            icon: Icons.speaker_outlined,
            title: SettingsStrings.outputDevice,
            trailing: IconButton(
              tooltip: SettingsStrings.refreshDevices,
              onPressed: notifier.refresh,
              icon: const Icon(Icons.refresh_rounded),
            ),
            child: error != null
                ? Text(
                    describeCoreError(error),
                    style: text.bodySmall?.copyWith(color: colors.danger),
                  )
                : output.devices.isEmpty
                ? Text(SettingsStrings.noDevices, style: text.bodySmall)
                : SettingsSelectField<String?>(
                    title: SettingsStrings.outputDevice,
                    icon: Icons.speaker_outlined,
                    value: output.selectedDeviceId,
                    onChanged: (id) =>
                        settingsGuard(context, () => notifier.selectDevice(id)),
                    choices: [
                      SettingsChoice(null, SettingsStrings.systemDefault),
                      for (final d in output.devices)
                        SettingsChoice(
                          d.id,
                          d.isDefault
                              ? SettingsStrings.defaultSuffix(d.name)
                              : d.name,
                        ),
                    ],
                  ),
          ),
        SettingsSwitchTile(
          icon: Icons.linear_scale_rounded,
          title: SettingsStrings.gapless,
          subtitle: SettingsStrings.gaplessHint,
          value: gapless.value != 'false',
          onChanged: gapless.isLoading
              ? null
              : (v) => settingsGuard(
                  context,
                  () => ref
                      .read(settingProvider(SettingKeys.gapless).notifier)
                      .set(v ? 'true' : 'false'),
                ),
        ),
        if (desktop)
          SettingsDropdownTile<int>(
            key: const ValueKey('audio.crossfade'),
            icon: Icons.shuffle_on_outlined,
            title: SettingsStrings.crossfade,
            subtitle: SettingsStrings.crossfadeHint,
            value: crossfadeMs,
            choices: [
              for (final ms in crossfadeOptionsMs)
                SettingsChoice(ms, crossfadeLabel(ms)),
            ],
            onChanged: (ms) => settingsGuard(
              context,
              () => ref
                  .read(settingProvider(SettingKeys.crossfadeMs).notifier)
                  .set(ms.toString()),
            ),
          )
        else
          SettingsBlockTile(
            key: const ValueKey('audio.crossfade'),
            icon: Icons.shuffle_on_outlined,
            title: SettingsStrings.crossfade,
            hint: SettingsStrings.crossfadeHint,
            child: Wrap(
              spacing: LekisSpacing.sm,
              runSpacing: LekisSpacing.xs,
              children: [
                for (final ms in crossfadeOptionsMs)
                  ChoiceChip(
                    label: Text(crossfadeLabel(ms)),
                    selected: crossfadeMs == ms,
                    onSelected: (_) => settingsGuard(
                      context,
                      () => ref
                          .read(
                            settingProvider(SettingKeys.crossfadeMs).notifier,
                          )
                          .set(ms.toString()),
                    ),
                  ),
              ],
            ),
          ),
        if (crossfadeMs > 0)
          SettingsSwitchTile(
            key: const ValueKey('audio.crossfade-smart-silence'),
            icon: Icons.auto_awesome_rounded,
            title: SettingsStrings.crossfadeSmartSilence,
            subtitle: SettingsStrings.crossfadeSmartSilenceHint,
            value: smartSilenceSetting.value != 'false',
            onChanged: smartSilenceSetting.isLoading
                ? null
                : (v) => settingsGuard(
                    context,
                    () => ref
                        .read(
                          settingProvider(
                            SettingKeys.crossfadeSmartSilence,
                          ).notifier,
                        )
                        .set(v ? 'true' : 'false'),
                  ),
          ),
        SettingsSwitchTile(
          key: const ValueKey('video.enabled'),
          icon: Icons.ondemand_video_rounded,
          title: SettingsStrings.video,
          subtitle: SettingsStrings.videoHint,
          value: video.value != 'false',
          onChanged: video.isLoading
              ? null
              : (v) => settingsGuard(
                  context,
                  () => ref
                      .read(settingProvider(SettingKeys.video).notifier)
                      .set(v ? 'true' : 'false'),
                ),
        ),
        // 简单开关；按曲目 / 按专辑的细节在“高级”里。
        SettingsSwitchTile(
          key: const ValueKey('audio.normalize'),
          icon: Icons.equalizer_rounded,
          title: SettingsStrings.normalize,
          subtitle: SettingsStrings.normalizeHint,
          value: rgMode != ReplayGainMode.off,
          onChanged: replayGain.isLoading
              ? null
              : (v) => settingsGuard(
                  context,
                  () => ref
                      .read(settingProvider(SettingKeys.replayGain).notifier)
                      .set(
                        (v ? ReplayGainMode.track : ReplayGainMode.off)
                            .storageValue,
                      ),
                ),
        ),
        SettingsTile(
          icon: Icons.graphic_eq_rounded,
          title: EqualizerStrings.title,
          subtitle: Text(EqualizerStrings.entryHint),
          chevron: true,
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const EqualizerPage()),
          ),
        ),
        if (desktop)
          SettingsDropdownTile<SleepTimerKind>(
            icon: Icons.bedtime_outlined,
            title: SettingsStrings.sleepTimer,
            subtitle: SettingsStrings.sleepTimerHint,
            value: sleep,
            choices: [
              for (final kind in SleepTimerKind.values)
                SettingsChoice(kind, kind.label),
            ],
            onChanged: (kind) =>
                ref.read(sleepTimerProvider.notifier).set(kind),
          )
        else
          SettingsBlockTile(
            icon: Icons.bedtime_outlined,
            title: SettingsStrings.sleepTimer,
            hint: SettingsStrings.sleepTimerHint,
            child: Wrap(
              spacing: LekisSpacing.sm,
              runSpacing: LekisSpacing.xs,
              children: [
                for (final kind in SleepTimerKind.values)
                  ChoiceChip(
                    label: Text(kind.label),
                    selected: sleep == kind,
                    onSelected: (_) =>
                        ref.read(sleepTimerProvider.notifier).set(kind),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

