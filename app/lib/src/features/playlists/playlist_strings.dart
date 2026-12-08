// 歌单（普通 / 智能 / M3U 导入导出）页面的全部双语文案。

import 'package:lekis/src/l10n/app_l10n.dart';
import 'package:lekis/src/l10n/duration_text.dart';

String _songs(int n) => n == 1 ? '1 song' : '$n songs';
String _entries(int n) => n == 1 ? '1 entry' : '$n entries';
String _paths(int n) => n == 1 ? '1 path' : '$n paths';

abstract final class PlaylistStrings {
  // 通用按钮
  static String get ok => L10n.arb.playlistOk;
  static String get cancel => L10n.arb.playlistCancel;
  static String get save => L10n.arb.playlistSave;
  static String get delete => L10n.arb.playlistDelete;
  static String get create => L10n.arb.playlistCreate;
  static String get close => L10n.arb.playlistClose;
  static String get open => L10n.arb.playlistOpen;
  static String get rename => L10n.arb.playlistRename;
  static String get retry => L10n.arb.playlistRetry;
  static String get play => L10n.arb.playlistPlay;

  // 名称对话框 / 增删改
  static String get nameLabel => L10n.arb.playlistNameLabel;
  static String get nameEmpty => L10n.arb.playlistNameEmpty;
  static String get deleteTitle => L10n.arb.playlistDeleteTitle;
  static String deleteSmartBody(String name) => L10n.arb.playlistDeleteSmartBody(name);
  static String deleteBody(String name) => L10n.arb.playlistDeleteBody(name);
  static String actionFailed(String e) =>
      L10n.arb.playlistActionFailed(e);
  static String deleted(String name) =>
      L10n.arb.playlistDeleted(name);
  static String get renameTitle => L10n.arb.playlistRenameTitle;
  static String get duplicate => L10n.arb.playlistDuplicate;
  static String get duplicateTitle => L10n.arb.playlistDuplicateTitle;
  static String duplicateName(String name) => L10n.arb.playlistDuplicateName(name);
  static String get duplicating => L10n.arb.playlistDuplicating;
  static String duplicated(String name, int count) =>
      L10n.arb.playlistDuplicated(name, count);
  static String duplicatedSmart(String name) =>
      L10n.arb.playlistDuplicatedSmart(name);
  static String get duplicateSmartUnsupported => L10n.arb.playlistDuplicateSmartUnsupported;
  static String get mergePlaylist => L10n.arb.playlistMergePlaylist;
  static String get mergePickTitle =>
      L10n.arb.playlistMergePickTitle;
  static String mergeBody(String name, int count) => L10n.arb.playlistMergeBody(name, count);
  static String get mergeAction => L10n.arb.playlistMergeAction;
  static String get mergeNoOthers =>
      L10n.arb.playlistMergeNoOthers;
  static String get mergeSmartTarget =>
      L10n.arb.playlistMergeSmartTarget;
  static String get mergingPlaylist => L10n.arb.playlistMergingPlaylist;
  static String mergedPlaylist(int added, int failed) => failed == 0
      ? L10n.tr('已合并 $added 首曲目', 'Merged $added tracks')
      : L10n.tr('已合并 $added 首，$failed 首失败', 'Merged $added; $failed failed');
  static String get copyPlaylist => L10n.arb.playlistCopyPlaylist;
  static String copiedPlaylist(int n) =>
      L10n.arb.playlistCopiedPlaylist(n);
  static String get nothingToCopy =>
      L10n.arb.playlistNothingToCopy;
  static String copyPlaylistFailed(String e) =>
      L10n.arb.playlistCopyPlaylistFailed(e);
  static String get copyTrackList => L10n.arb.playlistCopyTrackList;
  static String copiedTrackList(int n) =>
      L10n.arb.playlistCopiedTrackList(n);
  static String get noTracksToCopy => L10n.arb.playlistNoTracksToCopy;
  static String copyTracksFailed(String e) =>
      L10n.arb.playlistCopyTracksFailed(e);
  static String get saveAsPlaylist => L10n.arb.playlistSaveAsPlaylist;
  static String get savingPlaylist => L10n.arb.playlistSavingPlaylist;
  static String get noTracksToSave => L10n.arb.playlistNoTracksToSave;
  static String get savePlaylistEmpty =>
      L10n.arb.playlistSavePlaylistEmpty;
  static String savedPlaylistTracks(int saved, int failed, String name) =>
      failed == 0
      ? L10n.tr('已保存 $saved 首到「$name」', 'Saved $saved tracks to "$name"')
      : L10n.tr(
          '已保存 $saved 首到「$name」，$failed 首失败',
          'Saved $saved tracks to "$name"; $failed failed',
        );
  static String get removeDuplicates => L10n.arb.playlistRemoveDuplicates;
  static String get removeDuplicatesTitle =>
      L10n.arb.playlistRemoveDuplicatesTitle;
  static String removeDuplicatesBody(int count) => L10n.arb.playlistRemoveDuplicatesBody(count);
  static String get removingDuplicates =>
      L10n.arb.playlistRemovingDuplicates;
  static String duplicatesRemoved(int removed, int failed) => failed == 0
      ? L10n.tr('已移除 $removed 个重复条目', 'Removed $removed duplicate entries')
      : L10n.tr(
          '已移除 $removed 个，$failed 个失败',
          'Removed $removed; $failed failed',
        );
  static String get noDuplicates => L10n.arb.playlistNoDuplicates;
  static String get removeMissing => L10n.arb.playlistRemoveMissing;
  static String get removeMissingTitle =>
      L10n.arb.playlistRemoveMissingTitle;
  static String removeMissingBody(int count) => L10n.arb.playlistRemoveMissingBody(count);
  static String get removingMissing =>
      L10n.arb.playlistRemovingMissing;
  static String missingRemoved(int removed, int failed) => failed == 0
      ? L10n.tr('已移除 $removed 个缺失条目', 'Removed $removed missing entries')
      : L10n.tr(
          '已移除 $removed 个，$failed 个失败',
          'Removed $removed; $failed failed',
        );
  static String get noMissing => L10n.arb.playlistNoMissing;
  static String get selectEntries => L10n.arb.playlistSelectEntries;
  static String get removeSelected => L10n.arb.playlistRemoveSelected;
  static String removeSelectedTitle(int count) =>
      L10n.arb.playlistRemoveSelectedTitle(count);
  static String removeSelectedBody(int count) => L10n.arb.playlistRemoveSelectedBody(count);
  static String get selectionExpired => L10n.arb.playlistSelectionExpired;
  static String get removingSelected =>
      L10n.arb.playlistRemovingSelected;
  static String removedSelected(int removed, int failed) => failed == 0
      ? L10n.tr('已移除 $removed 个条目', 'Removed $removed entries')
      : L10n.tr(
          '已移除 $removed 个，$failed 个失败',
          'Removed $removed; $failed failed',
        );
  static String get sortPlaylist => L10n.arb.playlistSortPlaylist;
  static String get sortByTitle => L10n.arb.playlistSortByTitle;
  static String get sortByArtist => L10n.arb.playlistSortByArtist;
  static String get sortByAlbum => L10n.arb.playlistSortByAlbum;
  static String get sortByAdded => L10n.arb.playlistSortByAdded;
  static String get sortByDuration => L10n.arb.playlistSortByDuration;
  static String get reverseOrder => L10n.arb.playlistReverseOrder;
  static String get shuffleOrder => L10n.arb.playlistShuffleOrder;
  static String get shufflePlay => L10n.arb.playlistShufflePlay;
  static String get searchPlaylist => L10n.arb.playlistSearchPlaylist;
  static String get clearSearch => L10n.arb.playlistClearSearch;
  static String get noMatchingTracks => L10n.arb.playlistNoMatchingTracks;
  static String get sortConfirmTitle => L10n.arb.playlistSortConfirmTitle;
  static String sortConfirmBody(String label) => L10n.arb.playlistSortConfirmBody(label);
  static String get sortingPlaylist => L10n.arb.playlistSortingPlaylist;
  static String get sortedPlaylist => L10n.arb.playlistSortedPlaylist;
  static String sortPartial(int failed) =>
      L10n.arb.playlistSortPartial(failed);
  static String get nothingToSort => L10n.arb.playlistNothingToSort;
  static String get alreadySorted =>
      L10n.arb.playlistAlreadySorted;
  static String get smartSubtitle =>
      L10n.arb.playlistSmartSubtitle;
  static String songCount(int n) => L10n.tr('$n 首歌曲', _songs(n));
  static String get kindSmart => L10n.arb.playlistKindSmart;
  static String get kindPlaylist => L10n.arb.playlistKindPlaylist;

  // 添加到歌单
  static String createdAndAdded(String name) =>
      L10n.arb.playlistCreatedAndAdded(name);
  static String addedTo(String name) =>
      L10n.arb.playlistAddedTo(name);
  static String alreadyIn(String name) =>
      L10n.arb.playlistAlreadyIn(name);
  static String addFailed(String e) => L10n.arb.playlistAddFailed(e);
  static String createFailed(String e) =>
      L10n.arb.playlistCreateFailed(e);
  static String loadFailed(String e) =>
      L10n.arb.playlistLoadFailed(e);
  static String get newPlaylist => L10n.arb.playlistNewPlaylist;
  static String get newSmartPlaylist => L10n.arb.playlistNewSmartPlaylist;
  static String get createAndAdd => L10n.arb.playlistCreateAndAdd;
  static String get addToPlaylist => L10n.arb.playlistAddToPlaylist;
  static String get addingTracks => L10n.arb.playlistAddingTracks;
  static String addedTracksTo(
    int added,
    int already,
    int failed,
    String name,
  ) {
    final zh = StringBuffer('已添加 $added 首到「$name」');
    final en = StringBuffer('Added $added tracks to "$name"');
    if (already > 0) {
      zh.write('，$already 首已在歌单里');
      en.write('; $already already in the playlist');
    }
    if (failed > 0) {
      zh.write('，$failed 首失败');
      en.write('; $failed failed');
    }
    return L10n.tr(zh.toString(), en.toString());
  }
  static String get newShort => L10n.arb.playlistNewShort;
  static String get noPlaylistsCreate =>
      L10n.arb.playlistNoPlaylistsCreate;
  static String get smartNotAddable => L10n.arb.playlistSmartNotAddable;

  // 歌单列表
  static String get myPlaylists => L10n.arb.playlistMyPlaylists;
  static String get importPlaylist => L10n.arb.playlistImportPlaylist;
  static String get listLoadFailed =>
      L10n.arb.playlistListLoadFailed;
  static String get playlistActions => L10n.arb.playlistPlaylistActions;
  static String get editRules => L10n.arb.playlistEditRules;
  static String get emptyTitle => L10n.arb.playlistEmptyTitle;
  static String get emptyMessage => L10n.arb.playlistEmptyMessage;

  // 歌单详情
  static String playlistLoadFailed(String e) =>
      L10n.arb.playlistPlaylistLoadFailed(e);
  static String detailSubtitle(int n, {Duration? total}) {
    if (total == null || total.inSeconds <= 0) {
      return L10n.tr('$n 首 · 可上下移动条目', '${_songs(n)} · reorder with up/down');
    }
    return '${L10n.tr('$n 首', _songs(n))} · ${formatTotalDuration(total)}';
  }

  static String entriesLoadFailed(String e) =>
      L10n.arb.playlistEntriesLoadFailed(e);
  static String smartMatched(int n, bool capped) => L10n.tr(
    '智能歌单 · 已匹配 $n${capped ? '+' : ''} 首',
    'Smart playlist · $n${capped ? '+' : ''} ${n == 1 && !capped ? 'match' : 'matches'}',
  );
  static String rulesEvalFailed(String e) =>
      L10n.arb.playlistRulesEvalFailed(e);
  static String get downloadPlaylist => L10n.arb.playlistDownloadPlaylist;
  static String get exportPlaylist => L10n.arb.playlistExportPlaylist;
  static String get deletePlaylist => L10n.arb.playlistDeletePlaylist;
  static String get trackUnavailable =>
      L10n.arb.playlistTrackUnavailable;
  static String get moveUp => L10n.arb.playlistMoveUp;
  static String get moveDown => L10n.arb.playlistMoveDown;
  static String get moveToTop => L10n.arb.playlistMoveToTop;
  static String get moveToBottom => L10n.arb.playlistMoveToBottom;
  static String get entryActions => L10n.arb.playlistEntryActions;
  static String get removeFromPlaylist =>
      L10n.arb.playlistRemoveFromPlaylist;
  static String get smartEmpty =>
      L10n.arb.playlistSmartEmpty;
  static String get staticEmpty => L10n.arb.playlistStaticEmpty;

  // M3U / XSPF 导入导出
  static String importSummaryEmpty() => L10n.arb.playlistImportSummaryEmpty;
  static String importSummaryAll(int matched, int total) => L10n.tr(
    '已导入 $matched 首歌曲（共 $total 条）。',
    'Imported ${_songs(matched)} (of ${_entries(total)}).',
  );
  static String importSummaryPartial(
    int matched,
    int missing,
    int total,
  ) => L10n.tr(
    '已导入 $matched 首歌曲，$missing 个路径未匹配（共 $total 条）。',
    'Imported ${_songs(matched)}; ${_paths(missing)} not matched (of ${_entries(total)}).',
  );
  static String get importedName => L10n.arb.playlistImportedName;
  static String get smartNotExportable => L10n.arb.playlistSmartNotExportable;
  static String get m3uSubtitle =>
      L10n.arb.playlistM3uSubtitle;
  static String get xspfSubtitle => L10n.arb.playlistXspfSubtitle;
  static String exportFormat(String format) =>
      L10n.arb.playlistExportFormat(format);
  static String exportCount(String name, int n) =>
      L10n.tr('“$name”共 $n 个条目。', '"$name" has ${_entries(n)}.');
  static String get m3uExportHint => L10n.arb.playlistM3uExportHint;
  static String get xspfExportHint => L10n.arb.playlistXspfExportHint;
  static String get copy => L10n.arb.playlistCopy;
  static String get saveFile => L10n.arb.playlistSaveFile;
  static String copied(String format, int n) =>
      L10n.tr('已复制 $format 文本（$n 个条目）', 'Copied $format text (${_entries(n)})');
  static String saved(String fileName) =>
      L10n.arb.playlistSaved(fileName);
  static String saveFailed(Object e) => L10n.tr('保存失败：$e', 'Save failed: $e');
  static String get pickPlaylistFile =>
      L10n.arb.playlistPickPlaylistFile;
  static String readFileFailed(Object e) =>
      L10n.tr('读取文件失败：$e', 'Couldn\'t read file: $e');
  static String get importNoContent =>
      L10n.arb.playlistImportNoContent;
  static String get chooseFile => L10n.arb.playlistChooseFile;
  static String get pasteFromClipboard =>
      L10n.arb.playlistPasteFromClipboard;
  static String get importHint => L10n.arb.playlistImportHint;
  static String get importing => L10n.arb.playlistImporting;
  static String get import => L10n.arb.playlistImport;
  static String get importDone => L10n.arb.playlistImportDone;
  static String importCounts(int matched, int unmatched) => L10n.arb.playlistImportCounts(matched, unmatched);
  static String get unmatchedPaths => L10n.arb.playlistUnmatchedPaths;
  static String get openPlaylist => L10n.arb.playlistOpenPlaylist;

  // 智能歌单编辑器
  static String get smartRulesTitle =>
      L10n.arb.playlistSmartRulesTitle;
  static String rulesLoadFailed(Object e) =>
      L10n.tr('规则加载失败：$e', 'Couldn\'t load rules: $e');
  static String get rulesIntro => L10n.arb.playlistRulesIntro;
  static String get saveRules => L10n.arb.playlistSaveRules;
  static String get condition => L10n.arb.playlistCondition;
  static String get not => L10n.arb.playlistNot;
  static String get matchAll => L10n.arb.playlistMatchAll;
  static String get matchAny => L10n.arb.playlistMatchAny;
  static String get deleteGroup => L10n.arb.playlistDeleteGroup;
  static String get emptyOr =>
      L10n.arb.playlistEmptyOr;
  static String get emptyAnd =>
      L10n.arb.playlistEmptyAnd;
  static String get addCondition => L10n.arb.playlistAddCondition;
  static String get addOrGroup => L10n.arb.playlistAddOrGroup;
  static String get anyHolds =>
      L10n.arb.playlistAnyHolds;
  static String get allHold =>
      L10n.arb.playlistAllHold;
  static String get field => L10n.arb.playlistField;
  static String get deleteCondition => L10n.arb.playlistDeleteCondition;
  static String get value => L10n.arb.playlistValue;
  static String get valueList => L10n.arb.playlistValueList;
  static String get yes => L10n.arb.playlistYes;
  static String get no => L10n.arb.playlistNo;
  static String get min => L10n.arb.playlistMin;
  static String get max => L10n.arb.playlistMax;
  static String get otherSettings => L10n.arb.playlistOtherSettings;
  static String get limitLabel => L10n.arb.playlistLimitLabel;
  static String get sort => L10n.arb.playlistSort;
  static String get sortDefault => L10n.arb.playlistSortDefault;
  static String get descending => L10n.arb.playlistDescending;
  static String moreSongs(int n) =>
      L10n.tr('还有 $n 首…', n == 1 ? '1 more song…' : '$n more songs…');
  static String rulesInvalid(String e) =>
      L10n.arb.playlistRulesInvalid(e);
  static String get previewing => L10n.arb.playlistPreviewing;
  static String previewCount(int n) =>
      L10n.tr('预览：匹配 $n 首', 'Preview: ${n == 1 ? '1 match' : '$n matches'}');

  // 媒体服务器歌单双向同步
  static String get syncFromServer =>
      L10n.arb.playlistSyncFromServer;
  static String get syncFromServerTitle =>
      L10n.arb.playlistSyncFromServerTitle;
  static String get syncFromServerHint => L10n.arb.playlistSyncFromServerHint;
  static String get syncAllServers =>
      L10n.arb.playlistSyncAllServers;
  static String serverCount(int n) =>
      L10n.tr('$n 个媒体服务器', n == 1 ? '1 media server' : '$n media servers');
  static String get noMediaServers => L10n.arb.playlistNoMediaServers;
  static String syncedServerPlaylists(
    int count, {
    String? serverName,
    int failedServers = 0,
  }) {
    if (serverName != null) {
      return L10n.tr(
        '已从「$serverName」同步 $count 个歌单',
        'Synced $count ${count == 1 ? 'playlist' : 'playlists'} from "$serverName"',
      );
    }
    if (failedServers > 0) {
      return L10n.tr(
        '已同步 $count 个歌单，$failedServers 个服务器失败',
        'Synced $count ${count == 1 ? 'playlist' : 'playlists'} ($failedServers failed)',
      );
    }
    return L10n.tr(
      '已从服务器同步 $count 个歌单',
      'Synced $count ${count == 1 ? 'playlist' : 'playlists'} from servers',
    );
  }

  static String get pushToServer =>
      L10n.arb.playlistPushToServer;
  static String get pushToServerTitle =>
      L10n.arb.playlistPushToServerTitle;
  static String pushToServerHint(String name) => L10n.arb.playlistPushToServerHint(name);
  static String pushedPlaylistToServer(String name, String server) => L10n.arb.playlistPushedPlaylistToServer(name, server);
}
