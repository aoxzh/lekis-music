part of '../settings_categories.dart';

// ---------------------------------------------------------------------------
// 高级：独占输出、ReplayGain 细节、听歌记录、插件、托盘、备份、日志
// ---------------------------------------------------------------------------

class _AudioOutputSection extends ConsumerWidget {
  const _AudioOutputSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final output = ref.watch(playbackOutputProvider);
    final notifier = ref.read(playbackOutputProvider.notifier);
    final replayGain = ReplayGainMode.fromStorage(
      ref.watch(settingProvider(SettingKeys.replayGain)).value,
    );
    // Android：独占输出就是 USB DAC 直出，输出模式完全由那个开关决定（核心也这样约束），
    // 所以不再单独提供「共享 / 独占」选择，免得两处互相矛盾。
    final usbTiles = usbBitPerfectTiles(ref);
    final usbOwnsMode = usbTiles.isNotEmpty;
    final isMac = defaultTargetPlatform == TargetPlatform.macOS;
    final exclusiveLabel = isMac
        ? '${SettingsStrings.modeExclusive} (Beta)'
        : SettingsStrings.modeExclusive;
    final exclusiveHint = isMac
        ? '${SettingsStrings.modeExclusiveHint}（macOS CoreAudio 自动切换采样率当前为 Beta 实验特性）'
        : SettingsStrings.modeExclusiveHint;
    final rgAutoLabel = context.l10n.pick('智能 (Auto)', 'Auto');
    if (UiProfile.current.desktopSettings) {
      return SettingsSection(
        title: SettingsStrings.audioOutput,
        children: [
          ...usbTiles,
          if (!usbOwnsMode)
            SettingsDropdownTile<OutputModeDto>(
              key: const ValueKey('audio.mode'),
              icon: Icons.graphic_eq_rounded,
              title: isMac
                  ? '${SettingsStrings.outputMode} (Beta)'
                  : SettingsStrings.outputMode,
              subtitle: output.mode == OutputModeDto.exclusive
                  ? exclusiveHint
                  : output.exclusiveSupported
                  ? SettingsStrings.modeSharedHint
                  : '${SettingsStrings.modeSharedHint}${SettingsStrings.exclusiveUnsupported}。',
              value: output.mode,
              choices: [
                SettingsChoice(
                  OutputModeDto.shared,
                  SettingsStrings.modeShared,
                ),
                SettingsChoice(
                  OutputModeDto.exclusive,
                  exclusiveLabel,
                  enabled: output.exclusiveSupported,
                ),
              ],
              onChanged: (m) =>
                  settingsGuard(context, () => notifier.setMode(m)),
            ),
          SettingsDropdownTile<ReplayGainMode>(
            key: const ValueKey('audio.replaygain'),
            icon: Icons.equalizer_rounded,
            title: SettingsStrings.replayGain,
            subtitle: SettingsStrings.replayGainHint,
            value: replayGain,
            choices: [
              SettingsChoice(ReplayGainMode.auto, rgAutoLabel),
              SettingsChoice(ReplayGainMode.track, SettingsStrings.rgTrack),
              SettingsChoice(ReplayGainMode.album, SettingsStrings.rgAlbum),
              SettingsChoice(ReplayGainMode.off, SettingsStrings.rgOff),
            ],
            onChanged: (m) => settingsGuard(
              context,
              () => ref
                  .read(settingProvider(SettingKeys.replayGain).notifier)
                  .set(m.storageValue),
            ),
          ),
          const _LoudnessScanTile(),
        ],
      );
    }
    return SettingsSection(
      title: SettingsStrings.audioOutput,
      children: [
        ...usbTiles,
        if (!usbOwnsMode)
          SettingsBlockTile(
            key: const ValueKey('audio.mode'),
            icon: Icons.graphic_eq_rounded,
            title: isMac
                ? '${SettingsStrings.outputMode} (Beta)'
                : SettingsStrings.outputMode,
            hint: output.mode == OutputModeDto.exclusive
                ? exclusiveHint
                : output.exclusiveSupported
                ? '${SettingsStrings.modeSharedHint}\n$exclusiveHint'
                : '${SettingsStrings.modeSharedHint}\n${SettingsStrings.exclusiveUnsupported}',
            child: LekisSegmentedControl<OutputModeDto>(
              segments: [
                LekisSegmentItem(
                  value: OutputModeDto.shared,
                  label: SettingsStrings.modeShared,
                  icon: Icons.speaker_group_outlined,
                ),
                LekisSegmentItem(
                  value: OutputModeDto.exclusive,
                  label: exclusiveLabel,
                  icon: Icons.graphic_eq,
                  enabled: output.exclusiveSupported,
                ),
              ],
              selected: output.mode,
              onSelected: (mode) =>
                  settingsGuard(context, () => notifier.setMode(mode)),
            ),
          ),
        SettingsBlockTile(
          key: const ValueKey('audio.replaygain'),
          icon: Icons.equalizer_rounded,
          title: SettingsStrings.replayGain,
          hint: SettingsStrings.replayGainHint,
          child: LekisSegmentedControl<ReplayGainMode>(
            segments: [
              LekisSegmentItem(value: ReplayGainMode.auto, label: rgAutoLabel),
              LekisSegmentItem(
                value: ReplayGainMode.track,
                label: SettingsStrings.rgTrack,
              ),
              LekisSegmentItem(
                value: ReplayGainMode.album,
                label: SettingsStrings.rgAlbum,
              ),
              LekisSegmentItem(
                value: ReplayGainMode.off,
                label: SettingsStrings.rgOff,
              ),
            ],
            selected: replayGain,
            onSelected: (mode) => settingsGuard(
              context,
              () => ref
                  .read(settingProvider(SettingKeys.replayGain).notifier)
                  .set(mode.storageValue),
            ),
          ),
        ),
        const _LoudnessScanTile(),
      ],
    );
  }
}

class _LoudnessScanTile extends StatefulWidget {
  const _LoudnessScanTile();

  @override
  State<_LoudnessScanTile> createState() => _LoudnessScanTileState();
}

class _LoudnessScanTileState extends State<_LoudnessScanTile> {
  bool _scanning = false;

  Future<void> _scan() async {
    if (_scanning) return;
    setState(() => _scanning = true);
    try {
      final report = await core.scanMissingLoudness(limit: 200);
      if (!mounted) return;
      showFeatureSnack(
        context,
        context.l10n.pick(
          'EBU R128 扫描完成：检查 ${report.scanned} 首 · 写入响度 ${report.updated} 首 · 跳过 ${report.failed} 首',
          'EBU R128 scan done: ${report.scanned} scanned · ${report.updated} updated · ${report.failed} skipped',
        ),
      );
    } catch (e) {
      if (mounted) showFeatureSnack(context, describeCoreError(e));
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return SettingsTile(
      key: const ValueKey('audio.scan-loudness'),
      icon: Icons.graphic_eq_outlined,
      title: l10n.pick('扫描本地曲目响度 (EBU R128)', 'Scan Local Loudness (EBU R128)'),
      subtitle: Text(
        _scanning
            ? l10n.pick('正在分析音频响度与真峰值…', 'Analyzing loudness & true peak…')
            : l10n.pick(
                '为缺少 ReplayGain 标签的本地曲目后台计算 EBU R128 响度，配合防削波限幅使用',
                'Compute EBU R128 loudness & peak for local tracks without ReplayGain tags',
              ),
      ),
      trailing: _scanning
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : null,
      chevron: !_scanning,
      onTap: _scanning ? null : _scan,
    );
  }
}

class _ServicesSection extends StatelessWidget {
  const _ServicesSection();

  @override
  Widget build(BuildContext context) => SettingsSection(
    title: SettingsStrings.servicesGroup,
    children: [
      const _EnrichProvidersTile(key: ValueKey('enrich.providers')),
      ScrobbleSettingsTile(),
      const _AiLyricsTranslationTile(key: ValueKey('lyrics.ai-translation')),
    ],
  );
}

class _EnrichProvidersTile extends StatelessWidget {
  const _EnrichProvidersTile({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return SettingsTile(
      icon: Icons.hub_outlined,
      title: l10n.pick('元数据与自定义 API 源', 'Metadata & Custom APIs'),
      subtitle: Text(
        l10n.pick(
          '管理专辑封面与歌词提供方优先级、配置 Discogs / Last.fm / fanart.tv / Musixmatch 或接入自己的 HTTP API',
          'Configure artwork & lyrics provider priority, official API keys, or custom HTTP APIs',
        ),
      ),
      chevron: true,
      onTap: () => Navigator.of(context).push(EnrichProvidersPage.route()),
    );
  }
}

class _AiLyricsTranslationTile extends ConsumerWidget {
  const _AiLyricsTranslationTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final enabled =
        ref.watch(settingProvider(SettingKeys.lyricsTranslatorEnabled)).value ==
        'true';
    final provider =
        ref
            .watch(settingProvider(SettingKeys.lyricsTranslatorProvider))
            .value ??
        'ollama';
    final backendLabel = switch (provider) {
      'hy_mt_local' => l10n.pick('本地 Hy-MT3 1.8B', 'Local Hy-MT3 1.8B'),
      'openai_compatible' => l10n.pick('OpenAI 兼容接口', 'OpenAI-Compatible API'),
      _ => l10n.pick('Ollama（本地）', 'Ollama (Local)'),
    };
    return SettingsTile(
      icon: Icons.smart_toy_outlined,
      title: l10n.pick('AI 歌词翻译', 'AI Lyrics Translation'),
      subtitle: Text(
        enabled
            ? l10n.pick('已开启 · $backendLabel', 'Enabled · $backendLabel')
            : l10n.pick(
                '已关闭 · 支持本地离线 Hy-MT3 1.8B、Ollama 或 OpenAI 兼容接口',
                'Off · Local Hy-MT3 1.8B, Ollama, or OpenAI-compatible API',
              ),
      ),
      chevron: true,
      onTap: () => Navigator.of(context).push(LyricsTranslationPage.route()),
    );
  }
}

/// 设置 › 插件：进入插件管理页的入口和默认社区目录开关。
/// 标题与页面标题相同，桌面详情里不会重复显示。
class _PluginsSection extends StatelessWidget {
  const _PluginsSection();

  @override
  Widget build(BuildContext context) => SettingsSection(
    title: SettingsStrings.plugins,
    children: const [
      PluginsSettingsTile(key: ValueKey('plugins.entry')),
      PluginBuiltinSourceTile(key: ValueKey('plugins.builtin-source')),
    ],
  );
}

/// 插件入口。放在这里方便单独测试列表摘要状态。
class PluginsSettingsTile extends ConsumerWidget {
  const PluginsSettingsTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plugins = ref.watch(pluginListProvider);
    final count = plugins.value?.length;
    final subtitle = plugins.hasError
        ? SettingsStrings.pluginLoadFailed
        : count == null
        ? SettingsStrings.unavailable
        : count == 0
        ? SettingsStrings.pluginsEmpty
        : SettingsStrings.pluginsInstalled(count);
    return SettingsTile(
      icon: Icons.extension_outlined,
      title: SettingsStrings.pluginsManage,
      subtitle: Text(subtitle),
      chevron: true,
      onTap: () => openPlugins(context),
    );
  }
}

class _StorageSection extends ConsumerWidget {
  const _StorageSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final quality =
        ref.watch(settingProvider(SettingKeys.offlineQuality)).value ??
        'original';
    final effective =
        const ['original', 'opus_128', 'opus_192', 'aac_256'].contains(quality)
        ? quality
        : 'original';
    return SettingsSection(
      title: SettingsStrings.storageSection,
      children: [
        const StorageSettingsTile(),
        SettingsDropdownTile<String>(
          key: const ValueKey('offline.quality'),
          icon: Icons.high_quality_outlined,
          title: l10n.pick('离线下载音质与转码', 'Offline Download Quality'),
          subtitle: l10n.pick(
            '媒体服务器支持服务器端按档位转码，桌面端安装 ffmpeg 时自动压缩离线文件以节省空间',
            'Transcode downloads on compatible media servers or locally via ffmpeg to save storage',
          ),
          value: effective,
          choices: [
            SettingsChoice(
              'original',
              l10n.pick('原画无损 (Original)', 'Original (Lossless)'),
            ),
            const SettingsChoice('opus_128', 'Opus 128 kbps'),
            const SettingsChoice('opus_192', 'Opus 192 kbps'),
            const SettingsChoice('aac_256', 'AAC 256 kbps'),
          ],
          onChanged: (v) => settingsGuard(
            context,
            () => ref
                .read(settingProvider(SettingKeys.offlineQuality).notifier)
                .set(v),
          ),
        ),
      ],
    );
  }
}

class _ShortcutsSection extends StatelessWidget {
  const _ShortcutsSection();

  Future<void> _showShortcuts(BuildContext context) async {
    final l10n = context.l10n;
    await showLekisPanel<void>(
      context,
      builder: (dialog) {
        final theme = Theme.of(dialog);
        Widget row(String keys, String label) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  keys,
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Expanded(child: Text(label)),
            ],
          ),
        );
        return LekisPanel(
          title: l10n.pick('播放快捷键', 'Playback Shortcuts'),
          body: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              row('Space', l10n.pick('播放 / 暂停', 'Play / pause')),
              row(
                'Ctrl/Cmd + ← / →',
                l10n.pick('上一首 / 下一首', 'Previous / next'),
              ),
              row(
                'Ctrl/Cmd + ↑ / ↓',
                l10n.pick('音量 +5% / -5%', 'Volume +5% / -5%'),
              ),
              row(
                'Shift + ← / →',
                l10n.pick('后退 / 前进 10 秒', 'Seek -10s / +10s'),
              ),
              row(
                'F11',
                l10n.pick('进入 / 退出独立全屏播放舞台', 'Toggle fullscreen stage'),
              ),
              row(
                'Media keys',
                l10n.pick('播放/暂停、上一首、下一首', 'Play/pause, previous, next'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialog).pop(),
              child: Text(l10n.pick('关闭', 'Close')),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final isMac = defaultTargetPlatform == TargetPlatform.macOS;
    return SettingsSection(
      title: isMac
          ? '${l10n.pick('键盘快捷键', 'Keyboard Shortcuts')} (Beta)'
          : l10n.pick('键盘快捷键', 'Keyboard Shortcuts'),
      children: [
        SettingsTile(
          icon: Icons.keyboard_outlined,
          title: l10n.pick('查看播放快捷键', 'View playback shortcuts'),
          subtitle: Text(
            isMac
                ? l10n.pick(
                    '空格播放/暂停，F11 全屏舞台；macOS 全局热键为 Beta 实验支持',
                    'Space to play/pause, F11 fullscreen stage; macOS global hotkeys are Beta',
                  )
                : l10n.pick(
                    '空格播放/暂停，Ctrl+方向键切换或调节音量，F11 独立全屏舞台',
                    'Space play/pause, Ctrl+arrows skip/volume, F11 fullscreen stage',
                  ),
          ),
          chevron: true,
          onTap: () => _showShortcuts(context),
        ),
      ],
    );
  }
}

class _DiagnosticsSection extends StatelessWidget {
  const _DiagnosticsSection();

  @override
  Widget build(BuildContext context) => SettingsSection(
    title: SettingsStrings.diagnostics,
    children: [
      SettingsTile(
        icon: Icons.receipt_long_outlined,
        title: SettingsStrings.diagnosticLogs,
        subtitle: Text(SettingsStrings.diagnosticLogsHint),
        chevron: true,
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const DiagnosticLogsPage()),
        ),
      ),
    ],
  );
}

// ---------------------------------------------------------------------------
// 关于
// ---------------------------------------------------------------------------

const String _kAuthorHandle = '@aoxzh';
const String _kAuthorUrl = 'https://x.com/aoxzh';
const String _kRepoUrl = 'https://github.com/aoxzh/lekis-music';

class _AboutSection extends ConsumerStatefulWidget {
  const _AboutSection();

  @override
  ConsumerState<_AboutSection> createState() => _AboutSectionState();
}

class _AboutSectionState extends ConsumerState<_AboutSection> {
  Future<void> _openLink(BuildContext context, String url) async {
    final launched = await openExternalUrl(url);
    if (!launched) {
      await Clipboard.setData(ClipboardData(text: url));
      if (context.mounted) {
        showFeatureSnack(context, SettingsStrings.linkCopiedFallback);
      }
    }
  }

  Future<void> _handleUpdateTileTap() async {
    final current = ref.read(appUpdaterProvider);
    if (current.phase == AppUpdaterPhase.available ||
        current.phase == AppUpdaterPhase.downloading ||
        current.phase == AppUpdaterPhase.ready) {
      await _showUpdateDialog();
      return;
    }

    final result = await ref
        .read(appUpdaterProvider.notifier)
        .checkForUpdates();
    if (!mounted || result == null) return;

    switch (result) {
      case AppUpdateUpToDate(:final currentVersion):
        showFeatureSnack(context, SettingsStrings.upToDate(currentVersion));
      case AppUpdateError():
        showFeatureSnack(context, SettingsStrings.updateCheckFailed);
      case AppUpdateAvailable():
        await _showUpdateDialog();
    }
  }

  Future<void> _showUpdateDialog() async {
    // The manual dialog replaces the proactive prompt for this session.
    ref.read(appUpdaterProvider.notifier).clearPromptPending();
    await showLekisPanel<void>(
      context,
      builder: (dialogContext) =>
          AppUpdateDialog(onOpenLink: (url) => _openLink(context, url)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final info = ref.watch(aboutInfoProvider);
    final deviceId = info.deviceId;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final appName = L10n.tr('月兔音乐', 'Lekis Music');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            LekisSpacing.lg,
            LekisSpacing.sm,
            LekisSpacing.lg,
            LekisSpacing.lg,
          ),
          child: Container(
            padding: const EdgeInsets.all(LekisSpacing.lg),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHigh.withValues(alpha: 0.72),
              borderRadius: BorderRadius.circular(LekisRadius.lg),
              border: Border.all(
                color: scheme.outlineVariant.withValues(alpha: 0.55),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: Image.asset(
                        'assets/brand/mark.png',
                        width: 52,
                        height: 52,
                        fit: BoxFit.cover,
                      ),
                    ),
                    const SizedBox(width: LekisSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            appName,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'v$kLekisAppVersion · MPL-2.0',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: LekisSpacing.md),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            SettingsStrings.nameOriginTitle,
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: scheme.primary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            SettingsStrings.nameOriginBody,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                              height: 1.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: LekisSpacing.md),
                    const LekisMascot(
                      key: ValueKey('about.mascot'),
                      pose: LekisMascotPose.standing,
                      size: 96,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        SettingsSection(
          title: SettingsStrings.about,
          children: [
            _buildUpdateTile(ref.watch(appUpdaterProvider), scheme),
            SettingsTile(
              icon: Icons.person_outline_rounded,
              title: SettingsStrings.author,
              subtitle: const Text('$_kAuthorHandle · $_kAuthorUrl'),
              trailing: const Icon(Icons.open_in_new_rounded, size: 18),
              onTap: () => _openLink(context, _kAuthorUrl),
            ),
            SettingsTile(
              icon: Icons.bug_report_outlined,
              title: SettingsStrings.reportBug,
              subtitle: Text(SettingsStrings.reportBugHint),
              chevron: true,
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const ReportProblemPage(),
                ),
              ),
            ),
            SettingsTile(
              icon: Icons.code_rounded,
              title: SettingsStrings.githubRepo,
              subtitle: const Text('github.com/aoxzh/lekis-music'),
              trailing: const Icon(Icons.open_in_new_rounded, size: 18),
              onTap: () => _openLink(context, _kRepoUrl),
            ),
            SettingsTile(
              icon: Icons.tag_rounded,
              title: SettingsStrings.appVersion,
              trailing: const Text(kLekisAppVersion),
            ),
            SettingsTile(
              icon: Icons.memory_outlined,
              title: SettingsStrings.coreVersion,
              trailing: Text(info.coreVersion ?? SettingsStrings.unavailable),
            ),
            SettingsTile(
              icon: Icons.gavel_outlined,
              title: SettingsStrings.license,
              trailing: const Text('MPL-2.0'),
            ),
            SettingsTile(
              icon: Icons.fingerprint_rounded,
              title: SettingsStrings.deviceId,
              subtitle: SelectableText(deviceId ?? SettingsStrings.unavailable),
              trailing: deviceId == null
                  ? null
                  : IconButton(
                      tooltip: SettingsStrings.copy,
                      icon: const Icon(Icons.copy_outlined),
                      onPressed: () async {
                        await Clipboard.setData(ClipboardData(text: deviceId));
                        if (context.mounted) {
                          showFeatureSnack(context, SettingsStrings.copied);
                        }
                      },
                    ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildUpdateTile(AppUpdaterState update, ColorScheme scheme) {
    final busy =
        update.phase == AppUpdaterPhase.checking ||
        update.phase == AppUpdaterPhase.restarting;
    final subtitle = switch (update.phase) {
      AppUpdaterPhase.checking => SettingsStrings.checkingUpdates,
      AppUpdaterPhase.available when update.info != null =>
        SettingsStrings.updateAvailableSubtitle(update.info!.version),
      AppUpdaterPhase.downloading => formatUpdateProgressLine(update.progress),
      AppUpdaterPhase.ready when update.info != null =>
        SettingsStrings.updateReadySubtitle(update.info!.version),
      AppUpdaterPhase.restarting => SettingsStrings.restartingToUpdate,
      _ => SettingsStrings.checkUpdatesHint,
    };

    Widget trailing;
    if (busy) {
      trailing = const SizedBox(
        width: 18,
        height: 18,
        child: CircularProgressIndicator(strokeWidth: 2),
      );
    } else if (update.phase == AppUpdaterPhase.downloading) {
      trailing = SizedBox(
        width: 18,
        height: 18,
        child: CircularProgressIndicator(
          strokeWidth: 2,
          value: update.progress?.fraction,
        ),
      );
    } else if (update.phase == AppUpdaterPhase.ready ||
        update.phase == AppUpdaterPhase.available) {
      trailing = Icon(
        update.phase == AppUpdaterPhase.ready
            ? Icons.restart_alt_rounded
            : Icons.download_rounded,
        size: 20,
        color: scheme.primary,
      );
    } else {
      trailing = const Icon(Icons.chevron_right_rounded, size: 20);
    }

    return SettingsTile(
      icon: Icons.system_update_outlined,
      title: SettingsStrings.checkUpdates,
      subtitle: Text(subtitle),
      trailing: trailing,
      onTap: busy ? null : _handleUpdateTileTap,
    );
  }
}
