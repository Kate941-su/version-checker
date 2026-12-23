import 'package:material_ui/material_ui.dart';
import 'package:version_checker_admin_server/admin_api.dart';

import '../l10n/app_localizations.dart';
import 'api.dart';
import 'pages/dashboard_page.dart';
import 'pages/device_page.dart';
import 'pages/devices_page.dart';
import 'pages/login_page.dart';
import 'pages/packages_page.dart';
import 'pages/settings_page.dart';
import 'widgets.dart';

/// 画面をまたいで持つもの（ログインしている管理者・言語）。
class AdminState extends ChangeNotifier {
  AdminState(this.api, {this._locale, this.saveLocale}) {
    api.onUnauthorized = () {
      if (_me != null) {
        _me = null;
        notifyListeners();
      }
    };
  }

  final AdminApi api;

  /// 言語を選んだら保存する（ブラウザーの localStorage）。
  final void Function(Locale?)? saveLocale;

  Me? _me;
  Me? get me => _me;
  bool _checked = false;

  /// 最初の「ログインしているか」の確認が終わったか。
  bool get checked => _checked;

  Locale? _locale;

  /// null ならブラウザーの言語。
  Locale? get locale => _locale;

  set locale(Locale? l) {
    _locale = l;
    saveLocale?.call(l);
    notifyListeners();
  }

  Future<void> check() async {
    try {
      _me = await api.me();
    } on AdminApiException {
      _me = null;
    }
    _checked = true;
    notifyListeners();
  }

  Future<void> login(String email, String password) async {
    _me = await api.login(email, password);
    notifyListeners();
  }

  Future<void> logout() async {
    try {
      await api.logout();
    } finally {
      _me = null;
      notifyListeners();
    }
  }

  bool can(Role role) => _me?.role.atLeast(role) ?? false;
}

class AdminScope extends InheritedNotifier<AdminState> {
  const AdminScope({super.key, required AdminState state, required super.child})
    : super(notifier: state);

  static AdminState of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AdminScope>()!.notifier!;
}

class AdminApp extends StatelessWidget {
  const AdminApp({super.key, required this.state});
  final AdminState state;

  @override
  Widget build(BuildContext context) {
    ThemeData theme(Brightness b) => ThemeData(
      fontFamily: 'NotoSansJP',
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xFF3B6EA8),
        brightness: b,
      ),
    );
    return AdminScope(
      state: state,
      child: ListenableBuilder(
        listenable: state,
        builder: (context, _) => MaterialApp(
          onGenerateTitle: (c) => c.l10n.appTitle,
          debugShowCheckedModeBanner: false,
          theme: theme(Brightness.light),
          darkTheme: theme(Brightness.dark),
          locale: state.locale,
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            // Material・Cupertino・Widgets の 3 つ
            ...GlobalMaterialLocalizations.delegates,
          ],
          onGenerateRoute: (settings) => _route(settings),
          onGenerateInitialRoutes: (name) => [
            _route(RouteSettings(name: name)),
          ],
        ),
      ),
    );
  }

  static Route<void> _route(RouteSettings settings) {
    final uri = Uri.parse(settings.name ?? '/');
    final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    final (NavSection section, Widget page) = switch (segments) {
      ['devices', final id] => (
        NavSection.devices,
        DevicePage(key: ValueKey(id), deviceId: id),
      ),
      ['devices'] => (
        NavSection.devices,
        DevicesPage(
          key: ValueKey(uri.query),
          initialFilter: DeviceFilter.values
              .where((f) => f.name == uri.queryParameters['filter'])
              .firstOrNull,
        ),
      ),
      ['packages'] => (
        NavSection.packages,
        PackagesPage(key: ValueKey(uri.query), initial: uri.queryParameters),
      ),
      ['settings'] => (NavSection.settings, const SettingsPage()),
      _ => (NavSection.dashboard, const DashboardPage()),
    };
    return PageRouteBuilder(
      settings: settings,
      transitionDuration: Duration.zero,
      reverseTransitionDuration: Duration.zero,
      pageBuilder: (context, _, _) => _Gate(
        child: Shell(section: section, child: page),
      ),
    );
  }
}

/// ログインしていなければログインの画面を出す（URL はそのまま。ログインしたらその画面に戻る）。
class _Gate extends StatelessWidget {
  const _Gate({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final state = AdminScope.of(context);
    if (!state.checked) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (state.me == null) return const LoginPage();
    return child;
  }
}

enum NavSection { dashboard, devices, packages, settings }

/// 左の行き先と、上の帯（組織・管理者・言語）。
class Shell extends StatelessWidget {
  const Shell({super.key, required this.section, required this.child});

  final NavSection section;
  final Widget child;

  static const _paths = {
    NavSection.dashboard: '/',
    NavSection.devices: '/devices',
    NavSection.packages: '/packages',
    NavSection.settings: '/settings',
  };

  @override
  Widget build(BuildContext context) {
    final state = AdminScope.of(context);
    final l = context.l10n;
    final theme = Theme.of(context);
    final me = state.me!;
    return Scaffold(
      body: Row(
        children: [
          NavigationRail(
            selectedIndex: section.index,
            labelType: NavigationRailLabelType.all,
            leading: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Icon(
                Icons.inventory_2_outlined,
                color: theme.colorScheme.primary,
                size: 28,
              ),
            ),
            onDestinationSelected: (i) {
              final target = NavSection.values[i];
              Navigator.of(context).pushNamed(_paths[target]!);
            },
            destinations: [
              NavigationRailDestination(
                icon: const Icon(Icons.space_dashboard_outlined),
                selectedIcon: const Icon(Icons.space_dashboard),
                label: Text(l.navDashboard),
              ),
              NavigationRailDestination(
                icon: const Icon(Icons.computer_outlined),
                selectedIcon: const Icon(Icons.computer),
                label: Text(l.navDevices),
              ),
              NavigationRailDestination(
                icon: const Icon(Icons.manage_search_outlined),
                selectedIcon: const Icon(Icons.manage_search),
                label: Text(l.navPackages),
              ),
              NavigationRailDestination(
                icon: const Icon(Icons.settings_outlined),
                selectedIcon: const Icon(Icons.settings),
                label: Text(l.navSettings),
              ),
            ],
          ),
          const VerticalDivider(width: 1),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  height: 52,
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Row(
                    children: [
                      Text(l.appTitle, style: theme.textTheme.titleMedium),
                      if (me.tenantName.isNotEmpty) ...[
                        const SizedBox(width: 12),
                        Text(
                          me.tenantName,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                      const Spacer(),
                      const _LanguageMenu(),
                      const SizedBox(width: 8),
                      PopupMenuButton<void>(
                        tooltip: me.email,
                        child: Chip(
                          avatar: const Icon(Icons.person_outline, size: 18),
                          label: Text('${me.email} · ${me.role.name}'),
                        ),
                        itemBuilder: (context) => [
                          PopupMenuItem(
                            onTap: state.logout,
                            child: Text(l.signOut),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(child: child),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LanguageMenu extends StatelessWidget {
  const _LanguageMenu();

  @override
  Widget build(BuildContext context) {
    final state = AdminScope.of(context);
    final l = context.l10n;
    return PopupMenuButton<String>(
      tooltip: l.language,
      icon: const Icon(Icons.translate),
      initialValue: state.locale?.languageCode ?? '',
      onSelected: (v) => state.locale = v.isEmpty ? null : Locale(v),
      itemBuilder: (context) => [
        PopupMenuItem(value: '', child: Text(l.languageSystem)),
        const PopupMenuItem(value: 'en', child: Text('English')),
        const PopupMenuItem(value: 'ja', child: Text('日本語')),
      ],
    );
  }
}
