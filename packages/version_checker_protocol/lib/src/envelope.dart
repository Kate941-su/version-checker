import 'json.dart';
import 'model.dart';

/// 今の送受信の形の版。意味が変わる変更のときだけ上げる（項目を足すだけなら上げない）。
const int kSchemaVersion = 1;

/// 受け付ける一番古い版。admin は今の版と 1 つ前の版を受け付ける。
const int kMinSchemaVersion = kSchemaVersion > 1 ? kSchemaVersion - 1 : 1;

/// [version] の形を読めるか。
bool isSupportedSchema(int version) =>
    version >= kMinSchemaVersion && version <= kSchemaVersion;

/// client（agent）が admin に送る 1 回分のレポート。
class ReportEnvelope {
  const ReportEnvelope({
    this.schemaVersion = kSchemaVersion,
    required this.reportId,
    required this.deviceId,
    required this.agentVersion,
    required this.sentAt,
    required this.host,
  });

  final int schemaVersion;

  /// 送り直しても同じ ID（UUID）。admin は同じ ID の 2 回目を捨てる。
  final String reportId;

  /// 端末の ID（UUID）。client が初回に作って保存する。
  final String deviceId;

  /// 送った client の版（`0.2.0` など）。admin が古い agent を見つけるのに使う。
  final String agentVersion;

  final DateTime sentAt;
  final HostReport host;

  Map<String, Object?> toJson() => {
    'schemaVersion': schemaVersion,
    'reportId': reportId,
    'deviceId': deviceId,
    'agentVersion': agentVersion,
    'sentAt': sentAt.toUtc().toIso8601String(),
    'host': host.toJson(),
  };

  factory ReportEnvelope.fromJson(Object? json) =>
      readFrom(JsonReader.of(json));

  /// 読めない版なら `$.schemaVersion` の [ProtocolFormatException]。
  static ReportEnvelope readFrom(JsonReader r) {
    final v = r.integer('schemaVersion');
    if (!isSupportedSchema(v)) {
      throw ProtocolFormatException(
        r.pathOf('schemaVersion'),
        'unsupported version $v (supported: $kMinSchemaVersion-$kSchemaVersion)',
      );
    }
    return ReportEnvelope(
      schemaVersion: v,
      reportId: r.string('reportId'),
      deviceId: r.string('deviceId'),
      agentVersion: r.string('agentVersion'),
      sentAt: r.dateTime('sentAt'),
      host: HostReport.readFrom(r.object('host')),
    );
  }
}
