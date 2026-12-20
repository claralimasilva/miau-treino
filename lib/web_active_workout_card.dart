import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'active_session.dart';
import 'training_theme.dart';

class WebActiveWorkoutCard extends StatefulWidget {
  const WebActiveWorkoutCard({
    super.key,
    required this.session,
    required this.onContinue,
  });

  final ActiveSession session;
  final VoidCallback onContinue;

  @override
  State<WebActiveWorkoutCard> createState() => _WebActiveWorkoutCardState();
}

class _WebActiveWorkoutCardState extends State<WebActiveWorkoutCard> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    final exercises = session.workout.exercises;
    if (exercises.isEmpty) return const SizedBox.shrink();
    final index = session.exerciseIndex.clamp(0, exercises.length - 1).toInt();
    final exercise = exercises[index];
    final done = session.completed[index];
    final count = exercises.indexed
        .where((e) => session.completed[e.$1] >= e.$2.completionCount)
        .length;
    final deadline = session.restEndsAt;
    final seconds = deadline == null
        ? 0
        : (deadline.difference(DateTime.now()).inMilliseconds / 1000).ceil();
    final resting = seconds > 0;
    final next = [
      for (var offset = 1; offset < exercises.length; offset++)
        if (session.completed[(index + offset) % exercises.length] <
            exercises[(index + offset) % exercises.length].completionCount)
          exercises[(index + offset) % exercises.length].name,
    ].firstOrNull;
    final nextLabel = done < exercise.completionCount
        ? 'Próxima: série ${done + 1}'
        : next == null
        ? 'Fim do treino'
        : 'Próximo exercício: $next';
    final time = resting
        ? '${(seconds ~/ 60).toString().padLeft(2, '0')}:${(seconds % 60).toString().padLeft(2, '0')}'
        : null;
    return Card(
      color: context.workoutCard,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Treino em andamento',
              style: Theme.of(context).textTheme.labelLarge,
            ),
            const SizedBox(height: 4),
            Text(
              session.workout.name,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            Text('$count de ${exercises.length} exercícios concluídos'),
            const SizedBox(height: 8),
            LinearProgressIndicator(value: count / exercises.length),
            const SizedBox(height: 14),
            Text(
              deadline == null
                  ? 'Exercício atual'
                  : resting
                  ? 'Descanso'
                  : 'Descanso concluído',
              style: TextStyle(
                color: context.workoutPrimary,
                fontWeight: FontWeight.bold,
              ),
            ),
            Text(exercise.name, style: Theme.of(context).textTheme.titleMedium),
            Text(
              exercise.isTimed
                  ? exercise.timedSummary
                  : '$done/${exercise.sets} séries · ${exercise.reps} repetições · ${exercise.weight} kg',
            ),
            if (time != null)
              Text(time, style: Theme.of(context).textTheme.headlineMedium),
            if (deadline != null) Text(nextLabel),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: widget.onContinue,
                icon: const Icon(Icons.play_arrow_rounded),
                label: const Text('Continuar treino'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
