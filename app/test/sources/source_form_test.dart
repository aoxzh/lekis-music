import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/bridge/core_events.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/sources/discovery_providers.dart';
import 'package:lekis/src/features/sources/source_draft.dart';
import 'package:lekis/src/features/sources/source_gateway.dart';
import 'package:lekis/src/features/sources/source_kind_info.dart';
import 'package:lekis/src/features/sources/sources_page.dart';
import 'package:lekis/src/features/sources/sources_providers.dart';
import 'package:lekis/src/features/sources/strings.dart';
import 'package:lekis/src/features/sources/widgets/add_source.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/rust/api/error.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

class _StubSourceGateway implements SourceGateway {
  final savedCredentials = <String, String>{};
  final addedSources = <SourceConfigDto>[];
  final updatedSources = <SourceConfigDto>[];
  final setCredentialCalls = <(String ref, String secret)>[];
  final loginCalls =
      <
        ({
          SourceKindDto kind,
          String baseUrl,
          String username,
          String password,
          String credentialRef,
        })
      >[];
  int hasCredentialCalls = 0;
  Object? loginError;
  MediaServerLoginDto? nextLogin;
  int nextSourceId = 1;

  @override
  Future<int> addSource(SourceConfigDto source) async {
    addedSources.add(source);
    return nextSourceId++;
  }

  @override
  Future<void> updateSource(SourceConfigDto source) async {
    updatedSources.add(source);
  }

  @override
  Future<void> removeSource(int sourceId) async {}

  @override
  Future<void> testSource(SourceConfigDto source) async {}

  @override
  Future<List<ShareDto>> listShares(SourceConfigDto source) async => const [];

  @override
  Future<SourceListingDto> browseSource(
    SourceConfigDto source,
    String path,
  ) async => const SourceListingDto(
    folders: [],
    audioFiles: 0,
    files: [],
    importedFolders: [],
  );

  @override
  Future<void> setCredential(String credentialRef, String secret) async {
    setCredentialCalls.add((credentialRef, secret));
    savedCredentials[credentialRef] = secret;
  }

  @override
  Future<void> deleteCredential(String credentialRef) async {
    savedCredentials.remove(credentialRef);
  }

  @override
  bool hasCredential(String credentialRef) {
    hasCredentialCalls++;
    return savedCredentials.containsKey(credentialRef);
  }

  @override
  Future<MediaServerLoginDto> loginMediaServer({
    required SourceKindDto kind,
    required String baseUrl,
    required String username,
    required String password,
    required String credentialRef,
  }) async {
    loginCalls.add((
      kind: kind,
      baseUrl: baseUrl,
      username: username,
      password: password,
      credentialRef: credentialRef,
    ));
    if (loginError != null) throw loginError!;
    savedCredentials[credentialRef] = 'token-$username';
    return nextLogin ??
        MediaServerLoginDto(
          userId: 'uid-$username',
          serverName: '${kind.name} Server',
          resolvedBaseUrl:
              kind == SourceKindDto.emby && !baseUrl.endsWith('/emby')
              ? '$baseUrl/emby'
              : baseUrl,
        );
  }
}

class _NoScanSourceActions extends SourceActions {
  _NoScanSourceActions(super.ref, {required super.gateway});

  @override
  Future<void> rescan(int id) async {}
}

class _DeferredSourceActions extends SourceActions {
  _DeferredSourceActions(
    super.ref, {
    required super.gateway,
    this.onAdd,
    this.onUpdate,
  });

  final Future<AddSourceResult> Function(SourceDraft draft)? onAdd;
  final Future<void> Function(SourceConfigDto existing, SourceDraft draft)?
  onUpdate;

  @override
  Future<AddSourceResult> add(SourceDraft draft) {
    final handler = onAdd;
    if (handler != null) return handler(draft);
    return super.add(draft);
  }

  @override
  Future<void> update(SourceConfigDto existing, SourceDraft draft) {
    final handler = onUpdate;
    if (handler != null) return handler(existing, draft);
    return super.update(existing, draft);
  }
}

class _ControllableSourcesNotifier extends SourcesNotifier {
  _ControllableSourcesNotifier(this.loader);

  final Future<List<SourceConfigDto>> Function() loader;

  @override
  Future<List<SourceConfigDto>> build() => loader();
}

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

  test('alternateAddresses validates each non-empty line by source kind', () {
    // Blank or whitespace-only input is optional and valid.
    expect(SourceValidators.alternateAddresses(SourceKindDto.emby, ''), isNull);
    expect(
      SourceValidators.alternateAddresses(SourceKindDto.emby, '  \n\n  '),
      isNull,
    );

    // HTTP / media server kinds accept HTTP, HTTPS, subpaths, and host:port.
    expect(
      SourceValidators.alternateAddresses(
        SourceKindDto.emby,
        'http://192.168.1.10:8096\n\nhttps://emby.example.com/emby\n100.64.0.2:8096/emby',
      ),
      isNull,
    );
    for (final kind in const [
      SourceKindDto.emby,
      SourceKindDto.jellyfin,
      SourceKindDto.openSubsonic,
      SourceKindDto.plex,
      SourceKindDto.webDav,
      SourceKindDto.dlna,
    ]) {
      expect(
        SourceValidators.alternateAddresses(kind, 'ftp://nas.local/music'),
        SourcesStrings.errUrlInvalid,
        reason: kind.name,
      );
      expect(
        SourceValidators.alternateAddresses(kind, 'http://bad host/emby'),
        SourcesStrings.errUrlInvalid,
        reason: kind.name,
      );
      expect(
        SourceValidators.alternateAddresses(kind, 'http://'),
        SourcesStrings.errUrlInvalid,
        reason: kind.name,
      );
      expect(
        SourceValidators.alternateAddresses(
          kind,
          'https://ok.example.com\nhttp://192.168.1.10:99999',
        ),
        SourcesStrings.errPortInvalid,
        reason: kind.name,
      );
    }

    // SMB requires host + share and rejects wrong scheme, whitespace, :0 port, or traversal.
    expect(
      SourceValidators.alternateAddresses(
        SourceKindDto.smb,
        '100.64.0.2/music\nsmb://192.168.1.10:445/music/lossless\nsmb://[2001:db8::1]:445/music\nsmb://100.64.0.2/My Music',
      ),
      isNull,
    );
    expect(
      SourceValidators.alternateAddresses(SourceKindDto.smb, '100.64.0.2'),
      SourcesStrings.errShareRequired,
    );
    expect(
      SourceValidators.alternateAddresses(
        SourceKindDto.smb,
        'http://100.64.0.2/music',
      ),
      SourcesStrings.errHostInvalid,
    );
    for (final badSmbHost in const [
      'smb://bad host/music',
      '100.64.0.2 123/music',
      'smb://bad\thost/music',
      'smb://[2001:db8::1] /music',
    ]) {
      expect(
        SourceValidators.alternateAddresses(SourceKindDto.smb, badSmbHost),
        SourcesStrings.errHostInvalid,
        reason: badSmbHost,
      );
    }
    for (final zeroPortSmb in const [
      'smb://100.64.0.2:0/music',
      '100.64.0.2:0/music',
      'smb://100.64.0.2:00/music',
      'smb://[2001:db8::1]:0/music',
      '[::1]:0/music',
    ]) {
      expect(
        SourceValidators.alternateAddresses(SourceKindDto.smb, zeroPortSmb),
        SourcesStrings.errPortInvalid,
        reason: zeroPortSmb,
      );
    }
    expect(
      SourceValidators.alternateAddresses(
        SourceKindDto.smb,
        'smb://100.64.0.2/music/../secret',
      ),
      SourcesStrings.errPathInvalid,
    );

    // NFS requires host + export path and rejects whitespace, :0 port, or traversal.
    expect(
      SourceValidators.alternateAddresses(
        SourceKindDto.nfs,
        'nfs://100.64.0.2/volume1/music\n192.168.1.10/export/audio?subdir=flac\nnfs://[2001:db8::1]:2049/volume1/music',
      ),
      isNull,
    );
    expect(
      SourceValidators.alternateAddresses(
        SourceKindDto.nfs,
        'nfs://100.64.0.2/',
      ),
      SourcesStrings.errExportRequired,
    );
    for (final badNfsHost in const [
      'nfs://bad host/volume1/music',
      '100.64.0.2 123/volume1/music',
    ]) {
      expect(
        SourceValidators.alternateAddresses(SourceKindDto.nfs, badNfsHost),
        SourcesStrings.errHostInvalid,
        reason: badNfsHost,
      );
    }
    for (final zeroPortNfs in const [
      'nfs://100.64.0.2:0/volume1/music',
      '100.64.0.2:0/volume1/music',
      'nfs://[::1]:0/volume1/music',
    ]) {
      expect(
        SourceValidators.alternateAddresses(SourceKindDto.nfs, zeroPortNfs),
        SourcesStrings.errPortInvalid,
        reason: zeroPortNfs,
      );
    }
    expect(
      SourceValidators.alternateAddresses(
        SourceKindDto.nfs,
        'nfs://100.64.0.2/volume1/music?subdir=../private',
      ),
      SourcesStrings.errPathInvalid,
    );

    // SFTP accepts host with optional port/path, rejects whitespace, :0/bad port, or scheme.
    expect(
      SourceValidators.alternateAddresses(
        SourceKindDto.sftp,
        'sftp://100.64.0.2:22/volume1/music\n192.168.1.10\nsftp://[2001:db8::1]:2222/music',
      ),
      isNull,
    );
    for (final badSftpHost in const [
      'sftp://bad host:22/music',
      '100.64.0.2 123/music',
      '100.64.0.2 123',
    ]) {
      expect(
        SourceValidators.alternateAddresses(SourceKindDto.sftp, badSftpHost),
        SourcesStrings.errHostInvalid,
        reason: badSftpHost,
      );
    }
    for (final badSftpPort in const [
      'sftp://100.64.0.2:70000/music',
      'sftp://100.64.0.2:0/music',
      '100.64.0.2:0',
      'sftp://[::1]:0/music',
      '[::1]:0',
    ]) {
      expect(
        SourceValidators.alternateAddresses(SourceKindDto.sftp, badSftpPort),
        SourcesStrings.errPortInvalid,
        reason: badSftpPort,
      );
    }
    expect(
      SourceValidators.alternateAddresses(
        SourceKindDto.sftp,
        'http://100.64.0.2/music',
      ),
      SourcesStrings.errHostInvalid,
    );
  });

  testWidgets(
    'Emby form validates fallback URLs, rejecting malformed lines and accepting valid ones',
    (tester) async {
      tester.view.physicalSize = const Size(500, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      var addCalls = 0;
      int? doneId;
      final gateway = _StubSourceGateway();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sourceActionsProvider.overrideWith(
              (ref) => _DeferredSourceActions(
                ref,
                gateway: gateway,
                onAdd: (_) async {
                  addCalls++;
                  return const AddSourceResult(1, scanStarted: false);
                },
              ),
            ),
          ],
          child: MaterialApp(
            theme: lekisDarkTheme(),
            home: Scaffold(
              body: SourceForm(
                kind: SourceKindDto.emby,
                onBack: () {},
                onDone: (id) => doneId = id,
              ),
            ),
          ),
        ),
      );

      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'http://192.168.1.10:8096/emby');
      await tester.enterText(fields.at(1), 'emby-api-key');

      await tester.tap(find.text(SourcesStrings.moreOptions));
      await tester.pumpAndSettle();

      final alternatesField = find.byKey(
        const ValueKey('source-form-alternates'),
      );
      await tester.enterText(
        alternatesField,
        'https://emby.example.com/emby\nftp://invalid.example.com',
      );
      await tester.tap(find.text(SourcesStrings.testAndSave));
      await tester.pump();

      expect(find.text(SourcesStrings.errUrlInvalid), findsOneWidget);
      expect(addCalls, 0);

      await tester.enterText(
        alternatesField,
        'https://emby.example.com/emby\nhttp://100.64.0.2:8096/emby',
      );
      await tester.tap(find.text(SourcesStrings.testAndSave));
      await tester.pump();
      await tester.pump();

      expect(find.text(SourcesStrings.errUrlInvalid), findsNothing);
      expect(addCalls, 1);
      expect(doneId, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('SourceForm avoids AutofillGroup on desktop platforms', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(500, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_form(SourceKindDto.emby));
    final isMobile = Platform.isAndroid || Platform.isIOS;
    expect(
      find.byType(AutofillGroup),
      isMobile ? findsOneWidget : findsNothing,
    );
  });

  testWidgets(
    'disposing SourceForm while add() or update() is pending does not throw on disposed controllers',
    (tester) async {
      tester.view.physicalSize = const Size(500, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final addCompleter = Completer<AddSourceResult>();
      final updateCompleter = Completer<void>();
      final gateway = _StubSourceGateway();

      // 1. Add branch disposed mid-flight.
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sourceActionsProvider.overrideWith(
              (ref) => _DeferredSourceActions(
                ref,
                gateway: gateway,
                onAdd: (_) => addCompleter.future,
              ),
            ),
          ],
          child: MaterialApp(
            theme: lekisDarkTheme(),
            home: Scaffold(
              body: SourceForm(
                kind: SourceKindDto.emby,
                onBack: () {},
                onDone: (_) {},
              ),
            ),
          ),
        ),
      );

      final addFields = find.byType(TextFormField);
      await tester.enterText(addFields.at(0), 'http://192.168.1.10:8096/emby');
      await tester.enterText(addFields.at(1), 'secret-api-key');
      await tester.tap(find.text(SourcesStrings.testAndSave));
      await tester.pump();

      // Unmount SourceForm while add() is still pending.
      await tester.pumpWidget(const SizedBox.shrink());
      addCompleter.complete(const AddSourceResult(42, scanStarted: false));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // 2. Edit branch disposed mid-flight.
      const existing = SourceConfigDto(
        id: 42,
        kind: SourceKindDto.emby,
        name: 'Home Emby',
        addresses: ['http://192.168.1.10:8096/emby'],
        rootPath: '',
        credentialRef: 'ref-emby-42',
        options: {},
        enabled: true,
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sourceActionsProvider.overrideWith(
              (ref) => _DeferredSourceActions(
                ref,
                gateway: gateway,
                onUpdate: (_, _) => updateCompleter.future,
              ),
            ),
          ],
          child: MaterialApp(
            theme: lekisDarkTheme(),
            home: Scaffold(
              body: SourceForm(
                kind: SourceKindDto.emby,
                existing: existing,
                onBack: () {},
                onDone: (_) {},
              ),
            ),
          ),
        ),
      );

      final editFields = find.byType(TextFormField);
      await tester.enterText(editFields.at(1), 'new-secret-api-key');
      await tester.tap(find.text(SourcesStrings.saveChanges));
      await tester.pump();

      // Unmount SourceForm while update() is still pending.
      await tester.pumpWidget(const SizedBox.shrink());
      updateCompleter.complete();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'wide two-pane Emby add with fallback URL and focused password submits cleanly without sourcesNotFound flash',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final gateway = _StubSourceGateway();
      var loadCount = 0;
      final reloadCompleter = Completer<List<SourceConfigDto>>();
      const addedSource = SourceConfigDto(
        id: 77,
        kind: SourceKindDto.emby,
        name: 'Home Emby',
        addresses: [
          'http://192.168.1.10:8096/emby',
          'https://emby.example.com/emby',
        ],
        rootPath: '',
        credentialRef: 'ref-emby-77',
        options: {},
        enabled: true,
      );

      final container = ProviderContainer(
        overrides: [
          coreEventSourceProvider.overrideWithValue(const Stream.empty()),
          lanScannerProvider.overrideWithValue(() async => const []),
          sourceScanHistoryProvider.overrideWith((_) async => const {}),
          sourcesProvider.overrideWith(
            () => _ControllableSourcesNotifier(() {
              loadCount++;
              if (loadCount == 1) return Future.value(const []);
              return reloadCompleter.future;
            }),
          ),
          sourceActionsProvider.overrideWith(
            (ref) => _DeferredSourceActions(
              ref,
              gateway: gateway,
              onAdd: (draft) async {
                gateway.savedCredentials['ref-emby-77'] = draft.secret;
                ref.invalidate(sourcesProvider);
                return const AddSourceResult(77, scanStarted: false);
              },
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: LekisLocale(
            locale: const Locale('en'),
            child: MaterialApp(
              theme: lekisDarkTheme(),
              home: const SourcesPage(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Open AddSourcePane in the wide two-pane layout and pick Emby.
      await tester.tap(find.text(SourcesStrings.addSource).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text(SourcesStrings.kindEmby));
      await tester.pumpAndSettle();

      // Fill URL, fallback URL, and keep focus on the password/API key field.
      final formFields = find.byType(TextFormField);
      await tester.enterText(formFields.at(0), 'http://192.168.1.10:8096/emby');
      await tester.tap(find.text(SourcesStrings.moreOptions));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('source-form-alternates')),
        'https://emby.example.com/emby',
      );
      await tester.tap(formFields.at(1));
      await tester.enterText(formFields.at(1), 'emby-secret-token');
      await tester.pump();

      // Submit while password field is focused -> swaps AddSourcePane to SourceDetail.
      await tester.tap(find.text(SourcesStrings.testAndSave));
      await tester.pump();
      await tester.pump();

      // While sourcesProvider reloads (isLoading == true, previous value = []),
      // SourceDetail must show a loading spinner and NEVER flash sourcesNotFound.
      expect(tester.takeException(), isNull);
      expect(
        find.byKey(const ValueKey('source-detail.not-found')),
        findsNothing,
      );
      expect(find.byType(CircularProgressIndicator), findsWidgets);

      // Finish reload -> SourceDetail opens cleanly with saved credential cached.
      reloadCompleter.complete(const [addedSource]);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(
        find.byKey(const ValueKey('source-detail.not-found')),
        findsNothing,
      );
      expect(find.text('Home Emby'), findsWidgets);
      expect(find.text('https://emby.example.com/emby'), findsOneWidget);
      expect(gateway.hasCredentialCalls, 1);
    },
  );

  group('Emby & Jellyfin API Key | Username & Password auth toggle', () {
    for (final kind in const [SourceKindDto.emby, SourceKindDto.jellyfin]) {
      testWidgets(
        '${kind.name} validates Username & Password mode and submits via loginMediaServer without storing password in options',
        (tester) async {
          tester.view.physicalSize = const Size(520, 1400);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);

          final gateway = _StubSourceGateway()
            ..nextLogin = MediaServerLoginDto(
              userId: 'srv-user-99',
              serverName: 'Studio ${kind.name}',
              resolvedBaseUrl: kind == SourceKindDto.emby
                  ? 'http://192.168.1.10:8096/emby'
                  : 'http://192.168.1.10:8096',
            );
          int? doneId;

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                sourceActionsProvider.overrideWith(
                  (ref) => _NoScanSourceActions(ref, gateway: gateway),
                ),
              ],
              child: MaterialApp(
                theme: lekisDarkTheme(),
                home: Scaffold(
                  body: SourceForm(
                    kind: kind,
                    onBack: () {},
                    onDone: (id) => doneId = id,
                  ),
                ),
              ),
            ),
          );

          final authToggle = find.byKey(
            const ValueKey('media-server-auth-mode'),
          );
          expect(authToggle, findsOneWidget);
          expect(
            find.descendant(
              of: authToggle,
              matching: find.text(SourcesStrings.authApiKey),
            ),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: authToggle,
              matching: find.text(SourcesStrings.authUsernamePassword),
            ),
            findsOneWidget,
          );

          // Switch to Username & Password mode.
          await tester.tap(find.text(SourcesStrings.authUsernamePassword));
          await tester.pump();

          expect(find.text(SourcesStrings.fieldUsername), findsOneWidget);
          expect(find.text(SourcesStrings.fieldPassword), findsOneWidget);
          expect(find.text(SourcesStrings.passwordLoginNotice), findsOneWidget);

          // Submitting empty form triggers URL, Username, and Password validators.
          await tester.tap(find.text(SourcesStrings.testAndSave));
          await tester.pump();
          expect(find.text(SourcesStrings.errUrlRequired), findsOneWidget);
          expect(find.text(SourcesStrings.errUsernameRequired), findsOneWidget);
          expect(find.text(SourcesStrings.errPasswordRequired), findsOneWidget);
          expect(gateway.loginCalls, isEmpty);
          expect(gateway.addedSources, isEmpty);

          // Fill URL, username, and password, then submit.
          final fields = find.byType(TextFormField);
          await tester.enterText(fields.at(0), 'http://192.168.1.10:8096');
          await tester.enterText(fields.at(1), 'alice');
          await tester.enterText(fields.at(2), 'super-secret-pw');

          final pwTextField = tester.widget<TextField>(
            find.descendant(of: fields.at(2), matching: find.byType(TextField)),
          );
          expect(pwTextField.obscureText, isTrue);

          await tester.tap(find.text(SourcesStrings.testAndSave));
          await tester.pump();
          await tester.pump();

          expect(doneId, 1);
          expect(gateway.loginCalls.length, 1);
          expect(gateway.loginCalls.single.kind, kind);
          expect(gateway.loginCalls.single.username, 'alice');
          expect(gateway.loginCalls.single.password, 'super-secret-pw');
          expect(gateway.setCredentialCalls, isEmpty);

          expect(gateway.addedSources.length, 1);
          final saved = gateway.addedSources.single;
          expect(saved.credentialRef, gateway.loginCalls.single.credentialRef);
          expect(saved.options['username'], 'alice');
          expect(saved.options['user_id'], 'srv-user-99');
          expect(saved.options.values.contains('super-secret-pw'), isFalse);
          expect(
            saved.addresses.any((a) => a.contains('super-secret-pw')),
            isFalse,
          );
          // Password controller must be cleared while mounted before onDone.
          expect(pwTextField.controller?.text, isEmpty);
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets(
      'Emby password login failure leaves no orphan source and surfaces error',
      (tester) async {
        tester.view.physicalSize = const Size(520, 1400);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final gateway = _StubSourceGateway()
          ..loginError = const CoreError(
            kind: ErrorKind.auth,
            detail: 'invalid username or password',
          );
        var doneCount = 0;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sourceActionsProvider.overrideWith(
                (ref) => _NoScanSourceActions(ref, gateway: gateway),
              ),
            ],
            child: MaterialApp(
              theme: lekisDarkTheme(),
              home: Scaffold(
                body: SourceForm(
                  kind: SourceKindDto.emby,
                  onBack: () {},
                  onDone: (_) => doneCount++,
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text(SourcesStrings.authUsernamePassword));
        await tester.pump();

        final fields = find.byType(TextFormField);
        await tester.enterText(fields.at(0), 'http://192.168.1.10:8096');
        await tester.enterText(fields.at(1), 'alice');
        await tester.enterText(fields.at(2), 'wrong-password');

        await tester.tap(find.text(SourcesStrings.testAndSave));
        await tester.pumpAndSettle();

        expect(gateway.loginCalls.length, 1);
        expect(gateway.addedSources, isEmpty);
        expect(doneCount, 0);
        expect(find.text(SourcesStrings.errAuth), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'editing password-auth Emby restores Username & Password mode and saves metadata without re-entering password',
      (tester) async {
        tester.view.physicalSize = const Size(520, 1400);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final gateway = _StubSourceGateway()
          ..savedCredentials['ref-emby-pw'] = 'saved-access-token';
        const existing = SourceConfigDto(
          id: 18,
          kind: SourceKindDto.emby,
          name: 'Home Emby',
          addresses: ['http://192.168.1.10:8096/emby'],
          rootPath: '',
          credentialRef: 'ref-emby-pw',
          options: {'username': 'alice', 'user_id': 'emby-uid-18'},
          enabled: true,
        );
        int? doneId;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sourceActionsProvider.overrideWith(
                (ref) => _NoScanSourceActions(ref, gateway: gateway),
              ),
            ],
            child: MaterialApp(
              theme: lekisDarkTheme(),
              home: Scaffold(
                body: SourceForm(
                  kind: SourceKindDto.emby,
                  existing: existing,
                  onBack: () {},
                  onDone: (id) => doneId = id,
                ),
              ),
            ),
          ),
        );

        // Restored into Username & Password mode with username prefilled & saved credential tile.
        expect(find.text(SourcesStrings.fieldUsername), findsOneWidget);
        expect(find.text('alice'), findsOneWidget);
        expect(find.text(SourcesStrings.credentialSavedNotice), findsOneWidget);

        // Update name only and save without re-entering password.
        final nameField = find.widgetWithText(TextFormField, 'Home Emby');
        await tester.enterText(nameField, 'Studio Emby');
        await tester.tap(find.text(SourcesStrings.saveChanges));
        await tester.pump();
        await tester.pump();

        expect(doneId, 18);
        expect(gateway.loginCalls, isEmpty);
        expect(gateway.setCredentialCalls, isEmpty);
        expect(gateway.updatedSources.length, 1);
        final updated = gateway.updatedSources.single;
        expect(updated.name, 'Studio Emby');
        expect(updated.credentialRef, 'ref-emby-pw');
        expect(updated.options['username'], 'alice');
        expect(updated.options['user_id'], 'emby-uid-18');
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'editing API-key Emby restores API Key mode and requires credentials when switching to Username & Password',
      (tester) async {
        tester.view.physicalSize = const Size(520, 1400);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final gateway = _StubSourceGateway()
          ..savedCredentials['ref-emby-key'] = 'existing-api-key';
        const existing = SourceConfigDto(
          id: 21,
          kind: SourceKindDto.emby,
          name: 'API Key Emby',
          addresses: ['http://192.168.1.10:8096/emby'],
          rootPath: '',
          credentialRef: 'ref-emby-key',
          options: {},
          enabled: true,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sourceActionsProvider.overrideWith(
                (ref) => _NoScanSourceActions(ref, gateway: gateway),
              ),
            ],
            child: MaterialApp(
              theme: lekisDarkTheme(),
              home: Scaffold(
                body: SourceForm(
                  kind: SourceKindDto.emby,
                  existing: existing,
                  onBack: () {},
                  onDone: (_) {},
                ),
              ),
            ),
          ),
        );

        // Restored into API Key mode (no username field, saved credential tile visible).
        expect(find.text(SourcesStrings.fieldUsername), findsNothing);
        expect(find.text(SourcesStrings.credentialSavedNotice), findsOneWidget);

        // Switching auth mode hides the saved tile and requires username + password.
        await tester.tap(find.text(SourcesStrings.authUsernamePassword));
        await tester.pump();

        expect(find.text(SourcesStrings.fieldUsername), findsOneWidget);
        expect(find.text(SourcesStrings.fieldPassword), findsOneWidget);
        expect(find.text(SourcesStrings.credentialSavedNotice), findsNothing);

        await tester.tap(find.text(SourcesStrings.saveChanges));
        await tester.pump();
        expect(find.text(SourcesStrings.errUsernameRequired), findsOneWidget);
        expect(find.text(SourcesStrings.errPasswordRequired), findsOneWidget);
        expect(gateway.updatedSources, isEmpty);
      },
    );

    for (final kind in const [SourceKindDto.emby, SourceKindDto.jellyfin]) {
      testWidgets(
        'clicking Replace password on ${kind.name} password-auth source rejects empty submission and allows Keep password',
        (tester) async {
          tester.view.physicalSize = const Size(520, 1400);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);

          final gateway = _StubSourceGateway()
            ..savedCredentials['ref-pw'] = 'saved-access-token';
          final existing = SourceConfigDto(
            id: 25,
            kind: kind,
            name: 'Edit ${kind.name}',
            addresses: const ['http://192.168.1.10:8096'],
            rootPath: '',
            credentialRef: 'ref-pw',
            options: const {'username': 'alice', 'user_id': 'uid-alice'},
            enabled: true,
          );
          int? doneId;

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                sourceActionsProvider.overrideWith(
                  (ref) => _NoScanSourceActions(ref, gateway: gateway),
                ),
              ],
              child: MaterialApp(
                theme: lekisDarkTheme(),
                home: Scaffold(
                  body: SourceForm(
                    kind: kind,
                    existing: existing,
                    onBack: () {},
                    onDone: (id) => doneId = id,
                  ),
                ),
              ),
            ),
          );

          expect(find.text(SourcesStrings.replacePassword), findsOneWidget);
          await tester.tap(find.text(SourcesStrings.replacePassword));
          await tester.pump();

          expect(find.text(SourcesStrings.newPassword), findsOneWidget);
          expect(find.text(SourcesStrings.keepPassword), findsOneWidget);

          // Empty submission must fail validation instead of silently keeping old token.
          await tester.tap(find.text(SourcesStrings.saveChanges));
          await tester.pump();
          expect(find.text(SourcesStrings.errPasswordRequired), findsOneWidget);
          expect(gateway.loginCalls, isEmpty);
          expect(gateway.updatedSources, isEmpty);
          expect(doneId, isNull);

          // Test connection with empty new password is also rejected by validation.
          await tester.tap(find.byKey(const ValueKey('source-form-test')));
          await tester.pump();
          expect(find.text(SourcesStrings.errPasswordRequired), findsOneWidget);
          expect(gateway.loginCalls, isEmpty);

          // Clicking Keep password hides the password field and allows saving metadata.
          await tester.tap(find.text(SourcesStrings.keepPassword));
          await tester.pump();
          expect(
            find.text(SourcesStrings.credentialSavedNotice),
            findsOneWidget,
          );

          await tester.tap(find.text(SourcesStrings.saveChanges));
          await tester.pump();
          await tester.pump();
          expect(doneId, 25);
          expect(gateway.loginCalls, isEmpty);
          expect(gateway.updatedSources.length, 1);
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets(
      'changing username on password-auth Emby clears stale user_id when login returns empty userId',
      (tester) async {
        tester.view.physicalSize = const Size(520, 1400);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final gateway = _StubSourceGateway()
          ..savedCredentials['ref-emby-pw'] = 'saved-access-token'
          ..nextLogin = const MediaServerLoginDto(
            userId: '',
            serverName: 'Home Emby',
            resolvedBaseUrl: 'http://192.168.1.10:8096/emby',
          );
        const existing = SourceConfigDto(
          id: 30,
          kind: SourceKindDto.emby,
          name: 'Home Emby',
          addresses: ['http://192.168.1.10:8096/emby'],
          rootPath: '',
          credentialRef: 'ref-emby-pw',
          options: {'username': 'alice', 'user_id': 'stale-alice-uid'},
          enabled: true,
        );
        int? doneId;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sourceActionsProvider.overrideWith(
                (ref) => _NoScanSourceActions(ref, gateway: gateway),
              ),
            ],
            child: MaterialApp(
              theme: lekisDarkTheme(),
              home: Scaffold(
                body: SourceForm(
                  kind: SourceKindDto.emby,
                  existing: existing,
                  onBack: () {},
                  onDone: (id) => doneId = id,
                ),
              ),
            ),
          ),
        );

        // Change username from alice -> bob; reauth forces password input.
        await tester.enterText(
          find.widgetWithText(TextFormField, 'alice'),
          'bob',
        );
        await tester.pump();

        expect(find.text(SourcesStrings.fieldPassword), findsOneWidget);
        final fields = find.byType(TextFormField);
        await tester.enterText(fields.at(2), 'bob-new-pw');
        await tester.tap(find.text(SourcesStrings.saveChanges));
        await tester.pump();
        await tester.pump();

        expect(doneId, 30);
        expect(gateway.loginCalls.length, 1);
        expect(gateway.loginCalls.single.username, 'bob');
        expect(gateway.updatedSources.length, 1);
        final updated = gateway.updatedSources.single;
        expect(updated.options['username'], 'bob');
        expect(updated.options.containsKey('user_id'), isFalse);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
