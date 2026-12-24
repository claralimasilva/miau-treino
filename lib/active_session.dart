import 'dart:convert';

import 'models.dart';

/// Snapshot of a workout in progress, saved after every change so the
/// session survives Android killing the app in the background.
class ActiveSession {
  const ActiveSession({
    required this.workout,
    required this.started,
    required this.completed,
    required this.exerciseIndex,
    this.showList,
    this.showDetails = false,
    this.exerciseExpanded = false,
    this.id,
    this.performedSets,
    this.setDrafts = const {},
    this.weeklyPlan,
    this.lastActivity,
    this.restEndsAt,
    this.restExerciseId,
    this.restNotificationId,
    this.timedDeadlines = const {},
    this.startedExerciseIds = const {},
    this.beforeCheck = const {},
  });

  /// The workout as edited during the session (exercise ids and order match
  /// [completed]).
  final Workout workout;
  final DateTime started;
  final List<int> completed;
  final int exerciseIndex;
  final bool? showList;
  final bool showDetails;
  final bool exerciseExpanded;
  final String? id;
  final List<PerformedSet>? performedSets;
  final Map<String, PerformedSet> setDrafts;
  final WeeklyPlanSnapshot? weeklyPlan;

  /// When the last set was marked. Used to offer saving only up to that
  /// moment when a session was left open for a long time.
  final DateTime? lastActivity;
  final DateTime? restEndsAt;
  final String? restExerciseId;

  /// Id of the native rest-end alarm, so a resumed session can cancel it.
  final String? restNotificationId;
  final Map<String, DateTime> timedDeadlines;
  final Set<String> startedExerciseIds;
  final Map<String, int> beforeCheck;

  bool get hasProgress => completed.any((sets) => sets > 0);

  String encode({bool includeAlarm = true}) => jsonEncode({
    'version': 2,
    'workout': workout.toJson(),
    'started': started.toIso8601String(),
    'completed': completed,
    'exerciseIndex': exerciseIndex,
    if (showList != null) 'showList': showList,
    if (showDetails) 'showDetails': true,
    if (exerciseExpanded) 'exerciseExpanded': true,
    if (id != null) 'id': id,
    if (performedSets != null)
      'performedSets': performedSets!.map((set) => set.toJson()).toList(),
    if (setDrafts.isNotEmpty)
      'setDrafts': setDrafts.values.map((set) => set.toJson()).toList(),
    if (weeklyPlan != null) 'weeklyPlan': weeklyPlan!.toJson(),
    if (lastActivity != null) 'lastActivity': lastActivity!.toIso8601String(),
    if (restEndsAt != null) 'restEndsAt': restEndsAt!.toIso8601String(),
    if (restEndsAt != null && restExerciseId != null)
      'restExerciseId': restExerciseId,
    if (restEndsAt != null)
      'restDeadlineMs': restEndsAt!.millisecondsSinceEpoch,
    if (includeAlarm && restNotificationId != null)
      'restNotificationId': restNotificationId,
    if (beforeCheck.isNotEmpty) 'beforeCheck': beforeCheck,
    if (startedExerciseIds.isNotEmpty)
      'startedExerciseIds': startedExerciseIds.toList(),
    if (timedDeadlines.isNotEmpty)
      'timedDeadlines': {
        for (final entry in timedDeadlines.entries)
          entry.key: entry.value.toIso8601String(),
      },
  });

  /// Returns null for anything that cannot be resumed safely.
  static ActiveSession? tryDecode(String? source) {
    if (source == null) return null;
    try {
      final json = jsonDecode(source);
      if (json is! Map<String, dynamic> ||
          (json['version'] != 1 && json['version'] != 2)) {
        return null;
      }
      final rawWorkout = json['workout'];
      final started = DateTime.tryParse('${json['started']}');
      final rawCompleted = json['completed'];
      if (rawWorkout is! Map<String, dynamic> ||
          started == null ||
          rawCompleted is! List) {
        return null;
      }
      final workout = Workout.fromJson(rawWorkout);
      final completed = rawCompleted.whereType<int>().toList();
      if (workout.exercises.isEmpty ||
          completed.length != workout.exercises.length ||
          workout.exercises.any((exercise) => exercise.completionCount <= 0) ||
          workout.exercises.map((exercise) => exercise.id).toSet().length !=
              workout.exercises.length) {
        return null;
      }
      final index = json['exerciseIndex'];
      final rawTimers = json['timedDeadlines'];
      final timers = <String, DateTime>{};
      if (rawTimers is Map) {
        for (final (i, exercise) in workout.exercises.indexed) {
          final raw = rawTimers[exercise.id];
          if (!exercise.isTimed ||
              completed[i] >= exercise.completionCount ||
              raw is! String) {
            continue;
          }
          final deadline = DateTime.tryParse(raw);
          if (deadline != null && !deadline.isBefore(started)) {
            timers[exercise.id] = deadline;
          }
        }
      }
      final rawStarted = json['startedExerciseIds'];
      final startedIds = {
        if (rawStarted is List) ...rawStarted.whereType<String>(),
        // Timed exercises from older snapshots may already be ticking.
        ...timers.keys,
      };
      final rawBefore = json['beforeCheck'];
      final before = <String, int>{};
      if (rawBefore is Map) {
        for (final (i, exercise) in workout.exercises.indexed) {
          final value = rawBefore[exercise.id];
          if (value is int &&
              value >= 0 &&
              value < exercise.completionCount &&
              completed[i] >= exercise.completionCount) {
            before[exercise.id] = value;
          }
        }
      }
      final drafts = {
        for (final draft
            in PerformedSet.read(json['setDrafts']) ?? <PerformedSet>[])
          draft.exerciseId: draft,
      };
      return ActiveSession(
        workout: workout,
        started: started,
        id: json['id'] is String ? json['id'] as String : null,
        completed: [
          for (final (i, sets) in completed.indexed)
            sets.clamp(0, workout.exercises[i].completionCount).toInt(),
        ],
        exerciseIndex: index is int && index >= 0 && index < completed.length
            ? index
            : 0,
        showList: json['showList'] is bool ? json['showList'] as bool : null,
        showDetails: json['showDetails'] == true,
        exerciseExpanded: json['exerciseExpanded'] == true,
        performedSets: PerformedSet.read(json['performedSets']),
        setDrafts: {
          for (final (i, exercise) in workout.exercises.indexed)
            if (drafts[exercise.id] case final draft?
                when draft.ordinal == completed[i] + 1 &&
                    completed[i] < exercise.completionCount &&
                    draft.timed == exercise.isTimed)
              exercise.id: draft,
        },
        weeklyPlan: WeeklyPlanSnapshot.read(json['weeklyPlan']),
        lastActivity: DateTime.tryParse('${json['lastActivity']}'),
        restEndsAt: DateTime.tryParse('${json['restEndsAt']}'),
        restExerciseId:
            json['restExerciseId'] is String &&
                workout.exercises.any(
                  (exercise) => exercise.id == json['restExerciseId'],
                )
            ? json['restExerciseId'] as String
            : null,
        restNotificationId: json['restNotificationId'] as String?,
        timedDeadlines: timers,
        startedExerciseIds: {
          for (final exercise in workout.exercises)
            if (startedIds.contains(exercise.id)) exercise.id,
        },
        beforeCheck: before,
      );
    } on FormatException {
      return null;
    } on TypeError {
      return null;
    } on RangeError {
      return null;
    }
  }
}
