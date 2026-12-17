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
  testWidgets('ranking switches all four periods and displays server ties', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 1000);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final periods = <String>[];
    final transport = MockClient((request) async {
      if (request.url.path.endsWith('gymiau_group_view')) {
        return groupHeader();
      }
      if (request.url.path.endsWith('gymiau_group_ranking')) {
        final data = jsonDecode(request.body) as Map<String, dynamic>;
        expect(data['expected_user'], user);
        expect(data['group_id'], draft);
        periods.add(data['period'] as String);
        return http.Response(
          jsonEncode({
            'period': data['period'],
            'timezone': 'America/Fortaleza',
            'rows': [
              {'name': 'Alice', 'position': 1, 'days': 2, 'mine': true},
              {'name': 'Bia', 'position': 1, 'days': 2, 'mine': false},
            ],
          }),
          200,
        );
      }
      return http.Response('{"posts":[]}', 200);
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
    await tester.tap(find.text('Classificação'));
    await tester.pumpAndSettle();
    expect(find.text('1º'), findsNWidgets(2));
    expect(find.text('Você'), findsOneWidget);
    for (final filter in ['Mês', 'Ano', 'Geral']) {
      await tester.tap(find.text(filter));
      await tester.pumpAndSettle();
    }
    expect(periods, ['week', 'month', 'year', 'all']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('details tab shows current participant list and count', (
    tester,
  ) async {
    final transport = MockClient((request) async {
      if (request.url.path.endsWith('gymiau_group_view')) {
        return groupHeader();
      }
      if (request.url.path.endsWith('gymiau_action')) {
        return http.Response(
          jsonEncode({
            'members': [
              {'id': user, 'name': 'Clara', 'owner': true},
              {'id': draft, 'name': 'Outro membro', 'owner': false},
            ],
          }),
          200,
        );
      }
      return http.Response('{"posts":[]}', 200);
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
    expect(find.text('2 participantes'), findsOneWidget);
    await tester.tap(find.text('Detalhes'));
    await tester.pumpAndSettle();
    expect(find.text('Outro membro'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('post detail rejects a post removed from the group', (
    tester,
  ) async {
    var checked = false;
    final transport = MockClient((request) async {
      if (request.url.path.endsWith('gymiau_group_view')) {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        if (body['post_id'] != null) {
          checked = body['group_id'] == draft && body['post_id'] == draft;
          return http.Response('{}', 403);
        }
        return groupHeader();
      }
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
              'caption': 'Treino',
              'kind': 'photo',
              'author_name': 'Membro',
              'mine': false,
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
        home: GymiauFeed(
          user: user,
          group: const GymiauGroup(id: draft, name: 'Grupo', owner: true),
          cloud: cloud,
        ),
      ),
    );
    await tester.pumpAndSettle();
    final caption = find.text('Treino');
    final unavailable = find.text('Imagem indisponível. Tentar novamente');
    await tester.scrollUntilVisible(
      unavailable,
      150,
      scrollable: find.byWidgetPredicate(
        (widget) =>
            widget is Scrollable && widget.axisDirection == AxisDirection.down,
      ),
    );
    expect(
      tester.getTopLeft(caption).dy,
      lessThan(tester.getTopLeft(unavailable).dy),
    );
    await tester.scrollUntilVisible(
      find.text('Ver publicação'),
      150,
      scrollable: find.byWidgetPredicate(
        (widget) =>
            widget is Scrollable && widget.axisDirection == AxisDirection.down,
      ),
    );
    await Scrollable.ensureVisible(
      tester.element(find.text('Ver publicação')),
      alignment: .5,
    );
    await tester.pumpAndSettle();
    expect(find.text('Ver publicação').hitTestable(), findsOneWidget);
    await tester.tap(find.text('Ver publicação'));
    await tester.pumpAndSettle();
    expect(checked, isTrue);
    expect(find.text('Publicação indisponível.'), findsOneWidget);
  });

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
      if (request.url.path.endsWith('gymiau_group_view')) {
        return groupHeader();
      }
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
        if (request.url.path.endsWith('gymiau_group_view')) {
          return groupHeader();
        }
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
      await tester.scrollUntilVisible(
        find.text('Participante'),
        150,
        scrollable: find.byWidgetPredicate(
          (widget) =>
              widget is Scrollable &&
              widget.axisDirection == AxisDirection.down,
        ),
      );
      expect(find.text('Participante'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Card de treino informado pelo autor (não verificado)'),
        100,
        scrollable: find.byWidgetPredicate(
          (widget) =>
              widget is Scrollable &&
              widget.axisDirection == AxisDirection.down,
        ),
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
