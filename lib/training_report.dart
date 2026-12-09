import 'package:intl/intl.dart';

import 'models.dart';

class TrainingReport {
  TrainingReport(TrainingData data, {required DateTime now})
    : records = List.unmodifiable(data.history),
      today = _day(now),
      muscleCounts = _muscleCounts(data.workouts);

  final List<WorkoutRecord> records;
  final DateTime today;
  final Map<String, int> muscleCounts;

  late final weekStart = DateTime(today.year, today.month, today.day - 6);
  late final dailyCounts = List<int>.unmodifiable(_dailyCounts());
  late final weekCount = dailyCounts.fold(0, (sum, count) => sum + count);
  late final monthCount = records.where((record) {
    final date = record.date.toLocal();
    return date.year == today.year && date.month == today.month;
  }).length;
  late final totalMinutes = records.fold(0, (sum, item) => sum + item.minutes);
  late final averageMinutes = records.isEmpty
      ? 0
      : (totalMinutes / records.length).round();

  late final String periodLabel = _periodLabel();

  List<int> _dailyCounts() {
    final days = List.generate(7, (index) => weekDay(index));
    final counts = List.filled(days.length, 0);
    for (final record in records) {
      final index = days.indexOf(_day(record.date));
      if (index >= 0) counts[index]++;
    }
    return counts;
  }

  DateTime weekDay(int index) =>
      DateTime(weekStart.year, weekStart.month, weekStart.day + index);

  String _periodLabel() {
    if (records.isEmpty) return 'Histórico completo (sem sessões)';
    var first = records.first.date;
    var last = first;
    for (final record in records) {
      if (record.date.isBefore(first)) first = record.date;
      if (record.date.isAfter(last)) last = record.date;
    }
    final format = DateFormat('dd/MM/yyyy');
    return '${format.format(first.toLocal())} a ${format.format(last.toLocal())}';
  }

  static DateTime _day(DateTime value) {
    final date = value.toLocal();
    return DateTime(date.year, date.month, date.day);
  }
}

Map<String, int> _muscleCounts(List<Workout> workouts) {
  final counts = <String, int>{};
  for (final workout in workouts) {
    for (final exercise in workout.exercises) {
      for (final raw in exercise.focus.split(RegExp(r'[·,/;]'))) {
        final label = raw.trim();
        if (label.isEmpty || label.toLowerCase() == 'geral') continue;
        final normalized = label[0].toUpperCase() + label.substring(1);
        counts.update(normalized, (count) => count + 1, ifAbsent: () => 1);
      }
    }
  }
  final entries = counts.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  return Map.unmodifiable(Map.fromEntries(entries));
}

String formatReportMinutes(int minutes) {
  if (minutes < 60) return '${minutes}m';
  final hours = minutes ~/ 60;
  final remainder = minutes % 60;
  return remainder == 0 ? '${hours}h' : '${hours}h ${remainder}m';
}
