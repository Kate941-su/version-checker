import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:version_checker_admin_server/admin_api.dart';

/// 管理用 API（`/admin/api/...`）の失敗。[message] は表示する側で訳す。
class AdminApiException implements Exception {
  AdminApiException(this.status, this.message);

  final int status;
  final Message message;

  bool get unauthorized => status == 401;

  @override
  String toString() => 'HTTP $status ${message.text}';
}

/// 管理用 API。ログインは Cookie（HttpOnly）で、同じオリジンのサーバーに送る。
class AdminApi {
  AdminApi({http.Client? client, Uri? base})
    : _client = client ?? http.Client(),
      base = base ?? Uri.base.resolve('/');

  final http.Client _client;
  final Uri base;

  /// 401（ログインが切れた）のときに呼ぶ。
  void Function()? onUnauthorized;

  /// 状態を変える要求には `X-Requested-With` を付ける（サーバーが CSRF よけに求める）。
  static const _headers = {
    'x-requested-with': 'admin-web',
    'content-type': 'application/json',
  };

  Future<Object?> _send(
    String method,
    String path, {
    Map<String, String?> query = const {},
    Object? body,
  }) async {
    final q = {
      for (final e in query.entries)
        if (e.value != null && e.value!.isNotEmpty) e.key: e.value!,
    };
    final uri = base
        .resolve('admin/api/$path')
        .replace(queryParameters: q.isEmpty ? null : q);
    final req = http.Request(method, uri)..headers.addAll(_headers);
    if (body != null) req.body = jsonEncode(body);
    final http.Response res;
    try {
      res = await http.Response.fromStream(await _client.send(req));
    } on http.ClientException catch (e) {
      throw AdminApiException(0, Message.raw(e.message));
    }
    final text = utf8.decode(res.bodyBytes);
    if (res.statusCode >= 400) {
      final m =
          ApiError.tryParse(text)?.message ??
          Message.raw('HTTP ${res.statusCode}');
      if (res.statusCode == 401 && path != 'login') onUnauthorized?.call();
      throw AdminApiException(res.statusCode, m);
    }
    return text.isEmpty ? null : jsonDecode(text);
  }

  Future<Me> login(String email, String password) async => Me.fromJson(
    await _send('POST', 'login', body: {'email': email, 'password': password}),
  );

  Future<void> logout() => _send('POST', 'logout');

  Future<Me> me() async => Me.fromJson(await _send('GET', 'me'));

  Future<Dashboard> dashboard() async =>
      Dashboard.fromJson(await _send('GET', 'dashboard'));

  Future<ResultPage<DeviceSummary>> devices({
    String query = '',
    String? os,
    DeviceFilter filter = DeviceFilter.all,
    DeviceSort sort = DeviceSort.hostname,
    bool descending = false,
    int page = 1,
    int pageSize = 50,
  }) async => ResultPage.fromJson(
    await _send(
      'GET',
      'devices',
      query: {
        'q': query,
        'os': os,
        'filter': filter.name,
        'sort': sort.name,
        'order': descending ? 'desc' : 'asc',
        'page': '$page',
        'pageSize': '$pageSize',
      },
    ),
    DeviceSummary.fromJson,
  );

  Future<DeviceDetail> device(String id) async =>
      DeviceDetail.fromJson(await _send('GET', 'devices/$id'));

  Future<void> deleteDevice(String id) => _send('DELETE', 'devices/$id');

  Future<ResultPage<PackageHit>> packages({
    String name = '',
    bool exact = false,
    String version = '',
    String status = '',
    String vuln = '',
    int page = 1,
    int pageSize = 50,
  }) async => ResultPage.fromJson(
    await _send(
      'GET',
      'packages',
      query: {
        'name': name,
        'exact': exact ? 'true' : null,
        'version': version,
        'status': status,
        'vuln': vuln,
        'page': '$page',
        'pageSize': '$pageSize',
      },
    ),
    PackageHit.fromJson,
  );

  Future<List<EnrollTokenInfo>> enrollTokens() async => [
    for (final t in await _send('GET', 'enroll-tokens') as List)
      EnrollTokenInfo.fromJson(t),
  ];

  Future<NewEnrollToken> createEnrollToken(String label, int? days) async =>
      NewEnrollToken.fromJson(
        await _send(
          'POST',
          'enroll-tokens',
          body: {'label': label, 'expiresInDays': ?days},
        ),
      );

  Future<void> revokeEnrollToken(String id) =>
      _send('DELETE', 'enroll-tokens/$id');

  Future<List<UserInfo>> users() async => [
    for (final u in await _send('GET', 'users') as List) UserInfo.fromJson(u),
  ];

  Future<void> createUser(String email, String password, Role role) => _send(
    'POST',
    'users',
    body: {'email': email, 'password': password, 'role': role.name},
  );

  Future<void> deleteUser(String id) => _send('DELETE', 'users/$id');

  Future<TenantSettings> settings() async =>
      TenantSettings.fromJson(await _send('GET', 'settings'));

  Future<void> saveSettings(TenantSettings s) =>
      _send('PUT', 'settings', body: s.toJson());

  Future<List<AuditEntry>> audit() async => [
    for (final (i, e) in (await _send('GET', 'audit') as List).indexed)
      AuditEntry.fromJson(e, '\$[$i]'),
  ];
}
