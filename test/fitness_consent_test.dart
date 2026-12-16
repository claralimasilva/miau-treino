import 'package:flutter_test/flutter_test.dart';
import 'package:miau_treino/fitness_consent.dart';
import 'package:miau_treino/fitness_session.dart';

void main() {
  final activated = DateTime.utc(2026, 12, 16, 10);
  final now = activated.add(const Duration(hours: 2));
  const group = '00000000-0000-4000-8000-000000000001';
  const other = '00000000-0000-4000-8000-000000000002';

  FitnessSession workout(DateTime start) => FitnessSession.parse({
    'id': 'session',
    'origin': samsungHealthOrigin,
    'exerciseType': 70,
    'startMs': start.millisecondsSinceEpoch,
    'endMs': start.add(const Duration(minutes: 30)).millisecondsSinceEpoch,
  }, now: now)!;

  FitnessConsent consent(FitnessCheckinMode mode) => FitnessConsent(
    user: 'alice',
    mode: mode,
    activatedAt: activated,
    groups: {group},
  );

  test('manual does not authorize automatic publication', () {
    expect(
      consent(FitnessCheckinMode.manual).allowsAutomatic(
        workout(activated),
        currentUser: 'alice',
        exerciseGranted: true,
        now: now,
      ),
      isFalse,
    );
  });

  test(
    'automatic requires correct account, permission and no historical workout',
    () {
      final value = consent(FitnessCheckinMode.automatic);
      bool allowed(DateTime start, String user, bool granted) =>
          value.allowsAutomatic(
            workout(start),
            currentUser: user,
            exerciseGranted: granted,
            now: now,
          );
      expect(allowed(activated, 'alice', true), isTrue);
      expect(
        allowed(activated.subtract(const Duration(minutes: 1)), 'alice', true),
        isFalse,
      );
      expect(allowed(activated, 'bob', true), isFalse);
      expect(allowed(activated, 'alice', false), isFalse);
    },
  );

  test('destinations cannot expand to newly joined groups', () {
    final value = consent(FitnessCheckinMode.automatic);
    expect(value.destinations({group, other}), {group});
    expect(value.destinations({other}), isEmpty);
  });

  test(
    'consent round trips and is account scoped; malformed config fails closed',
    () {
      final json = consent(FitnessCheckinMode.automatic).toJson();
      expect(FitnessConsent.parse(json, 'alice')?.groups, {group});
      expect(FitnessConsent.parse(json, 'bob'), isNull);
      expect(
        FitnessConsent.parse({
          ...json,
          'groups': ['invalid'],
        }, 'alice'),
        isNull,
      );
      expect(FitnessConsent.parse({...json, 'groups': []}, 'alice'), isNull);
    },
  );
}
