// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:uicons_pro/uicons_pro.dart';

class MiauIcon extends StatelessWidget {
  const MiauIcon(this.symbol, {super.key, this.color, this.size = 26})
    : _showBadge = true,
      _selected = false;

  const MiauIcon.bare(this.symbol, {super.key, this.color, this.size = 22})
    : _showBadge = false,
      _selected = false;

  const MiauIcon.navigation(this.symbol, {super.key, bool selected = false})
    : color = null,
      size = 24,
      _showBadge = false,
      _selected = selected;

  final IconData symbol;
  final Color? color;
  final double size;
  final bool _showBadge;
  final bool _selected;

  IconData get _glyph {
    final regular = UIconsPro.regularRounded;
    final bold = UIconsPro.boldRounded;
    return switch (symbol) {
      Icons.pets_rounded when !_showBadge => _selected ? bold.paw : regular.paw,
      Icons.fitness_center_rounded =>
        _selected ? bold.dumbbell_horizontal : regular.dumbbell_horizontal,
      Icons.calendar_month_rounded =>
        _selected ? bold.calendar_days : regular.calendar_days,
      Icons.tune_rounded =>
        _selected ? bold.settings_sliders : regular.settings_sliders,
      Icons.notifications_active_rounded => regular.bell_ring,
      Icons.new_releases_rounded => regular.badge_check,
      Icons.person_rounded => regular.user,
      _ => symbol,
    };
  }

  @override
  Widget build(BuildContext context) {
    if (!_showBadge) {
      if (symbol == Icons.groups_rounded) {
        return ExcludeSemantics(
          child: Image.asset(
            'assets/images/gymiau-navigation.png',
            key: const Key('gymiau-navigation-icon'),
            width: size + 4,
            height: size,
            fit: BoxFit.contain,
            color:
                IconTheme.of(context).color ??
                Theme.of(context).colorScheme.onSurface,
            colorBlendMode: BlendMode.srcIn,
          ),
        );
      }
      return ExcludeSemantics(
        child: Icon(_glyph, size: size, color: color),
      );
    }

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
        child: Icon(_glyph, size: size * 0.74, color: ink),
      ),
    );
  }
}
