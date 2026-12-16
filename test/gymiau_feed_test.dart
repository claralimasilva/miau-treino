import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miau_treino/cloud_client.dart';
import 'package:miau_treino/gymiau_client.dart';
import 'package:miau_treino/gymiau_feed.dart';

import 'gymiau_posts_test.dart' show session, user, draft, path;

http.Response groupHeader() => http.Response(
  jsonEncode({
    'id': draft,
    'name': 'Grupo de treino',
    'owner': true,
    'member_count': 2,
  }),
  200,
);

void main() {
  testWidgets('empty group offers a first publication', (tester) async {
    final transport = MockClient(
      (request) async => request.url.path.endsWith('gymiau_group_view')
          ? groupHeader()
          : http.Response('{"posts":[]}', 200),
    );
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
    expect(find.text('Nenhuma publicação neste grupo ainda.'), findsOneWidget);
    expect(find.text('Publicar primeiro treino'), findsOneWidget);
  });

  testWidgets('feed failure offers retry and then loads', (tester) async {
    var requests = 0;
    final transport = MockClient((request) async {
      if (request.url.path.endsWith('gymiau_group_view')) return groupHeader();
      requests++;
      return requests == 1
          ? http.Response('{}', 500)
          : http.Response('{"posts":[]}', 200);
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
    await tester.tap(find.text('Tentar novamente'));
    await tester.pumpAndSettle();
    expect(find.text('Publicar primeiro treino'), findsOneWidget);
    expect(requests, 2);
  });

  for (final brightness in Brightness.values) {
    testWidgets('feed accessible in ${brightness.name} at narrow width', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final transport = MockClient((request) async {
        if (request.url.path.endsWith('gymiau_group_view'))
          return groupHeader();
        if (request.url.path.contains('/storage/')) {
          return http.Response('{}', 404);
        }
        return http.Response(
          jsonEncode({
            'posts': [
              {
                'id': draft,
                'published_at': '2026-12-16T00:00:00Z',
                'object_path': path,
                'caption': 'Treino concluído',
                'kind': 'workout',
                'author_name': 'Participante',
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
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: brightness),
          home: GymiauFeed(
            user: user,
            group: const GymiauGroup(
              id: draft,
              name: 'Grupo de treino',
              owner: true,
            ),
            cloud: cloud,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Participante'), 150);
      expect(find.text('Participante'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Card de treino informado pelo autor (não verificado)'),
        100,
      );
      expect(
        find.text('Card de treino informado pelo autor (não verificado)'),
        findsOneWidget,
      );
      expect(find.byTooltip('Atualizar feed'), findsOneWidget);
      expect(find.byTooltip('Minhas publicações'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
