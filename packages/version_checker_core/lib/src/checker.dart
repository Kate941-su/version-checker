import 'dart:io';

import 'backend.dart';

import 'package:version_checker_protocol/version_checker_protocol.dart';

import 'runner.dart';
import 'sources/all_sources.dart';
import 'sources/source.dart';
import 'vulns/providers.dart';

/// この PC のソースを動かして結果を作る [VersionBackend]。
class VersionChecker implements VersionBackend {
  VersionChecker(
    this.runner, {
    List<VersionSource> sources = allSources,
    this.vulns,
  }) : sources = [
         for (final s in sources)
           if (s.platforms.contains(runner.os)) s,
       ];

  /// この PC の PATH を読み込んで作る。
  static Future<VersionChecker> create({
    List<VersionSource> sources = allSources,
    VulnScanner? vulns,
  }) async => VersionChecker(
    await CommandRunner.create(),
    sources: sources,
    vulns: vulns,
  );

  final CommandRunner runner;

  /// 脆弱性も調べるとき。null なら調べない。
  final VulnScanner? vulns;

  /// この OS 向けのソース（コマンドが入っていないものも含む）。
  final List<VersionSource> sources;

  SourceInfo info(VersionSource s) => SourceInfo(
    id: s.id,
    label: s.label,
    description: s.description,
    available: s.isAvailable(runner),
  );

  @override
  Future<HostInfo> host() async => HostInfo(
    hostname: Platform.localHostname,
    os: runner.os,
    osVersion: Platform.operatingSystemVersion,
  );

  @override
  Future<List<SourceInfo>> listSources() async => [
    for (final s in sources) info(s),
  ];

  /// [id] のソースを調べる（いつも調べ直す）。失敗しても例外にせず、
  /// [SourceReport.error] に理由を入れる。この OS に無い ID なら [ArgumentError]。
  @override
  Future<SourceReport> check(String id, {bool refresh = true}) async {
    final source = sources.where((s) => s.id == id).firstOrNull;
    if (source == null) throw ArgumentError.value(id, 'id', 'no such source');
    final i = info(source);
    final watch = Stopwatch()..start();
    final at = DateTime.now();
    if (!i.available) {
      return SourceReport(
        source: i,
        checkedAt: at,
        elapsed: Duration.zero,
        error: Messages.sourceNotInstalled(source.label),
      );
    }
    try {
      var packages = await source.fetch(runner);
      Message? vulnError;
      if (vulns != null) {
        (packages, vulnError) = await vulns!.annotate(packages);
      }
      return SourceReport(
        source: i,
        checkedAt: at,
        elapsed: watch.elapsed,
        vulnError: vulnError,
        packages: [
          for (final p in packages)
            p.status == PackageStatus.outdated
                ? p.copyWith(upgradeCommand: source.upgradeCommand(p))
                : p,
        ],
      );
    } catch (e) {
      return SourceReport(
        source: i,
        checkedAt: at,
        elapsed: watch.elapsed,
        error: e is CodedException
            ? e.message
            : Messages.unexpected(e.toString()),
      );
    }
  }
}
