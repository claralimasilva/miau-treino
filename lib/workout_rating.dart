enum GenderPreference {
  undefined('Não definido'),
  woman('Mulher'),
  man('Homem'),
  nonbinary('Pessoa não binária');

  const GenderPreference(this.label);
  final String label;
}

enum WorkoutEnergy {
  high('Energia alta'),
  medium('Energia média'),
  low('Energia baixa');

  const WorkoutEnergy(this.label);
  final String label;
}

enum WorkoutRating {
  sofa(
    WorkoutEnergy.high,
    'Hoje eu tava com força pra arrastar o sofá. Com as garras.',
  ),
  curtain(WorkoutEnergy.high, 'Hoje eu subi até no topo da cortina.'),
  dumbbell(WorkoutEnergy.high, 'Hoje o halter virou brinquedo de gato.'),
  stretch(
    WorkoutEnergy.medium,
    'Hoje eu fui no ritmo de um gato se espreguiçando.',
  ),
  purr(
    WorkoutEnergy.medium,
    'Hoje eu fiz minhas séries e ainda sobrou energia pra um ronronado.',
  ),
  paws(WorkoutEnergy.medium, 'Hoje eu fui de patinha em patinha até terminar.'),
  laser(WorkoutEnergy.low, 'Hoje até o ponteiro laser ficou pra amanhã.'),
  mat(WorkoutEnergy.low, 'Hoje eu vim pelo treino e fiquei pelo tapetinho.'),
  box(WorkoutEnergy.low, 'Hoje meu único plano era caber numa caixa.');

  const WorkoutRating(this.energy, this.phrase);
  final WorkoutEnergy energy;
  final String phrase;

  String describe(GenderPreference preference) {
    final firstPerson = switch (preference) {
      GenderPreference.woman =>
        'Hoje eu tava forte e animada pra arrastar o sofá. Com as garras.',
      GenderPreference.man =>
        'Hoje eu tava forte e animado pra arrastar o sofá. Com as garras.',
      _ => phrase,
    };
    return this == sofa ? firstPerson : phrase;
  }
}
