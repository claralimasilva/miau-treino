import 'dart:async';
import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miau_treino/cloud_client.dart';
import 'package:miau_treino/gymiau_posts.dart';
import 'package:miau_treino/gymiau_reaction_list.dart';

import 'gymiau_posts_test.dart' show draft, session, user;

const _cursor = {'before_time': '2026-12-18T03:00:00Z', 'before_user': user};

http.Response _page(List<Map<String, String>> rows, Object? next) =>
    http.Response(jsonEncode({'reactors': rows, 'next_cursor': next}), 200);

Map<String, String> _row(String name, String reaction) => {
  'author_name': name,
  'reaction': reaction,
  'updated_at': '2026-12-18T03:00:00Z',
};

Future<MiauCloud> _open(WidgetTester tester, MockClientHandler handler) async {
  final transport = MockClient((request) {
    expect(request.url.path, endsWith('gymiau_post_interaction'));
    final data = jsonDecode(request.body) as Map<String, dynamic>;
    expect(data['operation'], 'reaction_list');
    expect(data['group_id'], draft);
    expect(data['post_id'], draft);
    expect(data['expected_user'], user);
    return handler(request);
  });
  addTearDown(transport.close);
  final cloud = MiauCloud(transport, persistSession: false)
    ..session = session();
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: GymiauReactionList(
          api: GymiauPosts(cloud),
          user: user,
          group: draft,
          post: draft,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return cloud;
}

void main() {
  testWidgets('shows reaction artwork and pages in the same group', (
    tester,
  ) async {
    final cursors = <Object?>[];
    await _open(tester, (request) async {
      final data = jsonDecode(request.body) as Map<String, dynamic>;
      cursors.add(data['payload']);
      return cursors.length == 1
          ? _page([_row('Lia', 'love')], _cursor)
          : _page([_row('Bia', 'strength')], null);
    });
    expect(find.text('Lia'), findsOneWidget);
    expect(find.textContaining('Amar'), findsOneWidget);
    final art = tester.widget<Image>(find.byType(Image));
    expect((art.image as AssetImage).assetName, endsWith('/love.png'));
    await tester.tap(find.text('Carregar mais'));
    await tester.pumpAndSettle();
    expect(find.text('Lia'), findsOneWidget);
    expect(find.text('Bia'), findsOneWidget);
    expect(find.textContaining('Força'), findsOneWidget);
    expect(find.text('Carregar mais'), findsNothing);
    expect(cursors, [<String, dynamic>{}, _cursor]);
  });

  testWidgets('permission loss discards reactors already shown', (
    tester,
  ) async {
    var requests = 0;
    await _open(tester, (_) async {
      if (++requests == 1) return _page([_row('Lia', 'love')], _cursor);
      return http.Response('{}', 403);
    });
    expect(find.text('Lia'), findsOneWidget);
    await tester.tap(find.text('Carregar mais'));
    await tester.pumpAndSettle();
    expect(find.text('Lia'), findsNothing);
    expect(
      find.text('Publicação indisponível. Atualize o feed.'),
      findsOneWidget,
    );
    expect(find.text('Carregar mais'), findsNothing);
    expect(requests, 2);
  });

  testWidgets('a response arriving after logout discards the old page', (
    tester,
  ) async {
    final pending = Completer<http.Response>();
    var requests = 0;
    final cloud = await _open(tester, (_) async {
      if (++requests == 1) return _page([_row('Lia', 'love')], _cursor);
      return pending.future;
    });
    expect(find.text('Lia'), findsOneWidget);
    await tester.tap(find.text('Carregar mais'));
    await tester.pump();
    cloud.session = null;
    pending.complete(_page([_row('Bia', 'strength')], null));
    await tester.pumpAndSettle();
    expect(find.text('Lia'), findsNothing);
    expect(find.text('Bia'), findsNothing);
    expect(find.text('A conta mudou.'), findsOneWidget);
  });

  testWidgets('transient error can be retried to the empty state', (
    tester,
  ) async {
    var requests = 0;
    await _open(tester, (_) async {
      if (++requests == 1) return http.Response('{}', 500);
      return _page([], null);
    });
    await tester.tap(find.text('Tentar novamente'));
    await tester.pumpAndSettle();
    expect(find.text('Nenhuma reação ainda.'), findsOneWidget);
    expect(requests, 2);
  });
}
