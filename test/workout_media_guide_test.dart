import 'package:flutter/foundation.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miau_treino/workout_media.dart';
import 'package:miau_treino/workout_media_guide.dart';

void main() {
  testWidgets('steps never launch Android settings without a button tap', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    tester.view.physicalSize = const Size(400, 850);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var appSettings = 0;
    var accessSettings = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: WorkoutMediaPermissionGuide(
          openAppDetails: () async {
            appSettings++;
            return false;
          },
          openAccess: () async {
            accessSettings++;
            return true;
          },
        ),
      ),
    );
    expect(
      find.bySemanticsLabel('Etapa 1 de 3: A permissão é opcional'),
      findsOneWidget,
    );
    await tester.tap(find.text('Próxima etapa'));
    await tester.pumpAndSettle();
    expect(
      find.bySemanticsLabel('Etapa 2 de 3: Apareceu “Configuração restrita”?'),
      findsOneWidget,
    );
    expect(appSettings + accessSettings, 0);
    final appButton = find.text('Abrir informações do app');
    await tester.scrollUntilVisible(
      appButton,
      140,
      scrollable: find.descendant(
        of: find.byKey(const PageStorageKey(1)),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.tap(appButton);
    await tester.pumpAndSettle();
    expect(appSettings, 1);
    expect(
      find.text('Abra manualmente: Configurações > Apps > Miau Treino.'),
      findsOneWidget,
    );
    await tester.drag(find.byType(PageView), const Offset(-320, 0));
    await tester.pumpAndSettle();
    expect(accessSettings, 0);
    final accessButton = find.text('Abrir acesso às notificações');
    await tester.ensureVisible(accessButton);
    await tester.tap(accessButton);
    await tester.pumpAndSettle();
    expect(accessSettings, 1);
    semantics.dispose();
  });

  testWidgets('separate Android channel commands and non-Android fallback', (
    tester,
  ) async {
    const channel = MethodChannel('miau_treino/media_controls');
    final methods = <String>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      methods.add(call.method);
      return true;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      debugDefaultTargetPlatformOverride = null;
    });
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    expect(await AndroidWorkoutMediaBridge.openAppDetailsSettings(), isTrue);
    expect(
      await const AndroidWorkoutMediaBridge().openAccessSettings(),
      isTrue,
    );
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    expect(await AndroidWorkoutMediaBridge.openAppDetailsSettings(), isFalse);
    expect(methods, ['openAppDetailsSettings', 'openAccessSettings']);
  });
}
