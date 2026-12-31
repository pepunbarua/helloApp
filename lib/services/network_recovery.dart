import 'dart:async';

/// Coalesce address and validation events without losing a handover during a call.
class NetworkRecovery {
  NetworkRecovery(this.busy, this.restart);
  final bool Function() busy;
  final Future<void> Function() restart;
  Timer? _timer;
  bool _pending = false;

  void changed(bool available) {
    _timer?.cancel();
    _pending = available;
    if (available) {
      _timer = Timer(const Duration(milliseconds: 500), flush);
    }
  }

  void flush() {
    if (!_pending || (_timer?.isActive ?? false) || busy()) return;
    _pending = false;
    unawaited(restart());
  }

  void cancel() => changed(false);
}
