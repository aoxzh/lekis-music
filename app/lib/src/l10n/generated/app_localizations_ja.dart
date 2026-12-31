// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Japanese (`ja`).
class AppLocalizationsJa extends AppLocalizations {
  AppLocalizationsJa([String locale = 'ja']) : super(locale);

  @override
  String get appTitle => 'Lekis Music';

  @override
  String get navHome => 'ホーム';

  @override
  String get navLibrary => 'ライブラリ';

  @override
  String get navPlaylists => 'プレイリスト';

  @override
  String get navSearch => '検索';

  @override
  String get navSources => 'ソース';

  @override
  String get navSettings => '設定';

  @override
  String get actionPlay => '再生';

  @override
  String get actionPause => '一時停止';

  @override
  String get actionCancel => 'キャンセル';

  @override
  String get actionSave => '保存';

  @override
  String get actionRetry => '再試行';

  @override
  String get settingsWriteSharedIndex => '共有スキャンインデックスを書き込む';

  @override
  String get settingsWriteEnrichSidecars => '補完結果をソースフォルダに保存';

  @override
  String get settingsSidecarBackfillNow => '既存の補完結果を今すぐ書き出す';

  @override
  String get desktopLyricsTitle => 'デスクトップ歌詞';

  @override
  String get desktopLyricsToggleTooltip => 'デスクトップ歌詞';

  @override
  String get desktopLyricsShow => 'デスクトップ歌詞を表示';

  @override
  String get desktopLyricsMenuBarShow => 'メニューバー歌詞を表示';

  @override
  String get desktopLyricsMenuBarHint =>
      'macOS のメニューバーに現在の歌詞を表示し、クリックで再生操作できます。デスクトップ歌詞と併用可能です。';

  @override
  String get desktopLyricsShowHint => 'コンパクトな独立歌詞パネルを表示します。メニューバー歌詞と併用できます';

  @override
  String get desktopLyricsLocked => 'オーバーレイをロック（クリック透過）';

  @override
  String get desktopLyricsLockedHint =>
      'ロック中はクリックが下のウィンドウに透過されます。ロックアイコンにカーソルを合わせると、いつでも解除できます';

  @override
  String get desktopLyricsTwoLine => '2行表示';

  @override
  String get desktopLyricsTwoLineHint => '翻訳または次の行の歌詞をあわせて表示';

  @override
  String get desktopLyricsFontSize => '文字サイズ';

  @override
  String get desktopLyricsOpacity => '不透明度';

  @override
  String get syncTitle => 'マルチデバイス同期';

  @override
  String get syncHint => 'NAS や共有フォルダ経由でお気に入り・プレイリスト・再生履歴を同期';

  @override
  String get syncSectionChannel => '同期フォルダ';

  @override
  String get syncChannelHint =>
      'すべてのデバイスからアクセスできるファイルシステムソース（NAS の SMB / WebDAV など）を選択してください。Lekis は .lekis/sync/ に差分操作ログを保存するため、サーバーやアカウントは不要です。';

  @override
  String get syncSourceLabel => '同期ソース';

  @override
  String get syncSourceNone => '同期無効';

  @override
  String get syncNoFilesystemSources =>
      '利用可能なファイルシステムソースがありません（ローカルフォルダ / SMB / WebDAV / NFS / SFTP）。';

  @override
  String get syncAddSourceHint => '先に「ソース」で共有フォルダを追加してから、ここで選択してください';

  @override
  String get syncSectionStatus => '同期ステータス';

  @override
  String get syncSyncNow => '今すぐ同期';

  @override
  String get syncSyncing => '同期中…';

  @override
  String get syncIdle => '準備完了';

  @override
  String get syncUnavailable => '前回の同期に失敗したか、フォルダにアクセスできません';

  @override
  String get syncAutoOnLaunch => '起動時に自動同期';

  @override
  String get syncAutoOnLaunchHint => 'Lekis の起動時に自動で同期します';

  @override
  String get syncNeverSynced => '未同期';

  @override
  String get syncWhatIsSyncedTitle => '同期される内容';

  @override
  String get syncWhatIsSyncedBody =>
      'お気に入り、1〜5つ星の評価、プレイリストと並び順、再生回数、歌詞のオフセット、手動タグ編集を同期します。音声ファイルと端末固有の設定は同期されません。';

  @override
  String syncReport(int pushed, int pulled, int applied) {
    return '送信 $pushed 件 · 受信 $pulled 件 · 適用 $applied 件';
  }

  @override
  String syncLastSynced(String summary) {
    return '前回の同期：$summary';
  }

  @override
  String syncFailed(String detail) {
    return '同期に失敗しました：$detail';
  }

  @override
  String get enrichTitle => 'メタデータの確認';

  @override
  String enrichTitleWithCount(int n) {
    return 'メタデータの確認（$n）';
  }

  @override
  String get enrichAcceptAll => 'すべて承認';

  @override
  String get enrichAcceptAllConfirmTitle => 'すべて承認しますか？';

  @override
  String enrichAcceptAllConfirmBody(int n) {
    return '自動マッチした $n 件のアートワーク・歌詞・タグ更新をすべて適用します。後から曲情報で手動変更することもできます。';
  }

  @override
  String get enrichCancel => 'キャンセル';

  @override
  String get enrichConfirm => 'すべて承認';

  @override
  String enrichAcceptedAll(int n) {
    return '$n 件を承認しました';
  }

  @override
  String get enrichAccept => '承認';

  @override
  String get enrichReject => '却下';

  @override
  String get enrichAccepted => '承認済み';

  @override
  String get enrichRejected => '却下済み';

  @override
  String get enrichEmptyTitle => '確認待ちの項目はありません';

  @override
  String get enrichEmptyBody => '確信度が低いアートワーク・歌詞・タグの候補がここに表示されます。';

  @override
  String get enrichLoadFailed => '確認待ちリストの読み込みに失敗しました';

  @override
  String get enrichRetry => '再試行';

  @override
  String get enrichKindArtwork => 'アートワーク';

  @override
  String get enrichKindLyrics => '歌詞';

  @override
  String get enrichKindTags => 'タグ';

  @override
  String get enrichKindOther => 'その他';

  @override
  String get enrichCurrent => '現在';

  @override
  String get enrichProposed => '候補';

  @override
  String get enrichNone => 'なし';

  @override
  String get enrichUnknownTrack => '不明な曲';

  @override
  String enrichScore(int percent) {
    return '一致度 $percent%';
  }

  @override
  String enrichFromSource(String source) {
    return '取得元：$source';
  }

  @override
  String get enrichUnreadablePayload => 'この候補は解析できないため、却下して問題ありません。';

  @override
  String get enrichTagTitle => 'タイトル';

  @override
  String get enrichTagArtists => 'アーティスト';

  @override
  String get enrichTagAlbum => 'アルバム';

  @override
  String get enrichTagYear => '年';

  @override
  String get enrichTagTrackNo => 'トラック番号';

  @override
  String get enrichTagDiscNo => 'ディスク番号';

  @override
  String get enrichTagGenres => 'ジャンル';

  @override
  String get enrichListSeparator => '、';

  @override
  String get radioTitle => 'インターネットラジオ';

  @override
  String get radioIntro =>
      'Radio Browser の公開ラジオ局です。お気に入りはローカルに保存され、独自のストリーム URL も追加できます。';

  @override
  String get radioTabPopular => '人気';

  @override
  String get radioTabFavorites => 'お気に入り';

  @override
  String get radioTabCustom => 'カスタム';

  @override
  String get radioTabRecent => '最近';

  @override
  String get radioSearchHint => 'ラジオ局を検索（例：Jazz、ニュース、BBC）';

  @override
  String get radioLocalSearchHint => '名称・国・タグで検索';

  @override
  String get radioSortBy => '並び替え';

  @override
  String get radioSortDefault => 'デフォルト順';

  @override
  String get radioSortNameAsc => '名前 A–Z';

  @override
  String get radioSortNameDesc => '名前 Z–A';

  @override
  String get radioNoMatch => '一致するラジオ局がありません';

  @override
  String get radioNoMatchBody => '別の名称、国、言語、またはタグをお試しください。';

  @override
  String get radioClearSearch => '検索をクリア';

  @override
  String get radioSearch => '検索';

  @override
  String get radioClear => 'クリア';

  @override
  String get radioRefresh => '更新';

  @override
  String get radioRetry => '再試行';

  @override
  String get radioAllCountries => 'すべての国';

  @override
  String get radioAllLanguages => 'すべての言語';

  @override
  String get radioAllTags => 'すべてのタグ';

  @override
  String get radioCountry => '国';

  @override
  String get radioLanguage => '言語';

  @override
  String get radioTag => 'タグ / ジャンル';

  @override
  String get radioFilterFailed => 'フィルターの読み込みに失敗したため、定番リストを表示しています';

  @override
  String get radioPopularEmpty => 'ラジオ局が見つかりません';

  @override
  String get radioPopularEmptyBody => '別のキーワードを試すか、国・言語・タグの絞り込みを緩めてください。';

  @override
  String get radioFavoritesEmpty => 'お気に入りのラジオ局はありません';

  @override
  String get radioFavoritesEmptyBody => 'ラジオ局のハートをタップするとここに保存されます。';

  @override
  String get radioCustomEmpty => 'カスタムラジオ局はありません';

  @override
  String get radioCustomEmptyBody =>
      'http/https のストリーム URL を追加するか、M3U / PLS プレイリストを貼り付けてください。';

  @override
  String get radioRecentEmpty => '最近再生したラジオ局はありません';

  @override
  String get radioRecentEmptyBody => 'ラジオ局を再生すると履歴がここに表示されます。';

  @override
  String get radioLoadFailed => 'ラジオ局の読み込みに失敗しました';

  @override
  String get radioLoadMore => 'さらに読み込む';

  @override
  String get radioLoadingMore => '読み込み中…';

  @override
  String get radioNoMore => 'これ以上ラジオ局はありません';

  @override
  String get radioPlay => '再生';

  @override
  String get radioPause => '一時停止';

  @override
  String get radioFavorite => 'お気に入り';

  @override
  String get radioUnfavorite => 'お気に入り解除';

  @override
  String get radioDeleteCustom => 'ラジオ局を削除';

  @override
  String get radioDeleteTitle => 'このラジオ局を削除しますか？';

  @override
  String radioDeleteBody(String name) {
    return '「$name」はこのデバイスおよびお気に入りから削除されます。';
  }

  @override
  String get radioDelete => '削除';

  @override
  String get radioCancel => 'キャンセル';

  @override
  String get radioAddCustom => 'カスタムラジオ局を追加';

  @override
  String get radioAddCustomShort => 'ラジオ局を追加';

  @override
  String get radioFieldName => '名称';

  @override
  String get radioFieldNameHint => '例：マイジャズラジオ';

  @override
  String get radioFieldAddress => 'ストリーム URL / M3U / PLS';

  @override
  String get radioFieldAddressHint =>
      'http:// または https:// で始まる URL を入力するか、M3U / PLS プレイリストのテキストを貼り付けてください';

  @override
  String get radioFieldHomepage => 'ホームページ（任意）';

  @override
  String get radioParseAndSave => '解析して保存';

  @override
  String get radioSaving => '保存中…';

  @override
  String get radioAddressRequired => 'ストリーム URL または M3U / PLS を入力してください';

  @override
  String get radioAdded => 'カスタムラジオ局を追加しました';

  @override
  String get radioDeleted => 'カスタムラジオ局を削除しました';

  @override
  String get radioStarted => '再生中';

  @override
  String get radioPlayed => '再生を開始しました';

  @override
  String get radioFavoriteDone => 'お気に入りに追加しました';

  @override
  String get radioUnfavoriteDone => 'お気に入りから削除しました';

  @override
  String get radioActionFailed => '操作に失敗しました';

  @override
  String get radioNetworkHint =>
      '公開 API がブロックされた場合、Radio Browser のミラーが自動で切り替わります';

  @override
  String get pluginTitle => 'プラグイン';

  @override
  String get pluginManageTitle => 'ローカルプラグイン';

  @override
  String get pluginInstall => 'プラグインをインストール';

  @override
  String get pluginInstallFolder => 'フォルダからインストール';

  @override
  String get pluginInstallZip => '.zip からインストール';

  @override
  String get pluginImportSource => 'オンラインソースをインポート';

  @override
  String get pluginInstallLink => 'リンクからインストール';

  @override
  String get pluginBrowse => 'プラグインカタログを閲覧';

  @override
  String get pluginCatalogTitle => 'プラグインカタログ';

  @override
  String get pluginDefaultSource => 'デフォルトのコミュニティカタログ';

  @override
  String get pluginBuiltinSourceToggle => 'デフォルトのコミュニティカタログを使用';

  @override
  String get pluginBuiltinSourceHint =>
      'オフにすると内蔵のコミュニティカタログは読み込まれず表示されません。自分で追加したプラグインソースやインストール済みプラグインは引き続き利用できます。';

  @override
  String get pluginAddSource => 'プラグインソースを追加';

  @override
  String get pluginSourceUrlLabel => 'プラグインカタログの HTTPS URL';

  @override
  String get pluginSourceUrlHint => 'https://example.com/catalog.json';

  @override
  String get pluginSourceInvalid => 'プラグインソース URL が無効か、すでに追加されています';

  @override
  String get pluginSourceAdded => 'プラグインソースを追加しました';

  @override
  String get pluginSourceRemoved => 'プラグインソースを削除しました';

  @override
  String get pluginRemoveSource => 'プラグインソースを削除';

  @override
  String get pluginSourceLoadFailed => 'プラグインソースを読み込めませんでした';

  @override
  String get pluginSourceEmpty => 'このプラグインソースにはプラグインがありません';

  @override
  String get pluginCatalogLoading => 'プラグインカタログを読み込み中…';

  @override
  String get pluginCatalogFailed => 'プラグインカタログを読み込めませんでした';

  @override
  String get pluginCatalogEmpty => 'カタログにプラグインがありません';

  @override
  String get pluginDownloadInstall => 'ダウンロードしてインストール';

  @override
  String get pluginChecksumMismatch =>
      'パッケージの SHA-256 がカタログと一致しないため、インストールを中止しました。';

  @override
  String get pluginProviderNotice =>
      'プラグインはコミュニティのサードパーティ開発者によって作成・保守されており、Lekis Music が提供するものではありません。Lekis Music およびコンテンツ権利者（Bilibili など）はこれらのプラグインと提携・推奨・関係しておらず、提供されるコンテンツやサービスについては各プラグイン作者および各権利者が責任を負います。';

  @override
  String get pluginSourceHint =>
      'ソースプラグインをインストールすると、「検索」でそのソースを選択できるようになります。プラグイン作者が提供する ZIP パッケージや HTTPS リンクからのインストールにも対応しています。';

  @override
  String get pluginInstallHint =>
      'パッケージのルート直下、または単一の最上位フォルダ内に plugin.json が含まれている必要があります';

  @override
  String get pluginInstallCancel => 'キャンセル';

  @override
  String get pluginInstalled => 'プラグインをインストールしました';

  @override
  String get pluginInstallFailed => 'プラグインのインストールに失敗しました';

  @override
  String get pluginInstallInvalid => 'プラグインパッケージが無効か、すでにインストールされています';

  @override
  String get pluginInstallNoPath => 'ファイルパスが選択されていません';

  @override
  String get pluginInstallFolderUnsupported =>
      'Android ではフォルダを直接読み込めないため、プラグインフォルダを .zip に圧縮してインストールしてください。';

  @override
  String get pluginEmptyTitle => 'インストール済みのプラグインはありません';

  @override
  String get pluginEmptyHint => 'プラグインで歌詞・アートワーク・ソースなどの機能を追加できます';

  @override
  String get pluginLoadFailed => 'プラグイン一覧の読み込みに失敗しました';

  @override
  String get pluginRetry => '再試行';

  @override
  String get pluginRefresh => '更新';

  @override
  String get pluginEnabled => '有効';

  @override
  String get pluginDisabled => '無効';

  @override
  String get pluginRemove => 'プラグインを削除';

  @override
  String get pluginRemoveTitle => 'プラグインを削除しますか？';

  @override
  String pluginRemoveBody(String name) {
    return '「$name」とそのプラグインデータが削除されます。この操作は元に戻せません。';
  }

  @override
  String get pluginCancel => 'キャンセル';

  @override
  String get pluginConfirmRemove => '削除';

  @override
  String get pluginRemoved => 'プラグインを削除しました';

  @override
  String get pluginRemoveFailed => 'プラグインの削除に失敗しました';

  @override
  String get pluginActionFailed => '操作に失敗しました';

  @override
  String get pluginManifestError => 'マニフェストエラー';

  @override
  String get pluginInvalidManifest => '無効なマニフェスト';

  @override
  String get pluginDetails => '詳細と設定';

  @override
  String get pluginInfo => '情報';

  @override
  String get pluginVersion => 'バージョン';

  @override
  String get pluginKind => '種類';

  @override
  String get pluginRuntime => 'ランタイム';

  @override
  String get pluginAuthor => '作者';

  @override
  String get pluginHomepage => 'ホームページ';

  @override
  String get pluginDirectory => 'ディレクトリ';

  @override
  String get pluginEntry => 'エントリファイル';

  @override
  String get pluginPermissions => '権限';

  @override
  String get pluginNoPermissions => '追加の権限なし';

  @override
  String get pluginNetwork => 'ネットワーク';

  @override
  String get pluginRequestHeaders => 'リクエストヘッダー';

  @override
  String get pluginProcess => '外部プロセス';

  @override
  String get pluginWebSignIn => 'Web サインイン';

  @override
  String get pluginStorage => 'ストレージ';

  @override
  String get pluginSettings => 'プラグイン設定';

  @override
  String get pluginNoSettings => 'このプラグインに設定可能な項目はありません。';

  @override
  String get pluginSettingsLoadFailed => 'プラグイン設定の読み込みに失敗しました';

  @override
  String get pluginSaveSettings => '設定を保存';

  @override
  String get pluginSettingsSaved => 'プラグイン設定を保存しました';

  @override
  String get pluginSettingsFailed => 'プラグイン設定の保存に失敗しました';

  @override
  String get pluginSecretKept => '空欄のままにすると保存済みの値を維持します';

  @override
  String get pluginSecretSaved => '保存済み（非表示）';

  @override
  String get pluginSettingKey => 'キー';

  @override
  String get pluginHelp => 'ヘルプ';

  @override
  String get pluginPluginDir => 'ローカルプラグインフォルダ';

  @override
  String get pluginPluginDirHint =>
      'プラグインフォルダや .zip ファイルをここに配置すると、次回起動時に読み込まれます';

  @override
  String get pluginCopyPath => 'パスをコピー';

  @override
  String get pluginCopied => 'コピーしました';

  @override
  String get pluginOpenInExplorer => 'エクスプローラーで開く';

  @override
  String get pluginClose => '閉じる';

  @override
  String get pluginSettingsEmpty => '設定項目は定義されていません';

  @override
  String get pluginCheckUpdates => 'アップデートを確認';

  @override
  String get pluginSignature => 'マニフェスト署名';

  @override
  String get pluginVerifySignature => '信頼済み公開鍵で検証';

  @override
  String get podcastTitle => 'ポッドキャスト';

  @override
  String get podcastEyebrow => 'ポッドキャスト';

  @override
  String get podcastTabSubscriptions => '購読';

  @override
  String get podcastTabDiscover => '見つける';

  @override
  String get podcastSearchHint => 'ポッドキャストを検索、または RSS URL を貼り付け';

  @override
  String get podcastClear => 'クリア';

  @override
  String get podcastRefresh => '更新';

  @override
  String get podcastRefreshAll => 'すべて更新';

  @override
  String get podcastRetry => '再試行';

  @override
  String get podcastRegion => '地域';

  @override
  String get podcastAllGenres => 'すべて';

  @override
  String get podcastTopCharts => 'ランキング';

  @override
  String get podcastSearchResults => '検索結果';

  @override
  String get podcastAddByUrl => 'RSS URL で追加';

  @override
  String get podcastAddByUrlBody => 'RSS / Atom および feed:// URL に対応しています。';

  @override
  String get podcastAdd => '追加';

  @override
  String get podcastCancel => 'キャンセル';

  @override
  String get podcastImportOpml => 'OPML をインポート';

  @override
  String get podcastExportOpml => 'OPML をエクスポート';

  @override
  String get podcastRadio => 'インターネットラジオ';

  @override
  String get podcastMore => 'その他';

  @override
  String get podcastSubscribe => '購読';

  @override
  String get podcastSubscribed => '購読中';

  @override
  String get podcastUnsubscribe => '購読解除';

  @override
  String get podcastSubscribedDone => '購読しました';

  @override
  String get podcastUnsubscribedDone => '購読を解除しました';

  @override
  String get podcastMarkPlayed => '再生済みにする';

  @override
  String get podcastMarkUnplayed => '未再生にする';

  @override
  String get podcastMarkAllPlayed => 'すべて再生済みにする';

  @override
  String get podcastPlayed => '再生済み';

  @override
  String get podcastPlay => '再生';

  @override
  String get podcastResume => '続きから再生';

  @override
  String get podcastOpenLink => 'エピソードのリンクをコピー';

  @override
  String get podcastLinkCopied => 'リンクをコピーしました';

  @override
  String get podcastContinueListening => '続けて聴く';

  @override
  String get podcastLatestEpisodes => '最新のエピソード';

  @override
  String get podcastMySubscriptions => '購読中の番組';

  @override
  String get podcastEpisodes => 'エピソード';

  @override
  String get podcastLoadMore => 'さらに読み込む';

  @override
  String get podcastSubscriptionsEmpty => '購読中のポッドキャストはありません';

  @override
  String get podcastSubscriptionsEmptyBody =>
      '「見つける」でランキングを探すか、検索・RSS URL の貼り付け・OPML インポートで番組を追加できます。';

  @override
  String get podcastGoDiscover => '見つけるを開く';

  @override
  String get podcastSearchEmpty => '番組が見つかりません';

  @override
  String get podcastSearchEmptyBody => '別のキーワードを試すか、RSS URL を貼り付けてください。';

  @override
  String get podcastChartEmpty => 'この地域のランキングデータはありません';

  @override
  String get podcastEpisodesEmpty => '再生可能なエピソードはまだありません';

  @override
  String get podcastLoadFailed => 'ポッドキャストの読み込みに失敗しました';

  @override
  String get podcastNetworkHint =>
      'ネットワーク接続を確認してください。エピソードは番組の RSS フィードから直接取得されます。';

  @override
  String get podcastActionFailed => '操作に失敗しました';

  @override
  String get podcastOpening => '番組を読み込み中…';

  @override
  String podcastExported(String name) {
    return '$name を保存しました';
  }

  @override
  String podcastUnplayedCount(int n) {
    return '未再生 $n 件';
  }

  @override
  String podcastEpisodeCount(int n) {
    return '$n エピソード';
  }

  @override
  String podcastLastError(String e) {
    return '前回の更新に失敗しました：$e';
  }

  @override
  String get podcastRegionCn => '中国';

  @override
  String get podcastRegionHk => '香港';

  @override
  String get podcastRegionTw => '台湾';

  @override
  String get podcastRegionSg => 'シンガポール';

  @override
  String get podcastRegionMy => 'マレーシア';

  @override
  String get podcastRegionUs => 'アメリカ';

  @override
  String get podcastRegionGb => 'イギリス';

  @override
  String get podcastRegionCa => 'カナダ';

  @override
  String get podcastRegionAu => 'オーストラリア';

  @override
  String get podcastRegionJp => '日本';

  @override
  String get podcastRegionKr => '韓国';

  @override
  String get podcastRegionDe => 'ドイツ';

  @override
  String get podcastRegionFr => 'フランス';

  @override
  String get podcastRegionEs => 'スペイン';

  @override
  String get podcastRegionIt => 'イタリア';

  @override
  String get podcastRegionBr => 'ブラジル';

  @override
  String get podcastRegionIn => 'インド';

  @override
  String get podcastGenre1321 => 'ビジネス';

  @override
  String get podcastGenre1318 => 'テクノロジー';

  @override
  String get podcastGenre1324 => '社会・文化';

  @override
  String get podcastGenre1303 => 'コメディ';

  @override
  String get podcastGenre1489 => 'ニュース';

  @override
  String get podcastGenre1304 => '教育';

  @override
  String get podcastGenre1487 => '歴史';

  @override
  String get podcastGenre1301 => 'アート';

  @override
  String get podcastGenre1309 => 'テレビ・映画';

  @override
  String get podcastGenre1310 => '音楽';

  @override
  String get podcastGenre1533 => '科学';

  @override
  String get podcastGenre1512 => '健康';

  @override
  String get podcastGenre1502 => 'レジャー';

  @override
  String get podcastGenre1305 => 'キッズ・ファミリー';

  @override
  String get podcastGenre1488 => '実録犯罪';

  @override
  String get podcastGenre1483 => 'フィクション';

  @override
  String get podcastGenre1545 => 'スポーツ';

  @override
  String get podcastGenre1314 => '宗教・スピリチュアル';

  @override
  String get connectTitle => '他のデバイスで再生';

  @override
  String get connectThisDevice => 'このデバイス';

  @override
  String get connectListening => '待機中 — 同じ LAN 内のデバイスから接続できます';

  @override
  String get connectNotListening => '待機していません';

  @override
  String get connectPortLabel => 'ポート';

  @override
  String get connectRenamed => '名前を変更';

  @override
  String get connectRenameTitle => 'デバイス名';

  @override
  String get connectRenameHint => '他のデバイスに表示される名前';

  @override
  String get connectAllowControl => 'リモート操作を許可';

  @override
  String get connectAllowControlHint => 'オフにすると検出を停止し、接続中のリモコンを切断します';

  @override
  String get connectControlledBy => 'リモート操作中';

  @override
  String get connectIncomingPairing => 'ペアリング要求';

  @override
  String get connectIncomingPairingBody => 'もう一方のデバイスでこのペアリングコードを入力してください：';

  @override
  String get connectPairingCode => 'ペアリングコード';

  @override
  String get connectClose => '閉じる';

  @override
  String get connectPaired => 'ペアリング済み';

  @override
  String get connectNearby => 'LAN 内のデバイス';

  @override
  String get connectNearbyHint => '同じネットワーク上で両方のデバイスで Lekis を開いてください';

  @override
  String get connectNoDevices =>
      'デバイスがまだ見つかりません。別のデバイスで Lekis を開くか、IP アドレスで追加してください。';

  @override
  String get connectSearching => '検索中…';

  @override
  String get connectPair => 'ペアリング';

  @override
  String get connectConnect => '接続';

  @override
  String get connectDisconnect => '切断';

  @override
  String get connectForget => '登録解除';

  @override
  String get connectConnected => '接続済み';

  @override
  String get connectOffline => 'オフライン';

  @override
  String get connectPlayHere => 'このデバイスで再生';

  @override
  String get connectRemote => 'リモコン';

  @override
  String get connectAddByAddress => 'アドレスで追加';

  @override
  String get connectAddByAddressHint =>
      'マルチキャストがブロックされている場合は IP とポートを手動入力してください';

  @override
  String get connectHost => 'ホスト';

  @override
  String get connectHostHint => '例：192.168.1.20';

  @override
  String get connectPort => 'ポート';

  @override
  String get connectAdd => '追加';

  @override
  String get connectCancel => 'キャンセル';

  @override
  String get connectPairTitle => 'デバイスをペアリング';

  @override
  String get connectPairBody => '相手のデバイスに表示された6桁のペアリングコードを入力してください：';

  @override
  String get connectPairCodeLabel => 'ペアリングコード';

  @override
  String get connectPairConfirm => 'ペアリング';

  @override
  String get connectPairRetry => 'コードが正しくありません。もう一度お試しください';

  @override
  String get connectPairFailed => 'ペアリングに失敗しました';

  @override
  String get connectUnreachable =>
      'デバイスに接続できません。同じネットワーク上で Lekis を開いた状態にしてください';

  @override
  String get connectTransferTitle => '再生を転送';

  @override
  String get connectTransferBody => '現在の再生キューと再生位置を転送し、このデバイスでは一時停止します。';

  @override
  String get connectNothingPlaying => '再生中の曲はありません';

  @override
  String get connectTransferDone => '他のデバイスで再生を開始しました';

  @override
  String get connectTransferPartial => '一部の曲は利用できなかったためスキップしました';

  @override
  String get connectTransferFailed => '転送に失敗しました';

  @override
  String get connectNoDevicesToPlay => 'ペアリング済みのデバイスがありません';

  @override
  String get connectDevices => 'デバイス';

  @override
  String get connectPickerTooltip => '他のデバイスで再生';

  @override
  String get connectPickerTitle => '再生デバイスを選択';

  @override
  String get connectPickerHint =>
      'デバイスをタップすると再生を転送します。右の「リモコン」をタップすると転送せずに操作のみ行います。';

  @override
  String get connectPickerEmpty => '同じ LAN 内に他の Lekis デバイスが見つかりません。';

  @override
  String get connectThisDeviceNow => 'このデバイスで再生中';

  @override
  String get connectBackToThisDevice => 'このデバイスに戻す';

  @override
  String get connectControlOnly => 'リモコン';

  @override
  String get connectNotPaired => '未ペアリング';

  @override
  String get connectPlayingOn => '再生中のデバイス';

  @override
  String get connectNothingOnRemote => 'そのデバイスでは何も再生されていません';

  @override
  String get connectUpNext => '次に再生';

  @override
  String get connectVolume => '音量';

  @override
  String get connectStopControlling => 'リモコン操作を終了';

  @override
  String get connectRemoteOffline => 'リモートデバイスとの接続が切れました';

  @override
  String connectPlayingOnDevice(String name) {
    return '$name で再生中';
  }

  @override
  String get connectCastSectionTitle => 'Chromecast・DLNA スピーカー';

  @override
  String get connectCastRefresh => 'キャストデバイスを再スキャン';

  @override
  String get connectCastScanning => 'LAN 内の Chromecast・DLNA デバイスを検索中…';

  @override
  String get connectCastEmpty =>
      '同じ LAN 内に Chromecast または DLNA スピーカーが見つかりません。更新をタップして再スキャンしてください。';

  @override
  String connectCastActiveOn(String name) {
    return '$name にキャスト中';
  }

  @override
  String get connectCastStop => 'キャストを停止';

  @override
  String get connectCastNothingPlaying => 'キャストする前に曲を再生してください';

  @override
  String get connectCastFailed => 'キャストに失敗しました';

  @override
  String get connectSpatialTitle => 'マルチデバイス空間オーディオ';

  @override
  String get connectSpatialBetaNotice =>
      'ベータ機能：LAN マルチデバイス同期は調整中です。わずかなズレがある場合は下の遅延スライダーで微調整してください。';

  @override
  String get connectSpatialSubtitle => '複数のデバイスを組み合わせてステレオペア、2.1ch、サラウンド音場を構築';

  @override
  String get connectSpatialStageHint => 'ノードをドラッグしてスピーカーを配置、タップで定位テスト音を再生';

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
    return '空間オーディオ稼働中 · $count 台のデバイス';
  }

  @override
  String get connectSpatialMemberWaiting => 'ホストの再生を待機中…';

  @override
  String get connectSpatialAdjust => '音場を設定';

  @override
  String get connectSpatialDisband => 'グループを解散';

  @override
  String get connectSpatialLeave => 'グループから退出';

  @override
  String connectSpatialStartWithCount(int count) {
    return '空間オーディオを開始（$count 台）';
  }

  @override
  String get connectSpatialApply => '適用';

  @override
  String get connectSpatialLocate => '定位音';

  @override
  String get connectSpatialSyncClick => '同期クリック音';

  @override
  String get connectSpatialSyncClickHint =>
      '全デバイスに同期クリック音を送信しました。音が重なるまで遅延スライダーを調整してください';

  @override
  String get connectSpatialGain => 'ゲイン';

  @override
  String get connectSpatialDelay => '遅延補正';

  @override
  String get connectSpatialDevicesHeader => '参加デバイス';

  @override
  String get connectSpatialEmptyHint =>
      '同じ LAN 内の別デバイスで Lekis を開くと、ステレオやサラウンドグループを作成できます';

  @override
  String get connectSpatialNeedDevices => '少なくとも1台のデバイスを選択してください';

  @override
  String get connectSpatialFailed => '空間グループの操作に失敗しました';

  @override
  String get connectSpatialConnecting => '接続中…';

  @override
  String get connectSpatialSynced => '同期済み';

  @override
  String get connectSpatialRoleLabelTitle => 'チャンネル割り当て';

  @override
  String get playlistOk => 'OK';

  @override
  String get playlistCancel => 'キャンセル';

  @override
  String get playlistSave => '保存';

  @override
  String get playlistDelete => '削除';

  @override
  String get playlistCreate => '作成';

  @override
  String get playlistClose => '閉じる';

  @override
  String get playlistOpen => '開く';

  @override
  String get playlistRename => '名前を変更';

  @override
  String get playlistRetry => '再試行';

  @override
  String get playlistPlay => '再生';

  @override
  String get playlistNameLabel => 'プレイリスト名';

  @override
  String get playlistNameEmpty => '名前を入力してください';

  @override
  String get playlistDeleteTitle => 'プレイリストを削除しますか？';

  @override
  String playlistDeleteSmartBody(String name) {
    return '「$name」とそのルールが削除されます。音楽ファイルには影響しません。';
  }

  @override
  String playlistDeleteBody(String name) {
    return '「$name」を削除します。音楽ファイルには影響しません。';
  }

  @override
  String playlistActionFailed(String e) {
    return '操作に失敗しました：$e';
  }

  @override
  String playlistDeleted(String name) {
    return '「$name」を削除しました';
  }

  @override
  String get playlistRenameTitle => 'プレイリスト名を変更';

  @override
  String get playlistDuplicate => 'プレイリストを複製';

  @override
  String get playlistDuplicateTitle => 'プレイリストとして複製';

  @override
  String playlistDuplicateName(String name) {
    return '$name のコピー';
  }

  @override
  String get playlistDuplicating => 'プレイリストを複製中';

  @override
  String playlistDuplicated(String name, int count) {
    return '$count 曲を「$name」にコピーしました';
  }

  @override
  String playlistDuplicatedSmart(String name) {
    return 'スマートプレイリスト「$name」を複製しました';
  }

  @override
  String get playlistDuplicateSmartUnsupported =>
      'スマートプレイリストは通常プレイリストとして複製できません';

  @override
  String get playlistMergePlaylist => 'プレイリストを統合';

  @override
  String get playlistMergePickTitle => '統合するプレイリストを選択';

  @override
  String playlistMergeBody(String name, int count) {
    return '「$name」の $count 曲をこのプレイリストの末尾に追加します。';
  }

  @override
  String get playlistMergeAction => '統合';

  @override
  String get playlistMergeNoOthers => '統合できる他のプレイリストがありません';

  @override
  String get playlistMergeSmartTarget => 'スマートプレイリストには曲を統合できません';

  @override
  String get playlistMergingPlaylist => 'プレイリストを統合中';

  @override
  String get playlistCopyPlaylist => 'プレイリストをコピー';

  @override
  String playlistCopiedPlaylist(int n) {
    return 'プレイリストの $n 曲をコピーしました';
  }

  @override
  String get playlistNothingToCopy => 'コピーできる曲がありません';

  @override
  String playlistCopyPlaylistFailed(String e) {
    return 'プレイリストのコピーに失敗しました：$e';
  }

  @override
  String get playlistCopyTrackList => '曲リストをコピー';

  @override
  String playlistCopiedTrackList(int n) {
    return '$n 曲をコピーしました';
  }

  @override
  String get playlistNoTracksToCopy => 'コピーできる曲がありません';

  @override
  String playlistCopyTracksFailed(String e) {
    return 'コピーに失敗しました：$e';
  }

  @override
  String get playlistSaveAsPlaylist => 'プレイリストとして保存';

  @override
  String get playlistSavingPlaylist => 'プレイリストを保存中';

  @override
  String get playlistNoTracksToSave => '保存できる曲がありません';

  @override
  String get playlistSavePlaylistEmpty => '保存された曲がありません';

  @override
  String get playlistRemoveDuplicates => '重複を削除';

  @override
  String get playlistRemoveDuplicatesTitle => '重複する曲を削除しますか？';

  @override
  String playlistRemoveDuplicatesBody(int count) {
    return '重複する $count 件を削除し、各曲の最初の項目のみ残します。';
  }

  @override
  String get playlistRemovingDuplicates => '重複を削除中';

  @override
  String get playlistNoDuplicates => '重複する曲はありません';

  @override
  String get playlistRemoveMissing => '欠損した曲を削除';

  @override
  String get playlistRemoveMissingTitle => '欠損した曲を削除しますか？';

  @override
  String playlistRemoveMissingBody(int count) {
    return '利用できない $count 件を削除します。その他の曲はそのまま残ります。';
  }

  @override
  String get playlistRemovingMissing => '欠損した曲を削除中';

  @override
  String get playlistNoMissing => '欠損した曲はありません';

  @override
  String get playlistSelectEntries => '曲を選択';

  @override
  String get playlistRemoveSelected => '選択した曲を削除';

  @override
  String playlistRemoveSelectedTitle(int count) {
    return '選択した $count 曲を削除しますか？';
  }

  @override
  String playlistRemoveSelectedBody(int count) {
    return 'プレイリストから $count 件を削除します。音楽ファイルには影響しません。';
  }

  @override
  String get playlistSelectionExpired => '選択内容が変更されました。もう一度曲を選択してください';

  @override
  String get playlistRemovingSelected => '選択した曲を削除中';

  @override
  String get playlistSortPlaylist => 'プレイリストを並び替え';

  @override
  String get playlistSortByTitle => 'タイトル順';

  @override
  String get playlistSortByArtist => 'アーティスト順';

  @override
  String get playlistSortByAlbum => 'アルバム順';

  @override
  String get playlistSortByAdded => '追加日順';

  @override
  String get playlistSortByDuration => '再生時間順';

  @override
  String get playlistReverseOrder => '逆順にする';

  @override
  String get playlistShuffleOrder => 'ランダム順にする';

  @override
  String get playlistShufflePlay => 'シャッフル再生';

  @override
  String get playlistSearchPlaylist => 'プレイリスト内を検索';

  @override
  String get playlistClearSearch => 'クリア';

  @override
  String get playlistNoMatchingTracks => '一致する曲がありません';

  @override
  String get playlistSortConfirmTitle => 'プレイリストを並び替えますか？';

  @override
  String playlistSortConfirmBody(String label) {
    return 'プレイリストを「$label」で並び替えて保存します。';
  }

  @override
  String get playlistSortingPlaylist => 'プレイリストを並び替え中';

  @override
  String get playlistSortedPlaylist => 'プレイリストを並び替えました';

  @override
  String playlistSortPartial(int failed) {
    return '並び替えを完了しました（$failed 件の移動に失敗）';
  }

  @override
  String get playlistNothingToSort => '並び替える曲がありません';

  @override
  String get playlistAlreadySorted => 'すでにこの順序に並んでいます';

  @override
  String get playlistSmartSubtitle => 'スマートプレイリスト · リアルタイム適用';

  @override
  String get playlistKindSmart => 'スマート';

  @override
  String get playlistKindPlaylist => 'プレイリスト';

  @override
  String playlistCreatedAndAdded(String name) {
    return '「$name」を作成して追加しました';
  }

  @override
  String playlistAddedTo(String name) {
    return '「$name」に追加しました';
  }

  @override
  String playlistAlreadyIn(String name) {
    return '「$name」にはすでに追加されています';
  }

  @override
  String playlistAddFailed(String e) {
    return '追加できませんでした：$e';
  }

  @override
  String playlistCreateFailed(String e) {
    return '作成できませんでした：$e';
  }

  @override
  String playlistLoadFailed(String e) {
    return '読み込めませんでした：$e';
  }

  @override
  String get playlistNewPlaylist => '新規プレイリスト';

  @override
  String get playlistNewSmartPlaylist => '新規スマートプレイリスト';

  @override
  String get playlistCreateAndAdd => '作成して追加';

  @override
  String get playlistAddToPlaylist => 'プレイリストに追加';

  @override
  String get playlistAddingTracks => 'プレイリストに追加中';

  @override
  String get playlistNewShort => '新規';

  @override
  String get playlistNoPlaylistsCreate => 'プレイリストがありません — 先に作成してください';

  @override
  String get playlistSmartNotAddable => 'スマートプレイリストはルールで管理されるため、手動追加できません';

  @override
  String get playlistMyPlaylists => 'マイプレイリスト';

  @override
  String get playlistImportPlaylist => 'プレイリストをインポート';

  @override
  String get playlistListLoadFailed => 'プレイリストを読み込めませんでした';

  @override
  String get playlistPlaylistActions => 'プレイリスト操作';

  @override
  String get playlistEditRules => 'ルールを編集';

  @override
  String get playlistEmptyTitle => 'プレイリストはありません';

  @override
  String get playlistEmptyMessage => '通常のプレイリストを作成するか、ルールからスマートプレイリストを作成しましょう';

  @override
  String playlistPlaylistLoadFailed(String e) {
    return 'プレイリストを読み込めませんでした：$e';
  }

  @override
  String playlistEntriesLoadFailed(String e) {
    return '項目を読み込めませんでした：$e';
  }

  @override
  String playlistRulesEvalFailed(String e) {
    return 'ルールを評価できませんでした：$e';
  }

  @override
  String get playlistDownloadPlaylist => 'ダウンロード';

  @override
  String get playlistExportPlaylist => 'プレイリストをエクスポート';

  @override
  String get playlistDeletePlaylist => 'プレイリストを削除';

  @override
  String get playlistTrackUnavailable => '（利用できない曲）';

  @override
  String get playlistMoveUp => '上へ移動';

  @override
  String get playlistMoveDown => '下へ移動';

  @override
  String get playlistMoveToTop => '先頭へ移動';

  @override
  String get playlistMoveToBottom => '末尾へ移動';

  @override
  String get playlistEntryActions => '項目の操作';

  @override
  String get playlistRemoveFromPlaylist => 'プレイリストから削除';

  @override
  String get playlistSmartEmpty => '条件に一致する曲はまだありません';

  @override
  String get playlistStaticEmpty => 'プレイリストは空です — 曲のメニューから追加してください';

  @override
  String get playlistImportSummaryEmpty => 'ファイルに項目がないため、空のプレイリストを作成しました。';

  @override
  String get playlistImportedName => 'インポートされたプレイリスト';

  @override
  String get playlistSmartNotExportable => 'スマートプレイリストには固定項目がないためエクスポートできません';

  @override
  String get playlistM3uSubtitle => '多くのプレーヤー、カーオーディオ、NAS に対応';

  @override
  String get playlistXspfSubtitle => 'XML 形式。アーティストやタイトルのメタデータを保持';

  @override
  String playlistExportFormat(String format) {
    return '$format をエクスポート';
  }

  @override
  String get playlistM3uExportHint =>
      'UTF-8 の .m3u8 ファイルです。コピーして他の場所に貼り付けるか、この端末に保存できます。';

  @override
  String get playlistXspfExportHint =>
      'アーティストやタイトル情報を保持した UTF-8 の .xspf（XML）ファイルです。他のプレーヤーへのインポートに適しています。';

  @override
  String get playlistCopy => 'コピー';

  @override
  String get playlistSaveFile => 'ファイルを保存';

  @override
  String playlistSaved(String fileName) {
    return '$fileName を保存しました';
  }

  @override
  String get playlistPickPlaylistFile => 'プレイリストファイルを選択';

  @override
  String get playlistImportNoContent => 'プレイリストファイルを選択するか、内容を貼り付けてください';

  @override
  String get playlistChooseFile => 'ファイルを選択';

  @override
  String get playlistPasteFromClipboard => 'クリップボードから貼り付け';

  @override
  String get playlistImportHint =>
      '.m3u / .m3u8 / .xspf の内容をここに貼り付けるか、上の「ファイルを選択」をタップしてください';

  @override
  String get playlistImporting => 'インポート中…';

  @override
  String get playlistImport => 'インポート';

  @override
  String get playlistImportDone => 'インポート完了';

  @override
  String playlistImportCounts(int matched, int unmatched) {
    return '$matched 件一致 · $unmatched 件不一致';
  }

  @override
  String get playlistUnmatchedPaths => '一致しなかったパス';

  @override
  String get playlistOpenPlaylist => 'プレイリストを開く';

  @override
  String get playlistSmartRulesTitle => 'スマートプレイリストのルール';

  @override
  String get playlistRulesIntro =>
      'ルールはリアルタイムに評価されます。AND / OR グループは自由にネストできます。';

  @override
  String get playlistSaveRules => 'ルールを保存';

  @override
  String get playlistCondition => '条件';

  @override
  String get playlistNot => '否定（NOT）';

  @override
  String get playlistMatchAll => 'すべてに一致（AND）';

  @override
  String get playlistMatchAny => 'いずれかに一致（OR）';

  @override
  String get playlistDeleteGroup => 'グループを削除';

  @override
  String get playlistEmptyOr => '空の OR グループはどの曲にも一致しません';

  @override
  String get playlistEmptyAnd => '空の AND グループはすべての曲に一致します';

  @override
  String get playlistAddCondition => '条件を追加';

  @override
  String get playlistAddOrGroup => 'OR グループを追加';

  @override
  String get playlistAnyHolds => 'グループ内のいずれかの条件に一致';

  @override
  String get playlistAllHold => 'グループ内のすべての条件に一致';

  @override
  String get playlistField => 'フィールド';

  @override
  String get playlistDeleteCondition => '条件を削除';

  @override
  String get playlistValue => '値';

  @override
  String get playlistValueList => '値（カンマ区切り）';

  @override
  String get playlistYes => 'はい';

  @override
  String get playlistNo => 'いいえ';

  @override
  String get playlistMin => '最小値';

  @override
  String get playlistMax => '最大値';

  @override
  String get playlistOtherSettings => 'その他の設定';

  @override
  String get playlistLimitLabel => '最大曲数（空欄 = 無制限、上限 5000）';

  @override
  String get playlistSort => '並び替え';

  @override
  String get playlistSortDefault => 'デフォルト';

  @override
  String get playlistDescending => '降順';

  @override
  String playlistRulesInvalid(String e) {
    return '無効なルール：$e';
  }

  @override
  String get playlistPreviewing => 'プレビュー中…';

  @override
  String get playlistSyncFromServer => 'サーバーのプレイリストを同期';

  @override
  String get playlistSyncFromServerTitle => 'サーバーからプレイリストを同期';

  @override
  String get playlistSyncFromServerHint =>
      'メディアサーバーからプレイリストを取得し、双方向同期としてリンクします';

  @override
  String get playlistSyncAllServers => 'すべてのメディアサーバーを同期';

  @override
  String get playlistNoMediaServers =>
      'OpenSubsonic / Jellyfin / Emby / Plex メディアサーバーが設定されていません';

  @override
  String get playlistPushToServer => 'メディアサーバーへプッシュ';

  @override
  String get playlistPushToServerTitle => 'プレイリストをサーバーへプッシュ';

  @override
  String playlistPushToServerHint(String name) {
    return '選択したサーバー上に「$name」を作成し、双方向同期としてリンクします（そのサーバーの曲のみ対象）';
  }

  @override
  String playlistPushedPlaylistToServer(String name, String server) {
    return '「$name」を「$server」へプッシュし、双方向同期を有効にしました';
  }

  @override
  String get settingsTitle => '設定';

  @override
  String get settingsGroupMusic => '音楽';

  @override
  String get settingsGroupGeneral => '一般';

  @override
  String get settingsGroupMore => 'その他';

  @override
  String get settingsPlaybackHint => '出力デバイス、ギャップレス再生、EQ、スリープタイマー';

  @override
  String get settingsAppearanceHint => 'テーマ、言語、再生画面スタイルと歌詞';

  @override
  String get settingsAppearanceHintDesktop => 'テーマ、言語、再生画面スタイルと歌詞';

  @override
  String get settingsSearchHint => '設定を検索';

  @override
  String get settingsSearchEmpty => '一致する設定がありません';

  @override
  String get settingsLyrics => '歌詞';

  @override
  String get settingsLyricsHint => '歌詞レイアウトと歌詞ステージ演出';

  @override
  String get settingsOrganize => 'ライブラリ整理';

  @override
  String get settingsOrganizeHint => 'ライブラリの診断とメタデータの確認';

  @override
  String get settingsAdvanced => '詳細設定';

  @override
  String get settingsAdvancedHint => '排他出力、ReplayGain、スクロブル、バックアップとログ';

  @override
  String get settingsPluginsHint => 'プラグイン、コミュニティカタログ、プラグインソースの管理';

  @override
  String get settingsAboutHint => 'バージョン、作者、不具合報告とプロジェクト情報';

  @override
  String get settingsSourcesNone => 'ソースがまだありません — ここから音楽フォルダを追加してください';

  @override
  String get settingsSetupTitle => 'まずは音楽を追加しましょう';

  @override
  String get settingsSetupBody =>
      'この端末のローカルフォルダを追加するか、NAS / メディアサーバーに接続してください。Lekis が自動でスキャンして整理します。';

  @override
  String get settingsSetupAction => '音楽を追加';

  @override
  String get settingsNormalize => '音量ノーマライズ';

  @override
  String get settingsNormalizeHint => '曲ごとの音量を均一に保つ（ReplayGain）';

  @override
  String get settingsAudioOutput => 'オーディオ出力';

  @override
  String get settingsServicesGroup => 'サービスと拡張機能';

  @override
  String get settingsScrobbleHint => '再生した曲を Last.fm / ListenBrainz にスクロブル';

  @override
  String get settingsDataGroup => 'データ';

  @override
  String get settingsPlayback => '再生';

  @override
  String get settingsOutputDevice => '出力デバイス';

  @override
  String get settingsSystemDefault => 'システムデフォルト';

  @override
  String settingsDefaultSuffix(String name) {
    return '$name（デフォルト）';
  }

  @override
  String get settingsNoDevices => '利用可能な出力デバイスがありません';

  @override
  String get settingsRefreshDevices => 'デバイスを更新';

  @override
  String get settingsOutputMode => '出力モード';

  @override
  String get settingsModeShared => '共有';

  @override
  String get settingsModeExclusive => '排他';

  @override
  String get settingsModeSharedHint =>
      'システムミキサー経由で他のアプリと混音します。リサンプリングが発生する場合があります。';

  @override
  String get settingsModeExclusiveHint =>
      'システムミキサーをバイパスし、ビットパーフェクト出力を行います。音量調整と ReplayGain は無効になり、再生中は他のアプリから音が出なくなります。';

  @override
  String get settingsExclusiveUnsupported => 'このデバイスは排他モードに対応していません';

  @override
  String get settingsUsbBitPerfect => 'USB DAC ビットパーフェクト出力';

  @override
  String get settingsUsbBitPerfectHint =>
      'システムミキサーをバイパスし、元のサンプルレートとビット深度のまま USB DAC へ直接出力します（Android 14+ ネイティブまたは USB Audio ダイレクトドライバー）。有効時は音量・ReplayGain・EQ・クロスフェード・ギャップレス再生が無効になります。';

  @override
  String get settingsUsbStatus => 'ダイレクト出力の状態';

  @override
  String get settingsUsbStatusUnavailable => 'このプラットフォームでは利用できません';

  @override
  String get settingsUsbStatusNoDevice => 'USB オーディオデバイスが未接続のため、通常出力を使用中です';

  @override
  String settingsUsbStatusOldAndroid(int sdk) {
    return 'Android 14 以降が必要です（この端末は API $sdk）。通常出力を使用中です';
  }

  @override
  String settingsUsbStatusUnsupported(String device) {
    return '$device はビットパーフェクト出力に対応していないため、通常出力を使用中です';
  }

  @override
  String settingsUsbStatusReady(String device) {
    return '準備完了：$device — 次の曲からダイレクト出力を開始します';
  }

  @override
  String settingsUsbStatusActive(String device, String format) {
    return '$device へダイレクト出力中 · $format';
  }

  @override
  String settingsUsbStatusFailed(String reason) {
    return 'ダイレクト出力に失敗したため、この曲は通常出力を使用します：$reason';
  }

  @override
  String get settingsUsbUnknownDevice => 'USB デバイス';

  @override
  String settingsUsbContainer(int bits) {
    return '$bits ビットコンテナ';
  }

  @override
  String get settingsUsbBypassedNote =>
      'プレーヤーの音量・ReplayGain・EQ・クロスフェードは無効となり、ギャップレス再生は利用できません';

  @override
  String get settingsUsbMixerDefaultNote =>
      '曲のサンプルレートにロックされ、プレーヤーの音量・ReplayGain・EQ・クロスフェードは無効です。端末がパススルーを通知していないため、システム音量が適用される場合があります。';

  @override
  String get settingsUsbResampledNote =>
      'この曲のサンプルレートは非対応のため、整数倍にロックしてリサンプリング再生しています。音量と EQ は引き続き有効です。';

  @override
  String get settingsUsbRateLockedNote =>
      'デバイス対応のサンプルレートにロックし、通常ミキサー経由で出力しています。音量と EQ は引き続き有効です。';

  @override
  String get settingsUsbRateLockReadyNote =>
      'この端末はビットパーフェクトミキサーを通知していませんが、再生時は DAC を曲のサンプルレートまたはその整数倍にロックします。';

  @override
  String get settingsUsbPermissionNote =>
      'ダイレクト出力を有効にするには、システムダイアログで USB アクセスを許可してください（DAC 本体の音量を使用します。閉じた場合はオン/オフ切替や抜き差しで再表示できます）。許可前はレートロック出力を使用します。';

  @override
  String get settingsGapless => 'ギャップレス再生';

  @override
  String get settingsVideo => '動画再生';

  @override
  String get settingsVideoHint =>
      '曲メニューに「動画を視聴」を表示します。公式の「動画再生」プラグインはデフォルトでオンになっており、オフにすると項目が非表示になります。';

  @override
  String get settingsGaplessHint => '連続する曲間の無音をなくし、ライブ盤やクラシックを途切れなく再生';

  @override
  String get settingsCrossfade => 'クロスフェード';

  @override
  String get settingsCrossfadeHint =>
      '曲の切り替えを等パワーのクロスフェードで滑らかにつなぎます。同じアルバムの連続再生時は自動的にギャップレスを維持します';

  @override
  String get settingsCrossfadeOff => 'オフ';

  @override
  String settingsCrossfadeSeconds(int s) {
    return '$s 秒';
  }

  @override
  String get settingsCrossfadeSmartSilence => '曲末の無音をスマートスキップ';

  @override
  String get settingsCrossfadeSmartSilenceHint =>
      'EBU R128 ラウドネス検出で曲末の長い無音を検知し、早めに次の曲へクロスフェードします';

  @override
  String get settingsReplayGain => 'ReplayGain モード';

  @override
  String get settingsReplayGainHint =>
      'ReplayGain タグで音量を均一化します。トラック単位では全曲を同じ音量に、アルバム単位ではアルバム内の強弱を保ちます';

  @override
  String get settingsRgTrack => 'トラック';

  @override
  String get settingsRgAlbum => 'アルバム';

  @override
  String get settingsRgOff => 'オフ';

  @override
  String get settingsSleepTimer => 'スリープタイマー';

  @override
  String get settingsSleepTimerHint => '指定時間後に自動で再生を一時停止します（この端末のみ有効）';

  @override
  String get settingsAppearance => '外観';

  @override
  String get settingsTheme => 'テーマ';

  @override
  String get settingsThemeSystem => 'システムに従う';

  @override
  String get settingsThemeLight => 'ライト';

  @override
  String get settingsThemeDark => 'ダーク';

  @override
  String get settingsThemeOled => 'OLED';

  @override
  String get settingsAccentColor => 'アクセントカラー';

  @override
  String get settingsAccentColorHint => 'ボタンやシークバー、選択状態に使うハイライト色を選びます';

  @override
  String get settingsThemeOledHint => '純黒表示により OLED ディスプレイの消費電力を抑えます';

  @override
  String get settingsLanguage => '言語';

  @override
  String get settingsLanguageHint => '表示言語をすぐに切り替えます';

  @override
  String get settingsLanguageSystem => 'システムに従う';

  @override
  String get settingsNowPlayingStyle => '再生画面スタイル';

  @override
  String get settingsNowPlayingStyleHint =>
      '再生画面のビジュアルを選択：カバー、カセット、ウォークマンデッキ、またはポータブル CD プレーヤー';

  @override
  String get settingsNowPlayingCover => 'カバー';

  @override
  String get settingsNowPlayingCassette => 'カセット';

  @override
  String get settingsTabBarStyle => '表示スタイル';

  @override
  String get settingsTabBarStyleHint =>
      'リキッドグラスは透き通るハイライトとスプリングモーションを加えます。フラットはすっきり軽快です。';

  @override
  String get settingsTabBarLiquid => 'リキッドグラス';

  @override
  String get settingsTabBarLiquidHint => 'ぼかし · 流体 · スプリング';

  @override
  String get settingsTabBarFlat => 'フラット';

  @override
  String get settingsTabBarFlatHint => 'ソリッド · クリア · 軽量';

  @override
  String get settingsNavBarPosition => 'ナビゲーションバーの位置';

  @override
  String get settingsNavBarPositionHint =>
      'デフォルトは下部フローティング。左または右を選ぶと縦向きに配置され、固定コントロールを避けて表示されます。';

  @override
  String get settingsNavBarBottom => '下';

  @override
  String get settingsNavBarLeft => '左';

  @override
  String get settingsNavBarRight => '右';

  @override
  String get settingsLyricsStage => '歌詞スタイル';

  @override
  String get settingsStyleEnsemble => 'ボーカルパート';

  @override
  String get settingsLyricsPresets => '歌詞ステージプリセット';

  @override
  String get settingsLyricsStageHint =>
      'クラシックは行ごとにスクロールします。見開きは隣り合う2行を並べて表示します。ボーカルパートは歌詞に記録されたボーカルやコーラスに沿って表示します。';

  @override
  String get settingsStyleClassic => 'クラシック';

  @override
  String get settingsStyleFlow => 'フロー';

  @override
  String get settingsStyleSteps => 'ステップ';

  @override
  String get settingsStyleTilt => 'チルト';

  @override
  String get settingsStyleFacing => '見開き';

  @override
  String get settingsLyricsSparks => 'スパーク';

  @override
  String get settingsLyricsSparksHint => 'ステージモードで歌われた文字ごとに繊細な光の粒を散らします';

  @override
  String get settingsLyricsRuby => 'ルビ歌詞';

  @override
  String get settingsLyricsRubyHint =>
      '中国語歌詞の漢字上にピンイン、日本語歌詞の上にふりがな／ローマ字を表示します。端末内でローカル計算され、クラシック歌詞ビューで有効です';

  @override
  String get settingsLyricsFontSize => '歌詞の文字サイズ';

  @override
  String get settingsLyricsFontSizeHint => 'クラシックビューとステージビューの両方で歌詞の文字サイズを調整します';

  @override
  String get settingsLyricsFontSmall => '小';

  @override
  String get settingsLyricsFontNormal => '標準';

  @override
  String get settingsLyricsFontLarge => '大';

  @override
  String get settingsLyricsFontXLarge => '特大';

  @override
  String get settingsLyricsTranslation => '歌詞の翻訳を表示';

  @override
  String get settingsLyricsTranslationHint =>
      '歌詞に翻訳・ローマ字が含まれる場合に原文の下に表示します。オフにすると原文のみ表示します';

  @override
  String get settingsLyricsDialButton => 'トラックダイヤルボタンを表示';

  @override
  String get settingsLyricsDialButtonHint =>
      '再生画面の右上にトラックダイヤルへの入口を表示します（デフォルトでは非表示）';

  @override
  String get settingsLyricsSourceBadge => '歌詞の取得元を表示';

  @override
  String get settingsLyricsSourceBadgeHint =>
      '歌詞の左下に取得元と形式（例：「オンライン · LRC」）を表示します（デフォルトでは非表示）';

  @override
  String get settingsLyricsSingButton => 'シングボタンを表示';

  @override
  String get settingsLyricsSingButtonHint =>
      '歌詞の右下にボーカル低減のショートカットを表示します（デフォルトでは非表示。「再生ツール」からも調整できます）';

  @override
  String get settingsLyricsShareButton => '歌詞共有ボタンを表示';

  @override
  String get settingsLyricsShareButtonHint =>
      '歌詞の右下に歌詞カード共有のショートカットを表示します（デフォルトでは非表示。「その他」メニューからも共有できます）';

  @override
  String get settingsLyricsOffsetBar => '歌詞オフセットバーを表示';

  @override
  String get settingsLyricsOffsetBarHint =>
      '歌詞の右下に早める / 遅らせる / リセットのボタンを表示します（デフォルトでは非表示。「その他」メニューからも調整できます）';

  @override
  String get settingsRubyOff => 'オフ';

  @override
  String get settingsRubyPlain => 'ピンイン';

  @override
  String get settingsRubyTone => '声調付き';

  @override
  String get settingsRubyToneNum => '声調数字';

  @override
  String get settingsRubyKana => 'ふりがな（かな）';

  @override
  String get settingsRubyRomaji => 'ローマ字';

  @override
  String get settingsSystem => 'システム';

  @override
  String get settingsDesktopTrayEnabled => 'トレイアイコンを表示';

  @override
  String get settingsDesktopTrayEnabledHint =>
      'Windows の通知領域に Lekis を表示し、再生操作やウィンドウ復元を行えます';

  @override
  String get settingsDesktopTrayCloseToTray => '閉じる時にトレイへ最小化';

  @override
  String get settingsDesktopTrayCloseToTrayHint =>
      'ウィンドウを閉じても音楽再生を続けながら非表示にします。終了するにはトレイメニューから操作してください。';

  @override
  String get settingsDesktopTrayNeedsIcon =>
      '非表示後にウィンドウを再び開けるよう、先にトレイアイコンを有効にしてください。';

  @override
  String get settingsLibrary => 'ライブラリ';

  @override
  String get settingsSources => 'ソース';

  @override
  String get settingsSourcesHint => 'ローカルフォルダ、NAS、メディアサーバーを管理';

  @override
  String get settingsEnrichReview => 'メタデータの確認';

  @override
  String get settingsEnrichReviewHint => '自動マッチしたアートワーク、歌詞、タグを確認';

  @override
  String get settingsLibraryHealth => 'ライブラリの診断';

  @override
  String get settingsLibraryHealthHint =>
      '重複曲、タグ / アートワーク / 歌詞の欠落、読み込み不可ファイルを検出';

  @override
  String get settingsUnifiedAutoMerge => '統合ライブラリの自動マージ';

  @override
  String get settingsUnifiedAutoMergeHint =>
      'スキャン後に複数ソース間の同一曲を自動で統合し、最適なソースを優先再生します';

  @override
  String get settingsUnifiedMergeNow => '重複ソースを今すぐ統合';

  @override
  String get settingsUnifiedMergeNowHint =>
      'メタデータまたは Chromaprint 音響指紋で複数ソース間の同一曲を照合します';

  @override
  String get settingsUnifiedMergeDialogTitle => '統合ライブラリのマージ';

  @override
  String get settingsUnifiedMergeDialogBody =>
      '異なるソースにある同一曲を1つの項目に統合します（手動で分離した曲はそのまま維持されます）。';

  @override
  String get settingsUnifiedMergeQuick => 'クイックメタデータ統合';

  @override
  String get settingsUnifiedMergeQuickHint =>
      '曲名、アーティスト、再生時間、MusicBrainz ID で数秒以内に照合します';

  @override
  String get settingsUnifiedMergeFingerprint => '詳細音響指紋統合';

  @override
  String get settingsUnifiedMergeFingerprintHint =>
      'Chromaprint 音響指紋を計算し、タグが異なる同一録音も照合します';

  @override
  String get settingsUnifiedMergeRunning => 'スキャンして統合中…';

  @override
  String get settingsUnifiedMergeNone => '統合できるソース間の重複曲は見つかりませんでした';

  @override
  String get settingsStorageSection => 'ストレージとキャッシュ';

  @override
  String get settingsStorage => 'ストレージ管理';

  @override
  String get settingsStorageHint => 'カテゴリ別の使用量確認、NAS ストリーミングキャッシュ上限の設定、キャッシュ消去';

  @override
  String get settingsStorageTotalUsed => '合計使用容量';

  @override
  String get settingsStorageBreakdown => '使用量の内訳';

  @override
  String get settingsStorageStreamCacheSection => 'NAS ストリーミングキャッシュ';

  @override
  String get settingsStorageStreamCacheLimit => 'ストリーミングキャッシュ上限';

  @override
  String get settingsStorageStreamCacheLimitHint =>
      'リモート / NAS 曲の再生時に自動キャッシュし、オフライン時はキャッシュを優先再生します。上限超過時は古いものから自動削除されます';

  @override
  String get settingsStorageLimitOff => 'オフ';

  @override
  String get settingsStorageCategoryArtwork => 'アートワーク・画像キャッシュ';

  @override
  String get settingsStorageCategoryStreamCache => 'ストリーミング再生キャッシュ';

  @override
  String get settingsStorageCategoryOffline => 'オフラインダウンロード';

  @override
  String get settingsStorageCategoryOther => 'その他の一時キャッシュ';

  @override
  String get settingsStorageCategoryDatabase => 'ライブラリデータベース';

  @override
  String get settingsStorageDatabaseHint => 'ライブラリのインデックス、プレイリスト、設定を保存しています';

  @override
  String get settingsStorageClear => '消去';

  @override
  String get settingsStorageClearAllCaches => 'すべてのキャッシュを消去';

  @override
  String get settingsStorageClearAllCachesHint =>
      'アートワーク、ストリーミングキャッシュ、一時ファイルを消去します（オフラインダウンロードとライブラリは保持されます）';

  @override
  String settingsStorageCleared(String size) {
    return '$size を解放しました';
  }

  @override
  String get settingsStorageConfirmOfflineTitle => 'オフラインダウンロードをすべて削除しますか？';

  @override
  String get settingsStorageConfirmOfflineBody =>
      '手動でダウンロードしたすべてのオフライン用オーディオファイルが削除されます。オンライン時に再ダウンロードできます。';

  @override
  String settingsStorageMemoryCacheHint(String mem) {
    return 'メモリ内画像キャッシュ $mem を含む';
  }

  @override
  String get settingsStorageRefresh => 'ストレージ使用量を更新';

  @override
  String get settingsWriteEnrichSidecarsHint =>
      'cover.jpg、同名の .lrc、.lekis-meta.json（カスタムタグ・歌詞オフセット・キャッシュ）を曲の横に保存し、他端末で再利用します。読み取り専用共有とメディアサーバーは自動でスキップされます';

  @override
  String get settingsSidecarBackfillDone =>
      '有効 · カバー、歌詞、.lekis-meta.json を自動で曲の横に保存します（既存項目も書き出し済み）';

  @override
  String get settingsSidecarBackfillPending =>
      '有効 · 既存の補完結果をバックグラウンドで書き出します（オフラインの NAS は次回起動時に再試行します）';

  @override
  String get settingsSidecarBackfillNowHint =>
      '取得済みのカバー・歌詞・カスタムタグを書き込み可能なローカルや NAS フォルダへ書き出し、他端末で再利用します';

  @override
  String get settingsSidecarBackfillStarted =>
      'カバー・歌詞ファイルのバックグラウンド書き出しを開始しました（読み取り専用共有は自動でスキップされます）';

  @override
  String get settingsWriteSharedIndexHint =>
      '解析したタグをソースルートの .lekis/index/ に保存し、他の端末が NAS や外付けドライブの音声ファイルを再読み込みする手間を省きます';

  @override
  String settingsPendingCount(int n) {
    return '$n 件の確認待ち';
  }

  @override
  String get settingsDownloads => 'ダウンロード';

  @override
  String get settingsDownloadsHint => 'オフラインキャッシュ、ダウンロードキュー、再試行';

  @override
  String get settingsPlugins => 'プラグイン';

  @override
  String get settingsPluginsManage => 'プラグインを管理';

  @override
  String get settingsPluginsEmpty => 'プラグインがインストールされていません';

  @override
  String get settingsPluginLoadFailed => 'プラグインの読み込みに失敗しました';

  @override
  String get settingsScrobbling => 'スクロブル';

  @override
  String get settingsScrobbleEnable => 'スクロブルを有効にする';

  @override
  String get settingsScrobbleEnableHint =>
      '30秒以上かつ曲の半分または4分再生すると自動でスクロブルします。オフライン時はキューに保存され、復帰後に送信されます。';

  @override
  String get settingsScrobbleService => 'サービス';

  @override
  String get settingsScrobbleAccount => 'アカウントと認証情報';

  @override
  String get settingsScrobbleUsername => 'ユーザー名';

  @override
  String get settingsScrobbleNowPlaying => '「再生中」を送信';

  @override
  String get settingsScrobbleNowPlayingHint => '再生開始時に現在再生中の曲をプロフィールに反映します';

  @override
  String get settingsScrobbleSave => '保存';

  @override
  String get settingsScrobbleTest => '接続テスト';

  @override
  String get settingsScrobbleTesting => 'テスト中…';

  @override
  String get settingsScrobbleSaved => 'スクロブル設定を保存しました';

  @override
  String get settingsScrobbleTestOk => '接続成功';

  @override
  String get settingsScrobbleTestFailed => '接続に失敗しました';

  @override
  String get settingsScrobbleClearSecrets => '保存された認証情報を消去';

  @override
  String get settingsScrobbleSecretKept => '保存済みの値を維持する場合は空欄のままにしてください';

  @override
  String get settingsScrobbleNotConfigured => '認証情報が未設定';

  @override
  String get settingsScrobbleDisabled => '無効';

  @override
  String get settingsScrobbleReady => '準備完了';

  @override
  String get settingsScrobbleLastSuccess => '最終成功';

  @override
  String get settingsBackup => 'バックアップと復元';

  @override
  String get settingsDiagnostics => '診断';

  @override
  String get settingsDiagnosticLogs => '診断ログ';

  @override
  String get settingsDiagnosticLogsHint => '最近のコアログを表示・コピー（機密情報は自動でマスクされます）';

  @override
  String get settingsAbout => 'このアプリについて';

  @override
  String get settingsAppVersion => 'アプリバージョン';

  @override
  String get settingsCoreVersion => 'コアバージョン';

  @override
  String get settingsAuthor => '作者';

  @override
  String get settingsGithubRepo => 'GitHub リポジトリ';

  @override
  String get settingsReportBug => '不具合を報告';

  @override
  String get settingsReportBugHint => '診断データを添付して入力済みの GitHub Issue を開く';

  @override
  String get settingsReportProblem => '問題を報告';

  @override
  String get settingsReportProblemIntro =>
      '診断パッケージにはバージョン、UI 設定、マスク済みの最新ログのみが含まれます。自動アップロードはされません。保存して内容を確認してから送信するかどうか決められます。';

  @override
  String get settingsReportProblemDescription => 'どのような問題が起きましたか？（任意）';

  @override
  String get settingsReportProblemDescriptionHint =>
      '例：特定の曲で歌詞が表示されない。この内容は診断パッケージと Issue に含まれます。';

  @override
  String get settingsReportProblemIncludeDeviceId => 'デバイス ID を含める';

  @override
  String get settingsReportProblemIncludeDeviceIdHint =>
      'デフォルトはオフです。デバイス ID は同じ端末からの複数の報告を関連付けるためにのみ使用されます。';

  @override
  String get settingsReportProblemEnvironment => '含まれる環境情報';

  @override
  String get settingsReportProblemSaveBundle => '診断パッケージを保存';

  @override
  String get settingsReportProblemOpenIssue => 'GitHub Issue を開く';

  @override
  String get settingsReportProblemSaveHint =>
      'ZIP を保存したあと、GitHub Issue の添付欄にドラッグ＆ドロップしてください';

  @override
  String get settingsReportProblemSaved => '診断パッケージを保存しました';

  @override
  String get settingsReportProblemSaveFailed => '診断パッケージを保存できませんでした';

  @override
  String get settingsReportProblemIssueFallback =>
      'ブラウザーを開けなかったため、Issue のリンクをコピーしました';

  @override
  String get settingsReportProblemCopyEnvironment => '環境情報をコピー';

  @override
  String get settingsReportProblemCopied => '環境情報をコピーしました';

  @override
  String get settingsCheckUpdates => 'アップデートを確認';

  @override
  String get settingsCheckUpdatesHint => 'GitHub Releases で新しいバージョンを確認';

  @override
  String get settingsCheckingUpdates => 'アップデートを確認中…';

  @override
  String settingsUpToDate(String v) {
    return '最新バージョンです（v$v）';
  }

  @override
  String settingsUpdateAvailableTitle(String v) {
    return 'アップデートがあります：v$v';
  }

  @override
  String settingsUpdateAvailableSubtitle(String v) {
    return 'v$v が利用可能です — タップして更新';
  }

  @override
  String settingsUpdateReadySubtitle(String v) {
    return 'v$v の準備ができました — タップして再起動し更新';
  }

  @override
  String get settingsDownloadUpdate => 'アップデートをダウンロード';

  @override
  String get settingsDownloadAndUpdate => 'ダウンロードして更新';

  @override
  String get settingsRestartToUpdate => '再起動して更新';

  @override
  String get settingsRestartingToUpdate => '再起動してアップデートを適用しています…';

  @override
  String get settingsUpdateReadyHint => '検証と展開が完了しました。Lekis を再起動すると更新が完了します。';

  @override
  String get settingsVerifyingUpdate => 'SHA-256 を検証中…';

  @override
  String get settingsExtractingUpdate => 'アップデートを展開中…';

  @override
  String get settingsDownloadingUpdate => 'アップデートをダウンロード中…';

  @override
  String get settingsLater => 'あとで';

  @override
  String get settingsIgnoreUpdate => 'このバージョンを無視';

  @override
  String get settingsRetry => '再試行';

  @override
  String get settingsCancel => 'キャンセル';

  @override
  String get settingsViewReleasePage => 'リリースノート';

  @override
  String get settingsUpdateCheckFailed =>
      'アップデートの確認に失敗しました。しばらくしてからもう一度お試しください。';

  @override
  String get settingsLicense => 'ライセンス';

  @override
  String get settingsNameOriginTitle => '「Lekis」の由来';

  @override
  String get settingsNameOriginBody =>
      'レキスモン（Lekismon）とレッキスラビット（Rex rabbit）に由来し、軽やかで俊敏、透明感のある使い心地を目指して作られました。';

  @override
  String get settingsLinkCopiedFallback => 'ブラウザーを開けなかったため、リンクをクリップボードにコピーしました';

  @override
  String get settingsDeviceId => 'デバイス ID';

  @override
  String get settingsCopy => 'コピー';

  @override
  String get settingsCopied => 'コピーしました';

  @override
  String get settingsUnavailable => '利用不可';

  @override
  String get settingsSaveFailed => '設定の保存に失敗しました';

  @override
  String get sourcesTitle => 'ソース';

  @override
  String get sourcesAddSource => 'ソースを追加';

  @override
  String get sourcesEditSource => 'ソースを編集';

  @override
  String get sourcesEmptyTitle => 'ソースがありません';

  @override
  String get sourcesEmptyBody =>
      'ローカルフォルダ、NAS 共有、またはメディアサーバーを追加すると、Lekis が自動で音楽を整理します。';

  @override
  String get sourcesLoadFailed => 'ソース一覧の読み込みに失敗しました';

  @override
  String get sourcesRetry => '再試行';

  @override
  String get sourcesSelectHint => '左側からソースを選択して詳細を確認するか、新しいソースを追加してください';

  @override
  String get sourcesReachable => 'オンライン';

  @override
  String get sourcesUnreachable => '接続不可';

  @override
  String get sourcesReachabilityUnknown => '不明';

  @override
  String get sourcesDisabled => '無効';

  @override
  String get sourcesNeverScanned => '未スキャン';

  @override
  String sourcesLastScanOk(String when) {
    return 'スキャン完了（$when）';
  }

  @override
  String sourcesLastScanFailed(String when, String why) {
    return 'スキャン失敗（$when）：$why';
  }

  @override
  String sourcesLastScan(String when, int added, int updated, int removed) {
    return 'スキャン完了（$when）：+$added、~$updated、-$removed';
  }

  @override
  String get sourcesJustNow => 'たった今';

  @override
  String sourcesMinutesAgo(int m) {
    return '$m分前';
  }

  @override
  String sourcesHoursAgo(int h) {
    return '$h時間前';
  }

  @override
  String sourcesDaysAgo(int d) {
    return '$d日前';
  }

  @override
  String get sourcesScanStarting => 'スキャンを開始しています…';

  @override
  String get sourcesPhaseWalking => 'ファイルを検索中';

  @override
  String get sourcesPhaseReadingTags => 'タグを読み込み中';

  @override
  String get sourcesPhaseArtwork => 'アートワークを処理中';

  @override
  String get sourcesPhaseWritingSharedIndex => '共有インデックスを書き込み中';

  @override
  String get sourcesRescan => '再スキャン';

  @override
  String get sourcesScanAll => 'すべてのソースをスキャン';

  @override
  String get sourcesNoEnabledSources => '有効なソースがありません';

  @override
  String sourcesScanAllStarted(int count) {
    return '$count 件のソースをスキャンしています';
  }

  @override
  String get sourcesSyncNow => '状態を同期';

  @override
  String sourcesSyncDone(int pushed, int pulled, int applied) {
    return '同期完了：プッシュ $pushed、プル $pulled、適用 $applied';
  }

  @override
  String get sourcesScanStarted => 'スキャンを開始しました';

  @override
  String get sourcesDetailKind => '種類';

  @override
  String get sourcesDetailAddress => 'アドレス';

  @override
  String get sourcesDetailPath => 'パス';

  @override
  String get sourcesDetailStatus => '状態';

  @override
  String get sourcesDetailLastScan => '最終スキャン';

  @override
  String get sourcesDetailCredential => 'パスワード';

  @override
  String get sourcesDetailUsername => 'ユーザー名';

  @override
  String get sourcesCredentialSaved => '保存済み';

  @override
  String get sourcesCredentialNotSet => '未設定';

  @override
  String get sourcesCredentialGuest => 'ゲスト（パスワード不要）';

  @override
  String get sourcesCredentialAnonymous => '匿名（パスワード不要）';

  @override
  String get sourcesTestConnection => '接続テスト';

  @override
  String get sourcesTesting => 'テスト中…';

  @override
  String get sourcesTestSuccess => '接続に成功しました';

  @override
  String get sourcesEdit => '編集';

  @override
  String get sourcesDeleteSource => 'ソースを削除';

  @override
  String get sourcesDeleteTitle => 'このソースを削除しますか？';

  @override
  String sourcesDeleteBody(String name) {
    return '「$name」とインデックス済みの曲、保存された認証情報が削除されます。この操作は元に戻せません。';
  }

  @override
  String get sourcesDelete => '削除';

  @override
  String get sourcesDeleted => 'ソースを削除しました';

  @override
  String get sourcesDeletedCredentialLeft => 'ソースを削除しましたが、認証情報を消去できませんでした';

  @override
  String get sourcesKindLocal => 'ローカルフォルダ';

  @override
  String get sourcesKindSmb => 'SMB 共有';

  @override
  String get sourcesKindRadio => 'インターネットラジオ';

  @override
  String get sourcesKindPlugin => 'プラグイン';

  @override
  String get sourcesKindLocalHint => 'この端末内の音楽フォルダ';

  @override
  String get sourcesKindSmbHint => 'Windows 共有、Synology / QNAP などの NAS';

  @override
  String get sourcesKindWebDavHint => 'NAS、クラウドストレージ、各種 WebDAV サーバー';

  @override
  String get sourcesKindOpenSubsonicHint => 'Navidrome、Gonic、Airsonic など';

  @override
  String get sourcesKindJellyfinHint => 'API キーで Jellyfin に接続';

  @override
  String get sourcesKindEmbyHint => 'API キーで Emby に接続';

  @override
  String get sourcesKindPlexHint => 'Plex トークンで接続';

  @override
  String get sourcesKindNfsHint => 'Linux NAS、Synology / TrueNAS の NFS エクスポート';

  @override
  String get sourcesKindSftpHint => 'SSH 経由でフォルダにアクセス';

  @override
  String get sourcesChooseKind => '音楽はどこに保存されていますか？';

  @override
  String get sourcesChooseKindBody =>
      'まずはこの端末のローカルフォルダから始めるか、いつでも NAS / メディアサーバーに接続できます。';

  @override
  String get sourcesRecommended => 'おすすめ';

  @override
  String get sourcesKindLocalFeaturedHint =>
      'フォルダを選ぶと、Lekis がすべてのサブフォルダをスキャンします';

  @override
  String get sourcesGroupThisDevice => 'この端末';

  @override
  String get sourcesGroupNetwork => 'ネットワーク上のライブラリ';

  @override
  String get sourcesGroupNetworkBody =>
      '自宅の NAS、PC の共有フォルダ、または Navidrome / Jellyfin / Emby / Plex サーバー。';

  @override
  String get sourcesGroupNetworkShare => 'ネットワーク共有';

  @override
  String get sourcesGroupMediaServer => 'メディアサーバー';

  @override
  String get sourcesLocalFormBody =>
      '音楽フォルダを選ぶと、Lekis がすべてのサブフォルダをスキャンして整理します。';

  @override
  String get sourcesAddAndScan => '追加してスキャン';

  @override
  String get sourcesAdding => '追加中…';

  @override
  String get sourcesMoreOptions => 'その他のオプション';

  @override
  String get sourcesMoreOptionsHint => '予備アドレスや任意の設定';

  @override
  String get sourcesFieldAlternates => '予備アドレス（任意）';

  @override
  String get sourcesFieldAlternatesHint => '1行に1つずつ入力（例：Tailscale や外部 URL）';

  @override
  String get sourcesFieldAlternatesHelper => 'メインアドレスに接続できない場合、上から順に試行します';

  @override
  String get sourcesDetailAlternate => '予備アドレス';

  @override
  String get sourcesDiscoveryTitle => 'ネットワーク上で検出';

  @override
  String get sourcesDiscoveryBody => 'LAN 内の SMB、WebDAV、DLNA サーバーを検索します。';

  @override
  String get sourcesDiscoveryNothingYet =>
      'デバイスはまだ見つかっていません。下から手動で追加することもできます。';

  @override
  String get sourcesScanLan => 'LAN をスキャン';

  @override
  String get sourcesScanningLan => 'スキャン中…';

  @override
  String get sourcesScanAgain => '再スキャン';

  @override
  String get sourcesDiscoveryScanningBody => 'mDNS、WS-Discovery、DLNA を検索中…';

  @override
  String get sourcesDiscoveryEmpty =>
      'デバイスが見つかりませんでした。NAS が同じネットワーク上にあるか確認するか、手動で入力してください。';

  @override
  String get sourcesDiscoveryError => 'スキャンに失敗しました';

  @override
  String get sourcesDiscoveryDlnaNote => 'DLNA サーバー（SMB 共有も提供している可能性があります）';

  @override
  String get sourcesDiscoveryPickHint => 'デバイスをタップしてアドレスを自動入力';

  @override
  String get sourcesBack => '戻る';

  @override
  String get sourcesCancel => 'キャンセル';

  @override
  String get sourcesTestAndSave => '接続して保存';

  @override
  String get sourcesSaveChanges => '変更を保存';

  @override
  String get sourcesSaving => '接続中…';

  @override
  String get sourcesSavingChanges => '保存中…';

  @override
  String get sourcesSaved => '追加しました — スキャンを開始しています';

  @override
  String get sourcesSavedChanges => '保存しました';

  @override
  String get sourcesSavedButScanFailed => 'ソースを保存しましたが、初回スキャンを開始できませんでした';

  @override
  String get sourcesFieldName => '名前';

  @override
  String get sourcesFieldNameHint => '空欄にすると自動で命名されます';

  @override
  String get sourcesFieldHost => 'ホスト';

  @override
  String get sourcesFieldHostHint => '例：192.168.1.10 または nas.local';

  @override
  String get sourcesFieldShare => '共有名';

  @override
  String get sourcesFieldShareHint => '例：music';

  @override
  String get sourcesFieldPath => 'サブフォルダ（任意）';

  @override
  String get sourcesFieldPathHint => '例：FLAC/Classical';

  @override
  String get sourcesFieldExport => 'エクスポートパス';

  @override
  String get sourcesFieldExportHint => '例：/volume1/music';

  @override
  String get sourcesFieldNfsHostHint => '例：192.168.1.10（NFSv3 が必要）';

  @override
  String get sourcesNfsNotice =>
      'NFS は匿名で接続します。NAS の NFS ルールでこの端末の IP を許可してください。';

  @override
  String get sourcesFieldPort => 'ポート（任意）';

  @override
  String get sourcesFieldSftpPath => 'フォルダ（任意）';

  @override
  String get sourcesFieldSftpPathHint => '例：volume1/music（空欄でルート）';

  @override
  String get sourcesAuthPassword => 'パスワード';

  @override
  String get sourcesAuthKey => '秘密鍵';

  @override
  String get sourcesFieldPrivateKey => '秘密鍵';

  @override
  String get sourcesFieldPrivateKeyHint =>
      'OpenSSH 形式の秘密鍵全文を貼り付け（Ed25519 / ECDSA 対応）';

  @override
  String get sourcesFieldKeyPassphrase => '秘密鍵のパスフレーズ（任意）';

  @override
  String get sourcesNewPrivateKey => '新しい秘密鍵';

  @override
  String get sourcesKeySavedNotice => '秘密鍵は保存済みです。変更する場合は「秘密鍵を変更」をクリックしてください。';

  @override
  String get sourcesReplaceKey => '秘密鍵を変更';

  @override
  String get sourcesKeepKey => '保存済みの秘密鍵を維持';

  @override
  String get sourcesListShares => '共有を一覧表示';

  @override
  String get sourcesListExports => 'エクスポートを一覧表示';

  @override
  String get sourcesListingShares => '読み込み中…';

  @override
  String get sourcesSharesHint => 'ホストと認証情報（またはゲスト）を入力し、「共有を一覧表示」をタップして選択します';

  @override
  String get sourcesExportsHint => 'ホストを入力し、「エクスポートを一覧表示」をタップして選択します';

  @override
  String get sourcesNoShares => '共有が返されませんでした。手動で入力してください。';

  @override
  String get sourcesSharesFailed => '共有一覧の取得に失敗しました';

  @override
  String get sourcesBrowseFolders => 'フォルダを参照';

  @override
  String get sourcesBrowseTitle => 'フォルダを選択';

  @override
  String get sourcesBrowseRoot => 'ルート';

  @override
  String get sourcesBrowseUp => '上へ';

  @override
  String get sourcesBrowseEmpty => 'ここにサブフォルダはありません';

  @override
  String get sourcesBrowseFailed => 'フォルダの読み込みに失敗しました';

  @override
  String get sourcesBrowseUseThis => 'このフォルダを使用';

  @override
  String get sourcesBrowseNeedsHost => '先にホストを入力してください';

  @override
  String get sourcesBrowseNeedsShare => '先に共有を選択してください';

  @override
  String get sourcesBrowseNeedsExport => '先にエクスポートパスを入力してください';

  @override
  String get sourcesBrowseNeedsUrl => '先に URL を入力してください';

  @override
  String get sourcesFieldUrl => 'URL';

  @override
  String get sourcesFieldWebDavUrlHint => '例：https://nas.local:5006/music';

  @override
  String get sourcesFieldServerUrlHint => '例：http://192.168.1.10:4533';

  @override
  String get sourcesFieldEmbyUrlHint =>
      '例：http://192.168.1.10:8096 または .../emby';

  @override
  String get sourcesFieldUsername => 'ユーザー名';

  @override
  String get sourcesFieldPassword => 'パスワード';

  @override
  String get sourcesFieldApiKey => 'API キー';

  @override
  String get sourcesFieldApiKeyHint => 'Jellyfin ダッシュボード → API キー で作成';

  @override
  String get sourcesFieldEmbyApiKeyHint => 'Emby ダッシュボード → API キー で作成';

  @override
  String get sourcesFieldPlexTokenHint => 'Plex Web → 情報を取得 → XML を表示 で確認できます';

  @override
  String get sourcesGuest => 'ゲストとして接続';

  @override
  String get sourcesGuestHint => '共有にサインインが不要な場合はオンにしてください';

  @override
  String get sourcesShowPassword => 'パスワードを表示';

  @override
  String get sourcesHidePassword => 'パスワードを隠す';

  @override
  String get sourcesCredentialNotice => '認証情報はコア内に安全に保存され、UI ファイルには書き込まれません。';

  @override
  String get sourcesCredentialSavedNotice =>
      'パスワードは保存済みです。変更する場合は「パスワードを変更」をクリックしてください。';

  @override
  String get sourcesReplacePassword => 'パスワードを変更';

  @override
  String get sourcesKeepPassword => '保存済みのパスワードを維持';

  @override
  String get sourcesNewPassword => '新しいパスワード';

  @override
  String get sourcesErrHostRequired => 'ホストを入力してください';

  @override
  String get sourcesErrHostInvalid => 'ホストにスペースやスラッシュは含められません';

  @override
  String get sourcesErrShareRequired => '共有名を入力してください';

  @override
  String get sourcesErrExportRequired => 'エクスポートパスを入力してください';

  @override
  String get sourcesErrPortInvalid => 'ポートは 1〜65535 の範囲で指定してください';

  @override
  String get sourcesErrPrivateKeyRequired => '秘密鍵を入力してください';

  @override
  String get sourcesErrPrivateKeyInvalid =>
      '秘密鍵の形式ではないようです（PRIVATE KEY が見つかりません）';

  @override
  String get sourcesErrUrlRequired => 'URL を入力してください';

  @override
  String get sourcesErrUrlInvalid => 'URL は http:// または https:// で始まる必要があります';

  @override
  String get sourcesErrUsernameRequired => 'ユーザー名を入力してください';

  @override
  String get sourcesErrPasswordRequired => 'パスワードを入力してください';

  @override
  String get sourcesErrApiKeyRequired => 'API キーを入力してください';

  @override
  String get sourcesErrTokenRequired => 'トークンを入力してください';

  @override
  String get sourcesErrPathInvalid => 'パスに .. は含められません';

  @override
  String get sourcesPickFolder => 'フォルダを選択';

  @override
  String get sourcesPickingFolder => 'フォルダ選択画面を開いています…';

  @override
  String get sourcesFolderPickFailed => 'フォルダ選択画面を開けませんでした';

  @override
  String get sourcesAudioPermissionDenied =>
      'ローカル音楽を読み込むにはオーディオ権限が必要です。システム設定で許可してください。';

  @override
  String get sourcesAndroidContentUri =>
      '内部ストレージ配下の通常のフォルダ（Music など）を選択してください。';

  @override
  String get sourcesAndroidPermissionTitle => 'オーディオ権限が必要です';

  @override
  String get sourcesAndroidPermissionBody =>
      'システム設定 → アプリ → Lekis → 権限 で「音楽とオーディオ」を許可してから、再スキャンしてください。';

  @override
  String get sourcesOk => 'OK';

  @override
  String get sourcesErrNotFound => '対象のリソースが見つかりません。アドレスまたはパスを確認してください';

  @override
  String get sourcesErrInvalidArgument => '入力内容が正しくありません。確認してもう一度お試しください';

  @override
  String get sourcesErrUnsupported => '未対応のソース種類です';

  @override
  String get sourcesErrNotImplemented => 'この機能はまだ実装されていません';

  @override
  String get sourcesErrIo => 'ファイルの入出力エラー';

  @override
  String get sourcesErrNetwork => '接続に失敗しました。ホスト、ポート、ネットワークを確認してください';

  @override
  String get sourcesErrAuth => 'ユーザー名、パスワード、または秘密鍵が正しくありません';

  @override
  String get sourcesErrDatabase => 'データベースエラーが発生しました。Lekis を再起動してください';

  @override
  String get sourcesErrDecode => 'サーバーからの応答を解釈できませんでした';

  @override
  String get sourcesErrPlugin => 'プラグインエラー';

  @override
  String get sourcesErrPermissionDenied => 'アクセス権限がありません';

  @override
  String get sourcesErrCancelled => 'キャンセルしました';

  @override
  String get sourcesErrRateLimited => 'リクエスト制限に達しました。しばらくしてからお試しください';

  @override
  String get sourcesErrInternal => '予期しない内部エラーが発生しました';

  @override
  String get sourcesErrUnknown => '操作に失敗しました';

  @override
  String get appFailedToStartLekis => 'Lekis の起動に失敗しました';

  @override
  String get appLekisMusic => 'Lekis Music';

  @override
  String get carModeExit => '終了';

  @override
  String get carModeLekisCarMode => 'Lekis カーモード';

  @override
  String get carModeLiked => 'お気に入り';

  @override
  String get carModeNoPlaylists => 'プレイリストがありません';

  @override
  String get carModeNoTracks => '曲がありません';

  @override
  String get carModeQueue => 'キュー';

  @override
  String get carModeRefresh => 'リストを更新';

  @override
  String get cmdPaletteArtist => 'アーティスト';

  @override
  String get cmdPaletteCarHeadUnitMode => 'カーモード';

  @override
  String get cmdPaletteClear => 'クリア';

  @override
  String get cmdPaletteCountdownWithSmoothVolumeFade =>
      '1〜480分のカウントダウンを設定し、終了前に音量をフェードアウト';

  @override
  String get cmdPaletteCustomSleepTimer => 'カスタムスリープタイマー…';

  @override
  String get cmdPaletteFullscreenStageMode => 'フルスクリーンステージモード';

  @override
  String get cmdPaletteKeyboardShortcuts => 'キーボードショートカット';

  @override
  String get cmdPaletteMuteAudio => 'ミュート';

  @override
  String get cmdPaletteNextTrack => '次の曲';

  @override
  String get cmdPaletteNoMatchingTracksOrCommands => '一致する曲やコマンドがありません';

  @override
  String get cmdPaletteOpenEqualizerEq => 'イコライザー（EQ）を開く';

  @override
  String get cmdPalettePausePlayback => '再生を一時停止';

  @override
  String get cmdPalettePreviousTrack => '前の曲';

  @override
  String get cmdPaletteResumePlayback => '再生を再開';

  @override
  String get cmdPaletteSearchTracksAlbumsArtistsOr =>
      '曲・アルバム・アーティストを検索、またはコマンドを入力…';

  @override
  String get cmdPaletteSelectEnterRunEscClose => '↑↓ 選択 · Enter 実行 · Esc 閉じる';

  @override
  String get cmdPaletteSpeedPlaybackTools => '再生速度・再生ツール';

  @override
  String get cmdPaletteSwitchStyleArtworkCover => '再生スタイル切替：カバーアート';

  @override
  String get cmdPaletteSwitchStylePortableCdPlayer => '再生スタイル切替：ポータブル CD プレーヤー';

  @override
  String get cmdPaletteSwitchStyleWalkmanDeck => '再生スタイル切替：ウォークマンデッキ';

  @override
  String get cmdPaletteTempoSkipSilenceAB => 'ピッチ維持倍速・無音スキップ・A-Bリピート・チャプター';

  @override
  String get cmdPaletteUnmuteAudio => 'ミュート解除';

  @override
  String commonHM(Object h, Object m) {
    return '$h時間$m分';
  }

  @override
  String get commonLoading => '読み込み中';

  @override
  String commonM(Object m) {
    return '$m分';
  }

  @override
  String commonMS(Object m, Object s) {
    return '$m分$s秒';
  }

  @override
  String get connectCenterC => 'センター (C)';

  @override
  String get connectCustomN2D => 'カスタム 2D';

  @override
  String get connectFromItsOwnLibrary => 'そのデバイスのライブラリから';

  @override
  String get connectFromSharedSource => '共通ソースから';

  @override
  String get connectFullStereo => 'フルステレオ';

  @override
  String get connectFullSync => 'フルシンク';

  @override
  String get connectLeftFl => '左チャンネル (FL)';

  @override
  String get connectN2DPosition => '2D ポジション';

  @override
  String get connectN2N1Sub => '2.1 サブウーファー';

  @override
  String get connectN3N0Stage => '3.0 ステージ';

  @override
  String get connectN4N0Quad => '4.0 クアッド';

  @override
  String get connectN5N1Spatial => '5.1 サラウンド';

  @override
  String connectPlayingInSSoundfield(Object role, Object hostName) {
    return '$hostName の音場で「$role」として再生中';
  }

  @override
  String get connectRearLeft => 'リア左';

  @override
  String get connectRearRight => 'リア右';

  @override
  String get connectRightFr => '右チャンネル (FR)';

  @override
  String get connectStereoN2N0 => 'ステレオ 2.0';

  @override
  String get connectStreamedOverLan => 'ローカルネットワーク経由でストリーミング';

  @override
  String get connectSubwoofer => 'サブウーファー';

  @override
  String connectSyncedTo(Object role, Object hostName) {
    return '$role · $hostName と同期再生中';
  }

  @override
  String get downloadsAllDownloaded => 'すべてダウンロード済み';

  @override
  String get downloadsArtistNotFoundInLibrary => 'ライブラリにこのアーティストが見つかりません';

  @override
  String downloadsAvailableOffline(Object downloadedBytes) {
    return '$downloadedBytes · オフライン再生可能';
  }

  @override
  String get downloadsBatchDownload => '一括ダウンロード';

  @override
  String get downloadsCancelDownload => 'ダウンロードをキャンセル';

  @override
  String get downloadsClearCompletedDownloads => '完了済みのダウンロードを削除しますか？';

  @override
  String get downloadsClearCompletedDownloads2 => '完了済みのダウンロードを削除';

  @override
  String get downloadsClearFailedDownloads => '失敗したダウンロードを削除しますか？';

  @override
  String get downloadsClearFailedDownloads2 => '失敗した履歴を削除';

  @override
  String downloadsClearedDownloads(Object removed) {
    return '$removed 件のダウンロードを削除しました';
  }

  @override
  String downloadsClearedFailedRecords(Object removed) {
    return '$removed 件の失敗履歴を削除しました';
  }

  @override
  String get downloadsCopyFilePath => 'ファイルパスをコピー';

  @override
  String get downloadsCouldNotOpenTheFile => 'ファイルを開けませんでした';

  @override
  String get downloadsCouldNotOpenTheFolder => 'フォルダを開けませんでした';

  @override
  String get downloadsDownload => 'ダウンロード';

  @override
  String get downloadsDownloadAll => 'すべてダウンロード';

  @override
  String get downloadsDownloadFailedTapToRetry => 'ダウンロードに失敗しました（タップで再試行）';

  @override
  String get downloadsDownloadLiked => 'お気に入りをダウンロード';

  @override
  String get downloadsDownloadTopN50 => 'トップ 50 をダウンロード';

  @override
  String get downloadsDownloaded => 'ダウンロード済み';

  @override
  String downloadsDownloaded2(Object readyCount) {
    return '$readyCount 曲ダウンロード済み';
  }

  @override
  String get downloadsDownloadedForOffline => 'オフライン用に保存済み';

  @override
  String get downloadsDownloading => 'ダウンロード中';

  @override
  String downloadsDownloading2(Object progress) {
    return 'ダウンロード中 $progress%';
  }

  @override
  String downloadsDownloading3(Object downloadedBytes, Object totalBytes) {
    return 'ダウンロード中 $downloadedBytes / $totalBytes';
  }

  @override
  String downloadsDownloading4(Object downloadedBytes) {
    return 'ダウンロード中 $downloadedBytes';
  }

  @override
  String get downloadsFailed => '失敗';

  @override
  String downloadsFailedToClearDownloads(Object e) {
    return 'ダウンロードの削除に失敗しました：$e';
  }

  @override
  String downloadsFailedToClearFailedRecords(Object e) {
    return '失敗履歴の削除に失敗しました：$e';
  }

  @override
  String downloadsFailedToCopyPath(Object e) {
    return 'パスのコピーに失敗しました：$e';
  }

  @override
  String downloadsFailedToRemoveDownload(Object e) {
    return 'ダウンロードの削除に失敗しました：$e';
  }

  @override
  String downloadsFailedToRetryDownloads(Object e) {
    return 'ダウンロードの再試行に失敗しました：$e';
  }

  @override
  String get downloadsFilePathCopied => 'ファイルパスをコピーしました';

  @override
  String get downloadsLargestFirst => '容量が大きい順';

  @override
  String get downloadsNewestFirst => '新しい順';

  @override
  String get downloadsNoCompletedDownloads => '完了済みのダウンロードはありません';

  @override
  String get downloadsNoDownloadsYet => 'ダウンロードはまだありません';

  @override
  String get downloadsNoPlaybackHistoryYet => '再生履歴はまだありません';

  @override
  String get downloadsOffline => 'オフライン';

  @override
  String get downloadsOpenWithDefaultApp => 'デフォルトのアプリで開く';

  @override
  String get downloadsPlayDownloaded => 'ダウンロード済みを再生';

  @override
  String get downloadsPlayFiltered => '絞り込み結果を再生';

  @override
  String get downloadsQueue => 'ダウンロードキュー';

  @override
  String get downloadsQueued => '待機中';

  @override
  String downloadsReQueuedDownloads(Object retried) {
    return '$retried 件のダウンロードを再登録しました';
  }

  @override
  String get downloadsRemove => '削除';

  @override
  String get downloadsRemoveDownload => 'ダウンロードを削除';

  @override
  String get downloadsRemoveDownload2 => 'ダウンロードを削除しますか？';

  @override
  String get downloadsRetryAllFailed => '失敗した項目をすべて再試行';

  @override
  String get downloadsRetryDownload => 'ダウンロードを再試行';

  @override
  String get downloadsSearchDownloads => 'ダウンロードを検索';

  @override
  String get downloadsShowInFolder => 'フォルダで表示';

  @override
  String get downloadsShuffleDownloaded => 'ダウンロード済みをシャッフル再生';

  @override
  String get downloadsShuffleFiltered => '絞り込み結果をシャッフル再生';

  @override
  String get downloadsStartDownload => 'ダウンロードを開始';

  @override
  String get downloadsTapDownloadOnASong =>
      '曲・アルバム・再生画面でダウンロードすると端末に保存され、オフラインでも聴けます。';

  @override
  String downloadsTheCachedFileForWill(Object title) {
    return '「$title」のキャッシュファイルは削除され、再度ダウンロードが必要になります。';
  }

  @override
  String downloadsThisRemovesFailedRecordsCompleted(Object count) {
    return '$count 件の失敗履歴を削除します。完了済みのオフラインファイルは残ります。';
  }

  @override
  String downloadsThisRemovesOfflineFilesYou(Object count) {
    return '$count 件のオフラインファイルを削除します。後から再ダウンロードできます。';
  }

  @override
  String downloadsTrack(Object trackId) {
    return 'トラック #$trackId';
  }

  @override
  String get downloadsViewAlbum => 'アルバムを表示';

  @override
  String get downloadsViewArtist => 'アーティストを表示';

  @override
  String get enrichAlbumFirstConcurrentArtworkSynced =>
      'アルバム単位で重複を除き、不足アートワークと同期歌詞を一括取得（内蔵ソース・カスタム API 対応）';

  @override
  String enrichApplied(Object autoApplied) {
    return '$autoApplied 件を補完しました';
  }

  @override
  String enrichApplied2(Object autoApplied) {
    return '$autoApplied 件を自動補完しました';
  }

  @override
  String enrichApplied3(Object autoApplied) {
    return '$autoApplied 件を適用しました';
  }

  @override
  String get enrichArtworkLyrics => 'アートワークと歌詞';

  @override
  String get enrichArtworkOnly => 'アートワークのみ';

  @override
  String get enrichChooseWhatToFetch => '取得する項目を選択';

  @override
  String get enrichConcurrentlySearchQqMusicNetease =>
      'QQ Music・NetEase・Deezer・KuGou・TheAudioDB・iTunes・CAA・カスタム API を並列検索';

  @override
  String get enrichDismiss => '閉じる';

  @override
  String enrichDoneCheckedNoNewMatches(Object completed) {
    return '完了（$completed 件を確認、新規一致なし）';
  }

  @override
  String enrichEnrichmentCancelled(Object completed, Object total) {
    return '補完をキャンセルしました（$completed / $total）';
  }

  @override
  String get enrichEnrichmentFailed => '補完に失敗しました';

  @override
  String get enrichFetchArtworkLyrics => 'アートワークと歌詞を取得';

  @override
  String get enrichFetchingArtworkLyrics => 'アートワークと歌詞を検索中…';

  @override
  String get enrichFetchingArtworkLyrics2 => 'アートワークと歌詞を取得中';

  @override
  String get enrichFetchingMissingArtwork => '不足アートワークを検索中…';

  @override
  String get enrichFetchingMissingCovers => '不足アートワークを取得中';

  @override
  String get enrichFetchingMissingLyrics => '不足歌詞を検索中…';

  @override
  String get enrichFetchingMissingLyrics2 => '不足歌詞を取得中';

  @override
  String get enrichFindLyricsFromAmllLrclib =>
      'AMLL・LRCLIB・NetEase・QQ・KuGou・KuWo・VocaDB・Musixmatch・カスタム API から歌詞を検索';

  @override
  String get enrichLyricsOnly => '歌詞のみ';

  @override
  String get enrichNoNewArtworkOrLyrics => '新しいアートワークや歌詞は見つかりませんでした';

  @override
  String get enrichNoTracksAreMissingThis => 'この項目が不足している曲はありません';

  @override
  String get enrichReview => '確認する';

  @override
  String enrichReview2(Object queued) {
    return '確認待ち $queued';
  }

  @override
  String enrichToReview(Object queued) {
    return '$queued 件が確認待ち';
  }

  @override
  String get enrichtext => '、';

  @override
  String get homeAddToPlaylist => 'プレイリストに追加';

  @override
  String get homeCopyList => 'リストをコピー';

  @override
  String homeFailedToLoad(Object e) {
    return '読み込みに失敗しました：$e';
  }

  @override
  String get homeGoodAfternoon => 'こんにちは';

  @override
  String get homeGoodAfternoon2 => 'こんにちは';

  @override
  String get homeGoodEvening => 'こんばんは';

  @override
  String get homeGoodMorning => 'おはようございます';

  @override
  String get homeIndexingYourMusic => 'ライブラリをインデックス中…';

  @override
  String get homeLateNight => 'こんばんは';

  @override
  String get homeNoMatchingHistory => '一致する再生履歴がありません';

  @override
  String homePlay(Object title) {
    return '$title を再生';
  }

  @override
  String homePlay2(Object title, Object artist) {
    return '$title（$artist）を再生';
  }

  @override
  String get homePlayAll => 'すべて再生';

  @override
  String get homePlaybackHistory => '再生履歴';

  @override
  String homeRecentTracks(Object length) {
    return '最近再生した $length 曲';
  }

  @override
  String get homeSearchHistory => '再生履歴を検索';

  @override
  String get homeYourSourcesAreBeingScanned =>
      '音楽ソースをスキャンしています。見つかった曲から順に表示されます。';

  @override
  String get libraryAddALocalFolderNas =>
      '「ソース」からローカルフォルダ・NAS・メディアサーバーを追加すると、自動でインデックスされます。';

  @override
  String get libraryAddALocalFolderOr =>
      'まず「ソース」からローカルフォルダや NAS を追加してください。スキャン後にアートワーク・歌詞・タグ・重複を確認できます。';

  @override
  String get libraryAddAndScanAMusic => '音楽ソースを追加してスキャンすると、フォルダ別に表示されます。';

  @override
  String get libraryAlbumArtist => 'アルバムアーティスト';

  @override
  String get libraryAlbumArtists => 'アルバムアーティストのみ';

  @override
  String get libraryAlbums => 'アルバム';

  @override
  String get libraryAllArtists => 'すべてのアーティスト';

  @override
  String get libraryAlphabetQuickIndex => '頭文字クイックインデックス';

  @override
  String get libraryAlreadyUnified => '同一曲として統合済み';

  @override
  String get libraryAlsoDeleteFilesFromDisk => 'ディスク / NAS 上の元ファイルも削除する';

  @override
  String get libraryArtworkChanged => 'アートワークを変更しました';

  @override
  String get libraryArtworkRemoved => 'アートワークを削除しました';

  @override
  String get libraryBatchEditTags => 'タグを一括編集';

  @override
  String get libraryBetterTagsMeanBetterMatches =>
      'タグが整っているほど検出精度が上がります。編集後に更新して再集計してください。音声ファイル自体は変更されません。';

  @override
  String get libraryCannotPlayThisFolder => 'このフォルダは再生できません';

  @override
  String get libraryCategories => 'カテゴリ';

  @override
  String get libraryCategory => 'ライブラリカテゴリ';

  @override
  String get libraryChangeArtwork => 'アートワークを変更…';

  @override
  String get libraryChecksThatEveryFileCan =>
      '各ファイルを開いて読み取れるかのみ確認します。スペクトル解析やファイル変更は行いません。大規模な NAS では数分かかる場合があります。';

  @override
  String get libraryChooseArtworkImage => 'アートワーク画像を選択';

  @override
  String get libraryChooseExportFolder => 'エクスポート先フォルダを選択';

  @override
  String get libraryClear => '選択解除';

  @override
  String get libraryClearRating => '評価をクリア';

  @override
  String get libraryCollectingLikedSongs => 'お気に入り曲を収集中';

  @override
  String get libraryComment => 'コメント';

  @override
  String get libraryCompactGrid => 'コンパクトグリッド';

  @override
  String get libraryCompactList => 'コンパクトリスト';

  @override
  String get libraryComposer => '作曲者';

  @override
  String get libraryComposers => '作曲家';

  @override
  String get libraryComposersDecades => '作曲家・年代';

  @override
  String libraryCopies(Object length) {
    return '$length 件のコピー';
  }

  @override
  String get libraryCoreReturnedAnError => 'コアからエラーが返されました';

  @override
  String get libraryCouldntChangeArtwork => 'アートワークを変更できませんでした';

  @override
  String get libraryCouldntLoad => '読み込めませんでした';

  @override
  String libraryCouldntLoad2(Object loadError) {
    return '読み込みに失敗しました：$loadError';
  }

  @override
  String get libraryCouldntReadOrWriteThe => 'ファイルの読み書きに失敗しました';

  @override
  String libraryCouldntRestore(Object error) {
    return '復元できませんでした：$error';
  }

  @override
  String get libraryCouldntUpdateTheLibrary => 'ライブラリを更新できませんでした';

  @override
  String get libraryCouldntWriteOrVerifyTags => 'タグの書き込みまたは検証に失敗しました';

  @override
  String get libraryCounting => '集計中…';

  @override
  String get libraryCountingDuplicates => '重複曲を集計中…';

  @override
  String get libraryCoverFlow => 'カバーフロー';

  @override
  String get libraryCredits => 'クレジット';

  @override
  String get libraryDecades => '年代';

  @override
  String get libraryDelete => '削除';

  @override
  String get libraryDeleteLowerQuality => '低音質バージョンを削除';

  @override
  String get libraryDeleteLowerQualityCopies => '低音質バージョンを削除しますか？';

  @override
  String get libraryDeleteThisCopy => 'この低音質バージョンを削除';

  @override
  String libraryDeletedLowerQualityFilesFreed(Object count, Object freed) {
    return '低音質ファイルを $count 件削除しました（$freed 解放）';
  }

  @override
  String get libraryDetails => '基本情報';

  @override
  String get libraryDisc => 'ディスク番号';

  @override
  String libraryDisc2(Object error) {
    return 'ディスク番号：$error';
  }

  @override
  String get libraryDiscMustBeN1N9999 => 'ディスク番号は 1〜9999 で入力してください';

  @override
  String get libraryDisplayMode => '表示モード';

  @override
  String get libraryDownloadAlbum => 'アルバムをダウンロード';

  @override
  String get libraryDownloadAllSongs => 'すべての曲をダウンロード';

  @override
  String libraryDownloadFailed(Object e) {
    return 'ダウンロードに失敗しました：$e';
  }

  @override
  String get libraryDownloadLikedSongs => 'お気に入り曲をダウンロードしますか？';

  @override
  String get libraryDuplicates => '重複曲';

  @override
  String get libraryEditTags => 'タグを編集';

  @override
  String get libraryEditTagsForSelection => '選択項目のタグを編集';

  @override
  String get libraryEnterAWholeNumber => '整数を入力してください';

  @override
  String get libraryEveryTrackHasATitle => 'すべての曲にタイトルとアーティストが設定されています。';

  @override
  String get libraryEveryTrackHasArtworkIts => 'すべての曲にアートワークがあります（曲またはアルバム）。';

  @override
  String get libraryExportAlbum => 'アルバムをエクスポート';

  @override
  String get libraryExportMusicFile => '音楽ファイルをエクスポート';

  @override
  String libraryFailedToLoadGenreSongs(Object e) {
    return 'ジャンルの曲を取得できませんでした：$e';
  }

  @override
  String get libraryFailedToUpdateFavoritePlease =>
      'お気に入りの更新に失敗しました。しばらくしてから再試行してください';

  @override
  String get libraryFailedToUpdateRatingPlease =>
      '評価の更新に失敗しました。しばらくしてから再試行してください';

  @override
  String get libraryFetchCover => 'カバーを取得';

  @override
  String get libraryFetchLyrics => '歌詞を取得';

  @override
  String get libraryFetchMissingCovers => '不足アートワークを取得';

  @override
  String get libraryFetchMissingLyrics => '不足歌詞を取得';

  @override
  String libraryFileBackup(Object filePath, Object backupPath) {
    return 'ファイル：$filePath\nバックアップ：$backupPath';
  }

  @override
  String get libraryFileOrTrackNotFound => 'ファイルまたは曲が見つかりません';

  @override
  String get libraryFillInAtLeastOne => '一括編集するには少なくとも1項目入力してください';

  @override
  String get libraryFillInAtLeastOne2 => 'ファイルに書き込む項目を少なくとも1つ入力してください';

  @override
  String get libraryFillInTheFieldsTo =>
      'すべての曲に共通で変更する項目を入力してください。空欄の項目は元の値が維持されます。';

  @override
  String libraryFoldersSongsHere(Object length, Object trackCount) {
    return '$length フォルダ · このフォルダに $trackCount 曲';
  }

  @override
  String get libraryFormatOrSourceNotSupported => 'この形式またはソースは非対応です';

  @override
  String get libraryGenre => 'ジャンル';

  @override
  String get libraryGetStarted => 'はじめる';

  @override
  String get libraryHealth => 'ライブラリ診断';

  @override
  String get libraryHealth2 => '診断';

  @override
  String get libraryInvalidInput => '入力が正しくありません';

  @override
  String libraryKeep(Object format) {
    return '$format を保持推奨';
  }

  @override
  String get libraryKeep2 => '保持推奨';

  @override
  String get libraryKeepTheLosslessVersionWith =>
      'ロスレスでサンプルレート・ビット深度・ビットレートが高く容量の大きい版を保持推奨します。自動削除はされません。';

  @override
  String get libraryKeeping => '保持する版：';

  @override
  String get libraryLater => '後で';

  @override
  String get libraryLike => 'お気に入り';

  @override
  String get libraryLikedSongs => 'お気に入りの曲';

  @override
  String get libraryLoadFailed => '読み込み失敗';

  @override
  String libraryLoadFailed2(Object error) {
    return '読み込みに失敗しました：$error';
  }

  @override
  String get libraryLoadingFolder => 'フォルダを読み込み中…';

  @override
  String get libraryLoadingLibrary => 'ライブラリを読み込み中…';

  @override
  String get libraryLoadingLibrary2 => 'ライブラリを読み込み中…';

  @override
  String get libraryLocalLibrary => 'ローカルライブラリ';

  @override
  String get libraryLyricist => '作詞者';

  @override
  String get libraryLyricsUpdated => '歌詞を更新しました';

  @override
  String get libraryMatchedByNormalizedTitleArtist =>
      '正規化した曲名・アーティスト・アルバムと再生時間（±2秒）で照合します。異なる MusicBrainz 録音 ID は別録音として扱われます。';

  @override
  String get libraryMergeAsSameTrack => '同一曲として統合';

  @override
  String libraryMergedVersionsIntoOneTrack(Object count) {
    return '$count 件のバージョンを同一曲として統合しました（ファイルは残ります）';
  }

  @override
  String get libraryMissingArtwork => 'カバーなし';

  @override
  String get libraryMissingLyrics => '歌詞なし';

  @override
  String get libraryMissingTags => 'タグなし';

  @override
  String get libraryMoreActions => 'その他の操作';

  @override
  String libraryMoreActionsFor(Object title) {
    return '$title の操作';
  }

  @override
  String libraryMoreBy(Object name) {
    return '$name のほかの作品';
  }

  @override
  String get libraryMostPlayed => 'よく聴く曲';

  @override
  String get libraryMusicbrainzRecordingId => 'MusicBrainz レコーディング ID';

  @override
  String get libraryMusicbrainzReleaseId => 'MusicBrainz リリース ID';

  @override
  String get libraryNext => '次へ';

  @override
  String get libraryNextPage => '次のページ';

  @override
  String get libraryNoAlbumsInThisSource => 'このソースにアルバムはありません';

  @override
  String get libraryNoBrowsableFoldersYet => '閲覧できるフォルダがありません';

  @override
  String get libraryNoDuplicatesFound => '重複曲は見つかりませんでした';

  @override
  String get libraryNoFilePath => '（ファイルパスなし）';

  @override
  String get libraryNoIssuesHere => 'このカテゴリに問題はありません';

  @override
  String get libraryNoLikedSongsYet => 'お気に入りの曲はまだありません';

  @override
  String get libraryNoLyricsFound => '歌詞が見つかりませんでした';

  @override
  String get libraryNoSongsDirectlyInThis => 'このフォルダに直接含まれる曲はありません';

  @override
  String get libraryNoSourceFilesFound => 'この曲のソースファイルが見つかりません';

  @override
  String get libraryNoSubfolders => 'サブフォルダがありません';

  @override
  String get libraryNoSuspiciouslyLowBitratesOr =>
      'ビットレートや容量が異常に低い偽ロスレス候補は見つかりませんでした（ビットレートと容量の簡易確認のみ、スペクトル解析は行いません）。';

  @override
  String get libraryNoTracksAreMissingLyrics => '歌詞が不足している曲はありません。';

  @override
  String get libraryNoTracksAvailableToDownload => 'ダウンロード可能な曲がありません';

  @override
  String get libraryNoTracksWithComposerMetadata =>
      '作曲家（Composer）タグを持つ曲がライブラリにありません';

  @override
  String get libraryNoTracksWithYearMetadata => '年（Year）タグを持つ曲がライブラリにありません';

  @override
  String get libraryNoUnreadableFiles => '読み込めないファイルはありません';

  @override
  String get libraryNoWritePermissionOrThe => '書き込み権限がないか、読み取り専用・使用中です';

  @override
  String get libraryOnceTracksAndDuplicatesAre =>
      '曲数と重複の集計が完了すると、カバーなし・歌詞なし・空タグなどの問題が表示されます。';

  @override
  String get libraryOpenFolder => 'フォルダを開く';

  @override
  String get libraryOriginalArtworkRestored => '元のアートワークを復元しました';

  @override
  String get libraryPermanentAndCannotBeUndone =>
      'オンにすると元ファイルが完全に削除され元に戻せません。オフの場合はライブラリ索引のみ削除します。';

  @override
  String get libraryPlayFolder => 'フォルダを再生';

  @override
  String get libraryPlaySongsInThisFolder => 'このフォルダの曲を再生';

  @override
  String get libraryPlayThisCopy => 'このバージョンを再生';

  @override
  String get libraryPlaybackAutoPicksByAvailability =>
      '再生時は「可用性 > 近さ > 音質」で自動選択されます。別の曲が誤って統合された場合は右の「分割」を押してください。';

  @override
  String libraryPlaybackFailed(Object e) {
    return '再生に失敗しました：$e';
  }

  @override
  String get libraryPreferred => '現在の優先';

  @override
  String get libraryPreparingDownloads => 'ダウンロードを準備中';

  @override
  String get libraryPrevious => '前へ';

  @override
  String get libraryPreviousPage => '前のページ';

  @override
  String libraryQueuedTracksForDownload(Object accepted) {
    return '$accepted 曲をダウンロードキューに追加しました';
  }

  @override
  String get libraryRate => '評価';

  @override
  String get libraryRecentlyAdded => '最近追加';

  @override
  String get libraryRecordingId => 'レコーディング ID';

  @override
  String get libraryRefresh => '再集計';

  @override
  String get libraryReleaseId => 'リリース ID';

  @override
  String get libraryRemove => '削除推奨';

  @override
  String get libraryRemoveArtwork => 'アートワークを削除';

  @override
  String libraryRemovedLowerQualityCopiesFrom(Object count) {
    return '低音質コピー $count 件をライブラリから除外しました（ファイルは残ります）';
  }

  @override
  String get libraryRestoreFromBackup => 'バックアップから復元';

  @override
  String get libraryRestoredFromBackup => 'バックアップから復元しました';

  @override
  String libraryRestoredFromBackup2(Object backupPath) {
    return 'バックアップから復元しました：$backupPath';
  }

  @override
  String get libraryReturnToTheLibraryTo => 'ライブラリに戻って別のソースを選択できます。';

  @override
  String get libraryRevertToFileTags => 'ファイルのタグに戻す';

  @override
  String get libraryRevertedToFileTags => 'ファイルのタグに戻しました';

  @override
  String librarySaveFailed(Object e) {
    return '保存に失敗しました：$e';
  }

  @override
  String get librarySaveToLibraryOnly => 'ライブラリのみに保存';

  @override
  String get librarySaveToLibraryOnlyChanges =>
      '「ライブラリのみに保存」は表示だけを変更し、音声ファイルは変更しません。空欄の項目は元の値を保持します。';

  @override
  String librarySavedTagsForSongsTo(Object count) {
    return '$count 曲のタグをライブラリに保存しました（ファイルは変更なし）';
  }

  @override
  String get librarySavedToLibraryFileUnchanged => 'ライブラリに保存しました（ファイルは変更なし）';

  @override
  String get libraryScan => 'スキャン';

  @override
  String libraryScanCompleteFilesCheckedUnreadable(
    Object checked,
    Object unreadable,
  ) {
    return 'スキャン完了：$checked 件を確認、$unreadable 件が読み込み不可';
  }

  @override
  String libraryScanFailed(Object error) {
    return 'スキャンに失敗しました：$error';
  }

  @override
  String get libraryScanFiles => '破損ファイルをスキャン';

  @override
  String get libraryScanForDamagedFiles => '破損ファイルをスキャン';

  @override
  String get librarySearchOnlineMusic => 'オンライン音楽を検索';

  @override
  String get librarySelectASourceToBrowse => 'フォルダで閲覧するソースを選択';

  @override
  String get librarySelectAnAlbum => 'アルバムを選択';

  @override
  String librarySelected(Object length) {
    return '$length 件選択中';
  }

  @override
  String get librarySeparateMultipleArtistsWith => '複数のアーティストは「 / 」で区切ってください';

  @override
  String get librarySeparateMultipleGenresWith => '複数のジャンルは「;」で区切ってください';

  @override
  String libraryShowAllSongs(Object length) {
    return '全 $length 曲を表示';
  }

  @override
  String get libraryShowLess => '折りたたむ';

  @override
  String get librarySomeWritesFailed => '一部の書き込みに失敗しました';

  @override
  String librarySongs(Object trackCount) {
    return '$trackCount 曲';
  }

  @override
  String librarySongs2(Object length) {
    return '$length 曲';
  }

  @override
  String get librarySongs3 => '曲';

  @override
  String librarySongs4(Object count) {
    return '$count 曲';
  }

  @override
  String librarySongs5(Object count) {
    return '$count 曲';
  }

  @override
  String librarySongsHere(Object trackCount) {
    return 'このフォルダに $trackCount 曲';
  }

  @override
  String librarySongsSelectedEmptyFieldsStay(Object length) {
    return '$length 曲選択中 · 空欄の項目は変更されません';
  }

  @override
  String librarySort(Object current) {
    return '並べ替え：$current';
  }

  @override
  String get librarySourcesQuality => 'ソースと音質';

  @override
  String get librarySplit => '分割';

  @override
  String get librarySplitIntoASeparateTrack => '独立した曲に分割しました';

  @override
  String get librarySplitIntoSeparateTrack => '独立した曲に分割';

  @override
  String get libraryStandardGrid => '標準グリッド';

  @override
  String libraryStars(Object star) {
    return '$star つ星';
  }

  @override
  String librarySucceededFailed(Object success, Object failed) {
    return '成功 $success 曲、失敗 $failed 曲。';
  }

  @override
  String get librarySupportsMp3FlacM4aAac =>
      'MP3・FLAC・M4A/AAC・OGG/Opus に対応しています。リモートソースや WAV/APE などはファイル書き戻し非対応です。';

  @override
  String get librarySuspectedFakeLossless => '偽ロスレスの疑い';

  @override
  String get librarySwitchLibrarySource => 'ライブラリソースを切り替え';

  @override
  String get libraryTapTheHeartOnAny => '曲の行や再生画面のハートをタップしてください';

  @override
  String get libraryTheLastScanFoundNo =>
      '前回のスキャンでは破損・読み込み不可のファイルは見つかりませんでした。ファイル変更後に再スキャンできます。';

  @override
  String get libraryThisChangesTheAudioFile =>
      'この操作はライブラリだけでなく音声ファイル自体を変更します。\n\n書き込み前に同じフォルダへ <ファイル名>.lekis-tags-backup.json として元のタグをバックアップし、一時ファイル経由で安全に置換します。失敗時は自動復元します。';

  @override
  String libraryThisQueuesTheLikedSongs(Object total) {
    return 'お気に入り $total 曲をダウンロードキューに追加します。端末に保存済みの曲はスキップされます。';
  }

  @override
  String get libraryTrack => 'トラック番号';

  @override
  String libraryTrack2(Object id, Object errorKind) {
    return 'トラック #$id · $errorKind';
  }

  @override
  String libraryTrack3(Object error) {
    return 'トラック番号：$error';
  }

  @override
  String get libraryTrackMustBeN1N9999 => 'トラック番号は 1〜9999 で入力してください';

  @override
  String libraryTrackRestoredFromBackup(Object id) {
    return 'トラック #$id · バックアップから復元済み';
  }

  @override
  String get libraryTrackSources => '曲のソース';

  @override
  String libraryTrackWritten(Object id) {
    return 'トラック #$id · 書き込み完了';
  }

  @override
  String libraryTracks(Object trackCount) {
    return '$trackCount 曲';
  }

  @override
  String libraryTracksInLibrary(Object tracks) {
    return 'ライブラリ内 $tracks 曲';
  }

  @override
  String get libraryTryAgain => '再試行';

  @override
  String get libraryUndo => '元に戻す';

  @override
  String get libraryUnknownTitle => '不明なタイトル';

  @override
  String get libraryUnlike => 'お気に入り解除';

  @override
  String get libraryUnreachable => '現在アクセス不可';

  @override
  String get libraryUnreadableFiles => '破損 / 読み込み不可';

  @override
  String libraryView(Object current) {
    return '表示：$current';
  }

  @override
  String libraryWillRemoveLowerQualityCopies(Object length, Object totalBytes) {
    return '以下の低音質コピー $length 件（約 $totalBytes）を削除します：';
  }

  @override
  String get libraryWrite => '書き込む';

  @override
  String get libraryWriteFailed => '書き込み失敗';

  @override
  String get libraryWriteFailed2 => '書き込みに失敗しました';

  @override
  String get libraryWriteToAudioFile => '音声ファイルに書き込みますか？';

  @override
  String get libraryWriteToFile => 'ファイルに書き込む';

  @override
  String get libraryWrittenToFile => 'ファイルに書き込みました';

  @override
  String libraryYear(Object error) {
    return '年：$error';
  }

  @override
  String get libraryYearMustBeN1000N9999 => '年は 1000〜9999 で入力してください';

  @override
  String get libraryYourLibraryIsEmpty => 'ライブラリは空です';

  @override
  String librarytext(Object failed, Object detail) {
    return '$failed：$detail';
  }

  @override
  String miniPlayerMuteScrollToAdjust(Object volume) {
    return 'ミュート · $volume%（スクロールで音量調整）';
  }

  @override
  String get miniPlayerRemoveFromLiked => 'お気に入りから削除';

  @override
  String get miniPlayerShowPanoramicCover => 'パノラマカバーを表示';

  @override
  String get miniPlayerShowSquareCover => '正方形カバーに戻す';

  @override
  String get miniPlayerUnmuteScrollToAdjust => 'ミュート解除（スクロールで音量調整）';

  @override
  String get nowPlayingAiTranslateLyricsHoldFor => 'AI 歌詞翻訳（長押しで言語・設定）';

  @override
  String nowPlayingAiTranslationFailedConfigureIn(Object reason) {
    return 'AI 翻訳に失敗しました（設定 → 詳細設定 → AI 歌詞翻訳で確認）：$reason';
  }

  @override
  String get nowPlayingAlbumOptional => 'アルバム（任意）';

  @override
  String get nowPlayingAlsoApplyToTheEntire => 'アルバム全体にも適用';

  @override
  String get nowPlayingApply => '適用';

  @override
  String get nowPlayingArtistOptional => 'アーティスト（任意）';

  @override
  String nowPlayingArtworkSearchFailed(Object e) {
    return 'アートワーク検索に失敗しました：$e';
  }

  @override
  String get nowPlayingBackToArtwork => 'アートワークに戻る';

  @override
  String get nowPlayingBackToCurrent => '再生中の位置に戻る';

  @override
  String get nowPlayingBackToStandardPlayer => '通常プレーヤーに戻る';

  @override
  String get nowPlayingBacking => 'コーラス';

  @override
  String get nowPlayingChangeAudioSource => 'ソースを手動変更';

  @override
  String nowPlayingChars(Object length) {
    return '$length 文字';
  }

  @override
  String get nowPlayingChooseAnArtist => 'アーティストを選択';

  @override
  String get nowPlayingChorus => 'コーラス';

  @override
  String nowPlayingCopyFailed(Object e) {
    return 'コピーに失敗しました：$e';
  }

  @override
  String get nowPlayingCopyLyrics => '歌詞をコピー';

  @override
  String get nowPlayingCopyTrackInfo => '曲情報をコピー';

  @override
  String get nowPlayingCouldNotLoadLyricsVersions =>
      '歌詞バージョンを読み込めませんでした。再試行してください。';

  @override
  String get nowPlayingCouldNotSwitchLyricsPlease =>
      '歌詞の切り替えに失敗しました。再試行してください。';

  @override
  String get nowPlayingCoverArt => 'アートワーク';

  @override
  String get nowPlayingCoverWall => 'カバーウォール';

  @override
  String get nowPlayingCurrentCoverSet => '現在のカバー設定済み';

  @override
  String get nowPlayingEditArtwork => 'アートワークを編集';

  @override
  String get nowPlayingEditLyrics => '歌詞を編集';

  @override
  String get nowPlayingEmbedded => '埋め込み歌詞';

  @override
  String get nowPlayingExclusiveModeBypassesTheSystem => '排他モード：システムミキサーをバイパス';

  @override
  String get nowPlayingExistingVersions => '既存のバージョン';

  @override
  String nowPlayingFailedToAdjustLyricsOffset(Object e) {
    return '歌詞オフセットの調整に失敗しました：$e';
  }

  @override
  String nowPlayingFailedToCopyLyrics(Object e) {
    return '歌詞のコピーに失敗しました：$e';
  }

  @override
  String get nowPlayingFailedToLoadCoverWall => 'カバーウォールの読み込みに失敗しました';

  @override
  String nowPlayingFailedToOpenArtist(Object error) {
    return 'アーティストを開けませんでした：$error';
  }

  @override
  String get nowPlayingFetchEditArtwork => 'アートワークを取得・編集';

  @override
  String get nowPlayingFindLyricsVersions => '歌詞バージョンを検索';

  @override
  String get nowPlayingFormat => '形式';

  @override
  String get nowPlayingGlobalOffset => '全体オフセット';

  @override
  String get nowPlayingHideAiTranslationHoldFor => 'AI 翻訳を隠す（長押しでメニュー）';

  @override
  String get nowPlayingHideCoverWall => 'カバーウォールを隠す';

  @override
  String get nowPlayingImageUrl => '画像 URL';

  @override
  String get nowPlayingLyricsAreNotSyncedWith => '歌詞は再生と同期していません';

  @override
  String get nowPlayingLyricsContent => '歌詞の内容';

  @override
  String get nowPlayingLyricsContentCannotBeEmpty => '歌詞を入力してください';

  @override
  String get nowPlayingLyricsCopied => '歌詞をコピーしました';

  @override
  String get nowPlayingLyricsLookupFailedCheckYour =>
      '歌詞の検索に失敗しました。ネットワーク接続を確認して再試行してください。';

  @override
  String get nowPlayingLyricsN0N5sEarlier => '歌詞を 0.5 秒早く';

  @override
  String get nowPlayingLyricsN0N5sLater => '歌詞を 0.5 秒遅く';

  @override
  String nowPlayingLyricsOffset(Object label) {
    return '歌詞オフセット $label';
  }

  @override
  String get nowPlayingLyricsPreview => '歌詞プレビュー';

  @override
  String get nowPlayingLyricsSourceIsBusyPlease =>
      '歌詞ソースが混雑しています。しばらくしてから再試行してください。';

  @override
  String get nowPlayingLyricsVersionsRefreshedYourCurrent =>
      '歌詞バージョンを更新しました。現在の選択は維持されています。';

  @override
  String get nowPlayingLyricsWillAppearOncePlayback => '再生を開始するとここに歌詞が表示されます';

  @override
  String get nowPlayingManual => '手動編集';

  @override
  String get nowPlayingMoreActions => 'その他の操作';

  @override
  String get nowPlayingN00N01N00FirstLine => '[00:01.00]1行目\n[00:05.00]2行目';

  @override
  String get nowPlayingNetease => 'NetEase';

  @override
  String nowPlayingNext(Object text) {
    return '次 · $text';
  }

  @override
  String get nowPlayingNext2 => '次の曲';

  @override
  String get nowPlayingNoAlbumsInLibraryYet => 'ライブラリにアルバムがありません';

  @override
  String get nowPlayingNoAutomaticMatchSelectA =>
      '自動一致する歌詞が見つかりませんでした。候補があれば下から選択してください。';

  @override
  String get nowPlayingNoCoverYet => 'カバーがありません';

  @override
  String get nowPlayingNoEnabledSourcePlugins => '有効なソースプラグインがありません';

  @override
  String get nowPlayingNoLyricsForThisTrack => 'この曲の歌詞はありません';

  @override
  String get nowPlayingNoLyricsSelectedCheckAvailable =>
      '歌詞が選択されていません。候補バージョンを確認するか再検索してください。';

  @override
  String get nowPlayingNoMatchingCoversFoundTry =>
      '一致するオンラインカバーが見つかりませんでした。キーワードを変更するかローカル画像をアップロードしてください。';

  @override
  String get nowPlayingNoMatchingVersions => '条件に一致するバージョンがありません';

  @override
  String get nowPlayingNoPlayableMatches => '再生可能な候補がありません';

  @override
  String get nowPlayingNowPlaying => '再生中';

  @override
  String get nowPlayingOnline => 'オンライン歌詞';

  @override
  String get nowPlayingPasteImageUrl => '画像 URL を貼り付け';

  @override
  String get nowPlayingPasteLrcEnhancedLrcTtml =>
      'LRC・拡張 LRC・TTML またはプレーンテキストを貼り付けてください。保存後「手動」バージョンとして即時反映されます。';

  @override
  String get nowPlayingPlainText => 'プレーンテキスト';

  @override
  String nowPlayingPlayAlbum(Object title) {
    return 'アルバム「$title」を再生';
  }

  @override
  String get nowPlayingPositiveValuesMakeLyricsAppear =>
      '正の値で歌詞の表示が早くなります（LRC の [offset:] と同じ仕様）。';

  @override
  String get nowPlayingPreview => '試聴';

  @override
  String get nowPlayingPreviewArtwork => 'アートワークをプレビュー';

  @override
  String get nowPlayingPreviewLyrics => '歌詞をプレビュー';

  @override
  String get nowPlayingPreviewing => '試聴中';

  @override
  String get nowPlayingPrevious => '前の曲';

  @override
  String nowPlayingQueue(Object queueLength) {
    return '再生キュー（$queueLength 曲）';
  }

  @override
  String nowPlayingRateStars(Object rating) {
    return '評価（$rating つ星）';
  }

  @override
  String nowPlayingRatingStars(Object rating) {
    return '評価：$rating つ星';
  }

  @override
  String get nowPlayingReTranslate => '再翻訳';

  @override
  String get nowPlayingRememberSource => 'このソースを記憶';

  @override
  String get nowPlayingResetLyricsOffset => '歌詞オフセットをリセット';

  @override
  String get nowPlayingRetryLookup => '再検索';

  @override
  String get nowPlayingSavedSource => '記憶済みのソース';

  @override
  String get nowPlayingSearchByTitleAndArtist => '曲名とアーティストで検索';

  @override
  String get nowPlayingSearchFailedRetry => '検索に失敗しました。再試行';

  @override
  String get nowPlayingSearchOnlineCovers => 'オンラインカバーを検索';

  @override
  String get nowPlayingSearchOnlineCoversUploadA =>
      'オンラインカバー検索、ローカル画像のアップロード、または URL 貼り付けに対応。ローカルキャッシュのみに保存し音声ファイルは変更しません。';

  @override
  String get nowPlayingSearchVersions => 'バージョンを検索';

  @override
  String get nowPlayingSearchingForLyrics => '歌詞を検索中…';

  @override
  String get nowPlayingShowAiTranslationHoldFor => 'AI 翻訳を表示（長押しでメニュー）';

  @override
  String get nowPlayingSidecar => '同名ファイル';

  @override
  String get nowPlayingSomethingWentWrongWhileFetching => '歌詞の取得中に問題が発生しました';

  @override
  String get nowPlayingSongTitle => '曲名';

  @override
  String nowPlayingSpeedABLoopChapters(Object speedTag) {
    return '再生速度（$speedTag×）・A-Bリピート・チャプター';
  }

  @override
  String get nowPlayingSpeedABLoopChapters2 => '再生速度・A-Bリピート・チャプター';

  @override
  String get nowPlayingSpeedPlaybackToolsTapTo =>
      '再生速度・再生ツール（タップで速度調整・無音スキップ・チャプター表示）';

  @override
  String get nowPlayingTapToPlayOrPause => 'タップで再生/一時停止、左右スワイプで曲送り、長押しでキューを開く';

  @override
  String get nowPlayingThisLyricsVersionCannotBe => 'この歌詞バージョンはプレビューできません。';

  @override
  String get nowPlayingTitle => 'タイトル';

  @override
  String get nowPlayingTitleOrArtist => '曲名またはアーティスト';

  @override
  String get nowPlayingTrackDial => 'トラックダイヤル';

  @override
  String get nowPlayingTrackInfoCopied => '曲情報をコピーしました';

  @override
  String nowPlayingTrackSource(Object quality) {
    return '曲のソースを表示：$quality';
  }

  @override
  String nowPlayingTranslatedCached(Object model) {
    return '翻訳完了（$model・キャッシュ済み）';
  }

  @override
  String get nowPlayingTranslationSettings => 'AI 翻訳設定…';

  @override
  String get nowPlayingUploadImage => 'ローカル画像をアップロード';

  @override
  String get nowPlayingUseDefault => 'デフォルトに戻す';

  @override
  String get nowPlayingUseThisCover => 'このカバーを使用';

  @override
  String nowPlayingViewAlbum(Object album) {
    return 'アルバム「$album」を表示';
  }

  @override
  String nowPlayingViewArtist(Object artistNames) {
    return 'アーティスト「$artistNames」を表示';
  }

  @override
  String get nowPlayingViewSources => 'ソースを表示';

  @override
  String get nowPlayingWordByWord => '文字単位';

  @override
  String get playerAddToQueue => '再生キューに追加';

  @override
  String get playerAfterCurrent => '現在の曲の次';

  @override
  String get playerCheckingQueue => 'キューを確認中';

  @override
  String get playerClearFilter => 'フィルターをクリア';

  @override
  String get playerClearQueue => 'キューをクリア';

  @override
  String get playerClearTheQueue => '再生キューを空にしますか？';

  @override
  String get playerClearUpcoming => '次の曲以降をクリア';

  @override
  String get playerClearUpcomingTracks => '未再生の曲をクリアしますか？';

  @override
  String playerClearedWithFailures(Object failed) {
    return 'クリアしました（$failed 曲失敗）';
  }

  @override
  String get playerCloseQueue => 'キューを閉じる';

  @override
  String playerCopiedFirstOfTracks(Object limit, Object length) {
    return '先頭 $limit 曲（全 $length 曲）をコピーしました';
  }

  @override
  String playerCopiedQueueTracks(Object length) {
    return 'キューの $length 曲をコピーしました';
  }

  @override
  String get playerCopyQueue => 'キューをコピー';

  @override
  String get playerCouldNotOpenTheVideo => '動画を開けませんでした。しばらくしてから再試行してください';

  @override
  String get playerCouldntAddToQueue => 'キューに追加できませんでした';

  @override
  String playerCustom(Object displayLabel) {
    return 'カスタム（$displayLabel）…';
  }

  @override
  String get playerCustomDuration => 'カスタム時間…';

  @override
  String get playerCustomSleepTimer => 'カスタムスリープタイマー';

  @override
  String get playerDeleted => '（削除済み）';

  @override
  String get playerDisableExclusiveMode => '排他モードをオフ';

  @override
  String get playerDragToReorder => 'ドラッグで並べ替え';

  @override
  String get playerDurationMinutesN1N480 => 'タイマー時間（分、1〜480）';

  @override
  String get playerEnableExclusiveMode => '排他モードをオン';

  @override
  String get playerEnableSmartShuffle => 'スマートシャッフルをオン';

  @override
  String get playerEndOfTrack => 'この曲の終了時';

  @override
  String get playerExtendN15Min => '15 分延長';

  @override
  String get playerExtendN5Min => '5 分延長';

  @override
  String playerFailedToCheckQueue(Object e) {
    return 'キューの確認に失敗しました：$e';
  }

  @override
  String playerFailedToClearQueue(Object e) {
    return 'キューのクリアに失敗しました：$e';
  }

  @override
  String playerFailedToCopyQueue(Object e) {
    return 'キューのコピーに失敗しました：$e';
  }

  @override
  String get playerFailedToLoadQueue => 'キューの読み込みに失敗しました';

  @override
  String get playerFailedToLoadQueueRetry => 'キューを読み込めませんでした。再試行';

  @override
  String playerFailedToOpenAlbum(Object e) {
    return 'アルバムを開けませんでした：$e';
  }

  @override
  String playerFailedToOpenArtist(Object e) {
    return 'アーティストを開けませんでした：$e';
  }

  @override
  String playerFailedToReadQueue(Object error) {
    return 'キューを読み込めませんでした：$error';
  }

  @override
  String playerFailedToSavePlaylist(Object e) {
    return 'プレイリストの保存に失敗しました：$e';
  }

  @override
  String playerFailedToShuffleQueue(Object e) {
    return 'キューのシャッフルに失敗しました：$e';
  }

  @override
  String get playerFailedToSwitchOutputDevice => '出力デバイスの切り替えに失敗しました';

  @override
  String get playerFailedToSwitchOutputMode => '出力モードの切り替えに失敗しました';

  @override
  String get playerFilterQueue => 'キューを絞り込み';

  @override
  String get playerFindInQueue => 'キュー内を検索';

  @override
  String get playerForwardN30Seconds => '30 秒早送り';

  @override
  String get playerFullscreenStageF11 => 'フルスクリーンステージ (F11)';

  @override
  String get playerJumpToNowPlaying => '再生中の曲へ移動';

  @override
  String playerM(Object minutes) {
    return '$minutes分';
  }

  @override
  String playerMin(Object mins) {
    return '$mins 分';
  }

  @override
  String get playerMin2 => '分';

  @override
  String playerMin3(Object m) {
    return '$m 分';
  }

  @override
  String get playerMiniPlayerTapToOpen => 'ミニプレーヤー：タップで再生画面を開く、左右スワイプで曲送り';

  @override
  String get playerMoveDown => '下へ移動';

  @override
  String get playerMoveToBottom => '最後尾へ移動';

  @override
  String get playerMoveToNext => '次の曲へ移動';

  @override
  String get playerMoveToTop => '先頭へ移動';

  @override
  String get playerMoveUp => '上へ移動';

  @override
  String get playerN15Min => '15 分';

  @override
  String get playerN30Min => '30 分';

  @override
  String get playerN60Min => '60 分';

  @override
  String get playerN90Min => '90 分';

  @override
  String get playerNoDuplicateQueueTracks => 'キューに重複した曲はありません';

  @override
  String get playerNoMatchingTracks => '一致する曲がありません';

  @override
  String get playerNoTracksCouldBeSaved => '保存できる曲がありません';

  @override
  String get playerNoUpcomingTracks => '未再生の曲がありません';

  @override
  String get playerNoVideoForThisTrack => 'この曲に動画はありません';

  @override
  String get playerNotEnoughUpcomingTracks => '未再生の曲が足りません';

  @override
  String get playerOpenInBrowser => 'ブラウザーで開く';

  @override
  String get playerOpenNowPlaying => '再生画面を開く';

  @override
  String get playerOpenVideoInBrowser => 'ブラウザーで動画を開く';

  @override
  String get playerPlayNext => '次に再生';

  @override
  String get playerPlaybackProgress => '再生位置';

  @override
  String get playerQueueActions => 'キュー操作';

  @override
  String get playerQueueChangedSelectTheTrack => 'キューが変更されました。曲をもう一度選択してください';

  @override
  String get playerQueueInfo => 'キュー情報';

  @override
  String get playerQueueIsEmpty => 'キューは空です';

  @override
  String get playerRandomShuffleTapToTurn => '通常シャッフル（タップでオフ）';

  @override
  String get playerRemoveDuplicateTracks => '重複した曲を削除しますか？';

  @override
  String get playerRemoveFromQueue => 'キューから削除';

  @override
  String playerRemovedDuplicateEntries(Object removed) {
    return '重複した $removed 件を削除しました';
  }

  @override
  String playerRemovedFailed(Object removed, Object failed) {
    return '$removed 件を削除（$failed 件失敗）';
  }

  @override
  String get playerRepeatAll => '全曲リピート';

  @override
  String get playerRepeatAllTapForRepeat => '全曲リピート（タップで1曲リピート）';

  @override
  String get playerRepeatOneTapToTurn => '1曲リピート（タップでオフ）';

  @override
  String get playerReplayN10Seconds => '10 秒巻き戻し';

  @override
  String playerSavedTracksTo(Object saved, Object name) {
    return '$saved 曲を「$name」に保存しました';
  }

  @override
  String playerSavedTracksToFailed(Object saved, Object name, Object failed) {
    return '$saved 曲を「$name」に保存しました（$failed 曲失敗）';
  }

  @override
  String get playerShuffle => 'シャッフル';

  @override
  String get playerShuffleUpcoming => '次の曲以降をシャッフル';

  @override
  String get playerShuffleUpcomingTracks => '未再生の曲をシャッフルしますか？';

  @override
  String playerShuffledTracks(Object count) {
    return '$count 曲をシャッフルしました';
  }

  @override
  String playerShuffledWithFailures(Object failed) {
    return 'シャッフルしました（$failed 曲失敗）';
  }

  @override
  String playerSleepTimer(Object displayLabel) {
    return 'スリープタイマー：$displayLabel';
  }

  @override
  String get playerSleepTimer2 => 'スリープタイマー';

  @override
  String playerSleepTimerAboutMinLeft(Object displayLabel, Object minutes) {
    return 'スリープタイマー：$displayLabel（残り約 $minutes 分）';
  }

  @override
  String get playerSmartShuffleTapForRandom => 'スマートシャッフル（タップで通常シャッフル）';

  @override
  String get playerStart => '開始';

  @override
  String get playerSystemDefault => 'システムデフォルト';

  @override
  String get playerTheInAppPlayerIs => 'アプリ内プレーヤーが利用できないため、ブラウザーで開きました';

  @override
  String get playerTheQueueAndCurrentPlayback => 'キューと現在の再生が停止します。';

  @override
  String playerThisRandomlyReordersTheTracks(Object count) {
    return '現在の曲より後の $count 曲をランダムに並べ替えます。再生は継続します。';
  }

  @override
  String playerThisRemovesDuplicateEntriesKeeping(Object length) {
    return '重複している $length 件を削除し、各曲の最初の項目を残します。再生中の曲は削除されません。';
  }

  @override
  String playerThisRemovesTheTracksAfter(Object count) {
    return '現在の曲より後の $count 曲を削除します。再生は継続します。';
  }

  @override
  String get playerThisTrackHasNoAlbum => 'この曲にはアルバム情報がありません';

  @override
  String get playerTotalTime => '合計時間';

  @override
  String get playerTotalTracks => '合計曲数';

  @override
  String playerTracks(Object total) {
    return '$total 曲';
  }

  @override
  String playerTracks2(Object upcoming, Object upcomingMs) {
    return '$upcoming 曲 · $upcomingMs';
  }

  @override
  String playerTracks3(Object length) {
    return '$length 曲';
  }

  @override
  String get playerUpcomingTracksCleared => '未再生の曲をクリアしました';

  @override
  String get playerVideoOpenedInTheApp => 'アプリ内で動画を開きました';

  @override
  String playerVolume(Object v) {
    return '音量 $v%';
  }

  @override
  String get playerWatchVideo => '動画を見る';

  @override
  String get playlistAutoDetect => '自動判別';

  @override
  String get playlistBetween => '範囲内';

  @override
  String get playlistBitDepth => 'ビット深度';

  @override
  String get playlistBitrateKbps => 'ビットレート（kbps）';

  @override
  String get playlistChooseAFileOrPaste => 'ファイルを選択するか、エクスポート内容を貼り付けてください';

  @override
  String get playlistChooseFile2 => 'ファイルを選択';

  @override
  String get playlistCodec => 'コーデック';

  @override
  String get playlistContains => '次を含む';

  @override
  String playlistCouldntLoadRules(Object e) {
    return 'ルールを読み込めませんでした：$e';
  }

  @override
  String playlistCouldntReadFile(Object e) {
    return 'ファイルを読み込めませんでした：$e';
  }

  @override
  String get playlistDateAdded => '追加日時';

  @override
  String playlistDeselectListedEntries(Object visibleCount) {
    return '表示中の $visibleCount 件を選択解除';
  }

  @override
  String get playlistDoesNotContain => '次を含まない';

  @override
  String get playlistDurationMs => '再生時間（ミリ秒）';

  @override
  String get playlistEditFullPlaylist => 'プレイリスト全体を編集';

  @override
  String get playlistEquals => '等しい';

  @override
  String get playlistExportFormat2 => 'エクスポート形式';

  @override
  String playlistFailedToReadFile(Object e) {
    return 'ファイルの読み込みに失敗しました：$e';
  }

  @override
  String get playlistFallbackPlaylistNameForCsv => '予備プレイリスト名（CSV・無題時）';

  @override
  String get playlistFolderActions => 'フォルダ操作';

  @override
  String get playlistGreaterOrEqual => '以上';

  @override
  String get playlistGreaterThan => 'より大きい';

  @override
  String get playlistImportComplete => 'プレイリストのインポート完了';

  @override
  String get playlistImportItunesSpotify => 'iTunes / Spotify をインポート';

  @override
  String get playlistImportItunesSpotifyPlaylists =>
      'iTunes / Spotify プレイリストをインポート';

  @override
  String playlistImportedPlaylistSMatchedTracks(
    Object length,
    Object totalMatched,
    Object totalTracks,
    Object overallRate,
  ) {
    return '$length 件のプレイリストをインポートしました（一致：$totalMatched / $totalTracks 曲、$overallRate%）。';
  }

  @override
  String get playlistIn => 'いずれかに一致';

  @override
  String get playlistLastPlayed => '最終再生日時';

  @override
  String get playlistLessOrEqual => '以下';

  @override
  String get playlistLessThan => 'より小さい';

  @override
  String get playlistLoved => 'お気に入り';

  @override
  String get playlistMatchImport => '照合してインポート';

  @override
  String get playlistMatchesTracksAgainstYourLibrary =>
      '曲名・アーティスト・アルバム・再生時間でライブラリと自動照合します。iTunes XML・Spotify JSON・Exportify CSV に対応。';

  @override
  String get playlistMatching => '照合中…';

  @override
  String playlistMergedFailed(Object added, Object failed) {
    return '$added 曲を統合（$failed 曲失敗）';
  }

  @override
  String playlistMergedTracks(Object added) {
    return '$added 曲を統合しました';
  }

  @override
  String get playlistMoveToFolder => 'フォルダへ移動';

  @override
  String get playlistNewFolder => '新しいフォルダ';

  @override
  String get playlistNewPlaylistFolder => '新しいプレイリストフォルダ';

  @override
  String get playlistNoPlaylistsInThisFolder => 'このフォルダにプレイリストはありません';

  @override
  String get playlistNotEquals => '等しくない';

  @override
  String get playlistNotIn => 'いずれにも不一致';

  @override
  String get playlistOnlineCollections => 'オンラインコレクション';

  @override
  String get playlistOpenFirstPlaylist => '最初のプレイリストを開く';

  @override
  String get playlistPasteClipboard => 'クリップボードから貼り付け';

  @override
  String get playlistPickAXmlJsonCsv =>
      '.xml / .json / .csv ファイルを選択するか、テキストを貼り付けてください…';

  @override
  String get playlistPickItunesSpotifyExportFile =>
      'iTunes / Spotify エクスポートファイルを選択';

  @override
  String get playlistPlayCount => '再生回数';

  @override
  String get playlistQualityScore => '音質スコア';

  @override
  String get playlistRating => '評価';

  @override
  String playlistRemovedEntries(Object removed) {
    return '$removed 件を削除しました';
  }

  @override
  String playlistRemovedMissingEntries(Object removed) {
    return '見つからない $removed 件を削除しました';
  }

  @override
  String get playlistRenameFolder => 'フォルダ名を変更';

  @override
  String get playlistRootNoFolder => 'ルート（フォルダ外）';

  @override
  String get playlistSampleRateHz => 'サンプルレート（Hz）';

  @override
  String playlistSavedTracksTo(Object saved, Object name) {
    return '$saved 曲を「$name」に保存しました';
  }

  @override
  String playlistSavedTracksToFailed(Object saved, Object name, Object failed) {
    return '$saved 曲を「$name」に保存しました（$failed 曲失敗）';
  }

  @override
  String playlistSelectAllListedEntries(Object visibleCount) {
    return '表示中の $visibleCount 件をすべて選択';
  }

  @override
  String playlistSelected(Object count) {
    return '$count 件選択中';
  }

  @override
  String playlistUnmatched(Object length) {
    return '未一致の曲（$length 曲）：';
  }

  @override
  String get pluginAllInstalledPluginsAreUp => 'インストール済みのプラグインはすべて最新です。';

  @override
  String get pluginAllowAndroidExtension => 'Android 拡張機能の実行を許可';

  @override
  String pluginAllowRunning(Object program) {
    return '$program の実行を許可';
  }

  @override
  String get pluginAndroidNativeExtension => 'Android ネイティブ拡張機能';

  @override
  String get pluginBack => '戻る';

  @override
  String get pluginBrowseSource => 'ソースを閲覧';

  @override
  String get pluginBrowseSourceCatalogs => 'ソースカタログを閲覧';

  @override
  String pluginCheckFailed(Object error) {
    return '確認に失敗しました：$error';
  }

  @override
  String get pluginCheckPluginUpdates => 'プラグインの更新を確認';

  @override
  String get pluginCheckingCatalogVersions => 'カタログのバージョンを確認中…';

  @override
  String get pluginClipboardIsEmpty => 'クリップボードは空です';

  @override
  String get pluginConfirmImport => 'インポートを確定';

  @override
  String get pluginCopiedLekisRuleShareCode => 'lekis://rule/ 共有コードをコピーしました';

  @override
  String get pluginCopiedRuleJson => 'ルール JSON をコピーしました';

  @override
  String get pluginCopyRuleJson => 'ルール JSON をコピー';

  @override
  String get pluginCopyShareCode => '共有コードをコピー';

  @override
  String get pluginCreateDeclarativeRule => '宣言型ルールを作成';

  @override
  String get pluginDeclarativeRule => '宣言型ルール';

  @override
  String get pluginDeclarativeRulesRunZeroArbitrary =>
      '宣言型ルールは任意コードを実行せず、すべての通信は下の許可済み HTTPS ドメインのみに厳格に制限されます。';

  @override
  String get pluginDesktopOnlyInstallTheProgram =>
      'デスクトップ専用です。先にこのプログラムをインストールしてください。許可するとローカルファイルとネットワークにアクセスできます。';

  @override
  String get pluginEd25519Signed => 'Ed25519 署名済み';

  @override
  String get pluginEditRule => 'ルールを編集';

  @override
  String get pluginEnableAMusicSourceIn => 'プラグイン設定で音楽ソースを有効にすると、ここで閲覧できます。';

  @override
  String get pluginEnterASongOrArtist => 'テストする曲名またはアーティストを入力…';

  @override
  String get pluginFormatJson => 'JSON を整形';

  @override
  String get pluginImportCommunityRule => 'コミュニティルールをインポート';

  @override
  String get pluginInstalledImportWillOverwrite => 'インストール済み — インポートで上書きされます';

  @override
  String get pluginInvalidSignature => '無効な署名';

  @override
  String get pluginLoadMore => 'さらに読み込む';

  @override
  String get pluginMetadata => 'メタデータ';

  @override
  String get pluginMygoCompatibilitySearchPublicCollections =>
      'MyGO 互換プラグイン：検索・公開コレクション閲覧・直接音声再生に対応。Web サインイン・リモート再生・バックグラウンド変換は非対応です。';

  @override
  String get pluginNativeCodeHasTheSame =>
      'ネイティブコードはアプリと同等の権限（アプリデータおよびネットワークへのアクセス）を持ち、ドメイン制限を受けません。信頼できるプラグインのみ許可してください。オフにすると以降の呼び出しを遮断しますが、実行中の処理は継続する場合があります。';

  @override
  String get pluginNoCodeTheme => 'ノーコード（テーマ）';

  @override
  String get pluginNoMusicHereYet => 'まだコンテンツがありません';

  @override
  String get pluginNoTracksMatched => '一致する曲はありませんでした。';

  @override
  String get pluginOpenACollectionFromA => 'ソース内のプレイリストやランキングを開くと購読できます。';

  @override
  String get pluginOrEnterATrackId => 'またはトラック ID を入力してストリーム解析をテスト…';

  @override
  String get pluginPasteFromClipboard => 'クリップボードから貼り付け';

  @override
  String get pluginPasteJsonLekisRuleShare =>
      'JSON・lekis://rule/ 共有コードを貼り付けるか .json ファイルを選択';

  @override
  String pluginPasteThePublisherN32Byte(Object name) {
    return '発行者の 32 バイト Ed25519 公開鍵（Base64）を貼り付けて $name の署名を検証します。';
  }

  @override
  String get pluginPickJsonFile => '.json ファイルを選択';

  @override
  String get pluginPlaylistImporter => 'プレイリストインポーター';

  @override
  String get pluginPreviewPermissions => '権限をプレビュー';

  @override
  String get pluginRecheck => '再確認';

  @override
  String get pluginRefreshCollection => 'コレクションを更新';

  @override
  String pluginResultsTracksMs(Object length, Object latencyMs) {
    return '検索結果：$length 曲（$latencyMs ms）';
  }

  @override
  String get pluginRetryLoadingProcessPermission => 'プロセス権限の再読み込み';

  @override
  String get pluginRule => 'ルール';

  @override
  String get pluginRuleDraft => 'ルールの下書き';

  @override
  String get pluginRuleJsonLekisRuleShare =>
      'ルール JSON / lekis://rule/... 共有コード / HTTPS .json URL';

  @override
  String get pluginRunSearchTest => '検索テストを実行';

  @override
  String get pluginRunsReadOnlySearchAnd =>
      '読み取り専用の検索・ストリーム権限テストのみを実行し、ライブラリには書き込みません。';

  @override
  String get pluginScrobbler => 'Scrobble';

  @override
  String get pluginSearchTestFailed => '検索テストに失敗しました';

  @override
  String get pluginSignatureDidNotMatchUnsigned =>
      '署名が一致しませんでした（未署名または公開鍵が異なります）。';

  @override
  String get pluginSignatureValidForThisPublic => '署名の検証に成功しました（この公開鍵と一致）。';

  @override
  String get pluginSignedUnverifiedKey => '署名あり（公開鍵未検証）';

  @override
  String get pluginSource => 'ソース';

  @override
  String get pluginSourceDisabledOrRemoved => 'ソースが無効または削除されています';

  @override
  String get pluginStreamResolutionFailed => 'ストリーム URL の解決に失敗しました';

  @override
  String get pluginStreamUrlVerified => 'ストリーム URL を検証しました';

  @override
  String get pluginSubscriptions => '購読中';

  @override
  String get pluginSupportsHttpsCatalogJsonIndex =>
      'HTTPS の catalog.json / index.json、または GitHub の owner/repo 形式に対応';

  @override
  String get pluginTestRule => 'ルールをテスト';

  @override
  String get pluginTestSource => 'ソースをテスト';

  @override
  String get pluginTestStream => 'ストリームテスト';

  @override
  String get pluginUnsigned => '未署名';

  @override
  String get pluginUpdate => '更新';

  @override
  String get pluginUpdateUrlMustBeHttps => '更新 URL は有効な HTTPS である必要があります';

  @override
  String get pluginValidateSave => '検証して保存';

  @override
  String pluginVerificationFailed(Object e) {
    return '検証に失敗しました：$e';
  }

  @override
  String get pluginVerify => '検証';

  @override
  String get pluginVerifyEd25519Signature => 'Ed25519 署名を検証';

  @override
  String get pluginVideo => '動画再生';

  @override
  String get pluginVisualizer => 'ビジュアライザー';

  @override
  String podcastDaysAgo(Object days) {
    return '$days 日前';
  }

  @override
  String get podcastDownloadRemoveOffline => 'オフラインダウンロード / キャッシュ削除';

  @override
  String get podcastDownloadingEpisode => 'エピソードをダウンロード中…';

  @override
  String podcastEpisodeDownloadFailed(Object e) {
    return 'エピソードのダウンロードに失敗しました：$e';
  }

  @override
  String get podcastEpisodeDownloadedForOfflinePlay => 'エピソードをオフライン保存しました';

  @override
  String podcastH(Object hours) {
    return '$hours時間';
  }

  @override
  String podcastHM(Object hours, Object minutes) {
    return '$hours時間$minutes分';
  }

  @override
  String podcastLeft(Object position) {
    return '残り $position';
  }

  @override
  String podcastM(Object minutes) {
    return '$minutes分';
  }

  @override
  String get podcastOfflineEpisodeRemoved => 'オフライン音声を削除しました';

  @override
  String podcastPlayed2(Object position) {
    return '$position まで再生済み';
  }

  @override
  String podcastS(Object seconds) {
    return '$seconds秒';
  }

  @override
  String get podcastToday => '今日';

  @override
  String get podcastYesterday => '昨日';

  @override
  String get radioChina => '中国';

  @override
  String get radioChinese => '中国語';

  @override
  String get radioClearFilters => 'フィルターをクリア';

  @override
  String get radioDeleteCustomStation => 'カスタム放送局を削除';

  @override
  String get radioEnglish => '英語';

  @override
  String get radioFrench => 'フランス語';

  @override
  String get radioGerman => 'ドイツ語';

  @override
  String get radioItalian => 'イタリア語';

  @override
  String get radioJapanese => '日本語';

  @override
  String get radioKorean => '韓国語';

  @override
  String get radioOnlyHttpAndHttpsAre =>
      'http:// と https:// のみ対応しています。認証情報は保存されません。';

  @override
  String get radioPortuguese => 'ポルトガル語';

  @override
  String get radioRemoveFromFavorites => 'お気に入りから削除';

  @override
  String get radioRussian => 'ロシア語';

  @override
  String get radioSpanish => 'スペイン語';

  @override
  String get radioSupportsASingleHttpHttps =>
      '単一の http/https ストリーム URL または M3U / PLS プレイリストの貼り付けに対応します。';

  @override
  String get searchAlbumCatalogue => 'アルバムカタログ';

  @override
  String get searchAlbums => 'アルバムを検索';

  @override
  String get searchArtist => 'アーティスト';

  @override
  String get searchBrowseSource => 'ソースを閲覧';

  @override
  String get searchClearAll => 'すべてクリア';

  @override
  String get searchCouldNotOpenLink => 'リンクを開けませんでした';

  @override
  String get searchCouldNotRemoveTheCredential => '認証情報を削除できませんでした';

  @override
  String get searchCouldNotSaveTheCredential => '認証情報を保存できませんでした';

  @override
  String get searchEnterASongArtistOr => '曲名・アーティスト・曲の URL を入力してください。';

  @override
  String get searchEnterAnAlbumArtistAnd => 'アルバム・アーティスト・2文字の国コードを入力してください';

  @override
  String get searchFailedCheckTheToken =>
      '検索に失敗しました。トークン・国コード・接続を確認してください（期限切れのトークンは更新が必要です）。';

  @override
  String searchFor(Object name, Object query) {
    return '$name で「$query」を検索';
  }

  @override
  String get searchIn => '検索対象';

  @override
  String get searchMarketEGSg => '国コード（例：JP）';

  @override
  String get searchNoAlbumsFound => 'アルバムが見つかりません';

  @override
  String searchNoResultsFor(Object query) {
    return '「$query」に一致する結果はありません';
  }

  @override
  String get searchOnThisDeviceTheToken =>
      'このデバイスではトークンはメモリ上のみに保持され、ページを閉じると消去されます。';

  @override
  String get searchOnlineAlbumCatalogue => 'オンラインアルバムカタログ';

  @override
  String get searchRecentSearches => '最近の検索';

  @override
  String searchRemove(Object query) {
    return '「$query」を削除';
  }

  @override
  String get searchRemoveToken => 'トークンを削除';

  @override
  String get searchReplaceToken => 'トークンを更新';

  @override
  String get searchSaveSecurely => '安全に保存';

  @override
  String get searchShowMoreResults => 'さらに結果を表示';

  @override
  String searchShowingFirstResults(Object searchMaxLimit) {
    return '先頭 $searchMaxLimit 件を表示中';
  }

  @override
  String get searchShuffleAll => 'すべてシャッフル';

  @override
  String get searchSongs => '曲を検索';

  @override
  String get searchSongsAlbumsArtists => '曲・アルバム・アーティスト';

  @override
  String get searchSourceUnavailable => 'ソースが利用できません';

  @override
  String get searchTryAnotherKeywordOrCheck => '別のキーワードを試すか、スペルを確認してください。';

  @override
  String get searchUseForThisSession => 'このセッションのみ使用';

  @override
  String get searchYouCanAlsoSearchChinese => '中国語タイトルはピンインでも検索できます。';

  @override
  String get searchYourLibrary => 'ライブラリを検索';

  @override
  String get settingsAPresetWithThisName => '同じ名前のプリセットがすでに存在します。';

  @override
  String get settingsAddApi => 'API を追加';

  @override
  String get settingsAddCustomApiSource => 'カスタム API ソースを追加';

  @override
  String get settingsAdvertiseThisDeviceAsA =>
      'このデバイスを LAN 内の DLNA MediaRenderer スピーカーとして公開します';

  @override
  String get settingsAiLyricsTranslation => 'AI 歌詞翻訳';

  @override
  String get settingsAmber => 'アンバー';

  @override
  String get settingsAndroidCannotExecuteExternalLlama =>
      'Android では外部ローカル実行環境を使用できません。LAN の Ollama または OpenAI 互換 API をご利用ください';

  @override
  String get settingsApiBaseUrl => 'API ベース URL';

  @override
  String get settingsApiKeyCleared => 'API キーを削除しました';

  @override
  String get settingsApiKeyNeeded => 'API キーが必要';

  @override
  String get settingsApiKeySaved => 'API キーを保存しました';

  @override
  String get settingsApiKeyToken => 'API キー / トークン';

  @override
  String get settingsAppendUnplayedLibraryTracksWhen =>
      'キュー終了時（リピートオフ）に未再生のライブラリ曲を自動追加して再生を続けます';

  @override
  String get settingsArtworkApi => 'アートワーク API';

  @override
  String get settingsArtworkProvidersHigherPriorityRuns =>
      'アートワーク提供元の優先順位（上位から並列検索）';

  @override
  String get settingsArtworkSources => 'アートワークソース';

  @override
  String get settingsAssociateMp3FlacM4aWav =>
      'MP3・FLAC・M4A・WAV・OGG・OPUS・DSF を関連付け、ダブルクリックで Lekis Music で再生します';

  @override
  String get settingsAuthentication => '認証方式';

  @override
  String get settingsAutoContinueRadio => '再生終了後に自動で類似曲を続行';

  @override
  String get settingsAutoDeletePlayedPodcasts => '再生済みポッドキャストのオフラインファイルを自動削除';

  @override
  String get settingsAutoDetectModelsDirApp => '自動検出（モデルフォルダ / アプリフォルダ / PATH）';

  @override
  String get settingsAutoPlayOnStartup => '起動時に自動再生';

  @override
  String get settingsAutoScanLocalMusicOn => '起動時にローカル音楽を自動スキャン';

  @override
  String get settingsAutomaticallyDiscoverStandardLocalMusic =>
      '起動時に標準の音楽フォルダを自動検出し、新しい曲を差分スキャンします';

  @override
  String get settingsAutomaticallyResumePlaybackAfterRestoring =>
      '起動時に前回のキューを復元した後、自動で再生を再開します';

  @override
  String settingsBackupRestoreFailed(Object e) {
    return 'バックアップの復元に失敗しました：$e';
  }

  @override
  String get settingsBatchExportAllPlaylistsM3u8 =>
      'すべてのプレイリストを一括エクスポート (.m3u8)';

  @override
  String settingsBatchPlaylistExportFailed(Object e) {
    return '一括エクスポートに失敗しました：$e';
  }

  @override
  String get settingsBilingualOutput => 'バイリンガル表示（原文＋訳文）';

  @override
  String settingsCachedTranslationsAvailableOffline(Object cacheCount) {
    return '$cacheCount 曲の翻訳をキャッシュ済み（オフライン利用可）';
  }

  @override
  String get settingsCellularStreamingQuality => 'モバイル通信時の再生音質';

  @override
  String get settingsCheckTheJsonFormat => 'JSON 形式を確認してください';

  @override
  String get settingsChooseDirectPlayOrServer =>
      'モバイル通信で Jellyfin / Emby / Subsonic / Plex を再生する際、原盤直再生またはサーバー変換ビットレートを選択します';

  @override
  String get settingsChooseDirectPlayOrServer2 =>
      'モバイル通信でメディアサーバーを再生する際の原盤直再生または変換ビットレートを選択します';

  @override
  String get settingsChooseFolderForExportedPlaylists => 'プレイリストの出力先フォルダを選択';

  @override
  String get settingsCircuitOpen => '一時停止中';

  @override
  String get settingsClearKey => 'キーを削除';

  @override
  String get settingsClearSavedSecret => '保存済みのキーを削除';

  @override
  String settingsClearedCachedTranslations(Object removed) {
    return '$removed 件の翻訳キャッシュを削除しました';
  }

  @override
  String get settingsCommaSeparatedEGHome => 'カンマ区切りで指定（例：Home_5G, Home_2.4G）';

  @override
  String settingsConfigureApiKey(Object name) {
    return '$name の API キーを設定';
  }

  @override
  String get settingsConnectYourOwnArtworkOr =>
      '独自のカバーまたは歌詞 HTTP API を接続できます。キーは OS のキーチェーンに暗号化保存されます。';

  @override
  String get settingsCopied2 => '設定をコピーしました';

  @override
  String get settingsCopyJson => 'JSON をコピー';

  @override
  String get settingsCopyLightweightSettingsJsonTo =>
      '軽量な設定 JSON のみをクリップボードにコピー（プレイリスト・履歴は除外）';

  @override
  String get settingsCustomApi => 'カスタム API';

  @override
  String get settingsCustomLrclibBaseUrl => 'カスタム LRCLIB ベース URL';

  @override
  String get settingsCustomLrclibMirrorUrl => 'カスタム LRCLIB ミラー URL';

  @override
  String get settingsDataSaverOnMeteredLow => '従量課金ネットワーク・低電力時のデータ節約';

  @override
  String settingsDeleteAndItsSavedSecret(Object name) {
    return '「$name」と保存済みのキーを削除しますか？';
  }

  @override
  String get settingsDeleteCustomApi => 'カスタム API を削除';

  @override
  String get settingsDeleteModel => 'モデルを削除';

  @override
  String settingsDeleted(Object fileName) {
    return '$fileName を削除しました';
  }

  @override
  String get settingsDirectImage => '画像 URL 直指定';

  @override
  String get settingsDiscoverAudioInStandardLocal =>
      '標準のローカル音楽フォルダから音声ファイルを自動検出しライブラリに同期します';

  @override
  String get settingsDlnaReceiverName => 'DLNA レシーバー名';

  @override
  String settingsDoesNotSupportThisTracks(Object device, Object format) {
    return '$device はこの曲の形式（$format）に非対応のため、通常出力で再生します';
  }

  @override
  String get settingsDownload => 'ダウンロード';

  @override
  String settingsDownloadFailed(Object errText) {
    return 'ダウンロードに失敗しました：$errText';
  }

  @override
  String get settingsDownloadOfflineModel => 'オフラインモデルをダウンロード';

  @override
  String get settingsDownloadStart => 'ダウンロードして起動';

  @override
  String get settingsDownloadUrlOptionalMirror => 'ダウンロード URL（任意ミラー）';

  @override
  String settingsDownloadedStarted(Object afterDownloadName, Object port) {
    return '$afterDownloadName$port をダウンロードして起動しました';
  }

  @override
  String get settingsEGMyCoverService => '例：マイカバーサービス';

  @override
  String get settingsEGMyLyricsService => '例：マイ歌詞サービス';

  @override
  String get settingsEditCustomApiSource => 'カスタム API ソースを編集';

  @override
  String get settingsEnableAiLyricsTranslation => 'AI 歌詞翻訳を有効にする';

  @override
  String get settingsEnableDlnaMediarenderer => 'DLNA MediaRenderer を有効にする';

  @override
  String get settingsEnterAHostnameOrIp => 'ホスト名または IP アドレスを入力してください';

  @override
  String get settingsEnterANameOrJson => '名前または JSON を入力してください。';

  @override
  String get settingsEnterANewKeyTo => '上書きする新しいキーを入力';

  @override
  String get settingsEnterAPortFromN1 => '1〜65535 のポート番号を入力してください';

  @override
  String get settingsEnterTheSixDigitCode => '6桁のペアリングコードを入力してください';

  @override
  String get settingsExportEveryStaticPlaylistAs =>
      'すべての通常プレイリストを UTF-8 .m3u8 ファイルとして指定フォルダへ一括出力します';

  @override
  String get settingsExportFullLibraryBackupJson =>
      '完全ライブラリバックアップをエクスポート (.json)';

  @override
  String settingsExportedPlaylistsTo(Object written, Object dirPath) {
    return '$written 件のプレイリストを $dirPath にエクスポートしました';
  }

  @override
  String get settingsExportsSettingsLovedRatingsPlay =>
      '設定・お気に入り・評価・再生回数・フォルダ・プレイリスト・カスタムタグを出力します（認証情報は除外）';

  @override
  String get settingsExtraHeadersOptionalKeyValue =>
      '追加ヘッダー（任意・1行ごとに Key: Value）';

  @override
  String get settingsExtractEmbeddedCoverFromFirst =>
      'NAS アルバムの先頭曲から埋め込みカバーを抽出';

  @override
  String settingsFailedMs(Object elapsedMs) {
    return '失敗 · $elapsedMs ms';
  }

  @override
  String settingsFailedToExtractUpdateArchive(Object stderr) {
    return '更新アーカイブの展開に失敗しました：$stderr';
  }

  @override
  String settingsFailedToStartLocalModel(Object errText) {
    return 'ローカルモデルの起動に失敗しました：$errText';
  }

  @override
  String settingsFailedToStopLocalServer(Object errText) {
    return 'ローカルサーバーの停止に失敗しました：$errText';
  }

  @override
  String get settingsForest => 'フォレスト';

  @override
  String get settingsFriendlyName => 'フレンドリー名';

  @override
  String settingsFullBackupExportFailed(Object e) {
    return '完全バックアップのエクスポートに失敗しました：$e';
  }

  @override
  String get settingsHeaderName => 'ヘッダー名';

  @override
  String get settingsHomeScreenWidget => 'ホーム画面ウィジェット';

  @override
  String get settingsHomeWiFiSsids => '自宅 Wi-Fi の SSID';

  @override
  String get settingsHttpMethod => 'HTTP メソッド';

  @override
  String get settingsIdleAutoUnload => 'アイドル時自動アンロード';

  @override
  String get settingsImportAPreviouslySavedLekis =>
      '以前保存した Lekis バックアップ JSON を読み込み、ライブラリ状態を復元します';

  @override
  String settingsImportFailed(Object e) {
    return 'インポートに失敗しました：$e';
  }

  @override
  String get settingsImportJson => 'JSON をインポート';

  @override
  String get settingsImportPreset => 'プリセットをインポート';

  @override
  String get settingsImportSettings => '設定をインポート';

  @override
  String settingsImportedSettings(Object applied) {
    return '$applied 件の設定をインポートしました';
  }

  @override
  String get settingsInAppUpdateIsNot => 'この環境ではアプリ内アップデート非対応です';

  @override
  String get settingsInstallFolderIsNotWritable =>
      'インストール先フォルダに書き込めません。手動でアップデートをダウンロードしてください';

  @override
  String get settingsInvalidPresetJsonOrUnsupported =>
      'プリセット JSON が無効か、対応していないバージョンです。';

  @override
  String get settingsJsonCopied => 'JSON をコピーしました';

  @override
  String get settingsJsonPath => 'JSON パス';

  @override
  String get settingsJsonPathCommaSeparatedFallbacks =>
      'JSON 抽出パス（カンマ区切りで代替指定）';

  @override
  String get settingsJsonPathModeRequiresA => 'JSON パスモードではフィールドパスが必要です';

  @override
  String get settingsKeepOriginalAndTranslationOn =>
      '同じタイムスタンプに原文と訳文を併記します。オフにすると訳文のみ表示します。';

  @override
  String get settingsKeySaved => 'キー保存済み';

  @override
  String get settingsLeaveBlankToKeepExisting => '空欄で既存のキーを維持、入力すると上書きします';

  @override
  String get settingsLeaveBlankToRestoreDefault =>
      '空欄で公式デフォルト https://lrclib.net に戻ります';

  @override
  String get settingsLlamaServerBinaryPath => 'llama-server バイナリパス';

  @override
  String get settingsLlamaServerPath => 'llama-server のパス';

  @override
  String get settingsLlamaServerReadyTapTo => 'ローカル実行環境の準備完了（タップでパス変更）';

  @override
  String get settingsLocalDlnaReceiver => 'ローカル DLNA レシーバー';

  @override
  String get settingsLocalHyMt3N1N8B => 'ローカル Hy-MT3 1.8B (GGUF)';

  @override
  String get settingsLocalInferenceServer => 'ローカル推論サーバー';

  @override
  String get settingsLocalServerStoppedAndMemory => 'ローカルサーバーを停止し、メモリを解放しました';

  @override
  String get settingsLogsCopied => 'ログをコピーしました';

  @override
  String get settingsLowMemoryNoticeN4Gb => '低メモリ端末のお知らせ（4 GB 以下）';

  @override
  String get settingsLyricsApi => '歌詞 API';

  @override
  String get settingsLyricsProvidersHigherPriorityRuns => '歌詞提供元の優先順位（上位優先）';

  @override
  String get settingsLyricsSourceOptions => '歌詞ソース詳細オプション';

  @override
  String get settingsLyricsSources => '歌詞ソース';

  @override
  String get settingsMetadataCustomApis => 'メタデータとカスタム API';

  @override
  String settingsModelDownloadedAndSelectedBut(Object errText) {
    return 'モデルのダウンロードと選択は完了しましたが起動に失敗しました：$errText';
  }

  @override
  String get settingsModelName => 'モデル名';

  @override
  String get settingsModelsAreNeverBundledAnd =>
      'モデルはアプリに同梱されず、必要時にオンデマンドでダウンロードされます。完了後は自動でローカルモードを有効化し起動します。カスタムミラー URL も指定可能です。';

  @override
  String get settingsModelsDirectory => 'モデル保存フォルダ';

  @override
  String get settingsMoonrise => 'ムーンライズ';

  @override
  String get settingsMoveDown => '下へ移動';

  @override
  String get settingsMoveUp => '上へ移動';

  @override
  String get settingsN128KbpsLowData => '128 kbps（通信量節約）';

  @override
  String get settingsN15Minutes => '15 分';

  @override
  String get settingsN192KbpsDataSaver => '192 kbps（データ節約）';

  @override
  String get settingsN1Minute => '1 分';

  @override
  String get settingsN30Minutes => '30 分';

  @override
  String get settingsN320KbpsRecommended => '320 kbps（推奨）';

  @override
  String get settingsN3Minutes => '3 分';

  @override
  String get settingsN5MinutesDefault => '5 分（デフォルト）';

  @override
  String get settingsNever => '自動終了しない';

  @override
  String get settingsNoAppBundleFoundIn => '更新アーカイブ内に .app バンドルが見つかりませんでした';

  @override
  String get settingsNoLocalLlamaServerFound =>
      'ローカル実行環境が見つかりません。初回起動時に公式ランタイム（約 16〜25 MB）を自動取得します（タップでパス指定可）';

  @override
  String get settingsNoLogsYet => 'ログはまだありません';

  @override
  String get settingsNoOfflineModelInstalledAuto =>
      'オフラインモデル未導入（下からダウンロードすると自動起動します）';

  @override
  String get settingsNoStaticPlaylistsToExport => 'エクスポートできる通常プレイリストがありません';

  @override
  String get settingsNotRunningFromAApp =>
      '.app バンドルから実行されていません。リリースページから手動更新してください';

  @override
  String get settingsNotSetAllWiFi =>
      '未設定（すべての Wi-Fi を自宅扱い）。自宅 SSID をカンマ区切りで指定すると LAN フェイルオーバーが正確になります';

  @override
  String get settingsNotSetOptionalForOllama => '未設定（ローカル Ollama は空欄可）';

  @override
  String get settingsOcean => 'オーシャン';

  @override
  String get settingsOff => 'オフ';

  @override
  String get settingsOfflineModelHyMt3N1 => 'オフラインモデル · Hy-MT3 1.8B (2026)';

  @override
  String settingsOkMsMatches(Object elapsedMs, Object matchCount) {
    return '成功 · $elapsedMs ms · $matchCount 件一致';
  }

  @override
  String get settingsOllamaLocal => 'Ollama（ローカル）';

  @override
  String get settingsOn => 'オン';

  @override
  String get settingsOpenaiCompatibleApi => 'OpenAI 互換 API';

  @override
  String get settingsOriginalDirectPlay => 'オリジナル（直接再生）';

  @override
  String get settingsPasteExportedJson => 'エクスポートした JSON を貼り付け';

  @override
  String get settingsPasteExportedSettingsJsonTo => 'コピー済みの設定 JSON を貼り付けて復元します';

  @override
  String get settingsPasteYourApiKey => 'API キーを貼り付け';

  @override
  String get settingsPathCopied => 'パスをコピーしました';

  @override
  String get settingsPauseBackgroundFullTrackStream =>
      '従量課金ネットワークや低電力時にバックグラウンドのフル曲キャッシュを一時停止します';

  @override
  String get settingsPermanentCache => '永続翻訳キャッシュ';

  @override
  String get settingsPickLekisBackupJson => 'Lekis バックアップ JSON を選択';

  @override
  String get settingsPlainLrc => 'プレーンテキスト / LRC';

  @override
  String get settingsPleaseEnterAName => '名前を入力してください';

  @override
  String get settingsPleaseEnterTheAuthHeader =>
      '認証ヘッダー名またはクエリパラメーター名を入力してください';

  @override
  String get settingsPostJsonBody => 'POST JSON ボディ';

  @override
  String get settingsPreparingRuntimeAndStartingLocal =>
      'ローカル実行環境を準備してモデルを起動しています…';

  @override
  String get settingsPresetName => 'プリセット名';

  @override
  String get settingsPrivateKey => 'プライベートキー';

  @override
  String get settingsProvider => 'プロバイダー';

  @override
  String get settingsProviderCircuitBreakersReset => 'プロバイダーの再試行制限をリセットしました';

  @override
  String get settingsQueryParameterName => 'クエリパラメーター名';

  @override
  String get settingsQuickExportSettingsClipboard => '設定をクイック出力（クリップボード）';

  @override
  String get settingsQuickImportSettingsClipboard => '設定をクイック復元（クリップボード）';

  @override
  String get settingsReadsOnlyTheFirstTrack =>
      'cover.jpg がない場合、NAS アルバムの1曲目のヘッダーのみ読み込みます';

  @override
  String get settingsReceiverDisplayName => 'レシーバー表示名';

  @override
  String get settingsRefresh => '更新';

  @override
  String get settingsRemoveDownloadedEpisodeFilesOnce =>
      '再生完了したポッドキャストのダウンロード済みファイルを自動削除します';

  @override
  String get settingsResetBreakers => '再試行制限をリセット';

  @override
  String get settingsResponseParsing => 'レスポンス解析';

  @override
  String get settingsRestore => '復元';

  @override
  String get settingsRestoreFullBackup => '完全バックアップを復元';

  @override
  String get settingsRestoreFullBackupJson => '完全バックアップから復元 (.json)';

  @override
  String settingsRestoreSettingsLovedRatingsPlay(Object name) {
    return '「$name」から設定・お気に入り・評価・再生回数・フォルダ・プレイリスト・カスタムタグを復元しますか？既存の曲は削除されません。';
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
    return '復元完了：設定 $settingsRestored 件 · 曲状態 $userStatesRestored 曲 · フォルダ $foldersRestored 件 · プレイリスト $playlistsRestored 件（$playlistItemsRestored 曲）· カスタムタグ $overlaysRestored 件';
  }

  @override
  String get settingsRose => 'ローズ';

  @override
  String get settingsRunTest => 'テストを実行';

  @override
  String get settingsRunningFromAReadOnly =>
      '読み取り専用イメージから実行中です。先に「アプリケーション」へ移動してください';

  @override
  String get settingsSaveCurrentAppearance => '現在の外観を保存';

  @override
  String get settingsSaveFullLibraryBackup => '完全ライブラリバックアップを保存';

  @override
  String get settingsSaveThisAppearanceOrImport => '現在の外観を保存、または共有プリセットをインポート';

  @override
  String get settingsSavedEncryptedInOsCredential => 'OS の認証情報ストアに暗号化保存済み';

  @override
  String settingsSavedFullBackup(Object fileName) {
    return '完全バックアップを保存しました：$fileName';
  }

  @override
  String get settingsSavedSecurelyHidden => '安全に保存済み（非表示）';

  @override
  String get settingsScanLocalMusicNow => 'ローカル音楽を今すぐスキャン';

  @override
  String get settingsScanningLocalMusicFolders => 'ローカル音楽フォルダをスキャン中…';

  @override
  String get settingsScrapingStrategy => 'メタデータとキャッシュ';

  @override
  String get settingsSetApiKey => 'API キーを設定';

  @override
  String get settingsSetAsDefaultAudioPlayer => 'デフォルトのオーディオプレーヤーに設定';

  @override
  String get settingsShowTheAiTranslateButton =>
      '再生画面の歌詞ビューに AI 翻訳ボタンを表示します。オフにするとローカルサーバーも終了します。';

  @override
  String get settingsShowsWhatsPlayingOnYour => 'ホーム画面に再生中の曲と操作ボタンを表示します';

  @override
  String get settingsStopLlamaServerAutomaticallyAfter =>
      '一定時間操作がない場合にローカル実行環境を自動停止してメモリを解放します';

  @override
  String get settingsStoppedToggleOnToStart => '停止中（オンで今すぐ起動、または翻訳時に自動起動）';

  @override
  String get settingsStoredEncryptedInTheOs =>
      'キーは OS の認証情報ストアに暗号化保存され、平文保存や再表示は一切行われません。';

  @override
  String get settingsStoredEncryptedInTheOs2 =>
      'キーは OS の認証情報ストアに暗号化保存され、平文での保存や再表示は行われません。';

  @override
  String get settingsSwitchTranslationBackend => 'スイッチと翻訳バックエンド';

  @override
  String get settingsTargetLanguage => '翻訳先の言語';

  @override
  String settingsTest(Object name) {
    return '$name をテスト';
  }

  @override
  String get settingsTest2 => 'テスト';

  @override
  String get settingsTheRecommendedHyMt3N1 =>
      '推奨の Hy-MT3 1.8B（Apache-2.0）は独立したサードパーティ製オープンソースモデルであり、本プロジェクトとの商業提携等はありません。モデルは同梱されず、任意のミラーや Ollama、OpenAI 互換 API に切り替えられます。';

  @override
  String get settingsThirdPartyModelNotice => 'サードパーティモデルに関するお知らせ';

  @override
  String get settingsTopLevelValueMustBe => '最上位の値は JSON オブジェクトである必要があります';

  @override
  String get settingsTrackTitle => '曲名';

  @override
  String get settingsTranslatesTheFullSongIn =>
      '曲全体を文脈付きで一括翻訳し、LRC タイムスタンプを保持したまま SQLite に永続キャッシュします。';

  @override
  String get settingsTranslationCache => '翻訳キャッシュ';

  @override
  String get settingsTranslatorApiKey => '翻訳 API キー';

  @override
  String get settingsUnableToReadLyricSettings => '歌詞設定を読み込めませんでした';

  @override
  String get settingsUpdateArchiveShaN256Verification =>
      '更新アーカイブの SHA-256 検証に失敗しました';

  @override
  String get settingsUpdateKey => 'キーを更新';

  @override
  String get settingsUrlTemplate => 'URL テンプレート';

  @override
  String get settingsUrlTemplateMustStartWith =>
      'URL テンプレートは http:// または https:// で始まる必要があります';

  @override
  String get settingsYourLauncherCantAddIt =>
      'このランチャーからは直接追加できません。ホーム画面を長押し → ウィジェット → Lekis Music から追加してください。';

  @override
  String get shellBrowse => 'ブラウズ';

  @override
  String get shellCloseLyrics => '歌詞を閉じる';

  @override
  String sourcesAboutHMLeft(Object hours, Object rest) {
    return '残り約 $hours時間$rest分';
  }

  @override
  String sourcesAboutMLeft(Object minutes) {
    return '残り約 $minutes分';
  }

  @override
  String sourcesAboutSLeft(Object seconds) {
    return '残り約 $seconds秒';
  }

  @override
  String get sourcesAddToLibrary => 'ライブラリに追加';

  @override
  String get sourcesAutoScanLocalMusic => 'ローカル音楽を自動スキャン';

  @override
  String get sourcesAutoScanLocalMusic2 => 'ローカル音楽を自動スキャン';

  @override
  String get sourcesBrowseOnly => '閲覧のみ（スキャンしない）';

  @override
  String get sourcesBrowsePlay => 'ファイル閲覧・再生';

  @override
  String get sourcesChooseFoldersSongs => 'フォルダと曲を選択';

  @override
  String get sourcesConfirmSelection => '選択を確定';

  @override
  String get sourcesCopyCode => 'コードをコピー';

  @override
  String get sourcesDeselectAll => 'すべて選択解除';

  @override
  String get sourcesDlnaDeviceDescriptionUrl => 'DLNA デバイス記述 URL (XML)';

  @override
  String get sourcesDone => '完了';

  @override
  String get sourcesEditSelection => '選択内容を変更';

  @override
  String get sourcesFastIndexingMode => '高速インデックスモード';

  @override
  String sourcesFoldersSelected(Object folders) {
    return '$folders フォルダを選択中';
  }

  @override
  String sourcesFoldersSongs(Object folders, Object files) {
    return '$folders フォルダ · $files 曲';
  }

  @override
  String sourcesFoldersSongsSelected(Object folders, Object files) {
    return '$folders フォルダ · $files 曲を選択中';
  }

  @override
  String sourcesFoundLocalMusicFolderS(
    Object addedCount,
    Object rescannedExisting,
  ) {
    return '$addedCount 件のローカル音楽フォルダを検出してスキャンを開始し、既存の $rescannedExisting 件を更新しています';
  }

  @override
  String sourcesFoundLocalMusicFolderS2(Object addedCount) {
    return '$addedCount 件のローカル音楽フォルダを検出してスキャンを開始しました';
  }

  @override
  String get sourcesImportingSelectedItems => '選択項目をインポートしています…';

  @override
  String get sourcesInLibrary => 'ライブラリに追加済み';

  @override
  String get sourcesIncludedByParentFolder => '親フォルダにより選択済み';

  @override
  String get sourcesIndexInstantlyByFileName =>
      'スキャン時に音声タグを読まずファイル名で即時インデックスし、再生時にタグとカバーを読み込みます';

  @override
  String get sourcesNoAudioFilesFoundIn =>
      '標準のローカルフォルダに音声ファイルが見つかりませんでした。「ソースを追加」から手動で選択してください';

  @override
  String get sourcesNoFoldersOrSongsSelected => 'フォルダまたは曲が選択されていません';

  @override
  String get sourcesOnlyScanSelectedFoldersAnd =>
      '選択したフォルダと曲のみをスキャンします（大規模ライブラリ向け）';

  @override
  String get sourcesOpenPlexAuth => 'Plex 認証ページを開く';

  @override
  String get sourcesOpenPlexTvLinkAnd =>
      'ブラウザーで plex.tv/link を開いて下の4文字コードを入力するか、認証ページを直接開いてください：';

  @override
  String get sourcesPinExpiredTapRefreshTo =>
      'PIN の有効期限が切れました。更新をタップして再生成してください';

  @override
  String get sourcesPlayFolder => 'フォルダを再生';

  @override
  String get sourcesPlayNow => '今すぐ再生';

  @override
  String get sourcesPlexAuthorizedChooseAServer =>
      'Plex の認証が完了しました。接続するサーバーを選択してください：';

  @override
  String sourcesProcessed(Object done) {
    return '$done 件処理済み';
  }

  @override
  String get sourcesRetry2 => '再試行';

  @override
  String get sourcesSaveScanSelected => '保存して選択項目をスキャン';

  @override
  String get sourcesScanAll2 => 'すべてスキャン';

  @override
  String get sourcesScanAllAudioFilesUnder => 'このソース配下のすべての音声ファイルをスキャン';

  @override
  String get sourcesScanScope => 'スキャン範囲';

  @override
  String get sourcesScanScope2 => 'スキャン範囲';

  @override
  String get sourcesScanSelectionMode => 'スキャンと選択モード';

  @override
  String get sourcesScanStopped => 'スキャンを停止しました';

  @override
  String get sourcesScanningLocalMusic => 'ローカル音楽をスキャン中…';

  @override
  String sourcesScanningSources(Object count) {
    return '$count 件のソースをスキャン中';
  }

  @override
  String sourcesScanningSourcesFailedToStart(Object count, Object failed) {
    return '$count 件のソースをスキャン中（$failed 件の開始に失敗）';
  }

  @override
  String get sourcesSelectAll => 'すべて選択';

  @override
  String get sourcesSelectToImport => '選択してインポート';

  @override
  String get sourcesSelectedFoldersSongs => '選択したフォルダと曲';

  @override
  String get sourcesSignInWithPlexPin => 'Plex PIN でサインイン';

  @override
  String get sourcesSignInWithPlexPin2 => 'Plex PIN でサインイン';

  @override
  String get sourcesSkipAutomaticScanningBrowseAnd =>
      '自動スキャンをスキップし、ファイルを直接閲覧・再生してお気に入りのみライブラリに追加します';

  @override
  String sourcesSongsSelected(Object files) {
    return '$files 曲を選択中';
  }

  @override
  String get sourcesSourceConnectedOpenBrowseFiles =>
      'ソースに接続しました。「ファイル閲覧」から直接再生または必要に応じてインポートできます';

  @override
  String sourcesStartedScanningLocalMusicFolder(Object rescannedExisting) {
    return '$rescannedExisting 件のローカル音楽フォルダのスキャンを開始しました';
  }

  @override
  String get sourcesStopScan => 'スキャンを停止';

  @override
  String get sourcesThisFolderIsEmpty => 'このフォルダは空です';

  @override
  String get sourcesWaitingForAuthorization => 'ブラウザーでの認証完了を待機中…';

  @override
  String get statsAlbumNotFoundInLibrary => 'ライブラリにこのアルバムが見つかりません';

  @override
  String get statsAllTime => '全期間';

  @override
  String statsH(Object whole) {
    return '$whole時間';
  }

  @override
  String statsHM(Object whole, Object minutes) {
    return '$whole時間$minutes分';
  }

  @override
  String get statsListeningByHour => '時間帯別の再生';

  @override
  String get statsListeningStats => '再生統計';

  @override
  String statsM(Object total) {
    return '$total分';
  }

  @override
  String get statsMonthlyListening => '月別の再生';

  @override
  String get statsNoListeningHistoryYet => '再生履歴はまだありません';

  @override
  String get statsPlayAFewTracksTo => '何曲か再生すると、よく聴くアーティスト・アルバム・時間帯が表示されます。';

  @override
  String get statsPlays => '再生回数';

  @override
  String statsPlays2(Object plays) {
    return '$plays 回';
  }

  @override
  String get statsTimeRange => '期間';

  @override
  String get statsTopAlbums => 'トップアルバム';

  @override
  String get statsTopArtists => 'トップアーティスト';

  @override
  String get statsTopTracks => 'トップトラック';

  @override
  String get statsTotalTime => '合計再生時間';

  @override
  String get statsTracks => '曲';

  @override
  String statstext(Object y) {
    return '$y年';
  }

  @override
  String syncHttpPushedPulledApplied(
    Object stamp,
    Object pushed,
    Object pulled,
    Object applied,
  ) {
    return '$stamp · HTTP 送信 $pushed / 受信 $pulled / 適用 $applied';
  }

  @override
  String syncPushedPulledApplied(
    Object stamp,
    Object pushed,
    Object pulled,
    Object applied,
  ) {
    return '$stamp · 送信 $pushed / 受信 $pulled / 適用 $applied';
  }

  @override
  String downloadsDownloadFailedDetail(Object detail) {
    return 'ダウンロードに失敗しました：$detail';
  }

  @override
  String get downloadsNoMatchingDownloads => '一致するダウンロードがありません';

  @override
  String get downloadsNothingInFilter => 'このフィルターに一致する項目はありません';

  @override
  String downloadsRemoveFailedDetail(Object detail) {
    return 'ダウンロードの削除に失敗しました：$detail';
  }

  @override
  String downloadsTotalOnly(Object size) {
    return '合計 $size';
  }

  @override
  String downloadsTotalWithActive(Object size, int active) {
    return '合計 $size · $active 曲ダウンロード中';
  }

  @override
  String enrichDoneSummary(Object summary) {
    return '完了：$summary';
  }

  @override
  String libraryCouldntSaveEditsNothingWritten(int count) {
    return '$count 曲のタグ編集を保存できなかったため、書き込みを中止しました。';
  }

  @override
  String libraryCouldntSaveSongs(int count) {
    return '$count 曲の保存に失敗しました';
  }

  @override
  String libraryDuplicateGroupCount(int groups) {
    return '$groups 件の重複グループ';
  }

  @override
  String get libraryFieldListSeparator => '、';

  @override
  String libraryFieldsWritten(Object fields) {
    return '書き込んだ項目：$fields';
  }

  @override
  String libraryScanCompleteWithFailed(
    Object checked,
    Object unreadable,
    int failed,
  ) {
    return 'スキャン完了：$checked 件を確認、$unreadable 件が読み込み不可（$failed 件のソースを開けませんでした）';
  }

  @override
  String librarySongCountShort(int count) {
    return '$count 曲';
  }

  @override
  String libraryTracksInLibraryPeriod(int tracks) {
    return 'ライブラリ内 $tracks 曲。';
  }

  @override
  String get navPodcasts => 'ポッドキャスト';

  @override
  String get nowPlayingArtistListSeparator => '、';

  @override
  String nowPlayingCoverArtFor(Object title) {
    return '「$title」のアートワーク';
  }

  @override
  String nowPlayingCoverArtForBy(Object title, Object artists) {
    return '「$title」（$artists）のアートワーク';
  }

  @override
  String get nowPlayingSkipSilence => '無音スキップ';

  @override
  String nowPlayingTranslateToLang(Object lang, Object code) {
    return '$lang ($code) に翻訳';
  }

  @override
  String get playerAddedToQueue => '再生キューに追加しました';

  @override
  String playerAddedToQueueCount(int count) {
    return '$count 曲を再生キューに追加しました';
  }

  @override
  String get playerDeletedTrack => '削除された曲';

  @override
  String get playerPlayingNext => '次に再生します';

  @override
  String playerPlayingNextCount(int count) {
    return '$count 曲を次に再生します';
  }

  @override
  String playlistAddedTracksAlready(int already) {
    return '（$already 曲は追加済み）';
  }

  @override
  String playlistAddedTracksBase(int added, Object name) {
    return '$added 曲を「$name」に追加しました';
  }

  @override
  String playlistAddedTracksFailed(int failed) {
    return '（$failed 曲失敗）';
  }

  @override
  String playlistCopiedExport(Object format, int n) {
    return '$format テキストをコピーしました（$n 件）';
  }

  @override
  String playlistDetailReorderSubtitle(int n) {
    return '$n 曲 · 上下で並べ替え可能';
  }

  @override
  String playlistEntryCountMessage(Object name, int n) {
    return '「$name」には $n 件の項目があります。';
  }

  @override
  String playlistImportedSummary(int matched, int total) {
    return '$matched 曲をインポートしました（全 $total 件）。';
  }

  @override
  String playlistImportedWithMissing(int matched, int missing, int total) {
    return '$matched 曲をインポート、$missing 件のパスが未一致（全 $total 件）。';
  }

  @override
  String playlistMediaServerCount(int n) {
    return '$n 台のメディアサーバー';
  }

  @override
  String playlistMoreSongs(int n) {
    return 'ほか $n 曲…';
  }

  @override
  String playlistPreviewMatches(int n) {
    return 'プレビュー：$n 曲一致';
  }

  @override
  String playlistSmartMatched(int n) {
    return 'スマートプレイリスト · $n 曲一致';
  }

  @override
  String playlistSmartMatchedCapped(int n) {
    return 'スマートプレイリスト · $n+ 曲一致';
  }

  @override
  String playlistSongCount(int n) {
    return '$n 曲';
  }

  @override
  String playlistSyncedFromServer(Object serverName, int count) {
    return '「$serverName」から $count 件のプレイリストを同期しました';
  }

  @override
  String playlistSyncedFromServers(int count) {
    return 'サーバーから $count 件のプレイリストを同期しました';
  }

  @override
  String playlistSyncedWithFailures(int count, int failedServers) {
    return '$count 件のプレイリストを同期しました（$failedServers 台失敗）';
  }

  @override
  String pluginImportedRulesCount(int count) {
    return '$count 件のコミュニティルールをインポートしました';
  }

  @override
  String pluginInstalledCount(int count) {
    return '$count 個のプラグインをインストール済み';
  }

  @override
  String podcastAlreadySubscribedCount(int count) {
    return '$count 件は購読済み';
  }

  @override
  String podcastFailedCount(int count) {
    return '$count 件失敗';
  }

  @override
  String podcastImportFailedCount(int count) {
    return '$count 件の読み込みに失敗';
  }

  @override
  String podcastNewEpisodesCount(int count) {
    return '新着 $count 件';
  }

  @override
  String podcastRefreshedCount(int count) {
    return '$count 件の番組を更新しました';
  }

  @override
  String podcastSubscribedCount(int count) {
    return '$count 件を新規購読';
  }

  @override
  String get searchAppleDeveloperTokenHint =>
      'ご自身の Apple Music 開発者トークンを入力してください（期限切れ時に更新が必要）';

  @override
  String get searchResultsTitle => '検索結果';

  @override
  String get searchSpotifyAccessTokenHint =>
      'ご自身の Spotify Web API アクセストークンを入力してください（期限切れ時に更新が必要）';

  @override
  String settingsConfidenceAutoApply(int percent) {
    return '信頼度：$percent%（自動適用）';
  }

  @override
  String settingsConfidenceReviewQueue(int percent) {
    return '信頼度：$percent%（確認待ち）';
  }

  @override
  String settingsDedupeMerged(int groups, int tracks) {
    return '$groups グループ（重複 $tracks 件）を統合しました';
  }

  @override
  String settingsDedupeMergedWithFp(int groups, int tracks, int fingerprinted) {
    return '$groups グループ（重複 $tracks 件）を統合し、$fingerprinted 件の音声指紋を計算しました';
  }

  @override
  String settingsDlnaRunningOnPort(Object port) {
    return '稼働中 · ポート $port · スマホや UPnP アプリからこの端末へキャストできます';
  }

  @override
  String settingsDownloadsSummary(int count, Object size) {
    return '$count 曲 · $size';
  }

  @override
  String settingsDownloadsSummaryActive(int count, Object size, int active) {
    return '$count 曲 · $size · $active 曲ダウンロード中';
  }

  @override
  String settingsFileCount(int n) {
    return '$n ファイル';
  }

  @override
  String get settingsLangZhCn => '簡体字中国語';

  @override
  String get settingsLangZhTw => '繁体字中国語';

  @override
  String settingsLocalServerRunningIdle(Object port, Object idleSecs) {
    return '稼働中 · 127.0.0.1:$port · アイドル $idleSecs秒';
  }

  @override
  String get settingsLocalServerStarted => 'ローカル推論サーバーを起動しました';

  @override
  String settingsLocalServerStartedPort(Object port) {
    return 'ローカル推論サーバーを起動しました（127.0.0.1:$port）';
  }

  @override
  String get settingsLowMemoryWarning =>
      '端末のメモリ容量が少なめです。Hy-MT3 1.8B のローカル実行には 4 GB 以上の RAM を推奨します。メモリ不足を避けるため、リモートの OpenAI 互換 API や LAN の Ollama の利用をご検討ください。';

  @override
  String settingsLowMemoryWarningMb(Object ramMb) {
    return '端末のメモリ容量が少なめです（$ramMb MB）。Hy-MT3 1.8B のローカル実行には 4 GB 以上の RAM を推奨します。メモリ不足を避けるため、リモートの OpenAI 互換 API や LAN の Ollama の利用をご検討ください。';
  }

  @override
  String settingsOfflineModelLanguagesRam(Object ramGb) {
    return '102 言語対応 · 推奨 RAM $ramGb GB 以上';
  }

  @override
  String get settingsScrobbleQueueEmpty => 'キューは空です';

  @override
  String settingsScrobbleQueued(int n) {
    return '送信待ち $n 件';
  }

  @override
  String settingsSourcesCount(int n) {
    return '$n 件のソース';
  }

  @override
  String settingsTrackCount(int n) {
    return '$n 曲';
  }

  @override
  String sourcesAudioFilesHere(int n) {
    return 'このフォルダに $n 件の音声ファイル';
  }

  @override
  String sourcesFoundDevices(int n) {
    return '$n 台のデバイスが見つかりました';
  }

  @override
  String get sourcesNoAudioFilesHere => 'このフォルダに音声ファイルはありません';

  @override
  String get statsUncategorized => '未分類';

  @override
  String get radioEyebrow => 'ラジオ';

  @override
  String get settingsScrobbleApiKey => 'API キー';

  @override
  String get settingsScrobbleApiSecret => 'API シークレット';

  @override
  String get settingsScrobbleSessionKey => 'セッションキー';

  @override
  String get settingsScrobbleUserToken => 'ユーザートークン';

  @override
  String get nowPlayingShareLyricsCard => '歌詞カードを共有';

  @override
  String get nowPlayingShareLyricsTitle => '歌詞をシェア';

  @override
  String nowPlayingLyricsPosterPickLines(int max) {
    return '最大 $max 行まで選べます';
  }

  @override
  String get nowPlayingLyricsPosterLines => '歌詞';

  @override
  String nowPlayingLyricsPosterLimit(int max) {
    return '1 枚のカードは最大 $max 行です';
  }

  @override
  String get nowPlayingLyricsPosterStyle => 'スタイル';

  @override
  String get nowPlayingLyricsPosterThemeAlbum => 'アルバム';

  @override
  String get nowPlayingLyricsPosterThemeGlass => 'すりガラス';

  @override
  String get nowPlayingLyricsPosterThemeEditorial => 'ペーパー';

  @override
  String get nowPlayingLyricsPosterThemeOled => 'ブラック';

  @override
  String get nowPlayingLyricsPosterSquare => 'スクエア';

  @override
  String get nowPlayingLyricsPosterStory => 'ストーリー';

  @override
  String get nowPlayingLyricsPosterTranslation => '翻訳も入れる';

  @override
  String get nowPlayingLyricsPosterSaveImage => '画像を保存';

  @override
  String get nowPlayingLyricsPosterCopyText => 'テキストをコピー';

  @override
  String get nowPlayingLyricsPosterSaved => '画像を保存しました';

  @override
  String get nowPlayingLyricsPosterSaveFailed => '画像を保存できませんでした';

  @override
  String get nowPlayingLyricsPosterCopied => '引用をコピーしました';

  @override
  String get nowPlayingLyricsPosterPreview => '歌詞カードのプレビュー';

  @override
  String get playerQueueUpNext => '次に再生';

  @override
  String get playerQueueHistory => '履歴';

  @override
  String get playerQueueHistoryEmpty => 'まだ何も再生していません';

  @override
  String get playerQueueHistoryEmptyDetail => '再生した曲がここに並びます。';

  @override
  String get playerQueueHistoryFailed => '履歴を読み込めませんでした';

  @override
  String get playerQueueHistoryActions => '曲の操作';

  @override
  String get folderPlayWithSubfolders => 'サブフォルダを含めて再生';

  @override
  String get folderPlayFolderOnly => 'このフォルダのみ再生';

  @override
  String get folderPlayNextWithSubfolders => 'フォルダとサブフォルダを次に再生';

  @override
  String get folderAddToQueue => 'フォルダをキューに追加';

  @override
  String get folderAddWithSubfoldersToQueue => 'フォルダとサブフォルダをキューに追加';

  @override
  String folderAddedTracksToQueue(int count) {
    return '$count 曲をキューに追加しました';
  }

  @override
  String folderPlayingTracksNext(int count) {
    return '次に $count 曲を再生します';
  }

  @override
  String get folderNoTracksInSubtree => 'このフォルダおよびサブフォルダに曲がありません';

  @override
  String get playerAutoplay => '自動再生';

  @override
  String get playerAutoplaySubtitle => 'キューの終了時に似た曲を自動で追加';

  @override
  String get playerAutoplayEnabled => '自動再生をオンにしました';

  @override
  String get playerAutoplayDisabled => '自動再生をオフにしました';

  @override
  String get nowPlayingSingMode => 'シングモード';

  @override
  String get nowPlayingVocalReduction => 'ボーカル軽減';

  @override
  String get nowPlayingVocalLevel => 'ボーカル音量';

  @override
  String get nowPlayingReduceVocals => 'ボーカルを抑える';

  @override
  String get nowPlayingVocalOff => 'オフ';

  @override
  String get nowPlayingVocalMax => '最大';

  @override
  String get nowPlayingVocalExclusiveBypassHint =>
      '排他ビットパーフェクトモード中は DSP がバイパスされます';

  @override
  String get signalPathAndCreditsTitle => 'シグナルパスとクレジット';

  @override
  String get signalPathTab => 'シグナルパス';

  @override
  String get signalPathCreditsTab => 'クレジット';

  @override
  String get signalPathBitPerfect => 'ビットパーフェクト';

  @override
  String get signalPathLossless => 'ロスレス';

  @override
  String get signalPathResampled => 'リサンプリング';

  @override
  String get signalPathSource => 'ソース';

  @override
  String get signalPathDecoder => 'デコーダー';

  @override
  String get signalPathDspProcessing => 'DSP 処理';

  @override
  String get signalPathOutput => '出力';

  @override
  String get signalPathExclusive => '排他';

  @override
  String get signalPathShared => '共有';

  @override
  String get signalPathDop => 'DoP';

  @override
  String get signalPathActive => '有効';

  @override
  String get signalPathBypassed => 'バイパス';

  @override
  String get signalPathReplayGain => 'ReplayGain';

  @override
  String get signalPathIdle => '再生停止中';

  @override
  String get signalPathLimiter => 'トゥルーピークリミッター';

  @override
  String get signalPathCrossfeed => 'クロスフィード';

  @override
  String get signalPathGraphicEq => '10 バンド EQ';

  @override
  String signalPathParametricEq(int count) {
    return 'パラメトリック EQ（$count バンド）';
  }

  @override
  String get signalPathBalance => 'バランス';

  @override
  String get signalPathTempoPitch => '再生速度・ピッチ';

  @override
  String get signalPathSkipSilence => '無音スキップ';

  @override
  String get signalPathSystemDefaultDevice => 'システム既定';

  @override
  String get creditsComposer => '作曲者';

  @override
  String get creditsWork => '作品';

  @override
  String get creditsMovement => '楽章';

  @override
  String get creditsAlbumArtist => 'アルバムアーティスト';

  @override
  String get creditsYear => '年';

  @override
  String get creditsGenre => 'ジャンル';

  @override
  String get creditsPlayCount => '再生回数';

  @override
  String get creditsFilePath => 'ファイルパス';

  @override
  String get creditsCopyPath => 'パスをコピー';

  @override
  String get creditsPathCopied => 'パスをコピーしました';

  @override
  String get settingsRememberLastView => '起動時に前回の画面を復元';

  @override
  String get settingsRememberLastViewHint =>
      'アプリを再起動したとき、ホームではなく前回開いていたタブやフォルダに戻ります';

  @override
  String get paneResizeSidebarHint => 'ナビゲーションサイドバーの幅を調整（ダブルクリックでリセット）';

  @override
  String get paneResizeFolderTreeHint => 'フォルダツリーパネルの幅を調整（ダブルクリックでリセット）';

  @override
  String get paneResizeContextPanelHint => 'サイドパネルの幅を調整（ダブルクリックでリセット）';

  @override
  String folderExpandAction(String name) {
    return '$name を展開';
  }

  @override
  String folderCollapseAction(String name) {
    return '$name を折りたたむ';
  }

  @override
  String nowPlayingSeekToLyricLine(String timestamp) {
    return '$timestamp にシーク';
  }

  @override
  String get nowPlayingLyricsTimingOffset => '歌詞タイミング調整';

  @override
  String get homeRecentlyAddedAlbums => '最近追加したアルバム';

  @override
  String get homeRecentlyAddedSongs => '最近追加した曲';

  @override
  String get homeQuickDownloaded => 'ダウンロード済み';

  @override
  String get librarySelectAll => 'すべて選択';

  @override
  String get libraryDeselectAll => '選択を解除';

  @override
  String libraryBatchSelectCapped(int count) {
    return '先頭 $count 曲を選択しました（一括選択上限）';
  }

  @override
  String libraryBatchFavorited(int count) {
    return '$count 曲をお気に入りに追加しました';
  }

  @override
  String libraryBatchUnfavorited(int count) {
    return '$count 曲をお気に入りから削除しました';
  }

  @override
  String libraryBatchQueuedDownloads(int count) {
    return '$count 曲をオフラインダウンロードに追加しました';
  }

  @override
  String get libraryBatchAlreadyDownloaded => '選択した曲はすでにオフラインで利用できます';

  @override
  String get settingsAutoSkipUnplayable => '再生できない曲を自動でスキップ';

  @override
  String get settingsAutoSkipUnplayableHint =>
      'ファイルが見つからない・開けないときに次の再生可能な曲へ自動で進みます';

  @override
  String playerSkippedUnplayableTrack(Object title) {
    return '再生できない曲をスキップしました：$title';
  }

  @override
  String get playerSkippedUnplayableTrackGeneric => '再生できない曲をスキップしました';

  @override
  String get eqCategoryStyles => 'サウンドスタイル';

  @override
  String get eqCategoryHeadphones => 'ヘッドホン';

  @override
  String get eqPresetFlat => 'フラット';

  @override
  String get eqPresetPop => 'ポップ';

  @override
  String get eqPresetRock => 'ロック';

  @override
  String get eqPresetJazz => 'ジャズ';

  @override
  String get eqPresetElectronic => 'エレクトロニック';

  @override
  String get eqPresetVocal => 'ボーカル';

  @override
  String get eqPresetBassBoost => '低音強調';

  @override
  String get eqPresetClassical => 'クラシック';

  @override
  String get eqPresetAcoustic => 'アコースティック';

  @override
  String get eqPresetLateNight => 'ナイト';

  @override
  String get eqStylePopDesc => '豊かな中低域とクリアなボーカル、現代ポップス向け';

  @override
  String get eqStyleRockDesc => '迫力あるドラムと前に出るギター、すっきりした中域';

  @override
  String get eqStyleJazzDesc => '温かみのあるベースと滑らかな金管、楽器の分離感を重視';

  @override
  String get eqStyleElectronicDesc => '深いサブベースと煌びやかなシンセ倍音、ダンス・EDM向け';

  @override
  String get eqStyleVocalDesc => 'ボーカルの明瞭さを際立たせ、低域の籠りと歯擦音を抑えます';

  @override
  String get eqStyleBassBoostDesc => '力強い低音とサブベースを増強しつつ中域の明瞭さを維持';

  @override
  String get eqStyleClassicalDesc => '広い音場と自然な弦の空気感、ダイナミクスを活かします';

  @override
  String get eqStyleAcousticDesc => '温かな胴鳴りと自然な弦の響き、フォークやアコースティック向け';

  @override
  String get eqStyleLateNightDesc => '小音量向けの等ラウドネス補正と耳当たりを抑えた柔らかな中高域';

  @override
  String get librarySortReleaseYear => 'リリース年';

  @override
  String get librarySortFileModified => 'ファイル更新日時';

  @override
  String get historyRemoveFromHistory => '再生履歴から削除';

  @override
  String get historyRemovedTrack => '再生履歴から削除しました';

  @override
  String get historyClearAll => '履歴をすべて消去';

  @override
  String get historyClearAllConfirm =>
      '再生履歴をすべて消去しますか？お気に入り・評価・プレイリストには影響しません。';

  @override
  String get historyCleared => '再生履歴を消去しました';

  @override
  String get settingsListDensity => 'リストの密度';

  @override
  String get settingsListDensityHint => '文字サイズを縮小せずに曲リストやキューの行間を調整します';

  @override
  String get settingsListDensityComfortable => '標準';

  @override
  String get settingsListDensityCompact => 'コンパクト';

  @override
  String get localFileShowInExplorer => 'エクスプローラーで表示';

  @override
  String get localFileRevealInFinder => 'Finder で表示';

  @override
  String get localFileShowInFileManager => 'ファイルマネージャーで表示';

  @override
  String get localFileShowFolderInExplorer => 'エクスプローラーでフォルダを表示';

  @override
  String get localFileRevealFolderInFinder => 'Finder でフォルダを表示';

  @override
  String get localFileShowFolderInFileManager => 'ファイルマネージャーでフォルダを表示';

  @override
  String get localFileLocateInLibraryFolder => 'ライブラリフォルダで表示';

  @override
  String get localFileDeleteFromDisk => 'ディスクからファイルを削除…';

  @override
  String get localFileBatchDelete => 'ローカルファイルを削除…';

  @override
  String get localFileMissingOnDisk => 'ディスク上にファイルが見つかりません';

  @override
  String get localFileRevealFailed => 'ファイルマネージャーを開けませんでした';

  @override
  String get localFileFolderNotFound => 'ライブラリ内でこの曲のフォルダが見つかりません';

  @override
  String get localFileNotLocal => 'ディスクから削除できるのはローカルファイルのみです';

  @override
  String get localFileDeleteBlockedTitle => 'このファイルは削除できません';

  @override
  String get localFileDeleteBlockedCue =>
      'この曲は CUE ディスクイメージに含まれています。削除するとアルバム全体と他の曲に影響します。';

  @override
  String localFileDeleteBlockedShared(int count) {
    return 'この音声ファイルは $count 件の曲で共有されているため、削除できません。';
  }

  @override
  String get localFileDeleteBlockedGeneric => '現在このファイルを安全に削除できません。';

  @override
  String get localFileDeleteTitle => 'ローカルファイルを削除しますか？';

  @override
  String localFileDeleteOtherSourcesNote(int count) {
    return 'このローカルコピーのみが削除されます。ライブラリ内に他に $count 件のソースが残ります。';
  }

  @override
  String get localFileDeleteNowPlayingNote => 'この曲は現在再生中です。削除すると次の曲へ進むか停止します。';

  @override
  String get localFileMoveToTrash => 'ゴミ箱に移動';

  @override
  String get localFileMoveToRecycleBin => 'ごみ箱に移動';

  @override
  String get localFileTrashHint => 'あとでシステムのゴミ箱から復元できます。';

  @override
  String get localFileRecycleBinHint => 'あとでごみ箱から復元できます。';

  @override
  String get localFilePermanentDeleteWarning =>
      'この操作はディスクからファイルを完全に削除し、元に戻せません。';

  @override
  String get localFileConfirmTrash => 'ゴミ箱に移動';

  @override
  String get localFileConfirmRecycleBin => 'ごみ箱に移動';

  @override
  String get localFileConfirmDeletePermanently => '完全に削除';

  @override
  String localFileTrashed(String title) {
    return '「$title」をゴミ箱に移動しました';
  }

  @override
  String localFileRecycled(String title) {
    return '「$title」をごみ箱に移動しました';
  }

  @override
  String localFileDeleted(String title) {
    return '「$title」をディスクから削除しました';
  }

  @override
  String localFileDeleteFailed(String error) {
    return 'ファイルの削除に失敗しました: $error';
  }

  @override
  String localFileInspectFailed(String error) {
    return 'ローカルファイル情報を取得できませんでした: $error';
  }

  @override
  String get localFileBatchDeleteTitle => 'ローカルファイルを削除しますか？';

  @override
  String localFileBatchDeleteSummary(int count, String size) {
    return '$count 件のローカルファイル（$size）を削除します。';
  }

  @override
  String localFileBatchDeleteSkipped(int count) {
    return '$count 件をスキップします（CUE、共有ファイル、リモート、または見つからないファイル）。';
  }

  @override
  String get localFileBatchDeleteNone => '選択項目に安全に削除できるローカルファイルがありません。';

  @override
  String get localFileBatchDeleting => 'ローカルファイルを削除中…';

  @override
  String localFileBatchTrashedResult(int deleted, int skipped) {
    return '$deleted 件をゴミ箱に移動し、$skipped 件をスキップしました。';
  }

  @override
  String localFileBatchRecycledResult(int deleted, int skipped) {
    return '$deleted 件をごみ箱に移動し、$skipped 件をスキップしました。';
  }

  @override
  String localFileBatchDeletedResult(int deleted, int skipped) {
    return '$deleted 件をディスクから完全に削除し、$skipped 件をスキップしました。';
  }

  @override
  String get localFileRescanSource => 'ソースを再スキャン';

  @override
  String localFileRescanStarted(String name) {
    return '「$name」の再スキャンを開始しました';
  }

  @override
  String localFileRescanFailed(String error) {
    return 'ソースの再スキャンに失敗しました: $error';
  }

  @override
  String get cmdPaletteShowCurrentTrackInFileManager => '現在の曲をファイルマネージャーで表示';

  @override
  String get cmdPaletteLocateCurrentTrackInFolder => '現在の曲をライブラリフォルダで表示';

  @override
  String get settingsFontScale => '文字サイズ';

  @override
  String get settingsFontScaleHint => 'システム設定に対してアプリ全体の文字を 70%〜200% に拡大・縮小します';

  @override
  String get settingsFontScaleReset => '100% に戻す';

  @override
  String get settingsFontScalePreviewTitle => '海面に映る月光';

  @override
  String get settingsFontScalePreviewSubtitle => 'Lekis · 夜航セレクション';

  @override
  String get sourcesSyncTooltip =>
      'お気に入り・プレイリスト・再生履歴をデバイス間で同期（音楽ファイルの更新は「再スキャン」を使用）';

  @override
  String get sourcesNotFound => 'このソースは利用できません';

  @override
  String syncReportReadOnlyPulled(int pulled, int applied) {
    return '読み取り専用共有（送信スキップ）：受信 $pulled 件 · 適用 $applied 件';
  }

  @override
  String syncReportReadOnlyPulledPending(int pulled, int applied, int pending) {
    return '読み取り専用共有（送信スキップ・未送信 $pending 件）：受信 $pulled 件 · 適用 $applied 件';
  }

  @override
  String syncReportReadOnlyNoRemoteLogs(int pending) {
    return '読み取り専用共有：送信スキップ（未送信 $pending 件）・他デバイスの同期ログが見つかりません';
  }

  @override
  String get syncReportReadOnlyNoRemoteLogsClean =>
      '読み取り専用共有：送信スキップ・他デバイスの同期ログが見つかりません';

  @override
  String syncReportReadOnlyUpToDate(int pending) {
    return '読み取り専用共有：送信スキップ（未送信 $pending 件）・最新です';
  }

  @override
  String get syncReportReadOnlyUpToDateClean => '読み取り専用共有：送信スキップ・最新です';

  @override
  String get syncReportNoRemoteLogs =>
      'この共有に他デバイスの同期ログがありません（音楽ファイルの更新は「再スキャン」を使用してください）';

  @override
  String get syncReportUpToDate => '最新です（新しい変更はありません）';

  @override
  String get queueStashSectionTitle => '保存済みキュー';

  @override
  String get queueStashSheetTitle => 'キューセッション';

  @override
  String get queueStashManage => '管理';

  @override
  String get queueStashSaveCurrent => '現在のキューを保存';

  @override
  String get queueStashSaveAction => '保存';

  @override
  String queueStashUpdateActive(String name) {
    return '「$name」を更新';
  }

  @override
  String get queueStashSaveAsNew => '新しいコピーとして保存';

  @override
  String get queueStashNewEmptyQueue => '新しい空のキュー';

  @override
  String get queueStashNewQueueConfirmBody =>
      '現在のキューは未保存です。先に保存するか、そのままクリアして新しいキューを開始できます。';

  @override
  String get queueStashSaveAndStartNew => '保存して新規作成';

  @override
  String get queueStashDiscardAndStartNew => '保存せず開始';

  @override
  String queueStashUnsavedCount(int count) {
    return '未保存のキュー · $count 件保存済み';
  }

  @override
  String get queueStashUnsaved => '未保存のキュー';

  @override
  String get queueStashActiveBadge => '使用中';

  @override
  String get queueStashResume => '再開';

  @override
  String get queueStashLoadPaused => '一時停止で読み込む';

  @override
  String get queueStashOverwriteWithCurrent => '現在のキューで上書き';

  @override
  String get queueStashOverwriteConfirmTitle => 'セッションを上書きしますか？';

  @override
  String queueStashOverwriteConfirmBody(String name) {
    return '「$name」を現在のキューと再生位置で置き換えますか？';
  }

  @override
  String get queueStashRename => '名前を変更';

  @override
  String get queueStashRenameTitle => 'キューセッションの名前を変更';

  @override
  String get queueStashDeleteConfirmTitle => 'キューセッションを削除しますか？';

  @override
  String queueStashDeleteConfirmBody(String name) {
    return '「$name」を削除しますか？ライブラリの曲や現在の再生には影響しません。';
  }

  @override
  String get queueStashNameLabel => 'セッション名';

  @override
  String get queueStashNameEmpty => '名前を入力してください';

  @override
  String get queueStashEmptyTitle => '保存済みのキューセッションはありません';

  @override
  String get queueStashEmptyDetail =>
      '現在のキューを保存すると、曲順・シャッフル/リピート状態・再生位置を記憶し、ワンタップで再開できます。';

  @override
  String queueStashSwitched(String name) {
    return '「$name」に切り替えました';
  }

  @override
  String queueStashLoadedPaused(String name) {
    return '「$name」を一時停止で読み込みました';
  }

  @override
  String queueStashDroppedMissing(int count) {
    return '利用できない $count 曲をスキップ';
  }

  @override
  String get queueStashSavePrevious => '前のキューを保存';

  @override
  String get queueStashPreviousDefaultName => '前のキュー';

  @override
  String get queueStashDefaultPrefix => 'キュー';

  @override
  String queueStashSaved(String name) {
    return 'キューセッション「$name」を保存しました';
  }

  @override
  String queueStashUpdated(String name) {
    return 'キューセッション「$name」を更新しました';
  }

  @override
  String queueStashSavedPrevious(String name) {
    return '前のキューを「$name」として保存しました';
  }

  @override
  String get queueStashStartedNew => '新しい空のキューを開始しました';

  @override
  String queueStashSavedAndStartedNew(String name) {
    return '「$name」を保存して新しいキューを開始しました';
  }

  @override
  String queueStashDeleted(String name) {
    return 'キューセッション「$name」を削除しました';
  }

  @override
  String queueStashRenamed(String name) {
    return '「$name」に名前を変更しました';
  }

  @override
  String queueStashActionFailed(String error) {
    return 'キューセッション操作に失敗しました：$error';
  }

  @override
  String get queueStashBarTooltip => 'キューセッションを切り替え・管理';

  @override
  String get queueStashQuickSaveTooltip => '現在のキューを保存';

  @override
  String get queueStashMoreActions => 'セッション操作';

  @override
  String get queueStashCurrentQueueEmpty => '現在のキューは空です';

  @override
  String get queueStashUnsupportedTracks =>
      '一時ファイルや外部キャストの曲はキューセッションとして保存できません';

  @override
  String get queueStashErrNotFound => 'キューセッションが見つかりません';

  @override
  String get queueStashErrNoPreviousQueue => '保存できる前の未保存キューがありません';

  @override
  String get queueStashErrAllTracksRemoved =>
      'このキューセッションの曲はすべてライブラリから削除されたため復元できません';

  @override
  String get queueStashErrSpatialMemberActive =>
      'キューを切り替える前に空間オーディオグループから退出してください';

  @override
  String queueStashErrLimitReached(int limit) {
    return '保存済みキューセッションの上限（$limit 件）に達しました。古いセッションを削除してください';
  }

  @override
  String queueStashErrNameTooLong(int max) {
    return 'セッション名は $max 文字以内で入力してください';
  }

  @override
  String get sourcesAuthApiKey => 'API キー';

  @override
  String get sourcesAuthUsernamePassword => 'ユーザー名とパスワード';

  @override
  String get sourcesPasswordLoginNotice =>
      '一度だけサインインしてアクセストークンを取得します。パスワードは保存されません。';
}
