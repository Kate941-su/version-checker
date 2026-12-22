import 'dart:convert';
import 'dart:io';

import '../model.dart';
import '../runner.dart';
import 'source.dart';

/// apt / dpkg（Debian・Ubuntu など）。
class AptSource extends VersionSource {
  const AptSource();

  @override
  String get id => 'apt';
  @override
  String get label => 'apt';
  @override
  String get description => 'dpkg で入っているパッケージ（最新版は前回の apt update の情報）';
  @override
  Set<HostOs> get platforms => {HostOs.linux};

  @override
  bool isAvailable(CommandRunner runner) =>
      runner.has('dpkg-query') && runner.has('apt');

  @override
  Future<List<PackageInfo>> fetch(CommandRunner runner) async {
    final results = await Future.wait([
      runner.run('dpkg-query', [
        '-W',
        r'-f=${db:Status-Abbrev}\t${Package}\t${Version}\t${source:Package}\t${source:Version}\n',
      ]),
      runner.run('apt', ['list', '--upgradable']),
    ]);
    final upgradable = parseAptUpgradable(results[1].stdout);
    String? ecosystem;
    try {
      ecosystem = debianOsvEcosystem(
        await File('/etc/os-release').readAsString(),
      );
    } on FileSystemException {
      ecosystem = null;
    }
    return parseDpkgQuery(results[0].stdout, upgradable, ecosystem: ecosystem);
  }

  @override
  String? upgradeCommand(PackageInfo p) =>
      'sudo apt install --only-upgrade ${p.name}';
}

/// `apt list --upgradable` の行「名前/suite 新版 arch [upgradable from: 旧版]」。
Map<String, String> parseAptUpgradable(String text) {
  final map = <String, String>{};
  final re = RegExp(r'^([^/\s]+)/\S+\s+(\S+)\s');
  for (final line in const LineSplitter().convert(text)) {
    final m = re.firstMatch(line);
    if (m != null) map[m.group(1)!] = m.group(2)!;
  }
  return map;
}

/// `/etc/os-release` から OSV の ecosystem（`Debian:12`、`Ubuntu:22.04:LTS`）を作る。
/// Debian・Ubuntu 以外（派生ディストリビューションを含む）や testing / sid は null。
String? debianOsvEcosystem(String osRelease) {
  final m = <String, String>{};
  for (final line in const LineSplitter().convert(osRelease)) {
    final i = line.indexOf('=');
    if (i <= 0) continue;
    m[line.substring(0, i)] = line.substring(i + 1).replaceAll('"', '').trim();
  }
  final version = m['VERSION_ID'];
  if (version == null || version.isEmpty) return null;
  return switch (m['ID']) {
    'debian' => 'Debian:${version.split('.').first}',
    'ubuntu' =>
      (m['VERSION'] ?? '').contains('LTS')
          ? 'Ubuntu:$version:LTS'
          : 'Ubuntu:$version',
    _ => null,
  };
}

/// `dpkg-query -W -f='${db:Status-Abbrev}\t${Package}\t${Version}\t${source:Package}\t${source:Version}\n'`。
/// 状態が `ii`（入っている）の行だけを使う。
/// OSV の Debian・Ubuntu はソースパッケージの名前と版で載っているので、[ecosystem] があれば
/// ソースパッケージで引けるようにする。
List<PackageInfo> parseDpkgQuery(
  String text,
  Map<String, String> upgradable, {
  String? ecosystem,
}) {
  final seen = <String>{};
  final list = <PackageInfo>[];
  for (final line in const LineSplitter().convert(text)) {
    final cols = line.split('\t');
    if (cols.length < 3 || !cols[0].startsWith('ii')) continue;
    final name = cols[1], version = cols[2];
    if (!seen.add(name)) continue;
    final srcName = cols.length > 3 && cols[3].isNotEmpty ? cols[3] : name;
    final srcVersion = cols.length > 4 && cols[4].isNotEmpty
        ? cols[4]
        : version;
    final latest = upgradable[name];
    list.add(
      PackageInfo(
        name: name,
        installed: version,
        latest: latest ?? version,
        outdated: latest != null,
        note: srcName != name ? 'ソース: $srcName' : null,
        osv: ecosystem == null
            ? null
            : OsvPackage(ecosystem, srcName, srcVersion),
      ),
    );
  }
  return list;
}

/// dnf / rpm（Fedora・RHEL など）。
class DnfSource extends VersionSource {
  const DnfSource();

  @override
  String get id => 'dnf';
  @override
  String get label => 'dnf';
  @override
  String get description => 'rpm で入っているパッケージ';
  @override
  Set<HostOs> get platforms => {HostOs.linux};

  @override
  bool isAvailable(CommandRunner runner) =>
      runner.has('rpm') && runner.has('dnf');

  @override
  Future<List<PackageInfo>> fetch(CommandRunner runner) async {
    final results = await Future.wait([
      runner.run('rpm', ['-qa', '--qf', r'%{NAME}\t%{VERSION}-%{RELEASE}\n']),
      // 更新があると終了コード 100 になる。
      runner.run('dnf', ['check-update', '-q'], okExitCodes: {0, 100}),
    ]);
    final updates = parseDnfCheckUpdate(results[1].stdout);
    return parseTabList(results[0].stdout, updates);
  }

  @override
  String? upgradeCommand(PackageInfo p) => 'sudo dnf upgrade ${p.name}';
}

/// `dnf check-update -q` の行「名前.arch 版 リポジトリ」。
Map<String, String> parseDnfCheckUpdate(String text) {
  final map = <String, String>{};
  for (final line in const LineSplitter().convert(text)) {
    if (line.startsWith(' ')) continue;
    final cols = line.trim().split(RegExp(r'\s+'));
    if (cols.length != 3 || !cols[0].contains('.')) continue;
    final name = cols[0].substring(0, cols[0].lastIndexOf('.'));
    map[name] = cols[1];
  }
  return map;
}

/// pacman（Arch Linux など）。
class PacmanSource extends VersionSource {
  const PacmanSource();

  @override
  String get id => 'pacman';
  @override
  String get label => 'pacman';
  @override
  String get description => 'pacman で入っているパッケージ（最新版は前回の同期の情報）';
  @override
  Set<HostOs> get platforms => {HostOs.linux};

  @override
  bool isAvailable(CommandRunner runner) => runner.has('pacman');

  @override
  Future<List<PackageInfo>> fetch(CommandRunner runner) async {
    final results = await Future.wait([
      runner.run('pacman', ['-Q']),
      // 更新が無いと終了コード 1 になる。
      runner.run('pacman', ['-Qu'], okExitCodes: {0, 1}),
    ]);
    final updates = parsePacmanUpdates(results[1].stdout);
    return parseSpaceList(results[0].stdout, updates);
  }

  @override
  String? upgradeCommand(PackageInfo p) => 'sudo pacman -Syu';
}

/// `pacman -Qu` の行「名前 旧版 -> 新版」。
Map<String, String> parsePacmanUpdates(String text) {
  final map = <String, String>{};
  final re = RegExp(r'^(\S+)\s+\S+\s+->\s+(\S+)');
  for (final line in const LineSplitter().convert(text)) {
    final m = re.firstMatch(line.trim());
    if (m != null) map[m.group(1)!] = m.group(2)!;
  }
  return map;
}

/// 「名前・タブ・版」の行の一覧。
List<PackageInfo> parseTabList(String text, Map<String, String> updates) =>
    _toPackages(
      const LineSplitter()
          .convert(text)
          .map((l) => l.split('\t'))
          .where((c) => c.length >= 2),
      updates,
    );

/// 「名前 版」の行の一覧。
List<PackageInfo> parseSpaceList(String text, Map<String, String> updates) =>
    _toPackages(
      const LineSplitter()
          .convert(text)
          .map((l) => l.trim().split(RegExp(r'\s+')))
          .where((c) => c.length >= 2),
      updates,
    );

List<PackageInfo> _toPackages(
  Iterable<List<String>> rows,
  Map<String, String> updates,
) {
  final seen = <String>{};
  return [
    for (final c in rows)
      if (seen.add(c[0]))
        PackageInfo(
          name: c[0],
          installed: c[1],
          latest: updates[c[0]] ?? c[1],
          outdated: updates.containsKey(c[0]),
        ),
  ];
}
