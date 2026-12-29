import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/app_l10n.dart';
import '../desktop_lyrics/desktop_lyrics_controller.dart';
import '../desktop_lyrics/desktop_lyrics_strings.dart';
import '../now_playing/lyrics_stage_settings.dart';
import '../plugins/plugins_page.dart';
import '../plugins/strings.dart';
import 'settings_categories.dart';
import 'strings.dart';
import 'usb_bit_perfect_providers.dart';
import 'widgets/settings_reveal.dart';
import 'widgets/settings_widgets.dart';

enum _Group {
  organize(SettingsCategory.organize, '整理资料库 本机扫描 本地音乐 organize local scan'),
  appearance(
    SettingsCategory.appearance,
    '外观 启动 恢复 上次 页面 appearance startup restore',
  ),
  lyrics(SettingsCategory.appearance, '歌词 lyrics'),
  overlay(SettingsCategory.appearance, '桌面歌词 悬浮 desktop lyrics overlay'),
  playback(SettingsCategory.playback, '音频输出 audio output'),
  audio(SettingsCategory.advanced, '音频输出 audio output'),
  services(
    SettingsCategory.advanced,
    '服务 扩展 AI 歌词翻译 services ai lyrics translation',
  ),
  storage(SettingsCategory.advanced, '存储 storage'),
  pluginSettings(SettingsCategory.plugins, '插件 扩展 plugins extensions'),
  // Rows on the Plugins page itself (opened as a pushed page).
  plugins(SettingsCategory.plugins, '插件 扩展 plugins extensions');

  const _Group(this.category, this.aliases);
  final SettingsCategory category;
  final String aliases;

  String? get section => switch (this) {
    _Group.lyrics => SettingsStrings.lyrics,
    _Group.overlay => DesktopLyricsStrings.title,
    _Group.audio => SettingsStrings.audioOutput,
    _Group.services => SettingsStrings.servicesGroup,
    _ => null,
  };

  SettingsSearchItem item(String id, String title, String aliases) =>
      SettingsSearchItem._(this, ValueKey(id), title, aliases);
}

class SettingsSearchItem {
  const SettingsSearchItem._(this._group, this.key, this.title, this._aliases);
  final _Group _group;
  final Key key;
  final String title;
  final String _aliases;

  SettingsCategory get category => _group.category;
  bool get inPlugins => _group == _Group.plugins;
  String get location => [category.title, ?_group.section].join(' › ');

  Route<void> pluginRoute() => MaterialPageRoute<void>(
    settings: const RouteSettings(name: '/plugins'),
    builder: (_) => reveal(const PluginsPage()),
  );

  Widget reveal(Widget child) =>
      SettingsReveal(target: key, request: this, child: child);
}

List<SettingsSearchItem> searchSettings(WidgetRef ref, String query) {
  final words = query.trim().toLowerCase().split(RegExp(r'\s+'));
  if (words.first.isEmpty) return const [];
  final style = ref.watch(lyricsStyleProvider);
  final lyric = _Group.lyrics.item;
  final overlay = _Group.overlay.item;
  final audio = _Group.audio.item;
  final plugin = _Group.plugins.item;
  final entries = [
    _Group.appearance.item(
      'settings-font-scale',
      L10n.arb.settingsFontScale,
      '字体大小 字号 缩放 比例 文字大小 大字 小字 放大 缩小 字體大小 文字サイズ '
          'font size font scale text scale zoom accessibility dap',
    ),
    _Group.appearance.item(
      'settings-list-density',
      L10n.arb.settingsListDensity,
      '列表密度 行距 行高 间距 紧凑 舒适 大字 list density spacing compact comfortable row height',
    ),
    _Group.appearance.item(
      'settings-remember-last-view',
      L10n.arb.settingsRememberLastView,
      '启动 恢复 上次 页面 记住 视图 文件夹 退出 重启 startup restore last view remember page folder',
    ),
    lyric(
      'lyrics.presets',
      SettingsStrings.lyricsPresets,
      '歌词舞台预设 stage presets import',
    ),
    lyric(
      'lyrics.style',
      SettingsStrings.lyricsStage,
      '歌词舞台 歌词样式 stage style classic 经典 声部 ensemble vocal parts',
    ),
    lyric(
      'settings-lyrics-font-size',
      SettingsStrings.lyricsFontSize,
      '歌词字号 歌词字体 font text size',
    ),
    lyric(
      'lyrics.translation',
      SettingsStrings.lyricsTranslation,
      '显示歌词翻译 显示译文 罗马音 show translations romanisation',
    ),
    lyric(
      'lyrics.dial-button',
      SettingsStrings.lyricsDialButton,
      '曲目刻度 按钮 播放页 右上角 track dial button',
    ),
    lyric(
      'lyrics.source-badge',
      SettingsStrings.lyricsSourceBadge,
      '歌词来源 左下角 格式 source badge provenance lrc',
    ),
    lyric(
      'lyrics.sing-button',
      SettingsStrings.lyricsSingButton,
      '伴奏跟唱 麦克风 人声消除 sing karaoke mic vocal reduction',
    ),
    lyric(
      'lyrics.share-button',
      SettingsStrings.lyricsShareButton,
      '分享歌词 歌词卡片 海报 share lyrics card poster',
    ),
    lyric(
      'lyrics.offset-bar',
      SettingsStrings.lyricsOffsetBar,
      '歌词偏移 时间轴 提前 延后 ±0.5s offset bar timing nudge',
    ),
    if (style.stage != null)
      lyric('lyrics.sparks', SettingsStrings.lyricsSparks, '火花 sparks'),
    if (!style.isStage)
      lyric(
        'lyrics.ruby',
        SettingsStrings.lyricsRuby,
        '注音歌词 拼音 ruby pinyin 日文假名 振假名 kana furigana 罗马音 romaji',
      ),
    if (ref.watch(desktopLyricsSupportedProvider)) ...[
      overlay(
        'desktop-lyrics.visible',
        DesktopLyricsStrings.show,
        '显示桌面歌词 show',
      ),
      if (ref.watch(menuBarLyricsSupportedProvider))
        overlay(
          'desktop-lyrics.menu-bar-visible',
          DesktopLyricsStrings.menuBarShow,
          '显示菜单栏歌词 show menu bar',
        ),
      overlay(
        'desktop-lyrics.locked',
        DesktopLyricsStrings.locked,
        '锁定窗口 鼠标穿透 lock click-through',
      ),
      overlay(
        'desktop-lyrics.two-line',
        DesktopLyricsStrings.twoLine,
        '双行显示 two-line display',
      ),
      overlay(
        'desktop-lyrics.font-size',
        DesktopLyricsStrings.fontSize,
        '字号 font size',
      ),
      overlay(
        'desktop-lyrics.opacity',
        DesktopLyricsStrings.opacity,
        '不透明度 opacity',
      ),
    ],
    _Group.playback.item(
      'audio.device',
      SettingsStrings.outputDevice,
      '输出设备 device speaker',
    ),
    _Group.playback.item(
      'audio.crossfade',
      SettingsStrings.crossfade,
      '交叉淡入淡出 淡入淡出 crossfade fade silence ebu',
    ),
    _Group.playback.item(
      'audio.normalize',
      SettingsStrings.normalize,
      '音量平衡 volume normalization ReplayGain',
    ),
    _Group.organize.item(
      'scan.auto-scan-local-music',
      L10n.arb.settingsAutoScanLocalMusicOn,
      '自动扫描 本机音乐 本地歌曲 VLC startup local scan auto discover',
    ),
    _Group.organize.item(
      'scan.auto-scan-local-now',
      L10n.arb.settingsScanLocalMusicNow,
      '扫描本地 发现音乐 扫描本机 scan local music now vlc',
    ),
    _Group.playback.item(
      'playback.default-audio-player',
      L10n.arb.settingsSetAsDefaultAudioPlayer,
      '默认音乐播放器 默认播放器 文件关联 mp3 flac wav m4a ogg opus open with default player',
    ),
    _Group.playback.item(
      'playback.auto-play-on-startup',
      L10n.arb.settingsAutoPlayOnStartup,
      '启动 自动播放 运行 自动续播 开机 恢复播放 startup auto play launch resume',
    ),
    _Group.playback.item(
      'playback.auto-skip-unplayable',
      L10n.arb.settingsAutoSkipUnplayable,
      '自动跳过 无法播放 损坏 失效 队列 跳过 auto skip unplayable broken missing corrupted queue',
    ),
    _Group.storage.item(
      'settings.storage',
      SettingsStrings.storage,
      '存储管理 缓存 清理 流媒体缓存 NAS cache storage clear',
    ),
    if (ref.watch(usbBitPerfectSupportedProvider))
      audio(
        'settings.usb-bit-perfect',
        SettingsStrings.usbBitPerfect,
        'USB DAC 独占 比特完美直出 bit-perfect exclusive',
      )
    else
      audio(
        'audio.mode',
        SettingsStrings.outputMode,
        '输出模式 共享 独占 mode shared exclusive bit-perfect',
      ),
    audio(
      'audio.replaygain',
      SettingsStrings.replayGain,
      'ReplayGain 模式 响度 音量增益 mode album track',
    ),
    _Group.services.item(
      'lyrics.ai-translation',
      L10n.arb.settingsAiLyricsTranslation,
      'AI 歌词翻译 离线模型 Hy-MT3 Ollama OpenAI llama-server translation model',
    ),
    _Group.pluginSettings.item(
      'plugins.entry',
      SettingsStrings.pluginsManage,
      '管理 manager',
    ),
    _Group.pluginSettings.item(
      'plugins.builtin-source',
      PluginStrings.builtinSourceToggle,
      '默认社区目录 内置 社区 插件目录 插件源 default community catalog '
          'registry built-in source',
    ),
    plugin(
      'plugins.install',
      PluginStrings.install,
      '安装插件 install zip link 文件夹 链接',
    ),
    plugin(
      'plugins.browse',
      PluginStrings.browse,
      '浏览插件目录 catalog registry browse',
    ),
    plugin(
      'plugins.directory',
      PluginStrings.pluginDir,
      '插件目录 folder directory',
    ),
    plugin('plugins.refresh', PluginStrings.refresh, '刷新 refresh'),
  ];
  return [
    for (final entry in entries)
      if (words.every(
        '${entry.location} ${entry.title} ${entry._group.aliases} ${entry._aliases}'
            .toLowerCase()
            .contains,
      ))
        entry,
  ];
}

class SettingsSearchRow extends StatelessWidget {
  const SettingsSearchRow({super.key, required this.item, required this.onTap});
  final SettingsSearchItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => SettingsTile(
    icon: item.inPlugins ? Icons.extension_outlined : item.category.icon,
    title: item.title,
    subtitle: Text(item.location),
    chevron: true,
    onTap: onTap,
  );
}
