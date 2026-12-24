import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'cloud_client.dart';
import 'cloud_payload.dart';
import 'training_store.dart';

final trainingCloudClient = MiauCloud(http.Client());
bool trainingCloudBusy = false;
const trainingAutoKey = 'miau_treino_cloud_auto_v1';
const trainingOwnerKey = 'miau_treino_cloud_owner_v1';
const trainingLastSyncKey = 'miau_treino_cloud_last_sync_v1';
const trainingSyncInterval = Duration(days: 7);

Future<void> automaticTrainingSync(
  TrainingStore store,
  bool Function() canApply, {
  MiauCloud? client,
  DateTime? now,
}) async {
  if (trainingCloudBusy ||
      store.cloudApplying ||
      store.workoutActive ||
      !canApply()) {
    return;
  }
  trainingCloudBusy = true;
  try {
    final prefs = await SharedPreferences.getInstance();
    if (!(prefs.getBool(trainingAutoKey) ?? false)) return;
    final cloud = client ?? trainingCloudClient;
    if (cloud.session == null) await cloud.readSession();
    final user = cloud.userId;
    if (user == null || prefs.getString(trainingOwnerKey) != user) return;
    final currentTime = (now ?? DateTime.now()).millisecondsSinceEpoch;
    final lastSync = prefs.getInt(trainingLastSyncKey) ?? 0;
    if (currentTime - lastSync < trainingSyncInterval.inMilliseconds) return;
    final key = 'miau_treino_cloud_base_$user';
    final raw = prefs.getString(key);
    if (raw == null) return;
    final base = jsonDecode(raw) as CloudMap;
    final local = await trainingCloudPayload(store);
    final remote = await cloud.fetch();
    if (cloud.userId != user || prefs.getString(trainingOwnerKey) != user) {
      return;
    }
    // A removed backup must not be silently recreated.
    if (remote == null) {
      await prefs.setBool(trainingAutoKey, false);
      return;
    }
    final plan = TrainingMerge(local, remote.payload, base: base);
    final next = plan.resolve({});
    if (plan.conflicts.isNotEmpty || !canApply() || store.workoutActive) {
      return;
    }
    if (!cloudEqual(local, await trainingCloudPayload(store))) return;
    if (!canApply() || store.workoutActive) return;
    store.cloudApplying = true;
    try {
      if (!cloudEqual(next, remote.payload)) {
        await cloud.upload(next, expectedRevision: remote.revision);
      }
      if (cloud.userId != user ||
          prefs.getString(trainingOwnerKey) != user ||
          !canApply() ||
          store.workoutActive ||
          !cloudEqual(local, await trainingCloudPayload(store))) {
        return;
      }
      if (!cloudDataEqual(local, next)) {
        await validateTrainingCloud(next).restore(store);
      }
      if (!await prefs.setString(key, jsonEncode(next))) {
        throw const CloudFailure('Não foi possível registrar a sincronização.');
      }
      if (!await prefs.setInt(trainingLastSyncKey, currentTime)) {
        throw const CloudFailure(
          'Não foi possível registrar a data da sincronização.',
        );
      }
    } finally {
      store.cloudApplying = false;
    }
  } catch (_) {
    // Offline changes remain on the device; retry on a later foreground tick.
  } finally {
    trainingCloudBusy = false;
  }
}

Future<void> signOutTrainingForReset() async {
  if (trainingCloudBusy) {
    throw const CloudFailure('Sincronização em andamento.');
  }
  trainingCloudBusy = true;
  try {
    await trainingCloudClient.signOut();
  } finally {
    trainingCloudBusy = false;
  }
}
