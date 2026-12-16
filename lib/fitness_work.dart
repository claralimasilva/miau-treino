import 'package:flutter/services.dart';

import 'platform_support.dart';

class FitnessWorkStatus {
  const FitnessWorkStatus({
    this.active = false,
    this.pending = 0,
    this.lastScan,
  });

  final bool active;
  final int pending;
  final DateTime? lastScan;

  factory FitnessWorkStatus.fromPlatform(Map<String, dynamic> data) {
    final active = data['active'] == true;
    final count = data['pending'];
    final stamp = data['lastScanMs'];
    return FitnessWorkStatus(
      active: active,
      pending: active && count is int && count >= 0 ? count : 0,
      lastScan: active && stamp is int && stamp > 0
          ? DateTime.fromMillisecondsSinceEpoch(stamp)
          : null,
    );
  }
}

class FitnessWork {
  const FitnessWork();
  static const _channel = MethodChannel('com.clara.miautreino/fitness');

  Future<void> configure({
    required String owner,
    required DateTime activated,
    required int expires,
    required bool background,
  }) async {
    if (!isAndroidPlatform) return;
    await _channel.invokeMethod<void>('configureFitnessWork', {
      'owner': owner,
      'activated': activated.millisecondsSinceEpoch,
      'expires': expires,
      'background': background,
    });
  }

  Future<void> stop() async {
    if (!isAndroidPlatform) return;
    await _channel.invokeMethod<void>('stopFitnessWork');
  }

  Future<FitnessWorkStatus> status({bool scan = false}) async {
    if (!isAndroidPlatform) return const FitnessWorkStatus();
    final data = await _channel.invokeMapMethod<String, dynamic>(
      scan ? 'scanFitnessWork' : 'fitnessWorkStatus',
    );
    if (data == null) throw PlatformException(code: 'fitness_work_failed');
    return FitnessWorkStatus.fromPlatform(data);
  }
}
