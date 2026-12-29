// 设置页的状态：输出设备 / 模式、存在核心里的开关、关于信息。

import 'dart:async';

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

  /// 上次选择的输出设备显示名称（Linux ALSA 声卡索引漂移时用于回退匹配）。
  static const outputDeviceName = 'playback.output_device_name';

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
  static const lyricsSingButton = 'ui.lyrics_sing_button';
  static const lyricsShareButton = 'ui.lyrics_share_button';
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

  /// 曲目与播放队列列表的行间距密度：`comfortable`（默认）/ `compact`。
  static const listDensity = 'ui.list_density';

  /// 应用内自定义字体缩放倍率（0.70–2.00，默认 1.00），在系统字号缩放基础上叠加。
  static const fontScale = 'ui.font_scale';
}

/// Minimum user-selectable custom font scale (70%).
const double kFontScaleMin = 0.70;

/// Maximum user-selectable custom font scale (200%).
const double kFontScaleMax = 2.00;

/// Default custom font scale (100%, defers untouched to system text scaler).
const double kFontScaleDefault = 1.00;

/// Step increment for the custom font scale slider (5%).
const double kFontScaleStep = 0.05;

/// Upper safety bound when composing OS accessibility scaling with custom scale.
const double kEffectiveTextScaleMax = 2.50;

/// Clamps [value] into `[kFontScaleMin, kFontScaleMax]` and snaps to 5% steps.
double normalizeFontScale(double value) {
  if (!value.isFinite) return kFontScaleDefault;
  final clamped = value.clamp(kFontScaleMin, kFontScaleMax);
  return ((clamped * 20).round() / 20.0).clamp(kFontScaleMin, kFontScaleMax);
}

/// Parses a persisted font scale string, returning `null` when missing/invalid.
double? parseFontScale(String? raw) {
  if (raw == null) return null;
  final parsed = double.tryParse(raw.trim());
  if (parsed == null || !parsed.isFinite) return null;
  return normalizeFontScale(parsed);
}

/// Formats a font scale multiplier as an integer percentage label (e.g. `115%`).
String formatFontScalePercent(double value) =>
    '${(normalizeFontScale(value) * 100).round()}%';

/// Composes the OS accessibility [systemScaler] with [customScale].
///
/// Returns [systemScaler] untouched when [customScale] is effectively `1.0` so
/// existing layouts and tests keep the exact system scaling behavior.
TextScaler composeFontTextScaler(TextScaler systemScaler, double customScale) {
  final scale = normalizeFontScale(customScale);
  if ((scale - kFontScaleDefault).abs() < 0.001) return systemScaler;
  final systemFactor = systemScaler.scale(1.0);
  final safeSystem = systemFactor.isFinite && systemFactor > 0
      ? systemFactor
      : 1.0;
  final combined = (safeSystem * scale).clamp(
    kFontScaleMin,
    kEffectiveTextScaleMax,
  );
  return TextScaler.linear(combined);
}

final fontScaleProvider = NotifierProvider<FontScaleNotifier, double>(
  FontScaleNotifier.new,
);

class FontScaleNotifier extends Notifier<double> {
  bool _hydrated = false;
  bool _userEdited = false;

  @override
  double build() {
    if (!_hydrated) {
      _hydrated = true;
      unawaited(_loadSaved());
    }
    return kFontScaleDefault;
  }

  Future<void> _loadSaved() async {
    try {
      final raw = await core.getSetting(key: SettingKeys.fontScale);
      final parsed = parseFontScale(raw);
      if (!ref.mounted || _userEdited || parsed == null) return;
      state = parsed;
    } catch (_) {
      // Ignore when native core is unavailable (e.g. widget tests).
    }
  }

  /// Optimistically updates and persists custom font scale; rolls back on error.
  Future<void> set(double value) async {
    _userEdited = true;
    final normalized = normalizeFontScale(value);
    if ((state - normalized).abs() < 0.001) return;
    final previous = state;
    state = normalized;
    try {
      await core.setSetting(
        key: SettingKeys.fontScale,
        value: normalized.toStringAsFixed(2),
      );
    } catch (_) {
      state = previous;
      rethrow;
    }
  }

  /// Resets custom font scale back to `1.00` (100%).
  Future<void> reset() => set(kFontScaleDefault);

  /// Adopts a restored/imported value without writing back to core storage.
  void adopt(double value) {
    _userEdited = true;
    state = normalizeFontScale(value);
  }
}

/// Restores saved custom font scale from core storage without writing back.
Future<void> restoreFontScale(ProviderContainer container) async {
  try {
    final parsed = parseFontScale(
      await core.getSetting(key: SettingKeys.fontScale),
    );
    if (parsed == null) return;
    container.read(fontScaleProvider.notifier).adopt(parsed);
  } catch (_) {}
}

/// Restores saved custom font scale into [fontScaleProvider] via [WidgetRef].
Future<void> restoreFontScaleWithRef(WidgetRef ref) async {
  try {
    final parsed = parseFontScale(
      await core.getSetting(key: SettingKeys.fontScale),
    );
    if (parsed == null) return;
    ref.read(fontScaleProvider.notifier).adopt(parsed);
  } catch (_) {}
}

/// Independent spacing density for track & queue lists. Changes vertical row
/// padding and spacing without shrinking or clamping text size.
enum ListDensity {
  comfortable('comfortable'),
  compact('compact');

  const ListDensity(this.storageValue);
  final String storageValue;

  static ListDensity fromStorage(String? value) => values.firstWhere(
    (d) => d.storageValue == value,
    orElse: () => ListDensity.comfortable,
  );
}

final listDensityProvider = NotifierProvider<ListDensityNotifier, ListDensity>(
  ListDensityNotifier.new,
);

class ListDensityNotifier extends Notifier<ListDensity> {
  bool _hydrated = false;
  bool _userEdited = false;

  @override
  ListDensity build() {
    if (!_hydrated) {
      _hydrated = true;
      unawaited(_loadSaved());
    }
    return ListDensity.comfortable;
  }

  Future<void> _loadSaved() async {
    try {
      final raw = await core.getSetting(key: SettingKeys.listDensity);
      if (!ref.mounted || _userEdited || raw == null) return;
      state = ListDensity.fromStorage(raw);
    } catch (_) {
      // Ignore when native core is unavailable (e.g. widget tests).
    }
  }

  /// Optimistically updates and persists list density; rolls back on error.
  Future<void> set(ListDensity value) async {
    _userEdited = true;
    if (state == value) return;
    final previous = state;
    state = value;
    try {
      await core.setSetting(
        key: SettingKeys.listDensity,
        value: value.storageValue,
      );
    } catch (_) {
      state = previous;
      rethrow;
    }
  }

  /// Adopts a restored/imported value without writing back to core storage.
  void adopt(ListDensity value) {
    _userEdited = true;
    state = value;
  }
}

/// Restores saved [ListDensity] from core storage without writing back.
Future<void> restoreListDensity(ProviderContainer container) async {
  try {
    final raw = await core.getSetting(key: SettingKeys.listDensity);
    if (raw == null) return;
    container
        .read(listDensityProvider.notifier)
        .adopt(ListDensity.fromStorage(raw));
  } catch (_) {}
}

/// Restores saved [ListDensity] into [listDensityProvider] via [WidgetRef].
Future<void> restoreListDensityWithRef(WidgetRef ref) async {
  try {
    final raw = await core.getSetting(key: SettingKeys.listDensity);
    if (raw == null) return;
    ref.read(listDensityProvider.notifier).adopt(ListDensity.fromStorage(raw));
  } catch (_) {}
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

/// 音频输出设备与模式的核心边界（可在单元测试中替换）。
class PlaybackOutputGateway {
  const PlaybackOutputGateway({
    this.playbackSnapshot = core.playbackSnapshot,
    this.listOutputDevices = core.listOutputDevices,
    this.setOutputDevice = _defaultSetOutputDevice,
    this.setOutputMode = _defaultSetOutputMode,
    this.getSetting = _defaultGetSetting,
    this.setSetting = _defaultSetSetting,
  });

  final PlaybackSnapshotDto Function() playbackSnapshot;
  final List<OutputDeviceDto> Function() listOutputDevices;
  final void Function(String? deviceId) setOutputDevice;
  final OutputModeDto Function(OutputModeDto mode) setOutputMode;
  final Future<String?> Function(String key) getSetting;
  final Future<void> Function(String key, String value) setSetting;

  static void _defaultSetOutputDevice(String? deviceId) =>
      core.setOutputDevice(deviceId: deviceId);

  static OutputModeDto _defaultSetOutputMode(OutputModeDto mode) =>
      core.setOutputMode(mode: mode);

  static Future<String?> _defaultGetSetting(String key) =>
      core.getSetting(key: key);

  static Future<void> _defaultSetSetting(String key, String value) =>
      core.setSetting(key: key, value: value);
}

final playbackOutputGatewayProvider = Provider<PlaybackOutputGateway>(
  (_) => const PlaybackOutputGateway(),
);

String? _alsaPrefixFamily(String id) {
  if (!id.startsWith('alsa:')) return null;
  final secondColon = id.indexOf(':', 5);
  return secondColon == -1 ? null : id.substring(0, secondColon + 1);
}

/// 先按精确 `id` 匹配；若未命中（例如重启后 Linux ALSA `CARD=N` 索引变化），
/// 再按显示名称回退并优先保留相同的 ALSA PCM 前缀家族。
OutputDeviceDto? _matchSavedDevice(
  List<OutputDeviceDto> devices,
  String? savedId,
  String? savedName,
) {
  if (savedId == null || savedId.isEmpty) return null;
  final exact = devices.where((d) => d.id == savedId).firstOrNull;
  if (exact != null) return exact;
  if (savedName == null || savedName.trim().isEmpty) return null;
  final nameMatches = devices.where((d) => d.name == savedName).toList();
  if (nameMatches.isEmpty) return null;
  final family = _alsaPrefixFamily(savedId);
  if (family != null) {
    final sameFamily = nameMatches
        .where((d) => _alsaPrefixFamily(d.id) == family)
        .toList();
    if (sameFamily.isNotEmpty) return sameFamily.first;
  }
  return nameMatches.first;
}

/// 启动时 DAC 尚未就绪时的有界重探延迟序列。
final playbackOutputRetryDelaysProvider = Provider<List<Duration>>(
  (_) => const [Duration(milliseconds: 750), Duration(milliseconds: 2000)],
);

/// 输出设备与输出模式。
final playbackOutputProvider =
    NotifierProvider<PlaybackOutputNotifier, PlaybackOutputState>(
      PlaybackOutputNotifier.new,
    );

class PlaybackOutputNotifier extends Notifier<PlaybackOutputState> {
  bool _userEdited = false;
  int _refreshGeneration = 0;
  String? _savedDeviceId;
  String? _savedDeviceName;
  String? _savedMode;
  bool _savedSettingsLoaded = false;
  String? _pendingDeviceId;
  bool _hasPendingDevice = false;
  OutputModeDto? _pendingMode;
  Timer? _retryTimer;
  int _retryAttempt = 0;

  PlaybackOutputGateway get _gateway => ref.read(playbackOutputGatewayProvider);

  @override
  PlaybackOutputState build() {
    ref.onDispose(_cancelRetry);
    return _read();
  }

  void _cancelRetry() {
    _retryTimer?.cancel();
    _retryTimer = null;
  }

  void _scheduleStartupRetry() {
    _cancelRetry();
    final delays = ref.read(playbackOutputRetryDelaysProvider);
    if (_retryAttempt >= delays.length) return;
    final delay = delays[_retryAttempt++];
    _retryTimer = Timer(delay, _onStartupRetry);
  }

  void _onStartupRetry() {
    _retryTimer = null;
    if (!ref.mounted || _userEdited || _hasPendingDevice) return;
    final savedId = _savedDeviceId;
    if (savedId == null || savedId.isEmpty) return;
    try {
      final gateway = _gateway;
      final devices = gateway.listOutputDevices();
      final matched = _matchSavedDevice(devices, savedId, _savedDeviceName);
      if (matched == null) {
        _scheduleStartupRetry();
        return;
      }
      final snapshot = gateway.playbackSnapshot();
      _applyMatchedSavedDevice(
        gateway: gateway,
        devices: devices,
        matched: matched,
        savedId: savedId,
        savedMode: _savedMode,
        fallbackMode: snapshot.outputMode,
      );
    } catch (_) {
      _scheduleStartupRetry();
    }
  }

  void _persistMatchedShift({
    required PlaybackOutputGateway gateway,
    required OutputDeviceDto matched,
    required String savedId,
  }) {
    if (matched.id != savedId) {
      _savedDeviceId = matched.id;
      _savedDeviceName = matched.name;
      unawaited(
        gateway
            .setSetting(SettingKeys.outputDevice, matched.id)
            .catchError((Object _) {}),
      );
      unawaited(
        gateway
            .setSetting(SettingKeys.outputDeviceName, matched.name)
            .catchError((Object _) {}),
      );
    } else if (_savedDeviceName == null || _savedDeviceName!.isEmpty) {
      _savedDeviceName = matched.name;
      unawaited(
        gateway
            .setSetting(SettingKeys.outputDeviceName, matched.name)
            .catchError((Object _) {}),
      );
    }
  }

  void _applyMatchedSavedDevice({
    required PlaybackOutputGateway gateway,
    required List<OutputDeviceDto> devices,
    required OutputDeviceDto matched,
    required String savedId,
    required String? savedMode,
    required OutputModeDto fallbackMode,
    bool force = false,
  }) {
    _cancelRetry();
    _retryAttempt = 0;
    gateway.setOutputDevice(matched.id);
    _pendingDeviceId = matched.id;
    _hasPendingDevice = true;
    var effectiveMode = fallbackMode;
    if (savedMode == OutputModeDto.exclusive.name &&
        matched.supportsExclusive) {
      effectiveMode = gateway.setOutputMode(OutputModeDto.exclusive);
      _pendingMode = effectiveMode;
    } else if (force && savedMode == OutputModeDto.shared.name) {
      effectiveMode = gateway.setOutputMode(OutputModeDto.shared);
      _pendingMode = effectiveMode;
    }
    _persistMatchedShift(gateway: gateway, matched: matched, savedId: savedId);
    adoptRestored(
      devices: devices,
      selectedDeviceId: matched.id,
      mode: effectiveMode,
      force: force,
    );
  }

  PlaybackOutputState _read() {
    try {
      final gateway = _gateway;
      final snapshot = gateway.playbackSnapshot();
      return PlaybackOutputState(
        devices: gateway.listOutputDevices(),
        selectedDeviceId: snapshot.outputDevice,
        mode: snapshot.outputMode,
      );
    } catch (e) {
      return PlaybackOutputState(error: e);
    }
  }

  void refresh() {
    final next = _read();
    if (next.error != null) {
      state = next;
      return;
    }

    var effectiveDeviceId = next.selectedDeviceId;
    var effectiveMode = next.mode;

    if (_hasPendingDevice) {
      if (next.selectedDeviceId == _pendingDeviceId ||
          (_pendingDeviceId != null &&
              !next.devices.any((d) => d.id == _pendingDeviceId))) {
        _hasPendingDevice = false;
      } else {
        effectiveDeviceId = _pendingDeviceId;
      }
    }
    if (_pendingMode != null) {
      if (next.mode == _pendingMode) {
        _pendingMode = null;
      } else {
        effectiveMode = _pendingMode!;
      }
    }

    // 若启动时外接 DAC 尚未就绪导致引擎停在系统默认，后续接上 DAC 并刷新时
    // 优先使用已缓存的保存设置同步重连，避免 PlayerBar 立即读到旧状态。
    if (effectiveDeviceId == null &&
        !_userEdited &&
        !_hasPendingDevice &&
        next.devices.isNotEmpty) {
      if (_savedSettingsLoaded) {
        final savedId = _savedDeviceId;
        if (savedId != null && savedId.isNotEmpty) {
          final matched = _matchSavedDevice(
            next.devices,
            savedId,
            _savedDeviceName,
          );
          if (matched != null) {
            _applyMatchedSavedDevice(
              gateway: _gateway,
              devices: next.devices,
              matched: matched,
              savedId: savedId,
              savedMode: _savedMode,
              fallbackMode: effectiveMode,
            );
            return;
          }
        }
      } else {
        state = PlaybackOutputState(
          devices: next.devices,
          selectedDeviceId: effectiveDeviceId,
          mode: effectiveMode,
        );
        final generation = ++_refreshGeneration;
        unawaited(_reapplySavedIfReconnected(next.devices, generation));
        return;
      }
    }

    state = PlaybackOutputState(
      devices: next.devices,
      selectedDeviceId: effectiveDeviceId,
      mode: effectiveMode,
    );
  }

  Future<void> _reapplySavedIfReconnected(
    List<OutputDeviceDto> devices,
    int generation,
  ) async {
    try {
      final gateway = _gateway;
      final savedId = await gateway.getSetting(SettingKeys.outputDevice);
      final savedName = await gateway.getSetting(SettingKeys.outputDeviceName);
      final savedMode = await gateway.getSetting(SettingKeys.outputMode);
      if (!ref.mounted || _userEdited || generation != _refreshGeneration) {
        return;
      }
      _savedDeviceId = savedId ?? '';
      _savedDeviceName = savedName ?? '';
      _savedMode = savedMode;
      _savedSettingsLoaded = true;
      if (savedId == null || savedId.isEmpty) return;
      final matched = _matchSavedDevice(devices, savedId, savedName);
      if (matched == null) return;
      _applyMatchedSavedDevice(
        gateway: gateway,
        devices: devices,
        matched: matched,
        savedId: savedId,
        savedMode: savedMode,
        fallbackMode: state.mode,
      );
    } catch (_) {}
  }

  /// 同步启动恢复（或备份恢复）得到的输出设备与模式到界面状态，避免首帧缓存停在
  /// 「跟随系统默认」直到手动刷新才更新。
  void adoptRestored({
    required List<OutputDeviceDto> devices,
    required String? selectedDeviceId,
    required OutputModeDto mode,
    bool force = false,
  }) {
    if (!force && _userEdited) {
      state = state.copyWith(devices: devices);
      return;
    }
    state = PlaybackOutputState(
      devices: devices,
      selectedDeviceId: selectedDeviceId,
      mode: mode,
    );
  }

  /// 把已保存的输出设备 / 模式恢复到核心，并立即对齐 [playbackOutputProvider] 状态。
  /// 设备当前不在线时保持系统默认且不覆盖已保存的设备 ID，失败静默。
  Future<void> restoreSaved({bool force = false}) async {
    try {
      final gateway = _gateway;
      final savedId = await gateway.getSetting(SettingKeys.outputDevice);
      final savedName = await gateway.getSetting(SettingKeys.outputDeviceName);
      final savedMode = await gateway.getSetting(SettingKeys.outputMode);
      if (!ref.mounted) return;
      final devices = gateway.listOutputDevices();
      if (!force && _userEdited) {
        state = state.copyWith(devices: devices);
        return;
      }
      _savedDeviceId = savedId ?? '';
      _savedDeviceName = savedName ?? '';
      _savedMode = savedMode;
      _savedSettingsLoaded = true;

      final snapshot = gateway.playbackSnapshot();
      final matched = _matchSavedDevice(devices, savedId, savedName);

      if (matched != null && savedId != null) {
        _applyMatchedSavedDevice(
          gateway: gateway,
          devices: devices,
          matched: matched,
          savedId: savedId,
          savedMode: savedMode,
          fallbackMode: snapshot.outputMode,
          force: force,
        );
        return;
      }

      final snapId = _hasPendingDevice
          ? _pendingDeviceId
          : snapshot.outputDevice;
      String? effectiveDeviceId =
          (snapId != null && devices.any((d) => d.id == snapId))
          ? snapId
          : null;
      if (force && (savedId == null || savedId.isEmpty)) {
        _cancelRetry();
        _retryAttempt = 0;
        gateway.setOutputDevice(null);
        _pendingDeviceId = null;
        _hasPendingDevice = true;
        effectiveDeviceId = null;
      }

      var effectiveMode = _pendingMode ?? snapshot.outputMode;
      final targetDevice = devices.where((d) => d.isDefault).firstOrNull;
      if (savedMode == OutputModeDto.exclusive.name &&
          targetDevice?.supportsExclusive == true) {
        effectiveMode = gateway.setOutputMode(OutputModeDto.exclusive);
        _pendingMode = effectiveMode;
      } else if (force && savedMode == OutputModeDto.shared.name) {
        effectiveMode = gateway.setOutputMode(OutputModeDto.shared);
        _pendingMode = effectiveMode;
      }

      adoptRestored(
        devices: devices,
        selectedDeviceId: effectiveDeviceId,
        mode: effectiveMode,
        force: force,
      );

      if (!force && !_userEdited && savedId != null && savedId.isNotEmpty) {
        _scheduleStartupRetry();
      }
    } catch (_) {}
  }

  /// 切换输出设备（`null` = 跟随系统）。失败时抛出核心错误。
  Future<void> selectDevice(String? id) async {
    final gateway = _gateway;
    final deviceName = id == null
        ? ''
        : (state.devices.where((d) => d.id == id).firstOrNull?.name ??
              gateway
                  .listOutputDevices()
                  .where((d) => d.id == id)
                  .firstOrNull
                  ?.name ??
              '');
    gateway.setOutputDevice(id);
    _cancelRetry();
    _userEdited = true;
    _refreshGeneration++;
    _savedDeviceId = id ?? '';
    _savedDeviceName = deviceName;
    _savedSettingsLoaded = true;
    _pendingDeviceId = id;
    _hasPendingDevice = true;
    state = id == null
        ? state.copyWith(clearSelected: true)
        : state.copyWith(selectedDeviceId: id);
    // 新设备不支持独占时退回共享。Android 上独占就是 USB 直出，核心会忽略这个请求
    // 并返回仍在使用的模式（见 [setMode]），所以不会和 USB 开关矛盾。
    if (state.mode == OutputModeDto.exclusive && !state.exclusiveSupported) {
      await setMode(OutputModeDto.shared);
    }
    await gateway.setSetting(SettingKeys.outputDevice, id ?? '');
    await gateway.setSetting(SettingKeys.outputDeviceName, deviceName);
  }

  /// 切换输出模式。失败时抛出核心错误。
  ///
  /// 核心返回实际使用的模式（Android 上由 USB DAC 直出开关决定），界面以它为准；
  /// 请求被拒时不改写保存的设置。
  Future<void> setMode(OutputModeDto mode) async {
    final gateway = _gateway;
    _cancelRetry();
    _userEdited = true;
    _refreshGeneration++;
    final effective = gateway.setOutputMode(mode);
    _pendingMode = effective;
    state = state.copyWith(mode: effective);
    if (effective != mode) return;
    _savedMode = mode.name;
    _savedSettingsLoaded = true;
    await gateway.setSetting(SettingKeys.outputMode, mode.name);
  }

  /// 别处（USB DAC 直出开关）已经让核心换了模式：只同步界面。
  void adoptMode(OutputModeDto mode) {
    if (state.mode != mode) state = state.copyWith(mode: mode);
  }
}

/// 启动时把上次保存的输出设备 / 模式交回核心，并立即同步到 [playbackOutputProvider]。
/// 设备已经不存在时跟随系统默认。失败静默。
Future<void> restorePlaybackOutput([ProviderContainer? container]) async {
  if (container != null) {
    await container.read(playbackOutputProvider.notifier).restoreSaved();
    return;
  }
  try {
    final deviceId = await core.getSetting(key: SettingKeys.outputDevice);
    final deviceName = await core.getSetting(key: SettingKeys.outputDeviceName);
    final devices = core.listOutputDevices();
    final device = _matchSavedDevice(devices, deviceId, deviceName);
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

/// 在界面中（例如恢复备份后）把已保存的输出设备 / 模式重新应用到核心与界面状态。
Future<void> restorePlaybackOutputWithRef(WidgetRef ref, {bool force = true}) =>
    ref.read(playbackOutputProvider.notifier).restoreSaved(force: force);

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
