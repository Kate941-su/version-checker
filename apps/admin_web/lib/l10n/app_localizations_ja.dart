// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Japanese (`ja`).
class AppLocalizationsJa extends AppLocalizations {
  AppLocalizationsJa([String locale = 'ja']) : super(locale);

  @override
  String get appTitle => 'Version Checker admin';

  @override
  String get signInTitle => 'Version Checker admin にログイン';

  @override
  String get email => 'メールアドレス';

  @override
  String get password => 'パスワード';

  @override
  String get signIn => 'ログイン';

  @override
  String get signOut => 'ログアウト';

  @override
  String get language => '言語';

  @override
  String get languageSystem => 'ブラウザーの設定';

  @override
  String get navDashboard => 'ダッシュボード';

  @override
  String get navDevices => '端末';

  @override
  String get navPackages => 'パッケージ検索';

  @override
  String get navSettings => '設定';

  @override
  String get retry => 'やり直す';

  @override
  String get refresh => '更新';

  @override
  String loadFailed(String error) {
    return '読み込めませんでした: $error';
  }

  @override
  String get cardDevices => '端末';

  @override
  String get cardReported24h => '24 時間以内に報告';

  @override
  String get cardStale => '報告が止まった';

  @override
  String cardStaleHint(int hours) {
    return '$hours 時間以上報告なし';
  }

  @override
  String cardNeverReported(int count) {
    return 'まだ報告なし $count 台';
  }

  @override
  String get cardWithOutdated => '更新あり';

  @override
  String get cardWithEol => 'サポート終了あり';

  @override
  String get vulnDevicesTitle => '脆弱性のある端末';

  @override
  String get topOutdatedTitle => '古い版が多いパッケージ';

  @override
  String devicesCount(int count) {
    return '$count 台';
  }

  @override
  String get osTitle => 'OS';

  @override
  String get agentTitle => 'agent の版';

  @override
  String get noData => 'まだデータがありません';

  @override
  String get noDevicesYet =>
      'まだ端末が登録されていません。設定で登録トークンを発行し、各 PC で version_checker enroll を実行してください。';

  @override
  String get searchHostname => 'ホスト名で探す';

  @override
  String get allOs => 'すべての OS';

  @override
  String get filterAll => 'すべて';

  @override
  String get filterAttention => '要対応';

  @override
  String get filterOutdated => '更新あり';

  @override
  String get filterEol => 'サポート終了';

  @override
  String get filterVuln => '脆弱性あり';

  @override
  String get filterStale => '報告が止まった';

  @override
  String get filterFailed => '調べるのに失敗';

  @override
  String get colHost => 'ホスト';

  @override
  String get colOs => 'OS';

  @override
  String get colLastReport => '最後の報告';

  @override
  String get colAgent => 'agent';

  @override
  String get colPackages => 'パッケージ';

  @override
  String get colOutdated => '更新あり';

  @override
  String get colEol => 'サポート終了';

  @override
  String get colVulns => '脆弱性';

  @override
  String get colName => '名前';

  @override
  String get colSource => 'ソース';

  @override
  String get colInstalled => '入っている版';

  @override
  String get colLatest => '最新版';

  @override
  String get colStatus => '状態';

  @override
  String get never => 'まだ無し';

  @override
  String get agentOutdatedTip => 'この admin に報告している一番新しい agent より古い版です';

  @override
  String pageOf(int page, int pages, int total) {
    return '$page / $pages ページ（全 $total 件）';
  }

  @override
  String get previous => '前へ';

  @override
  String get next => '次へ';

  @override
  String get statusUpToDate => '最新';

  @override
  String get statusOutdated => '更新あり';

  @override
  String get statusEol => 'サポート終了';

  @override
  String get statusUnknown => '不明';

  @override
  String deviceEnrolled(String date) {
    return '登録 $date';
  }

  @override
  String deviceLastReport(String time) {
    return '最後の報告 $time';
  }

  @override
  String deviceAgent(String version) {
    return 'agent $version';
  }

  @override
  String get deleteDevice => '端末を削除';

  @override
  String deleteDeviceConfirm(String host) {
    return '$host を削除しますか？ 端末トークンは使えなくなり、また送るには enroll し直す必要があります。';
  }

  @override
  String get cancel => 'キャンセル';

  @override
  String get delete => '削除';

  @override
  String get noReportYet => 'この端末はまだ報告していません。';

  @override
  String get allSources => 'すべてのソース';

  @override
  String packageCount(int count) {
    return '$count 件';
  }

  @override
  String copyUpgrade(String command) {
    return '更新コマンドをコピー: $command';
  }

  @override
  String get copied => 'コピーしました';

  @override
  String checkedAt(String time) {
    return '$time に調べた';
  }

  @override
  String vulnDialogTitle(String name, String version, int count) {
    return '$name $version の脆弱性（$count 件）';
  }

  @override
  String fixedIn(String version) {
    return '$version で直った';
  }

  @override
  String get notFixed => 'まだ直っていない';

  @override
  String get close => '閉じる';

  @override
  String get searchName => 'パッケージ名';

  @override
  String get exactMatch => '名前が完全に一致';

  @override
  String get versionCondition => '版（例: <20、>=1.2.3）';

  @override
  String get statusAny => 'すべての状態';

  @override
  String get vulnId => 'CVE / OSV の ID';

  @override
  String get search => '検索';

  @override
  String get searchHint => 'すべての端末のパッケージを、名前・版の範囲・状態・脆弱性の ID で探します。';

  @override
  String get noResults => '当てはまるものはありません';

  @override
  String get truncated => '多すぎるため先頭の一部だけを調べました。条件を絞ってください。';

  @override
  String get settingsGeneral => '全般';

  @override
  String get tenantName => '組織の名前';

  @override
  String get staleAfterHours => '報告が止まったとみなすまでの時間（時間）';

  @override
  String get retentionDays => 'レポートを残す日数';

  @override
  String get save => '保存';

  @override
  String get saved => '保存しました';

  @override
  String get invalidNumber => '整数を入れてください';

  @override
  String get enrollTokens => '登録トークン';

  @override
  String get enrollTokensHint =>
      'PC は登録のときに 1 回だけ登録トークンを使います。取り消すと新しい登録はできなくなりますが、登録済みの端末はそのまま送り続けます。';

  @override
  String get newToken => 'トークンを発行';

  @override
  String get tokenLabel => '名前（例: ノート PC）';

  @override
  String get expiresInDays => '有効な日数（空なら無期限）';

  @override
  String get issue => '発行';

  @override
  String get tokenIssuedTitle => '登録トークンを発行しました';

  @override
  String get tokenIssuedBody => '今コピーしてください。もう一度は表示しません。';

  @override
  String get enrollCommand => '各 PC で次を実行します:';

  @override
  String get copy => 'コピー';

  @override
  String get revoke => '取り消す';

  @override
  String revokeConfirm(String label) {
    return 'トークン「$label」を取り消しますか？ このトークンでは登録できなくなります。';
  }

  @override
  String get tokenRevoked => '取り消し済み';

  @override
  String get tokenExpired => '期限切れ';

  @override
  String get tokenActive => '有効';

  @override
  String tokenUsed(int count) {
    return '$count 回使われました';
  }

  @override
  String tokenCreated(String date, String who) {
    return '$date に $who が発行';
  }

  @override
  String tokenExpires(String date) {
    return '$date まで有効';
  }

  @override
  String get noTokens => 'まだ登録トークンはありません';

  @override
  String get users => '管理者';

  @override
  String get addUser => '管理者を追加';

  @override
  String get role => '役割';

  @override
  String get roleOwner => 'owner: 管理者の追加と削除を含むすべて';

  @override
  String get roleAdmin => 'admin: トークン・端末・設定';

  @override
  String get roleViewer => 'viewer: 見るだけ';

  @override
  String get passwordMin => '10 文字以上';

  @override
  String get add => '追加';

  @override
  String get removeUser => '外す';

  @override
  String removeUserConfirm(String email) {
    return '$email を管理者から外しますか？';
  }

  @override
  String get you => '自分';

  @override
  String get auditLog => '操作の記録';

  @override
  String get viewerReadOnly => '見るだけの権限です。';

  @override
  String get justNow => 'たった今';

  @override
  String minutesAgo(int n) {
    return '$n 分前';
  }

  @override
  String hoursAgo(int n) {
    return '$n 時間前';
  }

  @override
  String daysAgo(int count) {
    return '$count 日前';
  }

  @override
  String get sourceErrorsTitle => '調べられなかったソース';

  @override
  String osVersionLine(String os, String version) {
    return '$os · $version';
  }
}
