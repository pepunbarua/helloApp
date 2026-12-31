import 'package:flutter/foundation.dart';

/// All simultaneous calls share the same Android communication device.
class CallAudio {
  CallAudio(this._route);
  final Future<void> Function(bool) _route;
  Future<void> _pending = Future.value();
  bool _speaker = false;
  bool get speaker => _speaker;

  Future<void> toggle() => _enqueue(toggle: true);
  Future<void> restore() => _enqueue();
  Future<void> reset() => _enqueue(reset: true);

  Future<void> _enqueue({bool toggle = false, bool reset = false}) {
    return _pending = _pending.then((_) async {
      if (reset) _speaker = false;
      final requested = toggle ? !_speaker : _speaker;
      try {
        await _route(requested);
        _speaker = requested;
      } catch (error) {
        // An unavailable output must not interrupt SIP signaling.
        debugPrint('Call audio routing failed: ${error.runtimeType}');
      }
    });
  }
}
