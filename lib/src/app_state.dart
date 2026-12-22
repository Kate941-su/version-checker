import 'package:flutter/foundation.dart';

import 'model.dart';
import 'runner.dart';
import 'sources/source.dart';

enum LoadState { waiting, loading, done, failed }

/// 1 つのソースの結果。
class SourceState {
  SourceState(this.source);

  final VersionSource source;
  LoadState state = LoadState.waiting;
  List<PackageInfo> packages = const [];
  String? error;
  Duration? elapsed;

  int count(PackageStatus s) => packages.where((p) => p.status == s).length;
}

/// 表に出す 1 行。
class PackageRow {
  const PackageRow(this.source, this.package);
  final VersionSource source;
  final PackageInfo package;
}

/// 状態で絞り込む。
enum StatusFilter { all, needsAttention, outdated, endOfLife, unknown }

class AppState extends ChangeNotifier {
  AppState(this._sources, {Future<CommandRunner> Function()? createRunner})
    : _createRunner = createRunner ?? CommandRunner.create;

  final List<VersionSource> _sources;
  final Future<CommandRunner> Function() _createRunner;
  CommandRunner? _runner;

  /// この OS で使えるソースだけ。
  List<SourceState> sources = [];

  /// この OS 向けだがコマンドが入っていないソース。
  List<VersionSource> unavailable = [];

  bool initializing = true;
  DateTime? lastChecked;

  /// 選んでいるソース。null なら全部。
  String? selectedSourceId;
  String query = '';
  StatusFilter filter = StatusFilter.all;

  bool get isLoading =>
      initializing || sources.any((s) => s.state == LoadState.loading);

  Future<void> init() async {
    _runner = await _createRunner();
    final runner = _runner!;
    final forOs = _sources.where((s) => s.platforms.contains(runner.os));
    sources = [
      for (final s in forOs)
        if (s.isAvailable(runner)) SourceState(s),
    ];
    unavailable = [
      for (final s in forOs)
        if (!s.isAvailable(runner)) s,
    ];
    initializing = false;
    notifyListeners();
    await refreshAll();
  }

  Future<void> refreshAll() async {
    await Future.wait(sources.map(refresh));
    lastChecked = DateTime.now();
    notifyListeners();
  }

  Future<void> refresh(SourceState s) async {
    final runner = _runner;
    if (runner == null || s.state == LoadState.loading) return;
    s
      ..state = LoadState.loading
      ..error = null;
    notifyListeners();
    final watch = Stopwatch()..start();
    try {
      s.packages = await s.source.fetch(runner);
      s.state = LoadState.done;
    } catch (e) {
      s
        ..error = e.toString()
        ..state = LoadState.failed;
    }
    s.elapsed = watch.elapsed;
    notifyListeners();
  }

  void select(String? sourceId) {
    selectedSourceId = sourceId;
    notifyListeners();
  }

  void setQuery(String q) {
    query = q;
    notifyListeners();
  }

  void setFilter(StatusFilter f) {
    filter = f;
    notifyListeners();
  }

  SourceState? get selected =>
      sources.where((s) => s.source.id == selectedSourceId).firstOrNull;

  /// 全ソースの合計。
  int total(PackageStatus? status) => sources.fold(
    0,
    (n, s) => n + (status == null ? s.packages.length : s.count(status)),
  );

  /// 絞り込み後の行。更新あり・サポート終了を先に、その後は名前順。
  List<PackageRow> get rows {
    final q = query.trim().toLowerCase();
    final list = <PackageRow>[
      for (final s in sources)
        if (selectedSourceId == null || s.source.id == selectedSourceId)
          for (final p in s.packages)
            if (_matches(p, q)) PackageRow(s.source, p),
    ];
    int rank(PackageStatus st) => switch (st) {
      PackageStatus.endOfLife => 0,
      PackageStatus.outdated => 1,
      PackageStatus.unknown => 2,
      PackageStatus.upToDate => 3,
    };
    list.sort((a, b) {
      final c = rank(a.package.status).compareTo(rank(b.package.status));
      return c != 0
          ? c
          : a.package.name.toLowerCase().compareTo(
              b.package.name.toLowerCase(),
            );
    });
    return list;
  }

  bool _matches(PackageInfo p, String q) {
    final st = p.status;
    final okStatus = switch (filter) {
      StatusFilter.all => true,
      StatusFilter.needsAttention =>
        st == PackageStatus.outdated || st == PackageStatus.endOfLife,
      StatusFilter.outdated => st == PackageStatus.outdated,
      StatusFilter.endOfLife => st == PackageStatus.endOfLife,
      StatusFilter.unknown => st == PackageStatus.unknown,
    };
    if (!okStatus) return false;
    if (q.isEmpty) return true;
    return p.name.toLowerCase().contains(q) ||
        (p.id?.toLowerCase().contains(q) ?? false);
  }
}
