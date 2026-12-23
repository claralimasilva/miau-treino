import 'dart:async';
import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:miau_treino/models.dart';
import 'package:miau_treino/share_workout_card.dart';
import 'package:miau_treino/weather_controller.dart';
import 'package:miau_treino/weather_header.dart';
import 'package:miau_treino/weather_neighborhoods.dart';
import 'package:miau_treino/weather_service.dart';
import 'package:miau_treino/workout_rating.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Location implements WeatherLocationSource {
  _Location(this.point);
  WeatherPlace? point;
  final prompts = <bool>[];

  @override
  Future<WeatherPlace?> locate({required bool requestPermission}) async {
    prompts.add(requestPermission);
    return point;
  }
}

http.Response _json(Object value) => http.Response(jsonEncode(value), 200);

MockClient _server(List<Uri> calls) => MockClient((request) async {
  calls.add(request.url);
  if (request.url.host == 'api.bigdatacloud.net') {
    return _json({
      'locality': 'Bairro teste',
      'city': 'Cidade teste',
      'lookupSource': 'reverseGeocoding',
    });
  }
  if (request.url.host == 'geocoding-api.open-meteo.com') {
    return _json({
      'results': [
        {
          'name': 'Cidade teste',
          'admin1': 'Estado',
          'country': 'Brasil',
          'latitude': 12.34,
          'longitude': 34.56,
        },
        {'name': 'Inválido', 'latitude': 92, 'longitude': 111},
      ],
    });
  }
  return _json({
    'current': {'temperature_2m': 29.4},
  });
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('IBGE encontra o bairro com município e UF, sem homônimos', () async {
    for (final query in ['Vila Velha Fortaleza', 'VÍLA-VELHA, Fortaleza/CE']) {
      final places = await searchWeatherNeighborhoods(query);
      final fortaleza = places.first;
      expect(fortaleza.label, 'Vila Velha, Fortaleza/CE');
      expect(fortaleza.latitude, closeTo(-3.72, .03));
      expect(fortaleza.longitude, closeTo(-38.59, .04));
      expect(
        places.every((place) => place.label!.contains('Fortaleza/CE')),
        isTrue,
      );
    }
    final homonyms = await searchWeatherNeighborhoods('Vila Velha');
    expect(
      homonyms.map((place) => place.label).toSet(),
      hasLength(greaterThan(1)),
    );
    expect(await searchWeatherNeighborhoods('bairro inexistente xyz'), isEmpty);
  });

  test('fallback de cidade preserva UF e país sem nova busca', () async {
    for (final query in [
      'Fortaleza, CE',
      'Vila Velha, Fortaleza/CE',
      'bairro inexistente Fortaleza/CE',
    ]) {
      final city = await resolveWeatherCitySearch(query);
      expect(city.name, 'Fortaleza, CE');
      expect(city.countryCode, 'BR');
    }
    final cityOnly = await resolveWeatherCitySearch('bairro, Fortaleza');
    expect(cityOnly.name, 'Fortaleza');
    expect(cityOnly.countryCode, 'BR');

    final paris = await resolveWeatherCitySearch('Paris, France');
    expect(paris.name, 'Paris, France');
    expect(paris.countryCode, isNull);

    final apiCalls = <Uri>[];
    final api = WeatherApi(client: _server(apiCalls));
    addTearDown(api.close);
    final fortaleza = await resolveWeatherCitySearch('Fortaleza, CE');
    await api.search(fortaleza.name, countryCode: fortaleza.countryCode);
    expect(apiCalls.single.queryParameters['name'], 'Fortaleza, CE');
    expect(apiCalls.single.queryParameters['countryCode'], 'BR');
    apiCalls.clear();
    await api.search(paris.name, countryCode: paris.countryCode);
    expect(apiCalls.single.queryParameters['name'], 'Paris, France');
    expect(apiCalls.single.queryParameters['countryCode'], isNull);
  });

  test(
    'weather rounds coordinates, parses the model, rejects invalid points',
    () async {
      final calls = <Uri>[];
      final api = WeatherApi(client: _server(calls));
      addTearDown(api.close);
      final fetched = DateTime(2026, 12, 22, 17);
      final reading = await api.current(
        const WeatherPlace(12.34567, 34.56789, 'Bairro teste'),
        fetched,
      );
      expect(calls.single.queryParameters['latitude'], '12.35');
      expect(calls.single.queryParameters['longitude'], '34.57');
      expect(calls.single.queryParameters['current'], 'temperature_2m');
      expect(reading.temperature, '29°C');
      expect(reading.locality, 'Bairro teste');
      expect(reading.fetchedAt, fetched);
      expect(
        reading.freshAt(fetched.add(const Duration(minutes: 61))),
        isFalse,
      );
      await expectLater(
        api.current(const WeatherPlace(91, 123, null), fetched),
        throwsFormatException,
      );
      expect(calls, hasLength(1));
    },
  );

  test('disabled or denied permission never contacts the providers', () async {
    SharedPreferences.setMockInitialValues({});
    final calls = <Uri>[];
    final location = _Location(null);
    final controller = WeatherController(
      api: WeatherApi(client: _server(calls)),
      location: location,
    );
    addTearDown(controller.dispose);
    await controller.initialize();
    controller.didChangeAppLifecycleState(AppLifecycleState.resumed);
    expect(location.prompts, isEmpty);
    expect(calls, isEmpty);
    await controller.useAutomatic();
    expect(location.prompts, [true]);
    expect(calls, isEmpty);
    expect(controller.mode, WeatherMode.off);
    expect(controller.snapshot, isNull);
  });

  test(
    'automatic location never saves device coordinates or locality',
    () async {
      SharedPreferences.setMockInitialValues({});
      final calls = <Uri>[];
      final location = _Location(const WeatherPlace(12.34567, 34.56789, null));
      var now = DateTime(2026, 12, 22, 17);
      final controller = WeatherController(
        api: WeatherApi(client: _server(calls)),
        location: location,
        now: () => now,
      );
      addTearDown(controller.dispose);
      await controller.initialize();
      controller.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await controller.useAutomatic();
      expect(controller.mode, WeatherMode.automatic);
      expect(controller.snapshot!.locality, 'Bairro teste, Cidade teste');
      expect(location.prompts, [true]);
      expect(calls.map((uri) => uri.host), [
        'api.bigdatacloud.net',
        'api.open-meteo.com',
      ]);
      final saved = jsonDecode(
        (await SharedPreferences.getInstance()).getString(
          weatherPreferenceKey,
        )!,
      );
      expect(saved, {'mode': 'automatic'});
      await controller.refresh();
      expect(calls, hasLength(2));
      now = now.add(const Duration(minutes: 31));
      await controller.refresh();
      expect(calls, hasLength(2));
      now = now.add(const Duration(minutes: 30));
      await controller.refresh();
      expect(location.prompts, [true, false]);
      expect(calls, hasLength(4));
      await controller.disable();
      expect(controller.snapshot, isNull);
      expect(controller.mode, WeatherMode.off);
      expect(
        (await SharedPreferences.getInstance()).getString(weatherPreferenceKey),
        isNull,
      );
    },
  );

  test('manual place search and refresh never use device location', () async {
    SharedPreferences.setMockInitialValues({});
    final calls = <Uri>[];
    final location = _Location(null);
    final controller = WeatherController(
      api: WeatherApi(client: _server(calls)),
      location: location,
    );
    addTearDown(controller.dispose);
    await controller.initialize();
    controller.didChangeAppLifecycleState(AppLifecycleState.resumed);
    final places = await controller.search('Cidade teste');
    expect(places, hasLength(1));
    await controller.useManual(places.single);
    expect(controller.freshSnapshot?.locality, 'Cidade teste, Estado, Brasil');
    expect(location.prompts, isEmpty);
    expect(calls.map((uri) => uri.host), [
      'geocoding-api.open-meteo.com',
      'api.open-meteo.com',
    ]);
    final config = jsonDecode(
      (await SharedPreferences.getInstance()).getString(weatherPreferenceKey)!,
    );
    expect(config['mode'], 'manual');
  });

  test('hiding weather invalidates an in-flight result', () async {
    SharedPreferences.setMockInitialValues({});
    final entered = Completer<void>();
    final response = Completer<http.Response>();
    final controller = WeatherController(
      api: WeatherApi(
        client: MockClient((_) {
          entered.complete();
          return response.future;
        }),
      ),
      location: _Location(null),
    );
    addTearDown(controller.dispose);
    await controller.initialize();
    controller.didChangeAppLifecycleState(AppLifecycleState.resumed);
    final pending = controller.useManual(
      const WeatherPlace(10, 20, 'Cidade teste'),
    );
    await entered.future;
    await controller.disable();
    response.complete(
      _json({
        'current': {'temperature_2m': 30},
      }),
    );
    await pending;
    expect(controller.mode, WeatherMode.off);
    expect(controller.snapshot, isNull);
    expect(
      (await SharedPreferences.getInstance()).getString(weatherPreferenceKey),
      isNull,
    );
  });

  testWidgets('hourly refresh runs only in the foreground', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final calls = <Uri>[];
    var now = DateTime(2026, 12, 22, 17);
    final controller = WeatherController(
      api: WeatherApi(client: _server(calls)),
      location: _Location(null),
      now: () => now,
    );
    await controller.initialize();
    controller.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await controller.useManual(const WeatherPlace(10, 20, 'Bairro teste'));
    expect(calls, hasLength(1));
    now = now.add(const Duration(minutes: 59));
    await tester.pump(const Duration(minutes: 59));
    expect(calls, hasLength(1));
    now = now.add(const Duration(minutes: 1));
    await tester.pump(const Duration(minutes: 1));
    expect(calls, hasLength(2));
    controller.didChangeAppLifecycleState(AppLifecycleState.paused);
    now = now.add(const Duration(hours: 3));
    await tester.pump(const Duration(hours: 3));
    await controller.refresh();
    expect(calls, hasLength(2));
    controller.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await tester.pump();
    expect(calls, hasLength(3));
    await controller.refresh();
    expect(calls, hasLength(3));
    await controller.disable();
    now = now.add(const Duration(hours: 2));
    await tester.pump(const Duration(hours: 2));
    expect(calls, hasLength(3));
    controller.dispose();
  });

  testWidgets('weather header offers both choices without making a request', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final calls = <Uri>[];
    final location = _Location(null);
    final controller = WeatherController(
      api: WeatherApi(client: _server(calls)),
      location: location,
    );
    await controller.initialize();
    controller.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await tester.pumpWidget(
      MaterialApp(
        home: WeatherScope(
          controller: controller,
          child: const Scaffold(body: WeatherHeader()),
        ),
      ),
    );
    expect(find.text('Ver temperatura'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('weather-header')));
    await tester.pumpAndSettle();
    expect(find.text('Usar minha localização'), findsOneWidget);
    expect(find.text('Escolher bairro ou cidade'), findsOneWidget);
    expect(location.prompts, isEmpty);
    expect(calls, isEmpty);
    await tester.tap(find.text('Escolher bairro ou cidade'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Cidade teste');
    await tester.runAsync(() => searchWeatherNeighborhoods('Cidade teste'));
    await tester.tap(find.text('Buscar local'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('Temperatura aproximada da cidade'), findsOneWidget);
    final result = find.text('Cidade teste, Estado, Brasil');
    await tester.ensureVisible(result);
    await tester.tap(result);
    await tester.pumpAndSettle();
    expect(find.text('29°C · Cidade teste, Estado, Brasil'), findsOneWidget);
    expect(find.text('Open-Meteo'), findsOneWidget);
    expect(location.prompts, isEmpty);
    controller.dispose();
  });

  testWidgets('sharing after a long workout refreshes only if selected', (
    tester,
  ) async {
    await initializeDateFormatting('pt_BR');
    SharedPreferences.setMockInitialValues({});
    var now = DateTime(2026, 12, 22, 17);
    final calls = <Uri>[];
    final location = _Location(null);
    final controller = WeatherController(
      api: WeatherApi(client: _server(calls)),
      location: location,
      now: () => now,
    );
    await controller.initialize();
    controller.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await controller.useManual(const WeatherPlace(10, 20, 'Bairro teste'));
    now = now.add(const Duration(minutes: 61));
    await tester.pumpWidget(
      MaterialApp(
        builder: (_, child) =>
            WeatherScope(controller: controller, child: child!),
        home: Scaffold(
          body: Builder(
            builder: (context) {
              return TextButton(
                onPressed: () => showWorkoutShareDialog(
                  context,
                  WorkoutRecord(name: 'Treino A', date: now, minutes: 45),
                  GenderPreference.undefined,
                ),
                child: const Text('Abrir'),
              );
            },
          ),
        ),
      ),
    );
    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();
    expect(calls, hasLength(1));
    await tester.tap(find.byKey(const ValueKey('share-weather-temperature')));
    await tester.pumpAndSettle();
    expect(calls, hasLength(2));
    expect(location.prompts, isEmpty);
    expect(
      tester
          .widget<ShareWorkoutCard>(find.byType(ShareWorkoutCard))
          .weatherTemperature,
      '29°C',
    );
    controller.dispose();
  });

  testWidgets('shared card defaults to neither temperature nor location', (
    tester,
  ) async {
    await initializeDateFormatting('pt_BR');
    final controller = WeatherController();
    controller.snapshot = WeatherSnapshot(
      celsius: 29.2,
      fetchedAt: DateTime.now(),
      locality: 'Bairro teste',
    );
    await tester.pumpWidget(
      MaterialApp(
        builder: (_, child) =>
            WeatherScope(controller: controller, child: child!),
        home: Scaffold(
          body: Builder(
            builder: (context) {
              return TextButton(
                onPressed: () => showWorkoutShareDialog(
                  context,
                  WorkoutRecord(
                    name: 'Treino A',
                    date: DateTime(2026, 12, 22),
                    minutes: 45,
                  ),
                  GenderPreference.undefined,
                ),
                child: const Text('Abrir'),
              );
            },
          ),
        ),
      ),
    );
    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();
    ShareWorkoutCard card() =>
        tester.widget<ShareWorkoutCard>(find.byType(ShareWorkoutCard));
    expect(card().weatherTemperature, isNull);
    expect(card().weatherLocality, isNull);
    await tester.tap(find.byKey(const ValueKey('share-weather-temperature')));
    await tester.pumpAndSettle();
    expect(card().weatherTemperature, '29°C');
    expect(card().weatherLocality, isNull);
    await tester.tap(find.byKey(const ValueKey('share-weather-locality')));
    await tester.pumpAndSettle();
    expect(card().weatherLocality, 'Bairro teste');
    await tester.tap(find.byKey(const ValueKey('share-weather-temperature')));
    await tester.pumpAndSettle();
    expect(card().weatherTemperature, isNull);
    expect(card().weatherLocality, isNull);
    await tester.tap(find.byKey(const ValueKey('share-weather-temperature')));
    await tester.pumpAndSettle();
    expect(card().weatherLocality, isNull);
    controller.dispose();
  });
}
