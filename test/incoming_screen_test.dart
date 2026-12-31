import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hello_app/main.dart';
import 'package:hello_app/services/phone.dart';
import 'package:hello_app/services/sip_service.dart';
import 'package:sip_ua/sip_ua.dart';

class _Call extends Fake implements Call {}

class _Incoming extends ChangeNotifier implements SipService {
  @override
  bool get isInitializing => false;
  @override
  bool get isLoggedIn => true;
  @override
  bool get hasCalls => true;
  @override
  bool get isConferenceMode => false;
  @override
  bool get isSpeakerOn => false;
  @override
  ActiveCallSession focusedCall = ActiveCallSession(
      id: 'test',
      call: _Call(),
      remoteName: 'Reception',
      remoteNumber: '101',
      isIncoming: true);
  @override
  List<ActiveCallSession> get activeCalls => [focusedCall];
  @override
  final PhoneBook phoneBook = indexPhones([
    ['1', 'Front desk', '101', 'Office']
  ]);
  String? action;
  @override
  void hangupCall(String callId) => action = 'decline:$callId';
  @override
  Future<void> answerCall(String callId) async => action = 'answer:$callId';
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('outgoing call shows a saved name alongside the number',
      (tester) async {
    final service = _Incoming()
      ..focusedCall = ActiveCallSession(
          id: 'out',
          call: _Call(),
          remoteName: '101',
          remoteNumber: '101',
          isIncoming: false);
    await tester.pumpWidget(HelloSoftphoneApp(sipService: service));
    await tester.pump();
    expect(find.text('Front desk'), findsOneWidget);
    expect(find.text('101'), findsOneWidget);
  });
  testWidgets('incoming SIP call fills the app and offers both actions',
      (tester) async {
    final service = _Incoming();
    await tester.pumpWidget(HelloSoftphoneApp(sipService: service));
    await tester.pump();
    expect(find.text('Front desk'), findsOneWidget);
    expect(find.text('101'), findsOneWidget);
    expect(find.text('Answer'), findsOneWidget);
    expect(find.text('Decline'), findsOneWidget);
    expect(tester.getSize(find.byType(Scaffold)),
        tester.view.physicalSize / tester.view.devicePixelRatio);
    await tester.tap(find.byIcon(Icons.call_rounded));
    expect(service.action, 'answer:test');
    await tester.tap(find.byIcon(Icons.call_end_rounded));
    expect(service.action, 'decline:test');
  });
}
