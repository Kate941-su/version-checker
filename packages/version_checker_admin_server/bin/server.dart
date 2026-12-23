import 'dart:async';
import 'dart:io';

import 'package:version_checker_admin_server/version_checker_admin_server.dart';

/// admin のサーバーを起動する。設定は環境変数で渡す。
///
/// | 環境変数 | 中身 |
/// | --- | --- |
/// | `ADMIN_DATABASE_URL` | PostgreSQL（必須）。`postgres://user:pass@host:5432/db?sslmode=disable` |
/// | `ADMIN_HOST` / `ADMIN_PORT` | 待ち受けるアドレスとポート（既定 127.0.0.1:8080） |
/// | `ADMIN_WEB_DIR` | 管理画面（Flutter Web の build/web） |
/// | `ADMIN_OWNER_EMAIL` / `ADMIN_OWNER_PASSWORD` | 管理者が 1 人もいないときに作る owner |
/// | `ADMIN_ENROLL_TOKEN` | 起動時に入れておく登録トークン（24 文字以上） |
/// | `ADMIN_TENANT_NAME` | 最初のテナントの名前 |
/// | `ADMIN_TRUST_PROXY` | `true` なら X-Forwarded-For / -Proto を信じる（Caddy の後ろ） |
/// | `ADMIN_REPORT_INTERVAL_SECONDS` | 端末にすすめる送信の間隔（既定 21600 = 6 時間） |
/// | `ADMIN_MIGRATIONS_DIR` | SQL の migrations/ の場所 |
/// | `ADMIN_DEVICE_RATE_PER_HOUR` | 1 台が 1 時間に送れる回数（既定 12） |
/// | `ADMIN_TENANT_RATE_PER_HOUR` | 1 テナントが 1 時間に受け付ける回数（既定 20000） |
Future<void> main(List<String> args) async {
  if (args.isNotEmpty && args.first == 'healthcheck') {
    exit(await _healthcheck());
  }
  void log(String m) =>
      stdout.writeln('[${DateTime.now().toUtc().toIso8601String()}] $m');
  final AdminConfig config;
  try {
    config = AdminConfig.fromEnvironment(Platform.environment);
  } on StateError catch (e) {
    stderr.writeln(e.message);
    exit(2);
  }
  final db = Db.open(config.databaseUrl);
  final server = AdminServer(config, db, log: log);
  final http = await _retry(server.start, log);
  log('listening on http://${http.address.host}:${http.port}');
  final done = Completer<void>();
  for (final sig in [
    ProcessSignal.sigint,
    if (!Platform.isWindows) ProcessSignal.sigterm,
  ]) {
    sig.watch().listen((_) {
      if (!done.isCompleted) done.complete();
    });
  }
  await done.future;
  log('shutting down');
  await server.close();
  await db.close();
  exit(0);
}

/// コンテナの HEALTHCHECK 用: `/healthz` が ok なら 0。
Future<int> _healthcheck() async {
  final port = Platform.environment['ADMIN_PORT'] ?? '8080';
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 3);
  try {
    final req = await client.getUrl(
      Uri.parse('http://127.0.0.1:$port/healthz'),
    );
    final res = await req.close();
    return res.statusCode == 200 ? 0 : 1;
  } catch (_) {
    return 1;
  } finally {
    client.close(force: true);
  }
}

/// DB がまだ起きていないとき（docker compose の起動直後）は少し待って試し直す。
Future<T> _retry<T>(Future<T> Function() fn, void Function(String) log) async {
  for (var i = 1; ; i++) {
    try {
      return await fn();
    } on SocketException catch (e) {
      if (i >= 30) rethrow;
      log('database not reachable yet (${e.message}); retrying');
      await Future<void>.delayed(const Duration(seconds: 2));
    }
  }
}
