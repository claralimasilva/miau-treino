import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'weather_service.dart';

const weatherPreferenceKey = 'miau_weather_local_v1';

class WeatherController extends ChangeNotifier with WidgetsBindingObserver {
  WeatherController({
    WeatherApi? api,
    WeatherLocationSource? location,
    DateTime Function()? now,
  }) : _api = api ?? WeatherApi(),
       _location = location ?? DeviceWeatherLocation(),
       _now = now ?? DateTime.now;

  final WeatherApi _api;
  final WeatherLocationSource _location;
  final DateTime Function() _now;

  WeatherMode mode = WeatherMode.off;
  WeatherPlace? _manual;
  WeatherSnapshot? snapshot;
  String? message;
  bool loading = false;
  DateTime? _attemptedAt;
  int _generation = 0;
  bool _disposed = false;
  bool _observing = false;

  WeatherSnapshot? get freshSnapshot =>
      snapshot?.freshAt(_now()) == true ? snapshot : null;

  Future<void> initialize() async {
    if (_disposed || _observing) return;
    _observing = true;
    WidgetsBinding.instance.addObserver(this);
    final generation = _generation;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!_valid(generation)) return;
      final encoded = prefs.getString(weatherPreferenceKey);
      if (encoded != null) {
        final config = jsonDecode(encoded);
        if (config is Map) {
          final selected = WeatherMode.values.asNameMap()[config['mode']];
          final manual = WeatherPlace.fromJson(config['manual']);
          if (selected == WeatherMode.automatic) {
            mode = WeatherMode.automatic;
          } else if (selected == WeatherMode.manual && manual != null) {
            mode = WeatherMode.manual;
            _manual = manual;
          }
        }
      }
    } catch (_) {
      // Invalid local preferences should not impede opening the app.
    }
    if (_valid(generation)) {
      notifyListeners();
      await refresh();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(refresh());
    }
  }

  bool _valid(int generation) => !_disposed && generation == _generation;

  int _start() {
    final generation = ++_generation;
    loading = true;
    message = null;
    _attemptedAt = _now();
    notifyListeners();
    return generation;
  }

  void _finish(int generation, {String? error}) {
    if (!_valid(generation)) return;
    loading = false;
    message = error;
    notifyListeners();
  }

  Future<void> _save(
    WeatherMode next,
    int generation, {
    WeatherPlace? manual,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    if (!_valid(generation)) return;
    if (next == WeatherMode.off) {
      if (!await prefs.remove(weatherPreferenceKey)) {
        throw StateError('Não foi possível remover a preferência.');
      }
      return;
    }
    final config = jsonEncode({
      'mode': next.name,
      if (next == WeatherMode.manual && manual != null)
        'manual': manual.toJson(),
    });
    if (!await prefs.setString(weatherPreferenceKey, config)) {
      throw StateError('Não foi possível salvar a preferência.');
    }
  }

  Future<void> disable() async {
    if (_disposed) return;
    final generation = ++_generation;
    mode = WeatherMode.off;
    _manual = null;
    snapshot = null;
    loading = false;
    message = null;
    _attemptedAt = null;
    notifyListeners();
    try {
      await _save(WeatherMode.off, generation);
    } catch (_) {
      _finish(generation, error: 'Não foi possível salvar a preferência.');
    }
  }

  Future<void> useAutomatic() async {
    if (_disposed || loading) return;
    final generation = _start();
    try {
      // This entry point is called only by an explicit, labelled consent
      // action. A denied OS permission must not result in any API request.
      final point = await _location.locate(requestPermission: true);
      if (!_valid(generation)) return;
      if (point == null) {
        _finish(
          generation,
          error: 'Localização indisponível. Escolha um local manualmente.',
        );
        return;
      }
      await _save(WeatherMode.automatic, generation);
      if (!_valid(generation)) return;
      mode = WeatherMode.automatic;
      _manual = null;
      snapshot = null;
      await _loadAutomatic(point, generation);
      _finish(generation);
    } catch (_) {
      _finish(
        generation,
        error:
            'Não foi possível obter o clima. Tente novamente ou escolha um local.',
      );
    }
  }

  Future<void> useManual(WeatherPlace place) async {
    if (_disposed || loading || !place.valid || place.label == null) return;
    final generation = _start();
    try {
      await _save(WeatherMode.manual, generation, manual: place);
      if (!_valid(generation)) return;
      mode = WeatherMode.manual;
      _manual = place;
      snapshot = null;
      final result = await _api.current(place, _now());
      if (_valid(generation)) snapshot = result;
      _finish(generation);
    } catch (_) {
      _finish(
        generation,
        error: 'Não foi possível obter o clima. Tente novamente.',
      );
    }
  }

  Future<void> _loadAutomatic(WeatherPlace point, int generation) async {
    String? locality;
    try {
      locality = await _api.reverseCurrentDevice(point);
    } catch (_) {
      // The temperature is still useful even if the locality is unavailable.
    }
    if (!_valid(generation)) return;
    final result = await _api.current(
      WeatherPlace(point.latitude, point.longitude, locality),
      _now(),
    );
    if (_valid(generation)) snapshot = result;
  }

  Future<void> refresh({bool explicit = false}) async {
    if (_disposed || loading || mode == WeatherMode.off) return;
    final attemptedAt = _attemptedAt;
    final interval = explicit
        ? const Duration(minutes: 1)
        : const Duration(minutes: 30);
    if (attemptedAt != null && _now().difference(attemptedAt) < interval) {
      return;
    }
    final generation = _start();
    try {
      if (mode == WeatherMode.manual && _manual != null) {
        final place = _manual!;
        final result = await _api.current(place, _now());
        if (_valid(generation)) snapshot = result;
      } else if (mode == WeatherMode.automatic) {
        // Refresh on resume never prompts for new permission.
        final point = await _location.locate(requestPermission: explicit);
        if (!_valid(generation)) return;
        if (point == null) {
          snapshot = null;
          _finish(
            generation,
            error: 'Localização indisponível. Escolha um local manualmente.',
          );
          return;
        }
        await _loadAutomatic(point, generation);
      }
      _finish(generation);
    } catch (_) {
      _finish(generation, error: 'Clima indisponível no momento.');
    }
  }

  Future<List<WeatherPlace>> search(String query) => _api.search(query);

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    if (_observing) WidgetsBinding.instance.removeObserver(this);
    _api.close();
    super.dispose();
  }
}

class WeatherScope extends InheritedNotifier<WeatherController> {
  const WeatherScope({
    required WeatherController controller,
    required super.child,
    super.key,
  }) : super(notifier: controller);

  static WeatherController? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<WeatherScope>()?.notifier;
}
