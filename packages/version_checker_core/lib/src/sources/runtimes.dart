import 'dart:convert';
import 'dart:io';

import '../http.dart';

import 'package:version_checker_protocol/version_checker_protocol.dart';

import '../runner.dart';
import 'source.dart';

/// 調べる開発ツール・ランタイム。
class RuntimeTool {
  const RuntimeTool(
    this.name,
    this.commands,
    this.args,
    this.eolProduct, {
    this.osvEcosystem,
    this.osvName,
  });

  final String name;

  /// 探すコマンド名（先に見つかったものを使う）。
  final List<String> commands;
  final List<String> args;

  /// endoflife.date の製品名。
  final String? eolProduct;

  /// 脆弱性を引くときの種類と名前（Go は OSV の `Go/stdlib`、Node.js は公式のリリース一覧）。
  final String? osvEcosystem;
  final String? osvName;

  OsvPackage? osvFor(String version) => osvEcosystem == null
      ? null
      : OsvPackage(osvEcosystem!, osvName!, version);
}

const runtimeTools = [
  RuntimeTool('Git', ['git'], ['--version'], 'git'),
  RuntimeTool(
    'Node.js',
    ['node'],
    ['--version'],
    'nodejs',
    osvEcosystem: 'Node.js',
    osvName: 'node',
  ),
  RuntimeTool('Python', ['python3', 'python', 'py'], ['--version'], 'python'),
  RuntimeTool(
    'Go',
    ['go'],
    ['version'],
    'go',
    osvEcosystem: 'Go',
    osvName: 'stdlib',
  ),
  RuntimeTool('Rust', ['rustc'], ['--version'], 'rust'),
  RuntimeTool('Ruby', ['ruby'], ['--version'], 'ruby'),
  RuntimeTool('PHP', ['php'], ['--version'], 'php'),
  RuntimeTool('.NET', ['dotnet'], ['--version'], 'dotnet'),
  RuntimeTool('Docker', ['docker'], ['--version'], 'docker-engine'),
  RuntimeTool('kubectl', ['kubectl'], ['version', '--client'], 'kubernetes'),
  RuntimeTool('PostgreSQL', ['psql'], ['--version'], 'postgresql'),
];

/// Git・Node.js・Python などの本体の版。最新版とサポート期限は endoflife.date から取る。
class RuntimeSource extends VersionSource {
  const RuntimeSource({this.fetchText = httpGetText});

  /// テストで差し替えられるようにする。
  final FetchText fetchText;

  @override
  String get id => 'runtimes';
  @override
  Set<HostOs> get platforms => HostOs.values.toSet();

  @override
  bool isAvailable(CommandRunner runner) => true;

  @override
  Future<List<PackageInfo>> fetch(CommandRunner runner) async {
    final items = await Future.wait(runtimeTools.map((t) => _check(runner, t)));
    return [
      PackageInfo(
        name: 'OS (${Platform.operatingSystem})',
        installed: Platform.operatingSystemVersion,
      ),
      ...items.whereType<PackageInfo>(),
    ];
  }

  Future<PackageInfo?> _check(CommandRunner runner, RuntimeTool tool) async {
    final cmd = tool.commands.where(runner.has).firstOrNull;
    if (cmd == null) return null;
    final String? version;
    try {
      final r = await runner.run(
        cmd,
        tool.args,
        timeout: const Duration(seconds: 20),
      );
      version = extractVersion('${r.stdout}\n${r.stderr}');
    } on CommandException {
      return null;
    }
    if (version == null) return null;
    final p = await _withEol(tool, version);
    return p.copyWith(osv: tool.osvFor(version));
  }

  Future<PackageInfo> _withEol(RuntimeTool tool, String version) async {
    if (tool.eolProduct == null) {
      return PackageInfo(name: tool.name, installed: version);
    }
    try {
      final data = jsonDecode(
        await fetchText(
          Uri.parse('https://endoflife.date/api/${tool.eolProduct}.json'),
        ),
      );
      return matchEolCycle(tool.name, version, data as List, DateTime.now());
    } catch (_) {
      return PackageInfo(
        name: tool.name,
        installed: version,
        notes: [Messages.eolUnreachable],
      );
    }
  }
}

/// endoflife.date の系列の一覧から、入っている版の系列を探して状態を決める。
PackageInfo matchEolCycle(
  String name,
  String installed,
  List<dynamic> cycles,
  DateTime today,
) {
  final list = cycles.cast<Map<String, dynamic>>();
  final newest = list.isEmpty ? null : list.first['latest']?.toString();
  Map<String, dynamic>? match;
  for (final c in list) {
    final cycle = c['cycle'].toString();
    if (installed == cycle || installed.startsWith('$cycle.')) {
      if (match == null || cycle.length > match['cycle'].toString().length) {
        match = c;
      }
    }
  }
  if (match == null) {
    return PackageInfo(
      name: name,
      installed: installed,
      latest: newest,
      notes: [Messages.cycleNotFound],
    );
  }
  final eol = match['eol'];
  final eolDate = eol is String ? DateTime.tryParse(eol) : null;
  final isEol = eol == true || (eolDate != null && !eolDate.isAfter(today));
  final notes = [
    Messages.eolCycle('${match['cycle']}'),
    if (eolDate != null) Messages.supportUntil(eol as String),
    if (newest != null && newest != match['latest']?.toString())
      Messages.newestCycle(newest),
  ];
  return PackageInfo(
    name: name,
    installed: installed,
    latest: match['latest']?.toString(),
    eol: isEol,
    notes: notes,
  );
}
