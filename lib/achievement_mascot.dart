// ignore: deprecated_member_use
import 'package:flutter/material.dart';

class AchievementMascot extends StatelessWidget {
  const AchievementMascot({super.key, required this.size});
  final double size;
  static const assetName = 'assets/images/gatos/achievement-medal.webp';

  @override
  Widget build(BuildContext context) => Image.asset(
    assetName,
    width: size,
    height: size,
    fit: BoxFit.contain,
    semanticLabel: 'Gatinho campeão com medalha',
  );
}
