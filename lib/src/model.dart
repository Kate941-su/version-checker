import 'version_compare.dart';

/// 動いている OS。
enum HostOs { macos, linux, windows }

/// 1 つのパッケージの状態。
enum PackageStatus {
  /// 最新版と同じ。
  upToDate,

  /// 新しい版がある。
  outdated,

  /// サポートが終わっている（endoflife.date による）。
  endOfLife,

  /// 最新版がわからない。
  unknown,
}

/// 入っているパッケージ（ソフトウェア・ライブラリ）1 件。
class PackageInfo {
  const PackageInfo({
    required this.name,
    required this.installed,
    this.latest,
    this.id,
    this.note,
    this.outdated,
    this.eol = false,
  });

  /// 表示名。
  final String name;

  /// パッケージマネージャー上の ID（winget の Id など）。名前と違うときだけ入れる。
  final String? id;

  /// 入っている版。
  final String installed;

  /// 最新版。わからなければ null。
  final String? latest;

  /// 補足（系列のサポート期限など）。
  final String? note;

  /// パッケージマネージャーが「更新あり」と判定したか。null なら版を比べて決める。
  final bool? outdated;

  /// サポート終了の系列か。
  final bool eol;

  PackageStatus get status {
    if (eol) return PackageStatus.endOfLife;
    if (outdated == true) return PackageStatus.outdated;
    if (latest == null) return PackageStatus.unknown;
    if (outdated == false) return PackageStatus.upToDate;
    return compareVersions(installed, latest!) < 0
        ? PackageStatus.outdated
        : PackageStatus.upToDate;
  }
}
