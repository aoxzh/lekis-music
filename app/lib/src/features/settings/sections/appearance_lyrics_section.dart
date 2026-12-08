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
    final tabBarStyle = ref.watch(tabBarStyleProvider);
    final navBarPosition = ref.watch(navBarPositionProvider);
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
              SettingsChoice(AppLocalePreference.en, l10n.languageEn),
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
              SettingsChoice(NowPlayingStyle.vinyl, l10n.styleVinyl),
              SettingsChoice(NowPlayingStyle.cassette, l10n.styleCassette),
              SettingsChoice(NowPlayingStyle.walkman, l10n.styleWalkman),
            ],
            onChanged: setNowPlayingStyle,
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
            child: LekisSegmentedControl<AppLocalePreference>(
              segments: [
                LekisSegmentItem(
                  value: AppLocalePreference.system,
                  label: l10n.languageSystem,
                ),
                LekisSegmentItem(
                  value: AppLocalePreference.zh,
                  label: l10n.languageZh,
                ),
                LekisSegmentItem(
                  value: AppLocalePreference.en,
                  label: l10n.languageEn,
                ),
              ],
              selected: localePref,
              onSelected: setLocale,
            ),
          ),
          SettingsBlockTile(
            key: const ValueKey('settings-now-playing-style'),
            icon: Icons.album_outlined,
            title: l10n.nowPlayingStyle,
            hint: l10n.nowPlayingStyleHint,
            child: LekisSegmentedControl<NowPlayingStyle>(
              segments: [
                LekisSegmentItem(
                  value: NowPlayingStyle.cover,
                  label: l10n.styleCover,
                ),
                LekisSegmentItem(
                  value: NowPlayingStyle.vinyl,
                  label: l10n.styleVinyl,
                ),
                LekisSegmentItem(
                  value: NowPlayingStyle.cassette,
                  label: l10n.styleCassette,
                ),
                LekisSegmentItem(
                  value: NowPlayingStyle.walkman,
                  label: l10n.styleWalkman,
                ),
              ],
              selected: npStyle,
              onSelected: setNowPlayingStyle,
            ),
          ),
        ],
        if (npStyle == NowPlayingStyle.walkman) ...[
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
        // Liquid glass vs flat is hidden on platforms that do not offer it.
        if (profile.offersTabBarStyle)
          SettingsBlockTile(
            icon: Icons.space_dashboard_outlined,
            title: SettingsStrings.tabBarStyle,
            hint: SettingsStrings.tabBarStyleHint,
            child: TabBarStylePicker(
              selected: tabBarStyle,
              onChanged: (style) => settingsGuard(
                context,
                () => ref.read(tabBarStyleProvider.notifier).set(style),
              ),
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
  LekisAccent.moonrise => l10n.pick('月升紫', 'Moonrise'),
  LekisAccent.ocean => l10n.pick('深海蓝', 'Ocean'),
  LekisAccent.forest => l10n.pick('森林绿', 'Forest'),
  LekisAccent.rose => l10n.pick('玫瑰红', 'Rose'),
  LekisAccent.amber => l10n.pick('琥珀金', 'Amber'),
};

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
        SettingsTile(
          key: const ValueKey('lyrics.ai-translation'),
          icon: Icons.smart_toy_outlined,
          title: context.l10n.pick('AI 歌词翻译', 'AI Lyrics Translation'),
          subtitle: Text(
            context.l10n.pick(
              '配置 OpenAI 兼容 / Ollama 或离线混元 HY-MT 1.8B 模型与翻译缓存',
              'Configure OpenAI-compatible, Ollama, or offline HY-MT 1.8B models and cache',
            ),
          ),
          chevron: true,
          onTap: () => Navigator.of(context).push(LyricsTranslationPage.route()),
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

