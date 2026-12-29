part of '../settings_categories.dart';

// ---------------------------------------------------------------------------
// 外观
// ---------------------------------------------------------------------------

class _AppearanceSection extends ConsumerWidget {
  const _AppearanceSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final pref = ref.watch(themePreferenceProvider);
    final localePref = ref.watch(appLocaleProvider);
    final npStyle = ref.watch(nowPlayingStyleProvider);
    final walkmanKeySounds = ref.watch(walkmanKeySoundsProvider);
    final walkmanHaptics = ref.watch(walkmanHapticsProvider);
    final navBarPosition = ref.watch(navBarPositionProvider);
    final rememberLastView = ref.watch(rememberLastViewProvider);
    final listDensity = ref.watch(listDensityProvider);
    final accent = ref.watch(accentProvider);
    final profile = UiProfile.current;
    void setTheme(ThemePreference p) =>
        settingsGuard(context, () => setThemePreference(ref, p));
    void setLocale(AppLocalePreference p) => settingsGuard(
      context,
      () => ref.read(appLocaleProvider.notifier).set(p),
    );
    void setNowPlayingStyle(NowPlayingStyle s) => settingsGuard(
      context,
      () => ref.read(nowPlayingStyleProvider.notifier).set(s),
    );
    void setListDensity(ListDensity d) => settingsGuard(
      context,
      () => ref.read(listDensityProvider.notifier).set(d),
    );
    return SettingsSection(
      title: l10n.appearance,
      children: [
        if (profile.desktopSettings) ...[
          SettingsDropdownTile<ThemePreference>(
            key: ValueKey('settings-theme'),
            icon: Icons.palette_outlined,
            title: SettingsStrings.theme,
            value: pref,
            choices: [
              SettingsChoice(
                ThemePreference.system,
                SettingsStrings.themeSystem,
              ),
              SettingsChoice(ThemePreference.light, SettingsStrings.themeLight),
              SettingsChoice(ThemePreference.dark, SettingsStrings.themeDark),
              SettingsChoice(
                ThemePreference.oledBlack,
                SettingsStrings.themeOled,
              ),
            ],
            onChanged: setTheme,
          ),
          SettingsDropdownTile<AppLocalePreference>(
            key: const ValueKey('settings-locale'),
            icon: Icons.language_rounded,
            title: l10n.language,
            subtitle: l10n.languageHint,
            value: localePref,
            choices: [
              SettingsChoice(AppLocalePreference.system, l10n.languageSystem),
              SettingsChoice(AppLocalePreference.zh, l10n.languageZh),
              SettingsChoice(AppLocalePreference.zhTw, l10n.languageZhTw),
              SettingsChoice(AppLocalePreference.en, l10n.languageEn),
              SettingsChoice(AppLocalePreference.ja, l10n.languageJa),
            ],
            onChanged: setLocale,
          ),
          SettingsDropdownTile<NowPlayingStyle>(
            key: const ValueKey('settings-now-playing-style'),
            icon: Icons.album_outlined,
            title: l10n.nowPlayingStyle,
            subtitle: l10n.nowPlayingStyleHint,
            value: npStyle,
            choices: [
              SettingsChoice(NowPlayingStyle.cover, l10n.styleCover),
              SettingsChoice(NowPlayingStyle.cassette, l10n.styleCassette),
              SettingsChoice(NowPlayingStyle.walkman, l10n.styleWalkman),
              SettingsChoice(NowPlayingStyle.cdPlayer, l10n.styleCdPlayer),
            ],
            onChanged: setNowPlayingStyle,
          ),
          SettingsDropdownTile<ListDensity>(
            key: const ValueKey('settings-list-density'),
            icon: Icons.view_agenda_outlined,
            title: l10n.arb.settingsListDensity,
            subtitle: l10n.arb.settingsListDensityHint,
            value: listDensity,
            choices: [
              SettingsChoice(
                ListDensity.comfortable,
                l10n.arb.settingsListDensityComfortable,
              ),
              SettingsChoice(
                ListDensity.compact,
                l10n.arb.settingsListDensityCompact,
              ),
            ],
            onChanged: setListDensity,
          ),
        ] else ...[
          SettingsBlockTile(
            icon: Icons.palette_outlined,
            title: SettingsStrings.theme,
            hint: SettingsStrings.themeOledHint,
            child: LekisSegmentedControl<ThemePreference>(
              segments: [
                LekisSegmentItem(
                  value: ThemePreference.system,
                  label: SettingsStrings.themeSystem,
                ),
                LekisSegmentItem(
                  value: ThemePreference.light,
                  label: SettingsStrings.themeLight,
                ),
                LekisSegmentItem(
                  value: ThemePreference.dark,
                  label: SettingsStrings.themeDark,
                ),
                LekisSegmentItem(
                  value: ThemePreference.oledBlack,
                  label: SettingsStrings.themeOled,
                ),
              ],
              selected: pref,
              onSelected: setTheme,
            ),
          ),
          SettingsBlockTile(
            key: const ValueKey('settings-locale'),
            icon: Icons.language_rounded,
            title: l10n.language,
            hint: l10n.languageHint,
            child: Wrap(
              spacing: LekisSpacing.sm,
              runSpacing: LekisSpacing.xs,
              children: [
                for (final (prefValue, label) in [
                  (AppLocalePreference.system, l10n.languageSystem),
                  (AppLocalePreference.zh, l10n.languageZh),
                  (AppLocalePreference.zhTw, l10n.languageZhTw),
                  (AppLocalePreference.en, l10n.languageEn),
                  (AppLocalePreference.ja, l10n.languageJa),
                ])
                  LekisChoiceChip(
                    label: label,
                    selected: localePref == prefValue,
                    onSelected: (_) => setLocale(prefValue),
                  ),
              ],
            ),
          ),
          SettingsBlockTile(
            key: const ValueKey('settings-now-playing-style'),
            icon: Icons.album_outlined,
            title: l10n.nowPlayingStyle,
            hint: l10n.nowPlayingStyleHint,
            child: Wrap(
              spacing: LekisSpacing.sm,
              runSpacing: LekisSpacing.xs,
              children: [
                for (final (styleValue, label) in [
                  (NowPlayingStyle.cover, l10n.styleCover),
                  (NowPlayingStyle.cassette, l10n.styleCassette),
                  (NowPlayingStyle.walkman, l10n.styleWalkman),
                  (NowPlayingStyle.cdPlayer, l10n.styleCdPlayer),
                ])
                  LekisChoiceChip(
                    label: label,
                    selected: npStyle == styleValue,
                    onSelected: (_) => setNowPlayingStyle(styleValue),
                  ),
              ],
            ),
          ),
          SettingsBlockTile(
            key: const ValueKey('settings-list-density'),
            icon: Icons.view_agenda_outlined,
            title: l10n.arb.settingsListDensity,
            hint: l10n.arb.settingsListDensityHint,
            child: LekisSegmentedControl<ListDensity>(
              segments: [
                LekisSegmentItem(
                  value: ListDensity.comfortable,
                  label: l10n.arb.settingsListDensityComfortable,
                ),
                LekisSegmentItem(
                  value: ListDensity.compact,
                  label: l10n.arb.settingsListDensityCompact,
                ),
              ],
              selected: listDensity,
              onSelected: setListDensity,
            ),
          ),
        ],
        const _FontScaleTile(),
        if (npStyle.isFullDeck) ...[
          SettingsSwitchTile(
            key: const ValueKey('settings-walkman-key-sounds'),
            icon: Icons.touch_app_outlined,
            title: l10n.walkmanKeySounds,
            subtitle: l10n.walkmanKeySoundsHint,
            value: walkmanKeySounds,
            onChanged: (on) => settingsGuard(
              context,
              () => ref.read(walkmanKeySoundsProvider.notifier).set(on),
            ),
          ),
          SettingsSwitchTile(
            key: const ValueKey('settings-walkman-haptics'),
            icon: Icons.vibration_rounded,
            title: l10n.walkmanHaptics,
            subtitle: l10n.walkmanHapticsHint,
            value: walkmanHaptics,
            onChanged: (on) => settingsGuard(
              context,
              () => ref.read(walkmanHapticsProvider.notifier).set(on),
            ),
          ),
        ],
        SettingsBlockTile(
          key: const ValueKey('settings-accent'),
          icon: Icons.color_lens_outlined,
          title: SettingsStrings.accentColor,
          hint: SettingsStrings.accentColorHint,
          child: Wrap(
            spacing: LekisSpacing.sm,
            runSpacing: LekisSpacing.xs,
            children: [
              for (final option in LekisAccent.values)
                LekisChoiceChip(
                  key: ValueKey('settings-accent-${option.id}'),
                  avatar: CircleAvatar(
                    backgroundColor: option.colorFor(
                      Theme.of(context).brightness,
                    ),
                    radius: 8,
                  ),
                  label: _accentLabel(l10n, option),
                  selected: accent == option,
                  onSelected: (_) => settingsGuard(
                    context,
                    () => setAccentPreference(ref, option),
                  ),
                ),
            ],
          ),
        ),
        SettingsSwitchTile(
          key: const ValueKey('settings-remember-last-view'),
          icon: Icons.history_rounded,
          title: l10n.arb.settingsRememberLastView,
          subtitle: l10n.arb.settingsRememberLastViewHint,
          value: rememberLastView,
          onChanged: (on) => settingsGuard(
            context,
            () => ref.read(rememberLastViewProvider.notifier).set(on),
          ),
        ),
        // Mobile keeps the bottom / left / right floating navigation bar choice.
        if (profile.isMobile)
          SettingsBlockTile(
            key: const ValueKey('settings-nav-bar-position'),
            icon: Icons.view_quilt_outlined,
            title: SettingsStrings.navBarPosition,
            hint: SettingsStrings.navBarPositionHint,
            child: LekisSegmentedControl<NavBarPosition>(
              segments: [
                LekisSegmentItem(
                  value: NavBarPosition.bottom,
                  label: SettingsStrings.navBarBottom,
                  icon: Icons.border_bottom_rounded,
                ),
                LekisSegmentItem(
                  value: NavBarPosition.left,
                  label: SettingsStrings.navBarLeft,
                  icon: Icons.align_horizontal_left_rounded,
                ),
                LekisSegmentItem(
                  value: NavBarPosition.right,
                  label: SettingsStrings.navBarRight,
                  icon: Icons.align_horizontal_right_rounded,
                ),
              ],
              selected: navBarPosition,
              onSelected: (pos) => settingsGuard(
                context,
                () => ref.read(navBarPositionProvider.notifier).set(pos),
              ),
            ),
          ),
        if (defaultTargetPlatform == TargetPlatform.android && !kIsWeb)
          const HomeWidgetSettingsTile(key: ValueKey('settings-home-widget')),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// 歌词（样式选择器归正在播放模块所有，这里原样使用）
// ---------------------------------------------------------------------------

String _accentLabel(L10n l10n, LekisAccent accent) => switch (accent) {
  LekisAccent.moonrise => l10n.arb.settingsMoonrise,
  LekisAccent.ocean => l10n.arb.settingsOcean,
  LekisAccent.forest => l10n.arb.settingsForest,
  LekisAccent.rose => l10n.arb.settingsRose,
  LekisAccent.amber => l10n.arb.settingsAmber,
};

class _FontScaleTile extends ConsumerStatefulWidget {
  const _FontScaleTile();

  @override
  ConsumerState<_FontScaleTile> createState() => _FontScaleTileState();
}

class _FontScaleTileState extends ConsumerState<_FontScaleTile> {
  double? _draft;
  bool _dragging = false;

  void _commit(double next) {
    final normalized = normalizeFontScale(next);
    setState(() {
      _draft = null;
      _dragging = false;
    });
    settingsGuard(
      context,
      () => ref.read(fontScaleProvider.notifier).set(normalized),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = context.lekisColors;
    final savedScale = ref.watch(fontScaleProvider);
    final effectiveScale = normalizeFontScale(_draft ?? savedScale);
    final isCustom = (effectiveScale - kFontScaleDefault).abs() >= 0.001;

    final currentScaler = MediaQuery.textScalerOf(context);
    final currentFactor = currentScaler.scale(1.0);
    final baseSystemFactor = savedScale > 0
        ? currentFactor / savedScale
        : currentFactor;
    final previewScaler = composeFontTextScaler(
      TextScaler.linear(baseSystemFactor),
      effectiveScale,
    );

    const tickStyle = TextStyle(fontFeatures: [FontFeature.tabularFigures()]);

    return SettingsBlockTile(
      key: const ValueKey('settings-font-scale'),
      icon: Icons.text_fields_rounded,
      title: l10n.arb.settingsFontScale,
      hint: l10n.arb.settingsFontScaleHint,
      trailing: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.25,
        child: Text(
          formatFontScalePercent(effectiveScale),
          key: const ValueKey('settings-font-scale-value'),
          style: theme.textTheme.labelLarge?.copyWith(
            color: isCustom ? colors.accent : colors.onSurfaceVariant,
            fontWeight: FontWeight.w600,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 4,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 18),
            ),
            child: Slider(
              key: const ValueKey('settings-font-scale-slider'),
              value: effectiveScale,
              min: kFontScaleMin,
              max: kFontScaleMax,
              divisions: ((kFontScaleMax - kFontScaleMin) / kFontScaleStep)
                  .round(),
              label: formatFontScalePercent(effectiveScale),
              onChangeStart: (v) {
                setState(() {
                  _dragging = true;
                  _draft = normalizeFontScale(v);
                });
              },
              onChanged: (v) {
                final next = normalizeFontScale(v);
                if (_dragging) {
                  setState(() => _draft = next);
                } else {
                  _commit(next);
                }
              },
              onChangeEnd: _commit,
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: LekisSpacing.xs),
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.25,
              child: DefaultTextStyle.merge(
                style: theme.textTheme.labelSmall
                    ?.merge(tickStyle)
                    .copyWith(color: colors.onSurfaceVariant),
                child: const Stack(
                  alignment: AlignmentDirectional.centerStart,
                  children: [
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(
                        '70%',
                        key: ValueKey('settings-font-scale-tick-min'),
                      ),
                    ),
                    Align(
                      alignment: AlignmentDirectional(
                        ((kFontScaleDefault - kFontScaleMin) /
                                    (kFontScaleMax - kFontScaleMin)) *
                                2 -
                            1,
                        0,
                      ),
                      child: Text(
                        '100%',
                        key: ValueKey('settings-font-scale-tick-default'),
                      ),
                    ),
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: Text(
                        '200%',
                        key: ValueKey('settings-font-scale-tick-max'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: LekisSpacing.sm),
          DecoratedBox(
            decoration: settingsPanelDecoration(context),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: LekisSpacing.md,
                vertical: LekisSpacing.sm,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: MediaQuery(
                      data: MediaQuery.of(context)
                          .copyWith(textScaler: previewScaler),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            l10n.arb.settingsFontScalePreviewTitle,
                            key: const ValueKey(
                              'settings-font-scale-preview-title',
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: LekisSpacing.xxs),
                          Text(
                            l10n.arb.settingsFontScalePreviewSubtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (isCustom) ...[
                    const SizedBox(width: LekisSpacing.sm),
                    MediaQuery.withClampedTextScaling(
                      maxScaleFactor: 1.25,
                      child: TextButton(
                        key: const ValueKey('settings-font-scale-reset'),
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(
                            horizontal: LekisSpacing.sm,
                          ),
                          minimumSize: const Size(0, 32),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onPressed: () => _commit(kFontScaleDefault),
                        child: Text(l10n.arb.settingsFontScaleReset),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LyricsSection extends ConsumerWidget {
  const _LyricsSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lyricsStyle = ref.watch(lyricsStyleProvider);
    final sparks = ref.watch(lyricsSparksProvider);
    final ruby = ref.watch(lyricsRubyProvider);
    final fontScale = ref.watch(settingProvider(SettingKeys.lyricsFontScale));
    final translation = ref.watch(
      settingProvider(SettingKeys.lyricsTranslation),
    );
    final dialButton = ref.watch(settingProvider(SettingKeys.lyricsDialButton));
    final sourceBadge = ref.watch(
      settingProvider(SettingKeys.lyricsSourceBadge),
    );
    final singButton = ref.watch(settingProvider(SettingKeys.lyricsSingButton));
    final shareButton = ref.watch(
      settingProvider(SettingKeys.lyricsShareButton),
    );
    final offsetBar = ref.watch(settingProvider(SettingKeys.lyricsOffsetBar));
    final scale =
        fontScale.value == '0.85' ||
            fontScale.value == '1.15' ||
            fontScale.value == '1.3'
        ? fontScale.value!
        : '1';
    void setStyle(LyricsStyle next) => settingsGuard(
      context,
      () => ref
          .read(settingProvider(SettingKeys.lyricsStage).notifier)
          .set(next.storageValue),
    );
    void setRuby(LyricsRubyMode next) => settingsGuard(
      context,
      () => ref
          .read(settingProvider(SettingKeys.lyricsRuby).notifier)
          .set(next.storageValue),
    );
    return SettingsSection(
      title: SettingsStrings.lyrics,
      children: [
        const LyricsPresetTile(key: ValueKey('lyrics.presets')),
        if (UiProfile.current.desktopSettings)
          SettingsDropdownTile<LyricsStyle>(
            key: const ValueKey('lyrics.style'),
            icon: Icons.lyrics_outlined,
            title: SettingsStrings.lyricsStage,
            subtitle: SettingsStrings.lyricsStageHint,
            value: lyricsStyle,
            choices: [
              for (final style in LyricsStyle.values)
                SettingsChoice(style, style.label),
            ],
            onChanged: setStyle,
          )
        else
          SettingsBlockTile(
            key: const ValueKey('lyrics.style'),
            icon: Icons.lyrics_outlined,
            title: SettingsStrings.lyricsStage,
            hint: SettingsStrings.lyricsStageHint,
            child: LyricsStyleSelector(
              selected: lyricsStyle,
              onChanged: setStyle,
            ),
          ),
        SettingsDropdownTile<String>(
          key: const ValueKey('settings-lyrics-font-size'),
          icon: Icons.format_size_rounded,
          title: SettingsStrings.lyricsFontSize,
          subtitle: SettingsStrings.lyricsFontSizeHint,
          value: scale,
          choices: [
            SettingsChoice('0.85', SettingsStrings.lyricsFontSmall),
            SettingsChoice('1', SettingsStrings.lyricsFontNormal),
            SettingsChoice('1.15', SettingsStrings.lyricsFontLarge),
            SettingsChoice('1.3', SettingsStrings.lyricsFontXLarge),
          ],
          onChanged: (value) => settingsGuard(
            context,
            () => ref
                .read(settingProvider(SettingKeys.lyricsFontScale).notifier)
                .set(value),
          ),
        ),
        SettingsSwitchTile(
          key: const ValueKey('lyrics.translation'),
          icon: Icons.translate_rounded,
          title: SettingsStrings.lyricsTranslation,
          subtitle: SettingsStrings.lyricsTranslationHint,
          value: translation.value != 'false',
          onChanged: (on) => settingsGuard(
            context,
            () => ref
                .read(settingProvider(SettingKeys.lyricsTranslation).notifier)
                .set(on ? 'true' : 'false'),
          ),
        ),
        SettingsSwitchTile(
          key: const ValueKey('lyrics.dial-button'),
          icon: Icons.speed_rounded,
          title: SettingsStrings.lyricsDialButton,
          subtitle: SettingsStrings.lyricsDialButtonHint,
          value: dialButton.value == 'true',
          onChanged: (on) => settingsGuard(
            context,
            () => ref
                .read(settingProvider(SettingKeys.lyricsDialButton).notifier)
                .set(on ? 'true' : 'false'),
          ),
        ),
        SettingsSwitchTile(
          key: const ValueKey('lyrics.source-badge'),
          icon: Icons.info_outline_rounded,
          title: SettingsStrings.lyricsSourceBadge,
          subtitle: SettingsStrings.lyricsSourceBadgeHint,
          value: sourceBadge.value == 'true',
          onChanged: (on) => settingsGuard(
            context,
            () => ref
                .read(settingProvider(SettingKeys.lyricsSourceBadge).notifier)
                .set(on ? 'true' : 'false'),
          ),
        ),
        SettingsSwitchTile(
          key: const ValueKey('lyrics.sing-button'),
          icon: Icons.mic_none_rounded,
          title: SettingsStrings.lyricsSingButton,
          subtitle: SettingsStrings.lyricsSingButtonHint,
          value: singButton.value == 'true',
          onChanged: (on) => settingsGuard(
            context,
            () => ref
                .read(settingProvider(SettingKeys.lyricsSingButton).notifier)
                .set(on ? 'true' : 'false'),
          ),
        ),
        SettingsSwitchTile(
          key: const ValueKey('lyrics.share-button'),
          icon: Icons.ios_share_rounded,
          title: SettingsStrings.lyricsShareButton,
          subtitle: SettingsStrings.lyricsShareButtonHint,
          value: shareButton.value == 'true',
          onChanged: (on) => settingsGuard(
            context,
            () => ref
                .read(settingProvider(SettingKeys.lyricsShareButton).notifier)
                .set(on ? 'true' : 'false'),
          ),
        ),
        SettingsSwitchTile(
          key: const ValueKey('lyrics.offset-bar'),
          icon: Icons.tune_rounded,
          title: SettingsStrings.lyricsOffsetBar,
          subtitle: SettingsStrings.lyricsOffsetBarHint,
          value: offsetBar.value == 'true',
          onChanged: (on) => settingsGuard(
            context,
            () => ref
                .read(settingProvider(SettingKeys.lyricsOffsetBar).notifier)
                .set(on ? 'true' : 'false'),
          ),
        ),
        // 火花只对逐字舞台有意义，经典视图下不显示这个开关。
        if (lyricsStyle.stage != null)
          SettingsSwitchTile(
            key: const ValueKey('lyrics.sparks'),
            icon: Icons.auto_awesome_outlined,
            title: SettingsStrings.lyricsSparks,
            subtitle: SettingsStrings.lyricsSparksHint,
            value: sparks,
            onChanged: (on) => settingsGuard(
              context,
              () => ref
                  .read(settingProvider(SettingKeys.lyricsSparks).notifier)
                  .set(on ? 'true' : 'false'),
            ),
          ),
        // 注音目前只在经典视图上画（舞台是逐字排版，见 lyrics_ruby.dart 的说明）。
        if (!lyricsStyle.isStage)
          SettingsDropdownTile<LyricsRubyMode>(
            key: const ValueKey('lyrics.ruby'),
            icon: Icons.translate_rounded,
            title: SettingsStrings.lyricsRuby,
            subtitle: SettingsStrings.lyricsRubyHint,
            value: ruby,
            choices: [
              for (final mode in LyricsRubyMode.values)
                SettingsChoice(mode, mode.label),
            ],
            onChanged: setRuby,
          ),
      ],
    );
  }
}
