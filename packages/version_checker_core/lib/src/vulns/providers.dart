import 'dart:convert';
import 'dart:io';

import '../http.dart';

import 'package:version_checker_protocol/version_checker_protocol.dart';

import 'osv_match.dart';
import 'osv_offline.dart';

/// 脆弱性の情報源。
abstract interface class VulnProvider {
  /// この ecosystem を引けるか。
  bool handles(String ecosystem);

  /// [packages] の脆弱性。見つからなかったものは結果に入れなくてよい。
  Future<Map<OsvPackage, List<Vulnerability>>> lookup(
    List<OsvPackage> packages,
  );
}

/// 脆弱性の調べ方。
enum VulnMode {
  /// 調べない。
  off,

  /// OSV.dev の API に問い合わせる（パッケージ名と版を送る）。
  api,

  /// OSV のデータを落として、この PC の中で照らし合わせる（何も送らない）。
  offline,
}

/// OSV で引ける ecosystem の最初の部分。
const osvTopEcosystems = {
  'npm',
  'PyPI',
  'RubyGems',
  'crates.io',
  'Go',
  'Debian',
  'Ubuntu',
};

// ------------------------------------------------------------ OSV の API

/// OSV.dev の API（https://google.github.io/osv.dev/api/）。
///
/// 1. `querybatch` で、脆弱性のあるパッケージだけを見つける（1 回で最大 1000 件）
/// 2. 見つかったパッケージだけ `query` で詳しい内容を取る
class OsvApiProvider implements VulnProvider {
  OsvApiProvider({this.post = httpPostJson, Uri? baseUrl})
    : baseUrl = baseUrl ?? Uri.parse('https://api.osv.dev/');

  final PostJson post;
  final Uri baseUrl;

  @override
  bool handles(String ecosystem) =>
      osvTopEcosystems.contains(ecosystem.split(':').first);

  static Map<String, Object?> _query(OsvPackage p) => {
    'package': {'ecosystem': p.ecosystem, 'name': p.name},
    'version': p.version,
  };

  @override
  Future<Map<OsvPackage, List<Vulnerability>>> lookup(
    List<OsvPackage> packages,
  ) async {
    final unique = packages.toSet().toList();
    final hits = <OsvPackage>[];
    for (var i = 0; i < unique.length; i += 1000) {
      final chunk = unique.sublist(i, (i + 1000).clamp(0, unique.length));
      final res = jsonDecode(
        await post(
          baseUrl.resolve('v1/querybatch'),
          jsonEncode({'queries': chunk.map(_query).toList()}),
        ),
      ) as Map<String, dynamic>;
      final results = res['results'] as List? ?? const [];
      for (var k = 0; k < results.length && k < chunk.length; k++) {
        final vulns = (results[k] as Map<String, dynamic>)['vulns'] as List?;
        if (vulns != null && vulns.isNotEmpty) hits.add(chunk[k]);
      }
    }
    final details = await mapLimited(hits, 8, (p) async {
      final res = jsonDecode(
        await post(baseUrl.resolve('v1/query'), jsonEncode(_query(p))),
      ) as Map<String, dynamic>;
      return [
        for (final v in res['vulns'] as List? ?? const [])
          toVulnerability(
            v as Map<String, dynamic>,
            fixed: matchAffected(v, p)?.fixed,
          ),
      ];
    });
    return {for (var i = 0; i < hits.length; i++) hits[i]: details[i]};
  }
}

// ------------------------------------------------------------ Node.js

/// Node.js の公式のリリース一覧（`nodejs.org/dist/index.json`）の `security` 印で調べる。
/// 同じメジャー版で、入っている版より新しいセキュリティリリースがあれば脆弱性ありとする。
class NodeReleaseProvider implements VulnProvider {
  NodeReleaseProvider({this.fetchText = httpGetText});

  final FetchText fetchText;
  List<dynamic>? _releases;
  DateTime? _fetchedAt;

  static const ecosystem = 'Node.js';

  @override
  bool handles(String eco) => eco == ecosystem;

  @override
  Future<Map<OsvPackage, List<Vulnerability>>> lookup(
    List<OsvPackage> packages,
  ) async {
    if (_releases == null ||
        DateTime.now().difference(_fetchedAt!) > const Duration(hours: 1)) {
      _releases = jsonDecode(
        await fetchText(Uri.parse('https://nodejs.org/dist/index.json')),
      ) as List;
      _fetchedAt = DateTime.now();
    }
    return {
      for (final p in packages)
        if (nodeSecurityReleases(_releases!, p.version) case final v
            when v.isNotEmpty)
          p: v,
    };
  }
}

/// [installed] より新しい、同じメジャー版のセキュリティリリース（新しい順）。
List<Vulnerability> nodeSecurityReleases(
  List<dynamic> releases,
  String installed,
) {
  final major = installed.replaceFirst('v', '').split('.').first;
  final list = <Vulnerability>[];
  for (final r in releases.cast<Map<String, dynamic>>()) {
    final v = (r['version'] as String).replaceFirst('v', '');
    if (v.contains('-') || v.split('.').first != major) continue;
    if (r['security'] != true || compareSemver(v, installed) <= 0) continue;
    list.add(
      Vulnerability(
        id: 'NODE-SECURITY-v$v',
        summary: 'v$v is a security release',
        fixed: v,
      ),
    );
  }
  return list;
}

// ------------------------------------------------------------ まとめて付ける

/// 情報源を使い分けて、パッケージに脆弱性を付ける。
class VulnScanner {
  VulnScanner(this.providers);

  /// [mode] に合った情報源を用意する。[cacheDir] は offline のときにデータを置く場所。
  factory VulnScanner.forMode(
    VulnMode mode, {
    String? cacheDir,
    void Function(String)? log,
  }) => VulnScanner([
    NodeReleaseProvider(),
    if (mode == VulnMode.api) OsvApiProvider(),
    if (mode == VulnMode.offline)
      OsvOfflineProvider(cacheDir ?? defaultOsvCacheDir(), log: log),
  ]);

  final List<VulnProvider> providers;

  /// 脆弱性を付けた一覧と、調べられなかった情報源の理由（無ければ null）を返す。
  /// Debian・Ubuntu は HIGH 以上だけを残す。
  Future<(List<PackageInfo>, Message?)> annotate(
    List<PackageInfo> packages,
  ) async {
    final byProvider = <VulnProvider, List<OsvPackage>>{};
    for (final p in packages) {
      final osv = p.osv;
      if (osv == null) continue;
      final provider = providers
          .where((v) => v.handles(osv.ecosystem))
          .firstOrNull;
      if (provider != null) (byProvider[provider] ??= []).add(osv);
    }
    final found = <OsvPackage, List<Vulnerability>>{};
    final errors = <String>[];
    await Future.wait(
      byProvider.entries.map((e) async {
        try {
          found.addAll(await e.key.lookup(e.value));
        } catch (err) {
          errors.add(err is HttpException ? err.message : err.toString());
        }
      }),
    );
    final result = [
      for (final p in packages)
        if (p.osv != null && found[p.osv] != null)
          p.copyWith(vulns: _arrange(p.osv!.ecosystem, found[p.osv]!))
        else
          p,
    ];
    return (
      result,
      errors.isEmpty ? null : Messages.vulnCheckFailed(errors.join(' / ')),
    );
  }

  static List<Vulnerability> _arrange(String ecosystem, List<Vulnerability> v) {
    final seen = <String>{};
    return [
      for (final x in v)
        if (keepVulnerability(ecosystem, x) && seen.add(x.id)) x,
    ]..sort((a, b) {
      final c = a.severity.index.compareTo(b.severity.index);
      return c != 0 ? c : a.id.compareTo(b.id);
    });
  }
}

/// OSV のデータを置く既定の場所（OS のキャッシュの場所）。
String defaultOsvCacheDir() {
  final env = Platform.environment;
  final sep = Platform.pathSeparator;
  if (Platform.isWindows) {
    final base = env['LOCALAPPDATA'] ?? env['TEMP'] ?? '.';
    return '$base${sep}version-checker${sep}osv';
  }
  final home = env['HOME'] ?? '.';
  if (Platform.isMacOS) return '$home/Library/Caches/version-checker/osv';
  final xdg = env['XDG_CACHE_HOME'];
  return '${xdg != null && xdg.isNotEmpty ? xdg : '$home/.cache'}/version-checker/osv';
}
