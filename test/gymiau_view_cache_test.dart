import 'dart:async';
import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miau_treino/cloud_client.dart';
import 'package:miau_treino/gymiau_client.dart';
import 'package:miau_treino/gymiau_feed.dart';
import 'package:miau_treino/gymiau_interactions.dart';
import 'package:miau_treino/gymiau_posts.dart';
import 'package:miau_treino/gymiau_view_cache.dart';

import 'gymiau_posts_test.dart' show draft, session, user;

void main() {
  test(
    'dedupes exact scope, drops invalidated work and expires on new session',
    () async {
      final cloud = MiauCloud(
        MockClient((_) async => http.Response('', 500)),
        persistSession: false,
      )..session = session();
      final cache = GymiauViewCache<String>(capacity: 1);
      final pending = Completer<String>();
      final first = cache.read(cloud, user, 'one', () => pending.future);
      expect(
        cache.read(cloud, user, 'one', () async => 'unexpected'),
        same(first),
      );
      cache.invalidate(cloud, user, 'one');
      pending.complete('old');
      await first;
      expect(cache.peek(cloud, user, 'one'), isNull);
      await cache.read(cloud, user, 'two', () async => 'two');
      expect(cache.peek(cloud, user, 'two')?.value, 'two');
      expect(cache.peek(cloud, user, 'other-group'), isNull);
      await cache.read(cloud, user, 'three', () async => 'three');
      expect(cache.peek(cloud, user, 'two'), isNull);
      cloud.session = session();
      expect(cache.peek(cloud, user, 'three'), isNull);
    },
  );

  testWidgets('comment sheet reopens warm, refreshes and clears on denial', (
    tester,
  ) async {
    var reads = 0;
    var denied = false;
    final transport = MockClient((_) async {
      reads++;
      if (denied) return http.Response('{}', 403);
      const comment = {
        'id': draft,
        'body': 'Comentário privado do grupo',
        'author_name': 'Membro',
        'created_at': '2026-12-17T12:00:00Z',
      };
      return http.Response(
        jsonEncode({
          'comment_order': 'asc',
          'comment_count': 1,
          'reactions': <String, int>{},
          'comments': [comment],
          'recent_comments': [comment],
        }),
        200,
      );
    });
    addTearDown(transport.close);
    final cloud = MiauCloud(transport, persistSession: false)
      ..session = session();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GymiauInteractionBar(
            api: GymiauPosts(cloud),
            user: user,
            group: draft,
            post: draft,
            summary: const {},
            admin: false,
            onChanged: (_) {},
          ),
        ),
      ),
    );
    final body = find.text('Comentário privado do grupo');
    final bodyInSheet = find.descendant(
      of: find.byType(GymiauComments),
      matching: body,
    );
    Future<void> open() async {
      await tester.tap(find.text('Comentar'));
      await tester.pumpAndSettle();
    }

    await open();
    expect(bodyInSheet, findsOneWidget);
    expect(reads, 1);
    Navigator.of(tester.element(find.byType(GymiauComments))).pop();
    await tester.pumpAndSettle();
    await open();
    expect(bodyInSheet, findsOneWidget);
    expect(reads, 1);
    denied = true;
    await tester.tap(find.byTooltip('Atualizar comentários'));
    await tester.pumpAndSettle();
    expect(reads, 2);
    expect(body, findsNothing);
    expect(
      find.text('Publicação indisponível. Atualize o feed.'),
      findsOneWidget,
    );
    Navigator.of(tester.element(find.byType(GymiauComments))).pop();
    await tester.pumpAndSettle();
    await open();
    expect(reads, 3);
    expect(body, findsNothing);
  });

  testWidgets(
    'same feed reopens without RPC, explicit refresh still verifies',
    (tester) async {
      var groupReads = 0;
      var feedReads = 0;
      final transport = MockClient((request) async {
        if (request.url.path.endsWith('gymiau_group_view')) {
          groupReads++;
          return http.Response(
            jsonEncode({
              'id': draft,
              'name': 'Grupo verificado',
              'owner': true,
            }),
            200,
          );
        }
        feedReads++;
        return http.Response('{"posts":[]}', 200);
      });
      addTearDown(transport.close);
      final cloud = MiauCloud(transport, persistSession: false)
        ..session = session();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => GymiauFeed(
                      user: user,
                      group: const GymiauGroup(
                        id: draft,
                        name: 'Grupo',
                        owner: false,
                      ),
                      cloud: cloud,
                    ),
                  ),
                ),
                child: const Text('Abrir grupo'),
              ),
            ),
          ),
        ),
      );
      Future<void> open() async {
        await tester.tap(find.text('Abrir grupo'));
        await tester.pumpAndSettle();
      }

      await open();
      expect((groupReads, feedReads), (1, 1));
      Navigator.of(tester.element(find.byType(GymiauFeed))).pop();
      await tester.pumpAndSettle();
      await open();
      expect(find.text('Grupo verificado'), findsOneWidget);
      expect((groupReads, feedReads), (1, 1));
      await tester.tap(find.byTooltip('Atualizar feed'));
      await tester.pumpAndSettle();
      expect((groupReads, feedReads), (2, 2));
    },
  );
}
