// 设置的二级页面：整理资料库、多设备同步、在其他设备上播放、播放、外观（含歌词）、插件、高级、关于。
//
// 每个分类只给出若干 [SettingsSection]；手机上包成推入的子页面，
// 宽窗口里直接放进右栏（见 settings_page.dart）。

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lekis/src/widgets/adaptive_panel.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/app_l10n.dart';
import '../../l10n/app_locale.dart';
import '../../platform/default_audio_player.dart';
import '../../platform/external_url.dart';
import '../../platform/ui_profile.dart';
import '../../bridge/core_api.dart' as core;
import '../../bridge/dto.dart';
import '../../rust/api/storage.dart' as storage_api;
import '../../shell/app_shell.dart';
import '../../shell/nav_bar_position.dart';
import '../../shell/navigation_state.dart';
import '../../theme/theme_settings.dart';
import '../../theme/tokens.dart';
import '../../widgets/brand_mark.dart';
import '../../widgets/lekis_glass_controls.dart';
import '../../widgets/mascot.dart';
import '../car_mode/car_mode_page.dart';
import '../command_palette/command_palette.dart';
import '../enrich/enrich_providers.dart';
import '../library/library_health_page.dart';
import '../now_playing/lyrics_ruby.dart';
import '../now_playing/lyrics_stage_settings.dart';
import '../now_playing/now_playing_style.dart';
import '../player/autoplay_provider.dart';
import '../player/sleep_timer.dart';
import '../plugins/plugin_builtin_source_tile.dart';
import '../plugins/plugin_store_guard.dart';
import '../plugins/plugins_providers.dart';
import '../plugins/strings.dart';
import '../sources/common.dart';
import '../sources/local_auto_scanner.dart';
import 'app_updater_provider.dart';
import 'update_dialog.dart';
import 'desktop_tray_settings_section.dart';
import 'enrich_providers_page.dart';
import 'equalizer_page.dart';
import 'home_widget_tile.dart';
import 'logs_page.dart';
import 'lyrics_presets.dart';
import 'lyrics_translation_page.dart';
import 'scrobble_page.dart';
import 'report_problem_page.dart';
import 'settings_backup.dart';
import 'settings_guard.dart';
import 'settings_providers.dart';
import 'settings_search.dart';
import 'shortcuts_editor_dialog.dart';
import '../connect/connect_strings.dart';
import '../desktop_lyrics/desktop_lyrics_settings_section.dart';
import '../desktop_lyrics/desktop_lyrics_strings.dart';
import '../sync/sync_settings_section.dart';
import '../sync/sync_strings.dart';
import 'app_updater.dart';
import 'connect_settings_section.dart';
import 'dlna_receiver_settings_section.dart';
import 'storage_management_page.dart';
import 'strings.dart';
import 'theme_preference.dart';
import 'usb_bit_perfect_settings.dart';
import 'widgets/settings_widgets.dart';

part 'sections/organize_playback_section.dart';
part 'sections/appearance_lyrics_section.dart';
part 'sections/output_services_about_section.dart';

/// 设置首页（手机）/ 左侧导航（桌面）里的分组，按这个顺序排列。
enum SettingsCategoryGroup {
  music,
  general,
  more;

  String get title => switch (this) {
    SettingsCategoryGroup.music => SettingsStrings.groupMusic,
    SettingsCategoryGroup.general => SettingsStrings.groupGeneral,
    SettingsCategoryGroup.more => SettingsStrings.groupMore,
  };

  String titleOf(BuildContext context) {
    context.l10n;
    return title;
  }
}

/// 顶层列表里可以进入的二级分类。
enum SettingsCategory {
  organize(
    Icons.health_and_safety_outlined,
    SettingsCategoryGroup.music,
    _organizeSections,
  ),
  sync(
    Icons.sync_rounded,
    SettingsCategoryGroup.music,
    buildSyncSettingsSections,
  ),
  connect(
    Icons.devices_rounded,
    SettingsCategoryGroup.general,
    _connectSections,
  ),
  playback(
    Icons.play_circle_outline_rounded,
    SettingsCategoryGroup.general,
    _playbackSections,
  ),
  appearance(
    Icons.palette_outlined,
    SettingsCategoryGroup.general,
    _appearanceSections,
  ),
  plugins(
    Icons.extension_outlined,
    SettingsCategoryGroup.general,
    _pluginsSections,
  ),
  advanced(Icons.tune_rounded, SettingsCategoryGroup.more, _advancedSections),
  about(Icons.info_outline_rounded, SettingsCategoryGroup.more, _aboutSections);

  const SettingsCategory(this.icon, this.group, this._sections);

  final IconData icon;
  final SettingsCategoryGroup group;
  final List<Widget> Function() _sections;

  String get title => switch (this) {
    SettingsCategory.organize => SettingsStrings.organize,
    SettingsCategory.sync => SyncStrings.title,
    SettingsCategory.connect => ConnectStrings.title,
    SettingsCategory.playback => SettingsStrings.playback,
    SettingsCategory.appearance => SettingsStrings.appearance,
    SettingsCategory.plugins => SettingsStrings.plugins,
    SettingsCategory.advanced => SettingsStrings.advanced,
    SettingsCategory.about => SettingsStrings.about,
  };

  String get hint => switch (this) {
    SettingsCategory.organize => SettingsStrings.organizeHint,
    SettingsCategory.sync => SyncStrings.hint,
    SettingsCategory.connect => ConnectStrings.nearbyHint,
    SettingsCategory.playback => SettingsStrings.playbackHint,
    SettingsCategory.appearance =>
      UiProfile.current.isDesktop
          ? SettingsStrings.appearanceHintDesktop
          : SettingsStrings.appearanceHint,
    SettingsCategory.plugins => SettingsStrings.pluginsHint,
    SettingsCategory.advanced => SettingsStrings.advancedHint,
    SettingsCategory.about => SettingsStrings.aboutHint,
  };

  List<String> get keywords => switch (this) {
    SettingsCategory.organize => [
      SettingsStrings.libraryHealth,
      SettingsStrings.enrichReview,
      SettingsStrings.unifiedAutoMerge,
      SettingsStrings.unifiedMergeNow,
      '自动扫描本机音乐',
      '本地扫描',
      'VLC',
      'auto scan local music',
    ],
    SettingsCategory.sync => [
      SyncStrings.sectionChannel,
      SyncStrings.syncNow,
      SyncStrings.autoOnLaunch,
    ],
    SettingsCategory.connect => [
      ConnectStrings.nearby,
      ConnectStrings.allowControl,
      ConnectStrings.playHere,
      ConnectStrings.remote,
    ],
    SettingsCategory.playback => [
      SettingsStrings.outputDevice,
      SettingsStrings.gapless,
      SettingsStrings.crossfade,
      SettingsStrings.crossfadeSmartSilence,
      SettingsStrings.video,
      SettingsStrings.normalize,
      SettingsStrings.sleepTimer,
      L10n.arb.playerAutoplay,
      'autoplay',
      '自动播放',
      EqualizerStrings.title,
      '移动网络',
      '转码',
      '省流',
      '计费网络',
      'cellular',
      'transcode',
      'data saver',
      'metered',
      '默认音乐播放器',
      '默认播放器',
      '文件关联',
      'MP3',
      'FLAC',
      'default audio player',
      'file association',
    ],
    SettingsCategory.appearance => [
      SettingsStrings.theme,
      SettingsStrings.themeDark,
      SettingsStrings.themeLight,
      SettingsStrings.language,
      SettingsStrings.nowPlayingStyle,
      SettingsStrings.nowPlayingCassette,
      'CD 机',
      'CD Player',
      '随身听',
      'Walkman',
      SettingsStrings.navBarPosition,
      L10n.arb.settingsFontScale,
      '字体大小',
      '文字大小',
      '缩放',
      '文字サイズ',
      'font size',
      'font scale',
      'text scale',
      L10n.arb.settingsRememberLastView,
      '启动时恢复上次页面',
      '记住上次页面',
      'restore last view',
      'startup',
      SettingsStrings.lyrics,
      SettingsStrings.lyricsStage,
      SettingsStrings.lyricsPresets,
      SettingsStrings.styleEnsemble,
      SettingsStrings.lyricsSparks,
      DesktopLyricsStrings.title,
    ],
    SettingsCategory.plugins => [
      SettingsStrings.pluginsManage,
      PluginStrings.defaultSource,
      PluginStrings.builtinSourceToggle,
      PluginStrings.browse,
      PluginStrings.install,
      PluginStrings.addSource,
      'plugin',
      'extension',
      '扩展',
    ],
    SettingsCategory.advanced => [
      SettingsStrings.outputMode,
      SettingsStrings.usbBitPerfect,
      SettingsStrings.replayGain,
      SettingsStrings.scrobbling,
      '元数据与自定义 API 源',
      'Metadata & Custom APIs',
      'Discogs',
      'Last.fm',
      'fanart.tv',
      'TheAudioDB',
      'Musixmatch',
      'AI 歌词翻译',
      'AI Lyrics Translation',
      'Hy-MT3',
      'Ollama',
      SettingsStrings.desktopTrayEnabled,
      SettingsStrings.backup,
      SettingsStrings.storage,
      SettingsStrings.storageCategoryStreamCache,
      SettingsStrings.diagnosticLogs,
    ],
    SettingsCategory.about => [
      SettingsStrings.appVersion,
      SettingsStrings.coreVersion,
      SettingsStrings.author,
      SettingsStrings.githubRepo,
      SettingsStrings.reportBug,
      SettingsStrings.license,
      SettingsStrings.nameOriginTitle,
      SettingsStrings.deviceId,
      'GitHub',
      'Issue',
      'Bug',
      'aoxzh',
      'Lekismon',
    ],
  };

  String titleOf(BuildContext context) {
    context.l10n;
    return title;
  }

  /// 这个分类的内容（若干分组）。
  List<Widget> get sections => _sections();

  Widget detail(SettingsSearchItem? target) {
    final list = SettingsListView(
      children: target == null
          ? sections
          : [
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: sections,
              ),
            ],
    );
    return target?.reveal(list) ?? list;
  }

  /// The categories of [group], in declaration order.
  static List<SettingsCategory> inGroup(SettingsCategoryGroup group) =>
      values.where((c) => c.group == group).toList(growable: false);

  /// Whether [query] matches this category (case-insensitive).
  bool matches(String query) {
    final q = query.toLowerCase();
    return q.isEmpty ||
        [title, hint, ...keywords].any((s) => s.toLowerCase().contains(q));
  }
}

List<Widget> _organizeSections() => const [_OrganizeSection()];
List<Widget> _connectSections() => const [
  ConnectSettingsSection(),
  DlnaReceiverSettingsSection(),
];
List<Widget> _playbackSections() => const [_PlaybackSection()];
List<Widget> _appearanceSections() => const [
  _AppearanceSection(),
  _LyricsSection(),
  DesktopLyricsSettingsSection(),
];
List<Widget> _pluginsSections() => const [_PluginsSection()];
List<Widget> _advancedSections() => [
  const _AudioOutputSection(),
  const _ServicesSection(),
  if (DesktopTraySettingsSection.isSupported)
    const DesktopTraySettingsSection(),
  const SettingsBackupSection(),
  const _StorageSection(),
  if (UiProfile.current.pointerFirst) const _ShortcutsSection(),
  const _DiagnosticsSection(),
];
List<Widget> _aboutSections() => const [_AboutSection()];

/// 手机 / 窄窗口里推入的二级页面。
class SettingsCategoryPage extends StatelessWidget {
  const SettingsCategoryPage({super.key, required this.category, this.target});

  final SettingsCategory category;
  final SettingsSearchItem? target;

  static Route<void> route(
    SettingsCategory category, {
    SettingsSearchItem? target,
  }) => MaterialPageRoute<void>(
    builder: (_) => SettingsCategoryPage(category: category, target: target),
  );

  @override
  Widget build(BuildContext context) => SettingsScaffold(
    title: category.titleOf(context),
    body: category.detail(target),
  );
}
