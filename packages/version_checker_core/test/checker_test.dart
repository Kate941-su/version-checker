import 'dart:convert';

import 'package:test/test.dart';
import 'package:version_checker_core/version_checker_core.dart';

class _Source extends VersionSource {
  const _Source(this.id, {this.available = true, this.fail = false});

  @override
  final String id;
  final bool available;
  final bool fail;

  @override
  String get label => 'L$id';
  @override
  String get description => 'D$id';
  @override
  Set<HostOs> get platforms => {HostOs.linux};
  @override
  bool isAvailable(CommandRunner runner) => available;
  @override
  Future<List<PackageInfo>> fetch(CommandRunner runner) async {
    if (fail) throw CommandException(_failure);
    if (id == 'crash') throw StateError('boom');
    return const [
      PackageInfo(name: 'a', installed: '1.0', latest: '2.0', outdated: true),
      PackageInfo(name: 'b', installed: '1.0', latest: '1.0'),
    ];
  }

  @override
  String? upgradeCommand(PackageInfo p) => 'up ${p.name}';
}

class _OtherOs extends _Source {
  const _OtherOs() : super('mac');
  @override
  Set<HostOs> get platforms => {HostOs.macos};
}

final _failure = Messages.commandFailed('broken --list', 2, 'boom');

void main() {
  final checker = VersionChecker(
    CommandRunner.withEnvironment(HostOs.linux, const {}),
    sources: const [
      _Source('ok'),
      _Source('missing', available: false),
      _Source('broken', fail: true),
      _Source('crash'),
      _OtherOs(),
    ],
  );

  test('この OS 向けのソースだけ', () async {
    expect((await checker.listSources()).map((s) => (s.id, s.available)), [
      ('ok', true),
      ('missing', false),
      ('broken', true),
      ('crash', true),
    ]);
  });

  test('更新ありにだけ更新コマンドを付ける・失敗は error に入る', () async {
    final r = await checkAll(checker);
    expect(r.sources.map((s) => s.source.id), ['ok', 'broken', 'crash']);
    final ok = r.sources.first;
    expect(ok.packages.map((p) => p.upgradeCommand), ['up a', null]);
    // コマンドの失敗はコードのまま、それ以外の例外は unexpected に包む。
    expect(r.sources[1].error, _failure);
    expect(r.sources[2].error!.code, 'unexpected');
    expect(r.sources[2].error!.params['detail'], contains('boom'));
    expect(() => checker.check('mac'), throwsArgumentError);
    final missing = await checker.check('missing');
    expect(missing.error, Messages.sourceNotInstalled('Lmissing'));
  });

  test('JSON にして戻しても同じ', () async {
    final r = await checkAll(checker, only: ['ok']);
    final json = jsonDecode(jsonEncode(r.toJson())) as Map<String, Object?>;
    expect((json['summary'] as Map)['outdated'], 1);
    final back = HostReport.fromJson(json);
    expect(back.os, HostOs.linux);
    final p = back.sources.single.packages;
    expect(p.map((p) => (p.name, p.status, p.upgradeCommand)), [
      ('a', PackageStatus.outdated, 'up a'),
      ('b', PackageStatus.upToDate, null),
    ]);
    expect(jsonEncode(back.toJson()), jsonEncode(r.toJson()));
  });

  test('すべてのソースの名前と説明が英語と日本語の文言表にある', () {
    for (final c in MessageCatalog.all) {
      for (final s in allSources) {
        expect(
          c.lookup('source.${s.id}.label'),
          isNotNull,
          reason: '${c.locale}: source.${s.id}.label',
        );
        expect(
          c.lookup('source.${s.id}.description'),
          isNotNull,
          reason: '${c.locale}: source.${s.id}.description',
        );
      }
    }
  });
}
