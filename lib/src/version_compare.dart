/// 版の文字列を比べる。a が古ければ負、同じなら 0、新しければ正。
///
/// `v1.2.3`、`1:2.3-1ubuntu1`（Debian の epoch）、`1.2.3_1`（Homebrew の revision）、
/// `1.2.0rc1` のような形を、数字は数として、それ以外は文字として順に比べる。
int compareVersions(String a, String b) {
  final pa = _tokens(a);
  final pb = _tokens(b);
  final epochA = _epoch(a), epochB = _epoch(b);
  if (epochA != epochB) return epochA.compareTo(epochB);
  for (var i = 0; i < pa.length || i < pb.length; i++) {
    if (i >= pa.length) return _isPreRelease(pb[i]) ? 1 : -1;
    if (i >= pb.length) return _isPreRelease(pa[i]) ? -1 : 1;
    final x = pa[i], y = pb[i];
    final nx = int.tryParse(x), ny = int.tryParse(y);
    int c;
    if (nx != null && ny != null) {
      c = nx.compareTo(ny);
    } else if (nx != null) {
      // 数字の方を新しいとみなす（1.0.1 > 1.0.rc1）。
      c = 1;
    } else if (ny != null) {
      c = -1;
    } else {
      c = x.compareTo(y);
    }
    if (c != 0) return c;
  }
  return 0;
}

int _epoch(String v) {
  final m = RegExp(r'^(\d+):').firstMatch(v.trim());
  return m == null ? 0 : int.parse(m.group(1)!);
}

List<String> _tokens(String v) {
  var s = v.trim().toLowerCase();
  s = s.replaceFirst(RegExp(r'^\d+:'), '');
  s = s.replaceFirst(RegExp(r'^v(?=\d)'), '');
  return RegExp(r'\d+|[a-z]+').allMatches(s).map((m) => m.group(0)!).toList();
}

bool _isPreRelease(String token) => const {
  'alpha',
  'a',
  'beta',
  'b',
  'rc',
  'pre',
  'dev',
  'preview',
}.contains(token);

/// コマンドの出力から最初の版らしい文字列（`1.2`、`1.2.3` など）を取り出す。
String? extractVersion(String text) =>
    RegExp(r'\d+(?:\.\d+)+').firstMatch(text)?.group(0);
