// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:miau_treino/achievements_screen.dart';
import 'package:miau_treino/main.dart';
import 'package:miau_treino/models.dart';
import 'package:miau_treino/training_report.dart';
import 'package:shared_preferences/shared_preferences.dart';

TrainingData _fixture(int count) => TrainingData(
  workouts: starterWorkouts(),
  history: [
    for (var i = 0; i < count; i++)
      WorkoutRecord(
        id: 'session-$i',
        name: 'Sessão $i',
        date: DateTime(2026, 12, 15).subtract(Duration(days: i)),
        minutes: 30,
        performedExercises: const ['Agachamento'],
      ),
  ],
);

void main() {
  test('histórico extenso mantém totais e medalhas', () async {
    await initializeDateFormatting('pt_BR');
    final data = _fixture(3000);
    final timer = Stopwatch()..start();
    final report = TrainingReport(data, now: DateTime(2026, 12, 15));
    expect(report.records.length, 3000);
    expect(report.totalMinutes, 90000);
    final reportUs = timer.elapsedMicroseconds;
    timer.reset();
    final awards = buildAchievements(data, now: DateTime(2026, 12, 15));
    expect(awards.firstWhere((a) => a.id == 'count:500').unlocked, isTrue);
    expect(awards.firstWhere((a) => a.id == 'hours:50').unlocked, isTrue);
    // Print relative measurements, not a flaky machine-specific threshold.
    debugPrint(
      'MIAU_BENCHMARK sessions=3000 report_us=$reportUs awards_us=${timer.elapsedMicroseconds}',
    );
  });

  testWidgets(
    'histórico longo constrói apenas cartões próximos da área visível',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'miau_treino_data_v1': _fixture(500).encode(),
        'miau_treino_name_prompted_v1': true,
        'miau_notifications_offered': true,
        'miau_automatic_updates_enabled': false,
      });
      await initializeDateFormatting('pt_BR');
      await tester.pumpWidget(const MiauTreinoApp());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Histórico').last);
      await tester.pumpAndSettle();
      expect(find.text('Sessão 0'), findsOneWidget);
      expect(find.text('Sessão 499'), findsNothing);
      expect(
        find.byTooltip('Excluir registro').evaluate().length,
        lessThan(30),
      );
      await tester.scrollUntilVisible(
        find.text('Sessão 20'),
        350,
        maxScrolls: 25,
      );
      expect(find.text('Sessão 20'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
