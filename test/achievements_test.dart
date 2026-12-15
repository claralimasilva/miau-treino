import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:miau_treino/models.dart';
import 'package:miau_treino/achievements_screen.dart';

void main() {
  setUpAll(() => initializeDateFormatting('pt_BR'));
  test('weekly goals use distinct days and frozen first plan', () {
    const plan = WeeklyPlanSnapshot(days: [1, 3], groups: ['peito', 'costas']);
    WorkoutRecord record(
      int day,
      List<String> groups,
      WeeklyPlanSnapshot snapshot,
    ) => WorkoutRecord(
      name: 'A',
      date: DateTime(2026, 12, day),
      minutes: 10,
      muscleGroups: groups,
      weeklyPlan: snapshot,
    );
    final history = [
      record(7, ['peito'], plan),
      record(7, ['peito'], plan),
      record(9, [
        'costas',
      ], const WeeklyPlanSnapshot(days: [7], groups: ['pernas'])),
      record(14, ['peito'], plan),
      record(16, ['costas'], plan),
    ];
    final awards = buildAchievements(
      TrainingData(workouts: [], history: history),
      now: DateTime(2026, 12, 16),
    );
    expect(
      awards.firstWhere((a) => a.id == 'weekly:2026-12-07').unlocked,
      isTrue,
    );
    expect(
      awards.firstWhere((a) => a.id == 'balanced:2026-12-07').unlocked,
      isTrue,
    );
    expect(awards.firstWhere((a) => a.id == 'streak:2').unlocked, isTrue);
  });

  test(
    'records require a comparable earlier session and ignore quick check',
    () {
      WorkoutRecord record(
        int day,
        double? weight,
        int? reps, {
        String name = 'Supino',
      }) => WorkoutRecord(
        name: 'A',
        workoutId: 'A',
        date: DateTime(2026, 12, day),
        minutes: 10,
        performedSets: [
          PerformedSet(
            exerciseId: 'x',
            name: name,
            focus: 'peito',
            ordinal: 1,
            timed: false,
            weight: weight,
            reps: reps,
          ),
        ],
      );
      final history = [
        record(1, 10, 12),
        record(2, 10, 12),
        record(3, null, null),
        record(4, 20, 10),
      ];
      List<Achievement> awards(List<WorkoutRecord> rows) => buildAchievements(
        TrainingData(workouts: [], history: rows),
        now: DateTime(2026, 12, 5),
      );
      expect(
        awards(history).where((a) => a.id.startsWith('personal:')),
        isEmpty,
      );
      final improved = [...history, record(5, 15, 12, name: 'Supino reto')];
      final earned = awards(
        improved,
      ).where((a) => a.id.startsWith('personal:')).toList();
      expect(earned, hasLength(1));
      expect(earned.single.date, DateTime(2026, 12, 5));
      expect(
        awards(improved).where((a) => a.id.startsWith('exercise:')),
        hasLength(1),
      );
      expect(
        awards(history).where((a) => a.id.startsWith('personal:')),
        isEmpty,
      );
      final restored = TrainingData.decode(
        TrainingData(workouts: [], history: improved).encode(),
      );
      expect(restored.history.last.performedSets!.single.weight, 15);
    },
  );

  test('timed records compare equivalent duration or speed only', () {
    WorkoutRecord row(int day, int? seconds, double? speed) => WorkoutRecord(
      name: 'A',
      workoutId: 'A',
      date: DateTime(2026, 12, day),
      minutes: 15,
      performedSets: [
        PerformedSet(
          exerciseId: 'bike',
          name: 'Bicicleta',
          focus: 'cardio',
          ordinal: 1,
          timed: true,
          seconds: seconds,
          speed: speed,
        ),
      ],
    );
    final awards = buildAchievements(
      TrainingData(
        workouts: [],
        history: [
          row(1, 60, 10),
          row(2, null, null),
          row(3, 60, 12),
          row(4, 90, 10),
        ],
      ),
      now: DateTime(2026, 12, 5),
    );
    expect(awards.where((a) => a.id.startsWith('personal:')).length, 2);
  });

  test('weekly plans are not invented for legacy or unscheduled history', () {
    final awards = buildAchievements(
      TrainingData(
        workouts: [],
        history: [
          WorkoutRecord(name: 'A', date: DateTime(2026, 12, 7), minutes: 20),
          WorkoutRecord(
            name: 'A',
            date: DateTime(2026, 12, 14),
            minutes: 20,
            weeklyPlan: const WeeklyPlanSnapshot(days: [], groups: []),
          ),
        ],
      ),
      now: DateTime(2026, 12, 15),
    );
    expect(
      awards.where(
        (a) => a.id.startsWith('weekly:') || a.id.startsWith('balanced:'),
      ),
      isEmpty,
    );
    expect(
      awards.where((a) => a.id.startsWith('streak:') && a.unlocked),
      isEmpty,
    );
  });

  test('monthly check-ins distinguish years and count unique days', () {
    final history = [
      WorkoutRecord(name: 'A', date: DateTime(2025, 12, 1), minutes: 10),
      WorkoutRecord(name: 'A', date: DateTime(2026, 12, 1), minutes: 10),
      WorkoutRecord(name: 'A', date: DateTime(2026, 12, 1, 12), minutes: 10),
    ];
    final awards = buildAchievements(
      TrainingData(workouts: [], history: history),
      now: DateTime(2026, 12, 2),
    );
    expect(
      awards.where((a) => a.id.startsWith('month:') && a.unlocked).length,
      2,
    );
    expect(awards.firstWhere((a) => a.id == 'monthly:2026-12:4').progress, 1);
    expect(awards.where((a) => a.id == 'monthly:2025-12:4'), isEmpty);
  });
  test('past months keep only medals already earned', () {
    final history = [
      for (var day = 1; day <= 4; day++)
        WorkoutRecord(name: 'A', date: DateTime(2026, 11, day), minutes: 10),
    ];
    final awards = buildAchievements(
      TrainingData(workouts: [], history: history),
      now: DateTime(2026, 12, 2),
    );
    expect(
      awards.firstWhere((a) => a.id == 'monthly:2026-11:4').unlocked,
      isTrue,
    );
    expect(awards.where((a) => a.id == 'monthly:2026-11:8'), isEmpty);
    expect(awards.firstWhere((a) => a.id == 'monthly:2026-12:4').progress, 0);
  });
  test('comeback uses calendar dates rather than 24-hour periods', () {
    final awards = buildAchievements(
      TrainingData(
        workouts: [],
        history: [
          WorkoutRecord(
            name: 'A',
            date: DateTime(2026, 12, 1, 23),
            minutes: 10,
          ),
          WorkoutRecord(
            name: 'B',
            date: DateTime(2026, 12, 15, 8),
            minutes: 10,
          ),
        ],
      ),
      now: DateTime(2026, 12, 15),
    );
    expect(awards.firstWhere((a) => a.id == 'comeback').unlocked, isTrue);
  });
  test(
    'exercise data survives JSON round trip and old history is not guessed',
    () {
      final record = WorkoutRecord(
        name: 'A',
        date: DateTime(2026, 12, 1),
        minutes: 20,
        performedExercises: ['Supino'],
        completedWorkout: true,
      );
      final data = TrainingData(
        workouts: [],
        history: [
          record,
          WorkoutRecord(name: 'B', date: DateTime(2026, 11, 1), minutes: 15),
        ],
      );
      final restored = TrainingData.decode(data.encode());
      final awards = buildAchievements(restored, now: DateTime(2026, 12, 2));
      expect(awards.where((a) => a.id.startsWith('exercise:')).length, 1);
      expect(restored.history.first.completedWorkout, isTrue);
      expect(
        awards.firstWhere((a) => a.id == 'exercise:supino').unlocked,
        isTrue,
      );
      expect(
        buildAchievements(
          const TrainingData(workouts: [], history: []),
        ).where((a) => a.unlocked),
        isEmpty,
      );
    },
  );
}
