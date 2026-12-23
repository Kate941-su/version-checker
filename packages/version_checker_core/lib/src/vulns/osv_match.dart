import 'dart:math' as math;

import 'package:version_checker_protocol/version_checker_protocol.dart';

// ------------------------------------------------------------ 版の比べ方

/// ecosystem に合った版の比べ方。
int compareEcosystemVersions(String ecosystem, String a, String b) {
  final top = ecosystem.split(':').first;
  if (top == 'Debian' || top == 'Ubuntu') return compareDebianVersions(a, b);
  if (top == 'npm' || top == 'crates.io' || top == 'Go') {
    return compareSemver(a, b);
  }
  return compareVersions(a, b);
}

/// Debian の版（`[epoch:]upstream[-revision]`）を dpkg と同じ規則で比べる。
int compareDebianVersions(String a, String b) {
  (int, String, String) split(String v) {
    var s = v.trim();
    var epoch = 0;
    final colon = s.indexOf(':');
    if (colon > 0 && int.tryParse(s.substring(0, colon)) != null) {
      epoch = int.parse(s.substring(0, colon));
      s = s.substring(colon + 1);
    }
    final dash = s.lastIndexOf('-');
    return dash < 0
        ? (epoch, s, '')
        : (epoch, s.substring(0, dash), s.substring(dash + 1));
  }

  final (ea, ua, ra) = split(a);
  final (eb, ub, rb) = split(b);
  if (ea != eb) return ea.compareTo(eb);
  final u = _verrevcmp(ua, ub);
  return u != 0 ? u : _verrevcmp(ra, rb);
}

bool _isDigit(int c) => c >= 0x30 && c <= 0x39;
bool _isAlpha(int c) => (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A);

/// dpkg の文字の順番: `~` が最も小さく、次に「終わり」、英字、その他の記号。
int _order(int c) {
  if (_isDigit(c)) return 0;
  if (_isAlpha(c)) return c;
  if (c == 0x7E) return -1; // ~
  return c + 256;
}

int _verrevcmp(String a, String b) {
  final x = a.codeUnits, y = b.codeUnits;
  var i = 0, j = 0;
  while (i < x.length || j < y.length) {
    var firstDiff = 0;
    while ((i < x.length && !_isDigit(x[i])) ||
        (j < y.length && !_isDigit(y[j]))) {
      final ac = i < x.length ? _order(x[i]) : 0;
      final bc = j < y.length ? _order(y[j]) : 0;
      if (ac != bc) return ac - bc;
      i++;
      j++;
    }
    while (i < x.length && x[i] == 0x30) {
      i++;
    }
    while (j < y.length && y[j] == 0x30) {
      j++;
    }
    while (i < x.length && _isDigit(x[i]) && j < y.length && _isDigit(y[j])) {
      if (firstDiff == 0) firstDiff = x[i] - y[j];
      i++;
      j++;
    }
    if (i < x.length && _isDigit(x[i])) return 1;
    if (j < y.length && _isDigit(y[j])) return -1;
    if (firstDiff != 0) return firstDiff;
  }
  return 0;
}

/// semver 2.0 の順番（プレリリースは正式版より前、`+` 以降は無視）。先頭の `v` は外す。
int compareSemver(String a, String b) {
  (List<int>, List<String>?) parse(String v) {
    var s = v.trim().replaceFirst(RegExp(r'^v'), '');
    final plus = s.indexOf('+');
    if (plus >= 0) s = s.substring(0, plus);
    final dash = s.indexOf('-');
    final core = dash < 0 ? s : s.substring(0, dash);
    final pre = dash < 0 ? null : s.substring(dash + 1).split('.');
    final nums = core.split('.').map((p) => int.tryParse(p) ?? 0).toList();
    while (nums.length < 3) {
      nums.add(0);
    }
    return (nums, pre);
  }

  final (na, pa) = parse(a);
  final (nb, pb) = parse(b);
  for (var i = 0; i < math.max(na.length, nb.length); i++) {
    final x = i < na.length ? na[i] : 0, y = i < nb.length ? nb[i] : 0;
    if (x != y) return x.compareTo(y);
  }
  if (pa == null && pb == null) return 0;
  if (pa == null) return 1;
  if (pb == null) return -1;
  for (var i = 0; i < math.max(pa.length, pb.length); i++) {
    if (i >= pa.length) return -1;
    if (i >= pb.length) return 1;
    final xi = int.tryParse(pa[i]), yi = int.tryParse(pb[i]);
    final c = xi != null && yi != null
        ? xi.compareTo(yi)
        : xi != null
        ? -1
        : yi != null
        ? 1
        : pa[i].compareTo(pb[i]);
    if (c != 0) return c;
  }
  return 0;
}

// ------------------------------------------------------------ 範囲の判定

/// OSV の 1 件のうち、[pkg] に当てはまる affected を探して、影響があるかと直った版を返す。
/// 影響がなければ null。https://ossf.github.io/osv-schema/#evaluation
({String? fixed})? matchAffected(Map<String, dynamic> vuln, OsvPackage pkg) {
  final key = pkg.key;
  for (final a in (vuln['affected'] as List? ?? const [])) {
    final affected = a as Map<String, dynamic>;
    final p = affected['package'] as Map<String, dynamic>?;
    if (p == null) continue;
    final eco = p['ecosystem'] as String? ?? '';
    final name = p['name'] as String? ?? '';
    if ('$eco|${normalizeName(eco, name)}' != key) continue;
    final r = evaluateAffected(affected, pkg.ecosystem, pkg.version);
    if (r != null) return r;
  }
  return null;
}

/// affected 1 つについて [version] が影響を受けるか。受けなければ null。
({String? fixed})? evaluateAffected(
  Map<String, dynamic> affected,
  String ecosystem,
  String version,
) {
  int cmp(String a, String b) => compareEcosystemVersions(ecosystem, a, b);
  var hit = false;
  String? fixed;

  final versions = affected['versions'] as List? ?? const [];
  if (versions.contains(version)) hit = true;

  for (final r in (affected['ranges'] as List? ?? const [])) {
    final range = r as Map<String, dynamic>;
    final type = range['type'];
    if (type != 'ECOSYSTEM' && type != 'SEMVER') continue; // GIT は版と比べられない
    final events = [
      for (final e in (range['events'] as List? ?? const []))
        (e as Map<String, dynamic>).entries.first,
    ];
    // introduced "0" を最小として版の順に並べる。
    events.sort((x, y) {
      if (x.value == '0' && y.value == '0') return 0;
      if (x.value == '0') return -1;
      if (y.value == '0') return 1;
      return cmp(x.value as String, y.value as String);
    });
    var affectedNow = false;
    for (final e in events) {
      final v = e.value as String;
      switch (e.key) {
        case 'introduced':
          if (v == '0' || cmp(version, v) >= 0) affectedNow = true;
        case 'fixed':
          if (cmp(version, v) >= 0) affectedNow = false;
        case 'last_affected':
          if (cmp(version, v) > 0) affectedNow = false;
        case 'limit':
          if (cmp(version, v) >= 0) affectedNow = false;
      }
    }
    if (affectedNow) {
      hit = true;
      // 入っている版より後の、最初の fixed が直った版。
      for (final e in events) {
        if (e.key == 'fixed' && cmp(e.value as String, version) > 0) {
          final f = e.value as String;
          if (fixed == null || cmp(f, fixed) < 0) fixed = f;
          break;
        }
      }
    }
  }
  return hit ? (fixed: fixed) : null;
}

// ------------------------------------------------------------ 重大度

/// OSV の 1 件の重大度。
///
/// 1. Ubuntu 自身の重大度（`severity[].type == "Ubuntu"`）
/// 2. `database_specific.severity`（GitHub Advisory の LOW / MODERATE / HIGH / CRITICAL）
/// 3. CVSS v3 の文字列から計算した点数（いちばん高いもの）
Severity severityOf(Map<String, dynamic> vuln) {
  final list = [
    for (final s in vuln['severity'] as List? ?? const [])
      s as Map<String, dynamic>,
  ];
  for (final s in list) {
    if (s['type'] == 'Ubuntu') return Severity.parse(s['score'] as String?);
  }
  final db = vuln['database_specific'];
  if (db is Map && db['severity'] is String) {
    final s = Severity.parse(db['severity'] as String);
    if (s != Severity.unknown) return s;
  }
  double? best;
  for (final s in list) {
    if (s['type'] != 'CVSS_V3') continue;
    final score = cvss3BaseScore(s['score'] as String? ?? '');
    if (score != null && (best == null || score > best)) best = score;
  }
  return best == null ? Severity.unknown : severityFromScore(best);
}

Severity severityFromScore(double score) => score >= 9.0
    ? Severity.critical
    : score >= 7.0
    ? Severity.high
    : score >= 4.0
    ? Severity.medium
    : score > 0
    ? Severity.low
    : Severity.unknown;

/// CVSS v3.0 / v3.1 の基本値。読めなければ null。
double? cvss3BaseScore(String vector) {
  if (!vector.startsWith('CVSS:3.')) return null;
  final m = <String, String>{};
  for (final part in vector.split('/').skip(1)) {
    final kv = part.split(':');
    if (kv.length == 2) m[kv[0]] = kv[1];
  }
  final scopeChanged = m['S'] == 'C';
  final av = const {'N': 0.85, 'A': 0.62, 'L': 0.55, 'P': 0.2}[m['AV']];
  final ac = const {'L': 0.77, 'H': 0.44}[m['AC']];
  final pr = scopeChanged
      ? const {'N': 0.85, 'L': 0.68, 'H': 0.5}[m['PR']]
      : const {'N': 0.85, 'L': 0.62, 'H': 0.27}[m['PR']];
  final ui = const {'N': 0.85, 'R': 0.62}[m['UI']];
  const cia = {'H': 0.56, 'L': 0.22, 'N': 0.0};
  final c = cia[m['C']], i = cia[m['I']], a = cia[m['A']];
  if ([av, ac, pr, ui, c, i, a].contains(null) || m['S'] == null) return null;
  final iss = 1 - (1 - c!) * (1 - i!) * (1 - a!);
  final impact = scopeChanged
      ? 7.52 * (iss - 0.029) - 3.25 * math.pow(iss - 0.02, 15)
      : 6.42 * iss;
  if (impact <= 0) return 0;
  final exploitability = 8.22 * av! * ac! * pr! * ui!;
  final raw = scopeChanged
      ? math.min(1.08 * (impact + exploitability), 10.0)
      : math.min(impact + exploitability, 10.0);
  return _roundUp(raw);
}

/// CVSS 3.1 の切り上げ（小数第 1 位）。浮動小数の誤差を避ける書き方。
double _roundUp(double v) {
  final i = (v * 100000).round();
  return i % 10000 == 0 ? i / 100000.0 : ((i ~/ 10000) + 1) / 10.0;
}

/// OSV の 1 件を [Vulnerability] にする。
Vulnerability toVulnerability(Map<String, dynamic> vuln, {String? fixed}) =>
    Vulnerability(
      id: vuln['id'] as String,
      summary:
          (vuln['summary'] as String?) ??
          _firstLine(vuln['details'] as String?),
      severity: severityOf(vuln),
      fixed: fixed,
      aliases: <String>{
        for (final a in vuln['aliases'] as List? ?? const []) a as String,
        for (final a in vuln['upstream'] as List? ?? const []) a as String,
      }.toList(),
    );

String? _firstLine(String? s) {
  if (s == null || s.trim().isEmpty) return null;
  final line = s.trim().split('\n').first;
  return line.length > 200 ? '${line.substring(0, 200)}…' : line;
}

/// ecosystem ごとに、表示する最低の重大度。Debian・Ubuntu は数が多いので HIGH 以上だけ。
Severity? minimumSeverity(String ecosystem) {
  final top = ecosystem.split(':').first;
  return top == 'Debian' || top == 'Ubuntu' ? Severity.high : null;
}

/// 重大度の条件で残すか。
bool keepVulnerability(String ecosystem, Vulnerability v) {
  final min = minimumSeverity(ecosystem);
  return min == null || v.severity.atLeast(min);
}
