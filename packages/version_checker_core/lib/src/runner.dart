import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:version_checker_protocol/version_checker_protocol.dart';

/// コマンドの結果。
class CommandResult {
  const CommandResult(this.exitCode, this.stdout, this.stderr);
  final int exitCode;
  final String stdout;
  final String stderr;
}

/// コマンドが失敗したとき。
class CommandException extends CodedException {
  CommandException(this.message);
  @override
  final Message message;
}

/// 外部コマンドを実行する。GUI から起動すると PATH が短い（macOS の Finder 起動など）ため、
/// ログインシェルの PATH を読み込んでから使う。
class CommandRunner {
  CommandRunner._(this.os, this._env);

  /// 環境を指定して作る（テスト用）。
  CommandRunner.withEnvironment(this.os, Map<String, String> env) : _env = env;

  final HostOs os;
  final Map<String, String> _env;

  static HostOs get currentOs => Platform.isMacOS
      ? HostOs.macos
      : Platform.isWindows
      ? HostOs.windows
      : HostOs.linux;

  static Future<CommandRunner> create() async {
    final os = currentOs;
    final env = Map<String, String>.of(Platform.environment);
    if (os != HostOs.windows) {
      final path = await _loginShellPath() ?? env['PATH'] ?? '';
      final home = env['HOME'] ?? '';
      final extra = [
        '/opt/homebrew/bin',
        '/opt/homebrew/sbin',
        '/usr/local/bin',
        '/home/linuxbrew/.linuxbrew/bin',
        '$home/.local/bin',
        '$home/.cargo/bin',
        '$home/go/bin',
        '/usr/bin',
        '/bin',
        '/usr/sbin',
        '/sbin',
      ];
      final parts = [...path.split(':'), ...extra];
      env['PATH'] = parts.where((p) => p.isNotEmpty).toSet().join(':');
      // Homebrew が勝手に自分を更新して遅くならないようにする。
      env['HOMEBREW_NO_AUTO_UPDATE'] = '1';
    }
    return CommandRunner._(os, env);
  }

  static Future<String?> _loginShellPath() async {
    final shell = Platform.environment['SHELL'] ?? '/bin/sh';
    try {
      final r = await Process.run(shell, [
        '-ilc',
        r'printf "__VC_PATH__%s__VC_END__" "$PATH"',
      ]).timeout(const Duration(seconds: 10));
      final m = RegExp(r'__VC_PATH__(.*)__VC_END__')
          .firstMatch(r.stdout.toString());
      return m?.group(1);
    } catch (_) {
      return null;
    }
  }

  /// PATH 上にあるコマンドの場所。無ければ null。
  String? which(String name) {
    final sep = os == HostOs.windows ? ';' : ':';
    final exts = os == HostOs.windows
        ? (_env['PATHEXT'] ?? '.EXE;.CMD;.BAT;.COM')
              .split(';')
              .map((e) => e.toLowerCase())
              .toList()
        : [''];
    final dirs = (_env['PATH'] ?? _env['Path'] ?? '').split(sep);
    for (final dir in dirs) {
      if (dir.isEmpty) continue;
      for (final ext in exts) {
        final f = File('$dir${Platform.pathSeparator}$name$ext');
        if (f.existsSync()) return f.path;
      }
    }
    return null;
  }

  bool has(String name) => which(name) != null;

  /// コマンドを実行する。[okExitCodes] 以外の終了コードなら [CommandException]。
  Future<CommandResult> run(
    String exe,
    List<String> args, {
    Set<int> okExitCodes = const {0},
    Duration timeout = const Duration(minutes: 3),
  }) async {
    final cmd = '$exe ${args.join(' ')}';
    final ProcessResult r;
    try {
      r = await Process.run(
        exe,
        args,
        environment: _env,
        includeParentEnvironment: false,
        runInShell: os == HostOs.windows,
        stdoutEncoding: const Utf8Codec(allowMalformed: true),
        stderrEncoding: const Utf8Codec(allowMalformed: true),
      ).timeout(timeout);
    } on TimeoutException {
      throw CommandException(Messages.commandTimeout(cmd, timeout.inSeconds));
    } on ProcessException catch (e) {
      throw CommandException(Messages.commandNotRunnable(cmd, e.message));
    }
    final result = CommandResult(
      r.exitCode,
      r.stdout as String,
      r.stderr as String,
    );
    if (!okExitCodes.contains(r.exitCode)) {
      final err = result.stderr.trim().isNotEmpty
          ? result.stderr.trim()
          : result.stdout.trim();
      throw CommandException(
        Messages.commandFailed(cmd, r.exitCode, _tail(err)),
      );
    }
    return result;
  }

  static String _tail(String s) {
    final lines = s.split('\n');
    return lines.length <= 8 ? s : lines.sublist(lines.length - 8).join('\n');
  }
}
