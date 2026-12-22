import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'platform_support.dart';

final gymiauSystemNotices = GymiauSystemNotices();

/// Android delivery for an opted-in inbox, with optional FCM registration.
/// Foreground delivery still works when the private push backend is disabled.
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
  ({String user, String device, String token, DateTime at})? _push;
  DateTime? _nextPushCheck;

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

  Future<void> disable(
    String user, {
    Future<void> Function(String device)? unregister,
  }) => _serial(() async {
    if (!supported || !_uuid.hasMatch(user)) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_enabledKey(user));
    final device = _push;
    await _clearNative();
    if (device != null && device.user == user && unregister != null) {
      try {
        await unregister(device.device);
      } catch (_) {
        // Local delivery is disabled even when the server cannot be reached.
      }
    }
  });

  /// Removes currently displayed notices on sign-out/account change.
  Future<void> clear() => _serial(() async {
    if (supported) await _clearNative();
  });

  Future<void> _clearNative() async {
    _push = null;
    _nextPushCheck = null;
    await _invoke<void>('clear');
  }

  Future<void> syncPush({
    required String user,
    required bool Function() isCurrent,
    required Future<void> Function(String device, String token) register,
  }) => _serial(() async {
    if (!supported || !_uuid.hasMatch(user) || !isCurrent()) return;
    if (!await isEnabled(user) || !isCurrent()) return;
    final now = _now();
    if (_nextPushCheck?.isAfter(now) == true) return;
    _nextPushCheck = now.add(const Duration(minutes: 15));
    try {
      final binding = await _invoke<Map<Object?, Object?>>('preparePush', {
        'user': user,
      }).timeout(const Duration(seconds: 5));
      if (binding == null || !isCurrent()) return;
      final device = binding['device'];
      final token = binding['token'];
      if (device is! String ||
          !_uuid.hasMatch(device) ||
          token is! String ||
          token.length < 20 ||
          token.length > 4096) {
        return;
      }
      final previous = _push;
      if (previous != null &&
          previous.user == user &&
          previous.device == device &&
          previous.token == token &&
          now.difference(previous.at) < const Duration(hours: 12)) {
        return;
      }
      await register(device, token);
      if (!isCurrent()) return;
      final activated = await _invoke<bool>('activatePush', {
        'user': user,
        'device': device,
      });
      if (activated == true && isCurrent()) {
        _push = (user: user, device: device, token: token, at: now);
      }
    } catch (_) {
      // A failed registration never blocks the existing foreground delivery.
    }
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
      'owner': user,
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
      // An unavailable notification must not break the GymCats UI.
      return null;
    }
  }
}
