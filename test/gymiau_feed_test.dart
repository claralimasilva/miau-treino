import 'dart:async';
import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:miau_treino/cloud_client.dart';
import 'package:miau_treino/gymiau_client.dart';
import 'package:miau_treino/gymiau_feed.dart';
import 'package:miau_treino/training_theme.dart';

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
  testWidgets(
    'mídia atrasada ou com erro mantém a altura e o scroll reutiliza bytes',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 1100);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final portrait = Completer<http.Response>();
      final landscape = img.encodePng(img.Image(width: 40, height: 10));
      final reads = <String, int>{};
      String object(int index) => index == 0
          ? '$draft.png'
          : '${draft.substring(0, draft.length - 1)}${index + 1}.png';
      final transport = MockClient((request) async {
        final endpoint = request.url.path;
        if (endpoint.endsWith('gymiau_group_view')) return groupHeader();
        if (endpoint.contains('/storage/')) {
          final object = request.url.pathSegments.last;
          reads.update(object, (count) => count + 1, ifAbsent: () => 1);
          if (object == '$draft.png') return portrait.future;
          if (object == '${draft.substring(0, draft.length - 1)}2.png') {
            return http.Response('{}', 404);
          }
          return http.Response.bytes(landscape, 200);
        }
        return http.Response(
          jsonEncode({
            'posts': [
              for (var index = 0; index < 9; index++)
                {
                  'id': '$draft-$index',
                  'published_at': '2026-12-16T00:00:00Z',
                  'object_path': '$user/${object(index)}',
                  'caption': 'Foto $index',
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
      await tester.pump();
      await tester.pump();
      final second = find.text('Foto 1');
      final nextOffset = tester.getTopLeft(second).dy;
      portrait.complete(
        http.Response.bytes(
          img.encodePng(img.Image(width: 10, height: 40)),
          200,
        ),
      );
      final frame = find.descendant(
        of: find.widgetWithText(Card, 'Foto 0'),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Semantics &&
              widget.properties.label == 'Ampliar foto de treino',
        ),
      );
      for (var attempt = 0; attempt < 100; attempt++) {
        await tester.pump();
        if (frame.evaluate().isNotEmpty) break;
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
      }
      expect(frame, findsOneWidget);
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(second).dy, nextOffset);
      expect(
        find.text('Imagem indisponível. Tentar novamente'),
        findsOneWidget,
      );
      expect(reads['$draft.png'], 1);

      final scrollable = find.byWidgetPredicate(
        (widget) =>
            widget is Scrollable && widget.axisDirection == AxisDirection.down,
      );
      await tester.scrollUntilVisible(
        find.text('Foto 8'),
        450,
        scrollable: scrollable,
      );
      await tester.pumpAndSettle();
      expect(find.text('Foto 0'), findsNothing);
      await tester.scrollUntilVisible(
        find.text('Foto 0'),
        -450,
        scrollable: scrollable,
      );
      await tester.pumpAndSettle();
      expect(find.text('Foto 0'), findsOneWidget);
      expect(reads['$draft.png'], 1);
    },
  );

  for (final fixture in [
    (name: 'paisagem', width: 400, height: 200, viewport: 390.0),
    (name: 'quadrada', width: 300, height: 300, viewport: 900.0),
    (name: 'três por quatro', width: 300, height: 400, viewport: 390.0),
    (name: 'vertical longa', width: 200, height: 500, viewport: 900.0),
  ]) {
    testWidgets('foto ${fixture.name} preenche o post até 3:4', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(fixture.viewport, 1500);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      final png = img.encodePng(
        img.Image(width: fixture.width, height: fixture.height)
          ..clear(img.ColorRgb8(100, 160, 200)),
      );
      var mediaReads = 0;
      final transport = MockClient((request) async {
        if (request.url.path.endsWith('gymiau_group_view')) {
          return groupHeader();
        }
        if (request.url.path.contains('/storage/')) {
          mediaReads++;
          return http.Response.bytes(png, 200);
        }
        return http.Response(
          jsonEncode({
            'posts': [
              {
                'id': draft,
                'published_at': '2026-12-16T00:00:00Z',
                'object_path': path,
                'caption': 'Legenda preservada',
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
      final photo = find.byWidgetPredicate(
        (widget) => widget is Image && widget.semanticLabel == 'Foto de treino',
      );
      final expand = find.descendant(
        of: photo,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Semantics &&
              widget.properties.label == 'Ampliar foto de treino',
        ),
      );
      // Wait for the real decoded frame, not just the network response.
      for (var attempt = 0; attempt < 100; attempt++) {
        await tester.pump();
        if (expand.evaluate().isNotEmpty) break;
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
      }
      expect(expand, findsOneWidget);
      await tester.pumpAndSettle();
      final size = tester.getSize(photo);
      final headerWidth = tester
          .getSize(find.widgetWithText(ListTile, 'Membro'))
          .width;
      final source = Size(fixture.width.toDouble(), fixture.height.toDouble());
      final naturalHeight = size.width * source.height / source.width;
      final cap = size.width * 4 / 3;
      expect(size.width, closeTo(headerWidth, .1));
      expect(size.height, closeTo(naturalHeight.clamp(0.0, cap), .1));
      final image = tester.widget<Image>(photo);
      expect(image.fit, BoxFit.cover);
      expect(image.alignment, Alignment.center);
      final fitted = applyBoxFit(image.fit!, source, size);
      expect(fitted.destination, size);
      expect(fitted.source.width, closeTo(source.width, .01));
      if (naturalHeight <= cap) {
        expect(fitted.source.height, closeTo(source.height, .01));
      } else {
        expect(fitted.source.height, closeTo(source.width * 4 / 3, .01));
      }
      expect(find.text('Legenda preservada'), findsOneWidget);
      expect(mediaReads, 1);

      if (fixture.name == 'vertical longa') {
        await tester.ensureVisible(expand);
        await tester.tap(
          find.descendant(of: expand, matching: find.byType(InkWell)),
        );
        await tester.pumpAndSettle();
        final viewer = find.byType(InteractiveViewer);
        final full = find.descendant(of: viewer, matching: photo);
        expect(tester.widget<Image>(full).fit, BoxFit.contain);
        expect(tester.widget<Image>(full).image, same(image.image));
        expect(
          tester.getSize(full).aspectRatio,
          closeTo(source.aspectRatio, .001),
        );
        await tester.tap(find.byType(CloseButton));
        await tester.pumpAndSettle();
        expect(tester.getSize(photo), size);
        expect(mediaReads, 1);
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('paginação mantém as linhas em erro transitório e limpa em 403', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    var appendStatus = 500;
    final transport = MockClient((request) async {
      final endpoint = request.url.path;
      if (endpoint.endsWith('gymiau_group_view')) return groupHeader();
      if (endpoint.contains('/storage/')) return http.Response('{}', 404);
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      if (body['before_id'] != null) return http.Response('{}', appendStatus);
      return http.Response(
        jsonEncode({
          'posts': [
            for (var i = 0; i < 20; i++)
              {
                'id': '$draft-$i',
                'published_at': '2026-12-16T00:00:00Z',
                'object_path': path,
                'caption': 'Página inicial $i',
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
    final scroller = find.byWidgetPredicate(
      (widget) =>
          widget is Scrollable && widget.axisDirection == AxisDirection.down,
    );
    final loadMore = find.text('Carregar mais');
    await tester.scrollUntilVisible(
      loadMore,
      460,
      scrollable: scroller,
      maxScrolls: 100,
    );
    await tester.ensureVisible(loadMore);
    await tester.tap(loadMore);
    await tester.pumpAndSettle();
    expect(find.text('Página inicial 19'), findsOneWidget);
    expect(
      find.textContaining('Não foi possível carregar as publicações'),
      findsOneWidget,
    );

    appendStatus = 403;
    final retry = find.text('Tentar novamente');
    await tester.ensureVisible(retry);
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(find.text('Página inicial 19'), findsNothing);
    expect(find.text('Você não tem mais acesso a este grupo.'), findsOneWidget);
  });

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

  testWidgets('detail reaction updates feed without downloading it again', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(480, 1500);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAwAAAAMCAIAAADZF8uwAAAAF0lEQVR4nGM86VbB'
      'QAgwEVQxqmgAFAEAuhEBn9fsQygAAAAASUVORK5CYII=',
    );
    final summary = {
      'reactions': <String, int>{},
      'my_reaction': null,
      'comment_count': 0,
    };
    final post = {
      'id': draft,
      'published_at': '2026-12-16T00:00:00Z',
      'object_path': path,
      'caption': 'Foto do treino',
      'kind': 'photo',
      'author_name': 'Membro',
      'mine': false,
      'interactions': summary,
    };
    var feedReads = 0, detailReads = 0, imageReads = 0, reactions = 0;
    final transport = MockClient((request) async {
      final endpoint = request.url.path;
      if (endpoint.contains('/storage/')) {
        imageReads++;
        return http.Response.bytes(png, 200);
      }
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      expect(body['expected_user'], user);
      expect(body['group_id'], draft);
      if (endpoint.endsWith('gymiau_group_view')) {
        if (body['post_id'] == null) return groupHeader();
        expect(body['post_id'], draft);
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
      if (endpoint.endsWith('gymiau_post_interaction')) {
        expect(body['post_id'], draft);
        expect(body['operation'], 'react');
        expect(body['payload'], {'reaction': 'like'});
        reactions++;
        return http.Response(
          jsonEncode({
            'reactions': {'like': 1},
            'my_reaction': 'like',
            'comment_count': 0,
          }),
          200,
        );
      }
      fail('Unexpected GymCats endpoint: $endpoint');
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
    expect(find.text('0 reações'), findsOneWidget);
    expect((feedReads, detailReads, imageReads, reactions), (1, 0, 1, 0));

    await tester.tap(find.text('Ver publicação').hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('Publicação'), findsOneWidget);
    expect((feedReads, detailReads, imageReads, reactions), (1, 1, 2, 0));

    await tester.tap(find.widgetWithText(TextButton, 'Curtir').hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('1 reação'), findsOneWidget);
    expect((feedReads, detailReads, imageReads, reactions), (1, 1, 2, 1));

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Ver publicação'), findsOneWidget);
    expect(find.text('1 reação'), findsOneWidget);
    expect(find.text('Curtir'), findsOneWidget);
    expect((feedReads, detailReads, imageReads, reactions), (1, 1, 2, 1));
    expect(tester.takeException(), isNull);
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
    testWidgets('card amplia, fecha e preserva o feed em ${brightness.name}', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 500);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      final artwork = img.Image(width: 250, height: 400)
        ..clear(img.ColorRgb8(128, 128, 128));
      final png = img.encodePng(artwork);
      var mediaReads = 0;
      var feedReads = 0;
      final transport = MockClient((request) async {
        if (request.url.path.endsWith('gymiau_group_view')) {
          return groupHeader();
        }
        if (request.url.path.contains('/storage/')) {
          mediaReads++;
          return http.Response.bytes(png, 200);
        }
        feedReads++;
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
      final theme = trainingTheme(
        brightness,
        palette: TrainingPalette.lavender,
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: GymiauFeed(
            user: user,
            group: const GymiauGroup(id: draft, name: 'Grupo', owner: true),
            cloud: cloud,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final scroller = find.descendant(
        of: find.byKey(const PageStorageKey((user, draft, 0))),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Scrollable &&
              widget.axisDirection == AxisDirection.down,
        ),
      );
      expect(scroller, findsOneWidget);
      final image = find.byWidgetPredicate(
        (widget) => widget is Image && widget.semanticLabel == 'Card de treino',
      );
      Future<void> waitForArtwork() async {
        final artwork = find.descendant(
          of: image,
          matching: find.byType(ClipRRect),
        );
        for (var attempt = 0; attempt < 100; attempt++) {
          await tester.pump();
          if (artwork.evaluate().isNotEmpty) return;
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
        }
        await tester.pump();
        expect(artwork, findsOneWidget, reason: 'O PNG deve decodificar.');
      }

      await tester.scrollUntilVisible(image, 100, scrollable: scroller);
      await tester.ensureVisible(image);
      final provider = tester.widget<Image>(image).image;
      await waitForArtwork();
      await tester.ensureVisible(image);
      await tester.pumpAndSettle();
      final offset = tester.state<ScrollableState>(scroller).position.pixels;
      expect(offset, greaterThan(0));

      final clip = find.descendant(of: image, matching: find.byType(ClipRRect));
      final size = tester.getSize(clip);
      expect(size.aspectRatio, closeTo(250 / 400, .001));
      final corners = tester.widget<ClipRRect>(clip).clipper!.getClip(size);
      for (final point in [
        const Offset(1, 1),
        Offset(size.width - 1, 1),
        Offset(1, size.height - 1),
        Offset(size.width - 1, size.height - 1),
      ]) {
        expect(corners.contains(point), isFalse);
      }
      expect(corners.contains(size.center(Offset.zero)), isTrue);

      final thumbnailSemantics = find.descendant(
        of: image,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Semantics &&
              widget.properties.label == 'Ampliar card de treino',
        ),
      );
      final semantics = tester.ensureSemantics();
      try {
        final semanticsProperties = tester
            .widget<Semantics>(thumbnailSemantics)
            .properties;
        expect(semanticsProperties.button, isTrue);
        expect(semanticsProperties.onTap, isNotNull);
      } finally {
        semantics.dispose();
      }
      final thumbnail = find.descendant(
        of: thumbnailSemantics,
        matching: find.byType(InkWell),
      );
      expect(thumbnail, findsOneWidget);
      await tester.tap(thumbnail);
      await tester.pumpAndSettle();
      final viewer = find.byType(InteractiveViewer);
      final viewerImage = find.descendant(of: viewer, matching: image);
      await waitForArtwork();
      expect(tester.widget<Image>(viewerImage).image, same(provider));
      // At 1x, a short viewport can be smaller than the original thumbnail.
      // The interactive zoom below verifies actual magnification.
      expect(tester.getSize(viewerImage).height, greaterThan(0));
      expect(
        Theme.of(tester.element(viewer)).scaffoldBackgroundColor,
        theme.scaffoldBackgroundColor,
      );
      final transform = tester
          .widget<InteractiveViewer>(viewer)
          .transformationController!;
      await tester.tap(find.byTooltip('Ampliar imagem'));
      await tester.pumpAndSettle();
      expect(transform.value.getMaxScaleOnAxis(), closeTo(2, .001));
      await tester.tap(find.byTooltip('Restaurar zoom'));
      expect(transform.value.isIdentity(), isTrue);
      await tester.tap(find.byType(CloseButton));
      await tester.pumpAndSettle();
      expect(tester.state<ScrollableState>(scroller).position.pixels, offset);

      await tester.tap(thumbnail);
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(viewer, findsNothing);
      expect(tester.state<ScrollableState>(scroller).position.pixels, offset);

      await tester.tap(thumbnail);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(viewer, findsNothing);

      await tester.tap(thumbnail);
      await tester.pumpAndSettle();
      // A same-account token refresh must not close the viewer.
      cloud.session = {...session(), 'access_token': 'refreshed-token'};
      await tester.pumpAndSettle();
      expect(viewer, findsOneWidget);
      // Opening, zooming, closing and refreshing the token do not fetch media.
      expect(mediaReads, 1);
      final activeSession = cloud.session!;
      // Cover both account switching and logout with the real session setter.
      cloud.session = brightness == Brightness.light
          ? {
              ...session(),
              'user': {'id': 'another-user'},
            }
          : null;
      await tester.pumpAndSettle();
      expect(viewer, findsNothing);
      expect(image, findsNothing);
      expect(find.text('A conta mudou. Volte ao GymCats.'), findsOneWidget);
      expect(mediaReads, 1);
      // Returning to the first account must not resurrect the removed viewer.
      cloud.session = activeSession;
      await tester.pumpAndSettle();
      expect(viewer, findsNothing);
      // Leave and return within a single frame: the captured revision still
      // invalidates the viewer permanently.
      await tester.scrollUntilVisible(image, 100, scrollable: scroller);
      await tester.ensureVisible(image);
      await tester.pumpAndSettle();
      await waitForArtwork();
      // Restoring the authorized feed recreates the thumbnail in a new session.
      // Its private media cache is cold, so exactly one new read is expected.
      expect(mediaReads, 2);
      await tester.tap(thumbnail);
      await tester.pumpAndSettle();
      expect(viewer, findsOneWidget);
      expect(mediaReads, 2);
      cloud.session = null;
      cloud.session = activeSession;
      await tester.pumpAndSettle();
      expect(viewer, findsNothing);
      expect(mediaReads, 2);
      expect(feedReads, 1);
      expect(tester.takeException(), isNull);
    });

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
        find.text('Card de treino informado pelo autor'),
        100,
        scrollable: find.byWidgetPredicate(
          (widget) =>
              widget is Scrollable &&
              widget.axisDirection == AxisDirection.down,
        ),
      );
      expect(find.text('Card de treino informado pelo autor'), findsOneWidget);
      expect(find.byTooltip('Atualizar feed'), findsOneWidget);
      expect(find.byTooltip('Minhas publicações'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
