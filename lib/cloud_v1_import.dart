import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'cloud_client.dart';
import 'cloud_payload.dart';
import 'data_backup.dart';
import 'training_store.dart';

/// Immutable, in-memory preview. It is neither a migration receipt nor a
/// permission to write. The complete local backup is never sent by this flow.
class V1ImportPlan {
  V1ImportPlan._({
    required V1ImportPlanner planner,
    required this.owner,
    required this.accountGeneration,
    required LegacyV1ImportSnapshot source,
    required String local,
  }) : _planner = planner,
       _source = source,
       _local = local;

  final V1ImportPlanner _planner;
  final String owner;
  final int accountGeneration;
  final LegacyV1ImportSnapshot _source;
  final String _local;

  int get legacyRevision => _source.revision;
  String get legacyUpdatedAt => _source.updatedAt;
  CloudMap get legacyPayload => _source.payload;
  CloudMap get proposedPayload => {...legacyPayload, 'version': 2};
}

/// A caller must explicitly confirm the very plan it displayed. One-use
/// process-local consent is only a UX guard, not a cross-device claim.
class V1ImportConfirmation {
  V1ImportConfirmation._(this._plan);
  final V1ImportPlan _plan;
  bool _used = false;
}

String _snapshot(Object value) => jsonEncode(canonicalCloud(value));

class V1ImportPlanner {
  V1ImportPlanner({required this.cloud, required this.store});

  final MiauCloud cloud;
  final TrainingStore store;

  void _requirePilot() {
    if (!cloud.isolatedBackupPilot) {
      throw const CloudFailure('Importação V1 para V2 ainda indisponível.');
    }
  }

  void _requireAccount(String owner, int generation) {
    if (cloud.userId != owner ||
        cloud.isolatedSessionGeneration != generation) {
      throw const CloudFailure('A sessão mudou. Prepare outro plano.');
    }
  }

  // Inspect only. Never clear/recover a journal, restore local data, or write
  // preferences. An unresolved recovery copy or active session stops the plan.
  Future<String> _localSnapshot() async {
    await store.waitForWrites();
    final prefs = await SharedPreferences.getInstance();
    void requireStableLocal() {
      if (store.workoutActive ||
          store.activeSession != null ||
          store.loadSkippedData ||
          prefs.containsKey(TrainingStore.restoreJournalKey) ||
          prefs.containsKey(TrainingStore.activeSessionKey) ||
          prefs.containsKey(TrainingStore.recoveryKey)) {
        throw const CloudFailure(
          'Finalize o treino ou recupere o backup local antes de importar.',
        );
      }
    }

    requireStableLocal();
    final data = store.data;
    final raw = await TrainingBackup.encode(store);
    await store.waitForWrites();
    requireStableLocal();
    if (!identical(store.data, data)) {
      throw const CloudFailure('Os dados locais mudaram. Prepare outro plano.');
    }
    final payload = jsonDecode(raw) as CloudMap;
    validateTrainingCloud(payload);
    // Canonical full local backup, including local preferences. Active
    // sessions are disallowed, not removed or added to the cloud payload.
    return _snapshot(payload);
  }

  Future<V1ImportPlan> prepare() async {
    _requirePilot();
    await cloud.headers();
    final owner = cloud.userId;
    if (owner == null || owner.isEmpty) {
      throw const CloudFailure('Entre na sua conta.');
    }
    final generation = cloud.isolatedSessionGeneration;
    final local = await _localSnapshot();
    _requireAccount(owner, generation);

    final legacy = await cloud.fetchLegacyV1ForIsolatedImport(
      expectedOwner: owner,
      expectedGeneration: generation,
    );
    _requireAccount(owner, generation);
    if (legacy == null) {
      throw const CloudFailure('Não existe backup V1 para importar.');
    }

    final v2 = await cloud.fetchIsolatedBackup(
      expectedOwner: owner,
      expectedGeneration: generation,
    );
    _requireAccount(owner, generation);
    if (v2 != null) {
      throw const CloudFailure('Já existe backup V2. Não será substituído.');
    }
    final currentLocal = await _localSnapshot();
    _requireAccount(owner, generation);
    if (local != currentLocal) {
      throw const CloudFailure('Os dados locais mudaram. Prepare outro plano.');
    }

    final source = legacy.payload;
    if (!cloudDataEqual(jsonDecode(local) as CloudMap, source)) {
      throw const CloudFailure(
        'O backup V1 e os dados locais são diferentes. A importação foi bloqueada.',
        code: 'v1_import_local_conflict',
      );
    }
    return V1ImportPlan._(
      planner: this,
      owner: owner,
      accountGeneration: generation,
      source: legacy,
      local: local,
    );
  }

  V1ImportConfirmation confirm(V1ImportPlan plan) {
    _requirePilot();
    if (!identical(plan._planner, this)) {
      throw const CloudFailure('Confirme o plano desta importação.');
    }
    _requireAccount(plan.owner, plan.accountGeneration);
    return V1ImportConfirmation._(plan);
  }

  /// Each attempt needs specific consent. Reconfirming the same in-memory
  /// plan after an uncertain result reuses exactly the same RPC snapshot.
  Future<V1ImportResult> requestCreate(
    V1ImportPlan plan,
    V1ImportConfirmation confirmation,
  ) async {
    _requirePilot();
    if (!identical(plan._planner, this) ||
        !identical(confirmation._plan, plan) ||
        confirmation._used) {
      throw const CloudFailure('Confirme novamente este plano.');
    }
    confirmation._used = true;
    _requireAccount(plan.owner, plan.accountGeneration);
    if (await _localSnapshot() != plan._local) {
      throw const CloudFailure('Os dados locais mudaram. Prepare outro plano.');
    }
    _requireAccount(plan.owner, plan.accountGeneration);

    return cloud.importLegacyV1Once(
      source: plan._source,
      confirmImport: true,
      recheckLocal: () async {
        if (await _localSnapshot() != plan._local) {
          throw const CloudFailure(
            'Os dados locais mudaram. Prepare outro plano.',
          );
        }
      },
    );
  }
}
