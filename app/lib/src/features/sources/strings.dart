// 音源页面的全部双语文案。

import '../../l10n/app_l10n.dart';

abstract final class SourcesStrings {
  static String get title => L10n.arb.sourcesTitle;
  static String get addSource => L10n.arb.sourcesAddSource;
  static String get editSource => L10n.arb.sourcesEditSource;
  static String get emptyTitle => L10n.arb.sourcesEmptyTitle;
  static String get emptyBody => L10n.arb.sourcesEmptyBody;
  static String get loadFailed => L10n.arb.sourcesLoadFailed;
  static String get retry => L10n.arb.sourcesRetry;
  static String get selectHint => L10n.arb.sourcesSelectHint;

  // 状态
  static String get reachable => L10n.arb.sourcesReachable;
  static String get unreachable => L10n.arb.sourcesUnreachable;
  static String get reachabilityUnknown => L10n.arb.sourcesReachabilityUnknown;
  static String get disabled => L10n.arb.sourcesDisabled;
  static String get neverScanned => L10n.arb.sourcesNeverScanned;
  static String lastScanOk(String when) =>
      L10n.arb.sourcesLastScanOk(when);
  static String lastScanFailed(String when, String why) =>
      L10n.arb.sourcesLastScanFailed(when, why);
  static String lastScan(String when, int added, int updated, int removed) =>
      L10n.arb.sourcesLastScan(when, added, updated, removed);
  static String get justNow => L10n.arb.sourcesJustNow;
  static String minutesAgo(int m) => L10n.arb.sourcesMinutesAgo(m);
  static String hoursAgo(int h) => L10n.arb.sourcesHoursAgo(h);
  static String daysAgo(int d) => L10n.arb.sourcesDaysAgo(d);
  static String get scanStarting => L10n.arb.sourcesScanStarting;
  static String scanCount(int done, int? total) => total == null
      ? L10n.tr('已处理 $done', 'Processed $done')
      : '$done / $total';
  static String scanEta(Duration left) {
    final minutes = left.inMinutes;
    if (minutes < 1) {
      final seconds = left.inSeconds.clamp(1, 59);
      return L10n.tr('剩余约 $seconds 秒', 'About ${seconds}s left');
    }
    if (minutes < 60) {
      return L10n.tr('剩余约 $minutes 分钟', 'About ${minutes}m left');
    }
    final hours = left.inHours;
    final rest = minutes % 60;
    return L10n.tr('剩余约 $hours 小时 $rest 分钟', 'About ${hours}h ${rest}m left');
  }

  static String get phaseWalking => L10n.arb.sourcesPhaseWalking;
  static String get phaseReadingTags => L10n.arb.sourcesPhaseReadingTags;
  static String get phaseArtwork => L10n.arb.sourcesPhaseArtwork;
  static String get phaseWritingSharedIndex =>
      L10n.arb.sourcesPhaseWritingSharedIndex;
  static String get rescan => L10n.arb.sourcesRescan;
  static String get scanAll => L10n.arb.sourcesScanAll;
  static String get noEnabledSources =>
      L10n.arb.sourcesNoEnabledSources;
  static String scanAllStarted(int count) =>
      L10n.arb.sourcesScanAllStarted(count);
  static String scanAllDone(int count, int failed) => failed == 0
      ? L10n.tr('已开始扫描 $count 个音源', 'Scanning $count sources')
      : L10n.tr(
          '已开始扫描 $count 个音源，$failed 个启动失败',
          'Scanning $count sources, $failed failed to start',
        );
  static String get syncNow => L10n.arb.sourcesSyncNow;
  static String syncDone(int pushed, int pulled, int applied) => L10n.arb.sourcesSyncDone(pushed, pulled, applied);
  static String get scanStarted => L10n.arb.sourcesScanStarted;

  // 详情
  static String get detailKind => L10n.arb.sourcesDetailKind;
  static String get detailAddress => L10n.arb.sourcesDetailAddress;
  static String get detailPath => L10n.arb.sourcesDetailPath;
  static String get detailStatus => L10n.arb.sourcesDetailStatus;
  static String get detailLastScan => L10n.arb.sourcesDetailLastScan;
  static String get detailCredential => L10n.arb.sourcesDetailCredential;
  static String get detailUsername => L10n.arb.sourcesDetailUsername;
  static String get credentialSaved => L10n.arb.sourcesCredentialSaved;
  static String get credentialNotSet => L10n.arb.sourcesCredentialNotSet;
  static String get credentialGuest =>
      L10n.arb.sourcesCredentialGuest;
  static String get credentialAnonymous =>
      L10n.arb.sourcesCredentialAnonymous;

  // 详情页操作
  static String get testConnection => L10n.arb.sourcesTestConnection;
  static String get testing => L10n.arb.sourcesTesting;
  static String get testSuccess => L10n.arb.sourcesTestSuccess;
  static String get edit => L10n.arb.sourcesEdit;
  static String get deleteSource => L10n.arb.sourcesDeleteSource;
  static String get deleteTitle => L10n.arb.sourcesDeleteTitle;
  static String deleteBody(String name) => L10n.arb.sourcesDeleteBody(name);
  static String get delete => L10n.arb.sourcesDelete;
  static String get deleted => L10n.arb.sourcesDeleted;
  static String get deletedCredentialLeft => L10n.arb.sourcesDeletedCredentialLeft;

  // 类型
  static String get kindLocal => L10n.arb.sourcesKindLocal;
  static String get kindSmb => L10n.arb.sourcesKindSmb;
  static const kindWebDav = 'WebDAV';
  static const kindNfs = 'NFS';
  static const kindSftp = 'SFTP';
  static const kindOpenSubsonic = 'Navidrome / OpenSubsonic';
  static const kindJellyfin = 'Jellyfin';
  static const kindEmby = 'Emby';
  static const kindPlex = 'Plex';
  static String get kindRadio => L10n.arb.sourcesKindRadio;
  static String get kindPlugin => L10n.arb.sourcesKindPlugin;

  static String get kindLocalHint =>
      L10n.arb.sourcesKindLocalHint;
  static String get kindSmbHint => L10n.arb.sourcesKindSmbHint;
  static String get kindWebDavHint =>
      L10n.arb.sourcesKindWebDavHint;
  static String get kindOpenSubsonicHint =>
      L10n.arb.sourcesKindOpenSubsonicHint;
  static String get kindJellyfinHint =>
      L10n.arb.sourcesKindJellyfinHint;
  static String get kindPlexHint =>
      L10n.arb.sourcesKindPlexHint;
  static String get kindNfsHint => L10n.arb.sourcesKindNfsHint;
  static String get kindSftpHint =>
      L10n.arb.sourcesKindSftpHint;

  // 添加流程
  static String get chooseKind => L10n.arb.sourcesChooseKind;
  static String get chooseKindBody => L10n.arb.sourcesChooseKindBody;
  static String get recommended => L10n.arb.sourcesRecommended;
  static String get kindLocalFeaturedHint => L10n.arb.sourcesKindLocalFeaturedHint;
  static String get groupThisDevice => L10n.arb.sourcesGroupThisDevice;
  static String get groupNetwork => L10n.arb.sourcesGroupNetwork;
  static String get groupNetworkBody => L10n.arb.sourcesGroupNetworkBody;
  static String get groupNetworkShare => L10n.arb.sourcesGroupNetworkShare;
  static String get groupMediaServer => L10n.arb.sourcesGroupMediaServer;
  static String get localFormBody => L10n.arb.sourcesLocalFormBody;
  static String get addAndScan => L10n.arb.sourcesAddAndScan;
  static String get adding => L10n.arb.sourcesAdding;
  static String get moreOptions => L10n.arb.sourcesMoreOptions;
  static String get moreOptionsHint =>
      L10n.arb.sourcesMoreOptionsHint;
  static String get fieldAlternates =>
      L10n.arb.sourcesFieldAlternates;
  static String get fieldAlternatesHint => L10n.arb.sourcesFieldAlternatesHint;
  static String get fieldAlternatesHelper =>
      L10n.arb.sourcesFieldAlternatesHelper;
  static String get detailAlternate => L10n.arb.sourcesDetailAlternate;
  static String get discoveryTitle =>
      L10n.arb.sourcesDiscoveryTitle;
  static String get discoveryBody => L10n.arb.sourcesDiscoveryBody;
  static String get discoveryNothingYet => L10n.arb.sourcesDiscoveryNothingYet;
  static String get scanLan => L10n.arb.sourcesScanLan;
  static String get scanningLan => L10n.arb.sourcesScanningLan;
  static String get scanAgain => L10n.arb.sourcesScanAgain;
  static String get discoveryScanningBody => L10n.arb.sourcesDiscoveryScanningBody;
  static String get discoveryEmpty => L10n.arb.sourcesDiscoveryEmpty;
  static String get discoveryError => L10n.arb.sourcesDiscoveryError;
  static String get discoveryDlnaNote => L10n.arb.sourcesDiscoveryDlnaNote;
  static String get discoveryPickHint =>
      L10n.arb.sourcesDiscoveryPickHint;
  static String discoveryFoundCount(int n) =>
      L10n.tr('发现 $n 台设备', n == 1 ? 'Found 1 device' : 'Found $n devices');
  static const viaMdns = 'mDNS';
  static const viaWsDiscovery = 'WS-Discovery';
  static const viaSsdp = 'DLNA / SSDP';
  static const kindDlna = 'DLNA';
  static String get back => L10n.arb.sourcesBack;
  static String get cancel => L10n.arb.sourcesCancel;
  static String get testAndSave => L10n.arb.sourcesTestAndSave;
  static String get saveChanges => L10n.arb.sourcesSaveChanges;
  static String get saving => L10n.arb.sourcesSaving;
  static String get savingChanges => L10n.arb.sourcesSavingChanges;
  static String get saved => L10n.arb.sourcesSaved;
  static String get savedChanges => L10n.arb.sourcesSavedChanges;
  static String get savedButScanFailed => L10n.arb.sourcesSavedButScanFailed;

  // 表单
  static String get fieldName => L10n.arb.sourcesFieldName;
  static String get fieldNameHint =>
      L10n.arb.sourcesFieldNameHint;
  static String get fieldHost => L10n.arb.sourcesFieldHost;
  static String get fieldHostHint =>
      L10n.arb.sourcesFieldHostHint;
  static String get fieldShare => L10n.arb.sourcesFieldShare;
  static String get fieldShareHint => L10n.arb.sourcesFieldShareHint;
  static String get fieldPath => L10n.arb.sourcesFieldPath;
  static String get fieldPathHint =>
      L10n.arb.sourcesFieldPathHint;
  static String get fieldExport => L10n.arb.sourcesFieldExport;
  static String get fieldExportHint =>
      L10n.arb.sourcesFieldExportHint;
  static String get fieldNfsHostHint => L10n.arb.sourcesFieldNfsHostHint;
  static String get nfsNotice => L10n.arb.sourcesNfsNotice;
  static String get fieldPort => L10n.arb.sourcesFieldPort;
  static const fieldPortHint = '22';
  static String get fieldSftpPath => L10n.arb.sourcesFieldSftpPath;
  static String get fieldSftpPathHint =>
      L10n.arb.sourcesFieldSftpPathHint;
  static String get authPassword => L10n.arb.sourcesAuthPassword;
  static String get authKey => L10n.arb.sourcesAuthKey;
  static String get fieldPrivateKey => L10n.arb.sourcesFieldPrivateKey;
  static String get fieldPrivateKeyHint => L10n.arb.sourcesFieldPrivateKeyHint;
  static String get fieldKeyPassphrase =>
      L10n.arb.sourcesFieldKeyPassphrase;
  static String get newPrivateKey => L10n.arb.sourcesNewPrivateKey;
  static String get keySavedNotice => L10n.arb.sourcesKeySavedNotice;
  static String get replaceKey => L10n.arb.sourcesReplaceKey;
  static String get keepKey => L10n.arb.sourcesKeepKey;

  // 共享列表 / 文件夹浏览
  static String get listShares => L10n.arb.sourcesListShares;
  static String get listExports => L10n.arb.sourcesListExports;
  static String get listingShares => L10n.arb.sourcesListingShares;
  static String get sharesHint => L10n.arb.sourcesSharesHint;
  static String get exportsHint => L10n.arb.sourcesExportsHint;
  static String get noShares =>
      L10n.arb.sourcesNoShares;
  static String get sharesFailed =>
      L10n.arb.sourcesSharesFailed;
  static String get browseFolders => L10n.arb.sourcesBrowseFolders;
  static String get browseTitle => L10n.arb.sourcesBrowseTitle;
  static String get browseRoot => L10n.arb.sourcesBrowseRoot;
  static String get browseUp => L10n.arb.sourcesBrowseUp;
  static String get browseEmpty => L10n.arb.sourcesBrowseEmpty;
  static String get browseFailed => L10n.arb.sourcesBrowseFailed;
  static String get browseUseThis => L10n.arb.sourcesBrowseUseThis;
  static String browseAudioCount(int n) => L10n.tr(
    n == 0 ? '这一层没有音乐文件' : '这一层有 $n 个音乐文件',
    n == 0 ? 'No audio files here' : '$n audio files here',
  );
  static String get browseNeedsHost => L10n.arb.sourcesBrowseNeedsHost;
  static String get browseNeedsShare =>
      L10n.arb.sourcesBrowseNeedsShare;
  static String get browseNeedsExport =>
      L10n.arb.sourcesBrowseNeedsExport;
  static String get browseNeedsUrl => L10n.arb.sourcesBrowseNeedsUrl;
  static String get scanScopeTitle => L10n.tr('扫描与选歌方式', 'Scan & Selection Mode');
  static String get scanModeAll => L10n.tr('全部扫描', 'Scan All');
  static String get scanModeSelected => L10n.tr('自选文件夹与歌曲', 'Selected Folders & Songs');
  static String get scanModeManual => L10n.tr('仅连接不扫描', 'Browse Only');
  static String get scanModeAllHint => L10n.tr(
    '自动扫描根目录下所有音频文件',
    'Scan all audio files under this source root',
  );
  static String get scanModeSelectedHint => L10n.tr(
    '只扫描你勾选的文件夹和歌曲，大曲库更省时',
    'Only scan selected folders and songs — faster for large libraries',
  );
  static String get scanModeManualHint => L10n.tr(
    '不触发全量扫描，直接在文件浏览里随点随播，喜欢再加入资料库',
    'Skip automatic scanning; browse and play directly, import favorites on demand',
  );
  static String get pickFoldersAndSongs => L10n.tr('选择文件夹与歌曲', 'Choose Folders & Songs');
  static String get changeSelection => L10n.tr('修改已选内容', 'Edit Selection');
  static String get clearSelection => L10n.tr('清空', 'Clear');
  static String get fastScanTitle => L10n.tr('快速入库模式', 'Fast Indexing Mode');
  static String get fastScanHint => L10n.tr(
    '扫描时不逐首拉取音频标签，先按文件名秒速索引，播放时按需补全标签与封面',
    'Index instantly by file name without reading audio headers; tags load on playback',
  );
  static String get saveOnly => L10n.tr('连接并保存', 'Connect & Save');
  static String get saveAndScanSelected => L10n.tr('保存并扫描已选', 'Save & Scan Selected');
  static String get savedNoScan => L10n.tr(
    '已连接音源，可在「浏览文件」中直接选歌播放或按需导入',
    'Source connected. Open Browse Files to play or import songs on demand.',
  );
  static String get browseFiles => L10n.tr('浏览文件 / 点播', 'Browse & Play');
  static String get manageScanScope => L10n.tr('管理扫描范围', 'Scan Scope');
  static String get stopScan => L10n.tr('停止扫描', 'Stop Scan');
  static String get scanCancelled => L10n.tr('已停止扫描', 'Scan stopped');
  static String get importToLibrary => L10n.tr('加入资料库', 'Add to Library');
  static String get importStarted => L10n.tr('已开始导入所选内容', 'Importing selected items…');
  static String get playThisFolder => L10n.tr('播放本层', 'Play Folder');
  static String get playNow => L10n.tr('立即播放', 'Play Now');
  static String get multiSelectImport => L10n.tr('多选导入', 'Select to Import');
  static String get exitMultiSelect => L10n.tr('退出多选', 'Done');
  static String get selectAllHere => L10n.tr('全选本层', 'Select All');
  static String get unselectAllHere => L10n.tr('取消本层全选', 'Deselect All');
  static String get importedBadge => L10n.tr('已入库', 'In Library');
  static String get includedByParent => L10n.tr('已随上级文件夹选中', 'Included by parent folder');
  static String get confirmSelection => L10n.tr('确认选择', 'Confirm Selection');
  static String get detailScanScope => L10n.tr('扫描方式', 'Scan Scope');
  static String get remoteBrowserEmpty => L10n.tr('此目录为空', 'This folder is empty');
  static String selectedSummary(int folders, int files) {
    if (folders == 0 && files == 0) {
      return L10n.tr('尚未选择文件夹或歌曲', 'No folders or songs selected');
    }
    if (folders > 0 && files > 0) {
      return L10n.tr(
        '已选 $folders 个文件夹 · $files 首歌曲',
        '$folders folders · $files songs selected',
      );
    }
    if (folders > 0) {
      return L10n.tr('已选 $folders 个文件夹', '$folders folders selected');
    }
    return L10n.tr('已选 $files 首歌曲', '$files songs selected');
  }

  static String remoteFolderSummary(int folders, int files) => L10n.tr(
    '$folders 个文件夹 · $files 首歌曲',
    '$folders folders · $files songs',
  );
  static String get fieldUrl => L10n.arb.sourcesFieldUrl;
  static String get fieldWebDavUrlHint => L10n.arb.sourcesFieldWebDavUrlHint;
  static String get fieldServerUrlHint =>
      L10n.arb.sourcesFieldServerUrlHint;
  static String get fieldUsername => L10n.arb.sourcesFieldUsername;
  static String get fieldPassword => L10n.arb.sourcesFieldPassword;
  static String get fieldApiKey => L10n.arb.sourcesFieldApiKey;
  static String get fieldApiKeyHint => L10n.arb.sourcesFieldApiKeyHint;
  static const fieldPlexToken = 'Plex Token';
  static String get fieldPlexTokenHint => L10n.arb.sourcesFieldPlexTokenHint;
  static String get guest => L10n.arb.sourcesGuest;
  static String get guestHint =>
      L10n.arb.sourcesGuestHint;
  static String get showPassword => L10n.arb.sourcesShowPassword;
  static String get hidePassword => L10n.arb.sourcesHidePassword;
  static String get credentialNotice => L10n.arb.sourcesCredentialNotice;
  static String get credentialSavedNotice => L10n.arb.sourcesCredentialSavedNotice;
  static String get replacePassword => L10n.arb.sourcesReplacePassword;
  static String get keepPassword => L10n.arb.sourcesKeepPassword;
  static String get newPassword => L10n.arb.sourcesNewPassword;

  // 校验
  static String get errHostRequired => L10n.arb.sourcesErrHostRequired;
  static String get errHostInvalid =>
      L10n.arb.sourcesErrHostInvalid;
  static String get errShareRequired =>
      L10n.arb.sourcesErrShareRequired;
  static String get errExportRequired =>
      L10n.arb.sourcesErrExportRequired;
  static String get errPortInvalid =>
      L10n.arb.sourcesErrPortInvalid;
  static String get errPrivateKeyRequired =>
      L10n.arb.sourcesErrPrivateKeyRequired;
  static String get errPrivateKeyInvalid => L10n.arb.sourcesErrPrivateKeyInvalid;
  static String get errUrlRequired => L10n.arb.sourcesErrUrlRequired;
  static String get errUrlInvalid => L10n.arb.sourcesErrUrlInvalid;
  static String get errUsernameRequired =>
      L10n.arb.sourcesErrUsernameRequired;
  static String get errPasswordRequired =>
      L10n.arb.sourcesErrPasswordRequired;
  static String get errApiKeyRequired =>
      L10n.arb.sourcesErrApiKeyRequired;
  static String get errTokenRequired =>
      L10n.arb.sourcesErrTokenRequired;
  static String get errPathInvalid =>
      L10n.arb.sourcesErrPathInvalid;

  // 本地文件夹
  static String get pickFolder => L10n.arb.sourcesPickFolder;
  static String get pickingFolder =>
      L10n.arb.sourcesPickingFolder;
  static String get folderPickFailed =>
      L10n.arb.sourcesFolderPickFailed;
  static String get audioPermissionDenied => L10n.arb.sourcesAudioPermissionDenied;
  static String get androidContentUri => L10n.arb.sourcesAndroidContentUri;
  static String get androidPermissionTitle =>
      L10n.arb.sourcesAndroidPermissionTitle;
  static String get androidPermissionBody => L10n.arb.sourcesAndroidPermissionBody;
  static String get ok => L10n.arb.sourcesOk;

  // 错误（按 CoreError.kind）
  static String get errNotFound =>
      L10n.arb.sourcesErrNotFound;
  static String get errInvalidArgument =>
      L10n.arb.sourcesErrInvalidArgument;
  static String get errUnsupported =>
      L10n.arb.sourcesErrUnsupported;
  static String get errNotImplemented =>
      L10n.arb.sourcesErrNotImplemented;
  static String get errIo => L10n.arb.sourcesErrIo;
  static String get errNetwork => L10n.arb.sourcesErrNetwork;
  static String get errAuth =>
      L10n.arb.sourcesErrAuth;
  static String get errDatabase =>
      L10n.arb.sourcesErrDatabase;
  static String get errDecode =>
      L10n.arb.sourcesErrDecode;
  static String get errPlugin => L10n.arb.sourcesErrPlugin;
  static String get errPermissionDenied =>
      L10n.arb.sourcesErrPermissionDenied;
  static String get errCancelled => L10n.arb.sourcesErrCancelled;
  static String get errRateLimited =>
      L10n.arb.sourcesErrRateLimited;
  static String get errInternal =>
      L10n.arb.sourcesErrInternal;
  static String get errUnknown => L10n.arb.sourcesErrUnknown;
}
