import 'dart:async';

import 'package:flutter/services.dart';

import 'platform_support.dart';

class WorkoutScreenAwakePlatform {
  static const _channel = MethodChannel(
    'com.clara.miautreino/workout_screen_awake',
  );

  bool _active = false;

  void setActive(bool value) {
    if (_active == value) return;
    _active = value;
    if (isAndroidPlatform) unawaited(_send(value));
  }

  Future<void> _send(bool value) async {
    try {
      await _channel.invokeMethod<void>('setActive', value);
    } catch (_) {
      // Optional platform support must never interrupt the workout.
    }
  }

  void dispose() => setActive(false);
}
