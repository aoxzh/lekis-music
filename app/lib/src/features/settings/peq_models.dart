// 参数均衡器（PEQ）数据模型、AutoEQ `.txt` 解析器、幅频响应计算与按设备配置持久化。

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../bridge/core_api.dart' as core;
import '../../l10n/app_l10n.dart';
import 'equalizer_providers.dart';
import 'settings_providers.dart';

/// 均衡器编辑模式：10 段图形或参数均衡（PEQ）。
enum EqEditorMode { graphic, parametric }

/// 参数均衡器双二阶（biquad）滤波器类型。
enum PeqFilterType {
  peaking('PK'),
  lowShelf('LS'),
  highShelf('HS'),
  lowPass('LP'),
  highPass('HP');

  const PeqFilterType(this.code);

  final String code;

  String label(L10n l10n) => switch (this) {
    PeqFilterType.peaking => l10n.pick(
      '峰值 (PK)',
      'Peaking (PK)',
      zhTw: '峰值 (PK)',
      ja: 'ピーキング (PK)',
    ),
    PeqFilterType.lowShelf => l10n.pick(
      '低频搁架 (LS)',
      'Low Shelf (LS)',
      zhTw: '低頻擱架 (LS)',
      ja: 'ローシェルフ (LS)',
    ),
    PeqFilterType.highShelf => l10n.pick(
      '高频搁架 (HS)',
      'High Shelf (HS)',
      zhTw: '高頻擱架 (HS)',
      ja: 'ハイシェルフ (HS)',
    ),
    PeqFilterType.lowPass => l10n.pick(
      '低通 (LP)',
      'Low Pass (LP)',
      zhTw: '低通 (LP)',
      ja: 'ローパス (LP)',
    ),
    PeqFilterType.highPass => l10n.pick(
      '高通 (HP)',
      'High Pass (HP)',
      zhTw: '高通 (HP)',
      ja: 'ハイパス (HP)',
    ),
  };

  static PeqFilterType fromCode(String raw) {
    final upper = raw.trim().toUpperCase();
    return switch (upper) {
      'LS' || 'LSC' || 'LOWSHELF' => PeqFilterType.lowShelf,
      'HS' || 'HSC' || 'HIGHSHELF' => PeqFilterType.highShelf,
      'LP' || 'LPQ' || 'LOWPASS' => PeqFilterType.lowPass,
      'HP' || 'HPQ' || 'HIGHPASS' => PeqFilterType.highPass,
      _ => PeqFilterType.peaking,
    };
  }
}

/// 单个参数均衡器频段。
@immutable
class PeqBand {
  const PeqBand({
    this.enabled = true,
    this.type = PeqFilterType.peaking,
    required this.freqHz,
    required this.gainDb,
    this.q = 1.41,
  });

  final bool enabled;
  final PeqFilterType type;
  final double freqHz;
  final double gainDb;
  final double q;

  PeqBand copyWith({
    bool? enabled,
    PeqFilterType? type,
    double? freqHz,
    double? gainDb,
    double? q,
  }) => PeqBand(
    enabled: enabled ?? this.enabled,
    type: type ?? this.type,
    freqHz: (freqHz ?? this.freqHz).clamp(20.0, 20000.0),
    gainDb: (gainDb ?? this.gainDb).clamp(-18.0, 18.0),
    q: (q ?? this.q).clamp(0.1, 18.0),
  );

  Map<String, Object> toJson() => {
    'enabled': enabled,
    'type': type.code,
    'freqHz': freqHz,
    'gainDb': gainDb,
    'q': q,
  };

  static PeqBand? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final freq = (raw['freqHz'] as num?)?.toDouble();
    final gain = (raw['gainDb'] as num?)?.toDouble();
    if (freq == null || gain == null) return null;
    return PeqBand(
      enabled: raw['enabled'] != false,
      type: PeqFilterType.fromCode('${raw['type'] ?? 'PK'}'),
      freqHz: freq.clamp(20.0, 20000.0),
      gainDb: gain.clamp(-18.0, 18.0),
      q: ((raw['q'] as num?)?.toDouble() ?? 1.41).clamp(0.1, 18.0),
    );
  }
}

/// 持久化参数均衡器配置。
@immutable
class PeqConfig {
  const PeqConfig({
    this.mode = EqEditorMode.graphic,
    this.preampDb = 0.0,
    this.bands = const [],
    this.profileName,
  });

  final EqEditorMode mode;
  final double preampDb;
  final List<PeqBand> bands;
  final String? profileName;

  static const List<PeqBand> defaultBands = [
    PeqBand(type: PeqFilterType.lowShelf, freqHz: 105, gainDb: 0, q: 0.71),
    PeqBand(type: PeqFilterType.peaking, freqHz: 250, gainDb: 0, q: 1.41),
    PeqBand(type: PeqFilterType.peaking, freqHz: 1000, gainDb: 0, q: 1.41),
    PeqBand(type: PeqFilterType.peaking, freqHz: 3500, gainDb: 0, q: 1.41),
    PeqBand(type: PeqFilterType.highShelf, freqHz: 10000, gainDb: 0, q: 0.71),
  ];

  PeqConfig copyWith({
    EqEditorMode? mode,
    double? preampDb,
    List<PeqBand>? bands,
    String? profileName,
    bool clearProfileName = false,
  }) => PeqConfig(
    mode: mode ?? this.mode,
    preampDb: (preampDb ?? this.preampDb).clamp(-18.0, 18.0),
    bands: bands ?? this.bands,
    profileName: clearProfileName ? null : (profileName ?? this.profileName),
  );

  String encodeJson() => jsonEncode({
    'mode': mode.name,
    'preampDb': preampDb,
    if (profileName != null) 'profileName': profileName,
    'bands': [for (final b in bands) b.toJson()],
  });

  static PeqConfig decodeJson(String raw) {
    try {
      final map = jsonDecode(raw);
      if (map is! Map) return const PeqConfig(bands: defaultBands);
      final mode = map['mode'] == 'parametric'
          ? EqEditorMode.parametric
          : EqEditorMode.graphic;
      final preamp = ((map['preampDb'] as num?)?.toDouble() ?? 0.0).clamp(
        -18.0,
        18.0,
      );
      final parsedBands = <PeqBand>[];
      final rawBands = map['bands'];
      if (rawBands is List) {
        for (final item in rawBands) {
          final b = PeqBand.fromJson(item);
          if (b != null) parsedBands.add(b);
        }
      }
      return PeqConfig(
        mode: mode,
        preampDb: preamp,
        bands: parsedBands.isEmpty ? defaultBands : parsedBands,
        profileName: map['profileName'] is String
            ? map['profileName'] as String
            : null,
      );
    } catch (_) {
      return const PeqConfig(bands: defaultBands);
    }
  }
}

/// AutoEQ `ParametricEQ.txt` 解析结果。
@immutable
class AutoEqParseResult {
  const AutoEqParseResult({
    required this.preampDb,
    required this.bands,
    this.warnings = const [],
  });

  final double preampDb;
  final List<PeqBand> bands;
  final List<String> warnings;

  bool get isValid => bands.isNotEmpty;
}

final RegExp _autoEqPreamp = RegExp(
  r'^\s*Preamp\s*:\s*([+-]?\d+(?:[.,]\d+)?)\s*dB',
  caseSensitive: false,
);

final RegExp _autoEqFilter = RegExp(
  r'^\s*Filter\s+\d+\s*:\s*(ON|OFF)\s+([A-Z]+)\s+Fc\s+(\d+(?:[.,]\d+)?)\s*Hz(?:\s+Gain\s+([+-]?\d+(?:[.,]\d+)?)\s*dB)?(?:\s+Q\s+(\d+(?:[.,]\d+)?))?',
  caseSensitive: false,
);

/// 解析标准 AutoEQ / EqualizerAPO `ParametricEQ.txt` 文本。
AutoEqParseResult parseAutoEqText(String input) {
  double preamp = 0.0;
  final bands = <PeqBand>[];
  final warnings = <String>[];

  double parseNum(String s) => double.parse(s.replaceAll(',', '.'));

  final lines = input.replaceAll('\r\n', '\n').split('\n');
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i].trim();
    if (line.isEmpty || line.startsWith('#') || line.startsWith('//')) continue;

    final preampMatch = _autoEqPreamp.firstMatch(line);
    if (preampMatch != null) {
      preamp = parseNum(preampMatch.group(1)!).clamp(-18.0, 18.0);
      continue;
    }

    final filterMatch = _autoEqFilter.firstMatch(line);
    if (filterMatch != null) {
      final enabled = filterMatch.group(1)!.toUpperCase() == 'ON';
      final type = PeqFilterType.fromCode(filterMatch.group(2)!);
      final freq = parseNum(filterMatch.group(3)!).clamp(20.0, 20000.0);
      final gain = filterMatch.group(4) != null
          ? parseNum(filterMatch.group(4)!).clamp(-18.0, 18.0)
          : 0.0;
      final q = filterMatch.group(5) != null
          ? parseNum(filterMatch.group(5)!).clamp(0.1, 18.0)
          : 1.41;
      bands.add(
        PeqBand(enabled: enabled, type: type, freqHz: freq, gainDb: gain, q: q),
      );
      continue;
    }

    if (line.toLowerCase().startsWith('filter')) {
      warnings.add('Line ${i + 1}: $line');
    }
  }

  return AutoEqParseResult(preampDb: preamp, bands: bands, warnings: warnings);
}

/// 计算单条参数均衡频段在 [freqHz] 处的近似幅频响应（dB）。
double evaluatePeqBandDb(PeqBand band, double freqHz) {
  if (!band.enabled) return 0.0;
  final ratio = freqHz / band.freqHz;
  if (ratio <= 0) return 0.0;
  final log2Dist = math.log(ratio) / math.ln2;
  switch (band.type) {
    case PeqFilterType.peaking:
      final bwOct = (1.44 / band.q).clamp(0.08, 4.0);
      final x = log2Dist / (bwOct * 0.5);
      return band.gainDb / (1.0 + x * x);
    case PeqFilterType.lowShelf:
      final slope = (band.q * 3.0).clamp(0.8, 8.0);
      return band.gainDb / (1.0 + math.exp(log2Dist * slope));
    case PeqFilterType.highShelf:
      final slope = (band.q * 3.0).clamp(0.8, 8.0);
      return band.gainDb / (1.0 + math.exp(-log2Dist * slope));
    case PeqFilterType.lowPass:
      return log2Dist > 0 ? (-12.0 * log2Dist).clamp(-24.0, 0.0) : 0.0;
    case PeqFilterType.highPass:
      return log2Dist < 0 ? (12.0 * log2Dist).clamp(-24.0, 0.0) : 0.0;
  }
}

/// 将参数均衡频段近似投影到 10 段图形均衡器（31 Hz – 16 kHz）。
List<double> approximateGraphic10Bands(List<PeqBand> bands) {
  return [
    for (final centerHz in equalizerBandFrequenciesHz)
      bands
          .fold<double>(0.0, (sum, b) => sum + evaluatePeqBandDb(b, centerHz))
          .clamp(equalizerMinGainDb, equalizerMaxGainDb),
  ];
}

/// 按输出设备 ID 保存的 EQ 预设快照。
@immutable
class DeviceEqProfile {
  const DeviceEqProfile({
    required this.deviceId,
    required this.deviceName,
    required this.mode,
    required this.preampDb,
    required this.graphicBandsDb,
    required this.peqBands,
    this.presetId,
  });

  final String deviceId;
  final String deviceName;
  final EqEditorMode mode;
  final double preampDb;
  final List<double> graphicBandsDb;
  final List<PeqBand> peqBands;
  final String? presetId;

  Map<String, Object?> toJson() => {
    'deviceId': deviceId,
    'deviceName': deviceName,
    'mode': mode.name,
    'preampDb': preampDb,
    'graphicBandsDb': graphicBandsDb,
    'peqBands': [for (final b in peqBands) b.toJson()],
    'presetId': presetId,
  };

  static DeviceEqProfile? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['deviceId'];
    final name = raw['deviceName'];
    if (id is! String || name is! String) return null;
    final rawGraphic = raw['graphicBandsDb'];
    final graphic = List<double>.generate(equalizerBandCount, (i) {
      if (rawGraphic is List && i < rawGraphic.length && rawGraphic[i] is num) {
        return (rawGraphic[i] as num).toDouble().clamp(
          equalizerMinGainDb,
          equalizerMaxGainDb,
        );
      }
      return 0.0;
    });
    final peq = <PeqBand>[];
    if (raw['peqBands'] is List) {
      for (final item in raw['peqBands'] as List) {
        final b = PeqBand.fromJson(item);
        if (b != null) peq.add(b);
      }
    }
    return DeviceEqProfile(
      deviceId: id,
      deviceName: name,
      mode: raw['mode'] == 'parametric'
          ? EqEditorMode.parametric
          : EqEditorMode.graphic,
      preampDb: ((raw['preampDb'] as num?)?.toDouble() ?? 0.0).clamp(
        -18.0,
        18.0,
      ),
      graphicBandsDb: graphic,
      peqBands: peq,
      presetId: raw['presetId'] is String ? raw['presetId'] as String : null,
    );
  }
}

final peqConfigProvider = NotifierProvider<PeqConfigNotifier, PeqConfig>(
  PeqConfigNotifier.new,
);

class PeqConfigNotifier extends Notifier<PeqConfig> {
  bool _loaded = false;

  @override
  PeqConfig build() {
    if (!_loaded) {
      _loaded = true;
      unawaited(_restore());
    }
    return const PeqConfig(bands: PeqConfig.defaultBands);
  }

  Future<void> _restore() async {
    try {
      final raw = await core.getSetting(key: SettingKeys.peqConfig);
      if (raw != null && raw.isNotEmpty) {
        state = PeqConfig.decodeJson(raw);
      }
    } catch (_) {}
  }

  Future<void> _save(PeqConfig next) async {
    state = next;
    try {
      await core.setSetting(
        key: SettingKeys.peqConfig,
        value: next.encodeJson(),
      );
    } catch (_) {}
  }

  Future<void> setMode(EqEditorMode mode) => _save(state.copyWith(mode: mode));

  Future<void> setBands(
    List<PeqBand> bands, {
    double? preampDb,
    String? profileName,
  }) => _save(
    state.copyWith(
      bands: List<PeqBand>.unmodifiable(bands),
      preampDb: preampDb ?? state.preampDb,
      profileName: profileName,
    ),
  );

  Future<void> updateBand(int index, PeqBand band) {
    if (index < 0 || index >= state.bands.length) return Future.value();
    final next = List<PeqBand>.of(state.bands)..[index] = band;
    return _save(
      state.copyWith(
        bands: List<PeqBand>.unmodifiable(next),
        clearProfileName: true,
      ),
    );
  }

  Future<void> addBand() {
    if (state.bands.length >= 16) return Future.value();
    final next = [
      ...state.bands,
      const PeqBand(freqHz: 1000, gainDb: 0, q: 1.41),
    ];
    return _save(
      state.copyWith(
        bands: List<PeqBand>.unmodifiable(next),
        clearProfileName: true,
      ),
    );
  }

  Future<void> removeBand(int index) {
    if (index < 0 || index >= state.bands.length) return Future.value();
    final next = List<PeqBand>.of(state.bands)..removeAt(index);
    return _save(
      state.copyWith(
        bands: List<PeqBand>.unmodifiable(next),
        clearProfileName: true,
      ),
    );
  }

  Future<void> resetFlat() => _save(
    state.copyWith(
      preampDb: 0,
      bands: PeqConfig.defaultBands,
      clearProfileName: true,
    ),
  );
}

final deviceEqProfilesProvider =
    NotifierProvider<DeviceEqProfilesNotifier, Map<String, DeviceEqProfile>>(
      DeviceEqProfilesNotifier.new,
    );

class DeviceEqProfilesNotifier extends Notifier<Map<String, DeviceEqProfile>> {
  bool _loaded = false;

  @override
  Map<String, DeviceEqProfile> build() {
    if (!_loaded) {
      _loaded = true;
      unawaited(_restore());
    }
    return const {};
  }

  Future<void> _restore() async {
    try {
      final raw = await core.getSetting(key: SettingKeys.deviceEqProfiles);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      final map = <String, DeviceEqProfile>{};
      for (final entry in decoded.entries) {
        final parsed = DeviceEqProfile.fromJson(entry.value);
        if (parsed != null) map[parsed.deviceId] = parsed;
      }
      state = Map<String, DeviceEqProfile>.unmodifiable(map);
    } catch (_) {}
  }

  Future<void> _persist(Map<String, DeviceEqProfile> next) async {
    state = Map<String, DeviceEqProfile>.unmodifiable(next);
    try {
      await core.setSetting(
        key: SettingKeys.deviceEqProfiles,
        value: jsonEncode({
          for (final entry in next.entries) entry.key: entry.value.toJson(),
        }),
      );
    } catch (_) {}
  }

  Future<void> saveProfile(DeviceEqProfile profile) =>
      _persist({...state, profile.deviceId: profile});

  Future<void> removeProfile(String deviceId) {
    final next = Map<String, DeviceEqProfile>.of(state)..remove(deviceId);
    return _persist(next);
  }
}
