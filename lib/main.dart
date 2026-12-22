import 'package:material_ui/material_ui.dart';

import 'src/app_state.dart';
import 'src/sources/all_sources.dart';
import 'src/ui/home_page.dart';

void main() {
  final state = AppState(allSources)..init();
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
