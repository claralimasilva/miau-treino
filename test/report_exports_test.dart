import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:miau_treino/models.dart';
import 'package:miau_treino/report_exports.dart';
import 'package:miau_treino/training_report.dart';
import 'package:miau_treino/training_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final today = DateTime(2026, 12, 9, 8, 30);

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
    expect(csv, startsWith('Treino;Data;Horário;Duração (minutos)\r\n'));
    expect(
      csv,
      contains(
        '"'
        "'"
        '  =1+1";09/12/2026;08:30;9\r\n',
      ),
    );
    expect(csv, contains('"Glúteos; ""A""";09/12/2026;08:30;23\r\n'));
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
    await store.deleteRecordAt(0);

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
