import 'json.dart';
import 'message.dart';
import 'version_compare.dart';
import 'vuln_model.dart';

export 'vuln_model.dart';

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
    this.notes = const [],
    this.outdated,
    this.eol = false,
    this.upgradeCommand,
    this.osv,
    this.vulns = const [],
    this._status,
  });

  /// 表示名。
  final String name;

  /// パッケージマネージャー上の ID（winget の Id など）。名前と違うときだけ入れる。
  final String? id;

  /// 入っている版。
  final String installed;

  /// 最新版。わからなければ null。
  final String? latest;

  /// 補足（系列のサポート期限など）。表示するときは [MessageCatalog] で訳してつなぐ。
  final List<Message> notes;

  /// パッケージマネージャーが「更新あり」と判定したか。null なら版を比べて決める。
  final bool? outdated;

  /// サポート終了の系列か。
  final bool eol;

  /// 更新するコマンド。更新があるときだけ入る（[VersionChecker] が付ける）。
  final String? upgradeCommand;

  /// 脆弱性データベースで引くときの種類・名前・版。引けないものは null。
  /// admin が後で脆弱性を判定し直すときの材料にもなる。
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

  /// JSON から読んだときの状態（client の判定をそのまま使う）。
  final PackageStatus? _status;

  PackageStatus get status => _status ?? _computeStatus();

  PackageStatus _computeStatus() {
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
    notes: notes,
    outdated: outdated,
    eol: eol,
    upgradeCommand: upgradeCommand ?? this.upgradeCommand,
    osv: osv ?? this.osv,
    vulns: vulns ?? this.vulns,
    status: _status,
  );

  Map<String, Object?> toJson() => {
    'name': name,
    if (id != null) 'id': id,
    'installed': installed,
    'latest': latest,
    'status': status.name,
    if (notes.isNotEmpty) 'notes': [for (final n in notes) n.toJson()],
    if (outdated != null) 'outdated': outdated,
    if (eol) 'eol': true,
    if (upgradeCommand != null) 'upgradeCommand': upgradeCommand,
    if (osv != null) 'osv': osv!.toJson(),
    if (vulns.isNotEmpty) 'vulns': [for (final v in vulns) v.toJson()],
  };

  factory PackageInfo.fromJson(Map<String, Object?> j) =>
      readFrom(JsonReader(j));

  /// `status` があればそれを使い、無ければ版から決める。古い形の `note`（文字列）も読む。
  static PackageInfo readFrom(JsonReader r) => PackageInfo(
    name: r.string('name'),
    id: r.optString('id'),
    installed: r.string('installed'),
    latest: r.optString('latest'),
    notes: r.has('notes')
        ? r.list('notes', Message.readFrom)
        : [if (r.optString('note') case final n?) Message.raw(n)],
    outdated: r.optBool('outdated'),
    eol: r.optBool('eol') ?? false,
    upgradeCommand: r.optString('upgradeCommand'),
    osv: switch (r.optObject('osv')) {
      final o? => OsvPackage.readFrom(o),
      null => null,
    },
    vulns: r.list(
      'vulns',
      (v, p) => Vulnerability.readFrom(JsonReader.of(v, p)),
    ),
    status: r.has('status')
        ? r.enumByName('status', PackageStatus.values)
        : null,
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

  /// 英語の名前（予備）。表示するときは [MessageCatalog.sourceLabel] を使う。
  final String label;

  /// 英語の説明（予備）。表示するときは [MessageCatalog.sourceDescription] を使う。
  final String description;

  /// この PC にコマンドが入っているか。
  final bool available;

  Map<String, Object?> toJson() => {
    'id': id,
    'label': label,
    'description': description,
    'available': available,
  };

  factory SourceInfo.fromJson(Map<String, Object?> j) =>
      readFrom(JsonReader(j));

  static SourceInfo readFrom(JsonReader r) => SourceInfo(
    id: r.string('id'),
    label: r.optString('label') ?? r.string('id'),
    description: r.optString('description') ?? '',
    available: r.optBool('available') ?? true,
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
  final Message? error;

  /// 脆弱性を調べられなかったときの理由（版の一覧は出せている）。
  final Message? vulnError;

  bool get ok => error == null;

  int count(PackageStatus s) => packages.where((p) => p.status == s).length;

  Map<String, Object?> toJson() => {
    'source': source.toJson(),
    'checkedAt': checkedAt.toUtc().toIso8601String(),
    'elapsedMs': elapsed.inMilliseconds,
    'ok': ok,
    if (error != null) 'error': error!.toJson(),
    if (vulnError != null) 'vulnError': vulnError!.toJson(),
    'summary': _summary(packages),
    'packages': [for (final p in packages) p.toJson()],
  };

  factory SourceReport.fromJson(Map<String, Object?> j) =>
      readFrom(JsonReader(j));

  static SourceReport readFrom(JsonReader r) => SourceReport(
    source: SourceInfo.readFrom(r.object('source')),
    checkedAt: r.dateTime('checkedAt'),
    elapsed: Duration(milliseconds: r.optInt('elapsedMs') ?? 0),
    error: r.has('error')
        ? Message.readFrom(r.raw('error'), r.pathOf('error'))
        : null,
    vulnError: r.has('vulnError')
        ? Message.readFrom(r.raw('vulnError'), r.pathOf('vulnError'))
        : null,
    packages: r.list(
      'packages',
      (v, p) => PackageInfo.readFrom(JsonReader.of(v, p)),
    ),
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

  factory HostReport.fromJson(Map<String, Object?> j) =>
      readFrom(JsonReader(j));

  static HostReport readFrom(JsonReader r) => HostReport(
    hostname: r.optString('hostname') ?? '',
    os: r.enumByName('os', HostOs.values),
    osVersion: r.optString('osVersion') ?? '',
    checkedAt: r.dateTime('checkedAt'),
    sources: r.list(
      'sources',
      (v, p) => SourceReport.readFrom(JsonReader.of(v, p)),
    ),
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
