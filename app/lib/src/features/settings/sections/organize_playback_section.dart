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
  bool _scanningLocal = false;

  Future<void> _scanLocalNow() async {
    if (_scanningLocal) return;
    setState(() => _scanningLocal = true);
    try {
      await runInteractiveLocalAutoScan(context, ref);
    } finally {
      if (mounted) setState(() => _scanningLocal = false);
    }
  }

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
    final writeSharedIndex = ref.watch(
      settingProvider(SettingKeys.writeSharedIndex),
    );
    final backfill = ref.watch(settingProvider(SettingKeys.sidecarBackfill));
    final autoMerge = ref.watch(settingProvider(SettingKeys.unifiedAutoMerge));
    final autoScanLocal = ref.watch(
      settingProvider(SettingKeys.autoScanLocalMusic),
    );
    final sidecarEnabled = writeSidecars.value != 'false';
    final sharedIndexEnabled = writeSharedIndex.value != 'false';
    final sidecarHint = !sidecarEnabled
        ? SettingsStrings.writeEnrichSidecarsHint
        : backfill.value == 'done'
        ? SettingsStrings.sidecarBackfillDone
        : SettingsStrings.sidecarBackfillPending;
    return SettingsSection(
      title: SettingsStrings.organize,
      children: [
        SettingsSwitchTile(
          key: const ValueKey('scan.auto-scan-local-music'),
          icon: Icons.radar_rounded,
          title: L10n.arb.settingsAutoScanLocalMusicOn,
          subtitle: L10n.arb.settingsAutomaticallyDiscoverStandardLocalMusic,
          value: autoScanLocal.value != 'false',
          onChanged: autoScanLocal.isLoading
              ? null
              : (v) => settingsGuard(
                  context,
                  () => ref
                      .read(
                        settingProvider(SettingKeys.autoScanLocalMusic)
                            .notifier,
                      )
                      .set(v ? 'true' : 'false'),
                ),
        ),
        SettingsTile(
          key: const ValueKey('scan.auto-scan-local-now'),
          icon: Icons.folder_special_outlined,
          title: L10n.arb.settingsScanLocalMusicNow,
          subtitle: Text(
            _scanningLocal
                ? L10n.arb.settingsScanningLocalMusicFolders
                : L10n.arb.settingsDiscoverAudioInStandardLocal,
          ),
          trailing: _scanningLocal
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : null,
          chevron: !_scanningLocal,
          onTap: _scanningLocal ? null : _scanLocalNow,
        ),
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
          key: const ValueKey('scan.write-shared-index'),
          icon: Icons.folder_copy_outlined,
          title: SettingsStrings.writeSharedIndex,
          subtitle: SettingsStrings.writeSharedIndexHint,
          value: sharedIndexEnabled,
          onChanged: writeSharedIndex.isLoading
              ? null
              : (v) => settingsGuard(
                  context,
                  () => ref
                      .read(
                        settingProvider(SettingKeys.writeSharedIndex).notifier,
                      )
                      .set(v ? 'true' : 'false'),
                ),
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
        if (sidecarEnabled)
          SettingsTile(
            key: const ValueKey('enrich.sidecar-backfill-now'),
            icon: Icons.drive_file_move_outlined,
            title: SettingsStrings.sidecarBackfillNow,
            subtitle: Text(SettingsStrings.sidecarBackfillNowHint),
            onTap: backfill.isLoading
                ? null
                : () async {
                    await settingsGuard(
                      context,
                      () => ref
                          .read(
                            settingProvider(SettingKeys.sidecarBackfill)
                                .notifier,
                          )
                          .set('pending'),
                    );
                    if (context.mounted) {
                      showFeatureSnack(
                        context,
                        SettingsStrings.sidecarBackfillStarted,
                      );
                    }
                  },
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
    final autoSkipUnplayable = ref.watch(
      settingProvider(SettingKeys.autoSkipUnplayable),
    );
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
    final autoPlayOnStartup = ref.watch(
      settingProvider(SettingKeys.autoPlayOnStartup),
    );
    final autoplayEnabled = ref.watch(autoplayEnabledProvider);
    final autoContinue = ref.watch(settingProvider(SettingKeys.autoContinue));
    final podcastAutoDelete = ref.watch(
      settingProvider(SettingKeys.podcastAutoDeletePlayed),
    );
    final homeSsids = ref.watch(settingProvider(SettingKeys.homeSsids));
    final mobileQualitySetting = ref.watch(
      settingProvider(SettingKeys.mobileStreamQuality),
    );
    final pauseOnMetered =
        ref.watch(settingProvider(SettingKeys.pauseOnMetered)).value != 'false';
    const mobileQualityOptions = ['original', '320', '192', '128'];
    final rawMobileQuality = (mobileQualitySetting.value ?? '320').trim();
    final mobileQuality = mobileQualityOptions.contains(rawMobileQuality)
        ? rawMobileQuality
        : '320';
    String mobileQualityLabel(String value) => switch (value) {
      'original' => L10n.arb.settingsOriginalDirectPlay,
      '192' => L10n.arb.settingsN192KbpsDataSaver,
      '128' => L10n.arb.settingsN128KbpsLowData,
      _ => L10n.arb.settingsN320KbpsRecommended,
    };
    final replayGain = ref.watch(settingProvider(SettingKeys.replayGain));
    final rgMode = ReplayGainMode.fromStorage(replayGain.value);
    final colors = context.lekisColors;
    final text = Theme.of(context).textTheme;
    final error = output.error;

    final desktop = UiProfile.current.desktopSettings;
    final sleepState = ref.watch(sleepTimerProvider);
    final sleep = sleepState.kind;
    Future<void> selectSleepTimer(SleepTimerKind kind) async {
      if (kind == SleepTimerKind.custom) {
        final mins = await showCustomSleepTimerDialog(context);
        if (mins != null) {
          ref
              .read(sleepTimerProvider.notifier)
              .setCustom(Duration(minutes: mins));
        }
        return;
      }
      ref.read(sleepTimerProvider.notifier).set(kind);
    }

    String sleepLabel(SleepTimerKind kind) =>
        kind == SleepTimerKind.custom && sleep == SleepTimerKind.custom
        ? sleepState.displayLabel
        : kind.label;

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
        SettingsSwitchTile(
          key: const ValueKey('playback.auto-skip-unplayable'),
          icon: Icons.skip_next_rounded,
          title: L10n.arb.settingsAutoSkipUnplayable,
          subtitle: L10n.arb.settingsAutoSkipUnplayableHint,
          value: autoSkipUnplayable.value != 'false',
          onChanged: autoSkipUnplayable.isLoading
              ? null
              : (v) => settingsGuard(
                  context,
                  () => ref
                      .read(
                        settingProvider(SettingKeys.autoSkipUnplayable)
                            .notifier,
                      )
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
                  LekisChoiceChip(
                    label: crossfadeLabel(ms),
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
                          settingProvider(SettingKeys.crossfadeSmartSilence)
                              .notifier,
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
                SettingsChoice(kind, sleepLabel(kind)),
            ],
            onChanged: (kind) => selectSleepTimer(kind),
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
                  LekisChoiceChip(
                    label: sleepLabel(kind),
                    selected: sleep == kind,
                    onSelected: (_) => selectSleepTimer(kind),
                  ),
              ],
            ),
          ),
        SettingsSwitchTile(
          key: const ValueKey('playback.auto-play-on-startup'),
          icon: Icons.play_circle_outline_rounded,
          title: L10n.arb.settingsAutoPlayOnStartup,
          subtitle: L10n.arb.settingsAutomaticallyResumePlaybackAfterRestoring,
          value: autoPlayOnStartup.value == 'true',
          onChanged: autoPlayOnStartup.isLoading
              ? null
              : (v) => settingsGuard(
                  context,
                  () => ref
                      .read(
                        settingProvider(SettingKeys.autoPlayOnStartup).notifier,
                      )
                      .set(v ? 'true' : 'false'),
                ),
        ),
        SettingsSwitchTile(
          key: const ValueKey('playback.autoplay'),
          icon: Icons.all_inclusive_rounded,
          title: context.l10n.arb.playerAutoplay,
          subtitle: context.l10n.arb.playerAutoplaySubtitle,
          value: autoplayEnabled,
          onChanged: (v) => settingsGuard(
            context,
            () => ref.read(autoplayEnabledProvider.notifier).setEnabled(v),
          ),
        ),
        SettingsSwitchTile(
          key: const ValueKey('playback.auto-continue'),
          icon: Icons.all_inclusive_rounded,
          title: L10n.arb.settingsAutoContinueRadio,
          subtitle: L10n.arb.settingsAppendUnplayedLibraryTracksWhen,
          value: autoContinue.value == 'true',
          onChanged: autoContinue.isLoading
              ? null
              : (v) => settingsGuard(
                  context,
                  () => ref
                      .read(settingProvider(SettingKeys.autoContinue).notifier)
                      .set(v ? 'true' : 'false'),
                ),
        ),
        SettingsSwitchTile(
          key: const ValueKey('podcast.auto-delete-played'),
          icon: Icons.auto_delete_outlined,
          title: L10n.arb.settingsAutoDeletePlayedPodcasts,
          subtitle: L10n.arb.settingsRemoveDownloadedEpisodeFilesOnce,
          value: podcastAutoDelete.value != 'false',
          onChanged: podcastAutoDelete.isLoading
              ? null
              : (v) => settingsGuard(
                  context,
                  () => ref
                      .read(
                        settingProvider(SettingKeys.podcastAutoDeletePlayed)
                            .notifier,
                      )
                      .set(v ? 'true' : 'false'),
                ),
        ),
        SettingsTile(
          key: const ValueKey('playback.default-audio-player'),
          icon: Icons.audio_file_outlined,
          title: L10n.arb.settingsSetAsDefaultAudioPlayer,
          subtitle: Text(L10n.arb.settingsAssociateMp3FlacM4aWav),
          chevron: true,
          onTap: () => setAsDefaultAudioPlayer(context),
        ),
        if (!desktop)
          SettingsTile(
            key: const ValueKey('playback.car-mode'),
            icon: Icons.directions_car_rounded,
            title: L10n.tr(
              '车载大屏模式',
              'Car Head-Unit Mode',
              zhTw: '車載大螢幕模式',
              ja: '車載ディスプレイモード',
            ),
            subtitle: Text(
              L10n.tr(
                '适配小米澎湃车机、比亚迪 DiLink、AAOS 等横屏车机大按钮抗眩光界面',
                'Widescreen anti-glare UI for Android car head-units (Xiaomi, BYD DiLink, AAOS)',
                zhTw: '適配小米澎湃車機、比亞迪 DiLink、AAOS 等橫螢幕車機大按鈕抗眩光介面',
                ja: 'Android 車載ディスプレイ向けの大型ボタン・低反射ワイド画面 UI',
              ),
            ),
            chevron: true,
            onTap: () => Navigator.of(
              context,
              rootNavigator: true,
            ).push(CarModePage.route()),
          ),
        if (desktop)
          SettingsDropdownTile<String>(
            key: const ValueKey('network.mobile-stream-quality'),
            icon: Icons.signal_cellular_alt_rounded,
            title: L10n.arb.settingsCellularStreamingQuality,
            subtitle: L10n.arb.settingsChooseDirectPlayOrServer,
            value: mobileQuality,
            choices: [
              for (final q in mobileQualityOptions)
                SettingsChoice(q, mobileQualityLabel(q)),
            ],
            onChanged: (q) => settingsGuard(
              context,
              () => ref
                  .read(
                    settingProvider(SettingKeys.mobileStreamQuality).notifier,
                  )
                  .set(q),
            ),
          )
        else
          SettingsBlockTile(
            key: const ValueKey('network.mobile-stream-quality'),
            icon: Icons.signal_cellular_alt_rounded,
            title: L10n.arb.settingsCellularStreamingQuality,
            hint: L10n.arb.settingsChooseDirectPlayOrServer2,
            child: Wrap(
              spacing: LekisSpacing.sm,
              runSpacing: LekisSpacing.xs,
              children: [
                for (final q in mobileQualityOptions)
                  LekisChoiceChip(
                    label: mobileQualityLabel(q),
                    selected: mobileQuality == q,
                    onSelected: (_) => settingsGuard(
                      context,
                      () => ref
                          .read(
                            settingProvider(SettingKeys.mobileStreamQuality)
                                .notifier,
                          )
                          .set(q),
                    ),
                  ),
              ],
            ),
          ),
        SettingsSwitchTile(
          key: const ValueKey('network.pause-on-metered'),
          icon: Icons.data_saver_on_rounded,
          title: L10n.arb.settingsDataSaverOnMeteredLow,
          subtitle: L10n.arb.settingsPauseBackgroundFullTrackStream,
          value: pauseOnMetered,
          onChanged: (v) => settingsGuard(
            context,
            () => ref
                .read(settingProvider(SettingKeys.pauseOnMetered).notifier)
                .set(v ? 'true' : 'false'),
          ),
        ),
        SettingsTile(
          key: const ValueKey('network.home-ssids'),
          icon: Icons.wifi_find_rounded,
          title: L10n.arb.settingsHomeWiFiSsids,
          subtitle: Text(
            (homeSsids.value ?? '').trim().isEmpty
                ? L10n.arb.settingsNotSetAllWiFi
                : homeSsids.value!.trim(),
          ),
          chevron: true,
          onTap: () async {
            final ctrl = TextEditingController(text: homeSsids.value ?? '');
            final saved = await showLekisPanel<String>(
              context,
              builder: (dialog) => LekisPanel(
                title: L10n.arb.settingsHomeWiFiSsids,
                body: TextField(
                  controller: ctrl,
                  autofocus: true,
                  decoration: InputDecoration(
                    hintText: L10n.arb.settingsCommaSeparatedEGHome,
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.of(dialog).pop(),
                    child: Text(SettingsStrings.cancel),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.of(dialog).pop(ctrl.text.trim()),
                    child: Text(L10n.arb.actionSave),
                  ),
                ],
              ),
            );
            ctrl.dispose();
            if (saved == null || !context.mounted) return;
            await settingsGuard(
              context,
              () => ref
                  .read(settingProvider(SettingKeys.homeSsids).notifier)
                  .set(saved),
            );
          },
        ),
      ],
    );
  }
}
