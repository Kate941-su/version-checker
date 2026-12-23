import 'package:material_ui/material_ui.dart';
import 'package:version_checker_admin_server/admin_api.dart';

import '../app.dart';
import '../widgets.dart';

/// 設定: テナントの設定、登録トークン、管理者、操作の記録。
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AdminScope.of(context);
    final l = context.l10n;
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Text(l.navSettings, style: Theme.of(context).textTheme.headlineSmall),
        if (!state.can(Role.admin)) ...[
          const SizedBox(height: 8),
          Text(l.viewerReadOnly),
        ],
        const SizedBox(height: 16),
        const _GeneralSection(),
        if (state.can(Role.admin)) ...[
          const SizedBox(height: 16),
          const _TokensSection(),
        ],
        if (state.can(Role.owner)) ...[
          const SizedBox(height: 16),
          const _UsersSection(),
        ],
        if (state.can(Role.admin)) ...[
          const SizedBox(height: 16),
          const _AuditSection(),
        ],
      ],
    );
  }
}

/// [Loader] を ListView の中に置くための高さ。
class _Box extends StatelessWidget {
  const _Box({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 80),
    child: child,
  );
}

/// 1 回だけ読んで出す（[key] を変えると読み直す）。ListView の中に置ける。
class _Once<T> extends StatefulWidget {
  const _Once({super.key, required this.load, required this.builder});

  final Future<T> Function() load;
  final Widget Function(BuildContext context, T data) builder;

  @override
  State<_Once<T>> createState() => _OnceState<T>();
}

class _OnceState<T> extends State<_Once<T>> {
  late final Future<T> _future = widget.load();

  @override
  Widget build(BuildContext context) => FutureBuilder<T>(
    future: _future,
    builder: (context, snap) {
      if (snap.hasError) {
        return Text(
          context.l10n.loadFailed(context.errorText(snap.error!)),
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        );
      }
      if (!snap.hasData) {
        return const _Box(child: Center(child: CircularProgressIndicator()));
      }
      return widget.builder(context, snap.data as T);
    },
  );
}

Future<void> _guard(BuildContext context, Future<void> Function() f) async {
  try {
    await f();
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(context.errorText(e))));
    }
  }
}

// ---------------------------------------------------------------- 全般

class _GeneralSection extends StatefulWidget {
  const _GeneralSection();

  @override
  State<_GeneralSection> createState() => _GeneralSectionState();
}

class _GeneralSectionState extends State<_GeneralSection> {
  final _name = TextEditingController();
  final _stale = TextEditingController();
  final _retention = TextEditingController();
  final _form = GlobalKey<FormState>();
  bool _loaded = false;
  Object? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_loaded) _load();
  }

  Future<void> _load() async {
    _loaded = true;
    try {
      final s = await AdminScope.of(context).api.settings();
      _name.text = s.name;
      _stale.text = '${s.staleAfterHours}';
      _retention.text = '${s.retentionDays}';
      if (mounted) setState(() => _error = null);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _stale.dispose();
    _retention.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final state = AdminScope.of(context);
    await _guard(context, () async {
      await state.api.saveSettings(
        TenantSettings(
          name: _name.text.trim(),
          staleAfterHours: int.parse(_stale.text),
          retentionDays: int.parse(_retention.text),
        ),
      );
      await state.check();
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(context.l10n.saved)));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final canEdit = AdminScope.of(context).can(Role.admin);
    String? number(String? v) =>
        int.tryParse(v ?? '') == null || int.parse(v!) < 1
        ? l.invalidNumber
        : null;
    return Section(
      title: l.settingsGeneral,
      child: _error != null
          ? ErrorView(error: _error!, onRetry: _load)
          : Form(
              key: _form,
              child: Wrap(
                spacing: 16,
                runSpacing: 16,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: 280,
                    child: TextFormField(
                      controller: _name,
                      enabled: canEdit,
                      decoration: InputDecoration(
                        labelText: l.tenantName,
                        border: const OutlineInputBorder(),
                      ),
                      validator: (v) =>
                          (v ?? '').trim().isEmpty ? l.tenantName : null,
                    ),
                  ),
                  SizedBox(
                    width: 360,
                    child: TextFormField(
                      controller: _stale,
                      enabled: canEdit,
                      decoration: InputDecoration(
                        labelText: l.staleAfterHours,
                        border: const OutlineInputBorder(),
                      ),
                      validator: number,
                    ),
                  ),
                  SizedBox(
                    width: 220,
                    child: TextFormField(
                      controller: _retention,
                      enabled: canEdit,
                      decoration: InputDecoration(
                        labelText: l.retentionDays,
                        border: const OutlineInputBorder(),
                      ),
                      validator: number,
                    ),
                  ),
                  if (canEdit)
                    FilledButton(onPressed: _save, child: Text(l.save)),
                ],
              ),
            ),
    );
  }
}

// ---------------------------------------------------------------- 登録トークン

class _TokensSection extends StatefulWidget {
  const _TokensSection();

  @override
  State<_TokensSection> createState() => _TokensSectionState();
}

class _TokensSectionState extends State<_TokensSection> {
  int _version = 0;

  void _reload() => setState(() => _version++);

  Future<void> _create() async {
    final l = context.l10n;
    final label = TextEditingController();
    final days = TextEditingController();
    final go = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l.newToken),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 360,
              child: TextField(
                controller: label,
                autofocus: true,
                decoration: InputDecoration(labelText: l.tokenLabel),
              ),
            ),
            TextField(
              controller: days,
              decoration: InputDecoration(labelText: l.expiresInDays),
              keyboardType: TextInputType.number,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(l.issue),
          ),
        ],
      ),
    );
    if (go != true || !mounted) return;
    await _guard(context, () async {
      final t = await AdminScope.of(context).api
          .createEnrollToken(label.text.trim(), int.tryParse(days.text.trim()));
      _reload();
      if (mounted) await _showIssued(t);
    });
  }

  Future<void> _showIssued(NewEnrollToken t) {
    final l = context.l10n;
    final origin = Uri.base.origin;
    final http =
        Uri.base.scheme == 'http' &&
        !{'localhost', '127.0.0.1', '::1'}.contains(Uri.base.host);
    final command =
        'version_checker enroll --to $origin --enroll-token ${t.token}${http ? ' --allow-http' : ''}';
    return showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l.tokenIssuedTitle),
        content: SizedBox(
          width: 640,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l.tokenIssuedBody),
              const SizedBox(height: 12),
              _CopyBox(text: t.token),
              const SizedBox(height: 16),
              Text(l.enrollCommand),
              const SizedBox(height: 8),
              _CopyBox(text: command),
            ],
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: Text(l.close),
          ),
        ],
      ),
    );
  }

  Future<void> _revoke(EnrollTokenInfo t) async {
    final l = context.l10n;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        content: Text(l.revokeConfirm(t.label.isEmpty ? t.id : t.label)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(l.revoke),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _guard(context, () async {
      await AdminScope.of(context).api.revokeEnrollToken(t.id);
      _reload();
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final theme = Theme.of(context);
    final api = AdminScope.of(context).api;
    final small = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Section(
      title: l.enrollTokens,
      subtitle: l.enrollTokensHint,
      trailing: FilledButton.icon(
        onPressed: _create,
        icon: const Icon(Icons.add),
        label: Text(l.newToken),
      ),
      child: _Once<List<EnrollTokenInfo>>(
        key: ValueKey(_version),
        load: api.enrollTokens,
        builder: (context, tokens) {
          if (tokens.isEmpty) return Text(l.noTokens);
          final now = DateTime.now();
          return Column(
            children: [
              for (final t in tokens)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    Icons.key_outlined,
                    color: t.activeAt(now)
                        ? theme.colorScheme.primary
                        : theme.colorScheme.outline,
                  ),
                  title: Row(
                    children: [
                      Flexible(
                        child: Text(
                          t.label.isEmpty ? t.id : t.label,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Chip2(
                        text: t.revokedAt != null
                            ? l.tokenRevoked
                            : t.activeAt(now)
                            ? l.tokenActive
                            : l.tokenExpired,
                        colors: t.activeAt(now)
                            ? statusColors(context, PackageStatus.upToDate)
                            : (
                                theme.colorScheme.onSurfaceVariant,
                                theme.colorScheme.surfaceContainerHighest,
                              ),
                      ),
                    ],
                  ),
                  subtitle: Text(
                    [
                      l.tokenCreated(
                        formatDate(context, t.createdAt),
                        t.createdBy,
                      ),
                      if (t.expiresAt != null)
                        l.tokenExpires(formatDate(context, t.expiresAt!)),
                      l.tokenUsed(t.usedCount),
                    ].join(' · '),
                    style: small,
                  ),
                  trailing: t.revokedAt == null
                      ? TextButton(
                          onPressed: () => _revoke(t),
                          child: Text(l.revoke),
                        )
                      : null,
                ),
            ],
          );
        },
      ),
    );
  }
}

class _CopyBox extends StatelessWidget {
  const _CopyBox({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        children: [
          Expanded(child: SelectableText(text, style: monoStyle)),
          IconButton(
            tooltip: context.l10n.copy,
            icon: const Icon(Icons.copy, size: 18),
            onPressed: () => copyText(context, text),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- 管理者

class _UsersSection extends StatefulWidget {
  const _UsersSection();

  @override
  State<_UsersSection> createState() => _UsersSectionState();
}

class _UsersSectionState extends State<_UsersSection> {
  int _version = 0;

  Future<void> _add() async {
    final l = context.l10n;
    final email = TextEditingController();
    final password = TextEditingController();
    var role = Role.viewer;
    final go = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialog) => AlertDialog(
          title: Text(l.addUser),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: email,
                  autofocus: true,
                  decoration: InputDecoration(labelText: l.email),
                ),
                TextField(
                  controller: password,
                  obscureText: true,
                  decoration: InputDecoration(
                    labelText: l.password,
                    helperText: l.passwordMin,
                  ),
                ),
                const SizedBox(height: 16),
                Text(l.role),
                RadioGroup<Role>(
                  groupValue: role,
                  onChanged: (v) => setDialog(() => role = v ?? role),
                  child: Column(
                    children: [
                      for (final (r, label) in [
                        (Role.owner, l.roleOwner),
                        (Role.admin, l.roleAdmin),
                        (Role.viewer, l.roleViewer),
                      ])
                        RadioListTile<Role>(
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                          value: r,
                          title: Text(label),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(l.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(l.add),
            ),
          ],
        ),
      ),
    );
    if (go != true || !mounted) return;
    await _guard(context, () async {
      await AdminScope.of(context).api
          .createUser(email.text.trim(), password.text, role);
      setState(() => _version++);
    });
  }

  Future<void> _remove(UserInfo u) async {
    final l = context.l10n;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        content: Text(l.removeUserConfirm(u.email)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(l.removeUser),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _guard(context, () async {
      await AdminScope.of(context).api.deleteUser(u.id);
      setState(() => _version++);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final state = AdminScope.of(context);
    return Section(
      title: l.users,
      trailing: FilledButton.tonalIcon(
        onPressed: _add,
        icon: const Icon(Icons.person_add_alt),
        label: Text(l.addUser),
      ),
      child: _Once<List<UserInfo>>(
        key: ValueKey(_version),
        load: state.api.users,
        builder: (context, users) => Column(
          children: [
            for (final u in users)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.person_outline),
                title: Text(
                  u.email == state.me?.email
                      ? '${u.email} (${l.you})'
                      : u.email,
                ),
                subtitle: Text(switch (u.role) {
                  Role.owner => l.roleOwner,
                  Role.admin => l.roleAdmin,
                  Role.viewer => l.roleViewer,
                }),
                trailing: u.email == state.me?.email
                    ? null
                    : TextButton(
                        onPressed: () => _remove(u),
                        child: Text(l.removeUser),
                      ),
              ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- 操作の記録

class _AuditSection extends StatelessWidget {
  const _AuditSection();

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final theme = Theme.of(context);
    final api = AdminScope.of(context).api;
    final small = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Section(
      title: l.auditLog,
      child: _Once<List<AuditEntry>>(
        load: api.audit,
        builder: (context, entries) {
          if (entries.isEmpty) return Text(l.noData);
          return Column(
            children: [
              for (final e in entries.take(50))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 170,
                        child: Text(
                          formatDateTime(context, e.at),
                          style: small,
                        ),
                      ),
                      SizedBox(
                        width: 220,
                        child: Text(e.actor, overflow: TextOverflow.ellipsis),
                      ),
                      SizedBox(
                        width: 170,
                        child: Text(e.action, style: monoStyle),
                      ),
                      Expanded(
                        child: Text(
                          e.target,
                          overflow: TextOverflow.ellipsis,
                          style: small,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
