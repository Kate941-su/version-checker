// ignore_for_file: avoid_print

// 画面を出さずに、この PC で各ソースが読めるかを確かめる。
//   fvm dart run tool/probe.dart            # 使えるソースすべて
//   fvm dart run tool/probe.dart homebrew   # ソース ID を指定
import 'package:version_checker_gui/src/model.dart';
import 'package:version_checker_gui/src/runner.dart';
import 'package:version_checker_gui/src/sources/all_sources.dart';

Future<void> main(List<String> args) async {
  final runner = await CommandRunner.create();
  for (final s in allSources) {
    if (args.isNotEmpty && !args.contains(s.id)) continue;
    if (!s.platforms.contains(runner.os)) continue;
    if (!s.isAvailable(runner)) {
      print('== ${s.label}: この PC に無い');
      continue;
    }
    final watch = Stopwatch()..start();
    try {
      final list = await s.fetch(runner);
      final counts = {
        for (final st in PackageStatus.values)
          st.name: list.where((p) => p.status == st).length,
      };
      print(
        '== ${s.label}: ${list.length} 件 $counts（${watch.elapsedMilliseconds} ms）',
      );
      final show = list
          .where((p) => p.status != PackageStatus.upToDate)
          .take(8);
      for (final p in show.isEmpty ? list.take(3) : show) {
        print(
          '   ${p.name}  ${p.installed} -> ${p.latest ?? '?'}  [${p.status.name}]'
          '${p.note == null ? '' : '  (${p.note})'}',
        );
      }
    } catch (e) {
      print('== ${s.label}: 失敗 $e');
    }
  }
}
