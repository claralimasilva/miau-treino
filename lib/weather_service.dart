import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;

enum WeatherMode { off, automatic, manual }

class WeatherPlace {
  const WeatherPlace(this.latitude, this.longitude, this.label);

  final double latitude;
  final double longitude;
  final String? label;

  bool get valid =>
      latitude.isFinite &&
      longitude.isFinite &&
      latitude.abs() <= 90 &&
      longitude.abs() <= 180;

  // Only public, manually selected localities are saved. Device coordinates
  // are never written to preferences, history, the account or a backup.
  Map<String, Object?> toJson() => {
    'latitude': latitude,
    'longitude': longitude,
    'label': label,
  };

  static WeatherPlace? fromJson(Object? value) {
    if (value is! Map) return null;
    final lat = value['latitude'];
    final lon = value['longitude'];
    if (lat is! num || lon is! num) return null;
    final place = WeatherPlace(
      lat.toDouble(),
      lon.toDouble(),
      cleanWeatherLabel(value['label']),
    );
    return place.valid ? place : null;
  }
}

String? cleanWeatherLabel(Object? value) {
  if (value is! String) return null;
  final result = value.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (result.isEmpty || result.length > 100) return null;
  return result;
}

class WeatherSnapshot {
  const WeatherSnapshot({
    required this.celsius,
    required this.fetchedAt,
    this.locality,
  });

  final double celsius;
  final DateTime fetchedAt;
  final String? locality;

  String get temperature => '${celsius.round()}°C';

  bool freshAt(DateTime now) {
    final age = now.difference(fetchedAt);
    return !age.isNegative && age <= const Duration(hours: 1);
  }
}

abstract interface class WeatherLocationSource {
  Future<WeatherPlace?> locate({required bool requestPermission});
}

class DeviceWeatherLocation implements WeatherLocationSource {
  @override
  Future<WeatherPlace?> locate({required bool requestPermission}) async {
    if (!kIsWeb && !await Geolocator.isLocationServiceEnabled()) return null;
    var permission = await Geolocator.checkPermission();
    if (!kIsWeb &&
        permission == LocationPermission.denied &&
        requestPermission) {
      permission = await Geolocator.requestPermission();
    }
    final granted =
        permission == LocationPermission.whileInUse ||
        permission == LocationPermission.always;
    // On the web only an explicit user action can invoke an unresolved browser
    // permission prompt, including browsers without the Permissions API.
    if (!granted && !(kIsWeb && requestPermission)) return null;
    final position = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.medium,
        timeLimit: Duration(seconds: 15),
      ),
    );
    final place = WeatherPlace(position.latitude, position.longitude, null);
    return place.valid ? place : null;
  }
}

class WeatherApi {
  WeatherApi({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  Future<Map> _json(Uri uri) async {
    final response = await _client
        .get(uri)
        .timeout(const Duration(seconds: 12));
    if (response.statusCode != 200) {
      throw const FormatException('Clima indisponível.');
    }
    final payload = jsonDecode(response.body);
    if (payload is! Map || payload['error'] == true) {
      throw const FormatException('Resposta de clima inválida.');
    }
    return payload;
  }

  Future<WeatherSnapshot> current(WeatherPlace place, DateTime now) async {
    if (!place.valid) throw const FormatException('Local inválido.');
    // Weather models are approximate; a two-decimal grid is sufficient and
    // avoids sharing exact device coordinates with the forecast provider.
    final result = await _json(
      Uri.https('api.open-meteo.com', '/v1/forecast', {
        'latitude': place.latitude.toStringAsFixed(2),
        'longitude': place.longitude.toStringAsFixed(2),
        'current': 'temperature_2m',
        'temperature_unit': 'celsius',
      }),
    );
    final current = result['current'];
    final raw = current is Map ? current['temperature_2m'] : null;
    if (raw is! num || !raw.isFinite || raw < -90 || raw > 65) {
      throw const FormatException('Temperatura inválida.');
    }
    return WeatherSnapshot(
      celsius: raw.toDouble(),
      fetchedAt: now,
      locality: place.label,
    );
  }

  // This endpoint is strictly client-side and may only receive the current
  // calling device position after its user opted in. Never use for saved or
  // manual points, backend calls or IP-based fallback.
  Future<String?> reverseCurrentDevice(WeatherPlace currentDevice) async {
    if (!currentDevice.valid) return null;
    final result = await _json(
      Uri.https('api.bigdatacloud.net', '/data/reverse-geocode-client', {
        'latitude': currentDevice.latitude.toString(),
        'longitude': currentDevice.longitude.toString(),
        'localityLanguage': 'pt',
      }),
    );
    if (result['lookupSource'] != 'reverseGeocoding') return null;
    final locality = cleanWeatherLabel(result['locality']);
    final city = cleanWeatherLabel(result['city']);
    if (locality == null) return city;
    if (city == null || city.toLowerCase() == locality.toLowerCase()) {
      return locality;
    }
    return cleanWeatherLabel('$locality, $city') ?? locality;
  }

  Future<List<WeatherPlace>> search(String query, {String? countryCode}) async {
    final name = query.trim();
    if (name.length < 2 || name.length > 100) return const [];
    final data = await _json(
      Uri.https('geocoding-api.open-meteo.com', '/v1/search', {
        'name': name,
        if (countryCode != null) 'countryCode': countryCode,
        'count': '8',
        'language': 'pt',
        'format': 'json',
      }),
    );
    final results = data['results'];
    if (results is! List) return const [];
    final places = <WeatherPlace>[];
    for (final result in results.take(8)) {
      if (result is! Map) continue;
      final name = cleanWeatherLabel(result['name']);
      if (name == null) continue;
      final label = {
        name,
        if (cleanWeatherLabel(result['admin1']) case final state?) state,
        if (cleanWeatherLabel(result['country']) case final country?) country,
      }.join(', ');
      final place = WeatherPlace.fromJson({
        'latitude': result['latitude'],
        'longitude': result['longitude'],
        'label': cleanWeatherLabel(label) ?? name,
      });
      if (place != null) places.add(place);
    }
    return places;
  }

  void close() => _client.close();
}
