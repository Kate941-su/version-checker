import 'package:material_ui/material_ui.dart';
import 'package:version_checker_admin_server/admin_api.dart';

import '../app.dart';
import '../loader.dart';
import '../widgets.dart';
import 'devices_page.dart' show worstOf;

/// 端末の詳細。今の GUI と同じ、ソースごとの表。
class DevicePage extends StatelessWidget {
  const DevicePage({super.key, required this.deviceId});
  final String deviceId;

  @override
  Widget build(BuildContext context) {
    final api = AdminScope.of(context).api;
    return Loader<DeviceDetail>(
      load: () => api.device(deviceId),
      builder: (context, d, reload) => _DeviceView(detail: d, reload: reload),
    );
  }
}

enum _Show { all, attention, vuln }

class _DeviceView extends StatefulWidget {
  const _DeviceView({required this.detail, required this.reload});
  final DeviceDetail detail;
  final VoidCallback reload;

  @override
  State<_DeviceView> createState() => _DeviceViewState();
}

class _DeviceViewState extends State<_DeviceView> {
  String? _source;
  _Show _show = _Show.all;

  Future<void> _delete() async {
    final l = context.l10n;
    final d = widget.detail.device;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l.deleteDevice),
        content: Text(l.deleteDeviceConfirm(d.hostname)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: Text(l.delete),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await AdminScope.of(context).api.deleteDevice(d.id);
      if (mounted) Navigator.of(context).pushReplacementNamed('/devices');
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(context.errorText(e))));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final theme = Theme.of(context);
    final state = AdminScope.of(context);
    final d = widget.detail.device;
    final report = widget.detail.report;
    final small = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );

    final header = Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 24, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconButton(
            tooltip: l.navDevices,
            onPressed: () => Navigator.of(context).canPop()
                ? Navigator.of(context).pop()
                : Navigator.of(context).pushReplacementNamed('/devices'),
            icon: const Icon(Icons.arrow_back),
          ),
          const SizedBox(width: 8),
          Icon(
            osIcon(d.os),
            size: 32,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SelectableText(
                  d.hostname,
                  style: theme.textTheme.headlineSmall,
                ),
                Text(l.osVersionLine(osLabel(d.os), d.osVersion), style: small),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 12,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (d.lastReportAt == null)
                      Chip2(
                        text: l.never,
                        colors: (
                          theme.colorScheme.onErrorContainer,
                          theme.colorScheme.errorContainer,
                        ),
                      )
                    else
                      Chip2(
                        text: l.deviceLastReport(
                          '${relativeTime(context, d.lastReportAt!)} (${formatDateTime(context, d.lastReportAt!)})',
                        ),
                        icon: d.stale
                            ? Icons.portable_wifi_off
                            : Icons.schedule,
                        colors: d.stale
                            ? (
                                theme.colorScheme.onErrorContainer,
                                theme.colorScheme.errorContainer,
                              )
                            : (
                                theme.colorScheme.onSurfaceVariant,
                                theme.colorScheme.surfaceContainerHighest,
                              ),
                      ),
                    Chip2(
                      text: l.deviceAgent(d.agentVersion),
                      icon: d.agentOutdated ? Icons.history : null,
                      tooltip: d.agentOutdated ? l.agentOutdatedTip : null,
                      colors: d.agentOutdated
                          ? statusColors(context, PackageStatus.outdated)
                          : (
                              theme.colorScheme.onSurfaceVariant,
                              theme.colorScheme.surfaceContainerHighest,
                            ),
                    ),
                    Text(
                      l.deviceEnrolled(formatDate(context, d.enrolledAt)),
                      style: small,
                    ),
                    SelectableText(d.id, style: small),
                  ],
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: l.refresh,
            onPressed: widget.reload,
            icon: const Icon(Icons.refresh),
          ),
          if (state.can(Role.admin))
            TextButton.icon(
              onPressed: _delete,
              icon: Icon(Icons.delete_outline, color: theme.colorScheme.error),
              label: Text(
                l.deleteDevice,
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ),
        ],
      ),
    );

    if (report == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          const Divider(height: 1),
          Expanded(child: Center(child: Text(l.noReportYet))),
        ],
      );
    }

    final cat = context.catalog;
    final sources = report.sources;
    final rows = [
      for (final s in sources)
        if (_source == null || s.source.id == _source)
          for (final p in s.packages)
            if (switch (_show) {
              _Show.all => true,
              _Show.attention => p.needsAttention,
              _Show.vuln => p.vulnerable,
            })
              (s, p),
    ];
    final failed = sources.where((s) => !s.ok || s.vulnError != null).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
          child: Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ChoiceChip(
                label: Text('${l.allSources} (${report.packages.length})'),
                selected: _source == null,
                onSelected: (_) => setState(() => _source = null),
              ),
              for (final s in sources)
                ChoiceChip(
                  avatar: s.ok
                      ? null
                      : Icon(
                          Icons.error_outline,
                          size: 16,
                          color: theme.colorScheme.error,
                        ),
                  label: Text(
                    '${cat.sourceLabel(s.source.id, fallback: s.source.label)} (${s.packages.length})',
                  ),
                  selected: _source == s.source.id,
                  onSelected: (_) => setState(() => _source = s.source.id),
                ),
              const SizedBox(width: 16),
              SegmentedButton<_Show>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(value: _Show.all, label: Text(l.filterAll)),
                  ButtonSegment(
                    value: _Show.attention,
                    label: Text(l.filterAttention),
                  ),
                  ButtonSegment(value: _Show.vuln, label: Text(l.filterVuln)),
                ],
                selected: {_show},
                onSelectionChanged: (v) => setState(() => _show = v.first),
              ),
              const SizedBox(width: 8),
              VulnCountBadge(count: d.vulns, worst: worstOf(d)),
            ],
          ),
        ),
        for (final s in failed)
          if (_source == null || _source == s.source.id)
            Container(
              margin: const EdgeInsets.fromLTRB(24, 0, 24, 6),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: theme.colorScheme.errorContainer,
                borderRadius: BorderRadius.circular(8),
              ),
              child: SelectableText(
                [
                  if (s.error != null)
                    '${cat.sourceLabel(s.source.id)}: ${cat.render(s.error!)}',
                  if (s.vulnError != null)
                    '${cat.sourceLabel(s.source.id)}: ${cat.render(s.vulnError!)}',
                ].join('\n'),
                style: TextStyle(
                  color: theme.colorScheme.onErrorContainer,
                  fontSize: 12,
                ),
              ),
            ),
        const _PackageHeader(),
        const Divider(height: 1),
        Expanded(
          child: rows.isEmpty
              ? Center(child: Text(l.noResults))
              : ListView.builder(
                  itemCount: rows.length,
                  itemBuilder: (context, i) =>
                      _PackageRow(source: rows[i].$1, package: rows[i].$2),
                ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 6),
          color: theme.colorScheme.surfaceContainerLow,
          child: Text(
            '${l.packageCount(rows.length)} · ${l.checkedAt(formatDateTime(context, report.checkedAt))}',
            style: small,
          ),
        ),
      ],
    );
  }
}

const _nameFlex = 5;
const _sourceFlex = 2;
const _versionFlex = 3;
const _statusWidth = 120.0;
const _vulnWidth = 130.0;
const _actionWidth = 40.0;

class _PackageHeader extends StatelessWidget {
  const _PackageHeader();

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
          const SizedBox(width: _actionWidth),
        ],
      ),
    );
  }
}

class _PackageRow extends StatelessWidget {
  const _PackageRow({required this.source, required this.package});
  final SourceReport source;
  final PackageInfo package;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final p = package;
    final cat = context.catalog;
    final small = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final sub = [
      if (p.id != null && p.id != p.name) p.id!,
      if (p.notes.isNotEmpty) cat.renderAll(p.notes),
    ].join(' · ');
    final upgrade = p.status == PackageStatus.outdated
        ? p.upgradeCommand
        : null;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 6),
      child: Row(
        children: [
          Expanded(
            flex: _nameFlex,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SelectableText(p.name, maxLines: 1),
                if (sub.isNotEmpty)
                  Text(sub, style: small, overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
          Expanded(
            flex: _sourceFlex,
            child: Text(
              cat.sourceLabel(source.source.id, fallback: source.source.label),
              style: small,
            ),
          ),
          Expanded(
            flex: _versionFlex,
            child: Text(
              p.installed,
              style: monoStyle,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Expanded(
            flex: _versionFlex,
            child: Text(
              p.latest ?? '—',
              style: monoStyle.copyWith(
                fontWeight: p.status == PackageStatus.outdated
                    ? FontWeight.w600
                    : null,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          SizedBox(
            width: _statusWidth,
            child: Align(
              alignment: Alignment.centerLeft,
              child: StatusBadge(status: p.status),
            ),
          ),
          SizedBox(
            width: _vulnWidth,
            child: Align(
              alignment: Alignment.centerLeft,
              child: p.vulnerable
                  ? VulnCountBadge(
                      count: p.vulns.length,
                      worst: p.worstSeverity,
                      onTap: () => showVulnDialog(context, p),
                    )
                  : null,
            ),
          ),
          SizedBox(
            width: _actionWidth,
            child: upgrade == null
                ? null
                : IconButton(
                    tooltip: context.l10n.copyUpgrade(upgrade),
                    iconSize: 18,
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(
                      width: 28,
                      height: 28,
                    ),
                    icon: const Icon(Icons.terminal),
                    onPressed: () => copyText(context, upgrade),
                  ),
          ),
        ],
      ),
    );
  }
}
