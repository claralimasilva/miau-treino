import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:miau_treino/models.dart';
import 'package:miau_treino/report_exports.dart';
import 'package:miau_treino/training_report.dart';
import 'package:miau_treino/workout_attendance.dart';

const mondayToThursday = [1, 2, 3, 4];

void main() {
  test('seg a qui: falta apenas segunda, sexta a domingo são descanso', () {
    final report = TrainingReport(
      TrainingData(
        workouts: const [],
        history: [
          for (var day = 15; day <= 17; day++)
            WorkoutRecord(
              name: 'A',
              date: DateTime(2026, 12, day, 20),
              minutes: 30,
            ),
        ],
      ),
      now: DateTime(2026, 12, 21),
      attendance: const WorkoutAttendance(
        plans: {'2026-12-14': mondayToThursday},
      ),
    );
    expect(report.absentDays, ['2026-12-14']);
    expect(report.records, hasLength(3));
    for (var day = 18; day <= 20; day++) {
      expect(report.attendanceDays['2026-12-$day'], WorkoutDayStatus.rest);
    }
    expect(report.attendanceDays['2026-12-13'], isNull);
    expect(report.attendanceDays['2026-12-21'], isNull);
  });

  test(
    'uma falta por data, treino realizado prevalece e a correção persiste',
    () {
      const plans = {'2026-12-14': mondayToThursday};
      final store = WorkoutAttendance.fromJson({
        'plans': plans,
        'decisions': {
          '2026-12-14': true,
          '2026-12-15': false,
          '2026-12-17': true,
        },
      });
      final report = TrainingReport(
        TrainingData(
          workouts: const [],
          history: [
            WorkoutRecord(
              name: 'A',
              date: DateTime(2026, 12, 17, 20),
              minutes: 30,
            ),
            WorkoutRecord(
              name: 'B',
              date: DateTime(2026, 12, 17, 21),
              minutes: 30,
            ),
          ],
        ),
        now: DateTime(2026, 12, 17),
        attendance: store,
      );
      expect(report.absentDays, ['2026-12-16', '2026-12-14']);
      expect(report.records, hasLength(2));
      expect(report.attendanceDays['2026-12-15'], WorkoutDayStatus.corrected);
      expect(report.attendanceDays['2026-12-17'], WorkoutDayStatus.trained);
    },
  );

  test('mudanças de dias e pausa mantêm a programação de datas passadas', () {
    final plans = WorkoutAttendance.revise(
      plans: const {'2026-12-14': mondayToThursday},
      now: DateTime(2026, 12, 17, 19),
      previousMinute: 18 * 60,
      minute: 20 * 60,
      days: [5],
    );
    expect(plans, {
      '2026-12-14': mondayToThursday,
      '2026-12-18': [5],
    });
    final paused = WorkoutAttendance.revise(
      plans: plans,
      now: DateTime(2026, 12, 19, 12),
      previousMinute: 20 * 60,
      minute: null,
      days: [5],
    );
    final report = TrainingReport(
      const TrainingData(workouts: [], history: []),
      now: DateTime(2026, 12, 28),
      attendance: WorkoutAttendance(plans: paused),
    );
    expect(report.absentDays, [
      '2026-12-18',
      '2026-12-17',
      '2026-12-16',
      '2026-12-15',
      '2026-12-14',
    ]);
    expect(report.attendanceDays['2026-12-25'], isNull);
  });

  test(
    'identidade civil preserva o dia enviado, inclusive aviso na véspera',
    () {
      const attendance = WorkoutAttendance(decisions: {'2027-01-01': true});
      final data = const TrainingData(workouts: [], history: []);
      final previousEvening = TrainingReport(
        data,
        now: DateTime(2026, 12, 31, 23, 30),
        attendance: attendance,
      );
      expect(previousEvening.absentDays, isEmpty);
      expect(previousEvening.upcomingAbsences, ['2027-01-01']);
      final afterMidnight = TrainingReport(
        data,
        now: DateTime(2027, 1, 1, 0, 1),
        period: TrainingPeriod.month,
        attendance: attendance,
      );
      expect(afterMidnight.absentDays, ['2027-01-01']);
      expect(workoutDayKey(parseWorkoutDay('2027-01-01')!), '2027-01-01');
      expect(parseWorkoutDay('2026-02-30'), isNull);
      final instant = DateTime.parse('2027-01-01T00:30:00-03:00');
      expect(instant, DateTime.utc(2027, 1, 1, 3, 30));
      expect(
        workoutDayKey(instant.toLocal()),
        workoutDayKey(DateTime(2027, 1, 1)),
      );
    },
  );

  test('duas mudanças no mesmo dia não retiram um treino já planejado', () {
    final first = WorkoutAttendance.revise(
      plans: const {
        '2026-12-14': [1, 2],
      },
      now: DateTime(2026, 12, 14, 10),
      previousMinute: 8 * 60,
      minute: 18 * 60,
      days: const [1, 2],
    );
    expect(first, {
      '2026-12-14': [1, 2],
      '2026-12-15': [1, 2],
    });
    final second = WorkoutAttendance.revise(
      plans: first,
      now: DateTime(2026, 12, 14, 11),
      previousMinute: 18 * 60,
      minute: 18 * 60,
      days: const [3],
    );
    expect(second, {
      '2026-12-14': [1, 2],
      '2026-12-15': [3],
    });
    final attendance = WorkoutAttendance(plans: second);
    expect(attendance.plannedOn('2026-12-14'), isTrue);
    expect(attendance.plannedOn('2026-12-15'), isFalse);
    expect(
      attendance.daysThrough(
        today: DateTime(2026, 12, 15),
        trainedDays: {},
      )['2026-12-14'],
      WorkoutDayStatus.absent,
    );
  });

  test('lembrete obsoleto não transforma descanso em falta', () {
    const attendance = WorkoutAttendance(
      plans: {
        '2026-12-14': [1],
      },
      decisions: {
        '2026-12-14': true,
        '2026-12-15': true,
        '2026-12-16': false,
        '2026-12-17': true,
      },
    );
    final report = TrainingReport(
      const TrainingData(workouts: [], history: []),
      now: DateTime(2026, 12, 17),
      attendance: attendance,
    );
    expect(report.absentDays, ['2026-12-14']);
    expect(report.attendanceDays['2026-12-15'], WorkoutDayStatus.rest);
    expect(report.attendanceDays['2026-12-16'], WorkoutDayStatus.rest);
    expect(report.attendanceDays['2026-12-17'], isNull);
    final previous = TrainingReport(
      const TrainingData(workouts: [], history: []),
      now: DateTime(2026, 12, 16),
      attendance: attendance,
    );
    expect(previous.upcomingAbsences, isEmpty);
  });

  test('dias antes da ativação tardia e de dados antigos não viram falta', () {
    final data = const TrainingData(workouts: [], history: []);
    final plans = WorkoutAttendance.revise(
      plans: const {},
      now: DateTime(2026, 12, 14, 20),
      previousMinute: null,
      minute: 18 * 60,
      days: mondayToThursday,
    );
    final report = TrainingReport(
      data,
      now: DateTime(2026, 12, 16),
      attendance: WorkoutAttendance(plans: plans),
    );
    expect(report.absentDays, ['2026-12-15']);
    expect(
      TrainingReport(data, now: DateTime(2026, 12, 16)).absentDays,
      isEmpty,
    );
  });

  test('CSV e PDF compartilham as faltas filtradas do relatório', () async {
    final report = TrainingReport(
      const TrainingData(workouts: [], history: []),
      now: DateTime(2027, 1, 2),
      period: TrainingPeriod.month,
      attendance: const WorkoutAttendance(
        decisions: {
          '2026-12-31': true,
          '2027-01-01': true,
          '2027-01-02': false,
        },
      ),
    );
    final csv = utf8.decode(buildReportCsv(report));
    expect(csv, contains('Faltas em dias planejados;1'));
    expect(csv, contains('Faltou;01/01/2027'));
    expect(csv, isNot(contains('31/12/2026')));
    expect(
      ascii.decode((await buildReportPdf(report)).take(5).toList()),
      '%PDF-',
    );
  });
}
