import 'dart:async';
import 'dart:collection';

import 'package:version_checker_protocol/version_checker_protocol.dart';

import 'db.dart';
import 'repo.dart';

/// 受け取ったレポートを列にためて、順に保存する。
///
/// 受け取り（HTTP の 202）と保存を分けるので、一斉に送られても受付は待たされない。
/// 列がいっぱいなら [offer] が false を返し、受付は 503 と Retry-After を返す。
class Ingestor {
  Ingestor(
    this.db, {
    this.capacity = 2000,
    this.workers = 4,
    void Function(String)? log,
  }) : _log = log ?? ((_) {});

  final Db db;
  final int capacity;
  final int workers;
  final void Function(String) _log;
  final _queue = Queue<_Job>();
  var _running = 0;
  final _idle = <Completer<void>>[];

  int get pending => _queue.length + _running;

  bool offer(String tenantId, ReportEnvelope envelope) {
    if (_queue.length >= capacity) return false;
    _queue.add(_Job(tenantId, envelope));
    _pump();
    return true;
  }

  /// 列が空になるまで待つ（テストと終了のとき）。
  Future<void> drain() {
    if (pending == 0) return Future.value();
    final c = Completer<void>();
    _idle.add(c);
    return c.future;
  }

  void _pump() {
    while (_running < workers && _queue.isNotEmpty) {
      final job = _queue.removeFirst();
      _running++;
      unawaited(
        _save(job).whenComplete(() {
          _running--;
          if (pending == 0) {
            for (final c in _idle) {
              c.complete();
            }
            _idle.clear();
          }
          _pump();
        }),
      );
    }
  }

  Future<void> _save(_Job job) async {
    try {
      final r = await db.tenant(
        job.tenantId,
        (tx) => TenantRepo(tx, job.tenantId).saveReport(job.envelope),
      );
      final e = job.envelope;
      _log(
        'report ${e.reportId} from ${e.host.hostname} (${e.deviceId}): ${r.name}',
      );
    } catch (e) {
      _log('could not save report ${job.envelope.reportId}: $e');
    }
  }
}

class _Job {
  _Job(this.tenantId, this.envelope);

  final String tenantId;
  final ReportEnvelope envelope;
}
