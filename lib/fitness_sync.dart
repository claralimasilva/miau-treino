import 'dart:convert';

import 'cloud_auto.dart';
import 'cloud_client.dart';
import 'fitness_connect.dart';
import 'fitness_consent.dart';
import 'fitness_work.dart';
import 'fitness_publish.dart';
import 'models.dart';
import 'platform_support.dart';

// Foreground publication only; native worker detects locally.
const _cacheLifetime = Duration(days: 8);

Map<String, int> fitnessDeliveryCache(Object? value, String user, DateTime now) {
  if (value is! Map || value['user'] != user || value['keys'] is! Map) {
    return {};
  }
  final keys = value['keys'] as Map;
  final oldest = now.subtract(_cacheLifetime).millisecondsSinceEpoch;
  final latest = now.millisecondsSinceEpoch;
  return {
    for (final entry in keys.entries)
      if (entry.key is String &&
          RegExp(r'^fitness:[0-9a-f]{64}
Future<FitnessWorkStatus> refreshFitnessWork({
  bool scan = true,
  bool cloudLockHeld = false,
  List<WorkoutRecord>? history,
}) async {
  const work = FitnessWork();
  if (!isAndroidPlatform) return const FitnessWorkStatus();
  if (trainingCloudBusy && !cloudLockHeld) return work.status();
  if (!cloudLockHeld) trainingCloudBusy = true;
  try {
    final cloud = trainingCloudClient;
    await cloud.readSession();
    final user = cloud.userId;
    final consent = user == null
        ? null
        : await FitnessConsentStore(cloud).load(user);
    if (user == null ||
        consent == null ||
        consent.mode != FitnessCheckinMode.automatic) {
      await work.stop();
      return const FitnessWorkStatus();
    }
    final status = await const FitnessConnect().status();
    if (!status.exerciseGranted) {
      await FitnessConsentStore(cloud).clear();
      return const FitnessWorkStatus();
    }
    // Refresh the actual account session before granting a bounded native lease.
    await cloud.headers();
    final expiry = cloud.session?['local_expiry'];
    if (cloud.userId != user || expiry is! num) {
      await work.stop();
      return const FitnessWorkStatus();
    }
    await work.configure(
      owner: user,
      activated: consent.activatedAt,
      expires: expiry.toInt(),
      background: status.backgroundAvailable && status.backgroundGranted,
    );
    final result = await work.status(scan: scan);
    if (scan && history != null) {
      const connect = FitnessConnect();
      final sessions = await connect.readRecentSessions();
      final delivered = await _deliveryCache(cloud, user);
      var attempted = 0;
      for (final session in sessions.reversed) {
        if (attempted >= 3) break;
        final key = fitnessSessionKey(user, session);
        if (delivered.containsKey(key)) continue;
        if (!consent.allowsAutomatic(
              session,
              currentUser: user,
              exerciseGranted: true,
              now: DateTime.now().toUtc(),
            ) ||
            possiblySameWorkout(session, history)) {
          continue;
        }
        attempted++;
        final receipt = await publishFitnessSession(
          cloud: cloud,
          connect: connect,
          consent: consent,
          session: session,
          groups: consent.groups,
          automatic: true,
        );
        if (receipt.published || receipt.deleted) {
          await _rememberDelivery(cloud, user, delivered, key);
        }
      }
    }
    return result;
  } finally {
    if (!cloudLockHeld) trainingCloudBusy = false;
  }
}

Future<void> refreshFitnessWorkQuietly({List<WorkoutRecord>? history}) async {
  try {
    await refreshFitnessWork(history: history);
  } catch (_) {
    // Optional integration never blocks the workout or startup.
  }
}
).hasMatch(entry.key as String) &&
          entry.value is int &&
          (entry.value as int) >= oldest &&
          (entry.value as int) <= latest)
        entry.key as String: entry.value as int,
  };
}

Future<Map<String, int>> _deliveryCache(MiauCloud cloud, String user) async {
  try {
    final raw = await cloud.secure.read(key: MiauCloud.fitnessDeliveryKey);
    return fitnessDeliveryCache(
      raw == null ? null : jsonDecode(raw),
      user,
      DateTime.now(),
    );
  } catch (_) {
    return {};
  }
}

Future<void> _rememberDelivery(
  MiauCloud cloud,
  String user,
  Map<String, int> cache,
  String key,
) async {
  if (cloud.userId != user) return;
  cache[key] = DateTime.now().millisecondsSinceEpoch;
  final ordered = cache.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  try {
    await cloud.secure.write(
      key: MiauCloud.fitnessDeliveryKey,
      value: jsonEncode({
        'user': user,
        'keys': Map.fromEntries(ordered.take(256)),
      }),
    );
  } catch (_) {
    // The server's unique key remains authoritative.
  }
}

Future<FitnessWorkStatus> refreshFitnessWork({
  bool scan = true,
  bool cloudLockHeld = false,
  List<WorkoutRecord>? history,
}) async {
  const work = FitnessWork();
  if (!isAndroidPlatform) return const FitnessWorkStatus();
  if (trainingCloudBusy && !cloudLockHeld) return work.status();
  if (!cloudLockHeld) trainingCloudBusy = true;
  try {
    final cloud = trainingCloudClient;
    await cloud.readSession();
    final user = cloud.userId;
    final consent = user == null
        ? null
        : await FitnessConsentStore(cloud).load(user);
    if (user == null ||
        consent == null ||
        consent.mode != FitnessCheckinMode.automatic) {
      await work.stop();
      return const FitnessWorkStatus();
    }
    final status = await const FitnessConnect().status();
    if (!status.exerciseGranted) {
      await FitnessConsentStore(cloud).clear();
      return const FitnessWorkStatus();
    }
    // Refresh the actual account session before granting a bounded native lease.
    await cloud.headers();
    final expiry = cloud.session?['local_expiry'];
    if (cloud.userId != user || expiry is! num) {
      await work.stop();
      return const FitnessWorkStatus();
    }
    await work.configure(
      owner: user,
      activated: consent.activatedAt,
      expires: expiry.toInt(),
      background: status.backgroundAvailable && status.backgroundGranted,
    );
    final result = await work.status(scan: scan);
    if (scan && history != null) {
      const connect = FitnessConnect();
      final sessions = await connect.readRecentSessions();
      for (final session in sessions.take(20)) {
        if (!consent.allowsAutomatic(
              session,
              currentUser: user,
              exerciseGranted: true,
              now: DateTime.now().toUtc(),
            ) ||
            possiblySameWorkout(session, history)) {
          continue;
        }
        await publishFitnessSession(
          cloud: cloud,
          connect: connect,
          consent: consent,
          session: session,
          groups: consent.groups,
          automatic: true,
        );
      }
    }
    return result;
  } finally {
    if (!cloudLockHeld) trainingCloudBusy = false;
  }
}

Future<void> refreshFitnessWorkQuietly({List<WorkoutRecord>? history}) async {
  try {
    await refreshFitnessWork(history: history);
  } catch (_) {
    // Optional integration never blocks the workout or startup.
  }
}
