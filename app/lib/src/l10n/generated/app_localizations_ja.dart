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
  String get settingsSidecarBackfillNow => '既存のアートワークと歌詞をフォルダに書き出す';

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
  String get desktopLyricsTwoLineHint => '訳詞または次の行の歌詞をあわせて表示';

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
  String get syncAddSourceHint => '先に「ソース」で共有フォルダを追加してから、ここで選択してください。';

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
      'http:// または https:// で始まる URL を入力するか、M3U / PLS プレイリストのテキストを貼り付けてください。';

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
      '公開 API がブロックされた場合、Radio Browser のミラーが自動で切り替わります。';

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
      'パッケージのルート直下、または単一の最上位フォルダ内に plugin.json が含まれている必要があります。';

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
  String get pluginEmptyHint => 'プラグインで歌詞・アートワーク・ソースなどの機能を追加できます。';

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
      'プラグインフォルダや .zip ファイルをここに配置すると、次回起動時に読み込まれます。';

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
      '同じ LAN 内の別デバイスで Lekis を開くと、ステレオやサラウンドグループを作成できます。';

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
  String get playlistM3uSubtitle => '多くのプレイヤー、カーオーディオ、NAS に対応';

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
      'アーティストやタイトル情報を保持した UTF-8 の .xspf（XML）ファイルです。他のプレイヤーへのインポートに適しています。';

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
      'メディアサーバーからプレイリストを取得し、双方向同期としてリンクします。';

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
    return '選択したサーバー上に「$name」を作成し、双方向同期としてリンクします（そのサーバーの曲のみ対象）。';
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
      'システムミキサーをバイパスし、元のサンプルレートとビット深度のまま USB DAC へ直接出力します（Android 14+ のビットパーフェクトミキサーを優先し、非対応時は USB Audio UAC1/UAC2 ダイレクトドライバを使用）。有効時はプレイヤー音量、ReplayGain、EQ、クロスフェードがバイパスされ、ギャップレス再生は利用できません。';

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
      '音量、ReplayGain、EQ、クロスフェードはバイパスされ、ギャップレス再生は利用できません。';

  @override
  String get settingsUsbMixerDefaultNote =>
      'ファイルのサンプルレートにロックされています。プレイヤー側の音量、ReplayGain、EQ、クロスフェードはバイパスされます。端末がビットパーフェクトパススルーを通知していないため、システム音量が適用される場合があります。';

  @override
  String get settingsUsbResampledNote =>
      'この曲のサンプルレートはデバイス対応一覧にないため、整数倍にロックしてリサンプリング再生しています。音量と EQ は引き続き有効です。ビットパーフェクトではありません。';

  @override
  String get settingsUsbRateLockedNote =>
      'デバイス対応のサンプルレートにロックし、通常ミキサー経由で出力しています。音量と EQ は引き続き有効です。ビットパーフェクトではありません。';

  @override
  String get settingsUsbRateLockReadyNote =>
      'この端末はビットパーフェクトミキサーを通知していませんが、再生時は DAC を曲のサンプルレートまたはその整数倍にロックします。';

  @override
  String get settingsUsbPermissionNote =>
      'ダイレクトビットパーフェクト出力を有効にするには、システムダイアログで USB アクセスを許可してください（DAC 本体のハードウェア音量を使用します。閉じてしまった場合はオン/オフを切り替えるか抜き差しして再表示できます）。許可前はレートロック通常出力にフォールバックします。';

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
  String get settingsSleepTimerHint => '指定時間後に自動で再生を一時停止します（この端末のみ有効）。';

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
  String get settingsLanguageHint => 'インターフェースの表示言語を即座に切り替えます';

  @override
  String get settingsLanguageSystem => 'システムに従う';

  @override
  String get settingsNowPlayingStyle => '再生画面スタイル';

  @override
  String get settingsNowPlayingStyleHint =>
      '再生画面のビジュアルを選択：クラシックなアートワーク、トーンアーム付き回転レコード、またはカセットテープ';

  @override
  String get settingsNowPlayingCover => 'ジャケット';

  @override
  String get settingsNowPlayingVinyl => 'レコード';

  @override
  String get settingsNowPlayingCassette => 'カセット';

  @override
  String get settingsTabBarStyle => '表示スタイル';

  @override
  String get settingsTabBarStyleHint =>
      'リキッドグラスはフローティング要素に透き通るハイライトとスプリングモーションを加えます。フラットはすっきり軽快です。';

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
      'Windows の通知領域に Lekis を表示し、再生操作やウィンドウ復元を行えます。';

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
      'cover.jpg、同名の .lrc、.lekis-meta.json（タグ上書き、歌詞オフセット、未一致キャッシュ）を曲ファイルと同じ場所に保存し、他の端末でも再利用できます。読み取り専用共有とメディアサーバーは自動的にスキップされます';

  @override
  String get settingsSidecarBackfillDone =>
      '有効 · カバー、歌詞、.lekis-meta.json が自動で曲の横に保存されます（既存項目も書き出し済み）';

  @override
  String get settingsSidecarBackfillPending =>
      '有効 · 既存の補完結果はバックグラウンドで書き出されます（オフラインの NAS は次回起動時に再試行します）';

  @override
  String get settingsSidecarBackfillNowHint =>
      '取得済みのカバー、歌詞、タグ上書きを書き込み可能なローカルおよび NAS フォルダへ書き出し、他の端末から再利用できるようにします';

  @override
  String get settingsSidecarBackfillStarted =>
      'サイドカーファイルのバックグラウンド書き出しを開始しました（読み取り専用共有は自動スキップされます）';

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
      'ZIP を保存したあと、GitHub Issue の添付欄にドラッグ＆ドロップしてください。';

  @override
  String get settingsReportProblemSaved => '診断パッケージを保存しました';

  @override
  String get settingsReportProblemSaveFailed => '診断パッケージを保存できませんでした';

  @override
  String get settingsReportProblemIssueFallback =>
      'ブラウザを開けなかったため、Issue のリンクをコピーしました';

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
  String get settingsLinkCopiedFallback => 'ブラウザを開けなかったため、リンクをクリップボードにコピーしました';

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
  String get sourcesSelectHint => '左側からソースを選択して詳細を確認するか、新しいソースを追加してください。';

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
  String get sourcesSyncNow => '今すぐ同期';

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
      '自宅の NAS、PC の共有フォルダ、または Navidrome / Jellyfin / Plex サーバー。';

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
  String get sourcesSharesHint => 'ホストと認証情報（またはゲスト）を入力し、「共有を一覧表示」をタップして選択します。';

  @override
  String get sourcesExportsHint => 'ホストを入力し、「エクスポートを一覧表示」をタップして選択します。';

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
  String get sourcesFieldUsername => 'ユーザー名';

  @override
  String get sourcesFieldPassword => 'パスワード';

  @override
  String get sourcesFieldApiKey => 'API キー';

  @override
  String get sourcesFieldApiKeyHint => 'Jellyfin ダッシュボード → API キー で作成';

  @override
  String get sourcesFieldPlexTokenHint => 'Plex Web → 情報を取得 → XML を表示 で確認できます';

  @override
  String get sourcesGuest => 'ゲストとして接続';

  @override
  String get sourcesGuestHint => '共有にログインが不要な場合はオンにしてください';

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
}
