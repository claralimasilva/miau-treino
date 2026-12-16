import 'models.dart';

/// Read-only widget projection. The actual workout and session remain owned by
/// TrainingStore; the widget does not create sessions or record history.
Map<String, Object?> workoutWidgetSnapshot(
  Workout workout, {
  List<int>? completed,
  int exerciseIndex = 0,
  DateTime? restEndsAt,
}) {
  final exercises = workout.exercises;
  final progress = List.generate(
    exercises.length,
    (i) => completed != null && i < completed.length ? completed[i] : 0,
  );
  final current = exerciseIndex >= 0 && exerciseIndex < exercises.length
      ? exerciseIndex
      : 0;
  int? next;
  for (var offset = 1; offset < exercises.length; offset++) {
    final index = (current + offset) % exercises.length;
    if (progress[index] < exercises[index].completionCount) {
      next = index;
      break;
    }
  }
  final done = exercises.isEmpty
      ? 0
      : exercises.indexed
            .where((item) => progress[item.$1] >= item.$2.completionCount)
            .length;
  final rows = [
    for (final (index, exercise) in exercises.indexed)
      {
        'id': exercise.id,
        'name': exercise.name,
        'detail': exercise.isTimed
            ? exercise.timedSummary
            : '${exercise.sets} × ${exercise.reps} · ${exercise.weight.toString().replaceFirst(RegExp(r'\.0$'), '')} kg',
        'rest': exercise.restSeconds,
        'completedSets': progress[index]
            .clamp(0, exercise.completionCount)
            .toInt(),
        'totalSets': exercise.completionCount,
        'done': progress[index] >= exercise.completionCount,
      },
  ];
  return {
    'name': workout.name,
    'workoutId': workout.id,
    'done': done,
    'total': exercises.length,
    'index': current,
    'rows': rows,
    if (restEndsAt != null && exercises.isNotEmpty) ...{
      'deadline': restEndsAt.millisecondsSinceEpoch,
      'afterRestIndex': progress[current] < exercises[current].completionCount
          ? current
          : next,
      'afterRest': progress[current] < exercises[current].completionCount
          ? 'Próxima: série ${progress[current] + 1}'
          : next == null
          ? 'Fim do treino'
          : 'Próximo: ${exercises[next].name}',
    },
  };
}
