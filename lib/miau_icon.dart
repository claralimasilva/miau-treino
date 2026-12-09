// ignore: deprecated_member_use
import 'package:flutter/material.dart';

/// A recognizable action icon with a small accent from the app's identity.
class MiauIcon extends StatelessWidget {
  const MiauIcon(this.symbol, {super.key, this.color, this.size = 26});

  final IconData symbol;
  final Color? color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final ink = color ?? Theme.of(context).colorScheme.primary;
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Icon(symbol, size: size * 0.72, color: ink),
            Positioned(
              top: 0,
              right: 0,
              child: Icon(Icons.auto_awesome, size: size * 0.31, color: ink),
            ),
          ],
        ),
      ),
    );
  }
}
