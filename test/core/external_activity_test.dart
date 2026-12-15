import 'package:flutter_test/flutter_test.dart';
import 'package:tday/core/platform/external_activity.dart';

void main() {
  late DateTime now;
  late ExternalActivity activity;

  setUp(() {
    now = DateTime(2026, 12, 15, 10);
    activity = ExternalActivity(clock: () => now);
  });

  test('an ordinary return is not an app trip', () {
    expect(activity.takeReturn(), isFalse);
  });

  test('expectReturn covers exactly the next return', () {
    activity.expectReturn();
    expect(activity.takeReturn(), isTrue);
    expect(activity.takeReturn(), isFalse);
  });

  test('an awaited trip covers the wait and a short grace period', () async {
    late bool duringTrip;
    await activity.run(() async {
      duringTrip = activity.takeReturn();
    });
    expect(duringTrip, isTrue);

    now = now.add(const Duration(seconds: 1));
    expect(activity.takeReturn(), isTrue);

    now = now.add(ExternalActivity.grace);
    expect(activity.takeReturn(), isFalse);
  });

  test('a failed trip still ends', () async {
    await expectLater(
      activity.run<void>(() async => throw StateError('cancelled')),
      throwsStateError,
    );
    now = now.add(const Duration(seconds: 5));
    expect(activity.takeReturn(), isFalse);
  });
}
