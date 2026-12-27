import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:miau_treino/models.dart';
import 'package:miau_treino/performed_set_history.dart';
import 'package:miau_treino/report_exports.dart';
import 'package:miau_treino/training_report.dart';
import 'package:miau_treino/training_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final today = DateTime(2026, 12, 9, 8, 30);

  test('carga real segue IDs e data, inclusive após renomear', () {
    WorkoutRecord record(
      String workout,
      int day,
      String name,
      double load, {
      bool measured = true,
      String exerciseId = 'ex',
    }) => WorkoutRecord(
      workoutId: workout,
      name: 'Ficha',
      date: DateTime(2026, 12, day),
      minutes: 20,
      performedSets: [
        PerformedSet(
          exerciseId: exerciseId,
          name: name,
          focus: '',
          ordinal: 1,
          timed: false,
          weight: load,
          measured: measured,
        ),
      ],
    );
    final history = [
      record('ficha', 4, 'Nome antigo', 8.25),
      record('ficha', 5, 'Nome novo', 0),
      record('ficha', 6, 'Nome novo', 12, measured: false),
      record('outra', 7, 'Nome novo', 13),
      record('ficha', 7, 'Nome novo', 14, exerciseId: 'outro'),
      record('ficha', 10, 'Nome novo', 15),
    ];
    final last = latestMeasuredLoad(
      history,
      workoutId: 'ficha',
      exerciseId: 'ex',
      before: today,
    )!;
    expect(last.set.weight, 0);
    expect(last.record.date.day, 5);
  });

  test('cronômetro registra parcial, zero e ausência', () {
    final deadline = today.add(const Duration(seconds: 30));
    int? measured(DateTime completed, [DateTime? end]) => measuredTimedSeconds(
      deadline: end,
      completedAt: completed,
      plannedSeconds: 30,
    );
    expect(measured(today, deadline), 0);
    expect(measured(today.add(const Duration(seconds: 7)), deadline), 7);
    expect(measured(deadline.add(const Duration(seconds: 3)), deadline), 30);
    expect(measured(today), isNull);
  });

  test('exporta séries filtradas, legados e PDF paginado', () async {
    final data = TrainingData(
      workouts: const [],
      history: [
        WorkoutRecord(id: 'legacy', name: 'Antiga', date: today, minutes: 20),
        WorkoutRecord(
          id: 'outside',
          workoutId: 'ficha',
          name: 'Fora',
          date: today.subtract(const Duration(days: 8)),
          minutes: 20,
          performedSets: const [
            PerformedSet(
              exerciseId: 'ex',
              name: 'Antigo',
              focus: '',
              ordinal: 1,
              timed: false,
              weight: 42,
            ),
          ],
        ),
        WorkoutRecord(
          id: 'real',
          workoutId: 'ficha',
          name: 'Ficha',
          date: today,
          minutes: 20,
          performedSets: [
            for (var ordinal = 1; ordinal <= 90; ordinal++)
              PerformedSet(
                exerciseId: 'ex',
                name: '=Nome novo',
                focus: '',
                ordinal: ordinal,
                timed: false,
                measured: true,
                reps: 0,
                weight: ordinal == 1 ? 8.25 : null,
              ),
            const PerformedSet(
              exerciseId: 'bike',
              name: 'Bike',
              focus: '',
              ordinal: 1,
              timed: true,
              measured: true,
              seconds: 7,
              speed: 0,
            ),
          ],
        ),
      ],
    );
    final report = TrainingReport(
      TrainingData.decode(data.encode()),
      now: today,
      period: TrainingPeriod.week,
    );
    final rows = report.setsForExercise(('ficha', 'ex'));
    expect(rows, hasLength(90));
    expect(report.records, hasLength(2));
    final csv = utf8.decode(buildSetReportCsv(rows));
    expect(csv, contains('";1;Repetições;8,25;0;;'));
    expect(csv, contains('";2;Repetições;;0;;'));
    expect(csv, contains("\"'=Nome novo\""));
    expect(csv, isNot(contains('outside')));
    expect(csv, isNot(contains('Bike')));
    final timedCsv = utf8.decode(
      buildSetReportCsv(report.setsForExercise(('ficha', 'bike'))),
    );
    expect(timedCsv, contains(';Tempo;;;7;0,0;'));
    final detailed = utf8.decode(
      buildSetReportCsv(
        TrainingReport(data, now: today).setsForExercise(('ficha', 'ex')),
      ),
    );
    expect(detailed, contains('Legado (origem não confirmada)'));
    final pdf = latin1.decode(
      await buildSetReportPdf(rows, periodLabel: report.periodLabel),
    );
    expect(pdf, startsWith('%PDF'));
    expect(RegExp(r'/Type\s*/Page\b').allMatches(pdf).length, greaterThan(1));
  });

  test('exporta duração e velocidade sem séries para exercício por tempo', () {
    const data = TrainingData(
      workouts: [
        Workout(
          id: 'cardio',
          name: 'Cardio',
          exercises: [
            Exercise(
              id: 'esteira',
              name: 'Esteira',
              focus: 'Cardio',
              durationSeconds: 600,
              speedKmh: 8.5,
            ),
          ],
        ),
      ],
      history: [],
    );
    final plan = WorkoutPlanReport(data);
    final csv = utf8.decode(buildPlanCsv(plan));
    expect(plan.setCount, 0);
    expect(csv, contains('"Esteira";"Cardio";;;;;600;8,5'));
  });

  test('grupos treinados são deduplicados e preservados no histórico', () {
    final data = TrainingData(
      workouts: [],
      history: [
        WorkoutRecord(
          name: 'Parcial',
          date: today,
          minutes: 10,
          muscleGroups: muscleGroupsFromFocus('Glúteos · Coxas').toList(),
        ),
        WorkoutRecord(
          name: 'Segundo treino',
          date: today,
          minutes: 15,
          muscleGroups: muscleGroupsFromFocus('GLÚTEOS / Geral').toList(),
        ),
        WorkoutRecord(name: 'Sessão antiga', date: today, minutes: 20),
        WorkoutRecord(
          name: 'Fora do período',
          date: DateTime(2026, 11, 8),
          minutes: 20,
          muscleGroups: ['braços'],
        ),
      ],
    );
    final report = TrainingReport(
      TrainingData.decode(data.encode()),
      now: today,
      period: TrainingPeriod.week,
    );

    expect(report.trainedMuscleGroupCount, 2);
    expect(report.trainedMuscleGroupSummary, '2 (parcial)');
    expect(
      utf8.decode(buildReportCsv(report)),
      contains('Grupos musculares treinados no período;2 (parcial)'),
    );
  });

  test('CSV conserva acentos, escapa nomes e protege fórmulas', () {
    final report = TrainingReport(
      TrainingData(
        workouts: [],
        history: [
          WorkoutRecord(name: '  =1+1', date: today, minutes: 9),
          WorkoutRecord(name: 'Glúteos; "A"', date: today, minutes: 23),
        ],
      ),
      now: today,
    );
    final bytes = buildReportCsv(report);
    expect(bytes.take(3), [0xef, 0xbb, 0xbf]);
    final csv = utf8.decode(bytes);
    expect(
      csv,
      startsWith('Treino;Data;Horário;Duração (minutos);Avaliação\r\n'),
    );
    expect(
      csv,
      contains(
        '"'
        "'"
        '  =1+1";09/12/2026;08:30;9;"Sem avaliação"\r\n',
      ),
    );
    expect(
      csv,
      contains('"Glúteos; ""A""";09/12/2026;08:30;23;"Sem avaliação"\r\n'),
    );
  });

  test('sessão excluída não entra nos totais ou no CSV após reabrir', () async {
    SharedPreferences.setMockInitialValues({});
    final store = TrainingStore();
    addTearDown(store.dispose);
    await store.load();
    await store.addRecord(
      WorkoutRecord(name: 'Mantido', date: today, minutes: 20),
    );
    await store.addRecord(
      WorkoutRecord(name: 'Removido', date: today, minutes: 40),
    );
    await store.deleteRecord(store.data.history.first);

    final reopened = TrainingStore();
    addTearDown(reopened.dispose);
    await reopened.load();
    final report = TrainingReport(reopened.data, now: today);
    final csv = utf8.decode(buildReportCsv(report));

    expect(report.totalMinutes, 20);
    expect(report.averageMinutes, 20);
    expect(report.monthCount, 1);
    expect(report.weekCount, 1);
    expect(report.dailyCounts.last, 1);
    expect(csv, contains('Mantido'));
    expect(csv, isNot(contains('Removido')));
  });

  test('CSV e PDF de fichas usam somente o planejamento', () async {
    final data = TrainingData(
      workouts: [
        ...starterWorkouts(),
        const Workout(
          id: 'empty',
          name: 'Treino sem exercícios',
          exercises: [],
        ),
      ],
      history: [WorkoutRecord(name: 'Sessão antiga', date: today, minutes: 20)],
    );
    final plan = WorkoutPlanReport(data);
    final csv = utf8.decode(buildPlanCsv(plan));
    expect(plan.exerciseCount, 3);
    expect(plan.setCount, 9);
    expect(csv, contains('"Agachamento sumô";"Coxas · glúteos";3;12;10,0;60'));
    expect(csv, contains('"Treino sem exercícios";;;;;;'));
    expect(csv, isNot(contains('Sessão antiga')));
    expect(latin1.decode(await buildPlanPdf(plan)), startsWith('%PDF-'));
  });

  test('período restringe as sessões, os indicadores e a exportação', () {
    final report = TrainingReport(
      TrainingData(
        workouts: starterWorkouts(),
        history: [
          WorkoutRecord(name: 'Atual', date: today, minutes: 20),
          WorkoutRecord(
            name: 'Antigo',
            date: DateTime(2026, 12, 2, 23, 59),
            minutes: 30,
          ),
        ],
      ),
      now: today,
      period: TrainingPeriod.week,
    );
    final csv = utf8.decode(buildReportCsv(report));
    expect(report.periodLabel, '03/12/2026 a 09/12/2026');
    expect(report.records, hasLength(1));
    expect(report.totalMinutes, 20);
    expect(report.monthCount, 2);
    expect(report.weekCount, 1);
    expect(csv, contains('Atual'));
    expect(csv, isNot(contains('Antigo')));
    expect(csv, isNot(contains('Agachamento sumô')));
  });

  test('gráfico semanal inclui dias do mês anterior ao filtro', () {
    final report = TrainingReport(
      TrainingData(
        workouts: [],
        history: [
          WorkoutRecord(
            name: 'Novembro',
            date: DateTime(2026, 11, 30),
            minutes: 20,
          ),
          WorkoutRecord(
            name: 'Dezembro',
            date: DateTime(2026, 12, 1),
            minutes: 10,
          ),
        ],
      ),
      now: DateTime(2026, 12, 2),
      period: TrainingPeriod.month,
    );
    expect(report.records, hasLength(1));
    expect(report.monthCount, 1);
    expect(report.weekCount, 2);
    expect(report.totalMinutes, 10);
  });

  test('rótulos genéricos não são grupos musculares', () {
    final data = TrainingData(
      workouts: const [
        Workout(
          id: 'a',
          name: 'A',
          exercises: [
            Exercise(id: 'b', name: 'Novo', focus: 'Grupo muscular / Geral'),
            Exercise(id: 'c', name: 'Outro', focus: 'Glúteos / GLÚTEOS'),
          ],
        ),
      ],
      history: [
        WorkoutRecord(
          name: 'A',
          date: today,
          minutes: 10,
          muscleGroups: ['Grupo muscular', 'Geral', 'glúteos'],
        ),
      ],
    );
    expect(WorkoutPlanReport(data).muscleCounts, {'Glúteos': 1});
    expect(TrainingReport(data, now: today).trainedMuscleGroupCount, 1);
  });

  test('exporta relatório vazio e detalhamento em várias páginas', () async {
    final empty = TrainingReport(
      const TrainingData(workouts: [], history: []),
      now: today,
    );
    expect(utf8.decode(buildReportCsv(empty)).trim().split('\n'), hasLength(1));
    final emptyPdf = latin1.decode(await buildReportPdf(empty));
    expect(emptyPdf, startsWith('%PDF-'));
    final pages = RegExp(r'/Type\s*/Page\b');
    expect(pages.allMatches(emptyPdf), hasLength(1));

    final many = TrainingReport(
      TrainingData(
        workouts: starterWorkouts(),
        history: List.generate(
          120,
          (index) => WorkoutRecord(
            name: 'Treino de glúteos e coxas $index',
            date: DateTime(2026, 12, 9 - index, 8, 30),
            minutes: 45,
          ),
        ),
      ),
      now: today,
    );
    final pdf = latin1.decode(await buildReportPdf(many));
    expect(pages.allMatches(pdf).length, greaterThan(1));
  });
}
