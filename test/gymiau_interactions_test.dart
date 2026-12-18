import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pump();
    await tester.longPress(find.widgetWithText(TextButton, 'Curtir'));
    await tester.pumpAndSettle();
    final love = find.widgetWithText(ChoiceChip, 'Amar');
    expect(love, findsOneWidget);
    expect(
      tester
          .widgetList<AnimatedScale>(find.byType(AnimatedScale))
          .every((scale) => scale.duration == Duration.zero),
      isTrue,
    );
    tester.widget<ChoiceChip>(love).focusNode!.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(love, findsNothing);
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
    await tester.enterText(find.byType(TextField), 'Meu próximo comentário');
    await tester.tap(find.byTooltip('Opções de comentário'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Editar'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'Bom treino!',
    );
    await tester.tap(find.byTooltip('Cancelar edição'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'Meu próximo comentário',
    );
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
  testWidgets('comment pagination retries its cursor and hides revoked data', (
    tester,
  ) async {
    final cursors = <String?>[];
    Map<String, dynamic> row(int id) => {
      'id': '$id',
      'body': 'Comentário $id',
      'author_name': 'Membro',
      'created_at': '2026-12-17T12:00:00Z',
      'mine': false,
    };
    final transport = MockClient((request) async {
      final body = jsonDecode(request.body) as Map;
      expect(body['operation'], 'list');
      cursors.add((body['payload'] as Map)['before_id'] as String?);
      return switch (cursors.length) {
        2 => http.Response('{}', 503),
        4 => http.Response('{}', 403),
        _ => http.Response(
          jsonEncode({
            ...summary(comments: 41),
            'comments': List.generate(
              20,
              (i) => row((cursors.length == 1 ? 1 : 21) + i),
            ),
          }),
          200,
        ),
      };
    });
    addTearDown(transport.close);
    final cloud = MiauCloud(transport, persistSession: false)
      ..session = session();
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
          body: GymiauInteractionBar(
            api: GymiauPosts(cloud),
            user: user,
            group: draft,
            post: draft,
            summary: summary(comments: 41),
            admin: false,
            onChanged: (_) {},
          ),
        ),
      ),
    );
    await tester.tap(find.text('Comentar'));
    await tester.pumpAndSettle();
    final scroll = find.descendant(
      of: find.byType(ListView),
      matching: find.byType(Scrollable),
    );
    final more = find.text('Carregar mais');
    Future<void> morePage() async {
      await tester.scrollUntilVisible(more, 350, scrollable: scroll);
      await tester.pumpAndSettle();
      await tester.tap(more);
      await tester.pumpAndSettle();
    }

    await morePage();
    final retry = find.text('Tentar novamente');
    await tester.scrollUntilVisible(retry, -350, scrollable: scroll);
    await tester.pumpAndSettle();
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(cursors, [null, '20', '20']);
    await tester.enterText(find.byType(TextField), 'Rascunho sigiloso');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await morePage();
    expect(cursors, [null, '20', '20', '40']);
    expect(
      find.text('Publicação indisponível. Atualize o feed.'),
      findsOneWidget,
    );
    expect(find.byType(ListView), findsNothing);
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Rascunho sigiloso'), findsNothing);
  });
}
