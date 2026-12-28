// Desktop drag-and-drop host (`lekis/drop` MethodChannel on Windows / macOS / Linux).
//
// - Dropping audio files plays them immediately via `core.playLocalFiles`.
// - Dropping one or more folders prompts the user to either play the folder's
//   tracks immediately OR add the folder as a permanent local music source & scan.

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:lekis/src/bridge/core_api.dart' as core;
import 'package:lekis/src/bridge/dto.dart';
import 'package:lekis/src/features/sources/common.dart'
    show describeCoreError, showFeatureSnack;
import 'package:lekis/src/features/sources/sources_providers.dart';
import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/theme/theme.dart';
import 'package:lekis/src/widgets/adaptive_panel.dart';

const _dropChannel = MethodChannel('lekis/drop');

bool _isDesktopHost() =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.macOS ||
        defaultTargetPlatform == TargetPlatform.linux);

class FileDropHost extends ConsumerStatefulWidget {
  const FileDropHost({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<FileDropHost> createState() => _FileDropHostState();
}

class _FileDropHostState extends ConsumerState<FileDropHost> {
  bool _handling = false;

  @override
  void initState() {
    super.initState();
    if (_isDesktopHost()) {
      _dropChannel.setMethodCallHandler(_onCall);
    }
  }

  @override
  void dispose() {
    if (_isDesktopHost()) {
      _dropChannel.setMethodCallHandler(null);
    }
    super.dispose();
  }

  Future<dynamic> _onCall(MethodCall call) async {
    if (call.method != 'onFilesDropped') return null;
    final raw = call.arguments;
    if (raw is! List) return null;
    final paths = raw
        .whereType<String>()
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty)
        .toList(growable: false);
    if (paths.isEmpty || _handling || !mounted) return null;
    _handling = true;
    try {
      await _handleDroppedPaths(paths);
    } finally {
      _handling = false;
    }
    return null;
  }

  Future<void> _handleDroppedPaths(List<String> paths) async {
    final dirs = <String>[];
    final files = <String>[];
    for (final p in paths) {
      if (Directory(p).existsSync()) {
        dirs.add(p);
      } else if (File(p).existsSync()) {
        files.add(p);
      }
    }
    if (dirs.isEmpty && files.isEmpty) return;

    // 仅拖入音频文件 → 直接立即播放。
    if (dirs.isEmpty) {
      await _playNow(files);
      return;
    }

    if (!mounted) return;
    final l10n = context.l10n;
    final folderSummary = dirs.length == 1
        ? _basename(dirs.first)
        : l10n.pick(
            '${dirs.length} 个文件夹',
            '${dirs.length} folders',
            zhTw: '${dirs.length} 個資料夾',
            ja: '${dirs.length} 個のフォルダ',
          );
    final choice = await showLekisPanel<_DropFolderAction>(
      context,
      builder: (dialog) => LekisPanel(
        title: l10n.pick(
          '拖入文件夹：$folderSummary',
          'Dropped folder: $folderSummary',
          zhTw: '拖入資料夾：$folderSummary',
          ja: 'ドロップされたフォルダ：$folderSummary',
        ),
        body: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.pick(
                '选择如何打开拖入的音乐文件夹：',
                'Choose how to open the dropped music folder:',
                zhTw: '選擇如何開啟拖入的音樂資料夾：',
                ja: 'ドロップされた音楽フォルダの開き方を選択してください：',
              ),
            ),
            const SizedBox(height: LekisSpacing.md),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.play_circle_outline_rounded),
              title: Text(
                l10n.pick(
                  '立即播放文件夹内音乐',
                  'Play audio inside now',
                  zhTw: '立即播放資料夾內音樂',
                  ja: 'フォルダ内の音楽を今すぐ再生',
                ),
              ),
              subtitle: Text(
                l10n.pick(
                  '临时加载并立即开始播放，不改曲库目录设置',
                  'Play immediately without modifying library sources',
                  zhTw: '暫時載入並立即開始播放，不變更媒體庫資料夾設定',
                  ja: 'ライブラリソースを変更せずに一時的に読み込んで再生します',
                ),
              ),
              onTap: () => Navigator.of(dialog).pop(_DropFolderAction.playNow),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.create_new_folder_outlined),
              title: Text(
                l10n.pick(
                  '添加为本地音源目录并扫描',
                  'Add as local library source & scan',
                  zhTw: '新增為本機來源資料夾並掃描',
                  ja: 'ローカルソースとして追加してスキャン',
                ),
              ),
              subtitle: Text(
                l10n.pick(
                  '导入到月兔资料库并自动监听后续文件变化',
                  'Index into your library and watch for future changes',
                  zhTw: '匯入至月兔媒體庫並自動監聽後續檔案變更',
                  ja: 'ライブラリに取り込み、以降のファイル変更を自動で監視します',
                ),
              ),
              onTap: () =>
                  Navigator.of(dialog).pop(_DropFolderAction.addAsSource),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(),
            child: Text(l10n.pick('取消', 'Cancel', zhTw: '取消', ja: 'キャンセル')),
          ),
        ],
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == _DropFolderAction.playNow) {
      await _playNow(paths);
    } else {
      await _addFoldersAsSources(dirs);
    }
  }

  Future<void> _playNow(List<String> paths) async {
    try {
      final count = await core.playLocalFiles(paths: paths);
      if (!mounted) return;
      showFeatureSnack(
        context,
        context.l10n.pick(
          '已开始播放 $count 首本地音频',
          'Playing $count local track(s)',
          zhTw: '已開始播放 $count 首本機音訊',
          ja: '$count 曲のローカルオーディオを再生しています',
        ),
      );
    } catch (e) {
      if (mounted) showFeatureSnack(context, describeCoreError(e));
    }
  }

  Future<void> _addFoldersAsSources(List<String> dirs) async {
    var added = 0;
    try {
      for (final dir in dirs) {
        final name = _basename(dir);
        final id = await core.addSource(
          source: SourceConfigDto(
            kind: SourceKindDto.local,
            name: name.isEmpty ? dir : name,
            addresses: [dir],
            rootPath: dir,
            options: const {},
            enabled: true,
          ),
        );
        unawaited(core.startScan(sourceId: id));
        added++;
      }
      ref.invalidate(sourcesProvider);
      if (!mounted) return;
      showFeatureSnack(
        context,
        context.l10n.pick(
          '已添加 $added 个本地音源目录并开始扫描',
          'Added $added local source(s) and started scanning',
          zhTw: '已新增 $added 個本機來源資料夾並開始掃描',
          ja: '$added 件のローカルソースを追加し、スキャンを開始しました',
        ),
      );
    } catch (e) {
      if (mounted) showFeatureSnack(context, describeCoreError(e));
    }
  }

  static String _basename(String path) {
    final cleaned = path.replaceAll('\\', '/').replaceAll(RegExp(r'/+$'), '');
    final idx = cleaned.lastIndexOf('/');
    return idx >= 0 ? cleaned.substring(idx + 1) : cleaned;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

enum _DropFolderAction { playNow, addAsSource }
