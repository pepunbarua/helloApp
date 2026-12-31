import 'package:flutter_test/flutter_test.dart';
import 'package:hello_app/services/account_api.dart';

void main() {
  final ext = {
    'extension': '101',
    'sip_username': 't1_101',
    'sip_secret': 'test',
    'webrtc_enabled': true,
    'wss_url': 'wss://example.org/ws',
    'sip_domain': 'example.org'
  };
  PhoneExtension parse(Object? value) => PhoneExtension.fromLogin({
        'user': {'extension': value}
      });
  test('uses linked extension credentials and one WebRTC suffix', () {
    expect(parse(ext).number, '101');
    expect(parse(ext).authUser, 't1_101_ws');
    expect(parse(ext).secret, 'test');
    expect(parse({...ext, 'sip_username': 't1_101_ws'}).authUser, 't1_101_ws');
  });
  test('rejects missing, disabled and incomplete extensions', () {
    for (final value in [
      null,
      {...ext, 'webrtc_enabled': false},
      {...ext, 'sip_secret': ''},
      {...ext, 'wss_url': 'ws://example.org'}
    ]) {
      expect(() => parse(value), throwsA(isA<AccountError>()));
    }
  });
}
