import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:version_checker_protocol/version_checker_protocol.dart';

Map<String, Object?> _fixture(String name) =>
    jsonDecode(File('test/fixtures/$name').readAsStringSync())
        as Map<String, Object?>;

/// JSON を一度文字列にして戻す（toJson の Map と読んだ Map を同じ形で比べるため）。
Object? _roundTrip(Object? json) => jsonDecode(jsonEncode(json));

void main() {
  group('HostReport', () {
    final json = _fixture('report_v1.json');

    test('読んで書き戻すと同じ JSON になる', () {
      expect(_roundTrip(HostReport.fromJson(json).toJson()), json);
    });

    test('メッセージ・osv・脆弱性・状態を読む', () {
      final r = HostReport.fromJson(json);
      expect(r.os, HostOs.linux);
      final runtimes = r.sources.first;
      expect(runtimes.vulnError!.code, 'vulnCheckFailed');
      expect(runtimes.vulnError!.params, {'detail': 'HTTP 503'});
      final node = runtimes.packages.first;
      expect(node.status, PackageStatus.endOfLife);
      expect(node.notes.map((n) => n.code), [
        'eolCycle',
        'supportUntil',
        'newestCycle',
      ]);
      expect(node.osv, const OsvPackage('Node.js', 'node', '18.20.4'));
      final curl = r.sources[1].packages[1];
      expect(curl.vulns.single.aliases, ['CVE-2024-2398']);
      expect(curl.vulns.single.severity, Severity.high);
      final flatpak = r.sources[2].packages.single;
      expect(flatpak.notes.first, const Message.raw('flathub'));
      expect(r.sources.last.ok, isFalse);
      expect(r.sources.last.error!.params['seconds'], '30');
    });

    test('英語の予備の文は英語の文言表と同じ', () {
      final r = HostReport.fromJson(json);
      final messages = [
        for (final s in r.sources) ...[
          ?s.error,
          ?s.vulnError,
          for (final p in s.packages) ...p.notes,
        ],
      ];
      expect(messages, isNotEmpty);
      for (final m in messages.where((m) => !m.isRaw)) {
        expect(MessageCatalog.en.render(m), m.text, reason: m.code);
      }
    });

    test('状態は JSON の値を使う（client の判定を信じる）', () {
      // 版だけなら upToDate だが、client が outdated と判定したものはそのまま。
      final p = PackageInfo.fromJson({
        'name': 'x',
        'installed': '1.0',
        'latest': '1.0',
        'status': 'outdated',
      });
      expect(p.status, PackageStatus.outdated);
      expect(p.copyWith(upgradeCommand: 'up').status, PackageStatus.outdated);
      // status が無ければ版から決める。
      expect(
        PackageInfo.fromJson({'name': 'x', 'installed': '1.0', 'latest': '2.0'})
            .status,
        PackageStatus.outdated,
      );
    });

    test('古い形（文字列の error・note）も読む', () {
      final s = SourceReport.fromJson({
        'source': {'id': 'apt', 'label': 'apt'},
        'checkedAt': '2026-01-01T00:00:00.000Z',
        'error': 'こわれています',
        'packages': [
          {'name': 'a', 'installed': '1', 'note': 'ソース: b'},
        ],
      });
      expect(s.error, const Message.raw('こわれています'));
      expect(s.packages.single.notes, [const Message.raw('ソース: b')]);
    });

    test('知らない項目は無視する・知らない重大度は unknown', () {
      final p = PackageInfo.fromJson({
        'name': 'a',
        'installed': '1',
        'somethingNew': {'x': 1},
        'vulns': [
          {'id': 'V-1', 'severity': 'catastrophic'},
        ],
      });
      expect(p.vulns.single.severity, Severity.unknown);
    });
  });

  group('壊れた JSON は ProtocolFormatException（どの項目かを示す）', () {
    Matcher at(String path) => throwsA(
      isA<ProtocolFormatException>().having((e) => e.path, 'path', path),
    );

    test('項目が無い', () {
      final json = _fixture('report_v1.json');
      ((json['sources'] as List)[1] as Map)['packages'] = [
        {'name': 'x'},
      ];
      expect(
        () => HostReport.fromJson(json),
        at(r'$.sources[1].packages[0].installed'),
      );
    });

    test('型が違う', () {
      expect(
        () => PackageInfo.fromJson({'name': 1, 'installed': '1'}),
        at(r'$.name'),
      );
      expect(
        () => SourceReport.fromJson({
          'source': {'id': 'a'},
          'checkedAt': '2026-01-01T00:00:00Z',
          'packages': 'nope',
        }),
        at(r'$.packages'),
      );
      expect(
        () => PackageInfo.fromJson({
          'name': 'a',
          'installed': '1',
          'notes': [
            {
              'code': 'x',
              'params': {'n': 1},
            },
          ],
        }),
        at(r'$.notes[0].params.n'),
      );
    });

    test('知らない列挙の値・時刻の形', () {
      expect(
        () => HostInfo.fromJson({'hostname': 'h', 'os': 'beos'}),
        at(r'$.os'),
      );
      expect(
        () => SourceReport.fromJson({
          'source': {'id': 'a'},
          'checkedAt': 'yesterday',
        }),
        at(r'$.checkedAt'),
      );
      expect(
        () => PackageInfo.fromJson({
          'name': 'a',
          'installed': '1',
          'status': 'great',
        }),
        at(r'$.status'),
      );
    });
  });

  test('ApiError: 新しい形と古い形を読み、形が違えば null', () {
    final e = ApiError(Messages.sourceNotFound('x'));
    expect(ApiError.tryParse(jsonEncode(e.toJson()))!.message, e.message);
    expect(
      ApiError.tryParse('{"error":"トークンが違います"}')!.message,
      const Message.raw('トークンが違います'),
    );
    expect(ApiError.tryParse('not json'), isNull);
    expect(ApiError.tryParse('[1]'), isNull);
    expect(ApiError.tryParse('{"ok":true}'), isNull);
  });
}
