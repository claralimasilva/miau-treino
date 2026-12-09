// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'models.dart';
import 'training_store.dart';

const _reportPink = Color(0xFFD84678);
const _reportInk = Color(0xFF302630);
const _reportSoft = Color(0xFFFFE8EF);

class ReportsScreen extends StatelessWidget {
  const ReportsScreen({required this.store, super.key});

  final TrainingStore store;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: store,
    builder: (context, _) {
      final records = store.data.history;
      final workouts = store.data.workouts;
      final today = DateUtils.dateOnly(DateTime.now());
      final weekStart = today.subtract(const Duration(days: 6));
      final weekRecords = records.where((record) {
        final date = DateUtils.dateOnly(record.date);
        return !date.isBefore(weekStart) && !date.isAfter(today);
      }).toList();
      final monthRecords = records.where(
        (record) =>
            record.date.year == today.year && record.date.month == today.month,
      );
      final totalMinutes = records.fold<int>(
        0,
        (total, record) => total + record.minutes,
      );
      final averageMinutes = records.isEmpty
          ? 0
          : (totalMinutes / records.length).round();
      final dailyCounts = List.generate(7, (index) {
        final date = weekStart.add(Duration(days: index));
        return records
            .where((record) => DateUtils.isSameDay(record.date, date))
            .length;
      });
      final muscles = _muscleCounts(workouts);

      return Scaffold(
        appBar: AppBar(
          title: const Text('Relatórios'),
          backgroundColor: _reportPink,
          foregroundColor: Colors.white,
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 28),
          children: [
            const Text(
              'Sua evolução',
              style: TextStyle(
                color: _reportInk,
                fontSize: 25,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Um retrato da sua consistência e das fichas que você montou.',
              style: TextStyle(color: _reportInk.withValues(alpha: 0.65)),
            ),
            const SizedBox(height: 18),
            if (records.isEmpty) ...[
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: _reportSoft),
                ),
                child: const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.insights_rounded, color: _reportPink, size: 28),
                    SizedBox(height: 10),
                    Text(
                      'Seus relatórios começam no primeiro treino',
                      style: TextStyle(
                        color: _reportInk,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    SizedBox(height: 6),
                    Text(
                      'Conclua uma sessão para acompanhar quantos treinos fez e quanto tempo dedicou.',
                      style: TextStyle(color: _reportInk, height: 1.4),
                    ),
                  ],
                ),
              ),
            ] else ...[
              Row(
                children: [
                  Expanded(
                    child: _ReportMetric(
                      icon: Icons.fitness_center_rounded,
                      label: 'Este mês',
                      value: '${monthRecords.length}',
                      detail: monthRecords.length == 1 ? 'treino' : 'treinos',
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _ReportMetric(
                      icon: Icons.timer_outlined,
                      label: 'Tempo total',
                      value: _formatMinutes(totalMinutes),
                      detail:
                          'média ${_formatMinutes(averageMinutes)} por treino',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              _ReportPanel(
                title: 'Últimos 7 dias',
                caption:
                    '${weekRecords.length} ${weekRecords.length == 1 ? 'treino' : 'treinos'} concluídos',
                child: _WeeklyBars(values: dailyCounts, start: weekStart),
              ),
            ],
            const SizedBox(height: 14),
            _ReportPanel(
              title: 'Grupos musculares',
              caption: 'Com base nos exercícios das suas fichas salvas.',
              child: muscles.isEmpty
                  ? const Text(
                      'Adicione grupos musculares aos seus exercícios para ver essa análise.',
                      style: TextStyle(color: _reportInk, height: 1.4),
                    )
                  : Column(
                      children: muscles.entries
                          .take(6)
                          .map(
                            (entry) => Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: _MuscleRow(
                                name: entry.key,
                                count: entry.value,
                                maximum: muscles.values.reduce(
                                  (a, b) => a > b ? a : b,
                                ),
                              ),
                            ),
                          )
                          .toList(),
                    ),
            ),
            const SizedBox(height: 12),
            Text(
              'Os relatórios usam o histórico e as fichas armazenados neste aparelho.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                color: _reportInk.withValues(alpha: 0.56),
              ),
            ),
          ],
        ),
      );
    },
  );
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
  return {for (final entry in entries) entry.key: entry.value};
}

String _formatMinutes(int minutes) {
  if (minutes < 60) return '${minutes}m';
  final hours = minutes ~/ 60;
  final remainder = minutes % 60;
  return remainder == 0 ? '${hours}h' : '${hours}h ${remainder}m';
}

class _ReportMetric extends StatelessWidget {
  const _ReportMetric({
    required this.icon,
    required this.label,
    required this.value,
    required this.detail,
  });

  final IconData icon;
  final String label;
  final String value;
  final String detail;

  @override
  Widget build(BuildContext context) => Container(
    height: 132,
    padding: const EdgeInsets.all(15),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: _reportSoft),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: _reportPink, size: 20),
        const Spacer(),
        Text(
          label,
          style: TextStyle(
            color: _reportInk.withValues(alpha: 0.64),
            fontSize: 12,
          ),
        ),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: _reportInk,
            fontSize: 22,
            fontWeight: FontWeight.w800,
          ),
        ),
        Text(
          detail,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: _reportInk.withValues(alpha: 0.58),
            fontSize: 10,
          ),
        ),
      ],
    ),
  );
}

class _ReportPanel extends StatelessWidget {
  const _ReportPanel({
    required this.title,
    required this.caption,
    required this.child,
  });

  final String title;
  final String caption;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(17),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(22),
      border: Border.all(color: _reportSoft),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            color: _reportInk,
            fontSize: 16,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          caption,
          style: TextStyle(
            color: _reportInk.withValues(alpha: 0.58),
            fontSize: 12,
          ),
        ),
        const SizedBox(height: 18),
        child,
      ],
    ),
  );
}

class _WeeklyBars extends StatelessWidget {
  const _WeeklyBars({required this.values, required this.start});

  final List<int> values;
  final DateTime start;

  @override
  Widget build(BuildContext context) {
    final maxValue = values.fold<int>(
      0,
      (max, value) => value > max ? value : max,
    );
    return SizedBox(
      height: 128,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: List.generate(values.length, (index) {
          final date = start.add(Duration(days: index));
          final count = values[index];
          final barHeight = maxValue == 0
              ? 4.0
              : (count / maxValue * 76).clamp(4.0, 76.0).toDouble();
          return Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Text(
                  '$count',
                  style: const TextStyle(
                    color: _reportPink,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 5),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 240),
                  height: barHeight,
                  width: 20,
                  decoration: BoxDecoration(
                    color: count == 0 ? _reportSoft : _reportPink,
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                const SizedBox(height: 7),
                Text(
                  DateFormat.E('pt_BR').format(date),
                  style: TextStyle(
                    color: _reportInk.withValues(alpha: 0.58),
                    fontSize: 10,
                  ),
                ),
              ],
            ),
          );
        }),
      ),
    );
  }
}

class _MuscleRow extends StatelessWidget {
  const _MuscleRow({
    required this.name,
    required this.count,
    required this.maximum,
  });

  final String name;
  final int count;
  final int maximum;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      SizedBox(
        width: 104,
        child: Text(
          name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: _reportInk,
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      const SizedBox(width: 8),
      Expanded(
        child: ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: count / maximum,
            minHeight: 8,
            color: _reportPink,
            backgroundColor: _reportSoft,
          ),
        ),
      ),
      const SizedBox(width: 8),
      Text(
        '$count',
        style: const TextStyle(
          color: _reportInk,
          fontSize: 12,
          fontWeight: FontWeight.w800,
        ),
      ),
    ],
  );
}
