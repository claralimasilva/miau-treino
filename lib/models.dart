import 'dart:convert';

import 'workout_rating.dart';

class Exercise {
  const Exercise({
    required this.id,
    required this.name,
    required this.focus,
    this.catalogId,
    this.sets = 3,
    this.reps = 12,
    this.weight = 0,
    this.restSeconds = 60,
  });

  final String id;
  final String name;
  final String focus;
  final String? catalogId;
  final int sets;
  final int reps;
  final double weight;
  final int restSeconds;

  Exercise copyWith({
    String? name,
    String? focus,
    int? sets,
    int? reps,
    double? weight,
    int? restSeconds,
  }) => Exercise(
    id: id,
    name: name ?? this.name,
    focus: focus ?? this.focus,
    catalogId: name == null || name == this.name ? catalogId : null,
    sets: sets ?? this.sets,
    reps: reps ?? this.reps,
    weight: weight ?? this.weight,
    restSeconds: restSeconds ?? this.restSeconds,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'focus': focus,
    'catalogId': catalogId,
    'sets': sets,
    'reps': reps,
    'weight': weight,
    'restSeconds': restSeconds,
  };

  factory Exercise.fromJson(Map<String, dynamic> json) => Exercise(
    id:
        json['id'] as String? ??
        DateTime.now().microsecondsSinceEpoch.toString(),
    name: json['name'] as String? ?? 'Exercício',
    focus: json['focus'] as String? ?? 'Geral',
    catalogId: json.containsKey('catalogId')
        ? json['catalogId'] as String?
        : switch ((json['id'], json['name'])) {
            ('a1', 'Agachamento sumô') => 'sumo_squat',
            ('a2', 'Elevação pélvica') => 'glute_bridge',
            ('a3', 'Cadeira abdutora') => 'cadeira_abdutora',
            _ => null,
          },
    sets: (json['sets'] as num?)?.toInt() ?? 3,
    reps: (json['reps'] as num?)?.toInt() ?? 12,
    weight: (json['weight'] as num?)?.toDouble() ?? 0,
    restSeconds: (json['restSeconds'] as num?)?.toInt() ?? 60,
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
  });

  final String name;
  final DateTime date;
  final int minutes;
  final List<String>? muscleGroups;
  final WorkoutRating? rating;

  String ratingLabel(GenderPreference preference) =>
      rating?.describe(preference) ?? 'Sem avaliação';

  Map<String, Object?> toJson() => {
    'name': name,
    'date': date.toIso8601String(),
    'minutes': minutes,
    if (muscleGroups != null) 'muscleGroups': muscleGroups,
    if (rating != null) 'rating': rating!.name,
  };

  factory WorkoutRecord.fromJson(Map<String, dynamic> json) => WorkoutRecord(
    name: json['name'] as String? ?? 'Treino',
    date: DateTime.tryParse(json['date'] as String? ?? '') ?? DateTime.now(),
    minutes: (json['minutes'] as num?)?.toInt() ?? 0,
    muscleGroups: (json['muscleGroups'] as List<dynamic>?)?.cast<String>(),
    rating: WorkoutRating.values.asNameMap()[json['rating']],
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
        catalogId: 'sumo_squat',
        focus: 'Coxas · glúteos',
        sets: 3,
        reps: 12,
        weight: 10,
      ),
      Exercise(
        id: 'a2',
        name: 'Elevação pélvica',
        catalogId: 'glute_bridge',
        focus: 'Glúteos',
        sets: 3,
        reps: 12,
        weight: 20,
      ),
      Exercise(
        id: 'a3',
        name: 'Cadeira abdutora',
        catalogId: 'cadeira_abdutora',
        focus: 'Glúteos',
        sets: 3,
        reps: 15,
        weight: 20,
      ),
    ],
  ),
];
