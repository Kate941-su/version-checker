import 'dart:convert';
import 'dart:io';

/// URL の中身を文字列で取る。テストで差し替えられるように関数の型にしている。
typedef FetchText = Future<String> Function(Uri uri);

/// [FetchText] の既定の実装。200 以外は [HttpException]。
Future<String> httpGetText(Uri uri) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  try {
    final req = await client.getUrl(uri);
    req.headers.set(
      HttpHeaders.userAgentHeader,
      'version-checker-gui (+https://github.com/jetstack/version-checker)',
    );
    final res = await req.close().timeout(const Duration(seconds: 20));
    final body = await res.transform(utf8.decoder).join();
    if (res.statusCode != 200) {
      throw HttpException('HTTP ${res.statusCode}', uri: uri);
    }
    return body;
  } finally {
    client.close();
  }
}

/// [items] を [concurrency] 個ずつ並べて処理する（相手のサーバーに負担をかけないため）。
Future<List<R>> mapLimited<T, R>(
  Iterable<T> items,
  int concurrency,
  Future<R> Function(T) f,
) async {
  final list = items.toList();
  final results = List<R?>.filled(list.length, null);
  var next = 0;
  Future<void> worker() async {
    while (next < list.length) {
      final i = next++;
      results[i] = await f(list[i]);
    }
  }

  await Future.wait(List.generate(concurrency, (_) => worker()));
  return results.cast<R>();
}

/// JSON を POST して、返ってきた本文を文字列で取る。
typedef PostJson = Future<String> Function(Uri uri, String body);

/// [PostJson] の既定の実装。200 以外は [HttpException]。
Future<String> httpPostJson(Uri uri, String body) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  try {
    final req = await client.postUrl(uri);
    req.headers
      ..contentType = ContentType.json
      ..set(HttpHeaders.userAgentHeader, 'version-checker-gui');
    req.write(body);
    final res = await req.close().timeout(const Duration(minutes: 2));
    final text = await res.transform(utf8.decoder).join();
    if (res.statusCode != 200) {
      throw HttpException('HTTP ${res.statusCode}: $text', uri: uri);
    }
    return text;
  } finally {
    client.close();
  }
}
