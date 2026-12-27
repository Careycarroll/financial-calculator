import 'package:financial_calculator/services/compute_runner.dart';
import 'package:flutter_test/flutter_test.dart';

int _sumRange(int n) {
  var total = 0;
  for (var i = 1; i <= n; i++) {
    total += i;
  }
  return total;
}

void main() {
  test('runOffMainThread and runMaybeOffMainThread preserve exact result parity (#285)', () async {
    final offloaded = await runOffMainThread(() => _sumRange(1000));
    expect(offloaded, 500500);

    final syncPath = await runMaybeOffMainThread(
      () => _sumRange(100),
      shouldOffload: false,
    );
    expect(syncPath, 5050);

    final asyncPath = await runMaybeOffMainThread(
      () => _sumRange(200),
      shouldOffload: true,
    );
    expect(asyncPath, 20100);
  });

  test('runOffMainThread propagates exceptions cleanly (#285)', () async {
    await expectLater(
      runOffMainThread<int>(() => throw StateError('boom')),
      throwsA(isA<StateError>()),
    );
  });

  test('LatestRequestToken discards superseded out-of-order results (#285)', () {
    final gate = LatestRequestToken();
    final t1 = gate.next();
    final t2 = gate.next();

    expect(gate.isLatest(t1), isFalse);
    expect(gate.isLatest(t2), isTrue);

    gate.invalidate();
    expect(gate.isLatest(t2), isFalse);
  });
}
