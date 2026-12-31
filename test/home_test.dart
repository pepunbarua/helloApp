import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hello_app/screens/home_screen.dart';
import 'package:hello_app/services/phone.dart';
import 'package:hello_app/services/sip_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Keys extends KeyFeedback {
  int pulses = 0;
  @override
  Future<void> vibrate() async {
    if (haptic) pulses++;
  }
}

class _Device extends Fake implements SipService {
  @override
  final _Keys keys = _Keys();
  @override
  SipConnectionStatus get status => SipConnectionStatus.registered;
  @override
  String get username => '104';
  @override
  String? get callError => null;
  @override
  String? get statusError => null;
  String? target;
  @override
  Future<bool> makeCall(String number) async {
    target = number;
    return true;
  }
}

void main() {
  testWidgets('dial an extension and adjust keypad settings', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final device = _Device();
    await tester.binding.setSurfaceSize(const Size(360, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home: HomeScreen(sipService: device)));
    for (final digit in '101'.split('')) {
      await tester.tap(find.text(digit));
      await tester.pump();
    }
    final before = device.keys.pulses;
    await tester.tap(find.byTooltip('Backspace'));
    await tester.pump();
    expect(find.text('10'), findsOneWidget);
    expect(device.keys.pulses, before + 1);
    await tester.longPress(find.byTooltip('Backspace'));
    await tester.pump();
    expect(find.text('Enter a number'), findsOneWidget);
    expect(device.keys.pulses, before + 2);
    for (final digit in '101'.split('')) {
      await tester.tap(find.text(digit));
      await tester.pump();
    }
    await tester.tap(find.byTooltip('Call'));
    await tester.pumpAndSettle();
    expect(device.target, '101');
    await tester.tap(find.byTooltip('Menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Keypad tones'));
    await tester.pumpAndSettle();
    expect(device.keys.sound, false);
    expect(device.keys.haptic, true);
    await tester.tap(find.text('Haptic feedback'));
    await tester.pumpAndSettle();
    expect(device.keys.haptic, false);
  });
}
