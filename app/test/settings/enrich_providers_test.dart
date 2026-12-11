import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/bridge/core_api.dart' as core;
import 'package:lekis/src/features/settings/enrich_providers_gateway.dart';
import 'package:lekis/src/features/settings/enrich_providers_page.dart';
import 'package:lekis/src/features/settings/settings_providers.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

class _FakeGateway extends EnrichProvidersGateway {
  _FakeGateway();

  final List<core.EnrichProviderInfoDto> providers = [
    const core.EnrichProviderInfoDto(
      id: 'qqmusic',
      name: 'QQ 音乐',
      kind: 'artwork',
      enabled: true,
      priority: 0,
      requiresKey: false,
      optionalKey: false,
      hasKey: false,
      circuitOpen: false,
      isCustom: false,
      description: '免 Key 封面源',
    ),
    const core.EnrichProviderInfoDto(
      id: 'discogs',
      name: 'Discogs',
      kind: 'artwork',
      enabled: true,
      priority: 1,
      requiresKey: true,
      optionalKey: false,
      hasKey: false,
      circuitOpen: true,
      isCustom: false,
      description: '需 Token',
    ),
    const core.EnrichProviderInfoDto(
      id: 'lrclib',
      name: 'LRCLIB',
      kind: 'lyrics',
      enabled: true,
      priority: 0,
      requiresKey: false,
      optionalKey: false,
      hasKey: false,
      circuitOpen: false,
      isCustom: false,
      description: '同步歌词',
    ),
  ];

  final List<core.CustomEnrichApiDto> customApis = [];
  String? savedKeyProvider;
  String? savedKeySecret;
  bool resetCalled = false;

  @override
  Future<List<core.EnrichProviderInfoDto>> listProvidersStatus() async =>
      List.of(providers);

  @override
  Future<List<core.CustomEnrichApiDto>> listCustomApis() async =>
      List.of(customApis);

  @override
  Future<void> saveProviderPrefs({
    required String kind,
    required List<String> disabledIds,
    required List<String> orderIds,
  }) async {}

  @override
  Future<void> saveProviderKey({
    required String providerId,
    required String secret,
  }) async {
    savedKeyProvider = providerId;
    savedKeySecret = secret;
  }

  @override
  Future<core.CustomEnrichApiDto> upsertCustomApi({
    required core.CustomEnrichApiDto config,
    String? secret,
  }) async {
    customApis.add(config);
    return config;
  }

  @override
  void resetCircuitBreakers() {
    resetCalled = true;
  }
}

class _StubSettingNotifier extends SettingNotifier {
  _StubSettingNotifier(super.key, this._initial);
  final String? _initial;

  @override
  Future<String?> build() async => _initial;

  @override
  Future<void> set(String value) async {
    state = AsyncData(value);
  }
}

void main() {
  testWidgets(
    'EnrichProvidersPage renders artwork/lyrics sources and adds a custom API',
    (tester) async {
      final fake = _FakeGateway();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            enrichProvidersGatewayProvider.overrideWithValue(fake),
            settingProvider(SettingKeys.nasEmbeddedArtwork).overrideWith(
              () =>
                  _StubSettingNotifier(SettingKeys.nasEmbeddedArtwork, 'true'),
            ),
            settingProvider(SettingKeys.lrclibBaseUrl).overrideWith(
              () => _StubSettingNotifier(SettingKeys.lrclibBaseUrl, ''),
            ),
          ],
          child: MaterialApp(
            theme: lekisDarkTheme(),
            home: const EnrichProvidersPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('QQ 音乐'), findsOneWidget);
      expect(find.text('Discogs'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey('enrich-providers.add-custom')),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey('custom-api.name')),
        'My Cover Hub',
      );
      await tester.enterText(
        find.byKey(const ValueKey('custom-api.url')),
        'https://covers.example.com/search?album={album}',
      );
      await tester.tap(find.byKey(const ValueKey('custom-api.save')));
      await tester.pumpAndSettle();

      expect(fake.customApis, hasLength(1));
      expect(fake.customApis.single.name, 'My Cover Hub');
      expect(fake.customApis.single.kind, 'artwork');
      expect(tester.takeException(), isNull);
    },
  );
}
