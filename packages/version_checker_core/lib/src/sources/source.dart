import 'package:version_checker_protocol/version_checker_protocol.dart';

import '../runner.dart';

/// 版を調べる先（パッケージマネージャーなど）1 つ。
abstract class VersionSource {
  const VersionSource();

  /// 一意な ID。
  String get id;

  /// 英語の名前（JSON に入る予備の文）。文言表 [MessageCatalog] の
  /// `source.<id>.label` から取る。表示する側は自分の言語の表で引き直す。
  String get label => MessageCatalog.en.sourceLabel(id);

  /// 何を調べるかの短い説明（英語）。`source.<id>.description` から取る。
  String get description => MessageCatalog.en.sourceDescription(id);

  /// 対応する OS。
  Set<HostOs> get platforms;

  /// この PC で使えるか（コマンドが入っているか）。
  bool isAvailable(CommandRunner runner);

  /// 入っているパッケージと最新版を調べる。
  Future<List<PackageInfo>> fetch(CommandRunner runner);

  /// パッケージを更新するコマンド（画面からコピーできるようにする）。無ければ null。
  String? upgradeCommand(PackageInfo p) => null;
}
