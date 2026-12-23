import 'dart:ui' as ui;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';

import 'models.dart';
import 'web_card_share.dart';
import 'training_store.dart';
import 'training_theme.dart';
import 'achievement_mascot.dart';

class Achievement {
  const Achievement(
    this.id,
    this.title,
    this.description,
    this.progress,
    this.target,
    this.icon, {
    this.date,
    this.familyKey,
    this.completedDescription,
  });
  final String id, title, description;
  final int progress, target;
  final IconData icon;
  final DateTime? date;
  final String? completedDescription;
  String get earnedDescription => completedDescription ?? description;
  String get shareCaption => '$earnedDescription $title no Miau Treino. 🐾🏅';

  /// Stable progression identity; unrelated awards may share a title.
  final String? familyKey;
  bool get unlocked => progress >= target;
}

List<Achievement> buildAchievements(TrainingData data, {DateTime? now}) {
  final records = [...data.history]..sort((a, b) => a.date.compareTo(b.date));
  final awards = <Achievement>[];
  final today = (now ?? DateTime.now()).toLocal();
  final exercises = <String, WorkoutRecord>{};
  final months = <String, List<WorkoutRecord>>{};
  final names = <String, String>{};
  final identityKeys = <String, String>{};
  for (final record in records) {
    final knownNames = <String>{};
    for (final set in record.performedSets ?? const <PerformedSet>[]) {
      final name = set.name.trim().toLowerCase();
      if (name.isEmpty) continue;
      knownNames.add(name);
      final identity = '${record.workoutId ?? record.name}:${set.exerciseId}';
      final key = identityKeys.putIfAbsent(identity, () => name);
      names.putIfAbsent(key, () => set.name);
      exercises.putIfAbsent(key, () => record);
    }
    for (final name in record.performedExercises ?? const <String>[]) {
      final key = name.trim().toLowerCase();
      if (key.isEmpty || knownNames.contains(key)) continue;
      names.putIfAbsent(key, () => name);
      exercises.putIfAbsent(key, () => record);
    }
    final date = record.date.toLocal();
    months.putIfAbsent('${date.year}-${date.month}', () => []).add(record);
  }
  final currentMonth = '${today.year}-${today.month}';
  months.putIfAbsent(currentMonth, () => []);
  awards.add(
    Achievement(
      'first',
      'Primeiras patinhas',
      'Salve seu primeiro treino.',
      records.length,
      1,
      Icons.pets_rounded,
      completedDescription: 'O primeiro treino foi salvo!',
      date: records.isEmpty ? null : records.first.date,
    ),
  );
  for (final entry in exercises.entries) {
    final name = names[entry.key]!;
    awards.add(
      Achievement(
        'exercise:${entry.key}',
        'Miau, exercício novo!',
        'Primeira vez: $name',
        1,
        1,
        Icons.fitness_center_rounded,
        date: entry.value.date,
      ),
    );
  }
  for (final entry in months.entries) {
    final parts = entry.key.split('-').map(int.parse).toList();
    final label = DateFormat(
      'MMMM yyyy',
      'pt_BR',
    ).format(DateTime(parts[0], parts[1]));
    final items = entry.value;
    awards.add(
      Achievement(
        'month:${entry.key}',
        'Olá, $label!',
        'Primeiro check-in do mês.',
        items.length,
        1,
        Icons.calendar_month_rounded,
        completedDescription: 'O primeiro check-in do mês foi feito!',
        date: items.isEmpty ? null : items.first.date,
      ),
    );
    final days = <String, DateTime>{};
    for (final item in items) {
      final d = item.date.toLocal();
      days.putIfAbsent('${d.year}-${d.month}-${d.day}', () => item.date);
    }
    for (final n in [4, 8, 12]) {
      if (entry.key != currentMonth && days.length < n) continue;
      awards.add(
        Achievement(
          'monthly:${entry.key}:$n',
          'Mês miauravilhoso',
          '$n dias de treino em $label.',
          days.length,
          n,
          Icons.calendar_today_rounded,
          familyKey: 'monthly:${entry.key}',
          date: days.length >= n ? days.values.elementAt(n - 1) : null,
        ),
      );
    }
  }
  for (final n in [5, 10, 25, 50, 100, 250, 500]) {
    awards.add(
      Achievement(
        'count:$n',
        'Patinhas em movimento',
        'Complete $n treinos.',
        records.length,
        n,
        Icons.directions_run_rounded,
        completedDescription: 'Você completou $n treinos!',
        familyKey: 'workout-count',
        date: records.length >= n ? records[n - 1].date : null,
      ),
    );
  }
  for (final n in [5, 10, 25, 50]) {
    awards.add(
      Achievement(
        'variety:$n',
        'Gato explorador',
        'Realize $n exercícios diferentes.',
        exercises.length,
        n,
        Icons.explore_rounded,
        completedDescription: 'Você fez $n exercícios diferentes!',
        familyKey: 'exercise-variety',
        date: exercises.length >= n
            ? exercises.values.elementAt(n - 1).date
            : null,
      ),
    );
  }
  final completed = <String, WorkoutRecord>{};
  for (final record in records.where((r) => r.completedWorkout)) {
    completed.putIfAbsent(record.workoutId ?? record.name, () => record);
  }
  for (final entry in completed.entries) {
    awards.add(
      Achievement(
        'complete:${entry.key}',
        'Ficha completa',
        'Concluiu ${entry.value.name}.',
        1,
        1,
        Icons.check_circle_rounded,
        date: entry.value.date,
      ),
    );
  }
  if (data.workouts.isNotEmpty) {
    final count = data.workouts
        .where((w) => completed.containsKey(w.id))
        .length;
    awards.add(
      Achievement(
        'rotation',
        'Circuito felino',
        'Complete todas as fichas atuais.',
        count,
        data.workouts.length,
        Icons.loop_rounded,
        completedDescription: 'Você completou todas as fichas atuais!',
        date: count == data.workouts.length
            ? data.workouts
                  .map((w) => completed[w.id]!.date)
                  .reduce((a, b) => a.isAfter(b) ? a : b)
            : null,
      ),
    );
  }
  const hourTargets = [1, 5, 10, 25, 50];
  var minutes = 0;
  final hourDates = <int, DateTime>{};
  var targetIndex = 0;
  for (final record in records) {
    minutes += record.minutes;
    while (targetIndex < hourTargets.length &&
        minutes >= hourTargets[targetIndex] * 60) {
      hourDates[hourTargets[targetIndex]] = record.date;
      targetIndex++;
    }
  }
  for (final n in hourTargets) {
    awards.add(
      Achievement(
        'hours:$n',
        'Miau maratonista',
        'Acumule $n horas de treino.',
        minutes,
        n * 60,
        Icons.timer_rounded,
        completedDescription: 'Você acumulou $n horas de treino!',
        familyKey: 'training-hours',
        date: hourDates[n],
      ),
    );
  }
  DateTime? comeback;
  for (var i = 1; i < records.length; i++) {
    final current = records[i].date.toLocal();
    final previous = records[i - 1].date.toLocal();
    final currentDay = DateTime.utc(current.year, current.month, current.day);
    final previousDay = DateTime.utc(
      previous.year,
      previous.month,
      previous.day,
    );
    if (currentDay.difference(previousDay).inDays >= 14) {
      comeback = records[i].date;
      break;
    }
  }
  awards.add(
    Achievement(
      'comeback',
      'De volta à ativa',
      'Volte após 14 dias sem treinar.',
      comeback == null ? 0 : 1,
      1,
      Icons.favorite_rounded,
      completedDescription: 'Você retomou os treinos depois de uma pausa!',
      date: comeback,
    ),
  );
  awards.addAll(_weeklyAchievements(records, today));
  awards.addAll(_personalRecords(records));
  return awards;
}

DateTime _weekOf(DateTime date) {
  final day = date.toLocal();
  final midnight = DateTime.utc(day.year, day.month, day.day);
  return midnight.subtract(Duration(days: day.weekday - 1));
}

String _weekKey(DateTime week) => week.toIso8601String().substring(0, 10);

List<Achievement> _weeklyAchievements(
  List<WorkoutRecord> records,
  DateTime today,
) {
  final weeks = <DateTime, List<WorkoutRecord>>{};
  for (final record in records) {
    weeks.putIfAbsent(_weekOf(record.date), () => []).add(record);
  }
  final current = _weekOf(today);
  final awards = <Achievement>[];
  var streak = 0;
  var best = 0;
  final milestones = <int, DateTime>{};
  DateTime? previous;
  for (final entry in weeks.entries) {
    final week = entry.key;
    if (week.isAfter(current)) continue;
    // Freeze the first saved session's plan for this calendar week.
    // No plan is inferred from later settings or older legacy records.
    final firstPlanned = entry.value.indexWhere(
      (record) => record.weeklyPlan != null,
    );
    if (firstPlanned < 0) {
      streak = 0;
      previous = null;
      continue;
    }
    final eligible = entry.value.skip(firstPlanned).toList();
    final plan = eligible.first.weeklyPlan;
    final days = eligible
        .map((record) => record.date.toLocal().weekday)
        .toSet();
    final plannedDays = plan?.days.toSet() ?? <int>{};
    final matchingDays = plannedDays.intersection(days);
    final met =
        plannedDays.isNotEmpty && matchingDays.length == plannedDays.length;
    if (plannedDays.isNotEmpty && (met || week == current)) {
      DateTime? date;
      final seen = <int>{};
      for (final row in eligible) {
        final day = row.date.toLocal().weekday;
        if (plannedDays.contains(day)) seen.add(day);
        if (seen.length == plannedDays.length) {
          date = row.date;
          break;
        }
      }
      awards.add(
        Achievement(
          'weekly:${_weekKey(week)}',
          'Rotina de gato',
          'Cumpra os dias planejados na semana de ${DateFormat('dd/MM').format(week)}.',
          matchingDays.length,
          plannedDays.length,
          Icons.calendar_month_rounded,
          completedDescription:
              'Você cumpriu os dias planejados na semana de ${DateFormat('dd/MM').format(week)}.',
          date: date,
        ),
      );
    }
    if (met) {
      streak = previous != null && week.difference(previous).inDays == 7
          ? streak + 1
          : 1;
      previous = week;
      if (streak > best) best = streak;
      for (final target in [2, 4, 8, 12]) {
        if (streak >= target) {
          milestones.putIfAbsent(target, () {
            final seen = <int>{};
            for (final row in eligible) {
              final day = row.date.toLocal().weekday;
              if (plannedDays.contains(day)) seen.add(day);
              if (seen.length == plannedDays.length) return row.date;
            }
            return eligible.last.date;
          });
        }
      }
    } else {
      streak = 0;
      previous = null;
    }
    final plannedGroups = plan?.groups.toSet() ?? <String>{};
    final actualGroups = {
      for (final record in eligible)
        for (final group in record.muscleGroups ?? const <String>[])
          ...muscleGroupsFromFocus(group),
    };
    final matchingGroups = plannedGroups.intersection(actualGroups);
    final balanced =
        plannedGroups.isNotEmpty &&
        matchingGroups.length == plannedGroups.length;
    if (plannedGroups.isNotEmpty && (balanced || week == current)) {
      DateTime? date;
      final seen = <String>{};
      for (final row in eligible) {
        for (final group in row.muscleGroups ?? const <String>[]) {
          seen.addAll(muscleGroupsFromFocus(group));
        }
        if (seen.containsAll(plannedGroups)) {
          date = row.date;
          break;
        }
      }
      awards.add(
        Achievement(
          'balanced:${_weekKey(week)}',
          'Gato equilibrado',
          'Treine todos os grupos previstos na semana de ${DateFormat('dd/MM').format(week)}.',
          matchingGroups.length,
          plannedGroups.length,
          Icons.balance_rounded,
          completedDescription:
              'Todos os grupos previstos na semana de ${DateFormat('dd/MM').format(week)} foram treinados!',
          date: date,
        ),
      );
    }
  }
  for (final target in [2, 4, 8, 12]) {
    awards.add(
      Achievement(
        'streak:$target',
        'Rotina de gato',
        '$target semanas consecutivas cumprindo o planejamento.',
        best,
        target,
        Icons.event_available_rounded,
        familyKey: 'weekly-streak',
        date: milestones[target],
      ),
    );
  }
  return awards;
}

List<Achievement> _personalRecords(List<WorkoutRecord> records) {
  final best = <String, double>{};
  final awards = <String, Achievement>{};
  for (final record in records) {
    // Compare sessions, not successive sets in the same session. A first
    // measurement establishes a baseline and is never a record medal.
    final session = <String, ({double value, String name, String label})>{};
    for (final set in record.performedSets ?? const <PerformedSet>[]) {
      final identity = Uri.encodeComponent(
        '${record.workoutId ?? record.name}:${set.exerciseId}',
      );
      void observe(
        String metric,
        String configuration,
        double? value,
        String label,
      ) {
        if (value == null || !value.isFinite || value <= 0) return;
        final key = '$identity:$metric:$configuration';
        final old = session[key];
        if (old == null || value > old.value) {
          session[key] = (value: value, name: set.name, label: label);
        }
      }

      if (set.timed) {
        if (set.seconds != null) {
          observe(
            'duration',
            'speed=${set.speed ?? 0}',
            set.seconds!.toDouble(),
            'duração',
          );
          observe('speed', 'seconds=${set.seconds}', set.speed, 'velocidade');
        }
      } else if (set.reps != null && set.weight != null) {
        observe('weight', 'reps=${set.reps}', set.weight, 'carga');
        observe(
          'reps',
          'weight=${set.weight}',
          set.reps!.toDouble(),
          'repetições',
        );
      }
    }
    for (final entry in session.entries) {
      final current = entry.value;
      final old = best[entry.key];
      if (old == null || current.value > old) best[entry.key] = current.value;
      if (old != null && current.value > old) {
        final id = 'personal:${entry.key}';
        awards.putIfAbsent(
          id,
          () => Achievement(
            id,
            'Patinha mais forte',
            'Novo recorde de ${current.label}: ${current.name}.',
            1,
            1,
            Icons.emoji_events_rounded,
            date: record.date,
          ),
        );
      }
    }
  }
  return awards.values.toList();
}

class AchievementMonth {
  const AchievementMonth(this.month, this.medals);
  final DateTime month;
  final List<Achievement> medals;
}

class AchievementOverview {
  const AchievementOverview({
    required this.currentMonth,
    required this.months,
    required this.undated,
    required this.pending,
    required this.unlockedCount,
  });

  final DateTime currentMonth;
  final List<AchievementMonth> months;
  final List<Achievement> undated, pending;
  final int unlockedCount;
}

DateTime _calendarMonth(DateTime date) {
  final local = date.toLocal();
  return DateTime(local.year, local.month);
}

List<Achievement> _oneTierPerFamily(
  Iterable<Achievement> awards, {
  required bool latest,
}) {
  final byKey = <(String?, String?), Achievement>{};
  for (final award in awards) {
    final key = (award.familyKey, award.familyKey == null ? award.id : null);
    final previous = byKey[key];
    if (previous == null ||
        (latest
            ? award.target > previous.target
            : award.target < previous.target)) {
      byKey[key] = award;
    }
  }
  return byKey.values.toList();
}

/// The display collapses progressions independently in the earned and next
/// lists. The raw history still includes every earned milestone.
AchievementOverview projectAchievements(
  Iterable<Achievement> awards, {
  required DateTime now,
}) {
  final unlocked =
      _oneTierPerFamily(awards.where((award) => award.unlocked), latest: true)
        ..sort((a, b) {
          final ad = a.date;
          final bd = b.date;
          if (ad != null && bd == null) return -1;
          if (ad == null && bd != null) return 1;
          final byDate = ad == null ? 0 : bd!.compareTo(ad);
          return byDate != 0 ? byDate : a.id.compareTo(b.id);
        });
  final currentMonth = _calendarMonth(now);
  final months = <DateTime, List<Achievement>>{};
  final undated = <Achievement>[];
  for (final award in unlocked) {
    final date = award.date;
    if (date == null) {
      undated.add(award);
    } else {
      months.putIfAbsent(_calendarMonth(date), () => []).add(award);
    }
  }
  if (unlocked.isNotEmpty) months.putIfAbsent(currentMonth, () => []);
  final monthKeys = months.keys.toList()..sort((a, b) => b.compareTo(a));
  return AchievementOverview(
    currentMonth: currentMonth,
    months: [
      for (final month in monthKeys) AchievementMonth(month, months[month]!),
    ],
    undated: undated,
    pending: _oneTierPerFamily(
      awards.where((award) => !award.unlocked),
      latest: false,
    ),
    unlockedCount: unlocked.length,
  );
}

/// Compare against the same snapshot with only the committed session removed,
/// so a concurrent sync or edit is not mistaken for this session's unlock.
List<Achievement> achievementsUnlockedByWorkout(
  TrainingData saved,
  WorkoutRecord completed, {
  DateTime? now,
}) {
  if (!saved.history.any((row) => identical(row, completed))) return const [];
  final today = now ?? clock.now();
  final before = TrainingData(
    workouts: saved.workouts,
    history: saved.history.where((row) => !identical(row, completed)).toList(),
  );
  final known = buildAchievements(
    before,
    now: today,
  ).where((award) => award.unlocked).map((award) => award.id).toSet();
  final earned = buildAchievements(
    saved,
    now: today,
  ).where((award) => award.unlocked && !known.contains(award.id));
  return _oneTierPerFamily(earned, latest: true);
}

class AchievementsScreen extends StatefulWidget {
  const AchievementsScreen({super.key, required this.store});
  final TrainingStore store;
  @override
  State<AchievementsScreen> createState() => _AchievementsScreenState();
}

class _AchievementsScreenState extends State<AchievementsScreen> {
  String? selectedId;
  bool sharing = false;
  final _visibleByMonth = <String, int>{};
  int _visiblePending = 40;
  TrainingData? _cachedData;
  DateTime? _cachedDay;
  AchievementOverview? _overview;

  AchievementOverview _awards() {
    final data = widget.store.data;
    final now = clock.now();
    final day = DateUtils.dateOnly(now.toLocal());
    if (!identical(_cachedData, data) || _cachedDay != day) {
      _cachedData = data;
      _cachedDay = day;
      _overview = projectAchievements(
        buildAchievements(data, now: now),
        now: now,
      );
    }
    return _overview!;
  }

  Future<void> _share(Achievement award) async {
    if (sharing) return;
    setState(() => sharing = true);
    try {
      await showUnlockedAchievements(context, [award], shareOnOpen: true);
    } finally {
      if (mounted) setState(() => sharing = false);
    }
  }

  Widget _medal(Achievement a) => CircleAvatar(
    radius: 27,
    backgroundColor: a.unlocked
        ? const Color(0xFFFFD775)
        : Theme.of(context).colorScheme.surfaceContainerHighest,
    foregroundColor: a.unlocked
        ? const Color(0xFF92394E)
        : Theme.of(context).colorScheme.onSurfaceVariant,
    child: Icon(a.icon, size: 30),
  );

  List<Widget> _earnedCard(Achievement award) => [
    Card(
      child: ListTile(
        leading: _medal(award),
        title: Text(award.title),
        subtitle: Text(
          award.earnedDescription +
              (award.date == null
                  ? ''
                  : '\n${DateFormat('dd/MM/yyyy').format(award.date!.toLocal())}'),
        ),
        trailing: IconButton(
          tooltip: 'Compartilhar ${award.title}',
          icon: const Icon(Icons.share_rounded),
          onPressed: sharing ? null : () => _share(award),
        ),
        selected: selectedId == award.id,
        onTap: sharing
            ? null
            : () => setState(() {
                selectedId = selectedId == award.id ? null : award.id;
              }),
      ),
    ),
    if (selectedId == award.id) ...[
      AchievementShareCard(award: award),
      FilledButton.icon(
        onPressed: sharing ? null : () => _share(award),
        icon: const Icon(Icons.share_rounded),
        label: const Text('Compartilhar conquista'),
      ),
      const SizedBox(height: 12),
    ],
  ];

  Widget _earnedGroup({
    required String id,
    required String title,
    required List<Achievement> awards,
    bool current = false,
  }) => ExpansionTile(
    key: PageStorageKey<String>('achievement-month-$id'),
    title: Text(title),
    subtitle: Text(
      awards.length == 1 ? '1 medalha' : '${awards.length} medalhas',
    ),
    initiallyExpanded: current,
    children: [
      Builder(
        builder: (context) {
          final shown = _visibleByMonth[id] ?? 40;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (awards.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(12),
                  child: Text('Nenhuma medalha neste mês ainda.'),
                ),
              for (final award in awards.take(shown)) ..._earnedCard(award),
              if (awards.length > shown)
                OutlinedButton(
                  onPressed: () =>
                      setState(() => _visibleByMonth[id] = shown + 40),
                  child: Text('Ver mais medalhas (${awards.length - shown})'),
                ),
            ],
          );
        },
      ),
    ],
  );

  Widget _pendingCard(Achievement award) => Card(
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          _medal(award),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  award.title,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                Text(award.description),
                const SizedBox(height: 6),
                LinearProgressIndicator(
                  semanticsLabel:
                      '${award.title}, ${award.progress} de ${award.target}',
                  value: (award.progress / award.target)
                      .clamp(0.0, 1.0)
                      .toDouble(),
                ),
                ExcludeSemantics(
                  child: Text('${award.progress}/${award.target}'),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.store,
    builder: (context, _) {
      final overview = _awards();
      final theme = Theme.of(context);
      final sections = <WidgetBuilder>[
        (_) => Card(
          color: theme.colorScheme.primaryContainer,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                const AchievementMascot(size: 100),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    overview.unlockedCount == 1
                        ? '1 medalha desbloqueada'
                        : '${overview.unlockedCount} medalhas desbloqueadas',
                    style: theme.textTheme.headlineSmall,
                  ),
                ),
              ],
            ),
          ),
        ),
        (_) => const SizedBox(height: 16),
        (_) =>
            Text('Medalhas desbloqueadas', style: theme.textTheme.titleLarge),
        if (overview.unlockedCount == 0)
          (_) => const Padding(
            padding: EdgeInsets.all(16),
            child: Text('Seu primeiro treino começa a coleção!'),
          ),
        for (final group in overview.months)
          (_) {
            final label = DateFormat('MMMM yyyy', 'pt_BR').format(group.month);
            return _earnedGroup(
              id: '${group.month.year}-${group.month.month}',
              title: '${label[0].toUpperCase()}${label.substring(1)}',
              awards: group.medals,
              current: group.month == overview.currentMonth,
            );
          },
        if (overview.undated.isNotEmpty)
          (_) => _earnedGroup(
            id: 'undated',
            title: 'Sem data registrada',
            awards: overview.undated,
          ),
        (_) => const SizedBox(height: 16),
        (_) => Text('Em progresso', style: theme.textTheme.titleLarge),
        for (final award in overview.pending.take(_visiblePending))
          (_) => _pendingCard(award),
        if (overview.pending.length > _visiblePending)
          (_) => OutlinedButton(
            onPressed: () => setState(() => _visiblePending += 40),
            child: Text(
              'Ver mais metas (${overview.pending.length - _visiblePending})',
            ),
          ),
      ];
      return Scaffold(
        appBar: AppBar(title: const Text('Conquistas')),
        body: ListView.builder(
          padding: const EdgeInsets.all(16),
          itemCount: sections.length,
          itemBuilder: (context, index) => sections[index](context),
        ),
      );
    },
  );
}

class AchievementShareCard extends StatelessWidget {
  static const _logoAsset = 'assets/images/miau-treino-logo.webp';
  const AchievementShareCard({super.key, required this.award});
  final Achievement award;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.workoutTint,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const AchievementMascot(size: 100),
              const SizedBox(width: 8),
              Flexible(
                child: Image.asset(
                  _logoAsset,
                  height: 42,
                  fit: BoxFit.contain,
                  semanticLabel: 'Miau Treino',
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Icon(award.icon, color: scheme.onPrimaryContainer, size: 30),
          Text(
            'Conquista desbloqueada!',
            textAlign: TextAlign.center,
            style: theme.textTheme.titleLarge?.copyWith(
              fontFamily: 'Quicksand',
              color: scheme.onPrimaryContainer,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            award.title,
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium?.copyWith(
              fontFamily: 'Nunito',
              color: scheme.onPrimaryContainer,
            ),
          ),
          Text(
            award.earnedDescription,
            textAlign: TextAlign.center,
            style: TextStyle(color: scheme.onPrimaryContainer),
          ),
        ],
      ),
    );
  }
}

Future<void> showUnlockedAchievements(
  BuildContext context,
  List<Achievement> awards, {
  bool shareOnOpen = false,
}) async {
  if (awards.isEmpty) return;
  await showDialog<void>(
    context: context,
    builder: (_) =>
        _UnlockedAchievementsDialog(awards: awards, shareOnOpen: shareOnOpen),
  );
}

class _UnlockedAchievementsDialog extends StatefulWidget {
  const _UnlockedAchievementsDialog({
    required this.awards,
    required this.shareOnOpen,
  });
  final List<Achievement> awards;
  final bool shareOnOpen;

  @override
  State<_UnlockedAchievementsDialog> createState() =>
      _UnlockedAchievementsDialogState();
}

class _UnlockedAchievementsDialogState
    extends State<_UnlockedAchievementsDialog> {
  final _key = GlobalKey();
  int _index = 0;
  bool _sharing = false;
  bool _story = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    if (widget.shareOnOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _share();
      });
    }
  }

  Future<void> _share() async {
    if (_sharing) return;
    final award = widget.awards[_index];
    setState(() {
      _sharing = true;
      _message = null;
    });
    try {
      await Future.wait([
        precacheImage(const AssetImage(AchievementMascot.assetName), context),
        precacheImage(
          const AssetImage(AchievementShareCard._logoAsset),
          context,
        ),
      ]);
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      final boundary =
          _key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: _story ? 4 : 3);
      final bytes = await image
          .toByteData(format: ui.ImageByteFormat.png)
          .whenComplete(image.dispose);
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      if (bytes == null) throw StateError('PNG indisponível');
      final filename = _story
          ? 'miau-conquista-story.png'
          : 'miau-conquista.png';
      if (kIsWeb) {
        if (!mounted) return;
        await showPreparedWebCard(
          context,
          bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
          filename: filename,
          text: award.shareCaption,
        );
        return;
      }
      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(
              bytes.buffer.asUint8List(
                bytes.offsetInBytes,
                bytes.lengthInBytes,
              ),
              mimeType: 'image/png',
            ),
          ],
          fileNameOverrides: [filename],
          text: award.shareCaption,
        ),
      );
    } catch (_) {
      if (mounted) {
        setState(() => _message = 'Não foi possível compartilhar a conquista.');
      }
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      widget.awards.length == 1
          ? (widget.shareOnOpen
                ? 'Compartilhar conquista'
                : 'Miau! Nova conquista!')
          : 'Miau! ${widget.awards.length} novas conquistas!',
    ),
    scrollable: true,
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: RepaintBoundary(
            key: _key,
            child: ColoredBox(
              color: context.workoutTint,
              child: _story
                  ? SizedBox(
                      width: 270,
                      height: 480,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 50,
                        ),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: SizedBox(
                            width: 238,
                            child: AchievementShareCard(
                              award: widget.awards[_index],
                            ),
                          ),
                        ),
                      ),
                    )
                  : SizedBox(
                      width: 270,
                      child: AchievementShareCard(award: widget.awards[_index]),
                    ),
            ),
          ),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Formato Story (9:16)'),
          value: _story,
          onChanged: _sharing
              ? null
              : (value) => setState(() => _story = value),
        ),
        if (widget.awards.length > 1)
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                tooltip: 'Conquista anterior',
                onPressed: _sharing || _index == 0
                    ? null
                    : () => setState(() => _index--),
                icon: const Icon(Icons.chevron_left_rounded),
              ),
              Text('${_index + 1}/${widget.awards.length}'),
              IconButton(
                tooltip: 'Próxima conquista',
                onPressed: _sharing || _index == widget.awards.length - 1
                    ? null
                    : () => setState(() => _index++),
                icon: const Icon(Icons.chevron_right_rounded),
              ),
            ],
          ),
      ],
    ),
    actionsOverflowButtonSpacing: 8,
    actions: [
      if (_message case final message?)
        Semantics(liveRegion: true, child: Text(message)),
      TextButton(
        onPressed: _sharing ? null : () => Navigator.pop(context),
        child: const Text('Fechar'),
      ),
      FilledButton.icon(
        onPressed: _sharing ? null : _share,
        icon: const Icon(Icons.share_rounded),
        label: const Text('Compartilhar'),
      ),
    ],
  );
}
