import 'dart:convert';

import 'models.dart';
import 'widget_snapshot.dart';

/// Snapshot of a workout in progress, saved after every change so the
/// session survives Android killing the app in the background.
class ActiveSession {
  const ActiveSession({
    required this.workout,
    required this.started,
    required this.completed,
    required this.exerciseIndex,
    this.id,
    this.performedSets,
    this.weeklyPlan,
    this.lastActivity,
    this.restEndsAt,
    this.restNotificationId,
  });

  /// The workout as edited during the session (exercise ids and order match
  /// [completed]).
  final Workout workout;
  final DateTime started;
  final List<int> completed;
  final int exerciseIndex;
  final String? id;
  final List<PerformedSet>? performedSets;
  final WeeklyPlanSnapshot? weeklyPlan;

  /// When the last set was marked. Used to offer saving only up to that
  /// moment when a session was left open for a long time.
  final DateTime? lastActivity;
  final DateTime? restEndsAt;

  /// Id of the native rest-end alarm, so a resumed session can cancel it.
  final String? restNotificationId;

  bool get hasProgress => completed.any((sets) => sets > 0);

  String encode() => jsonEncode({
    'version': 1,
    'workout': workout.toJson(),
    'started': started.toIso8601String(),
    'completed': completed,
    'exerciseIndex': exerciseIndex,
    'widget': workoutWidgetSnapshot(
      workout,
      completed: completed,
      exerciseIndex: exerciseIndex,
      restEndsAt: restEndsAt,
    ),
    if (id != null) 'id': id,
    if (performedSets != null)
      'performedSets': performedSets!.map((set) => set.toJson()).toList(),
    if (weeklyPlan != null) 'weeklyPlan': weeklyPlan!.toJson(),
    if (lastActivity != null) 'lastActivity': lastActivity!.toIso8601String(),
    if (restEndsAt != null) 'restEndsAt': restEndsAt!.toIso8601String(),
    if (restNotificationId != null) 'restNotificationId': restNotificationId,
  });

  /// Returns null for anything that cannot be resumed safely.
  static ActiveSession? tryDecode(String? source) {
    if (source == null) return null;
    try {
      final json = jsonDecode(source);
      if (json is! Map<String, dynamic> || json['version'] != 1) return null;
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
          completed.length != workout.exercises.length) {
        return null;
      }
      final index = json['exerciseIndex'];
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
        performedSets: PerformedSet.read(json['performedSets']),
        weeklyPlan: WeeklyPlanSnapshot.read(json['weeklyPlan']),
        lastActivity: DateTime.tryParse('${json['lastActivity']}'),
        restEndsAt: DateTime.tryParse('${json['restEndsAt']}'),
        restNotificationId: json['restNotificationId'] as String?,
      );
    } on FormatException {
      return null;
    } on TypeError {
      return null;
    }
  }
}
