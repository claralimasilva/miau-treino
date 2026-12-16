// ignore: deprecated_member_use
import 'package:flutter/material.dart';

/// Equal-height action tiles that wrap to one column at large text scales.
class GymiauActions extends StatelessWidget {
  const GymiauActions({
    super.key,
    this.onCreate,
    this.onJoin,
    this.onPublish,
    this.onMine,
  });

  final VoidCallback? onCreate;
  final VoidCallback? onJoin;
  final VoidCallback? onPublish;
  final VoidCallback? onMine;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
      final columns = constraints.maxWidth >= 280 * scale ? 2 : 1;
      final width = (constraints.maxWidth - 10 * (columns - 1)) / columns;
      final height = 76.0 * scale.clamp(1.0, 2.0);
      Widget action(String label, IconData icon, VoidCallback? callback) =>
          SizedBox(
            width: width,
            height: height,
            child: FilledButton.tonal(
              onPressed: callback,
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 21),
                  const SizedBox(height: 4),
                  Text(label, textAlign: TextAlign.center),
                ],
              ),
            ),
          );
      return Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          action('Criar grupo', Icons.add_rounded, onCreate),
          action('Entrar por convite', Icons.link_rounded, onJoin),
          action('Nova publicação', Icons.add_a_photo_outlined, onPublish),
          action('Minhas publicações', Icons.photo_library_outlined, onMine),
        ],
      );
    },
  );
}
