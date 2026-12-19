import 'dart:convert';

import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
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
  testWidgets('bottom Android gesture does not drag the GymCats feed', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 820);
    tester.view.systemGestureInsets = const FakeViewPadding(bottom: 42);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetSystemGestureInsets);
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
      return http.Response(
        jsonEncode({
          'posts': [
            for (var i = 0; i < 10; i++)
              {
                'id': 'post-$i',
                'published_at': '2026-12-16T00:00:00Z',
                'object_path': path,
                'caption': 'Treino $i',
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
          cloud: cloud,
          user: user,
          group: const GymiauGroup(id: draft, name: 'Grupo', owner: true),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final scroll = tester.state<ScrollableState>(find.byType(Scrollable).first);
    expect(scroll.position.pixels, 0);
    expect(scroll.position.maxScrollExtent, greaterThan(0));

    // Starting below y=778 should not form a Flutter scroll gesture.
    await tester.dragFrom(const Offset(145, 810), const Offset(0, -180));
    await tester.pumpAndSettle();
    expect(scroll.position.pixels, 0);

    await tester.dragFrom(const Offset(145, 755), const Offset(0, -180));
    await tester.pumpAndSettle();
    expect(scroll.position.pixels, greaterThan(0));
    expect(find.byTooltip('Nova publicação').hitTestable(), findsOneWidget);
  });
}
