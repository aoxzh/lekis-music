// “添加 / 编辑音源”表单背后的纯数据模型：字段校验、默认名称、拼成 SourceConfigDto。
// 这里不碰任何界面代码，也不保存任何密码，方便单测。

import 'dart:convert';

import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';

import '../../bridge/dto.dart';
import 'strings.dart';

/// 文件系统类音源的扫描策略（持久化在 `SourceConfig.options["scan_mode"]`）。
enum SourceScanMode {
  /// 扫描音源根目录下的全部文件（默认，兼容历史配置）。
  all('all'),

  /// 仅扫描用户勾选的文件夹与单曲。
  selected('selected'),

  /// 仅连接不自动扫描，用户在远端文件浏览器里按需点播或手动导入。
  manual('manual');

  const SourceScanMode(this.optionValue);

  final String optionValue;

  static SourceScanMode parse(String? raw) => switch (raw?.trim()) {
    'selected' => SourceScanMode.selected,
    'manual' => SourceScanMode.manual,
    _ => SourceScanMode.all,
  };
}

/// `SourceConfig.options` 里与扫描范围相关的键名（与核心 `source_browse.rs` 一致）。
abstract final class SourceScanOptionKeys {
  static const scanMode = 'scan_mode';
  static const includeFolders = 'include_folders';
  static const includeFiles = 'include_files';
  static const fastScan = 'fast_scan';
}

/// 读取已保存音源的扫描模式。
SourceScanMode sourceScanModeOf(SourceConfigDto config) =>
    SourceScanMode.parse(config.options[SourceScanOptionKeys.scanMode]);

/// 读取已保存音源勾选的子文件夹路径列表。
List<String> sourceIncludeFoldersOf(SourceConfigDto config) =>
    _parsePathListOption(config.options[SourceScanOptionKeys.includeFolders]);

/// 读取已保存音源勾选的单个音频文件路径列表。
List<String> sourceIncludeFilesOf(SourceConfigDto config) =>
    _parsePathListOption(config.options[SourceScanOptionKeys.includeFiles]);

/// 读取已保存音源是否开启了快速入库模式。
bool sourceFastScanOf(SourceConfigDto config) {
  final raw = config.options[SourceScanOptionKeys.fastScan]?.trim();
  return raw == 'true' || raw == '1';
}

List<String> _parsePathListOption(String? raw) {
  if (raw == null || raw.trim().isEmpty) return const [];
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! List) return const [];
    return [
      for (final item in decoded)
        if (item is String && item.trim().isNotEmpty) item.trim(),
    ];
  } catch (_) {
    return const [];
  }
}

/// 表单里能填的全部字段。不同类型只用其中一部分。
class SourceDraft {
  SourceDraft({
    required this.kind,
    this.name = '',
    this.host = '',
    this.share = '',
    this.path = '',
    this.url = '',
    this.username = '',
    this.secret = '',
    this.guest = false,
    this.port = '',
    this.useKey = false,
    this.keyPassphrase = '',
    this.usePasswordAuth = false,
    this.userId = '',
    this.alternateAddresses = const [],
    this.scanMode = SourceScanMode.all,
    this.includeFolders = const [],
    this.includeFiles = const [],
    this.fastScan = false,
  });

  /// 从一条局域网发现结果建一个预填草稿。
  ///
  /// SMB → `smb://host`，WebDAV → `http(s)://host:port/path`。
  /// DLNA 不直接是 Lekis 音源，按「可能有 SMB 共享」预填 SMB 表单。
  factory SourceDraft.fromDiscovered(DiscoveredServiceDto service) {
    switch (service.kind) {
      case DiscoveredKindDto.webDav || DiscoveredKindDto.webDavs:
        return SourceDraft(
          kind: SourceKindDto.webDav,
          name: service.name,
          url: _webDavUrl(service),
        );
      case DiscoveredKindDto.mediaServer:
        final loc = (service.path ?? '').trim();
        if (loc.startsWith('http://') || loc.startsWith('https://')) {
          return SourceDraft(
            kind: SourceKindDto.dlna,
            name: service.name,
            url: loc,
          );
        }
        return SourceDraft(
          kind: SourceKindDto.smb,
          name: service.name,
          host: _bracketHost(service.host),
        );
      case DiscoveredKindDto.smb:
        return SourceDraft(
          kind: SourceKindDto.smb,
          name: service.name,
          host: _discoveredHost(service, defaultPort: 445),
        );
    }
  }

  /// 从已保存的音源还原表单。**不会**读取凭据明文：密码留在核心的凭据库里，
  /// 界面只用 `credential_ref` 判断“已保存”。
  factory SourceDraft.fromConfig(SourceConfigDto config) {
    final address = config.addresses.isEmpty ? '' : config.addresses.first;
    final optionUser = (config.options['username'] ?? '').trim();
    final scanMode = sourceScanModeOf(config);
    final includeFolders = sourceIncludeFoldersOf(config);
    final includeFiles = sourceIncludeFilesOf(config);
    final fastScan = sourceFastScanOf(config);
    switch (config.kind) {
      case SourceKindDto.local:
        final effectivePath = address.trim().isNotEmpty
            ? address.trim()
            : config.rootPath.trim();
        return SourceDraft(
          kind: config.kind,
          name: config.name,
          path: effectivePath,
          scanMode: scanMode,
          includeFolders: includeFolders,
          includeFiles: includeFiles,
          fastScan: fastScan,
        );
      case SourceKindDto.smb:
        final uri = Uri.tryParse(address);
        final user = optionUser.isNotEmpty ? optionUser : _userFromUri(uri);
        final segments = uri?.pathSegments ?? const <String>[];
        return SourceDraft(
          kind: config.kind,
          name: config.name,
          host: _uriHost(uri),
          share: segments.isEmpty ? '' : segments.first,
          path: segments.skip(1).join('/'),
          username: user,
          guest: user.isEmpty,
          alternateAddresses: config.addresses.skip(1).toList(growable: false),
          scanMode: scanMode,
          includeFolders: includeFolders,
          includeFiles: includeFiles,
          fastScan: fastScan,
        );
      case SourceKindDto.webDav ||
          SourceKindDto.openSubsonic ||
          SourceKindDto.jellyfin ||
          SourceKindDto.emby ||
          SourceKindDto.plex ||
          SourceKindDto.dlna:
        final uri = Uri.tryParse(address);
        final user = optionUser.isNotEmpty ? optionUser : _userFromUri(uri);
        final userId = (config.options['user_id'] ?? '').trim();
        final usePasswordAuth =
            (config.kind == SourceKindDto.emby ||
                config.kind == SourceKindDto.jellyfin) &&
            user.isNotEmpty;
        return SourceDraft(
          kind: config.kind,
          name: config.name,
          url: displayAddress(address),
          username: user,
          usePasswordAuth: usePasswordAuth,
          userId: userId,
          alternateAddresses: config.addresses.skip(1).toList(growable: false),
          scanMode: scanMode,
          includeFolders: includeFolders,
          includeFiles: includeFiles,
          fastScan: fastScan,
        );
      case SourceKindDto.nfs:
        final uri = Uri.tryParse(address);
        final subdir = uri?.queryParameters['subdir'] ?? '';
        return SourceDraft(
          kind: config.kind,
          name: config.name,
          host: _uriHost(uri),
          share: uri == null ? '' : Uri.decodeComponent(uri.path),
          path: subdir,
          alternateAddresses: config.addresses.skip(1).toList(growable: false),
          scanMode: scanMode,
          includeFolders: includeFolders,
          includeFiles: includeFiles,
          fastScan: fastScan,
        );
      case SourceKindDto.sftp:
        final uri = Uri.tryParse(address);
        final user = optionUser.isNotEmpty ? optionUser : _userFromUri(uri);
        return SourceDraft(
          kind: config.kind,
          name: config.name,
          host: uri == null || uri.host.isEmpty ? '' : _bracketHost(uri.host),
          port: uri != null && uri.hasPort && uri.port != _sftpDefaultPort
              ? '${uri.port}'
              : '',
          path: (uri?.pathSegments ?? const <String>[])
              .where((s) => s.isNotEmpty)
              .join('/'),
          username: user,
          useKey: (config.options[sftpAuthOption] ?? '') == sftpAuthKey,
          alternateAddresses: config.addresses.skip(1).toList(growable: false),
          scanMode: scanMode,
          includeFolders: includeFolders,
          includeFiles: includeFiles,
          fastScan: fastScan,
        );
      default:
        return SourceDraft(
          kind: config.kind,
          name: config.name,
          url: address,
          alternateAddresses: config.addresses.skip(1).toList(growable: false),
        );
    }
  }

  /// SFTP 默认端口。
  static const _sftpDefaultPort = 22;

  /// 源配置 `options` 里 SFTP 认证方式的键 / 私钥登录的取值（和核心 `lekis-vfs` 一致）。
  static const sftpAuthOption = 'auth';
  static const sftpAuthKey = 'key';

  final SourceKindDto kind;
  String name;

  /// SMB / NFS / SFTP：主机名或 IP（SMB、NFS 可带端口）。
  String host;

  /// SMB：共享名；NFS：导出路径（如 `/volume1/music`）。
  String share;

  /// 本地：文件夹绝对路径；SMB / NFS：共享里的子目录；SFTP：服务器上的目录。
  String path;

  /// WebDAV / 媒体服务器：根地址。
  String url;

  String username;

  /// 密码 / API 密钥 / Token。只在内存里停留到交给核心的凭据库为止。
  String secret;

  /// SMB 访客模式（不需要账号）。
  bool guest;

  /// SFTP：SSH 端口，留空用 22。
  String port;

  /// SFTP：用私钥登录（[secret] 是私钥文本）而不是密码。
  bool useKey;

  /// SFTP 私钥的 passphrase（可选）。和私钥一起存进凭据库，同样不进配置。
  String keyPassphrase;

  /// Jellyfin / Emby: sign in once with username + password to obtain an
  /// access token stored in Rust `CredentialStore` (password is never saved).
  bool usePasswordAuth;

  /// Jellyfin / Emby: resolved server user ID persisted in `options["user_id"]`.
  String userId;

  /// Whether this draft uses Jellyfin/Emby username+password sign-in flow.
  bool get usesMediaServerPasswordAuth =>
      (kind == SourceKindDto.emby || kind == SourceKindDto.jellyfin) &&
      usePasswordAuth;

  /// 备用地址（家里 NAS / Tailscale / 外网）。按顺序尝试，失败自动切下一个。
  final List<String> alternateAddresses;

  /// 文件系统音源的扫描模式（全部 / 自选文件夹与单曲 / 仅连接不扫描）。
  SourceScanMode scanMode;

  /// 自选模式下勾选的相对文件夹路径列表。
  List<String> includeFolders;

  /// 自选模式下勾选的相对音频文件路径列表。
  List<String> includeFiles;

  /// 快速入库模式（跳过扫描阶段音频头尾读取，按文件名秒速索引，播放时补读标签）。
  bool fastScan;

  /// 是否是网络文件系统音源（WebDAV / SMB / NFS / SFTP）。
  bool get isRemoteFilesystem => switch (kind) {
    SourceKindDto.webDav ||
    SourceKindDto.smb ||
    SourceKindDto.nfs ||
    SourceKindDto.sftp => true,
    _ => false,
  };

  /// 本地文件夹只有一个路径，其他音源可以配置备用地址。
  bool get supportsAlternateAddresses => kind != SourceKindDto.local;

  /// 这个源需不需要凭据。WebDAV 允许匿名，所以用户名是开关。
  bool get usesCredential => switch (kind) {
    SourceKindDto.local || SourceKindDto.nfs || SourceKindDto.dlna => false,
    SourceKindDto.smb => !guest && username.trim().isNotEmpty,
    SourceKindDto.webDav => username.trim().isNotEmpty,
    _ => true,
  };

  /// 真正写进凭据库的内容。SFTP 私钥登录时是
  /// `{"private_key": ..., "passphrase": ...}`，核心按 `options["auth"]` 解析；
  /// 其他情况就是密码 / 密钥本身。没有输入时返回空串。
  String get credentialSecret {
    if (kind == SourceKindDto.sftp && useKey) {
      final key = secret.trim();
      if (key.isEmpty) return '';
      return jsonEncode({
        'private_key': key,
        if (keyPassphrase.isNotEmpty) 'passphrase': keyPassphrase,
      });
    }
    return secret;
  }

  /// 清掉内存里的密码。保存成功或页面关闭时调用。
  void forgetSecret() {
    secret = '';
    keyPassphrase = '';
  }

  /// 转成核心要的配置。密码永远不会出现在 `addresses` 或 `options` 里：
  /// 由调用方先 `setCredential(ref, secret)`，这里只带 `credentialRef`。
  /// 调用前先用 [SourceValidators] 校验过。
  SourceConfigDto toConfig({String? credentialRef, PlatformInt64? id}) {
    final options = <String, String>{};
    final String address;
    switch (kind) {
      case SourceKindDto.local:
        address = path.trim();
      case SourceKindDto.smb:
        address = _smbUrl();
        if (!guest && username.trim().isNotEmpty) {
          options['username'] = username.trim();
        }
      case SourceKindDto.webDav:
        address = normalizeHttpUrl(url);
        if (username.trim().isNotEmpty) {
          options['username'] = username.trim();
        }
      case SourceKindDto.openSubsonic:
        address = normalizeHttpUrl(url);
        if (username.trim().isNotEmpty) {
          options['username'] = username.trim();
        }
      case SourceKindDto.jellyfin || SourceKindDto.emby:
        address = normalizeHttpUrl(url);
        if (usePasswordAuth) {
          if (username.trim().isNotEmpty) {
            options['username'] = username.trim();
          }
          if (userId.trim().isNotEmpty) {
            options['user_id'] = userId.trim();
          }
        }
      case SourceKindDto.plex || SourceKindDto.dlna:
        address = normalizeHttpUrl(url);
      case SourceKindDto.nfs:
        address = _nfsUrl();
      case SourceKindDto.sftp:
        address = _sftpUrl();
        if (username.trim().isNotEmpty) {
          options['username'] = username.trim();
        }
        if (useKey) options[sftpAuthOption] = sftpAuthKey;
      default:
        address = url.trim();
    }
    final ref = (credentialRef ?? '').trim();
    final isFs =
        kind == SourceKindDto.local ||
        kind == SourceKindDto.smb ||
        kind == SourceKindDto.webDav ||
        kind == SourceKindDto.nfs ||
        kind == SourceKindDto.sftp;
    if (isFs) {
      if (scanMode != SourceScanMode.all) {
        options[SourceScanOptionKeys.scanMode] = scanMode.optionValue;
        final folders = _uniqueNonEmpty(includeFolders);
        final files = _uniqueNonEmpty(includeFiles);
        if (folders.isNotEmpty) {
          options[SourceScanOptionKeys.includeFolders] = jsonEncode(folders);
        }
        if (files.isNotEmpty) {
          options[SourceScanOptionKeys.includeFiles] = jsonEncode(files);
        }
      }
      if (fastScan) {
        options[SourceScanOptionKeys.fastScan] = 'true';
      }
    }
    final addresses = <String>[address];
    for (final raw in alternateAddresses) {
      final extra = _normalizeAlternate(raw);
      if (extra.isNotEmpty && extra != address && !addresses.contains(extra)) {
        addresses.add(extra);
      }
    }
    return SourceConfigDto(
      id: id,
      kind: kind,
      name: name.trim().isEmpty ? defaultName() : name.trim(),
      addresses: addresses,
      rootPath: kind == SourceKindDto.local ? address : '',
      credentialRef: ref.isEmpty ? null : ref,
      options: options,
      enabled: true,
    );
  }

  String _normalizeAlternate(String raw) {
    final value = raw.trim();
    if (value.isEmpty) return value;
    return switch (kind) {
      SourceKindDto.webDav ||
      SourceKindDto.openSubsonic ||
      SourceKindDto.jellyfin ||
      SourceKindDto.emby ||
      SourceKindDto.plex ||
      SourceKindDto.dlna => normalizeHttpUrl(value),
      SourceKindDto.smb => value.contains('://') ? value : 'smb://$value',
      SourceKindDto.nfs => value.contains('://') ? value : 'nfs://$value',
      SourceKindDto.sftp => value.contains('://') ? value : 'sftp://$value',
      _ => value,
    };
  }

  /// 用户没填名称时的默认名：文件夹名 / 共享名 / 主机名。
  String defaultName() {
    switch (kind) {
      case SourceKindDto.local:
        final segments = path
            .split(RegExp(r'[\\/]'))
            .where((s) => s.isNotEmpty)
            .toList();
        return segments.isEmpty ? SourcesStrings.kindLocal : segments.last;
      case SourceKindDto.smb:
        final h = host.trim();
        final s = share.trim();
        return s.isEmpty ? h : '$s @ $h';
      case SourceKindDto.nfs || SourceKindDto.sftp:
        final h = host.trim();
        final last = _segments(
          kind == SourceKindDto.nfs && path.trim().isEmpty ? share : path,
        );
        return last.isEmpty ? h : '${last.last} @ $h';
      default:
        final parsed = Uri.tryParse(normalizeHttpUrl(url));
        final h = parsed?.host ?? '';
        return h.isEmpty ? kind.name : h;
    }
  }

  static String _webDavUrl(DiscoveredServiceDto service) {
    final scheme = service.kind == DiscoveredKindDto.webDavs ? 'https' : 'http';
    final rawPath = (service.path ?? '').trim();
    final path = rawPath.isEmpty
        ? null
        : (rawPath.startsWith('/') ? rawPath : '/$rawPath');
    return Uri(
      scheme: scheme,
      host: service.host,
      port: service.port > 0 ? service.port : null,
      path: path,
    ).toString();
  }

  static String _discoveredHost(
    DiscoveredServiceDto service, {
    required int defaultPort,
  }) {
    final host = _bracketHost(service.host);
    if (service.port == 0 || service.port == defaultPort) return host;
    return '$host:${service.port}';
  }

  /// IPv6 地址直接拼进 URL 时要加方括号。
  static String _bracketHost(String raw) {
    final host = raw.trim();
    if (host.isEmpty || host.startsWith('[')) return host;
    return host.contains(':') ? '[$host]' : host;
  }

  static String _uriHost(Uri? uri) {
    if (uri == null || uri.host.isEmpty) return '';
    final host = _bracketHost(uri.host);
    return uri.port == 0 ? host : '$host:${uri.port}';
  }

  /// 只取 userinfo 里的用户名；冒号后面的密码一律丢弃。
  static String _userFromUri(Uri? uri) {
    final info = uri?.userInfo ?? '';
    if (info.isEmpty) return '';
    return Uri.decodeComponent(info.split(':').first);
  }

  static List<String> _segments(String raw) =>
      raw.trim().split(RegExp(r'[\\/]')).where((p) => p.isNotEmpty).toList();

  static List<String> _uniqueNonEmpty(List<String> raw) {
    final out = <String>[];
    for (final item in raw) {
      final normalized = _segments(item).join('/');
      if (normalized.isNotEmpty && !out.contains(normalized)) {
        out.add(normalized);
      }
    }
    return out;
  }

  static String _encodedPath(String raw) =>
      _segments(raw).map(Uri.encodeComponent).join('/');

  /// `nfs://host[:portmapper]/export[?subdir=a/b]`。子目录不是独立的导出，
  /// 核心先挂导出根再逐级查找。
  String _nfsUrl() {
    final h = host.trim();
    final export = _encodedPath(share);
    final sub = _segments(path).join('/');
    final query = sub.isEmpty ? '' : '?subdir=${Uri.encodeQueryComponent(sub)}';
    return 'nfs://$h/$export$query';
  }

  /// `sftp://host[:port]/path`。用户名放 options，密码 / 私钥按引用存。
  String _sftpUrl() {
    final h = host.trim();
    final p = port.trim();
    final sub = _encodedPath(path);
    return 'sftp://$h${p.isEmpty ? '' : ':$p'}/$sub';
  }

  /// 地址里只有用户名、没有密码。核心会从 `options["username"]` 或这里的
  /// userinfo 取用户名，密码单独按 `credential_ref` 读。
  String _smbUrl() {
    final h = host.trim();
    final s = Uri.encodeComponent(share.trim());
    final sub = path
        .trim()
        .split(RegExp(r'[\\/]'))
        .where((p) => p.isNotEmpty)
        .map(Uri.encodeComponent)
        .join('/');
    return 'smb://$h/$s${sub.isEmpty ? '' : '/$sub'}';
  }
}

/// 补全协议、去掉结尾斜杠。用户只填 `nas.local:4533` 也能用。
String normalizeHttpUrl(String raw) {
  var value = raw.trim();
  if (value.isEmpty) return value;
  if (!value.contains('://')) value = 'http://$value';
  while (value.endsWith('/')) {
    value = value.substring(0, value.length - 1);
  }
  return value;
}

/// 给界面显示用的地址：去掉 userinfo，绝不把密码显示出来。
String displayAddress(String address) {
  final uri = Uri.tryParse(address);
  if (uri == null || uri.userInfo.isEmpty) return address;
  return uri.replace(userInfo: '').toString().replaceFirst('//@', '//');
}

/// 表单校验。返回 `null` 表示通过，否则是给用户看的提示。
abstract final class SourceValidators {
  static String? host(String? v) {
    final value = v?.trim() ?? '';
    if (value.isEmpty) return SourcesStrings.errHostRequired;
    if (value.contains(RegExp(r'[\s/\\]'))) {
      return SourcesStrings.errHostInvalid;
    }
    return null;
  }

  static String? share(String? v) =>
      (v?.trim() ?? '').isEmpty ? SourcesStrings.errShareRequired : null;

  static String? nfsExport(String? v) {
    final value = v?.trim() ?? '';
    if (value.isEmpty || value == '/') return SourcesStrings.errExportRequired;
    return subPath(value);
  }

  /// 可选端口：留空通过，否则必须是 1~65535。
  static String? port(String? v) {
    final value = v?.trim() ?? '';
    if (value.isEmpty) return null;
    final n = int.tryParse(value);
    return n == null || n < 1 || n > 65535
        ? SourcesStrings.errPortInvalid
        : null;
  }

  static String? privateKey(String? v) {
    final value = v?.trim() ?? '';
    if (value.isEmpty) return SourcesStrings.errPrivateKeyRequired;
    return value.contains('PRIVATE KEY')
        ? null
        : SourcesStrings.errPrivateKeyInvalid;
  }

  static String? subPath(String? v) {
    final segments = (v ?? '').split(RegExp(r'[\\/]'));
    return segments.contains('..') ? SourcesStrings.errPathInvalid : null;
  }

  static String? httpUrl(String? v) {
    final value = v?.trim() ?? '';
    if (value.isEmpty) return SourcesStrings.errUrlRequired;
    if (value.contains(RegExp(r'\s'))) return SourcesStrings.errUrlInvalid;
    final normalized = normalizeHttpUrl(value);
    final uri = Uri.tryParse(normalized);
    if (uri == null ||
        !(uri.scheme == 'http' || uri.scheme == 'https') ||
        uri.host.isEmpty) {
      return SourcesStrings.errUrlInvalid;
    }
    if (uri.hasPort && (uri.port < 1 || uri.port > 65535)) {
      return SourcesStrings.errPortInvalid;
    }
    return null;
  }

  /// Validates a multi-line alternate/fallback addresses field for [kind].
  /// Blank lines are ignored; returns the first invalid line's error or `null`.
  static String? alternateAddresses(SourceKindDto kind, String? v) {
    final raw = v ?? '';
    if (raw.trim().isEmpty) return null;
    for (final line in raw.split('\n')) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      final error = alternateAddress(kind, trimmed);
      if (error != null) return error;
    }
    return null;
  }

  /// Validates a single non-empty alternate/fallback address line for [kind].
  static String? alternateAddress(SourceKindDto kind, String raw) {
    final value = raw.trim();
    if (value.isEmpty) return null;
    return switch (kind) {
      SourceKindDto.webDav ||
      SourceKindDto.openSubsonic ||
      SourceKindDto.jellyfin ||
      SourceKindDto.emby ||
      SourceKindDto.plex ||
      SourceKindDto.dlna => httpUrl(value),
      SourceKindDto.smb => _hostUriAlternate(
        value,
        scheme: 'smb',
        requirePath: true,
        missingPathError: SourcesStrings.errShareRequired,
      ),
      SourceKindDto.nfs => _hostUriAlternate(
        value,
        scheme: 'nfs',
        requirePath: true,
        missingPathError: SourcesStrings.errExportRequired,
      ),
      SourceKindDto.sftp => _hostUriAlternate(
        value,
        scheme: 'sftp',
        requirePath: false,
      ),
      _ => null,
    };
  }

  static String? _hostUriAlternate(
    String value, {
    required String scheme,
    required bool requirePath,
    String? missingPathError,
  }) {
    if (value.contains(RegExp(r'[\r\n]'))) return SourcesStrings.errHostInvalid;
    final candidate = value.contains('://') ? value : '$scheme://$value';
    final afterScheme = candidate.substring(candidate.indexOf('://') + 3);
    final withoutQuery = afterScheme.split(RegExp(r'[?#]')).first;
    final slashIdx = withoutQuery.indexOf('/');
    final rawAuthority = slashIdx == -1
        ? withoutQuery
        : withoutQuery.substring(0, slashIdx);
    if (rawAuthority.isEmpty || rawAuthority.contains(RegExp(r'\s'))) {
      return SourcesStrings.errHostInvalid;
    }
    final uri = Uri.tryParse(candidate);
    if (uri == null || uri.scheme != scheme || uri.host.isEmpty) {
      return SourcesStrings.errHostInvalid;
    }
    if (uri.hasPort && (uri.port < 1 || uri.port > 65535)) {
      return SourcesStrings.errPortInvalid;
    }
    final rawPort = _extractRawAuthorityPort(rawAuthority);
    if (rawPort != null && rawPort.isNotEmpty) {
      final parsedPort = int.tryParse(rawPort);
      if (parsedPort == null || parsedPort < 1 || parsedPort > 65535) {
        return SourcesStrings.errPortInvalid;
      }
    }
    if (slashIdx != -1) {
      final rawPath = withoutQuery.substring(slashIdx + 1);
      final rawPathErr = subPath(rawPath);
      if (rawPathErr != null) return rawPathErr;
      try {
        final decodedErr = subPath(Uri.decodeFull(rawPath));
        if (decodedErr != null) return decodedErr;
      } on ArgumentError {
        return SourcesStrings.errPathInvalid;
      }
    }
    final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (requirePath && segments.isEmpty) {
      return missingPathError ?? SourcesStrings.errHostInvalid;
    }
    final pathErr = subPath(uri.path);
    if (pathErr != null) return pathErr;
    final subdir = uri.queryParameters['subdir'];
    if (subdir != null) {
      final subdirErr = subPath(subdir);
      if (subdirErr != null) return subdirErr;
    }
    return null;
  }

  static String? _extractRawAuthorityPort(String rawAuthority) {
    final atIdx = rawAuthority.lastIndexOf('@');
    final hostPort = atIdx == -1
        ? rawAuthority
        : rawAuthority.substring(atIdx + 1);
    if (hostPort.startsWith('[')) {
      final closeBracket = hostPort.indexOf(']');
      if (closeBracket == -1) return null;
      final rest = hostPort.substring(closeBracket + 1);
      return rest.startsWith(':') ? rest.substring(1) : null;
    }
    final colonIdx = hostPort.lastIndexOf(':');
    return colonIdx == -1 ? null : hostPort.substring(colonIdx + 1);
  }

  static String? username(String? v) =>
      (v?.trim() ?? '').isEmpty ? SourcesStrings.errUsernameRequired : null;

  static String? password(String? v) =>
      (v ?? '').isEmpty ? SourcesStrings.errPasswordRequired : null;

  static String? apiKey(String? v) =>
      (v?.trim() ?? '').isEmpty ? SourcesStrings.errApiKeyRequired : null;

  static String? token(String? v) =>
      (v?.trim() ?? '').isEmpty ? SourcesStrings.errTokenRequired : null;
}
