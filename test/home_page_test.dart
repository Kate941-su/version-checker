import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:version_checker_core/version_checker_core.dart';
import 'package:version_checker_gui/main.dart';
import 'package:version_checker_gui/src/app_state.dart';

class _FakeBackend implements VersionBackend {
  @override
  Future<HostInfo> host() async =>
      const HostInfo(hostname: 'devbox', os: HostOs.linux, osVersion: 't');

  @override
  Future<List<SourceInfo>> listSources() async => const [
    SourceInfo(id: 'a', label: 'Fake a', description: 'テスト用', available: true),
    SourceInfo(id: 'b', label: 'Fake b', description: 'テスト用', available: true),
    SourceInfo(id: 'snap', label: 'Snap', description: '', available: false),
  ];

  @override
  Future<SourceReport> check(String id, {bool refresh = true}) async {
    final info = (await listSources()).firstWhere((s) => s.id == id);
    if (id == 'b') {
      return SourceReport(
        source: info,
        checkedAt: DateTime.now(),
        elapsed: Duration.zero,
        error: 'fake が失敗しました',
      );
    }
    return SourceReport(
      source: info,
      checkedAt: DateTime.now(),
      elapsed: Duration.zero,
      packages: const [
        PackageInfo(name: 'alpha', installed: '1.0', latest: '1.0'),
        PackageInfo(
          name: 'beta-with-a-very-long-name-that-should-be-cut-off-nicely',
          id: 'Vendor.Beta',
          installed: '1.0.0-really-long-version-string',
          latest: '2.0.0',
          outdated: true,
          upgradeCommand: 'fake upgrade beta',
        ),
        PackageInfo(name: 'gamma', installed: '18.0', eol: true, note: 'v18 系'),
        PackageInfo(name: 'delta', installed: '3.0'),
      ],
    );
  }
}

void main() {
  testWidgets('一覧・絞り込み・失敗の表示・接続できないとき', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final state = AppState(
      connector: (c) async => switch (c) {
        LocalConnection() => _FakeBackend(),
        RemoteConnection() => throw VersionClientException('つながりません'),
      },
    );
    await tester.pumpWidget(VersionCheckerApp(state: state));
    await tester.runAsync(state.init);
    await tester.pumpAndSettle();

    expect(find.text('devbox（linux）'), findsOneWidget);
    expect(find.textContaining('この PC に無いもの: Snap'), findsOneWidget);

    // サポート終了・更新ありが先に並ぶ。
    final names = tester
        .widgetList<Text>(find.byType(Text))
        .map((t) => t.data)
        .whereType<String>()
        .toList();
    expect(names.indexOf('gamma'), lessThan(names.indexOf('alpha')));
    expect(find.text('要対応 2 / 全 4'), findsNWidgets(2));
    expect(find.textContaining('fake が失敗しました'), findsOneWidget);

    await tester.tap(find.text('更新あり').first);
    await tester.pumpAndSettle();
    expect(find.text('alpha'), findsNothing);
    expect(find.byIcon(Icons.terminal), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pumpAndSettle();
    expect(find.text('該当するものはありません'), findsOneWidget);

    // サーバーに切り替え → つながらない。
    await tester.tap(find.byIcon(Icons.swap_horiz));
    await tester.pumpAndSettle();
    await tester.tap(find.text('サーバー'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'サーバーの URL'),
      'http://10.0.0.5:8080',
    );
    await tester.tap(find.text('つなぐ'));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
    expect(find.text('接続できませんでした'), findsOneWidget);
    expect(find.textContaining('つながりません'), findsOneWidget);

    await tester.tap(find.text('この PC を調べる'));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
    expect(find.text('devbox（linux）'), findsOneWidget);
  });
}
