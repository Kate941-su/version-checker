import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:version_checker_core/src/sources/linux.dart';
import 'package:version_checker_core/src/vulns/osv_match.dart';
import 'package:version_checker_core/src/vulns/zip_reader.dart';
import 'package:version_checker_core/version_checker_core.dart';

void main() {
  group('Debian の版', () {
    test('dpkg と同じ順番', () {
      expect(compareDebianVersions('1.0~rc1', '1.0'), lessThan(0));
      expect(
        compareDebianVersions('7.81.0-1ubuntu1.14', '7.81.0-1ubuntu1.15'),
        lessThan(0),
      );
      expect(compareDebianVersions('1:1.0', '2.0'), greaterThan(0));
      expect(compareDebianVersions('1.0-1', '1.0-1+b1'), lessThan(0));
      expect(compareDebianVersions('1.0a', '1.0'), greaterThan(0));
      expect(compareDebianVersions('1.0', '1.0-0'), 0);
      expect(
        compareDebianVersions('7.88.1-10', '7.88.1-10+deb12u4'),
        lessThan(0),
      );
      expect(compareDebianVersions('2.10', '2.9'), greaterThan(0));
    });
  });

  test('semver', () {
    expect(compareSemver('1.22.0-0', '1.22.0'), lessThan(0));
    expect(compareSemver('1.2.3-alpha', '1.2.3-alpha.1'), lessThan(0));
    expect(compareSemver('1.2.3-alpha.1', '1.2.3-beta'), lessThan(0));
    expect(compareSemver('1.10.0', '1.9.0'), greaterThan(0));
    expect(compareSemver('v1.2.3+build', '1.2.3'), 0);
  });

  group('範囲の判定', () {
    Map<String, dynamic> affected(
      List<Map<String, String>> events, {
      String type = 'SEMVER',
      List<String> versions = const [],
    }) => {
      'ranges': [
        {'type': type, 'events': events},
      ],
      'versions': versions,
    };

    test('Go の 2 つの系列', () {
      final a = affected([
        {'introduced': '0'},
        {'fixed': '1.21.8'},
        {'introduced': '1.22.0-0'},
        {'fixed': '1.22.1'},
      ]);
      expect(evaluateAffected(a, 'Go', '1.22.0')?.fixed, '1.22.1');
      expect(evaluateAffected(a, 'Go', '1.21.0')?.fixed, '1.21.8');
      expect(evaluateAffected(a, 'Go', '1.21.8'), isNull);
      expect(evaluateAffected(a, 'Go', '1.22.1'), isNull);
    });

    test('last_affected と、直っていないもの', () {
      final a = affected([
        {'introduced': '2.0.0'},
        {'last_affected': '2.3.0'},
      ]);
      expect(evaluateAffected(a, 'npm', '2.3.0'), isNotNull);
      expect(evaluateAffected(a, 'npm', '2.3.0')!.fixed, isNull);
      expect(evaluateAffected(a, 'npm', '2.3.1'), isNull);
      expect(evaluateAffected(a, 'npm', '1.9.0'), isNull);
    });

    test('Debian の版で比べる', () {
      final a = affected([
        {'introduced': '0'},
        {'fixed': '7.88.1-10+deb12u4'},
      ], type: 'ECOSYSTEM');
      expect(
        evaluateAffected(a, 'Debian:12', '7.88.1-10')?.fixed,
        '7.88.1-10+deb12u4',
      );
      expect(evaluateAffected(a, 'Debian:12', '7.88.1-10+deb12u4'), isNull);
    });

    test('versions に載っている版', () {
      final a = affected([], versions: ['1.0.0']);
      expect(evaluateAffected(a, 'PyPI', '1.0.0'), isNotNull);
      expect(evaluateAffected(a, 'PyPI', '1.0.1'), isNull);
    });

    test('パッケージ名を合わせる（PyPI は表記の揺れを許す）', () {
      final vuln = {
        'affected': [
          {
            'package': {'ecosystem': 'PyPI', 'name': 'Foo_Bar'},
            'ranges': [
              {
                'type': 'ECOSYSTEM',
                'events': [
                  {'introduced': '0'},
                  {'fixed': '2.0'},
                ],
              },
            ],
          },
        ],
      };
      expect(
        matchAffected(vuln, const OsvPackage('PyPI', 'foo-bar', '1.5'))?.fixed,
        '2.0',
      );
      expect(
        matchAffected(vuln, const OsvPackage('npm', 'foo-bar', '1.5')),
        isNull,
      );
    });
  });

  group('重大度', () {
    test('CVSS v3 の基本値', () {
      expect(
        cvss3BaseScore('CVSS:3.1/AV:N/AC:L/PR:N/UI:N/S:U/C:H/I:H/A:H'),
        9.8,
      );
      expect(
        cvss3BaseScore('CVSS:3.1/AV:N/AC:L/PR:H/UI:N/S:U/C:H/I:H/A:H'),
        7.2,
      );
      expect(
        cvss3BaseScore('CVSS:3.1/AV:N/AC:L/PR:N/UI:R/S:C/C:L/I:L/A:N'),
        6.1,
      );
      expect(
        cvss3BaseScore('CVSS:3.1/AV:L/AC:L/PR:L/UI:N/S:U/C:H/I:H/A:H'),
        7.8,
      );
      expect(cvss3BaseScore('CVSS:3.1/AV:N/AC:L/PR:N/UI:N/S:U/C:N/I:N/A:N'), 0);
      expect(cvss3BaseScore('CVSS:4.0/AV:N'), isNull);
    });

    test('Ubuntu 自身の重大度を優先', () {
      expect(
        severityOf({
          'severity': [
            {
              'type': 'CVSS_V3',
              'score': 'CVSS:3.1/AV:N/AC:L/PR:N/UI:N/S:U/C:H/I:H/A:H',
            },
            {'type': 'Ubuntu', 'score': 'medium'},
          ],
        }),
        Severity.medium,
      );
    });
    test('GitHub Advisory の重大度', () {
      expect(
        severityOf({
          'database_specific': {'severity': 'MODERATE'},
        }),
        Severity.medium,
      );
    });
    test('CVSS から', () {
      expect(
        severityOf({
          'severity': [
            {
              'type': 'CVSS_V3',
              'score': 'CVSS:3.1/AV:N/AC:L/PR:H/UI:N/S:U/C:H/I:H/A:H',
            },
          ],
        }),
        Severity.high,
      );
      expect(severityOf({}), Severity.unknown);
    });
  });

  group('apt', () {
    test('os-release から ecosystem', () {
      expect(debianOsvEcosystem('ID=debian\nVERSION_ID="12"\n'), 'Debian:12');
      expect(
        debianOsvEcosystem(
          'ID=ubuntu\nVERSION="22.04.4 LTS (Jammy Jellyfish)"\nVERSION_ID="22.04"\n',
        ),
        'Ubuntu:22.04:LTS',
      );
      expect(
        debianOsvEcosystem(
          'ID=ubuntu\nVERSION="24.10 (Oracular Oriole)"\nVERSION_ID="24.10"\n',
        ),
        'Ubuntu:24.10',
      );
      expect(debianOsvEcosystem('ID=linuxmint\nVERSION_ID="21.3"\n'), isNull);
      expect(
        debianOsvEcosystem('ID=debian\nPRETTY_NAME="Debian trixie/sid"\n'),
        isNull,
      );
    });

    test('ソースパッケージで引く', () {
      final list = parseDpkgQuery(
        'ii \tlibcurl4\t7.88.1-10+b1\tcurl\t7.88.1-10\nii \tbash\t5.2-1\t\t\n',
        const {},
        ecosystem: 'Debian:12',
      );
      expect(
        list.first.osv,
        const OsvPackage('Debian:12', 'curl', '7.88.1-10'),
      );
      expect(list.first.notes, [Messages.sourcePackage('curl')]);
      expect(list.last.osv, const OsvPackage('Debian:12', 'bash', '5.2-1'));
      expect(parseDpkgQuery('ii \tbash\t5.2-1\n', const {}).single.osv, isNull);
    });
  });

  group('VulnScanner', () {
    test('Debian・Ubuntu は HIGH 以上だけ、ほかは全部・重い順', () async {
      final scanner = VulnScanner([
        _FakeProvider({
          'curl': const [
            Vulnerability(id: 'D-1', severity: Severity.medium),
            Vulnerability(id: 'D-2', severity: Severity.critical, fixed: '2'),
            Vulnerability(id: 'D-3'),
            Vulnerability(id: 'D-4', severity: Severity.high),
          ],
          'lodash': const [
            Vulnerability(id: 'G-1', severity: Severity.low),
            Vulnerability(id: 'G-2'),
            Vulnerability(id: 'G-3', severity: Severity.high),
          ],
          'only-low': const [Vulnerability(id: 'D-9', severity: Severity.low)],
        }),
      ]);
      final (list, err) = await scanner.annotate(const [
        PackageInfo(
          name: 'libcurl4',
          installed: '1',
          osv: OsvPackage('Debian:12', 'curl', '1'),
        ),
        PackageInfo(
          name: 'lodash',
          installed: '1',
          osv: OsvPackage('npm', 'lodash', '1'),
        ),
        PackageInfo(
          name: 'x',
          installed: '1',
          osv: OsvPackage('Ubuntu:22.04:LTS', 'only-low', '1'),
        ),
        PackageInfo(name: 'brew-thing', installed: '1'),
      ]);
      expect(err, isNull);
      expect(list[0].vulns.map((v) => v.id), ['D-2', 'D-4']);
      expect(list[0].worstSeverity, Severity.critical);
      expect(list[0].hasUnfixedVuln, isTrue);
      expect(list[1].vulns.map((v) => v.id), ['G-3', 'G-1', 'G-2']);
      expect(list[2].vulnerable, isFalse);
      expect(list[3].vulnerable, isFalse);
      expect(list[1].needsAttention, isTrue);
    });

    test('情報源の失敗は理由にして、一覧はそのまま返す', () async {
      final scanner = VulnScanner([_FakeProvider(const {}, fail: true)]);
      final (list, err) = await scanner.annotate(const [
        PackageInfo(
          name: 'a',
          installed: '1',
          osv: OsvPackage('npm', 'a', '1'),
        ),
      ]);
      expect(list.single.name, 'a');
      expect(err!.code, 'vulnCheckFailed');
      expect(err.params['detail'], contains('だめ'));
    });

    test('JSON にして戻しても同じ', () {
      const p = PackageInfo(
        name: 'a',
        installed: '1',
        vulns: [
          Vulnerability(
            id: 'GHSA-x',
            summary: 's',
            severity: Severity.high,
            fixed: '2',
            aliases: ['CVE-1'],
          ),
        ],
      );
      final back = PackageInfo.fromJson(
        jsonDecode(jsonEncode(p.toJson())) as Map<String, Object?>,
      );
      expect(back.vulns.single.toJson(), p.vulns.single.toJson());
      expect(back.vulns.single.url, 'https://osv.dev/vulnerability/GHSA-x');
    });
  });

  test('OSV の API（querybatch で見つけて query で詳しく）', () async {
    final calls = <String>[];
    final provider = OsvApiProvider(
      post: (uri, body) async {
        calls.add(uri.path);
        final j = jsonDecode(body) as Map<String, dynamic>;
        if (uri.path.endsWith('querybatch')) {
          final qs = j['queries'] as List;
          return jsonEncode({
            'results': [
              for (final q in qs)
                (q['package']['name'] == 'lodash')
                    ? {
                        'vulns': [
                          {'id': 'GHSA-1'},
                        ],
                      }
                    : {},
            ],
          });
        }
        return jsonEncode({
          'vulns': [
            {
              'id': 'GHSA-1',
              'summary': 'Command Injection',
              'aliases': ['CVE-2021-23337'],
              'database_specific': {'severity': 'HIGH'},
              'affected': [
                {
                  'package': {'ecosystem': 'npm', 'name': 'lodash'},
                  'ranges': [
                    {
                      'type': 'SEMVER',
                      'events': [
                        {'introduced': '0'},
                        {'fixed': '4.17.21'},
                      ],
                    },
                  ],
                },
              ],
            },
          ],
        });
      },
    );
    final r = await provider.lookup(const [
      OsvPackage('npm', 'lodash', '4.17.20'),
      OsvPackage('npm', 'left-pad', '1.3.0'),
    ]);
    expect(calls, ['/v1/querybatch', '/v1/query']);
    final v = r[const OsvPackage('npm', 'lodash', '4.17.20')]!.single;
    expect((v.id, v.severity, v.fixed), ('GHSA-1', Severity.high, '4.17.21'));
    expect(v.aliases, ['CVE-2021-23337']);
  });

  test('Node.js のセキュリティリリース', () {
    final releases = [
      {'version': 'v27.0.0-alpha.1', 'security': true},
      {'version': 'v26.15.1', 'security': false},
      {'version': 'v26.15.0', 'security': true},
      {'version': 'v26.14.0', 'security': true},
      {'version': 'v26.13.0', 'security': false},
      {'version': 'v24.9.0', 'security': true},
    ];
    expect(nodeSecurityReleases(releases, '26.13.0').map((v) => v.fixed), [
      '26.15.0',
      '26.14.0',
    ]);
    expect(nodeSecurityReleases(releases, '26.15.0'), isEmpty);
  });

  group('落としたデータで照らし合わせる', () {
    late Directory dir;
    late HttpServer server;
    var downloads = 0, notModified = 0;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('osv_test');
      downloads = 0;
      notModified = 0;
      final zip = _zip({
        'GHSA-1.json': jsonEncode({
          'id': 'GHSA-1',
          'summary': 'bad',
          'database_specific': {'severity': 'CRITICAL'},
          'affected': [
            {
              'package': {'ecosystem': 'npm', 'name': 'lodash'},
              'ranges': [
                {
                  'type': 'SEMVER',
                  'events': [
                    {'introduced': '0'},
                    {'fixed': '4.17.21'},
                  ],
                },
              ],
            },
          ],
        }),
        'GHSA-2.json': jsonEncode({
          'id': 'GHSA-2',
          'withdrawn': '2024-01-01T00:00:00Z',
          'affected': [
            {
              'package': {'ecosystem': 'npm', 'name': 'lodash'},
              'versions': ['4.17.20'],
            },
          ],
        }),
        'GHSA-3.json': jsonEncode({
          'id': 'GHSA-3',
          'affected': [
            {
              'package': {'ecosystem': 'npm', 'name': 'other'},
              'versions': ['1.0.0'],
            },
          ],
        }),
      });
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        const lm = 'Tue, 22 Dec 2026 10:00:00 GMT';
        if (req.uri.path != '/npm/all.zip') {
          req.response.statusCode = 404;
        } else if (req.headers.value(HttpHeaders.ifModifiedSinceHeader) == lm) {
          notModified++;
          req.response.statusCode = 304;
        } else {
          downloads++;
          req.response.headers.set(HttpHeaders.lastModifiedHeader, lm);
          req.response.add(zip);
        }
        await req.response.close();
      });
    });
    tearDown(() async {
      await server.close(force: true);
      await dir.delete(recursive: true);
    });

    OsvOfflineProvider provider({Duration maxAge = const Duration(hours: 1)}) =>
        OsvOfflineProvider(
          dir.path,
          maxAge: maxAge,
          baseUrl: Uri.parse('http://127.0.0.1:${server.port}/'),
        );

    test('落として索引を作り、照らし合わせる（取り下げられたものは除く）', () async {
      final r = await provider().lookup(const [
        OsvPackage('npm', 'lodash', '4.17.20'),
        OsvPackage('npm', 'lodash-es', '1.0.0'),
      ]);
      expect(r.keys, [const OsvPackage('npm', 'lodash', '4.17.20')]);
      final v = r.values.single.single;
      expect(
        (v.id, v.severity, v.fixed),
        ('GHSA-1', Severity.critical, '4.17.21'),
      );
      expect(downloads, 1);
      expect(
        dir.listSync().map((f) => f.uri.pathSegments.last).toSet(),
        containsAll(['npm.zip', 'npm.meta.json', 'npm.npm.index.json']),
      );
    });

    test('新しければ取り直さない・古ければ変わったかだけ聞く', () async {
      await provider().lookup(const [OsvPackage('npm', 'lodash', '4.17.20')]);
      await provider().lookup(const [OsvPackage('npm', 'lodash', '4.17.20')]);
      expect((downloads, notModified), (1, 0));
      final r = await provider(maxAge: Duration.zero)
          .lookup(const [OsvPackage('npm', 'lodash', '4.17.21')]);
      expect((downloads, notModified), (1, 1));
      expect(r, isEmpty, reason: '直った版なので影響なし');
    });

    test('ZipReader（deflate と無圧縮）', () async {
      final f = File('${dir.path}/t.zip')
        ..writeAsBytesSync(
          _zip({'a.json': '{"x":1}', 'b.txt': 'hello'}, deflate: false),
        );
      final z = await ZipReader.open(f.path);
      addTearDown(z.close);
      expect(z.entries.map((e) => e.name), ['a.json', 'b.txt']);
      expect(utf8.decode(await z.read(z.entries.last)), 'hello');
    });
  });
}

class _FakeProvider implements VulnProvider {
  _FakeProvider(this.byName, {this.fail = false});
  final Map<String, List<Vulnerability>> byName;
  final bool fail;

  @override
  bool handles(String ecosystem) => true;

  @override
  Future<Map<OsvPackage, List<Vulnerability>>> lookup(
    List<OsvPackage> packages,
  ) async {
    if (fail) throw Exception('だめでした');
    return {
      for (final p in packages)
        if (byName[p.name] != null) p: byName[p.name]!,
    };
  }
}

/// テスト用の小さな zip を作る。
Uint8List _zip(Map<String, String> files, {bool deflate = true}) {
  final out = BytesBuilder();
  final central = BytesBuilder();
  void u16(BytesBuilder b, int v) => b.add([v & 0xFF, v >> 8 & 0xFF]);
  void u32(BytesBuilder b, int v) =>
      b.add([v & 0xFF, v >> 8 & 0xFF, v >> 16 & 0xFF, v >> 24 & 0xFF]);
  for (final MapEntry(key: name, value: text) in files.entries) {
    final raw = utf8.encode(text);
    final data = deflate ? ZLibEncoder(raw: true).convert(raw) : raw;
    final nameBytes = utf8.encode(name);
    final offset = out.length;
    u32(out, 0x04034b50);
    u16(out, 20);
    u16(out, 0);
    u16(out, deflate ? 8 : 0);
    u32(out, 0); // 時刻
    u32(out, 0); // CRC（この読み手は確かめない）
    u32(out, data.length);
    u32(out, raw.length);
    u16(out, nameBytes.length);
    u16(out, 0);
    out
      ..add(nameBytes)
      ..add(data);
    u32(central, 0x02014b50);
    u16(central, 20);
    u16(central, 20);
    u16(central, 0);
    u16(central, deflate ? 8 : 0);
    u32(central, 0);
    u32(central, 0);
    u32(central, data.length);
    u32(central, raw.length);
    u16(central, nameBytes.length);
    u16(central, 0);
    u16(central, 0);
    u16(central, 0);
    u16(central, 0);
    u32(central, 0);
    u32(central, offset);
    central.add(nameBytes);
  }
  final cdOffset = out.length;
  final cd = central.takeBytes();
  out.add(cd);
  u32(out, 0x06054b50);
  u16(out, 0);
  u16(out, 0);
  u16(out, files.length);
  u16(out, files.length);
  u32(out, cd.length);
  u32(out, cdOffset);
  u16(out, 0);
  return out.takeBytes();
}
