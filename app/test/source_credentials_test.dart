import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/features/sources/source_credentials.dart';
import 'package:lekis/src/features/sources/source_draft.dart';
import 'package:lekis/src/features/sources/source_gateway.dart';
import 'package:lekis/src/bridge/dto.dart';

void main() {
  late _FakeGateway gateway;
  late SourceCredentialService service;
  var refs = 0;

  setUp(() {
    gateway = _FakeGateway();
    refs = 0;
    service = SourceCredentialService(gateway, newRef: () => 'ref-${++refs}');
  });

  SourceConfigDto smbConfig({String? ref = 'ref-existing'}) => SourceConfigDto(
    id: 7,
    kind: SourceKindDto.smb,
    name: 'NAS',
    addresses: const ['smb://nas/music'],
    rootPath: '',
    credentialRef: ref,
    options: const {'username': 'ao'},
    enabled: true,
  );

  test(
    'add writes the credential before the source and keeps it out of config',
    () async {
      final draft = SourceDraft(
        kind: SourceKindDto.smb,
        name: 'NAS',
        host: 'nas',
        share: 'music',
        username: 'ao',
        secret: 'hunter2',
      );

      final id = await service.add(draft);

      expect(id, gateway.nextId);
      expect(gateway.calls, ['set:ref-1', 'add']);
      expect(gateway.credentials['ref-1'], 'hunter2');
      expect(draft.secret, isEmpty);
      final saved = gateway.lastAdded!;
      expect(saved.credentialRef, 'ref-1');
      expect(saved.addresses.single.contains('hunter2'), isFalse);
      expect(saved.options.values.contains('hunter2'), isFalse);
      expect(saved.options['username'], 'ao');
    },
  );

  test('add failure removes the orphan credential', () async {
    gateway.addError = StateError('add failed');
    final draft = SourceDraft(
      kind: SourceKindDto.webDav,
      host: 'nas',
      url: 'https://nas/music',
      username: 'ao',
      secret: 'hunter2',
    );

    await expectLater(service.add(draft), throwsStateError);

    expect(gateway.calls, ['set:ref-1', 'add', 'delete:ref-1']);
    expect(gateway.credentials, isEmpty);
  });

  test('guest SMB saves without any credential', () async {
    final draft = SourceDraft(
      kind: SourceKindDto.smb,
      host: 'nas',
      share: 'music',
      guest: true,
    );

    await service.add(draft);

    expect(gateway.calls, ['add']);
    expect(gateway.lastAdded!.credentialRef, isNull);
    expect(gateway.lastAdded!.options.containsKey('username'), isFalse);
  });

  test('edit without a new password keeps the saved credential', () async {
    final existing = smbConfig();
    gateway.credentials['ref-existing'] = 'old-secret';
    final draft = SourceDraft.fromConfig(existing)..name = 'Living room';

    await service.update(existing, draft);

    expect(gateway.calls, ['update']);
    final updated = gateway.lastUpdated!;
    expect(updated.name, 'Living room');
    expect(updated.credentialRef, 'ref-existing');
    expect(updated.addresses.single, 'smb://nas/music');
    expect(updated.options['username'], 'ao');
    expect(gateway.credentials['ref-existing'], 'old-secret');
  });

  test('replacing the password reuses the same reference', () async {
    final existing = smbConfig();
    gateway.credentials['ref-existing'] = 'old-secret';
    final draft = SourceDraft.fromConfig(existing)..secret = 'new-secret';

    await service.update(existing, draft);

    expect(gateway.calls, ['set:ref-existing', 'update']);
    expect(gateway.credentials['ref-existing'], 'new-secret');
    expect(gateway.lastUpdated!.credentialRef, 'ref-existing');
    expect(draft.secret, isEmpty);
  });

  test(
    'switching to guest updates first, then deletes the old credential',
    () async {
      final existing = smbConfig();
      gateway.credentials['ref-existing'] = 'old-secret';
      final draft = SourceDraft.fromConfig(existing)
        ..guest = true
        ..username = '';

      await service.update(existing, draft);

      expect(gateway.calls, ['update', 'delete:ref-existing']);
      expect(gateway.lastUpdated!.credentialRef, isNull);
      expect(gateway.lastUpdated!.options.containsKey('username'), isFalse);
      expect(gateway.credentials, isEmpty);
    },
  );

  test(
    'walks a folder tree with one temporary credential write, not two per tap',
    () async {
      final draft = SourceDraft(
        kind: SourceKindDto.smb,
        name: 'NAS',
        host: 'nas.local',
        share: 'music',
        username: 'ao',
        secret: 'hunter2',
      );

      final listings = await service.withPreparedConfig(draft, (config) async {
        // 浏览器点进三层目录，每层一次 browse。
        for (final path in ['', 'Albums', 'Albums/Live']) {
          await service.browseConfig(config, path);
        }
        return 1;
      });

      expect(listings, 1);
      expect(
        gateway.calls.where((c) => c.startsWith('set:')).length,
        1,
        reason: '临时凭据只写一次（以前每次 browse 都写一遍）',
      );
      expect(gateway.calls.where((c) => c.startsWith('delete:')).length, 1);
      expect(gateway.calls.where((c) => c.startsWith('browse:')).length, 3);
      // 临时凭据已经从凭据库里删掉（草稿自己的 secret 由调用方 forgetSecret）。
      expect(gateway.credentials, isEmpty);
    },
  );

  test('delete removes the source before its credential', () async {
    final existing = smbConfig();
    gateway.credentials['ref-existing'] = 'old-secret';

    final cleaned = await service.delete(existing);

    expect(cleaned, isTrue);
    expect(gateway.calls, ['remove:7', 'delete:ref-existing']);
    expect(gateway.credentials, isEmpty);
  });

  test('delete reports a credential cleanup failure without failing the source delete', () async {
    final existing = smbConfig();
    gateway.failDeleteCredential = true;

    final cleaned = await service.delete(existing);

    expect(cleaned, isFalse);
    expect(gateway.calls, ['remove:7', 'delete:ref-existing']);
  });

  test(
    'testDraft uses a temporary reference and removes it afterwards',
    () async {
      final draft = SourceDraft(
        kind: SourceKindDto.jellyfin,
        url: 'http://jellyfin:8096',
        secret: 'api-key',
      );

      await service.testDraft(draft);

      expect(gateway.calls, ['set:ref-1', 'test', 'delete:ref-1']);
      expect(gateway.lastTested!.credentialRef, 'ref-1');
      expect(gateway.lastTested!.addresses.single, 'http://jellyfin:8096');
      expect(gateway.lastTested!.options.values.contains('api-key'), isFalse);
      expect(gateway.credentials, isEmpty);
    },
  );

  test(
    'testing a saved source reads the existing credential by reference',
    () async {
      final existing = smbConfig();
      gateway.credentials['ref-existing'] = 'old-secret';

      await service.test(existing);

      expect(gateway.calls, ['test']);
      expect(gateway.lastTested, same(existing));
      expect(gateway.credentials['ref-existing'], 'old-secret');
    },
  );

  test('Emby password auth calls loginMediaServer before addSource and never stores password in options', () async {
    gateway.nextLogin = const MediaServerLoginDto(
      userId: 'emby-uid-42',
      serverName: 'Living Room Emby',
      resolvedBaseUrl: 'http://192.168.1.10:8096/emby',
    );
    final draft = SourceDraft(
      kind: SourceKindDto.emby,
      url: 'http://192.168.1.10:8096',
      username: 'alice',
      secret: 'top-secret-pw',
      usePasswordAuth: true,
    );

    final id = await service.add(draft);

    expect(id, gateway.nextId);
    expect(gateway.calls, ['login:ref-1', 'add']);
    expect(draft.secret, isEmpty);
    final saved = gateway.lastAdded!;
    expect(saved.credentialRef, 'ref-1');
    expect(saved.name, 'Living Room Emby');
    expect(saved.addresses, ['http://192.168.1.10:8096/emby']);
    expect(saved.options['username'], 'alice');
    expect(saved.options['user_id'], 'emby-uid-42');
    expect(saved.options.values.contains('top-secret-pw'), isFalse);
    expect(gateway.credentials['ref-1'], isNot('top-secret-pw'));
  });

  test('Emby password auth login failure leaves no orphan source and clears secret', () async {
    gateway.loginError = StateError('invalid credentials');
    final draft = SourceDraft(
      kind: SourceKindDto.emby,
      url: 'http://192.168.1.10:8096',
      username: 'alice',
      secret: 'wrong-pw',
      usePasswordAuth: true,
    );

    await expectLater(service.add(draft), throwsStateError);

    expect(gateway.calls, ['login:ref-1']);
    expect(gateway.lastAdded, isNull);
    expect(gateway.credentials, isEmpty);
    expect(draft.secret, isEmpty);
  });

  test(
    'Emby password auth addSource failure deletes newly stored access token',
    () async {
      gateway.addError = StateError('db error');
      final draft = SourceDraft(
        kind: SourceKindDto.emby,
        url: 'http://192.168.1.10:8096',
        username: 'alice',
        secret: 'good-pw',
        usePasswordAuth: true,
      );

      await expectLater(service.add(draft), throwsStateError);

      expect(gateway.calls, ['login:ref-1', 'add', 'delete:ref-1']);
      expect(gateway.credentials, isEmpty);
      expect(draft.secret, isEmpty);
    },
  );

  test('editing password-auth Jellyfin without password preserves token and user_id; switching to API key clears them', () async {
    const existing = SourceConfigDto(
      id: 9,
      kind: SourceKindDto.jellyfin,
      name: 'My Jellyfin',
      addresses: ['http://jf.local:8096'],
      rootPath: '',
      credentialRef: 'ref-jf',
      options: {'username': 'bob', 'user_id': 'jf-user-9'},
      enabled: true,
    );
    gateway.credentials['ref-jf'] = 'stored-token';

    final metaDraft = SourceDraft.fromConfig(existing)..name = 'Renamed JF';
    expect(metaDraft.usePasswordAuth, isTrue);
    expect(metaDraft.userId, 'jf-user-9');

    await service.update(existing, metaDraft);
    expect(gateway.calls, ['update']);
    expect(gateway.lastUpdated!.name, 'Renamed JF');
    expect(gateway.lastUpdated!.credentialRef, 'ref-jf');
    expect(gateway.lastUpdated!.options['username'], 'bob');
    expect(gateway.lastUpdated!.options['user_id'], 'jf-user-9');

    // Switch to API key mode -> writes API key and clears username/user_id.
    gateway.calls.clear();
    final apiKeyDraft = SourceDraft.fromConfig(existing)
      ..usePasswordAuth = false
      ..secret = 'fresh-api-key';
    await service.update(existing, apiKeyDraft);
    expect(gateway.calls, ['set:ref-jf', 'update']);
    expect(gateway.credentials['ref-jf'], 'fresh-api-key');
    expect(gateway.lastUpdated!.options.containsKey('username'), isFalse);
    expect(gateway.lastUpdated!.options.containsKey('user_id'), isFalse);
  });

  test('testDraft in Emby password mode logs into a temporary ref and deletes it afterwards', () async {
    gateway.nextLogin = const MediaServerLoginDto(
      userId: 'emby-u1',
      serverName: 'Test Emby',
      resolvedBaseUrl: 'http://192.168.1.10:8096/emby',
    );
    final draft = SourceDraft(
      kind: SourceKindDto.emby,
      url: 'http://192.168.1.10:8096',
      username: 'alice',
      secret: 'pw-123',
      usePasswordAuth: true,
    );

    await service.testDraft(draft);

    expect(gateway.calls, ['login:ref-1', 'test', 'delete:ref-1']);
    expect(gateway.lastTested!.addresses, ['http://192.168.1.10:8096/emby']);
    expect(gateway.lastTested!.options['user_id'], 'emby-u1');
    expect(gateway.lastTested!.options['username'], 'alice');
    expect(gateway.lastTested!.options.values.contains('pw-123'), isFalse);
    expect(gateway.credentials, isEmpty);
  });

  test('re-authenticating password-auth media server clears stale user_id when loginMediaServer returns empty userId', () async {
    const existing = SourceConfigDto(
      id: 12,
      kind: SourceKindDto.emby,
      name: 'Home Emby',
      addresses: ['http://192.168.1.10:8096/emby'],
      rootPath: '',
      credentialRef: 'ref-emby',
      options: {'username': 'alice', 'user_id': 'stale-alice-uid'},
      enabled: true,
    );
    gateway.credentials['ref-emby'] = 'old-alice-token';
    gateway.nextLogin = const MediaServerLoginDto(
      userId: '   ',
      serverName: 'Home Emby',
      resolvedBaseUrl: 'http://192.168.1.10:8096/emby',
    );

    // Even if a draft still carries the prior userId, testDraft must drop it.
    final testDraft = SourceDraft.fromConfig(existing)
      ..username = 'bob'
      ..secret = 'bob-pw';
    expect(testDraft.userId, 'stale-alice-uid');
    await service.testDraft(testDraft, existing: existing);
    expect(gateway.lastTested!.options['username'], 'bob');
    expect(gateway.lastTested!.options.containsKey('user_id'), isFalse);

    // And update() must unconditionally assign trimmed empty userId so stale user_id never persists.
    gateway.calls.clear();
    final updateDraft = SourceDraft.fromConfig(existing)
      ..username = 'bob'
      ..secret = 'bob-pw';
    await service.update(existing, updateDraft);
    expect(gateway.calls, ['login:ref-emby', 'update']);
    expect(gateway.lastUpdated!.options['username'], 'bob');
    expect(gateway.lastUpdated!.options.containsKey('user_id'), isFalse);
    expect(updateDraft.userId, isEmpty);
  });
}

class _FakeGateway implements SourceGateway {
  final Map<String, String> credentials = {};
  final List<String> calls = [];
  int nextId = 41;
  SourceConfigDto? lastAdded;
  SourceConfigDto? lastUpdated;
  SourceConfigDto? lastTested;
  Object? addError;
  Object? removeError;
  Object? testError;
  Object? loginError;
  MediaServerLoginDto? nextLogin;
  bool failDeleteCredential = false;

  @override
  Future<int> addSource(SourceConfigDto source) async {
    calls.add('add');
    if (addError != null) throw addError!;
    lastAdded = source;
    return nextId;
  }

  @override
  Future<void> updateSource(SourceConfigDto source) async {
    calls.add('update');
    lastUpdated = source;
  }

  @override
  Future<void> removeSource(int sourceId) async {
    calls.add('remove:$sourceId');
    if (removeError != null) throw removeError!;
  }

  @override
  Future<void> testSource(SourceConfigDto source) async {
    calls.add('test');
    if (testError != null) throw testError!;
    lastTested = source;
  }

  @override
  Future<List<ShareDto>> listShares(SourceConfigDto source) async {
    calls.add('shares');
    return const [];
  }

  @override
  Future<SourceListingDto> browseSource(
    SourceConfigDto source,
    String path,
  ) async {
    calls.add('browse:$path');
    return const SourceListingDto(
      folders: [],
      audioFiles: 0,
      files: [],
      importedFolders: [],
    );
  }

  @override
  Future<void> setCredential(String credentialRef, String secret) async {
    calls.add('set:$credentialRef');
    credentials[credentialRef] = secret;
  }

  @override
  Future<void> deleteCredential(String credentialRef) async {
    calls.add('delete:$credentialRef');
    if (failDeleteCredential) throw StateError('delete failed');
    credentials.remove(credentialRef);
  }

  @override
  bool hasCredential(String credentialRef) =>
      credentials.containsKey(credentialRef);

  @override
  Future<MediaServerLoginDto> loginMediaServer({
    required SourceKindDto kind,
    required String baseUrl,
    required String username,
    required String password,
    required String credentialRef,
  }) async {
    calls.add('login:$credentialRef');
    if (loginError != null) throw loginError!;
    credentials[credentialRef] = 'access-token-for-$username';
    return nextLogin ??
        MediaServerLoginDto(
          userId: 'uid-$username',
          serverName: null,
          resolvedBaseUrl: baseUrl,
        );
  }
}
