// 设置页的状态：输出设备 / 模式、存在核心里的开关、关于信息。

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../bridge/core_api.dart' as core;
import '../../bridge/dto.dart';

/// 核心设置项键名。
abstract final class SettingKeys {
  /// `true` / `false`，默认开。核心启动时读取、每次写入立即作用于播放引擎：
  /// 关闭后曲目播完、输出放空再开下一首（交叉淡入淡出照常），不做样本级拼接。
  static const gapless = 'playback.gapless';

  /// `true` / `false`，默认开。队列中的曲目无法解析或打开时自动跳至下一首可播放曲目。
  static const autoSkipUnplayable = 'playback.auto_skip_unplayable';

  /// 交叉淡入淡出时长（毫秒，0 表示关闭，最大 12000）。
  static const crossfadeMs = 'playback.crossfade_ms';

  /// 交叉淡入淡出智能跳过尾声静音：`true`（默认）/ `false`。
  static const crossfadeSmartSilence = 'playback.crossfade_smart_silence';

  /// NAS / 远端流媒体播放缓存上限（MB，默认 2048，0 表示关闭）。
  static const streamCacheLimitMb = 'cache.stream_limit_mb';

  /// 扫描完成后自动合并跨源同一首歌：`true`（默认）/ `false`。
  static const unifiedAutoMerge = 'library.unified_auto_merge';

  /// `true` / `false`，默认开启。控制曲目菜单里的“观看视频”入口。
  static const video = 'video.enabled';

  /// `track`（默认）/ `album` / `auto` / `off`，核心的 resolver 会读取。
  static const replayGain = 'playback.replaygain';

  /// 离线下载转码档位（OFF-01）：`original` / `opus_128` / `opus_192` / `aac_256`。
  static const offlineQuality = 'offline.quality';

  /// 上次选择的输出设备 ID；空字符串表示跟随系统默认。
  static const outputDevice = 'playback.output_device';

  /// `shared` / `exclusive`。
  static const outputMode = 'playback.output_mode';

  /// 歌词视图样式：`classic`（默认）/ `flow` / `steps` / `tilt`。
  static const lyricsStage = 'ui.lyrics_stage';
  static const lyricsPresets = 'ui.lyrics_presets';

  /// 歌词舞台火花：`true`（默认）/ `false`。只对舞台样式有效。
  static const lyricsSparks = 'ui.lyrics_sparks';

  /// 注音歌词：`off`（默认）/ `plain` / `tone` / `tone_num`。
  /// 在汉字上方标拼音（UIX-11），经典视图生效。
  static const lyricsRuby = 'ui.lyrics_ruby';
  static const lyricsFontScale = 'ui.lyrics_font_scale';
  static const lyricsTranslation = 'ui.lyrics_translation';

  /// 播放页歌词浮层：默认都不显示（`true` 才显示）。
  static const lyricsDialButton = 'ui.lyrics_dial_button';
  static const lyricsSourceBadge = 'ui.lyrics_source_badge';
  static const lyricsOffsetBar = 'ui.lyrics_offset_bar';

  /// 补全结果写入音源目录：`false` 关闭；缺省开启。
  static const writeEnrichSidecars = 'enrich.write_sidecars';

  /// 扫描后在音源根目录写入 `.lekis/index/` 共享索引：`false` 关闭；缺省开启。
  static const writeSharedIndex = 'scan.write_shared_index';

  /// 旧补全结果迁移标记；核心完成后写 `done`，设为 `pending` 可立即重新写回。
  static const sidecarBackfill = 'enrich.sidecars_backfill';

  /// 队列播完后自动漫游续播：`true` / `false`（默认关）。
  static const autoContinue = 'playback.auto_continue';

  /// 启动恢复上次播放队列后自动开始播放：`true` / `false`（默认关）。
  static const autoPlayOnStartup = 'playback.auto_play_on_startup';

  /// 播客听完自动删除已离线单集：`true`（默认）/ `false`。
  static const podcastAutoDeletePlayed = 'podcast.auto_delete_played';

  /// 家庭 Wi-Fi SSID 列表（逗号分隔；留空时所有 Wi-Fi 均视作在家）。
  static const homeSsids = 'network.home_ssids';

  /// 移动网络 / 外出时媒体服务器流媒体音质：`original` / `320`（默认）/ `192` / `128`。
  static const mobileStreamQuality = 'network.mobile_stream_quality';

  /// 计费网络 / 低电量下暂停后台流媒体缓存与重型任务：`true`（默认）/ `false`。
  static const pauseOnMetered = 'network.pause_on_metered';

  /// AI 歌词翻译总开关（`true` / `false`，默认 `false`）。
  static const lyricsTranslatorEnabled = 'lyrics.translator.enabled';

  /// AI 歌词翻译后端：`ollama` / `openai_compatible` / `hy_mt_local`。
  static const lyricsTranslatorProvider = 'lyrics.translator.provider';

  /// AI 歌词翻译 OpenAI 兼容 / Ollama 接口地址。
  static const lyricsTranslatorBaseUrl = 'lyrics.translator.base_url';

  /// AI 歌词翻译模型名称。
  static const lyricsTranslatorModel = 'lyrics.translator.model';

  /// AI 歌词翻译目标语言（如 `zh-CN`、`en`、`ja`）。
  static const lyricsTranslatorTargetLang = 'lyrics.translator.target_lang';

  /// AI 歌词翻译是否输出双语交错 LRC（`true` / `false`，默认 `true`）。
  static const lyricsTranslatorBilingual = 'lyrics.translator.bilingual';

  /// 本地离线 `Hy-MT3 1.8B` 选中的模型 ID。
  static const lyricsTranslatorHymtModelId = 'lyrics.translator.hymt_model_id';

  /// 可选自定义 `llama-server` 可执行文件路径。
  static const lyricsTranslatorLlamaServerPath =
      'lyrics.translator.llama_server_path';

  /// 本地 `llama-server` 空闲自动卸载秒数（默认 `300`，`0` 表示不自动卸载）。
  static const lyricsTranslatorIdleUnloadSecs =
      'lyrics.translator.idle_unload_secs';

  /// 翻译 API Key 在系统加密凭据库中的固定引用键（仅写不回传明文）。
  static const lyricsTranslatorApiKeyRef = 'lyrics.translator.api_key';

  /// 可选自定义 LRCLIB 镜像地址。
  static const lrclibBaseUrl = 'enrich.lrclib_base_url';

  /// NAS 扫描时是否每专辑抽首曲提取内嵌封面（`true` 默认 / `false`）。
  static const nasEmbeddedArtwork = 'scan.nas_embedded_artwork';

  /// 启动时自动发现并增量扫描本机常见音乐目录（类似 VLC，`true` 默认 / `false`）。
  static const autoScanLocalMusic = 'scan.auto_scan_local_music';

  /// 自定义桌面快捷键 JSON（应用内与全局热键映射）。
  static const desktopShortcuts = 'desktop.shortcuts';

  /// 参数均衡器（PEQ）配置 JSON（含模式、频段与 AutoEQ 导入）。
  static const peqConfig = 'audio.peq_config';

  /// 按输出设备 ID 绑定的均衡器配置映射 JSON。
  static const deviceEqProfiles = 'audio.device_eq_profiles';

  /// 播放页 / 全屏舞台实时音频频谱可视化开关（`true` / `false`，默认 `false`）。
  static const spectrumVisualizer = 'ui.spectrum_visualizer';

  /// 桌面端可拖拽分栏宽度 JSON（导航侧栏 / 右侧上下文面板 / 文件夹树）。
  static const paneWidths = 'ui.pane_widths';

  /// 启动时恢复上次退出前的页面与目录位置（`true` 默认 / `false`）。
  static const rememberLastView = 'ui.remember_last_view';

  /// 上次活跃视图的持久化状态 JSON（顶层页、资料库子标签、文件夹路径等）。
  static const lastViewState = 'ui.last_view_state';
}

enum ReplayGainMode {
  auto('auto'),
  track('track'),
  album('album'),
  off('off');

  const ReplayGainMode(this.storageValue);
  final String storageValue;

  static ReplayGainMode fromStorage(String? v) =>
      values.firstWhere((m) => m.storageValue == v, orElse: () => track);
}

/// 一个字符串设置项（从核心读写）。值为 `null` 表示没设置过。
final settingProvider =
    AsyncNotifierProvider.family<SettingNotifier, String?, String>(
      SettingNotifier.new,
    );

class SettingNotifier extends AsyncNotifier<String?> {
  SettingNotifier(this.key);
  final String key;

  @override
  Future<String?> build() => core.getSetting(key: key);

  /// 先更新界面，再写核心；失败时回滚并抛出。
  Future<void> set(String value) async {
    final previous = state;
    state = AsyncData(value);
    try {
      await core.setSetting(key: key, value: value);
    } catch (e) {
      state = previous;
      rethrow;
    }
  }
}

@immutable
class PlaybackOutputState {
  const PlaybackOutputState({
    this.devices = const [],
    this.selectedDeviceId,
    this.mode = OutputModeDto.shared,
    this.error,
  });

  final List<OutputDeviceDto> devices;

  /// `null` = 跟随系统默认。
  final String? selectedDeviceId;
  final OutputModeDto mode;

  /// 列举设备失败时的核心错误。
  final Object? error;

  /// 当前实际使用的设备（选了默认时取系统默认设备）。
  OutputDeviceDto? get effectiveDevice {
    final id = selectedDeviceId;
    for (final d in devices) {
      if (id == null ? d.isDefault : d.id == id) return d;
    }
    return null;
  }

  bool get exclusiveSupported => effectiveDevice?.supportsExclusive ?? false;

  PlaybackOutputState copyWith({
    List<OutputDeviceDto>? devices,
    String? selectedDeviceId,
    bool clearSelected = false,
    OutputModeDto? mode,
    Object? error,
  }) => PlaybackOutputState(
    devices: devices ?? this.devices,
    selectedDeviceId: clearSelected
        ? null
        : (selectedDeviceId ?? this.selectedDeviceId),
    mode: mode ?? this.mode,
    error: error,
  );
}

/// 输出设备与输出模式。
final playbackOutputProvider =
    NotifierProvider<PlaybackOutputNotifier, PlaybackOutputState>(
      PlaybackOutputNotifier.new,
    );

class PlaybackOutputNotifier extends Notifier<PlaybackOutputState> {
  @override
  PlaybackOutputState build() => _read();

  PlaybackOutputState _read() {
    try {
      final snapshot = core.playbackSnapshot();
      return PlaybackOutputState(
        devices: core.listOutputDevices(),
        selectedDeviceId: snapshot.outputDevice,
        mode: snapshot.outputMode,
      );
    } catch (e) {
      return PlaybackOutputState(error: e);
    }
  }

  void refresh() => state = _read();

  /// 切换输出设备（`null` = 跟随系统）。失败时抛出核心错误。
  Future<void> selectDevice(String? id) async {
    core.setOutputDevice(deviceId: id);
    state = id == null
        ? state.copyWith(clearSelected: true)
        : state.copyWith(selectedDeviceId: id);
    // 新设备不支持独占时退回共享。Android 上独占就是 USB 直出，核心会忽略这个请求
    // 并返回仍在使用的模式（见 [setMode]），所以不会和 USB 开关矛盾。
    if (state.mode == OutputModeDto.exclusive && !state.exclusiveSupported) {
      await setMode(OutputModeDto.shared);
    }
    await core.setSetting(key: SettingKeys.outputDevice, value: id ?? '');
  }

  /// 切换输出模式。失败时抛出核心错误。
  ///
  /// 核心返回实际使用的模式（Android 上由 USB DAC 直出开关决定），界面以它为准；
  /// 请求被拒时不改写保存的设置。
  Future<void> setMode(OutputModeDto mode) async {
    final effective = core.setOutputMode(mode: mode);
    state = state.copyWith(mode: effective);
    if (effective != mode) return;
    await core.setSetting(key: SettingKeys.outputMode, value: mode.name);
  }

  /// 别处（USB DAC 直出开关）已经让核心换了模式：只同步界面。
  void adoptMode(OutputModeDto mode) {
    if (state.mode != mode) state = state.copyWith(mode: mode);
  }
}

/// 启动时把上次保存的输出设备 / 模式交回核心（由应用外壳在核心初始化后调用）。
/// 设备已经不存在时跟随系统默认。失败静默。
Future<void> restorePlaybackOutput() async {
  try {
    final deviceId = await core.getSetting(key: SettingKeys.outputDevice);
    final devices = core.listOutputDevices();
    final device = devices.where((d) => d.id == deviceId).firstOrNull;
    if (device != null) core.setOutputDevice(deviceId: device.id);
    final mode = await core.getSetting(key: SettingKeys.outputMode);
    if (mode == OutputModeDto.exclusive.name &&
        (device ?? devices.where((d) => d.isDefault).firstOrNull)
                ?.supportsExclusive ==
            true) {
      core.setOutputMode(mode: OutputModeDto.exclusive);
    }
  } catch (_) {}
}

@immutable
class AboutInfo {
  const AboutInfo({this.coreVersion, this.deviceId});
  final String? coreVersion;
  final String? deviceId;
}

final aboutInfoProvider = Provider<AboutInfo>((ref) {
  String? safe(String Function() f) {
    try {
      return f();
    } catch (_) {
      return null;
    }
  }

  return AboutInfo(
    coreVersion: safe(core.coreVersion),
    deviceId: safe(core.deviceId),
  );
});

/// 宽窗口设置页当前选中的分类名（如 `playback`、`appearance`），用于重启恢复。
class SelectedSettingsCategoryNameNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  void set(String? name) {
    if (state == name) return;
    state = name;
  }
}

final selectedSettingsCategoryNameProvider =
    NotifierProvider<SelectedSettingsCategoryNameNotifier, String?>(
      SelectedSettingsCategoryNameNotifier.new,
    );
