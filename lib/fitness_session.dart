const samsungHealthOrigin = 'com.sec.android.app.shealth';

class FitnessSession {
  const FitnessSession._({
    required this.id,
    required this.origin,
    required this.exerciseType,
    required this.start,
    required this.end,
  });

  final String id;
  final String origin;
  final int exerciseType;
  final DateTime start;
  final DateTime end;

  Duration get duration => end.difference(start);

  // Use the SDK exercise type, never free-text titles, notes or device metadata.
  String get label => switch (exerciseType) {
    8 => 'Ciclismo',
    9 => 'Bicicleta ergométrica',
    11 => 'Boxe',
    13 => 'Calistenia',
    16 => 'Dança',
    25 => 'Elíptico',
    26 => 'Aula de exercícios',
    36 => 'HIIT',
    37 => 'Trilha',
    44 => 'Artes marciais',
    48 => 'Pilates',
    53 => 'Remo',
    54 => 'Remo ergométrico',
    56 => 'Corrida',
    57 => 'Corrida na esteira',
    64 => 'Futebol',
    68 => 'Subida de escadas',
    69 => 'Simulador de escadas',
    70 || 81 => 'Musculação',
    71 => 'Alongamento',
    73 || 74 => 'Natação',
    76 => 'Tênis',
    78 => 'Vôlei',
    79 => 'Caminhada',
    83 => 'Yoga',
    _ => 'Outro exercício',
  };

  String get sourceLabel => 'Samsung Health';

  static FitnessSession? parse(Object? value, {required DateTime now}) {
    if (value is! Map) return null;
    final id = value['id'];
    final origin = value['origin'];
    final type = value['exerciseType'];
    final startMs = value['startMs'];
    final endMs = value['endMs'];
    if (id is! String ||
        id.trim().isEmpty ||
        id.length > 512 ||
        origin != samsungHealthOrigin ||
        type is! int ||
        type < 0 ||
        type == 33 ||
        startMs is! int ||
        endMs is! int ||
        startMs <
            now.subtract(const Duration(days: 7)).millisecondsSinceEpoch ||
        endMs > now.millisecondsSinceEpoch ||
        endMs - startMs < 60000) {
      return null;
    }
    return FitnessSession._(
      id: id,
      origin: samsungHealthOrigin,
      exerciseType: type,
      start: DateTime.fromMillisecondsSinceEpoch(startMs, isUtc: true),
      end: DateTime.fromMillisecondsSinceEpoch(endMs, isUtc: true),
    );
  }

  static List<FitnessSession> parseAll(
    List<Object?> records, {
    required DateTime now,
  }) {
    final byId = <String, FitnessSession>{};
    for (final record in records) {
      final session = parse(record, now: now);
      if (session != null) byId[session.id] = session;
    }
    return List.unmodifiable(
      byId.values.toList()..sort((a, b) => b.end.compareTo(a.end)),
    );
  }
}
