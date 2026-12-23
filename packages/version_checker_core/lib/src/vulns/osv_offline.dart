import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:version_checker_protocol/version_checker_protocol.dart';

import 'osv_match.dart';
import 'providers.dart';
import 'zip_reader.dart';

/// OSV が公開している ecosystem ごとの全データ（`<ecosystem>/all.zip`）を落として、
/// この PC の中で照らし合わせる。パッケージの一覧は外に送らない。
///
/// [cacheDir] に置くもの:
/// - `<ecosystem>.zip` と `<ecosystem>.meta.json`（Last-Modified と確かめた時刻）
/// - `<ecosystem>.<対象>.index.json`（照合用のキー → zip の中の位置）
///
/// 大きさの目安（2026 年 12 月）: Ubuntu 約 1 GB、npm 約 230 MB、Debian 約 95 MB、
/// PyPI 約 40 MB、Go 約 13 MB、RubyGems・crates.io 約 5 MB。入っているものの分だけ落とす。
class OsvOfflineProvider implements VulnProvider {
  OsvOfflineProvider(
    this.cacheDir, {
    this.maxAge = const Duration(hours: 24),
    Uri? baseUrl,
    void Function(String)? log,
  }) : baseUrl =
           baseUrl ??
           Uri.parse('https://osv-vulnerabilities.storage.googleapis.com/'),
       _log = log ?? ((_) {});

  final String cacheDir;

  /// これより古ければ取り直す（変わっていなければ取り直さない）。
  final Duration maxAge;
  final Uri baseUrl;
  final void Function(String) _log;

  /// 同じ zip を同時に 2 回準備しないようにする。
  final _preparing = <String, Future<_Index>>{};
  final _indexes = <String, _Index>{};

  @override
  bool handles(String ecosystem) =>
      osvTopEcosystems.contains(ecosystem.split(':').first);

  @override
  Future<Map<OsvPackage, List<Vulnerability>>> lookup(
    List<OsvPackage> packages,
  ) async {
    final byTop = <String, List<OsvPackage>>{};
    for (final p in packages.toSet()) {
      (byTop[p.topEcosystem] ??= []).add(p);
    }
    final result = <OsvPackage, List<Vulnerability>>{};
    for (final MapEntry(key: top, value: list) in byTop.entries) {
      final ecosystems = list.map((p) => p.ecosystem).toSet();
      final index = await _prepare(top, ecosystems);
      final zip = await ZipReader.open(_zipPath(top));
      try {
        // 同じ項目を何度も展開しないようにする（Debian は 1 つのソースパッケージに多くの行がある）。
        final cache = <int, Map<String, dynamic>>{};
        for (final p in list) {
          final locations = index.entries[p.key];
          if (locations == null) continue;
          final vulns = <Vulnerability>[];
          for (final loc in locations) {
            final vuln = cache[loc[0]] ??= jsonDecode(
              utf8.decode(await zip.readAt(loc[0], loc[1], loc[2])),
            ) as Map<String, dynamic>;
            if (vuln['withdrawn'] != null) continue;
            final m = matchAffected(vuln, p);
            if (m != null) vulns.add(toVulnerability(vuln, fixed: m.fixed));
          }
          if (vulns.isNotEmpty) result[p] = vulns;
        }
      } finally {
        await zip.close();
      }
    }
    return result;
  }

  String _zipPath(String top) => '$cacheDir/$top.zip';
  String _metaPath(String top) => '$cacheDir/$top.meta.json';
  String _indexPath(String top, Set<String> ecosystems) {
    final tag = (ecosystems.toList()..sort())
        .join('+')
        .replaceAll(RegExp(r'[^A-Za-z0-9.+]'), '_');
    return '$cacheDir/$top.$tag.index.json';
  }

  Future<_Index> _prepare(String top, Set<String> ecosystems) {
    final key = _indexPath(top, ecosystems);
    return _preparing[key] ??= () async {
      try {
        final stamp = await _download(top);
        final cached = _indexes[key];
        if (cached != null && cached.stamp == stamp) return cached;
        final file = File(key);
        if (await file.exists()) {
          final j =
              jsonDecode(await file.readAsString()) as Map<String, dynamic>;
          if (j['stamp'] == stamp) {
            return _indexes[key] = _Index.fromJson(j);
          }
        }
        _log('$top: 索引を作っています（${ecosystems.join(', ')}）');
        final watch = Stopwatch()..start();
        final index = await _buildIndex(top, ecosystems, stamp);
        await file.writeAsString(jsonEncode(index.toJson()));
        _log(
          '$top: 索引ができました（${index.entries.length} 件、${watch.elapsed.inSeconds} 秒）',
        );
        return _indexes[key] = index;
      } finally {
        _preparing.remove(key);
      }
    }();
  }

  /// 古ければ zip を取り直す。データの版を表す文字列（Last-Modified）を返す。
  Future<String> _download(String top) async {
    await Directory(cacheDir).create(recursive: true);
    final zip = File(_zipPath(top));
    final metaFile = File(_metaPath(top));
    Map<String, dynamic>? meta;
    if (await zip.exists() && await metaFile.exists()) {
      meta = jsonDecode(await metaFile.readAsString()) as Map<String, dynamic>;
      final checked = DateTime.tryParse(meta['checkedAt'] as String? ?? '');
      if (checked != null && DateTime.now().difference(checked) < maxAge) {
        return meta['lastModified'] as String;
      }
    }
    final uri = baseUrl.resolve('${Uri.encodeComponent(top)}/all.zip');
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20);
    try {
      final req = await client.getUrl(uri);
      if (meta != null) {
        req.headers.set(
          HttpHeaders.ifModifiedSinceHeader,
          meta['lastModified'] as String,
        );
      }
      final res = await req.close();
      if (res.statusCode == HttpStatus.notModified && meta != null) {
        await res.drain<void>();
        meta['checkedAt'] = DateTime.now().toIso8601String();
        await metaFile.writeAsString(jsonEncode(meta));
        return meta['lastModified'] as String;
      }
      if (res.statusCode != 200) {
        await res.drain<void>();
        throw HttpException('HTTP ${res.statusCode}', uri: uri);
      }
      final lastModified =
          res.headers.value(HttpHeaders.lastModifiedHeader) ??
          DateTime.now().toUtc().toIso8601String();
      _log('$top: OSV のデータを落としています（${_mb(res.contentLength)}）');
      final part = File('${zip.path}.part');
      await res.pipe(part.openWrite());
      await part.rename(zip.path);
      await metaFile.writeAsString(
        jsonEncode({
          'lastModified': lastModified,
          'checkedAt': DateTime.now().toIso8601String(),
        }),
      );
      return lastModified;
    } finally {
      client.close();
    }
  }

  static String _mb(int bytes) =>
      bytes < 0 ? '大きさ不明' : '${(bytes / 1024 / 1024).toStringAsFixed(0)} MB';

  Future<_Index> _buildIndex(
    String top,
    Set<String> ecosystems,
    String stamp,
  ) async {
    final zip = await ZipReader.open(_zipPath(top));
    final entries = <String, List<List<int>>>{};
    try {
      for (final e in zip.entries) {
        if (!e.name.endsWith('.json')) continue;
        final Map<String, dynamic> vuln;
        try {
          vuln = jsonDecode(
            utf8.decode(await zip.read(e)),
          ) as Map<String, dynamic>;
        } on FormatException {
          continue;
        }
        final keys = <String>{};
        for (final a in vuln['affected'] as List? ?? const []) {
          final p =
              (a as Map<String, dynamic>)['package'] as Map<String, dynamic>?;
          final eco = p?['ecosystem'] as String?;
          final name = p?['name'] as String?;
          if (eco == null || name == null || !ecosystems.contains(eco)) {
            continue;
          }
          keys.add('$eco|${normalizeName(eco, name)}');
        }
        for (final k in keys) {
          (entries[k] ??= []).add([
            e.localHeaderOffset,
            e.compressedSize,
            e.method,
          ]);
        }
      }
    } finally {
      await zip.close();
    }
    return _Index(stamp, entries);
  }
}

class _Index {
  _Index(this.stamp, this.entries);

  /// どの版の zip から作ったか。
  final String stamp;

  /// 照合用のキー → [[位置, 圧縮後の大きさ, 圧縮方式], …]
  final Map<String, List<List<int>>> entries;

  Map<String, Object?> toJson() => {'stamp': stamp, 'entries': entries};

  factory _Index.fromJson(Map<String, dynamic> j) =>
      _Index(j['stamp'] as String, {
        for (final e in (j['entries'] as Map<String, dynamic>).entries)
          e.key: [
            for (final l in e.value as List)
              [for (final n in l as List) n as int],
          ],
      });
}
