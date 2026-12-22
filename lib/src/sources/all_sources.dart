import 'homebrew.dart';
import 'languages.dart';
import 'linux.dart';
import 'runtimes.dart';
import 'source.dart';
import 'windows.dart';

/// 調べる先の一覧（表示順）。新しいソースはここに足す。
const List<VersionSource> allSources = [
  RuntimeSource(),
  HomebrewSource(),
  AptSource(),
  DnfSource(),
  PacmanSource(),
  WingetSource(),
  ScoopSource(),
  ChocolateySource(),
  NpmSource(),
  PipSource(),
  GemSource(),
];
