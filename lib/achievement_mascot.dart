// ignore: deprecated_member_use
import 'package:flutter/material.dart';

class AchievementMascot extends StatelessWidget {
  const AchievementMascot({super.key, required this.size});
  final double size;

  @override
  Widget build(BuildContext context) => Image.asset(
    'assets/images/gatos/achievement-medal.webp',
    width: size,
    height: size,
    fit: BoxFit.contain,
    semanticLabel: 'Gatinho campeão com medalha',
  );
}
