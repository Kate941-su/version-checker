import 'dart:convert';
import 'dart:io';

import 'backend.dart';

import 'package:version_checker_protocol/version_checker_protocol.dart';

/// サーバー（`version_checker serve`）の JSON API を使う [VersionBackend]。
class VersionCheckerClient implements VersionBackend {
  VersionCheckerClient(this.baseUrl, {this.token});

  /// 例: `http://192.168.1.10:8080`
  final Uri baseUrl;

  /// サーバーを `--token` 付きで動かしているときのトークン。
  final String? token;

  @override
  Future<HostInfo> host() async => HostInfo.fromJson(
    await _request('GET', 'api/v1/host') as Map<String, Object?>,
  );

  @override
  Future<List<SourceInfo>> listSources() async => [
    for (final s in await _request('GET', 'api/v1/sources') as List)
      SourceInfo.fromJson(s as Map<String, Object?>),
  ];

  @override
  Future<SourceReport> check(String id, {bool refresh = true}) async {
    final path = 'api/v1/sources/${Uri.encodeComponent(id)}';
    final json = refresh
        ? await _request('POST', '$path/refresh')
        : await _request('GET', path);
    return SourceReport.fromJson(json as Map<String, Object?>);
  }

  Future<Object?> _request(String method, String path) async {
    final uri = baseUrl.resolve(path);
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      final req = await client.openUrl(method, uri);
      if (token != null && token!.isNotEmpty) {
        req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      }
      // サーバー側で調べ終わるまで待つので長めにとる。
      final res = await req.close().timeout(const Duration(minutes: 5));
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode != 200) {
        // 表示の言語の切り替えは後で入れる（今は日本語）。
        final error = ApiError.tryParse(body)?.message;
        final msg = error == null ? body : MessageCatalog.ja.render(error);
        throw VersionClientException(
          '$method $uri: HTTP ${res.statusCode} $msg',
        );
      }
      return jsonDecode(body);
    } on SocketException catch (e) {
      throw VersionClientException('$uri に接続できませんでした: ${e.message}');
    } finally {
      client.close();
    }
  }
}

class VersionClientException implements Exception {
  VersionClientException(this.message);
  final String message;
  @override
  String toString() => message;
}
