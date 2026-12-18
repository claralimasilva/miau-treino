import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miau_treino/cloud_client.dart';
import 'package:miau_treino/gymiau_interactions.dart';
import 'package:miau_treino/gymiau_posts.dart';

import 'gymiau_posts_test.dart' show draft, session, user;

Map<String, dynamic> summary({String? reaction, int comments = 0}) => {
  'reactions': {if (reaction != null) reaction: 1},
  'my_reaction': reaction,
  'comment_count': comments,
};

void main() {
  testWidgets('reaction switches and rolls back on denied request', (
    tester,
  ) async {
    var calls = 0;
    final transport = MockClient((request) async {
      expect(request.url.path, '/rest/v1/rpc/gymiau_post_interaction');
      final body = jsonDecode(request.body) as Map;
      expect(body['expected_user'], user);
      expect(body['group_id'], draft);
      expect(body['post_id'], draft);
      expect(body['operation'], 'react');
      calls++;
      if (calls == 2) return http.Response('{}', 403);
      return http.Response(jsonEncode(summary(reaction: 'like')), 200);
    });
    addTearDown(transport.close);
    final cloud = MiauCloud(transport, persistSession: false)
      ..session = session();
    Map<String, dynamic>? last;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GymiauInteractionBar(
            api: GymiauPosts(cloud),
            user: user,
            group: draft,
            post: draft,
            summary: summary(),
            admin: false,
            onChanged: (value) => last = value,
          ),
        ),
      ),
    );
    await tester.tap(find.text('Reagir'));
    await tester.pumpAndSettle();
    expect(last?['my_reaction'], 'like');
    expect(find.text('1 reação'), findsOneWidget);
    await tester.tap(find.text('Curtir'));
    await tester.pumpAndSettle();
    expect(find.text('1 reação'), findsOneWidget);
    expect(last?['my_reaction'], 'like');
    expect(calls, 2);
  });

  testWidgets('comments load and send without requesting the feed', (
    tester,
  ) async {
    final operations = <String>[];
    String? commentId;
    final transport = MockClient((request) async {
      expect(request.url.path, '/rest/v1/rpc/gymiau_post_interaction');
      final body = jsonDecode(request.body) as Map;
      final operation = body['operation'] as String;
      operations.add(operation);
      if (operation == 'comment') {
        final payload = body['payload'] as Map;
        expect(payload['body'], 'Bom treino!');
        commentId = payload['id'] as String;
        return http.Response(jsonEncode(summary(comments: 1)), 200);
      }
      return http.Response(
        jsonEncode({
          ...summary(comments: commentId == null ? 0 : 1),
          'comments': [
            if (commentId != null)
              {
                'id': commentId,
                'body': 'Bom treino!',
                'author_name': 'Membro',
                'created_at': '2026-12-17T12:00:00Z',
                'mine': true,
              },
          ],
        }),
        200,
      );
    });
    addTearDown(transport.close);
    final cloud = MiauCloud(transport, persistSession: false)
      ..session = session();
    Map<String, dynamic>? last;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GymiauInteractionBar(
            api: GymiauPosts(cloud),
            user: user,
            group: draft,
            post: draft,
            summary: summary(),
            admin: false,
            onChanged: (value) => last = value,
          ),
        ),
      ),
    );
    await tester.tap(find.text('Comentar'));
    await tester.pumpAndSettle();
    expect(find.text('Nenhum comentário ainda.'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Bom treino!');
    await tester.tap(find.byTooltip('Enviar comentário'));
    await tester.pumpAndSettle();
    expect(find.text('Bom treino!'), findsOneWidget);
    expect(last?['comment_count'], 1);
    expect(operations, ['list', 'comment', 'list']);
    expect(tester.takeException(), isNull);
  });
  testWidgets('confirmed comment is not sent again if refresh fails', (
    tester,
  ) async {
    final operations = <String>[];
    String? commentId;
    final transport = MockClient((request) async {
      expect(request.url.path, '/rest/v1/rpc/gymiau_post_interaction');
      final body = jsonDecode(request.body) as Map;
      final operation = body['operation'] as String;
      operations.add(operation);
      if (operations.length == 3) {
        expect(operation, 'list');
        return http.Response('{}', 503);
      }
      if (operation == 'comment') {
        final payload = body['payload'] as Map;
        expect(payload['body'], 'Bom treino!');
        commentId = payload['id'] as String;
        return http.Response(jsonEncode(summary(comments: 1)), 200);
      }
      return http.Response(
        jsonEncode({
          ...summary(comments: commentId == null ? 0 : 1),
          'comments': [
            if (commentId != null)
              {
                'id': commentId,
                'body': 'Bom treino!',
                'author_name': 'Membro',
                'created_at': '2026-12-17T12:00:00Z',
                'mine': true,
              },
          ],
        }),
        200,
      );
    });
    addTearDown(transport.close);
    final cloud = MiauCloud(transport, persistSession: false)
      ..session = session();
    Map<String, dynamic>? last;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GymiauInteractionBar(
            api: GymiauPosts(cloud),
            user: user,
            group: draft,
            post: draft,
            summary: summary(),
            admin: false,
            onChanged: (value) => last = value,
          ),
        ),
      ),
    );
    await tester.tap(find.text('Comentar'));
    await tester.pumpAndSettle();
    expect(find.text('Nenhum comentário ainda.'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Bom treino!');
    await tester.tap(find.byTooltip('Enviar comentário'));
    await tester.pumpAndSettle();
    expect(
      find.text('Comentário enviado, mas não foi possível atualizar a lista.'),
      findsOneWidget,
    );
    expect(last?['comment_count'], 1);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      isEmpty,
    );
    await tester.tap(find.text('Tentar novamente'));
    await tester.pumpAndSettle();
    expect(find.text('Bom treino!'), findsOneWidget);
    expect(last?['comment_count'], 1);
    expect(operations, ['list', 'comment', 'list', 'list']);
    expect(tester.takeException(), isNull);
  });
}
