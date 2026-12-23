import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:version_checker_admin_server/admin_api.dart';

import '../app.dart';
import '../loader.dart';
import '../widgets.dart';

/// 端末の一覧。絞り込み・並べ替え・ページ送りはサーバーで行う。
class DevicesPage extends StatefulWidget {
  const DevicesPage({super.key, this.initialFilter});
  final DeviceFilter? initialFilter;

  @override
  State<DevicesPage> createState() => _DevicesPageState();
}

class _DevicesPageState extends State<DevicesPage> {
  final _search = TextEditingController();
  Timer? _debounce;
  String _query = '';
  String? _os;
  late DeviceFilter _filter = widget.initialFilter ?? DeviceFilter.all;
  DeviceSort _sort = DeviceSort.hostname;
  bool _desc = false;
  int _page = 1;

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _set(VoidCallback f) => setState(() {
    f();
    _page = 1;
  });

  void _sortBy(DeviceSort s) => setState(() {
    if (_sort == s) {
      _desc = !_desc;
    } else {
      _sort = s;
      // 数の列は多い順から見たいことが多い。
      _desc = s != DeviceSort.hostname && s != DeviceSort.os;
    }
    _page = 1;
  });

  String _filterLabel(DeviceFilter f) {
    final l = context.l10n;
    return switch (f) {
      DeviceFilter.all => l.filterAll,
      DeviceFilter.attention => l.filterAttention,
      DeviceFilter.outdated => l.filterOutdated,
      DeviceFilter.eol => l.filterEol,
      DeviceFilter.vuln => l.filterVuln,
      DeviceFilter.stale => l.filterStale,
      DeviceFilter.failed => l.filterFailed,
    };
  }

  @override
  Widget build(BuildContext context) {
    final api = AdminScope.of(context).api;
    final l = context.l10n;
    final theme = Theme.of(context);
    final key = [_query, _os, _filter, _sort, _desc, _page].join('|');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 8),
          child: Row(
            children: [
              Text(l.navDevices, style: theme.textTheme.headlineSmall),
              const SizedBox(width: 24),
              SizedBox(
                width: 280,
                child: TextField(
                  controller: _search,
                  decoration: InputDecoration(
                    isDense: true,
                    prefixIcon: const Icon(Icons.search),
                    hintText: l.searchHostname,
                    border: const OutlineInputBorder(),
                  ),
                  onChanged: (v) {
                    _debounce?.cancel();
                    _debounce = Timer(
                      const Duration(milliseconds: 300),
                      () => _set(() => _query = v.trim()),
                    );
                  },
                ),
              ),
              const SizedBox(width: 12),
              DropdownButton<String?>(
                value: _os,
                hint: Text(l.allOs),
                items: [
                  DropdownMenuItem(value: null, child: Text(l.allOs)),
                  for (final os in HostOs.values)
                    DropdownMenuItem(
                      value: os.name,
                      child: Text(osLabel(os.name)),
                    ),
                ],
                onChanged: (v) => _set(() => _os = v),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final f in DeviceFilter.values)
                FilterChip(
                  label: Text(_filterLabel(f)),
                  selected: _filter == f,
                  showCheckmark: false,
                  onSelected: (_) => _set(() => _filter = f),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: Loader<ResultPage<DeviceSummary>>(
            key: ValueKey(key),
            load: () => api.devices(
              query: _query,
              os: _os,
              filter: _filter,
              sort: _sort,
              descending: _desc,
              page: _page,
            ),
            builder: (context, page, reload) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Header(sort: _sort, desc: _desc, onSort: _sortBy),
                const Divider(height: 1),
                Expanded(
                  child: page.items.isEmpty
                      ? Center(child: Text(l.noResults))
                      : ListView.separated(
                          itemCount: page.items.length,
                          separatorBuilder: (_, _) => const Divider(height: 1),
                          itemBuilder: (context, i) =>
                              _DeviceRow(d: page.items[i]),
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

const _hostFlex = 5;
const _osFlex = 3;
const _lastFlex = 3;
const _agentFlex = 2;
const _numWidth = 96.0;
const _vulnWidth = 130.0;

class _Header extends StatelessWidget {
  const _Header({required this.sort, required this.desc, required this.onSort});

  final DeviceSort sort;
  final bool desc;
  final ValueChanged<DeviceSort> onSort;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    Widget col(String label, DeviceSort s, {bool end = false}) {
      final theme = Theme.of(context);
      final active = sort == s;
      return InkWell(
        onTap: () => onSort(s),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(
            mainAxisAlignment: end
                ? MainAxisAlignment.end
                : MainAxisAlignment.start,
            children: [
              Flexible(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: active
                        ? theme.colorScheme.primary
                        : theme.colorScheme.onSurfaceVariant,
                    fontWeight: active ? FontWeight.w700 : null,
                  ),
                ),
              ),
              if (active)
                Icon(
                  desc ? Icons.arrow_downward : Icons.arrow_upward,
                  size: 14,
                  color: theme.colorScheme.primary,
                ),
            ],
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Row(
        children: [
          Expanded(flex: _hostFlex, child: col(l.colHost, DeviceSort.hostname)),
          Expanded(flex: _osFlex, child: col(l.colOs, DeviceSort.os)),
          Expanded(
            flex: _lastFlex,
            child: col(l.colLastReport, DeviceSort.lastReport),
          ),
          Expanded(flex: _agentFlex, child: col(l.colAgent, DeviceSort.agent)),
          SizedBox(
            width: _numWidth,
            child: col(l.colPackages, DeviceSort.packages, end: true),
          ),
          SizedBox(
            width: _numWidth,
            child: col(l.colOutdated, DeviceSort.outdated, end: true),
          ),
          SizedBox(
            width: _numWidth,
            child: col(l.colEol, DeviceSort.eol, end: true),
          ),
          const SizedBox(width: 16),
          SizedBox(width: _vulnWidth, child: col(l.colVulns, DeviceSort.vulns)),
        ],
      ),
    );
  }
}

Severity? worstOf(DeviceSummary d) => d.vulnCritical > 0
    ? Severity.critical
    : d.vulnHigh > 0
    ? Severity.high
    : d.vulnMedium > 0
    ? Severity.medium
    : d.vulnLow > 0
    ? Severity.low
    : d.vulns > 0
    ? Severity.unknown
    : null;

class _DeviceRow extends StatelessWidget {
  const _DeviceRow({required this.d});
  final DeviceSummary d;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l = context.l10n;
    final small = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    Widget num(int n, [(Color, Color)? colors]) => SizedBox(
      width: _numWidth,
      child: Align(
        alignment: Alignment.centerRight,
        child: n > 0 && colors != null
            ? Chip2(text: '$n', colors: colors)
            : Text('$n', style: n == 0 ? small : null),
      ),
    );
    return InkWell(
      onTap: () => Navigator.of(context).pushNamed('/devices/${d.id}'),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
        child: Row(
          children: [
            Expanded(
              flex: _hostFlex,
              child: Row(
                children: [
                  Icon(
                    osIcon(d.os),
                    size: 18,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      d.hostname,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  if (d.failedSources > 0)
                    Tooltip(
                      message: l.filterFailed,
                      child: Icon(
                        Icons.error_outline,
                        size: 16,
                        color: theme.colorScheme.error,
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              flex: _osFlex,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(osLabel(d.os)),
                  if (d.osVersion.isNotEmpty)
                    Text(
                      d.osVersion,
                      style: small,
                      overflow: TextOverflow.ellipsis,
                    ),
                ],
              ),
            ),
            Expanded(
              flex: _lastFlex,
              child: d.lastReportAt == null
                  ? Chip2(
                      text: l.never,
                      colors: (
                        theme.colorScheme.onErrorContainer,
                        theme.colorScheme.errorContainer,
                      ),
                    )
                  : Align(
                      alignment: Alignment.centerLeft,
                      child: Tooltip(
                        message: formatDateTime(context, d.lastReportAt!),
                        child: d.stale
                            ? Chip2(
                                text: relativeTime(context, d.lastReportAt!),
                                icon: Icons.portable_wifi_off,
                                colors: (
                                  theme.colorScheme.onErrorContainer,
                                  theme.colorScheme.errorContainer,
                                ),
                              )
                            : Text(relativeTime(context, d.lastReportAt!)),
                      ),
                    ),
            ),
            Expanded(
              flex: _agentFlex,
              child: Align(
                alignment: Alignment.centerLeft,
                child: d.agentOutdated
                    ? Chip2(
                        text: d.agentVersion,
                        icon: Icons.history,
                        tooltip: l.agentOutdatedTip,
                        colors: statusColors(context, PackageStatus.outdated),
                      )
                    : Text(d.agentVersion, style: monoStyle),
              ),
            ),
            num(d.packageCount),
            num(d.outdated, statusColors(context, PackageStatus.outdated)),
            num(d.eol, statusColors(context, PackageStatus.endOfLife)),
            const SizedBox(width: 16),
            SizedBox(
              width: _vulnWidth,
              child: Align(
                alignment: Alignment.centerLeft,
                child: VulnCountBadge(count: d.vulns, worst: worstOf(d)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
