import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:lekis/src/features/sources/widgets/remote_folder_picker.dart';
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'back climbs one folder even during a load, then dismisses at root',
    (tester) async {
      final pending = Completer<SourceListingDto>();
      final visited = <String>[];
      final selected = <String?>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: lekisDarkTheme(),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                child: const Text('Browse'),
                onPressed: () async {
                  selected.add(
                    await showRemoteFolderPicker(
                      context,
                      load: (path) async {
                        visited.add(path);
                        if (path == 'A/B') return pending.future;
                        return SourceListingDto(
                          folders: [path.isEmpty ? 'A' : 'B'],
                          audioFiles: 0,
                          files: const [],
                          importedFolders: const [],
                        );
                      },
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Browse'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('A'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('B'));
      await tester.pump();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      pending.complete(
        const SourceListingDto(
          folders: ['stale'],
          audioFiles: 0,
          files: [],
          importedFolders: [],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('/A'), findsOneWidget);
      expect(find.text('stale'), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(visited, ['', 'A', 'A/B', 'A', '']);
      expect(selected, isEmpty);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(selected, [null]);
      await tester.tap(find.text('Browse'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('A'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('remote-folder-pick')));
      await tester.pumpAndSettle();
      expect(selected, [null, 'A']);
    },
  );

  testWidgets(
    'content picker supports multi-selecting folders and individual audio files',
    (tester) async {
      RemoteSelectionResult? picked;
      await tester.pumpWidget(
        MaterialApp(
          theme: lekisDarkTheme(),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                child: const Text('Pick Content'),
                onPressed: () async {
                  picked = await showRemoteContentPicker(
                    context,
                    load: (path) async {
                      if (path.isEmpty) {
                        return SourceListingDto(
                          folders: const ['Jazz', 'Pop'],
                          audioFiles: 1,
                          files: [
                            SourceFileEntryDto(
                              name: 'intro.flac',
                              path: 'intro.flac',
                              size: BigInt.from(10 * 1024 * 1024),
                              mtimeMs: 100,
                              imported: false,
                            ),
                          ],
                          importedFolders: const ['Jazz'],
                        );
                      }
                      return SourceListingDto(
                        folders: const [],
                        audioFiles: 2,
                        files: [
                          SourceFileEntryDto(
                            name: 'track1.mp3',
                            path: '$path/track1.mp3',
                            size: BigInt.from(5 * 1024 * 1024),
                            mtimeMs: 100,
                            imported: true,
                          ),
                          SourceFileEntryDto(
                            name: 'track2.flac',
                            path: '$path/track2.flac',
                            size: BigInt.from(25 * 1024 * 1024),
                            mtimeMs: 100,
                            imported: false,
                          ),
                        ],
                        importedFolders: const [],
                      );
                    },
                  );
                },
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Pick Content'));
      await tester.pumpAndSettle();

      // 勾选根目录下的 Jazz 文件夹和 intro.flac 单曲
      await tester.tap(find.byKey(const ValueKey('pick-folder-cb:Jazz')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('pick-file-cb:intro.flac')));
      await tester.pumpAndSettle();

      // 进入 Pop 文件夹，单独勾选 track2.flac
      await tester.tap(find.byKey(const ValueKey('pick-folder:Pop')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('pick-file-cb:Pop/track2.flac')),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('remote-content-confirm')));
      await tester.pumpAndSettle();

      expect(picked, isNotNull);
      expect(picked!.folders, ['Jazz']);
      expect(picked!.files, ['Pop/track2.flac', 'intro.flac']);
    },
  );
}
