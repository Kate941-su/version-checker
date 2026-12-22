import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'package:version_checker_core/version_checker_core.dart';

import '../app_state.dart';
import 'connection_dialog.dart';

class HomePage extends StatelessWidget {
  const HomePage({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) => Scaffold(
        body: Row(
          children: [
            _Sidebar(state: state),
            const VerticalDivider(width: 1),
            Expanded(child: _Main(state: state)),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- 左の一覧

class _Sidebar extends StatelessWidget {
  const _Sidebar({required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      width: 260,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 16),
            child: Text('Version Checker', style: theme.textTheme.titleLarge),
          ),
          _ConnectionCard(state: state),
          const SizedBox(height: 8),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              children: [
                _SourceTile(
                  title: 'すべて',
                  subtitle: _countsText(
                    state.total(PackageStatus.outdated) +
                        state.total(PackageStatus.endOfLife),
                    state.total(null),
                  ),
                  selected: state.selectedSourceId == null,
                  loading: state.isLoading,
                  onTap: () => state.select(null),
                ),
                const Divider(),
                for (final s in state.sources)
                  _SourceTile(
                    title: s.source.label,
                    subtitle: switch (s.state) {
                      LoadState.waiting => '待機中',
                      LoadState.loading => '調べています…',
                      LoadState.failed => '失敗しました',
                      LoadState.done => _countsText(
                        s.count(PackageStatus.outdated) +
                            s.count(PackageStatus.endOfLife),
                        s.packages.length,
                      ),
                    },
                    selected: state.selectedSourceId == s.source.id,
                    loading: s.state == LoadState.loading,
                    failed: s.state == LoadState.failed,
                    onTap: () => state.select(s.source.id),
                  ),
              ],
            ),
          ),
          if (state.unavailable.isNotEmpty)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                '${state.isRemote ? 'このホスト' : 'この PC '}に無いもの: '
                '${state.unavailable.map((s) => s.label).join('、')}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
        ],
      ),
    );
  }

  static String _countsText(int attention, int total) =>
      attention > 0 ? '要対応 $attention / 全 $total' : '全 $total';
}

/// 接続先（この PC / サーバー）と、切り替えのボタン。
class _ConnectionCard extends StatelessWidget {
  const _ConnectionCard({required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = state.connection;
    final title = switch (c) {
      LocalConnection() => 'この PC',
      RemoteConnection(:final url) => url.toString(),
    };
    final host = state.host;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Material(
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => _change(context),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
            child: Row(
              children: [
                Icon(
                  state.isRemote ? Icons.dns_outlined : Icons.computer,
                  size: 20,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium,
                      ),
                      Text(
                        host == null
                            ? (state.connectError != null ? '接続できません' : '接続中…')
                            : '${host.hostname}（${host.os.name}）',
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.swap_horiz, size: 18),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _change(BuildContext context) async {
    final next = await showConnectionDialog(context, state.connection);
    if (next != null) await state.setConnection(next);
  }
}

class _SourceTile extends StatelessWidget {
  const _SourceTile({
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
    this.loading = false,
    this.failed = false,
  });

  final String title;
  final String subtitle;
  final bool selected;
  final bool loading;
  final bool failed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      dense: true,
      selected: selected,
      selectedTileColor: scheme.secondaryContainer,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      title: Text(title),
      subtitle: Text(subtitle),
      trailing: loading
          ? const SizedBox.square(
              dimension: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : failed
          ? Icon(Icons.error_outline, color: scheme.error, size: 18)
          : null,
      onTap: onTap,
    );
  }
}

// ---------------------------------------------------------------- 右の表

class _Main extends StatelessWidget {
  const _Main({required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (state.connectError != null) {
      return _ConnectError(state: state);
    }
    final selected = state.selected;
    final rows = state.rows;
    final showSource = selected == null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      selected?.source.label ?? 'すべて',
                      style: theme.textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      selected?.source.description ??
                          _lastCheckedText(state.oldestCheck),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: '表をコピー（タブ区切り）',
                icon: const Icon(Icons.copy_all_outlined),
                onPressed: rows.isEmpty
                    ? null
                    : () => _copyTable(context, rows),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: state.isLoading
                    ? null
                    : () => selected == null
                          ? state.refreshAll()
                          : state.refresh(selected),
                icon: const Icon(Icons.refresh),
                label: Text(selected == null ? 'すべて調べ直す' : '調べ直す'),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
          child: Wrap(
            spacing: 16,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 280,
                child: TextField(
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    hintText: '名前で探す',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  onChanged: state.setQuery,
                ),
              ),
              SegmentedButton<StatusFilter>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: StatusFilter.all, label: Text('すべて')),
                  ButtonSegment(
                    value: StatusFilter.needsAttention,
                    label: Text('要対応'),
                  ),
                  ButtonSegment(
                    value: StatusFilter.outdated,
                    label: Text('更新あり'),
                  ),
                  ButtonSegment(
                    value: StatusFilter.endOfLife,
                    label: Text('サポート終了'),
                  ),
                  ButtonSegment(value: StatusFilter.unknown, label: Text('不明')),
                ],
                selected: {state.filter},
                onSelectionChanged: (s) => state.setFilter(s.first),
              ),
            ],
          ),
        ),
        if (selected?.state == LoadState.failed)
          _ErrorBox(message: selected!.error ?? ''),
        if (selected == null)
          for (final s in state.sources.where(
            (s) => s.state == LoadState.failed,
          ))
            _ErrorBox(message: '${s.source.label}: ${s.error}'),
        const SizedBox(height: 8),
        _HeaderRow(showSource: showSource),
        const Divider(height: 1),
        Expanded(
          child: rows.isEmpty
              ? Center(
                  child: Text(
                    state.isLoading ? '調べています…' : '該当するものはありません',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                )
              : ListView.separated(
                  itemCount: rows.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, i) =>
                      _PackageRowView(row: rows[i], showSource: showSource),
                ),
        ),
        _Footer(count: rows.length),
      ],
    );
  }

  static String _lastCheckedText(DateTime? t) {
    if (t == null) return 'パッケージマネージャーとツールを調べています';
    String two(int n) => n.toString().padLeft(2, '0');
    final now = DateTime.now();
    final date = t.year == now.year && t.month == now.month && t.day == now.day
        ? ''
        : '${t.month}/${t.day} ';
    return '調べた時刻 $date${two(t.hour)}:${two(t.minute)}:${two(t.second)}';
  }

  static void _copyTable(BuildContext context, List<PackageRow> rows) {
    final b = StringBuffer('ソース\t名前\t入っている版\t最新版\t状態\n');
    for (final r in rows) {
      final p = r.package;
      b.writeln(
        [
          r.source.label,
          p.name,
          p.installed,
          p.latest ?? '',
          statusLabel(p.status),
        ].join('\t'),
      );
    }
    Clipboard.setData(ClipboardData(text: b.toString()));
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('${rows.length} 行をコピーしました')));
  }
}

const _nameFlex = 4, _sourceFlex = 2, _versionFlex = 3;
const _statusWidth = 120.0, _actionWidth = 48.0;

class _HeaderRow extends StatelessWidget {
  const _HeaderRow({required this.showSource});
  final bool showSource;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.labelMedium
        ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
      child: Row(
        children: [
          Expanded(
            flex: _nameFlex,
            child: Text('名前', style: style),
          ),
          if (showSource)
            Expanded(
              flex: _sourceFlex,
              child: Text('ソース', style: style),
            ),
          Expanded(
            flex: _versionFlex,
            child: Text('入っている版', style: style),
          ),
          Expanded(
            flex: _versionFlex,
            child: Text('最新版', style: style),
          ),
          SizedBox(
            width: _statusWidth,
            child: Text('状態', style: style),
          ),
          const SizedBox(width: _actionWidth),
        ],
      ),
    );
  }
}

class _PackageRowView extends StatelessWidget {
  const _PackageRowView({required this.row, required this.showSource});
  final PackageRow row;
  final bool showSource;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final p = row.package;
    final small = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    const mono = TextStyle(fontFamily: 'monospace', fontSize: 13);
    final upgrade = p.status == PackageStatus.outdated
        ? p.upgradeCommand
        : null;
    final sub = [
      if (p.id != null && p.id != p.name) p.id!,
      if (p.note != null) p.note!,
    ].join(' · ');

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 6),
      child: Row(
        children: [
          Expanded(
            flex: _nameFlex,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(p.name, overflow: TextOverflow.ellipsis),
                if (sub.isNotEmpty)
                  Text(sub, style: small, overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
          if (showSource)
            Expanded(
              flex: _sourceFlex,
              child: Text(row.source.label, style: small),
            ),
          Expanded(
            flex: _versionFlex,
            child: Text(
              p.installed,
              style: mono,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Expanded(
            flex: _versionFlex,
            child: Text(
              p.latest ?? '—',
              style: mono.copyWith(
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
              child: _StatusBadge(status: p.status),
            ),
          ),
          SizedBox(
            width: _actionWidth,
            child: upgrade == null
                ? null
                : IconButton(
                    tooltip: '更新コマンドをコピー: $upgrade',
                    iconSize: 18,
                    icon: const Icon(Icons.terminal),
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: upgrade));
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('コピーしました: $upgrade')),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

String statusLabel(PackageStatus s) => switch (s) {
  PackageStatus.upToDate => '最新',
  PackageStatus.outdated => '更新あり',
  PackageStatus.endOfLife => 'サポート終了',
  PackageStatus.unknown => '不明',
};

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.status});
  final PackageStatus status;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final (Color fg, Color bg) = switch (status) {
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
        Theme.of(context).colorScheme.onSurfaceVariant,
        Theme.of(context).colorScheme.surfaceContainerHighest,
      ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        statusLabel(status),
        style: TextStyle(color: fg, fontSize: 12, fontWeight: FontWeight.w600),
      ),
    );
  }
}

class _ErrorBox extends StatelessWidget {
  const _ErrorBox({required this.message});
  final String message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.fromLTRB(24, 4, 24, 4),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.errorContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: SelectableText(
        message,
        style: TextStyle(color: scheme.onErrorContainer, fontSize: 12),
      ),
    );
  }
}

class _Footer extends StatelessWidget {
  const _Footer({required this.count});
  final int count;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 6),
      color: theme.colorScheme.surfaceContainerLow,
      child: Text(
        '$count 件を表示',
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _ConnectError extends StatelessWidget {
  const _ConnectError({required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('接続できませんでした', style: theme.textTheme.titleMedium),
            const SizedBox(height: 12),
            _ErrorBox(message: state.connectError!),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                OutlinedButton(
                  onPressed: () => state.setConnection(const LocalConnection()),
                  child: const Text('この PC を調べる'),
                ),
                const SizedBox(width: 12),
                FilledButton(
                  onPressed: state.init,
                  child: const Text('もう一度つなぐ'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
