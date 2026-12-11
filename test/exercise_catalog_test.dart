import 'package:flutter_test/flutter_test.dart';
import 'package:miau_treino/exercise_catalog.dart';
import 'package:miau_treino/models.dart';

void main() {
  test('o vínculo com o catálogo sobrevive ao backup e ao ajuste de carga', () {
    final exercise = starterWorkouts().first.exercises.first;
    final saved = Exercise.fromJson(exercise.copyWith(weight: 15).toJson());
    expect(catalogExercise(saved.catalogId)?.name, 'Agachamento sumô');
    expect(saved.weight, 15);
  });

  test('fichas antigas recuperam as mídias dos exercícios de exemplo', () {
    final old = Exercise.fromJson({
      'id': 'a3',
      'name': 'Cadeira abdutora',
      'focus': 'Glúteos',
    });
    expect(catalogExercise(old.catalogId)?.animated, isFalse);
  });

  test('exercícios personalizados não herdam uma mídia pelo nome', () {
    const custom = Exercise(
      id: 'meu-exercicio',
      name: 'Agachamento sumô',
      focus: 'Coxas',
    );
    expect(
      catalogExercise(Exercise.fromJson(custom.toJson()).catalogId),
      isNull,
    );
  });
}
