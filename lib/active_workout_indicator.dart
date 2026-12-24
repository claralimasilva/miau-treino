import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'active_session.dart';
import 'miau_icon.dart';

/// Uses the session's existing clock while it is minimized. A recovered
/// snapshot is shown immediately and starts ticking when the session resumes.
class ActiveWorkoutIndicator extends StatelessWidget {
  const ActiveWorkoutIndicator({
    required this.session,
    required this.clockUpdates,
    required this.onResume,
    super.key,
  });

  final ActiveSession session;
  final ValueListenable<DateTime?> clockUpdates;
  final VoidCallback onResume;

  @override
  Widget build(BuildContext context) {
    final exercise = session.workout.exercises[session.exerciseIndex];
    final scheme = Theme.of(context).colorScheme;
    return Center(
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 840),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
          child: ValueListenableBuilder<DateTime?>(
            valueListenable: clockUpdates,
            builder: (context, time, _) {
              final now = time ?? clock.now();
              final rest = session.restEndsAt?.difference(now);
              final timed = session.timedDeadlines[exercise.id]?.difference(
                now,
              );
              final String status;
              if (rest != null && rest > Duration.zero) {
                status = 'Descanso · ${_format(rest)}';
              } else if (timed != null) {
                status = timed > Duration.zero
                    ? 'Cronômetro · ${_format(timed)}'
                    : 'Cronômetro concluído';
              } else {
                status =
                    'Tempo de treino · ${_format(now.difference(session.started), elapsed: true)}';
              }
              return Semantics(
                button: true,
                onTap: onResume,
                label: 'Retomar treino. ${exercise.name}. $status',
                excludeSemantics: true,
                child: Material(
                  color: scheme.secondaryContainer,
                  borderRadius: BorderRadius.circular(16),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: onResume,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 48),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        child: Row(
                          children: [
                            MiauIcon.bare(
                              Icons.pets_rounded,
                              color: scheme.onSecondaryContainer,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    exercise.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: scheme.onSecondaryContainer,
                                    ),
                                  ),
                                  Text(
                                    status,
                                    style: TextStyle(
                                      color: scheme.onSecondaryContainer,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Icon(
                              Icons.chevron_right_rounded,
                              color: scheme.onSecondaryContainer,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  static String _format(Duration value, {bool elapsed = false}) {
    final seconds = value.isNegative
        ? 0
        : elapsed
        ? value.inSeconds
        : (value.inMilliseconds / 1000).ceil();
    String pad(int value) => value.toString().padLeft(2, '0');
    if (seconds >= 3600) {
      return '${pad(seconds ~/ 3600)}:${pad(seconds ~/ 60 % 60)}:${pad(seconds % 60)}';
    }
    return '${pad(seconds ~/ 60)}:${pad(seconds % 60)}';
  }
}
