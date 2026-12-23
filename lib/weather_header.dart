// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'weather_controller.dart';
import 'weather_service.dart';
import 'weather_neighborhoods.dart';

enum _WeatherAction { automatic, manual, disable }

class WeatherHeader extends StatelessWidget {
  const WeatherHeader({super.key});

  @override
  Widget build(BuildContext context) {
    final weather = WeatherScope.maybeOf(context);
    if (weather == null) return const SizedBox.shrink();
    final snapshot = weather.freshSnapshot;
    final text = snapshot != null
        ? [
            snapshot.temperature,
            if (snapshot.locality != null) snapshot.locality!,
          ].join(' · ')
        : weather.loading
        ? 'Buscando temperatura…'
        : weather.mode == WeatherMode.off
        ? 'Ver temperatura'
        : 'Temperatura indisponível';
    final color = Theme.of(context).colorScheme.primary;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: InkWell(
        key: const ValueKey('weather-header'),
        borderRadius: BorderRadius.circular(8),
        onTap: () => _configureWeather(context, weather),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              Icon(Icons.thermostat_outlined, size: 18, color: color),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  text,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: color,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              if (snapshot != null)
                Text(
                  'Open-Meteo',
                  style: Theme.of(context).textTheme.labelSmall,
                ),
              const Icon(Icons.expand_more_rounded, size: 16),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> _configureWeather(
  BuildContext context,
  WeatherController controller,
) async {
  final action = await showDialog<_WeatherAction>(
    context: context,
    builder: (context) => SimpleDialog(
      title: const Text('Temperatura local'),
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(24, 0, 24, 8),
          child: Text(
            'Clima aproximado de Open-Meteo. A localização não faz parte '
            'da sua Conta Miau nem do histórico. A temperatura e o local '
            'só aparecem no card quando você escolher.',
          ),
        ),
        ListTile(
          enabled: !controller.loading,
          leading: const Icon(Icons.my_location_rounded),
          title: const Text('Usar minha localização'),
          subtitle: const Text(
            'O aparelho pede permissão. BigDataCloud identifica o bairro '
            'usando a localização atual e o IP; a previsão usa coordenadas aproximadas.',
          ),
          onTap: controller.loading
              ? null
              : () => Navigator.pop(context, _WeatherAction.automatic),
        ),
        ListTile(
          enabled: !controller.loading,
          leading: const Icon(Icons.search_rounded),
          title: const Text('Escolher bairro ou cidade'),
          subtitle: const Text(
            'Sem permissão de localização. Busca por GeoNames / Open-Meteo.',
          ),
          onTap: controller.loading
              ? null
              : () => Navigator.pop(context, _WeatherAction.manual),
        ),
        if (controller.mode != WeatherMode.off || controller.loading)
          ListTile(
            leading: const Icon(Icons.visibility_off_outlined),
            title: const Text('Ocultar temperatura'),
            onTap: () => Navigator.pop(context, _WeatherAction.disable),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Fechar'),
        ),
      ],
    ),
  );
  if (action == null || !context.mounted) return;
  switch (action) {
    case _WeatherAction.automatic:
      await controller.useAutomatic();
    case _WeatherAction.manual:
      final place = await showDialog<WeatherPlace>(
        context: context,
        builder: (_) => _ManualWeatherDialog(controller: controller),
      );
      if (place != null && context.mounted) await controller.useManual(place);
    case _WeatherAction.disable:
      await controller.disable();
  }
  if (!context.mounted) return;
  if (controller.message case final message?) {
    ScaffoldMessenger.maybeOf(
      context,
    )?.showSnackBar(SnackBar(content: Text(message)));
  }
}

class _ManualWeatherDialog extends StatefulWidget {
  const _ManualWeatherDialog({required this.controller});
  final WeatherController controller;

  @override
  State<_ManualWeatherDialog> createState() => _ManualWeatherDialogState();
}

class _ManualWeatherDialogState extends State<_ManualWeatherDialog> {
  final _query = TextEditingController();
  List<WeatherPlace> _results = const [];
  bool _loading = false;
  String? _message;
  bool _cityResults = false;
  bool _searched = false;

  Future<void> _search({bool citiesOnly = false}) async {
    if (_loading || _query.text.trim().length < 2) return;
    setState(() {
      _loading = true;
      _message = null;
      _results = const [];
      _searched = true;
      _cityResults = false;
    });
    final query = _query.text.trim();
    try {
      final neighborhoods = citiesOnly
          ? const <WeatherPlace>[]
          : await searchWeatherNeighborhoods(query).onError((_, _) => const []);

      final useCityResults = neighborhoods.isEmpty;
      final parts = query.split(',').map((part) => part.trim()).toList();
      if (parts.length > 1 && RegExp(r'^[a-zA-Z]{2}$').hasMatch(parts.last)) {
        parts.removeLast();
      }
      final cityQuery = parts.last.split('/').first.trim();
      final results = useCityResults
          ? await widget.controller.search(cityQuery)
          : neighborhoods;
      if (!mounted) return;
      setState(() {
        _results = results;
        _cityResults = useCityResults;
        if (results.isEmpty) {
          _message = 'Não encontrei esse local. Tente a cidade.';
        }
      });
    } catch (_) {
      if (mounted) {
        setState(() => _message = 'Busca indisponível. Tente novamente.');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Escolher local'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _query,
            enabled: !_loading,
            onChanged: (_) {
              if (!_searched) return;
              setState(() {
                _searched = false;
                _results = const [];
                _message = null;
              });
            },
            maxLength: 100,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _search(),
            decoration: const InputDecoration(
              labelText: 'Bairro ou cidade',
              hintText: 'Ex.: Meireles, Fortaleza',
            ),
          ),
          const SizedBox(height: 8),
          FilledButton(
            onPressed: _loading ? null : () => _search(),
            child: const Text('Buscar local'),
          ),
          if (_loading) const LinearProgressIndicator(),
          if (_message != null) Text(_message!),
          if (_results.isNotEmpty) ...[
            const SizedBox(height: 12),
            for (final place in _results)
              ListTile(
                title: Text(place.label!),
                subtitle: Text(
                  _cityResults
                      ? 'Temperatura aproximada da cidade'
                      : 'Bairro · IBGE, Censo 2022',
                ),
                onTap: () => Navigator.pop(context, place),
              ),
          ],
          if (_searched && !_loading && !_cityResults)
            TextButton(
              onPressed: () => _search(citiesOnly: true),
              child: const Text('Buscar pela cidade'),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancelar'),
      ),
    ],
  );
}
