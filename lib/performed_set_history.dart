import 'dart:convert';

import 'models.dart';

typedef ExerciseHistoryKey = (String?, String);
typedef PerformedSetEntry = ({WorkoutRecord record, PerformedSet set});

ExerciseHistoryKey exerciseHistoryKey(PerformedSetEntry entry) =>
    (entry.record.workoutId, entry.set.exerciseId);

PerformedSetEntry? latestMeasuredLoad(
  Iterable<WorkoutRecord> history, {
  required String workoutId,
  required String exerciseId,
  required DateTime before,
}) {
  PerformedSetEntry? latest;
  for (final record in history) {
    if (record.workoutId != workoutId ||
        !record.date.isBefore(before) ||
        (latest != null && record.date.isBefore(latest.record.date))) {
      continue;
    }
    for (final set in record.performedSets ?? const <PerformedSet>[]) {
      if (set.exerciseId != exerciseId ||
          set.timed ||
          !set.measured ||
          set.weight == null) {
        continue;
      }
      if (latest == null ||
          record.date.isAfter(latest.record.date) ||
          set.ordinal > latest.set.ordinal) {
        latest = (record: record, set: set);
      }
    }
  }
  return latest;
}

/// Preview the pending strength series in the current session. A confirmed
/// draft for this ordinal takes precedence. Otherwise use the last measured
/// series of this same exercise, preserving zero and intentional blanks.
/// Merely showing this preview does not create or modify a history entry.
PerformedSet previewStrengthSet(
  Exercise exercise, {
  required int ordinal,
  required Iterable<PerformedSet> completedSets,
  PerformedSet? draft,
}) {
  if (exercise.isTimed || ordinal < 1) {
    throw ArgumentError('Expected a pending strength series.');
  }
  if (draft != null &&
      draft.exerciseId == exercise.id &&
      draft.ordinal == ordinal &&
      !draft.timed) {
    return draft;
  }
  PerformedSet? previous;
  for (final set in completedSets) {
    if (set.exerciseId != exercise.id ||
        set.timed ||
        !set.measured ||
        set.ordinal < 1 ||
        set.ordinal >= ordinal ||
        (set.weight == null && set.reps == null)) {
      continue;
    }
    if (previous == null || set.ordinal > previous.ordinal) previous = set;
  }
  return PerformedSet(
    exerciseId: exercise.id,
    name: exercise.name,
    focus: exercise.focus,
    ordinal: ordinal,
    timed: false,
    measured: true,
    weight: previous != null
        ? previous.weight
        : exercise.weight.isFinite && exercise.weight >= 0
        ? exercise.weight
        : null,
    reps: previous != null
        ? previous.reps
        : exercise.reps >= 0
        ? exercise.reps
        : null,
  );
}

int? measuredTimedSeconds({
  required DateTime? deadline,
  required DateTime completedAt,
  required int plannedSeconds,
}) {
  if (deadline == null) return null;
  final startedAt = deadline.subtract(Duration(seconds: plannedSeconds));
  // The existing countdown measures through its deadline. Extra time can be
  // entered manually because the countdown cannot observe it.
  return completedAt
      .difference(startedAt)
      .inSeconds
      .clamp(0, plannedSeconds)
      .toInt();
}

/// Apply edits to the current snapshot without changing the recorded attempt.
/// A removed or type-changed exercise with progress stays in this session at
/// its completed count; the new plan is available in the next session.
({Workout workout, List<int> completed, bool deferred}) reconcileSessionWorkout(
  Workout previous,
  List<int> completed,
  Workout edited,
) {
  final oldById = {
    for (final (index, exercise) in previous.exercises.indexed)
      exercise.id: (exercise: exercise, done: completed[index]),
  };
  final exercises = <Exercise>[];
  final counts = <int>[];
  final retained = <String>{};
  var deferred = false;

  Exercise completedTarget(Exercise exercise, int done) => exercise.isTimed
      ? exercise.copyWith(timedSets: done)
      : exercise.copyWith(sets: done);

  for (final next in edited.exercises) {
    final old = oldById[next.id];
    retained.add(next.id);
    if (old == null || old.done == 0) {
      exercises.add(next);
      counts.add(0);
      continue;
    }
    if (next.isTimed != old.exercise.isTimed) {
      exercises.add(completedTarget(old.exercise, old.done));
      deferred = true;
    } else if (next.completionCount < old.done) {
      exercises.add(completedTarget(old.exercise, old.done));
      deferred = true;
    } else {
      // Once a set has been completed, the snapshot remains authoritative
      // for its planned duration, load, reps and remaining sets.
      exercises.add(old.exercise);
      if (jsonEncode(next.toJson()) != jsonEncode(old.exercise.toJson())) {
        deferred = true;
      }
    }
    counts.add(old.done);
  }
  for (final (index, exercise) in previous.exercises.indexed) {
    if (retained.contains(exercise.id) || completed[index] == 0) continue;
    exercises.add(completedTarget(exercise, completed[index]));
    counts.add(completed[index]);
    deferred = true;
  }
  // An empty edit cannot leave the live route with no exercise to index.
  if (exercises.isEmpty) {
    return (workout: previous, completed: completed, deferred: true);
  }
  return (
    workout: edited.copyWith(exercises: exercises),
    completed: counts,
    deferred: deferred,
  );
}
