// Bug #1: the 10-band GEQ and the parametric EQ must never be enabled in the
// core at the same time (they used to run in series, applying the AutoEQ
// preamp and curve twice).

import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/settings/equalizer_providers.dart';
import 'package:lekis/src/features/settings/peq_models.dart';

/// Records every write in order and tracks what the core would currently run.
class _RecordingRepository extends EqualizerRepository {
  _RecordingRepository(this.initial, {this.rustImport});

  final EqualizerState initial;
  final List<PeqBand>? rustImport;
  final List<String> log = [];
  final List<EqualizerState> geqSaves = [];
  final List<ParametricEqDto> peqSaves = [];
  bool coreGeqEnabled = false;
  bool corePeqEnabled = false;
  bool everBothEnabled = false;

  void _check() {
    if (coreGeqEnabled && corePeqEnabled) everBothEnabled = true;
  }

  @override
  Future<EqualizerState> load() async => initial;

  @override
  Future<void> save(EqualizerState state) async {
    geqSaves.add(state);
    log.add('geq:${state.enabled}');
    coreGeqEnabled = state.enabled;
    _check();
  }

  @override
  Future<void> saveParametric(ParametricEqDto settings) async {
    peqSaves.add(settings);
    log.add('peq:${settings.enabled}');
    corePeqEnabled = settings.enabled;
    _check();
  }

  @override
  Future<List<PeqBand>?> importAutoEq(String rawText, {String? name}) async {
    log.add('import');
    if (rustImport == null) return null;
    // Rust import saves and immediately activates the PEQ.
    corePeqEnabled = true;
    _check();
    return rustImport;
  }
}

EqualizerState _state({bool enabled = true}) => EqualizerState.fromDto(
  EqualizerDto(
    enabled: enabled,
    preampDb: 0,
    bandsDb: Float32List(equalizerBandCount),
    preset: null,
  ),
  const [],
);

const _autoEqText = '''
Preamp: -6.4 dB
Filter 1: ON LSC Fc 105 Hz Gain 5.5 dB Q 0.70
Filter 2: ON PK Fc 2000 Hz Gain -3.0 dB Q 1.20
''';

Future<(ProviderContainer, _RecordingRepository)> _setUp({
  bool enabled = true,
  List<PeqBand>? rustImport,
}) async {
  final repository = _RecordingRepository(
    _state(enabled: enabled),
    rustImport: rustImport,
  );
  final container = ProviderContainer(
    overrides: [equalizerRepositoryProvider.overrideWithValue(repository)],
  );
  addTearDown(container.dispose);
  container.listen(equalizerProvider, (_, _) {});
  container.listen(peqConfigProvider, (_, _) {});
  await container.read(equalizerProvider.future);
  // Mimic the core's state after load (GEQ enabled per the master switch).
  repository.coreGeqEnabled = enabled;
  return (container, repository);
}

void main() {
  test('switching to PEQ disables GEQ first, then enables PEQ', () async {
    final (container, repository) = await _setUp();

    await container
        .read(peqConfigProvider.notifier)
        .setMode(EqEditorMode.parametric);
    await container.read(equalizerProvider.notifier).syncModeToCore();

    expect(repository.log, ['geq:false', 'peq:true']);
    expect(repository.coreGeqEnabled, isFalse);
    expect(repository.corePeqEnabled, isTrue);
    expect(repository.everBothEnabled, isFalse);
    // The UI master switch and the stored GEQ curve stay intact.
    final ui = container.read(equalizerProvider).value!;
    expect(ui.enabled, isTrue);
  });

  test(
    'switching back to graphic disables PEQ first, then enables GEQ',
    () async {
      final (container, repository) = await _setUp();
      final peq = container.read(peqConfigProvider.notifier);
      final eq = container.read(equalizerProvider.notifier);

      await peq.setMode(EqEditorMode.parametric);
      await eq.syncModeToCore();
      repository.log.clear();

      await peq.setMode(EqEditorMode.graphic);
      await eq.syncModeToCore();

      expect(repository.log, ['peq:false', 'geq:true']);
      expect(repository.coreGeqEnabled, isTrue);
      expect(repository.corePeqEnabled, isFalse);
      expect(repository.everBothEnabled, isFalse);
    },
  );

  test('GEQ edits while in PEQ mode never re-enable the core GEQ', () async {
    final (container, repository) = await _setUp();
    final eq = container.read(equalizerProvider.notifier);
    await container
        .read(peqConfigProvider.notifier)
        .setMode(EqEditorMode.parametric);
    await eq.syncModeToCore();

    eq.setPreamp(-3);
    await eq.saveNow();
    await eq.applyPreset('missing'); // no-op
    await eq.resetFlat();

    expect(repository.geqSaves.every((s) => !s.enabled), isTrue);
    expect(repository.everBothEnabled, isFalse);
    expect(container.read(equalizerProvider).value!.enabled, isTrue);
  });

  test('master switch toggles only the engine of the active mode', () async {
    final (container, repository) = await _setUp(enabled: false);
    final eq = container.read(equalizerProvider.notifier);
    await container
        .read(peqConfigProvider.notifier)
        .setMode(EqEditorMode.parametric);

    await eq.setEnabled(true);
    expect(repository.coreGeqEnabled, isFalse);
    expect(repository.corePeqEnabled, isTrue);

    await eq.setEnabled(false);
    expect(repository.coreGeqEnabled, isFalse);
    expect(repository.corePeqEnabled, isFalse);
    expect(repository.everBothEnabled, isFalse);
  });

  test(
    'AutoEQ import via Rust activates PEQ only, without a GEQ copy',
    () async {
      const rustBands = [
        PeqBand(type: PeqFilterType.lowShelf, freqHz: 105, gainDb: 5.5, q: 0.7),
        PeqBand(freqHz: 2000, gainDb: -3, q: 1.2),
      ];
      final (container, repository) = await _setUp(rustImport: rustBands);
      final peq = container.read(peqConfigProvider.notifier);
      final eq = container.read(equalizerProvider.notifier);
      await peq.setMode(EqEditorMode.parametric);
      await eq.syncModeToCore();
      final geqBefore = container.read(equalizerProvider).value!;
      repository.log.clear();

      final parsed = parseAutoEqText(_autoEqText);
      await eq.applyAutoEqImport(
        rawText: _autoEqText,
        parsed: parsed,
        profileName: 'AutoEQ (2 bands)',
      );

      expect(repository.everBothEnabled, isFalse);
      expect(repository.coreGeqEnabled, isFalse);
      expect(repository.corePeqEnabled, isTrue);
      expect(repository.log, contains('import'));
      expect(
        repository.log.indexOf('geq:false'),
        lessThan(repository.log.indexOf('import')),
        reason: 'GEQ must be disabled before Rust import activates PEQ',
      );
      expect(
        repository.log.where((e) => e == 'geq:true'),
        isEmpty,
        reason: 'GEQ must not be enabled on top of the imported PEQ',
      );
      // The 10-band curve is not overwritten with an approximation.
      final geqAfter = container.read(equalizerProvider).value!;
      expect(geqAfter.preampDb, geqBefore.preampDb);
      expect(geqAfter.bandsDb, geqBefore.bandsDb);
      // PEQ config carries the Rust bands and the AutoEQ preamp exactly once.
      final config = container.read(peqConfigProvider);
      expect(config.mode, EqEditorMode.parametric);
      expect(config.bands, hasLength(2));
      expect(config.preampDb, closeTo(-6.4, 1e-9));
      expect(repository.peqSaves.last.preampDb, closeTo(-6.4, 1e-9));
      expect(repository.peqSaves.last.filters, hasLength(2));
    },
  );

  test(
    'AutoEQ import falls back to a GEQ approximation only when Rust fails',
    () async {
      final (container, repository) = await _setUp();
      final eq = container.read(equalizerProvider.notifier);
      await container
          .read(peqConfigProvider.notifier)
          .setMode(EqEditorMode.parametric);
      await eq.syncModeToCore();

      final parsed = parseAutoEqText(_autoEqText);
      await eq.applyAutoEqImport(rawText: _autoEqText, parsed: parsed);

      final geq = container.read(equalizerProvider).value!;
      expect(geq.preampDb, closeTo(-6.4, 1e-6));
      expect(geq.bandsDb.any((g) => g != 0), isTrue);
      // Still mutually exclusive: the approximation is stored, PEQ is active.
      expect(repository.coreGeqEnabled, isFalse);
      expect(repository.corePeqEnabled, isTrue);
      expect(repository.everBothEnabled, isFalse);
    },
  );
}
