import 'package:intl/intl.dart';

import 'models.dart';
import 'performed_set_history.dart';
import 'workout_attendance.dart';

enum TrainingPeriod {
  all('Histórico completo'),
  week('Últimos 7 dias'),
  month('Este mês');

  const TrainingPeriod(this.label);

  final String label;
}

class TrainingReport {
  TrainingReport(
    TrainingData data, {
    required DateTime now,
    this.period = TrainingPeriod.all,
    this.attendance = const WorkoutAttendance(),
  }) : today = _day(now),
       records = List.unmodifiable(_recordsInPeriod(data.history, now, period)),
       _history = List.unmodifiable(data.history);

  final List<WorkoutRecord> records;
  final List<WorkoutRecord> _history;
  final DateTime today;
  final TrainingPeriod period;
  final WorkoutAttendance attendance;

  late final _trainedDays = {
    for (final record in _history) workoutDayKey(record.date.toLocal()),
  };
  late final attendanceDays = Map<String, WorkoutDayStatus>.unmodifiable(
    attendance.daysThrough(
      today: today,
      trainedDays: _trainedDays,
      from: switch (period) {
        TrainingPeriod.all => null,
        TrainingPeriod.week => workoutDayKey(weekStart),
        TrainingPeriod.month => workoutDayKey(
          DateTime(today.year, today.month),
        ),
      },
    ),
  );
  late final absentDays = List<String>.unmodifiable(
    attendanceDays.entries
        .where((entry) => entry.value == WorkoutDayStatus.absent)
        .map((entry) => entry.key)
        .toList()
      ..sort((a, b) => b.compareTo(a)),
  );
  late final upcomingAbsences = List<String>.unmodifiable(
    attendance.decisions.entries
        .where(
          (entry) =>
              entry.value &&
              attendance.plannedOn(entry.key) != false &&
              entry.key.compareTo(workoutDayKey(today)) > 0 &&
              !_trainedDays.contains(entry.key),
        )
        .map((entry) => entry.key)
        .toList()
      ..sort(),
  );

  late final performedSets = List<PerformedSetEntry>.unmodifiable(
    records.expand(_performedEntries),
  );

  late final exerciseOptions =
      Map<ExerciseHistoryKey, PerformedSetEntry>.unmodifiable(
        _exerciseOptions(),
      );

  Map<ExerciseHistoryKey, PerformedSetEntry> _exerciseOptions() {
    final options = <ExerciseHistoryKey, PerformedSetEntry>{};
    for (final entry in _history.expand(_performedEntries)) {
      final key = exerciseHistoryKey(entry);
      final previous = options[key];
      if (previous == null ||
          !entry.record.date.isBefore(previous.record.date)) {
        options[key] = entry;
      }
    }
    return options;
  }

  static Iterable<PerformedSetEntry> _performedEntries(WorkoutRecord record) =>
      (record.performedSets ?? const <PerformedSet>[]).map(
        (set) => (record: record, set: set),
      );

  List<PerformedSetEntry> setsForExercise(ExerciseHistoryKey? key) =>
      key == null
      ? performedSets
      : performedSets
            .where((entry) => exerciseHistoryKey(entry) == key)
            .toList();

  late final weekStart = DateTime(today.year, today.month, today.day - 6);
  late final dailyCounts = List<int>.unmodifiable(_dailyCounts());
  late final weekCount = dailyCounts.fold(0, (sum, count) => sum + count);
  late final monthCount = _history.where((record) {
    final date = record.date.toLocal();
    return date.year == today.year &&
        date.month == today.month &&
        !_day(date).isAfter(today);
  }).length;
  late final totalMinutes = records.fold(0, (sum, item) => sum + item.minutes);
  late final averageMinutes = records.isEmpty
      ? 0
      : (totalMinutes / records.length).round();

  late final trainedMuscleGroupCount = {
    for (final record in records)
      for (final group in record.muscleGroups ?? const <String>[])
        ...muscleGroupsFromFocus(group),
  }.length;
  late final _unknownMuscleSessions = records
      .where((record) => record.muscleGroups == null)
      .length;

  String get trainedMuscleGroupSummary {
    if (records.isNotEmpty && _unknownMuscleSessions == records.length) {
      return 'Indisponível';
    }
    if (_unknownMuscleSessions > 0) return '$trainedMuscleGroupCount (parcial)';
    return '$trainedMuscleGroupCount';
  }

  late final String periodLabel = _periodLabel();

  List<int> _dailyCounts() {
    final days = List.generate(7, (index) => weekDay(index));
    final counts = List.filled(days.length, 0);
    for (final record in _history) {
      final index = days.indexOf(_day(record.date));
      if (index >= 0) counts[index]++;
    }
    return counts;
  }

  DateTime weekDay(int index) =>
      DateTime(weekStart.year, weekStart.month, weekStart.day + index);

  String _periodLabel() {
    final format = DateFormat('dd/MM/yyyy');
    final start = switch (period) {
      TrainingPeriod.week => weekStart,
      TrainingPeriod.month => DateTime(today.year, today.month),
      TrainingPeriod.all => null,
    };
    if (start != null) {
      return '${format.format(start)} a ${format.format(today)}';
    }
    String? first;
    String? last;
    final dates = attendanceDays.keys.followedBy(
      records.map((record) => workoutDayKey(record.date.toLocal())),
    );
    for (final date in dates) {
      if (first == null || date.compareTo(first) < 0) first = date;
      if (last == null || date.compareTo(last) > 0) last = date;
    }
    if (first == null) return 'Histórico completo (sem sessões)';
    return '${format.format(parseWorkoutDay(first)!)} a '
        '${format.format(parseWorkoutDay(last!)!)}';
  }

  static Iterable<WorkoutRecord> _recordsInPeriod(
    List<WorkoutRecord> history,
    DateTime now,
    TrainingPeriod period,
  ) {
    if (period == TrainingPeriod.all) return history;
    final today = _day(now);
    final start = period == TrainingPeriod.week
        ? DateTime(today.year, today.month, today.day - 6)
        : DateTime(today.year, today.month);
    return history.where((record) {
      final day = _day(record.date);
      return !day.isBefore(start) && !day.isAfter(today);
    });
  }

  static DateTime _day(DateTime value) {
    final date = value.toLocal();
    return DateTime(date.year, date.month, date.day);
  }
}

class WorkoutPlanReport {
  WorkoutPlanReport(TrainingData data)
    : workouts = List.unmodifiable(data.workouts),
      muscleCounts = _muscleCounts(data.workouts);

  final List<Workout> workouts;
  final Map<String, int> muscleCounts;

  late final int exerciseCount = workouts.fold(
    0,
    (total, workout) => total + workout.exercises.length,
  );
  late final int setCount = workouts.fold(
    0,
    (total, workout) =>
        total +
        workout.exercises.fold(
          0,
          (sum, exercise) =>
              sum + (exercise.showsSets ? exercise.completionCount : 0),
        ),
  );
}

Map<String, int> _muscleCounts(List<Workout> workouts) {
  final counts = <String, int>{};
  for (final workout in workouts) {
    for (final exercise in workout.exercises) {
      for (final label in muscleGroupsFromFocus(exercise.focus).toSet()) {
        final normalized = label[0].toUpperCase() + label.substring(1);
        counts.update(normalized, (count) => count + 1, ifAbsent: () => 1);
      }
    }
  }
  final entries = counts.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  return Map.unmodifiable(Map.fromEntries(entries));
}

String formatReportMinutes(int minutes) {
  if (minutes < 60) return '${minutes}m';
  final hours = minutes ~/ 60;
  final remainder = minutes % 60;
  return remainder == 0 ? '${hours}h' : '${hours}h ${remainder}m';
}
