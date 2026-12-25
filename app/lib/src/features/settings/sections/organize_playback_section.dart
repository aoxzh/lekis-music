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
          title: L10n.tr('启动时自动扫描本机音乐', 'Auto-Scan Local Music on Startup'),
          subtitle: L10n.tr(
            '类似 VLC，启动后自动发现本机「音乐」等常见目录并增量同步新歌',
            'Automatically discover standard local music folders and refresh tracks on launch',
          ),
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
          title: L10n.tr('立即扫描本机音乐', 'Scan Local Music Now'),
          subtitle: Text(
            _scanningLocal
                ? L10n.tr('正在扫描本机音乐目录…', 'Scanning local music folders…')
                : L10n.tr(
                    '主动发现本机音乐与下载目录中的音频并同步到资料库',
                    'Discover audio in standard local folders and sync into your library',
                  ),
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
      'original' => L10n.tr('原画直连（不转码）', 'Original (Direct Play)'),
      '192' => L10n.tr('192 kbps（省流量）', '192 kbps (Data Saver)'),
      '128' => L10n.tr('128 kbps（极省流量）', '128 kbps (Low Data)'),
      _ => L10n.tr('320 kbps（推荐）', '320 kbps (Recommended)'),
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
          title: L10n.tr('启动时自动播放', 'Auto-play on startup'),
          subtitle: L10n.tr(
            '打开应用并恢复上次播放队列后自动继续播放',
            'Automatically resume playback after restoring the last queue on launch',
          ),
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
          key: const ValueKey('playback.auto-continue'),
          icon: Icons.all_inclusive_rounded,
          title: L10n.tr('队列播完自动漫游续播', 'Auto-continue radio'),
          subtitle: L10n.tr(
            '列表播完且未开循环时，自动从曲库续播相似 / 未听曲目',
            'Append unplayed library tracks when queue finishes',
          ),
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
          title: L10n.tr('播客听完自动清理离线文件', 'Auto-delete played podcasts'),
          subtitle: L10n.tr(
            '播客单集播完后自动删除已下载的离线音频以释放空间',
            'Remove downloaded episode files once finished',
          ),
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
          title: L10n.tr('设为默认音频播放器', 'Set as Default Audio Player'),
          subtitle: Text(
            L10n.tr(
              '关联 MP3、FLAC、M4A、WAV、OGG、OPUS、DSF 等音乐格式，双击音频文件时直接用月兔播放',
              'Associate MP3, FLAC, M4A, WAV, OGG, OPUS & DSF files to open directly in Lekis Music',
            ),
          ),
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
            title: L10n.tr('移动网络播放音质', 'Cellular Streaming Quality'),
            subtitle: L10n.tr(
              '外出使用移动网络播放 Jellyfin / Emby / Subsonic / Plex 时，选择直连原文件或服务端转码码率',
              'Choose direct play or server transcoding bitrate for Jellyfin / Emby / Subsonic / Plex on mobile data',
            ),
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
            title: L10n.tr('移动网络播放音质', 'Cellular Streaming Quality'),
            hint: L10n.tr(
              '外出使用移动网络播放媒体服务器时，选择直连原文件或服务端转码码率',
              'Choose direct play or server transcoding bitrate on mobile data',
            ),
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
          title: L10n.tr('计费网络与低电量省流', 'Data Saver on Metered / Low Battery'),
          subtitle: L10n.tr(
            '在热点/蜂窝计费网络或低电量时暂停后台流媒体整曲缓存，避免额外流量消耗',
            'Pause background full-track stream caching on metered networks or low battery',
          ),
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
          title: L10n.tr('家庭 Wi-Fi 名称（SSID）', 'Home Wi-Fi SSIDs'),
          subtitle: Text(
            (homeSsids.value ?? '').trim().isEmpty
                ? L10n.tr(
                    '未设置（任意 Wi-Fi 均视作在家）；填入后仅命中家庭 Wi-Fi 才优先局域网 NAS',
                    'Not set (all Wi-Fi treated as Home); set comma-separated SSIDs for accurate LAN failover',
                  )
                : homeSsids.value!.trim(),
          ),
          chevron: true,
          onTap: () async {
            final ctrl = TextEditingController(text: homeSsids.value ?? '');
            final saved = await showLekisPanel<String>(
              context,
              builder: (dialog) => LekisPanel(
                title: L10n.tr('家庭 Wi-Fi 名称（SSID）', 'Home Wi-Fi SSIDs'),
                body: TextField(
                  controller: ctrl,
                  autofocus: true,
                  decoration: InputDecoration(
                    hintText: L10n.tr(
                      '多个名称用逗号分隔，例如：Home_5G, Home_2.4G',
                      'Comma-separated, e.g. Home_5G, Home_2.4G',
                    ),
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.of(dialog).pop(),
                    child: Text(SettingsStrings.cancel),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.of(dialog).pop(ctrl.text.trim()),
                    child: Text(L10n.tr('保存', 'Save')),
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
