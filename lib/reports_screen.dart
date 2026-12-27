import 'dart:async';

import 'package:clock/clock.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';
import 'package:flutter/foundation.dart' show kIsWeb;

import 'app_settings.dart';
import 'browser_download.dart';

import 'models.dart';
import 'report_exports.dart';
import 'performed_set_history.dart';
import 'performed_set_widgets.dart';
import 'training_report.dart';
import 'training_store.dart';
import 'workout_attendance.dart';
import 'workout_attendance_web.dart';

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({required this.store, this.settings, super.key});

  final TrainingStore store;
  final AppSettings? settings;

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _PerformedReportSession {
  _PerformedReportSession(this.record, this.key);

  final WorkoutRecord record;
  final Object key;
  final exercises = <String, List<PerformedSet>>{};
  int get setCount =>
      exercises.values.fold(0, (count, sets) => count + sets.length);
}

class _ReportsScreenState extends State<ReportsScreen>
    with WidgetsBindingObserver {
  late final AppSettings _settings = widget.settings ?? AppSettings();
  bool _showWorkouts = true;
  TrainingPeriod _period = TrainingPeriod.all;
  int _visibleRecords = 40;
  int _visibleSets = 40;
  final _expandedSetSessions = <Object>{};
  final _expandedSetExercises = <(Object, String)>{};
  TrainingReport? _setGroupsReport;
  ExerciseHistoryKey? _setGroupsFilter;
  List<_PerformedReportSession> _cachedSetGroups = const [];
  ExerciseHistoryKey? _exerciseKey;
  TrainingData? _cachedData;
  DateTime? _cachedDay;
  TrainingPeriod? _cachedPeriod;
  TrainingReport? _cachedReport;
  WorkoutPlanReport? _cachedPlan;
  WorkoutAttendance? _attendance;
  bool _attendanceUnavailable = false;
  bool _correcting = false;
  int _visibleAttendance = 10;
  bool _showAllAttendance = false;
  int _attendanceRead = 0;
  late final void Function() _stopAttendanceListener;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _stopAttendanceListener = listenForWebAttendance(_refreshAttendance);
    unawaited(_refreshAttendance());
  }

  @override
  void dispose() {
    _stopAttendanceListener();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_refreshAttendance());
  }

  Future<void> _refreshAttendance() async {
    final read = ++_attendanceRead;
    try {
      final attendance = await _settings.workoutAttendance();
      if (!mounted || read != _attendanceRead) return;
      setState(() {
        _attendance = attendance;
        _attendanceUnavailable = false;
        _cachedReport = null;
      });
    } catch (_) {
      if (mounted && read == _attendanceRead) {
        setState(() => _attendanceUnavailable = true);
      }
    }
  }

  Future<void> _correctAbsence(String day) async {
    if (_correcting) return;
    ScaffoldMessenger.of(context).removeCurrentSnackBar();
    setState(() => _correcting = true);
    try {
      await _settings.correctWorkoutAttendance(day);
      if (!mounted) return;
      final current = _attendance!;
      setState(() {
        _attendance = WorkoutAttendance(
          plans: current.plans,
          decisions: {...current.decisions, day: false},
        );
        _cachedReport = null;
      });
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Falta removida.')));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Não foi possível corrigir a falta. Tente novamente.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _correcting = false);
        unawaited(_refreshAttendance());
      }
    }
  }

  TrainingReport _workoutReport() {
    final data = widget.store.data;
    final now = clock.now();
    final day = DateUtils.dateOnly(now);
    if (_cachedReport == null ||
        !identical(data, _cachedData) ||
        _cachedDay != day ||
        _cachedPeriod != _period) {
      _cachedReport = TrainingReport(
        data,
        now: now,
        period: _period,
        attendance: _attendance ?? const WorkoutAttendance(),
      );
      if (!identical(data, _cachedData)) _cachedPlan = WorkoutPlanReport(data);
      _cachedData = data;
      _cachedDay = day;
      _cachedPeriod = _period;
    }
    return _cachedReport!;
  }

  List<_PerformedReportSession> _performedSessionGroups(
    TrainingReport report,
    ExerciseHistoryKey? filter,
    List<PerformedSetEntry> sets,
  ) {
    if (identical(_setGroupsReport, report) && _setGroupsFilter == filter) {
      return _cachedSetGroups;
    }
    final ids = <String>{};
    final duplicateIds = <String>{};
    for (final record in widget.store.data.history) {
      final id = record.id;
      if (id != null && id.isNotEmpty && !ids.add(id)) duplicateIds.add(id);
    }
    // Record identity, never the plan name or date, groups the displayed
    // series. A legacy/no-ID record uses its own object as a fallback key
    // rather than collapsing two otherwise indistinguishable sessions.
    final grouped = <WorkoutRecord, _PerformedReportSession>{};
    for (final entry in sets) {
      final record = entry.record;
      final id = record.id;
      final key = id != null && id.isNotEmpty && !duplicateIds.contains(id)
          ? id
          : record;
      final session = grouped.putIfAbsent(
        record,
        () => _PerformedReportSession(record, key),
      );
      session.exercises
          .putIfAbsent(entry.set.exerciseId, () => [])
          .add(entry.set);
    }
    for (final session in grouped.values) {
      for (final exerciseSets in session.exercises.values) {
        exerciseSets.sort((a, b) => a.ordinal.compareTo(b.ordinal));
      }
    }
    _setGroupsReport = report;
    _setGroupsFilter = filter;
    return _cachedSetGroups = List.unmodifiable(grouped.values);
  }

  Widget _performedSessionCard(_PerformedReportSession session) {
    final expanded = _expandedSetSessions.contains(session.key);
    return Card(
      margin: const EdgeInsets.only(top: 10),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            key: ValueKey<Object>(('report-set-session', session.key)),
            title: Text(
              '${DateFormat('dd/MM/yyyy HH:mm').format(session.record.date.toLocal())} · ${session.record.name}',
            ),
            subtitle: Text(
              '${session.exercises.length} exercícios · ${session.setCount} séries',
            ),
            trailing: Icon(
              expanded ? Icons.expand_less : Icons.expand_more,
              semanticLabel: expanded ? 'Recolher sessão' : 'Expandir sessão',
            ),
            onTap: () => setState(() {
              if (expanded) {
                _expandedSetSessions.remove(session.key);
              } else {
                _expandedSetSessions.add(session.key);
              }
            }),
          ),
          if (expanded)
            for (final exercise in session.exercises.entries) ...[
              const Divider(height: 1),
              _performedExerciseDrawer(
                session.key,
                exercise.key,
                exercise.value,
              ),
            ],
        ],
      ),
    );
  }

  Widget _performedExerciseDrawer(
    Object sessionKey,
    String exerciseId,
    List<PerformedSet> sets,
  ) {
    final key = (sessionKey, exerciseId);
    final expanded = _expandedSetExercises.contains(key);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          key: ValueKey<Object>((
            'report-set-exercise',
            sessionKey,
            exerciseId,
          )),
          contentPadding: const EdgeInsets.symmetric(horizontal: 24),
          title: Text(sets.last.name),
          subtitle: Text('${sets.length} séries'),
          trailing: Icon(
            expanded ? Icons.expand_less : Icons.expand_more,
            semanticLabel: expanded
                ? 'Recolher exercício'
                : 'Expandir exercício',
          ),
          onTap: () => setState(() {
            if (expanded) {
              _expandedSetExercises.remove(key);
            } else {
              _expandedSetExercises.add(key);
            }
          }),
        ),
        if (expanded)
          for (final set in sets)
            ListTile(
              contentPadding: const EdgeInsets.fromLTRB(32, 0, 16, 0),
              title: Text('Série ${set.ordinal}'),
              subtitle: Text(performedSetDetails(set)),
            ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.store,
    builder: (context, _) {
      final report = _workoutReport();
      final plan = _cachedPlan!;
      final muscles = plan.muscleCounts;
      final exercise = report.exerciseOptions.containsKey(_exerciseKey)
          ? _exerciseKey
          : null;
      final sets = _showWorkouts
          ? report.setsForExercise(exercise)
          : const <PerformedSetEntry>[];
      final setGroups = _showWorkouts
          ? _performedSessionGroups(report, exercise, sets)
          : const <_PerformedReportSession>[];
      final visibleSetGroups = <_PerformedReportSession>[];
      var visibleSetCount = 0;
      // Keep the existing batch of series, but never split one session in
      // the middle of its exercise drawers.
      for (final group in setGroups) {
        if (visibleSetCount >= _visibleSets) break;
        visibleSetGroups.add(group);
        visibleSetCount += group.setCount;
      }
      final attendanceDates = _showAllAttendance
          ? (report.attendanceDays.keys.toList()
              ..sort((a, b) => b.compareTo(a)))
          : report.absentDays;

      return Scaffold(
        appBar: AppBar(
          title: const Text('Relatórios'),
          backgroundColor: context._reportScheme.primary,
          foregroundColor: context._reportScheme.onPrimary,
          actions: [
            PopupMenuButton<_ReportFile>(
              tooltip: 'Exportar relatório',
              icon: const Icon(Icons.ios_share_rounded),
              enabled:
                  !_showWorkouts ||
                  _attendance != null ||
                  _attendanceUnavailable,
              onSelected: (file) => _export(context, file, _showWorkouts),
              itemBuilder: (_) => [
                const PopupMenuItem(
                  value: _ReportFile.csv,
                  child: Text('Exportar CSV'),
                ),
                const PopupMenuItem(
                  value: _ReportFile.pdf,
                  child: Text('Exportar PDF'),
                ),
                if (_showWorkouts) ...[
                  const PopupMenuItem(
                    value: _ReportFile.setCsv,
                    child: Text('Exportar séries em CSV'),
                  ),
                  const PopupMenuItem(
                    value: _ReportFile.setPdf,
                    child: Text('Exportar séries em PDF'),
                  ),
                ],
              ],
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 28),
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                ChoiceChip(
                  label: const Text('Treinos realizados'),
                  selected: _showWorkouts,
                  onSelected: (_) => setState(() => _showWorkouts = true),
                ),
                ChoiceChip(
                  label: const Text('Fichas de treino'),
                  selected: !_showWorkouts,
                  onSelected: (_) => setState(() => _showWorkouts = false),
                ),
              ],
            ),
            const SizedBox(height: 14),
            if (_showWorkouts) ...[
              Text(
                'Sua evolução',
                style: TextStyle(
                  color: context._reportScheme.onSurface,
                  fontSize: 25,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Acompanhe as sessões registradas no Histórico.',
                style: TextStyle(
                  color: context._reportScheme.onSurface.withValues(
                    alpha: 0.65,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<TrainingPeriod>(
                initialValue: _period,
                decoration: const InputDecoration(labelText: 'Período'),
                isExpanded: true,
                items: [
                  for (final period in TrainingPeriod.values)
                    DropdownMenuItem(value: period, child: Text(period.label)),
                ],
                onChanged: (period) {
                  if (period != null) {
                    setState(() {
                      _period = period;
                      _visibleRecords = 40;
                      _visibleSets = 40;
                      _visibleAttendance = 10;
                    });
                  }
                },
              ),
              const SizedBox(height: 6),
              Text(report.periodLabel),
              Text(
                'Grupos musculares treinados: ${report.trainedMuscleGroupSummary}',
              ),
              const SizedBox(height: 18),
              if (report.records.isEmpty) ...[
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: context._reportScheme.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(
                      color: context._reportScheme.primaryContainer,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.insights_rounded,
                        color: context._reportScheme.primary,
                        size: 28,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        report.period == TrainingPeriod.all &&
                                report.attendanceDays.isEmpty
                            ? 'Seus relatórios começam no primeiro treino'
                            : 'Nenhum treino neste período',
                        style: TextStyle(
                          color: context._reportScheme.onSurface,
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        report.period == TrainingPeriod.all &&
                                report.attendanceDays.isEmpty
                            ? 'Conclua uma sessão para acompanhar quantos treinos fez e quanto tempo dedicou.'
                            : 'Selecione outro período para ver mais sessões.',
                        style: TextStyle(
                          color: context._reportScheme.onSurface,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),
              ] else ...[
                LayoutBuilder(
                  builder: (context, constraints) {
                    final minimumCardWidth = MediaQuery.textScalerOf(
                      context,
                    ).scale(160);
                    final cardWidth =
                        constraints.maxWidth < minimumCardWidth * 2 + 10
                        ? constraints.maxWidth
                        : (constraints.maxWidth - 10) / 2;
                    return Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        SizedBox(
                          width: cardWidth,
                          child: _ReportMetric(
                            icon: Icons.fitness_center_rounded,
                            label: 'Sessões',
                            value: '${report.records.length}',
                            detail: 'no período selecionado',
                          ),
                        ),
                        SizedBox(
                          width: cardWidth,
                          child: _ReportMetric(
                            icon: Icons.timer_outlined,
                            label: 'Tempo total',
                            value: formatReportMinutes(report.totalMinutes),
                            detail:
                                'média ${formatReportMinutes(report.averageMinutes)} por treino',
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ],
              if (_attendanceUnavailable)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Não foi possível consultar as faltas.'),
                  trailing: IconButton(
                    tooltip: 'Tentar consultar faltas novamente',
                    onPressed: _refreshAttendance,
                    icon: const Icon(Icons.refresh),
                  ),
                )
              else if (_attendance != null) ...[
                const SizedBox(height: 14),
                _ReportPanel(
                  title: 'Faltas em dias planejados',
                  caption: '${report.absentDays.length} no período selecionado',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (report.attendanceDays.isNotEmpty)
                        FilterChip(
                          label: const Text('Mostrar treinos e descansos'),
                          selected: _showAllAttendance,
                          onSelected: (show) => setState(() {
                            _showAllAttendance = show;
                            _visibleAttendance = 10;
                          }),
                        ),
                      for (final day in attendanceDates.take(
                        _visibleAttendance,
                      ))
                        _attendanceRow(
                          day,
                          report.attendanceDays[day]!.label,
                          canCorrect:
                              report.attendanceDays[day] ==
                              WorkoutDayStatus.absent,
                        ),
                      if (attendanceDates.length > _visibleAttendance)
                        OutlinedButton(
                          onPressed: () =>
                              setState(() => _visibleAttendance += 10),
                          child: const Text('Ver mais datas'),
                        ),
                      for (final day in report.upcomingAbsences)
                        _attendanceRow(
                          day,
                          'Ausência antecipada',
                          canCorrect: true,
                        ),
                    ],
                  ),
                ),
              ],
              if (widget.store.data.history.isNotEmpty) ...[
                const SizedBox(height: 14),
                _ReportPanel(
                  title: 'Últimos 7 dias',
                  caption:
                      '${report.weekCount} ${report.weekCount == 1 ? 'treino' : 'treinos'} concluídos'
                      ' · Este mês: ${report.monthCount}',
                  child: _WeeklyBars(
                    values: report.dailyCounts,
                    start: report.weekStart,
                  ),
                ),
              ],
              const SizedBox(height: 18),
              Text(
                'Séries realizadas',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<ExerciseHistoryKey>(
                key: ValueKey(exercise),
                initialValue: exercise,
                decoration: const InputDecoration(labelText: 'Exercício'),
                isExpanded: true,
                items: [
                  const DropdownMenuItem(child: Text('Todos os exercícios')),
                  for (final option in report.exerciseOptions.entries)
                    DropdownMenuItem(
                      value: option.key,
                      child: Text(
                        '${option.value.set.name} · ${option.value.record.name}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (value) => setState(() {
                  _exerciseKey = value;
                  _visibleSets = 40;
                }),
              ),
              if (sets.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Text('Nenhuma série disponível para este filtro.'),
                ),
              for (final session in visibleSetGroups)
                _performedSessionCard(session),
              if (sets.length > visibleSetCount)
                OutlinedButton(
                  onPressed: () =>
                      setState(() => _visibleSets = visibleSetCount + 40),
                  child: Text(
                    'Ver mais séries (${sets.length - visibleSetCount})',
                  ),
                ),
              if (report.records.isNotEmpty) ...[
                const SizedBox(height: 14),
                Text(
                  'Sessões do histórico',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                for (final record in report.records.take(_visibleRecords))
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(record.name),
                    subtitle: Text(
                      '${DateFormat('dd/MM/yyyy HH:mm').format(record.date.toLocal())}'
                      ' · ${formatReportMinutes(record.minutes)}\n'
                      '${record.ratingLabel(widget.store.gender)}',
                    ),
                  ),
                if (report.records.length > _visibleRecords)
                  OutlinedButton(
                    onPressed: () => setState(() => _visibleRecords += 40),
                    child: Text(
                      'Ver mais sessões (${report.records.length - _visibleRecords})',
                    ),
                  ),
              ],
            ] else ...[
              _ReportPanel(
                title: 'Fichas cadastradas',
                caption:
                    '${plan.workouts.length} fichas · ${plan.exerciseCount} exercícios'
                    ' · ${plan.setCount} séries planejadas',
                child: plan.workouts.isEmpty
                    ? const Text('Cadastre uma ficha para ver o planejamento.')
                    : const SizedBox.shrink(),
              ),
              for (final workout in plan.workouts)
                _PlanWorkout(key: ValueKey(workout.id), workout: workout),
              const SizedBox(height: 14),
              _ReportPanel(
                title: 'Grupos musculares',
                caption: 'Com base nos exercícios das suas fichas salvas.',
                child: muscles.isEmpty
                    ? Text(
                        'Adicione grupos musculares aos seus exercícios para ver essa análise.',
                        style: TextStyle(
                          color: context._reportScheme.onSurface,
                          height: 1.4,
                        ),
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
            ],
          ],
        ),
      );
    },
  );

  Widget _attendanceRow(String day, String status, {required bool canCorrect}) {
    final date = DateFormat('dd/MM/yyyy').format(parseWorkoutDay(day)!);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(date),
      subtitle: Text(status),
      trailing: !canCorrect
          ? null
          : IconButton(
              tooltip: 'Corrigir falta de $date',
              icon: const Icon(Icons.undo_rounded),
              onPressed: _correcting ? null : () => _correctAbsence(day),
            ),
    );
  }

  Future<void> _export(
    BuildContext context,
    _ReportFile file,
    bool showWorkouts,
  ) async {
    try {
      final report = _workoutReport();
      final key = report.exerciseOptions.containsKey(_exerciseKey)
          ? _exerciseKey
          : null;
      if (showWorkouts &&
          _attendanceUnavailable &&
          (file == _ReportFile.csv || file == _ReportFile.pdf)) {
        throw StateError('Faltas indisponíveis');
      }
      final bytes = switch ((showWorkouts, file)) {
        (_, _ReportFile.setCsv) => buildSetReportCsv(
          report.setsForExercise(key),
        ),
        (_, _ReportFile.setPdf) => await buildSetReportPdf(
          report.setsForExercise(key),
          periodLabel: report.periodLabel,
        ),
        (true, _ReportFile.csv) => buildReportCsv(
          _workoutReport(),
          gender: widget.store.gender,
        ),
        (true, _ReportFile.pdf) => await buildReportPdf(
          _workoutReport(),
          gender: widget.store.gender,
        ),
        (false, _ReportFile.csv) => buildPlanCsv(
          WorkoutPlanReport(widget.store.data),
        ),
        (false, _ReportFile.pdf) => await buildPlanPdf(
          WorkoutPlanReport(widget.store.data),
        ),
      };
      if (!context.mounted) return;
      final type = switch (file) {
        _ReportFile.setCsv || _ReportFile.setPdf => 'series-realizadas',
        _ => showWorkouts ? 'treinos-realizados' : 'fichas-de-treino',
      };
      final name = 'miau-treino-$type.${file.extension}';
      if (kIsWeb) {
        downloadBrowserFile(bytes, name, file.mimeType);
        return;
      }
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile.fromData(bytes, mimeType: file.mimeType)],
          fileNameOverrides: [name],
          title: 'Exportar relatório',
        ),
      );
    } catch (_) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Não foi possível exportar o relatório.')),
      );
    }
  }
}

class _PlanWorkout extends StatelessWidget {
  const _PlanWorkout({super.key, required this.workout});

  final Workout workout;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(top: 10),
    clipBehavior: Clip.antiAlias,
    child: ExpansionTile(
      key: PageStorageKey('report-plan-${workout.id}'),
      title: Text(workout.name, style: Theme.of(context).textTheme.titleMedium),
      subtitle: Text('${workout.exercises.length} exercícios'),
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (workout.exercises.isEmpty) const Text('Sem exercícios'),
        for (final (index, exercise) in workout.exercises.indexed) ...[
          if (index > 0) const Divider(),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  exercise.name,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                Text(
                  exercise.isTimed
                      ? exercise.timedSummary
                      : '${exercise.sets} × ${exercise.reps} rep. · '
                            '${NumberFormat('0.##', 'pt_BR').format(exercise.weight)} kg'
                            ' · Descanso: ${exercise.restSeconds} s',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ],
      ],
    ),
  );
}

enum _ReportFile {
  csv('text/csv', 'csv'),
  pdf('application/pdf', 'pdf'),
  setCsv('text/csv', 'csv'),
  setPdf('application/pdf', 'pdf');

  const _ReportFile(this.mimeType, this.extension);

  final String mimeType;
  final String extension;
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
    padding: const EdgeInsets.all(15),
    decoration: BoxDecoration(
      color: context._reportScheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: context._reportScheme.primaryContainer),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: context._reportScheme.primary, size: 20),
        const SizedBox(height: 12),
        Text(
          label,
          style: TextStyle(
            color: context._reportScheme.onSurface.withValues(alpha: 0.64),
            fontSize: 12,
          ),
        ),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: context._reportScheme.onSurface,
            fontSize: 22,
            fontWeight: FontWeight.w800,
          ),
        ),
        Text(
          detail,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: context._reportScheme.onSurface.withValues(alpha: 0.58),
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
      color: context._reportScheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(22),
      border: Border.all(color: context._reportScheme.primaryContainer),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            color: context._reportScheme.onSurface,
            fontSize: 16,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          caption,
          style: TextStyle(
            color: context._reportScheme.onSurface.withValues(alpha: 0.58),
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
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final minimumColumnWidth = MediaQuery.textScalerOf(context).scale(40);
      if (constraints.maxWidth < values.length * minimumColumnWidth) {
        return Column(
          children: List.generate(values.length, (index) {
            final date = DateTime(start.year, start.month, start.day + index);
            final count = values[index];
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Expanded(child: Text(DateFormat.E('pt_BR').format(date))),
                  const SizedBox(width: 8),
                  Text(
                    '$count',
                    style: TextStyle(
                      color: context._reportScheme.primary,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            );
          }),
        );
      }
      return _chart(context);
    },
  );

  Widget _chart(BuildContext context) {
    final maxValue = values.fold<int>(
      0,
      (max, value) => value > max ? value : max,
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: List.generate(values.length, (index) {
        final date = DateTime(start.year, start.month, start.day + index);
        final count = values[index];
        final barHeight = maxValue == 0
            ? 4.0
            : (count / maxValue * 76).clamp(4.0, 76.0).toDouble();
        return Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '$count',
                style: TextStyle(
                  color: context._reportScheme.primary,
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
                  color: count == 0
                      ? context._reportScheme.primaryContainer
                      : context._reportScheme.primary,
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              const SizedBox(height: 7),
              Text(
                DateFormat.E('pt_BR').format(date),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: context._reportScheme.onSurface.withValues(
                    alpha: 0.58,
                  ),
                  fontSize: 10,
                ),
              ),
            ],
          ),
        );
      }),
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
          style: TextStyle(
            color: context._reportScheme.onSurface,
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
            color: context._reportScheme.primary,
            backgroundColor: context._reportScheme.primaryContainer,
          ),
        ),
      ),
      const SizedBox(width: 8),
      Text(
        '$count',
        style: TextStyle(
          color: context._reportScheme.onSurface,
          fontSize: 12,
          fontWeight: FontWeight.w800,
        ),
      ),
    ],
  );
}

extension on BuildContext {
  ColorScheme get _reportScheme => Theme.of(this).colorScheme;
}
