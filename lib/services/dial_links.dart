import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'phone.dart';

String parseDialLink(String raw) {
  if (raw.length > 512 || !raw.toLowerCase().startsWith('tel:')) return '';
  try {
    final value = Uri.decodeComponent(latinDigits(raw.substring(4)));
    // Don't silently drop extension parameters, post-dial sequences or hosts.
    if (RegExp(r'[\x00-\x1f\x7f/;?,@]').hasMatch(value)) return '';
    return dialNumber(value);
  } on FormatException {
    return '';
  } on ArgumentError {
    return '';
  }
}

// Keep the latest link until the dial pad is available after login or a call.
class DialLinks extends ChangeNotifier {
  static final instance = DialLinks();
  static const channel = MethodChannel('hello/dial');
  String? _pending;

  void receive(String raw) {
    final number = parseDialLink(raw);
    if (number.isEmpty) return;
    _pending = number;
    notifyListeners();
  }

  String? take() {
    final number = _pending;
    _pending = null;
    return number;
  }

  Future<void> init(List<String> args) async {
    channel.setMethodCallHandler((call) async {
      if (call.method == 'dial' && call.arguments is String) {
        receive(call.arguments as String);
      }
    });
    if (Platform.isWindows) {
      for (final arg in args) {
        receive(arg);
      }
    }
    try {
      final first = await channel.invokeMethod<String>('ready');
      if (first != null) receive(first);
    } on MissingPluginException {
      // No native link handler on this platform.
    }
  }
}
