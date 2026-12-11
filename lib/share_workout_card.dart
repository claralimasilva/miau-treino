// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'workout_rating.dart';

class ShareWorkoutCard extends StatelessWidget {
  const ShareWorkoutCard({
    required this.workoutName,
    required this.muscleGroups,
    required this.durationMinutes,
    this.rating,
    this.gender = GenderPreference.undefined,
    super.key,
  });

  final String workoutName;
  final List<String> muscleGroups;
  final int durationMinutes;
  final WorkoutRating? rating;
  final GenderPreference gender;

  static const _cardWidth = 250.0;
  double get _cardHeight =>
      445.0 +
      (rating == null ? 0 : 90) +
      (muscleGroups.length > 2 ? (muscleGroups.length - 2) * 32.0 : 0);

  @override
  Widget build(BuildContext context) {
    final groups = muscleGroups.isEmpty
        ? 'Treino completo'
        : muscleGroups.join(', ');
    return Semantics(
      label:
          '$workoutName. Grupos trabalhados: $groups. '
          'Tempo de treino: $durationMinutes minutos. '
          '${rating?.describe(gender) ?? ''}',
      excludeSemantics: true,
      child: SizedBox(
        width: _cardWidth,
        child: AspectRatio(
          aspectRatio: _cardWidth / _cardHeight,
          child: FittedBox(
            child: MediaQuery.withNoTextScaling(child: _buildArtwork()),
          ),
        ),
      ),
    );
  }

  Widget _buildArtwork() => SizedBox(
    width: _cardWidth,
    height: _cardHeight,
    child: DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFDF4E83), Color(0xFF9E285C)],
        ),
      ),
      child: Stack(
        children: [
          const Positioned(
            top: -42,
            right: -28,
            child: _GlowCircle(size: 156, opacity: 0.12),
          ),
          const Positioned(
            bottom: 30,
            left: -50,
            child: _GlowCircle(size: 142, opacity: 0.08),
          ),
          Padding(
            padding: const EdgeInsets.all(22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(15),
                      ),
                      child: const Icon(
                        Icons.pets_rounded,
                        color: Colors.white,
                        size: 24,
                      ),
                    ),
                    const Spacer(),
                    const Text(
                      'MIAU TREINO',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontFamily: 'Nunito',
                        fontWeight: FontWeight.w600,
                        letterSpacing: 1.2,
                      ),
                    ),
                  ],
                ),
                const Spacer(),
                const Text(
                  'TREINO CONCLUÍDO',
                  style: TextStyle(
                    color: Color(0xFFFFD7E4),
                    fontSize: 10,
                    fontFamily: 'Nunito',
                    fontWeight: FontWeight.w600,
                    letterSpacing: 1.4,
                  ),
                ),
                const SizedBox(height: 9),
                Text(
                  workoutName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 27,
                    fontFamily: 'Quicksand',
                    fontWeight: FontWeight.w700,
                    height: 1.08,
                  ),
                ),
                const SizedBox(height: 22),
                const Text(
                  'GRUPOS TRABALHADOS',
                  style: TextStyle(
                    color: Color(0xFFFFD7E4),
                    fontSize: 9,
                    fontFamily: 'Nunito',
                    fontWeight: FontWeight.w600,
                    letterSpacing: 1,
                  ),
                ),
                const SizedBox(height: 9),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: muscleGroups.isEmpty
                      ? [_groupChip('Treino completo')]
                      : muscleGroups.map(_groupChip).toList(),
                ),
                if (rating case final assessment?) ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Image.asset(
                        'assets/images/gatos/pose-${assessment.energy.index}.webp',
                        width: 88,
                        height: 76,
                        fit: BoxFit.contain,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          assessment.describe(gender),
                          style: const TextStyle(
                            fontFamily: 'Nunito',
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                const Spacer(),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.timer_rounded,
                        color: Color(0xFFD84678),
                        size: 22,
                      ),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text(
                          'TEMPO DE TREINO',
                          style: TextStyle(
                            color: Color(0xFF80646F),
                            fontSize: 9,
                            fontFamily: 'Nunito',
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: FittedBox(
                          alignment: Alignment.centerRight,
                          fit: BoxFit.scaleDown,
                          child: Text(
                            '$durationMinutes min',
                            style: const TextStyle(
                              color: Color(0xFF302630),
                              fontSize: 21,
                              fontFamily: 'Quicksand',
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 11),
                const Center(
                  child: Text(
                    'Um passo de cada vez 🐾',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontFamily: 'Nunito',
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  Widget _groupChip(String label) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: 0.16),
      border: Border.all(color: Colors.white.withValues(alpha: 0.24)),
      borderRadius: BorderRadius.circular(30),
    ),
    child: Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(
        color: Colors.white,
        fontSize: 10,
        fontFamily: 'Nunito',
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}

class _GlowCircle extends StatelessWidget {
  const _GlowCircle({required this.size, required this.opacity});

  final double size;
  final double opacity;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: opacity),
      shape: BoxShape.circle,
    ),
  );
}
