import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:version_checker_cli/version_checker_cli.dart';
import 'package:version_checker_core/version_checker_core.dart';

import 'cli_test.dart' show FakeBackend;

/// 受付 API だけを持つ偽の admin。返す状態を [next] で決める。
class FakeAdmin {
  late HttpServer server;
  final reports = <Map<String, Object?>>[];
  final enrolls = <Map<String, Object?>>[];
  final List<int> next = [];
  int? retryAfter;
  String? lastAuth;
  String? lastEncoding;

  Uri get url => Uri.parse('http://127.0.0.1:${server.port}/');

  Future<void> start() async {
    server = await HttpServer.bind('127.0.0.1', 0);
    server.listen((req) async {
      var bytes = await req.fold<List<int>>([], (a, b) => a..addAll(b));
      lastEncoding = req.headers.value('content-encoding');
      if (lastEncoding == 'gzip') bytes = gzip.decode(bytes);
      final body = jsonDecode(utf8.decode(bytes)) as Map<String, Object?>;
      final status = next.isEmpty ? null : next.removeAt(0);
      if (req.uri.path == '/api/v1/enroll') {
        enrolls.add(body);
        if (status == 401) {
          req.response.statusCode = 401;
          req.response.write(
            jsonEncode(ApiError(Messages.invalidToken).toJson()),
          );
        } else {
          req.response.write(
            jsonEncode(
              EnrollResponse(
                deviceId: body['deviceId']! as String,
                deviceToken: 'vcd_device_token',
                reportInterval: const Duration(hours: 6),
              ).toJson(),
            ),
          );
        }
      } else {
        lastAuth = req.headers.value('authorization');
        reports.add(body);
        req.response.statusCode = status ?? 202;
        if (status == 503) {
          req.response.headers.set('retry-after', '${retryAfter ?? 60}');
          req.response.write(
            jsonEncode(
              ApiError(Messages.serverBusy(retryAfter ?? 60)).toJson(),
            ),
          );
        } else if (status == 401) {
          req.response.write(
            jsonEncode(ApiError(Messages.invalidToken).toJson()),
          );
        } else {
          req.response.write('{"accepted":true}');
        }
      }
      await req.response.close();
    });
  }

  Future<void> stop() => server.close(force: true);
}

void main() {
  late Directory dir;
  late FakeAdmin admin;
  late DateTime now;
  late List<List<String>> commands;

  AgentEnvironment env({String os = 'linux', String? exe}) => AgentEnvironment(
    configDir: '${dir.path}/config',
    home: '${dir.path}/home',
    os: os,
    uid: 501,
    executable: exe ?? '/usr/local/bin/version_checker',
    environment: const {},
    now: () => now,
    sleep: (_) async {},
    run: (cmd, args) async {
      commands.add([cmd, ...args]);
      if (cmd == 'chmod') return Process.run(cmd, args);
      return ProcessResult(0, 0, '', '');
    },
  );

  Future<(int, String, String)> run(
    List<String> args, {
    AgentEnvironment? e,
  }) async {
    final out = StringBuffer(), err = StringBuffer();
    final code = await runCli(
      args,
      out: out,
      err: err,
      localBackend: (_) async => FakeBackend(),
      agentEnvironment: e ?? env(),
    );
    return (code, out.toString(), err.toString());
  }

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('vc_agent');
    admin = FakeAdmin();
    await admin.start();
    now = DateTime.utc(2026, 12, 22, 9);
    commands = [];
  });

  tearDown(() async {
    await admin.stop();
    await dir.delete(recursive: true);
  });

  test('agentVersion は pubspec.yaml の version と同じ', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(
      RegExp(r'^version: (\S+)$', multiLine: true).firstMatch(pubspec)![1],
      agentVersion,
    );
  });

  test('HTTP の URL は localhost か --allow-http のときだけ', () {
    expect(
      checkServerUrl('https://admin.example.com', allowHttp: false).toString(),
      'https://admin.example.com/',
    );
    expect(checkServerUrl('http://localhost:8088', allowHttp: false).path, '/');
    expect(checkServerUrl('http://[::1]:8088/', allowHttp: false).host, '::1');
    expect(
      () => checkServerUrl('http://admin.example.com', allowHttp: false),
      throwsA(isA<AgentUsageError>()),
    );
    expect(checkServerUrl('http://admin:8080', allowHttp: true).host, 'admin');
    expect(
      () => checkServerUrl('ftp://x', allowHttp: true),
      throwsA(isA<AgentUsageError>()),
    );
    expect(
      () => checkServerUrl('not a url', allowHttp: true),
      throwsA(isA<AgentUsageError>()),
    );
  });

  test('enroll は端末トークンを本人だけが読めるファイルに保存し、登録し直しても同じ端末 ID を使う', () async {
    var (code, out, err) = await run([
      'enroll',
      '--to',
      '${admin.url}',
      '--enroll-token',
      'tok-1',
    ]);
    expect(code, 0, reason: err);
    expect(out, contains('登録しました'));
    final req = EnrollRequest.fromJson(admin.enrolls.single);
    expect(req.enrollToken, 'tok-1');
    expect(req.host.hostname, 'box');
    expect(req.agentVersion, agentVersion);
    final config = AgentConfig.load(env())!;
    expect(config.deviceToken, 'vcd_device_token');
    expect(config.deviceId, req.deviceId);
    if (!Platform.isWindows) {
      final mode = File(env().configPath).statSync().mode & 0x1ff;
      expect(mode.toRadixString(8), '600');
    }

    (code, out, err) = await run([
      'enroll',
      '--to',
      '${admin.url}',
      '--enroll-token',
      'tok-2',
    ]);
    expect(code, 0);
    expect(EnrollRequest.fromJson(admin.enrolls.last).deviceId, req.deviceId);

    admin.next.add(401);
    (code, out, err) = await run([
      'enroll',
      '--to',
      '${admin.url}',
      '--enroll-token',
      'bad',
    ]);
    expect(code, 3);
    expect(err, contains('登録できませんでした: HTTP 401 トークンが違います'));

    (code, out, err) = await run([
      'enroll',
      '--to',
      'http://admin.example.com',
      '--enroll-token',
      'x',
    ]);
    expect(code, 2);
    expect(err, contains('HTTP の URL には送りません'));
  });

  test('report は gzip で送り、--dry-run は送らずに中身を見せる', () async {
    expect((await run(['report'])).$1, 2, reason: '登録していなければ使い方の誤り');
    await run(['enroll', '--to', '${admin.url}', '--enroll-token', 'tok']);

    final (dcode, dout, _) = await run(['report', '--dry-run']);
    expect(dcode, 0);
    expect(admin.reports, isEmpty);
    final shown = ReportEnvelope.fromJson(jsonDecode(dout));
    expect(shown.deviceId, AgentConfig.load(env())!.deviceId);
    expect(shown.host.packages.map((p) => p.name), contains('curl'));

    final (code, out, err) = await run(['report', '--jitter', '10m']);
    expect(code, 0, reason: err);
    expect(out, contains('送りました'));
    expect(admin.lastEncoding, 'gzip');
    expect(admin.lastAuth, 'Bearer vcd_device_token');
    final sent = ReportEnvelope.fromJson(admin.reports.single);
    expect(sent.agentVersion, agentVersion);
    expect(sent.host.sources.map((s) => s.source.id), ['apt', 'broken']);
    expect(err, contains('Broken'), reason: '失敗したソースは標準エラーに出す');
  });

  test('503 なら保存して Retry-After まで待ち、次の回に同じ reportId で送り直す', () async {
    await run(['enroll', '--to', '${admin.url}', '--enroll-token', 'tok']);
    admin.next.add(503);
    admin.retryAfter = 600;
    var (code, _, err) = await run(['report']);
    expect(code, 3);
    expect(err, contains('サーバーが混んでいます'));
    final failedId = admin.reports.single['reportId'];

    now = now.add(const Duration(minutes: 5));
    final (skipCode, skipOut, _) = await run(['report']);
    expect(skipCode, 0);
    expect(skipOut, contains('今回は送りません'));
    expect(admin.reports, hasLength(1));

    now = now.add(const Duration(minutes: 10));
    (code, _, err) = await run(['report']);
    expect(code, 0, reason: err);
    expect(admin.reports, hasLength(3));
    expect(
      admin.reports[1]['reportId'],
      failedId,
      reason: '送れなかったものを先に、同じ ID で',
    );
    expect(admin.reports[2]['reportId'], isNot(failedId));
    expect(File(env().statePath).readAsStringSync(), '{}');
  });

  test('つながらないときも保存し、401 なら保存しない', () async {
    await run(['enroll', '--to', '${admin.url}', '--enroll-token', 'tok']);
    admin.next.add(401);
    var (code, _, err) = await run(['report']);
    expect(code, 3);
    expect(err, contains('enroll し直してください'));
    expect(AgentState.load(env()).pending, isNull);

    await admin.stop();
    (code, _, err) = await run(['report']);
    expect(code, 3);
    expect(err, contains('接続できませんでした'));
    expect(AgentState.load(env()).pending, isNotNull);
  });

  group('agent install', () {
    setUp(() async {
      await run(['enroll', '--to', '${admin.url}', '--enroll-token', 'tok']);
      commands.clear();
    });

    test('Linux は systemd の user timer を書いて有効にする', () async {
      final (code, out, err) = await run([
        'agent',
        'install',
        '--interval',
        '6h',
        '--vulns',
        'api',
      ]);
      expect(code, 0, reason: err);
      final unitDir = '${dir.path}/home/.config/systemd/user';
      final service = File('$unitDir/version-checker.service')
          .readAsStringSync();
      expect(
        service,
        contains('ExecStart=/usr/local/bin/version_checker report --vulns api'),
      );
      final timer = File('$unitDir/version-checker.timer').readAsStringSync();
      expect(timer, contains('OnUnitActiveSec=21600s'));
      expect(timer, contains('RandomizedDelaySec=1800s'));
      expect(commands, [
        ['systemctl', '--user', 'daemon-reload'],
        ['systemctl', '--user', 'enable', '--now', 'version-checker.timer'],
      ]);
      expect(out, contains('loginctl enable-linger'));

      final (ucode, _, _) = await run(['agent', 'uninstall']);
      expect(ucode, 0);
      expect(File('$unitDir/version-checker.timer').existsSync(), isFalse);
    });

    test('macOS は LaunchAgent、Windows はタスク スケジューラ（--print は何もしない）', () async {
      var (code, out, _) = await run([
        'agent',
        'install',
        '--print',
      ], e: env(os: 'macos'));
      expect(code, 0);
      expect(
        out,
        contains('Library/LaunchAgents/dev.versionchecker.agent.plist'),
      );
      expect(out, contains('<string>--jitter</string>'));
      expect(out, contains('<integer>21600</integer>'));
      expect(out, contains(r'$ launchctl bootstrap gui/501'));
      expect(commands, isEmpty);
      expect(Directory('${dir.path}/home/Library').existsSync(), isFalse);

      (code, out, _) = await run(
        ['agent', 'install', '--print', '--interval', '12h'],
        e: env(os: 'windows', exe: r'C:\Program Files\VC\version_checker.exe'),
      );
      expect(code, 0);
      expect(
        out,
        contains(
          r'schtasks /Create /F /SC HOURLY /MO 12 /TN VersionChecker\Agent',
        ),
      );
      expect(
        out,
        contains(
          r'"C:\Program Files\VC\version_checker.exe" report --jitter 30m',
        ),
      );
    });

    test('dart run のままでは入れない', () async {
      final (code, _, err) = await run([
        'agent',
        'install',
      ], e: env(exe: '/opt/dart-sdk/bin/dart'));
      expect(code, 2);
      expect(err, contains('dart compile exe'));
    });
  });
}
