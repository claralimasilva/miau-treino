/// Civil date in the device's calendar, independent of the current UTC offset.
String workoutDayKey(DateTime local) => DateTime.utc(
  local.year,
  local.month,
  local.day,
).toIso8601String().split('T').first;

DateTime? parseWorkoutDay(String key) {
  final day = DateTime.tryParse('${key}T00:00:00Z');
  return day != null && workoutDayKey(day) == key ? day : null;
}

enum WorkoutDayStatus {
  trained('Treinou'),
  absent('Faltou'),
  rest('Descanso'),
  corrected('Falta removida');

  const WorkoutDayStatus(this.label);
  final String label;
}

/// Schedule revisions and explicit decisions belong to the device's calendar.
/// The schedule active now never fills dates before the first known revision.
class WorkoutAttendance {
  const WorkoutAttendance({this.plans = const {}, this.decisions = const {}});

  /// Empty weekdays mean that planning was turned off at this revision.
  final Map<String, List<int>> plans;

  /// A correction takes precedence over automatic inference and stale actions.
  final Map<String, bool> decisions;

  factory WorkoutAttendance.fromJson(Map<String, dynamic> json) =>
      WorkoutAttendance(
        plans: {
          for (final MapEntry(:key, :value) in _entries(json['plans']))
            if (value is List &&
                value.every((day) => day is int && day >= 1 && day <= 7))
              key: value.cast<int>(),
        },
        decisions: {
          for (final MapEntry(:key, :value) in _entries(json['decisions']))
            if (value is bool) key: value,
        },
      );

  static Iterable<MapEntry<String, dynamic>> _entries(Object? input) =>
      input is Map<String, dynamic>
      ? input.entries.where((entry) => parseWorkoutDay(entry.key) != null)
      : const [];

  /// Whether this civil date belongs to a known revision; null is unknown
  /// (for example, a dated reminder from before the first tracked plan).
  bool? plannedOn(String key) {
    final date = parseWorkoutDay(key);
    if (date == null) return null;
    final revisions =
        plans.keys.where((day) => day.compareTo(key) <= 0).toList()..sort();
    if (revisions.isEmpty) return null;
    return plans[revisions.last]!.contains(date.weekday);
  }

  /// Change today's plan only while the relevant workout time is still ahead.
  /// Tomorrow is a calendar date, including on 23- or 25-hour days.
  static Map<String, List<int>> revise({
    required Map<String, List<int>> plans,
    required DateTime now,
    required int? previousMinute,
    required int? minute,
    required List<int> days,
  }) {
    final local = now.toLocal();
    final currentMinute = local.hour * 60 + local.minute;
    final today = workoutDayKey(local);
    final existingDates =
        plans.keys.where((day) => day.compareTo(today) <= 0).toList()..sort();
    final existingDays = existingDates.isEmpty
        ? const <int>[]
        : plans[existingDates.last]!;
    final tomorrow = workoutDayKey(
      DateTime.utc(local.year, local.month, local.day + 1),
    );
    // Once a change has been deferred to tomorrow, freeze today's schedule
    // even if the current settings (rather than today's effective settings)
    // now contain a later workout time.
    final keepsToday =
        plans.containsKey(tomorrow) ||
        (existingDays.contains(local.weekday) &&
            (previousMinute ?? 1440) <= currentMinute) ||
        (days.contains(local.weekday) && (minute ?? 1440) <= currentMinute);
    final effective = DateTime.utc(
      local.year,
      local.month,
      local.day + (keepsToday ? 1 : 0),
    );
    final key = workoutDayKey(effective);
    final updated = {
      for (final entry in plans.entries)
        if (entry.key.compareTo(key) < 0) entry.key: entry.value,
    };
    final previousKey = updated.keys.toList()..sort();
    final previous = previousKey.isEmpty
        ? null
        : updated[previousKey.last]?.toSet();
    final next = minute == null ? <int>[] : days;
    if (keepsToday ||
        previous?.length != next.length ||
        !next.every((day) => previous!.contains(day))) {
      updated[key] = next;
    }
    return updated;
  }

  Map<String, WorkoutDayStatus> daysThrough({
    required DateTime today,
    required Set<String> trainedDays,
    String? from,
  }) {
    final end = workoutDayKey(today);
    final statuses = <String, WorkoutDayStatus>{
      for (final day in trainedDays)
        if (day.compareTo(end) <= 0 &&
            (from == null || day.compareTo(from) >= 0))
          day: WorkoutDayStatus.trained,
    };
    final revisions = plans.keys.toList()..sort();
    for (var i = 0; i < revisions.length; i++) {
      final key = revisions[i];
      final next = i + 1 < revisions.length ? revisions[i + 1] : end;
      final days = plans[key]!;
      if (days.isEmpty || from != null && next.compareTo(from) <= 0) continue;
      final startKey = from != null && from.compareTo(key) > 0 ? from : key;
      for (var day = parseWorkoutDay(startKey)!; ;) {
        final date = workoutDayKey(day);
        if (date.compareTo(next) >= 0 || date.compareTo(end) >= 0) break;
        statuses.putIfAbsent(
          date,
          () => days.contains(day.weekday)
              ? WorkoutDayStatus.absent
              : WorkoutDayStatus.rest,
        );
        day = day.add(const Duration(days: 1));
      }
    }
    for (final MapEntry(:key, :value) in decisions.entries) {
      if (key.compareTo(end) > 0 ||
          from != null && key.compareTo(from) < 0 ||
          statuses[key] == WorkoutDayStatus.trained ||
          plannedOn(key) == false) {
        continue;
      }
      // A dated reminder from before the first tracked revision is evidence
      // of a planned date. Never override a known rest/disabled date.
      if (value) {
        statuses[key] = WorkoutDayStatus.absent;
      } else {
        statuses[key] = WorkoutDayStatus.corrected;
      }
    }
    return statuses;
  }
}
