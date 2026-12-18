import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miau_treino/cloud_client.dart';
import 'package:miau_treino/gymiau_interactions.dart';
import 'package:miau_treino/gymiau_feed.dart';
import 'package:miau_treino/gymiau_client.dart';
import 'package:miau_treino/gymiau_posts.dart';

import 'gymiau_posts_test.dart' show draft, path, session, user;
import 'gymiau_feed_test.dart' show groupHeader;

Map<String, dynamic> row(String id, String body) => {
  'id': id,
  'body': body,
  'author_name': 'Autora $id',
  'created_at': '2026-12-17T12:34:00',
  'mine': false,
};

Map<String, dynamic> payload(
  List<Map<String, dynamic>> recent, [
  int count = 4,
]) => {
  'comment_count': count,
  'reactions': <String, dynamic>{},
  'recent_comments': recent,
};

Widget entry(MockClient transport, List<Map<String, dynamic>> recent) {
  final cloud = MiauCloud(transport, persistSession: false)
    ..session = session();
  return MaterialApp(
    theme: ThemeData.dark(),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: const TextScaler.linear(1.3)),
      child: child!,
    ),
    home: Scaffold(
      body: SingleChildScrollView(
        child: GymiauInteractionBar(
          api: GymiauPosts(cloud),
          user: user,
          group: draft,
          post: draft,
          summary: payload(recent),
          admin: false,
          onChanged: (_) {},
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('shows three recent comments, expanding only overflowing text', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(340, 1000);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final longA = List.filled(20, 'Parabéns pelo treino!').join(' ');
    final longB = List.filled(18, 'Muito bom acompanhar!').join(' ');
    final recent = [
      row('4', 'Boa!'),
      row('3', longA),
      row('2', longB),
      row('1', 'Mais antigo'),
    ];
    final transport = MockClient((request) async {
      fail('Showing or expanding the preview must not call HTTP');
    });
    addTearDown(transport.close);
    await tester.pumpWidget(entry(transport, recent));
    expect(find.text('Boa!'), findsOneWidget);
    expect(find.text('Mais antigo'), findsNothing);
    expect(find.text('17/12/2026 12:34'), findsNWidgets(3));
    expect(find.text('Ver mais'), findsNWidgets(2));
    expect(tester.widget<Text>(find.text(longA)).maxLines, 3);
    await tester.tap(find.text('Ver mais').first);
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.text(longA)).maxLines, isNull);
    expect(tester.widget<Text>(find.text(longB)).maxLines, 3);
    await tester.ensureVisible(find.text('Recolher'));
    await tester.tap(find.text('Recolher'));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.text(longA)).maxLines, 3);
    expect(tester.takeException(), isNull);
  });

  testWidgets('inline updates the preview; the panel denial clears it', (
    tester,
  ) async {
    final calls = <String>[];
    final transport = MockClient((request) async {
      final body = jsonDecode(request.body) as Map;
      final op = body['operation'] as String;
      calls.add(op);
      if (op == 'list') return http.Response('{}', 403);
      return http.Response(
        jsonEncode(payload([row('2', 'Acabei de comentar')], 1)),
        200,
      );
    });
    addTearDown(transport.close);
    await tester.pumpWidget(entry(transport, [row('1', 'Anterior')]));
    await tester.enterText(
      find.byKey(const ValueKey('gymiau-quick-comment')),
      'Acabei de comentar',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Enviar comentário rápido'));
    await tester.pumpAndSettle();
    expect(calls, ['comment']);
    expect(find.text('Acabei de comentar'), findsOneWidget);
    expect(find.text('Anterior'), findsNothing);
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.tap(find.text('Comentar'));
    await tester.pumpAndSettle();
    expect(
      find.text('Publicação indisponível. Atualize o feed.'),
      findsOneWidget,
    );
    await tester.tapAt(const Offset(2, 2));
    await tester.pumpAndSettle();
    expect(find.text('Acabei de comentar'), findsNothing);
    expect(calls, ['comment', 'list']);
  });

  testWidgets('Comentar opens ascending history and continues using after', (
    tester,
  ) async {
    final requests = <Map>[];
    final initial = List.generate(
      20,
      (i) => row('${i + 1}', 'Mensagem ${i + 1}'),
    );
    final newest = row('21', 'Mensagem mais nova');
    final transport = MockClient((request) async {
      final body = jsonDecode(request.body) as Map;
      expect(body['operation'], 'list');
      requests.add(body['payload'] as Map);
      return http.Response(
        jsonEncode({
          ...payload([newest], 21),
          'comment_order': 'asc',
          'comments': requests.length == 1 ? initial : [newest],
        }),
        200,
      );
    });
    addTearDown(transport.close);
    await tester.pumpWidget(entry(transport, [newest]));
    await tester.tap(find.text('4 comentários'));
    await tester.pumpAndSettle();
    final panel = find.byType(GymiauComments);
    final scroll = find
        .descendant(of: panel, matching: find.byType(Scrollable))
        .first;
    expect(find.text('Mensagem 1').hitTestable(), findsOneWidget);
    final more = find.text('Carregar mais');
    await tester.scrollUntilVisible(more, 350, scrollable: scroll);
    await tester.tap(more);
    await tester.pumpAndSettle();
    expect(requests, [
      {'order': 'asc'},
      {'order': 'asc', 'after_id': '20', 'after_time': '2026-12-17T12:34:00'},
    ]);
    final panelNewest = find.descendant(
      of: panel,
      matching: find.text('Mensagem mais nova'),
    );
    await tester.scrollUntilVisible(panelNewest, 220, scrollable: scroll);
    expect(panelNewest, findsOneWidget);
  });

  testWidgets('legacy feed shows comments and honest reaction fallback', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(480, 1500);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final operations = <String>[];
    const summary = {
      'comment_count': 2,
      'reactions': {'like': 1},
      'my_reaction': null,
    };
    final transport = MockClient((request) async {
      final endpoint = request.url.path;
      if (endpoint.contains('/storage/')) return http.Response('{}', 404);
      if (endpoint.endsWith('gymiau_group_view')) return groupHeader();
      if (endpoint.endsWith('gymiau_group_feed')) {
        return http.Response(
          jsonEncode({
            'posts': [
              {
                'id': draft,
                'published_at': '2026-12-16T00:00:00Z',
                'object_path': path,
                'caption': 'Foto do treino',
                'kind': 'photo',
                'author_name': 'Postador',
                'mine': false,
                'interactions': summary,
              },
            ],
          }),
          200,
        );
      }
      expect(endpoint, endsWith('gymiau_post_interaction'));
      final data = jsonDecode(request.body) as Map<String, dynamic>;
      expect(data['expected_user'], user);
      expect(data['group_id'], draft);
      expect(data['post_id'], draft);
      expect(data['payload'], isEmpty);
      final operation = data['operation'] as String;
      operations.add(operation);
      if (operation == 'list') {
        return http.Response(
          jsonEncode({
            ...summary,
            'comments': [row('2', 'Mais novo'), row('1', 'Mais antigo')],
          }),
          200,
        );
      }
      expect(operation, 'reaction_list');
      return http.Response(
        '{"code":"22023","message":"Invalid interaction","details":null}',
        400,
      );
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
    expect(find.text('Mais novo'), findsOneWidget);
    expect(find.text('Mais antigo'), findsOneWidget);
    expect(find.text('2 comentários'), findsOneWidget);
    expect(operations, ['list']);
    await tester.tap(find.text('1 reação'));
    await tester.pumpAndSettle();
    final sheet = find.byType(BottomSheet);
    expect(
      find.descendant(of: sheet, matching: find.text('Curtir')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: sheet, matching: find.text('1')),
      findsOneWidget,
    );
    expect(find.textContaining('só a contagem'), findsOneWidget);
    expect(find.text('Não foi possível carregar as reações.'), findsNothing);
    expect(operations, ['list', 'reaction_list']);
  });

  testWidgets('feed and post detail use only returned recent comments', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(480, 1500);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final post = {
      'id': draft,
      'published_at': '2026-12-16T00:00:00Z',
      'object_path': path,
      'caption': 'Foto do treino',
      'kind': 'photo',
      'author_name': 'Postador',
      'mine': false,
      'interactions': payload([row('1', 'Comentário da publicação')]),
    };
    var feedReads = 0, detailReads = 0;
    final transport = MockClient((request) async {
      final endpoint = request.url.path;
      if (endpoint.contains('/storage/')) return http.Response('{}', 404);
      final body = jsonDecode(request.body) as Map;
      if (endpoint.endsWith('gymiau_group_view')) {
        if (body['post_id'] == null) return groupHeader();
        detailReads++;
        return http.Response(jsonEncode(post), 200);
      }
      if (endpoint.endsWith('gymiau_group_feed')) {
        feedReads++;
        return http.Response(
          jsonEncode({
            'posts': [post],
          }),
          200,
        );
      }
      fail('Unexpected per-card request: $endpoint');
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
    final comment = find.text('Comentário da publicação');
    final detail = find.text('Ver publicação');
    expect(comment, findsOneWidget);
    expect(
      tester.getTopLeft(comment).dy,
      lessThan(tester.getTopLeft(detail).dy),
    );
    expect((feedReads, detailReads), (1, 0));
    await tester.tap(detail.hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('Publicação'), findsOneWidget);
    expect(comment, findsOneWidget);
    expect((feedReads, detailReads), (1, 1));
  });
}
