import 'json.dart';

/// 脆弱性の重大度。並びは重い順。JSON では [name]。
enum Severity {
  critical,
  high,
  medium,
  low,
  unknown;

  /// [other] 以上の重さか。unknown はどれ以上でもない。
  bool atLeast(Severity other) =>
      this != unknown && other != unknown && index <= other.index;

  /// 表示用（CRITICAL など）。
  String get label => name.toUpperCase();

  static Severity parse(String? s) => switch (s?.toLowerCase()) {
    'critical' => critical,
    'high' || 'important' => high,
    'medium' || 'moderate' => medium,
    'low' || 'negligible' => low,
    _ => unknown,
  };
}

/// 脆弱性 1 件。
class Vulnerability {
  const Vulnerability({
    required this.id,
    this.summary,
    this.severity = Severity.unknown,
    this.fixed,
    this.aliases = const [],
  });

  /// OSV の ID（GHSA-…、DEBIAN-CVE-…、UBUNTU-CVE-…、GO-… など）。
  final String id;
  final String? summary;
  final Severity severity;

  /// 直った版。わからない・まだ直っていないなら null。
  final String? fixed;

  /// 別名（CVE-… など）。
  final List<String> aliases;

  /// 詳しい説明のページ。
  String get url => id.startsWith('NODE-')
      ? 'https://nodejs.org/en/blog/vulnerability'
      : 'https://osv.dev/vulnerability/$id';

  Map<String, Object?> toJson() => {
    'id': id,
    if (summary != null) 'summary': summary,
    'severity': severity.name,
    if (fixed != null) 'fixed': fixed,
    if (aliases.isNotEmpty) 'aliases': aliases,
    'url': url,
  };

  factory Vulnerability.fromJson(Map<String, Object?> j) =>
      readFrom(JsonReader(j));

  /// 知らない重大度は [Severity.unknown] として読む（新しい client の値でも止めない）。
  static Vulnerability readFrom(JsonReader r) => Vulnerability(
    id: r.string('id'),
    summary: r.optString('summary'),
    severity:
        Severity.values.asNameMap()[r.optString('severity')] ??
        Severity.unknown,
    fixed: r.optString('fixed'),
    aliases: r.list('aliases', (v, p) {
      if (v is String) return v;
      throw ProtocolFormatException(p, 'expected a string');
    }),
  );
}

/// 脆弱性データベースで引くときの「種類・名前・版」。
///
/// [ecosystem] は OSV の ecosystem（`npm`、`PyPI`、`Debian:12`、`Ubuntu:22.04:LTS` など）。
/// OSV に無いものは独自の名前（`Node.js`）を使い、対応する情報源が引く。
class OsvPackage {
  const OsvPackage(this.ecosystem, this.name, this.version);

  final String ecosystem;
  final String name;
  final String version;

  /// ecosystem の最初の部分（`Debian:12` → `Debian`）。OSV のデータの zip の単位。
  String get topEcosystem => ecosystem.split(':').first;

  /// 名前の揺れをならした照合用のキー。
  String get key => '$ecosystem|${normalizeName(ecosystem, name)}';

  @override
  bool operator ==(Object other) =>
      other is OsvPackage &&
      other.ecosystem == ecosystem &&
      other.name == name &&
      other.version == version;

  @override
  int get hashCode => Object.hash(ecosystem, name, version);

  Map<String, Object?> toJson() => {
    'ecosystem': ecosystem,
    'name': name,
    'version': version,
  };

  static OsvPackage readFrom(JsonReader r) =>
      OsvPackage(r.string('ecosystem'), r.string('name'), r.string('version'));

  @override
  String toString() => '$ecosystem/$name@$version';
}

/// PyPI は大文字小文字と `-_.` の違いを同じとみなす（PEP 503）。
String normalizeName(String ecosystem, String name) => switch (ecosystem) {
  'PyPI' => name.toLowerCase().replaceAll(RegExp(r'[-_.]+'), '-'),
  'crates.io' || 'RubyGems' => name.toLowerCase(),
  _ => name,
};
