import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:version_checker_core/version_checker_core.dart';

/// この CLI の版。admin に送る `agentVersion`（pubspec.yaml の version と合わせる。テストで確かめる）。
const agentVersion = '0.2.0';

/// agent（`enroll`・`report`・`agent install`）が外の世界に触る部分。テストで差し替える。
class AgentEnvironment {
  AgentEnvironment({
    this._configDir,
    String? home,
    String? os,
    this.executable,
    this.uid,
    Future<ProcessResult> Function(String, List<String>)? run,
    DateTime Function()? now,
    Future<void> Function(Duration)? sleep,
    Random? random,
    Map<String, String>? environment,
  }) : env = environment ?? Platform.environment,
       os = os ?? Platform.operatingSystem,
       run = run ?? ((cmd, args) => Process.run(cmd, args)),
       now = now ?? DateTime.now,
       sleep = sleep ?? ((d) => Future<void>.delayed(d)),
       random = random ?? Random() {
    this.home = home ?? env['HOME'] ?? env['USERPROFILE'] ?? '.';
  }

  final String? _configDir;
  final Map<String, String> env;
  late final String home;
  final String os;

  /// 実行ファイルのパス。null なら [Platform.resolvedExecutable]。
  final String? executable;

  /// macOS の launchctl に使う利用者の番号。null なら `id -u` で調べる。
  final int? uid;
  final Future<ProcessResult> Function(String, List<String>) run;
  final DateTime Function() now;
  final Future<void> Function(Duration) sleep;
  final Random random;

  /// 設定を置く場所（`VERSION_CHECKER_CONFIG_DIR` で変えられる）。
  String get configDir =>
      _configDir ??
      env['VERSION_CHECKER_CONFIG_DIR'] ??
      switch (os) {
        'macos' => '$home/Library/Application Support/version_checker',
        'windows' =>
          '${env['APPDATA'] ?? '$home\\AppData\\Roaming'}\\version_checker',
        _ => '${env['XDG_CONFIG_HOME'] ?? '$home/.config'}/version_checker',
      };

  String get configPath => '$configDir${Platform.pathSeparator}agent.json';
  String get statePath => '$configDir${Platform.pathSeparator}agent-state.json';
}

/// 失敗（終了コード 3）。
class AgentException implements Exception {
  AgentException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// 送信の設定（`enroll` で作る）。端末トークンを含むので、本人だけが読めるようにして保存する。
class AgentConfig {
  AgentConfig({
    required this.server,
    required this.deviceId,
    this.deviceToken,
    this.reportInterval,
    this.caCert,
    this.allowHttp = false,
  });

  final Uri server;
  final String deviceId;
  final String? deviceToken;
  final Duration? reportInterval;
  final String? caCert;
  final bool allowHttp;

  Map<String, Object?> toJson() => {
    'server': server.toString(),
    'deviceId': deviceId,
    if (deviceToken != null) 'deviceToken': deviceToken,
    if (reportInterval != null)
      'reportIntervalSeconds': reportInterval!.inSeconds,
    if (caCert != null) 'caCert': caCert,
    if (allowHttp) 'allowHttp': true,
  };

  static AgentConfig? load(AgentEnvironment env) {
    final f = File(env.configPath);
    if (!f.existsSync()) return null;
    final j = JsonReader.of(jsonDecode(f.readAsStringSync()));
    return AgentConfig(
      server: Uri.parse(j.string('server')),
      deviceId: j.string('deviceId'),
      deviceToken: j.optString('deviceToken'),
      reportInterval: switch (j.optInt('reportIntervalSeconds')) {
        final s? => Duration(seconds: s),
        null => null,
      },
      caCert: j.optString('caCert'),
      allowHttp: j.optBool('allowHttp') ?? false,
    );
  }

  Future<void> save(AgentEnvironment env) => _writePrivate(
    env,
    env.configPath,
    const JsonEncoder.withIndent('  ').convert(toJson()),
  );
}

/// 送れなかったレポートと、次に送ってよい時刻。
class AgentState {
  AgentState({this.pending, this.retryAfter});

  /// 送れなかったレポート（次の回に、同じ reportId で送り直す）。
  final Map<String, Object?>? pending;
  final DateTime? retryAfter;

  static AgentState load(AgentEnvironment env) {
    final f = File(env.statePath);
    if (!f.existsSync()) return AgentState();
    try {
      final j = jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
      return AgentState(
        pending: j['pending'] as Map<String, Object?>?,
        retryAfter: switch (j['retryAfter']) {
          final String s => DateTime.tryParse(s),
          _ => null,
        },
      );
    } on FormatException {
      return AgentState();
    }
  }

  Future<void> save(AgentEnvironment env) => _writePrivate(
    env,
    env.statePath,
    jsonEncode({
      if (pending != null) 'pending': pending,
      if (retryAfter != null)
        'retryAfter': retryAfter!.toUtc().toIso8601String(),
    }),
  );
}

/// 本人だけが読み書きできるファイルとして書く（Windows はプロファイルの下なので既定の権限のまま）。
Future<void> _writePrivate(
  AgentEnvironment env,
  String path,
  String content,
) async {
  final dir = Directory(File(path).parent.path);
  if (!dir.existsSync()) {
    dir.createSync(recursive: true);
    if (env.os != 'windows') await env.run('chmod', ['700', dir.path]);
  }
  final tmp = File('$path.tmp');
  tmp.writeAsStringSync('');
  if (env.os != 'windows') await env.run('chmod', ['600', tmp.path]);
  tmp.writeAsStringSync(content, flush: true);
  tmp.renameSync(path);
}

/// 送り先の URL を確かめる。HTTP は localhost か `--allow-http` のときだけ。
Uri checkServerUrl(String raw, {required bool allowHttp}) {
  final url = Uri.tryParse(raw.trim());
  if (url == null || !url.hasScheme || url.host.isEmpty) {
    throw AgentUsageError(
      '--to には https://admin.example.com の形で URL を指定してください: $raw',
    );
  }
  final local = {'localhost', '127.0.0.1', '::1', '[::1]'}.contains(url.host);
  if (url.scheme == 'http' && !local && !allowHttp) {
    throw AgentUsageError(
      'HTTP の URL には送りません（入っているソフトの一覧と端末トークンが平文で流れるため）: $raw\n'
      'HTTPS にするか、試すときだけ --allow-http を付けてください。',
    );
  }
  if (url.scheme != 'http' && url.scheme != 'https') {
    throw AgentUsageError('URL は http か https にしてください: $raw');
  }
  return url.path.endsWith('/') ? url : url.replace(path: '${url.path}/');
}

/// 使い方の誤り（終了コード 2）。
class AgentUsageError implements Exception {
  AgentUsageError(this.message);
  final String message;
}

/// admin の受付 API。
class AdminConnection {
  AdminConnection(this.base, {String? caCert}) : _client = _httpClient(caCert);

  final Uri base;
  final HttpClient _client;

  static HttpClient _httpClient(String? caCert) {
    if (caCert == null) {
      return HttpClient()..connectionTimeout = const Duration(seconds: 15);
    }
    final ctx = SecurityContext(withTrustedRoots: true);
    try {
      ctx.setTrustedCertificates(caCert);
    } on Object catch (e) {
      throw AgentUsageError('--ca-cert の証明書を読めませんでした（$caCert）: $e');
    }
    return HttpClient(context: ctx)
      ..connectionTimeout = const Duration(seconds: 15);
  }

  void close() => _client.close(force: true);

  Future<({int status, String body, Duration? retryAfter})> post(
    String path,
    Object json, {
    String? bearer,
    bool gzipBody = false,
  }) async {
    final uri = base.resolve(path);
    try {
      final req = await _client.postUrl(uri);
      req.headers.contentType = ContentType.json;
      req.headers.set(
        HttpHeaders.userAgentHeader,
        'version_checker/$agentVersion',
      );
      if (bearer != null) {
        req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $bearer');
      }
      var bytes = utf8.encode(jsonEncode(json)) as List<int>;
      if (gzipBody) {
        bytes = gzip.encode(bytes);
        req.headers.set(HttpHeaders.contentEncodingHeader, 'gzip');
      }
      req.contentLength = bytes.length;
      req.add(bytes);
      final res = await req.close().timeout(const Duration(minutes: 2));
      final body = await res.transform(utf8.decoder).join();
      final ra = int.tryParse(
        res.headers.value(HttpHeaders.retryAfterHeader) ?? '',
      );
      return (
        status: res.statusCode,
        body: body,
        retryAfter: ra == null ? null : Duration(seconds: ra),
      );
    } on SocketException catch (e) {
      throw AgentException('$uri に接続できませんでした: ${e.message}');
    } on HandshakeException catch (e) {
      throw AgentException(
        '$uri と HTTPS でつなげませんでした（社内の認証局なら --ca-cert を付けてください）: ${e.message}',
      );
    } on TimeoutException {
      throw AgentException('$uri から返事がありませんでした');
    } on HttpException catch (e) {
      throw AgentException('$uri: ${e.message}');
    }
  }
}

String _apiError(int status, String body) {
  final m = ApiError.tryParse(body)?.message;
  return 'HTTP $status ${m == null ? body : MessageCatalog.ja.render(m)}'
      .trim();
}

// ---------------------------------------------------------------- enroll

/// 端末を登録し、端末トークンを設定ファイルに保存する。
Future<AgentConfig> enroll({
  required AgentEnvironment env,
  required VersionBackend backend,
  required Uri server,
  required String enrollToken,
  String? caCert,
  bool allowHttp = false,
}) async {
  final prev = AgentConfig.load(env);
  // 登録し直しても同じ端末として扱われるよう、ID は最初に作ったものを使い続ける。
  final deviceId = prev?.deviceId ?? _newUuid(env.random);
  final host = await backend.host();
  final conn = AdminConnection(server, caCert: caCert);
  try {
    final r = await conn.post(
      'api/v1/enroll',
      EnrollRequest(
        enrollToken: enrollToken,
        deviceId: deviceId,
        host: host,
        agentVersion: agentVersion,
      ).toJson(),
    );
    if (r.status != 200) {
      throw AgentException('登録できませんでした: ${_apiError(r.status, r.body)}');
    }
    final res = EnrollResponse.fromJson(jsonDecode(r.body));
    final config = AgentConfig(
      server: server,
      deviceId: res.deviceId,
      deviceToken: res.deviceToken,
      reportInterval: res.reportInterval,
      caCert: caCert,
      allowHttp: allowHttp,
    );
    await config.save(env);
    // 前の登録先に送れなかったものは捨てる。
    if (File(env.statePath).existsSync()) File(env.statePath).deleteSync();
    return config;
  } finally {
    conn.close();
  }
}

String _newUuid(Random _) {
  final r = Random.secure();
  final b = [for (var i = 0; i < 16; i++) r.nextInt(256)];
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = [for (final x in b) x.toRadixString(16).padLeft(2, '0')].join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-'
      '${h.substring(16, 20)}-${h.substring(20)}';
}

// ---------------------------------------------------------------- report

/// 送った結果。
enum ReportOutcome { sent, skipped, dryRun }

/// 調べて admin に送る。送れなかったら保存して、次の回に同じ reportId で送り直す。
Future<ReportOutcome> report({
  required AgentEnvironment env,
  required Future<HostReport> Function() collect,
  required AgentConfig config,
  required StringSink out,
  bool dryRun = false,
  Duration jitter = Duration.zero,
}) async {
  final state = AgentState.load(env);
  if (!dryRun &&
      state.retryAfter != null &&
      env.now().isBefore(state.retryAfter!)) {
    out.writeln(
      '${state.retryAfter!.toLocal()} まで送らないよう admin に言われているので、今回は送りません',
    );
    return ReportOutcome.skipped;
  }
  if (!dryRun && jitter > Duration.zero) {
    // 全端末が同じ時刻に送らないよう、ランダムに待つ。
    await env.sleep(
      Duration(milliseconds: env.random.nextInt(jitter.inMilliseconds + 1)),
    );
  }
  final envelope = ReportEnvelope(
    reportId: _newUuid(env.random),
    deviceId: config.deviceId,
    agentVersion: agentVersion,
    sentAt: env.now(),
    host: await collect(),
  );
  if (dryRun) {
    out.writeln(const JsonEncoder.withIndent('  ').convert(envelope.toJson()));
    return ReportOutcome.dryRun;
  }
  final token = config.deviceToken;
  if (token == null) {
    throw AgentUsageError('まだ登録していません。先に version_checker enroll を実行してください');
  }

  final conn = AdminConnection(config.server, caCert: config.caCert);
  try {
    // 前に送れなかったものを先に送る（admin は同じ reportId を 2 回保存しない）。
    if (state.pending case final pending?) {
      final r = await _send(conn, token, pending, env);
      if (r == null) {
        await AgentState().save(env);
      } else {
        // 新しいレポートは前のものをすべて含むので、送り直すのは新しいほうだけでよい。
        r.keep
            ? await _keep(env, envelope, r.retryAfter)
            : await AgentState().save(env);
        throw AgentException('前に送れなかったレポートを送れませんでした: ${r.message}');
      }
    }
    final r = await _send(conn, token, envelope.toJson(), env);
    if (r != null) {
      if (r.keep) await _keep(env, envelope, r.retryAfter);
      throw AgentException('送れませんでした: ${r.message}');
    }
    await AgentState().save(env);
    out.writeln(
      '${config.server} に送りました（${envelope.host.packages.length} 件、reportId ${envelope.reportId}）',
    );
    return ReportOutcome.sent;
  } on AgentException {
    rethrow;
  } on Object {
    await _keep(env, envelope, null);
    rethrow;
  } finally {
    conn.close();
  }
}

/// 失敗なら理由を返す。[keep] は「同じものを後で送り直す意味があるか」。
Future<({String message, Duration? retryAfter, bool keep})?> _send(
  AdminConnection conn,
  String token,
  Map<String, Object?> json,
  AgentEnvironment env,
) async {
  final ({int status, String body, Duration? retryAfter}) r;
  try {
    r = await conn.post('api/v1/reports', json, bearer: token, gzipBody: true);
  } on AgentException catch (e) {
    return (message: e.message, retryAfter: null, keep: true);
  }
  if (r.status == 202 || r.status == 200) return null;
  final message = _apiError(r.status, r.body);
  if (r.status == 401) {
    return (
      message: '$message（端末が削除されたか、トークンが取り消されました。enroll し直してください）',
      retryAfter: null,
      keep: false,
    );
  }
  final retry = r.status == 429 || r.status == 503 || r.status >= 500;
  return (
    message: message,
    retryAfter: retry ? r.retryAfter : null,
    keep: retry,
  );
}

Future<void> _keep(
  AgentEnvironment env,
  ReportEnvelope e,
  Duration? retryAfter,
) => AgentState(
  pending: e.toJson(),
  retryAfter: retryAfter == null ? null : env.now().add(retryAfter),
).save(env);

// ---------------------------------------------------------------- agent install

const launchdLabel = 'dev.versionchecker.agent';
const systemdUnit = 'version-checker';
const windowsTask = r'VersionChecker\Agent';

/// 定期実行のために書くファイルと、動かすコマンド。
class AgentPlan {
  AgentPlan({
    required this.files,
    required this.commands,
    this.notes = const [],
  });

  final Map<String, String> files;
  final List<List<String>> commands;
  final List<String> notes;
}

String _xml(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

String _systemdQuote(String s) => RegExp(r'^[A-Za-z0-9_./:=@+-]+$').hasMatch(s)
    ? s
    : '"${s.replaceAll(r'\', r'\\').replaceAll('"', r'\"')}"';

String _windowsQuote(String s) => s.contains(' ') ? '"$s"' : s;

/// OS ごとの定期実行（launchd / systemd の user timer / タスク スケジューラ）の中身を作る。
AgentPlan agentInstallPlan({
  required AgentEnvironment env,
  required String executable,
  required Duration interval,
  required Duration jitter,
  required int uid,
  List<String> extraArgs = const [],
}) {
  final jitterArg = '${jitter.inMinutes}m';
  switch (env.os) {
    case 'macos':
      final args = [executable, 'report', '--jitter', jitterArg, ...extraArgs];
      final logDir = '${env.home}/Library/Logs/version_checker';
      final plist = '${env.home}/Library/LaunchAgents/$launchdLabel.plist';
      return AgentPlan(
        files: {
          plist:
              '''
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>$launchdLabel</string>
  <key>ProgramArguments</key>
  <array>
${args.map((a) => '    <string>${_xml(a)}</string>').join('\n')}
  </array>
  <key>StartInterval</key>
  <integer>${interval.inSeconds}</integer>
  <key>RunAtLoad</key>
  <true/>
  <key>ProcessType</key>
  <string>Background</string>
  <key>LowPriorityIO</key>
  <true/>
  <key>Nice</key>
  <integer>10</integer>
  <key>StandardOutPath</key>
  <string>${_xml(logDir)}/agent.log</string>
  <key>StandardErrorPath</key>
  <string>${_xml(logDir)}/agent.log</string>
</dict>
</plist>
''',
        },
        commands: [
          ['mkdir', '-p', logDir],
          ['launchctl', 'bootout', 'gui/$uid/$launchdLabel'],
          ['launchctl', 'bootstrap', 'gui/$uid', plist],
        ],
        notes: ['ログ: $logDir/agent.log'],
      );
    case 'windows':
      final tr = [
        _windowsQuote(executable),
        'report',
        '--jitter',
        jitterArg,
        ...extraArgs.map(_windowsQuote),
      ].join(' ');
      final hours = (interval.inMinutes / 60).ceil().clamp(1, 23);
      return AgentPlan(
        files: const {},
        commands: [
          [
            'schtasks',
            '/Create',
            '/F',
            '/SC',
            'HOURLY',
            '/MO',
            '$hours',
            '/TN',
            windowsTask,
            '/TR',
            tr,
          ],
        ],
        notes: ['タスク スケジューラの「$windowsTask」で $hours 時間ごとに動きます'],
      );
    default:
      final dir =
          '${env.env['XDG_CONFIG_HOME'] ?? '${env.home}/.config'}/systemd/user';
      final exec = [
        executable,
        'report',
        ...extraArgs,
      ].map(_systemdQuote).join(' ');
      return AgentPlan(
        files: {
          '$dir/$systemdUnit.service':
              '''
[Unit]
Description=version_checker: report installed software versions to admin
Wants=network-online.target
After=network-online.target

[Service]
Type=oneshot
ExecStart=$exec
Nice=10
IOSchedulingClass=idle
''',
          '$dir/$systemdUnit.timer':
              '''
[Unit]
Description=version_checker: report every ${interval.inMinutes} minutes

[Timer]
OnBootSec=5min
OnUnitActiveSec=${interval.inSeconds}s
RandomizedDelaySec=${jitter.inSeconds}s
Persistent=true

[Install]
WantedBy=timers.target
''',
        },
        commands: [
          ['systemctl', '--user', 'daemon-reload'],
          ['systemctl', '--user', 'enable', '--now', '$systemdUnit.timer'],
        ],
        notes: [
          'ログ: journalctl --user -u $systemdUnit.service',
          'ログインしていない間も動かすには: loginctl enable-linger \$USER（サーバーなど）',
        ],
      );
  }
}

AgentPlan agentUninstallPlan({
  required AgentEnvironment env,
  required int uid,
}) {
  switch (env.os) {
    case 'macos':
      final plist = '${env.home}/Library/LaunchAgents/$launchdLabel.plist';
      return AgentPlan(
        files: {plist: ''},
        commands: [
          ['launchctl', 'bootout', 'gui/$uid/$launchdLabel'],
        ],
      );
    case 'windows':
      return AgentPlan(
        files: const {},
        commands: [
          ['schtasks', '/Delete', '/F', '/TN', windowsTask],
        ],
      );
    default:
      final dir =
          '${env.env['XDG_CONFIG_HOME'] ?? '${env.home}/.config'}/systemd/user';
      return AgentPlan(
        files: {'$dir/$systemdUnit.service': '', '$dir/$systemdUnit.timer': ''},
        commands: [
          ['systemctl', '--user', 'disable', '--now', '$systemdUnit.timer'],
          ['systemctl', '--user', 'daemon-reload'],
        ],
      );
  }
}

/// [plan] を実行する。[remove] なら書く代わりにファイルを消す（コマンドの後で）。
Future<void> applyPlan(
  AgentEnvironment env,
  AgentPlan plan,
  StringSink out, {
  bool remove = false,
}) async {
  if (!remove) {
    for (final e in plan.files.entries) {
      Directory(File(e.key).parent.path).createSync(recursive: true);
      File(e.key).writeAsStringSync(e.value);
      out.writeln('書きました: ${e.key}');
    }
  }
  for (final c in plan.commands) {
    final r = await env.run(c.first, c.sublist(1));
    // launchctl bootout は、まだ入っていなければ失敗する（それでよい）。
    final optional = c.length > 1 && c[1] == 'bootout';
    if (r.exitCode != 0 && !optional) {
      throw AgentException(
        '${c.join(' ')} が失敗しました（終了コード ${r.exitCode}）\n${'${r.stderr}'.trim()}',
      );
    }
  }
  if (remove) {
    for (final path in plan.files.keys) {
      final f = File(path);
      if (f.existsSync()) {
        f.deleteSync();
        out.writeln('消しました: $path');
      }
    }
  }
  for (final n in plan.notes) {
    out.writeln(n);
  }
}

void printPlan(AgentPlan plan, StringSink out) {
  for (final e in plan.files.entries) {
    out.writeln('# ${e.key}');
    out.writeln(e.value);
  }
  for (final c in plan.commands) {
    out.writeln('\$ ${c.join(' ')}');
  }
  for (final n in plan.notes) {
    out.writeln('# $n');
  }
}
