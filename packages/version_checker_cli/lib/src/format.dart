import 'dart:convert';

import 'package:version_checker_core/version_checker_core.dart';

/// 表示に使う文言表。言語の切り替えは後で入れる（今は日本語）。
const MessageCatalog ui = MessageCatalog.ja;

/// パッケージの補足を 1 行にする。
String noteText(PackageInfo p) => ui.renderAll(p.notes);

/// 状態で絞り込む。
enum Filter {
  all,
  attention,
  outdated,
  eol,
  unknown,
  vuln;

  bool matches(PackageInfo p) => switch (this) {
    all => true,
    attention => p.needsAttention,
    outdated => p.status == PackageStatus.outdated,
    eol => p.status == PackageStatus.endOfLife,
    unknown => p.status == PackageStatus.unknown,
    vuln => p.vulnerable,
  };
}

/// 脆弱性の短い表示（`3 HIGH`、未修正があれば `3 HIGH!`）。無ければ空。
String vulnSummary(PackageInfo p) => p.vulnerable
    ? '${p.vulns.length} ${p.worstSeverity!.label}${p.hasUnfixedVuln ? '!' : ''}'
    : '';

/// 表示用の状態名（CLI は英語の短い名前にする。grep しやすいように）。
String statusName(PackageStatus s) => switch (s) {
  PackageStatus.upToDate => 'ok',
  PackageStatus.outdated => 'outdated',
  PackageStatus.endOfLife => 'eol',
  PackageStatus.unknown => 'unknown',
};

/// 絞り込んだ結果を JSON にする（[HostReport.toJson] と同じ形）。
String formatJson(HostReport r, Filter filter) {
  final json = r.toJson();
  json['sources'] = [
    for (final s in r.sources)
      {
        ...s.toJson(),
        'packages': [
          for (final p in s.packages)
            if (filter.matches(p)) p.toJson(),
        ],
      },
  ];
  return const JsonEncoder.withIndent('  ').convert(json);
}

/// CSV（RFC 4180）。
String formatCsv(HostReport r, Filter filter) {
  String q(String? v) {
    final s = v ?? '';
    return RegExp(r'[",\n]').hasMatch(s) ? '"${s.replaceAll('"', '""')}"' : s;
  }

  final b = StringBuffer(
    'source,name,id,installed,latest,status,note,vulns,worst_severity,vuln_ids\r\n',
  );
  for (final s in r.sources) {
    for (final p in s.packages) {
      if (!filter.matches(p)) continue;
      b.write(
        '${[s.source.id, p.name, p.id, p.installed, p.latest, statusName(p.status), noteText(p), '${p.vulns.length}', p.worstSeverity?.name, p.vulns.map((v) => v.id).join(' ')].map(q).join(',')}\r\n',
      );
    }
  }
  return b.toString();
}

/// 端末向けの表。[color] なら状態に色を付ける。
String formatTable(HostReport r, Filter filter, {bool color = false}) {
  final rows = <List<String>>[];
  final pkgs = <PackageInfo>[];
  for (final s in r.sources) {
    for (final p in s.packages) {
      if (!filter.matches(p)) continue;
      rows.add([
        s.source.id,
        p.name,
        p.installed,
        p.latest ?? '-',
        statusName(p.status),
        vulnSummary(p),
        noteText(p),
      ]);
      pkgs.add(p);
    }
  }
  const header = [
    'SOURCE',
    'NAME',
    'INSTALLED',
    'LATEST',
    'STATUS',
    'VULNS',
    'NOTE',
  ];
  final widths = [
    for (var i = 0; i < header.length; i++)
      [header[i], ...rows.map((r) => r[i])]
          .map(displayWidth)
          .fold(0, (a, b) => a > b ? a : b)
          .clamp(0, i == 1 ? 40 : 30),
  ];
  String line(List<String> cols, [PackageInfo? p]) {
    final cells = <String>[];
    for (var i = 0; i < cols.length; i++) {
      var c = cols[i];
      if (i == cols.length - 1) {
        cells.add(c);
        continue;
      }
      if (displayWidth(c) > widths[i]) c = '${_cut(c, widths[i] - 1)}…';
      var cell = c + ' ' * (widths[i] - displayWidth(c));
      if (color && p != null && i == 4) cell = _paint(cell, p.status);
      if (color && p != null && i == 5 && p.vulnerable) {
        cell = '\x1B[1;31m$cell\x1B[0m';
      }
      cells.add(cell);
    }
    return cells.join('  ').trimRight();
  }

  final b = StringBuffer()..writeln(line(header));
  for (var i = 0; i < rows.length; i++) {
    b.writeln(line(rows[i], pkgs[i]));
  }

  final failed = r.sources.where((s) => !s.ok).toList();
  final all = r.packages.toList();
  int n(PackageStatus s) => all.where((p) => p.status == s).length;
  b
    ..writeln()
    ..writeln(
      '${r.hostname} (${r.os.name}): ${all.length} 件 / '
      'outdated ${n(PackageStatus.outdated)} / eol ${n(PackageStatus.endOfLife)} / '
      'unknown ${n(PackageStatus.unknown)} / '
      'vulnerable ${all.where((p) => p.vulnerable).length}'
      '${failed.isEmpty ? '' : ' / 失敗したソース ${failed.map((s) => s.source.id).join(', ')}'}',
    );
  return b.toString();
}

String _paint(String s, PackageStatus st) {
  final code = switch (st) {
    PackageStatus.upToDate => '32',
    PackageStatus.outdated => '33',
    PackageStatus.endOfLife => '31',
    PackageStatus.unknown => '90',
  };
  return '\x1B[${code}m$s\x1B[0m';
}

String _cut(String s, int width) {
  final b = StringBuffer();
  var w = 0;
  for (final r in s.runes) {
    final rw = _runeWidth(r);
    if (w + rw > width) break;
    b.writeCharCode(r);
    w += rw;
  }
  return b.toString();
}

/// 端末での表示幅（全角は 2）。
int displayWidth(String s) => s.runes.fold(0, (w, r) => w + _runeWidth(r));

int _runeWidth(int r) =>
    (r >= 0x1100 && r <= 0x115F) ||
        (r >= 0x2E80 && r <= 0xA4CF) ||
        (r >= 0xAC00 && r <= 0xD7A3) ||
        (r >= 0xF900 && r <= 0xFAFF) ||
        (r >= 0xFE30 && r <= 0xFE4F) ||
        (r >= 0xFF00 && r <= 0xFF60) ||
        (r >= 0xFFE0 && r <= 0xFFE6) ||
        (r >= 0x20000 && r <= 0x3FFFD)
    ? 2
    : 1;
