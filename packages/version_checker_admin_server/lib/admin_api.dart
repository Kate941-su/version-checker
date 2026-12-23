/// 管理画面（apps/admin_web）とサーバーで共有する、管理用 API（`/admin/api/...`）の型。
///
/// Flutter Web からも import するので、`dart:io` やサーバーの実装を import しないこと。
library;

import 'package:version_checker_protocol/version_checker_protocol.dart';

export 'package:version_checker_protocol/version_checker_protocol.dart';

/// 管理者の役割。並びは強い順。
enum Role {
  /// すべて（管理者の追加・削除を含む）。
  owner,

  /// トークンの発行・取り消し、端末の削除、設定の変更。
  admin,

  /// 見るだけ。
  viewer;

  bool atLeast(Role other) => index <= other.index;

  static Role parse(String s) =>
      values.firstWhere((r) => r.name == s, orElse: () => viewer);
}

DateTime? _optDate(JsonReader r, String key) =>
    r.has(key) ? r.dateTime(key) : null;

String? _iso(DateTime? t) => t?.toUtc().toIso8601String();

/// ログインしている管理者。
class Me {
  const Me({required this.email, required this.role, required this.tenantName});

  final String email;
  final Role role;
  final String tenantName;

  Map<String, Object?> toJson() => {
    'email': email,
    'role': role.name,
    'tenantName': tenantName,
  };

  factory Me.fromJson(Object? json) {
    final r = JsonReader.of(json);
    return Me(
      email: r.string('email'),
      role: Role.parse(r.string('role')),
      tenantName: r.optString('tenantName') ?? '',
    );
  }
}

/// 端末一覧の 1 行。
class DeviceSummary {
  const DeviceSummary({
    required this.id,
    required this.hostname,
    required this.os,
    required this.osVersion,
    required this.agentVersion,
    required this.agentOutdated,
    required this.enrolledAt,
    required this.lastReportAt,
    required this.stale,
    required this.packageCount,
    required this.outdated,
    required this.eol,
    required this.unknown,
    required this.vulns,
    required this.vulnCritical,
    required this.vulnHigh,
    required this.vulnMedium,
    required this.vulnLow,
    required this.failedSources,
  });

  final String id;
  final String hostname;

  /// `macos` / `linux` / `windows`（[HostOs.name]）。
  final String os;
  final String osVersion;
  final String agentVersion;

  /// この端末の agent が、テナントの中で一番新しい agent より古いか。
  final bool agentOutdated;
  final DateTime enrolledAt;

  /// まだ 1 回も報告していなければ null。
  final DateTime? lastReportAt;

  /// 報告が止まっている（設定の時間より前から報告が無い）か。
  final bool stale;
  final int packageCount;
  final int outdated;
  final int eol;
  final int unknown;
  final int vulns;
  final int vulnCritical;
  final int vulnHigh;
  final int vulnMedium;
  final int vulnLow;

  /// 調べるのに失敗したソースの数。
  final int failedSources;

  Map<String, Object?> toJson() => {
    'id': id,
    'hostname': hostname,
    'os': os,
    'osVersion': osVersion,
    'agentVersion': agentVersion,
    'agentOutdated': agentOutdated,
    'enrolledAt': _iso(enrolledAt),
    if (lastReportAt != null) 'lastReportAt': _iso(lastReportAt),
    'stale': stale,
    'packageCount': packageCount,
    'outdated': outdated,
    'eol': eol,
    'unknown': unknown,
    'vulns': vulns,
    'vulnCritical': vulnCritical,
    'vulnHigh': vulnHigh,
    'vulnMedium': vulnMedium,
    'vulnLow': vulnLow,
    'failedSources': failedSources,
  };

  factory DeviceSummary.fromJson(Object? json, [String path = r'$']) {
    final r = JsonReader.of(json, path);
    int n(String k) => r.optInt(k) ?? 0;
    return DeviceSummary(
      id: r.string('id'),
      hostname: r.string('hostname'),
      os: r.string('os'),
      osVersion: r.optString('osVersion') ?? '',
      agentVersion: r.optString('agentVersion') ?? '',
      agentOutdated: r.optBool('agentOutdated') ?? false,
      enrolledAt: r.dateTime('enrolledAt'),
      lastReportAt: _optDate(r, 'lastReportAt'),
      stale: r.optBool('stale') ?? false,
      packageCount: n('packageCount'),
      outdated: n('outdated'),
      eol: n('eol'),
      unknown: n('unknown'),
      vulns: n('vulns'),
      vulnCritical: n('vulnCritical'),
      vulnHigh: n('vulnHigh'),
      vulnMedium: n('vulnMedium'),
      vulnLow: n('vulnLow'),
      failedSources: n('failedSources'),
    );
  }
}

/// ページ送りの結果。
class ResultPage<T> {
  const ResultPage({
    required this.total,
    required this.page,
    required this.pageSize,
    required this.items,
    this.truncated = false,
  });

  /// 条件に合う件数（[truncated] なら数え切れていない）。
  final int total;

  /// 1 から。
  final int page;
  final int pageSize;
  final List<T> items;

  /// 件数が多すぎて、先頭の一部だけを調べたか。
  final bool truncated;

  int get pageCount => total == 0 ? 1 : (total + pageSize - 1) ~/ pageSize;

  Map<String, Object?> toJson(Map<String, Object?> Function(T) item) => {
    'total': total,
    'page': page,
    'pageSize': pageSize,
    if (truncated) 'truncated': true,
    'items': [for (final i in items) item(i)],
  };

  factory ResultPage.fromJson(
    Object? json,
    T Function(Object? item, String path) item,
  ) {
    final r = JsonReader.of(json);
    return ResultPage(
      total: r.integer('total'),
      page: r.integer('page'),
      pageSize: r.integer('pageSize'),
      truncated: r.optBool('truncated') ?? false,
      items: r.list('items', item),
    );
  }
}

/// 端末一覧の絞り込み。
enum DeviceFilter { all, attention, outdated, eol, vuln, stale, failed }

/// 端末一覧の並べ替え。
enum DeviceSort {
  hostname,
  os,
  lastReport,
  packages,
  outdated,
  eol,
  vulns,
  agent,
}

/// 端末の詳細。
class DeviceDetail {
  const DeviceDetail({required this.device, this.report, this.receivedAt});

  final DeviceSummary device;

  /// 最新のレポート。まだ報告が無ければ null。
  final HostReport? report;
  final DateTime? receivedAt;

  Map<String, Object?> toJson() => {
    'device': device.toJson(),
    if (report != null) 'report': report!.toJson(),
    if (receivedAt != null) 'receivedAt': _iso(receivedAt),
  };

  factory DeviceDetail.fromJson(Object? json) {
    final r = JsonReader.of(json);
    return DeviceDetail(
      device: DeviceSummary.fromJson(r.raw('device'), r.pathOf('device')),
      report: switch (r.optObject('report')) {
        final o? => HostReport.readFrom(o),
        null => null,
      },
      receivedAt: _optDate(r, 'receivedAt'),
    );
  }
}

/// 名前と端末の数（「古い版が多いパッケージ」など）。
class PackageCount {
  const PackageCount({
    required this.sourceId,
    required this.name,
    required this.devices,
  });

  final String sourceId;
  final String name;
  final int devices;

  Map<String, Object?> toJson() => {
    'sourceId': sourceId,
    'name': name,
    'devices': devices,
  };

  factory PackageCount.fromJson(Object? json, String path) {
    final r = JsonReader.of(json, path);
    return PackageCount(
      sourceId: r.string('sourceId'),
      name: r.string('name'),
      devices: r.integer('devices'),
    );
  }
}

/// ダッシュボードの数字。
class Dashboard {
  const Dashboard({
    required this.devices,
    required this.reported24h,
    required this.stale,
    required this.neverReported,
    required this.withOutdated,
    required this.withEol,
    required this.withVulns,
    required this.topOutdated,
    required this.os,
    required this.agentVersions,
    required this.staleAfterHours,
  });

  final int devices;

  /// 24 時間以内に報告した端末の数。
  final int reported24h;

  /// 報告が止まった端末の数（1 回も報告していない端末を含む）。
  final int stale;
  final int neverReported;
  final int withOutdated;
  final int withEol;

  /// 重大度（[Severity.name]）ごとの、その重大度の脆弱性を持つ端末の数。
  final Map<String, int> withVulns;

  /// 古い版（outdated）の端末が多いパッケージの上位。
  final List<PackageCount> topOutdated;

  /// OS（[HostOs.name]）ごとの端末の数。
  final Map<String, int> os;

  /// agent の版ごとの端末の数。
  final Map<String, int> agentVersions;
  final int staleAfterHours;

  Map<String, Object?> toJson() => {
    'devices': devices,
    'reported24h': reported24h,
    'stale': stale,
    'neverReported': neverReported,
    'withOutdated': withOutdated,
    'withEol': withEol,
    'withVulns': withVulns,
    'topOutdated': [for (final p in topOutdated) p.toJson()],
    'os': os,
    'agentVersions': agentVersions,
    'staleAfterHours': staleAfterHours,
  };

  factory Dashboard.fromJson(Object? json) {
    final r = JsonReader.of(json);
    Map<String, int> counts(String k) => {
      for (final e in ((r.raw(k) as Map?) ?? const {}).entries)
        '${e.key}': (e.value as num).toInt(),
    };
    return Dashboard(
      devices: r.integer('devices'),
      reported24h: r.integer('reported24h'),
      stale: r.integer('stale'),
      neverReported: r.optInt('neverReported') ?? 0,
      withOutdated: r.integer('withOutdated'),
      withEol: r.integer('withEol'),
      withVulns: counts('withVulns'),
      topOutdated: r.list('topOutdated', PackageCount.fromJson),
      os: counts('os'),
      agentVersions: counts('agentVersions'),
      staleAfterHours: r.integer('staleAfterHours'),
    );
  }
}

/// パッケージ検索の 1 行（端末 × パッケージ）。
class PackageHit {
  const PackageHit({
    required this.deviceId,
    required this.hostname,
    required this.os,
    required this.sourceId,
    required this.name,
    required this.installed,
    required this.latest,
    required this.status,
    required this.vulnCount,
    required this.maxSeverity,
  });

  final String deviceId;
  final String hostname;
  final String os;
  final String sourceId;
  final String name;
  final String installed;
  final String? latest;
  final PackageStatus status;
  final int vulnCount;
  final Severity? maxSeverity;

  Map<String, Object?> toJson() => {
    'deviceId': deviceId,
    'hostname': hostname,
    'os': os,
    'sourceId': sourceId,
    'name': name,
    'installed': installed,
    if (latest != null) 'latest': latest,
    'status': status.name,
    'vulnCount': vulnCount,
    if (maxSeverity != null) 'maxSeverity': maxSeverity!.name,
  };

  factory PackageHit.fromJson(Object? json, String path) {
    final r = JsonReader.of(json, path);
    return PackageHit(
      deviceId: r.string('deviceId'),
      hostname: r.string('hostname'),
      os: r.string('os'),
      sourceId: r.string('sourceId'),
      name: r.string('name'),
      installed: r.string('installed'),
      latest: r.optString('latest'),
      status: r.enumByName('status', PackageStatus.values),
      vulnCount: r.optInt('vulnCount') ?? 0,
      maxSeverity: switch (r.optString('maxSeverity')) {
        final s? => Severity.parse(s),
        null => null,
      },
    );
  }
}

/// パッケージ検索の版の条件（`<20`・`>=1.2.3`・`=1.0`）。
class VersionCondition {
  const VersionCondition(this.op, this.version);

  /// `<`・`<=`・`>`・`>=`・`=`
  final String op;
  final String version;

  static final _pattern = RegExp(
    r'^\s*(<=|>=|<|>|=|==)?\s*([0-9A-Za-z][^\s]*)\s*$',
  );

  /// 読めなければ null。演算子を省くと `=`。
  static VersionCondition? tryParse(String s) {
    final m = _pattern.firstMatch(s);
    if (m == null) return null;
    final op = switch (m[1]) {
      null || '==' => '=',
      final o => o,
    };
    return VersionCondition(op, m[2]!);
  }

  /// [installed] が条件に合うか。`=` は「同じ版か、その系列」（`=20` は 20.x に合う）。
  bool matches(String installed) {
    final c = compareVersions(installed, version);
    return switch (op) {
      '<' => c < 0,
      '<=' => c <= 0,
      '>' => c > 0,
      '>=' => c >= 0,
      _ => c == 0 || installed.startsWith('$version.'),
    };
  }

  @override
  String toString() => '$op$version';
}

/// 登録トークン（中身は発行したときにしか見せない）。
class EnrollTokenInfo {
  const EnrollTokenInfo({
    required this.id,
    required this.label,
    required this.createdBy,
    required this.createdAt,
    required this.expiresAt,
    required this.revokedAt,
    required this.usedCount,
    required this.lastUsedAt,
  });

  final String id;
  final String label;
  final String createdBy;
  final DateTime createdAt;
  final DateTime? expiresAt;
  final DateTime? revokedAt;
  final int usedCount;
  final DateTime? lastUsedAt;

  bool activeAt(DateTime now) =>
      revokedAt == null && (expiresAt == null || expiresAt!.isAfter(now));

  Map<String, Object?> toJson() => {
    'id': id,
    'label': label,
    'createdBy': createdBy,
    'createdAt': _iso(createdAt),
    if (expiresAt != null) 'expiresAt': _iso(expiresAt),
    if (revokedAt != null) 'revokedAt': _iso(revokedAt),
    'usedCount': usedCount,
    if (lastUsedAt != null) 'lastUsedAt': _iso(lastUsedAt),
  };

  factory EnrollTokenInfo.fromJson(Object? json, [String path = r'$']) {
    final r = JsonReader.of(json, path);
    return EnrollTokenInfo(
      id: r.string('id'),
      label: r.optString('label') ?? '',
      createdBy: r.optString('createdBy') ?? '',
      createdAt: r.dateTime('createdAt'),
      expiresAt: _optDate(r, 'expiresAt'),
      revokedAt: _optDate(r, 'revokedAt'),
      usedCount: r.optInt('usedCount') ?? 0,
      lastUsedAt: _optDate(r, 'lastUsedAt'),
    );
  }
}

/// 発行したばかりの登録トークン。[token] はこのときにしか返さない。
class NewEnrollToken {
  const NewEnrollToken({required this.info, required this.token});

  final EnrollTokenInfo info;
  final String token;

  Map<String, Object?> toJson() => {'info': info.toJson(), 'token': token};

  factory NewEnrollToken.fromJson(Object? json) {
    final r = JsonReader.of(json);
    return NewEnrollToken(
      info: EnrollTokenInfo.fromJson(r.raw('info'), r.pathOf('info')),
      token: r.string('token'),
    );
  }
}

/// 管理者。
class UserInfo {
  const UserInfo({
    required this.id,
    required this.email,
    required this.role,
    required this.createdAt,
  });

  final String id;
  final String email;
  final Role role;
  final DateTime createdAt;

  Map<String, Object?> toJson() => {
    'id': id,
    'email': email,
    'role': role.name,
    'createdAt': _iso(createdAt),
  };

  factory UserInfo.fromJson(Object? json, [String path = r'$']) {
    final r = JsonReader.of(json, path);
    return UserInfo(
      id: r.string('id'),
      email: r.string('email'),
      role: Role.parse(r.string('role')),
      createdAt: r.dateTime('createdAt'),
    );
  }
}

/// テナントごとの設定。
class TenantSettings {
  const TenantSettings({
    required this.name,
    required this.staleAfterHours,
    required this.retentionDays,
  });

  final String name;

  /// 報告が止まったとみなすまでの時間（既定 72 時間 = 3 日）。
  final int staleAfterHours;

  /// レポートを残す日数（既定 90 日）。
  final int retentionDays;

  Map<String, Object?> toJson() => {
    'name': name,
    'staleAfterHours': staleAfterHours,
    'retentionDays': retentionDays,
  };

  factory TenantSettings.fromJson(Object? json) {
    final r = JsonReader.of(json);
    return TenantSettings(
      name: r.string('name'),
      staleAfterHours: r.integer('staleAfterHours'),
      retentionDays: r.integer('retentionDays'),
    );
  }
}

/// 操作の記録 1 件。
class AuditEntry {
  const AuditEntry({
    required this.at,
    required this.actor,
    required this.action,
    required this.target,
  });

  final DateTime at;

  /// 操作した管理者のメールアドレス（端末の登録なら `device`）。
  final String actor;

  /// `enrollToken.create` など。
  final String action;
  final String target;

  Map<String, Object?> toJson() => {
    'at': _iso(at),
    'actor': actor,
    'action': action,
    'target': target,
  };

  factory AuditEntry.fromJson(Object? json, String path) {
    final r = JsonReader.of(json, path);
    return AuditEntry(
      at: r.dateTime('at'),
      actor: r.string('actor'),
      action: r.string('action'),
      target: r.optString('target') ?? '',
    );
  }
}
