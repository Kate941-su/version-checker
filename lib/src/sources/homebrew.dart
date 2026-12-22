import 'dart:convert';

import '../model.dart';
import '../runner.dart';
import 'source.dart';

/// Homebrew（macOS / Linux）。formula と cask。
class HomebrewSource extends VersionSource {
  const HomebrewSource();

  @override
  String get id => 'homebrew';
  @override
  String get label => 'Homebrew';
  @override
  String get description => 'brew で入れた formula と cask';
  @override
  Set<HostOs> get platforms => {HostOs.macos, HostOs.linux};

  @override
  bool isAvailable(CommandRunner runner) => runner.has('brew');

  @override
  Future<List<PackageInfo>> fetch(CommandRunner runner) async {
    final results = await Future.wait([
      runner.run('brew', ['list', '--formula', '--versions']),
      runner.run('brew', ['list', '--cask', '--versions']),
      runner.run('brew', ['outdated', '--json=v2']),
    ]);
    final outdated = parseBrewOutdated(results[2].stdout);
    return [
      ...parseBrewList(results[0].stdout, outdated, cask: false),
      ...parseBrewList(results[1].stdout, outdated, cask: true),
    ];
  }

  @override
  String? upgradeCommand(PackageInfo p) => p.note == 'cask'
      ? 'brew upgrade --cask ${p.name}'
      : 'brew upgrade ${p.name}';
}

/// `brew outdated --json=v2` → 名前 → 最新版。
Map<String, String> parseBrewOutdated(String json) {
  final data = jsonDecode(json) as Map<String, dynamic>;
  final map = <String, String>{};
  for (final key in ['formulae', 'casks']) {
    for (final e in (data[key] as List? ?? const [])) {
      final m = e as Map<String, dynamic>;
      map[m['name'] as String] = m['current_version'].toString();
    }
  }
  return map;
}

/// `brew list --versions` の各行「名前 版 [版…]」。複数あれば最後の版を使う。
List<PackageInfo> parseBrewList(
  String text,
  Map<String, String> outdated, {
  required bool cask,
}) {
  final list = <PackageInfo>[];
  for (final line in const LineSplitter().convert(text)) {
    final parts = line.trim().split(RegExp(r'\s+'));
    if (parts.length < 2) continue;
    final name = parts.first;
    final installed = parts.last;
    final latest = outdated[name];
    list.add(
      PackageInfo(
        name: name,
        installed: installed,
        latest: latest ?? installed,
        outdated: latest != null,
        note: cask ? 'cask' : null,
      ),
    );
  }
  return list;
}
