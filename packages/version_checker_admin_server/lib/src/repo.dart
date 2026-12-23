import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:postgres/postgres.dart' hide Severity;

import '../admin_api.dart';
import 'security.dart';

/// テナント（RLS の外の表）。
class TenantRow {
  const TenantRow(this.id, this.settings);

  final String id;
  final TenantSettings settings;
}

TenantSettings _settings(Map<String, dynamic> m) => TenantSettings(
  name: m['name'] as String,
  staleAfterHours: m['stale_after_hours'] as int,
  retentionDays: m['retention_days'] as int,
);

Future<List<TenantRow>> listTenants(Session s) async => [
  for (final r in await s.execute(
    'SELECT id, name, stale_after_hours, retention_days FROM tenants ORDER BY created_at',
  ))
    TenantRow(r[0] as String, _settings(r.toColumnMap())),
];

Future<void> createTenant(Session s, String id, String name) => s.execute(
  Sql.named('INSERT INTO tenants (id, name) VALUES (@id, @name)'),
  parameters: {'id': id, 'name': name},
);

Future<bool> tenantExists(Session s, String id) async => (await s.execute(
  Sql.named('SELECT 1 FROM tenants WHERE id = @id:uuid'),
  parameters: {'id': id},
)).isNotEmpty;

/// ログインした管理者。
class SessionUser {
  const SessionUser({
    required this.tenantId,
    required this.userId,
    required this.email,
    required this.role,
  });

  final String tenantId;
  final String userId;
  final String email;
  final Role role;
}

/// 1 つのテナントの中の読み書き。[Db.tenant] のトランザクションの中で作る。
class TenantRepo {
  TenantRepo(this.tx, this.tenantId);

  final TxSession tx;
  final String tenantId;

  /// [params] のうち SQL に出てくるものだけを渡す（余分な引数は postgres が断るため）。
  Future<Result> _q(String sql, [Map<String, Object?> params = const {}]) {
    final all = {'tenant': tenantId, ...params};
    return tx.execute(
      Sql.named(sql),
      parameters: {
        for (final e in all.entries)
          if (RegExp('@${e.key}(?![A-Za-z0-9_])').hasMatch(sql)) e.key: e.value,
      },
    );
  }

  // ------------------------------------------------------------ 設定

  Future<TenantSettings> settings() async {
    final r = await _q(
      'SELECT name, stale_after_hours, retention_days FROM tenants WHERE id = @tenant:uuid',
    );
    return _settings(r.first.toColumnMap());
  }

  Future<void> updateSettings(TenantSettings s) => _q(
    'UPDATE tenants SET name = @name, stale_after_hours = @stale, retention_days = @ret '
    'WHERE id = @tenant:uuid',
    {'name': s.name, 'stale': s.staleAfterHours, 'ret': s.retentionDays},
  );

  // ------------------------------------------------------------ 管理者

  Future<int> userCount() async =>
      (await _q('SELECT count(*) FROM users')).first[0] as int;

  Future<({String id, String hash, Role role})?> userByEmail(
    String email,
  ) async {
    final r = await _q(
      'SELECT id, password_hash, role FROM users WHERE lower(email) = lower(@email)',
      {'email': email},
    );
    if (r.isEmpty) return null;
    return (
      id: r.first[0] as String,
      hash: r.first[1] as String,
      role: Role.parse(r.first[2] as String),
    );
  }

  /// メールアドレスが使われていれば false。
  Future<UserInfo?> createUser(
    String email,
    String passwordHash,
    Role role,
  ) async {
    final id = newUuid();
    final r = await _q(
      'INSERT INTO users (tenant_id, id, email, password_hash, role) '
      'VALUES (@tenant, @id, @email, @hash, @role) '
      'ON CONFLICT (tenant_id, email) DO NOTHING RETURNING created_at',
      {
        'id': id,
        'email': email.trim(),
        'hash': passwordHash,
        'role': role.name,
      },
    );
    if (r.isEmpty) return null;
    return UserInfo(
      id: id,
      email: email.trim(),
      role: role,
      createdAt: r.first[0] as DateTime,
    );
  }

  Future<List<UserInfo>> users() async => [
    for (final r in await _q(
      'SELECT id, email, role, created_at FROM users ORDER BY created_at',
    ))
      UserInfo(
        id: r[0] as String,
        email: r[1] as String,
        role: Role.parse(r[2] as String),
        createdAt: r[3] as DateTime,
      ),
  ];

  Future<UserInfo?> user(String id) async =>
      (await users()).where((u) => u.id == id).firstOrNull;

  Future<bool> deleteUser(String id) async =>
      (await _q('DELETE FROM users WHERE id = @id:uuid', {
        'id': id,
      })).affectedRows >
      0;

  Future<void> setRole(String id, Role role) => _q(
    'UPDATE users SET role = @role WHERE id = @id:uuid',
    {'id': id, 'role': role.name},
  );

  // ------------------------------------------------------------ ログイン

  Future<void> createSession(Uint8List hash, String userId, DateTime expires) =>
      _q(
        'INSERT INTO sessions (tenant_id, token_hash, user_id, expires_at) '
        'VALUES (@tenant, @hash, @user, @exp)',
        {'hash': hash, 'user': userId, 'exp': expires},
      );

  Future<SessionUser?> sessionUser(Uint8List hash) async {
    final r = await _q(
      'SELECT u.id, u.email, u.role FROM sessions s '
      'JOIN users u ON u.tenant_id = s.tenant_id AND u.id = s.user_id '
      'WHERE s.token_hash = @hash AND s.expires_at > now()',
      {'hash': hash},
    );
    if (r.isEmpty) return null;
    return SessionUser(
      tenantId: tenantId,
      userId: r.first[0] as String,
      email: r.first[1] as String,
      role: Role.parse(r.first[2] as String),
    );
  }

  Future<void> deleteSession(Uint8List hash) =>
      _q('DELETE FROM sessions WHERE token_hash = @hash', {'hash': hash});

  Future<void> deleteExpiredSessions() =>
      _q('DELETE FROM sessions WHERE expires_at < now()');

  // ------------------------------------------------------------ 登録トークン

  static const _tokenColumns =
      'id, label, coalesce(created_by, \'\'), created_at, expires_at, revoked_at, used_count, last_used_at';

  EnrollTokenInfo _token(ResultRow r) => EnrollTokenInfo(
    id: r[0] as String,
    label: r[1] as String,
    createdBy: r[2] as String,
    createdAt: r[3] as DateTime,
    expiresAt: r[4] as DateTime?,
    revokedAt: r[5] as DateTime?,
    usedCount: r[6] as int,
    lastUsedAt: r[7] as DateTime?,
  );

  Future<EnrollTokenInfo> createEnrollToken({
    required Uint8List hash,
    required String label,
    required String createdBy,
    DateTime? expiresAt,
  }) async {
    final r = await _q(
      'INSERT INTO enroll_tokens (tenant_id, id, token_hash, label, created_by, expires_at) '
      'VALUES (@tenant, @id, @hash, @label, @by, @exp) RETURNING $_tokenColumns',
      {
        'id': newUuid(),
        'hash': hash,
        'label': label,
        'by': createdBy,
        'exp': expiresAt,
      },
    );
    return _token(r.first);
  }

  Future<List<EnrollTokenInfo>> enrollTokens() async => [
    for (final r in await _q(
      'SELECT $_tokenColumns FROM enroll_tokens ORDER BY created_at DESC',
    ))
      _token(r),
  ];

  Future<bool> revokeEnrollToken(String id) async =>
      (await _q(
        'UPDATE enroll_tokens SET revoked_at = now() WHERE id = @id:uuid AND revoked_at IS NULL',
        {'id': id},
      )).affectedRows >
      0;

  /// 使える登録トークンなら、使った回数を数えて true。
  Future<bool> useEnrollToken(Uint8List hash) async =>
      (await _q(
        'UPDATE enroll_tokens SET used_count = used_count + 1, last_used_at = now() '
        'WHERE token_hash = @hash AND revoked_at IS NULL '
        'AND (expires_at IS NULL OR expires_at > now())',
        {'hash': hash},
      )).affectedRows >
      0;

  /// 起動時の環境変数で渡された登録トークンを入れる（あれば何もしない）。
  Future<void> ensureEnrollToken(Uint8List hash, String label) => _q(
    'INSERT INTO enroll_tokens (tenant_id, id, token_hash, label, created_by) '
    'VALUES (@tenant, @id, @hash, @label, \'ADMIN_ENROLL_TOKEN\') '
    'ON CONFLICT (token_hash) DO NOTHING',
    {'id': newUuid(), 'hash': hash, 'label': label},
  );

  // ------------------------------------------------------------ 端末

  /// 登録する。同じ ID の端末があれば、トークンとホストの情報を入れ替える（登録し直し）。
  Future<void> enrollDevice({
    required String id,
    required Uint8List tokenHash,
    required HostInfo host,
    required String agentVersion,
  }) => _q(
    'INSERT INTO devices (tenant_id, id, token_hash, hostname, os, os_version, agent_version) '
    'VALUES (@tenant, @id, @hash, @hostname, @os, @osv, @agent) '
    'ON CONFLICT (tenant_id, id) DO UPDATE SET token_hash = excluded.token_hash, '
    'hostname = excluded.hostname, os = excluded.os, os_version = excluded.os_version, '
    'agent_version = excluded.agent_version',
    {
      'id': id,
      'hash': tokenHash,
      'hostname': host.hostname,
      'os': host.os.name,
      'osv': host.osVersion,
      'agent': agentVersion,
    },
  );

  Future<String?> deviceIdByToken(Uint8List hash) async {
    final r = await _q('SELECT id FROM devices WHERE token_hash = @hash', {
      'hash': hash,
    });
    return r.isEmpty ? null : r.first[0] as String;
  }

  Future<bool> deleteDevice(String id) async =>
      (await _q('DELETE FROM devices WHERE id = @id:uuid', {
        'id': id,
      })).affectedRows >
      0;

  /// レポートを保存する。同じ reportId の 2 回目は捨て、中身が前回と同じなら時刻だけを更新する。
  Future<SaveResult> saveReport(ReportEnvelope e) async {
    final cur = await _q(
      'SELECT last_report_id, content_hash FROM devices WHERE id = @id:uuid FOR UPDATE',
      {'id': e.deviceId},
    );
    if (cur.isEmpty) return SaveResult.unknownDevice;
    if (cur.first[0] == e.reportId) return SaveResult.duplicate;
    final hash = contentHash(e.host);
    final h = e.host;
    final common = {
      'id': e.deviceId,
      'rid': e.reportId,
      'agent': e.agentVersion,
      'hostname': h.hostname,
      'os': h.os.name,
      'osv': h.osVersion,
    };
    final prev = cur.first[1] as List<int>?;
    if (prev != null && constantTimeEquals(prev, hash)) {
      await _q(
        'UPDATE devices SET last_report_at = now(), last_report_id = @rid:uuid, '
        'agent_version = @agent, hostname = @hostname, os = @os, os_version = @osv '
        'WHERE id = @id:uuid',
        common,
      );
      await _q(
        'UPDATE device_reports SET report_id = @rid:uuid, received_at = now() '
        'WHERE device_id = @id:uuid',
        common,
      );
      return SaveResult.unchanged;
    }

    await _q('DELETE FROM device_packages WHERE device_id = @id:uuid', common);
    await _q('DELETE FROM device_vulns WHERE device_id = @id:uuid', common);

    final pkgs = [
      for (final s in h.sources)
        for (final p in s.packages) (s.source.id, p),
    ];
    if (pkgs.isNotEmpty) {
      await _q(
        'INSERT INTO device_packages (tenant_id, device_id, source_id, name, installed, '
        'latest, status, vuln_count, max_severity) '
        'SELECT @tenant, @id::uuid, s, n, i, NULLIF(l, \'\'), st, vc, NULLIF(sev, \'\') '
        'FROM unnest(@src::text[], @name::text[], @inst::text[], @latest::text[], '
        '@status::text[], @vc::int4[], @sev::text[]) AS t(s, n, i, l, st, vc, sev)',
        {
          ...common,
          'src': [for (final (s, _) in pkgs) s],
          'name': [for (final (_, p) in pkgs) p.name],
          'inst': [for (final (_, p) in pkgs) p.installed],
          'latest': [for (final (_, p) in pkgs) p.latest ?? ''],
          'status': [for (final (_, p) in pkgs) p.status.name],
          'vc': [for (final (_, p) in pkgs) p.vulns.length],
          'sev': [for (final (_, p) in pkgs) maxSeverity(p.vulns)?.name ?? ''],
        },
      );
    }
    final vulns = [
      for (final (s, p) in pkgs)
        for (final v in p.vulns) (s, p.name, v),
    ];
    if (vulns.isNotEmpty) {
      await _q(
        'INSERT INTO device_vulns (tenant_id, device_id, source_id, package_name, vuln_id, '
        'aliases, severity) '
        'SELECT @tenant, @id::uuid, s, n, v, '
        'CASE WHEN a = \'\' THEN \'{}\'::text[] ELSE string_to_array(a, \' \') END, sev '
        'FROM unnest(@src::text[], @name::text[], @vid::text[], @aliases::text[], '
        '@sev::text[]) AS t(s, n, v, a, sev)',
        {
          ...common,
          'src': [for (final (s, _, _) in vulns) s],
          'name': [for (final (_, n, _) in vulns) n],
          'vid': [for (final (_, _, v) in vulns) v.id],
          'aliases': [
            for (final (_, _, v) in vulns)
              v.aliases.map((a) => a.toUpperCase()).join(' '),
          ],
          'sev': [for (final (_, _, v) in vulns) v.severity.name],
        },
      );
    }

    int count(PackageStatus st) => pkgs.where((e) => e.$2.status == st).length;
    int sev(Severity s) => vulns.where((v) => v.$3.severity == s).length;
    await _q(
      'UPDATE devices SET last_report_at = now(), last_report_id = @rid:uuid, '
      'content_hash = @hash, agent_version = @agent, hostname = @hostname, os = @os, '
      'os_version = @osv, package_count = @pc, outdated_count = @out, eol_count = @eol, '
      'unknown_count = @unk, vuln_count = @vc, vuln_critical = @crit, vuln_high = @high, '
      'vuln_medium = @med, vuln_low = @low, failed_sources = @failed WHERE id = @id:uuid',
      {
        ...common,
        'hash': hash,
        'pc': pkgs.length,
        'out': count(PackageStatus.outdated),
        'eol': count(PackageStatus.endOfLife),
        'unk': count(PackageStatus.unknown),
        'vc': vulns.length,
        'crit': sev(Severity.critical),
        'high': sev(Severity.high),
        'med': sev(Severity.medium),
        'low': sev(Severity.low),
        'failed': h.sources.where((s) => !s.ok).length,
      },
    );
    await _q(
      'INSERT INTO device_reports (tenant_id, device_id, report_id, schema_version, host) '
      'VALUES (@tenant, @id::uuid, @rid::uuid, @sv, CAST(@host AS jsonb)) '
      'ON CONFLICT (tenant_id, device_id) DO UPDATE SET report_id = excluded.report_id, '
      'schema_version = excluded.schema_version, received_at = now(), host = excluded.host',
      {...common, 'sv': e.schemaVersion, 'host': jsonEncode(h.toJson())},
    );
    return SaveResult.saved;
  }

  static const _deviceColumns =
      'id, hostname, os, os_version, agent_version, enrolled_at, last_report_at, '
      'package_count, outdated_count, eol_count, unknown_count, vuln_count, '
      'vuln_critical, vuln_high, vuln_medium, vuln_low, failed_sources';

  /// テナントの中で一番新しい agent の版。
  Future<String?> newestAgent() async {
    final versions = [
      for (final r in await _q(
        'SELECT DISTINCT agent_version FROM devices WHERE agent_version <> \'\'',
      ))
        r[0] as String,
    ];
    if (versions.isEmpty) return null;
    versions.sort(compareVersions);
    return versions.last;
  }

  DeviceSummary _device(ResultRow r, int staleHours, String? newest) {
    final last = r[6] as DateTime?;
    final agent = r[4] as String;
    return DeviceSummary(
      id: r[0] as String,
      hostname: r[1] as String,
      os: r[2] as String,
      osVersion: r[3] as String,
      agentVersion: agent,
      agentOutdated:
          newest != null &&
          agent.isNotEmpty &&
          compareVersions(agent, newest) < 0,
      enrolledAt: r[5] as DateTime,
      lastReportAt: last,
      stale:
          last == null ||
          DateTime.now().difference(last) > Duration(hours: staleHours),
      packageCount: r[7] as int,
      outdated: r[8] as int,
      eol: r[9] as int,
      unknown: r[10] as int,
      vulns: r[11] as int,
      vulnCritical: r[12] as int,
      vulnHigh: r[13] as int,
      vulnMedium: r[14] as int,
      vulnLow: r[15] as int,
      failedSources: r[16] as int,
    );
  }

  Future<ResultPage<DeviceSummary>> devices({
    String query = '',
    String? os,
    DeviceFilter filter = DeviceFilter.all,
    DeviceSort sort = DeviceSort.hostname,
    bool descending = false,
    int page = 1,
    int pageSize = 50,
  }) async {
    final s = await settings();
    final where = <String>['true'];
    final params = <String, Object?>{'stale': s.staleAfterHours};
    if (query.trim().isNotEmpty) {
      where.add('lower(hostname) LIKE @q');
      params['q'] = '%${_escapeLike(query.trim().toLowerCase())}%';
    }
    if (os != null && os.isNotEmpty) {
      where.add('os = @os');
      params['os'] = os;
    }
    where.add(switch (filter) {
      DeviceFilter.all => 'true',
      DeviceFilter.attention =>
        '(outdated_count > 0 OR eol_count > 0 OR vuln_count > 0)',
      DeviceFilter.outdated => 'outdated_count > 0',
      DeviceFilter.eol => 'eol_count > 0',
      DeviceFilter.vuln => 'vuln_count > 0',
      DeviceFilter.stale => "(last_report_at IS NULL OR last_report_at < now() - make_interval(hours => @stale::int))",
      DeviceFilter.failed => 'failed_sources > 0',
    });
    final column = switch (sort) {
      DeviceSort.hostname => 'lower(hostname)',
      DeviceSort.os => 'os',
      DeviceSort.lastReport => 'last_report_at',
      DeviceSort.packages => 'package_count',
      DeviceSort.outdated => 'outdated_count',
      DeviceSort.eol => 'eol_count',
      DeviceSort.vulns => 'vuln_count',
      DeviceSort.agent => 'agent_version',
    };
    final dir = descending ? 'DESC NULLS LAST' : 'ASC NULLS FIRST';
    final size = pageSize.clamp(1, 200);
    final p = page < 1 ? 1 : page;
    final cond = where.join(' AND ');
    final total =
        (await _q('SELECT count(*) FROM devices WHERE $cond', params)).first[0]
            as int;
    final newest = await newestAgent();
    final rows = await _q(
      'SELECT $_deviceColumns FROM devices WHERE $cond '
      'ORDER BY $column $dir, lower(hostname), id LIMIT @limit OFFSET @offset',
      {...params, 'limit': size, 'offset': (p - 1) * size},
    );
    return ResultPage(
      total: total,
      page: p,
      pageSize: size,
      items: [for (final r in rows) _device(r, s.staleAfterHours, newest)],
    );
  }

  Future<DeviceDetail?> device(String id) async {
    final s = await settings();
    final r = await _q(
      'SELECT $_deviceColumns FROM devices WHERE id = @id:uuid',
      {'id': id},
    );
    if (r.isEmpty) return null;
    final summary = _device(r.first, s.staleAfterHours, await newestAgent());
    final rep = await _q(
      'SELECT host, received_at FROM device_reports WHERE device_id = @id:uuid',
      {'id': id},
    );
    if (rep.isEmpty) return DeviceDetail(device: summary);
    final host = rep.first[0];
    return DeviceDetail(
      device: summary,
      report: HostReport.fromJson(
        (host is String ? jsonDecode(host) : host) as Map<String, Object?>,
      ),
      receivedAt: rep.first[1] as DateTime,
    );
  }

  // ------------------------------------------------------------ ダッシュボード

  Future<Dashboard> dashboard() async {
    final s = await settings();
    final c = (await _q(
      'SELECT count(*), '
      'count(*) FILTER (WHERE last_report_at > now() - interval \'24 hours\'), '
      'count(*) FILTER (WHERE last_report_at IS NULL OR '
      'last_report_at < now() - make_interval(hours => @stale::int)), '
      'count(*) FILTER (WHERE last_report_at IS NULL), '
      'count(*) FILTER (WHERE outdated_count > 0), '
      'count(*) FILTER (WHERE eol_count > 0), '
      'count(*) FILTER (WHERE vuln_critical > 0), '
      'count(*) FILTER (WHERE vuln_high > 0), '
      'count(*) FILTER (WHERE vuln_medium > 0), '
      'count(*) FILTER (WHERE vuln_low > 0) '
      'FROM devices',
      {'stale': s.staleAfterHours},
    )).first;
    final top = await _q(
      'SELECT source_id, name, count(DISTINCT device_id) AS n FROM device_packages '
      'WHERE status = \'outdated\' GROUP BY source_id, name '
      'ORDER BY n DESC, name LIMIT 10',
    );
    Future<Map<String, int>> groups(String column) async => {
      for (final r in await _q(
        'SELECT $column, count(*) AS n FROM devices GROUP BY $column ORDER BY n DESC, $column',
      ))
        r[0] as String: r[1] as int,
    };
    return Dashboard(
      devices: c[0] as int,
      reported24h: c[1] as int,
      stale: c[2] as int,
      neverReported: c[3] as int,
      withOutdated: c[4] as int,
      withEol: c[5] as int,
      withVulns: {
        Severity.critical.name: c[6] as int,
        Severity.high.name: c[7] as int,
        Severity.medium.name: c[8] as int,
        Severity.low.name: c[9] as int,
      },
      topOutdated: [
        for (final r in top)
          PackageCount(
            sourceId: r[0] as String,
            name: r[1] as String,
            devices: r[2] as int,
          ),
      ],
      os: await groups('os'),
      agentVersions: await groups('agent_version'),
      staleAfterHours: s.staleAfterHours,
    );
  }

  // ------------------------------------------------------------ パッケージ検索

  /// 版の条件は SQL では比べられないので、名前などで絞った先頭 [scanLimit] 件を Dart で比べる。
  Future<ResultPage<PackageHit>> searchPackages({
    String name = '',
    bool exact = false,
    VersionCondition? version,
    String status = '',
    String vuln = '',
    String? sourceId,
    int page = 1,
    int pageSize = 50,
    int scanLimit = 20000,
  }) async {
    final where = <String>['true'];
    final params = <String, Object?>{};
    if (name.trim().isNotEmpty) {
      if (exact) {
        where.add('lower(p.name) = @name');
        params['name'] = name.trim().toLowerCase();
      } else {
        where.add('lower(p.name) LIKE @name');
        params['name'] = '%${_escapeLike(name.trim().toLowerCase())}%';
      }
    }
    if (sourceId != null && sourceId.isNotEmpty) {
      where.add('p.source_id = @src');
      params['src'] = sourceId;
    }
    switch (status) {
      case '':
        break;
      case 'attention':
        where.add("p.status IN ('outdated', 'endOfLife')");
      case 'vulnerable':
        where.add('p.vuln_count > 0');
      default:
        where.add('p.status = @status');
        params['status'] = status;
    }
    if (vuln.trim().isNotEmpty) {
      where.add(
        'EXISTS (SELECT 1 FROM device_vulns v WHERE v.device_id = p.device_id '
        'AND v.source_id = p.source_id AND v.package_name = p.name '
        'AND (upper(v.vuln_id) = @vuln OR @vuln = ANY (v.aliases)))',
      );
      params['vuln'] = vuln.trim().toUpperCase();
    }
    final rows = await _q(
      'SELECT p.device_id, d.hostname, d.os, p.source_id, p.name, p.installed, p.latest, '
      'p.status, p.vuln_count, p.max_severity FROM device_packages p '
      'JOIN devices d ON d.tenant_id = p.tenant_id AND d.id = p.device_id '
      'WHERE ${where.join(' AND ')} ORDER BY lower(p.name), lower(d.hostname), p.source_id '
      'LIMIT @limit',
      {...params, 'limit': scanLimit + 1},
    );
    final truncated = rows.length > scanLimit;
    final hits = [
      for (final r in rows.take(scanLimit))
        if (version == null || version.matches(r[5] as String))
          PackageHit(
            deviceId: r[0] as String,
            hostname: r[1] as String,
            os: r[2] as String,
            sourceId: r[3] as String,
            name: r[4] as String,
            installed: r[5] as String,
            latest: r[6] as String?,
            status: PackageStatus.values.firstWhere(
              (s) => s.name == r[7],
              orElse: () => PackageStatus.unknown,
            ),
            vulnCount: r[8] as int,
            maxSeverity: switch (r[9]) {
              final String s => Severity.parse(s),
              _ => null,
            },
          ),
    ];
    final size = pageSize.clamp(1, 200);
    final p = page < 1 ? 1 : page;
    return ResultPage(
      total: hits.length,
      page: p,
      pageSize: size,
      truncated: truncated,
      items: hits.skip((p - 1) * size).take(size).toList(),
    );
  }

  // ------------------------------------------------------------ 操作の記録

  Future<void> audit(String actor, String action, [String target = '']) => _q(
    'INSERT INTO audit_log (tenant_id, actor, action, target) VALUES (@tenant, @a, @act, @t)',
    {'a': actor, 'act': action, 't': target},
  );

  Future<List<AuditEntry>> auditLog({int limit = 100}) async => [
    for (final r in await _q(
      'SELECT at, actor, action, target FROM audit_log ORDER BY at DESC, id DESC LIMIT @limit',
      {'limit': limit},
    ))
      AuditEntry(
        at: r[0] as DateTime,
        actor: r[1] as String,
        action: r[2] as String,
        target: r[3] as String,
      ),
  ];

  // ------------------------------------------------------------ 古いデータ

  /// 残す期間を過ぎたレポート（と、その端末の今の状態）を消す。消した端末の数。
  Future<int> purgeOld() async {
    final s = await settings();
    final old = await _q(
      'SELECT id FROM devices WHERE last_report_at < now() - make_interval(days => @d::int) '
      'AND content_hash IS NOT NULL',
      {'d': s.retentionDays},
    );
    for (final r in old) {
      final p = {'id': r[0]};
      await _q('DELETE FROM device_reports WHERE device_id = @id', p);
      await _q('DELETE FROM device_packages WHERE device_id = @id', p);
      await _q('DELETE FROM device_vulns WHERE device_id = @id', p);
      await _q(
        'UPDATE devices SET content_hash = NULL, package_count = 0, outdated_count = 0, '
        'eol_count = 0, unknown_count = 0, vuln_count = 0, vuln_critical = 0, '
        'vuln_high = 0, vuln_medium = 0, vuln_low = 0, failed_sources = 0 WHERE id = @id',
        p,
      );
    }
    return old.length;
  }
}

enum SaveResult { saved, unchanged, duplicate, unknownDevice }

Severity? maxSeverity(List<Vulnerability> vulns) {
  Severity? best;
  for (final v in vulns) {
    if (best == null || v.severity.index < best.index) best = v.severity;
  }
  return best;
}

/// 中身のハッシュ。調べた時刻とかかった時間は毎回変わるので除く。
Uint8List contentHash(HostReport h) {
  final json = h.toJson()..remove('checkedAt');
  for (final s in (json['sources'] as List).cast<Map<String, Object?>>()) {
    s
      ..remove('checkedAt')
      ..remove('elapsedMs');
  }
  return Uint8List.fromList(
    sha256.convert(utf8.encode(jsonEncode(json))).bytes,
  );
}

String _escapeLike(String s) =>
    s.replaceAll(r'\', r'\\').replaceAll('%', r'\%').replaceAll('_', r'\_');
