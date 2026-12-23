import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:version_checker_protocol/version_checker_protocol.dart';

Map<String, Object?> _fixture() =>
    jsonDecode(File('test/fixtures/envelope_v1.json').readAsStringSync())
        as Map<String, Object?>;

void main() {
  test('読んで書き戻すと同じ JSON になる', () {
    final json = _fixture();
    final e = ReportEnvelope.fromJson(json);
    expect(e.schemaVersion, kSchemaVersion);
    expect(e.deviceId, '0b7e6c5d-4a3b-4c2d-8e1f-9a8b7c6d5e4f');
    expect(e.host.sources, hasLength(4));
    expect(jsonDecode(jsonEncode(e.toJson())), json);
  });

  test('知らない項目は無視する', () {
    final json = _fixture()..['futureField'] = [1, 2, 3];
    expect(ReportEnvelope.fromJson(json).agentVersion, '0.2.0');
  });

  test('読めない版は schemaVersion の ProtocolFormatException', () {
    for (final v in [0, kSchemaVersion + 1]) {
      final json = _fixture()..['schemaVersion'] = v;
      expect(
        () => ReportEnvelope.fromJson(json),
        throwsA(
          isA<ProtocolFormatException>()
              .having((e) => e.path, 'path', r'$.schemaVersion')
              .having((e) => e.problem, 'problem', contains('unsupported')),
        ),
      );
    }
    expect(isSupportedSchema(kSchemaVersion), isTrue);
  });

  test('必須の項目が無い', () {
    for (final key in [
      'reportId',
      'deviceId',
      'agentVersion',
      'sentAt',
      'host',
    ]) {
      final json = _fixture()..remove(key);
      expect(
        () => ReportEnvelope.fromJson(json),
        throwsA(
          isA<ProtocolFormatException>().having(
            (e) => e.path,
            'path',
            '\$.$key',
          ),
        ),
        reason: key,
      );
    }
    expect(
      () => ReportEnvelope.fromJson('nope'),
      throwsA(isA<ProtocolFormatException>()),
    );
  });

  test('登録の要求と応答', () {
    const req = EnrollRequest(
      enrollToken: 'et_123',
      deviceId: 'd-1',
      host: HostInfo(hostname: 'h', os: HostOs.macos, osVersion: '15.2'),
      agentVersion: '0.2.0',
    );
    final back = EnrollRequest.fromJson(jsonDecode(jsonEncode(req.toJson())));
    expect(back.toJson(), req.toJson());

    const res = EnrollResponse(
      deviceId: 'd-1',
      deviceToken: 'dt_456',
      reportInterval: Duration(hours: 6),
    );
    final json = jsonDecode(jsonEncode(res.toJson()));
    expect((json as Map)['reportIntervalSeconds'], 21600);
    expect(
      EnrollResponse.fromJson(json).reportInterval,
      const Duration(hours: 6),
    );
    expect(
      EnrollResponse.fromJson({'deviceId': 'd', 'deviceToken': 't'})
          .reportInterval,
      isNull,
    );
  });
}
