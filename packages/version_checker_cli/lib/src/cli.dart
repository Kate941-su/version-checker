import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:args/args.dart';
import 'package:version_checker_core/version_checker_core.dart';

import 'format.dart';
import 'server.dart';

const _usage = '''
PC に入っているソフトウェアとライブラリの版を調べ、最新版と比べる。

使い方: version_checker <コマンド> [オプション]

コマンド:
  check     調べて結果を出す（既定）
  sources   この OS で調べられるソースの一覧
  serve     HTTP サーバーとして動かす（JSON API と Prometheus の /metrics）

`version_checker <コマンド> --help` で各コマンドのオプションを表示します。''';

/// CLI の入口。終了コードを返す。
///
/// 終了コード: 0 成功 / 1 `--exit-code` で対応の要るものがあった / 2 使い方の誤り / 3 失敗
Future<int> runCli(
  List<String> args, {
  StringSink? out,
  StringSink? err,
  Future<VersionBackend> Function(VulnScanner? vulns)? localBackend,
}) async {
  out ??= stdout;
  err ??= stderr;
  final local = localBackend ?? (v) => VersionChecker.create(vulns: v);

  final parser = ArgParser()
    ..addFlag('help', abbr: 'h', negatable: false, help: '使い方を表示')
    ..addCommand('check', _checkParser())
    ..addCommand('sources', _sourcesParser())
    ..addCommand('serve', _serveParser());

  ArgResults top;
  try {
    // コマンドを省くと check とみなす。
    final withCommand =
        args.isEmpty ||
            args.first.startsWith('-') &&
                args.first != '-h' &&
                args.first != '--help'
        ? ['check', ...args]
        : args;
    top = parser.parse(withCommand);
  } on FormatException catch (e) {
    err.writeln('${e.message}\n\n$_usage');
    return 2;
  }
  final cmd = top.command;
  if (top['help'] as bool || cmd == null) {
    out.writeln('$_usage\n');
    return 0;
  }
  if (cmd['help'] as bool) {
    out.writeln('使い方: version_checker ${cmd.name} [オプション]\n');
    out.writeln(parser.commands[cmd.name]!.usage);
    return 0;
  }

  try {
    final remote = _backendFrom(cmd);
    final scanner = _scannerFrom(cmd, err, remote: remote != null);
    final backend = remote ?? await local(scanner);
    return switch (cmd.name) {
      'sources' => await _sources(backend, cmd, out),
      'serve' => await _serve(backend, cmd, out, err),
      _ => await _check(backend, cmd, out, err),
    };
  } on _UsageError catch (e) {
    err.writeln(e.message);
    return 2;
  } on VersionClientException catch (e) {
    err.writeln(e.message);
    return 3;
  }
}

// ---------------------------------------------------------------- 共通

void _addServerOptions(ArgParser p) => p
  ..addOption(
    'server',
    help: '自分の PC ではなく、このサーバー（version_checker serve）の結果を使う。例: http://host:8080',
    valueHelp: 'URL',
  )
  ..addOption(
    'token',
    help: 'サーバーのトークン。省くと環境変数 VERSION_CHECKER_TOKEN',
    valueHelp: 'TOKEN',
  );

VersionBackend? _backendFrom(ArgResults cmd) {
  if (!cmd.options.contains('server') || cmd['server'] == null) return null;
  final url = Uri.tryParse(cmd['server'] as String);
  if (url == null || !url.hasScheme) {
    throw _UsageError('--server には http://host:port の形で URL を指定してください');
  }
  return VersionCheckerClient(
    url.path.endsWith('/') ? url : url.replace(path: '${url.path}/'),
    token: _token(cmd),
  );
}

void _addVulnOptions(ArgParser p, {required String help}) => p
  ..addOption(
    'vulns',
    allowed: VulnMode.values.map((m) => m.name),
    defaultsTo: 'off',
    help: help,
    allowedHelp: {
      'off': '調べない',
      'api': 'OSV.dev の API に問い合わせる（パッケージ名と版を OSV.dev に送る）',
      'offline': 'OSV のデータを落として、この PC の中で照らし合わせる（何も送らない。数百 MB〜1 GB を落とす）',
    },
  )
  ..addOption(
    'vulns-dir',
    help: '--vulns offline のデータを置く場所（既定は OS のキャッシュの場所）',
    valueHelp: 'DIR',
  );

VulnScanner? _scannerFrom(
  ArgResults cmd,
  StringSink err, {
  required bool remote,
}) {
  if (!cmd.options.contains('vulns')) return null;
  final mode = VulnMode.values.byName(cmd['vulns'] as String);
  if (mode == VulnMode.off) return null;
  if (remote) {
    err.writeln('注意: --server のときは --vulns を使いません（サーバーの設定で決まります）');
    return null;
  }
  return VulnScanner.forMode(
    mode,
    cacheDir: cmd['vulns-dir'] as String?,
    log: (m) => err.writeln('[vulns] $m'),
  );
}

String? _token(ArgResults cmd) =>
    cmd['token'] as String? ?? Platform.environment['VERSION_CHECKER_TOKEN'];

class _UsageError implements Exception {
  _UsageError(this.message);
  final String message;
}

// ---------------------------------------------------------------- check

ArgParser _checkParser() {
  final p = ArgParser()
    ..addFlag('help', abbr: 'h', negatable: false, help: '使い方を表示')
    ..addMultiOption(
      'source',
      abbr: 's',
      help: '調べるソースの ID（複数可。省くと使えるものすべて）。ID は sources コマンドで',
      valueHelp: 'ID',
    )
    ..addOption(
      'format',
      abbr: 'f',
      allowed: ['table', 'json', 'csv'],
      defaultsTo: 'table',
      help: '出力の形式',
    )
    ..addOption(
      'filter',
      allowed: Filter.values.map((f) => f.name),
      defaultsTo: 'all',
      help: '状態で絞り込む',
      allowedHelp: {
        'all': 'すべて',
        'attention': '更新あり・サポート終了',
        'outdated': '更新あり',
        'eol': 'サポート終了',
        'unknown': '最新版がわからないもの',
        'vuln': '脆弱性があるもの（--vulns と一緒に使う）',
      },
    )
    ..addFlag(
      'exit-code',
      negatable: false,
      help: '更新あり・サポート終了が 1 つでもあれば終了コード 1（CI や監視で使う）',
    )
    ..addFlag('color', defaultsTo: null, help: '状態に色を付ける（既定は端末なら付ける）');
  _addVulnOptions(p, help: '脆弱性も調べる（Debian・Ubuntu は HIGH 以上だけを出す）');
  _addServerOptions(p);
  return p;
}

Future<int> _check(
  VersionBackend backend,
  ArgResults cmd,
  StringSink out,
  StringSink err,
) async {
  final only = cmd['source'] as List<String>;
  if (only.isNotEmpty) {
    final known = {for (final s in await backend.listSources()) s.id};
    final unknown = only.where((id) => !known.contains(id)).toList();
    if (unknown.isNotEmpty) {
      throw _UsageError(
        'この OS に無いソースです: ${unknown.join(', ')}（使える ID: ${known.join(', ')}）',
      );
    }
  }
  final report = await checkAll(
    backend,
    only: only.isEmpty ? null : only,
    // サーバーの結果を使うときは、ためてある結果でよい。
    refresh: backend is! VersionCheckerClient,
  );
  final filter = Filter.values.byName(cmd['filter'] as String);
  final color =
      cmd['color'] as bool? ??
      (out == stdout && stdout.hasTerminal && stdout.supportsAnsiEscapes);
  out.write(switch (cmd['format']) {
    'json' => '${formatJson(report, filter)}\n',
    'csv' => formatCsv(report, filter),
    _ => formatTable(report, filter, color: color),
  });
  for (final s in report.sources) {
    final label = ui.sourceLabel(s.source.id, fallback: s.source.label);
    if (!s.ok) err.writeln('$label: ${ui.render(s.error!)}');
    if (s.vulnError != null) err.writeln('$label: ${ui.render(s.vulnError!)}');
  }
  if (cmd['exit-code'] as bool &&
      report.packages.any((p) => p.needsAttention)) {
    return 1;
  }
  return 0;
}

// ---------------------------------------------------------------- sources

ArgParser _sourcesParser() {
  final p = ArgParser()
    ..addFlag('help', abbr: 'h', negatable: false, help: '使い方を表示')
    ..addFlag('json', negatable: false, help: 'JSON で出す');
  _addServerOptions(p);
  return p;
}

Future<int> _sources(
  VersionBackend backend,
  ArgResults cmd,
  StringSink out,
) async {
  final list = await backend.listSources();
  if (cmd['json'] as bool) {
    out.writeln(
      const JsonEncoder.withIndent('  ')
          .convert([for (final s in list) s.toJson()]),
    );
    return 0;
  }
  final w = list.map((s) => s.id.length).fold(2, (a, b) => a > b ? a : b);
  out.writeln('${'ID'.padRight(w)}  使える  説明');
  for (final s in list) {
    out.writeln(
      '${s.id.padRight(w)}  ${s.available ? 'はい  ' : 'いいえ'}  '
      '${ui.sourceLabel(s.id, fallback: s.label)} — '
      '${ui.sourceDescription(s.id, fallback: s.description)}',
    );
  }
  return 0;
}

// ---------------------------------------------------------------- serve

ArgParser _serveParser() {
  final p = ArgParser()
    ..addFlag('help', abbr: 'h', negatable: false, help: '使い方を表示')
    ..addOption(
      'host',
      defaultsTo: '127.0.0.1',
      help: '待ち受けるアドレス。ほかの PC から見るなら 0.0.0.0（--token も付ける）',
    )
    ..addOption('port', abbr: 'p', defaultsTo: '8080', help: '待ち受けるポート')
    ..addOption(
      'interval',
      defaultsTo: '6h',
      help: '自動で調べ直す間隔（30m、6h、1d など。0 で自動では調べ直さない）',
    )
    ..addMultiOption('source', abbr: 's', help: '調べるソースの ID（省くとすべて）')
    ..addOption(
      'token',
      help: '指定すると Authorization: Bearer <TOKEN> を求める。省くと環境変数 VERSION_CHECKER_TOKEN',
      valueHelp: 'TOKEN',
    );
  _addVulnOptions(p, help: '脆弱性も調べる。サーバーでは offline がおすすめ（パッケージの一覧を外に送らない）');
  return p;
}

Future<int> _serve(
  VersionBackend backend,
  ArgResults cmd,
  StringSink out,
  StringSink err,
) async {
  final port = int.tryParse(cmd['port'] as String);
  if (port == null) throw _UsageError('--port は数で指定してください');
  final interval = parseInterval(cmd['interval'] as String);
  final token = _token(cmd);
  final host = cmd['host'] as String;
  final sources = cmd['source'] as List<String>;
  if (cmd['vulns'] == 'api') {
    err.writeln(
      '注意: --vulns api はパッケージ名と版を OSV.dev に送ります。サーバーでは offline がおすすめです。',
    );
  }
  final server = ReportServer(
    backend,
    token: token,
    interval: interval,
    sourceIds: sources.isEmpty ? null : sources.toSet(),
    log: (m) => out.writeln('[${DateTime.now().toIso8601String()}] $m'),
  );
  final http = await server.start(host, port);
  out.writeln(
    'http://${http.address.host}:${http.port} で待ち受けています'
    '（調べ直す間隔: ${interval == null ? 'なし' : cmd['interval']}'
    '${token == null || token.isEmpty ? '' : '、トークンあり'}）',
  );
  if (host != '127.0.0.1' && host != 'localhost' && (token ?? '').isEmpty) {
    err.writeln('注意: トークンなしでほかの PC から見られる状態です。--token を付けてください。');
  }
  final done = Completer<int>();
  for (final sig in [
    ProcessSignal.sigint,
    if (!Platform.isWindows) ProcessSignal.sigterm,
  ]) {
    sig.watch().listen((_) async {
      if (done.isCompleted) return;
      await server.close();
      done.complete(0);
    });
  }
  return done.future;
}

/// `30s`・`30m`・`6h`・`1d`。`0` なら null。
Duration? parseInterval(String s) {
  if (s.trim() == '0') return null;
  final m = RegExp(r'^(\d+)([smhd])$').firstMatch(s.trim());
  if (m == null) throw _UsageError('--interval は 30m・6h・1d のように指定してください: $s');
  final n = int.parse(m.group(1)!);
  return switch (m.group(2)) {
    's' => Duration(seconds: n),
    'm' => Duration(minutes: n),
    'h' => Duration(hours: n),
    _ => Duration(days: n),
  };
}
