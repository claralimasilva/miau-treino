import 'package:flutter_test/flutter_test.dart';
import 'package:miau_treino/models.dart';
import 'package:miau_treino/widget_snapshot.dart';

void main() {
  const workout = Workout(
    id: 'w',
    name: 'Treino A',
    exercises: [
      Exercise(id: 'a', name: 'Agachamento', focus: 'Pernas', sets: 3),
      Exercise(id: 'b', name: 'Esteira', focus: 'Cardio', durationSeconds: 60),
    ],
  );

  test('widget uses real exercise completion and the same rest deadline', () {
    final deadline = DateTime.utc(2026, 12, 16, 12);
    final state = workoutWidgetSnapshot(
      workout,
      completed: [3, 0],
      restEndsAt: deadline,
    );
    expect(state['done'], 1);
    expect(state['total'], 2);
    expect(state['deadline'], deadline.millisecondsSinceEpoch);
    expect(state['afterRestIndex'], 1);
    expect(state['afterRest'], 'Próximo: Esteira');
  });

  test(
    'widget projects actual series progress separately from prescription',
    () {
      final state = workoutWidgetSnapshot(workout, completed: [1, 0]);
      final rows = (state['rows'] as List).cast<Map<String, Object?>>();
      expect(rows.first['completedSets'], 1);
      expect(rows.first['totalSets'], 3);
      expect(rows.first['done'], false);
      expect(rows.last['completedSets'], 0);
      expect(rows.last['totalSets'], 1);
    },
  );

  test('rest between sets stays on the current exercise', () {
    final state = workoutWidgetSnapshot(
      workout,
      completed: [1, 0],
      restEndsAt: DateTime.utc(2026, 12, 16),
    );
    expect(state['afterRestIndex'], 0);
    expect(state['afterRest'], 'Próxima: série 2');
    expect(state['done'], 0);
  });

  test('last rest does not invent another exercise', () {
    final state = workoutWidgetSnapshot(
      workout,
      completed: [3, 1],
      restEndsAt: DateTime.utc(2026, 12, 16),
    );
    expect(state['afterRestIndex'], isNull);
    expect(state['afterRest'], 'Fim do treino');
  });
}
