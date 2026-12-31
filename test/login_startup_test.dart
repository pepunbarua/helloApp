import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hello_app/screens/login_startup_tile.dart';

void main() {
  testWidgets(
      'reads login item without changing it, then enables and disables it',
      (tester) async {
    final channel =
        MethodChannel(Platform.isMacOS ? 'hello/mac' : 'hello/windows');
    final calls = <Object?>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'launchAtLogin');
      calls.add(call.arguments);
      return call.arguments == true ? 'enabled' : 'disabled';
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: LoginStartupTile())));
    await tester.pumpAndSettle();
    final tile = find.byType(SwitchListTile);
    expect(calls, [null]);
    for (final value in [true, false]) {
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(tester.widget<SwitchListTile>(tile).value, value);
    }
    expect(calls, [null, true, false]);
  });
}
