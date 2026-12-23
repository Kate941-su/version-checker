import 'package:material_ui/material_ui.dart';
import 'package:version_checker_admin_server/admin_api.dart';

import '../app.dart';
import '../loader.dart';
import '../widgets.dart';

class DashboardPage extends StatelessWidget {
  const DashboardPage({super.key});

  @override
  Widget build(BuildContext context) {
    final api = AdminScope.of(context).api;
    return Loader<Dashboard>(
      load: api.dashboard,
      builder: (context, d, reload) => _DashboardView(d: d, reload: reload),
    );
  }
}

class _DashboardView extends StatelessWidget {
  const _DashboardView({required this.d, required this.reload});

  final Dashboard d;
  final VoidCallback reload;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final theme = Theme.of(context);
    void open(String path) => Navigator.of(context).pushNamed(path);

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Row(
          children: [
            Text(l.navDashboard, style: theme.textTheme.headlineSmall),
            const Spacer(),
            IconButton(
              tooltip: l.refresh,
              onPressed: reload,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (d.devices == 0) ...[
          Section(
            title: l.noData,
            trailing: FilledButton.tonal(
              onPressed: () => open('/settings'),
              child: Text(l.navSettings),
            ),
            child: Text(l.noDevicesYet),
          ),
          const SizedBox(height: 16),
        ],
        Wrap(
          spacing: 16,
          runSpacing: 16,
          children: [
            _NumberCard(
              label: l.cardDevices,
              value: d.devices,
              icon: Icons.computer_outlined,
              onTap: () => open('/devices'),
            ),
            _NumberCard(
              label: l.cardReported24h,
              value: d.reported24h,
              icon: Icons.schedule,
              onTap: () => open('/devices'),
            ),
            _NumberCard(
              label: l.cardStale,
              value: d.stale,
              icon: Icons.portable_wifi_off,
              hint: [
                l.cardStaleHint(d.staleAfterHours),
                if (d.neverReported > 0) l.cardNeverReported(d.neverReported),
              ].join(' · '),
              warn: d.stale > 0,
              onTap: () => open('/devices?filter=stale'),
            ),
            _NumberCard(
              label: l.cardWithOutdated,
              value: d.withOutdated,
              icon: Icons.upgrade,
              colors: statusColors(context, PackageStatus.outdated),
              onTap: () => open('/devices?filter=outdated'),
            ),
            _NumberCard(
              label: l.cardWithEol,
              value: d.withEol,
              icon: Icons.event_busy_outlined,
              colors: d.withEol > 0
                  ? statusColors(context, PackageStatus.endOfLife)
                  : null,
              onTap: () => open('/devices?filter=eol'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Section(
          title: l.vulnDevicesTitle,
          child: Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              for (final s in [
                Severity.critical,
                Severity.high,
                Severity.medium,
                Severity.low,
              ])
                _SeverityCount(
                  severity: s,
                  count: d.withVulns[s.name] ?? 0,
                  onTap: () => open('/devices?filter=vuln'),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        LayoutBuilder(
          builder: (context, c) {
            final wide = c.maxWidth > 900;
            final top = Section(
              title: l.topOutdatedTitle,
              child: d.topOutdated.isEmpty
                  ? Text(l.noData)
                  : Column(
                      children: [
                        for (final p in d.topOutdated)
                          _BarRow(
                            label: p.name,
                            sublabel: context.catalog.sourceLabel(p.sourceId),
                            value: p.devices,
                            max: d.devices,
                            text: l.devicesCount(p.devices),
                            onTap: () => open(
                              Uri(
                                path: '/packages',
                                queryParameters: {
                                  'name': p.name,
                                  'exact': 'true',
                                  'status': 'outdated',
                                },
                              ).toString(),
                            ),
                          ),
                      ],
                    ),
            );
            final side = Column(
              children: [
                Section(
                  title: l.osTitle,
                  child: _Breakdown(
                    counts: {
                      for (final e in d.os.entries) osLabel(e.key): e.value,
                    },
                    total: d.devices,
                  ),
                ),
                const SizedBox(height: 16),
                Section(
                  title: l.agentTitle,
                  child: _Breakdown(
                    counts: {
                      for (final e in d.agentVersions.entries)
                        e.key.isEmpty ? '—' : e.key: e.value,
                    },
                    total: d.devices,
                  ),
                ),
              ],
            );
            if (!wide) {
              return Column(children: [top, const SizedBox(height: 16), side]);
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 3, child: top),
                const SizedBox(width: 16),
                Expanded(flex: 2, child: side),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _NumberCard extends StatelessWidget {
  const _NumberCard({
    required this.label,
    required this.value,
    required this.icon,
    this.hint,
    this.onTap,
    this.colors,
    this.warn = false,
  });

  final String label;
  final int value;
  final IconData icon;
  final String? hint;
  final VoidCallback? onTap;
  final (Color, Color)? colors;
  final bool warn;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final (fg, bg) =
        colors ??
        (warn
            ? (scheme.onErrorContainer, scheme.errorContainer)
            : (scheme.onSurface, scheme.surfaceContainerLow));
    return SizedBox(
      width: 220,
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(icon, size: 18, color: fg),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        label,
                        style: theme.textTheme.labelLarge?.copyWith(color: fg),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  '$value',
                  style: theme.textTheme.headlineMedium?.copyWith(
                    color: fg,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (hint != null)
                  Text(
                    hint!,
                    style: theme.textTheme.bodySmall?.copyWith(color: fg),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SeverityCount extends StatelessWidget {
  const _SeverityCount({
    required this.severity,
    required this.count,
    required this.onTap,
  });

  final Severity severity;
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (fg, bg) = count == 0
        ? (
            theme.colorScheme.onSurfaceVariant,
            theme.colorScheme.surfaceContainerHighest,
          )
        : severityColors(context, severity);
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: count == 0 ? null : onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.shield_outlined, size: 16, color: fg),
              const SizedBox(width: 6),
              Text(
                severity.label,
                style: TextStyle(color: fg, fontWeight: FontWeight.w700),
              ),
              const SizedBox(width: 12),
              Text(
                context.l10n.devicesCount(count),
                style: TextStyle(color: fg),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BarRow extends StatelessWidget {
  const _BarRow({
    required this.label,
    required this.value,
    required this.max,
    required this.text,
    this.sublabel,
    this.onTap,
  });

  final String label;
  final String? sublabel;
  final int value;
  final int max;
  final String text;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
        child: Row(
          children: [
            SizedBox(
              width: 220,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, overflow: TextOverflow.ellipsis),
                  if (sublabel != null)
                    Text(
                      sublabel!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: LinearProgressIndicator(
                  value: max == 0 ? 0 : value / max,
                  minHeight: 8,
                  color: statusColors(context, PackageStatus.outdated).$1,
                  backgroundColor: theme.colorScheme.surfaceContainerHighest,
                ),
              ),
            ),
            const SizedBox(width: 12),
            SizedBox(width: 80, child: Text(text, textAlign: TextAlign.end)),
          ],
        ),
      ),
    );
  }
}

class _Breakdown extends StatelessWidget {
  const _Breakdown({required this.counts, required this.total});

  final Map<String, int> counts;
  final int total;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (counts.isEmpty) return Text(context.l10n.noData);
    return Column(
      children: [
        for (final e in counts.entries)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                SizedBox(width: 120, child: Text(e.key)),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: LinearProgressIndicator(
                      value: total == 0 ? 0 : e.value / total,
                      minHeight: 8,
                      backgroundColor:
                          theme.colorScheme.surfaceContainerHighest,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                SizedBox(
                  width: 60,
                  child: Text('${e.value}', textAlign: TextAlign.end),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
