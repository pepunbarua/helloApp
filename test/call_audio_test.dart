import 'package:flutter_test/flutter_test.dart';
import 'package:hello_app/services/call_audio.dart';

void main() {
  test('media reconnect preserves speaker until the last call resets it',
      () async {
    final routes = <bool>[];
    final audio = CallAudio((on) async => routes.add(on));
    await audio.restore();
    await Future.wait([audio.toggle(), audio.restore(), audio.reset()]);
    await audio.restore();
    expect(routes, [false, true, true, false, false]);
    expect(audio.speaker, isFalse);
  });

  test('failed toggle leaves the previous selection and allows retry',
      () async {
    var fail = true;
    final audio = CallAudio((on) async {
      if (fail) throw StateError('Unavailable');
    });
    await audio.toggle();
    expect(audio.speaker, isFalse);
    fail = false;
    await audio.toggle();
    expect(audio.speaker, isTrue);
  });
}
