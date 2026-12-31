// 音源凭据的读写顺序：先写凭据，再写配置；删除时先删音源，再删凭据。
//
// 这里刻意只把 `credential_ref` 放进数据库，密码只在 Dart 内存里短暂停留，
// 交给核心后立刻 `forgetSecret()`。编辑时没有输入新密码就沿用原来的引用，
// 不会、也无法把已保存的密码读回界面。

import 'dart:math';

import '../../bridge/dto.dart';
import 'source_draft.dart';
import 'source_gateway.dart';

class SourceCredentialService {
  SourceCredentialService(this._gateway, {String Function()? newRef})
    : _newRef = newRef ?? _defaultRef;

  final SourceGateway _gateway;
  final String Function() _newRef;

  /// 新音源：有密码时先生成引用并写凭据，再保存配置。保存失败会清掉刚写的凭据。
  ///
  /// Jellyfin / Emby 用户名密码模式下，先调用 `loginMediaServer` 在 Rust 侧换取
  /// AccessToken 并直接加密写入 `ref`（密码永不落盘），登录失败则直接抛出且不留孤儿音源。
  Future<int> add(SourceDraft draft) async {
    final secret = draft.credentialSecret;
    final usesSecret = draft.usesCredential && secret.isNotEmpty;
    final ref = usesSecret ? _newRef() : null;
    if (ref != null) {
      if (draft.usesMediaServerPasswordAuth) {
        try {
          final login = await _gateway.loginMediaServer(
            kind: draft.kind,
            baseUrl: normalizeHttpUrl(draft.url),
            username: draft.username.trim(),
            password: secret,
            credentialRef: ref,
          );
          _applyLoginResult(draft, login, fillName: true);
        } catch (_) {
          draft.forgetSecret();
          rethrow;
        }
      } else {
        await _gateway.setCredential(ref, secret);
      }
    }
    try {
      return await _gateway.addSource(draft.toConfig(credentialRef: ref));
    } catch (_) {
      if (ref != null) await _deleteQuietly(ref);
      rethrow;
    } finally {
      draft.forgetSecret();
    }
  }

  /// 编辑音源：没填新密码就保留旧引用；换了密码则覆盖同一个引用（或新建一个）。
  /// 改成访客 / 匿名访问时把旧凭据删掉，地址和 options 里仍然不放密码。
  Future<void> update(SourceConfigDto existing, SourceDraft draft) async {
    final oldRef = _nonEmpty(existing.credentialRef);
    final secret = draft.credentialSecret;
    final String? ref;
    final String? secretToWrite;
    if (!draft.usesCredential) {
      ref = null;
      secretToWrite = null;
    } else if (secret.isNotEmpty) {
      ref = oldRef ?? _newRef();
      secretToWrite = secret;
    } else {
      // 没有重新输入密码：沿用已保存的引用。即使旧配置没有引用，
      // 也不会凭空造一个空凭据。
      ref = oldRef;
      secretToWrite = null;
    }

    final createdRef = ref != null && ref != oldRef;
    if (secretToWrite != null) {
      if (draft.usesMediaServerPasswordAuth) {
        try {
          final login = await _gateway.loginMediaServer(
            kind: draft.kind,
            baseUrl: normalizeHttpUrl(draft.url),
            username: draft.username.trim(),
            password: secretToWrite,
            credentialRef: ref!,
          );
          _applyLoginResult(draft, login, fillName: false);
        } catch (_) {
          draft.forgetSecret();
          rethrow;
        }
      } else {
        await _gateway.setCredential(ref!, secretToWrite);
      }
    }
    try {
      await _gateway.updateSource(
        draft.toConfig(id: existing.id, credentialRef: ref),
      );
    } catch (_) {
      // 新引用还没被任何音源使用，回滚掉；覆盖旧引用时无法还原旧密码，
      // 但音源配置没变，下次用户还可以再替换一次。
      if (createdRef) await _deleteQuietly(ref);
      rethrow;
    } finally {
      draft.forgetSecret();
    }

    if (oldRef != null && oldRef != ref) {
      await _gateway.deleteCredential(oldRef);
    }
  }

  /// 删除音源后清掉它的凭据。返回凭据是否清理成功；音源本身已经删掉时，
  /// 凭据清理失败不该把界面卡在“没删掉”的状态。
  Future<bool> delete(SourceConfigDto source) async {
    final id = source.id;
    if (id == null) return false;
    await _gateway.removeSource(id.toInt());
    final ref = _nonEmpty(source.credentialRef);
    if (ref == null) return true;
    try {
      await _gateway.deleteCredential(ref);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// 详情页的“测试连接”：直接测已保存的配置，密码由核心按引用读取。
  Future<void> test(SourceConfigDto source) => _gateway.testSource(source);

  /// 表单里的“测试连接”：密码还没保存时用临时引用，测完立刻删掉，
  /// 不污染正式凭据，也不需要先把音源写进数据库。
  Future<void> testDraft(SourceDraft draft, {SourceConfigDto? existing}) =>
      _withDraftConfig(draft, existing, _gateway.testSource);

  /// 列出草稿里主机上的 SMB 共享 / NFS 导出（凭据处理同 [testDraft]）。
  Future<List<ShareDto>> listShares(
    SourceDraft draft, {
    SourceConfigDto? existing,
  }) => _withDraftConfig(draft, existing, _gateway.listShares);

  /// 浏览草稿配置根目录下 `path` 的子文件夹（凭据处理同 [testDraft]）。
  Future<SourceListingDto> browse(
    SourceDraft draft,
    String path, {
    SourceConfigDto? existing,
  }) => _withDraftConfig(
    draft,
    existing,
    (config) => _gateway.browseSource(config, path),
  );

  /// 用草稿拼一次配置，交给 [body] 反复调用（文件夹浏览器会走很多层）。
  ///
  /// 每次 `browse` 都重写一遍凭据库太浪费：临时凭据是 DPAPI / Keystore 密封
  /// 后整文件重写 + fsync，一层目录两次写。这里一次 set、一次 delete。
  Future<T> withPreparedConfig<T>(
    SourceDraft draft,
    Future<T> Function(SourceConfigDto config) body, {
    SourceConfigDto? existing,
  }) => _withDraftConfig(draft, existing, body);

  /// 用 [withPreparedConfig] 给出的配置浏览子目录。
  Future<SourceListingDto> browseConfig(SourceConfigDto config, String path) =>
      _gateway.browseSource(config, path);

  /// 用草稿拼出配置并执行 `action`。刚输入的密码写进临时引用，用完立刻删掉；
  /// 没输入新密码时沿用已保存音源的引用。
  Future<T> _withDraftConfig<T>(
    SourceDraft draft,
    SourceConfigDto? existing,
    Future<T> Function(SourceConfigDto config) action,
  ) async {
    final existingRef = _nonEmpty(existing?.credentialRef);
    final secret = draft.credentialSecret;
    final tempRef = draft.usesCredential && secret.isNotEmpty
        ? _newRef()
        : null;
    final ref = tempRef ?? (draft.usesCredential ? existingRef : null);
    var effectiveUrl = draft.url;
    var effectiveUserId = draft.userId;
    if (tempRef != null) {
      if (draft.usesMediaServerPasswordAuth) {
        final login = await _gateway.loginMediaServer(
          kind: draft.kind,
          baseUrl: normalizeHttpUrl(draft.url),
          username: draft.username.trim(),
          password: secret,
          credentialRef: tempRef,
        );
        if (login.userId.trim().isNotEmpty) {
          effectiveUserId = login.userId.trim();
        }
        if (login.resolvedBaseUrl.trim().isNotEmpty) {
          effectiveUrl = login.resolvedBaseUrl.trim();
        }
      } else {
        await _gateway.setCredential(tempRef, secret);
      }
    }
    try {
      final effectiveDraft =
          effectiveUrl == draft.url && effectiveUserId == draft.userId
          ? draft
          : SourceDraft(
              kind: draft.kind,
              name: draft.name,
              host: draft.host,
              share: draft.share,
              path: draft.path,
              url: effectiveUrl,
              username: draft.username,
              guest: draft.guest,
              port: draft.port,
              useKey: draft.useKey,
              usePasswordAuth: draft.usePasswordAuth,
              userId: effectiveUserId,
              alternateAddresses: draft.alternateAddresses,
              scanMode: draft.scanMode,
              includeFolders: draft.includeFolders,
              includeFiles: draft.includeFiles,
              fastScan: draft.fastScan,
            );
      return await action(effectiveDraft.toConfig(credentialRef: ref));
    } finally {
      if (tempRef != null) await _deleteQuietly(tempRef);
    }
  }

  void _applyLoginResult(
    SourceDraft draft,
    MediaServerLoginDto login, {
    required bool fillName,
  }) {
    final userId = login.userId.trim();
    if (userId.isNotEmpty) draft.userId = userId;
    final resolvedUrl = login.resolvedBaseUrl.trim();
    if (resolvedUrl.isNotEmpty) draft.url = resolvedUrl;
    if (fillName && draft.name.trim().isEmpty) {
      final serverName = login.serverName?.trim() ?? '';
      if (serverName.isNotEmpty) draft.name = serverName;
    }
  }

  /// 某个引用是否已保存凭据（不返回内容）。
  bool hasCredential(String credentialRef) =>
      _gateway.hasCredential(credentialRef);

  Future<void> _deleteQuietly(String ref) async {
    try {
      await _gateway.deleteCredential(ref);
    } catch (_) {
      // 清理失败时不在测试 / 保存失败的主错误上再盖一层错误。
    }
  }

  static String? _nonEmpty(String? value) {
    final trimmed = value?.trim() ?? '';
    return trimmed.isEmpty ? null : trimmed;
  }

  static String _defaultRef() {
    final random = Random.secure();
    final suffix = List.generate(4, (_) => random.nextInt(1 << 32)).join('.');
    return 'lekis.source.${DateTime.now().microsecondsSinceEpoch}.$suffix';
  }
}
