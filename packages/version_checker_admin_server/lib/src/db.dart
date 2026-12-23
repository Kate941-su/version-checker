import 'dart:io';

import 'package:postgres/postgres.dart';

/// PostgreSQL への接続。テナントの行はかならず [tenant] の中で読み書きする。
class Db {
  Db(this.pool);

  /// `postgres://user:pass@host:5432/db?sslmode=disable` の形。
  factory Db.open(String url) => Db(Pool.withUrl(url));

  final Pool pool;

  /// [tenantId] のテナントとして 1 つのトランザクションで [fn] を動かす。
  ///
  /// 行単位セキュリティ（RLS）の方針が `app.tenant_id` を見るので、ほかのテナントの
  /// 行は SQL を書き間違えても見えない。
  Future<R> tenant<R>(String tenantId, Future<R> Function(TxSession tx) fn) =>
      pool.runTx((tx) async {
        await tx.execute(
          Sql.named("SELECT set_config('app.tenant_id', @t, true)"),
          parameters: {'t': tenantId},
        );
        return fn(tx);
      });

  /// テナントに属さない表（tenants・schema_migrations）だけを使う処理。
  Future<R> global<R>(Future<R> Function(TxSession tx) fn) => pool.runTx(fn);

  /// スーパーユーザーや BYPASSRLS の役割では RLS が効かないので、起動を断る。
  Future<void> ensureRlsApplies() async {
    final r = await pool.execute(
      'SELECT rolsuper, rolbypassrls FROM pg_roles WHERE rolname = current_user',
    );
    final row = r.first;
    if (row[0] == true || row[1] == true) {
      throw StateError(
        'The database role "${await _user()}" is a superuser or has BYPASSRLS, '
        'so row-level security would not isolate tenants. '
        'Connect with an ordinary role that owns the database.',
      );
    }
  }

  Future<String> _user() async =>
      (await pool.execute('SELECT current_user')).first[0] as String;

  Future<void> close() => pool.close();
}

final _migrationName = RegExp(r'^(\d{4})_[A-Za-z0-9_]+\.sql$');

/// まだ当てていない番号つきの SQL を順に当て、当てたファイルの名前を返す。
///
/// 同時に起動した複数のサーバーが同じファイルを当てないよう、advisory lock をとる。
Future<List<String>> migrate(Db db, Directory dir) async {
  final files =
      dir
          .listSync()
          .whereType<File>()
          .where((f) => _migrationName.hasMatch(_base(f.path)))
          .toList()
        ..sort((a, b) => _base(a.path).compareTo(_base(b.path)));
  if (files.isEmpty) {
    throw StateError('No migrations found in ${dir.path}');
  }
  final applied = <String>[];
  await db.pool.withConnection((c) async {
    await c.execute('SELECT pg_advisory_lock(727274)');
    try {
      await c.execute('''
        CREATE TABLE IF NOT EXISTS schema_migrations (
          version integer PRIMARY KEY,
          name text NOT NULL,
          applied_at timestamptz NOT NULL DEFAULT now()
        )''');
      final done = {
        for (final r in await c.execute(
          'SELECT version FROM schema_migrations',
        ))
          r[0] as int,
      };
      for (final f in files) {
        final name = _base(f.path);
        final version = int.parse(_migrationName.firstMatch(name)![1]!);
        if (done.contains(version)) continue;
        final sql = await f.readAsString();
        await c.runTx((tx) async {
          await tx.execute(sql, queryMode: QueryMode.simple);
          await tx.execute(
            Sql.named(
              'INSERT INTO schema_migrations (version, name) VALUES (@v, @n)',
            ),
            parameters: {'v': version, 'n': name},
          );
        });
        applied.add(name);
      }
    } finally {
      await c.execute('SELECT pg_advisory_unlock(727274)');
    }
  });
  return applied;
}

String _base(String path) => path.split(Platform.pathSeparator).last;

/// SQL の `migrations/` を探す。環境変数 → 実行ファイルの隣 → パッケージの中 の順。
Directory findMigrations({String? configured}) {
  final candidates = [
    ?configured,
    '${File(Platform.resolvedExecutable).parent.path}/migrations',
    '${File(Platform.resolvedExecutable).parent.parent.path}/migrations',
    '${File.fromUri(Platform.script).parent.parent.path}/migrations',
    'migrations',
    'packages/version_checker_admin_server/migrations',
  ];
  for (final c in candidates) {
    final d = Directory(c);
    if (d.existsSync() &&
        d.listSync().any((f) => _migrationName.hasMatch(_base(f.path)))) {
      return d;
    }
  }
  throw StateError(
    'Could not find the migrations directory (tried: ${candidates.join(', ')}). '
    'Set ADMIN_MIGRATIONS_DIR.',
  );
}
