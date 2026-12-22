import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:version_checker_gui/main.dart';
import 'package:version_checker_gui/src/app_state.dart';
import 'package:version_checker_gui/src/model.dart';
import 'package:version_checker_gui/src/runner.dart';
import 'package:version_checker_gui/src/sources/source.dart';

class _FakeSource extends VersionSource {
  const _FakeSource(this.id, this.items, {this.fail = false});

  @override
  final String id;
  final List<PackageInfo> items;
  final bool fail;

  @override
  String get label => 'Fake $id';
  @override
  String get description => 'テスト用';
  @override
  Set<HostOs> get platforms => HostOs.values.toSet();
  @override
  bool isAvailable(CommandRunner runner) => true;
  @override
  Future<List<PackageInfo>> fetch(CommandRunner runner) async {
    if (fail) throw CommandException('fake が失敗しました');
    return items;
  }

  @override
  String? upgradeCommand(PackageInfo p) => 'fake upgrade ${p.name}';
}

void main() {
  testWidgets('一覧・絞り込み・失敗の表示', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final state = AppState(
      [
        const _FakeSource('a', [
          PackageInfo(name: 'alpha', installed: '1.0', latest: '1.0'),
          PackageInfo(
            name: 'beta-with-a-very-long-name-that-should-be-cut-off-nicely',
            id: 'Vendor.Beta',
            installed: '1.0.0-really-long-version-string',
            latest: '2.0.0',
            outdated: true,
          ),
          PackageInfo(
            name: 'gamma',
            installed: '18.0',
            eol: true,
            note: 'v18 系',
          ),
          PackageInfo(name: 'delta', installed: '3.0'),
        ]),
        const _FakeSource('b', [], fail: true),
      ],
      createRunner: () async =>
          CommandRunner.withEnvironment(HostOs.linux, const {}),
    );
    await tester.pumpWidget(VersionCheckerApp(state: state));
    await state.init();
    await tester.pumpAndSettle();

    // サポート終了・更新ありが先に並ぶ。
    final names = tester
        .widgetList<Text>(find.byType(Text))
        .map((t) => t.data)
        .whereType<String>()
        .toList();
    expect(
      names.indexOf('gamma'),
      lessThan(
        names.indexOf(
          'beta-with-a-very-long-name-that-should-be-cut-off-nicely',
        ),
      ),
    );
    expect(find.text('要対応 2 / 全 4'), findsNWidgets(2));
    expect(find.textContaining('fake が失敗しました'), findsOneWidget);

    await tester.tap(find.text('更新あり').first);
    await tester.pumpAndSettle();
    expect(find.text('alpha'), findsNothing);
    expect(find.byIcon(Icons.terminal), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pumpAndSettle();
    expect(find.text('該当するものはありません'), findsOneWidget);
  });
}
