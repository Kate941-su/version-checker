import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'src/app_state.dart';
import 'src/ui/home_page.dart';

/// 環境変数 VERSION_CHECKER_SERVER（と VERSION_CHECKER_TOKEN）があれば、そのサーバーにつなぐ。
Connection _initialConnection() {
  final env = Platform.environment;
  final url = Uri.tryParse(env['VERSION_CHECKER_SERVER'] ?? '');
  if (url == null || !url.hasScheme) return const LocalConnection();
  return RemoteConnection(url, token: env['VERSION_CHECKER_TOKEN']);
}

void main() {
  final state = AppState(connection: _initialConnection())..init();
  runApp(VersionCheckerApp(state: state));
}

class VersionCheckerApp extends StatelessWidget {
  const VersionCheckerApp({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    ThemeData theme(Brightness b) => ThemeData(
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xFF3B6EA8),
        brightness: b,
      ),
    );
    return MaterialApp(
      title: 'Version Checker',
      debugShowCheckedModeBanner: false,
      theme: theme(Brightness.light),
      darkTheme: theme(Brightness.dark),
      home: HomePage(state: state),
    );
  }
}
