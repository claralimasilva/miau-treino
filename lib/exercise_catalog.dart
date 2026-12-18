typedef ExerciseName = ({String name, String focus, int durationSeconds});

const _byGroup = <String, List<String>>{
  'Coxas · glúteos': [
    'Agachamento livre',
    'Agachamento frontal',
    'Agachamento sumô',
    'Agachamento goblet',
    'Agachamento com halter',
    'Agachamento no Smith',
    'Agachamento no hack',
    'Agachamento com cinto (belt squat)',
    'Agachamento no banco',
    'Agachamento unilateral',
    'Agachamento búlgaro',
    'Afundo',
    'Afundo reverso',
    'Afundo lateral',
    'Passada',
    'Subida no banco (step-up)',
    'Leg press 45°',
    'Leg press horizontal',
    'Leg press vertical',
    'Leg press unilateral',
  ],
  'Quadríceps': [
    'Cadeira extensora',
    'Cadeira extensora unilateral',
    'Agachamento isométrico na parede',
  ],
  'Posteriores de coxa': [
    'Mesa flexora',
    'Mesa flexora unilateral',
    'Cadeira flexora',
    'Cadeira flexora unilateral',
    'Flexora em pé',
    'Stiff com barra',
    'Stiff com halteres',
    'Levantamento terra romeno',
    'Stiff unilateral',
    'Flexão nórdica',
    'Bom-dia com barra',
  ],
  'Glúteos': [
    'Cadeira abdutora',
    'Abdução de quadril na polia',
    'Abdução com miniband',
    'Abdução deitada de lado',
    'Caminhada lateral com miniband',
    'Elevação pélvica',
    'Elevação pélvica com barra (hip thrust)',
    'Elevação pélvica no Smith',
    'Elevação pélvica na máquina',
    'Elevação pélvica unilateral',
    'Ponte de glúteos no chão',
    'Coice na polia (glúteo no cabo)',
    'Glúteo quatro apoios',
    'Glúteo na máquina',
    'Pull-through na polia',
  ],
  'Adutores': ['Cadeira adutora', 'Adução de quadril na polia'],
  'Panturrilhas': [
    'Panturrilha em pé na máquina',
    'Panturrilha no Smith',
    'Panturrilha sentada (sóleo)',
    'Panturrilha no leg press',
    'Panturrilha unilateral',
    'Panturrilha em pé com halteres',
  ],
  'Peito · tríceps': [
    'Supino reto com barra',
    'Supino reto com halteres',
    'Supino inclinado com barra',
    'Supino inclinado com halteres',
    'Supino declinado com barra',
    'Supino declinado com halteres',
    'Supino na máquina',
    'Supino articulado',
    'Supino no Smith',
    'Flexão de braços',
    'Flexão inclinada',
    'Flexão declinada',
    'Mergulho nas paralelas',
  ],
  'Peito': [
    'Crucifixo reto com halteres',
    'Crucifixo inclinado com halteres',
    'Crucifixo na máquina (peck deck)',
    'Crossover na polia alta',
    'Crossover na polia média',
    'Crossover na polia baixa',
  ],
  'Costas · bíceps': [
    'Puxada frontal aberta',
    'Puxada frontal supinada',
    'Puxada frontal com triângulo',
    'Puxada unilateral na polia',
    'Barra fixa pronada',
    'Barra fixa supinada',
    'Barra fixa neutra',
    'Barra fixa assistida (graviton)',
    'Remada baixa com triângulo',
    'Remada baixa aberta',
    'Remada curvada com barra',
    'Remada curvada supinada',
    'Remada unilateral com halter (serrote)',
    'Remada unilateral na polia',
    'Remada cavalinho',
    'Remada na máquina',
    'Remada apoiada no banco',
    'Remada invertida',
    'Remada alta na máquina',
  ],
  'Costas': [
    'Pulldown com braços estendidos',
    'Pullover com halter',
    'Extensão lombar no banco romano',
    'Superman',
  ],
  'Costas · pernas': [
    'Levantamento terra convencional',
    'Levantamento terra sumô',
  ],
  'Ombros': [
    'Desenvolvimento com halteres',
    'Desenvolvimento militar com barra',
    'Desenvolvimento na máquina',
    'Desenvolvimento no Smith',
    'Desenvolvimento Arnold',
    'Elevação lateral com halteres',
    'Elevação lateral na polia',
    'Elevação lateral na máquina',
    'Elevação frontal com halteres',
    'Elevação frontal na polia',
    'Crucifixo inverso com halteres',
    'Crucifixo inverso na máquina',
    'Crucifixo inverso na polia',
    'Face pull na polia',
    'Remada alta com barra',
  ],
  'Trapézio': ['Encolhimento com halteres', 'Encolhimento com barra'],
  'Bíceps': [
    'Rosca direta com barra reta',
    'Rosca direta com barra W',
    'Rosca direta na polia',
    'Rosca alternada com halteres',
    'Rosca simultânea com halteres',
    'Rosca martelo com halteres',
    'Rosca martelo na polia',
    'Rosca Scott com barra W',
    'Rosca Scott na máquina',
    'Rosca concentrada',
    'Rosca inclinada com halteres',
    'Rosca inversa',
  ],
  'Tríceps': [
    'Tríceps na polia com corda',
    'Tríceps na polia com barra',
    'Tríceps unilateral na polia',
    'Tríceps testa com barra W',
    'Tríceps testa com halteres',
    'Tríceps francês com halter',
    'Tríceps francês na polia',
    'Tríceps coice com halter',
    'Mergulho no banco',
    'Supino fechado',
  ],
  'Antebraços': [
    'Rosca de punho',
    'Rosca de punho inversa',
    'Caminhada do fazendeiro',
  ],
  'Abdômen': [
    'Abdominal tradicional',
    'Abdominal com os pés elevados',
    'Abdominal na bola suíça',
    'Abdominal na polia alta',
    'Abdominal com anilha',
    'Abdominal declinado',
    'Abdominal na máquina',
    'Abdominal na polia',
    'Abdominal bicicleta',
    'Abdominal infra',
    'Abdominal oblíquo',
    'Elevação de pernas deitada',
    'Elevação de joelhos suspensa',
    'Elevação de pernas na barra',
    'Prancha frontal',
    'Prancha lateral',
    'Prancha com toque no ombro',
    'Roda abdominal',
    'Rotação russa',
    'Press Pallof na polia',
    'Dead bug',
    'Bird dog',
  ],
  'Cardio': [
    'Caminhada na esteira',
    'Corrida na esteira',
    'Esteira inclinada',
    'Bicicleta ergométrica vertical',
    'Bicicleta ergométrica horizontal',
    'Bicicleta de spinning',
    'Elíptico',
    'Escada ergométrica',
    'Remo ergométrico',
    'Air bike',
    'Pular corda',
    'Polichinelo',
  ],
  'Corpo inteiro': [
    'Burpee',
    'Escalador (mountain climber)',
    'Swing com kettlebell',
    'Arremesso de bola na parede (wall ball)',
    'Corda naval',
    'Salto na caixa',
    'Agachamento com desenvolvimento (thruster)',
  ],
};

int suggestedTimedSets(String name) => switch (name) {
  'Agachamento isométrico na parede' ||
  'Prancha frontal' ||
  'Prancha lateral' ||
  'Prancha com toque no ombro' => 3,
  _ => 1,
};

int _suggestedDuration(String name, String focus) => switch (name) {
  'Agachamento isométrico na parede' ||
  'Prancha frontal' ||
  'Prancha lateral' ||
  'Prancha com toque no ombro' ||
  'Escalador (mountain climber)' ||
  'Corda naval' => 30,
  'Caminhada do fazendeiro' || 'Pular corda' || 'Polichinelo' => 60,
  _ => focus == 'Cardio' ? 600 : 0,
};

String _normalize(String value) {
  const accented = 'áàâãéêíóôõúüç';
  const plain = 'aaaaeeiooouuc';
  return value.toLowerCase().replaceAllMapped(
    RegExp('[$accented]'),
    (match) => plain[accented.indexOf(match[0]!)],
  );
}

/// Search and picker hierarchy are presentation only. Stored workout records
/// still use the original name, focus and suggested duration.
class ExerciseCatalogGroup {
  const ExerciseCatalogGroup(this.focus, this.families, this.unclassified);
  final String focus;
  final List<ExerciseCatalogFamily> families;
  final List<ExerciseName> unclassified;

  int get count => families.fold(
    unclassified.length,
    (count, family) => count + family.entries.length,
  );
}

class ExerciseCatalogFamily {
  const ExerciseCatalogFamily(this.id, this.label, this.entries, this.aliases);
  final String id, label;
  final List<ExerciseName> entries;
  final List<String> aliases;
}

typedef _FamilySpec = ({
  String id,
  String label,
  List<String> names,
  bool exact,
  List<String> aliases,
});

const _familySpecs = <String, List<_FamilySpec>>{
  'Abdômen': [
    (
      id: 'abs-supra',
      label: 'Supra',
      exact: true,
      names: [
        'Abdominal tradicional',
        'Abdominal com os pés elevados',
        'Abdominal na bola suíça',
        'Abdominal na polia alta',
        'Abdominal com anilha',
        'Abdominal declinado',
      ],
      aliases: ['crunch', 'abdominal supra', 'abdômen superior'],
    ),
    (
      id: 'abs-infra',
      label: 'Infra',
      exact: true,
      names: [
        'Abdominal infra',
        'Elevação de pernas deitada',
        'Elevação de joelhos suspensa',
        'Elevação de pernas na barra',
      ],
      aliases: ['abdômen inferior'],
    ),
    (
      id: 'abs-obliquo',
      label: 'Oblíquo',
      exact: true,
      names: ['Abdominal oblíquo', 'Abdominal bicicleta', 'Rotação russa'],
      aliases: ['torção abdominal'],
    ),
  ],
  'Coxas · glúteos': [
    (
      id: 'squat',
      label: 'Agachamentos',
      exact: false,
      names: ['Agachamento'],
      aliases: ['squat'],
    ),
    (
      id: 'lunge',
      label: 'Afundos e passadas',
      exact: false,
      names: ['Afundo', 'Passada'],
      aliases: ['lunge'],
    ),
    (
      id: 'leg-press',
      label: 'Leg press',
      exact: false,
      names: ['Leg press'],
      aliases: [],
    ),
  ],
  'Posteriores de coxa': [
    (
      id: 'leg-curl',
      label: 'Flexoras',
      exact: false,
      names: ['Mesa flexora', 'Cadeira flexora', 'Flexora'],
      aliases: ['leg curl'],
    ),
    (
      id: 'hip-hinge',
      label: 'Stiff e terra romeno',
      exact: false,
      names: ['Stiff', 'Levantamento terra romeno'],
      aliases: [],
    ),
  ],
  'Glúteos': [
    (
      id: 'hip-abduction',
      label: 'Abdução de quadril',
      exact: false,
      names: ['Cadeira abdutora', 'Abdução'],
      aliases: [],
    ),
    (
      id: 'hip-thrust',
      label: 'Elevação pélvica e ponte',
      exact: false,
      names: ['Elevação pélvica', 'Ponte de glúteos'],
      aliases: ['hip thrust'],
    ),
  ],
  'Peito · tríceps': [
    (
      id: 'bench-press',
      label: 'Supinos',
      exact: false,
      names: ['Supino'],
      aliases: ['bench press'],
    ),
    (
      id: 'push-up',
      label: 'Flexões',
      exact: false,
      names: ['Flexão'],
      aliases: ['push up'],
    ),
  ],
  'Peito': [
    (
      id: 'chest-fly',
      label: 'Crucifixos',
      exact: false,
      names: ['Crucifixo'],
      aliases: [],
    ),
    (
      id: 'crossover',
      label: 'Crossover',
      exact: false,
      names: ['Crossover'],
      aliases: [],
    ),
  ],
  'Costas · bíceps': [
    (
      id: 'lat-pulldown',
      label: 'Puxadas',
      exact: false,
      names: ['Puxada'],
      aliases: [],
    ),
    (
      id: 'pull-up',
      label: 'Barra fixa',
      exact: false,
      names: ['Barra fixa'],
      aliases: ['pull up'],
    ),
    (id: 'row', label: 'Remadas', exact: false, names: ['Remada'], aliases: []),
  ],
  'Ombros': [
    (
      id: 'shoulder-press',
      label: 'Desenvolvimento',
      exact: false,
      names: ['Desenvolvimento'],
      aliases: [],
    ),
    (
      id: 'shoulder-raise',
      label: 'Elevações',
      exact: false,
      names: ['Elevação'],
      aliases: [],
    ),
    (
      id: 'rear-fly',
      label: 'Crucifixo inverso',
      exact: false,
      names: ['Crucifixo inverso'],
      aliases: [],
    ),
  ],
  'Bíceps': [
    (
      id: 'straight-curl',
      label: 'Rosca direta',
      exact: false,
      names: ['Rosca direta'],
      aliases: [],
    ),
    (
      id: 'hammer-curl',
      label: 'Rosca martelo',
      exact: false,
      names: ['Rosca martelo'],
      aliases: [],
    ),
    (
      id: 'preacher-curl',
      label: 'Rosca Scott',
      exact: false,
      names: ['Rosca Scott'],
      aliases: [],
    ),
  ],
  'Tríceps': [
    (
      id: 'triceps-cable',
      label: 'Extensão na polia',
      exact: false,
      names: ['Tríceps na polia', 'Tríceps unilateral na polia'],
      aliases: [],
    ),
    (
      id: 'skull-crusher',
      label: 'Tríceps testa',
      exact: false,
      names: ['Tríceps testa'],
      aliases: [],
    ),
    (
      id: 'overhead-extension',
      label: 'Tríceps francês',
      exact: false,
      names: ['Tríceps francês'],
      aliases: [],
    ),
  ],
  'Cardio': [
    (
      id: 'treadmill',
      label: 'Esteira',
      exact: true,
      names: [
        'Caminhada na esteira',
        'Corrida na esteira',
        'Esteira inclinada',
      ],
      aliases: [],
    ),
    (
      id: 'bike',
      label: 'Bicicletas',
      exact: false,
      names: ['Bicicleta', 'Air bike'],
      aliases: [],
    ),
  ],
};

ExerciseCatalogGroup _buildGroup(String focus, List<String> names) {
  final remaining = {
    for (final name in names)
      name: (
        name: name,
        focus: focus,
        durationSeconds: _suggestedDuration(name, focus),
      ),
  };
  final families = <ExerciseCatalogFamily>[];
  for (final spec in _familySpecs[focus] ?? const <_FamilySpec>[]) {
    final members = [
      for (final name in remaining.keys)
        if (spec.names.any(
          (candidate) =>
              name == candidate ||
              (!spec.exact && name.startsWith('$candidate ')),
        ))
          name,
    ];
    if (members.length < 2) continue;
    families.add(
      ExerciseCatalogFamily(
        spec.id,
        spec.label,
        List.unmodifiable([
          for (final name in members) remaining.remove(name)!,
        ]),
        spec.aliases,
      ),
    );
  }
  return ExerciseCatalogGroup(
    focus,
    List.unmodifiable(families),
    List.unmodifiable(remaining.values),
  );
}

final exerciseCatalogGroups = List<ExerciseCatalogGroup>.unmodifiable([
  for (final group in _byGroup.entries) _buildGroup(group.key, group.value),
]);

const _exerciseAliases = <String, List<String>>{
  'Cadeira extensora': ['banco extensor'],
};

typedef _IndexedExercise = ({ExerciseName exercise, String search});

_IndexedExercise _index(
  ExerciseName exercise, [
  ExerciseCatalogFamily? family,
]) => (
  exercise: exercise,
  search: _normalize(
    [
      exercise.name,
      exercise.focus,
      ...?_exerciseAliases[exercise.name],
      if (family != null) ...[family.label, ...family.aliases],
    ].join(' '),
  ),
);

final _exerciseIndex =
    [
      for (final group in exerciseCatalogGroups) ...[
        for (final family in group.families)
          for (final exercise in family.entries) _index(exercise, family),
        for (final exercise in group.unclassified) _index(exercise),
      ],
    ]..sort(
      (a, b) =>
          _normalize(a.exercise.name).compareTo(_normalize(b.exercise.name)),
    );

List<ExerciseName> searchExerciseCatalog(String query) {
  final search = _normalize(query.trim());
  if (search.isEmpty) return const [];
  final words = search.split(RegExp(r'\s+'));
  return [
    for (final entry in _exerciseIndex)
      if (words.every(entry.search.contains)) entry.exercise,
  ];
}
