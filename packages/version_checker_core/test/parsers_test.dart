import 'package:test/test.dart';
import 'package:version_checker_core/src/model.dart';
import 'package:version_checker_core/src/runner.dart';
import 'package:version_checker_core/src/sources/cargo.dart';
import 'package:version_checker_core/src/sources/homebrew.dart';
import 'package:version_checker_core/src/sources/languages.dart';
import 'package:version_checker_core/src/sources/linux.dart';
import 'package:version_checker_core/src/sources/linux_apps.dart';
import 'package:version_checker_core/src/sources/runtimes.dart';
import 'package:version_checker_core/src/sources/windows.dart';
import 'package:version_checker_core/src/version_compare.dart';

void main() {
  group('compareVersions', () {
    test('数字として比べる', () {
      expect(compareVersions('1.10.0', '1.9.9'), greaterThan(0));
      expect(compareVersions('v2.0', '2.0'), 0);
      expect(compareVersions('1.2.3', '1.2.3_1'), lessThan(0));
    });
    test('プレリリースは正式版より古い', () {
      expect(compareVersions('1.0.0rc1', '1.0.0'), lessThan(0));
      expect(compareVersions('1.0.0-beta.2', '1.0.0'), lessThan(0));
    });
    test('Debian の epoch', () {
      expect(compareVersions('1:1.0', '2.0'), greaterThan(0));
    });
    test('版を取り出す', () {
      expect(extractVersion('git version 2.39.5 (Apple Git-154)'), '2.39.5');
      expect(extractVersion('go version go1.22.0 darwin/arm64'), '1.22.0');
      expect(extractVersion('Client Version: v1.30.0'), '1.30.0');
      expect(extractVersion('nothing'), isNull);
    });
  });

  test('Homebrew', () {
    final outdated = parseBrewOutdated(
      '''
{"formulae":[{"name":"git","installed_versions":["2.40.0"],"current_version":"2.41.0","pinned":false}],
 "casks":[{"name":"firefox","installed_versions":["120.0"],"current_version":"121.0"}]}''',
    );
    final formulae = parseBrewList(
      'git 2.40.0\nopenssl@3 3.1.0 3.2.0\n',
      outdated,
      cask: false,
    );
    expect(formulae.map((p) => (p.name, p.installed, p.status)), [
      ('git', '2.40.0', PackageStatus.outdated),
      ('openssl@3', '3.2.0', PackageStatus.upToDate),
    ]);
    expect(formulae.first.latest, '2.41.0');
    final casks = parseBrewList('firefox 120.0\n', outdated, cask: true);
    expect(casks.single.status, PackageStatus.outdated);
    expect(
      const HomebrewSource().upgradeCommand(casks.single),
      'brew upgrade --cask firefox',
    );
  });

  test('apt', () {
    final up = parseAptUpgradable('''
Listing... Done
curl/jammy-updates 7.81.0-1ubuntu1.15 amd64 [upgradable from: 7.81.0-1ubuntu1.14]
''');
    final list = parseDpkgQuery(
      'ii \tcurl\t7.81.0-1ubuntu1.14\nii \tbash\t5.1-6ubuntu1\nrc \told\t1.0\n',
      up,
    );
    expect(list.map((p) => (p.name, p.status)), [
      ('curl', PackageStatus.outdated),
      ('bash', PackageStatus.upToDate),
    ]);
    expect(list.first.latest, '7.81.0-1ubuntu1.15');
  });

  test('dnf', () {
    final up = parseDnfCheckUpdate('''

kernel.x86_64          6.6.9-200.fc39         updates
Obsoleting Packages
''');
    expect(up, {'kernel': '6.6.9-200.fc39'});
    final list = parseTabList('kernel\t6.6.8-200.fc39\nbash\t5.2-1\n', up);
    expect(list.first.status, PackageStatus.outdated);
    expect(list.last.status, PackageStatus.upToDate);
  });

  test('pacman', () {
    final up = parsePacmanUpdates('linux 6.6.8.arch1-1 -> 6.6.9.arch1-1\n');
    final list = parseSpaceList('linux 6.6.8.arch1-1\nbash 5.2-1\n', up);
    expect(list.first.latest, '6.6.9.arch1-1');
    expect(list.last.status, PackageStatus.upToDate);
  });

  group('winget', () {
    test('利用可能な版の列がある表', () {
      const out =
          '\r   - \r   \\ \r'
          'Name               Id                    Version      Available    Source\r\n'
          '---------------------------------------------------------------------------\r\n'
          'Git                Git.Git               2.42.0       2.43.0       winget\r\n'
          'Microsoft Edge     Microsoft.Edge        120.0.2210   \u0020            winget\r\n'
          'Some App           ARP\\Machine\\X64\\Foo   1.0                       \r\n';
      final list = parseWingetTable(out);
      expect(list.map((p) => (p.name, p.id, p.installed, p.status)), [
        ('Git', 'Git.Git', '2.42.0', PackageStatus.outdated),
        (
          'Microsoft Edge',
          'Microsoft.Edge',
          '120.0.2210',
          PackageStatus.upToDate,
        ),
        ('Some App', r'ARP\Machine\X64\Foo', '1.0', PackageStatus.unknown),
      ]);
      expect(list.first.latest, '2.43.0');
      expect(
        const WingetSource().upgradeCommand(list.first),
        'winget upgrade --id Git.Git --exact',
      );
    });

    test('日本語の見出しと全角の名前', () {
      const out =
          '名前           ID               バージョン 利用可能 ソース\n'
          '----------------------------------------------------------\n'
          '秀丸エディタ   Hidemaru.Editor  9.10       9.20     winget\n'
          '7-Zip          7zip.7zip        23.01               winget\n';
      final list = parseWingetTable(out);
      expect(list.map((p) => (p.name, p.id, p.installed, p.latest)), [
        ('秀丸エディタ', 'Hidemaru.Editor', '9.10', '9.20'),
        ('7-Zip', '7zip.7zip', '23.01', '23.01'),
      ]);
    });
  });

  test('Scoop', () {
    final list = parseScoop(
      '[{"Name":"git","Version":"2.42.0","Source":"main"},'
          '{"Name":"7zip","Version":"23.01","Source":"main"}]',
      '{"Name":"git","Installed Version":"2.42.0","Latest Version":"2.43.0"}',
    );
    expect(list.map((p) => (p.name, p.latest, p.status)), [
      ('git', '2.43.0', PackageStatus.outdated),
      ('7zip', '23.01', PackageStatus.upToDate),
    ]);
  });

  test('Chocolatey', () {
    final list = parseChoco(
      'chocolatey|2.2.2\nnodejs|20.10.0\n',
      'nodejs|20.10.0|21.5.0|false\n',
    );
    expect(list.map((p) => (p.name, p.latest, p.status)), [
      ('chocolatey', '2.2.2', PackageStatus.upToDate),
      ('nodejs', '21.5.0', PackageStatus.outdated),
    ]);
  });

  test('npm', () {
    final list = parseNpm(
      '{"dependencies":{"npm":{"version":"10.2.0"},"typescript":{"version":"5.3.3"}}}',
      '{"npm":{"current":"10.2.0","wanted":"10.2.5","latest":"10.2.5"}}',
    );
    expect(list.map((p) => (p.name, p.latest, p.status)), [
      ('npm', '10.2.5', PackageStatus.outdated),
      ('typescript', '5.3.3', PackageStatus.upToDate),
    ]);
  });

  test('pip（先頭の警告を飛ばす）', () {
    final list = parsePip(
      '[{"name":"pip","version":"23.0"},{"name":"six","version":"1.16.0"}]',
      'WARNING: something\n[{"name":"pip","version":"23.0","latest_version":"23.3.2"}]',
    );
    expect(list.map((p) => (p.name, p.latest, p.status)), [
      ('pip', '23.3.2', PackageStatus.outdated),
      ('six', '1.16.0', PackageStatus.upToDate),
    ]);
  });

  test('RubyGems', () {
    final list = parseGem(
      'bundler (default: 2.4.10)\nrake (13.1.0, 13.0.6)\n',
      'rake (13.1.0 < 13.2.0)\n',
    );
    expect(list.map((p) => (p.name, p.installed, p.status)), [
      ('bundler', '2.4.10', PackageStatus.upToDate),
      ('rake', '13.1.0', PackageStatus.outdated),
    ]);
  });

  group('endoflife.date', () {
    final cycles = [
      {'cycle': '22', 'eol': '2027-04-30', 'latest': '22.3.0'},
      {'cycle': '20', 'eol': '2026-04-30', 'latest': '20.14.0'},
      {'cycle': '18', 'eol': '2025-04-30', 'latest': '18.20.3'},
    ];
    final today = DateTime(2026, 1, 1);

    test('同じ系列の新しい版がある', () {
      final p = matchEolCycle('Node.js', '20.10.0', cycles, today);
      expect(p.latest, '20.14.0');
      expect(p.status, PackageStatus.outdated);
      expect(p.note, contains('最新の系列は 22.3.0'));
    });
    test('サポートが終わった系列', () {
      final p = matchEolCycle('Node.js', '18.20.3', cycles, today);
      expect(p.status, PackageStatus.endOfLife);
    });
    test('最新', () {
      final p = matchEolCycle('Node.js', '22.3.0', cycles, today);
      expect(p.status, PackageStatus.upToDate);
    });
    test('長い系列名を優先（Python の 3.1 と 3.12）', () {
      final p = matchEolCycle('Python', '3.12.1', [
        {'cycle': '3.12', 'eol': '2028-10-31', 'latest': '3.12.4'},
        {'cycle': '3.1', 'eol': '2012-04-09', 'latest': '3.1.5'},
      ], today);
      expect(p.latest, '3.12.4');
    });
  });

  group('cargo', () {
    test('install --list', () {
      final list = parseCargoInstallList('''
cargo-edit v0.12.2:
    cargo-add
    cargo-rm
ripgrep v14.1.0:
    rg
foo v0.1.0 (https://github.com/x/foo#1234abcd):
    foo
''');
      expect(list, [
        (name: 'cargo-edit', version: '0.12.2', origin: null),
        (name: 'ripgrep', version: '14.1.0', origin: null),
        (
          name: 'foo',
          version: '0.1.0',
          origin: 'https://github.com/x/foo#1234abcd',
        ),
      ]);
    });
    test('索引の URL', () {
      expect(crateIndexUri('a').toString(), 'https://index.crates.io/1/a');
      expect(crateIndexUri('ab').toString(), 'https://index.crates.io/2/ab');
      expect(
        crateIndexUri('Abc').toString(),
        'https://index.crates.io/3/a/abc',
      );
      expect(
        crateIndexUri('ripgrep').toString(),
        'https://index.crates.io/ri/pg/ripgrep',
      );
    });
    test('取り下げとプレリリースを除いた最新版', () {
      const index = '''
{"name":"x","vers":"1.9.0","yanked":false}
{"name":"x","vers":"1.10.0","yanked":false}
{"name":"x","vers":"1.11.0","yanked":true}
{"name":"x","vers":"2.0.0-beta.1","yanked":false}
''';
      expect(latestCrateVersion(index), '1.10.0');
      expect(
        latestCrateVersion('{"vers":"0.1.0-alpha","yanked":false}\n'),
        '0.1.0-alpha',
      );
    });
    test('fetch（索引を差し替え）', () async {
      final source = CargoSource(
        fetchText: (uri) async => '{"vers":"14.1.0","yanked":false}\n{"vers":"14.1.1","yanked":false}\n',
      );
      final p = await source.fetch(_FakeRunner('ripgrep v14.1.0:\n    rg\n'));
      expect(p.single.latest, '14.1.1');
      expect(p.single.status, PackageStatus.outdated);
    });
  });

  group('Flatpak', () {
    const apps =
        'Firefox\torg.mozilla.firefox\t122.0\tstable\tflathub\n'
        'GIMP\torg.gimp.GIMP\t2.10.36\tstable\tflathub\n';
    const runtimes =
        'Freedesktop Platform\torg.freedesktop.Platform\t23.08.12\t23.08\tflathub\n'
        'Freedesktop Platform\torg.freedesktop.Platform\t24.08.1\t24.08\tflathub\n';
    const updates =
        'org.mozilla.firefox\t123.0\tstable\n'
        'org.freedesktop.Platform\t\t23.08\n';

    test('更新あり・ランタイムのブランチ', () {
      final up = parseFlatpakUpdates(updates);
      final a = parseFlatpakList(apps, up, runtime: false);
      final r = parseFlatpakList(runtimes, up, runtime: true);
      expect(a.map((p) => (p.name, p.latest, p.status)), [
        ('Firefox', '123.0', PackageStatus.outdated),
        ('GIMP', '2.10.36', PackageStatus.upToDate),
      ]);
      expect(r.map((p) => (p.id, p.latest, p.status)), [
        ('org.freedesktop.Platform//23.08', '新しいビルド', PackageStatus.outdated),
        ('org.freedesktop.Platform//24.08', '24.08.1', PackageStatus.upToDate),
      ]);
      expect(
        const FlatpakSource().upgradeCommand(r.first),
        'flatpak update org.freedesktop.Platform//23.08',
      );
    });
    test('更新を確かめられなかったときは不明', () {
      final a = parseFlatpakList(apps, null, runtime: false);
      expect(a.first.status, PackageStatus.unknown);
      expect(a.first.note, contains('更新を確かめられませんでした'));
    });
  });

  test('Snap', () {
    const list = '''
Name     Version   Rev    Tracking       Publisher   Notes
core22   20240111  1122   latest/stable  canonical✓  base
firefox  122.0-2   3728   latest/stable  mozilla✓    -
''';
    const refresh = '''
Name     Version  Rev   Size   Publisher   Notes
firefox  123.0-1  3800  281MB  mozilla✓    -
''';
    final p = parseSnap(list, refresh);
    expect(p.map((p) => (p.name, p.latest, p.status, p.note)), [
      ('core22', '20240111', PackageStatus.upToDate, 'latest/stable'),
      ('firefox', '123.0-1', PackageStatus.outdated, 'latest/stable'),
    ]);
    expect(
      parseSnap(
        list,
        'All snaps up to date.\n',
      ).every((p) => p.status == PackageStatus.upToDate),
      isTrue,
    );
  });
}

/// どのコマンドにも同じ出力を返す。
class _FakeRunner extends CommandRunner {
  _FakeRunner(this.output) : super.withEnvironment(HostOs.linux, const {});
  final String output;

  @override
  Future<CommandResult> run(
    String exe,
    List<String> args, {
    Set<int> okExitCodes = const {0},
    Duration timeout = const Duration(minutes: 3),
  }) async => CommandResult(0, output, '');
}
