import 'dart:async';
import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miau_treino/cloud_client.dart';
import 'package:miau_treino/gymiau_notice_route_model.dart';
import 'package:miau_treino/gymiau_notices.dart';
import 'package:miau_treino/gymiau_screen.dart';
import 'package:miau_treino/training_store.dart';

import 'gymiau_posts_test.dart' show draft, path, session, user;

http.Response jsonResponse(Object body, [int status = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(body)), status);

void main() {
  test(
    'list dedupes and ignores a response from the previous account',
    () async {
      final started = Completer<void>();
      final pending = Completer<http.Response>();
      var calls = 0;
      final mock = MockClient((request) {
        calls++;
        expect(jsonDecode(request.body), {
          'p_expected_user': user,
          'p_limit': 30,
        });
        started.complete();
        return pending.future;
      });
      addTearDown(mock.close);
      final cloud = MiauCloud(mock, persistSession: false)..session = session();
      final first = GymiauNoticeClient(cloud).list(user);
      expect(GymiauNoticeClient(cloud).list(user), same(first));
      final rejected = expectLater(first, throwsA(isA<CloudFailure>()));
      await started.future;
      cloud.session = {
        ...session(),
        'user': {'id': 'conta-b'},
      };
      pending.complete(jsonResponse([]));
      await rejected;
      expect(calls, 1);
    },
  );

  test(
    'a notificação resolve somente seu grupo pela conta e pelo aviso',
    () async {
      final routes = <String>[];
      const otherNotice = '00000000-0000-4000-8000-000000000002';
      const otherGroup = '00000000-0000-4000-8000-000000000003';
      final mock = MockClient((request) async {
        expect(request.url.path, endsWith('/gymiau_notice_group'));
        final args = jsonDecode(request.body) as Map<String, dynamic>;
        expect(args['p_expected_user'], user);
        final noticeId = args['p_notice_id'] as String;
        routes.add(noticeId);
        return switch (noticeId) {
          draft => http.Response(jsonEncode(draft), 200),
          otherNotice => http.Response(jsonEncode(otherGroup), 200),
          _ => http.Response('null', 200),
        };
      });
      addTearDown(mock.close);
      final cloud = MiauCloud(mock, persistSession: false)..session = session();
      final notices = GymiauNoticeClient(cloud);
      final route = GymiauNoticeRoute.parse({
        'owner': user,
        'notice': otherNotice,
      })!;
      expect(await notices.resolveGroup(route.owner, route.notice), otherGroup);
      expect(await notices.resolveGroup(user, draft), draft);
      expect(await notices.resolveGroup(user, 'revogado'), isNull);
      expect(routes, [otherNotice, draft, 'revogado']);
    },
  );

  test('trocar de conta durante a resolução descarta o grupo', () async {
    final resolving = Completer<void>();
    final response = Completer<http.Response>();
    final mock = MockClient((request) {
      expect(request.url.path, endsWith('/gymiau_notice_group'));
      resolving.complete();
      return response.future;
    });
    addTearDown(mock.close);
    final cloud = MiauCloud(mock, persistSession: false)..session = session();
    final result = GymiauNoticeClient(cloud).resolveGroup(user, draft);
    await resolving.future;
    cloud.session = {
      ...session(),
      'user': {'id': 'outra-conta'},
    };
    response.complete(jsonResponse(draft));
    expect(await result, isNull);
  });

  testWidgets('system notification permission requires an explicit opt-in', (
    tester,
  ) async {
    var enableCalls = 0;
    var disableCalls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GymiauSystemNoticeSettings(
            isCurrent: () => true,
            isEnabled: () async => false,
            enable: (isCurrent) async {
              expect(isCurrent(), isTrue);
              enableCalls++;
              return true;
            },
            disable: () async {
              disableCalls++;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(enableCalls, 0);
    expect(
      find.text(
        'Receba alertas do GymCats no Android. O sino guarda seus avisos.',
      ),
      findsOneWidget,
    );
    final toggle = find.byType(SwitchListTile);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(enableCalls, 1);
    expect(tester.widget<SwitchListTile>(toggle).value, isTrue);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(disableCalls, 1);
    expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
  });

  testWidgets(
    'GymCats bell shows notices, marks one read, opens post or group',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(420, 950);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final read = <String>[];
      var lists = 0;
      final group = {'id': draft, 'name': 'Grupo Treino', 'owner': false};
      Map<String, dynamic> notice(
        String id,
        String kind,
        String actor,
        String? post, [
        String? caption,
      ]) => {
        'id': id,
        'kind': kind,
        'actor_name': actor,
        'caption': caption,
        'group_id': draft,
        'post_id': post,
        'created_at': '2026-12-17T12:00:00Z',
        'read_at': read.contains(id) ? '2026-12-17T13:00:00Z' : null,
      };
      final mock = MockClient((request) async {
        final rpc = request.url.path.split('/').last;
        if (request.url.path.contains('/storage/')) {
          return http.Response.bytes(
            base64Decode(
              'iVBORw0KGgoAAAANSUhEUgAAAAwAAAAMCAIAAADZF8uwAAAAF0lEQVR4nG'
              'M86VbBQAgwEVQxqmgAFAEAuhEBn9fsQygAAAAASUVORK5CYII=',
            ),
            200,
          );
        }
        final args = jsonDecode(request.body) as Map;
        if (rpc.startsWith('gymiau_list_notice') ||
            rpc.startsWith('gymiau_read_notice')) {
          expect(args['p_expected_user'], user);
        }
        switch (rpc) {
          case 'gymiau_action':
            return jsonResponse({
              'name': 'Clara',
              'groups': [group],
            });
          case 'gymiau_list_notices':
            lists++;
            return jsonResponse([
              notice('aviso-1', 'post', 'Bia', draft, 'Legenda de treino'),
              notice(
                'aviso-2',
                'comment',
                'Lu',
                'apagado',
                'Não exibir comentário',
              ),
              notice('aviso-3', 'reaction', 'Ana', null),
            ]);
          case 'gymiau_read_notice':
            read.add(args['p_notice_id'] as String);
            return jsonResponse(true);
          case 'gymiau_group_view':
            expect(args['expected_user'], user);
            if (args['post_id'] == 'apagado') return jsonResponse({}, 403);
            if (args['post_id'] == draft) {
              expect(read, contains('aviso-1'));
              return jsonResponse({
                'id': draft,
                'published_at': '2026-12-17T12:00:00Z',
                'object_path': path,
                'caption': 'Legenda de treino',
                'kind': 'photo',
                'author_name': 'Bia',
                'mine': false,
              });
            }
            return jsonResponse(group);
          case 'gymiau_group_feed':
            return jsonResponse({'posts': []});
          default:
            fail('RPC inesperado: $rpc');
        }
      });
      addTearDown(mock.close);
      final cloud = MiauCloud(mock, persistSession: false)..session = session();
      final store = TrainingStore();
      addTearDown(store.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: GymiauScreen(store: store, cloud: cloud),
          ),
        ),
      );
      await tester.pumpAndSettle();
      Badge badge() => tester.widget<Badge>(
        find.descendant(
          of: find.byTooltip('Avisos do GymCats'),
          matching: find.byType(Badge),
        ),
      );
      expect((badge().label as Text).data, '3');
      await tester.tap(find.byTooltip('Avisos do GymCats'));
      await tester.pumpAndSettle();
      expect(lists, 1);
      expect(find.text('Legenda de treino'), findsOneWidget);
      expect(find.text('Não exibir comentário'), findsNothing);
      expect(find.text('Ana reagiu à sua publicação'), findsOneWidget);

      await tester.tap(find.text('Bia publicou no grupo'));
      await tester.pumpAndSettle();
      expect(find.text('Publicação'), findsOneWidget);
      expect(find.text('Legenda de treino'), findsOneWidget);
      expect(read, ['aviso-1']);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lu comentou na sua publicação'));
      await tester.pumpAndSettle();
      expect(find.text('Publicação indisponível.'), findsOneWidget);
      expect(read, ['aviso-1', 'aviso-2']);
      await tester.tap(find.text('Abrir grupo'));
      await tester.pumpAndSettle();
      expect(find.text('Grupo Treino'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Atualizar avisos'));
      await tester.pumpAndSettle();
      expect(lists, 2);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect((badge().label as Text).data, '1');
    },
  );
}
