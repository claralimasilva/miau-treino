import 'package:flutter_test/flutter_test.dart';
import 'package:miau_treino/fitness_session.dart';

void main() {
  final now = DateTime.utc(2026, 12, 16, 12);
  Map<String, Object> record({
    String id = 'session-1',
    String origin = samsungHealthOrigin,
    int type = 70,
    int minutes = 30,
    DateTime? end,
  }) {
    final finish = end ?? now;
    return {
      'id': id,
      'origin': origin,
      'exerciseType': type,
      'startMs': finish
          .subtract(Duration(minutes: minutes))
          .millisecondsSinceEpoch,
      'endMs': finish.millisecondsSinceEpoch,
    };
  }

  test('Samsung session has expected type, duration and origin', () {
    final session = FitnessSession.parse(record(), now: now)!;
    expect(session.label, 'Musculação');
    expect(session.duration, const Duration(minutes: 30));
    expect(session.sourceLabel, 'Samsung Health');
  });

  test('rejects invalid, short, future, unrelated and old sessions', () {
    for (final value in [
      record(origin: 'another.app'),
      record(type: 33),
      record(type: -1),
      record(minutes: 0),
      record(id: ''),
      record(end: now.add(const Duration(minutes: 1))),
      record(end: now.subtract(const Duration(days: 8))),
      {'id': 'invalid'},
      null,
    ]) {
      expect(FitnessSession.parse(value, now: now), isNull);
    }
  });

  test('deduplicates record ids and orders newest first', () {
    final records = [
      record(id: 'older', end: now.subtract(const Duration(hours: 2))),
      record(),
      record(),
    ];
    final sessions = FitnessSession.parseAll(records, now: now);
    expect(sessions.map((session) => session.id), ['session-1', 'older']);
  });
}
