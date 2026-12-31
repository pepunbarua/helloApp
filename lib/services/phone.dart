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

// Device contacts stay in memory. Resolve names at display time so renaming
// a contact also updates old history without copying names into preferences.
class PhoneBook {
  PhoneBook(this.people) {
    for (final person in people) {
      for (final entry in person.numbers.entries) {
        final name = person.name.trim();
        if (name.isEmpty || dialNumber(name) == entry.key) continue;
        _byNumber.putIfAbsent(
            entry.key, () => PhoneMatch(name, entry.key, entry.value));
      }
    }
  }

  final List<Person> people;
  final _byNumber = <String, PhoneMatch>{};

  String label(String remote, String fallback) {
    final number = remoteNumber(remote);
    return _byNumber[number]?.name ??
        (fallback.trim().isEmpty || fallback == remote ? number : fallback);
  }

  List<PhoneMatch> suggest(String input, {int limit = 8}) {
    final digits = latinDigits(input.trim())
        .replaceFirst(RegExp(r'^(?:\+|00)?880(?=1)'), '0');
    if (digits.isEmpty || limit < 1) return [];
    final exact = _byNumber[dialNumber(digits)];
    final matches = <PhoneMatch>[if (exact != null) exact];
    final partial = <PhoneMatch>[];
    for (final hit in _byNumber.values) {
      if (matches.length == limit) break;
      if (hit == exact) continue;
      if (hit.number.startsWith(digits)) {
        matches.add(hit);
      } else if (digits.length >= 3 &&
          partial.length < limit &&
          hit.number.contains(digits)) {
        partial.add(hit);
      }
    }
    return [...matches, ...partial.take(limit - matches.length)];
  }
}

class PhoneMatch {
  const PhoneMatch(this.name, this.number, this.label);
  final String name, number, label;
}

String remoteNumber(String remote) {
  final user = remote
      .trim()
      .replaceFirst(RegExp(r'^sips?:', caseSensitive: false), '')
      .split('@')
      .first
      .split(';')
      .first;
  final extension = RegExp(r'^(?:t[0-9]+_)?([0-9]+)(?:_ws)?$').firstMatch(user);
  final value = dialNumber(extension?[1] ?? user);
  return value.isEmpty ? remote : value;
}

PhoneBook indexPhones(List<dynamic> rows) => PhoneBook(directory(rows));
