// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:miau_treino/app_settings.dart';
import 'package:miau_treino/main.dart';
import 'package:miau_treino/models.dart';
import 'package:miau_treino/training_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'apaga os dados e volta ao primeiro uso somente após confirmação',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'miau_treino_user_name_v1': 'Clara',
        'miau_treino_name_prompted_v1': true,
        'miau_notifications_enabled': true,
        'miau_automatic_updates_enabled': false,
        'miau_last_downloaded_release_tag': 'v1.0.9',
      });
      await initializeDateFormatting('pt_BR');
      final seededStore = TrainingStore();
      addTearDown(seededStore.dispose);
      await seededStore.addWorkout('Minha ficha');
      await seededStore.addRecord(
        WorkoutRecord(name: 'Minha ficha', date: DateTime(2026), minutes: 35),
      );
      await seededStore.savePayment(
        dueDate: DateTime(2026, 12, 9),
        amount: 120,
      );

      const channel = MethodChannel('com.clara.miautreino/app_settings');
      const secureStorageChannel = MethodChannel(
        'plugins.it_nomads.com/flutter_secure_storage',
      );
      final messenger = tester.binding.defaultBinaryMessenger;
      var clearCount = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'clearLocalAppData') clearCount++;
        return null;
      });
      messenger.setMockMethodCallHandler(
        secureStorageChannel,
        (call) async => null,
      );
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      addTearDown(
        () => messenger.setMockMethodCallHandler(secureStorageChannel, null),
      );

      await tester.pumpWidget(const MiauTreinoApp());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ajustes'));
      await tester.pumpAndSettle();

      final settingsScroll = find.byType(Scrollable).first;
      final privacy = find.text('Dados e privacidade');
      await tester.scrollUntilVisible(
        privacy.hitTestable(),
        160,
        scrollable: settingsScroll,
      );
      await tester.pumpAndSettle();
      await tester.tap(privacy.hitTestable());
      await tester.pumpAndSettle();
      final resetAction = find.text('Apagar todos os dados');
      await tester.scrollUntilVisible(
        resetAction.hitTestable(),
        160,
        scrollable: settingsScroll,
      );
      await tester.ensureVisible(resetAction);
      await tester.pumpAndSettle();
      await tester.tap(resetAction);
      await tester.pumpAndSettle();
      expect(find.text('Apagar todos os dados?'), findsOneWidget);

      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(clearCount, 0);

      final stillSaved = TrainingStore();
      addTearDown(stillSaved.dispose);
      await stillSaved.load();
      expect(stillSaved.userName, 'Clara');
      expect(stillSaved.data.history, hasLength(1));
      expect(stillSaved.data.workouts.last.name, 'Minha ficha');
      expect(stillSaved.data.monthlyAmount, 120);

      await tester.tap(resetAction);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Apagar dados'));
      final resetDialog = find.text('Apagar todos os dados?');
      for (var i = 0; i < 50 && resetDialog.evaluate().isNotEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(resetDialog, findsNothing);

      final restoredStore = TrainingStore();
      addTearDown(restoredStore.dispose);
      await restoredStore.load();
      expect(clearCount, 1);
      expect(find.text('Boas-vindas ao Miau Treino!'), findsOneWidget);
      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        0,
      );
      expect(restoredStore.userName, isNull);
      expect(restoredStore.shouldAskForName, isTrue);
      expect(restoredStore.data.workouts, starterWorkouts());
      expect(restoredStore.data.history, isEmpty);
      expect(restoredStore.data.paymentDue, isNull);
      expect(restoredStore.data.monthlyAmount, 0);
      final settings = AppSettings();
      final values = await settings.load();
      expect(values.notificationsEnabled, isFalse);
      expect(values.automaticUpdatesEnabled, isTrue);
      expect(restoredStore.shouldAskForGender, isTrue);
    },
  );
}
