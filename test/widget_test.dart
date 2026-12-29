import 'package:flutter_test/flutter_test.dart';
import 'package:hello_app/models/call_record.dart';

void main() {
  test('CallRecord serializes and deserializes cleanly', () {
    final CallRecord record = CallRecord(
      id: '1',
      number: '102',
      displayName: 'Support',
      direction: CallDirection.outgoing,
      timestamp: DateTime(2026, 12, 30, 4, 0),
      durationSeconds: 45,
    );

    final String encoded = CallRecord.encodeList(<CallRecord>[record]);
    final List<CallRecord> decoded = CallRecord.decodeList(encoded);

    expect(decoded.length, 1);
    expect(decoded.first.number, '102');
    expect(decoded.first.direction, CallDirection.outgoing);
    expect(decoded.first.durationSeconds, 45);
  });
}
