import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:version_checker_core/version_checker_core.dart';

import 'format.dart' show ui;

/// [VersionBackend] の結果を HTTP で配る。
///
/// | メソッド | パス | 中身 |
/// | --- | --- | --- |
/// | GET | `/healthz` | 動いているか（トークン不要） |
/// | GET | `/api/v1/host` | ホストの説明 |
/// | GET | `/api/v1/sources` | ソースの一覧 |
/// | GET | `/api/v1/report` | 全ソースの結果（ためてある結果。無ければ調べる） |
/// | POST | `/api/v1/refresh` | 全ソースを調べ直して返す |
/// | GET | `/api/v1/sources/<id>` | 1 ソースの結果（ためてある結果） |
/// | POST | `/api/v1/sources/<id>/refresh` | 1 ソースを調べ直して返す |
/// | GET | `/metrics` | Prometheus 形式 |
class ReportServer {
  ReportServer(
    this.backend, {
    this.token,
    this.interval,
    this.sourceIds,
    void Function(String)? log,
  }) : _log = log ?? ((_) {});

  final VersionBackend backend;

  /// 指定すると `Authorization: Bearer <token>` が必要になる。
  final String? token;

  /// この間隔で全ソースを調べ直す。null なら自動では調べ直さない。
  final Duration? interval;

  /// 調べるソースの ID。null なら使えるものすべて。
  final Set<String>? sourceIds;

  final void Function(String) _log;
  final _cache = <String, SourceReport>{};
  final _inflight = <String, Future<SourceReport>>{};
  List<SourceInfo>? _sources;
  HostInfo? _host;
  HttpServer? _server;
  Timer? _timer;

  /// [address]:[port] で待ち受ける。最初の調査は裏で始める。
  Future<HttpServer> start(Object address, int port) async {
    final server = await HttpServer.bind(address, port);
    _server = server;
    server.listen(_handle);
    unawaited(_refreshAll());
    if (interval != null) {
      _timer = Timer.periodic(interval!, (_) => unawaited(_refreshAll()));
    }
    return server;
  }

  Future<void> close() async {
    _timer?.cancel();
    await _server?.close(force: true);
  }

  Future<List<SourceInfo>> _listSources() async => _sources ??= [
    for (final s in await backend.listSources())
      if (sourceIds == null || sourceIds!.contains(s.id)) s,
  ];

  Future<List<String>> _availableIds() async => [
    for (final s in await _listSources())
      if (s.available) s.id,
  ];

  /// 同じソースを同時に 2 回調べないようにする。
  Future<SourceReport> _check(String id, {required bool refresh}) {
    if (!refresh && _cache[id] != null) return Future.value(_cache[id]);
    return _inflight[id] ??= () async {
      try {
        final r = await backend.check(id);
        _cache[id] = r;
        _log(
          '${ui.sourceLabel(r.source.id)}: '
          '${r.ok ? '${r.packages.length} 件' : '失敗 ${ui.render(r.error!)}'}'
          '（${r.elapsed.inMilliseconds} ms）',
        );
        return r;
      } finally {
        _inflight.remove(id);
      }
    }();
  }

  Future<HostReport> _report({required bool refresh}) async {
    final host = _host ??= await backend.host();
    final ids = await _availableIds();
    final reports = await Future.wait(
      ids.map((id) => _check(id, refresh: refresh)),
    );
    return HostReport(
      hostname: host.hostname,
      os: host.os,
      osVersion: host.osVersion,
      checkedAt: reports
          .map((r) => r.checkedAt)
          .fold(DateTime.now(), (a, b) => b.isBefore(a) ? b : a),
      sources: reports,
    );
  }

  Future<void> _refreshAll() async {
    try {
      await _report(refresh: true);
    } catch (e) {
      _log('調べ直しに失敗しました: $e');
    }
  }

  Future<void> _handle(HttpRequest req) async {
    final res = req.response;
    try {
      final path = req.uri.pathSegments;
      final method = req.method;
      if (method == 'GET' && req.uri.path == '/healthz') {
        return await _text(res, 'ok\n');
      }
      if (token != null && token!.isNotEmpty) {
        final auth = req.headers.value(HttpHeaders.authorizationHeader);
        if (auth != 'Bearer $token') {
          return await _error(res, Messages.invalidToken, 401);
        }
      }
      switch ((method, path)) {
        case ('GET', ['metrics']):
          return await _text(
            res,
            prometheusMetrics(await _report(refresh: false)),
            contentType: 'text/plain; version=0.0.4; charset=utf-8',
          );
        case ('GET', ['api', 'v1', 'host']):
          return await _json(res, (_host ??= await backend.host()).toJson());
        case ('GET', ['api', 'v1', 'sources']):
          return await _json(res, [
            for (final s in await _listSources()) s.toJson(),
          ]);
        case ('GET', ['api', 'v1', 'report']):
          return await _json(res, (await _report(refresh: false)).toJson());
        case ('POST', ['api', 'v1', 'refresh']):
          return await _json(res, (await _report(refresh: true)).toJson());
        case ('GET', ['api', 'v1', 'sources', final id]):
        case ('POST', ['api', 'v1', 'sources', final id, 'refresh']):
          if (!(await _listSources()).any((s) => s.id == id)) {
            return await _error(res, Messages.sourceNotFound(id), 404);
          }
          final r = await _check(id, refresh: method == 'POST');
          return await _json(res, r.toJson());
        default:
          return await _error(res, Messages.notFound, 404);
      }
    } catch (e) {
      try {
        await _error(res, Messages.internalError(e.toString()), 500);
      } catch (_) {}
    }
  }

  static Future<void> _error(HttpResponse res, Message m, int status) =>
      _json(res, ApiError(m).toJson(), status: status);

  static Future<void> _json(
    HttpResponse res,
    Object? body, {
    int status = 200,
  }) {
    res
      ..statusCode = status
      ..headers.contentType = ContentType.json
      ..write(const JsonEncoder.withIndent('  ').convert(body));
    return res.close();
  }

  static Future<void> _text(
    HttpResponse res,
    String body, {
    String contentType = 'text/plain; charset=utf-8',
  }) {
    res
      ..headers.set(HttpHeaders.contentTypeHeader, contentType)
      ..write(body);
    return res.close();
  }
}

/// Prometheus の text 形式。jetstack/version-checker の
/// `version_checker_is_latest_version` にならい、最新なら 1、そうでなければ 0。
String prometheusMetrics(HostReport report) {
  final b = StringBuffer();
  String labels(Map<String, String> m) =>
      '{${m.entries.map((e) => '${e.key}="${_escape(e.value)}"').join(',')}}';

  b
    ..writeln(
      '# HELP version_checker_is_latest_version '
      'Whether the installed version is the latest (1) or not (0).',
    )
    ..writeln('# TYPE version_checker_is_latest_version gauge');
  for (final s in report.sources) {
    for (final p in s.packages) {
      if (p.status == PackageStatus.unknown) continue;
      final l = labels({
        'host': report.hostname,
        'source': s.source.id,
        'name': p.id ?? p.name,
        'installed_version': p.installed,
        'latest_version': p.latest ?? '',
      });
      final v = p.status == PackageStatus.upToDate ? 1 : 0;
      b.writeln('version_checker_is_latest_version$l $v');
    }
  }

  b
    ..writeln(
      '# HELP version_checker_end_of_life '
      'Whether the installed release cycle is end of life (1) or not (0).',
    )
    ..writeln('# TYPE version_checker_end_of_life gauge');
  // サポート期限がわかるのは開発ツール本体だけ。
  for (final s in report.sources.where((s) => s.source.id == 'runtimes')) {
    for (final p in s.packages.where((p) => p.latest != null)) {
      final l = labels({
        'host': report.hostname,
        'source': s.source.id,
        'name': p.name,
        'installed_version': p.installed,
      });
      b.writeln('version_checker_end_of_life$l ${p.eol ? 1 : 0}');
    }
  }

  b
    ..writeln(
      '# HELP version_checker_vulnerabilities '
      'Number of known vulnerabilities by severity '
      '(Debian and Ubuntu: HIGH and above only).',
    )
    ..writeln('# TYPE version_checker_vulnerabilities gauge');
  for (final s in report.sources) {
    for (final p in s.packages.where((p) => p.vulnerable)) {
      final bySeverity = <Severity, int>{};
      for (final v in p.vulns) {
        bySeverity[v.severity] = (bySeverity[v.severity] ?? 0) + 1;
      }
      for (final MapEntry(key: sev, value: n) in bySeverity.entries) {
        final l = labels({
          'host': report.hostname,
          'source': s.source.id,
          'name': p.id ?? p.name,
          'installed_version': p.installed,
          'severity': sev.name,
        });
        b.writeln('version_checker_vulnerabilities$l $n');
      }
    }
  }

  b
    ..writeln(
      '# HELP version_checker_source_up Whether the last check succeeded (1) or not (0).',
    )
    ..writeln('# TYPE version_checker_source_up gauge');
  for (final s in report.sources) {
    final l = labels({'host': report.hostname, 'source': s.source.id});
    b.writeln('version_checker_source_up$l ${s.ok ? 1 : 0}');
  }

  b
    ..writeln(
      '# HELP version_checker_last_check_timestamp_seconds '
      'Unix time of the last check.',
    )
    ..writeln('# TYPE version_checker_last_check_timestamp_seconds gauge');
  for (final s in report.sources) {
    final l = labels({'host': report.hostname, 'source': s.source.id});
    b.writeln(
      'version_checker_last_check_timestamp_seconds$l '
      '${s.checkedAt.millisecondsSinceEpoch ~/ 1000}',
    );
  }
  return b.toString();
}

String _escape(String v) =>
    v.replaceAll(r'\', r'\\').replaceAll('"', r'\"').replaceAll('\n', r'\n');
