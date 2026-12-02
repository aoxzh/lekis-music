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
            child: SegmentedButton<ThemePreference>(
              showSelectedIcon: false,
              style: const ButtonStyle(
                padding: WidgetStatePropertyAll(
                  EdgeInsets.symmetric(horizontal: 6),
                ),
              ),
              segments: [
                ButtonSegment(
                  value: ThemePreference.system,
                  label: Text(
                    SettingsStrings.themeSystem,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.fade,
                  ),
                ),
                ButtonSegment(
                  value: ThemePreference.light,
                  label: Text(
                    SettingsStrings.themeLight,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.fade,
                  ),
                ),
                ButtonSegment(
                  value: ThemePreference.dark,
                  label: Text(
                    SettingsStrings.themeDark,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.fade,
                  ),
                ),
                ButtonSegment(
                  value: ThemePreference.oledBlack,
                  label: Text(
                    SettingsStrings.themeOled,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.fade,
                  ),
                ),
              ],
              selected: {pref},
              onSelectionChanged: (s) => setTheme(s.first),
            ),
          ),
          SettingsBlockTile(
            key: const ValueKey('settings-locale'),
            icon: Icons.language_rounded,
            title: l10n.language,
            hint: l10n.languageHint,
            child: SegmentedButton<AppLocalePreference>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(
                  value: AppLocalePreference.system,
                  label: Text(l10n.languageSystem),
                ),
                ButtonSegment(
                  value: AppLocalePreference.zh,
                  label: Text(l10n.languageZh),
                ),
                ButtonSegment(
                  value: AppLocalePreference.en,
                  label: Text(l10n.languageEn),
                ),
              ],
              selected: {localePref},
              onSelectionChanged: (s) => setLocale(s.first),
            ),
          ),
          SettingsBlockTile(
            key: const ValueKey('settings-now-playing-style'),
            icon: Icons.album_outlined,
            title: l10n.nowPlayingStyle,
            hint: l10n.nowPlayingStyleHint,
            child: SegmentedButton<NowPlayingStyle>(
              showSelectedIcon: false,
              style: const ButtonStyle(
                padding: WidgetStatePropertyAll(
                  EdgeInsets.symmetric(horizontal: 6),
                ),
              ),
              segments: [
                ButtonSegment(
                  value: NowPlayingStyle.cover,
                  label: Text(
                    l10n.styleCover,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.fade,
                  ),
                ),
                ButtonSegment(
                  value: NowPlayingStyle.vinyl,
                  label: Text(
                    l10n.styleVinyl,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.fade,
                  ),
                ),
                ButtonSegment(
                  value: NowPlayingStyle.cassette,
                  label: Text(
                    l10n.styleCassette,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.fade,
                  ),
                ),
                ButtonSegment(
                  value: NowPlayingStyle.walkman,
                  label: Text(
                    l10n.styleWalkman,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.fade,
                  ),
                ),
              ],
              selected: {npStyle},
              onSelectionChanged: (s) => setNowPlayingStyle(s.first),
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
                ChoiceChip(
                  key: ValueKey('settings-accent-${option.id}'),
                  avatar: CircleAvatar(
                    backgroundColor: option.colorFor(
                      Theme.of(context).brightness,
                    ),
                    radius: 8,
                  ),
                  label: Text(_accentLabel(l10n, option)),
                  selected: accent == option,
                  onSelected: (_) => settingsGuard(
                    context,
                    () => setAccentPreference(ref, option),
                  ),
                ),
            ],
          ),
        ),
        // Liquid glass vs flat only exists where the glass tab bar does;
        // desktop always draws flat chrome, so the choice is not offered.
        if (profile.offersTabBarStyle) ...[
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
          SettingsBlockTile(
            key: ValueKey('settings-nav-bar-position'),
            icon: Icons.view_quilt_outlined,
            title: SettingsStrings.navBarPosition,
            hint: SettingsStrings.navBarPositionHint,
            child: SegmentedButton<NavBarPosition>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(
                  value: NavBarPosition.bottom,
                  label: Text(SettingsStrings.navBarBottom),
                  icon: Icon(Icons.border_bottom_rounded),
                ),
                ButtonSegment(
                  value: NavBarPosition.left,
                  label: Text(SettingsStrings.navBarLeft),
                  icon: Icon(Icons.align_horizontal_left_rounded),
                ),
                ButtonSegment(
                  value: NavBarPosition.right,
                  label: Text(SettingsStrings.navBarRight),
                  icon: Icon(Icons.align_horizontal_right_rounded),
                ),
              ],
              selected: {navBarPosition},
              onSelectionChanged: (s) => settingsGuard(
                context,
                () => ref.read(navBarPositionProvider.notifier).set(s.first),
              ),
            ),
          ),
        ],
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

