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
        ? '${SettingsStrings.modeExclusiveHint}${context.l10n.pick('（macOS CoreAudio 自动切换采样率当前为 Beta 实验特性）', ' (macOS CoreAudio auto sample-rate switching is currently Beta)', zhTw: '（macOS CoreAudio 自動切換取樣率目前為 Beta 實驗特性）', ja: '（macOS CoreAudio の自動サンプルレート切替は現在ベータ機能です）')}'
        : SettingsStrings.modeExclusiveHint;
    final rgAutoLabel = context.l10n.pick(
      '智能 (Auto)',
      'Auto',
      zhTw: '智慧 (Auto)',
      ja: '自動 (Auto)',
    );
    final desktop = UiProfile.current.desktopSettings;
    final modeTitle = isMac
        ? '${SettingsStrings.outputMode} (Beta)'
        : SettingsStrings.outputMode;
    void setRg(ReplayGainMode m) => settingsGuard(
      context,
      () => ref
          .read(settingProvider(SettingKeys.replayGain).notifier)
          .set(m.storageValue),
    );
    return SettingsSection(
      title: SettingsStrings.audioOutput,
      children: [
        ...usbTiles,
        if (!usbOwnsMode)
          desktop
              ? SettingsDropdownTile<OutputModeDto>(
                  key: const ValueKey('audio.mode'),
                  icon: Icons.graphic_eq_rounded,
                  title: modeTitle,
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
                )
              : SettingsBlockTile(
                  key: const ValueKey('audio.mode'),
                  icon: Icons.graphic_eq_rounded,
                  title: modeTitle,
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
                    onSelected: (m) =>
                        settingsGuard(context, () => notifier.setMode(m)),
                  ),
                ),
        desktop
            ? SettingsDropdownTile<ReplayGainMode>(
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
                onChanged: setRg,
              )
            : SettingsBlockTile(
                key: const ValueKey('audio.replaygain'),
                icon: Icons.equalizer_rounded,
                title: SettingsStrings.replayGain,
                hint: SettingsStrings.replayGainHint,
                child: LekisSegmentedControl<ReplayGainMode>(
                  segments: [
                    LekisSegmentItem(
                      value: ReplayGainMode.auto,
                      label: rgAutoLabel,
                    ),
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
                  onSelected: setRg,
                ),
              ),
        const _LoudnessScanTile(),
        const AudiophileDspTiles(),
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
          zhTw:
              'EBU R128 掃描完成：檢查 ${report.scanned} 首 · 寫入響度 ${report.updated} 首 · 略過 ${report.failed} 首',
          ja: 'EBU R128 解析完了：確認 ${report.scanned} 曲・更新 ${report.updated} 曲・スキップ ${report.failed} 曲',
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
      title: l10n.pick(
        '扫描本地曲目响度 (EBU R128)',
        'Scan Local Loudness (EBU R128)',
        zhTw: '掃描本機曲目響度 (EBU R128)',
        ja: 'ローカル曲ラウドネス解析 (EBU R128)',
      ),
      subtitle: Text(
        _scanning
            ? l10n.pick(
                '正在分析音频响度与真峰值…',
                'Analyzing loudness & true peak…',
                zhTw: '正在分析音訊響度與真實峰值…',
                ja: 'ラウドネスとトゥルーピークを解析中…',
              )
            : l10n.pick(
                '为缺少 ReplayGain 标签的本地曲目后台计算 EBU R128 响度，配合防削波限幅使用',
                'Compute EBU R128 loudness & peak for local tracks without ReplayGain tags',
                zhTw: '為缺少 ReplayGain 標籤的本機曲目背景計算 EBU R128 響度，配合防削波限幅使用',
                ja: 'ReplayGain タグ未設定のローカル曲に EBU R128 ラウドネスを算出しクリップ防止に活用',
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
      title: l10n.pick(
        '元数据与自定义 API 源',
        'Metadata & Custom APIs',
        zhTw: '中繼資料與自訂 API 來源',
        ja: 'メタデータとカスタム API',
      ),
      subtitle: Text(
        l10n.pick(
          '管理专辑封面与歌词提供方优先级、配置 Discogs / Last.fm / fanart.tv / Musixmatch 或接入自己的 HTTP API',
          'Configure artwork & lyrics provider priority, official API keys, or custom HTTP APIs',
          zhTw: '管理專輯封面與歌詞提供方優先順序、設定 Discogs / Last.fm / fanart.tv / Musixmatch 或接入自有 HTTP API',
          ja: 'アートワーク・歌詞プロバイダーの優先順や公式 API キー、カスタム HTTP API を設定',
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
      'hy_mt_local' => l10n.pick(
        '本地 Hy-MT3 1.8B',
        'Local Hy-MT3 1.8B',
        zhTw: '本機 Hy-MT3 1.8B',
        ja: 'ローカル Hy-MT3 1.8B',
      ),
      'openai_compatible' => l10n.pick(
        'OpenAI 兼容接口',
        'OpenAI-Compatible API',
        zhTw: 'OpenAI 相容介面',
        ja: 'OpenAI 互換 API',
      ),
      _ => l10n.pick(
        'Ollama（本地）',
        'Ollama (Local)',
        zhTw: 'Ollama（本機）',
        ja: 'Ollama（ローカル）',
      ),
    };
    return SettingsTile(
      icon: Icons.smart_toy_outlined,
      title: l10n.pick(
        'AI 歌词翻译',
        'AI Lyrics Translation',
        zhTw: 'AI 歌詞翻譯',
        ja: 'AI 歌詞翻訳',
      ),
      subtitle: Text(
        enabled
            ? l10n.pick(
                '已开启 · $backendLabel',
                'Enabled · $backendLabel',
                zhTw: '已開啟 · $backendLabel',
                ja: '有効 · $backendLabel',
              )
            : l10n.pick(
                '已关闭 · 支持本地离线 Hy-MT3 1.8B、Ollama 或 OpenAI 兼容接口',
                'Off · Local Hy-MT3 1.8B, Ollama, or OpenAI-compatible API',
                zhTw: '已關閉 · 支援本機離線 Hy-MT3 1.8B、Ollama 或 OpenAI 相容介面',
                ja: 'オフ · ローカル Hy-MT3 1.8B・Ollama・OpenAI 互換 API に対応',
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
      if (!kStoreEdition)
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
          title: l10n.pick(
            '离线下载音质与转码',
            'Offline Download Quality',
            zhTw: '離線下載音質與轉碼',
            ja: 'オフライン保存の音質と変換',
          ),
          subtitle: l10n.pick(
            '媒体服务器支持服务器端按档位转码，桌面端安装 ffmpeg 时自动压缩离线文件以节省空间',
            'Transcode downloads on compatible media servers or locally via ffmpeg to save storage',
            zhTw: '媒體伺服器支援伺服端按檔位轉碼，桌面端安裝 ffmpeg 時自動壓縮離線檔案以節省空間',
            ja: '対応サーバー側またはローカル ffmpeg で変換し、オフライン保存容量を節約します',
          ),
          value: effective,
          choices: [
            SettingsChoice(
              'original',
              l10n.pick(
                '原画无损 (Original)',
                'Original (Lossless)',
                zhTw: '原始無損 (Original)',
                ja: 'オリジナル（ロスレス）',
              ),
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

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final isMac = defaultTargetPlatform == TargetPlatform.macOS;
    return SettingsSection(
      title: l10n.pick(
        '键盘快捷键',
        'Keyboard Shortcuts',
        zhTw: '鍵盤快速鍵',
        ja: 'キーボードショートカット',
      ),
      children: [
        SettingsTile(
          key: const ValueKey('desktop-keyboard-shortcuts'),
          icon: Icons.keyboard_outlined,
          title: l10n.pick(
            '查看快捷键与快捷命令',
            'Keyboard Shortcuts & Command Palette',
            zhTw: '檢視快速鍵與快捷命令',
            ja: 'ショートカットとコマンドパレット',
          ),
          subtitle: Text(
            isMac
                ? l10n.pick(
                    '按 ⌘+K 快速搜歌或执行命令，F11 独立全屏舞台',
                    'Press ⌘+K for quick actions, F11 for fullscreen stage',
                    zhTw: '按 ⌘+K 快速搜歌或執行命令，F11 獨立全螢幕舞台',
                    ja: '⌘+K でクイック検索・操作、F11 で全画面ステージ',
                  )
                : l10n.pick(
                    '按 Ctrl+K 快速搜歌或执行命令，F11 独立全屏舞台',
                    'Press Ctrl+K for quick actions, F11 for fullscreen stage',
                    zhTw: '按 Ctrl+K 快速搜歌或執行命令，F11 獨立全螢幕舞台',
                    ja: 'Ctrl+K でクイック検索・操作、F11 で全画面ステージ',
                  ),
          ),
          chevron: true,
          onTap: () => showKeyboardShortcutsDialog(context),
        ),
        SettingsTile(
          key: const ValueKey('desktop-keyboard-shortcuts-customize'),
          icon: Icons.tune_rounded,
          title: l10n.pick(
            '自定义应用内与全局快捷键',
            'Customize In-App & Global Shortcuts',
            zhTw: '自訂應用程式內與全域快速鍵',
            ja: 'アプリ内・グローバルショートカット設定',
          ),
          subtitle: Text(
            l10n.pick(
              '录制按键组合、冲突检测并随时恢复默认（Windows / macOS / Linux）',
              'Record key combinations with conflict detection and quick reset (Windows / macOS / Linux)',
              zhTw: '錄製按鍵組合、衝突偵測並隨時還原預設（Windows / macOS / Linux）',
              ja: 'キー割り当ての記録、競合チェック、初期化に対応（Windows / macOS / Linux）',
            ),
          ),
          chevron: true,
          onTap: () => showShortcutsEditorDialog(context),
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
    final appName = L10n.tr('月兔音乐', 'Lekis Music', zhTw: '月兔音樂', ja: 'Lekis Music');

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
    final trailing = switch (update.phase) {
      AppUpdaterPhase.checking ||
      AppUpdaterPhase.restarting => const SizedBox.square(
        dimension: 18,
        child: CircularProgressIndicator(strokeWidth: 2),
      ),
      AppUpdaterPhase.downloading => SizedBox.square(
        dimension: 18,
        child: CircularProgressIndicator(
          strokeWidth: 2,
          value: update.progress?.fraction,
        ),
      ),
      AppUpdaterPhase.ready => Icon(
        Icons.restart_alt_rounded,
        size: 20,
        color: scheme.primary,
      ),
      AppUpdaterPhase.available => Icon(
        Icons.download_rounded,
        size: 20,
        color: scheme.primary,
      ),
      _ => const Icon(Icons.chevron_right_rounded, size: 20),
    };
    return SettingsTile(
      icon: Icons.system_update_outlined,
      title: SettingsStrings.checkUpdates,
      subtitle: Text(subtitle),
      trailing: trailing,
      onTap: busy ? null : _handleUpdateTileTap,
    );
  }
}
