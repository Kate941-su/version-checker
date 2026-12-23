/// 本物の PostgreSQL に対するテスト。
///
/// 環境変数 `VC_TEST_DATABASE_URL`（スーパーユーザーではない役割で、その DB の持ち主）を
/// 指定したときだけ動く。テストのたびに public スキーマを作り直す。
///
///   docker run -d --name vc-admin-test -p 127.0.0.1:55432:5432 \
///     -e POSTGRES_PASSWORD=superpass -e ADMIN_DB_USER=vc -e ADMIN_DB_PASSWORD=vcpass \
///     -e ADMIN_DB_NAME=vc_test \
///     -v "$PWD/docker/postgres-init.sh:/docker-entrypoint-initdb.d/10-admin-role.sh:ro" \
///     postgres:17-alpine
///   VC_TEST_DATABASE_URL='postgres://vc:vcpass@127.0.0.1:55432/vc_test?sslmode=disable' \
///     fvm dart test
library;

import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:version_checker_admin_server/version_checker_admin_server.dart';

final _env = Platform.environment['VC_TEST_DATABASE_URL'];
String get _url => _env!;

HostReport _fixture() => HostReport.fromJson(
  jsonDecode(
    File('../version_checker_protocol/test/fixtures/report_v1.json')
        .readAsStringSync(),
  ) as Map<String, Object?>,
);

/// Cookie を覚える小さな HTTP の client。
class _Http {
  _Http(this.base);

  final Uri base;
  final _client = HttpClient();
  String? cookie;

  Future<({int status, Object? body, HttpHeaders headers})> send(
    String method,
    String path, {
    Object? json,
    String? bearer,
    bool gzipBody = false,
    bool ajax = true,
  }) async {
    final req = await _client.openUrl(method, base.resolve(path));
    if (cookie != null) req.headers.set('cookie', cookie!);
    if (bearer != null) req.headers.set('authorization', 'Bearer $bearer');
    if (ajax) req.headers.set('x-requested-with', 'admin-web');
    if (json != null) {
      req.headers.contentType = ContentType.json;
      List<int> bytes = utf8.encode(jsonEncode(json));
      if (gzipBody) {
        bytes = gzip.encode(bytes);
        req.headers.set('content-encoding', 'gzip');
      }
      req.add(bytes);
    }
    final res = await req.close();
    final text = await res.transform(utf8.decoder).join();
    final set = res.headers['set-cookie'];
    if (set != null && set.isNotEmpty) cookie = set.first.split(';').first;
    Object? body;
    try {
      body = text.isEmpty ? null : jsonDecode(text);
    } on FormatException {
      body = text;
    }
    return (status: res.statusCode, body: body, headers: res.headers);
  }

  void close() => _client.close(force: true);
}

String _code(Object? body) => ((body as Map)['error'] as Map)['code'] as String;

void main() {
  if (_env == null) {
    test('PostgreSQL のテスト', () {}, skip: 'VC_TEST_DATABASE_URL が無いので省く');
    return;
  }

  late Db db;
  late AdminServer server;
  late HttpServer http;
  late _Http admin;

  setUp(() async {
    db = Db.open(_url);
    await db.pool.execute('DROP SCHEMA public CASCADE');
    await db.pool.execute('CREATE SCHEMA public');
    server = AdminServer(
      AdminConfig(
        databaseUrl: _url,
        port: 0,
        migrationsDir: 'migrations',
        ownerEmail: 'owner@example.com',
        ownerPassword: 'owner-password-1',
        enrollToken: 'env-enroll-token-for-mdm-0123456789',
        passwordIterations: 1000,
        deviceRatePerHour: 5,
      ),
      db,
      log: printOnFailure,
    );
    http = await server.start();
    admin = _Http(Uri.parse('http://127.0.0.1:${http.port}/'));
  });

  tearDown(() async {
    admin.close();
    await server.close();
    await db.close();
  });

  Future<void> login() async {
    final r = await admin.send(
      'POST',
      'admin/api/login',
      json: {'email': 'owner@example.com', 'password': 'owner-password-1'},
    );
    expect(r.status, 200, reason: '${r.body}');
  }

  Future<({String deviceId, String token})> enroll(
    String hostname, {
    String token = 'env-enroll-token-for-mdm-0123456789',
  }) async {
    final deviceId = newUuid();
    final r = await admin.send(
      'POST',
      'api/v1/enroll',
      ajax: false,
      json: EnrollRequest(
        enrollToken: token,
        deviceId: deviceId,
        host: HostInfo(
          hostname: hostname,
          os: HostOs.linux,
          osVersion: 'Debian 12',
        ),
        agentVersion: '0.2.0',
      ).toJson(),
    );
    expect(r.status, 200, reason: '${r.body}');
    final res = EnrollResponse.fromJson(r.body);
    expect(res.deviceId, deviceId);
    expect(res.reportInterval, const Duration(hours: 6));
    return (deviceId: deviceId, token: res.deviceToken);
  }

  ReportEnvelope envelope(
    String deviceId,
    HostReport host, {
    String? reportId,
    String agent = '0.2.0',
  }) => ReportEnvelope(
    reportId: reportId ?? newUuid(),
    deviceId: deviceId,
    agentVersion: agent,
    sentAt: DateTime.now(),
    host: host,
  );

  test('移行は 1 回だけ当たり、RLS はテナントの外の行を見せない', () async {
    expect(await migrate(db, Directory('migrations')), isEmpty);
    final d = await enroll('web-01');

    // テナントを設定しないと、どの行も見えない（書き間違えても漏れない）。
    expect((await db.pool.execute('SELECT count(*) FROM devices')).first[0], 0);

    // 別のテナントからは見えず、書き込めもしない。
    final other = newUuid();
    await db.global(
      (tx) => TenantRepo(
        tx,
        other,
      ).tx.execute("INSERT INTO tenants (id, name) VALUES ('$other', 'Other')"),
    );
    final seen = await db.tenant(
      other,
      (tx) => TenantRepo(tx, other).devices(),
    );
    expect(seen.total, 0);
    expect(
      db
          .tenant(
            other,
            (tx) => tx.execute(
              "UPDATE devices SET hostname = 'x' WHERE id = '${d.deviceId}' RETURNING id",
            ),
          )
          .then((r) => r.length),
      completion(0),
    );
    await expectLater(
      db.tenant(
        other,
        (tx) => tx.execute(
          "INSERT INTO devices (tenant_id, id, token_hash, hostname, os) "
          "VALUES ('${server.defaultTenantId}', '${newUuid()}', 'x', 'evil', 'linux')",
        ),
      ),
      throwsA(anything),
      reason: 'ほかのテナントの tenant_id では入れられない',
    );
  });

  test('登録 → 送信 → 一覧・詳細・ダッシュボード・検索', () async {
    final host = _fixture();
    final a = await enroll('devbox-01');
    final b = await enroll('devbox-02');

    // gzip で送る。受け取ったら 202。
    final first = envelope(a.deviceId, host);
    var r = await admin.send(
      'POST',
      'api/v1/reports',
      bearer: a.token,
      json: first.toJson(),
      gzipBody: true,
      ajax: false,
    );
    expect(r.status, 202, reason: '${r.body}');
    r = await admin.send(
      'POST',
      'api/v1/reports',
      bearer: b.token,
      json: envelope(b.deviceId, host, agent: '0.1.0').toJson(),
      ajax: false,
    );
    expect(r.status, 202);
    await server.ingestor.drain();

    await login();
    r = await admin.send('GET', 'admin/api/devices?sort=hostname');
    expect(r.status, 200);
    final page = ResultPage.fromJson(r.body, DeviceSummary.fromJson);
    expect(page.total, 2);
    final dev = page.items.first;
    final pkgs = host.packages;
    expect(dev.hostname, host.hostname, reason: 'ホスト名はレポートのもので上書きする');
    expect(dev.packageCount, pkgs.length);
    expect(
      dev.outdated,
      pkgs.where((p) => p.status == PackageStatus.outdated).length,
    );
    expect(
      dev.eol,
      pkgs.where((p) => p.status == PackageStatus.endOfLife).length,
    );
    expect(dev.vulns, pkgs.fold<int>(0, (n, p) => n + p.vulns.length));
    expect(dev.failedSources, host.sources.where((s) => !s.ok).length);
    expect(dev.stale, isFalse);
    expect(
      page.items.where((d) => d.agentOutdated).single.agentVersion,
      '0.1.0',
    );

    // 詳細は受け取ったレポートそのもの。
    r = await admin.send('GET', 'admin/api/devices/${a.deviceId}');
    final detail = DeviceDetail.fromJson(r.body);
    expect(jsonEncode(detail.report!.toJson()), jsonEncode(host.toJson()));

    // ダッシュボード
    r = await admin.send('GET', 'admin/api/dashboard');
    final dash = Dashboard.fromJson(r.body);
    expect(dash.devices, 2);
    expect(dash.reported24h, 2);
    expect(dash.stale, 0);
    expect(dash.os, {'linux': 2});
    expect(dash.agentVersions, {'0.1.0': 1, '0.2.0': 1});
    if (dev.outdated > 0) {
      expect(dash.topOutdated.first.devices, 2);
    }

    // 検索: 名前と版の範囲
    final some = pkgs.firstWhere((p) => p.vulns.isNotEmpty);
    r = await admin.send(
      'GET',
      'admin/api/packages?name=${Uri.encodeQueryComponent(some.name)}&exact=true'
          '&version=${Uri.encodeQueryComponent('<=${some.installed}')}',
    );
    var hits = ResultPage.fromJson(r.body, PackageHit.fromJson);
    expect(hits.total, 2);
    expect(hits.items.first.installed, some.installed);
    r = await admin.send(
      'GET',
      'admin/api/packages?name=${Uri.encodeQueryComponent(some.name)}&exact=true'
          '&version=${Uri.encodeQueryComponent('<${some.installed}')}',
    );
    expect(ResultPage.fromJson(r.body, PackageHit.fromJson).total, 0);

    // 検索: 脆弱性の ID（別名でも、大文字小文字を問わず）
    final vuln = some.vulns.first;
    for (final id in [vuln.id, ...vuln.aliases]) {
      r = await admin.send(
        'GET',
        'admin/api/packages?vuln=${Uri.encodeQueryComponent(id.toLowerCase())}',
      );
      hits = ResultPage.fromJson(r.body, PackageHit.fromJson);
      expect(hits.total, 2, reason: id);
      expect(hits.items.first.name, some.name);
    }
    r = await admin.send('GET', 'admin/api/packages?version=abc%20def');
    expect(r.status, 400);
  });

  test('同じ reportId の 2 回目は捨て、同じ中身なら時刻だけを更新する', () async {
    final host = _fixture();
    final a = await enroll('devbox-01');
    final e = envelope(a.deviceId, host);
    for (var i = 0; i < 2; i++) {
      final r = await admin.send(
        'POST',
        'api/v1/reports',
        bearer: a.token,
        json: e.toJson(),
        ajax: false,
      );
      expect(r.status, 202);
    }
    await server.ingestor.drain();
    Future<String> lastReport() async =>
        (await db.tenant(
              server.defaultTenantId,
              (tx) => tx.execute(
                "SELECT last_report_id FROM devices WHERE id = '${a.deviceId}'",
              ),
            )).first[0]
            as String;
    expect(await lastReport(), e.reportId);

    final again = envelope(a.deviceId, host);
    final saved = await db.tenant(
      server.defaultTenantId,
      (tx) => TenantRepo(tx, server.defaultTenantId).saveReport(again),
    );
    expect(saved, SaveResult.unchanged);
    expect(await lastReport(), again.reportId);
    final dup = await db.tenant(
      server.defaultTenantId,
      (tx) => TenantRepo(tx, server.defaultTenantId).saveReport(again),
    );
    expect(dup, SaveResult.duplicate);
  });

  test('受付のエラーはコードで返す', () async {
    final a = await enroll('devbox-01');
    final b = await enroll('devbox-02');
    final host = _fixture();

    var r = await admin.send(
      'POST',
      'api/v1/reports',
      bearer: 'vcd_nope',
      json: envelope(a.deviceId, host).toJson(),
      ajax: false,
    );
    expect(r.status, 401);
    expect(_code(r.body), 'invalidToken');

    r = await admin.send(
      'POST',
      'api/v1/reports',
      bearer: a.token,
      json: envelope(b.deviceId, host).toJson(),
      ajax: false,
    );
    expect(r.status, 403);
    expect(_code(r.body), 'deviceMismatch');

    r = await admin.send(
      'POST',
      'api/v1/reports',
      bearer: a.token,
      json: {...envelope(a.deviceId, host).toJson(), 'schemaVersion': 99},
      ajax: false,
    );
    expect(r.status, 400);
    expect(_code(r.body), 'badRequest');
    expect(((r.body as Map)['error'] as Map)['params'], {
      'detail': contains(r'$.schemaVersion'),
    });

    r = await admin.send(
      'POST',
      'api/v1/enroll',
      ajax: false,
      json: EnrollRequest(
        enrollToken: 'wrong-token-0123456789012345',
        deviceId: newUuid(),
        host: const HostInfo(hostname: 'x', os: HostOs.linux, osVersion: ''),
        agentVersion: '0.2.0',
      ).toJson(),
    );
    expect(r.status, 401);
    expect(_code(r.body), 'invalidEnrollToken');

    // 端末ごとの回数の制限（テストでは 1 時間に 5 回）。上の 2 回と合わせて使い切る。
    var limited = false;
    for (var i = 0; i < 6 && !limited; i++) {
      r = await admin.send(
        'POST',
        'api/v1/reports',
        bearer: a.token,
        json: envelope(a.deviceId, host).toJson(),
        ajax: false,
      );
      limited = r.status == 429;
    }
    expect(limited, isTrue);
    expect(_code(r.body), 'rateLimited');
    expect(int.parse(r.headers.value('retry-after')!), greaterThan(0));
    await server.ingestor.drain();
  });

  test('ログイン・役割・トークンの発行と取り消し・端末の削除', () async {
    // ログインしていない
    var r = await admin.send('GET', 'admin/api/dashboard');
    expect(r.status, 401);
    expect(_code(r.body), 'loginRequired');

    r = await admin.send(
      'POST',
      'admin/api/login',
      json: {'email': 'owner@example.com', 'password': 'wrong'},
    );
    expect(r.status, 401);
    expect(_code(r.body), 'loginFailed');
    await login();
    expect(admin.cookie, startsWith('vc_session=vcs_'));

    // 状態を変える要求は X-Requested-With が要る（CSRF よけ）
    r = await admin.send(
      'POST',
      'admin/api/enroll-tokens',
      json: {'label': 'x'},
      ajax: false,
    );
    expect(r.status, 403);

    // 登録トークンを発行して使い、取り消す
    r = await admin.send(
      'POST',
      'admin/api/enroll-tokens',
      json: {'label': 'laptops', 'expiresInDays': 30},
    );
    expect(r.status, 201);
    final issued = NewEnrollToken.fromJson(r.body);
    expect(issued.token, startsWith('vce_'));
    final d = await enroll('laptop-01', token: issued.token);
    r = await admin.send('DELETE', 'admin/api/enroll-tokens/${issued.info.id}');
    expect(r.status, 200);
    r = await admin.send(
      'POST',
      'api/v1/enroll',
      ajax: false,
      json: EnrollRequest(
        enrollToken: issued.token,
        deviceId: newUuid(),
        host: const HostInfo(hostname: 'x', os: HostOs.linux, osVersion: ''),
        agentVersion: '0.2.0',
      ).toJson(),
    );
    expect(r.status, 401);
    r = await admin.send('GET', 'admin/api/enroll-tokens');
    final tokens = [
      for (final t in r.body as List) EnrollTokenInfo.fromJson(t),
    ];
    expect(
      tokens.firstWhere((t) => t.id == issued.info.id).revokedAt,
      isNotNull,
    );
    expect(tokens.firstWhere((t) => t.id == issued.info.id).usedCount, 1);

    // 見るだけの管理者を足す。トークンは発行できない。
    r = await admin.send(
      'POST',
      'admin/api/users',
      json: {
        'email': 'viewer@example.com',
        'password': 'viewer-password',
        'role': 'viewer',
      },
    );
    expect(r.status, 201);
    r = await admin.send(
      'POST',
      'admin/api/users',
      json: {
        'email': 'viewer@example.com',
        'password': 'viewer-password',
        'role': 'viewer',
      },
    );
    expect(_code(r.body), 'emailTaken');
    final viewer = _Http(admin.base);
    addTearDown(viewer.close);
    r = await viewer.send(
      'POST',
      'admin/api/login',
      json: {'email': 'viewer@example.com', 'password': 'viewer-password'},
    );
    expect(r.status, 200);
    expect((r.body as Map)['role'], 'viewer');
    r = await viewer.send('GET', 'admin/api/devices');
    expect(r.status, 200);
    r = await viewer.send(
      'POST',
      'admin/api/enroll-tokens',
      json: {'label': 'x'},
    );
    expect(r.status, 403);
    expect(_code(r.body), 'forbidden');

    // 最後の owner は消せない
    r = await admin.send('GET', 'admin/api/users');
    final owner = [for (final u in r.body as List) UserInfo.fromJson(u)]
        .firstWhere((u) => u.role == Role.owner);
    r = await admin.send('DELETE', 'admin/api/users/${owner.id}');
    expect(_code(r.body), 'lastOwner');

    // 端末を消すと、その端末トークンは使えない
    r = await admin.send('DELETE', 'admin/api/devices/${d.deviceId}');
    expect(r.status, 200);
    r = await admin.send(
      'POST',
      'api/v1/reports',
      bearer: d.token,
      json: envelope(d.deviceId, _fixture()).toJson(),
      ajax: false,
    );
    expect(r.status, 401);

    // 操作の記録
    r = await admin.send('GET', 'admin/api/audit');
    final actions = [for (final e in r.body as List) (e as Map)['action']];
    expect(
      actions,
      containsAll([
        'enrollToken.create',
        'enrollToken.revoke',
        'user.create',
        'device.delete',
        'device.enroll',
      ]),
    );

    // 設定
    r = await admin.send(
      'PUT',
      'admin/api/settings',
      json: const TenantSettings(
        name: 'ACME',
        staleAfterHours: 24,
        retentionDays: 30,
      ).toJson(),
    );
    expect(r.status, 200);
    r = await admin.send('GET', 'admin/api/me');
    expect(Me.fromJson(r.body).tenantName, 'ACME');

    // ログアウトすると Cookie は使えない
    final saved = admin.cookie;
    r = await admin.send('POST', 'admin/api/logout');
    admin.cookie = saved;
    r = await admin.send('GET', 'admin/api/me');
    expect(r.status, 401);
  });

  test('報告が止まった端末と、残す期間を過ぎたレポート', () async {
    final a = await enroll('old-01');
    await enroll('never-01');
    final r = await admin.send(
      'POST',
      'api/v1/reports',
      bearer: a.token,
      json: envelope(a.deviceId, _fixture()).toJson(),
      ajax: false,
    );
    expect(r.status, 202);
    await server.ingestor.drain();
    final t = server.defaultTenantId;
    await db.tenant(
      t,
      (tx) => tx.execute(
        "UPDATE devices SET last_report_at = now() - interval '100 days' WHERE id = '${a.deviceId}'",
      ),
    );
    final dash = await db.tenant(t, (tx) => TenantRepo(tx, t).dashboard());
    expect(dash.stale, 2);
    expect(dash.neverReported, 1);
    final stale = await db.tenant(
      t,
      (tx) => TenantRepo(tx, t).devices(filter: DeviceFilter.stale),
    );
    expect(stale.total, 2);

    await server.housekeeping();
    final detail = await db.tenant(
      t,
      (tx) => TenantRepo(tx, t).device(a.deviceId),
    );
    expect(detail!.report, isNull);
    expect(detail.device.packageCount, 0);
  });

  test('管理画面の無い構成では、知らないパスは 404 の JSON', () async {
    final r = await admin.send('GET', 'devices/abc');
    expect(r.status, 404);
    expect(_code(r.body), 'notFound');
    final h = await admin.send('GET', 'healthz');
    expect(h.body, 'ok');
    expect(
      h.headers.value('content-security-policy'),
      contains("default-src 'self'"),
    );
  });
}
