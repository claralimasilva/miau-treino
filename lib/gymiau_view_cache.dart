import 'dart:typed_data';

import 'cloud_client.dart';
import 'gymiau_client.dart';

/// Volatile, session-scoped snapshots of first pages. Session replacement
/// (including token rotation) deliberately starts a cold cache.
class GymiauViewCache<T> {
  GymiauViewCache({this.capacity = 24, this.maxBytes});

  final int capacity;
  final int? maxBytes;

  int _bytes(T value) => value is Uint8List ? value.lengthInBytes : 0;

  void _trim(_Views<T> scope) {
    final limit = maxBytes;
    var bytes = limit == null
        ? 0
        : scope.entries.values.fold(
            0,
            (sum, entry) => sum + _bytes(entry.value),
          );
    while (scope.entries.length > capacity ||
        (limit != null && bytes > limit)) {
      final removed = scope.entries.remove(scope.entries.keys.first)!;
      if (limit != null) bytes -= _bytes(removed.value);
    }
  }

  final _sessions = Expando<_Views<T>>();
  static const freshFor = Duration(seconds: 15);
  static const retainFor = Duration(minutes: 1);

  _Views<T>? _scope(MiauCloud cloud, String user) {
    final session = cloud.session;
    if (session == null || cloud.userId != user) {
      _sessions[cloud] = null;
      return null;
    }
    final current = _sessions[cloud];
    if (current != null && identical(current.session, session)) {
      return current;
    }
    return _sessions[cloud] = _Views<T>(session);
  }

  ({T value, bool fresh})? peek(MiauCloud cloud, String user, Object key) {
    final scope = _scope(cloud, user);
    final entry = scope?.entries.remove(key);
    if (entry == null) return null;
    final age = DateTime.now().difference(entry.time);
    if (age.isNegative || age >= retainFor) return null;
    scope!.entries[key] = entry;
    return (value: entry.value, fresh: age < freshFor);
  }

  void update(MiauCloud cloud, String user, Object key, T Function(T) apply) {
    final scope = _scope(cloud, user);
    final entry = scope?.entries[key];
    if (entry != null) {
      scope!.entries[key] = (value: apply(entry.value), time: entry.time);
    }
  }

  void invalidate(MiauCloud cloud, String user, [Object? key]) {
    final scope = _scope(cloud, user);
    if (scope == null) return;
    if (key == null) {
      scope.entries.clear();
      scope.requests.clear();
    } else {
      scope.entries.remove(key);
      scope.requests.remove(key);
    }
  }

  Future<T> read(
    MiauCloud cloud,
    String user,
    Object key,
    Future<T> Function() fetch,
  ) {
    final scope = _scope(cloud, user);
    if (scope == null) return fetch();
    final pending = scope.requests[key];
    if (pending != null) return pending;
    late final Future<T> request;
    request = Future<T>.microtask(fetch)
        .then((value) {
          if (identical(scope.requests[key], request) &&
              identical(cloud.session, scope.session) &&
              cloud.userId == user) {
            scope.entries.remove(key);
            scope.entries[key] = (value: value, time: DateTime.now());
            _trim(scope);
          }
          return value;
        })
        .onError<Object>((error, stack) {
          if (identical(scope.requests[key], request)) {
            scope.entries.remove(key);
          }
          Error.throwWithStackTrace(error, stack);
        })
        .whenComplete(() {
          if (identical(scope.requests[key], request)) {
            scope.requests.remove(key);
          }
        });
    scope.requests[key] = request;
    return request;
  }
}

class _Views<T> {
  _Views(this.session);
  final Object session;
  final entries = <Object, ({T value, DateTime time})>{};
  final requests = <Object, Future<T>>{};
}

final gymiauCommentViews = GymiauViewCache<Map<String, dynamic>>();

final gymiauFeedViews =
    GymiauViewCache<({GymiauGroup group, List<Map<String, dynamic>> rows})>();
final gymiauMyPostViews = GymiauViewCache<List<Map<String, dynamic>>>();

/// Reuse private image bytes briefly only within the same session and group.
final gymiauFeedMedia = GymiauViewCache<Uint8List>(
  capacity: 16,
  maxBytes: 4 * 1024 * 1024,
);
