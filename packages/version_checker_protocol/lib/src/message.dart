import 'json.dart';

/// 画面に出す文 1 つ。JSON には文ではなく [code] と [params] を入れ、表示する側が
/// [MessageCatalog] で訳す。[text] は英語の予備の文で、文言表に無い [code] のとき
/// （新しい client と古い admin の組み合わせなど）にそのまま出す。
///
/// 作るときは [Messages] の関数を使う（[text] を英語の文言表から作るため）。
class Message {
  const Message(this.code, {this.params = const {}, required this.text});

  /// 訳さない自由な文（パッケージマネージャーのリモート名など）。
  const Message.raw(this.text) : code = rawCode, params = const {};

  static const rawCode = 'raw';

  final String code;

  /// 文に埋める値。値は訳さない（版、コマンド名、エラーの詳しい内容など）。
  final Map<String, String> params;

  /// 英語の文。
  final String text;

  bool get isRaw => code == rawCode;

  Map<String, Object?> toJson() => {
    'code': code,
    if (params.isNotEmpty) 'params': params,
    'text': text,
  };

  /// 古い形（文字列だけ）も読む。そのときは [Message.raw]。
  static Message readFrom(Object? value, String path) {
    if (value is String) return Message.raw(value);
    final r = JsonReader.of(value, path);
    return Message(
      r.string('code'),
      params: r.stringMap('params'),
      text: r.optString('text') ?? '',
    );
  }

  factory Message.fromJson(Object? json) => readFrom(json, r'$');

  @override
  bool operator ==(Object other) =>
      other is Message &&
      other.code == code &&
      other.text == text &&
      other.params.length == params.length &&
      params.entries.every((e) => other.params[e.key] == e.value);

  @override
  int get hashCode => Object.hash(
    code,
    text,
    Object.hashAllUnordered(
      params.entries.map((e) => Object.hash(e.key, e.value)),
    ),
  );

  @override
  String toString() => text;
}

/// 中身を [Message] で持つ例外。表示する側が訳せる。
abstract class CodedException implements Exception {
  Message get message;

  @override
  String toString() => message.text;
}
