import 'json.dart';
import 'model.dart';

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

  factory HostInfo.fromJson(Map<String, Object?> j) => readFrom(JsonReader(j));

  static HostInfo readFrom(JsonReader r) => HostInfo(
    hostname: r.optString('hostname') ?? '',
    os: r.enumByName('os', HostOs.values),
    osVersion: r.optString('osVersion') ?? '',
  );
}
