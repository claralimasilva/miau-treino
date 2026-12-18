// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:miau_treino/main.dart';
import 'package:miau_treino/settings_chevron.dart';
import 'package:miau_treino/training_store.dart';
import 'package:miau_treino/workout_media.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _SettingsBridge implements WorkoutMediaBridge {
  @override
  bool get supported => true;
  @override
  Future<bool> hasAccess() async => false;
  @override
  Future<bool> openAccessSettings() async => true;
  @override
  Stream<Object?> get states => const Stream.empty();
  @override
  Future<bool> command(String id, String action, {int? positionMs}) async =>
      false;
  @override
  Future<bool> selectSession(String id) async => false;
}

Future<void> _openSettings(WidgetTester tester, TargetPlatform platform) async {
  debugDefaultTargetPlatformOverride = platform;
  SharedPreferences.setMockInitialValues({
    'miau_treino_name_prompted_v1': true,
    'miau_widget_neutral_v1': true,
  });
  await tester.binding.setSurfaceSize(const Size(320, 660));
  tester.platformDispatcher.textScaleFactorTestValue = 1.6;
  addTearDown(() async {
    tester.platformDispatcher.clearTextScaleFactorTestValue();
    await tester.binding.setSurfaceSize(null);
    debugDefaultTargetPlatformOverride = null;
    workoutMediaControllerOverride = null;
  });
  await initializeDateFormatting('pt_BR');
  await tester.pumpWidget(const MiauTreinoApp());
  await tester.pumpAndSettle();
  await tester.tap(
    find
        .byWidgetPredicate(
          (widget) =>
              widget is NavigationDestination && widget.label == 'Ajustes',
        )
        .hitTestable(),
  );
  await tester.pumpAndSettle();
}

Finder _header(String title) => find.widgetWithText(ExpansionTile, title);
Finder _arrow(Finder header) =>
    find.descendant(of: header, matching: find.byType(SettingsChevron)).first;

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target.hitTestable().first);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Android widgets follow Appearance and keep the nested guide', (
    tester,
  ) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    var refreshes = 0;
    messenger.setMockMethodCallHandler(homeWidgetChannel, (call) async {
      if (call.method == 'refresh') refreshes++;
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(homeWidgetChannel, null),
    );
    workoutMediaControllerOverride = () =>
        WorkoutMediaController(bridge: _SettingsBridge());
    await _openSettings(tester, TargetPlatform.android);
    final appearance = _header('Aparência');
    final widgets = _header('Widgets');
    expect(widgets, findsNothing);
    await _tap(tester, find.text('Aparência'));
    expect(
      find.descendant(of: appearance, matching: find.text('Widgets')),
      findsOneWidget,
    );
    expect(find.byType(SwitchListTile), findsNothing);
    expect(
      tester.getCenter(_arrow(widgets)).dx,
      closeTo(tester.getCenter(_arrow(appearance)).dx, .01),
    );
    await _tap(tester, find.text('Widgets'));
    expect(find.text('Segue a aparência do app'), findsOneWidget);
    expect(find.widgetWithText(SwitchListTile, 'Tema neutro'), findsNothing);
    await _tap(tester, find.widgetWithText(ChoiceChip, 'Lavanda'));
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('miau_palette'), 'lavender');
    expect(prefs.getBool('miau_widget_neutral_v1'), isTrue);
    expect(refreshes, 1);
    await _tap(tester, find.text('Como adicionar um widget'));
    expect(find.text('Widgets na tela inicial'), findsOneWidget);
    await _tap(tester, find.text('Fechar'));
    await _tap(tester, find.text('Aparência'));
    expect(find.text('Como adicionar um widget'), findsNothing);
    await _tap(tester, find.text('Aparência'));
    expect(find.text('Como adicionar um widget'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'headers and navigation align with wrapped text; media has separator',
    (tester) async {
      workoutMediaControllerOverride = () =>
          WorkoutMediaController(bridge: _SettingsBridge());
      await _openSettings(tester, TargetPlatform.android);
      final appearance = _header('Aparência');
      final axis = tester.getCenter(_arrow(appearance)).dx;
      for (final title in [
        'Perfil',
        'Conta Miau e backup',
        'Minirreprodutor',
        'Treino e notificações',
      ]) {
        expect(tester.getCenter(_arrow(_header(title))).dx, closeTo(axis, .01));
      }
      final fitness = find.widgetWithText(ListTile, 'Integrações fitness');
      expect(tester.getCenter(_arrow(fitness)).dx, closeTo(axis, .01));
      final description = find.text('Controles de mídia durante o treino');
      expect(tester.widget<Text>(description).maxLines, isNull);
      expect(
        tester.getSize(description).height,
        greaterThan(tester.getSize(find.text('Original')).height),
      );
      final rows = tester
          .widgetList<Column>(find.byType(Column))
          .firstWhere(
            (column) => column.children.any(
              (w) =>
                  w is ExpansionTile &&
                  w.title is Text &&
                  (w.title as Text).data == 'Minirreprodutor',
            ),
          )
          .children;
      final mediaIndex = rows.indexWhere(
        (w) =>
            w is ExpansionTile &&
            w.title is Text &&
            (w.title as Text).data == 'Minirreprodutor',
      );
      expect(rows[mediaIndex - 1], isA<Divider>());
      expect(rows[mediaIndex + 1], isA<Divider>());
      final media = _header('Minirreprodutor');
      await _tap(tester, find.text('Minirreprodutor'));
      expect(find.text('Mostrar minirreprodutor'), findsOneWidget);
      expect(
        tester
            .widget<AnimatedRotation>(
              find.descendant(
                of: _arrow(media),
                matching: find.byType(AnimatedRotation),
              ),
            )
            .turns,
        .5,
      );
      expect(tester.getCenter(_arrow(media)).dx, closeTo(axis, .01));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Widgets remains hidden on a non-Android platform', (
    tester,
  ) async {
    await _openSettings(tester, TargetPlatform.iOS);
    await _tap(tester, find.text('Aparência'));
    expect(find.text('Widgets'), findsNothing);
    expect(find.text('Como adicionar um widget'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
