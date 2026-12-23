import 'message.dart';

/// [Message] の code を、ある言語の文に訳す表。
///
/// テンプレートの `{name}` は [Message.params] の値で置き換える。ソースの名前と説明も
/// `source.<id>.label` / `source.<id>.description` として持つ（新しいソースを足したら
/// ここにも足す。core のテストが抜けを見つける）。
class MessageCatalog {
  const MessageCatalog._(this.locale, this._table);

  static const en = MessageCatalog._('en', _en);
  static const ja = MessageCatalog._('ja', _ja);

  static const all = [en, ja];

  /// `ja`・`ja_JP.UTF-8`・`ja-JP` などは日本語、それ以外は英語。
  static MessageCatalog forLocale(String? locale) =>
      (locale ?? '').toLowerCase().startsWith('ja') ? ja : en;

  final String locale;
  final Map<String, String> _table;

  Iterable<String> get keys => _table.keys;

  String? lookup(String key) => _table[key];

  /// 表にあれば訳し、無ければ（または引数が足りなければ）[Message.text]。
  String render(Message m) {
    if (m.isRaw) return m.text;
    final template = _table[m.code];
    if (template == null) return m.text;
    return fill(template, m.params) ?? m.text;
  }

  String renderAll(Iterable<Message> messages, {String separator = ' / '}) =>
      messages.map(render).join(separator);

  String sourceLabel(String id, {String? fallback}) =>
      _table['source.$id.label'] ?? fallback ?? id;

  String sourceDescription(String id, {String? fallback}) =>
      _table['source.$id.description'] ?? fallback ?? '';

  /// テンプレートに引数を埋める。足りない引数があれば null。
  static String? fill(String template, Map<String, String> params) {
    var missing = false;
    final out = template.replaceAllMapped(placeholder, (m) {
      final v = params[m[1]];
      if (v == null) missing = true;
      return v ?? '';
    });
    return missing ? null : out;
  }

  static final placeholder = RegExp(r'\{(\w+)\}');
}

/// [Message] を作る関数。[Message.text] は英語の文言表から作る。
abstract final class Messages {
  static Message _m(String code, [Map<String, String> params = const {}]) =>
      Message(
        code,
        params: params,
        text: MessageCatalog.fill(_en[code]!, params)!,
      );

  // ソースを調べた結果
  static Message sourceNotInstalled(String source) =>
      _m('sourceNotInstalled', {'source': source});
  static Message commandTimeout(String command, int seconds) =>
      _m('commandTimeout', {'command': command, 'seconds': '$seconds'});
  static Message commandNotRunnable(String command, String detail) =>
      _m('commandNotRunnable', {'command': command, 'detail': detail});
  static Message commandFailed(String command, int exitCode, String detail) =>
      _m('commandFailed', {
        'command': command,
        'exitCode': '$exitCode',
        'detail': detail,
      });
  static Message unexpected(String detail) =>
      _m('unexpected', {'detail': detail});
  static Message vulnCheckFailed(String detail) =>
      _m('vulnCheckFailed', {'detail': detail});

  // パッケージの補足
  static Message eolCycle(String cycle) => _m('eolCycle', {'cycle': cycle});
  static Message supportUntil(String date) =>
      _m('supportUntil', {'date': date});
  static Message newestCycle(String version) =>
      _m('newestCycle', {'version': version});
  static final cycleNotFound = _m('cycleNotFound');
  static final eolUnreachable = _m('eolUnreachable');
  static final notOnCratesIo = _m('notOnCratesIo');
  static final cratesUnreachable = _m('cratesUnreachable');
  static final flatpakRuntime = _m('flatpakRuntime');
  static final updateCheckFailed = _m('updateCheckFailed');
  static final newBuildAvailable = _m('newBuildAvailable');
  static Message sourcePackage(String name) =>
      _m('sourcePackage', {'name': name});
  static final cask = _m('cask');

  // サーバーの API のエラー
  static final invalidToken = _m('invalidToken');
  static Message sourceNotFound(String id) => _m('sourceNotFound', {'id': id});
  static final notFound = _m('notFound');
  static Message internalError(String detail) =>
      _m('internalError', {'detail': detail});

  // admin の API のエラー
  static final invalidEnrollToken = _m('invalidEnrollToken');
  static Message badRequest(String detail) =>
      _m('badRequest', {'detail': detail});
  static final deviceMismatch = _m('deviceMismatch');
  static Message rateLimited(int seconds) =>
      _m('rateLimited', {'seconds': '$seconds'});
  static Message serverBusy(int seconds) =>
      _m('serverBusy', {'seconds': '$seconds'});
  static final payloadTooLarge = _m('payloadTooLarge');
  static final loginFailed = _m('loginFailed');
  static final loginRequired = _m('loginRequired');
  static final forbidden = _m('forbidden');
  static final emailTaken = _m('emailTaken');
  static final lastOwner = _m('lastOwner');
}

const _en = <String, String>{
  'sourceNotInstalled': '{source} is not installed on this computer',
  'commandTimeout': '{command} did not finish within {seconds} seconds',
  'commandNotRunnable': 'Could not run {command}: {detail}',
  'commandFailed': '{command} failed (exit code {exitCode})\n{detail}',
  'unexpected': '{detail}',
  'vulnCheckFailed': 'Could not check vulnerabilities: {detail}',
  'eolCycle': 'v{cycle} series',
  'supportUntil': 'supported until {date}',
  'newestCycle': 'newest series is {version}',
  'cycleNotFound': 'release series not found',
  'eolUnreachable': 'could not reach endoflife.date',
  'notOnCratesIo': 'not found on crates.io',
  'cratesUnreachable': 'could not reach crates.io',
  'flatpakRuntime': 'runtime',
  'updateCheckFailed': 'could not check for updates',
  'newBuildAvailable': 'a newer build is available',
  'sourcePackage': 'source package: {name}',
  'cask': 'cask',
  'invalidToken': 'Invalid token',
  'sourceNotFound': 'No such source: {id}',
  'notFound': 'Not found',
  'internalError': '{detail}',
  'invalidEnrollToken': 'Invalid, revoked or expired enrollment token',
  'badRequest': 'Bad request: {detail}',
  'deviceMismatch': 'deviceId does not match the device token',
  'rateLimited': 'Too many requests; retry after {seconds} seconds',
  'serverBusy': 'The server is busy; retry after {seconds} seconds',
  'payloadTooLarge': 'The request is too large',
  'loginFailed': 'Wrong email address or password',
  'loginRequired': 'Please sign in',
  'forbidden': 'You do not have permission to do this',
  'emailTaken': 'This email address is already in use',
  'lastOwner': 'The last owner cannot be removed or demoted',
  'source.runtimes.label': 'Developer tools',
  'source.runtimes.description': 'Git, Node.js, Python and other tools; latest versions and support dates from endoflife.date',
  'source.homebrew.label': 'Homebrew',
  'source.homebrew.description': 'Formulae and casks installed with brew',
  'source.apt.label': 'apt',
  'source.apt.description':
      'Packages installed with dpkg (latest versions from the last apt update)',
  'source.dnf.label': 'dnf',
  'source.dnf.description': 'Packages installed with rpm',
  'source.pacman.label': 'pacman',
  'source.pacman.description':
      'Packages installed with pacman (latest versions from the last sync)',
  'source.flatpak.label': 'Flatpak',
  'source.flatpak.description':
      'Flatpak apps and runtimes (latest versions from each remote)',
  'source.snap.label': 'Snap',
  'source.snap.description':
      'Packages installed with snap (latest versions from the tracked channel)',
  'source.winget.label': 'winget',
  'source.winget.description':
      'Apps listed in "Apps & features" that winget knows about',
  'source.scoop.label': 'Scoop',
  'source.scoop.description': 'Apps installed with scoop',
  'source.choco.label': 'Chocolatey',
  'source.choco.description': 'Packages installed with choco',
  'source.npm.label': 'npm (global)',
  'source.npm.description': 'Packages installed with npm install -g',
  'source.pip.label': 'pip',
  'source.pip.description': 'Packages installed in the first Python on PATH',
  'source.gem.label': 'RubyGems',
  'source.gem.description': 'Packages installed with gem',
  'source.cargo.label': 'cargo',
  'source.cargo.description':
      'Commands installed with cargo install (latest versions from crates.io)',
};

const _ja = <String, String>{
  'sourceNotInstalled': '{source} はこの PC に入っていません',
  'commandTimeout': '{command} が {seconds} 秒で終わりませんでした',
  'commandNotRunnable': '{command} を実行できませんでした: {detail}',
  'commandFailed': '{command} が失敗しました（終了コード {exitCode}）\n{detail}',
  'unexpected': '{detail}',
  'vulnCheckFailed': '脆弱性を調べられませんでした: {detail}',
  'eolCycle': 'v{cycle} 系',
  'supportUntil': 'サポート期限 {date}',
  'newestCycle': '最新の系列は {version}',
  'cycleNotFound': '系列が見つかりません',
  'eolUnreachable': 'endoflife.date に接続できませんでした',
  'notOnCratesIo': 'crates.io に見つかりません',
  'cratesUnreachable': 'crates.io に接続できませんでした',
  'flatpakRuntime': 'runtime',
  'updateCheckFailed': '更新を確かめられませんでした',
  'newBuildAvailable': '新しいビルドがあります',
  'sourcePackage': 'ソース: {name}',
  'cask': 'cask',
  'invalidToken': 'トークンが違います',
  'sourceNotFound': 'ソース {id} はありません',
  'notFound': '見つかりません',
  'internalError': '{detail}',
  'invalidEnrollToken': '登録トークンが違うか、取り消されたか、期限が切れています',
  'badRequest': 'リクエストの形が違います: {detail}',
  'deviceMismatch': 'deviceId が端末トークンと合いません',
  'rateLimited': '送信が多すぎます。{seconds} 秒後に送り直してください',
  'serverBusy': 'サーバーが混んでいます。{seconds} 秒後に送り直してください',
  'payloadTooLarge': 'リクエストが大きすぎます',
  'loginFailed': 'メールアドレスかパスワードが違います',
  'loginRequired': 'ログインしてください',
  'forbidden': 'この操作をする権限がありません',
  'emailTaken': 'このメールアドレスはもう使われています',
  'lastOwner': '最後の owner は消したり役割を変えたりできません',
  'source.runtimes.label': '開発ツール本体',
  'source.runtimes.description':
      'Git・Node.js・Python などの本体。最新版とサポート期限は endoflife.date から',
  'source.homebrew.label': 'Homebrew',
  'source.homebrew.description': 'brew で入れた formula と cask',
  'source.apt.label': 'apt',
  'source.apt.description': 'dpkg で入っているパッケージ（最新版は前回の apt update の情報）',
  'source.dnf.label': 'dnf',
  'source.dnf.description': 'rpm で入っているパッケージ',
  'source.pacman.label': 'pacman',
  'source.pacman.description': 'pacman で入っているパッケージ（最新版は前回の同期の情報）',
  'source.flatpak.label': 'Flatpak',
  'source.flatpak.description': 'Flatpak のアプリとランタイム（最新版は各リモート）',
  'source.snap.label': 'Snap',
  'source.snap.description': 'snap で入れたパッケージ（最新版はストアの追跡中のチャンネル）',
  'source.winget.label': 'winget',
  'source.winget.description': '「アプリと機能」に出るアプリ（winget が知っているもの）',
  'source.scoop.label': 'Scoop',
  'source.scoop.description': 'scoop で入れたアプリ',
  'source.choco.label': 'Chocolatey',
  'source.choco.description': 'choco で入れたパッケージ',
  'source.npm.label': 'npm (global)',
  'source.npm.description': 'npm install -g で入れたパッケージ',
  'source.pip.label': 'pip',
  'source.pip.description': 'PATH の先頭にある Python に入っているパッケージ',
  'source.gem.label': 'RubyGems',
  'source.gem.description': 'gem で入れたパッケージ',
  'source.cargo.label': 'cargo',
  'source.cargo.description': 'cargo install で入れたコマンド（最新版は crates.io）',
};
