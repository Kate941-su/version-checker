import 'dart:convert';

import 'host_info.dart';
import 'json.dart';
import 'message.dart';

/// API が失敗したときの本文（`{"error": {"code": ..., "params": ..., "text": ...}}`）。
///
/// `serve` の API と admin の API で同じ形を使う。
class ApiError {
  const ApiError(this.message);

  final Message message;

  Map<String, Object?> toJson() => {'error': message.toJson()};

  /// 本文を読む。形が違えば null。古い形（`{"error": "文"}`）も読む。
  static ApiError? tryParse(String body) {
    try {
      final r = JsonReader.of(jsonDecode(body));
      if (!r.has('error')) return null;
      return ApiError(Message.readFrom(r.raw('error'), r.pathOf('error')));
    } on FormatException {
      return null;
    } on ProtocolFormatException {
      return null;
    }
  }
}

/// 端末の登録（`POST /api/v1/enroll`）で client が送るもの。
class EnrollRequest {
  const EnrollRequest({
    required this.enrollToken,
    required this.deviceId,
    required this.host,
    required this.agentVersion,
  });

  /// admin が発行した登録トークン。
  final String enrollToken;

  /// client が作った端末の ID（UUID）。
  final String deviceId;
  final HostInfo host;
  final String agentVersion;

  Map<String, Object?> toJson() => {
    'enrollToken': enrollToken,
    'deviceId': deviceId,
    'host': host.toJson(),
    'agentVersion': agentVersion,
  };

  factory EnrollRequest.fromJson(Object? json) => readFrom(JsonReader.of(json));

  static EnrollRequest readFrom(JsonReader r) => EnrollRequest(
    enrollToken: r.string('enrollToken'),
    deviceId: r.string('deviceId'),
    host: HostInfo.readFrom(r.object('host')),
    agentVersion: r.string('agentVersion'),
  );
}

/// 端末の登録に admin が返すもの。
class EnrollResponse {
  const EnrollResponse({
    required this.deviceId,
    required this.deviceToken,
    this.reportInterval,
  });

  final String deviceId;

  /// レポートを送るときの `Authorization: Bearer` に使う。admin はハッシュだけを持つ。
  final String deviceToken;

  /// admin がすすめる送信の間隔。null なら client の既定（6 時間）。
  final Duration? reportInterval;

  Map<String, Object?> toJson() => {
    'deviceId': deviceId,
    'deviceToken': deviceToken,
    if (reportInterval != null)
      'reportIntervalSeconds': reportInterval!.inSeconds,
  };

  factory EnrollResponse.fromJson(Object? json) =>
      readFrom(JsonReader.of(json));

  static EnrollResponse readFrom(JsonReader r) => EnrollResponse(
    deviceId: r.string('deviceId'),
    deviceToken: r.string('deviceToken'),
    reportInterval: switch (r.optInt('reportIntervalSeconds')) {
      final s? => Duration(seconds: s),
      null => null,
    },
  );
}
