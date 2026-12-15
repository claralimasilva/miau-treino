import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:miau_treino/models.dart';
import 'package:miau_treino/achievements_screen.dart';

void main() {
  setUpAll(() => initializeDateFormatting('pt_BR'));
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
