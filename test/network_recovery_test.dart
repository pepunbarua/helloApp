import 'package:flutter_test/flutter_test.dart';
import 'package:hello_app/services/network_recovery.dart';

void main() {
  testWidgets('handover bursts reconnect once, loss waits for return',
      (tester) async {
    var starts = 0;
    final recovery = NetworkRecovery(() => false, () async {
      starts++;
    });
    recovery.changed(true);
    await tester.pump(const Duration(milliseconds: 300));
    recovery.changed(true);
    await tester.pump(const Duration(milliseconds: 400));
    expect(starts, 0);
    await tester.pump(const Duration(milliseconds: 100));
    expect(starts, 1);
    recovery.changed(true);
    recovery.changed(false);
    await tester.pump(const Duration(seconds: 1));
    expect(starts, 1);
    recovery.changed(true);
    await tester.pump(const Duration(seconds: 1));
    expect(starts, 2);
  });

  testWidgets('busy recovery is deferred and logout cancels queued work',
      (tester) async {
    var busy = true;
    var starts = 0;
    final recovery = NetworkRecovery(() => busy, () async {
      starts++;
    });
    recovery.changed(true);
    await tester.pump(const Duration(seconds: 1));
    expect(starts, 0);
    busy = false;
    recovery.flush();
    recovery.flush();
    expect(starts, 1);
    recovery.changed(true);
    recovery.cancel();
    await tester.pump(const Duration(seconds: 1));
    expect(starts, 1);
  });
}
