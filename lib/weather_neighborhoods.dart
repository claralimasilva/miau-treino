import 'dart:convert';

import 'package:flutter/services.dart';

import 'weather_service.dart';

const _asset = 'assets/weather/ibge-bairros-2022.json';
List<_Neighborhood>? _index;
Future<List<_Neighborhood>>? _loadingIndex;

Future<List<WeatherPlace>> searchWeatherNeighborhoods(String query) async {
  final normalized = _normalize(query);
  if (normalized.length < 2) return const [];
  final terms = normalized.split(' ').toSet();
  final index = _index ?? await (_loadingIndex ??= _loadIndex());
  final matches = <({int score, _Neighborhood neighborhood})>[];
  for (final entry in index) {
    final score = entry.score(normalized, terms);
    if (score > 0) matches.add((score: score, neighborhood: entry));
  }
  matches.sort((a, b) {
    final rank = b.score.compareTo(a.score);
    return rank != 0
        ? rank
        : a.neighborhood.label.compareTo(b.neighborhood.label);
  });
  final seen = <String>{};
  return [
    for (final match
        in matches.where((match) => seen.add(match.neighborhood.label)).take(8))
      match.neighborhood.place,
  ];
}

Future<List<_Neighborhood>> _loadIndex() async {
  try {
    final data = jsonDecode(await rootBundle.loadString(_asset)) as Map;
    final cities = data['cities'] as Map;
    final neighborhoods = data['neighborhoods'] as Map;
    return _index = [
      for (final MapEntry(key: code as String, value: row as List)
          in neighborhoods.entries)
        _Neighborhood(
          name: row[0] as String,
          city: (cities[code.substring(0, 7)] as List)[0] as String,
          state: (cities[code.substring(0, 7)] as List)[1] as String,
          latitude: (row[1] as num).toDouble(),
          longitude: (row[2] as num).toDouble(),
        ),
    ];
  } finally {
    _loadingIndex = null;
  }
}

class _Neighborhood {
  _Neighborhood({
    required String name,
    required String city,
    required String state,
    required double latitude,
    required double longitude,
  }) : label = '$name, $city/$state',
       place = WeatherPlace(latitude, longitude, '$name, $city/$state'),
       normalizedName = _normalize(name),
       normalizedCity = _normalize(city),
       normalizedState = state.toLowerCase();

  final String label, normalizedName, normalizedCity, normalizedState;
  final WeatherPlace place;

  int score(String query, Set<String> terms) {
    if (normalizedName == query) return 4;
    if (query == '$normalizedName $normalizedCity $normalizedState') return 6;
    if (query == '$normalizedName $normalizedCity') return 5;
    final nameTerms = normalizedName.split(' ');
    if (!terms.any((term) => nameTerms.any((word) => word.startsWith(term)))) {
      return 0;
    }
    final qualifiers = [...normalizedCity.split(' '), normalizedState];
    return terms.every(
          (term) =>
              qualifiers.contains(term) ||
              nameTerms.any((word) => word.startsWith(term)),
        )
        ? (normalizedName.startsWith(query) ? 3 : 1)
        : 0;
  }
}

String _normalize(String value) {
  const accents = {
    'a': '[áàâãä]',
    'e': '[éèêë]',
    'i': '[íìîï]',
    'o': '[óòôõö]',
    'u': '[úùûü]',
    'c': 'ç',
  };
  var result = value.toLowerCase().replaceAll(RegExp(r'[̀-ͯ]'), '');
  for (final MapEntry(key: letter, value: variants) in accents.entries) {
    result = result.replaceAll(RegExp(variants), letter);
  }
  return result.replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
}
