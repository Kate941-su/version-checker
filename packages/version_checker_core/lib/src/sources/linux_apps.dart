import 'dart:convert';

import '../model.dart';
import '../runner.dart';
import 'source.dart';

/// Flatpak のアプリとランタイム。
class FlatpakSource extends VersionSource {
  const FlatpakSource();

  @override
  String get id => 'flatpak';
  @override
  String get label => 'Flatpak';
  @override
  String get description => 'Flatpak のアプリとランタイム（最新版は各リモート）';
  @override
  Set<HostOs> get platforms => {HostOs.linux};

  @override
  bool isAvailable(CommandRunner runner) => runner.has('flatpak');

  static const _columns = '--columns=name,application,version,branch,origin';

  @override
  Future<List<PackageInfo>> fetch(CommandRunner runner) async {
    final lists = await Future.wait([
      runner.run('flatpak', ['list', '--app', _columns]),
      runner.run('flatpak', ['list', '--runtime', _columns]),
    ]);
    // 更新の確認はネットワークが要る。失敗しても一覧は見せる。
    String? updates;
    try {
      updates = (await runner.run('flatpak', [
        'remote-ls',
        '--updates',
        '--columns=application,version,branch',
      ])).stdout;
    } on CommandException {
      updates = null;
    }
    final up = updates == null ? null : parseFlatpakUpdates(updates);
    return [
      ...parseFlatpakList(lists[0].stdout, up, runtime: false),
      ...parseFlatpakList(lists[1].stdout, up, runtime: true),
    ];
  }

  @override
  String? upgradeCommand(PackageInfo p) => 'flatpak update ${p.id ?? p.name}';
}

/// `flatpak remote-ls --updates --columns=application,version,branch`（タブ区切り）
/// → 「ID//ブランチ」→ 新しい版（空のこともある）。
Map<String, String> parseFlatpakUpdates(String text) {
  final map = <String, String>{};
  for (final line in const LineSplitter().convert(text)) {
    final c = line.split('\t');
    if (c.length < 3 || c[0].trim().isEmpty) continue;
    map['${c[0].trim()}//${c[2].trim()}'] = c[1].trim();
  }
  return map;
}

/// `flatpak list --columns=name,application,version,branch,origin`（タブ区切り）。
/// [updates] が null なら更新を確かめられなかった（状態は「不明」）。
List<PackageInfo> parseFlatpakList(
  String text,
  Map<String, String>? updates, {
  required bool runtime,
}) {
  final list = <PackageInfo>[];
  for (final line in const LineSplitter().convert(text)) {
    final c = line.split('\t').map((s) => s.trim()).toList();
    if (c.length < 4 || c[1].isEmpty) continue;
    final (name, app, version, branch) = (c[0], c[1], c[2], c[3]);
    final origin = c.length > 4 ? c[4] : '';
    final key = '$app//$branch';
    final installed = version.isNotEmpty ? version : branch;
    final hasUpdate = updates?.containsKey(key) ?? false;
    final newVersion = updates?[key];
    list.add(
      PackageInfo(
        name: name.isNotEmpty ? name : app,
        // ランタイムは同じ ID でブランチ違いが並ぶので、ブランチまで ID に入れる。
        id: runtime ? key : app,
        installed: installed,
        latest: updates == null
            ? null
            : hasUpdate
            ? (newVersion!.isNotEmpty ? newVersion : '新しいビルド')
            : installed,
        outdated: updates == null ? null : hasUpdate,
        note: [
          if (runtime) 'runtime',
          if (origin.isNotEmpty) origin,
          if (updates == null) '更新を確かめられませんでした',
        ].join(' · ').ifEmptyNull,
      ),
    );
  }
  return list;
}

/// Snap。
class SnapSource extends VersionSource {
  const SnapSource();

  @override
  String get id => 'snap';
  @override
  String get label => 'Snap';
  @override
  String get description => 'snap で入れたパッケージ（最新版はストアの追跡中のチャンネル）';
  @override
  Set<HostOs> get platforms => {HostOs.linux};

  @override
  bool isAvailable(CommandRunner runner) => runner.has('snap');

  @override
  Future<List<PackageInfo>> fetch(CommandRunner runner) async {
    final results = await Future.wait([
      runner.run('snap', ['list']),
      runner.run('snap', ['refresh', '--list']),
    ]);
    return parseSnap(results[0].stdout, results[1].stdout);
  }

  @override
  String? upgradeCommand(PackageInfo p) => 'sudo snap refresh ${p.name}';
}

/// `snap list` と `snap refresh --list`。どちらも先頭が「Name」の見出し行の表。
/// 更新が無いと `snap refresh --list` は「All snaps up to date.」とだけ出す。
List<PackageInfo> parseSnap(String list, String refresh) {
  List<(String, String, String)> table(String text) {
    final lines = const LineSplitter().convert(text);
    final start = lines.indexWhere((l) => l.startsWith('Name '));
    if (start < 0) return const [];
    return [
      for (final l in lines.skip(start + 1))
        if (l.trim().split(RegExp(r'\s+')) case [
          final name,
          final version,
          ...final rest,
        ])
          // snap list の 4 列目は追跡中のチャンネル。
          (name, version, rest.length >= 2 ? rest[1] : ''),
    ];
  }

  final updates = {for (final r in table(refresh)) r.$1: r.$2};
  return [
    for (final (name, version, tracking) in table(list))
      PackageInfo(
        name: name,
        installed: version,
        latest: updates[name] ?? version,
        outdated: updates.containsKey(name),
        note: tracking.isNotEmpty && tracking != '-' ? tracking : null,
      ),
  ];
}

extension on String {
  String? get ifEmptyNull => isEmpty ? null : this;
}
