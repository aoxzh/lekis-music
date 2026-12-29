import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/features/settings/app_updater.dart';
import 'package:lekis/src/features/settings/app_updater_provider.dart';
import 'package:lekis/src/features/settings/desktop_self_updater.dart';

void main() {
  group('compareSemVer', () {
    test('compares major, minor, patch', () {
      expect(compareSemVer('0.1.0', '0.2.0'), lessThan(0));
      expect(compareSemVer('1.0.0', '0.9.9'), greaterThan(0));
      expect(compareSemVer('v0.1.0', '0.1.0'), 0);
    });

    test('orders pre-releases before stable', () {
      expect(compareSemVer('0.1.0-alpha.1', '0.1.0-alpha.2'), lessThan(0));
      expect(compareSemVer('0.1.0-alpha.2', '0.1.0-beta.1'), lessThan(0));
      expect(compareSemVer('0.1.0-beta.1', '0.1.0'), lessThan(0));
      expect(compareSemVer('0.1.0-alpha.1', '0.1.0-alpha.10'), lessThan(0));
      expect(compareSemVer('v0.1.0-alpha.1+1', '0.1.0-alpha.1'), 0);
    });
  });

  group('includesPrereleases', () {
    test('only suffixed versions see pre-releases', () {
      expect(includesPrereleases('0.2.0'), isFalse);
      expect(includesPrereleases('0.1.0-alpha.2'), isTrue);
      expect(includesPrereleases('1.0.0-rc.1'), isTrue);
      expect(includesPrereleases('1.0.0'), isFalse);
    });
  });

  group('pickReleaseDownloadUrl', () {
    const assets = [
      {
        'name': 'lekis-0.2.0-android-arm64.apk',
        'browser_download_url': 'https://example.com/app.apk',
      },
      {
        'name': 'lekis-0.2.0-windows-x64.zip',
        'browser_download_url': 'https://example.com/win.zip',
      },
    ];

    test('selects APK on Android and ZIP on Windows', () {
      expect(
        pickReleaseDownloadUrl(
          assets,
          'https://example.com/release',
          platformOverride: 'android',
        ),
        'https://example.com/app.apk',
      );
      expect(
        pickReleaseDownloadUrl(
          assets,
          'https://example.com/release',
          platformOverride: 'windows',
        ),
        'https://example.com/win.zip',
      );
    });

    test('prefers archive assets that in-app updates can extract', () {
      const macAssets = [
        {
          'name': 'lekis-0.3.0-macos-arm64.dmg',
          'browser_download_url': 'https://example.com/mac.dmg',
        },
        {
          'name': 'lekis-0.3.0-macos-arm64.zip',
          'browser_download_url': 'https://example.com/mac.zip',
        },
      ];
      expect(
        pickReleaseDownloadUrl(
          macAssets,
          'https://example.com/release',
          platformOverride: 'macos',
        ),
        'https://example.com/mac.zip',
      );

      const linuxAssets = [
        {
          'name': 'lekis-0.8.1-x86_64.AppImage',
          'browser_download_url': 'https://example.com/lekis.AppImage',
        },
        {
          'name': 'lekis-0.8.1-linux-x64.tar.gz',
          'browser_download_url': 'https://example.com/lekis.tar.gz',
        },
      ];
      expect(
        pickReleaseDownloadUrl(
          linuxAssets,
          'https://example.com/release',
          platformOverride: 'linux',
        ),
        'https://example.com/lekis.tar.gz',
      );
      expect(
        pickReleaseDownloadUrl(
          [linuxAssets.first],
          'https://example.com/release',
          platformOverride: 'linux',
        ),
        'https://example.com/lekis.AppImage',
      );
    });

    test('pickReleaseAsset captures assetName, size and SHA256SUMS.txt', () {
      const assetsWithSums = [
        {
          'name': 'lekis-0.3.0-windows-x64.zip',
          'size': 31457280,
          'browser_download_url': 'https://example.com/win.zip',
        },
        {
          'name': 'SHA256SUMS.txt',
          'size': 380,
          'browser_download_url': 'https://example.com/SHA256SUMS.txt',
        },
      ];
      final match = pickReleaseAsset(
        assetsWithSums,
        'https://example.com/release',
        platformOverride: 'windows',
      );
      expect(match.downloadUrl, 'https://example.com/win.zip');
      expect(match.assetName, 'lekis-0.3.0-windows-x64.zip');
      expect(match.assetSize, 31457280);
      expect(match.checksumsUrl, 'https://example.com/SHA256SUMS.txt');
    });

    test('excludes lekis-node headless archives on every platform', () {
      const mixedAssets = [
        {
          'name': 'lekis-node-2.0.0-windows-x64.zip',
          'browser_download_url': 'https://example.com/node-win.zip',
        },
        {
          'name': 'lekis-2.0.0-windows-x64.zip',
          'browser_download_url': 'https://example.com/app-win.zip',
        },
        {
          'name': 'lekis-node-2.0.0-linux-x64.tar.gz',
          'browser_download_url': 'https://example.com/node-linux-x64.tar.gz',
        },
        {
          'name': 'lekis-node-2.0.0-linux-arm64.tar.gz',
          'browser_download_url': 'https://example.com/node-linux-arm64.tar.gz',
        },
        {
          'name': 'lekis-2.0.0-linux-x64.tar.gz',
          'browser_download_url': 'https://example.com/app-linux-x64.tar.gz',
        },
        {
          'name': 'lekis-2.0.0-linux-arm64.tar.gz',
          'browser_download_url': 'https://example.com/app-linux-arm64.tar.gz',
        },
        {
          'name': 'lekis-node-2.0.0-macos-arm64.tar.gz',
          'browser_download_url': 'https://example.com/node-mac.tar.gz',
        },
        {
          'name': 'lekis-node-2.0.0-macos-arm64.zip',
          'browser_download_url': 'https://example.com/node-mac.zip',
        },
        {
          'name': 'lekis-2.0.0-macos-arm64.zip',
          'browser_download_url': 'https://example.com/app-mac-arm64.zip',
        },
      ];

      expect(
        pickReleaseAsset(
          mixedAssets,
          'https://example.com/release',
          platformOverride: 'windows',
        ).assetName,
        'lekis-2.0.0-windows-x64.zip',
      );
      expect(
        pickReleaseAsset(
          mixedAssets,
          'https://example.com/release',
          platformOverride: 'linux',
          abiOverride: Abi.linuxX64,
        ).assetName,
        'lekis-2.0.0-linux-x64.tar.gz',
      );
      expect(
        pickReleaseAsset(
          mixedAssets,
          'https://example.com/release',
          platformOverride: 'linux',
          abiOverride: Abi.linuxArm64,
        ).assetName,
        'lekis-2.0.0-linux-arm64.tar.gz',
      );
      expect(
        pickReleaseAsset(
          mixedAssets,
          'https://example.com/release',
          platformOverride: 'macos',
          abiOverride: Abi.macosArm64,
        ).assetName,
        'lekis-2.0.0-macos-arm64.zip',
      );
    });

    test('guards macOS arm64 vs x64 assets by ABI', () {
      const armOnly = [
        {
          'name': 'lekis-2.0.0-macos-arm64.zip',
          'browser_download_url': 'https://example.com/mac-arm64.zip',
        },
        {
          'name': 'lekis-2.0.0-macos-arm64.dmg',
          'browser_download_url': 'https://example.com/mac-arm64.dmg',
        },
      ];
      final x64Match = pickReleaseAsset(
        armOnly,
        'https://example.com/release',
        platformOverride: 'macos',
        abiOverride: Abi.macosX64,
      );
      expect(x64Match.assetName, isNull);
      expect(x64Match.downloadUrl, 'https://example.com/release');

      const bothMac = [
        {
          'name': 'lekis-2.0.0-macos.zip',
          'browser_download_url': 'https://example.com/mac-universal.zip',
        },
        {
          'name': 'lekis-2.0.0-macos-arm64.zip',
          'browser_download_url': 'https://example.com/mac-arm64.zip',
        },
      ];
      expect(
        pickReleaseAsset(
          bothMac,
          'https://example.com/release',
          platformOverride: 'macos',
          abiOverride: Abi.macosArm64,
        ).assetName,
        'lekis-2.0.0-macos-arm64.zip',
      );
      expect(
        pickReleaseAsset(
          bothMac,
          'https://example.com/release',
          platformOverride: 'macos',
          abiOverride: Abi.macosX64,
        ).assetName,
        'lekis-2.0.0-macos.zip',
      );

      const x64Only = [
        {
          'name': 'lekis-2.0.0-macos-x64.zip',
          'browser_download_url': 'https://example.com/mac-x64.zip',
        },
        {
          'name': 'lekis-2.0.0-macos-x86_64.dmg',
          'browser_download_url': 'https://example.com/mac-x86_64.dmg',
        },
      ];
      expect(
        pickReleaseAsset(
          x64Only,
          'https://example.com/release',
          platformOverride: 'macos',
          abiOverride: Abi.macosArm64,
        ).assetName,
        isNull,
      );
    });

    test(
      'AppUpdaterNotifier waits for matching asset before burning daily check',
      () async {
        final settings = <String, String>{};
        AppUpdateCheckResult nextResult = const AppUpdateAvailable(
          AppUpdateInfo(
            version: '2.1.0',
            releaseUrl: 'https://example.com/releases/v2.1.0',
            downloadUrl: 'https://example.com/releases/v2.1.0',
            notes: 'Notes',
            isPrerelease: false,
            assetName: null,
          ),
        );

        final container = ProviderContainer(
          overrides: [
            appUpdaterGatewayProvider.overrideWithValue(
              AppUpdaterGateway(
                checkForUpdate: () async => nextResult,
                getSetting: (key) async => settings[key],
                setSetting: (key, value) async => settings[key] = value,
                checkCapability: () => const SelfUpdateCapability(
                  supported: true,
                  targetDir: '/Applications',
                  executablePath:
                      '/Applications/lekis.app/Contents/MacOS/lekis',
                ),
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        final notifier = container.read(appUpdaterProvider.notifier);
        final today = DateTime(2026, 12, 30);

        await notifier.checkOncePerDay(now: today, allowInTests: true);
        expect(settings.containsKey(kLastAutoUpdateCheckDayKey), isFalse);
        expect(container.read(appUpdaterProvider).promptPending, isFalse);

        // Once publish-macos attaches the matching asset, retry succeeds,
        // records today's check day, and surfaces the proactive prompt.
        nextResult = const AppUpdateAvailable(
          AppUpdateInfo(
            version: '2.1.0',
            releaseUrl: 'https://example.com/releases/v2.1.0',
            downloadUrl: 'https://example.com/lekis-2.1.0-macos-arm64.zip',
            notes: 'Notes',
            isPrerelease: false,
            assetName: 'lekis-2.1.0-macos-arm64.zip',
          ),
        );
        await notifier.checkOncePerDay(now: today, allowInTests: true);
        expect(
          settings[kLastAutoUpdateCheckDayKey],
          formatUpdateCheckDay(today),
        );
        expect(container.read(appUpdaterProvider).promptPending, isTrue);
      },
    );
  });

  group('parseSha256Sums', () {
    test('parses standard sha256sum output with spaces or binary star', () {
      const text = '''
1866a82e5f9ebef59165799f140d2e0f4158bca22fbdda4cd443c33f20a7f78f  lekis-0.2.0-android-arm64.apk
B062125CE0FA2C0A3EAE3F56098C378E00F6551AA1D4BA1765960931BFE13875 *lekis-0.2.0-windows-x64.zip
''';
      final sums = parseSha256Sums(text);
      expect(
        sums['lekis-0.2.0-android-arm64.apk'],
        '1866a82e5f9ebef59165799f140d2e0f4158bca22fbdda4cd443c33f20a7f78f',
      );
      expect(
        sums['lekis-0.2.0-windows-x64.zip'],
        'b062125ce0fa2c0a3eae3f56098c378e00f6551aa1d4ba1765960931bfe13875',
      );
    });
  });

  group('desktop_self_updater helpers', () {
    test('resolveMacOsAppBundle finds .app ancestor', () {
      expect(
        resolveMacOsAppBundle('/Applications/lekis.app/Contents/MacOS/lekis'),
        '/Applications/lekis.app',
      );
      expect(resolveMacOsAppBundle('/usr/local/bin/lekis'), isNull);
    });

    test('resolvePayloadRoot unwraps single top folder on Windows/Linux', () {
      final tmp = Directory.systemTemp.createTempSync('lekis-payload-test-');
      try {
        final nested = Directory(
          '${tmp.path}${Platform.pathSeparator}lekis-0.3.0-windows-x64',
        )..createSync();
        File('${nested.path}${Platform.pathSeparator}lekis.exe')
            .writeAsStringSync('stub');
        final root = resolvePayloadRoot(tmp, os: 'windows');
        expect(root.path, nested.path);
      } finally {
        tmp.deleteSync(recursive: true);
      }
    });

    test('resolvePayloadRoot locates .app bundle on macOS', () {
      final tmp = Directory.systemTemp.createTempSync('lekis-macos-test-');
      try {
        final app = Directory('${tmp.path}${Platform.pathSeparator}lekis.app')
          ..createSync();
        final root = resolvePayloadRoot(tmp, os: 'macos');
        expect(root.path, app.path);
      } finally {
        tmp.deleteSync(recursive: true);
      }
    });

    test('apply scripts escape single quotes and reference waitPid', () {
      final win = buildWindowsApplyScript(
        waitPid: 4242,
        payloadDir: r"D:\Apps\o'brien\stage\payload",
        targetDir: r"D:\Apps\o'brien\lekis",
        executablePath: r"D:\Apps\o'brien\lekis\lekis.exe",
        stagingDir: r"D:\Apps\o'brien\stage",
      );
      expect(win, contains(r'$waitPid = 4242'));
      expect(win, contains("o''brien"));
      expect(win, contains('files replaced'));
      expect(win, contains('copy attempt'));
      expect(win, contains('relaunch failed'));
      expect(win, contains('Remove-Item -LiteralPath'));

      final mac = buildMacOsApplyScript(
        waitPid: 4242,
        payloadApp: "/tmp/o'brien/lekis.app",
        targetApp: "/Applications/lekis.app",
        stagingDir: "/tmp/o'brien",
      );
      expect(mac, contains('PID=4242'));
      expect(mac, contains(r"o'\''brien"));
    });

    test('Windows apply helper starts through cmd start', () {
      final args = windowsApplyHelperCommand(r'C:\Temp\lekis update\apply.ps1');
      expect(args.first, '/c');
      expect(
        args,
        containsAllInOrder(['start', '', '/min', 'powershell', '-File']),
      );
      expect(args.last, r'C:\Temp\lekis update\apply.ps1');
    });

    test(
      'downloadAndStageDesktopUpdate verifies SHA-256 and extracts archive',
      () async {
        final tmp = Directory.systemTemp.createTempSync('lekis-e2e-update-');
        final srcDir = Directory('${tmp.path}${Platform.pathSeparator}src')
          ..createSync();
        final inner = Directory(
          '${srcDir.path}${Platform.pathSeparator}lekis-0.3.0-windows-x64',
        )..createSync();
        File('${inner.path}${Platform.pathSeparator}lekis.exe')
            .writeAsStringSync('new-binary');

        final archiveName = Platform.isWindows
            ? 'lekis-0.3.0-windows-x64.zip'
            : 'lekis-0.3.0-linux-x64.tar.gz';
        final archiveFile = File(
          '${tmp.path}${Platform.pathSeparator}$archiveName',
        );
        if (Platform.isWindows) {
          final res = await Process.run('tar', [
            '-a',
            '-cf',
            archiveFile.path,
            '-C',
            srcDir.path,
            'lekis-0.3.0-windows-x64',
          ]);
          expect(res.exitCode, 0, reason: res.stderr.toString());
        } else {
          final res = await Process.run('tar', [
            '-czf',
            archiveFile.path,
            '-C',
            srcDir.path,
            'lekis-0.3.0-windows-x64',
          ]);
          expect(res.exitCode, 0, reason: res.stderr.toString());
        }

        final realHash = await computeFileSha256(archiveFile);
        final archiveBytes = await archiveFile.readAsBytes();
        var serveTamperedHash = false;

        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        server.listen((req) async {
          if (req.uri.path == '/$archiveName') {
            req.response.headers.contentLength = archiveBytes.length;
            req.response.add(archiveBytes);
            await req.response.close();
          } else if (req.uri.path == '/SHA256SUMS.txt') {
            final hash = serveTamperedHash ? '0' * 64 : realHash;
            req.response.write('$hash  $archiveName\n');
            await req.response.close();
          } else {
            req.response.statusCode = 404;
            await req.response.close();
          }
        });

        try {
          final base = 'http://127.0.0.1:${server.port}';
          final installDir = Directory(
            '${tmp.path}${Platform.pathSeparator}install',
          )..createSync();
          final stageRoot = Directory(
            '${tmp.path}${Platform.pathSeparator}stage',
          )..createSync();
          final cap = SelfUpdateCapability(
            supported: true,
            targetDir: installDir.path,
            executablePath:
                '${installDir.path}${Platform.pathSeparator}lekis.exe',
          );
          final info = AppUpdateInfo(
            version: '0.3.0',
            releaseUrl: '$base/release',
            downloadUrl: '$base/$archiveName',
            notes: 'Test update',
            isPrerelease: true,
            assetName: archiveName,
            assetSize: archiveBytes.length,
            checksumsUrl: '$base/SHA256SUMS.txt',
          );

          final steps = <UpdateStep>{};
          final staged = await downloadAndStageDesktopUpdate(
            info,
            capability: cap,
            stagingRootOverride: stageRoot,
            operatingSystemOverride: Platform.isWindows ? 'windows' : 'linux',
            onProgress: (p) => steps.add(p.step),
          );
          expect(
            steps,
            containsAll([
              UpdateStep.downloading,
              UpdateStep.verifying,
              UpdateStep.extracting,
            ]),
          );
          expect(
            File('${staged.payloadDir}${Platform.pathSeparator}lekis.exe')
                .readAsStringSync(),
            'new-binary',
          );

          // Tampered hash must be rejected and cleaned up.
          serveTamperedHash = true;
          await expectLater(
            downloadAndStageDesktopUpdate(
              info,
              capability: cap,
              stagingRootOverride: stageRoot,
              operatingSystemOverride: Platform.isWindows ? 'windows' : 'linux',
            ),
            throwsStateError,
          );
        } finally {
          await server.close(force: true);
          tmp.deleteSync(recursive: true);
        }
      },
    );

    test('Windows apply script replaces files atomically and preserves installer files', () async {
      final tmp = Directory.systemTemp.createTempSync('lekis-win-apply-ok-');
      try {
        final target = Directory('${tmp.path}\\install')..createSync();
        final stage = Directory('${tmp.path}\\stage')..createSync();
        final payload = Directory('${stage.path}\\payload')..createSync();
        final logFile = File('${tmp.path}\\update.log');

        // Old installation + Inno Setup uninstaller.
        File('${target.path}\\data\\app.so')
          ..createSync(recursive: true)
          ..writeAsStringSync('old-app-so');
        File('${target.path}\\lekis_bridge.dll')
            .writeAsStringSync('old-bridge-dll');
        File('${target.path}\\lekis.exe').writeAsStringSync('old-exe');
        File('${target.path}\\unins000.exe').writeAsStringSync('uninstaller');

        // New staged payload including a brand-new nested asset.
        File('${payload.path}\\data\\app.so')
          ..createSync(recursive: true)
          ..writeAsStringSync('new-app-so');
        File('${payload.path}\\data\\flutter_assets\\new_plugin\\index.js')
          ..createSync(recursive: true)
          ..writeAsStringSync('plugin-v2');
        File('${payload.path}\\lekis_bridge.dll')
            .writeAsStringSync('new-bridge-dll');
        File('${payload.path}\\lekis.exe').writeAsStringSync('new-exe');

        final script = File('${stage.path}\\apply.ps1')
          ..writeAsStringSync(
            buildWindowsApplyScript(
              waitPid: 999999,
              payloadDir: payload.path,
              targetDir: target.path,
              executablePath: '${target.path}\\lekis.exe',
              stagingDir: stage.path,
              maxCopyAttempts: 3,
              retryDelayMs: 50,
              relaunch: false,
              logFilePathOverride: logFile.path,
            ),
          );

        final res = await Process.run('powershell', [
          '-NoProfile',
          '-ExecutionPolicy',
          'Bypass',
          '-File',
          script.path,
        ]);
        expect(res.exitCode, 0, reason: res.stderr.toString());
        expect(
          File('${target.path}\\data\\app.so').readAsStringSync(),
          'new-app-so',
        );
        expect(
          File('${target.path}\\lekis_bridge.dll').readAsStringSync(),
          'new-bridge-dll',
        );
        expect(File('${target.path}\\lekis.exe').readAsStringSync(), 'new-exe');
        expect(
          File('${target.path}\\data\\flutter_assets\\new_plugin\\index.js')
              .readAsStringSync(),
          'plugin-v2',
        );
        expect(
          File('${target.path}\\unins000.exe').readAsStringSync(),
          'uninstaller',
        );
        expect(
          Directory('${target.path}\\.lekis-update-backup').existsSync(),
          isFalse,
        );
        expect(stage.existsSync(), isFalse);
        expect(logFile.readAsStringSync(), contains('files replaced'));
      } finally {
        if (tmp.existsSync()) tmp.deleteSync(recursive: true);
      }
    }, skip: !Platform.isWindows);

    test(
      'Windows apply script rolls back cleanly when a target DLL is locked',
      () async {
        final tmp = Directory.systemTemp.createTempSync('lekis-win-apply-rb-');
        RandomAccessFile? lockedHandle;
        try {
          final target = Directory('${tmp.path}\\install')..createSync();
          final stage = Directory('${tmp.path}\\stage')..createSync();
          final payload = Directory('${stage.path}\\payload')..createSync();
          final logFile = File('${tmp.path}\\update.log');

          final oldAppSo = File('${target.path}\\data\\app.so')
            ..createSync(recursive: true)
            ..writeAsStringSync('old-app-so');
          final oldBridge = File('${target.path}\\lekis_bridge.dll')
            ..writeAsStringSync('old-bridge-dll');
          File('${target.path}\\lekis.exe').writeAsStringSync('old-exe');

          File('${payload.path}\\data\\app.so')
            ..createSync(recursive: true)
            ..writeAsStringSync('new-app-so');
          File('${payload.path}\\lekis_bridge.dll')
              .writeAsStringSync('new-bridge-dll');
          File('${payload.path}\\lekis.exe').writeAsStringSync('new-exe');

          // Hold lekis_bridge.dll open without FILE_SHARE_DELETE so Phase 1
          // fails after moving data\app.so, exercising rollback.
          lockedHandle = oldBridge.openSync(mode: FileMode.append);

          final script = File('${stage.path}\\apply.ps1')
            ..writeAsStringSync(
              buildWindowsApplyScript(
                waitPid: 999999,
                payloadDir: payload.path,
                targetDir: target.path,
                executablePath: '${target.path}\\lekis.exe',
                stagingDir: stage.path,
                maxCopyAttempts: 2,
                retryDelayMs: 50,
                relaunch: false,
                logFilePathOverride: logFile.path,
              ),
            );

          final res = await Process.run('powershell', [
            '-NoProfile',
            '-ExecutionPolicy',
            'Bypass',
            '-File',
            script.path,
          ]);
          expect(res.exitCode, 0, reason: res.stderr.toString());

          await lockedHandle.close();
          lockedHandle = null;

          // Neither app.so nor lekis_bridge.dll may end up half-updated.
          expect(oldAppSo.readAsStringSync(), 'old-app-so');
          expect(oldBridge.readAsStringSync(), 'old-bridge-dll');
          expect(
            File('${target.path}\\lekis.exe').readAsStringSync(),
            'old-exe',
          );
          expect(stage.existsSync(), isTrue);
          final log = logFile.readAsStringSync();
          expect(log, contains('lekis_bridge.dll'));
          expect(log, contains('copy failed after retries'));
        } finally {
          await lockedHandle?.close();
          if (tmp.existsSync()) tmp.deleteSync(recursive: true);
        }
      },
      skip: !Platform.isWindows,
    );
  });
}
