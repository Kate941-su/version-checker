import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:version_checker_cli/version_checker_cli.dart';
import 'package:version_checker_core/version_checker_core.dart';

/// 呼ばれた回数を数える偽のバックエンド。
class FakeBackend implements VersionBackend {
  int checks = 0;

  @override
  Future<HostInfo> host() async =>
      const HostInfo(hostname: 'box', os: HostOs.linux, osVersion: 'test');

  @override
  Future<List<SourceInfo>> listSources() async => const [
    SourceInfo(id: 'apt', label: 'apt', description: 'd', available: true),
    SourceInfo(id: 'snap', label: 'Snap', description: 'd', available: false),
    SourceInfo(
      id: 'broken',
      label: 'Broken',
      description: 'd',
      available: true,
    ),
  ];

  @override
  Future<SourceReport> check(String id, {bool refresh = true}) async {
    checks++;
    final info = (await listSources()).firstWhere((s) => s.id == id);
    if (id == 'broken') {
      return SourceReport(
        source: info,
        checkedAt: DateTime.utc(2026),
        elapsed: Duration.zero,
        error: Messages.commandFailed('broken --list', 1, 'こわれています'),
      );
    }
    return SourceReport(
      source: info,
      checkedAt: DateTime.utc(2026),
      elapsed: const Duration(milliseconds: 5),
      packages: const [
        PackageInfo(
          name: 'curl',
          installed: '7.0',
          latest: '8.0',
          outdated: true,
          upgradeCommand: 'sudo apt install --only-upgrade curl',
        ),
        PackageInfo(
          name: 'bash',
          installed: '5.1',
          latest: '5.1',
          outdated: false,
          vulns: [
            Vulnerability(id: 'V-1', severity: Severity.critical),
            Vulnerability(id: 'V-2', severity: Severity.high, fixed: '5.2'),
          ],
        ),
        PackageInfo(name: 'my "app"', installed: '1.0'),
      ],
    );
  }
}

void main() {
  group('CLI', () {
    Future<(int, String, String)> run(List<String> args) async {
      final out = StringBuffer(), err = StringBuffer();
      final code = await runCli(
        args,
        out: out,
        err: err,
        localBackend: (_) async => FakeBackend(),
      );
      return (code, out.toString(), err.toString());
    }

    test('コマンドを省くと check（表）', () async {
      final (code, out, err) = await run([]);
      expect(code, 0);
      expect(out, contains('SOURCE'));
      expect(out, matches(RegExp(r'apt\s+curl\s+7\.0\s+8\.0\s+outdated')));
      expect(out, contains('失敗したソース broken'));
      // エラーはコードで受け取り、日本語に訳して出す。
      expect(err, contains('broken --list が失敗しました（終了コード 1）'));
      expect(err, contains('こわれています'));
    });

    test('JSON と絞り込み', () async {
      final (code, out, _) = await run([
        'check',
        '-f',
        'json',
        '--filter',
        'attention',
        '-s',
        'apt',
      ]);
      expect(code, 0);
      final j = jsonDecode(out) as Map<String, dynamic>;
      final pkgs = (j['sources'] as List).single['packages'] as List;
      expect(pkgs.map((p) => p['name']), ['curl', 'bash'], reason: '脆弱性ありも要対応');
      expect(pkgs.first['upgradeCommand'], contains('curl'));
    });

    test('CSV は引用符を逃がす', () async {
      final (_, out, _) = await run(['check', '-f', 'csv', '-s', 'apt']);
      expect(out, contains('apt,"my ""app""",,1.0,,unknown,'));
    });

    test('--exit-code', () async {
      expect((await run(['check', '--exit-code'])).$1, 1);
      expect(
        (await run([
          'check',
          '--exit-code',
          '--filter',
          'attention',
          '-s',
          'broken',
        ])).$1,
        0,
      );
    });

    test('使い方の誤りは 2', () async {
      expect((await run(['check', '-s', 'nope'])).$1, 2);
      expect((await run(['check', '--format', 'xml'])).$1, 2);
      expect((await run(['check', '--server', 'not a url'])).$1, 2);
    });

    test('sources', () async {
      final (code, out, _) = await run(['sources']);
      expect(code, 0);
      expect(out, contains('snap'));
      expect(out, contains('いいえ'));
      final (_, json, _) = await run(['sources', '--json']);
      expect((jsonDecode(json) as List).length, 3);
    });

    test('脆弱性: 絞り込み・表・CSV', () async {
      final (_, table, _) = await run([
        'check',
        '--filter',
        'vuln',
        '-s',
        'apt',
      ]);
      expect(
        table,
        matches(RegExp(r'apt\s+bash\s+5\.1\s+5\.1\s+ok\s+2 CRITICAL!')),
      );
      expect(table, isNot(contains('curl')));
      expect(table, contains('vulnerable 1'));
      final (_, csv, _) = await run(['check', '-f', 'csv', '-s', 'apt']);
      expect(csv, contains('apt,bash,,5.1,5.1,ok,,2,critical,V-1 V-2'));
      final (_, json, _) = await run([
        'check',
        '-f',
        'json',
        '--filter',
        'vuln',
      ]);
      final pkgs =
          ((jsonDecode(json) as Map)['sources'] as List).first['packages']
              as List;
      expect(pkgs.single['vulns'][0]['id'], 'V-1');
    });

    test('--server のときの --vulns は使わない', () async {
      final (_, _, err) = await run([
        'check',
        '--vulns',
        'api',
        '--server',
        'http://127.0.0.1:9',
      ]);
      expect(err, contains('--vulns を使いません'));
    });

    test('parseInterval', () {
      expect(parseInterval('30m'), const Duration(minutes: 30));
      expect(parseInterval('1d'), const Duration(days: 1));
      expect(parseInterval('0'), isNull);
    });
  });

  group('サーバー', () {
    late FakeBackend backend;
    late ReportServer server;
    late Uri base;

    setUp(() async {
      backend = FakeBackend();
      server = ReportServer(backend, token: 'secret');
      final http = await server.start(InternetAddress.loopbackIPv4, 0);
      base = Uri.parse('http://127.0.0.1:${http.port}/');
    });
    tearDown(() => server.close());

    test('クライアントで読める・ためた結果を使う', () async {
      final client = VersionCheckerClient(base, token: 'secret');
      expect((await client.host()).hostname, 'box');
      expect((await client.listSources()).map((s) => s.id), [
        'apt',
        'snap',
        'broken',
      ]);
      final report = await checkAll(client, refresh: false);
      expect(report.sources.map((s) => s.source.id), ['apt', 'broken']);
      expect(
        report.sources.first.packages.first.status,
        PackageStatus.outdated,
      );
      final before = backend.checks;
      await client.check('apt', refresh: false);
      expect(backend.checks, before, reason: 'ためた結果を返す');
      await client.check('apt');
      expect(backend.checks, before + 1, reason: 'refresh なら調べ直す');
    });

    test('トークンが違えば 401・healthz はトークン不要', () async {
      final bad = VersionCheckerClient(base, token: 'wrong');
      expect(
        bad.listSources(),
        throwsA(
          isA<VersionClientException>().having(
            (e) => e.message,
            'message',
            allOf(contains('401'), contains('トークンが違います')),
          ),
        ),
      );
      final http = HttpClient();
      addTearDown(http.close);
      final res = await (await http.getUrl(base.resolve('healthz'))).close();
      expect(res.statusCode, 200);
    });

    test('無いソースは 404', () async {
      final client = VersionCheckerClient(base, token: 'secret');
      expect(
        client.check('nope', refresh: false),
        throwsA(isA<VersionClientException>()),
      );
    });

    test('/metrics', () async {
      final http = HttpClient();
      addTearDown(http.close);
      final req = await http.getUrl(base.resolve('metrics'));
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer secret');
      final body = await (await req.close()).transform(utf8.decoder).join();
      expect(
        body,
        contains(
          'version_checker_is_latest_version{host="box",source="apt",name="curl",'
          'installed_version="7.0",latest_version="8.0"} 0',
        ),
      );
      expect(
        body,
        contains('name="bash",installed_version="5.1",latest_version="5.1"} 1'),
      );
      expect(body, isNot(contains('my \\"app\\"')), reason: '最新版不明は出さない');
      expect(
        body,
        contains('version_checker_source_up{host="box",source="broken"} 0'),
      );
      expect(
        body,
        contains(
          'version_checker_vulnerabilities{host="box",source="apt",name="bash",'
          'installed_version="5.1",severity="critical"} 1',
        ),
      );
    });
  });
}
