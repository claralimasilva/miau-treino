import 'dart:convert';

import 'data_backup.dart';
import 'training_store.dart';

typedef CloudMap = Map<String, dynamic>;

Future<CloudMap> trainingCloudPayload(TrainingStore store) async =>
    jsonDecode(await TrainingBackup.encode(store)) as CloudMap;

TrainingBackup validateTrainingCloud(CloudMap payload) =>
    TrainingBackup.decode(jsonEncode(payload));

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

String recordIdentity(CloudMap row) =>
    jsonEncode([row['workoutId'] ?? row['name'], row['date']]);

class TrainingMerge {
  TrainingMerge(this.local, this.remote, {this.base});
  final CloudMap local;
  final CloudMap remote;
  final CloudMap? base;

  final conflicts = <String>[];

  CloudMap resolve(Set<String> useRemote) {
    conflicts.clear();
    validateTrainingCloud(local);
    validateTrainingCloud(remote);
    if (base != null) validateTrainingCloud(base!);
    final result = _mergeMap('', local, remote, base, useRemote);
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
  ) => {
    for (final key in {...l.keys, ...r.keys, ...?b?.keys})
      key: _choose('$path/$key', l[key], r[key], b?[key], useRemote),
  };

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
    final result = <dynamic>[];
    for (final id in {...a.keys, ...z.keys, ...old.keys}) {
      final row = _choose('$path/$id', a[id], z[id], old[id], useRemote);
      if (row != null) result.add(row);
    }
    if (path.endsWith('/history')) {
      result.sort(
        (a, b) => (b['date'] as String).compareTo(a['date'] as String),
      );
    }
    return result;
  }
}
