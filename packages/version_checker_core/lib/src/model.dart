import 'version_compare.dart';
import 'vulns/vuln_model.dart';

export 'vulns/vuln_model.dart';

/// 動いている OS。
enum HostOs { macos, linux, windows }

/// 1 つのパッケージの状態。JSON では [name]（`upToDate` など）で表す。
enum PackageStatus {
  /// 最新版と同じ。
  upToDate,

  /// 新しい版がある。
  outdated,

  /// サポートが終わっている（endoflife.date による）。
  endOfLife,

  /// 最新版がわからない。
  unknown;

  /// 対応が必要か（更新あり・サポート終了）。
  bool get needsAttention => this == outdated || this == endOfLife;
}

/// 入っているパッケージ（ソフトウェア・ライブラリ）1 件。
class PackageInfo {
  const PackageInfo({
    required this.name,
    required this.installed,
    this.latest,
    this.id,
    this.note,
    this.outdated,
    this.eol = false,
    this.upgradeCommand,
    this.osv,
    this.vulns = const [],
  });

  /// 表示名。
  final String name;

  /// パッケージマネージャー上の ID（winget の Id など）。名前と違うときだけ入れる。
  final String? id;

  /// 入っている版。
  final String installed;

  /// 最新版。わからなければ null。
  final String? latest;

  /// 補足（系列のサポート期限など）。
  final String? note;

  /// パッケージマネージャーが「更新あり」と判定したか。null なら版を比べて決める。
  final bool? outdated;

  /// サポート終了の系列か。
  final bool eol;

  /// 更新するコマンド。更新があるときだけ入る（[VersionChecker] が付ける）。
  final String? upgradeCommand;

  /// 脆弱性データベースで引くときの種類・名前・版。引けないものは null。JSON には出さない。
  final OsvPackage? osv;

  /// 見つかった脆弱性（重い順）。調べていなければ空。
  final List<Vulnerability> vulns;

  /// 脆弱性があるか。
  bool get vulnerable => vulns.isNotEmpty;

  /// いちばん重い脆弱性の重大度。
  Severity? get worstSeverity => vulns.isEmpty
      ? null
      : vulns
            .map((v) => v.severity)
            .reduce((a, b) => a.index <= b.index ? a : b);

  /// まだ直っていない脆弱性があるか。
  bool get hasUnfixedVuln => vulns.any((v) => v.fixed == null);

  /// 対応が必要か（更新あり・サポート終了・脆弱性あり）。
  bool get needsAttention => status.needsAttention || vulnerable;

  PackageStatus get status {
    if (eol) return PackageStatus.endOfLife;
    if (outdated == true) return PackageStatus.outdated;
    if (latest == null) return PackageStatus.unknown;
    if (outdated == false) return PackageStatus.upToDate;
    return compareVersions(installed, latest!) < 0
        ? PackageStatus.outdated
        : PackageStatus.upToDate;
  }

  PackageInfo copyWith({
    String? upgradeCommand,
    List<Vulnerability>? vulns,
    OsvPackage? osv,
  }) => PackageInfo(
    name: name,
    installed: installed,
    latest: latest,
    id: id,
    note: note,
    outdated: outdated,
    eol: eol,
    upgradeCommand: upgradeCommand ?? this.upgradeCommand,
    osv: osv ?? this.osv,
    vulns: vulns ?? this.vulns,
  );

  Map<String, Object?> toJson() => {
    'name': name,
    if (id != null) 'id': id,
    'installed': installed,
    'latest': latest,
    'status': status.name,
    if (note != null) 'note': note,
    if (outdated != null) 'outdated': outdated,
    if (eol) 'eol': true,
    if (upgradeCommand != null) 'upgradeCommand': upgradeCommand,
    if (vulns.isNotEmpty) 'vulns': [for (final v in vulns) v.toJson()],
  };

  factory PackageInfo.fromJson(Map<String, Object?> j) => PackageInfo(
    name: j['name'] as String,
    id: j['id'] as String?,
    installed: j['installed'] as String,
    latest: j['latest'] as String?,
    note: j['note'] as String?,
    outdated: j['outdated'] as bool?,
    eol: j['eol'] as bool? ?? false,
    upgradeCommand: j['upgradeCommand'] as String?,
    vulns: [
      for (final v in j['vulns'] as List? ?? const [])
        Vulnerability.fromJson(v as Map<String, Object?>),
    ],
  );
}

/// 調べる先の説明。
class SourceInfo {
  const SourceInfo({
    required this.id,
    required this.label,
    required this.description,
    required this.available,
  });

  final String id;
  final String label;
  final String description;

  /// この PC にコマンドが入っているか。
  final bool available;

  Map<String, Object?> toJson() => {
    'id': id,
    'label': label,
    'description': description,
    'available': available,
  };

  factory SourceInfo.fromJson(Map<String, Object?> j) => SourceInfo(
    id: j['id'] as String,
    label: j['label'] as String,
    description: j['description'] as String? ?? '',
    available: j['available'] as bool? ?? true,
  );
}

/// 1 つのソースを調べた結果。
class SourceReport {
  const SourceReport({
    required this.source,
    required this.checkedAt,
    required this.elapsed,
    this.packages = const [],
    this.error,
    this.vulnError,
  });

  final SourceInfo source;
  final DateTime checkedAt;
  final Duration elapsed;
  final List<PackageInfo> packages;

  /// 失敗したときの理由。成功なら null。
  final String? error;

  /// 脆弱性を調べられなかったときの理由（版の一覧は出せている）。
  final String? vulnError;

  bool get ok => error == null;

  int count(PackageStatus s) => packages.where((p) => p.status == s).length;

  Map<String, Object?> toJson() => {
    'source': source.toJson(),
    'checkedAt': checkedAt.toUtc().toIso8601String(),
    'elapsedMs': elapsed.inMilliseconds,
    'ok': ok,
    if (error != null) 'error': error,
    if (vulnError != null) 'vulnError': vulnError,
    'summary': _summary(packages),
    'packages': [for (final p in packages) p.toJson()],
  };

  factory SourceReport.fromJson(Map<String, Object?> j) => SourceReport(
    source: SourceInfo.fromJson(j['source'] as Map<String, Object?>),
    checkedAt: DateTime.parse(j['checkedAt'] as String),
    elapsed: Duration(milliseconds: j['elapsedMs'] as int? ?? 0),
    error: j['error'] as String?,
    vulnError: j['vulnError'] as String?,
    packages: [
      for (final p in j['packages'] as List? ?? const [])
        PackageInfo.fromJson(p as Map<String, Object?>),
    ],
  );
}

/// 1 台のホストを調べた結果。
class HostReport {
  const HostReport({
    required this.hostname,
    required this.os,
    required this.osVersion,
    required this.checkedAt,
    required this.sources,
  });

  final String hostname;
  final HostOs os;
  final String osVersion;
  final DateTime checkedAt;
  final List<SourceReport> sources;

  Iterable<PackageInfo> get packages => sources.expand((s) => s.packages);

  Map<String, Object?> toJson() => {
    'hostname': hostname,
    'os': os.name,
    'osVersion': osVersion,
    'checkedAt': checkedAt.toUtc().toIso8601String(),
    'summary': _summary(packages),
    'sources': [for (final s in sources) s.toJson()],
  };

  factory HostReport.fromJson(Map<String, Object?> j) => HostReport(
    hostname: j['hostname'] as String? ?? '',
    os: HostOs.values.byName(j['os'] as String),
    osVersion: j['osVersion'] as String? ?? '',
    checkedAt: DateTime.parse(j['checkedAt'] as String),
    sources: [
      for (final s in j['sources'] as List? ?? const [])
        SourceReport.fromJson(s as Map<String, Object?>),
    ],
  );
}

Map<String, int> _summary(Iterable<PackageInfo> packages) {
  final counts = {for (final s in PackageStatus.values) s.name: 0};
  var total = 0, vulnerable = 0;
  for (final p in packages) {
    counts[p.status.name] = counts[p.status.name]! + 1;
    total++;
    if (p.vulnerable) vulnerable++;
  }
  return {'total': total, ...counts, 'vulnerable': vulnerable};
}
