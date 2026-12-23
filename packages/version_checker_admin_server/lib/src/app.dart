import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shelf_router/shelf_router.dart';
import 'package:shelf_static/shelf_static.dart';

import '../admin_api.dart';
import 'db.dart';
import 'ingest.dart';
import 'repo.dart';
import 'security.dart';

/// サーバーの設定（環境変数から読む。`bin/server.dart` を参照）。
class AdminConfig {
  const AdminConfig({
    required this.databaseUrl,
    this.host = '127.0.0.1',
    this.port = 8080,
    this.webDir,
    this.migrationsDir,
    this.tenantName = 'Default',
    this.ownerEmail,
    this.ownerPassword,
    this.enrollToken,
    this.reportInterval = const Duration(hours: 6),
    this.trustProxy = false,
    this.passwordIterations = defaultIterations,
    this.deviceRatePerHour = 12,
    this.tenantRatePerHour = 20000,
  });

  final String databaseUrl;
  final String host;
  final int port;

  /// 管理画面（Flutter Web の build/web）の場所。null なら API だけ。
  final String? webDir;
  final String? migrationsDir;

  /// 最初に作るテナントの名前（自分で立てる版はテナント 1 つ）。
  final String tenantName;

  /// 管理者が 1 人もいないときに作る owner。
  final String? ownerEmail;
  final String? ownerPassword;

  /// 起動時に入れておく登録トークン（MDM で配るときなど）。
  final String? enrollToken;

  /// 登録した端末にすすめる送信の間隔。
  final Duration reportInterval;

  /// 前にリバースプロキシ（Caddy）がいるなら true。X-Forwarded-For・X-Forwarded-Proto を信じる。
  final bool trustProxy;
  final int passwordIterations;
  final int deviceRatePerHour;
  final int tenantRatePerHour;

  factory AdminConfig.fromEnvironment(Map<String, String> env) {
    final url = env['ADMIN_DATABASE_URL'];
    if (url == null || url.isEmpty) {
      throw StateError(
        'ADMIN_DATABASE_URL is not set (e.g. postgres://vc:pass@localhost:5432/vc?sslmode=disable)',
      );
    }
    String? opt(String k) => (env[k] ?? '').isEmpty ? null : env[k];
    return AdminConfig(
      databaseUrl: url,
      host: opt('ADMIN_HOST') ?? '127.0.0.1',
      port: int.parse(opt('ADMIN_PORT') ?? '8080'),
      webDir: opt('ADMIN_WEB_DIR'),
      migrationsDir: opt('ADMIN_MIGRATIONS_DIR'),
      tenantName: opt('ADMIN_TENANT_NAME') ?? 'Default',
      ownerEmail: opt('ADMIN_OWNER_EMAIL'),
      ownerPassword: opt('ADMIN_OWNER_PASSWORD'),
      enrollToken: opt('ADMIN_ENROLL_TOKEN'),
      reportInterval: Duration(
        seconds: int.parse(opt('ADMIN_REPORT_INTERVAL_SECONDS') ?? '21600'),
      ),
      trustProxy: opt('ADMIN_TRUST_PROXY') == 'true',
      deviceRatePerHour: int.parse(opt('ADMIN_DEVICE_RATE_PER_HOUR') ?? '12'),
      tenantRatePerHour: int.parse(
        opt('ADMIN_TENANT_RATE_PER_HOUR') ?? '20000',
      ),
    );
  }
}

const _sessionCookie = 'vc_session';
const _sessionTtl = Duration(days: 7);
const _maxReportBytes = 32 * 1024 * 1024;
const _maxSmallBytes = 256 * 1024;

/// admin のサーバー。
///
/// | パス | 中身 |
/// | --- | --- |
/// | `GET /healthz` | 動いているか |
/// | `POST /api/v1/enroll` | 端末の登録（登録トークン） |
/// | `POST /api/v1/reports` | レポートの受け取り（端末トークン。`Content-Encoding: gzip` 可） |
/// | `/admin/api/...` | 管理画面の API（ログインの Cookie） |
/// | それ以外 | 管理画面（[AdminConfig.webDir]） |
class AdminServer {
  AdminServer(this.config, this.db, {void Function(String)? log})
    : _log = log ?? ((_) {}) {
    ingestor = Ingestor(db, log: _log);
    _deviceLimit = RateLimiter(
      capacity: config.deviceRatePerHour,
      per: const Duration(hours: 1),
    );
    _tenantLimit = RateLimiter(
      capacity: config.tenantRatePerHour,
      per: const Duration(hours: 1),
    );
  }

  final AdminConfig config;
  final Db db;
  final void Function(String) _log;
  late final Ingestor ingestor;
  late final RateLimiter _deviceLimit;
  late final RateLimiter _tenantLimit;
  final _enrollLimit = RateLimiter(capacity: 60, per: const Duration(hours: 1));
  final _loginLimit = RateLimiter(
    capacity: 10,
    per: const Duration(minutes: 15),
  );
  HttpServer? _http;
  Timer? _housekeeping;

  /// 自分で立てる版のテナント（最初のテナント）。
  late String defaultTenantId;

  /// DB の準備（移行・最初のテナントと owner）をして待ち受ける。
  Future<HttpServer> start() async {
    await db.ensureRlsApplies();
    final applied = await migrate(
      db,
      findMigrations(configured: config.migrationsDir),
    );
    for (final m in applied) {
      _log('applied migration $m');
    }
    await bootstrap();
    final server = await shelf_io.serve(handler, config.host, config.port);
    server.autoCompress = true;
    _http = server;
    _housekeeping = Timer.periodic(
      const Duration(hours: 1),
      (_) => unawaited(housekeeping()),
    );
    unawaited(housekeeping());
    return server;
  }

  Future<void> close() async {
    _housekeeping?.cancel();
    await _http?.close();
    await ingestor.drain();
  }

  /// 最初のテナントと owner、環境変数の登録トークンを用意する。
  Future<void> bootstrap() async {
    final tenants = await db.global(listTenants);
    if (tenants.isEmpty) {
      defaultTenantId = newUuid();
      await db.global(
        (tx) => createTenant(tx, defaultTenantId, config.tenantName),
      );
      _log('created tenant "${config.tenantName}" ($defaultTenantId)');
    } else {
      defaultTenantId = tenants.first.id;
    }
    await db.tenant(defaultTenantId, (tx) async {
      final repo = TenantRepo(tx, defaultTenantId);
      if (await repo.userCount() == 0) {
        final email = config.ownerEmail;
        final password = config.ownerPassword;
        if (email == null || password == null) {
          _log(
            'WARNING: there is no administrator yet. Set ADMIN_OWNER_EMAIL and '
            'ADMIN_OWNER_PASSWORD and restart to create the first owner.',
          );
        } else {
          await repo.createUser(
            email,
            hashPassword(password, iterations: config.passwordIterations),
            Role.owner,
          );
          await repo.audit('system', 'user.create', email);
          _log('created owner $email');
        }
      }
      if (config.enrollToken case final t?) {
        if (t.length < 24) {
          throw StateError('ADMIN_ENROLL_TOKEN must be at least 24 characters');
        }
        await repo.ensureEnrollToken(hashToken(t), 'ADMIN_ENROLL_TOKEN');
      }
    });
  }

  /// 期限切れのログインと、残す期間を過ぎたレポートを消す。
  Future<void> housekeeping() async {
    try {
      for (final t in await db.global(listTenants)) {
        final n = await db.tenant(t.id, (tx) async {
          final repo = TenantRepo(tx, t.id);
          await repo.deleteExpiredSessions();
          return repo.purgeOld();
        });
        if (n > 0) {
          _log('purged old reports of $n devices in ${t.settings.name}');
        }
      }
    } catch (e) {
      _log('housekeeping failed: $e');
    }
  }

  /// トークンの中のテナント。古い形（テナントの入っていないトークン）は最初のテナント。
  String _tenantOf(String token, TokenKind kind) =>
      tenantOfToken(token, kind) ?? defaultTenantId;

  late final Handler handler = const Pipeline()
      .addMiddleware(_errors)
      .addMiddleware(_securityHeaders)
      .addHandler(_router().call);

  Router _router() {
    final admin = Router()
      ..post('/login', _login)
      ..post('/logout', _logout)
      ..get('/me', _auth(Role.viewer, _me))
      ..get('/dashboard', _auth(Role.viewer, _dashboard))
      ..get('/devices', _auth(Role.viewer, _devices))
      ..get('/devices/<id>', _auth(Role.viewer, _device))
      ..delete('/devices/<id>', _auth(Role.admin, _deleteDevice))
      ..get('/packages', _auth(Role.viewer, _packages))
      ..get('/enroll-tokens', _auth(Role.admin, _enrollTokens))
      ..post('/enroll-tokens', _auth(Role.admin, _createEnrollToken))
      ..delete('/enroll-tokens/<id>', _auth(Role.admin, _revokeEnrollToken))
      ..get('/users', _auth(Role.owner, _users))
      ..post('/users', _auth(Role.owner, _createUser))
      ..delete('/users/<id>', _auth(Role.owner, _deleteUser))
      ..get('/settings', _auth(Role.viewer, _getSettings))
      ..put('/settings', _auth(Role.admin, _putSettings))
      ..get('/audit', _auth(Role.admin, _audit))
      ..all('/<rest|.*>', (Request r) => _error(404, Messages.notFound));

    final router = Router(notFoundHandler: _web())
      ..get('/healthz', (Request r) => Response.ok('ok'))
      ..post('/api/v1/enroll', _enroll)
      ..post('/api/v1/reports', _report)
      ..all('/api/<rest|.*>', (Request r) => _error(404, Messages.notFound))
      ..mount('/admin/api/', admin.call);
    return router;
  }

  // ------------------------------------------------------------ 共通

  static Response _json(Object? body, {int status = 200}) => Response(
    status,
    body: jsonEncode(body),
    headers: {
      'content-type': 'application/json; charset=utf-8',
      'cache-control': 'no-store',
    },
  );

  static Response _error(
    int status,
    Message m, {
    Map<String, String> headers = const {},
  }) => Response(
    status,
    body: jsonEncode(ApiError(m).toJson()),
    headers: {
      'content-type': 'application/json; charset=utf-8',
      'cache-control': 'no-store',
      ...headers,
    },
  );

  Middleware get _errors =>
      (inner) => (req) async {
        try {
          return await inner(req);
        } on _HttpError catch (e) {
          return _error(e.status, e.message, headers: e.headers);
        } catch (e, st) {
          _log('error on ${req.method} ${req.requestedUri.path}: $e\n$st');
          return _error(500, Messages.internalError('internal error'));
        }
      };

  Middleware get _securityHeaders =>
      (inner) => (req) async {
        final res = await inner(req);
        return res.change(
          headers: {
            'x-content-type-options': 'nosniff',
            'referrer-policy': 'no-referrer',
            'x-frame-options': 'DENY',
            // 管理画面は外のサーバーから何も読み込まない（フォントと CanvasKit も同じサーバーから）。
            'content-security-policy':
                "default-src 'self'; script-src 'self' 'wasm-unsafe-eval'; "
                "style-src 'self' 'unsafe-inline'; img-src 'self' data: blob:; "
                "font-src 'self' data:; connect-src 'self'; frame-ancestors 'none'; "
                "base-uri 'self'; form-action 'self'",
          },
        );
      };

  String _clientIp(Request req) {
    if (config.trustProxy) {
      final f = req.headers['x-forwarded-for'];
      if (f != null && f.isNotEmpty) return f.split(',').first.trim();
    }
    final info = req.context['shelf.io.connection_info'];
    return info is HttpConnectionInfo ? info.remoteAddress.address : 'unknown';
  }

  bool _isHttps(Request req) =>
      req.requestedUri.scheme == 'https' ||
      config.trustProxy && req.headers['x-forwarded-proto'] == 'https';

  /// 本文を読む。gzip なら解き、解いた後の大きさで [limit] を超えたら 413。
  Future<List<int>> _body(Request req, int limit) async {
    final gz = (req.headers['content-encoding'] ?? '').toLowerCase() == 'gzip';
    Stream<List<int>> stream = req.read().cast<List<int>>();
    if (gz) stream = stream.cast<List<int>>().transform(gzip.decoder);
    final out = BytesBuilder(copy: false);
    try {
      await for (final chunk in stream) {
        out.add(chunk);
        if (out.length > limit) throw _HttpError(413, Messages.payloadTooLarge);
      }
    } on FormatException {
      throw _HttpError(400, Messages.badRequest('broken gzip body'));
    }
    return out.takeBytes();
  }

  Future<Object?> _jsonBody(Request req, int limit) async {
    try {
      return jsonDecode(utf8.decode(await _body(req, limit)));
    } on FormatException catch (e) {
      throw _HttpError(400, Messages.badRequest('invalid JSON: ${e.message}'));
    }
  }

  T _read<T>(T Function() read) {
    try {
      return read();
    } on ProtocolFormatException catch (e) {
      throw _HttpError(400, Messages.badRequest('${e.path}: ${e.problem}'));
    }
  }

  String? _bearer(Request req) {
    final h = req.headers['authorization'];
    if (h == null || !h.startsWith('Bearer ')) return null;
    final t = h.substring(7).trim();
    return t.isEmpty ? null : t;
  }

  static _HttpError _limited(Duration wait, {bool busy = false}) {
    final s = (wait.inMilliseconds / 1000).ceil().clamp(1, 86400);
    return _HttpError(
      busy ? 503 : 429,
      busy ? Messages.serverBusy(s) : Messages.rateLimited(s),
      headers: {'retry-after': '$s'},
    );
  }

  // ------------------------------------------------------------ 受付（client 用）

  Future<Response> _enroll(Request req) async {
    if (_enrollLimit.take(_clientIp(req)) case final wait?) {
      throw _limited(wait);
    }
    final body = await _jsonBody(req, _maxSmallBytes);
    final e = _read(() => EnrollRequest.fromJson(body));
    if (!isUuid(e.deviceId)) {
      throw _HttpError(400, Messages.badRequest(r'$.deviceId: not a UUID'));
    }
    final tenant = _tenantOf(e.enrollToken, TokenKind.enroll);
    if (!await db.global((tx) => tenantExists(tx, tenant))) {
      throw _HttpError(401, Messages.invalidEnrollToken);
    }
    final deviceToken = newToken(TokenKind.device, tenant);
    final ok = await db.tenant(tenant, (tx) async {
      final repo = TenantRepo(tx, tenant);
      if (!await repo.useEnrollToken(hashToken(e.enrollToken))) return false;
      await repo.enrollDevice(
        id: e.deviceId.toLowerCase(),
        tokenHash: hashToken(deviceToken),
        host: e.host,
        agentVersion: e.agentVersion,
      );
      await repo.audit(
        'device',
        'device.enroll',
        '${e.host.hostname} (${e.deviceId})',
      );
      return true;
    });
    if (!ok) throw _HttpError(401, Messages.invalidEnrollToken);
    _log('enrolled ${e.host.hostname} (${e.deviceId})');
    return _json(
      EnrollResponse(
        deviceId: e.deviceId.toLowerCase(),
        deviceToken: deviceToken,
        reportInterval: config.reportInterval,
      ).toJson(),
    );
  }

  Future<Response> _report(Request req) async {
    final token = _bearer(req);
    if (token == null) throw _HttpError(401, Messages.invalidToken);
    final tenant = _tenantOf(token, TokenKind.device);
    final deviceId = await db.tenant(
      tenant,
      (tx) => TenantRepo(tx, tenant).deviceIdByToken(hashToken(token)),
    );
    if (deviceId == null) throw _HttpError(401, Messages.invalidToken);
    if (_deviceLimit.take(deviceId) case final wait?) throw _limited(wait);
    if (_tenantLimit.take(tenant) case final wait?) throw _limited(wait);
    final body = await _jsonBody(req, _maxReportBytes);
    final envelope = _read(() => ReportEnvelope.fromJson(body));
    if (envelope.deviceId.toLowerCase() != deviceId) {
      throw _HttpError(403, Messages.deviceMismatch);
    }
    if (!isUuid(envelope.reportId)) {
      throw _HttpError(400, Messages.badRequest(r'$.reportId: not a UUID'));
    }
    final normalized = ReportEnvelope(
      schemaVersion: envelope.schemaVersion,
      reportId: envelope.reportId.toLowerCase(),
      deviceId: deviceId,
      agentVersion: envelope.agentVersion,
      sentAt: envelope.sentAt,
      host: envelope.host,
    );
    if (!ingestor.offer(tenant, normalized)) {
      throw _limited(const Duration(seconds: 30), busy: true);
    }
    return _json({
      'accepted': true,
      'reportId': normalized.reportId,
    }, status: 202);
  }

  // ------------------------------------------------------------ ログイン

  Future<Response> _login(Request req) async {
    _requireAjax(req);
    final body = await _jsonBody(req, _maxSmallBytes);
    final r = _read(() => JsonReader.of(body));
    final email = _read(() => r.string('email')).trim();
    final password = _read(() => r.string('password'));
    if (_loginLimit.take('${_clientIp(req)} ${email.toLowerCase()}')
        case final wait?) {
      throw _limited(wait);
    }
    final tenant = defaultTenantId;
    final found = await db.tenant(
      tenant,
      (tx) => TenantRepo(tx, tenant).userByEmail(email),
    );
    // メールアドレスが無いときも同じだけ時間をかける（あるかどうかを悟らせない）。
    final ok = verifyPassword(password, found?.hash ?? _dummyHash);
    if (found == null || !ok) throw _HttpError(401, Messages.loginFailed);
    final token = newToken(TokenKind.session, tenant);
    final settings = await db.tenant(tenant, (tx) async {
      final repo = TenantRepo(tx, tenant);
      await repo.createSession(
        hashToken(token),
        found.id,
        DateTime.now().add(_sessionTtl),
      );
      await repo.audit(email, 'login');
      return repo.settings();
    });
    final cookie = [
      '$_sessionCookie=$token',
      'Path=/',
      'HttpOnly',
      'SameSite=Strict',
      'Max-Age=${_sessionTtl.inSeconds}',
      if (_isHttps(req)) 'Secure',
    ].join('; ');
    return _json(
      Me(email: email, role: found.role, tenantName: settings.name).toJson(),
    ).change(headers: {'set-cookie': cookie});
  }

  late final String _dummyHash = hashPassword(
    newUuid(),
    iterations: config.passwordIterations,
  );

  Future<Response> _logout(Request req) async {
    _requireAjax(req);
    final token = _cookie(req, _sessionCookie);
    if (token != null) {
      final tenant = _tenantOf(token, TokenKind.session);
      await db.tenant(
        tenant,
        (tx) => TenantRepo(tx, tenant).deleteSession(hashToken(token)),
      );
    }
    return _json({'ok': true}).change(
      headers: {
        'set-cookie':
            '$_sessionCookie=; Path=/; HttpOnly; SameSite=Strict; Max-Age=0',
      },
    );
  }

  static String? _cookie(Request req, String name) {
    for (final part in (req.headers['cookie'] ?? '').split(';')) {
      final i = part.indexOf('=');
      if (i > 0 && part.substring(0, i).trim() == name) {
        return part.substring(i + 1).trim();
      }
    }
    return null;
  }

  /// 状態を変える要求には、管理画面が付ける `X-Requested-With` を求める。
  /// ほかのサイトのページからは、この見出しを付けて送れない（CSRF よけ）。
  static void _requireAjax(Request req) {
    if (req.method != 'GET' && req.headers['x-requested-with'] != 'admin-web') {
      throw _HttpError(403, Messages.forbidden);
    }
  }

  Handler _auth(
    Role need,
    Future<Response> Function(Request req, TenantRepo repo, SessionUser user)
    fn,
  ) => (Request req) async {
    _requireAjax(req);
    final token = _cookie(req, _sessionCookie);
    if (token == null) throw _HttpError(401, Messages.loginRequired);
    final tenant = _tenantOf(token, TokenKind.session);
    // 本文はトランザクションを始める前に読んでおく（遅い送り手に接続を握らせない）。
    final body = req.method == 'POST' || req.method == 'PUT'
        ? await _jsonBody(req, _maxSmallBytes)
        : null;
    final withBody = req.change(context: {'vc.body': body});
    return db.tenant(tenant, (tx) async {
      final repo = TenantRepo(tx, tenant);
      final user = await repo.sessionUser(hashToken(token));
      if (user == null) throw _HttpError(401, Messages.loginRequired);
      if (!user.role.atLeast(need)) throw _HttpError(403, Messages.forbidden);
      return fn(withBody, repo, user);
    });
  };

  // ------------------------------------------------------------ 管理画面

  Future<Response> _me(Request req, TenantRepo repo, SessionUser u) async =>
      _json(
        Me(
          email: u.email,
          role: u.role,
          tenantName: (await repo.settings()).name,
        ).toJson(),
      );

  Future<Response> _dashboard(
    Request req,
    TenantRepo repo,
    SessionUser u,
  ) async => _json((await repo.dashboard()).toJson());

  static int _int(Request req, String key, int fallback) =>
      int.tryParse(req.url.queryParameters[key] ?? '') ?? fallback;

  static T _enum<T extends Enum>(
    Request req,
    String key,
    List<T> values,
    T fallback,
  ) {
    final v = req.url.queryParameters[key];
    return values.where((e) => e.name == v).firstOrNull ?? fallback;
  }

  Future<Response> _devices(Request req, TenantRepo repo, SessionUser u) async {
    final q = req.url.queryParameters;
    final page = await repo.devices(
      query: q['q'] ?? '',
      os: q['os'],
      filter: _enum(req, 'filter', DeviceFilter.values, DeviceFilter.all),
      sort: _enum(req, 'sort', DeviceSort.values, DeviceSort.hostname),
      descending: q['order'] == 'desc',
      page: _int(req, 'page', 1),
      pageSize: _int(req, 'pageSize', 50),
    );
    return _json(page.toJson((d) => d.toJson()));
  }

  static String _uuidParam(Request req) {
    final id = (req.params['id'] ?? '').toLowerCase();
    if (!isUuid(id)) throw _HttpError(404, Messages.notFound);
    return id;
  }

  Future<Response> _device(Request req, TenantRepo repo, SessionUser u) async {
    final d = await repo.device(_uuidParam(req));
    if (d == null) throw _HttpError(404, Messages.notFound);
    return _json(d.toJson());
  }

  Future<Response> _deleteDevice(
    Request req,
    TenantRepo repo,
    SessionUser u,
  ) async {
    final id = _uuidParam(req);
    final d = await repo.device(id);
    if (d == null || !await repo.deleteDevice(id)) {
      throw _HttpError(404, Messages.notFound);
    }
    await repo.audit(u.email, 'device.delete', '${d.device.hostname} ($id)');
    return _json({'ok': true});
  }

  Future<Response> _packages(
    Request req,
    TenantRepo repo,
    SessionUser u,
  ) async {
    final q = req.url.queryParameters;
    final v = q['version'] ?? '';
    final cond = v.trim().isEmpty ? null : VersionCondition.tryParse(v);
    if (v.trim().isNotEmpty && cond == null) {
      throw _HttpError(400, Messages.badRequest('version: $v'));
    }
    final page = await repo.searchPackages(
      name: q['name'] ?? '',
      exact: q['exact'] == 'true',
      version: cond,
      status: q['status'] ?? '',
      vuln: q['vuln'] ?? '',
      sourceId: q['source'],
      page: _int(req, 'page', 1),
      pageSize: _int(req, 'pageSize', 50),
    );
    return _json(page.toJson((p) => p.toJson()));
  }

  Future<Response> _enrollTokens(
    Request req,
    TenantRepo repo,
    SessionUser u,
  ) async => _json([for (final t in await repo.enrollTokens()) t.toJson()]);

  Future<Response> _createEnrollToken(
    Request req,
    TenantRepo repo,
    SessionUser u,
  ) async {
    final r = _read(() => JsonReader.of(_jsonBodySync(req)));
    final label = (_read(() => r.optString('label')) ?? '').trim();
    final days = _read(() => r.optInt('expiresInDays'));
    final token = newToken(TokenKind.enroll, repo.tenantId);
    final info = await repo.createEnrollToken(
      hash: hashToken(token),
      label: label,
      createdBy: u.email,
      expiresAt: days == null || days <= 0
          ? null
          : DateTime.now().add(Duration(days: days)),
    );
    await repo.audit(
      u.email,
      'enrollToken.create',
      label.isEmpty ? info.id : label,
    );
    return _json(
      NewEnrollToken(info: info, token: token).toJson(),
      status: 201,
    );
  }

  Future<Response> _revokeEnrollToken(
    Request req,
    TenantRepo repo,
    SessionUser u,
  ) async {
    final id = _uuidParam(req);
    if (!await repo.revokeEnrollToken(id)) {
      throw _HttpError(404, Messages.notFound);
    }
    await repo.audit(u.email, 'enrollToken.revoke', id);
    return _json({'ok': true});
  }

  Future<Response> _users(Request req, TenantRepo repo, SessionUser u) async =>
      _json([for (final x in await repo.users()) x.toJson()]);

  Future<Response> _createUser(
    Request req,
    TenantRepo repo,
    SessionUser u,
  ) async {
    final r = _read(() => JsonReader.of(_jsonBodySync(req)));
    final email = _read(() => r.string('email')).trim();
    final password = _read(() => r.string('password'));
    final role = Role.parse(_read(() => r.string('role')));
    if (!email.contains('@') || email.length > 254) {
      throw _HttpError(400, Messages.badRequest('email'));
    }
    if (password.length < 10) {
      throw _HttpError(
        400,
        Messages.badRequest('password: at least 10 characters'),
      );
    }
    final user = await repo.createUser(
      email,
      hashPassword(password, iterations: config.passwordIterations),
      role,
    );
    if (user == null) throw _HttpError(409, Messages.emailTaken);
    await repo.audit(u.email, 'user.create', '$email (${role.name})');
    return _json(user.toJson(), status: 201);
  }

  Future<Response> _deleteUser(
    Request req,
    TenantRepo repo,
    SessionUser u,
  ) async {
    final id = _uuidParam(req);
    final users = await repo.users();
    final target = users.where((x) => x.id == id).firstOrNull;
    if (target == null) throw _HttpError(404, Messages.notFound);
    if (target.role == Role.owner &&
        users.where((x) => x.role == Role.owner).length <= 1) {
      throw _HttpError(409, Messages.lastOwner);
    }
    await repo.deleteUser(id);
    await repo.audit(u.email, 'user.delete', target.email);
    return _json({'ok': true});
  }

  Future<Response> _getSettings(
    Request req,
    TenantRepo repo,
    SessionUser u,
  ) async => _json((await repo.settings()).toJson());

  Future<Response> _putSettings(
    Request req,
    TenantRepo repo,
    SessionUser u,
  ) async {
    final s = _read(() => TenantSettings.fromJson(_jsonBodySync(req)));
    if (s.name.trim().isEmpty ||
        s.staleAfterHours < 1 ||
        s.staleAfterHours > 24 * 365 ||
        s.retentionDays < 1 ||
        s.retentionDays > 3650) {
      throw _HttpError(400, Messages.badRequest('settings out of range'));
    }
    await repo.updateSettings(s);
    await repo.audit(
      u.email,
      'settings.update',
      'stale=${s.staleAfterHours}h retention=${s.retentionDays}d',
    );
    return _json(s.toJson());
  }

  Future<Response> _audit(Request req, TenantRepo repo, SessionUser u) async =>
      _json([for (final e in await repo.auditLog()) e.toJson()]);

  /// [_auth] の中（トランザクションの中）で本文を読むため、先に読んでおいた本文を使う。
  Object? _jsonBodySync(Request req) => req.context['vc.body'];

  // ------------------------------------------------------------ 管理画面のファイル

  Handler _web() {
    final dir = config.webDir;
    if (dir == null || !Directory(dir).existsSync()) {
      return (Request req) => _error(404, Messages.notFound);
    }
    final files = createStaticHandler(dir, defaultDocument: 'index.html');
    final index = File('$dir/index.html');
    return (Request req) async {
      if (req.method != 'GET' && req.method != 'HEAD') {
        return _error(404, Messages.notFound);
      }
      final res = await files(req);
      if (res.statusCode != 404) {
        // index.html と service worker は毎回確かめる（新しい版にすぐ切り替わるように）。
        final p = req.url.path;
        final noCache =
            p.isEmpty ||
            p == 'index.html' ||
            p.endsWith('flutter_service_worker.js');
        return noCache
            ? res.change(headers: {'cache-control': 'no-cache'})
            : res;
      }
      // 画面の URL（/devices/... など）は index.html を返す。
      return Response.ok(
        index.openRead(),
        headers: {
          'content-type': 'text/html; charset=utf-8',
          'cache-control': 'no-cache',
        },
      );
    };
  }
}

class _HttpError implements Exception {
  _HttpError(this.status, this.message, {this.headers = const {}});

  final int status;
  final Message message;
  final Map<String, String> headers;
}
