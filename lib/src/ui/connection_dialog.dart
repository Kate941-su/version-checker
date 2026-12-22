import 'package:material_ui/material_ui.dart';

import '../app_state.dart';

/// 接続先を選ぶ。キャンセルなら null。
Future<Connection?> showConnectionDialog(
  BuildContext context,
  Connection current,
) => showDialog<Connection>(
  context: context,
  builder: (_) => _ConnectionDialog(current: current),
);

class _ConnectionDialog extends StatefulWidget {
  const _ConnectionDialog({required this.current});
  final Connection current;

  @override
  State<_ConnectionDialog> createState() => _ConnectionDialogState();
}

class _ConnectionDialogState extends State<_ConnectionDialog> {
  late bool _remote = widget.current is RemoteConnection;
  late final _url = TextEditingController(
    text: switch (widget.current) {
      RemoteConnection(:final url) => url.toString(),
      _ => 'http://',
    },
  );
  late final _token = TextEditingController(
    text: switch (widget.current) {
      RemoteConnection(:final token) => token ?? '',
      _ => '',
    },
  );
  String? _urlError;

  @override
  void dispose() {
    _url.dispose();
    _token.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_remote) {
      Navigator.pop(context, const LocalConnection());
      return;
    }
    final url = Uri.tryParse(_url.text.trim());
    if (url == null ||
        !(url.isScheme('http') || url.isScheme('https')) ||
        url.host.isEmpty) {
      setState(() => _urlError = 'http://ホスト:ポート の形で入れてください');
      return;
    }
    final token = _token.text.trim();
    Navigator.pop(
      context,
      RemoteConnection(url, token: token.isEmpty ? null : token),
    );
  }

  @override
  Widget build(BuildContext context) {
    final small = Theme.of(context).textTheme.bodySmall;
    return AlertDialog(
      title: const Text('接続先'),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(
                  value: false,
                  icon: Icon(Icons.computer),
                  label: Text('この PC'),
                ),
                ButtonSegment(
                  value: true,
                  icon: Icon(Icons.dns_outlined),
                  label: Text('サーバー'),
                ),
              ],
              selected: {_remote},
              onSelectionChanged: (s) => setState(() => _remote = s.first),
            ),
            const SizedBox(height: 16),
            if (_remote) ...[
              TextField(
                controller: _url,
                autofocus: true,
                decoration: InputDecoration(
                  labelText: 'サーバーの URL',
                  hintText: 'http://192.168.1.10:8080',
                  errorText: _urlError,
                  border: const OutlineInputBorder(),
                ),
                onSubmitted: (_) => _submit(),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _token,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'トークン（サーバーを --token 付きで動かしているとき）',
                  border: OutlineInputBorder(),
                ),
                onSubmitted: (_) => _submit(),
              ),
              const SizedBox(height: 12),
              Text(
                '調べたいホストで `version_checker serve --host 0.0.0.0 --token <トークン>` を動かしておきます。',
                style: small,
              ),
            ] else
              Text('この PC に入っているものを、この PC で調べます。', style: small),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('キャンセル'),
        ),
        FilledButton(onPressed: _submit, child: const Text('つなぐ')),
      ],
    );
  }
}
