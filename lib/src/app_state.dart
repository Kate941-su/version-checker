import 'package:flutter/foundation.dart';
import 'package:version_checker_core/version_checker_core.dart';

/// 表示に使う文言表。言語の切り替えは後で入れる（今は日本語）。
const MessageCatalog ui = MessageCatalog.ja;

/// ソースの名前と説明を表示の言語で。
extension SourceInfoText on SourceInfo {
  String get displayLabel => ui.sourceLabel(id, fallback: label);
  String get displayDescription =>
      ui.sourceDescription(id, fallback: description);
}

/// 例外を表示の言語の文にする。
String errorText(Object e) => e is CodedException ? ui.render(e.message) : '$e';

/// データをどこから取るか。
sealed class Connection {
  const Connection();
}

/// この PC を調べる。
class LocalConnection extends Connection {
  const LocalConnection({this.vulns = false});

  /// 脆弱性も調べるか（OSV.dev の API に問い合わせる）。
  final bool vulns;
}

/// サーバー（`version_checker serve`）に聞く。
class RemoteConnection extends Connection {
  const RemoteConnection(this.url, {this.token});
  final Uri url;
  final String? token;
}

/// [Connection] から [VersionBackend] を作る。
Future<VersionBackend> connect(Connection c) async => switch (c) {
  LocalConnection(:final vulns) => await VersionChecker.create(
    vulns: vulns ? VulnScanner.forMode(VulnMode.api) : null,
  ),
  RemoteConnection(:final url, :final token) => VersionCheckerClient(
    url.path.endsWith('/') ? url : url.replace(path: '${url.path}/'),
    token: token,
  ),
};

enum LoadState { waiting, loading, done, failed }

/// 1 つのソースの結果。
class SourceState {
  SourceState(this.source);

  final SourceInfo source;
  LoadState state = LoadState.waiting;
  List<PackageInfo> packages = const [];
  String? error;

  /// 脆弱性を調べられなかった理由。
  String? vulnError;
  Duration? elapsed;

  /// 実際に調べた時刻（サーバーなら、サーバーが調べた時刻）。
  DateTime? checkedAt;

  int count(PackageStatus s) => packages.where((p) => p.status == s).length;

  /// 対応が必要なもの（更新あり・サポート終了・脆弱性あり）の数。
  int get attention => packages.where((p) => p.needsAttention).length;
}

/// 表に出す 1 行。
class PackageRow {
  const PackageRow(this.source, this.package);
  final SourceInfo source;
  final PackageInfo package;
}

/// 状態で絞り込む。
enum StatusFilter {
  all,
  needsAttention,
  vulnerable,
  outdated,
  endOfLife,
  unknown,
}

/// 画面の状態。データは [VersionBackend] からだけ受け取る（この PC かサーバーかを知らない）。
class AppState extends ChangeNotifier {
  AppState({
    this.connection = const LocalConnection(),
    this.connector = connect,
  });

  /// [Connection] から [VersionBackend] を作る（テストで差し替える）。
  final Future<VersionBackend> Function(Connection) connector;
  Connection connection;
  VersionBackend? _backend;

  /// 接続を切り替えるたびに増やし、古い接続の結果を捨てる。
  int _generation = 0;

  HostInfo? host;

  /// 接続できなかったときの理由。
  String? connectError;

  /// 使えるソース。
  List<SourceState> sources = [];

  /// この OS 向けだがコマンドが入っていないソース。
  List<SourceInfo> unavailable = [];

  bool initializing = true;

  /// 読み込みが終わった時刻。
  DateTime? lastChecked;

  /// いちばん古い結果を調べた時刻。
  DateTime? get oldestCheck => sources
      .map((s) => s.checkedAt)
      .whereType<DateTime>()
      .fold<DateTime?>(null, (a, b) => a == null || b.isBefore(a) ? b : a);

  /// 選んでいるソース。null なら全部。
  String? selectedSourceId;
  String query = '';
  StatusFilter filter = StatusFilter.all;

  bool get isRemote => connection is RemoteConnection;

  /// この PC で脆弱性も調べているか。
  bool get vulnsEnabled => switch (connection) {
    LocalConnection(:final vulns) => vulns,
    RemoteConnection() => false,
  };

  /// 脆弱性を調べるかを切り替える（この PC のときだけ）。調べ直す。
  Future<void> setVulns(bool on) => setConnection(LocalConnection(vulns: on));

  /// 脆弱性の情報があるか（サーバーが調べていれば、サーバーのときも true）。
  bool get hasVulnData =>
      vulnsEnabled || sources.any((s) => s.packages.any((p) => p.vulnerable));

  bool get isLoading =>
      initializing || sources.any((s) => s.state == LoadState.loading);

  /// 接続して全ソースを読み込む。サーバーなら、サーバーがためている結果を使う。
  Future<void> init() async {
    final gen = ++_generation;
    initializing = true;
    connectError = null;
    host = null;
    sources = [];
    unavailable = [];
    selectedSourceId = null;
    lastChecked = null;
    if (filter == StatusFilter.vulnerable && !vulnsEnabled && !isRemote) {
      filter = StatusFilter.all;
    }
    notifyListeners();
    try {
      final backend = await connector(connection);
      final h = await backend.host();
      final list = await backend.listSources();
      if (gen != _generation) return;
      _backend = backend;
      host = h;
      sources = [
        for (final s in list)
          if (s.available) SourceState(s),
      ];
      unavailable = [
        for (final s in list)
          if (!s.available) s,
      ];
    } catch (e) {
      if (gen != _generation) return;
      _backend = null;
      connectError = errorText(e);
    }
    initializing = false;
    notifyListeners();
    if (_backend != null) await refreshAll(refresh: !isRemote);
  }

  /// 接続先を変える。
  Future<void> setConnection(Connection c) {
    connection = c;
    return init();
  }

  Future<void> refreshAll({bool refresh = true}) async {
    final gen = _generation;
    await Future.wait(sources.map((s) => this.refresh(s, refresh: refresh)));
    if (gen != _generation) return;
    lastChecked = DateTime.now();
    notifyListeners();
  }

  Future<void> refresh(SourceState s, {bool refresh = true}) async {
    final backend = _backend;
    final gen = _generation;
    if (backend == null || s.state == LoadState.loading) return;
    s
      ..state = LoadState.loading
      ..error = null;
    notifyListeners();
    try {
      final r = await backend.check(s.source.id, refresh: refresh);
      if (gen != _generation) return;
      s
        ..packages = r.packages
        ..elapsed = r.elapsed
        ..checkedAt = r.checkedAt.toLocal()
        ..error = r.error == null ? null : ui.render(r.error!)
        ..vulnError = r.vulnError == null ? null : ui.render(r.vulnError!)
        ..state = r.ok ? LoadState.done : LoadState.failed;
    } catch (e) {
      if (gen != _generation) return;
      s
        ..error = errorText(e)
        ..state = LoadState.failed;
    }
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

  /// 対応が必要なものの合計。
  int get attentionTotal => sources.fold(0, (n, s) => n + s.attention);

  /// 全ソースの合計。
  int total(PackageStatus? status) => sources.fold(
    0,
    (n, s) => n + (status == null ? s.packages.length : s.count(status)),
  );

  /// 絞り込み後の行。脆弱性あり（重い順）・サポート終了・更新ありを先に、その後は名前順。
  List<PackageRow> get rows {
    final q = query.trim().toLowerCase();
    final list = <PackageRow>[
      for (final s in sources)
        if (selectedSourceId == null || s.source.id == selectedSourceId)
          for (final p in s.packages)
            if (_matches(p, q)) PackageRow(s.source, p),
    ];
    int rank(PackageInfo p) {
      if (p.vulnerable) return p.worstSeverity!.index; // 0〜4
      return switch (p.status) {
        PackageStatus.endOfLife => 10,
        PackageStatus.outdated => 11,
        PackageStatus.unknown => 12,
        PackageStatus.upToDate => 13,
      };
    }

    list.sort((a, b) {
      final c = rank(a.package).compareTo(rank(b.package));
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
      StatusFilter.needsAttention => p.needsAttention,
      StatusFilter.vulnerable => p.vulnerable,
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
