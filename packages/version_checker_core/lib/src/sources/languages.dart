import 'dart:convert';

import '../model.dart';
import '../runner.dart';
import 'source.dart';

/// npm のグローバルパッケージ。
class NpmSource extends VersionSource {
  const NpmSource();

  @override
  String get id => 'npm';
  @override
  String get label => 'npm (global)';
  @override
  String get description => 'npm install -g で入れたパッケージ';
  @override
  Set<HostOs> get platforms => HostOs.values.toSet();

  @override
  bool isAvailable(CommandRunner runner) => runner.has('npm');

  @override
  Future<List<PackageInfo>> fetch(CommandRunner runner) async {
    final results = await Future.wait([
      runner.run('npm', ['ls', '-g', '--depth=0', '--json']),
      // 古いものがあると終了コード 1 になる。
      runner.run('npm', ['outdated', '-g', '--json'], okExitCodes: {0, 1}),
    ]);
    return parseNpm(results[0].stdout, results[1].stdout);
  }

  @override
  String? upgradeCommand(PackageInfo p) => 'npm install -g ${p.name}@latest';
}

/// `npm ls -g --json` と `npm outdated -g --json`。
List<PackageInfo> parseNpm(String lsJson, String outdatedJson) {
  final deps =
      (jsonDecode(lsJson) as Map<String, dynamic>)['dependencies']
          as Map<String, dynamic>? ??
      const {};
  final outdated = outdatedJson.trim().isEmpty
      ? const <String, dynamic>{}
      : jsonDecode(outdatedJson) as Map<String, dynamic>;
  return [
    for (final e in deps.entries)
      if ((e.value as Map<String, dynamic>)['version'] case final String v)
        PackageInfo(
          name: e.key,
          installed: v,
          latest:
              (outdated[e.key] as Map<String, dynamic>?)?['latest']
                  ?.toString() ??
              v,
          outdated: outdated.containsKey(e.key),
          osv: OsvPackage('npm', e.key, v),
        ),
  ];
}

/// pip（Python のパッケージ）。
class PipSource extends VersionSource {
  const PipSource();

  @override
  String get id => 'pip';
  @override
  String get label => 'pip';
  @override
  String get description => 'PATH の先頭にある Python に入っているパッケージ';
  @override
  Set<HostOs> get platforms => HostOs.values.toSet();

  String? _python(CommandRunner runner) {
    final candidates = runner.os == HostOs.windows
        ? ['py', 'python']
        : ['python3', 'python'];
    for (final c in candidates) {
      if (runner.has(c)) return c;
    }
    return null;
  }

  @override
  bool isAvailable(CommandRunner runner) => _python(runner) != null;

  @override
  Future<List<PackageInfo>> fetch(CommandRunner runner) async {
    final py = _python(runner)!;
    const common = ['-m', 'pip', 'list', '--format=json'];
    final results = await Future.wait([
      runner.run(py, common),
      runner.run(py, [...common, '--outdated']),
    ]);
    return parsePip(results[0].stdout, results[1].stdout);
  }

  @override
  String? upgradeCommand(PackageInfo p) =>
      'python3 -m pip install --upgrade ${p.name}';
}

/// `pip list --format=json` と `pip list --outdated --format=json`。
List<PackageInfo> parsePip(String listJson, String outdatedJson) {
  List<dynamic> decode(String s) {
    // pip の警告が先に出ることがあるので、最初の [ から読む。
    final i = s.indexOf('[');
    return i < 0 ? const [] : jsonDecode(s.substring(i)) as List<dynamic>;
  }

  final latest = <String, String>{
    for (final e in decode(outdatedJson).cast<Map<String, dynamic>>())
      e['name'] as String: e['latest_version'].toString(),
  };
  return [
    for (final e in decode(listJson).cast<Map<String, dynamic>>())
      PackageInfo(
        name: e['name'] as String,
        installed: e['version'].toString(),
        latest: latest[e['name']] ?? e['version'].toString(),
        outdated: latest.containsKey(e['name']),
        osv: OsvPackage('PyPI', e['name'] as String, e['version'].toString()),
      ),
  ];
}

/// RubyGems。
class GemSource extends VersionSource {
  const GemSource();

  @override
  String get id => 'gem';
  @override
  String get label => 'RubyGems';
  @override
  String get description => 'gem で入れたパッケージ';
  @override
  Set<HostOs> get platforms => HostOs.values.toSet();

  @override
  bool isAvailable(CommandRunner runner) => runner.has('gem');

  @override
  Future<List<PackageInfo>> fetch(CommandRunner runner) async {
    final results = await Future.wait([
      runner.run('gem', ['list', '--local']),
      runner.run('gem', ['outdated']),
    ]);
    return parseGem(results[0].stdout, results[1].stdout);
  }

  @override
  String? upgradeCommand(PackageInfo p) => 'gem update ${p.name}';
}

/// `gem list --local`（名前 (版, 版)）と `gem outdated`（名前 (今 < 最新)）。
List<PackageInfo> parseGem(String list, String outdated) {
  final latest = <String, String>{};
  for (final m in RegExp(
    r'^(\S+) \((\S+) < (\S+)\)',
    multiLine: true,
  ).allMatches(outdated)) {
    latest[m.group(1)!] = m.group(3)!;
  }
  final list0 = <PackageInfo>[];
  for (final m in RegExp(
    r'^(\S+) \(([^)]*)\)',
    multiLine: true,
  ).allMatches(list)) {
    final name = m.group(1)!;
    // 「default: 1.2.3」のような印を外し、最初（最新）の版を使う。
    final version = m
        .group(2)!
        .split(',')
        .first
        .replaceFirst('default:', '')
        .trim();
    list0.add(
      PackageInfo(
        name: name,
        installed: version,
        latest: latest[name] ?? version,
        outdated: latest.containsKey(name),
        osv: OsvPackage('RubyGems', name, version),
      ),
    );
  }
  return list0;
}
