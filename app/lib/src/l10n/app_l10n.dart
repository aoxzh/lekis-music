// 四语本地化层（简体中文默认，完整覆盖 繁體中文 / English / 日本語）。
//
// 通过 [LekisLocale]（由 [LekisApp] 注入）驱动 `context.l10n`、`L10n.arb` 与
// 静态文案辅助 `L10n.tr(zh, en)`；无 [LekisLocale] 祖先（如未配置本地化的独立
// 组件测试）时默认返回简体中文，保证默认中文体验与既有组件测试 100% 稳定。

import 'package:material_ui/material_ui.dart';

import '../bridge/core_api.dart' as core;
import 'generated/app_localizations.dart';
import 'generated/app_localizations_en.dart';
import 'generated/app_localizations_ja.dart';
import 'generated/app_localizations_zh.dart';

class LekisLocale extends StatefulWidget {
  const LekisLocale({super.key, required this.locale, required this.child});

  final Locale locale;
  final Widget child;

  static Locale? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_LekisLocaleScope>()?.locale;

  @override
  State<LekisLocale> createState() => _LekisLocaleState();
}

class _LekisLocaleState extends State<LekisLocale> {
  Locale? _previous;

  void _syncLocale(Locale? locale) {
    L10n._activeLocale = locale;
    if (L10n._hasSyncedLocale && L10n._lastSyncedLocale == locale) return;
    L10n._hasSyncedLocale = true;
    L10n._lastSyncedLocale = locale;
    try {
      core.setUiLocale(locale: L10n.activeLocaleTag);
    } catch (_) {
      try {
        final isNonZh = locale != null && locale.languageCode != 'zh';
        core.setUiLanguage(english: isNonZh);
      } catch (_) {
        // 测试环境未初始化 Rust FFI 时忽略。
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _previous = L10n._activeLocale;
    _syncLocale(widget.locale);
  }

  @override
  void didUpdateWidget(LekisLocale oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncLocale(widget.locale);
  }

  @override
  void dispose() {
    _syncLocale(_previous);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _syncLocale(widget.locale);
    return _LekisLocaleScope(locale: widget.locale, child: widget.child);
  }
}

class _LekisLocaleScope extends InheritedWidget {
  const _LekisLocaleScope({required this.locale, required super.child});

  final Locale locale;

  @override
  bool updateShouldNotify(_LekisLocaleScope oldWidget) =>
      locale != oldWidget.locale;
}

bool _isTraditionalChinese(Locale? locale) {
  if (locale == null || locale.languageCode != 'zh') return false;
  final country = locale.countryCode?.toUpperCase();
  return locale.scriptCode == 'Hant' ||
      country == 'TW' ||
      country == 'HK' ||
      country == 'MO';
}

class L10n {
  const L10n({
    required this.isEnglish,
    this.isTraditionalChinese = false,
    this.isJapanese = false,
  });

  static Locale? _activeLocale;
  static Locale? _lastSyncedLocale;
  static bool _hasSyncedLocale = false;
  static final AppLocalizations _zhArb = AppLocalizationsZh();
  static final AppLocalizations _zhTwArb = AppLocalizationsZhTw();
  static final AppLocalizations _enArb = AppLocalizationsEn();
  static final AppLocalizations _jaArb = AppLocalizationsJa();

  final bool isEnglish;
  final bool isTraditionalChinese;
  final bool isJapanese;

  /// 当前生效语种是否为英文（供静态文案表与枚举 label 使用）。
  static bool get isEnglishActive => _activeLocale?.languageCode == 'en';

  /// 当前生效语种是否为日语。
  static bool get isJapaneseActive => _activeLocale?.languageCode == 'ja';

  /// 当前生效语种是否为繁體中文。
  static bool get isTraditionalChineseActive =>
      _isTraditionalChinese(_activeLocale);

  /// 当前生效语种对应的 BCP-47 语言标签（供诊断信息等上报）。
  static String get activeLocaleTag {
    if (isJapaneseActive) return 'ja-JP';
    if (isEnglishActive) return 'en-US';
    if (isTraditionalChineseActive) return 'zh-TW';
    return 'zh-CN';
  }

  /// 当前生效语种对应的 `gen-l10n` ARB 文案实例（支持无 `BuildContext` 静态文案表与测试环境）。
  static AppLocalizations get arb {
    if (isJapaneseActive) return _jaArb;
    if (isEnglishActive) return _enArb;
    if (isTraditionalChineseActive) return _zhTwArb;
    return _zhArb;
  }

  /// 静态多语选择，配合 [LekisLocale] 实时切换。
  static String tr(String zh, String en, {String? zhTw, String? ja}) {
    if (isJapaneseActive) return ja ?? en;
    if (isEnglishActive) return en;
    if (isTraditionalChineseActive) return zhTw ?? zh;
    return zh;
  }

  static L10n of(BuildContext context) {
    final locale = LekisLocale.maybeOf(context);
    return L10n(
      isEnglish: locale?.languageCode == 'en',
      isTraditionalChinese: _isTraditionalChinese(locale),
      isJapanese: locale?.languageCode == 'ja',
    );
  }

  String pick(String zh, String en, {String? zhTw, String? ja}) {
    if (isJapanese) return ja ?? en;
    if (isEnglish) return en;
    if (isTraditionalChinese) return zhTw ?? zh;
    return zh;
  }

  // 品牌名
  String get appName =>
      pick('月兔音乐', 'Lekis Music', zhTw: '月兔音樂', ja: 'Lekis Music');
  String get brandShort => pick('月兔音乐', 'Lekis', zhTw: '月兔音樂', ja: 'Lekis');

  // 顶层导航
  String get navHome => pick('首页', 'Home', zhTw: '首頁', ja: 'ホーム');
  String get navLibrary => pick('资料库', 'Library', zhTw: '媒體庫', ja: 'ライブラリ');
  String get navSearch => pick('搜索', 'Search', zhTw: '搜尋', ja: '検索');
  String get navPodcasts =>
      pick('播客', 'Podcasts', zhTw: 'Podcast', ja: 'ポッドキャスト');
  String get navSources => pick('音源', 'Sources', zhTw: '來源', ja: 'ソース');
  String get navSettings => pick('设置', 'Settings', zhTw: '設定', ja: '設定');

  // 首页
  String get listeningStats => pick('听歌统计', 'Stats', zhTw: '聆聽統計', ja: '再生統計');
  String get continueListening =>
      pick('继续收听', 'Continue Listening', zhTw: '繼續聆聽', ja: '再生を続ける');
  String get recentlyPlayed =>
      pick('最近播放', 'Recently Played', zhTw: '最近播放', ja: '最近再生した曲');
  String get recentlyAdded =>
      pick('最近添加', 'Recently Added', zhTw: '最近新增', ja: '最近追加した曲');
  String get mostPlayed =>
      pick('最常播放', 'Most Played', zhTw: '最常播放', ja: 'よく聴く曲');
  String get seeAll => pick('查看全部', 'See All', zhTw: '查看全部', ja: 'すべて表示');
  String get quickShuffle =>
      pick('随机漫游', 'Shuffle All', zhTw: '隨機漫遊', ja: 'シャッフル再生');
  String get quickLiked => pick('我的喜欢', 'Liked', zhTw: '我的最愛', ja: 'お気に入り');
  String get quickMostPlayed =>
      pick('常听精选', 'Top Tracks', zhTw: '常聽精選', ja: 'トップトラック');
  String get unknownArtist =>
      pick('未知艺人', 'Unknown Artist', zhTw: '未知藝人', ja: '不明なアーティスト');
  String get welcomeTitle => pick(
    '欢迎使用月兔音乐',
    'Welcome to Lekis Music',
    zhTw: '歡迎使用月兔音樂',
    ja: 'Lekis Music へようこそ',
  );
  String get welcomeMessage => pick(
    '添加本地音乐文件夹、连接 NAS 或媒体服务器，也可以从社区插件库选择在线音源。',
    'Add a local music folder, connect a NAS or media server, or choose an online source from the community plugin catalog.',
    zhTw: '新增本機音樂資料夾、連線 NAS 或媒體伺服器，也可以從社群外掛庫選擇線上來源。',
    ja: 'ローカル音楽フォルダの追加、NAS やメディアサーバーへの接続、コミュニティプラグインからのソース追加ができます。',
  );

  String greetingFor(DateTime now) {
    final hour = now.hour;
    if (hour < 5) {
      return pick('夜深了', 'Late Night', zhTw: '夜深了', ja: 'こんばんは');
    }
    if (hour < 11) {
      return pick('早上好', 'Good Morning', zhTw: '早安', ja: 'おはようございます');
    }
    if (hour < 14) {
      return pick('中午好', 'Good Afternoon', zhTw: '午安', ja: 'こんにちは');
    }
    if (hour < 18) {
      return pick('下午好', 'Good Afternoon', zhTw: '午安', ja: 'こんにちは');
    }
    return pick('晚上好', 'Good Evening', zhTw: '晚安', ja: 'こんばんは');
  }

  // 资料库
  String get segAlbums => pick('专辑', 'Albums', zhTw: '專輯', ja: 'アルバム');
  String get segArtists => pick('艺人', 'Artists', zhTw: '藝人', ja: 'アーティスト');
  String get segSongs => pick('歌曲', 'Songs', zhTw: '歌曲', ja: '曲');
  String get segGenres => pick('流派', 'Genres', zhTw: '曲風', ja: 'ジャンル');
  String get segPlaylists =>
      pick('歌单', 'Playlists', zhTw: '播放清單', ja: 'プレイリスト');
  String get segLiked => pick('喜欢', 'Liked', zhTw: '最愛', ja: 'お気に入り');
  String get segFolders => pick('文件夹', 'Folders', zhTw: '資料夾', ja: 'フォルダ');
  String get coverFlow => pick('封面流', 'Cover Flow', zhTw: '封面瀏覽', ja: 'カバーフロー');

  // 播放器 & 正在播放
  String get lyrics => pick('歌词', 'Lyrics', zhTw: '歌詞', ja: '歌詞');
  String get hideLyrics =>
      pick('隐藏歌词', 'Hide Lyrics', zhTw: '隱藏歌詞', ja: '歌詞を隠す');
  String get queue => pick('播放队列', 'Queue', zhTw: '播放佇列', ja: '再生キュー');
  String get hideQueue =>
      pick('隐藏播放队列', 'Hide Queue', zhTw: '隱藏播放佇列', ja: 'キューを隠す');
  String get miniPlayerMode =>
      pick('迷你播放器', 'Mini Player', zhTw: '迷你播放器', ja: 'ミニプレーヤー');
  String get exitMiniPlayer =>
      pick('返回完整窗口', 'Back to Full Window', zhTw: '返回完整視窗', ja: '通常ウィンドウに戻る');
  String get outputDevice =>
      pick('输出设备', 'Output Device', zhTw: '輸出裝置', ja: '出力デバイス');
  String get mute => pick('静音', 'Mute', zhTw: '靜音', ja: 'ミュート');
  String get unmute => pick('取消静音', 'Unmute', zhTw: '取消靜音', ja: 'ミュート解除');
  String get noLyrics =>
      pick('暂无歌词', 'No Lyrics', zhTw: '暫無歌詞', ja: '歌詞がありません');
  String lyricsSourceName(String source) => switch (source) {
    'qqmusic' || 'plugin:dev.lekis.example.qq-lyrics' => pick(
      'QQ 音乐',
      'QQ Music',
      zhTw: 'QQ 音樂',
      ja: 'QQ Music',
    ),
    _ => source,
  };
  String get notPlaying =>
      pick('未在播放', 'Not Playing', zhTw: '未在播放', ja: '再生していません');
  String volumeTooltip(int pct) =>
      pick('音量 $pct%', 'Volume $pct%', zhTw: '音量 $pct%', ja: '音量 $pct%');

  // 设置：通用与外观
  String get settingsTitle => pick('设置', 'Settings', zhTw: '設定', ja: '設定');
  String get groupMusic => pick('音乐', 'Music', zhTw: '音樂', ja: '音楽');
  String get groupGeneral => pick('通用', 'General', zhTw: '一般', ja: '一般');
  String get groupMore => pick('更多', 'More', zhTw: '更多', ja: 'その他');
  String get searchSettingsHint =>
      pick('查找设置', 'Search settings', zhTw: '搜尋設定', ja: '設定を検索');
  String get language => pick('语言', 'Language', zhTw: '語言', ja: '言語');
  String get languageHint => pick(
    '切换应用界面语言，立即生效',
    'Switch interface language immediately',
    zhTw: '切換介面語言，立即生效',
    ja: '表示言語をすぐに切り替えます',
  );
  String get languageSystem =>
      pick('跟随系统', 'System', zhTw: '跟隨系統', ja: 'システムに従う');
  String get languageZh => '简体中文';
  String get languageZhTw => '繁體中文';
  String get languageEn => 'English';
  String get languageJa => '日本語';

  String get nowPlayingStyle =>
      pick('播放页样式', 'Now Playing Style', zhTw: '播放頁樣式', ja: '再生画面スタイル');
  String get nowPlayingStyleHint => pick(
    '切换正在播放页主视觉：经典封面、复古磁带、随身听卡座或便携 CD 机',
    'Choose the Now Playing visual: classic cover, cassette, Walkman deck, or portable CD player',
    zhTw: '切換正在播放頁主視覺：經典封面、復古卡帶、隨身聽卡座或可攜式 CD 機',
    ja: '再生画面のビジュアルを選択：カバー、カセット、ウォークマンデッキ、またはポータブル CD プレーヤー',
  );
  String get styleCover => pick('封面', 'Cover', zhTw: '封面', ja: 'カバー');
  String get styleCassette => pick('磁带', 'Cassette', zhTw: '卡帶', ja: 'カセット');
  String get styleWalkman =>
      pick('随身听卡座', 'Walkman', zhTw: '隨身聽卡座', ja: 'ウォークマン');
  String get styleCdPlayer =>
      pick('CD 机', 'CD Player', zhTw: 'CD 機', ja: 'CD プレーヤー');
  String get walkmanKeySounds => pick(
    '随身听机械按键音',
    'Walkman Mechanical Key Sounds',
    zhTw: '隨身聽機械按鍵音',
    ja: 'ウォークマン機械キー音',
  );
  String get walkmanKeySoundsHint => pick(
    '按下卡座琴键时播放合成机械卡扣声（独占比特完美模式下自动静音）',
    'Play synthesized mechanical click sounds on Walkman keys (muted automatically in bit-perfect exclusive mode)',
    zhTw: '按下卡座琴鍵時播放合成機械卡扣聲（獨佔位元完美模式下自動靜音）',
    ja: 'デッキキー操作時にクリック音を再生します（排他ビットパーフェクト時は自動ミュート）',
  );
  String get walkmanHaptics => pick(
    '随身听按键触觉反馈',
    'Walkman Key Haptics',
    zhTw: '隨身聽按鍵觸覺回饋',
    ja: 'ウォークマン触覚フィードバック',
  );
  String get walkmanHapticsHint => pick(
    '按压随身听卡座琴键与拨动开关时触发震动反馈',
    'Trigger tactile haptic feedback on Walkman transport keys and switches',
    zhTw: '按壓隨身聽卡座琴鍵與撥動開關時觸發震動回饋',
    ja: 'デッキキーとスイッチ操作時に振動フィードバックを発生させます',
  );

  String get appearance => pick('外观', 'Appearance', zhTw: '外觀', ja: '外観');
  String get playback => pick('播放', 'Playback', zhTw: '播放', ja: '再生');
  String get organize =>
      pick('整理资料库', 'Library Tools', zhTw: '整理媒體庫', ja: 'ライブラリ管理');
  String get multiDeviceSync =>
      pick('多设备同步', 'Multi-Device Sync', zhTw: '多裝置同步', ja: 'マルチデバイス同期');
  String get connect => pick(
    '在其他设备上播放',
    'Play on Other Devices',
    zhTw: '在其他裝置上播放',
    ja: '他のデバイスで再生',
  );
  String get advanced => pick('高级', 'Advanced', zhTw: '進階', ja: '詳細設定');
  String get about => pick('关于', 'About', zhTw: '關於', ja: 'このアプリについて');
}

extension LekisL10nX on BuildContext {
  L10n get l10n => L10n.of(this);
}

extension L10nArbX on L10n {
  /// 当前实例语种对应的 `gen-l10n` ARB 文案实例（随 `context.l10n` 自动订阅语言切换）。
  AppLocalizations get arb {
    if (isJapanese) return L10n._jaArb;
    if (isEnglish) return L10n._enArb;
    if (isTraditionalChinese) return L10n._zhTwArb;
    return L10n._zhArb;
  }
}
