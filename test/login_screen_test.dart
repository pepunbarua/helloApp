import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hello_app/screens/login_screen.dart';
import 'package:hello_app/services/sip_service.dart';

class _LoginService extends Fake implements SipService {
  @override
  bool get isLoggingIn => false;
  @override
  String? get statusError => null;
  List<String>? submitted;

  @override
  Future<bool> login(String email, String password) async {
    submitted = [email, password];
    return true;
  }
}

void main() {
  testWidgets('sign in asks only for email and password', (tester) async {
    final service = _LoginService();
    await tester.pumpWidget(MaterialApp(home: LoginScreen(sipService: service)));
    final fields = find.byType(TextFormField);
    expect(fields, findsNWidgets(2));
    expect(find.byType(Checkbox), findsNothing);
    expect(find.text('PBX account website'), findsNothing);
    await tester.enterText(fields.first, 'user@example.org');
    await tester.enterText(fields.last, ' test ');
    await tester.ensureVisible(find.text('Sign In'));
    await tester.tap(find.text('Sign In'));
    await tester.pump();
    expect(service.submitted, ['user@example.org', ' test ']);
  });
}
