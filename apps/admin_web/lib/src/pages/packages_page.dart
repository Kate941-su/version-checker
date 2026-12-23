import 'package:material_ui/material_ui.dart';
import 'package:version_checker_admin_server/admin_api.dart';

import '../app.dart';
import '../loader.dart';
import '../widgets.dart';

/// パッケージ検索。名前・版の範囲・状態・CVE / OSV の ID で探し、当てはまる端末を一覧にする。
class PackagesPage extends StatefulWidget {
  const PackagesPage({super.key, this.initial = const {}});

  /// URL の問い合わせ（name・exact・version・status・vuln）。ダッシュボードから来るとき。
  final Map<String, String> initial;

  @override
  State<PackagesPage> createState() => _PackagesPageState();
}

typedef _Query = ({
  String name,
  bool exact,
  String version,
  String status,
  String vuln,
});

class _PackagesPageState extends State<PackagesPage> {
  late final _name = TextEditingController(text: widget.initial['name'] ?? '');
  late final _version = TextEditingController(
    text: widget.initial['version'] ?? '',
  );
  late final _vuln = TextEditingController(text: widget.initial['vuln'] ?? '');
  late bool _exact = widget.initial['exact'] == 'true';
  late String _status = widget.initial['status'] ?? '';
  _Query? _query;
  int _page = 1;

  @override
  void initState() {
    super.initState();
    if (widget.initial.isNotEmpty) _search();
  }

  @override
  void dispose() {
    _name.dispose();
    _version.dispose();
    _vuln.dispose();
    super.dispose();
  }

  void _search() => setState(() {
    _query = (
      name: _name.text.trim(),
      exact: _exact,
      version: _version.text.trim(),
      status: _status,
      vuln: _vuln.text.trim(),
    );
    _page = 1;
  });

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final theme = Theme.of(context);
    final api = AdminScope.of(context).api;
    final statuses = {
      '': l.statusAny,
      'attention': l.filterAttention,
      'outdated': l.statusOutdated,
      'endOfLife': l.statusEol,
      'unknown': l.statusUnknown,
      'upToDate': l.statusUpToDate,
      'vulnerable': l.filterVuln,
    };
    InputDecoration deco(String label) => InputDecoration(
      isDense: true,
      labelText: label,
      border: const OutlineInputBorder(),
    );
    final q = _query;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 4),
          child: Text(l.navPackages, style: theme.textTheme.headlineSmall),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Text(
            l.searchHint,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 8),
          child: Wrap(
            spacing: 12,
            runSpacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 240,
                child: TextField(
                  controller: _name,
                  decoration: deco(l.searchName),
                  onSubmitted: (_) => _search(),
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Checkbox(
                    value: _exact,
                    onChanged: (v) => setState(() => _exact = v ?? false),
                  ),
                  Text(l.exactMatch),
                ],
              ),
              SizedBox(
                width: 220,
                child: TextField(
                  controller: _version,
                  decoration: deco(l.versionCondition),
                  style: monoStyle,
                  onSubmitted: (_) => _search(),
                ),
              ),
              DropdownButton<String>(
                value: _status,
                items: [
                  for (final e in statuses.entries)
                    DropdownMenuItem(value: e.key, child: Text(e.value)),
                ],
                onChanged: (v) => setState(() => _status = v ?? ''),
              ),
              SizedBox(
                width: 220,
                child: TextField(
                  controller: _vuln,
                  decoration: deco(l.vulnId),
                  style: monoStyle,
                  onSubmitted: (_) => _search(),
                ),
              ),
              FilledButton.icon(
                onPressed: _search,
                icon: const Icon(Icons.search),
                label: Text(l.search),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: q == null
              ? const SizedBox.shrink()
              : Loader<ResultPage<PackageHit>>(
                  key: ValueKey('$q|$_page'),
                  load: () => api.packages(
                    name: q.name,
                    exact: q.exact,
                    version: q.version,
                    status: q.status,
                    vuln: q.vuln,
                    page: _page,
                  ),
                  builder: (context, page, _) => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (page.truncated)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 24,
                            vertical: 8,
                          ),
                          color: theme.colorScheme.tertiaryContainer,
                          child: Text(l.truncated),
                        ),
                      const _HitHeader(),
                      const Divider(height: 1),
                      Expanded(
                        child: page.items.isEmpty
                            ? Center(child: Text(l.noResults))
                            : ListView.separated(
                                itemCount: page.items.length,
                                separatorBuilder: (_, _) =>
                                    const Divider(height: 1),
                                itemBuilder: (context, i) =>
                                    _HitRow(hit: page.items[i]),
                              ),
                      ),
                      Pager(
                        page: page.page,
                        pageCount: page.pageCount,
                        total: page.total,
                        onPage: (p) => setState(() => _page = p),
                      ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}

const _hostFlex = 4;
const _nameFlex = 4;
const _sourceFlex = 2;
const _versionFlex = 3;
const _statusWidth = 120.0;
const _vulnWidth = 130.0;

class _HitHeader extends StatelessWidget {
  const _HitHeader();

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final style = Theme.of(context).textTheme.labelMedium
        ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
      child: Row(
        children: [
          Expanded(
            flex: _hostFlex,
            child: Text(l.colHost, style: style),
          ),
          Expanded(
            flex: _nameFlex,
            child: Text(l.colName, style: style),
          ),
          Expanded(
            flex: _sourceFlex,
            child: Text(l.colSource, style: style),
          ),
          Expanded(
            flex: _versionFlex,
            child: Text(l.colInstalled, style: style),
          ),
          Expanded(
            flex: _versionFlex,
            child: Text(l.colLatest, style: style),
          ),
          SizedBox(
            width: _statusWidth,
            child: Text(l.colStatus, style: style),
          ),
          SizedBox(
            width: _vulnWidth,
            child: Text(l.colVulns, style: style),
          ),
        ],
      ),
    );
  }
}

class _HitRow extends StatelessWidget {
  const _HitRow({required this.hit});
  final PackageHit hit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final h = hit;
    final small = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return InkWell(
      onTap: () => Navigator.of(context).pushNamed('/devices/${h.deviceId}'),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
        child: Row(
          children: [
            Expanded(
              flex: _hostFlex,
              child: Row(
                children: [
                  Icon(
                    osIcon(h.os),
                    size: 16,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(h.hostname, overflow: TextOverflow.ellipsis),
                  ),
                ],
              ),
            ),
            Expanded(
              flex: _nameFlex,
              child: Text(h.name, overflow: TextOverflow.ellipsis),
            ),
            Expanded(
              flex: _sourceFlex,
              child: Text(
                context.catalog.sourceLabel(h.sourceId),
                style: small,
              ),
            ),
            Expanded(
              flex: _versionFlex,
              child: Text(
                h.installed,
                style: monoStyle,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Expanded(
              flex: _versionFlex,
              child: Text(
                h.latest ?? '—',
                style: monoStyle,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            SizedBox(
              width: _statusWidth,
              child: Align(
                alignment: Alignment.centerLeft,
                child: StatusBadge(status: h.status),
              ),
            ),
            SizedBox(
              width: _vulnWidth,
              child: Align(
                alignment: Alignment.centerLeft,
                child: VulnCountBadge(count: h.vulnCount, worst: h.maxSeverity),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
