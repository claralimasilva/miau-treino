import 'package:flutter/foundation.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'workout_screen_awake_native.dart'
    if (dart.library.js_interop) 'workout_screen_awake_web.dart';

// Exercises the actual session route in widget tests without platform calls.
@visibleForTesting
void Function(bool)? workoutScreenAwakeOverride;

/// Keeps only the current, foreground workout route visible. Rest remains
/// part of the active workout; an overlay, manual exit or background releases
/// the screen immediately without touching the workout's absolute clock.
class WorkoutScreenAwake extends StatefulWidget {
  const WorkoutScreenAwake({
    super.key,
    required this.active,
    required this.child,
  });

  final bool active;
  final Widget child;

  @override
  State<WorkoutScreenAwake> createState() => _WorkoutScreenAwakeState();
}

class _WorkoutScreenAwakeState extends State<WorkoutScreenAwake>
    with WidgetsBindingObserver {
  late final _override = workoutScreenAwakeOverride;
  late final _platform = _override == null
      ? WorkoutScreenAwakePlatform()
      : null;
  bool _routeCurrent = false;
  bool _foreground = false;
  bool _requested = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _foreground =
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _routeCurrent = ModalRoute.isCurrentOf(context) == true;
    _update();
  }

  @override
  void didUpdateWidget(covariant WorkoutScreenAwake oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active) _update();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _update();
  }

  void _update() {
    final active = widget.active && _routeCurrent && _foreground;
    if (_requested == active) return;
    _requested = active;
    _override?.call(active);
    _platform?.setActive(active);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_requested) {
      _override?.call(false);
    }
    _platform?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
