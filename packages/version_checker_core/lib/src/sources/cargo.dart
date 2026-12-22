import 'dart:convert';
import 'dart:io';

import '../http.dart';
import '../model.dart';
import '../runner.dart';
import '../version_compare.dart';
import 'source.dart';

/// cargo install で入れたコマンド。最新版は crates.io の索引（index.crates.io）から取る。
class CargoSource extends VersionSource {
  const CargoSource({this.fetchText = httpGetText});

  final FetchText fetchText;

  @override
  String get id => 'cargo';
  @override
  String get label => 'cargo';
  @override
  String get description => 'cargo install で入れたコマンド（最新版は crates.io）';
  @override
  Set<HostOs> get platforms => HostOs.values.toSet();

  @override
  bool isAvailable(CommandRunner runner) => runner.has('cargo');

  @override
  Future<List<PackageInfo>> fetch(CommandRunner runner) async {
    final r = await runner.run('cargo', ['install', '--list']);
    final installed = parseCargoInstallList(r.stdout);
    return mapLimited(installed, 8, (c) async {
      // git やローカルのパスから入れたものは crates.io の版と比べられない。
      if (c.origin != null) {
        return PackageInfo(name: c.name, installed: c.version, note: c.origin);
      }
      try {
        final body = await fetchText(crateIndexUri(c.name));
        return PackageInfo(
          name: c.name,
          installed: c.version,
          latest: latestCrateVersion(body),
          osv: OsvPackage('crates.io', c.name, c.version),
        );
      } on HttpException {
        return PackageInfo(
          name: c.name,
          installed: c.version,
          note: 'crates.io に見つかりません',
        );
      } catch (_) {
        return PackageInfo(
          name: c.name,
          installed: c.version,
          note: 'crates.io に接続できませんでした',
          osv: OsvPackage('crates.io', c.name, c.version),
        );
      }
    });
  }

  @override
  String? upgradeCommand(PackageInfo p) => 'cargo install ${p.name}';
}

/// `cargo install --list` の 1 件。
typedef InstalledCrate = ({String name, String version, String? origin});

/// `cargo install --list` の行「名前 v版[ (git やパス)]:」。字下げされた行はコマンド名なので飛ばす。
List<InstalledCrate> parseCargoInstallList(String text) {
  final re = RegExp(r'^(\S+) v(\S+?)(?: \((.+)\))?:\s*$');
  return [
    for (final line in const LineSplitter().convert(text))
      if (re.firstMatch(line) case final m?)
        (name: m.group(1)!, version: m.group(2)!, origin: m.group(3)),
  ];
}

/// crates.io の sparse index の URL（https://doc.rust-lang.org/cargo/reference/registry-index.html）。
Uri crateIndexUri(String crate) {
  final n = crate.toLowerCase();
  final prefix = switch (n.length) {
    1 => '1',
    2 => '2',
    3 => '3/${n[0]}',
    _ => '${n.substring(0, 2)}/${n.substring(2, 4)}',
  };
  return Uri.parse('https://index.crates.io/$prefix/$n');
}

/// 索引（1 行 1 版の JSON）から、取り下げられていない最新の正式版を選ぶ。
/// 正式版が無ければプレリリースも含めて選ぶ。
String? latestCrateVersion(String index) {
  final versions = <String>[];
  for (final line in const LineSplitter().convert(index)) {
    if (line.trim().isEmpty) continue;
    final j = jsonDecode(line) as Map<String, dynamic>;
    if (j['yanked'] == true) continue;
    versions.add(j['vers'] as String);
  }
  final stable = versions.where((v) => !v.contains('-')).toList();
  final pool = stable.isNotEmpty ? stable : versions;
  if (pool.isEmpty) return null;
  return pool.reduce((a, b) => compareVersions(a, b) >= 0 ? a : b);
}
