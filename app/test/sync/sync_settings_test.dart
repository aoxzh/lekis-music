import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/bridge/core_events.dart';
import 'package:lekis/src/features/sources/sources_providers.dart';
import 'package:lekis/src/features/sync/sync_providers.dart';
import 'package:lekis/src/features/sync/sync_settings_section.dart';
import 'package:lekis/src/features/sync/sync_strings.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

class _FakeSyncGateway implements SyncGateway {
  final Map<String, String> settings = {};
  final List<int> syncedSources = [];
  SyncReportDto report = SyncReportDto(
    pushed: BigInt.from(3),
    pulled: BigInt.from(5),
    applied: BigInt.from(2),
    pushSkippedReadOnly: false,
    pendingOutbox: BigInt.zero,
    remoteDevices: 1,
  );

  @override
  Future<String?> getSetting(String key) async => settings[key];

  @override
  Future<void> setSetting(String key, String value) async =>
      settings[key] = value;

  @override
  Future<SyncReportDto> syncNow(int sourceId) async {
    syncedSources.add(sourceId);
    return report;
  }

  @override
  Future<SyncReportDto> syncHttp(String baseUrl, String? token) async => report;
}

class _FakeSources extends SourcesNotifier {
  _FakeSources(this.items);
  final List<SourceConfigDto> items;

  @override
  Future<List<SourceConfigDto>> build() async => items;
}

void main() {
  testWidgets('sync settings pick a filesystem source and trigger syncNow', (
    tester,
  ) async {
    final gw = _FakeSyncGateway()..settings[SyncSettingKeys.sourceId] = '42';
    final sources = [
      const SourceConfigDto(
        id: 42,
        kind: SourceKindDto.smb,
        name: '家庭 NAS',
        addresses: ['smb://nas/music'],
        rootPath: '',
        options: {},
        enabled: true,
      ),
      const SourceConfigDto(
        id: 99,
        kind: SourceKindDto.jellyfin,
        name: 'Jellyfin',
        addresses: ['http://nas:8096'],
        rootPath: '',
        options: {},
        enabled: true,
      ),
    ];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          coreEventSourceProvider.overrideWithValue(const Stream.empty()),
          syncGatewayProvider.overrideWithValue(gw),
          sourcesProvider.overrideWith(() => _FakeSources(sources)),
        ],
        child: MaterialApp(
          theme: lekisDarkTheme(),
          home: Scaffold(body: ListView(children: buildSyncSettingsSections())),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('家庭 NAS'), findsOneWidget);
    // Non-filesystem media servers cannot act as the NAS folder sync channel.
    expect(find.text('Jellyfin'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('sync.now-button')));
    await tester.pumpAndSettle();

    expect(gw.syncedSources, [42]);
    expect(find.text(SyncStrings.report(3, 5, 2)), findsOneWidget);
    expect(gw.settings[SyncSettingKeys.lastSummary], contains('推送 3'));
  });

  testWidgets(
    'disables Sync Now and Compact when saved sync source was deleted',
    (tester) async {
      final gw = _FakeSyncGateway()..settings[SyncSettingKeys.sourceId] = '42';
      final sources = [
        const SourceConfigDto(
          id: 99,
          kind: SourceKindDto.webDav,
          name: 'Other WebDAV',
          addresses: ['https://dav.example.com'],
          rootPath: '',
          options: {},
          enabled: true,
        ),
      ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            coreEventSourceProvider.overrideWithValue(const Stream.empty()),
            syncGatewayProvider.overrideWithValue(gw),
            sourcesProvider.overrideWith(() => _FakeSources(sources)),
          ],
          child: MaterialApp(
            theme: lekisDarkTheme(),
            home: Scaffold(
              body: ListView(children: buildSyncSettingsSections()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final syncButton = tester.widget<ButtonStyleButton>(
        find.byKey(const ValueKey('sync.now-button')),
      );
      expect(syncButton.onPressed, isNull);

      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('sync.compact-button')),
        200,
      );
      await tester.pumpAndSettle();
      final compactButton = tester.widget<ButtonStyleButton>(
        find.byKey(const ValueKey('sync.compact-button')),
      );
      expect(compactButton.onPressed, isNull);
    },
  );

  testWidgets(
    'shows syncing title and disables Sync Now on external CoreEvent SyncStatus',
    (tester) async {
      final gw = _FakeSyncGateway()..settings[SyncSettingKeys.sourceId] = '42';
      final events = StreamController<CoreEventDto>.broadcast();
      addTearDown(events.close);
      final sources = [
        const SourceConfigDto(
          id: 42,
          kind: SourceKindDto.webDav,
          name: 'Read-only WebDAV',
          addresses: ['https://dav.example.com'],
          rootPath: '',
          options: {},
          enabled: true,
        ),
      ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            coreEventSourceProvider.overrideWithValue(events.stream),
            syncGatewayProvider.overrideWithValue(gw),
            sourcesProvider.overrideWith(() => _FakeSources(sources)),
          ],
          child: MaterialApp(
            theme: lekisDarkTheme(),
            home: Scaffold(
              body: ListView(children: buildSyncSettingsSections()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(SyncStrings.idle), findsOneWidget);

      events.add(const CoreEventDto.syncStatus(state: SyncStateDto.syncing));
      await tester.pump();
      await tester.pump();

      expect(find.text(SyncStrings.idle), findsNothing);
      expect(find.text(SyncStrings.syncing), findsNWidgets(2));
      final syncButton = tester.widget<ButtonStyleButton>(
        find.byKey(const ValueKey('sync.now-button')),
      );
      expect(syncButton.onPressed, isNull);

      events.add(const CoreEventDto.syncStatus(state: SyncStateDto.idle));
      await tester.pump();
      await tester.pump();

      expect(find.text(SyncStrings.idle), findsOneWidget);
      final reenabledButton = tester.widget<ButtonStyleButton>(
        find.byKey(const ValueKey('sync.now-button')),
      );
      expect(reenabledButton.onPressed, isNotNull);
    },
  );
}
