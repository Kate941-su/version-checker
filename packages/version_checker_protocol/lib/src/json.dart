/// 受け取った JSON の形が違う。[path] はどの項目か（`$.sources[2].packages[5].installed`）。
class ProtocolFormatException implements Exception {
  const ProtocolFormatException(this.path, this.problem);

  final String path;
  final String problem;

  @override
  String toString() => 'ProtocolFormatException: $path: $problem';
}

/// JSON のオブジェクトを、項目の道筋を覚えながら読む。
///
/// 項目が無い・型が違うときは [ProtocolFormatException] を投げる。知らない項目は無視する。
class JsonReader {
  JsonReader(this.json, [this.path = r'$']);

  /// [value] がオブジェクトでなければ [ProtocolFormatException]。
  factory JsonReader.of(Object? value, [String path = r'$']) {
    if (value is! Map) {
      throw ProtocolFormatException(path, 'expected an object');
    }
    return JsonReader(value.cast<String, Object?>(), path);
  }

  final Map<String, Object?> json;
  final String path;

  String pathOf(String key) => '$path.$key';

  bool has(String key) => json[key] != null;

  Object? raw(String key) => json[key];

  T? _opt<T>(String key, String type) {
    final v = json[key];
    if (v == null) return null;
    if (v is T) return v as T;
    throw ProtocolFormatException(pathOf(key), 'expected $type');
  }

  T _req<T>(String key, String type) =>
      _opt<T>(key, type) ??
      (throw ProtocolFormatException(pathOf(key), 'missing $type'));

  String string(String key) => _req<String>(key, 'a string');
  String? optString(String key) => _opt<String>(key, 'a string');

  int integer(String key) => _req<int>(key, 'an integer');
  int? optInt(String key) => _opt<int>(key, 'an integer');

  bool? optBool(String key) => _opt<bool>(key, 'a boolean');

  DateTime dateTime(String key) {
    final s = string(key);
    return DateTime.tryParse(s) ??
        (throw ProtocolFormatException(
          pathOf(key),
          'expected an ISO-8601 time',
        ));
  }

  T enumByName<T extends Enum>(String key, List<T> values) {
    final s = string(key);
    return values.asNameMap()[s] ??
        (throw ProtocolFormatException(pathOf(key), 'unknown value "$s"'));
  }

  JsonReader object(String key) => JsonReader.of(
    json[key] ?? (throw ProtocolFormatException(pathOf(key), 'missing object')),
    pathOf(key),
  );

  JsonReader? optObject(String key) =>
      json[key] == null ? null : JsonReader.of(json[key], pathOf(key));

  /// 配列を読む。無ければ空。[read] には要素と、その道筋（`...[3]`）を渡す。
  List<T> list<T>(String key, T Function(Object? item, String path) read) {
    final v = json[key];
    if (v == null) return [];
    if (v is! List) {
      throw ProtocolFormatException(pathOf(key), 'expected an array');
    }
    return [
      for (var i = 0; i < v.length; i++) read(v[i], '${pathOf(key)}[$i]'),
    ];
  }

  /// 文字列の値だけのオブジェクトを読む。無ければ空。
  Map<String, String> stringMap(String key) {
    final r = optObject(key);
    if (r == null) return {};
    return {
      for (final e in r.json.entries)
        e.key: e.value is String
            ? e.value as String
            : throw ProtocolFormatException(
                r.pathOf(e.key),
                'expected a string',
              ),
    };
  }
}
