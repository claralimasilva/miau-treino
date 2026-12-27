import 'dart:convert';
import 'dart:math' as math;

import 'workout_rating.dart';

// Tolerant readers: a field with an unexpected type falls back to its default
// instead of throwing, so one odd value never discards the whole save.
String? _text(Object? value) => value is String ? value : null;
int? _int(Object? value) =>
    value is num && value.isFinite ? value.toInt() : null;
double? _double(Object? value) =>
    value is num && value.isFinite ? value.toDouble() : null;
List<String>? _texts(Object? value) =>
    value is List ? value.whereType<String>().toList() : null;
Iterable<Map<String, dynamic>> _maps(Object? value) =>
    value is List ? value.whereType<Map<String, dynamic>>() : const [];

class Exercise {
  const Exercise({
    required this.id,
    required this.name,
    required this.focus,
    this.sets = 3,
    this.reps = 12,
    this.weight = 0,
    this.restSeconds = 60,
    this.durationSeconds = 0,
    this.timedSets = 1,
    this.speedKmh = 0,
  });

  final String id;
  final String name;
  final String focus;
  final int sets;
  final int reps;
  final double weight;
  final int restSeconds;
  final int durationSeconds;
  final int timedSets;
  final double speedKmh;

  bool get isTimed => durationSeconds > 0;

  int get completionCount => isTimed ? timedSets : sets;
  bool get showsSets => !isTimed || timedSets > 1;

  String get timedSummary {
    final minutes = durationSeconds ~/ 60;
    final seconds = durationSeconds % 60;
    final duration = [
      if (minutes > 0) '$minutes min',
      if (seconds > 0) '$seconds s',
    ].join(' ');
    final speed = speedKmh
        .toString()
        .replaceFirst(RegExp(r'\.0$'), '')
        .replaceAll('.', ',');
    return [
      timedSets > 1 ? '$timedSets × $duration' : duration,
      if (timedSets > 1 && restSeconds > 0) '${restSeconds}s de descanso',
      if (speedKmh > 0) '$speed km/h',
    ].join(' · ');
  }

  Exercise copyWith({
    String? name,
    String? focus,
    int? sets,
    int? reps,
    double? weight,
    int? restSeconds,
    int? durationSeconds,
    int? timedSets,
    double? speedKmh,
  }) => Exercise(
    id: id,
    name: name ?? this.name,
    focus: focus ?? this.focus,
    sets: sets ?? this.sets,
    reps: reps ?? this.reps,
    weight: weight ?? this.weight,
    restSeconds: restSeconds ?? this.restSeconds,
    durationSeconds: durationSeconds ?? this.durationSeconds,
    timedSets: timedSets ?? this.timedSets,
    speedKmh: speedKmh ?? this.speedKmh,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'focus': focus,
    'sets': sets,
    'reps': reps,
    'weight': weight,
    'restSeconds': restSeconds,
    if (isTimed) 'durationSeconds': durationSeconds,
    if (isTimed && timedSets > 1) 'timedSets': timedSets,
    if (isTimed && speedKmh > 0) 'speedKmh': speedKmh,
  };

  /// [fallbackId] must be deterministic (derived from the position in the
  /// saved data) so a record without an id keeps the same id on every load.
  factory Exercise.fromJson(
    Map<String, dynamic> json, {
    String fallbackId = 'exercise',
  }) => Exercise(
    id: _text(json['id']) ?? fallbackId,
    name: _text(json['name']) ?? 'Exercício',
    focus: _text(json['focus']) ?? 'Geral',
    sets: _int(json['sets']) ?? 3,
    reps: _int(json['reps']) ?? 12,
    weight: _double(json['weight']) ?? 0,
    restSeconds: _int(json['restSeconds']) ?? 60,
    durationSeconds: _int(json['durationSeconds']) ?? 0,
    timedSets: (_int(json['timedSets']) ?? 1).clamp(1, 20).toInt(),
    speedKmh: _double(json['speedKmh']) ?? 0,
  );
}

class Workout {
  const Workout({
    required this.id,
    required this.name,
    required this.exercises,
  });

  final String id;
  final String name;
  final List<Exercise> exercises;

  Workout copyWith({String? name, List<Exercise>? exercises}) => Workout(
    id: id,
    name: name ?? this.name,
    exercises: exercises ?? this.exercises,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'exercises': exercises.map((exercise) => exercise.toJson()).toList(),
  };

  factory Workout.fromJson(
    Map<String, dynamic> json, {
    String fallbackId = 'workout',
  }) {
    final id = _text(json['id']) ?? fallbackId;
    return Workout(
      id: id,
      name: _text(json['name']) ?? 'Meu treino',
      exercises: [
        for (final (index, exercise) in _maps(json['exercises']).indexed)
          Exercise.fromJson(exercise, fallbackId: '$id-e${index + 1}'),
      ],
    );
  }
}

Iterable<String> muscleGroupsFromFocus(String focus) sync* {
  for (final group in focus.split(RegExp(r'[·,/;]'))) {
    final label = group.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
    if (label.isEmpty || label == 'geral' || label == 'grupo muscular') {
      continue;
    }
    yield label;
  }
}

/// A confirmed set, not a copy of the current training plan. Null metrics
/// mean that the user marked the exercise as done without recording a value.
class PerformedSet {
  const PerformedSet({
    required this.exerciseId,
    required this.name,
    required this.focus,
    required this.ordinal,
    required this.timed,
    this.measured = false,
    this.weight,
    this.reps,
    this.seconds,
    this.speed,
  });

  final String exerciseId, name, focus;
  final int ordinal;
  final bool timed;

  /// Older snapshots could copy values from the plan.
  final bool measured;
  bool get hasValues =>
      weight != null || reps != null || seconds != null || speed != null;
  final double? weight, speed;
  final int? reps, seconds;

  Map<String, Object?> toJson() => {
    'exerciseId': exerciseId,
    'name': name,
    'focus': focus,
    'ordinal': ordinal,
    'timed': timed,
    if (measured) 'measured': true,
    if (weight != null) 'weight': weight,
    if (reps != null) 'reps': reps,
    if (seconds != null) 'seconds': seconds,
    if (speed != null) 'speed': speed,
  };

  static bool valid(Object? value) {
    if (value is! Map) return false;
    bool positiveInt(Object? n) => n is int && n > 0;
    bool nonnegativeInt(Object? n) => n is int && n >= 0;
    bool nonnegative(Object? n) => n is num && n.isFinite && n >= 0;
    return value['exerciseId'] is String &&
        (value['exerciseId'] as String).trim().isNotEmpty &&
        value['name'] is String &&
        value['focus'] is String &&
        positiveInt(value['ordinal']) &&
        value['timed'] is bool &&
        (value['measured'] == null || value['measured'] is bool) &&
        (value['weight'] == null || nonnegative(value['weight'])) &&
        (value['reps'] == null || nonnegativeInt(value['reps'])) &&
        (value['seconds'] == null || nonnegativeInt(value['seconds'])) &&
        (value['speed'] == null || nonnegative(value['speed'])) &&
        (value['timed'] == true
            ? value['weight'] == null && value['reps'] == null
            : value['seconds'] == null && value['speed'] == null);
  }

  factory PerformedSet.fromJson(Map<String, dynamic> json) {
    if (!valid(json)) throw const FormatException('Série realizada inválida.');
    return PerformedSet(
      exerciseId: json['exerciseId'] as String,
      name: json['name'] as String,
      focus: json['focus'] as String,
      ordinal: json['ordinal'] as int,
      timed: json['timed'] as bool,
      measured: json['measured'] == true,
      weight: _double(json['weight']),
      reps: json['reps'] as int?,
      seconds: json['seconds'] as int?,
      speed: _double(json['speed']),
    );
  }

  static String identity(Map item) =>
      jsonEncode([item['exerciseId'], item['timed'], item['ordinal']]);

  static bool validList(Object? raw) {
    if (raw is! List) return false;
    final identities = <String>{};
    return raw.every(
      (item) => valid(item) && identities.add(identity(item as Map)),
    );
  }

  static List<PerformedSet>? read(Object? raw) {
    if (raw is! List) return null;
    final identities = <String>{};
    return [
      for (final item in raw)
        if (valid(item) && identities.add(identity(item as Map)))
          PerformedSet.fromJson(Map<String, dynamic>.from(item)),
    ];
  }
}

class WeeklyPlanSnapshot {
  const WeeklyPlanSnapshot({required this.days, required this.groups});
  final List<int> days;
  final List<String> groups;

  Map<String, Object?> toJson() => {'days': days, 'groups': groups};

  static bool valid(Object? raw) {
    if (raw is! Map) return false;
    final days = raw['days'];
    final groups = raw['groups'];
    return days is List &&
        days.every((day) => day is int && day >= 1 && day <= 7) &&
        days.toSet().length == days.length &&
        groups is List &&
        groups.every((group) => group is String && group.trim().isNotEmpty) &&
        groups.toSet().length == groups.length;
  }

  static WeeklyPlanSnapshot? read(Object? raw) {
    if (!valid(raw)) return null;
    final map = raw as Map;
    return WeeklyPlanSnapshot(
      days: (map['days'] as List).cast<int>().toList(),
      groups: (map['groups'] as List).cast<String>().toList(),
    );
  }
}

class WorkoutRecord {
  const WorkoutRecord({
    required this.name,
    required this.date,
    required this.minutes,
    this.id,
    this.muscleGroups,
    this.rating,
    this.workoutId,
    this.performedExercises,
    this.performedSets,
    this.weeklyPlan,
    this.completedWorkout = false,
  });

  final String name;
  final DateTime date;
  final int minutes;
  final String? id;
  final List<String>? muscleGroups;
  final WorkoutRating? rating;
  final String? workoutId;
  final List<String>? performedExercises;
  final List<PerformedSet>? performedSets;
  final WeeklyPlanSnapshot? weeklyPlan;
  final bool completedWorkout;

  String ratingLabel(GenderPreference preference) =>
      rating?.describe(preference) ?? 'Sem avaliação';

  Map<String, Object?> toJson() => {
    'name': name,
    'date': date.toIso8601String(),
    'minutes': minutes,
    if (id != null) 'id': id,
    if (muscleGroups != null) 'muscleGroups': muscleGroups,
    if (rating != null) 'rating': rating!.name,
    if (workoutId != null) 'workoutId': workoutId,
    if (performedExercises != null) 'performedExercises': performedExercises,
    if (performedSets != null)
      'performedSets': performedSets!.map((set) => set.toJson()).toList(),
    if (weeklyPlan != null) 'weeklyPlan': weeklyPlan!.toJson(),
    'completedWorkout': completedWorkout,
  };

  /// Returns null when the record has no readable date: without it the
  /// record cannot be placed in the history.
  static WorkoutRecord? tryFromJson(Map<String, dynamic> json) {
    final date = DateTime.tryParse(_text(json['date']) ?? '');
    if (date == null) return null;
    return WorkoutRecord(
      name: _text(json['name']) ?? 'Treino',
      date: date,
      minutes: math.max(0, _int(json['minutes']) ?? 0),
      id: _text(json['id']),
      muscleGroups: _texts(json['muscleGroups']),
      rating: WorkoutRating.values.asNameMap()[json['rating']],
      workoutId: _text(json['workoutId']),
      performedExercises: _texts(json['performedExercises']),
      performedSets: PerformedSet.read(json['performedSets']),
      weeklyPlan: WeeklyPlanSnapshot.read(json['weeklyPlan']),
      completedWorkout: json['completedWorkout'] == true,
    );
  }

  factory WorkoutRecord.fromJson(Map<String, dynamic> json) =>
      tryFromJson(json) ??
      (throw const FormatException('Registro de treino sem data válida.'));
}

class TrainingData {
  const TrainingData({
    required this.workouts,
    required this.history,
    this.paymentDue,
    this.paymentDay,
    this.monthlyAmount = 0,
  });

  final List<Workout> workouts;
  final List<WorkoutRecord> history;
  final DateTime? paymentDue;
  final int? paymentDay;
  final double monthlyAmount;

  DateTime? get nextPaymentDue {
    final due = paymentDue;
    if (due == null) return null;
    final day = paymentDay ?? due.day;
    final lastDay = DateTime(due.year, due.month + 2, 0).day;
    return DateTime(due.year, due.month + 1, day > lastDay ? lastDay : day);
  }

  Workout? get nextWorkout {
    if (workouts.isEmpty) return null;
    if (history.isEmpty) return workouts.first;
    final latest = history.reduce((a, b) => b.date.isAfter(a.date) ? b : a);
    final index = workouts.indexWhere(
      (workout) => latest.workoutId != null
          ? workout.id == latest.workoutId
          : workout.name == latest.name,
    );
    return workouts[(index + 1) % workouts.length];
  }

  String encode() => jsonEncode({
    'version': 1,
    'workouts': workouts.map((workout) => workout.toJson()).toList(),
    'history': history.map((record) => record.toJson()).toList(),
    'paymentDue': paymentDue?.toIso8601String(),
    if (paymentDay != null) 'paymentDay': paymentDay,
    'monthlyAmount': monthlyAmount,
  });

  factory TrainingData.decode(String source) => decodeReport(source).data;

  /// Decodes as much as possible. [skipped] counts workouts, exercises and
  /// records that could not be read, so the caller can keep a copy of the
  /// original text before anything overwrites it.
  static ({TrainingData data, int skipped}) decodeReport(String source) {
    final json = jsonDecode(source);
    if (json is! Map<String, dynamic>) {
      throw const FormatException('Dados de treino em formato inesperado.');
    }
    var skipped = 0;
    int countSkipped(Object? list, int kept) {
      final total = list is List ? list.length : 0;
      return total - kept;
    }

    final rawWorkouts = json['workouts'];
    final workouts = [
      for (final (index, workout) in _maps(rawWorkouts).indexed)
        Workout.fromJson(workout, fallbackId: 'w${index + 1}'),
    ];
    skipped += countSkipped(rawWorkouts, workouts.length);
    for (final (index, workout) in _maps(rawWorkouts).indexed) {
      skipped += countSkipped(
        workout['exercises'],
        workouts[index].exercises.length,
      );
    }
    final rawHistory = json['history'];
    final history = [
      for (final record in _maps(rawHistory))
        ?WorkoutRecord.tryFromJson(record),
    ];
    skipped += countSkipped(rawHistory, history.length);
    for (final row in _maps(rawHistory)) {
      final rawSets = row['performedSets'];
      if (rawSets != null && !PerformedSet.validList(rawSets)) {
        skipped++;
      }
      final rawPlan = row['weeklyPlan'];
      if (rawPlan != null && !WeeklyPlanSnapshot.valid(rawPlan)) skipped++;
    }
    final rawPaymentDay = json['paymentDay'];
    return (
      data: TrainingData(
        workouts: workouts,
        history: history,
        paymentDue: DateTime.tryParse(_text(json['paymentDue']) ?? ''),
        paymentDay:
            rawPaymentDay is int && rawPaymentDay >= 1 && rawPaymentDay <= 31
            ? rawPaymentDay
            : null,
        monthlyAmount: _double(json['monthlyAmount']) ?? 0,
      ),
      skipped: skipped,
    );
  }
}

List<Workout> starterWorkouts() => const [
  Workout(
    id: 'A',
    name: 'Treino A',
    exercises: [
      Exercise(
        id: 'a1',
        name: 'Agachamento sumô',
        focus: 'Coxas · glúteos',
        sets: 3,
        reps: 12,
        weight: 10,
      ),
      Exercise(
        id: 'a2',
        name: 'Elevação pélvica',
        focus: 'Glúteos',
        sets: 3,
        reps: 12,
        weight: 20,
      ),
      Exercise(
        id: 'a3',
        name: 'Cadeira abdutora',
        focus: 'Glúteos',
        sets: 3,
        reps: 15,
        weight: 20,
      ),
    ],
  ),
];
