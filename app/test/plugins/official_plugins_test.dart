import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/features/plugins/official_plugins.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/rust/frb_generated.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

class _Api implements RustLibApi {
  final Map<String, String> manifests = {};
  final Map<String, String> scripts = {};
  final Map<String, String> zhLocales = {};
  final List<String> installedPaths = [];
  final Map<String, bool> enabled = {};

  @override
  Future<List<PluginInfoDto>> crateApiCorePluginsPlugins() async => const [];

  @override
  Future<PluginInfoDto> crateApiCorePluginsInstallPluginFromPath({
    required String path,
  }) async {
    installedPaths.add(path);
    final manifestText = await File('$path${Platform.pathSeparator}plugin.json')
        .readAsString();
    final scriptText = await File('$path${Platform.pathSeparator}index.js')
        .readAsString();
    final isArchive = manifestText.contains(officialOpenArchivePluginId);
    final id = isArchive ? officialOpenArchivePluginId : officialVideoPluginId;
    manifests[id] = manifestText;
    scripts[id] = scriptText;
    final zhFile = File(
      '$path${Platform.pathSeparator}locales${Platform.pathSeparator}zh-CN.json',
    );
    if (await zhFile.exists()) {
      zhLocales[id] = await zhFile.readAsString();
    }
    return PluginInfoDto(
      id: id,
      name: isArchive ? 'Internet Archive 开放音频' : '视频播放',
      version: isArchive ? '1.0.0' : '0.1.0',
      apiVersion: '1.2',
      runtime: 'js',
      kinds: isArchive ? const ['source'] : const ['video'],
      entry: 'index.js',
      enabled: true,
      nativeAndroidGranted: false,
      directory: id,
      permissions: const PluginPermissionsDto(
        network: [],
        process: [],
        requestHeaderHosts: [],
        webSignIn: false,
        nativeAndroid: false,
        storageKb: 1024,
      ),
      settings: const [],
      signatureStatus: 'unsigned',
      hasPublicKey: false,
    );
  }

  @override
  Future<void> crateApiCorePluginsSetPluginEnabled({
    required String pluginId,
    required bool enabled,
  }) async {
    this.enabled[pluginId] = enabled;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _TemporaryPathProvider extends PathProviderPlatform {
  _TemporaryPathProvider(this.path);
  final String path;

  @override
  Future<String?> getTemporaryPath() async => path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('bundled official plugins assets are present', () async {
    final videoManifest = await rootBundle.loadString(
      'assets/plugins/video-playback/plugin.json',
    );
    expect(videoManifest, contains('"id": "dev.lekis.video-playback"'));
    expect(videoManifest, contains('"kinds": ["video"]'));

    final videoScript = await rootBundle.loadString(
      'assets/plugins/video-playback/index.js',
    );
    expect(videoScript, contains('export async function video'));

    final archiveManifest = await rootBundle.loadString(
      'assets/plugins/open-archive/plugin.json',
    );
    expect(archiveManifest, contains('"id": "dev.lekis.open-archive"'));
    expect(archiveManifest, contains('"kinds": ["source"]'));

    final archiveScript = await rootBundle.loadString(
      'assets/plugins/open-archive/index.js',
    );
    expect(archiveScript, contains('export async function search'));
    expect(archiveScript, contains('export async function browse'));
    expect(archiveScript, contains('export async function stream'));

    final zhLocale = await rootBundle.loadString(
      'assets/plugins/open-archive/locales/zh-CN.json',
    );
    expect(zhLocale, contains('开源与独立音乐'));
  });

  test('official plugins install once and enable themselves', () async {
    final previous = PathProviderPlatform.instance;
    final temp = await Directory.systemTemp.createTemp('lekis-official-test');
    PathProviderPlatform.instance = _TemporaryPathProvider(temp.path);
    addTearDown(() async {
      PathProviderPlatform.instance = previous;
      await temp.delete(recursive: true);
    });

    final api = _Api();
    RustLib.initMock(api: api);
    addTearDown(RustLib.dispose);

    await ensureOfficialPlugins();
    expect(api.installedPaths.length, 2);
    expect(
      api.manifests[officialVideoPluginId],
      contains('dev.lekis.video-playback'),
    );
    expect(
      api.scripts[officialVideoPluginId],
      contains('export async function video'),
    );
    expect(api.enabled[officialVideoPluginId], isTrue);

    expect(
      api.manifests[officialOpenArchivePluginId],
      contains('dev.lekis.open-archive'),
    );
    expect(
      api.scripts[officialOpenArchivePluginId],
      contains('export async function stream'),
    );
    expect(api.zhLocales[officialOpenArchivePluginId], contains('开源与独立音乐'));
    expect(api.enabled[officialOpenArchivePluginId], isTrue);
  });
}
