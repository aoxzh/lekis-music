import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/features/sources/source_draft.dart';
import 'package:lekis/src/features/sources/source_kind_info.dart';
import 'package:lekis/src/features/sources/strings.dart';
import 'package:lekis/src/features/sources/widgets/add_source.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

Widget _form(SourceKindDto kind) => ProviderScope(
  child: MaterialApp(
    theme: lekisDarkTheme(),
    home: Scaffold(
      body: SourceForm(kind: kind, onBack: () {}, onDone: (_) {}),
    ),
  ),
);

void main() {
  test('only remote kinds count as network sources', () {
    expect(SourceKindDto.local.isNetwork, isFalse);
    expect(SourceKindDto.radio.isNetwork, isFalse);
    expect(SourceKindDto.plugin.isNetwork, isFalse);
    for (final k in [
      SourceKindDto.smb,
      SourceKindDto.webDav,
      SourceKindDto.nfs,
      SourceKindDto.sftp,
      SourceKindDto.openSubsonic,
      SourceKindDto.jellyfin,
      SourceKindDto.emby,
      SourceKindDto.plex,
    ]) {
      expect(k.isNetwork, isTrue, reason: k.name);
    }
  });

  testWidgets('local folder form has no test-connection or network fields', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_form(SourceKindDto.local));

    expect(find.byKey(const ValueKey('source-form-test')), findsNothing);
    expect(find.text(SourcesStrings.testConnection), findsNothing);
    expect(find.text(SourcesStrings.moreOptions), findsNothing);
    expect(find.text(SourcesStrings.addAndScan), findsOneWidget);
    expect(find.text(SourcesStrings.pickFolder), findsOneWidget);
  });

  testWidgets('SMB form keeps test-connection and alternate addresses', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_form(SourceKindDto.smb));

    expect(find.byKey(const ValueKey('source-form-test')), findsOneWidget);
    expect(find.text(SourcesStrings.testAndSave), findsOneWidget);
    expect(find.text(SourcesStrings.moreOptions), findsOneWidget);
    // 默认收起，展开后才看到备用地址输入框。
    expect(find.text(SourcesStrings.fieldAlternates), findsNothing);
    await tester.tap(find.text(SourcesStrings.moreOptions));
    await tester.pumpAndSettle();
    expect(find.text(SourcesStrings.fieldAlternates), findsOneWidget);
  });

  testWidgets('chooser puts the local folder first and marks it', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: lekisDarkTheme(),
          home: Scaffold(
            body: SourceKindChooser(onChoose: (_) {}, onDiscovered: (_) {}),
          ),
        ),
      ),
    );

    final local = tester.getTopLeft(
      find.byKey(const ValueKey('add-source-local')),
    );
    final smb = tester.getTopLeft(find.text(SourcesStrings.kindSmb));
    expect(local.dy, lessThan(smb.dy));
    expect(find.text(SourcesStrings.recommended), findsOneWidget);
  });

  test('Emby source kind exposes distinct label, hint, icon, and flags', () {
    expect(SourceKindDto.emby.label, SourcesStrings.kindEmby);
    expect(SourceKindDto.emby.hint, SourcesStrings.kindEmbyHint);
    expect(SourceKindDto.emby.hint, isNot(SourceKindDto.jellyfin.hint));
    expect(SourceKindDto.emby.icon, Icons.dns_outlined);
    expect(SourceKindDto.emby.isNetwork, isTrue);
    expect(SourceKindDto.emby.isFilesystem, isFalse);
  });

  testWidgets('chooser exposes Emby alongside media servers and selects it', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    SourceKindDto? selected;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: lekisDarkTheme(),
          home: Scaffold(
            body: SourceKindChooser(
              onChoose: (kind) => selected = kind,
              onDiscovered: (_) {},
            ),
          ),
        ),
      ),
    );

    expect(find.text(SourcesStrings.kindOpenSubsonic), findsOneWidget);
    expect(find.text(SourcesStrings.kindJellyfin), findsOneWidget);
    expect(find.text(SourcesStrings.kindEmby), findsOneWidget);
    expect(find.text(SourcesStrings.kindPlex), findsOneWidget);
    expect(find.text(SourcesStrings.kindDlna), findsOneWidget);
    expect(find.text(SourcesStrings.kindEmbyHint), findsOneWidget);

    await tester.tap(find.text(SourcesStrings.kindEmby));
    await tester.pump();
    expect(selected, SourceKindDto.emby);
  });

  testWidgets(
    'Emby form uses Emby-specific URL and API key hints and validates fields',
    (tester) async {
      tester.view.physicalSize = const Size(400, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_form(SourceKindDto.emby));

      expect(find.byKey(const ValueKey('source-form-test')), findsOneWidget);
      expect(find.text(SourcesStrings.moreOptions), findsOneWidget);
      expect(
        find.byKey(const ValueKey('source-scan-scope-section')),
        findsNothing,
      );

      final hints = tester
          .widgetList<TextField>(find.byType(TextField))
          .map((field) => field.decoration?.hintText)
          .whereType<String>()
          .toList();
      expect(hints, contains(SourcesStrings.fieldEmbyUrlHint));
      expect(hints, contains(SourcesStrings.fieldEmbyApiKeyHint));
      expect(hints, isNot(contains(SourcesStrings.fieldApiKeyHint)));

      await tester.tap(find.text(SourcesStrings.testAndSave));
      await tester.pump();
      expect(find.text(SourcesStrings.errUrlRequired), findsOneWidget);
      expect(find.text(SourcesStrings.errApiKeyRequired), findsOneWidget);
    },
  );

  testWidgets('Jellyfin form retains Jellyfin API key hint', (tester) async {
    tester.view.physicalSize = const Size(400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_form(SourceKindDto.jellyfin));

    final hints = tester
        .widgetList<TextField>(find.byType(TextField))
        .map((field) => field.decoration?.hintText)
        .whereType<String>()
        .toList();
    expect(hints, contains(SourcesStrings.fieldApiKeyHint));
    expect(hints, isNot(contains(SourcesStrings.fieldEmbyApiKeyHint)));
  });

  test('Emby draft validates and roundtrips root and /emby subpath URLs without leaking secrets', () {
    expect(SourceValidators.httpUrl('http://192.168.1.10:8096'), isNull);
    expect(SourceValidators.httpUrl('http://192.168.1.10:8096/emby'), isNull);
    expect(SourceValidators.httpUrl(''), SourcesStrings.errUrlRequired);
    expect(SourceValidators.apiKey('emby-secret-key'), isNull);
    expect(SourceValidators.apiKey('  '), SourcesStrings.errApiKeyRequired);

    final rootConfig = SourceDraft(
      kind: SourceKindDto.emby,
      url: 'http://192.168.1.10:8096/',
      secret: 'emby-secret-key',
    ).toConfig(credentialRef: 'ref-emby-root');
    expect(rootConfig.kind, SourceKindDto.emby);
    expect(rootConfig.addresses, ['http://192.168.1.10:8096']);
    expect(rootConfig.name, '192.168.1.10');
    expect(rootConfig.options, isEmpty);

    final draft = SourceDraft(
      kind: SourceKindDto.emby,
      name: 'Home Emby',
      url: '192.168.1.10:8096/emby/',
      secret: 'emby-secret-key',
      alternateAddresses: const ['https://emby.example.com/emby/'],
    );
    expect(draft.usesCredential, isTrue);
    expect(draft.supportsAlternateAddresses, isTrue);
    expect(draft.isRemoteFilesystem, isFalse);

    final config = draft.toConfig(credentialRef: 'ref-emby');
    expect(config.kind, SourceKindDto.emby);
    expect(config.name, 'Home Emby');
    expect(config.addresses, [
      'http://192.168.1.10:8096/emby',
      'https://emby.example.com/emby',
    ]);
    expect(config.rootPath, isEmpty);
    expect(config.credentialRef, 'ref-emby');
    expect(config.options, isEmpty);
    expect(config.options.values.contains('emby-secret-key'), isFalse);

    final restored = SourceDraft.fromConfig(config);
    expect(restored.kind, SourceKindDto.emby);
    expect(restored.name, 'Home Emby');
    expect(restored.url, 'http://192.168.1.10:8096/emby');
    expect(restored.alternateAddresses, ['https://emby.example.com/emby']);
    expect(restored.secret, isEmpty);
  });
}
