import 'package:flutter_test/flutter_test.dart';
import 'package:hello_app/services/phone.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('BD mobile numbers normalize without altering extensions', () {
    for (final raw in [
      '+880 1712-345678',
      '00880 1712345678',
      '8801712345678',
      '(01712) 345-678',
      '০১৭১২৩৪৫৬৭৮',
      '1712345678'
    ]) {
      expect(dialNumber(raw), '01712345678', reason: raw);
    }
    expect(dialNumber('101'), '101');
    expect(dialNumber('*21#'), '*21#');
    expect(dialNumber('017123456789'), '');
    expect(dialNumber('01712345678,100'), '');
    expect(dialNumber('+14155550123'), '+14155550123');
  });
  test('groups by contact, keeps distinct numbers and searches all numbers',
      () {
    final people = directory([
      ['1', 'Rina', '01712345678', 'Cell'],
      ['1', 'Rina', '+8801712345678', 'Cell'],
      ['1', 'Rina', '01812345678', 'Work'],
      ['2', 'Rina', '101', 'Office']
    ]);
    expect(people.length, 2);
    expect(people.first.numbers.length, 2);
    expect(people.first.matches('rina'), true);
    expect(people.first.matches('01812'), true);
    expect(people.last.matches('101'), true);
  });
  test('saves keypad preferences independently', () async {
    SharedPreferences.setMockInitialValues({});
    final keys = KeyFeedback()..sound = false;
    await keys.save();
    final loaded = KeyFeedback()..load(await SharedPreferences.getInstance());
    expect(loaded.sound, false);
    expect(loaded.haptic, true);
  });
}
