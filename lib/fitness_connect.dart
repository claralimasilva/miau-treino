import 'package:flutter/services.dart';

import 'platform_support.dart';
import 'fitness_session.dart';

enum FitnessAvailability { unsupported, providerRequired, available }

class FitnessStatus {
  const FitnessStatus({
    required this.availability,
    this.exerciseGranted = false,
    this.backgroundAvailable = false,
    this.backgroundGranted = false,
  });

  final FitnessAvailability availability;
  final bool exerciseGranted;
  final bool backgroundAvailable;
  final bool backgroundGranted;

  factory FitnessStatus.fromPlatform(Map<String, dynamic> data) {
    final availability = switch (data['availability']) {
      'available' => FitnessAvailability.available,
      'providerRequired' => FitnessAvailability.providerRequired,
      _ => FitnessAvailability.unsupported,
    };
    final available = availability == FitnessAvailability.available;
    final backgroundAvailable =
        available && data['backgroundAvailable'] == true;
    return FitnessStatus(
      availability: availability,
      exerciseGranted: available && data['exerciseGranted'] == true,
      backgroundAvailable: backgroundAvailable,
      backgroundGranted:
          backgroundAvailable && data['backgroundGranted'] == true,
    );
  }
}

class FitnessConnect {
  const FitnessConnect();

  static const _channel = MethodChannel('com.clara.miautreino/fitness');

  Future<FitnessStatus> status() => _call('status');

  Future<FitnessStatus> requestExercisePermission() =>
      _call('requestExercisePermission');

  Future<FitnessStatus> revokePermissions() => _call('revokePermissions');

  Future<FitnessStatus> requestBackgroundPermission() =>
      _call('requestBackgroundPermission');

  Future<FitnessStatus> _call(String method) async {
    if (!isAndroidPlatform) {
      return const FitnessStatus(availability: FitnessAvailability.unsupported);
    }
    final data = await _channel.invokeMapMethod<String, dynamic>(method);
    if (data == null) throw PlatformException(code: 'fitness_access_failed');
    return FitnessStatus.fromPlatform(data);
  }

  Future<List<FitnessSession>> readRecentSessions() async {
    if (!isAndroidPlatform) return const [];
    final records = await _channel.invokeListMethod<Object?>(
      'readRecentSessions',
    );
    if (records == null) throw PlatformException(code: 'fitness_read_failed');
    return FitnessSession.parseAll(records, now: DateTime.now().toUtc());
  }

  Future<void> openSettings() async {
    if (!isAndroidPlatform) return;
    await _channel.invokeMethod<void>('openSettings');
  }
}
