import 'package:flutter_test/flutter_test.dart';
import 'package:miau_treino/fitness_work.dart';

void main() {
  test('inactive lease hides queued counts and scan time', () {
    final status = FitnessWorkStatus.fromPlatform({
      'active': false,
      'pending': 3,
      'lastScanMs': 1000,
    });
    expect(status.pending, 0);
    expect(status.lastScan, isNull);
  });

  test('active lease exposes only local count and scan timestamp', () {
    final status = FitnessWorkStatus.fromPlatform({
      'active': true,
      'pending': 2,
      'lastScanMs': 1000,
    });
    expect(status.pending, 2);
    expect(status.lastScan?.millisecondsSinceEpoch, 1000);
  });
}
