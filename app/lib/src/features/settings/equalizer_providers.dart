// 均衡器页面状态：读取 / 保存核心设置，滑杆变化做短节流后写回（PLY-04）。

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../bridge/core_api.dart' as core;
import '../../bridge/dto.dart';
import 'peq_models.dart';

/// 10 段中心频率（Hz），顺序必须和 Rust 侧一致。
const equalizerBandFrequenciesHz = <double>[
  31,
  62,
  125,
  250,
  500,
  1000,
  2000,
  4000,
  8000,
  16000,
];

/// 频段数。
const equalizerBandCount = 10;

/// 增益下限（dB）。
const equalizerMinGainDb = -12.0;

/// 增益上限（dB）。
const equalizerMaxGainDb = 12.0;

/// 频段显示标签。
String equalizerBandLabel(int index) {
  final hz = equalizerBandFrequenciesHz[index];
  if (hz >= 1000) {
    final k = hz / 1000;
    return k == k.roundToDouble()
        ? '${k.round()}k'
        : '${k.toStringAsFixed(1)}k';
  }
  return hz.round().toString();
}

/// 可持久化的均衡器状态。
@immutable
class EqualizerState {
  const EqualizerState({
    required this.enabled,
    required this.preampDb,
    required this.bandsDb,
    required this.presets,
    this.presetId,
    this.saveError,
  });

  /// 从核心 DTO 映射；长度不足补 0，越界钳制，未知预设视为自定义。
  factory EqualizerState.fromDto(
    EqualizerDto dto,
    List<EqualizerPresetDto> presets,
  ) {
    final bands = List<double>.generate(equalizerBandCount, (index) {
      final value = index < dto.bandsDb.length ? dto.bandsDb[index] : 0.0;
      return _clamp(value);
    });
    final presetExists =
        dto.preset != null && presets.any((preset) => preset.id == dto.preset);
    return EqualizerState(
      enabled: dto.enabled,
      preampDb: _clamp(dto.preampDb),
      bandsDb: List<double>.unmodifiable(bands),
      presets: List<EqualizerPresetDto>.unmodifiable(presets),
      presetId: presetExists ? dto.preset : null,
    );
  }

  /// 是否启用。
  final bool enabled;

  /// 前级增益（dB）。
  final double preampDb;

  /// 10 段增益（dB）。
  final List<double> bandsDb;

  /// 内置预设。
  final List<EqualizerPresetDto> presets;

  /// 当前预设 ID；`null` = 自定义。
  final String? presetId;

  /// 最近一次保存失败（页面显示用）。
  final Object? saveError;

  /// 当前预设对象。
  EqualizerPresetDto? get currentPreset {
    final id = presetId;
    if (id == null) return null;
    for (final preset in presets) {
      if (preset.id == id) return preset;
    }
    return null;
  }

  /// 是否完全平直。
  bool get isFlat =>
      preampDb.abs() < 0.001 && bandsDb.every((gain) => gain.abs() < 0.001);

  EqualizerState copyWith({
    bool? enabled,
    double? preampDb,
    List<double>? bandsDb,
    String? presetId,
    bool clearPreset = false,
    Object? saveError,
    bool clearSaveError = false,
  }) => EqualizerState(
    enabled: enabled ?? this.enabled,
    preampDb: preampDb ?? this.preampDb,
    bandsDb: bandsDb ?? this.bandsDb,
    presets: presets,
    presetId: clearPreset ? null : (presetId ?? this.presetId),
    saveError: clearSaveError ? null : (saveError ?? this.saveError),
  );

  /// 手动调整 preamp：视为自定义，不再显示旧预设。
  EqualizerState withPreamp(double value) => copyWith(
    preampDb: _clamp(value),
    clearPreset: true,
    clearSaveError: true,
  );

  /// 手动调整某一段：视为自定义。
  EqualizerState withBand(int index, double value) {
    if (index < 0 || index >= equalizerBandCount) return this;
    final bands = List<double>.of(bandsDb);
    bands[index] = _clamp(value);
    return copyWith(
      bandsDb: List<double>.unmodifiable(bands),
      clearPreset: true,
      clearSaveError: true,
    );
  }

  /// 应用一个内置预设（不自动改变启用开关）。
  EqualizerState withPreset(EqualizerPresetDto preset) {
    final bands = List<double>.generate(equalizerBandCount, (index) {
      final value = index < preset.bandsDb.length ? preset.bandsDb[index] : 0.0;
      return _clamp(value);
    });
    return copyWith(
      preampDb: _clamp(preset.preampDb),
      bandsDb: List<double>.unmodifiable(bands),
      presetId: preset.id,
      clearSaveError: true,
    );
  }

  /// 重置为平直曲线（保留启用开关）。
  EqualizerState flattened() => copyWith(
    preampDb: 0,
    bandsDb: List<double>.unmodifiable(
      List<double>.filled(equalizerBandCount, 0),
    ),
    clearPreset: true,
    clearSaveError: true,
  );

  EqualizerState withEnabled(bool value) =>
      copyWith(enabled: value, clearSaveError: true);

  EqualizerState withSaveError(Object? error) => error == null
      ? copyWith(clearSaveError: true)
      : copyWith(saveError: error);

  /// 转成 FFI DTO。
  EqualizerDto toDto() => EqualizerDto(
    enabled: enabled,
    preampDb: preampDb,
    bandsDb: Float32List.fromList(bandsDb),
    preset: presetId,
  );
}

double _clamp(double value) {
  if (value.isNaN) return 0;
  if (value < equalizerMinGainDb) return equalizerMinGainDb;
  if (value > equalizerMaxGainDb) return equalizerMaxGainDb;
  return value;
}

/// 核心读写入口；测试可覆盖这个 provider 注入假的资料库。
class EqualizerRepository {
  const EqualizerRepository();

  /// 读取设置和预设目录。
  ///
  /// 10 段 GEQ 与 PEQ 在核心里是两条独立开关；界面上的「启用均衡器」是两者的
  /// 总开关：PEQ 模式下核心只会启用 PEQ（GEQ 保持关闭），所以总开关取二者之或。
  /// 若读到旧版本遗留的「GEQ 与 PEQ 同时启用」状态，立即关闭 GEQ 以免串联叠加。
  Future<EqualizerState> load() async {
    final dto = await core.equalizer();
    final presets = core.equalizerPresets();
    final state = EqualizerState.fromDto(dto, presets);
    ParametricEqDto? peq;
    try {
      peq = await core.parametricEq();
    } catch (_) {}
    if (peq == null || !peq.enabled) return state;
    if (dto.enabled) {
      try {
        await save(state.copyWith(enabled: false));
      } catch (_) {}
    }
    return state.copyWith(enabled: true);
  }

  /// 保存（Rust 侧还会再钳制一次）。
  Future<void> save(EqualizerState state) =>
      core.setEqualizer(settings: state.toDto());

  /// 保存并立即应用 PEQ 设置。
  Future<void> saveParametric(ParametricEqDto settings) =>
      core.setParametricEq(settings: settings);

  /// 交给 Rust 解析并激活 AutoEQ 文本；失败返回 `null`。
  Future<List<PeqBand>?> importAutoEq(String rawText, {String? name}) =>
      importAutoEqToCore(rawText, name: name);
}

/// 核心读写入口。
final equalizerRepositoryProvider = Provider<EqualizerRepository>(
  (ref) => const EqualizerRepository(),
);

/// 均衡器状态。
final equalizerProvider =
    AsyncNotifierProvider<EqualizerNotifier, EqualizerState>(
      EqualizerNotifier.new,
    );

/// 均衡器状态控制器：滑杆变化先更新界面，150 ms 没有新变化后再跨 FFI 保存。
class EqualizerNotifier extends AsyncNotifier<EqualizerState> {
  Timer? _debounce;
  bool _saving = false;
  bool _dirty = false;

  @override
  Future<EqualizerState> build() async {
    ref.onDispose(() => _debounce?.cancel());
    return ref.read(equalizerRepositoryProvider).load();
  }

  /// 重新从核心读取（加载失败后的重试）。
  Future<void> reload() async {
    state = const AsyncLoading<EqualizerState>();
    state = await AsyncValue.guard(
      () => ref.read(equalizerRepositoryProvider).load(),
    );
  }

  /// 启用 / 停用，立即按当前编辑模式同步 GEQ / PEQ（二者互斥）。
  Future<void> setEnabled(bool enabled) async {
    final current = state.value;
    if (current == null) return;
    state = AsyncData(current.withEnabled(enabled));
    await syncModeToCore();
  }

  /// 按 [peqConfigProvider] 的编辑模式把 GEQ 与 PEQ **互斥**地同步到核心：
  ///
  /// - 参数模式：先关闭核心 GEQ（保留其频段数值），再按总开关启用 PEQ；
  /// - 图形模式：先关闭核心 PEQ，再按总开关启用 GEQ。
  ///
  /// 始终「先关后开」，核心任何时刻都不会同时运行两套均衡器。
  Future<void> syncModeToCore() async {
    final peq = ref.read(peqConfigProvider);
    final enabled = state.value?.enabled ?? false;
    final repository = ref.read(equalizerRepositoryProvider);
    Future<void> syncPeq() async {
      try {
        await repository.saveParametric(
          peqConfigToDto(peq, eqEnabled: enabled),
        );
      } catch (_) {}
    }

    if (peq.mode == EqEditorMode.parametric) {
      await saveNow();
      await syncPeq();
    } else {
      await syncPeq();
      await saveNow();
    }
  }

  /// 应用 AutoEQ 导入：优先由 Rust 解析并激活 PEQ，并把编辑模式切到参数均衡。
  ///
  /// 只有 Rust 导入失败时才把曲线近似投影到 10 段 GEQ 作为后备数值；无论哪种情况，
  /// 最后都经 [syncModeToCore] 同步，确保核心不会把 GEQ 与 PEQ 串联叠加（曾导致
  /// preamp 与曲线都被应用两次）。
  Future<void> applyAutoEqImport({
    required String rawText,
    required AutoEqParseResult parsed,
    String? profileName,
  }) async {
    final peqNotifier = ref.read(peqConfigProvider.notifier);
    if (ref.read(peqConfigProvider).mode != EqEditorMode.parametric) {
      await peqNotifier.setMode(EqEditorMode.parametric);
    }
    // 先把核心 GEQ 关掉，避免 importAutoEq 立即激活 PEQ 的瞬间两套均衡器重叠。
    await saveNow();

    List<PeqBand>? rustBands;
    try {
      rustBands = await ref
          .read(equalizerRepositoryProvider)
          .importAutoEq(rawText, name: profileName);
    } catch (_) {}
    final rustOk = rustBands != null && rustBands.isNotEmpty;
    final bands = rustOk ? rustBands : parsed.bands;

    await peqNotifier.setBands(
      bands,
      preampDb: parsed.preampDb,
      profileName: profileName,
    );

    if (!rustOk) {
      final current = state.value;
      if (current != null) {
        final approx = approximateGraphic10Bands(bands);
        var next = current.withPreamp(parsed.preampDb);
        for (var i = 0; i < equalizerBandCount; i++) {
          next = next.withBand(i, approx[i]);
        }
        _debounce?.cancel();
        _debounce = null;
        state = AsyncData(next);
      }
    }
    await syncModeToCore();
  }

  /// 修改 preamp，节流保存。
  void setPreamp(double value) {
    final current = state.value;
    if (current == null) return;
    state = AsyncData(current.withPreamp(value));
    _scheduleSave();
  }

  /// 修改某一段增益，节流保存。
  void setBand(int index, double value) {
    final current = state.value;
    if (current == null) return;
    state = AsyncData(current.withBand(index, value));
    _scheduleSave();
  }

  /// 应用预设，立即保存。
  Future<void> applyPreset(String presetId) async {
    final current = state.value;
    if (current == null) return;
    EqualizerPresetDto? selected;
    for (final preset in current.presets) {
      if (preset.id == presetId) {
        selected = preset;
        break;
      }
    }
    if (selected == null) return;
    state = AsyncData(current.withPreset(selected));
    await saveNow();
  }

  /// 重置为平直曲线，立即保存。
  Future<void> resetFlat() async {
    final current = state.value;
    if (current == null) return;
    state = AsyncData(current.flattened());
    await saveNow();
  }

  /// 取消等待中的节流并立刻保存当前值。
  Future<void> saveNow() async {
    _debounce?.cancel();
    _debounce = null;
    await _save();
  }

  void _scheduleSave() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 150), () {
      _debounce = null;
      unawaited(_save());
    });
  }

  Future<void> _save() async {
    if (_saving) {
      _dirty = true;
      return;
    }
    _saving = true;
    try {
      do {
        _dirty = false;
        final current = state.value;
        if (current == null) return;
        // PEQ 模式下核心 GEQ 必须保持关闭，避免与 PEQ 串联叠加两遍。
        final graphicActive =
            ref.read(peqConfigProvider).mode == EqEditorMode.graphic;
        final toCore = graphicActive || !current.enabled
            ? current
            : current.copyWith(enabled: false);
        try {
          await ref.read(equalizerRepositoryProvider).save(toCore);
          final latest = state.value;
          if (latest != null) {
            state = AsyncData(latest.withSaveError(null));
          }
        } catch (error) {
          final latest = state.value;
          if (latest != null) {
            state = AsyncData(latest.withSaveError(error));
          }
        }
      } while (_dirty);
    } finally {
      _saving = false;
    }
  }
}

/// 将前端 [PeqFilterType] 映射为 Rust FFI [ParametricEqFilterKindDto]。
ParametricEqFilterKindDto peqFilterKindToDto(PeqFilterType type) =>
    switch (type) {
      PeqFilterType.peaking => ParametricEqFilterKindDto.peaking,
      PeqFilterType.lowShelf => ParametricEqFilterKindDto.lowShelf,
      PeqFilterType.highShelf => ParametricEqFilterKindDto.highShelf,
      PeqFilterType.lowPass => ParametricEqFilterKindDto.lowPass,
      PeqFilterType.highPass => ParametricEqFilterKindDto.highPass,
    };

/// 将 Rust FFI [ParametricEqFilterKindDto] 映射回前端 [PeqFilterType]。
PeqFilterType peqFilterKindFromDto(ParametricEqFilterKindDto kind) =>
    switch (kind) {
      ParametricEqFilterKindDto.peaking => PeqFilterType.peaking,
      ParametricEqFilterKindDto.lowShelf => PeqFilterType.lowShelf,
      ParametricEqFilterKindDto.highShelf => PeqFilterType.highShelf,
      ParametricEqFilterKindDto.lowPass => PeqFilterType.lowPass,
      ParametricEqFilterKindDto.highPass => PeqFilterType.highPass,
    };

/// 将前端 [PeqConfig] 转为 Rust [ParametricEqDto]；仅参数模式且总开关打开时启用。
ParametricEqDto peqConfigToDto(PeqConfig config, {required bool eqEnabled}) =>
    ParametricEqDto(
      enabled: eqEnabled && config.mode == EqEditorMode.parametric,
      preampDb: config.preampDb,
      filters: [
        for (final band in config.bands)
          ParametricEqFilterDto(
            enabled: band.enabled,
            kind: peqFilterKindToDto(band.type),
            frequencyHz: band.freqHz,
            gainDb: band.gainDb,
            q: band.q,
          ),
      ],
      name: config.profileName,
    );

/// 将前端 [PeqConfig] 实时同步到播放引擎（只改 PEQ；切换模式 / 总开关请用
/// [EqualizerNotifier.syncModeToCore] 以保证 GEQ 与 PEQ 互斥）。
Future<void> syncPeqToCore(PeqConfig config, {required bool eqEnabled}) async {
  try {
    await core.setParametricEq(
      settings: peqConfigToDto(config, eqEnabled: eqEnabled),
    );
  } catch (_) {}
}

/// 优先调用 Rust `importAutoeqParametricEq` 解析并立即激活 AutoEQ 文本；
/// 测试环境未初始化 Rust FFI 时返回 `null` 以便回落到本地纯 Dart 解析结果。
Future<List<PeqBand>?> importAutoEqToCore(
  String rawText, {
  String? name,
}) async {
  try {
    final dto = await core.importAutoeqParametricEq(text: rawText, name: name);
    return [
      for (final f in dto.filters)
        PeqBand(
          enabled: f.enabled,
          type: peqFilterKindFromDto(f.kind),
          freqHz: f.frequencyHz,
          gainDb: f.gainDb,
          q: f.q,
        ),
    ];
  } catch (_) {
    return null;
  }
}

/// 将按输出设备 EQ 配置同步保存到 Rust 核心（切换设备时引擎会自动加载）。
Future<void> saveDeviceEqProfileToCore(
  DeviceEqProfile profile, {
  required bool eqEnabled,
}) async {
  final dto = DeviceEqProfileDto(
    deviceId: profile.deviceId,
    deviceName: profile.deviceName,
    graphic: EqualizerDto(
      enabled: eqEnabled && profile.mode == EqEditorMode.graphic,
      preampDb: profile.preampDb,
      bandsDb: Float32List.fromList(profile.graphicBandsDb),
      preset: profile.presetId,
    ),
    parametric: ParametricEqDto(
      enabled: eqEnabled && profile.mode == EqEditorMode.parametric,
      preampDb: profile.preampDb,
      filters: [
        for (final band in profile.peqBands)
          ParametricEqFilterDto(
            enabled: band.enabled,
            kind: peqFilterKindToDto(band.type),
            frequencyHz: band.freqHz,
            gainDb: band.gainDb,
            q: band.q,
          ),
      ],
      name: profile.deviceName,
    ),
  );
  try {
    await core.setDeviceEqProfile(profile: dto);
  } catch (_) {}
}

/// 从 Rust 核心移除某个输出设备的专属 EQ 配置。
Future<void> removeDeviceEqProfileFromCore(String deviceId) async {
  try {
    await core.removeDeviceEqProfile(deviceId: deviceId);
  } catch (_) {}
}

/// 通知 Rust 核心按输出设备 ID 立即应用对应专属 EQ 配置。
Future<bool> applyDeviceEqProfileInCore(String? deviceId) async {
  try {
    return await core.applyDeviceEqProfile(deviceId: deviceId);
  } catch (_) {
    return false;
  }
}
