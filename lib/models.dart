import 'dart:convert';

class Exercise {
  const Exercise({
    required this.id,
    required this.name,
    required this.focus,
    this.sets = 3,
    this.reps = 12,
    this.weight = 0,
    this.restSeconds = 60,
  });

  final String id;
  final String name;
  final String focus;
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
    sets: sets ?? this.sets,
    reps: reps ?? this.reps,
    weight: weight ?? this.weight,
    restSeconds: restSeconds ?? this.restSeconds,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'focus': focus,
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

class WorkoutRecord {
  const WorkoutRecord({
    required this.name,
    required this.date,
    required this.minutes,
  });

  final String name;
  final DateTime date;
  final int minutes;

  Map<String, Object?> toJson() => {
    'name': name,
    'date': date.toIso8601String(),
    'minutes': minutes,
  };

  factory WorkoutRecord.fromJson(Map<String, dynamic> json) => WorkoutRecord(
    name: json['name'] as String? ?? 'Treino',
    date: DateTime.tryParse(json['date'] as String? ?? '') ?? DateTime.now(),
    minutes: (json['minutes'] as num?)?.toInt() ?? 0,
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
  Workout(
    id: 'B',
    name: 'Treino B',
    exercises: [
      Exercise(
        id: 'b1',
        name: 'Puxada frontal',
        focus: 'Costas · braços',
        sets: 3,
        reps: 12,
        weight: 15,
      ),
      Exercise(
        id: 'b2',
        name: 'Remada baixa',
        focus: 'Costas',
        sets: 3,
        reps: 12,
        weight: 15,
      ),
      Exercise(
        id: 'b3',
        name: 'Rosca direta',
        focus: 'Braços',
        sets: 3,
        reps: 10,
        weight: 5,
      ),
    ],
  ),
  Workout(
    id: 'C',
    name: 'Treino C',
    exercises: [
      Exercise(
        id: 'c1',
        name: 'Leg press',
        focus: 'Coxas · glúteos',
        sets: 3,
        reps: 12,
        weight: 40,
      ),
      Exercise(
        id: 'c2',
        name: 'Mesa flexora',
        focus: 'Posterior · panturrilha',
        sets: 3,
        reps: 12,
        weight: 15,
      ),
      Exercise(
        id: 'c3',
        name: 'Esteira',
        focus: 'Cardio',
        sets: 1,
        reps: 15,
        weight: 0,
        restSeconds: 30,
      ),
    ],
  ),
];
