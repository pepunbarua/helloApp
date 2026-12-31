import 'dart:io';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

const phoneChannel = MethodChannel('hello/phone');

String latinDigits(String value) => value.replaceAllMapped(
    RegExp('[০-৯]'), (m) => (m[0]!.codeUnitAt(0) - 0x09e6).toString());

String dialNumber(String raw) {
  final value =
      latinDigits(raw).replaceAll(RegExp(r'[\s().\-\u00a0\u200e\u200f]'), '');
  final mobile = RegExp(r'^(?:(?:\+|00)?880|0)?(1[0-9]{9})$').firstMatch(value);
  if (mobile != null) return '0${mobile[1]}';
  // Never truncate a foreign number or append a contact's post-dial digits.
  if (RegExp(r'^(?:01|(?:\+|00)?8801)').hasMatch(value) && value.length > 6) {
    return '';
  }
  return RegExp(r'^(?:\+?[0-9]{1,15}|[*#][0-9*#]+|[0-9]+#)$').hasMatch(value)
      ? value
      : '';
}

class Person {
  Person(this.name) : searchName = name.toLowerCase();
  final String name, searchName;
  final numbers = <String, String>{};
  bool matches(String query) =>
      searchName.contains(query) || numbers.keys.any((n) => n.contains(query));
}

List<Person> directory(List<dynamic> raw) {
  final people = <String, Person>{};
  for (final row in raw.cast<List>()) {
    final number = dialNumber(row[2] as String);
    if (number.isEmpty) continue;
    final person =
        people.putIfAbsent(row[0] as String, () => Person(row[1] as String));
    person.numbers.putIfAbsent(number, () => row[3] as String);
  }
  return people.values.toList();
}

class KeyFeedback {
  bool haptic = true;
  bool sound = true;
  void load(SharedPreferences prefs) {
    haptic = prefs.getBool('keyHaptic') ?? true;
    sound = prefs.getBool('keySound') ?? true;
  }

  Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('keyHaptic', haptic);
    await prefs.setBool('keySound', sound);
  }

  Future<void> vibrate() async {
    if (!haptic) return;
    if (Platform.isAndroid) {
      try {
        if (await phoneChannel.invokeMethod<bool>('haptic') == true) return;
      } on PlatformException {
        // Fall back to Android's view feedback on unsupported hardware.
      } on MissingPluginException {
        // The native channel is unavailable in a detached engine.
      }
    }
    await HapticFeedback.mediumImpact();
  }

  void press(String digit) {
    vibrate();
    if (sound) {
      if (Platform.isAndroid) {
        phoneChannel.invokeMethod<void>('tone', digit);
      } else {
        SystemSound.play(SystemSoundType.click);
      }
    }
  }
}
