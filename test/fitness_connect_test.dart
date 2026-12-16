import 'package:flutter_test/flutter_test.dart';
import 'package:miau_treino/fitness_connect.dart';

void main() {
  test('unsupported providers never report granted permissions', () {
    for (final availability in ['unsupported', 'providerRequired', 'unknown']) {
      final status = FitnessStatus.fromPlatform({
        'availability': availability,
        'exerciseGranted': true,
        'backgroundAvailable': true,
        'backgroundGranted': true,
      });
      expect(status.exerciseGranted, isFalse);
      expect(status.backgroundAvailable, isFalse);
      expect(status.backgroundGranted, isFalse);
    }
  });

  test('exercise and background permissions are independent', () {
    final status = FitnessStatus.fromPlatform({
      'availability': 'available',
      'exerciseGranted': true,
      'backgroundAvailable': true,
      'backgroundGranted': false,
    });
    expect(status.availability, FitnessAvailability.available);
    expect(status.exerciseGranted, isTrue);
    expect(status.backgroundAvailable, isTrue);
    expect(status.backgroundGranted, isFalse);
  });

  test('background permission requires feature support', () {
    final status = FitnessStatus.fromPlatform({
      'availability': 'available',
      'backgroundGranted': true,
    });
    expect(status.backgroundGranted, isFalse);
  });

  test('unsupported platforms do not invoke native channel', () async {
    final status = await const FitnessConnect().status();
    expect(status.availability, FitnessAvailability.unsupported);
  });
}
