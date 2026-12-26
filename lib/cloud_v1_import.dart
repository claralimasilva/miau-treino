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
    required this.legacyRevision,
    required String legacy,
    required String local,
    required String candidate,
  }) : _planner = planner,
       _legacy = legacy,
       _local = local,
       _candidate = candidate;

  final V1ImportPlanner _planner;
  final String owner;
  final int accountGeneration;
  final int legacyRevision;
  final String _legacy, _local, _candidate;

  CloudMap get legacyPayload => jsonDecode(_legacy) as CloudMap;
  CloudMap get proposedPayload => jsonDecode(_candidate) as CloudMap;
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
    if (cloud.userId != owner || cloud.accountRevision.value != generation) {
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
    final raw = await TrainingBackup.encode(store);
    await store.waitForWrites();
    requireStableLocal();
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
    final generation = cloud.accountRevision.value;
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
    final legacyPayload = _snapshot(legacy.payload);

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

    // No common base is assumed. Preserve all non-conflicting data; an
    // unresolved conflict cannot silently select a local or remote value.
    final merge = TrainingMerge(
      jsonDecode(local) as CloudMap,
      jsonDecode(legacyPayload) as CloudMap,
    );
    final candidate = merge.resolve(const <String>{});
    if (merge.conflicts.isNotEmpty || candidate['version'] != 2) {
      throw const CloudFailure(
        'Os backups têm diferenças que precisam de resolução explícita.',
      );
    }
    validateTrainingCloud(candidate);
    return V1ImportPlan._(
      planner: this,
      owner: owner,
      accountGeneration: generation,
      legacyRevision: legacy.revision,
      legacy: legacyPayload,
      local: local,
      candidate: _snapshot(candidate),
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

  /// Revalidate a confirmed preview before any future creation. This
  /// candidate never calls uploadIsolatedBackup, even if every read succeeds.
  /// A durable server receipt/tombstone and atomic cross-device claim are
  /// required to prevent importing a deleted V2 from the old V1 again.
  Future<Never> requestCreate(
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
    final legacy = await cloud.fetchLegacyV1ForIsolatedImport(
      expectedOwner: plan.owner,
      expectedGeneration: plan.accountGeneration,
    );
    _requireAccount(plan.owner, plan.accountGeneration);
    if (legacy == null ||
        legacy.revision != plan.legacyRevision ||
        _snapshot(legacy.payload) != plan._legacy) {
      throw const CloudFailure('O backup V1 mudou. Prepare outro plano.');
    }

    final v2 = await cloud.fetchIsolatedBackup(
      expectedOwner: plan.owner,
      expectedGeneration: plan.accountGeneration,
    );
    _requireAccount(plan.owner, plan.accountGeneration);
    if (v2 != null) {
      throw const CloudFailure('Já existe backup V2. Não será substituído.');
    }
    if (await _localSnapshot() != plan._local) {
      throw const CloudFailure('Os dados locais mudaram. Prepare outro plano.');
    }
    _requireAccount(plan.owner, plan.accountGeneration);

    // Empty V2 now is not proof the owner never imported. V1 could change or
    // another device could import after these reads. No client flag or local
    // receipt can supply the absent atomic server contract.
    throw const CloudFailure(
      'Importação não habilitada: falta a proteção durável da nuvem.',
      code: 'v2_import_contract_missing',
    );
  }
}
