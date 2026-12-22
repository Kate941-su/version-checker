import '../model.dart';
import '../runner.dart';

/// 版を調べる先（パッケージマネージャーなど）1 つ。
abstract class VersionSource {
  const VersionSource();

  /// 一意な ID。
  String get id;

  /// 画面に出す名前。
  String get label;

  /// 何を調べるかの短い説明。
  String get description;

  /// 対応する OS。
  Set<HostOs> get platforms;

  /// この PC で使えるか（コマンドが入っているか）。
  bool isAvailable(CommandRunner runner);

  /// 入っているパッケージと最新版を調べる。
  Future<List<PackageInfo>> fetch(CommandRunner runner);

  /// パッケージを更新するコマンド（画面からコピーできるようにする）。無ければ null。
  String? upgradeCommand(PackageInfo p) => null;
}
