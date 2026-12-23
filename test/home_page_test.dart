import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:version_checker_core/version_checker_core.dart';
import 'package:version_checker_gui/main.dart';
import 'package:version_checker_gui/src/app_state.dart';

class _FakeBackend implements VersionBackend {
  _FakeBackend({this.vulns = false});
  final bool vulns;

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
        error: Messages.commandFailed('fake --list', 1, 'fake が失敗しました'),
      );
    }
    return SourceReport(
      source: info,
      checkedAt: DateTime.now(),
      elapsed: Duration.zero,
      packages: [
        const PackageInfo(name: 'alpha', installed: '1.0', latest: '1.0'),
        PackageInfo(
          name: 'beta-with-a-very-long-name-that-should-be-cut-off-nicely',
          id: 'Vendor.Beta',
          installed: '1.0.0-really-long-version-string',
          latest: '2.0.0',
          outdated: true,
          upgradeCommand: 'fake upgrade beta',
        ),
        PackageInfo(
          name: 'gamma',
          installed: '18.0',
          eol: true,
          notes: [Messages.eolCycle('18')],
        ),
        PackageInfo(name: 'delta', installed: '3.0'),
        if (vulns)
          const PackageInfo(
            name: 'lodash',
            installed: '4.17.20',
            latest: '4.17.20',
            outdated: false,
            vulns: [
              Vulnerability(
                id: 'GHSA-35jh-r3h4-6jhm',
                summary: 'Command Injection in lodash',
                severity: Severity.high,
                fixed: '4.17.21',
              ),
              Vulnerability(id: 'GHSA-x', severity: Severity.medium),
            ],
          ),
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
        LocalConnection(:final vulns) => _FakeBackend(vulns: vulns),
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
    // エラーと補足はコードで受け取り、日本語に訳して出す。
    expect(find.textContaining('fake --list が失敗しました'), findsOneWidget);
    expect(find.textContaining('fake が失敗しました'), findsOneWidget);
    expect(find.text('v18 系'), findsOneWidget);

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

  testWidgets('脆弱性: 確かめてから調べる・印・絞り込み・一覧', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final state = AppState(
      connector: (c) async => switch (c) {
        LocalConnection(:final vulns) => _FakeBackend(vulns: vulns),
        RemoteConnection() => throw UnimplementedError(),
      },
    );
    await tester.pumpWidget(VersionCheckerApp(state: state));
    await tester.runAsync(state.init);
    await tester.pumpAndSettle();
    final segments = find.byType(SegmentedButton<StatusFilter>);
    final vulnSegment = find.descendant(
      of: segments,
      matching: find.text('脆弱性'),
    );
    expect(vulnSegment, findsNothing);

    // やめれば何も変わらない。
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(find.textContaining('OSV.dev（Google が運営）'), findsOneWidget);
    await tester.tap(find.text('やめる'));
    await tester.pumpAndSettle();
    expect(state.vulnsEnabled, isFalse);

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    await tester.tap(find.text('送って調べる'));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
    expect(state.vulnsEnabled, isTrue);
    expect(find.text('2 · HIGH'), findsOneWidget);
    expect(find.text('要対応 3 / 全 5'), findsNWidgets(2));

    // 脆弱性のあるものが先頭。
    final names = tester
        .widgetList<Text>(find.byType(Text))
        .map((t) => t.data)
        .whereType<String>()
        .toList();
    expect(names.indexOf('lodash'), lessThan(names.indexOf('gamma')));

    await tester.tap(vulnSegment);
    await tester.pumpAndSettle();
    expect(find.text('alpha'), findsNothing);
    expect(find.text('lodash'), findsOneWidget);

    await tester.tap(find.text('2 · HIGH'));
    await tester.pumpAndSettle();
    expect(find.text('Command Injection in lodash'), findsOneWidget);
    expect(find.text('4.17.21 で直った'), findsOneWidget);
    expect(find.text('まだ直っていない'), findsOneWidget);
    await tester.tap(find.text('閉じる'));
    await tester.pumpAndSettle();

    // 切ると絞り込みは「すべて」に戻る。
    await tester.tap(find.byType(Switch));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
    expect(state.filter, StatusFilter.all);
    expect(find.text('alpha'), findsOneWidget);
  });
}
