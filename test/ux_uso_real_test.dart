import 'dart:async';
import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:miau_treino/cloud_auto.dart';
import 'package:miau_treino/cloud_client.dart';
import 'package:miau_treino/cloud_panel.dart';
import 'package:miau_treino/gymiau_client.dart';
import 'package:miau_treino/gymiau_feed.dart';
import 'package:miau_treino/main.dart';
import 'package:miau_treino/models.dart';
import 'package:miau_treino/training_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'gymiau_posts_test.dart' show draft, path, session, user;

void main() {
  http.Response groupHeader({String name = 'Grupo Teste'}) => http.Response(
    jsonEncode({'id': draft, 'name': name, 'owner': true, 'member_count': 2}),
    200,
  );

  http.Response feedPage(String caption) => http.Response(
    jsonEncode({
      'posts': [
        {
          'id': draft,
          'published_at': '2026-12-20T12:00:00Z',
          'object_path': path,
          'caption': caption,
          'kind': 'photo',
          'author_name': 'Alice',
          'mine': false,
        },
      ],
    }),
    200,
  );

  setUp(() async {
    trainingCloudBusy = false;
    SharedPreferences.setMockInitialValues({
      'miau_treino_name_prompted_v1': true,
    });
    await initializeDateFormatting('pt_BR');
  });

  tearDown(() {
    trainingCloudBusy = false;
  });

  testWidgets(
    'feed preserva posts em falha transitória e limpa em 403 no groupView',
    (tester) async {
      var viewStatus = 200;
      final transport = MockClient((request) async {
        if (request.url.path.endsWith('gymiau_group_view')) {
          return viewStatus == 200
              ? groupHeader()
              : http.Response('{}', viewStatus);
        }
        if (request.url.path.contains('/storage/')) {
          return http.Response('{}', 404);
        }
        return feedPage('Post autorizado');
      });
      addTearDown(transport.close);
      final cloud = MiauCloud(transport, persistSession: false)
        ..session = session();

      await tester.pumpWidget(
        MaterialApp(
          home: GymiauFeed(
            user: user,
            group: const GymiauGroup(
              id: draft,
              name: 'Grupo Teste',
              owner: true,
            ),
            cloud: cloud,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Post autorizado'), findsOneWidget);

      // Falha transitória (500): mantém posts anteriores com aviso e retry.
      viewStatus = 500;
      await tester.tap(find.byTooltip('Atualizar feed'));
      await tester.pumpAndSettle();
      expect(find.text('Post autorizado'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('feed-refresh-warning')),
        findsOneWidget,
      );
      expect(find.text('Tentar novamente'), findsOneWidget);

      // Recuperação ao tentar novamente.
      viewStatus = 200;
      await tester.tap(find.text('Tentar novamente'));
      await tester.pumpAndSettle();
      expect(find.text('Post autorizado'), findsOneWidget);
      expect(find.byKey(const ValueKey('feed-refresh-warning')), findsNothing);

      // Perda de autorização (403 no groupView): limpa os posts.
      viewStatus = 403;
      await tester.tap(find.byTooltip('Atualizar feed'));
      await tester.pumpAndSettle();
      expect(find.text('Post autorizado'), findsNothing);
      expect(find.text('Grupo ou publicação indisponível.'), findsOneWidget);
    },
  );

  testWidgets(
    'ranking limpa dados antigos ao trocar período e preserva estrutura carregando',
    (tester) async {
      Completer<http.Response>? pendingMonth;
      final transport = MockClient((request) async {
        if (request.url.path.endsWith('gymiau_group_view')) {
          return groupHeader();
        }
        if (request.url.path.endsWith('gymiau_group_ranking')) {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final period = body['period'] as String;
          if (period == 'month' && pendingMonth != null) {
            return pendingMonth.future;
          }
          return http.Response(
            jsonEncode({
              'period': period,
              'timezone': 'America/Fortaleza',
              'rows': [
                {
                  'name': period == 'week' ? 'Semana Alice' : 'Mês Bia',
                  'position': 1,
                  'days': period == 'week' ? 2 : 9,
                  'mine': true,
                },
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
            group: const GymiauGroup(
              id: draft,
              name: 'Grupo Teste',
              owner: true,
            ),
            cloud: cloud,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Classificação'));
      await tester.pumpAndSettle();
      expect(find.text('Semana Alice'), findsOneWidget);

      pendingMonth = Completer<http.Response>();
      await tester.tap(find.text('Mês'));
      await tester.pump();
      expect(find.text('Semana Alice'), findsNothing);
      expect(
        find.byKey(const ValueKey('ranking-loading-placeholder')),
        findsOneWidget,
      );

      pendingMonth.complete(
        http.Response(
          jsonEncode({
            'period': 'month',
            'timezone': 'America/Fortaleza',
            'rows': [
              {'name': 'Mês Bia', 'position': 1, 'days': 9, 'mine': true},
            ],
          }),
          200,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Mês Bia'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('ranking-loading-placeholder')),
        findsNothing,
      );
    },
  );

  testWidgets(
    'CloudPanel destaca Sincronizar agora e explica bloqueio por sincronização',
    (tester) async {
      final store = TrainingStore();
      addTearDown(store.dispose);
      final previous = trainingCloudClient.session;
      trainingCloudClient.session = session();
      addTearDown(() => trainingCloudClient.session = previous);
      store.cloudApplying = true;
      addTearDown(() => store.cloudApplying = false);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListView(
              children: [
                CloudPanel(
                  store: store,
                  onboarding: false,
                  onRestored: () async {},
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Conta Miau e backup'));
      await tester.pump(const Duration(milliseconds: 300));

      expect(
        find.widgetWithText(FilledButton, 'Sincronizar agora'),
        findsOneWidget,
      );
      expect(
        find.text(
          'Sincronização em andamento. Outras ações ficam disponíveis ao concluir.',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'sessão ativa compacta marcadores e remove texto permanente em 320dp 2x escuro',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 740);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      const data = TrainingData(
        workouts: [
          Workout(
            id: 'w-many-sets',
            name: 'Treino Longo',
            exercises: [
              Exercise(
                id: 'e-many-sets',
                name: 'Supino',
                focus: 'Peito',
                sets: 8,
                reps: 10,
                weight: 22.5,
                restSeconds: 60,
              ),
            ],
          ),
        ],
        history: [],
      );
      SharedPreferences.setMockInitialValues({
        'miau_treino_data_v1': data.encode(),
        'miau_treino_name_prompted_v1': true,
      });

      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);

      await tester.pumpWidget(const MiauTreinoApp());
      await tester.pumpAndSettle();
      final start = find.widgetWithText(FilledButton, 'Começar treino');
      await tester.scrollUntilVisible(
        start,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(start);
      await tester.pumpAndSettle();
      await tester.tap(start);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Supino'));
      await tester.pumpAndSettle();

      final strengthValues = find.byKey(
        const ValueKey('session-strength-values'),
        skipOffstage: false,
      );
      expect(strengthValues, findsOneWidget);
      await tester.ensureVisible(strengthValues);
      await tester.pumpAndSettle();
      expect(
        find.text('Toque para ajustar. Concluir registra estes valores.'),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('session-sets'), skipOffstage: false),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
