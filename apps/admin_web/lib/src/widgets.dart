import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:version_checker_admin_server/admin_api.dart';

import '../l10n/app_localizations.dart';
import 'api.dart';

extension L10nContext on BuildContext {
  AppLocalizations get l10n => AppLocalizations.of(this);

  /// 送受信の [Message] とソースの名前を、今の言語で訳す表。
  MessageCatalog get catalog =>
      MessageCatalog.forLocale(Localizations.localeOf(this).languageCode);

  String get localeName => Localizations.localeOf(this).toLanguageTag();

  /// 失敗を今の言語の文にする。
  String errorText(Object e) => switch (e) {
    AdminApiException(:final message) => catalog.render(message),
    ProtocolFormatException(:final path, :final problem) => '$path: $problem',
    _ => '$e',
  };
}

String formatDateTime(BuildContext context, DateTime t) =>
    DateFormat.yMMMd(context.localeName).add_Hm().format(t.toLocal());

String formatDate(BuildContext context, DateTime t) =>
    DateFormat.yMMMd(context.localeName).format(t.toLocal());

/// 「3 時間前」など。
String relativeTime(BuildContext context, DateTime t, {DateTime? now}) {
  final l = context.l10n;
  final d = (now ?? DateTime.now()).difference(t);
  if (d.inMinutes < 1) return l.justNow;
  if (d.inHours < 1) return l.minutesAgo(d.inMinutes);
  if (d.inDays < 1) return l.hoursAgo(d.inHours);
  return l.daysAgo(d.inDays);
}

String statusLabel(BuildContext context, PackageStatus s) => switch (s) {
  PackageStatus.upToDate => context.l10n.statusUpToDate,
  PackageStatus.outdated => context.l10n.statusOutdated,
  PackageStatus.endOfLife => context.l10n.statusEol,
  PackageStatus.unknown => context.l10n.statusUnknown,
};

String severityLabel(BuildContext context, Severity s) =>
    s == Severity.unknown ? context.l10n.statusUnknown : s.label;

String osLabel(String os) => switch (os) {
  'macos' => 'macOS',
  'linux' => 'Linux',
  'windows' => 'Windows',
  _ => os,
};

IconData osIcon(String os) => switch (os) {
  'macos' => Icons.laptop_mac,
  'windows' => Icons.desktop_windows_outlined,
  _ => Icons.dns_outlined,
};

/// 状態の色（文字・背景）。GUI と同じ色を使う。
(Color, Color) statusColors(BuildContext context, PackageStatus status) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  final scheme = Theme.of(context).colorScheme;
  return switch (status) {
    PackageStatus.upToDate => (
      dark ? const Color(0xFF8FD19E) : const Color(0xFF1E6B34),
      dark ? const Color(0xFF173D22) : const Color(0xFFDDF3E3),
    ),
    PackageStatus.outdated => (
      dark ? const Color(0xFFFFC46B) : const Color(0xFF8A4B00),
      dark ? const Color(0xFF4A3305) : const Color(0xFFFFEBCC),
    ),
    PackageStatus.endOfLife => (
      dark ? const Color(0xFFFF9A93) : const Color(0xFF9C1C13),
      dark ? const Color(0xFF4D1512) : const Color(0xFFFDE0DD),
    ),
    PackageStatus.unknown => (
      scheme.onSurfaceVariant,
      scheme.surfaceContainerHighest,
    ),
  };
}

(Color, Color) severityColors(BuildContext context, Severity s) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  final scheme = Theme.of(context).colorScheme;
  return switch (s) {
    Severity.critical => (Colors.white, const Color(0xFF8E1B12)),
    Severity.high => (Colors.white, const Color(0xFFC4321F)),
    Severity.medium => (
      dark ? const Color(0xFFFFC46B) : const Color(0xFF8A4B00),
      dark ? const Color(0xFF4A3305) : const Color(0xFFFFEBCC),
    ),
    Severity.low || Severity.unknown => (
      scheme.onSurfaceVariant,
      scheme.surfaceContainerHighest,
    ),
  };
}

class Chip2 extends StatelessWidget {
  const Chip2({
    super.key,
    required this.text,
    required this.colors,
    this.icon,
    this.onTap,
    this.tooltip,
  });

  final String text;
  final (Color, Color) colors;
  final IconData? icon;
  final VoidCallback? onTap;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final (fg, bg) = colors;
    Widget w = Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: fg),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: fg,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
    if (onTap != null) {
      w = InkWell(
        borderRadius: BorderRadius.circular(4),
        onTap: onTap,
        child: w,
      );
    }
    return tooltip == null ? w : Tooltip(message: tooltip, child: w);
  }
}

class StatusBadge extends StatelessWidget {
  const StatusBadge({super.key, required this.status});
  final PackageStatus status;

  @override
  Widget build(BuildContext context) => Chip2(
    text: statusLabel(context, status),
    colors: statusColors(context, status),
  );
}

/// 脆弱性の件数と一番重い重大度。
class VulnCountBadge extends StatelessWidget {
  const VulnCountBadge({
    super.key,
    required this.count,
    required this.worst,
    this.onTap,
  });

  final int count;
  final Severity? worst;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    if (count == 0) return const SizedBox.shrink();
    final s = worst ?? Severity.unknown;
    return Chip2(
      text: '$count · ${severityLabel(context, s)}',
      icon: Icons.shield_outlined,
      colors: severityColors(context, s),
      onTap: onTap,
    );
  }
}

/// 脆弱性の一覧（GUI と同じ形）。
Future<void> showVulnDialog(BuildContext context, PackageInfo p) => showDialog(
  context: context,
  builder: (context) {
    final theme = Theme.of(context);
    final l = context.l10n;
    final small = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return AlertDialog(
      title: Text(l.vulnDialogTitle(p.name, p.installed, p.vulns.length)),
      content: SizedBox(
        width: 640,
        height: 440,
        child: ListView.separated(
          itemCount: p.vulns.length,
          separatorBuilder: (_, _) => const Divider(height: 16),
          itemBuilder: (context, i) {
            final v = p.vulns[i];
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Chip2(
                      text: severityLabel(context, v.severity),
                      colors: severityColors(context, v.severity),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: SelectableText(
                        v.id,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    Text(
                      v.fixed == null ? l.notFixed : l.fixedIn(v.fixed!),
                      style: small,
                    ),
                  ],
                ),
                if (v.summary != null) ...[
                  const SizedBox(height: 4),
                  SelectableText(v.summary!),
                ],
                const SizedBox(height: 2),
                SelectableText(
                  [
                    if (v.aliases.isNotEmpty) v.aliases.join(', '),
                    v.url,
                  ].join(' · '),
                  style: small,
                ),
              ],
            );
          },
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l.close),
        ),
      ],
    );
  },
);

/// 読み込みの失敗とやり直しのボタン。
class ErrorView extends StatelessWidget {
  const ErrorView({super.key, required this.error, required this.onRetry});

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline, color: scheme.error, size: 32),
            const SizedBox(height: 12),
            SelectableText(
              context.l10n.loadFailed(context.errorText(error)),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            OutlinedButton(onPressed: onRetry, child: Text(context.l10n.retry)),
          ],
        ),
      ),
    );
  }
}

/// ページ送り。
class Pager extends StatelessWidget {
  const Pager({
    super.key,
    required this.page,
    required this.pageCount,
    required this.total,
    required this.onPage,
  });

  final int page;
  final int pageCount;
  final int total;
  final ValueChanged<int> onPage;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l = context.l10n;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 4),
      color: theme.colorScheme.surfaceContainerLow,
      child: Row(
        children: [
          Text(
            l.pageOf(page, pageCount, total),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const Spacer(),
          TextButton.icon(
            onPressed: page > 1 ? () => onPage(page - 1) : null,
            icon: const Icon(Icons.chevron_left),
            label: Text(l.previous),
          ),
          TextButton.icon(
            onPressed: page < pageCount ? () => onPage(page + 1) : null,
            icon: const Icon(Icons.chevron_right),
            label: Text(l.next),
            iconAlignment: IconAlignment.end,
          ),
        ],
      ),
    );
  }
}

/// 見出しの付いた枠。
class Section extends StatelessWidget {
  const Section({
    super.key,
    required this.title,
    required this.child,
    this.trailing,
    this.subtitle,
  });

  final String title;
  final String? subtitle;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: theme.colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(title, style: theme.textTheme.titleMedium),
                ),
                ?trailing,
              ],
            ),
            if (subtitle != null) ...[
              const SizedBox(height: 4),
              Text(
                subtitle!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            const SizedBox(height: 12),
            child,
          ],
        ),
      ),
    );
  }
}

void copyText(BuildContext context, String text) {
  Clipboard.setData(ClipboardData(text: text));
  ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(context.l10n.copied)));
}

/// 版の文字。桁をそろえる（等幅のフォントは同梱していないので、数字だけ等幅にする）。
const monoStyle = TextStyle(
  fontSize: 13,
  fontFeatures: [FontFeature.tabularFigures()],
);
