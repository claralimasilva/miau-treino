import 'package:clock/clock.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:miau_treino/achievements_screen.dart';
import 'package:miau_treino/main.dart';
import 'package:miau_treino/models.dart';
import 'package:shared_preferences/shared_preferences.dart';

WorkoutRecord _record(int month, int day, {int minutes = 20}) => WorkoutRecord(
  id: '$month-$day',
  name: 'Treino A',
  date: DateTime(2026, month, day, 13),
  minutes: minutes,
);

TrainingData _data(int december) => TrainingData(
  workouts: const [],
  history: [
    for (var day = 1; day <= 4; day++) _record(10, day),
    for (var day = 1; day <= december; day++) _record(12, day),
  ],
);

void main() {
  setUpAll(() => initializeDateFormatting('pt_BR'));

  test('monthly 2 → 4 → 8 → 12 exposes one earned and one next tier', () {
    final now = DateTime(2026, 12, 22);
    for (final (count, earned, next) in [
      (2, null, 4),
      (4, 4, 8),
      (8, 8, 12),
      (12, 12, null),
    ]) {
      final raw = buildAchievements(_data(count), now: now);
      final overview = projectAchievements(raw, now: now);
      expect(overview.months.map((group) => group.month), [
        DateTime(2026, 12),
        DateTime(2026, 10),
      ]);
      expect(
        overview.months.first.medals
            .where((item) => item.familyKey == 'monthly:2026-12')
            .map((item) => item.target),
        earned == null ? isEmpty : [earned],
      );
      expect(
        overview.pending
            .where((item) => item.familyKey == 'monthly:2026-12')
            .map((item) => item.target),
        next == null ? isEmpty : [next],
      );
      final october = overview.months.last.medals.singleWhere(
        (item) => item.familyKey == 'monthly:2026-10',
      );
      expect(october.title, 'Mês miauravilhoso');
      expect(october.target, 4);
      expect(october.date, DateTime(2026, 10, 4, 13));
      if (earned != null) {
        expect(
          overview.months.first.medals
              .singleWhere((item) => item.familyKey == 'monthly:2026-12')
              .date,
          DateTime(2026, 12, earned, 13),
        );
      }
    }
  });

  test(
    'global milestone uses the record date and months remain distinct across years',
    () {
      final history = _data(8).history;
      final data = TrainingData(
        workouts: const [],
        history: [
          ...history,
          WorkoutRecord(
            name: 'Ano novo',
            date: DateTime(2027, 1, 1, 13),
            minutes: 20,
          ),
        ],
      );
      final now = DateTime(2027, 1, 3);
      final raw = buildAchievements(data, now: now);
      const general = Achievement(
        'general',
        'Mês miauravilhoso',
        'Única',
        1,
        1,
        Icons.star,
      );
      final overview = projectAchievements([...raw, general], now: now);
      expect(overview.months.map((group) => group.month), [
        DateTime(2027, 1),
        DateTime(2026, 12),
        DateTime(2026, 10),
      ]);
      final milestones = overview.months
          .expand((group) => group.medals)
          .where((award) => award.familyKey == 'workout-count');
      expect(milestones.single.id, 'count:10');
      expect(milestones.single.date, DateTime(2026, 12, 6, 13));
      expect(
        overview.pending
            .singleWhere((a) => a.familyKey == 'workout-count')
            .target,
        25,
      );
      expect(
        overview.pending
            .singleWhere((a) => a.familyKey == 'monthly:2027-1')
            .target,
        4,
      );
      expect(overview.undated, [general]);
      expect(raw.where((a) => a.id == 'count:5').single.unlocked, isTrue);
    },
  );

  test(
    'different same-name weekly awards are not collapsed into streak tiers',
    () {
      final now = DateTime(2026, 12, 22);
      final list = [
        for (var i = 1; i <= 2; i++)
          Achievement(
            'weekly:$i',
            'Rotina de gato',
            'Plano $i',
            1,
            1,
            Icons.star,
            date: DateTime(2026, 12, i),
          ),
        Achievement(
          'streak:2',
          'Rotina de gato',
          'Sequência',
          2,
          2,
          Icons.star,
          date: DateTime(2026, 12, 2),
          familyKey: 'weekly-streak',
        ),
      ];
      expect(
        projectAchievements(list, now: now).months.single.medals,
        hasLength(3),
      );
    },
  );

  test(
    'save notices preserve other awards but summarize multiple new same-family tiers',
    () {
      final now = DateTime(2026, 12, 22);
      final session = _record(12, 4, minutes: 600);
      final history = [_record(12, 1), _record(12, 2), _record(12, 3), session];
      final data = TrainingData(workouts: const [], history: history);
      final notices = achievementsUnlockedByWorkout(data, session, now: now);
      expect(
        notices.where((award) => award.familyKey == 'training-hours').single.id,
        'hours:10',
      );
      expect(
        notices
            .where((award) => award.familyKey == 'monthly:2026-12')
            .single
            .id,
        'monthly:2026-12:4',
      );
      expect(
        achievementsUnlockedByWorkout(data, _record(12, 4), now: now),
        isEmpty,
      );
      expect(
        achievementsUnlockedByWorkout(data, _record(12, 5), now: now),
        isEmpty,
      );
    },
  );

  testWidgets(
    'Hoje → Conquistas expands only the current month and shows the next tier',
    (tester) async {
      await withClock(Clock.fixed(DateTime(2026, 12, 22)), () async {
        SharedPreferences.setMockInitialValues({
          'miau_treino_data_v1': _data(8).encode(),
          'miau_treino_name_prompted_v1': true,
        });
        await tester.pumpWidget(const MiauTreinoApp());
        await tester.pumpAndSettle();
        final entry = find.text('Conquistas');
        await tester.scrollUntilVisible(entry, 200);
        await tester.pumpAndSettle();
        await tester.tap(entry.hitTestable());
        await tester.pumpAndSettle();

        final earnedDecember = find.textContaining(
          '8 dias de treino em dezembro',
        );
        final previousDecember = find.textContaining(
          '4 dias de treino em dezembro',
        );
        final earnedOctober = find.textContaining(
          '4 dias de treino em outubro',
        );
        final now = clock.now();
        final overview = projectAchievements(
          buildAchievements(_data(8), now: now),
          now: now,
        );
        expect(
          find.text('${overview.unlockedCount} medalhas desbloqueadas'),
          findsOneWidget,
        );
        expect(
          tester
              .widget<ExpansionTile>(
                find.widgetWithText(ExpansionTile, 'Dezembro 2026'),
              )
              .initiallyExpanded,
          isTrue,
        );
        expect(earnedDecember, findsOneWidget);
        expect(previousDecember, findsNothing);
        expect(earnedOctober, findsNothing);

        final october = find.text('Outubro 2026');
        await tester.scrollUntilVisible(october, 180);
        await tester.pumpAndSettle();
        await tester.tap(october.hitTestable());
        await tester.pumpAndSettle();
        expect(earnedOctober, findsOneWidget);

        final nextDecember = find.textContaining(
          '12 dias de treino em dezembro',
        );
        await tester.scrollUntilVisible(nextDecember, 200);
        await tester.pumpAndSettle();
        expect(nextDecember.hitTestable(), findsOneWidget);
        expect(find.text('8/12'), findsOneWidget);
        expect(previousDecember, findsNothing);
        expect(tester.takeException(), isNull);
      });
    },
  );
}
