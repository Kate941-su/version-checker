import 'model.dart';

/// 版のデータを渡す窓口。GUI や CLI はこれだけに頼る。
///
/// - この PC を調べる: [VersionChecker]
/// - サーバー（`version_checker serve`）に聞く: [VersionCheckerClient]
abstract interface class VersionBackend {
  /// 調べる対象のホスト。
  Future<HostInfo> host();

  /// この OS 向けのソース（入っていないものも [SourceInfo.available] = false で含む）。
  Future<List<SourceInfo>> listSources();

  /// [id] のソースの結果。[refresh] が false なら、手元にある結果を返してよい。
  Future<SourceReport> check(String id, {bool refresh = true});
}

/// ホストの説明。
class HostInfo {
  const HostInfo({
    required this.hostname,
    required this.os,
    required this.osVersion,
  });

  final String hostname;
  final HostOs os;
  final String osVersion;

  Map<String, Object?> toJson() => {
    'hostname': hostname,
    'os': os.name,
    'osVersion': osVersion,
  };

  factory HostInfo.fromJson(Map<String, Object?> j) => HostInfo(
    hostname: j['hostname'] as String? ?? '',
    os: HostOs.values.byName(j['os'] as String),
    osVersion: j['osVersion'] as String? ?? '',
  );
}

/// 使えるソースをすべて（[only] があればその ID だけ）並べて調べる。
Future<HostReport> checkAll(
  VersionBackend backend, {
  Iterable<String>? only,
  bool refresh = true,
}) async {
  final host = await backend.host();
  final ids = [
    for (final s in await backend.listSources())
      if (s.available && (only == null || only.contains(s.id))) s.id,
  ];
  final at = DateTime.now();
  final reports = await Future.wait(
    ids.map((id) => backend.check(id, refresh: refresh)),
  );
  return HostReport(
    hostname: host.hostname,
    os: host.os,
    osVersion: host.osVersion,
    checkedAt: at,
    sources: reports,
  );
}
