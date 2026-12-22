/// PC に入っているソフトウェアとライブラリの版を調べ、最新版と比べる。
///
/// ```dart
/// final checker = await VersionChecker.create();            // この PC
/// // final checker = VersionCheckerClient(Uri.parse(url));  // サーバー
/// final report = await checkAll(checker);
/// print(jsonEncode(report.toJson()));
/// ```
library;

export 'src/backend.dart';
export 'src/checker.dart';
export 'src/http.dart' show FetchText, httpGetText;
export 'src/model.dart';
export 'src/remote.dart';
export 'src/runner.dart';
export 'src/sources/all_sources.dart';
export 'src/sources/source.dart';
export 'src/version_compare.dart';
export 'src/vulns/osv_match.dart'
    show compareDebianVersions, compareSemver, cvss3BaseScore;
export 'src/vulns/osv_offline.dart';
export 'src/vulns/providers.dart';
