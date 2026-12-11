// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Chinese (`zh`).
class AppLocalizationsZh extends AppLocalizations {
  AppLocalizationsZh([String locale = 'zh']) : super(locale);

  @override
  String get appTitle => 'Lekis Music';

  @override
  String get navHome => '首页';

  @override
  String get navLibrary => '资料库';

  @override
  String get navPlaylists => '歌单';

  @override
  String get navSearch => '搜索';

  @override
  String get navSources => '音源';

  @override
  String get navSettings => '设置';

  @override
  String get actionPlay => '播放';

  @override
  String get actionPause => '暂停';

  @override
  String get actionCancel => '取消';

  @override
  String get actionSave => '保存';

  @override
  String get actionRetry => '重试';

  @override
  String get settingsWriteSharedIndex => '写入共享扫描索引';

  @override
  String get settingsWriteEnrichSidecars => '补全结果写入音源目录';

  @override
  String get settingsSidecarBackfillNow => '立即写回已有封面与歌词到目录';

  @override
  String get desktopLyricsTitle => '桌面歌词';

  @override
  String get desktopLyricsToggleTooltip => '桌面歌词';

  @override
  String get desktopLyricsShow => '显示桌面歌词';

  @override
  String get desktopLyricsMenuBarShow => '显示菜单栏歌词';

  @override
  String get desktopLyricsMenuBarHint => '在 macOS 菜单栏显示当前一句，点击可控制播放；可与桌面歌词同时开启';

  @override
  String get desktopLyricsShowHint => '使用独立歌词面板，可与菜单栏歌词同时开启';

  @override
  String get desktopLyricsLocked => '锁定窗口（鼠标穿透）';

  @override
  String get desktopLyricsLockedHint => '锁定后点击会穿透到下层窗口，把鼠标移到锁图标上可随时解锁';

  @override
  String get desktopLyricsTwoLine => '双行显示';

  @override
  String get desktopLyricsTwoLineHint => '同时显示翻译或下一句歌词';

  @override
  String get desktopLyricsFontSize => '字号';

  @override
  String get desktopLyricsOpacity => '不透明度';

  @override
  String get syncTitle => '多设备同步';

  @override
  String get syncHint => '通过 NAS 或共享目录同步喜欢、歌单与听歌记录';

  @override
  String get syncSectionChannel => '同步目录';

  @override
  String get syncChannelHint =>
      '选择一个所有设备都能访问的文件系统音源（如 NAS 的 SMB / WebDAV 共享）。Lekis 会在其 .lekis/sync/ 目录下写入增量操作日志，不需要服务器或账号。';

  @override
  String get syncSourceLabel => '用于同步的音源';

  @override
  String get syncSourceNone => '未启用同步';

  @override
  String get syncNoFilesystemSources =>
      '还没有可用的文件系统音源（本地文件夹 / SMB / WebDAV / NFS / SFTP）。';

  @override
  String get syncAddSourceHint => '先在「音源」页添加 NAS 共享目录，再回来这里选择。';

  @override
  String get syncSectionStatus => '同步状态';

  @override
  String get syncSyncNow => '立即同步';

  @override
  String get syncSyncing => '正在同步…';

  @override
  String get syncIdle => '已就绪';

  @override
  String get syncUnavailable => '上次同步失败或共享目录不可达';

  @override
  String get syncAutoOnLaunch => '启动时自动同步';

  @override
  String get syncAutoOnLaunchHint => '打开 Lekis 时自动与所选目录同步一次';

  @override
  String get syncNeverSynced => '尚未同步过';

  @override
  String get syncWhatIsSyncedTitle => '同步内容';

  @override
  String get syncWhatIsSyncedBody =>
      '喜欢、1–5 星评分、歌单与排序、播放次数、歌词偏移量与手工标签覆盖；音频文件与本机设置不同步。';

  @override
  String syncReport(int pushed, int pulled, int applied) {
    return '推送 $pushed 条 · 拉取 $pulled 条 · 应用 $applied 项变更';
  }

  @override
  String syncLastSynced(String summary) {
    return '上次同步：$summary';
  }

  @override
  String syncFailed(String detail) {
    return '同步失败：$detail';
  }

  @override
  String get enrichTitle => '待确认的补全';

  @override
  String enrichTitleWithCount(int n) {
    return '待确认的补全（$n）';
  }

  @override
  String get enrichAcceptAll => '全部接受';

  @override
  String get enrichAcceptAllConfirmTitle => '全部接受？';

  @override
  String enrichAcceptAllConfirmBody(int n) {
    return '将应用全部 $n 条自动找到的封面、歌词和标签。之后仍可以在曲目信息里手动改回。';
  }

  @override
  String get enrichCancel => '取消';

  @override
  String get enrichConfirm => '全部接受';

  @override
  String enrichAcceptedAll(int n) {
    return '已接受 $n 条';
  }

  @override
  String get enrichAccept => '接受';

  @override
  String get enrichReject => '拒绝';

  @override
  String get enrichAccepted => '已接受';

  @override
  String get enrichRejected => '已拒绝';

  @override
  String get enrichEmptyTitle => '没有需要确认的内容';

  @override
  String get enrichEmptyBody => 'Lekis 自动找到的封面、歌词和标签，把握不大时会放在这里等你确认。';

  @override
  String get enrichLoadFailed => '读取待确认列表失败';

  @override
  String get enrichRetry => '重试';

  @override
  String get enrichKindArtwork => '封面';

  @override
  String get enrichKindLyrics => '歌词';

  @override
  String get enrichKindTags => '标签';

  @override
  String get enrichKindOther => '其他';

  @override
  String get enrichCurrent => '当前';

  @override
  String get enrichProposed => '建议';

  @override
  String get enrichNone => '无';

  @override
  String get enrichUnknownTrack => '未知曲目';

  @override
  String enrichScore(int percent) {
    return '匹配度 $percent%';
  }

  @override
  String enrichFromSource(String source) {
    return '来自 $source';
  }

  @override
  String get enrichUnreadablePayload => '这条建议的内容无法解析，可以直接拒绝。';

  @override
  String get enrichTagTitle => '标题';

  @override
  String get enrichTagArtists => '艺人';

  @override
  String get enrichTagAlbum => '专辑';

  @override
  String get enrichTagYear => '年份';

  @override
  String get enrichTagTrackNo => '曲目号';

  @override
  String get enrichTagDiscNo => '碟片号';

  @override
  String get enrichTagGenres => '流派';

  @override
  String get enrichListSeparator => '、';

  @override
  String get radioTitle => '网络电台';

  @override
  String get radioIntro => '来自 Radio Browser 的公共电台。收藏后会保存在本机，也可以添加自己的流地址。';

  @override
  String get radioTabPopular => '热门';

  @override
  String get radioTabFavorites => '收藏';

  @override
  String get radioTabCustom => '自定义';

  @override
  String get radioTabRecent => '最近';

  @override
  String get radioSearchHint => '搜索电台名称，例如 Jazz、新闻、BBC';

  @override
  String get radioLocalSearchHint => '搜索名称、国家或标签';

  @override
  String get radioSortBy => '排序';

  @override
  String get radioSortDefault => '默认顺序';

  @override
  String get radioSortNameAsc => '名称 A–Z';

  @override
  String get radioSortNameDesc => '名称 Z–A';

  @override
  String get radioNoMatch => '没有匹配的电台';

  @override
  String get radioNoMatchBody => '试试其他名称、国家、语言或标签。';

  @override
  String get radioClearSearch => '清除搜索';

  @override
  String get radioSearch => '搜索';

  @override
  String get radioClear => '清除';

  @override
  String get radioRefresh => '刷新';

  @override
  String get radioRetry => '重试';

  @override
  String get radioAllCountries => '全部国家';

  @override
  String get radioAllLanguages => '全部语言';

  @override
  String get radioAllTags => '全部标签';

  @override
  String get radioCountry => '国家';

  @override
  String get radioLanguage => '语言';

  @override
  String get radioTag => '标签 / 流派';

  @override
  String get radioFilterFailed => '筛选选项加载失败，已显示常用列表';

  @override
  String get radioPopularEmpty => '没有找到电台';

  @override
  String get radioPopularEmptyBody => '换一个关键词，或者放宽国家 / 语言 / 标签筛选。';

  @override
  String get radioFavoritesEmpty => '还没有收藏电台';

  @override
  String get radioFavoritesEmptyBody => '在热门列表里点小心心，收藏的电台会出现在这里。';

  @override
  String get radioCustomEmpty => '还没有自定义电台';

  @override
  String get radioCustomEmptyBody =>
      '添加一个 http/https 流地址，或者直接粘贴 M3U / PLS 播放列表。';

  @override
  String get radioRecentEmpty => '还没有播放过电台';

  @override
  String get radioRecentEmptyBody => '点一个电台开始收听，最近播放会保留在这里。';

  @override
  String get radioLoadFailed => '电台加载失败';

  @override
  String get radioLoadMore => '加载更多';

  @override
  String get radioLoadingMore => '正在加载…';

  @override
  String get radioNoMore => '没有更多了';

  @override
  String get radioPlay => '播放';

  @override
  String get radioPause => '暂停';

  @override
  String get radioFavorite => '收藏';

  @override
  String get radioUnfavorite => '取消收藏';

  @override
  String get radioDeleteCustom => '删除自定义电台';

  @override
  String get radioDeleteTitle => '删除这个自定义电台？';

  @override
  String radioDeleteBody(String name) {
    return '“$name”会从本机删除，收藏记录也会一起移除。';
  }

  @override
  String get radioDelete => '删除';

  @override
  String get radioCancel => '取消';

  @override
  String get radioAddCustom => '添加自定义电台';

  @override
  String get radioAddCustomShort => '添加电台';

  @override
  String get radioFieldName => '名称';

  @override
  String get radioFieldNameHint => '例如：我的爵士电台';

  @override
  String get radioFieldAddress => '流地址 / M3U / PLS';

  @override
  String get radioFieldAddressHint =>
      'http:// 或 https:// 开头。也可以粘贴 M3U/PLS 文本，自动取第一条流地址。';

  @override
  String get radioFieldHomepage => '主页（可选）';

  @override
  String get radioParseAndSave => '解析并保存';

  @override
  String get radioSaving => '正在保存…';

  @override
  String get radioAddressRequired => '请粘贴流地址或 M3U/PLS 内容';

  @override
  String get radioAdded => '已添加自定义电台';

  @override
  String get radioDeleted => '已删除自定义电台';

  @override
  String get radioStarted => '正在播放';

  @override
  String get radioPlayed => '开始播放';

  @override
  String get radioFavoriteDone => '已收藏';

  @override
  String get radioUnfavoriteDone => '已取消收藏';

  @override
  String get radioActionFailed => '操作失败';

  @override
  String get radioNetworkHint => '公共 API 可能被网络环境拦截；会自动轮换 Radio Browser 镜像。';

  @override
  String get pluginTitle => '插件';

  @override
  String get pluginManageTitle => '本地插件';

  @override
  String get pluginInstall => '安装插件';

  @override
  String get pluginInstallFolder => '从文件夹安装';

  @override
  String get pluginInstallZip => '从 .zip 安装';

  @override
  String get pluginImportSource => '导入在线音源';

  @override
  String get pluginInstallLink => '从链接安装';

  @override
  String get pluginBrowse => '浏览插件目录';

  @override
  String get pluginCatalogTitle => '可安装插件';

  @override
  String get pluginDefaultSource => '默认社区目录';

  @override
  String get pluginBuiltinSourceToggle => '使用默认社区目录';

  @override
  String get pluginBuiltinSourceHint =>
      '关闭后不再读取和显示内置的社区插件目录；自己添加的插件源和已安装的插件不受影响。';

  @override
  String get pluginAddSource => '添加插件源';

  @override
  String get pluginSourceUrlLabel => '插件目录 HTTPS 地址';

  @override
  String get pluginSourceUrlHint => 'https://example.com/catalog.json';

  @override
  String get pluginSourceInvalid => '插件源地址无效，或已经添加过了';

  @override
  String get pluginSourceAdded => '插件源已添加';

  @override
  String get pluginSourceRemoved => '插件源已移除';

  @override
  String get pluginRemoveSource => '移除插件源';

  @override
  String get pluginSourceLoadFailed => '无法读取插件源';

  @override
  String get pluginSourceEmpty => '这个插件源暂无插件';

  @override
  String get pluginCatalogLoading => '正在读取插件目录…';

  @override
  String get pluginCatalogFailed => '无法读取插件目录';

  @override
  String get pluginCatalogEmpty => '目录中暂无插件';

  @override
  String get pluginDownloadInstall => '下载并安装';

  @override
  String get pluginChecksumMismatch => '插件包的 SHA-256 与目录不符，已停止安装。';

  @override
  String get pluginProviderNotice =>
      '插件均由社区第三方制作和维护，不是月兔音乐官方提供。月兔音乐与插件的内容权益方（如哔哩哔哩）均与插件无任何隶属、合作或背书关系；插件的内容与服务由插件作者和相应权益方负责。';

  @override
  String get pluginSourceHint =>
      '安装音源插件后，可在「搜索」中选择对应音源。也可以使用插件作者提供的 ZIP 安装包或 HTTPS 下载链接。';

  @override
  String get pluginInstallHint => '插件包根目录需要有 plugin.json，也可以放在唯一的顶层文件夹里。';

  @override
  String get pluginInstallCancel => '取消';

  @override
  String get pluginInstalled => '插件已安装';

  @override
  String get pluginInstallFailed => '安装插件失败';

  @override
  String get pluginInstallInvalid => '插件包无效，或这个插件已经安装';

  @override
  String get pluginInstallNoPath => '没有拿到文件路径';

  @override
  String get pluginInstallFolderUnsupported =>
      'Android 上无法直接读取系统文件夹，请把插件文件夹压缩成 .zip 再安装。';

  @override
  String get pluginEmptyTitle => '还没有安装插件';

  @override
  String get pluginEmptyHint => '插件可以添加歌词、封面、音源等能力；安装后会保存在应用的插件目录里。';

  @override
  String get pluginLoadFailed => '读取插件列表失败';

  @override
  String get pluginRetry => '重试';

  @override
  String get pluginRefresh => '刷新';

  @override
  String get pluginEnabled => '已启用';

  @override
  String get pluginDisabled => '已停用';

  @override
  String get pluginRemove => '移除插件';

  @override
  String get pluginRemoveTitle => '移除插件？';

  @override
  String pluginRemoveBody(String name) {
    return '将删除“$name”及其插件数据，此操作不可撤销。';
  }

  @override
  String get pluginCancel => '取消';

  @override
  String get pluginConfirmRemove => '移除';

  @override
  String get pluginRemoved => '插件已移除';

  @override
  String get pluginRemoveFailed => '移除插件失败';

  @override
  String get pluginActionFailed => '操作失败';

  @override
  String get pluginManifestError => '清单错误';

  @override
  String get pluginInvalidManifest => '清单无效';

  @override
  String get pluginDetails => '详情与设置';

  @override
  String get pluginInfo => '信息';

  @override
  String get pluginVersion => '版本';

  @override
  String get pluginKind => '类型';

  @override
  String get pluginRuntime => '运行时';

  @override
  String get pluginAuthor => '作者';

  @override
  String get pluginHomepage => '主页';

  @override
  String get pluginDirectory => '目录';

  @override
  String get pluginEntry => '入口文件';

  @override
  String get pluginPermissions => '权限';

  @override
  String get pluginNoPermissions => '无额外权限';

  @override
  String get pluginNetwork => '网络';

  @override
  String get pluginRequestHeaders => '请求头';

  @override
  String get pluginProcess => '外部程序';

  @override
  String get pluginWebSignIn => '网页登录';

  @override
  String get pluginStorage => '存储';

  @override
  String get pluginSettings => '插件设置';

  @override
  String get pluginNoSettings => '这个插件没有可配置的设置项。';

  @override
  String get pluginSettingsLoadFailed => '读取插件设置失败';

  @override
  String get pluginSaveSettings => '保存设置';

  @override
  String get pluginSettingsSaved => '插件设置已保存';

  @override
  String get pluginSettingsFailed => '保存插件设置失败';

  @override
  String get pluginSecretKept => '留空保留已保存的值';

  @override
  String get pluginSecretSaved => '已保存（不会回显）';

  @override
  String get pluginSettingKey => '设置键';

  @override
  String get pluginHelp => '帮助';

  @override
  String get pluginPluginDir => '本地插件文件夹';

  @override
  String get pluginPluginDirHint => '把插件文件夹或 .zip 放到这里也可以在下次启动时被扫描到。';

  @override
  String get pluginCopyPath => '复制路径';

  @override
  String get pluginCopied => '已复制';

  @override
  String get pluginOpenInExplorer => '在资源管理器中打开';

  @override
  String get pluginClose => '关闭';

  @override
  String get pluginSettingsEmpty => '这个插件没有声明设置项';

  @override
  String get pluginCheckUpdates => '检查插件更新';

  @override
  String get pluginSignature => '清单签名';

  @override
  String get pluginVerifySignature => '使用受信公钥验签';

  @override
  String get podcastTitle => '播客';

  @override
  String get podcastEyebrow => '播客';

  @override
  String get podcastTabSubscriptions => '订阅';

  @override
  String get podcastTabDiscover => '发现';

  @override
  String get podcastSearchHint => '搜索播客，或粘贴 RSS 链接';

  @override
  String get podcastClear => '清除';

  @override
  String get podcastRefresh => '刷新';

  @override
  String get podcastRefreshAll => '刷新全部订阅';

  @override
  String get podcastRetry => '重试';

  @override
  String get podcastRegion => '地区';

  @override
  String get podcastAllGenres => '全部';

  @override
  String get podcastTopCharts => '排行榜';

  @override
  String get podcastSearchResults => '搜索结果';

  @override
  String get podcastAddByUrl => '通过 RSS 地址添加';

  @override
  String get podcastAddByUrlBody => '支持 RSS / Atom 地址与 feed:// 链接。';

  @override
  String get podcastAdd => '添加';

  @override
  String get podcastCancel => '取消';

  @override
  String get podcastImportOpml => '导入 OPML';

  @override
  String get podcastExportOpml => '导出 OPML';

  @override
  String get podcastRadio => '网络电台';

  @override
  String get podcastMore => '更多';

  @override
  String get podcastSubscribe => '订阅';

  @override
  String get podcastSubscribed => '已订阅';

  @override
  String get podcastUnsubscribe => '取消订阅';

  @override
  String get podcastSubscribedDone => '已订阅';

  @override
  String get podcastUnsubscribedDone => '已取消订阅';

  @override
  String get podcastMarkPlayed => '标记为已播放';

  @override
  String get podcastMarkUnplayed => '标记为未播放';

  @override
  String get podcastMarkAllPlayed => '全部标记为已播放';

  @override
  String get podcastPlayed => '已播放';

  @override
  String get podcastPlay => '播放';

  @override
  String get podcastResume => '继续';

  @override
  String get podcastOpenLink => '复制单集链接';

  @override
  String get podcastLinkCopied => '已复制链接';

  @override
  String get podcastContinueListening => '继续收听';

  @override
  String get podcastLatestEpisodes => '最新单集';

  @override
  String get podcastMySubscriptions => '我的订阅';

  @override
  String get podcastEpisodes => '单集';

  @override
  String get podcastLoadMore => '加载更多';

  @override
  String get podcastSubscriptionsEmpty => '还没有订阅播客';

  @override
  String get podcastSubscriptionsEmptyBody =>
      '去「发现」看看排行榜，或者搜索、粘贴 RSS 地址添加节目。也可以导入其他播客应用导出的 OPML。';

  @override
  String get podcastGoDiscover => '去发现';

  @override
  String get podcastSearchEmpty => '没有找到节目';

  @override
  String get podcastSearchEmptyBody => '换一个关键词试试，或直接粘贴节目的 RSS 地址。';

  @override
  String get podcastChartEmpty => '这个地区暂时没有排行榜数据';

  @override
  String get podcastEpisodesEmpty => '这个节目还没有可播放的单集';

  @override
  String get podcastLoadFailed => '播客加载失败';

  @override
  String get podcastNetworkHint => '检查网络连接；节目内容来自节目自己的 RSS。';

  @override
  String get podcastActionFailed => '操作失败';

  @override
  String get podcastOpening => '正在读取节目…';

  @override
  String podcastExported(String name) {
    return '已保存 $name';
  }

  @override
  String podcastUnplayedCount(int n) {
    return '$n 集未听';
  }

  @override
  String podcastEpisodeCount(int n) {
    return '$n 集';
  }

  @override
  String podcastLastError(String e) {
    return '上次刷新失败：$e';
  }

  @override
  String get podcastRegionCn => '中国大陆';

  @override
  String get podcastRegionHk => '香港';

  @override
  String get podcastRegionTw => '台湾地区';

  @override
  String get podcastRegionSg => '新加坡';

  @override
  String get podcastRegionMy => '马来西亚';

  @override
  String get podcastRegionUs => '美国';

  @override
  String get podcastRegionGb => '英国';

  @override
  String get podcastRegionCa => '加拿大';

  @override
  String get podcastRegionAu => '澳大利亚';

  @override
  String get podcastRegionJp => '日本';

  @override
  String get podcastRegionKr => '韩国';

  @override
  String get podcastRegionDe => '德国';

  @override
  String get podcastRegionFr => '法国';

  @override
  String get podcastRegionEs => '西班牙';

  @override
  String get podcastRegionIt => '意大利';

  @override
  String get podcastRegionBr => '巴西';

  @override
  String get podcastRegionIn => '印度';

  @override
  String get podcastGenre1321 => '商业';

  @override
  String get podcastGenre1318 => '科技';

  @override
  String get podcastGenre1324 => '社会与文化';

  @override
  String get podcastGenre1303 => '喜剧';

  @override
  String get podcastGenre1489 => '新闻';

  @override
  String get podcastGenre1304 => '教育';

  @override
  String get podcastGenre1487 => '历史';

  @override
  String get podcastGenre1301 => '艺术';

  @override
  String get podcastGenre1309 => '电视与电影';

  @override
  String get podcastGenre1310 => '音乐';

  @override
  String get podcastGenre1533 => '科学';

  @override
  String get podcastGenre1512 => '健康';

  @override
  String get podcastGenre1502 => '休闲';

  @override
  String get podcastGenre1305 => '儿童与家庭';

  @override
  String get podcastGenre1488 => '真实罪案';

  @override
  String get podcastGenre1483 => '小说';

  @override
  String get podcastGenre1545 => '体育';

  @override
  String get podcastGenre1314 => '宗教与灵修';

  @override
  String get connectTitle => '在其他设备上播放';

  @override
  String get connectThisDevice => '这台设备';

  @override
  String get connectListening => '正在监听，局域网里的设备可以连过来';

  @override
  String get connectNotListening => '没有在监听';

  @override
  String get connectPortLabel => '端口';

  @override
  String get connectRenamed => '改个名字';

  @override
  String get connectRenameTitle => '这台设备叫什么';

  @override
  String get connectRenameHint => '别的设备上会显示这个名字';

  @override
  String get connectAllowControl => '允许其他设备控制这台设备';

  @override
  String get connectAllowControlHint => '关掉后会停止广播，并断开已经连上的设备';

  @override
  String get connectControlledBy => '正在被控制';

  @override
  String get connectIncomingPairing => '配对请求';

  @override
  String get connectIncomingPairingBody => '在下面这台设备上输入这个配对码：';

  @override
  String get connectPairingCode => '配对码';

  @override
  String get connectClose => '关闭';

  @override
  String get connectPaired => '已配对';

  @override
  String get connectNearby => '局域网里的设备';

  @override
  String get connectNearbyHint => '两台设备都要打开 Lekis，并且连同一个网络';

  @override
  String get connectNoDevices => '还没发现设备。可以先在另一台设备上打开 Lekis，或者按地址添加。';

  @override
  String get connectSearching => '正在查找…';

  @override
  String get connectPair => '配对';

  @override
  String get connectConnect => '连接';

  @override
  String get connectDisconnect => '断开';

  @override
  String get connectForget => '忘记';

  @override
  String get connectConnected => '已连接';

  @override
  String get connectOffline => '不在线';

  @override
  String get connectPlayHere => '在这台设备上播放';

  @override
  String get connectRemote => '遥控';

  @override
  String get connectAddByAddress => '按地址添加';

  @override
  String get connectAddByAddressHint => '组播被路由器挡住时，用手动填 IP 和端口';

  @override
  String get connectHost => '地址';

  @override
  String get connectHostHint => '例如 192.168.1.20';

  @override
  String get connectPort => '端口';

  @override
  String get connectAdd => '添加';

  @override
  String get connectCancel => '取消';

  @override
  String get connectPairTitle => '在这台设备上配对';

  @override
  String get connectPairBody => '对方屏幕上会显示一个 6 位配对码，输进来就完成配对：';

  @override
  String get connectPairCodeLabel => '配对码';

  @override
  String get connectPairConfirm => '完成配对';

  @override
  String get connectPairRetry => '配对码不对，再试一次';

  @override
  String get connectPairFailed => '配对失败';

  @override
  String get connectUnreachable =>
      '连不上这台设备：请在它上面打开 Lekis（手机要在前台或正在播放），并确认两台设备在同一个网络';

  @override
  String get connectTransferTitle => '在这台设备上播放';

  @override
  String get connectTransferBody => '把当前的队列和进度交给它，本机暂停。';

  @override
  String get connectNothingPlaying => '现在没有在播放的歌';

  @override
  String get connectTransferDone => '已经在另一台设备上播放';

  @override
  String get connectTransferPartial => '部分曲目对方拿不到，已跳过';

  @override
  String get connectTransferFailed => '转移失败';

  @override
  String get connectNoDevicesToPlay => '还没有配对好的设备';

  @override
  String get connectDevices => '设备';

  @override
  String get connectPickerTooltip => '在其他设备上播放';

  @override
  String get connectPickerTitle => '在哪台设备上播放';

  @override
  String get connectPickerHint => '点一台设备，把现在的播放交给它；点右边的遥控按钮只控制它，不转移。';

  @override
  String get connectPickerEmpty =>
      '局域网里还没发现别的 Lekis。在另一台设备上打开 Lekis（同一个网络），它就会出现在这里。';

  @override
  String get connectThisDeviceNow => '正在这台设备上播放';

  @override
  String get connectBackToThisDevice => '回到这台设备';

  @override
  String get connectControlOnly => '遥控';

  @override
  String get connectNotPaired => '未配对';

  @override
  String get connectPlayingOn => '正在播放于';

  @override
  String get connectNothingOnRemote => '那台设备现在没有在播放';

  @override
  String get connectUpNext => '接下来';

  @override
  String get connectVolume => '音量';

  @override
  String get connectStopControlling => '停止遥控';

  @override
  String get connectRemoteOffline => '和那台设备的连接断开了';

  @override
  String connectPlayingOnDevice(String name) {
    return '正在 $name 上播放';
  }

  @override
  String get connectCastSectionTitle => 'Chromecast / DLNA 音箱';

  @override
  String get connectCastRefresh => '重新扫描投放设备';

  @override
  String get connectCastScanning => '正在搜索局域网内的 Chromecast 与 DLNA 设备…';

  @override
  String get connectCastEmpty =>
      '未发现 Chromecast 或 DLNA 音箱/功放，请确认在同一局域网内并点右上角刷新。';

  @override
  String connectCastActiveOn(String name) {
    return '正在投放到 $name';
  }

  @override
  String get connectCastStop => '停止投放';

  @override
  String get connectCastNothingPlaying => '请先选择一首歌曲开始播放，再投放到音箱';

  @override
  String get connectCastFailed => '投放失败';

  @override
  String get connectSpatialTitle => '多设备空间声场';

  @override
  String get connectSpatialBetaNotice =>
      'Beta 测试功能：局域网多设备同步仍在持续优化，若略有回声可用下方延迟滑块微调。';

  @override
  String get connectSpatialSubtitle => '把多台设备组合成左右声道、2.1 或空间环绕音箱阵';

  @override
  String get connectSpatialStageHint => '拖动节点调整方位，点击节点发定位测试音';

  @override
  String get connectSpatialFront => '前';

  @override
  String get connectSpatialRear => '后';

  @override
  String get connectSpatialLeft => '左';

  @override
  String get connectSpatialRight => '右';

  @override
  String connectSpatialActiveHost(int count) {
    return '空间声场运行中 · $count 台设备';
  }

  @override
  String get connectSpatialMemberWaiting => '等待主控设备播放…';

  @override
  String get connectSpatialAdjust => '调整声场';

  @override
  String get connectSpatialDisband => '解散声场';

  @override
  String get connectSpatialLeave => '退出声场';

  @override
  String connectSpatialStartWithCount(int count) {
    return '启动声场（$count 台设备）';
  }

  @override
  String get connectSpatialApply => '应用更改';

  @override
  String get connectSpatialLocate => '定位音';

  @override
  String get connectSpatialSyncClick => '同步校准音';

  @override
  String get connectSpatialSyncClickHint => '已向全部设备发送同步节拍音，若听到重音可微调下方延迟滑块';

  @override
  String get connectSpatialGain => '声道音量';

  @override
  String get connectSpatialDelay => '延迟校准';

  @override
  String get connectSpatialDevicesHeader => '参与设备与声道微调';

  @override
  String get connectSpatialEmptyHint =>
      '在另一台设备上打开同一局域网下的 Lekis，即可勾选组建立体声或空间环绕。';

  @override
  String get connectSpatialNeedDevices => '请至少勾选一台设备参与声场';

  @override
  String get connectSpatialFailed => '声场编组操作失败';

  @override
  String get connectSpatialConnecting => '连接流中…';

  @override
  String get connectSpatialSynced => '已同步';

  @override
  String get connectSpatialRoleLabelTitle => '声道角色';

  @override
  String get playlistOk => '确定';

  @override
  String get playlistCancel => '取消';

  @override
  String get playlistSave => '保存';

  @override
  String get playlistDelete => '删除';

  @override
  String get playlistCreate => '创建';

  @override
  String get playlistClose => '关闭';

  @override
  String get playlistOpen => '打开';

  @override
  String get playlistRename => '重命名';

  @override
  String get playlistRetry => '重试';

  @override
  String get playlistPlay => '播放';

  @override
  String get playlistNameLabel => '歌单名称';

  @override
  String get playlistNameEmpty => '名称不能为空';

  @override
  String get playlistDeleteTitle => '删除歌单？';

  @override
  String playlistDeleteSmartBody(String name) {
    return '“$name”和它的规则会被删除，曲目文件不受影响。';
  }

  @override
  String playlistDeleteBody(String name) {
    return '“$name”会被删除，曲目文件不受影响。';
  }

  @override
  String playlistActionFailed(String e) {
    return '操作失败：$e';
  }

  @override
  String playlistDeleted(String name) {
    return '已删除“$name”';
  }

  @override
  String get playlistRenameTitle => '重命名歌单';

  @override
  String get playlistDuplicate => '复制歌单';

  @override
  String get playlistDuplicateTitle => '复制为歌单';

  @override
  String playlistDuplicateName(String name) {
    return '$name 副本';
  }

  @override
  String get playlistDuplicating => '正在复制歌单';

  @override
  String playlistDuplicated(String name, int count) {
    return '已复制 $count 首到「$name」';
  }

  @override
  String playlistDuplicatedSmart(String name) {
    return '已复制智能歌单「$name」';
  }

  @override
  String get playlistDuplicateSmartUnsupported => '智能歌单不能直接复制为普通歌单';

  @override
  String get playlistMergePlaylist => '合并其他歌单';

  @override
  String get playlistMergePickTitle => '选择要合并的歌单';

  @override
  String playlistMergeBody(String name, int count) {
    return '把「$name」的 $count 首曲目追加到当前歌单末尾。';
  }

  @override
  String get playlistMergeAction => '合并';

  @override
  String get playlistMergeNoOthers => '没有其他可合并的歌单';

  @override
  String get playlistMergeSmartTarget => '智能歌单不能直接合并曲目';

  @override
  String get playlistMergingPlaylist => '正在合并歌单';

  @override
  String get playlistCopyPlaylist => '复制歌单';

  @override
  String playlistCopiedPlaylist(int n) {
    return '已复制歌单（$n 首）';
  }

  @override
  String get playlistNothingToCopy => '歌单里没有可复制的曲目';

  @override
  String playlistCopyPlaylistFailed(String e) {
    return '复制歌单失败：$e';
  }

  @override
  String get playlistCopyTrackList => '复制曲目列表';

  @override
  String playlistCopiedTrackList(int n) {
    return '已复制曲目列表（$n 首）';
  }

  @override
  String get playlistNoTracksToCopy => '没有可复制的曲目';

  @override
  String playlistCopyTracksFailed(String e) {
    return '复制失败：$e';
  }

  @override
  String get playlistSaveAsPlaylist => '保存为歌单';

  @override
  String get playlistSavingPlaylist => '正在保存歌单';

  @override
  String get playlistNoTracksToSave => '没有可保存的曲目';

  @override
  String get playlistSavePlaylistEmpty => '没有曲目保存成功';

  @override
  String get playlistRemoveDuplicates => '移除重复曲目';

  @override
  String get playlistRemoveDuplicatesTitle => '移除重复曲目？';

  @override
  String playlistRemoveDuplicatesBody(int count) {
    return '将移除 $count 个重复条目，每个曲目保留第一次出现。';
  }

  @override
  String get playlistRemovingDuplicates => '正在移除重复曲目';

  @override
  String get playlistNoDuplicates => '没有重复曲目';

  @override
  String get playlistRemoveMissing => '清理缺失曲目';

  @override
  String get playlistRemoveMissingTitle => '清理缺失曲目？';

  @override
  String playlistRemoveMissingBody(int count) {
    return '将移除 $count 个无法解析的条目，其他曲目保持不变。';
  }

  @override
  String get playlistRemovingMissing => '正在清理缺失曲目';

  @override
  String get playlistNoMissing => '没有缺失曲目';

  @override
  String get playlistSelectEntries => '批量选择';

  @override
  String get playlistRemoveSelected => '移除选中';

  @override
  String playlistRemoveSelectedTitle(int count) {
    return '移除选中的 $count 首？';
  }

  @override
  String playlistRemoveSelectedBody(int count) {
    return '将从歌单移除 $count 个条目，曲目文件不受影响。';
  }

  @override
  String get playlistSelectionExpired => '选中的条目已经变化，请重新选择';

  @override
  String get playlistRemovingSelected => '正在移除选中曲目';

  @override
  String get playlistSortPlaylist => '排序歌单';

  @override
  String get playlistSortByTitle => '按标题';

  @override
  String get playlistSortByArtist => '按艺人';

  @override
  String get playlistSortByAlbum => '按专辑';

  @override
  String get playlistSortByAdded => '按添加时间';

  @override
  String get playlistSortByDuration => '按时长';

  @override
  String get playlistReverseOrder => '反转顺序';

  @override
  String get playlistShuffleOrder => '随机顺序';

  @override
  String get playlistShufflePlay => '随机播放';

  @override
  String get playlistSearchPlaylist => '搜索歌单';

  @override
  String get playlistClearSearch => '清除';

  @override
  String get playlistNoMatchingTracks => '没有匹配的歌曲';

  @override
  String get playlistSortConfirmTitle => '排序歌单？';

  @override
  String playlistSortConfirmBody(String label) {
    return '将按「$label」重新排列并保存顺序。';
  }

  @override
  String get playlistSortingPlaylist => '正在排序歌单';

  @override
  String get playlistSortedPlaylist => '歌单已排序';

  @override
  String playlistSortPartial(int failed) {
    return '排序完成，$failed 首移动失败';
  }

  @override
  String get playlistNothingToSort => '没有可排序的曲目';

  @override
  String get playlistAlreadySorted => '歌单已经是这个顺序';

  @override
  String get playlistSmartSubtitle => '智能歌单 · 规则实时求值';

  @override
  String get playlistKindSmart => '智能';

  @override
  String get playlistKindPlaylist => '歌单';

  @override
  String playlistCreatedAndAdded(String name) {
    return '已新建“$name”并添加';
  }

  @override
  String playlistAddedTo(String name) {
    return '已添加到“$name”';
  }

  @override
  String playlistAlreadyIn(String name) {
    return '“$name”里已经有这首歌了';
  }

  @override
  String playlistAddFailed(String e) {
    return '添加失败：$e';
  }

  @override
  String playlistCreateFailed(String e) {
    return '创建失败：$e';
  }

  @override
  String playlistLoadFailed(String e) {
    return '加载失败：$e';
  }

  @override
  String get playlistNewPlaylist => '新建歌单';

  @override
  String get playlistNewSmartPlaylist => '新建智能歌单';

  @override
  String get playlistCreateAndAdd => '创建并添加';

  @override
  String get playlistAddToPlaylist => '添加到歌单';

  @override
  String get playlistAddingTracks => '正在添加到歌单';

  @override
  String get playlistNewShort => '新建';

  @override
  String get playlistNoPlaylistsCreate => '还没有歌单，先新建一个吧';

  @override
  String get playlistSmartNotAddable => '智能歌单由规则管理，不能手动添加';

  @override
  String get playlistMyPlaylists => '我的歌单';

  @override
  String get playlistImportPlaylist => '导入歌单';

  @override
  String get playlistListLoadFailed => '歌单加载失败';

  @override
  String get playlistPlaylistActions => '歌单操作';

  @override
  String get playlistEditRules => '编辑规则';

  @override
  String get playlistEmptyTitle => '还没有歌单';

  @override
  String get playlistEmptyMessage => '新建普通歌单，或者用规则建一个智能歌单';

  @override
  String playlistPlaylistLoadFailed(String e) {
    return '歌单加载失败：$e';
  }

  @override
  String playlistEntriesLoadFailed(String e) {
    return '条目加载失败：$e';
  }

  @override
  String playlistRulesEvalFailed(String e) {
    return '规则求值失败：$e';
  }

  @override
  String get playlistDownloadPlaylist => '下载歌单';

  @override
  String get playlistExportPlaylist => '导出歌单';

  @override
  String get playlistDeletePlaylist => '删除歌单';

  @override
  String get playlistTrackUnavailable => '（曲目暂时不可用）';

  @override
  String get playlistMoveUp => '上移';

  @override
  String get playlistMoveDown => '下移';

  @override
  String get playlistMoveToTop => '移到顶部';

  @override
  String get playlistMoveToBottom => '移到底部';

  @override
  String get playlistEntryActions => '条目操作';

  @override
  String get playlistRemoveFromPlaylist => '从歌单移除';

  @override
  String get playlistSmartEmpty => '规则还没有匹配到歌曲';

  @override
  String get playlistStaticEmpty => '歌单是空的，从歌曲行菜单里添加';

  @override
  String get playlistImportSummaryEmpty => '文件里没有条目，已创建空歌单。';

  @override
  String get playlistImportedName => '导入的歌单';

  @override
  String get playlistSmartNotExportable => '智能歌单没有固定条目，不能导出';

  @override
  String get playlistM3uSubtitle => '兼容大多数播放器、车载和 NAS';

  @override
  String get playlistXspfSubtitle => 'XML 格式，保留艺人和标题元数据';

  @override
  String playlistExportFormat(String format) {
    return '导出 $format';
  }

  @override
  String get playlistM3uExportHint =>
      '文件是 UTF-8 编码的 .m3u8，可以复制后粘贴到别处，或直接保存到设备。';

  @override
  String get playlistXspfExportHint =>
      '文件是 UTF-8 编码的 .xspf（XML），适合保留艺人/标题并导入其他播放器。';

  @override
  String get playlistCopy => '复制';

  @override
  String get playlistSaveFile => '保存文件';

  @override
  String playlistSaved(String fileName) {
    return '已保存 $fileName';
  }

  @override
  String get playlistPickPlaylistFile => '选择播放列表';

  @override
  String get playlistImportNoContent => '请选择歌单文件或粘贴内容';

  @override
  String get playlistChooseFile => '选择文件';

  @override
  String get playlistPasteFromClipboard => '从剪贴板粘贴';

  @override
  String get playlistImportHint =>
      '把 .m3u / .m3u8 / .xspf 的内容粘贴到这里，或者点上面的“选择文件”';

  @override
  String get playlistImporting => '导入中…';

  @override
  String get playlistImport => '导入';

  @override
  String get playlistImportDone => '导入完成';

  @override
  String playlistImportCounts(int matched, int unmatched) {
    return '匹配 $matched 首 · 未匹配 $unmatched 个';
  }

  @override
  String get playlistUnmatchedPaths => '未匹配的路径';

  @override
  String get playlistOpenPlaylist => '打开歌单';

  @override
  String get playlistSmartRulesTitle => '智能歌单规则';

  @override
  String get playlistRulesIntro => '条件在核心里实时求值；同一分组内 AND / OR 可以任意嵌套。';

  @override
  String get playlistSaveRules => '保存规则';

  @override
  String get playlistCondition => '条件';

  @override
  String get playlistNot => '取反（NOT）';

  @override
  String get playlistMatchAll => '全部满足 AND';

  @override
  String get playlistMatchAny => '任意满足 OR';

  @override
  String get playlistDeleteGroup => '删除分组';

  @override
  String get playlistEmptyOr => '空 OR 组匹配不到任何歌曲';

  @override
  String get playlistEmptyAnd => '空 AND 组不过滤（匹配全部歌曲）';

  @override
  String get playlistAddCondition => '添加条件';

  @override
  String get playlistAddOrGroup => '添加 OR 分组';

  @override
  String get playlistAnyHolds => '组内任意一条成立即可';

  @override
  String get playlistAllHold => '组内全部条件都要成立';

  @override
  String get playlistField => '字段';

  @override
  String get playlistDeleteCondition => '删除条件';

  @override
  String get playlistValue => '值';

  @override
  String get playlistValueList => '值（逗号分隔）';

  @override
  String get playlistYes => '是';

  @override
  String get playlistNo => '否';

  @override
  String get playlistMin => '最小值';

  @override
  String get playlistMax => '最大值';

  @override
  String get playlistOtherSettings => '其他设置';

  @override
  String get playlistLimitLabel => '最多多少首（留空 = 不限，最大 5000）';

  @override
  String get playlistSort => '排序';

  @override
  String get playlistSortDefault => '默认';

  @override
  String get playlistDescending => '倒序';

  @override
  String playlistRulesInvalid(String e) {
    return '规则无效：$e';
  }

  @override
  String get playlistPreviewing => '正在预览…';

  @override
  String get playlistSyncFromServer => '同步服务器歌单';

  @override
  String get playlistSyncFromServerTitle => '选择要同步的媒体服务器';

  @override
  String get playlistSyncFromServerHint => '拉取服务器上的歌单并在本地建立双向同步关联。';

  @override
  String get playlistSyncAllServers => '同步全部媒体服务器';

  @override
  String get playlistNoMediaServers =>
      '尚未添加 OpenSubsonic / Jellyfin / Emby / Plex 媒体服务器';

  @override
  String get playlistPushToServer => '推送到媒体服务器';

  @override
  String get playlistPushToServerTitle => '推送歌单到媒体服务器';

  @override
  String playlistPushToServerHint(String name) {
    return '将在所选媒体服务器上创建「$name」并建立双向写回绑定（仅包含属于该服务器的曲目）。';
  }

  @override
  String playlistPushedPlaylistToServer(String name, String server) {
    return '已将「$name」推送至「$server」并建立双向同步';
  }

  @override
  String get settingsTitle => '设置';

  @override
  String get settingsGroupMusic => '音乐';

  @override
  String get settingsGroupGeneral => '通用';

  @override
  String get settingsGroupMore => '更多';

  @override
  String get settingsPlaybackHint => '输出设备、无缝播放、均衡器、睡眠定时';

  @override
  String get settingsAppearanceHint => '主题、语言、播放页样式与歌词';

  @override
  String get settingsAppearanceHintDesktop => '主题、语言、播放页样式与歌词';

  @override
  String get settingsSearchHint => '查找设置';

  @override
  String get settingsSearchEmpty => '没有匹配的设置';

  @override
  String get settingsLyrics => '歌词';

  @override
  String get settingsLyricsHint => '歌词样式和舞台效果';

  @override
  String get settingsOrganize => '整理资料库';

  @override
  String get settingsOrganizeHint => '资料库检查和待确认的补全';

  @override
  String get settingsAdvanced => '高级';

  @override
  String get settingsAdvancedHint => '独占输出、ReplayGain、听歌记录、备份、日志';

  @override
  String get settingsPluginsHint => '管理插件、默认社区目录与插件源';

  @override
  String get settingsAboutHint => '版本、作者、问题反馈与项目信息';

  @override
  String get settingsSourcesNone => '还没有音源，从这里添加音乐文件夹';

  @override
  String get settingsSetupTitle => '先把音乐加进来';

  @override
  String get settingsSetupBody =>
      '添加这台设备上的音乐文件夹，或者连接 NAS / 媒体服务器。Lekis 会自动扫描并整理。';

  @override
  String get settingsSetupAction => '添加音乐';

  @override
  String get settingsNormalize => '音量平衡';

  @override
  String get settingsNormalizeHint => '让不同歌曲的响度更接近（ReplayGain）';

  @override
  String get settingsAudioOutput => '音频输出';

  @override
  String get settingsServicesGroup => '服务与扩展';

  @override
  String get settingsScrobbleHint => '把听过的歌上报到 Last.fm / ListenBrainz';

  @override
  String get settingsDataGroup => '数据';

  @override
  String get settingsPlayback => '播放';

  @override
  String get settingsOutputDevice => '输出设备';

  @override
  String get settingsSystemDefault => '跟随系统默认';

  @override
  String settingsDefaultSuffix(String name) {
    return '$name（默认）';
  }

  @override
  String get settingsNoDevices => '没有找到可用的输出设备';

  @override
  String get settingsRefreshDevices => '刷新设备列表';

  @override
  String get settingsOutputMode => '输出模式';

  @override
  String get settingsModeShared => '共享';

  @override
  String get settingsModeExclusive => '独占';

  @override
  String get settingsModeSharedHint => '和其他应用一起出声，系统会混音并可能重采样。';

  @override
  String get settingsModeExclusiveHint =>
      '独占输出设备，音频不经系统混音、按原始采样率直送（比特完美）。独占播放时音量与 ReplayGain 不生效；播放期间其他应用将无法出声。';

  @override
  String get settingsExclusiveUnsupported => '当前设备不支持独占模式';

  @override
  String get settingsUsbBitPerfect => 'USB DAC 比特完美直出';

  @override
  String get settingsUsbBitPerfectHint =>
      '绕过系统混音器，按原始采样率和位深直送 USB DAC（优先使用 Android 14+ 原生比特完美混音器，系统未提供时自动启用底层 USB Audio UAC1/UAC2 直出驱动）。直出时播放器音量、ReplayGain、均衡器和淡入淡出不生效，也没有无缝播放。';

  @override
  String get settingsUsbStatus => '直出状态';

  @override
  String get settingsUsbStatusUnavailable => '此平台不支持';

  @override
  String get settingsUsbStatusNoDevice => '没有连接 USB 音频设备，正在使用普通输出';

  @override
  String settingsUsbStatusOldAndroid(int sdk) {
    return '需要 Android 14 或更高（当前 API $sdk），正在使用普通输出';
  }

  @override
  String settingsUsbStatusUnsupported(String device) {
    return '$device 不支持比特完美输出，正在使用普通输出';
  }

  @override
  String settingsUsbStatusReady(String device) {
    return '已就绪：$device，下一首开始直出';
  }

  @override
  String settingsUsbStatusActive(String device, String format) {
    return '正在直出：$device · $format';
  }

  @override
  String settingsUsbStatusFailed(String reason) {
    return '直出失败，本曲使用普通输出：$reason';
  }

  @override
  String get settingsUsbUnknownDevice => 'USB 设备';

  @override
  String settingsUsbContainer(int bits) {
    return '设备 $bits 位容器';
  }

  @override
  String get settingsUsbBypassedNote => '音量、ReplayGain、均衡器、淡入淡出已旁路；无缝播放不可用。';

  @override
  String get settingsUsbMixerDefaultNote =>
      '已按文件采样率锁定 USB 混音器。播放器里的音量、ReplayGain、均衡器和淡入淡出被旁路。手机没有声明比特完美透传，系统音量可能仍然生效。';

  @override
  String get settingsUsbResampledNote =>
      '这首的采样率不在设备列表里，已锁定到列表中的整数倍并在解码时重采样。音量和均衡器仍然生效。这不是比特完美。';

  @override
  String get settingsUsbRateLockedNote =>
      '已锁定到设备列出的采样率，样本仍经过普通混音。音量和均衡器仍然生效。这不是比特完美。';

  @override
  String get settingsUsbRateLockReadyNote =>
      '这台设备没有声明比特完美混音器。播放时仍会把 DAC 锁到曲目采样率，或锁到它的整数倍。';

  @override
  String get settingsUsbPermissionNote =>
      '请在系统弹窗中授予 USB 访问权限以启用底层比特完美直出（保留 DAC 自身硬件音量；若此前取消过，可重新开关或拔插再次弹窗）。授权前会先回退到系统锁频输出。';

  @override
  String get settingsGapless => '无缝播放';

  @override
  String get settingsVideo => '视频播放';

  @override
  String get settingsVideoHint => '在曲目菜单显示“观看视频”；官方「视频播放」插件默认开启，关闭后隐藏整个入口';

  @override
  String get settingsGaplessHint => '去掉曲目之间的静音间隙，现场专辑和古典乐更连贯';

  @override
  String get settingsCrossfade => '交叉淡入淡出';

  @override
  String get settingsCrossfadeHint => '切歌时用等功率混音平滑过渡；同一张专辑连续播放时自动保持无缝';

  @override
  String get settingsCrossfadeOff => '关闭';

  @override
  String settingsCrossfadeSeconds(int s) {
    return '$s 秒';
  }

  @override
  String get settingsCrossfadeSmartSilence => '智能跳过尾声静音';

  @override
  String get settingsCrossfadeSmartSilenceHint =>
      '用 EBU R128 响度检测曲目末尾的长时间静音，提前触发淡入下一首';

  @override
  String get settingsReplayGain => 'ReplayGain 模式';

  @override
  String get settingsReplayGainHint =>
      '按文件里的 ReplayGain 信息统一响度：按曲目让每首一样响，按专辑保留专辑内的起伏';

  @override
  String get settingsRgTrack => '按曲目';

  @override
  String get settingsRgAlbum => '按专辑';

  @override
  String get settingsRgOff => '关闭';

  @override
  String get settingsSleepTimer => '睡眠定时';

  @override
  String get settingsSleepTimerHint => '到点自动暂停播放；只在本机生效。';

  @override
  String get settingsAppearance => '外观';

  @override
  String get settingsTheme => '主题';

  @override
  String get settingsThemeSystem => '跟随系统';

  @override
  String get settingsThemeLight => '浅色';

  @override
  String get settingsThemeDark => '深色';

  @override
  String get settingsThemeOled => '纯黑';

  @override
  String get settingsAccentColor => '强调色';

  @override
  String get settingsAccentColorHint => '选择应用内的高亮颜色，按钮、进度条和选中状态都会跟着变化';

  @override
  String get settingsThemeOledHint => '纯黑适合 OLED 屏幕，更省电';

  @override
  String get settingsLanguage => '语言';

  @override
  String get settingsLanguageHint => '切换界面语言（简体中文 / English），立即生效';

  @override
  String get settingsLanguageSystem => '跟随系统';

  @override
  String get settingsNowPlayingStyle => '播放页样式';

  @override
  String get settingsNowPlayingStyleHint => '切换正在播放页主视觉：经典封面、黑胶唱片（带旋转与唱臂）或复古磁带';

  @override
  String get settingsNowPlayingCover => '封面';

  @override
  String get settingsNowPlayingVinyl => '黑胶唱片';

  @override
  String get settingsNowPlayingCassette => '磁带';

  @override
  String get settingsTabBarStyle => '显示样式';

  @override
  String get settingsTabBarStyleHint =>
      '液态玻璃为悬浮导航、迷你播放器、索引条与胶囊按钮提供通透高光与弹簧动效；扁平更利落、开销更低。';

  @override
  String get settingsTabBarLiquid => '液态玻璃';

  @override
  String get settingsTabBarLiquidHint => '模糊 · 流动 · 弹簧';

  @override
  String get settingsTabBarFlat => '扁平';

  @override
  String get settingsTabBarFlatHint => '纯色 · 快速 · 低开销';

  @override
  String get settingsNavBarPosition => '导航栏位置';

  @override
  String get settingsNavBarPositionHint =>
      '默认底部居中悬浮；选左侧或右侧时静态按钮自动避让，横滑画廊可从玻璃下方穿过。';

  @override
  String get settingsNavBarBottom => '底部';

  @override
  String get settingsNavBarLeft => '左侧';

  @override
  String get settingsNavBarRight => '右侧';

  @override
  String get settingsLyricsStage => '歌词样式';

  @override
  String get settingsStyleEnsemble => '声部';

  @override
  String get settingsLyricsPresets => '歌词舞台预设';

  @override
  String get settingsLyricsStageHint => '经典逐行滚动，对页呈现相邻两句，声部按歌词标记展示对唱与和声。';

  @override
  String get settingsStyleClassic => '经典';

  @override
  String get settingsStyleFlow => '流动';

  @override
  String get settingsStyleSteps => '阶梯';

  @override
  String get settingsStyleTilt => '倾斜';

  @override
  String get settingsStyleFacing => '对页';

  @override
  String get settingsLyricsSparks => '火花';

  @override
  String get settingsLyricsSparksHint => '舞台样式下，唱到每个字时飞出细小的光点，最后一句更明显';

  @override
  String get settingsLyricsRuby => '注音歌词';

  @override
  String get settingsLyricsRubyHint =>
      '中文歌词在汉字上方标拼音；日文歌词可标假名或罗马音。本地计算、不联网；经典歌词视图生效';

  @override
  String get settingsLyricsFontSize => '歌词字号';

  @override
  String get settingsLyricsFontSizeHint => '调整正在播放歌词的字号，舞台和经典视图都会生效';

  @override
  String get settingsLyricsFontSmall => '小';

  @override
  String get settingsLyricsFontNormal => '标准';

  @override
  String get settingsLyricsFontLarge => '大';

  @override
  String get settingsLyricsFontXLarge => '特大';

  @override
  String get settingsLyricsTranslation => '显示歌词翻译';

  @override
  String get settingsLyricsTranslationHint => '歌词里带翻译/罗马音时在原文下方显示；关闭后只显示原文';

  @override
  String get settingsLyricsDialButton => '显示曲目刻度按钮';

  @override
  String get settingsLyricsDialButtonHint => '在播放页右上角显示进入曲目刻度的入口，默认隐藏';

  @override
  String get settingsLyricsSourceBadge => '显示歌词来源';

  @override
  String get settingsLyricsSourceBadgeHint =>
      '在歌词左下角显示来源和格式，例如「在线歌词 · LRC」，默认隐藏';

  @override
  String get settingsLyricsOffsetBar => '显示歌词偏移快捷条';

  @override
  String get settingsLyricsOffsetBarHint =>
      '在歌词右下角显示提前 / 延后 / 重置按钮，默认隐藏；「更多」菜单里仍可调整';

  @override
  String get settingsRubyOff => '关闭';

  @override
  String get settingsRubyPlain => '拼音';

  @override
  String get settingsRubyTone => '带声调';

  @override
  String get settingsRubyToneNum => '声调数字';

  @override
  String get settingsRubyKana => '日文假名';

  @override
  String get settingsRubyRomaji => '日文罗马音';

  @override
  String get settingsSystem => '系统';

  @override
  String get settingsDesktopTrayEnabled => '显示托盘图标';

  @override
  String get settingsDesktopTrayEnabledHint =>
      '在 Windows 通知区域显示 Lekis，可右键控制播放，双击恢复窗口。';

  @override
  String get settingsDesktopTrayCloseToTray => '关闭窗口时最小化到托盘';

  @override
  String get settingsDesktopTrayCloseToTrayHint =>
      '点关闭按钮只隐藏窗口，音乐继续播放；请从托盘菜单退出以结束进程。';

  @override
  String get settingsDesktopTrayNeedsIcon => '先启用托盘图标，隐藏窗口后才有入口恢复。';

  @override
  String get settingsLibrary => '资料库';

  @override
  String get settingsSources => '音源';

  @override
  String get settingsSourcesHint => '管理本地文件夹、NAS 和媒体服务器';

  @override
  String get settingsEnrichReview => '待确认的补全';

  @override
  String get settingsEnrichReviewHint => '检查自动找到的封面、歌词和标签';

  @override
  String get settingsLibraryHealth => '资料库检查';

  @override
  String get settingsLibraryHealthHint => '查找重复歌曲、缺失标签 / 封面 / 歌词和不可读文件';

  @override
  String get settingsUnifiedAutoMerge => '统一资料库自动合并';

  @override
  String get settingsUnifiedAutoMergeHint => '扫描完成后自动合并多个音源里的同一首歌，播放时优先选无损/本地源';

  @override
  String get settingsUnifiedMergeNow => '立即合并重复音源';

  @override
  String get settingsUnifiedMergeNowHint => '按标签或 Chromaprint 音频指纹扫描跨音源的同一首歌';

  @override
  String get settingsUnifiedMergeDialogTitle => '统一资料库合并';

  @override
  String get settingsUnifiedMergeDialogBody =>
      '将不同音源里的同一首歌合并为一条记录（已手动拆分的曲目不会被重新合并）。';

  @override
  String get settingsUnifiedMergeQuick => '快速标签合并';

  @override
  String get settingsUnifiedMergeQuickHint =>
      '按歌名、艺人、时长与 MusicBrainz ID 匹配，数秒内完成';

  @override
  String get settingsUnifiedMergeFingerprint => '深度音频指纹合并';

  @override
  String get settingsUnifiedMergeFingerprintHint =>
      '计算本地/已缓存文件的 Chromaprint 声学指纹，识别标签不一致的同一录音';

  @override
  String get settingsUnifiedMergeRunning => '正在扫描并合并…';

  @override
  String get settingsUnifiedMergeNone => '未发现可合并的跨源重复曲目';

  @override
  String get settingsStorageSection => '存储与缓存';

  @override
  String get settingsStorage => '存储管理';

  @override
  String get settingsStorageHint => '按类别查看空间占用、设置 NAS 流媒体缓存上限并一键清理';

  @override
  String get settingsStorageTotalUsed => '总占用空间';

  @override
  String get settingsStorageBreakdown => '空间分布';

  @override
  String get settingsStorageStreamCacheSection => 'NAS 流媒体播放缓存';

  @override
  String get settingsStorageStreamCacheLimit => '播放缓存上限';

  @override
  String get settingsStorageStreamCacheLimitHint =>
      '播放 NAS / 媒体服务器曲目时自动缓存到本地，断网时优先播已缓存的歌，超出上限按最近使用自动淘汰';

  @override
  String get settingsStorageLimitOff => '关闭缓存';

  @override
  String get settingsStorageCategoryArtwork => '封面与图片缓存';

  @override
  String get settingsStorageCategoryStreamCache => '流媒体播放缓存';

  @override
  String get settingsStorageCategoryOffline => '离线下载';

  @override
  String get settingsStorageCategoryOther => '其他临时缓存';

  @override
  String get settingsStorageCategoryDatabase => '资料库数据库';

  @override
  String get settingsStorageDatabaseHint => '保存曲库索引、歌单与设置，不支持清理';

  @override
  String get settingsStorageClear => '清理';

  @override
  String get settingsStorageClearAllCaches => '一键清理全部缓存';

  @override
  String get settingsStorageClearAllCachesHint =>
      '清理封面缓存、流媒体播放缓存与临时文件，保留离线下载和资料库';

  @override
  String settingsStorageCleared(String size) {
    return '已释放 $size 空间';
  }

  @override
  String get settingsStorageConfirmOfflineTitle => '清理全部离线下载？';

  @override
  String get settingsStorageConfirmOfflineBody =>
      '这会删除所有手动离线下载的本地音频副本，之后可在联网时重新下载。';

  @override
  String settingsStorageMemoryCacheHint(String mem) {
    return '含内存图片缓存 $mem';
  }

  @override
  String get settingsStorageRefresh => '刷新占用统计';

  @override
  String get settingsWriteEnrichSidecarsHint =>
      '在专辑/歌曲目录保存 cover.jpg、同名 .lrc 与 .lekis-meta.json（标签覆盖、歌词偏移与无匹配缓存），供其它设备直接复用；只读共享与媒体服务器自动跳过';

  @override
  String get settingsSidecarBackfillDone =>
      '已开启 · 封面/歌词与 .lekis-meta.json 会在补全和编辑后自动写入目录，已有结果已写回';

  @override
  String get settingsSidecarBackfillPending =>
      '已开启 · 正在或将在后台把已有补全结果写回目录（离线 NAS 会在下次启动自动重试）';

  @override
  String get settingsSidecarBackfillNowHint =>
      '把本机已补全的封面、歌词与标签修改补写到可写的本地和 NAS 目录，方便其它设备直接复用';

  @override
  String get settingsSidecarBackfillStarted => '已开始在后台写回侧车文件，只读共享会自动跳过';

  @override
  String get settingsWriteSharedIndexHint =>
      '扫完后在音源根目录保存 .lekis/index/ 标签缓存，其它设备首次扫同一 NAS 或移动硬盘时免重读音频文件';

  @override
  String settingsPendingCount(int n) {
    return '$n 条待确认';
  }

  @override
  String get settingsDownloads => '下载';

  @override
  String get settingsDownloadsHint => '离线缓存、下载队列和失败重试';

  @override
  String get settingsPlugins => '插件';

  @override
  String get settingsPluginsManage => '管理插件';

  @override
  String get settingsPluginsEmpty => '未安装插件';

  @override
  String get settingsPluginLoadFailed => '读取插件列表失败';

  @override
  String get settingsScrobbling => '听歌记录';

  @override
  String get settingsScrobbleEnable => '上报听歌记录';

  @override
  String get settingsScrobbleEnableHint =>
      '按 Last.fm 规则（超过 30 秒，且听满一半或 4 分钟）自动上报；断网时排队，联网后补报。';

  @override
  String get settingsScrobbleService => '服务';

  @override
  String get settingsScrobbleAccount => '账号与凭据';

  @override
  String get settingsScrobbleUsername => '用户名';

  @override
  String get settingsScrobbleNowPlaying => '发送“正在播放”';

  @override
  String get settingsScrobbleNowPlayingHint => '播放开始时把当前曲目显示在服务上';

  @override
  String get settingsScrobbleSave => '保存';

  @override
  String get settingsScrobbleTest => '测试连接';

  @override
  String get settingsScrobbleTesting => '正在测试…';

  @override
  String get settingsScrobbleSaved => '听歌记录设置已保存';

  @override
  String get settingsScrobbleTestOk => '连接正常';

  @override
  String get settingsScrobbleTestFailed => '连接测试失败';

  @override
  String get settingsScrobbleClearSecrets => '清除已保存的凭据';

  @override
  String get settingsScrobbleSecretKept => '留空保留已保存的值';

  @override
  String get settingsScrobbleNotConfigured => '缺少凭据，尚未启用上报';

  @override
  String get settingsScrobbleDisabled => '未启用';

  @override
  String get settingsScrobbleReady => '已就绪';

  @override
  String get settingsScrobbleLastSuccess => '最近成功';

  @override
  String get settingsBackup => '备份与恢复';

  @override
  String get settingsDiagnostics => '诊断';

  @override
  String get settingsDiagnosticLogs => '诊断日志';

  @override
  String get settingsDiagnosticLogsHint => '查看最近的核心日志并复制；敏感字段已自动打码';

  @override
  String get settingsAbout => '关于';

  @override
  String get settingsAppVersion => '应用版本';

  @override
  String get settingsCoreVersion => '核心版本';

  @override
  String get settingsAuthor => '作者';

  @override
  String get settingsGithubRepo => 'GitHub 仓库';

  @override
  String get settingsReportBug => '提交 Bug / 反馈建议';

  @override
  String get settingsReportBugHint => '附带诊断包，一键在 GitHub 提交问题或建议';

  @override
  String get settingsReportProblem => '反馈问题';

  @override
  String get settingsReportProblemIntro =>
      '诊断包只包含版本、界面配置和已脱敏的最近日志；不会自动上传。你可以先保存查看，再决定是否提交。';

  @override
  String get settingsReportProblemDescription => '问题描述（可选）';

  @override
  String get settingsReportProblemDescriptionHint =>
      '例如：播放某一首歌时歌词不显示。这里的内容会写进诊断包和 Issue。';

  @override
  String get settingsReportProblemIncludeDeviceId => '附带设备 ID';

  @override
  String get settingsReportProblemIncludeDeviceIdHint =>
      '默认关闭。设备 ID 只用于把同一台设备的多次反馈关联起来。';

  @override
  String get settingsReportProblemEnvironment => '将附带的环境信息';

  @override
  String get settingsReportProblemSaveBundle => '保存诊断包';

  @override
  String get settingsReportProblemOpenIssue => '在 GitHub 提交 Issue';

  @override
  String get settingsReportProblemSaveHint =>
      '保存后把 zip 拖进 GitHub Issue 的附件框即可。';

  @override
  String get settingsReportProblemSaved => '诊断包已保存';

  @override
  String get settingsReportProblemSaveFailed => '保存诊断包失败';

  @override
  String get settingsReportProblemIssueFallback => '无法打开浏览器，Issue 链接已复制';

  @override
  String get settingsReportProblemCopyEnvironment => '复制环境信息';

  @override
  String get settingsReportProblemCopied => '环境信息已复制';

  @override
  String get settingsCheckUpdates => '检查更新';

  @override
  String get settingsCheckUpdatesHint => '从 GitHub Releases 检测新版本并获取安装包';

  @override
  String get settingsCheckingUpdates => '正在检查更新…';

  @override
  String settingsUpToDate(String v) {
    return '已是最新版本（v$v）';
  }

  @override
  String settingsUpdateAvailableTitle(String v) {
    return '发现新版本 v$v';
  }

  @override
  String settingsUpdateAvailableSubtitle(String v) {
    return '新版本 v$v 可用，点击更新';
  }

  @override
  String settingsUpdateReadySubtitle(String v) {
    return 'v$v 已下载就绪，点击立即重启更新';
  }

  @override
  String get settingsDownloadUpdate => '立即下载升级';

  @override
  String get settingsDownloadAndUpdate => '下载并更新';

  @override
  String get settingsRestartToUpdate => '立即重启更新';

  @override
  String get settingsRestartingToUpdate => '正在重启并应用更新…';

  @override
  String get settingsUpdateReadyHint => '新版本已校验并解压完成，重启应用即可生效。';

  @override
  String get settingsVerifyingUpdate => '正在校验 SHA-256…';

  @override
  String get settingsExtractingUpdate => '正在解压更新包…';

  @override
  String get settingsDownloadingUpdate => '正在下载更新…';

  @override
  String get settingsLater => '稍后';

  @override
  String get settingsIgnoreUpdate => '忽略此版本';

  @override
  String get settingsRetry => '重试';

  @override
  String get settingsCancel => '取消';

  @override
  String get settingsViewReleasePage => '查看发布页';

  @override
  String get settingsUpdateCheckFailed => '检查更新失败，请稍后重试';

  @override
  String get settingsLicense => '开源协议';

  @override
  String get settingsNameOriginTitle => '名字由来';

  @override
  String get settingsNameOriginBody =>
      '灵感源自雷克斯兽（Lekismon / レキスモン）与雷克斯兔（Rex rabbit），希望它像月下奔跑的兔影一样轻盈、敏捷而通透。';

  @override
  String get settingsLinkCopiedFallback => '无法直接打开浏览器，已复制链接到剪贴板';

  @override
  String get settingsDeviceId => '设备 ID';

  @override
  String get settingsCopy => '复制';

  @override
  String get settingsCopied => '已复制';

  @override
  String get settingsUnavailable => '不可用';

  @override
  String get settingsSaveFailed => '保存设置失败';

  @override
  String get sourcesTitle => '音源';

  @override
  String get sourcesAddSource => '添加音源';

  @override
  String get sourcesEditSource => '编辑音源';

  @override
  String get sourcesEmptyTitle => '还没有音源';

  @override
  String get sourcesEmptyBody => '添加一个本地文件夹、NAS 共享或媒体服务器，Lekis 会自动整理你的音乐。';

  @override
  String get sourcesLoadFailed => '读取音源列表失败';

  @override
  String get sourcesRetry => '重试';

  @override
  String get sourcesSelectHint => '选择左侧的音源查看详情，或添加一个新的音源。';

  @override
  String get sourcesReachable => '在线';

  @override
  String get sourcesUnreachable => '无法连接';

  @override
  String get sourcesReachabilityUnknown => '未检测';

  @override
  String get sourcesDisabled => '已停用';

  @override
  String get sourcesNeverScanned => '尚未扫描';

  @override
  String sourcesLastScanOk(String when) {
    return '$when 扫描完成';
  }

  @override
  String sourcesLastScanFailed(String when, String why) {
    return '$when 扫描失败：$why';
  }

  @override
  String sourcesLastScan(String when, int added, int updated, int removed) {
    return '$when 扫描完成：新增 $added，更新 $updated，移除 $removed';
  }

  @override
  String get sourcesJustNow => '刚刚';

  @override
  String sourcesMinutesAgo(int m) {
    return '$m 分钟前';
  }

  @override
  String sourcesHoursAgo(int h) {
    return '$h 小时前';
  }

  @override
  String sourcesDaysAgo(int d) {
    return '$d 天前';
  }

  @override
  String get sourcesScanStarting => '准备扫描…';

  @override
  String get sourcesPhaseWalking => '正在查找文件';

  @override
  String get sourcesPhaseReadingTags => '正在读取标签';

  @override
  String get sourcesPhaseArtwork => '正在处理封面';

  @override
  String get sourcesPhaseWritingSharedIndex => '正在写入共享索引';

  @override
  String get sourcesRescan => '重新扫描';

  @override
  String get sourcesScanAll => '扫描全部音源';

  @override
  String get sourcesNoEnabledSources => '没有已启用的音源';

  @override
  String sourcesScanAllStarted(int count) {
    return '开始扫描 $count 个音源';
  }

  @override
  String get sourcesSyncNow => '立即同步';

  @override
  String sourcesSyncDone(int pushed, int pulled, int applied) {
    return '同步完成：推送 $pushed，拉取 $pulled，应用 $applied';
  }

  @override
  String get sourcesScanStarted => '已开始扫描';

  @override
  String get sourcesDetailKind => '类型';

  @override
  String get sourcesDetailAddress => '地址';

  @override
  String get sourcesDetailPath => '路径';

  @override
  String get sourcesDetailStatus => '状态';

  @override
  String get sourcesDetailLastScan => '上次扫描';

  @override
  String get sourcesDetailCredential => '密码';

  @override
  String get sourcesDetailUsername => '用户名';

  @override
  String get sourcesCredentialSaved => '已保存';

  @override
  String get sourcesCredentialNotSet => '未保存';

  @override
  String get sourcesCredentialGuest => '访客连接，无需密码';

  @override
  String get sourcesCredentialAnonymous => '匿名访问，无需密码';

  @override
  String get sourcesTestConnection => '测试连接';

  @override
  String get sourcesTesting => '正在测试…';

  @override
  String get sourcesTestSuccess => '连接成功';

  @override
  String get sourcesEdit => '编辑';

  @override
  String get sourcesDeleteSource => '删除音源';

  @override
  String get sourcesDeleteTitle => '删除这个音源？';

  @override
  String sourcesDeleteBody(String name) {
    return '“$name”和它的曲目索引会被删除，已保存的密码也会一并清掉。这个操作不能撤销。';
  }

  @override
  String get sourcesDelete => '删除';

  @override
  String get sourcesDeleted => '音源已删除';

  @override
  String get sourcesDeletedCredentialLeft => '音源已删除，但凭据没能清理干净';

  @override
  String get sourcesKindLocal => '本地文件夹';

  @override
  String get sourcesKindSmb => 'SMB 共享';

  @override
  String get sourcesKindRadio => '网络电台';

  @override
  String get sourcesKindPlugin => '插件';

  @override
  String get sourcesKindLocalHint => '这台设备上的音乐文件夹';

  @override
  String get sourcesKindSmbHint => 'Windows 共享、群晖 / 威联通等 NAS';

  @override
  String get sourcesKindWebDavHint => 'NAS、网盘或任何 WebDAV 服务';

  @override
  String get sourcesKindOpenSubsonicHint => 'Navidrome、Gonic、Airsonic 等';

  @override
  String get sourcesKindJellyfinHint => '用 API 密钥连接 Jellyfin 服务器';

  @override
  String get sourcesKindPlexHint => '用 Plex Token 连接';

  @override
  String get sourcesKindNfsHint => 'Linux NAS、群晖 / TrueNAS 的 NFS 导出';

  @override
  String get sourcesKindSftpHint => '通过 SSH 访问 NAS 或服务器上的文件夹';

  @override
  String get sourcesChooseKind => '你的音乐放在哪里？';

  @override
  String get sourcesChooseKindBody =>
      '大多数人从这台设备上的音乐文件夹开始。以后随时可以再添加 NAS 或媒体服务器。';

  @override
  String get sourcesRecommended => '推荐';

  @override
  String get sourcesKindLocalFeaturedHint => '选一个放音乐的文件夹，Lekis 会扫描里面所有的子文件夹';

  @override
  String get sourcesGroupThisDevice => '这台设备';

  @override
  String get sourcesGroupNetwork => '网络上的音乐库';

  @override
  String get sourcesGroupNetworkBody =>
      '家里的 NAS、电脑共享或 Navidrome / Jellyfin / Plex 服务器，需要地址和账号。';

  @override
  String get sourcesGroupNetworkShare => '网络共享';

  @override
  String get sourcesGroupMediaServer => '媒体服务器';

  @override
  String get sourcesLocalFormBody => '选一个放音乐的文件夹，Lekis 会扫描里面所有的子文件夹并自动整理。';

  @override
  String get sourcesAddAndScan => '添加并扫描';

  @override
  String get sourcesAdding => '正在添加…';

  @override
  String get sourcesMoreOptions => '更多选项';

  @override
  String get sourcesMoreOptionsHint => '备用地址等，不改也能正常使用';

  @override
  String get sourcesFieldAlternates => '备用地址（可选）';

  @override
  String get sourcesFieldAlternatesHint => '每行一个，例如 Tailscale 或外网地址';

  @override
  String get sourcesFieldAlternatesHelper => '主地址连不上时按顺序尝试';

  @override
  String get sourcesDetailAlternate => '备用地址';

  @override
  String get sourcesDiscoveryTitle => '在你的网络上发现';

  @override
  String get sourcesDiscoveryBody =>
      '在同一网络里搜索 SMB、WebDAV 和 DLNA 设备。点一下结果就能预填表单。';

  @override
  String get sourcesDiscoveryNothingYet => '没有发现设备。也可以在下面手动添加。';

  @override
  String get sourcesScanLan => '扫描局域网';

  @override
  String get sourcesScanningLan => '正在扫描…';

  @override
  String get sourcesScanAgain => '重新扫描';

  @override
  String get sourcesDiscoveryScanningBody =>
      '正在搜索 mDNS、WS-Discovery 和 DLNA，最多需要几秒。';

  @override
  String get sourcesDiscoveryEmpty => '没有发现设备。确认 NAS 已开机、和这台设备在同一网络，或手动填写地址。';

  @override
  String get sourcesDiscoveryError => '扫描失败';

  @override
  String get sourcesDiscoveryDlnaNote => 'DLNA 媒体服务器，可能提供 SMB 共享';

  @override
  String get sourcesDiscoveryPickHint => '点一下结果，填好账号就能选共享';

  @override
  String get sourcesBack => '返回';

  @override
  String get sourcesCancel => '取消';

  @override
  String get sourcesTestAndSave => '连接并保存';

  @override
  String get sourcesSaveChanges => '保存修改';

  @override
  String get sourcesSaving => '正在连接…';

  @override
  String get sourcesSavingChanges => '正在保存…';

  @override
  String get sourcesSaved => '已添加，正在扫描';

  @override
  String get sourcesSavedChanges => '已保存';

  @override
  String get sourcesSavedButScanFailed => '音源已保存，但第一次扫描没能开始';

  @override
  String get sourcesFieldName => '名称';

  @override
  String get sourcesFieldNameHint => '留空则自动命名';

  @override
  String get sourcesFieldHost => '主机';

  @override
  String get sourcesFieldHostHint => '例如 192.168.1.10 或 nas.local';

  @override
  String get sourcesFieldShare => '共享名';

  @override
  String get sourcesFieldShareHint => '例如 music';

  @override
  String get sourcesFieldPath => '子文件夹（可选）';

  @override
  String get sourcesFieldPathHint => '例如 FLAC/古典';

  @override
  String get sourcesFieldExport => '导出路径';

  @override
  String get sourcesFieldExportHint => '例如 /volume1/music';

  @override
  String get sourcesFieldNfsHostHint => '例如 192.168.1.10（需要 NFSv3）';

  @override
  String get sourcesNfsNotice => 'NFS 以匿名方式连接，需要在 NAS 的 NFS 权限里允许这台设备的 IP。';

  @override
  String get sourcesFieldPort => '端口（可选）';

  @override
  String get sourcesFieldSftpPath => '文件夹（可选）';

  @override
  String get sourcesFieldSftpPathHint => '例如 volume1/music，留空为根目录';

  @override
  String get sourcesAuthPassword => '密码';

  @override
  String get sourcesAuthKey => '私钥';

  @override
  String get sourcesFieldPrivateKey => '私钥';

  @override
  String get sourcesFieldPrivateKeyHint =>
      '粘贴 OpenSSH 格式的私钥全文，支持 Ed25519 / ECDSA';

  @override
  String get sourcesFieldKeyPassphrase => '私钥密码（可选）';

  @override
  String get sourcesNewPrivateKey => '新私钥';

  @override
  String get sourcesKeySavedNotice => '私钥已保存，不需要重新粘贴。需要修改时点“替换私钥”。';

  @override
  String get sourcesReplaceKey => '替换私钥';

  @override
  String get sourcesKeepKey => '保留已保存的私钥';

  @override
  String get sourcesListShares => '列出共享';

  @override
  String get sourcesListExports => '列出导出';

  @override
  String get sourcesListingShares => '正在读取…';

  @override
  String get sourcesSharesHint => '填好主机和账号（或打开访客）后，点“列出共享”直接选，不用手打。';

  @override
  String get sourcesExportsHint => '填好主机后，点“列出导出”直接选。';

  @override
  String get sourcesNoShares => '服务器没有返回可用的共享，请手动填写。';

  @override
  String get sourcesSharesFailed => '读取共享列表失败';

  @override
  String get sourcesBrowseFolders => '浏览文件夹';

  @override
  String get sourcesBrowseTitle => '选择文件夹';

  @override
  String get sourcesBrowseRoot => '根目录';

  @override
  String get sourcesBrowseUp => '上一级';

  @override
  String get sourcesBrowseEmpty => '这里没有子文件夹';

  @override
  String get sourcesBrowseFailed => '读取文件夹失败';

  @override
  String get sourcesBrowseUseThis => '选这个文件夹';

  @override
  String get sourcesBrowseNeedsHost => '先填好主机地址';

  @override
  String get sourcesBrowseNeedsShare => '先选好共享';

  @override
  String get sourcesBrowseNeedsExport => '先填好导出路径';

  @override
  String get sourcesBrowseNeedsUrl => '先填好地址';

  @override
  String get sourcesFieldUrl => '地址';

  @override
  String get sourcesFieldWebDavUrlHint => '例如 https://nas.local:5006/music';

  @override
  String get sourcesFieldServerUrlHint => '例如 http://192.168.1.10:4533';

  @override
  String get sourcesFieldUsername => '用户名';

  @override
  String get sourcesFieldPassword => '密码';

  @override
  String get sourcesFieldApiKey => 'API 密钥';

  @override
  String get sourcesFieldApiKeyHint => '在 Jellyfin 控制台 → API 密钥 中创建';

  @override
  String get sourcesFieldPlexTokenHint => '在 Plex 网页版的媒体信息 → 查看 XML 中可以找到';

  @override
  String get sourcesGuest => '以访客身份连接';

  @override
  String get sourcesGuestHint => '共享不需要账号密码时打开';

  @override
  String get sourcesShowPassword => '显示密码';

  @override
  String get sourcesHidePassword => '隐藏密码';

  @override
  String get sourcesCredentialNotice => '密码只交给 Lekis 核心保存，不会写进界面层的任何文件。';

  @override
  String get sourcesCredentialSavedNotice => '密码已保存，不需要重新输入。需要修改时点“替换密码”。';

  @override
  String get sourcesReplacePassword => '替换密码';

  @override
  String get sourcesKeepPassword => '保留已保存的密码';

  @override
  String get sourcesNewPassword => '新密码';

  @override
  String get sourcesErrHostRequired => '请填写主机地址';

  @override
  String get sourcesErrHostInvalid => '主机地址里不能有空格或斜杠';

  @override
  String get sourcesErrShareRequired => '请填写共享名';

  @override
  String get sourcesErrExportRequired => '请填写导出路径';

  @override
  String get sourcesErrPortInvalid => '端口需要是 1~65535 之间的数字';

  @override
  String get sourcesErrPrivateKeyRequired => '请粘贴私钥';

  @override
  String get sourcesErrPrivateKeyInvalid => '这看起来不是私钥（应包含 PRIVATE KEY）';

  @override
  String get sourcesErrUrlRequired => '请填写地址';

  @override
  String get sourcesErrUrlInvalid => '地址需要以 http:// 或 https:// 开头';

  @override
  String get sourcesErrUsernameRequired => '请填写用户名';

  @override
  String get sourcesErrPasswordRequired => '请填写密码';

  @override
  String get sourcesErrApiKeyRequired => '请填写 API 密钥';

  @override
  String get sourcesErrTokenRequired => '请填写 Token';

  @override
  String get sourcesErrPathInvalid => '路径里不能包含 ..';

  @override
  String get sourcesPickFolder => '选择文件夹';

  @override
  String get sourcesPickingFolder => '正在打开文件夹选择器…';

  @override
  String get sourcesFolderPickFailed => '无法打开文件夹选择器';

  @override
  String get sourcesAudioPermissionDenied =>
      '需要“音乐和音频”权限才能读取本机音乐。请在系统设置里允许后再试。';

  @override
  String get sourcesAndroidContentUri =>
      '这个文件夹是通过系统存储框架选择的，Lekis 暂时还不能直接读取。请选择“内部存储”下的普通文件夹，例如 Music。';

  @override
  String get sourcesAndroidPermissionTitle => '需要访问音乐文件';

  @override
  String get sourcesAndroidPermissionBody =>
      'Lekis 需要“音乐和音频”权限才能读取这个文件夹。请在系统设置 → 应用 → Lekis → 权限 中允许，然后回来重新扫描。';

  @override
  String get sourcesOk => '知道了';

  @override
  String get sourcesErrNotFound => '找不到对应的资源，请检查地址或路径';

  @override
  String get sourcesErrInvalidArgument => '填写的内容有误，请检查后再试';

  @override
  String get sourcesErrUnsupported => '暂不支持这种音源';

  @override
  String get sourcesErrNotImplemented => '这个功能还没做好';

  @override
  String get sourcesErrIo => '读写文件时出错';

  @override
  String get sourcesErrNetwork => '连不上，请检查地址、端口和网络';

  @override
  String get sourcesErrAuth => '用户名、密码或密钥不正确';

  @override
  String get sourcesErrDatabase => '资料库出错，请重启应用后再试';

  @override
  String get sourcesErrDecode => '服务器返回了无法识别的内容';

  @override
  String get sourcesErrPlugin => '插件出错';

  @override
  String get sourcesErrPermissionDenied => '没有访问权限';

  @override
  String get sourcesErrCancelled => '已取消';

  @override
  String get sourcesErrRateLimited => '请求太频繁，请稍后再试';

  @override
  String get sourcesErrInternal => '出现了意外错误';

  @override
  String get sourcesErrUnknown => '操作失败';
}

/// The translations for Chinese, as used in Taiwan (`zh_TW`).
class AppLocalizationsZhTw extends AppLocalizationsZh {
  AppLocalizationsZhTw() : super('zh_TW');

  @override
  String get appTitle => 'Lekis Music';

  @override
  String get navHome => '首頁';

  @override
  String get navLibrary => '資料庫';

  @override
  String get navPlaylists => '播放清單';

  @override
  String get navSearch => '搜尋';

  @override
  String get navSources => '音樂來源';

  @override
  String get navSettings => '設定';

  @override
  String get actionPlay => '播放';

  @override
  String get actionPause => '暫停';

  @override
  String get actionCancel => '取消';

  @override
  String get actionSave => '儲存';

  @override
  String get actionRetry => '重試';

  @override
  String get settingsWriteSharedIndex => '寫入共享掃描索引';

  @override
  String get settingsWriteEnrichSidecars => '補全結果寫入音樂來源目錄';

  @override
  String get settingsSidecarBackfillNow => '立即寫回已有封面與歌詞到目錄';

  @override
  String get desktopLyricsTitle => '桌面歌詞';

  @override
  String get desktopLyricsToggleTooltip => '桌面歌詞';

  @override
  String get desktopLyricsShow => '顯示桌面歌詞';

  @override
  String get desktopLyricsMenuBarShow => '顯示選單欄歌詞';

  @override
  String get desktopLyricsMenuBarHint => '在 macOS 選單欄顯示當前一句，點選可控制播放；可與桌面歌詞同時開啟';

  @override
  String get desktopLyricsShowHint => '使用獨立歌詞面板，可與選單欄歌詞同時開啟';

  @override
  String get desktopLyricsLocked => '鎖定視窗（滑鼠穿透）';

  @override
  String get desktopLyricsLockedHint => '鎖定後點選會穿透到下層視窗，把滑鼠移到鎖圖示上可隨時解鎖';

  @override
  String get desktopLyricsTwoLine => '雙行顯示';

  @override
  String get desktopLyricsTwoLineHint => '同時顯示翻譯或下一句歌詞';

  @override
  String get desktopLyricsFontSize => '字號';

  @override
  String get desktopLyricsOpacity => '不透明度';

  @override
  String get syncTitle => '多裝置同步';

  @override
  String get syncHint => '透過 NAS 或共享目錄同步喜歡、播放清單與聽歌記錄';

  @override
  String get syncSectionChannel => '同步目錄';

  @override
  String get syncChannelHint =>
      '選擇一個所有裝置都能訪問的檔案系統音樂來源（如 NAS 的 SMB / WebDAV 共享）。Lekis 會在其 .lekis/sync/ 目錄下寫入增量操作日誌，不需要伺服器或賬號。';

  @override
  String get syncSourceLabel => '用於同步的音樂來源';

  @override
  String get syncSourceNone => '未啟用同步';

  @override
  String get syncNoFilesystemSources =>
      '還沒有可用的檔案系統音樂來源（本地資料夾 / SMB / WebDAV / NFS / SFTP）。';

  @override
  String get syncAddSourceHint => '先在「音樂來源」頁新增 NAS 共享目錄，再回來這裡選擇。';

  @override
  String get syncSectionStatus => '同步狀態';

  @override
  String get syncSyncNow => '立即同步';

  @override
  String get syncSyncing => '正在同步…';

  @override
  String get syncIdle => '已就緒';

  @override
  String get syncUnavailable => '上次同步失敗或共享目錄不可達';

  @override
  String get syncAutoOnLaunch => '啟動時自動同步';

  @override
  String get syncAutoOnLaunchHint => '開啟 Lekis 時自動與所選目錄同步一次';

  @override
  String get syncNeverSynced => '尚未同步過';

  @override
  String get syncWhatIsSyncedTitle => '同步內容';

  @override
  String get syncWhatIsSyncedBody =>
      '喜歡、1–5 星評分、播放清單與排序、播放次數、歌詞偏移量與手工標籤覆蓋；音訊檔案與本機設定不同步。';

  @override
  String syncReport(int pushed, int pulled, int applied) {
    return '推送 $pushed 條 · 拉取 $pulled 條 · 應用 $applied 項變更';
  }

  @override
  String syncLastSynced(String summary) {
    return '上次同步：$summary';
  }

  @override
  String syncFailed(String detail) {
    return '同步失敗：$detail';
  }

  @override
  String get enrichTitle => '待確認的補全';

  @override
  String enrichTitleWithCount(int n) {
    return '待確認的補全（$n）';
  }

  @override
  String get enrichAcceptAll => '全部接受';

  @override
  String get enrichAcceptAllConfirmTitle => '全部接受？';

  @override
  String enrichAcceptAllConfirmBody(int n) {
    return '將應用全部 $n 條自動找到的封面、歌詞和標籤。之後仍可以在曲目資訊裡手動改回。';
  }

  @override
  String get enrichCancel => '取消';

  @override
  String get enrichConfirm => '全部接受';

  @override
  String enrichAcceptedAll(int n) {
    return '已接受 $n 條';
  }

  @override
  String get enrichAccept => '接受';

  @override
  String get enrichReject => '拒絕';

  @override
  String get enrichAccepted => '已接受';

  @override
  String get enrichRejected => '已拒絕';

  @override
  String get enrichEmptyTitle => '沒有需要確認的內容';

  @override
  String get enrichEmptyBody => 'Lekis 自動找到的封面、歌詞和標籤，把握不大時會放在這裡等你確認。';

  @override
  String get enrichLoadFailed => '讀取待確認列表失敗';

  @override
  String get enrichRetry => '重試';

  @override
  String get enrichKindArtwork => '封面';

  @override
  String get enrichKindLyrics => '歌詞';

  @override
  String get enrichKindTags => '標籤';

  @override
  String get enrichKindOther => '其他';

  @override
  String get enrichCurrent => '當前';

  @override
  String get enrichProposed => '建議';

  @override
  String get enrichNone => '無';

  @override
  String get enrichUnknownTrack => '未知曲目';

  @override
  String enrichScore(int percent) {
    return '匹配度 $percent%';
  }

  @override
  String enrichFromSource(String source) {
    return '來自 $source';
  }

  @override
  String get enrichUnreadablePayload => '這條建議的內容無法解析，可以直接拒絕。';

  @override
  String get enrichTagTitle => '標題';

  @override
  String get enrichTagArtists => '藝人';

  @override
  String get enrichTagAlbum => '專輯';

  @override
  String get enrichTagYear => '年份';

  @override
  String get enrichTagTrackNo => '曲目號';

  @override
  String get enrichTagDiscNo => '碟片號';

  @override
  String get enrichTagGenres => '流派';

  @override
  String get enrichListSeparator => '、';

  @override
  String get radioTitle => '網路電臺';

  @override
  String get radioIntro => '來自 Radio Browser 的公共電臺。收藏後會儲存在本機，也可以新增自己的流地址。';

  @override
  String get radioTabPopular => '熱門';

  @override
  String get radioTabFavorites => '收藏';

  @override
  String get radioTabCustom => '自定義';

  @override
  String get radioTabRecent => '最近';

  @override
  String get radioSearchHint => '搜尋電臺名稱，例如 Jazz、新聞、BBC';

  @override
  String get radioLocalSearchHint => '搜尋名稱、國家或標籤';

  @override
  String get radioSortBy => '排序';

  @override
  String get radioSortDefault => '預設順序';

  @override
  String get radioSortNameAsc => '名稱 A–Z';

  @override
  String get radioSortNameDesc => '名稱 Z–A';

  @override
  String get radioNoMatch => '沒有匹配的電臺';

  @override
  String get radioNoMatchBody => '試試其他名稱、國家、語言或標籤。';

  @override
  String get radioClearSearch => '清除搜尋';

  @override
  String get radioSearch => '搜尋';

  @override
  String get radioClear => '清除';

  @override
  String get radioRefresh => '重新整理';

  @override
  String get radioRetry => '重試';

  @override
  String get radioAllCountries => '全部國家';

  @override
  String get radioAllLanguages => '全部語言';

  @override
  String get radioAllTags => '全部標籤';

  @override
  String get radioCountry => '國家';

  @override
  String get radioLanguage => '語言';

  @override
  String get radioTag => '標籤 / 流派';

  @override
  String get radioFilterFailed => '篩選選項載入失敗，已顯示常用列表';

  @override
  String get radioPopularEmpty => '沒有找到電臺';

  @override
  String get radioPopularEmptyBody => '換一個關鍵詞，或者放寬國家 / 語言 / 標籤篩選。';

  @override
  String get radioFavoritesEmpty => '還沒有收藏電臺';

  @override
  String get radioFavoritesEmptyBody => '在熱門列表裡點小心心，收藏的電臺會出現在這裡。';

  @override
  String get radioCustomEmpty => '還沒有自定義電臺';

  @override
  String get radioCustomEmptyBody =>
      '新增一個 http/https 流地址，或者直接貼上 M3U / PLS 播放列表。';

  @override
  String get radioRecentEmpty => '還沒有播放過電臺';

  @override
  String get radioRecentEmptyBody => '點一個電臺開始收聽，最近播放會保留在這裡。';

  @override
  String get radioLoadFailed => '電臺載入失敗';

  @override
  String get radioLoadMore => '載入更多';

  @override
  String get radioLoadingMore => '正在載入…';

  @override
  String get radioNoMore => '沒有更多了';

  @override
  String get radioPlay => '播放';

  @override
  String get radioPause => '暫停';

  @override
  String get radioFavorite => '收藏';

  @override
  String get radioUnfavorite => '取消收藏';

  @override
  String get radioDeleteCustom => '刪除自定義電臺';

  @override
  String get radioDeleteTitle => '刪除這個自定義電臺？';

  @override
  String radioDeleteBody(String name) {
    return '“$name”會從本機刪除，收藏記錄也會一起移除。';
  }

  @override
  String get radioDelete => '刪除';

  @override
  String get radioCancel => '取消';

  @override
  String get radioAddCustom => '新增自定義電臺';

  @override
  String get radioAddCustomShort => '新增電臺';

  @override
  String get radioFieldName => '名稱';

  @override
  String get radioFieldNameHint => '例如：我的爵士電臺';

  @override
  String get radioFieldAddress => '流地址 / M3U / PLS';

  @override
  String get radioFieldAddressHint =>
      'http:// 或 https:// 開頭。也可以貼上 M3U/PLS 文本，自動取第一條流地址。';

  @override
  String get radioFieldHomepage => '主頁（可選）';

  @override
  String get radioParseAndSave => '解析並儲存';

  @override
  String get radioSaving => '正在儲存…';

  @override
  String get radioAddressRequired => '請貼上流地址或 M3U/PLS 內容';

  @override
  String get radioAdded => '已新增自定義電臺';

  @override
  String get radioDeleted => '已刪除自定義電臺';

  @override
  String get radioStarted => '正在播放';

  @override
  String get radioPlayed => '開始播放';

  @override
  String get radioFavoriteDone => '已收藏';

  @override
  String get radioUnfavoriteDone => '已取消收藏';

  @override
  String get radioActionFailed => '操作失敗';

  @override
  String get radioNetworkHint => '公共 API 可能被網路環境攔截；會自動輪換 Radio Browser 映象。';

  @override
  String get pluginTitle => '外掛';

  @override
  String get pluginManageTitle => '本地外掛';

  @override
  String get pluginInstall => '安裝外掛';

  @override
  String get pluginInstallFolder => '從資料夾安裝';

  @override
  String get pluginInstallZip => '從 .zip 安裝';

  @override
  String get pluginImportSource => '匯入線上音樂來源';

  @override
  String get pluginInstallLink => '從連結安裝';

  @override
  String get pluginBrowse => '瀏覽外掛目錄';

  @override
  String get pluginCatalogTitle => '可安裝外掛';

  @override
  String get pluginDefaultSource => '預設社群目錄';

  @override
  String get pluginBuiltinSourceToggle => '使用預設社群目錄';

  @override
  String get pluginBuiltinSourceHint =>
      '關閉後不再讀取和顯示內建的社群外掛目錄；自己新增的外掛源和已安裝的外掛不受影響。';

  @override
  String get pluginAddSource => '新增外掛源';

  @override
  String get pluginSourceUrlLabel => '外掛目錄 HTTPS 地址';

  @override
  String get pluginSourceUrlHint => 'https://example.com/catalog.json';

  @override
  String get pluginSourceInvalid => '外掛源地址無效，或已經新增過了';

  @override
  String get pluginSourceAdded => '外掛源已新增';

  @override
  String get pluginSourceRemoved => '外掛源已移除';

  @override
  String get pluginRemoveSource => '移除外掛源';

  @override
  String get pluginSourceLoadFailed => '無法讀取外掛源';

  @override
  String get pluginSourceEmpty => '這個外掛源暫無外掛';

  @override
  String get pluginCatalogLoading => '正在讀取外掛目錄…';

  @override
  String get pluginCatalogFailed => '無法讀取外掛目錄';

  @override
  String get pluginCatalogEmpty => '目錄中暫無外掛';

  @override
  String get pluginDownloadInstall => '下載並安裝';

  @override
  String get pluginChecksumMismatch => '外掛包的 SHA-256 與目錄不符，已停止安裝。';

  @override
  String get pluginProviderNotice =>
      '外掛均由社群第三方製作和維護，不是月兔音樂官方提供。月兔音樂與外掛的內容權益方（如嗶哩嗶哩）均與外掛無任何隸屬、合作或背書關係；外掛的內容與服務由外掛作者和相應權益方負責。';

  @override
  String get pluginSourceHint =>
      '安裝音樂來源外掛後，可在「搜尋」中選擇對應音樂來源。也可以使用外掛作者提供的 ZIP 安裝包或 HTTPS 下載連結。';

  @override
  String get pluginInstallHint => '外掛包根目錄需要有 plugin.json，也可以放在唯一的頂層資料夾裡。';

  @override
  String get pluginInstallCancel => '取消';

  @override
  String get pluginInstalled => '外掛已安裝';

  @override
  String get pluginInstallFailed => '安裝外掛失敗';

  @override
  String get pluginInstallInvalid => '外掛包無效，或這個外掛已經安裝';

  @override
  String get pluginInstallNoPath => '沒有拿到檔案路徑';

  @override
  String get pluginInstallFolderUnsupported =>
      'Android 上無法直接讀取系統資料夾，請把外掛資料夾壓縮成 .zip 再安裝。';

  @override
  String get pluginEmptyTitle => '還沒有安裝外掛';

  @override
  String get pluginEmptyHint => '外掛可以新增歌詞、封面、音樂來源等能力；安裝後會儲存在應用的外掛目錄裡。';

  @override
  String get pluginLoadFailed => '讀取外掛列表失敗';

  @override
  String get pluginRetry => '重試';

  @override
  String get pluginRefresh => '重新整理';

  @override
  String get pluginEnabled => '已啟用';

  @override
  String get pluginDisabled => '已停用';

  @override
  String get pluginRemove => '移除外掛';

  @override
  String get pluginRemoveTitle => '移除外掛？';

  @override
  String pluginRemoveBody(String name) {
    return '將刪除“$name”及其外掛資料，此操作不可撤銷。';
  }

  @override
  String get pluginCancel => '取消';

  @override
  String get pluginConfirmRemove => '移除';

  @override
  String get pluginRemoved => '外掛已移除';

  @override
  String get pluginRemoveFailed => '移除外掛失敗';

  @override
  String get pluginActionFailed => '操作失敗';

  @override
  String get pluginManifestError => '清單錯誤';

  @override
  String get pluginInvalidManifest => '清單無效';

  @override
  String get pluginDetails => '詳情與設定';

  @override
  String get pluginInfo => '資訊';

  @override
  String get pluginVersion => '版本';

  @override
  String get pluginKind => '型別';

  @override
  String get pluginRuntime => '執行時';

  @override
  String get pluginAuthor => '作者';

  @override
  String get pluginHomepage => '主頁';

  @override
  String get pluginDirectory => '目錄';

  @override
  String get pluginEntry => '入口檔案';

  @override
  String get pluginPermissions => '許可權';

  @override
  String get pluginNoPermissions => '無額外許可權';

  @override
  String get pluginNetwork => '網路';

  @override
  String get pluginRequestHeaders => '請求頭';

  @override
  String get pluginProcess => '外部程式';

  @override
  String get pluginWebSignIn => '網頁登入';

  @override
  String get pluginStorage => '儲存';

  @override
  String get pluginSettings => '外掛設定';

  @override
  String get pluginNoSettings => '這個外掛沒有可配置的設定項。';

  @override
  String get pluginSettingsLoadFailed => '讀取外掛設定失敗';

  @override
  String get pluginSaveSettings => '儲存設定';

  @override
  String get pluginSettingsSaved => '外掛設定已儲存';

  @override
  String get pluginSettingsFailed => '儲存外掛設定失敗';

  @override
  String get pluginSecretKept => '留空保留已儲存的值';

  @override
  String get pluginSecretSaved => '已儲存（不會回顯）';

  @override
  String get pluginSettingKey => '設定鍵';

  @override
  String get pluginHelp => '幫助';

  @override
  String get pluginPluginDir => '本地外掛資料夾';

  @override
  String get pluginPluginDirHint => '把外掛資料夾或 .zip 放到這裡也可以在下次啟動時被掃描到。';

  @override
  String get pluginCopyPath => '複製路徑';

  @override
  String get pluginCopied => '已複製';

  @override
  String get pluginOpenInExplorer => '在資源管理器中開啟';

  @override
  String get pluginClose => '關閉';

  @override
  String get pluginSettingsEmpty => '這個外掛沒有宣告設定項';

  @override
  String get pluginCheckUpdates => '檢查外掛更新';

  @override
  String get pluginSignature => '清單簽名';

  @override
  String get pluginVerifySignature => '使用受信公鑰驗籤';

  @override
  String get podcastTitle => '播客';

  @override
  String get podcastEyebrow => '播客';

  @override
  String get podcastTabSubscriptions => '訂閱';

  @override
  String get podcastTabDiscover => '發現';

  @override
  String get podcastSearchHint => '搜尋播客，或貼上 RSS 連結';

  @override
  String get podcastClear => '清除';

  @override
  String get podcastRefresh => '重新整理';

  @override
  String get podcastRefreshAll => '重新整理全部訂閱';

  @override
  String get podcastRetry => '重試';

  @override
  String get podcastRegion => '地區';

  @override
  String get podcastAllGenres => '全部';

  @override
  String get podcastTopCharts => '排行榜';

  @override
  String get podcastSearchResults => '搜尋結果';

  @override
  String get podcastAddByUrl => '透過 RSS 地址新增';

  @override
  String get podcastAddByUrlBody => '支援 RSS / Atom 地址與 feed:// 連結。';

  @override
  String get podcastAdd => '新增';

  @override
  String get podcastCancel => '取消';

  @override
  String get podcastImportOpml => '匯入 OPML';

  @override
  String get podcastExportOpml => '匯出 OPML';

  @override
  String get podcastRadio => '網路電臺';

  @override
  String get podcastMore => '更多';

  @override
  String get podcastSubscribe => '訂閱';

  @override
  String get podcastSubscribed => '已訂閱';

  @override
  String get podcastUnsubscribe => '取消訂閱';

  @override
  String get podcastSubscribedDone => '已訂閱';

  @override
  String get podcastUnsubscribedDone => '已取消訂閱';

  @override
  String get podcastMarkPlayed => '標記為已播放';

  @override
  String get podcastMarkUnplayed => '標記為未播放';

  @override
  String get podcastMarkAllPlayed => '全部標記為已播放';

  @override
  String get podcastPlayed => '已播放';

  @override
  String get podcastPlay => '播放';

  @override
  String get podcastResume => '繼續';

  @override
  String get podcastOpenLink => '複製單集連結';

  @override
  String get podcastLinkCopied => '已複製連結';

  @override
  String get podcastContinueListening => '繼續收聽';

  @override
  String get podcastLatestEpisodes => '最新單集';

  @override
  String get podcastMySubscriptions => '我的訂閱';

  @override
  String get podcastEpisodes => '單集';

  @override
  String get podcastLoadMore => '載入更多';

  @override
  String get podcastSubscriptionsEmpty => '還沒有訂閱播客';

  @override
  String get podcastSubscriptionsEmptyBody =>
      '去「發現」看看排行榜，或者搜尋、貼上 RSS 地址新增節目。也可以匯入其他播客應用匯出的 OPML。';

  @override
  String get podcastGoDiscover => '去發現';

  @override
  String get podcastSearchEmpty => '沒有找到節目';

  @override
  String get podcastSearchEmptyBody => '換一個關鍵詞試試，或直接貼上節目的 RSS 地址。';

  @override
  String get podcastChartEmpty => '這個地區暫時沒有排行榜資料';

  @override
  String get podcastEpisodesEmpty => '這個節目還沒有可播放的單集';

  @override
  String get podcastLoadFailed => '播客載入失敗';

  @override
  String get podcastNetworkHint => '檢查網路連線；節目內容來自節目自己的 RSS。';

  @override
  String get podcastActionFailed => '操作失敗';

  @override
  String get podcastOpening => '正在讀取節目…';

  @override
  String podcastExported(String name) {
    return '已儲存 $name';
  }

  @override
  String podcastUnplayedCount(int n) {
    return '$n 集未聽';
  }

  @override
  String podcastEpisodeCount(int n) {
    return '$n 集';
  }

  @override
  String podcastLastError(String e) {
    return '上次重新整理失敗：$e';
  }

  @override
  String get podcastRegionCn => '中國大陸';

  @override
  String get podcastRegionHk => '香港';

  @override
  String get podcastRegionTw => '臺灣地區';

  @override
  String get podcastRegionSg => '新加坡';

  @override
  String get podcastRegionMy => '馬來西亞';

  @override
  String get podcastRegionUs => '美國';

  @override
  String get podcastRegionGb => '英國';

  @override
  String get podcastRegionCa => '加拿大';

  @override
  String get podcastRegionAu => '澳大利亞';

  @override
  String get podcastRegionJp => '日本';

  @override
  String get podcastRegionKr => '韓國';

  @override
  String get podcastRegionDe => '德國';

  @override
  String get podcastRegionFr => '法國';

  @override
  String get podcastRegionEs => '西班牙';

  @override
  String get podcastRegionIt => '義大利';

  @override
  String get podcastRegionBr => '巴西';

  @override
  String get podcastRegionIn => '印度';

  @override
  String get podcastGenre1321 => '商業';

  @override
  String get podcastGenre1318 => '科技';

  @override
  String get podcastGenre1324 => '社會與文化';

  @override
  String get podcastGenre1303 => '喜劇';

  @override
  String get podcastGenre1489 => '新聞';

  @override
  String get podcastGenre1304 => '教育';

  @override
  String get podcastGenre1487 => '歷史';

  @override
  String get podcastGenre1301 => '藝術';

  @override
  String get podcastGenre1309 => '電視與電影';

  @override
  String get podcastGenre1310 => '音樂';

  @override
  String get podcastGenre1533 => '科學';

  @override
  String get podcastGenre1512 => '健康';

  @override
  String get podcastGenre1502 => '休閒';

  @override
  String get podcastGenre1305 => '兒童與家庭';

  @override
  String get podcastGenre1488 => '真實罪案';

  @override
  String get podcastGenre1483 => '小說';

  @override
  String get podcastGenre1545 => '體育';

  @override
  String get podcastGenre1314 => '宗教與靈脩';

  @override
  String get connectTitle => '在其他裝置上播放';

  @override
  String get connectThisDevice => '這臺裝置';

  @override
  String get connectListening => '正在監聽，區域網裡的裝置可以連過來';

  @override
  String get connectNotListening => '沒有在監聽';

  @override
  String get connectPortLabel => '埠';

  @override
  String get connectRenamed => '改個名字';

  @override
  String get connectRenameTitle => '這臺裝置叫什麼';

  @override
  String get connectRenameHint => '別的裝置上會顯示這個名字';

  @override
  String get connectAllowControl => '允許其他裝置控制這臺裝置';

  @override
  String get connectAllowControlHint => '關掉後會停止廣播，並斷開已經連上的裝置';

  @override
  String get connectControlledBy => '正在被控制';

  @override
  String get connectIncomingPairing => '配對請求';

  @override
  String get connectIncomingPairingBody => '在下面這臺裝置上輸入這個配對碼：';

  @override
  String get connectPairingCode => '配對碼';

  @override
  String get connectClose => '關閉';

  @override
  String get connectPaired => '已配對';

  @override
  String get connectNearby => '區域網裡的裝置';

  @override
  String get connectNearbyHint => '兩臺裝置都要開啟 Lekis，並且連同一個網路';

  @override
  String get connectNoDevices => '還沒發現裝置。可以先在另一臺裝置上開啟 Lekis，或者按地址新增。';

  @override
  String get connectSearching => '正在查詢…';

  @override
  String get connectPair => '配對';

  @override
  String get connectConnect => '連線';

  @override
  String get connectDisconnect => '斷開';

  @override
  String get connectForget => '忘記';

  @override
  String get connectConnected => '已連線';

  @override
  String get connectOffline => '不線上';

  @override
  String get connectPlayHere => '在這臺裝置上播放';

  @override
  String get connectRemote => '遙控';

  @override
  String get connectAddByAddress => '按地址新增';

  @override
  String get connectAddByAddressHint => '組播被路由器擋住時，用手動填 IP 和埠';

  @override
  String get connectHost => '地址';

  @override
  String get connectHostHint => '例如 192.168.1.20';

  @override
  String get connectPort => '埠';

  @override
  String get connectAdd => '新增';

  @override
  String get connectCancel => '取消';

  @override
  String get connectPairTitle => '在這臺裝置上配對';

  @override
  String get connectPairBody => '對方螢幕上會顯示一個 6 位配對碼，輸進來就完成配對：';

  @override
  String get connectPairCodeLabel => '配對碼';

  @override
  String get connectPairConfirm => '完成配對';

  @override
  String get connectPairRetry => '配對碼不對，再試一次';

  @override
  String get connectPairFailed => '配對失敗';

  @override
  String get connectUnreachable =>
      '連不上這臺裝置：請在它上面開啟 Lekis（手機要在前臺或正在播放），並確認兩臺裝置在同一個網路';

  @override
  String get connectTransferTitle => '在這臺裝置上播放';

  @override
  String get connectTransferBody => '把當前的佇列和進度交給它，本機暫停。';

  @override
  String get connectNothingPlaying => '現在沒有在播放的歌';

  @override
  String get connectTransferDone => '已經在另一臺裝置上播放';

  @override
  String get connectTransferPartial => '部分曲目對方拿不到，已跳過';

  @override
  String get connectTransferFailed => '轉移失敗';

  @override
  String get connectNoDevicesToPlay => '還沒有配對好的裝置';

  @override
  String get connectDevices => '裝置';

  @override
  String get connectPickerTooltip => '在其他裝置上播放';

  @override
  String get connectPickerTitle => '在哪臺裝置上播放';

  @override
  String get connectPickerHint => '點一臺裝置，把現在的播放交給它；點右邊的遙控按鈕只控制它，不轉移。';

  @override
  String get connectPickerEmpty =>
      '區域網裡還沒發現別的 Lekis。在另一臺裝置上開啟 Lekis（同一個網路），它就會出現在這裡。';

  @override
  String get connectThisDeviceNow => '正在這臺裝置上播放';

  @override
  String get connectBackToThisDevice => '回到這臺裝置';

  @override
  String get connectControlOnly => '遙控';

  @override
  String get connectNotPaired => '未配對';

  @override
  String get connectPlayingOn => '正在播放於';

  @override
  String get connectNothingOnRemote => '那臺裝置現在沒有在播放';

  @override
  String get connectUpNext => '接下來';

  @override
  String get connectVolume => '音量';

  @override
  String get connectStopControlling => '停止遙控';

  @override
  String get connectRemoteOffline => '和那臺裝置的連線斷開了';

  @override
  String connectPlayingOnDevice(String name) {
    return '正在 $name 上播放';
  }

  @override
  String get connectCastSectionTitle => 'Chromecast / DLNA 喇叭';

  @override
  String get connectCastRefresh => '重新掃描投放裝置';

  @override
  String get connectCastScanning => '正在搜尋區域網內的 Chromecast 與 DLNA 裝置…';

  @override
  String get connectCastEmpty =>
      '未發現 Chromecast 或 DLNA 喇叭/功放，請確認在同一區域網內並點右上角重新整理。';

  @override
  String connectCastActiveOn(String name) {
    return '正在投放到 $name';
  }

  @override
  String get connectCastStop => '停止投放';

  @override
  String get connectCastNothingPlaying => '請先選擇一首歌曲開始播放，再投放到喇叭';

  @override
  String get connectCastFailed => '投放失敗';

  @override
  String get connectSpatialTitle => '多裝置空間聲場';

  @override
  String get connectSpatialBetaNotice =>
      'Beta 測試功能：區域網多裝置同步仍在持續最佳化，若略有回聲可用下方延遲滑塊微調。';

  @override
  String get connectSpatialSubtitle => '把多臺裝置組合成左右聲道、2.1 或空間環繞喇叭陣';

  @override
  String get connectSpatialStageHint => '拖動節點調整方位，點選節點發定位測試音';

  @override
  String get connectSpatialFront => '前';

  @override
  String get connectSpatialRear => '後';

  @override
  String get connectSpatialLeft => '左';

  @override
  String get connectSpatialRight => '右';

  @override
  String connectSpatialActiveHost(int count) {
    return '空間聲場執行中 · $count 臺裝置';
  }

  @override
  String get connectSpatialMemberWaiting => '等待主控裝置播放…';

  @override
  String get connectSpatialAdjust => '調整聲場';

  @override
  String get connectSpatialDisband => '解散聲場';

  @override
  String get connectSpatialLeave => '退出聲場';

  @override
  String connectSpatialStartWithCount(int count) {
    return '啟動聲場（$count 臺裝置）';
  }

  @override
  String get connectSpatialApply => '應用更改';

  @override
  String get connectSpatialLocate => '定位音';

  @override
  String get connectSpatialSyncClick => '同步校準音';

  @override
  String get connectSpatialSyncClickHint => '已向全部裝置傳送同步節拍音，若聽到重音可微調下方延遲滑塊';

  @override
  String get connectSpatialGain => '聲道音量';

  @override
  String get connectSpatialDelay => '延遲校準';

  @override
  String get connectSpatialDevicesHeader => '參與裝置與聲道微調';

  @override
  String get connectSpatialEmptyHint =>
      '在另一臺裝置上開啟同一區域網下的 Lekis，即可勾選組建立體聲或空間環繞。';

  @override
  String get connectSpatialNeedDevices => '請至少勾選一臺裝置參與聲場';

  @override
  String get connectSpatialFailed => '聲場編組操作失敗';

  @override
  String get connectSpatialConnecting => '連線流中…';

  @override
  String get connectSpatialSynced => '已同步';

  @override
  String get connectSpatialRoleLabelTitle => '聲道角色';

  @override
  String get playlistOk => '確定';

  @override
  String get playlistCancel => '取消';

  @override
  String get playlistSave => '儲存';

  @override
  String get playlistDelete => '刪除';

  @override
  String get playlistCreate => '建立';

  @override
  String get playlistClose => '關閉';

  @override
  String get playlistOpen => '開啟';

  @override
  String get playlistRename => '重新命名';

  @override
  String get playlistRetry => '重試';

  @override
  String get playlistPlay => '播放';

  @override
  String get playlistNameLabel => '播放清單名稱';

  @override
  String get playlistNameEmpty => '名稱不能為空';

  @override
  String get playlistDeleteTitle => '刪除播放清單？';

  @override
  String playlistDeleteSmartBody(String name) {
    return '“$name”和它的規則會被刪除，曲目檔案不受影響。';
  }

  @override
  String playlistDeleteBody(String name) {
    return '“$name”會被刪除，曲目檔案不受影響。';
  }

  @override
  String playlistActionFailed(String e) {
    return '操作失敗：$e';
  }

  @override
  String playlistDeleted(String name) {
    return '已刪除“$name”';
  }

  @override
  String get playlistRenameTitle => '重新命名播放清單';

  @override
  String get playlistDuplicate => '複製播放清單';

  @override
  String get playlistDuplicateTitle => '複製為播放清單';

  @override
  String playlistDuplicateName(String name) {
    return '$name 副本';
  }

  @override
  String get playlistDuplicating => '正在複製播放清單';

  @override
  String playlistDuplicated(String name, int count) {
    return '已複製 $count 首到「$name」';
  }

  @override
  String playlistDuplicatedSmart(String name) {
    return '已複製智慧播放清單「$name」';
  }

  @override
  String get playlistDuplicateSmartUnsupported => '智慧播放清單不能直接複製為普通播放清單';

  @override
  String get playlistMergePlaylist => '合併其他播放清單';

  @override
  String get playlistMergePickTitle => '選擇要合併的播放清單';

  @override
  String playlistMergeBody(String name, int count) {
    return '把「$name」的 $count 首曲目追加到當前播放清單末尾。';
  }

  @override
  String get playlistMergeAction => '合併';

  @override
  String get playlistMergeNoOthers => '沒有其他可合併的播放清單';

  @override
  String get playlistMergeSmartTarget => '智慧播放清單不能直接合並曲目';

  @override
  String get playlistMergingPlaylist => '正在合併播放清單';

  @override
  String get playlistCopyPlaylist => '複製播放清單';

  @override
  String playlistCopiedPlaylist(int n) {
    return '已複製播放清單（$n 首）';
  }

  @override
  String get playlistNothingToCopy => '播放清單裡沒有可複製的曲目';

  @override
  String playlistCopyPlaylistFailed(String e) {
    return '複製播放清單失敗：$e';
  }

  @override
  String get playlistCopyTrackList => '複製曲目列表';

  @override
  String playlistCopiedTrackList(int n) {
    return '已複製曲目列表（$n 首）';
  }

  @override
  String get playlistNoTracksToCopy => '沒有可複製的曲目';

  @override
  String playlistCopyTracksFailed(String e) {
    return '複製失敗：$e';
  }

  @override
  String get playlistSaveAsPlaylist => '儲存為播放清單';

  @override
  String get playlistSavingPlaylist => '正在儲存播放清單';

  @override
  String get playlistNoTracksToSave => '沒有可儲存的曲目';

  @override
  String get playlistSavePlaylistEmpty => '沒有曲目儲存成功';

  @override
  String get playlistRemoveDuplicates => '移除重複曲目';

  @override
  String get playlistRemoveDuplicatesTitle => '移除重複曲目？';

  @override
  String playlistRemoveDuplicatesBody(int count) {
    return '將移除 $count 個重複條目，每個曲目保留第一次出現。';
  }

  @override
  String get playlistRemovingDuplicates => '正在移除重複曲目';

  @override
  String get playlistNoDuplicates => '沒有重複曲目';

  @override
  String get playlistRemoveMissing => '清理缺失曲目';

  @override
  String get playlistRemoveMissingTitle => '清理缺失曲目？';

  @override
  String playlistRemoveMissingBody(int count) {
    return '將移除 $count 個無法解析的條目，其他曲目保持不變。';
  }

  @override
  String get playlistRemovingMissing => '正在清理缺失曲目';

  @override
  String get playlistNoMissing => '沒有缺失曲目';

  @override
  String get playlistSelectEntries => '批次選擇';

  @override
  String get playlistRemoveSelected => '移除選中';

  @override
  String playlistRemoveSelectedTitle(int count) {
    return '移除選中的 $count 首？';
  }

  @override
  String playlistRemoveSelectedBody(int count) {
    return '將從播放清單移除 $count 個條目，曲目檔案不受影響。';
  }

  @override
  String get playlistSelectionExpired => '選中的條目已經變化，請重新選擇';

  @override
  String get playlistRemovingSelected => '正在移除選中曲目';

  @override
  String get playlistSortPlaylist => '排序播放清單';

  @override
  String get playlistSortByTitle => '按標題';

  @override
  String get playlistSortByArtist => '按藝人';

  @override
  String get playlistSortByAlbum => '按專輯';

  @override
  String get playlistSortByAdded => '按新增時間';

  @override
  String get playlistSortByDuration => '按時長';

  @override
  String get playlistReverseOrder => '反轉順序';

  @override
  String get playlistShuffleOrder => '隨機順序';

  @override
  String get playlistShufflePlay => '隨機播放';

  @override
  String get playlistSearchPlaylist => '搜尋播放清單';

  @override
  String get playlistClearSearch => '清除';

  @override
  String get playlistNoMatchingTracks => '沒有匹配的歌曲';

  @override
  String get playlistSortConfirmTitle => '排序播放清單？';

  @override
  String playlistSortConfirmBody(String label) {
    return '將按「$label」重新排列並儲存順序。';
  }

  @override
  String get playlistSortingPlaylist => '正在排序播放清單';

  @override
  String get playlistSortedPlaylist => '播放清單已排序';

  @override
  String playlistSortPartial(int failed) {
    return '排序完成，$failed 首移動失敗';
  }

  @override
  String get playlistNothingToSort => '沒有可排序的曲目';

  @override
  String get playlistAlreadySorted => '播放清單已經是這個順序';

  @override
  String get playlistSmartSubtitle => '智慧播放清單 · 規則即時求值';

  @override
  String get playlistKindSmart => '智慧';

  @override
  String get playlistKindPlaylist => '播放清單';

  @override
  String playlistCreatedAndAdded(String name) {
    return '已新建“$name”並新增';
  }

  @override
  String playlistAddedTo(String name) {
    return '已新增到“$name”';
  }

  @override
  String playlistAlreadyIn(String name) {
    return '“$name”裡已經有這首歌了';
  }

  @override
  String playlistAddFailed(String e) {
    return '新增失敗：$e';
  }

  @override
  String playlistCreateFailed(String e) {
    return '建立失敗：$e';
  }

  @override
  String playlistLoadFailed(String e) {
    return '載入失敗：$e';
  }

  @override
  String get playlistNewPlaylist => '新建播放清單';

  @override
  String get playlistNewSmartPlaylist => '新建智慧播放清單';

  @override
  String get playlistCreateAndAdd => '建立並新增';

  @override
  String get playlistAddToPlaylist => '新增到播放清單';

  @override
  String get playlistAddingTracks => '正在新增到播放清單';

  @override
  String get playlistNewShort => '新建';

  @override
  String get playlistNoPlaylistsCreate => '還沒有播放清單，先新建一個吧';

  @override
  String get playlistSmartNotAddable => '智慧播放清單由規則管理，不能手動新增';

  @override
  String get playlistMyPlaylists => '我的播放清單';

  @override
  String get playlistImportPlaylist => '匯入播放清單';

  @override
  String get playlistListLoadFailed => '播放清單載入失敗';

  @override
  String get playlistPlaylistActions => '播放清單操作';

  @override
  String get playlistEditRules => '編輯規則';

  @override
  String get playlistEmptyTitle => '還沒有播放清單';

  @override
  String get playlistEmptyMessage => '新建普通播放清單，或者用規則建一個智慧播放清單';

  @override
  String playlistPlaylistLoadFailed(String e) {
    return '播放清單載入失敗：$e';
  }

  @override
  String playlistEntriesLoadFailed(String e) {
    return '條目載入失敗：$e';
  }

  @override
  String playlistRulesEvalFailed(String e) {
    return '規則求值失敗：$e';
  }

  @override
  String get playlistDownloadPlaylist => '下載播放清單';

  @override
  String get playlistExportPlaylist => '匯出播放清單';

  @override
  String get playlistDeletePlaylist => '刪除播放清單';

  @override
  String get playlistTrackUnavailable => '（曲目暫時不可用）';

  @override
  String get playlistMoveUp => '上移';

  @override
  String get playlistMoveDown => '下移';

  @override
  String get playlistMoveToTop => '移到頂部';

  @override
  String get playlistMoveToBottom => '移到底部';

  @override
  String get playlistEntryActions => '條目操作';

  @override
  String get playlistRemoveFromPlaylist => '從播放清單移除';

  @override
  String get playlistSmartEmpty => '規則還沒有匹配到歌曲';

  @override
  String get playlistStaticEmpty => '播放清單是空的，從歌曲行選單裡新增';

  @override
  String get playlistImportSummaryEmpty => '檔案裡沒有條目，已建立空播放清單。';

  @override
  String get playlistImportedName => '匯入的播放清單';

  @override
  String get playlistSmartNotExportable => '智慧播放清單沒有固定條目，不能匯出';

  @override
  String get playlistM3uSubtitle => '相容大多數播放器、車載和 NAS';

  @override
  String get playlistXspfSubtitle => 'XML 格式，保留藝人和標題後設資料';

  @override
  String playlistExportFormat(String format) {
    return '匯出 $format';
  }

  @override
  String get playlistM3uExportHint =>
      '檔案是 UTF-8 編碼的 .m3u8，可以複製後貼上到別處，或直接儲存到裝置。';

  @override
  String get playlistXspfExportHint =>
      '檔案是 UTF-8 編碼的 .xspf（XML），適合保留藝人/標題並匯入其他播放器。';

  @override
  String get playlistCopy => '複製';

  @override
  String get playlistSaveFile => '儲存檔案';

  @override
  String playlistSaved(String fileName) {
    return '已儲存 $fileName';
  }

  @override
  String get playlistPickPlaylistFile => '選擇播放列表';

  @override
  String get playlistImportNoContent => '請選擇播放清單檔案或貼上內容';

  @override
  String get playlistChooseFile => '選擇檔案';

  @override
  String get playlistPasteFromClipboard => '從剪貼簿貼上';

  @override
  String get playlistImportHint =>
      '把 .m3u / .m3u8 / .xspf 的內容貼上到這裡，或者點上面的“選擇檔案”';

  @override
  String get playlistImporting => '匯入中…';

  @override
  String get playlistImport => '匯入';

  @override
  String get playlistImportDone => '匯入完成';

  @override
  String playlistImportCounts(int matched, int unmatched) {
    return '匹配 $matched 首 · 未匹配 $unmatched 個';
  }

  @override
  String get playlistUnmatchedPaths => '未匹配的路徑';

  @override
  String get playlistOpenPlaylist => '開啟播放清單';

  @override
  String get playlistSmartRulesTitle => '智慧播放清單規則';

  @override
  String get playlistRulesIntro => '條件在核心裡即時求值；同一分組內 AND / OR 可以任意巢狀。';

  @override
  String get playlistSaveRules => '儲存規則';

  @override
  String get playlistCondition => '條件';

  @override
  String get playlistNot => '取反（NOT）';

  @override
  String get playlistMatchAll => '全部滿足 AND';

  @override
  String get playlistMatchAny => '任意滿足 OR';

  @override
  String get playlistDeleteGroup => '刪除分組';

  @override
  String get playlistEmptyOr => '空 OR 組匹配不到任何歌曲';

  @override
  String get playlistEmptyAnd => '空 AND 組不過濾（匹配全部歌曲）';

  @override
  String get playlistAddCondition => '新增條件';

  @override
  String get playlistAddOrGroup => '新增 OR 分組';

  @override
  String get playlistAnyHolds => '組內任意一條成立即可';

  @override
  String get playlistAllHold => '組內全部條件都要成立';

  @override
  String get playlistField => '欄位';

  @override
  String get playlistDeleteCondition => '刪除條件';

  @override
  String get playlistValue => '值';

  @override
  String get playlistValueList => '值（逗號分隔）';

  @override
  String get playlistYes => '是';

  @override
  String get playlistNo => '否';

  @override
  String get playlistMin => '最小值';

  @override
  String get playlistMax => '最大值';

  @override
  String get playlistOtherSettings => '其他設定';

  @override
  String get playlistLimitLabel => '最多多少首（留空 = 不限，最大 5000）';

  @override
  String get playlistSort => '排序';

  @override
  String get playlistSortDefault => '預設';

  @override
  String get playlistDescending => '倒序';

  @override
  String playlistRulesInvalid(String e) {
    return '規則無效：$e';
  }

  @override
  String get playlistPreviewing => '正在預覽…';

  @override
  String get playlistSyncFromServer => '同步伺服器播放清單';

  @override
  String get playlistSyncFromServerTitle => '選擇要同步的媒體伺服器';

  @override
  String get playlistSyncFromServerHint => '拉取伺服器上的播放清單並在本地建立雙向同步關聯。';

  @override
  String get playlistSyncAllServers => '同步全部媒體伺服器';

  @override
  String get playlistNoMediaServers =>
      '尚未新增 OpenSubsonic / Jellyfin / Emby / Plex 媒體伺服器';

  @override
  String get playlistPushToServer => '推送到媒體伺服器';

  @override
  String get playlistPushToServerTitle => '推送播放清單到媒體伺服器';

  @override
  String playlistPushToServerHint(String name) {
    return '將在所選媒體伺服器上建立「$name」並建立雙向寫回繫結（僅包含屬於該伺服器的曲目）。';
  }

  @override
  String playlistPushedPlaylistToServer(String name, String server) {
    return '已將「$name」推送至「$server」並建立雙向同步';
  }

  @override
  String get settingsTitle => '設定';

  @override
  String get settingsGroupMusic => '音樂';

  @override
  String get settingsGroupGeneral => '通用';

  @override
  String get settingsGroupMore => '更多';

  @override
  String get settingsPlaybackHint => '輸出裝置、無縫播放、均衡器、睡眠定時';

  @override
  String get settingsAppearanceHint => '主題、語言、播放頁樣式與歌詞';

  @override
  String get settingsAppearanceHintDesktop => '主題、語言、播放頁樣式與歌詞';

  @override
  String get settingsSearchHint => '查詢設定';

  @override
  String get settingsSearchEmpty => '沒有匹配的設定';

  @override
  String get settingsLyrics => '歌詞';

  @override
  String get settingsLyricsHint => '歌詞樣式和舞臺效果';

  @override
  String get settingsOrganize => '整理資料庫';

  @override
  String get settingsOrganizeHint => '資料庫檢查和待確認的補全';

  @override
  String get settingsAdvanced => '高階';

  @override
  String get settingsAdvancedHint => '獨佔輸出、ReplayGain、聽歌記錄、備份、日誌';

  @override
  String get settingsPluginsHint => '管理外掛、預設社群目錄與外掛源';

  @override
  String get settingsAboutHint => '版本、作者、問題反饋與專案資訊';

  @override
  String get settingsSourcesNone => '還沒有音樂來源，從這裡新增音樂資料夾';

  @override
  String get settingsSetupTitle => '先把音樂加進來';

  @override
  String get settingsSetupBody =>
      '新增這臺裝置上的音樂資料夾，或者連線 NAS / 媒體伺服器。Lekis 會自動掃描並整理。';

  @override
  String get settingsSetupAction => '新增音樂';

  @override
  String get settingsNormalize => '音量平衡';

  @override
  String get settingsNormalizeHint => '讓不同歌曲的響度更接近（ReplayGain）';

  @override
  String get settingsAudioOutput => '音訊輸出';

  @override
  String get settingsServicesGroup => '服務與擴充套件';

  @override
  String get settingsScrobbleHint => '把聽過的歌上報到 Last.fm / ListenBrainz';

  @override
  String get settingsDataGroup => '資料';

  @override
  String get settingsPlayback => '播放';

  @override
  String get settingsOutputDevice => '輸出裝置';

  @override
  String get settingsSystemDefault => '跟隨系統預設';

  @override
  String settingsDefaultSuffix(String name) {
    return '$name（預設）';
  }

  @override
  String get settingsNoDevices => '沒有找到可用的輸出裝置';

  @override
  String get settingsRefreshDevices => '重新整理裝置列表';

  @override
  String get settingsOutputMode => '輸出模式';

  @override
  String get settingsModeShared => '共享';

  @override
  String get settingsModeExclusive => '獨佔';

  @override
  String get settingsModeSharedHint => '和其他應用一起出聲，系統會混音並可能重取樣。';

  @override
  String get settingsModeExclusiveHint =>
      '獨佔輸出裝置，音訊不經系統混音、按原始取樣率直送（位元完美）。獨佔播放時音量與 ReplayGain 不生效；播放期間其他應用將無法出聲。';

  @override
  String get settingsExclusiveUnsupported => '當前裝置不支援獨佔模式';

  @override
  String get settingsUsbBitPerfect => 'USB DAC 位元完美直出';

  @override
  String get settingsUsbBitPerfectHint =>
      '繞過系統混音器，按原始取樣率和位深直送 USB DAC（優先使用 Android 14+ 原生位元完美混音器，系統未提供時自動啟用底層 USB Audio UAC1/UAC2 直出驅動）。直出時播放器音量、ReplayGain、均衡器和淡入淡出不生效，也沒有無縫播放。';

  @override
  String get settingsUsbStatus => '直出狀態';

  @override
  String get settingsUsbStatusUnavailable => '此平臺不支援';

  @override
  String get settingsUsbStatusNoDevice => '沒有連線 USB 音訊裝置，正在使用普通輸出';

  @override
  String settingsUsbStatusOldAndroid(int sdk) {
    return '需要 Android 14 或更高（當前 API $sdk），正在使用普通輸出';
  }

  @override
  String settingsUsbStatusUnsupported(String device) {
    return '$device 不支援位元完美輸出，正在使用普通輸出';
  }

  @override
  String settingsUsbStatusReady(String device) {
    return '已就緒：$device，下一首開始直出';
  }

  @override
  String settingsUsbStatusActive(String device, String format) {
    return '正在直出：$device · $format';
  }

  @override
  String settingsUsbStatusFailed(String reason) {
    return '直出失敗，本曲使用普通輸出：$reason';
  }

  @override
  String get settingsUsbUnknownDevice => 'USB 裝置';

  @override
  String settingsUsbContainer(int bits) {
    return '裝置 $bits 位容器';
  }

  @override
  String get settingsUsbBypassedNote => '音量、ReplayGain、均衡器、淡入淡出已旁路；無縫播放不可用。';

  @override
  String get settingsUsbMixerDefaultNote =>
      '已按檔案取樣率鎖定 USB 混音器。播放器裡的音量、ReplayGain、均衡器和淡入淡出被旁路。手機沒有宣告位元完美透傳，系統音量可能仍然生效。';

  @override
  String get settingsUsbResampledNote =>
      '這首的取樣率不在裝置列表裡，已鎖定到列表中的整數倍並在解碼時重取樣。音量和均衡器仍然生效。這不是位元完美。';

  @override
  String get settingsUsbRateLockedNote =>
      '已鎖定到裝置列出的取樣率，樣本仍經過普通混音。音量和均衡器仍然生效。這不是位元完美。';

  @override
  String get settingsUsbRateLockReadyNote =>
      '這臺裝置沒有宣告位元完美混音器。播放時仍會把 DAC 鎖到曲目取樣率，或鎖到它的整數倍。';

  @override
  String get settingsUsbPermissionNote =>
      '請在系統彈窗中授予 USB 訪問許可權以啟用底層位元完美直出（保留 DAC 自身硬體音量；若此前取消過，可重新開關或拔插再次彈窗）。授權前會先回退到系統鎖頻輸出。';

  @override
  String get settingsGapless => '無縫播放';

  @override
  String get settingsVideo => '影片播放';

  @override
  String get settingsVideoHint => '在曲目選單顯示“觀看影片”；官方「影片播放」外掛預設開啟，關閉後隱藏整個入口';

  @override
  String get settingsGaplessHint => '去掉曲目之間的靜音間隙，現場專輯和古典樂更連貫';

  @override
  String get settingsCrossfade => '交叉淡入淡出';

  @override
  String get settingsCrossfadeHint => '切歌時用等功率混音平滑過渡；同一張專輯連續播放時自動保持無縫';

  @override
  String get settingsCrossfadeOff => '關閉';

  @override
  String settingsCrossfadeSeconds(int s) {
    return '$s 秒';
  }

  @override
  String get settingsCrossfadeSmartSilence => '智慧跳過尾聲靜音';

  @override
  String get settingsCrossfadeSmartSilenceHint =>
      '用 EBU R128 響度檢測曲目末尾的長時間靜音，提前觸發淡入下一首';

  @override
  String get settingsReplayGain => 'ReplayGain 模式';

  @override
  String get settingsReplayGainHint =>
      '按檔案裡的 ReplayGain 資訊統一響度：按曲目讓每首一樣響，按專輯保留專輯內的起伏';

  @override
  String get settingsRgTrack => '按曲目';

  @override
  String get settingsRgAlbum => '按專輯';

  @override
  String get settingsRgOff => '關閉';

  @override
  String get settingsSleepTimer => '睡眠定時';

  @override
  String get settingsSleepTimerHint => '到點自動暫停播放；只在本機生效。';

  @override
  String get settingsAppearance => '外觀';

  @override
  String get settingsTheme => '主題';

  @override
  String get settingsThemeSystem => '跟隨系統';

  @override
  String get settingsThemeLight => '淺色';

  @override
  String get settingsThemeDark => '深色';

  @override
  String get settingsThemeOled => '純黑';

  @override
  String get settingsAccentColor => '強調色';

  @override
  String get settingsAccentColorHint => '選擇應用內的高亮顏色，按鈕、進度條和選中狀態都會跟著變化';

  @override
  String get settingsThemeOledHint => '純黑適合 OLED 螢幕，更省電';

  @override
  String get settingsLanguage => '語言';

  @override
  String get settingsLanguageHint => '切換介面語言（簡體中文 / English），立即生效';

  @override
  String get settingsLanguageSystem => '跟隨系統';

  @override
  String get settingsNowPlayingStyle => '播放頁樣式';

  @override
  String get settingsNowPlayingStyleHint => '切換正在播放頁主視覺：經典封面、黑膠唱片（帶旋轉與唱臂）或復古磁帶';

  @override
  String get settingsNowPlayingCover => '封面';

  @override
  String get settingsNowPlayingVinyl => '黑膠唱片';

  @override
  String get settingsNowPlayingCassette => '磁帶';

  @override
  String get settingsTabBarStyle => '顯示樣式';

  @override
  String get settingsTabBarStyleHint =>
      '液態玻璃為懸浮導航、迷你播放器、索引條與膠囊按鈕提供通透高光與彈簧動效；扁平更利落、開銷更低。';

  @override
  String get settingsTabBarLiquid => '液態玻璃';

  @override
  String get settingsTabBarLiquidHint => '模糊 · 流動 · 彈簧';

  @override
  String get settingsTabBarFlat => '扁平';

  @override
  String get settingsTabBarFlatHint => '純色 · 快速 · 低開銷';

  @override
  String get settingsNavBarPosition => '導航欄位置';

  @override
  String get settingsNavBarPositionHint =>
      '預設底部居中懸浮；選左側或右側時靜態按鈕自動避讓，橫滑畫廊可從玻璃下方穿過。';

  @override
  String get settingsNavBarBottom => '底部';

  @override
  String get settingsNavBarLeft => '左側';

  @override
  String get settingsNavBarRight => '右側';

  @override
  String get settingsLyricsStage => '歌詞樣式';

  @override
  String get settingsStyleEnsemble => '聲部';

  @override
  String get settingsLyricsPresets => '歌詞舞臺預設';

  @override
  String get settingsLyricsStageHint => '經典逐行滾動，對頁呈現相鄰兩句，聲部按歌詞標記展示對唱與和聲。';

  @override
  String get settingsStyleClassic => '經典';

  @override
  String get settingsStyleFlow => '流動';

  @override
  String get settingsStyleSteps => '階梯';

  @override
  String get settingsStyleTilt => '傾斜';

  @override
  String get settingsStyleFacing => '對頁';

  @override
  String get settingsLyricsSparks => '火花';

  @override
  String get settingsLyricsSparksHint => '舞臺樣式下，唱到每個字時飛出細小的光點，最後一句更明顯';

  @override
  String get settingsLyricsRuby => '注音歌詞';

  @override
  String get settingsLyricsRubyHint =>
      '中文歌詞在漢字上方標拼音；日文歌詞可標假名或羅馬音。本地計算、不聯網；經典歌詞檢視生效';

  @override
  String get settingsLyricsFontSize => '歌詞字號';

  @override
  String get settingsLyricsFontSizeHint => '調整正在播放歌詞的字號，舞臺和經典檢視都會生效';

  @override
  String get settingsLyricsFontSmall => '小';

  @override
  String get settingsLyricsFontNormal => '標準';

  @override
  String get settingsLyricsFontLarge => '大';

  @override
  String get settingsLyricsFontXLarge => '特大';

  @override
  String get settingsLyricsTranslation => '顯示歌詞翻譯';

  @override
  String get settingsLyricsTranslationHint => '歌詞裡帶翻譯/羅馬音時在原文下方顯示；關閉後只顯示原文';

  @override
  String get settingsLyricsDialButton => '顯示曲目刻度按鈕';

  @override
  String get settingsLyricsDialButtonHint => '在播放頁右上角顯示進入曲目刻度的入口，預設隱藏';

  @override
  String get settingsLyricsSourceBadge => '顯示歌詞來源';

  @override
  String get settingsLyricsSourceBadgeHint =>
      '在歌詞左下角顯示來源和格式，例如「線上歌詞 · LRC」，預設隱藏';

  @override
  String get settingsLyricsOffsetBar => '顯示歌詞偏移快捷條';

  @override
  String get settingsLyricsOffsetBarHint =>
      '在歌詞右下角顯示提前 / 延後 / 重置按鈕，預設隱藏；「更多」選單裡仍可調整';

  @override
  String get settingsRubyOff => '關閉';

  @override
  String get settingsRubyPlain => '拼音';

  @override
  String get settingsRubyTone => '帶聲調';

  @override
  String get settingsRubyToneNum => '聲調數字';

  @override
  String get settingsRubyKana => '日文假名';

  @override
  String get settingsRubyRomaji => '日文羅馬音';

  @override
  String get settingsSystem => '系統';

  @override
  String get settingsDesktopTrayEnabled => '顯示系統匣圖示';

  @override
  String get settingsDesktopTrayEnabledHint =>
      '在 Windows 通知區域顯示 Lekis，可右鍵控制播放，雙擊恢復視窗。';

  @override
  String get settingsDesktopTrayCloseToTray => '關閉視窗時最小化到系統匣';

  @override
  String get settingsDesktopTrayCloseToTrayHint =>
      '點關閉按鈕只隱藏視窗，音樂繼續播放；請從系統匣選單退出以結束程序。';

  @override
  String get settingsDesktopTrayNeedsIcon => '先啟用系統匣圖示，隱藏視窗後才有入口恢復。';

  @override
  String get settingsLibrary => '資料庫';

  @override
  String get settingsSources => '音樂來源';

  @override
  String get settingsSourcesHint => '管理本地資料夾、NAS 和媒體伺服器';

  @override
  String get settingsEnrichReview => '待確認的補全';

  @override
  String get settingsEnrichReviewHint => '檢查自動找到的封面、歌詞和標籤';

  @override
  String get settingsLibraryHealth => '資料庫檢查';

  @override
  String get settingsLibraryHealthHint => '查詢重複歌曲、缺失標籤 / 封面 / 歌詞和不可讀檔案';

  @override
  String get settingsUnifiedAutoMerge => '統一資料庫自動合併';

  @override
  String get settingsUnifiedAutoMergeHint =>
      '掃描完成後自動合併多個音樂來源裡的同一首歌，播放時優先選無損/本地源';

  @override
  String get settingsUnifiedMergeNow => '立即合併重複音樂來源';

  @override
  String get settingsUnifiedMergeNowHint => '按標籤或 Chromaprint 音訊指紋掃描跨音樂來源的同一首歌';

  @override
  String get settingsUnifiedMergeDialogTitle => '統一資料庫合併';

  @override
  String get settingsUnifiedMergeDialogBody =>
      '將不同音樂來源裡的同一首歌合併為一條記錄（已手動拆分的曲目不會被重新合併）。';

  @override
  String get settingsUnifiedMergeQuick => '快速標籤合併';

  @override
  String get settingsUnifiedMergeQuickHint =>
      '按歌名、藝人、時長與 MusicBrainz ID 匹配，數秒內完成';

  @override
  String get settingsUnifiedMergeFingerprint => '深度音訊指紋合併';

  @override
  String get settingsUnifiedMergeFingerprintHint =>
      '計算本地/已快取檔案的 Chromaprint 聲學指紋，識別標籤不一致的同一錄音';

  @override
  String get settingsUnifiedMergeRunning => '正在掃描併合並…';

  @override
  String get settingsUnifiedMergeNone => '未發現可合併的跨源重複曲目';

  @override
  String get settingsStorageSection => '儲存與快取';

  @override
  String get settingsStorage => '儲存管理';

  @override
  String get settingsStorageHint => '按類別檢視空間佔用、設定 NAS 流媒體快取上限並一鍵清理';

  @override
  String get settingsStorageTotalUsed => '總佔用空間';

  @override
  String get settingsStorageBreakdown => '空間分佈';

  @override
  String get settingsStorageStreamCacheSection => 'NAS 流媒體播放快取';

  @override
  String get settingsStorageStreamCacheLimit => '播放快取上限';

  @override
  String get settingsStorageStreamCacheLimitHint =>
      '播放 NAS / 媒體伺服器曲目時自動快取到本地，斷網時優先播已快取的歌，超出上限按最近使用自動淘汰';

  @override
  String get settingsStorageLimitOff => '關閉快取';

  @override
  String get settingsStorageCategoryArtwork => '封面與圖片快取';

  @override
  String get settingsStorageCategoryStreamCache => '流媒體播放快取';

  @override
  String get settingsStorageCategoryOffline => '離線下載';

  @override
  String get settingsStorageCategoryOther => '其他臨時快取';

  @override
  String get settingsStorageCategoryDatabase => '資料庫資料庫';

  @override
  String get settingsStorageDatabaseHint => '儲存曲庫索引、播放清單與設定，不支援清理';

  @override
  String get settingsStorageClear => '清理';

  @override
  String get settingsStorageClearAllCaches => '一鍵清理全部快取';

  @override
  String get settingsStorageClearAllCachesHint =>
      '清理封面快取、流媒體播放快取與臨時檔案，保留離線下載和資料庫';

  @override
  String settingsStorageCleared(String size) {
    return '已釋放 $size 空間';
  }

  @override
  String get settingsStorageConfirmOfflineTitle => '清理全部離線下載？';

  @override
  String get settingsStorageConfirmOfflineBody =>
      '這會刪除所有手動離線下載的本地音訊副本，之後可在聯網時重新下載。';

  @override
  String settingsStorageMemoryCacheHint(String mem) {
    return '含記憶體圖片快取 $mem';
  }

  @override
  String get settingsStorageRefresh => '重新整理佔用統計';

  @override
  String get settingsWriteEnrichSidecarsHint =>
      '在專輯/歌曲目錄儲存 cover.jpg、同名 .lrc 與 .lekis-meta.json（標籤覆蓋、歌詞偏移與無匹配快取），供其它裝置直接複用；只讀共享與媒體伺服器自動跳過';

  @override
  String get settingsSidecarBackfillDone =>
      '已開啟 · 封面/歌詞與 .lekis-meta.json 會在補全和編輯後自動寫入目錄，已有結果已寫回';

  @override
  String get settingsSidecarBackfillPending =>
      '已開啟 · 正在或將在後臺把已有補全結果寫回目錄（離線 NAS 會在下次啟動自動重試）';

  @override
  String get settingsSidecarBackfillNowHint =>
      '把本機已補全的封面、歌詞與標籤修改補寫到可寫的本地和 NAS 目錄，方便其它裝置直接複用';

  @override
  String get settingsSidecarBackfillStarted => '已開始在後臺寫回側車檔案，只讀共享會自動跳過';

  @override
  String get settingsWriteSharedIndexHint =>
      '掃完後在音樂來源根目錄儲存 .lekis/index/ 標籤快取，其它裝置首次掃同一 NAS 或行動硬碟時免重讀音訊檔案';

  @override
  String settingsPendingCount(int n) {
    return '$n 條待確認';
  }

  @override
  String get settingsDownloads => '下載';

  @override
  String get settingsDownloadsHint => '離線快取、下載佇列和失敗重試';

  @override
  String get settingsPlugins => '外掛';

  @override
  String get settingsPluginsManage => '管理外掛';

  @override
  String get settingsPluginsEmpty => '未安裝外掛';

  @override
  String get settingsPluginLoadFailed => '讀取外掛列表失敗';

  @override
  String get settingsScrobbling => '聽歌記錄';

  @override
  String get settingsScrobbleEnable => '上報聽歌記錄';

  @override
  String get settingsScrobbleEnableHint =>
      '按 Last.fm 規則（超過 30 秒，且聽滿一半或 4 分鐘）自動上報；斷網時排隊，聯網後補報。';

  @override
  String get settingsScrobbleService => '服務';

  @override
  String get settingsScrobbleAccount => '賬號與憑據';

  @override
  String get settingsScrobbleUsername => '使用者名稱';

  @override
  String get settingsScrobbleNowPlaying => '傳送“正在播放”';

  @override
  String get settingsScrobbleNowPlayingHint => '播放開始時把當前曲目顯示在服務上';

  @override
  String get settingsScrobbleSave => '儲存';

  @override
  String get settingsScrobbleTest => '測試連線';

  @override
  String get settingsScrobbleTesting => '正在測試…';

  @override
  String get settingsScrobbleSaved => '聽歌記錄設定已儲存';

  @override
  String get settingsScrobbleTestOk => '連線正常';

  @override
  String get settingsScrobbleTestFailed => '連線測試失敗';

  @override
  String get settingsScrobbleClearSecrets => '清除已儲存的憑據';

  @override
  String get settingsScrobbleSecretKept => '留空保留已儲存的值';

  @override
  String get settingsScrobbleNotConfigured => '缺少憑據，尚未啟用上報';

  @override
  String get settingsScrobbleDisabled => '未啟用';

  @override
  String get settingsScrobbleReady => '已就緒';

  @override
  String get settingsScrobbleLastSuccess => '最近成功';

  @override
  String get settingsBackup => '備份與恢復';

  @override
  String get settingsDiagnostics => '診斷';

  @override
  String get settingsDiagnosticLogs => '診斷日誌';

  @override
  String get settingsDiagnosticLogsHint => '檢視最近的核心日誌並複製；敏感欄位已自動打碼';

  @override
  String get settingsAbout => '關於';

  @override
  String get settingsAppVersion => '應用版本';

  @override
  String get settingsCoreVersion => '核心版本';

  @override
  String get settingsAuthor => '作者';

  @override
  String get settingsGithubRepo => 'GitHub 倉庫';

  @override
  String get settingsReportBug => '提交 Bug / 反饋建議';

  @override
  String get settingsReportBugHint => '附帶診斷包，一鍵在 GitHub 提交問題或建議';

  @override
  String get settingsReportProblem => '反饋問題';

  @override
  String get settingsReportProblemIntro =>
      '診斷包只包含版本、介面配置和已脫敏的最近日誌；不會自動上傳。你可以先儲存檢視，再決定是否提交。';

  @override
  String get settingsReportProblemDescription => '問題描述（可選）';

  @override
  String get settingsReportProblemDescriptionHint =>
      '例如：播放某一首歌時歌詞不顯示。這裡的內容會寫進診斷包和 Issue。';

  @override
  String get settingsReportProblemIncludeDeviceId => '附帶裝置 ID';

  @override
  String get settingsReportProblemIncludeDeviceIdHint =>
      '預設關閉。裝置 ID 只用於把同一臺裝置的多次反饋關聯起來。';

  @override
  String get settingsReportProblemEnvironment => '將附帶的環境資訊';

  @override
  String get settingsReportProblemSaveBundle => '儲存診斷包';

  @override
  String get settingsReportProblemOpenIssue => '在 GitHub 提交 Issue';

  @override
  String get settingsReportProblemSaveHint =>
      '儲存後把 zip 拖進 GitHub Issue 的附件框即可。';

  @override
  String get settingsReportProblemSaved => '診斷包已儲存';

  @override
  String get settingsReportProblemSaveFailed => '儲存診斷包失敗';

  @override
  String get settingsReportProblemIssueFallback => '無法開啟瀏覽器，Issue 連結已複製';

  @override
  String get settingsReportProblemCopyEnvironment => '複製環境資訊';

  @override
  String get settingsReportProblemCopied => '環境資訊已複製';

  @override
  String get settingsCheckUpdates => '檢查更新';

  @override
  String get settingsCheckUpdatesHint => '從 GitHub Releases 檢測新版本並獲取安裝包';

  @override
  String get settingsCheckingUpdates => '正在檢查更新…';

  @override
  String settingsUpToDate(String v) {
    return '已是最新版本（v$v）';
  }

  @override
  String settingsUpdateAvailableTitle(String v) {
    return '發現新版本 v$v';
  }

  @override
  String settingsUpdateAvailableSubtitle(String v) {
    return '新版本 v$v 可用，點選更新';
  }

  @override
  String settingsUpdateReadySubtitle(String v) {
    return 'v$v 已下載就緒，點選立即重啟更新';
  }

  @override
  String get settingsDownloadUpdate => '立即下載升級';

  @override
  String get settingsDownloadAndUpdate => '下載並更新';

  @override
  String get settingsRestartToUpdate => '立即重啟更新';

  @override
  String get settingsRestartingToUpdate => '正在重啟並應用更新…';

  @override
  String get settingsUpdateReadyHint => '新版本已校驗並解壓完成，重啟應用即可生效。';

  @override
  String get settingsVerifyingUpdate => '正在校驗 SHA-256…';

  @override
  String get settingsExtractingUpdate => '正在解壓更新包…';

  @override
  String get settingsDownloadingUpdate => '正在下載更新…';

  @override
  String get settingsLater => '稍後';

  @override
  String get settingsIgnoreUpdate => '忽略此版本';

  @override
  String get settingsRetry => '重試';

  @override
  String get settingsCancel => '取消';

  @override
  String get settingsViewReleasePage => '檢視釋出頁';

  @override
  String get settingsUpdateCheckFailed => '檢查更新失敗，請稍後重試';

  @override
  String get settingsLicense => '開源協議';

  @override
  String get settingsNameOriginTitle => '名字由來';

  @override
  String get settingsNameOriginBody =>
      '靈感源自雷克斯獸（Lekismon / レキスモン）與雷克斯兔（Rex rabbit），希望它像月下奔跑的兔影一樣輕盈、敏捷而通透。';

  @override
  String get settingsLinkCopiedFallback => '無法直接開啟瀏覽器，已複製連結到剪貼簿';

  @override
  String get settingsDeviceId => '裝置 ID';

  @override
  String get settingsCopy => '複製';

  @override
  String get settingsCopied => '已複製';

  @override
  String get settingsUnavailable => '不可用';

  @override
  String get settingsSaveFailed => '儲存設定失敗';

  @override
  String get sourcesTitle => '音樂來源';

  @override
  String get sourcesAddSource => '新增音樂來源';

  @override
  String get sourcesEditSource => '編輯音樂來源';

  @override
  String get sourcesEmptyTitle => '還沒有音樂來源';

  @override
  String get sourcesEmptyBody => '新增一個本地資料夾、NAS 共享或媒體伺服器，Lekis 會自動整理你的音樂。';

  @override
  String get sourcesLoadFailed => '讀取音樂來源列表失敗';

  @override
  String get sourcesRetry => '重試';

  @override
  String get sourcesSelectHint => '選擇左側的音樂來源檢視詳情，或新增一個新的音樂來源。';

  @override
  String get sourcesReachable => '線上';

  @override
  String get sourcesUnreachable => '無法連線';

  @override
  String get sourcesReachabilityUnknown => '未檢測';

  @override
  String get sourcesDisabled => '已停用';

  @override
  String get sourcesNeverScanned => '尚未掃描';

  @override
  String sourcesLastScanOk(String when) {
    return '$when 掃描完成';
  }

  @override
  String sourcesLastScanFailed(String when, String why) {
    return '$when 掃描失敗：$why';
  }

  @override
  String sourcesLastScan(String when, int added, int updated, int removed) {
    return '$when 掃描完成：新增 $added，更新 $updated，移除 $removed';
  }

  @override
  String get sourcesJustNow => '剛剛';

  @override
  String sourcesMinutesAgo(int m) {
    return '$m 分鐘前';
  }

  @override
  String sourcesHoursAgo(int h) {
    return '$h 小時前';
  }

  @override
  String sourcesDaysAgo(int d) {
    return '$d 天前';
  }

  @override
  String get sourcesScanStarting => '準備掃描…';

  @override
  String get sourcesPhaseWalking => '正在查詢檔案';

  @override
  String get sourcesPhaseReadingTags => '正在讀取標籤';

  @override
  String get sourcesPhaseArtwork => '正在處理封面';

  @override
  String get sourcesPhaseWritingSharedIndex => '正在寫入共享索引';

  @override
  String get sourcesRescan => '重新掃描';

  @override
  String get sourcesScanAll => '掃描全部音樂來源';

  @override
  String get sourcesNoEnabledSources => '沒有已啟用的音樂來源';

  @override
  String sourcesScanAllStarted(int count) {
    return '開始掃描 $count 個音樂來源';
  }

  @override
  String get sourcesSyncNow => '立即同步';

  @override
  String sourcesSyncDone(int pushed, int pulled, int applied) {
    return '同步完成：推送 $pushed，拉取 $pulled，應用 $applied';
  }

  @override
  String get sourcesScanStarted => '已開始掃描';

  @override
  String get sourcesDetailKind => '型別';

  @override
  String get sourcesDetailAddress => '地址';

  @override
  String get sourcesDetailPath => '路徑';

  @override
  String get sourcesDetailStatus => '狀態';

  @override
  String get sourcesDetailLastScan => '上次掃描';

  @override
  String get sourcesDetailCredential => '密碼';

  @override
  String get sourcesDetailUsername => '使用者名稱';

  @override
  String get sourcesCredentialSaved => '已儲存';

  @override
  String get sourcesCredentialNotSet => '未儲存';

  @override
  String get sourcesCredentialGuest => '訪客連線，無需密碼';

  @override
  String get sourcesCredentialAnonymous => '匿名訪問，無需密碼';

  @override
  String get sourcesTestConnection => '測試連線';

  @override
  String get sourcesTesting => '正在測試…';

  @override
  String get sourcesTestSuccess => '連線成功';

  @override
  String get sourcesEdit => '編輯';

  @override
  String get sourcesDeleteSource => '刪除音樂來源';

  @override
  String get sourcesDeleteTitle => '刪除這個音樂來源？';

  @override
  String sourcesDeleteBody(String name) {
    return '“$name”和它的曲目索引會被刪除，已儲存的密碼也會一併清掉。這個操作不能撤銷。';
  }

  @override
  String get sourcesDelete => '刪除';

  @override
  String get sourcesDeleted => '音樂來源已刪除';

  @override
  String get sourcesDeletedCredentialLeft => '音樂來源已刪除，但憑據沒能清理乾淨';

  @override
  String get sourcesKindLocal => '本地資料夾';

  @override
  String get sourcesKindSmb => 'SMB 共享';

  @override
  String get sourcesKindRadio => '網路電臺';

  @override
  String get sourcesKindPlugin => '外掛';

  @override
  String get sourcesKindLocalHint => '這臺裝置上的音樂資料夾';

  @override
  String get sourcesKindSmbHint => 'Windows 共享、群暉 / 威聯通等 NAS';

  @override
  String get sourcesKindWebDavHint => 'NAS、網盤或任何 WebDAV 服務';

  @override
  String get sourcesKindOpenSubsonicHint => 'Navidrome、Gonic、Airsonic 等';

  @override
  String get sourcesKindJellyfinHint => '用 API 金鑰連線 Jellyfin 伺服器';

  @override
  String get sourcesKindPlexHint => '用 Plex Token 連線';

  @override
  String get sourcesKindNfsHint => 'Linux NAS、群暉 / TrueNAS 的 NFS 匯出';

  @override
  String get sourcesKindSftpHint => '透過 SSH 訪問 NAS 或伺服器上的資料夾';

  @override
  String get sourcesChooseKind => '你的音樂放在哪裡？';

  @override
  String get sourcesChooseKindBody =>
      '大多數人從這臺裝置上的音樂資料夾開始。以後隨時可以再新增 NAS 或媒體伺服器。';

  @override
  String get sourcesRecommended => '推薦';

  @override
  String get sourcesKindLocalFeaturedHint => '選一個放音樂的資料夾，Lekis 會掃描裡面所有的子資料夾';

  @override
  String get sourcesGroupThisDevice => '這臺裝置';

  @override
  String get sourcesGroupNetwork => '網路上的音樂庫';

  @override
  String get sourcesGroupNetworkBody =>
      '家裡的 NAS、電腦共享或 Navidrome / Jellyfin / Plex 伺服器，需要地址和賬號。';

  @override
  String get sourcesGroupNetworkShare => '網路共享';

  @override
  String get sourcesGroupMediaServer => '媒體伺服器';

  @override
  String get sourcesLocalFormBody => '選一個放音樂的資料夾，Lekis 會掃描裡面所有的子資料夾並自動整理。';

  @override
  String get sourcesAddAndScan => '新增並掃描';

  @override
  String get sourcesAdding => '正在新增…';

  @override
  String get sourcesMoreOptions => '更多選項';

  @override
  String get sourcesMoreOptionsHint => '備用地址等，不改也能正常使用';

  @override
  String get sourcesFieldAlternates => '備用地址（可選）';

  @override
  String get sourcesFieldAlternatesHint => '每行一個，例如 Tailscale 或外網地址';

  @override
  String get sourcesFieldAlternatesHelper => '主地址連不上時按順序嘗試';

  @override
  String get sourcesDetailAlternate => '備用地址';

  @override
  String get sourcesDiscoveryTitle => '在你的網路上發現';

  @override
  String get sourcesDiscoveryBody =>
      '在同一網路裡搜尋 SMB、WebDAV 和 DLNA 裝置。點一下結果就能預填表單。';

  @override
  String get sourcesDiscoveryNothingYet => '沒有發現裝置。也可以在下面手動新增。';

  @override
  String get sourcesScanLan => '掃描區域網';

  @override
  String get sourcesScanningLan => '正在掃描…';

  @override
  String get sourcesScanAgain => '重新掃描';

  @override
  String get sourcesDiscoveryScanningBody =>
      '正在搜尋 mDNS、WS-Discovery 和 DLNA，最多需要幾秒。';

  @override
  String get sourcesDiscoveryEmpty => '沒有發現裝置。確認 NAS 已開機、和這臺裝置在同一網路，或手動填寫地址。';

  @override
  String get sourcesDiscoveryError => '掃描失敗';

  @override
  String get sourcesDiscoveryDlnaNote => 'DLNA 媒體伺服器，可能提供 SMB 共享';

  @override
  String get sourcesDiscoveryPickHint => '點一下結果，填好賬號就能選共享';

  @override
  String get sourcesBack => '返回';

  @override
  String get sourcesCancel => '取消';

  @override
  String get sourcesTestAndSave => '連線並儲存';

  @override
  String get sourcesSaveChanges => '儲存修改';

  @override
  String get sourcesSaving => '正在連線…';

  @override
  String get sourcesSavingChanges => '正在儲存…';

  @override
  String get sourcesSaved => '已新增，正在掃描';

  @override
  String get sourcesSavedChanges => '已儲存';

  @override
  String get sourcesSavedButScanFailed => '音樂來源已儲存，但第一次掃描沒能開始';

  @override
  String get sourcesFieldName => '名稱';

  @override
  String get sourcesFieldNameHint => '留空則自動命名';

  @override
  String get sourcesFieldHost => '主機';

  @override
  String get sourcesFieldHostHint => '例如 192.168.1.10 或 nas.local';

  @override
  String get sourcesFieldShare => '共享名';

  @override
  String get sourcesFieldShareHint => '例如 music';

  @override
  String get sourcesFieldPath => '子資料夾（可選）';

  @override
  String get sourcesFieldPathHint => '例如 FLAC/古典';

  @override
  String get sourcesFieldExport => '匯出路徑';

  @override
  String get sourcesFieldExportHint => '例如 /volume1/music';

  @override
  String get sourcesFieldNfsHostHint => '例如 192.168.1.10（需要 NFSv3）';

  @override
  String get sourcesNfsNotice => 'NFS 以匿名方式連線，需要在 NAS 的 NFS 許可權裡允許這臺裝置的 IP。';

  @override
  String get sourcesFieldPort => '埠（可選）';

  @override
  String get sourcesFieldSftpPath => '資料夾（可選）';

  @override
  String get sourcesFieldSftpPathHint => '例如 volume1/music，留空為根目錄';

  @override
  String get sourcesAuthPassword => '密碼';

  @override
  String get sourcesAuthKey => '私鑰';

  @override
  String get sourcesFieldPrivateKey => '私鑰';

  @override
  String get sourcesFieldPrivateKeyHint =>
      '貼上 OpenSSH 格式的私鑰全文，支援 Ed25519 / ECDSA';

  @override
  String get sourcesFieldKeyPassphrase => '私鑰密碼（可選）';

  @override
  String get sourcesNewPrivateKey => '新私鑰';

  @override
  String get sourcesKeySavedNotice => '私鑰已儲存，不需要重新貼上。需要修改時點“替換私鑰”。';

  @override
  String get sourcesReplaceKey => '替換私鑰';

  @override
  String get sourcesKeepKey => '保留已儲存的私鑰';

  @override
  String get sourcesListShares => '列出共享';

  @override
  String get sourcesListExports => '列出匯出';

  @override
  String get sourcesListingShares => '正在讀取…';

  @override
  String get sourcesSharesHint => '填好主機和賬號（或開啟訪客）後，點“列出共享”直接選，不用手打。';

  @override
  String get sourcesExportsHint => '填好主機後，點“列出匯出”直接選。';

  @override
  String get sourcesNoShares => '伺服器沒有返回可用的共享，請手動填寫。';

  @override
  String get sourcesSharesFailed => '讀取共享列表失敗';

  @override
  String get sourcesBrowseFolders => '瀏覽資料夾';

  @override
  String get sourcesBrowseTitle => '選擇資料夾';

  @override
  String get sourcesBrowseRoot => '根目錄';

  @override
  String get sourcesBrowseUp => '上一級';

  @override
  String get sourcesBrowseEmpty => '這裡沒有子資料夾';

  @override
  String get sourcesBrowseFailed => '讀取資料夾失敗';

  @override
  String get sourcesBrowseUseThis => '選這個資料夾';

  @override
  String get sourcesBrowseNeedsHost => '先填好主機地址';

  @override
  String get sourcesBrowseNeedsShare => '先選好共享';

  @override
  String get sourcesBrowseNeedsExport => '先填好匯出路徑';

  @override
  String get sourcesBrowseNeedsUrl => '先填好地址';

  @override
  String get sourcesFieldUrl => '地址';

  @override
  String get sourcesFieldWebDavUrlHint => '例如 https://nas.local:5006/music';

  @override
  String get sourcesFieldServerUrlHint => '例如 http://192.168.1.10:4533';

  @override
  String get sourcesFieldUsername => '使用者名稱';

  @override
  String get sourcesFieldPassword => '密碼';

  @override
  String get sourcesFieldApiKey => 'API 金鑰';

  @override
  String get sourcesFieldApiKeyHint => '在 Jellyfin 控制台 → API 金鑰 中建立';

  @override
  String get sourcesFieldPlexTokenHint => '在 Plex 網頁版的媒體資訊 → 檢視 XML 中可以找到';

  @override
  String get sourcesGuest => '以訪客身份連線';

  @override
  String get sourcesGuestHint => '共享不需要賬號密碼時開啟';

  @override
  String get sourcesShowPassword => '顯示密碼';

  @override
  String get sourcesHidePassword => '隱藏密碼';

  @override
  String get sourcesCredentialNotice => '密碼只交給 Lekis 核心儲存，不會寫進介面層的任何檔案。';

  @override
  String get sourcesCredentialSavedNotice => '密碼已儲存，不需要重新輸入。需要修改時點“替換密碼”。';

  @override
  String get sourcesReplacePassword => '替換密碼';

  @override
  String get sourcesKeepPassword => '保留已儲存的密碼';

  @override
  String get sourcesNewPassword => '新密碼';

  @override
  String get sourcesErrHostRequired => '請填寫主機地址';

  @override
  String get sourcesErrHostInvalid => '主機地址裡不能有空格或斜槓';

  @override
  String get sourcesErrShareRequired => '請填寫共享名';

  @override
  String get sourcesErrExportRequired => '請填寫匯出路徑';

  @override
  String get sourcesErrPortInvalid => '埠需要是 1~65535 之間的數字';

  @override
  String get sourcesErrPrivateKeyRequired => '請貼上私鑰';

  @override
  String get sourcesErrPrivateKeyInvalid => '這看起來不是私鑰（應包含 PRIVATE KEY）';

  @override
  String get sourcesErrUrlRequired => '請填寫地址';

  @override
  String get sourcesErrUrlInvalid => '地址需要以 http:// 或 https:// 開頭';

  @override
  String get sourcesErrUsernameRequired => '請填寫使用者名稱';

  @override
  String get sourcesErrPasswordRequired => '請填寫密碼';

  @override
  String get sourcesErrApiKeyRequired => '請填寫 API 金鑰';

  @override
  String get sourcesErrTokenRequired => '請填寫 Token';

  @override
  String get sourcesErrPathInvalid => '路徑裡不能包含 ..';

  @override
  String get sourcesPickFolder => '選擇資料夾';

  @override
  String get sourcesPickingFolder => '正在開啟資料夾選擇器…';

  @override
  String get sourcesFolderPickFailed => '無法開啟資料夾選擇器';

  @override
  String get sourcesAudioPermissionDenied =>
      '需要“音樂和音訊”許可權才能讀取本機音樂。請在系統設定裡允許後再試。';

  @override
  String get sourcesAndroidContentUri =>
      '這個資料夾是透過系統儲存框架選擇的，Lekis 暫時還不能直接讀取。請選擇“內部儲存”下的普通資料夾，例如 Music。';

  @override
  String get sourcesAndroidPermissionTitle => '需要訪問音樂檔案';

  @override
  String get sourcesAndroidPermissionBody =>
      'Lekis 需要“音樂和音訊”許可權才能讀取這個資料夾。請在系統設定 → 應用 → Lekis → 許可權 中允許，然後回來重新掃描。';

  @override
  String get sourcesOk => '知道了';

  @override
  String get sourcesErrNotFound => '找不到對應的資源，請檢查地址或路徑';

  @override
  String get sourcesErrInvalidArgument => '填寫的內容有誤，請檢查後再試';

  @override
  String get sourcesErrUnsupported => '暫不支援這種音樂來源';

  @override
  String get sourcesErrNotImplemented => '這個功能還沒做好';

  @override
  String get sourcesErrIo => '讀寫檔案時出錯';

  @override
  String get sourcesErrNetwork => '連不上，請檢查地址、埠和網路';

  @override
  String get sourcesErrAuth => '使用者名稱、密碼或金鑰不正確';

  @override
  String get sourcesErrDatabase => '資料庫出錯，請重啟應用後再試';

  @override
  String get sourcesErrDecode => '伺服器返回了無法識別的內容';

  @override
  String get sourcesErrPlugin => '外掛出錯';

  @override
  String get sourcesErrPermissionDenied => '沒有訪問許可權';

  @override
  String get sourcesErrCancelled => '已取消';

  @override
  String get sourcesErrRateLimited => '請求太頻繁，請稍後再試';

  @override
  String get sourcesErrInternal => '出現了意外錯誤';

  @override
  String get sourcesErrUnknown => '操作失敗';
}
