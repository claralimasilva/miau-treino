// ignore: deprecated_member_use
import 'package:flutter/material.dart';

class MiauIcon extends StatelessWidget {
  const MiauIcon(this.symbol, {super.key, this.color, this.size = 26});

  final IconData symbol;
  final Color? color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final ink = color ?? Theme.of(context).colorScheme.primary;
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: ink.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(size * 0.31),
        ),
        child: Icon(symbol, size: size * 0.74, color: ink),
      ),
    );
  }
}
