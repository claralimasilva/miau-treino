// ignore: deprecated_member_use
import 'package:flutter/material.dart';

class ShareWorkoutCard extends StatelessWidget {
  const ShareWorkoutCard({
    required this.workoutName,
    required this.muscleGroups,
    required this.durationMinutes,
    super.key,
  });

  final String workoutName;
  final List<String> muscleGroups;
  final int durationMinutes;

  static const _cardWidth = 250.0;
  static const _cardHeight = 445.0;

  @override
  Widget build(BuildContext context) {
    final groups = muscleGroups.isEmpty
        ? 'Treino completo'
        : muscleGroups.join(', ');
    return Semantics(
      label:
          '$workoutName. Grupos trabalhados: $groups. '
          'Tempo de treino: $durationMinutes minutos.',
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
                        fontWeight: FontWeight.w800,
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
                    fontWeight: FontWeight.w800,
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
                    fontWeight: FontWeight.w800,
                    height: 1.08,
                  ),
                ),
                const SizedBox(height: 22),
                const Text(
                  'GRUPOS TRABALHADOS',
                  style: TextStyle(
                    color: Color(0xFFFFD7E4),
                    fontSize: 9,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1,
                  ),
                ),
                const SizedBox(height: 9),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: muscleGroups.isEmpty
                      ? [_groupChip('Treino completo')]
                      : muscleGroups.take(4).map(_groupChip).toList(),
                ),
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
                            fontWeight: FontWeight.w800,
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
                              fontWeight: FontWeight.w800,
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
        fontWeight: FontWeight.w700,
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
