import 'cloud_auto.dart';
import 'fitness_connect.dart';
import 'fitness_consent.dart';
import 'fitness_work.dart';
import 'fitness_publish.dart';
import 'models.dart';
import 'platform_support.dart';

// Foreground publication only; native worker detects locally.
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
