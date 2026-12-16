import 'cloud_auto.dart';
import 'fitness_connect.dart';
import 'fitness_consent.dart';
import 'fitness_work.dart';
import 'platform_support.dart';

// Called on foreground entry and from settings. No cloud publication yet.
Future<FitnessWorkStatus> refreshFitnessWork({
  bool scan = true,
  bool cloudLockHeld = false,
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
    return work.status(scan: scan);
  } finally {
    if (!cloudLockHeld) trainingCloudBusy = false;
  }
}

Future<void> refreshFitnessWorkQuietly() async {
  try {
    await refreshFitnessWork();
  } catch (_) {
    // Optional integration never blocks the workout or startup.
  }
}
