import 'package:test/test.dart';
import 'package:version_checker_protocol/version_checker_protocol.dart';

Set<String> _placeholders(String template) => {
  for (final m in MessageCatalog.placeholder.allMatches(template)) m[1]!,
};

void main() {
  test('英語と日本語の表は同じキーを持つ', () {
    expect(MessageCatalog.ja.keys.toSet(), MessageCatalog.en.keys.toSet());
  });

  test('英語と日本語のテンプレートは同じ引数を使う', () {
    for (final key in MessageCatalog.en.keys) {
      expect(
        _placeholders(MessageCatalog.ja.lookup(key)!),
        _placeholders(MessageCatalog.en.lookup(key)!),
        reason: key,
      );
    }
  });

  test('Messages で作った文は英語の表で訳したものと同じ', () {
    final samples = [
      Messages.sourceNotInstalled('apt'),
      Messages.commandTimeout('brew outdated', 60),
      Messages.commandNotRunnable('npm', 'No such file'),
      Messages.commandFailed('pip list', 1, 'boom'),
      Messages.unexpected('StateError'),
      Messages.vulnCheckFailed('HTTP 503'),
      Messages.eolCycle('20'),
      Messages.supportUntil('2026-04-30'),
      Messages.newestCycle('24.1.0'),
      Messages.cycleNotFound,
      Messages.eolUnreachable,
      Messages.notOnCratesIo,
      Messages.cratesUnreachable,
      Messages.flatpakRuntime,
      Messages.updateCheckFailed,
      Messages.newBuildAvailable,
      Messages.sourcePackage('curl'),
      Messages.cask,
      Messages.invalidToken,
      Messages.sourceNotFound('x'),
      Messages.notFound,
      Messages.internalError('oops'),
      Messages.invalidEnrollToken,
      Messages.badRequest(r'$.host: missing'),
      Messages.deviceMismatch,
      Messages.rateLimited(60),
      Messages.serverBusy(30),
      Messages.payloadTooLarge,
      Messages.loginFailed,
      Messages.loginRequired,
      Messages.forbidden,
      Messages.emailTaken,
      Messages.lastOwner,
    ];
    // ソース以外のコードがすべて試されていること（足し忘れを見つける）。
    expect(
      samples.map((m) => m.code).toSet(),
      MessageCatalog.en.keys.where((k) => !k.startsWith('source.')).toSet(),
    );
    for (final m in samples) {
      expect(MessageCatalog.en.render(m), m.text, reason: m.code);
      expect(MessageCatalog.ja.render(m), isNot(contains('{')), reason: m.code);
    }
  });

  test('日本語に訳す', () {
    expect(
      MessageCatalog.ja.render(Messages.commandFailed('pip list', 1, 'boom')),
      'pip list が失敗しました（終了コード 1）\nboom',
    );
    expect(
      MessageCatalog.ja.renderAll([
        Messages.eolCycle('20'),
        Messages.supportUntil('2026-04-30'),
      ]),
      'v20 系 / サポート期限 2026-04-30',
    );
    expect(MessageCatalog.ja.sourceLabel('runtimes'), '開発ツール本体');
  });

  test('知らない code・足りない引数・raw は予備の文を出す', () {
    const unknown = Message('somethingNew', text: 'Something new happened');
    expect(MessageCatalog.ja.render(unknown), 'Something new happened');
    const missing = Message('eolCycle', text: 'v? series');
    expect(MessageCatalog.ja.render(missing), 'v? series');
    expect(MessageCatalog.ja.render(const Message.raw('flathub')), 'flathub');
    expect(MessageCatalog.ja.sourceLabel('newSource', fallback: 'New'), 'New');
    expect(MessageCatalog.ja.sourceLabel('newSource'), 'newSource');
  });

  test('言語の選び方', () {
    expect(MessageCatalog.forLocale('ja_JP.UTF-8'), MessageCatalog.ja);
    expect(MessageCatalog.forLocale('ja-JP'), MessageCatalog.ja);
    expect(MessageCatalog.forLocale('en_US.UTF-8'), MessageCatalog.en);
    expect(MessageCatalog.forLocale(null), MessageCatalog.en);
  });
}
