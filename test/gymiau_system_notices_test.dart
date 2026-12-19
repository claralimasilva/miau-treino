import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miau_treino/gymiau_system_notices.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _channel = MethodChannel('com.clara.miautreino/gymiau_notifications');
const _alice = '11111111-1111-1111-1111-111111111111';
const _bia = '22222222-2222-2222-2222-222222222222';
final _time = DateTime.utc(2026, 12, 19, 15);

Map<String, dynamic> _notice(
  int n,
  String kind, {
  int minutes = 1,
  bool read = false,
}) => {
  'id': '77777777-7777-7777-7777-${n.toString().padLeft(12, '0')}',
  'kind': kind,
  'actor_name': 'Bia',
  'caption': 'Treino concluído!',
  'created_at': _time.add(Duration(minutes: minutes)).toIso8601String(),
  'read_at': read ? _time.toIso8601String() : null,
};

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  late List<MethodCall> calls;
  late GymiauSystemNotices service;
  late bool systemPermission;
  late bool grantRequest;
  late bool acceptDelivery;
  late void Function()? onStatus;
  late void Function()? onRequest;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    calls = [];
    systemPermission = true;
    grantRequest = true;
    acceptDelivery = true;
    onStatus = null;
    onRequest = null;
    service = GymiauSystemNotices(
      platformSupported: () => true,
      now: () => _time,
    );
    binding.defaultBinaryMessenger.setMockMethodCallHandler(_channel, (
      call,
    ) async {
      calls.add(call);
      if (call.method == 'requestPermission') {
        onRequest?.call();
        return grantRequest;
      }
      if (call.method == 'status') {
        onStatus?.call();
        return systemPermission;
      }
      if (call.method == 'publish') {
        if (!acceptDelivery) return [];
        final items = (call.arguments as Map)['items'] as List;
        return items.map((item) => (item as Map)['id']).toList();
      }
      return null;
    });
  });

  tearDown(() {
    binding.defaultBinaryMessenger.setMockMethodCallHandler(_channel, null);
  });

  test(
    'push waits for opt-in and does not activate after account change',
    () async {
      var current = true;
      var registered = 0;
      binding.defaultBinaryMessenger.setMockMethodCallHandler(_channel, (
        call,
      ) async {
        calls.add(call);
        return switch (call.method) {
          'requestPermission' => true,
          'preparePush' => {
            'device': _bia,
            'token': 'syntheticRegistrationToken',
          },
          'activatePush' => true,
          _ => null,
        };
      });
      Future<void> sync() => service.syncPush(
        user: _alice,
        isCurrent: () => current,
        register: (device, token) async {
          registered++;
          current = false;
        },
      );
      await sync();
      expect(calls, isEmpty);
      expect(await service.enable(_alice), isTrue);
      await sync();
      expect(registered, 1);
      expect(calls.map((call) => call.method), [
        'requestPermission',
        'preparePush',
      ]);
    },
  );

  test(
    'no permissions or delivery until the user explicitly opts in',
    () async {
      final notices = [_notice(1, 'post')];
      expect(await service.isEnabled(_alice), isFalse);
      await service.observe(
        user: _alice,
        isCurrent: () => true,
        notices: notices,
      );
      expect(calls, isEmpty);
      grantRequest = false;
      expect(await service.enable(_alice), isFalse);
      expect(await service.isEnabled(_alice), isFalse);
      expect(calls.map((c) => c.method), ['requestPermission']);
      grantRequest = true;
      expect(await service.enable(_alice), isTrue);
      expect(await service.isEnabled(_alice), isTrue);
      expect(await service.isEnabled(_bia), isFalse);
      await service.observe(
        user: _bia,
        isCurrent: () => true,
        notices: notices,
      );
      expect(calls.map((c) => c.method), [
        'requestPermission',
        'requestPermission',
      ]);
    },
  );

  test(
    'publishes new unread notices once and excludes caption from comments and reactions',
    () async {
      expect(await service.enable(_alice), isTrue);
      final notices = [
        _notice(1, 'post', minutes: -1),
        _notice(2, 'comment', read: true),
        _notice(3, 'comment'),
        _notice(4, 'reaction'),
        _notice(5, 'post'),
        _notice(6, 'invalid'),
      ];
      await service.observe(
        user: _alice,
        isCurrent: () => true,
        notices: notices,
      );
      final items = (calls.last.arguments as Map)['items'] as List;
      expect(items.map((item) => (item as Map)['kind']), [
        'comment',
        'reaction',
        'post',
      ]);
      expect(items.map((item) => (item as Map)['caption']), [
        null,
        null,
        'Treino concluído!',
      ]);
      final restarted = GymiauSystemNotices(platformSupported: () => true);
      await restarted.observe(
        user: _alice,
        isCurrent: () => true,
        notices: notices,
      );
      expect(calls.map((c) => c.method), [
        'requestPermission',
        'status',
        'publish',
      ]);
      await restarted.disable(_alice);
      expect(calls.last.method, 'clear');
      expect(await restarted.isEnabled(_alice), isFalse);
    },
  );

  test(
    'rechecks account and system permission before dispatch; retries unacknowledged items',
    () async {
      var current = true;
      onRequest = () => current = false;
      expect(await service.enable(_alice, isCurrent: () => current), isFalse);
      onRequest = null;
      expect(await service.enable(_alice), isTrue);
      final notices = [_notice(5, 'post')];
      Future<void> observe() => service.observe(
        user: _alice,
        isCurrent: () => current,
        notices: notices,
      );
      current = true;
      onStatus = () => current = false;
      await observe();
      expect(calls.last.method, 'status');
      current = true;
      onStatus = null;
      systemPermission = false;
      await observe();
      expect(calls.last.method, 'status');
      systemPermission = true;
      acceptDelivery = false;
      await observe();
      acceptDelivery = true;
      await observe();
      await observe();
      expect(calls.where((c) => c.method == 'publish'), hasLength(2));
    },
  );

  test('unsupported platforms do not call the native channel', () async {
    final browser = GymiauSystemNotices(platformSupported: () => false);
    expect(await browser.enable(_alice), isFalse);
    expect(await browser.permissionAvailable(), isFalse);
    await browser.observe(
      user: _alice,
      isCurrent: () => true,
      notices: [_notice(1, 'post')],
    );
    await browser.clear();
    expect(calls, isEmpty);
  });
}
