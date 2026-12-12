import 'dart:convert';

import 'workout_rating.dart';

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

  factory Exercise.fromJson(Map<String, dynamic> json) => Exercise(
    id:
        json['id'] as String? ??
        DateTime.now().microsecondsSinceEpoch.toString(),
    name: json['name'] as String? ?? 'Exercício',
    focus: json['focus'] as String? ?? 'Geral',
    sets: (json['sets'] as num?)?.toInt() ?? 3,
    reps: (json['reps'] as num?)?.toInt() ?? 12,
    weight: (json['weight'] as num?)?.toDouble() ?? 0,
    restSeconds: (json['restSeconds'] as num?)?.toInt() ?? 60,
    durationSeconds: (json['durationSeconds'] as num?)?.toInt() ?? 0,
    timedSets: ((json['timedSets'] as num?)?.toInt() ?? 1).clamp(1, 20).toInt(),
    speedKmh: (json['speedKmh'] as num?)?.toDouble() ?? 0,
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

  factory Workout.fromJson(Map<String, dynamic> json) => Workout(
    id:
        json['id'] as String? ??
        DateTime.now().microsecondsSinceEpoch.toString(),
    name: json['name'] as String? ?? 'Meu treino',
    exercises: (json['exercises'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(Exercise.fromJson)
        .toList(),
  );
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

class WorkoutRecord {
  const WorkoutRecord({
    required this.name,
    required this.date,
    required this.minutes,
    this.muscleGroups,
    this.rating,
    this.workoutId,
    this.performedExercises,
    this.completedWorkout = false,
  });

  final String name;
  final DateTime date;
  final int minutes;
  final List<String>? muscleGroups;
  final WorkoutRating? rating;
  final String? workoutId;
  final List<String>? performedExercises;
  final bool completedWorkout;

  String ratingLabel(GenderPreference preference) =>
      rating?.describe(preference) ?? 'Sem avaliação';

  Map<String, Object?> toJson() => {
    'name': name,
    'date': date.toIso8601String(),
    'minutes': minutes,
    if (muscleGroups != null) 'muscleGroups': muscleGroups,
    if (rating != null) 'rating': rating!.name,
    if (workoutId != null) 'workoutId': workoutId,
    if (performedExercises != null) 'performedExercises': performedExercises,
    'completedWorkout': completedWorkout,
  };

  factory WorkoutRecord.fromJson(Map<String, dynamic> json) => WorkoutRecord(
    name: json['name'] as String? ?? 'Treino',
    date: DateTime.tryParse(json['date'] as String? ?? '') ?? DateTime.now(),
    minutes: (json['minutes'] as num?)?.toInt() ?? 0,
    muscleGroups: (json['muscleGroups'] as List<dynamic>?)?.cast<String>(),
    rating: WorkoutRating.values.asNameMap()[json['rating']],
    workoutId: json['workoutId'] as String?,
    performedExercises: (json['performedExercises'] as List<dynamic>?)
        ?.cast<String>(),
    completedWorkout: json['completedWorkout'] == true,
  );
}

class TrainingData {
  const TrainingData({
    required this.workouts,
    required this.history,
    this.paymentDue,
    this.monthlyAmount = 0,
  });

  final List<Workout> workouts;
  final List<WorkoutRecord> history;
  final DateTime? paymentDue;
  final double monthlyAmount;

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
    'monthlyAmount': monthlyAmount,
  });

  factory TrainingData.decode(String source) {
    final json = jsonDecode(source) as Map<String, dynamic>;
    return TrainingData(
      workouts: (json['workouts'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(Workout.fromJson)
          .toList(),
      history: (json['history'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(WorkoutRecord.fromJson)
          .toList(),
      paymentDue: DateTime.tryParse(json['paymentDue'] as String? ?? ''),
      monthlyAmount: (json['monthlyAmount'] as num?)?.toDouble() ?? 0,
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
