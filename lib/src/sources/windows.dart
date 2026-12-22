import 'dart:convert';

import '../model.dart';
import '../runner.dart';
import 'source.dart';

/// winget（Windows パッケージ マネージャー）。
class WingetSource extends VersionSource {
  const WingetSource();

  @override
  String get id => 'winget';
  @override
  String get label => 'winget';
  @override
  String get description => '「アプリと機能」に出るアプリ（winget が知っているもの）';
  @override
  Set<HostOs> get platforms => {HostOs.windows};

  @override
  bool isAvailable(CommandRunner runner) => runner.has('winget');

  @override
  Future<List<PackageInfo>> fetch(CommandRunner runner) async {
    final r = await runner.run('winget', [
      'list',
      '--accept-source-agreements',
      '--disable-interactivity',
    ]);
    return parseWingetTable(r.stdout);
  }

  @override
  String? upgradeCommand(PackageInfo p) =>
      'winget upgrade --id ${p.id ?? p.name} --exact';
}

/// `winget list` の表を読む。
///
/// 列名は Windows の表示言語で変わるため、列名ではなく位置で読む:
/// 名前・ID・版・（利用可能な版）・（ソース）。区切りの `----` 行の直前が見出し行。
/// 列名に空白は含まれない（列の間が 1 文字だけのこともある）。
/// 全角文字は幅 2 として列をそろえている。
List<PackageInfo> parseWingetTable(String text) {
  // 進行表示の \r や \b を取り除き、各行の最後の \r 以降だけを使う。
  final lines = text
      .replaceAll('\b', '')
      .split('\n')
      .map(
        (l) => l
            .split('\r')
            .lastWhere((s) => s.trim().isNotEmpty, orElse: () => ''),
      )
      .toList();
  final sepIndex = lines.indexWhere((l) => RegExp(r'^-{10,}\s*$').hasMatch(l));
  if (sepIndex < 1) return const [];
  final header = lines[sepIndex - 1];
  final starts = <int>[];
  for (final m in RegExp(r'\S+').allMatches(header)) {
    starts.add(_displayWidth(header.substring(0, m.start)));
  }
  if (starts.length < 3) return const [];
  final hasAvailable = starts.length >= 5;

  final list = <PackageInfo>[];
  for (final line in lines.skip(sepIndex + 1)) {
    if (line.trim().isEmpty) continue;
    final cols = _sliceByWidth(line, starts);
    final name = cols[0], id = cols[1], version = cols[2];
    if (id.isEmpty || version.isEmpty) continue;
    final available = hasAvailable ? cols[3] : '';
    // ソースが空のアプリは winget が知らないもので、最新版がわからない。
    final known = starts.length >= 4 && cols.last.isNotEmpty;
    list.add(
      PackageInfo(
        name: name.isEmpty ? id : name,
        id: id,
        installed: version,
        latest: available.isNotEmpty ? available : (known ? version : null),
        outdated: available.isNotEmpty ? true : (known ? false : null),
      ),
    );
  }
  return list;
}

/// 表示幅で列を切る。
List<String> _sliceByWidth(String line, List<int> starts) {
  final cols = List.filled(starts.length, '');
  final buf = StringBuffer();
  var col = 0, width = 0;
  for (final rune in line.runes) {
    while (col + 1 < starts.length && width >= starts[col + 1]) {
      cols[col] = buf.toString().trim();
      buf.clear();
      col++;
    }
    buf.writeCharCode(rune);
    width += _runeWidth(rune);
  }
  cols[col] = buf.toString().trim();
  return cols;
}

int _displayWidth(String s) => s.runes.fold(0, (w, r) => w + _runeWidth(r));

/// 東アジアの全角文字は 2、それ以外は 1。
int _runeWidth(int r) {
  if ((r >= 0x1100 && r <= 0x115F) ||
      (r >= 0x2E80 && r <= 0xA4CF) ||
      (r >= 0xAC00 && r <= 0xD7A3) ||
      (r >= 0xF900 && r <= 0xFAFF) ||
      (r >= 0xFE30 && r <= 0xFE4F) ||
      (r >= 0xFF00 && r <= 0xFF60) ||
      (r >= 0xFFE0 && r <= 0xFFE6) ||
      (r >= 0x20000 && r <= 0x3FFFD)) {
    return 2;
  }
  return 1;
}

/// Scoop。
class ScoopSource extends VersionSource {
  const ScoopSource();

  @override
  String get id => 'scoop';
  @override
  String get label => 'Scoop';
  @override
  String get description => 'scoop で入れたアプリ';
  @override
  Set<HostOs> get platforms => {HostOs.windows};

  @override
  bool isAvailable(CommandRunner runner) => runner.has('scoop');

  @override
  Future<List<PackageInfo>> fetch(CommandRunner runner) async {
    Future<CommandResult> ps(String cmd) => runner.run('powershell', [
      '-NoProfile',
      '-Command',
      '[Console]::OutputEncoding=[Text.Encoding]::UTF8; '
          '$cmd | ConvertTo-Json -Depth 3',
    ]);
    final results = await Future.wait([ps('scoop list'), ps('scoop status')]);
    return parseScoop(results[0].stdout, results[1].stdout);
  }

  @override
  String? upgradeCommand(PackageInfo p) => 'scoop update ${p.name}';
}

/// `scoop list | ConvertTo-Json` と `scoop status | ConvertTo-Json` を読む。
List<PackageInfo> parseScoop(String listJson, String statusJson) {
  List<Map<String, dynamic>> objects(String json) {
    if (json.trim().isEmpty) return const [];
    final data = jsonDecode(json);
    final items = data is List ? data : [data];
    return items.whereType<Map<String, dynamic>>().toList();
  }

  final latest = <String, String>{};
  for (final m in objects(statusJson)) {
    final name = m['Name']?.toString();
    final v = m['Latest Version']?.toString();
    if (name != null && v != null && v.isNotEmpty) latest[name] = v;
  }
  return [
    for (final m in objects(listJson))
      if (m['Name'] != null && m['Version'] != null)
        PackageInfo(
          name: m['Name'].toString(),
          installed: m['Version'].toString(),
          latest: latest[m['Name']] ?? m['Version'].toString(),
          outdated: latest.containsKey(m['Name']),
        ),
  ];
}

/// Chocolatey。
class ChocolateySource extends VersionSource {
  const ChocolateySource();

  @override
  String get id => 'choco';
  @override
  String get label => 'Chocolatey';
  @override
  String get description => 'choco で入れたパッケージ';
  @override
  Set<HostOs> get platforms => {HostOs.windows};

  @override
  bool isAvailable(CommandRunner runner) => runner.has('choco');

  @override
  Future<List<PackageInfo>> fetch(CommandRunner runner) async {
    final results = await Future.wait([
      runner.run('choco', ['list', '--limit-output']),
      runner.run('choco', ['outdated', '--limit-output']),
    ]);
    return parseChoco(results[0].stdout, results[1].stdout);
  }

  @override
  String? upgradeCommand(PackageInfo p) => 'choco upgrade ${p.name} -y';
}

/// `choco list -r`（名前|版）と `choco outdated -r`（名前|今の版|最新版|固定）。
List<PackageInfo> parseChoco(String list, String outdated) {
  final latest = <String, String>{};
  for (final line in const LineSplitter().convert(outdated)) {
    final c = line.trim().split('|');
    if (c.length >= 3) latest[c[0]] = c[2];
  }
  return [
    for (final line in const LineSplitter().convert(list))
      if (line.trim().split('|') case [final name, final version, ...])
        PackageInfo(
          name: name,
          installed: version,
          latest: latest[name] ?? version,
          outdated: latest.containsKey(name),
        ),
  ];
}
