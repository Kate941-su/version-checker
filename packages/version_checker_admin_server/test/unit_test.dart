import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:version_checker_admin_server/version_checker_admin_server.dart';

HostReport fixture() => HostReport.fromJson(
  jsonDecode(
    File('../version_checker_protocol/test/fixtures/report_v1.json')
        .readAsStringSync(),
  ) as Map<String, Object?>,
);

void main() {
  group('トークン', () {
    test('テナント ID を中に持ち、種類が違えば読まない', () {
      final tenant = newUuid();
      final t = newToken(TokenKind.device, tenant);
      expect(t, startsWith('vcd_'));
      expect(tenantOfToken(t, TokenKind.device), tenant);
      expect(tenantOfToken(t, TokenKind.enroll), isNull);
      expect(tenantOfToken('vcd_short_x', TokenKind.device), isNull);
      // 乱数の部分に _ や - が入っても読める
      for (var i = 0; i < 200; i++) {
        expect(
          tenantOfToken(newToken(TokenKind.session, tenant), TokenKind.session),
          tenant,
        );
      }
      expect(
        tenantOfToken('free-form-token-from-env-123', TokenKind.enroll),
        isNull,
      );
    });

    test('ハッシュは同じトークンで同じ、違えば違う', () {
      final a = newToken(TokenKind.enroll, newUuid());
      expect(hashToken(a), hashToken(a));
      expect(hashToken(a), isNot(hashToken('${a}x')));
    });

    test('UUID', () {
      final id = newUuid();
      expect(isUuid(id), isTrue);
      expect(id[14], '4');
      expect(isUuid('not-a-uuid'), isFalse);
    });
  });

  test('パスワードのハッシュ', () {
    final h = hashPassword('correct horse', iterations: 1000);
    expect(h, startsWith(r'pbkdf2-sha256$1000$'));
    expect(verifyPassword('correct horse', h), isTrue);
    expect(verifyPassword('wrong horse', h), isFalse);
    expect(verifyPassword('correct horse', 'garbage'), isFalse);
    // 塩が毎回違う
    expect(
      hashPassword('x', iterations: 10),
      isNot(hashPassword('x', iterations: 10)),
    );
  });

  test('PBKDF2-HMAC-SHA256 は RFC 7914 の例と同じ値を出す', () {
    // RFC 7914 §11: P="passwd", S="salt", c=1, dkLen=64 の先頭 32 バイト
    final stored =
        'pbkdf2-sha256\$1\$${base64.encode(utf8.encode('salt'))}\$'
        '${base64.encode(_hex('55ac046e56e3089fec1691c22544b605f94185216dde0465e68b9d57c20dacbc'))}';
    expect(verifyPassword('passwd', stored), isTrue);
  });

  test('回数の制限は使い切ると待つ時間を返し、時間がたてば戻る', () {
    var now = DateTime(2026, 1, 1);
    final l = RateLimiter(
      capacity: 2,
      per: const Duration(hours: 1),
      now: () => now,
    );
    expect(l.take('a'), isNull);
    expect(l.take('a'), isNull);
    final wait = l.take('a');
    expect(wait, isNotNull);
    expect(wait!.inMinutes, inInclusiveRange(29, 30));
    expect(l.take('b'), isNull, reason: 'キーごとに別');
    now = now.add(const Duration(minutes: 31));
    expect(l.take('a'), isNull);
  });

  group('版の条件', () {
    test('読む', () {
      expect(VersionCondition.tryParse('<20').toString(), '<20');
      expect(VersionCondition.tryParse(' >= 1.2.3 ').toString(), '>=1.2.3');
      expect(VersionCondition.tryParse('20').toString(), '=20');
      expect(VersionCondition.tryParse('==1.0').toString(), '=1.0');
      expect(VersionCondition.tryParse('<'), isNull);
      expect(VersionCondition.tryParse(''), isNull);
    });

    test('比べる', () {
      final lt = VersionCondition.tryParse('<20')!;
      expect(lt.matches('18.20.4'), isTrue);
      expect(lt.matches('20.0.0'), isFalse);
      expect(lt.matches('22.1.0'), isFalse);
      final eq = VersionCondition.tryParse('=20')!;
      expect(eq.matches('20.11.1'), isTrue);
      expect(eq.matches('20'), isTrue);
      expect(eq.matches('200.1'), isFalse);
      expect(
        VersionCondition.tryParse('>=3.0.13')!.matches('3.0.13-0+deb12u1'),
        isTrue,
      );
    });
  });

  test('中身のハッシュは調べた時刻に左右されない', () {
    final a = fixture();
    final later = HostReport(
      hostname: a.hostname,
      os: a.os,
      osVersion: a.osVersion,
      checkedAt: a.checkedAt.add(const Duration(hours: 6)),
      sources: [
        for (final s in a.sources)
          SourceReport(
            source: s.source,
            checkedAt: s.checkedAt.add(const Duration(hours: 6)),
            elapsed: s.elapsed + const Duration(seconds: 3),
            packages: s.packages,
            error: s.error,
            vulnError: s.vulnError,
          ),
      ],
    );
    expect(contentHash(later), contentHash(a));
    final changed = HostReport(
      hostname: a.hostname,
      os: a.os,
      osVersion: a.osVersion,
      checkedAt: a.checkedAt,
      sources: a.sources.skip(1).toList(),
    );
    expect(contentHash(changed), isNot(contentHash(a)));
  });

  test('API の型は JSON を往復する', () {
    final d = DeviceSummary(
      id: newUuid(),
      hostname: 'web-01',
      os: 'linux',
      osVersion: 'Debian 12',
      agentVersion: '0.2.0',
      agentOutdated: true,
      enrolledAt: DateTime.utc(2026, 12, 1),
      lastReportAt: DateTime.utc(2026, 12, 22, 9),
      stale: false,
      packageCount: 120,
      outdated: 3,
      eol: 1,
      unknown: 2,
      vulns: 4,
      vulnCritical: 1,
      vulnHigh: 3,
      vulnMedium: 0,
      vulnLow: 0,
      failedSources: 1,
    );
    final page = ResultPage(total: 1, page: 1, pageSize: 50, items: [d]);
    final back = ResultPage.fromJson(
      jsonDecode(jsonEncode(page.toJson((x) => x.toJson()))),
      DeviceSummary.fromJson,
    );
    expect(jsonEncode(back.items.single.toJson()), jsonEncode(d.toJson()));
    expect(back.pageCount, 1);
  });
}

List<int> _hex(String s) => [
  for (var i = 0; i < s.length; i += 2)
    int.parse(s.substring(i, i + 2), radix: 16),
];
