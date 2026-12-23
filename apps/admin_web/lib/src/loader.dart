import 'package:material_ui/material_ui.dart';

import 'widgets.dart';

/// [load] の結果を出す。失敗したらやり直しのボタンを出す。
///
/// 条件を変えて読み直すときは、[key] を変える（[load] を変えただけでは読み直さない）。
class Loader<T> extends StatefulWidget {
  const Loader({super.key, required this.load, required this.builder});

  final Future<T> Function() load;
  final Widget Function(BuildContext context, T data, VoidCallback reload)
  builder;

  @override
  State<Loader<T>> createState() => _LoaderState<T>();
}

class _LoaderState<T> extends State<Loader<T>> {
  late Future<T> _future = widget.load();
  T? _last;

  void _reload() => setState(() => _future = widget.load());

  @override
  Widget build(BuildContext context) => FutureBuilder<T>(
    future: _future,
    builder: (context, snap) {
      if (snap.hasError) {
        return ErrorView(error: snap.error!, onRetry: _reload);
      }
      if (snap.connectionState == ConnectionState.done && snap.hasData) {
        _last = snap.data;
      }
      final data = _last;
      if (data == null) {
        return const Center(child: CircularProgressIndicator());
      }
      // 読み直している間は前の結果を出したまま、上に細い帯を出す。
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 2,
            child: snap.connectionState == ConnectionState.done
                ? null
                : const LinearProgressIndicator(),
          ),
          Expanded(child: widget.builder(context, data, _reload)),
        ],
      );
    },
  );
}
