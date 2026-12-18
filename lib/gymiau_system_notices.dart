import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'platform_support.dart';

final gymiauSystemNotices = GymiauSystemNotices();

/// Android delivery of inbox events already received by the foreground app.
/// It does not fetch, register a push token, or keep Android work scheduled.
class GymiauSystemNotices {
  GymiauSystemNotices({
    MethodChannel channel = const MethodChannel(
      'com.clara.miautreino/gymiau_notifications',
    ),
    bool Function()? platformSupported,
    DateTime Function()? now,
  }) : _channel = channel,
       _platformSupported = platformSupported ?? (() => isAndroidPlatform),
       _now = now ?? DateTime.now;

  final MethodChannel _channel;
  final bool Function() _platformSupported;
  final DateTime Function() _now;
  Future<void>? _tail;

  bool get supported => _platformSupported();

  static final _uuid = RegExp(
    r'^[a-fA-F0-9]{8}-[a-fA-F0-9]{4}-[a-fA-F0-9]{4}-[a-fA-F0-9]{4}-[a-fA-F0-9]{12}$',
  );
  static const _maxSeen = 160;
  static const _maxPublish = 20;

  String _enabledKey(String user) => 'miau_gymiau_notice_enabled_v1_$user';
  String _seenKey(String user) => 'miau_gymiau_notice_seen_v1_$user';

  Future<T> _serial<T>(Future<T> Function() action) {
    final previous = _tail;
    final result = previous == null
        ? Future<T>.sync(action)
        : previous.then((_) => action());
    late final Future<void> tail;
    void release() {
      if (identical(_tail, tail)) _tail = null;
    }

    tail = result.then<void>(
      (_) => release(),
      onError: (Object _, StackTrace _) {
        release();
      },
    );
    _tail = tail;
    return result;
  }

  /// The local opt-in (independent of whether Android is currently blocking it).
  Future<bool> isEnabled(String user) async {
    if (!supported || !_uuid.hasMatch(user)) return false;
    final prefs = await SharedPreferences.getInstance();
    return prefs.containsKey(_enabledKey(user));
  }

  Future<bool> permissionAvailable() async {
    if (!supported) return false;
    return await _invoke<bool>('status') ?? false;
  }

  /// This is the only permission-prompting method. Call after an explicit tap.
  Future<bool> enable(String user, {bool Function()? isCurrent}) =>
      _serial(() async {
        if (!supported || !_uuid.hasMatch(user) || isCurrent?.call() == false) {
          return false;
        }
        final permitted = await _invoke<bool>('requestPermission');
        if (permitted != true || isCurrent?.call() == false) return false;
        final prefs = await SharedPreferences.getInstance();
        if (isCurrent?.call() == false) return false;
        return prefs.setInt(_enabledKey(user), _now().millisecondsSinceEpoch);
      });

  Future<void> disable(String user) => _serial(() async {
    if (!supported || !_uuid.hasMatch(user)) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_enabledKey(user));
    await _invoke<void>('clear');
  });

  /// Removes currently displayed notices on sign-out/account change.
  Future<void> clear() => _serial(() async {
    if (supported) await _invoke<void>('clear');
  });

  /// Observe a fresh authenticated inbox snapshot, not a local cached page.
  /// [isCurrent] must check both signed-in account and whether the UI is active.
  Future<void> observe({
    required String user,
    required bool Function() isCurrent,
    required Iterable<Map<String, dynamic>> notices,
  }) => _serial(() async {
    if (!supported || !_uuid.hasMatch(user) || !isCurrent()) return;
    final prefs = await SharedPreferences.getInstance();
    final activated = prefs.getInt(_enabledKey(user));
    if (activated == null || !isCurrent()) return;
    final seen = <String>{...?prefs.getStringList(_seenKey(user))};
    final inputs = <String, Map<String, String>>{};
    for (final notice in notices) {
      if (notice['read_at'] != null) continue;
      final rawId = notice['id'];
      final id = rawId is String ? rawId.toLowerCase() : null;
      final kind = notice['kind'];
      final created = DateTime.tryParse('${notice['created_at']}');
      if (id == null ||
          !_uuid.hasMatch(id) ||
          seen.contains(id) ||
          created == null ||
          created.millisecondsSinceEpoch <= activated ||
          (kind != 'comment' && kind != 'reaction' && kind != 'post')) {
        continue;
      }
      inputs[id] = {
        'id': id,
        'kind': kind as String,
        'actorName': notice['actor_name'] is String
            ? notice['actor_name'] as String
            : '',
        if (kind == 'post' && notice['caption'] is String)
          'caption': notice['caption'] as String,
      };
      if (inputs.length == _maxPublish) break;
    }
    if (inputs.isEmpty || !isCurrent() || !await permissionAvailable()) return;
    if (!isCurrent()) return;
    final accepted = await _invoke<List<Object?>>('publish', {
      'items': inputs.values.toList(),
    });
    if (accepted == null || !isCurrent()) return;
    final acknowledged = accepted.whereType<String>().where(inputs.containsKey);
    if (acknowledged.isEmpty) return;
    seen.addAll(acknowledged);
    await prefs.setStringList(
      _seenKey(user),
      seen.length > _maxSeen
          ? seen.skip(seen.length - _maxSeen).toList()
          : seen.toList(),
    );
  });

  Future<T?> _invoke<T>(String method, [Object? args]) async {
    try {
      return await _channel.invokeMethod<T>(method, args);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      // An unavailable notification must not break the Gymiau UI.
      return null;
    }
  }
}
