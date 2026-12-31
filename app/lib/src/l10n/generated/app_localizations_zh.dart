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
  String get settingsWriteEnrichSidecars => '补全结果写入音源文件夹';

  @override
  String get settingsSidecarBackfillNow => '立即写回已有补全结果';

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
      '选择一个所有设备都能访问的文件系统音源（如 NAS 的 SMB / WebDAV 共享）。月兔音乐会在其 .lekis/sync/ 目录下写入增量操作日志，不需要服务器或账号。';

  @override
  String get syncSourceLabel => '用于同步的音源';

  @override
  String get syncSourceNone => '未启用同步';

  @override
  String get syncNoFilesystemSources =>
      '还没有可用的文件系统音源（本地文件夹 / SMB / WebDAV / NFS / SFTP）。';

  @override
  String get syncAddSourceHint => '先在「音源」页添加 NAS 共享目录，再回来这里选择';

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
  String get syncAutoOnLaunchHint => '打开月兔音乐时自动与所选目录同步一次';

  @override
  String get syncNeverSynced => '尚未同步过';

  @override
  String get syncWhatIsSyncedTitle => '同步内容';

  @override
  String get syncWhatIsSyncedBody =>
      '喜欢、1–5 星评分、歌单与排序、播放次数、歌词偏移量与自定义标签；音频文件与本机设置不同步。';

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
  String get enrichEmptyBody => '月兔音乐自动找到的封面、歌词和标签，把握不大时会放在这里等你确认。';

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
  String get radioCustomEmptyBody => '添加一个 http/https 流地址，或者直接粘贴 M3U / PLS 歌单。';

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
    return '「$name」会从本机删除，收藏记录也会一起移除。';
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
  String get pluginInstallHint => '插件包根目录需要有 plugin.json，也可以放在唯一的顶层文件夹里';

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
    return '将删除「$name」及其插件数据，此操作不可撤销。';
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
  String get pluginPluginDirHint => '把插件文件夹或 .zip 放到这里也可以在下次启动时被扫描到';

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
  String get connectNearbyHint => '两台设备都要打开月兔音乐，并且连同一个网络';

  @override
  String get connectNoDevices => '还没发现设备。可以先在另一台设备上打开月兔音乐，或者按地址添加。';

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
      '连不上这台设备：请在它上面打开月兔音乐（手机要在前台或正在播放），并确认两台设备在同一个网络';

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
      '局域网里还没发现别的月兔音乐。在另一台设备上打开月兔音乐（同一个网络），它就会出现在这里。';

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
  String get connectSpatialEmptyHint => '在另一台设备上打开同一局域网下的月兔音乐，即可勾选组建立体声或空间环绕';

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
    return '「$name」和它的规则会被删除，曲目文件不受影响。';
  }

  @override
  String playlistDeleteBody(String name) {
    return '「$name」会被删除，曲目文件不受影响。';
  }

  @override
  String playlistActionFailed(String e) {
    return '操作失败：$e';
  }

  @override
  String playlistDeleted(String name) {
    return '已删除「$name」';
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
    return '已新建「$name」并添加';
  }

  @override
  String playlistAddedTo(String name) {
    return '已添加到「$name」';
  }

  @override
  String playlistAlreadyIn(String name) {
    return '「$name」里已经有这首歌了';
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
  String get playlistM3uExportHint => '文件是 UTF-8 编码的 .m3u8，可以复制后粘贴到别处，或直接保存到设备';

  @override
  String get playlistXspfExportHint =>
      '文件是 UTF-8 编码的 .xspf（XML），适合保留艺人/标题并导入其他播放器';

  @override
  String get playlistCopy => '复制';

  @override
  String get playlistSaveFile => '保存文件';

  @override
  String playlistSaved(String fileName) {
    return '已保存 $fileName';
  }

  @override
  String get playlistPickPlaylistFile => '选择歌单';

  @override
  String get playlistImportNoContent => '请选择歌单文件或粘贴内容';

  @override
  String get playlistChooseFile => '选择文件';

  @override
  String get playlistPasteFromClipboard => '从剪贴板粘贴';

  @override
  String get playlistImportHint =>
      '把 .m3u / .m3u8 / .xspf 的内容粘贴到这里，或者点上面的「选择文件」';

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
  String get playlistSyncFromServerHint => '拉取服务器上的歌单并在本地建立双向同步关联';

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
    return '将在所选媒体服务器上创建「$name」并建立双向写回绑定（仅包含属于该服务器的曲目）';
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
      '添加这台设备上的音乐文件夹，或者连接 NAS / 媒体服务器。月兔音乐会自动扫描并整理。';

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
  String get settingsModeSharedHint => '和其他应用一起出声，系统会混音并可能重采样';

  @override
  String get settingsModeExclusiveHint =>
      '独占输出设备，音频不经系统混音、按原始采样率直送（比特完美）。独占播放时音量与 ReplayGain 不生效；播放期间其他应用将无法出声。';

  @override
  String get settingsExclusiveUnsupported => '当前设备不支持独占模式';

  @override
  String get settingsUsbBitPerfect => 'USB DAC 比特完美直出';

  @override
  String get settingsUsbBitPerfectHint =>
      '绕过系统混音器，按原始采样率和位深直送 USB DAC（优先 Android 14+ 原生模式，否则启用 USB Audio 直出）。启用时音量、ReplayGain、均衡器、淡入淡出与无缝播放不可用。';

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
  String get settingsUsbBypassedNote => '播放器音量、ReplayGain、均衡器与淡入淡出不生效；无缝播放不可用';

  @override
  String get settingsUsbMixerDefaultNote =>
      '已按曲目采样率锁定 USB 混音器，播放器音量、ReplayGain、均衡器与淡入淡出不生效。该设备未声明直通模式，系统音量可能仍会影响输出。';

  @override
  String get settingsUsbResampledNote => '设备不支持此采样率，已锁定至整数倍并重采样播放；音量和均衡器仍生效。';

  @override
  String get settingsUsbRateLockedNote => '已锁定至设备支持的采样率，仍经系统混音输出；音量和均衡器仍生效。';

  @override
  String get settingsUsbRateLockReadyNote =>
      '该设备未声明比特完美混音器，播放时仍会尽量锁定 DAC 至曲目采样率或其整数倍。';

  @override
  String get settingsUsbPermissionNote =>
      '请在系统弹窗中授予 USB 访问权限以启用直出（保留 DAC 硬件音量；若此前取消，可重新开关或拔插再次请求）。授权前将使用系统锁频输出。';

  @override
  String get settingsGapless => '无缝播放';

  @override
  String get settingsVideo => '视频播放';

  @override
  String get settingsVideoHint => '在曲目菜单显示「观看视频」；官方「视频播放」插件默认开启，关闭后隐藏整个入口';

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
  String get settingsLanguageHint => '切换应用界面语言，立即生效';

  @override
  String get settingsLanguageSystem => '跟随系统';

  @override
  String get settingsNowPlayingStyle => '播放页样式';

  @override
  String get settingsNowPlayingStyleHint =>
      '切换正在播放页主视觉：经典封面、复古磁带、随身听卡座或便携 CD 机';

  @override
  String get settingsNowPlayingCover => '封面';

  @override
  String get settingsNowPlayingCassette => '磁带';

  @override
  String get settingsTabBarStyle => '显示样式';

  @override
  String get settingsTabBarStyleHint => '液态玻璃呈现通透高光与弹簧动效；扁平更简洁、开销更低';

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
  String get settingsLyricsStageHint => '经典逐行滚动，对页呈现相邻两句，声部按歌词标记展示对唱与和声';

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
  String get settingsLyricsSingButton => '显示伴奏跟唱按钮';

  @override
  String get settingsLyricsSingButtonHint =>
      '在歌词右下角显示伴奏跟唱快捷按钮，默认隐藏；「更多 → 播放工具」里仍可调整';

  @override
  String get settingsLyricsShareButton => '显示分享歌词按钮';

  @override
  String get settingsLyricsShareButtonHint =>
      '在歌词右下角显示分享歌词卡片快捷按钮，默认隐藏；「更多」菜单里仍可分享';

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
      '在 Windows 通知区域显示月兔音乐，可右键控制播放，双击恢复窗口';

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
  String get settingsStorageHint => '按类别查看空间占用、设置 NAS 串流缓存上限并清理缓存';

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
  String get settingsStorageDatabaseHint => '保存资料库索引、歌单与设置，不支持清理';

  @override
  String get settingsStorageClear => '清理';

  @override
  String get settingsStorageClearAllCaches => '清理全部缓存';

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
      '在专辑或曲目文件夹保存 cover.jpg、同名 .lrc 与 .lekis-meta.json（自定义标签、歌词偏移与缓存），供其他设备复用；只读共享与媒体服务器自动跳过';

  @override
  String get settingsSidecarBackfillDone =>
      '已开启 · 封面、歌词与 .lekis-meta.json 会在补全和编辑后自动写入文件夹，已有结果已写回';

  @override
  String get settingsSidecarBackfillPending =>
      '已开启 · 正在后台把已有补全结果写回文件夹（离线 NAS 会在下次启动自动重试）';

  @override
  String get settingsSidecarBackfillNowHint =>
      '把本机已补全的封面、歌词与标签修改写回可写的本地和 NAS 文件夹，供其他设备直接复用';

  @override
  String get settingsSidecarBackfillStarted => '已开始在后台写回封面与歌词文件，只读共享会自动跳过';

  @override
  String get settingsWriteSharedIndexHint =>
      '扫完后在音源根目录保存 .lekis/index/ 标签缓存，其他设备首次扫同一 NAS 或移动硬盘时免重读音频文件';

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
  String get settingsScrobbleNowPlaying => '发送「正在播放」';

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
  String get settingsDiagnosticLogsHint => '查看最近的核心日志并复制；敏感字段已自动脱敏';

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
  String get settingsReportBugHint => '附带诊断包，在 GitHub 提交问题或建议';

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
  String get settingsReportProblemSaveHint => '保存后把 zip 拖进 GitHub Issue 的附件框即可';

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
  String get settingsUpdateReadyHint => '新版本已校验并解压完成，重启应用即可生效';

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
  String get sourcesEmptyBody => '添加一个本地文件夹、NAS 共享或媒体服务器，月兔音乐会自动整理你的音乐。';

  @override
  String get sourcesLoadFailed => '读取音源列表失败';

  @override
  String get sourcesRetry => '重试';

  @override
  String get sourcesSelectHint => '选择左侧的音源查看详情，或添加一个新的音源';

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
  String get sourcesSyncNow => '同步状态';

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
    return '「$name」和它的曲目索引会被删除，已保存的密码也会一并清掉。这个操作不能撤销。';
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
  String get sourcesKindEmbyHint => '用 API 密钥连接 Emby 服务器';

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
  String get sourcesKindLocalFeaturedHint => '选一个放音乐的文件夹，月兔音乐会扫描里面所有的子文件夹';

  @override
  String get sourcesGroupThisDevice => '这台设备';

  @override
  String get sourcesGroupNetwork => '网络资料库';

  @override
  String get sourcesGroupNetworkBody =>
      '家里的 NAS、电脑共享或 Navidrome / Jellyfin / Emby / Plex 服务器，需要地址和账号。';

  @override
  String get sourcesGroupNetworkShare => '网络共享';

  @override
  String get sourcesGroupMediaServer => '媒体服务器';

  @override
  String get sourcesLocalFormBody => '选一个放音乐的文件夹，月兔音乐会扫描里面所有的子文件夹并自动整理。';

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
  String get sourcesKeySavedNotice => '私钥已保存，不需要重新粘贴。需要修改时点「替换私钥」。';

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
  String get sourcesSharesHint => '填好主机和账号（或打开访客）后，点「列出共享」直接选，不用手打';

  @override
  String get sourcesExportsHint => '填好主机后，点「列出导出」直接选';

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
  String get sourcesFieldEmbyUrlHint =>
      '例如 http://192.168.1.10:8096 或 .../emby';

  @override
  String get sourcesFieldUsername => '用户名';

  @override
  String get sourcesFieldPassword => '密码';

  @override
  String get sourcesFieldApiKey => 'API 密钥';

  @override
  String get sourcesFieldApiKeyHint => '在 Jellyfin 控制台 → API 密钥 中创建';

  @override
  String get sourcesFieldEmbyApiKeyHint => '在 Emby 控制台 → API 密钥 中创建';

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
  String get sourcesCredentialNotice => '密码只交给月兔音乐核心保存，不会写进界面层的任何文件。';

  @override
  String get sourcesCredentialSavedNotice => '密码已保存，不需要重新输入。需要修改时点「替换密码」。';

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
      '需要「音乐和音频」权限才能读取本机音乐。请在系统设置里允许后再试。';

  @override
  String get sourcesAndroidContentUri =>
      '这个文件夹是通过系统存储框架选择的，月兔音乐暂时还不能直接读取。请选择「内部存储」下的普通文件夹，例如 Music。';

  @override
  String get sourcesAndroidPermissionTitle => '需要访问音乐文件';

  @override
  String get sourcesAndroidPermissionBody =>
      '月兔音乐需要「音乐和音频」权限才能读取这个文件夹。请在系统设置 → 应用 → 月兔音乐 → 权限 中允许，然后回来重新扫描。';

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

  @override
  String get appFailedToStartLekis => '月兔音乐启动失败';

  @override
  String get appLekisMusic => '月兔音乐';

  @override
  String get carModeExit => '退出';

  @override
  String get carModeLekisCarMode => '月兔车机模式';

  @override
  String get carModeLiked => '喜欢';

  @override
  String get carModeNoPlaylists => '暂无歌单';

  @override
  String get carModeNoTracks => '暂无曲目';

  @override
  String get carModeQueue => '队列';

  @override
  String get carModeRefresh => '刷新列表';

  @override
  String get cmdPaletteArtist => '艺人';

  @override
  String get cmdPaletteCarHeadUnitMode => '车载大屏模式';

  @override
  String get cmdPaletteClear => '清空';

  @override
  String get cmdPaletteCountdownWithSmoothVolumeFade =>
      '设置 1–480 分钟倒计时，结束前自动淡出';

  @override
  String get cmdPaletteCustomSleepTimer => '自定义睡眠定时…';

  @override
  String get cmdPaletteFullscreenStageMode => '全屏舞台模式';

  @override
  String get cmdPaletteKeyboardShortcuts => '查看键盘快捷键';

  @override
  String get cmdPaletteMuteAudio => '静音';

  @override
  String get cmdPaletteNextTrack => '下一首';

  @override
  String get cmdPaletteNoMatchingTracksOrCommands => '没有匹配的曲目或命令';

  @override
  String get cmdPaletteOpenEqualizerEq => '打开均衡器（EQ）';

  @override
  String get cmdPalettePausePlayback => '暂停播放';

  @override
  String get cmdPalettePreviousTrack => '上一首';

  @override
  String get cmdPaletteResumePlayback => '继续播放';

  @override
  String get cmdPaletteSearchTracksAlbumsArtistsOr => '搜索歌曲、专辑、艺人或输入命令…';

  @override
  String get cmdPaletteSelectEnterRunEscClose => '↑↓ 选择 · Enter 执行 · Esc 关闭';

  @override
  String get cmdPaletteSpeedPlaybackTools => '倍速与播放工具';

  @override
  String get cmdPaletteSwitchStyleArtworkCover => '切换播放样式：标准封面';

  @override
  String get cmdPaletteSwitchStylePortableCdPlayer => '切换播放样式：便携 CD 机';

  @override
  String get cmdPaletteSwitchStyleWalkmanDeck => '切换播放样式：随身听卡座';

  @override
  String get cmdPaletteTempoSkipSilenceAB => '倍速不变调、跳过静音、A-B 复读与播客章节';

  @override
  String get cmdPaletteUnmuteAudio => '取消静音';

  @override
  String commonHM(Object h, Object m) {
    return '$h 小时 $m 分';
  }

  @override
  String get commonLoading => '正在加载';

  @override
  String commonM(Object m) {
    return '$m 分钟';
  }

  @override
  String commonMS(Object m, Object s) {
    return '$m 分 $s 秒';
  }

  @override
  String get connectCenterC => '中置人声';

  @override
  String get connectCustomN2D => '自由摆位';

  @override
  String get connectFromItsOwnLibrary => '来自它自己的资料库';

  @override
  String get connectFromSharedSource => '来自同一个音源';

  @override
  String get connectFullStereo => '全频立体声';

  @override
  String get connectFullSync => '全屋同步';

  @override
  String get connectLeftFl => '左声道';

  @override
  String get connectN2DPosition => '自由方位';

  @override
  String get connectN2N1Sub => '2.1 低音';

  @override
  String get connectN3N0Stage => '3.0 声场';

  @override
  String get connectN4N0Quad => '4.0 环绕';

  @override
  String get connectN5N1Spatial => '5.1 空间';

  @override
  String connectPlayingInSSoundfield(Object role, Object hostName) {
    return '正在作为「$role」参与 $hostName 的声场';
  }

  @override
  String get connectRearLeft => '后左环绕';

  @override
  String get connectRearRight => '后右环绕';

  @override
  String get connectRightFr => '右声道';

  @override
  String get connectStereoN2N0 => '立体声 2.0';

  @override
  String get connectStreamedOverLan => '由本机局域网串流';

  @override
  String get connectSubwoofer => '低音炮';

  @override
  String connectSyncedTo(Object role, Object hostName) {
    return '$role · 跟随 $hostName 同步播放';
  }

  @override
  String get downloadsAllDownloaded => '已全部下载';

  @override
  String get downloadsArtistNotFoundInLibrary => '资料库里没有这位艺人';

  @override
  String downloadsAvailableOffline(Object downloadedBytes) {
    return '$downloadedBytes · 可离线播放';
  }

  @override
  String get downloadsBatchDownload => '批量下载';

  @override
  String get downloadsCancelDownload => '取消下载';

  @override
  String get downloadsClearCompletedDownloads => '清理已完成的下载？';

  @override
  String get downloadsClearCompletedDownloads2 => '清理已完成的下载';

  @override
  String get downloadsClearFailedDownloads => '清理失败下载？';

  @override
  String get downloadsClearFailedDownloads2 => '清理失败记录';

  @override
  String downloadsClearedDownloads(Object removed) {
    return '已清理 $removed 个下载';
  }

  @override
  String downloadsClearedFailedRecords(Object removed) {
    return '已清理 $removed 条失败记录';
  }

  @override
  String get downloadsCopyFilePath => '复制文件路径';

  @override
  String get downloadsCouldNotOpenTheFile => '无法打开文件';

  @override
  String get downloadsCouldNotOpenTheFolder => '无法打开文件夹';

  @override
  String get downloadsDownload => '下载';

  @override
  String get downloadsDownloadAll => '下载全部';

  @override
  String get downloadsDownloadFailedTapToRetry => '下载失败，可重试';

  @override
  String get downloadsDownloadLiked => '下载喜欢';

  @override
  String get downloadsDownloadTopN50 => '下载最常听 50 首';

  @override
  String get downloadsDownloaded => '已下载';

  @override
  String downloadsDownloaded2(Object readyCount) {
    return '已下载 $readyCount 首';
  }

  @override
  String get downloadsDownloadedForOffline => '已离线缓存';

  @override
  String get downloadsDownloading => '正在下载';

  @override
  String downloadsDownloading2(Object progress) {
    return '正在下载 $progress%';
  }

  @override
  String downloadsDownloading3(Object downloadedBytes, Object totalBytes) {
    return '正在下载 $downloadedBytes / $totalBytes';
  }

  @override
  String downloadsDownloading4(Object downloadedBytes) {
    return '正在下载 $downloadedBytes';
  }

  @override
  String get downloadsFailed => '失败';

  @override
  String downloadsFailedToClearDownloads(Object e) {
    return '清理下载失败：$e';
  }

  @override
  String downloadsFailedToClearFailedRecords(Object e) {
    return '清理失败记录失败：$e';
  }

  @override
  String downloadsFailedToCopyPath(Object e) {
    return '复制路径失败：$e';
  }

  @override
  String downloadsFailedToRemoveDownload(Object e) {
    return '删除下载失败：$e';
  }

  @override
  String downloadsFailedToRetryDownloads(Object e) {
    return '重试下载失败：$e';
  }

  @override
  String get downloadsFilePathCopied => '已复制文件路径';

  @override
  String get downloadsLargestFirst => '文件最大';

  @override
  String get downloadsNewestFirst => '最新添加';

  @override
  String get downloadsNoCompletedDownloads => '没有已完成的下载';

  @override
  String get downloadsNoDownloadsYet => '还没有下载';

  @override
  String get downloadsNoPlaybackHistoryYet => '还没有播放记录';

  @override
  String get downloadsOffline => '离线';

  @override
  String get downloadsOpenWithDefaultApp => '用其他应用打开';

  @override
  String get downloadsPlayDownloaded => '播放已下载';

  @override
  String get downloadsPlayFiltered => '播放当前筛选';

  @override
  String get downloadsQueue => '下载队列';

  @override
  String get downloadsQueued => '等待下载';

  @override
  String downloadsReQueuedDownloads(Object retried) {
    return '已重新加入 $retried 个下载';
  }

  @override
  String get downloadsRemove => '删除';

  @override
  String get downloadsRemoveDownload => '删除下载';

  @override
  String get downloadsRemoveDownload2 => '删除下载？';

  @override
  String get downloadsRetryAllFailed => '重试全部失败下载';

  @override
  String get downloadsRetryDownload => '重试下载';

  @override
  String get downloadsSearchDownloads => '搜索下载';

  @override
  String get downloadsShowInFolder => '在文件夹中显示';

  @override
  String get downloadsShuffleDownloaded => '随机播放已下载';

  @override
  String get downloadsShuffleFiltered => '随机播放当前筛选';

  @override
  String get downloadsStartDownload => '开始下载';

  @override
  String get downloadsTapDownloadOnASong => '在歌曲、专辑或正在播放里点下载，音乐就会保存到本机，断网也能听。';

  @override
  String downloadsTheCachedFileForWill(Object title) {
    return '「$title」的缓存文件会被删除，之后需要重新下载。';
  }

  @override
  String downloadsThisRemovesFailedRecordsCompleted(Object count) {
    return '会移除 $count 条失败记录，不会删除已完成的离线文件。';
  }

  @override
  String downloadsThisRemovesOfflineFilesYou(Object count) {
    return '会删除 $count 个离线文件，之后可以重新下载。';
  }

  @override
  String downloadsTrack(Object trackId) {
    return '曲目 #$trackId';
  }

  @override
  String get downloadsViewAlbum => '查看专辑';

  @override
  String get downloadsViewArtist => '查看艺人';

  @override
  String get enrichAlbumFirstConcurrentArtworkSynced =>
      '按专辑去重并发匹配缺失封面与同步歌词（支持内置多源与自定义 API）';

  @override
  String enrichApplied(Object autoApplied) {
    return '已补全 $autoApplied 项';
  }

  @override
  String enrichApplied2(Object autoApplied) {
    return '已自动补全 $autoApplied 项';
  }

  @override
  String enrichApplied3(Object autoApplied) {
    return '已应用 $autoApplied';
  }

  @override
  String get enrichArtworkLyrics => '封面和歌词';

  @override
  String get enrichArtworkOnly => '仅补全封面';

  @override
  String get enrichChooseWhatToFetch => '选择补全内容';

  @override
  String get enrichConcurrentlySearchQqMusicNetease =>
      '并发检索 QQ 音乐 / 网易云 / Deezer / 酷狗 / TheAudioDB / iTunes / CAA / 自定义 API';

  @override
  String get enrichDismiss => '关闭';

  @override
  String enrichDoneCheckedNoNewMatches(Object completed) {
    return '补全完成（已检查 $completed 项，暂未找到新结果）';
  }

  @override
  String enrichEnrichmentCancelled(Object completed, Object total) {
    return '已取消补全（完成 $completed / $total）';
  }

  @override
  String get enrichEnrichmentFailed => '补全失败';

  @override
  String get enrichFetchArtworkLyrics => '补全封面和歌词';

  @override
  String get enrichFetchingArtworkLyrics => '正在查找封面和歌词…';

  @override
  String get enrichFetchingArtworkLyrics2 => '正在补全封面和歌词';

  @override
  String get enrichFetchingMissingArtwork => '正在查找缺失封面…';

  @override
  String get enrichFetchingMissingCovers => '正在补全缺失封面';

  @override
  String get enrichFetchingMissingLyrics => '正在查找缺失歌词…';

  @override
  String get enrichFetchingMissingLyrics2 => '正在补全缺失歌词';

  @override
  String get enrichFindLyricsFromAmllLrclib =>
      '从 AMLL、LRCLIB、网易云、QQ、酷狗、酷我、VocaDB、Musixmatch 及自定义 API 查找歌词';

  @override
  String get enrichLyricsOnly => '仅补全歌词';

  @override
  String get enrichNoNewArtworkOrLyrics => '没有找到新的封面或歌词';

  @override
  String get enrichNoTracksAreMissingThis => '当前没有缺少对应项的曲目';

  @override
  String get enrichReview => '去确认';

  @override
  String enrichReview2(Object queued) {
    return '待确认 $queued';
  }

  @override
  String enrichToReview(Object queued) {
    return '$queued 项待确认';
  }

  @override
  String get enrichtext => '，';

  @override
  String get homeAddToPlaylist => '加入歌单';

  @override
  String get homeCopyList => '复制列表';

  @override
  String homeFailedToLoad(Object e) {
    return '读取失败：$e';
  }

  @override
  String get homeGoodAfternoon => '中午好';

  @override
  String get homeGoodAfternoon2 => '下午好';

  @override
  String get homeGoodEvening => '晚上好';

  @override
  String get homeGoodMorning => '早上好';

  @override
  String get homeIndexingYourMusic => '正在建立索引…';

  @override
  String get homeLateNight => '夜深了';

  @override
  String get homeNoMatchingHistory => '没有匹配的播放记录';

  @override
  String homePlay(Object title) {
    return '播放 $title';
  }

  @override
  String homePlay2(Object title, Object artist) {
    return '播放 $title，$artist';
  }

  @override
  String get homePlayAll => '播放全部';

  @override
  String get homePlaybackHistory => '播放历史';

  @override
  String homeRecentTracks(Object length) {
    return '最近 $length 首';
  }

  @override
  String get homeSearchHistory => '搜索播放历史';

  @override
  String get homeYourSourcesAreBeingScanned => '音源正在扫描，找到的歌曲会陆续出现在这里。';

  @override
  String get libraryAddALocalFolderNas =>
      '在「音源」里添加本地文件夹、NAS 共享或媒体服务器，月兔音乐会自动建立索引。';

  @override
  String get libraryAddALocalFolderOr =>
      '先在「音源」里添加本地文件夹或 NAS，扫描完成后就能检查封面、歌词、标签和重复歌曲。';

  @override
  String get libraryAddAndScanAMusic => '添加并扫描一个音源后，这里会按文件夹显示音乐。';

  @override
  String get libraryAlbumArtist => '专辑艺人';

  @override
  String get libraryAlbumArtists => '仅专辑艺人';

  @override
  String get libraryAlbums => '专辑';

  @override
  String get libraryAllArtists => '全部参与艺人';

  @override
  String get libraryAlphabetQuickIndex => '首字母快速索引';

  @override
  String get libraryAlreadyUnified => '已合并为同一首歌';

  @override
  String get libraryAlsoDeleteFilesFromDisk => '同时删除磁盘 / NAS 上的源文件';

  @override
  String get libraryArtworkChanged => '封面已更换';

  @override
  String get libraryArtworkRemoved => '已移除封面';

  @override
  String get libraryBatchEditTags => '批量编辑标签';

  @override
  String get libraryBetterTagsMeanBetterMatches =>
      '标签越完整，检测越准确。修改标签后回到这里按刷新重新统计；不会读取或修改音频文件。';

  @override
  String get libraryCannotPlayThisFolder => '无法播放这个文件夹';

  @override
  String get libraryCategories => '问题类型';

  @override
  String get libraryCategory => '资料库分类';

  @override
  String get libraryChangeArtwork => '更换封面…';

  @override
  String get libraryChecksThatEveryFileCan =>
      '扫描仅检查文件能否正常打开读取，不做频谱分析，也不会修改文件。NAS 大资料库可能需要几分钟。';

  @override
  String get libraryChooseArtworkImage => '选择封面图片';

  @override
  String get libraryChooseExportFolder => '选择导出目录';

  @override
  String get libraryClear => '取消选择';

  @override
  String get libraryClearRating => '清除评分';

  @override
  String get libraryCollectingLikedSongs => '正在收集喜欢的歌曲';

  @override
  String get libraryComment => '评论';

  @override
  String get libraryCompactGrid => '紧凑网格';

  @override
  String get libraryCompactList => '高效列表';

  @override
  String get libraryComposer => '作曲';

  @override
  String get libraryComposers => '作曲家';

  @override
  String get libraryComposersDecades => '作曲家与年代';

  @override
  String libraryCopies(Object length) {
    return '$length 个版本';
  }

  @override
  String get libraryCoreReturnedAnError => '核心返回了错误';

  @override
  String get libraryCouldntChangeArtwork => '更换封面失败';

  @override
  String get libraryCouldntLoad => '读取失败';

  @override
  String libraryCouldntLoad2(Object loadError) {
    return '加载失败：$loadError';
  }

  @override
  String get libraryCouldntReadOrWriteThe => '文件读写失败';

  @override
  String libraryCouldntRestore(Object error) {
    return '恢复失败：$error';
  }

  @override
  String get libraryCouldntUpdateTheLibrary => '资料库写入失败';

  @override
  String get libraryCouldntWriteOrVerifyTags => '标签写入或校验失败';

  @override
  String get libraryCounting => '正在统计…';

  @override
  String get libraryCountingDuplicates => '正在统计重复歌曲…';

  @override
  String get libraryCoverFlow => '封面流';

  @override
  String get libraryCredits => '创作';

  @override
  String get libraryDecades => '年代';

  @override
  String get libraryDelete => '确认删除';

  @override
  String get libraryDeleteLowerQuality => '删除低音质版本';

  @override
  String get libraryDeleteLowerQualityCopies => '删除低音质版本？';

  @override
  String get libraryDeleteThisCopy => '删除此低音质版本';

  @override
  String libraryDeletedLowerQualityFilesFreed(Object count, Object freed) {
    return '已删除 $count 个低音质文件（释放 $freed）';
  }

  @override
  String get libraryDetails => '基本信息';

  @override
  String get libraryDisc => '碟片号';

  @override
  String libraryDisc2(Object error) {
    return '碟片号：$error';
  }

  @override
  String get libraryDiscMustBeN1N9999 => '碟片号必须是 1~9999';

  @override
  String get libraryDisplayMode => '显示方式';

  @override
  String get libraryDownloadAlbum => '下载整张专辑';

  @override
  String get libraryDownloadAllSongs => '下载全部歌曲';

  @override
  String libraryDownloadFailed(Object e) {
    return '下载失败：$e';
  }

  @override
  String get libraryDownloadLikedSongs => '下载喜欢的歌曲？';

  @override
  String get libraryDuplicates => '重复歌曲';

  @override
  String get libraryEditTags => '编辑标签';

  @override
  String get libraryEditTagsForSelection => '批量编辑标签';

  @override
  String get libraryEnterAWholeNumber => '请输入整数';

  @override
  String get libraryEveryTrackHasATitle => '标题和艺人都有值，没有发现空标签。';

  @override
  String get libraryEveryTrackHasArtworkIts => '每首曲目都有封面（曲目封面或专辑封面）。';

  @override
  String get libraryExportAlbum => '导出整张专辑';

  @override
  String get libraryExportMusicFile => '导出音乐文件';

  @override
  String libraryFailedToLoadGenreSongs(Object e) {
    return '获取流派歌曲失败：$e';
  }

  @override
  String get libraryFailedToUpdateFavoritePlease => '更新喜欢状态失败，请稍后再试';

  @override
  String get libraryFailedToUpdateRatingPlease => '更新评分失败，请稍后再试';

  @override
  String get libraryFetchCover => '补全封面';

  @override
  String get libraryFetchLyrics => '补全歌词';

  @override
  String get libraryFetchMissingCovers => '补全缺失封面';

  @override
  String get libraryFetchMissingLyrics => '补全缺失歌词';

  @override
  String libraryFileBackup(Object filePath, Object backupPath) {
    return '文件：$filePath\n备份：$backupPath';
  }

  @override
  String get libraryFileOrTrackNotFound => '文件或曲目不存在';

  @override
  String get libraryFillInAtLeastOne => '批量编辑至少填写一个字段';

  @override
  String get libraryFillInAtLeastOne2 => '请至少填写一个要写入文件的字段';

  @override
  String get libraryFillInTheFieldsTo => '填写要统一修改的字段。留空的字段保持每首歌原来的值。';

  @override
  String libraryFoldersSongsHere(Object length, Object trackCount) {
    return '$length 个文件夹 · 本目录 $trackCount 首';
  }

  @override
  String get libraryFormatOrSourceNotSupported => '格式或音源不支持';

  @override
  String get libraryGenre => '流派';

  @override
  String get libraryGetStarted => '开始使用';

  @override
  String get libraryHealth => '资料库检查';

  @override
  String get libraryHealth2 => '检查';

  @override
  String get libraryInvalidInput => '参数不合法';

  @override
  String libraryKeep(Object format) {
    return '建议保留 $format';
  }

  @override
  String get libraryKeep2 => '建议保留';

  @override
  String get libraryKeepTheLosslessVersionWith =>
      '建议保留无损、采样率 / 位深 / 比特率更高、文件更大的版本；不会自动删除任何文件。';

  @override
  String get libraryKeeping => '保留版本：';

  @override
  String get libraryLater => '稍后处理';

  @override
  String get libraryLike => '喜欢';

  @override
  String get libraryLikedSongs => '喜欢的歌曲';

  @override
  String get libraryLoadFailed => '加载失败';

  @override
  String libraryLoadFailed2(Object error) {
    return '加载失败：$error';
  }

  @override
  String get libraryLoadingFolder => '正在读取文件夹…';

  @override
  String get libraryLoadingLibrary => '正在读取资料库…';

  @override
  String get libraryLoadingLibrary2 => '正在读取资料库…';

  @override
  String get libraryLocalLibrary => '本地资料库';

  @override
  String get libraryLyricist => '作词';

  @override
  String get libraryLyricsUpdated => '歌词已更新';

  @override
  String get libraryMatchedByNormalizedTitleArtist =>
      '按规范化后的标题、艺人、专辑和 ±2 秒时长匹配；同一组出现多个 MusicBrainz 录音 ID 时视为不同录音。';

  @override
  String get libraryMergeAsSameTrack => '合并为同一首歌';

  @override
  String libraryMergedVersionsIntoOneTrack(Object count) {
    return '已合并 $count 个版本为同一首歌（不删磁盘文件）';
  }

  @override
  String get libraryMissingArtwork => '缺封面';

  @override
  String get libraryMissingLyrics => '缺歌词';

  @override
  String get libraryMissingTags => '无标签';

  @override
  String get libraryMoreActions => '更多操作';

  @override
  String libraryMoreActionsFor(Object title) {
    return '更多操作：$title';
  }

  @override
  String libraryMoreBy(Object name) {
    return '更多来自 $name';
  }

  @override
  String get libraryMostPlayed => '最常播放';

  @override
  String get libraryMusicbrainzRecordingId => 'MusicBrainz 录音 ID';

  @override
  String get libraryMusicbrainzReleaseId => 'MusicBrainz 专辑 ID';

  @override
  String get libraryNext => '下一张';

  @override
  String get libraryNextPage => '下一页';

  @override
  String get libraryNoAlbumsInThisSource => '这个音源还没有专辑';

  @override
  String get libraryNoBrowsableFoldersYet => '还没有可浏览的文件夹';

  @override
  String get libraryNoDuplicatesFound => '没有发现重复歌曲';

  @override
  String get libraryNoFilePath => '（没有文件路径）';

  @override
  String get libraryNoIssuesHere => '这一类没有问题';

  @override
  String get libraryNoLikedSongsYet => '还没有喜欢的歌曲';

  @override
  String get libraryNoLyricsFound => '没有找到歌词';

  @override
  String get libraryNoSongsDirectlyInThis => '这个文件夹没有直属曲目';

  @override
  String get libraryNoSourceFilesFound => '没有找到这首歌的来源文件';

  @override
  String get libraryNoSubfolders => '没有子文件夹';

  @override
  String get libraryNoSuspiciouslyLowBitratesOr =>
      '未发现码率或文件大小异常偏低的疑似假无损（仅按码率与文件大小粗略排查，不做频谱分析）。';

  @override
  String get libraryNoTracksAreMissingLyrics => '没有发现缺少歌词的曲目。';

  @override
  String get libraryNoTracksAvailableToDownload => '没有可下载的曲目';

  @override
  String get libraryNoTracksWithComposerMetadata => '资料库中暂无带作曲家（Composer）标签的曲目';

  @override
  String get libraryNoTracksWithYearMetadata => '资料库中暂无带年份标签的曲目';

  @override
  String get libraryNoUnreadableFiles => '没有不可读文件';

  @override
  String get libraryNoWritePermissionOrThe => '没有写入权限 / 文件只读或被占用';

  @override
  String get libraryOnceTracksAndDuplicatesAre =>
      '统计完曲目和重复组后，这里会显示缺封面、缺歌词、空标签等问题。';

  @override
  String get libraryOpenFolder => '打开文件夹';

  @override
  String get libraryOriginalArtworkRestored => '已恢复原来的封面';

  @override
  String get libraryPermanentAndCannotBeUndone =>
      '勾选后将永久删除源文件且无法撤销；取消勾选则仅从资料库移除索引。';

  @override
  String get libraryPlayFolder => '播放文件夹';

  @override
  String get libraryPlaySongsInThisFolder => '播放本层歌曲';

  @override
  String get libraryPlayThisCopy => '播放这个版本';

  @override
  String get libraryPlaybackAutoPicksByAvailability =>
      '播放时按「可用性 > 就近程度 > 音质」自动选源；若误把两首不同的歌合到一起，可点右侧「拆分」。';

  @override
  String libraryPlaybackFailed(Object e) {
    return '播放失败：$e';
  }

  @override
  String get libraryPreferred => '当前首选';

  @override
  String get libraryPreparingDownloads => '正在准备下载';

  @override
  String get libraryPrevious => '上一张';

  @override
  String get libraryPreviousPage => '上一页';

  @override
  String libraryQueuedTracksForDownload(Object accepted) {
    return '已加入 $accepted 首到下载队列';
  }

  @override
  String get libraryRate => '评分';

  @override
  String get libraryRecentlyAdded => '最近添加';

  @override
  String get libraryRecordingId => '录音 ID';

  @override
  String get libraryRefresh => '重新统计';

  @override
  String get libraryReleaseId => '专辑 ID';

  @override
  String get libraryRemove => '建议删除';

  @override
  String get libraryRemoveArtwork => '移除封面';

  @override
  String libraryRemovedLowerQualityCopiesFrom(Object count) {
    return '已从资料库移除 $count 个低音质副本（保留磁盘文件）';
  }

  @override
  String get libraryRestoreFromBackup => '从备份恢复';

  @override
  String get libraryRestoredFromBackup => '已从备份恢复';

  @override
  String libraryRestoredFromBackup2(Object backupPath) {
    return '已从备份恢复：$backupPath';
  }

  @override
  String get libraryReturnToTheLibraryTo => '可以返回资料库切换音源。';

  @override
  String get libraryRevertToFileTags => '还原为文件标签';

  @override
  String get libraryRevertedToFileTags => '已还原为文件里的标签';

  @override
  String librarySaveFailed(Object e) {
    return '保存失败：$e';
  }

  @override
  String get librarySaveToLibraryOnly => '仅保存到资料库';

  @override
  String get librarySaveToLibraryOnlyChanges =>
      '「仅保存到资料库」只改显示，不修改文件；留空的字段不会覆盖文件原值。';

  @override
  String librarySavedTagsForSongsTo(Object count) {
    return '已保存 $count 首歌的标签到资料库（未修改文件）';
  }

  @override
  String get librarySavedToLibraryFileUnchanged => '已保存到资料库（未修改文件）';

  @override
  String get libraryScan => '扫描';

  @override
  String libraryScanCompleteFilesCheckedUnreadable(
    Object checked,
    Object unreadable,
  ) {
    return '扫描完成：检查 $checked 个文件，$unreadable 个不可读';
  }

  @override
  String libraryScanFailed(Object error) {
    return '扫描失败：$error';
  }

  @override
  String get libraryScanFiles => '扫描损坏文件';

  @override
  String get libraryScanForDamagedFiles => '扫描损坏文件';

  @override
  String get librarySearchOnlineMusic => '搜索在线音乐';

  @override
  String get librarySelectASourceToBrowse => '选择一个音源，按文件夹浏览';

  @override
  String get librarySelectAnAlbum => '选择一张专辑';

  @override
  String librarySelected(Object length) {
    return '已选 $length 首';
  }

  @override
  String get librarySeparateMultipleArtistsWith => '多个艺人用 「 / 」 分隔';

  @override
  String get librarySeparateMultipleGenresWith => '多个流派用 「;」 分隔';

  @override
  String libraryShowAllSongs(Object length) {
    return '显示全部 $length 首';
  }

  @override
  String get libraryShowLess => '收起';

  @override
  String get librarySomeWritesFailed => '部分写入失败';

  @override
  String librarySongs(Object trackCount) {
    return '$trackCount 首歌曲';
  }

  @override
  String librarySongs2(Object length) {
    return '$length 首歌曲';
  }

  @override
  String get librarySongs3 => '歌曲';

  @override
  String librarySongs4(Object count) {
    return '$count 首';
  }

  @override
  String librarySongs5(Object count) {
    return '$count 首歌曲';
  }

  @override
  String librarySongsHere(Object trackCount) {
    return '本目录 $trackCount 首';
  }

  @override
  String librarySongsSelectedEmptyFieldsStay(Object length) {
    return '已选 $length 首歌曲 · 留空的字段表示不修改';
  }

  @override
  String librarySort(Object current) {
    return '排序：$current';
  }

  @override
  String get librarySourcesQuality => '来源与音质';

  @override
  String get librarySplit => '拆分';

  @override
  String get librarySplitIntoASeparateTrack => '已拆分为独立曲目';

  @override
  String get librarySplitIntoSeparateTrack => '拆分为独立曲目';

  @override
  String get libraryStandardGrid => '标准网格';

  @override
  String libraryStars(Object star) {
    return '$star 星';
  }

  @override
  String librarySucceededFailed(Object success, Object failed) {
    return '成功 $success 首，失败 $failed 首。';
  }

  @override
  String get librarySupportsMp3FlacM4aAac =>
      '支持 MP3、FLAC、M4A/AAC、OGG/Opus。远程音源与 WAV/APE 等格式不能写回文件。';

  @override
  String get librarySuspectedFakeLossless => '疑似假无损';

  @override
  String get librarySwitchLibrarySource => '切换资料库来源';

  @override
  String get libraryTapTheHeartOnAny => '在歌曲行或正在播放里点一下心形';

  @override
  String get libraryTheLastScanFoundNo => '上一轮扫描没有发现损坏或不可读的文件。源文件变化后可以重新扫描。';

  @override
  String get libraryThisChangesTheAudioFile =>
      '这一步会修改音频文件本身，不只是修改资料库。\n\n写入前会在同文件夹生成 <文件名>.lekis-tags-backup.json 备份原标签；写入采用临时文件安全替换，失败时自动恢复。';

  @override
  String libraryThisQueuesTheLikedSongs(Object total) {
    return '将把 $total 首喜欢的歌曲加入下载队列，已在本机的曲目会跳过。';
  }

  @override
  String get libraryTrack => '曲目号';

  @override
  String libraryTrack2(Object id, Object errorKind) {
    return '曲目 #$id · $errorKind';
  }

  @override
  String libraryTrack3(Object error) {
    return '曲目号：$error';
  }

  @override
  String get libraryTrackMustBeN1N9999 => '曲目号必须是 1~9999';

  @override
  String libraryTrackRestoredFromBackup(Object id) {
    return '曲目 #$id · 已从备份恢复';
  }

  @override
  String get libraryTrackSources => '曲目来源';

  @override
  String libraryTrackWritten(Object id) {
    return '曲目 #$id · 写入成功';
  }

  @override
  String libraryTracks(Object trackCount) {
    return '$trackCount 首曲目';
  }

  @override
  String libraryTracksInLibrary(Object tracks) {
    return '资料库共 $tracks 首曲目';
  }

  @override
  String get libraryTryAgain => '重试';

  @override
  String get libraryUndo => '撤销';

  @override
  String get libraryUnknownTitle => '未知标题';

  @override
  String get libraryUnlike => '取消喜欢';

  @override
  String get libraryUnreachable => '当前不可达';

  @override
  String get libraryUnreadableFiles => '损坏 / 不可读';

  @override
  String libraryView(Object current) {
    return '显示方式：$current';
  }

  @override
  String libraryWillRemoveLowerQualityCopies(Object length, Object totalBytes) {
    return '将移除以下 $length 个低音质版本（约 $totalBytes）：';
  }

  @override
  String get libraryWrite => '确认写入';

  @override
  String get libraryWriteFailed => '写入失败';

  @override
  String get libraryWriteFailed2 => '写入失败';

  @override
  String get libraryWriteToAudioFile => '写入音频文件？';

  @override
  String get libraryWriteToFile => '写入文件';

  @override
  String get libraryWrittenToFile => '已写入文件';

  @override
  String libraryYear(Object error) {
    return '年份：$error';
  }

  @override
  String get libraryYearMustBeN1000N9999 => '年份必须是 1000~9999';

  @override
  String get libraryYourLibraryIsEmpty => '资料库还是空的';

  @override
  String librarytext(Object failed, Object detail) {
    return '$failed：$detail';
  }

  @override
  String miniPlayerMuteScrollToAdjust(Object volume) {
    return '静音 · $volume%（滚轮调音量）';
  }

  @override
  String get miniPlayerRemoveFromLiked => '取消喜欢';

  @override
  String get miniPlayerShowPanoramicCover => '展开封面全景';

  @override
  String get miniPlayerShowSquareCover => '切回方形封面';

  @override
  String get miniPlayerUnmuteScrollToAdjust => '取消静音（滚轮调音量）';

  @override
  String get nowPlayingAiTranslateLyricsHoldFor => 'AI 翻译歌词（长按选语言/设置）';

  @override
  String nowPlayingAiTranslationFailedConfigureIn(Object reason) {
    return 'AI 翻译失败（可在设置 → 高级 → AI 歌词翻译 中配置）：$reason';
  }

  @override
  String get nowPlayingAlbumOptional => '专辑（可选）';

  @override
  String get nowPlayingAlsoApplyToTheEntire => '同时应用到整张专辑';

  @override
  String get nowPlayingApply => '应用';

  @override
  String get nowPlayingArtistOptional => '艺人（可选）';

  @override
  String nowPlayingArtworkSearchFailed(Object e) {
    return '封面搜索失败：$e';
  }

  @override
  String get nowPlayingBackToArtwork => '返回封面';

  @override
  String get nowPlayingBackToCurrent => '回到当前';

  @override
  String get nowPlayingBackToStandardPlayer => '返回常规播放页';

  @override
  String get nowPlayingBacking => '和声';

  @override
  String get nowPlayingChangeAudioSource => '手动换源';

  @override
  String nowPlayingChars(Object length) {
    return '$length 字符';
  }

  @override
  String get nowPlayingChooseAnArtist => '选择艺人';

  @override
  String get nowPlayingChorus => '合唱';

  @override
  String nowPlayingCopyFailed(Object e) {
    return '复制失败：$e';
  }

  @override
  String get nowPlayingCopyLyrics => '复制歌词';

  @override
  String get nowPlayingCopyTrackInfo => '复制曲目信息';

  @override
  String get nowPlayingCouldNotLoadLyricsVersions => '无法读取歌词版本，请重试。';

  @override
  String get nowPlayingCouldNotSwitchLyricsPlease => '切换歌词失败，请重试。';

  @override
  String get nowPlayingCoverArt => '封面';

  @override
  String get nowPlayingCoverWall => '封面墙';

  @override
  String get nowPlayingCurrentCoverSet => '当前已有封面';

  @override
  String get nowPlayingEditArtwork => '编辑封面';

  @override
  String get nowPlayingEditLyrics => '编辑歌词';

  @override
  String get nowPlayingEmbedded => '内嵌歌词';

  @override
  String get nowPlayingExclusiveModeBypassesTheSystem => '独占模式：绕过系统混音';

  @override
  String get nowPlayingExistingVersions => '已有版本';

  @override
  String nowPlayingFailedToAdjustLyricsOffset(Object e) {
    return '调整歌词偏移失败：$e';
  }

  @override
  String nowPlayingFailedToCopyLyrics(Object e) {
    return '复制歌词失败：$e';
  }

  @override
  String get nowPlayingFailedToLoadCoverWall => '封面墙加载失败';

  @override
  String nowPlayingFailedToOpenArtist(Object error) {
    return '打开艺人失败：$error';
  }

  @override
  String get nowPlayingFetchEditArtwork => '补全封面';

  @override
  String get nowPlayingFindLyricsVersions => '查找歌词版本';

  @override
  String get nowPlayingFormat => '格式';

  @override
  String get nowPlayingGlobalOffset => '整体偏移';

  @override
  String get nowPlayingHideAiTranslationHoldFor => '隐藏 AI 翻译（长按更多）';

  @override
  String get nowPlayingHideCoverWall => '隐藏封面墙';

  @override
  String get nowPlayingImageUrl => '图片链接';

  @override
  String get nowPlayingLyricsAreNotSyncedWith => '歌词未与播放同步';

  @override
  String get nowPlayingLyricsContent => '歌词内容';

  @override
  String get nowPlayingLyricsContentCannotBeEmpty => '歌词内容不能为空';

  @override
  String get nowPlayingLyricsCopied => '已复制歌词';

  @override
  String get nowPlayingLyricsLookupFailedCheckYour => '歌词查找失败，请检查网络后重试。';

  @override
  String get nowPlayingLyricsN0N5sEarlier => '歌词提前 0.5 秒';

  @override
  String get nowPlayingLyricsN0N5sLater => '歌词延后 0.5 秒';

  @override
  String nowPlayingLyricsOffset(Object label) {
    return '歌词偏移 $label';
  }

  @override
  String get nowPlayingLyricsPreview => '歌词预览';

  @override
  String get nowPlayingLyricsSourceIsBusyPlease => '歌词来源暂时限流，请稍后重试。';

  @override
  String get nowPlayingLyricsVersionsRefreshedYourCurrent => '歌词版本已更新，当前选择已保留。';

  @override
  String get nowPlayingLyricsWillAppearOncePlayback => '开始播放后会在这里显示歌词';

  @override
  String get nowPlayingManual => '手动编辑';

  @override
  String get nowPlayingMoreActions => '更多操作';

  @override
  String get nowPlayingN00N01N00FirstLine => '[00:01.00]第一句\n[00:05.00]第二句';

  @override
  String get nowPlayingNetease => '网易云';

  @override
  String nowPlayingNext(Object text) {
    return '下一句 · $text';
  }

  @override
  String get nowPlayingNext2 => '下一首';

  @override
  String get nowPlayingNoAlbumsInLibraryYet => '资料库里还没有专辑';

  @override
  String get nowPlayingNoAutomaticMatchSelectA => '未找到可自动使用的歌词；如有候选，请在下方选择。';

  @override
  String get nowPlayingNoCoverYet => '当前缺少封面';

  @override
  String get nowPlayingNoEnabledSourcePlugins => '没有启用的音源插件';

  @override
  String get nowPlayingNoLyricsForThisTrack => '这首歌还没有歌词';

  @override
  String get nowPlayingNoLyricsSelectedCheckAvailable =>
      '还没有选用歌词。可以查看候选版本，或重新搜索。';

  @override
  String get nowPlayingNoMatchingCoversFoundTry => '未找到匹配的在线封面，试试调整关键词或上传本地图片。';

  @override
  String get nowPlayingNoMatchingVersions => '没有符合条件的版本';

  @override
  String get nowPlayingNoPlayableMatches => '没有可播放的候选';

  @override
  String get nowPlayingNowPlaying => '正在播放';

  @override
  String get nowPlayingOnline => '在线歌词';

  @override
  String get nowPlayingPasteImageUrl => '粘贴图片链接';

  @override
  String get nowPlayingPasteLrcEnhancedLrcTtml =>
      '粘贴 LRC / 增强 LRC / TTML，或直接写纯文本。保存后作为「手动」版本立即生效。';

  @override
  String get nowPlayingPlainText => '纯文本';

  @override
  String nowPlayingPlayAlbum(Object title) {
    return '播放专辑 $title';
  }

  @override
  String get nowPlayingPositiveValuesMakeLyricsAppear =>
      '正值让歌词提前出现，和 LRC 的 [offset:] 一致。';

  @override
  String get nowPlayingPreview => '试听';

  @override
  String get nowPlayingPreviewArtwork => '预览封面';

  @override
  String get nowPlayingPreviewLyrics => '预览歌词';

  @override
  String get nowPlayingPreviewing => '试听中';

  @override
  String get nowPlayingPrevious => '上一首';

  @override
  String nowPlayingQueue(Object queueLength) {
    return '播放队列（$queueLength 首）';
  }

  @override
  String nowPlayingRateStars(Object rating) {
    return '评分（$rating 星）';
  }

  @override
  String nowPlayingRatingStars(Object rating) {
    return '评分：$rating 星';
  }

  @override
  String get nowPlayingReTranslate => '重新翻译';

  @override
  String get nowPlayingRememberSource => '记住此音源';

  @override
  String get nowPlayingResetLyricsOffset => '重置歌词偏移';

  @override
  String get nowPlayingRetryLookup => '重新查找';

  @override
  String get nowPlayingSavedSource => '已记住的音源';

  @override
  String get nowPlayingSearchByTitleAndArtist => '按歌名和艺人搜索';

  @override
  String get nowPlayingSearchFailedRetry => '搜索失败，重试';

  @override
  String get nowPlayingSearchOnlineCovers => '在线搜索封面';

  @override
  String get nowPlayingSearchOnlineCoversUploadA =>
      '搜索在线高清封面、上传本地图片或粘贴链接。只写入本机缓存，不改动原音频文件。';

  @override
  String get nowPlayingSearchVersions => '搜索版本';

  @override
  String get nowPlayingSearchingForLyrics => '正在查找歌词…';

  @override
  String get nowPlayingShowAiTranslationHoldFor => '显示 AI 翻译（长按更多）';

  @override
  String get nowPlayingSidecar => '同名文件';

  @override
  String get nowPlayingSomethingWentWrongWhileFetching => '查找歌词时出了点问题';

  @override
  String get nowPlayingSongTitle => '歌名';

  @override
  String nowPlayingSpeedABLoopChapters(Object speedTag) {
    return '倍速（$speedTag×）/ A-B 复读 / 章节';
  }

  @override
  String get nowPlayingSpeedABLoopChapters2 => '倍速 / A-B 复读 / 章节';

  @override
  String get nowPlayingSpeedPlaybackToolsTapTo => '倍速与播放工具（点击调节倍速、跳过静音或查看章节）';

  @override
  String get nowPlayingTapToPlayOrPause => '轻点播放或暂停，左右滑动切歌，长按打开播放队列';

  @override
  String get nowPlayingThisLyricsVersionCannotBe => '无法预览此歌词。';

  @override
  String get nowPlayingTitle => '歌曲名';

  @override
  String get nowPlayingTitleOrArtist => '歌名或艺人';

  @override
  String get nowPlayingTrackDial => '曲目刻度';

  @override
  String get nowPlayingTrackInfoCopied => '已复制曲目信息';

  @override
  String nowPlayingTrackSource(Object quality) {
    return '查看曲目来源：$quality';
  }

  @override
  String nowPlayingTranslatedCached(Object model) {
    return '翻译完成（$model，已缓存）';
  }

  @override
  String get nowPlayingTranslationSettings => 'AI 翻译设置…';

  @override
  String get nowPlayingUploadImage => '上传本地图片';

  @override
  String get nowPlayingUseDefault => '恢复默认';

  @override
  String get nowPlayingUseThisCover => '使用这张封面';

  @override
  String nowPlayingViewAlbum(Object album) {
    return '查看专辑 $album';
  }

  @override
  String nowPlayingViewArtist(Object artistNames) {
    return '查看艺人 $artistNames';
  }

  @override
  String get nowPlayingViewSources => '查看来源';

  @override
  String get nowPlayingWordByWord => '逐字';

  @override
  String get playerAddToQueue => '加入播放队列';

  @override
  String get playerAfterCurrent => '当前之后';

  @override
  String get playerCheckingQueue => '正在检查队列';

  @override
  String get playerClearFilter => '清除筛选';

  @override
  String get playerClearQueue => '清空队列';

  @override
  String get playerClearTheQueue => '清空播放队列？';

  @override
  String get playerClearUpcoming => '清除未播放曲目';

  @override
  String get playerClearUpcomingTracks => '清除未播放曲目？';

  @override
  String playerClearedWithFailures(Object failed) {
    return '已清除，$failed 首失败';
  }

  @override
  String get playerCloseQueue => '关闭播放队列';

  @override
  String playerCopiedFirstOfTracks(Object limit, Object length) {
    return '已复制前 $limit 首（共 $length 首）';
  }

  @override
  String playerCopiedQueueTracks(Object length) {
    return '已复制队列（$length 首）';
  }

  @override
  String get playerCopyQueue => '复制队列';

  @override
  String get playerCouldNotOpenTheVideo => '视频暂时无法打开，请稍后再试';

  @override
  String get playerCouldntAddToQueue => '没能加入播放队列';

  @override
  String playerCustom(Object displayLabel) {
    return '自定义（$displayLabel）…';
  }

  @override
  String get playerCustomDuration => '自定义时长…';

  @override
  String get playerCustomSleepTimer => '自定义睡眠定时';

  @override
  String get playerDeleted => '（已删除）';

  @override
  String get playerDisableExclusiveMode => '关闭独占模式';

  @override
  String get playerDragToReorder => '拖动排序';

  @override
  String get playerDurationMinutesN1N480 => '定时时长（分钟，1–480）';

  @override
  String get playerEnableExclusiveMode => '开启独占模式';

  @override
  String get playerEnableSmartShuffle => '开启智能随机';

  @override
  String get playerEndOfTrack => '放完这首';

  @override
  String get playerExtendN15Min => '再延长 15 分钟';

  @override
  String get playerExtendN5Min => '再延长 5 分钟';

  @override
  String playerFailedToCheckQueue(Object e) {
    return '检查队列失败：$e';
  }

  @override
  String playerFailedToClearQueue(Object e) {
    return '清除队列失败：$e';
  }

  @override
  String playerFailedToCopyQueue(Object e) {
    return '复制队列失败：$e';
  }

  @override
  String get playerFailedToLoadQueue => '队列加载失败';

  @override
  String get playerFailedToLoadQueueRetry => '队列加载失败，重试';

  @override
  String playerFailedToOpenAlbum(Object e) {
    return '打开专辑失败：$e';
  }

  @override
  String playerFailedToOpenArtist(Object e) {
    return '打开艺人失败：$e';
  }

  @override
  String playerFailedToReadQueue(Object error) {
    return '读取队列失败：$error';
  }

  @override
  String playerFailedToSavePlaylist(Object e) {
    return '保存歌单失败：$e';
  }

  @override
  String playerFailedToShuffleQueue(Object e) {
    return '打乱队列失败：$e';
  }

  @override
  String get playerFailedToSwitchOutputDevice => '切换输出设备失败';

  @override
  String get playerFailedToSwitchOutputMode => '切换输出模式失败';

  @override
  String get playerFilterQueue => '筛选队列';

  @override
  String get playerFindInQueue => '在队列中查找';

  @override
  String get playerForwardN30Seconds => '快进 30 秒';

  @override
  String get playerFullscreenStageF11 => '全屏舞台 (F11)';

  @override
  String get playerJumpToNowPlaying => '定位到正在播放';

  @override
  String playerM(Object minutes) {
    return '$minutes 分';
  }

  @override
  String playerMin(Object mins) {
    return '$mins 分钟';
  }

  @override
  String get playerMin2 => '分钟';

  @override
  String playerMin3(Object m) {
    return '$m 分钟';
  }

  @override
  String get playerMiniPlayerTapToOpen => '迷你播放器，轻点打开正在播放，左右滑动切歌';

  @override
  String get playerMoveDown => '下移';

  @override
  String get playerMoveToBottom => '移到底部';

  @override
  String get playerMoveToNext => '移到下一首';

  @override
  String get playerMoveToTop => '移到顶部';

  @override
  String get playerMoveUp => '上移';

  @override
  String get playerN15Min => '15 分钟';

  @override
  String get playerN30Min => '30 分钟';

  @override
  String get playerN60Min => '60 分钟';

  @override
  String get playerN90Min => '90 分钟';

  @override
  String get playerNoDuplicateQueueTracks => '队列里没有重复曲目';

  @override
  String get playerNoMatchingTracks => '没有匹配的曲目';

  @override
  String get playerNoTracksCouldBeSaved => '没有可保存的曲目';

  @override
  String get playerNoUpcomingTracks => '没有未播放的曲目';

  @override
  String get playerNoVideoForThisTrack => '这首歌没有视频';

  @override
  String get playerNotEnoughUpcomingTracks => '没有足够的未播放曲目';

  @override
  String get playerOpenInBrowser => '在浏览器打开';

  @override
  String get playerOpenNowPlaying => '打开播放页';

  @override
  String get playerOpenVideoInBrowser => '在浏览器打开视频';

  @override
  String get playerPlayNext => '下一首播放';

  @override
  String get playerPlaybackProgress => '播放进度';

  @override
  String get playerQueueActions => '队列操作';

  @override
  String get playerQueueChangedSelectTheTrack => '队列已变化，请重新选择曲目';

  @override
  String get playerQueueInfo => '队列信息';

  @override
  String get playerQueueIsEmpty => '队列为空';

  @override
  String get playerRandomShuffleTapToTurn => '纯随机（点击关闭）';

  @override
  String get playerRemoveDuplicateTracks => '移除重复曲目？';

  @override
  String get playerRemoveFromQueue => '从队列移除';

  @override
  String playerRemovedDuplicateEntries(Object removed) {
    return '已移除 $removed 个重复条目';
  }

  @override
  String playerRemovedFailed(Object removed, Object failed) {
    return '已移除 $removed 个，$failed 个失败';
  }

  @override
  String get playerRepeatAll => '列表循环';

  @override
  String get playerRepeatAllTapForRepeat => '列表循环（点击切单曲循环）';

  @override
  String get playerRepeatOneTapToTurn => '单曲循环（点击关闭）';

  @override
  String get playerReplayN10Seconds => '快退 10 秒';

  @override
  String playerSavedTracksTo(Object saved, Object name) {
    return '已保存 $saved 首到歌单「$name」';
  }

  @override
  String playerSavedTracksToFailed(Object saved, Object name, Object failed) {
    return '已保存 $saved 首到歌单「$name」，$failed 首失败';
  }

  @override
  String get playerShuffle => '打乱';

  @override
  String get playerShuffleUpcoming => '打乱未播放曲目';

  @override
  String get playerShuffleUpcomingTracks => '打乱未播放曲目？';

  @override
  String playerShuffledTracks(Object count) {
    return '已打乱 $count 首';
  }

  @override
  String playerShuffledWithFailures(Object failed) {
    return '已打乱，$failed 首失败';
  }

  @override
  String playerSleepTimer(Object displayLabel) {
    return '睡眠定时：$displayLabel';
  }

  @override
  String get playerSleepTimer2 => '睡眠定时';

  @override
  String playerSleepTimerAboutMinLeft(Object displayLabel, Object minutes) {
    return '睡眠定时：$displayLabel（剩余约 $minutes 分钟）';
  }

  @override
  String get playerSmartShuffleTapForRandom => '智能随机（点击切纯随机）';

  @override
  String get playerStart => '开始定时';

  @override
  String get playerSystemDefault => '跟随系统默认';

  @override
  String get playerTheInAppPlayerIs => '应用内播放器不可用，已在浏览器打开';

  @override
  String get playerTheQueueAndCurrentPlayback => '队列和当前播放都会停止。';

  @override
  String playerThisRandomlyReordersTheTracks(Object count) {
    return '将随机重排当前曲目之后的 $count 首，当前播放不会中断。';
  }

  @override
  String playerThisRemovesDuplicateEntriesKeeping(Object length) {
    return '将移除 $length 个重复条目，每个曲目保留第一次出现；正在播放的曲目不会移除。';
  }

  @override
  String playerThisRemovesTheTracksAfter(Object count) {
    return '将移除当前曲目之后的 $count 首，当前播放不会停止。';
  }

  @override
  String get playerThisTrackHasNoAlbum => '这首歌没有关联专辑';

  @override
  String get playerTotalTime => '总时长';

  @override
  String get playerTotalTracks => '总曲目';

  @override
  String playerTracks(Object total) {
    return '$total 首';
  }

  @override
  String playerTracks2(Object upcoming, Object upcomingMs) {
    return '$upcoming 首 · $upcomingMs';
  }

  @override
  String playerTracks3(Object length) {
    return '$length 首';
  }

  @override
  String get playerUpcomingTracksCleared => '已清除未播放曲目';

  @override
  String get playerVideoOpenedInTheApp => '视频已在应用内打开';

  @override
  String playerVolume(Object v) {
    return '音量 $v%';
  }

  @override
  String get playerWatchVideo => '观看视频';

  @override
  String get playlistAutoDetect => '自动识别';

  @override
  String get playlistBetween => '区间';

  @override
  String get playlistBitDepth => '位深';

  @override
  String get playlistBitrateKbps => '码率（kbps）';

  @override
  String get playlistChooseAFileOrPaste => '请先选择文件或粘贴导出内容';

  @override
  String get playlistChooseFile2 => '选择导出文件';

  @override
  String get playlistCodec => '编码格式';

  @override
  String get playlistContains => '包含';

  @override
  String playlistCouldntLoadRules(Object e) {
    return '规则加载失败：$e';
  }

  @override
  String playlistCouldntReadFile(Object e) {
    return '读取文件失败：$e';
  }

  @override
  String get playlistDateAdded => '入库时间';

  @override
  String playlistDeselectListedEntries(Object visibleCount) {
    return '取消选择当前 $visibleCount 项';
  }

  @override
  String get playlistDoesNotContain => '不包含';

  @override
  String get playlistDurationMs => '时长（毫秒）';

  @override
  String get playlistEditFullPlaylist => '编辑完整歌单';

  @override
  String get playlistEquals => '等于';

  @override
  String get playlistExportFormat2 => '导出格式';

  @override
  String playlistFailedToReadFile(Object e) {
    return '读取文件失败：$e';
  }

  @override
  String get playlistFallbackPlaylistNameForCsv => '默认歌单名（CSV 或无标题时使用）';

  @override
  String get playlistFolderActions => '文件夹操作';

  @override
  String get playlistGreaterOrEqual => '大于等于';

  @override
  String get playlistGreaterThan => '大于';

  @override
  String get playlistImportComplete => '歌单导入完成';

  @override
  String get playlistImportItunesSpotify => '导入 iTunes / Spotify';

  @override
  String get playlistImportItunesSpotifyPlaylists => '导入 iTunes / Spotify 歌单';

  @override
  String playlistImportedPlaylistSMatchedTracks(
    Object length,
    Object totalMatched,
    Object totalTracks,
    Object overallRate,
  ) {
    return '已导入 $length 张歌单，共匹配 $totalMatched / $totalTracks 首（$overallRate%）。';
  }

  @override
  String get playlistIn => '属于';

  @override
  String get playlistLastPlayed => '最近播放';

  @override
  String get playlistLessOrEqual => '小于等于';

  @override
  String get playlistLessThan => '小于';

  @override
  String get playlistLoved => '喜欢';

  @override
  String get playlistMatchImport => '开始匹配导入';

  @override
  String get playlistMatchesTracksAgainstYourLibrary =>
      '按曲名、艺人、专辑与时长自动匹配本地资料库，支持 iTunes Library XML、Spotify Playlist JSON 与 Exportify CSV。';

  @override
  String get playlistMatching => '正在匹配…';

  @override
  String playlistMergedFailed(Object added, Object failed) {
    return '已合并 $added 首，$failed 首失败';
  }

  @override
  String playlistMergedTracks(Object added) {
    return '已合并 $added 首曲目';
  }

  @override
  String get playlistMoveToFolder => '移动到文件夹';

  @override
  String get playlistNewFolder => '新建文件夹';

  @override
  String get playlistNewPlaylistFolder => '新建歌单文件夹';

  @override
  String get playlistNoPlaylistsInThisFolder => '文件夹内暂无歌单';

  @override
  String get playlistNotEquals => '不等于';

  @override
  String get playlistNotIn => '不属于';

  @override
  String get playlistOnlineCollections => '在线歌单与榜单';

  @override
  String get playlistOpenFirstPlaylist => '查看首张歌单';

  @override
  String get playlistPasteClipboard => '粘贴剪贴板';

  @override
  String get playlistPickAXmlJsonCsv => '可选择 .xml / .json / .csv 文件，或直接粘贴文本…';

  @override
  String get playlistPickItunesSpotifyExportFile => '选择 iTunes / Spotify 导出文件';

  @override
  String get playlistPlayCount => '播放次数';

  @override
  String get playlistQualityScore => '音质分';

  @override
  String get playlistRating => '评分';

  @override
  String playlistRemovedEntries(Object removed) {
    return '已移除 $removed 个条目';
  }

  @override
  String playlistRemovedMissingEntries(Object removed) {
    return '已移除 $removed 个缺失条目';
  }

  @override
  String get playlistRenameFolder => '重命名文件夹';

  @override
  String get playlistRootNoFolder => '根目录（移出文件夹）';

  @override
  String get playlistSampleRateHz => '采样率（Hz）';

  @override
  String playlistSavedTracksTo(Object saved, Object name) {
    return '已保存 $saved 首到「$name」';
  }

  @override
  String playlistSavedTracksToFailed(Object saved, Object name, Object failed) {
    return '已保存 $saved 首到「$name」，$failed 首失败';
  }

  @override
  String playlistSelectAllListedEntries(Object visibleCount) {
    return '全选当前 $visibleCount 项';
  }

  @override
  String playlistSelected(Object count) {
    return '已选 $count 首';
  }

  @override
  String playlistUnmatched(Object length) {
    return '未匹配曲目（$length 首）：';
  }

  @override
  String get pluginAllInstalledPluginsAreUp => '所有已安装插件均为最新版本。';

  @override
  String get pluginAllowAndroidExtension => '允许运行 Android 扩展';

  @override
  String pluginAllowRunning(Object program) {
    return '允许启动 $program';
  }

  @override
  String get pluginAndroidNativeExtension => 'Android 原生扩展';

  @override
  String get pluginBack => '返回编辑';

  @override
  String get pluginBrowseSource => '浏览音源';

  @override
  String get pluginBrowseSourceCatalogs => '浏览音源目录';

  @override
  String pluginCheckFailed(Object error) {
    return '检查失败：$error';
  }

  @override
  String get pluginCheckPluginUpdates => '检查插件更新';

  @override
  String get pluginCheckingCatalogVersions => '正在比对插件目录版本…';

  @override
  String get pluginClipboardIsEmpty => '剪贴板为空';

  @override
  String get pluginConfirmImport => '确认导入';

  @override
  String get pluginCopiedLekisRuleShareCode => '已复制 lekis://rule/ 分享码';

  @override
  String get pluginCopiedRuleJson => '已复制规则 JSON';

  @override
  String get pluginCopyRuleJson => '复制规则 JSON';

  @override
  String get pluginCopyShareCode => '复制分享码';

  @override
  String get pluginCreateDeclarativeRule => '新建声明式规则';

  @override
  String get pluginDeclarativeRule => '声明式规则';

  @override
  String get pluginDeclarativeRulesRunZeroArbitrary =>
      '声明式规则仅解析 JSON 与正则，不执行任意代码，所有请求严格受下方 HTTPS 域名白名单约束。';

  @override
  String get pluginDesktopOnlyInstallTheProgram =>
      '仅桌面端。请先安装该程序；允许后，程序可以访问本机文件和网络。';

  @override
  String get pluginEd25519Signed => 'Ed25519 签名有效';

  @override
  String get pluginEditRule => '编辑规则';

  @override
  String get pluginEnableAMusicSourceIn => '在插件设置中启用音乐来源后可在这里浏览。';

  @override
  String get pluginEnterASongOrArtist => '输入测试歌名或艺人…';

  @override
  String get pluginFormatJson => '格式化 JSON';

  @override
  String get pluginImportCommunityRule => '导入社区规则';

  @override
  String get pluginInstalledImportWillOverwrite => '已安装，导入将覆盖更新';

  @override
  String get pluginInvalidSignature => '签名校验失败';

  @override
  String get pluginLoadMore => '加载更多';

  @override
  String get pluginMetadata => '元数据';

  @override
  String get pluginMygoCompatibilitySearchPublicCollections =>
      'MyGO 兼容插件：支持搜索、公开内容浏览和直接音频播放。网页登录、远程播放及后台转码暂不支持。';

  @override
  String get pluginNativeCodeHasTheSame =>
      '扩展代码与应用拥有相同权限，可以访问应用数据和网络，不受插件域名限制。请仅允许你信任的插件。关闭后将停止后续调用，已经运行的代码可能仍会继续。';

  @override
  String get pluginNoCodeTheme => '无代码（主题）';

  @override
  String get pluginNoMusicHereYet => '暂无内容';

  @override
  String get pluginNoTracksMatched => '没有匹配到曲目。';

  @override
  String get pluginOpenACollectionFromA => '打开音源里的歌单或榜单即可订阅。';

  @override
  String get pluginOrEnterATrackId => '或直接输入曲目 ID 测试播放解析…';

  @override
  String get pluginPasteFromClipboard => '从剪贴板读取';

  @override
  String get pluginPasteJsonLekisRuleShare =>
      '粘贴 JSON、lekis://rule/ 分享码或选择 .json 文件';

  @override
  String pluginPasteThePublisherN32Byte(Object name) {
    return '输入插件发布者的 32 字节 Ed25519 公钥（Base64），核对 $name 的清单未被篡改。';
  }

  @override
  String get pluginPickJsonFile => '选择 .json 文件';

  @override
  String get pluginPlaylistImporter => '歌单导入';

  @override
  String get pluginPreviewPermissions => '解析并预览权限';

  @override
  String get pluginRecheck => '重新检查';

  @override
  String get pluginRefreshCollection => '刷新目录';

  @override
  String pluginResultsTracksMs(Object length, Object latencyMs) {
    return '搜索结果：$length 首（$latencyMs ms）';
  }

  @override
  String get pluginRetryLoadingProcessPermission => '重试读取程序权限';

  @override
  String get pluginRule => '声明式规则';

  @override
  String get pluginRuleDraft => '规则草稿';

  @override
  String get pluginRuleJsonLekisRuleShare =>
      '规则 JSON / lekis://rule/... 分享码 / HTTPS .json 链接';

  @override
  String get pluginRunSearchTest => '运行搜索测试';

  @override
  String get pluginRunsReadOnlySearchAnd => '仅在内存中测试搜索与播放地址权限校验，不会向资料库写入任何曲目。';

  @override
  String get pluginScrobbler => '听歌记录';

  @override
  String get pluginSearchTestFailed => '搜索测试失败';

  @override
  String get pluginSignatureDidNotMatchUnsigned => '签名验证未通过（未签名或公钥不匹配）。';

  @override
  String get pluginSignatureValidForThisPublic => '签名验证通过：与该受信公钥匹配。';

  @override
  String get pluginSignedUnverifiedKey => '含签名（待验公钥）';

  @override
  String get pluginSource => '音源';

  @override
  String get pluginSourceDisabledOrRemoved => '音源未启用或已移除';

  @override
  String get pluginStreamResolutionFailed => '播放地址解析失败';

  @override
  String get pluginStreamUrlVerified => '播放地址校验通过';

  @override
  String get pluginSubscriptions => '我的订阅';

  @override
  String get pluginSupportsHttpsCatalogJsonIndex =>
      '支持 HTTPS catalog.json / index.json，或直接填 GitHub 仓库 owner/repo';

  @override
  String get pluginTestRule => '测试规则';

  @override
  String get pluginTestSource => '测试音源';

  @override
  String get pluginTestStream => '测流';

  @override
  String get pluginUnsigned => '未签名';

  @override
  String get pluginUpdate => '更新';

  @override
  String get pluginUpdateUrlMustBeHttps => '更新链接必须是有效的 HTTPS 地址';

  @override
  String get pluginValidateSave => '校验并保存';

  @override
  String pluginVerificationFailed(Object e) {
    return '验证失败：$e';
  }

  @override
  String get pluginVerify => '验证';

  @override
  String get pluginVerifyEd25519Signature => '校验 Ed25519 签名';

  @override
  String get pluginVideo => '视频播放';

  @override
  String get pluginVisualizer => '可视化';

  @override
  String podcastDaysAgo(Object days) {
    return '$days 天前';
  }

  @override
  String get podcastDownloadRemoveOffline => '离线下载 / 清理缓存';

  @override
  String get podcastDownloadingEpisode => '开始离线下载单集…';

  @override
  String podcastEpisodeDownloadFailed(Object e) {
    return '单集离线操作失败：$e';
  }

  @override
  String get podcastEpisodeDownloadedForOfflinePlay => '单集离线下载完成';

  @override
  String podcastH(Object hours) {
    return '$hours 小时';
  }

  @override
  String podcastHM(Object hours, Object minutes) {
    return '$hours 小时 $minutes 分';
  }

  @override
  String podcastLeft(Object position) {
    return '剩余 $position';
  }

  @override
  String podcastM(Object minutes) {
    return '$minutes 分钟';
  }

  @override
  String get podcastOfflineEpisodeRemoved => '已删除离线音频文件';

  @override
  String podcastPlayed2(Object position) {
    return '听到 $position';
  }

  @override
  String podcastS(Object seconds) {
    return '$seconds 秒';
  }

  @override
  String get podcastToday => '今天';

  @override
  String get podcastYesterday => '昨天';

  @override
  String get radioChina => '中国';

  @override
  String get radioChinese => '中文';

  @override
  String get radioClearFilters => '清除筛选';

  @override
  String get radioDeleteCustomStation => '删除自定义电台';

  @override
  String get radioEnglish => '英语';

  @override
  String get radioFrench => '法语';

  @override
  String get radioGerman => '德语';

  @override
  String get radioItalian => '意大利语';

  @override
  String get radioJapanese => '日语';

  @override
  String get radioKorean => '韩语';

  @override
  String get radioOnlyHttpAndHttpsAre => '仅支持 http:// 和 https://；不会保存任何账号密码。';

  @override
  String get radioPortuguese => '葡萄牙语';

  @override
  String get radioRemoveFromFavorites => '取消收藏';

  @override
  String get radioRussian => '俄语';

  @override
  String get radioSpanish => '西班牙语';

  @override
  String get radioSupportsASingleHttpHttps =>
      '支持单条 http/https 流地址，也支持粘贴 M3U / PLS 歌单。';

  @override
  String get searchAlbumCatalogue => '专辑目录';

  @override
  String get searchAlbums => '搜索专辑';

  @override
  String get searchArtist => '艺人';

  @override
  String get searchBrowseSource => '浏览音源';

  @override
  String get searchClearAll => '清空';

  @override
  String get searchCouldNotOpenLink => '无法打开链接';

  @override
  String get searchCouldNotRemoveTheCredential => '无法删除凭据';

  @override
  String get searchCouldNotSaveTheCredential => '无法保存凭据';

  @override
  String get searchEnterASongArtistOr => '输入歌名、艺人或歌曲链接。';

  @override
  String get searchEnterAnAlbumArtistAnd => '请输入专辑、艺人和两位地区代码';

  @override
  String get searchFailedCheckTheToken => '查询失败，请检查令牌、地区或网络。令牌过期后需要更新。';

  @override
  String searchFor(Object name, Object query) {
    return '在 $name 搜索「$query」';
  }

  @override
  String get searchIn => '搜索范围';

  @override
  String get searchMarketEGSg => '地区（如 SG）';

  @override
  String get searchNoAlbumsFound => '没有找到专辑';

  @override
  String searchNoResultsFor(Object query) {
    return '没有找到「$query」';
  }

  @override
  String get searchOnThisDeviceTheToken => '此设备上的令牌只保存在当前页面的内存中，关闭页面后清除。';

  @override
  String get searchOnlineAlbumCatalogue => '在线专辑目录';

  @override
  String get searchRecentSearches => '最近搜索';

  @override
  String searchRemove(Object query) {
    return '移除“$query”';
  }

  @override
  String get searchRemoveToken => '删除令牌';

  @override
  String get searchReplaceToken => '更新令牌';

  @override
  String get searchSaveSecurely => '安全保存';

  @override
  String get searchShowMoreResults => '显示更多结果';

  @override
  String searchShowingFirstResults(Object searchMaxLimit) {
    return '已显示前 $searchMaxLimit 个结果';
  }

  @override
  String get searchShuffleAll => '随机播放';

  @override
  String get searchSongs => '搜索歌曲';

  @override
  String get searchSongsAlbumsArtists => '歌曲、专辑、艺人';

  @override
  String get searchSourceUnavailable => '音源不可用';

  @override
  String get searchTryAnotherKeywordOrCheck => '换一个关键词，或检查一下拼写。';

  @override
  String get searchUseForThisSession => '用于本次查询';

  @override
  String get searchYouCanAlsoSearchChinese => '中文名称也支持拼音搜索。';

  @override
  String get searchYourLibrary => '搜索你的资料库';

  @override
  String get settingsAPresetWithThisName => '已有同名预设，请更换名称。';

  @override
  String get settingsAddApi => '添加 API';

  @override
  String get settingsAddCustomApiSource => '添加自定义 API 源';

  @override
  String get settingsAdvertiseThisDeviceAsA => '开启后将本机作为局域网 DLNA 音箱接收外部投屏音频流';

  @override
  String get settingsAiLyricsTranslation => 'AI 歌词翻译';

  @override
  String get settingsAmber => '琥珀金';

  @override
  String get settingsAndroidCannotExecuteExternalLlama =>
      'Android 暂不支持直接运行外部本地推理组件，建议使用局域网 Ollama 或 OpenAI 兼容接口';

  @override
  String get settingsApiBaseUrl => '接口地址 (Base URL)';

  @override
  String get settingsApiKeyCleared => '已清除 API Key';

  @override
  String get settingsApiKeyNeeded => '需 API Key';

  @override
  String get settingsApiKeySaved => 'API Key 已加密保存';

  @override
  String get settingsApiKeyToken => 'API Key / Token';

  @override
  String get settingsAppendUnplayedLibraryTracksWhen =>
      '列表播完且未开循环时，自动从资料库续播相似 / 未听曲目';

  @override
  String get settingsArtworkApi => '专辑封面源';

  @override
  String get settingsArtworkProvidersHigherPriorityRuns => '专辑封面提供方优先级（靠前优先并发）';

  @override
  String get settingsArtworkSources => '专辑封面源';

  @override
  String get settingsAssociateMp3FlacM4aWav =>
      '关联 MP3、FLAC、M4A、WAV、OGG、OPUS、DSF 等音乐格式，双击音频文件时直接用月兔播放';

  @override
  String get settingsAuthentication => '鉴权方式';

  @override
  String get settingsAutoContinueRadio => '队列播完自动漫游续播';

  @override
  String get settingsAutoDeletePlayedPodcasts => '播客听完自动清理离线文件';

  @override
  String get settingsAutoDetectModelsDirApp => '自动检测（模型目录 / 程序目录 / PATH）';

  @override
  String get settingsAutoPlayOnStartup => '启动时自动播放';

  @override
  String get settingsAutoScanLocalMusicOn => '启动时自动扫描本机音乐';

  @override
  String get settingsAutomaticallyDiscoverStandardLocalMusic =>
      '启动后自动发现本机「音乐」等常见文件夹并增量同步新歌';

  @override
  String get settingsAutomaticallyResumePlaybackAfterRestoring =>
      '打开应用并恢复上次播放队列后自动继续播放';

  @override
  String settingsBackupRestoreFailed(Object e) {
    return '恢复备份失败：$e';
  }

  @override
  String get settingsBatchExportAllPlaylistsM3u8 => '批量导出全部歌单 (.m3u8)';

  @override
  String settingsBatchPlaylistExportFailed(Object e) {
    return '批量导出失败：$e';
  }

  @override
  String get settingsBilingualOutput => '双语对照输出';

  @override
  String settingsCachedTranslationsAvailableOffline(Object cacheCount) {
    return '已缓存 $cacheCount 首歌词翻译（离线可直接复用）';
  }

  @override
  String get settingsCellularStreamingQuality => '移动网络播放音质';

  @override
  String get settingsCheckTheJsonFormat => '无法读取 JSON，请检查格式';

  @override
  String get settingsChooseDirectPlayOrServer =>
      '外出使用移动网络播放 Jellyfin / Emby / Subsonic / Plex 时，选择直连原文件或服务端转码码率';

  @override
  String get settingsChooseDirectPlayOrServer2 =>
      '外出使用移动网络播放媒体服务器时，选择直连原文件或服务端转码码率';

  @override
  String get settingsChooseFolderForExportedPlaylists => '选择保存歌单的文件夹';

  @override
  String get settingsCircuitOpen => '暂停重试';

  @override
  String get settingsClearKey => '清除密钥';

  @override
  String get settingsClearSavedSecret => '清除已保存的密钥';

  @override
  String settingsClearedCachedTranslations(Object removed) {
    return '已清空 $removed 条翻译缓存';
  }

  @override
  String get settingsCommaSeparatedEGHome => '多个名称用逗号分隔，例如：Home_5G, Home_2.4G';

  @override
  String settingsConfigureApiKey(Object name) {
    return '配置 $name API Key';
  }

  @override
  String get settingsConnectYourOwnArtworkOr =>
      '接入你自己的专辑封面或歌词接口；API Key 仅加密保存在系统钥匙串中。';

  @override
  String get settingsCopied2 => '设置已复制';

  @override
  String get settingsCopyJson => '复制 JSON';

  @override
  String get settingsCopyLightweightSettingsJsonTo =>
      '仅复制轻量设置 JSON 到剪贴板（不含歌单和播放历史）';

  @override
  String get settingsCustomApi => '自定义 API';

  @override
  String get settingsCustomLrclibBaseUrl => '自定义 LRCLIB 镜像地址';

  @override
  String get settingsCustomLrclibMirrorUrl => 'LRCLIB 自定义镜像地址';

  @override
  String get settingsDataSaverOnMeteredLow => '计费网络与低电量省流';

  @override
  String settingsDeleteAndItsSavedSecret(Object name) {
    return '确定删除「$name」及其保存的密钥吗？';
  }

  @override
  String get settingsDeleteCustomApi => '删除自定义源';

  @override
  String get settingsDeleteModel => '删除模型';

  @override
  String settingsDeleted(Object fileName) {
    return '已删除模型：$fileName';
  }

  @override
  String get settingsDirectImage => 'URL 直出图片';

  @override
  String get settingsDiscoverAudioInStandardLocal => '主动发现本机音乐与下载目录中的音频并同步到资料库';

  @override
  String get settingsDlnaReceiverName => 'DLNA 接收端设备名';

  @override
  String settingsDoesNotSupportThisTracks(Object device, Object format) {
    return '$device 不支持本曲格式（$format），本曲使用普通输出';
  }

  @override
  String get settingsDownload => '开始下载';

  @override
  String settingsDownloadFailed(Object errText) {
    return '模型下载失败：$errText';
  }

  @override
  String get settingsDownloadOfflineModel => '下载离线模型';

  @override
  String get settingsDownloadStart => '下载并启动';

  @override
  String get settingsDownloadUrlOptionalMirror => '下载地址（可选镜像）';

  @override
  String settingsDownloadedStarted(Object afterDownloadName, Object port) {
    return '模型已下载并启动：$afterDownloadName$port';
  }

  @override
  String get settingsEGMyCoverService => '例如：我的封面服务';

  @override
  String get settingsEGMyLyricsService => '例如：我的歌词服务';

  @override
  String get settingsEditCustomApiSource => '编辑自定义 API 源';

  @override
  String get settingsEnableAiLyricsTranslation => '启用 AI 歌词翻译';

  @override
  String get settingsEnableDlnaMediarenderer => '启用 DLNA MediaRenderer 接收端';

  @override
  String get settingsEnterAHostnameOrIp => '请输入主机名或 IP 地址';

  @override
  String get settingsEnterANameOrJson => '请填写名称或 JSON。';

  @override
  String get settingsEnterANewKeyTo => '输入新密钥以覆盖';

  @override
  String get settingsEnterAPortFromN1 => '端口范围为 1–65535';

  @override
  String get settingsEnterTheSixDigitCode => '请输入 6 位配对码';

  @override
  String get settingsExportEveryStaticPlaylistAs =>
      '将所有普通歌单一次性导出为 UTF-8 M3U8 文件保存到指定文件夹';

  @override
  String get settingsExportFullLibraryBackupJson => '导出完整资料库备份 (.json)';

  @override
  String settingsExportedPlaylistsTo(Object written, Object dirPath) {
    return '已导出 $written 个歌单到 $dirPath';
  }

  @override
  String get settingsExportsSettingsLovedRatingsPlay =>
      '导出偏好设置、喜欢、评分、播放次数、歌单文件夹、全部歌单与自定义标签（不含任何密码或密钥）';

  @override
  String get settingsExtraHeadersOptionalKeyValue => '附加请求头（可选，每行 Key: Value）';

  @override
  String get settingsExtractEmbeddedCoverFromFirst => 'NAS 每专辑抽首曲提取内嵌封面';

  @override
  String settingsFailedMs(Object elapsedMs) {
    return '失败 · $elapsedMs ms';
  }

  @override
  String settingsFailedToExtractUpdateArchive(Object stderr) {
    return '解压更新包失败：$stderr';
  }

  @override
  String settingsFailedToStartLocalModel(Object errText) {
    return '启动本地模型失败：$errText';
  }

  @override
  String settingsFailedToStopLocalServer(Object errText) {
    return '停止本地模型失败：$errText';
  }

  @override
  String get settingsForest => '森林绿';

  @override
  String get settingsFriendlyName => '局域网显示名称';

  @override
  String settingsFullBackupExportFailed(Object e) {
    return '导出完整备份失败：$e';
  }

  @override
  String get settingsHeaderName => '请求头名称';

  @override
  String get settingsHomeScreenWidget => '桌面小组件';

  @override
  String get settingsHomeWiFiSsids => '家庭 Wi-Fi 名称（SSID）';

  @override
  String get settingsHttpMethod => '请求方式';

  @override
  String get settingsIdleAutoUnload => '空闲自动卸载';

  @override
  String get settingsImportAPreviouslySavedLekis =>
      '导入先前保存的月兔音乐全量备份文件并合并恢复资料库用户数据';

  @override
  String settingsImportFailed(Object e) {
    return '导入失败：$e';
  }

  @override
  String get settingsImportJson => '导入 JSON';

  @override
  String get settingsImportPreset => '导入预设';

  @override
  String get settingsImportSettings => '导入设置';

  @override
  String settingsImportedSettings(Object applied) {
    return '已导入 $applied 项设置';
  }

  @override
  String get settingsInAppUpdateIsNot => '当前环境不支持在线自更新';

  @override
  String get settingsInstallFolderIsNotWritable => '应用所在目录没有写入权限，请手动下载更新';

  @override
  String get settingsInvalidPresetJsonOrUnsupported =>
      '无法读取歌词预设，请检查 JSON 格式和版本。';

  @override
  String get settingsJsonCopied => '已复制 JSON';

  @override
  String get settingsJsonPath => 'JSON 字段路径';

  @override
  String get settingsJsonPathCommaSeparatedFallbacks => 'JSON 提取路径（逗号分隔备用路径）';

  @override
  String get settingsJsonPathModeRequiresA => 'JSON 路径模式需要填写提取路径';

  @override
  String get settingsKeepOriginalAndTranslationOn => '同一时间戳保留原文与译文；关闭后仅显示译文。';

  @override
  String get settingsKeySaved => '已配置 Key';

  @override
  String get settingsLeaveBlankToKeepExisting => '留空保持已保存密钥，输入新值可覆盖';

  @override
  String get settingsLeaveBlankToRestoreDefault =>
      '留空恢复官方默认地址 https://lrclib.net';

  @override
  String get settingsLlamaServerBinaryPath => 'llama-server 路径';

  @override
  String get settingsLlamaServerPath => 'llama-server 可执行文件路径';

  @override
  String get settingsLlamaServerReadyTapTo => '本地推理组件已就绪（点此自定义路径）';

  @override
  String get settingsLocalDlnaReceiver => '本机 DLNA 投屏接收端';

  @override
  String get settingsLocalHyMt3N1N8B => '本地 Hy-MT3 1.8B (GGUF)';

  @override
  String get settingsLocalInferenceServer => '本地推理服务开关';

  @override
  String get settingsLocalServerStoppedAndMemory => '本地推理服务已停止，已释放内存';

  @override
  String get settingsLogsCopied => '日志已复制';

  @override
  String get settingsLowMemoryNoticeN4Gb => '低内存设备提示（≤ 4 GB）';

  @override
  String get settingsLyricsApi => '歌词源';

  @override
  String get settingsLyricsProvidersHigherPriorityRuns => '歌词提供方优先级（靠前优先）';

  @override
  String get settingsLyricsSourceOptions => '歌词源高级选项';

  @override
  String get settingsLyricsSources => '歌词源';

  @override
  String get settingsMetadataCustomApis => '元数据与自定义 API 源';

  @override
  String settingsModelDownloadedAndSelectedBut(Object errText) {
    return '模型已下载并切换为本地模式，但未能启动：$errText';
  }

  @override
  String get settingsModelName => '模型名称';

  @override
  String get settingsModelsAreNeverBundledAnd =>
      '模型不内置于安装包，仅按需下载到本机数据目录；下载完成后将自动启用并启动本地推理服务。可替换为自定义镜像链接。';

  @override
  String get settingsModelsDirectory => '模型存放目录';

  @override
  String get settingsMoonrise => '月升紫';

  @override
  String get settingsMoveDown => '下移优先级';

  @override
  String get settingsMoveUp => '上移优先级';

  @override
  String get settingsN128KbpsLowData => '128 kbps（极省流量）';

  @override
  String get settingsN15Minutes => '15 分钟';

  @override
  String get settingsN192KbpsDataSaver => '192 kbps（省流量）';

  @override
  String get settingsN1Minute => '1 分钟';

  @override
  String get settingsN30Minutes => '30 分钟';

  @override
  String get settingsN320KbpsRecommended => '320 kbps（推荐）';

  @override
  String get settingsN3Minutes => '3 分钟';

  @override
  String get settingsN5MinutesDefault => '5 分钟（默认）';

  @override
  String get settingsNever => '不自动卸载';

  @override
  String get settingsNoAppBundleFoundIn => '更新包中未找到 .app 应用包';

  @override
  String get settingsNoLocalLlamaServerFound =>
      '未检测到本地推理组件；首次启动将自动下载官方运行时（约 16–25 MB），也可点此自定义路径';

  @override
  String get settingsNoLogsYet => '暂无日志';

  @override
  String get settingsNoOfflineModelInstalledAuto => '未下载离线模型（下载下方模型后自动启动）';

  @override
  String get settingsNoStaticPlaylistsToExport => '没有可导出的普通歌单';

  @override
  String get settingsNotRunningFromAApp => '当前并非从 .app 应用包运行，请前往下载页更新';

  @override
  String get settingsNotSetAllWiFi =>
      '未设置（任意 Wi-Fi 均视作在家）；填入后仅命中家庭 Wi-Fi 才优先局域网 NAS';

  @override
  String get settingsNotSetOptionalForOllama => '未设置（本地 Ollama 可留空）';

  @override
  String get settingsOcean => '深海蓝';

  @override
  String get settingsOff => '关';

  @override
  String get settingsOfflineModelHyMt3N1 => '离线模型 · Hy-MT3 1.8B（2026）';

  @override
  String settingsOkMsMatches(Object elapsedMs, Object matchCount) {
    return '成功 · $elapsedMs ms · 命中 $matchCount 条';
  }

  @override
  String get settingsOllamaLocal => 'Ollama（本地）';

  @override
  String get settingsOn => '开';

  @override
  String get settingsOpenaiCompatibleApi => 'OpenAI 兼容接口';

  @override
  String get settingsOriginalDirectPlay => '原画直连（不转码）';

  @override
  String get settingsPasteExportedJson => '粘贴导出的 JSON';

  @override
  String get settingsPasteExportedSettingsJsonTo => '粘贴之前复制的轻量设置 JSON，覆盖当前设置';

  @override
  String get settingsPasteYourApiKey => '粘贴你的 API Key';

  @override
  String get settingsPathCopied => '已复制目录路径';

  @override
  String get settingsPauseBackgroundFullTrackStream =>
      '在热点/蜂窝计费网络或低电量时暂停后台流媒体整曲缓存，避免额外流量消耗';

  @override
  String get settingsPermanentCache => '永久翻译缓存';

  @override
  String get settingsPickLekisBackupJson => '选择月兔音乐全量备份文件';

  @override
  String get settingsPlainLrc => '纯文本 / LRC';

  @override
  String get settingsPleaseEnterAName => '请填写 API 名称';

  @override
  String get settingsPleaseEnterTheAuthHeader => '请填写鉴权头名称或 Query 参数名';

  @override
  String get settingsPostJsonBody => 'POST JSON 请求体模板';

  @override
  String get settingsPreparingRuntimeAndStartingLocal => '正在准备本地推理组件并启动模型…';

  @override
  String get settingsPresetName => '预设名称';

  @override
  String get settingsPrivateKey => '私有 Key';

  @override
  String get settingsProvider => '提供方';

  @override
  String get settingsProviderCircuitBreakersReset => '已重置提供方重试限制';

  @override
  String get settingsQueryParameterName => 'Query 参数名';

  @override
  String get settingsQuickExportSettingsClipboard => '快速复制设置 (剪贴板)';

  @override
  String get settingsQuickImportSettingsClipboard => '粘贴恢复设置 (剪贴板)';

  @override
  String get settingsReadsOnlyTheFirstTrack =>
      '目录缺少 cover.jpg 时只轻读专辑第 1 首歌的文件头，减少联网封面补全';

  @override
  String get settingsReceiverDisplayName => '接收端显示名称';

  @override
  String get settingsRefresh => '刷新状态';

  @override
  String get settingsRemoveDownloadedEpisodeFilesOnce =>
      '播客单集播完后自动删除已下载的离线音频以释放空间';

  @override
  String get settingsResetBreakers => '重置重试限制';

  @override
  String get settingsResponseParsing => '响应解析模式';

  @override
  String get settingsRestore => '开始恢复';

  @override
  String get settingsRestoreFullBackup => '恢复完整资料库备份';

  @override
  String get settingsRestoreFullBackupJson => '从完整备份恢复 (.json)';

  @override
  String settingsRestoreSettingsLovedRatingsPlay(Object name) {
    return '将从「$name」恢复非敏感偏好设置、喜欢/评分/播放记录、歌单文件夹、全部歌单与自定义标签。现有资料库曲目不会被删除。是否继续？';
  }

  @override
  String settingsRestoredSettingsTrackStatesFolders(
    Object settingsRestored,
    Object userStatesRestored,
    Object foldersRestored,
    Object playlistsRestored,
    Object playlistItemsRestored,
    Object overlaysRestored,
  ) {
    return '恢复完成：设置 $settingsRestored 项 · 曲目状态 $userStatesRestored 首 · 文件夹 $foldersRestored 个 · 歌单 $playlistsRestored 张（$playlistItemsRestored 首）· 自定义标签 $overlaysRestored 项';
  }

  @override
  String get settingsRose => '玫瑰红';

  @override
  String get settingsRunTest => '开始测试';

  @override
  String get settingsRunningFromAReadOnly => '当前从只读镜像运行，请先拖入「应用程序」后再在线更新';

  @override
  String get settingsSaveCurrentAppearance => '保存当前组合';

  @override
  String get settingsSaveFullLibraryBackup => '保存完整资料库备份';

  @override
  String get settingsSaveThisAppearanceOrImport => '保存当前组合，或导入分享的 JSON';

  @override
  String get settingsSavedEncryptedInOsCredential => '加密保存至系统钥匙串';

  @override
  String settingsSavedFullBackup(Object fileName) {
    return '已保存完整备份：$fileName';
  }

  @override
  String get settingsSavedSecurelyHidden => '已加密保存（不会回显）';

  @override
  String get settingsScanLocalMusicNow => '立即扫描本机音乐';

  @override
  String get settingsScanningLocalMusicFolders => '正在扫描本机音乐目录…';

  @override
  String get settingsScrapingStrategy => '元数据与缓存';

  @override
  String get settingsSetApiKey => '配置 Key';

  @override
  String get settingsSetAsDefaultAudioPlayer => '设为默认音频播放器';

  @override
  String get settingsShowTheAiTranslateButton =>
      '开启后在播放页歌词视图显示 AI 翻译按钮；关闭时同时释放本地推理进程。';

  @override
  String get settingsShowsWhatsPlayingOnYour => '在桌面显示正在播放，可暂停、切歌';

  @override
  String get settingsStopLlamaServerAutomaticallyAfter =>
      '翻译完成后超过设定时间自动关闭本地推理服务以释放内存';

  @override
  String get settingsStoppedToggleOnToStart => '已停止（打开开关立即启动，或翻译时自动按需拉起）';

  @override
  String get settingsStoredEncryptedInTheOs => '密钥仅加密存入系统钥匙串，绝不写入明文配置或回显。';

  @override
  String get settingsStoredEncryptedInTheOs2 => '密钥仅加密保存在系统钥匙串中，绝不以明文存储或回显。';

  @override
  String get settingsSwitchTranslationBackend => '功能开关与翻译后端';

  @override
  String get settingsTargetLanguage => '目标语言';

  @override
  String settingsTest(Object name) {
    return '测试 $name';
  }

  @override
  String get settingsTest2 => '测试';

  @override
  String get settingsTheRecommendedHyMt3N1 =>
      '推荐的 Hy-MT3 1.8B（Apache-2.0）为独立第三方开源模型，本项目与其提供方无任何商业合作或利益关系。模型不内置于安装包，你可随时改用自定义镜像、Ollama 或任意 OpenAI 兼容接口。';

  @override
  String get settingsThirdPartyModelNotice => '第三方模型声明';

  @override
  String get settingsTopLevelValueMustBe => '顶层必须是 JSON 对象';

  @override
  String get settingsTrackTitle => '歌曲名';

  @override
  String get settingsTranslatesTheFullSongIn =>
      '整首歌作为上下文一次翻译，保留 LRC 时间戳并永久缓存到本机 SQLite。';

  @override
  String get settingsTranslationCache => '翻译缓存';

  @override
  String get settingsTranslatorApiKey => '翻译接口 API Key';

  @override
  String get settingsUnableToReadLyricSettings => '无法读取歌词设置';

  @override
  String get settingsUpdateArchiveShaN256Verification =>
      '安装包 SHA-256 校验失败，已中止更新';

  @override
  String get settingsUpdateKey => '更新 Key';

  @override
  String get settingsUrlTemplate => 'URL 模板';

  @override
  String get settingsUrlTemplateMustStartWith =>
      'URL 模板必须以 http:// 或 https:// 开头';

  @override
  String get settingsYourLauncherCantAddIt =>
      '当前桌面不支持直接添加。请长按桌面空白处 → 小组件 → 月兔音乐。';

  @override
  String get shellBrowse => '浏览';

  @override
  String get shellCloseLyrics => '关闭歌词';

  @override
  String sourcesAboutHMLeft(Object hours, Object rest) {
    return '剩余约 $hours 小时 $rest 分钟';
  }

  @override
  String sourcesAboutMLeft(Object minutes) {
    return '剩余约 $minutes 分钟';
  }

  @override
  String sourcesAboutSLeft(Object seconds) {
    return '剩余约 $seconds 秒';
  }

  @override
  String get sourcesAddToLibrary => '加入资料库';

  @override
  String get sourcesAutoScanLocalMusic => '自动扫描本机音乐';

  @override
  String get sourcesAutoScanLocalMusic2 => '自动扫描本机音乐';

  @override
  String get sourcesBrowseOnly => '仅连接不扫描';

  @override
  String get sourcesBrowsePlay => '浏览文件 / 点播';

  @override
  String get sourcesChooseFoldersSongs => '选择文件夹与歌曲';

  @override
  String get sourcesConfirmSelection => '确认选择';

  @override
  String get sourcesCopyCode => '复制短码';

  @override
  String get sourcesDeselectAll => '取消本层全选';

  @override
  String get sourcesDlnaDeviceDescriptionUrl => 'DLNA 设备描述地址 (XML URL)';

  @override
  String get sourcesDone => '退出多选';

  @override
  String get sourcesEditSelection => '修改已选内容';

  @override
  String get sourcesFastIndexingMode => '快速入库模式';

  @override
  String sourcesFoldersSelected(Object folders) {
    return '已选 $folders 个文件夹';
  }

  @override
  String sourcesFoldersSongs(Object folders, Object files) {
    return '$folders 个文件夹 · $files 首歌曲';
  }

  @override
  String sourcesFoldersSongsSelected(Object folders, Object files) {
    return '已选 $folders 个文件夹 · $files 首歌曲';
  }

  @override
  String sourcesFoundLocalMusicFolderS(
    Object addedCount,
    Object rescannedExisting,
  ) {
    return '已自动发现 $addedCount 个本机音乐目录并开始扫描，同时刷新 $rescannedExisting 个已有目录';
  }

  @override
  String sourcesFoundLocalMusicFolderS2(Object addedCount) {
    return '已自动发现 $addedCount 个本机音乐目录并开始扫描';
  }

  @override
  String get sourcesImportingSelectedItems => '已开始导入所选内容';

  @override
  String get sourcesInLibrary => '已入库';

  @override
  String get sourcesIncludedByParentFolder => '已随上级文件夹选中';

  @override
  String get sourcesIndexInstantlyByFileName =>
      '扫描时不逐首拉取音频标签，先按文件名秒速索引，播放时按需补全标签与封面';

  @override
  String get sourcesNoAudioFilesFoundIn => '未在常见本机目录发现音频文件，可点击「添加音源」手动选择文件夹';

  @override
  String get sourcesNoFoldersOrSongsSelected => '尚未选择文件夹或歌曲';

  @override
  String get sourcesOnlyScanSelectedFoldersAnd => '只扫描你勾选的文件夹和歌曲，大资料库更省时';

  @override
  String get sourcesOpenPlexAuth => '打开 Plex 授权页';

  @override
  String get sourcesOpenPlexTvLinkAnd =>
      '在浏览器打开 plex.tv/link 输入下方 4 位授权码，或直接前往授权页：';

  @override
  String get sourcesPinExpiredTapRefreshTo => '授权码已过期，请点击重新生成';

  @override
  String get sourcesPlayFolder => '播放本层';

  @override
  String get sourcesPlayNow => '立即播放';

  @override
  String get sourcesPlexAuthorizedChooseAServer => '已成功授权 Plex 账号，请选择要连接的服务器：';

  @override
  String sourcesProcessed(Object done) {
    return '已处理 $done';
  }

  @override
  String get sourcesRetry2 => '重新生成';

  @override
  String get sourcesSaveScanSelected => '保存并扫描已选';

  @override
  String get sourcesScanAll2 => '全部扫描';

  @override
  String get sourcesScanAllAudioFilesUnder => '自动扫描根目录下所有音频文件';

  @override
  String get sourcesScanScope => '管理扫描范围';

  @override
  String get sourcesScanScope2 => '扫描方式';

  @override
  String get sourcesScanSelectionMode => '扫描与选歌方式';

  @override
  String get sourcesScanStopped => '已停止扫描';

  @override
  String get sourcesScanningLocalMusic => '正在扫描本机音乐…';

  @override
  String sourcesScanningSources(Object count) {
    return '已开始扫描 $count 个音源';
  }

  @override
  String sourcesScanningSourcesFailedToStart(Object count, Object failed) {
    return '已开始扫描 $count 个音源，$failed 个启动失败';
  }

  @override
  String get sourcesSelectAll => '全选本层';

  @override
  String get sourcesSelectToImport => '多选导入';

  @override
  String get sourcesSelectedFoldersSongs => '自选文件夹与歌曲';

  @override
  String get sourcesSignInWithPlexPin => '通过 Plex PIN 网页授权并自动发现服务器';

  @override
  String get sourcesSignInWithPlexPin2 => 'Plex 网页 / PIN 快捷登录';

  @override
  String get sourcesSkipAutomaticScanningBrowseAnd =>
      '不触发全量扫描，直接在文件浏览里随点随播，喜欢再加入资料库';

  @override
  String sourcesSongsSelected(Object files) {
    return '已选 $files 首歌曲';
  }

  @override
  String get sourcesSourceConnectedOpenBrowseFiles =>
      '已连接音源，可在「浏览文件」中直接选歌播放或按需导入';

  @override
  String sourcesStartedScanningLocalMusicFolder(Object rescannedExisting) {
    return '已开始扫描 $rescannedExisting 个本机音乐目录';
  }

  @override
  String get sourcesStopScan => '停止扫描';

  @override
  String get sourcesThisFolderIsEmpty => '此目录为空';

  @override
  String get sourcesWaitingForAuthorization => '正在等待浏览器确认授权…';

  @override
  String get statsAlbumNotFoundInLibrary => '资料库里没有这张专辑';

  @override
  String get statsAllTime => '全部时间';

  @override
  String statsH(Object whole) {
    return '$whole 小时';
  }

  @override
  String statsHM(Object whole, Object minutes) {
    return '$whole 小时 $minutes 分';
  }

  @override
  String get statsListeningByHour => '一天中的收听时段';

  @override
  String get statsListeningStats => '听歌统计';

  @override
  String statsM(Object total) {
    return '$total 分钟';
  }

  @override
  String get statsMonthlyListening => '每月收听';

  @override
  String get statsNoListeningHistoryYet => '还没有听歌记录';

  @override
  String get statsPlayAFewTracksTo => '播放几首歌后，这里会显示听得最多的艺人、专辑和时段。';

  @override
  String get statsPlays => '播放次数';

  @override
  String statsPlays2(Object plays) {
    return '$plays 次';
  }

  @override
  String get statsTimeRange => '时间范围';

  @override
  String get statsTopAlbums => '最常听的专辑';

  @override
  String get statsTopArtists => '最常听的艺人';

  @override
  String get statsTopTracks => '最常听的曲目';

  @override
  String get statsTotalTime => '累计收听';

  @override
  String get statsTracks => '曲目';

  @override
  String statstext(Object y) {
    return '$y 年';
  }

  @override
  String syncHttpPushedPulledApplied(
    Object stamp,
    Object pushed,
    Object pulled,
    Object applied,
  ) {
    return '$stamp · HTTP 推送 $pushed / 拉取 $pulled / 应用 $applied';
  }

  @override
  String syncPushedPulledApplied(
    Object stamp,
    Object pushed,
    Object pulled,
    Object applied,
  ) {
    return '$stamp · 推送 $pushed / 拉取 $pulled / 应用 $applied';
  }

  @override
  String downloadsDownloadFailedDetail(Object detail) {
    return '下载失败：$detail';
  }

  @override
  String get downloadsNoMatchingDownloads => '没有匹配的下载';

  @override
  String get downloadsNothingInFilter => '这个分类暂时没有下载';

  @override
  String downloadsRemoveFailedDetail(Object detail) {
    return '删除下载失败：$detail';
  }

  @override
  String downloadsTotalOnly(Object size) {
    return '共 $size';
  }

  @override
  String downloadsTotalWithActive(Object size, int active) {
    return '共 $size · $active 首正在下载';
  }

  @override
  String enrichDoneSummary(Object summary) {
    return '补全完成：$summary';
  }

  @override
  String libraryCouldntSaveEditsNothingWritten(int count) {
    return '有 $count 首曲目保存标签修改失败，已停止写入';
  }

  @override
  String libraryCouldntSaveSongs(int count) {
    return '有 $count 首歌保存失败';
  }

  @override
  String libraryDuplicateGroupCount(int groups) {
    return '发现 $groups 组重复';
  }

  @override
  String get libraryFieldListSeparator => '、';

  @override
  String libraryFieldsWritten(Object fields) {
    return '写入字段：$fields';
  }

  @override
  String libraryScanCompleteWithFailed(
    Object checked,
    Object unreadable,
    int failed,
  ) {
    return '扫描完成：检查 $checked 个文件，$unreadable 个不可读；$failed 个音源打不开';
  }

  @override
  String librarySongCountShort(int count) {
    return '$count 首';
  }

  @override
  String libraryTracksInLibraryPeriod(int tracks) {
    return '资料库共 $tracks 首曲目。';
  }

  @override
  String get navPodcasts => '播客';

  @override
  String get nowPlayingArtistListSeparator => ' / ';

  @override
  String nowPlayingCoverArtFor(Object title) {
    return '$title 的封面';
  }

  @override
  String nowPlayingCoverArtForBy(Object title, Object artists) {
    return '$title — $artists 的封面';
  }

  @override
  String get nowPlayingSkipSilence => '跳静音';

  @override
  String nowPlayingTranslateToLang(Object lang, Object code) {
    return '译为 $lang ($code)';
  }

  @override
  String get playerAddedToQueue => '已加入播放队列';

  @override
  String playerAddedToQueueCount(int count) {
    return '已加入播放队列 $count 首';
  }

  @override
  String get playerDeletedTrack => '已删除的曲目';

  @override
  String get playerPlayingNext => '已设为下一首播放';

  @override
  String playerPlayingNextCount(int count) {
    return '已设为下一首播放 $count 首';
  }

  @override
  String playlistAddedTracksAlready(int already) {
    return '，$already 首已在歌单里';
  }

  @override
  String playlistAddedTracksBase(int added, Object name) {
    return '已添加 $added 首到「$name」';
  }

  @override
  String playlistAddedTracksFailed(int failed) {
    return '，$failed 首失败';
  }

  @override
  String playlistCopiedExport(Object format, int n) {
    return '已复制 $format 文本（$n 个条目）';
  }

  @override
  String playlistDetailReorderSubtitle(int n) {
    return '$n 首 · 可上下移动条目';
  }

  @override
  String playlistEntryCountMessage(Object name, int n) {
    return '「$name」共 $n 个条目。';
  }

  @override
  String playlistImportedSummary(int matched, int total) {
    return '已导入 $matched 首歌曲（共 $total 条）。';
  }

  @override
  String playlistImportedWithMissing(int matched, int missing, int total) {
    return '已导入 $matched 首歌曲，$missing 个路径未匹配（共 $total 条）。';
  }

  @override
  String playlistMediaServerCount(int n) {
    return '$n 个媒体服务器';
  }

  @override
  String playlistMoreSongs(int n) {
    return '还有 $n 首…';
  }

  @override
  String playlistPreviewMatches(int n) {
    return '预览：匹配 $n 首';
  }

  @override
  String playlistSmartMatched(int n) {
    return '智能歌单 · 已匹配 $n 首';
  }

  @override
  String playlistSmartMatchedCapped(int n) {
    return '智能歌单 · 已匹配 $n+ 首';
  }

  @override
  String playlistSongCount(int n) {
    return '$n 首歌曲';
  }

  @override
  String playlistSyncedFromServer(Object serverName, int count) {
    return '已从「$serverName」同步 $count 个歌单';
  }

  @override
  String playlistSyncedFromServers(int count) {
    return '已从服务器同步 $count 个歌单';
  }

  @override
  String playlistSyncedWithFailures(int count, int failedServers) {
    return '已同步 $count 个歌单，$failedServers 个服务器失败';
  }

  @override
  String pluginImportedRulesCount(int count) {
    return '已导入 $count 条社区规则';
  }

  @override
  String pluginInstalledCount(int count) {
    return '已安装 $count 个插件';
  }

  @override
  String podcastAlreadySubscribedCount(int count) {
    return '$count 个已订阅';
  }

  @override
  String podcastFailedCount(int count) {
    return '$count 个失败';
  }

  @override
  String podcastImportFailedCount(int count) {
    return '$count 个暂时读取失败';
  }

  @override
  String podcastNewEpisodesCount(int count) {
    return '新增 $count 集';
  }

  @override
  String podcastRefreshedCount(int count) {
    return '已刷新 $count 个节目';
  }

  @override
  String podcastSubscribedCount(int count) {
    return '新订阅 $count 个';
  }

  @override
  String get searchAppleDeveloperTokenHint =>
      '输入你自己的 Apple Music 开发者 token；过期后请更新。';

  @override
  String get searchResultsTitle => '搜索结果';

  @override
  String get searchSpotifyAccessTokenHint =>
      '使用你自己的 Spotify Web API access token。令牌过期后请更新。';

  @override
  String settingsConfidenceAutoApply(int percent) {
    return '可信度：$percent%（自动应用）';
  }

  @override
  String settingsConfidenceReviewQueue(int percent) {
    return '可信度：$percent%（进入待确认）';
  }

  @override
  String settingsDedupeMerged(int groups, int tracks) {
    return '已合并 $groups 组（$tracks 条冗余记录）';
  }

  @override
  String settingsDedupeMergedWithFp(int groups, int tracks, int fingerprinted) {
    return '已合并 $groups 组（$tracks 条冗余记录），计算 $fingerprinted 个音频指纹';
  }

  @override
  String settingsDlnaRunningOnPort(Object port) {
    return '运行中 · 端口 $port · 手机/局域网播放器可投屏到本机解码输出';
  }

  @override
  String settingsDownloadsSummary(int count, Object size) {
    return '$count 首 · $size';
  }

  @override
  String settingsDownloadsSummaryActive(int count, Object size, int active) {
    return '$count 首 · $size · $active 首下载中';
  }

  @override
  String settingsFileCount(int n) {
    return '$n 个文件';
  }

  @override
  String get settingsLangZhCn => '简体中文';

  @override
  String get settingsLangZhTw => '繁体中文';

  @override
  String settingsLocalServerRunningIdle(Object port, Object idleSecs) {
    return '运行中 · 127.0.0.1:$port · 已空闲 $idleSecs 秒';
  }

  @override
  String get settingsLocalServerStarted => '本地推理服务已启动';

  @override
  String settingsLocalServerStartedPort(Object port) {
    return '本地推理服务已启动（127.0.0.1:$port）';
  }

  @override
  String get settingsLowMemoryWarning =>
      '当前设备可用内存偏小。本地运行 Hy-MT3 1.8B 建议 4 GB 以上内存，低配设备建议改用远端 OpenAI 兼容接口或局域网 Ollama，避免内存不足。';

  @override
  String settingsLowMemoryWarningMb(Object ramMb) {
    return '当前设备可用内存偏小（$ramMb MB）。本地运行 Hy-MT3 1.8B 建议 4 GB 以上内存，低配设备建议改用远端 OpenAI 兼容接口或局域网 Ollama，避免内存不足。';
  }

  @override
  String settingsOfflineModelLanguagesRam(Object ramGb) {
    return '102 种语言 · 建议内存 ≥ $ramGb GB';
  }

  @override
  String get settingsScrobbleQueueEmpty => '队列为空';

  @override
  String settingsScrobbleQueued(int n) {
    return '待补报 $n 条';
  }

  @override
  String settingsSourcesCount(int n) {
    return '$n 个音源';
  }

  @override
  String settingsTrackCount(int n) {
    return '$n 首曲目';
  }

  @override
  String sourcesAudioFilesHere(int n) {
    return '这一层有 $n 个音乐文件';
  }

  @override
  String sourcesFoundDevices(int n) {
    return '发现 $n 台设备';
  }

  @override
  String get sourcesNoAudioFilesHere => '这一层没有音乐文件';

  @override
  String get statsUncategorized => '未分类';

  @override
  String get radioEyebrow => '电台';

  @override
  String get settingsScrobbleApiKey => 'API 密钥';

  @override
  String get settingsScrobbleApiSecret => 'API 密钥（Secret）';

  @override
  String get settingsScrobbleSessionKey => '会话密钥';

  @override
  String get settingsScrobbleUserToken => '用户令牌';

  @override
  String get nowPlayingShareLyricsCard => '分享歌词卡片';

  @override
  String get nowPlayingShareLyricsTitle => '分享歌词';

  @override
  String nowPlayingLyricsPosterPickLines(int max) {
    return '最多选择 $max 行';
  }

  @override
  String get nowPlayingLyricsPosterLines => '歌词';

  @override
  String nowPlayingLyricsPosterLimit(int max) {
    return '一张卡片最多 $max 行';
  }

  @override
  String get nowPlayingLyricsPosterStyle => '样式';

  @override
  String get nowPlayingLyricsPosterThemeAlbum => '专辑色';

  @override
  String get nowPlayingLyricsPosterThemeGlass => '磨砂';

  @override
  String get nowPlayingLyricsPosterThemeEditorial => '纸本';

  @override
  String get nowPlayingLyricsPosterThemeOled => '纯黑';

  @override
  String get nowPlayingLyricsPosterSquare => '方形';

  @override
  String get nowPlayingLyricsPosterStory => '竖版';

  @override
  String get nowPlayingLyricsPosterTranslation => '附带翻译';

  @override
  String get nowPlayingLyricsPosterSaveImage => '保存图片';

  @override
  String get nowPlayingLyricsPosterCopyText => '复制文字';

  @override
  String get nowPlayingLyricsPosterSaved => '图片已保存';

  @override
  String get nowPlayingLyricsPosterSaveFailed => '图片保存失败';

  @override
  String get nowPlayingLyricsPosterCopied => '已复制引文';

  @override
  String get nowPlayingLyricsPosterPreview => '歌词卡片预览';

  @override
  String get playerQueueUpNext => '接下来';

  @override
  String get playerQueueHistory => '历史';

  @override
  String get playerQueueHistoryEmpty => '还没有播放过歌曲';

  @override
  String get playerQueueHistoryEmptyDetail => '播放过的歌曲会出现在这里。';

  @override
  String get playerQueueHistoryFailed => '播放历史加载失败';

  @override
  String get playerQueueHistoryActions => '歌曲操作';

  @override
  String get folderPlayWithSubfolders => '播放（含子文件夹）';

  @override
  String get folderPlayFolderOnly => '仅播放当前文件夹';

  @override
  String get folderPlayNextWithSubfolders => '下一首播放（含子文件夹）';

  @override
  String get folderAddToQueue => '将文件夹加入队列';

  @override
  String get folderAddWithSubfoldersToQueue => '将文件夹及子文件夹加入队列';

  @override
  String folderAddedTracksToQueue(int count) {
    return '已将 $count 首歌曲加入队列';
  }

  @override
  String folderPlayingTracksNext(int count) {
    return '接下来将播放 $count 首歌曲';
  }

  @override
  String get folderNoTracksInSubtree => '此文件夹及子文件夹中没有歌曲';

  @override
  String get playerAutoplay => '自动续播';

  @override
  String get playerAutoplaySubtitle => '队列播放结束时自动推荐并加入相似歌曲';

  @override
  String get playerAutoplayEnabled => '已开启自动续播';

  @override
  String get playerAutoplayDisabled => '已关闭自动续播';

  @override
  String get nowPlayingSingMode => '伴奏跟唱';

  @override
  String get nowPlayingVocalReduction => '人声消减';

  @override
  String get nowPlayingVocalLevel => '人声音量';

  @override
  String get nowPlayingReduceVocals => '减弱人声';

  @override
  String get nowPlayingVocalOff => '关闭';

  @override
  String get nowPlayingVocalMax => '最大';

  @override
  String get nowPlayingVocalExclusiveBypassHint => '独占比特完美模式下自动旁路，不经过 DSP 处理';

  @override
  String get signalPathAndCreditsTitle => '信号路径与创作信息';

  @override
  String get signalPathTab => '信号路径';

  @override
  String get signalPathCreditsTab => '创作信息';

  @override
  String get signalPathBitPerfect => '比特完美';

  @override
  String get signalPathLossless => '无损';

  @override
  String get signalPathResampled => '重采样';

  @override
  String get signalPathSource => '音源';

  @override
  String get signalPathDecoder => '解码器';

  @override
  String get signalPathDspProcessing => 'DSP 处理';

  @override
  String get signalPathOutput => '输出';

  @override
  String get signalPathExclusive => '独占';

  @override
  String get signalPathShared => '共享';

  @override
  String get signalPathDop => 'DoP';

  @override
  String get signalPathActive => '已启用';

  @override
  String get signalPathBypassed => '已旁路';

  @override
  String get signalPathReplayGain => '响度均衡 (ReplayGain)';

  @override
  String get signalPathIdle => '当前未在播放';

  @override
  String get signalPathLimiter => '真峰值限幅器';

  @override
  String get signalPathCrossfeed => '耳机交叉馈送';

  @override
  String get signalPathGraphicEq => '10 段均衡器';

  @override
  String signalPathParametricEq(int count) {
    return '参数均衡器（$count 段）';
  }

  @override
  String get signalPathBalance => '声道平衡';

  @override
  String get signalPathTempoPitch => '倍速与变调';

  @override
  String get signalPathSkipSilence => '跳过静音';

  @override
  String get signalPathSystemDefaultDevice => '跟随系统默认';

  @override
  String get creditsComposer => '作曲';

  @override
  String get creditsWork => '作品';

  @override
  String get creditsMovement => '乐章';

  @override
  String get creditsAlbumArtist => '专辑艺人';

  @override
  String get creditsYear => '年份';

  @override
  String get creditsGenre => '流派';

  @override
  String get creditsPlayCount => '播放次数';

  @override
  String get creditsFilePath => '文件路径';

  @override
  String get creditsCopyPath => '复制路径';

  @override
  String get creditsPathCopied => '路径已复制';

  @override
  String get settingsRememberLastView => '启动时恢复上次页面';

  @override
  String get settingsRememberLastViewHint => '重新打开应用时自动回到上次浏览的页面和文件夹';

  @override
  String get paneResizeSidebarHint => '调整导航侧栏宽度（双击重置）';

  @override
  String get paneResizeFolderTreeHint => '调整文件夹树宽度（双击重置）';

  @override
  String get paneResizeContextPanelHint => '调整右侧面板宽度（双击重置）';

  @override
  String folderExpandAction(String name) {
    return '展开 $name';
  }

  @override
  String folderCollapseAction(String name) {
    return '收起 $name';
  }

  @override
  String nowPlayingSeekToLyricLine(String timestamp) {
    return '跳转到 $timestamp';
  }

  @override
  String get nowPlayingLyricsTimingOffset => '歌词时间偏移';

  @override
  String get homeRecentlyAddedAlbums => '最近添加专辑';

  @override
  String get homeRecentlyAddedSongs => '最近添加歌曲';

  @override
  String get homeQuickDownloaded => '已下载';

  @override
  String get librarySelectAll => '全选';

  @override
  String get libraryDeselectAll => '取消全选';

  @override
  String libraryBatchSelectCapped(int count) {
    return '已选中前 $count 首歌曲（达到单次批量上限）';
  }

  @override
  String libraryBatchFavorited(int count) {
    return '已将 $count 首歌曲加入喜欢';
  }

  @override
  String libraryBatchUnfavorited(int count) {
    return '已将 $count 首歌曲移出喜欢';
  }

  @override
  String libraryBatchQueuedDownloads(int count) {
    return '已将 $count 首歌曲加入离线下载队列';
  }

  @override
  String get libraryBatchAlreadyDownloaded => '所选歌曲均已离线可用';

  @override
  String get settingsAutoSkipUnplayable => '自动跳过无法播放的歌曲';

  @override
  String get settingsAutoSkipUnplayableHint => '曲目缺失或无法打开时自动跳到下一首可播放歌曲，避免队列中断';

  @override
  String playerSkippedUnplayableTrack(Object title) {
    return '已自动跳过无法播放的歌曲：$title';
  }

  @override
  String get playerSkippedUnplayableTrackGeneric => '已自动跳过无法播放的歌曲';

  @override
  String get eqCategoryStyles => '风格预设';

  @override
  String get eqCategoryHeadphones => '耳机型号';

  @override
  String get eqPresetFlat => '平直';

  @override
  String get eqPresetPop => '流行';

  @override
  String get eqPresetRock => '摇滚';

  @override
  String get eqPresetJazz => '爵士';

  @override
  String get eqPresetElectronic => '电子';

  @override
  String get eqPresetVocal => '人声';

  @override
  String get eqPresetBassBoost => '低音增强';

  @override
  String get eqPresetClassical => '古典';

  @override
  String get eqPresetAcoustic => '原声';

  @override
  String get eqPresetLateNight => '深夜柔声';

  @override
  String get eqStylePopDesc => '饱满中低频与明亮人声细节，适合流行与现代制作';

  @override
  String get eqStyleRockDesc => '强化鼓点冲击力与吉他临场感，适当收敛中频拥挤';

  @override
  String get eqStyleJazzDesc => '温暖低音提琴厚度与顺滑铜管高频，兼顾器乐分离度';

  @override
  String get eqStyleElectronicDesc => '深沉次低频下潜与清脆合成器泛音，适合电音与舞曲';

  @override
  String get eqStyleVocalDesc => '突出人声质感与咬字清晰度，轻度收敛低频轰鸣与齿音';

  @override
  String get eqStyleBassBoostDesc => '强劲低频与次低频增益，同时保持中频人声不浑浊';

  @override
  String get eqStyleClassicalDesc => '开阔声场与自然弦乐空气感，保留大动态层次';

  @override
  String get eqStyleAcousticDesc => '温润箱体共鸣与自然拨弦瞬态，适合民谣与不插电现场';

  @override
  String get eqStyleLateNightDesc => '低音量等响补偿并柔化中高频刺激，适合夜间轻声聆听';

  @override
  String get librarySortReleaseYear => '发行年份';

  @override
  String get librarySortFileModified => '文件修改日期';

  @override
  String get historyRemoveFromHistory => '从播放历史移除';

  @override
  String get historyRemovedTrack => '已从播放历史移除';

  @override
  String get historyClearAll => '清空播放历史';

  @override
  String get historyClearAllConfirm => '确定要清空全部播放历史吗？收藏、评分和歌单不会受到影响。';

  @override
  String get historyCleared => '已清空播放历史';

  @override
  String get settingsListDensity => '列表密度';

  @override
  String get settingsListDensityHint => '调整曲目与播放队列的行间距，不缩小字体大小';

  @override
  String get settingsListDensityComfortable => '舒适';

  @override
  String get settingsListDensityCompact => '紧凑';

  @override
  String get localFileShowInExplorer => '在文件资源管理器中显示';

  @override
  String get localFileRevealInFinder => '在访达中显示';

  @override
  String get localFileShowInFileManager => '在文件管理器中显示';

  @override
  String get localFileShowFolderInExplorer => '在文件资源管理器中显示文件夹';

  @override
  String get localFileRevealFolderInFinder => '在访达中显示文件夹';

  @override
  String get localFileShowFolderInFileManager => '在文件管理器中显示文件夹';

  @override
  String get localFileLocateInLibraryFolder => '在资料库文件夹中定位';

  @override
  String get localFileDeleteFromDisk => '从磁盘删除文件…';

  @override
  String get localFileBatchDelete => '删除本地文件…';

  @override
  String get localFileMissingOnDisk => '磁盘上找不到该文件';

  @override
  String get localFileRevealFailed => '无法打开文件管理器';

  @override
  String get localFileFolderNotFound => '在资料库中找不到该曲目所在文件夹';

  @override
  String get localFileNotLocal => '仅支持从磁盘删除本地文件';

  @override
  String get localFileDeleteBlockedTitle => '无法删除此文件';

  @override
  String get localFileDeleteBlockedCue => '此曲目来自 CUE 整轨镜像，删除它会破坏整张专辑文件及其他曲目。';

  @override
  String localFileDeleteBlockedShared(int count) {
    return '此音频文件被 $count 首曲目共用，为防止误删已阻止删除。';
  }

  @override
  String get localFileDeleteBlockedGeneric => '当前无法安全删除此文件。';

  @override
  String get localFileDeleteTitle => '删除本地文件？';

  @override
  String localFileDeleteOtherSourcesNote(int count) {
    return '仅删除此本地文件副本，资料库中仍保留另外 $count 个音源。';
  }

  @override
  String get localFileDeleteNowPlayingNote => '此曲目正在播放，删除后将切到下一首或停止播放。';

  @override
  String get localFileMoveToTrash => '移至回收站';

  @override
  String get localFileMoveToRecycleBin => '移至回收站';

  @override
  String get localFileTrashHint => '稍后可从系统回收站恢复该文件。';

  @override
  String get localFileRecycleBinHint => '稍后可从回收站恢复该文件。';

  @override
  String get localFilePermanentDeleteWarning => '这将从磁盘永久删除该文件，且无法撤销。';

  @override
  String get localFileConfirmTrash => '移至回收站';

  @override
  String get localFileConfirmRecycleBin => '移至回收站';

  @override
  String get localFileConfirmDeletePermanently => '永久删除';

  @override
  String localFileTrashed(String title) {
    return '已将“$title”移至回收站';
  }

  @override
  String localFileRecycled(String title) {
    return '已将“$title”移至回收站';
  }

  @override
  String localFileDeleted(String title) {
    return '已从磁盘删除“$title”';
  }

  @override
  String localFileDeleteFailed(String error) {
    return '删除文件失败：$error';
  }

  @override
  String localFileInspectFailed(String error) {
    return '无法读取本地文件信息：$error';
  }

  @override
  String get localFileBatchDeleteTitle => '删除本地文件？';

  @override
  String localFileBatchDeleteSummary(int count, String size) {
    return '将删除 $count 个本地文件（共 $size）。';
  }

  @override
  String localFileBatchDeleteSkipped(int count) {
    return '将跳过 $count 个项目（CUE、共用文件、非本地或缺失）。';
  }

  @override
  String get localFileBatchDeleteNone => '所选项目中没有可安全删除的本地文件。';

  @override
  String get localFileBatchDeleting => '正在删除本地文件…';

  @override
  String localFileBatchTrashedResult(int deleted, int skipped) {
    return '已将 $deleted 个文件移至回收站，跳过 $skipped 个。';
  }

  @override
  String localFileBatchRecycledResult(int deleted, int skipped) {
    return '已将 $deleted 个文件移至回收站，跳过 $skipped 个。';
  }

  @override
  String localFileBatchDeletedResult(int deleted, int skipped) {
    return '已从磁盘永久删除 $deleted 个文件，跳过 $skipped 个。';
  }

  @override
  String get localFileRescanSource => '重新扫描音源';

  @override
  String localFileRescanStarted(String name) {
    return '已开始重新扫描“$name”';
  }

  @override
  String localFileRescanFailed(String error) {
    return '重新扫描音源失败：$error';
  }

  @override
  String get cmdPaletteShowCurrentTrackInFileManager => '在文件管理器中显示当前曲目';

  @override
  String get cmdPaletteLocateCurrentTrackInFolder => '在资料库文件夹中定位当前曲目';

  @override
  String get settingsFontScale => '字体大小';

  @override
  String get settingsFontScaleHint => '在系统字号基础上按 70% 至 200% 缩放界面文字';

  @override
  String get settingsFontScaleReset => '重置 100%';

  @override
  String get settingsFontScalePreviewTitle => '海面上的月光';

  @override
  String get settingsFontScalePreviewSubtitle => '月兔 · 夜航精选';

  @override
  String get sourcesSyncTooltip => '跨设备同步喜欢、歌单与播放记录（刷新音乐文件请使用「重新扫描」）';

  @override
  String get sourcesNotFound => '该音源已不存在';

  @override
  String syncReportReadOnlyPulled(int pulled, int applied) {
    return '只读共享（已跳过上传）：拉取 $pulled 条 · 应用 $applied 项变更';
  }

  @override
  String syncReportReadOnlyPulledPending(int pulled, int applied, int pending) {
    return '只读共享（已跳过上传，本机 $pending 条待同步）：拉取 $pulled 条 · 应用 $applied 项变更';
  }

  @override
  String syncReportReadOnlyNoRemoteLogs(int pending) {
    return '只读共享：无法上传（本机 $pending 条待同步）· 共享目录中暂无其他设备的同步日志';
  }

  @override
  String get syncReportReadOnlyNoRemoteLogsClean =>
      '只读共享：已跳过上传 · 共享目录中暂无其他设备的同步日志';

  @override
  String syncReportReadOnlyUpToDate(int pending) {
    return '只读共享：已跳过上传（本机 $pending 条待同步）· 已是最新';
  }

  @override
  String get syncReportReadOnlyUpToDateClean => '只读共享：已跳过上传 · 已是最新';

  @override
  String get syncReportNoRemoteLogs => '此共享中暂无其他设备的同步日志（刷新音乐文件请点击「重新扫描」）';

  @override
  String get syncReportUpToDate => '已是最新（无新变更）';

  @override
  String get queueStashSectionTitle => '暂存队列';

  @override
  String get queueStashSheetTitle => '队列暂存';

  @override
  String get queueStashManage => '管理';

  @override
  String get queueStashSaveCurrent => '暂存当前队列';

  @override
  String get queueStashSaveAction => '保存';

  @override
  String queueStashUpdateActive(String name) {
    return '更新「$name」';
  }

  @override
  String get queueStashSaveAsNew => '另存为新暂存';

  @override
  String get queueStashNewEmptyQueue => '新建空白队列';

  @override
  String get queueStashNewQueueConfirmBody => '当前队列尚未保存。你可以先将其暂存，或直接清空开始新队列。';

  @override
  String get queueStashSaveAndStartNew => '保存并新建';

  @override
  String get queueStashDiscardAndStartNew => '直接新建';

  @override
  String queueStashUnsavedCount(int count) {
    return '未保存队列 · $count 个暂存';
  }

  @override
  String get queueStashUnsaved => '未保存队列';

  @override
  String get queueStashActiveBadge => '当前';

  @override
  String get queueStashResume => '继续播放';

  @override
  String get queueStashLoadPaused => '暂停载入';

  @override
  String get queueStashOverwriteWithCurrent => '用当前队列覆盖';

  @override
  String get queueStashOverwriteConfirmTitle => '覆盖此暂存？';

  @override
  String queueStashOverwriteConfirmBody(String name) {
    return '用当前播放队列与播放进度替换「$name」？';
  }

  @override
  String get queueStashRename => '重命名';

  @override
  String get queueStashRenameTitle => '重命名队列暂存';

  @override
  String get queueStashDeleteConfirmTitle => '删除队列暂存？';

  @override
  String queueStashDeleteConfirmBody(String name) {
    return '删除「$name」？曲库文件与当前播放不会受到影响。';
  }

  @override
  String get queueStashNameLabel => '暂存名称';

  @override
  String get queueStashNameEmpty => '请输入名称';

  @override
  String get queueStashEmptyTitle => '暂无暂存队列';

  @override
  String get queueStashEmptyDetail => '保存当前播放队列，记住曲目顺序、随机/循环状态与播放进度，随时一键接续收听。';

  @override
  String queueStashSwitched(String name) {
    return '已切换至「$name」';
  }

  @override
  String queueStashLoadedPaused(String name) {
    return '已载入「$name」（暂停）';
  }

  @override
  String queueStashDroppedMissing(int count) {
    return '已跳过 $count 首失效曲目';
  }

  @override
  String get queueStashSavePrevious => '保存原队列';

  @override
  String get queueStashPreviousDefaultName => '上一个队列';

  @override
  String get queueStashDefaultPrefix => '队列';

  @override
  String queueStashSaved(String name) {
    return '已保存队列暂存「$name」';
  }

  @override
  String queueStashUpdated(String name) {
    return '已更新队列暂存「$name」';
  }

  @override
  String queueStashSavedPrevious(String name) {
    return '已将原队列保存为「$name」';
  }

  @override
  String get queueStashStartedNew => '已开启空白队列';

  @override
  String queueStashSavedAndStartedNew(String name) {
    return '已暂存「$name」并开启新队列';
  }

  @override
  String queueStashDeleted(String name) {
    return '已删除队列暂存「$name」';
  }

  @override
  String queueStashRenamed(String name) {
    return '已重命名为「$name」';
  }

  @override
  String queueStashActionFailed(String error) {
    return '队列暂存操作失败：$error';
  }

  @override
  String get queueStashBarTooltip => '切换或管理队列暂存';

  @override
  String get queueStashQuickSaveTooltip => '暂存当前队列';

  @override
  String get queueStashMoreActions => '暂存操作';

  @override
  String get queueStashCurrentQueueEmpty => '当前队列为空';

  @override
  String get queueStashUnsupportedTracks => '临时文件或外部投屏曲目无法保存为队列暂存';

  @override
  String get queueStashErrNotFound => '未找到该队列暂存';

  @override
  String get queueStashErrNoPreviousQueue => '没有可补存的上一个临时队列';

  @override
  String get queueStashErrAllTracksRemoved => '该队列暂存中的曲目已全部从资料库移除，无法恢复';

  @override
  String get queueStashErrSpatialMemberActive => '请先退出空间声场后再切换队列';

  @override
  String queueStashErrLimitReached(int limit) {
    return '已达到队列暂存上限（最多 $limit 条），请先清理旧暂存';
  }

  @override
  String queueStashErrNameTooLong(int max) {
    return '队列暂存名称不能超过 $max 个字符';
  }

  @override
  String get sourcesAuthApiKey => 'API 密钥';

  @override
  String get sourcesAuthUsernamePassword => '用户名与密码';

  @override
  String get sourcesPasswordLoginNotice => '仅登录一次换取访问令牌，应用不会保存你的密码。';
}

/// The translations for Chinese, as used in Taiwan (`zh_TW`).
class AppLocalizationsZhTw extends AppLocalizationsZh {
  AppLocalizationsZhTw() : super('zh_TW');

  @override
  String get appTitle => 'Lekis Music';

  @override
  String get navHome => '首頁';

  @override
  String get navLibrary => '媒體庫';

  @override
  String get navPlaylists => '播放清單';

  @override
  String get navSearch => '搜尋';

  @override
  String get navSources => '來源';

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
  String get settingsWriteSharedIndex => '寫入共用掃描索引';

  @override
  String get settingsWriteEnrichSidecars => '補全結果寫入音樂來源資料夾';

  @override
  String get settingsSidecarBackfillNow => '立即寫回已有補全結果';

  @override
  String get desktopLyricsTitle => '桌面歌詞';

  @override
  String get desktopLyricsToggleTooltip => '桌面歌詞';

  @override
  String get desktopLyricsShow => '顯示桌面歌詞';

  @override
  String get desktopLyricsMenuBarShow => '顯示選單列歌詞';

  @override
  String get desktopLyricsMenuBarHint => '在 macOS 選單列顯示目前一句，點選可控制播放；可與桌面歌詞同時開啟';

  @override
  String get desktopLyricsShowHint => '使用獨立歌詞面板，可與選單列歌詞同時開啟';

  @override
  String get desktopLyricsLocked => '鎖定視窗（滑鼠穿透）';

  @override
  String get desktopLyricsLockedHint => '鎖定後點選會穿透到下層視窗，把滑鼠移到鎖圖示上可隨時解鎖';

  @override
  String get desktopLyricsTwoLine => '雙行顯示';

  @override
  String get desktopLyricsTwoLineHint => '同時顯示翻譯或下一句歌詞';

  @override
  String get desktopLyricsFontSize => '字體大小';

  @override
  String get desktopLyricsOpacity => '不透明度';

  @override
  String get syncTitle => '多裝置同步';

  @override
  String get syncHint => '透過 NAS 或共用資料夾同步最愛、播放清單與聽歌紀錄';

  @override
  String get syncSectionChannel => '同步目錄';

  @override
  String get syncChannelHint =>
      '選擇一個所有裝置都能存取的檔案系統音樂來源（如 NAS 的 SMB / WebDAV 共用）。月兔音樂會在其 .lekis/sync/ 目錄下寫入增量操作日誌，不需要伺服器或帳號。';

  @override
  String get syncSourceLabel => '用於同步的音樂來源';

  @override
  String get syncSourceNone => '未啟用同步';

  @override
  String get syncNoFilesystemSources =>
      '還沒有可用的檔案系統音樂來源（本機資料夾 / SMB / WebDAV / NFS / SFTP）。';

  @override
  String get syncAddSourceHint => '先在「音樂來源」頁新增 NAS 共用目錄，再回來這裡選擇';

  @override
  String get syncSectionStatus => '同步狀態';

  @override
  String get syncSyncNow => '立即同步';

  @override
  String get syncSyncing => '正在同步…';

  @override
  String get syncIdle => '已就緒';

  @override
  String get syncUnavailable => '上次同步失敗或共用目錄不可達';

  @override
  String get syncAutoOnLaunch => '啟動時自動同步';

  @override
  String get syncAutoOnLaunchHint => '開啟月兔音樂時自動與所選目錄同步一次';

  @override
  String get syncNeverSynced => '尚未同步過';

  @override
  String get syncWhatIsSyncedTitle => '同步內容';

  @override
  String get syncWhatIsSyncedBody =>
      '最愛、1–5 星評分、播放清單與排序、播放次數、歌詞偏移量與自訂標籤；音訊檔案與本機設定不同步。';

  @override
  String syncReport(int pushed, int pulled, int applied) {
    return '推送 $pushed 條 · 拉取 $pulled 條 · 套用 $applied 項變更';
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
    return '將套用全部 $n 條自動找到的封面、歌詞和標籤。之後仍可以在曲目資訊裡手動改回。';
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
  String get enrichEmptyBody => '月兔音樂自動找到的封面、歌詞和標籤，把握不大時會放在這裡等你確認。';

  @override
  String get enrichLoadFailed => '讀取待確認清單失敗';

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
  String get enrichCurrent => '目前';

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
  String get enrichTagGenres => '曲風';

  @override
  String get enrichListSeparator => '、';

  @override
  String get radioTitle => '網路電台';

  @override
  String get radioIntro => '來自 Radio Browser 的公共電台。收藏後會儲存在本機，也可以新增自己的串流網址。';

  @override
  String get radioTabPopular => '熱門';

  @override
  String get radioTabFavorites => '收藏';

  @override
  String get radioTabCustom => '自訂';

  @override
  String get radioTabRecent => '最近';

  @override
  String get radioSearchHint => '搜尋電台名稱，例如 Jazz、新聞、BBC';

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
  String get radioNoMatch => '沒有匹配的電台';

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
  String get radioTag => '標籤 / 曲風';

  @override
  String get radioFilterFailed => '篩選選項載入失敗，已顯示常用清單';

  @override
  String get radioPopularEmpty => '沒有找到電台';

  @override
  String get radioPopularEmptyBody => '換一個關鍵詞，或者放寬國家 / 語言 / 標籤篩選。';

  @override
  String get radioFavoritesEmpty => '還沒有收藏電台';

  @override
  String get radioFavoritesEmptyBody => '在熱門清單裡點小心心，收藏的電台會出現在這裡。';

  @override
  String get radioCustomEmpty => '還沒有自訂電台';

  @override
  String get radioCustomEmptyBody =>
      '新增一個 http/https 串流網址，或者直接貼上 M3U / PLS 播放清單。';

  @override
  String get radioRecentEmpty => '還沒有播放過電台';

  @override
  String get radioRecentEmptyBody => '點一個電台開始收聽，最近播放會保留在這裡。';

  @override
  String get radioLoadFailed => '電台載入失敗';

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
  String get radioDeleteCustom => '刪除自訂電台';

  @override
  String get radioDeleteTitle => '刪除這個自訂電台？';

  @override
  String radioDeleteBody(String name) {
    return '「$name」會從本機刪除，收藏記錄也會一起移除。';
  }

  @override
  String get radioDelete => '刪除';

  @override
  String get radioCancel => '取消';

  @override
  String get radioAddCustom => '新增自訂電台';

  @override
  String get radioAddCustomShort => '新增電台';

  @override
  String get radioFieldName => '名稱';

  @override
  String get radioFieldNameHint => '例如：我的爵士電台';

  @override
  String get radioFieldAddress => '串流網址 / M3U / PLS';

  @override
  String get radioFieldAddressHint =>
      'http:// 或 https:// 開頭。也可以貼上 M3U/PLS 文字，自動取第一條串流網址。';

  @override
  String get radioFieldHomepage => '主頁（可選）';

  @override
  String get radioParseAndSave => '解析並儲存';

  @override
  String get radioSaving => '正在儲存…';

  @override
  String get radioAddressRequired => '請貼上串流網址或 M3U/PLS 內容';

  @override
  String get radioAdded => '已新增自訂電台';

  @override
  String get radioDeleted => '已刪除自訂電台';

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
  String get radioNetworkHint => '公共 API 可能被網路環境攔截；會自動輪換 Radio Browser 鏡像。';

  @override
  String get pluginTitle => '外掛';

  @override
  String get pluginManageTitle => '本機外掛';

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
  String get pluginSourceUrlLabel => '外掛目錄 HTTPS 網址';

  @override
  String get pluginSourceUrlHint => 'https://example.com/catalog.json';

  @override
  String get pluginSourceInvalid => '外掛源網址無效，或已經新增過了';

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
      '安裝音樂來源外掛後，可在「搜尋」中選擇對應音樂來源。也可以使用外掛作者提供的 ZIP 安裝檔或 HTTPS 下載連結。';

  @override
  String get pluginInstallHint => '外掛包根目錄需要有 plugin.json，也可以放在唯一的頂層資料夾裡';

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
  String get pluginLoadFailed => '讀取外掛清單失敗';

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
    return '將刪除「$name」及其外掛資料，此操作不可復原。';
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
  String get pluginDetails => '詳細資訊與設定';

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
  String get pluginPermissions => '權限';

  @override
  String get pluginNoPermissions => '無額外權限';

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
  String get pluginPluginDir => '本機外掛資料夾';

  @override
  String get pluginPluginDirHint => '把外掛資料夾或 .zip 放到這裡也可以在下次啟動時被掃描到';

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
  String get podcastTitle => 'Podcast';

  @override
  String get podcastEyebrow => 'Podcast';

  @override
  String get podcastTabSubscriptions => '訂閱';

  @override
  String get podcastTabDiscover => '發現';

  @override
  String get podcastSearchHint => '搜尋 Podcast，或貼上 RSS 連結';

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
  String get podcastAddByUrl => '透過 RSS 網址新增';

  @override
  String get podcastAddByUrlBody => '支援 RSS / Atom 網址與 feed:// 連結。';

  @override
  String get podcastAdd => '新增';

  @override
  String get podcastCancel => '取消';

  @override
  String get podcastImportOpml => '匯入 OPML';

  @override
  String get podcastExportOpml => '匯出 OPML';

  @override
  String get podcastRadio => '網路電台';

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
  String get podcastSubscriptionsEmpty => '還沒有訂閱 Podcast';

  @override
  String get podcastSubscriptionsEmptyBody =>
      '去「發現」看看排行榜，或者搜尋、貼上 RSS 網址新增節目。也可以匯入其他 Podcast 應用程式匯出的 OPML。';

  @override
  String get podcastGoDiscover => '去發現';

  @override
  String get podcastSearchEmpty => '沒有找到節目';

  @override
  String get podcastSearchEmptyBody => '換一個關鍵詞試試，或直接貼上節目的 RSS 網址。';

  @override
  String get podcastChartEmpty => '這個地區暫時沒有排行榜資料';

  @override
  String get podcastEpisodesEmpty => '這個節目還沒有可播放的單集';

  @override
  String get podcastLoadFailed => 'Podcast 載入失敗';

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
  String get podcastRegionTw => '台灣地區';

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
  String get connectThisDevice => '這台裝置';

  @override
  String get connectListening => '正在監聽，區域網路裡的裝置可以連過來';

  @override
  String get connectNotListening => '沒有在監聽';

  @override
  String get connectPortLabel => '埠';

  @override
  String get connectRenamed => '改個名字';

  @override
  String get connectRenameTitle => '這台裝置叫什麼';

  @override
  String get connectRenameHint => '別的裝置上會顯示這個名字';

  @override
  String get connectAllowControl => '允許其他裝置控制這台裝置';

  @override
  String get connectAllowControlHint => '關掉後會停止廣播，並斷開已經連上的裝置';

  @override
  String get connectControlledBy => '正在被控制';

  @override
  String get connectIncomingPairing => '配對請求';

  @override
  String get connectIncomingPairingBody => '在下面這台裝置上輸入這個配對碼：';

  @override
  String get connectPairingCode => '配對碼';

  @override
  String get connectClose => '關閉';

  @override
  String get connectPaired => '已配對';

  @override
  String get connectNearby => '區域網路裡的裝置';

  @override
  String get connectNearbyHint => '兩台裝置都要開啟月兔音樂，並且連同一個網路';

  @override
  String get connectNoDevices => '還沒發現裝置。可以先在另一台裝置上開啟月兔音樂，或者按位址新增。';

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
  String get connectPlayHere => '在這台裝置上播放';

  @override
  String get connectRemote => '遙控';

  @override
  String get connectAddByAddress => '按位址新增';

  @override
  String get connectAddByAddressHint => '組播被路由器擋住時，用手動填 IP 和埠';

  @override
  String get connectHost => '位址';

  @override
  String get connectHostHint => '例如 192.168.1.20';

  @override
  String get connectPort => '埠';

  @override
  String get connectAdd => '新增';

  @override
  String get connectCancel => '取消';

  @override
  String get connectPairTitle => '在這台裝置上配對';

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
      '連不上這台裝置：請在它上面開啟月兔音樂（手機要在前景或正在播放），並確認兩台裝置在同一個網路';

  @override
  String get connectTransferTitle => '在這台裝置上播放';

  @override
  String get connectTransferBody => '把目前的佇列和進度交給它，本機暫停。';

  @override
  String get connectNothingPlaying => '現在沒有在播放的歌';

  @override
  String get connectTransferDone => '已經在另一台裝置上播放';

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
  String get connectPickerTitle => '在哪台裝置上播放';

  @override
  String get connectPickerHint => '點一台裝置，把現在的播放交給它；點右邊的遙控按鈕只控制它，不轉移。';

  @override
  String get connectPickerEmpty =>
      '區域網路裡還沒發現別的月兔音樂。在另一台裝置上開啟月兔音樂（同一個網路），它就會出現在這裡。';

  @override
  String get connectThisDeviceNow => '正在這台裝置上播放';

  @override
  String get connectBackToThisDevice => '回到這台裝置';

  @override
  String get connectControlOnly => '遙控';

  @override
  String get connectNotPaired => '未配對';

  @override
  String get connectPlayingOn => '正在播放於';

  @override
  String get connectNothingOnRemote => '那台裝置現在沒有在播放';

  @override
  String get connectUpNext => '接下來';

  @override
  String get connectVolume => '音量';

  @override
  String get connectStopControlling => '停止遙控';

  @override
  String get connectRemoteOffline => '和那台裝置的連線斷開了';

  @override
  String connectPlayingOnDevice(String name) {
    return '正在 $name 上播放';
  }

  @override
  String get connectCastSectionTitle => 'Chromecast / DLNA 喇叭';

  @override
  String get connectCastRefresh => '重新掃描投放裝置';

  @override
  String get connectCastScanning => '正在搜尋區域網路內的 Chromecast 與 DLNA 裝置…';

  @override
  String get connectCastEmpty =>
      '未發現 Chromecast 或 DLNA 喇叭/擴大機，請確認在同一區域網路內並點右上角重新整理。';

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
      'Beta 測試功能：區域網路多裝置同步仍在持續最佳化，若略有回聲可用下方延遲滑桿微調。';

  @override
  String get connectSpatialSubtitle => '把多台裝置組合成左右聲道、2.1 或空間環繞喇叭陣';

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
    return '空間聲場執行中 · $count 台裝置';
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
    return '啟動聲場（$count 台裝置）';
  }

  @override
  String get connectSpatialApply => '套用更改';

  @override
  String get connectSpatialLocate => '定位音';

  @override
  String get connectSpatialSyncClick => '同步校準音';

  @override
  String get connectSpatialSyncClickHint => '已向全部裝置傳送同步節拍音，若聽到重音可微調下方延遲滑桿';

  @override
  String get connectSpatialGain => '聲道音量';

  @override
  String get connectSpatialDelay => '延遲校準';

  @override
  String get connectSpatialDevicesHeader => '參與裝置與聲道微調';

  @override
  String get connectSpatialEmptyHint => '在另一台裝置上開啟同一區域網路下的月兔音樂，即可勾選組建立體聲或空間環繞';

  @override
  String get connectSpatialNeedDevices => '請至少勾選一台裝置參與聲場';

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
    return '「$name」和它的規則會被刪除，曲目檔案不受影響。';
  }

  @override
  String playlistDeleteBody(String name) {
    return '「$name」會被刪除，曲目檔案不受影響。';
  }

  @override
  String playlistActionFailed(String e) {
    return '操作失敗：$e';
  }

  @override
  String playlistDeleted(String name) {
    return '已刪除「$name」';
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
    return '把「$name」的 $count 首曲目追加到目前播放清單末尾。';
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
  String get playlistCopyTrackList => '複製曲目清單';

  @override
  String playlistCopiedTrackList(int n) {
    return '已複製曲目清單（$n 首）';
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
  String get playlistRemoveSelected => '移除選取';

  @override
  String playlistRemoveSelectedTitle(int count) {
    return '移除選取的 $count 首？';
  }

  @override
  String playlistRemoveSelectedBody(int count) {
    return '將從播放清單移除 $count 個條目，曲目檔案不受影響。';
  }

  @override
  String get playlistSelectionExpired => '選取的條目已經變化，請重新選擇';

  @override
  String get playlistRemovingSelected => '正在移除選取曲目';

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
    return '已建立「$name」並新增';
  }

  @override
  String playlistAddedTo(String name) {
    return '已新增到「$name」';
  }

  @override
  String playlistAlreadyIn(String name) {
    return '「$name」裡已經有這首歌了';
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
  String get playlistNewPlaylist => '建立播放清單';

  @override
  String get playlistNewSmartPlaylist => '建立智慧播放清單';

  @override
  String get playlistCreateAndAdd => '建立並新增';

  @override
  String get playlistAddToPlaylist => '新增到播放清單';

  @override
  String get playlistAddingTracks => '正在新增到播放清單';

  @override
  String get playlistNewShort => '新增';

  @override
  String get playlistNoPlaylistsCreate => '還沒有播放清單，先建立一個吧';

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
  String get playlistEmptyMessage => '建立普通播放清單，或者用規則建一個智慧播放清單';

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
  String get playlistM3uExportHint => '檔案是 UTF-8 編碼的 .m3u8，可以複製後貼上到別處，或直接儲存到裝置';

  @override
  String get playlistXspfExportHint =>
      '檔案是 UTF-8 編碼的 .xspf（XML），適合保留藝人/標題並匯入其他播放器';

  @override
  String get playlistCopy => '複製';

  @override
  String get playlistSaveFile => '儲存檔案';

  @override
  String playlistSaved(String fileName) {
    return '已儲存 $fileName';
  }

  @override
  String get playlistPickPlaylistFile => '選擇播放清單';

  @override
  String get playlistImportNoContent => '請選擇播放清單檔案或貼上內容';

  @override
  String get playlistChooseFile => '選擇檔案';

  @override
  String get playlistPasteFromClipboard => '從剪貼簿貼上';

  @override
  String get playlistImportHint =>
      '把 .m3u / .m3u8 / .xspf 的內容貼上到這裡，或者點上面的「選擇檔案」';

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
  String get playlistEmptyAnd => '空 AND 組不篩選（匹配全部歌曲）';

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
  String get playlistSyncFromServerHint => '拉取伺服器上的播放清單並在本機建立雙向同步關聯';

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
    return '將在所選媒體伺服器上建立「$name」並建立雙向寫回繫結（僅包含屬於該伺服器的曲目）';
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
  String get settingsPlaybackHint => '輸出裝置、無縫播放、等化器、睡眠定時';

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
  String get settingsLyricsHint => '歌詞樣式和舞台效果';

  @override
  String get settingsOrganize => '整理媒體庫';

  @override
  String get settingsOrganizeHint => '媒體庫檢查和待確認的補全';

  @override
  String get settingsAdvanced => '高階';

  @override
  String get settingsAdvancedHint => '獨佔輸出、ReplayGain、聽歌記錄、備份、日誌';

  @override
  String get settingsPluginsHint => '管理外掛、預設社群目錄與外掛源';

  @override
  String get settingsAboutHint => '版本、作者、問題回饋與專案資訊';

  @override
  String get settingsSourcesNone => '還沒有音樂來源，從這裡新增音樂資料夾';

  @override
  String get settingsSetupTitle => '先把音樂加進來';

  @override
  String get settingsSetupBody =>
      '新增這台裝置上的音樂資料夾，或者連線 NAS / 媒體伺服器。月兔音樂會自動掃描並整理。';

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
  String get settingsRefreshDevices => '重新整理裝置清單';

  @override
  String get settingsOutputMode => '輸出模式';

  @override
  String get settingsModeShared => '共用';

  @override
  String get settingsModeExclusive => '獨佔';

  @override
  String get settingsModeSharedHint => '和其他應用一起出聲，系統會混音並可能重取樣';

  @override
  String get settingsModeExclusiveHint =>
      '獨佔輸出裝置，音訊不經系統混音、按原始取樣率直送（位元完美）。獨佔播放時音量與 ReplayGain 不生效；播放期間其他應用將無法出聲。';

  @override
  String get settingsExclusiveUnsupported => '目前裝置不支援獨佔模式';

  @override
  String get settingsUsbBitPerfect => 'USB DAC 位元完美直出';

  @override
  String get settingsUsbBitPerfectHint =>
      '繞過系統混音器，按原始取樣率與位元深度直送 USB DAC（優先 Android 14+ 原生模式，否則啟用 USB Audio 直出）。啟用時音量、ReplayGain、等化器、淡入淡出與無縫播放不生效。';

  @override
  String get settingsUsbStatus => '直出狀態';

  @override
  String get settingsUsbStatusUnavailable => '此平台不支援';

  @override
  String get settingsUsbStatusNoDevice => '沒有連線 USB 音訊裝置，正在使用普通輸出';

  @override
  String settingsUsbStatusOldAndroid(int sdk) {
    return '需要 Android 14 或更高（目前 API $sdk），正在使用普通輸出';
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
  String get settingsUsbBypassedNote => '播放器音量、ReplayGain、等化器與淡入淡出不生效；無縫播放不可用';

  @override
  String get settingsUsbMixerDefaultNote =>
      '已依曲目取樣率鎖定 USB 混音器，播放器音量、ReplayGain、等化器與淡入淡出不生效。此裝置未宣告直通模式，系統音量可能仍會影響輸出。';

  @override
  String get settingsUsbResampledNote => '裝置不支援此取樣率，已鎖定至整數倍並重取樣播放；音量與等化器仍生效。';

  @override
  String get settingsUsbRateLockedNote => '已鎖定至裝置支援的取樣率，仍經系統混音輸出；音量與等化器仍生效。';

  @override
  String get settingsUsbRateLockReadyNote =>
      '此裝置未宣告位元完美混音器，播放時仍會盡量鎖定 DAC 至曲目取樣率或其整數倍。';

  @override
  String get settingsUsbPermissionNote =>
      '請在系統彈出視窗中授予 USB 存取權限以啟用直出（保留 DAC 硬體音量；若先前取消，可重新開關或重新插拔再次請求）。授權前會使用系統鎖頻輸出。';

  @override
  String get settingsGapless => '無縫播放';

  @override
  String get settingsVideo => '影片播放';

  @override
  String get settingsVideoHint => '在曲目選單顯示「觀看影片」；官方「影片播放」外掛預設開啟，關閉後隱藏整個入口';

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
      '用 EBU R128 響度偵測曲目末尾的長時間靜音，提前觸發淡入下一首';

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
  String get settingsAccentColorHint => '選擇應用內的高亮顏色，按鈕、進度條和選取狀態都會跟著變化';

  @override
  String get settingsThemeOledHint => '純黑適合 OLED 螢幕，更省電';

  @override
  String get settingsLanguage => '語言';

  @override
  String get settingsLanguageHint => '切換介面語言，立即生效';

  @override
  String get settingsLanguageSystem => '跟隨系統';

  @override
  String get settingsNowPlayingStyle => '播放頁樣式';

  @override
  String get settingsNowPlayingStyleHint =>
      '切換正在播放頁主視覺：經典封面、復古卡帶、隨身聽卡座或可攜式 CD 機';

  @override
  String get settingsNowPlayingCover => '封面';

  @override
  String get settingsNowPlayingCassette => '磁帶';

  @override
  String get settingsTabBarStyle => '顯示樣式';

  @override
  String get settingsTabBarStyleHint => '液態玻璃呈現通透高光與彈簧動效；扁平更簡潔、開銷更低';

  @override
  String get settingsTabBarLiquid => '液態玻璃';

  @override
  String get settingsTabBarLiquidHint => '模糊 · 流動 · 彈簧';

  @override
  String get settingsTabBarFlat => '扁平';

  @override
  String get settingsTabBarFlatHint => '純色 · 快速 · 低開銷';

  @override
  String get settingsNavBarPosition => '導覽列位置';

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
  String get settingsLyricsPresets => '歌詞舞台預設';

  @override
  String get settingsLyricsStageHint => '經典逐行滾動，對頁呈現相鄰兩句，聲部按歌詞標記展示對唱與和聲';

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
  String get settingsLyricsSparksHint => '舞台樣式下，唱到每個字時飛出細小的光點，最後一句更明顯';

  @override
  String get settingsLyricsRuby => '注音歌詞';

  @override
  String get settingsLyricsRubyHint =>
      '中文歌詞在漢字上方標拼音；日文歌詞可標假名或羅馬音。本機計算、不連網；經典歌詞檢視生效';

  @override
  String get settingsLyricsFontSize => '歌詞字體大小';

  @override
  String get settingsLyricsFontSizeHint => '調整正在播放歌詞的字體大小，舞台和經典檢視都會生效';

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
  String get settingsLyricsSingButton => '顯示伴奏跟唱按鈕';

  @override
  String get settingsLyricsSingButtonHint =>
      '在歌詞右下角顯示伴奏跟唱快捷按鈕，預設隱藏；「更多 → 播放工具」裡仍可調整';

  @override
  String get settingsLyricsShareButton => '顯示分享歌詞按鈕';

  @override
  String get settingsLyricsShareButtonHint =>
      '在歌詞右下角顯示分享歌詞卡片快捷按鈕，預設隱藏；「更多」選單裡仍可分享';

  @override
  String get settingsLyricsOffsetBar => '顯示歌詞偏移快捷條';

  @override
  String get settingsLyricsOffsetBarHint =>
      '在歌詞右下角顯示提前 / 延後 / 重設按鈕，預設隱藏；「更多」選單裡仍可調整';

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
      '在 Windows 通知區域顯示月兔音樂，可右鍵控制播放，雙擊還原視窗';

  @override
  String get settingsDesktopTrayCloseToTray => '關閉視窗時最小化到系統匣';

  @override
  String get settingsDesktopTrayCloseToTrayHint =>
      '點關閉按鈕只隱藏視窗，音樂繼續播放；請從系統匣選單退出以結束程序。';

  @override
  String get settingsDesktopTrayNeedsIcon => '先啟用系統匣圖示，隱藏視窗後才有入口還原。';

  @override
  String get settingsLibrary => '媒體庫';

  @override
  String get settingsSources => '音樂來源';

  @override
  String get settingsSourcesHint => '管理本機資料夾、NAS 和媒體伺服器';

  @override
  String get settingsEnrichReview => '待確認的補全';

  @override
  String get settingsEnrichReviewHint => '檢查自動找到的封面、歌詞和標籤';

  @override
  String get settingsLibraryHealth => '媒體庫檢查';

  @override
  String get settingsLibraryHealthHint => '查詢重複歌曲、缺失標籤 / 封面 / 歌詞和不可讀檔案';

  @override
  String get settingsUnifiedAutoMerge => '統一媒體庫自動合併';

  @override
  String get settingsUnifiedAutoMergeHint =>
      '掃描完成後自動合併多個音樂來源裡的同一首歌，播放時優先選無損/本機源';

  @override
  String get settingsUnifiedMergeNow => '立即合併重複音樂來源';

  @override
  String get settingsUnifiedMergeNowHint => '按標籤或 Chromaprint 音訊指紋掃描跨音樂來源的同一首歌';

  @override
  String get settingsUnifiedMergeDialogTitle => '統一媒體庫合併';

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
      '計算本機/已快取檔案的 Chromaprint 聲學指紋，識別標籤不一致的同一錄音';

  @override
  String get settingsUnifiedMergeRunning => '正在掃描併合並…';

  @override
  String get settingsUnifiedMergeNone => '未發現可合併的跨源重複曲目';

  @override
  String get settingsStorageSection => '儲存與快取';

  @override
  String get settingsStorage => '儲存管理';

  @override
  String get settingsStorageHint => '按類別檢視空間佔用、設定 NAS 串流快取上限並清理快取';

  @override
  String get settingsStorageTotalUsed => '總佔用空間';

  @override
  String get settingsStorageBreakdown => '空間分佈';

  @override
  String get settingsStorageStreamCacheSection => 'NAS 串流播放快取';

  @override
  String get settingsStorageStreamCacheLimit => '播放快取上限';

  @override
  String get settingsStorageStreamCacheLimitHint =>
      '播放 NAS / 媒體伺服器曲目時自動快取到本機，斷網時優先播已快取的歌，超出上限按最近使用自動淘汰';

  @override
  String get settingsStorageLimitOff => '關閉快取';

  @override
  String get settingsStorageCategoryArtwork => '封面與圖片快取';

  @override
  String get settingsStorageCategoryStreamCache => '串流播放快取';

  @override
  String get settingsStorageCategoryOffline => '離線下載';

  @override
  String get settingsStorageCategoryOther => '其他臨時快取';

  @override
  String get settingsStorageCategoryDatabase => '媒體庫資料庫';

  @override
  String get settingsStorageDatabaseHint => '儲存媒體庫索引、播放清單與設定，不支援清理';

  @override
  String get settingsStorageClear => '清理';

  @override
  String get settingsStorageClearAllCaches => '清理全部快取';

  @override
  String get settingsStorageClearAllCachesHint =>
      '清理封面快取、串流播放快取與暫存檔，保留離線下載和資料庫';

  @override
  String settingsStorageCleared(String size) {
    return '已釋放 $size 空間';
  }

  @override
  String get settingsStorageConfirmOfflineTitle => '清理全部離線下載？';

  @override
  String get settingsStorageConfirmOfflineBody =>
      '這會刪除所有手動離線下載的本機音訊副本，之後可在連網時重新下載。';

  @override
  String settingsStorageMemoryCacheHint(String mem) {
    return '含記憶體圖片快取 $mem';
  }

  @override
  String get settingsStorageRefresh => '重新整理佔用統計';

  @override
  String get settingsWriteEnrichSidecarsHint =>
      '在專輯或曲目資料夾儲存 cover.jpg、同名 .lrc 與 .lekis-meta.json（自訂標籤、歌詞偏移與快取），供其他裝置複用；唯讀共用與媒體伺服器自動略過';

  @override
  String get settingsSidecarBackfillDone =>
      '已開啟 · 封面、歌詞與 .lekis-meta.json 會在補全與編輯後自動寫入資料夾，已有結果已寫回';

  @override
  String get settingsSidecarBackfillPending =>
      '已開啟 · 正在背景把已有補全結果寫回資料夾（離線 NAS 會在下次啟動自動重試）';

  @override
  String get settingsSidecarBackfillNowHint =>
      '把本機已補全的封面、歌詞與標籤修改寫回可寫入的本機與 NAS 資料夾，供其他裝置直接複用';

  @override
  String get settingsSidecarBackfillStarted => '已開始在背景寫回封面與歌詞檔案，唯讀共用會自動略過';

  @override
  String get settingsWriteSharedIndexHint =>
      '掃完後在音樂來源根目錄儲存 .lekis/index/ 標籤快取，其他裝置首次掃同一 NAS 或行動硬碟時免重讀音訊檔案';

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
  String get settingsPluginLoadFailed => '讀取外掛清單失敗';

  @override
  String get settingsScrobbling => '聽歌記錄';

  @override
  String get settingsScrobbleEnable => '上報聽歌記錄';

  @override
  String get settingsScrobbleEnableHint =>
      '按 Last.fm 規則（超過 30 秒，且聽滿一半或 4 分鐘）自動上報；斷網時排隊，連網後補報。';

  @override
  String get settingsScrobbleService => '服務';

  @override
  String get settingsScrobbleAccount => '帳號與憑據';

  @override
  String get settingsScrobbleUsername => '使用者名稱';

  @override
  String get settingsScrobbleNowPlaying => '傳送「正在播放」';

  @override
  String get settingsScrobbleNowPlayingHint => '播放開始時把目前曲目顯示在服務上';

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
  String get settingsBackup => '備份與還原';

  @override
  String get settingsDiagnostics => '診斷';

  @override
  String get settingsDiagnosticLogs => '診斷日誌';

  @override
  String get settingsDiagnosticLogsHint => '檢視最近的核心日誌並複製；敏感欄位已自動遮蔽';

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
  String get settingsReportBug => '提交 Bug / 回饋建議';

  @override
  String get settingsReportBugHint => '附帶診斷包，在 GitHub 提交問題或建議';

  @override
  String get settingsReportProblem => '回饋問題';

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
      '預設關閉。裝置 ID 只用於把同一台裝置的多次回饋關聯起來。';

  @override
  String get settingsReportProblemEnvironment => '將附帶的環境資訊';

  @override
  String get settingsReportProblemSaveBundle => '儲存診斷包';

  @override
  String get settingsReportProblemOpenIssue => '在 GitHub 提交 Issue';

  @override
  String get settingsReportProblemSaveHint => '儲存後把 zip 拖進 GitHub Issue 的附件框即可';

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
  String get settingsCheckUpdatesHint => '從 GitHub Releases 偵測新版本並取得安裝檔';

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
  String get settingsRestartingToUpdate => '正在重啟並套用更新…';

  @override
  String get settingsUpdateReadyHint => '新版本已校驗並解壓完成，重啟應用即可生效';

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
  String get settingsLicense => '開源授權條款';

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
  String get sourcesEmptyBody => '新增一個本機資料夾、NAS 共用或媒體伺服器，月兔音樂會自動整理你的音樂。';

  @override
  String get sourcesLoadFailed => '讀取音樂來源清單失敗';

  @override
  String get sourcesRetry => '重試';

  @override
  String get sourcesSelectHint => '選擇左側的音樂來源檢視詳細資訊，或新增一個新的音樂來源';

  @override
  String get sourcesReachable => '線上';

  @override
  String get sourcesUnreachable => '無法連線';

  @override
  String get sourcesReachabilityUnknown => '未偵測';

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
  String get sourcesPhaseWritingSharedIndex => '正在寫入共用索引';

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
  String get sourcesSyncNow => '同步狀態';

  @override
  String sourcesSyncDone(int pushed, int pulled, int applied) {
    return '同步完成：推送 $pushed，拉取 $pulled，套用 $applied';
  }

  @override
  String get sourcesScanStarted => '已開始掃描';

  @override
  String get sourcesDetailKind => '型別';

  @override
  String get sourcesDetailAddress => '網址';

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
  String get sourcesCredentialAnonymous => '匿名存取，無需密碼';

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
    return '「$name」和它的曲目索引會被刪除，已儲存的密碼也會一併清掉。這個操作不能復原。';
  }

  @override
  String get sourcesDelete => '刪除';

  @override
  String get sourcesDeleted => '音樂來源已刪除';

  @override
  String get sourcesDeletedCredentialLeft => '音樂來源已刪除，但憑據沒能清理乾淨';

  @override
  String get sourcesKindLocal => '本機資料夾';

  @override
  String get sourcesKindSmb => 'SMB 共用';

  @override
  String get sourcesKindRadio => '網路電台';

  @override
  String get sourcesKindPlugin => '外掛';

  @override
  String get sourcesKindLocalHint => '這台裝置上的音樂資料夾';

  @override
  String get sourcesKindSmbHint => 'Windows 共用、群暉 / 威聯通等 NAS';

  @override
  String get sourcesKindWebDavHint => 'NAS、網盤或任何 WebDAV 服務';

  @override
  String get sourcesKindOpenSubsonicHint => 'Navidrome、Gonic、Airsonic 等';

  @override
  String get sourcesKindJellyfinHint => '用 API 金鑰連線 Jellyfin 伺服器';

  @override
  String get sourcesKindEmbyHint => '用 API 金鑰連線 Emby 伺服器';

  @override
  String get sourcesKindPlexHint => '用 Plex Token 連線';

  @override
  String get sourcesKindNfsHint => 'Linux NAS、群暉 / TrueNAS 的 NFS 匯出';

  @override
  String get sourcesKindSftpHint => '透過 SSH 存取 NAS 或伺服器上的資料夾';

  @override
  String get sourcesChooseKind => '你的音樂放在哪裡？';

  @override
  String get sourcesChooseKindBody =>
      '大多數人從這台裝置上的音樂資料夾開始。以後隨時可以再新增 NAS 或媒體伺服器。';

  @override
  String get sourcesRecommended => '推薦';

  @override
  String get sourcesKindLocalFeaturedHint => '選一個放音樂的資料夾，月兔音樂會掃描裡面所有的子資料夾';

  @override
  String get sourcesGroupThisDevice => '這台裝置';

  @override
  String get sourcesGroupNetwork => '網路媒體庫';

  @override
  String get sourcesGroupNetworkBody =>
      '家裡的 NAS、電腦共用或 Navidrome / Jellyfin / Emby / Plex 伺服器，需要位址和帳號。';

  @override
  String get sourcesGroupNetworkShare => '網路共用';

  @override
  String get sourcesGroupMediaServer => '媒體伺服器';

  @override
  String get sourcesLocalFormBody => '選一個放音樂的資料夾，月兔音樂會掃描裡面所有的子資料夾並自動整理。';

  @override
  String get sourcesAddAndScan => '新增並掃描';

  @override
  String get sourcesAdding => '正在新增…';

  @override
  String get sourcesMoreOptions => '更多選項';

  @override
  String get sourcesMoreOptionsHint => '備用網址等，不改也能正常使用';

  @override
  String get sourcesFieldAlternates => '備用網址（可選）';

  @override
  String get sourcesFieldAlternatesHint => '每行一個，例如 Tailscale 或外網網址';

  @override
  String get sourcesFieldAlternatesHelper => '主網址連不上時按順序嘗試';

  @override
  String get sourcesDetailAlternate => '備用網址';

  @override
  String get sourcesDiscoveryTitle => '在你的網路上發現';

  @override
  String get sourcesDiscoveryBody =>
      '在同一網路裡搜尋 SMB、WebDAV 和 DLNA 裝置。點一下結果就能預填表單。';

  @override
  String get sourcesDiscoveryNothingYet => '沒有發現裝置。也可以在下面手動新增。';

  @override
  String get sourcesScanLan => '掃描區域網路';

  @override
  String get sourcesScanningLan => '正在掃描…';

  @override
  String get sourcesScanAgain => '重新掃描';

  @override
  String get sourcesDiscoveryScanningBody =>
      '正在搜尋 mDNS、WS-Discovery 和 DLNA，最多需要幾秒。';

  @override
  String get sourcesDiscoveryEmpty => '沒有發現裝置。確認 NAS 已開機、和這台裝置在同一網路，或手動填寫位址。';

  @override
  String get sourcesDiscoveryError => '掃描失敗';

  @override
  String get sourcesDiscoveryDlnaNote => 'DLNA 媒體伺服器，可能提供 SMB 共用';

  @override
  String get sourcesDiscoveryPickHint => '點一下結果，填好帳號就能選共用';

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
  String get sourcesFieldShare => '共用名';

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
  String get sourcesNfsNotice => 'NFS 以匿名方式連線，需要在 NAS 的 NFS 權限裡允許這台裝置的 IP。';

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
  String get sourcesKeySavedNotice => '私鑰已儲存，不需要重新貼上。需要修改時點「替換私鑰」。';

  @override
  String get sourcesReplaceKey => '替換私鑰';

  @override
  String get sourcesKeepKey => '保留已儲存的私鑰';

  @override
  String get sourcesListShares => '列出共用';

  @override
  String get sourcesListExports => '列出匯出';

  @override
  String get sourcesListingShares => '正在讀取…';

  @override
  String get sourcesSharesHint => '填好主機和帳號（或開啟訪客）後，點「列出共用」直接選，不用手打';

  @override
  String get sourcesExportsHint => '填好主機後，點「列出匯出」直接選';

  @override
  String get sourcesNoShares => '伺服器沒有回傳可用的共用，請手動填寫。';

  @override
  String get sourcesSharesFailed => '讀取共用清單失敗';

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
  String get sourcesBrowseNeedsHost => '先填好主機位址';

  @override
  String get sourcesBrowseNeedsShare => '先選好共用';

  @override
  String get sourcesBrowseNeedsExport => '先填好匯出路徑';

  @override
  String get sourcesBrowseNeedsUrl => '先填好網址';

  @override
  String get sourcesFieldUrl => '網址';

  @override
  String get sourcesFieldWebDavUrlHint => '例如 https://nas.local:5006/music';

  @override
  String get sourcesFieldServerUrlHint => '例如 http://192.168.1.10:4533';

  @override
  String get sourcesFieldEmbyUrlHint =>
      '例如 http://192.168.1.10:8096 或 .../emby';

  @override
  String get sourcesFieldUsername => '使用者名稱';

  @override
  String get sourcesFieldPassword => '密碼';

  @override
  String get sourcesFieldApiKey => 'API 金鑰';

  @override
  String get sourcesFieldApiKeyHint => '在 Jellyfin 控制台 → API 金鑰 中建立';

  @override
  String get sourcesFieldEmbyApiKeyHint => '在 Emby 控制台 → API 金鑰 中建立';

  @override
  String get sourcesFieldPlexTokenHint => '在 Plex 網頁版的媒體資訊 → 檢視 XML 中可以找到';

  @override
  String get sourcesGuest => '以訪客身份連線';

  @override
  String get sourcesGuestHint => '共用不需要帳號密碼時開啟';

  @override
  String get sourcesShowPassword => '顯示密碼';

  @override
  String get sourcesHidePassword => '隱藏密碼';

  @override
  String get sourcesCredentialNotice => '密碼只交給月兔音樂核心儲存，不會寫進介面層的任何檔案。';

  @override
  String get sourcesCredentialSavedNotice => '密碼已儲存，不需要重新輸入。需要修改時點「替換密碼」。';

  @override
  String get sourcesReplacePassword => '替換密碼';

  @override
  String get sourcesKeepPassword => '保留已儲存的密碼';

  @override
  String get sourcesNewPassword => '新密碼';

  @override
  String get sourcesErrHostRequired => '請填寫主機位址';

  @override
  String get sourcesErrHostInvalid => '主機位址裡不能有空格或斜槓';

  @override
  String get sourcesErrShareRequired => '請填寫共用名';

  @override
  String get sourcesErrExportRequired => '請填寫匯出路徑';

  @override
  String get sourcesErrPortInvalid => '埠需要是 1~65535 之間的數字';

  @override
  String get sourcesErrPrivateKeyRequired => '請貼上私鑰';

  @override
  String get sourcesErrPrivateKeyInvalid => '這看起來不是私鑰（應包含 PRIVATE KEY）';

  @override
  String get sourcesErrUrlRequired => '請填寫網址';

  @override
  String get sourcesErrUrlInvalid => '網址需要以 http:// 或 https:// 開頭';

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
      '需要「音樂和音訊」權限才能讀取本機音樂。請在系統設定裡允許後再試。';

  @override
  String get sourcesAndroidContentUri =>
      '這個資料夾是透過系統儲存框架選擇的，月兔音樂暫時還不能直接讀取。請選擇「內部儲存」下的普通資料夾，例如 Music。';

  @override
  String get sourcesAndroidPermissionTitle => '需要存取音樂檔案';

  @override
  String get sourcesAndroidPermissionBody =>
      '月兔音樂需要「音樂和音訊」權限才能讀取這個資料夾。請在系統設定 → 應用 → 月兔音樂 → 權限 中允許，然後回來重新掃描。';

  @override
  String get sourcesOk => '知道了';

  @override
  String get sourcesErrNotFound => '找不到對應的資源，請檢查位址或路徑';

  @override
  String get sourcesErrInvalidArgument => '填寫的內容有誤，請檢查後再試';

  @override
  String get sourcesErrUnsupported => '暫不支援這種音樂來源';

  @override
  String get sourcesErrNotImplemented => '這個功能還沒做好';

  @override
  String get sourcesErrIo => '讀寫檔案時出錯';

  @override
  String get sourcesErrNetwork => '連不上，請檢查位址、埠和網路';

  @override
  String get sourcesErrAuth => '使用者名稱、密碼或金鑰不正確';

  @override
  String get sourcesErrDatabase => '資料庫出錯，請重啟應用後再試';

  @override
  String get sourcesErrDecode => '伺服器回傳了無法識別的內容';

  @override
  String get sourcesErrPlugin => '外掛出錯';

  @override
  String get sourcesErrPermissionDenied => '沒有存取權限';

  @override
  String get sourcesErrCancelled => '已取消';

  @override
  String get sourcesErrRateLimited => '請求太頻繁，請稍後再試';

  @override
  String get sourcesErrInternal => '出現了意外錯誤';

  @override
  String get sourcesErrUnknown => '操作失敗';

  @override
  String get appFailedToStartLekis => '月兔音樂啟動失敗';

  @override
  String get appLekisMusic => '月兔音樂';

  @override
  String get carModeExit => '結束';

  @override
  String get carModeLekisCarMode => '月兔車機模式';

  @override
  String get carModeLiked => '最愛';

  @override
  String get carModeNoPlaylists => '尚無播放清單';

  @override
  String get carModeNoTracks => '尚無曲目';

  @override
  String get carModeQueue => '佇列';

  @override
  String get carModeRefresh => '重新整理清單';

  @override
  String get cmdPaletteArtist => '藝人';

  @override
  String get cmdPaletteCarHeadUnitMode => '車載大螢幕模式';

  @override
  String get cmdPaletteClear => '清除';

  @override
  String get cmdPaletteCountdownWithSmoothVolumeFade =>
      '設定 1–480 分鐘倒數計時，結束前自動淡出音量';

  @override
  String get cmdPaletteCustomSleepTimer => '自訂睡眠定時…';

  @override
  String get cmdPaletteFullscreenStageMode => '全螢幕舞台模式';

  @override
  String get cmdPaletteKeyboardShortcuts => '檢視鍵盤快速鍵';

  @override
  String get cmdPaletteMuteAudio => '靜音';

  @override
  String get cmdPaletteNextTrack => '下一首';

  @override
  String get cmdPaletteNoMatchingTracksOrCommands => '找不到符合的曲目或指令';

  @override
  String get cmdPaletteOpenEqualizerEq => '開啟等化器（EQ）';

  @override
  String get cmdPalettePausePlayback => '暫停播放';

  @override
  String get cmdPalettePreviousTrack => '上一首';

  @override
  String get cmdPaletteResumePlayback => '繼續播放';

  @override
  String get cmdPaletteSearchTracksAlbumsArtistsOr => '搜尋歌曲、專輯、藝人或輸入指令…';

  @override
  String get cmdPaletteSelectEnterRunEscClose => '↑↓ 選擇 · Enter 執行 · Esc 關閉';

  @override
  String get cmdPaletteSpeedPlaybackTools => '倍速與播放工具';

  @override
  String get cmdPaletteSwitchStyleArtworkCover => '切換播放樣式：標準封面';

  @override
  String get cmdPaletteSwitchStylePortableCdPlayer => '切換播放樣式：可攜式 CD 機';

  @override
  String get cmdPaletteSwitchStyleWalkmanDeck => '切換播放樣式：隨身聽卡座';

  @override
  String get cmdPaletteTempoSkipSilenceAB => '倍速不變調、跳過靜音、A-B 重複與 Podcast 章節';

  @override
  String get cmdPaletteUnmuteAudio => '取消靜音';

  @override
  String commonHM(Object h, Object m) {
    return '$h 小時 $m 分';
  }

  @override
  String get commonLoading => '載入中';

  @override
  String commonM(Object m) {
    return '$m 分鐘';
  }

  @override
  String commonMS(Object m, Object s) {
    return '$m 分 $s 秒';
  }

  @override
  String get connectCenterC => '中置人聲';

  @override
  String get connectCustomN2D => '自由擺位';

  @override
  String get connectFromItsOwnLibrary => '來自該裝置自身的媒體庫';

  @override
  String get connectFromSharedSource => '來自同一個音樂來源';

  @override
  String get connectFullStereo => '全頻立體聲';

  @override
  String get connectFullSync => '全屋同步';

  @override
  String get connectLeftFl => '左聲道';

  @override
  String get connectN2DPosition => '自由方位';

  @override
  String get connectN2N1Sub => '2.1 重低音';

  @override
  String get connectN3N0Stage => '3.0 音場';

  @override
  String get connectN4N0Quad => '4.0 環繞';

  @override
  String get connectN5N1Spatial => '5.1 空間音訊';

  @override
  String connectPlayingInSSoundfield(Object role, Object hostName) {
    return '正在作為「$role」參與 $hostName 的音場';
  }

  @override
  String get connectRearLeft => '後左環繞';

  @override
  String get connectRearRight => '後右環繞';

  @override
  String get connectRightFr => '右聲道';

  @override
  String get connectStereoN2N0 => '立體聲 2.0';

  @override
  String get connectStreamedOverLan => '由本機區域網路串流';

  @override
  String get connectSubwoofer => '重低音';

  @override
  String connectSyncedTo(Object role, Object hostName) {
    return '$role · 跟隨 $hostName 同步播放';
  }

  @override
  String get downloadsAllDownloaded => '已全部下載';

  @override
  String get downloadsArtistNotFoundInLibrary => '媒體庫中找不到這位藝人';

  @override
  String downloadsAvailableOffline(Object downloadedBytes) {
    return '$downloadedBytes · 可離線播放';
  }

  @override
  String get downloadsBatchDownload => '批次下載';

  @override
  String get downloadsCancelDownload => '取消下載';

  @override
  String get downloadsClearCompletedDownloads => '清理已完成的下載？';

  @override
  String get downloadsClearCompletedDownloads2 => '清理已完成的下載';

  @override
  String get downloadsClearFailedDownloads => '清理失敗下載？';

  @override
  String get downloadsClearFailedDownloads2 => '清理失敗紀錄';

  @override
  String downloadsClearedDownloads(Object removed) {
    return '已清理 $removed 個下載';
  }

  @override
  String downloadsClearedFailedRecords(Object removed) {
    return '已清理 $removed 筆失敗紀錄';
  }

  @override
  String get downloadsCopyFilePath => '複製檔案路徑';

  @override
  String get downloadsCouldNotOpenTheFile => '無法開啟檔案';

  @override
  String get downloadsCouldNotOpenTheFolder => '無法開啟資料夾';

  @override
  String get downloadsDownload => '下載';

  @override
  String get downloadsDownloadAll => '下載全部';

  @override
  String get downloadsDownloadFailedTapToRetry => '下載失敗，點選重試';

  @override
  String get downloadsDownloadLiked => '下載最愛歌曲';

  @override
  String get downloadsDownloadTopN50 => '下載最常聽 50 首';

  @override
  String get downloadsDownloaded => '已下載';

  @override
  String downloadsDownloaded2(Object readyCount) {
    return '已下載 $readyCount 首';
  }

  @override
  String get downloadsDownloadedForOffline => '已離線快取';

  @override
  String get downloadsDownloading => '下載中';

  @override
  String downloadsDownloading2(Object progress) {
    return '正在下載 $progress%';
  }

  @override
  String downloadsDownloading3(Object downloadedBytes, Object totalBytes) {
    return '正在下載 $downloadedBytes / $totalBytes';
  }

  @override
  String downloadsDownloading4(Object downloadedBytes) {
    return '正在下載 $downloadedBytes';
  }

  @override
  String get downloadsFailed => '失敗';

  @override
  String downloadsFailedToClearDownloads(Object e) {
    return '清理下載失敗：$e';
  }

  @override
  String downloadsFailedToClearFailedRecords(Object e) {
    return '清理失敗紀錄失敗：$e';
  }

  @override
  String downloadsFailedToCopyPath(Object e) {
    return '複製路徑失敗：$e';
  }

  @override
  String downloadsFailedToRemoveDownload(Object e) {
    return '刪除下載失敗：$e';
  }

  @override
  String downloadsFailedToRetryDownloads(Object e) {
    return '重試下載失敗：$e';
  }

  @override
  String get downloadsFilePathCopied => '已複製檔案路徑';

  @override
  String get downloadsLargestFirst => '檔案最大優先';

  @override
  String get downloadsNewestFirst => '最新新增優先';

  @override
  String get downloadsNoCompletedDownloads => '沒有已完成的下載';

  @override
  String get downloadsNoDownloadsYet => '尚無下載項目';

  @override
  String get downloadsNoPlaybackHistoryYet => '尚無播放紀錄';

  @override
  String get downloadsOffline => '離線';

  @override
  String get downloadsOpenWithDefaultApp => '以其他應用程式開啟';

  @override
  String get downloadsPlayDownloaded => '播放已下載';

  @override
  String get downloadsPlayFiltered => '播放目前篩選結果';

  @override
  String get downloadsQueue => '下載佇列';

  @override
  String get downloadsQueued => '等待下載';

  @override
  String downloadsReQueuedDownloads(Object retried) {
    return '已重新加入 $retried 個下載';
  }

  @override
  String get downloadsRemove => '移除';

  @override
  String get downloadsRemoveDownload => '刪除下載';

  @override
  String get downloadsRemoveDownload2 => '刪除下載？';

  @override
  String get downloadsRetryAllFailed => '重試全部失敗下載';

  @override
  String get downloadsRetryDownload => '重試下載';

  @override
  String get downloadsSearchDownloads => '搜尋下載';

  @override
  String get downloadsShowInFolder => '在資料夾中顯示';

  @override
  String get downloadsShuffleDownloaded => '隨機播放已下載';

  @override
  String get downloadsShuffleFiltered => '隨機播放目前篩選結果';

  @override
  String get downloadsStartDownload => '開始下載';

  @override
  String get downloadsTapDownloadOnASong =>
      '在歌曲、專輯或正在播放頁面點選下載，音樂就會儲存到本機，斷網也能聽。';

  @override
  String downloadsTheCachedFileForWill(Object title) {
    return '「$title」的快取檔案將會被刪除，之後需要重新下載。';
  }

  @override
  String downloadsThisRemovesFailedRecordsCompleted(Object count) {
    return '這會移除 $count 筆失敗紀錄，不會刪除已完成的離線檔案。';
  }

  @override
  String downloadsThisRemovesOfflineFilesYou(Object count) {
    return '這會刪除 $count 個離線檔案，之後可以重新下載。';
  }

  @override
  String downloadsTrack(Object trackId) {
    return '曲目 #$trackId';
  }

  @override
  String get downloadsViewAlbum => '檢視專輯';

  @override
  String get downloadsViewArtist => '檢視藝人';

  @override
  String get enrichAlbumFirstConcurrentArtworkSynced =>
      '依專輯去重同時比對缺失封面與同步歌詞（支援內建多來源與自訂 API）';

  @override
  String enrichApplied(Object autoApplied) {
    return '已補全 $autoApplied 項';
  }

  @override
  String enrichApplied2(Object autoApplied) {
    return '已自動補全 $autoApplied 項';
  }

  @override
  String enrichApplied3(Object autoApplied) {
    return '已套用 $autoApplied 項';
  }

  @override
  String get enrichArtworkLyrics => '封面與歌詞';

  @override
  String get enrichArtworkOnly => '僅補全封面';

  @override
  String get enrichChooseWhatToFetch => '選擇補全內容';

  @override
  String get enrichConcurrentlySearchQqMusicNetease =>
      '同時檢索 QQ 音樂 / 網易雲 / Deezer / 酷狗 / TheAudioDB / iTunes / CAA / 自訂 API';

  @override
  String get enrichDismiss => '關閉';

  @override
  String enrichDoneCheckedNoNewMatches(Object completed) {
    return '補全完成（已檢查 $completed 項，暫無新結果）';
  }

  @override
  String enrichEnrichmentCancelled(Object completed, Object total) {
    return '已取消補全（完成 $completed / $total）';
  }

  @override
  String get enrichEnrichmentFailed => '補全失敗';

  @override
  String get enrichFetchArtworkLyrics => '補全封面與歌詞';

  @override
  String get enrichFetchingArtworkLyrics => '正在尋找封面與歌詞…';

  @override
  String get enrichFetchingArtworkLyrics2 => '正在補全封面與歌詞';

  @override
  String get enrichFetchingMissingArtwork => '正在尋找缺失封面…';

  @override
  String get enrichFetchingMissingCovers => '正在補全缺失封面';

  @override
  String get enrichFetchingMissingLyrics => '正在尋找缺失歌詞…';

  @override
  String get enrichFetchingMissingLyrics2 => '正在補全缺失歌詞';

  @override
  String get enrichFindLyricsFromAmllLrclib =>
      '從 AMLL、LRCLIB、網易雲、QQ、酷狗、酷我、VocaDB、Musixmatch 及自訂 API 尋找歌詞';

  @override
  String get enrichLyricsOnly => '僅補全歌詞';

  @override
  String get enrichNoNewArtworkOrLyrics => '找不到新的封面或歌詞';

  @override
  String get enrichNoTracksAreMissingThis => '目前沒有缺少此項的曲目';

  @override
  String get enrichReview => '前往確認';

  @override
  String enrichReview2(Object queued) {
    return '待確認 $queued';
  }

  @override
  String enrichToReview(Object queued) {
    return '$queued 項待確認';
  }

  @override
  String get enrichtext => '，';

  @override
  String get homeAddToPlaylist => '加入播放清單';

  @override
  String get homeCopyList => '複製清單';

  @override
  String homeFailedToLoad(Object e) {
    return '讀取失敗：$e';
  }

  @override
  String get homeGoodAfternoon => '午安';

  @override
  String get homeGoodAfternoon2 => '午安';

  @override
  String get homeGoodEvening => '晚安';

  @override
  String get homeGoodMorning => '早安';

  @override
  String get homeIndexingYourMusic => '正在建立索引…';

  @override
  String get homeLateNight => '夜深了';

  @override
  String get homeNoMatchingHistory => '沒有符合的播放紀錄';

  @override
  String homePlay(Object title) {
    return '播放 $title';
  }

  @override
  String homePlay2(Object title, Object artist) {
    return '播放 $title，$artist';
  }

  @override
  String get homePlayAll => '播放全部';

  @override
  String get homePlaybackHistory => '播放紀錄';

  @override
  String homeRecentTracks(Object length) {
    return '最近 $length 首';
  }

  @override
  String get homeSearchHistory => '搜尋播放紀錄';

  @override
  String get homeYourSourcesAreBeingScanned => '音樂來源正在掃描中，找到的歌曲會陸續出現在這裡。';

  @override
  String get libraryAddALocalFolderNas =>
      '在「音樂來源」中新增本機資料夾、NAS 共用或媒體伺服器，月兔音樂會自動建立索引。';

  @override
  String get libraryAddALocalFolderOr =>
      '先在「音樂來源」中新增本機資料夾或 NAS，掃描完成後即可檢查封面、歌詞、標籤與重複歌曲。';

  @override
  String get libraryAddAndScanAMusic => '新增並掃描一個音樂來源後，這裡就會依資料夾顯示音樂。';

  @override
  String get libraryAlbumArtist => '專輯藝人';

  @override
  String get libraryAlbumArtists => '僅專輯藝人';

  @override
  String get libraryAlbums => '專輯';

  @override
  String get libraryAllArtists => '全部參與藝人';

  @override
  String get libraryAlphabetQuickIndex => '首字母快速索引';

  @override
  String get libraryAlreadyUnified => '已合併為同一首歌';

  @override
  String get libraryAlsoDeleteFilesFromDisk => '同時刪除磁碟 / NAS 上的原始檔案';

  @override
  String get libraryArtworkChanged => '已更換封面';

  @override
  String get libraryArtworkRemoved => '已移除封面';

  @override
  String get libraryBatchEditTags => '批次編輯標籤';

  @override
  String get libraryBetterTagsMeanBetterMatches =>
      '標籤越完整，偵測越準確。修改標籤後回到這裡點選重新整理即可重新統計；不會讀取或修改音訊檔案。';

  @override
  String get libraryCannotPlayThisFolder => '無法播放此資料夾';

  @override
  String get libraryCategories => '問題類型';

  @override
  String get libraryCategory => '媒體庫分類';

  @override
  String get libraryChangeArtwork => '更換封面…';

  @override
  String get libraryChecksThatEveryFileCan =>
      '掃描僅檢查檔案能否正常開啟讀取，不做頻譜分析，也不會修改檔案。NAS 大型媒體庫可能需要數分鐘。';

  @override
  String get libraryChooseArtworkImage => '選擇封面圖片';

  @override
  String get libraryChooseExportFolder => '選擇匯出目錄';

  @override
  String get libraryClear => '取消選取';

  @override
  String get libraryClearRating => '清除評分';

  @override
  String get libraryCollectingLikedSongs => '正在收集最愛歌曲';

  @override
  String get libraryComment => '備註';

  @override
  String get libraryCompactGrid => '緊湊格線';

  @override
  String get libraryCompactList => '高效清單';

  @override
  String get libraryComposer => '作曲';

  @override
  String get libraryComposers => '作曲家';

  @override
  String get libraryComposersDecades => '作曲家與年代';

  @override
  String libraryCopies(Object length) {
    return '$length 個版本';
  }

  @override
  String get libraryCoreReturnedAnError => '核心傳回錯誤';

  @override
  String get libraryCouldntChangeArtwork => '更換封面失敗';

  @override
  String get libraryCouldntLoad => '讀取失敗';

  @override
  String libraryCouldntLoad2(Object loadError) {
    return '載入失敗：$loadError';
  }

  @override
  String get libraryCouldntReadOrWriteThe => '檔案讀寫失敗';

  @override
  String libraryCouldntRestore(Object error) {
    return '還原失敗：$error';
  }

  @override
  String get libraryCouldntUpdateTheLibrary => '媒體庫寫入失敗';

  @override
  String get libraryCouldntWriteOrVerifyTags => '標籤寫入或驗證失敗';

  @override
  String get libraryCounting => '統計中…';

  @override
  String get libraryCountingDuplicates => '正在統計重複歌曲…';

  @override
  String get libraryCoverFlow => '封面瀏覽';

  @override
  String get libraryCredits => '創作資訊';

  @override
  String get libraryDecades => '年代';

  @override
  String get libraryDelete => '確認刪除';

  @override
  String get libraryDeleteLowerQuality => '刪除低音質版本';

  @override
  String get libraryDeleteLowerQualityCopies => '刪除低音質版本？';

  @override
  String get libraryDeleteThisCopy => '刪除此低音質版本';

  @override
  String libraryDeletedLowerQualityFilesFreed(Object count, Object freed) {
    return '已刪除 $count 個低音質檔案（釋放 $freed）';
  }

  @override
  String get libraryDetails => '基本資訊';

  @override
  String get libraryDisc => '光碟編號';

  @override
  String libraryDisc2(Object error) {
    return '光碟編號：$error';
  }

  @override
  String get libraryDiscMustBeN1N9999 => '光碟編號必須為 1~9999';

  @override
  String get libraryDisplayMode => '顯示方式';

  @override
  String get libraryDownloadAlbum => '下載整張專輯';

  @override
  String get libraryDownloadAllSongs => '下載全部歌曲';

  @override
  String libraryDownloadFailed(Object e) {
    return '下載失敗：$e';
  }

  @override
  String get libraryDownloadLikedSongs => '下載最愛歌曲？';

  @override
  String get libraryDuplicates => '重複歌曲';

  @override
  String get libraryEditTags => '編輯標籤';

  @override
  String get libraryEditTagsForSelection => '批次編輯標籤';

  @override
  String get libraryEnterAWholeNumber => '請輸入整數';

  @override
  String get libraryEveryTrackHasATitle => '每首曲目都有標題與藝人，未發現空白標籤。';

  @override
  String get libraryEveryTrackHasArtworkIts => '每首曲目皆已有封面（曲目封面或專輯封面）。';

  @override
  String get libraryExportAlbum => '匯出整張專輯';

  @override
  String get libraryExportMusicFile => '匯出音樂檔案';

  @override
  String libraryFailedToLoadGenreSongs(Object e) {
    return '取得曲風歌曲失敗：$e';
  }

  @override
  String get libraryFailedToUpdateFavoritePlease => '更新最愛狀態失敗，請稍後再試';

  @override
  String get libraryFailedToUpdateRatingPlease => '更新評分失敗，請稍後再試';

  @override
  String get libraryFetchCover => '補全封面';

  @override
  String get libraryFetchLyrics => '補全歌詞';

  @override
  String get libraryFetchMissingCovers => '補全缺失封面';

  @override
  String get libraryFetchMissingLyrics => '補全缺失歌詞';

  @override
  String libraryFileBackup(Object filePath, Object backupPath) {
    return '檔案：$filePath\n備份：$backupPath';
  }

  @override
  String get libraryFileOrTrackNotFound => '找不到檔案或曲目';

  @override
  String get libraryFillInAtLeastOne => '批次編輯至少須填寫一個欄位';

  @override
  String get libraryFillInAtLeastOne2 => '請至少填寫一個要寫入檔案的欄位';

  @override
  String get libraryFillInTheFieldsTo => '填寫要統一修改的欄位；留空的欄位會保留每首歌原本的值。';

  @override
  String libraryFoldersSongsHere(Object length, Object trackCount) {
    return '$length 個資料夾 · 此目錄 $trackCount 首';
  }

  @override
  String get libraryFormatOrSourceNotSupported => '不支援此格式或音樂來源';

  @override
  String get libraryGenre => '曲風';

  @override
  String get libraryGetStarted => '開始使用';

  @override
  String get libraryHealth => '媒體庫檢查';

  @override
  String get libraryHealth2 => '檢查';

  @override
  String get libraryInvalidInput => '參數無效';

  @override
  String libraryKeep(Object format) {
    return '建議保留 $format';
  }

  @override
  String get libraryKeep2 => '建議保留';

  @override
  String get libraryKeepTheLosslessVersionWith =>
      '建議保留無損、取樣率 / 位元深度 / 位元率較高且檔案較大的版本；系統不會自動刪除任何檔案。';

  @override
  String get libraryKeeping => '保留版本：';

  @override
  String get libraryLater => '稍後處理';

  @override
  String get libraryLike => '最愛';

  @override
  String get libraryLikedSongs => '最愛歌曲';

  @override
  String get libraryLoadFailed => '載入失敗';

  @override
  String libraryLoadFailed2(Object error) {
    return '載入失敗：$error';
  }

  @override
  String get libraryLoadingFolder => '正在讀取資料夾…';

  @override
  String get libraryLoadingLibrary => '正在讀取媒體庫…';

  @override
  String get libraryLoadingLibrary2 => '正在讀取媒體庫…';

  @override
  String get libraryLocalLibrary => '本機媒體庫';

  @override
  String get libraryLyricist => '作詞';

  @override
  String get libraryLyricsUpdated => '已更新歌詞';

  @override
  String get libraryMatchedByNormalizedTitleArtist =>
      '依正規化後的標題、藝人、專輯與 ±2 秒時長比對；同一組若出現多個 MusicBrainz 錄音 ID 則視為不同錄音。';

  @override
  String get libraryMergeAsSameTrack => '合併為同一首歌';

  @override
  String libraryMergedVersionsIntoOneTrack(Object count) {
    return '已合併 $count 個版本為同一首歌（不刪除磁碟檔案）';
  }

  @override
  String get libraryMissingArtwork => '缺封面';

  @override
  String get libraryMissingLyrics => '缺歌詞';

  @override
  String get libraryMissingTags => '無標籤';

  @override
  String get libraryMoreActions => '更多操作';

  @override
  String libraryMoreActionsFor(Object title) {
    return '更多操作：$title';
  }

  @override
  String libraryMoreBy(Object name) {
    return '更多來自 $name';
  }

  @override
  String get libraryMostPlayed => '最常播放';

  @override
  String get libraryMusicbrainzRecordingId => 'MusicBrainz 錄音 ID';

  @override
  String get libraryMusicbrainzReleaseId => 'MusicBrainz 專輯 ID';

  @override
  String get libraryNext => '下一張';

  @override
  String get libraryNextPage => '下一頁';

  @override
  String get libraryNoAlbumsInThisSource => '此音樂來源尚無專輯';

  @override
  String get libraryNoBrowsableFoldersYet => '尚無可瀏覽的資料夾';

  @override
  String get libraryNoDuplicatesFound => '未發現重複歌曲';

  @override
  String get libraryNoFilePath => '（無檔案路徑）';

  @override
  String get libraryNoIssuesHere => '此分類沒有問題';

  @override
  String get libraryNoLikedSongsYet => '尚無最愛歌曲';

  @override
  String get libraryNoLyricsFound => '找不到歌詞';

  @override
  String get libraryNoSongsDirectlyInThis => '此資料夾沒有直屬曲目';

  @override
  String get libraryNoSourceFilesFound => '找不到這首歌的來源檔案';

  @override
  String get libraryNoSubfolders => '沒有子資料夾';

  @override
  String get libraryNoSuspiciouslyLowBitratesOr =>
      '未發現位元率或檔案大小異常偏低的疑似假無損（僅依位元率與檔案大小粗略排查，不做頻譜分析）。';

  @override
  String get libraryNoTracksAreMissingLyrics => '未發現缺少歌詞的曲目。';

  @override
  String get libraryNoTracksAvailableToDownload => '沒有可下載的曲目';

  @override
  String get libraryNoTracksWithComposerMetadata =>
      '媒體庫中尚無包含作曲家（Composer）標籤的曲目';

  @override
  String get libraryNoTracksWithYearMetadata => '媒體庫中尚無包含年份標籤的曲目';

  @override
  String get libraryNoUnreadableFiles => '沒有無法讀取的檔案';

  @override
  String get libraryNoWritePermissionOrThe => '沒有寫入權限 / 檔案為唯讀或正被佔用';

  @override
  String get libraryOnceTracksAndDuplicatesAre =>
      '統計完曲目與重複組後，這裡會顯示缺封面、缺歌詞、空標籤等問題。';

  @override
  String get libraryOpenFolder => '開啟資料夾';

  @override
  String get libraryOriginalArtworkRestored => '已還原原始封面';

  @override
  String get libraryPermanentAndCannotBeUndone =>
      '勾選後將永久刪除原始檔案且無法復原；取消勾選則僅從媒體庫移除索引。';

  @override
  String get libraryPlayFolder => '播放資料夾';

  @override
  String get libraryPlaySongsInThisFolder => '播放此層歌曲';

  @override
  String get libraryPlayThisCopy => '播放這個版本';

  @override
  String get libraryPlaybackAutoPicksByAvailability =>
      '播放時依「可用性 > 就近程度 > 音質」自動選源；若誤將兩首不同的歌合併，可點選右側「拆分」。';

  @override
  String libraryPlaybackFailed(Object e) {
    return '播放失敗：$e';
  }

  @override
  String get libraryPreferred => '目前首選';

  @override
  String get libraryPreparingDownloads => '正在準備下載';

  @override
  String get libraryPrevious => '上一張';

  @override
  String get libraryPreviousPage => '上一頁';

  @override
  String libraryQueuedTracksForDownload(Object accepted) {
    return '已加入 $accepted 首至下載佇列';
  }

  @override
  String get libraryRate => '評分';

  @override
  String get libraryRecentlyAdded => '最近新增';

  @override
  String get libraryRecordingId => '錄音 ID';

  @override
  String get libraryRefresh => '重新統計';

  @override
  String get libraryReleaseId => '專輯 ID';

  @override
  String get libraryRemove => '建議移除';

  @override
  String get libraryRemoveArtwork => '移除封面';

  @override
  String libraryRemovedLowerQualityCopiesFrom(Object count) {
    return '已從媒體庫移除 $count 個低音質副本（保留磁碟檔案）';
  }

  @override
  String get libraryRestoreFromBackup => '從備份還原';

  @override
  String get libraryRestoredFromBackup => '已從備份還原';

  @override
  String libraryRestoredFromBackup2(Object backupPath) {
    return '已從備份還原：$backupPath';
  }

  @override
  String get libraryReturnToTheLibraryTo => '可返回媒體庫切換音樂來源。';

  @override
  String get libraryRevertToFileTags => '還原為檔案標籤';

  @override
  String get libraryRevertedToFileTags => '已還原為檔案中的標籤';

  @override
  String librarySaveFailed(Object e) {
    return '儲存失敗：$e';
  }

  @override
  String get librarySaveToLibraryOnly => '僅儲存至媒體庫';

  @override
  String get librarySaveToLibraryOnlyChanges =>
      '「僅儲存至媒體庫」只改變顯示內容，不修改檔案；留空的欄位不會覆蓋檔案原值。';

  @override
  String librarySavedTagsForSongsTo(Object count) {
    return '已將 $count 首歌的標籤儲存至媒體庫（未修改檔案）';
  }

  @override
  String get librarySavedToLibraryFileUnchanged => '已儲存至媒體庫（未修改檔案）';

  @override
  String get libraryScan => '掃描';

  @override
  String libraryScanCompleteFilesCheckedUnreadable(
    Object checked,
    Object unreadable,
  ) {
    return '掃描完成：檢查 $checked 個檔案，$unreadable 個無法讀取';
  }

  @override
  String libraryScanFailed(Object error) {
    return '掃描失敗：$error';
  }

  @override
  String get libraryScanFiles => '掃描損壞檔案';

  @override
  String get libraryScanForDamagedFiles => '掃描損壞檔案';

  @override
  String get librarySearchOnlineMusic => '搜尋線上音樂';

  @override
  String get librarySelectASourceToBrowse => '選擇一個音樂來源，依資料夾瀏覽';

  @override
  String get librarySelectAnAlbum => '選擇一張專輯';

  @override
  String librarySelected(Object length) {
    return '已選 $length 首';
  }

  @override
  String get librarySeparateMultipleArtistsWith => '多位藝人請以「 / 」分隔';

  @override
  String get librarySeparateMultipleGenresWith => '多個曲風請以「;」分隔';

  @override
  String libraryShowAllSongs(Object length) {
    return '顯示全部 $length 首';
  }

  @override
  String get libraryShowLess => '收合';

  @override
  String get librarySomeWritesFailed => '部分寫入失敗';

  @override
  String librarySongs(Object trackCount) {
    return '$trackCount 首歌曲';
  }

  @override
  String librarySongs2(Object length) {
    return '$length 首歌曲';
  }

  @override
  String get librarySongs3 => '歌曲';

  @override
  String librarySongs4(Object count) {
    return '$count 首';
  }

  @override
  String librarySongs5(Object count) {
    return '$count 首歌曲';
  }

  @override
  String librarySongsHere(Object trackCount) {
    return '此目錄 $trackCount 首';
  }

  @override
  String librarySongsSelectedEmptyFieldsStay(Object length) {
    return '已選 $length 首歌曲 · 留空欄位保持不變';
  }

  @override
  String librarySort(Object current) {
    return '排序：$current';
  }

  @override
  String get librarySourcesQuality => '來源與音質';

  @override
  String get librarySplit => '拆分';

  @override
  String get librarySplitIntoASeparateTrack => '已拆分為獨立曲目';

  @override
  String get librarySplitIntoSeparateTrack => '拆分為獨立曲目';

  @override
  String get libraryStandardGrid => '標準格線';

  @override
  String libraryStars(Object star) {
    return '$star 星';
  }

  @override
  String librarySucceededFailed(Object success, Object failed) {
    return '成功 $success 首，失敗 $failed 首。';
  }

  @override
  String get librarySupportsMp3FlacM4aAac =>
      '支援 MP3、FLAC、M4A/AAC、OGG/Opus。遠端音樂來源與 WAV/APE 等格式無法寫回檔案。';

  @override
  String get librarySuspectedFakeLossless => '疑似假無損';

  @override
  String get librarySwitchLibrarySource => '切換媒體庫來源';

  @override
  String get libraryTapTheHeartOnAny => '在歌曲列或正在播放頁面點一下愛心';

  @override
  String get libraryTheLastScanFoundNo => '上一輪掃描未發現損壞或無法讀取的檔案。原始檔案變動後可重新掃描。';

  @override
  String get libraryThisChangesTheAudioFile =>
      '此步驟會修改音訊檔案本身，不只是修改媒體庫。\n\n寫入前會在同資料夾建立 <檔名>.lekis-tags-backup.json 備份原始標籤；寫入採用暫存檔安全替換，失敗時自動還原。';

  @override
  String libraryThisQueuesTheLikedSongs(Object total) {
    return '將把 $total 首最愛歌曲加入下載佇列，已在本機的曲目將自動略過。';
  }

  @override
  String get libraryTrack => '曲目編號';

  @override
  String libraryTrack2(Object id, Object errorKind) {
    return '曲目 #$id · $errorKind';
  }

  @override
  String libraryTrack3(Object error) {
    return '曲目編號：$error';
  }

  @override
  String get libraryTrackMustBeN1N9999 => '曲目編號必須為 1~9999';

  @override
  String libraryTrackRestoredFromBackup(Object id) {
    return '曲目 #$id · 已從備份還原';
  }

  @override
  String get libraryTrackSources => '曲目來源';

  @override
  String libraryTrackWritten(Object id) {
    return '曲目 #$id · 寫入成功';
  }

  @override
  String libraryTracks(Object trackCount) {
    return '$trackCount 首曲目';
  }

  @override
  String libraryTracksInLibrary(Object tracks) {
    return '媒體庫共 $tracks 首曲目';
  }

  @override
  String get libraryTryAgain => '重試';

  @override
  String get libraryUndo => '復原';

  @override
  String get libraryUnknownTitle => '未知標題';

  @override
  String get libraryUnlike => '取消最愛';

  @override
  String get libraryUnreachable => '目前無法連線';

  @override
  String get libraryUnreadableFiles => '損壞 / 無法讀取';

  @override
  String libraryView(Object current) {
    return '顯示方式：$current';
  }

  @override
  String libraryWillRemoveLowerQualityCopies(Object length, Object totalBytes) {
    return '將移除以下 $length 個低音質版本（約 $totalBytes）：';
  }

  @override
  String get libraryWrite => '確認寫入';

  @override
  String get libraryWriteFailed => '寫入失敗';

  @override
  String get libraryWriteFailed2 => '寫入失敗';

  @override
  String get libraryWriteToAudioFile => '寫入音訊檔案？';

  @override
  String get libraryWriteToFile => '寫入檔案';

  @override
  String get libraryWrittenToFile => '已寫入檔案';

  @override
  String libraryYear(Object error) {
    return '年份：$error';
  }

  @override
  String get libraryYearMustBeN1000N9999 => '年份必須為 1000~9999';

  @override
  String get libraryYourLibraryIsEmpty => '媒體庫目前是空的';

  @override
  String librarytext(Object failed, Object detail) {
    return '$failed：$detail';
  }

  @override
  String miniPlayerMuteScrollToAdjust(Object volume) {
    return '靜音 · $volume%（滾輪調整音量）';
  }

  @override
  String get miniPlayerRemoveFromLiked => '取消最愛';

  @override
  String get miniPlayerShowPanoramicCover => '展開封面全景';

  @override
  String get miniPlayerShowSquareCover => '切回方形封面';

  @override
  String get miniPlayerUnmuteScrollToAdjust => '取消靜音（滾輪調整音量）';

  @override
  String get nowPlayingAiTranslateLyricsHoldFor => 'AI 翻譯歌詞（長按選擇語言 / 設定）';

  @override
  String nowPlayingAiTranslationFailedConfigureIn(Object reason) {
    return 'AI 翻譯失敗（可在設定 → 進階 → AI 歌詞翻譯 中設定）：$reason';
  }

  @override
  String get nowPlayingAlbumOptional => '專輯（選填）';

  @override
  String get nowPlayingAlsoApplyToTheEntire => '同時套用至整張專輯';

  @override
  String get nowPlayingApply => '套用';

  @override
  String get nowPlayingArtistOptional => '藝人（選填）';

  @override
  String nowPlayingArtworkSearchFailed(Object e) {
    return '封面搜尋失敗：$e';
  }

  @override
  String get nowPlayingBackToArtwork => '返回封面';

  @override
  String get nowPlayingBackToCurrent => '回到目前曲目';

  @override
  String get nowPlayingBackToStandardPlayer => '返回標準播放頁';

  @override
  String get nowPlayingBacking => '和聲';

  @override
  String get nowPlayingChangeAudioSource => '手動切換來源';

  @override
  String nowPlayingChars(Object length) {
    return '$length 字元';
  }

  @override
  String get nowPlayingChooseAnArtist => '選擇藝人';

  @override
  String get nowPlayingChorus => '合唱';

  @override
  String nowPlayingCopyFailed(Object e) {
    return '複製失敗：$e';
  }

  @override
  String get nowPlayingCopyLyrics => '複製歌詞';

  @override
  String get nowPlayingCopyTrackInfo => '複製曲目資訊';

  @override
  String get nowPlayingCouldNotLoadLyricsVersions => '無法讀取歌詞版本，請重試。';

  @override
  String get nowPlayingCouldNotSwitchLyricsPlease => '切換歌詞失敗，請重試。';

  @override
  String get nowPlayingCoverArt => '封面';

  @override
  String get nowPlayingCoverWall => '封面牆';

  @override
  String get nowPlayingCurrentCoverSet => '目前已有封面';

  @override
  String get nowPlayingEditArtwork => '編輯封面';

  @override
  String get nowPlayingEditLyrics => '編輯歌詞';

  @override
  String get nowPlayingEmbedded => '內嵌歌詞';

  @override
  String get nowPlayingExclusiveModeBypassesTheSystem => '獨佔模式：繞過系統混音';

  @override
  String get nowPlayingExistingVersions => '現有版本';

  @override
  String nowPlayingFailedToAdjustLyricsOffset(Object e) {
    return '調整歌詞偏移失敗：$e';
  }

  @override
  String nowPlayingFailedToCopyLyrics(Object e) {
    return '複製歌詞失敗：$e';
  }

  @override
  String get nowPlayingFailedToLoadCoverWall => '封面牆載入失敗';

  @override
  String nowPlayingFailedToOpenArtist(Object error) {
    return '開啟藝人失敗：$error';
  }

  @override
  String get nowPlayingFetchEditArtwork => '補全與編輯封面';

  @override
  String get nowPlayingFindLyricsVersions => '尋找歌詞版本';

  @override
  String get nowPlayingFormat => '格式';

  @override
  String get nowPlayingGlobalOffset => '整體偏移';

  @override
  String get nowPlayingHideAiTranslationHoldFor => '隱藏 AI 翻譯（長按開啟選單）';

  @override
  String get nowPlayingHideCoverWall => '隱藏封面牆';

  @override
  String get nowPlayingImageUrl => '圖片連結';

  @override
  String get nowPlayingLyricsAreNotSyncedWith => '歌詞未與播放同步';

  @override
  String get nowPlayingLyricsContent => '歌詞內容';

  @override
  String get nowPlayingLyricsContentCannotBeEmpty => '歌詞內容不可為空';

  @override
  String get nowPlayingLyricsCopied => '已複製歌詞';

  @override
  String get nowPlayingLyricsLookupFailedCheckYour => '歌詞尋找失敗，請檢查網路後重試。';

  @override
  String get nowPlayingLyricsN0N5sEarlier => '歌詞提前 0.5 秒';

  @override
  String get nowPlayingLyricsN0N5sLater => '歌詞延後 0.5 秒';

  @override
  String nowPlayingLyricsOffset(Object label) {
    return '歌詞偏移 $label';
  }

  @override
  String get nowPlayingLyricsPreview => '歌詞預覽';

  @override
  String get nowPlayingLyricsSourceIsBusyPlease => '歌詞來源暫時限流，請稍後重試。';

  @override
  String get nowPlayingLyricsVersionsRefreshedYourCurrent => '歌詞版本已更新，目前選擇已保留。';

  @override
  String get nowPlayingLyricsWillAppearOncePlayback => '開始播放後會在這裡顯示歌詞';

  @override
  String get nowPlayingManual => '手動編輯';

  @override
  String get nowPlayingMoreActions => '更多操作';

  @override
  String get nowPlayingN00N01N00FirstLine => '[00:01.00]第一句\n[00:05.00]第二句';

  @override
  String get nowPlayingNetease => '網易雲';

  @override
  String nowPlayingNext(Object text) {
    return '下一句 · $text';
  }

  @override
  String get nowPlayingNext2 => '下一首';

  @override
  String get nowPlayingNoAlbumsInLibraryYet => '媒體庫中尚無專輯';

  @override
  String get nowPlayingNoAutomaticMatchSelectA => '找不到可自動套用的歌詞；若有候選項目，請於下方選擇。';

  @override
  String get nowPlayingNoCoverYet => '目前缺少封面';

  @override
  String get nowPlayingNoEnabledSourcePlugins => '沒有已啟用的音樂來源外掛';

  @override
  String get nowPlayingNoLyricsForThisTrack => '這首歌目前沒有歌詞';

  @override
  String get nowPlayingNoLyricsSelectedCheckAvailable => '尚未選用歌詞，可檢視候選版本或重新搜尋。';

  @override
  String get nowPlayingNoMatchingCoversFoundTry =>
      '找不到符合的線上封面，請試著調整關鍵字或上傳本機圖片。';

  @override
  String get nowPlayingNoMatchingVersions => '沒有符合條件的版本';

  @override
  String get nowPlayingNoPlayableMatches => '沒有可播放的候選項目';

  @override
  String get nowPlayingNowPlaying => '正在播放';

  @override
  String get nowPlayingOnline => '線上歌詞';

  @override
  String get nowPlayingPasteImageUrl => '貼上圖片連結';

  @override
  String get nowPlayingPasteLrcEnhancedLrcTtml =>
      '貼上 LRC / 增強 LRC / TTML，或直接輸入純文字。儲存後將作為「手動」版本立即生效。';

  @override
  String get nowPlayingPlainText => '純文字';

  @override
  String nowPlayingPlayAlbum(Object title) {
    return '播放專輯 $title';
  }

  @override
  String get nowPlayingPositiveValuesMakeLyricsAppear =>
      '正值讓歌詞提前出現，與 LRC 的 [offset:] 規則一致。';

  @override
  String get nowPlayingPreview => '試聽';

  @override
  String get nowPlayingPreviewArtwork => '預覽封面';

  @override
  String get nowPlayingPreviewLyrics => '預覽歌詞';

  @override
  String get nowPlayingPreviewing => '試聽中';

  @override
  String get nowPlayingPrevious => '上一首';

  @override
  String nowPlayingQueue(Object queueLength) {
    return '播放佇列（$queueLength 首）';
  }

  @override
  String nowPlayingRateStars(Object rating) {
    return '評分（$rating 星）';
  }

  @override
  String nowPlayingRatingStars(Object rating) {
    return '評分：$rating 星';
  }

  @override
  String get nowPlayingReTranslate => '重新翻譯';

  @override
  String get nowPlayingRememberSource => '記住此來源';

  @override
  String get nowPlayingResetLyricsOffset => '重設歌詞偏移';

  @override
  String get nowPlayingRetryLookup => '重新尋找';

  @override
  String get nowPlayingSavedSource => '已記住的來源';

  @override
  String get nowPlayingSearchByTitleAndArtist => '依歌名與藝人搜尋';

  @override
  String get nowPlayingSearchFailedRetry => '搜尋失敗，重試';

  @override
  String get nowPlayingSearchOnlineCovers => '線上搜尋封面';

  @override
  String get nowPlayingSearchOnlineCoversUploadA =>
      '搜尋線上高畫質封面、上傳本機圖片或貼上連結。僅寫入本機快取，不更動原始音訊檔案。';

  @override
  String get nowPlayingSearchVersions => '搜尋版本';

  @override
  String get nowPlayingSearchingForLyrics => '正在尋找歌詞…';

  @override
  String get nowPlayingShowAiTranslationHoldFor => '顯示 AI 翻譯（長按開啟選單）';

  @override
  String get nowPlayingSidecar => '同名檔案';

  @override
  String get nowPlayingSomethingWentWrongWhileFetching => '尋找歌詞時發生錯誤';

  @override
  String get nowPlayingSongTitle => '歌名';

  @override
  String nowPlayingSpeedABLoopChapters(Object speedTag) {
    return '倍速（$speedTag×）/ A-B 重複 / 章節';
  }

  @override
  String get nowPlayingSpeedABLoopChapters2 => '倍速 / A-B 重複 / 章節';

  @override
  String get nowPlayingSpeedPlaybackToolsTapTo => '倍速與播放工具（點選調整倍速、跳過靜音或檢視章節）';

  @override
  String get nowPlayingTapToPlayOrPause => '輕點播放或暫停，左右滑動切換歌曲，長按開啟播放佇列';

  @override
  String get nowPlayingThisLyricsVersionCannotBe => '無法預覽此歌詞版本。';

  @override
  String get nowPlayingTitle => '歌曲名稱';

  @override
  String get nowPlayingTitleOrArtist => '歌名或藝人';

  @override
  String get nowPlayingTrackDial => '曲目刻度';

  @override
  String get nowPlayingTrackInfoCopied => '已複製曲目資訊';

  @override
  String nowPlayingTrackSource(Object quality) {
    return '檢視曲目來源：$quality';
  }

  @override
  String nowPlayingTranslatedCached(Object model) {
    return '翻譯完成（$model，已快取）';
  }

  @override
  String get nowPlayingTranslationSettings => 'AI 翻譯設定…';

  @override
  String get nowPlayingUploadImage => '上傳本機圖片';

  @override
  String get nowPlayingUseDefault => '還原預設';

  @override
  String get nowPlayingUseThisCover => '使用這張封面';

  @override
  String nowPlayingViewAlbum(Object album) {
    return '檢視專輯 $album';
  }

  @override
  String nowPlayingViewArtist(Object artistNames) {
    return '檢視藝人 $artistNames';
  }

  @override
  String get nowPlayingViewSources => '檢視來源';

  @override
  String get nowPlayingWordByWord => '逐字';

  @override
  String get playerAddToQueue => '加入播放佇列';

  @override
  String get playerAfterCurrent => '目前之後';

  @override
  String get playerCheckingQueue => '正在檢查佇列';

  @override
  String get playerClearFilter => '清除篩選';

  @override
  String get playerClearQueue => '清空佇列';

  @override
  String get playerClearTheQueue => '清空播放佇列？';

  @override
  String get playerClearUpcoming => '清除待播曲目';

  @override
  String get playerClearUpcomingTracks => '清除待播曲目？';

  @override
  String playerClearedWithFailures(Object failed) {
    return '已清除，$failed 首失敗';
  }

  @override
  String get playerCloseQueue => '關閉播放佇列';

  @override
  String playerCopiedFirstOfTracks(Object limit, Object length) {
    return '已複製前 $limit 首（共 $length 首）';
  }

  @override
  String playerCopiedQueueTracks(Object length) {
    return '已複製佇列（$length 首）';
  }

  @override
  String get playerCopyQueue => '複製佇列';

  @override
  String get playerCouldNotOpenTheVideo => '視訊暫時無法開啟，請稍後再試';

  @override
  String get playerCouldntAddToQueue => '無法加入播放佇列';

  @override
  String playerCustom(Object displayLabel) {
    return '自訂（$displayLabel）…';
  }

  @override
  String get playerCustomDuration => '自訂時長…';

  @override
  String get playerCustomSleepTimer => '自訂睡眠定時';

  @override
  String get playerDeleted => '（已刪除）';

  @override
  String get playerDisableExclusiveMode => '關閉獨佔模式';

  @override
  String get playerDragToReorder => '拖曳排序';

  @override
  String get playerDurationMinutesN1N480 => '定時時長（分鐘，1–480）';

  @override
  String get playerEnableExclusiveMode => '開啟獨佔模式';

  @override
  String get playerEnableSmartShuffle => '開啟智慧隨機';

  @override
  String get playerEndOfTrack => '播完這首';

  @override
  String get playerExtendN15Min => '再延長 15 分鐘';

  @override
  String get playerExtendN5Min => '再延長 5 分鐘';

  @override
  String playerFailedToCheckQueue(Object e) {
    return '檢查佇列失敗：$e';
  }

  @override
  String playerFailedToClearQueue(Object e) {
    return '清除佇列失敗：$e';
  }

  @override
  String playerFailedToCopyQueue(Object e) {
    return '複製佇列失敗：$e';
  }

  @override
  String get playerFailedToLoadQueue => '佇列載入失敗';

  @override
  String get playerFailedToLoadQueueRetry => '佇列載入失敗，重試';

  @override
  String playerFailedToOpenAlbum(Object e) {
    return '開啟專輯失敗：$e';
  }

  @override
  String playerFailedToOpenArtist(Object e) {
    return '開啟藝人失敗：$e';
  }

  @override
  String playerFailedToReadQueue(Object error) {
    return '讀取佇列失敗：$error';
  }

  @override
  String playerFailedToSavePlaylist(Object e) {
    return '儲存播放清單失敗：$e';
  }

  @override
  String playerFailedToShuffleQueue(Object e) {
    return '打亂佇列失敗：$e';
  }

  @override
  String get playerFailedToSwitchOutputDevice => '切換輸出裝置失敗';

  @override
  String get playerFailedToSwitchOutputMode => '切換輸出模式失敗';

  @override
  String get playerFilterQueue => '篩選佇列';

  @override
  String get playerFindInQueue => '在佇列中尋找';

  @override
  String get playerForwardN30Seconds => '快轉 30 秒';

  @override
  String get playerFullscreenStageF11 => '全螢幕舞台 (F11)';

  @override
  String get playerJumpToNowPlaying => '定位至正在播放';

  @override
  String playerM(Object minutes) {
    return '$minutes 分';
  }

  @override
  String playerMin(Object mins) {
    return '$mins 分鐘';
  }

  @override
  String get playerMin2 => '分鐘';

  @override
  String playerMin3(Object m) {
    return '$m 分鐘';
  }

  @override
  String get playerMiniPlayerTapToOpen => '迷你播放器，輕點開啟正在播放，左右滑動切換歌曲';

  @override
  String get playerMoveDown => '下移';

  @override
  String get playerMoveToBottom => '移至底部';

  @override
  String get playerMoveToNext => '移至下一首';

  @override
  String get playerMoveToTop => '移至頂部';

  @override
  String get playerMoveUp => '上移';

  @override
  String get playerN15Min => '15 分鐘';

  @override
  String get playerN30Min => '30 分鐘';

  @override
  String get playerN60Min => '60 分鐘';

  @override
  String get playerN90Min => '90 分鐘';

  @override
  String get playerNoDuplicateQueueTracks => '佇列中沒有重複曲目';

  @override
  String get playerNoMatchingTracks => '沒有符合的曲目';

  @override
  String get playerNoTracksCouldBeSaved => '沒有可儲存的曲目';

  @override
  String get playerNoUpcomingTracks => '沒有待播曲目';

  @override
  String get playerNoVideoForThisTrack => '這首歌沒有視訊';

  @override
  String get playerNotEnoughUpcomingTracks => '沒有足夠的待播曲目';

  @override
  String get playerOpenInBrowser => '在瀏覽器中開啟';

  @override
  String get playerOpenNowPlaying => '開啟播放頁';

  @override
  String get playerOpenVideoInBrowser => '在瀏覽器開啟視訊';

  @override
  String get playerPlayNext => '下一首播放';

  @override
  String get playerPlaybackProgress => '播放進度';

  @override
  String get playerQueueActions => '佇列操作';

  @override
  String get playerQueueChangedSelectTheTrack => '佇列已變動，請重新選擇曲目';

  @override
  String get playerQueueInfo => '佇列資訊';

  @override
  String get playerQueueIsEmpty => '佇列為空';

  @override
  String get playerRandomShuffleTapToTurn => '純隨機（點選關閉）';

  @override
  String get playerRemoveDuplicateTracks => '移除重複曲目？';

  @override
  String get playerRemoveFromQueue => '從佇列移除';

  @override
  String playerRemovedDuplicateEntries(Object removed) {
    return '已移除 $removed 個重複項目';
  }

  @override
  String playerRemovedFailed(Object removed, Object failed) {
    return '已移除 $removed 個，$failed 個失敗';
  }

  @override
  String get playerRepeatAll => '清單循環';

  @override
  String get playerRepeatAllTapForRepeat => '清單循環（點選切換單曲循環）';

  @override
  String get playerRepeatOneTapToTurn => '單曲循環（點選關閉）';

  @override
  String get playerReplayN10Seconds => '倒轉 10 秒';

  @override
  String playerSavedTracksTo(Object saved, Object name) {
    return '已儲存 $saved 首至播放清單「$name」';
  }

  @override
  String playerSavedTracksToFailed(Object saved, Object name, Object failed) {
    return '已儲存 $saved 首至播放清單「$name」，$failed 首失敗';
  }

  @override
  String get playerShuffle => '打亂順序';

  @override
  String get playerShuffleUpcoming => '打亂待播曲目';

  @override
  String get playerShuffleUpcomingTracks => '打亂待播曲目？';

  @override
  String playerShuffledTracks(Object count) {
    return '已打亂 $count 首';
  }

  @override
  String playerShuffledWithFailures(Object failed) {
    return '已打亂，$failed 首失敗';
  }

  @override
  String playerSleepTimer(Object displayLabel) {
    return '睡眠定時：$displayLabel';
  }

  @override
  String get playerSleepTimer2 => '睡眠定時';

  @override
  String playerSleepTimerAboutMinLeft(Object displayLabel, Object minutes) {
    return '睡眠定時：$displayLabel（約剩餘 $minutes 分鐘）';
  }

  @override
  String get playerSmartShuffleTapForRandom => '智慧隨機（點選切換純隨機）';

  @override
  String get playerStart => '開始定時';

  @override
  String get playerSystemDefault => '跟隨系統預設';

  @override
  String get playerTheInAppPlayerIs => '應用程式內播放器無法使用，已改用瀏覽器開啟';

  @override
  String get playerTheQueueAndCurrentPlayback => '佇列與目前播放都會停止。';

  @override
  String playerThisRandomlyReordersTheTracks(Object count) {
    return '將隨機重排目前曲目之後的 $count 首，目前播放不會中斷。';
  }

  @override
  String playerThisRemovesDuplicateEntriesKeeping(Object length) {
    return '將移除 $length 個重複項目，每首曲目僅保留首次出現；正在播放的曲目不會被移除。';
  }

  @override
  String playerThisRemovesTheTracksAfter(Object count) {
    return '將移除目前曲目之後的 $count 首，目前播放不會停止。';
  }

  @override
  String get playerThisTrackHasNoAlbum => '這首歌沒有關聯專輯';

  @override
  String get playerTotalTime => '總時長';

  @override
  String get playerTotalTracks => '總曲目';

  @override
  String playerTracks(Object total) {
    return '$total 首';
  }

  @override
  String playerTracks2(Object upcoming, Object upcomingMs) {
    return '$upcoming 首 · $upcomingMs';
  }

  @override
  String playerTracks3(Object length) {
    return '$length 首';
  }

  @override
  String get playerUpcomingTracksCleared => '已清除待播曲目';

  @override
  String get playerVideoOpenedInTheApp => '已在應用程式內開啟視訊';

  @override
  String playerVolume(Object v) {
    return '音量 $v%';
  }

  @override
  String get playerWatchVideo => '觀看視訊';

  @override
  String get playlistAutoDetect => '自動辨識';

  @override
  String get playlistBetween => '介於';

  @override
  String get playlistBitDepth => '位元深度';

  @override
  String get playlistBitrateKbps => '位元率（kbps）';

  @override
  String get playlistChooseAFileOrPaste => '請先選擇檔案或貼上匯出內容';

  @override
  String get playlistChooseFile2 => '選擇匯出檔案';

  @override
  String get playlistCodec => '編碼格式';

  @override
  String get playlistContains => '包含';

  @override
  String playlistCouldntLoadRules(Object e) {
    return '規則載入失敗：$e';
  }

  @override
  String playlistCouldntReadFile(Object e) {
    return '讀取檔案失敗：$e';
  }

  @override
  String get playlistDateAdded => '加入時間';

  @override
  String playlistDeselectListedEntries(Object visibleCount) {
    return '取消選取目前 $visibleCount 項';
  }

  @override
  String get playlistDoesNotContain => '不包含';

  @override
  String get playlistDurationMs => '時長（毫秒）';

  @override
  String get playlistEditFullPlaylist => '編輯完整播放清單';

  @override
  String get playlistEquals => '等於';

  @override
  String get playlistExportFormat2 => '匯出格式';

  @override
  String playlistFailedToReadFile(Object e) {
    return '讀取檔案失敗：$e';
  }

  @override
  String get playlistFallbackPlaylistNameForCsv => '預設播放清單名稱（用於 CSV 或無標題時）';

  @override
  String get playlistFolderActions => '資料夾操作';

  @override
  String get playlistGreaterOrEqual => '大於等於';

  @override
  String get playlistGreaterThan => '大於';

  @override
  String get playlistImportComplete => '播放清單匯入完成';

  @override
  String get playlistImportItunesSpotify => '匯入 iTunes / Spotify';

  @override
  String get playlistImportItunesSpotifyPlaylists => '匯入 iTunes / Spotify 播放清單';

  @override
  String playlistImportedPlaylistSMatchedTracks(
    Object length,
    Object totalMatched,
    Object totalTracks,
    Object overallRate,
  ) {
    return '已匯入 $length 張播放清單，共比對成功 $totalMatched / $totalTracks 首（$overallRate%）。';
  }

  @override
  String get playlistIn => '屬於';

  @override
  String get playlistLastPlayed => '最近播放';

  @override
  String get playlistLessOrEqual => '小於等於';

  @override
  String get playlistLessThan => '小於';

  @override
  String get playlistLoved => '最愛';

  @override
  String get playlistMatchImport => '開始比對並匯入';

  @override
  String get playlistMatchesTracksAgainstYourLibrary =>
      '依曲名、藝人、專輯與時長自動比對本機媒體庫，支援 iTunes Library XML、Spotify Playlist JSON 與 Exportify CSV。';

  @override
  String get playlistMatching => '正在比對…';

  @override
  String playlistMergedFailed(Object added, Object failed) {
    return '已合併 $added 首，$failed 首失敗';
  }

  @override
  String playlistMergedTracks(Object added) {
    return '已合併 $added 首曲目';
  }

  @override
  String get playlistMoveToFolder => '移至資料夾';

  @override
  String get playlistNewFolder => '新增資料夾';

  @override
  String get playlistNewPlaylistFolder => '新增播放清單資料夾';

  @override
  String get playlistNoPlaylistsInThisFolder => '資料夾內尚無播放清單';

  @override
  String get playlistNotEquals => '不等於';

  @override
  String get playlistNotIn => '不屬於';

  @override
  String get playlistOnlineCollections => '線上播放清單與排行榜';

  @override
  String get playlistOpenFirstPlaylist => '檢視第一張播放清單';

  @override
  String get playlistPasteClipboard => '貼上剪貼簿';

  @override
  String get playlistPickAXmlJsonCsv => '可選擇 .xml / .json / .csv 檔案，或直接貼上文字…';

  @override
  String get playlistPickItunesSpotifyExportFile => '選擇 iTunes / Spotify 匯出檔案';

  @override
  String get playlistPlayCount => '播放次數';

  @override
  String get playlistQualityScore => '音質分數';

  @override
  String get playlistRating => '評分';

  @override
  String playlistRemovedEntries(Object removed) {
    return '已移除 $removed 個項目';
  }

  @override
  String playlistRemovedMissingEntries(Object removed) {
    return '已移除 $removed 個缺失項目';
  }

  @override
  String get playlistRenameFolder => '重新命名資料夾';

  @override
  String get playlistRootNoFolder => '根目錄（移出資料夾）';

  @override
  String get playlistSampleRateHz => '取樣率（Hz）';

  @override
  String playlistSavedTracksTo(Object saved, Object name) {
    return '已儲存 $saved 首至「$name」';
  }

  @override
  String playlistSavedTracksToFailed(Object saved, Object name, Object failed) {
    return '已儲存 $saved 首至「$name」，$failed 首失敗';
  }

  @override
  String playlistSelectAllListedEntries(Object visibleCount) {
    return '全選目前 $visibleCount 項';
  }

  @override
  String playlistSelected(Object count) {
    return '已選 $count 首';
  }

  @override
  String playlistUnmatched(Object length) {
    return '未比對到的曲目（$length 首）：';
  }

  @override
  String get pluginAllInstalledPluginsAreUp => '所有已安裝的外掛均為最新版本。';

  @override
  String get pluginAllowAndroidExtension => '允許執行 Android 擴充功能';

  @override
  String pluginAllowRunning(Object program) {
    return '允許啟動 $program';
  }

  @override
  String get pluginAndroidNativeExtension => 'Android 原生擴充功能';

  @override
  String get pluginBack => '返回編輯';

  @override
  String get pluginBrowseSource => '瀏覽音樂來源';

  @override
  String get pluginBrowseSourceCatalogs => '瀏覽音樂來源目錄';

  @override
  String pluginCheckFailed(Object error) {
    return '檢查失敗：$error';
  }

  @override
  String get pluginCheckPluginUpdates => '檢查外掛更新';

  @override
  String get pluginCheckingCatalogVersions => '正在比對外掛目錄版本…';

  @override
  String get pluginClipboardIsEmpty => '剪貼簿為空';

  @override
  String get pluginConfirmImport => '確認匯入';

  @override
  String get pluginCopiedLekisRuleShareCode => '已複製 lekis://rule/ 分享碼';

  @override
  String get pluginCopiedRuleJson => '已複製規則 JSON';

  @override
  String get pluginCopyRuleJson => '複製規則 JSON';

  @override
  String get pluginCopyShareCode => '複製分享碼';

  @override
  String get pluginCreateDeclarativeRule => '新增宣告式規則';

  @override
  String get pluginDeclarativeRule => '宣告式規則';

  @override
  String get pluginDeclarativeRulesRunZeroArbitrary =>
      '宣告式規則僅解析 JSON 與正規表達式，不執行任意程式碼，且所有請求皆嚴格受下方 HTTPS 網域白名單限制。';

  @override
  String get pluginDesktopOnlyInstallTheProgram =>
      '僅限桌面端。請先安裝此程式；允許後，程式可存取本機檔案與網路。';

  @override
  String get pluginEd25519Signed => 'Ed25519 簽章有效';

  @override
  String get pluginEditRule => '編輯規則';

  @override
  String get pluginEnableAMusicSourceIn => '在外掛設定中啟用音樂來源後，即可於此瀏覽。';

  @override
  String get pluginEnterASongOrArtist => '輸入測試歌名或藝人…';

  @override
  String get pluginFormatJson => '格式化 JSON';

  @override
  String get pluginImportCommunityRule => '匯入社群規則';

  @override
  String get pluginInstalledImportWillOverwrite => '已安裝，匯入將會覆蓋更新';

  @override
  String get pluginInvalidSignature => '簽章驗證失敗';

  @override
  String get pluginLoadMore => '載入更多';

  @override
  String get pluginMetadata => '中繼資料';

  @override
  String get pluginMygoCompatibilitySearchPublicCollections =>
      'MyGO 相容外掛：支援搜尋、公開內容瀏覽與直接音訊播放。暫不支援網頁登入、遠端播放與背景轉碼。';

  @override
  String get pluginNativeCodeHasTheSame =>
      '擴充程式碼與應用程式擁有相同權限，可存取應用程式資料與網路，不受外掛網域限制。請僅允許你信任的外掛。關閉後將阻擋後續呼叫，但已在執行的程式碼可能仍會繼續。';

  @override
  String get pluginNoCodeTheme => '無程式碼（佈景主題）';

  @override
  String get pluginNoMusicHereYet => '尚無內容';

  @override
  String get pluginNoTracksMatched => '沒有比對到曲目。';

  @override
  String get pluginOpenACollectionFromA => '開啟音樂來源中的播放清單或排行榜即可訂閱。';

  @override
  String get pluginOrEnterATrackId => '或直接輸入曲目 ID 測試串流解析…';

  @override
  String get pluginPasteFromClipboard => '從剪貼簿讀取';

  @override
  String get pluginPasteJsonLekisRuleShare =>
      '貼上 JSON、lekis://rule/ 分享碼或選擇 .json 檔案';

  @override
  String pluginPasteThePublisherN32Byte(Object name) {
    return '輸入外掛發布者的 32 位元組 Ed25519 公鑰（Base64），驗證 $name 的清單未被竄改。';
  }

  @override
  String get pluginPickJsonFile => '選擇 .json 檔案';

  @override
  String get pluginPlaylistImporter => '播放清單匯入';

  @override
  String get pluginPreviewPermissions => '解析並預覽權限';

  @override
  String get pluginRecheck => '重新檢查';

  @override
  String get pluginRefreshCollection => '重新整理目錄';

  @override
  String pluginResultsTracksMs(Object length, Object latencyMs) {
    return '搜尋結果：$length 首（$latencyMs ms）';
  }

  @override
  String get pluginRetryLoadingProcessPermission => '重試讀取程式權限';

  @override
  String get pluginRule => '宣告式規則';

  @override
  String get pluginRuleDraft => '規則草稿';

  @override
  String get pluginRuleJsonLekisRuleShare =>
      '規則 JSON / lekis://rule/... 分享碼 / HTTPS .json 連結';

  @override
  String get pluginRunSearchTest => '執行搜尋測試';

  @override
  String get pluginRunsReadOnlySearchAnd => '僅在記憶體中測試搜尋與播放位址權限驗證，不會向媒體庫寫入任何曲目。';

  @override
  String get pluginScrobbler => '聆聽紀錄';

  @override
  String get pluginSearchTestFailed => '搜尋測試失敗';

  @override
  String get pluginSignatureDidNotMatchUnsigned => '簽章驗證未通過（未簽章或公鑰不符）。';

  @override
  String get pluginSignatureValidForThisPublic => '簽章驗證通過：與此受信任公鑰相符。';

  @override
  String get pluginSignedUnverifiedKey => '含簽章（待驗證公鑰）';

  @override
  String get pluginSource => '音樂來源';

  @override
  String get pluginSourceDisabledOrRemoved => '音樂來源未啟用或已移除';

  @override
  String get pluginStreamResolutionFailed => '播放位址解析失敗';

  @override
  String get pluginStreamUrlVerified => '播放位址驗證通過';

  @override
  String get pluginSubscriptions => '我的訂閱';

  @override
  String get pluginSupportsHttpsCatalogJsonIndex =>
      '支援 HTTPS catalog.json / index.json，或直接輸入 GitHub 儲存庫 owner/repo';

  @override
  String get pluginTestRule => '測試規則';

  @override
  String get pluginTestSource => '測試來源';

  @override
  String get pluginTestStream => '測試串流';

  @override
  String get pluginUnsigned => '未簽章';

  @override
  String get pluginUpdate => '更新';

  @override
  String get pluginUpdateUrlMustBeHttps => '更新連結必須為有效的 HTTPS 位址';

  @override
  String get pluginValidateSave => '驗證並儲存';

  @override
  String pluginVerificationFailed(Object e) {
    return '驗證失敗：$e';
  }

  @override
  String get pluginVerify => '驗證';

  @override
  String get pluginVerifyEd25519Signature => '驗證 Ed25519 簽章';

  @override
  String get pluginVideo => '視訊播放';

  @override
  String get pluginVisualizer => '視覺化效果';

  @override
  String podcastDaysAgo(Object days) {
    return '$days 天前';
  }

  @override
  String get podcastDownloadRemoveOffline => '離線下載 / 清理快取';

  @override
  String get podcastDownloadingEpisode => '開始離線下載單集…';

  @override
  String podcastEpisodeDownloadFailed(Object e) {
    return '單集離線操作失敗：$e';
  }

  @override
  String get podcastEpisodeDownloadedForOfflinePlay => '單集離線下載完成';

  @override
  String podcastH(Object hours) {
    return '$hours 小時';
  }

  @override
  String podcastHM(Object hours, Object minutes) {
    return '$hours 小時 $minutes 分';
  }

  @override
  String podcastLeft(Object position) {
    return '剩餘 $position';
  }

  @override
  String podcastM(Object minutes) {
    return '$minutes 分鐘';
  }

  @override
  String get podcastOfflineEpisodeRemoved => '已刪除離線音訊檔案';

  @override
  String podcastPlayed2(Object position) {
    return '聽到 $position';
  }

  @override
  String podcastS(Object seconds) {
    return '$seconds 秒';
  }

  @override
  String get podcastToday => '今天';

  @override
  String get podcastYesterday => '昨天';

  @override
  String get radioChina => '中國';

  @override
  String get radioChinese => '中文';

  @override
  String get radioClearFilters => '清除篩選';

  @override
  String get radioDeleteCustomStation => '刪除自訂電台';

  @override
  String get radioEnglish => '英語';

  @override
  String get radioFrench => '法語';

  @override
  String get radioGerman => '德語';

  @override
  String get radioItalian => '義大利語';

  @override
  String get radioJapanese => '日語';

  @override
  String get radioKorean => '韓語';

  @override
  String get radioOnlyHttpAndHttpsAre => '僅支援 http:// 與 https://；不會儲存任何帳號密碼。';

  @override
  String get radioPortuguese => '葡萄牙語';

  @override
  String get radioRemoveFromFavorites => '取消收藏';

  @override
  String get radioRussian => '俄語';

  @override
  String get radioSpanish => '西班牙語';

  @override
  String get radioSupportsASingleHttpHttps =>
      '支援單一 http/https 串流位址，也支援貼上 M3U / PLS 播放清單。';

  @override
  String get searchAlbumCatalogue => '專輯目錄';

  @override
  String get searchAlbums => '搜尋專輯';

  @override
  String get searchArtist => '藝人';

  @override
  String get searchBrowseSource => '瀏覽音樂來源';

  @override
  String get searchClearAll => '全部清除';

  @override
  String get searchCouldNotOpenLink => '無法開啟連結';

  @override
  String get searchCouldNotRemoveTheCredential => '無法刪除憑證';

  @override
  String get searchCouldNotSaveTheCredential => '無法儲存憑證';

  @override
  String get searchEnterASongArtistOr => '輸入歌名、藝人或歌曲連結。';

  @override
  String get searchEnterAnAlbumArtistAnd => '請輸入專輯、藝人與兩碼地區代碼';

  @override
  String get searchFailedCheckTheToken => '查詢失敗，請檢查權杖、地區或網路。權杖過期後需要更新。';

  @override
  String searchFor(Object name, Object query) {
    return '在 $name 搜尋「$query」';
  }

  @override
  String get searchIn => '搜尋範圍';

  @override
  String get searchMarketEGSg => '地區（如 TW）';

  @override
  String get searchNoAlbumsFound => '找不到專輯';

  @override
  String searchNoResultsFor(Object query) {
    return '找不到「$query」';
  }

  @override
  String get searchOnThisDeviceTheToken => '此裝置上的權杖只會儲存在目前頁面的記憶體中，關閉頁面後即會清除。';

  @override
  String get searchOnlineAlbumCatalogue => '線上專輯目錄';

  @override
  String get searchRecentSearches => '最近搜尋';

  @override
  String searchRemove(Object query) {
    return '移除「$query」';
  }

  @override
  String get searchRemoveToken => '刪除權杖';

  @override
  String get searchReplaceToken => '更新權杖';

  @override
  String get searchSaveSecurely => '安全儲存';

  @override
  String get searchShowMoreResults => '顯示更多結果';

  @override
  String searchShowingFirstResults(Object searchMaxLimit) {
    return '已顯示前 $searchMaxLimit 筆結果';
  }

  @override
  String get searchShuffleAll => '隨機播放';

  @override
  String get searchSongs => '搜尋歌曲';

  @override
  String get searchSongsAlbumsArtists => '歌曲、專輯、藝人';

  @override
  String get searchSourceUnavailable => '音樂來源無法使用';

  @override
  String get searchTryAnotherKeywordOrCheck => '請換一個關鍵字，或檢查拼字是否正確。';

  @override
  String get searchUseForThisSession => '僅用於本次查詢';

  @override
  String get searchYouCanAlsoSearchChinese => '中文名稱也支援拼音搜尋。';

  @override
  String get searchYourLibrary => '搜尋你的媒體庫';

  @override
  String get settingsAPresetWithThisName => '已有同名預設，請更換名稱。';

  @override
  String get settingsAddApi => '新增 API';

  @override
  String get settingsAddCustomApiSource => '新增自訂 API 來源';

  @override
  String get settingsAdvertiseThisDeviceAsA => '開啟後將本機作為區域網路 DLNA 喇叭接收外部投放音訊串流';

  @override
  String get settingsAiLyricsTranslation => 'AI 歌詞翻譯';

  @override
  String get settingsAmber => '琥珀金';

  @override
  String get settingsAndroidCannotExecuteExternalLlama =>
      'Android 暫不支援直接執行外部本機推理元件，建議改用區域網路 Ollama 或 OpenAI 相容介面';

  @override
  String get settingsApiBaseUrl => '介面位址 (Base URL)';

  @override
  String get settingsApiKeyCleared => '已清除 API Key';

  @override
  String get settingsApiKeyNeeded => '需要 API Key';

  @override
  String get settingsApiKeySaved => '已加密儲存 API Key';

  @override
  String get settingsApiKeyToken => 'API Key / Token';

  @override
  String get settingsAppendUnplayedLibraryTracksWhen =>
      '清單播完且未開啟循環時，自動從媒體庫續播相似 / 未聽曲目';

  @override
  String get settingsArtworkApi => '專輯封面來源';

  @override
  String get settingsArtworkProvidersHigherPriorityRuns =>
      '專輯封面提供方優先順序（排前者優先查詢）';

  @override
  String get settingsArtworkSources => '專輯封面來源';

  @override
  String get settingsAssociateMp3FlacM4aWav =>
      '關聯 MP3、FLAC、M4A、WAV、OGG、OPUS、DSF 等音樂格式，點兩下音訊檔案即可直接以月兔播放';

  @override
  String get settingsAuthentication => '驗證方式';

  @override
  String get settingsAutoContinueRadio => '佇列播完自動漫遊續播';

  @override
  String get settingsAutoDeletePlayedPodcasts => 'Podcast 聽完自動清理離線檔案';

  @override
  String get settingsAutoDetectModelsDirApp => '自動偵測（模型目錄 / 程式目錄 / PATH）';

  @override
  String get settingsAutoPlayOnStartup => '啟動時自動播放';

  @override
  String get settingsAutoScanLocalMusicOn => '啟動時自動掃描本機音樂';

  @override
  String get settingsAutomaticallyDiscoverStandardLocalMusic =>
      '啟動後自動偵測本機「音樂」等常見資料夾並增量同步新歌';

  @override
  String get settingsAutomaticallyResumePlaybackAfterRestoring =>
      '開啟應用程式並還原上次播放佇列後自動繼續播放';

  @override
  String settingsBackupRestoreFailed(Object e) {
    return '還原備份失敗：$e';
  }

  @override
  String get settingsBatchExportAllPlaylistsM3u8 => '批次匯出全部播放清單 (.m3u8)';

  @override
  String settingsBatchPlaylistExportFailed(Object e) {
    return '批次匯出失敗：$e';
  }

  @override
  String get settingsBilingualOutput => '雙語對照輸出';

  @override
  String settingsCachedTranslationsAvailableOffline(Object cacheCount) {
    return '已快取 $cacheCount 首歌詞翻譯（離線可直接重複使用）';
  }

  @override
  String get settingsCellularStreamingQuality => '行動網路播放音質';

  @override
  String get settingsCheckTheJsonFormat => '無法讀取 JSON，請檢查格式';

  @override
  String get settingsChooseDirectPlayOrServer =>
      '外出使用行動網路播放 Jellyfin / Emby / Subsonic / Plex 時，選擇直接播放原檔或伺服器端轉碼位元率';

  @override
  String get settingsChooseDirectPlayOrServer2 =>
      '外出使用行動網路播放媒體伺服器時，選擇直接播放原檔或伺服器端轉碼位元率';

  @override
  String get settingsChooseFolderForExportedPlaylists => '選擇儲存播放清單的資料夾';

  @override
  String get settingsCircuitOpen => '暫停重試';

  @override
  String get settingsClearKey => '清除金鑰';

  @override
  String get settingsClearSavedSecret => '清除已儲存的金鑰';

  @override
  String settingsClearedCachedTranslations(Object removed) {
    return '已清空 $removed 筆翻譯快取';
  }

  @override
  String get settingsCommaSeparatedEGHome => '多個名稱請以逗號分隔，例如：Home_5G, Home_2.4G';

  @override
  String settingsConfigureApiKey(Object name) {
    return '設定 $name API Key';
  }

  @override
  String get settingsConnectYourOwnArtworkOr =>
      '接入你自己的專輯封面或歌詞介面；API Key 僅加密儲存在系統鑰匙圈中。';

  @override
  String get settingsCopied2 => '已複製設定';

  @override
  String get settingsCopyJson => '複製 JSON';

  @override
  String get settingsCopyLightweightSettingsJsonTo =>
      '僅複製輕量設定 JSON 至剪貼簿（不含播放清單與播放紀錄）';

  @override
  String get settingsCustomApi => '自訂 API';

  @override
  String get settingsCustomLrclibBaseUrl => '自訂 LRCLIB 鏡像位址';

  @override
  String get settingsCustomLrclibMirrorUrl => 'LRCLIB 自訂鏡像位址';

  @override
  String get settingsDataSaverOnMeteredLow => '計量網路與低電量省流模式';

  @override
  String settingsDeleteAndItsSavedSecret(Object name) {
    return '確定要刪除「$name」及其儲存的金鑰嗎？';
  }

  @override
  String get settingsDeleteCustomApi => '刪除自訂來源';

  @override
  String get settingsDeleteModel => '刪除模型';

  @override
  String settingsDeleted(Object fileName) {
    return '已刪除模型：$fileName';
  }

  @override
  String get settingsDirectImage => 'URL 直接輸出圖片';

  @override
  String get settingsDiscoverAudioInStandardLocal => '主動探索本機音樂與下載目錄中的音訊並同步至媒體庫';

  @override
  String get settingsDlnaReceiverName => 'DLNA 接收端裝置名稱';

  @override
  String settingsDoesNotSupportThisTracks(Object device, Object format) {
    return '$device 不支援此曲格式（$format），此曲改用一般輸出';
  }

  @override
  String get settingsDownload => '開始下載';

  @override
  String settingsDownloadFailed(Object errText) {
    return '模型下載失敗：$errText';
  }

  @override
  String get settingsDownloadOfflineModel => '下載離線模型';

  @override
  String get settingsDownloadStart => '下載並啟動';

  @override
  String get settingsDownloadUrlOptionalMirror => '下載位址（選填鏡像）';

  @override
  String settingsDownloadedStarted(Object afterDownloadName, Object port) {
    return '模型已下載並啟動：$afterDownloadName$port';
  }

  @override
  String get settingsEGMyCoverService => '例如：我的封面服務';

  @override
  String get settingsEGMyLyricsService => '例如：我的歌詞服務';

  @override
  String get settingsEditCustomApiSource => '編輯自訂 API 來源';

  @override
  String get settingsEnableAiLyricsTranslation => '啟用 AI 歌詞翻譯';

  @override
  String get settingsEnableDlnaMediarenderer => '啟用 DLNA MediaRenderer 接收端';

  @override
  String get settingsEnterAHostnameOrIp => '請輸入主機名稱或 IP 位址';

  @override
  String get settingsEnterANameOrJson => '請填寫名稱或 JSON。';

  @override
  String get settingsEnterANewKeyTo => '輸入新金鑰以覆蓋';

  @override
  String get settingsEnterAPortFromN1 => '連接埠範圍為 1–65535';

  @override
  String get settingsEnterTheSixDigitCode => '請輸入 6 位配對碼';

  @override
  String get settingsExportEveryStaticPlaylistAs =>
      '將所有一般播放清單一次匯出為 UTF-8 M3U8 檔案並儲存至指定資料夾';

  @override
  String get settingsExportFullLibraryBackupJson => '匯出完整媒體庫備份 (.json)';

  @override
  String settingsExportedPlaylistsTo(Object written, Object dirPath) {
    return '已匯出 $written 張播放清單至 $dirPath';
  }

  @override
  String get settingsExportsSettingsLovedRatingsPlay =>
      '匯出偏好設定、最愛、評分、播放次數、播放清單資料夾、全部播放清單與自訂標籤（不含任何密碼或金鑰）';

  @override
  String get settingsExtraHeadersOptionalKeyValue => '附加請求標頭（選填，每行 Key: Value）';

  @override
  String get settingsExtractEmbeddedCoverFromFirst => 'NAS 每張專輯抽首曲擷取內嵌封面';

  @override
  String settingsFailedMs(Object elapsedMs) {
    return '失敗 · $elapsedMs ms';
  }

  @override
  String settingsFailedToExtractUpdateArchive(Object stderr) {
    return '解壓縮更新套件失敗：$stderr';
  }

  @override
  String settingsFailedToStartLocalModel(Object errText) {
    return '啟動本機模型失敗：$errText';
  }

  @override
  String settingsFailedToStopLocalServer(Object errText) {
    return '停止本機模型失敗：$errText';
  }

  @override
  String get settingsForest => '森林綠';

  @override
  String get settingsFriendlyName => '區域網路顯示名稱';

  @override
  String settingsFullBackupExportFailed(Object e) {
    return '匯出完整備份失敗：$e';
  }

  @override
  String get settingsHeaderName => '請求標頭名稱';

  @override
  String get settingsHomeScreenWidget => '桌面小工具';

  @override
  String get settingsHomeWiFiSsids => '家庭 Wi-Fi 名稱（SSID）';

  @override
  String get settingsHttpMethod => '請求方式';

  @override
  String get settingsIdleAutoUnload => '閒置自動卸載';

  @override
  String get settingsImportAPreviouslySavedLekis =>
      '匯入先前儲存的月兔音樂完整備份檔案並合併還原媒體庫使用者資料';

  @override
  String settingsImportFailed(Object e) {
    return '匯入失敗：$e';
  }

  @override
  String get settingsImportJson => '匯入 JSON';

  @override
  String get settingsImportPreset => '匯入預設';

  @override
  String get settingsImportSettings => '匯入設定';

  @override
  String settingsImportedSettings(Object applied) {
    return '已匯入 $applied 項設定';
  }

  @override
  String get settingsInAppUpdateIsNot => '目前環境不支援線上自動更新';

  @override
  String get settingsInstallFolderIsNotWritable => '應用程式安裝目錄沒有寫入權限，請手動下載更新';

  @override
  String get settingsInvalidPresetJsonOrUnsupported =>
      '無法讀取歌詞預設，請檢查 JSON 格式與版本。';

  @override
  String get settingsJsonCopied => '已複製 JSON';

  @override
  String get settingsJsonPath => 'JSON 欄位路徑';

  @override
  String get settingsJsonPathCommaSeparatedFallbacks => 'JSON 擷取路徑（以逗號分隔備用路徑）';

  @override
  String get settingsJsonPathModeRequiresA => 'JSON 路徑模式需要填寫擷取路徑';

  @override
  String get settingsKeepOriginalAndTranslationOn => '於相同時間戳保留原文與譯文；關閉後僅顯示譯文。';

  @override
  String get settingsKeySaved => '已設定金鑰';

  @override
  String get settingsLeaveBlankToKeepExisting => '留空以保留已儲存金鑰，輸入新值可覆蓋';

  @override
  String get settingsLeaveBlankToRestoreDefault =>
      '留空以還原官方預設位址 https://lrclib.net';

  @override
  String get settingsLlamaServerBinaryPath => 'llama-server 執行檔路徑';

  @override
  String get settingsLlamaServerPath => 'llama-server 可執行檔路徑';

  @override
  String get settingsLlamaServerReadyTapTo => '本機推理元件已就緒（點選自訂路徑）';

  @override
  String get settingsLocalDlnaReceiver => '本機 DLNA 投放接收端';

  @override
  String get settingsLocalHyMt3N1N8B => '本機 Hy-MT3 1.8B (GGUF)';

  @override
  String get settingsLocalInferenceServer => '本機推論服務開關';

  @override
  String get settingsLocalServerStoppedAndMemory => '本機推論服務已停止，已釋放記憶體';

  @override
  String get settingsLogsCopied => '已複製日誌';

  @override
  String get settingsLowMemoryNoticeN4Gb => '低記憶體裝置提示（≤ 4 GB）';

  @override
  String get settingsLyricsApi => '歌詞來源';

  @override
  String get settingsLyricsProvidersHigherPriorityRuns => '歌詞提供方優先順序（排前者優先）';

  @override
  String get settingsLyricsSourceOptions => '歌詞來源進階選項';

  @override
  String get settingsLyricsSources => '歌詞來源';

  @override
  String get settingsMetadataCustomApis => '中繼資料與自訂 API 來源';

  @override
  String settingsModelDownloadedAndSelectedBut(Object errText) {
    return '模型已下載並切換為本機模式，但未能啟動：$errText';
  }

  @override
  String get settingsModelName => '模型名稱';

  @override
  String get settingsModelsAreNeverBundledAnd =>
      '模型不會內建於安裝套件中，僅依需求下載至本機資料目錄；下載完成後會自動啟用並啟動本機推論服務，亦可替換為自訂鏡像連結。';

  @override
  String get settingsModelsDirectory => '模型存放目錄';

  @override
  String get settingsMoonrise => '月升紫';

  @override
  String get settingsMoveDown => '降低優先順序';

  @override
  String get settingsMoveUp => '提高優先順序';

  @override
  String get settingsN128KbpsLowData => '128 kbps（極省流量）';

  @override
  String get settingsN15Minutes => '15 分鐘';

  @override
  String get settingsN192KbpsDataSaver => '192 kbps（省流量）';

  @override
  String get settingsN1Minute => '1 分鐘';

  @override
  String get settingsN30Minutes => '30 分鐘';

  @override
  String get settingsN320KbpsRecommended => '320 kbps（建議）';

  @override
  String get settingsN3Minutes => '3 分鐘';

  @override
  String get settingsN5MinutesDefault => '5 分鐘（預設）';

  @override
  String get settingsNever => '不自動卸載';

  @override
  String get settingsNoAppBundleFoundIn => '更新套件中找不到 .app 應用程式套件';

  @override
  String get settingsNoLocalLlamaServerFound =>
      '未偵測到本機推理元件；首次啟動將自動下載官方執行環境（約 16–25 MB），也可點選自訂路徑';

  @override
  String get settingsNoLogsYet => '尚無日誌';

  @override
  String get settingsNoOfflineModelInstalledAuto => '尚未下載離線模型（下載下方模型後將自動啟動）';

  @override
  String get settingsNoStaticPlaylistsToExport => '沒有可匯出的一般播放清單';

  @override
  String get settingsNotRunningFromAApp => '目前並非從 .app 應用程式套件執行，請前往下載頁面更新';

  @override
  String get settingsNotSetAllWiFi =>
      '未設定（所有 Wi-Fi 均視為在家）；填入後僅連線家庭 Wi-Fi 時優先使用區域網路 NAS';

  @override
  String get settingsNotSetOptionalForOllama => '未設定（本機 Ollama 可留空）';

  @override
  String get settingsOcean => '深海藍';

  @override
  String get settingsOff => '關';

  @override
  String get settingsOfflineModelHyMt3N1 => '離線模型 · Hy-MT3 1.8B（2026）';

  @override
  String settingsOkMsMatches(Object elapsedMs, Object matchCount) {
    return '成功 · $elapsedMs ms · 命中 $matchCount 筆';
  }

  @override
  String get settingsOllamaLocal => 'Ollama（本機）';

  @override
  String get settingsOn => '開';

  @override
  String get settingsOpenaiCompatibleApi => 'OpenAI 相容介面';

  @override
  String get settingsOriginalDirectPlay => '原始檔案直連（不轉碼）';

  @override
  String get settingsPasteExportedJson => '貼上匯出的 JSON';

  @override
  String get settingsPasteExportedSettingsJsonTo => '貼上先前複製的輕量設定 JSON 以覆蓋目前設定';

  @override
  String get settingsPasteYourApiKey => '貼上你的 API Key';

  @override
  String get settingsPathCopied => '已複製目錄路徑';

  @override
  String get settingsPauseBackgroundFullTrackStream =>
      '在熱點 / 行動計量網路或低電量時暫停背景串流整曲快取，避免額外流量消耗';

  @override
  String get settingsPermanentCache => '永久翻譯快取';

  @override
  String get settingsPickLekisBackupJson => '選擇月兔音樂完整備份檔案';

  @override
  String get settingsPlainLrc => '純文字 / LRC';

  @override
  String get settingsPleaseEnterAName => '請填寫 API 名稱';

  @override
  String get settingsPleaseEnterTheAuthHeader => '請填寫驗證標頭名稱或 Query 參數名稱';

  @override
  String get settingsPostJsonBody => 'POST JSON 請求本文範本';

  @override
  String get settingsPreparingRuntimeAndStartingLocal => '正在準備本機推理元件並啟動模型…';

  @override
  String get settingsPresetName => '預設名稱';

  @override
  String get settingsPrivateKey => '私有金鑰';

  @override
  String get settingsProvider => '提供方';

  @override
  String get settingsProviderCircuitBreakersReset => '已重設提供方重試限制';

  @override
  String get settingsQueryParameterName => 'Query 參數名稱';

  @override
  String get settingsQuickExportSettingsClipboard => '快速複製設定（剪貼簿）';

  @override
  String get settingsQuickImportSettingsClipboard => '貼上還原設定（剪貼簿）';

  @override
  String get settingsReadsOnlyTheFirstTrack =>
      '目錄缺少 cover.jpg 時僅輕量讀取專輯第 1 首歌的檔案標頭，減少連網封面補全';

  @override
  String get settingsReceiverDisplayName => '接收端顯示名稱';

  @override
  String get settingsRefresh => '重新整理狀態';

  @override
  String get settingsRemoveDownloadedEpisodeFilesOnce =>
      'Podcast 單集播完後自動刪除已下載的離線音訊以釋放空間';

  @override
  String get settingsResetBreakers => '重設重試限制';

  @override
  String get settingsResponseParsing => '回應解析模式';

  @override
  String get settingsRestore => '開始還原';

  @override
  String get settingsRestoreFullBackup => '還原完整媒體庫備份';

  @override
  String get settingsRestoreFullBackupJson => '從完整備份還原 (.json)';

  @override
  String settingsRestoreSettingsLovedRatingsPlay(Object name) {
    return '將從「$name」還原非敏感偏好設定、最愛 / 評分 / 播放紀錄、播放清單資料夾、全部播放清單與自訂標籤。現有媒體庫曲目不會被刪除。確定要繼續嗎？';
  }

  @override
  String settingsRestoredSettingsTrackStatesFolders(
    Object settingsRestored,
    Object userStatesRestored,
    Object foldersRestored,
    Object playlistsRestored,
    Object playlistItemsRestored,
    Object overlaysRestored,
  ) {
    return '還原完成：設定 $settingsRestored 項 · 曲目狀態 $userStatesRestored 首 · 資料夾 $foldersRestored 個 · 播放清單 $playlistsRestored 張（$playlistItemsRestored 首）· 自訂標籤 $overlaysRestored 項';
  }

  @override
  String get settingsRose => '玫瑰紅';

  @override
  String get settingsRunTest => '開始測試';

  @override
  String get settingsRunningFromAReadOnly => '目前從唯讀映像檔執行，請先拖曳至「應用程式」資料夾後再線上更新';

  @override
  String get settingsSaveCurrentAppearance => '儲存目前組合';

  @override
  String get settingsSaveFullLibraryBackup => '儲存完整媒體庫備份';

  @override
  String get settingsSaveThisAppearanceOrImport => '儲存目前外觀組合，或匯入分享的 JSON';

  @override
  String get settingsSavedEncryptedInOsCredential => '已加密儲存至系統憑證庫';

  @override
  String settingsSavedFullBackup(Object fileName) {
    return '已儲存完整備份：$fileName';
  }

  @override
  String get settingsSavedSecurelyHidden => '已加密儲存（不會回顯）';

  @override
  String get settingsScanLocalMusicNow => '立即掃描本機音樂';

  @override
  String get settingsScanningLocalMusicFolders => '正在掃描本機音樂資料夾…';

  @override
  String get settingsScrapingStrategy => '中繼資料與快取';

  @override
  String get settingsSetApiKey => '設定金鑰';

  @override
  String get settingsSetAsDefaultAudioPlayer => '設為預設音訊播放器';

  @override
  String get settingsShowTheAiTranslateButton =>
      '開啟後於播放頁歌詞檢視顯示 AI 翻譯按鈕；關閉時同時釋放本機推論處理程序。';

  @override
  String get settingsShowsWhatsPlayingOnYour => '在主畫面顯示正在播放內容，可暫停與切換歌曲';

  @override
  String get settingsStopLlamaServerAutomaticallyAfter =>
      '翻譯完成後超過設定時間自動關閉本機推理服務以釋放記憶體';

  @override
  String get settingsStoppedToggleOnToStart => '已停止（開啟開關立即啟動，或翻譯時按需自動啟動）';

  @override
  String get settingsStoredEncryptedInTheOs => '金鑰僅加密存入系統憑證庫，絕不寫入明文設定或回顯。';

  @override
  String get settingsStoredEncryptedInTheOs2 => '金鑰僅加密儲存在系統憑證庫中，絕不以明文儲存或回顯。';

  @override
  String get settingsSwitchTranslationBackend => '功能開關與翻譯後端';

  @override
  String get settingsTargetLanguage => '目標語言';

  @override
  String settingsTest(Object name) {
    return '測試 $name';
  }

  @override
  String get settingsTest2 => '測試';

  @override
  String get settingsTheRecommendedHyMt3N1 =>
      '推薦的 Hy-MT3 1.8B（Apache-2.0）為獨立第三方開源模型，本專案與其提供方無任何商業合作或利益關係。模型不內建於安裝檔，你可隨時改用自訂鏡像、Ollama 或任意 OpenAI 相容介面。';

  @override
  String get settingsThirdPartyModelNotice => '第三方模型聲明';

  @override
  String get settingsTopLevelValueMustBe => '頂層必須為 JSON 物件';

  @override
  String get settingsTrackTitle => '歌曲名稱';

  @override
  String get settingsTranslatesTheFullSongIn =>
      '將整首歌作為上下文一次翻譯，保留 LRC 時間戳並永久快取至本機 SQLite。';

  @override
  String get settingsTranslationCache => '翻譯快取';

  @override
  String get settingsTranslatorApiKey => '翻譯介面 API Key';

  @override
  String get settingsUnableToReadLyricSettings => '無法讀取歌詞設定';

  @override
  String get settingsUpdateArchiveShaN256Verification =>
      '安裝套件 SHA-256 驗證失敗，已中止更新';

  @override
  String get settingsUpdateKey => '更新金鑰';

  @override
  String get settingsUrlTemplate => 'URL 範本';

  @override
  String get settingsUrlTemplateMustStartWith =>
      'URL 範本必須以 http:// 或 https:// 開頭';

  @override
  String get settingsYourLauncherCantAddIt =>
      '目前桌面不支援直接新增。請長按桌面空白處 → 小工具 → 月兔音樂。';

  @override
  String get shellBrowse => '瀏覽';

  @override
  String get shellCloseLyrics => '關閉歌詞';

  @override
  String sourcesAboutHMLeft(Object hours, Object rest) {
    return '約剩餘 $hours 小時 $rest 分鐘';
  }

  @override
  String sourcesAboutMLeft(Object minutes) {
    return '約剩餘 $minutes 分鐘';
  }

  @override
  String sourcesAboutSLeft(Object seconds) {
    return '約剩餘 $seconds 秒';
  }

  @override
  String get sourcesAddToLibrary => '加入媒體庫';

  @override
  String get sourcesAutoScanLocalMusic => '自動掃描本機音樂';

  @override
  String get sourcesAutoScanLocalMusic2 => '自動掃描本機音樂';

  @override
  String get sourcesBrowseOnly => '僅連線不掃描';

  @override
  String get sourcesBrowsePlay => '瀏覽檔案 / 點播';

  @override
  String get sourcesChooseFoldersSongs => '選擇資料夾與歌曲';

  @override
  String get sourcesConfirmSelection => '確認選取';

  @override
  String get sourcesCopyCode => '複製短碼';

  @override
  String get sourcesDeselectAll => '取消此層全選';

  @override
  String get sourcesDlnaDeviceDescriptionUrl => 'DLNA 裝置描述位址 (XML URL)';

  @override
  String get sourcesDone => '結束多選';

  @override
  String get sourcesEditSelection => '修改已選內容';

  @override
  String get sourcesFastIndexingMode => '快速入庫模式';

  @override
  String sourcesFoldersSelected(Object folders) {
    return '已選 $folders 個資料夾';
  }

  @override
  String sourcesFoldersSongs(Object folders, Object files) {
    return '$folders 個資料夾 · $files 首歌曲';
  }

  @override
  String sourcesFoldersSongsSelected(Object folders, Object files) {
    return '已選 $folders 個資料夾 · $files 首歌曲';
  }

  @override
  String sourcesFoundLocalMusicFolderS(
    Object addedCount,
    Object rescannedExisting,
  ) {
    return '已自動探索 $addedCount 個本機音樂目錄並開始掃描，同時重新整理 $rescannedExisting 個既有目錄';
  }

  @override
  String sourcesFoundLocalMusicFolderS2(Object addedCount) {
    return '已自動探索 $addedCount 個本機音樂目錄並開始掃描';
  }

  @override
  String get sourcesImportingSelectedItems => '已開始匯入所選項目…';

  @override
  String get sourcesInLibrary => '已在媒體庫中';

  @override
  String get sourcesIncludedByParentFolder => '已隨上層資料夾一併選取';

  @override
  String get sourcesIndexInstantlyByFileName =>
      '掃描時不逐首讀取音訊標籤，先依檔名極速建立索引，播放時再按需補全標籤與封面';

  @override
  String get sourcesNoAudioFilesFoundIn => '未在常見本機目錄發現音訊檔案，可點選「新增音樂來源」手動選擇資料夾';

  @override
  String get sourcesNoFoldersOrSongsSelected => '尚未選擇資料夾或歌曲';

  @override
  String get sourcesOnlyScanSelectedFoldersAnd => '僅掃描你勾選的資料夾與歌曲，大型媒體庫更省時';

  @override
  String get sourcesOpenPlexAuth => '開啟 Plex 授權頁';

  @override
  String get sourcesOpenPlexTvLinkAnd =>
      '在瀏覽器開啟 plex.tv/link 輸入下方 4 碼授權碼，或直接前往授權頁：';

  @override
  String get sourcesPinExpiredTapRefreshTo => '授權碼已過期，請點選重新產生';

  @override
  String get sourcesPlayFolder => '播放此層';

  @override
  String get sourcesPlayNow => '立即播放';

  @override
  String get sourcesPlexAuthorizedChooseAServer => '已成功授權 Plex 帳號，請選擇要連線的伺服器：';

  @override
  String sourcesProcessed(Object done) {
    return '已處理 $done';
  }

  @override
  String get sourcesRetry2 => '重新產生';

  @override
  String get sourcesSaveScanSelected => '儲存並掃描已選項目';

  @override
  String get sourcesScanAll2 => '全部掃描';

  @override
  String get sourcesScanAllAudioFilesUnder => '自動掃描根目錄下所有音訊檔案';

  @override
  String get sourcesScanScope => '管理掃描範圍';

  @override
  String get sourcesScanScope2 => '掃描方式';

  @override
  String get sourcesScanSelectionMode => '掃描與選歌方式';

  @override
  String get sourcesScanStopped => '已停止掃描';

  @override
  String get sourcesScanningLocalMusic => '正在掃描本機音樂…';

  @override
  String sourcesScanningSources(Object count) {
    return '已開始掃描 $count 個音樂來源';
  }

  @override
  String sourcesScanningSourcesFailedToStart(Object count, Object failed) {
    return '已開始掃描 $count 個音樂來源，$failed 個啟動失敗';
  }

  @override
  String get sourcesSelectAll => '全選此層';

  @override
  String get sourcesSelectToImport => '多選匯入';

  @override
  String get sourcesSelectedFoldersSongs => '自選資料夾與歌曲';

  @override
  String get sourcesSignInWithPlexPin => '透過 Plex PIN 網頁授權並自動探索伺服器';

  @override
  String get sourcesSignInWithPlexPin2 => 'Plex 網頁 / PIN 快速登入';

  @override
  String get sourcesSkipAutomaticScanningBrowseAnd =>
      '不觸發完整掃描，直接在檔案瀏覽中隨點隨播，有興趣再加入媒體庫';

  @override
  String sourcesSongsSelected(Object files) {
    return '已選 $files 首歌曲';
  }

  @override
  String get sourcesSourceConnectedOpenBrowseFiles =>
      '已連線音樂來源，可在「瀏覽檔案」中直接選歌播放或按需匯入';

  @override
  String sourcesStartedScanningLocalMusicFolder(Object rescannedExisting) {
    return '已開始掃描 $rescannedExisting 個本機音樂目錄';
  }

  @override
  String get sourcesStopScan => '停止掃描';

  @override
  String get sourcesThisFolderIsEmpty => '此目錄為空';

  @override
  String get sourcesWaitingForAuthorization => '正在等待瀏覽器確認授權…';

  @override
  String get statsAlbumNotFoundInLibrary => '媒體庫中找不到這張專輯';

  @override
  String get statsAllTime => '全部時間';

  @override
  String statsH(Object whole) {
    return '$whole 小時';
  }

  @override
  String statsHM(Object whole, Object minutes) {
    return '$whole 小時 $minutes 分';
  }

  @override
  String get statsListeningByHour => '一天中的聆聽時段';

  @override
  String get statsListeningStats => '聆聽統計';

  @override
  String statsM(Object total) {
    return '$total 分鐘';
  }

  @override
  String get statsMonthlyListening => '每月聆聽';

  @override
  String get statsNoListeningHistoryYet => '尚無聆聽紀錄';

  @override
  String get statsPlayAFewTracksTo => '播放幾首歌後，這裡會顯示最常聽的藝人、專輯與時段。';

  @override
  String get statsPlays => '播放次數';

  @override
  String statsPlays2(Object plays) {
    return '$plays 次';
  }

  @override
  String get statsTimeRange => '時間範圍';

  @override
  String get statsTopAlbums => '最常聽的專輯';

  @override
  String get statsTopArtists => '最常聽的藝人';

  @override
  String get statsTopTracks => '最常聽的曲目';

  @override
  String get statsTotalTime => '累計聆聽';

  @override
  String get statsTracks => '曲目';

  @override
  String statstext(Object y) {
    return '$y 年';
  }

  @override
  String syncHttpPushedPulledApplied(
    Object stamp,
    Object pushed,
    Object pulled,
    Object applied,
  ) {
    return '$stamp · HTTP 推送 $pushed / 拉取 $pulled / 套用 $applied';
  }

  @override
  String syncPushedPulledApplied(
    Object stamp,
    Object pushed,
    Object pulled,
    Object applied,
  ) {
    return '$stamp · 推送 $pushed / 拉取 $pulled / 套用 $applied';
  }

  @override
  String downloadsDownloadFailedDetail(Object detail) {
    return '下載失敗：$detail';
  }

  @override
  String get downloadsNoMatchingDownloads => '沒有符合的下載';

  @override
  String get downloadsNothingInFilter => '此分類目前沒有下載';

  @override
  String downloadsRemoveFailedDetail(Object detail) {
    return '刪除下載失敗：$detail';
  }

  @override
  String downloadsTotalOnly(Object size) {
    return '共 $size';
  }

  @override
  String downloadsTotalWithActive(Object size, int active) {
    return '共 $size · $active 首正在下載';
  }

  @override
  String enrichDoneSummary(Object summary) {
    return '補全完成：$summary';
  }

  @override
  String libraryCouldntSaveEditsNothingWritten(int count) {
    return '有 $count 首曲目儲存標籤修改失敗，已停止寫入';
  }

  @override
  String libraryCouldntSaveSongs(int count) {
    return '有 $count 首歌儲存失敗';
  }

  @override
  String libraryDuplicateGroupCount(int groups) {
    return '發現 $groups 組重複';
  }

  @override
  String get libraryFieldListSeparator => '、';

  @override
  String libraryFieldsWritten(Object fields) {
    return '寫入欄位：$fields';
  }

  @override
  String libraryScanCompleteWithFailed(
    Object checked,
    Object unreadable,
    int failed,
  ) {
    return '掃描完成：檢查 $checked 個檔案，$unreadable 個無法讀取；$failed 個音樂來源無法開啟';
  }

  @override
  String librarySongCountShort(int count) {
    return '$count 首';
  }

  @override
  String libraryTracksInLibraryPeriod(int tracks) {
    return '媒體庫共 $tracks 首曲目。';
  }

  @override
  String get navPodcasts => 'Podcast';

  @override
  String get nowPlayingArtistListSeparator => ' / ';

  @override
  String nowPlayingCoverArtFor(Object title) {
    return '$title 的封面';
  }

  @override
  String nowPlayingCoverArtForBy(Object title, Object artists) {
    return '$title — $artists 的封面';
  }

  @override
  String get nowPlayingSkipSilence => '跳過靜音';

  @override
  String nowPlayingTranslateToLang(Object lang, Object code) {
    return '譯為 $lang ($code)';
  }

  @override
  String get playerAddedToQueue => '已加入播放佇列';

  @override
  String playerAddedToQueueCount(int count) {
    return '已加入播放佇列 $count 首';
  }

  @override
  String get playerDeletedTrack => '已刪除的曲目';

  @override
  String get playerPlayingNext => '已設為下一首播放';

  @override
  String playerPlayingNextCount(int count) {
    return '已設為下一首播放 $count 首';
  }

  @override
  String playlistAddedTracksAlready(int already) {
    return '，$already 首已在播放清單中';
  }

  @override
  String playlistAddedTracksBase(int added, Object name) {
    return '已新增 $added 首至「$name」';
  }

  @override
  String playlistAddedTracksFailed(int failed) {
    return '，$failed 首失敗';
  }

  @override
  String playlistCopiedExport(Object format, int n) {
    return '已複製 $format 文字（$n 個項目）';
  }

  @override
  String playlistDetailReorderSubtitle(int n) {
    return '$n 首 · 可上下移動項目';
  }

  @override
  String playlistEntryCountMessage(Object name, int n) {
    return '「$name」共 $n 個項目。';
  }

  @override
  String playlistImportedSummary(int matched, int total) {
    return '已匯入 $matched 首歌曲（共 $total 筆）。';
  }

  @override
  String playlistImportedWithMissing(int matched, int missing, int total) {
    return '已匯入 $matched 首歌曲，$missing 個路徑未比對到（共 $total 筆）。';
  }

  @override
  String playlistMediaServerCount(int n) {
    return '$n 台媒體伺服器';
  }

  @override
  String playlistMoreSongs(int n) {
    return '還有 $n 首…';
  }

  @override
  String playlistPreviewMatches(int n) {
    return '預覽：符合 $n 首';
  }

  @override
  String playlistSmartMatched(int n) {
    return '智慧播放清單 · 已符合 $n 首';
  }

  @override
  String playlistSmartMatchedCapped(int n) {
    return '智慧播放清單 · 已符合 $n+ 首';
  }

  @override
  String playlistSongCount(int n) {
    return '$n 首歌曲';
  }

  @override
  String playlistSyncedFromServer(Object serverName, int count) {
    return '已從「$serverName」同步 $count 張播放清單';
  }

  @override
  String playlistSyncedFromServers(int count) {
    return '已從伺服器同步 $count 張播放清單';
  }

  @override
  String playlistSyncedWithFailures(int count, int failedServers) {
    return '已同步 $count 張播放清單，$failedServers 台伺服器失敗';
  }

  @override
  String pluginImportedRulesCount(int count) {
    return '已匯入 $count 條社群規則';
  }

  @override
  String pluginInstalledCount(int count) {
    return '已安裝 $count 個外掛';
  }

  @override
  String podcastAlreadySubscribedCount(int count) {
    return '$count 個已訂閱';
  }

  @override
  String podcastFailedCount(int count) {
    return '$count 個失敗';
  }

  @override
  String podcastImportFailedCount(int count) {
    return '$count 個暫時讀取失敗';
  }

  @override
  String podcastNewEpisodesCount(int count) {
    return '新增 $count 集';
  }

  @override
  String podcastRefreshedCount(int count) {
    return '已重新整理 $count 個節目';
  }

  @override
  String podcastSubscribedCount(int count) {
    return '新訂閱 $count 個';
  }

  @override
  String get searchAppleDeveloperTokenHint =>
      '輸入你自己的 Apple Music 開發者權杖；過期後請更新。';

  @override
  String get searchResultsTitle => '搜尋結果';

  @override
  String get searchSpotifyAccessTokenHint =>
      '使用你自己的 Spotify Web API 存取權杖。權杖過期後請更新。';

  @override
  String settingsConfidenceAutoApply(int percent) {
    return '可信度：$percent%（自動套用）';
  }

  @override
  String settingsConfidenceReviewQueue(int percent) {
    return '可信度：$percent%（進入待確認）';
  }

  @override
  String settingsDedupeMerged(int groups, int tracks) {
    return '已合併 $groups 組（$tracks 筆重複紀錄）';
  }

  @override
  String settingsDedupeMergedWithFp(int groups, int tracks, int fingerprinted) {
    return '已合併 $groups 組（$tracks 筆重複紀錄），並計算 $fingerprinted 個音訊指紋';
  }

  @override
  String settingsDlnaRunningOnPort(Object port) {
    return '執行中 · 連接埠 $port · 手機 / 區域網路播放器可投放至本機解碼輸出';
  }

  @override
  String settingsDownloadsSummary(int count, Object size) {
    return '$count 首 · $size';
  }

  @override
  String settingsDownloadsSummaryActive(int count, Object size, int active) {
    return '$count 首 · $size · $active 首下載中';
  }

  @override
  String settingsFileCount(int n) {
    return '$n 個檔案';
  }

  @override
  String get settingsLangZhCn => '簡體中文';

  @override
  String get settingsLangZhTw => '繁體中文';

  @override
  String settingsLocalServerRunningIdle(Object port, Object idleSecs) {
    return '執行中 · 127.0.0.1:$port · 已閒置 $idleSecs 秒';
  }

  @override
  String get settingsLocalServerStarted => '本機推論服務已啟動';

  @override
  String settingsLocalServerStartedPort(Object port) {
    return '本機推論服務已啟動（127.0.0.1:$port）';
  }

  @override
  String get settingsLowMemoryWarning =>
      '目前裝置可用記憶體偏小。本機執行 Hy-MT3 1.8B 建議 4 GB 以上記憶體，建議改用遠端 OpenAI 相容介面或區域網路 Ollama，避免記憶體不足。';

  @override
  String settingsLowMemoryWarningMb(Object ramMb) {
    return '目前裝置可用記憶體偏小（$ramMb MB）。本機執行 Hy-MT3 1.8B 建議 4 GB 以上記憶體，建議改用遠端 OpenAI 相容介面或區域網路 Ollama，避免記憶體不足。';
  }

  @override
  String settingsOfflineModelLanguagesRam(Object ramGb) {
    return '102 種語言 · 建議記憶體 ≥ $ramGb GB';
  }

  @override
  String get settingsScrobbleQueueEmpty => '佇列為空';

  @override
  String settingsScrobbleQueued(int n) {
    return '待補報 $n 筆';
  }

  @override
  String settingsSourcesCount(int n) {
    return '$n 個音樂來源';
  }

  @override
  String settingsTrackCount(int n) {
    return '$n 首曲目';
  }

  @override
  String sourcesAudioFilesHere(int n) {
    return '此層有 $n 個音樂檔案';
  }

  @override
  String sourcesFoundDevices(int n) {
    return '發現 $n 台裝置';
  }

  @override
  String get sourcesNoAudioFilesHere => '此層沒有音樂檔案';

  @override
  String get statsUncategorized => '未分類';

  @override
  String get radioEyebrow => '電台';

  @override
  String get settingsScrobbleApiKey => 'API 金鑰';

  @override
  String get settingsScrobbleApiSecret => 'API 密鑰（Secret）';

  @override
  String get settingsScrobbleSessionKey => '工作階段金鑰';

  @override
  String get settingsScrobbleUserToken => '使用者權杖';

  @override
  String get nowPlayingShareLyricsCard => '分享歌詞卡片';

  @override
  String get nowPlayingShareLyricsTitle => '分享歌詞';

  @override
  String nowPlayingLyricsPosterPickLines(int max) {
    return '最多選擇 $max 行';
  }

  @override
  String get nowPlayingLyricsPosterLines => '歌詞';

  @override
  String nowPlayingLyricsPosterLimit(int max) {
    return '一張卡片最多 $max 行';
  }

  @override
  String get nowPlayingLyricsPosterStyle => '樣式';

  @override
  String get nowPlayingLyricsPosterThemeAlbum => '專輯色';

  @override
  String get nowPlayingLyricsPosterThemeGlass => '霧面';

  @override
  String get nowPlayingLyricsPosterThemeEditorial => '紙本';

  @override
  String get nowPlayingLyricsPosterThemeOled => '純黑';

  @override
  String get nowPlayingLyricsPosterSquare => '方形';

  @override
  String get nowPlayingLyricsPosterStory => '直式';

  @override
  String get nowPlayingLyricsPosterTranslation => '附上翻譯';

  @override
  String get nowPlayingLyricsPosterSaveImage => '儲存圖片';

  @override
  String get nowPlayingLyricsPosterCopyText => '拷貝文字';

  @override
  String get nowPlayingLyricsPosterSaved => '圖片已儲存';

  @override
  String get nowPlayingLyricsPosterSaveFailed => '圖片儲存失敗';

  @override
  String get nowPlayingLyricsPosterCopied => '已拷貝引文';

  @override
  String get nowPlayingLyricsPosterPreview => '歌詞卡片預覽';

  @override
  String get playerQueueUpNext => '接下來';

  @override
  String get playerQueueHistory => '歷史';

  @override
  String get playerQueueHistoryEmpty => '還沒有播放過歌曲';

  @override
  String get playerQueueHistoryEmptyDetail => '播放過的歌曲會出現在這裡。';

  @override
  String get playerQueueHistoryFailed => '播放歷史載入失敗';

  @override
  String get playerQueueHistoryActions => '歌曲操作';

  @override
  String get folderPlayWithSubfolders => '播放（含子資料夾）';

  @override
  String get folderPlayFolderOnly => '僅播放目前資料夾';

  @override
  String get folderPlayNextWithSubfolders => '下一首播放（含子資料夾）';

  @override
  String get folderAddToQueue => '將資料夾加入佇列';

  @override
  String get folderAddWithSubfoldersToQueue => '將資料夾及子資料夾加入佇列';

  @override
  String folderAddedTracksToQueue(int count) {
    return '已將 $count 首歌曲加入佇列';
  }

  @override
  String folderPlayingTracksNext(int count) {
    return '接下來將播放 $count 首歌曲';
  }

  @override
  String get folderNoTracksInSubtree => '此資料夾及子資料夾中沒有歌曲';

  @override
  String get playerAutoplay => '自動續播';

  @override
  String get playerAutoplaySubtitle => '佇列播放結束時自動推薦並加入相似歌曲';

  @override
  String get playerAutoplayEnabled => '已開啟自動續播';

  @override
  String get playerAutoplayDisabled => '已關閉自動續播';

  @override
  String get nowPlayingSingMode => '伴奏跟唱';

  @override
  String get nowPlayingVocalReduction => '人聲消減';

  @override
  String get nowPlayingVocalLevel => '人聲音量';

  @override
  String get nowPlayingReduceVocals => '減弱人聲';

  @override
  String get nowPlayingVocalOff => '關閉';

  @override
  String get nowPlayingVocalMax => '最大';

  @override
  String get nowPlayingVocalExclusiveBypassHint => '獨占位元完美模式下自動旁路，不經過 DSP 處理';

  @override
  String get signalPathAndCreditsTitle => '訊號路徑與創作資訊';

  @override
  String get signalPathTab => '訊號路徑';

  @override
  String get signalPathCreditsTab => '創作資訊';

  @override
  String get signalPathBitPerfect => '位元完美';

  @override
  String get signalPathLossless => '無損';

  @override
  String get signalPathResampled => '重新取樣';

  @override
  String get signalPathSource => '音源';

  @override
  String get signalPathDecoder => '解碼器';

  @override
  String get signalPathDspProcessing => 'DSP 處理';

  @override
  String get signalPathOutput => '輸出';

  @override
  String get signalPathExclusive => '獨占';

  @override
  String get signalPathShared => '共用';

  @override
  String get signalPathDop => 'DoP';

  @override
  String get signalPathActive => '已啟用';

  @override
  String get signalPathBypassed => '已旁路';

  @override
  String get signalPathReplayGain => '響度均衡 (ReplayGain)';

  @override
  String get signalPathIdle => '目前未在播放';

  @override
  String get signalPathLimiter => '真峰值限幅器';

  @override
  String get signalPathCrossfeed => '耳機交叉饋送';

  @override
  String get signalPathGraphicEq => '10 段等化器';

  @override
  String signalPathParametricEq(int count) {
    return '參數等化器（$count 段）';
  }

  @override
  String get signalPathBalance => '聲道平衡';

  @override
  String get signalPathTempoPitch => '倍速與變調';

  @override
  String get signalPathSkipSilence => '略過靜音';

  @override
  String get signalPathSystemDefaultDevice => '跟隨系統預設';

  @override
  String get creditsComposer => '作曲';

  @override
  String get creditsWork => '作品';

  @override
  String get creditsMovement => '樂章';

  @override
  String get creditsAlbumArtist => '專輯藝人';

  @override
  String get creditsYear => '年份';

  @override
  String get creditsGenre => '曲風';

  @override
  String get creditsPlayCount => '播放次數';

  @override
  String get creditsFilePath => '檔案路徑';

  @override
  String get creditsCopyPath => '拷貝路徑';

  @override
  String get creditsPathCopied => '路徑已拷貝';

  @override
  String get settingsRememberLastView => '啟動時恢復上次頁面';

  @override
  String get settingsRememberLastViewHint => '重新開啟應用時自動回到上次瀏覽的頁面與資料夾';

  @override
  String get paneResizeSidebarHint => '調整導覽側欄寬度（按兩下重設）';

  @override
  String get paneResizeFolderTreeHint => '調整資料夾樹寬度（按兩下重設）';

  @override
  String get paneResizeContextPanelHint => '調整右側面板寬度（按兩下重設）';

  @override
  String folderExpandAction(String name) {
    return '展開 $name';
  }

  @override
  String folderCollapseAction(String name) {
    return '收合 $name';
  }

  @override
  String nowPlayingSeekToLyricLine(String timestamp) {
    return '跳轉到 $timestamp';
  }

  @override
  String get nowPlayingLyricsTimingOffset => '歌詞時間偏移';

  @override
  String get homeRecentlyAddedAlbums => '最近新增專輯';

  @override
  String get homeRecentlyAddedSongs => '最近新增歌曲';

  @override
  String get homeQuickDownloaded => '已下載';

  @override
  String get librarySelectAll => '全選';

  @override
  String get libraryDeselectAll => '取消全選';

  @override
  String libraryBatchSelectCapped(int count) {
    return '已選取前 $count 首歌曲（達單次批次上限）';
  }

  @override
  String libraryBatchFavorited(int count) {
    return '已將 $count 首歌曲加入最愛';
  }

  @override
  String libraryBatchUnfavorited(int count) {
    return '已將 $count 首歌曲移出最愛';
  }

  @override
  String libraryBatchQueuedDownloads(int count) {
    return '已將 $count 首歌曲加入離線下載佇列';
  }

  @override
  String get libraryBatchAlreadyDownloaded => '所選歌曲均已離線可用';

  @override
  String get settingsAutoSkipUnplayable => '自動略過無法播放的歌曲';

  @override
  String get settingsAutoSkipUnplayableHint => '曲目缺失或無法開啟時自動跳至下一首可播放歌曲，避免佇列中斷';

  @override
  String playerSkippedUnplayableTrack(Object title) {
    return '已自動略過無法播放的歌曲：$title';
  }

  @override
  String get playerSkippedUnplayableTrackGeneric => '已自動略過無法播放的歌曲';

  @override
  String get eqCategoryStyles => '風格預設';

  @override
  String get eqCategoryHeadphones => '耳機型號';

  @override
  String get eqPresetFlat => '平直';

  @override
  String get eqPresetPop => '流行';

  @override
  String get eqPresetRock => '搖滾';

  @override
  String get eqPresetJazz => '爵士';

  @override
  String get eqPresetElectronic => '電子';

  @override
  String get eqPresetVocal => '人聲';

  @override
  String get eqPresetBassBoost => '低音增強';

  @override
  String get eqPresetClassical => '古典';

  @override
  String get eqPresetAcoustic => '原聲';

  @override
  String get eqPresetLateNight => '深夜柔聲';

  @override
  String get eqStylePopDesc => '飽滿中低頻與明亮人聲細節，適合流行與現代製作';

  @override
  String get eqStyleRockDesc => '強化鼓點衝擊力與吉他臨場感，適當收斂中頻擁擠';

  @override
  String get eqStyleJazzDesc => '溫暖低音提琴厚度與滑順銅管高頻，兼顧器樂分離度';

  @override
  String get eqStyleElectronicDesc => '深沉次低頻下潛與清脆合成器泛音，適合電音與舞曲';

  @override
  String get eqStyleVocalDesc => '突顯人聲質感與咬字清晰度，輕度收斂低頻轟鳴與齒音';

  @override
  String get eqStyleBassBoostDesc => '強勁低頻與次低頻增益，同時保持中頻人聲不混濁';

  @override
  String get eqStyleClassicalDesc => '開闊音場與自然弦樂空氣感，保留大動態層次';

  @override
  String get eqStyleAcousticDesc => '溫潤箱體共鳴與自然撥弦瞬態，適合民謠與不插電現場';

  @override
  String get eqStyleLateNightDesc => '低音量等響補償並柔化中高頻刺激，適合夜間輕聲聆聽';

  @override
  String get librarySortReleaseYear => '發行年份';

  @override
  String get librarySortFileModified => '檔案修改日期';

  @override
  String get historyRemoveFromHistory => '從播放紀錄移除';

  @override
  String get historyRemovedTrack => '已從播放紀錄移除';

  @override
  String get historyClearAll => '清除播放紀錄';

  @override
  String get historyClearAllConfirm => '確定要清除全部播放紀錄嗎？收藏、評分與播放清單不會受到影響。';

  @override
  String get historyCleared => '已清除播放紀錄';

  @override
  String get settingsListDensity => '清單密度';

  @override
  String get settingsListDensityHint => '調整曲目與播放佇列的行間距，不縮小字體大小';

  @override
  String get settingsListDensityComfortable => '舒適';

  @override
  String get settingsListDensityCompact => '緊湊';

  @override
  String get localFileShowInExplorer => '在檔案總管中顯示';

  @override
  String get localFileRevealInFinder => '在 Finder 中顯示';

  @override
  String get localFileShowInFileManager => '在檔案管理員中顯示';

  @override
  String get localFileShowFolderInExplorer => '在檔案總管中顯示資料夾';

  @override
  String get localFileRevealFolderInFinder => '在 Finder 中顯示資料夾';

  @override
  String get localFileShowFolderInFileManager => '在檔案管理員中顯示資料夾';

  @override
  String get localFileLocateInLibraryFolder => '在媒體庫資料夾中定位';

  @override
  String get localFileDeleteFromDisk => '從磁碟刪除檔案…';

  @override
  String get localFileBatchDelete => '刪除本機檔案…';

  @override
  String get localFileMissingOnDisk => '磁碟上找不到此檔案';

  @override
  String get localFileRevealFailed => '無法開啟檔案管理員';

  @override
  String get localFileFolderNotFound => '在媒體庫中找不到此曲目所在資料夾';

  @override
  String get localFileNotLocal => '僅支援從磁碟刪除本機檔案';

  @override
  String get localFileDeleteBlockedTitle => '無法刪除此檔案';

  @override
  String get localFileDeleteBlockedCue => '此曲目來自 CUE 整軌映像，刪除它會破壞整張專輯檔案及其他曲目。';

  @override
  String localFileDeleteBlockedShared(int count) {
    return '此音訊檔案被 $count 首曲目共用，為防止誤刪已阻止刪除。';
  }

  @override
  String get localFileDeleteBlockedGeneric => '目前無法安全刪除此檔案。';

  @override
  String get localFileDeleteTitle => '刪除本機檔案？';

  @override
  String localFileDeleteOtherSourcesNote(int count) {
    return '僅刪除此本機檔案副本，媒體庫中仍保留另外 $count 個來源。';
  }

  @override
  String get localFileDeleteNowPlayingNote => '此曲目正在播放，刪除後將跳至下一首或停止播放。';

  @override
  String get localFileMoveToTrash => '移至資源回收筒';

  @override
  String get localFileMoveToRecycleBin => '移至資源回收筒';

  @override
  String get localFileTrashHint => '稍後可從系統資源回收筒還原此檔案。';

  @override
  String get localFileRecycleBinHint => '稍後可從資源回收筒還原此檔案。';

  @override
  String get localFilePermanentDeleteWarning => '這將從磁碟永久刪除此檔案，且無法復原。';

  @override
  String get localFileConfirmTrash => '移至資源回收筒';

  @override
  String get localFileConfirmRecycleBin => '移至資源回收筒';

  @override
  String get localFileConfirmDeletePermanently => '永久刪除';

  @override
  String localFileTrashed(String title) {
    return '已將「$title」移至資源回收筒';
  }

  @override
  String localFileRecycled(String title) {
    return '已將「$title」移至資源回收筒';
  }

  @override
  String localFileDeleted(String title) {
    return '已從磁碟刪除「$title」';
  }

  @override
  String localFileDeleteFailed(String error) {
    return '刪除檔案失敗：$error';
  }

  @override
  String localFileInspectFailed(String error) {
    return '無法讀取本機檔案資訊：$error';
  }

  @override
  String get localFileBatchDeleteTitle => '刪除本機檔案？';

  @override
  String localFileBatchDeleteSummary(int count, String size) {
    return '將刪除 $count 個本機檔案（共 $size）。';
  }

  @override
  String localFileBatchDeleteSkipped(int count) {
    return '將略過 $count 個項目（CUE、共用檔案、非本機或遺失）。';
  }

  @override
  String get localFileBatchDeleteNone => '所選項目中沒有可安全刪除的本機檔案。';

  @override
  String get localFileBatchDeleting => '正在刪除本機檔案…';

  @override
  String localFileBatchTrashedResult(int deleted, int skipped) {
    return '已將 $deleted 個檔案移至資源回收筒，略過 $skipped 個。';
  }

  @override
  String localFileBatchRecycledResult(int deleted, int skipped) {
    return '已將 $deleted 個檔案移至資源回收筒，略過 $skipped 個。';
  }

  @override
  String localFileBatchDeletedResult(int deleted, int skipped) {
    return '已從磁碟永久刪除 $deleted 個檔案，略過 $skipped 個。';
  }

  @override
  String get localFileRescanSource => '重新掃描來源';

  @override
  String localFileRescanStarted(String name) {
    return '已開始重新掃描「$name」';
  }

  @override
  String localFileRescanFailed(String error) {
    return '重新掃描來源失敗：$error';
  }

  @override
  String get cmdPaletteShowCurrentTrackInFileManager => '在檔案管理員中顯示目前曲目';

  @override
  String get cmdPaletteLocateCurrentTrackInFolder => '在媒體庫資料夾中定位目前曲目';

  @override
  String get settingsFontScale => '字體大小';

  @override
  String get settingsFontScaleHint => '在系統字級基礎上按 70% 至 200% 縮放介面文字';

  @override
  String get settingsFontScaleReset => '重設 100%';

  @override
  String get settingsFontScalePreviewTitle => '海面上的月光';

  @override
  String get settingsFontScalePreviewSubtitle => '月兔 · 夜航精選';

  @override
  String get sourcesSyncTooltip => '跨裝置同步最愛、播放清單與播放紀錄（重新整理音樂檔案請使用「重新掃描」）';

  @override
  String get sourcesNotFound => '此音源已不存在';

  @override
  String syncReportReadOnlyPulled(int pulled, int applied) {
    return '唯讀共用（已略過上傳）：拉取 $pulled 條 · 套用 $applied 項變更';
  }

  @override
  String syncReportReadOnlyPulledPending(int pulled, int applied, int pending) {
    return '唯讀共用（已略過上傳，本機 $pending 筆待同步）：拉取 $pulled 條 · 套用 $applied 項變更';
  }

  @override
  String syncReportReadOnlyNoRemoteLogs(int pending) {
    return '唯讀共用：無法上傳（本機 $pending 筆待同步）· 共用資料夾中尚無其他裝置的同步日誌';
  }

  @override
  String get syncReportReadOnlyNoRemoteLogsClean =>
      '唯讀共用：已略過上傳 · 共用資料夾中尚無其他裝置的同步日誌';

  @override
  String syncReportReadOnlyUpToDate(int pending) {
    return '唯讀共用：已略過上傳（本機 $pending 筆待同步）· 已是最新';
  }

  @override
  String get syncReportReadOnlyUpToDateClean => '唯讀共用：已略過上傳 · 已是最新';

  @override
  String get syncReportNoRemoteLogs => '此共用中尚無其他裝置的同步日誌（重新整理音樂檔案請點擊「重新掃描」）';

  @override
  String get syncReportUpToDate => '已是最新（無新變更）';

  @override
  String get queueStashSectionTitle => '暫存佇列';

  @override
  String get queueStashSheetTitle => '佇列暫存';

  @override
  String get queueStashManage => '管理';

  @override
  String get queueStashSaveCurrent => '暫存目前佇列';

  @override
  String get queueStashSaveAction => '儲存';

  @override
  String queueStashUpdateActive(String name) {
    return '更新「$name」';
  }

  @override
  String get queueStashSaveAsNew => '另存為新暫存';

  @override
  String get queueStashNewEmptyQueue => '新建空白佇列';

  @override
  String get queueStashNewQueueConfirmBody => '目前佇列尚未儲存。你可以先將其暫存，或直接清空開始新佇列。';

  @override
  String get queueStashSaveAndStartNew => '儲存並新建';

  @override
  String get queueStashDiscardAndStartNew => '直接新建';

  @override
  String queueStashUnsavedCount(int count) {
    return '未儲存佇列 · $count 個暫存';
  }

  @override
  String get queueStashUnsaved => '未儲存佇列';

  @override
  String get queueStashActiveBadge => '目前';

  @override
  String get queueStashResume => '繼續播放';

  @override
  String get queueStashLoadPaused => '暫停載入';

  @override
  String get queueStashOverwriteWithCurrent => '用目前佇列覆蓋';

  @override
  String get queueStashOverwriteConfirmTitle => '覆蓋此暫存？';

  @override
  String queueStashOverwriteConfirmBody(String name) {
    return '用目前播放佇列與播放進度取代「$name」？';
  }

  @override
  String get queueStashRename => '重新命名';

  @override
  String get queueStashRenameTitle => '重新命名佇列暫存';

  @override
  String get queueStashDeleteConfirmTitle => '刪除佇列暫存？';

  @override
  String queueStashDeleteConfirmBody(String name) {
    return '刪除「$name」？曲庫檔案與目前播放不會受到影響。';
  }

  @override
  String get queueStashNameLabel => '暫存名稱';

  @override
  String get queueStashNameEmpty => '請輸入名稱';

  @override
  String get queueStashEmptyTitle => '尚無暫存佇列';

  @override
  String get queueStashEmptyDetail => '儲存目前播放佇列，記住曲目順序、隨機/循環狀態與播放進度，隨時一鍵接續收聽。';

  @override
  String queueStashSwitched(String name) {
    return '已切換至「$name」';
  }

  @override
  String queueStashLoadedPaused(String name) {
    return '已載入「$name」（暫停）';
  }

  @override
  String queueStashDroppedMissing(int count) {
    return '已略過 $count 首失效曲目';
  }

  @override
  String get queueStashSavePrevious => '儲存原佇列';

  @override
  String get queueStashPreviousDefaultName => '上一個佇列';

  @override
  String get queueStashDefaultPrefix => '佇列';

  @override
  String queueStashSaved(String name) {
    return '已儲存佇列暫存「$name」';
  }

  @override
  String queueStashUpdated(String name) {
    return '已更新佇列暫存「$name」';
  }

  @override
  String queueStashSavedPrevious(String name) {
    return '已將原佇列儲存為「$name」';
  }

  @override
  String get queueStashStartedNew => '已開啟空白佇列';

  @override
  String queueStashSavedAndStartedNew(String name) {
    return '已暫存「$name」並開啟新佇列';
  }

  @override
  String queueStashDeleted(String name) {
    return '已刪除佇列暫存「$name」';
  }

  @override
  String queueStashRenamed(String name) {
    return '已重新命名為「$name」';
  }

  @override
  String queueStashActionFailed(String error) {
    return '佇列暫存操作失敗：$error';
  }

  @override
  String get queueStashBarTooltip => '切換或管理佇列暫存';

  @override
  String get queueStashQuickSaveTooltip => '暫存目前佇列';

  @override
  String get queueStashMoreActions => '暫存操作';

  @override
  String get queueStashCurrentQueueEmpty => '目前佇列為空';

  @override
  String get queueStashUnsupportedTracks => '臨時檔案或外部投放曲目無法儲存為佇列暫存';

  @override
  String get queueStashErrNotFound => '找不到此佇列暫存';

  @override
  String get queueStashErrNoPreviousQueue => '沒有可補存的上一個臨時佇列';

  @override
  String get queueStashErrAllTracksRemoved => '此佇列暫存中的曲目已全部從媒體庫移除，無法還原';

  @override
  String get queueStashErrSpatialMemberActive => '請先退出空間聲場後再切換佇列';

  @override
  String queueStashErrLimitReached(int limit) {
    return '已達到佇列暫存上限（最多 $limit 筆），請先清理舊暫存';
  }

  @override
  String queueStashErrNameTooLong(int max) {
    return '佇列暫存名稱不能超過 $max 個字元';
  }

  @override
  String get sourcesAuthApiKey => 'API 金鑰';

  @override
  String get sourcesAuthUsernamePassword => '使用者名稱與密碼';

  @override
  String get sourcesPasswordLoginNotice => '僅登入一次以換取存取權杖，應用程式不會儲存你的密碼。';
}
