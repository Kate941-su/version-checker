import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:version_checker_admin_server/admin_api.dart';
import 'package:version_checker_admin_web/src/api.dart';
import 'package:version_checker_admin_web/src/app.dart';

HostReport _fixture() => HostReport.fromJson(
  jsonDecode(
    File('../../packages/version_checker_protocol/test/fixtures/report_v1.json')
        .readAsStringSync(),
  ) as Map<String, Object?>,
);

final _device = DeviceSummary(
  id: '11111111-2222-4333-8444-555555555555',
  hostname: 'devbox-01',
  os: 'linux',
  osVersion: 'Debian GNU/Linux 12 (bookworm)',
  agentVersion: '0.1.0',
  agentOutdated: true,
  enrolledAt: DateTime.utc(2026, 12, 1),
  lastReportAt: DateTime.now().subtract(const Duration(hours: 2)),
  stale: false,
  packageCount: 12,
  outdated: 3,
  eol: 1,
  unknown: 0,
  vulns: 2,
  vulnCritical: 1,
  vulnHigh: 1,
  vulnMedium: 0,
  vulnLow: 0,
  failedSources: 1,
);

/// 管理用 API の偽物。ログインしたかどうかを覚える。
class _FakeServer {
  bool loggedIn = false;
  final requests = <String>[];

  late final client = MockClient((req) async {
    requests.add('${req.method} ${req.url.path}');
    expect(req.headers['x-requested-with'], 'admin-web');
    http.Response json(Object? body, [int status = 200]) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
    final path = req.url.path.replaceFirst('/admin/api/', '');
    if (path == 'login') {
      final b = jsonDecode(req.body) as Map;
      if (b['password'] != 'secret-password') {
        return json(ApiError(Messages.loginFailed).toJson(), 401);
      }
      loggedIn = true;
      return json(
        const Me(
          email: 'owner@example.com',
          role: Role.owner,
          tenantName: 'ACME',
        ).toJson(),
      );
    }
    if (!loggedIn) return json(ApiError(Messages.loginRequired).toJson(), 401);
    return switch (path) {
      'me' => json(
        const Me(
          email: 'owner@example.com',
          role: Role.owner,
          tenantName: 'ACME',
        ).toJson(),
      ),
      'dashboard' => json(
        const Dashboard(
          devices: 7,
          reported24h: 5,
          stale: 2,
          neverReported: 1,
          withOutdated: 4,
          withEol: 3,
          withVulns: {'critical': 1, 'high': 2, 'medium': 0, 'low': 0},
          topOutdated: [
            PackageCount(sourceId: 'apt', name: 'openssl', devices: 4),
          ],
          os: {'linux': 5, 'macos': 2},
          agentVersions: {'0.2.0': 6, '0.1.0': 1},
          staleAfterHours: 72,
        ).toJson(),
      ),
      'devices' => json(
        ResultPage(
          total: 1,
          page: 1,
          pageSize: 50,
          items: [_device],
        ).toJson((d) => d.toJson()),
      ),
      final p when p.startsWith('devices/') => json(
        DeviceDetail(
          device: _device,
          report: _fixture(),
          receivedAt: DateTime.now(),
        ).toJson(),
      ),
      _ => json(ApiError(Messages.notFound).toJson(), 404),
    };
  });
}

Future<_FakeServer> _pump(
  WidgetTester tester, {
  Locale? locale,
  String route = '/',
}) async {
  tester.view.physicalSize = const Size(1600, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  tester.binding.platformDispatcher.defaultRouteNameTestValue = route;
  addTearDown(tester.binding.platformDispatcher.clearDefaultRouteNameTestValue);
  final server = _FakeServer();
  final state = AdminState(
    AdminApi(client: server.client, base: Uri.parse('http://admin.test/')),
    locale: locale,
  );
  await state.check();
  await tester.pumpWidget(AdminApp(state: state));
  await tester.pumpAndSettle();
  return server;
}

void main() {
  testWidgets('ログインしていなければログインの画面を出し、違うパスワードはコードを訳して出す', (tester) async {
    final server = await _pump(tester, locale: const Locale('en'));
    expect(find.text('Sign in to Version Checker admin'), findsOneWidget);

    await tester.enterText(find.byType(TextField).at(0), 'owner@example.com');
    await tester.enterText(find.byType(TextField).at(1), 'wrong');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();
    expect(find.text('Wrong email address or password'), findsOneWidget);

    await tester.enterText(find.byType(TextField).at(1), 'secret-password');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();
    expect(server.loggedIn, isTrue);
    // ダッシュボード
    expect(find.text('Stopped reporting'), findsWidgets);
    expect(find.text('7'), findsOneWidget);
    expect(find.text('openssl'), findsOneWidget);
    expect(find.text('ACME'), findsOneWidget);
  });

  testWidgets('日本語にすると画面もメッセージの文も日本語になる', (tester) async {
    await _pump(tester, locale: const Locale('ja'));
    expect(find.text('Version Checker admin にログイン'), findsOneWidget);
    await tester.enterText(find.byType(TextField).at(1), 'wrong');
    await tester.tap(find.widgetWithText(FilledButton, 'ログイン'));
    await tester.pumpAndSettle();
    expect(find.text('メールアドレスかパスワードが違います'), findsOneWidget);

    await tester.enterText(find.byType(TextField).at(1), 'secret-password');
    await tester.tap(find.widgetWithText(FilledButton, 'ログイン'));
    await tester.pumpAndSettle();
    expect(find.text('報告が止まった'), findsWidgets);
    expect(find.text('4 台'), findsWidgets);
  });

  testWidgets('端末の一覧から詳細を開くと、ソースごとの表とエラーを訳して出す', (tester) async {
    final server = await _pump(tester, locale: const Locale('ja'));
    server.loggedIn = true;
    final state = AdminScope.of(tester.element(find.byType(Scaffold).first));
    await state.check();
    await tester.pumpAndSettle();

    await tester.tap(find.text('端末').first);
    await tester.pumpAndSettle();
    expect(find.text('devbox-01'), findsOneWidget);
    expect(server.requests, contains('GET /admin/api/devices'));

    await tester.tap(find.text('devbox-01'));
    await tester.pumpAndSettle();
    final host = _fixture();
    expect(
      find.textContaining('すべてのソース (${host.packages.length})'),
      findsOneWidget,
    );
    // 調べるのに失敗したソースの文は、protocol の文言表で日本語に訳す。
    final failed = host.sources.firstWhere((s) => !s.ok);
    expect(
      find.textContaining(MessageCatalog.ja.render(failed.error!)),
      findsOneWidget,
    );
    // 脆弱性のあるものだけ
    await tester.tap(find.text('脆弱性あり'));
    await tester.pumpAndSettle();
    final vulnerable = host.packages.where((p) => p.vulnerable).toList();
    expect(
      find.text('${vulnerable.length} 件', findRichText: true),
      findsNothing,
    );
    expect(find.textContaining('${vulnerable.length} 件'), findsOneWidget);
  });

  testWidgets('URL から直接端末の詳細を開ける', (tester) async {
    final server = _FakeServer()..loggedIn = true;
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.binding.platformDispatcher.defaultRouteNameTestValue =
        '/devices/${_device.id}';
    addTearDown(
      tester.binding.platformDispatcher.clearDefaultRouteNameTestValue,
    );
    final state = AdminState(
      AdminApi(client: server.client, base: Uri.parse('http://admin.test/')),
      locale: const Locale('en'),
    );
    await state.check();
    await tester.pumpWidget(AdminApp(state: state));
    await tester.pumpAndSettle();
    expect(find.text('devbox-01'), findsOneWidget);
    expect(find.text('Delete device'), findsOneWidget);
    expect(server.requests, contains('GET /admin/api/devices/${_device.id}'));
  });
}
