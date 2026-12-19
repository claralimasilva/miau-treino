import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miau_treino/cloud_client.dart';
import 'package:miau_treino/gymiau_client.dart';
import 'package:miau_treino/gymiau_feed.dart';

import 'gymiau_posts_test.dart' show draft, path, session, user;

void main() {
  testWidgets('GymCats hides new-post FAB while sending an inline comment', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 820);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);
    var sends = 0;
    final transport = MockClient((request) async {
      final endpoint = request.url.path;
      if (endpoint.contains('/storage/')) return http.Response('{}', 404);
      if (endpoint.endsWith('gymiau_group_view')) {
        return http.Response(
          jsonEncode({
            'id': draft,
            'name': 'Grupo',
            'owner': true,
            'member_count': 2,
          }),
          200,
        );
      }
      if (endpoint.endsWith('gymiau_group_feed')) {
        return http.Response(
          jsonEncode({
            'posts': [
              {
                'id': draft,
                'published_at': '2026-12-16T00:00:00Z',
                'object_path': path,
                'caption': 'Treino do dia',
                'kind': 'photo',
                'author_name': 'Membro',
                'mine': false,
                'interactions': {
                  'reactions': <String, int>{},
                  'my_reaction': null,
                  'comment_count': 0,
                },
              },
            ],
          }),
          200,
        );
      }
      if (endpoint.endsWith('gymiau_post_interaction')) {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['group_id'], draft);
        expect(body['post_id'], draft);
        expect(body['operation'], 'comment');
        expect((body['payload'] as Map)['body'], 'Bom treino!');
        sends++;
        return http.Response(
          '{"reactions":{},"my_reaction":null,"comment_count":1}',
          200,
        );
      }
      fail('Unexpected endpoint: $endpoint');
    });
    addTearDown(transport.close);
    final cloud = MiauCloud(transport, persistSession: false)
      ..session = session();
    await tester.pumpWidget(
      MaterialApp(
        home: GymiauFeed(
          user: user,
          group: const GymiauGroup(id: draft, name: 'Grupo', owner: true),
          cloud: cloud,
        ),
      ),
    );
    await tester.pumpAndSettle();
    final newPost = find.byTooltip('Nova publicação');
    final field = find.byKey(const ValueKey('gymiau-quick-comment'));
    final send = find.byTooltip('Enviar comentário rápido');
    expect(newPost, findsOneWidget);
    final feedScroll = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(field, 100, scrollable: feedScroll);
    await tester.enterText(field, 'Bom treino!');
    tester.view.viewInsets = const FakeViewPadding(bottom: 275);
    await tester.pumpAndSettle();
    expect(newPost, findsNothing);
    await tester.scrollUntilVisible(send, 100, scrollable: feedScroll);
    expect(send.hitTestable(), findsOneWidget);
    await tester.tap(send.hitTestable());
    await tester.pumpAndSettle();
    expect(sends, 1);
    expect(find.text('1 comentário'), findsOneWidget);
    expect(newPost, findsNothing);

    FocusManager.instance.primaryFocus?.unfocus();
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(newPost.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
