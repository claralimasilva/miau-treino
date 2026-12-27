import 'dart:convert';

import 'data_backup.dart';
import 'training_store.dart';

typedef CloudMap = Map<String, dynamic>;

Future<CloudMap> trainingCloudPayload(TrainingStore store) async =>
    jsonDecode(await TrainingBackup.encode(store, forCloud: true)) as CloudMap;

bool _containsActiveDraft(Object? value) {
  if (value is Map) {
    return value.keys.any(
          (key) => key == 'activeSession' || key == 'setDrafts',
        ) ||
        value.values.any(_containsActiveDraft);
  }
  return value is List && value.any(_containsActiveDraft);
}

TrainingBackup validateTrainingCloud(CloudMap payload) {
  final version = payload['version'];
  if ((version != 1 && version != 2) || _containsActiveDraft(payload)) {
    throw const FormatException(
      'Versão ou sessão de backup na nuvem incompatível.',
    );
  }
  final backup = TrainingBackup.decode(jsonEncode(payload));
  if (version == 1 && TrainingBackup.requiresV2Metrics(backup.data)) {
    throw const FormatException('Dados por série exigem backup V2.');
  }
  final history = (payload['data'] as Map)['history'] as List;
  final identities = <String>{};
  for (final row in history) {
    if (!identities.add(recordIdentity(CloudMap.from(row as Map)))) {
      throw const FormatException(
        'O histórico contém sessões com identificadores repetidos. Nenhum dado foi sobrescrito.',
      );
    }
  }
  return backup;
}

Object? canonicalCloud(Object? value) {
  if (value is Map) {
    final keys = value.keys.cast<String>().toList()..sort();
    return {for (final key in keys) key: canonicalCloud(value[key])};
  }
  if (value is List) return value.map(canonicalCloud).toList();
  return value;
}

bool cloudEqual(Object? a, Object? b) =>
    jsonEncode(canonicalCloud(a)) == jsonEncode(canonicalCloud(b));

/// Envelope negotiation does not change the user's data or require a restore.
bool cloudDataEqual(CloudMap a, CloudMap b) =>
    cloudEqual({...a}..remove('version'), {...b}..remove('version'));

/// A V2 backup remains V2 after its last measured record is removed. A base
/// or remote already using V2 is evidence of the negotiated envelope version.
CloudMap preserveCloudVersion(
  CloudMap payload, {
  CloudMap? remote,
  CloudMap? base,
}) {
  validateTrainingCloud(payload);
  if (remote != null) validateTrainingCloud(remote);
  if (base != null) validateTrainingCloud(base);
  final version =
      payload['version'] == 2 ||
          remote?['version'] == 2 ||
          base?['version'] == 2
      ? 2
      : 1;
  return {...payload, 'version': version};
}

String recordIdentity(CloudMap row) => row['id'] is String
    ? jsonEncode(['id', row['id']])
    : jsonEncode(['legacy', row['workoutId'] ?? row['name'], row['date']]);

bool _actualSetValues(Object? raw) =>
    raw is List &&
    raw.whereType<Map>().any(
      (set) => set['measured'] == true || set['reps'] == 0 || set['seconds'] == 0,
    );

bool _actualHistoryRow(Object? row) =>
    row is Map && _actualSetValues(row['performedSets']);

/// A direct cloud restore must never discard already recorded actual values.
/// The merge UI can instead reconcile conflicts explicitly.
bool preservesLocalActualSets(CloudMap local, CloudMap incoming) {
  validateTrainingCloud(local);
  validateTrainingCloud(incoming);
  final rows = (local['data'] as Map)['history'] as List;
  final next = {
    for (final row in ((incoming['data'] as Map)['history'] as List))
      recordIdentity(CloudMap.from(row as Map)): row,
  };
  for (final row in rows.whereType<Map>()) {
    if (!_actualHistoryRow(row)) continue;
    final match = next[recordIdentity(CloudMap.from(row))];
    if (match is! Map ||
        !cloudEqual(row['performedSets'], match['performedSets']) ||
        (row['id'] is! String && !cloudEqual(row, match))) {
      return false;
    }
  }
  return true;
}

class TrainingMerge {
  TrainingMerge(this.local, this.remote, {this.base});
  final CloudMap local;
  final CloudMap remote;
  final CloudMap? base;

  final conflicts = <String>[];

  bool get _hasV2Envelope =>
      local['version'] == 2 ||
      remote['version'] == 2 ||
      base?['version'] == 2;

  CloudMap resolve(Set<String> useRemote) {
    conflicts.clear();
    final normalized = preserveCloudVersion(local, remote: remote, base: base);
    final version = normalized['version'];
    final previous = base;
    final result = _mergeMap(
      '',
      normalized,
      {...remote, 'version': version},
      previous == null ? null : {...previous, 'version': version},
      useRemote,
    );
    validateTrainingCloud(result);
    return result;
  }

  Object? _choose(
    String path,
    Object? l,
    Object? r,
    Object? b,
    Set<String> useRemote,
  ) {
    if (cloudEqual(l, r)) return l;
    // An ancestor-level equality shortcut can otherwise accept a legacy
    // snapshot wholesale and discard measured series before reaching them.
    if (_hasV2Envelope) {
      if (path == '/data' && l is Map && r is Map) {
        return _mergeMap(
          path,
          CloudMap.from(l),
          CloudMap.from(r),
          b == null ? null : CloudMap.from(b as Map),
          useRemote,
        );
      }
      if (path == '/data/history' && l is List && r is List) {
        return _mergeRows(path, l, r, b as List?, useRemote);
      }
      final historyRow =
          path.startsWith('/data/history/') &&
          !path.substring('/data/history/'.length).contains('/');
      if (historyRow && (_actualHistoryRow(l) || _actualHistoryRow(r))) {
        if (l is Map && r is Map) {
          // Only a stable record ID justifies combining measurements with
          // other fields. The legacy date/name identity is not proof.
          if (l['id'] is String && l['id'] == r['id']) {
            return _mergeMap(
              path,
              CloudMap.from(l),
              CloudMap.from(r),
              b == null ? null : CloudMap.from(b as Map),
              useRemote,
            );
          }
          conflicts.add(path);
          return useRemote.contains(path) ? r : l;
        }
        if (b != null &&
            ((r == null &&
                    _actualHistoryRow(l) &&
                    remote['version'] == 1) ||
                (l == null &&
                    _actualHistoryRow(r) &&
                    local['version'] == 1))) {
          // A legacy envelope on either side cannot prove that an actual
          // history record was deliberately deleted. Require a choice.
          conflicts.add(path);
          return useRemote.contains(path) ? r : l;
        }
      }
      if (path.endsWith('/performedSets')) {
        final leftActual = _actualSetValues(l);
        final rightActual = _actualSetValues(r);
        if (leftActual && !rightActual) return l;
        if (rightActual && !leftActual) return r;
      }
    }
    if ((path == '/workoutReminder' ||
            path.endsWith('/performedSets') ||
            path.endsWith('/weeklyPlan')) &&
        (l == null || r == null)) {
      return l ?? r;
    }
    if (base != null && cloudEqual(l, b)) return r;
    if (base != null && cloudEqual(r, b)) return l;
    if (base == null && (l == null || r == null)) return l ?? r;
    if (l is Map && r is Map && (b == null || b is Map)) {
      return _mergeMap(
        path,
        CloudMap.from(l),
        CloudMap.from(r),
        b == null ? null : CloudMap.from(b as Map),
        useRemote,
      );
    }
    if (l is List &&
        r is List &&
        (path.endsWith('/workouts') ||
            path.endsWith('/exercises') ||
            path.endsWith('/history'))) {
      return _mergeRows(path, l, r, b as List?, useRemote);
    }
    conflicts.add(path);
    return useRemote.contains(path) ? r : l;
  }

  CloudMap _mergeMap(
    String path,
    CloudMap l,
    CloudMap r,
    CloudMap? b,
    Set<String> useRemote,
  ) {
    final result = <String, dynamic>{};
    for (final key in {...l.keys, ...r.keys, ...?b?.keys}) {
      final value = _choose('$path/$key', l[key], r[key], b?[key], useRemote);
      if (value != null ||
          (l.containsKey(key) && l[key] == null) ||
          (r.containsKey(key) && r[key] == null)) {
        result[key] = value;
      }
    }
    return result;
  }

  List<dynamic> _mergeRows(
    String path,
    List l,
    List r,
    List? b,
    Set<String> useRemote,
  ) {
    CloudMap index(List? values) => {
      for (final value in values ?? [])
        if (value is Map)
          (path.endsWith('/history')
                  ? recordIdentity(CloudMap.from(value))
                  : value['id'] as String):
              value,
    };
    final a = index(l), z = index(r), old = index(b);
    final rows = <String, dynamic>{};
    for (final id in {...a.keys, ...z.keys, ...old.keys}) {
      final row = _choose(
        '$path/${Uri.encodeComponent(id)}',
        a[id],
        z[id],
        old[id],
        useRemote,
      );
      if (row != null) rows[id] = row;
    }
    if (path.endsWith('/history')) {
      final result = rows.values.toList();
      result.sort(
        (a, b) => DateTime.parse(
          b['date'] as String,
        ).compareTo(DateTime.parse(a['date'] as String)),
      );
      return result;
    }

    // Compare only surviving IDs common to the two devices: additions and
    // deletions are merged independently of a deliberate order change.
    final common = a.keys
        .toSet()
        .intersection(z.keys.toSet())
        .intersection(rows.keys.toSet());
    List<String> orderOf(CloudMap map) =>
        map.keys.where(common.contains).toList();
    final left = orderOf(a), right = orderOf(z), before = orderOf(old);
    bool remoteOrder = false;
    if (!cloudEqual(left, right)) {
      if (b != null && cloudEqual(left, before)) {
        remoteOrder = true;
      } else if (b == null || !cloudEqual(right, before)) {
        final orderPath = '$path/@order';
        conflicts.add(orderPath);
        remoteOrder = useRemote.contains(orderPath);
      }
    }
    final preferred = remoteOrder ? z : a;
    final other = remoteOrder ? a : z;
    final ids = preferred.keys.where(rows.containsKey).toList();
    // Preserve newly added rows from the other device, using their nearest
    // existing neighbour as an insertion point rather than losing them.
    final secondary = other.keys.where(rows.containsKey).toList();
    for (var i = 0; i < secondary.length; i++) {
      final id = secondary[i];
      if (ids.contains(id)) continue;
      var insertAt = 0;
      if (i > 0 && ids.contains(secondary[i - 1])) {
        insertAt = ids.indexOf(secondary[i - 1]) + 1;
      } else {
        final after = secondary.skip(i + 1).where(ids.contains).firstOrNull;
        if (after != null) {
          insertAt = ids.indexOf(after);
        } else {
          insertAt = ids.length;
        }
      }
      ids.insert(insertAt, id);
    }
    for (final id in rows.keys) {
      if (!ids.contains(id)) ids.add(id);
    }
    return [for (final id in ids) rows[id]];
  }
}
