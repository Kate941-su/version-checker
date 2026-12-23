import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:material_ui/material_ui.dart';
import 'package:web/web.dart' as web;

import 'src/api.dart';
import 'src/app.dart';

const _localeKey = 'vc_admin_locale';

void main() {
  // URL を /#/devices ではなく /devices の形にする（サーバーは知らないパスに index.html を返す）。
  usePathUrlStrategy();
  final saved = web.window.localStorage.getItem(_localeKey);
  final state = AdminState(
    AdminApi(),
    locale: saved == null || saved.isEmpty ? null : Locale(saved),
    saveLocale: (l) => l == null
        ? web.window.localStorage.removeItem(_localeKey)
        : web.window.localStorage.setItem(_localeKey, l.languageCode),
  )..check();
  runApp(AdminApp(state: state));
}
